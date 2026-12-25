import 'dart:math';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/home_shell.dart';
import 'package:personal_music_pc/playback/output_device.dart';
import 'package:personal_music_pc/playback/playback_controller.dart';

import 'support/s1_02_fixture.dart'
    show isSelected, pumpUntil, visibleTrackRowIds;
import 'support/s1_03_support.dart';
import 'support/s1_04_support.dart';

const String _idA = 'wasapi:usb-main';
const String _idB = 'wasapi:hdmi-mg27q';
const String _idC = 'wasapi:usb-headset';
const String _idB2 = 'wasapi:hdmi-mg27q-2';
const String _nameA = '扬声器 (USBAudio2.0)';
const String _nameB = 'MG27Q (NVIDIA High Definition Audio)';
const String _nameC = '扬声器 (HECATE GM500)';
const String _adapterA = 'USB Audio Device';
const String _adapterB = 'NVIDIA High Definition Audio';
const String _containerB = '{container-hdmi}';

OutputEndpoint _epA({bool isDefault = false}) => testEndpoint(
  _idA,
  _nameA,
  adapter: _adapterA,
  container: '{container-usb-main}',
  isDefault: isDefault,
);

OutputEndpoint _epB() =>
    testEndpoint(_idB, _nameB, adapter: _adapterB, container: _containerB);

OutputEndpoint _epB2() =>
    testEndpoint(_idB2, _nameB, adapter: _adapterB, container: _containerB);

OutputEndpoint _epC() => testEndpoint(
  _idC,
  _nameC,
  adapter: _adapterA,
  container: '{container-usb-headset}',
);

List<OutputEndpoint> _allEndpoints() => <OutputEndpoint>[
  _epA(),
  _epB(),
  _epC(),
];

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
    reason: 'All Songs initial load',
  );
}

Future<void> _openSettings(WidgetTester tester) async {
  if (find.byKey(const Key('settings-page')).evaluate().isNotEmpty) return;
  await tester.tap(find.byKey(const Key('nav-settings')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('settings-page')).evaluate().isNotEmpty,
    reason: 'settings page opens',
  );
}

Future<void> _openOutputDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('output-device-open')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('output-device-dialog')).evaluate().isNotEmpty,
    reason: 'output dialog opens',
  );
}

Future<void> _chooseOutputOption(WidgetTester tester, String optionKey) async {
  await tester.tap(find.byKey(ValueKey<String>(optionKey)));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('output-device-dialog')).evaluate().isEmpty,
    reason: 'output dialog closes after $optionKey',
  );
}

String? _valueText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('output-device-value'))).data;

Future<void> _waitOutputSelection(
  WidgetTester tester,
  S103Library library,
  bool Function(OutputSelection selection) condition, {
  String? reason,
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (DateTime.now().isBefore(deadline)) {
    final selection = await library.prefs().loadOutputSelection();
    if (condition(selection)) return;
    await tester.pump(const Duration(milliseconds: 50));
  }
  fail(
    'Timed out waiting for output selection${reason == null ? '' : ': $reason'}',
  );
}

String _title(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('player-title'))).data ?? '';

String _tooltip(WidgetTester tester, String key) =>
    tester.widget<IconButton>(find.byKey(Key(key))).tooltip ?? '';

Future<void> _startFirstTrack(
  WidgetTester tester,
  S103Library library,
  FakeAudioBackend backend,
) async {
  final track = library.byTitle('静音曲 01');
  await tester.tap(find.byKey(ValueKey<String>('track-row-${track.id}')));
  await pumpUntil(
    tester,
    () => backend.state == 'playing' && _title(tester) == '静音曲 01',
    timeout: const Duration(seconds: 10),
    reason: 'track starts playing',
  );
}

