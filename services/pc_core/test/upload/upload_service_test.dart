import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import 'upload_service_test_utils.dart';

void main() {
  group('UploadService init', () {
    test('creates a receiving task and default Uploads directory', () async {
      final f = await createUploadTestFixture();
      final bytes = uploadBytes(37, seed: 3);
      final result = await f.init('Song.MP3', bytes);
      expect(result.isDuplicate, isFalse);
      expect(result.created, isTrue);
      final task = result.task!;
      expect(task.state, UploadTaskState.receiving);
      expect(task.fileName, 'Song.mp3');
      expect(task.offsetBytes, 0);
      expect(task.sizeBytes, bytes.length);
      expect(task.sha256, uploadSha256(bytes));
      expect(task.destinationRootId, f.root.id);
      expect(task.destinationRelDir, 'Uploads');
      expect(
        task.tempRelPath,
        'Uploads/.personal-music-incoming/${task.id}.part',
      );
      expect(task.expiresAt, DateTime.utc(2026, 12, 29, 10));
      expect(
        Directory(
          p.join(f.rootDir.path, 'Uploads', '.personal-music-incoming'),
        ).existsSync(),
        isTrue,
      );
      final settings = await f.store.getUploadSettings();
      expect(settings, isNotNull);
      expect(settings!.rootId, f.root.id);
      expect(settings.relDir, 'Uploads');
      // No final file and no temp file before any chunk.
      expect(File(f.absolute('Uploads/Song.mp3')).existsSync(), isFalse);
      expect(File(f.absolute(task.tempRelPath)).existsSync(), isFalse);
    });

    test(
      'sanitizes NFC/basename/illegal chars/trailing dots and reserved names',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(5);
        Future<UploadTask> create(String raw) async {
          final result = await f.init(raw, bytes);
          return result.task!;
        }

        final decomposed = await create('Cafe\u0301.MP3');
        expect(decomposed.fileName, 'Caf\u00e9.mp3');
        final traversal = await create('..\\..\\folder/song.flac');
        expect(traversal.fileName, 'song.flac');
        final illegal = await create('a<b>c:d"e|f?g*h.MP3');
        expect(illegal.fileName, 'a_b_c_d_e_f_g_h.mp3');
        final trailing = await create('song. . .mp3');
        expect(trailing.fileName, 'song. . .mp3');
        final trailing2 = await create('song.mp3.. ');
        expect(trailing2.fileName, 'song.mp3');
        final reserved = await create('CON.mp3');
        expect(reserved.fileName, '_CON.mp3');
        final com1 = await create('com1.flac');
        expect(com1.fileName, '_com1.flac');
        final dotfile = await create('.mp3');
        expect(dotfile.fileName, '.mp3');
      },
    );

    test(
      'rejects invalid file names, unsupported extensions and oversized names',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(5);
        Future<UploadServiceException> failure(String name) async {
          try {
            await f.init(name, bytes);
            fail('expected failure for $name');
          } on UploadServiceException catch (error) {
            return error;
          }
        }

        for (final name in <String>['', '..', 'folder/', 'a/b/..']) {
          final error = await failure(name);
          expect(error.statusCode, 400, reason: name);
          expect(error.code, ApiErrorCodes.uploadInvalidFileName, reason: name);
        }
        for (final name in <String>['song.ogg', 'song.txt', 'song', '.oga']) {
          final error = await failure(name);
          expect(error.statusCode, 415, reason: name);
          expect(
            error.code,
            ApiErrorCodes.uploadUnsupportedMedia,
            reason: name,
          );
        }
        final longName = '${'a' * 115}.mp3';
        expect(longName.length, 119);
        final ok = await f.init(longName, bytes);
        expect(ok.task!.fileName.length, 119);
        final tooLong = '${'a' * 117}.mp3';
        expect(tooLong.length, 121);
        final error = await failure(tooLong);
        expect(error.statusCode, 400);
        expect(error.code, ApiErrorCodes.uploadInvalidFileName);
      },
    );

    test('validates requestId, size and sha256 shape', () async {
      final f = await createUploadTestFixture();
      final bytes = uploadBytes(5);
      Future<UploadServiceException> failInit(UploadInitRequest request) async {
        try {
          await f.service.init(request);
          fail('expected failure');
        } on UploadServiceException catch (error) {
          return error;
        }
      }

      final sha = uploadSha256(bytes);
      for (final id in <String>['short', 'bad id!', 'a' * 65]) {
        final error = await failInit(
          UploadInitRequest(
            requestId: id,
            fileName: 'a.mp3',
            size: 5,
            sha256: sha,
          ),
        );
        expect(error.statusCode, 400, reason: id);
        expect(error.code, ApiErrorCodes.invalidRequest);
      }
      for (final badSha in <String>['', 'abc', 'z' * 64, '${'a' * 63}g']) {
        final error = await failInit(
          UploadInitRequest(
            requestId: 'req-valid-01',
            fileName: 'a.mp3',
            size: 5,
            sha256: badSha,
          ),
        );
        expect(error.statusCode, 400, reason: badSha);
        expect(error.code, ApiErrorCodes.invalidRequest);
      }
      final zero = await failInit(
        UploadInitRequest(
          requestId: 'req-valid-02',
          fileName: 'a.mp3',
          size: 0,
          sha256: sha,
        ),
      );
      expect(zero.statusCode, 400);
      final tooBig = await failInit(
        UploadInitRequest(
          requestId: 'req-valid-03',
          fileName: 'a.mp3',
          size: maxUploadBytes + 1,
          sha256: sha,
        ),
      );
      expect(tooBig.statusCode, 413);
      expect(tooBig.code, ApiErrorCodes.payloadTooLarge);
      // Uppercase SHA is normalized to lower case.
      final ok = await f.init('a.mp3', bytes, sha256Hex: sha.toUpperCase());
      expect(ok.task!.sha256, sha);
    });

    test(
      'requestId replay returns the same task and rejects a different payload',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(10);
        final first = await f.init(
          'song.mp3',
          bytes,
          requestId: 'req-replay-1',
        );
        final task = first.task!;
        await f.service.appendChunk(task.id, 0, bytes.sublist(0, 4));

        final replay = await f.init(
          'song.mp3',
          bytes,
          requestId: 'req-replay-1',
        );
        expect(replay.created, isFalse);
        expect(replay.isDuplicate, isFalse);
        expect(replay.task!.id, task.id);
        expect(replay.task!.offsetBytes, 4);
        expect(await f.store.listUploadTasks(), hasLength(1));

        await expectLater(
          f.init('other.mp3', bytes, requestId: 'req-replay-1'),
          throwsA(
            isA<UploadServiceException>()
                .having((e) => e.statusCode, 'status', 409)
                .having(
                  (e) => e.code,
                  'code',
                  ApiErrorCodes.uploadRequestConflict,
                ),
          ),
        );
        expect(await f.store.listUploadTasks(), hasLength(1));
      },
    );
  });

  group('UploadService main flow', () {
    test(
      'a content probe that accepts the temp path keeps the design-order flow',
      () async {
        final f = await createUploadTestFixture();
        f.platform.inspectOverride = (path) async =>
            const AudioUploadInspection(
              detectedFormat: 'mp3',
              extensionMatches: true,
              playable: true,
              tagsReadable: true,
            );
        final bytes = uploadBytes(24, seed: 88);
        final a = await f.init('a.mp3', bytes);
        final b = await f.init('b.mp3', bytes);
        await f.service.appendChunk(a.task!.id, 0, bytes);
        await f.service.appendChunk(b.task!.id, 0, bytes);
        final first = await f.service.complete(a.task!.id);
        final second = await f.service.complete(b.task!.id);
        expect(first.status, 'completed');
        expect(second.status, 'duplicate');
        expect(second.trackId, first.trackId);
        expect(f.platform.inspectCalls, 2);
        expect(
          File(
            f.absolute('Uploads/.personal-music-incoming/${a.task!.id}.mp3'),
          ).existsSync(),
          isFalse,
        );
        expect(File(f.absolute('Uploads/b.mp3')).existsSync(), isFalse);
        expect(File(f.absolute('Uploads/a.mp3')).existsSync(), isTrue);
        expect(await f.store.listTracks(), hasLength(1));
      },
    );

    test('init -> chunks -> complete ingests the track atomically', () async {
      final f = await createUploadTestFixture();
      final bytes = uploadBytes(37, seed: 3);
      f.platform.identity = const FileIdentity(
        volumeSerialHex: '0123456789abcdef',
        fileIdHex: '0123456789abcdef0123456789abcdef',
      );
      final init = await f.init('Song.MP3', bytes);
      final taskId = init.task!.id;
      final first = await f.service.appendChunk(
        taskId,
        0,
        bytes.sublist(0, 20),
      );
      expect(first.offsetBytes, 20);
      expect(first.state, UploadTaskState.receiving);
      final tempFile = File(f.absolute(init.task!.tempRelPath));
      expect(tempFile.lengthSync(), 20);
      final second = await f.service.appendChunk(taskId, 20, bytes.sublist(20));
      expect(second.offsetBytes, bytes.length);
      expect(second.expiresAt, DateTime.utc(2026, 12, 29, 10));

      final result = await f.service.complete(taskId);
      expect(result.status, 'completed');
      expect(result.taskId, taskId);
      expect(result.fileName, 'Song.mp3');
      expect(result.finalName, 'Song.mp3');
      final trackId = result.trackId;
      final track = await f.store.getTrack(trackId);
      expect(track, isNotNull);
      expect(track!.rootId, f.root.id);
      expect(track.relativePath, 'Uploads/Song.mp3');
      expect(track.fileName, 'Song.mp3');
      expect(track.title, 'Uploaded Song');
      expect(track.artist, 'Test Artist');
      expect(track.album, 'Test Album');
      expect(track.year, 2026);
      expect(track.trackNumber, 3);
      expect(track.coverSha256, isNotNull);
      expect(track.coverRelPath, isNotNull);
      expect(
        File(p.join(f.coverDir.path, track.coverRelPath!)).existsSync(),
        isTrue,
      );
      final state = await f.store.getTrackFileState(trackId);
      expect(state!.contentSha256, uploadSha256(bytes));
      expect(state.metadataVersion, 1);
      expect(state.volumeSerialHex, '0123456789abcdef');
      expect(state.fileIdHex, '0123456789abcdef0123456789abcdef');

      final task = (await f.store.getUploadTask(taskId))!;
      expect(task.state, UploadTaskState.completed);
      expect(task.resultTrackId, trackId);
      expect(task.targetRelPath, 'Uploads/Song.mp3');
      expect(task.errorCode, isNull);
      expect(task.completedAt, isNotNull);
      expect(task.expiresAt, DateTime.utc(2027, 1, 4, 10));
      expect(File(f.absolute('Uploads/Song.mp3')).existsSync(), isTrue);
      expect(
        File(f.absolute('Uploads/Song.mp3')).readAsBytesSync(),
        orderedEquals(bytes),
      );
      expect(tempFile.existsSync(), isFalse);

      // Idempotent replay returns the same result and does not re-ingest.
      final replay = await f.service.complete(taskId);
      expect(replay.status, 'completed');
      expect(replay.trackId, trackId);
      expect(await f.store.listTracks(), hasLength(1));
      // The real-filesystem test platform mirrors the Rust probe: the `.part`
      // temp path is rejected by extension, so the final path is re-inspected.
      expect(f.platform.inspectCalls, 2);
    });

    test('completes a second upload with the next manual rank', () async {
      final f = await createUploadTestFixture();
      final first = await f.upload('a.mp3', uploadBytes(10, seed: 1));
      final second = await f.upload('b.mp3', uploadBytes(12, seed: 2));
      expect(first.status, 'completed');
      expect(second.status, 'completed');
      final order = await f.store.loadManualOrder();
      expect(order.tracks.map((t) => t.id).toList(), <String>[
        first.trackId,
        second.trackId,
      ]);
    });

    test('incomplete upload returns 409 UPLOAD_INCOMPLETE', () async {
      final f = await createUploadTestFixture();
      final bytes = uploadBytes(20);
      final init = await f.init('song.mp3', bytes);
      await f.service.appendChunk(init.task!.id, 0, bytes.sublist(0, 5));
      await expectLater(
        f.service.complete(init.task!.id),
        throwsA(
          isA<UploadServiceException>()
              .having((e) => e.statusCode, 'status', 409)
              .having((e) => e.code, 'code', ApiErrorCodes.uploadIncomplete),
        ),
      );
      final task = (await f.store.getUploadTask(init.task!.id))!;
      expect(task.state, UploadTaskState.receiving);
    });

    test(
      'checksum mismatch fails the task, deletes the temp file and returns 422',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(16);
        final wrongSha = uploadSha256(uploadBytes(16, seed: 99));
        final init = await f.service.init(
          UploadInitRequest(
            requestId: 'req-checksum-1',
            fileName: 'song.mp3',
            size: bytes.length,
            sha256: wrongSha,
          ),
        );
        final taskId = init.task!.id;
        await f.service.appendChunk(taskId, 0, bytes);
        await expectLater(
          f.service.complete(taskId),
          throwsA(
            isA<UploadServiceException>()
                .having((e) => e.statusCode, 'status', 422)
                .having(
                  (e) => e.code,
                  'code',
                  ApiErrorCodes.uploadChecksumMismatch,
                ),
          ),
        );
        final task = (await f.store.getUploadTask(taskId))!;
        expect(task.state, UploadTaskState.failed);
        expect(task.errorCode, ApiErrorCodes.uploadChecksumMismatch);
        expect(File(f.absolute(task.tempRelPath)).existsSync(), isFalse);
        expect(File(f.absolute('Uploads/song.mp3')).existsSync(), isFalse);
        expect(await f.store.listTracks(), isEmpty);
      },
    );

    test(
      'size mismatch and missing temp file fail with checksum mismatch',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(16);
        final first = await f.init('a.mp3', bytes);
        await f.service.appendChunk(first.task!.id, 0, bytes);
        final temp = File(f.absolute(first.task!.tempRelPath));
        await temp.writeAsBytes(bytes.sublist(0, 8), flush: true);
        await expectLater(
          f.service.complete(first.task!.id),
          throwsA(
            isA<UploadServiceException>().having(
              (e) => e.code,
              'code',
              ApiErrorCodes.uploadChecksumMismatch,
            ),
          ),
        );
        expect(temp.existsSync(), isFalse);
        expect(
          (await f.store.getUploadTask(first.task!.id))!.state,
          UploadTaskState.failed,
        );

        final second = await f.upload('b.mp3', uploadBytes(9, seed: 2));
        expect(second.status, 'completed');
        final thirdInit = await f.init('c.mp3', uploadBytes(11, seed: 3));
        await f.service.appendChunk(
          thirdInit.task!.id,
          0,
          uploadBytes(11, seed: 3),
        );
        File(f.absolute(thirdInit.task!.tempRelPath)).deleteSync();
        await expectLater(
          f.service.complete(thirdInit.task!.id),
          throwsA(
            isA<UploadServiceException>().having(
              (e) => e.code,
              'code',
              ApiErrorCodes.uploadChecksumMismatch,
            ),
          ),
        );
        expect(
          (await f.store.getUploadTask(thirdInit.task!.id))!.state,
          UploadTaskState.failed,
        );
      },
    );

    test(
      'unsupported content and metadata failures return 415 with no final file',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(12);
        final init = await f.init('song.mp3', bytes);
        await f.service.appendChunk(init.task!.id, 0, bytes);
        f.platform.inspectOverride = (path) async =>
            const AudioUploadInspection(
              detectedFormat: 'flac',
              extensionMatches: false,
              playable: true,
              tagsReadable: true,
            );
        await expectLater(
          f.service.complete(init.task!.id),
          throwsA(
            isA<UploadServiceException>()
                .having((e) => e.statusCode, 'status', 415)
                .having(
                  (e) => e.code,
                  'code',
                  ApiErrorCodes.uploadUnsupportedMedia,
                ),
          ),
        );
        var task = (await f.store.getUploadTask(init.task!.id))!;
        expect(task.state, UploadTaskState.failed);
        expect(task.errorCode, ApiErrorCodes.uploadUnsupportedMedia);
        expect(File(f.absolute(task.tempRelPath)).existsSync(), isFalse);
        expect(File(f.absolute('Uploads/song.mp3')).existsSync(), isFalse);
        f.platform.inspectOverride = null;

        final failing = await createUploadTestFixture(
          metadataReader: (path, {required includeCover}) async {
            throw StateError('metadata broken');
          },
        );
        final secondBytes = uploadBytes(12);
        final second = await failing.init('broken.mp3', secondBytes);
        await failing.service.appendChunk(second.task!.id, 0, secondBytes);
        await expectLater(
          failing.service.complete(second.task!.id),
          throwsA(
            isA<UploadServiceException>().having(
              (e) => e.code,
              'code',
              ApiErrorCodes.uploadUnsupportedMedia,
            ),
          ),
        );
        task = (await failing.store.getUploadTask(second.task!.id))!;
        expect(task.state, UploadTaskState.failed);
        expect(
          File(failing.absolute('Uploads/broken.mp3')).existsSync(),
          isFalse,
        );
        expect(await failing.store.listTracks(), isEmpty);
      },
    );

    test(
      'inspect IO errors keep the task receiving and can be retried',
      () async {
        final f = await createUploadTestFixture();
        final bytes = uploadBytes(12);
        final init = await f.init('song.mp3', bytes);
        await f.service.appendChunk(init.task!.id, 0, bytes);
        f.platform.inspectOverride = (path) async {
          throw const UploadPlatformException(UploadPlatformError.ioError);
        };
        await expectLater(
          f.service.complete(init.task!.id),
          throwsA(
            isA<UploadServiceException>()
                .having((e) => e.statusCode, 'status', 500)
                .having((e) => e.code, 'code', ApiErrorCodes.uploadIoError),
          ),
        );
        var task = (await f.store.getUploadTask(init.task!.id))!;
        expect(task.state, UploadTaskState.receiving);
        expect(task.errorCode, ApiErrorCodes.uploadIoError);
        expect(File(f.absolute(task.tempRelPath)).existsSync(), isTrue);
        f.platform.inspectOverride = null;
        final result = await f.service.complete(init.task!.id);
        expect(result.status, 'completed');
      },
    );
  });
}
