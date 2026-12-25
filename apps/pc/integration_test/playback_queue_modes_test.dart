import 'dart:math';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:pm_domain/pm_domain.dart';
import 'package:personal_music_pc/home_shell.dart';
import 'package:personal_music_pc/playback/audio_backend.dart';

import 'support/s1_02_fixture.dart'
    show isSelected, pumpUntil, visibleTrackRowIds;
import 'support/s1_03_support.dart';

Future<void> _pumpApp(
  WidgetTester tester,
  S103Library library,
  AudioBackend backend,
) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: HomeShell(
        storeFactory: () async => library.store,
        prefsStore: library.prefs(),
        audioBackend: backend,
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
    reason: 'All Songs initial load',
  );
}

Future<void> _waitForSaved(
  WidgetTester tester,
  LibraryStore store,
  bool Function(PlaybackStateRecord state) condition, {
  String? reason,
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (DateTime.now().isBefore(deadline)) {
    try {
      final state = await store.loadPlaybackState();
      if (condition(state)) return;
    } catch (_) {
      // A save is still in flight; retry.
    }
    await tester.pump(const Duration(milliseconds: 50));
  }
  fail(
    'Timed out waiting for persisted state${reason == null ? '' : ': $reason'}',
  );
}

Future<void> _openModeDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('player-mode')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('playback-mode-dialog')).evaluate().isNotEmpty,
    reason: 'playback mode dialog open',
  );
}

Future<void> _chooseMode(WidgetTester tester, PlaybackMode mode) async {
  await tester.tap(
    find.byKey(ValueKey<String>('mode-option-${mode.wireName}')),
  );
  await pumpUntil(
    tester,
    () =>
        find.byKey(const Key('playback-mode-dialog')).evaluate().isEmpty &&
        find.textContaining('播放模式：${mode.label}').evaluate().isNotEmpty,
    reason: 'mode ${mode.wireName} applied',
  );
  await tester.pump(const Duration(milliseconds: 100));
}

