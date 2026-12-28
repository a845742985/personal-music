import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import '../support/sqlite_test_setup.dart';
import 'library_test_utils.dart';

Uint8List _solidPng(int width, int height, int seed) {
  final picture = img.Image(width: width, height: height, numChannels: 3);
  img.fill(
    picture,
    color: img.ColorRgb8(
      seed % 256,
      (seed * 53 + 17) % 256,
      (seed * 97 + 41) % 256,
    ),
  );
  return img.encodePng(picture);
}

String _variantName(String sha256, int size) =>
    '$sha256'
    '_'
    '$size'
    '.jpg';

void main() {
  configureSqliteForTests();

  test(
    'decodable covers get 128/256/512 JPEG variants and keep the original',
    () async {
      final f = await createLibraryFixture();
      await f.writeAudio('large.mp3', length: 10, seed: 1);
      await f.writeAudio('small.mp3', length: 11, seed: 2);
      final large = _solidPng(800, 400, 11);
      final small = _solidPng(100, 50, 12);
      final root = await f.addRoot();
      final reader = FakeMetadataReader(
        f.rootDir,
        metadata: <String, AudioMetadata>{
          'large.mp3': AudioMetadata(
            title: 'Large',
            coverBytes: large,
            coverMime: 'image/png',
          ),
          'small.mp3': AudioMetadata(
            title: 'Small',
            coverBytes: small,
            coverMime: 'image/png',
          ),
        },
      );

      final summary = await f.store.rescanRoot(root.id, reader.call);
      expect(summary.added, 2);
      expect(summary.errors, 0);

      final tracks = <String, LibraryTrack>{
        for (final track in await f.store.listTracks())
          track.relativePath: track,
      };
      final largeTrack = tracks['large.mp3']!;
      final digest = sha256.convert(large).toString();
      expect(largeTrack.coverSha256, digest);
      expect(largeTrack.coverRelPath, '$digest.png');
      final originalPath = f.store.coverFilePath(largeTrack)!;
      expect(p.basename(originalPath), '$digest.png');
      expect(File(originalPath).readAsBytesSync(), orderedEquals(large));

      expect(coverVariantSizes, <int>[128, 256, 512]);
      for (final size in coverVariantSizes) {
        final variantPath = f.store.coverFilePath(largeTrack, size: size)!;
        expect(variantPath, isNot(originalPath));
        expect(p.basename(variantPath), _variantName(digest, size));
        expect(p.isWithin(f.store.coverCacheDir, variantPath), isTrue);
        final bytes = File(variantPath).readAsBytesSync();
        final decoded = img.decodeImage(bytes);
        expect(decoded, isNotNull);
        expect(decoded!.width, size);
        expect(decoded.height, size ~/ 2);
      }

      // Null, unsupported, and otherwise invalid sizes fall back to the
      // original file rather than guessing a variant name.
      expect(f.store.coverFilePath(largeTrack), originalPath);
      expect(f.store.coverFilePath(largeTrack, size: null), originalPath);
      expect(f.store.coverFilePath(largeTrack, size: 64), originalPath);
      expect(f.store.coverFilePath(largeTrack, size: 1024), originalPath);

      // Small covers are never upscaled, but all three tier files still exist.
      final smallTrack = tracks['small.mp3']!;
      final smallDigest = sha256.convert(small).toString();
      for (final size in coverVariantSizes) {
        final variantPath = f.store.coverFilePath(smallTrack, size: size)!;
        expect(p.basename(variantPath), _variantName(smallDigest, size));
        final decoded = img.decodeImage(File(variantPath).readAsBytesSync());
        expect(decoded, isNotNull);
        expect(decoded!.width, 100);
        expect(decoded.height, 50);
      }

      final names = f.coverDir
          .listSync()
          .whereType<File>()
          .map((file) => p.basename(file.path))
          .toSet();
      expect(names, hasLength(8));
      expect(names.where((name) => name.contains('.part')), isEmpty);
    },
  );

  test('corrupt, truncated, and non-raster covers keep the original without '
      'failing the scan', () async {
    final f = await createLibraryFixture();
    await f.writeAudio('corrupt.mp3', length: 10, seed: 1);
    await f.writeAudio('svg.mp3', length: 11, seed: 2);
    await f.writeAudio('truncated.mp3', length: 12, seed: 3);
    await f.writeAudio('good.mp3', length: 13, seed: 4);
    final corrupt = Uint8List.fromList(<int>[
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
      ...List<int>.filled(48, 7),
    ]);
    final valid = _solidPng(800, 400, 21);
    final truncated = Uint8List.fromList(valid.sublist(0, 40));
    final svg = Uint8List.fromList(
      '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">'
              '<rect width="10" height="10"/></svg>'
          .codeUnits,
    );
    final root = await f.addRoot();
    final reader = FakeMetadataReader(
      f.rootDir,
      metadata: <String, AudioMetadata>{
        'corrupt.mp3': AudioMetadata(
          title: 'Corrupt',
          coverBytes: corrupt,
          coverMime: 'image/png',
        ),
        'svg.mp3': AudioMetadata(
          title: 'Svg',
          coverBytes: svg,
          coverMime: 'image/svg+xml',
        ),
        'truncated.mp3': AudioMetadata(
          title: 'Truncated',
          coverBytes: truncated,
          coverMime: 'image/png',
        ),
        'good.mp3': AudioMetadata(
          title: 'Good',
          coverBytes: valid,
          coverMime: 'image/png',
        ),
      },
    );

    final summary = await f.store.rescanRoot(root.id, reader.call);
    expect(summary.added, 4);
    expect(summary.errors, 0);
    final tracks = <String, LibraryTrack>{
      for (final track in await f.store.listTracks()) track.relativePath: track,
    };
    for (final entry in <String, Uint8List>{
      'corrupt.mp3': corrupt,
      'svg.mp3': svg,
      'truncated.mp3': truncated,
    }.entries) {
      final track = tracks[entry.key]!;
      final digest = sha256.convert(entry.value).toString();
      final originalPath = f.store.coverFilePath(track)!;
      expect(originalPath, f.store.coverFilePath(track, size: 128));
      expect(File(originalPath).readAsBytesSync(), orderedEquals(entry.value));
      for (final size in coverVariantSizes) {
        expect(
          File(
            p.join(f.coverDir.path, _variantName(digest, size)),
          ).existsSync(),
          isFalse,
        );
      }
    }
    final good = tracks['good.mp3']!;
    expect(
      f.store.coverFilePath(good, size: 128),
      isNot(f.store.coverFilePath(good)),
    );
    expect(File(f.store.coverFilePath(good, size: 128)!).existsSync(), isTrue);

    final names = f.coverDir
        .listSync()
        .whereType<File>()
        .map((file) => p.basename(file.path))
        .toSet();
    expect(names, hasLength(7));
    expect(names.where((name) => name.contains('.part')), isEmpty);
  });

  test('a rescan that changes or clears a cover activates the new files and '
      'prune removes the old ones', () async {
    final f = await createLibraryFixture();
    await f.writeAudio('song.mp3', length: 12, seed: 1);
    final root = await f.addRoot();
    final coverA = _solidPng(800, 400, 31);
    final coverB = _solidPng(640, 480, 32);
    final reader = FakeMetadataReader(
      f.rootDir,
      metadata: <String, AudioMetadata>{
        'song.mp3': AudioMetadata(
          title: 'A',
          coverBytes: coverA,
          coverMime: 'image/png',
        ),
      },
    );
    expect((await f.store.rescanRoot(root.id, reader.call)).added, 1);
    final trackA = (await f.store.listTracks()).single;
    final originalA = f.store.coverFilePath(trackA)!;
    final filesA = <String>{
      originalA,
      for (final size in coverVariantSizes)
        f.store.coverFilePath(trackA, size: size)!,
    };
    expect(filesA, hasLength(4));
    expect(filesA.every((path) => File(path).existsSync()), isTrue);

    await f.writeAudio('song.mp3', length: 13, seed: 2);
    reader.metadata['song.mp3'] = AudioMetadata(
      title: 'B',
      coverBytes: coverB,
      coverMime: 'image/png',
    );
    final second = await f.store.rescanRoot(root.id, reader.call);
    expect(second.updated, 1);
    expect(second.errors, 0);
    final trackB = (await f.store.getTrack(trackA.id))!;
    expect(trackB.id, trackA.id);
    expect(trackB.coverRelPath, isNot(trackA.coverRelPath));
    final originalB = f.store.coverFilePath(trackB)!;
    expect(originalB, isNot(originalA));
    expect(File(originalB).existsSync(), isTrue);
    final variantB128 = f.store.coverFilePath(trackB, size: 128)!;
    expect(variantB128, isNot(originalB));
    expect(variantB128, isNot(f.store.coverFilePath(trackA, size: 128)));
    // The old files remain until prune runs, and no lookup returns them.
    expect(filesA.every((path) => File(path).existsSync()), isTrue);
    expect(filesA.contains(f.store.coverFilePath(trackB, size: 512)), isFalse);

    expect(await f.store.pruneUnreferencedCovers(), 4);
    expect(filesA.any((path) => File(path).existsSync()), isFalse);
    expect(File(originalB).existsSync(), isTrue);
    expect(File(variantB128).existsSync(), isTrue);
    expect(await f.store.pruneUnreferencedCovers(), 0);

    // Clearing the cover makes every lookup null; prune removes the files.
    await f.writeAudio('song.mp3', length: 14, seed: 3);
    reader.metadata['song.mp3'] = const AudioMetadata(title: 'C');
    final third = await f.store.rescanRoot(root.id, reader.call);
    expect(third.updated, 1);
    expect(third.errors, 0);
    final trackC = (await f.store.getTrack(trackA.id))!;
    expect(trackC.coverRelPath, isNull);
    expect(trackC.coverMime, isNull);
    expect(trackC.coverSha256, isNull);
    expect(f.store.coverFilePath(trackC), isNull);
    expect(f.store.coverFilePath(trackC, size: 128), isNull);
    expect(File(originalB).existsSync(), isTrue);
    expect(await f.store.pruneUnreferencedCovers(), 4);
    expect(f.coverDir.listSync().whereType<File>(), isEmpty);
    expect(await f.store.pruneUnreferencedCovers(), 0);
  });

  test('prune protects shared covers and covers of missing tracks, and removes '
      'only unreferenced files', () async {
    final f = await createLibraryFixture();
    for (final name in <String>['a.mp3', 'b.mp3', 'c.mp3', 'd.mp3']) {
      await f.writeAudio(name, length: 20 + name.codeUnitAt(0) % 7, seed: 1);
    }
    final coverS = _solidPng(800, 400, 41);
    final coverC = _solidPng(640, 480, 42);
    final coverD = _solidPng(800, 400, 43);
    final coverA2 = _solidPng(640, 480, 44);
    final coverC2 = _solidPng(800, 400, 45);
    final root = await f.addRoot();
    final reader = FakeMetadataReader(
      f.rootDir,
      metadata: <String, AudioMetadata>{
        'a.mp3': AudioMetadata(
          title: 'A',
          coverBytes: coverS,
          coverMime: 'image/png',
        ),
        'b.mp3': AudioMetadata(
          title: 'B',
          coverBytes: coverS,
          coverMime: 'image/png',
        ),
        'c.mp3': AudioMetadata(
          title: 'C',
          coverBytes: coverC,
          coverMime: 'image/png',
        ),
        'd.mp3': AudioMetadata(
          title: 'D',
          coverBytes: coverD,
          coverMime: 'image/png',
        ),
      },
    );
    final first = await f.store.rescanRoot(root.id, reader.call);
    expect(first.added, 4);
    expect(first.errors, 0);
    final tracks = <String, LibraryTrack>{
      for (final track in await f.store.listTracks()) track.relativePath: track,
    };
    final a = tracks['a.mp3']!;
    final b = tracks['b.mp3']!;
    final c = tracks['c.mp3']!;
    final d = tracks['d.mp3']!;
    final sharedOriginal = f.store.coverFilePath(b)!;
    expect(f.store.coverFilePath(a), sharedOriginal);
    expect(
      f.store.coverFilePath(a, size: 128),
      f.store.coverFilePath(b, size: 128),
    );
    final cFiles = <String>{
      f.store.coverFilePath(c)!,
      for (final size in coverVariantSizes)
        f.store.coverFilePath(c, size: size)!,
    };
    final dFiles = <String>{
      f.store.coverFilePath(d)!,
      for (final size in coverVariantSizes)
        f.store.coverFilePath(d, size: size)!,
    };
    expect(cFiles, hasLength(4));
    expect(cFiles.every((path) => File(path).existsSync()), isTrue);
    expect(f.coverDir.listSync().whereType<File>(), hasLength(12));

    // Change a and c, and delete d's audio file (its row stays missing).
    await f.writeAudio('a.mp3', length: 40, seed: 5);
    await f.writeAudio('c.mp3', length: 41, seed: 6);
    File(f.absolutePath('d.mp3')).deleteSync();
    reader.metadata['a.mp3'] = AudioMetadata(
      title: 'A2',
      coverBytes: coverA2,
      coverMime: 'image/png',
    );
    reader.metadata['c.mp3'] = AudioMetadata(
      title: 'C2',
      coverBytes: coverC2,
      coverMime: 'image/png',
    );
    final second = await f.store.rescanRoot(root.id, reader.call);
    expect(second.updated, 2);
    expect(second.missing, 1);
    expect(second.errors, 0);
    final missingD = (await f.store.getTrack(d.id))!;
    expect(missingD.isMissing, isTrue);

    // A stale temporary file is not referenced by any track and is removed.
    final stalePart = File(p.join(f.coverDir.path, '.stale.part'));
    stalePart.writeAsStringSync('partial');
    // Only old cover C is now unreferenced; S is still used by b and D by
    // the missing row d.
    expect(await f.store.pruneUnreferencedCovers(), 5);
    expect(stalePart.existsSync(), isFalse);
    expect(cFiles.any((path) => File(path).existsSync()), isFalse);
    expect(File(sharedOriginal).existsSync(), isTrue);
    expect(File(f.store.coverFilePath(b, size: 512)!).existsSync(), isTrue);
    expect(dFiles.every((path) => File(path).existsSync()), isTrue);
    expect(await f.store.pruneUnreferencedCovers(), 0);

    final updatedA = (await f.store.getTrack(a.id))!;
    final updatedC = (await f.store.getTrack(c.id))!;
    expect(
      File(f.store.coverFilePath(updatedA, size: 128)!).existsSync(),
      isTrue,
    );
    expect(
      File(f.store.coverFilePath(updatedC, size: 128)!).existsSync(),
      isTrue,
    );

    // b now shares c's new cover, so the old shared cover S becomes
    // unreferenced and prune removes its original and all variants.
    await f.writeAudio('b.mp3', length: 42, seed: 7);
    reader.metadata['b.mp3'] = AudioMetadata(
      title: 'B2',
      coverBytes: coverC2,
      coverMime: 'image/png',
    );
    final third = await f.store.rescanRoot(root.id, reader.call);
    expect(third.updated, 1);
    expect(third.missing, 1);
    expect(third.errors, 0);
    expect(await f.store.pruneUnreferencedCovers(), 4);
    expect(File(sharedOriginal).existsSync(), isFalse);
    for (final size in coverVariantSizes) {
      final oldSharedVariant = File(
        p.join(f.coverDir.path, _variantName(b.coverSha256!, size)),
      );
      expect(oldSharedVariant.existsSync(), isFalse);
    }
    // Missing row d's cover is still protected.
    expect(dFiles.every((path) => File(path).existsSync()), isTrue);
    expect(await f.store.pruneUnreferencedCovers(), 0);
  });

  test('albumCoverFilePath selects variants from listAlbums and falls back for '
      'legacy, non-decodable, and missing covers', () async {
    final f = await createLibraryFixture();
    await f.writeAudio('album_x/one.mp3', length: 20, seed: 1);
    await f.writeAudio('album_x/two.mp3', length: 21, seed: 2);
    await f.writeAudio('album_y/one.mp3', length: 22, seed: 3);
    await f.writeAudio('album_z/one.mp3', length: 23, seed: 4);
    final cover = _solidPng(800, 400, 51);
    final corrupt = Uint8List.fromList(<int>[
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
      ...List<int>.filled(32, 9),
    ]);
    final root = await f.addRoot();
    final reader = FakeMetadataReader(
      f.rootDir,
      metadata: <String, AudioMetadata>{
        'album_x/one.mp3': AudioMetadata(
          title: 'One',
          album: 'Album X',
          albumArtist: 'Artist X',
          coverBytes: cover,
          coverMime: 'image/png',
        ),
        'album_x/two.mp3': const AudioMetadata(
          title: 'Two',
          album: 'Album X',
          albumArtist: 'Artist X',
        ),
        'album_y/one.mp3': AudioMetadata(
          title: 'Other',
          album: 'Album Y',
          albumArtist: 'Artist Y',
          coverBytes: corrupt,
          coverMime: 'image/png',
        ),
        'album_z/one.mp3': const AudioMetadata(
          title: 'None',
          album: 'Album Z',
          albumArtist: 'Artist Z',
        ),
      },
    );
    final summary = await f.store.rescanRoot(root.id, reader.call);
    expect(summary.added, 4);
    expect(summary.errors, 0);
    final albums = <String?, AlbumSummary>{
      for (final album in await f.store.listAlbums()) album.album: album,
    };
    final albumX = albums['Album X']!;
    final albumY = albums['Album Y']!;
    final albumZ = albums['Album Z']!;
    final digest = sha256.convert(cover).toString();
    expect(albumX.trackCount, 2);
    expect(albumX.coverRelPath, '$digest.png');
    expect(albumX.coverMime, 'image/png');
    expect(albumX.coverSha256, digest);
    final original = f.store.albumCoverFilePath(albumX)!;
    expect(p.basename(original), '$digest.png');
    expect(File(original).readAsBytesSync(), orderedEquals(cover));
    expect(f.store.albumCoverFilePath(albumX, size: null), original);
    for (final size in coverVariantSizes) {
      final variant = f.store.albumCoverFilePath(albumX, size: size)!;
      expect(p.basename(variant), _variantName(digest, size));
      expect(File(variant).existsSync(), isTrue);
      final decoded = img.decodeImage(File(variant).readAsBytesSync())!;
      expect(decoded.width, size);
      expect(decoded.height, size ~/ 2);
    }
    expect(f.store.albumCoverFilePath(albumX, size: 64), original);
    expect(f.store.albumCoverFilePath(albumX, size: 1024), original);

    // The non-decodable album cover keeps its original and falls back on
    // every requested size; the album without a cover returns null.
    final corruptDigest = sha256.convert(corrupt).toString();
    expect(albumY.coverRelPath, '$corruptDigest.png');
    expect(albumY.coverSha256, corruptDigest);
    final corruptOriginal = f.store.albumCoverFilePath(albumY)!;
    expect(File(corruptOriginal).readAsBytesSync(), orderedEquals(corrupt));
    expect(f.store.albumCoverFilePath(albumY, size: 128), corruptOriginal);
    expect(albumZ.coverRelPath, isNull);
    expect(albumZ.coverSha256, isNull);
    expect(f.store.albumCoverFilePath(albumZ), isNull);
    expect(f.store.albumCoverFilePath(albumZ, size: 128), isNull);

    // A hand-built summary without coverSha256 can still resolve a variant
    // from a content-addressed coverRelPath; a legacy name falls back.
    final manual = AlbumSummary(
      album: 'Manual',
      trackCount: 1,
      coverRelPath: '$digest.png',
      coverMime: 'image/png',
    );
    expect(
      f.store.albumCoverFilePath(manual, size: 128),
      f.store.albumCoverFilePath(albumX, size: 128),
    );
    final legacy = AlbumSummary(
      album: 'Legacy',
      trackCount: 1,
      coverRelPath: 'legacy.png',
      coverMime: 'image/png',
    );
    expect(
      f.store.albumCoverFilePath(legacy, size: 128),
      p.join(f.store.coverCacheDir, 'legacy.png'),
    );
    expect(
      f.store.albumCoverFilePath(
        const AlbumSummary(album: 'Empty', trackCount: 0),
        size: 128,
      ),
      isNull,
    );
  });
}
