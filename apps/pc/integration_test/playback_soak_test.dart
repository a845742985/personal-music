import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:personal_music_pc/home_shell.dart';
import 'package:personal_music_pc/src/rust/api/audio.dart' as rust_audio;
import 'package:personal_music_pc/src/rust/frb_generated.dart';

import 'support/s1_02_fixture.dart' show pumpUntil, visibleTrackRowIds;
import 'support/s1_03_support.dart';

/// Opt-in 30-minute queue soak (real Rust engine, silent WAV queue, repeatAll).
/// Run with PM_PLAYBACK_SOAK_SECONDS=1800; the default test run skips it.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final seconds =
      int.tryParse(Platform.environment['PM_PLAYBACK_SOAK_SECONDS'] ?? '') ?? 0;
  final enabled = seconds > 0;

  setUpAll(() async {
    await RustLib.init();
  });

  testWidgets(
    'S1-03 continuous queue playback soak (repeatAll, silent audio)',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final library = await createS103Library(count: 6);
      try {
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
              visibleTrackRowIds(tester).isNotEmpty,
          reason: 'soak initial load',
        );
        final first = library.tracks.first;
        await tester.tap(find.byKey(ValueKey<String>('track-row-${first.id}')));
        await pumpUntil(
          tester,
          () =>
              rust_audio.audioSnapshot().state == 'playing' &&
              find.textContaining('首 · 按自定义顺序').evaluate().isNotEmpty,
          timeout: const Duration(seconds: 20),
          reason: 'soak playback started',
        );
        await tester.tap(find.byKey(const Key('player-mode')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playback-mode-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'soak mode dialog',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('mode-option-repeatAll')),
        );
        await pumpUntil(
          tester,
          () =>
              find.textContaining('播放模式：列表循环').evaluate().isNotEmpty &&
              rust_audio.audioSnapshot().state == 'playing',
          reason: 'soak repeatAll selected',
        );

        final started = DateTime.now();
        final deadline = started.add(Duration(seconds: seconds));
        var checks = 0;
        var transitions = 0;
        var nonPlayingStreak = 0;
        var maxNonPlayingStreak = 0;
        var totalStreamErrors = 0;
        var lastPath = rust_audio.audioSnapshot().trackPath;
        final failures = <String>[];
        while (DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(seconds: 1));
          await tester.pump();
          checks++;
          final snapshot = rust_audio.audioSnapshot();
          if (snapshot.state == 'playing') {
            nonPlayingStreak = 0;
          } else {
            nonPlayingStreak++;
            if (nonPlayingStreak > maxNonPlayingStreak) {
              maxNonPlayingStreak = nonPlayingStreak;
            }
            if (nonPlayingStreak >= 5) {
              failures.add(
                'state remained ${snapshot.state} for $nonPlayingStreak s',
              );
              break;
            }
          }
          if (snapshot.streamErrors > totalStreamErrors) {
            totalStreamErrors = snapshot.streamErrors;
            failures.add('streamErrors=${snapshot.streamErrors}');
          }
          if (snapshot.error.isNotEmpty) {
            failures.add('engine error: ${snapshot.error}');
            break;
          }
          if (snapshot.trackPath != lastPath) {
            lastPath = snapshot.trackPath;
            transitions++;
          }
          final title = tester
              .widget<Text>(find.byKey(const Key('player-title')))
              .data;
          if (title == null || title == '队列为空 · 未在播放') {
            failures.add('player bar lost the current track at check $checks');
            break;
          }
          if (title.contains('未知曲目')) {
            failures.add('unexpected unknown current track: $title');
            break;
          }
          if (checks % 60 == 0) {
            final elapsed = DateTime.now().difference(started).inSeconds;
            // ignore: avoid_print
            print(
              'SOAK elapsed=${elapsed}s checks=$checks transitions=$transitions '
              'state=${snapshot.state} title=$title '
              'streamErrors=${snapshot.streamErrors}',
            );
          }
        }
        final elapsed = DateTime.now().difference(started).inSeconds;
        final snapshot = rust_audio.audioSnapshot();
        expect(failures, isEmpty);
        expect(
          elapsed,
          greaterThanOrEqualTo(seconds),
          reason: 'soak ran its full duration',
        );
        expect(totalStreamErrors, 0, reason: 'no stream errors during soak');
        expect(snapshot.error, isEmpty);
        // 6 silent tracks of 2.5–5 s; with repeatAll the queue must keep cycling.
        expect(
          transitions,
          greaterThanOrEqualTo(seconds ~/ 15),
          reason: 'tracks were actually advancing throughout the soak',
        );
        final saved = await library.store.loadPlaybackState();
        expect(saved.queueTrackIds.length, 6);
        expect(saved.playMode, 'repeatAll');
        expect(saved.currentIndex, inInclusiveRange(0, 5));
        expect(saved.volume, inInclusiveRange(0.0, 1.0));
        // ignore: avoid_print
        print(
          'SOAK_RESULT seconds=$elapsed checks=$checks transitions=$transitions '
          'maxNonPlayingStreak=$maxNonPlayingStreak totalStreamErrors=$totalStreamErrors '
          'finalState=${snapshot.state} finalTitle=${tester.widget<Text>(find.byKey(const Key('player-title'))).data} '
          'queueLength=${saved.queueTrackIds.length} currentIndex=${saved.currentIndex} mode=${saved.playMode}',
        );
      } finally {
        await rust_audio.audioStop();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 200));
        await library.dispose();
      }
    },
    timeout: Timeout(Duration(seconds: seconds + 420)),
    skip: !enabled,
  );
}
