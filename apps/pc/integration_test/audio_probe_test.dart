import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:personal_music_pc/audio_probe_page.dart';
import 'package:personal_music_pc/src/rust/api/audio.dart';
import 'package:personal_music_pc/src/rust/frb_generated.dart';

String _findFixture(String name) {
  var dir = Directory.current;
  for (var i = 0; i < 8; i++) {
    final candidate = File(
      '${dir.path}${Platform.pathSeparator}fixtures${Platform.pathSeparator}audio${Platform.pathSeparator}$name',
    );
    if (candidate.existsSync()) return candidate.path;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError('fixture $name not found from ${Directory.current.path}');
}

Future<AudioSnapshot> _waitFor(
  WidgetTester tester,
  bool Function(AudioSnapshot snapshot) predicate, {
  Duration timeout = const Duration(seconds: 20),
  String? reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  var last = audioSnapshot();
  while (DateTime.now().isBefore(deadline)) {
    if (predicate(last)) return last;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await tester.pump();
    last = audioSnapshot();
  }
  fail('Timed out waiting for ${reason ?? 'snapshot'}: $last');
}

Future<void> _waitForText(WidgetTester tester, String text) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (DateTime.now().isBefore(deadline)) {
    if (find.widgetWithText(OutlinedButton, text).evaluate().isNotEmpty ||
        find.text(text).evaluate().isNotEmpty ||
        find.textContaining(text).evaluate().isNotEmpty) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await tester.pump();
  }
  fail('Timed out waiting for text "$text"');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await RustLib.init();
  });

  testWidgets('PC probe plays, pauses, seeks, advances and stops via FRB', (
    WidgetTester tester,
  ) async {
    final paths = <String>[
      _findFixture('tone_44100_stereo.wav'),
      _findFixture('tone_48000_stereo.flac'),
      _findFixture('tone_96000_stereo.flac'),
      _findFixture('tone_44100_stereo.mp3'),
    ];
    await tester.pumpWidget(
      MaterialApp(home: PcAudioProbePage(initialPaths: paths)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('4 个文件'), findsOneWidget);

    try {
      await tester.tap(find.text('加载并播放'));
      await tester.pump();
      final started = await _waitFor(
        tester,
        (snapshot) => snapshot.state == 'playing' && snapshot.trackCount == 4,
        reason: 'playing state',
      );
      expect(started.deviceName, isNotEmpty);
      expect(started.trackIndex, 1);
      await _waitForText(tester, '播放中');
      expect(find.textContaining('播放中'), findsWidgets);
      expect(started.sourceRate, 44100);
      expect(started.streamRate, 44100);
      expect(started.outputFormat, isNotEmpty);

      await _waitFor(
        tester,
        (snapshot) => snapshot.positionMs >= 250,
        reason: 'playback position to advance',
      );
      final beforePause = audioSnapshot();
      expect(beforePause.finished, isFalse);

      await tester.tap(find.widgetWithText(OutlinedButton, '暂停'));
      await tester.pump();
      await _waitFor(
        tester,
        (snapshot) => snapshot.state == 'paused' && snapshot.paused,
        reason: 'paused state',
      );
      final pausedA = audioSnapshot();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await tester.pump();
      final pausedB = audioSnapshot();
      expect((pausedB.positionMs - pausedA.positionMs).abs(), lessThan(5.0));
      expect(pausedB.state, 'paused');
      await _waitForText(tester, '已暂停');
      expect(find.textContaining('已暂停'), findsWidgets);

      final slider = tester.widget<Slider>(find.byType(Slider));
      slider.onChangeEnd?.call(900);
      await tester.pump();
      final seeked = await _waitFor(
        tester,
        (snapshot) =>
            snapshot.state == 'paused' &&
            (snapshot.positionMs - 900).abs() < 25,
        reason: 'seek to 900 ms while paused',
      );
      expect(seeked.trackIndex, 1);

      await _waitForText(tester, '继续');
      await tester.tap(find.widgetWithText(OutlinedButton, '继续'));
      await tester.pump();
      await _waitFor(
        tester,
        (snapshot) => snapshot.state == 'playing' && snapshot.positionMs > 930,
        reason: 'resume after seek',
      );

      await tester.tap(find.text('下一首'));
      await tester.pump();
      final next = await _waitFor(
        tester,
        (snapshot) =>
            snapshot.state == 'playing' &&
            snapshot.trackIndex == 2 &&
            snapshot.sourceRate == 48000,
        reason: 'next track at 48 kHz',
      );
      expect(next.streamRate, 48000);
      expect(next.trackName, 'tone_48000_stereo.flac');
    } finally {
      try {
        await audioStop();
      } catch (_) {
        // Best effort cleanup.
      }
    }

    await _waitFor(
      tester,
      (snapshot) => snapshot.state == 'idle',
      reason: 'idle after stop',
    );
    await _waitForText(tester, '停止');
    await _waitForText(tester, '空闲');
    expect(find.textContaining('空闲'), findsWidgets);
  });
}
