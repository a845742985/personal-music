// Unit tests for the test-only TagWriteServiceHooks checkpoints.
import 'dart:io';

import 'package:pc_core/pc_core.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:test/test.dart';

import 'tag_write_test_utils.dart';

Map<String, Object?> _rawCheckpointState(
  String databasePath,
  String trackId,
  String jobId,
) {
  final db = sqlite.sqlite3.open(databasePath, mode: sqlite.OpenMode.readOnly);
  try {
    final track = db.select(
      'SELECT metadata_version, title, content_sha256 FROM tracks WHERE id = ?',
      <Object?>[trackId],
    ).first;
    final job = db.select(
      'SELECT state, written_sha256, base_version, target_version '
      'FROM tag_write_jobs WHERE id = ?',
      <Object?>[jobId],
    ).first;
    return <String, Object?>{
      'trackVersion': track['metadata_version'],
      'title': track['title'],
      'contentSha256': track['content_sha256'],
      'jobState': job['state'],
      'writtenSha256': job['written_sha256'],
      'baseVersion': job['base_version'],
      'targetVersion': job['target_version'],
    };
  } finally {
    db.dispose();
  }
}

void main() {
  test(
    'apply fires beforeCommit then afterCommit around the SQLite commit',
    () async {
      final events = <String>[];
      final contexts = <TagWriteHookContext>[];
      final before = <String, Object?>{};
      final after = <String, Object?>{};
      late bool backupBefore;
      late bool backupAfter;
      late TagWriteTestEnv env;

      env = await TagWriteTestEnv.create(
        inMemory: false,
        hooks: TagWriteServiceHooks(
          beforeCommit: (TagWriteHookContext context) async {
            events.add(context.checkpoint);
            contexts.add(context);
            before.addAll(
              _rawCheckpointState(
                env.fixture.databasePath,
                context.trackId,
                context.jobId,
              ),
            );
            before['backupExists'] = File(context.backupPath).existsSync();
            before['targetSha'] = testSha256Bytes(
              await File(context.targetPath).readAsBytes(),
            );
          },
          afterCommit: (TagWriteHookContext context) async {
            events.add(context.checkpoint);
            contexts.add(context);
            after.addAll(
              _rawCheckpointState(
                env.fixture.databasePath,
                context.trackId,
                context.jobId,
              ),
            );
            after['backupExists'] = File(context.backupPath).existsSync();
            after['targetSha'] = testSha256Bytes(
              await File(context.targetPath).readAsBytes(),
            );
          },
        ),
      );
      backupBefore = false;
      backupAfter = false;
      final baseVersion = await env.version();
      final request = env.request(
        baseVersion: baseVersion,
        fields: <String, String?>{
          'title': 'Hook Title',
          'artist': 'Hook Artist',
        },
      );

      final result = await env.service.apply(request);

      expect(events, <String>[
        TagWriteCheckpoints.beforeCommit,
        TagWriteCheckpoints.afterCommit,
      ]);
      expect(contexts, hasLength(2));
      final beforeContext = contexts[0];
      final afterContext = contexts[1];
      expect(beforeContext.checkpoint, TagWriteCheckpoints.beforeCommit);
      expect(afterContext.checkpoint, TagWriteCheckpoints.afterCommit);
      expect(beforeContext.jobState, 'replacing');
      expect(afterContext.jobState, 'finalizing');
      expect(beforeContext.jobId, afterContext.jobId);
      expect(beforeContext.requestId, request.requestId);
      expect(beforeContext.trackId, env.trackId);
      expect(beforeContext.baseVersion, baseVersion);
      expect(beforeContext.targetVersion, baseVersion + 1);
      expect(beforeContext.writtenSha256, hasLength(64));
      expect(afterContext.writtenSha256, beforeContext.writtenSha256);
      expect(beforeContext.backupPath, afterContext.backupPath);

      // Checkpoint A: DB has the old version, journal is replacing, target
      // already holds the written content and the backup still exists.
      expect(before['trackVersion'], baseVersion);
      expect(before['title'], 'Old Title');
      expect(before['jobState'], 'replacing');
      expect(before['writtenSha256'], beforeContext.writtenSha256);
      expect(before['baseVersion'], baseVersion);
      expect(before['targetVersion'], baseVersion + 1);
      expect(before['backupExists'], isTrue);
      expect(before['targetSha'], beforeContext.writtenSha256);

      // Checkpoint B: DB committed the new version and moved the journal to
      // finalizing; cleanup has not run yet (backup still present).
      expect(after['trackVersion'], baseVersion + 1);
      expect(after['title'], 'Hook Title');
      expect(after['jobState'], 'finalizing');
      expect(after['writtenSha256'], beforeContext.writtenSha256);
      expect(after['backupExists'], isTrue);
      expect(after['targetSha'], beforeContext.writtenSha256);

      expect(result.replayed, isFalse);
      expect(result.snapshot.metadataVersion, baseVersion + 1);
      expect(result.snapshot.fields['title'], 'Hook Title');
      final jobs = await env.jobs();
      expect(jobs, hasLength(1));
      expect(jobs.single.state, 'completed');
      expect(File(beforeContext.backupPath).existsSync(), isFalse);
      backupBefore = before['backupExists']! as bool;
      backupAfter = after['backupExists']! as bool;
      expect(backupBefore && backupAfter, isTrue);
    },
  );

  test(
    'recover and completed replay never invoke hooks; a later apply does',
    () async {
      var beforeCalls = 0;
      var afterCalls = 0;
      late TagWriteTestEnv env;
      env = await TagWriteTestEnv.create(
        hooks: TagWriteServiceHooks(
          beforeCommit: (TagWriteHookContext context) async {
            beforeCalls += 1;
          },
          afterCommit: (TagWriteHookContext context) async {
            afterCalls += 1;
          },
        ),
      );
      final baseVersion = await env.version();
      final seeded = await seedTagJob(
        env,
        state: 'replacing',
        fields: <String, String?>{'title': 'Recovered Title'},
        targetWritten: true,
        backupPresent: true,
      );

      await env.service.recover();

      expect(beforeCalls, 0, reason: 'recovery must not re-enter checkpoint A');
      expect(afterCalls, 0, reason: 'recovery must not re-enter checkpoint B');
      final recoveredJob = (await env.job(seeded.jobId))!;
      expect(recoveredJob.state, 'completed');
      expect(recoveredJob.recovered, 1);
      final recovered = (await env.service.editSnapshot(env.trackId));
      expect(recovered.metadataVersion, baseVersion + 1);
      expect(recovered.fields['title'], 'Recovered Title');

      // A completed replay of the same request is served from the journal.
      final replay = await env.service.apply(seeded.request);
      expect(replay.replayed, isTrue);
      expect(replay.snapshot.metadataVersion, baseVersion + 1);
      expect(beforeCalls, 0);
      expect(afterCalls, 0);

      // A fresh request on the new version reaches both checkpoints once.
      final next = env.request(
        baseVersion: baseVersion + 1,
        fields: <String, String?>{'title': 'Next Title'},
      );
      final applied = await env.service.apply(next);
      expect(applied.replayed, isFalse);
      expect(applied.snapshot.metadataVersion, baseVersion + 2);
      expect(beforeCalls, 1);
      expect(afterCalls, 1);
    },
  );
}
