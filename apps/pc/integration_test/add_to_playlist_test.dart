import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/playback/now_playing_page.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/s1_02_fixture.dart' show pumpUntil;
import 'support/s1_03_support.dart';
import 'support/s1_05_support.dart' show seedPlaylist;
import 'support/s1_06_support.dart';

bool _plusHasFocus(WidgetTester tester) => tester
    .widget<TextButton>(find.byKey(const Key('now-playing-add-playlist')))
    .focusNode!
    .hasFocus;

bool _searchHasFocus(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(const Key('add-to-playlist-search')))
    .focusNode!
    .hasFocus;

String _playlistNameField(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(const Key('add-to-playlist-name')))
    .controller!
    .text;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'S1-06 add-to-playlist empty state: create form focus/validation/default name/Toast without rebuilding Now Playing',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3);
      final t1 = library.byTitle('静音曲 01');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      try {
        await pumpWithLibrary(tester, library, backend);
        await startTrackFromAllSongs(tester, library, backend, '静音曲 01');
        await openNowPlaying(tester, '静音曲 01');
        final pageState = tester.state(find.byType(NowPlayingPage));
        final callsBefore = List<String>.of(backend.calls);
        await openAddToPlaylistPicker(tester);

        expect(textByKey(tester, const Key('add-to-playlist-title')), '添加到歌单');
        expect(
          textByKey(tester, const Key('add-to-playlist-track-title')),
          '静音曲 01',
        );
        expect(find.text('还没有歌单'), findsOneWidget);
        expect(find.text('创建一个歌单，把这首歌收进去。'), findsOneWidget);
        expect(find.byKey(const Key('add-to-playlist-search')), findsNothing);
        await pumpUntil(
          tester,
          () => tester
              .widget<FilledButton>(
                find.byKey(const Key('add-to-playlist-new')),
              )
              .focusNode!
              .hasFocus,
          reason: 'no playlists focuses the new-playlist button',
        );

        await tester.tap(find.byKey(const Key('add-to-playlist-new')));
        await pumpUntil(
          tester,
          () => textByKey(tester, const Key('add-to-playlist-title')) == '新建歌单',
          reason: 'create form opens inside the same modal',
        );
        expect(_playlistNameField(tester), '我的歌单');
        await pumpUntil(
          tester,
          () => tester
              .widget<TextField>(find.byKey(const Key('add-to-playlist-name')))
              .focusNode!
              .hasFocus,
          reason: 'create form focuses the name field',
        );
        expect(find.text('创建并添加'), findsOneWidget);
        expect(find.text('返回歌单列表'), findsOneWidget);

        // Validation uses the same trim-based helper as the playlist forms.
        await tester.enterText(
          find.byKey(const Key('add-to-playlist-name')),
          '',
        );
        await tester.tap(find.byKey(const Key('add-to-playlist-create')));
        await pumpUntil(
          tester,
          () => find.text('请输入歌单名称').evaluate().isNotEmpty,
          reason: 'empty name inline error',
        );
        expect(find.byKey(const Key('add-to-playlist-dialog')), findsOneWidget);
        expect(await library.store.listPlaylists(), isEmpty);

        await tester.enterText(
          find.byKey(const Key('add-to-playlist-name')),
          '我的歌单',
        );
        await tester.tap(find.byKey(const Key('add-to-playlist-create')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('add-to-playlist-dialog'))
              .evaluate()
              .isEmpty,
          reason: 'create closes the picker',
        );
        await pumpUntil(
          tester,
          () => find.text('已创建“我的歌单”并添加这首歌').evaluate().isNotEmpty,
          reason: 'created Toast shown',
        );
        final lists = await library.store.listPlaylists();
        expect(lists.length, 1);
        final created = (await library.store.getPlaylist(lists.single.id))!;
        expect(created.playlist.name, '我的歌单');
        expect(created.playlist.description, '');
        expect(created.playlist.version, 1);
        expect(created.items.map((item) => item.trackId).toList(), <String>[
          t1.id,
        ]);
        await pumpUntil(
          tester,
          () => _plusHasFocus(tester),
          reason: 'focus returns to plus',
        );
        expect(
          identical(tester.state(find.byType(NowPlayingPage)), pageState),
          isTrue,
        );
        expect(backend.calls, callsBefore);
        expect(backend.state, 'playing');
        expect(textByKey(tester, const Key('now-playing-title')), '静音曲 01');

        // Reopen: the new playlist is listed as already added; create now prefills 我的歌单 2.
        await openAddToPlaylistPicker(tester);
        await pumpUntil(
          tester,
          () => _searchHasFocus(tester),
          reason: 'search focused',
        );
        final id = lists.single.id;
        final row = find.byKey(ValueKey<String>('add-to-playlist-row-$id'));
        expect(row, findsOneWidget);
        expect(
          tester.widget<InkWell>(row).onTap,
          isNull,
          reason: 'already-added playlist row is disabled',
        );
        expect(
          find.byKey(ValueKey<String>('add-to-playlist-added-$id')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('add-to-playlist-new')));
        await pumpUntil(
          tester,
          () => textByKey(tester, const Key('add-to-playlist-title')) == '新建歌单',
          reason: 'create form reopens',
        );
        expect(_playlistNameField(tester), '我的歌单 2');
        // Esc in create mode goes back to the list instead of closing the dialog.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () =>
              textByKey(tester, const Key('add-to-playlist-title')) == '添加到歌单',
          reason: 'Esc returns from create form to the playlist list',
        );
        expect(find.byKey(const Key('add-to-playlist-dialog')), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('add-to-playlist-dialog'))
              .evaluate()
              .isEmpty,
          reason: 'Esc closes the picker',
        );
        await pumpUntil(
          tester,
          () => _plusHasFocus(tester),
          reason: 'Esc returns focus to plus',
        );
        expect(
          identical(tester.state(find.byType(NowPlayingPage)), pageState),
          isTrue,
        );
        expect(backend.calls, callsBefore);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-06 add-to-playlist list: search/no-results/clear, already-added, cancel, create/back keeps search and add Toast',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 4);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final p1 = await seedPlaylist(
        library,
        requestId: 'a2p-p1',
        name: '通勤',
        tracks: <LibraryTrack>[t1],
      );
      final p2 = await seedPlaylist(
        library,
        requestId: 'a2p-p2',
        name: '夜车',
        description: '晚间',
        tracks: <LibraryTrack>[t2],
      );
      final p3 = await seedPlaylist(library, requestId: 'a2p-p3', name: '空歌单');
      try {
        await pumpWithLibrary(tester, library, backend);
        await startTrackFromAllSongs(tester, library, backend, '静音曲 01');
        await openNowPlaying(tester, '静音曲 01');
        final pageState = tester.state(find.byType(NowPlayingPage));
        final callsBefore = List<String>.of(backend.calls);
        await openAddToPlaylistPicker(tester);
        await pumpUntil(
          tester,
          () => _searchHasFocus(tester),
          reason: 'search focused',
        );
        expect(
          find.byKey(ValueKey<String>('add-to-playlist-row-${p1.playlist.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('add-to-playlist-row-${p2.playlist.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('add-to-playlist-row-${p3.playlist.id}')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<InkWell>(
                find.byKey(
                  ValueKey<String>('add-to-playlist-row-${p1.playlist.id}'),
                ),
              )
              .onTap,
          isNull,
          reason: 'already-added p1 disabled',
        );
        expect(
          find.byKey(
            ValueKey<String>('add-to-playlist-added-${p1.playlist.id}'),
          ),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('add-to-playlist-search')),
          '夜',
        );
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(
                    ValueKey<String>('add-to-playlist-row-${p2.playlist.id}'),
                  )
                  .evaluate()
                  .isNotEmpty &&
              find
                  .byKey(
                    ValueKey<String>('add-to-playlist-row-${p1.playlist.id}'),
                  )
                  .evaluate()
                  .isEmpty,
          reason: 'search filters playlist rows',
        );
        await tester.enterText(
          find.byKey(const Key('add-to-playlist-search')),
          '完全不存在',
        );
        await pumpUntil(
          tester,
          () => find.text('没有找到歌单').evaluate().isNotEmpty,
          reason: 'no-results copy',
        );
        await tester.tap(find.byKey(const Key('add-to-playlist-clear-search')));
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('add-to-playlist-row-${p1.playlist.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'clear search restores the list',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('add-to-playlist-search')),
              )
              .controller!
              .text,
          isEmpty,
        );

        // Create mode can be cancelled back to the list, preserving search.
        await tester.enterText(
          find.byKey(const Key('add-to-playlist-search')),
          '夜',
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('add-to-playlist-new')));
        await pumpUntil(
          tester,
          () => textByKey(tester, const Key('add-to-playlist-title')) == '新建歌单',
          reason: 'create mode from list',
        );
        await tester.tap(find.byKey(const Key('add-to-playlist-back')));
        await pumpUntil(
          tester,
          () =>
              textByKey(tester, const Key('add-to-playlist-title')) == '添加到歌单',
          reason: 'back returns to playlist list',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('add-to-playlist-search')),
              )
              .controller!
              .text,
          '夜',
          reason: 'search term is preserved after create-mode cancel',
        );
        await pumpUntil(
          tester,
          () => _searchHasFocus(tester),
          reason: 'search refocused',
        );

        // The preserved search still lists p2; selecting it adds immediately.
        await tester.tap(
          find.byKey(ValueKey<String>('add-to-playlist-row-${p2.playlist.id}')),
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('add-to-playlist-dialog'))
              .evaluate()
              .isEmpty,
          reason: 'selecting a playlist closes the picker',
        );
        await pumpUntil(
          tester,
          () => find.text('已添加到“夜车”').evaluate().isNotEmpty,
          reason: 'added Toast uses the playlist name',
        );
        final p2Detail = (await library.store.getPlaylist(p2.playlist.id))!;
        expect(p2Detail.playlist.version, 2);
        expect(p2Detail.items.map((item) => item.trackId).toList(), <String>[
          t2.id,
          t1.id,
        ]);
        final p1Detail = (await library.store.getPlaylist(p1.playlist.id))!;
        expect(p1Detail.playlist.version, 1);
        expect(p1Detail.items.map((item) => item.trackId).toList(), <String>[
          t1.id,
        ]);
        await pumpUntil(
          tester,
          () => _plusHasFocus(tester),
          reason: 'focus returns to plus after add',
        );
        expect(
          identical(tester.state(find.byType(NowPlayingPage)), pageState),
          isTrue,
        );
        expect(backend.calls, callsBefore);
        expect(backend.state, 'playing');
        expect(textByKey(tester, const Key('now-playing-title')), '静音曲 01');

        // Reopen: p2 is now disabled/已添加; Cancel closes and refocuses plus.
        await openAddToPlaylistPicker(tester);
        await pumpUntil(
          tester,
          () => find
              .byKey(
                ValueKey<String>('add-to-playlist-added-${p2.playlist.id}'),
              )
              .evaluate()
              .isNotEmpty,
          reason: 'newly added p2 is marked 已添加 on reopen',
        );
        expect(
          tester
              .widget<InkWell>(
                find.byKey(
                  ValueKey<String>('add-to-playlist-row-${p2.playlist.id}'),
                ),
              )
              .onTap,
          isNull,
        );
        await tester.tap(find.byKey(const Key('add-to-playlist-cancel')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('add-to-playlist-dialog'))
              .evaluate()
              .isEmpty,
          reason: 'Cancel closes the picker',
        );
        await pumpUntil(
          tester,
          () => _plusHasFocus(tester),
          reason: 'focus returns to plus after Cancel',
        );
        expect(backend.calls, callsBefore);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-06 add-to-playlist 412: keeps dialog, reloads latest name/membership, retries without fake success',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final p1 = await seedPlaylist(
        library,
        requestId: 'a2p-412-p1',
        name: '冲突重试',
        tracks: <LibraryTrack>[t2],
      );
      final p2 = await seedPlaylist(
        library,
        requestId: 'a2p-412-p2',
        name: '冲突已添加',
        tracks: <LibraryTrack>[t2],
      );
      final id1 = p1.playlist.id;
      final id2 = p2.playlist.id;
      try {
        await pumpWithLibrary(tester, library, backend);
        await startTrackFromAllSongs(tester, library, backend, '静音曲 01');
        await openNowPlaying(tester, '静音曲 01');
        final pageState = tester.state(find.byType(NowPlayingPage));
        final callsBefore = List<String>.of(backend.calls);
        await openAddToPlaylistPicker(tester);
        await pumpUntil(
          tester,
          () => _searchHasFocus(tester),
          reason: 'search focused',
        );

        // External rename bumps p1's version after the picker cached it.
        await library.store.updatePlaylistInfo(
          playlistId: id1,
          expectedVersion: 1,
          name: '并发改名',
          description: '',
        );
        await tester.tap(
          find.byKey(ValueKey<String>('add-to-playlist-row-$id1')),
        );
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('add-to-playlist-error'))
                  .evaluate()
                  .isNotEmpty &&
              textByKey(tester, const Key('add-to-playlist-error')) ==
                  '歌单已在其他设备上更新，已载入最新内容，请重试。',
          reason: 'conflict message shown and dialog stays',
        );
        expect(find.byKey(const Key('add-to-playlist-dialog')), findsOneWidget);
        await pumpUntil(
          tester,
          () => find.text('并发改名').evaluate().isNotEmpty,
          reason: 'latest name reloaded in the picker',
        );
        expect(
          (await library.store.getPlaylist(id1))!.playlist.version,
          2,
          reason: 'conflicting add did not bump p1',
        );
        expect(
          find.byKey(ValueKey<String>('add-to-playlist-added-$id1')),
          findsNothing,
          reason: 'p1 does not contain the track yet',
        );

        // External add of the current track to p2 bumps it after the last reload.
        await library.store.addPlaylistTracks(
          playlistId: id2,
          expectedVersion: 1,
          trackIds: <String>[t1.id],
        );
        await tester.tap(
          find.byKey(ValueKey<String>('add-to-playlist-row-$id2')),
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('add-to-playlist-added-$id2'))
              .evaluate()
              .isNotEmpty,
          reason: 'conflict reload refreshes the already-added state',
        );
        expect(find.byKey(const Key('add-to-playlist-dialog')), findsOneWidget);
        expect(
          tester
              .widget<InkWell>(
                find.byKey(ValueKey<String>('add-to-playlist-row-$id2')),
              )
              .onTap,
          isNull,
          reason: 'externally added playlist is now disabled',
        );
        expect(
          textByKey(tester, const Key('add-to-playlist-error')),
          '歌单已在其他设备上更新，已载入最新内容，请重试。',
        );
        expect(find.textContaining('已添加到“'), findsNothing);
        expect((await library.store.getPlaylist(id2))!.playlist.version, 2);

        // p1 (latest name/version cached by the reload) now succeeds on retry.
        await tester.tap(
          find.byKey(ValueKey<String>('add-to-playlist-row-$id1')),
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('add-to-playlist-dialog'))
              .evaluate()
              .isEmpty,
          reason: 'retry after revalidation succeeds',
        );
        await pumpUntil(
          tester,
          () => find.text('已添加到“并发改名”').evaluate().isNotEmpty,
          reason: 'success Toast uses the latest name',
        );
        final detail1 = (await library.store.getPlaylist(id1))!;
        expect(detail1.playlist.version, 3);
        expect(detail1.items.map((item) => item.trackId).toList(), <String>[
          t2.id,
          t1.id,
        ]);
        await pumpUntil(
          tester,
          () => _plusHasFocus(tester),
          reason: 'focus returns to plus',
        );
        expect(
          identical(tester.state(find.byType(NowPlayingPage)), pageState),
          isTrue,
        );
        expect(backend.calls, callsBefore);
        expect(backend.state, 'playing');
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-06 add-to-playlist generic failures stay open without fake success; add and create retry succeed',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 4, persistent: true);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final p1 = await seedPlaylist(
        library,
        requestId: 'a2p-fail-p1',
        name: '触发失败',
        tracks: <LibraryTrack>[t2],
      );
      final id1 = p1.playlist.id;
      sqlite.Database? raw;
      try {
        await pumpWithLibrary(tester, library, backend);
        await startTrackFromAllSongs(tester, library, backend, '静音曲 01');
        await openNowPlaying(tester, '静音曲 01');
        final pageState = tester.state(find.byType(NowPlayingPage));
        final callsBefore = List<String>.of(backend.calls);
        await openAddToPlaylistPicker(tester);
        raw = sqlite.sqlite3.open(library.dbPath!);
        raw.execute(
          "CREATE TRIGGER pm_test_fail_playlist_update BEFORE UPDATE ON playlists "
          "BEGIN SELECT RAISE(ABORT, 'forced failure'); END;",
        );
        await tester.tap(
          find.byKey(ValueKey<String>('add-to-playlist-row-$id1')),
        );
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('add-to-playlist-error'))
                  .evaluate()
                  .isNotEmpty &&
              textByKey(tester, const Key('add-to-playlist-error')) ==
                  '添加失败，请重试。',
          reason: 'generic add failure shown inline',
        );
        expect(find.byKey(const Key('add-to-playlist-dialog')), findsOneWidget);
        expect(
          find.byKey(ValueKey<String>('add-to-playlist-added-$id1')),
          findsNothing,
        );
        expect(
          tester
              .widget<InkWell>(
                find.byKey(ValueKey<String>('add-to-playlist-row-$id1')),
              )
              .onTap,
          isNotNull,
          reason: 'row is retryable after a generic failure',
        );
        expect(find.textContaining('已添加到“'), findsNothing);
        final afterFailure = (await library.store.getPlaylist(id1))!;
        expect(afterFailure.playlist.version, 1);
        expect(
          afterFailure.items.map((item) => item.trackId).toList(),
          <String>[t2.id],
          reason: 'failed add produced no partial membership',
        );
        expect(
          identical(tester.state(find.byType(NowPlayingPage)), pageState),
          isTrue,
        );
        expect(backend.calls, callsBefore);
        expect(backend.state, 'playing');

        raw.execute('DROP TRIGGER pm_test_fail_playlist_update;');
        await tester.tap(
          find.byKey(ValueKey<String>('add-to-playlist-row-$id1')),
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('add-to-playlist-dialog'))
              .evaluate()
              .isEmpty,
          reason: 'add retry succeeds',
        );
        await pumpUntil(
          tester,
          () => find.text('已添加到“触发失败”').evaluate().isNotEmpty,
          reason: 'add retry Toast',
        );
        final added = (await library.store.getPlaylist(id1))!;
        expect(added.playlist.version, 2);
        expect(added.items.map((item) => item.trackId).toList(), <String>[
          t2.id,
          t1.id,
        ]);
        await pumpUntil(
          tester,
          () => _plusHasFocus(tester),
          reason: 'plus refocused after add',
        );

        // Create failure keeps the form/input and retries once. The requestId is
        // kept by the widget; a pre-commit INSERT failure leaves no row, so this
        // test cannot distinguish a reused id from a new one. Idempotent replay
        // itself is covered by pc_core playlist tests.
        await openAddToPlaylistPicker(tester);
        await tester.tap(find.byKey(const Key('add-to-playlist-new')));
        await pumpUntil(
          tester,
          () => textByKey(tester, const Key('add-to-playlist-title')) == '新建歌单',
          reason: 'create form opens',
        );
        expect(_playlistNameField(tester), '我的歌单');
        raw.execute(
          "CREATE TRIGGER pm_test_fail_playlist_insert BEFORE INSERT ON playlists "
          "BEGIN SELECT RAISE(ABORT, 'forced failure'); END;",
        );
        await tester.tap(find.byKey(const Key('add-to-playlist-create')));
        await pumpUntil(
          tester,
          () =>
              textByKey(tester, const Key('add-to-playlist-title')) == '新建歌单' &&
              find
                  .byKey(const Key('add-to-playlist-error'))
                  .evaluate()
                  .isNotEmpty &&
              textByKey(tester, const Key('add-to-playlist-error')) ==
                  '添加失败，请重试。',
          reason: 'create failure keeps the create form inline',
        );
        expect(find.byKey(const Key('add-to-playlist-dialog')), findsOneWidget);
        expect(_playlistNameField(tester), '我的歌单');
        expect(find.text('创建并添加'), findsOneWidget);
        expect(
          (await library.store.listPlaylists()).length,
          1,
          reason: 'failed create did not add a playlist',
        );
        expect(find.textContaining('已创建“'), findsNothing);

        raw.execute('DROP TRIGGER pm_test_fail_playlist_insert;');
        await tester.tap(find.byKey(const Key('add-to-playlist-create')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('add-to-playlist-dialog'))
              .evaluate()
              .isEmpty,
          reason: 'create retry closes the picker',
        );
        await pumpUntil(
          tester,
          () => find.text('已创建“我的歌单”并添加这首歌').evaluate().isNotEmpty,
          reason: 'create retry Toast',
        );
        final lists = await library.store.listPlaylists();
        expect(lists.length, 2, reason: 'retry created exactly one playlist');
        final created = (await library.store.getPlaylist(lists.last.id))!;
        expect(created.playlist.name, '我的歌单');
        expect(created.playlist.version, 1);
        expect(created.items.map((item) => item.trackId).toList(), <String>[
          t1.id,
        ]);
        await pumpUntil(
          tester,
          () => _plusHasFocus(tester),
          reason: 'plus refocused after create',
        );
        expect(
          identical(tester.state(find.byType(NowPlayingPage)), pageState),
          isTrue,
        );
        expect(backend.calls, callsBefore);
        expect(backend.state, 'playing');
      } finally {
        raw?.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );
}
