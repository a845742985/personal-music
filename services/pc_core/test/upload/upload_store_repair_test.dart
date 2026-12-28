import 'package:pc_core/pc_core.dart';
import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import 'upload_service_test_utils.dart';

void main() {
  group('LibraryStore upload repair APIs', () {
    Future<UploadTask> createTask(
      UploadTestFixture f, {
      String requestId = 'req-store-0001',
      String fileName = 'song.mp3',
      int size = 6,
    }) async {
      final created = await f.store.createUploadTask(
        requestId: requestId,
        fileName: fileName,
        sizeBytes: size,
        sha256: uploadSha256(uploadBytes(size)),
        destinationRootId: f.root.id,
        destinationRelDir: '',
        now: f.clock.now,
      );
      return created.task;
    }

    test(
      'repairUploadTaskOffset lowers the offset and enforces invariants',
      () async {
        final f = await createUploadTestFixture();
        final task = await createTask(f);
        var updated = await f.store.updateUploadTaskOffset(
          task.id,
          expectedOffset: 0,
          newOffset: 5,
          now: f.clock.now,
        );
        expect(updated.offsetBytes, 5);
        updated = await f.store.repairUploadTaskOffset(
          task.id,
          offsetBytes: 2,
          now: f.clock.now,
        );
        expect(updated.offsetBytes, 2);
        expect(updated.state, UploadTaskState.receiving);
        expect(updated.expiresAt, f.clock.now.add(const Duration(hours: 24)));
        final preserved = f.clock.now.add(const Duration(hours: 5));
        updated = await f.store.repairUploadTaskOffset(
          task.id,
          offsetBytes: 2,
          now: f.clock.now,
          expiresAt: preserved,
        );
        expect(updated.offsetBytes, 2);
        expect(updated.expiresAt, preserved);
        for (final invalid in <int>[-1, 3, 7]) {
          await expectLater(
            f.store.repairUploadTaskOffset(
              task.id,
              offsetBytes: invalid,
              now: f.clock.now,
            ),
            throwsA(
              isA<UploadException>().having(
                (e) => e.code,
                'code',
                UploadErrorCode.invalidUploadTask,
              ),
            ),
          );
        }
        await expectLater(
          f.store.repairUploadTaskOffset(
            '00000000-0000-4000-8000-000000000000',
            offsetBytes: 0,
          ),
          throwsA(
            isA<UploadException>().having(
              (e) => e.code,
              'code',
              UploadErrorCode.uploadTaskNotFound,
            ),
          ),
        );
        await f.store.abortUploadTask(task.id, now: f.clock.now);
        await expectLater(
          f.store.repairUploadTaskOffset(task.id, offsetBytes: 0),
          throwsA(
            isA<UploadException>().having(
              (e) => e.code,
              'code',
              UploadErrorCode.uploadStateConflict,
            ),
          ),
        );
      },
    );

    test(
      'updateUploadTaskMergingTarget retargets only merging tasks',
      () async {
        final f = await createUploadTestFixture();
        final task = await createTask(f, size: 6, fileName: 'song.mp3');
        await f.store.updateUploadTaskOffset(
          task.id,
          expectedOffset: 0,
          newOffset: 6,
          now: f.clock.now,
        );
        await expectLater(
          f.store.updateUploadTaskMergingTarget(
            task.id,
            targetRelPath: 'song.mp3',
            now: f.clock.now,
          ),
          throwsA(
            isA<UploadException>().having(
              (e) => e.code,
              'code',
              UploadErrorCode.uploadStateConflict,
            ),
          ),
        );
        var merging = await f.store.setUploadTaskMerging(
          task.id,
          targetRelPath: 'song.mp3',
          now: f.clock.now,
        );
        merging = await f.store.setUploadTaskError(
          task.id,
          errorCode: ApiErrorCodes.uploadIoError,
          errorMessage: 'Rename failed.',
          now: f.clock.now,
        );
        expect(merging.errorCode, ApiErrorCodes.uploadIoError);
        merging = await f.store.updateUploadTaskMergingTarget(
          task.id,
          targetRelPath: 'song (1).mp3',
          now: f.clock.now,
        );
        expect(merging.state, UploadTaskState.merging);
        expect(merging.targetRelPath, 'song (1).mp3');
        expect(merging.errorCode, isNull);
        expect(merging.errorMessage, isNull);
        expect(merging.expiresAt, f.clock.now.add(const Duration(days: 7)));
        for (final invalid in <String>[
          'Other/song.mp3',
          'nested/song.mp3',
          'song.ogg',
          '.personal-music-incoming/song.mp3',
        ]) {
          await expectLater(
            f.store.updateUploadTaskMergingTarget(
              task.id,
              targetRelPath: invalid,
              now: f.clock.now,
            ),
            throwsA(isA<UploadException>()),
            reason: invalid,
          );
        }
        await expectLater(
          f.store.updateUploadTaskMergingTarget(
            '00000000-0000-4000-8000-000000000000',
            targetRelPath: 'a.mp3',
          ),
          throwsA(
            isA<UploadException>().having(
              (e) => e.code,
              'code',
              UploadErrorCode.uploadTaskNotFound,
            ),
          ),
        );
      },
    );
  });
}
