import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/collections/favorites_page.dart';
import 'package:personal_music_pc/collections/recent_page.dart';
import 'package:personal_music_pc/favorites/favorites_controller.dart';
import 'package:personal_music_pc/home_shell.dart';
import 'package:personal_music_pc/playback/playback_controller.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/s1_02_fixture.dart'
    show isSelected, pumpUntil, visibleTrackRowIds;
import 'support/s1_03_support.dart';
import 'support/s1_05_support.dart' show pumpS105App, seedPlaylist;
import 'support/s1_06_support.dart'
    show favoriteIcon, openNowPlaying, startTrackFromAllSongs, textByKey;

/// A 1x1 PNG: decodable by concurrency-safe pure-Dart image codecs, so the
/// store generates the three JPEG variants. Kept inline so the test needs no
/// external media fixture or network.
const String _validCoverPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

/// Two distinct 2x2 PNGs (red and blue) for the prune regression: different
/// bytes mean different cover SHA-256 files, and both still get 128/256/512
/// JPEG variants when stored.
const String _coverPngRedBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEklEQVR4nGO8o6HBwMDAxAAGAA7uATD++YiCAAAAAElFTkSuQmCC';
const String _coverPngBlueBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEklEQVR4nGOUq7jDwMDAxAAGABDEAXZP5lE/AAAAAElFTkSuQmCC';

/// The original cover file plus every variant currently resolved for [track].
Set<String> _coverFiles(LibraryStore store, LibraryTrack track) {
  final files = <String>{};
  final original = store.coverFilePath(track);
  if (original == null) return files;
  files.add(original);
  for (final size in coverVariantSizes) {
    final variant = store.coverFilePath(track, size: size);
    if (variant != null) files.add(variant);
  }
  return files;
}

Future<void> _waitForStorage(
  WidgetTester tester,
  Future<bool> Function() condition, {
  Duration timeout = const Duration(seconds: 10),
  String? reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (await condition()) return;
    await tester.pump(const Duration(milliseconds: 50));
  }
  fail('Timed out waiting${reason == null ? '' : ': $reason'}');
}

String _coverImagePath(WidgetTester tester, Finder scope, {String? reason}) {
  final images = find.descendant(of: scope, matching: find.byType(Image));
  expect(images, findsWidgets, reason: reason ?? 'artwork image under $scope');
  for (final element in images.evaluate()) {
    final image = element.widget as Image;
    final provider = image.image;
    if (provider is FileImage) return provider.file.path;
  }
  fail('No FileImage under $scope');
}

double _topOf(WidgetTester tester, String key) =>
    tester.getTopLeft(find.byKey(ValueKey<String>(key))).dy;

