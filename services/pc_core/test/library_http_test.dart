import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:pm_contract/pm_contract.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'library/library_test_utils.dart';
import 'support/harness.dart';
import 'support/library_http_harness.dart';
import 'support/sqlite_test_setup.dart';

const String _tracksPath = '/api/library/tracks';
const String _albumsPath = '/api/library/albums';

List<String> _pageIds(HttpResult result) {
  final page = TrackPageDto.fromJson(result.json);
  return page.tracks.map((track) => track.trackId).toList();
}

Future<List<String>> _storePageIds(
  LibraryHttpHarness h, {
  String? search,
  TrackSortField field = TrackSortField.custom,
  SortDirection direction = SortDirection.asc,
  int limit = 200,
}) async {
  final page = await h.store.queryTracks(
    query: TrackQuery(
      search: search,
      sort: TrackSort(field: field, direction: direction),
    ),
    limit: limit,
  );
  return page.tracks.map((track) => track.id).toList();
}

String _tamperLastChar(String value) {
  final last = value[value.length - 1];
  final replacement = last == 'A' ? 'B' : 'A';
  return '${value.substring(0, value.length - 1)}$replacement';
}

void main() {
  configureSqliteForTests();

  group('production mode info and lifecycle', () {
    test(
      'info exposes production capabilities and store track count',
      () async {
        final h = await startLibraryHttpHarness();
        final res = await h.fetch('GET', h.uri(ApiPaths.info));
        expect(res.statusCode, 200);
        final info = ServerInfo.fromJson(res.json);
        expect(info.service, ApiMetadata.serviceName);
        expect(info.apiVersion, 's3-02');
        expect(info.version, ApiMetadata.serviceVersion);
        expect(info.trackCount, 8);
        expect(info.trackCount, await h.store.countTracks());
        expect(info.capabilities.upload, isFalse);
        expect(info.capabilities.tagEdit, isFalse);
        expect(info.capabilities.library, isTrue);
        expect(info.capabilities.playlists, isTrue);
        final caps =
            (res.json! as Map<String, dynamic>)['capabilities']
                as Map<String, dynamic>;
        expect(caps.keys.toSet(), <String>{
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
        expect(res.body, isNot(contains(h.rootDir.path)));
        expect(res.body, isNot(contains('01_alpha.mp3')));
        expect(res.body.toLowerCase(), isNot(contains('token')));
        expect(
          h.logs.first,
          startsWith('pc_core listening on http://127.0.0.1:'),
        );
        expect(h.logs.first, endsWith('(tracks: 8)'));
      },
    );

    test('embedded config has no media path and validates arguments', () {
      final config = ServiceConfig.embedded(
        host: ' 127.0.0.1 ',
        port: 9000,
        pin: 'secret-pin',
      );
      expect(config.host, '127.0.0.1');
      expect(config.mediaPath, isNull);
      expect(config.toString(), isNot(contains('secret-pin')));
      expect(config.toString(), contains('mediaPath: <none>'));
      expect(config.toString(), contains('pin: <redacted>'));
      expect(
        () => ServiceConfig.embedded(host: '', port: 1, pin: 'x'),
        throwsA(isA<ConfigException>()),
      );
      expect(
        () => ServiceConfig.embedded(host: '127.0.0.1', port: 65536, pin: 'x'),
        throwsA(isA<ConfigException>()),
      );
      expect(
        () => ServiceConfig.embedded(host: '127.0.0.1', port: 1, pin: ''),
        throwsA(isA<ConfigException>()),
      );
      expect(
        () => ServiceConfig.embedded(
          host: '127.0.0.1',
          port: 1,
          pin: 'x',
          pinTtlSeconds: 0,
        ),
        throwsA(isA<ConfigException>()),
      );
      expect(
        () => ServiceConfig.embedded(
          host: '127.0.0.1',
          port: 1,
          pin: 'x',
          maxPinAttempts: 0,
        ),
        throwsA(isA<ConfigException>()),
      );
      expect(
        () => ServiceConfig.embedded(
          host: '127.0.0.1',
          port: 1,
          pin: 'x',
          lockSeconds: 0,
        ),
        throwsA(isA<ConfigException>()),
      );
    });

    test('embedded start requires a library store or media path', () async {
      final server = PcCoreServer(
        config: ServiceConfig.embedded(
          host: '127.0.0.1',
          port: 0,
          pin: testPin,
        ),
        logSink: (_) {},
      );
      await expectLater(server.start(), throwsA(isA<StateError>()));
      expect(() => server.port, throwsStateError);
      expect(() => server.pairingSnapshot, throwsStateError);
      expect(() => server.rotatePairingPin('123456'), throwsStateError);
      expect(() => server.revokePairedSession('s1'), throwsStateError);
      expect(() => server.revokeAllPairedSessions(), throwsStateError);
      await server.close();
      await server.close();
    });

    test('failed start leaves no listener and close is idempotent', () async {
      final h = await startLibraryHttpHarness();
      final blocker = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final second = PcCoreServer(
        config: ServiceConfig.embedded(
          host: '127.0.0.1',
          port: blocker.port,
          pin: testPin,
        ),
        libraryStore: h.store,
        logSink: (_) {},
      );
      try {
        await expectLater(second.start(), throwsA(isA<SocketException>()));
        expect(() => second.pairingSnapshot, throwsStateError);
        expect(() => second.port, throwsStateError);
      } finally {
        await blocker.close();
      }
      await second.close();
      await second.close();

      await h.server.close(force: true);
      await h.server.close(force: true);
      expect(() => h.server.pairingSnapshot, throwsStateError);
      expect(() => h.server.port, throwsStateError);
    });
  });

  group('authentication and remote allow-list', () {
    test(
      'every production data endpoint requires a valid bearer token',
      () async {
        final h = await startLibraryHttpHarness();
        final token = await h.pairAndGetToken();
        final existing = h.trackId('01_alpha.mp3');
        const unknown = '00000000-0000-4000-8000-000000000000';
        final urls = <Uri>[
          h.uri(_tracksPath),
          h.uri('$_tracksPath/$existing'),
          h.uri('$_tracksPath/$unknown'),
          h.uri('$_tracksPath/$existing/cover'),
          h.uri('$_tracksPath/$unknown/cover'),
          h.uri(_albumsPath),
          h.uri('${ApiPaths.streamPrefix}$existing'),
          h.uri('${ApiPaths.streamPrefix}$unknown'),
          h.uri(ApiPaths.playlists),
          h.uri('/api/playlists/$unknown'),
        ];
        for (final url in urls) {
          final anon = await h.fetch('GET', url);
          expectErrorEnvelope(
            anon,
            status: 401,
            code: ApiErrorCodes.unauthorized,
          );
          expect(anon.header('www-authenticate'), 'Bearer');
          final wrong = await h.fetch(
            'GET',
            url,
            headers: const <String, String>{
              'authorization': 'Bearer not-a-real-token',
            },
          );
          expectErrorEnvelope(
            wrong,
            status: 401,
            code: ApiErrorCodes.unauthorized,
          );
          expect(wrong.body, anon.body);
          expect(anon.body, isNot(contains(existing)));
          expect(anon.body, isNot(contains(h.rootDir.path)));
        }
        final known = await h.fetch(
          'GET',
          h.uri('$_tracksPath/$existing'),
          headers: h.bearer(token),
        );
        expect(known.statusCode, 200);
        final missing = await h.fetch(
          'GET',
          h.uri('$_tracksPath/$unknown'),
          headers: h.bearer(token),
        );
        expectErrorEnvelope(
          missing,
          status: 404,
          code: ApiErrorCodes.trackNotFound,
        );
        final missingStream = await h.fetch(
          'GET',
          h.uri('${ApiPaths.streamPrefix}$unknown'),
          headers: h.bearer(token),
        );
        expectErrorEnvelope(
          missingStream,
          status: 404,
          code: ApiErrorCodes.trackNotFound,
        );
        final missingPlaylist = await h.fetch(
          'GET',
          h.uri('/api/playlists/$unknown'),
          headers: h.bearer(token),
        );
        expectErrorEnvelope(
          missingPlaylist,
          status: 404,
          code: ApiErrorCodes.notFound,
        );
      },
    );

    test('rejects public remote addresses with 403 FORBIDDEN_REMOTE', () async {
      final h = await startLibraryHttpHarness(
        remoteAddress: InternetAddress('203.0.113.7'),
      );
      final token = await h.pairAndGetToken();
      final id = h.trackId('01_alpha.mp3');
      final requests = <(String, Uri, String?, Map<String, String>)>[
        ('GET', h.uri(_tracksPath), null, <String, String>{}),
        ('GET', h.uri('$_tracksPath/$id'), null, <String, String>{}),
        ('GET', h.uri('$_tracksPath/$id/cover'), null, <String, String>{}),
        ('GET', h.uri(_albumsPath), null, <String, String>{}),
        ('GET', h.uri('${ApiPaths.streamPrefix}$id'), null, <String, String>{}),
        ('GET', h.uri(ApiPaths.playlists), null, <String, String>{}),
        (
          'POST',
          h.uri(ApiPaths.playlists),
          jsonEncode(<String, Object?>{'name': 'Remote'}),
          <String, String>{'idempotency-key': 'remote-key-0001'},
        ),
        (
          'PATCH',
          h.uri('/api/playlists/$id'),
          jsonEncode(<String, Object?>{'name': 'x', 'description': ''}),
          <String, String>{
            'idempotency-key': 'remote-key-0002',
            'if-match': '"1"',
          },
        ),
      ];
      for (final request in requests) {
        final res = await h.fetch(
          request.$1,
          request.$2,
          headers: <String, String>{...h.bearer(token), ...request.$4},
          body: request.$3,
        );
        expectErrorEnvelope(
          res,
          status: 403,
          code: ApiErrorCodes.forbiddenRemote,
        );
        expect(res.body, isNot(contains('Alpha')));
        expect(res.body, isNot(contains(h.rootDir.path)));
      }
    });

    test('allows loopback, private and link-local remote addresses', () async {
      for (final address in <String>[
        '127.0.0.1',
        '192.168.1.20',
        '10.0.0.5',
        '169.254.10.11',
      ]) {
        final h = await startLibraryHttpHarness(
          remoteAddress: InternetAddress(address),
        );
        final token = await h.pairAndGetToken();
        final list = await h.fetch(
          'GET',
          h.uri(_tracksPath),
          headers: h.bearer(token),
        );
        expect(list.statusCode, 200, reason: address);
        final stream = await h.fetch(
          'GET',
          h.uri('${ApiPaths.streamPrefix}${h.trackId('01_alpha.mp3')}'),
          headers: h.bearer(token),
        );
        expect(stream.statusCode, 200, reason: address);
      }
    });
  });

  group('GET /api/library/tracks', () {
    test('returns the default page with full track DTO fields', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      final res = await h.fetch(
        'GET',
        h.uri(_tracksPath),
        headers: h.bearer(token),
      );
      expect(res.statusCode, 200, reason: res.body);
      expect(res.header('content-type'), contains('application/json'));
      final page = TrackPageDto.fromJson(res.json);
      expect(page.total, 8);
      expect(page.tracks, hasLength(8));
      expect(page.nextCursor, isNull);
      expect(page.previousCursor, isNull);
      expect(page.anchorIndex, isNull);
      expect(page.tracks.map((track) => track.trackId).toList(), <String>[
        for (final path in defaultLibraryPaths) h.trackId(path),
      ]);
      final first = page.tracks.first;
      final sha = sha256.convert(h.pngCover).toString();
      expect(first.trackId, h.trackId('01_alpha.mp3'));
      expect(first.title, 'Alpha');
      expect(first.artist, 'Artist A');
      expect(first.album, 'Album One');
      expect(first.albumArtist, 'Band A');
      expect(first.genre, 'Rock');
      expect(first.year, 2020);
      expect(first.trackNumber, 1);
      expect(first.discNumber, 1);
      expect(first.durationMs, 1000);
      expect(first.sampleRate, 44100);
      expect(first.channels, 2);
      expect(first.bitDepth, 16);
      expect(first.coverSha256, sha);
      expect(first.coverMime, 'image/png');
      expect(first.isMissing, isFalse);
      expect(first.addedAt.isUtc, isTrue);
      expect(first.updatedAt.isUtc, isTrue);
      expect(page.tracks[3].title, 'Delta');
      expect(page.tracks[3].artist, isNull);
      expect(page.tracks[3].album, isNull);
      expect(page.tracks[3].durationMs, isNull);
      expect(res.body, isNot(contains(h.rootDir.path)));
      expect(res.body, isNot(contains('01_alpha.mp3')));
      expect(res.body, isNot(contains('relativePath')));
      expect(res.body, isNot(contains('coverRelPath')));
      expect(res.body, isNot(contains('rootId')));
    });

    test('paginates forward and backward with clamped limits', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      Future<HttpResult> query(Map<String, String> params) =>
          h.fetch('GET', h.uri(_tracksPath, params), headers: h.bearer(token));

      final page1 = await query(<String, String>{'limit': '2'});
      expect(page1.statusCode, 200, reason: page1.body);
      final parsed1 = TrackPageDto.fromJson(page1.json);
      expect(parsed1.total, 8);
      expect(parsed1.tracks, hasLength(2));
      expect(parsed1.nextCursor, isNotNull);
      expect(parsed1.previousCursor, isNull);
      expect(_pageIds(page1), <String>[
        h.trackId('01_alpha.mp3'),
        h.trackId('02_beta.flac'),
      ]);

      final collected = <String>[..._pageIds(page1)];
      String? cursor = parsed1.nextCursor;
      var pages = 1;
      while (cursor != null) {
        final next = await query(<String, String>{
          'limit': '2',
          'cursor': cursor,
        });
        expect(next.statusCode, 200, reason: next.body);
        final parsed = TrackPageDto.fromJson(next.json);
        expect(parsed.total, 8);
        expect(parsed.previousCursor, isNotNull);
        collected.addAll(_pageIds(next));
        cursor = parsed.nextCursor;
        pages++;
        expect(pages, lessThan(10));
      }
      expect(pages, 4);
      expect(collected, hasLength(8));
      expect(collected.toSet(), hasLength(8));
      expect(collected, await _storePageIds(h));

      final page2 = await query(<String, String>{
        'limit': '2',
        'cursor': parsed1.nextCursor!,
      });
      final parsed2 = TrackPageDto.fromJson(page2.json);
      expect(_pageIds(page2), <String>[
        h.trackId('03_gamma.wav'),
        h.trackId('04_delta.ape'),
      ]);
      expect(parsed2.previousCursor, isNotNull);
      final backward = await query(<String, String>{
        'limit': '2',
        'cursor': parsed2.nextCursor!,
        'backward': 'true',
      });
      expect(backward.statusCode, 200, reason: backward.body);
      final expectedBackward = await h.store.queryTracks(
        query: const TrackQuery(),
        limit: 2,
        cursor: parsed2.nextCursor,
        backward: true,
      );
      expect(_pageIds(backward), <String>[
        for (final track in expectedBackward.tracks) track.id,
      ]);
      expect(_pageIds(backward), <String>[
        h.trackId('02_beta.flac'),
        h.trackId('03_gamma.wav'),
      ]);

      final backwardWithoutCursor = await query(<String, String>{
        'limit': '3',
        'backward': 'true',
      });
      expect(_pageIds(backwardWithoutCursor), <String>[
        h.trackId('01_alpha.mp3'),
        h.trackId('02_beta.flac'),
        h.trackId('03_gamma.wav'),
      ]);
      expect(_pageIds(backwardWithoutCursor), await _storePageIds(h, limit: 3));

      expect(
        _pageIds(await query(<String, String>{'limit': '0'})),
        hasLength(1),
      );
      expect(
        _pageIds(await query(<String, String>{'limit': '-5'})),
        hasLength(1),
      );
      expect(
        _pageIds(await query(<String, String>{'limit': '999'})),
        hasLength(8),
      );
      expect(_pageIds(await query(<String, String>{})), hasLength(8));
    });

    test('rejects invalid query parameters and cursors', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      Future<HttpResult> query(Map<String, String> params) =>
          h.fetch('GET', h.uri(_tracksPath, params), headers: h.bearer(token));
      final invalidQueries = <Map<String, String>>[
        <String, String>{'sort': 'bogus'},
        <String, String>{'sort': ''},
        <String, String>{'direction': 'up'},
        <String, String>{'direction': ''},
        <String, String>{'limit': 'abc'},
        <String, String>{'limit': '1.5'},
        <String, String>{'limit': ''},
        <String, String>{'backward': 'yes'},
        <String, String>{'backward': '1'},
        <String, String>{'backward': ''},
      ];
      for (final params in invalidQueries) {
        final res = await query(params);
        expectErrorEnvelope(
          res,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        expect(res.body, isNot(contains('bogus')));
      }
      final unknownKey = await query(<String, String>{
        'foo': 'bar',
        'sort': 'title',
      });
      expect(unknownKey.statusCode, 200, reason: unknownKey.body);

      final badCursor = await query(<String, String>{'cursor': 'not-a-cursor'});
      expectErrorEnvelope(
        badCursor,
        status: 400,
        code: ApiErrorCodes.invalidCursor,
      );
      expect(badCursor.body, isNot(contains('not-a-cursor')));
      expect(badCursor.body, isNot(contains(h.rootDir.path)));

      final first = await query(<String, String>{'limit': '2'});
      final validCursor = TrackPageDto.fromJson(first.json).nextCursor!;
      final tampered = await query(<String, String>{
        'limit': '2',
        'cursor': _tamperLastChar(validCursor),
      });
      expectErrorEnvelope(
        tampered,
        status: 400,
        code: ApiErrorCodes.invalidCursor,
      );
      final mismatched = await query(<String, String>{
        'limit': '2',
        'cursor': validCursor,
        'sort': 'title',
      });
      expectErrorEnvelope(
        mismatched,
        status: 400,
        code: ApiErrorCodes.invalidCursor,
      );
      final other = await startLibraryHttpHarness();
      final otherToken = await other.pairAndGetToken();
      final otherPage = await other.fetch(
        'GET',
        other.uri(_tracksPath, <String, String>{'limit': '2'}),
        headers: other.bearer(otherToken),
      );
      final foreignCursor = TrackPageDto.fromJson(otherPage.json).nextCursor!;
      final foreign = await query(<String, String>{
        'limit': '2',
        'cursor': foreignCursor,
      });
      expectErrorEnvelope(
        foreign,
        status: 400,
        code: ApiErrorCodes.invalidCursor,
      );
    });

    test('searches normalized text with stable total and paging', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      Future<HttpResult> query(Map<String, String> params) =>
          h.fetch('GET', h.uri(_tracksPath, params), headers: h.bearer(token));
      final albumOne = await query(<String, String>{'search': 'Album One'});
      final albumOnePage = TrackPageDto.fromJson(albumOne.json);
      expect(albumOnePage.total, 3);
      expect(_pageIds(albumOne), <String>[
        h.trackId('01_alpha.mp3'),
        h.trackId('02_beta.flac'),
        h.trackId('06_zeta.mp3'),
      ]);
      expect(_pageIds(albumOne), await _storePageIds(h, search: 'Album One'));
      final normalized = await query(<String, String>{
        'search': ' album   one ',
      });
      expect(_pageIds(normalized), _pageIds(albumOne));
      final artistA = await query(<String, String>{'search': 'ARTIST A'});
      expect(TrackPageDto.fromJson(artistA.json).total, 3);
      expect(_pageIds(artistA), await _storePageIds(h, search: 'ARTIST A'));
      final none = await query(<String, String>{'search': 'no-such-track-xyz'});
      final nonePage = TrackPageDto.fromJson(none.json);
      expect(nonePage.total, 0);
      expect(nonePage.tracks, isEmpty);
      expect(nonePage.nextCursor, isNull);
      expect(nonePage.previousCursor, isNull);

      final first = await query(<String, String>{
        'search': 'Album One',
        'limit': '2',
      });
      final firstPage = TrackPageDto.fromJson(first.json);
      expect(firstPage.total, 3);
      expect(firstPage.tracks, hasLength(2));
      final second = await query(<String, String>{
        'search': 'Album One',
        'limit': '2',
        'cursor': firstPage.nextCursor!,
      });
      final secondPage = TrackPageDto.fromJson(second.json);
      expect(secondPage.total, 3);
      expect(secondPage.tracks, hasLength(1));
      expect(secondPage.nextCursor, isNull);
      expect(_pageIds(second), <String>[h.trackId('06_zeta.mp3')]);
    });

    test('supports every sort field and direction through the store', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      final cases = <(String, TrackSortField, String, SortDirection)>[
        ('custom', TrackSortField.custom, 'asc', SortDirection.asc),
        ('custom', TrackSortField.custom, 'desc', SortDirection.asc),
        ('title', TrackSortField.title, 'asc', SortDirection.asc),
        ('title', TrackSortField.title, 'desc', SortDirection.desc),
        ('artist', TrackSortField.artist, 'asc', SortDirection.asc),
        ('artist', TrackSortField.artist, 'desc', SortDirection.desc),
        ('album', TrackSortField.album, 'asc', SortDirection.asc),
        ('album', TrackSortField.album, 'desc', SortDirection.desc),
        ('year', TrackSortField.year, 'asc', SortDirection.asc),
        ('year', TrackSortField.year, 'desc', SortDirection.desc),
        ('duration', TrackSortField.duration, 'asc', SortDirection.asc),
        ('duration', TrackSortField.duration, 'desc', SortDirection.desc),
        (
          'recentlyAdded',
          TrackSortField.recentlyAdded,
          'desc',
          SortDirection.desc,
        ),
      ];
      for (final item in cases) {
        final res = await h.fetch(
          'GET',
          h.uri(_tracksPath, <String, String>{
            'sort': item.$1,
            'direction': item.$3,
            'limit': '200',
          }),
          headers: h.bearer(token),
        );
        expect(res.statusCode, 200, reason: '${item.$1} ${item.$3}');
        final expected = await _storePageIds(
          h,
          field: item.$2,
          direction: item.$4,
        );
        expect(_pageIds(res), expected, reason: '${item.$1} ${item.$3}');
      }
      final titleAsc = await h.fetch(
        'GET',
        h.uri(_tracksPath, <String, String>{
          'sort': 'title',
          'direction': 'asc',
        }),
        headers: h.bearer(token),
      );
      expect(_pageIds(titleAsc), <String>[
        h.trackId('01_alpha.mp3'),
        h.trackId('02_beta.flac'),
        h.trackId('04_delta.ape'),
        h.trackId('05_epsilon.opus'),
        h.trackId('07_eta.flac'),
        h.trackId('03_gamma.wav'),
        h.trackId('08_upper.MP3'),
        h.trackId('06_zeta.mp3'),
      ]);
      final yearAsc = await h.fetch(
        'GET',
        h.uri(_tracksPath, <String, String>{
          'sort': 'year',
          'direction': 'asc',
        }),
        headers: h.bearer(token),
      );
      expect(_pageIds(yearAsc).last, h.trackId('04_delta.ape'));
    });

    test('locates a track and ignores cursor/backward for locate', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      Future<HttpResult> query(Map<String, String> params) =>
          h.fetch('GET', h.uri(_tracksPath, params), headers: h.bearer(token));
      final target = h.trackId('04_delta.ape');
      final res = await query(<String, String>{'locate': target, 'limit': '3'});
      expect(res.statusCode, 200, reason: res.body);
      final page = TrackPageDto.fromJson(res.json);
      final expected = await h.store.locateTrack(
        trackId: target,
        query: const TrackQuery(),
        limit: 3,
      );
      expect(page.total, 8);
      expect(page.anchorIndex, expected.anchorIndex);
      expect(page.anchorIndex, isNotNull);
      expect(page.tracks[page.anchorIndex!].trackId, target);
      expect(page.tracks.map((track) => track.trackId).toList(), <String>[
        for (final track in expected.tracks) track.id,
      ]);
      expect(page.previousCursor, expected.previousCursor);
      expect(page.nextCursor, expected.nextCursor);

      final ignored = await query(<String, String>{
        'locate': target,
        'limit': '3',
        'cursor': 'garbage-cursor',
        'backward': 'not-a-bool',
      });
      expect(ignored.statusCode, 200, reason: ignored.body);
      final ignoredPage = TrackPageDto.fromJson(ignored.json);
      expect(ignoredPage.anchorIndex, page.anchorIndex);
      expect(
        ignoredPage.tracks.map((track) => track.trackId).toList(),
        page.tracks.map((track) => track.trackId).toList(),
      );

      final unknown = await query(<String, String>{
        'locate': '00000000-0000-4000-8000-000000000000',
      });
      final unknownPage = TrackPageDto.fromJson(unknown.json);
      expect(unknownPage.total, 8);
      expect(unknownPage.tracks, isEmpty);
      expect(unknownPage.anchorIndex, isNull);
      expect(unknownPage.nextCursor, isNull);
      expect(unknownPage.previousCursor, isNull);

      final excluded = await query(<String, String>{
        'locate': h.trackId('01_alpha.mp3'),
        'search': 'Album Two',
      });
      final excludedPage = TrackPageDto.fromJson(excluded.json);
      expect(excludedPage.total, 2);
      expect(excludedPage.tracks, isEmpty);
      expect(excludedPage.anchorIndex, isNull);
    });

    test('wrong methods return 405 with Allow and unknown paths 404', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      final id = h.trackId('01_alpha.mp3');
      final cases = <(String, Uri, String)>[
        ('POST', h.uri(_tracksPath), 'GET'),
        ('PUT', h.uri(_tracksPath), 'GET'),
        ('HEAD', h.uri(_tracksPath), 'GET'),
        ('POST', h.uri('$_tracksPath/$id'), 'GET'),
        ('DELETE', h.uri('$_tracksPath/$id'), 'GET'),
        ('HEAD', h.uri('$_tracksPath/$id'), 'GET'),
        ('POST', h.uri('$_tracksPath/$id/cover'), 'GET'),
        ('HEAD', h.uri('$_tracksPath/$id/cover'), 'GET'),
        ('POST', h.uri(_albumsPath), 'GET'),
        ('HEAD', h.uri(_albumsPath), 'GET'),
      ];
      for (final item in cases) {
        final res = await h.fetch(
          item.$1,
          item.$2,
          headers: h.bearer(token),
          body: item.$1 == 'POST' ? '{}' : null,
        );
        expect(res.statusCode, 405, reason: '${item.$1} ${item.$2}');
        expect(res.header('allow'), item.$3);
        if (item.$1 != 'HEAD') {
          expectErrorEnvelope(
            res,
            status: 405,
            code: ApiErrorCodes.methodNotAllowed,
          );
        }
      }
      final unknown = await h.fetch(
        'GET',
        h.uri('/api/library/unknown'),
        headers: h.bearer(token),
      );
      expectErrorEnvelope(unknown, status: 404, code: ApiErrorCodes.notFound);
    });
  });

  group('track detail and albums', () {
    test('returns one track and keeps missing rows visible', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      final id = h.trackId('01_alpha.mp3');
      final res = await h.fetch(
        'GET',
        h.uri('$_tracksPath/$id'),
        headers: h.bearer(token),
      );
      expect(res.statusCode, 200, reason: res.body);
      expect(res.header('content-type'), contains('application/json'));
      final track = TrackDto.fromJson(res.json);
      expect(track.trackId, id);
      expect(track.title, 'Alpha');
      expect(track.artist, 'Artist A');
      expect(track.album, 'Album One');
      expect(track.year, 2020);
      expect(track.durationMs, 1000);
      expect(track.coverSha256, sha256.convert(h.pngCover).toString());
      expect(track.isMissing, isFalse);
      expect(res.body, isNot(contains(h.rootDir.path)));
      expect(res.body, isNot(contains('01_alpha.mp3')));

      final unknown = await h.fetch(
        'GET',
        h.uri('$_tracksPath/00000000-0000-4000-8000-000000000000'),
        headers: h.bearer(token),
      );
      expectErrorEnvelope(
        unknown,
        status: 404,
        code: ApiErrorCodes.trackNotFound,
      );
      final post = await h.fetch(
        'POST',
        h.uri('$_tracksPath/$id'),
        headers: h.bearer(token),
        body: '{}',
      );
      expectErrorEnvelope(
        post,
        status: 405,
        code: ApiErrorCodes.methodNotAllowed,
      );
      expect(post.header('allow'), 'GET');

      final missingId = h.trackId('04_delta.ape');
      File(p.join(h.rootDir.path, '04_delta.ape')).deleteSync();
      final reader = FakeMetadataReader(h.rootDir, metadata: h.metadata);
      final summary = await h.store.rescanRoot(h.root.id, reader.call);
      expect(summary.missing, 1);
      final missing = await h.fetch(
        'GET',
        h.uri('$_tracksPath/$missingId'),
        headers: h.bearer(token),
      );
      expect(missing.statusCode, 200, reason: missing.body);
      final missingTrack = TrackDto.fromJson(missing.json);
      expect(missingTrack.isMissing, isTrue);
      expect(missingTrack.title, 'Delta');
      final page = await h.fetch(
        'GET',
        h.uri(_tracksPath, <String, String>{'limit': '200'}),
        headers: h.bearer(token),
      );
      final pageDto = TrackPageDto.fromJson(page.json);
      expect(pageDto.total, 8);
      expect(
        pageDto.tracks.where((track) => track.isMissing).map((t) => t.trackId),
        <String>[missingId],
      );
      final stream = await h.fetch(
        'GET',
        h.uri('${ApiPaths.streamPrefix}$missingId'),
        headers: h.bearer(token),
      );
      expectErrorEnvelope(
        stream,
        status: 404,
        code: ApiErrorCodes.trackNotFound,
      );
    });

    test('lists albums with the store grouping and cover metadata', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      final res = await h.fetch(
        'GET',
        h.uri(_albumsPath),
        headers: h.bearer(token),
      );
      expect(res.statusCode, 200, reason: res.body);
      final map = res.json! as Map<String, dynamic>;
      expect(map.keys.toSet(), <String>{'albums'});
      final rawAlbums = (map['albums']! as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final albums = rawAlbums.map(AlbumDto.fromJson).toList();
      final expected = await h.store.listAlbums();
      expect(albums, hasLength(expected.length));
      expect(albums, hasLength(6));
      for (var i = 0; i < expected.length; i++) {
        expect(albums[i].album, expected[i].album);
        expect(albums[i].albumArtist, expected[i].albumArtist);
        expect(albums[i].trackCount, expected[i].trackCount);
        expect(albums[i].year, expected[i].year);
        expect(albums[i].coverSha256, expected[i].coverSha256);
        expect(albums[i].coverMime, expected[i].coverMime);
      }
      final albumOne = albums.firstWhere((a) => a.album == 'Album One');
      expect(albumOne.albumArtist, 'Band A');
      expect(albumOne.trackCount, 3);
      expect(albumOne.year, 2020);
      expect(albumOne.coverSha256, sha256.convert(h.pngCover).toString());
      expect(albumOne.coverMime, 'image/png');
      final albumTwoA = albums.firstWhere(
        (a) => a.album == 'Album Two' && a.albumArtist == 'Band A',
      );
      expect(albumTwoA.trackCount, 1);
      expect(albumTwoA.year, 2019);
      expect(albumTwoA.coverSha256, isNull);
      final albumTwoB = albums.firstWhere(
        (a) => a.album == 'Album Two' && a.albumArtist == 'Band B',
      );
      final jpeg = h.metadata['05_epsilon.opus']!.coverBytes!;
      expect(albumTwoB.trackCount, 1);
      expect(albumTwoB.year, 2022);
      expect(albumTwoB.coverSha256, sha256.convert(jpeg).toString());
      expect(albumTwoB.coverMime, 'image/jpeg');
      final untagged = albums.firstWhere((a) => a.album == null);
      expect(untagged.albumArtist, isNull);
      expect(untagged.trackCount, 1);
      expect(res.body, isNot(contains(h.rootDir.path)));
      expect(res.body, isNot(contains('Album One/Band A')));

      final post = await h.fetch(
        'POST',
        h.uri(_albumsPath),
        headers: h.bearer(token),
        body: '{}',
      );
      expectErrorEnvelope(
        post,
        status: 405,
        code: ApiErrorCodes.methodNotAllowed,
      );
      expect(post.header('allow'), 'GET');
      final delete = await h.fetch(
        'DELETE',
        h.uri('$_tracksPath/${h.trackId('01_alpha.mp3')}'),
        headers: h.bearer(token),
      );
      expectErrorEnvelope(
        delete,
        status: 405,
        code: ApiErrorCodes.methodNotAllowed,
      );
      expect(delete.header('allow'), 'GET');
    });
  });

  group('covers', () {
    test('serves original and variants with strong ETag and 304', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      final id = h.trackId('01_alpha.mp3');
      Future<HttpResult> cover([Map<String, String>? query]) => h.fetch(
        'GET',
        h.uri('$_tracksPath/$id/cover', query),
        headers: h.bearer(token),
      );
      final original = await cover();
      expect(original.statusCode, 200);
      expect(original.header('content-type'), 'image/png');
      expect(original.bodyBytes, orderedEquals(h.pngCover));
      expect(original.header('cache-control'), 'private, no-cache');
      expect(original.header('content-length'), '${h.pngCover.length}');
      final etag = original.header('etag')!;
      expect(etag, startsWith('"'));
      expect(etag, endsWith('"'));
      expect(etag, isNot(startsWith('W/')));
      expect(etag, contains(sha256.convert(h.pngCover).toString()));
      expect(
        latin1.decode(original.bodyBytes),
        isNot(contains(h.rootDir.path)),
      );

      final variant = await cover(<String, String>{'size': '128'});
      expect(variant.statusCode, 200);
      expect(variant.header('content-type'), 'image/jpeg');
      expect(variant.header('cache-control'), 'private, no-cache');
      final variantEtag = variant.header('etag')!;
      expect(variantEtag, isNot(etag));
      expect(variantEtag, contains('-128"'));
      expect(variant.bodyBytes, isNot(orderedEquals(h.pngCover)));
      expect(variant.bodyBytes.length, greaterThan(0));
      for (final size in <String>['256', '512']) {
        final res = await cover(<String, String>{'size': size});
        expect(res.statusCode, 200, reason: size);
        expect(res.header('content-type'), 'image/jpeg', reason: size);
        expect(res.header('etag'), contains('-$size"'));
      }

      for (final header in <String>[etag, 'W/$etag', '"other", $etag', '*']) {
        final res = await h.fetch(
          'GET',
          h.uri('$_tracksPath/$id/cover'),
          headers: <String, String>{
            ...h.bearer(token),
            'if-none-match': header,
          },
        );
        expect(res.statusCode, 304, reason: header);
        expect(res.bodyBytes, isEmpty);
        expect(res.header('etag'), etag);
        expect(res.header('cache-control'), 'private, no-cache');
      }
      final nonMatch = await h.fetch(
        'GET',
        h.uri('$_tracksPath/$id/cover'),
        headers: <String, String>{
          ...h.bearer(token),
          'if-none-match': '"something-else"',
        },
      );
      expect(nonMatch.statusCode, 200);
      expect(nonMatch.bodyBytes, orderedEquals(h.pngCover));
    });

    test('validates size and returns safe 404s for missing covers', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      final id = h.trackId('01_alpha.mp3');
      Future<HttpResult> cover(String trackId, [Map<String, String>? query]) =>
          h.fetch(
            'GET',
            h.uri('$_tracksPath/$trackId/cover', query),
            headers: h.bearer(token),
          );
      for (final size in <String>['384', 'abc', '', '0', '0128']) {
        final res = await cover(id, <String, String>{'size': size});
        expectErrorEnvelope(
          res,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
      }
      final noCover = await cover(h.trackId('02_beta.flac'));
      expectErrorEnvelope(noCover, status: 404, code: ApiErrorCodes.notFound);
      expect(noCover.body, isNot(contains(h.rootDir.path)));
      final unknown = await cover('00000000-0000-4000-8000-000000000000');
      expectErrorEnvelope(unknown, status: 404, code: ApiErrorCodes.notFound);
      final post = await h.fetch(
        'POST',
        h.uri('$_tracksPath/$id/cover'),
        headers: h.bearer(token),
        body: '{}',
      );
      expectErrorEnvelope(
        post,
        status: 405,
        code: ApiErrorCodes.methodNotAllowed,
      );
      expect(post.header('allow'), 'GET');
      final head = await h.fetch(
        'HEAD',
        h.uri('$_tracksPath/$id/cover'),
        headers: h.bearer(token),
      );
      expect(head.statusCode, 405);
      expect(head.header('allow'), 'GET');

      final track = (await h.store.getTrack(id))!;
      final originalPath = h.store.coverFilePath(track)!;
      final variantPaths = <String>[
        for (final size in <int>[128, 256, 512])
          h.store.coverFilePath(track, size: size)!,
      ];
      expect(variantPaths.toSet(), hasLength(3));
      expect(variantPaths.contains(originalPath), isFalse);
      File(originalPath).deleteSync();
      final deletedOriginal = await cover(id);
      expectErrorEnvelope(
        deletedOriginal,
        status: 404,
        code: ApiErrorCodes.notFound,
      );
      expect(
        (await cover(id, <String, String>{'size': '128'})).statusCode,
        200,
      );
      for (final path in variantPaths) {
        if (File(path).existsSync()) File(path).deleteSync();
      }
      final deletedAll = await cover(id, <String, String>{'size': '128'});
      expectErrorEnvelope(
        deletedAll,
        status: 404,
        code: ApiErrorCodes.notFound,
      );
      expect(deletedAll.body, isNot(contains(h.rootDir.path)));
    });

    test(
      'serves jpeg originals and falls back to the original when no variant exists',
      () async {
        final h = await startLibraryHttpHarness();
        final token = await h.pairAndGetToken();
        final id = h.trackId('05_epsilon.opus');
        final jpeg = h.metadata['05_epsilon.opus']!.coverBytes!;
        Future<HttpResult> cover([Map<String, String>? query]) => h.fetch(
          'GET',
          h.uri('$_tracksPath/$id/cover', query),
          headers: h.bearer(token),
        );
        final original = await cover();
        expect(original.statusCode, 200);
        expect(original.header('content-type'), 'image/jpeg');
        expect(original.bodyBytes, orderedEquals(jpeg));
        final etag = original.header('etag')!;
        expect(etag, contains(sha256.convert(jpeg).toString()));
        final fallback = await cover(<String, String>{'size': '128'});
        expect(fallback.statusCode, 200);
        expect(fallback.header('content-type'), 'image/jpeg');
        expect(fallback.bodyBytes, orderedEquals(jpeg));
        expect(fallback.header('etag'), isNot(etag));
        expect(fallback.header('etag'), contains('-128"'));
      },
    );
  });

  group('production stream', () {
    test('serves all five allowed formats with mapped content types', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      final cases = <String, String>{
        '01_alpha.mp3': 'audio/mpeg',
        '02_beta.flac': 'audio/flac',
        '03_gamma.wav': 'audio/wav',
        '04_delta.ape': 'audio/x-ape',
        '05_epsilon.opus': 'audio/ogg',
        '08_upper.MP3': 'audio/mpeg',
      };
      for (final entry in cases.entries) {
        final id = h.trackId(entry.key);
        final bytes = h.audioBytes[entry.key]!;
        final res = await h.fetch(
          'GET',
          h.uri('${ApiPaths.streamPrefix}$id'),
          headers: h.bearer(token),
        );
        expect(res.statusCode, 200, reason: entry.key);
        expect(res.header('content-type'), entry.value, reason: entry.key);
        expect(res.header('accept-ranges'), 'bytes');
        expect(res.header('content-length'), '${bytes.length}');
        final etag = res.header('etag')!;
        expect(etag, startsWith('"'));
        expect(etag, endsWith('"'));
        expect(etag, isNot(startsWith('W/')));
        expect(res.bodyBytes, orderedEquals(bytes), reason: entry.key);
        final decodedAudio = latin1.decode(res.bodyBytes);
        expect(decodedAudio, isNot(contains(h.rootDir.path)));
        expect(decodedAudio, isNot(contains(entry.key)));
      }
    });

    test('supports single ranges, HEAD and 416 with Content-Range', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      final id = h.trackId('01_alpha.mp3');
      final bytes = h.audioBytes['01_alpha.mp3']!;
      final size = bytes.length;
      expect(size, 257);
      final url = h.uri('${ApiPaths.streamPrefix}$id');
      Future<HttpResult> get([Map<String, String>? headers]) => h.fetch(
        'GET',
        url,
        headers: <String, String>{...h.bearer(token), ...?headers},
      );
      final full = await get();
      final fullEtag = full.header('etag')!;

      final closed = await get(<String, String>{'range': 'bytes=0-15'});
      expect(closed.statusCode, 206);
      expect(closed.header('content-type'), 'audio/mpeg');
      expect(closed.header('content-length'), '16');
      expect(closed.header('content-range'), 'bytes 0-15/257');
      expect(closed.header('accept-ranges'), 'bytes');
      expect(closed.header('etag'), fullEtag);
      expect(closed.bodyBytes, orderedEquals(bytes.sublist(0, 16)));

      final suffix = await get(<String, String>{'range': 'bytes=-10'});
      expect(suffix.statusCode, 206);
      expect(suffix.header('content-range'), 'bytes 247-256/257');
      expect(suffix.header('content-length'), '10');
      expect(suffix.bodyBytes, orderedEquals(bytes.sublist(247)));

      final open = await get(<String, String>{'range': 'bytes=250-'});
      expect(open.statusCode, 206);
      expect(open.header('content-range'), 'bytes 250-256/257');
      expect(open.bodyBytes, orderedEquals(bytes.sublist(250)));

      final clamped = await get(<String, String>{'range': 'bytes=250-999'});
      expect(clamped.statusCode, 206);
      expect(clamped.header('content-range'), 'bytes 250-256/257');
      expect(clamped.header('content-length'), '7');
      expect(clamped.bodyBytes, orderedEquals(bytes.sublist(250)));

      for (final range in <String>[
        'bytes=257-',
        'bytes=999-1000',
        'bytes=abc',
        'bytes=0-1,3-4',
        'bytes=5-2',
        'bytes=-0',
        'items=0-1',
      ]) {
        final res = await get(<String, String>{'range': range});
        expectErrorEnvelope(
          res,
          status: 416,
          code: ApiErrorCodes.rangeNotSatisfiable,
        );
        expect(res.header('content-range'), 'bytes */257', reason: range);
        expect(res.header('accept-ranges'), 'bytes', reason: range);
        expect(res.body, isNot(contains(h.rootDir.path)));
      }

      final head = await h.fetch('HEAD', url, headers: h.bearer(token));
      expect(head.statusCode, 200);
      expect(head.header('content-type'), 'audio/mpeg');
      expect(head.header('content-length'), '257');
      expect(head.header('etag'), fullEtag);
      expect(head.header('accept-ranges'), 'bytes');
      expect(head.bodyBytes, isEmpty);
      final headRange = await h.fetch(
        'HEAD',
        url,
        headers: <String, String>{...h.bearer(token), 'range': 'bytes=0-15'},
      );
      expect(headRange.statusCode, 206);
      expect(headRange.header('content-range'), 'bytes 0-15/257');
      expect(headRange.header('content-length'), '16');
      expect(headRange.header('etag'), fullEtag);
      expect(headRange.bodyBytes, isEmpty);
    });

    test('rejects stored paths that escape the registered root', () async {
      final h = await startLibraryHttpHarness(inMemory: false);
      final token = await h.pairAndGetToken();
      final id = h.trackId('01_alpha.mp3');
      // A file that exists outside the registered root: if the resolver
      // were bypassed this content would be served.
      final outside = File(p.join(h.tempDir.path, 'escaped.mp3'))
        ..writeAsBytesSync(List<int>.generate(91, (i) => i));
      expect(outside.existsSync(), isTrue);
      final url = h.uri('${ApiPaths.streamPrefix}$id');
      final db = sqlite3.open(h.databasePath!);
      try {
        for (final stored in <String>[
          '../escaped.mp3',
          'nested/../../escaped.mp3',
          '/escaped.mp3',
          r'..\escaped.mp3',
          'C:/escaped.mp3',
          './escaped.mp3',
        ]) {
          db.execute('UPDATE tracks SET relative_path = ? WHERE id = ?', [
            stored,
            id,
          ]);
          final res = await h.fetch('GET', url, headers: h.bearer(token));
          expectErrorEnvelope(
            res,
            status: 404,
            code: ApiErrorCodes.trackNotFound,
          );
          expect(res.body, isNot(contains(h.tempDir.path)), reason: stored);
          expect(res.body, isNot(contains('escaped')), reason: stored);
          expect(res.bodyBytes.length, lessThan(4096), reason: stored);
          final head = await h.fetch('HEAD', url, headers: h.bearer(token));
          expect(head.statusCode, 404, reason: 'HEAD $stored');
          expect(head.bodyBytes, isEmpty, reason: 'HEAD $stored');
        }
      } finally {
        db.dispose();
      }
      // The in-memory fixture itself was never modified; the malicious
      // values existed only in the database rows.
      expect(outside.readAsBytesSync().length, 91);
    });

    test('HEAD releases handles; missing files and roots are 404', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      final id = h.trackId('08_upper.MP3');
      final url = h.uri('${ApiPaths.streamPrefix}$id');
      for (var i = 0; i < 30; i++) {
        final res = await h.fetch(
          'HEAD',
          url,
          headers: <String, String>{
            ...h.bearer(token),
            if (i.isOdd) 'range': 'bytes=0-9',
          },
        );
        expect(res.statusCode, i.isOdd ? 206 : 200, reason: 'HEAD $i');
        expect(res.bodyBytes, isEmpty);
      }
      File(p.join(h.rootDir.path, '08_upper.MP3')).deleteSync();
      final afterDelete = await h.fetch('GET', url, headers: h.bearer(token));
      expectErrorEnvelope(
        afterDelete,
        status: 404,
        code: ApiErrorCodes.trackNotFound,
      );
      expect(afterDelete.body, isNot(contains(h.rootDir.path)));

      final missingId = h.trackId('04_delta.ape');
      File(p.join(h.rootDir.path, '04_delta.ape')).deleteSync();
      final missing = await h.fetch(
        'GET',
        h.uri('${ApiPaths.streamPrefix}$missingId'),
        headers: h.bearer(token),
      );
      expectErrorEnvelope(
        missing,
        status: 404,
        code: ApiErrorCodes.trackNotFound,
      );
      expect(missing.body, isNot(contains('04_delta')));
      expect(missing.body, isNot(contains(h.rootDir.path)));

      h.rootDir.deleteSync(recursive: true);
      final rootGone = await h.fetch(
        'GET',
        h.uri('${ApiPaths.streamPrefix}${h.trackId('01_alpha.mp3')}'),
        headers: h.bearer(token),
      );
      expectErrorEnvelope(
        rootGone,
        status: 404,
        code: ApiErrorCodes.trackNotFound,
      );
      expect(rootGone.body, isNot(contains(h.rootDir.path)));
      final detail = await h.fetch(
        'GET',
        h.uri('$_tracksPath/${h.trackId('01_alpha.mp3')}'),
        headers: h.bearer(token),
      );
      expect(detail.statusCode, 200);
    });

    test(
      'unsupported ogg extension is 404 even when the file exists',
      () async {
        final h = await startLibraryHttpHarness(inMemory: false);
        final token = await h.pairAndGetToken();
        final id = h.trackId('04_delta.ape');
        final db = sqlite3.open(h.databasePath!);
        try {
          db.execute(
            'UPDATE tracks SET relative_path = ?, file_name = ? WHERE id = ?',
            <Object?>['09_unsupported.ogg', '09_unsupported.ogg', id],
          );
        } finally {
          db.dispose();
        }
        File(
          p.join(h.rootDir.path, '09_unsupported.ogg'),
        ).writeAsBytesSync(syntheticBytes(48, seed: 99), flush: true);
        final res = await h.fetch(
          'GET',
          h.uri('${ApiPaths.streamPrefix}$id'),
          headers: h.bearer(token),
        );
        expectErrorEnvelope(
          res,
          status: 404,
          code: ApiErrorCodes.trackNotFound,
        );
        final detail = await h.fetch(
          'GET',
          h.uri('$_tracksPath/$id'),
          headers: h.bearer(token),
        );
        expect(detail.statusCode, 200, reason: detail.body);
        expect(TrackDto.fromJson(detail.json).title, 'Delta');
      },
    );

    test('wrong methods return 405 with Allow GET, HEAD', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      final url = h.uri('${ApiPaths.streamPrefix}${h.trackId('01_alpha.mp3')}');
      for (final method in <String>[
        'POST',
        'PUT',
        'DELETE',
        'PATCH',
        'OPTIONS',
      ]) {
        final res = await h.fetch(
          method,
          url,
          headers: h.bearer(token),
          body: method == 'DELETE' || method == 'OPTIONS' ? null : '{}',
        );
        expect(res.statusCode, 405, reason: method);
        expect(res.header('allow'), 'GET, HEAD', reason: method);
        expectErrorEnvelope(
          res,
          status: 405,
          code: ApiErrorCodes.methodNotAllowed,
        );
      }
    });
  });

  group('pairing sessions and PIN rotation', () {
    test(
      'lists, revokes and rotates without disturbing other sessions',
      () async {
        final h = await startLibraryHttpHarness();
        final initial = h.server.pairingSnapshot;
        expect(initial.pinConsumed, isFalse);
        expect(initial.sessions, isEmpty);
        expect(initial.lockedUntil, isNull);
        expect(
          initial.pinExpiresAt,
          h.clock.now.add(const Duration(seconds: 300)),
        );
        final token = await h.pairAndGetToken();
        final afterPair = h.server.pairingSnapshot;
        expect(afterPair.pinConsumed, isTrue);
        expect(afterPair.sessions, hasLength(1));
        final session = afterPair.sessions.single;
        expect(session.id, matches(RegExp(r'^s[0-9]+$')));
        expect(session.id, isNot(token));
        expect(
          session.id,
          isNot(sha256.convert(utf8.encode(token)).toString()),
        );
        expect(session.deviceName, testDeviceName);
        expect(session.issuedAt, h.clock.now);
        final snapshotJson = jsonEncode(afterPair.toJson());
        expect(snapshotJson, isNot(contains(token)));
        expect(snapshotJson, isNot(contains(testPin)));
        expect(snapshotJson, contains(session.id));

        final ok = await h.fetch(
          'GET',
          h.uri(_tracksPath),
          headers: h.bearer(token),
        );
        expect(ok.statusCode, 200);
        expect(h.server.revokePairedSession('s999'), isFalse);
        expect(h.server.revokePairedSession(session.id), isTrue);
        expect(h.server.revokePairedSession(session.id), isFalse);
        expect(h.server.pairingSnapshot.sessions, isEmpty);
        for (final url in <Uri>[
          h.uri(_tracksPath),
          h.uri('${ApiPaths.streamPrefix}${h.trackId('01_alpha.mp3')}'),
          h.uri(ApiPaths.playlists),
        ]) {
          final revoked = await h.fetch('GET', url, headers: h.bearer(token));
          expectErrorEnvelope(
            revoked,
            status: 401,
            code: ApiErrorCodes.unauthorized,
          );
        }

        final reused = await h.pair();
        expectErrorEnvelope(
          reused,
          status: 401,
          code: ApiErrorCodes.pinAlreadyUsed,
        );
        final beforeRotate = h.clock.now;
        h.server.rotatePairingPin('654321');
        final rotated = h.server.pairingSnapshot;
        expect(rotated.pinConsumed, isFalse);
        expect(rotated.sessions, isEmpty);
        expect(rotated.lockedUntil, isNull);
        expect(
          rotated.pinExpiresAt,
          beforeRotate.add(const Duration(seconds: 300)),
        );
        expect(() => h.server.rotatePairingPin(''), throwsArgumentError);
        final oldPin = await h.pair(pin: testPin);
        expectErrorEnvelope(
          oldPin,
          status: 401,
          code: ApiErrorCodes.pinInvalid,
        );
        final newPair = await h.pair(pin: '654321');
        expect(newPair.statusCode, 201, reason: newPair.body);
        final newToken = PairResponse.fromJson(newPair.json).token;
        final sessions = h.server.pairingSnapshot.sessions;
        expect(sessions, hasLength(1));
        expect(sessions.single.id, 's2');
        final oldToken = await h.fetch(
          'GET',
          h.uri(_tracksPath),
          headers: h.bearer(token),
        );
        expectErrorEnvelope(
          oldToken,
          status: 401,
          code: ApiErrorCodes.unauthorized,
        );
        final newAccess = await h.fetch(
          'GET',
          h.uri(_tracksPath),
          headers: h.bearer(newToken),
        );
        expect(newAccess.statusCode, 200);
        expect(h.server.revokeAllPairedSessions(), 1);
        expect(h.server.revokeAllPairedSessions(), 0);
        expect(h.server.pairingSnapshot.sessions, isEmpty);
        final allRevoked = await h.fetch(
          'GET',
          h.uri(_tracksPath),
          headers: h.bearer(newToken),
        );
        expectErrorEnvelope(
          allRevoked,
          status: 401,
          code: ApiErrorCodes.unauthorized,
        );
      },
    );

    test('rotation clears lockout and restarts the PIN TTL', () async {
      final h = await startLibraryHttpHarness(
        pinTtlSeconds: 2,
        maxPinAttempts: 3,
        lockSeconds: 60,
      );
      for (var attempt = 0; attempt < 3; attempt++) {
        await h.pair(pin: wrongPin);
      }
      final locked = h.server.pairingSnapshot;
      expect(locked.lockedUntil, h.clock.now.add(const Duration(seconds: 60)));
      h.clock.advance(const Duration(seconds: 10));
      expect(h.server.pairingSnapshot.lockedUntil, locked.lockedUntil);
      h.server.rotatePairingPin('222333');
      final rotated = h.server.pairingSnapshot;
      expect(rotated.lockedUntil, isNull);
      expect(rotated.pinConsumed, isFalse);
      expect(rotated.pinExpiresAt, h.clock.now.add(const Duration(seconds: 2)));
      final paired = await h.pair(pin: '222333');
      expect(paired.statusCode, 201, reason: paired.body);

      final other = await startLibraryHttpHarness(pinTtlSeconds: 2);
      other.clock.advance(const Duration(seconds: 2));
      final expired = await other.pair();
      expectErrorEnvelope(expired, status: 401, code: ApiErrorCodes.pinExpired);
      other.server.rotatePairingPin('333444');
      expect(
        other.server.pairingSnapshot.pinExpiresAt,
        other.clock.now.add(const Duration(seconds: 2)),
      );
      final afterRotate = await other.pair(pin: '333444');
      expect(afterRotate.statusCode, 201, reason: afterRotate.body);
    });
  });

  group('request logging', () {
    test('logs only method, route template, status and elapsed time', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      const secret = 'query-secret-928374';
      const playlistName = 'Log-Secret-Name-55991';
      final id = h.trackId('01_alpha.mp3');
      final auth = h.bearer(token);
      await h.fetch(
        'GET',
        h.uri(_tracksPath, <String, String>{'limit': '2', 'search': secret}),
        headers: auth,
      );
      await h.fetch(
        'GET',
        h.uri('$_tracksPath/$id/cover', <String, String>{
          'size': '128',
          'secret': secret,
        }),
        headers: auth,
      );
      await h.fetch(
        'GET',
        h.uri('${ApiPaths.streamPrefix}$id', <String, String>{
          'secret': secret,
        }),
        headers: <String, String>{...auth, 'range': 'bytes=0-15'},
      );
      await h.fetch('GET', h.uri(_albumsPath), headers: auth);
      await h.fetch('GET', h.uri(ApiPaths.playlists), headers: auth);
      await h.fetch(
        'GET',
        h.uri('$_tracksPath/missing-$secret'),
        headers: auth,
      );
      final created = await h.fetch(
        'POST',
        h.uri(ApiPaths.playlists),
        headers: <String, String>{...auth, 'idempotency-key': 'log-key-0001'},
        body: jsonEncode(<String, Object?>{'name': playlistName}),
      );
      expect(created.statusCode, 201, reason: created.body);
      final playlistId = PlaylistDetailDto.fromJson(created.json).id;
      await h.fetch(
        'PATCH',
        h.uri('/api/playlists/$playlistId'),
        headers: <String, String>{
          ...auth,
          'idempotency-key': 'log-key-0002',
          'if-match': '"1"',
        },
        body: jsonEncode(<String, Object?>{
          'name': 'Log Updated Name',
          'description': '',
        }),
      );
      await h.fetch(
        'DELETE',
        h.uri('/api/playlists/$playlistId'),
        headers: <String, String>{...auth, 'if-match': '"2"'},
      );

      final requestLogs = h.logs.skip(1).toList();
      expect(requestLogs, hasLength(10));
      final templates = <String>{
        ApiPaths.pair,
        ApiPaths.libraryTracksTemplate,
        ApiPaths.libraryTrackTemplate,
        ApiPaths.libraryTrackCoverTemplate,
        ApiPaths.libraryAlbumsTemplate,
        ApiPaths.streamTemplate,
        ApiPaths.playlistsTemplate,
        ApiPaths.playlistTemplate,
      };
      for (final line in requestLogs) {
        final parts = line.split(' ');
        expect(parts, hasLength(4), reason: line);
        expect(parts[0], matches(RegExp(r'^[A-Z]{3,10}$')), reason: line);
        expect(templates, contains(parts[1]), reason: line);
        expect(parts[2], hasLength(3), reason: line);
        expect(int.tryParse(parts[2]), isNotNull, reason: line);
        expect(parts[3], endsWith('ms'), reason: line);
        expect(
          int.tryParse(parts[3].substring(0, parts[3].length - 2)),
          isNotNull,
          reason: line,
        );
      }
      final everything = h.logs.join('\n');
      expect(everything, isNot(contains(token)));
      expect(everything, isNot(contains(testPin)));
      expect(everything, isNot(contains(testDeviceName)));
      expect(everything, isNot(contains(secret)));
      expect(everything, isNot(contains(playlistName)));
      expect(everything, isNot(contains('Log Updated Name')));
      expect(everything, isNot(contains(id)));
      expect(everything, isNot(contains(playlistId)));
      expect(everything, isNot(contains('01_alpha')));
      expect(everything, isNot(contains(h.rootDir.path)));
      expect(everything.toLowerCase(), isNot(contains('authorization')));
      expect(everything.toLowerCase(), isNot(contains('bearer')));
      expect(
        RegExp(r'[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}').hasMatch(everything),
        isFalse,
      );
    });
  });
}
