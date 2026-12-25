import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/home_shell.dart';
import 'package:personal_music_pc/library_prefs.dart';

import 'support/s1_02_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('S1-02 navigation, sort, search, albums and pagination', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fixture = await createS102Fixture();
    final current = ValueNotifier<PcCurrentTrack?>(null);
    addTearDown(current.dispose);
    Widget app() => MaterialApp(
      home: HomeShell(
        storeFactory: () async => fixture.store,
        prefsStore: fixture.prefs,
        currentTrack: current,
        playTrackOverride: (track) async {
          current.value = PcCurrentTrack(
            trackId: track.id,
            title: track.title,
            artist: track.artist,
          );
        },
        pageSize: 6,
      ),
    );

    Future<void> enterSearch(String text) async {
      await tester.tap(find.byKey(const Key('search-field')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.enterText(find.byKey(const Key('search-field')), text);
      await tester.pump();
      expect(find.text('搜索中…'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 350));
    }

    try {
      await tester.pumpWidget(app());
      await pumpUntil(
        tester,
        () => find.textContaining('30 首 · 按自定义顺序').evaluate().isNotEmpty,
        reason: 'initial All Songs load',
      );
      expect(find.text('所有歌曲'), findsWidgets);
      expect(isSelected(tester, const Key('nav-all-songs')), isTrue);
      expect(isSelected(tester, const Key('nav-library')), isFalse);
      expect(isSelected(tester, const Key('tab-songs')), isTrue);

      // Custom order starts with the first scanned file (001 曲 10), not the
      // natural-sorted title order.
      final customPage = await fixture.store.queryTracks(
        query: const TrackQuery(
          sort: TrackSort(
            field: TrackSortField.custom,
            direction: SortDirection.asc,
          ),
        ),
        limit: 100,
      );
      final firstRows = visibleTrackRowIds(tester);
      expect(firstRows, isNotEmpty);
      expect(
        firstRows,
        customPage.tracks
            .take(firstRows.length)
            .map((track) => track.id)
            .toList(),
      );
      expect(firstRows.first, fixture.byTitle('曲 10').id);

      // Sidebar entry and library tab give the same canonical page.
      await tester.tap(find.byKey(const Key('nav-library')));
      await pumpUntil(
        tester,
        () => find.text('专辑 A').evaluate().isNotEmpty,
        reason: 'album grid after navigating to library',
      );
      expect(isSelected(tester, const Key('nav-library')), isTrue);
      expect(isSelected(tester, const Key('nav-all-songs')), isFalse);
      expect(isSelected(tester, const Key('tab-albums')), isTrue);
      expect(find.text('音乐库'), findsWidgets);
      expect(find.text('专辑 A'), findsOneWidget);
      expect(find.text('专辑 B'), findsOneWidget);
      expect(find.text('未知专辑'), findsOneWidget);

      // Clicking an album opens All Songs with that album prefilled as search.
      await tester.tap(find.text('专辑 A'));
      await pumpUntil(tester, () {
        final field = tester.widget<TextField>(
          find.byKey(const Key('search-field')),
        );
        return field.controller?.text == '专辑 A' &&
            find.textContaining('2 首 ·').evaluate().isNotEmpty;
      }, reason: 'album entry opens canonical page with search');
      expect(isSelected(tester, const Key('nav-all-songs')), isTrue);
      expect(isSelected(tester, const Key('nav-library')), isFalse);
      expect(find.text('曲 2'), findsOneWidget);
      expect(find.text('爱曲'), findsOneWidget);
      expect(find.text('曲 10'), findsNothing);
      expect(find.byKey(const Key('clear-search')), findsOneWidget);

      await tester.tap(find.byKey(const Key('clear-search')));
      await pumpUntil(
        tester,
        () => find.textContaining('30 首 · 按自定义顺序').evaluate().isNotEmpty,
        reason: 'clear album search',
      );

      // Pagination: keep scrolling to the end; all 30 tracks must become reachable.
      for (var i = 0; i < 30; i++) {
        if (find.text('填充曲 22').evaluate().isNotEmpty) break;
        await tester.drag(
          find.byKey(const Key('all-songs-list')),
          const Offset(0, -520),
        );
        await tester.pump(const Duration(milliseconds: 180));
        await tester.pump(const Duration(milliseconds: 120));
      }
      expect(
        find.text('填充曲 22'),
        findsOneWidget,
        reason: 'last track reachable by paging',
      );
      final loadedLast = tester.widget<ListView>(
        find.byKey(const Key('all-songs-list')),
      );
      expect(loadedLast.controller?.hasClients, isTrue);
      // Current is null, so the locate button is disabled with the empty reason.
      expect(find.textContaining('还没有正在播放的歌曲'), findsWidgets);
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('locate-current')))
            .onPressed,
        isNull,
      );

      // Search filters the page, disables editing order and explains why.
      await enterSearch('爱');
      await pumpUntil(
        tester,
        () => find.textContaining('1 首 ·').evaluate().isNotEmpty,
        reason: 'search result count',
      );
      expect(find.text('爱曲'), findsOneWidget);
      expect(find.text('曲 10'), findsNothing);
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('edit-order')))
            .onPressed,
        isNull,
      );
      expect(find.text('搜索时不可编辑顺序'), findsOneWidget);
      await enterSearch('不存在的歌曲');
      await pumpUntil(
        tester,
        () => find.text('没有找到歌曲').evaluate().isNotEmpty,
        reason: 'empty search state',
      );
      await tester.tap(find.byKey(const Key('clear-search-empty')));
      await pumpUntil(
        tester,
        () => find.textContaining('30 首 · 按自定义顺序').evaluate().isNotEmpty,
        reason: 'clear search after empty result',
      );

      // Switch to title sort; Chinese/pinyin + natural numbers come from pc_core.
      Future<void> chooseSort(String label) async {
        await tester.tap(find.byKey(const Key('sort-field')));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.text(label).last);
        await tester.pump(const Duration(milliseconds: 150));
      }

      await chooseSort('标题');
      final titleAscPage = await fixture.store.queryTracks(
        query: const TrackQuery(
          sort: TrackSort(
            field: TrackSortField.title,
            direction: SortDirection.asc,
          ),
        ),
        limit: 100,
      );
      await pumpUntil(
        tester,
        () => find.textContaining('30 首 · 按标题 · 升序').evaluate().isNotEmpty,
        reason: 'title sort selected',
      );
      await pumpUntil(tester, () {
        final rows = visibleTrackRowIds(tester);
        return rows.isNotEmpty && rows.first == titleAscPage.tracks.first.id;
      }, reason: 'title sorted rows loaded');
      expect(titleAscPage.tracks.first.title, '爱曲');
      final persisted = await fixture.prefs.load();
      expect(persisted.field, TrackSortField.title);
      expect(persisted.direction, SortDirection.asc);

      // Natural numbers: Track 2 must precede Track 10 in a filtered view.
      await enterSearch('Track');
      final trackPage = await fixture.store.queryTracks(
        query: const TrackQuery(
          search: 'Track',
          sort: TrackSort(
            field: TrackSortField.title,
            direction: SortDirection.asc,
          ),
        ),
        limit: 100,
      );
      await pumpUntil(
        tester,
        () => find.textContaining('2 首 ·').evaluate().isNotEmpty,
        reason: 'Track search results',
      );
      await pumpUntil(tester, () {
        final rows = visibleTrackRowIds(tester);
        return rows.length == 2 && rows.first == trackPage.tracks.first.id;
      }, reason: 'natural number order in UI');
      expect(trackPage.tracks.map((track) => track.title).toList(), <String>[
        'Track 2',
        'Track 10',
      ]);
      expect(
        tester.getTopLeft(find.text('Track 2')).dy,
        lessThan(tester.getTopLeft(find.text('Track 10')).dy),
      );
      await tester.tap(find.byKey(const Key('clear-search')));
      await pumpUntil(
        tester,
        () => find.textContaining('30 首 · 按标题 · 升序').evaluate().isNotEmpty,
        reason: 'clear Track search',
      );

      // Toggle direction; persisted preference is reloaded by a new HomeShell.
      await tester.tap(find.byKey(const Key('sort-direction')));
      final titleDescPage = await fixture.store.queryTracks(
        query: const TrackQuery(
          sort: TrackSort(
            field: TrackSortField.title,
            direction: SortDirection.desc,
          ),
        ),
        limit: 100,
      );
      await pumpUntil(
        tester,
        () => find.textContaining('30 首 · 按标题 · 降序').evaluate().isNotEmpty,
        reason: 'title descending selected',
      );
      await pumpUntil(tester, () {
        final rows = visibleTrackRowIds(tester);
        return rows.isNotEmpty && rows.first == titleDescPage.tracks.first.id;
      }, reason: 'descending sorted rows loaded');
      expect((await fixture.prefs.load()).direction, SortDirection.desc);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(app());
      await pumpUntil(
        tester,
        () => find.textContaining('30 首 · 按标题 · 降序').evaluate().isNotEmpty,
        reason: 'sort preference restored after rebuilding the shell',
      );
      await pumpUntil(tester, () {
        final rows = visibleTrackRowIds(tester);
        return rows.isNotEmpty && rows.first == titleDescPage.tracks.first.id;
      }, reason: 'restored sort order matches persisted preference');
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await fixture.dispose();
    }
  });
}
