import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import '../library/library_test_utils.dart';
import '../support/sqlite_test_setup.dart';

const String _sha1 =
    '1111111111111111111111111111111111111111111111111111111111111111';
const String _sha2 =
    '2222222222222222222222222222222222222222222222222222222222222222';

Matcher _uploadError(UploadErrorCode code) =>
    isA<UploadException>().having((error) => error.code, 'code', code);

Future<LibraryFixture> _fixtureWithRoot() async {
  final f = await createLibraryFixture();
  await f.addRoot();
  return f;
}

Future<UploadTaskCreateResult> _createTask(
  LibraryStore store,
  String rootId, {
  String requestId = 'request-0001',
  String fileName = 'song.mp3',
  int sizeBytes = 100,
  String sha256 = _sha1,
  String relDir = 'Uploads',
  DateTime? now,
  DateTime? expiresAt,
  String? deviceName,
}) {
  return store.createUploadTask(
    requestId: requestId,
    fileName: fileName,
    sizeBytes: sizeBytes,
    sha256: sha256,
    destinationRootId: rootId,
    destinationRelDir: relDir,
    now: now ?? DateTime.utc(2027, 1, 1, 10),
    expiresAt: expiresAt,
    deviceName: deviceName,
  );
}

Future<UploadTask> _receiveAndMerge(
  LibraryStore store,
  String rootId, {
  String requestId = 'merge-request-1',
  String targetRelPath = 'Uploads/merged.mp3',
  int sizeBytes = 100,
  DateTime? now,
  DateTime? mergeNow,
}) async {
  final createdNow = now ?? DateTime.utc(2027, 1, 1, 10);
  final mergingNow = mergeNow ?? DateTime.utc(2027, 1, 1, 11);
  final created = await _createTask(
    store,
    rootId,
    requestId: requestId,
    sizeBytes: sizeBytes,
    now: createdNow,
  );
  await store.updateUploadTaskOffset(
    created.task.id,
    expectedOffset: 0,
    newOffset: sizeBytes,
    now: createdNow,
  );
  return store.setUploadTaskMerging(
    created.task.id,
    targetRelPath: targetRelPath,
    now: mergingNow,
  );
}

