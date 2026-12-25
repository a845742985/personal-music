import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import 'query_test_utils.dart';

Future<TrackPage> _query(
  QueryFixture fixture,
  TrackSortField field,
  SortDirection direction, {
  String? search,
  int limit = 50,
}) {
  return fixture.store.queryTracks(
    query: TrackQuery(
      search: search,
      sort: TrackSort(field: field, direction: direction),
    ),
    limit: limit,
  );
}

void main() {
  test('custom sort follows manual order and ignores direction', () async {
    final q = await createQueryFixture(<String, AudioMetadata>{
      'b.mp3': meta('B'),
      'a.mp3': meta('A'),
      'd.flac': meta('D'),
      'c.wav': meta('C'),
    });
    final manual = await q.store.loadManualOrder();
    expect(manual.orderRevision, 0);
    expect(manual.tracks.map((track) => track.relativePath), <String>[
      'a.mp3',
      'b.mp3',
      'c.wav',
      'd.flac',
    ]);

    for (final direction in SortDirection.values) {
      final page = await _query(q, TrackSortField.custom, direction);
      expect(page.total, 4);
      expect(page.anchorIndex, isNull);
      expect(page.nextCursor, isNull);
      expect(page.previousCursor, isNull);
      expect(page.tracks.map((track) => track.relativePath), <String>[
        'a.mp3',
        'b.mp3',
        'c.wav',
        'd.flac',
      ], reason: direction.name);
    }
  });

  test(
    'title sort is natural, case/width-insensitive, and pinyin-aware',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'f1.mp3': meta('曲 10'),
        'f2.mp3': meta('曲 2'),
        'f3.mp3': meta('Apple'),
        'f4.mp3': meta('ＢＡＮＡＮＡ'),
        'f5.mp3': meta('北京'),
        'f6.mp3': meta('上海'),
        'f7.mp3': meta('成都'),
        'f8.mp3': meta('重庆'),
        'f9.mp3': meta('  Apple   Pie '),
      });
      const expected = <String>[
        'f3.mp3', // Apple
        'f9.mp3', // Apple Pie
        'f4.mp3', // BANANA
        'f5.mp3', // beijing
        'f7.mp3', // chengdu
        'f8.mp3', // chongqing
        'f2.mp3', // 曲 2
        'f1.mp3', // 曲 10
        'f6.mp3', // shanghai
      ];
      final asc = await _query(q, TrackSortField.title, SortDirection.asc);
      expect(asc.total, 9);
      expect(asc.tracks.map((track) => track.relativePath), expected);
      final desc = await _query(q, TrackSortField.title, SortDirection.desc);
      expect(desc.tracks.map((track) => track.relativePath), expected.reversed);
    },
  );

  test('equal title keys tie-break by id following the direction', () async {
    final q = await createQueryFixture(<String, AudioMetadata>{
      'f1.mp3': meta('Same'),
      'f2.mp3': meta('same'),
      'f3.mp3': meta('ＳＡＭＥ'),
      'f4.mp3': meta('  same  '),
    });
    final all = await q.store.listTracks();
    final ids = all.map((track) => track.id).toList()..sort();
    final idToPath = <String, String>{
      for (final track in all) track.id: track.relativePath,
    };
    final asc = await _query(q, TrackSortField.title, SortDirection.asc);
    expect(asc.tracks.map((track) => track.id), ids);
    expect(
      asc.tracks.map((track) => track.relativePath),
      ids.map((id) => idToPath[id]!),
    );
    final desc = await _query(q, TrackSortField.title, SortDirection.desc);
    expect(desc.tracks.map((track) => track.id), ids.reversed);
  });

  test('artist and album sorts use normalized keys and empty values', () async {
    final q = await createQueryFixture(<String, AudioMetadata>{
      'a.mp3': meta('A'),
      'b.mp3': meta('B', artist: 'Ｚｅｄ', album: 'Music 10'),
      'c.mp3': meta('C', artist: 'alpha', album: 'Music 2'),
      'd.mp3': meta('D', artist: '', album: ''),
      'e.mp3': meta('E', artist: 'Beta', album: '专辑 10'),
      'f.mp3': meta('F', artist: 'Gamma', album: '专辑 2'),
    });
    final all = await q.store.listTracks();
    final idToPath = <String, String>{
      for (final track in all) track.id: track.relativePath,
    };
    final emptyIds = <String>[
      for (final track in all)
        if (track.artist == null || track.artist == '') track.id,
    ]..sort();

    final artistAsc = await _query(q, TrackSortField.artist, SortDirection.asc);
    expect(artistAsc.tracks.map((track) => track.relativePath), <String>[
      ...emptyIds.map((id) => idToPath[id]!),
      'c.mp3',
      'e.mp3',
      'f.mp3',
      'b.mp3',
    ]);

    final artistDesc = await _query(
      q,
      TrackSortField.artist,
      SortDirection.desc,
    );
    expect(artistDesc.tracks.map((track) => track.relativePath), <String>[
      'b.mp3',
      'f.mp3',
      'e.mp3',
      'c.mp3',
      ...emptyIds.reversed.map((id) => idToPath[id]!),
    ]);

    final albumAsc = await _query(q, TrackSortField.album, SortDirection.asc);
    expect(albumAsc.tracks.map((track) => track.relativePath), <String>[
      ...emptyIds.map((id) => idToPath[id]!),
      'c.mp3', // music 000000000002
      'b.mp3', // music 000000000010
      'f.mp3', // zhuanji 000000000002
      'e.mp3', // zhuanji 000000000010
    ]);

    final albumDesc = await _query(q, TrackSortField.album, SortDirection.desc);
    expect(albumDesc.tracks.map((track) => track.relativePath), <String>[
      'e.mp3',
      'f.mp3',
      'b.mp3',
      'c.mp3',
      ...emptyIds.reversed.map((id) => idToPath[id]!),
    ]);
  });

  test(
    'year and duration put missing values last in both directions',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('A', year: 2000, durationMs: 100),
        'b.mp3': meta('B', year: 2010, durationMs: 200),
        'c.mp3': meta('C', year: 2000),
        'd.mp3': meta('D', durationMs: 300),
        'e.mp3': meta('E', durationMs: 50),
      });
      final all = await q.store.listTracks();
      final byPath = <String, LibraryTrack>{
        for (final track in all) track.relativePath: track,
      };
      List<String> sortedByTrackId(
        List<String> paths, {
        bool descending = false,
      }) {
        final result = paths.toList()
          ..sort((a, b) {
            final byId = byPath[a]!.id.compareTo(byPath[b]!.id);
            return descending ? -byId : byId;
          });
        return result;
      }

      final yearAsc = await _query(q, TrackSortField.year, SortDirection.asc);
      expect(yearAsc.tracks.map((track) => track.relativePath), <String>[
        ...sortedByTrackId(<String>['a.mp3', 'c.mp3']),
        'b.mp3',
        ...sortedByTrackId(<String>['d.mp3', 'e.mp3']),
      ]);

      final yearDesc = await _query(q, TrackSortField.year, SortDirection.desc);
      expect(yearDesc.tracks.map((track) => track.relativePath), <String>[
        'b.mp3',
        ...sortedByTrackId(<String>['a.mp3', 'c.mp3'], descending: true),
        ...sortedByTrackId(<String>['d.mp3', 'e.mp3'], descending: true),
      ]);

      final durationAsc = await _query(
        q,
        TrackSortField.duration,
        SortDirection.asc,
      );
      expect(durationAsc.tracks.map((track) => track.relativePath), <String>[
        'e.mp3',
        'a.mp3',
        'b.mp3',
        'd.mp3',
        'c.mp3',
      ]);

      final durationDesc = await _query(
        q,
        TrackSortField.duration,
        SortDirection.desc,
      );
      expect(durationDesc.tracks.map((track) => track.relativePath), <String>[
        'd.mp3',
        'b.mp3',
        'a.mp3',
        'e.mp3',
        'c.mp3',
      ]);
    },
  );

  test('recently added sorts by added time and id tie-break', () async {
    final q = await createQueryFixture();
    await q.addAndScan(<String, AudioMetadata>{
      'old1.mp3': meta('Old 1'),
      'old2.mp3': meta('Old 2'),
    });
    final oldTracks = {
      for (final track in await q.store.listTracks()) track.relativePath: track,
    };
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await q.addAndScan(<String, AudioMetadata>{'new1.mp3': meta('New 1')});
    final all = await q.store.listTracks();
    final oldIds = <String>[
      oldTracks['old1.mp3']!.id,
      oldTracks['old2.mp3']!.id,
    ]..sort();
    final newId = all
        .firstWhere((track) => track.relativePath == 'new1.mp3')
        .id;
    expect(
      all
          .firstWhere((t) => t.id == oldIds.first)
          .addedAt
          .isBefore(all.firstWhere((t) => t.id == newId).addedAt),
      isTrue,
    );

    final asc = await _query(
      q,
      TrackSortField.recentlyAdded,
      SortDirection.asc,
    );
    expect(asc.tracks.map((track) => track.id), <String>[...oldIds, newId]);
    final desc = await _query(
      q,
      TrackSortField.recentlyAdded,
      SortDirection.desc,
    );
    expect(desc.tracks.map((track) => track.id), <String>[
      newId,
      ...oldIds.reversed,
    ]);
  });

  test(
    'search matches normalized fields, escapes LIKE wildcards, and skips pinyin',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        's1.mp3': meta(
          'ＡＢＣ Song',
          artist: 'Artist One',
          album: 'Album X',
          albumArtist: 'AA',
        ),
        's2.mp3': meta(
          'Other',
          artist: 'Singer',
          album: 'Rock & Roll',
          albumArtist: 'BB',
        ),
        's3.mp3': meta('百分百', artist: '歌手', album: '专辑', albumArtist: '群星'),
        's4.mp3': meta('Contains 100% real_under_score'),
        's5.mp3': meta('北京'),
        's7.mp3': meta('100X realXunderXscore'),
        'secret.mp3': meta('Hidden Name'),
      });
      final all = await q.store.listTracks();
      final idToPath = <String, String>{
        for (final track in all) track.id: track.relativePath,
      };
      Future<List<String>> find(String? search) async {
        final page = await q.store.queryTracks(
          query: TrackQuery(search: search),
          limit: 200,
        );
        final count = await q.store.countTracks(search: search);
        expect(page.total, count);
        return page.tracks
            .map((track) => idToPath[track.id]!)
            .toList(growable: false);
      }

      expect(await find('abc'), <String>['s1.mp3']);
      expect(await find('ARTIST ONE'), <String>['s1.mp3']);
      expect(await find('rock & roll'), <String>['s2.mp3']);
      expect(await find('百分'), <String>['s3.mp3']);
      expect(await find('beijing'), isEmpty);
      expect(await find('北京'), <String>['s5.mp3']);
      expect(await find('100%'), <String>['s4.mp3']);
      expect(await find('real_under'), <String>['s4.mp3']);
      expect(await find('realXunder'), <String>['s7.mp3']);
      expect(await find('secret'), isEmpty);
      expect(await find('  '), hasLength(7));
      expect(await find(null), hasLength(7));
      expect(await find(''), hasLength(7));
      expect(await q.store.countTracks(), 7);
    },
  );
}
