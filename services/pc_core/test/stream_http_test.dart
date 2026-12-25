import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

Future<(PcCoreHarness, String)> _pairedHarness({
  Map<String, List<int>>? files,
  bool singleFileMode = false,
}) async {
  final harness = await startHarness(
    files: files,
    singleFileMode: singleFileMode,
  );
  final token = await harness.pairAndGetToken();
  return (harness, token);
}

Future<void> _expectPartial(
  PcCoreHarness harness,
  String token,
  String rangeHeader, {
  required int start,
  required int end,
  String trackId = 'alpha.mp3',
}) async {
  final data = harness.files[trackId]!;
  final res = await harness.fetch(
    'GET',
    harness.streamUri(trackId),
    headers: <String, String>{...harness.bearer(token), 'range': rangeHeader},
  );
  expect(
    res.statusCode,
    206,
    reason: '$rangeHeader -> status ${res.statusCode}',
  );
  expect(
    res.bodyBytes,
    orderedEquals(data.sublist(start, end + 1)),
    reason: rangeHeader,
  );
  expect(res.header('content-range'), 'bytes $start-$end/${data.length}');
  expect(res.header('content-length'), '${end - start + 1}');
  expect(res.header('accept-ranges'), 'bytes');
  expect(res.header('etag'), isNotNull);
  expect(res.header('content-type'), isNotNull);
}

