import 'package:path/path.dart' as p;

import 'upload_models.dart';

/// Audio extensions accepted by uploads, scans and decoding.
const Set<String> supportedUploadAudioExtensions = <String>{
  '.mp3',
  '.flac',
  '.wav',
  '.ape',
  '.opus',
};

final RegExp _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');
final RegExp _uuidV4Pattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);
final RegExp _driveAbsolutePattern = RegExp(r'^[A-Za-z]:[\\/]');
final RegExp _requestIdPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');
const Set<String> _illegalWindowsNameChars = <String>{
  '<',
  '>',
  ':',
  '"',
  '|',
  '?',
  '*',
};

/// Returns [value] lowercased when it is a 64-hex SHA-256 digest, otherwise
/// null.
String? normalizeUploadSha256(String value) {
  final lower = value.toLowerCase();
  return _sha256Pattern.hasMatch(lower) ? lower : null;
}

bool isValidUploadSha256(String value) =>
    _sha256Pattern.hasMatch(value.toLowerCase());

/// Whether [value] is a valid client idempotency key (8-64 chars of
/// [A-Za-z0-9_-]).
bool isValidUploadRequestId(String value) => _requestIdPattern.hasMatch(value);

/// Whether [value] is a lowercase RFC 4122 version 4 UUID.
bool isValidUploadTaskId(String value) => _uuidV4Pattern.hasMatch(value);

/// Whether [value] is an absolute Windows drive path (`C:\\...` / `C:/...`) or
/// a UNC path (`\\\\server\\share...`). Does not validate segments.
bool isWindowsAbsolutePath(String value) {
  if (_driveAbsolutePattern.hasMatch(value)) return true;
  return value.startsWith(r'\\') || value.startsWith('//');
}

bool _hasControlChars(String value) {
  for (final unit in value.codeUnits) {
    if (unit < 0x20 || unit == 0x7f) return true;
  }
  return false;
}

/// Whether a root-relative posix directory is safe to store: `''` (the root
/// itself, allowed when [allowEmpty]) or `a/b` segments without `.`/`..`,
/// backslashes, colons, control characters or Windows-illegal characters.
bool isSafeUploadRelativeDir(String value, {bool allowEmpty = true}) {
  if (value.isEmpty) return allowEmpty;
  if (value.startsWith('/') || value.endsWith('/')) return false;
  if (value.contains(r'\') || _hasControlChars(value)) return false;
  for (final segment in value.split('/')) {
    if (!_isSafeRelativeSegment(segment)) return false;
  }
  return true;
}

/// Whether a root-relative posix target path is safe: non-empty, safe
/// segments, supported audio extension, not inside the incoming directory and
/// not a write-back temporary name.
bool isSafeUploadTargetRelPath(String value) {
  if (!isSafeUploadRelativeDir(value, allowEmpty: false)) return false;
  final segments = value.split('/');
  if (segments.any(
    (segment) => _equalsIgnoreCase(segment, uploadIncomingDirName),
  )) {
    return false;
  }
  final base = segments.last;
  if (_equalsIgnoreCase(base, '.') || _equalsIgnoreCase(base, '..')) {
    return false;
  }
  if (base.toLowerCase().startsWith(writebackTempFilePrefix)) return false;
  return supportedUploadAudioExtensions.contains(
    p.posix.extension(base).toLowerCase(),
  );
}

/// Whether a display file name (already sanitized by PC9-C) is acceptable for
/// storage and display: non-empty, ≤120 code units, no path separators,
/// control characters, Windows-illegal characters, and not `.`/`..` or ending
/// with a dot/space.
bool isSafeUploadDisplayFileName(String value) {
  if (value.isEmpty || value.length > maxUploadFileNameLength) return false;
  if (value == '.' || value == '..') return false;
  if (value.endsWith('.') || value.endsWith(' ')) return false;
  if (_hasControlChars(value)) return false;
  for (final rune in value.runes) {
    final char = String.fromCharCode(rune);
    if (char == '/' ||
        char == r'\' ||
        _illegalWindowsNameChars.contains(char)) {
      return false;
    }
  }
  return true;
}

bool _isSafeRelativeSegment(String segment) {
  if (segment.isEmpty || segment == '.' || segment == '..') return false;
  if (segment.endsWith('.') || segment.endsWith(' ')) return false;
  for (final unit in segment.codeUnits) {
    if (unit < 0x20 || unit == 0x7f) return false;
  }
  for (final rune in segment.runes) {
    final char = String.fromCharCode(rune);
    if (char == '/' ||
        char == r'\' ||
        _illegalWindowsNameChars.contains(char)) {
      return false;
    }
  }
  return true;
}

/// Root-relative posix path of the incoming directory for [destinationRelDir]:
/// `<destination_rel_dir>/.personal-music-incoming` or
/// `.personal-music-incoming` at the root.
String uploadIncomingRelDir(String destinationRelDir) {
  return destinationRelDir.isEmpty
      ? uploadIncomingDirName
      : '$destinationRelDir/$uploadIncomingDirName';
}

/// Root-relative posix path of a task's `.part` file:
/// `<destination_rel_dir>/.personal-music-incoming/<taskId>.part`.
String buildUploadTempRelPath(String destinationRelDir, String taskId) {
  return '${uploadIncomingRelDir(destinationRelDir)}/$taskId.part';
}

/// Whether [relativePath] (root-relative, either separator style) must be
/// skipped by library scans: any path segment equals
/// `.personal-music-incoming` (case-insensitive), or any segment starts with
/// the `.pm-writeback-` temporary prefix.
bool isExcludedUploadMediaPath(String relativePath) {
  final normalized = relativePath.replaceAll(r'\', '/');
  for (final segment in normalized.split('/')) {
    if (segment.isEmpty) continue;
    final lower = segment.toLowerCase();
    if (lower == uploadIncomingDirName) return true;
    if (lower.startsWith(writebackTempFilePrefix)) return true;
  }
  return false;
}

bool _equalsIgnoreCase(String a, String b) =>
    a.toLowerCase() == b.toLowerCase();
