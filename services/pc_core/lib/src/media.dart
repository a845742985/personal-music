import 'dart:io';

/// Safe startup failure while loading the media snapshot. Never contains a path.
class MediaException implements Exception {
  const MediaException(this.message);

  final String message;

  @override
  String toString() => 'MediaException: $message';
}

/// One immutable media snapshot entry served by the probe.
class MediaTrack {
  const MediaTrack({
    required this.id,
    required this.filePath,
    required this.size,
    required this.modified,
    required this.etag,
    required this.contentType,
  });

  /// Track id: the file's base name. Never a full path.
  final String id;

  /// Absolute or relative filesystem path. Never logged or returned in HTTP.
  final String filePath;

  final int size;
  final DateTime modified;

  /// Strong validator derived from the startup file size and mtime.
  final String etag;

  final String contentType;
}

/// Snapshot of the audio files available to `GET /api/stream/<trackId>`.
class TrackRepository {
  TrackRepository._(this._tracks);

  final Map<String, MediaTrack> _tracks;

  static const Map<String, String> _audioContentTypes = <String, String>{
    'mp3': 'audio/mpeg',
    'flac': 'audio/flac',
    'wav': 'audio/wav',
    'ogg': 'audio/ogg',
    'oga': 'audio/ogg',
    'opus': 'audio/ogg',
    'm4a': 'audio/mp4',
    'aac': 'audio/aac',
  };

  int get length => _tracks.length;

  MediaTrack? find(String trackId) => _tracks[trackId];

  /// Loads a snapshot from a directory of known audio files or one audio file.
  ///
  /// Directory mode only admits regular files with a supported audio extension.
  /// Symlinks inside a directory are skipped. Single-file mode admits any
  /// regular file and falls back to application/octet-stream.
  static Future<TrackRepository> load(String mediaPath) async {
    final FileSystemEntityType type;
    try {
      type = await FileSystemEntity.type(mediaPath, followLinks: true);
    } on FileSystemException {
      throw const MediaException('Media path could not be read.');
    }

    if (type == FileSystemEntityType.file) {
      final name = _baseName(mediaPath);
      final extension = _extensionOf(name);
      final contentType =
          _audioContentTypes[extension] ?? 'application/octet-stream';
      final track = await _loadTrack(mediaPath, contentType);
      if (track == null) {
        throw const MediaException('Media file could not be read.');
      }
      return TrackRepository._(<String, MediaTrack>{track.id: track});
    }

    if (type == FileSystemEntityType.directory) {
      final tracks = <String, MediaTrack>{};
      try {
        await for (final entity in Directory(
          mediaPath,
        ).list(followLinks: false)) {
          if (entity is! File) continue;
          final name = _baseName(entity.path);
          final contentType = _audioContentTypes[_extensionOf(name)];
          if (contentType == null) continue;
          final track = await _loadTrack(entity.path, contentType);
          if (track != null) tracks[track.id] = track;
        }
      } on FileSystemException {
        throw const MediaException('Media directory could not be read.');
      }
      if (tracks.isEmpty) {
        throw const MediaException(
          'Media directory contains no supported audio files.',
        );
      }
      return TrackRepository._(Map<String, MediaTrack>.unmodifiable(tracks));
    }

    if (type == FileSystemEntityType.notFound) {
      throw const MediaException('Media path was not found.');
    }
    throw const MediaException(
      'Media path must be a regular file or directory.',
    );
  }

  static Future<MediaTrack?> _loadTrack(
    String filePath,
    String contentType,
  ) async {
    final FileStat stat;
    try {
      stat = await File(filePath).stat();
    } on FileSystemException {
      return null;
    }
    if (stat.type != FileSystemEntityType.file) return null;

    final id = _baseName(filePath);
    final etag =
        '"${stat.modified.microsecondsSinceEpoch.toRadixString(16)}'
        '-${stat.size.toRadixString(16)}"';
    return MediaTrack(
      id: id,
      filePath: filePath,
      size: stat.size,
      modified: stat.modified,
      etag: etag,
      contentType: contentType,
    );
  }

  static String _baseName(String path) =>
      File(path).absolute.uri.pathSegments.last;

  static String _extensionOf(String fileName) {
    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex <= 0 || dotIndex == fileName.length - 1) return '';
    return fileName.substring(dotIndex + 1).toLowerCase();
  }
}
