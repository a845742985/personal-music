import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'ids.dart';

/// A cover stored in the content-addressed cache.
class StoredCover {
  const StoredCover({
    required this.relativePath,
    required this.mime,
    required this.sha256,
  });

  /// File name relative to the cache directory: `<sha256>.<ext>`.
  final String relativePath;
  final String? mime;
  final String sha256;
}

/// Content-addressed cover cache. Files are written to a temporary sibling and
/// renamed into place, so readers never observe partial bytes.
class CoverCache {
  CoverCache(String directoryPath)
    : directoryPath = p.normalize(p.absolute(directoryPath)) {
    Directory(this.directoryPath).createSync(recursive: true);
  }

  final String directoryPath;

  static const Map<String, String> _extensionsByMime = <String, String>{
    'image/jpeg': 'jpg',
    'image/jpg': 'jpg',
    'image/png': 'png',
    'image/webp': 'webp',
    'image/gif': 'gif',
    'image/bmp': 'bmp',
    'image/x-ms-bmp': 'bmp',
    'image/avif': 'avif',
    'image/tiff': 'tiff',
    'image/svg+xml': 'svg',
  };

  static String? normalizeMime(String? mime) {
    if (mime == null) return null;
    final base = mime.split(';').first.trim().toLowerCase();
    return base.isEmpty ? null : base;
  }

  static String extensionForMime(String? mime) {
    final normalized = normalizeMime(mime);
    if (normalized == null) return 'bin';
    return _extensionsByMime[normalized] ?? 'bin';
  }

  String pathFor(String relativePath) => p.join(directoryPath, relativePath);

  /// Stores non-empty [bytes] once per (content, mime-derived extension).
  Future<StoredCover?> store(Uint8List? bytes, String? mime) async {
    if (bytes == null || bytes.isEmpty) return null;

    final normalizedMime = normalizeMime(mime);
    final digest = sha256.convert(bytes).toString();
    final relativePath = '$digest.${extensionForMime(normalizedMime)}';
    final target = File(pathFor(relativePath));

    if (!await target.exists()) {
      final temp = File(p.join(directoryPath, '.${generateUuidV4()}.part'));
      try {
        await temp.writeAsBytes(bytes, flush: true);
        try {
          await temp.rename(target.path);
        } on FileSystemException {
          // A concurrent writer may have stored the same content first.
          if (!await target.exists()) rethrow;
        }
      } finally {
        if (await temp.exists()) {
          try {
            await temp.delete();
          } on FileSystemException {
            // Best-effort cleanup of the temporary file.
          }
        }
      }
    }

    return StoredCover(
      relativePath: relativePath,
      mime: normalizedMime,
      sha256: digest,
    );
  }
}
