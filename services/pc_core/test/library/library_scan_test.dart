import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import '../support/sqlite_test_setup.dart';
import 'library_test_utils.dart';

void main() {
  configureSqliteForTests();

  test('scans supported files recursively in deterministic order', () async {
    final f = await createLibraryFixture();
    await f.writeAudio('b.mp3', length: 10, seed: 1);
    await f.writeAudio('a.flac', length: 11, seed: 2);
    await f.writeAudio('nested/c.WAV', length: 12, seed: 3);
    await f.writeAudio('nested/a.mp3', length: 13, seed: 4);
    await f.writeAudio('d.APE', length: 14, seed: 5);
    await f.writeAudio('nested/e.opus', length: 15, seed: 6);
    await f.writeAudio('ignored.txt', length: 5);
    // .ogg stays outside the allowlist: the sidecar only decodes Ogg Opus,
    // so a generic .ogg could be Ogg Vorbis and unplayable after ingestion.
    await f.writeAudio('ignored.ogg', length: 5);
    await f.writeAudio('nested/ignored.jpg', length: 5);

    final root = await f.addRoot();
    final fake = FakeMetadataReader(f.rootDir);
    final absolutePaths = <String>[];
    Future<AudioMetadata> reader(
      String absolutePath, {
      required bool includeCover,
    }) {
      absolutePaths.add(absolutePath);
      return fake.call(absolutePath, includeCover: includeCover);
    }

    final summary = await f.store.rescanRoot(root.id, reader);
    expect(summary.added, 6);
    expect(summary.updated, 0);
    expect(summary.unchanged, 0);
    expect(summary.missing, 0);
    expect(summary.errors, 0);
    expect(summary.errorText, isNull);
    expect(summary.rootId, root.id);
    expect(summary.id, matches(uuidV4Pattern));

    expect(fake.calls, <String>[
      'a.flac',
      'b.mp3',
      'd.APE',
      'nested/a.mp3',
      'nested/c.WAV',
      'nested/e.opus',
    ]);
    expect(fake.includeCoverFlags, everyElement(isTrue));
    expect(absolutePaths, hasLength(6));
    expect(absolutePaths.every((path) => p.isAbsolute(path)), isTrue);
    expect(absolutePaths.every((path) => File(path).existsSync()), isTrue);

    final tracks = await f.store.listTracks();
    expect(tracks.map((track) => track.relativePath).toList(), <String>[
      'a.flac',
      'b.mp3',
      'd.APE',
      'nested/a.mp3',
      'nested/c.WAV',
      'nested/e.opus',
    ]);
    expect(tracks.map((track) => track.fileName).toList(), <String>[
      'a.flac',
      'b.mp3',
      'd.APE',
      'a.mp3',
      'c.WAV',
      'e.opus',
    ]);
    expect(tracks.every((track) => uuidV4Pattern.hasMatch(track.id)), isTrue);
    expect(tracks.map((track) => track.rootId).toSet(), <String>{root.id});
    expect((await f.store.listRoots()).single.lastScanAt, isNotNull);
  });

  test(
    'scans .ape/.opus (case-insensitive) and keeps .ogg/.oga ignored',
    () async {
      final f = await createLibraryFixture();
      await f.writeAudio('a.ape', length: 10, seed: 1);
      await f.writeAudio('b.APE', length: 11, seed: 2);
      await f.writeAudio('c.opus', length: 12, seed: 3);
      await f.writeAudio('d.OPUS', length: 13, seed: 4);
      await f.writeAudio('e.mp3', length: 14, seed: 5);
      await f.writeAudio('ignored.ogg', length: 15, seed: 6);
      await f.writeAudio('ignored.oga', length: 16, seed: 7);
      await f.writeAudio('ignored.ogg.bak', length: 17, seed: 8);
      await f.writeAudio('nested/ignored.ogg', length: 18, seed: 9);

      final root = await f.addRoot();
      final fake = FakeMetadataReader(f.rootDir);
      final summary = await f.store.rescanRoot(root.id, fake.call);
      expect(summary.added, 5);
      expect(summary.errors, 0);
      expect(fake.calls, <String>[
        'a.ape',
        'b.APE',
        'c.opus',
        'd.OPUS',
        'e.mp3',
      ]);
      final tracks = await f.store.listTracks();
      expect(tracks.map((track) => track.relativePath).toList(), <String>[
        'a.ape',
        'b.APE',
        'c.opus',
        'd.OPUS',
        'e.mp3',
      ]);
      expect(
        tracks.where((track) => track.relativePath.endsWith('.ogg')),
        isEmpty,
        reason: '.ogg is intentionally not scanned',
      );
    },
  );

  test(
    'maps metadata, trims the title, and falls back to the file stem',
    () async {
      final f = await createLibraryFixture();
      await f.writeAudio('dir/Artist - Song.mp3', length: 20, seed: 5);
      await f.writeAudio('blank-title.wav', length: 21, seed: 6);
      await f.writeAudio('spaced-title.flac', length: 22, seed: 7);
      final root = await f.addRoot();
      final reader = FakeMetadataReader(
        f.rootDir,
        metadata: <String, AudioMetadata>{
          'dir/Artist - Song.mp3': const AudioMetadata(
            title: '  Real Title  ',
            artist: 'Artist',
            album: 'Album',
            albumArtist: 'Album Artist',
            genre: 'Rock',
            year: 2024,
            trackNumber: 3,
            discNumber: 2,
            durationMs: 123456,
            sampleRate: 44100,
            channels: 2,
            bitDepth: 16,
          ),
          'blank-title.wav': const AudioMetadata(
            title: '   ',
            artist: 'Only Artist',
          ),
          'spaced-title.flac': const AudioMetadata(title: 'Spaced'),
        },
      );

      final summary = await f.store.rescanRoot(root.id, reader.call);
      expect(summary.added, 3);

      final tracks = <String, LibraryTrack>{
        for (final track in await f.store.listTracks())
          track.relativePath: track,
      };
      final full = tracks['dir/Artist - Song.mp3']!;
      expect(full.title, 'Real Title');
      expect(full.artist, 'Artist');
      expect(full.album, 'Album');
      expect(full.albumArtist, 'Album Artist');
      expect(full.genre, 'Rock');
      expect(full.year, 2024);
      expect(full.trackNumber, 3);
      expect(full.discNumber, 2);
      expect(full.durationMs, 123456);
      expect(full.sampleRate, 44100);
      expect(full.channels, 2);
      expect(full.bitDepth, 16);
      expect(full.fileName, 'Artist - Song.mp3');
      expect(full.fileSize, 20);
      expect(full.fileMtimeNs, greaterThan(0));
      expect(full.fileMtimeNs % 1000, 0);
      expect(full.rootId, root.id);
      expect(full.relativePath, 'dir/Artist - Song.mp3');
      expect(full.isMissing, isFalse);
      expect(full.missingAt, isNull);
      expect(full.coverRelPath, isNull);
      expect(full.coverMime, isNull);
      expect(full.coverSha256, isNull);
      expect(full.addedAt, full.updatedAt);
      expect(full.updatedAt, full.lastSeenAt);
      expect(full.addedAt.isUtc, isTrue);

      expect(tracks['blank-title.wav']!.title, 'blank-title');
      expect(tracks['blank-title.wav']!.artist, 'Only Artist');
      expect(tracks['spaced-title.flac']!.title, 'Spaced');
    },
  );

  test(
    'scans 120+ files and keeps IDs stable when unchanged files skip',
    () async {
      final f = await createLibraryFixture();
      const total = 120;
      const extensions = <String>['.mp3', '.flac', '.wav', '.MP3'];
      final metadata = <String, AudioMetadata>{};
      for (var i = 0; i < total; i++) {
        final relative =
            'disc_${i % 5}/track_${i.toString().padLeft(3, '0')}${extensions[i % extensions.length]}';
        await f.writeAudio(relative, length: 8 + (i % 7), seed: i);
        metadata[relative] = AudioMetadata(
          title: 'Track $i',
          artist: 'Artist ${i % 3}',
          album: 'Album ${i % 2}',
          durationMs: 1000 + i,
        );
      }
      await f.writeAudio('notes.txt', length: 4);
      await f.writeAudio('cover.jpg', length: 4);
      final root = await f.addRoot();
      final reader = FakeMetadataReader(f.rootDir, metadata: metadata);

      final first = await f.store.rescanRoot(root.id, reader.call);
      expect(first.added, total);
      expect(first.updated, 0);
      expect(first.unchanged, 0);
      expect(first.missing, 0);
      expect(first.errors, 0);
      expect(reader.callCount, total);
      expect(reader.includeCoverFlags, everyElement(isTrue));

      final firstTracks = await f.store.listTracks();
      expect(firstTracks, hasLength(total));
      expect(firstTracks.map((track) => track.id).toSet(), hasLength(total));
      expect(
        firstTracks.every((track) => uuidV4Pattern.hasMatch(track.id)),
        isTrue,
      );
      final expectedOrder = metadata.keys.toList()..sort();
      expect(
        firstTracks.map((track) => track.relativePath).toList(),
        expectedOrder,
      );
      final idsByPath = <String, String>{
        for (final track in firstTracks) track.relativePath: track.id,
      };

      final second = await f.store.rescanRoot(root.id, reader.call);
      expect(second.added, 0);
      expect(second.updated, 0);
      expect(second.unchanged, total);
      expect(second.missing, 0);
      expect(second.errors, 0);
      expect(reader.callCount, total, reason: 'unchanged files skip metadata');

      final secondTracks = await f.store.listTracks();
      expect(secondTracks, hasLength(total));
      expect(<String, String>{
        for (final track in secondTracks) track.relativePath: track.id,
      }, idsByPath);
      final runs = await f.store.listScanRuns();
      expect(runs, hasLength(2));
      expect(runs.first.id, second.id);
      expect(runs.last.id, first.id);
    },
  );

  test('changed files update metadata while preserving the track ID', () async {
    final f = await createLibraryFixture();
    await f.writeAudio('song.mp3', length: 20, seed: 1);
    final root = await f.addRoot();
    final reader = FakeMetadataReader(
      f.rootDir,
      metadata: <String, AudioMetadata>{
        'song.mp3': const AudioMetadata(
          title: 'Old',
          artist: 'Old Artist',
          durationMs: 100,
        ),
      },
    );
    final first = await f.store.rescanRoot(root.id, reader.call);
    expect(first.added, 1);
    final oldTrack = (await f.store.listTracks()).single;
    expect(uuidV4Pattern.hasMatch(oldTrack.id), isTrue);

    await f.writeAudio('song.mp3', length: 25, seed: 2);
    reader.metadata['song.mp3'] = const AudioMetadata(
      title: 'New',
      artist: 'New Artist',
      album: 'New Album',
      year: 2025,
      durationMs: 200,
      sampleRate: 48000,
      channels: 2,
      bitDepth: 24,
    );
    final second = await f.store.rescanRoot(root.id, reader.call);
    expect(second.added, 0);
    expect(second.updated, 1);
    expect(second.unchanged, 0);
    expect(second.missing, 0);
    expect(second.errors, 0);
    expect(reader.callCount, 2);

    final updated = (await f.store.getTrack(oldTrack.id))!;
    expect(updated.id, oldTrack.id);
    expect(updated.relativePath, 'song.mp3');
    expect(updated.title, 'New');
    expect(updated.artist, 'New Artist');
    expect(updated.album, 'New Album');
    expect(updated.year, 2025);
    expect(updated.durationMs, 200);
    expect(updated.sampleRate, 48000);
    expect(updated.channels, 2);
    expect(updated.bitDepth, 24);
    expect(updated.fileSize, 25);
    expect(updated.fileSize, isNot(oldTrack.fileSize));
    expect(updated.addedAt, oldTrack.addedAt);
    expect(updated.updatedAt.isBefore(oldTrack.updatedAt), isFalse);

    expect(
      await f.store.getTrack('00000000-0000-4000-8000-000000000000'),
      isNull,
    );
  });

  test(
    'missing files keep identity and metadata; reappearing files restore',
    () async {
      final f = await createLibraryFixture();
      final aFile = await f.writeAudio('a.mp3', length: 20, seed: 1);
      await f.writeAudio('b.mp3', length: 21, seed: 2);
      final root = await f.addRoot();
      final reader = FakeMetadataReader(
        f.rootDir,
        metadata: <String, AudioMetadata>{
          'a.mp3': const AudioMetadata(
            title: 'Song A',
            artist: 'Artist A',
            album: 'Album A',
            durationMs: 111,
          ),
          'b.mp3': const AudioMetadata(title: 'Song B'),
        },
      );
      final first = await f.store.rescanRoot(root.id, reader.call);
      expect(first.added, 2);
      final before = <String, LibraryTrack>{
        for (final track in await f.store.listTracks())
          track.relativePath: track,
      };
      final aBefore = before['a.mp3']!;
      final bBefore = before['b.mp3']!;
      expect(aBefore.isMissing, isFalse);
      expect(aBefore.missingAt, isNull);

      await aFile.delete();
      final second = await f.store.rescanRoot(root.id, reader.call);
      expect(second.added, 0);
      expect(second.updated, 0);
      expect(second.unchanged, 1);
      expect(second.missing, 1);
      expect(second.errors, 0);
      expect(reader.callCount, 2);

      final aMissing = (await f.store.getTrack(aBefore.id))!;
      final bSeen = (await f.store.getTrack(bBefore.id))!;
      expect(aMissing.id, aBefore.id);
      expect(aMissing.isMissing, isTrue);
      expect(aMissing.missingAt, isNotNull);
      expect(aMissing.title, 'Song A');
      expect(aMissing.artist, 'Artist A');
      expect(aMissing.album, 'Album A');
      expect(aMissing.durationMs, 111);
      expect(aMissing.relativePath, 'a.mp3');
      expect(aMissing.fileSize, aBefore.fileSize);
      expect(aMissing.addedAt, aBefore.addedAt);
      expect(bSeen.isMissing, isFalse);
      expect(bSeen.lastSeenAt.isBefore(bBefore.lastSeenAt), isFalse);
      expect(await f.store.listTracks(), hasLength(2));

      final third = await f.store.rescanRoot(root.id, reader.call);
      expect(third.missing, 1);
      expect(third.unchanged, 1);
      expect(reader.callCount, 2);
      final aStillMissing = (await f.store.getTrack(aBefore.id))!;
      expect(aStillMissing.missingAt, aMissing.missingAt);

      await f.writeAudio('a.mp3', length: 28, seed: 5);
      reader.metadata['a.mp3'] = const AudioMetadata(
        title: 'Song A Reborn',
        artist: 'Artist A2',
        durationMs: 222,
      );
      final fourth = await f.store.rescanRoot(root.id, reader.call);
      expect(fourth.added, 0);
      expect(fourth.updated, 1);
      expect(fourth.unchanged, 1);
      expect(fourth.missing, 0);
      expect(fourth.errors, 0);
      expect(reader.callCount, 3);
      expect(reader.calls.last, 'a.mp3');

      final aBack = (await f.store.getTrack(aBefore.id))!;
      expect(aBack.id, aBefore.id);
      expect(aBack.isMissing, isFalse);
      expect(aBack.missingAt, isNull);
      expect(aBack.title, 'Song A Reborn');
      expect(aBack.artist, 'Artist A2');
      expect(aBack.fileSize, 28);
      expect(await f.store.listTracks(), hasLength(2));
      expect((await f.store.getTrack(bBefore.id))!.isMissing, isFalse);
    },
  );

  test(
    'reader failures are counted, skipped for new files, and retried',
    () async {
      final f = await createLibraryFixture();
      await f.writeAudio('good.mp3', length: 10);
      await f.writeAudio('bad.mp3', length: 11);
      final root = await f.addRoot();
      final reader = FakeMetadataReader(
        f.rootDir,
        failing: <String>{'bad.mp3'},
        failureMessage: 'cannot parse tags',
      );

      final first = await f.store.rescanRoot(root.id, reader.call);
      expect(first.added, 1);
      expect(first.updated, 0);
      expect(first.unchanged, 0);
      expect(first.missing, 0);
      expect(first.errors, 1);
      expect(first.errorText, contains('bad.mp3'));
      expect(first.errorText, contains('cannot parse tags'));
      final tracksAfterFailure = await f.store.listTracks();
      expect(tracksAfterFailure, hasLength(1));
      expect(tracksAfterFailure.single.relativePath, 'good.mp3');
      final runs = await f.store.listScanRuns();
      expect(runs, hasLength(1));
      expect(runs.single.errors, 1);
      expect(runs.single.errorText, first.errorText);

      reader.failing.clear();
      final second = await f.store.rescanRoot(root.id, reader.call);
      expect(second.added, 1);
      expect(second.updated, 0);
      expect(second.unchanged, 1);
      expect(second.errors, 0);
      expect(second.errorText, isNull);
      expect(await f.store.listTracks(), hasLength(2));
      expect(reader.calls.where((relative) => relative == 'bad.mp3').length, 2);
    },
  );

  test(
    'a changed file whose reader fails keeps the old row and retries',
    () async {
      final f = await createLibraryFixture();
      await f.writeAudio('song.mp3', length: 10, seed: 1);
      final root = await f.addRoot();
      final reader = FakeMetadataReader(
        f.rootDir,
        metadata: <String, AudioMetadata>{
          'song.mp3': const AudioMetadata(
            title: 'Original',
            artist: 'Original Artist',
          ),
        },
      );
      final first = await f.store.rescanRoot(root.id, reader.call);
      expect(first.added, 1);
      final oldTrack = (await f.store.listTracks()).single;

      await f.writeAudio('song.mp3', length: 15, seed: 2);
      reader.metadata['song.mp3'] = const AudioMetadata(title: 'New');
      reader.failing.add('song.mp3');
      final failed = await f.store.rescanRoot(root.id, reader.call);
      expect(failed.added, 0);
      expect(failed.updated, 0);
      expect(failed.unchanged, 0);
      expect(failed.missing, 0);
      expect(failed.errors, 1);
      expect(failed.errorText, contains('song.mp3'));

      final kept = (await f.store.getTrack(oldTrack.id))!;
      expect(kept.title, 'Original');
      expect(kept.artist, 'Original Artist');
      expect(kept.fileSize, oldTrack.fileSize);
      expect(kept.fileMtimeNs, oldTrack.fileMtimeNs);
      expect(kept.isMissing, isFalse);

      reader.failing.clear();
      final retried = await f.store.rescanRoot(root.id, reader.call);
      expect(retried.added, 0);
      expect(retried.updated, 1);
      expect(retried.unchanged, 0);
      expect(retried.missing, 0);
      expect(retried.errors, 0);
      final fixed = (await f.store.getTrack(oldTrack.id))!;
      expect(fixed.id, oldTrack.id);
      expect(fixed.title, 'New');
      expect(fixed.fileSize, 15);
    },
  );

  test(
    'scan error text is bounded while the error count stays exact',
    () async {
      final f = await createLibraryFixture();
      final failing = <String>{};
      for (var i = 0; i < 12; i++) {
        final relative = 'bad_$i.mp3';
        await f.writeAudio(relative, length: 5 + i);
        failing.add(relative);
      }
      final root = await f.addRoot();
      final reader = FakeMetadataReader(
        f.rootDir,
        failing: failing,
        failureMessage: List.filled(500, 'x').join(),
      );

      final summary = await f.store.rescanRoot(root.id, reader.call);
      expect(summary.added, 0);
      expect(summary.errors, 12);
      expect(summary.errorText, isNotNull);
      expect(summary.errorText!.length, maxScanErrorTextLength);
      expect(await f.store.listTracks(), isEmpty);
      final stored = (await f.store.listScanRuns()).single;
      expect(stored.errors, 12);
      expect(stored.errorText, isNotNull);
      expect(stored.errorText!.length, maxScanErrorTextLength);
    },
  );

  test('scan history is stored and listed newest first', () async {
    final f = await createLibraryFixture();
    await f.writeAudio('song.mp3', length: 12);
    final root = await f.addRoot();
    final reader = FakeMetadataReader(f.rootDir);

    final first = await f.store.rescanRoot(root.id, reader.call);
    final second = await f.store.rescanRoot(root.id, reader.call);
    final third = await f.store.rescanRoot(root.id, reader.call);
    final runs = await f.store.listScanRuns();

    expect(runs, hasLength(3));
    expect(runs.map((run) => run.id).toList(), <String>[
      third.id,
      second.id,
      first.id,
    ]);
    expect(runs.first.added, 0);
    expect(runs.first.unchanged, 1);
    expect(runs.first.errors, 0);
    expect(runs.last.added, 1);
    expect(runs.last.unchanged, 0);
    for (final run in runs) {
      expect(run.rootId, root.id);
      expect(run.startedAt.isUtc, isTrue);
      expect(run.finishedAt.isUtc, isTrue);
      expect(run.finishedAt.isBefore(run.startedAt), isFalse);
    }
  });

  test(
    'rescanAll scans every root in path order and skips unchanged',
    () async {
      final f = await createLibraryFixture();
      final calls = <String>[];
      Future<AudioMetadata> reader(
        String absolutePath, {
        required bool includeCover,
      }) async {
        calls.add(p.basename(absolutePath));
        return AudioMetadata(title: p.basenameWithoutExtension(absolutePath));
      }

      expect(await f.store.rescanAll(reader), isEmpty);
      await f.writeAudio('a.mp3', length: 10);
      await f.writeAudio('b.wav', length: 11, root: f.secondRootDir);
      final firstRoot = await f.addRoot();
      final secondRoot = await f.addSecondRoot();

      final summaries = await f.store.rescanAll(reader);
      expect(summaries, hasLength(2));
      expect(summaries.map((summary) => summary.rootId).toList(), <String>[
        firstRoot.id,
        secondRoot.id,
      ]);
      expect(summaries.map((summary) => summary.added).toList(), <int>[1, 1]);
      expect(calls, <String>['a.mp3', 'b.wav']);
      expect(await f.store.listTracks(), hasLength(2));
      expect(await f.store.listScanRuns(), hasLength(2));

      final again = await f.store.rescanAll(reader);
      expect(again, hasLength(2));
      expect(again.map((summary) => summary.unchanged).toList(), <int>[1, 1]);
      expect(calls, <String>['a.mp3', 'b.wav']);
    },
  );

  test('on-disk databases survive close and reopen with stable IDs', () async {
    final tempDir = Directory.systemTemp.createTempSync('pc_core_library_db_');
    addTearDown(() async {
      try {
        await tempDir.delete(recursive: true);
      } on FileSystemException {
        // Best-effort cleanup.
      }
    });
    final rootDir = Directory(p.join(tempDir.path, 'music'))
      ..createSync(recursive: true);
    final coverDir = p.join(tempDir.path, 'covers');
    final databasePath = p.join(tempDir.path, 'library.sqlite');
    final song = File(p.join(rootDir.path, 'song.mp3'));
    await song.parent.create(recursive: true);
    await song.writeAsBytes(testBytes(20), flush: true);

    late String rootId;
    late LibraryTrack firstTrack;
    final firstStore = await LibraryStore.open(
      databasePath: databasePath,
      coverCacheDir: coverDir,
    );
    try {
      rootId = (await firstStore.addRoot(rootDir.path)).id;
      final reader = FakeMetadataReader(
        rootDir,
        metadata: <String, AudioMetadata>{
          'song.mp3': const AudioMetadata(
            title: 'Persisted',
            artist: 'Artist',
            album: 'Album',
          ),
        },
      );
      final summary = await firstStore.rescanRoot(rootId, reader.call);
      expect(summary.added, 1);
      firstTrack = (await firstStore.listTracks()).single;
    } finally {
      await firstStore.close();
    }

    final secondStore = await LibraryStore.open(
      databasePath: databasePath,
      coverCacheDir: coverDir,
    );
    try {
      final roots = await secondStore.listRoots();
      expect(roots.single.id, rootId);
      expect(roots.single.lastScanAt, isNotNull);
      final tracks = await secondStore.listTracks();
      expect(tracks.single.id, firstTrack.id);
      expect(tracks.single.title, 'Persisted');
      expect(tracks.single.artist, 'Artist');
      expect(tracks.single.album, 'Album');
      expect(tracks.single.addedAt, firstTrack.addedAt);
      expect(await secondStore.listScanRuns(), hasLength(1));

      final reader = FakeMetadataReader(rootDir);
      final rescan = await secondStore.rescanRoot(rootId, reader.call);
      expect(rescan.added, 0);
      expect(rescan.updated, 0);
      expect(rescan.unchanged, 1);
      expect(reader.callCount, 0);
      expect((await secondStore.getTrack(firstTrack.id))!.id, firstTrack.id);
    } finally {
      await secondStore.close();
    }
  });
}
