import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/playback/now_playing_page.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/s1_02_fixture.dart' show pumpUntil, visibleTrackRowIds;
import 'support/s1_03_support.dart';
import 'support/s1_05_support.dart' show seedPlaylist;
import 'support/s1_06_support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'S1-06 Now Playing heart: local favorite, focus/progress preserved, cross-page sync and restart persistence',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3, persistent: true);
      final t1 = library.byTitle('静音曲 01');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      try {
        await pumpWithLibrary(tester, library, backend);
        await startTrackFromAllSongs(tester, library, backend, '静音曲 01');
        backend.tick(1200);
        await pumpUntil(
          tester,
          () => textByKey(tester, const Key('player-position')) == '0:01',
          reason: 'position advances before opening Now Playing',
        );
        await openNowPlaying(tester, '静音曲 01');
        final pageState = tester.state(find.byType(NowPlayingPage));
        final callsBefore = List<String>.of(backend.calls);
        expect(
          favoriteIcon(tester, const Key('now-playing-fav')),
          Icons.favorite_border,
        );

        final heartFocus = heartFocusNode(tester, const Key('now-playing-fav'));
        expect(heartFocus, isNotNull);
        heartFocus!.requestFocus();
        await tester.pump();
        expect(heartFocus.hasFocus, isTrue);

        await tester.tap(find.byKey(const Key('now-playing-fav')));
        await pumpUntil(
          tester,
          () =>
              favoriteIcon(tester, const Key('now-playing-fav')) ==
              Icons.favorite,
          reason: 'heart fills locally',
        );
        await waitFavoriteIds(tester, library, <String>{t1.id});
        expect(
          heartFocus.hasFocus,
          isTrue,
          reason: 'heart keeps keyboard focus after toggling',
        );
        expect(
          identical(tester.state(find.byType(NowPlayingPage)), pageState),
          isTrue,
        );
        expect(
          backend.calls,
          callsBefore,
          reason: 'favorite never calls the audio engine',
        );
        expect(backend.state, 'playing');
        expect(textByKey(tester, const Key('now-playing-position')), '0:01');
        expect(textByKey(tester, const Key('now-playing-title')), '静音曲 01');

        // Unfavorite and favorite again on the page; local state stays in sync.
        await tester.tap(find.byKey(const Key('now-playing-fav')));
        await pumpUntil(
          tester,
          () =>
              favoriteIcon(tester, const Key('now-playing-fav')) ==
              Icons.favorite_border,
          reason: 'heart unfills locally',
        );
        await waitFavoriteIds(tester, library, <String>{});
        await tester.tap(find.byKey(const Key('now-playing-fav')));
        await pumpUntil(
          tester,
          () =>
              favoriteIcon(tester, const Key('now-playing-fav')) ==
              Icons.favorite,
          reason: 'heart fills again',
        );
        await waitFavoriteIds(tester, library, <String>{t1.id});
        expect(
          backend.calls,
          callsBefore,
          reason: 'all heart toggles leave playback alone',
        );
        expect(textByKey(tester, const Key('now-playing-position')), '0:01');
        expect(
          identical(tester.state(find.byType(NowPlayingPage)), pageState),
          isTrue,
        );

        // Back to the shell: All Songs row and PlayerBar hearts are in sync.
        await tester.tap(find.byKey(const Key('now-playing-back')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('now-playing-page')).evaluate().isEmpty &&
              find.byKey(const Key('player-bar')).evaluate().isNotEmpty,
          reason: 'back to shell',
        );
        final rowHeart = ValueKey<String>('track-fav-${t1.id}');
        await pumpUntil(
          tester,
          () => favoriteIcon(tester, rowHeart) == Icons.favorite,
          reason: 'All Songs row heart reflects the favorite',
        );
        expect(favoriteIcon(tester, const Key('player-fav')), Icons.favorite);
        final callsAfterBack = List<String>.of(backend.calls);
        expect(visibleTrackRowIds(tester), isNotEmpty);

        await tester.tap(find.byKey(rowHeart));
        await pumpUntil(
          tester,
          () => favoriteIcon(tester, rowHeart) == Icons.favorite_border,
          reason: 'row heart unfavorites locally',
        );
        await waitFavoriteIds(tester, library, <String>{});
        await pumpUntil(
          tester,
          () =>
              favoriteIcon(tester, const Key('player-fav')) ==
              Icons.favorite_border,
          reason: 'PlayerBar heart syncs with the row',
        );
        expect(
          backend.calls,
          callsAfterBack,
          reason: 'tapping the row heart must not trigger row playback',
        );
        expect(textByKey(tester, const Key('player-title')), '静音曲 01');
        expect(backend.state, 'playing');

        await tester.tap(find.byKey(const Key('player-fav')));
        await pumpUntil(
          tester,
          () => favoriteIcon(tester, const Key('player-fav')) == Icons.favorite,
          reason: 'PlayerBar heart favorites',
        );
        await waitFavoriteIds(tester, library, <String>{t1.id});
        await pumpUntil(
          tester,
          () => favoriteIcon(tester, rowHeart) == Icons.favorite,
          reason: 'row heart syncs with PlayerBar',
        );

        // Restart: close HomeShell/store, reopen; favorite remains persisted.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 200));
        await library.closeStore();
        await library.reopenStore();
        final backend2 = FakeAudioBackend(durations: library.durationByPath);
        await pumpWithLibrary(tester, library, backend2);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('track-row-${t1.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'All Songs loads after reopen',
        );
        await pumpUntil(
          tester,
          () => favoriteIcon(tester, rowHeart) == Icons.favorite,
          reason: 'favorite persists across HomeShell/store reopen',
        );
        await pumpUntil(
          tester,
          () => find.byKey(const Key('player-fav')).evaluate().isNotEmpty,
          reason: 'restored paused queue shows PlayerBar',
        );
        expect(favoriteIcon(tester, const Key('player-fav')), Icons.favorite);
        expect(await library.store.listFavoriteTrackIds(), <String>[t1.id]);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-06 heart write failures roll back and show a live message; retry succeeds',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2, persistent: true);
      final t1 = library.byTitle('静音曲 01');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      sqlite.Database? raw;
      try {
        await pumpWithLibrary(tester, library, backend);
        await startTrackFromAllSongs(tester, library, backend, '静音曲 01');
        await openNowPlaying(tester, '静音曲 01');
        final pageState = tester.state(find.byType(NowPlayingPage));
        final callsBefore = List<String>.of(backend.calls);
        raw = sqlite.sqlite3.open(library.dbPath!);
        raw.execute(
          "CREATE TRIGGER pm_test_fail_fav_insert BEFORE INSERT ON favorite_tracks "
          "BEGIN SELECT RAISE(ABORT, 'forced failure'); END;",
        );
        await tester.tap(find.byKey(const Key('now-playing-fav')));
        await pumpUntil(
          tester,
          () => find.text('收藏失败，请重试。').evaluate().isNotEmpty,
          reason: 'favorite failure message shown',
        );
        await pumpUntil(
          tester,
          () =>
              favoriteIcon(tester, const Key('now-playing-fav')) ==
              Icons.favorite_border,
          reason: 'failed favorite rolls back the heart',
        );
        await waitFavoriteIds(tester, library, <String>{});
        expect(
          identical(tester.state(find.byType(NowPlayingPage)), pageState),
          isTrue,
        );
        expect(backend.calls, callsBefore);
        expect(backend.state, 'playing');
        raw.execute('DROP TRIGGER pm_test_fail_fav_insert;');
        await tester.tap(find.byKey(const Key('now-playing-fav')));
        await pumpUntil(
          tester,
          () =>
              favoriteIcon(tester, const Key('now-playing-fav')) ==
              Icons.favorite,
          reason: 'favorite retry succeeds',
        );
        await waitFavoriteIds(tester, library, <String>{t1.id});
        await pumpUntil(
          tester,
          () => find.text('收藏失败，请重试。').evaluate().isEmpty,
          reason: 'successful retry clears the stale favorite error',
        );

        raw.execute(
          "CREATE TRIGGER pm_test_fail_fav_delete BEFORE DELETE ON favorite_tracks "
          "BEGIN SELECT RAISE(ABORT, 'forced failure'); END;",
        );
        await tester.tap(find.byKey(const Key('now-playing-fav')));
        await pumpUntil(
          tester,
          () => find.text('取消收藏失败，请重试。').evaluate().isNotEmpty,
          reason: 'unfavorite failure message shown',
        );
        await pumpUntil(
          tester,
          () =>
              favoriteIcon(tester, const Key('now-playing-fav')) ==
              Icons.favorite,
          reason: 'failed unfavorite rolls back to filled heart',
        );
        await waitFavoriteIds(tester, library, <String>{t1.id});
        expect(
          identical(tester.state(find.byType(NowPlayingPage)), pageState),
          isTrue,
        );
        expect(backend.calls, callsBefore);
        raw.execute('DROP TRIGGER pm_test_fail_fav_delete;');
        raw.dispose();
        raw = null;
        await tester.tap(find.byKey(const Key('now-playing-fav')));
        await pumpUntil(
          tester,
          () =>
              favoriteIcon(tester, const Key('now-playing-fav')) ==
              Icons.favorite_border,
          reason: 'unfavorite retry succeeds',
        );
        await waitFavoriteIds(tester, library, <String>{});
      } finally {
        raw?.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-06 playlist row heart syncs with PlayerBar and never starts playback',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3, persistent: true);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final playlist = await seedPlaylist(
        library,
        requestId: 's1-06-fav-playlist',
        name: '心形歌单',
        tracks: <LibraryTrack>[t1, t2],
      );
      try {
        await pumpWithLibrary(tester, library, backend);
        await startTrackFromAllSongs(tester, library, backend, '静音曲 01');
        final callsBefore = List<String>.of(backend.calls);
        await tester.tap(
          find.byKey(Key('nav-playlist-${playlist.playlist.id}')),
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('playlist-row-${t1.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'playlist page opens while playback continues',
        );
        final heartKey = ValueKey<String>('playlist-fav-${t1.id}');
        expect(favoriteIcon(tester, heartKey), Icons.favorite_border);
        await tester.tap(find.byKey(heartKey));
        await pumpUntil(
          tester,
          () => favoriteIcon(tester, heartKey) == Icons.favorite,
          reason: 'playlist row heart fills locally',
        );
        await waitFavoriteIds(tester, library, <String>{t1.id});
        await pumpUntil(
          tester,
          () => favoriteIcon(tester, const Key('player-fav')) == Icons.favorite,
          reason: 'PlayerBar heart syncs with the playlist row',
        );
        expect(
          backend.calls,
          callsBefore,
          reason: 'tapping a playlist row heart must not trigger row playback',
        );
        expect(backend.state, 'playing');
        expect(textByKey(tester, const Key('player-title')), '静音曲 01');
        expect(textByKey(tester, const Key('playlist-count')), '2 首歌曲');
        await tester.tap(find.byKey(heartKey));
        await pumpUntil(
          tester,
          () => favoriteIcon(tester, heartKey) == Icons.favorite_border,
          reason: 'playlist row heart unfavorites',
        );
        await waitFavoriteIds(tester, library, <String>{});
        await pumpUntil(
          tester,
          () =>
              favoriteIcon(tester, const Key('player-fav')) ==
              Icons.favorite_border,
          reason: 'PlayerBar heart syncs on unfavorite',
        );
        expect(backend.calls, callsBefore);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );
}
