import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:personal_music_pc/audio_probe_page.dart';
import 'package:personal_music_pc/src/rust/api/audio.dart';
import 'package:personal_music_pc/src/rust/frb_generated.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await RustLib.init();
  });

  testWidgets('FRB bridge enumerates devices and renders the idle probe UI', (
    WidgetTester tester,
  ) async {
    final devices = await audioListDevices();
    expect(devices, isNotEmpty);
    expect(devices.where((device) => device.isDefault), isNotEmpty);
    for (final device in devices) {
      expect(device.name, isNotEmpty);
      expect(device.index, greaterThan(0));
    }

    expect(audioSnapshot().state, 'idle');
    await tester.pumpWidget(
      const MaterialApp(home: PcAudioProbePage(initialPaths: <String>[])),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('personal-music · PC 音频探针（S0-04）'), findsOneWidget);
    expect(find.text('加载并播放'), findsOneWidget);
    expect(find.textContaining('尚未选择文件'), findsOneWidget);
    expect(find.textContaining('空闲'), findsWidgets);
  });
}
