import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:personal_music_pc/library_page.dart';
import 'package:personal_music_pc/src/rust/frb_generated.dart';

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (condition()) return;
  }
  fail('Timed out waiting for the default LibraryPage');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final enabled = (Platform.environment['PM_PC_DATA_DIR'] ?? '')
      .trim()
      .isNotEmpty;

  setUpAll(() async {
    await RustLib.init();
  });

  testWidgets(
    'default LibraryPage opens the app-data sqlite library and shows empty state',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: LibraryPage()));
      await _pumpUntil(
        tester,
        () => find.textContaining('尚未添加音乐文件夹').evaluate().isNotEmpty,
      );
      expect(find.textContaining('曲目 0（缺失 0）'), findsOneWidget);
      expect(find.textContaining('添加音乐文件夹'), findsWidgets);
      expect(find.textContaining('重新扫描全部'), findsOneWidget);
    },
    skip: !enabled,
  );
}