Future<void> _waitRevision(
  WidgetTester tester,
  PlaybackController controller,
  int target,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (controller.recentRevision.value < target) {
    if (DateTime.now().isAfter(deadline)) {
      fail(
        'Timed out waiting for recent revision $target '
        '(got ${controller.recentRevision.value})',
      );
    }
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'S2-04 sidebar order/selection, edit-order leave guard and empty collection pages',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 4, persistent: true);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      try {
        await pumpS105App(tester, library, backend);
        final order = <double>[
          tester.getTopLeft(find.byKey(const Key('nav-library'))).dy,
          tester.getTopLeft(find.byKey(const Key('nav-all-songs'))).dy,
          tester.getTopLeft(find.byKey(const Key('nav-recent'))).dy,
          tester.getTopLeft(find.byKey(const Key('nav-favorites'))).dy,
          tester
              .getTopLeft(find.byKey(const Key('sidebar-playlists-title')))
              .dy,
          tester.getTopLeft(find.byKey(const Key('nav-settings'))).dy,
        ];
        for (var i = 1; i < order.length; i++) {
          expect(
            order[i],
            greaterThan(order[i - 1]),
            reason: 'sidebar order: library/all/recent/favorites/playlists/settings',
          );
        }
        expect(isSelected(tester, const Key('nav-all-songs')), isTrue);
        expect(isSelected(tester, const Key('nav-recent')), isFalse);
        expect(isSelected(tester, const Key('nav-favorites')), isFalse);

        // The new entries participate in the shared All Songs leave guard.
        await tester.tap(find.byKey(const Key('edit-order')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('edit-order-list')).evaluate().isNotEmpty,
          reason: 'edit order mode',
        );
        final second = library.byTitle('静音曲 02');
        await tester.tap(
          find.byKey(ValueKey<String>('order-top-${second.id}')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('nav-favorites')));
        await pumpUntil(
          tester,
          () => find.text('放弃未保存的顺序修改？').evaluate().isNotEmpty,
          reason: 'leave guard dialog for the new nav entry',
        );
        await tester.tap(find.text('继续编辑'));
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.byKey(const Key('edit-order-list')), findsOneWidget);
        expect(isSelected(tester, const Key('nav-all-songs')), isTrue);
        expect(isSelected(tester, const Key('nav-favorites')), isFalse);

        await tester.tap(find.byKey(const Key('nav-favorites')));
        await pumpUntil(
          tester,
          () => find.text('放弃未保存的顺序修改？').evaluate().isNotEmpty,
          reason: 'leave guard dialog again',
        );
        await tester.tap(find.text('放弃修改'));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('favorites-page')).evaluate().isNotEmpty &&
              find.byKey(const Key('favorites-empty')).evaluate().isNotEmpty,
          reason: 'favorites opens after discarding edits',
        );
        expect(isSelected(tester, const Key('nav-favorites')), isTrue);
        for (final key in <String>[
          'nav-library',
          'nav-all-songs',
          'nav-recent',
          'nav-settings',
        ]) {
          expect(
            isSelected(tester, Key(key)),
            isFalse,
            reason: '$key must not be selected on favorites',
          );
        }
        expect(find.byKey(const Key('tab-albums')), findsNothing);
        expect(find.byKey(const Key('tab-songs')), findsNothing);
        expect(find.text('还没有收藏的歌曲'), findsOneWidget);
        expect(find.byKey(const Key('favorites-go-all-songs')), findsOneWidget);
        await tester.tap(find.byKey(const Key('favorites-go-all-songs')));
        await pumpUntil(
          tester,
          () => visibleTrackRowIds(tester).isNotEmpty,
          reason: 'empty-state guidance opens All Songs',
        );
        expect(isSelected(tester, const Key('nav-all-songs')), isTrue);
        expect(isSelected(tester, const Key('nav-favorites')), isFalse);

        await tester.tap(find.byKey(const Key('nav-recent')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('recent-empty')).evaluate().isNotEmpty,
          reason: 'recent empty state',
        );
        expect(find.text('最近没有播放记录'), findsOneWidget);
        expect(find.byKey(const Key('tab-albums')), findsNothing);
        expect(find.byKey(const Key('tab-songs')), findsNothing);
        expect(isSelected(tester, const Key('nav-recent')), isTrue);
        expect(isSelected(tester, const Key('nav-favorites')), isFalse);
        expect(isSelected(tester, const Key('nav-all-songs')), isFalse);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S2-04 favorites page: order, stale ID notice, missing row, queue context and heart sync',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 4, persistent: true);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final t3 = library.byTitle('静音曲 03');
      // Favorite order is creation order: t3, t1, t2 (different from library order).
      await library.store.setTrackFavorite(trackId: t3.id, favorite: true);
      await library.store.setTrackFavorite(trackId: t1.id, favorite: true);
      await library.store.setTrackFavorite(trackId: t2.id, favorite: true);
      final raw = sqlite.sqlite3.open(library.dbPath!);
      raw.execute(
        "INSERT INTO favorite_tracks(track_id, created_at) "
        "VALUES ('stale-favorite', '2000-01-01T00:00:00.000000Z')",
      );
      raw.dispose();
      await library.deleteFileAndRescan('静音曲 01');
      final t1Missing = library.byTitle('静音曲 01');
      expect(t1Missing.isMissing, isTrue);
      try {
        await pumpS105App(tester, library, backend);
        await tester.tap(find.byKey(const Key('nav-favorites')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('favorites-list')).evaluate().isNotEmpty,
          reason: 'favorites loaded',
        );
        expect(textByKey(tester, const Key('favorites-count')), '3 首歌曲');
        expect(find.byKey(const Key('favorites-skipped')), findsOneWidget);
        expect(find.textContaining('已跳过 1 个失效收藏'), findsOneWidget);
        final order = <double>[
          _topOf(tester, 'favorite-row-${t3.id}'),
          _topOf(tester, 'favorite-row-${t1Missing.id}'),
          _topOf(tester, 'favorite-row-${t2.id}'),
        ];
        expect(order[0], lessThan(order[1]));
        expect(order[1], lessThan(order[2]));
        final t3Row = find.byKey(ValueKey<String>('favorite-row-${t3.id}'));
        expect(
          find.descendant(of: t3Row, matching: find.text('静音曲 03')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: t3Row, matching: find.text('静音艺人 1 · 测试专辑 1')),
          findsOneWidget,
          reason: 'row shows artist and album',
        );
        expect(
          find.descendant(of: t3Row, matching: find.text('0:05')),
          findsOneWidget,
          reason: 'row shows the duration',
        );
        final missingRow = find.byKey(
          ValueKey<String>('favorite-row-${t1Missing.id}'),
        );
        expect(
          find.descendant(
            of: missingRow,
            matching: find.textContaining('文件缺失'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<IconButton>(
                find.byKey(ValueKey<String>('favorite-play-${t1Missing.id}')),
              )
              .onPressed,
          isNull,
        );
        expect(tester.widget<InkWell>(missingRow).onTap, isNull);
        final callsBefore = List<String>.of(backend.calls);
        await tester.tap(missingRow, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 150));
        expect(backend.calls, callsBefore, reason: 'missing row cannot play');

        await tester.tap(find.byKey(const Key('favorites-play-all')));
        await pumpUntil(
          tester,
          () =>
              backend.state == 'playing' &&
              textByKey(tester, const Key('player-title')) == '静音曲 03',
          reason: 'play all starts the first playable favorite',
        );
        await tester.tap(find.byKey(const Key('player-queue-toggle')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('queue-panel')).evaluate().isNotEmpty,
          reason: 'queue panel opens',
        );
        expect(
          textByKey(tester, const Key('queue-summary')),
          startsWith('2 首'),
          reason: 'missing favorite is not part of the queue context',
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('queue-row-0')),
            matching: find.text('静音曲 03'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('queue-row-1')),
            matching: find.text('静音曲 02'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('player-queue-toggle')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('queue-panel')).evaluate().isEmpty,
          reason: 'queue panel closes',
        );
        await tester.tap(find.byKey(const Key('player-next')));
        await pumpUntil(
          tester,
          () => textByKey(tester, const Key('player-title')) == '静音曲 02',
          reason: 'next follows the favorites queue',
        );

        // PlayerBar heart (current t2) unfavorites; the row disappears.
        await tester.tap(find.byKey(const Key('player-fav')));
        await pumpUntil(
          tester,
          () =>
              favoriteIcon(tester, const Key('player-fav')) ==
                  Icons.favorite_border &&
              find
                  .byKey(ValueKey<String>('favorite-row-${t2.id}'))
                  .evaluate()
                  .isEmpty,
          reason: 'unfavorite from PlayerBar updates the list',
        );
        expect(textByKey(tester, const Key('favorites-count')), '2 首歌曲');
        await tester.tap(find.byKey(const Key('player-fav')));
        await pumpUntil(
          tester,
          () =>
              favoriteIcon(tester, const Key('player-fav')) == Icons.favorite &&
              find
                  .byKey(ValueKey<String>('favorite-row-${t2.id}'))
                  .evaluate()
                  .isNotEmpty,
          reason: 're-favorite from PlayerBar restores the row',
        );
        expect(textByKey(tester, const Key('favorites-count')), '3 首歌曲');

        // Row heart unfavorites; PlayerBar heart reflects the same state.
        await tester.tap(
          find.byKey(ValueKey<String>('favorite-heart-${t2.id}')),
        );
        await pumpUntil(
          tester,
          () =>
              favoriteIcon(tester, const Key('player-fav')) ==
                  Icons.favorite_border &&
              find
                  .byKey(ValueKey<String>('favorite-row-${t2.id}'))
                  .evaluate()
                  .isEmpty,
          reason: 'row heart unfavorites and syncs PlayerBar',
        );
        await tester.tap(
          find.byKey(ValueKey<String>('favorite-heart-${t3.id}')),
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('favorite-row-${t3.id}'))
              .evaluate()
              .isEmpty,
          reason: 'second row heart unfavorites',
        );
        expect(textByKey(tester, const Key('favorites-count')), '1 首歌曲');
        expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('favorites-play-all')))
              .onPressed,
          isNull,
          reason: 'play all is disabled when only a missing favorite remains',
        );
        await _waitForStorage(tester, () async {
          final ids = await library.store.listFavoriteTrackIds();
          return ids.contains(t1.id) &&
              !ids.contains(t2.id) &&
              !ids.contains(t3.id);
        }, reason: 'unfavorites persisted to SQLite');
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S2-04 recent page: empty to first play, next auto-refresh, pause/resume not re-recorded, recent queue context',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3, persistent: true);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      sqlite.Database? raw;
      try {
        await pumpS105App(tester, library, backend);
        await tester.tap(find.byKey(const Key('nav-recent')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('recent-empty')).evaluate().isNotEmpty,
          reason: 'recent is empty before any play',
        );
        expect(find.text('最近没有播放记录'), findsOneWidget);
        await tester.tap(find.byKey(const Key('nav-all-songs')));
        await pumpUntil(
          tester,
          () => visibleTrackRowIds(tester).isNotEmpty,
          reason: 'All Songs loaded',
        );
        await startTrackFromAllSongs(tester, library, backend, '静音曲 01');
        await tester.tap(find.byKey(const Key('nav-recent')));
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('recent-row-${t1.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'first play appears in recent',
        );
        expect(textByKey(tester, const Key('recent-count')), '1 首歌曲 · 最新在前');

        // Starting the next session from the transport refreshes the open page.
        await tester.tap(find.byKey(const Key('player-next')));
        await pumpUntil(
          tester,
          () =>
              textByKey(tester, const Key('player-title')) == '静音曲 02' &&
              find
                  .byKey(ValueKey<String>('recent-row-${t2.id}'))
                  .evaluate()
                  .isNotEmpty,
          reason: 'second play appears in recent',
        );
        await pumpUntil(
          tester,
          () =>
              _topOf(tester, 'recent-row-${t2.id}') <
              _topOf(tester, 'recent-row-${t1.id}'),
          reason: 'newest play moves to the top',
        );
        expect(textByKey(tester, const Key('recent-count')), '2 首歌曲 · 最新在前');
        await _waitForStorage(tester, () async {
          final ids = await library.store.listRecentTrackIds();
          return ids.length >= 2 && ids[0] == t2.id && ids[1] == t1.id;
        }, reason: 'recent plays persisted newest first');

        // Pause/resume of the same session must not enqueue another recent
        // record (verified with an insert trigger counter).
        raw = sqlite.sqlite3.open(library.dbPath!);
        raw.execute('CREATE TABLE pm_recent_probe (n INTEGER)');
        raw.execute(
          'CREATE TRIGGER pm_recent_probe_insert AFTER INSERT ON recent_plays '
          "BEGIN INSERT INTO pm_recent_probe (n) VALUES (1); END;",
        );
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () => backend.state == 'paused',
          reason: 'paused',
        );
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () => backend.state == 'playing',
          reason: 'resumed',
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          raw.select('SELECT COUNT(*) AS c FROM pm_recent_probe').first['c'],
          0,
          reason: 'resume of a paused session is not a new play',
        );
        raw.execute('DROP TRIGGER pm_recent_probe_insert');
        raw.execute('DROP TABLE pm_recent_probe');
        raw.dispose();
        raw = null;
        expect(
          _topOf(tester, 'recent-row-${t2.id}'),
          lessThan(_topOf(tester, 'recent-row-${t1.id}')),
          reason: 'order unchanged by pause/resume',
        );

        // Playing the top recent row starts a new queue context made of the
        // recent playable list; Next therefore follows it to t1 (not the
        // All Songs queue, which would have gone from t2 to t3).
        await tester.tap(find.byKey(ValueKey<String>('recent-row-${t2.id}')));
        await pumpUntil(
          tester,
          () =>
              backend.state == 'playing' &&
              textByKey(tester, const Key('player-title')) == '静音曲 02',
          reason: 'recent row starts playing',
        );
        await tester.tap(find.byKey(const Key('player-next')));
        await pumpUntil(
          tester,
          () => textByKey(tester, const Key('player-title')) == '静音曲 01',
          reason: 'next follows the recent queue context',
        );
        await pumpUntil(
          tester,
          () =>
              _topOf(tester, 'recent-row-${t1.id}') <
              _topOf(tester, 'recent-row-${t2.id}'),
          reason: 'auto refresh moves the new play to the top',
        );
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () => backend.state == 'paused',
          reason: 'pause before marking a recent file missing',
        );

        // A missing file stays in recent history but cannot start playback.
        await library.deleteFileAndRescan('静音曲 02');
        await tester.tap(find.byKey(const Key('nav-all-songs')));
        await pumpUntil(
          tester,
          () => visibleTrackRowIds(tester).isNotEmpty,
          reason: 'All Songs reloads after the rescan',
        );
        await tester.tap(find.byKey(const Key('nav-recent')));
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('recent-row-${t2.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'recent page reloads the now-missing row',
        );
        final missingRow = find.byKey(ValueKey<String>('recent-row-${t2.id}'));
        expect(
          find.descendant(
            of: missingRow,
            matching: find.textContaining('文件缺失'),
          ),
          findsOneWidget,
        );
        expect(tester.widget<InkWell>(missingRow).onTap, isNull);
        expect(
          tester
              .widget<IconButton>(
                find.byKey(ValueKey<String>('recent-play-${t2.id}')),
              )
              .onPressed,
          isNull,
        );
      } finally {
        raw?.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S2-04 PlaybackController records recent only for new successful sessions',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3, persistent: true);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final raw = sqlite.sqlite3.open(library.dbPath!);
      PlaybackController? controller;
      try {
        final t1 = library.byTitle('静音曲 01');
        final t2 = library.byTitle('静音曲 02');
        final t3 = library.byTitle('静音曲 03');
        controller = PlaybackController(
          store: library.store,
          pathResolver: library.pathFor,
          backend: backend,
          random: Random(7),
          pollInterval: const Duration(hours: 1),
        );
        await controller.initialize();
        expect(controller.recentRevision.value, 0);

        await controller.playFromLibrary(t1);
        await _waitRevision(tester, controller, 1);
        expect(await library.store.listRecentTrackIds(), <String>[t1.id]);
        expect(backend.state, 'playing');

        await library.store.clearRecentPlays();
        // Pause and resume the same engine session: not a new play.
        await controller.togglePlay();
        expect(backend.state, 'paused');
        await controller.togglePlay();
        expect(backend.state, 'playing');
        expect(await library.store.listRecentTrackIds(), isEmpty);
        expect(controller.recentRevision.value, 1);

        // A manual Next starts a brand-new session and records t2.
        await controller.next();
        await _waitRevision(tester, controller, 2);
        expect(await library.store.listRecentTrackIds(), <String>[t2.id]);

        // A failed backend.play must not record anything.
        backend.failNextPlay = true;
        await controller.next();
        expect(controller.playing, isFalse);
        expect(controller.currentTrack?.id, t3.id);
        await tester.pump(const Duration(milliseconds: 150));
        expect(await library.store.listRecentTrackIds(), <String>[t2.id]);
        expect(controller.recentRevision.value, 2);

        // Retrying Play starts t3 and records it.
        await controller.play();
        await _waitRevision(tester, controller, 3);
        expect(controller.playing, isTrue);
        expect(await library.store.listRecentTrackIds(), <String>[
          t3.id,
          t2.id,
        ]);

        // A failed recent write must not interrupt playback or move rows.
        raw.execute(
          "CREATE TRIGGER pm_recent_fail BEFORE INSERT ON recent_plays "
          "BEGIN SELECT RAISE(ABORT, 'forced'); END;",
        );
        await controller.previous();
        expect(controller.playing, isTrue);
        expect(backend.state, 'playing');
        expect(controller.currentTrack?.id, t2.id);
        expect(await library.store.listRecentTrackIds(), <String>[
          t3.id,
          t2.id,
        ]);
        await tester.pump(const Duration(milliseconds: 150));
        expect(controller.recentRevision.value, 3);
        raw.execute('DROP TRIGGER pm_recent_fail;');

        // A restored paused queue records only when Play opens a fresh
        // engine session.
        await controller.togglePlay();
        expect(backend.state, 'paused');
        controller.dispose();
        controller = null;
        final restoredBackend = FakeAudioBackend(
          durations: library.durationByPath,
        );
        final restored = PlaybackController(
          store: library.store,
          pathResolver: library.pathFor,
          backend: restoredBackend,
          random: Random(7),
          pollInterval: const Duration(hours: 1),
        );
        try {
          await restored.initialize();
          expect(
            restoredBackend.calls,
            isEmpty,
            reason: 'restore stays paused',
          );
          expect(restored.currentTrack?.id, t2.id);
          await library.store.clearRecentPlays();
          await restored.play();
          await _waitRevision(tester, restored, 1);
          expect(restored.playing, isTrue);
          expect(restoredBackend.state, 'playing');
          expect(await library.store.listRecentTrackIds(), <String>[t2.id]);
        } finally {
          restored.dispose();
        }
      } finally {
        controller?.dispose();
        raw.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S2-04 cover size variants in rows, PlayerBar, Now Playing, albums and playlists with original fallback',
    (WidgetTester tester) async {
      final validCover = base64Decode(_validCoverPngBase64);
      final badCover = Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6, 7, 8, 9]);
      final library = await createS103Library(
        count: 2,
        persistent: true,
        covers: <int, Uint8List>{0: validCover, 1: badCover},
      );
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      try {
        final original1 = library.store.coverFilePath(t1)!;
        final original2 = library.store.coverFilePath(t2)!;
        expect(p.basename(original1), '${t1.coverSha256}.png');
        expect(p.basename(original2), '${t2.coverSha256}.png');
        for (final size in coverVariantSizes) {
          final variant = library.store.coverFilePath(t1, size: size)!;
          expect(p.basename(variant), '${t1.coverSha256}_$size.jpg');
          expect(File(variant).existsSync(), isTrue);
          expect(
            library.store.coverFilePath(t1, size: size == 128 ? 64 : 1024),
            original1,
            reason: 'unsupported sizes fall back to the original',
          );
        }
        expect(library.store.coverFilePath(t2, size: 128), original2);
        expect(library.store.coverFilePath(t2, size: 512), original2);
        final albums = await library.store.listAlbums();
        final album1 = albums.firstWhere((a) => a.album == '测试专辑 1');
        final album2 = albums.firstWhere((a) => a.album == '测试专辑 2');
        expect(
          p.basename(library.store.albumCoverFilePath(album1, size: 256)!),
          '${t1.coverSha256}_256.jpg',
        );
        expect(
          library.store.albumCoverFilePath(album2, size: 256),
          original2,
          reason: 'undecodable album cover keeps the original file',
        );
        final seeded = await seedPlaylist(
          library,
          requestId: 's2-04-cover-playlist',
          name: '封面歌单',
          tracks: <LibraryTrack>[t1, t2],
        );
        await pumpS105App(tester, library, backend);
        await pumpUntil(
          tester,
          () => visibleTrackRowIds(tester).contains(t1.id),
          reason: 'All Songs rows loaded',
        );
        expect(
          _coverImagePath(
            tester,
            find.byKey(ValueKey<String>('track-row-${t1.id}')),
          ),
          endsWith('_128.jpg'),
        );
        expect(
          _coverImagePath(
            tester,
            find.byKey(ValueKey<String>('track-row-${t2.id}')),
          ),
          original2,
        );
        await startTrackFromAllSongs(tester, library, backend, '静音曲 01');
        expect(
          _coverImagePath(tester, find.byKey(const Key('player-bar'))),
          endsWith('_128.jpg'),
        );
        await openNowPlaying(tester, '静音曲 01');
        expect(
          _coverImagePath(tester, find.byKey(const Key('now-playing-page'))),
          endsWith('_512.jpg'),
        );
        await tester.tap(find.byKey(const Key('now-playing-back')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('now-playing-page')).evaluate().isEmpty &&
              find.byKey(const Key('player-bar')).evaluate().isNotEmpty,
          reason: 'back to the shell',
        );
        await tester.tap(find.byKey(const Key('nav-library')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('albums-grid')).evaluate().isNotEmpty,
          reason: 'album grid loads',
        );
        expect(
          _coverImagePath(
            tester,
            find.byKey(const ValueKey<String>('album-card-测试专辑 1')),
          ),
          endsWith('_256.jpg'),
        );
        expect(
          _coverImagePath(
            tester,
            find.byKey(const ValueKey<String>('album-card-测试专辑 2')),
          ),
          original2,
        );
        await tester.tap(find.byKey(Key('nav-playlist-${seeded.playlist.id}')));
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('playlist-track-list'))
                  .evaluate()
                  .isNotEmpty &&
              find
                  .byKey(ValueKey<String>('playlist-row-${t1.id}'))
                  .evaluate()
                  .isNotEmpty,
          reason: 'playlist rows load',
        );
        expect(
          _coverImagePath(
            tester,
            find.byKey(ValueKey<String>('playlist-row-${t1.id}')),
          ),
          endsWith('_128.jpg'),
        );
        expect(
          _coverImagePath(
            tester,
            find.byKey(ValueKey<String>('playlist-row-${t2.id}')),
          ),
          original2,
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S2-04 favorites and recent pages: loading, injected error/retry, empty state and revision refresh',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2, persistent: true);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final favorites = FavoritesController.fromStore(library.store);
      final revision = ValueNotifier<int>(0);
      await favorites.load();
      final calls = <({List<String> ids, String start})>[];
      Future<void> recordPlay(List<String> ids, String start) async {
        calls.add((ids: List<String>.of(ids), start: start));
      }

      var favoriteLoads = 0;
      final favoriteGate = Completer<List<String>>();
      Future<List<String>> loadFavoriteIds() {
        favoriteLoads++;
        return favoriteLoads == 1
            ? favoriteGate.future
            : library.store.listFavoriteTrackIds();
      }

      var openedAll = 0;
      var openedRecentAll = 0;
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: FavoritesPage(
                store: library.store,
                favorites: favorites,
                onPlayCollection: recordPlay,
                onOpenAllSongs: () => openedAll++,
                loadFavoriteIds: loadFavoriteIds,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(const Key('favorites-loading')), findsOneWidget);
        favoriteGate.completeError(StateError('forced favorite load failure'));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('favorites-error')).evaluate().isNotEmpty,
          reason: 'favorites error state',
        );
        expect(find.text('加载收藏失败，请重试'), findsOneWidget);
        await tester.tap(find.byKey(const Key('favorites-retry')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('favorites-empty')).evaluate().isNotEmpty,
          reason: 'favorites retry reaches the empty state',
        );
        expect(find.text('还没有收藏的歌曲'), findsOneWidget);
        await tester.tap(find.byKey(const Key('favorites-go-all-songs')));
        expect(openedAll, 1);

        var recentLoads = 0;
        final recentGate = Completer<List<LibraryTrack>>();
        Future<List<LibraryTrack>> loadRecent() {
          recentLoads++;
          return recentLoads == 1
              ? recentGate.future
              : library.store.listRecentTracks(limit: 100);
        }

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RecentPage(
                store: library.store,
                favorites: favorites,
                onPlayCollection: recordPlay,
                recentRevision: revision,
                onOpenAllSongs: () => openedRecentAll++,
                loadTracks: loadRecent,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(const Key('recent-loading')), findsOneWidget);
        recentGate.completeError(StateError('forced recent load failure'));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('recent-error')).evaluate().isNotEmpty,
          reason: 'recent error state',
        );
        expect(find.text('加载最近播放失败，请重试'), findsOneWidget);
        await tester.tap(find.byKey(const Key('recent-retry')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('recent-empty')).evaluate().isNotEmpty,
          reason: 'recent retry reaches the empty state',
        );
        expect(find.text('最近没有播放记录'), findsOneWidget);
        await tester.tap(find.byKey(const Key('recent-go-all-songs')));
        expect(openedRecentAll, 1);

        await library.store.recordRecentPlay(t1.id);
        revision.value = revision.value + 1;
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('recent-row-${t1.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'revision reload shows the recorded track',
        );
        await library.store.recordRecentPlay(t2.id);
        revision.value = revision.value + 1;
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(ValueKey<String>('recent-row-${t2.id}'))
                  .evaluate()
                  .isNotEmpty &&
              _topOf(tester, 'recent-row-${t2.id}') <
                  _topOf(tester, 'recent-row-${t1.id}'),
          reason: 'newest play is first after refresh',
        );
        expect(textByKey(tester, const Key('recent-count')), '2 首歌曲 · 最新在前');
        await tester.tap(find.byKey(ValueKey<String>('recent-row-${t2.id}')));
        await _waitForStorage(
          tester,
          () async => calls.isNotEmpty,
          reason: 'row tap invokes collection playback',
        );
        expect(calls.last.ids, <String>[t2.id, t1.id]);
        expect(calls.last.start, t2.id);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        favorites.dispose();
        revision.dispose();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S2-04 deleting a playlist opened from favorites returns to favorites with unique selection',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2, persistent: true);
      final t1 = library.byTitle('静音曲 01');
      final seeded = await seedPlaylist(
        library,
        requestId: 's2-04-nav-playlist',
        name: '收藏旁路歌单',
        tracks: <LibraryTrack>[t1],
      );
      final id = seeded.playlist.id;
      final backend = FakeAudioBackend(durations: library.durationByPath);
      try {
        await pumpS105App(tester, library, backend);
        await tester.tap(find.byKey(const Key('nav-favorites')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('favorites-page')).evaluate().isNotEmpty,
          reason: 'favorites opens',
        );
        await tester.tap(find.byKey(Key('nav-playlist-$id')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-page')).evaluate().isNotEmpty &&
              find.byKey(const Key('playlist-title')).evaluate().isNotEmpty,
          reason: 'playlist opens from favorites',
        );
        expect(isSelected(tester, Key('nav-playlist-$id')), isTrue);
        expect(isSelected(tester, const Key('nav-favorites')), isFalse);
        expect(isSelected(tester, const Key('nav-all-songs')), isFalse);
        await tester.tap(find.byKey(Key('playlist-menu-$id')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(Key('playlist-menu-delete-$id')).evaluate().isNotEmpty,
          reason: 'sidebar playlist menu opens',
        );
        // Let the popup route finish its fade/scale before tapping its item.
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.byKey(Key('playlist-menu-delete-$id')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-delete-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'delete dialog opens',
        );
        await tester.tap(find.byKey(const Key('playlist-delete-confirm')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-page')).evaluate().isEmpty &&
              find.byKey(const Key('favorites-page')).evaluate().isNotEmpty,
          reason: 'deleting the open playlist falls back to favorites',
        );
        expect(isSelected(tester, const Key('nav-favorites')), isTrue);
        expect(isSelected(tester, const Key('nav-all-songs')), isFalse);
        expect(find.byKey(Key('nav-playlist-$id')), findsNothing);
        expect(await library.store.getPlaylist(id), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S2-04 favorites page: a stale initial load keeps favorites added or removed while it was pending',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3, persistent: true);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final favorites = FavoritesController.fromStore(library.store);
      await favorites.load();
      final gate = Completer<List<String>>();
      var loads = 0;
      Future<List<String>> loadFavoriteIds() {
        loads++;
        return loads == 1 ? gate.future : library.store.listFavoriteTrackIds();
      }

      Future<void> recordPlay(List<String> ids, String start) async {}
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: FavoritesPage(
                store: library.store,
                favorites: favorites,
                onPlayCollection: recordPlay,
                loadFavoriteIds: loadFavoriteIds,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(const Key('favorites-loading')), findsOneWidget);

        // Another surface (for example the PlayerBar heart) favorites t2 while
        // the page's first read is still pending.
        await favorites.toggle(t2.id);
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(ValueKey<String>('favorite-row-${t2.id}'))
                  .evaluate()
                  .isNotEmpty &&
              textByKey(tester, const Key('favorites-count')) == '1 首歌曲',
          reason:
              'external favorite resolves while the initial load is pending',
        );
        expect(await library.store.listFavoriteTrackIds(), <String>[t2.id]);

        // t1 is favorited and unfavorited again while the load is pending.
        await favorites.toggle(t1.id);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('favorite-row-${t1.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'temporary favorite resolves',
        );
        await favorites.toggle(t1.id);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('favorite-row-${t1.id}'))
              .evaluate()
              .isEmpty,
          reason: 'temporary favorite hides after unfavorite',
        );
        expect(await library.store.listFavoriteTrackIds(), <String>[t2.id]);

        // The pending read finishes with its old (empty) snapshot. The page
        // must merge the controller's current favorites instead of dropping
        // the row added while the load was in flight (P2-2 regression).
        gate.complete(const <String>[]);
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('favorites-loading')).evaluate().isEmpty &&
              find
                  .byKey(ValueKey<String>('favorite-row-${t2.id}'))
                  .evaluate()
                  .isNotEmpty &&
              textByKey(tester, const Key('favorites-count')) == '1 首歌曲',
          reason:
              'stale load merges current favorites instead of dropping them',
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.byKey(ValueKey<String>('favorite-row-${t1.id}')),
          findsNothing,
          reason: 'a track unfavorited before the stale load completes stays hidden',
        );
        expect(find.byKey(const Key('favorites-empty')), findsNothing);
        expect(find.byKey(const Key('favorites-skipped')), findsNothing);
        expect(favorites.isFavorite(t2.id), isTrue);
        expect(favorites.isFavorite(t1.id), isFalse);
        expect(
          loads,
          1,
          reason: 'the test only ever needed the one pending load',
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        favorites.dispose();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S2-04 favorites page: failed unfavorite restores the row and shows the error from the page',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2, persistent: true);
      final t1 = library.byTitle('静音曲 01');
      await library.store.setTrackFavorite(trackId: t1.id, favorite: true);
      final failGate = Completer<void>();
      var failFirstWrite = true;
      final favorites = FavoritesController(
        loadFavoriteIds: library.store.listFavoriteTrackIds,
        writeFavorite: (trackId, favorite) async {
          if (failFirstWrite) {
            failFirstWrite = false;
            await failGate.future;
            throw StateError('forced unfavorite failure');
          }
          await library.store.setTrackFavorite(
            trackId: trackId,
            favorite: favorite,
          );
        },
      );
      await favorites.load();
      Future<void> recordPlay(List<String> ids, String start) async {}
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: FavoritesPage(
                store: library.store,
                favorites: favorites,
                onPlayCollection: recordPlay,
              ),
            ),
          ),
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('favorite-row-${t1.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'favorite row loaded',
        );
        expect(textByKey(tester, const Key('favorites-count')), '1 首歌曲');

        await tester.tap(
          find.byKey(ValueKey<String>('favorite-heart-${t1.id}')),
        );
        await tester.pump();
        // The controller hides the row optimistically while the write hangs.
        expect(
          find.byKey(ValueKey<String>('favorite-row-${t1.id}')),
          findsNothing,
        );
        expect(textByKey(tester, const Key('favorites-count')), '0 首歌曲');
        expect(find.text('取消收藏失败，请重试。'), findsNothing);

        failGate.complete();
        await pumpUntil(
          tester,
          () =>
              find.text('取消收藏失败，请重试。').evaluate().isNotEmpty &&
              find
                  .byKey(ValueKey<String>('favorite-row-${t1.id}'))
                  .evaluate()
                  .isNotEmpty,
          reason: 'failed unfavorite restores the row and reports the error',
        );
        expect(textByKey(tester, const Key('favorites-count')), '1 首歌曲');
        expect(favorites.isFavorite(t1.id), isTrue);
        expect(await library.store.listFavoriteTrackIds(), <String>[t1.id]);
        final snack = find.ancestor(
          of: find.text('取消收藏失败，请重试。'),
          matching: find.byType(SnackBar),
        );
        expect(snack, findsOneWidget);
        final liveRegion = tester
            .widgetList<Semantics>(
              find.descendant(of: snack, matching: find.byType(Semantics)),
            )
            .any((semantics) => semantics.properties.liveRegion == true);
        expect(liveRegion, isTrue, reason: 'failure message is a live region');

        // Once the real store write succeeds, the row hides again and the
        // stale error SnackBar is dismissed.
        await tester.tap(
          find.byKey(ValueKey<String>('favorite-heart-${t1.id}')),
        );
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(ValueKey<String>('favorite-row-${t1.id}'))
                  .evaluate()
                  .isEmpty &&
              textByKey(tester, const Key('favorites-count')) == '0 首歌曲',
          reason: 'successful retry hides the row',
        );
        await _waitForStorage(
          tester,
          () async => (await library.store.listFavoriteTrackIds()).isEmpty,
          reason: 'retry unfavorite persisted through the real store',
        );
        await pumpUntil(
          tester,
          () => find.text('取消收藏失败，请重试。').evaluate().isEmpty,
          reason: 'successful retry clears the previous error SnackBar',
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        favorites.dispose();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S2-04 favorites page: a real SQLite DELETE failure restores the row and shows the page error',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2, persistent: true);
      final t1 = library.byTitle('静音曲 01');
      await library.store.setTrackFavorite(trackId: t1.id, favorite: true);
      final favorites = FavoritesController.fromStore(library.store);
      await favorites.load();
      Future<void> recordPlay(List<String> ids, String start) async {}
      sqlite.Database? raw;
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: FavoritesPage(
                store: library.store,
                favorites: favorites,
                onPlayCollection: recordPlay,
              ),
            ),
          ),
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('favorite-row-${t1.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'favorite row loaded',
        );
        raw = sqlite.sqlite3.open(library.dbPath!);
        raw.execute(
          "CREATE TRIGGER pm_test_fail_fav_delete BEFORE DELETE ON favorite_tracks "
          "BEGIN SELECT RAISE(ABORT, 'forced failure'); END;",
        );
        await tester.tap(
          find.byKey(ValueKey<String>('favorite-heart-${t1.id}')),
        );
        await pumpUntil(
          tester,
          () =>
              find.text('取消收藏失败，请重试。').evaluate().isNotEmpty &&
              find
                  .byKey(ValueKey<String>('favorite-row-${t1.id}'))
                  .evaluate()
                  .isNotEmpty,
          reason:
              'triggered SQLite failure restores the row with visible error',
        );
        expect(textByKey(tester, const Key('favorites-count')), '1 首歌曲');
        expect(favorites.isFavorite(t1.id), isTrue);
        await _waitForStorage(
          tester,
          () async =>
              (await library.store.listFavoriteTrackIds()).length == 1 &&
              (await library.store.listFavoriteTrackIds()).single == t1.id,
          reason: 'failed delete left the SQLite favorite row untouched',
        );
        raw.execute('DROP TRIGGER pm_test_fail_fav_delete;');
        raw.dispose();
        raw = null;
        await tester.tap(
          find.byKey(ValueKey<String>('favorite-heart-${t1.id}')),
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('favorite-row-${t1.id}'))
              .evaluate()
              .isEmpty,
          reason: 'retry after dropping the trigger hides the row',
        );
        await _waitForStorage(
          tester,
          () async => (await library.store.listFavoriteTrackIds()).isEmpty,
          reason: 'retry unfavorite persisted',
        );
        await pumpUntil(
          tester,
          () => find.text('取消收藏失败，请重试。').evaluate().isEmpty,
          reason: 'successful retry clears the old error SnackBar',
        );
      } finally {
        raw?.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        favorites.dispose();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S2-04 rescanning through the library UI prunes replaced covers and keeps shared ones',
    (WidgetTester tester) async {
      final coverA = base64Decode(_coverPngRedBase64);
      final coverB = base64Decode(_coverPngBlueBase64);
      final library = await createS103Library(
        count: 2,
        persistent: true,
        covers: <int, Uint8List>{0: coverA, 1: coverA},
        coverMimes: const <int, String>{0: 'image/png', 1: 'image/png'},
      );
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final base1 = p.basename(library.pathFor(t1));
      final base2 = p.basename(library.pathFor(t2));
      final covers = <String, Uint8List?>{base1: coverA, base2: coverA};
      Future<AudioMetadata> reader(
        String absolutePath, {
        required bool includeCover,
      }) async {
        final base = p.basename(absolutePath);
        final cover = covers[base];
        final known = base == base1 ? t1 : (base == base2 ? t2 : null);
        return AudioMetadata(
          title: known?.title,
          artist: known?.artist,
          album: known?.album,
          year: 2025,
          durationMs: library.durationByPath[absolutePath] ?? known?.durationMs,
          sampleRate: 48000,
          channels: 1,
          bitDepth: 16,
          coverBytes: cover,
          coverMime: cover == null ? null : 'image/png',
        );
      }

      final oldFiles = _coverFiles(library.store, t1);
      expect(
        oldFiles,
        hasLength(4),
        reason: 'shared cover original + 3 variants',
      );
      expect(oldFiles.every((file) => File(file).existsSync()), isTrue);
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: HomeShell(
              storeFactory: () async => library.store,
              prefsStore: library.prefs(),
              audioBackend: FakeAudioBackend(durations: library.durationByPath),
              metadataReader: reader,
            ),
          ),
        );
        await pumpUntil(
          tester,
          () => find.byKey(const Key('nav-library')).evaluate().isNotEmpty,
          reason: 'shell ready',
        );
        await tester.tap(find.byKey(const Key('nav-library')));
        await pumpUntil(tester, () {
          final buttons = find.byKey(const Key('library-rescan-all'));
          return buttons.evaluate().isNotEmpty &&
              tester.widget<OutlinedButton>(buttons).onPressed != null;
        }, reason: 'library home is ready to rescan');

        // Rescan through the real LibraryHomeView button. A stale top-level
        // cache file is dropped together with the prune pass, which proves
        // the HomeShell callback actually ran before we assert what survived.
        Future<void> rescanAndWait(
          String probeName,
          Future<bool> Function() trackCondition,
        ) async {
          final probe = File(p.join(library.coversDir.path, probeName));
          probe.writeAsStringSync('stale');
          await tester.tap(find.byKey(const Key('library-rescan-all')));
          await tester.pump();
          await _waitForStorage(
            tester,
            () async => !probe.existsSync() && await trackCondition(),
            reason: 'rescan + prune ($probeName)',
          );
        }

        // 1. t1 changes to cover B while t2 still references cover A.
        covers[base1] = coverB;
        // A rescan skips the metadata reader when size+mtime are unchanged, so
        // touch the audio file like a real cover/tag edit would.
        File(library.pathFor(t1)).writeAsBytesSync(silentWavBytes(4200));
        await rescanAndWait('prune-probe-1.tmp', () async {
          final track = await library.store.getTrack(t1.id);
          if (track == null) return false;
          final files = _coverFiles(library.store, track);
          return files.isNotEmpty && files.intersection(oldFiles).isEmpty;
        });
        final newFilesB = _coverFiles(
          library.store,
          (await library.store.getTrack(t1.id))!,
        );
        expect(newFilesB, hasLength(4));
        expect(newFilesB.intersection(oldFiles), isEmpty);
        expect(newFilesB.every((file) => File(file).existsSync()), isTrue);
        expect(
          oldFiles.every((file) => File(file).existsSync()),
          isTrue,
          reason:
              't2 still references cover A, so prune must keep all its files',
        );
        expect(
          _coverFiles(library.store, (await library.store.getTrack(t2.id))!),
          oldFiles,
        );

        // 2. t1 clears its cover; t2 still protects the shared old cover.
        covers[base1] = null;
        File(library.pathFor(t1)).writeAsBytesSync(silentWavBytes(4300));
        await rescanAndWait('prune-probe-2.tmp', () async {
          final track = await library.store.getTrack(t1.id);
          return track != null && track.coverRelPath == null;
        });
        expect(
          newFilesB.any((file) => File(file).existsSync()),
          isFalse,
          reason:
              'clearing t1\'s cover lets prune remove original + variants B',
        );
        expect(
          oldFiles.every((file) => File(file).existsSync()),
          isTrue,
          reason: 'cover A is still referenced by t2',
        );

        // 3. t2 clears too: the last reference is gone and the cache empties.
        covers[base2] = null;
        File(library.pathFor(t2)).writeAsBytesSync(silentWavBytes(4400));
        await rescanAndWait('prune-probe-3.tmp', () async {
          final track = await library.store.getTrack(t2.id);
          return track != null && track.coverRelPath == null;
        });
        expect(
          oldFiles.any((file) => File(file).existsSync()),
          isFalse,
          reason: 'the last cover reference was cleared, so prune removed it',
        );
        expect(library.coversDir.listSync().whereType<File>(), isEmpty);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );
}
