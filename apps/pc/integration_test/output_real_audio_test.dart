import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:personal_music_pc/home_shell.dart';
import 'package:personal_music_pc/playback/output_device.dart';
import 'package:personal_music_pc/src/rust/api/audio.dart' as rust_audio;
import 'package:personal_music_pc/src/rust/frb_generated.dart';

import 'support/s1_02_fixture.dart' show pumpUntil, visibleTrackRowIds;
import 'support/s1_03_support.dart';

Future<void> _pumpRealApp(WidgetTester tester, S103Library library) async {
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
        outputMonitor: const FrbOutputMonitor(),
      ),
    ),
  );
  final expectedCount = '${library.tracks.length} 首 · 按自定义顺序';
  await pumpUntil(
    tester,
    () =>
        find.textContaining(expectedCount).evaluate().isNotEmpty &&
        visibleTrackRowIds(tester).isNotEmpty,
    reason: 'All Songs initial load for real output test',
  );
}

String _value(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('output-device-value'))).data ??
    '';

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('nav-settings')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('settings-page')).evaluate().isNotEmpty,
    reason: 'settings page opens (real output)',
  );
}

Future<void> _openDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('output-device-open')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('output-device-dialog')).evaluate().isNotEmpty,
    reason: 'output dialog opens (real output)',
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await RustLib.init();
  });

  testWidgets(
    'S1-04 real COM endpoints + real engine explicit switch and follow round-trip',
    (WidgetTester tester) async {
      final initial = await rust_audio.audioOutputSnapshot();
      // ignore: avoid_print
      print(
        'REAL_OUTPUT endpoints=${initial.endpoints.length} default=${initial.defaultId} '
        'listener=${initial.listenerActive} revision=${initial.revision} error="${initial.error}"',
      );
      for (final endpoint in initial.endpoints) {
        // ignore: avoid_print
        print(
          'REAL_ENDPOINT name=${endpoint.name} adapter=${endpoint.adapter} '
          'container=${endpoint.container} default=${endpoint.isDefault} id=${endpoint.id}',
        );
      }
      expect(initial.error, isEmpty, reason: 'COM enumeration succeeded');
      expect(initial.endpoints, isNotEmpty);
      final defaultMatch = initial.endpoints
          .where((endpoint) => endpoint.id == initial.defaultId)
          .firstOrNull;
      if (defaultMatch == null) {
        fail('default endpoint is not an active endpoint');
      }
      final defaultEndpoint = defaultMatch;
      final nonDefault = initial.endpoints
          .where((endpoint) => endpoint.id != initial.defaultId)
          .toList();
      rust_audio.AudioOutputEndpoint? target;
      for (final preferred in <String>['HECATE', 'MG27Q', 'ARZOPA']) {
        for (final endpoint in nonDefault) {
          if (endpoint.name.contains(preferred)) {
            target = endpoint;
            break;
          }
        }
        if (target != null) break;
      }
      target ??= nonDefault
          .where((endpoint) => !endpoint.name.contains('Steam'))
          .firstOrNull;
      final targetEndpoint = target;
      if (targetEndpoint == null) {
        // ignore: avoid_print
        print('REAL_OUTPUT_SKIP no second active output endpoint available');
        return;
      }
      // ignore: avoid_print
      print('REAL_TARGET name=${targetEndpoint.name} id=${targetEndpoint.id}');
      final library = await createS103Library(count: 2);
      try {
        await _pumpRealApp(tester, library);
        final t1 = library.byTitle('静音曲 01');
        await tester.tap(find.byKey(ValueKey<String>('track-row-${t1.id}')));
        await pumpUntil(
          tester,
          () {
            final snap = rust_audio.audioSnapshot();
            return snap.state == 'playing' &&
                snap.deviceName == defaultEndpoint.name &&
                snap.trackPath.endsWith('01 - 静音曲 01.wav');
          },
          timeout: const Duration(seconds: 20),
          reason: 'real playback starts on the COM-reported default endpoint',
        );
        // Let playback advance so the switch must preserve real progress.
        await pumpUntil(
          tester,
          () => rust_audio.audioSnapshot().positionMs >= 1100,
          timeout: const Duration(seconds: 10),
          reason: 'progress reaches >1 s before switching',
        );
        final positionBefore = rust_audio.audioSnapshot().positionMs;

        await _openSettings(tester);
        expect(_value(tester), '跟随系统默认（当前：${defaultEndpoint.name}）');
        await _openDialog(tester);
        expect(
          find.text('${targetEndpoint.name} · ${targetEndpoint.adapter}（系统默认）'),
          findsNothing,
          reason: 'selected target is not the system default',
        );
        await tester.tap(
          find.byKey(ValueKey<String>('output-option-${targetEndpoint.id}')),
        );
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('output-device-dialog'))
                  .evaluate()
                  .isEmpty &&
              _value(tester) == targetEndpoint.name,
          timeout: const Duration(seconds: 20),
          reason: 'explicit selection commits in settings',
        );
        await pumpUntil(
          tester,
          () {
            final snap = rust_audio.audioSnapshot();
            return snap.state == 'playing' &&
                snap.deviceName == targetEndpoint.name &&
                snap.trackPath.endsWith('01 - 静音曲 01.wav');
          },
          timeout: const Duration(seconds: 20),
          reason: 'real engine stream moved to the explicit endpoint',
        );
        final positionAfterExplicit = rust_audio.audioSnapshot().positionMs;
        expect(
          positionAfterExplicit,
          greaterThanOrEqualTo(positionBefore - 150),
          reason: 'explicit switch preserves playback progress',
        );
        final savedExplicit = await library.prefs().loadOutputSelection();
        expect(savedExplicit.isExplicit, isTrue);
        expect(savedExplicit.deviceId, targetEndpoint.id);
        expect(savedExplicit.name, targetEndpoint.name);
        expect(savedExplicit.container, targetEndpoint.container);

        // Switch back to follow while playing: the real engine returns to the
        // current system default, keeping playback/progress.
        await _openDialog(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('output-option-follow')),
        );
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('output-device-dialog'))
                  .evaluate()
                  .isEmpty &&
              _value(tester) == '跟随系统默认（当前：${defaultEndpoint.name}）',
          timeout: const Duration(seconds: 20),
          reason: 'follow selection returns to default',
        );
        await pumpUntil(
          tester,
          () {
            final snap = rust_audio.audioSnapshot();
            return snap.state == 'playing' &&
                snap.deviceName == defaultEndpoint.name &&
                snap.trackPath.endsWith('01 - 静音曲 01.wav');
          },
          timeout: const Duration(seconds: 20),
          reason: 'real engine stream returned to the default endpoint',
        );
        expect(
          rust_audio.audioSnapshot().positionMs,
          greaterThanOrEqualTo(positionAfterExplicit - 500),
          reason: 'follow switch preserves playback progress',
        );
        final savedFollow = await library.prefs().loadOutputSelection();
        expect(savedFollow.isExplicit, isFalse);
        // ignore: avoid_print
        print(
          'REAL_OUTPUT_RESULT default=${defaultEndpoint.name} target=${targetEndpoint.name} '
          'positionBefore=${positionBefore.round()} '
          'positionAfterExplicit=${positionAfterExplicit.round()} '
          'finalState=${rust_audio.audioSnapshot().state} '
          'finalDevice=${rust_audio.audioSnapshot().deviceName}',
        );
      } finally {
        await rust_audio.audioStop();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 200));
        await library.dispose();
      }
    },
  );
}
