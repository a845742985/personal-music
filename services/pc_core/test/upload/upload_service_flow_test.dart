import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import 'upload_service_test_utils.dart';

Future<void> expectUploadError(
  Future<Object?> Function() action, {
  required int status,
  required String code,
}) async {
  await expectLater(
    action(),
    throwsA(
      isA<UploadServiceException>()
          .having((e) => e.statusCode, 'status', status)
          .having((e) => e.code, 'code', code),
    ),
  );
}

Future<void> writeFileInUploads(
  UploadTestFixture f,
  String name,
  List<int> bytes,
) async {
  final dir = Directory(p.join(f.rootDir.path, 'Uploads'))
    ..createSync(recursive: true);
  await File(p.join(dir.path, name)).writeAsBytes(bytes, flush: true);
}

void main() {
  group('UploadService chunks', () {
    test(
      'offset mismatch returns 416 with Upload-Offset and Upload-Expires',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(20);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        await f.service.appendChunk(taskId, 0, bytes.sublist(0, 4));
        try {
          await f.service.appendChunk(taskId, 0, bytes.sublist(4, 8));
          fail('expected offset mismatch');
        } on UploadServiceException catch (error) {
          expect(error.statusCode, 416);
          expect(error.code, ApiErrorCodes.uploadOffsetMismatch);
          expect(error.headers['upload-offset'], '4');
          expect(
            error.headers['upload-expires'],
            formatUploadTimestamp(init.task!.expiresAt),
          );
        }
        final task = (await f.store.getUploadTask(taskId))!;
        expect(task.offsetBytes, 4);
        expect(File(f.absolute(task.tempRelPath)).lengthSync(), 4);
      },
    );

    test('rejects empty, oversized and out-of-range chunks with 413', () async {
      final f = await createUploadTestFixture();
      final bytes = uploadBytes(20);
      final init = await f.init('song.mp3', bytes);
      final taskId = init.task!.id;
      await expectUploadError(
        () => f.service.appendChunk(taskId, 0, const <int>[]),
        status: 413,
        code: ApiErrorCodes.payloadTooLarge,
      );
      await expectUploadError(
        () => f.service.appendChunk(
          taskId,
          0,
          List<int>.filled(uploadChunkSize + 1, 1),
        ),
        status: 413,
        code: ApiErrorCodes.payloadTooLarge,
      );
      await expectUploadError(
        () => f.service.appendChunk(taskId, 0, uploadBytes(21)),
        status: 413,
        code: ApiErrorCodes.payloadTooLarge,
      );
      final task = (await f.store.getUploadTask(taskId))!;
      expect(task.offsetBytes, 0);
      expect(File(f.absolute(task.tempRelPath)).existsSync(), isFalse);
    });

    test(
      'missing task, non-receiving state and expiry map to 404/409/410',
      () async {
        final f = await createUploadTestFixture();
        await expectUploadError(
          () => f.service.appendChunk(
            '00000000-0000-4000-8000-000000000000',
            0,
            [1],
          ),
          status: 404,
          code: ApiErrorCodes.uploadNotFound,
        );
        final bytes = uploadBytes(10);
        final aborted = await f.init('a.mp3', bytes);
        await f.service.appendChunk(aborted.task!.id, 0, bytes.sublist(0, 2));
        await f.service.abort(aborted.task!.id);
        await expectUploadError(
          () => f.service.appendChunk(aborted.task!.id, 2, bytes.sublist(2, 4)),
          status: 409,
          code: ApiErrorCodes.uploadStateConflict,
        );
        final expiring = await f.init('b.mp3', bytes);
        await f.service.appendChunk(expiring.task!.id, 0, bytes.sublist(0, 2));
        f.clock.advance(const Duration(hours: 24));
        await expectUploadError(
          () =>
              f.service.appendChunk(expiring.task!.id, 2, bytes.sublist(2, 4)),
          status: 410,
          code: ApiErrorCodes.uploadExpired,
        );
      },
    );

    test(
      'insufficient space returns 507 without writing or advancing',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(20);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        await f.service.appendChunk(taskId, 0, bytes.sublist(0, 5));
        f.platform.freeBytesValue = 0;
        await expectUploadError(
          () => f.service.appendChunk(taskId, 5, bytes.sublist(5, 10)),
          status: 507,
          code: ApiErrorCodes.uploadInsufficientSpace,
        );
        final task = (await f.store.getUploadTask(taskId))!;
        expect(task.offsetBytes, 5);
        expect(File(f.absolute(task.tempRelPath)).lengthSync(), 5);
        f.platform.freeBytesValue = 1 << 30;
        final ok = await f.service.appendChunk(taskId, 5, bytes.sublist(5, 10));
        expect(ok.offsetBytes, 10);
      },
    );

    test(
      'a failed offset DB update keeps the file ahead and recovery truncates it',
      () async {
        var failDb = true;
        final f = await createUploadTestFixture(
          hooks: UploadServiceHooks(
            beforeChunkOffsetUpdate: (task) {
              if (failDb) throw StateError('offset update failed');
            },
          ),
        );
        final bytes = uploadBytes(20);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        await expectUploadError(
          () => f.service.appendChunk(taskId, 0, bytes.sublist(0, 6)),
          status: 500,
          code: ApiErrorCodes.uploadIoError,
        );
        var task = (await f.store.getUploadTask(taskId))!;
        expect(task.offsetBytes, 0);
        final temp = File(f.absolute(task.tempRelPath));
        expect(temp.lengthSync(), 6);
        final summary = await f.service.recoverAndCleanup();
        expect(summary.recoveredReceiving, 1);
        task = (await f.store.getUploadTask(taskId))!;
        expect(task.offsetBytes, 0);
        expect(task.state, UploadTaskState.receiving);
        expect(temp.lengthSync(), 0);
        failDb = false;
        final ok = await f.service.appendChunk(taskId, 0, bytes.sublist(0, 6));
        expect(ok.offsetBytes, 6);
        expect(temp.lengthSync(), 6);
      },
    );

    test('a temp file shorter than the DB offset is repaired to 416', () async {
      final f = await createUploadTestFixture();
      final bytes = uploadBytes(20);
      final init = await f.init('song.mp3', bytes);
      final taskId = init.task!.id;
      await f.service.appendChunk(taskId, 0, bytes.sublist(0, 8));
      final temp = File(f.absolute(init.task!.tempRelPath));
      await temp.writeAsBytes(bytes.sublist(0, 3), flush: true);
      try {
        await f.service.appendChunk(taskId, 8, bytes.sublist(8, 12));
        fail('expected repair');
      } on UploadServiceException catch (error) {
        expect(error.statusCode, 416);
        expect(error.code, ApiErrorCodes.uploadOffsetMismatch);
        expect(error.headers['upload-offset'], '3');
      }
      final task = (await f.store.getUploadTask(taskId))!;
      expect(task.offsetBytes, 3);
      expect(temp.lengthSync(), 3);
      final ok = await f.service.appendChunk(taskId, 3, bytes.sublist(3, 8));
      expect(ok.offsetBytes, 8);
      expect(temp.lengthSync(), 8);
    });

    test(
      'concurrent chunks on one task serialize; only one succeeds',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(40);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        final outcomes = await Future.wait<Object?>(<Future<Object?>>[
          _capture(
            () => f.service.appendChunk(taskId, 0, bytes.sublist(0, 10)),
          ),
          _capture(
            () => f.service.appendChunk(taskId, 0, bytes.sublist(10, 20)),
          ),
        ]);
        final successes = outcomes.whereType<UploadChunkResult>().toList();
        final failures = outcomes.whereType<UploadServiceException>().toList();
        expect(successes, hasLength(1));
        expect(failures, hasLength(1));
        expect(failures.single.statusCode, 416);
        expect(failures.single.headers['upload-offset'], '10');
        final task = (await f.store.getUploadTask(taskId))!;
        expect(task.offsetBytes, 10);
        expect(File(f.absolute(task.tempRelPath)).lengthSync(), 10);
      },
    );

    test('chunks on different tasks can proceed concurrently', () async {
      final f = await createUploadTestFixture();
      final bytes = uploadBytes(20);
      final a = await f.init('a.mp3', bytes);
      final b = await f.init('b.mp3', bytes, requestId: 'req-other-task');
      final results =
          await Future.wait<UploadChunkResult>(<Future<UploadChunkResult>>[
            f.service.appendChunk(a.task!.id, 0, bytes.sublist(0, 5)),
            f.service.appendChunk(b.task!.id, 0, bytes.sublist(0, 5)),
          ]);
      expect(results.map((r) => r.offsetBytes).toList(), <int>[5, 5]);
    });

    test(
      'an incoming directory replaced by a file returns 409 without writing',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(20);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        final incoming = Directory(
          p.join(f.rootDir.path, 'Uploads', '.personal-music-incoming'),
        );
        if (incoming.existsSync()) incoming.deleteSync(recursive: true);
        File(incoming.path).writeAsBytesSync(<int>[1, 2, 3]);
        await expectUploadError(
          () => f.service.appendChunk(taskId, 0, bytes.sublist(0, 5)),
          status: 409,
          code: ApiErrorCodes.uploadDirUnavailable,
        );
        final task = (await f.store.getUploadTask(taskId))!;
        expect(task.offsetBytes, 0);
        expect(File(incoming.path).readAsBytesSync(), <int>[1, 2, 3]);
      },
    );

    test(
      'a root directory replaced by a file returns 409 for chunk and complete',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(12);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        await f.service.appendChunk(taskId, 0, bytes);
        final partial = await f.init('partial.mp3', bytes);
        await f.service.appendChunk(partial.task!.id, 0, bytes.sublist(0, 5));
        final backup = Directory(p.join(f.tempDir.path, 'music-backup'));
        await f.rootDir.rename(backup.path);
        File(f.rootDir.path).writeAsBytesSync(<int>[9, 9]);
        await expectUploadError(
          () => f.service.appendChunk(partial.task!.id, 5, bytes.sublist(5, 8)),
          status: 409,
          code: ApiErrorCodes.uploadDirUnavailable,
        );
        await expectUploadError(
          () => f.service.complete(taskId),
          status: 409,
          code: ApiErrorCodes.uploadDirUnavailable,
        );
        final task = (await f.store.getUploadTask(taskId))!;
        expect(task.state, UploadTaskState.receiving);
        final partialTask = (await f.store.getUploadTask(partial.task!.id))!;
        expect(partialTask.offsetBytes, 5);
        expect(
          File(
            p.join(
              backup.path,
              'Uploads',
              '.personal-music-incoming',
              '$taskId.part',
            ),
          ).existsSync(),
          isTrue,
        );
      },
    );
  });

  group('UploadService dedup', () {
    test(
      'known content on init returns duplicate without creating a task',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(24, seed: 4);
        final first = await f.upload('first.mp3', bytes);
        expect(first.status, 'completed');
        final duplicate = await f.init('copy.mp3', bytes);
        expect(duplicate.isDuplicate, isTrue);
        expect(duplicate.trackId, first.trackId);
        expect(await f.store.listUploadTasks(), hasLength(1));
        expect(File(f.absolute('Uploads/copy.mp3')).existsSync(), isFalse);
      },
    );

    test(
      'two tasks with the same content yield one completed and one duplicate',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(24, seed: 5);
        final a = await f.init('a.mp3', bytes);
        final b = await f.init('b.mp3', bytes);
        await f.service.appendChunk(a.task!.id, 0, bytes);
        await f.service.appendChunk(b.task!.id, 0, bytes);
        final ra = await f.service.complete(a.task!.id);
        final rb = await f.service.complete(b.task!.id);
        expect(ra.status, 'completed');
        expect(rb.status, 'duplicate');
        expect(rb.trackId, ra.trackId);
        expect(await f.store.listTracks(), hasLength(1));
        final taskB = (await f.store.getUploadTask(b.task!.id))!;
        expect(taskB.state, UploadTaskState.duplicate);
        expect(taskB.duplicateOfTrackId, ra.trackId);
        expect(File(f.absolute(taskB.tempRelPath)).existsSync(), isFalse);
        expect(File(f.absolute('Uploads/b.mp3')).existsSync(), isFalse);
      },
    );

    test(
      'lazy dedup hashes same-size candidates, backfills and marks duplicate',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(30, seed: 7);
        final libraryDir = Directory(p.join(f.rootDir.path, 'library'))
          ..createSync(recursive: true);
        await File(
          p.join(libraryDir.path, 'candidate.mp3'),
        ).writeAsBytes(bytes, flush: true);
        await f.store.rescanRoot(f.root.id, defaultUploadMetadataReader);
        final scanned = (await f.store.listTracks()).single;
        expect(
          (await f.store.getTrackFileState(scanned.id))!.contentSha256,
          isNull,
        );
        final result = await f.upload('uploaded.mp3', bytes);
        expect(result.status, 'duplicate');
        expect(result.trackId, scanned.id);
        expect(await f.store.listTracks(), hasLength(1));
        expect(
          (await f.store.getTrackFileState(scanned.id))!.contentSha256,
          uploadSha256(bytes),
        );
        expect(File(f.absolute('Uploads/uploaded.mp3')).existsSync(), isFalse);
      },
    );

    test(
      'a different-content candidate is hashed/backfilled but does not dedup',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(30, seed: 8);
        final other = uploadBytes(30, seed: 9);
        final libraryDir = Directory(p.join(f.rootDir.path, 'library'))
          ..createSync(recursive: true);
        await File(
          p.join(libraryDir.path, 'candidate.mp3'),
        ).writeAsBytes(other, flush: true);
        await f.store.rescanRoot(f.root.id, defaultUploadMetadataReader);
        final scanned = (await f.store.listTracks()).single;
        final result = await f.upload('uploaded.mp3', bytes);
        expect(result.status, 'completed');
        expect(result.trackId, isNot(scanned.id));
        expect(
          (await f.store.getTrackFileState(scanned.id))!.contentSha256,
          uploadSha256(other),
        );
        expect(File(f.absolute('Uploads/uploaded.mp3')).existsSync(), isTrue);
      },
    );

    test(
      'unreadable candidates are ignored without misjudging duplicate',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(30, seed: 10);
        final libraryDir = Directory(p.join(f.rootDir.path, 'library'))
          ..createSync(recursive: true);
        final file = File(p.join(libraryDir.path, 'candidate.mp3'));
        await file.writeAsBytes(bytes, flush: true);
        await f.store.rescanRoot(f.root.id, defaultUploadMetadataReader);
        final scanned = (await f.store.listTracks()).single;
        await file.delete();
        final result = await f.upload('uploaded.mp3', bytes);
        expect(result.status, 'completed');
        expect(result.trackId, isNot(scanned.id));
        expect(
          (await f.store.getTrackFileState(scanned.id))!.contentSha256,
          isNull,
        );
        expect(File(f.absolute('Uploads/uploaded.mp3')).existsSync(), isTrue);
      },
    );

    test(
      'only a missing row matches: the upload still completes as a new track',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(30, seed: 11);
        final libraryDir = Directory(p.join(f.rootDir.path, 'library'))
          ..createSync(recursive: true);
        final file = File(p.join(libraryDir.path, 'candidate.mp3'));
        await file.writeAsBytes(bytes, flush: true);
        await f.store.rescanRoot(f.root.id, defaultUploadMetadataReader);
        final scanned = (await f.store.listTracks()).single;
        await file.delete();
        await f.store.rescanRoot(f.root.id, defaultUploadMetadataReader);
        expect((await f.store.getTrack(scanned.id))!.isMissing, isTrue);
        final result = await f.upload('uploaded.mp3', bytes);
        expect(result.status, 'completed');
        expect(result.trackId, isNot(scanned.id));
        expect(File(f.absolute('Uploads/uploaded.mp3')).existsSync(), isTrue);
        expect(await f.store.listTracks(), hasLength(2));
      },
    );
  });

  group('UploadService target naming and rename failures', () {
    test(
      'existing base and (1) names select (2) without overwriting',
      () async {
        final f = await createUploadTestFixture();
        await writeFileInUploads(f, 'song.mp3', <int>[1, 2]);
        await writeFileInUploads(f, 'song (1).mp3', <int>[3, 4]);
        final bytes = uploadBytes(14);
        final result = await f.upload('song.mp3', bytes);
        expect(result.status, 'completed');
        expect(result.finalName, 'song (2).mp3');
        expect(File(f.absolute('Uploads/song.mp3')).readAsBytesSync(), <int>[
          1,
          2,
        ]);
        expect(
          File(f.absolute('Uploads/song (1).mp3')).readAsBytesSync(),
          <int>[3, 4],
        );
        expect(
          File(f.absolute('Uploads/song (2).mp3')).readAsBytesSync(),
          orderedEquals(bytes),
        );
        final task = (await f.store.getUploadTask(result.taskId))!;
        expect(task.targetRelPath, 'Uploads/song (2).mp3');
      },
    );

    test('case-insensitive and NFC/NFD collisions take a suffix', () async {
      final f = await createUploadTestFixture();
      await writeFileInUploads(f, 'SONG.MP3', <int>[1]);
      final upper = await f.upload('song.mp3', uploadBytes(8, seed: 1));
      expect(upper.finalName, 'song (1).mp3');
      expect(File(f.absolute('Uploads/SONG.MP3')).readAsBytesSync(), <int>[1]);

      await writeFileInUploads(f, 'Caf\u00e9.mp3', <int>[2]);
      final nfd = await f.upload('Cafe\u0301.mp3', uploadBytes(8, seed: 2));
      expect(nfd.finalName, 'Caf\u00e9 (1).mp3');
      expect(File(f.absolute('Uploads/Caf\u00e9.mp3')).readAsBytesSync(), <int>[
        2,
      ]);
    });

    test('99 suffix attempts exhausted fails the task', () async {
      final f = await createUploadTestFixture();
      await writeFileInUploads(f, 'song.mp3', <int>[1]);
      for (var i = 1; i <= 99; i++) {
        await writeFileInUploads(f, 'song ($i).mp3', <int>[i]);
      }
      final bytes = uploadBytes(6);
      final init = await f.init('song.mp3', bytes);
      await f.service.appendChunk(init.task!.id, 0, bytes);
      await expectUploadError(
        () => f.service.complete(init.task!.id),
        status: 500,
        code: ApiErrorCodes.uploadIoError,
      );
      final task = (await f.store.getUploadTask(init.task!.id))!;
      expect(task.state, UploadTaskState.failed);
      expect(task.errorCode, ApiErrorCodes.uploadIoError);
      expect(File(f.absolute(task.tempRelPath)).existsSync(), isFalse);
      expect(await f.store.listTracks(), isEmpty);
    });

    test(
      'a racing target alreadyExists retries with the next suffix',
      () async {
        final f = await createUploadTestFixture();
        var raced = false;
        f.platform.moveOverride = (src, dst) async {
          if (!raced && !dst.contains('.personal-music-incoming')) {
            raced = true;
            await File(dst).writeAsBytes(<int>[7, 7], flush: true);
            return const MoveNoReplaceResult.alreadyExists();
          }
          return null;
        };
        final bytes = uploadBytes(10, seed: 3);
        final result = await f.upload('song.mp3', bytes);
        expect(result.status, 'completed');
        expect(result.finalName, 'song (1).mp3');
        expect(File(f.absolute('Uploads/song.mp3')).readAsBytesSync(), <int>[
          7,
          7,
        ]);
        expect(
          File(f.absolute('Uploads/song (1).mp3')).readAsBytesSync(),
          orderedEquals(bytes),
        );
        final task = (await f.store.getUploadTask(result.taskId))!;
        expect(task.targetRelPath, 'Uploads/song (1).mp3');
      },
    );

    test('denied rename keeps merging and can be retried', () async {
      final f = await createUploadTestFixture();
      var deny = true;
      f.platform.moveOverride = (src, dst) async {
        if (deny && !dst.contains('.personal-music-incoming')) {
          return const MoveNoReplaceResult.denied();
        }
        return null;
      };
      final bytes = uploadBytes(12);
      final init = await f.init('song.mp3', bytes);
      await f.service.appendChunk(init.task!.id, 0, bytes);
      await expectUploadError(
        () => f.service.complete(init.task!.id),
        status: 500,
        code: ApiErrorCodes.uploadIoError,
      );
      var task = (await f.store.getUploadTask(init.task!.id))!;
      expect(task.state, UploadTaskState.merging);
      expect(task.targetRelPath, 'Uploads/song.mp3');
      expect(task.errorCode, ApiErrorCodes.uploadIoError);
      // The temp file was already renamed to the scan-excluded inspection
      // name <taskId>.<ext> inside the incoming directory; no final-named file
      // exists yet.
      expect(File(f.absolute(task.tempRelPath)).existsSync(), isFalse);
      expect(
        File(
          f.absolute('Uploads/.personal-music-incoming/${task.id}.mp3'),
        ).existsSync(),
        isTrue,
      );
      expect(File(f.absolute('Uploads/song.mp3')).existsSync(), isFalse);
      deny = false;
      final summary = await f.service.recoverAndCleanup();
      expect(summary.recoveredMerging, 1);
      task = (await f.store.getUploadTask(init.task!.id))!;
      expect(task.state, UploadTaskState.completed);
      expect(task.targetRelPath, 'Uploads/song.mp3');
      expect(File(f.absolute('Uploads/song.mp3')).existsSync(), isTrue);
      expect(await f.store.listTracks(), hasLength(1));
    });

    test(
      'cross-volume rename fails the task and drops the temp file',
      () async {
        final f = await createUploadTestFixture();
        f.platform.moveOverride = (src, dst) async {
          if (!dst.contains('.personal-music-incoming')) {
            return const MoveNoReplaceResult.crossVolume();
          }
          return null;
        };
        final bytes = uploadBytes(12);
        final init = await f.init('song.mp3', bytes);
        await f.service.appendChunk(init.task!.id, 0, bytes);
        await expectUploadError(
          () => f.service.complete(init.task!.id),
          status: 500,
          code: ApiErrorCodes.uploadIoError,
        );
        final task = (await f.store.getUploadTask(init.task!.id))!;
        expect(task.state, UploadTaskState.failed);
        expect(task.errorCode, ApiErrorCodes.uploadIoError);
        expect(File(f.absolute(task.tempRelPath)).existsSync(), isFalse);
        expect(File(f.absolute('Uploads/song.mp3')).existsSync(), isFalse);
        expect(await f.store.listTracks(), isEmpty);
      },
    );

    test(
      'DB failure after rename keeps merging + final file and recovery ingests',
      () async {
        var failIngest = true;
        final f = await createUploadTestFixture(
          hooks: UploadServiceHooks(
            beforeIngest: (task) {
              if (failIngest) throw StateError('db failure');
            },
          ),
        );
        final bytes = uploadBytes(15, seed: 12);
        final init = await f.init('song.mp3', bytes);
        await f.service.appendChunk(init.task!.id, 0, bytes);
        await expectUploadError(
          () => f.service.complete(init.task!.id),
          status: 500,
          code: ApiErrorCodes.uploadIoError,
        );
        var task = (await f.store.getUploadTask(init.task!.id))!;
        expect(task.state, UploadTaskState.merging);
        expect(task.errorCode, ApiErrorCodes.uploadIoError);
        expect(File(f.absolute('Uploads/song.mp3')).existsSync(), isTrue);
        expect(File(f.absolute(task.tempRelPath)).existsSync(), isFalse);
        expect(await f.store.listTracks(), isEmpty);
        expect(task.resultTrackId, isNull);

        failIngest = false;
        final retried = await f.service.complete(init.task!.id);
        expect(retried.status, 'completed');
        expect(retried.finalName, 'song.mp3');
        task = (await f.store.getUploadTask(init.task!.id))!;
        expect(task.state, UploadTaskState.completed);
        expect(task.resultTrackId, retried.trackId);
        expect(await f.store.listTracks(), hasLength(1));
        expect(
          File(f.absolute('Uploads/song.mp3')).readAsBytesSync(),
          orderedEquals(bytes),
        );
      },
    );

    test(
      'concurrent completions with the same content complete one and duplicate the other',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(18, seed: 13);
        final a = await f.init('a.mp3', bytes);
        final b = await f.init('b.mp3', bytes);
        await f.service.appendChunk(a.task!.id, 0, bytes);
        await f.service.appendChunk(b.task!.id, 0, bytes);
        final results = await Future.wait<UploadCompleteResult>(
          <Future<UploadCompleteResult>>[
            f.service.complete(a.task!.id),
            f.service.complete(b.task!.id),
          ],
        );
        final statuses = results.map((r) => r.status).toList()..sort();
        expect(statuses, <String>['completed', 'duplicate']);
        expect(await f.store.listTracks(), hasLength(1));
        final files = Directory(p.join(f.rootDir.path, 'Uploads'))
            .listSync()
            .whereType<File>()
            .map((file) => p.basename(file.path))
            .toList();
        expect(files, hasLength(1));
      },
    );

    test(
      'concurrent completions with the same name produce two suffixed files',
      () async {
        final f = await createUploadTestFixture();
        final bytesA = uploadBytes(18, seed: 14);
        final bytesB = uploadBytes(19, seed: 15);
        final a = await f.init('same.mp3', bytesA);
        final b = await f.init('same.mp3', bytesB);
        await f.service.appendChunk(a.task!.id, 0, bytesA);
        await f.service.appendChunk(b.task!.id, 0, bytesB);
        final results = await Future.wait<UploadCompleteResult>(
          <Future<UploadCompleteResult>>[
            f.service.complete(a.task!.id),
            f.service.complete(b.task!.id),
          ],
        );
        expect(results.every((r) => r.status == 'completed'), isTrue);
        final names = results.map((r) => r.finalName).toList()..sort();
        expect(names, <String>['same (1).mp3', 'same.mp3']);
        final files =
            Directory(p.join(f.rootDir.path, 'Uploads'))
                .listSync()
                .whereType<File>()
                .map((file) => p.basename(file.path))
                .toList()
              ..sort();
        expect(files, <String>['same (1).mp3', 'same.mp3']);
        expect(await f.store.listTracks(), hasLength(2));
      },
    );
  });

  group('UploadService abort and status', () {
    test(
      'abort removes the temp file, is idempotent and blocks completion',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(20);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        await f.service.appendChunk(taskId, 0, bytes.sublist(0, 5));
        final temp = File(f.absolute(init.task!.tempRelPath));
        expect(temp.existsSync(), isTrue);
        final aborted = await f.service.abort(taskId);
        expect(aborted.state, UploadTaskState.aborted);
        expect(temp.existsSync(), isFalse);
        final again = await f.service.abort(taskId);
        expect(again.state, UploadTaskState.aborted);
        final status = await f.service.status(taskId);
        expect(status.task.state, UploadTaskState.aborted);
        await expectUploadError(
          () => f.service.complete(taskId),
          status: 409,
          code: ApiErrorCodes.uploadStateConflict,
        );
        await expectUploadError(
          () => f.service.abort('00000000-0000-4000-8000-000000000000'),
          status: 404,
          code: ApiErrorCodes.uploadNotFound,
        );
      },
    );

    test('abort is rejected for merging and completed tasks', () async {
      var failIngest = true;
      final f = await createUploadTestFixture(
        hooks: UploadServiceHooks(
          beforeIngest: (task) {
            if (failIngest) throw StateError('db failure');
          },
        ),
      );
      final bytes = uploadBytes(12);
      final init = await f.init('song.mp3', bytes);
      await f.service.appendChunk(init.task!.id, 0, bytes);
      await expectLater(
        f.service.complete(init.task!.id),
        throwsA(isA<UploadServiceException>()),
      );
      expect(
        (await f.store.getUploadTask(init.task!.id))!.state,
        UploadTaskState.merging,
      );
      await expectUploadError(
        () => f.service.abort(init.task!.id),
        status: 409,
        code: ApiErrorCodes.uploadStateConflict,
      );
      failIngest = false;
      await f.service.complete(init.task!.id);
      await expectUploadError(
        () => f.service.abort(init.task!.id),
        status: 409,
        code: ApiErrorCodes.uploadStateConflict,
      );
    });

    test(
      'expired receiving tasks return 410 and delete their temp file',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(20);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        await f.service.appendChunk(taskId, 0, bytes.sublist(0, 4));
        final temp = File(f.absolute(init.task!.tempRelPath));
        expect(temp.existsSync(), isTrue);
        f.clock.advance(const Duration(hours: 24));
        await expectUploadError(
          () => f.service.status(taskId),
          status: 410,
          code: ApiErrorCodes.uploadExpired,
        );
        var task = (await f.store.getUploadTask(taskId))!;
        expect(task.state, UploadTaskState.expired);
        expect(temp.existsSync(), isFalse);
        await expectUploadError(
          () => f.service.status(taskId),
          status: 410,
          code: ApiErrorCodes.uploadExpired,
        );
        await expectUploadError(
          () => f.service.complete(taskId),
          status: 410,
          code: ApiErrorCodes.uploadExpired,
        );
        await expectUploadError(
          () => f.service.abort(taskId),
          status: 410,
          code: ApiErrorCodes.uploadExpired,
        );
        task = (await f.store.getUploadTask(taskId))!;
        expect(task.state, UploadTaskState.expired);
      },
    );

    test(
      'status reports fields for running, failed, completed and duplicate tasks',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(14, seed: 21);
        final init = await f.init('song.mp3', bytes);
        final taskId = init.task!.id;
        await f.service.appendChunk(taskId, 0, bytes.sublist(0, 6));
        var status = await f.service.status(taskId);
        expect(status.task.state, UploadTaskState.receiving);
        expect(status.task.offsetBytes, 6);
        expect(status.task.sizeBytes, bytes.length);
        expect(status.task.fileName, 'song.mp3');

        final failedInit = await f.init('bad.mp3', uploadBytes(9));
        await f.service.appendChunk(
          failedInit.task!.id,
          0,
          uploadBytes(9, seed: 99),
        );
        await expectLater(
          f.service.complete(failedInit.task!.id),
          throwsA(isA<UploadServiceException>()),
        );
        status = await f.service.status(failedInit.task!.id);
        expect(status.task.state, UploadTaskState.failed);
        expect(status.task.errorCode, ApiErrorCodes.uploadChecksumMismatch);
        expect(status.task.errorMessage, isNotEmpty);

        final copyInit = await f.init('copy.mp3', bytes);
        await f.service.appendChunk(copyInit.task!.id, 0, bytes);
        await f.service.appendChunk(taskId, 6, bytes.sublist(6));
        final completed = await f.service.complete(taskId);
        status = await f.service.status(taskId);
        expect(status.task.state, UploadTaskState.completed);
        expect(status.task.resultTrackId, completed.trackId);
        expect(status.task.targetRelPath, 'Uploads/song.mp3');

        final duplicate = await f.service.complete(copyInit.task!.id);
        expect(duplicate.status, 'duplicate');
        status = await f.service.status(copyInit.task!.id);
        expect(status.task.state, UploadTaskState.duplicate);
        expect(status.task.duplicateOfTrackId, completed.trackId);
      },
    );

    test(
      'status still returns a task when its root disappears; complete fails',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(10);
        final init = await f.init('song.mp3', bytes);
        await f.service.appendChunk(init.task!.id, 0, bytes);
        await f.rootDir.delete(recursive: true);
        final status = await f.service.status(init.task!.id);
        expect(status.task.state, UploadTaskState.receiving);
        await expectUploadError(
          () => f.service.complete(init.task!.id),
          status: 409,
          code: ApiErrorCodes.uploadDirUnavailable,
        );
      },
    );
  });
}

Future<Object?> _capture(Future<Object?> Function() action) async {
  try {
    return await action();
  } catch (error) {
    return error;
  }
}
