import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/library_prefs.dart';

const AudioUploadInspection rejectedUploadInspection = AudioUploadInspection(
  detectedFormat: null,
  extensionMatches: false,
  playable: false,
  tagsReadable: false,
);

String sha256Hex(List<int> bytes) => crypto.sha256.convert(bytes).toString();

/// Real-filesystem [UploadPlatform] for integration tests. Paths live only
/// under `build/pm-test-tmp`; nothing touches the user's library or profile.
///
/// `inspectUpload` rejects `.part` by extension (like the Rust probe) and
/// accepts the supported audio extensions, so UploadService exercises its
/// documented compatibility path. `fileIdentity` is always null (path
/// fallback), and `probeDirectory` canonicalizes by normalizing the absolute
/// path (no junction resolution; tests use plain temp dirs).
class LocalUploadPlatform implements UploadPlatform {
  LocalUploadPlatform({this.musicDirectory});

  String? musicDirectory;
  final Map<String, UploadDriveKind> _driveKinds = <String, UploadDriveKind>{};
  final Map<String, UploadPlatformError> _probeFailures =
      <String, UploadPlatformError>{};
  final List<String> probeCalls = <String>[];

  void setDriveKind(String path, UploadDriveKind kind) {
    _driveKinds[uploadDirPathKey(path)] = kind;
  }

  void failProbe(String path, UploadPlatformError error) {
    _probeFailures[uploadDirPathKey(path)] = error;
  }

  @override
  Future<DirProbe> probeDirectory(String path) async {
    probeCalls.add(path);
    final key = uploadDirPathKey(path);
    final failure = _probeFailures[key];
    if (failure != null) throw UploadPlatformException(failure);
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
    return DirProbe(
      canonicalPath: normalizeUploadDirPath(p.normalize(p.absolute(path))),
      driveKind: _driveKinds[key] ?? UploadDriveKind.fixed,
      freeBytes: 1 << 30,
    );
  }

  @override
  Future<int> freeBytes(String path) async =>
      (await probeDirectory(path)).freeBytes;

  @override
  Future<FileIdentity?> fileIdentity(String path) async => null;

  @override
  Future<String> sha256File(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      return sha256Hex(bytes);
    } on FileSystemException {
      throw const UploadPlatformException(UploadPlatformError.ioError);
    }
  }

  @override
  Future<MoveNoReplaceResult> moveNoReplace(String src, String dst) async {
    try {
      final existing = await FileSystemEntity.type(dst, followLinks: false);
      if (existing != FileSystemEntityType.notFound) {
        return const MoveNoReplaceResult.alreadyExists();
      }
      await File(src).rename(dst);
      return const MoveNoReplaceResult.moved();
    } on FileSystemException catch (error) {
      return MoveNoReplaceResult.failed(error.osError?.errorCode ?? 0);
    }
  }

  @override
  Future<AudioUploadInspection> inspectUpload(String path) async {
    final extension = p.extension(path).toLowerCase();
    if (!supportedUploadAudioExtensions.contains(extension)) {
      return rejectedUploadInspection;
    }
    return AudioUploadInspection(
      detectedFormat: extension.substring(1),
      extensionMatches: true,
      playable: true,
      tagsReadable: true,
    );
  }

  @override
  Future<String?> knownMusicDirectory() async => musicDirectory;
}

/// Records write-probe calls; can fail all or selected calls (1-based).
class UploadWriteProbeRecorder {
  bool fail = false;
  final Set<int> failOnCalls = <int>{};
  final List<String> calls = <String>[];

  Future<void> call(String canonicalPath) async {
    calls.add(canonicalPath);
    if (fail || failOnCalls.contains(calls.length)) {
      throw const UploadPlatformException(UploadPlatformError.noPermission);
    }
  }
}

/// Test metadata reader: always succeeds and derives a title from the path.
Future<AudioMetadata> uploadUiTestMetadata(
  String absolutePath, {
  required bool includeCover,
}) async {
  return AudioMetadata(
    title: p.basenameWithoutExtension(absolutePath),
    artist: '上传测试',
    album: '测试专辑',
    durationMs: 1000,
    sampleRate: 48000,
    channels: 1,
    bitDepth: 16,
  );
}

/// Synthetic WAV bytes with distinct content per [tag] (valid file header not
/// required: metadata is supplied by [uploadUiTestMetadata]).
Uint8List syntheticUploadBytes(String tag, {int length = 2048}) {
  final bytes = Uint8List(length);
  final header = List<int>.of(tag.codeUnits);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = header.isEmpty ? i % 251 : header[i % header.length];
  }
  bytes[0] = (length & 0xff);
  bytes[1] = ((length >> 8) & 0xff);
  return bytes;
}

int _requestCounter = 0;

String _nextRequestId() {
  _requestCounter++;
  return 'req-ui-int-${_requestCounter.toString().padLeft(4, '0')}';
}

class UploadUiFixture {
  UploadUiFixture({
    required this.temp,
    required this.coversDir,
    required this.store,
    required this.platform,
    required this.probe,
    required this.prefsFile,
    required this.knownMusicDir,
    required this.rootDir,
    required this.root,
    this.dbPath,
  });

  final Directory temp;
  final Directory coversDir;
  final LibraryStore store;
  final LocalUploadPlatform platform;
  final UploadWriteProbeRecorder probe;
  final File prefsFile;
  final Directory knownMusicDir;
  final Directory rootDir;
  final LibraryRoot? root;
  final String? dbPath;

