import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:personal_music_pc/home_shell.dart';
import 'package:personal_music_pc/playback/output_device.dart';
import 'package:personal_music_pc/src/rust/api/audio.dart' as rust_audio;
import 'package:personal_music_pc/src/rust/frb_generated.dart';

import 'support/s1_02_fixture.dart' show pumpUntil, visibleTrackRowIds;
import 'support/s1_03_support.dart';

Future<String> _helperPath() async {
  final candidates = <String>[
    p.join(
      Directory.current.path,
      'integration_test',
      'support',
      'set_default_output.ps1',
    ),
    p.join(
      Directory.current.path,
      'apps',
      'pc',
      'integration_test',
      'support',
      'set_default_output.ps1',
    ),
  ];
  for (final candidate in candidates) {
    if (await File(candidate).exists()) return candidate;
  }
  fail('set_default_output.ps1 not found from ${Directory.current.path}');
}

Future<void> _setDefault(WidgetTester tester, String endpointId) async {
  final helper = await _helperPath();
  final tempDir = p.join(
    Directory.current.path,
    'build',
    'pm-test-tmp',
    'default-switch-tmp',
  );
  await Directory(tempDir).create(recursive: true);
  final result = await Process.run(
    'powershell',
    <String>[
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      helper,
      '-DeviceId',
      endpointId,
      '-Role',
      '0',
    ],
    environment: <String, String>{'TEMP': tempDir, 'TMP': tempDir},
  );
  await tester.pump();
  if (result.exitCode != 0) {
    fail(
      'set_default_output failed (${result.exitCode}): ${result.stdout} ${result.stderr}',
    );
  }
}

