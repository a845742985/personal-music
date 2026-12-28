import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import 'tag_write_test_utils.dart';

Future<void> _execSql(TagWriteTestEnv env, String sql) async {
  final db = AppDatabase(NativeDatabase(File(env.fixture.databasePath)));
  try {
    await db.customStatement(sql);
  } finally {
    await db.close();
  }
}

Future<TagWriteJobRow> _leaveFinalizing(
  TagWriteTestEnv env,
  TagWriteRequest request,
) async {
  env.platform.shaFailOnCallByPath[testKey(env.targetFile.path)] = 4;
  await expectLater(
    env.service.apply(request),
    throwsA(
      isA<TagWriteIoException>().having(
        (e) => e.code,
        'code',
        TagWriteErrorCodes.recoveryAmbiguous,
      ),
    ),
  );
  env.platform.shaFailOnCallByPath.clear();
  return (await env.jobs()).single;
}

void main() {
  group('preparing recovery', () {
    test(
      'target original: cleans temp/stage and marks failed WRITE_INTERRUPTED',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        final stage = await env.makeStage();
        final seeded = await seedTagJob(
          env,
          state: 'preparing',
          fields: const <String, String?>{'title': 'Interrupted'},
          coverAction: TagCoverAction.set,
          coverStageId: stage.stageId,
          tempPresent: true,
        );
        await env.service.recover();
        final job = (await env.job(seeded.jobId))!;
        expect(job.state, 'failed');
        expect(job.recovered, 1);
        expect(job.errorCode, TagWriteErrorCodes.writeInterrupted);
        expect(job.terminalAt, isNotNull);
        expect(await env.version(), 1);
        expect(await env.targetFile.readAsBytes(), before);
        expect(await File(seeded.tempPath).exists(), isFalse);
        expect(await File(seeded.backupPath).exists(), isFalse);
        expect(await env.stage(stage.stageId), isNull);
        expect(
          File(p.join(env.stageDir.path, '${stage.stageId}.jpg')).existsSync(),
          isFalse,
        );
        await expectLater(
          env.service.apply(seeded.request),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.writeInterrupted,
            ),
          ),
        );
      },
    );

    test(
      'target written with valid backup and temp: forward roll completes once',
      () async {
        final env = await TagWriteTestEnv.create();
        final seeded = await seedTagJob(
          env,
          state: 'preparing',
          fields: const <String, String?>{'title': 'Forward From Preparing'},
          targetWritten: true,
          backupPresent: true,
          tempPresent: true,
          includeWrittenShaInPreparing: true,
        );
        await env.service.recover();
        var job = (await env.job(seeded.jobId))!;
        final updatedAt = job.updatedAt;
        expect(job.state, 'completed');
        expect(job.recovered, 1);
        expect(job.errorCode, isNull);
        expect(await env.version(), 2);
        expect((await env.track()).title, 'Forward From Preparing');
        final state = (await env.fixture.store.getTrackFileState(env.trackId))!;
        expect(state.contentSha256, seeded.writtenSha);
        expect(File(seeded.backupPath).existsSync(), isFalse);
        expect(File(seeded.tempPath).existsSync(), isFalse);
        // Second recover is a no-op for terminal rows.
        await env.service.recover();
        job = (await env.job(seeded.jobId))!;
        expect(job.state, 'completed');
        expect(job.updatedAt, updatedAt);
        expect(await env.version(), 2);
        final replay = await env.service.apply(seeded.request);
        expect(replay.replayed, isTrue);
        expect(replay.snapshot.metadataVersion, 2);
        expect(replay.snapshot.fields['title'], 'Forward From Preparing');
      },
    );

    test(
      'target written without valid backup: ambiguous, nothing deleted, idempotent',
      () async {
        final env = await TagWriteTestEnv.create();
        final seeded = await seedTagJob(
          env,
          state: 'preparing',
          targetWritten: true,
          backupPresent: false,
          tempPresent: true,
        );
        final targetBytes = await env.targetFile.readAsBytes();
        final tempBytes = await File(seeded.tempPath).readAsBytes();
        await env.service.recover();
        var job = (await env.job(seeded.jobId))!;
        final firstUpdatedAt = job.updatedAt;
        expect(job.state, 'preparing');
        expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        expect(job.recovered, 1);
        expect(await env.version(), 1);
        expect(await env.targetFile.readAsBytes(), targetBytes);
        expect(await File(seeded.tempPath).readAsBytes(), tempBytes);
        await env.service.recover();
        job = (await env.job(seeded.jobId))!;
        expect(job.state, 'preparing');
        expect(job.updatedAt, firstUpdatedAt);
        await expectLater(
          env.service.apply(seeded.request),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.recoveryAmbiguous,
            ),
          ),
        );
      },
    );

    test('target unknown with valid backup rolls back to original', () async {
      final env = await TagWriteTestEnv.create();
      final before = await env.targetFile.readAsBytes();
      final seeded = await seedTagJob(
        env,
        state: 'preparing',
        targetBytesOverride: Uint8List.fromList(const <int>[4, 5, 6]),
        backupPresent: true,
        tempPresent: true,
      );
      await env.service.recover();
      final job = (await env.job(seeded.jobId))!;
      expect(job.state, 'rolled_back');
      expect(job.errorCode, TagWriteErrorCodes.replaceFailed);
      expect(job.recovered, 1);
      expect(await env.targetFile.readAsBytes(), before);
      expect(await env.version(), 1);
      expect(File(seeded.backupPath).existsSync(), isFalse);
      expect(File(seeded.tempPath).existsSync(), isFalse);
      await expectLater(
        env.service.apply(seeded.request),
        throwsA(isA<TagWriteIoException>()),
      );
    });

    test(
      'target original with unknown backup: ambiguous and nothing deleted',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        final seeded = await seedTagJob(
          env,
          state: 'preparing',
          backupPresent: true,
          backupBytesOverride: Uint8List.fromList(const <int>[9, 9, 9]),
          tempPresent: true,
        );
        final tempBefore = await File(seeded.tempPath).readAsBytes();
        await env.service.recover();
        final job = (await env.job(seeded.jobId))!;
        expect(job.state, 'preparing');
        expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        expect(await env.targetFile.readAsBytes(), before);
        expect(await File(seeded.backupPath).readAsBytes(), <int>[9, 9, 9]);
        expect(await File(seeded.tempPath).readAsBytes(), tempBefore);
      },
    );
  });

  group('replacing recovery', () {
    test(
      'target written + original backup: forward roll, cleanup and replay',
      () async {
        final env = await TagWriteTestEnv.create();
        final seeded = await seedTagJob(
          env,
          state: 'replacing',
          fields: const <String, String?>{
            'title': 'Recovered Replacing',
            'artist': 'Recovered Artist',
            'year': '2022',
          },
          targetWritten: true,
          backupPresent: true,
          tempPresent: true,
        );
        await env.service.recover();
        final job = (await env.job(seeded.jobId))!;
        expect(job.state, 'completed');
        expect(job.recovered, 1);
        expect(job.errorCode, isNull);
        expect(job.terminalAt, isNotNull);
        expect(await env.version(), 2);
        final track = await env.track();
        expect(track.title, 'Recovered Replacing');
        expect(track.artist, 'Recovered Artist');
        expect(track.year, 2022);
        expect(await File(seeded.backupPath).exists(), isFalse);
        expect(await File(seeded.tempPath).exists(), isFalse);
        // Second recover does not bump the version again.
        await env.service.recover();
        expect(await env.version(), 2);
        final replay = await env.service.apply(seeded.request);
        expect(replay.replayed, isTrue);
        expect(replay.snapshot.metadataVersion, 2);
      },
    );

    test('target written with missing backup still forward-rolls', () async {
      final env = await TagWriteTestEnv.create();
      final seeded = await seedTagJob(
        env,
        state: 'replacing',
        targetWritten: true,
        backupPresent: false,
      );
      await env.service.recover();
      final job = (await env.job(seeded.jobId))!;
      expect(job.state, 'completed');
      expect(await env.version(), 2);
    });

    test(
      'tampered backup blocks forward commit; restoring it allows recovery',
      () async {
        final env = await TagWriteTestEnv.create();
        final seeded = await seedTagJob(
          env,
          state: 'replacing',
          fields: const <String, String?>{'title': 'Backup Check'},
          targetWritten: true,
          backupPresent: true,
          backupBytesOverride: Uint8List.fromList(const <int>[9, 9, 9]),
          tempPresent: true,
        );
        final writtenTarget = await env.targetFile.readAsBytes();
        final tempBefore = await File(seeded.tempPath).readAsBytes();
        await env.service.recover();
        var job = (await env.job(seeded.jobId))!;
        expect(job.state, 'replacing');
        expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        expect(await env.version(), 1);
        expect((await env.track()).title, 'Old Title');
        expect(await env.targetFile.readAsBytes(), writtenTarget);
        expect(await File(seeded.backupPath).readAsBytes(), <int>[9, 9, 9]);
        expect(await File(seeded.tempPath).readAsBytes(), tempBefore);
        await File(
          seeded.backupPath,
        ).writeAsBytes(seeded.originalBytes, flush: true);
        await env.service.recover();
        job = (await env.job(seeded.jobId))!;
        expect(job.state, 'completed');
        expect(await env.version(), 2);
        expect((await env.track()).title, 'Backup Check');
        expect(File(seeded.backupPath).existsSync(), isFalse);
        expect(File(seeded.tempPath).existsSync(), isFalse);
      },
    );

    test(
      'target intact: temp cleaned, job failed, original and DB unchanged',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        final seeded = await seedTagJob(
          env,
          state: 'replacing',
          targetWritten: false,
          backupPresent: false,
          tempPresent: true,
        );
        await env.service.recover();
        final job = (await env.job(seeded.jobId))!;
        expect(job.state, 'failed');
        expect(job.errorCode, TagWriteErrorCodes.replaceFailed);
        expect(job.recovered, 1);
        expect(await env.targetFile.readAsBytes(), before);
        expect(await env.version(), 1);
        expect(File(seeded.tempPath).existsSync(), isFalse);
        await expectLater(
          env.service.apply(seeded.request),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.replaceFailed,
            ),
          ),
        );
      },
    );

    test('target unknown + original backup: rolls back', () async {
      final env = await TagWriteTestEnv.create();
      final before = await env.targetFile.readAsBytes();
      final seeded = await seedTagJob(
        env,
        state: 'replacing',
        targetBytesOverride: Uint8List.fromList(const <int>[4, 5, 6]),
        backupPresent: true,
        tempPresent: true,
      );
      await env.service.recover();
      final job = (await env.job(seeded.jobId))!;
      expect(job.state, 'rolled_back');
      expect(job.errorCode, TagWriteErrorCodes.replaceFailed);
      expect(await env.targetFile.readAsBytes(), before);
      expect(await env.version(), 1);
      expect(File(seeded.backupPath).existsSync(), isFalse);
      expect(File(seeded.tempPath).existsSync(), isFalse);
    });

    test('target missing + original backup: rolls back', () async {
      final env = await TagWriteTestEnv.create();
      final before = await env.targetFile.readAsBytes();
      final seeded = await seedTagJob(
        env,
        state: 'replacing',
        targetDeleted: true,
        backupPresent: true,
      );
      await env.service.recover();
      final job = (await env.job(seeded.jobId))!;
      expect(job.state, 'rolled_back');
      expect(await env.targetFile.readAsBytes(), before);
      expect(await env.version(), 1);
    });

    test(
      'target unknown + tampered backup: ambiguous, preserves all files',
      () async {
        final env = await TagWriteTestEnv.create();
        final seeded = await seedTagJob(
          env,
          state: 'replacing',
          targetBytesOverride: Uint8List.fromList(const <int>[4, 5, 6]),
          backupPresent: true,
          backupBytesOverride: Uint8List.fromList(const <int>[7, 8, 9]),
          tempPresent: true,
        );
        final tempBefore = await File(seeded.tempPath).readAsBytes();
        await env.service.recover();
        final job = (await env.job(seeded.jobId))!;
        expect(job.state, 'replacing');
        expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        expect(await env.targetFile.readAsBytes(), <int>[4, 5, 6]);
        expect(await File(seeded.backupPath).readAsBytes(), <int>[7, 8, 9]);
        expect(await File(seeded.tempPath).readAsBytes(), tempBefore);
        expect(await env.version(), 1);
      },
    );

    test('target missing + no backup: ambiguous', () async {
      final env = await TagWriteTestEnv.create();
      final seeded = await seedTagJob(
        env,
        state: 'replacing',
        targetDeleted: true,
        backupPresent: false,
        tempPresent: true,
      );
      await env.service.recover();
      final job = (await env.job(seeded.jobId))!;
      expect(job.state, 'replacing');
      expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
      expect(await env.targetFile.exists(), isFalse);
      expect(File(seeded.tempPath).existsSync(), isTrue);
    });

    test('target original + unknown backup: ambiguous, no cleanup', () async {
      final env = await TagWriteTestEnv.create();
      final before = await env.targetFile.readAsBytes();
      final seeded = await seedTagJob(
        env,
        state: 'replacing',
        targetWritten: false,
        backupPresent: true,
        backupBytesOverride: Uint8List.fromList(const <int>[1, 2]),
        tempPresent: true,
      );
      final tempBefore = await File(seeded.tempPath).readAsBytes();
      await env.service.recover();
      final job = (await env.job(seeded.jobId))!;
      expect(job.state, 'replacing');
      expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
      expect(await env.targetFile.readAsBytes(), before);
      expect(await File(seeded.backupPath).readAsBytes(), <int>[1, 2]);
      expect(await File(seeded.tempPath).readAsBytes(), tempBefore);
    });

    test(
      'replacing target written while DB already new normalizes through finalizing',
      () async {
        final env = await TagWriteTestEnv.create(inMemory: false);
        final seeded = await seedTagJob(
          env,
          state: 'replacing',
          fields: const <String, String?>{'title': 'DB Already New'},
          targetWritten: true,
          backupPresent: true,
          tempPresent: true,
        );
        await _execSql(
          env,
          "UPDATE tracks SET metadata_version = 2, content_sha256 = '${seeded.writtenSha}' WHERE id = '${env.trackId}';",
        );
        await env.service.recover();
        final job = (await env.job(seeded.jobId))!;
        expect(job.state, 'completed');
        expect(job.recovered, 1);
        expect(await env.version(), 2);
        expect((await env.track()).title, 'Old Title');
        expect(File(seeded.backupPath).existsSync(), isFalse);
        expect(File(seeded.tempPath).existsSync(), isFalse);
      },
    );

    test(
      'replacing cover set materializes the cover cache from the stage',
      () async {
        final env = await TagWriteTestEnv.create();
        final stage = await env.makeStage(bytes: makeTestJpeg(seed: 41));
        final seeded = await seedTagJob(
          env,
          state: 'replacing',
          fields: const <String, String?>{'title': 'Cover Materialized'},
          coverAction: TagCoverAction.set,
          coverStageId: stage.stageId,
          targetWritten: true,
          backupPresent: true,
        );
        await env.service.recover();
        final job = (await env.job(seeded.jobId))!;
        expect(job.state, 'completed');
        expect(job.recovered, 1);
        final track = await env.track();
        expect(track.coverSha256, stage.sha256);
        expect(track.coverRelPath, '${stage.sha256}.jpg');
        expect(
          File(
            p.join(env.fixture.coverDir.path, '${stage.sha256}.jpg'),
          ).existsSync(),
          isTrue,
        );
        expect(await env.stage(stage.stageId), isNull);
        expect(
          File(p.join(env.stageDir.path, '${stage.stageId}.jpg')).existsSync(),
          isFalse,
        );
        expect(await env.version(), 2);
      },
    );

    test(
      'replacing cover set with missing stage and cache stays ambiguous before DB commit',
      () async {
        final env = await TagWriteTestEnv.create();
        final stage = await env.makeStage();
        final seeded = await seedTagJob(
          env,
          state: 'replacing',
          fields: const <String, String?>{'title': 'No Cover Source'},
          coverAction: TagCoverAction.set,
          coverStageId: stage.stageId,
          targetWritten: true,
          backupPresent: true,
        );
        final stageFile = File(
          p.join(env.stageDir.path, '${stage.stageId}.jpg'),
        );
        await stageFile.delete();
        await env.fixture.store.runExclusive(
          (tx) => tx.deleteCoverStage(stage.stageId),
        );
        final writtenTarget = await env.targetFile.readAsBytes();
        await env.service.recover();
        final job = (await env.job(seeded.jobId))!;
        expect(job.state, 'replacing');
        expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        expect(await env.version(), 1);
        expect((await env.track()).coverSha256, isNull);
        expect(await env.targetFile.readAsBytes(), writtenTarget);
        expect(File(seeded.backupPath).existsSync(), isTrue);
      },
    );
  });

  group('rolling_back recovery', () {
    test(
      'target written + original backup -> rolled_back, temp cleaned',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        final seeded = await seedTagJob(
          env,
          state: 'rolling_back',
          targetWritten: true,
          backupPresent: true,
          tempPresent: true,
        );
        await env.service.recover();
        var job = (await env.job(seeded.jobId))!;
        final updatedAt = DateTime.utc(2026, 1, 1, 12, 0, 0);
        expect(job.state, 'rolled_back');
        expect(job.recovered, 1);
        expect(job.errorCode, TagWriteErrorCodes.replaceFailed);
        expect(await env.targetFile.readAsBytes(), before);
        expect(await env.version(), 1);
        expect(File(seeded.backupPath).existsSync(), isFalse);
        expect(File(seeded.tempPath).existsSync(), isFalse);
        final terminalUpdatedAt = job.updatedAt;
        expect(terminalUpdatedAt.isAtSameMomentAs(updatedAt), isTrue);
        await env.service.recover();
        job = (await env.job(seeded.jobId))!;
        expect(job.state, 'rolled_back');
        expect(job.updatedAt, terminalUpdatedAt);
        await expectLater(
          env.service.apply(seeded.request),
          throwsA(isA<TagWriteIoException>()),
        );
      },
    );

    test(
      'target already original with leftover backup/temp completes rolled_back',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        final seeded = await seedTagJob(
          env,
          state: 'rolling_back',
          targetWritten: false,
          backupPresent: true,
          tempPresent: true,
        );
        await env.service.recover();
        final job = (await env.job(seeded.jobId))!;
        expect(job.state, 'rolled_back');
        expect(await env.targetFile.readAsBytes(), before);
        expect(File(seeded.backupPath).existsSync(), isFalse);
        expect(File(seeded.tempPath).existsSync(), isFalse);
      },
    );

    test(
      'target already original with no backup and temp residual completes rolled_back',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        final seeded = await seedTagJob(
          env,
          state: 'rolling_back',
          targetWritten: false,
          backupPresent: false,
          tempPresent: true,
        );
        await env.service.recover();
        final job = (await env.job(seeded.jobId))!;
        expect(job.state, 'rolled_back');
        expect(await env.targetFile.readAsBytes(), before);
        expect(File(seeded.tempPath).existsSync(), isFalse);
      },
    );

    test(
      'DB already new for a rolling_back job -> ambiguous, files preserved',
      () async {
        final env = await TagWriteTestEnv.create(inMemory: false);
        final seeded = await seedTagJob(
          env,
          state: 'rolling_back',
          targetWritten: true,
          backupPresent: true,
          tempPresent: true,
        );
        await _execSql(
          env,
          "UPDATE tracks SET metadata_version = 2 WHERE id = '${env.trackId}';",
        );
        final targetBefore = await env.targetFile.readAsBytes();
        final backupBefore = await File(seeded.backupPath).readAsBytes();
        await env.service.recover();
        final job = (await env.job(seeded.jobId))!;
        expect(job.state, 'rolling_back');
        expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        expect(await env.version(), 2);
        expect(await env.targetFile.readAsBytes(), targetBefore);
        expect(await File(seeded.backupPath).readAsBytes(), backupBefore);
        expect(File(seeded.tempPath).existsSync(), isTrue);
      },
    );

    test(
      'rolling_back target written with tampered backup -> ambiguous, no deletion',
      () async {
        final env = await TagWriteTestEnv.create();
        final seeded = await seedTagJob(
          env,
          state: 'rolling_back',
          targetWritten: true,
          backupPresent: true,
          backupBytesOverride: Uint8List.fromList(const <int>[9, 9]),
          tempPresent: true,
        );
        final targetBefore = await env.targetFile.readAsBytes();
        final tempBefore = await File(seeded.tempPath).readAsBytes();
        await env.service.recover();
        final job = (await env.job(seeded.jobId))!;
        expect(job.state, 'rolling_back');
        expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        expect(await env.targetFile.readAsBytes(), targetBefore);
        expect(await File(seeded.backupPath).readAsBytes(), <int>[9, 9]);
        expect(await File(seeded.tempPath).readAsBytes(), tempBefore);
      },
    );
  });

  group('finalizing recovery', () {
    test(
      'tampered target stays finalizing without deletion; restoring target completes',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        final request = env.request(
          baseVersion: await env.version(),
          fields: const <String, String?>{'title': 'Finalizing Target'},
        );
        final job = await _leaveFinalizing(env, request);
        expect(job.state, 'finalizing');
        final writtenBytes = await env.targetFile.readAsBytes();
        final backupBytes = await File(
          p.join(env.parentDir(), job.backupName),
        ).readAsBytes();
        expect(backupBytes, before);
        await env.targetFile.writeAsBytes(const <int>[1, 1, 1], flush: true);
        await env.service.recover();
        var after = (await env.job(job.id))!;
        expect(after.state, 'finalizing');
        expect(after.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        expect(await env.version(), 2);
        expect(await env.targetFile.readAsBytes(), <int>[1, 1, 1]);
        expect(
          await File(p.join(env.parentDir(), job.backupName)).readAsBytes(),
          backupBytes,
        );
        await env.targetFile.writeAsBytes(writtenBytes, flush: true);
        await env.service.recover();
        after = (await env.job(job.id))!;
        expect(after.state, 'completed');
        expect(after.errorCode, isNull);
        expect(after.recovered, 1);
        expect(await env.version(), 2);
        expect(
          File(p.join(env.parentDir(), job.backupName)).existsSync(),
          isFalse,
        );
      },
    );

    test(
      'tampered backup with residual temp/stage keeps everything; restoring backup completes',
      () async {
        final env = await TagWriteTestEnv.create(withCover: true);
        final stage = await env.makeStage(bytes: makeTestJpeg(seed: 51));
        final request = env.request(
          baseVersion: await env.version(),
          fields: const <String, String?>{'title': 'Finalizing Backup'},
          coverAction: TagCoverAction.set,
          stageId: stage.stageId,
        );
        final job = await _leaveFinalizing(env, request);
        final backupPath = p.join(env.parentDir(), job.backupName);
        final tempPath = p.join(env.parentDir(), job.tempName);
        final backupBytes = await File(backupPath).readAsBytes();
        await File(tempPath).writeAsBytes(const <int>[5, 5], flush: true);
        await File(backupPath).writeAsBytes(const <int>[9, 9, 9], flush: true);
        final writtenTarget = await env.targetFile.readAsBytes();
        await env.service.recover();
        var after = (await env.job(job.id))!;
        expect(after.state, 'finalizing');
        expect(after.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        expect(await env.version(), 2);
        expect(await env.targetFile.readAsBytes(), writtenTarget);
        expect(await File(backupPath).readAsBytes(), <int>[9, 9, 9]);
        expect(File(tempPath).existsSync(), isTrue);
        expect(
          File(p.join(env.stageDir.path, '${stage.stageId}.jpg')).existsSync(),
          isTrue,
        );
        await File(backupPath).writeAsBytes(backupBytes, flush: true);
        await env.service.recover();
        after = (await env.job(job.id))!;
        expect(after.state, 'completed');
        expect(after.recovered, 1);
        expect(await env.version(), 2);
        expect(File(backupPath).existsSync(), isFalse);
        expect(File(tempPath).existsSync(), isFalse);
        expect(
          File(p.join(env.stageDir.path, '${stage.stageId}.jpg')).existsSync(),
          isFalse,
        );
        expect(await env.stage(stage.stageId), isNull);
      },
    );
  });

  group('terminal cleanup and retention', () {
    test(
      'completed row cleanup removes verified own artifacts but never touches target',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        final stage = await env.makeStage();
        final seeded = await seedTagJob(
          env,
          state: 'completed',
          coverAction: TagCoverAction.set,
          coverStageId: stage.stageId,
          targetWritten: true,
          backupPresent: true,
          tempPresent: true,
        );
        final targetWrittenBytes = await env.targetFile.readAsBytes();
        await env.service.recover();
        final job = (await env.job(seeded.jobId))!;
        expect(job.state, 'completed');
        expect(await env.version(), 1);
        expect(await env.targetFile.readAsBytes(), targetWrittenBytes);
        expect(File(seeded.tempPath).existsSync(), isFalse);
        expect(File(seeded.backupPath).existsSync(), isFalse);
        expect(await env.stage(stage.stageId), isNull);
        expect(
          File(p.join(env.stageDir.path, '${stage.stageId}.jpg')).existsSync(),
          isFalse,
        );
        expect(targetWrittenBytes, isNot(equals(before)));
      },
    );

    test(
      'completed row with tampered backup keeps the backup and cleans temp',
      () async {
        final env = await TagWriteTestEnv.create();
        final seeded = await seedTagJob(
          env,
          state: 'completed',
          backupPresent: true,
          backupBytesOverride: Uint8List.fromList(const <int>[7, 7, 7]),
          tempPresent: true,
        );
        await env.service.recover();
        final job = (await env.job(seeded.jobId))!;
        expect(job.state, 'completed');
        expect(await File(seeded.backupPath).readAsBytes(), <int>[7, 7, 7]);
        expect(File(seeded.tempPath).existsSync(), isFalse);
      },
    );

    test(
      'failed and rolled_back terminal rows clean verified backup, temp and stage',
      () async {
        for (final state in <String>['failed', 'rolled_back']) {
          final env = await TagWriteTestEnv.create();
          final stage = await env.makeStage();
          final seeded = await seedTagJob(
            env,
            state: state,
            coverAction: TagCoverAction.set,
            coverStageId: stage.stageId,
            backupPresent: true,
            tempPresent: true,
          );
          await env.service.recover();
          final job = (await env.job(seeded.jobId))!;
          expect(job.state, state, reason: state);
          expect(File(seeded.tempPath).existsSync(), isFalse, reason: state);
          expect(File(seeded.backupPath).existsSync(), isFalse, reason: state);
          expect(await env.stage(stage.stageId), isNull, reason: state);
        }
      },
    );

    test(
      'terminal rows are pruned after 7 days while non-terminal rows are never pruned',
      () async {
        final env = await TagWriteTestEnv.create();
        final now = env.clock.now;
        final oldCompleted = await seedTagJob(
          env,
          state: 'completed',
          now: now.subtract(const Duration(days: 8)),
        );
        final recentFailed = await seedTagJob(
          env,
          state: 'failed',
          now: now.subtract(const Duration(days: 1)),
        );
        final oldPreparing = await seedTagJob(
          env,
          state: 'preparing',
          now: now.subtract(const Duration(days: 8)),
          tempPresent: true,
        );
        final deleted = await env.service.cleanupTerminalJobs(now: now);
        expect(deleted, 1);
        expect(await env.job(oldCompleted.jobId), isNull);
        expect(await env.job(recentFailed.jobId), isNotNull);
        expect(await env.job(oldPreparing.jobId), isNotNull);
        // recover still processes the old non-terminal row (and respects 7d for
        // the recent failed row).
        await env.service.recover();
        expect(await env.job(recentFailed.jobId), isNotNull);
        final afterPrepare = (await env.job(oldPreparing.jobId))!;
        expect(afterPrepare.state, 'failed');
      },
    );
  });

  group('malformed journals', () {
    test(
      'unknown state, bad JSON/fields/names/hash: no file operations, ambiguous',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        final cases = <Map<String, Object?>>[
          <String, Object?>{'state': 'mystery'},
          <String, Object?>{
            'state': 'replacing',
            'fieldsJsonOverride': '{not-json',
          },
          <String, Object?>{
            'state': 'replacing',
            'coverActionOverride': 'delete',
          },
          <String, Object?>{'state': 'replacing', 'targetVersionOverride': 99},
          <String, Object?>{'state': 'replacing', 'requestId': 'short'},
          <String, Object?>{'state': 'replacing', 'tempName': 'evil.tmp'},
          <String, Object?>{'state': 'replacing', 'backupName': '../evil.bak'},
          <String, Object?>{
            'state': 'replacing',
            'originalShaOverride': 'not-hex',
          },
        ];
        final seededRows = <TagWriteJobRow>[];
        final decoys = <String>[];
        final backupDecoys = <String>[];
        for (var i = 0; i < cases.length; i++) {
          final options = cases[i];
          final extra = await env.addTrack();
          final row = await seedRawJob(
            env,
            state: options['state'] as String,
            trackId: extra.id,
            requestId: options['requestId'] as String?,
            tempName: options['tempName'] as String?,
            backupName: options['backupName'] as String?,
            fieldsJsonOverride: options['fieldsJsonOverride'] as String?,
            coverActionOverride: options['coverActionOverride'] as String?,
            targetVersionOverride: options['targetVersionOverride'] as int?,
            originalShaOverride: options['originalShaOverride'] as String?,
          );
          seededRows.add(row);
          final decoyTemp = p.join(env.parentDir(), tagTempNameForJob(row.id));
          final decoyBackup = p.join(
            env.parentDir(),
            tagBackupNameForJob(row.id),
          );
          await File(decoyTemp).writeAsBytes(<int>[i, i + 1], flush: true);
          await File(
            decoyBackup,
          ).writeAsBytes(<int>[i + 2, i + 3], flush: true);
          decoys.add(decoyTemp);
          backupDecoys.add(decoyBackup);
        }
        await env.service.recover();
        for (var i = 0; i < seededRows.length; i++) {
          final row = (await env.job(seededRows[i].id))!;
          expect(
            row.errorCode,
            TagWriteErrorCodes.recoveryAmbiguous,
            reason: 'case $i',
          );
          expect(row.recovered, 1, reason: 'case $i');
          expect(File(decoys[i]).existsSync(), isTrue, reason: 'case $i');
          expect(File(backupDecoys[i]).existsSync(), isTrue, reason: 'case $i');
        }
        expect(await env.targetFile.readAsBytes(), before);
        expect(await env.version(), 1);
      },
    );
  });

  group('path boundary attacks', () {
    test(
      'absolute, traversal, backslash and empty relative paths are rejected without file operations',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        final rows = <TagWriteJobRow>[];
        final decoys = <String>[];
        final paths = <String>[
          'C:/outside/song.mp3',
          '../outside.mp3',
          r'album\song.mp3',
          '',
        ];
        for (var i = 0; i < paths.length; i++) {
          final extra = await env.addTrack();
          final row = await seedRawJob(
            env,
            state: 'replacing',
            trackId: extra.id,
            relativePath: paths[i],
          );
          rows.add(row);
          final decoy = p.join(env.parentDir(), tagTempNameForJob(row.id));
          await File(decoy).writeAsBytes(<int>[i, i], flush: true);
          decoys.add(decoy);
        }
        await env.service.recover();
        for (var i = 0; i < rows.length; i++) {
          final row = (await env.job(rows[i].id))!;
          expect(
            row.errorCode,
            TagWriteErrorCodes.recoveryAmbiguous,
            reason: 'path $i',
          );
          expect(row.state, 'replacing');
          expect(File(decoys[i]).existsSync(), isTrue, reason: 'path $i');
        }
        expect(await env.targetFile.readAsBytes(), before);
      },
    );

    test(
      'reparse-point root/parent, missing root and canonical escape are rejected',
      () async {
        final cases =
            <String, Future<void> Function(TagWriteTestEnv, TagWriteJobRow)>{
              'reparse root': (env, row) async {
                env.platform.reparsePaths.add(testKey(env.root.path));
              },
              'reparse parent': (env, row) async {
                env.platform.reparsePaths.add(
                  testKey(env.targetFile.parent.path),
                );
              },
              'root probe failure': (env, row) async {
                env.platform.probeFailures.add(testKey(env.root.path));
              },
              'canonical escape': (env, row) async {
                final outside = Directory(
                  p.join(env.fixture.tempDir.path, 'outside'),
                )..createSync(recursive: true);
                env.platform.canonicalOverrides[testKey(
                      env.targetFile.parent.path,
                    )] =
                    outside.path;
              },
            };
        for (final entry in cases.entries) {
          final env = await TagWriteTestEnv.create();
          final before = await env.targetFile.readAsBytes();
          final extra = await env.addTrack();
          final row = await seedRawJob(
            env,
            state: 'replacing',
            trackId: extra.id,
          );
          final decoyTemp = p.join(env.parentDir(), tagTempNameForJob(row.id));
          await File(decoyTemp).writeAsBytes(const <int>[1, 2, 3], flush: true);
          await entry.value(env, row);
          await env.service.recover();
          final checked = (await env.job(row.id))!;
          expect(
            checked.errorCode,
            TagWriteErrorCodes.recoveryAmbiguous,
            reason: entry.key,
          );
          expect(File(decoyTemp).existsSync(), isTrue, reason: entry.key);
          expect(await env.targetFile.readAsBytes(), before, reason: entry.key);
        }
      },
    );

    test(
      'missing root row: ambiguous without touching the decoy temp file',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        final extra = await env.addTrack();
        final row = await seedRawJob(
          env,
          state: 'replacing',
          trackId: extra.id,
          rootId: 'missing-root-id',
        );
        final decoyTemp = p.join(env.parentDir(), tagTempNameForJob(row.id));
        await File(decoyTemp).writeAsBytes(const <int>[1, 2, 3], flush: true);
        await env.service.recover();
        final checked = (await env.job(row.id))!;
        expect(checked.state, 'replacing');
        expect(checked.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        expect(File(decoyTemp).existsSync(), isTrue);
        expect(await env.targetFile.readAsBytes(), before);
      },
    );
  });
}