void main() {
  configureSqliteForTests();

  test(
    'createUploadTask persists all fields, temp path, and 24h expiry',
    () async {
      final f = await createLibraryFixture();
      final root = await f.addRoot();
      final now = DateTime.utc(2027, 1, 1, 10, 0, 0, 123);
      final created = await _createTask(
        f.store,
        root.id,
        requestId: 'request-persist',
        fileName: '晴天 (Live).flac',
        sizeBytes: 12345,
        sha256: _sha1.toUpperCase(),
        relDir: 'Uploads/2026',
        now: now,
        deviceName: 'Pixel 8',
      );
      expect(created.created, isTrue);
      final task = created.task;
      expect(task.id, matches(uuidV4Pattern));
      expect(task.requestId, 'request-persist');
      expect(task.state, UploadTaskState.receiving);
      expect(task.fileName, '晴天 (Live).flac');
      expect(task.sizeBytes, 12345);
      expect(task.sha256, _sha1);
      expect(task.offsetBytes, 0);
      expect(task.destinationRootId, root.id);
      expect(task.destinationRelDir, 'Uploads/2026');
      expect(
        task.tempRelPath,
        'Uploads/2026/.personal-music-incoming/${task.id}.part',
      );
      expect(task.targetRelPath, isNull);
      expect(task.resultTrackId, isNull);
      expect(task.duplicateOfTrackId, isNull);
      expect(task.deviceName, 'Pixel 8');
      expect(task.errorCode, isNull);
      expect(task.errorMessage, isNull);
      expect(task.recovered, 0);
      expect(task.createdAt, DateTime.utc(2027, 1, 1, 10));
      expect(task.updatedAt, DateTime.utc(2027, 1, 1, 10));
      expect(task.expiresAt, DateTime.utc(2027, 1, 2, 10));
      expect(task.completedAt, isNull);
      expect(task.isTerminal, isFalse);

      final byId = await f.store.getUploadTask(task.id);
      expect(byId != null, isTrue);
      expect(byId!.id, task.id);
      expect(byId.state, UploadTaskState.receiving);
      final byRequest = await f.store.findUploadTaskByRequestId(
        'request-persist',
      );
      expect(byRequest!.id, task.id);
      expect(
        await f.store.findUploadTaskByRequestId('unknown-request'),
        isNull,
      );
      expect(await f.store.getUploadTask('missing-task'), isNull);
      expect((await f.store.listUploadTasks()).map((t) => t.id), <String>[
        task.id,
      ]);

      final atRoot = await _createTask(
        f.store,
        root.id,
        requestId: 'request-root-dir',
        relDir: '',
        now: now,
        expiresAt: DateTime.utc(2025, 5, 5),
      );
      expect(
        atRoot.task.tempRelPath,
        '.personal-music-incoming/${atRoot.task.id}.part',
      );
      expect(atRoot.task.destinationRelDir, '');
      expect(atRoot.task.expiresAt, DateTime.utc(2025, 5, 5));
    },
  );

  test(
    'createUploadTask rejects invalid arguments and missing roots',
    () async {
      final f = await _fixtureWithRoot();
      final rootId = (await f.store.listRoots()).single.id;
      Future<void> invalid({
        String requestId = 'request-0001',
        String fileName = 'song.mp3',
        int sizeBytes = 100,
        String sha256 = _sha1,
        String destinationRootId = '',
        String destinationRelDir = 'Uploads',
      }) async {
        await expectLater(
          f.store.createUploadTask(
            requestId: requestId,
            fileName: fileName,
            sizeBytes: sizeBytes,
            sha256: sha256,
            destinationRootId: destinationRootId.isEmpty
                ? rootId
                : destinationRootId,
            destinationRelDir: destinationRelDir,
          ),
          throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
        );
      }

      for (final bad in <String>['short', 'bad request!', 'a' * 65, '']) {
        await invalid(requestId: bad);
        await invalid(requestId: bad, destinationRootId: 'missing-root');
      }
      for (final bad in <String>[
        '',
        'a' * 121,
        'bad/name.mp3',
        r'bad\name.mp3',
        'bad?.mp3',
        'trailing.',
        'bad\u0001.mp3',
      ]) {
        await invalid(fileName: bad);
      }
      for (final bad in <int>[0, -1, maxUploadBytes + 1]) {
        await invalid(sizeBytes: bad);
      }
      for (final bad in <String>['xyz', 'a' * 63, 'g' * 64]) {
        await invalid(sha256: bad);
      }
      for (final bad in <String>[
        '/abs',
        'Uploads/',
        'A/../B',
        r'A\B',
        'A//B',
        'A:B',
        'A.',
      ]) {
        await invalid(destinationRelDir: bad);
      }
      expect(
        () => f.store.createUploadTask(
          requestId: 'request-0001',
          fileName: 'song.mp3',
          sizeBytes: 100,
          sha256: _sha1,
          destinationRootId: 'missing-root',
          destinationRelDir: 'Uploads',
        ),
        throwsA(_uploadError(UploadErrorCode.uploadRootNotFound)),
      );
      expect(await f.store.listUploadTasks(), isEmpty);
    },
  );

  test(
    'createUploadTask is idempotent per requestId and conflicts on different payload',
    () async {
      final f = await _fixtureWithRoot();
      final root = (await f.store.listRoots()).single.id;
      final first = await _createTask(f.store, root, requestId: 'idem-request');
      final replay = await _createTask(
        f.store,
        root,
        requestId: 'idem-request',
        sha256: _sha1.toUpperCase(),
        relDir: 'Different/Dir',
        now: DateTime.utc(2028, 1, 1),
        deviceName: 'Other Device',
        expiresAt: DateTime.utc(2028, 2),
      );
      expect(replay.created, isFalse);
      expect(replay.task.id, first.task.id);
      expect(replay.task.destinationRelDir, 'Uploads');
      expect(replay.task.createdAt, first.task.createdAt);
      expect(replay.task.expiresAt, first.task.expiresAt);
      expect(replay.task.deviceName, isNull);

      for (final conflict in <Future<UploadTaskCreateResult> Function()>[
        () => _createTask(
          f.store,
          root,
          requestId: 'idem-request',
          fileName: 'other.mp3',
        ),
        () => _createTask(
          f.store,
          root,
          requestId: 'idem-request',
          sizeBytes: 101,
        ),
        () => _createTask(
          f.store,
          root,
          requestId: 'idem-request',
          sha256: _sha2,
        ),
      ]) {
        await expectLater(
          conflict(),
          throwsA(_uploadError(UploadErrorCode.uploadRequestConflict)),
        );
      }
      expect(await f.store.listUploadTasks(), hasLength(1));

      // Concurrent calls with one requestId yield exactly one row.
      final results = await Future.wait(<Future<UploadTaskCreateResult>>[
        _createTask(f.store, root, requestId: 'concurrent-01'),
        _createTask(f.store, root, requestId: 'concurrent-01'),
        _createTask(f.store, root, requestId: 'concurrent-02'),
      ]);
      expect(results.where((r) => r.created).length, 2);
      expect(results[0].task.id, results[1].task.id);
      expect(results[0].created, isNot(results[1].created));
      expect(await f.store.listUploadTasks(), hasLength(3));
    },
  );

  test(
    'updateUploadTaskOffset enforces offset, bounds, state, and serial queue',
    () async {
      final f = await _fixtureWithRoot();
      final root = (await f.store.listRoots()).single.id;
      final created = await _createTask(
        f.store,
        root,
        requestId: 'offset-request',
        now: DateTime.utc(2027, 1, 1, 10),
      );
      final id = created.task.id;
      final t1 = DateTime.utc(2027, 1, 1, 10, 5);
      final progressed = await f.store.updateUploadTaskOffset(
        id,
        expectedOffset: 0,
        newOffset: 30,
        now: t1,
      );
      expect(progressed.offsetBytes, 30);
      expect(progressed.updatedAt, t1);
      expect(progressed.expiresAt, DateTime.utc(2027, 1, 2, 10, 5));
      expect(progressed.state, UploadTaskState.receiving);

      await expectLater(
        f.store.updateUploadTaskOffset(id, expectedOffset: 0, newOffset: 40),
        throwsA(_uploadError(UploadErrorCode.uploadOffsetMismatch)),
      );
      await expectLater(
        f.store.updateUploadTaskOffset(id, expectedOffset: 30, newOffset: 30),
        throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
      );
      await expectLater(
        f.store.updateUploadTaskOffset(id, expectedOffset: 30, newOffset: 101),
        throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
      );
      await expectLater(
        f.store.updateUploadTaskOffset(
          'missing-task',
          expectedOffset: 0,
          newOffset: 1,
        ),
        throwsA(_uploadError(UploadErrorCode.uploadTaskNotFound)),
      );
      expect((await f.store.getUploadTask(id))!.offsetBytes, 30);

      final done = await f.store.updateUploadTaskOffset(
        id,
        expectedOffset: 30,
        newOffset: 100,
        now: DateTime.utc(2027, 1, 1, 10, 10),
      );
      expect(done.offsetBytes, 100);
      await f.store.setUploadTaskMerging(
        id,
        targetRelPath: 'Uploads/merged.mp3',
        now: DateTime.utc(2027, 1, 1, 10, 11),
      );
      await expectLater(
        f.store.updateUploadTaskOffset(id, expectedOffset: 100, newOffset: 100),
        throwsA(_uploadError(UploadErrorCode.uploadStateConflict)),
      );
      await expectLater(
        f.store.abortUploadTask(id),
        throwsA(_uploadError(UploadErrorCode.uploadStateConflict)),
      );

      // Concurrent updates from the same expected offset: one wins, the other
      // observes the new offset and fails with uploadOffsetMismatch.
      final second = await _createTask(
        f.store,
        root,
        requestId: 'offset-concurrent',
        now: DateTime.utc(2027, 1, 2),
      );
      final outcomes = await Future.wait<Object?>(<Future<Object?>>[
        f.store
            .updateUploadTaskOffset(
              second.task.id,
              expectedOffset: 0,
              newOffset: 10,
            )
            .then<Object?>((task) => task, onError: (Object error) => error),
        f.store
            .updateUploadTaskOffset(
              second.task.id,
              expectedOffset: 0,
              newOffset: 20,
            )
            .then<Object?>((task) => task, onError: (Object error) => error),
      ]);
      final successes = outcomes.whereType<UploadTask>().toList();
      final failures = outcomes.whereType<UploadException>().toList();
      expect(successes, hasLength(1));
      expect(failures, hasLength(1));
      expect(failures.single.code, UploadErrorCode.uploadOffsetMismatch);
      final finalSecond = await f.store.getUploadTask(second.task.id);
      expect(finalSecond!.offsetBytes, successes.single.offsetBytes);

      // Unawaited sequential updates are serialized in call order.
      final third = await _createTask(
        f.store,
        root,
        requestId: 'offset-queue',
        now: DateTime.utc(2027, 1, 3),
      );
      final queued1 = f.store.updateUploadTaskOffset(
        third.task.id,
        expectedOffset: 0,
        newOffset: 10,
        now: DateTime.utc(2027, 1, 3, 0, 1),
      );
      final queued2 = f.store.updateUploadTaskOffset(
        third.task.id,
        expectedOffset: 10,
        newOffset: 30,
        now: DateTime.utc(2027, 1, 3, 0, 2),
      );
      final queued3 = f.store
          .updateUploadTaskOffset(
            third.task.id,
            expectedOffset: 99,
            newOffset: 100,
          )
          .then<Object?>((task) => task, onError: (Object error) => error);
      final queued4 = f.store.updateUploadTaskOffset(
        third.task.id,
        expectedOffset: 30,
        newOffset: 100,
        now: DateTime.utc(2027, 1, 3, 0, 3),
      );
      expect((await queued1).offsetBytes, 10);
      expect((await queued2).offsetBytes, 30);
      expect((await queued3), isA<UploadException>());
      expect((await queued4).offsetBytes, 100);
    },
  );

  test(
    'setUploadTaskMerging validates target paths and persists target atomically',
    () async {
      final f = await _fixtureWithRoot();
      final root = (await f.store.listRoots()).single.id;
      final created = await _createTask(
        f.store,
        root,
        requestId: 'merge-request',
      );
      final id = created.task.id;
      await expectLater(
        f.store.setUploadTaskMerging(id, targetRelPath: 'Uploads/song.mp3'),
        throwsA(_uploadError(UploadErrorCode.uploadStateConflict)),
      );
      await f.store.updateUploadTaskOffset(
        id,
        expectedOffset: 0,
        newOffset: 100,
      );
      for (final bad in <String>[
        '',
        'song.mp3',
        'OtherDir/song.mp3',
        'Uploads/nested/song.mp3',
        'Uploads/song.ogg',
        'Uploads/.pm-writeback-x.mp3',
        'Uploads/.personal-music-incoming/x.mp3',
        r'Uploads\song.mp3',
        '../song.mp3',
        r'C:\song.mp3',
      ]) {
        await expectLater(
          f.store.setUploadTaskMerging(id, targetRelPath: bad),
          throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
          reason: bad,
        );
      }
      var task = await f.store.getUploadTask(id);
      expect(task!.state, UploadTaskState.receiving);
      expect(task.targetRelPath, isNull);

      final mergeNow = DateTime.utc(2027, 1, 2);
      task = await f.store.setUploadTaskMerging(
        id,
        targetRelPath: 'Uploads/song (1).mp3',
        now: mergeNow,
      );
      expect(task.state, UploadTaskState.merging);
      expect(task.targetRelPath, 'Uploads/song (1).mp3');
      expect(task.offsetBytes, 100);
      expect(task.updatedAt, mergeNow);
      expect(task.expiresAt, DateTime.utc(2027, 1, 9));
      expect(task.completedAt, isNull);
      await expectLater(
        f.store.setUploadTaskMerging(id, targetRelPath: 'Uploads/other.mp3'),
        throwsA(_uploadError(UploadErrorCode.uploadStateConflict)),
      );

      // Root-level destination: target directly under the root.
      final atRoot = await _createTask(
        f.store,
        root,
        requestId: 'merge-at-root',
        relDir: '',
        now: DateTime.utc(2027, 1, 3),
      );
      await f.store.updateUploadTaskOffset(
        atRoot.task.id,
        expectedOffset: 0,
        newOffset: 100,
      );
      await expectLater(
        f.store.setUploadTaskMerging(
          atRoot.task.id,
          targetRelPath: 'sub/song.mp3',
        ),
        throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
      );
      final rootTarget = await f.store.setUploadTaskMerging(
        atRoot.task.id,
        targetRelPath: 'song.mp3',
        now: DateTime.utc(2027, 1, 4),
      );
      expect(rootTarget.targetRelPath, 'song.mp3');
      expect(rootTarget.state, UploadTaskState.merging);
    },
  );

  test(
    'abort, duplicate and failed transitions enforce the state machine',
    () async {
      final f = await _fixtureWithRoot();
      final root = (await f.store.listRoots()).single.id;
      final ingested = await f.store.ingestUploadedFile(
        rootId: root,
        relativePath: 'Uploads/existing.mp3',
        metadata: const AudioMetadata(title: 'Existing'),
        contentSha256: _sha1,
        fileSize: 10,
        fileMtimeNs: 1,
      );
      final trackId = ingested.track.id;
      final now = DateTime.utc(2027, 2, 1);

      final aborted = await _createTask(
        f.store,
        root,
        requestId: 'abort-request',
        now: now,
      );
      final abortNow = DateTime.utc(2027, 2, 1, 0, 5);
      final abortedTask = await f.store.abortUploadTask(
        aborted.task.id,
        now: abortNow,
      );
      expect(abortedTask.state, UploadTaskState.aborted);
      expect(abortedTask.completedAt, abortNow);
      expect(abortedTask.expiresAt, DateTime.utc(2027, 2, 8, 0, 5));
      expect(abortedTask.updatedAt, abortNow);
      final abortAgain = await f.store.abortUploadTask(
        aborted.task.id,
        now: DateTime.utc(2027, 2, 2),
      );
      expect(abortAgain.state, UploadTaskState.aborted);
      expect(abortAgain.completedAt, abortNow);
      expect(abortAgain.expiresAt, abortedTask.expiresAt);
      expect(abortAgain.updatedAt, abortNow);
      expect(await f.store.deleteUploadTask(aborted.task.id), isTrue);
      expect(await f.store.deleteUploadTask(aborted.task.id), isFalse);

      // Duplicate from receiving and from merging; target/temp semantics left to C.
      final dupReceiving = await _createTask(
        f.store,
        root,
        requestId: 'dup-receiving',
        now: now,
      );
      final dupTime = DateTime.utc(2027, 2, 3);
      final dupTask = await f.store.setUploadTaskDuplicate(
        dupReceiving.task.id,
        duplicateOfTrackId: trackId,
        now: dupTime,
      );
      expect(dupTask.state, UploadTaskState.duplicate);
      expect(dupTask.duplicateOfTrackId, trackId);
      expect(dupTask.resultTrackId, isNull);
      expect(dupTask.completedAt, dupTime);
      expect(dupTask.expiresAt, DateTime.utc(2027, 2, 10));
      await expectLater(
        f.store.setUploadTaskDuplicate(
          dupReceiving.task.id,
          duplicateOfTrackId: trackId,
        ),
        throwsA(_uploadError(UploadErrorCode.uploadStateConflict)),
      );
      final missingTarget = await _createTask(
        f.store,
        root,
        requestId: 'dup-missing-track',
        now: now,
      );
      await expectLater(
        f.store.setUploadTaskDuplicate(
          missingTarget.task.id,
          duplicateOfTrackId: 'missing-track',
        ),
        throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
      );
      expect(
        (await f.store.getUploadTask(missingTarget.task.id))!.state,
        UploadTaskState.receiving,
      );

      final merging = await _receiveAndMerge(
        f.store,
        root,
        requestId: 'dup-merging',
        targetRelPath: 'Uploads/dup.mp3',
        now: now,
        mergeNow: DateTime.utc(2027, 2, 4),
      );
      final mergedDup = await f.store.setUploadTaskDuplicate(
        merging.id,
        duplicateOfTrackId: trackId,
        now: DateTime.utc(2027, 2, 5),
      );
      expect(mergedDup.state, UploadTaskState.duplicate);
      expect(mergedDup.targetRelPath, 'Uploads/dup.mp3');
      expect(mergedDup.duplicateOfTrackId, trackId);

      // Failures from receiving and from merging.
      final failing = await _createTask(
        f.store,
        root,
        requestId: 'fail-receiving',
        now: now,
      );
      final failTask = await f.store.setUploadTaskFailed(
        failing.task.id,
        errorCode: 'UPLOAD_CHECKSUM_MISMATCH',
        errorMessage: 'declared and actual sha256 differ',
        now: DateTime.utc(2027, 2, 6),
      );
      expect(failTask.state, UploadTaskState.failed);
      expect(failTask.errorCode, 'UPLOAD_CHECKSUM_MISMATCH');
      expect(failTask.errorMessage, 'declared and actual sha256 differ');
      expect(failTask.completedAt, DateTime.utc(2027, 2, 6));
      expect(failTask.expiresAt, DateTime.utc(2027, 2, 13));
      await expectLater(
        f.store.setUploadTaskFailed(failing.task.id, errorCode: 'AGAIN'),
        throwsA(_uploadError(UploadErrorCode.uploadStateConflict)),
      );
      await expectLater(
        f.store.setUploadTaskFailed(
          (await _createTask(f.store, root, requestId: 'fail-blank')).task.id,
          errorCode: '   ',
        ),
        throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
      );
      final mergingFail = await _receiveAndMerge(
        f.store,
        root,
        requestId: 'fail-merging',
        now: now,
        mergeNow: DateTime.utc(2027, 2, 7),
      );
      final failedMerging = await f.store.setUploadTaskFailed(
        mergingFail.id,
        errorCode: 'UPLOAD_IO_ERROR',
        now: DateTime.utc(2027, 2, 8),
      );
      expect(failedMerging.state, UploadTaskState.failed);
      expect(failedMerging.targetRelPath, 'Uploads/merged.mp3');

      // Retryable errors preserve the state, clear on demand, and refresh expiry.
      final retryable = await _createTask(
        f.store,
        root,
        requestId: 'retryable-error',
        now: now,
      );
      final receivingError = await f.store.setUploadTaskError(
        retryable.task.id,
        errorCode: 'UPLOAD_IO_ERROR',
        errorMessage: 'temporary',
        now: DateTime.utc(2027, 2, 9),
      );
      expect(receivingError.state, UploadTaskState.receiving);
      expect(receivingError.errorCode, 'UPLOAD_IO_ERROR');
      expect(receivingError.expiresAt, DateTime.utc(2027, 2, 10));
      final cleared = await f.store.setUploadTaskError(
        retryable.task.id,
        now: DateTime.utc(2027, 2, 10),
      );
      expect(cleared.errorCode, isNull);
      expect(cleared.errorMessage, isNull);
      await f.store.updateUploadTaskOffset(
        retryable.task.id,
        expectedOffset: 0,
        newOffset: 100,
      );
      final retryMerge = await f.store.setUploadTaskMerging(
        retryable.task.id,
        targetRelPath: 'Uploads/retry.mp3',
        now: DateTime.utc(2027, 2, 11),
      );
      final mergingError = await f.store.setUploadTaskError(
        retryable.task.id,
        errorCode: 'UPLOAD_IO_ERROR',
        now: DateTime.utc(2027, 2, 12),
      );
      expect(mergingError.state, UploadTaskState.merging);
      expect(mergingError.errorCode, 'UPLOAD_IO_ERROR');
      expect(mergingError.expiresAt, DateTime.utc(2027, 2, 19));
      expect(retryMerge.state, UploadTaskState.merging);
      await expectLater(
        f.store.setUploadTaskError(retryable.task.id, errorCode: ' '),
        throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
      );
      await f.store.setUploadTaskFailed(retryable.task.id, errorCode: 'DONE');
      await expectLater(
        f.store.setUploadTaskError(retryable.task.id, errorCode: 'LATE'),
        throwsA(_uploadError(UploadErrorCode.uploadStateConflict)),
      );
    },
  );

  test(
    'completeUploadTask validates merging state and track existence, idempotently',
    () async {
      final f = await _fixtureWithRoot();
      final root = (await f.store.listRoots()).single.id;
      final first = await f.store.ingestUploadedFile(
        rootId: root,
        relativePath: 'Uploads/one.mp3',
        metadata: const AudioMetadata(title: 'One'),
        contentSha256: _sha1,
        fileSize: 10,
        fileMtimeNs: 1,
      );
      final second = await f.store.ingestUploadedFile(
        rootId: root,
        relativePath: 'Uploads/two.mp3',
        metadata: const AudioMetadata(title: 'Two'),
        contentSha256: _sha2,
        fileSize: 20,
        fileMtimeNs: 2,
      );
      final merging = await _receiveAndMerge(
        f.store,
        root,
        requestId: 'complete-request',
        targetRelPath: 'Uploads/one.mp3',
      );
      final completed = await f.store.completeUploadTask(
        merging.id,
        resultTrackId: first.track.id,
        now: DateTime.utc(2027, 3, 1),
      );
      expect(completed.state, UploadTaskState.completed);
      expect(completed.resultTrackId, first.track.id);
      expect(completed.completedAt, DateTime.utc(2027, 3, 1));
      expect(completed.expiresAt, DateTime.utc(2027, 3, 8));
      expect(completed.targetRelPath, 'Uploads/one.mp3');
      final again = await f.store.completeUploadTask(
        merging.id,
        resultTrackId: first.track.id,
        now: DateTime.utc(2027, 3, 2),
      );
      expect(again.updatedAt, completed.updatedAt);
      expect(again.completedAt, completed.completedAt);
      await expectLater(
        f.store.completeUploadTask(merging.id, resultTrackId: second.track.id),
        throwsA(_uploadError(UploadErrorCode.uploadStateConflict)),
      );
      await expectLater(
        f.store.completeUploadTask(
          'missing-task',
          resultTrackId: first.track.id,
        ),
        throwsA(_uploadError(UploadErrorCode.uploadTaskNotFound)),
      );

      final receiving = await _createTask(
        f.store,
        root,
        requestId: 'complete-receiving',
      );
      await expectLater(
        f.store.completeUploadTask(
          receiving.task.id,
          resultTrackId: first.track.id,
        ),
        throwsA(_uploadError(UploadErrorCode.uploadStateConflict)),
      );
      final mergingMissingTrack = await _receiveAndMerge(
        f.store,
        root,
        requestId: 'complete-missing-track',
        targetRelPath: 'Uploads/other.mp3',
      );
      await expectLater(
        f.store.completeUploadTask(
          mergingMissingTrack.id,
          resultTrackId: 'missing-track',
        ),
        throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
      );
      expect(
        (await f.store.getUploadTask(mergingMissingTrack.id))!.state,
        UploadTaskState.merging,
      );
    },
  );

  test('deleteUploadTask removes only terminal rows', () async {
    final f = await _fixtureWithRoot();
    final root = (await f.store.listRoots()).single.id;
    final receiving = await _createTask(
      f.store,
      root,
      requestId: 'delete-receiving',
    );
    await expectLater(
      f.store.deleteUploadTask(receiving.task.id),
      throwsA(_uploadError(UploadErrorCode.uploadStateConflict)),
    );
    expect(await f.store.getUploadTask(receiving.task.id), isNotNull);

    final merging = await _receiveAndMerge(
      f.store,
      root,
      requestId: 'delete-merging',
    );
    await expectLater(
      f.store.deleteUploadTask(merging.id),
      throwsA(_uploadError(UploadErrorCode.uploadStateConflict)),
    );
    expect(await f.store.getUploadTask(merging.id), isNotNull);

    await f.store.abortUploadTask(receiving.task.id);
    expect(await f.store.deleteUploadTask(receiving.task.id), isTrue);
    expect(await f.store.getUploadTask(receiving.task.id), isNull);
    expect(await f.store.findUploadTaskByRequestId('delete-receiving'), isNull);
    expect(await f.store.deleteUploadTask(receiving.task.id), isFalse);
    expect(await f.store.deleteUploadTask('missing-task'), isFalse);
  });

  test(
    'markUploadTaskRecovered toggles the flag without changing state or expiry',
    () async {
      final f = await _fixtureWithRoot();
      final root = (await f.store.listRoots()).single.id;
      final created = await _createTask(
        f.store,
        root,
        requestId: 'recovered-request',
        now: DateTime.utc(2027, 4, 1),
      );
      final marked = await f.store.markUploadTaskRecovered(
        created.task.id,
        now: DateTime.utc(2027, 4, 2),
      );
      expect(marked.recovered, 1);
      expect(marked.updatedAt, DateTime.utc(2027, 4, 2));
      expect(marked.state, UploadTaskState.receiving);
      expect(marked.expiresAt, DateTime.utc(2027, 4, 2));
      final cleared = await f.store.markUploadTaskRecovered(
        created.task.id,
        recovered: false,
        now: DateTime.utc(2027, 4, 3),
      );
      expect(cleared.recovered, 0);
      expect(cleared.updatedAt, DateTime.utc(2027, 4, 3));
      expect(cleared.expiresAt, marked.expiresAt);
      await expectLater(
        f.store.markUploadTaskRecovered('missing-task'),
        throwsA(_uploadError(UploadErrorCode.uploadTaskNotFound)),
      );
    },
  );

  test(
    'listUploadTasks orders newest first, filters by state, and bounds limit',
    () async {
      final f = await _fixtureWithRoot();
      final root = (await f.store.listRoots()).single.id;
      final a = await _createTask(
        f.store,
        root,
        requestId: 'list-req-a',
        now: DateTime.utc(2027, 1, 1),
      );
      final b = await _createTask(
        f.store,
        root,
        requestId: 'list-req-b',
        now: DateTime.utc(2027, 1, 2),
      );
      final c = await _createTask(
        f.store,
        root,
        requestId: 'list-req-c',
        now: DateTime.utc(2027, 1, 3),
      );
      await f.store.abortUploadTask(b.task.id, now: DateTime.utc(2027, 1, 4));
      final d = await _createTask(
        f.store,
        root,
        requestId: 'list-req-d',
        now: DateTime.utc(2027, 1, 5),
      );
      final e = await _createTask(
        f.store,
        root,
        requestId: 'list-req-e',
        now: DateTime.utc(2027, 1, 5),
      );
      expect(
        (await f.store.listUploadTasks()).map((t) => t.id).toList(),
        <String>[e.task.id, d.task.id, c.task.id, b.task.id, a.task.id],
      );
      expect(
        (await f.store.listUploadTasks(
          state: UploadTaskState.receiving,
        )).map((t) => t.id).toList(),
        <String>[e.task.id, d.task.id, c.task.id, a.task.id],
      );
      expect(
        (await f.store.listUploadTasks(
          state: UploadTaskState.aborted,
        )).map((t) => t.id).toList(),
        <String>[b.task.id],
      );
      expect(
        (await f.store.listUploadTasks(limit: 2)).map((t) => t.id).toList(),
        <String>[e.task.id, d.task.id],
      );
      final limited = await f.store.listUploadTasks(limit: 1000);
      expect(limited, hasLength(5));
      expect(await f.store.listUploadTasks(limit: 0), hasLength(1));
      expect(
        await f.store.listUploadTasks(state: UploadTaskState.failed),
        isEmpty,
      );
    },
  );

  test(
    'expireAndPurgeUploadTasks expires old receiving tasks and deletes old terminal rows only',
    () async {
      final f = await _fixtureWithRoot();
      final root = (await f.store.listRoots()).single.id;

      final oldReceiving = await _createTask(
        f.store,
        root,
        requestId: 'expire-receiving-old',
        now: DateTime.utc(2027, 1, 1),
        expiresAt: DateTime.utc(2027, 1, 2),
      );
      final activeReceiving = await _createTask(
        f.store,
        root,
        requestId: 'expire-receiving-active',
        now: DateTime.utc(2027, 1, 1),
        expiresAt: DateTime.utc(2027, 2, 1),
      );
      final boundaryReceiving = await _createTask(
        f.store,
        root,
        requestId: 'expire-receiving-boundary',
        now: DateTime.utc(2027, 1, 1),
        expiresAt: DateTime.utc(2027, 1, 10),
      );
      final merging = await _receiveAndMerge(
        f.store,
        root,
        requestId: 'expire-merging',
        now: DateTime.utc(2026, 12, 1),
        mergeNow: DateTime.utc(2026, 12, 1),
      );
      final oldFailed = await _createTask(
        f.store,
        root,
        requestId: 'expire-failed-old',
        now: DateTime.utc(2026, 11, 1),
      );
      await f.store.setUploadTaskFailed(
        oldFailed.task.id,
        errorCode: 'OLD',
        now: DateTime.utc(2026, 11, 2),
      );
      final boundaryAborted = await _createTask(
        f.store,
        root,
        requestId: 'expire-aborted-boundary',
        now: DateTime.utc(2026, 12, 1),
      );
      await f.store.abortUploadTask(
        boundaryAborted.task.id,
        now: DateTime.utc(2027, 1, 3),
      );
      final recentFailed = await _createTask(
        f.store,
        root,
        requestId: 'expire-failed-recent',
        now: DateTime.utc(2027, 1, 9),
      );
      await f.store.setUploadTaskFailed(
        recentFailed.task.id,
        errorCode: 'RECENT',
        now: DateTime.utc(2027, 1, 9),
      );

      final cleanupNow = DateTime.utc(2027, 1, 10);
      final result = await f.store.expireAndPurgeUploadTasks(now: cleanupNow);
      expect(result.expiredReceiving.map((t) => t.id).toSet(), <String>{
        oldReceiving.task.id,
        boundaryReceiving.task.id,
      });
      for (final expired in result.expiredReceiving) {
        expect(expired.state, UploadTaskState.expired);
        expect(expired.completedAt, cleanupNow);
        expect(expired.updatedAt, cleanupNow);
        expect(expired.expiresAt, DateTime.utc(2027, 1, 17));
        expect(expired.offsetBytes, 0);
      }
      expect(result.deletedTerminal.map((t) => t.id).toSet(), <String>{
        oldFailed.task.id,
        boundaryAborted.task.id,
      });

      expect(await f.store.getUploadTask(oldReceiving.task.id), isNotNull);
      expect(await f.store.getUploadTask(boundaryReceiving.task.id), isNotNull);
      expect(await f.store.getUploadTask(activeReceiving.task.id), isNotNull);
      expect(
        (await f.store.getUploadTask(merging.id))!.state,
        UploadTaskState.merging,
      );
      expect(await f.store.getUploadTask(oldFailed.task.id), isNull);
      expect(await f.store.getUploadTask(boundaryAborted.task.id), isNull);
      expect(await f.store.getUploadTask(recentFailed.task.id), isNotNull);
      // Terminal boundary rows were deleted; merging never expires/deletes.
      expect(
        (await f.store.listUploadTasks(
          state: UploadTaskState.merging,
        )).map((t) => t.id),
        <String>[merging.id],
      );

      // Immediately repeating is a no-op: newly expired rows keep a 7d window.
      final second = await f.store.expireAndPurgeUploadTasks(
        now: DateTime.utc(2027, 1, 10, 0, 1),
      );
      expect(second.expiredReceiving, isEmpty);
      expect(second.deletedTerminal, isEmpty);
      expect(
        (await f.store.getUploadTask(merging.id))!.state,
        UploadTaskState.merging,
      );

      // After the retention window, expired terminals and recent failures are
      // deleted; active receiving (expires 2027-02-01) and merging remain.
      final later = await f.store.expireAndPurgeUploadTasks(
        now: DateTime.utc(2027, 1, 17),
      );
      expect(later.deletedTerminal.map((t) => t.id).toSet(), <String>{
        oldReceiving.task.id,
        boundaryReceiving.task.id,
        recentFailed.task.id,
      });
      expect(later.expiredReceiving, isEmpty);
      expect(await f.store.getUploadTask(boundaryReceiving.task.id), isNull);
      expect(await f.store.getUploadTask(recentFailed.task.id), isNull);
      expect(await f.store.getUploadTask(activeReceiving.task.id), isNotNull);
      expect(
        (await f.store.getUploadTask(merging.id))!.state,
        UploadTaskState.merging,
      );
    },
  );

  test('upload tasks persist across reopening the database', () async {
    final tempDir = await createSafeTestTempDirectory('pc_core_upload_task_');
    addTearDown(() {
      try {
        tempDir.deleteSync(recursive: true);
      } on FileSystemException {
        // Best-effort cleanup.
      }
    });
    final rootDir = Directory(p.join(tempDir.path, 'music'))
      ..createSync(recursive: true);
    final coverDir = Directory(p.join(tempDir.path, 'covers'));
    final databasePath = p.join(tempDir.path, 'library.sqlite');
    final store = await LibraryStore.open(
      databasePath: databasePath,
      coverCacheDir: coverDir.path,
    );
    final root = await store.addRoot(rootDir.path);
    final created = await _createTask(
      store,
      root.id,
      requestId: 'persist-request',
      fileName: 'persisted.flac',
      now: DateTime.utc(2027, 7, 1),
      deviceName: 'Phone',
    );
    await store.markUploadTaskRecovered(
      created.task.id,
      now: DateTime.utc(2027, 7, 1, 0, 5),
    );
    await store.close();

    final reopened = await LibraryStore.open(
      databasePath: databasePath,
      coverCacheDir: coverDir.path,
    );
    final loaded = await reopened.getUploadTask(created.task.id);
    expect(loaded, isNotNull);
    expect(loaded!.requestId, 'persist-request');
    expect(loaded.fileName, 'persisted.flac');
    expect(loaded.deviceName, 'Phone');
    expect(loaded.recovered, 1);
    expect(loaded.createdAt, DateTime.utc(2027, 7, 1));
    expect(loaded.tempRelPath, created.task.tempRelPath);
    expect(
      (await reopened.findUploadTaskByRequestId('persist-request'))!.id,
      created.task.id,
    );
    expect((await reopened.listUploadTasks()).single.id, created.task.id);
    expect((await reopened.listRoots()).single.kind, libraryRootKindMusic);
    await reopened.close();
  });
}
