import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';

import 'support/s1_02_fixture.dart' show pumpUntil, visibleTrackRowIds;
import 'support/s1_03_support.dart';
import 'support/s1_05_support.dart';

String _text(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data ?? '';

Future<void> _waitRowPresent(WidgetTester tester, String id) async {
  await pumpUntil(
    tester,
    () =>
        find.byKey(ValueKey<String>('playlist-row-$id')).evaluate().isNotEmpty,
    reason: 'playlist row $id present',
  );
}

Future<void> _waitRowAbsent(WidgetTester tester, String id) async {
  await pumpUntil(
    tester,
    () => find.byKey(ValueKey<String>('playlist-row-$id')).evaluate().isEmpty,
    reason: 'playlist row $id absent',
  );
}

Future<void> _waitQueueIds(
  WidgetTester tester,
  S103Library library,
  List<String> expected,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  while (DateTime.now().isBefore(deadline)) {
    final state = await library.store.loadPlaybackState();
    final ids = state.queueTrackIds;
    var same = ids.length == expected.length;
    if (same) {
      for (var i = 0; i < ids.length; i++) {
        if (ids[i] != expected[i]) {
          same = false;
          break;
        }
      }
    }
    if (same) return;
    await tester.pump(const Duration(milliseconds: 50));
  }
  fail('Timed out waiting for queue $expected');
}

Future<void> _tapMenuItem(WidgetTester tester, Key itemKey) async {
  await pumpUntil(
    tester,
    () => find.byKey(itemKey).evaluate().isNotEmpty,
    reason: 'popup menu item appears',
  );
  // Let the popup route finish its fade/scale before tapping its item.
  await tester.pump(const Duration(milliseconds: 350));
  await tester.tap(find.byKey(itemKey));
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _removeTrackViaMenu(
  WidgetTester tester,
  LibraryTrack track,
) async {
  await tester.tap(
    find.byKey(ValueKey<String>('playlist-track-menu-${track.id}')),
  );
  await _tapMenuItem(
    tester,
    ValueKey<String>('playlist-track-remove-${track.id}'),
  );
  await _waitRowAbsent(tester, track.id);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'S1-05 PC8 single remove: immediate, undo at original position, undo conflict reload',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 5);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final t3 = library.byTitle('静音曲 03');
      final t4 = library.byTitle('静音曲 04');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final seeded = await seedPlaylist(
        library,
        requestId: 'seed-remove-1',
        name: '移除测试',
        tracks: <LibraryTrack>[t1, t2, t3],
      );
      final id = seeded.playlist.id;
      try {
        await pumpS105App(tester, library, backend);
        await openPlaylistFromSidebar(tester, seeded);
        await _waitRowPresent(tester, t1.id);
        await _waitRowPresent(tester, t2.id);
        await _waitRowPresent(tester, t3.id);

        // Start playing from the playlist so we can prove remove does not
        // interrupt playback or touch the established queue.
        await tester.tap(find.byKey(const Key('playlist-play-all')));
        await pumpUntil(
          tester,
          () => backend.state == 'playing',
          reason: 'playlist playback starts',
        );
        await _waitQueueIds(tester, library, <String>[t1.id, t2.id, t3.id]);
        final callsBefore = List<String>.of(backend.calls);

        await _removeTrackViaMenu(tester, t2);
        await pumpUntil(
          tester,
          () => find.text('已从歌单移除“静音曲 02”，播放队列不受影响').evaluate().isNotEmpty,
          reason: 'remove undo Snackbar shown',
        );
        expect(_text(tester, const Key('playlist-count')), '2 首歌曲');
        var detail = (await library.store.getPlaylist(id))!;
        expect(detail.items.map((item) => item.trackId).toList(), <String>[
          t1.id,
          t3.id,
        ]);
        expect(detail.playlist.version, 2);
        expect(
          backend.calls,
          callsBefore,
          reason: 'remove never calls the engine',
        );
        expect(backend.state, 'playing');
        expect(_text(tester, const Key('player-title')), '静音曲 01');
        await _waitQueueIds(tester, library, <String>[t1.id, t2.id, t3.id]);

        // Undo restores the original position (middle), not the end.
        await tester.tap(find.text('撤销'));
        await _waitRowPresent(tester, t2.id);
        await tester.pump(const Duration(milliseconds: 150));
        detail = (await library.store.getPlaylist(id))!;
        expect(detail.items.map((item) => item.trackId).toList(), <String>[
          t1.id,
          t2.id,
          t3.id,
        ]);
        expect(detail.playlist.version, 3);
        expect(_text(tester, const Key('playlist-count')), '3 首歌曲');
        // Wait for the page to reflect the restored row before acting again.
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('playlist-row-${t2.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'restored row rendered',
        );

        // Remove again, mutate the playlist externally, then try undo: the
        // stale undo must not write and must reload the latest playlist.
        await _removeTrackViaMenu(tester, t2);
        await pumpUntil(
          tester,
          () => find.textContaining('已从歌单移除“静音曲 02”').evaluate().isNotEmpty,
          reason: 'second remove Snackbar',
        );
        final afterSecondRemove = (await library.store.getPlaylist(id))!;
        expect(afterSecondRemove.playlist.version, 4);
        await library.store.addPlaylistTracks(
          playlistId: id,
          expectedVersion: 4,
          trackIds: <String>[t4.id],
        );
        await tester.tap(find.text('撤销'));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-error')).evaluate().isNotEmpty &&
              _text(tester, const Key('playlist-error')) == '无法撤销：歌单已更新',
          reason: 'stale undo reports conflict and reloads latest',
        );
        expect(_text(tester, const Key('playlist-count')), '3 首歌曲');
        await _waitRowAbsent(tester, t2.id);
        await _waitRowPresent(tester, t4.id);
        detail = (await library.store.getPlaylist(id))!;
        expect(detail.items.map((item) => item.trackId).toList(), <String>[
          t1.id,
          t3.id,
          t4.id,
        ]);
        expect(detail.playlist.version, 5);
        expect(backend.state, 'playing');
        await _waitQueueIds(tester, library, <String>[t1.id, t2.id, t3.id]);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-05 PC8 batch remove: selection mode, confirm cancel, 412 revalidate and retry',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 5);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final t3 = library.byTitle('静音曲 03');
      final t4 = library.byTitle('静音曲 04');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final seeded = await seedPlaylist(
        library,
        requestId: 'seed-batch-1',
        name: '批量移除',
        tracks: <LibraryTrack>[t1, t2, t3, t4],
      );
      final id = seeded.playlist.id;
      try {
        await pumpS105App(tester, library, backend);
        await openPlaylistFromSidebar(tester, seeded);
        await _waitRowPresent(tester, t1.id);
        await _waitRowPresent(tester, t2.id);
        await _waitRowPresent(tester, t3.id);
        await _waitRowPresent(tester, t4.id);

        await tester.tap(find.byKey(const Key('playlist-select')));
        await pumpUntil(
          tester,
          () => find.text('已选 0 首').evaluate().isNotEmpty,
          reason: 'selection mode enters',
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('playlist-remove-selected')),
              )
              .onPressed,
          isNull,
        );
        expect(find.byKey(const Key('playlist-select')), findsNothing);
        await tester.tap(
          find.byKey(ValueKey<String>('playlist-check-${t2.id}')),
        );
        await tester.pump();
        await tester.tap(find.byKey(ValueKey<String>('playlist-row-${t3.id}')));
        await pumpUntil(
          tester,
          () => find.text('已选 2 首').evaluate().isNotEmpty,
          reason: 'two rows selected',
        );
        expect(
          tester
              .widget<Checkbox>(
                find.byKey(ValueKey<String>('playlist-check-${t2.id}')),
              )
              .value,
          isTrue,
        );

        await tester.tap(find.byKey(const Key('playlist-remove-selected')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-remove-confirm-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'batch confirm opens',
        );
        expect(find.text('从歌单移除 2 首歌曲？'), findsOneWidget);
        expect(
          find.text('只从歌单移除，不会停止播放、改变播放队列、删除音频文件、收藏或离线下载。此操作无法撤销。'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<TextButton>(
                find.byKey(const Key('playlist-remove-confirm-cancel')),
              )
              .autofocus,
          isTrue,
          reason: 'batch confirm starts on cancel',
        );
        await tester.tap(
          find.byKey(const Key('playlist-remove-confirm-cancel')),
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-remove-confirm-dialog'))
              .evaluate()
              .isEmpty,
          reason: 'cancel closes batch confirm',
        );
        expect(
          find.byKey(const Key('playlist-remove-confirm-dialog')),
          findsNothing,
        );
        expect(await library.store.getPlaylist(id), isNotNull);
        expect((await library.store.getPlaylist(id))!.playlist.version, 1);
        expect(find.text('已选 2 首'), findsOneWidget);
        expect(
          find.byKey(ValueKey<String>('playlist-row-${t2.id}')),
          findsOneWidget,
        );

        // External version bump: cached selection must survive a 412 reload.
        await library.store.updatePlaylistInfo(
          playlistId: id,
          expectedVersion: 1,
          name: '批量移除',
          description: '外部更新',
        );
        await tester.tap(find.byKey(const Key('playlist-remove-selected')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-remove-confirm-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'confirm reopens',
        );
        await tester.tap(
          find.byKey(const Key('playlist-remove-confirm-submit')),
        );
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-error')).evaluate().isNotEmpty &&
              _text(tester, const Key('playlist-error')) ==
                  '歌单已更新，已为你重新校验，请确认后再试。',
          reason: 'batch remove 412 revalidates',
        );
        final afterConflict = (await library.store.getPlaylist(id))!;
        expect(afterConflict.items.length, 4);
        expect(afterConflict.playlist.version, 2);
        expect(find.text('已选 2 首'), findsWidgets);
        expect(find.byKey(const Key('playlist-select')), findsNothing);

        // Retry after revalidation succeeds with the current version.
        await tester.tap(find.byKey(const Key('playlist-remove-selected')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-remove-confirm-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'retry confirm opens',
        );
        await tester.tap(
          find.byKey(const Key('playlist-remove-confirm-submit')),
        );
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-select')).evaluate().isNotEmpty &&
              _text(tester, const Key('playlist-count')) == '2 首歌曲',
          reason: 'batch remove succeeds and exits selection',
        );
        final finalDetail = (await library.store.getPlaylist(id))!;
        expect(finalDetail.items.map((item) => item.trackId).toList(), <String>[
          t1.id,
          t4.id,
        ]);
        expect(finalDetail.playlist.version, 3);
        expect(find.byKey(const Key('playlist-error')), findsNothing);
        await _waitRowAbsent(tester, t2.id);
        await _waitRowAbsent(tester, t3.id);
        await pumpUntil(
          tester,
          () => tester
              .widget<TextButton>(find.byKey(const Key('playlist-select')))
              .focusNode!
              .hasFocus,
          reason: 'focus returns to select after batch remove',
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-05 PC8 delete: more menu, conflict error stays, retry removes only playlist and falls back',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 4);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final seeded = await seedPlaylist(
        library,
        requestId: 'seed-delete-1',
        name: '待删歌单',
        tracks: <LibraryTrack>[t1, t2],
      );
      final id = seeded.playlist.id;
      try {
        await pumpS105App(tester, library, backend);
        await openPlaylistFromSidebar(tester, seeded);
        await _waitRowPresent(tester, t1.id);
        await tester.tap(find.byKey(const Key('playlist-play-all')));
        await pumpUntil(
          tester,
          () => backend.state == 'playing',
          reason: 'playlist playing before delete',
        );
        await _waitQueueIds(tester, library, <String>[t1.id, t2.id]);
        final callsBefore = List<String>.of(backend.calls);

        await tester.tap(find.byKey(const Key('playlist-more')));
        await _tapMenuItem(tester, const Key('playlist-more-delete'));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-delete-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'delete confirmation opens',
        );
        expect(find.text('删除歌单“待删歌单”？'), findsOneWidget);
        expect(
          find.text('只会删除歌单，不会删除音频文件、收藏、离线下载或当前播放队列。此操作无法撤销。'),
          findsOneWidget,
        );
        await pumpUntil(
          tester,
          () => tester
              .widget<TextButton>(
                find.byKey(const Key('playlist-delete-cancel')),
              )
              .focusNode!
              .hasFocus,
          reason: 'delete confirmation starts on cancel',
        );

        // External update bumps the version: first delete fails in place.
        await library.store.updatePlaylistInfo(
          playlistId: id,
          expectedVersion: 1,
          name: '删除前更新',
          description: '外部更新',
        );
        await tester.tap(find.byKey(const Key('playlist-delete-confirm')));
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('playlist-delete-error'))
                  .evaluate()
                  .isNotEmpty &&
              _text(tester, const Key('playlist-delete-error')) == '删除失败，请重试。',
          reason: 'delete conflict error shown inline',
        );
        expect(find.byKey(const Key('playlist-delete-dialog')), findsOneWidget);
        expect(await library.store.getPlaylist(id), isNotNull);
        // The dialog now shows the latest name/summary explicitly, so the second
        // click confirms deleting that latest version rather than silently bumping.
        expect(find.text('删除歌单“删除前更新”？'), findsOneWidget);
        expect(
          _text(tester, const Key('playlist-delete-conflict-summary')),
          '电脑上的最新内容：名称“删除前更新”，描述“外部更新”（2 首歌曲）。再次点击“删除歌单”将删除这个最新版本。',
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('playlist-delete-confirm')),
              )
              .onPressed,
          isNotNull,
        );

        // The dialog refreshed its expected version, so retry succeeds.
        await tester.tap(find.byKey(const Key('playlist-delete-confirm')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-delete-dialog'))
              .evaluate()
              .isEmpty,
          reason: 'delete confirmation closes',
        );
        await pumpUntil(
          tester,
          () => find.byKey(const Key('playlist-page')).evaluate().isEmpty,
          reason: 'fallback view replaces the deleted playlist',
        );
        await pumpUntil(
          tester,
          () => find.text('已删除歌单“删除前更新”').evaluate().isNotEmpty,
          reason: 'deleted toast uses the latest confirmed name',
        );
        expect(await library.store.getPlaylist(id), isNull);
        expect(find.byKey(Key('nav-playlist-$id')), findsNothing);
        expect(
          visibleTrackRowIds(tester),
          isNotEmpty,
          reason: 'back to All Songs',
        );
        expect(await library.store.countTracks(), 4, reason: 'tracks stayed');
        expect(
          backend.calls,
          callsBefore,
          reason: 'deleting never calls the engine',
        );
        expect(backend.state, 'playing');
        await _waitQueueIds(tester, library, <String>[t1.id, t2.id]);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-05 sidebar playlist menus: edit info from sidebar then delete selected',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 4);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final seeded = await seedPlaylist(
        library,
        requestId: 'seed-sidebar-1',
        name: '侧栏歌单',
        tracks: <LibraryTrack>[t1, t2],
      );
      final id = seeded.playlist.id;
      try {
        await pumpS105App(tester, library, backend);
        await openPlaylistFromSidebar(tester, seeded);
        await _waitRowPresent(tester, t1.id);

        // The sidebar … is always in the DOM/focusable, visually revealed on
        // row hover (PRD PC8).
        final menuVisibility = find.byKey(Key('playlist-menu-visibility-$id'));
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(milliseconds: 150));
        expect(tester.widget<AnimatedOpacity>(menuVisibility).opacity, 0);
        final hover = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await hover.addPointer(location: Offset.zero);
        addTearDown(hover.removePointer);
        await hover.moveTo(
          tester.getCenter(find.byKey(Key('nav-playlist-$id'))),
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          tester.widget<AnimatedOpacity>(menuVisibility).opacity,
          1,
          reason: 'hovering the playlist row reveals its menu',
        );
        await hover.moveTo(const Offset(1100, 840));
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.widget<AnimatedOpacity>(menuVisibility).opacity, 0);

        await tester.tap(find.byKey(Key('playlist-menu-$id')));
        await pumpUntil(
          tester,
          () => find.byKey(Key('playlist-menu-edit-$id')).evaluate().isNotEmpty,
          reason: 'sidebar playlist menu opens',
        );
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('编辑歌单信息'), findsOneWidget);
        expect(find.text('删除歌单…'), findsOneWidget);
        await tester.tap(find.byKey(Key('playlist-menu-edit-$id')));
        await tester.pump(const Duration(milliseconds: 100));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-edit-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'sidebar edit dialog opens',
        );
        await tester.enterText(
          find.byKey(const Key('playlist-edit-name')),
          '侧栏新名',
        );
        await tester.tap(find.byKey(const Key('playlist-edit-save')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-edit-dialog')).evaluate().isEmpty,
          reason: 'sidebar edit saves',
        );
        await pumpUntil(
          tester,
          () => _text(tester, const Key('playlist-title')) == '侧栏新名',
          reason: 'open page refreshes after sidebar edit',
        );
        await pumpUntil(
          tester,
          () => find.text('歌单信息已保存').evaluate().isNotEmpty,
          reason: 'sidebar edit toast',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('playlist-title'))).data,
          '侧栏新名',
        );
        expect(find.text('侧栏新名'), findsWidgets);
        expect((await library.store.getPlaylist(id))!.playlist.version, 2);

        await tester.tap(find.byKey(Key('playlist-menu-$id')));
        await _tapMenuItem(tester, Key('playlist-menu-delete-$id'));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-delete-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'sidebar delete dialog opens',
        );
        expect(find.text('删除歌单“侧栏新名”？'), findsOneWidget);
        await tester.tap(find.byKey(const Key('playlist-delete-confirm')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-delete-dialog'))
              .evaluate()
              .isEmpty,
          reason: 'sidebar delete closes dialog',
        );
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-page')).evaluate().isEmpty &&
              visibleTrackRowIds(tester).isNotEmpty,
          reason: 'sidebar delete falls back to previous view',
        );
        await pumpUntil(
          tester,
          () => find.text('已删除歌单“侧栏新名”').evaluate().isNotEmpty,
          reason: 'sidebar delete toast',
        );
        expect(await library.store.getPlaylist(id), isNull);
        expect(find.byKey(Key('nav-playlist-$id')), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets('S1-05 leaving the playlist dismisses the undo snackbar', (
    WidgetTester tester,
  ) async {
    final library = await createS103Library(count: 3);
    final t1 = library.byTitle('静音曲 01');
    final t2 = library.byTitle('静音曲 02');
    final backend = FakeAudioBackend(durations: library.durationByPath);
    final seeded = await seedPlaylist(
      library,
      requestId: 'seed-leave-1',
      name: '离开撤销',
      tracks: <LibraryTrack>[t1, t2],
    );
    try {
      await pumpS105App(tester, library, backend);
      await openPlaylistFromSidebar(tester, seeded);
      await _waitRowPresent(tester, t1.id);
      await _removeTrackViaMenu(tester, t2);
      await pumpUntil(
        tester,
        () => find.text('已从歌单移除“静音曲 02”，播放队列不受影响').evaluate().isNotEmpty,
        reason: 'remove undo Snackbar shown',
      );
      await tester.tap(find.byKey(const Key('nav-all-songs')));
      await pumpUntil(
        tester,
        () => visibleTrackRowIds(tester).isNotEmpty,
        reason: 'navigated to All Songs',
      );
      await pumpUntil(
        tester,
        () => find.text('已从歌单移除“静音曲 02”，播放队列不受影响').evaluate().isEmpty,
        reason: 'undo Snackbar dismissed when leaving the playlist',
      );
      expect(find.text('撤销'), findsNothing);
      expect(await library.store.getPlaylist(seeded.playlist.id), isNotNull);
      expect(
        (await library.store.getPlaylist(seeded.playlist.id))!.items
            .map((item) => item.trackId)
            .toList(),
        <String>[t1.id],
        reason: 'remove still persisted after leaving',
      );
      // Returning shows the updated playlist, not a resurrected item.
      await openPlaylistFromSidebar(tester, seeded);
      await _waitRowPresent(tester, t1.id);
      expect(
        find.byKey(ValueKey<String>('playlist-row-${t2.id}')),
        findsNothing,
      );
      expect(_text(tester, const Key('playlist-count')), '1 首歌曲');
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await library.dispose();
    }
  });
}
