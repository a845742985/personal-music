import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/library_page.dart';
import 'package:personal_music_pc/pc_metadata_reader.dart';
import 'package:personal_music_pc/src/rust/frb_generated.dart';

Directory _findRepoRoot() {
  var dir = Directory.current;
  for (var i = 0; i < 10; i++) {
    if (Directory(p.join(dir.path, 'native', 'rust_core', 'tests', 'fixtures'))
        .existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError('repo root with native/rust_core/tests/fixtures not found');
}

Future<Directory> _createTempDir(String prefix) async {
  // The Flutter Windows test runner can only write inside the project in some
  // sandboxed shells; keep test fixtures under build/ and clean them up.
  final base = Directory(
    p.join(Directory.current.path, 'build', 'pm-test-tmp'),
  );
  await base.create(recursive: true);
  return base.createTemp(prefix);
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 20),
  String? reason,
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (condition()) return;
  }
  fail('Timed out waiting${reason == null ? '' : ': $reason'}');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await RustLib.init();
  });

  testWidgets(
    'S1-01 library UI lists scanned tracks and rescans with missing state',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _findRepoRoot();
      final fixtures = Directory(
        p.join(repo.path, 'native', 'rust_core', 'tests', 'fixtures'),
      );
      final temp = await _createTempDir('pm-s1-library-ui-');
      final libraryDir = Directory(p.join(temp.path, 'library'));
      await libraryDir.create(recursive: true);
      final coverCache = Directory(p.join(temp.path, 'covers'));
      await coverCache.create(recursive: true);
      File(p.join(fixtures.path, 'tagged_cover.mp3'))
          .copySync(p.join(libraryDir.path, '01 - Tagged Probe.mp3'));
      File(p.join(fixtures.path, 'tagged_cover.flac'))
          .copySync(p.join(libraryDir.path, '02 - Tagged FLAC.flac'));
      final wavPath = p.join(libraryDir.path, '03 - Tagged WAV.wav');
      File(p.join(fixtures.path, 'tagged_nocover.wav')).copySync(wavPath);

      final store = await LibraryStore.openInMemory(
        coverCacheDir: coverCache.path,
      );
      try {
        final root = await store.addRoot(libraryDir.path);
        final first = await store.rescanRoot(root.id, readAudioMetadataWithFrb);
        expect(first.added, 3);

        await tester.pumpWidget(
          MaterialApp(
            home: LibraryPage(
              storeFactory: () async => store,
              metadataReader: readAudioMetadataWithFrb,
            ),
          ),
        );
        await _pumpUntil(
          tester,
          () => find.textContaining('曲目 3（缺失 0）').evaluate().isNotEmpty,
          reason: 'initial library load',
        );
        expect(find.textContaining(libraryDir.path), findsWidgets);
        expect(find.text('Tagged Probe Song'), findsOneWidget);
        expect(find.text('Tagged FLAC Song'), findsOneWidget);
        expect(find.text('Tagged WAV Song'), findsOneWidget);
        expect(
          find.byType(Image),
          findsNWidgets(2),
          reason: 'two embedded covers',
        );
        expect(find.textContaining('音频探针'), findsOneWidget);

        File(wavPath).deleteSync();
        await tester.tap(find.widgetWithText(OutlinedButton, '重新扫描全部'));
        await tester.pump();
        await _pumpUntil(
          tester,
          () => find.textContaining('本次扫描：').evaluate().isNotEmpty,
          reason: 'manual rescan summary',
        );
        await _pumpUntil(
          tester,
          () => find.textContaining('曲目 3（缺失 1）').evaluate().isNotEmpty,
          reason: 'missing count after rescan',
        );
        expect(find.text('Tagged WAV Song'), findsOneWidget);
        expect(find.textContaining('· 文件缺失'), findsOneWidget);
        expect(
          find.textContaining('本次扫描：新增 0 / 更新 0 / 未变 2 / 缺失 1'),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        await store.close();
        await temp.delete(recursive: true);
      }
    },
  );
}
