import 'dart:convert';
import 'dart:io';

import 'package:pc_core/pc_core.dart';
import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import '../support/harness.dart';
import 'upload_http_test_utils.dart';
import 'upload_service_test_utils.dart';

const String _requestId = 'req-http-0001';
const String _fileName = 'SecretSongName.mp3';
const String _missingTask = '00000000-0000-4000-8000-000000000000';

void main() {
  group('upload HTTP auth and remote policy', () {
    test('all upload endpoints require a valid Bearer token', () async {
      final h = await createUploadHttpHarness();
      final bytes = uploadBytes(10);
      final requests = <Future<HttpResult> Function(Map<String, String>)>[
        (headers) => h.fetch(
          'POST',
          h.uri(ApiPaths.uploadInit),
          headers: headers,
          body: jsonEncode(<String, Object?>{
            'requestId': _requestId,
            'fileName': _fileName,
            'size': bytes.length,
            'sha256': uploadSha256(bytes),
          }),
        ),
        (headers) => h.fetch(
          'PUT',
          h.uri(ApiPaths.uploadChunk(_missingTask), <String, String>{
            'offset': '0',
          }),
          headers: headers,
          rawBody: <int>[1],
        ),
        (headers) => h.fetch(
          'GET',
          h.uri(ApiPaths.uploadStatus(_missingTask)),
          headers: headers,
        ),
        (headers) => h.fetch(
          'POST',
          h.uri(ApiPaths.uploadComplete(_missingTask)),
          headers: headers,
        ),
        (headers) => h.fetch(
          'POST',
          h.uri(ApiPaths.uploadAbort(_missingTask)),
          headers: headers,
        ),
      ];
      for (final headers in <Map<String, String>>[
        const <String, String>{},
        const <String, String>{'authorization': 'Basic abc'},
        <String, String>{'authorization': 'Bearer ${'A' * 43}'},
      ]) {
        for (final send in requests) {
          final result = await send(headers);
          expectErrorEnvelope(
            result,
            status: 401,
            code: ApiErrorCodes.unauthorized,
          );
          expect(result.header('www-authenticate'), 'Bearer');
          expect(result.body, isNot(contains('SecretSongName')));
        }
      }
    });

    test(
      'remote public addresses are forbidden after authentication',
      () async {
        final h = await createUploadHttpHarness(
          remoteAddress: InternetAddress('203.0.113.5'),
        );
        final token = await h.pairAndGetToken();
        final bytes = uploadBytes(8);
        final result = await h.init(token, _requestId, _fileName, bytes);
        expectErrorEnvelope(
          result,
          status: 403,
          code: ApiErrorCodes.uploadForbiddenRemote,
        );
        // Unauthenticated requests still fail with 401 first.
        final unauth = await h.fetch(
          'POST',
          h.uri(ApiPaths.uploadInit),
          body: '{}',
        );
        expectErrorEnvelope(
          unauth,
          status: 401,
          code: ApiErrorCodes.unauthorized,
        );
      },
    );

    test('loopback/private/link-local remote addresses are allowed', () async {
      final h = await createUploadHttpHarness(
        remoteAddress: InternetAddress('192.168.1.50'),
      );
      final token = await h.pairAndGetToken();
      final bytes = uploadBytes(8);
      final result = await h.init(token, _requestId, _fileName, bytes);
      expect(result.statusCode, 201, reason: result.body);
    });

    test('classifies allowed remote addresses', () {
      for (final value in <String>[
        '127.0.0.1',
        '127.1.2.3',
        '10.0.0.1',
        '172.16.0.1',
        '172.31.255.255',
        '192.168.1.1',
        '169.254.10.20',
        '::1',
        'fc00::1',
        'fd12:3456::1',
        'fe80::1',
        '::ffff:127.0.0.1',
        '::ffff:192.168.1.2',
      ]) {
        expect(
          isAllowedUploadRemoteAddress(InternetAddress(value)),
          isTrue,
          reason: value,
        );
      }
      for (final value in <String>[
        '8.8.8.8',
        '172.15.0.1',
        '172.32.0.1',
        '192.169.0.1',
        '169.253.0.1',
        '0.0.0.0',
        '2001:db8::1',
        'fec0::1',
        '::ffff:8.8.8.8',
        '::2',
        'ff02::1',
      ]) {
        expect(
          isAllowedUploadRemoteAddress(InternetAddress(value)),
          isFalse,
          reason: value,
        );
      }
    });

    test('matches an address to the configured remote resolver only', () async {
      final h = await createUploadHttpHarness();
      final token = await h.pairAndGetToken();
      final bytes = uploadBytes(8);
      final other = await createUploadHttpHarness(
        remoteAddress: InternetAddress('203.0.113.99'),
      );
      final otherToken = await other.pairAndGetToken();
      final rejected = await other.init(
        otherToken,
        _requestId,
        _fileName,
        bytes,
      );
      expectErrorEnvelope(
        rejected,
        status: 403,
        code: ApiErrorCodes.uploadForbiddenRemote,
      );
      // The same token is not valid for another server instance.
      final cross = await h.init(otherToken, _requestId, _fileName, bytes);
      expectErrorEnvelope(cross, status: 401, code: ApiErrorCodes.unauthorized);
      expect(
        (await h.init(token, _requestId, _fileName, bytes)).statusCode,
        201,
      );
    });
  });

  group('upload HTTP info and end-to-end', () {
    test('info advertises upload only when the service is mounted', () async {
      final h = await createUploadHttpHarness();
      final withService = await h.fetch('GET', h.uri(ApiPaths.info));
      final info = ServerInfo.fromJson(withService.json);
      expect(info.capabilities.upload, isTrue);
      expect(info.capabilities.tagEdit, isFalse);
      expect(info.capabilities.library, isFalse);
      expect(info.capabilities.playlists, isFalse);
      expect(info.apiVersion, ApiMetadata.apiVersion);
      expect(
        (withService.json! as Map<String, dynamic>)['capabilities']
            as Map<String, dynamic>,
        containsPair('upload', true),
      );

      final bare = await startHarness();
      final without = await bare.fetch('GET', bare.uri(ApiPaths.info));
      final bareInfo = ServerInfo.fromJson(without.json);
      expect(bareInfo.capabilities.upload, isFalse);
      expect(bareInfo.capabilities.tagEdit, isFalse);
      final absent = await bare.fetch('POST', bare.uri(ApiPaths.uploadInit));
      expectErrorEnvelope(absent, status: 404, code: ApiErrorCodes.notFound);
    });

    test(
      'init -> chunk -> status -> complete -> stream/info over real HTTP',
      () async {
        final h = await createUploadHttpHarness();
        final token = await h.pairAndGetToken();
        final bytes = uploadBytes(24, seed: 31);

        final init = await h.init(token, _requestId, _fileName, bytes);
        expect(init.statusCode, 201, reason: init.body);
        final initJson = init.json! as Map<String, dynamic>;
        expect(initJson.keys.toSet(), <String>{
          'status',
          'taskId',
          'state',
          'chunkSize',
          'offsetBytes',
          'sizeBytes',
          'sha256',
          'fileName',
          'expiresAt',
        });
        expect(initJson['status'], 'upload');
        expect(initJson['state'], 'receiving');
        expect(initJson['chunkSize'], 4194304);
        expect(initJson['offsetBytes'], 0);
        expect(initJson['sizeBytes'], bytes.length);
        expect(initJson['sha256'], uploadSha256(bytes));
        expect(initJson['fileName'], _fileName);
        expect(initJson['expiresAt'], '2026-12-29T10:00:00Z');
        final taskId = initJson['taskId']! as String;
        expect(initJson['taskId'], matches(UploadLimits.taskIdPattern));

        final first = await h.chunk(token, taskId, 0, bytes.sublist(0, 10));
        expect(first.statusCode, 200, reason: first.body);
        expect(first.json, <String, Object?>{
          'taskId': taskId,
          'offsetBytes': 10,
          'state': 'receiving',
        });
        final second = await h.chunk(token, taskId, 10, bytes.sublist(10));
        expect(second.statusCode, 200, reason: second.body);
        expect((second.json! as Map<String, dynamic>)['offsetBytes'], 24);

        final status = await h.status(token, taskId);
        expect(status.statusCode, 200);
        final statusJson = status.json! as Map<String, dynamic>;
        expect(statusJson['status'], 'upload');
        expect(statusJson['state'], 'receiving');
        expect(statusJson['offsetBytes'], 24);
        expect(statusJson['sizeBytes'], 24);
        expect(statusJson['sha256'], uploadSha256(bytes));
        expect(statusJson['fileName'], _fileName);
        expect(statusJson['expiresAt'], '2026-12-29T10:00:00Z');
        expect(statusJson['recovered'], isFalse);
        expect(statusJson.containsKey('trackId'), isFalse);

        final complete = await h.complete(token, taskId);
        expect(complete.statusCode, 200, reason: complete.body);
        final completeJson = complete.json! as Map<String, dynamic>;
        expect(completeJson.keys.toSet(), <String>{
          'status',
          'taskId',
          'trackId',
          'fileName',
          'finalName',
        });
        expect(completeJson['status'], 'completed');
        expect(completeJson['taskId'], taskId);
        expect(completeJson['fileName'], _fileName);
        expect(completeJson['finalName'], _fileName);
        final trackId = completeJson['trackId']! as String;
        expect(
          File(
            '${h.rootDir.path}${Platform.pathSeparator}Uploads${Platform.pathSeparator}$_fileName',
          ).existsSync(),
          isTrue,
        );
        final track = await h.store.getTrack(trackId);
        expect(track!.title, 'Uploaded Song');

        final replay = await h.complete(token, taskId, body: '{}');
        expect(replay.statusCode, 200);
        expect((replay.json! as Map<String, dynamic>)['trackId'], trackId);
        final completedStatus = await h.status(token, taskId);
        final completedJson = completedStatus.json! as Map<String, dynamic>;
        expect(completedJson['state'], 'completed');
        expect(completedJson['trackId'], trackId);
        expect(completedJson['finalName'], _fileName);

        // Existing probe stream still works and the info snapshot is unchanged.
        final stream = await h.fetch(
          'GET',
          h.uri(ApiPaths.stream('alpha.mp3')),
          headers: h.bearer(token),
        );
        expect(stream.statusCode, 200);
        expect(stream.bodyBytes, orderedEquals(uploadBytes(32, seed: 42)));
        final info = await h.fetch('GET', h.uri(ApiPaths.info));
        final infoJson = ServerInfo.fromJson(info.json);
        expect(infoJson.trackCount, 1);
        expect(infoJson.capabilities.upload, isTrue);
      },
    );

    test('replay and conflict for requestId over HTTP', () async {
      final h = await createUploadHttpHarness();
      final token = await h.pairAndGetToken();
      final bytes = uploadBytes(12);
      final first = await h.init(token, _requestId, _fileName, bytes);
      final taskId = (first.json! as Map<String, dynamic>)['taskId'];
      await h.chunk(token, taskId as String, 0, bytes.sublist(0, 5));
      final replay = await h.init(token, _requestId, _fileName, bytes);
      expect(replay.statusCode, 200, reason: replay.body);
      expect((replay.json! as Map<String, dynamic>)['taskId'], taskId);
      expect((replay.json! as Map<String, dynamic>)['offsetBytes'], 5);
      final conflict = await h.init(token, _requestId, 'OtherName.mp3', bytes);
      expectErrorEnvelope(
        conflict,
        status: 409,
        code: ApiErrorCodes.uploadRequestConflict,
      );
      final conflictSha = await h.init(
        token,
        _requestId,
        _fileName,
        bytes,
        sha256Hex: uploadSha256(uploadBytes(12, seed: 77)),
      );
      expectErrorEnvelope(
        conflictSha,
        status: 409,
        code: ApiErrorCodes.uploadRequestConflict,
      );
    });

    test(
      'known content returns 200 duplicate on init without a second task',
      () async {
        final h = await createUploadHttpHarness();
        final token = await h.pairAndGetToken();
        final bytes = uploadBytes(12, seed: 5);
        final init = await h.init(token, _requestId, _fileName, bytes);
        final taskId =
            (init.json! as Map<String, dynamic>)['taskId']! as String;
        await h.chunk(token, taskId, 0, bytes);
        final complete = await h.complete(token, taskId);
        final trackId =
            (complete.json! as Map<String, dynamic>)['trackId']! as String;
        final duplicate = await h.init(
          token,
          'req-http-0002',
          'CopyName.mp3',
          bytes,
        );
        expect(duplicate.statusCode, 200);
        expect(duplicate.json, <String, Object?>{
          'status': 'duplicate',
          'trackId': trackId,
        });
        expect(await h.store.listUploadTasks(), hasLength(1));
      },
    );

    test(
      'init validation and size/space errors map to the frozen codes',
      () async {
        final h = await createUploadHttpHarness();
        final token = await h.pairAndGetToken();
        final bytes = uploadBytes(10);
        final badJson = await h.fetch(
          'POST',
          h.uri(ApiPaths.uploadInit),
          headers: h.bearer(token),
          body: '{',
        );
        expectErrorEnvelope(
          badJson,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        final missingFields = await h.fetch(
          'POST',
          h.uri(ApiPaths.uploadInit),
          headers: h.bearer(token),
          body: jsonEncode(<String, Object?>{'requestId': _requestId}),
        );
        expectErrorEnvelope(
          missingFields,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        final invalidFileName = await h.init(token, _requestId, '..', bytes);
        expectErrorEnvelope(
          invalidFileName,
          status: 400,
          code: ApiErrorCodes.uploadInvalidFileName,
        );
        for (final name in <String>['song.ogg', 'song.txt']) {
          final result = await h.init(token, _requestId, name, bytes);
          expectErrorEnvelope(
            result,
            status: 415,
            code: ApiErrorCodes.uploadUnsupportedMedia,
          );
        }
        final oversized = await h.init(
          token,
          _requestId,
          _fileName,
          bytes,
          size: maxUploadBytes + 1,
        );
        expectErrorEnvelope(
          oversized,
          status: 413,
          code: ApiErrorCodes.payloadTooLarge,
        );
        final hugeBody = await h.fetch(
          'POST',
          h.uri(ApiPaths.uploadInit),
          headers: h.bearer(token),
          body: jsonEncode(<String, Object?>{
            'requestId': _requestId,
            'fileName': _fileName,
            'size': bytes.length,
            'sha256': uploadSha256(bytes),
            'pad': 'x' * 17000,
          }),
        );
        expectErrorEnvelope(
          hugeBody,
          status: 413,
          code: ApiErrorCodes.payloadTooLarge,
        );
        h.platform.freeBytesValue = 0;
        final noSpace = await h.init(token, _requestId, _fileName, bytes);
        expectErrorEnvelope(
          noSpace,
          status: 507,
          code: ApiErrorCodes.uploadInsufficientSpace,
        );
        expect(await h.store.listUploadTasks(), isEmpty);
        // The same requestId can be retried after space is freed.
        h.platform.freeBytesValue = 1 << 30;
        final retried = await h.init(token, _requestId, _fileName, bytes);
        expect(retried.statusCode, 201);
      },
    );
  });

  group('upload HTTP chunk/status/complete/abort errors', () {
    Future<(UploadHttpHarness, String, String)> startTask(
      List<int> bytes, {
      String fileName = _fileName,
      String requestId = _requestId,
    }) async {
      final h = await createUploadHttpHarness();
      final token = await h.pairAndGetToken();
      final init = await h.init(token, requestId, fileName, bytes);
      expect(init.statusCode, 201, reason: init.body);
      final taskId = (init.json! as Map<String, dynamic>)['taskId']! as String;
      return (h, token, taskId);
    }

    test(
      'missing Content-Length is 411 and bad lengths/offsets map to 413/416/400/404',
      () async {
        final bytes = uploadBytes(20);
        final (h, token, taskId) = await startTask(bytes);
        final missingLength = await h.fetch(
          'PUT',
          h.uri(ApiPaths.uploadChunk(taskId), <String, String>{'offset': '0'}),
          headers: <String, String>{
            ...h.bearer(token),
            'content-type': 'application/octet-stream',
          },
          rawBody: <int>[1, 2, 3],
          chunked: true,
        );
        expectErrorEnvelope(
          missingLength,
          status: 411,
          code: ApiErrorCodes.lengthRequired,
        );
        final zeroLength = await h.fetch(
          'PUT',
          h.uri(ApiPaths.uploadChunk(taskId), <String, String>{'offset': '0'}),
          headers: h.bearer(token),
          rawBody: const <int>[],
        );
        expectErrorEnvelope(
          zeroLength,
          status: 413,
          code: ApiErrorCodes.payloadTooLarge,
        );
        final tooLarge = await h.fetch(
          'PUT',
          h.uri(ApiPaths.uploadChunk(taskId), <String, String>{'offset': '0'}),
          headers: h.bearer(token),
          rawBody: List<int>.filled(uploadChunkSize + 1, 1),
        );
        expectErrorEnvelope(
          tooLarge,
          status: 413,
          code: ApiErrorCodes.payloadTooLarge,
        );
        final beyondSize = await h.fetch(
          'PUT',
          h.uri(ApiPaths.uploadChunk(taskId), <String, String>{'offset': '0'}),
          headers: h.bearer(token),
          rawBody: List<int>.filled(21, 1),
        );
        expectErrorEnvelope(
          beyondSize,
          status: 413,
          code: ApiErrorCodes.payloadTooLarge,
        );
        final wrongOffset = await h.chunk(
          token,
          taskId,
          5,
          bytes.sublist(5, 10),
        );
        expectErrorEnvelope(
          wrongOffset,
          status: 416,
          code: ApiErrorCodes.uploadOffsetMismatch,
        );
        expect(wrongOffset.header('upload-offset'), '0');
        expect(wrongOffset.header('upload-expires'), '2026-12-29T10:00:00Z');
        final badOffset = await h.fetch(
          'PUT',
          h.uri('/api/upload/$taskId/chunk', <String, String>{'offset': 'x'}),
          headers: h.bearer(token),
          rawBody: <int>[1],
        );
        expectErrorEnvelope(
          badOffset,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        final missing = await h.fetch(
          'PUT',
          h.uri(ApiPaths.uploadChunk(_missingTask), <String, String>{
            'offset': '0',
          }),
          headers: h.bearer(token),
          rawBody: <int>[1],
        );
        expectErrorEnvelope(
          missing,
          status: 404,
          code: ApiErrorCodes.uploadNotFound,
        );
      },
    );

    test(
      '409 state conflicts, 404 missing task and 410 expired over HTTP',
      () async {
        final bytes = uploadBytes(20);
        final (h, token, taskId) = await startTask(bytes);
        await h.chunk(token, taskId, 0, bytes.sublist(0, 5));
        final incomplete = await h.complete(token, taskId);
        expectErrorEnvelope(
          incomplete,
          status: 409,
          code: ApiErrorCodes.uploadIncomplete,
        );
        final missingStatus = await h.status(token, _missingTask);
        expectErrorEnvelope(
          missingStatus,
          status: 404,
          code: ApiErrorCodes.uploadNotFound,
        );
        h.clock.advance(const Duration(hours: 24));
        final expired = await h.status(token, taskId);
        expectErrorEnvelope(
          expired,
          status: 410,
          code: ApiErrorCodes.uploadExpired,
        );
        final expiredComplete = await h.complete(token, taskId);
        expectErrorEnvelope(
          expiredComplete,
          status: 410,
          code: ApiErrorCodes.uploadExpired,
        );
        final expiredChunk = await h.chunk(
          token,
          taskId,
          5,
          bytes.sublist(5, 8),
        );
        expectErrorEnvelope(
          expiredChunk,
          status: 410,
          code: ApiErrorCodes.uploadExpired,
        );
        final abortExpired = await h.abort(token, taskId);
        expectErrorEnvelope(
          abortExpired,
          status: 410,
          code: ApiErrorCodes.uploadExpired,
        );
      },
    );

    test('abort flow and idempotency over HTTP', () async {
      final bytes = uploadBytes(20);
      final (h, token, taskId) = await startTask(bytes);
      await h.chunk(token, taskId, 0, bytes.sublist(0, 5));
      final aborted = await h.abort(token, taskId);
      expect(aborted.statusCode, 200);
      expect(aborted.json, <String, Object?>{
        'taskId': taskId,
        'state': 'aborted',
      });
      final again = await h.abort(token, taskId);
      expect(again.statusCode, 200);
      final status = await h.status(token, taskId);
      expect(status.statusCode, 200);
      expect((status.json! as Map<String, dynamic>)['state'], 'aborted');
      final chunk = await h.chunk(token, taskId, 5, bytes.sublist(5, 8));
      expectErrorEnvelope(
        chunk,
        status: 409,
        code: ApiErrorCodes.uploadStateConflict,
      );
      final complete = await h.complete(token, taskId);
      expectErrorEnvelope(
        complete,
        status: 409,
        code: ApiErrorCodes.uploadStateConflict,
      );
      final missingAbort = await h.abort(token, _missingTask);
      expectErrorEnvelope(
        missingAbort,
        status: 404,
        code: ApiErrorCodes.uploadNotFound,
      );
    });

    test(
      'checksum mismatch, unsupported content and failed-state complete',
      () async {
        final bytes = uploadBytes(16, seed: 41);
        final wrongSha = uploadSha256(uploadBytes(16, seed: 42));
        final (h, token, taskId) = await (() async {
          final harness = await createUploadHttpHarness();
          final t = await harness.pairAndGetToken();
          final init = await harness.init(
            t,
            _requestId,
            _fileName,
            bytes,
            sha256Hex: wrongSha,
          );
          final id = (init.json! as Map<String, dynamic>)['taskId']! as String;
          await harness.chunk(t, id, 0, bytes);
          return (harness, t, id);
        })();
        final mismatch = await h.complete(token, taskId);
        expectErrorEnvelope(
          mismatch,
          status: 422,
          code: ApiErrorCodes.uploadChecksumMismatch,
        );
        final failedAgain = await h.complete(token, taskId);
        expectErrorEnvelope(
          failedAgain,
          status: 409,
          code: ApiErrorCodes.uploadStateConflict,
        );
        final failedStatus = await h.status(token, taskId);
        expect(failedStatus.statusCode, 200);
        final failJson = failedStatus.json! as Map<String, dynamic>;
        expect(failJson['state'], 'failed');
        expect(
          (failJson['error']! as Map<String, dynamic>)['code'],
          ApiErrorCodes.uploadChecksumMismatch,
        );

        final (h2, token2, task2) = await startTask(
          uploadBytes(16, seed: 43),
          requestId: 'req-http-0003',
        );
        await h2.chunk(token2, task2, 0, uploadBytes(16, seed: 43));
        h2.platform.inspectOverride = (path) async =>
            const AudioUploadInspection(
              detectedFormat: 'flac',
              extensionMatches: false,
              playable: true,
              tagsReadable: true,
            );
        final unsupported = await h2.complete(token2, task2);
        expectErrorEnvelope(
          unsupported,
          status: 415,
          code: ApiErrorCodes.uploadUnsupportedMedia,
        );
        final status2 = await h2.status(token2, task2);
        expect((status2.json! as Map<String, dynamic>)['state'], 'failed');
      },
    );

    test(
      'complete rejects malformed JSON and directory loss over HTTP',
      () async {
        final bytes = uploadBytes(10);
        final (h, token, taskId) = await startTask(bytes);
        await h.chunk(token, taskId, 0, bytes);
        final badBody = await h.complete(token, taskId, body: 'not-json');
        expectErrorEnvelope(
          badBody,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        await Directory(
          '${h.rootDir.path}${Platform.pathSeparator}Uploads',
        ).delete(recursive: true);
        final lost = await h.complete(token, taskId);
        expectErrorEnvelope(
          lost,
          status: 409,
          code: ApiErrorCodes.uploadDirUnavailable,
        );
      },
    );

    test(
      'wrong methods return 405 with Allow and logs contain only templates',
      () async {
        final bytes = uploadBytes(10);
        final (h, token, taskId) = await startTask(bytes);
        final wrongMethod = await h.fetch(
          'PUT',
          h.uri(ApiPaths.uploadInit),
          headers: h.bearer(token),
          rawBody: <int>[1],
        );
        expectErrorEnvelope(
          wrongMethod,
          status: 405,
          code: ApiErrorCodes.methodNotAllowed,
        );
        expect(wrongMethod.header('allow'), 'POST');
        await h.chunk(token, taskId, 0, bytes.sublist(0, 4));
        await h.status(token, taskId);
        await h.abort(token, taskId);
        final requestLogs = h.logs.skip(1).toList();
        const allowed = <String>{
          '/api/pair',
          '/api/upload/init',
          '/api/upload/<taskId>/chunk',
          '/api/upload/<taskId>/status',
          '/api/upload/<taskId>/abort',
          '/api/info',
          '/api/stream/<trackId>',
          '<unmatched>',
        };
        for (final line in requestLogs) {
          final parts = line.split(' ');
          expect(parts, hasLength(4), reason: line);
          expect(allowed, contains(parts[1]), reason: line);
        }
        final everything = h.logs.join('\n');
        expect(everything, isNot(contains(_fileName)));
        expect(everything, isNot(contains(taskId)));
        expect(everything, isNot(contains(token)));
        expect(everything, isNot(contains('offset=')));
        expect(everything, isNot(contains('.personal-music-incoming')));
        expect(everything, isNot(contains(h.tempDir.path)));
        expect(everything.toLowerCase(), isNot(contains('bearer')));
      },
    );

    test('server start runs recovery before serving', () async {
      String? taskId;
      final h = await createUploadHttpHarness(
        beforeStart: (store, service, platform) async {
          final bytes = uploadBytes(14, seed: 60);
          final init = await service.init(
            UploadInitRequest(
              requestId: 'req-startup-1',
              fileName: 'recovered.mp3',
              size: bytes.length,
              sha256: uploadSha256(bytes),
            ),
          );
          taskId = init.task!.id;
          await service.appendChunk(taskId!, 0, bytes);
          await store.setUploadTaskMerging(
            taskId!,
            targetRelPath: 'Uploads/recovered.mp3',
          );
        },
      );
      final token = await h.pairAndGetToken();
      final status = await h.status(token, taskId!);
      expect(status.statusCode, 200, reason: status.body);
      final json = status.json! as Map<String, dynamic>;
      expect(json['state'], 'completed');
      expect(json['recovered'], isTrue);
      expect(json['finalName'], 'recovered.mp3');
      expect(json['trackId'], isNotNull);
      expect(await h.store.listTracks(), hasLength(1));
    });
  });
}
