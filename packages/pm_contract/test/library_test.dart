import 'dart:convert';

import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

Map<String, Object?> _fullTrackJson() => <String, Object?>{
  'trackId': 'trk-1',
  'title': '夜曲',
  'artist': '周杰伦',
  'album': '十一月的萧邦',
  'albumArtist': '周杰伦',
  'genre': 'Pop',
  'year': 2005,
  'trackNumber': 1,
  'discNumber': 1,
  'durationMs': 226000,
  'sampleRate': 44100,
  'channels': 2,
  'bitDepth': 16,
  'coverSha256': 'a' * 64,
  'coverMime': 'image/jpeg',
  'isMissing': false,
  'addedAt': '2026-12-28T10:00:00Z',
  'updatedAt': '2026-12-28T10:00:01.250Z',
  'relativePath': 'should/be/ignored.mp3',
  'unknownKey': 42,
};

Map<String, Object?> _minimalTrackJson() => <String, Object?>{
  'trackId': 'trk-min',
  'title': 'Minimal',
  'isMissing': false,
  'addedAt': '2026-12-28T10:00:00Z',
  'updatedAt': '2026-12-28T10:00:00Z',
};

Map<String, Object?> _summaryJson() => <String, Object?>{
  'id': 'pl-1',
  'name': '跑步',
  'description': '晨跑歌单',
  'version': 2,
  'createdAt': '2026-12-28T11:00:00Z',
  'updatedAt': '2026-12-28T11:30:00Z',
  'trackCount': 2,
};

Map<String, Object?> _detailJson() => <String, Object?>{
  ..._summaryJson(),
  'items': <Object?>[
    <String, Object?>{
      'trackId': 'trk-1',
      'position': 0,
      'track': _fullTrackJson(),
    },
    <String, Object?>{'trackId': 'trk-gone', 'position': 1, 'track': null},
  ],
};

