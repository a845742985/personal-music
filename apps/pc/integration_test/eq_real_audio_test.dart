import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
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
    () => find.textContaining(expectedCount).evaluate().isNotEmpty,
    reason: 'All Songs loaded for real EQ test',
  );
}

Future<void> _openEqDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('nav-settings')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('settings-page')).evaluate().isNotEmpty,
    reason: 'settings opens for real EQ test',
  );
  await tester.ensureVisible(find.byKey(const Key('eq-open')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('eq-open')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('eq-dialog')).evaluate().isNotEmpty,
    reason: 'EQ dialog opens for real EQ test',
  );
}

Future<void> _tapPreset(WidgetTester tester, String id) async {
  final finder = find.byKey(ValueKey<String>('eq-preset-$id'));
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

String _text(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data ?? '';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await RustLib.init();
  });

  testWidgets(
    'S2-02 real engine: preset/toggle updates EQ without reopening the stream',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      try {
        await _pumpHome(tester, library);
        final t1 = library.byTitle('静音曲 01');
        await tester.tap(find.byKey(ValueKey<String>('track-row-${t1.id}')));
        await pumpUntil(
          tester,
          () {
            final snap = rust_audio.audioSnapshot();
            return snap.state == 'playing' &&
                snap.trackPath.endsWith('01 - 静音曲 01.wav');
          },
          timeout: const Duration(seconds: 20),
          reason: 'real row playback starts',
        );
        final before = rust_audio.audioSnapshot();
        expect(before.eqActive, isFalse);
        expect(before.streamOpenCount, greaterThan(0));
        final positionBefore = before.positionMs;

        await _openEqDialog(tester);
        await _tapPreset(tester, 'pop');
        await pumpUntil(
          tester,
          () {
            final snap = rust_audio.audioSnapshot();
            return snap.eqActive &&
                snap.state == 'playing' &&
                snap.positionMs > positionBefore;
          },
          timeout: const Duration(seconds: 10),
          reason: 'real EQ becomes active while playback continues',
        );
        final afterPop = rust_audio.audioSnapshot();
        expect(afterPop.state, 'playing');
        expect(afterPop.trackPath, before.trackPath);
        expect(
          afterPop.rebuildCount,
          before.rebuildCount,
          reason: 'EQ preset does not rebuild the output stream',
        );
        expect(
          afterPop.streamOpenCount,
          before.streamOpenCount,
          reason: 'EQ preset does not open a new output stream',
        );
        expect(_text(tester, const Key('eq-dialog-current')), '当前：流行');

        await _tapPreset(tester, 'rock');
        await pumpUntil(
          tester,
          () => _text(tester, const Key('eq-dialog-current')) == '当前：摇滚',
          reason: 'rock preset applied through real engine',
        );
        await tester.pump(const Duration(milliseconds: 150));
        final afterRock = rust_audio.audioSnapshot();
        expect(afterRock.eqActive, isTrue);
        expect(afterRock.state, 'playing');
        expect(afterRock.rebuildCount, before.rebuildCount);
        expect(afterRock.streamOpenCount, before.streamOpenCount);
        expect(afterRock.positionMs, greaterThan(afterPop.positionMs));

        await tester.tap(find.byKey(const Key('eq-enabled')));
        await pumpUntil(
          tester,
          () =>
              _text(tester, const Key('eq-enabled-state')) == '已关闭' &&
              !rust_audio.audioSnapshot().eqActive,
          reason: 'real EQ toggle off',
        );
        final afterOff = rust_audio.audioSnapshot();
        expect(afterOff.state, 'playing');
        expect(afterOff.rebuildCount, before.rebuildCount);
        expect(afterOff.streamOpenCount, before.streamOpenCount);
        await tester.tap(find.byKey(const Key('eq-enabled')));
        await pumpUntil(
          tester,
          () =>
              _text(tester, const Key('eq-enabled-state')) == '已开启' &&
              rust_audio.audioSnapshot().eqActive,
          reason: 'real EQ toggle on',
        );
        final afterOn = rust_audio.audioSnapshot();
        expect(afterOn.state, 'playing');
        expect(afterOn.rebuildCount, before.rebuildCount);
        expect(afterOn.streamOpenCount, before.streamOpenCount);

        await tester.tap(find.byKey(const Key('eq-close')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('eq-dialog')).evaluate().isEmpty,
          reason: 'real EQ dialog closes',
        );
        expect(_text(tester, const Key('eq-settings-current')), '当前：摇滚');
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        try {
          await rust_audio.audioSetEq(
            enabled: true,
            bandGains: List<double>.filled(10, 0.0),
            preampDb: 0.0,
          );
        } catch (_) {
          // Best-effort reset for other tests in this process.
        }
        await library.dispose();
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
