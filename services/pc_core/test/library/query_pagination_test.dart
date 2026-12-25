import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import 'query_test_utils.dart';

Map<String, AudioMetadata> _pagingMetadata() {
  return <String, AudioMetadata>{
    't01.mp3': meta(
      '曲 1',
      artist: 'Alpha',
      album: 'Album 2',
      year: 2000,
      durationMs: 100,
    ),
    't02.mp3': meta(
      '曲 2',
      artist: 'Beta',
      album: 'Album 10',
      year: 2010,
      durationMs: 300,
    ),
    't03.mp3': meta('曲 10'),
    't04.mp3': meta(
      'Song 2',
      artist: 'alpha',
      album: 'Album 2',
      year: 2000,
      durationMs: 100,
    ),
    't05.mp3': meta(
      'song 10',
      artist: 'Gamma',
      album: '',
      year: 1999,
      durationMs: 200,
    ),
    't06.mp3': meta(
      '北京',
      artist: 'Zed',
      album: '专辑 2',
      year: 2010,
      durationMs: 300,
    ),
    't07.mp3': meta('上海', artist: 'alpha', album: '专辑 10', durationMs: 250),
    't08.mp3': meta(
      '成都',
      artist: 'Beta',
      album: 'Album 10',
      year: 2005,
      durationMs: 150,
    ),
    't09.mp3': meta(
      '重庆',
      artist: 'A',
      album: 'Album 2',
      year: 2000,
      durationMs: 100,
    ),
    't10.mp3': meta('Same', artist: 'alpha', durationMs: 400),
    't11.mp3': meta('ＳＡＭＥ', artist: 'alpha', year: 2000),
    't12.mp3': meta('same', artist: '', album: 'Album 2', durationMs: 100),
    't13.mp3': meta(
      'Alpha',
      artist: 'alpha',
      album: 'Album 10',
      year: 2010,
      durationMs: 300,
    ),
  };
}

Future<QueryFixture> _seedPagingFixture() async {
  final q = await createQueryFixture();
  final metadata = _pagingMetadata();
  final keys = metadata.keys.toList(growable: false);
  await q.addAndScan(<String, AudioMetadata>{
    for (final key in keys.take(7)) key: metadata[key]!,
  });
  await Future<void>.delayed(const Duration(milliseconds: 1100));
  await q.addAndScan(<String, AudioMetadata>{
    for (final key in keys.skip(7)) key: metadata[key]!,
  });
  return q;
}

Future<List<String>> _expectPagedExactly(
  LibraryStore store,
  TrackQuery query, {
  required int pageSize,
  required int expectedTotal,
}) async {
  final label = '${query.sort.field.name}/${query.sort.direction.name}';
  final full = await store.queryTracks(query: query, limit: 200);
  expect(full.total, expectedTotal, reason: label);
  expect(full.tracks, hasLength(expectedTotal), reason: label);
  final fullIds = full.tracks.map((track) => track.id).toList();
  expect(fullIds.toSet(), hasLength(expectedTotal), reason: label);

  final forwardPages = <TrackPage>[];
  String? cursor;
  while (true) {
    final page = await store.queryTracks(
      query: query,
      limit: pageSize,
      cursor: cursor,
    );
    expect(page.total, expectedTotal, reason: label);
    expect(page.anchorIndex, isNull, reason: label);
    expect(page.tracks, isNotEmpty, reason: label);
    forwardPages.add(page);
    expect(forwardPages.length, lessThan(20), reason: label);
    if (page.nextCursor != null) {
      expect(page.tracks, hasLength(pageSize), reason: label);
      cursor = page.nextCursor;
    } else {
      break;
    }
  }
  expect(forwardPages.length, (expectedTotal / pageSize).ceil(), reason: label);
  expect(forwardPages.length, greaterThan(2), reason: label);
  expect(forwardPages.first.previousCursor, isNull, reason: label);
  for (var index = 1; index < forwardPages.length; index++) {
    expect(
      forwardPages[index].previousCursor,
      isNotNull,
      reason: '$label forward page $index',
    );
  }
  expect(forwardPages.last.nextCursor, isNull, reason: label);
  final forwardIds = <String>[
    for (final page in forwardPages) ...page.tracks.map((track) => track.id),
  ];
  expect(forwardIds, fullIds, reason: '$label forward');

  final backwardPages = <TrackPage>[forwardPages.last];
  var previous = forwardPages.last.previousCursor;
  while (previous != null) {
    final page = await store.queryTracks(
      query: query,
      limit: pageSize,
      cursor: previous,
      backward: true,
    );
    expect(page.total, expectedTotal, reason: label);
    expect(page.anchorIndex, isNull, reason: label);
    expect(page.tracks, isNotEmpty, reason: label);
    expect(page.nextCursor, isNotNull, reason: '$label backward');
    backwardPages.insert(0, page);
    previous = page.previousCursor;
  }
  expect(backwardPages, hasLength(forwardPages.length), reason: label);
  expect(backwardPages.first.previousCursor, isNull, reason: label);
  for (var index = 0; index < backwardPages.length - 1; index++) {
    expect(
      backwardPages[index].nextCursor,
      isNotNull,
      reason: '$label backward page $index',
    );
  }
  final backwardIds = <String>[
    for (final page in backwardPages) ...page.tracks.map((track) => track.id),
  ];
  expect(backwardIds, fullIds, reason: '$label backward');
  return fullIds;
}

