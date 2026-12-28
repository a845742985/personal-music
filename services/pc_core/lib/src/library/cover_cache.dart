import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as image;
import 'package:path/path.dart' as p;

import 'ids.dart';

/// Maximum-edge sizes, in pixels, of derived cover variants.
const List<int> coverVariantSizes = <int>[128, 256, 512];

/// JPEG quality used when encoding derived cover variants.
const int coverVariantJpegQuality = 85;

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
///
/// The original bytes are always stored as `<sha256>.<ext>`. When those bytes
/// decode as a raster image supported by package:image, JPEG variants whose
/// longest edge is at most 128, 256, and 512 pixels are derived and stored as
/// `<sha256>_<size>.jpg`. Variants are downscaled only (never upscaled).
/// Decode or encode failures are swallowed: the original remains available and
/// the scan continues.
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

  static final RegExp _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');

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

  /// File name of the [size] variant for the content-addressed cover with
  /// source digest [sha256].
  static String variantRelativePath(String sha256, int size) =>
      '${sha256}_$size.jpg';

  /// Returns the content-addressed source digest for a stored cover, or null
  /// when [coverSha256] is absent and [coverRelativePath] is not in the
  /// `<sha256>.<ext>` form.
  static String? sourceSha256(String? coverSha256, String coverRelativePath) {
    if (coverSha256 != null && _sha256Pattern.hasMatch(coverSha256)) {
      return coverSha256;
    }
    final base = p.posix.basenameWithoutExtension(
      coverRelativePath.replaceAll('\\', '/'),
    );
    return _sha256Pattern.hasMatch(base) ? base : null;
  }

  /// Relative path of the [size] variant for a stored cover, or null when
  /// [size] is not one of [coverVariantSizes] or the cover is not
  /// content-addressed.
  static String? variantRelativePathForCover(
    String coverRelativePath,
    String? coverSha256,
    int size,
  ) {
    if (!coverVariantSizes.contains(size)) return null;
    final sha = sourceSha256(coverSha256, coverRelativePath);
    if (sha == null) return null;
    return variantRelativePath(sha, size);
  }

  /// Whether [relativePath] is a single safe file name inside the cache.
  ///
  /// Accepted names have no path separators (`/` or `\`), no drive or colon
  /// prefix, no NUL/control characters, are not `.` or `..`, and do not end
  /// with a dot or space (Win32 strips those, which could turn a name into a
  /// parent-directory reference). Content-addressed names (`<sha256>.<ext>`)
  /// and legacy top-level names such as `legacy.png` are accepted; nested
  /// legacy paths are not.
  static bool isSafeCoverFileName(String relativePath) {
    if (relativePath.isEmpty || relativePath == '.' || relativePath == '..') {
      return false;
    }
    if (relativePath.endsWith('.') || relativePath.endsWith(' ')) {
      return false;
    }
    for (final unit in relativePath.codeUnits) {
      if (unit < 0x20 || unit == 0x7f) return false;
      // '/', '\\' and ':' (drive letter or NTFS alternate data stream).
      if (unit == 0x2f || unit == 0x5c || unit == 0x3a) return false;
    }
    return !p.isAbsolute(relativePath) &&
        p.basename(relativePath) == relativePath &&
        p.dirname(relativePath) == '.';
  }

  /// Normalized absolute path for [relativePath] under the cache directory.
  ///
  /// Throws [ArgumentError] when [relativePath] is not a single safe file name
  /// (see [isSafeCoverFileName]), so no caller can obtain a path outside the
  /// cache directory through this method. Cover queries validate first and
  /// return `null` instead of throwing.
  String pathFor(String relativePath) {
    if (!isSafeCoverFileName(relativePath)) {
      throw ArgumentError.value(
        relativePath,
        'relativePath',
        'must be a single safe cover file name',
      );
    }
    return p.normalize(p.join(directoryPath, relativePath));
  }

  /// Stores non-empty [bytes] once per (content, mime-derived extension).
  ///
  /// The original is written first. Best-effort 128/256/512 JPEG variants are
  /// then derived from it; a decoding or encoding failure leaves the original
  /// in place and is not reported as an exception.
  Future<StoredCover?> store(Uint8List? bytes, String? mime) async {
    if (bytes == null || bytes.isEmpty) return null;

    final normalizedMime = normalizeMime(mime);
    final digest = sha256.convert(bytes).toString();
    final relativePath = '$digest.${extensionForMime(normalizedMime)}';
    final target = File(pathFor(relativePath));

    if (!await target.exists()) {
      await _writeAtomically(target, bytes);
    }
    await _storeVariants(bytes, digest);

    return StoredCover(
      relativePath: relativePath,
      mime: normalizedMime,
      sha256: digest,
    );
  }

  Future<void> _storeVariants(Uint8List bytes, String digest) async {
    try {
      final missing = <int>[];
      for (final size in coverVariantSizes) {
        final exists = await File(
          pathFor(variantRelativePath(digest, size)),
        ).exists();
        if (!exists) missing.add(size);
      }
      if (missing.isEmpty) return;

      final image.Image? decoded;
      try {
        decoded = image.decodeImage(bytes);
      } catch (_) {
        return;
      }
      if (decoded == null) return;

      for (final size in missing) {
        try {
          final variantBytes = _renderVariant(decoded, size);
          final target = File(pathFor(variantRelativePath(digest, size)));
          if (await target.exists()) continue;
          await _writeAtomically(target, variantBytes);
        } catch (_) {
          // Best-effort: a failed variant never hides the original cover and
          // never fails the scan.
        }
      }
    } catch (_) {
      // Best-effort: filesystem errors while deriving variants are ignored.
    }
  }

  static Uint8List _renderVariant(image.Image source, int maxEdge) {
    // copyResize applies EXIF orientation; sizes 5..8 swap the stored axes.
    final orientation = source.exif.imageIfd.orientation ?? 1;
    final swapsAxes = orientation >= 5 && orientation <= 8;
    final sourceWidth = swapsAxes ? source.height : source.width;
    final sourceHeight = swapsAxes ? source.width : source.height;
    final longestEdge = math.max(sourceWidth, sourceHeight);
    if (longestEdge <= 0) {
      throw const FormatException('Cover image has no pixels.');
    }
    var output = source;
    if (longestEdge > maxEdge) {
      final scale = maxEdge / longestEdge;
      final width = math.max(1, (sourceWidth * scale).round());
      final height = math.max(1, (sourceHeight * scale).round());
      output = image.copyResize(
        source,
        width: width,
        height: height,
        interpolation: image.Interpolation.average,
      );
    }
    return image.encodeJpg(output, quality: coverVariantJpegQuality);
  }

  Future<void> _writeAtomically(File target, List<int> bytes) async {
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
}
