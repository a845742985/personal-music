import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:personal_music_pc/playlists/playlist_helpers.dart';

import 'support/s1_02_fixture.dart' show pumpUntil;
import 'support/s1_03_support.dart';
import 'support/s1_05_support.dart';

String _fieldText(WidgetTester tester, Key key) =>
    tester.widget<TextField>(find.byKey(key)).controller!.text;

Future<void> _openSaveDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('player-queue-toggle')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('queue-panel')).evaluate().isNotEmpty,
    reason: 'queue panel opens',
  );
  await tester.tap(find.byKey(const Key('queue-save-playlist')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('save-queue-dialog')).evaluate().isNotEmpty,
    reason: 'save queue dialog opens',
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'S1-05 PC7 save queue as playlist: dedupe, cancel/Esc, view, preserve playback',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 4);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final t3 = library.byTitle('静音曲 03');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      await library.store.savePlaybackState(
        PlaybackStateRecord(
          queueTrackIds: <String>[t1.id, t2.id, t1.id, t3.id, t2.id, t2.id],
          currentIndex: 0,
          positionMs: 0,
          playMode: 'sequential',
          volume: 1.0,
        ),
      );
      try {
        await pumpS105App(tester, library, backend);
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () => backend.state == 'playing',
          reason: 'restored queue plays from duplicates fixture',
        );
        backend.tick(1200);
        await pumpUntil(
          tester,
          () =>
              tester
                  .widget<Text>(find.byKey(const Key('player-position')))
                  .data ==
              '0:01',
          reason: 'playback position advances',
        );
        final callsBefore = List<String>.of(backend.calls);

        await _openSaveDialog(tester);
        final defaultName = _fieldText(tester, const Key('save-queue-name'));
        expect(
          RegExp(r'^播放队列 \d{4}-\d{2}-\d{2} \d{2}:\d{2}$').hasMatch(defaultName),
          isTrue,
          reason: 'default queue playlist name',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('save-queue-summary'))).data,
          '按播放队列顺序保存 3 首歌曲。',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('save-queue-duplicates')))
              .data,
          '队列中有 3 首重复歌曲，只保存首次出现的一首。',
        );
        expect(
          await library.store.listPlaylists(),
          isEmpty,
          reason: 'opening form creates nothing',
        );

        // Cancel: no playlist; focus returns to the queue save button.
        await tester.tap(find.byKey(const Key('save-queue-cancel')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('save-queue-dialog')).evaluate().isEmpty,
          reason: 'cancel closes save dialog',
        );
        expect(await library.store.listPlaylists(), isEmpty);
        await pumpUntil(
          tester,
          () => tester
              .widget<TextButton>(find.byKey(const Key('queue-save-playlist')))
              .focusNode!
              .hasFocus,
          reason: 'focus returns to save button after cancel',
        );

        // Escape also cancels without creating.
        await tester.tap(find.byKey(const Key('queue-save-playlist')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('save-queue-dialog')).evaluate().isNotEmpty,
          reason: 'dialog reopens',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () => find.byKey(const Key('save-queue-dialog')).evaluate().isEmpty,
          reason: 'Escape closes save dialog',
        );
        expect(await library.store.listPlaylists(), isEmpty);

        // Create with a custom name and description.
        await tester.tap(find.byKey(const Key('queue-save-playlist')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('save-queue-dialog')).evaluate().isNotEmpty,
          reason: 'dialog opens for create',
        );
        await tester.enterText(
          find.byKey(const Key('save-queue-name')),
          '队列去重测试',
        );
        await tester.enterText(
          find.byKey(const Key('save-queue-description')),
          '来自播放队列',
        );
        await tester.tap(find.byKey(const Key('save-queue-submit')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('save-queue-dialog')).evaluate().isEmpty,
          reason: 'save dialog closes after create',
        );
        await pumpUntil(
          tester,
          () => find.text('已保存为歌单“队列去重测试”').evaluate().isNotEmpty,
          reason: 'success toast shown',
        );
        final playlists = await library.store.listPlaylists();
        expect(playlists.length, 1);
        final created = (await library.store.getPlaylist(playlists.single.id))!;
        expect(created.playlist.name, '队列去重测试');
        expect(created.playlist.description, '来自播放队列');
        expect(created.playlist.version, 1);
        expect(created.items.map((item) => item.trackId).toList(), <String>[
          t1.id,
          t2.id,
          t3.id,
        ]);
        expect(
          find.byKey(Key('nav-playlist-${created.playlist.id}')),
          findsOneWidget,
          reason: 'new playlist appears in sidebar',
        );
        expect(
          backend.calls,
          callsBefore,
          reason: 'saving never calls audio engine',
        );
        expect(backend.state, 'playing');
        expect(
          tester.widget<Text>(find.byKey(const Key('player-title'))).data,
          '静音曲 01',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('player-position'))).data,
          '0:01',
        );
        expect(
          find.textContaining('6 首 · 正在播放 · 顺序播放'),
          findsOneWidget,
          reason: 'queue panel remains and queue is unchanged',
        );
        await pumpUntil(
          tester,
          () => tester
              .widget<TextButton>(find.byKey(const Key('queue-save-playlist')))
              .focusNode!
              .hasFocus,
          reason: 'focus returns to save button after create',
        );

        // Toast action 查看 opens the new playlist without auto-navigating before.
        await tester.tap(find.text('查看'));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('playlist-page')).evaluate().isNotEmpty,
          reason: '查看 opens the playlist detail',
        );
        expect(find.byKey(const Key('queue-panel')), findsNothing);
        expect(
          tester.widget<Text>(find.byKey(const Key('playlist-title'))).data,
          '队列去重测试',
        );
        expect(find.byKey(const Key('playlist-count')), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('playlist-count'))).data,
          '3 首歌曲',
        );
        expect(
          find.byKey(ValueKey<String>('playlist-row-${t1.id}')),
          findsOneWidget,
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-05 queue save default name takes next ordinal and barrier cancels without creating',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final now = DateTime.now();
      final baseNow = formatDefaultPlaylistName(now);
      final baseNextMinute = formatDefaultPlaylistName(
        now.add(const Duration(minutes: 1)),
      );
      await seedPlaylist(
        library,
        requestId: 'seed-name-now',
        name: baseNow,
        tracks: <LibraryTrack>[library.byTitle('静音曲 01')],
      );
      await seedPlaylist(
        library,
        requestId: 'seed-name-next',
        name: baseNextMinute,
        tracks: <LibraryTrack>[library.byTitle('静音曲 02')],
      );
      final backend = FakeAudioBackend(durations: library.durationByPath);
      try {
        await pumpS105App(tester, library, backend);
        final t1 = library.byTitle('静音曲 01');
        await tester.tap(find.byKey(ValueKey<String>('track-row-${t1.id}')));
        await pumpUntil(
          tester,
          () => backend.state == 'playing',
          reason: 'queue starts for name suffix test',
        );
        await _openSaveDialog(tester);
        final fieldText = _fieldText(tester, const Key('save-queue-name'));
        expect(fieldText.endsWith('（2）'), isTrue, reason: 'name suffix （2）');
        expect(
          fieldText.startsWith('播放队列 '),
          isTrue,
          reason: 'base default name retained',
        );
        expect(await library.store.listPlaylists(), hasLength(2));
        // Tapping the modal barrier cancels and creates nothing.
        await tester.tapAt(const Offset(5, 300));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('save-queue-dialog')).evaluate().isEmpty,
          reason: 'barrier tap dismisses save dialog',
        );
        expect(await library.store.listPlaylists(), hasLength(2));
        await pumpUntil(
          tester,
          () => tester
              .widget<TextButton>(find.byKey(const Key('queue-save-playlist')))
              .focusNode!
              .hasFocus,
          reason: 'focus returns to save button after barrier cancel',
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets('S1-05 queue save failure retains input and retry creates once', (
    WidgetTester tester,
  ) async {
    final library = await createS103Library(count: 2, persistent: true);
    final t1 = library.byTitle('静音曲 01');
    await library.store.savePlaybackState(
      PlaybackStateRecord(
        queueTrackIds: <String>[t1.id],
        currentIndex: 0,
        positionMs: 0,
        playMode: 'sequential',
        volume: 1.0,
      ),
    );
    final backend = FakeAudioBackend(durations: library.durationByPath);
    sqlite.Database? raw;
    try {
      await pumpS105App(tester, library, backend);
      await _openSaveDialog(tester);
      await tester.enterText(
        find.byKey(const Key('save-queue-name')),
        '失败后重试歌单',
      );
      await tester.enterText(
        find.byKey(const Key('save-queue-description')),
        '保留描述',
      );
      raw = sqlite.sqlite3.open(library.dbPath!);
      raw.execute(
        "CREATE TRIGGER pm_test_fail_playlist_insert "
        "BEFORE INSERT ON playlists BEGIN "
        "SELECT RAISE(ABORT, 'forced failure'); END;",
      );
      await tester.tap(find.byKey(const Key('save-queue-submit')));
      await pumpUntil(
        tester,
        () =>
            find.byKey(const Key('save-queue-error')).evaluate().isNotEmpty &&
            tester
                    .widget<Text>(find.byKey(const Key('save-queue-error')))
                    .data ==
                '保存失败，请重试。',
        reason: 'create failure shown inline',
      );
      expect(find.byKey(const Key('save-queue-dialog')), findsOneWidget);
      expect(
        _fieldText(tester, const Key('save-queue-name')),
        '失败后重试歌单',
        reason: 'name retained after failure',
      );
      expect(_fieldText(tester, const Key('save-queue-description')), '保留描述');
      expect(await library.store.listPlaylists(), isEmpty);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('save-queue-submit')))
            .onPressed,
        isNotNull,
        reason: 'submit re-enabled after failure',
      );
      raw.execute('DROP TRIGGER pm_test_fail_playlist_insert;');
      raw.dispose();
      raw = null;
      await tester.tap(find.byKey(const Key('save-queue-submit')));
      await pumpUntil(
        tester,
        () => find.byKey(const Key('save-queue-dialog')).evaluate().isEmpty,
        reason: 'retry creates the playlist',
      );
      final playlists = await library.store.listPlaylists();
      expect(playlists.length, 1, reason: 'retry created exactly one playlist');
      expect(playlists.single.name, '失败后重试歌单');
      expect(playlists.single.description, '保留描述');
    } finally {
      raw?.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await library.dispose();
    }
  });
}
