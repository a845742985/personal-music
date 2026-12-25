import 'dart:typed_data';

/// Reads audio metadata for [absolutePath]. Implemented by the app layer
/// (for example an FRB adapter); the library scanner owns orchestration.
///
/// When [includeCover] is true the reader should include embedded cover bytes
/// when present. Returning no cover for a changed file clears the old cover.
typedef AudioMetadataReader =
    Future<AudioMetadata> Function(
      String absolutePath, {
      required bool includeCover,
    });

/// Metadata returned for one audio file. Every field is optional because tags
/// and technical properties may be absent; the scanner falls back to the file
/// stem when [title] is null or blank.
class AudioMetadata {
  const AudioMetadata({
    this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.genre,
    this.year,
    this.trackNumber,
    this.discNumber,
    this.durationMs,
    this.sampleRate,
    this.channels,
    this.bitDepth,
    this.coverBytes,
    this.coverMime,
  });

  final String? title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? genre;
  final int? year;
  final int? trackNumber;
  final int? discNumber;
  final int? durationMs;
  final int? sampleRate;
  final int? channels;
  final int? bitDepth;
  final Uint8List? coverBytes;
  final String? coverMime;
}

/// A manually added library root.
class LibraryRoot {
  const LibraryRoot({
    required this.id,
    required this.path,
    required this.createdAt,
    this.lastScanAt,
  });

  final String id;

  /// Normalized absolute directory path.
  final String path;

  final DateTime createdAt;
  final DateTime? lastScanAt;
}

/// A track row from the library. [id] is a stable UUID assigned on first scan.
class LibraryTrack {
  const LibraryTrack({
    required this.id,
    required this.rootId,
    required this.relativePath,
    required this.fileName,
    required this.fileSize,
    required this.fileMtimeNs,
    required this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.genre,
    this.year,
    this.trackNumber,
    this.discNumber,
    this.durationMs,
    this.sampleRate,
    this.channels,
    this.bitDepth,
    this.coverRelPath,
    this.coverMime,
    this.coverSha256,
    required this.isMissing,
    this.missingAt,
    required this.addedAt,
    required this.updatedAt,
    required this.lastSeenAt,
  });

  final String id;
  final String rootId;

  /// Path inside the root, normalized with '/' separators.
  final String relativePath;
  final String fileName;
  final int fileSize;

  /// File modification time in nanoseconds (derived from dart:io microseconds).
  final int fileMtimeNs;

  final String title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? genre;
  final int? year;
  final int? trackNumber;
  final int? discNumber;
  final int? durationMs;
  final int? sampleRate;
  final int? channels;
  final int? bitDepth;

  /// Cover file name relative to [LibraryStore.coverCacheDir].
  final String? coverRelPath;
  final String? coverMime;
  final String? coverSha256;

  final bool isMissing;
  final DateTime? missingAt;
  final DateTime addedAt;
  final DateTime updatedAt;
  final DateTime lastSeenAt;
}

/// Result of one scan and an entry in the scan history.
class ScanSummary {
  const ScanSummary({
    required this.id,
    required this.rootId,
    required this.startedAt,
    required this.finishedAt,
    required this.added,
    required this.updated,
    required this.unchanged,
    required this.missing,
    required this.errors,
    this.errorText,
  });

  final String id;
  final String rootId;
  final DateTime startedAt;
  final DateTime finishedAt;
  final int added;
  final int updated;
  final int unchanged;
  final int missing;
  final int errors;

  /// Bounded diagnostic text for per-file failures or an aborted scan.
  final String? errorText;
}
