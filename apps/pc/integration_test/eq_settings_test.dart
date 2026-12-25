import 'dart:math';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pm_domain/pm_domain.dart';
import 'package:personal_music_pc/home_shell.dart';
import 'package:personal_music_pc/playback/output_device.dart';

import 'support/s1_02_fixture.dart' show pumpUntil, visibleTrackRowIds;
import 'support/s1_03_support.dart';
import 'support/s1_04_support.dart';

const String _idA = 'wasapi:usb-main';
const String _idB = 'wasapi:hdmi-mg27q';
const String _nameA = '扬声器 (USBAudio2.0)';
const String _nameB = 'MG27Q (NVIDIA High Definition Audio)';

FakeOutputMonitor _monitor() => FakeOutputMonitor(
  endpoints: <OutputEndpoint>[
    testEndpoint(_idA, _nameA, adapter: 'USB Audio Device', isDefault: true),
    testEndpoint(_idB, _nameB, adapter: 'NVIDIA High Definition Audio'),
  ],
  defaultId: _idA,
);

Future<void> _pumpApp(
  WidgetTester tester,
  S103Library library,
  FakeAudioBackend backend,
  FakeOutputMonitor monitor,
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
        outputMonitor: monitor,
      ),
    ),
  );
  final expectedCount = '${library.tracks.length} 首 · 按自定义顺序';
  await pumpUntil(
    tester,
    () =>
        find.textContaining(expectedCount).evaluate().isNotEmpty &&
        visibleTrackRowIds(tester).isNotEmpty,
    reason: 'All Songs load',
  );
}

Future<void> _openSettings(WidgetTester tester) async {
  if (find.byKey(const Key('settings-page')).evaluate().isNotEmpty) return;
  await tester.tap(find.byKey(const Key('nav-settings')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('settings-page')).evaluate().isNotEmpty,
    reason: 'settings opens',
  );
}

Future<void> _openEqDialog(WidgetTester tester) async {
  await _openSettings(tester);
  await tester.ensureVisible(find.byKey(const Key('eq-open')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('eq-open')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('eq-dialog')).evaluate().isNotEmpty,
    reason: 'EQ dialog opens',
  );
}

