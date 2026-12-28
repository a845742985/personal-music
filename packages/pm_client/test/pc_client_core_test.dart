import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:pm_client/pm_client.dart';
import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import 'support/fake_pc_server.dart';
import 'support/fixtures.dart';

void main() {
  late FakePcServer server;
  final List<PcClient> clients = <PcClient>[];

  PcClient newClient({
    String? token,
    Duration timeout = const Duration(seconds: 15),
    HttpClient? httpClient,
    Uri? baseUri,
  }) {
    final client = PcClient(
      baseUri: baseUri ?? server.baseUri,
      token: token,
      timeout: timeout,
      httpClient: httpClient,
    );
    clients.add(client);
    return client;
  }

  setUp(() async {
    server = FakePcServer();
    await server.start();
  });

  tearDown(() async {
    for (final client in clients) {
      client.close();
    }
    clients.clear();
    await server.close();
  });

  group('PcClient construction', () {
    test('rejects non-http schemes, empty hosts, queries and fragments', () {
      for (final uri in <Uri>[
        Uri.parse('ftp://127.0.0.1:8765'),
        Uri.parse('ws://127.0.0.1:8765'),
        Uri.parse('http:///api/info'),
        Uri.parse('http://127.0.0.1:8765/?a=1'),
        Uri.parse('http://127.0.0.1:8765/?'),
        Uri.parse('http://127.0.0.1:8765/#frag'),
        Uri.parse('http://127.0.0.1:8765/#'),
      ]) {
        expect(
          () => PcClient(baseUri: uri),
          throwsArgumentError,
          reason: '$uri',
        );
      }
    });

    test(
      'accepts http and https base URIs and exposes baseUri and timeout',
      () {
        final http = newClient(
          baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
        );
        expect(http.baseUri.host, '127.0.0.1');
        expect(http.timeout, const Duration(seconds: 15));
        final https = newClient(
          baseUri: Uri.parse('https://127.0.0.1:${server.port}/pm/'),
        );
        expect(https.baseUri.path, '/pm/');
        final custom = newClient(timeout: const Duration(seconds: 2));
        expect(custom.timeout, const Duration(seconds: 2));
      },
    );

    test('validation errors do not echo URL credentials', () {
      try {
        PcClient(baseUri: Uri.parse('ftp://user:topsecret@127.0.0.1:8765'));
        fail('expected ArgumentError');
      } on ArgumentError catch (error) {
        expect(error.toString(), isNot(contains('topsecret')));
        expect(error.toString(), isNot(contains('user')));
      }
    });

    test(
      'closes an injected HttpClient when construction validation fails',
      () {
        for (final attempt in <void Function(_TrackingHttpClient)>[
          (http) => PcClient(
            baseUri: Uri.parse('ftp://127.0.0.1:8765'),
            httpClient: http,
          ),
          (http) => PcClient(
            baseUri: Uri.parse('http://127.0.0.1:8765'),
            token: 'bad token',
            httpClient: http,
          ),
        ]) {
          final http = _TrackingHttpClient();
          expect(() => attempt(http), throwsArgumentError);
          expect(http.closeCalls, 1);
          expect(http.forceCloseCalls, 1);
        }
      },
    );

    test(
      'rejects "." and ".." resource ids before opening a request',
      () async {
        final client = newClient();
        for (final id in <String>['.', '..']) {
          await expectLater(
            client.getTrack(id),
            throwsArgumentError,
            reason: 'getTrack($id)',
          );
          await expectLater(
            client.getCover(id),
            throwsArgumentError,
            reason: 'getCover($id)',
          );
          await expectLater(
            client.getPlaylist(id),
            throwsArgumentError,
            reason: 'getPlaylist($id)',
          );
          await expectLater(
            client.openStream(id),
            throwsArgumentError,
            reason: 'openStream($id)',
          );
          await expectLater(
            client.deletePlaylist(playlistId: id, expectedVersion: 1),
            throwsArgumentError,
            reason: 'deletePlaylist($id)',
          );
        }
      },
    );
  });

  group('fetchInfo', () {
    test('sends GET /api/info and parses ServerInfo', () async {
      server.handler = (request) => sendJson(request, serverInfoJson());
      final client = newClient();
      final info = await client.fetchInfo();
      expect(info.service, 'personal-music-pc-core');
      expect(info.version, '0.1.0-s3.02');
      expect(info.apiVersion, 's3-02');
      expect(info.trackCount, 7);
      expect(info.capabilities.library, isTrue);
      expect(info.capabilities.playlists, isTrue);
      expect(info.capabilities.upload, isFalse);
      final recorded = server.requests.single;
      expect(recorded.method, 'GET');
      expect(recorded.path, '/api/info');
      expect(recorded.query, isEmpty);
      expect(recorded.header('accept'), 'application/json');
      expect(recorded.header('authorization'), isNull);
      expect(recorded.header('content-type'), isNull);
      expect(recorded.bodyBytes, isEmpty);
    });

    test(
      'sends Authorization Bearer and setToken updates or clears it',
      () async {
        server.handler = (request) => sendJson(request, serverInfoJson());
        final client = newClient(token: testToken);
        await client.fetchInfo();
        expect(
          server.requests.last.header('authorization'),
          'Bearer $testToken',
        );
        client.setToken(otherToken);
        await client.fetchInfo();
        expect(
          server.requests.last.header('authorization'),
          'Bearer $otherToken',
        );
        client.setToken(null);
        await client.fetchInfo();
        expect(server.requests.last.header('authorization'), isNull);
        client.setToken(otherToken);
        client.setToken('');
        await client.fetchInfo();
        expect(server.requests.last.header('authorization'), isNull);
      },
    );

    test('setToken rejects invalid characters without echoing the token', () {
      final client = newClient();
      try {
        client.setToken('bad token with secret');
        fail('expected ArgumentError');
      } on ArgumentError catch (error) {
        expect(error.toString(), isNot(contains('secret')));
      }
      expect(() => client.setToken('line\nbreak'), throwsArgumentError);
      expect(
        () => PcClient(baseUri: server.baseUri, token: 'a b'),
        throwsArgumentError,
      );
    });

    test('keeps an optional base path prefix for every request', () async {
      server.handler = (request) => sendJson(request, serverInfoJson());
      final prefixed = newClient(
        baseUri: Uri.parse('http://127.0.0.1:${server.port}/pm'),
      );
      await prefixed.fetchInfo();
      expect(server.requests.last.path, '/pm/api/info');
      final trailing = newClient(
        baseUri: Uri.parse('http://127.0.0.1:${server.port}/pm/'),
      );
      await trailing.fetchInfo();
      expect(server.requests.last.path, '/pm/api/info');
    });

    test('maps a 401 error envelope to PcClientException', () async {
      server.handler = (request) => sendError(
        request,
        401,
        'UNAUTHORIZED',
        'Authentication is required.',
      );
      final client = newClient(token: testToken);
      try {
        await client.fetchInfo();
        fail('expected PcClientException');
      } on PcClientException catch (error) {
        expect(error.statusCode, 401);
        expect(error.code, 'UNAUTHORIZED');
        expect(error.message, 'Authentication is required.');
        expect(error.currentPlaylist, isNull);
        expect(error.toString(), contains('UNAUTHORIZED'));
        expect(error.toString(), contains('401'));
        expect(error.toString(), isNot(contains(testToken)));
      }
    });

    test('maps a 403 error envelope and never echoes token or URL', () async {
      server.handler = (request) => sendError(
        request,
        403,
        'FORBIDDEN_REMOTE',
        'Remote access is not allowed.',
      );
      final client = newClient(token: testToken);
      await expectLater(
        client.fetchInfo(),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 403)
              .having((e) => e.code, 'code', 'FORBIDDEN_REMOTE')
              .having(
                (e) => e.message,
                'message',
                'Remote access is not allowed.',
              )
              .having(
                (e) => e.toString(),
                'toString',
                allOf(
                  isNot(contains(testToken)),
                  isNot(contains('127.0.0.1')),
                  isNot(contains(':${server.port}')),
                ),
              ),
        ),
      );
    });

    test(
      'maps non-JSON error bodies to INVALID_RESPONSE without echoing them',
      () async {
        server.handler = (request) => sendText(
          request,
          '<html>internal-secret</html>',
          status: 500,
          contentType: 'text/html',
        );
        final client = newClient(token: testToken);
        try {
          await client.fetchInfo();
          fail('expected PcClientException');
        } on PcClientException catch (error) {
          expect(error.statusCode, 500);
          expect(error.code, PcClientErrorCodes.invalidResponse);
          expect(
            error.message,
            'The server returned a malformed error response.',
          );
          expect(error.toString(), isNot(contains('internal-secret')));
          expect(error.toString(), isNot(contains(testToken)));
        }
      },
    );

    test(
      'maps invalid JSON and wrong-shaped 2xx bodies to INVALID_RESPONSE',
      () async {
        server.handler = (request) => sendText(
          request,
          '{not json',
          status: 200,
          contentType: 'application/json',
        );
        final client = newClient();
        await expectLater(
          client.fetchInfo(),
          throwsA(
            isA<PcClientException>()
                .having((e) => e.statusCode, 'statusCode', 200)
                .having(
                  (e) => e.code,
                  'code',
                  PcClientErrorCodes.invalidResponse,
                )
                .having(
                  (e) => e.message,
                  'message',
                  'The server returned a malformed response.',
                ),
          ),
        );
        server.handler = (request) =>
            sendJson(request, <String, Object?>{'service': 'x'});
        await expectLater(
          client.fetchInfo(),
          throwsA(
            isA<PcClientException>()
                .having((e) => e.statusCode, 'statusCode', 200)
                .having(
                  (e) => e.code,
                  'code',
                  PcClientErrorCodes.invalidResponse,
                ),
          ),
        );
      },
    );

    test('maps invalid UTF-8 bodies to INVALID_RESPONSE', () async {
      server.handler = (request) async {
        final response = request.response;
        response.statusCode = 200;
        response.headers.contentType = ContentType.json;
        response.add(<int>[0xff, 0xfe, 0xfd]);
        await response.close();
      };
      final client = newClient();
      await expectLater(
        client.fetchInfo(),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 200)
              .having(
                (e) => e.code,
                'code',
                PcClientErrorCodes.invalidResponse,
              ),
        ),
      );
    });

    test(
      'maps error envelopes with missing fields to INVALID_RESPONSE',
      () async {
        server.handler = (request) => sendJson(request, <String, Object?>{
          'error': <String, Object?>{'code': 'BROKEN'},
        }, status: 400);
        final client = newClient();
        await expectLater(
          client.fetchInfo(),
          throwsA(
            isA<PcClientException>()
                .having((e) => e.statusCode, 'statusCode', 400)
                .having(
                  (e) => e.code,
                  'code',
                  PcClientErrorCodes.invalidResponse,
                ),
          ),
        );
      },
    );

    test('does not follow redirects', () async {
      server.handler = (request) async {
        if (request.uri.path == '/api/info') {
          request.response.statusCode = 302;
          request.response.headers.set(
            HttpHeaders.locationHeader,
            '/elsewhere',
          );
          await request.response.close();
          return;
        }
        await sendJson(request, serverInfoJson());
      };
      final client = newClient();
      await expectLater(
        client.fetchInfo(),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 302)
              .having(
                (e) => e.code,
                'code',
                PcClientErrorCodes.invalidResponse,
              ),
        ),
      );
      expect(server.requests, hasLength(1));
      expect(server.requests.single.path, '/api/info');
    });
  });

  group('pair', () {
    test(
      'POSTs the JSON request and never changes the token automatically',
      () async {
        server.handler = (request) async {
          if (request.uri.path == ApiPaths.pair) {
            await sendJson(request, pairResponseJson(), status: 201);
          } else {
            await sendJson(request, serverInfoJson());
          }
        };
        final client = newClient();
        final response = await client.pair(
          pin: '123456',
          deviceName: '我的手机 🎵',
        );
        expect(response.token, testToken);
        expect(response.tokenType, 'Bearer');
        final request = server.requests.single;
        expect(request.method, 'POST');
        expect(request.path, '/api/pair');
        expect(request.header('content-type'), startsWith('application/json'));
        expect(request.header('accept'), 'application/json');
        expect(request.header('authorization'), isNull);
        expect(request.jsonBody, <String, Object?>{
          'pin': '123456',
          'deviceName': '我的手机 🎵',
        });
        // The successful pair response does not set the bearer token.
        await client.fetchInfo();
        expect(server.requests.last.header('authorization'), isNull);
        client.setToken(response.token);
        await client.fetchInfo();
        expect(
          server.requests.last.header('authorization'),
          'Bearer $testToken',
        );
      },
    );

    test('maps PIN errors from the error envelope', () async {
      server.handler = (request) =>
          sendError(request, 401, 'PIN_INVALID', 'The PIN is invalid.');
      final client = newClient();
      await expectLater(
        client.pair(pin: '000000', deviceName: 'Phone'),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.code, 'code', 'PIN_INVALID')
              .having((e) => e.message, 'message', 'The PIN is invalid.'),
        ),
      );
    });

    test('maps a malformed pair response to INVALID_RESPONSE', () async {
      server.handler = (request) => sendJson(request, <String, Object?>{
        'token': 'too-short',
        'tokenType': 'Bearer',
      }, status: 201);
      final client = newClient();
      await expectLater(
        client.pair(pin: '123456', deviceName: 'Phone'),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 201)
              .having(
                (e) => e.code,
                'code',
                PcClientErrorCodes.invalidResponse,
              ),
        ),
      );
    });
  });

  group('network and timeout failures', () {
    test(
      'connection refused maps to NETWORK_ERROR without token or URL',
      () async {
        final dead = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final port = dead.port;
        await dead.close(force: true);
        final client = PcClient(
          baseUri: Uri.parse('http://127.0.0.1:$port'),
          token: testToken,
        );
        clients.add(client);
        try {
          await client.fetchInfo();
          fail('expected PcClientException');
        } on PcClientException catch (error) {
          expect(error.statusCode, isNull);
          expect(error.code, PcClientErrorCodes.networkError);
          final text = '${error.message} ${error.toString()}';
          expect(text, isNot(contains(testToken)));
          expect(text, isNot(contains('127.0.0.1')));
          expect(text, isNot(contains(':$port')));
        }
      },
    );

    test('a stalled response header maps to NETWORK_ERROR timeout', () async {
      final gate = Completer<void>();
      server.handler = (request) async {
        await gate.future;
        await sendJson(request, serverInfoJson());
      };
      final client = newClient(timeout: const Duration(milliseconds: 100));
      try {
        await client.fetchInfo();
        fail('expected PcClientException');
      } on PcClientException catch (error) {
        expect(error.statusCode, isNull);
        expect(error.code, PcClientErrorCodes.networkError);
        expect(error.message, 'The request timed out.');
        expect(error.toString(), isNot(contains(testToken)));
      } finally {
        gate.complete();
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    test(
      'a stalled response body also maps to NETWORK_ERROR timeout',
      () async {
        final gate = Completer<void>();
        server.handler = (request) async {
          final response = request.response;
          response.statusCode = 200;
          response.headers.contentType = ContentType.json;
          response.add(utf8.encode('{"service":'));
          await response.flush();
          await gate.future;
          try {
            await response.close();
          } catch (_) {
            // The client has already cancelled the response stream.
          }
        };
        final client = newClient(timeout: const Duration(milliseconds: 100));
        try {
          await client.fetchInfo();
          fail('expected PcClientException');
        } on PcClientException catch (error) {
          expect(error.statusCode, isNull);
          expect(error.code, PcClientErrorCodes.networkError);
          expect(error.message, 'The request timed out.');
        } finally {
          gate.complete();
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      },
    );
  });

  group('close', () {
    test('is idempotent and makes every method throw CLIENT_CLOSED', () async {
      server.handler = (request) => sendJson(request, serverInfoJson());
      final client = newClient(token: testToken);
      client.close();
      client.close();
      final calls = <Future<Object?> Function()>[
        client.fetchInfo,
        () => client.pair(pin: '123456', deviceName: 'Phone'),
        () => client.queryTracks(),
        () => client.getTrack('trk-1'),
        () => client.listAlbums(),
        () => client.getCover('trk-1'),
        () => client.listPlaylists(),
        () => client.getPlaylist('pl-1'),
        () => client.createPlaylist(idempotencyKey: 'key-12345678', name: 'x'),
        () => client.updatePlaylist(
          playlistId: 'pl-1',
          idempotencyKey: 'key-12345678',
          expectedVersion: 1,
          name: 'x',
          description: '',
        ),
        () => client.deletePlaylist(playlistId: 'pl-1', expectedVersion: 1),
        () => client.addPlaylistTracks(
          playlistId: 'pl-1',
          idempotencyKey: 'key-12345678',
          expectedVersion: 1,
          trackIds: <String>['trk-1'],
        ),
        () => client.removePlaylistTracks(
          playlistId: 'pl-1',
          idempotencyKey: 'key-12345678',
          expectedVersion: 1,
          trackIds: <String>['trk-1'],
        ),
        () => client.openStream('trk-1'),
      ];
      for (final call in calls) {
        await expectLater(
          call(),
          throwsA(
            isA<PcClientException>()
                .having((e) => e.code, 'code', PcClientErrorCodes.clientClosed)
                .having((e) => e.statusCode, 'statusCode', isNull)
                .having((e) => e.message, 'message', 'The client is closed.'),
          ),
        );
      }
      expect(server.requests, isEmpty);
    });

    test('uses an injected HttpClient and closes it on close()', () async {
      server.handler = (request) => sendJson(request, serverInfoJson());
      final injected = HttpClient();
      final client = newClient(httpClient: injected);
      await client.fetchInfo();
      expect(server.requests, hasLength(1));
      client.close();
      expect(() => injected.getUrl(server.baseUri), throwsStateError);
      client.close();
      await expectLater(
        client.fetchInfo(),
        throwsA(
          isA<PcClientException>().having(
            (e) => e.code,
            'code',
            PcClientErrorCodes.clientClosed,
          ),
        ),
      );
    });

    test(
      'closing while a request is in flight fails that request promptly',
      () async {
        final started = Completer<void>();
        final gate = Completer<void>();
        server.handler = (request) async {
          if (!started.isCompleted) started.complete();
          await gate.future;
          await sendJson(request, serverInfoJson());
        };
        final client = newClient();
        final pending = client.fetchInfo();
        await started.future.timeout(const Duration(seconds: 5));
        client.close();
        try {
          await pending.timeout(const Duration(seconds: 5));
          fail('expected PcClientException');
        } on PcClientException catch (error) {
          expect(error.code, PcClientErrorCodes.networkError);
          expect(error.statusCode, isNull);
        } finally {
          gate.complete();
        }
      },
    );
  });
}

/// Minimal HttpClient stand-in that only records close() calls. A concrete
/// noSuchMethod forwards every other member, which is allowed for interface
/// implementations and keeps the test independent of dart:io internals.
class _TrackingHttpClient implements HttpClient {
  int closeCalls = 0;
  int forceCloseCalls = 0;

  @override
  void close({bool force = false}) {
    closeCalls++;
    if (force) forceCloseCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
