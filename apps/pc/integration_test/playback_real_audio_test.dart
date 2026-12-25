import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/home_shell.dart';
import 'package:personal_music_pc/src/rust/api/audio.dart' as rust_audio;
import 'package:personal_music_pc/src/rust/frb_generated.dart';

import 'support/s1_02_fixture.dart' show pumpUntil;
import 'support/s1_03_support.dart';

Future<void> _pumpHome(WidgetTester tester, S103Library library) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: HomeShell(
        storeFactory: () async => library.store,
        prefsStore: library.prefs(),
        playbackRandom: Random(7),
      ),
    ),
  );
  final expectedCount = '${library.tracks.length} 首 · 按自定义顺序';
  await pumpUntil(
    tester,
    () =>
        find.textContaining(expectedCount).evaluate().isNotEmpty &&
        find
            .byWidgetPredicate((widget) {
              final key = widget.key;
              return widget is InkWell &&
                  key is ValueKey<String> &&
                  key.value.startsWith('track-row-');
            })
            .evaluate()
            .isNotEmpty,
    reason: 'All Songs loaded for real-audio test',
  );
}

Future<void> _waitForSaved(
  WidgetTester tester,
  LibraryStore store,
  bool Function(PlaybackStateRecord state) condition, {
  String? reason,
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 15));
  while (DateTime.now().isBefore(deadline)) {
    try {
      final state = await store.loadPlaybackState();
      if (condition(state)) return;
    } catch (_) {
      // A save may still be in flight.
    }
    await tester.pump(const Duration(milliseconds: 60));
  }
  fail(
    'Timed out waiting for persisted state${reason == null ? '' : ': $reason'}',
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await RustLib.init();
  });

  testWidgets(
    'S1-03 real engine: queue, natural advance, pause/resume, next/prev',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 4);
      try {
        await _pumpHome(tester, library);
        final t2 = library.byTitle('静音曲 02');
        await tester.tap(find.byKey(ValueKey<String>('track-row-${t2.id}')));
        await pumpUntil(
          tester,
          () {
            final snap = rust_audio.audioSnapshot();
            return tester
                        .widget<Text>(find.byKey(const Key('player-title')))
                        .data ==
                    '静音曲 02' &&
                snap.state == 'playing' &&
                snap.trackPath.endsWith('02 - 静音曲 02.wav') &&
                find
                    .textContaining('正在播放：静音曲 02 · 静音艺人 2')
                    .evaluate()
                    .isNotEmpty;
          },
          timeout: const Duration(seconds: 20),
          reason: 'real row playback starts a queue',
        );
        expect(
          tester
              .widget<OutlinedButton>(find.byKey(const Key('locate-current')))
              .onPressed,
          isNotNull,
        );

        // The 3 s track ends naturally and the controller advances in queue order.
        await pumpUntil(
          tester,
          () {
            final snap = rust_audio.audioSnapshot();
            return tester
                        .widget<Text>(find.byKey(const Key('player-title')))
                        .data ==
                    '静音曲 03' &&
                snap.state == 'playing' &&
                snap.trackPath.endsWith('03 - 静音曲 03.wav');
          },
          timeout: const Duration(seconds: 15),
          reason: 'real natural track end advances to the next queue track',
        );

        // Pause and resume through the real engine.
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () => rust_audio.audioSnapshot().state == 'paused',
          timeout: const Duration(seconds: 10),
          reason: 'real pause',
        );
        final pausedPosition = rust_audio.audioSnapshot().positionMs;
        expect(pausedPosition, greaterThan(0));
        await tester.pump(const Duration(milliseconds: 350));
        final stillPaused = rust_audio.audioSnapshot();
        expect(stillPaused.state, 'paused');
        expect(
          (stillPaused.positionMs - pausedPosition).abs(),
          lessThan(250),
          reason: 'paused position stays put',
        );
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () => rust_audio.audioSnapshot().state == 'playing',
          timeout: const Duration(seconds: 10),
          reason: 'real resume',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('player-title'))).data,
          '静音曲 03',
        );

        // Manual next/previous change the engine path immediately.
        await tester.tap(find.byKey(const Key('player-next')));
        await pumpUntil(
          tester,
          () {
            final snap = rust_audio.audioSnapshot();
            return tester
                        .widget<Text>(find.byKey(const Key('player-title')))
                        .data ==
                    '静音曲 04' &&
                snap.state == 'playing' &&
                snap.trackPath.endsWith('04 - 静音曲 04.wav');
          },
          timeout: const Duration(seconds: 15),
          reason: 'real manual next',
        );
        await tester.tap(find.byKey(const Key('player-prev')));
        await pumpUntil(
          tester,
          () {
            final snap = rust_audio.audioSnapshot();
            return tester
                        .widget<Text>(find.byKey(const Key('player-title')))
                        .data ==
                    '静音曲 03' &&
                snap.state == 'playing' &&
                snap.trackPath.endsWith('03 - 静音曲 03.wav');
          },
          timeout: const Duration(seconds: 15),
          reason: 'real manual previous',
        );

        // Runtime gain reaches the Rust engine and persists.
        final volumeSlider = tester.widget<Slider>(
          find.byKey(const Key('player-volume')),
        );
        volumeSlider.onChangeEnd!(0.5);
        await tester.pump();
        await pumpUntil(
          tester,
          () => (rust_audio.audioSnapshot().gain - 0.5).abs() < 0.001,
          timeout: const Duration(seconds: 10),
          reason: 'real engine gain set to 0.5',
        );
        await _waitForSaved(
          tester,
          library.store,
          (state) => (state.volume - 0.5).abs() < 0.0001,
          reason: 'volume persisted',
        );
        expect(
          rust_audio.audioSnapshot().state,
          'playing',
          reason: 'volume change does not interrupt playback',
        );
      } finally {
        await rust_audio.audioStop();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 200));
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-03 real engine restart restores paused queue/current/progress/mode',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 4, persistent: true);
      final t2 = library.byTitle('静音曲 02');
      try {
        await _pumpHome(tester, library);
        await tester.tap(find.byKey(ValueKey<String>('track-row-${t2.id}')));
        await pumpUntil(
          tester,
          () {
            final snap = rust_audio.audioSnapshot();
            return snap.state == 'playing' &&
                snap.trackPath.endsWith('02 - 静音曲 02.wav') &&
                snap.positionMs >= 600;
          },
          timeout: const Duration(seconds: 15),
          reason: 'real playback reaches a non-zero position',
        );
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () => rust_audio.audioSnapshot().state == 'paused',
          timeout: const Duration(seconds: 10),
          reason: 'paused before restart',
        );
        final paused = rust_audio.audioSnapshot();
        final pausedPosition = paused.positionMs.round();
        expect(pausedPosition, greaterThan(0));

        // Mode switch while paused does not touch the engine state or path.
        await tester.tap(find.byKey(const Key('player-mode')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playback-mode-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'mode dialog open',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('mode-option-repeatAll')),
        );
        await pumpUntil(
          tester,
          () => find.textContaining('播放模式：列表循环').evaluate().isNotEmpty,
          reason: 'repeatAll selected',
        );
        final afterMode = rust_audio.audioSnapshot();
        expect(afterMode.state, 'paused');
        expect(afterMode.trackPath, paused.trackPath);
        expect(
          (afterMode.positionMs - paused.positionMs).abs(),
          lessThan(250),
          reason: 'mode switch preserves progress',
        );
        await _waitForSaved(
          tester,
          library.store,
          (state) =>
              state.playMode == 'repeatAll' &&
              state.queueTrackIds.length == 4 &&
              state.currentIndex == 1 &&
              state.positionMs == pausedPosition,
          reason: 'paused queue/current/progress/mode persisted',
        );

        // Simulate an app restart: UI gone, store closed/reopened, engine stopped.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 250));
        await rust_audio.audioStop();
        await library.closeStore();
        await library.reopenStore();
        await _pumpHome(tester, library);
        await pumpUntil(
          tester,
          () =>
              tester.widget<Text>(find.byKey(const Key('player-title'))).data ==
              '静音曲 02',
          reason: 'restored queue and current track',
        );
        expect(find.textContaining('播放模式：列表循环'), findsOneWidget);
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key('player-play-pause')))
              .tooltip,
          '播放',
          reason: 'restored playback is paused',
        );
        await tester.pump(const Duration(milliseconds: 700));
        final afterRestart = rust_audio.audioSnapshot();
        expect(
          afterRestart.state,
          'idle',
          reason: 'restart does not auto-play',
        );
        await tester.tap(find.byKey(const Key('player-queue-toggle')));
        await pumpUntil(
          tester,
          () => find.textContaining('4 首 · 已暂停 · 列表循环').evaluate().isNotEmpty,
          reason: 'restored queue panel summary',
        );
        await tester.tap(find.byKey(const Key('queue-close')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('queue-panel')).evaluate().isEmpty,
          reason: 'queue panel closed',
        );

        // Pressing Play resumes at the saved progress, not from 0.
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () {
            final snap = rust_audio.audioSnapshot();
            return snap.state == 'playing' &&
                snap.trackPath.endsWith('02 - 静音曲 02.wav') &&
                snap.positionMs >= pausedPosition - 250;
          },
          timeout: const Duration(seconds: 15),
          reason: 'resumed real playback at saved progress',
        );
        // The engine snapshot can flip to playing a frame before the FRB call
        // returns and the controller notifies the UI; wait for the button too.
        await pumpUntil(
          tester,
          () =>
              tester
                  .widget<IconButton>(
                    find.byKey(const Key('player-play-pause')),
                  )
                  .tooltip ==
              '暂停',
          reason: 'play button reflects resumed real playback',
        );
        final resumed = rust_audio.audioSnapshot();
        expect(
          resumed.positionMs,
          lessThan(pausedPosition + 2500),
          reason:
              'resume continues from saved progress instead of restarting at 0',
        );
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key('player-play-pause')))
              .tooltip,
          '暂停',
        );
        expect(find.textContaining('正在播放：静音曲 02 · 静音艺人 2'), findsOneWidget);
      } finally {
        await rust_audio.audioStop();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 200));
        await library.dispose();
      }
    },
  );
}