bool _sameIds(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

int _playCount(FakeAudioBackend backend) =>
    backend.calls.where((call) => call.startsWith('play:')).length;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('S1-03 empty/single queue, mode menu, repeatOne and end stop', (
    WidgetTester tester,
  ) async {
    final library = await createS103Library(count: 1);
    final backend = FakeAudioBackend(durations: library.durationByPath);
    final track = library.byTitle('静音曲 01');
    try {
      await _pumpApp(tester, library, backend);
      expect(
        tester.widget<Text>(find.byKey(const Key('player-title'))).data,
        '队列为空 · 未在播放',
      );
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('player-play-pause')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('player-prev')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('player-next')))
            .onPressed,
        isNull,
      );

      // Empty queue: the mode menu is still usable and saves the preference.
      await _openModeDialog(tester);
      expect(find.text('队列为空：选择只保存播放模式，下次播放生效。'), findsOneWidget);
      expect(find.byKey(const Key('mode-option-sequential')), findsOneWidget);
      expect(find.byKey(const Key('mode-option-repeatAll')), findsOneWidget);
      expect(find.byKey(const Key('mode-option-repeatOne')), findsOneWidget);
      expect(find.byKey(const Key('mode-option-shuffle')), findsOneWidget);
      expect(isSelected(tester, const Key('mode-option-sequential')), isTrue);
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('player-mode')))
            .focusNode!
            .hasFocus,
        isFalse,
      );
      await tester.tap(find.byKey(const Key('mode-option-repeatAll')));
      await pumpUntil(
        tester,
        () =>
            find.byKey(const Key('playback-mode-dialog')).evaluate().isEmpty &&
            find.textContaining('播放模式：列表循环').evaluate().isNotEmpty,
        reason: 'empty queue mode switched to repeatAll',
      );
      await pumpUntil(
        tester,
        () => tester
            .widget<OutlinedButton>(find.byKey(const Key('player-mode')))
            .focusNode!
            .hasFocus,
        reason: 'focus returns to mode button after choosing',
      );
      await _waitForSaved(
        tester,
        library.store,
        (s) =>
            s.playMode == 'repeatAll' &&
            s.queueTrackIds.isEmpty &&
            s.currentIndex == -1,
        reason: 'empty queue mode persisted',
      );
      expect(
        backend.calls,
        isEmpty,
        reason: 'mode change never starts the engine',
      );

      // Empty queue panel: save-as-playlist and clear are disabled, Esc closes.
      await tester.tap(find.byKey(const Key('player-queue-toggle')));
      await pumpUntil(
        tester,
        () => find.byKey(const Key('queue-panel')).evaluate().isNotEmpty,
        reason: 'empty queue panel open',
      );
      expect(find.text('队列是空的'), findsOneWidget);
      expect(find.textContaining('0 首 · 队列为空 · 列表循环'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('queue-save-playlist')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('queue-clear')))
            .onPressed,
        isNull,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await pumpUntil(
        tester,
        () => find.byKey(const Key('queue-panel')).evaluate().isEmpty,
        reason: 'Esc closes the queue panel',
      );

      // Play the only row: queue=[track], mode stays repeatAll from the preference.
      await tester.tap(find.byKey(ValueKey<String>('track-row-${track.id}')));
      await pumpUntil(
        tester,
        () =>
            tester.widget<Text>(find.byKey(const Key('player-title'))).data ==
                '静音曲 01' &&
            backend.state == 'playing',
        reason: 'single track starts playing',
      );
      await pumpUntil(
        tester,
        () => find.textContaining('正在播放：静音曲 01 · 静音艺人 1').evaluate().isNotEmpty,
        reason: 'AlL Songs current highlight/sticky bar',
      );
      await _waitForSaved(
        tester,
        library.store,
        (s) =>
            s.queueTrackIds.length == 1 &&
            s.currentIndex == 0 &&
            s.positionMs == 0,
        reason: 'played single-track queue persisted',
      );

      // Single-queue explanation and selection preserved.
      await _openModeDialog(tester);
      expect(
        find.text('队列只有 1 首歌曲：顺序播放播完后停止；列表循环、单曲循环与随机播放会继续播放这首歌。'),
        findsOneWidget,
      );
      expect(isSelected(tester, const Key('mode-option-repeatAll')), isTrue);
      final callsBeforeMode = List<String>.of(backend.calls);
      await tester.tap(find.byKey(const Key('mode-option-repeatOne')));
      await pumpUntil(
        tester,
        () => find.textContaining('播放模式：单曲循环').evaluate().isNotEmpty,
        reason: 'single queue mode changed to repeatOne',
      );
      expect(backend.calls, callsBeforeMode);
      expect(
        tester.widget<Text>(find.byKey(const Key('player-title'))).data,
        '静音曲 01',
      );
      expect(
        backend.state,
        'playing',
        reason: 'mode switch does not interrupt playback',
      );

      // repeatOne auto end restarts the same track from 0.
      final playsBeforeRepeat = _playCount(backend);
      backend.finishCurrent();
      await pumpUntil(
        tester,
        () =>
            _playCount(backend) > playsBeforeRepeat &&
            backend.state == 'playing',
        reason: 'repeatOne auto replays the current track',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('player-title'))).data,
        '静音曲 01',
      );
      final playsAfterRepeat = _playCount(backend);
      expect(playsAfterRepeat, playsBeforeRepeat + 1);

      // Switching to sequential keeps the queue; at the end playback stops and
      // keeps the current track, and Play restarts from 0.
      await _openModeDialog(tester);
      await _chooseMode(tester, PlaybackMode.sequential);
      expect(
        backend.calls.where((call) => call.startsWith('play:')).length,
        playsAfterRepeat,
        reason: 'mode switch adds no play call',
      );
      backend.finishCurrent();
      await pumpUntil(
        tester,
        () =>
            backend.state == 'idle' &&
            tester
                    .widget<IconButton>(
                      find.byKey(const Key('player-play-pause')),
                    )
                    .tooltip ==
                '播放',
        reason: 'sequential end stops and stays on the current track',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('player-title'))).data,
        '静音曲 01',
      );
      expect(find.textContaining('正在播放：静音曲 01').evaluate().isNotEmpty, isTrue);
      await _waitForSaved(
        tester,
        library.store,
        (s) =>
            s.positionMs == 0 &&
            s.currentIndex == 0 &&
            s.playMode == 'sequential',
        reason: 'stopped-at-end state persisted',
      );
      final playsBeforeRestart = _playCount(backend);
      await tester.tap(find.byKey(const Key('player-play-pause')));
      await pumpUntil(
        tester,
        () =>
            _playCount(backend) > playsBeforeRestart &&
            backend.state == 'playing',
        reason: 'Play restarts the retained current track',
      );
      expect(
        backend.calls.where((call) => call.startsWith('seek:')).isEmpty,
        isTrue,
        reason: 'stopped-at-end play starts from 0, not the old position',
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await library.dispose();
    }
  });

  testWidgets(
    'S1-03 full queue context, queue editing, transport, seek and volume',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 6);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final t3 = library.byTitle('静音曲 03');
      final t4 = library.byTitle('静音曲 04');
      try {
        await _pumpApp(tester, library, backend);
        await tester.tap(find.byKey(ValueKey<String>('track-row-${t2.id}')));
        await pumpUntil(
          tester,
          () =>
              tester.widget<Text>(find.byKey(const Key('player-title'))).data ==
                  '静音曲 02' &&
              backend.state == 'playing',
          reason: 'row starts playback',
        );
        expect(find.textContaining('正在播放：静音曲 02 · 静音艺人 2'), findsOneWidget);
        expect(
          backend.calls,
          contains('play:${p.basename(library.pathFor(t2))}'),
        );
        await _waitForSaved(
          tester,
          library.store,
          (s) =>
              s.queueTrackIds.length == 6 &&
              s.queueTrackIds.first == t1.id &&
              s.currentIndex == 1,
          reason: 'full manual-order queue with clicked track current',
        );

        await tester.tap(find.byKey(const Key('player-queue-toggle')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('queue-panel')).evaluate().isNotEmpty,
          reason: 'queue panel open',
        );
        expect(find.textContaining('6 首 · 正在播放 · 顺序播放'), findsOneWidget);
        expect(
          tester
              .widget<TextButton>(find.byKey(const Key('queue-save-playlist')))
              .onPressed,
          isNotNull,
          reason: 'save-as-playlist is enabled for a non-empty queue (S1-05)',
        );
        expect(
          tester
              .widget<TextButton>(find.byKey(const Key('queue-clear')))
              .onPressed,
          isNotNull,
        );

        var calls = List<String>.of(backend.calls);
        // Move current row up: queue order changes, current and audio do not.
        await tester.tap(find.byKey(const ValueKey<String>('queue-up-1')));
        await _waitForSaved(
          tester,
          library.store,
          (s) =>
              s.queueTrackIds.isEmpty == false &&
              s.queueTrackIds.first == t2.id &&
              s.currentIndex == 0,
          reason: 'move up persisted with current track index 0',
        );
        expect(
          backend.calls,
          calls,
          reason: 'reordering never touches the engine',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('player-title'))).data,
          '静音曲 02',
        );
        await tester.tap(find.byKey(const ValueKey<String>('queue-down-0')));
        await _waitForSaved(
          tester,
          library.store,
          (s) =>
              s.queueTrackIds.length == 6 &&
              s.queueTrackIds.first == t1.id &&
              s.currentIndex == 1,
          reason: 'move down persisted back',
        );
        expect(backend.calls, calls);

        // Remove a non-current row while playing.
        await tester.tap(find.byKey(const ValueKey<String>('queue-remove-3')));
        await _waitForSaved(
          tester,
          library.store,
          (s) =>
              s.queueTrackIds.length == 5 &&
              !s.queueTrackIds.contains(t4.id) &&
              s.currentIndex == 1,
          reason: 'removing 静音曲 04 while 静音曲 02 plays',
        );
        expect(
          backend.calls,
          calls,
          reason: 'removing a non-current row keeps audio untouched',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () => find.byKey(const Key('queue-panel')).evaluate().isEmpty,
          reason: 'Esc closes the queue panel',
        );

        // Manual next/prev follow the edited queue [01,02,03,05,06].
        await tester.tap(find.byKey(const Key('player-next')));
        await pumpUntil(
          tester,
          () =>
              tester.widget<Text>(find.byKey(const Key('player-title'))).data ==
                  '静音曲 03' &&
              backend.state == 'playing',
          reason: 'manual next',
        );
        expect(find.textContaining('正在播放：静音曲 03 · 静音艺人 1'), findsOneWidget);
        await tester.tap(find.byKey(const Key('player-prev')));
        await pumpUntil(
          tester,
          () =>
              tester.widget<Text>(find.byKey(const Key('player-title'))).data ==
              '静音曲 02',
          reason: 'manual previous',
        );

        // Pause -> resume keeps position and does not reopen the file.
        backend.tick(1200);
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () => backend.state == 'paused',
          reason: 'paused',
        );
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key('player-play-pause')))
              .tooltip,
          '播放',
        );
        await _waitForSaved(
          tester,
          library.store,
          (s) => s.positionMs == 1200,
          reason: 'paused position persisted',
        );
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () => backend.state == 'playing',
          reason: 'resumed',
        );
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key('player-play-pause')))
              .tooltip,
          '暂停',
        );

        // Seek through the slider callback; the fake engine receives the target.
        final progressSlider = tester.widget<Slider>(
          find.byKey(const Key('player-progress')),
        );
        expect(progressSlider.onChangeEnd, isNotNull);
        progressSlider.onChangeEnd!(1800);
        await tester.pump();
        await pumpUntil(
          tester,
          () =>
              backend.positionMs == 1800 && backend.calls.contains('seek:1800'),
          reason: 'seek reaches the audio backend',
        );
        await _waitForSaved(
          tester,
          library.store,
          (s) => s.positionMs == 1800,
          reason: 'seek persisted',
        );

        // Volume changes reach the backend and persist; mute toggles 0 <-> 1.
        final volumeSlider = tester.widget<Slider>(
          find.byKey(const Key('player-volume')),
        );
        volumeSlider.onChangeEnd!(0.4);
        await tester.pump();
        await pumpUntil(
          tester,
          () => (backend.gain - 0.4).abs() < 0.0001,
          reason: 'volume applied to backend',
        );
        await _waitForSaved(
          tester,
          library.store,
          (s) => (s.volume - 0.4).abs() < 0.0001,
          reason: 'volume persisted',
        );
        await tester.tap(find.byKey(const Key('player-mute')));
        await pumpUntil(
          tester,
          () => backend.gain == 0,
          reason: 'mute sets gain 0',
        );
        await _waitForSaved(
          tester,
          library.store,
          (s) => s.volume == 0,
          reason: 'muted volume persisted',
        );
        await tester.tap(find.byKey(const Key('player-mute')));
        await pumpUntil(
          tester,
          () => backend.gain == 1,
          reason: 'unmute sets gain 1',
        );
        await _waitForSaved(
          tester,
          library.store,
          (s) => s.volume == 1,
          reason: 'unmuted volume persisted',
        );

        // Removing the current row starts the next playable row; clearing keeps it.
        await tester.tap(find.byKey(const Key('player-queue-toggle')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('queue-panel')).evaluate().isNotEmpty,
          reason: 'queue panel reopened',
        );
        calls = List<String>.of(backend.calls);
        await tester.tap(find.byKey(const ValueKey<String>('queue-remove-1')));
        await pumpUntil(
          tester,
          () =>
              tester.widget<Text>(find.byKey(const Key('player-title'))).data ==
                  '静音曲 03' &&
              backend.state == 'playing',
          reason: 'removing the current row starts the next playable row',
        );
        await _waitForSaved(
          tester,
          library.store,
          (s) =>
              s.queueTrackIds.length == 4 &&
              s.queueTrackIds[1] == t3.id &&
              s.currentIndex == 1,
          reason: 'queue after removing current',
        );
        expect(backend.calls.length, greaterThan(calls.length));
        expect(
          backend.calls.contains('play:${p.basename(library.pathFor(t3))}'),
          isTrue,
        );

        calls = List<String>.of(backend.calls);
        await tester.tap(find.byKey(const Key('queue-clear')));
        await _waitForSaved(
          tester,
          library.store,
          (s) =>
              s.queueTrackIds.length == 1 &&
              s.queueTrackIds.single == t3.id &&
              s.currentIndex == 0,
          reason: 'clear keeps the current track only',
        );
        expect(
          backend.calls,
          calls,
          reason: 'clear keeping current does not interrupt audio',
        );
        expect(backend.state, 'playing');
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('已清空队列，保留当前歌曲'), findsOneWidget);
        expect(find.textContaining('1 首 · 正在播放 · 顺序播放'), findsOneWidget);
        expect(
          tester
              .widget<TextButton>(find.byKey(const Key('queue-clear')))
              .onPressed,
          isNull,
          reason: 'clear is disabled for a single-item queue',
        );

        await tester.tap(find.byKey(const ValueKey<String>('queue-remove-0')));
        await pumpUntil(
          tester,
          () =>
              find.text('队列是空的').evaluate().isNotEmpty &&
              tester.widget<Text>(find.byKey(const Key('player-title'))).data ==
                  '队列为空 · 未在播放',
          reason: 'removing the last row empties the queue',
        );
        await _waitForSaved(
          tester,
          library.store,
          (s) =>
              s.queueTrackIds.isEmpty &&
              s.currentIndex == -1 &&
              s.positionMs == 0,
          reason: 'empty queue persisted',
        );
        expect(backend.state, 'idle');
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key('player-play-pause')))
              .onPressed,
          isNull,
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-03 multi-track mode switch, auto-advance and shuffle keeps queue',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 6);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final t1 = library.byTitle('静音曲 01');
      final originalOrder = library.tracks.map((t) => t.id).toList();
      try {
        await _pumpApp(tester, library, backend);
        await tester.tap(find.byKey(ValueKey<String>('track-row-${t1.id}')));
        await pumpUntil(
          tester,
          () => backend.state == 'playing',
          reason: 'playing',
        );
        backend.tick(1000);
        await pumpUntil(
          tester,
          () =>
              tester
                  .widget<Text>(find.byKey(const Key('player-position')))
                  .data ==
              '0:01',
          reason: 'position polled while playing',
        );
        final indexBefore = await library.store.loadPlaybackState();
        expect(indexBefore.currentIndex, 0);
        final callsBefore = List<String>.of(backend.calls);

        await _openModeDialog(tester);
        expect(find.text('切换模式不会改变队列顺序、当前曲目、播放进度或播放状态。'), findsOneWidget);
        for (final mode in PlaybackMode.values) {
          expect(find.text(mode.description), findsOneWidget);
        }
        await tester.tap(find.byKey(const Key('mode-option-repeatAll')));
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('playback-mode-dialog'))
                  .evaluate()
                  .isEmpty &&
              find.textContaining('播放模式：列表循环').evaluate().isNotEmpty,
          reason: 'multi queue switched to repeatAll',
        );
        await pumpUntil(
          tester,
          () => tester
              .widget<OutlinedButton>(find.byKey(const Key('player-mode')))
              .focusNode!
              .hasFocus,
          reason: 'focus restored after mode selection',
        );
        expect(
          backend.calls,
          callsBefore,
          reason: 'mode switch never calls the engine',
        );
        expect(backend.state, 'playing');
        expect(
          tester.widget<Text>(find.byKey(const Key('player-title'))).data,
          '静音曲 01',
        );
        final afterMode = await library.store.loadPlaybackState();
        expect(afterMode.queueTrackIds, originalOrder);
        expect(afterMode.currentIndex, 0);
        expect(
          afterMode.positionMs,
          1000,
          reason: 'mode switch preserves progress',
        );
        expect(afterMode.playMode, 'repeatAll');

        backend.finishCurrent();
        await pumpUntil(
          tester,
          () =>
              tester.widget<Text>(find.byKey(const Key('player-title'))).data ==
                  '静音曲 02' &&
              backend.state == 'playing',
          reason: 'natural track end advances',
        );
        await _waitForSaved(
          tester,
          library.store,
          (s) =>
              _sameIds(s.queueTrackIds, originalOrder) && s.currentIndex == 1,
          reason: 'auto-advance persisted without requeueing',
        );

        // Enter shuffle: queue unchanged, current unchanged, engine untouched.
        final callsShuffle = List<String>.of(backend.calls);
        await _openModeDialog(tester);
        await _chooseMode(tester, PlaybackMode.shuffle);
        expect(
          backend.calls,
          callsShuffle,
          reason: 'entering shuffle never calls the engine',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('player-title'))).data,
          '静音曲 02',
        );
        final shuffled = await library.store.loadPlaybackState();
        expect(shuffled.queueTrackIds, originalOrder);
        expect(shuffled.currentIndex, 1);
        expect(shuffled.playMode, 'shuffle');

        backend.finishCurrent();
        await pumpUntil(
          tester,
          () =>
              backend.state == 'playing' &&
              tester.widget<Text>(find.byKey(const Key('player-title'))).data !=
                  '静音曲 02',
          reason: 'shuffle auto next picks a different current',
        );
        final afterShuffle = await library.store.loadPlaybackState();
        expect(
          afterShuffle.queueTrackIds,
          originalOrder,
          reason: 'shuffle only changes play order, never the queue',
        );
        expect(afterShuffle.currentIndex, isNot(1));
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-03 restart restores queue/current/progress/mode/volume paused',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 4, persistent: true);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final t2 = library.byTitle('静音曲 02');
      try {
        await _pumpApp(tester, library, backend);
        await tester.tap(find.byKey(ValueKey<String>('track-row-${t2.id}')));
        await pumpUntil(
          tester,
          () => backend.state == 'playing',
          reason: 'playing',
        );
        backend.tick(1200);
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () => backend.state == 'paused',
          reason: 'paused',
        );
        await _waitForSaved(
          tester,
          library.store,
          (s) =>
              s.queueTrackIds.length == 4 &&
              s.currentIndex == 1 &&
              s.positionMs == 1200,
          reason: 'paused state persisted',
        );

        // Reorder current to index 0 while paused; progress must be kept.
        await tester.tap(find.byKey(const Key('player-queue-toggle')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('queue-panel')).evaluate().isNotEmpty,
          reason: 'queue panel open',
        );
        await tester.tap(find.byKey(const ValueKey<String>('queue-up-1')));
        await _waitForSaved(
          tester,
          library.store,
          (s) =>
              s.queueTrackIds.first == t2.id &&
              s.currentIndex == 0 &&
              s.positionMs == 1200,
          reason: 'reordered queue persisted while paused',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () => find.byKey(const Key('queue-panel')).evaluate().isEmpty,
          reason: 'close queue panel',
        );

        await _openModeDialog(tester);
        await _chooseMode(tester, PlaybackMode.repeatAll);
        await _waitForSaved(
          tester,
          library.store,
          (s) => s.playMode == 'repeatAll' && s.positionMs == 1200,
          reason: 'mode persisted while paused',
        );
        final volumeSlider = tester.widget<Slider>(
          find.byKey(const Key('player-volume')),
        );
        volumeSlider.onChangeEnd!(0.4);
        await tester.pump();
        await _waitForSaved(
          tester,
          library.store,
          (s) => (s.volume - 0.4).abs() < 0.0001,
          reason: 'volume persisted',
        );

        // Simulate an app restart: widget tree destroyed, store closed/reopened.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 200));
        await library.closeStore();
        await library.reopenStore();
        final backend2 = FakeAudioBackend(durations: library.durationByPath);
        await _pumpApp(tester, library, backend2);
        await pumpUntil(
          tester,
          () =>
              tester.widget<Text>(find.byKey(const Key('player-title'))).data ==
              '静音曲 02',
          reason: 'queue and current restored',
        );
        expect(find.textContaining('播放模式：列表循环'), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('player-position'))).data,
          '0:01',
        );
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key('player-play-pause')))
              .tooltip,
          '播放',
          reason: 'restored state is paused',
        );
        expect(
          find.textContaining('正在播放：静音曲 02 · 静音艺人 2'),
          findsOneWidget,
          reason: 'restored current is visible in All Songs',
        );
        expect(
          tester
              .widget<OutlinedButton>(find.byKey(const Key('locate-current')))
              .onPressed,
          isNotNull,
        );
        expect(backend2.calls, isEmpty, reason: 'restore never auto-plays');
        expect(backend2.state, 'idle');
        await tester.pump(const Duration(milliseconds: 600));
        expect(
          backend2.calls,
          isEmpty,
          reason: 'no delayed auto-play after restore',
        );

        await tester.tap(find.byKey(const Key('player-queue-toggle')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('queue-panel')).evaluate().isNotEmpty,
          reason: 'restored queue panel opens',
        );
        expect(find.textContaining('4 首 · 已暂停 · 列表循环'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () => find.byKey(const Key('queue-panel')).evaluate().isEmpty,
          reason: 'close restored queue panel',
        );

        // Play resumes the restored track at the saved progress with saved volume.
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () => backend2.state == 'playing',
          reason: 'resumed after restart',
        );
        expect(backend2.calls, contains('gain:0.40'));
        expect(
          backend2.calls,
          contains('play:${p.basename(library.pathFor(t2))}'),
        );
        expect(backend2.calls, contains('seek:1200'));
        expect(backend2.gain, closeTo(0.4, 0.0001));
        expect(backend2.positionMs, 1200);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-03 basic now-playing page: one mode button, transport, Esc focus',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final t1 = library.byTitle('静音曲 01');
      try {
        await _pumpApp(tester, library, backend);
        await tester.tap(find.byKey(ValueKey<String>('track-row-${t1.id}')));
        await pumpUntil(
          tester,
          () =>
              backend.state == 'playing' &&
              tester.widget<Text>(find.byKey(const Key('player-title'))).data ==
                  '静音曲 01',
          reason: 'playing before opening now playing page',
        );
        await tester.tap(find.byKey(const Key('player-open-now-playing')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('now-playing-page')).evaluate().isNotEmpty,
          reason: 'now playing page opens',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('now-playing-title'))).data,
          '静音曲 01',
        );
        // Wait for the route transition; the covered player bar must be offstage
        // so only the page's single mode button is visible.
        await pumpUntil(
          tester,
          () => find.byKey(const Key('player-mode')).evaluate().isEmpty,
          reason: 'player bar offstage behind the now-playing route',
        );
        expect(
          find.byKey(const Key('player-mode')),
          findsNothing,
          reason: 'only the page mode button is onstage',
        );
        expect(find.byKey(const Key('now-playing-mode')), findsOneWidget);

        await tester.tap(find.byKey(const Key('now-playing-play-pause')));
        await pumpUntil(
          tester,
          () => backend.state == 'paused',
          reason: 'paused on page',
        );
        await tester.tap(find.byKey(const Key('now-playing-play-pause')));
        await pumpUntil(
          tester,
          () => backend.state == 'playing',
          reason: 'resumed on page',
        );
        await tester.tap(find.byKey(const Key('now-playing-next')));
        await pumpUntil(
          tester,
          () =>
              tester
                      .widget<Text>(find.byKey(const Key('now-playing-title')))
                      .data ==
                  '静音曲 02' &&
              backend.state == 'playing',
          reason: 'next works on page',
        );
        await tester.tap(find.byKey(const Key('now-playing-prev')));
        await pumpUntil(
          tester,
          () =>
              tester
                  .widget<Text>(find.byKey(const Key('now-playing-title')))
                  .data ==
              '静音曲 01',
          reason: 'previous works on page',
        );

        // Esc closes the mode dialog and returns focus without changing the mode.
        final callsBefore = List<String>.of(backend.calls);
        await tester.tap(find.byKey(const Key('now-playing-mode')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playback-mode-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'mode dialog opens from page',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playback-mode-dialog')).evaluate().isEmpty,
          reason: 'Esc closes mode dialog',
        );
        await pumpUntil(
          tester,
          () => tester
              .widget<OutlinedButton>(find.byKey(const Key('now-playing-mode')))
              .focusNode!
              .hasFocus,
          reason: 'Esc returns focus to the page mode button',
        );
        expect(find.textContaining('播放模式：顺序播放'), findsOneWidget);
        expect(backend.calls, callsBefore);

        // Selecting a mode from the page also leaves the engine alone.
        await tester.tap(find.byKey(const Key('now-playing-mode')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playback-mode-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'mode dialog reopens',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('mode-option-shuffle')),
        );
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('playback-mode-dialog'))
                  .evaluate()
                  .isEmpty &&
              find.textContaining('播放模式：随机播放').evaluate().isNotEmpty,
          reason: 'shuffle chosen from page',
        );
        expect(
          backend.calls,
          callsBefore,
          reason: 'mode choice from page never calls engine',
        );
        await tester.tap(find.byKey(const Key('now-playing-back')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('now-playing-page')).evaluate().isEmpty &&
              find.byKey(const Key('player-bar')).evaluate().isNotEmpty,
          reason: 'back returns to the main shell',
        );
        expect(find.byKey(const Key('player-mode')), findsOneWidget);
        expect(find.textContaining('播放模式：随机播放'), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('player-title'))).data,
          '静音曲 01',
        );
        expect(backend.state, 'playing');
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets('S1-03 missing queue rows are skipped with a toast', (
    WidgetTester tester,
  ) async {
    final library = await createS103Library(count: 3);
    await library.deleteFileAndRescan('静音曲 02');
    final t1 = library.byTitle('静音曲 01');
    final t2 = library.byTitle('静音曲 02');
    final t3 = library.byTitle('静音曲 03');
    final backend = FakeAudioBackend(durations: library.durationByPath);
    try {
      expect(t2.isMissing, isTrue);
      await _pumpApp(tester, library, backend);
      await tester.tap(find.byKey(ValueKey<String>('track-row-${t1.id}')));
      await pumpUntil(
        tester,
        () =>
            backend.state == 'playing' &&
            backend.trackPath.endsWith('01 - 静音曲 01.wav'),
        reason: 'playable track starts',
      );
      await _waitForSaved(
        tester,
        library.store,
        (s) => s.queueTrackIds.length == 3 && s.currentIndex == 0,
        reason: 'missing row remains in the queue',
      );

      backend.finishCurrent();
      await pumpUntil(
        tester,
        () =>
            tester.widget<Text>(find.byKey(const Key('player-title'))).data ==
                '静音曲 03' &&
            backend.state == 'playing',
        reason: 'auto-advance skips the missing row',
      );
      await _waitForSaved(
        tester,
        library.store,
        (s) =>
            s.queueTrackIds.length == 3 &&
            s.queueTrackIds[1] == t2.id &&
            s.currentIndex == 2,
        reason: 'skip keeps the missing row in the queue and moves past it',
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('已跳过 1 首不可用歌曲'), findsOneWidget);
      expect(t3.isMissing, isFalse);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await library.dispose();
    }
  });

  testWidgets('S1-03 no playable queue stops with the required message', (
    WidgetTester tester,
  ) async {
    final library = await createS103Library(count: 2);
    await library.deleteFileAndRescan('静音曲 01');
    await library.deleteFileAndRescan('静音曲 02');
    final t1 = library.byTitle('静音曲 01');
    final backend = FakeAudioBackend(durations: library.durationByPath);
    try {
      expect(library.tracks.every((track) => track.isMissing), isTrue);
      await _pumpApp(tester, library, backend);
      await tester.tap(find.byKey(ValueKey<String>('track-row-${t1.id}')));
      await pumpUntil(
        tester,
        () => find.textContaining('队列里没有可播放的歌曲').evaluate().isNotEmpty,
        reason: 'no-playable message shown',
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('队列里没有可播放的歌曲'), findsOneWidget);
      expect(backend.calls.where((call) => call.startsWith('play:')), isEmpty);
      expect(backend.state, 'idle');
      expect(
        tester.widget<Text>(find.byKey(const Key('player-title'))).data,
        '静音曲 01',
      );
      await _waitForSaved(
        tester,
        library.store,
        (s) => s.queueTrackIds.length == 2 && s.currentIndex == 0,
        reason: 'all-missing queue persisted without playing',
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await library.dispose();
    }
  });

  testWidgets('S1-03 pending auto-end does not skip a queued manual next', (
    WidgetTester tester,
  ) async {
    final library = await createS103Library(count: 4);
    final backend = FakeAudioBackend(durations: library.durationByPath);
    final t1 = library.byTitle('静音曲 01');
    final t2 = library.byTitle('静音曲 02');
    try {
      await _pumpApp(tester, library, backend);
      await tester.tap(find.byKey(ValueKey<String>('track-row-${t1.id}')));
      await pumpUntil(
        tester,
        () =>
            tester.widget<Text>(find.byKey(const Key('player-title'))).data ==
                '静音曲 01' &&
            backend.state == 'playing',
        reason: 'playing before the end/manual race',
      );

      // The track has ended, but the poll has not yet scheduled auto-end.
      // Hold the command chain open with a slow volume command, then queue a
      // manual Next behind it. The poll will enqueue auto-end behind Next.
      backend.finishCurrent();
      backend.nextGainDelay = const Duration(milliseconds: 600);
      tester
          .widget<Slider>(find.byKey(const Key('player-volume')))
          .onChangeEnd!(0.5);
      final nextButton = tester.widget<IconButton>(
        find.byKey(const Key('player-next')),
      );
      expect(nextButton.onPressed, isNotNull);
      nextButton.onPressed!.call();

      await pumpUntil(
        tester,
        () =>
            tester.widget<Text>(find.byKey(const Key('player-title'))).data ==
                '静音曲 02' &&
            backend.state == 'playing',
        timeout: const Duration(seconds: 15),
        reason: 'queued manual next advances one track',
      );
      // Give any stale auto-end handler ample time; it must not advance to 03.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        tester.widget<Text>(find.byKey(const Key('player-title'))).data,
        '静音曲 02',
        reason:
            'the manual Next target must not be skipped by a stale auto-end',
      );
      final plays = backend.calls
          .where((call) => call.startsWith('play:'))
          .toList();
      expect(
        plays,
        <String>[
          'play:${p.basename(library.pathFor(t1))}',
          'play:${p.basename(library.pathFor(t2))}',
        ],
        reason:
            '01 and then 02 only; 03 must never be started by the stale end',
      );
      await _waitForSaved(
        tester,
        library.store,
        (s) =>
            s.queueTrackIds.length == 4 &&
            s.currentIndex == 1 &&
            (s.volume - 0.5).abs() < 0.0001,
        reason: 'manual Next target and volume persisted',
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await library.dispose();
    }
  });

  testWidgets(
    'S1-03 restore filters unknown ids and resets orphaned progress',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      try {
        // Simulate a queue whose current id no longer exists in the library;
        // the old progress must not be replayed into the replacement track.
        await library.store.savePlaybackState(
          PlaybackStateRecord(
            queueTrackIds: <String>['missing-current-id', t2.id, t1.id],
            currentIndex: 0,
            positionMs: 2000,
            playMode: 'repeatAll',
            volume: 0.6,
          ),
        );
        await _pumpApp(tester, library, backend);
        await pumpUntil(
          tester,
          () =>
              tester.widget<Text>(find.byKey(const Key('player-title'))).data ==
              '静音曲 02',
          reason: 'the first known queue row becomes current after filtering',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('player-position'))).data,
          '0:00',
          reason: 'orphaned progress is reset instead of applied to 静音曲 02',
        );
        expect(find.textContaining('播放模式：列表循环'), findsOneWidget);
        await _waitForSaved(
          tester,
          library.store,
          (s) =>
              _sameIds(s.queueTrackIds, <String>[t2.id, t1.id]) &&
              s.currentIndex == 0 &&
              s.positionMs == 0 &&
              s.playMode == 'repeatAll' &&
              (s.volume - 0.6).abs() < 0.0001,
          reason: 'filtered queue/current/progress/mode/volume persisted',
        );
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () => backend.state == 'playing',
          reason: 'restored queue starts by explicit Play',
        );
        expect(
          backend.calls.where((call) => call.startsWith('seek:')),
          isEmpty,
          reason: 'no seek to the orphaned 2000 ms progress',
        );
        expect(
          backend.calls,
          contains('play:${p.basename(library.pathFor(t2))}'),
        );
        expect(backend.positionMs, 0);
        expect(backend.gain, closeTo(0.6, 0.0001));
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );
}
