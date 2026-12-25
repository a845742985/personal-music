import 'dart:io';

import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import 'library_test_utils.dart';
import 'query_test_utils.dart';

Future<QueryFixture> _seedLocateFixture() {
  final metadata = <String, AudioMetadata>{};
  for (var index = 1; index <= 15; index++) {
    final number = index.toString().padLeft(2, '0');
    metadata['s$number.mp3'] = meta(
      'Song $number',
      artist: index.isEven ? 'Rock' : 'Jazz',
    );
  }
  return createQueryFixture(metadata);
}

Future<Map<String, LibraryTrack>> _tracksByTitle(QueryFixture q) async {
  return <String, LibraryTrack>{
    for (final track in await q.store.listTracks()) track.title: track,
  };
}

TrackQuery _titleQuery({
  String? search,
  SortDirection direction = SortDirection.asc,
}) {
  return TrackQuery(
    search: search,
    sort: TrackSort(field: TrackSortField.title, direction: direction),
  );
}

List<String> _pageTitles(TrackPage page) {
  return page.tracks.map((track) => track.title).toList(growable: false);
}

Future<Map<String, AudioMetadata>> _albumMetadata({
  bool withCovers = false,
}) async {
  return <String, AudioMetadata>{
    'a01.mp3': meta('Blue', album: 'Album 2', albumArtist: 'Artist A'),
    'a02.mp3': meta(
      'Red',
      album: 'Album 2',
      albumArtist: 'Artist A',
      year: 1999,
      coverBytes: withCovers ? testBytes(24, seed: 3) : null,
      coverMime: withCovers ? 'image/png' : null,
    ),
    'a03.mp3': meta(
      'Green',
      album: 'Album 2',
      albumArtist: 'Artist A',
      year: 2020,
      coverBytes: withCovers ? testBytes(30, seed: 4) : null,
      coverMime: withCovers ? 'image/jpeg' : null,
    ),
    'a04.mp3': meta(
      'Four',
      album: 'Album 10',
      albumArtist: 'Artist A',
      year: 2010,
    ),
    'a05.mp3': meta('Five', album: 'Album 10', albumArtist: 'Artist A'),
    'a06.mp3': meta('Six', album: '专辑 2', albumArtist: 'Artist B', year: 2005),
    'a07.mp3': meta('Seven', album: '专辑 10', albumArtist: 'Artist B'),
    'a08.mp3': meta(
      'Eight',
      album: 'Album 2',
      albumArtist: 'Artist B',
      coverBytes: withCovers ? testBytes(36, seed: 5) : null,
      coverMime: withCovers ? 'image/jpeg' : null,
    ),
    'a09.mp3': meta('Nine', albumArtist: 'Artist A', year: 1998),
    'a10.mp3': meta('Ten', album: ''),
    'a11.mp3': meta('Eleven', albumArtist: ''),
  };
}

