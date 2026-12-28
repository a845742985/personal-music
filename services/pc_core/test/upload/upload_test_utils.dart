import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';

/// Pure-Dart upload platform fake for tests. It never touches the filesystem:
/// directories, files, identities, hashes and inspections are registered in
/// memory. Path lookups are case-insensitive and separator-normalized so tests
/// can model Windows semantics on any host.
class FakeUploadPlatform implements UploadPlatform {
  final Map<String, DirProbe> _directories = <String, DirProbe>{};
  final Set<String> _files = <String>{};
  final Map<String, UploadPlatformError> _probeFailures =
      <String, UploadPlatformError>{};
  final Map<String, FileIdentity> _identities = <String, FileIdentity>{};
  final Map<String, String> _hashes = <String, String>{};
  final Map<String, AudioUploadInspection> _inspections =
      <String, AudioUploadInspection>{};
  final Map<String, String> _movedDestinations = <String, String>{};
  final List<String> probeCalls = <String>[];
  String? musicDirectory;
  int defaultFreeBytes = 1024 * 1024 * 1024;

  static String _key(String path) => uploadDirPathKey(path);

  void addDirectory(
    String path, {
    String? canonicalPath,
    UploadDriveKind driveKind = UploadDriveKind.fixed,
    int? freeBytes,
    bool isReparsePoint = false,
    bool noPermission = false,
  }) {
    final key = _key(path);
    if (noPermission) {
      _files.remove(key);
      _directories.remove(key);
      _probeFailures[key] = UploadPlatformError.noPermission;
      return;
    }
    _probeFailures.remove(key);
    _files.remove(key);
    final canonical = normalizeUploadDirPath(canonicalPath ?? path);
    final probe = DirProbe(
      canonicalPath: canonical,
      driveKind: driveKind,
      freeBytes: freeBytes ?? defaultFreeBytes,
      isReparsePoint: isReparsePoint,
    );
    _directories[key] = probe;
    _directories.putIfAbsent(_key(canonical), () => probe);
  }

  void addFile(String path) {
    final key = _key(path);
    _probeFailures.remove(key);
    _directories.remove(key);
    _files.add(key);
  }

  void removeDirectory(String path) {
    final key = _key(path);
    _directories.remove(key);
    _probeFailures.remove(key);
  }

  void failProbe(String path, UploadPlatformError error) {
    final key = _key(path);
    _directories.remove(key);
    _files.remove(key);
    _probeFailures[key] = error;
  }

  void setIdentity(String path, FileIdentity? identity) {
    final key = _key(path);
    if (identity == null) {
      _identities.remove(key);
    } else {
      _identities[key] = identity;
    }
  }

  void setHash(String path, String sha256) {
    _hashes[_key(path)] = sha256;
  }

  void setInspection(String path, AudioUploadInspection inspection) {
    _inspections[_key(path)] = inspection;
  }

  @override
  Future<DirProbe> probeDirectory(String path) async {
    probeCalls.add(path);
    final key = _key(path);
    final failure = _probeFailures[key];
    if (failure != null) throw UploadPlatformException(failure);
    if (_files.contains(key)) {
      throw const UploadPlatformException(UploadPlatformError.notDirectory);
    }
    final directory = _directories[key];
    if (directory == null) {
      throw const UploadPlatformException(UploadPlatformError.notFound);
    }
    return directory;
  }

  @override
  Future<int> freeBytes(String path) async {
    final probe = await probeDirectory(path);
    return probe.freeBytes;
  }

  @override
  Future<FileIdentity?> fileIdentity(String path) async =>
      _identities[_key(path)];

  @override
  Future<String> sha256File(String path) async {
    final hash = _hashes[_key(path)];
    if (hash == null) {
      throw const UploadPlatformException(UploadPlatformError.unsupported);
    }
    return hash;
  }

  @override
  Future<MoveNoReplaceResult> moveNoReplace(
    String srcPath,
    String dstPath,
  ) async {
    final destinationKey = _key(dstPath);
    if (_files.contains(destinationKey) ||
        _directories.containsKey(destinationKey) ||
        _movedDestinations.containsKey(destinationKey)) {
      return const MoveNoReplaceResult.alreadyExists();
    }
    final sourceKey = _key(srcPath);
    final knownSource =
        _files.contains(sourceKey) || _movedDestinations.containsKey(sourceKey);
    if (!knownSource) return const MoveNoReplaceResult.failed(2);
    _movedDestinations[destinationKey] = sourceKey;
    return const MoveNoReplaceResult.moved();
  }

  @override
  Future<AudioUploadInspection> inspectUpload(String path) async {
    return _inspections[_key(path)] ??
        const AudioUploadInspection(
          detectedFormat: null,
          extensionMatches: false,
          playable: false,
          tagsReadable: false,
        );
  }

  @override
  Future<String?> knownMusicDirectory() async => musicDirectory;
}

/// Real-filesystem probe for tests that need to create default directories in
/// a temporary folder (never in the user profile). Only probeDirectory and
/// knownMusicDirectory are real; the rest is inherited from the fake.
class TestFsUploadPlatform extends FakeUploadPlatform {
  @override
  Future<DirProbe> probeDirectory(String path) async {
    probeCalls.add(path);
    final FileSystemEntityType type;
    try {
      type = await FileSystemEntity.type(path, followLinks: true);
    } on FileSystemException {
      throw const UploadPlatformException(UploadPlatformError.noPermission);
    }
    if (type == FileSystemEntityType.notFound) {
      throw const UploadPlatformException(UploadPlatformError.notFound);
    }
    if (type != FileSystemEntityType.directory) {
      throw const UploadPlatformException(UploadPlatformError.notDirectory);
    }
    var canonical = p.normalize(p.absolute(path));
    try {
      canonical = await Directory(path).resolveSymbolicLinks();
    } on FileSystemException {
      // Keep the normalized path when the platform cannot resolve links.
    }
    return DirProbe(
      canonicalPath: normalizeUploadDirPath(canonical),
      driveKind: UploadDriveKind.fixed,
      freeBytes: 1 << 30,
    );
  }
}

/// Fake write probe that records canonical paths and can fail on demand.
class RecordingWriteProbe {
  RecordingWriteProbe({this.fail = false});

  bool fail;
  final List<String> calls = <String>[];

  Future<void> call(String canonicalPath) async {
    calls.add(canonicalPath);
    if (fail) {
      throw const UploadPlatformException(UploadPlatformError.noPermission);
    }
  }
}

/// Deterministic Windows-like environment for directory validation tests.
Map<String, String> testUploadEnvironment({
  String userProfile = r'C:\Users\Alice',
  String systemDrive = 'C:',
  String? oneDrive,
  String? oneDriveConsumer,
  String? oneDriveCommercial,
}) {
  return <String, String>{
    'SystemDrive': systemDrive,
    'SystemRoot': '$systemDrive\\Windows',
    'ProgramFiles': '$systemDrive\\Program Files',
    'ProgramFiles(x86)': '$systemDrive\\Program Files (x86)',
    'ProgramData': '$systemDrive\\ProgramData',
    'USERPROFILE': userProfile,
    'OneDrive': ?oneDrive,
    'OneDriveConsumer': ?oneDriveConsumer,
    'OneDriveCommercial': ?oneDriveCommercial,
  };
}

LibraryRoot testRoot(
  String id,
  String path, {
  String kind = libraryRootKindMusic,
  DateTime? createdAt,
}) {
  return LibraryRoot(
    id: id,
    path: path,
    createdAt: createdAt ?? DateTime.utc(2026, 1, 1),
    kind: kind,
  );
}