Future<rust_audio.AudioOutputSnapshot> _waitOutputSnapshot(
  WidgetTester tester,
  Future<bool> Function(rust_audio.AudioOutputSnapshot snapshot) condition, {
  required String reason,
  Duration timeout = const Duration(seconds: 15),
}) async {
  final deadline = DateTime.now().add(timeout);
  rust_audio.AudioOutputSnapshot? latest;
  while (DateTime.now().isBefore(deadline)) {
    latest = await rust_audio.audioOutputSnapshot();
    if (await condition(latest)) return latest;
    await tester.pump(const Duration(milliseconds: 80));
  }
  fail(
    'Timed out waiting for output snapshot: $reason (latest=${latest?.defaultId})',
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await RustLib.init();
  });

  // This test temporarily changes the Windows default output (then restores
  // it). It is opt-in so ordinary test runs never mutate system audio settings.
  final enabled = Platform.environment['PM_OUTPUT_REAL_DEFAULT_SWITCH'] == '1';

  testWidgets(
    'S1-04 real Windows default change drives follow switch and COM revision',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final initial = await rust_audio.audioOutputSnapshot();
      final initialDefault = initial.endpoints
          .where((endpoint) => endpoint.id == initial.defaultId)
          .firstOrNull;
      if (initialDefault == null || initial.error.isNotEmpty) {
        // ignore: avoid_print
        print(
          'REAL_DEFAULT_SWITCH_SKIP no default endpoint / error=${initial.error}',
        );
        return;
      }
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
      final targetEndpoint = target;
      if (targetEndpoint == null) {
        // ignore: avoid_print
        print('REAL_DEFAULT_SWITCH_SKIP no second active endpoint');
        return;
      }
      // ignore: avoid_print
      print(
        'REAL_DEFAULT_SWITCH_START initial=${initialDefault.name} target=${targetEndpoint.name} '
        'revision=${initial.revision} listener=${initial.listenerActive}',
      );
      final library = await createS103Library(count: 2);
      var defaultRestored = false;
      try {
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
        await pumpUntil(
          tester,
          () =>
              find
                  .textContaining('${library.tracks.length} 首 · 按自定义顺序')
                  .evaluate()
                  .isNotEmpty &&
              visibleTrackRowIds(tester).isNotEmpty,
          reason: 'real default-switch app loaded',
        );
        final t1 = library.byTitle('静音曲 01');
        await tester.tap(find.byKey(ValueKey<String>('track-row-${t1.id}')));
        await pumpUntil(
          tester,
          () {
            final snap = rust_audio.audioSnapshot();
            return snap.state == 'playing' &&
                snap.deviceName == initialDefault.name &&
                snap.trackPath.endsWith('01 - 静音曲 01.wav');
          },
          timeout: const Duration(seconds: 20),
          reason: 'playing on initial default',
        );
        await pumpUntil(
          tester,
          () => rust_audio.audioSnapshot().positionMs >= 1200,
          timeout: const Duration(seconds: 10),
          reason: 'progress before real default change',
        );
        final positionBefore = rust_audio.audioSnapshot().positionMs;

        // Change the real Windows default output; the COM listener must bump the
        // revision and the app must switch the playing stream (follow mode).
        await _setDefault(tester, targetEndpoint.id);
        defaultRestored = false;
        final afterSet = await _waitOutputSnapshot(
          tester,
          (snapshot) async =>
              snapshot.defaultId == targetEndpoint.id &&
              snapshot.revision > initial.revision,
          reason: 'COM listener revision/default updated to target',
        );
        // ignore: avoid_print
        print(
          'REAL_DEFAULT_SWITCH_AFTER_SET default=${afterSet.defaultId} revision=${afterSet.revision}',
        );
        await pumpUntil(
          tester,
          () {
            final snap = rust_audio.audioSnapshot();
            return snap.state == 'playing' &&
                snap.deviceName == targetEndpoint.name &&
                snap.trackPath.endsWith('01 - 静音曲 01.wav') &&
                snap.positionMs >= positionBefore - 150;
          },
          timeout: const Duration(seconds: 20),
          reason: 'follow default change moved the real stream to target',
        );
        expect(
          rust_audio.audioSnapshot().positionMs,
          greaterThanOrEqualTo(positionBefore - 150),
          reason: 'real follow switch preserves progress',
        );
        await tester.tap(find.byKey(const Key('nav-settings')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('settings-page')).evaluate().isNotEmpty,
          reason: 'settings opened after real default switch',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('output-device-value')))
              .data,
          '跟随系统默认（当前：${targetEndpoint.name}）',
        );
        final followPrefs = await library.prefs().loadOutputSelection();
        expect(followPrefs.isExplicit, isFalse);

        // Restore the real Windows default; follow must switch back while playing.
        await _setDefault(tester, initialDefault.id);
        defaultRestored = true;
        final afterRestore = await _waitOutputSnapshot(
          tester,
          (snapshot) async => snapshot.defaultId == initialDefault.id,
          reason: 'COM default restored to initial endpoint',
        );
        await pumpUntil(
          tester,
          () {
            final snap = rust_audio.audioSnapshot();
            return snap.state == 'playing' &&
                snap.deviceName == initialDefault.name &&
                snap.trackPath.endsWith('01 - 静音曲 01.wav');
          },
          timeout: const Duration(seconds: 20),
          reason: 'follow default restore moved the real stream back',
        );
        expect(
          afterRestore.revision,
          greaterThan(afterSet.revision),
          reason: 'COM listener saw the restore notification too',
        );
        // ignore: avoid_print
        print(
          'REAL_DEFAULT_SWITCH_RESULT revisionSet=${afterSet.revision} '
          'revisionRestore=${afterRestore.revision} positionBefore=${positionBefore.round()} '
          'finalDevice=${rust_audio.audioSnapshot().deviceName} '
          'finalState=${rust_audio.audioSnapshot().state}',
        );
      } finally {
        if (!defaultRestored) {
          try {
            await _setDefault(tester, initialDefault.id);
          } catch (_) {
            // The outer command also verifies/restores the default.
          }
        }
        await rust_audio.audioStop();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 200));
        await library.dispose();
      }
    },
    skip: !enabled,
  );
}
