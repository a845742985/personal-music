import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/home_shell.dart';
import 'package:personal_music_pc/library_prefs.dart';
import 'package:personal_music_pc/pc_metadata_reader.dart';
import 'package:personal_music_pc/src/rust/api/audio.dart' as rust_audio;
import 'package:personal_music_pc/src/rust/frb_generated.dart';

import 'support/s1_02_fixture.dart';

Directory _findRepoRoot() {
  var dir = Directory.current;
  for (var i = 0; i < 12; i++) {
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
  final base = Directory(
    p.join(Directory.current.path, 'build', 'pm-test-tmp'),
  );
  await base.create(recursive: true);
  return base.createTemp(prefix);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await RustLib.init();
  });

  testWidgets(
    'S1-03 row playback builds a queue and makes the current track real',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _findRepoRoot();
      final fixtures = Directory(
        p.join(repo.path, 'native', 'rust_core', 'tests', 'fixtures'),
      );
      final temp = await _createTempDir('pm-s1-02-playback-');
      final libraryDir = Directory(p.join(temp.path, 'library'));
      await libraryDir.create(recursive: true);
      File(p.join(fixtures.path, 'tagged_cover.mp3'))
          .copySync(p.join(libraryDir.path, '01 - Tagged Probe.mp3'));
      File(p.join(fixtures.path, 'tagged_cover.flac'))
          .copySync(p.join(libraryDir.path, '02 - Tagged FLAC.flac'));
      File(p.join(fixtures.path, 'tagged_nocover.wav'))
          .copySync(p.join(libraryDir.path, '03 - Tagged WAV.wav'));
      final covers = Directory(p.join(temp.path, 'covers'));
      await covers.create(recursive: true);
      final prefs = LibraryPrefsStore(File(p.join(temp.path, 'view.json')));
      final store = await LibraryStore.openInMemory(coverCacheDir: covers.path);
      try {
        final root = await store.addRoot(libraryDir.path);
        final summary = await store.rescanRoot(
          root.id,
          readAudioMetadataWithFrb,
        );
        expect(summary.added, 3);
        await tester.pumpWidget(
          MaterialApp(
            home: HomeShell(
              storeFactory: () async => store,
              prefsStore: prefs,
              pageSize: 50,
            ),
          ),
        );
        await pumpUntil(
          tester,
          () => find.textContaining('3 首 · 按自定义顺序').evaluate().isNotEmpty,
          reason: 'initial 3-track library',
        );
        expect(find.text('Tagged Probe Song'), findsOneWidget);
        expect(find.text('Tagged FLAC Song'), findsOneWidget);
        expect(find.text('Tagged WAV Song'), findsOneWidget);

        await tester.tap(find.text('Tagged Probe Song'));
        await pumpUntil(
          tester,
          () => find
              .textContaining('正在播放：Tagged Probe Song · Probe Artist')
              .evaluate()
              .isNotEmpty,
          timeout: const Duration(seconds: 15),
          reason: 'real row playback becomes current track',
        );
        // The row with the current track and the sticky bar both reflect playback.
        expect(find.text('正在播放'), findsOneWidget);
        expect(find.text('定位当前'), findsOneWidget);
        expect(
          tester
              .widget<OutlinedButton>(find.byKey(const Key('locate-current')))
              .onPressed,
          isNotNull,
        );

        // The three tagged fixtures are only 1–2 seconds long, so the queue can
        // advance naturally while the test pumps. Assert the durable queue state
        // and real-engine state rather than a transient current title.
        expect(find.text('正在播放'), findsOneWidget);
        // The controller writes the queue asynchronously; wait for the durable
        // snapshot instead of racing the save.
        PlaybackStateRecord? saved;
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (DateTime.now().isBefore(deadline)) {
          final state = await store.loadPlaybackState();
          if (state.queueTrackIds.length == 3) {
            saved = state;
            break;
          }
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(saved, isNotNull, reason: 'queue snapshot persisted');
        expect(saved!.queueTrackIds.length, 3);
        expect(saved.currentIndex, inInclusiveRange(0, 2));
      } finally {
        await rust_audio.audioStop();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await store.close();
        if (temp.existsSync()) {
          await temp.delete(recursive: true);
        }
      }
    },
  );
}
