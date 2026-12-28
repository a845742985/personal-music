import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import '../support/sqlite_test_setup.dart';
import 'library_test_utils.dart';

LibraryTrack _track(String? coverRelPath, {String? coverSha256}) {
  final now = DateTime.utc(2026, 1, 1);
  return LibraryTrack(
    id: 'track-1',
    rootId: 'root-1',
    relativePath: 'a.mp3',
    fileName: 'a.mp3',
    fileSize: 1,
    fileMtimeNs: 0,
    title: 'A',
    coverRelPath: coverRelPath,
    coverSha256: coverSha256,
    isMissing: false,
    addedAt: now,
    updatedAt: now,
    lastSeenAt: now,
  );
}

AlbumSummary _album(String? coverRelPath, {String? coverSha256}) =>
    AlbumSummary(
      album: 'Album',
      trackCount: 1,
      coverRelPath: coverRelPath,
      coverSha256: coverSha256,
    );

const List<String> _unsafeCoverNames = <String>[
  '../outside.png',
  r'..\outside.png',
  'nested/cover.png',
  r'nested\cover.png',
  '/abs/cover.png',
  r'\\server\share\cover.png',
  'C:/Windows/win.ini',
  r'C:\Windows\win.ini',
  'c:cover.png',
  '..',
  '.',
  '',
  'name.',
  'name ',
  '.. ',
  '. ',
  'cover.png:stream',
  'cover\u0000.png',
];

void main() {
  configureSqliteForTests();

  test(
    'cover queries return null for unsafe coverRelPath values and never read outside the cache',
    () async {
      final f = await createLibraryFixture();
      // Files next to the cache directory would be reachable through ../ or an
      // absolute path if the boundary check were missing.
      final outside = File(p.join(f.tempDir.path, 'outside.png'))
        ..writeAsBytesSync(<int>[1, 2, 3, 4]);
      expect(outside.existsSync(), isTrue);
      final absoluteOutside = File(p.join(f.tempDir.path, 'absolute.png'))
        ..writeAsBytesSync(<int>[5, 6, 7, 8]);
      expect(absoluteOutside.existsSync(), isTrue);

      for (final name in _unsafeCoverNames) {
        final track = _track(name);
        expect(f.store.coverFilePath(track), isNull, reason: 'track $name');
        expect(
          f.store.coverFilePath(track, size: 128),
          isNull,
          reason: 'track variant $name',
        );
        final album = _album(name);
        expect(
          f.store.albumCoverFilePath(album),
          isNull,
          reason: 'album $name',
        );
        expect(
          f.store.albumCoverFilePath(album, size: 512),
          isNull,
          reason: 'album variant $name',
        );
      }

      // Absolute paths to the existing outside files are rejected as well.
      for (final path in [outside.path, absoluteOutside.path]) {
        expect(f.store.coverFilePath(_track(path)), isNull, reason: path);
        expect(
          f.store.coverFilePath(_track(path), size: 256),
          isNull,
          reason: path,
        );
        expect(f.store.albumCoverFilePath(_album(path)), isNull, reason: path);
      }
      expect(f.store.coverFilePath(_track(null)), isNull);
      expect(f.store.albumCoverFilePath(_album(null)), isNull);
    },
  );

  test(
    'valid top-level legacy and content-addressed covers stay inside the cache with normalized paths',
    () async {
      final f = await createLibraryFixture();
      final cacheDir = p.normalize(p.absolute(f.coverDir.path));

      // Legacy top-level file names (no nested legacy paths) remain supported.
      File(p.join(cacheDir, 'legacy.png')).writeAsBytesSync(<int>[1, 2, 3]);
      final legacyTrack = _track('legacy.png');
      final legacyPath = f.store.coverFilePath(legacyTrack);
      expect(legacyPath, isNotNull);
      expect(p.equals(legacyPath!, p.join(cacheDir, 'legacy.png')), isTrue);
      expect(p.isWithin(cacheDir, legacyPath), isTrue);
      expect(legacyPath, p.normalize(legacyPath));
      expect(f.store.coverFilePath(legacyTrack, size: 128), legacyPath);
      final legacyAlbumPath = f.store.albumCoverFilePath(_album('legacy.png'));
      expect(p.equals(legacyAlbumPath!, legacyPath), isTrue);

      // Content-addressed original and a variant both resolve inside the cache.
      final digest = 'a' * 64;
      final originalName = '$digest.png';
      File(p.join(cacheDir, originalName)).writeAsBytesSync(<int>[9, 8, 7]);
      final variantName = '${digest}_128.jpg';
      File(p.join(cacheDir, variantName)).writeAsBytesSync(<int>[6, 5, 4]);
      final addressedTrack = _track(originalName, coverSha256: digest);
      final originalPath = f.store.coverFilePath(addressedTrack);
      expect(p.equals(originalPath!, p.join(cacheDir, originalName)), isTrue);
      final variantPath = f.store.coverFilePath(addressedTrack, size: 128);
      expect(p.equals(variantPath!, p.join(cacheDir, variantName)), isTrue);
      expect(p.isWithin(cacheDir, variantPath), isTrue);
      expect(variantPath, p.normalize(variantPath));
      // Without the digest, the content-addressed name still derives it.
      final derivedTrack = _track(originalName);
      expect(
        p.equals(
          f.store.coverFilePath(derivedTrack, size: 128)!,
          p.join(cacheDir, variantName),
        ),
        isTrue,
      );
      // A missing variant falls back to the original.
      expect(
        p.equals(
          f.store.coverFilePath(addressedTrack, size: 512)!,
          p.join(cacheDir, originalName),
        ),
        isTrue,
      );
      final albumPath = f.store.albumCoverFilePath(
        _album(originalName, coverSha256: digest),
        size: 128,
      );
      expect(p.equals(albumPath!, p.join(cacheDir, variantName)), isTrue);
    },
  );

  test(
    'CoverCache name check and pathFor enforce the same single-file boundary',
    () async {
      final f = await createLibraryFixture();
      final cache = CoverCache(f.coverDir.path);

      expect(CoverCache.isSafeCoverFileName('legacy.png'), isTrue);
      expect(CoverCache.isSafeCoverFileName('a' * 64 + '.jpg'), isTrue);
      expect(CoverCache.isSafeCoverFileName('..hidden.png'), isTrue);
      for (final name in _unsafeCoverNames) {
        expect(
          CoverCache.isSafeCoverFileName(name),
          isFalse,
          reason: 'isSafeCoverFileName($name)',
        );
        expect(
          () => cache.pathFor(name),
          throwsArgumentError,
          reason: 'pathFor($name)',
        );
      }

      final normalized = cache.pathFor('legacy.png');
      expect(
        normalized,
        p.normalize(p.join(cache.directoryPath, 'legacy.png')),
      );
      expect(p.isWithin(cache.directoryPath, normalized), isTrue);
      expect(normalized, p.normalize(normalized));
      // isSafeCoverFileName does not consult the file system: the file may be
      // absent and the name is still structurally valid.
      expect(CoverCache.isSafeCoverFileName('missing.png'), isTrue);
    },
  );
}
