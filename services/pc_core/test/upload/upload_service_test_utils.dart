import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import 'upload_test_utils.dart';

import '../library/library_test_utils.dart';
import '../support/harness.dart' show FakeClock;
import '../support/sqlite_test_setup.dart';

/// SHA-256 hex of [bytes].
String uploadSha256(List<int> bytes) => sha256.convert(bytes).toString();

/// Deterministic synthetic bytes.
Uint8List uploadBytes(int length, {int seed = 1}) {
  final bytes = Uint8List(length);
  for (var i = 0; i < length; i++) {
    bytes[i] = (seed * 29 + i * 13 + (i ~/ 5) * 7) & 0xff;
  }
  return bytes;
}

/// Default metadata reader for tests. It ignores the (temporary) path so
/// suffix names and task-id part names never leak into tags.
Future<AudioMetadata> defaultUploadMetadataReader(
  String absolutePath, {
  required bool includeCover,
}) async {
  return AudioMetadata(
    title: 'Uploaded Song',
    artist: 'Test Artist',
    album: 'Test Album',
    albumArtist: 'Test Album Artist',
    genre: 'Test Genre',
    year: 2026,
    trackNumber: 3,
    discNumber: 1,
    durationMs: 123000,
    sampleRate: 44100,
    channels: 2,
    bitDepth: 16,
    coverBytes: includeCover
        ? Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6, 7, 8, 9])
        : null,
    coverMime: includeCover ? 'image/png' : null,
  );
}

/// Real-filesystem UploadPlatform for service tests. Hash, move, inspect,
/// identity, free space and known-music lookup are all injectable.
class RealFsUploadPlatform implements UploadPlatform {
  int freeBytesValue = 1 << 30;
  FileIdentity? identity;
  String? musicDirectory;

  /// When set, replaces the real streaming SHA-256 implementation.
  Future<String> Function(String path)? hashOverride;

  /// When set, replaces `moveNoReplace`. A null return falls back to the real
  /// no-overwrite rename.
  Future<MoveNoReplaceResult?> Function(String src, String dst)? moveOverride;

  /// Called before the real rename (for example to create a racing file).
  Future<void> Function(String src, String dst)? beforeMove;

  /// When set, replaces content inspection.
  Future<AudioUploadInspection> Function(String path)? inspectOverride;

  /// When set, forces the reported reparse-point flag per probed path.
  bool Function(String path)? isReparsePointOverride;

  final List<String> movedFromTo = <String>[];
  int inspectCalls = 0;
  int sha256Calls = 0;

  @override
  Future<DirProbe> probeDirectory(String path) async {
    final type = await FileSystemEntity.type(path, followLinks: true);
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
      // Keep the normalized path when the host cannot resolve links.
    }
    return DirProbe(
      canonicalPath: normalizeUploadDirPath(canonical),
      driveKind: UploadDriveKind.fixed,
      freeBytes: freeBytesValue,
      isReparsePoint: isReparsePointOverride?.call(path) ?? false,
    );
  }

  @override
  Future<int> freeBytes(String path) async => freeBytesValue;

  @override
  Future<FileIdentity?> fileIdentity(String path) async => identity;

  @override
  Future<String> sha256File(String path) async {
    sha256Calls += 1;
    final override = hashOverride;
    if (override != null) return override(path);
    final file = File(path);
    if (!await file.exists()) {
      throw const UploadPlatformException(UploadPlatformError.notFound);
    }
    final digest = await sha256.bind(file.openRead()).single;
    return digest.toString();
  }

  @override
  Future<MoveNoReplaceResult> moveNoReplace(
    String srcPath,
    String dstPath,
  ) async {
    final hook = beforeMove;
    if (hook != null) await hook(srcPath, dstPath);
    final override = moveOverride;
    if (override != null) {
      final result = await override(srcPath, dstPath);
      if (result != null) return result;
    }
    final dstType = await FileSystemEntity.type(dstPath, followLinks: false);
    if (dstType != FileSystemEntityType.notFound) {
      return const MoveNoReplaceResult.alreadyExists();
    }
    final srcType = await FileSystemEntity.type(srcPath, followLinks: false);
    if (srcType != FileSystemEntityType.file) {
      return const MoveNoReplaceResult.failed(2);
    }
    try {
      await File(srcPath).rename(dstPath);
      movedFromTo.add('$srcPath -> $dstPath');
      return const MoveNoReplaceResult.moved();
    } on FileSystemException catch (error) {
      final code = error.osError?.errorCode;
      if (code == 17) return const MoveNoReplaceResult.crossVolume();
      if (code == 5 || code == 32) return const MoveNoReplaceResult.denied();
      return MoveNoReplaceResult.failed(code ?? -1);
    }
  }

  @override
  Future<AudioUploadInspection> inspectUpload(String path) async {
    inspectCalls += 1;
    final override = inspectOverride;
    if (override != null) return override(path);
    final ext = p.extension(path).toLowerCase();
    final format = ext.startsWith('.') ? ext.substring(1) : ext;
    const allowed = <String>{'mp3', 'flac', 'wav', 'ape', 'opus'};
    final ok = allowed.contains(format);
    return AudioUploadInspection(
      detectedFormat: ok ? format : null,
      extensionMatches: ok,
      playable: ok,
      tagsReadable: ok,
    );
  }

  @override
  Future<String?> knownMusicDirectory() async => musicDirectory;
}