void main() {
  test('locateTrack centers the target and exposes accurate cursors', () async {
    final q = await _seedLocateFixture();
    final byTitle = await _tracksByTitle(q);
    final target = byTitle['Song 08']!;
    final query = _titleQuery();

    final page = await q.store.locateTrack(
      trackId: target.id,
      query: query,
      limit: 5,
    );
    expect(page.total, 15);
    expect(_pageTitles(page), <String>[
      'Song 06',
      'Song 07',
      'Song 08',
      'Song 09',
      'Song 10',
    ]);
    expect(page.anchorIndex, 2);
    expect(page.tracks[page.anchorIndex!].id, target.id);
    expect(page.previousCursor, isNotNull);
    expect(page.nextCursor, isNotNull);

    final previous = await q.store.queryTracks(
      query: query,
      limit: 5,
      cursor: page.previousCursor,
      backward: true,
    );
    expect(_pageTitles(previous), <String>[
      'Song 01',
      'Song 02',
      'Song 03',
      'Song 04',
      'Song 05',
    ]);
    expect(previous.previousCursor, isNull);
    expect(previous.nextCursor, isNotNull);

    final next = await q.store.queryTracks(
      query: query,
      limit: 5,
      cursor: page.nextCursor,
    );
    expect(_pageTitles(next), <String>[
      'Song 11',
      'Song 12',
      'Song 13',
      'Song 14',
      'Song 15',
    ]);
    expect(next.previousCursor, isNotNull);
    expect(next.nextCursor, isNull);

    final descPage = await q.store.locateTrack(
      trackId: target.id,
      query: _titleQuery(direction: SortDirection.desc),
      limit: 5,
    );
    expect(descPage.total, 15);
    expect(_pageTitles(descPage), <String>[
      'Song 10',
      'Song 09',
      'Song 08',
      'Song 07',
      'Song 06',
    ]);
    expect(descPage.anchorIndex, 2);
    expect(descPage.tracks[descPage.anchorIndex!].id, target.id);
  });

  test(
    'locateTrack returns full pages near edges and smaller pages as needed',
    () async {
      final q = await _seedLocateFixture();
      final byTitle = await _tracksByTitle(q);
      final query = _titleQuery();
      final expectations = <String, (List<String>, int, bool, bool)>{
        'Song 01': (
          <String>['Song 01', 'Song 02', 'Song 03', 'Song 04', 'Song 05'],
          0,
          false,
          true,
        ),
        'Song 02': (
          <String>['Song 01', 'Song 02', 'Song 03', 'Song 04', 'Song 05'],
          1,
          false,
          true,
        ),
        'Song 14': (
          <String>['Song 11', 'Song 12', 'Song 13', 'Song 14', 'Song 15'],
          3,
          true,
          false,
        ),
        'Song 15': (
          <String>['Song 11', 'Song 12', 'Song 13', 'Song 14', 'Song 15'],
          4,
          true,
          false,
        ),
      };
      for (final entry in expectations.entries) {
        final expected = entry.value;
        final page = await q.store.locateTrack(
          trackId: byTitle[entry.key]!.id,
          query: query,
          limit: 5,
        );
        expect(page.tracks, hasLength(5), reason: entry.key);
        expect(_pageTitles(page), expected.$1, reason: entry.key);
        expect(page.anchorIndex, expected.$2, reason: entry.key);
        expect(page.previousCursor != null, expected.$3, reason: entry.key);
        expect(page.nextCursor != null, expected.$4, reason: entry.key);
        expect(page.total, 15);
      }

      final wide = await q.store.locateTrack(
        trackId: byTitle['Song 08']!.id,
        query: query,
        limit: 50,
      );
      expect(_pageTitles(wide), <String>[
        for (var index = 1; index <= 15; index++)
          'Song ${index.toString().padLeft(2, '0')}',
      ]);
      expect(wide.anchorIndex, 7);
      expect(wide.previousCursor, isNull);
      expect(wide.nextCursor, isNull);
      expect(wide.total, 15);

      final single = await q.store.locateTrack(
        trackId: byTitle['Song 08']!.id,
        query: query,
        limit: 1,
      );
      expect(_pageTitles(single), <String>['Song 08']);
      expect(single.anchorIndex, 0);
      expect(single.previousCursor, isNotNull);
      expect(single.nextCursor, isNotNull);
    },
  );

  test(
    'locateTrack respects search, excluded targets, and unknown ids',
    () async {
      final q = await _seedLocateFixture();
      final byTitle = await _tracksByTitle(q);
      final query = _titleQuery(search: 'rock');
      expect(await q.store.countTracks(search: 'rock'), 7);

      final inside = await q.store.locateTrack(
        trackId: byTitle['Song 08']!.id,
        query: query,
        limit: 5,
      );
      expect(inside.total, 7);
      expect(_pageTitles(inside), <String>[
        'Song 04',
        'Song 06',
        'Song 08',
        'Song 10',
        'Song 12',
      ]);
      expect(inside.anchorIndex, 2);
      expect(inside.tracks.every((track) => track.artist == 'Rock'), isTrue);
      expect(inside.previousCursor, isNotNull);
      expect(inside.nextCursor, isNotNull);

      final first = await q.store.locateTrack(
        trackId: byTitle['Song 02']!.id,
        query: query,
        limit: 5,
      );
      expect(_pageTitles(first), <String>[
        'Song 02',
        'Song 04',
        'Song 06',
        'Song 08',
        'Song 10',
      ]);
      expect(first.anchorIndex, 0);
      expect(first.previousCursor, isNull);
      expect(first.nextCursor, isNotNull);

      final last = await q.store.locateTrack(
        trackId: byTitle['Song 14']!.id,
        query: query,
        limit: 5,
      );
      expect(_pageTitles(last), <String>[
        'Song 06',
        'Song 08',
        'Song 10',
        'Song 12',
        'Song 14',
      ]);
      expect(last.anchorIndex, 4);
      expect(last.previousCursor, isNotNull);
      expect(last.nextCursor, isNull);

      final excluded = await q.store.locateTrack(
        trackId: byTitle['Song 07']!.id,
        query: query,
        limit: 5,
      );
      expect(excluded.tracks, isEmpty);
      expect(excluded.total, 7);
      expect(excluded.anchorIndex, isNull);
      expect(excluded.previousCursor, isNull);
      expect(excluded.nextCursor, isNull);

      final unknown = await q.store.locateTrack(
        trackId: 'unknown-track-id',
        query: _titleQuery(),
        limit: 5,
      );
      expect(unknown.tracks, isEmpty);
      expect(unknown.total, 15);
      expect(unknown.anchorIndex, isNull);
      expect(unknown.previousCursor, isNull);
      expect(unknown.nextCursor, isNull);

      final noMatches = await q.store.locateTrack(
        trackId: byTitle['Song 08']!.id,
        query: _titleQuery(search: 'no-such-match'),
        limit: 5,
      );
      expect(noMatches.tracks, isEmpty);
      expect(noMatches.total, 0);
      expect(noMatches.anchorIndex, isNull);
    },
  );

  test('locateTrack works with missing numeric sort keys', () async {
    final q = await createQueryFixture(<String, AudioMetadata>{
      'a.mp3': meta('A', year: 2000),
      'b.mp3': meta('B'),
      'c.mp3': meta('C', year: 2010),
      'd.mp3': meta('D'),
      'e.mp3': meta('E', year: 1990),
    });
    final query = TrackQuery(
      sort: TrackSort(field: TrackSortField.year, direction: SortDirection.asc),
    );
    final full = await q.store.queryTracks(query: query, limit: 200);
    expect(full.tracks, hasLength(5));
    expect(full.tracks.sublist(0, 3).map((track) => track.title), <String>[
      'E',
      'A',
      'C',
    ]);
    expect(full.tracks[3].year, isNull);
    expect(full.tracks[4].year, isNull);

    final target = full.tracks[3];
    final page = await q.store.locateTrack(
      trackId: target.id,
      query: query,
      limit: 3,
    );
    expect(page.total, 5);
    expect(page.tracks, hasLength(3));
    expect(page.anchorIndex, isNotNull);
    expect(page.tracks[page.anchorIndex!].id, target.id);
    final start = full.tracks.indexWhere(
      (track) => track.id == page.tracks.first.id,
    );
    expect(start, greaterThanOrEqualTo(0));
    expect(
      page.tracks.map((track) => track.id),
      full.tracks.sublist(start, start + 3).map((track) => track.id),
    );
    expect(page.previousCursor, isNotNull);
    final previous = await q.store.queryTracks(
      query: query,
      limit: 3,
      cursor: page.previousCursor,
      backward: true,
    );
    expect(
      previous.tracks.map((track) => track.id),
      full.tracks.sublist(0, start).map((track) => track.id),
    );
    expect(previous.previousCursor, isNull);
    expect(previous.nextCursor, isNotNull);
  });

  test(
    'listAlbums groups, includes missing tracks, and sorts naturally',
    () async {
      final q = await createQueryFixture(await _albumMetadata());
      await File(q.f.absolutePath('a05.mp3')).delete();
      final scan = await q.rescan();
      expect(scan.missing, 1);
      final tracks = await q.store.listTracks();
      expect(
        tracks.firstWhere((track) => track.relativePath == 'a05.mp3').isMissing,
        isTrue,
      );
      final albums = await q.store.listAlbums();
      expect(
        albums.map((a) => [a.album, a.albumArtist, a.trackCount]).toList(),
        <List<Object?>>[
          <Object?>['Album 2', 'Artist A', 3],
          <Object?>['Album 2', 'Artist B', 1],
          <Object?>['Album 10', 'Artist A', 2],
          <Object?>['专辑 2', 'Artist B', 1],
          <Object?>['专辑 10', 'Artist B', 1],
          <Object?>[null, 'Artist A', 1],
          <Object?>[null, null, 2],
        ],
      );
    },
  );

  test(
    'listAlbums picks deterministic cover/year and keeps them for missing rows',
    () async {
      final q = await createQueryFixture(
        await _albumMetadata(withCovers: true),
      );
      final tracks = <String, LibraryTrack>{
        for (final track in await q.store.listTracks())
          track.relativePath: track,
      };
      final albums = await q.store.listAlbums();
      expect(albums, hasLength(7));
      final withCover = albums.firstWhere(
        (album) => album.album == 'Album 2' && album.albumArtist == 'Artist A',
      );
      expect(withCover.trackCount, 3);
      expect(withCover.coverRelPath, isNotNull);
      expect(withCover.coverRelPath, tracks['a02.mp3']!.coverRelPath);
      expect(withCover.coverMime, 'image/png');
      expect(withCover.year, 1999);
      expect(tracks['a01.mp3']!.coverRelPath, isNull);
      expect(
        tracks['a03.mp3']!.coverRelPath,
        isNot(tracks['a02.mp3']!.coverRelPath),
      );

      final otherArtist = albums.firstWhere(
        (album) => album.album == 'Album 2' && album.albumArtist == 'Artist B',
      );
      expect(otherArtist.trackCount, 1);
      expect(otherArtist.coverRelPath, tracks['a08.mp3']!.coverRelPath);
      expect(otherArtist.coverMime, 'image/jpeg');
      expect(otherArtist.year, isNull);

      final noCover = albums.firstWhere(
        (album) => album.album == 'Album 10' && album.albumArtist == 'Artist A',
      );
      expect(noCover.trackCount, 2);
      expect(noCover.coverRelPath, isNull);
      expect(noCover.coverMime, isNull);
      expect(noCover.year, 2010);

      await File(q.f.absolutePath('a02.mp3')).delete();
      await q.rescan();
      final albumsAfter = await q.store.listAlbums();
      final withCoverAfter = albumsAfter.firstWhere(
        (album) => album.album == 'Album 2' && album.albumArtist == 'Artist A',
      );
      expect(withCoverAfter.trackCount, 3);
      expect(withCoverAfter.coverRelPath, withCover.coverRelPath);
      expect(withCoverAfter.coverMime, 'image/png');
      expect(withCoverAfter.year, 1999);
      final afterTracks = await q.store.listTracks();
      expect(
        afterTracks
            .firstWhere((track) => track.relativePath == 'a02.mp3')
            .isMissing,
        isTrue,
      );
    },
  );

  test('listAlbums is empty for an empty library', () async {
    final q = await createQueryFixture();
    expect(await q.store.listAlbums(), isEmpty);
  });
}
