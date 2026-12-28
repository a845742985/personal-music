import 'dart:convert';
import 'dart:io';

import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import 'support/harness.dart';
import 'support/library_http_harness.dart';
import 'support/sqlite_test_setup.dart';

const String _playlistsPath = '/api/playlists';

Map<String, String> _headers(
  LibraryHttpHarness h,
  String token, {
  String? idempotencyKey,
  String? ifMatch,
}) {
  final headers = h.bearer(token);
  if (idempotencyKey != null) headers['idempotency-key'] = idempotencyKey;
  if (ifMatch != null) headers['if-match'] = ifMatch;
  return headers;
}

/// 412 responses carry the uniform error envelope plus `current`.
void _expectPreconditionFailed(HttpResult result) {
  expect(result.statusCode, 412, reason: result.body);
  expect(result.header('content-type'), contains('application/json'));
  final map = result.json! as Map<String, dynamic>;
  expect(map.keys.toSet(), <String>{'error', 'current'});
  final envelope = ApiErrorEnvelope.fromJson(<String, Object?>{
    'error': map['error'],
  });
  expect(envelope.code, ApiErrorCodes.preconditionFailed);
  expect(envelope.message, isNotEmpty);
  expect(() => PlaylistDetailDto.fromJson(map['current']), returnsNormally);
}

Future<HttpResult> _create(
  LibraryHttpHarness h,
  String token,
  String key,
  Map<String, Object?> body,
) {
  return h.fetch(
    'POST',
    h.uri(_playlistsPath),
    headers: _headers(h, token, idempotencyKey: key),
    body: jsonEncode(body),
  );
}

Future<HttpResult> _getPlaylist(
  LibraryHttpHarness h,
  String token,
  String playlistId,
) {
  return h.fetch(
    'GET',
    h.uri('$_playlistsPath/$playlistId'),
    headers: h.bearer(token),
  );
}

Future<HttpResult> _listPlaylists(LibraryHttpHarness h, String token) {
  return h.fetch('GET', h.uri(_playlistsPath), headers: h.bearer(token));
}

Future<HttpResult> _patch(
  LibraryHttpHarness h,
  String token,
  String playlistId,
  String key,
  String ifMatch,
  Map<String, Object?> body,
) {
  return h.fetch(
    'PATCH',
    h.uri('$_playlistsPath/$playlistId'),
    headers: _headers(h, token, idempotencyKey: key, ifMatch: ifMatch),
    body: jsonEncode(body),
  );
}

Future<HttpResult> _delete(
  LibraryHttpHarness h,
  String token,
  String playlistId,
  String ifMatch,
) {
  return h.fetch(
    'DELETE',
    h.uri('$_playlistsPath/$playlistId'),
    headers: _headers(h, token, ifMatch: ifMatch),
  );
}

Future<HttpResult> _addItems(
  LibraryHttpHarness h,
  String token,
  String playlistId,
  String key,
  String ifMatch,
  Map<String, Object?> body,
) {
  return h.fetch(
    'POST',
    h.uri('$_playlistsPath/$playlistId/items'),
    headers: _headers(h, token, idempotencyKey: key, ifMatch: ifMatch),
    body: jsonEncode(body),
  );
}

Future<HttpResult> _removeItems(
  LibraryHttpHarness h,
  String token,
  String playlistId,
  String key,
  String ifMatch,
  Map<String, Object?> body,
) {
  return h.fetch(
    'POST',
    h.uri('$_playlistsPath/$playlistId/items/remove'),
    headers: _headers(h, token, idempotencyKey: key, ifMatch: ifMatch),
    body: jsonEncode(body),
  );
}

