import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

const Set<String> _templates = <String>{
  '/api/info',
  '/api/pair',
  '/api/stream/<trackId>',
  '<unmatched>',
};

const Set<String> _methods = <String>{
  'GET',
  'POST',
  'PUT',
  'PATCH',
  'DELETE',
  'HEAD',
  'OPTIONS',
};

void main() {
  group('request log sanitization', () {
    test(
      'logs only method, route template, status, and elapsed time',
      () async {
        final h = await startHarness();
        expect(h.logs, hasLength(1), reason: 'only the startup line so far');
        final startup = h.logs.single;
        expect(startup, startsWith('pc_core listening on http://127.0.0.1:'));
        expect(startup, endsWith('(tracks: 2)'));
        expect(startup, isNot(contains(testPin)));
        expect(startup, isNot(contains(h.tempDir.path)));
        expect(startup, isNot(contains('alpha.mp3')));
        expect(startup, isNot(contains('authorization')));

        const querySecret = 'query-secret-928374';
        const deviceName = 'Log-Test-Phone-55991';
        final info = await h.fetch(
          'GET',
          h.uri(ApiPaths.info, <String, String>{'secret': querySecret}),
        );
        expect(info.statusCode, 200);

        final wrong = await h.pair(pin: wrongPin);
        expect(wrong.statusCode, 401);

        final accepted = await h.pair(deviceName: deviceName);
        expect(accepted.statusCode, 201);
        final token = PairResponse.fromJson(accepted.json).token;

        final partial = await h.fetch(
          'GET',
          h.streamUri('alpha.mp3'),
          headers: <String, String>{...h.bearer(token), 'range': 'bytes=5-12'},
        );
        expect(partial.statusCode, 206);

        final unauthorized = await h.fetch(
          'GET',
          h.streamUri('alpha.mp3'),
          headers: const <String, String>{
            'authorization': 'Bearer not-a-real-token',
          },
        );
        expect(unauthorized.statusCode, 401);

        final badRange = await h.fetch(
          'GET',
          h.streamUri('alpha.mp3'),
          headers: <String, String>{
            ...h.bearer(token),
            'range': 'bytes=999999-',
          },
        );
        expect(badRange.statusCode, 416);

        final unknown = await h.fetch(
          'GET',
          h.uri('/api/$querySecret-unknown'),
        );
        expect(unknown.statusCode, 404);

        final wrongMethod = await h.fetch('PUT', h.uri(ApiPaths.info));
        expect(wrongMethod.statusCode, 405);

        final missingTrack = await h.fetch(
          'GET',
          h.streamUri('missing-$querySecret.mp3'),
          headers: h.bearer(token),
        );
        expect(missingTrack.statusCode, 404);

        final requestLogs = h.logs.skip(1).toList();
        expect(requestLogs, hasLength(9));

        final summaries = <String>[];
        for (final line in requestLogs) {
          final parts = line.split(' ');
          expect(parts, hasLength(4), reason: line);
          expect(_methods, contains(parts[0]), reason: line);
          expect(_templates, contains(parts[1]), reason: line);
          expect(parts[2], hasLength(3), reason: line);
          final status = int.tryParse(parts[2]);
          expect(status, isNotNull, reason: line);
          expect(status! >= 200 && status <= 599, isTrue, reason: line);
          expect(parts[3], endsWith('ms'), reason: line);
          final millis = int.tryParse(
            parts[3].substring(0, parts[3].length - 2),
          );
          expect(millis, isNotNull, reason: line);
          expect(millis! >= 0, isTrue, reason: line);
          summaries.add('${parts[0]} ${parts[1]} ${parts[2]}');
        }

        expect(summaries, <String>[
          'GET /api/info 200',
          'POST /api/pair 401',
          'POST /api/pair 201',
          'GET /api/stream/<trackId> 206',
          'GET /api/stream/<trackId> 401',
          'GET /api/stream/<trackId> 416',
          'GET <unmatched> 404',
          'PUT /api/info 405',
          'GET /api/stream/<trackId> 404',
        ]);

        final everything = h.logs.join('\n');
        final lower = everything.toLowerCase();
        expect(everything, isNot(contains(testPin)));
        expect(everything, isNot(contains(wrongPin)));
        expect(everything, isNot(contains(token)));
        expect(everything, isNot(contains(deviceName)));
        expect(everything, isNot(contains(querySecret)));
        expect(everything, isNot(contains('alpha.mp3')));
        expect(everything, isNot(contains('missing-')));
        expect(everything, isNot(contains(h.tempDir.path)));
        expect(everything, isNot(contains('not-a-real-token')));
        expect(lower, isNot(contains('authorization')));
        expect(lower, isNot(contains('bearer')));
        expect(lower, isNot(contains('pin')));
        expect(lower, isNot(contains('token')));
        expect(lower, isNot(contains('devicename')));
      },
    );

    test('error responses expose neither paths nor stack traces', () async {
      final h = await startHarness();
      final token = await h.pairAndGetToken();
      final responses = <HttpResult>[
        await h.fetch('POST', h.uri(ApiPaths.pair), body: '{not valid json'),
        await h.fetch(
          'GET',
          h.streamUri('missing.mp3'),
          headers: h.bearer(token),
        ),
        await h.fetch(
          'GET',
          h.streamUri('alpha.mp3'),
          headers: <String, String>{
            ...h.bearer(token),
            'range': 'bytes=99999-',
          },
        ),
        await h.fetch('GET', h.uri('/api/no-such-route')),
        await h.fetch('GET', h.streamUri('alpha.mp3')),
      ];

      for (final res in responses) {
        expect(res.header('content-type'), contains('application/json'));
        final body = res.body;
        expect(body, isNot(contains(h.tempDir.path)));
        expect(body, isNot(contains('alpha.mp3')));
        expect(body, isNot(contains('missing.mp3')));
        expect(body.toLowerCase(), isNot(contains('stack')));
        expect(body.toLowerCase(), isNot(contains('exception')));
        expect(body.toLowerCase(), isNot(contains('.dart')));
        expect(body, isNot(contains('#')));
        expect(body, isNot(contains(testPin)));
        expect(body, isNot(contains(token)));
      }
      expect(responses.map((res) => res.statusCode).toList(), <int>[
        400,
        404,
        416,
        404,
        401,
      ]);
    });
  });
}