void main() {
  test(
    'keyset pages cover all seven sorts asc/desc forward and backward',
    () async {
      final q = await _seedPagingFixture();
      for (final field in TrackSortField.values) {
        for (final direction in SortDirection.values) {
          await _expectPagedExactly(
            q.store,
            TrackQuery(
              sort: TrackSort(field: field, direction: direction),
            ),
            pageSize: 4,
            expectedTotal: 13,
          );
        }
      }
    },
  );

  test(
    'search matches are paginated with the same keyset guarantees',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'm1.mp3': meta('Match 1'),
        'm2.mp3': meta('Other 2', artist: 'Match Artist'),
        'm3.mp3': meta('Third', album: 'Match Album'),
        'm4.mp3': meta('Fourth', albumArtist: 'Match Band'),
        'm5.mp3': meta('match 10'),
        'm6.mp3': meta('Match 2'),
        'x1.mp3': meta('No hit one'),
        'x2.mp3': meta('No hit two'),
        'x3.mp3': meta('No hit three'),
      });
      final query = TrackQuery(
        search: '  MATCH  ',
        sort: const TrackSort(
          field: TrackSortField.title,
          direction: SortDirection.asc,
        ),
      );
      final fullIds = await _expectPagedExactly(
        q.store,
        query,
        pageSize: 2,
        expectedTotal: 6,
      );
      final all = await q.store.listTracks();
      final matchedPaths = <String>{
        for (final track in all)
          if (fullIds.contains(track.id)) track.relativePath,
      };
      expect(matchedPaths, <String>{
        'm1.mp3',
        'm2.mp3',
        'm3.mp3',
        'm4.mp3',
        'm5.mp3',
        'm6.mp3',
      });
    },
  );

  test('limit is clamped to 1..200 and defaults to 50', () async {
    final q = await createQueryFixture(<String, AudioMetadata>{
      for (var index = 1; index <= 5; index++)
        's$index.mp3': meta('Song $index'),
    });
    final query = TrackQuery(
      sort: const TrackSort(
        field: TrackSortField.title,
        direction: SortDirection.asc,
      ),
    );
    final defaultPage = await q.store.queryTracks(query: query);
    expect(defaultPage.tracks, hasLength(5));
    expect(defaultPage.nextCursor, isNull);

    Future<TrackPage> pageWith(int limit) =>
        q.store.queryTracks(query: query, limit: limit);

    final zero = await pageWith(0);
    expect(zero.tracks, hasLength(1));
    expect(zero.tracks.single.title, 'Song 1');
    expect(zero.total, 5);
    expect(zero.nextCursor, isNotNull);
    final negative = await pageWith(-20);
    expect(negative.tracks, hasLength(1));
    expect(negative.nextCursor, isNotNull);
    final one = await pageWith(1);
    expect(one.tracks, hasLength(1));
    expect(one.nextCursor, isNotNull);
    final exact = await pageWith(5);
    expect(exact.tracks, hasLength(5));
    expect(exact.nextCursor, isNull);
    final over = await pageWith(201);
    expect(over.tracks, hasLength(5));
    expect(over.nextCursor, isNull);
    final huge = await pageWith(100000);
    expect(huge.tracks, hasLength(5));
    expect(huge.nextCursor, isNull);
  });

  test(
    'cursors reject tampering, malformed input, query changes, and other stores',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('Alpha', artist: 'Rock'),
        'b.mp3': meta('Bravo', artist: 'Rock'),
        'c.mp3': meta('Charlie', artist: 'Rock'),
        'd.mp3': meta('Delta', artist: 'Jazz'),
        'e.mp3': meta('Echo', artist: 'Jazz'),
        'f.mp3': meta('Foxtrot', artist: 'Jazz'),
      });
      const titleAsc = TrackQuery(
        sort: TrackSort(
          field: TrackSortField.title,
          direction: SortDirection.asc,
        ),
      );
      final first = await q.store.queryTracks(query: titleAsc, limit: 2);
      final cursor = first.nextCursor!;

      Future<void> expectInvalid(
        String candidate, {
        TrackQuery query = titleAsc,
        bool backward = false,
        LibraryStore? store,
      }) async {
        await expectLater(
          (store ?? q.store).queryTracks(
            query: query,
            limit: 2,
            cursor: candidate,
            backward: backward,
          ),
          throwsA(
            isA<LibraryException>().having(
              (error) => error.code,
              'code',
              LibraryErrorCode.invalidCursor,
            ),
          ),
          reason: candidate.length > 80
              ? '${candidate.length} chars'
              : candidate,
        );
      }

      final replacement = cursor[0] == 'A' ? 'B' : 'A';
      final tampered = replacement + cursor.substring(1);
      await expectInvalid(tampered);
      final dot = cursor.lastIndexOf('.');
      final sigTampered =
          cursor.substring(0, dot + 1) +
          (cursor[dot + 1] == 'A' ? 'B' : 'A') +
          cursor.substring(dot + 2);
      await expectInvalid(sigTampered);

      for (final malformed in <String>[
        '',
        'not-a-cursor',
        '.',
        'abc.def',
        'a.b.c',
        'two..dots',
        'invalid@base64.cursor',
        'x' * 5000,
        '$cursor.',
        '.$cursor',
      ]) {
        await expectInvalid(malformed);
      }

      final changedQueries = <TrackQuery>[
        const TrackQuery(
          search: 'Rock',
          sort: TrackSort(
            field: TrackSortField.title,
            direction: SortDirection.asc,
          ),
        ),
        const TrackQuery(
          sort: TrackSort(
            field: TrackSortField.artist,
            direction: SortDirection.asc,
          ),
        ),
        const TrackQuery(
          sort: TrackSort(
            field: TrackSortField.title,
            direction: SortDirection.desc,
          ),
        ),
      ];
      for (final changed in changedQueries) {
        await expectInvalid(cursor, query: changed);
      }

      const customAsc = TrackQuery(
        sort: TrackSort(
          field: TrackSortField.custom,
          direction: SortDirection.asc,
        ),
      );
      const customDesc = TrackQuery(
        sort: TrackSort(
          field: TrackSortField.custom,
          direction: SortDirection.desc,
        ),
      );
      final customPage = await q.store.queryTracks(query: customAsc, limit: 2);
      final customCursor = customPage.nextCursor!;
      await expectInvalid(customCursor, query: customDesc);

      final other = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('Alpha'),
      });
      await expectInvalid(cursor, store: other.store);

      final stillValid = await q.store.queryTracks(
        query: titleAsc,
        limit: 3,
        cursor: cursor,
      );
      expect(stillValid.tracks.map((track) => track.title), <String>[
        'Charlie',
        'Delta',
        'Echo',
      ]);
    },
  );

  test('an empty result has zero total and no cursors', () async {
    final q = await createQueryFixture(<String, AudioMetadata>{
      'a.mp3': meta('Alpha'),
    });
    final page = await q.store.queryTracks(
      query: const TrackQuery(search: 'no-such-value'),
      limit: 10,
    );
    expect(page.tracks, isEmpty);
    expect(page.total, 0);
    expect(page.nextCursor, isNull);
    expect(page.previousCursor, isNull);
    expect(page.anchorIndex, isNull);
  });
}