void main() {
  configureSqliteForTests();

  group('create, read and list', () {
    test(
      'creates, reads and lists playlists with ETags and DTO shape',
      () async {
        final h = await startLibraryHttpHarness();
        final token = await h.pairAndGetToken();
        final empty = await _listPlaylists(h, token);
        expect(empty.statusCode, 200, reason: empty.body);
        final emptyMap = empty.json! as Map<String, dynamic>;
        expect(emptyMap.keys.toSet(), <String>{'playlists'});
        expect(emptyMap['playlists'], isEmpty);

        final id1 = h.trackId('01_alpha.mp3');
        final id2 = h.trackId('02_beta.flac');
        final created = await _create(
          h,
          token,
          'create-key-0001',
          <String, Object?>{
            'name': '  Road Trip  ',
            'description': '  Summer  ',
            'trackIds': <String>[id1, id2, id1],
          },
        );
        expect(created.statusCode, 201, reason: created.body);
        expect(created.header('content-type'), contains('application/json'));
        expect(created.header('etag'), '"1"');
        final detail = PlaylistDetailDto.fromJson(created.json);
        expect(detail.id, matches(RegExp(r'^[0-9a-f-]{36}$')));
        expect(detail.name, 'Road Trip');
        expect(detail.description, 'Summer');
        expect(detail.version, 1);
        expect(detail.trackCount, 2);
        expect(detail.createdAt.isUtc, isTrue);
        expect(detail.updatedAt.isUtc, isTrue);
        expect(detail.items, hasLength(2));
        expect(detail.items[0].trackId, id1);
        expect(detail.items[0].position, 0);
        expect(detail.items[0].track?.title, 'Alpha');
        expect(detail.items[1].trackId, id2);
        expect(detail.items[1].position, 1);
        expect(detail.items[1].track?.title, 'Beta');
        final createdMap = created.json! as Map<String, dynamic>;
        expect(createdMap.keys.toSet(), <String>{
          'id',
          'name',
          'description',
          'version',
          'createdAt',
          'updatedAt',
          'trackCount',
          'items',
        });
        final itemMap =
            (createdMap['items']! as List<dynamic>).first
                as Map<String, dynamic>;
        expect(itemMap.keys.toSet(), <String>{'trackId', 'position', 'track'});
        expect(created.body, isNot(contains(h.rootDir.path)));
        expect(created.body, isNot(contains('01_alpha.mp3')));
        expect(created.body, isNot(contains('rootId')));

        final fetched = await _getPlaylist(h, token, detail.id);
        expect(fetched.statusCode, 200, reason: fetched.body);
        expect(fetched.header('etag'), '"1"');
        expect(fetched.body, created.body);

        final listed = await _listPlaylists(h, token);
        final listedMap = listed.json! as Map<String, dynamic>;
        expect(listedMap.keys.toSet(), <String>{'playlists'});
        final rawPlaylists = (listedMap['playlists']! as List<dynamic>)
            .cast<Map<String, dynamic>>();
        expect(rawPlaylists, hasLength(1));
        expect(rawPlaylists.single.keys.toSet(), <String>{
          'id',
          'name',
          'description',
          'version',
          'createdAt',
          'updatedAt',
          'trackCount',
        });
        final summary = PlaylistSummaryDto.fromJson(rawPlaylists.single);
        expect(summary.id, detail.id);
        expect(summary.name, 'Road Trip');
        expect(summary.description, 'Summer');
        expect(summary.version, 1);
        expect(summary.trackCount, 2);

        final second = await _create(
          h,
          token,
          'create-key-0002',
          <String, Object?>{'name': 'Second'},
        );
        expect(second.statusCode, 201, reason: second.body);
        expect(second.header('etag'), '"1"');
        final secondDetail = PlaylistDetailDto.fromJson(second.json);
        expect(secondDetail.name, 'Second');
        expect(secondDetail.description, '');
        expect(secondDetail.version, 1);
        expect(secondDetail.trackCount, 0);
        expect(secondDetail.items, isEmpty);

        final third = await _create(
          h,
          token,
          'create-key-0003',
          <String, Object?>{
            'name': 'Third',
            'description': null,
            'unknown': <String, Object?>{'ignored': true},
          },
        );
        expect(third.statusCode, 201, reason: third.body);
        expect(PlaylistDetailDto.fromJson(third.json).name, 'Third');

        final listedAgain = await _listPlaylists(h, token);
        final ids =
            ((listedAgain.json! as Map<String, dynamic>)['playlists']
                    as List<dynamic>)
                .cast<Map<String, dynamic>>()
                .map((entry) => PlaylistSummaryDto.fromJson(entry).id)
                .toList();
        expect(ids, <String>[
          detail.id,
          secondDetail.id,
          PlaylistDetailDto.fromJson(third.json).id,
        ]);
        final firstAgain = PlaylistSummaryDto.fromJson(
          ((listedAgain.json! as Map<String, dynamic>)['playlists']
                  as List<dynamic>)
              .cast<Map<String, dynamic>>()
              .first,
        );
        expect(firstAgain.trackCount, 2);
      },
    );

    test(
      'validates headers, body size, shape and store fields in order',
      () async {
        final h = await startLibraryHttpHarness();
        final token = await h.pairAndGetToken();
        Future<HttpResult> post(String? key, String body) {
          final headers = h.bearer(token);
          if (key != null) headers['idempotency-key'] = key;
          return h.fetch(
            'POST',
            h.uri(_playlistsPath),
            headers: headers,
            body: body,
          );
        }

        final validBody = jsonEncode(<String, Object?>{'name': 'Valid'});
        final missingKey = await post(null, validBody);
        expectErrorEnvelope(
          missingKey,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        for (final key in <String>[
          '',
          'short',
          '1234567',
          'has space',
          'bad!chars',
          'x' * 65,
        ]) {
          final res = await post(key, validBody);
          expectErrorEnvelope(
            res,
            status: 400,
            code: ApiErrorCodes.invalidRequest,
            reason: key,
          );
        }
        final oversizedBody = jsonEncode(<String, Object?>{
          'name': 'Big',
          'description': 'd' * 18000,
        });
        expect(
          oversizedBody.length,
          greaterThan(LibraryLimits.maxCreateBodyBytes),
        );
        final badKeyBigBody = await post('bad key', oversizedBody);
        expectErrorEnvelope(
          badKeyBigBody,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        final tooLarge = await post('valid-key-0001', oversizedBody);
        expectErrorEnvelope(
          tooLarge,
          status: 413,
          code: ApiErrorCodes.payloadTooLarge,
        );
        for (final body in <String>[
          '{',
          '',
          '[]',
          'null',
          '{}',
          jsonEncode(<String, Object?>{'name': 123}),
          jsonEncode(<String, Object?>{'name': 'x', 'description': 123}),
          jsonEncode(<String, Object?>{'name': 'x', 'trackIds': 'nope'}),
          jsonEncode(<String, Object?>{
            'name': 'x',
            'trackIds': <Object?>[1],
          }),
        ]) {
          final res = await post('valid-key-0002', body);
          expectErrorEnvelope(
            res,
            status: 400,
            code: ApiErrorCodes.invalidRequest,
            reason: body,
          );
        }
        final invalidFields = <Map<String, Object?>>[
          <String, Object?>{'name': '   '},
          <String, Object?>{'name': 'n' * 61},
          <String, Object?>{'name': 'x', 'description': 'd' * 301},
          <String, Object?>{
            'name': 'x',
            'trackIds': <String>['00000000-0000-4000-8000-000000000000'],
          },
        ];
        var keyIndex = 0;
        for (final body in invalidFields) {
          final res = await post(
            'store-key-${(keyIndex++).toString().padLeft(4, '0')}',
            jsonEncode(body),
          );
          expectErrorEnvelope(
            res,
            status: 400,
            code: ApiErrorCodes.invalidRequest,
          );
          expect(res.body, isNot(contains('n' * 61)));
          expect(res.body, isNot(contains('00000000-0000-4000')));
        }
        final afterFailures = await _listPlaylists(h, token);
        expect(
          (afterFailures.json! as Map<String, dynamic>)['playlists'],
          isEmpty,
        );

        final original = await post(
          'valid-key-0100',
          jsonEncode(<String, Object?>{'name': '  Fine  '}),
        );
        expect(original.statusCode, 201, reason: original.body);
        final replayDifferentJson = await post(
          'valid-key-0100',
          '{ "name" : "  Fine  " }',
        );
        expect(
          replayDifferentJson.statusCode,
          201,
          reason: replayDifferentJson.body,
        );
        expect(replayDifferentJson.body, original.body);
        final conflict = await post(
          'valid-key-0100',
          jsonEncode(<String, Object?>{'name': 'Other'}),
        );
        expectErrorEnvelope(
          conflict,
          status: 409,
          code: ApiErrorCodes.requestIdConflict,
        );
        final invalidButDifferent = await post(
          'valid-key-0100',
          jsonEncode(<String, Object?>{'name': ''}),
        );
        expectErrorEnvelope(
          invalidButDifferent,
          status: 409,
          code: ApiErrorCodes.requestIdConflict,
        );
        final malformedAfterKey = await post('valid-key-0100', '{');
        expectErrorEnvelope(
          malformedAfterKey,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        final listed = await _listPlaylists(h, token);
        final playlists =
            ((listed.json! as Map<String, dynamic>)['playlists']
                    as List<dynamic>)
                .cast<Map<String, dynamic>>();
        expect(playlists, hasLength(1));
        final only = PlaylistSummaryDto.fromJson(playlists.single);
        expect(only.name, 'Fine');
        expect(only.version, 1);
        expect(only.description, '');
      },
    );

    test('validation order: 401, remote 403, header 400, body 413', () async {
      final remote = await startLibraryHttpHarness(
        remoteAddress: InternetAddress('203.0.113.9'),
      );
      final remoteToken = await remote.pairAndGetToken();
      final hugeBody = jsonEncode(<String, Object?>{
        'name': 'Big',
        'description': 'd' * 18000,
      });
      final noAuth = await remote.fetch(
        'POST',
        remote.uri(_playlistsPath),
        headers: const <String, String>{'idempotency-key': 'bad key'},
        body: hugeBody,
      );
      expectErrorEnvelope(
        noAuth,
        status: 401,
        code: ApiErrorCodes.unauthorized,
      );
      final remoteRejected = await remote.fetch(
        'POST',
        remote.uri(_playlistsPath),
        headers: <String, String>{
          ...remote.bearer(remoteToken),
          'idempotency-key': 'bad key',
        },
        body: hugeBody,
      );
      expectErrorEnvelope(
        remoteRejected,
        status: 403,
        code: ApiErrorCodes.forbiddenRemote,
      );

      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      final id = h.trackId('01_alpha.mp3');
      final badHeaderBeforeBody = await h.fetch(
        'POST',
        h.uri(_playlistsPath),
        headers: _headers(h, token, idempotencyKey: 'bad key'),
        body: hugeBody,
      );
      expectErrorEnvelope(
        badHeaderBeforeBody,
        status: 400,
        code: ApiErrorCodes.invalidRequest,
      );
      final bodyTooLarge = await h.fetch(
        'POST',
        h.uri(_playlistsPath),
        headers: _headers(h, token, idempotencyKey: 'valid-key-0200'),
        body: hugeBody,
      );
      expectErrorEnvelope(
        bodyTooLarge,
        status: 413,
        code: ApiErrorCodes.payloadTooLarge,
      );
      final unknown = '00000000-0000-4000-8000-000000000000';
      final anonExisting = await _getPlaylist(h, 'invalid', id);
      expectErrorEnvelope(
        anonExisting,
        status: 401,
        code: ApiErrorCodes.unauthorized,
      );
      final anonUnknown = await _getPlaylist(h, 'invalid', unknown);
      expect(anonUnknown.body, anonExisting.body);
      final patchBadHeaderUnknown = await _patch(
        h,
        token,
        unknown,
        'bad key',
        '"1"',
        <String, Object?>{'name': 'x', 'description': ''},
      );
      expectErrorEnvelope(
        patchBadHeaderUnknown,
        status: 400,
        code: ApiErrorCodes.invalidRequest,
      );
      final patchMalformedIfMatch = await _patch(
        h,
        token,
        unknown,
        'valid-key-0300',
        '1',
        <String, Object?>{'name': 'x', 'description': ''},
      );
      expectErrorEnvelope(
        patchMalformedIfMatch,
        status: 400,
        code: ApiErrorCodes.invalidRequest,
      );
      final patchMissing = await _patch(
        h,
        token,
        unknown,
        'valid-key-0301',
        '"1"',
        <String, Object?>{'name': 'x', 'description': ''},
      );
      expectErrorEnvelope(
        patchMissing,
        status: 404,
        code: ApiErrorCodes.notFound,
      );
    });
  });

  group('playlist updates', () {
    test(
      'PATCH validates If-Match/body, replays, conflicts and returns 412 current',
      () async {
        final h = await startLibraryHttpHarness();
        final token = await h.pairAndGetToken();
        final id1 = h.trackId('01_alpha.mp3');
        final id2 = h.trackId('02_beta.flac');
        final created = await _create(
          h,
          token,
          'patch-setup-0001',
          <String, Object?>{
            'name': 'Mix',
            'trackIds': <String>[id1, id2],
          },
        );
        expect(created.statusCode, 201, reason: created.body);
        final playlistId = PlaylistDetailDto.fromJson(created.json).id;
        final body = <String, Object?>{
          'name': '  Renamed  ',
          'description': '  New desc  ',
        };

        final missingKey = await h.fetch(
          'PATCH',
          h.uri('$_playlistsPath/$playlistId'),
          headers: <String, String>{...h.bearer(token), 'if-match': '"1"'},
          body: jsonEncode(body),
        );
        expectErrorEnvelope(
          missingKey,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        final badKey = await _patch(
          h,
          token,
          playlistId,
          'bad key',
          '"1"',
          body,
        );
        expectErrorEnvelope(
          badKey,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        final missingIfMatch = await h.fetch(
          'PATCH',
          h.uri('$_playlistsPath/$playlistId'),
          headers: _headers(h, token, idempotencyKey: 'patch-key-0001'),
          body: jsonEncode(body),
        );
        expectErrorEnvelope(
          missingIfMatch,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        for (final header in <String>[
          '',
          '1',
          'W/"1"',
          '*',
          '"0"',
          '"01"',
          '"1", "2"',
        ]) {
          final res = await h.fetch(
            'PATCH',
            h.uri('$_playlistsPath/$playlistId'),
            headers: <String, String>{
              ...h.bearer(token),
              'idempotency-key': 'patch-key-0002',
              'if-match': header,
            },
            body: jsonEncode(body),
          );
          expectErrorEnvelope(
            res,
            status: 400,
            code: ApiErrorCodes.invalidRequest,
            reason: header,
          );
        }
        for (final badBody in <String>[
          '{',
          '{}',
          jsonEncode(<String, Object?>{'name': 'x'}),
          jsonEncode(<String, Object?>{'description': 'x'}),
          jsonEncode(<String, Object?>{'name': 1, 'description': ''}),
        ]) {
          final res = await h.fetch(
            'PATCH',
            h.uri('$_playlistsPath/$playlistId'),
            headers: _headers(
              h,
              token,
              idempotencyKey: 'patch-key-0003',
              ifMatch: '"1"',
            ),
            body: badBody,
          );
          expectErrorEnvelope(
            res,
            status: 400,
            code: ApiErrorCodes.invalidRequest,
            reason: badBody,
          );
        }
        expect(
          PlaylistDetailDto.fromJson(
            (await _getPlaylist(h, token, playlistId)).json,
          ).version,
          1,
        );

        final updated = await _patch(
          h,
          token,
          playlistId,
          'patch-key-0010',
          '"1"',
          body,
        );
        expect(updated.statusCode, 200, reason: updated.body);
        expect(updated.header('etag'), '"2"');
        final detail2 = PlaylistDetailDto.fromJson(updated.json);
        expect(detail2.name, 'Renamed');
        expect(detail2.description, 'New desc');
        expect(detail2.version, 2);
        expect(detail2.items, hasLength(2));
        expect(detail2.items[0].trackId, id1);
        expect(detail2.items[1].trackId, id2);

        final replay = await _patch(
          h,
          token,
          playlistId,
          'patch-key-0010',
          '"1"',
          body,
        );
        expect(replay.statusCode, 200, reason: replay.body);
        expect(replay.header('etag'), '"2"');
        expect(replay.body, updated.body);
        final sameKeyOtherBody = await _patch(
          h,
          token,
          playlistId,
          'patch-key-0010',
          '"1"',
          <String, Object?>{'name': 'Other', 'description': ''},
        );
        expectErrorEnvelope(
          sameKeyOtherBody,
          status: 409,
          code: ApiErrorCodes.requestIdConflict,
        );
        final sameKeyOtherVersion = await _patch(
          h,
          token,
          playlistId,
          'patch-key-0010',
          '"2"',
          body,
        );
        expectErrorEnvelope(
          sameKeyOtherVersion,
          status: 409,
          code: ApiErrorCodes.requestIdConflict,
        );
        final sameKeyInvalidBody = await _patch(
          h,
          token,
          playlistId,
          'patch-key-0010',
          '"1"',
          <String, Object?>{'name': '', 'description': ''},
        );
        expectErrorEnvelope(
          sameKeyInvalidBody,
          status: 409,
          code: ApiErrorCodes.requestIdConflict,
        );

        final stale = await _patch(
          h,
          token,
          playlistId,
          'patch-key-0011',
          '"1"',
          <String, Object?>{'name': 'Stale', 'description': ''},
        );
        _expectPreconditionFailed(stale);
        final staleJson = stale.json! as Map<String, dynamic>;
        final current = PlaylistDetailDto.fromJson(staleJson['current']);
        expect(current.id, playlistId);
        expect(current.version, 2);
        expect(current.name, 'Renamed');
        expect(stale.body, isNot(contains(h.rootDir.path)));

        final third = await _patch(
          h,
          token,
          playlistId,
          'patch-key-0012',
          '"2"',
          <String, Object?>{'name': 'Third Name', 'description': 'd'},
        );
        expect(third.statusCode, 200, reason: third.body);
        expect(third.header('etag'), '"3"');
        expect(PlaylistDetailDto.fromJson(third.json).version, 3);
        final replayAfterAnotherWrite = await _patch(
          h,
          token,
          playlistId,
          'patch-key-0010',
          '"1"',
          body,
        );
        expect(replayAfterAnotherWrite.statusCode, 200);
        expect(replayAfterAnotherWrite.body, updated.body);
        final latest = await _getPlaylist(h, token, playlistId);
        expect(latest.header('etag'), '"3"');
        expect(PlaylistDetailDto.fromJson(latest.json).name, 'Third Name');

        final invalidNameStale = await _patch(
          h,
          token,
          playlistId,
          'patch-key-0013',
          '"1"',
          <String, Object?>{'name': '   ', 'description': ''},
        );
        expectErrorEnvelope(
          invalidNameStale,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        final unknownId = '00000000-0000-4000-8000-000000000000';
        final unknownValid = await _patch(
          h,
          token,
          unknownId,
          'patch-key-0014',
          '"1"',
          <String, Object?>{'name': 'x', 'description': ''},
        );
        expectErrorEnvelope(
          unknownValid,
          status: 404,
          code: ApiErrorCodes.notFound,
        );
        final unknownInvalidName = await _patch(
          h,
          token,
          unknownId,
          'patch-key-0015',
          '"1"',
          <String, Object?>{'name': '', 'description': ''},
        );
        expectErrorEnvelope(
          unknownInvalidName,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
      },
    );

    test(
      'DELETE requires If-Match, returns 204 and 412 current, keeps tracks',
      () async {
        final h = await startLibraryHttpHarness();
        final token = await h.pairAndGetToken();
        final id1 = h.trackId('01_alpha.mp3');
        final id2 = h.trackId('02_beta.flac');
        final created = await _create(
          h,
          token,
          'delete-setup-0001',
          <String, Object?>{
            'name': 'Delete Me',
            'trackIds': <String>[id1, id2],
          },
        );
        expect(created.statusCode, 201);
        final playlistId = PlaylistDetailDto.fromJson(created.json).id;
        final missing = await h.fetch(
          'DELETE',
          h.uri('$_playlistsPath/$playlistId'),
          headers: h.bearer(token),
        );
        expectErrorEnvelope(
          missing,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        for (final header in <String>['1', 'W/"1"', '*', '"0"', '']) {
          final res = await h.fetch(
            'DELETE',
            h.uri('$_playlistsPath/$playlistId'),
            headers: <String, String>{...h.bearer(token), 'if-match': header},
          );
          expectErrorEnvelope(
            res,
            status: 400,
            code: ApiErrorCodes.invalidRequest,
            reason: header,
          );
        }
        final stale = await _delete(h, token, playlistId, '"2"');
        _expectPreconditionFailed(stale);
        final staleJson = stale.json! as Map<String, dynamic>;
        expect(PlaylistDetailDto.fromJson(staleJson['current']).version, 1);
        expect((await _getPlaylist(h, token, playlistId)).statusCode, 200);

        final deleted = await _delete(h, token, playlistId, '"1"');
        expect(deleted.statusCode, 204, reason: deleted.body);
        expect(deleted.bodyBytes, isEmpty);
        expect(deleted.header('content-type') ?? '', isNot(contains('json')));
        final afterDelete = await _getPlaylist(h, token, playlistId);
        expectErrorEnvelope(
          afterDelete,
          status: 404,
          code: ApiErrorCodes.notFound,
        );
        final secondDelete = await _delete(h, token, playlistId, '"1"');
        expectErrorEnvelope(
          secondDelete,
          status: 404,
          code: ApiErrorCodes.notFound,
        );
        final listed = await _listPlaylists(h, token);
        expect((listed.json! as Map<String, dynamic>)['playlists'], isEmpty);
        final tracks = await h.fetch(
          'GET',
          h.uri('/api/library/tracks'),
          headers: h.bearer(token),
        );
        expect(TrackPageDto.fromJson(tracks.json).total, 8);
        for (final trackId in <String>[id1, id2]) {
          final track = await h.fetch(
            'GET',
            h.uri('/api/library/tracks/$trackId'),
            headers: h.bearer(token),
          );
          expect(track.statusCode, 200);
        }
        final unknownId = '00000000-0000-4000-8000-000000000000';
        final unknown = await _delete(h, token, unknownId, '"1"');
        expectErrorEnvelope(unknown, status: 404, code: ApiErrorCodes.notFound);
      },
    );
  });

  group('playlist items', () {
    test(
      'adds and removes items with dedupe, replay and conflict mapping',
      () async {
        final h = await startLibraryHttpHarness();
        final token = await h.pairAndGetToken();
        final id1 = h.trackId('01_alpha.mp3');
        final id2 = h.trackId('02_beta.flac');
        final id3 = h.trackId('03_gamma.wav');
        final id4 = h.trackId('04_delta.ape');
        final created = await _create(
          h,
          token,
          'items-setup-0001',
          <String, Object?>{
            'name': 'Items',
            'trackIds': <String>[id1],
          },
        );
        expect(created.statusCode, 201);
        final playlistId = PlaylistDetailDto.fromJson(created.json).id;
        Future<HttpResult> addRaw(String key, String ifMatch, String body) =>
            h.fetch(
              'POST',
              h.uri('$_playlistsPath/$playlistId/items'),
              headers: _headers(
                h,
                token,
                idempotencyKey: key,
                ifMatch: ifMatch,
              ),
              body: body,
            );

        final missingKey = await h.fetch(
          'POST',
          h.uri('$_playlistsPath/$playlistId/items'),
          headers: <String, String>{...h.bearer(token), 'if-match': '"1"'},
          body: jsonEncode(<String, Object?>{
            'trackIds': <String>[id2],
          }),
        );
        expectErrorEnvelope(
          missingKey,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        final missingIfMatch = await h.fetch(
          'POST',
          h.uri('$_playlistsPath/$playlistId/items'),
          headers: _headers(h, token, idempotencyKey: 'items-key-0001'),
          body: jsonEncode(<String, Object?>{
            'trackIds': <String>[id2],
          }),
        );
        expectErrorEnvelope(
          missingIfMatch,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        for (final header in <String>['1', 'W/"1"', '"0"', '*']) {
          final res = await addRaw(
            'items-key-0002',
            header,
            jsonEncode(<String, Object?>{
              'trackIds': <String>[id2],
            }),
          );
          expectErrorEnvelope(
            res,
            status: 400,
            code: ApiErrorCodes.invalidRequest,
            reason: header,
          );
        }
        for (final body in <String>[
          '{',
          '{}',
          jsonEncode(<String, Object?>{'trackIds': 'nope'}),
          jsonEncode(<String, Object?>{
            'trackIds': <Object?>[1],
          }),
        ]) {
          final res = await addRaw('items-key-0003', '"1"', body);
          expectErrorEnvelope(
            res,
            status: 400,
            code: ApiErrorCodes.invalidRequest,
            reason: body,
          );
        }
        expect(
          PlaylistDetailDto.fromJson(
            (await _getPlaylist(h, token, playlistId)).json,
          ).version,
          1,
        );

        final added = await _addItems(
          h,
          token,
          playlistId,
          'items-key-0010',
          '"1"',
          <String, Object?>{
            'trackIds': <String>[id2, id2, id1, id3],
          },
        );
        expect(added.statusCode, 200, reason: added.body);
        expect(added.header('etag'), '"2"');
        final detail2 = PlaylistDetailDto.fromJson(added.json);
        expect(detail2.version, 2);
        expect(detail2.trackCount, 3);
        expect(detail2.items.map((item) => item.trackId).toList(), <String>[
          id1,
          id2,
          id3,
        ]);
        expect(detail2.items.map((item) => item.position).toList(), <int>[
          0,
          1,
          2,
        ]);
        final replay = await _addItems(
          h,
          token,
          playlistId,
          'items-key-0010',
          '"1"',
          <String, Object?>{
            'trackIds': <String>[id2, id2, id1, id3],
          },
        );
        expect(replay.statusCode, 200);
        expect(replay.body, added.body);
        final conflict = await _addItems(
          h,
          token,
          playlistId,
          'items-key-0010',
          '"1"',
          <String, Object?>{
            'trackIds': <String>[id4],
          },
        );
        expectErrorEnvelope(
          conflict,
          status: 409,
          code: ApiErrorCodes.requestIdConflict,
        );
        final shapeBeforeIdempotency = await addRaw(
          'items-key-0010',
          '"1"',
          jsonEncode(<String, Object?>{'trackIds': 'bad'}),
        );
        expectErrorEnvelope(
          shapeBeforeIdempotency,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );

        final noop = await _addItems(
          h,
          token,
          playlistId,
          'items-key-0011',
          '"2"',
          <String, Object?>{
            'trackIds': <String>[id1, id2],
          },
        );
        expect(noop.statusCode, 200, reason: noop.body);
        expect(noop.header('etag'), '"2"');
        expect(PlaylistDetailDto.fromJson(noop.json).version, 2);

        final unknownTrack = await _addItems(
          h,
          token,
          playlistId,
          'items-key-0012',
          '"2"',
          <String, Object?>{
            'trackIds': <String>['00000000-0000-4000-8000-000000000000'],
          },
        );
        expectErrorEnvelope(
          unknownTrack,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        expect(unknownTrack.body, isNot(contains('00000000-0000-4000')));
        final stale = await _addItems(
          h,
          token,
          playlistId,
          'items-key-0013',
          '"1"',
          <String, Object?>{
            'trackIds': <String>[id4],
          },
        );
        _expectPreconditionFailed(stale);
        final staleJson = stale.json! as Map<String, dynamic>;
        expect(PlaylistDetailDto.fromJson(staleJson['current']).version, 2);
        expect(
          PlaylistDetailDto.fromJson(staleJson['current']).items,
          hasLength(3),
        );

        const unknownPlaylist = '00000000-0000-4000-8000-000000000000';
        final missingPlaylist = await _addItems(
          h,
          token,
          unknownPlaylist,
          'items-key-0014',
          '"1"',
          <String, Object?>{
            'trackIds': <String>[id4],
          },
        );
        expectErrorEnvelope(
          missingPlaylist,
          status: 404,
          code: ApiErrorCodes.notFound,
        );
        final missingPlaylistBadTrack = await _addItems(
          h,
          token,
          unknownPlaylist,
          'items-key-0015',
          '"1"',
          <String, Object?>{
            'trackIds': <String>['not-a-track'],
          },
        );
        expectErrorEnvelope(
          missingPlaylistBadTrack,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );

        final removed = await _removeItems(
          h,
          token,
          playlistId,
          'items-key-0020',
          '"2"',
          <String, Object?>{
            'trackIds': <String>[id2, 'ghost-id', id2],
          },
        );
        expect(removed.statusCode, 200, reason: removed.body);
        expect(removed.header('etag'), '"3"');
        final detail3 = PlaylistDetailDto.fromJson(removed.json);
        expect(detail3.version, 3);
        expect(detail3.trackCount, 2);
        expect(detail3.items.map((item) => item.trackId).toList(), <String>[
          id1,
          id3,
        ]);
        expect(detail3.items.map((item) => item.position).toList(), <int>[
          0,
          1,
        ]);
        final replayRemove = await _removeItems(
          h,
          token,
          playlistId,
          'items-key-0020',
          '"2"',
          <String, Object?>{
            'trackIds': <String>[id2, 'ghost-id', id2],
          },
        );
        expect(replayRemove.statusCode, 200);
        expect(replayRemove.body, removed.body);
        final conflictRemove = await _removeItems(
          h,
          token,
          playlistId,
          'items-key-0020',
          '"2"',
          <String, Object?>{
            'trackIds': <String>[id1],
          },
        );
        expectErrorEnvelope(
          conflictRemove,
          status: 409,
          code: ApiErrorCodes.requestIdConflict,
        );
        final noopRemove = await _removeItems(
          h,
          token,
          playlistId,
          'items-key-0021',
          '"3"',
          <String, Object?>{
            'trackIds': <String>['ghost-id'],
          },
        );
        expect(noopRemove.statusCode, 200);
        expect(noopRemove.header('etag'), '"3"');
        expect(PlaylistDetailDto.fromJson(noopRemove.json).version, 3);
        final staleRemove = await _removeItems(
          h,
          token,
          playlistId,
          'items-key-0022',
          '"2"',
          <String, Object?>{
            'trackIds': <String>[id1],
          },
        );
        _expectPreconditionFailed(staleRemove);
        expect(
          PlaylistDetailDto.fromJson(
            (staleRemove.json! as Map<String, dynamic>)['current'],
          ).version,
          3,
        );
        final removeMissingPlaylist = await _removeItems(
          h,
          token,
          unknownPlaylist,
          'items-key-0023',
          '"1"',
          <String, Object?>{
            'trackIds': <String>['ghost-id'],
          },
        );
        expectErrorEnvelope(
          removeMissingPlaylist,
          status: 404,
          code: ApiErrorCodes.notFound,
        );
        final removeBadShape = await _removeItems(
          h,
          token,
          unknownPlaylist,
          'items-key-0024',
          '"1"',
          <String, Object?>{
            'trackIds': <Object?>[1],
          },
        );
        expectErrorEnvelope(
          removeBadShape,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        final removeMissingIfMatch = await h.fetch(
          'POST',
          h.uri('$_playlistsPath/$playlistId/items/remove'),
          headers: _headers(h, token, idempotencyKey: 'items-key-0025'),
          body: jsonEncode(<String, Object?>{
            'trackIds': <String>[id1],
          }),
        );
        expectErrorEnvelope(
          removeMissingIfMatch,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        final tracks = await h.fetch(
          'GET',
          h.uri('/api/library/tracks'),
          headers: h.bearer(token),
        );
        expect(TrackPageDto.fromJson(tracks.json).total, 8);
        final track2 = await h.fetch(
          'GET',
          h.uri('/api/library/tracks/$id2'),
          headers: h.bearer(token),
        );
        expect(track2.statusCode, 200);
      },
    );
  });

  group('concurrency', () {
    test(
      'serializes playlist writes and replays same-key concurrent calls',
      () async {
        final h = await startLibraryHttpHarness();
        final token = await h.pairAndGetToken();
        final id1 = h.trackId('01_alpha.mp3');
        final id2 = h.trackId('02_beta.flac');
        final id3 = h.trackId('03_gamma.wav');
        final id4 = h.trackId('04_delta.ape');
        final created = await _create(
          h,
          token,
          'concurrent-setup-0001',
          <String, Object?>{
            'name': 'Concurrent',
            'trackIds': <String>[id1],
          },
        );
        expect(created.statusCode, 201);
        final playlistId = PlaylistDetailDto.fromJson(created.json).id;
        final body2 = jsonEncode(<String, Object?>{
          'trackIds': <String>[id2],
        });
        final sameKey = await Future.wait(<Future<HttpResult>>[
          h.fetch(
            'POST',
            h.uri('$_playlistsPath/$playlistId/items'),
            headers: _headers(
              h,
              token,
              idempotencyKey: 'concurrent-add-key-0001',
              ifMatch: '"1"',
            ),
            body: body2,
          ),
          h.fetch(
            'POST',
            h.uri('$_playlistsPath/$playlistId/items'),
            headers: _headers(
              h,
              token,
              idempotencyKey: 'concurrent-add-key-0001',
              ifMatch: '"1"',
            ),
            body: body2,
          ),
        ]);
        expect(sameKey.map((res) => res.statusCode).toList(), <int>[200, 200]);
        expect(sameKey[0].body, sameKey[1].body);
        final firstDetail = PlaylistDetailDto.fromJson(sameKey[0].json);
        expect(firstDetail.version, 2);
        expect(firstDetail.trackCount, 2);
        expect(firstDetail.items.map((item) => item.trackId).toList(), <String>[
          id1,
          id2,
        ]);

        final differentKeys = await Future.wait(<Future<HttpResult>>[
          _addItems(
            h,
            token,
            playlistId,
            'concurrent-add-key-0002',
            '"2"',
            <String, Object?>{
              'trackIds': <String>[id3],
            },
          ),
          _addItems(
            h,
            token,
            playlistId,
            'concurrent-add-key-0003',
            '"2"',
            <String, Object?>{
              'trackIds': <String>[id4],
            },
          ),
        ]);
        final differentStatuses =
            differentKeys.map((res) => res.statusCode).toList()..sort();
        expect(differentStatuses, <int>[200, 412]);
        final succeeded = differentKeys.firstWhere(
          (res) => res.statusCode == 200,
        );
        final failed = differentKeys.firstWhere((res) => res.statusCode == 412);
        expect(PlaylistDetailDto.fromJson(succeeded.json).version, 3);
        final failedJson = failed.json! as Map<String, dynamic>;
        expect(failedJson.keys.toSet(), <String>{'error', 'current'});
        expect(PlaylistDetailDto.fromJson(failedJson['current']).version, 3);
        final afterAdds = PlaylistDetailDto.fromJson(
          (await _getPlaylist(h, token, playlistId)).json,
        );
        expect(afterAdds.version, 3);
        expect(afterAdds.trackCount, 3);
        final itemIds = afterAdds.items.map((item) => item.trackId).toSet();
        expect(itemIds.containsAll(<String>[id1, id2]), isTrue);
        expect(itemIds.contains(id3) != itemIds.contains(id4), isTrue);

        final differentPatches = await Future.wait(<Future<HttpResult>>[
          _patch(
            h,
            token,
            playlistId,
            'concurrent-patch-key-0001',
            '"3"',
            <String, Object?>{'name': 'Name A', 'description': ''},
          ),
          _patch(
            h,
            token,
            playlistId,
            'concurrent-patch-key-0002',
            '"3"',
            <String, Object?>{'name': 'Name B', 'description': ''},
          ),
        ]);
        final patchStatuses =
            differentPatches.map((res) => res.statusCode).toList()..sort();
        expect(patchStatuses, <int>[200, 412]);
        final patched = differentPatches.firstWhere(
          (res) => res.statusCode == 200,
        );
        expect(PlaylistDetailDto.fromJson(patched.json).version, 4);

        final samePatch = await Future.wait(<Future<HttpResult>>[
          _patch(
            h,
            token,
            playlistId,
            'concurrent-patch-same-key',
            '"4"',
            <String, Object?>{'name': 'Same', 'description': ''},
          ),
          _patch(
            h,
            token,
            playlistId,
            'concurrent-patch-same-key',
            '"4"',
            <String, Object?>{'name': 'Same', 'description': ''},
          ),
        ]);
        expect(samePatch.map((res) => res.statusCode).toList(), <int>[
          200,
          200,
        ]);
        expect(samePatch[0].body, samePatch[1].body);
        expect(PlaylistDetailDto.fromJson(samePatch[0].json).version, 5);
        final finalDetail = PlaylistDetailDto.fromJson(
          (await _getPlaylist(h, token, playlistId)).json,
        );
        expect(finalDetail.version, 5);
        expect(finalDetail.name, 'Same');

        final duplicateCreates = await Future.wait(<Future<HttpResult>>[
          _create(h, token, 'concurrent-create-key-0001', <String, Object?>{
            'name': 'Repeated',
          }),
          _create(h, token, 'concurrent-create-key-0001', <String, Object?>{
            'name': 'Repeated',
          }),
        ]);
        expect(duplicateCreates.map((res) => res.statusCode).toList(), <int>[
          201,
          201,
        ]);
        final duplicateId = PlaylistDetailDto.fromJson(
          duplicateCreates[0].json,
        ).id;
        expect(
          PlaylistDetailDto.fromJson(duplicateCreates[1].json).id,
          duplicateId,
        );
        expect(duplicateCreates[0].body, duplicateCreates[1].body);
        final listed = await _listPlaylists(h, token);
        final playlists =
            ((listed.json! as Map<String, dynamic>)['playlists']
                    as List<dynamic>)
                .cast<Map<String, dynamic>>()
                .map(PlaylistSummaryDto.fromJson)
                .toList();
        expect(
          playlists.where((playlist) => playlist.name == 'Repeated').length,
          1,
        );
      },
    );
  });

  group('idempotency cache', () {
    test(
      'keeps at most 512 entries so the oldest create entry is evicted',
      () async {
        final h = await startLibraryHttpHarness();
        final token = await h.pairAndGetToken();
        final created = await _create(
          h,
          token,
          'cache-create-key-0001',
          <String, Object?>{'name': 'Original'},
        );
        expect(created.statusCode, 201);
        final playlistId = PlaylistDetailDto.fromJson(created.json).id;
        for (var i = 0; i < 512; i++) {
          final key = 'cache-patch-key-${i.toString().padLeft(4, '0')}';
          final res = await _patch(
            h,
            token,
            playlistId,
            key,
            '"${i + 1}"',
            <String, Object?>{'name': 'N$i', 'description': ''},
          );
          expect(res.statusCode, 200, reason: 'iteration $i: ${res.body}');
        }
        final latest = await _getPlaylist(h, token, playlistId);
        expect(latest.header('etag'), '"513"');
        expect(PlaylistDetailDto.fromJson(latest.json).name, 'N511');
        final replayCreate = await _create(
          h,
          token,
          'cache-create-key-0001',
          <String, Object?>{'name': 'Original'},
        );
        expect(replayCreate.statusCode, 201, reason: replayCreate.body);
        final replayDetail = PlaylistDetailDto.fromJson(replayCreate.json);
        expect(replayDetail.id, playlistId);
        expect(replayDetail.version, 513);
        expect(replayDetail.name, 'N511');
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });

  group('wrong methods and unknown routes', () {
    test('returns 405 with Allow for every playlist route', () async {
      final h = await startLibraryHttpHarness();
      final token = await h.pairAndGetToken();
      const id = '00000000-0000-4000-8000-000000000000';
      final cases = <(String, Uri, String)>[
        ('PUT', h.uri(_playlistsPath), 'GET, POST'),
        ('DELETE', h.uri(_playlistsPath), 'GET, POST'),
        ('PATCH', h.uri(_playlistsPath), 'GET, POST'),
        ('HEAD', h.uri(_playlistsPath), 'GET, POST'),
        ('POST', h.uri('$_playlistsPath/$id'), 'GET, PATCH, DELETE'),
        ('PUT', h.uri('$_playlistsPath/$id'), 'GET, PATCH, DELETE'),
        ('HEAD', h.uri('$_playlistsPath/$id'), 'GET, PATCH, DELETE'),
        ('GET', h.uri('$_playlistsPath/$id/items'), 'POST'),
        ('PUT', h.uri('$_playlistsPath/$id/items'), 'POST'),
        ('HEAD', h.uri('$_playlistsPath/$id/items'), 'POST'),
        ('GET', h.uri('$_playlistsPath/$id/items/remove'), 'POST'),
        ('DELETE', h.uri('$_playlistsPath/$id/items/remove'), 'POST'),
        ('HEAD', h.uri('$_playlistsPath/$id/items/remove'), 'POST'),
      ];
      for (final item in cases) {
        final res = await h.fetch(
          item.$1,
          item.$2,
          headers: h.bearer(token),
          body: item.$1 == 'POST' || item.$1 == 'PUT' || item.$1 == 'PATCH'
              ? '{}'
              : null,
        );
        expect(res.statusCode, 405, reason: '${item.$1} ${item.$2}');
        expect(res.header('allow'), item.$3, reason: '${item.$1} ${item.$2}');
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
        h.uri('$_playlistsPath/$id/unknown'),
        headers: h.bearer(token),
      );
      expectErrorEnvelope(unknown, status: 404, code: ApiErrorCodes.notFound);
    });
  });
}
