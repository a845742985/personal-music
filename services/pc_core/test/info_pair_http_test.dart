import 'dart:convert';

import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

void main() {
  group('GET /api/info', () {
    test('returns only non-sensitive capability data', () async {
      final h = await startHarness();
      final res = await h.fetch('GET', h.uri(ApiPaths.info));

      expect(res.statusCode, 200);
      expect(res.header('content-type'), contains('application/json'));
      expect(res.header('x-powered-by'), isNull);
      expect(res.header('www-authenticate'), isNull);

      final info = ServerInfo.fromJson(res.json);
      expect(info.service, ApiMetadata.serviceName);
      expect(info.version, ApiMetadata.serviceVersion);
      expect(info.apiVersion, ApiMetadata.apiVersion);
      expect(info.trackCount, 2);
      expect(info.capabilities.pairing, isTrue);
      expect(info.capabilities.bearerAuth, isTrue);
      expect(info.capabilities.byteRanges, isTrue);
      expect(info.capabilities.etag, isTrue);
      expect(info.capabilities.upload, isFalse);
      expect(info.capabilities.tagEdit, isFalse);
      expect(info.capabilities.library, isFalse);
      expect(info.capabilities.playlists, isFalse);

      final map = res.json! as Map<String, dynamic>;
      expect(map.keys.toSet(), <String>{
        'service',
        'version',
        'apiVersion',
        'capabilities',
        'trackCount',
      });
      final capabilities = map['capabilities']! as Map<String, dynamic>;
      expect(capabilities.keys.toSet(), <String>{
        'pairing',
        'bearerAuth',
        'byteRanges',
        'etag',
        'upload',
        'tagEdit',
        'library',
        'playlists',
      });

      expect(res.body, isNot(contains(testPin)));
      expect(res.body, isNot(contains(testDeviceName)));
      expect(res.body, isNot(contains('alpha.mp3')));
      expect(res.body, isNot(contains('beta.flac')));
      expect(res.body, isNot(contains(h.tempDir.path)));
      expect(res.body.toLowerCase(), isNot(contains('token')));
      expect(res.body.toLowerCase(), isNot(contains('authorization')));
    });

    test('counts only top-level supported audio files', () async {
      final h = await startHarness(
        files: <String, List<int>>{
          'alpha.mp3': syntheticBytes(16, seed: 1),
          'notes.txt': syntheticBytes(8, seed: 2),
          'cover.jpg': syntheticBytes(8, seed: 3),
          'nested/secret.mp3': syntheticBytes(8, seed: 4),
        },
      );
      final res = await h.fetch('GET', h.uri(ApiPaths.info));

      expect(res.statusCode, 200);
      expect(ServerInfo.fromJson(res.json).trackCount, 1);
    });
  });

  group('POST /api/pair', () {
    test('returns 201 with a one-time 32-byte base64url token', () async {
      final h = await startHarness();
      final res = await h.pair(deviceName: '  Pixel 8  ');

      expect(res.statusCode, 201, reason: res.body);
      expect(res.header('content-type'), contains('application/json'));
      final body = res.json! as Map<String, dynamic>;
      expect(body.keys.toSet(), <String>{'token', 'tokenType'});

      final parsed = PairResponse.fromJson(res.json);
      expect(parsed.token, hasLength(43));
      expect(parsed.token, matches(pairingTokenRegExp));
      expect(parsed.tokenType, 'Bearer');
      expect(base64Url.decode('${parsed.token}='), hasLength(32));

      expect(res.body, isNot(contains(testPin)));
      expect(res.body, isNot(contains('Pixel')));
      expect(res.body.toLowerCase(), isNot(contains('authorization')));

      final second = await h.pair(deviceName: 'Other Phone');
      expectErrorEnvelope(
        second,
        status: 401,
        code: ApiErrorCodes.pinAlreadyUsed,
      );
      expect(second.body, isNot(contains(parsed.token)));
      expect(second.body, isNot(contains(testPin)));

      // A rejected second pairing must not revoke the issued token.
      final stream = await h.fetch(
        'GET',
        h.streamUri('alpha.mp3'),
        headers: h.bearer(parsed.token),
      );
      expect(stream.statusCode, 200);
      expect(stream.bodyBytes, orderedEquals(h.files['alpha.mp3']!));
    });

    test('issues a different token for each pairing', () async {
      final first = await startHarness();
      final second = await startHarness();
      final tokenA = await first.pairAndGetToken();
      final tokenB = await second.pairAndGetToken();

      expect(tokenA, isNot(tokenB));
      expect(
        (await first.fetch(
          'GET',
          first.streamUri('alpha.mp3'),
          headers: first.bearer(tokenA),
        )).statusCode,
        200,
      );
      final crossServer = await first.fetch(
        'GET',
        first.streamUri('alpha.mp3'),
        headers: first.bearer(tokenB),
      );
      expectErrorEnvelope(
        crossServer,
        status: 401,
        code: ApiErrorCodes.unauthorized,
      );
    });

    test('rejects a wrong PIN with 401 and leaves the PIN usable', () async {
      final h = await startHarness();
      final bad = await h.pair(pin: wrongPin);

      expectErrorEnvelope(bad, status: 401, code: ApiErrorCodes.pinInvalid);
      expect(bad.header('retry-after'), isNull);
      expect(bad.header('www-authenticate'), isNull);
      expect(bad.body, isNot(contains(testPin)));
      expect(bad.body, isNot(contains(wrongPin)));
      expect(bad.body, isNot(contains('token')));

      final good = await h.pair();
      expect(good.statusCode, 201, reason: good.body);
      expect(PairResponse.fromJson(good.json).token, hasLength(43));
    });

    test(
      'locks for 60 seconds after five consecutive wrong attempts',
      () async {
        final h = await startHarness();

        for (var attempt = 1; attempt <= 4; attempt++) {
          final res = await h.pair(pin: wrongPin);
          expectErrorEnvelope(res, status: 401, code: ApiErrorCodes.pinInvalid);
          expect(res.header('retry-after'), isNull, reason: 'attempt $attempt');
        }

        final fifth = await h.pair(pin: wrongPin);
        expectErrorEnvelope(fifth, status: 429, code: ApiErrorCodes.pinLocked);
        expect(fifth.header('retry-after'), '60');
        expect(fifth.body, isNot(contains(testPin)));
        expect(fifth.body, isNot(contains(wrongPin)));
        expect(fifth.body, isNot(contains('token')));

        // Even the correct PIN is rejected while the lock is active.
        final whileLocked = await h.pair();
        expectErrorEnvelope(
          whileLocked,
          status: 429,
          code: ApiErrorCodes.pinLocked,
        );
        expect(whileLocked.header('retry-after'), '60');
        expect(whileLocked.body, isNot(contains('token')));

        h.clock.advance(const Duration(seconds: 30));
        final halfway = await h.pair();
        expectErrorEnvelope(
          halfway,
          status: 429,
          code: ApiErrorCodes.pinLocked,
        );
        expect(halfway.header('retry-after'), '30');

        h.clock.advance(const Duration(seconds: 29, milliseconds: 500));
        final almostDone = await h.pair();
        expectErrorEnvelope(
          almostDone,
          status: 429,
          code: ApiErrorCodes.pinLocked,
        );
        expect(almostDone.header('retry-after'), '1');

        h.clock.advance(const Duration(milliseconds: 500));
        final unlocked = await h.pair();
        expect(unlocked.statusCode, 201, reason: unlocked.body);
        final token = PairResponse.fromJson(unlocked.json).token;
        final stream = await h.fetch(
          'GET',
          h.streamUri('alpha.mp3'),
          headers: h.bearer(token),
        );
        expect(stream.statusCode, 200);
      },
    );

    test('resets the failure counter once the lock has expired', () async {
      final h = await startHarness();
      for (var attempt = 1; attempt <= 5; attempt++) {
        await h.pair(pin: wrongPin);
      }
      expectErrorEnvelope(
        await h.pair(),
        status: 429,
        code: ApiErrorCodes.pinLocked,
      );

      h.clock.advance(const Duration(seconds: 60));
      final afterLock = await h.pair(pin: wrongPin);
      expectErrorEnvelope(
        afterLock,
        status: 401,
        code: ApiErrorCodes.pinInvalid,
      );
      expect(afterLock.header('retry-after'), isNull);

      final accepted = await h.pair();
      expect(accepted.statusCode, 201, reason: accepted.body);
    });

    test('expires the PIN at the 300-second TTL boundary', () async {
      final justBefore = await startHarness();
      justBefore.clock.advance(const Duration(seconds: 299, milliseconds: 999));
      expect((await justBefore.pair()).statusCode, 201);

      final atBoundary = await startHarness();
      atBoundary.clock.advance(const Duration(seconds: 300));
      final expired = await atBoundary.pair();
      expectErrorEnvelope(expired, status: 401, code: ApiErrorCodes.pinExpired);
      expect(expired.body, isNot(contains('token')));
      expect(expired.body, isNot(contains(testPin)));
      expect(expired.header('retry-after'), isNull);

      atBoundary.clock.advance(const Duration(seconds: 5));
      expectErrorEnvelope(
        await atBoundary.pair(),
        status: 401,
        code: ApiErrorCodes.pinExpired,
      );
      // An expired PIN must not have consumed the lockout budget.
      expect(atBoundary.logs.where((line) => line.contains(' 429 ')), isEmpty);
    });

    test('rejects malformed bodies without consuming the PIN', () async {
      final h = await startHarness();
      final longName = List.filled(129, 'd').join();
      final cases = <String>[
        '{',
        '',
        '[]',
        'null',
        jsonEncode(<String, Object?>{'pin': testPin}),
        jsonEncode(<String, Object?>{'deviceName': testDeviceName}),
        jsonEncode(<String, Object?>{'pin': '', 'deviceName': testDeviceName}),
        jsonEncode(<String, Object?>{'pin': testPin, 'deviceName': '   '}),
        jsonEncode(<String, Object?>{
          'pin': 742913,
          'deviceName': testDeviceName,
        }),
        jsonEncode(<String, Object?>{'pin': testPin, 'deviceName': longName}),
        jsonEncode(<String, Object?>{
          'pin': List.filled(129, '7').join(),
          'deviceName': testDeviceName,
        }),
      ];

      for (final body in cases) {
        final res = await h.fetch('POST', h.uri(ApiPaths.pair), body: body);
        expectErrorEnvelope(
          res,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        expect(res.body, isNot(contains(testPin)));
        expect(res.body, isNot(contains(testDeviceName)));
        expect(res.body, isNot(contains(longName)));
        expect(res.body, isNot(contains(h.tempDir.path)));
      }

      final oversized = await h.fetch(
        'POST',
        h.uri(ApiPaths.pair),
        body: jsonEncode(<String, Object?>{
          'pin': testPin,
          'deviceName': List.filled(5000, 'x').join(),
        }),
      );
      expectErrorEnvelope(
        oversized,
        status: 413,
        code: ApiErrorCodes.payloadTooLarge,
      );
      expect(oversized.body, isNot(contains(testPin)));
      expect(oversized.body, isNot(contains(h.tempDir.path)));

      // None of the invalid requests above may consume the one-time PIN.
      final accepted = await h.pair();
      expect(accepted.statusCode, 201, reason: accepted.body);
    });

    test('allows exactly one of two concurrent pairings', () async {
      final h = await startHarness();
      final results = await Future.wait(<Future<HttpResult>>[
        h.pair(deviceName: 'Phone A'),
        h.pair(deviceName: 'Phone B'),
      ]);

      final statuses = results.map((res) => res.statusCode).toList()..sort();
      expect(statuses, <int>[201, 401]);
      final accepted = results.firstWhere((res) => res.statusCode == 201);
      final rejected = results.firstWhere((res) => res.statusCode == 401);
      expectErrorEnvelope(
        rejected,
        status: 401,
        code: ApiErrorCodes.pinAlreadyUsed,
      );
      final token = PairResponse.fromJson(accepted.json).token;
      expect(
        (await h.fetch(
          'GET',
          h.streamUri('alpha.mp3'),
          headers: h.bearer(token),
        )).statusCode,
        200,
      );
    });

    test('uses configured TTL, attempt threshold, and lock duration', () async {
      final h = await startHarness(
        pinTtlSeconds: 2,
        maxPinAttempts: 2,
        lockSeconds: 1,
      );

      expectErrorEnvelope(
        await h.pair(pin: wrongPin),
        status: 401,
        code: ApiErrorCodes.pinInvalid,
      );
      final locked = await h.pair(pin: wrongPin);
      expectErrorEnvelope(locked, status: 429, code: ApiErrorCodes.pinLocked);
      expect(locked.header('retry-after'), '1');

      h.clock.advance(const Duration(seconds: 2));
      expectErrorEnvelope(
        await h.pair(),
        status: 401,
        code: ApiErrorCodes.pinExpired,
      );
    });
  });
}