void main() {
  group('GET /api/stream/<trackId> authentication', () {
    test('rejects missing and malformed bearer credentials with 401', () async {
      final (harness, token) = await _pairedHarness();
      final data = harness.files['alpha.mp3']!;
      final cases = <Map<String, String>>[
        <String, String>{},
        <String, String>{'authorization': ''},
        <String, String>{'authorization': 'Bearer'},
        <String, String>{'authorization': 'Basic $token'},
        <String, String>{'authorization': 'Token $token'},
        <String, String>{'authorization': 'Bearer not-a-real-token'},
        <String, String>{
          'authorization': 'Bearer ${List.filled(43, 'A').join()}',
        },
        <String, String>{'authorization': 'Bearer $token extra'},
        <String, String>{'authorization': 'Bearer ${token.substring(0, 42)}'},
      ];

      for (final headers in cases) {
        final res = await harness.fetch(
          'GET',
          harness.streamUri('alpha.mp3'),
          headers: headers,
        );
        expectErrorEnvelope(res, status: 401, code: ApiErrorCodes.unauthorized);
        expect(res.header('www-authenticate'), 'Bearer');
        expect(res.body, isNot(contains(token)));
        expect(res.body, isNot(contains(harness.tempDir.path)));
        expect(res.body, isNot(contains('alpha.mp3')));
        expect(res.bodyBytes, isNot(orderedEquals(data)));
        expect(res.header('content-range'), isNull);
      }
    });

    test(
      'checks Authorization before track lookup and Range validation',
      () async {
        final (harness, token) = await _pairedHarness();

        final invalidRange = await harness.fetch(
          'GET',
          harness.streamUri('alpha.mp3'),
          headers: const <String, String>{'range': 'bytes=not-valid'},
        );
        expectErrorEnvelope(
          invalidRange,
          status: 401,
          code: ApiErrorCodes.unauthorized,
        );

        final missingTrack = await harness.fetch(
          'GET',
          harness.streamUri('does-not-exist.mp3'),
        );
        expectErrorEnvelope(
          missingTrack,
          status: 401,
          code: ApiErrorCodes.unauthorized,
        );

        final wrongToken = await harness.fetch(
          'GET',
          harness.streamUri('does-not-exist.mp3'),
          headers: harness.bearer(List.filled(43, 'B').join()),
        );
        expectErrorEnvelope(
          wrongToken,
          status: 401,
          code: ApiErrorCodes.unauthorized,
        );

        final bearerCase = await harness.fetch(
          'GET',
          harness.streamUri('alpha.mp3'),
          headers: <String, String>{'authorization': 'bearer $token'},
        );
        expect(bearerCase.statusCode, 200);
        expect(
          (await harness.fetch(
            'GET',
            harness.streamUri('alpha.mp3'),
            headers: <String, String>{'authorization': 'BEARER $token'},
          )).statusCode,
          200,
        );
      },
    );

    test('accepts an issued token repeatedly', () async {
      final (harness, token) = await _pairedHarness();
      for (var i = 0; i < 3; i++) {
        final res = await harness.fetch(
          'GET',
          harness.streamUri('alpha.mp3'),
          headers: harness.bearer(token),
        );
        expect(res.statusCode, 200, reason: 'request $i');
        expect(res.bodyBytes, orderedEquals(harness.files['alpha.mp3']!));
      }
    });
  });

  group('GET /api/stream/<trackId> full responses', () {
    test(
      'serves 200 with Accept-Ranges, content headers, and stable ETag',
      () async {
        final (harness, token) = await _pairedHarness();
        final data = harness.files['alpha.mp3']!;
        final res = await harness.fetch(
          'GET',
          harness.streamUri('alpha.mp3'),
          headers: harness.bearer(token),
        );

        expect(res.statusCode, 200);
        expect(res.bodyBytes, orderedEquals(data));
        expect(res.header('content-length'), '${data.length}');
        expect(res.header('accept-ranges'), 'bytes');
        expect(res.header('content-type'), 'audio/mpeg');
        expect(res.header('content-range'), isNull);

        final etag = res.header('etag');
        expect(etag, isNotNull);
        expect(etag, matches(RegExp(r'^"[0-9a-f]+-[0-9a-f]+"$')));

        final again = await harness.fetch(
          'GET',
          harness.streamUri('alpha.mp3'),
          headers: harness.bearer(token),
        );
        expect(again.statusCode, 200);
        expect(again.header('etag'), etag);
        expect(again.bodyBytes, orderedEquals(data));

        final flac = await harness.fetch(
          'GET',
          harness.streamUri('beta.flac'),
          headers: harness.bearer(token),
        );
        expect(flac.statusCode, 200);
        expect(flac.header('content-type'), 'audio/flac');
        expect(flac.bodyBytes, orderedEquals(harness.files['beta.flac']!));
      },
    );
  });

  group('GET /api/stream/<trackId> Range responses', () {
    test(
      'serves closed ranges with 206, Content-Range, and exact bytes',
      () async {
        final (harness, token) = await _pairedHarness();
        final length = harness.files['alpha.mp3']!.length;

        await _expectPartial(harness, token, 'bytes=0-9', start: 0, end: 9);
        await _expectPartial(harness, token, 'bytes=10-19', start: 10, end: 19);
        await _expectPartial(harness, token, 'bytes=0-0', start: 0, end: 0);
        await _expectPartial(
          harness,
          token,
          'bytes=${length - 7}-${length - 1}',
          start: length - 7,
          end: length - 1,
        );
        await _expectPartial(
          harness,
          token,
          'bytes=0-${length - 1}',
          start: 0,
          end: length - 1,
        );
      },
    );

    test('serves open-ended ranges through the final byte', () async {
      final (harness, token) = await _pairedHarness();
      final length = harness.files['alpha.mp3']!.length;

      await _expectPartial(harness, token, 'bytes=100-', start: 100, end: 256);
      await _expectPartial(
        harness,
        token,
        'bytes=${length - 1}-',
        start: length - 1,
        end: length - 1,
      );
      await _expectPartial(
        harness,
        token,
        'bytes=0-',
        start: 0,
        end: length - 1,
      );
    });

    test('serves suffix ranges from the end of the file', () async {
      final (harness, token) = await _pairedHarness();
      final length = harness.files['alpha.mp3']!.length;

      await _expectPartial(
        harness,
        token,
        'bytes=-16',
        start: length - 16,
        end: length - 1,
      );
      await _expectPartial(
        harness,
        token,
        'bytes=-1',
        start: length - 1,
        end: length - 1,
      );
      await _expectPartial(
        harness,
        token,
        'bytes=-$length',
        start: 0,
        end: length - 1,
      );
      await _expectPartial(
        harness,
        token,
        'bytes=-99999',
        start: 0,
        end: length - 1,
      );
    });

    test('clamps a range end beyond the file to the final byte', () async {
      final (harness, token) = await _pairedHarness();
      final length = harness.files['alpha.mp3']!.length;

      await _expectPartial(
        harness,
        token,
        'bytes=${length - 10}-99999',
        start: length - 10,
        end: length - 1,
      );
      await _expectPartial(
        harness,
        token,
        'bytes=0-999999',
        start: 0,
        end: length - 1,
      );
    });

    test(
      'rejects invalid or unsatisfiable ranges with 416 and JSON envelope',
      () async {
        final (harness, token) = await _pairedHarness();
        final data = harness.files['alpha.mp3']!;
        final invalidHeaders = <String>[
          'bytes=${data.length}-',
          'bytes=300-400',
          'bytes=10-5',
          'bytes=abc-def',
          'bytes=-0',
          'bytes=0-1,4-5',
          'items=0-1',
          'bytes=',
          'bytes=-',
          'bytes=0',
          'bytes=99999999999999999999999999-',
          'bytes=0-1 extra',
          'bytes= 0-1',
        ];

        for (final header in invalidHeaders) {
          final res = await harness.fetch(
            'GET',
            harness.streamUri('alpha.mp3'),
            headers: <String, String>{
              ...harness.bearer(token),
              'range': header,
            },
          );
          expectErrorEnvelope(
            res,
            status: 416,
            code: ApiErrorCodes.rangeNotSatisfiable,
          );
          expect(res.header('content-range'), 'bytes */${data.length}');
          expect(res.header('accept-ranges'), 'bytes');
          expect(res.bodyBytes, isNot(orderedEquals(data)));
          expect(res.body, isNot(contains(harness.tempDir.path)));
          expect(res.body, isNot(contains('alpha.mp3')));
        }

        // Invalid ranges must not invalidate the bearer token.
        final ok = await harness.fetch(
          'GET',
          harness.streamUri('alpha.mp3'),
          headers: harness.bearer(token),
        );
        expect(ok.statusCode, 200);
      },
    );
  });

  group('GET /api/stream/<trackId> track lookup', () {
    test('returns 404 for an unknown track without leaking paths', () async {
      final (harness, token) = await _pairedHarness();
      final res = await harness.fetch(
        'GET',
        harness.streamUri('missing-track.mp3'),
        headers: <String, String>{
          ...harness.bearer(token),
          'range': 'bytes=0-1',
        },
      );

      expectErrorEnvelope(res, status: 404, code: ApiErrorCodes.trackNotFound);
      expect(res.body, isNot(contains(harness.tempDir.path)));
      expect(res.body, isNot(contains('missing-track.mp3')));
      expect(res.header('content-range'), isNull);
    });

    test('does not serve nested files or escape the media root', () async {
      final (harness, token) = await _pairedHarness(
        files: <String, List<int>>{
          'alpha.mp3': syntheticBytes(17, seed: 1),
          'nested/secret.mp3': syntheticBytes(17, seed: 2),
        },
      );

      for (final id in <String>[
        'secret.mp3',
        'nested/secret.mp3',
        '../nested/secret.mp3',
        '..\\nested\\secret.mp3',
      ]) {
        final res = await harness.fetch(
          'GET',
          harness.streamUri(id),
          headers: harness.bearer(token),
        );
        expectErrorEnvelope(
          res,
          status: 404,
          code: ApiErrorCodes.trackNotFound,
        );
        expect(res.body, isNot(contains(harness.tempDir.path)));
      }

      final ok = await harness.fetch(
        'GET',
        harness.streamUri('alpha.mp3'),
        headers: harness.bearer(token),
      );
      expect(ok.statusCode, 200);
      expect(ok.bodyBytes, orderedEquals(harness.files['alpha.mp3']!));
    });

    test('resolves a percent-encoded non-ASCII file name', () async {
      const trackName = '曲目 一 (test).mp3';
      final data = syntheticBytes(31, seed: 9);
      final harness = await startHarness(
        files: <String, List<int>>{
          trackName: data,
          'alpha.mp3': syntheticBytes(5, seed: 3),
        },
      );
      final token = await harness.pairAndGetToken();
      final url = Uri.parse(
        'http://127.0.0.1:${harness.port}${ApiPaths.stream(trackName)}',
      );
      expect(url.path, isNot(contains(' ')));

      final res = await harness.fetch(
        'GET',
        url,
        headers: harness.bearer(token),
      );
      expect(res.statusCode, 200, reason: 'status ${res.statusCode}');
      expect(res.bodyBytes, orderedEquals(data));
      expect(res.header('content-type'), 'audio/mpeg');
    });

    test(
      'supports an empty audio file and rejects its Range requests',
      () async {
        final (harness, token) = await _pairedHarness(
          files: <String, List<int>>{'empty.wav': <int>[]},
        );

        final full = await harness.fetch(
          'GET',
          harness.streamUri('empty.wav'),
          headers: harness.bearer(token),
        );
        expect(full.statusCode, 200);
        expect(full.bodyBytes, isEmpty);
        expect(full.header('content-length'), '0');
        expect(full.header('content-type'), 'audio/wav');
        expect(full.header('accept-ranges'), 'bytes');
        expect(full.header('etag'), isNotNull);

        final partial = await harness.fetch(
          'GET',
          harness.streamUri('empty.wav'),
          headers: <String, String>{
            ...harness.bearer(token),
            'range': 'bytes=0-0',
          },
        );
        expectErrorEnvelope(
          partial,
          status: 416,
          code: ApiErrorCodes.rangeNotSatisfiable,
        );
        expect(partial.header('content-range'), 'bytes */0');
        expect(partial.header('accept-ranges'), 'bytes');
      },
    );

    test(
      'supports single-file media mode with octet-stream fallback',
      () async {
        final data = syntheticBytes(23, seed: 4);
        final harness = await startHarness(
          files: <String, List<int>>{'clip.bin': data},
          singleFileMode: true,
        );
        final info = await harness.fetch('GET', harness.uri(ApiPaths.info));
        expect(info.statusCode, 200);
        expect((info.json! as Map<String, dynamic>)['trackCount'], 1);
        final token = await harness.pairAndGetToken();

        final res = await harness.fetch(
          'GET',
          harness.streamUri('clip.bin'),
          headers: harness.bearer(token),
        );
        expect(res.statusCode, 200);
        expect(res.bodyBytes, orderedEquals(data));
        expect(res.header('content-type'), 'application/octet-stream');
      },
    );
  });

  group('routing errors', () {
    test(
      'returns JSON envelopes for unknown routes and wrong methods',
      () async {
        final (harness, token) = await _pairedHarness();

        final unknown = await harness.fetch(
          'GET',
          harness.uri('/api/secret-route'),
        );
        expectErrorEnvelope(unknown, status: 404, code: ApiErrorCodes.notFound);
        expect(unknown.body, isNot(contains('/api/secret-route')));
        expect(unknown.body, isNot(contains(harness.tempDir.path)));

        final putInfo = await harness.fetch('PUT', harness.uri(ApiPaths.info));
        expectErrorEnvelope(
          putInfo,
          status: 405,
          code: ApiErrorCodes.methodNotAllowed,
        );
        expect(putInfo.header('allow'), 'GET');

        final postInfo = await harness.fetch(
          'POST',
          harness.uri(ApiPaths.info),
        );
        expectErrorEnvelope(
          postInfo,
          status: 405,
          code: ApiErrorCodes.methodNotAllowed,
        );
        expect(postInfo.header('allow'), 'GET');

        final getPair = await harness.fetch('GET', harness.uri(ApiPaths.pair));
        expectErrorEnvelope(
          getPair,
          status: 405,
          code: ApiErrorCodes.methodNotAllowed,
        );
        expect(getPair.header('allow'), 'POST');

        final deleteStream = await harness.fetch(
          'DELETE',
          harness.streamUri('alpha.mp3'),
        );
        expectErrorEnvelope(
          deleteStream,
          status: 405,
          code: ApiErrorCodes.methodNotAllowed,
        );
        expect(deleteStream.header('allow'), 'GET');
        expect(
          deleteStream.bodyBytes,
          isNot(orderedEquals(harness.files['alpha.mp3']!)),
        );

        final postStream = await harness.fetch(
          'POST',
          harness.streamUri('alpha.mp3'),
          headers: harness.bearer(token),
        );
        expectErrorEnvelope(
          postStream,
          status: 405,
          code: ApiErrorCodes.methodNotAllowed,
        );

        final stillWorks = await harness.fetch(
          'GET',
          harness.streamUri('alpha.mp3'),
          headers: harness.bearer(token),
        );
        expect(stillWorks.statusCode, 200);
      },
    );
  });
}
