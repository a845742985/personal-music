import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/pc_metadata_reader.dart';
import 'package:personal_music_pc/src/rust/frb_generated.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final libraryRoot = Platform.environment['PM_BIG_LIBRARY_ROOT'];
  final enabled = libraryRoot != null && libraryRoot.trim().isNotEmpty;

  setUpAll(() async {
    await RustLib.init();
  });

  testWidgets(
    'S1-01 big real-audio library scan: 120 files, stable ids, missing/reappear',
    (WidgetTester tester) async {
      final rootPath = p.normalize(p.absolute(libraryRoot!));
      final base = Directory(p.join(Directory.current.path, 'build', 'pm-test-tmp'));
      await base.create(recursive: true);
      final temp = await base.createTemp('pm-s1-big-scan-');
      final coverCache = Directory(p.join(temp.path, 'covers'));
      await coverCache.create(recursive: true);
      final store = await LibraryStore.openInMemory(coverCacheDir: coverCache.path);
      try {
        final root = await store.addRoot(rootPath);
        final first = await store.rescanRoot(root.id, readAudioMetadataWithFrb);
        final tracks = await store.listTracks();
        final covers = tracks
            .where((track) => track.coverRelPath != null)
            .length;
        final ids = <String, String>{
          for (final track in tracks) track.fileName: track.id,
        };
        final sample = tracks.take(3).map((track) {
          return '${track.fileName} | title=${track.title} | artist=${track.artist} | '
              'album=${track.album} | year=${track.year} | track=${track.trackNumber} | '
              'durationMs=${track.durationMs} | cover=${track.coverMime}';
        }).toList();
        // ignore: avoid_print
        print('BIGSCAN first added=${first.added} updated=${first.updated} '
            'unchanged=${first.unchanged} missing=${first.missing} errors=${first.errors} '
            'tracks=${tracks.length} covers=$covers');
        for (final line in sample) {
          // ignore: avoid_print
          print('BIGSCAN sample $line');
        }
        expect(first.added, 120);
        expect(first.errors, 1, reason: 'corrupt.mp3');
        expect(tracks.length, 120);
        expect(ids.length, 120);
        expect(covers, 80, reason: '40 MP3 + 40 FLAC embedded covers');
        expect(tracks.where((track) => track.isMissing), isEmpty);
        expect(
          tracks.any((track) => track.fileName.toLowerCase().endsWith('.mp3')),
          isTrue,
        );
        expect(
          tracks.any((track) => track.fileName.toLowerCase().endsWith('.flac')),
          isTrue,
        );
        expect(
          tracks.any((track) => track.fileName.toLowerCase().endsWith('.wav')),
          isTrue,
        );
        expect(
          tracks.any((track) => track.fileName.toLowerCase().endsWith('.ogg')),
          isFalse,
        );

        final second = await store.rescanRoot(root.id, readAudioMetadataWithFrb);
        final tracksAfter = await store.listTracks();
        // ignore: avoid_print
        print('BIGSCAN second added=${second.added} updated=${second.updated} '
            'unchanged=${second.unchanged} missing=${second.missing} errors=${second.errors}');
        expect(second.added, 0);
        expect(second.updated, 0);
        expect(second.unchanged, 120);
        expect(second.missing, 0);
        expect(second.errors, 1);
        for (final track in tracksAfter) {
          expect(track.id, ids[track.fileName], reason: 'stable id for ${track.fileName}');
        }

        final victim = tracksAfter.firstWhere((track) => track.title == '曲目 1');
        final victimFile = File(p.join(rootPath, victim.relativePath));
        final hiddenFile = File('${victimFile.path}.hidden');
        victimFile.renameSync(hiddenFile.path);
        final third = await store.rescanRoot(root.id, readAudioMetadataWithFrb);
        final missingRow = await store.getTrack(victim.id);
        // ignore: avoid_print
        print('BIGSCAN missing added=${third.added} updated=${third.updated} '
            'unchanged=${third.unchanged} missing=${third.missing} errors=${third.errors}');
        expect(third.missing, 1);
        expect(missingRow, isNotNull);
        expect(missingRow!.isMissing, isTrue);
        expect(missingRow.missingAt, isNotNull);
        expect(missingRow.id, victim.id);
        expect(missingRow.title, victim.title);
        expect((await store.listTracks()).length, 120);

        hiddenFile.renameSync(victimFile.path);
        final fourth = await store.rescanRoot(root.id, readAudioMetadataWithFrb);
        final restored = await store.getTrack(victim.id);
        // ignore: avoid_print
        print('BIGSCAN restored added=${fourth.added} updated=${fourth.updated} '
            'unchanged=${fourth.unchanged} missing=${fourth.missing} errors=${fourth.errors}');
        expect(fourth.missing, 0);
        expect(restored, isNotNull);
        expect(restored!.isMissing, isFalse);
        expect(restored.id, victim.id);
        expect(restored.title, victim.title);
        await expectLater(
          () => store.addRoot(p.join(rootPath, 'Album A')),
          throwsA(isA<LibraryException>()),
        );
        final runs = await store.listScanRuns();
        // ignore: avoid_print
        print('BIGSCAN done runs=${runs.length} uniqueIds=${ids.values.toSet().length} '
            'victimId=${victim.id}');
      } finally {
        await store.close();
        await temp.delete(recursive: true);
      }
    },
    skip: !enabled,
  );
}