Future<void> _tickToPosition(
  WidgetTester tester,
  FakeAudioBackend backend,
  int ms,
  String label,
) async {
  backend.tick(ms);
  await pumpUntil(
    tester,
    () =>
        tester.widget<Text>(find.byKey(const Key('player-position'))).data ==
        label,
    reason: 'position polled as $label',
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'S1-04 settings lists follow/active endpoints and persists explicit',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final monitor = FakeOutputMonitor(
        endpoints: _allEndpoints(),
        defaultId: _idA,
      );
      try {
        await _pumpApp(tester, library, backend, monitor);
        await _openSettings(tester);
        expect(find.text('设置'), findsWidgets);
        expect(find.byKey(const Key('output-device-label')), findsOneWidget);
        expect(find.text('WASAPI 共享模式 · 仅影响这台电脑的播放'), findsWidgets);
        expect(_valueText(tester), '跟随系统默认（当前：$_nameA）');

        await _openOutputDialog(tester);
        expect(
          find.byKey(const ValueKey<String>('output-option-follow')),
          findsOneWidget,
        );
        expect(
          isSelected(tester, const ValueKey<String>('output-option-follow')),
          isTrue,
        );
        expect(find.text('跟随系统默认（当前：$_nameA）'), findsWidgets);
        expect(find.text('$_nameA · $_adapterA（系统默认）'), findsOneWidget);
        expect(find.text('$_nameB · $_adapterB'), findsOneWidget);
        expect(find.text('$_nameC · $_adapterA'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('output-option-$_idB')),
          findsOneWidget,
        );
        expect(
          isSelected(tester, const ValueKey<String>('output-option-follow')),
          isTrue,
        );

        await _chooseOutputOption(tester, 'output-option-$_idB');
        await pumpUntil(
          tester,
          () => _valueText(tester) == _nameB,
          reason: 'explicit device name shown',
        );
        await _waitOutputSelection(
          tester,
          library,
          (selection) =>
              selection.isExplicit &&
              selection.deviceId == _idB &&
              selection.name == _nameB &&
              selection.container == _containerB,
          reason: 'explicit selection persisted with id/name/container',
        );
        expect(
          backend.calls,
          isEmpty,
          reason: 'selection while paused opens no stream',
        );
        await pumpUntil(
          tester,
          () => tester
              .widget<OutlinedButton>(
                find.byKey(const Key('output-device-open')),
              )
              .focusNode!
              .hasFocus,
          reason: 'focus returns to output row after choosing',
        );

        // Reopen: explicit endpoint selected, default suffix on A.
        await _openOutputDialog(tester);
        expect(
          isSelected(tester, const ValueKey<String>('output-option-$_idB')),
          isTrue,
        );
        expect(
          isSelected(tester, const ValueKey<String>('output-option-follow')),
          isFalse,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('output-device-dialog')).evaluate().isEmpty,
          reason: 'Esc closes output dialog',
        );
        await pumpUntil(
          tester,
          () => tester
              .widget<OutlinedButton>(
                find.byKey(const Key('output-device-open')),
              )
              .focusNode!
              .hasFocus,
          reason: 'Esc returns focus to output row',
        );

        // Default change while explicit: selection and value stay on B; the
        // follow option now names C and the default suffix moves.
        monitor.setDefault(_idC);
        await tester.pump(const Duration(milliseconds: 500));
        expect(_valueText(tester), _nameB);
        await _openOutputDialog(tester);
        expect(find.text('跟随系统默认（当前：$_nameC）'), findsWidgets);
        expect(find.text('$_nameC · $_adapterA（系统默认）'), findsOneWidget);
        expect(
          isSelected(tester, const ValueKey<String>('output-option-$_idB')),
          isTrue,
        );
        await _chooseOutputOption(tester, 'output-option-follow');
        await pumpUntil(
          tester,
          () => _valueText(tester) == '跟随系统默认（当前：$_nameC）',
          reason: 'follow selection shows current default C',
        );
        await _waitOutputSelection(
          tester,
          library,
          (selection) => !selection.isExplicit,
          reason: 'follow persisted without device id',
        );
        expect(backend.calls, isEmpty);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-04 follow auto-switches a playing stream preserving progress',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final monitor = FakeOutputMonitor(
        endpoints: _allEndpoints(),
        defaultId: _idA,
      );
      try {
        await _pumpApp(tester, library, backend, monitor);
        await _startFirstTrack(tester, library, backend);
        expect(backend.playDevices, <String?>[_idA]);
        await _tickToPosition(tester, backend, 1200, '0:01');

        // A→B default change while playing: rebuild on B, keep track/playing/progress.
        monitor.setDefault(_idB);
        await pumpUntil(
          tester,
          () =>
              backend.state == 'playing' &&
              backend.playDevices.length >= 2 &&
              backend.playDevices.last == _idB &&
              _title(tester) == '静音曲 01',
          timeout: const Duration(seconds: 10),
          reason: 'follow default change switches the playing stream to B',
        );
        expect(backend.playDevices, <String?>[_idA, _idB]);
        expect(backend.positionMs, greaterThanOrEqualTo(1200));
        expect(_tooltip(tester, 'player-play-pause'), '暂停');
        await _openSettings(tester);
        expect(_valueText(tester), '跟随系统默认（当前：$_nameB）');

        // Pausing then changing default stops the old paused session; the next
        // Play opens on the new default at the saved position.
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () => backend.state == 'paused',
          reason: 'paused on B',
        );
        final pausedPosition = backend.positionMs;
        monitor.setDefault(_idC);
        await pumpUntil(
          tester,
          () =>
              backend.state == 'idle' &&
              _valueText(tester) == '跟随系统默认（当前：$_nameC）',
          reason: 'paused session dropped after default changes to C',
        );
        expect(_tooltip(tester, 'player-play-pause'), '播放');
        expect(
          tester.widget<Text>(find.byKey(const Key('player-position'))).data,
          isNot('0:00'),
        );
        expect(backend.playDevices, <String?>[_idA, _idB]);
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () =>
              backend.state == 'playing' &&
              backend.playDevices.last == _idC &&
              _title(tester) == '静音曲 01',
          timeout: const Duration(seconds: 10),
          reason: 'Play after paused default change uses C',
        );
        expect(backend.positionMs, greaterThanOrEqualTo(pausedPosition));
        expect(backend.positionMs, greaterThan(0));
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-04 explicit switch while playing shows busy, keeps progress, ignores default changes',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final monitor = FakeOutputMonitor(
        endpoints: _allEndpoints(),
        defaultId: _idA,
      );
      try {
        await _pumpApp(tester, library, backend, monitor);
        await _startFirstTrack(tester, library, backend);
        await _tickToPosition(tester, backend, 1200, '0:01');
        await _openSettings(tester);
        await _openOutputDialog(tester);
        backend.nextPlayDelay = const Duration(milliseconds: 500);
        await tester.tap(
          find.byKey(const ValueKey<String>('output-option-$_idB')),
        );
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('output-device-dialog'))
                  .evaluate()
                  .isEmpty &&
              find.textContaining('正在切换到').evaluate().isNotEmpty,
          reason: 'switching busy state shown',
        );
        expect(_valueText(tester), '正在切换到 $_nameB…');
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(const Key('output-device-open')),
              )
              .onPressed,
          isNull,
          reason: 'duplicate submission disabled while switching',
        );
        await pumpUntil(
          tester,
          () =>
              backend.state == 'playing' &&
              backend.playDevices.last == _idB &&
              _valueText(tester) == _nameB,
          timeout: const Duration(seconds: 10),
          reason: 'explicit switch to B completes',
        );
        expect(backend.playDevices, <String?>[_idA, _idB]);
        expect(backend.positionMs, greaterThanOrEqualTo(1200));
        expect(_title(tester), '静音曲 01');
        expect(_tooltip(tester, 'player-play-pause'), '暂停');
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(const Key('output-device-open')),
              )
              .onPressed,
          isNotNull,
        );
        await _waitOutputSelection(
          tester,
          library,
          (selection) => selection.isExplicit && selection.deviceId == _idB,
          reason: 'explicit B persisted',
        );

        // Default changes do not affect an explicit selection or its stream.
        monitor.setDefault(_idC);
        await tester.pump(const Duration(milliseconds: 500));
        expect(backend.playDevices, <String?>[_idA, _idB]);
        expect(backend.state, 'playing');
        expect(_valueText(tester), _nameB);
        await _openOutputDialog(tester);
        expect(find.text('$_nameC · $_adapterA（系统默认）'), findsOneWidget);
        expect(
          isSelected(tester, const ValueKey<String>('output-option-$_idB')),
          isTrue,
        );
        expect(find.textContaining('（系统默认）'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('output-device-dialog')).evaluate().isEmpty,
          reason: 'dialog closed',
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-04 explicit loss pauses without fallback; same ID re-plug only restores binding',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      await library.prefs().saveOutputSelection(
        const OutputSelection.explicit(
          deviceId: _idB,
          name: _nameB,
          container: _containerB,
        ),
      );
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final monitor = FakeOutputMonitor(
        endpoints: _allEndpoints(),
        defaultId: _idA,
      );
      try {
        await _pumpApp(tester, library, backend, monitor);
        await _startFirstTrack(tester, library, backend);
        expect(backend.playDevices, <String?>[_idB]);
        await _tickToPosition(tester, backend, 1500, '0:01');

        // Unplug B: pause immediately, keep selection/progress, never play A.
        monitor.setOutputs(<OutputEndpoint>[_epA(), _epC()], defaultId: _idA);
        await pumpUntil(
          tester,
          () =>
              backend.state == 'idle' &&
              _tooltip(tester, 'player-play-pause') == '播放' &&
              _title(tester) == '静音曲 01',
          timeout: const Duration(seconds: 10),
          reason: 'explicit device removal pauses playback',
        );
        expect(backend.playDevices, <String?>[
          _idB,
        ], reason: 'no fallback play on A');
        expect(
          tester.widget<Text>(find.byKey(const Key('player-position'))).data,
          '0:01',
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('所选输出设备已断开，播放已暂停。'), findsWidgets);

        // Pressing Play while explicit device is unavailable does nothing.
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(backend.state, 'idle');
        expect(backend.playDevices, <String?>[_idB]);

        await _openSettings(tester);
        expect(_valueText(tester), '当前选择（不可用）：$_nameB');
        expect(
          tester
              .widget<Text>(find.byKey(const Key('output-device-warning')))
              .data,
          '所选输出设备已断开，播放已暂停。',
        );
        await _openOutputDialog(tester);
        expect(
          isSelected(
            tester,
            const ValueKey<String>('output-option-unavailable'),
          ),
          isTrue,
        );
        expect(find.text('当前选择（不可用）：$_nameB'), findsWidgets);
        expect(
          find.byKey(const ValueKey<String>('output-option-$_idB')),
          findsNothing,
          reason: 'unplugged endpoint is not among active options',
        );
        expect(find.text('跟随系统默认（当前：$_nameA）'), findsWidgets);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('output-device-dialog')).evaluate().isEmpty,
          reason: 'dialog closed after loss inspection',
        );

        // Same name but a new endpoint id must NOT re-bind.
        monitor.setOutputs(<OutputEndpoint>[
          _epA(),
          _epC(),
          _epB2(),
        ], defaultId: _idA);
        await tester.pump(const Duration(milliseconds: 500));
        expect(_valueText(tester), '当前选择（不可用）：$_nameB');
        expect(backend.state, 'idle');
        expect(backend.playDevices, <String?>[_idB]);

        // The original endpoint id returns: binding is restored, still paused.
        monitor.setOutputs(<OutputEndpoint>[
          _epA(),
          _epC(),
          _epB2(),
          _epB(),
        ], defaultId: _idA);
        await pumpUntil(
          tester,
          () =>
              _valueText(tester) == _nameB &&
              find.byKey(const Key('output-device-warning')).evaluate().isEmpty,
          reason: 'same endpoint id re-plug restores availability',
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(backend.state, 'idle');
        expect(_tooltip(tester, 'player-play-pause'), '播放');
        expect(backend.playDevices, <String?>[
          _idB,
        ], reason: 'no autoplay on re-plug');

        // User Play resumes on the restored explicit endpoint at saved progress.
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () =>
              backend.state == 'playing' &&
              backend.playDevices.last == _idB &&
              _title(tester) == '静音曲 01',
          timeout: const Duration(seconds: 10),
          reason: 'Play resumes on restored endpoint B',
        );
        expect(backend.positionMs, greaterThanOrEqualTo(1500));
        expect(backend.playDevices.last, _idB);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-04 startup with unavailable explicit device never builds a stream; follow selection stays paused',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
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
      await library.prefs().saveOutputSelection(
        const OutputSelection.explicit(
          deviceId: _idB,
          name: _nameB,
          container: _containerB,
        ),
      );
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final monitor = FakeOutputMonitor(
        endpoints: <OutputEndpoint>[_epA(), _epC()],
        defaultId: _idA,
      );
      try {
        await _pumpApp(tester, library, backend, monitor);
        expect(_title(tester), '静音曲 01');
        expect(_tooltip(tester, 'player-play-pause'), '播放');
        expect(
          backend.calls,
          isEmpty,
          reason: 'startup never opens a default stream',
        );

        await _openSettings(tester);
        expect(_valueText(tester), '当前选择（不可用）：$_nameB');
        expect(
          tester
              .widget<Text>(find.byKey(const Key('output-device-warning')))
              .data,
          '所选输出设备已断开，播放已暂停。',
        );
        await _openOutputDialog(tester);
        expect(
          isSelected(
            tester,
            const ValueKey<String>('output-option-unavailable'),
          ),
          isTrue,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('output-device-dialog')).evaluate().isEmpty,
          reason: 'dialog closed',
        );

        // Play in unavailable state is blocked (no fallback stream).
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(backend.calls, isEmpty);
        expect(backend.state, 'idle');
        expect(_tooltip(tester, 'player-play-pause'), '播放');

        // Change to follow while paused: clears unavailable, does NOT autoplay.
        await _openOutputDialog(tester);
        await _chooseOutputOption(tester, 'output-option-follow');
        await pumpUntil(
          tester,
          () => _valueText(tester) == '跟随系统默认（当前：$_nameA）',
          reason: 'follow shown with current default A',
        );
        await _waitOutputSelection(
          tester,
          library,
          (selection) => !selection.isExplicit,
          reason: 'follow persisted',
        );
        expect(find.byKey(const Key('output-device-warning')), findsNothing);
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          backend.calls,
          isEmpty,
          reason: 'changing to follow does not start playback',
        );
        expect(_tooltip(tester, 'player-play-pause'), '播放');

        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () =>
              backend.state == 'playing' &&
              backend.playDevices.last == _idA &&
              _title(tester) == '静音曲 01',
          timeout: const Duration(seconds: 10),
          reason: 'explicit Play starts on default A after follow selection',
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-04 follow with no default pauses and does not autoplay when default returns',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final monitor = FakeOutputMonitor(
        endpoints: _allEndpoints(),
        defaultId: _idA,
      );
      try {
        await _pumpApp(tester, library, backend, monitor);
        await _startFirstTrack(tester, library, backend);
        await _tickToPosition(tester, backend, 1200, '0:01');

        monitor.setOutputs(_allEndpoints(), defaultId: null);
        await pumpUntil(
          tester,
          () =>
              backend.state == 'idle' &&
              _tooltip(tester, 'player-play-pause') == '播放',
          timeout: const Duration(seconds: 10),
          reason: 'default loss pauses follow playback',
        );
        expect(backend.playDevices, <String?>[_idA]);
        expect(
          tester.widget<Text>(find.byKey(const Key('player-position'))).data,
          '0:01',
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('未检测到输出设备'), findsWidgets);

        await _openSettings(tester);
        expect(_valueText(tester), '跟随系统默认（未检测到输出设备）');
        expect(
          tester
              .widget<Text>(find.byKey(const Key('output-device-warning')))
              .data,
          '未检测到输出设备',
        );
        await _openOutputDialog(tester);
        expect(find.text('跟随系统默认（未检测到输出设备）'), findsWidgets);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('output-device-dialog')).evaluate().isEmpty,
          reason: 'dialog closed',
        );

        // Play while no default: blocked; default returns: still paused, no autoplay.
        await tester.tap(find.byKey(const Key('player-play-pause')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(backend.state, 'idle');
        expect(backend.playDevices, <String?>[_idA]);
        monitor.setDefault(_idB);
        await pumpUntil(
          tester,
          () => _valueText(tester) == '跟随系统默认（当前：$_nameB）',
          reason: 'default B returns in settings',
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(
          backend.state,
          'idle',
          reason: 'no autoplay after default returns',
        );
        expect(backend.playDevices, <String?>[_idA]);
        expect(_tooltip(tester, 'player-play-pause'), '播放');

        await tester.tap(find.byKey(const Key('player-play-pause')));
        await pumpUntil(
          tester,
          () =>
              backend.state == 'playing' &&
              backend.playDevices.last == _idB &&
              _title(tester) == '静音曲 01',
          timeout: const Duration(seconds: 10),
          reason: 'Play uses new default B preserving progress',
        );
        expect(backend.positionMs, greaterThanOrEqualTo(1200));
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-04 failed explicit switch rolls back to previous device with inline error',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final monitor = FakeOutputMonitor(
        endpoints: _allEndpoints(),
        defaultId: _idA,
      );
      try {
        await _pumpApp(tester, library, backend, monitor);
        await _startFirstTrack(tester, library, backend);
        await _tickToPosition(tester, backend, 1200, '0:01');
        await _openSettings(tester);
        await _openOutputDialog(tester);
        backend.nextPlayDelay = const Duration(milliseconds: 400);
        backend.failNextPlay = true;
        await tester.tap(
          find.byKey(const ValueKey<String>('output-option-$_idB')),
        );
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('output-device-dialog'))
                  .evaluate()
                  .isEmpty &&
              find.textContaining('正在切换到').evaluate().isNotEmpty,
          reason: 'busy label shown while switch is attempted',
        );
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('output-device-error'))
                  .evaluate()
                  .isNotEmpty &&
              backend.state == 'playing',
          timeout: const Duration(seconds: 10),
          reason: 'switch failure rolls back to the old stream',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('output-device-error')))
              .data,
          '无法切换到 $_nameB，已保持 $_nameA。',
        );
        expect(_valueText(tester), '跟随系统默认（当前：$_nameA）');
        expect(
          _tooltip(tester, 'player-play-pause'),
          '暂停',
          reason: 'rollback keeps playing',
        );
        expect(backend.playDevices, <String?>[_idA, _idB, _idA]);
        expect(backend.positionMs, greaterThanOrEqualTo(1200));
        expect(_title(tester), '静音曲 01');
        await _waitOutputSelection(
          tester,
          library,
          (selection) => !selection.isExplicit,
          reason: 'failed switch does not change persisted selection',
        );
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(const Key('output-device-open')),
              )
              .onPressed,
          isNotNull,
          reason: 'row usable again after failed switch',
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-04 explicit selection survives HomeShell rebuild and starts only on Play',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final monitor1 = FakeOutputMonitor(
        endpoints: _allEndpoints(),
        defaultId: _idA,
      );
      final backend1 = FakeAudioBackend(durations: library.durationByPath);
      try {
        await _pumpApp(tester, library, backend1, monitor1);
        await _openSettings(tester);
        await _openOutputDialog(tester);
        await _chooseOutputOption(tester, 'output-option-$_idB');
        await pumpUntil(
          tester,
          () => _valueText(tester) == _nameB,
          reason: 'explicit B selected while paused',
        );
        expect(backend1.calls, isEmpty);
        await _waitOutputSelection(
          tester,
          library,
          (selection) => selection.isExplicit && selection.deviceId == _idB,
          reason: 'explicit selection saved before rebuild',
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 200));
        final monitor2 = FakeOutputMonitor(
          endpoints: _allEndpoints(),
          defaultId: _idA,
        );
        final backend2 = FakeAudioBackend(durations: library.durationByPath);
        await _pumpApp(tester, library, backend2, monitor2);
        expect(
          backend2.calls,
          isEmpty,
          reason: 'restart restores paused, no autoplay',
        );
        await _openSettings(tester);
        expect(_valueText(tester), _nameB);
        expect(find.byKey(const Key('output-device-warning')), findsNothing);
        expect(backend2.calls, isEmpty);

        await tester.tap(find.byKey(const Key('nav-all-songs')));
        await pumpUntil(
          tester,
          () => visibleTrackRowIds(tester).isNotEmpty,
          reason: 'return to All Songs',
        );
        final t1 = library.byTitle('静音曲 01');
        await tester.tap(find.byKey(ValueKey<String>('track-row-${t1.id}')));
        await pumpUntil(
          tester,
          () =>
              backend2.state == 'playing' &&
              backend2.playDevices.last == _idB &&
              _title(tester) == '静音曲 01',
          timeout: const Duration(seconds: 10),
          reason: 'Play uses persisted explicit device B',
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-04 QA P1: follow recovers to the new default after a failed manual switch',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final monitor = FakeOutputMonitor(
        endpoints: _allEndpoints(),
        defaultId: _idA,
      );
      final controller = PlaybackController(
        store: library.store,
        pathResolver: library.pathFor,
        backend: backend,
        random: Random(7),
        outputMonitor: monitor,
        outputPrefs: library.prefs(),
        outputPollInterval: const Duration(hours: 1),
      );
      try {
        await controller.initialize();
        await controller.playFromLibrary(library.byTitle('静音曲 01'));
        expect(backend.playDevices, <String?>[_idA]);
        expect(controller.playing, isTrue);

        // The system default changed to B but no poll has delivered it yet.
        monitor.setDefault(_idB);
        backend.failNextPlay = true;
        await controller.selectOutputDevice(_idC);
        expect(controller.outputSelection.isExplicit, isFalse);
        expect(controller.outputError, '无法切换到 $_nameC，已保持 $_nameA。');
        expect(backend.playDevices, <String?>[_idA, _idC, _idA]);
        expect(controller.playing, isTrue);

        // The next poll sees default B while the stream is still on A. Even
        // though the stored snapshot already names B, follow must correct it.
        await controller.refreshOutputSnapshotForTest();
        expect(backend.playDevices, <String?>[_idA, _idC, _idA, _idB]);
        expect(controller.playing, isTrue);
        expect(controller.outputError, isNull);
        expect(controller.outputValueLabel, '跟随系统默认（当前：$_nameB）');
      } finally {
        controller.dispose();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-04 QA P2: one transient no-default snapshot does not pause follow',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final monitor = FakeOutputMonitor(
        endpoints: _allEndpoints(),
        defaultId: _idA,
      );
      final controller = PlaybackController(
        store: library.store,
        pathResolver: library.pathFor,
        backend: backend,
        random: Random(7),
        outputMonitor: monitor,
        outputPrefs: library.prefs(),
        outputPollInterval: const Duration(hours: 1),
      );
      try {
        await controller.initialize();
        await controller.playFromLibrary(library.byTitle('静音曲 01'));
        expect(backend.playDevices, <String?>[_idA]);

        // One snapshot without a default (enumeration race) must not pause.
        monitor.setOutputs(_allEndpoints(), defaultId: null);
        await controller.refreshOutputSnapshotForTest();
        expect(controller.playing, isTrue);
        expect(backend.state, 'playing');
        expect(backend.playDevices, <String?>[_idA]);

        // Default returns as B; follow corrects the stream from A to B.
        monitor.setDefault(_idB);
        await controller.refreshOutputSnapshotForTest();
        expect(controller.playing, isTrue);
        expect(backend.playDevices, <String?>[_idA, _idB]);
        expect(controller.outputValueLabel, '跟随系统默认（当前：$_nameB）');
      } finally {
        controller.dispose();
        await library.dispose();
      }
    },
  );
}