  LibraryPrefsStore prefs() => LibraryPrefsStore(prefsFile);

  String inRoot(String rel) => joinUploadDirPath(root!.path, rel);

  Future<void> dispose() async {
    await store.close();
    if (temp.existsSync()) {
      await temp.delete(recursive: true);
    }
  }
}

/// Creates real temp directories, an optional real SQLite store (in-memory by
/// default) and one music root `library/` with `Uploads/`, `Uploads/Sub Dir/`
/// and an outside directory `other/Inbox/` (with an existing song).
Future<UploadUiFixture> createUploadUiFixture({
  bool persistent = false,
  bool withRoot = true,
  bool prepareUploadsDir = true,
}) async {
  final base = Directory(
    p.join(Directory.current.path, 'build', 'pm-test-tmp'),
  );
  await base.create(recursive: true);
  final temp = await base.createTemp('pm-pc9d-');
  final covers = Directory(p.join(temp.path, 'covers'));
  await covers.create(recursive: true);
  final knownMusic = Directory(p.join(temp.path, 'KnownMusic'));
  await knownMusic.create(recursive: true);
  final prefsFile = File(p.join(temp.path, 'view.json'));
  final platform = LocalUploadPlatform(musicDirectory: knownMusic.path);
  final probe = UploadWriteProbeRecorder();
  final dbPath = persistent ? p.join(temp.path, 'library.sqlite') : null;
  final store = persistent
      ? await LibraryStore.open(
          databasePath: dbPath!,
          coverCacheDir: covers.path,
          uploadPlatform: platform,
          uploadWriteProbe: probe.call,
        )
      : await LibraryStore.openInMemory(
          coverCacheDir: covers.path,
          uploadPlatform: platform,
          uploadWriteProbe: probe.call,
        );
  final rootDir = Directory(p.join(temp.path, 'library'));
  await rootDir.create(recursive: true);
  LibraryRoot? root;
  if (withRoot) {
    root = await store.addRoot(rootDir.path);
    if (prepareUploadsDir) {
      await Directory(p.join(rootDir.path, 'Uploads', 'Sub Dir'))
          .create(recursive: true);
    }
  }
  final other = Directory(p.join(temp.path, 'other', 'Inbox'));
  await other.create(recursive: true);
  return UploadUiFixture(
    temp: temp,
    coversDir: covers,
    store: store,
    platform: platform,
    probe: probe,
    prefsFile: prefsFile,
    knownMusicDir: knownMusic,
    rootDir: rootDir,
    root: root,
    dbPath: dbPath,
  );
}

/// Creates a receiving task under [root]/[relDir] whose `.part` contains the
/// first [offset] bytes of [bytes]; the task declares the full file size and
/// digest. Startup recovery keeps it receiving with the same offset.
Future<UploadTask> seedReceivingTask(
  UploadUiFixture fixture, {
  required LibraryRoot root,
  required String relDir,
  required String fileName,
  required Uint8List bytes,
  required int offset,
  DateTime? expiresAt,
}) async {
  final task = (await fixture.store.createUploadTask(
    requestId: _nextRequestId(),
    fileName: fileName,
    sizeBytes: bytes.length,
    sha256: sha256Hex(bytes),
    destinationRootId: root.id,
    destinationRelDir: relDir,
    expiresAt: expiresAt,
  )).task;
  final incoming = Directory(
    joinUploadDirPath(root.path, relDir.isEmpty ? '' : relDir),
  );
  final incomingDir = Directory(p.join(incoming.path, uploadIncomingDirName));
  await incomingDir.create(recursive: true);
  final part = File(p.join(incomingDir.path, '${task.id}.part'));
  await part.writeAsBytes(bytes.sublist(0, offset), flush: true);
  if (offset > 0) {
    await fixture.store.updateUploadTaskOffset(
      task.id,
      expectedOffset: 0,
      newOffset: offset,
    );
  }
  return (await fixture.store.getUploadTask(task.id))!;
}

/// Creates a merging task whose `.part` holds [bytes] (full size, DB offset =
/// size, persisted target name). [declaredSha] overrides the stored digest
/// (for checksum-failure paths). Does NOT create the final target file.
Future<UploadTask> seedMergingTask(
  UploadUiFixture fixture, {
  required LibraryRoot root,
  required String relDir,
  required String fileName,
  required Uint8List bytes,
  String? declaredSha,
  String? targetRelPath,
}) async {
  final task = (await fixture.store.createUploadTask(
    requestId: _nextRequestId(),
    fileName: fileName,
    sizeBytes: bytes.length,
    sha256: declaredSha ?? sha256Hex(bytes),
    destinationRootId: root.id,
    destinationRelDir: relDir,
  )).task;
  final incoming = Directory(
    joinUploadDirPath(root.path, relDir.isEmpty ? '' : relDir),
  );
  final incomingDir = Directory(p.join(incoming.path, uploadIncomingDirName));
  await incomingDir.create(recursive: true);
  final part = File(p.join(incomingDir.path, '${task.id}.part'));
  await part.writeAsBytes(bytes, flush: true);
  await fixture.store.updateUploadTaskOffset(
    task.id,
    expectedOffset: 0,
    newOffset: bytes.length,
  );
  final prefix = relDir.isEmpty ? '' : '$relDir/';
  return fixture.store.setUploadTaskMerging(
    task.id,
    targetRelPath: targetRelPath ?? '$prefix$fileName',
  );
}