void main() {
  group('S3-02 ApiPaths', () {
    test('exposes library, stream and playlist paths and templates', () {
      expect(ApiPaths.libraryTracks, '/api/library/tracks');
      expect(ApiPaths.libraryTracksPrefix, '/api/library/tracks/');
      expect(ApiPaths.libraryAlbums, '/api/library/albums');
      expect(ApiPaths.playlists, '/api/playlists');
      expect(ApiPaths.playlistsPrefix, '/api/playlists/');
      expect(ApiPaths.streamTemplate, '/api/stream/<trackId>');
      expect(ApiPaths.libraryTracksTemplate, '/api/library/tracks');
      expect(ApiPaths.libraryTrackTemplate, '/api/library/tracks/<trackId>');
      expect(
        ApiPaths.libraryTrackCoverTemplate,
        '/api/library/tracks/<trackId>/cover',
      );
      expect(ApiPaths.libraryAlbumsTemplate, '/api/library/albums');
      expect(ApiPaths.playlistsTemplate, '/api/playlists');
      expect(ApiPaths.playlistTemplate, '/api/playlists/<playlistId>');
      expect(
        ApiPaths.playlistItemsTemplate,
        '/api/playlists/<playlistId>/items',
      );
      expect(
        ApiPaths.playlistItemsRemoveTemplate,
        '/api/playlists/<playlistId>/items/remove',
      );
      for (final template in <String>[
        ApiPaths.streamTemplate,
        ApiPaths.libraryTrackTemplate,
        ApiPaths.libraryTrackCoverTemplate,
        ApiPaths.playlistTemplate,
        ApiPaths.playlistItemsTemplate,
        ApiPaths.playlistItemsRemoveTemplate,
      ]) {
        expect(template, contains('<'));
        expect(template, isNot(contains('?')));
        expect(template, isNot(contains('trk-')));
        expect(template, isNot(contains('pl-')));
      }
      // Existing S0-06/S2-05/S4-03 paths stay unchanged.
      expect(ApiPaths.info, '/api/info');
      expect(ApiPaths.pair, '/api/pair');
      expect(ApiPaths.streamPrefix, '/api/stream/');
      expect(ApiPaths.uploadInit, '/api/upload/init');
      expect(ApiPaths.trackEditPrefix, '/api/tracks/');
      expect(ApiPaths.coverStage, '/api/covers/stage');
      expect(ApiMetadata.apiVersion, 's3-02');
      expect(ApiMetadata.serviceVersion, '0.1.0-s3.02');
    });

    test('builds library and playlist paths with encoded ids', () {
      expect(ApiPaths.libraryTrack('track-1'), '/api/library/tracks/track-1');
      expect(
        ApiPaths.libraryTrack('a b/c?#'),
        '/api/library/tracks/a%20b%2Fc%3F%23',
      );
      expect(ApiPaths.libraryTrack('id').split('/'), hasLength(5));
      expect(
        ApiPaths.libraryTrackCover('track-1'),
        '/api/library/tracks/track-1/cover',
      );
      expect(
        ApiPaths.libraryTrackCover('track-1', size: 256),
        '/api/library/tracks/track-1/cover?size=256',
      );
      expect(
        ApiPaths.libraryTrackCover('a b', size: 128),
        '/api/library/tracks/a%20b/cover?size=128',
      );
      expect(ApiPaths.playlist('pl-1'), '/api/playlists/pl-1');
      expect(ApiPaths.playlist('a b/c?#'), '/api/playlists/a%20b%2Fc%3F%23');
      expect(ApiPaths.playlistItems('pl-1'), '/api/playlists/pl-1/items');
      expect(
        ApiPaths.playlistItemsRemove('pl-1'),
        '/api/playlists/pl-1/items/remove',
      );
      expect(ApiPaths.playlistItems('a b'), '/api/playlists/a%20b/items');
      expect(Uri.parse(ApiPaths.playlist('a b/c?#')).pathSegments, <String>[
        'api',
        'playlists',
        'a b/c?#',
      ]);
      final coverUri = Uri.parse(ApiPaths.libraryTrackCover('a b', size: 512));
      expect(coverUri.pathSegments, <String>[
        'api',
        'library',
        'tracks',
        'a b',
        'cover',
      ]);
      expect(coverUri.queryParameters, <String, String>{'size': '512'});
      expect(ApiPaths.stream('a b'), '/api/stream/a%20b');
    });
  });

  group('S3-02 errors and capabilities', () {
    test('defines INVALID_CURSOR without changing existing codes', () {
      expect(ApiErrorCodes.invalidCursor, 'INVALID_CURSOR');
      expect(<String>[
        ApiErrorCodes.invalidCursor,
        ApiErrorCodes.invalidRequest,
        ApiErrorCodes.preconditionFailed,
        ApiErrorCodes.notFound,
        ApiErrorCodes.trackNotFound,
        ApiErrorCodes.requestIdConflict,
        ApiErrorCodes.forbiddenRemote,
        ApiErrorCodes.unauthorized,
        ApiErrorCodes.payloadTooLarge,
        ApiErrorCodes.internalError,
      ], everyElement(matches(RegExp(r'^[A-Z_]+$'))));
      expect(ApiErrorCodes.invalidRequest, 'INVALID_REQUEST');
      expect(ApiErrorCodes.preconditionFailed, 'PRECONDITION_FAILED');
      expect(ApiErrorCodes.requestIdConflict, 'REQUEST_ID_CONFLICT');
      expect(ApiErrorCodes.forbiddenRemote, 'FORBIDDEN_REMOTE');
      expect(ApiErrorCodes.unauthorized, 'UNAUTHORIZED');
      expect(ApiErrorCodes.payloadTooLarge, 'PAYLOAD_TOO_LARGE');
      expect(ApiErrorCodes.internalError, 'INTERNAL_ERROR');
      expect(ApiErrorCodes.notFound, 'NOT_FOUND');
      expect(ApiErrorCodes.trackNotFound, 'TRACK_NOT_FOUND');
    });

    test('serializes library/playlists and defaults missing ones to false', () {
      const caps = ServerCapabilities(
        upload: true,
        tagEdit: true,
        library: true,
        playlists: true,
      );
      final json = caps.toJson();
      expect(json.keys.toSet(), <String>{
        'pairing',
        'bearerAuth',
        'byteRanges',
        'etag',
        'upload',
        'tagEdit',
        'library',
        'playlists',
      });
      expect(json['library'], isTrue);
      expect(json['playlists'], isTrue);
      expect(json['upload'], isTrue);
      expect(json['tagEdit'], isTrue);
      final parsed = ServerCapabilities.fromJson(jsonDecode(jsonEncode(json)));
      expect(parsed.library, isTrue);
      expect(parsed.playlists, isTrue);

      final legacy = ServerCapabilities.fromJson(<String, Object?>{
        'pairing': true,
        'bearerAuth': true,
        'byteRanges': true,
        'etag': true,
      });
      expect(legacy.library, isFalse);
      expect(legacy.playlists, isFalse);
      expect(legacy.upload, isFalse);
      expect(legacy.tagEdit, isFalse);

      final withNulls = ServerCapabilities.fromJson(<String, Object?>{
        'pairing': true,
        'bearerAuth': true,
        'byteRanges': true,
        'etag': true,
        'library': null,
        'playlists': null,
      });
      expect(withNulls.library, isFalse);
      expect(withNulls.playlists, isFalse);

      final disabled = const ServerCapabilities().toJson();
      expect(disabled['library'], isFalse);
      expect(disabled['playlists'], isFalse);
      expect(disabled['upload'], isFalse);
      expect(disabled['tagEdit'], isFalse);
    });

    test('rejects non-boolean flags and keeps required flags mandatory', () {
      for (final bad in <Object?>[
        1,
        'true',
        <String, Object?>{},
        <Object?>[],
      ]) {
        expect(
          () => ServerCapabilities.fromJson(<String, Object?>{
            'pairing': true,
            'bearerAuth': true,
            'byteRanges': true,
            'etag': true,
            'library': bad,
          }),
          throwsFormatException,
          reason: 'library=$bad',
        );
        expect(
          () => ServerCapabilities.fromJson(<String, Object?>{
            'pairing': true,
            'bearerAuth': true,
            'byteRanges': true,
            'etag': true,
            'playlists': bad,
          }),
          throwsFormatException,
          reason: 'playlists=$bad',
        );
      }
      for (final required in <String>[
        'pairing',
        'bearerAuth',
        'byteRanges',
        'etag',
      ]) {
        final json = <String, Object?>{
          'pairing': true,
          'bearerAuth': true,
          'byteRanges': true,
          'etag': true,
        }..remove(required);
        expect(
          () => ServerCapabilities.fromJson(json),
          throwsFormatException,
          reason: 'missing $required',
        );
      }
      final info = ServerInfo(
        service: ApiMetadata.serviceName,
        version: ApiMetadata.serviceVersion,
        apiVersion: ApiMetadata.apiVersion,
        capabilities: const ServerCapabilities(library: true, playlists: true),
        trackCount: 3,
      );
      final parsed = ServerInfo.fromJson(jsonDecode(jsonEncode(info.toJson())));
      expect(parsed.capabilities.library, isTrue);
      expect(parsed.capabilities.playlists, isTrue);
      expect(parsed.apiVersion, 's3-02');
      expect(parsed.trackCount, 3);
    });
  });

  group('LibraryLimits and enums', () {
    test('freezes page limits and request patterns', () {
      expect(LibraryLimits.minPageSize, 1);
      expect(LibraryLimits.defaultPageSize, 50);
      expect(LibraryLimits.maxPageSize, 200);
      expect(LibraryLimits.maxCreateBodyBytes, 16384);
      expect(LibraryLimits.allowedCoverSizes, <int>{128, 256, 512});
      expect(LibraryLimits.maxPlaylistNameLength, 60);
      expect(LibraryLimits.maxPlaylistDescriptionLength, 300);
      expect(LibraryLimits.requestIdPattern.hasMatch('req-12345678'), isTrue);
      expect(LibraryLimits.requestIdPattern.hasMatch('a' * 64), isTrue);
      for (final invalid in <String>[
        'short',
        'a' * 65,
        'bad key!',
        '',
        'a/b',
      ]) {
        expect(
          LibraryLimits.requestIdPattern.hasMatch(invalid),
          isFalse,
          reason: invalid,
        );
      }
      expect(LibraryLimits.coverSha256Pattern.hasMatch('a' * 64), isTrue);
      expect(LibraryLimits.coverSha256Pattern.hasMatch('A' * 64), isFalse);
      expect(LibraryLimits.coverSha256Pattern.hasMatch('a' * 63), isFalse);
    });

    test('maps sort field and direction wire names strictly', () {
      expect(
        LibrarySortField.values.map((field) => field.wireName).toList(),
        <String>[
          'custom',
          'title',
          'artist',
          'album',
          'year',
          'duration',
          'recentlyAdded',
        ],
      );
      for (final field in LibrarySortField.values) {
        expect(field.wireName, field.name);
        expect(LibrarySortField.tryFromWireName(field.wireName), field);
        expect(LibrarySortField.fromWireName(field.wireName), field);
      }
      for (final invalid in <String>[
        '',
        'Custom',
        'recently_added',
        'recentlyadded',
        'unknown',
      ]) {
        expect(LibrarySortField.tryFromWireName(invalid), isNull);
        expect(
          () => LibrarySortField.fromWireName(invalid),
          throwsArgumentError,
        );
      }
      expect(
        LibrarySortDirection.values.map((d) => d.wireName).toList(),
        <String>['asc', 'desc'],
      );
      for (final direction in LibrarySortDirection.values) {
        expect(direction.wireName, direction.name);
        expect(
          LibrarySortDirection.tryFromWireName(direction.wireName),
          direction,
        );
        expect(
          LibrarySortDirection.fromWireName(direction.wireName),
          direction,
        );
      }
      for (final invalid in <String>['', 'ASC', 'ascending', 'desc ', 'up']) {
        expect(LibrarySortDirection.tryFromWireName(invalid), isNull);
        expect(
          () => LibrarySortDirection.fromWireName(invalid),
          throwsArgumentError,
        );
      }
    });

    test('parses strong If-Match version validators strictly', () {
      expect(parseVersionIfMatch('"1"'), 1);
      expect(parseVersionIfMatch('"2"'), 2);
      expect(parseVersionIfMatch('  "17"  '), 17);
      expect(parseVersionIfMatch('"999999999999999999"'), 999999999999999999);
      for (final invalid in <String?>[
        null,
        '',
        ' ',
        '1',
        ' 1 ',
        '0',
        '"0"',
        '01',
        '"01"',
        '"-1"',
        '"+1"',
        'W/"1"',
        'w/"1"',
        '*',
        '"1", "2"',
        '"abc"',
        '1.0',
        '"1',
        '1"',
        '" 1"',
        '"1 "',
        '"1111111111111111111"',
      ]) {
        expect(parseVersionIfMatch(invalid), isNull, reason: '$invalid');
      }
      // Tag-edit parsing keeps its existing bare-number compatibility.
      expect(parseTagEditIfMatch('2'), 2);
      expect(parseTagEditIfMatch('"2"'), 2);
    });
  });

  group('TrackDto', () {
    test('round-trips a full track and ignores unknown keys', () {
      final dto = TrackDto.fromJson(_fullTrackJson());
      expect(dto.trackId, 'trk-1');
      expect(dto.title, '夜曲');
      expect(dto.artist, '周杰伦');
      expect(dto.album, '十一月的萧邦');
      expect(dto.albumArtist, '周杰伦');
      expect(dto.genre, 'Pop');
      expect(dto.year, 2005);
      expect(dto.trackNumber, 1);
      expect(dto.discNumber, 1);
      expect(dto.durationMs, 226000);
      expect(dto.sampleRate, 44100);
      expect(dto.channels, 2);
      expect(dto.bitDepth, 16);
      expect(dto.coverSha256, 'a' * 64);
      expect(dto.coverMime, 'image/jpeg');
      expect(dto.isMissing, isFalse);
      expect(dto.addedAt, DateTime.utc(2026, 12, 28, 10));
      expect(dto.addedAt.isUtc, isTrue);

      final json = dto.toJson();
      expect(json.keys.toList(), <String>[
        'trackId',
        'title',
        'artist',
        'album',
        'albumArtist',
        'genre',
        'year',
        'trackNumber',
        'discNumber',
        'durationMs',
        'sampleRate',
        'channels',
        'bitDepth',
        'coverSha256',
        'coverMime',
        'isMissing',
        'addedAt',
        'updatedAt',
      ]);
      expect(json['addedAt'], '2026-12-28T10:00:00.000Z');
      expect(json['updatedAt'], '2026-12-28T10:00:01.250Z');
      expect(json.containsKey('relativePath'), isFalse);
      expect(json.containsKey('unknownKey'), isFalse);

      final reparsed = TrackDto.fromJson(jsonDecode(jsonEncode(json)));
      expect(reparsed.trackId, 'trk-1');
      expect(reparsed.artist, '周杰伦');
      expect(reparsed.year, 2005);
      expect(reparsed.coverSha256, 'a' * 64);
      expect(reparsed.addedAt, DateTime.utc(2026, 12, 28, 10));
      expect(reparsed.updatedAt, DateTime.utc(2026, 12, 28, 10, 0, 1, 250));
      expect(reparsed.toJson(), json);
    });

    test('parses timestamps with offsets and rejects non-UTC timestamps', () {
      final withOffset = TrackDto.fromJson(<String, Object?>{
        ..._fullTrackJson(),
        'addedAt': '2026-12-28T18:00:00+08:00',
        'updatedAt': '2026-12-28T05:00:00-05:00',
      });
      expect(withOffset.addedAt, DateTime.utc(2026, 12, 28, 10));
      expect(withOffset.updatedAt, DateTime.utc(2026, 12, 28, 10));
      expect(withOffset.addedAt.isUtc, isTrue);
      expect(withOffset.toJson()['addedAt'], '2026-12-28T10:00:00.000Z');
      expect(withOffset.toJson()['updatedAt'], '2026-12-28T10:00:00.000Z');
      final withMicros = TrackDto.fromJson(<String, Object?>{
        ..._fullTrackJson(),
        'updatedAt': '2026-12-28T10:00:01.123456Z',
      });
      expect(withMicros.updatedAt.millisecond, 123);
      expect(withMicros.updatedAt.microsecond, 456);
      for (final bad in <Object?>[
        '2026-12-28T10:00:00',
        '2026-12-28',
        '2026-12-28 10:00:00',
        'not-a-date',
        '',
        null,
        1700000000,
        true,
      ]) {
        expect(
          () => TrackDto.fromJson(<String, Object?>{
            ..._fullTrackJson(),
            'addedAt': bad,
          }),
          throwsFormatException,
          reason: 'addedAt=$bad',
        );
        expect(
          () => TrackDto.fromJson(<String, Object?>{
            ..._fullTrackJson(),
            'updatedAt': bad,
          }),
          throwsFormatException,
          reason: 'updatedAt=$bad',
        );
      }
    });

    test('parses a minimal track with optional fields defaulting to null', () {
      final dto = TrackDto.fromJson(<String, Object?>{
        'trackId': 'trk-min',
        'title': 'Minimal',
        'isMissing': true,
        'addedAt': '2026-12-28T10:00:00Z',
        'updatedAt': '2026-12-28T10:00:00Z',
      });
      expect(dto.trackId, 'trk-min');
      expect(dto.artist, isNull);
      expect(dto.album, isNull);
      expect(dto.albumArtist, isNull);
      expect(dto.genre, isNull);
      expect(dto.year, isNull);
      expect(dto.trackNumber, isNull);
      expect(dto.discNumber, isNull);
      expect(dto.durationMs, isNull);
      expect(dto.sampleRate, isNull);
      expect(dto.channels, isNull);
      expect(dto.bitDepth, isNull);
      expect(dto.coverSha256, isNull);
      expect(dto.coverMime, isNull);
      expect(dto.isMissing, isTrue);
      final json = dto.toJson();
      expect(json, hasLength(18));
      for (final key in <String>[
        'artist',
        'album',
        'albumArtist',
        'genre',
        'year',
        'trackNumber',
        'discNumber',
        'durationMs',
        'sampleRate',
        'channels',
        'bitDepth',
        'coverSha256',
        'coverMime',
      ]) {
        expect(json.containsKey(key), isTrue, reason: key);
        expect(json[key], isNull, reason: key);
      }
      final withNulls = TrackDto.fromJson(<String, Object?>{
        'trackId': 'trk-min',
        'title': 'Minimal',
        'artist': null,
        'year': null,
        'isMissing': true,
        'addedAt': '2026-12-28T10:00:00Z',
        'updatedAt': '2026-12-28T10:00:00Z',
      });
      expect(withNulls.artist, isNull);
      expect(withNulls.year, isNull);
    });

    test('rejects wrong types and missing required track fields', () {
      final valid = _fullTrackJson();
      for (final body in <Object?>[null, 'x', 7, <Object?>[]]) {
        expect(() => TrackDto.fromJson(body), throwsFormatException);
      }
      for (final key in <String>[
        'trackId',
        'title',
        'isMissing',
        'addedAt',
        'updatedAt',
      ]) {
        final copy = Map<String, Object?>.from(valid)..remove(key);
        expect(
          () => TrackDto.fromJson(copy),
          throwsFormatException,
          reason: 'missing $key',
        );
      }
      final replacements = <String, List<Object?>>{
        'trackId': <Object?>['', 1, null, true],
        'title': <Object?>['', 1, null, <String, Object?>{}],
        'artist': <Object?>[1, true, <Object?>[]],
        'album': <Object?>[2, <String, Object?>{}],
        'albumArtist': <Object?>[false],
        'genre': <Object?>[3],
        'year': <Object?>['2005', 2005.0, true],
        'trackNumber': <Object?>['1', 1.5],
        'discNumber': <Object?>['1'],
        'durationMs': <Object?>['226000', 1.5, false],
        'sampleRate': <Object?>['44100'],
        'channels': <Object?>['2', 2.0],
        'bitDepth': <Object?>['16'],
        'coverSha256': <Object?>['abc', 'A' * 64, 1, 'a' * 63],
        'coverMime': <Object?>[1, false],
        'isMissing': <Object?>[0, 1, 'false', null],
      };
      for (final entry in replacements.entries) {
        for (final bad in entry.value) {
          expect(
            () =>
                TrackDto.fromJson(<String, Object?>{...valid, entry.key: bad}),
            throwsFormatException,
            reason: '${entry.key}=$bad',
          );
        }
      }
    });
  });

  group('TrackPageDto and AlbumDto', () {
    test('round-trips a track page and album objects', () {
      final page = TrackPageDto.fromJson(<String, Object?>{
        'tracks': <Object?>[_fullTrackJson(), _minimalTrackJson()],
        'total': 3,
        'nextCursor': 'next-token',
        'previousCursor': 'prev-token',
        'anchorIndex': 1,
        'ignored': true,
      });
      expect(page.tracks, hasLength(2));
      expect(page.tracks.first.trackId, 'trk-1');
      expect(page.tracks.last.trackId, 'trk-min');
      expect(page.total, 3);
      expect(page.nextCursor, 'next-token');
      expect(page.previousCursor, 'prev-token');
      expect(page.anchorIndex, 1);
      final json = page.toJson();
      expect(json.keys.toList(), <String>[
        'tracks',
        'total',
        'nextCursor',
        'previousCursor',
        'anchorIndex',
      ]);
      final reparsed = TrackPageDto.fromJson(jsonDecode(jsonEncode(json)));
      expect(reparsed.tracks.map((track) => track.trackId).toList(), <String>[
        'trk-1',
        'trk-min',
      ]);
      expect(reparsed.total, 3);
      expect(reparsed.nextCursor, 'next-token');
      expect(reparsed.previousCursor, 'prev-token');
      expect(reparsed.anchorIndex, 1);
      final empty = TrackPageDto.fromJson(<String, Object?>{
        'tracks': <Object?>[],
        'total': 0,
        'nextCursor': null,
        'previousCursor': null,
        'anchorIndex': null,
      });
      expect(empty.tracks, isEmpty);
      expect(empty.nextCursor, isNull);
      expect(empty.previousCursor, isNull);
      expect(empty.anchorIndex, isNull);
      final minimal = TrackPageDto.fromJson(<String, Object?>{
        'tracks': <Object?>[],
        'total': 7,
      });
      expect(minimal.nextCursor, isNull);
      expect(minimal.previousCursor, isNull);
      expect(minimal.anchorIndex, isNull);
      expect(minimal.toJson(), <String, Object?>{
        'tracks': <Object?>[],
        'total': 7,
        'nextCursor': null,
        'previousCursor': null,
        'anchorIndex': null,
      });

      final album = AlbumDto.fromJson(<String, Object?>{
        'album': '十一月的萧邦',
        'albumArtist': '周杰伦',
        'trackCount': 12,
        'year': 2005,
        'coverSha256': 'b' * 64,
        'coverMime': 'image/jpeg',
        'ignored': 1,
      });
      expect(album.toJson(), <String, Object?>{
        'album': '十一月的萧邦',
        'albumArtist': '周杰伦',
        'trackCount': 12,
        'year': 2005,
        'coverSha256': 'b' * 64,
        'coverMime': 'image/jpeg',
      });
      final reparsedAlbum = AlbumDto.fromJson(
        jsonDecode(jsonEncode(album.toJson())),
      );
      expect(reparsedAlbum.album, '十一月的萧邦');
      expect(reparsedAlbum.albumArtist, '周杰伦');
      expect(reparsedAlbum.trackCount, 12);
      expect(reparsedAlbum.year, 2005);
      expect(reparsedAlbum.coverSha256, 'b' * 64);
      expect(reparsedAlbum.coverMime, 'image/jpeg');
      final noAlbum = AlbumDto.fromJson(<String, Object?>{'trackCount': 0});
      expect(noAlbum.album, isNull);
      expect(noAlbum.albumArtist, isNull);
      expect(noAlbum.year, isNull);
      expect(noAlbum.coverSha256, isNull);
      expect(noAlbum.coverMime, isNull);
      expect(noAlbum.toJson(), <String, Object?>{
        'album': null,
        'albumArtist': null,
        'trackCount': 0,
        'year': null,
        'coverSha256': null,
        'coverMime': null,
      });
    });

    test('rejects malformed pages and albums', () {
      for (final bad in <Object?>[
        null,
        'x',
        <Object?>[],
        <String, Object?>{'total': 0},
        <String, Object?>{"tracks": <Object?>[], 'total': -1},
        <String, Object?>{'tracks': <Object?>[], 'total': '0'},
        <String, Object?>{'tracks': 'x', 'total': 0},
        <String, Object?>{
          'tracks': <Object?>[<String, Object?>{}],
          'total': 0,
        },
        <String, Object?>{'tracks': <Object?>[], 'total': 0, 'nextCursor': 1},
        <String, Object?>{'tracks': <Object?>[], 'total': 0, 'nextCursor': ''},
        <String, Object?>{
          'tracks': <Object?>[],
          'total': 0,
          'previousCursor': false,
        },
        <String, Object?>{'tracks': <Object?>[], 'total': 0, 'anchorIndex': -1},
        <String, Object?>{
          'tracks': <Object?>[],
          'total': 0,
          'anchorIndex': '1',
        },
      ]) {
        expect(
          () => TrackPageDto.fromJson(bad),
          throwsFormatException,
          reason: '$bad',
        );
      }
      for (final bad in <Object?>[
        null,
        'x',
        <Object?>[],
        <String, Object?>{},
        <String, Object?>{'trackCount': -1},
        <String, Object?>{'trackCount': '1'},
        <String, Object?>{'trackCount': 1, 'album': 2},
        <String, Object?>{'trackCount': 1, 'albumArtist': 2},
        <String, Object?>{'trackCount': 1, 'year': '2005'},
        <String, Object?>{'trackCount': 1, 'coverSha256': 'abc'},
        <String, Object?>{'trackCount': 1, 'coverMime': 1},
      ]) {
        expect(
          () => AlbumDto.fromJson(bad),
          throwsFormatException,
          reason: '$bad',
        );
      }
    });
  });

  group('Playlist DTOs', () {
    test('round-trips playlist summary, item and detail', () {
      final summary = PlaylistSummaryDto.fromJson(<String, Object?>{
        ..._summaryJson(),
        'ignored': 1,
      });
      expect(summary.id, 'pl-1');
      expect(summary.name, '跑步');
      expect(summary.description, '晨跑歌单');
      expect(summary.version, 2);
      expect(summary.createdAt, DateTime.utc(2026, 12, 28, 11));
      expect(summary.updatedAt, DateTime.utc(2026, 12, 28, 11, 30));
      expect(summary.trackCount, 2);
      final summaryJson = summary.toJson();
      expect(summaryJson.keys.toList(), <String>[
        'id',
        'name',
        'description',
        'version',
        'createdAt',
        'updatedAt',
        'trackCount',
      ]);
      expect(summaryJson['createdAt'], '2026-12-28T11:00:00.000Z');
      expect(summaryJson['updatedAt'], '2026-12-28T11:30:00.000Z');
      expect(
        PlaylistSummaryDto.fromJson(
          jsonDecode(jsonEncode(summaryJson)),
        ).toJson(),
        summaryJson,
      );

      final detail = PlaylistDetailDto.fromJson(
        jsonDecode(jsonEncode(_detailJson())),
      );
      expect(detail.id, 'pl-1');
      expect(detail.name, '跑步');
      expect(detail.description, '晨跑歌单');
      expect(detail.version, 2);
      expect(detail.trackCount, 2);
      expect(detail.createdAt, DateTime.utc(2026, 12, 28, 11));
      expect(detail.updatedAt, DateTime.utc(2026, 12, 28, 11, 30));
      expect(detail.items, hasLength(2));
      expect(detail.items[0].trackId, 'trk-1');
      expect(detail.items[0].position, 0);
      expect(detail.items[0].track!.title, '夜曲');
      expect(detail.items[0].track!.isMissing, isFalse);
      expect(detail.items[1].trackId, 'trk-gone');
      expect(detail.items[1].position, 1);
      expect(detail.items[1].track, isNull);
      final detailJson = detail.toJson();
      expect(detailJson.keys.toList(), <String>[
        'id',
        'name',
        'description',
        'version',
        'createdAt',
        'updatedAt',
        'trackCount',
        'items',
      ]);
      final reparsed = PlaylistDetailDto.fromJson(
        jsonDecode(jsonEncode(detailJson)),
      );
      expect(reparsed.toJson(), detailJson);
      expect(reparsed.items[1].toJson()['track'], isNull);

      final minimalItem = PlaylistItemDto.fromJson(<String, Object?>{
        'trackId': 'trk-x',
        'position': 5,
      });
      expect(minimalItem.track, isNull);
      expect(minimalItem.toJson(), <String, Object?>{
        'trackId': 'trk-x',
        'position': 5,
        'track': null,
      });
      final missingTrack = PlaylistItemDto.fromJson(<String, Object?>{
        'trackId': 'trk-missing',
        'position': 0,
        'track': <String, Object?>{
          ..._minimalTrackJson(),
          'trackId': 'trk-missing',
          'isMissing': true,
        },
      });
      expect(missingTrack.track!.isMissing, isTrue);
    });

    test('rejects malformed playlist responses', () {
      for (final body in <Object?>[null, 'x', 7, <Object?>[]]) {
        expect(() => PlaylistSummaryDto.fromJson(body), throwsFormatException);
        expect(() => PlaylistDetailDto.fromJson(body), throwsFormatException);
        expect(() => PlaylistItemDto.fromJson(body), throwsFormatException);
      }
      final summary = _summaryJson();
      for (final key in summary.keys) {
        final copy = Map<String, Object?>.from(summary)..remove(key);
        expect(
          () => PlaylistSummaryDto.fromJson(copy),
          throwsFormatException,
          reason: 'missing $key',
        );
      }
      final replacements = <String, List<Object?>>{
        'id': <Object?>['', 1, null],
        'name': <Object?>['', 1, null],
        'description': <Object?>[1, null, true],
        'version': <Object?>[0, '2', 1.5, null],
        'createdAt': <Object?>['2026-12-28T11:00:00', 1, null],
        'updatedAt': <Object?>['not-a-date', null],
        'trackCount': <Object?>[-1, '2', null],
      };
      for (final entry in replacements.entries) {
        for (final bad in entry.value) {
          expect(
            () => PlaylistSummaryDto.fromJson(<String, Object?>{
              ...summary,
              entry.key: bad,
            }),
            throwsFormatException,
            reason: '${entry.key}=$bad',
          );
        }
      }
      final detail = _detailJson();
      for (final bad in <Object?>[
        null,
        'x',
        7,
        <String, Object?>{'x': 1},
      ]) {
        expect(
          () => PlaylistDetailDto.fromJson(<String, Object?>{
            ...detail,
            'items': bad,
          }),
          throwsFormatException,
          reason: 'items=$bad',
        );
      }
      final missingItems = Map<String, Object?>.from(detail)..remove('items');
      expect(
        () => PlaylistDetailDto.fromJson(missingItems),
        throwsFormatException,
      );
      expect(
        () => PlaylistDetailDto.fromJson(<String, Object?>{
          ...detail,
          'items': <Object?>[<String, Object?>{}],
        }),
        throwsFormatException,
      );
      expect(
        () => PlaylistDetailDto.fromJson(<String, Object?>{
          ...detail,
          'name': '',
        }),
        throwsFormatException,
      );
      expect(
        () => PlaylistDetailDto.fromJson(<String, Object?>{
          ...detail,
          'version': 0,
        }),
        throwsFormatException,
      );
      for (final bad in <Object?>[
        <String, Object?>{},
        <String, Object?>{'trackId': 'trk-1'},
        <String, Object?>{'position': 0},
        <String, Object?>{'trackId': '', 'position': 0},
        <String, Object?>{'trackId': 1, 'position': 0},
        <String, Object?>{'trackId': 'trk-1', 'position': -1},
        <String, Object?>{'trackId': 'trk-1', 'position': '0'},
        <String, Object?>{'trackId': 'trk-1', 'position': 0, 'track': 'x'},
        <String, Object?>{
          'trackId': 'trk-1',
          'position': 0,
          'track': <String, Object?>{},
        },
      ]) {
        expect(
          () => PlaylistItemDto.fromJson(bad),
          throwsFormatException,
          reason: '$bad',
        );
      }
    });
  });

  group('Playlist request DTOs', () {
    test('parses create requests with optional fields', () {
      final full = PlaylistCreateRequest.fromJson(<String, Object?>{
        'name': ' 跑步 ',
        'description': ' 晨跑 ',
        'trackIds': <Object?>['trk-2', 'trk-1', 'trk-2'],
        'ignored': true,
      });
      expect(full.name, ' 跑步 ');
      expect(full.description, ' 晨跑 ');
      expect(full.trackIds, <String>['trk-2', 'trk-1', 'trk-2']);
      expect(full.toJson(), <String, Object?>{
        'name': ' 跑步 ',
        'description': ' 晨跑 ',
        'trackIds': <String>['trk-2', 'trk-1', 'trk-2'],
      });
      final minimal = PlaylistCreateRequest.fromJson(<String, Object?>{
        'name': '空歌单',
      });
      expect(minimal.description, isNull);
      expect(minimal.trackIds, isNull);
      expect(minimal.toJson(), <String, Object?>{'name': '空歌单'});
      final nulls = PlaylistCreateRequest.fromJson(<String, Object?>{
        'name': '',
        'description': null,
        'trackIds': null,
      });
      expect(nulls.name, '');
      expect(nulls.description, isNull);
      expect(nulls.trackIds, isNull);
      final emptyLists = PlaylistCreateRequest.fromJson(<String, Object?>{
        'name': 'x',
        'description': '',
        'trackIds': <Object?>[],
      });
      expect(emptyLists.description, '');
      expect(emptyLists.trackIds, isEmpty);
      expect(emptyLists.toJson(), <String, Object?>{
        'name': 'x',
        'description': '',
        'trackIds': <String>[],
      });
      expect(
        jsonEncode(emptyLists.toJson()),
        '{"name":"x","description":"","trackIds":[]}',
      );
    });

    test('parses update and items requests strictly', () {
      final update = PlaylistUpdateRequest.fromJson(<String, Object?>{
        'name': '新名字',
        'description': '',
        'extra': 1,
      });
      expect(update.name, '新名字');
      expect(update.description, '');
      expect(update.toJson(), <String, Object?>{
        'name': '新名字',
        'description': '',
      });
      final add = PlaylistItemsRequest.fromJson(<String, Object?>{
        'trackIds': <Object?>['a', 'b', 'a'],
        'extra': true,
      });
      expect(add.trackIds, <String>['a', 'b', 'a']);
      expect(add.toJson(), <String, Object?>{
        'trackIds': <String>['a', 'b', 'a'],
      });
      final removeEmpty = PlaylistItemsRequest.fromJson(<String, Object?>{
        'trackIds': <Object?>[],
      });
      expect(removeEmpty.trackIds, isEmpty);
      expect(removeEmpty.toJson(), <String, Object?>{'trackIds': <String>[]});
    });

    test('rejects malformed request bodies', () {
      for (final body in <Object?>[null, 'x', 7, <Object?>[]]) {
        expect(
          () => PlaylistCreateRequest.fromJson(body),
          throwsFormatException,
        );
        expect(
          () => PlaylistUpdateRequest.fromJson(body),
          throwsFormatException,
        );
        expect(
          () => PlaylistItemsRequest.fromJson(body),
          throwsFormatException,
        );
      }
      for (final bad in <Object?>[
        <String, Object?>{},
        <String, Object?>{'name': 1},
        <String, Object?>{'name': null},
        <String, Object?>{'name': 'x', 'description': 1},
        <String, Object?>{'name': 'x', 'description': true},
        <String, Object?>{'name': 'x', 'trackIds': 'trk-1'},
        <String, Object?>{
          'name': 'x',
          'trackIds': <Object?>['trk-1', 2],
        },
        <String, Object?>{
          'name': 'x',
          'trackIds': <Object?>[null],
        },
        <String, Object?>{
          'name': 'x',
          'trackIds': <String, Object?>{'a': 'b'},
        },
      ]) {
        expect(
          () => PlaylistCreateRequest.fromJson(bad),
          throwsFormatException,
          reason: '$bad',
        );
      }
      for (final bad in <Object?>[
        <String, Object?>{},
        <String, Object?>{'name': 'x'},
        <String, Object?>{'description': 'y'},
        <String, Object?>{'name': 'x', 'description': null},
        <String, Object?>{'name': 1, 'description': 'y'},
        <String, Object?>{'name': 'x', 'description': 2},
      ]) {
        expect(
          () => PlaylistUpdateRequest.fromJson(bad),
          throwsFormatException,
          reason: '$bad',
        );
      }
      for (final bad in <Object?>[
        <String, Object?>{},
        <String, Object?>{'trackIds': null},
        <String, Object?>{'trackIds': 'trk-1'},
        <String, Object?>{'trackIds': 1},
        <String, Object?>{
          'trackIds': <Object?>['a', 2],
        },
        <String, Object?>{
          'trackIds': <String, Object?>{'a': 'b'},
        },
      ]) {
        expect(
          () => PlaylistItemsRequest.fromJson(bad),
          throwsFormatException,
          reason: '$bad',
        );
      }
    });
  });

  group('S3-02 error responses', () {
    test('parses a 412 envelope with the latest playlist detail', () {
      final body = <String, Object?>{
        'error': <String, Object?>{
          'code': 'PRECONDITION_FAILED',
          'message': 'The playlist version is stale.',
        },
        'current': _detailJson(),
      };
      final decoded = jsonDecode(jsonEncode(body)) as Map<String, Object?>;
      final envelope = ApiErrorEnvelope.fromJson(decoded);
      expect(envelope.code, ApiErrorCodes.preconditionFailed);
      expect(envelope.message, 'The playlist version is stale.');
      final current = PlaylistDetailDto.fromJson(decoded['current']);
      expect(current.id, 'pl-1');
      expect(current.version, 2);
      expect(current.items, hasLength(2));
      expect(current.items.first.track!.trackId, 'trk-1');
    });
  });
}
