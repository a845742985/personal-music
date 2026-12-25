import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/pc_metadata_reader.dart';
import 'package:personal_music_pc/src/rust/frb_generated.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final libraryRoot = Platform.environment['PM_BIG_LIBRARY_ROOT'];
  final enabled = libraryRoot != null && libraryRoot.trim().isNotEmpty;

  setUpAll(() async {
    await RustLib.init();
  });

  testWidgets(
    'S1-02 big real-audio library: paging, natural/pinyin sort, search, locate',
    (WidgetTester tester) async {
      final rootPath = p.normalize(p.absolute(libraryRoot!));
      final base = Directory(
        p.join(Directory.current.path, 'build', 'pm-test-tmp'),
      );
      await base.create(recursive: true);
      final temp = await base.createTemp('pm-s1-02-big-');
      final covers = Directory(p.join(temp.path, 'covers'));
      await covers.create(recursive: true);
      final store = await LibraryStore.openInMemory(coverCacheDir: covers.path);
      try {
        final root = await store.addRoot(rootPath);
        final scan = await store.rescanRoot(root.id, readAudioMetadataWithFrb);
        expect(scan.added, 120);
        expect(scan.errors, 1);
        final total = await store.countTracks();
        expect(total, 120);

        Future<List<LibraryTrack>> collectAll(
          TrackQuery query,
          int pageSize, {
          int? expectedTotal,
        }) async {
          final collected = <LibraryTrack>[];
          String? cursor;
          var pages = 0;
          while (true) {
            final page = await store.queryTracks(
              query: query,
              limit: pageSize,
              cursor: cursor,
            );
            pages++;
            expect(page.total, expectedTotal ?? total);
            collected.addAll(page.tracks);
            final next = page.nextCursor;
            if (next == null) break;
            cursor = next;
            if (pages > 20) fail('pagination did not terminate');
          }
          expect(pages, greaterThan(1));
          return collected;
        }

        // Custom order pages: 4 pages of 30 with no duplicates or gaps.
        const customQuery = TrackQuery(
          sort: TrackSort(
            field: TrackSortField.custom,
            direction: SortDirection.asc,
          ),
        );
        final customAll = await store.queryTracks(
          query: customQuery,
          limit: 200,
        );
        expect(customAll.tracks.length, 120);
        expect(customAll.tracks.map((t) => t.id).toSet().length, 120);
        final customPaged = await collectAll(customQuery, 30);
        expect(
          customPaged.map((t) => t.id).toList(),
          customAll.tracks.map((t) => t.id).toList(),
        );
        // Manual order starts with the first relative path (Album A/001 曲目 1).
        expect(customAll.tracks.first.title, '曲目 1');
        expect(customAll.tracks.last.title, isNotEmpty);

        // Title ascending (pinyin for 曲目, natural digits for both groups).
        const titleAscQuery = TrackQuery(
          sort: TrackSort(
            field: TrackSortField.title,
            direction: SortDirection.asc,
          ),
        );
        final titleAsc = await collectAll(titleAscQuery, 30);
        expect(titleAsc.length, 120);
        expect(titleAsc.map((t) => t.id).toSet().length, 120);
        final titles = titleAsc.map((t) => t.title).toList();
        int indexOfTitle(String title) {
          final index = titles.indexOf(title);
          expect(index, greaterThanOrEqualTo(0), reason: title);
          return index;
        }

        expect(indexOfTitle('曲目 1'), lessThan(indexOfTitle('曲目 3')));
        expect(indexOfTitle('曲目 3'), lessThan(indexOfTitle('曲目 11')));
        expect(indexOfTitle('曲目 11'), lessThan(indexOfTitle('曲目 101')));
        expect(indexOfTitle('Track 2'), lessThan(indexOfTitle('Track 12')));
        expect(indexOfTitle('Track 12'), lessThan(indexOfTitle('Track 102')));
        // Descending is the reverse of ascending for distinct titles.
        final titleDesc = await store.queryTracks(
          query: const TrackQuery(
            sort: TrackSort(
              field: TrackSortField.title,
              direction: SortDirection.desc,
            ),
          ),
          limit: 200,
        );
        expect(
          titleDesc.tracks.map((t) => t.id).toList(),
          titleAsc.reversed.map((t) => t.id).toList(),
        );

        // Search across the real scanned metadata: 60 tracks by 测试艺人.
        const searchQuery = TrackQuery(
          search: '测试艺人',
          sort: TrackSort(
            field: TrackSortField.title,
            direction: SortDirection.asc,
          ),
        );
        final matched = await collectAll(searchQuery, 25, expectedTotal: 60);
        expect(matched.length, 60);
        expect(matched.map((t) => t.id).toSet().length, 60);
        expect(matched.every((t) => t.artist == '测试艺人'), isTrue);

        // Year sorting over real tags: all years are present and ordered.
        final yearAsc = await collectAll(
          const TrackQuery(
            sort: TrackSort(
              field: TrackSortField.year,
              direction: SortDirection.asc,
            ),
          ),
          30,
        );
        expect(yearAsc.length, 120);
        final years = yearAsc.map((t) => t.year!).toList();
        for (var i = 1; i < years.length; i++) {
          expect(years[i], greaterThanOrEqualTo(years[i - 1]));
        }
        expect(years.first, 2019);
        expect(years.last, 2023);

        // Locate a track in a title-sorted page; page size 30 gives a middle anchor.
        final target = titleAsc.firstWhere((t) => t.title == 'Track 60');
        final located = await store.locateTrack(
          trackId: target.id,
          query: titleAscQuery,
          limit: 30,
        );
        expect(located.total, 120);
        expect(located.anchorIndex, isNotNull);
        expect(located.tracks[located.anchorIndex!].id, target.id);
        expect(located.tracks.length, 30);
        expect(located.tracks.map((t) => t.id).toSet().length, 30);
        // A search that excludes the current track yields no anchor.
        final excluded = await store.locateTrack(
          trackId: target.id,
          query: searchQuery,
          limit: 30,
        );
        expect(excluded.anchorIndex, isNull);
        expect(excluded.tracks, isEmpty);
        expect(excluded.total, 60);

        // File-path lookup (used to resolve current playback) works with real paths.
        final firstPath = p.join(rootPath, customAll.tracks.first.relativePath);
        final byPath = await store.findTrackByFilePath(firstPath);
        expect(byPath?.id, customAll.tracks.first.id);
        final missingPath = p.join(rootPath, 'definitely-not-present.mp3');
        expect(await store.findTrackByFilePath(missingPath), isNull);

        // ignore: avoid_print
        print(
          'BIGQUERY scan_added=${scan.added} total=$total titlePages=4 '
          'uniqueTitles=${titles.toSet().length} searchMatched=${matched.length} '
          'yearRange=${years.first}-${years.last} '
          'locatedTitle=${located.tracks[located.anchorIndex!].title} '
          'anchor=${located.anchorIndex}',
        );
      } finally {
        await store.close();
        await temp.delete(recursive: true);
      }
    },
    skip: !enabled,
  );
}
