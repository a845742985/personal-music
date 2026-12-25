import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await RustLib.init();
  });

  testWidgets(
    'S1-01 real metadata scan, stable IDs, missing/reappear, root rules',
    (WidgetTester tester) async {
      final repo = _findRepoRoot();
      final fixtures = Directory(
        p.join(repo.path, 'native', 'rust_core', 'tests', 'fixtures'),
      );
      final temp = await _createTempDir('pm-s1-library-e2e-');
      final libraryDir = Directory(p.join(temp.path, 'library'));
      await libraryDir.create(recursive: true);
      final coverCache = Directory(p.join(temp.path, 'covers'));
      await coverCache.create(recursive: true);

      final mp3 = File(p.join(fixtures.path, 'tagged_cover.mp3'));
      final flac = File(p.join(fixtures.path, 'tagged_cover.flac'));
      final wav = File(p.join(fixtures.path, 'tagged_nocover.wav'));
      final copiedMp3 = p.join(libraryDir.path, '01 - Tagged Probe.mp3');
      final copiedFlac = p.join(libraryDir.path, '02 - 中文 封面.flac');
      final copiedWav = p.join(libraryDir.path, '03 - Tagged WAV.wav');
      mp3.copySync(copiedMp3);
      flac.copySync(copiedFlac);
      wav.copySync(copiedWav);
      File(p.join(libraryDir.path, 'corrupt.mp3'))
          .writeAsStringSync('not audio');
      File(p.join(libraryDir.path, 'notes.txt')).writeAsStringSync('ignored');
      await Directory(p.join(libraryDir.path, 'nested'))
          .create(recursive: true);

      final store = await LibraryStore.openInMemory(
        coverCacheDir: coverCache.path,
      );
      try {
        final root = await store.addRoot(libraryDir.path);
        expect(
          await store.listTracks(),
          isEmpty,
          reason: 'addRoot must not auto-scan',
        );

        final first = await store.rescanRoot(root.id, readAudioMetadataWithFrb);
        expect(first.added, 3);
        expect(
          first.errors,
          1,
          reason: 'corrupt.mp3 should be counted as a metadata error',
        );
        expect(first.unchanged, 0);
        final tracks = await store.listTracks();
        expect(tracks.length, 3);
        expect(tracks.map((track) => track.id).toSet().length, 3);
        expect(tracks.map((track) => track.fileName).toSet(), <String>{
          '01 - Tagged Probe.mp3',
          '02 - 中文 封面.flac',
          '03 - Tagged WAV.wav',
        });

        final mp3Track = tracks.firstWhere(
          (track) => track.fileName.endsWith('.mp3'),
        );
        final flacTrack = tracks.firstWhere(
          (track) => track.fileName.endsWith('.flac'),
        );
        final wavTrack = tracks.firstWhere(
          (track) => track.fileName.endsWith('.wav'),
        );
        expect(mp3Track.title, 'Tagged Probe Song');
        expect(mp3Track.artist, 'Probe Artist');
        expect(mp3Track.album, 'Probe Album');
        expect(mp3Track.albumArtist, 'Probe Album Artist');
        expect(mp3Track.genre, 'Test Genre');
        expect(mp3Track.year, 2024);
        expect(mp3Track.trackNumber, 3);
        expect(mp3Track.discNumber, 2);
        expect(mp3Track.sampleRate, 44100);
        expect(mp3Track.channels, 2);
        expect(mp3Track.durationMs, inInclusiveRange(1300, 1700));
        expect(mp3Track.coverRelPath, isNotNull);
        expect(mp3Track.coverMime, 'image/png');
        final mp3Cover = store.coverFilePath(mp3Track);
        expect(mp3Cover, isNotNull);
        expect(File(mp3Cover!).lengthSync(), greaterThan(0));

        expect(flacTrack.title, 'Tagged FLAC Song');
        expect(flacTrack.year, 2025);
        expect(flacTrack.trackNumber, 7);
        expect(flacTrack.discNumber, 1);
        expect(flacTrack.bitDepth, 16);
        expect(flacTrack.coverMime, 'image/jpeg');
        final flacCover = store.coverFilePath(flacTrack);
        expect(flacCover, isNotNull);
        expect(File(flacCover!).lengthSync(), greaterThan(0));
        expect(flacCover, isNot(mp3Cover));

        expect(wavTrack.title, 'Tagged WAV Song');
        expect(wavTrack.year, 2023);
        expect(wavTrack.channels, 1);
        expect(wavTrack.bitDepth, 16);
        expect(wavTrack.coverRelPath, isNull);
        expect(store.coverFilePath(wavTrack), isNull);
        expect(wavTrack.durationMs, 1500);

        final idsBefore = <String, String>{
          for (final track in tracks) track.fileName: track.id,
        };
        final second = await store.rescanRoot(
          root.id,
          readAudioMetadataWithFrb,
        );
        expect(second.added, 0);
        expect(second.updated, 0);
        expect(second.unchanged, 3);
        final tracksAfterRescan = await store.listTracks();
        for (final track in tracksAfterRescan) {
          expect(
            track.id,
            idsBefore[track.fileName],
            reason: 'stable id on rescan',
          );
          expect(track.isMissing, isFalse);
        }

        final wavId = wavTrack.id;
        File(copiedWav).deleteSync();
        final third = await store.rescanRoot(root.id, readAudioMetadataWithFrb);
        expect(third.missing, 1);
        final missingWav = await store.getTrack(wavId);
        expect(missingWav, isNotNull);
        expect(missingWav!.isMissing, isTrue);
        expect(missingWav.missingAt, isNotNull);
        expect(missingWav.id, wavId);
        expect(
          missingWav.title,
          'Tagged WAV Song',
          reason: 'metadata retained when missing',
        );
        expect(
          (await store.listTracks()).length,
          3,
          reason: 'missing row retained',
        );

        wav.copySync(copiedWav);
        final fourth = await store.rescanRoot(
          root.id,
          readAudioMetadataWithFrb,
        );
        expect(fourth.missing, 0);
        final restored = await store.getTrack(wavId);
        expect(restored, isNotNull);
        expect(restored!.isMissing, isFalse);
        expect(restored.id, wavId);
        expect(restored.title, 'Tagged WAV Song');

        await expectLater(
          () => store.addRoot(libraryDir.path),
          throwsA(isA<LibraryException>()),
        );
        await expectLater(
          () => store.addRoot(p.join(libraryDir.path, 'nested')),
          throwsA(isA<LibraryException>()),
        );
        await expectLater(
          () => store.addRoot(p.join(temp.path, 'does-not-exist')),
          throwsA(isA<LibraryException>()),
        );
        final roots = await store.listRoots();
        expect(roots.length, 1);
        expect(roots.single.lastScanAt, isNotNull);
        final runs = await store.listScanRuns();
        expect(runs.length, 4);
      } finally {
        await store.close();
        await temp.delete(recursive: true);
      }
    },
  );
}
