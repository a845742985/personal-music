import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/home_shell.dart';
import 'package:personal_music_pc/library_prefs.dart';

import 'support/s1_02_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('S1-02 current track locate, follow suspension and exclusion', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fixture = await createS102Fixture();
    final current = ValueNotifier<PcCurrentTrack?>(null);
    addTearDown(current.dispose);
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeShell(
            storeFactory: () async => fixture.store,
            prefsStore: fixture.prefs,
            currentTrack: current,
            playTrackOverride: (track) async {},
            pageSize: 14,
          ),
        ),
      );
      await pumpUntil(
        tester,
        () => find.textContaining('30 首 · 按自定义顺序').evaluate().isNotEmpty,
        reason: 'initial All Songs load',
      );
      expect(find.textContaining('还没有正在播放的歌曲'), findsWidgets);
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('locate-current')))
            .onPressed,
        isNull,
      );

      // A current track outside the first loaded page auto-loads its page and
      // scrolls it into view (follow is true on entering the page).
      final target = fixture.byTitle('填充曲 15');
      current.value = PcCurrentTrack(
        trackId: target.id,
        title: target.title,
        artist: target.artist,
      );
      await pumpUntil(tester, () {
        final finder = find.byKey(ValueKey<String>('track-row-${target.id}'));
        if (finder.evaluate().isEmpty) return false;
        final rect = tester.getRect(finder);
        return rect.top >= 0 && rect.bottom <= 800;
      }, reason: 'current row loaded and on screen');
      expect(find.text('正在播放：填充曲 15 · 填充艺人'), findsOneWidget);
      expect(find.text('正在播放'), findsOneWidget, reason: 'current row badge');
      final locateButton = find.byKey(const Key('locate-current'));
      expect(tester.widget<OutlinedButton>(locateButton).onPressed, isNotNull);
      expect(find.text('定位当前'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));

      // Locate keeps keyboard focus on the button.
      await tester.tap(locateButton);
      await tester.pump(const Duration(milliseconds: 300));
      await pumpUntil(tester, () {
        final node = tester.widget<OutlinedButton>(locateButton).focusNode;
        return node != null && node.hasFocus;
      }, reason: 'focus stays on the locate button');
      expect(
        tester
            .widget<ListView>(find.byKey(const Key('all-songs-list')))
            .controller!
            .offset,
        greaterThan(0),
      );

      // User scrolling suspends follow: a new current track updates the sticky
      // bar and highlight but must not scroll the list.
      await tester.drag(
        find.byKey(const Key('all-songs-list')),
        const Offset(0, -260),
      );
      await tester.pump(const Duration(milliseconds: 400));
      final controller = tester
          .widget<ListView>(find.byKey(const Key('all-songs-list')))
          .controller!;
      final offsetBefore = controller.offset;
      final other = fixture.byTitle('填充曲 03');
      current.value = PcCurrentTrack(
        trackId: other.id,
        title: other.title,
        artist: other.artist,
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('正在播放：填充曲 03 · 填充艺人'), findsOneWidget);
      expect(controller.offset, offsetBefore, reason: 'follow is suspended');

      // Explicit locate re-enables follow and brings the new current row back.
      await tester.tap(locateButton);
      await pumpUntil(tester, () {
        final finder = find.byKey(ValueKey<String>('track-row-${other.id}'));
        if (finder.evaluate().isEmpty) return false;
        final rect = tester.getRect(finder);
        return rect.top >= 0 && rect.bottom <= 800;
      }, reason: 'locate brings current row back after suspension');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('正在播放'), findsOneWidget);

      // Search that excludes the current track explains and disables locate.
      await tester.tap(find.byKey(const Key('search-field')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.enterText(find.byKey(const Key('search-field')), '爱');
      await tester.pump(const Duration(milliseconds: 350));
      await pumpUntil(
        tester,
        () => find.text('当前歌曲不在当前筛选结果中').evaluate().isNotEmpty,
        reason: 'current excluded by search',
      );
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('locate-current')))
            .onPressed,
        isNull,
      );
      expect(find.text('爱曲'), findsOneWidget);
      await tester.tap(find.byKey(const Key('clear-search')));
      await pumpUntil(tester, () {
        final button = tester.widget<OutlinedButton>(
          find.byKey(const Key('locate-current')),
        );
        return button.onPressed != null &&
            find.textContaining('30 首 · 按自定义顺序').evaluate().isNotEmpty;
      }, reason: 'locate re-enabled after clearing search');

      // A file outside the library can be playing; locate is disabled with a reason.
      current.value = const PcCurrentTrack(
        trackId: null,
        title: '外部音频',
        artist: null,
      );
      await pumpUntil(
        tester,
        () => find.text('当前播放的歌曲不在曲库中').evaluate().isNotEmpty,
        reason: 'external current track is not in library',
      );
      expect(find.text('正在播放：外部音频'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('locate-current')))
            .onPressed,
        isNull,
      );

      current.value = null;
      await pumpUntil(
        tester,
        () => find.text('还没有正在播放的歌曲').evaluate().isNotEmpty,
        reason: 'cleared current track',
      );

      // Opening the page with a current track already present locates it once.
      current.value = PcCurrentTrack(
        trackId: target.id,
        title: target.title,
        artist: target.artist,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(
        MaterialApp(
          home: HomeShell(
            storeFactory: () async => fixture.store,
            prefsStore: fixture.prefs,
            currentTrack: current,
            playTrackOverride: (track) async {},
            pageSize: 14,
          ),
        ),
      );
      await pumpUntil(tester, () {
        final finder = find.byKey(ValueKey<String>('track-row-${target.id}'));
        if (finder.evaluate().isEmpty) return false;
        final rect = tester.getRect(finder);
        return rect.top >= 0 &&
            rect.bottom <= 800 &&
            find.text('正在播放：填充曲 15 · 填充艺人').evaluate().isNotEmpty &&
            find.text('正在播放').evaluate().isNotEmpty &&
            tester
                    .widget<OutlinedButton>(
                      find.byKey(const Key('locate-current')),
                    )
                    .onPressed !=
                null;
      }, reason: 'opening with a current track locates it and enables follow');
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await fixture.dispose();
    }
  });

  testWidgets('S1-02 edit order draft, save, cancel, Esc, leave and conflict', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fixture = await createS102Fixture(fillerCount: 2);
    final current = ValueNotifier<PcCurrentTrack?>(null);
    addTearDown(current.dispose);
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: HomeShell(
            storeFactory: () async => fixture.store,
            prefsStore: fixture.prefs,
            currentTrack: current,
            playTrackOverride: (track) async {},
            pageSize: 50,
          ),
        ),
      );
      await pumpUntil(
        tester,
        () => find.textContaining('10 首 · 按自定义顺序').evaluate().isNotEmpty,
        reason: 'initial 10-track load',
      );
      final second = fixture.byTitle('曲 2');

      Future<void> enterEdit() async {
        await tester.tap(find.byKey(const Key('edit-order')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('edit-order-list')).evaluate().isNotEmpty,
          reason: 'enter edit mode',
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('search-field')))
              .enabled,
          isFalse,
        );
        expect(find.textContaining('编辑顺序时不可搜索'), findsOneWidget);
      }

      // Enter edit, move the second row above the first, save.
      await enterEdit();
      expect(
        tester.getTopLeft(find.text('曲 10')).dy,
        lessThan(tester.getTopLeft(find.text('曲 2')).dy),
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('save-order')))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(ValueKey<String>('order-top-${second.id}')));
      await tester.pump();
      expect(
        tester.getTopLeft(find.text('曲 2')).dy,
        lessThan(tester.getTopLeft(find.text('曲 10')).dy),
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('save-order')))
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.byKey(const Key('save-order')));
      await pumpUntil(
        tester,
        () =>
            find.byKey(const Key('edit-order-list')).evaluate().isEmpty &&
            find.textContaining('10 首 · 按自定义顺序').evaluate().isNotEmpty,
        reason: 'save exits edit mode',
      );
      await pumpUntil(tester, () {
        final rows = visibleTrackRowIds(tester);
        return rows.isNotEmpty && rows.first == second.id;
      }, reason: 'saved order shown in All Songs');
      var saved = await fixture.store.queryTracks(
        query: const TrackQuery(
          sort: TrackSort(
            field: TrackSortField.custom,
            direction: SortDirection.asc,
          ),
        ),
        limit: 100,
      );
      expect(saved.tracks.map((track) => track.title).take(2), <String>[
        '曲 2',
        '曲 10',
      ]);

      // Cancel with unsaved changes shows the confirmation; continue then discard.
      await enterEdit();
      await tester.tap(find.byKey(ValueKey<String>('order-down-${second.id}')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('cancel-order')));
      await pumpUntil(
        tester,
        () => find.text('放弃未保存的顺序修改？').evaluate().isNotEmpty,
        reason: 'cancel confirmation dialog',
      );
      await tester.tap(find.text('继续编辑'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('edit-order-list')), findsOneWidget);
      await tester.tap(find.byKey(const Key('cancel-order')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('放弃修改'));
      await pumpUntil(
        tester,
        () =>
            find.byKey(const Key('edit-order-list')).evaluate().isEmpty &&
            find.textContaining('10 首 · 按自定义顺序').evaluate().isNotEmpty,
        reason: 'discard draft exits edit mode',
      );
      await pumpUntil(tester, () {
        final rows = visibleTrackRowIds(tester);
        return rows.isNotEmpty && rows.first == second.id;
      }, reason: 'discarded draft leaves stored order unchanged');

      // Esc on a dirty draft opens the same confirmation; discard.
      await enterEdit();
      await tester.tap(find.byKey(ValueKey<String>('order-down-${second.id}')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await pumpUntil(
        tester,
        () => find.text('放弃未保存的顺序修改？').evaluate().isNotEmpty,
        reason: 'Esc opens discard dialog for dirty draft',
      );
      await tester.tap(find.text('放弃修改'));
      await pumpUntil(
        tester,
        () => find.byKey(const Key('edit-order-list')).evaluate().isEmpty,
        reason: 'Esc discard exits edit mode',
      );
      // Clean edit: Esc leaves directly without a dialog.
      await enterEdit();
      await tester.pump(const Duration(milliseconds: 150));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await pumpUntil(
        tester,
        () => find.byKey(const Key('edit-order-list')).evaluate().isEmpty,
        reason: 'Esc on clean draft exits without dialog',
      );
      expect(find.text('放弃未保存的顺序修改？'), findsNothing);

      // Leaving through the sidebar while dirty asks first.
      await enterEdit();
      await tester.tap(find.byKey(ValueKey<String>('order-down-${second.id}')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('nav-library')));
      await pumpUntil(
        tester,
        () => find.text('放弃未保存的顺序修改？').evaluate().isNotEmpty,
        reason: 'sidebar navigation triggers leave confirmation',
      );
      await tester.tap(find.text('继续编辑'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('edit-order-list')), findsOneWidget);
      await tester.tap(find.byKey(const Key('nav-library')));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.text('放弃修改'));
      await pumpUntil(
        tester,
        () =>
            find.text('专辑 A').evaluate().isNotEmpty &&
            find.byKey(const Key('edit-order-list')).evaluate().isEmpty,
        reason: 'discard allows navigation to library',
      );
      expect(isSelected(tester, const Key('nav-library')), isTrue);

      // Back to All Songs: stored order is still the last saved one.
      await tester.tap(find.byKey(const Key('nav-all-songs')));
      await pumpUntil(
        tester,
        () =>
            visibleTrackRowIds(tester).isNotEmpty &&
            visibleTrackRowIds(tester).first == second.id,
        reason: 'stored order after leaving dirty edit is unchanged',
      );

      // Conflict: an external order save advances the revision; the UI draft is preserved.
      await enterEdit();
      await tester.tap(find.byKey(ValueKey<String>('order-down-${second.id}')));
      await tester.pump();
      expect(
        tester.getTopLeft(find.text('曲 10')).dy,
        lessThan(tester.getTopLeft(find.text('曲 2')).dy),
      );
      final external = await fixture.store.loadManualOrder();
      await fixture.store.saveManualOrder(
        orderedTrackIds: external.tracks.map((track) => track.id).toList(),
        expectedOrderRevision: external.orderRevision,
      );
      await tester.tap(find.byKey(const Key('save-order')));
      await pumpUntil(
        tester,
        () => find.text('顺序已在其他设备上更新，请重新载入最新顺序后再保存。').evaluate().isNotEmpty,
        reason: 'conflict banner shown',
      );
      expect(
        tester.getTopLeft(find.text('曲 10')).dy,
        lessThan(tester.getTopLeft(find.text('曲 2')).dy),
        reason: 'draft preserved on conflict',
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('save-order')))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const Key('continue-edit')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('顺序已在其他设备上更新，请重新载入最新顺序后再保存。'), findsNothing);
      expect(find.textContaining('需重新载入最新顺序后才能保存'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('save-order')))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const Key('reload-order')));
      await pumpUntil(
        tester,
        () => find.textContaining('需重新载入最新顺序后才能保存').evaluate().isEmpty,
        reason: 'reload latest order clears conflict',
      );
      expect(
        tester.getTopLeft(find.text('曲 2')).dy,
        lessThan(tester.getTopLeft(find.text('曲 10')).dy),
        reason: 'reloaded persisted order is the saved one',
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('save-order')))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const Key('cancel-order')));
      await pumpUntil(
        tester,
        () => find.byKey(const Key('edit-order-list')).evaluate().isEmpty,
        reason: 'cancel clean draft after conflict reload',
      );
      saved = await fixture.store.queryTracks(
        query: const TrackQuery(
          sort: TrackSort(
            field: TrackSortField.custom,
            direction: SortDirection.asc,
          ),
        ),
        limit: 100,
      );
      expect(saved.tracks.map((track) => track.title).take(2), <String>[
        '曲 2',
        '曲 10',
      ]);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await fixture.dispose();
    }
  });
}
