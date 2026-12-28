import 'dart:io';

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

void main() {
  group('writeTemp failures', () {
    test(
      'platform IO errors fail the job, clean temp and leave target/DB unchanged',
      () async {
        const codes = <String>[
          TagWriteErrorCodes.accessDenied,
          TagWriteErrorCodes.diskFull,
          TagWriteErrorCodes.copyFailed,
          TagWriteErrorCodes.tagWriteFailed,
          TagWriteErrorCodes.readbackMismatch,
          TagWriteErrorCodes.fsError,
          'UNKNOWN_PLATFORM_CODE',
        ];
        for (final code in codes) {
          final env = await TagWriteTestEnv.create();
          final before = await env.targetFile.readAsBytes();
          env.platform.writeTempErrorCode = code;
          await expectLater(
            env.service.apply(
              env.request(
                baseVersion: await env.version(),
                fields: const {'title': 'Fail'},
              ),
            ),
            throwsA(
              isA<TagWriteIoException>().having((e) => e.code, 'code', code),
            ),
            reason: code,
          );
          final jobs = await env.jobs();
          expect(jobs, hasLength(1));
          expect(jobs.single.state, 'failed');
          expect(jobs.single.errorCode, code);
          expect(jobs.single.terminalAt, isNotNull);
          final job = jobs.single;
          expect(
            File(p.join(env.parentDir(), job.tempName)).existsSync(),
            isFalse,
          );
          expect(env.platform.replaceCalls, 0);
          expect(await env.version(), 1);
          expect(await env.targetFile.readAsBytes(), before);
        }
      },
    );

    test(
      'platform validation errors stay validation errors and replay identically',
      () async {
        for (final code in <String>[
          TagWriteErrorCodes.invalidFields,
          TagWriteErrorCodes.coverInvalid,
          TagWriteErrorCodes.coverTooLarge,
          TagWriteErrorCodes.unsupportedCover,
        ]) {
          final env = await TagWriteTestEnv.create();
          env.platform.writeTempErrorCode = code;
          final request = env.request(
            baseVersion: await env.version(),
            fields: const {'title': 'Bad'},
          );
          await expectLater(
            env.service.apply(request),
            throwsA(
              isA<TagWriteValidationException>().having(
                (e) => e.code,
                'code',
                code,
              ),
            ),
            reason: code,
          );
          expect((await env.jobs()).single.errorCode, code);
          await expectLater(
            env.service.apply(request),
            throwsA(
              isA<TagWriteValidationException>().having(
                (e) => e.code,
                'code',
                code,
              ),
            ),
          );
          expect(env.platform.writeTempCalls, 1);
        }
      },
    );

    test(
      'platform capability error during writeTemp maps to NOT_WRITABLE',
      () async {
        final env = await TagWriteTestEnv.create();
        env.platform.writeTempErrorCode = TagWriteErrorCodes.encodingSuspected;
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'X'},
            ),
          ),
          throwsA(
            isA<TagWriteConflictException>()
                .having((e) => e.code, 'code', TagWriteErrorCodes.notWritable)
                .having(
                  (e) => e.reason,
                  'reason',
                  TagWriteErrorCodes.encodingSuspected,
                ),
          ),
        );
        expect((await env.jobs()).single.state, 'failed');
      },
    );

    test(
      'failure after temp write removes the temp and releases the stage for reuse',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        final stage = await env.makeStage();
        env.platform.writeTempErrorCode = TagWriteErrorCodes.readbackMismatch;
        env.platform.writeTempFailAfterWrite = true;
        final failedRequest = env.request(
          baseVersion: await env.version(),
          fields: const {'title': 'Retry'},
          coverAction: TagCoverAction.set,
          stageId: stage.stageId,
        );
        await expectLater(
          env.service.apply(failedRequest),
          throwsA(isA<TagWriteIoException>()),
        );
        final failedJob = (await env.jobs()).single;
        expect(failedJob.state, 'failed');
        expect(
          File(p.join(env.parentDir(), failedJob.tempName)).existsSync(),
          isFalse,
        );
        final stageAfter = await env.stage(stage.stageId);
        expect(stageAfter, isNotNull);
        expect(stageAfter!.claimedByJobId, isNull);
        expect(
          File(p.join(env.stageDir.path, '${stage.stageId}.jpg')).existsSync(),
          isTrue,
        );
        expect(await env.version(), 1);
        expect(await env.targetFile.readAsBytes(), before);
        // The released stage can be reused by a new request.
        env.platform
          ..writeTempErrorCode = null
          ..writeTempFailAfterWrite = false;
        final result = await env.service.apply(
          env.request(
            baseVersion: await env.version(),
            fields: const {'title': 'Retry'},
            coverAction: TagCoverAction.set,
            stageId: stage.stageId,
          ),
        );
        expect(result.snapshot.metadataVersion, 2);
        expect(result.snapshot.fields['title'], 'Retry');
      },
    );

    test(
      'pre-replace temp and stage clean up when the writeTemp hook throws a generic error',
      () async {
        final env = await TagWriteTestEnv.create();
        final stage = await env.makeStage();
        env.platform.afterWriteTempHook = () async {
          throw StateError('boom');
        };
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'Boom'},
              coverAction: TagCoverAction.set,
              stageId: stage.stageId,
            ),
          ),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.fsError,
            ),
          ),
        );
        final job = (await env.jobs()).single;
        expect(job.state, 'failed');
        expect(job.errorCode, TagWriteErrorCodes.fsError);
        expect(
          File(p.join(env.parentDir(), job.tempName)).existsSync(),
          isFalse,
        );
        final stageAfter = await env.stage(stage.stageId);
        expect(stageAfter!.claimedByJobId, isNull);
        expect(await env.version(), 1);
      },
    );

    test(
      'original hash failure before job creation leaves no journal or temp',
      () async {
        final fixedId = testUuidV4();
        final env = await TagWriteTestEnv.create(jobIdGenerator: () => fixedId);
        final before = await env.targetFile.readAsBytes();
        env.platform
          ..shaFailCode = TagWriteErrorCodes.accessDenied
          ..shaFailOnCallByPath[testKey(env.targetFile.path)] = 1;
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'Hash Preflight Fail'},
            ),
          ),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.accessDenied,
            ),
          ),
        );
        expect(await env.jobs(), isEmpty);
        expect(await env.targetFile.readAsBytes(), before);
        expect(
          File(
            p.join(env.parentDir(), tagTempNameForJob(fixedId)),
          ).existsSync(),
          isFalse,
        );
        expect(
          File(
            p.join(env.parentDir(), tagBackupNameForJob(fixedId)),
          ).existsSync(),
          isFalse,
        );
        expect(await env.version(), 1);
      },
    );
  });

  group('temporary result verification', () {
    test(
      'wrong hash, fields, cover action, size or missing temp -> READBACK_MISMATCH',
      () async {
        final cases = <String, void Function(TagWriteTestEnv)>{
          'wrong hash': (env) {
            env.platform.writeTempResultMutator = (r) => TagWriteTempResult(
              writtenSha256: '0' * 64,
              sizeBytes: r.sizeBytes,
              format: r.format,
              changedFields: r.changedFields,
              coverAction: r.coverAction,
            );
          },
          'wrong changed fields': (env) {
            env.platform.writeTempResultMutator = (r) => TagWriteTempResult(
              writtenSha256: r.writtenSha256,
              sizeBytes: r.sizeBytes,
              format: r.format,
              changedFields: const <String>['artist'],
              coverAction: r.coverAction,
            );
          },
          'wrong cover action': (env) {
            env.platform.writeTempResultMutator = (r) => TagWriteTempResult(
              writtenSha256: r.writtenSha256,
              sizeBytes: r.sizeBytes,
              format: r.format,
              changedFields: r.changedFields,
              coverAction: 'remove',
            );
          },
          'wrong size': (env) {
            env.platform.writeTempResultMutator = (r) => TagWriteTempResult(
              writtenSha256: r.writtenSha256,
              sizeBytes: r.sizeBytes + 1,
              format: r.format,
              changedFields: r.changedFields,
              coverAction: r.coverAction,
            );
          },
          'missing temp file': (env) {
            env.platform.writeTempSkipTempFile = true;
          },
        };
        for (final entry in cases.entries) {
          final env = await TagWriteTestEnv.create();
          final before = await env.targetFile.readAsBytes();
          entry.value(env);
          await expectLater(
            env.service.apply(
              env.request(
                baseVersion: await env.version(),
                fields: const {'title': 'Bad Result'},
              ),
            ),
            throwsA(
              isA<TagWriteIoException>().having(
                (e) => e.code,
                'code',
                TagWriteErrorCodes.readbackMismatch,
              ),
            ),
            reason: entry.key,
          );
          final job = (await env.jobs()).single;
          expect(job.state, 'failed', reason: entry.key);
          expect(
            job.errorCode,
            TagWriteErrorCodes.readbackMismatch,
            reason: entry.key,
          );
          expect(await env.version(), 1, reason: entry.key);
          expect(await env.targetFile.readAsBytes(), before, reason: entry.key);
          expect(
            File(p.join(env.parentDir(), job.tempName)).existsSync(),
            isFalse,
            reason: entry.key,
          );
        }
      },
    );

    test(
      'wrong written cover for set or leftover cover for remove -> READBACK_MISMATCH',
      () async {
        final env = await TagWriteTestEnv.create();
        final stage = await env.makeStage();
        final before = await env.targetFile.readAsBytes();
        final wrongCover = makeTestJpeg(seed: 77);
        env.platform.readWrittenCoverOverride = (_) async => wrongCover;
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'Cover Bad'},
              coverAction: TagCoverAction.set,
              stageId: stage.stageId,
            ),
          ),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.readbackMismatch,
            ),
          ),
        );
        expect(await env.version(), 1);
        expect(await env.targetFile.readAsBytes(), before);
        final stageRow = await env.stage(stage.stageId);
        expect(stageRow!.claimedByJobId, isNull);
        final setJob = (await env.jobs()).single;
        expect(setJob.state, 'failed');
        expect(
          File(p.join(env.parentDir(), setJob.tempName)).existsSync(),
          isFalse,
        );

        final env2 = await TagWriteTestEnv.create(withCover: true);
        env2.platform.readWrittenCoverOverride = (_) async => wrongCover;
        await expectLater(
          env2.service.apply(
            env2.request(
              baseVersion: await env2.version(),
              fields: const {'title': 'Cover Still There'},
              coverAction: TagCoverAction.remove,
            ),
          ),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.readbackMismatch,
            ),
          ),
        );
        expect(await env2.version(), 1);
        expect((await env2.track()).coverSha256, isNotNull);
      },
    );

    test(
      'readWrittenCover platform error fails the job and cleans temp',
      () async {
        final env = await TagWriteTestEnv.create();
        env.platform.readWrittenCoverErrorCode = TagWriteErrorCodes.fsError;
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'X'},
            ),
          ),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.fsError,
            ),
          ),
        );
        final job = (await env.jobs()).single;
        expect(job.state, 'failed');
        expect(
          File(p.join(env.parentDir(), job.tempName)).existsSync(),
          isFalse,
        );
        expect(await env.version(), 1);
      },
    );

    test(
      'independent temp hash failure still cleans temp and marks the job failed',
      () async {
        final fixedId = testUuidV4();
        final env = await TagWriteTestEnv.create(jobIdGenerator: () => fixedId);
        final tempPath = p.join(env.parentDir(), tagTempNameForJob(fixedId));
        env.platform.shaFailOnCallByPath[testKey(tempPath)] = 1;
        final before = await env.targetFile.readAsBytes();
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'Hash Fail'},
            ),
          ),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.fsError,
            ),
          ),
        );
        final job = (await env.jobs()).single;
        expect(job.state, 'failed');
        expect(job.errorCode, TagWriteErrorCodes.fsError);
        expect(File(tempPath).existsSync(), isFalse);
        expect(await env.targetFile.readAsBytes(), before);
        expect(await env.version(), 1);
      },
    );
  });

  group('replace outcome classification', () {
    test(
      'ReplaceFileW failure codes are mapped but target state decides the outcome',
      () async {
        final cases = <int, String>{
          5: TagWriteErrorCodes.accessDenied,
          32: TagWriteErrorCodes.accessDenied,
          17: TagWriteErrorCodes.crossVolume,
          183: TagWriteErrorCodes.replaceFailed,
          1175: TagWriteErrorCodes.crossVolume,
          1176: TagWriteErrorCodes.replaceFailed,
          1177: TagWriteErrorCodes.replaceFailed,
          0: TagWriteErrorCodes.replaceFailed,
        };
        for (final entry in cases.entries) {
          final env = await TagWriteTestEnv.create();
          final before = await env.targetFile.readAsBytes();
          env.platform
            ..replaceMode = FakeReplaceMode.failLeaveOriginal
            ..replaceWin32Code = entry.key;
          await expectLater(
            env.service.apply(
              env.request(
                baseVersion: await env.version(),
                fields: const {'title': 'Replace Fail'},
              ),
            ),
            throwsA(
              isA<TagWriteIoException>().having(
                (e) => e.code,
                'code',
                entry.value,
              ),
            ),
            reason: 'win32 ${entry.key}',
          );
          final job = (await env.jobs()).single;
          expect(job.state, 'failed', reason: 'win32 ${entry.key}');
          expect(job.errorCode, entry.value);
          expect(await env.version(), 1);
          expect(await env.targetFile.readAsBytes(), before);
          expect(
            File(p.join(env.parentDir(), job.tempName)).existsSync(),
            isFalse,
          );
          expect(
            File(p.join(env.parentDir(), job.backupName)).existsSync(),
            isFalse,
          );
        }
      },
    );

    test(
      'a success return code with untouched target is still failed',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        env.platform.replaceMode = FakeReplaceMode.noOpSuccess;
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'Lie'},
            ),
          ),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.replaceFailed,
            ),
          ),
        );
        expect(await env.version(), 1);
        expect(await env.targetFile.readAsBytes(), before);
        final job = (await env.jobs()).single;
        expect(job.state, 'failed');
        expect(job.errorCode, TagWriteErrorCodes.replaceFailed);
      },
    );

    test(
      'failure to read target hash after replace rolls back from the original backup',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        // Call 1 is the original hash; call 2 is post-replace classification.
        env.platform.shaFailOnCallByPath[testKey(env.targetFile.path)] = 2;
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'Unreadable Target'},
            ),
          ),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.replaceFailed,
            ),
          ),
        );
        final job = (await env.jobs()).single;
        expect(job.state, 'rolled_back');
        expect(await env.targetFile.readAsBytes(), before);
        expect(await env.version(), 1);
        expect(
          File(p.join(env.parentDir(), job.tempName)).existsSync(),
          isFalse,
        );
        expect(
          File(p.join(env.parentDir(), job.backupName)).existsSync(),
          isFalse,
        );
      },
    );

    test(
      'a platform exception with target written is ignored (forward roll)',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        env.platform
          ..replaceMode = FakeReplaceMode.performThenThrow
          ..replaceErrorCode = TagWriteErrorCodes.accessDenied;
        final result = await env.service.apply(
          env.request(
            baseVersion: await env.version(),
            fields: const {'title': 'Won Anyway'},
          ),
        );
        expect(result.snapshot.metadataVersion, 2);
        expect(result.snapshot.fields['title'], 'Won Anyway');
        expect(await env.version(), 2);
        expect(await env.targetFile.readAsBytes(), isNot(equals(before)));
        final job = (await env.jobs()).single;
        expect(job.state, 'completed');
        expect(job.errorCode, isNull);
      },
    );

    test(
      'throw before action leaves original target and fails the job',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        env.platform
          ..replaceMode = FakeReplaceMode.throwBeforeAction
          ..replaceErrorCode = TagWriteErrorCodes.accessDenied;
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'Throw'},
            ),
          ),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.accessDenied,
            ),
          ),
        );
        expect(await env.version(), 1);
        expect(await env.targetFile.readAsBytes(), before);
        expect((await env.jobs()).single.state, 'failed');
      },
    );

    test(
      'unknown target with original backup rolls back and records rolled_back',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        env.platform
          ..replaceMode = FakeReplaceMode.custom
          ..replaceCustom = (target, temp, backup) async {
            await env.platform.performReplace(target, temp, backup);
            await File(target).writeAsBytes(const <int>[4, 5, 6], flush: true);
            return const TagReplaceOutcome(succeeded: false, win32Code: 183);
          };
        final request = env.request(
          baseVersion: await env.version(),
          fields: const {'title': 'Rollback Me'},
        );
        await expectLater(
          env.service.apply(request),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.replaceFailed,
            ),
          ),
        );
        expect(await env.targetFile.readAsBytes(), before);
        expect(await env.version(), 1);
        final job = (await env.jobs()).single;
        expect(job.state, 'rolled_back');
        expect(job.errorCode, TagWriteErrorCodes.replaceFailed);
        expect(
          File(p.join(env.parentDir(), job.backupName)).existsSync(),
          isFalse,
        );
        expect(
          File(p.join(env.parentDir(), job.tempName)).existsSync(),
          isFalse,
        );
        // Replay of a rolled_back job returns the stored failure.
        await expectLater(
          env.service.apply(request),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.replaceFailed,
            ),
          ),
        );
        expect(await env.version(), 1);
      },
    );

    test('missing target with original backup rolls back', () async {
      final env = await TagWriteTestEnv.create();
      final before = await env.targetFile.readAsBytes();
      env.platform
        ..replaceMode = FakeReplaceMode.custom
        ..replaceCustom = (target, temp, backup) async {
          await env.platform.performReplace(target, temp, backup);
          await File(target).delete();
          return const TagReplaceOutcome(succeeded: false, win32Code: 183);
        };
      await expectLater(
        env.service.apply(
          env.request(
            baseVersion: await env.version(),
            fields: const {'title': 'Deleted Target'},
          ),
        ),
        throwsA(isA<TagWriteIoException>()),
      );
      expect(await env.targetFile.readAsBytes(), before);
      expect(await env.version(), 1);
      final job = (await env.jobs()).single;
      expect(job.state, 'rolled_back');
    });

    test(
      'unknown target with tampered backup stays ambiguous and deletes nothing',
      () async {
        final env = await TagWriteTestEnv.create();
        env.platform
          ..replaceMode = FakeReplaceMode.custom
          ..replaceCustom = (target, temp, backup) async {
            await env.platform.performReplace(target, temp, backup);
            await File(target).writeAsBytes(const <int>[4, 5, 6], flush: true);
            await File(backup).writeAsBytes(const <int>[7, 8, 9], flush: true);
            return const TagReplaceOutcome(succeeded: false, win32Code: 183);
          };
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'Ambiguous'},
            ),
          ),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.recoveryAmbiguous,
            ),
          ),
        );
        final job = (await env.jobs()).single;
        expect(job.state, 'replacing');
        expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        expect(await env.version(), 1);
        final backupPath = p.join(env.parentDir(), job.backupName);
        expect(await env.targetFile.readAsBytes(), <int>[4, 5, 6]);
        expect(await File(backupPath).readAsBytes(), <int>[7, 8, 9]);
      },
    );

    test('missing target and missing backup stays ambiguous', () async {
      final env = await TagWriteTestEnv.create();
      env.platform
        ..replaceMode = FakeReplaceMode.custom
        ..replaceCustom = (target, temp, backup) async {
          await env.platform.performReplace(target, temp, backup);
          await File(target).delete();
          await File(backup).delete();
          return const TagReplaceOutcome(succeeded: false, win32Code: 183);
        };
      await expectLater(
        env.service.apply(
          env.request(
            baseVersion: await env.version(),
            fields: const {'title': 'Lost'},
          ),
        ),
        throwsA(
          isA<TagWriteIoException>().having(
            (e) => e.code,
            'code',
            TagWriteErrorCodes.recoveryAmbiguous,
          ),
        ),
      );
      final job = (await env.jobs()).single;
      expect(job.state, 'replacing');
      expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
      expect(await env.targetFile.exists(), isFalse);
      expect(await env.version(), 1);
    });

    test(
      'failed rollback stays rolling_back and a later recover converges',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        env.platform
          ..replaceMode = FakeReplaceMode.custom
          ..replaceCustom = (target, temp, backup) async {
            await env.platform.performReplace(target, temp, backup);
            await File(target).writeAsBytes(const <int>[4, 5, 6], flush: true);
            return const TagReplaceOutcome(succeeded: false, win32Code: 183);
          }
          ..rollbackReturnFalse = true;
        final request = env.request(
          baseVersion: await env.version(),
          fields: const {'title': 'Pending Rollback'},
        );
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
        var job = (await env.jobs()).single;
        expect(job.state, 'rolling_back');
        expect(await env.version(), 1);
        expect(await env.targetFile.readAsBytes(), <int>[4, 5, 6]);
        expect(
          await File(p.join(env.parentDir(), job.backupName)).exists(),
          isTrue,
        );
        env.platform.rollbackReturnFalse = false;
        await env.service.recover();
        job = (await env.jobs()).single;
        expect(job.state, 'rolled_back');
        expect(job.recovered, 1);
        expect(await env.targetFile.readAsBytes(), before);
        expect(
          await File(p.join(env.parentDir(), job.backupName)).exists(),
          isFalse,
        );
        expect(await env.version(), 1);
        await expectLater(
          env.service.apply(request),
          throwsA(isA<TagWriteIoException>()),
        );
      },
    );

    test(
      'post-commit cleanup failure leaves finalizing; recover completes without another version bump',
      () async {
        final env = await TagWriteTestEnv.create(withCover: true);
        final before = await env.targetFile.readAsBytes();
        final stage = await env.makeStage(bytes: makeTestJpeg(seed: 31));
        final originalCoverRel = (await env.track()).coverRelPath!;
        // Target hash calls: 1 original, 2 post-replace classification,
        // 3 forward-roll target verification, 4 cleanup verification.
        env.platform.shaFailOnCallByPath[testKey(env.targetFile.path)] = 4;
        final request = env.request(
          baseVersion: await env.version(),
          fields: const {'title': 'Committed But Dirty'},
          coverAction: TagCoverAction.set,
          stageId: stage.stageId,
        );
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
        expect(await env.version(), 2);
        var job = (await env.jobs()).single;
        expect(job.state, 'finalizing');
        expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        expect(
          File(p.join(env.parentDir(), job.backupName)).existsSync(),
          isTrue,
        );
        expect(
          File(p.join(env.stageDir.path, '${stage.stageId}.jpg')).existsSync(),
          isTrue,
        );
        expect(
          File(
            p.join(env.fixture.coverDir.path, originalCoverRel),
          ).existsSync(),
          isFalse,
        );
        expect(await env.targetFile.readAsBytes(), isNot(equals(before)));
        env.platform.shaFailOnCallByPath.clear();
        await env.service.recover();
        job = (await env.jobs()).single;
        expect(job.state, 'completed');
        expect(job.recovered, 1);
        expect(job.errorCode, isNull);
        expect(await env.version(), 2);
        expect(
          File(p.join(env.parentDir(), job.backupName)).existsSync(),
          isFalse,
        );
        expect(
          File(p.join(env.stageDir.path, '${stage.stageId}.jpg')).existsSync(),
          isFalse,
        );
        expect(await env.stage(stage.stageId), isNull);
        final replay = await env.service.apply(request);
        expect(replay.replayed, isTrue);
        expect(replay.snapshot.metadataVersion, 2);
        expect(replay.snapshot.fields['title'], 'Committed But Dirty');
        expect(env.platform.writeTempCalls, 1);
      },
    );

    test(
      'post-commit target identity change blocks completion (P3-1); restoring identity completes',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        // Identity calls: 1 preflight, 2 before replace, 3 classification,
        // 4 forward-roll verification, 5 post-commit cleanup verification.
        env.platform.identityRotateOnCallByPath[testKey(env.targetFile.path)] =
            5;
        final request = env.request(
          baseVersion: await env.version(),
          fields: const {'title': 'Identity Changed'},
        );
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
        var job = (await env.jobs()).single;
        expect(job.state, 'finalizing');
        expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        expect(await env.version(), 2);
        expect(job.finalVolumeSerialHex, isNotNull);
        expect(job.finalFileIdHex, isNotNull);
        final backupPath = p.join(env.parentDir(), job.backupName);
        expect(await File(backupPath).readAsBytes(), before);
        final rotated = env.platform.identities[testKey(env.targetFile.path)]!;
        expect(rotated.fileIdHex, isNot(job.finalFileIdHex));
        env.platform.identities[testKey(env.targetFile.path)] = FileIdentity(
          volumeSerialHex: job.finalVolumeSerialHex!,
          fileIdHex: job.finalFileIdHex!,
        );
        await env.service.recover();
        job = (await env.jobs()).single;
        expect(job.state, 'completed');
        expect(job.recovered, 1);
        expect(job.errorCode, isNull);
        expect(await env.version(), 2);
        expect(await File(backupPath).exists(), isFalse);
      },
    );
  });

  group('database failures and races', () {
    test(
      'SQLite commit failure leaves replacing + RECOVERY_AMBIGUOUS; recovery completes after fix',
      () async {
        final env = await TagWriteTestEnv.create(inMemory: false);
        final before = await env.targetFile.readAsBytes();
        await _execSql(
          env,
          "CREATE TRIGGER fail_track_update BEFORE UPDATE ON tracks "
          "BEGIN SELECT RAISE(ABORT, 'injected'); END;",
        );
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'DB Down'},
            ),
          ),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.dbError,
            ),
          ),
        );
        var job = (await env.jobs()).single;
        expect(job.state, 'replacing');
        expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        expect(await env.version(), 1);
        expect((await env.track()).title, 'Old Title');
        expect(await env.targetFile.readAsBytes(), isNot(equals(before)));
        final backupPath = p.join(env.parentDir(), job.backupName);
        expect(File(backupPath).existsSync(), isTrue);
        expect(await File(backupPath).readAsBytes(), before);
        await _execSql(env, 'DROP TRIGGER fail_track_update;');
        await env.service.recover();
        job = (await env.jobs()).single;
        expect(job.state, 'completed');
        expect(job.recovered, 1);
        expect(job.errorCode, isNull);
        expect(await env.version(), 2);
        expect((await env.track()).title, 'DB Down');
        expect(File(backupPath).existsSync(), isFalse);
      },
    );

    test(
      'version change during replace fails closed; recover after restoring version completes',
      () async {
        final env = await TagWriteTestEnv.create(inMemory: false);
        env.platform
          ..replaceMode = FakeReplaceMode.custom
          ..replaceCustom = (target, temp, backup) async {
            await env.platform.performReplace(target, temp, backup);
            final db = AppDatabase(
              NativeDatabase(File(env.fixture.databasePath)),
            );
            try {
              await db.customStatement(
                'UPDATE tracks SET metadata_version = metadata_version + 1 WHERE id = ?',
                <Object?>[env.trackId],
              );
            } finally {
              await db.close();
            }
            return const TagReplaceOutcome(succeeded: true, win32Code: 0);
          };
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'Raced'},
            ),
          ),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.recoveryAmbiguous,
            ),
          ),
        );
        var job = (await env.jobs()).single;
        expect(job.state, 'replacing');
        expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        // The external writer advanced metadata_version; this service did not
        // overwrite the track row and kept the original backup.
        expect(await env.version(), 2);
        expect((await env.track()).title, 'Old Title');
        final backupPath = p.join(env.parentDir(), job.backupName);
        expect(File(backupPath).existsSync(), isTrue);
        final db = AppDatabase(NativeDatabase(File(env.fixture.databasePath)));
        try {
          await db.customStatement(
            'UPDATE tracks SET metadata_version = 1 WHERE id = ?',
            <Object?>[env.trackId],
          );
        } finally {
          await db.close();
        }
        env.platform.replaceMode = FakeReplaceMode.normal;
        await env.service.recover();
        job = (await env.jobs()).single;
        expect(job.state, 'completed');
        expect(job.recovered, 1);
        expect(await env.version(), 2);
        expect((await env.track()).title, 'Raced');
        expect(File(backupPath).existsSync(), isFalse);
      },
    );
  });
}
