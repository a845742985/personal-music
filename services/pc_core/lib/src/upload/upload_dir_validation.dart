import 'dart:io';

import '../library/ids.dart';
import '../library/models.dart';
import 'upload_models.dart';
import 'upload_platform.dart';

/// Default write-access probe: creates and deletes an empty
/// `.personal-music-probe-<uuid>` file in [canonicalPath]. Throws
/// [UploadPlatformException] with [UploadPlatformError.noPermission] on any
/// filesystem failure. Only used by validation/save/ensure-default, never by
/// read-only settings lookups. Tests inject a fake through [UploadWriteProbe].
Future<void> defaultUploadWriteProbe(String canonicalPath) async {
  final separator = canonicalPath.contains(r'\')
      ? r'\'
      : Platform.pathSeparator;
  final trimmed = canonicalPath.endsWith(r'\') || canonicalPath.endsWith('/')
      ? canonicalPath.substring(0, canonicalPath.length - 1)
      : canonicalPath;
  final probe = File(
    '$trimmed$separator.personal-music-probe-${generateUuidV4()}',
  );
  try {
    await probe.writeAsBytes(const <int>[], flush: true);
  } on FileSystemException catch (error) {
    throw UploadPlatformException(
      UploadPlatformError.noPermission,
      osErrorCode: error.osError?.errorCode,
    );
  }
  try {
    await probe.delete();
  } on FileSystemException catch (error) {
    throw UploadPlatformException(
      UploadPlatformError.noPermission,
      osErrorCode: error.osError?.errorCode,
    );
  }
}

/// Normalizes a Windows directory path for comparisons: strips `\\\\?\\` / `\\\\.\\`
/// prefixes, unifies separators to backslash, collapses repeated separators
/// (preserving the two-character UNC prefix), keeps the trailing backslash of
/// a drive root (`C:\\`) and drops trailing separators everywhere else.
/// Case is preserved.
String normalizeUploadDirPath(String path) {
  var value = path.trim();
  if (value.startsWith(r'\\?\UNC\')) {
    value = '\\\\${value.substring(8)}';
  } else if (value.startsWith(r'\\?\')) {
    value = value.substring(4);
  } else if (value.startsWith(r'\\.\')) {
    value = value.substring(4);
  }
  value = value.replaceAll('/', r'\');
  final isUnc = value.startsWith(r'\\');
  var body = isUnc ? value.substring(2) : value;
  body = body.replaceAll(RegExp(r'\\+'), r'\');
  body = body.replaceFirst(RegExp(r'^\\+'), '');
  var result = isUnc ? '\\\\$body' : body;
  while (result.length > 1 && result.endsWith(r'\')) {
    if (RegExp(r'^[A-Za-z]:\\$').hasMatch(result)) break;
    result = result.substring(0, result.length - 1);
  }
  return result;
}

/// Case-folded key used to compare upload/library paths (the PC is Windows).
String uploadDirPathKey(String path) =>
    normalizeUploadDirPath(path).toLowerCase();

/// Joins [relDir] (posix, may be empty) onto [rootPath] for display or
/// filesystem use. Windows-style roots use backslash separators.
String joinUploadDirPath(String rootPath, String relDir) {
  if (relDir.isEmpty) return rootPath;
  final usesBackslash =
      rootPath.contains(r'\') ||
      RegExp(r'^[A-Za-z]:').hasMatch(rootPath) ||
      rootPath.startsWith('//');
  final separator = usesBackslash ? r'\' : Platform.pathSeparator;
  final suffix = relDir.split('/').join(separator);
  if (rootPath.endsWith(r'\') || rootPath.endsWith('/')) {
    return '$rootPath$suffix';
  }
  return '$rootPath$separator$suffix';
}

/// Whether [childPath] equals or is a descendant of [parentPath] after
/// Windows-path normalization and case folding.
bool isUploadDirPathWithinOrEqual(String parentPath, String childPath) {
  return _keyWithinOrEqual(
    uploadDirPathKey(parentPath),
    uploadDirPathKey(childPath),
  );
}

bool _keyWithinOrEqual(String parentKey, String childKey) {
  if (parentKey == childKey) return true;
  final prefix = parentKey.endsWith(r'\') ? parentKey : '$parentKey\\';
  return childKey.startsWith(prefix);
}

bool _keyStrictlyWithin(String parentKey, String childKey) =>
    parentKey != childKey && _keyWithinOrEqual(parentKey, childKey);

List<String> _segments(String normalized) {
  final isUnc = normalized.startsWith(r'\\');
  final body = isUnc ? normalized.substring(2) : normalized;
  return body
      .split(r'\')
      .where((segment) => segment.isNotEmpty)
      .toList(growable: false);
}

bool _isDiskRoot(String normalized) {
  if (RegExp(r'^[A-Za-z]:\\?$').hasMatch(normalized)) return true;
  if (normalized.startsWith(r'\\')) return _segments(normalized).length == 2;
  return false;
}

bool _isUnc(String normalized) => normalized.startsWith(r'\\');

String _relativePosix(String childNormalized, String parentNormalized) {
  final parentSegments = _segments(parentNormalized);
  final childSegments = _segments(childNormalized);
  if (childSegments.length <= parentSegments.length) return '';
  return childSegments.sublist(parentSegments.length).join('/');
}

bool _containsControl(String value) {
  for (final unit in value.codeUnits) {
    if (unit < 0x20 || unit == 0x7f) return true;
  }
  return false;
}

bool _containsIllegalSegmentChar(String value) {
  for (final unit in value.codeUnits) {
    if (unit < 0x20 || unit == 0x7f) return true;
  }
  for (final rune in value.runes) {
    final char = String.fromCharCode(rune);
    if (char == '<' ||
        char == '>' ||
        char == ':' ||
        char == '"' ||
        char == '|' ||
        char == '?' ||
        char == '*') {
      return true;
    }
  }
  return false;
}

UploadDirError? _validateRawPath(String rawPath) {
  final path = rawPath.trim();
  if (path.isEmpty || _containsControl(path)) return UploadDirError.invalidPath;
  final isDrive = RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path);
  final isUnc = !isDrive && (path.startsWith(r'\\') || path.startsWith('//'));
  if (!isDrive && !isUnc) return UploadDirError.invalidPath;
  if (isUnc) {
    if (path.startsWith(r'\\?\') ||
        path.startsWith(r'\\.\') ||
        path.startsWith('//?/') ||
        path.startsWith('//./')) {
      return UploadDirError.invalidPath;
    }
  }
  final body = isDrive ? path.substring(2) : path.substring(2);
  final segments = body
      .split(RegExp(r'[\\/]+'))
      .where((segment) => segment.isNotEmpty)
      .toList(growable: false);
  if (isUnc && segments.length < 2) return UploadDirError.invalidPath;
  for (final segment in segments) {
    if (segment == '.' || segment == '..') return UploadDirError.invalidPath;
    if (_containsIllegalSegmentChar(segment)) return UploadDirError.invalidPath;
  }
  return null;
}

UploadDirError? _validateCanonicalPath(String normalized) {
  if (normalized.isEmpty || _containsControl(normalized)) {
    return UploadDirError.invalidPath;
  }
  final isDrive = RegExp(r'^[A-Za-z]:\\').hasMatch(normalized);
  final isUnc = normalized.startsWith(r'\\');
  if (!isDrive && !isUnc) return UploadDirError.invalidPath;
  if (isUnc && _segments(normalized).length < 2) {
    return UploadDirError.invalidPath;
  }
  final segments = _segments(normalized);
  if (segments.isEmpty) return UploadDirError.invalidPath;
  for (var index = 0; index < segments.length; index++) {
    final segment = segments[index];
    if (segment == '.' || segment == '..') return UploadDirError.invalidPath;
    final checked = isDrive && index == 0 ? segment.substring(2) : segment;
    if (_containsIllegalSegmentChar(checked)) return UploadDirError.invalidPath;
  }
  return null;
}

UploadDirError _mapPlatformError(UploadPlatformError error) {
  switch (error) {
    case UploadPlatformError.notFound:
      return UploadDirError.notExists;
    case UploadPlatformError.notDirectory:
      return UploadDirError.notDirectory;
    case UploadPlatformError.noPermission:
      return UploadDirError.noPermission;
    case UploadPlatformError.invalidPath:
      return UploadDirError.invalidPath;
    case UploadPlatformError.ioError:
    case UploadPlatformError.unsupported:
      return UploadDirError.noPermission;
  }
}

String _driveOnly(String? value) {
  final trimmed = value?.trim();
  if (trimmed == null || trimmed.isEmpty) return 'C:';
  if (RegExp(r'^[A-Za-z]:').hasMatch(trimmed)) return trimmed.substring(0, 2);
  return 'C:';
}

bool _sameOrUnderEnv({required String canonicalKey, required String rawPath}) {
  final normalized = normalizeUploadDirPath(rawPath);
  if (normalized.isEmpty) return false;
  if (!RegExp(r'^[A-Za-z]:\\').hasMatch(normalized) &&
      !normalized.startsWith(r'\\')) {
    return false;
  }
  final ownerKey = uploadDirPathKey(normalized);
  if (ownerKey == canonicalKey) return true;
  if (_keyStrictlyWithin(ownerKey, canonicalKey)) return true;
  return canonicalKey == ownerKey;
}

class _ResolvedRoot {
  const _ResolvedRoot({
    required this.root,
    required this.canonicalPath,
    required this.key,
  });

  final LibraryRoot root;
  final String canonicalPath;
  final String key;
}

/// Validates a candidate upload directory against [roots] and the injected
/// [UploadPlatform] (design §4.2). Pure: never writes the database or creates
/// directories; only the injected write probe touches the directory.
class UploadDirValidator {
  UploadDirValidator({
    required this.platform,
    required List<LibraryRoot> roots,
    Map<String, String>? environment,
    UploadWriteProbe? writeProbe,
    this.maxCanonicalPathLength = maxUploadCanonicalDirLength,
  }) : roots = List<LibraryRoot>.unmodifiable(roots),
       environment = environment ?? Platform.environment,
       writeProbe = writeProbe ?? defaultUploadWriteProbe;

  final UploadPlatform platform;
  final List<LibraryRoot> roots;
  final Map<String, String> environment;
  final UploadWriteProbe writeProbe;
  final int maxCanonicalPathLength;

  /// Validates [rawPath]. Order of checks: raw path shape → platform probe
  /// (canonical path/existence/type) → disk-root and system-protected
  /// rejections → canonical length → root reuse/ancestor → write probe →
  /// warnings. Disk-root/protected checks intentionally run before root
  /// comparison so they can never be bypassed by an existing root.
  Future<UploadDirPlan> validateAndPlan(String rawPath) async {
    if (_validateRawPath(rawPath) != null) {
      return const UploadDirPlan.error(UploadDirError.invalidPath);
    }
    final trimmed = rawPath.trim();
    final DirProbe probe;
    try {
      probe = await platform.probeDirectory(trimmed);
    } on UploadPlatformException catch (error) {
      return UploadDirPlan.error(_mapPlatformError(error.error));
    } catch (_) {
      return const UploadDirPlan.error(UploadDirError.noPermission);
    }
    final canonical = normalizeUploadDirPath(probe.canonicalPath);
    final shapeError = _validateCanonicalPath(canonical);
    if (shapeError != null) {
      return UploadDirPlan.error(shapeError);
    }
    if (_isDiskRoot(canonical)) {
      return UploadDirPlan.error(
        UploadDirError.diskRoot,
        canonicalPath: canonical,
      );
    }
    if (_isSystemProtected(canonical)) {
      return UploadDirPlan.error(
        UploadDirError.systemProtected,
        canonicalPath: canonical,
      );
    }
    if (canonical.length > maxCanonicalPathLength) {
      return UploadDirPlan.error(
        UploadDirError.invalidPath,
        canonicalPath: canonical,
      );
    }

    final resolvedRoots = await _resolveRoots();
    final canonicalKey = uploadDirPathKey(canonical);
    _ResolvedRoot? bestRoot;
    for (final root in resolvedRoots) {
      if (!_keyWithinOrEqual(root.key, canonicalKey)) continue;
      if (bestRoot == null || root.key.length > bestRoot.key.length) {
        bestRoot = root;
      }
    }

    final UploadDirKind kind;
    String? rootId;
    var relativeDir = '';
    if (bestRoot != null) {
      kind = UploadDirKind.insideRoot;
      rootId = bestRoot.root.id;
      relativeDir = _relativePosix(canonical, bestRoot.canonicalPath);
    } else {
      for (final root in resolvedRoots) {
        if (_keyStrictlyWithin(canonicalKey, root.key)) {
          return UploadDirPlan.error(
            UploadDirError.ancestorOfRoot,
            canonicalPath: canonical,
          );
        }
      }
      kind = UploadDirKind.newRoot;
    }

    try {
      await writeProbe(canonical);
    } catch (_) {
      return UploadDirPlan.error(
        UploadDirError.noPermission,
        canonicalPath: canonical,
      );
    }

    return UploadDirPlan(
      kind: kind,
      rootId: rootId,
      canonicalPath: canonical,
      relativeDir: relativeDir,
      warnings: _warnings(probe, canonical),
      error: null,
    );
  }

  Future<List<_ResolvedRoot>> _resolveRoots() async {
    final result = <_ResolvedRoot>[];
    for (final root in roots) {
      var canonical = normalizeUploadDirPath(root.path);
      try {
        final probe = await platform.probeDirectory(root.path);
        final probed = normalizeUploadDirPath(probe.canonicalPath);
        if (probed.isNotEmpty) canonical = probed;
      } on UploadPlatformException {
        // An unavailable root is compared by its stored path; a candidate
        // inside it could not exist anyway and rejection still applies.
      } catch (_) {
        // Best-effort fallback to the stored path.
      }
      result.add(
        _ResolvedRoot(
          root: root,
          canonicalPath: canonical,
          key: uploadDirPathKey(canonical),
        ),
      );
    }
    return result;
  }

  bool _isSystemProtected(String canonical) {
    final key = uploadDirPathKey(canonical);
    final env = environment;
    final systemDrive = _driveOnly(env['SystemDrive']);
    final systemRoot = env['SystemRoot'] ?? '$systemDrive\\Windows';
    final programFiles = env['ProgramFiles'] ?? '$systemDrive\\Program Files';
    final programFilesX86 =
        env['ProgramFiles(x86)'] ?? '$systemDrive\\Program Files (x86)';
    final programData = env['ProgramData'] ?? '$systemDrive\\ProgramData';
    final userProfile = env['USERPROFILE']?.trim();
    final systemUsers = '$systemDrive\\Users';

    final protectedTrees = <String>[
      systemRoot,
      programFiles,
      programFilesX86,
      programData,
      if (userProfile != null && userProfile.isNotEmpty)
        joinUploadDirPath(userProfile, 'AppData'),
    ];
    for (final tree in protectedTrees) {
      final normalized = normalizeUploadDirPath(tree);
      if (normalized.isEmpty) continue;
      if (_sameOrUnderEnv(canonicalKey: key, rawPath: normalized)) return true;
    }

    if (userProfile != null && userProfile.isNotEmpty) {
      if (uploadDirPathKey(userProfile) == key) return true;
    }
    final systemUsersKey = uploadDirPathKey(systemUsers);
    if (key == systemUsersKey) return true;
    final usersPrefix = '$systemUsersKey\\';
    if (key.startsWith(usersPrefix)) {
      final rest = key.substring(usersPrefix.length).split(r'\');
      // Any user profile root itself.
      if (rest.length == 1 && rest.single.isNotEmpty) return true;
      // Any user's AppData subtree.
      if (rest.length >= 2 && rest[1] == 'appdata') return true;
    }

    // Standard protected folders directly under any drive root, plus the
    // recycle bin and System Volume Information subtrees.
    final segments = _segments(canonical);
    if (segments.length >= 2) {
      final rootChild = segments[1].toLowerCase();
      if (rootChild == 'program files' ||
          rootChild == 'program files (x86)' ||
          rootChild == 'programdata' ||
          rootChild == 'windows' ||
          rootChild == r'$recycle.bin' ||
          rootChild == 'system volume information') {
        return true;
      }
    }
    return false;
  }

  Set<UploadDirWarning> _warnings(DirProbe probe, String canonical) {
    final warnings = <UploadDirWarning>{};
    if (probe.driveKind == UploadDriveKind.removable) {
      warnings.add(UploadDirWarning.removable);
    }
    if (probe.driveKind == UploadDriveKind.remote || _isUnc(canonical)) {
      warnings.add(UploadDirWarning.unc);
    }
    final canonicalKey = uploadDirPathKey(canonical);
    for (final name in const <String>[
      'OneDrive',
      'OneDriveConsumer',
      'OneDriveCommercial',
    ]) {
      final raw = environment[name]?.trim();
      if (raw == null || raw.isEmpty) continue;
      if (_sameOrUnderEnv(canonicalKey: canonicalKey, rawPath: raw)) {
        warnings.add(UploadDirWarning.cloud);
        break;
      }
    }
    return warnings;
  }
}
