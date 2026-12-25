import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/s1_02_fixture.dart' show pumpUntil;
import 'support/s1_03_support.dart';
import 'support/s1_05_support.dart';

String _text(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data ?? '';

Future<void> _openQueueSaveDialog(
  WidgetTester tester, {
  bool openPanel = true,
}) async {
  if (openPanel) {
    await tester.tap(find.byKey(const Key('player-queue-toggle')));
    await pumpUntil(
      tester,
      () => find.byKey(const Key('queue-panel')).evaluate().isNotEmpty,
      reason: 'queue panel opens',
    );
  }
  await tester.tap(find.byKey(const Key('queue-save-playlist')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('save-queue-dialog')).evaluate().isNotEmpty,
    reason: 'save queue dialog opens',
  );
}

Future<void> _tapPopupItem(WidgetTester tester, Key itemKey) async {
  await pumpUntil(
    tester,
    () => find.byKey(itemKey).evaluate().isNotEmpty,
    reason: 'popup item appears',
  );
  await tester.pump(const Duration(milliseconds: 350));
  await tester.tap(find.byKey(itemKey));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'S1-05 PC7 save form validates names/description and trims on success',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3);
      final t1 = library.byTitle('静音曲 01');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      await library.store.savePlaybackState(
        PlaybackStateRecord(
          queueTrackIds: <String>[t1.id],
          currentIndex: 0,
          positionMs: 0,
          playMode: 'sequential',
          volume: 1.0,
        ),
      );
      try {
        await pumpS105App(tester, library, backend);
        await _openQueueSaveDialog(tester);

        await tester.enterText(find.byKey(const Key('save-queue-name')), '');
        await tester.tap(find.byKey(const Key('save-queue-submit')));
        await pumpUntil(
          tester,
          () => find.text('请输入歌单名称').evaluate().isNotEmpty,
          reason: 'empty name inline error',
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('save-queue-name')))
              .focusNode!
              .hasFocus,
          isTrue,
          reason: 'invalid name is focused',
        );
        expect(await library.store.listPlaylists(), isEmpty);

        await tester.enterText(
          find.byKey(const Key('save-queue-name')),
          'a' * 61,
        );
        await tester.tap(find.byKey(const Key('save-queue-submit')));
        await pumpUntil(
          tester,
          () => find.text('歌单名称不能超过 60 个字').evaluate().isNotEmpty,
          reason: 'overlong name inline error',
        );

        await tester.enterText(
          find.byKey(const Key('save-queue-name')),
          'a' * 60,
        );
        await tester.enterText(
          find.byKey(const Key('save-queue-description')),
          'd' * 301,
        );
        await tester.tap(find.byKey(const Key('save-queue-submit')));
        await pumpUntil(
          tester,
          () => find.text('描述不能超过 300 个字').evaluate().isNotEmpty,
          reason: 'overlong description inline error',
        );
        expect(
          find.text('301/300'),
          findsOneWidget,
          reason: 'counter counts the same UTF-16 units as validation',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('save-queue-description')),
              )
              .focusNode!
              .hasFocus,
          isTrue,
          reason: 'invalid description is focused',
        );
        expect(await library.store.listPlaylists(), isEmpty);

        await tester.enterText(
          find.byKey(const Key('save-queue-name')),
          '  ${'a' * 60}  ',
        );
        await tester.enterText(
          find.byKey(const Key('save-queue-description')),
          '  ${'d' * 300}  ',
        );
        await tester.pump();
        expect(
          find.text('300/300'),
          findsOneWidget,
          reason: 'counter follows trimmed text (300 + trailing spaces)',
        );
        await tester.tap(find.byKey(const Key('save-queue-submit')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('save-queue-dialog')).evaluate().isEmpty,
          reason: 'valid form saves',
        );
        final lists = await library.store.listPlaylists();
        expect(lists.length, 1);
        final stored = (await library.store.getPlaylist(lists.single.id))!;
        expect(stored.playlist.name.length, 60);
        expect(stored.playlist.name.trim().length, 60);
        expect(stored.playlist.description.length, 300);
        expect(stored.playlist.description.trim().length, 300);
        expect(stored.items.single.trackId, t1.id);
        expect(backend.calls, isEmpty, reason: 'queue save never plays');
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets('S1-05 PC8 add songs 412 revalidates selection and retries', (
    WidgetTester tester,
  ) async {
    final library = await createS103Library(count: 6);
    final t1 = library.byTitle('静音曲 01');
    final t2 = library.byTitle('静音曲 02');
    final t3 = library.byTitle('静音曲 03');
    final t4 = library.byTitle('静音曲 04');
    final backend = FakeAudioBackend(durations: library.durationByPath);
    final seeded = await seedPlaylist(
      library,
      requestId: 'seed-add-conflict-1',
      name: '加歌冲突',
      tracks: <LibraryTrack>[t1],
    );
    final id = seeded.playlist.id;
    try {
      await pumpS105App(tester, library, backend);
      await openPlaylistFromSidebar(tester, seeded);
      await pumpUntil(
        tester,
        () => find
            .byKey(ValueKey<String>('playlist-row-${t1.id}'))
            .evaluate()
            .isNotEmpty,
        reason: 'playlist detail loads',
      );
      await tester.tap(find.byKey(const Key('playlist-add-songs')));
      await pumpUntil(
        tester,
        () => find
            .byKey(ValueKey<String>('playlist-add-row-${t2.id}'))
            .evaluate()
            .isNotEmpty,
        reason: 'add picker loads',
      );
      await tester.tap(
        find.byKey(ValueKey<String>('playlist-add-row-${t2.id}')),
      );
      await tester.tap(
        find.byKey(ValueKey<String>('playlist-add-row-${t3.id}')),
      );
      await pumpUntil(
        tester,
        () => find.text('已选 2 首').evaluate().isNotEmpty,
        reason: 'two tracks selected',
      );

      // Another writer adds 02 while the dialog holds version 1.
      await library.store.addPlaylistTracks(
        playlistId: id,
        expectedVersion: 1,
        trackIds: <String>[t2.id],
      );
      await tester.tap(find.byKey(const Key('playlist-add-submit')));
      await pumpUntil(
        tester,
        () =>
            find.byKey(const Key('playlist-add-error')).evaluate().isNotEmpty &&
            _text(tester, const Key('playlist-add-error')) ==
                '歌单已更新，已为你重新校验，请确认后再试。',
        reason: 'add 412 error shown',
      );
      expect(find.byKey(const Key('playlist-add-dialog')), findsOneWidget);
      expect(find.text('已选 1 首'), findsOneWidget);
      expect(
        tester
            .widget<InkWell>(
              find.byKey(ValueKey<String>('playlist-add-row-${t2.id}')),
            )
            .onTap,
        isNull,
        reason: 'newly added 02 is now disabled',
      );
      expect(
        find.byKey(ValueKey<String>('playlist-add-added-${t2.id}')),
        findsOneWidget,
      );
      expect(find.text('添加 1 首'), findsOneWidget);
      final afterConflict = (await library.store.getPlaylist(id))!;
      expect(afterConflict.playlist.version, 2);
      expect(afterConflict.items.map((item) => item.trackId).toList(), <String>[
        t1.id,
        t2.id,
      ]);

      await tester.tap(find.byKey(const Key('playlist-add-submit')));
      await pumpUntil(
        tester,
        () => find.byKey(const Key('playlist-add-dialog')).evaluate().isEmpty,
        reason: 'retry closes add dialog',
      );
      await pumpUntil(
        tester,
        () => find.text('已添加 1 首歌曲').evaluate().isNotEmpty,
        reason: 'only the remaining track is added',
      );
      final finalDetail = (await library.store.getPlaylist(id))!;
      expect(finalDetail.items.map((item) => item.trackId).toList(), <String>[
        t1.id,
        t2.id,
        t3.id,
      ]);
      expect(finalDetail.playlist.version, 3);
      expect(_text(tester, const Key('playlist-count')), '3 首歌曲');

      // Second conflict: cancel after reloading must refresh the stale page.
      await tester.tap(find.byKey(const Key('playlist-add-songs')));
      await pumpUntil(
        tester,
        () => find
            .byKey(ValueKey<String>('playlist-add-row-${t4.id}'))
            .evaluate()
            .isNotEmpty,
        reason: 'add picker reopens for cancel-conflict test',
      );
      await tester.tap(
        find.byKey(ValueKey<String>('playlist-add-row-${t4.id}')),
      );
      await tester.pump();
      await library.store.addPlaylistTracks(
        playlistId: id,
        expectedVersion: 3,
        trackIds: <String>[t4.id],
      );
      await tester.tap(find.byKey(const Key('playlist-add-submit')));
      await pumpUntil(
        tester,
        () =>
            find.byKey(const Key('playlist-add-error')).evaluate().isNotEmpty &&
            _text(tester, const Key('playlist-add-error')) ==
                '歌单已更新，已为你重新校验，请确认后再试。',
        reason: 'second add conflict shown',
      );
      expect(find.text('已选 0 首'), findsOneWidget);
      await tester.tap(find.byKey(const Key('playlist-add-close')));
      await pumpUntil(
        tester,
        () => find.byKey(const Key('playlist-add-dialog')).evaluate().isEmpty,
        reason: 'add dialog cancelled after conflict',
      );
      await pumpUntil(
        tester,
        () => _text(tester, const Key('playlist-count')) == '4 首歌曲',
        reason: 'page refreshes after cancelling a conflicted add dialog',
      );
      expect(
        find.byKey(ValueKey<String>('playlist-row-${t4.id}')),
        findsOneWidget,
        reason: 'externally added row appears after dialog cancel',
      );
      expect((await library.store.getPlaylist(id))!.playlist.version, 4);
      await pumpUntil(
        tester,
        () => tester
            .widget<OutlinedButton>(find.byKey(const Key('playlist-add-songs')))
            .focusNode!
            .hasFocus,
        reason:
            'focus returns to add songs after cancelling a conflicted dialog',
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await library.dispose();
    }
  });

  testWidgets('S1-05 empty playlist and missing track behavior', (
    WidgetTester tester,
  ) async {
    // Empty playlist: exact empty copy, disabled play all/select, add from empty.
    final lib1 = await createS103Library(count: 4);
    final e2 = lib1.byTitle('静音曲 02');
    final b1 = FakeAudioBackend(durations: lib1.durationByPath);
    final empty = await seedPlaylist(
      lib1,
      requestId: 'seed-empty-1',
      name: '空歌单',
    );
    try {
      await pumpS105App(tester, lib1, b1);
      await openPlaylistFromSidebar(tester, empty);
      await pumpUntil(
        tester,
        () => find.byKey(const Key('playlist-empty-add')).evaluate().isNotEmpty,
        reason: 'empty playlist state shown',
      );
      expect(find.text('这个歌单还是空的'), findsOneWidget);
      expect(find.text('从电脑曲库添加歌曲。也可以把播放队列存为歌单。'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('playlist-play-all')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('playlist-select')))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const Key('playlist-empty-add')));
      await pumpUntil(
        tester,
        () => find
            .byKey(ValueKey<String>('playlist-add-row-${e2.id}'))
            .evaluate()
            .isNotEmpty,
        reason: 'add dialog opens from empty state',
      );
      await tester.tap(
        find.byKey(ValueKey<String>('playlist-add-row-${e2.id}')),
      );
      await tester.pump();
      expect(find.text('已选 1 首'), findsOneWidget);
      await tester.tap(find.byKey(const Key('playlist-add-submit')));
      await pumpUntil(
        tester,
        () => find.byKey(const Key('playlist-add-dialog')).evaluate().isEmpty,
        reason: 'empty playlist add closes dialog',
      );
      await pumpUntil(
        tester,
        () => find
            .byKey(ValueKey<String>('playlist-row-${e2.id}'))
            .evaluate()
            .isNotEmpty,
        reason: 'first track appears',
      );
      expect(find.byKey(const Key('playlist-empty-add')), findsNothing);
      expect(_text(tester, const Key('playlist-count')), '1 首歌曲');
      final lib1Detail = (await lib1.store.getPlaylist(empty.playlist.id))!;
      expect(lib1Detail.items.single.trackId, e2.id);
      expect(lib1Detail.playlist.version, 2);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await lib1.dispose();
    }

    // Missing track stays in the playlist, is marked, and is skipped on play.
    final lib2 = await createS103Library(count: 4);
    await lib2.deleteFileAndRescan('静音曲 01');
    final m1 = lib2.byTitle('静音曲 01');
    final m2 = lib2.byTitle('静音曲 02');
    final m3 = lib2.byTitle('静音曲 03');
    expect(m1.isMissing, isTrue);
    final b2 = FakeAudioBackend(durations: lib2.durationByPath);
    final missingPlaylist = await seedPlaylist(
      lib2,
      requestId: 'seed-missing-1',
      name: '含缺失',
      tracks: <LibraryTrack>[m1, m2, m3],
    );
    try {
      await pumpS105App(tester, lib2, b2);
      await openPlaylistFromSidebar(tester, missingPlaylist);
      await pumpUntil(
        tester,
        () => find
            .byKey(ValueKey<String>('playlist-row-${m1.id}'))
            .evaluate()
            .isNotEmpty,
        reason: 'missing playlist rows load',
      );
      expect(_text(tester, const Key('playlist-count')), '3 首歌曲');
      expect(find.textContaining('文件不可用'), findsWidgets);
      await tester.tap(find.byKey(const Key('playlist-play-all')));
      await pumpUntil(
        tester,
        () =>
            b2.state == 'playing' &&
            _text(tester, const Key('player-title')) == '静音曲 02',
        reason: 'play all skips the missing first track',
      );
      await pumpUntil(
        tester,
        () => find.text('已跳过 1 首不可用歌曲').evaluate().isNotEmpty,
        reason: 'skip count notice shown',
      );
      expect(
        find.byKey(ValueKey<String>('playlist-row-${m1.id}')),
        findsOneWidget,
        reason: 'missing entry is not removed by playback',
      );
      expect(_text(tester, const Key('playlist-count')), '3 首歌曲');
      final detail = (await lib2.store.getPlaylist(
        missingPlaylist.playlist.id,
      ))!;
      expect(detail.items.map((item) => item.trackId).toList(), <String>[
        m1.id,
        m2.id,
        m3.id,
      ]);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await lib2.dispose();
    }
  });

  testWidgets(
    'S1-05 playlist edits persist across store reopen/HomeShell rebuild',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 4, persistent: true);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final t3 = library.byTitle('静音曲 03');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final seeded = await seedPlaylist(
        library,
        requestId: 'seed-persist-1',
        name: '旧名',
        tracks: <LibraryTrack>[t1, t2],
      );
      final id = seeded.playlist.id;
      try {
        await pumpS105App(tester, library, backend);
        await openPlaylistFromSidebar(tester, seeded);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('playlist-row-${t1.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'persist fixture loads',
        );
        await tester.tap(find.byKey(const Key('playlist-edit')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-edit-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'persist edit opens',
        );
        await tester.enterText(
          find.byKey(const Key('playlist-edit-name')),
          '持久化歌单',
        );
        await tester.tap(find.byKey(const Key('playlist-edit-save')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-edit-dialog')).evaluate().isEmpty,
          reason: 'persist edit saves',
        );
        await tester.tap(find.byKey(const Key('playlist-add-songs')));
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('playlist-add-row-${t3.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'persist add opens',
        );
        await tester.tap(
          find.byKey(ValueKey<String>('playlist-add-row-${t3.id}')),
        );
        await tester.pump();
        expect(find.text('已选 1 首'), findsOneWidget);
        await tester.tap(find.byKey(const Key('playlist-add-submit')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('playlist-add-dialog')).evaluate().isEmpty,
          reason: 'persist add saves',
        );
        final beforeClose = (await library.store.getPlaylist(id))!;
        expect(beforeClose.playlist.name, '持久化歌单');
        expect(beforeClose.playlist.version, 3);
        expect(beforeClose.items.length, 3);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 200));
        await library.closeStore();
        await library.reopenStore();
        await pumpS105App(
          tester,
          library,
          FakeAudioBackend(durations: library.durationByPath),
        );
        expect(find.byKey(Key('nav-playlist-$id')), findsOneWidget);
        expect(find.text('持久化歌单'), findsWidgets);
        await openPlaylistFromSidebar(tester, beforeClose);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('playlist-row-${t3.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'persisted playlist rows reload',
        );
        expect(_text(tester, const Key('playlist-title')), '持久化歌单');
        expect(_text(tester, const Key('playlist-count')), '3 首歌曲');
        final afterReopen = (await library.store.getPlaylist(id))!;
        expect(afterReopen.items.map((item) => item.trackId).toList(), <String>[
          t1.id,
          t2.id,
          t3.id,
        ]);
        expect(afterReopen.playlist.version, 3);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-05 write failure keeps edit input inline and retry succeeds',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3, persistent: true);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final seeded = await seedPlaylist(
        library,
        requestId: 'seed-failure-1',
        name: '失败测试',
        description: '原描述',
        tracks: <LibraryTrack>[t1, t2],
      );
      final id = seeded.playlist.id;
      sqlite.Database? raw;
      try {
        await pumpS105App(tester, library, backend);
        await openPlaylistFromSidebar(tester, seeded);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('playlist-row-${t1.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'failure fixture loads',
        );
        await tester.tap(find.byKey(const Key('playlist-edit')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-edit-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'failure edit dialog opens',
        );
        await tester.enterText(
          find.byKey(const Key('playlist-edit-name')),
          '失败重试名',
        );
        await tester.enterText(
          find.byKey(const Key('playlist-edit-description')),
          '保留的描述',
        );
        // A separate SQLite connection injects a transient write failure only.
        raw = sqlite.sqlite3.open(library.dbPath!);
        raw.execute(
          "CREATE TRIGGER pm_test_fail_playlist_update "
          "BEFORE UPDATE ON playlists BEGIN "
          "SELECT RAISE(ABORT, 'forced failure'); END;",
        );
        await tester.tap(find.byKey(const Key('playlist-edit-save')));
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('playlist-edit-error'))
                  .evaluate()
                  .isNotEmpty &&
              _text(tester, const Key('playlist-edit-error')) == '保存失败，请重试。',
          reason: 'write failure shown inline',
        );
        expect(find.byKey(const Key('playlist-edit-dialog')), findsOneWidget);
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('playlist-edit-name')))
              .controller!
              .text,
          '失败重试名',
          reason: 'draft name retained after failure',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('playlist-edit-description')),
              )
              .controller!
              .text,
          '保留的描述',
        );
        final unchanged = (await library.store.getPlaylist(id))!;
        expect(unchanged.playlist.name, '失败测试');
        expect(unchanged.playlist.version, 1);
        expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('playlist-edit-save')))
              .onPressed,
          isNotNull,
          reason: 'save re-enabled after failure',
        );
        raw.execute('DROP TRIGGER pm_test_fail_playlist_update;');
        raw.dispose();
        raw = null;
        await tester.tap(find.byKey(const Key('playlist-edit-save')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-edit-dialog')).evaluate().isEmpty,
          reason: 'retry succeeds after failure removed',
        );
        await pumpUntil(
          tester,
          () => _text(tester, const Key('playlist-title')) == '失败重试名',
          reason: 'retried name applied',
        );
        final saved = (await library.store.getPlaylist(id))!;
        expect(saved.playlist.name, '失败重试名');
        expect(saved.playlist.description, '保留的描述');
        expect(saved.playlist.version, 2);
      } finally {
        raw?.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-05 external deletion in edit/add/delete dialogs stops invalid retries',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 4);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final t3 = library.byTitle('静音曲 03');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final a = await seedPlaylist(
        library,
        requestId: 'gone-edit-a',
        name: '待外部删除',
        tracks: <LibraryTrack>[t1, t2],
      );
      final b = await seedPlaylist(
        library,
        requestId: 'gone-delete-b',
        name: '删除框消失',
        tracks: <LibraryTrack>[t3],
      );
      final c = await seedPlaylist(
        library,
        requestId: 'gone-add-c',
        name: '加歌消失',
        tracks: <LibraryTrack>[t1],
      );
      try {
        await pumpS105App(tester, library, backend);

        // Edit: save after external delete shows a terminal state, no retry.
        await openPlaylistFromSidebar(tester, a);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('playlist-row-${t1.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'gone-edit fixture opens',
        );
        await tester.tap(find.byKey(const Key('playlist-edit')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-edit-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'gone-edit dialog opens',
        );
        await tester.enterText(
          find.byKey(const Key('playlist-edit-name')),
          '我的新名',
        );
        await library.store.deletePlaylist(
          playlistId: a.playlist.id,
          expectedVersion: 1,
        );
        await tester.tap(find.byKey(const Key('playlist-edit-save')));
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('playlist-edit-error'))
                  .evaluate()
                  .isNotEmpty &&
              _text(tester, const Key('playlist-edit-error')) == '歌单已被删除',
          reason: 'edit save reports playlist deleted',
        );
        expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('playlist-edit-save')))
              .onPressed,
          isNull,
          reason: 'deleted playlist cannot be saved again',
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('playlist-edit-name')))
              .enabled,
          isFalse,
        );
        await tester.tap(find.byKey(const Key('playlist-edit-cancel')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-edit-dialog')).evaluate().isEmpty,
          reason: 'gone-edit dialog closes',
        );
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('playlist-missing-message'))
                  .evaluate()
                  .isNotEmpty &&
              _text(tester, const Key('playlist-missing-message')) == '找不到这个歌单',
          reason: 'page leaves stale detail after cancelled gone-edit dialog',
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(Key('nav-playlist-${a.playlist.id}'))
              .evaluate()
              .isEmpty,
          reason: 'sidebar drops externally deleted playlist',
        );

        // Delete dialog: a conflict that resolves to gone disables delete.
        await tester.tap(find.byKey(Key('nav-playlist-${b.playlist.id}')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-page')).evaluate().isNotEmpty &&
              _text(tester, const Key('playlist-title')) == '删除框消失',
          reason: 'gone-delete fixture opens',
        );
        await tester.tap(find.byKey(const Key('playlist-more')));
        await _tapPopupItem(tester, const Key('playlist-more-delete'));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-delete-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'gone-delete dialog opens',
        );
        await library.store.deletePlaylist(
          playlistId: b.playlist.id,
          expectedVersion: 1,
        );
        await tester.tap(find.byKey(const Key('playlist-delete-confirm')));
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('playlist-delete-error'))
                  .evaluate()
                  .isNotEmpty &&
              _text(tester, const Key('playlist-delete-error')) == '歌单已被删除',
          reason: 'delete reports gone playlist',
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('playlist-delete-confirm')),
              )
              .onPressed,
          isNull,
        );
        expect(
          find.byKey(const Key('playlist-delete-conflict-summary')),
          findsNothing,
        );
        await tester.tap(find.byKey(const Key('playlist-delete-cancel')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-delete-dialog'))
              .evaluate()
              .isEmpty,
          reason: 'gone-delete dialog closes',
        );
        await pumpUntil(
          tester,
          () =>
              _text(tester, const Key('playlist-missing-message')) == '找不到这个歌单',
          reason: 'page refreshes to missing after gone delete dialog',
        );

        // Add dialog: conflict resolution to gone disables submit.
        await tester.tap(find.byKey(Key('nav-playlist-${c.playlist.id}')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-page')).evaluate().isNotEmpty &&
              _text(tester, const Key('playlist-title')) == '加歌消失',
          reason: 'gone-add fixture opens',
        );
        await tester.tap(find.byKey(const Key('playlist-add-songs')));
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('playlist-add-row-${t2.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'gone-add dialog loads',
        );
        await tester.tap(
          find.byKey(ValueKey<String>('playlist-add-row-${t2.id}')),
        );
        await tester.pump();
        await library.store.deletePlaylist(
          playlistId: c.playlist.id,
          expectedVersion: 1,
        );
        await tester.tap(find.byKey(const Key('playlist-add-submit')));
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('playlist-add-error'))
                  .evaluate()
                  .isNotEmpty &&
              _text(tester, const Key('playlist-add-error')) == '歌单已被删除',
          reason: 'add reports gone playlist',
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('playlist-add-submit')),
              )
              .onPressed,
          isNull,
        );
        await tester.tap(find.byKey(const Key('playlist-add-close')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('playlist-add-dialog')).evaluate().isEmpty,
          reason: 'gone-add dialog closes',
        );
        await pumpUntil(
          tester,
          () =>
              _text(tester, const Key('playlist-missing-message')) == '找不到这个歌单',
          reason: 'page refreshes to missing after gone add dialog',
        );
        expect(await library.store.listPlaylists(), isEmpty);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-05 playlist load failure retries; sidebar re-click reloads and clears banner',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3, persistent: true);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final seeded = await seedPlaylist(
        library,
        requestId: 'load-retry-1',
        name: '加载失败重试',
        tracks: <LibraryTrack>[t1, t2],
      );
      final id = seeded.playlist.id;
      sqlite.Database? raw;
      try {
        await pumpS105App(tester, library, backend);
        raw = sqlite.sqlite3.open(library.dbPath!);
        // Simulate a transient read failure for playlist members only.
        raw.execute(
          'ALTER TABLE playlist_items RENAME TO playlist_items_hidden;',
        );
        await tester.tap(find.byKey(Key('nav-playlist-$id')));
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('playlist-missing-message'))
                  .evaluate()
                  .isNotEmpty &&
              _text(tester, const Key('playlist-missing-message')) ==
                  '加载歌单失败，请重试。',
          reason: 'load failure is distinguished from not-found',
        );
        expect(find.byKey(const Key('playlist-load-retry')), findsOneWidget);
        expect(find.text('找不到这个歌单'), findsNothing);
        raw.execute(
          'ALTER TABLE playlist_items_hidden RENAME TO playlist_items;',
        );
        await tester.tap(find.byKey(const Key('playlist-load-retry')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-page')).evaluate().isNotEmpty &&
              _text(tester, const Key('playlist-title')) == '加载失败重试',
          reason: 'retry loads the playlist after the temporary failure',
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('playlist-row-${t1.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'retried playlist rows render',
        );

        // Sidebar re-click asks the open page to reload; failure shows a banner
        // without discarding the already loaded detail, and success clears it.
        raw.execute(
          'ALTER TABLE playlist_items RENAME TO playlist_items_hidden;',
        );
        await tester.tap(find.byKey(Key('nav-playlist-$id')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-error')).evaluate().isNotEmpty &&
              _text(tester, const Key('playlist-error')) == '加载歌单失败，请重试。',
          reason: 'sidebar re-click triggers a silent reload failure banner',
        );
        expect(_text(tester, const Key('playlist-title')), '加载失败重试');
        raw.execute(
          'ALTER TABLE playlist_items_hidden RENAME TO playlist_items;',
        );
        await tester.tap(find.byKey(Key('nav-playlist-$id')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-error')).evaluate().isEmpty &&
              _text(tester, const Key('playlist-count')) == '2 首歌曲',
          reason: 'successful reload clears the stale banner',
        );
      } finally {
        if (raw != null) {
          try {
            raw.execute(
              'ALTER TABLE playlist_items_hidden RENAME TO playlist_items;',
            );
          } catch (_) {
            // Table already restored.
          }
          raw.dispose();
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );
}
