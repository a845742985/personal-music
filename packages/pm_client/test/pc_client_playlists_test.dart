import 'package:pm_client/pm_client.dart';
import 'package:test/test.dart';

import 'support/fake_pc_server.dart';
import 'support/fixtures.dart';

const String createKey = 'create-key-0001';
const String updateKey = 'update-key-0002';
const String itemsKey = 'items-key-0003';
const String removeKey = 'remove-key-0004';

void main() {
  late FakePcServer server;
  final List<PcClient> clients = <PcClient>[];

  PcClient newClient({
    String? token,
    Duration timeout = const Duration(seconds: 15),
  }) {
    final client = PcClient(
      baseUri: server.baseUri,
      token: token,
      timeout: timeout,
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

  group('listPlaylists', () {
    test('GETs /api/playlists and parses summaries', () async {
      server.handler = (request) => sendJson(request, <String, Object?>{
        'playlists': <Object?>[
          playlistSummaryJson(),
          playlistSummaryJson(
            id: 'pl-2',
            name: '睡前',
            version: 1,
            trackCount: 0,
          ),
        ],
      });
      final client = newClient(token: testToken);
      final playlists = await client.listPlaylists();
      expect(playlists, hasLength(2));
      expect(playlists.first.id, 'pl-1');
      expect(playlists.first.name, '跑步');
      expect(playlists.first.description, '晨跑歌单');
      expect(playlists.first.version, 2);
      expect(playlists.first.trackCount, 2);
      expect(playlists.first.createdAt.isUtc, isTrue);
      expect(playlists.last.id, 'pl-2');
      final recorded = server.requests.single;
      expect(recorded.method, 'GET');
      expect(recorded.path, '/api/playlists');
      expect(recorded.query, isEmpty);
      expect(recorded.header('accept'), 'application/json');
      expect(recorded.header('authorization'), 'Bearer $testToken');
    });

    test('maps malformed playlist lists to INVALID_RESPONSE', () async {
      final client = newClient();
      server.handler = (request) => sendJson(request, <String, Object?>{});
      await expectLater(
        client.listPlaylists(),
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
      server.handler = (request) => sendJson(request, <String, Object?>{
        'playlists': <Object?>[
          <String, Object?>{'id': 'pl-1'},
        ],
      });
      await expectLater(
        client.listPlaylists(),
        throwsA(
          isA<PcClientException>().having(
            (e) => e.code,
            'code',
            PcClientErrorCodes.invalidResponse,
          ),
        ),
      );
    });

    test('maps error envelopes to PcClientException', () async {
      server.handler = (request) => sendError(
        request,
        401,
        'UNAUTHORIZED',
        'Authentication is required.',
      );
      final client = newClient();
      await expectLater(
        client.listPlaylists(),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.code, 'code', 'UNAUTHORIZED'),
        ),
      );
    });
  });

  group('getPlaylist', () {
    test('GETs an encoded playlist id and parses the detail', () async {
      server.handler = (request) => sendJson(
        request,
        playlistDetailJson(id: 'pl a/b?#周', version: 4),
        headers: <String, String>{'etag': '"4"'},
      );
      final client = newClient();
      final detail = await client.getPlaylist('pl a/b?#周');
      expect(detail, isNotNull);
      expect(detail!.id, 'pl a/b?#周');
      expect(detail.version, 4);
      expect(detail.trackCount, 2);
      expect(detail.items, hasLength(2));
      expect(detail.items[0].trackId, 'trk-1');
      expect(detail.items[0].position, 0);
      expect(detail.items[0].track?.title, '夜曲');
      expect(detail.items[1].trackId, 'trk-gone');
      expect(detail.items[1].track, isNull);
      final recorded = server.requests.single;
      expect(recorded.method, 'GET');
      expect(recorded.path, '/api/playlists/pl%20a%2Fb%3F%23%E5%91%A8');
      expect(recorded.segments.last, 'pl a/b?#周');
    });

    test('returns null for HTTP 404 regardless of the error body', () async {
      final client = newClient();
      server.handler = (request) =>
          sendError(request, 404, 'NOT_FOUND', 'Not found.');
      expect(await client.getPlaylist('pl-missing'), isNull);
      server.handler = (request) => sendText(request, 'gone', status: 404);
      expect(await client.getPlaylist('pl-missing'), isNull);
    });

    test('throws for non-404 errors and malformed 200 bodies', () async {
      final client = newClient();
      server.handler = (request) =>
          sendError(request, 500, 'INTERNAL_ERROR', 'Internal error.');
      await expectLater(
        client.getPlaylist('pl-1'),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 500)
              .having((e) => e.code, 'code', 'INTERNAL_ERROR'),
        ),
      );
      server.handler = (request) => sendJson(request, <String, Object?>{
        'id': 'pl-1',
        'name': 'x',
        'description': '',
        'version': 0,
        'createdAt': '2026-12-28T11:00:00Z',
        'updatedAt': '2026-12-28T11:00:00Z',
        'trackCount': 0,
        'items': <Object?>[],
      });
      await expectLater(
        client.getPlaylist('pl-1'),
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
  });

  group('createPlaylist', () {
    test('POSTs with Idempotency-Key and JSON Content-Type', () async {
      server.handler = (request) => sendJson(
        request,
        playlistDetailJson(version: 1, items: <Object?>[], trackCount: 0),
        status: 201,
        headers: <String, String>{'etag': '"1"'},
      );
      final client = newClient(token: testToken);
      final detail = await client.createPlaylist(
        idempotencyKey: createKey,
        name: '跑步',
      );
      expect(detail.version, 1);
      expect(detail.items, isEmpty);
      final recorded = server.requests.single;
      expect(recorded.method, 'POST');
      expect(recorded.path, '/api/playlists');
      expect(recorded.query, isEmpty);
      expect(recorded.header('authorization'), 'Bearer $testToken');
      expect(recorded.header('idempotency-key'), createKey);
      expect(recorded.header('content-type'), startsWith('application/json'));
      expect(recorded.header('accept'), 'application/json');
      // description and trackIds are omitted when null.
      expect(recorded.jsonBody, <String, Object?>{'name': '跑步'});
    });

    test('sends description and trackIds as UTF-8 JSON', () async {
      server.handler = (request) =>
          sendJson(request, playlistDetailJson(version: 1), status: 201);
      final client = newClient();
      await client.createPlaylist(
        idempotencyKey: createKey,
        name: '夜曲 🎵',
        description: '周末循环',
        trackIds: <String>['trk-1', 'trk-2', 'trk-1'],
      );
      final recorded = server.requests.single;
      expect(
        recorded.header('content-type'),
        'application/json; charset=utf-8',
      );
      expect(recorded.jsonBody, <String, Object?>{
        'name': '夜曲 🎵',
        'description': '周末循环',
        'trackIds': <Object?>['trk-1', 'trk-2', 'trk-1'],
      });
      expect(recorded.body, contains('夜曲 🎵'));
    });

    test('maps 409 REQUEST_ID_CONFLICT and 400 INVALID_REQUEST', () async {
      server.handler = (request) => sendError(
        request,
        409,
        'REQUEST_ID_CONFLICT',
        'The request id was reused with a different request.',
      );
      final client = newClient();
      await expectLater(
        client.createPlaylist(idempotencyKey: createKey, name: '跑步'),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 409)
              .having((e) => e.code, 'code', 'REQUEST_ID_CONFLICT')
              .having(
                (e) => e.message,
                'message',
                'The request id was reused with a different request.',
              )
              .having((e) => e.currentPlaylist, 'currentPlaylist', isNull),
        ),
      );
      server.handler = (request) =>
          sendError(request, 400, 'INVALID_REQUEST', 'Invalid request.');
      await expectLater(
        client.createPlaylist(idempotencyKey: 'short', name: ''),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.code, 'code', 'INVALID_REQUEST'),
        ),
      );
      expect(server.requests.last.header('idempotency-key'), 'short');
    });

    test('maps a malformed 201 detail to INVALID_RESPONSE', () async {
      server.handler = (request) =>
          sendJson(request, <String, Object?>{'id': 'pl-1'}, status: 201);
      final client = newClient();
      await expectLater(
        client.createPlaylist(idempotencyKey: createKey, name: 'x'),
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

  group('updatePlaylist', () {
    test('PATCHes with Idempotency-Key, If-Match and JSON body', () async {
      server.handler = (request) => sendJson(
        request,
        playlistDetailJson(
          id: 'pl-9',
          name: '新名字',
          description: '新描述',
          version: 4,
        ),
        headers: <String, String>{'etag': '"4"'},
      );
      final client = newClient(token: testToken);
      final detail = await client.updatePlaylist(
        playlistId: 'pl-9',
        idempotencyKey: updateKey,
        expectedVersion: 3,
        name: '新名字',
        description: '新描述',
      );
      expect(detail.version, 4);
      expect(detail.name, '新名字');
      final recorded = server.requests.single;
      expect(recorded.method, 'PATCH');
      expect(recorded.path, '/api/playlists/pl-9');
      expect(recorded.header('authorization'), 'Bearer $testToken');
      expect(recorded.header('idempotency-key'), updateKey);
      expect(recorded.header('if-match'), '"3"');
      expect(recorded.header('content-type'), startsWith('application/json'));
      expect(recorded.header('accept'), 'application/json');
      expect(recorded.jsonBody, <String, Object?>{
        'name': '新名字',
        'description': '新描述',
      });
    });

    test('parses 412 PRECONDITION_FAILED with the current playlist', () async {
      final current = playlistDetailJson(
        id: 'pl-9',
        name: '别人改的名字',
        version: 5,
      );
      server.handler = (request) => sendError(
        request,
        412,
        'PRECONDITION_FAILED',
        'Playlist version conflict.',
        current: current,
      );
      final client = newClient();
      try {
        await client.updatePlaylist(
          playlistId: 'pl-9',
          idempotencyKey: updateKey,
          expectedVersion: 4,
          name: '新名字',
          description: '新描述',
        );
        fail('expected PcClientException');
      } on PcClientException catch (error) {
        expect(error.statusCode, 412);
        expect(error.code, 'PRECONDITION_FAILED');
        expect(error.message, 'Playlist version conflict.');
        expect(error.currentPlaylist, isNotNull);
        expect(error.currentPlaylist!.id, 'pl-9');
        expect(error.currentPlaylist!.name, '别人改的名字');
        expect(error.currentPlaylist!.version, 5);
        expect(error.currentPlaylist!.items, hasLength(2));
        expect(error.currentPlaylist!.items.first.track?.title, '夜曲');
        expect(error.toString(), isNot(contains(testToken)));
      }
      expect(server.requests.single.header('if-match'), '"4"');
    });

    test(
      'accepts a 412 without current and rejects a malformed current',
      () async {
        final client = newClient();
        server.handler = (request) =>
            sendError(request, 412, 'PRECONDITION_FAILED', 'Conflict.');
        try {
          await client.updatePlaylist(
            playlistId: 'pl-9',
            idempotencyKey: updateKey,
            expectedVersion: 1,
            name: 'n',
            description: 'd',
          );
          fail('expected PcClientException');
        } on PcClientException catch (error) {
          expect(error.statusCode, 412);
          expect(error.code, 'PRECONDITION_FAILED');
          expect(error.currentPlaylist, isNull);
        }
        server.handler = (request) => sendJson(request, <String, Object?>{
          'error': <String, Object?>{
            'code': 'PRECONDITION_FAILED',
            'message': 'Conflict.',
          },
          'current': <String, Object?>{'id': 'pl-9'},
        }, status: 412);
        await expectLater(
          client.updatePlaylist(
            playlistId: 'pl-9',
            idempotencyKey: updateKey,
            expectedVersion: 1,
            name: 'n',
            description: 'd',
          ),
          throwsA(
            isA<PcClientException>()
                .having((e) => e.statusCode, 'statusCode', 412)
                .having(
                  (e) => e.code,
                  'code',
                  PcClientErrorCodes.invalidResponse,
                ),
          ),
        );
      },
    );

    test('throws for 404 and 409 instead of returning null', () async {
      final client = newClient();
      server.handler = (request) =>
          sendError(request, 404, 'NOT_FOUND', 'Playlist not found.');
      await expectLater(
        client.updatePlaylist(
          playlistId: 'pl-gone',
          idempotencyKey: updateKey,
          expectedVersion: 1,
          name: 'n',
          description: 'd',
        ),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.code, 'code', 'NOT_FOUND'),
        ),
      );
      server.handler = (request) =>
          sendError(request, 409, 'REQUEST_ID_CONFLICT', 'Conflict.');
      await expectLater(
        client.updatePlaylist(
          playlistId: 'pl-9',
          idempotencyKey: updateKey,
          expectedVersion: 1,
          name: 'n',
          description: 'd',
        ),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 409)
              .having((e) => e.code, 'code', 'REQUEST_ID_CONFLICT'),
        ),
      );
    });
  });

  group('deletePlaylist', () {
    test('DELETEs with If-Match only and accepts 204 without a body', () async {
      server.handler = (request) async {
        final response = request.response;
        response.statusCode = 204;
        await response.close();
      };
      final client = newClient(token: testToken);
      await expectLater(
        client.deletePlaylist(playlistId: 'pl-7', expectedVersion: 5),
        completes,
      );
      final recorded = server.requests.single;
      expect(recorded.method, 'DELETE');
      expect(recorded.path, '/api/playlists/pl-7');
      expect(recorded.header('authorization'), 'Bearer $testToken');
      expect(recorded.header('if-match'), '"5"');
      expect(recorded.header('idempotency-key'), isNull);
      expect(recorded.header('content-type'), isNull);
      expect(recorded.header('accept'), 'application/json');
      expect(recorded.bodyBytes, isEmpty);
    });

    test('parses current from a 412 response', () async {
      final current = playlistDetailJson(id: 'pl-7', version: 6);
      server.handler = (request) => sendError(
        request,
        412,
        'PRECONDITION_FAILED',
        'Conflict.',
        current: current,
      );
      final client = newClient();
      try {
        await client.deletePlaylist(playlistId: 'pl-7', expectedVersion: 5);
        fail('expected PcClientException');
      } on PcClientException catch (error) {
        expect(error.statusCode, 412);
        expect(error.code, 'PRECONDITION_FAILED');
        expect(error.currentPlaylist, isNotNull);
        expect(error.currentPlaylist!.version, 6);
        expect(error.currentPlaylist!.id, 'pl-7');
      }
    });

    test('throws NOT_FOUND for unknown playlists', () async {
      server.handler = (request) =>
          sendError(request, 404, 'NOT_FOUND', 'Playlist not found.');
      final client = newClient();
      await expectLater(
        client.deletePlaylist(playlistId: 'pl-gone', expectedVersion: 1),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.code, 'code', 'NOT_FOUND'),
        ),
      );
    });
  });

  group('addPlaylistTracks', () {
    test('POSTs trackIds with Idempotency-Key and If-Match', () async {
      server.handler = (request) => sendJson(
        request,
        playlistDetailJson(version: 3),
        headers: <String, String>{'etag': '"3"'},
      );
      final client = newClient(token: testToken);
      final detail = await client.addPlaylistTracks(
        playlistId: 'pl-1',
        idempotencyKey: itemsKey,
        expectedVersion: 2,
        trackIds: <String>['trk-2', 'trk-1', 'trk-2'],
      );
      expect(detail.version, 3);
      final recorded = server.requests.single;
      expect(recorded.method, 'POST');
      expect(recorded.path, '/api/playlists/pl-1/items');
      expect(recorded.header('authorization'), 'Bearer $testToken');
      expect(recorded.header('idempotency-key'), itemsKey);
      expect(recorded.header('if-match'), '"2"');
      expect(recorded.header('content-type'), startsWith('application/json'));
      expect(recorded.jsonBody, <String, Object?>{
        'trackIds': <Object?>['trk-2', 'trk-1', 'trk-2'],
      });
    });

    test('maps 400 INVALID_REQUEST and 412 with current', () async {
      final client = newClient();
      server.handler = (request) =>
          sendError(request, 400, 'INVALID_REQUEST', 'Unknown track id.');
      await expectLater(
        client.addPlaylistTracks(
          playlistId: 'pl-1',
          idempotencyKey: itemsKey,
          expectedVersion: 2,
          trackIds: <String>['trk-unknown'],
        ),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.code, 'code', 'INVALID_REQUEST'),
        ),
      );
      server.handler = (request) => sendError(
        request,
        412,
        'PRECONDITION_FAILED',
        'Conflict.',
        current: playlistDetailJson(version: 4),
      );
      try {
        await client.addPlaylistTracks(
          playlistId: 'pl-1',
          idempotencyKey: itemsKey,
          expectedVersion: 2,
          trackIds: <String>['trk-3'],
        );
        fail('expected PcClientException');
      } on PcClientException catch (error) {
        expect(error.statusCode, 412);
        expect(error.code, 'PRECONDITION_FAILED');
        expect(error.currentPlaylist?.version, 4);
      }
    });
  });

  group('removePlaylistTracks', () {
    test('POSTs to /items/remove with Idempotency-Key and If-Match', () async {
      server.handler = (request) => sendJson(
        request,
        playlistDetailJson(version: 6),
        headers: <String, String>{'etag': '"6"'},
      );
      final client = newClient(token: testToken);
      final detail = await client.removePlaylistTracks(
        playlistId: 'pl-1',
        idempotencyKey: removeKey,
        expectedVersion: 5,
        trackIds: <String>['trk-9', 'trk-8'],
      );
      expect(detail.version, 6);
      final recorded = server.requests.single;
      expect(recorded.method, 'POST');
      expect(recorded.path, '/api/playlists/pl-1/items/remove');
      expect(recorded.header('authorization'), 'Bearer $testToken');
      expect(recorded.header('idempotency-key'), removeKey);
      expect(recorded.header('if-match'), '"5"');
      expect(recorded.header('content-type'), startsWith('application/json'));
      expect(recorded.jsonBody, <String, Object?>{
        'trackIds': <Object?>['trk-9', 'trk-8'],
      });
    });

    test('parses current from a 412 response and throws for 404', () async {
      final client = newClient();
      server.handler = (request) => sendError(
        request,
        412,
        'PRECONDITION_FAILED',
        'Conflict.',
        current: playlistDetailJson(version: 9),
      );
      try {
        await client.removePlaylistTracks(
          playlistId: 'pl-1',
          idempotencyKey: removeKey,
          expectedVersion: 5,
          trackIds: <String>['trk-1'],
        );
        fail('expected PcClientException');
      } on PcClientException catch (error) {
        expect(error.statusCode, 412);
        expect(error.code, 'PRECONDITION_FAILED');
        expect(error.currentPlaylist?.version, 9);
      }
      server.handler = (request) =>
          sendError(request, 404, 'NOT_FOUND', 'Playlist not found.');
      await expectLater(
        client.removePlaylistTracks(
          playlistId: 'pl-gone',
          idempotencyKey: removeKey,
          expectedVersion: 1,
          trackIds: <String>['trk-1'],
        ),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.code, 'code', 'NOT_FOUND'),
        ),
      );
    });
  });
}