String _text(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data ?? '';

Future<void> _waitEqPrefs(
  WidgetTester tester,
  S103Library library,
  bool Function(EqSettings settings) condition, {
  String? reason,
}) async {
  // Let the queued prefs write finish before polling. The prefs file is replaced
  // via temp+rename; hammering it from a second store while a write is in flight
  // can make the best-effort write lose a Windows sharing race (test-only issue).
  await tester.pump(const Duration(milliseconds: 400));
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  EqSettings? last;
  while (DateTime.now().isBefore(deadline)) {
    last = await library.prefs().loadEqSettings();
    if (condition(last)) return;
    await tester.pump(const Duration(milliseconds: 150));
  }
  fail(
    'Timed out waiting for EQ prefs${reason == null ? '' : ': $reason'}'
    ' (last=$last)',
  );
}

Future<void> _tapPreset(WidgetTester tester, String id) async {
  final finder = find.byKey(ValueKey<String>('eq-preset-$id'));
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

Future<void> _setBand(WidgetTester tester, int index, double value) async {
  var slider = tester.widget<Slider>(
    find.byKey(ValueKey<String>('eq-band-$index')),
  );
  slider.onChanged!(value);
  await tester.pump();
  slider = tester.widget<Slider>(
    find.byKey(ValueKey<String>('eq-band-$index')),
  );
  slider.onChangeEnd!(value);
  await tester.pump();
}

bool _eqAutoSelected(WidgetTester tester) =>
    tester.widget<ChoiceChip>(find.byKey(const Key('eq-preamp-auto'))).selected;

Future<void> _setPreamp(WidgetTester tester, double value) async {
  var slider = tester.widget<Slider>(find.byKey(const Key('eq-preamp')));
  slider.onChanged!(value);
  await tester.pump();
  slider = tester.widget<Slider>(find.byKey(const Key('eq-preamp')));
  slider.onChangeEnd!(value);
  await tester.pump();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'S2-02 EQ dialog: defaults, focus/Esc and transport-free open/close',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final monitor = _monitor();
      try {
        await _pumpApp(tester, library, backend, monitor);
        await _openSettings(tester);
        await tester.ensureVisible(find.byKey(const Key('eq-open')));
        await tester.pump();
        expect(_text(tester, const Key('eq-settings-current')), '当前：平直');
        await _openEqDialog(tester);
        expect(_text(tester, const Key('eq-title')), '音效');
        expect(_text(tester, const Key('eq-dialog-current')), '当前：平直');
        expect(
          tester
              .widget<ChoiceChip>(find.byKey(const Key('eq-preset-flat')))
              .selected,
          isTrue,
        );
        expect(
          tester.widget<Switch>(find.byKey(const Key('eq-enabled'))).value,
          isTrue,
        );
        expect(_text(tester, const Key('eq-band-value-0')), '0.0 dB');
        expect(_text(tester, const Key('eq-preamp-value')), '0.0 dB');
        final callsBefore = List<String>.of(backend.calls);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () => find.byKey(const Key('eq-dialog')).evaluate().isEmpty,
          reason: 'Esc closes EQ dialog',
        );
        await pumpUntil(
          tester,
          () => tester
              .widget<OutlinedButton>(find.byKey(const Key('eq-open')))
              .focusNode!
              .hasFocus,
          reason: 'focus returns to EQ settings button',
        );
        expect(
          backend.calls,
          callsBefore,
          reason: 'opening/closing EQ never touches playback',
        );
        expect(find.byKey(const Key('settings-page')), findsOneWidget);
        expect(
          await library.prefs().loadEqSettings(),
          EqSettings.flat(),
          reason: 'default open/close does not rewrite non-default EQ',
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S2-02 EQ presets/toggle apply without interrupting playback and persist shared state',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final monitor = _monitor();
      try {
        await _pumpApp(tester, library, backend, monitor);
        final t1 = library.byTitle('静音曲 01');
        await tester.tap(find.byKey(ValueKey<String>('track-row-${t1.id}')));
        await pumpUntil(
          tester,
          () =>
              backend.state == 'playing' &&
              backend.calls.any((c) => c.startsWith('play:')),
          reason: 'playback starts',
        );
        backend.tick(1200);
        await pumpUntil(
          tester,
          () => _text(tester, const Key('player-position')) == '0:01',
          reason: 'position advances',
        );
        final transportBefore = List<String>.of(backend.calls);
        final posBefore = backend.positionMs;
        await _openEqDialog(tester);
        await _tapPreset(tester, 'pop');
        await pumpUntil(
          tester,
          () =>
              backend.eqEnabled &&
              backend.eqBandGains[0] == 2.0 &&
              backend.eqPreampDb == -2.5,
          reason: 'pop preset reaches engine',
        );
        await _waitEqPrefs(
          tester,
          library,
          (s) => s.presetId == 'pop' && s.preampAuto,
          reason: 'pop persisted',
        );
        expect(_text(tester, const Key('eq-dialog-current')), '当前：流行');
        expect(
          backend.calls,
          transportBefore,
          reason: 'preset switch does not reopen/restart playback',
        );
        expect(backend.state, 'playing');
        expect(backend.positionMs, posBefore);

        await _tapPreset(tester, 'rock');
        await pumpUntil(
          tester,
          () => backend.eqBandGains[0] == 3.0 && backend.eqPreampDb == -3.0,
          reason: 'rock preset reaches engine',
        );
        expect(backend.calls, transportBefore);
        expect(backend.state, 'playing');

        await tester.tap(find.byKey(const Key('eq-enabled')));
        await pumpUntil(
          tester,
          () => backend.eqEnabled == false,
          reason: 'EQ toggle reaches engine',
        );
        expect(_text(tester, const Key('eq-enabled-state')), '已关闭');
        expect(backend.calls, transportBefore);
        expect(backend.state, 'playing');
        await tester.tap(find.byKey(const Key('eq-enabled')));
        await pumpUntil(
          tester,
          () => backend.eqEnabled == true,
          reason: 'EQ re-enabled',
        );
        await tester.tap(find.byKey(const Key('eq-close')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('eq-dialog')).evaluate().isEmpty,
          reason: 'Done closes EQ dialog',
        );
        expect(_text(tester, const Key('eq-settings-current')), '当前：摇滚');
        final saved = await library.prefs().loadEqSettings();
        expect(saved.presetId, 'rock');
        expect(saved.enabled, isTrue);
        expect(backend.calls, transportBefore);
        expect(backend.state, 'playing');
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S2-02 EQ custom bands/preamp/reset and engine failure keep the last real state',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final monitor = _monitor();
      try {
        await _pumpApp(tester, library, backend, monitor);
        await _openEqDialog(tester);
        await _tapPreset(tester, 'vocal');
        await pumpUntil(
          tester,
          () => backend.eqBandGains[5] == 2.5 && backend.eqPreampDb == -2.5,
          reason: 'vocal preset applied',
        );
        await _setBand(tester, 5, 6.0);
        await pumpUntil(
          tester,
          () =>
              backend.eqBandGains[5] == 6.0 &&
              backend.eqPreampDb == -6.0 &&
              backend.eqEnabled,
          reason: 'band gain applied with auto preamp',
        );
        await _waitEqPrefs(
          tester,
          library,
          (s) =>
              s.presetId == null &&
              s.bandGains[5] == 6.0 &&
              s.preampAuto &&
              s.preampDb == -6.0,
          reason: 'custom band persisted with auto preamp',
        );
        expect(_text(tester, const Key('eq-dialog-current')), '当前：自定义');
        expect(_text(tester, const Key('eq-preamp-value')), '-6.0 dB');
        expect(
          tester
              .widget<ChoiceChip>(find.byKey(const Key('eq-preamp-auto')))
              .selected,
          isTrue,
        );

        await _setPreamp(tester, -3.0);
        await pumpUntil(
          tester,
          () => backend.eqPreampDb == -3.0 && !(_eqAutoSelected(tester)),
          reason: 'manual preamp override applied',
        );
        await _waitEqPrefs(
          tester,
          library,
          (s) => !s.preampAuto && s.preampDb == -3.0,
          reason: 'manual preamp persisted',
        );
        await tester.ensureVisible(find.byKey(const Key('eq-preamp-auto')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('eq-preamp-auto')));
        await pumpUntil(
          tester,
          () => backend.eqPreampDb == -6.0 && _eqAutoSelected(tester),
          reason: 'auto preamp restored',
        );

        await tester.ensureVisible(find.byKey(const Key('eq-reset')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('eq-reset')));
        await pumpUntil(
          tester,
          () =>
              backend.eqBandGains.every((g) => g == 0.0) &&
              backend.eqPreampDb == 0.0 &&
              backend.eqEnabled,
          reason: 'reset returns to flat',
        );
        await _waitEqPrefs(
          tester,
          library,
          (s) => s == EqSettings.flat(),
          reason: 'flat reset persisted',
        );
        expect(_text(tester, const Key('eq-dialog-current')), '当前：平直');

        backend.failNextEq = true;
        await _tapPreset(tester, 'pop');
        await pumpUntil(
          tester,
          () => find.text('均衡器设置失败，请重试。').evaluate().isNotEmpty,
          reason: 'engine EQ failure shown inline',
        );
        expect(_text(tester, const Key('eq-dialog-current')), '当前：平直');
        expect(await library.prefs().loadEqSettings(), EqSettings.flat());
        expect(backend.eqBandGains.every((g) => g == 0.0), isTrue);
        await tester.tap(find.byKey(const Key('eq-preset-pop')));
        await pumpUntil(
          tester,
          () => backend.eqBandGains[0] == 2.0 && backend.eqPreampDb == -2.5,
          reason: 'retry after engine failure succeeds',
        );
        await pumpUntil(
          tester,
          () => find.byKey(const Key('eq-error')).evaluate().isEmpty,
          reason: 'EQ error clears on success',
        );
        expect(_text(tester, const Key('eq-dialog-current')), '当前：流行');
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S2-02 EQ persists across restart and shares the PC1 output selection',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 3);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final monitor = _monitor();
      try {
        await _pumpApp(tester, library, backend, monitor);
        await _openEqDialog(tester);
        await tester.tap(find.byKey(const Key('eq-preset-pop')));
        await pumpUntil(
          tester,
          () => backend.eqBandGains[0] == 2.0,
          reason: 'pop applied before output change',
        );
        await tester.ensureVisible(find.byKey(const Key('eq-output-open')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('eq-output-open')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('output-device-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'PC1 output dialog opens from EQ',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('output-option-$_idB')),
        );
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('output-device-dialog')).evaluate().isEmpty,
          reason: 'output dialog closes',
        );
        await pumpUntil(
          tester,
          () => _text(tester, const Key('eq-output-value')).contains('MG27Q'),
          reason: 'EQ output row reflects explicit selection',
        );
        final selection = await library.prefs().loadOutputSelection();
        expect(selection.isExplicit, isTrue);
        expect(selection.deviceId, _idB);
        await _waitEqPrefs(
          tester,
          library,
          (s) => s.presetId == 'pop',
          reason: 'EQ stays pop after output switch',
        );
        await tester.tap(find.byKey(const Key('eq-close')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('eq-dialog')).evaluate().isEmpty,
          reason: 'EQ dialog closes',
        );
        await tester.ensureVisible(find.byKey(const Key('output-device-open')));
        await tester.pump();
        expect(
          _text(tester, const Key('output-device-value')),
          contains('MG27Q'),
          reason: 'Settings show the same output selection changed from EQ',
        );
        expect(_text(tester, const Key('eq-settings-current')), '当前：流行');

        // Restart HomeShell with the same prefs/store: EQ and output are restored.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 200));
        final backend2 = FakeAudioBackend(durations: library.durationByPath);
        await _pumpApp(tester, library, backend2, monitor);
        await pumpUntil(
          tester,
          () =>
              backend2.eqCalls.isNotEmpty &&
              backend2.eqBandGains[0] == 2.0 &&
              backend2.eqPreampDb == -2.5,
          reason: 'engine receives persisted EQ on startup',
        );
        await _openEqDialog(tester);
        expect(_text(tester, const Key('eq-dialog-current')), '当前：流行');
        expect(
          tester
              .widget<ChoiceChip>(find.byKey(const Key('eq-preset-pop')))
              .selected,
          isTrue,
        );
        await tester.ensureVisible(find.byKey(const Key('eq-output-open')));
        await tester.pump();
        expect(_text(tester, const Key('eq-output-value')), contains('MG27Q'));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () => find.byKey(const Key('eq-dialog')).evaluate().isEmpty,
          reason: 'Esc closes restored EQ',
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );
}
