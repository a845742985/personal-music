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

  group('queryTracks', () {
    test(
      'GETs /api/library/tracks without query parameters by default',
      () async {
        server.handler = (request) => sendJson(
          request,
          trackPageJson(
            nextCursor: 'next-1',
            previousCursor: 'prev-1',
            anchorIndex: 0,
            total: 42,
            tracks: <Object?>[
              fullTrackJson(),
              minimalTrackJson(isMissing: true),
            ],
          ),
        );
        final client = newClient(token: testToken);
        final page = await client.queryTracks();
        expect(page.total, 42);
        expect(page.tracks, hasLength(2));
        expect(page.tracks.first.trackId, 'trk-1');
        expect(page.tracks.first.title, '夜曲');
        expect(page.tracks.first.artist, '周杰伦');
        expect(page.tracks.first.coverSha256, 'a' * 64);
        expect(page.tracks.first.addedAt.isUtc, isTrue);
        expect(page.tracks.last.trackId, 'trk-min');
        expect(page.tracks.last.artist, isNull);
        expect(page.tracks.last.isMissing, isTrue);
        expect(page.nextCursor, 'next-1');
        expect(page.previousCursor, 'prev-1');
        expect(page.anchorIndex, 0);
        final recorded = server.requests.single;
        expect(recorded.method, 'GET');
        expect(recorded.path, '/api/library/tracks');
        expect(recorded.query, isEmpty);
        expect(recorded.header('accept'), 'application/json');
        expect(recorded.header('authorization'), 'Bearer $testToken');
      },
    );

    test('sends every query parameter with its wire name', () async {
      server.handler = (request) => sendJson(request, trackPageJson());
      final client = newClient();
      await client.queryTracks(
        search: '周杰伦 夜曲',
        sort: LibrarySortField.recentlyAdded,
        direction: LibrarySortDirection.desc,
        limit: 25,
        cursor: 'opaque-cursor+/=',
        backward: true,
        locate: 'trk-42',
      );
      final query = server.requests.single.query;
      expect(query, <String, String>{
        'search': '周杰伦 夜曲',
        'sort': 'recentlyAdded',
        'direction': 'desc',
        'limit': '25',
        'cursor': 'opaque-cursor+/=',
        'backward': 'true',
        'locate': 'trk-42',
      });
      expect(server.requests.single.path, '/api/library/tracks');
    });

    test('sends backward=false and omits unset optional parameters', () async {
      server.handler = (request) => sendJson(request, trackPageJson());
      final client = newClient();
      await client.queryTracks(search: '', backward: false, limit: 200);
      final query = server.requests.single.query;
      expect(query, <String, String>{
        'search': '',
        'limit': '200',
        'backward': 'false',
      });
    });

    test('maps every sort field and direction to its wire name', () async {
      server.handler = (request) => sendJson(request, trackPageJson());
      final client = newClient();
      for (final field in LibrarySortField.values) {
        await client.queryTracks(sort: field);
        expect(server.requests.last.query, <String, String>{
          'sort': field.wireName,
        });
      }
      for (final direction in LibrarySortDirection.values) {
        await client.queryTracks(direction: direction);
        expect(server.requests.last.query, <String, String>{
          'direction': direction.wireName,
        });
      }
      expect(server.requests, hasLength(9));
    });

    test('maps 400 INVALID_CURSOR and 400 INVALID_REQUEST envelopes', () async {
      server.handler = (request) =>
          sendError(request, 400, 'INVALID_CURSOR', 'The cursor is invalid.');
      final client = newClient();
      await expectLater(
        client.queryTracks(cursor: 'tampered'),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.code, 'code', 'INVALID_CURSOR')
              .having((e) => e.message, 'message', 'The cursor is invalid.'),
        ),
      );
      server.handler = (request) =>
          sendError(request, 400, 'INVALID_REQUEST', 'Invalid request.');
      await expectLater(
        client.queryTracks(sort: LibrarySortField.title, limit: 500),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.code, 'code', 'INVALID_REQUEST'),
        ),
      );
    });

    test('maps a malformed track page to INVALID_RESPONSE', () async {
      server.handler = (request) =>
          sendJson(request, <String, Object?>{'tracks': 'nope', 'total': 1});
      final client = newClient();
      await expectLater(
        client.queryTracks(),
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

  group('getTrack', () {
    test('GETs an encoded track id and returns TrackDto', () async {
      server.handler = (request) =>
          sendJson(request, fullTrackJson(trackId: 'a b/c?#周', title: '轨迹'));
      final client = newClient(token: testToken);
      final track = await client.getTrack('a b/c?#周');
      expect(track, isNotNull);
      expect(track!.trackId, 'a b/c?#周');
      expect(track.title, '轨迹');
      expect(track.album, '十一月的萧邦');
      expect(track.year, 2005);
      expect(track.durationMs, 226000);
      expect(track.coverMime, 'image/jpeg');
      final recorded = server.requests.single;
      expect(recorded.method, 'GET');
      expect(recorded.path, '/api/library/tracks/a%20b%2Fc%3F%23%E5%91%A8');
      expect(recorded.segments.last, 'a b/c?#周');
      expect(recorded.header('authorization'), 'Bearer $testToken');
      expect(recorded.header('accept'), 'application/json');
    });

    test('returns null for 404 TRACK_NOT_FOUND', () async {
      server.handler = (request) =>
          sendError(request, 404, 'TRACK_NOT_FOUND', 'Track not found.');
      final client = newClient();
      expect(await client.getTrack('missing'), isNull);
      expect(server.requests.single.path, '/api/library/tracks/missing');
    });

    test('throws for a 404 with a different error code', () async {
      server.handler = (request) =>
          sendError(request, 404, 'NOT_FOUND', 'Not found.');
      final client = newClient();
      await expectLater(
        client.getTrack('trk-1'),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.code, 'code', 'NOT_FOUND'),
        ),
      );
    });

    test(
      'maps a 404 without a valid error envelope to INVALID_RESPONSE',
      () async {
        server.handler = (request) => sendText(request, 'gone', status: 404);
        final client = newClient();
        await expectLater(
          client.getTrack('trk-1'),
          throwsA(
            isA<PcClientException>()
                .having((e) => e.statusCode, 'statusCode', 404)
                .having(
                  (e) => e.code,
                  'code',
                  PcClientErrorCodes.invalidResponse,
                ),
          ),
        );
      },
    );

    test('maps a malformed 200 track to INVALID_RESPONSE', () async {
      server.handler = (request) =>
          sendJson(request, <String, Object?>{'trackId': 'trk-1', 'title': ''});
      final client = newClient();
      await expectLater(
        client.getTrack('trk-1'),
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

  group('listAlbums', () {
    test('GETs /api/library/albums and parses the albums array', () async {
      server.handler = (request) => sendJson(request, <String, Object?>{
        'albums': <Object?>[
          albumJson(),
          <String, Object?>{
            'album': null,
            'albumArtist': null,
            'trackCount': 0,
          },
        ],
      });
      final client = newClient();
      final albums = await client.listAlbums();
      expect(albums, hasLength(2));
      expect(albums.first.album, '十一月的萧邦');
      expect(albums.first.albumArtist, '周杰伦');
      expect(albums.first.trackCount, 12);
      expect(albums.first.year, 2005);
      expect(albums.last.album, isNull);
      expect(albums.last.year, isNull);
      expect(albums.last.trackCount, 0);
      final recorded = server.requests.single;
      expect(recorded.method, 'GET');
      expect(recorded.path, '/api/library/albums');
      expect(recorded.query, isEmpty);
    });

    test('maps malformed albums responses to INVALID_RESPONSE', () async {
      final client = newClient();
      server.handler = (request) => sendJson(request, <String, Object?>{});
      await expectLater(
        client.listAlbums(),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.code, 'code', PcClientErrorCodes.invalidResponse)
              .having((e) => e.statusCode, 'statusCode', 200),
        ),
      );
      server.handler = (request) =>
          sendJson(request, <String, Object?>{'albums': 'nope'});
      await expectLater(
        client.listAlbums(),
        throwsA(
          isA<PcClientException>().having(
            (e) => e.code,
            'code',
            PcClientErrorCodes.invalidResponse,
          ),
        ),
      );
      server.handler = (request) => sendJson(request, <String, Object?>{
        'albums': <Object?>[
          <String, Object?>{'trackCount': -1},
        ],
      });
      await expectLater(
        client.listAlbums(),
        throwsA(
          isA<PcClientException>().having(
            (e) => e.code,
            'code',
            PcClientErrorCodes.invalidResponse,
          ),
        ),
      );
    });

    test('maps error envelopes and sends the bearer token', () async {
      server.handler = (request) => sendError(
        request,
        403,
        'FORBIDDEN_REMOTE',
        'Remote access is not allowed.',
      );
      final client = newClient(token: testToken);
      await expectLater(
        client.listAlbums(),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 403)
              .having((e) => e.code, 'code', 'FORBIDDEN_REMOTE'),
        ),
      );
      expect(
        server.requests.single.header('authorization'),
        'Bearer $testToken',
      );
    });
  });

  group('getCover', () {
    test('GETs raw cover bytes with Content-Type and ETag', () async {
      final bytes = <int>[0, 1, 2, 127, 128, 254, 255];
      server.handler = (request) async {
        final response = request.response;
        response.statusCode = 200;
        response.headers.set(HttpHeaders.contentTypeHeader, 'image/png');
        response.headers.set(HttpHeaders.etagHeader, '"cover-abc"');
        response.add(bytes);
        await response.close();
      };
      final client = newClient(token: testToken);
      final cover = await client.getCover('trk-1');
      expect(cover, isNotNull);
      expect(cover!.bytes, orderedEquals(bytes));
      expect(cover.mimeType, 'image/png');
      expect(cover.etag, '"cover-abc"');
      final recorded = server.requests.single;
      expect(recorded.method, 'GET');
      expect(recorded.path, '/api/library/tracks/trk-1/cover');
      expect(recorded.query, isEmpty);
      expect(recorded.header('accept'), '*/*');
      expect(recorded.header('accept-encoding'), 'identity');
      expect(recorded.header('authorization'), 'Bearer $testToken');
    });

    test('adds the size query parameter and encodes the track id', () async {
      server.handler = (request) async {
        final response = request.response;
        response.statusCode = 200;
        response.headers.set(HttpHeaders.contentTypeHeader, 'image/webp');
        response.headers.set(HttpHeaders.etagHeader, '"v2"');
        response.add(<int>[9, 8, 7]);
        await response.close();
      };
      final client = newClient();
      final cover = await client.getCover('a b/周', size: 256);
      expect(cover!.mimeType, 'image/webp');
      expect(cover.bytes, orderedEquals(<int>[9, 8, 7]));
      final recorded = server.requests.single;
      expect(recorded.path, '/api/library/tracks/a%20b%2F%E5%91%A8/cover');
      expect(recorded.segments.last, 'cover');
      expect(recorded.query, <String, String>{'size': '256'});
    });

    test(
      'returns null for HTTP 404 even without a JSON error envelope',
      () async {
        server.handler = (request) =>
            sendText(request, 'no cover', status: 404);
        final client = newClient();
        expect(await client.getCover('trk-1'), isNull);
        server.handler = (request) =>
            sendError(request, 404, 'NOT_FOUND', 'Not found.');
        expect(await client.getCover('trk-1', size: 512), isNull);
      },
    );

    test('rejects a 2xx cover without ETag or Content-Type', () async {
      final client = newClient();
      server.handler = (request) async {
        final response = request.response;
        response.statusCode = 200;
        response.headers.set(HttpHeaders.contentTypeHeader, 'image/jpeg');
        response.add(<int>[1, 2, 3]);
        await response.close();
      };
      await expectLater(
        client.getCover('trk-1'),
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
      server.handler = (request) async {
        final response = request.response;
        response.statusCode = 200;
        response.headers.removeAll(HttpHeaders.contentTypeHeader);
        response.headers.set(HttpHeaders.etagHeader, '"only-etag"');
        response.add(<int>[1, 2, 3]);
        await response.close();
      };
      await expectLater(
        client.getCover('trk-1'),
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

    test('maps non-404 error responses to PcClientException', () async {
      server.handler = (request) =>
          sendError(request, 500, 'INTERNAL_ERROR', 'Internal error.');
      final client = newClient();
      await expectLater(
        client.getCover('trk-1'),
        throwsA(
          isA<PcClientException>()
              .having((e) => e.statusCode, 'statusCode', 500)
              .having((e) => e.code, 'code', 'INTERNAL_ERROR'),
        ),
      );
    });
  });
}
