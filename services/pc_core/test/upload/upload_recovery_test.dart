import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import 'upload_service_test_utils.dart';

const String _incomingRel = 'Uploads/.personal-music-incoming';

String _incomingAbs(UploadTestFixture f) => f.absolute(_incomingRel);

String _inspectPath(UploadTestFixture f, String taskId, String ext) =>
    p.join(_incomingAbs(f), '$taskId.$ext');

Future<UploadTask> _seedFull(
  UploadTestFixture f,
  String fileName,
  List<int> bytes,
) async {
  final init = await f.init(fileName, bytes);
  await f.service.appendChunk(init.task!.id, 0, bytes);
  return init.task!;
}

Future<UploadTask> _setMerging(
  UploadTestFixture f,
  UploadTask task,
  String targetRel,
) {
  return f.store.setUploadTaskMerging(task.id, targetRelPath: targetRel);
}

void _writeFile(String path, List<int> bytes) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes, flush: true);
}

void main() {
  group('recoverAndCleanup: receiving', () {
    test('a temp file longer than the DB offset is truncated', () async {
      final f = await createUploadTestFixture();
      final bytes = uploadBytes(20);
      final init = await f.init('song.mp3', bytes);
      final taskId = init.task!.id;
      await f.service.appendChunk(taskId, 0, bytes.sublist(0, 4));
      final temp = File(f.absolute(init.task!.tempRelPath));
      await temp.writeAsBytes(bytes.sublist(0, 7), flush: true);
      final summary = await f.service.recoverAndCleanup();
      expect(summary.recoveredReceiving, 1);
      expect(summary.issues, isEmpty);
      final task = (await f.store.getUploadTask(taskId))!;
      expect(task.offsetBytes, 4);
      expect(task.recovered, 1);
      expect(task.state, UploadTaskState.receiving);
      expect(temp.lengthSync(), 4);
      expect(temp.readAsBytesSync(), orderedEquals(bytes.sublist(0, 4)));
      // Repeated recovery is a no-op for the file and DB row.
      await f.service.recoverAndCleanup();
      final again = (await f.store.getUploadTask(taskId))!;
      expect(again.offsetBytes, 4);
      expect(temp.lengthSync(), 4);
    });

    test(
      'a temp file shorter than the DB offset repairs the offset and keeps expiry',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(20);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        await f.service.appendChunk(taskId, 0, bytes.sublist(0, 8));
        final before = (await f.store.getUploadTask(taskId))!;
        final temp = File(f.absolute(before.tempRelPath));
        await temp.writeAsBytes(bytes.sublist(0, 3), flush: true);
        final summary = await f.service.recoverAndCleanup();
        expect(summary.issues, isEmpty);
        final task = (await f.store.getUploadTask(taskId))!;
        expect(task.offsetBytes, 3);
        expect(task.expiresAt, before.expiresAt);
        expect(task.recovered, 1);
        expect(temp.lengthSync(), 3);
      },
    );

    test(
      'a missing temp file resets the offset to 0 and allows re-upload',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(20);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        await f.service.appendChunk(taskId, 0, bytes.sublist(0, 5));
        final temp = File(f.absolute(init.task!.tempRelPath));
        await temp.delete();
        final summary = await f.service.recoverAndCleanup();
        expect(summary.issues, isEmpty);
        var task = (await f.store.getUploadTask(taskId))!;
        expect(task.offsetBytes, 0);
        expect(task.state, UploadTaskState.receiving);
        expect(task.recovered, 1);
        final chunk = await f.service.appendChunk(
          taskId,
          0,
          bytes.sublist(0, 5),
        );
        expect(chunk.offsetBytes, 5);
        task = (await f.store.getUploadTask(taskId))!;
        expect(task.offsetBytes, 5);
      },
    );

    test(
      'expired receiving tasks are expired, purged of parts and later rows',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(20);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        await f.service.appendChunk(taskId, 0, bytes.sublist(0, 5));
        final temp = File(f.absolute(init.task!.tempRelPath));
        f.clock.advance(const Duration(hours: 24, seconds: 1));
        var summary = await f.service.recoverAndCleanup();
        expect(summary.expiredReceiving, 1);
        expect(summary.issues, isEmpty);
        var task = (await f.store.getUploadTask(taskId))!;
        expect(task.state, UploadTaskState.expired);
        expect(task.completedAt, isNotNull);
        expect(temp.existsSync(), isFalse);
        summary = await f.service.recoverAndCleanup();
        expect(summary.expiredReceiving, 0);
        // Still within the 7-day terminal retention.
        expect(await f.store.getUploadTask(taskId), isNotNull);
        f.clock.advance(const Duration(days: 7, seconds: 1));
        summary = await f.service.recoverAndCleanup();
        expect(summary.deletedTerminalTasks, 1);
        expect(await f.store.getUploadTask(taskId), isNull);
      },
    );

    test(
      'an unavailable root is skipped without touching files and recovers after repair',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(20);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        await f.service.appendChunk(taskId, 0, bytes.sublist(0, 5));
        final backup = Directory(p.join(f.tempDir.path, 'music-backup'));
        await f.rootDir.rename(backup.path);
        File(f.rootDir.path).writeAsBytesSync(<int>[9]);
        var summary = await f.service.recoverAndCleanup();
        expect(summary.skippedTasks, 1);
        expect(
          summary.issues.any(
            (issue) => issue.code == ApiErrorCodes.uploadDirUnavailable,
          ),
          isTrue,
        );
        var task = (await f.store.getUploadTask(taskId))!;
        expect(task.state, UploadTaskState.receiving);
        expect(task.offsetBytes, 5);
        final temp = File(
          p.join(
            backup.path,
            'Uploads',
            '.personal-music-incoming',
            '$taskId.part',
          ),
        );
        expect(temp.lengthSync(), 5);
        File(f.rootDir.path).deleteSync();
        await backup.rename(f.rootDir.path);
        final restoredTemp = File(
          p.join(
            f.rootDir.path,
            'Uploads',
            '.personal-music-incoming',
            '$taskId.part',
          ),
        );
        await restoredTemp.writeAsBytes(bytes.sublist(0, 7), flush: true);
        summary = await f.service.recoverAndCleanup();
        expect(summary.issues, isEmpty);
        task = (await f.store.getUploadTask(taskId))!;
        expect(task.offsetBytes, 5);
        expect(task.recovered, 1);
        expect(restoredTemp.lengthSync(), 5);
      },
    );

    test(
      'a reparse-point incoming directory is skipped and blocks chunk/complete',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(20);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        await f.service.appendChunk(taskId, 0, bytes.sublist(0, 5));
        f.platform.isReparsePointOverride = (path) =>
            path.endsWith('.personal-music-incoming');
        final temp = File(f.absolute(init.task!.tempRelPath));
        final summary = await f.service.recoverAndCleanup();
        expect(summary.skippedTasks, 1);
        expect(
          summary.issues.any(
            (issue) => issue.code == ApiErrorCodes.uploadDirUnavailable,
          ),
          isTrue,
        );
        var task = (await f.store.getUploadTask(taskId))!;
        expect(task.state, UploadTaskState.receiving);
        expect(task.offsetBytes, 5);
        expect(temp.lengthSync(), 5);
        await expectLater(
          f.service.appendChunk(taskId, 5, bytes.sublist(5, 8)),
          throwsA(
            isA<UploadServiceException>().having(
              (e) => e.code,
              'code',
              ApiErrorCodes.uploadDirUnavailable,
            ),
          ),
        );
        await expectLater(
          f.service.complete(taskId),
          throwsA(
            isA<UploadServiceException>().having(
              (e) => e.code,
              'code',
              ApiErrorCodes.uploadIncomplete,
            ),
          ),
        );
        expect(temp.lengthSync(), 5);
        f.platform.isReparsePointOverride = null;
        await f.service.appendChunk(taskId, 5, bytes.sublist(5));
        f.platform.isReparsePointOverride = (path) =>
            path.endsWith('.personal-music-incoming');
        await expectLater(
          f.service.complete(taskId),
          throwsA(
            isA<UploadServiceException>().having(
              (e) => e.code,
              'code',
              ApiErrorCodes.uploadDirUnavailable,
            ),
          ),
        );
        expect(temp.lengthSync(), 20);
        f.platform.isReparsePointOverride = null;
        final after = await f.service.recoverAndCleanup();
        expect(after.issues, isEmpty);
        task = (await f.store.getUploadTask(taskId))!;
        expect(task.offsetBytes, 20);
      },
    );
  });

  group('recoverAndCleanup: merging', () {
    test('target missing + temp valid is renamed and ingested', () async {
      final f = await createUploadTestFixture();
      final bytes = uploadBytes(24);
      var task = await _seedFull(f, 'song.mp3', bytes);
      task = await _setMerging(f, task, 'Uploads/song.mp3');
      final summary = await f.service.recoverAndCleanup();
      expect(summary.recoveredMerging, 1);
      expect(summary.issues, isEmpty);
      task = (await f.store.getUploadTask(task.id))!;
      expect(task.state, UploadTaskState.completed);
      expect(task.resultTrackId, isNotNull);
      expect(task.targetRelPath, 'Uploads/song.mp3');
      expect(
        File(f.absolute('Uploads/song.mp3')).readAsBytesSync(),
        orderedEquals(bytes),
      );
      expect(File(f.absolute(task.tempRelPath)).existsSync(), isFalse);
      expect(File(_inspectPath(f, task.id, 'mp3')).existsSync(), isFalse);
      expect(await f.store.listTracks(), hasLength(1));
    });

    test(
      'target missing + invalid temp checksum fails the task and deletes the temp',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(24);
        var task = await _seedFull(f, 'song.mp3', bytes);
        task = await _setMerging(f, task, 'Uploads/song.mp3');
        await File(
          f.absolute(task.tempRelPath),
        ).writeAsBytes(uploadBytes(24, seed: 99), flush: true);
        final summary = await f.service.recoverAndCleanup();
        expect(summary.failedTasks, 1);
        task = (await f.store.getUploadTask(task.id))!;
        expect(task.state, UploadTaskState.failed);
        expect(task.errorCode, ApiErrorCodes.uploadChecksumMismatch);
        expect(File(f.absolute(task.tempRelPath)).existsSync(), isFalse);
        expect(File(f.absolute('Uploads/song.mp3')).existsSync(), isFalse);
        expect(await f.store.listTracks(), isEmpty);
      },
    );

    test(
      'target already contains our content (rename succeeded before crash) is ingested without renaming again',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(24, seed: 2);
        var task = await _seedFull(f, 'song.mp3', bytes);
        task = await _setMerging(f, task, 'Uploads/song.mp3');
        _writeFile(f.absolute('Uploads/song.mp3'), bytes);
        await File(f.absolute(task.tempRelPath)).delete();
        final summary = await f.service.recoverAndCleanup();
        expect(summary.recoveredMerging, 1);
        expect(summary.issues, isEmpty);
        task = (await f.store.getUploadTask(task.id))!;
        expect(task.state, UploadTaskState.completed);
        final track = await f.store.getTrack(task.resultTrackId!);
        expect(track!.relativePath, 'Uploads/song.mp3');
        expect(File(f.absolute('Uploads/song.mp3')).existsSync(), isTrue);
        expect(
          File(f.absolute('Uploads/song.mp3')).readAsBytesSync(),
          orderedEquals(bytes),
        );
      },
    );

    test(
      'target already has a track row: recovery completes with that track id',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(24, seed: 3);
        _writeFile(f.absolute('Uploads/song.mp3'), bytes);
        await f.store.rescanRoot(f.root.id, defaultUploadMetadataReader);
        final scanned = (await f.store.listTracks()).single;
        var task = await _seedFull(f, 'song.mp3', bytes);
        task = await _setMerging(f, task, 'Uploads/song.mp3');
        await File(f.absolute(task.tempRelPath)).delete();
        final summary = await f.service.recoverAndCleanup();
        expect(summary.issues, isEmpty);
        task = (await f.store.getUploadTask(task.id))!;
        expect(task.state, UploadTaskState.completed);
        expect(task.resultTrackId, scanned.id);
        expect(await f.store.listTracks(), hasLength(1));
        expect(File(f.absolute('Uploads/song.mp3')).existsSync(), isTrue);
      },
    );

    test(
      'target occupied by different content + temp valid retargets to a suffix',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(24, seed: 4);
        final external = uploadBytes(24, seed: 5);
        var task = await _seedFull(f, 'song.mp3', bytes);
        task = await _setMerging(f, task, 'Uploads/song.mp3');
        _writeFile(f.absolute('Uploads/song.mp3'), external);
        final summary = await f.service.recoverAndCleanup();
        expect(summary.recoveredMerging, 1);
        expect(summary.issues, isEmpty);
        task = (await f.store.getUploadTask(task.id))!;
        expect(task.state, UploadTaskState.completed);
        expect(task.targetRelPath, 'Uploads/song (1).mp3');
        expect(
          File(f.absolute('Uploads/song.mp3')).readAsBytesSync(),
          orderedEquals(external),
        );
        expect(
          File(f.absolute('Uploads/song (1).mp3')).readAsBytesSync(),
          orderedEquals(bytes),
        );
        expect(await f.store.listTracks(), hasLength(1));
      },
    );

    test(
      'target occupied by different content + temp missing fails and keeps the external file',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(24, seed: 6);
        final external = uploadBytes(24, seed: 7);
        var task = await _seedFull(f, 'song.mp3', bytes);
        task = await _setMerging(f, task, 'Uploads/song.mp3');
        _writeFile(f.absolute('Uploads/song.mp3'), external);
        await File(f.absolute(task.tempRelPath)).delete();
        final summary = await f.service.recoverAndCleanup();
        expect(summary.failedTasks, 1);
        task = (await f.store.getUploadTask(task.id))!;
        expect(task.state, UploadTaskState.failed);
        expect(
          File(f.absolute('Uploads/song.mp3')).readAsBytesSync(),
          orderedEquals(external),
        );
        expect(File(f.absolute('Uploads/song (1).mp3')).existsSync(), isFalse);
        expect(await f.store.listTracks(), isEmpty);
      },
    );

    test('target missing + temp missing fails with no orphan track', () async {
      final f = await createUploadTestFixture();
      final bytes = uploadBytes(24, seed: 8);
      var task = await _seedFull(f, 'song.mp3', bytes);
      task = await _setMerging(f, task, 'Uploads/song.mp3');
      await File(f.absolute(task.tempRelPath)).delete();
      final summary = await f.service.recoverAndCleanup();
      expect(summary.failedTasks, 1);
      task = (await f.store.getUploadTask(task.id))!;
      expect(task.state, UploadTaskState.failed);
      expect(File(f.absolute('Uploads/song.mp3')).existsSync(), isFalse);
      expect(await f.store.listTracks(), isEmpty);
    });

    test(
      'target matching externally while temp still exists takes a suffix and keeps the target',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(24, seed: 9);
        var task = await _seedFull(f, 'song.mp3', bytes);
        task = await _setMerging(f, task, 'Uploads/song.mp3');
        _writeFile(f.absolute('Uploads/song.mp3'), bytes);
        final summary = await f.service.recoverAndCleanup();
        expect(summary.recoveredMerging, 1);
        expect(summary.issues, isEmpty);
        task = (await f.store.getUploadTask(task.id))!;
        expect(task.state, UploadTaskState.completed);
        expect(task.targetRelPath, 'Uploads/song (1).mp3');
        expect(
          File(f.absolute('Uploads/song.mp3')).readAsBytesSync(),
          orderedEquals(bytes),
        );
        expect(
          File(f.absolute('Uploads/song (1).mp3')).readAsBytesSync(),
          orderedEquals(bytes),
        );
      },
    );

    test(
      'target matching but content duplicates another track: target is deleted and task becomes duplicate',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(24, seed: 10);
        _writeFile(f.absolute('library/other.mp3'), bytes);
        await f.store.rescanRoot(f.root.id, defaultUploadMetadataReader);
        final scanned = (await f.store.listTracks()).single;
        var task = await _seedFull(f, 'song.mp3', bytes);
        task = await _setMerging(f, task, 'Uploads/song.mp3');
        _writeFile(f.absolute('Uploads/song.mp3'), bytes);
        await File(f.absolute(task.tempRelPath)).delete();
        final summary = await f.service.recoverAndCleanup();
        expect(summary.issues, isEmpty);
        task = (await f.store.getUploadTask(task.id))!;
        expect(task.state, UploadTaskState.duplicate);
        expect(task.duplicateOfTrackId, scanned.id);
        expect(File(f.absolute('Uploads/song.mp3')).existsSync(), isFalse);
        expect(await f.store.listTracks(), hasLength(1));
        expect(
          (await f.store.getTrackFileState(scanned.id))!.contentSha256,
          uploadSha256(bytes),
        );
      },
    );

    test(
      'crash after the temp was renamed to the inspection name recovers and ingests',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(24, seed: 11);
        var task = await _seedFull(f, 'song.mp3', bytes);
        task = await _setMerging(f, task, 'Uploads/song.mp3');
        final inspectAbs = _inspectPath(f, task.id, 'mp3');
        await File(f.absolute(task.tempRelPath)).rename(inspectAbs);
        final summary = await f.service.recoverAndCleanup();
        expect(summary.recoveredMerging, 1);
        expect(summary.issues, isEmpty);
        task = (await f.store.getUploadTask(task.id))!;
        expect(task.state, UploadTaskState.completed);
        expect(File(inspectAbs).existsSync(), isFalse);
        expect(
          File(f.absolute('Uploads/song.mp3')).readAsBytesSync(),
          orderedEquals(bytes),
        );
        expect(await f.store.listTracks(), hasLength(1));
      },
    );

    test(
      'inspection-name file rejected by the content probe fails without ingest or final file',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(24, seed: 12);
        var task = await _seedFull(f, 'song.mp3', bytes);
        task = await _setMerging(f, task, 'Uploads/song.mp3');
        final inspectAbs = _inspectPath(f, task.id, 'mp3');
        await File(f.absolute(task.tempRelPath)).rename(inspectAbs);
        f.platform.inspectOverride = (path) async =>
            const AudioUploadInspection(
              detectedFormat: 'flac',
              extensionMatches: false,
              playable: true,
              tagsReadable: true,
            );
        final summary = await f.service.recoverAndCleanup();
        expect(summary.failedTasks, 1);
        task = (await f.store.getUploadTask(task.id))!;
        expect(task.state, UploadTaskState.failed);
        expect(task.errorCode, ApiErrorCodes.uploadUnsupportedMedia);
        expect(File(inspectAbs).existsSync(), isFalse);
        expect(File(f.absolute('Uploads/song.mp3')).existsSync(), isFalse);
        expect(await f.store.listTracks(), isEmpty);
        expect(await f.store.getUploadTask(task.id), isNotNull);
      },
    );

    test('merging tasks never auto-expire or get purged', () async {
      final f = await createUploadTestFixture();
      final bytes = uploadBytes(24, seed: 13);
      final task = await _seedFull(f, 'song.mp3', bytes);
      await _setMerging(f, task, 'Uploads/song.mp3');
      f.clock.advance(const Duration(days: 9));
      final summary = await f.service.cleanup();
      expect(summary.expiredReceiving, 0);
      expect(summary.deletedTerminalTasks, 0);
      final current = await f.store.getUploadTask(task.id);
      expect(current, isNotNull);
      expect(current!.state, UploadTaskState.merging);
      expect(File(f.absolute(current.tempRelPath)).existsSync(), isTrue);
    });
  });

  group('cleanup: terminal tasks and orphan files', () {
    test(
      'terminal task temp/inspect leftovers are deleted without touching final files',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(20);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        await f.service.appendChunk(taskId, 0, bytes);
        final temp = File(f.absolute(init.task!.tempRelPath));
        final inspectAbs = _inspectPath(f, taskId, 'mp3');
        _writeFile(inspectAbs, bytes);
        await f.store.setUploadTaskFailed(
          taskId,
          errorCode: ApiErrorCodes.uploadIoError,
        );
        _writeFile(f.absolute('Uploads/keep.mp3'), uploadBytes(8, seed: 2));
        final summary = await f.service.cleanup();
        expect(summary.deletedTempFiles, 2);
        expect(summary.issues, isEmpty);
        expect(temp.existsSync(), isFalse);
        expect(File(inspectAbs).existsSync(), isFalse);
        expect(File(f.absolute('Uploads/keep.mp3')).existsSync(), isTrue);
        expect(
          (await f.store.getUploadTask(taskId))!.state,
          UploadTaskState.failed,
        );
      },
    );

    test(
      'terminal rows are purged after 7 days; aborted and failed rows included',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(10);
        final a = await f.init('a.mp3', bytes);
        await f.service.abort(a.task!.id);
        final b = await f.init('b.mp3', bytes);
        await f.service.appendChunk(b.task!.id, 0, uploadBytes(10, seed: 50));
        await expectLater(
          f.service.complete(b.task!.id),
          throwsA(isA<UploadServiceException>()),
        );
        f.clock.advance(const Duration(days: 7, seconds: 1));
        final summary = await f.service.cleanup();
        expect(summary.deletedTerminalTasks, 2);
        expect(await f.store.listUploadTasks(), isEmpty);
      },
    );

    test(
      'orphan UUID parts/inspect files older than 24h are deleted; active and foreign names kept',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(20);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        await f.service.appendChunk(taskId, 0, bytes.sublist(0, 5));
        final incoming = Directory(_incomingAbs(f));
        final old = f.clock.now.subtract(const Duration(days: 2));
        const stalePart = '11111111-1111-4111-8111-111111111111';
        const staleInspect = '22222222-2222-4222-8222-222222222222';
        const freshPart = '33333333-3333-4333-8333-333333333333';
        const foreign = '44444444-4444-4444-8444-444444444444';
        final activeTemp = File(f.absolute(init.task!.tempRelPath));
        activeTemp.setLastModifiedSync(old);
        final stalePartFile = File(p.join(incoming.path, '$stalePart.part'));
        final staleInspectFile = File(
          p.join(incoming.path, '$staleInspect.mp3'),
        );
        final freshFile = File(p.join(incoming.path, '$freshPart.part'));
        final nonUuid = File(p.join(incoming.path, 'notes.part'));
        final uppercase = File(
          p.join(incoming.path, 'AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA.part'),
        );
        final foreignExt = File(p.join(incoming.path, '$foreign.txt'));
        for (final file in <File>[
          stalePartFile,
          staleInspectFile,
          freshFile,
          nonUuid,
          uppercase,
          foreignExt,
        ]) {
          file.writeAsBytesSync(<int>[1, 2, 3]);
        }
        stalePartFile.setLastModifiedSync(old);
        staleInspectFile.setLastModifiedSync(old);
        nonUuid.setLastModifiedSync(old);
        uppercase.setLastModifiedSync(old);
        foreignExt.setLastModifiedSync(old);
        final dirPart = Directory(p.join(incoming.path, '$foreign.part'));
        dirPart.createSync();
        final summary = await f.service.cleanup();
        expect(summary.deletedOrphanParts, 2);
        expect(summary.issues, isEmpty);
        expect(stalePartFile.existsSync(), isFalse);
        expect(staleInspectFile.existsSync(), isFalse);
        expect(freshFile.existsSync(), isTrue);
        expect(nonUuid.existsSync(), isTrue);
        expect(uppercase.existsSync(), isTrue);
        expect(foreignExt.existsSync(), isTrue);
        expect(dirPart.existsSync(), isTrue);
        expect(activeTemp.existsSync(), isTrue);
        expect(
          (await f.store.getUploadTask(taskId))!.state,
          UploadTaskState.receiving,
        );
      },
    );

    test(
      'cleanup skips a reparse-point incoming directory and reports an issue',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(20);
        final init = await f.init('song.mp3', bytes);
        final incoming = Directory(_incomingAbs(f));
        final stale = File(
          p.join(incoming.path, '55555555-5555-4555-8555-555555555555.part'),
        )..writeAsBytesSync(<int>[1, 2, 3]);
        stale.setLastModifiedSync(
          f.clock.now.subtract(const Duration(days: 2)),
        );
        f.platform.isReparsePointOverride = (path) =>
            path.endsWith('.personal-music-incoming');
        final summary = await f.service.cleanup();
        expect(summary.deletedOrphanParts, 0);
        expect(
          summary.issues.any(
            (issue) => issue.code == ApiErrorCodes.uploadDirUnavailable,
          ),
          isTrue,
        );
        expect(stale.existsSync(), isTrue);
        expect(
          (await f.store.getUploadTask(init.task!.id))!.state,
          UploadTaskState.receiving,
        );
      },
    );
  });
}