/// Fixture with a real temporary library, store, real-filesystem platform and
/// an UploadService sharing one controllable clock.
class UploadTestFixture {
  UploadTestFixture._({
    required this.tempDir,
    required this.rootDir,
    required this.coverDir,
    required this.store,
    required this.platform,
    required this.clock,
    required this.root,
    required this.service,
    required this.logs,
    required this.metadataCalls,
  });

  final Directory tempDir;
  final Directory rootDir;
  final Directory coverDir;
  final LibraryStore store;
  final RealFsUploadPlatform platform;
  final FakeClock clock;
  final LibraryRoot root;
  final UploadService service;
  final List<String> logs;
  final List<String> metadataCalls;

  int _requestCounter = 0;

  String absolute(String relativePath) =>
      p.join(rootDir.path, p.joinAll(relativePath.split('/')));

  String nextRequestId() {
    _requestCounter += 1;
    return 'req-${_requestCounter.toString().padLeft(8, '0')}';
  }

  Future<UploadInitResult> init(
    String fileName,
    List<int> bytes, {
    String? requestId,
    String? sha256Hex,
    int? sizeBytes,
  }) {
    return service.init(
      UploadInitRequest(
        requestId: requestId ?? nextRequestId(),
        fileName: fileName,
        size: sizeBytes ?? bytes.length,
        sha256: sha256Hex ?? uploadSha256(bytes),
      ),
    );
  }

  /// init -> chunks -> complete for one task.
  Future<UploadCompleteResult> upload(
    String fileName,
    List<int> bytes, {
    String? requestId,
    int chunkSize = 4 * 1024 * 1024,
  }) async {
    final initResult = await init(fileName, bytes, requestId: requestId);
    expect(initResult.isDuplicate, isFalse, reason: 'unexpected duplicate');
    final task = initResult.task!;
    var offset = 0;
    while (offset < bytes.length) {
      final end = (offset + chunkSize) > bytes.length
          ? bytes.length
          : offset + chunkSize;
      await service.appendChunk(task.id, offset, bytes.sublist(offset, end));
      offset = end;
    }
    return service.complete(task.id);
  }

  Future<void> dispose() async {
    await store.close();
    try {
      await tempDir.delete(recursive: true);
    } on FileSystemException {
      // Best-effort cleanup of the temporary fixture.
    }
  }
}

Future<UploadTestFixture> createUploadTestFixture({
  AudioMetadataReader? metadataReader,
  UploadServiceHooks? hooks,
  RealFsUploadPlatform? platform,
  bool saveUploadDir = false,
  String uploadRelDir = 'Uploads',
}) async {
  configureSqliteForTests();
  final tempDir = await createSafeTestTempDirectory('pc_core_upload_service_');
  final rootDir = Directory(p.join(tempDir.path, 'music'))
    ..createSync(recursive: true);
  final coverDir = Directory(p.join(tempDir.path, 'covers'));
  final effectivePlatform = platform ?? RealFsUploadPlatform();
  final probe = RecordingWriteProbe();
  final environment = testUploadEnvironment(userProfile: tempDir.path);
  final store = await LibraryStore.openInMemory(
    coverCacheDir: coverDir.path,
    uploadPlatform: effectivePlatform,
    uploadWriteProbe: probe.call,
    uploadEnvironment: environment,
  );
  final root = await store.addRoot(rootDir.path);
  if (saveUploadDir) {
    final dir = Directory(p.join(rootDir.path, uploadRelDir))
      ..createSync(recursive: true);
    final plan = await store.saveUploadDir(
      dir.path,
      platform: effectivePlatform,
      writeProbe: probe.call,
      environment: environment,
    );
    expect(plan.error, isNull, reason: 'could not save upload dir');
  }
  final clock = FakeClock(DateTime.utc(2026, 12, 28, 10));
  final logs = <String>[];
  final metadataCalls = <String>[];
  final reader = metadataReader ?? defaultUploadMetadataReader;
  Future<AudioMetadata> wrappedReader(
    String path, {
    required bool includeCover,
  }) {
    metadataCalls.add(path);
    return reader(path, includeCover: includeCover);
  }

  final service = UploadService(
    store: store,
    platform: effectivePlatform,
    metadataReader: wrappedReader,
    writeProbe: probe.call,
    clock: () => clock.now,
    hooks: hooks ?? const UploadServiceHooks(),
    logSink: logs.add,
  );
  final fixture = UploadTestFixture._(
    tempDir: tempDir,
    rootDir: rootDir,
    coverDir: coverDir,
    store: store,
    platform: effectivePlatform,
    clock: clock,
    root: root,
    service: service,
    logs: logs,
    metadataCalls: metadataCalls,
  );
  addTearDown(fixture.dispose);
  return fixture;
}
