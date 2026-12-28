import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';

import '../library/library_test_utils.dart';

String testSha256Bytes(List<int> bytes) => sha256.convert(bytes).toString();

int _uuidCounter = 0;

String testUuidV4() {
  _uuidCounter++;
  final h = sha256
      .convert(utf8.encode('tag-test-uuid-$_uuidCounter'))
      .toString();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-4${h.substring(13, 16)}-a${h.substring(17, 20)}-${h.substring(20, 32)}';
}

String testKey(String path) => p.normalize(p.absolute(path)).toLowerCase();

/// Generates a small deterministic JPEG with package:image.
Uint8List makeTestJpeg({int width = 16, int height = 16, int seed = 0}) {
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixelRgb(
        x,
        y,
        (x * 17 + seed * 3) & 0xFF,
        (y * 19 + seed * 5) & 0xFF,
        ((x + y) * 11 + seed * 7) & 0xFF,
      );
    }
  }
  return img.encodeJpg(image, quality: 85);
}

Uint8List makeTestPng({int width = 8, int height = 8, int seed = 0}) {
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixelRgb(
        x,
        y,
        (x * 31 + seed) & 0xFF,
        (y * 37 + seed) & 0xFF,
        seed & 0xFF,
      );
    }
  }
  return img.encodePng(image);
}

Uint8List makeTestWebp({int width = 8, int height = 8, int seed = 0}) {
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixelRgb(
        x,
        y,
        (x * 13 + seed) & 0xFF,
        (y * 23 + seed) & 0xFF,
        (seed * 7) & 0xFF,
      );
    }
  }
  return img.encodeWebP(image, quality: 75);
}

/// Noisy JPEG that stays under 10 MiB as input but re-encodes above 5 MiB at
/// q85 (used for the normalized-output size cap test).
Uint8List makeNoisyJpeg({int size = 2048, int quality = 60}) {
  final image = img.Image(width: size, height: size);
  var seed = 12345;
  final data = image.getBytes(order: img.ChannelOrder.rgb);
  for (var i = 0; i < data.length; i++) {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff;
    data[i] = (seed >> 16) & 0xFF;
  }
  return img.encodeJpg(image, quality: quality);
}

class MutableClock {
  MutableClock(this.now);
  DateTime now;
  void advance(Duration duration) {
    now = now.add(duration);
  }
}

enum FakeReplaceMode {
  normal,
  failLeaveOriginal,
  noOpSuccess,
  throwBeforeAction,
  performThenThrow,
  custom,
}

/// Real-file fake of [TagWritePlatform]. Files are actually copied/moved so
/// recovery tests exercise real hashes, sizes and mtimes; identity and free
/// space are simulated and injectable.
class TagWriteTestPlatform implements TagWritePlatform {
  TagWriteTestPlatform({this.freeBytesValue = 2 * 1024 * 1024 * 1024});

  static const String defaultVolume = '1111111111111111';

  int freeBytesValue;
  bool freeBytesThrows = false;

  bool writable = true;
  bool coverWritable = true;
  bool playable = true;
  bool readable = true;
  String? capabilityReason;
  String? coverReason;
  String format = 'mp3';
  String encodingStatus = 'clean';
  int encodingSuspiciousFrames = 0;
  List<String> fields = List<String>.of(tagEditableFields);
  String? globalCapabilitiesErrorCode;
  TagCapabilities? capabilitiesOverride;
  final Map<String, TagCapabilities> capabilityOverrides =
      <String, TagCapabilities>{};
  final Map<String, String> capabilityErrors = <String, String>{};

  bool identityAvailable = true;
  bool identityThrows = false;
  final Map<String, FileIdentity> identities = <String, FileIdentity>{};
  final Map<String, int> identityCallsByPath = <String, int>{};
  final Map<String, int> identityRotateOnCallByPath = <String, int>{};
  int _identitySeq = 0;

  final Set<String> reparsePaths = <String>{};
  final Set<String> probeFailures = <String>{};
  final Map<String, String> canonicalOverrides = <String, String>{};
  bool probeFailureAll = false;
  final List<String> probeCalls = <String>[];

  final Map<String, int> shaCallsByPath = <String, int>{};
  final Map<String, int> shaFailOnCallByPath = <String, int>{};
  String shaFailCode = 'FS_ERROR';
  int targetShaCalls = 0;

  String? writeTempErrorCode;
  bool writeTempFailAfterWrite = false;
  bool writeTempCreateTempBeforeThrow = false;
  bool writeTempSkipTempFile = false;
  TagWriteTempResult Function(TagWriteTempResult result)?
  writeTempResultMutator;
  Future<void> Function()? afterWriteTempHook;
  int writeTempCalls = 0;
  String? lastSourcePath;
  String? lastTempPath;
  Map<String, String?>? lastChanges;
  TagCoverWrite? lastCoverWrite;

  String? readWrittenCoverErrorCode;
  Future<Uint8List?> Function(String path)? readWrittenCoverOverride;

  FakeReplaceMode replaceMode = FakeReplaceMode.normal;
  int replaceWin32Code = 32;
  String replaceErrorCode = 'ACCESS_DENIED';
  Future<TagReplaceOutcome> Function(String target, String temp, String backup)?
  replaceCustom;
  int replaceCalls = 0;
  final List<String> replaceArgs = <String>[];

  bool rollbackReturnFalse = false;
  bool rollbackThrowsBefore = false;
  bool rollbackThrowsAfter = false;
  String rollbackErrorCode = 'FS_ERROR';
  int rollbackCalls = 0;

  final Map<String, Uint8List?> _coverByPath = <String, Uint8List?>{};
  final Map<String, int> _shaCalls = <String, int>{};

  FileIdentity _defaultIdentity(String path) {
    final h = sha256
        .convert(utf8.encode('default-identity:${testKey(path)}'))
        .toString();
    return FileIdentity(
      volumeSerialHex: defaultVolume,
      fileIdHex: h.substring(0, 32),
    );
  }

  FileIdentity _newIdentity({String? volume}) {
    _identitySeq++;
    final h = sha256
        .convert(utf8.encode('new-identity:$_identitySeq'))
        .toString();
    return FileIdentity(
      volumeSerialHex: volume ?? defaultVolume,
      fileIdHex: h.substring(0, 32),
    );
  }

  @override
  Future<FileIdentity?> fileIdentity(String path) async {
    if (identityThrows) throw const TagWritePlatformException('FS_ERROR');
    if (!identityAvailable) return null;
    final key = testKey(path);
    final call = (identityCallsByPath[key] ?? 0) + 1;
    identityCallsByPath[key] = call;
    final rotateAt = identityRotateOnCallByPath[key];
    if (rotateAt != null && rotateAt == call) {
      final id = _newIdentity();
      identities[key] = id;
      return id;
    }
    return identities[key] ?? _defaultIdentity(path);
  }

  void rotateIdentity(String path, {String? volumeSerialHex}) {
    identities[testKey(path)] = _newIdentity(volume: volumeSerialHex);
  }

  void setCoverBytes(String path, Uint8List? bytes) {
    _coverByPath[testKey(path)] = bytes;
  }

  Future<void> writeExternal(
    String path,
    Uint8List bytes, {
    bool rotateIdentity = true,
    String? volumeSerialHex,
  }) async {
    await File(path).writeAsBytes(bytes, flush: true);
    _coverByPath[testKey(path)] = null;
    if (rotateIdentity) {
      identities[testKey(path)] = _newIdentity(volume: volumeSerialHex);
    }
  }

  @override
  Future<TagCapabilities> capabilities(String path) async {
    final key = testKey(path);
    final errorCode = capabilityErrors[key] ?? globalCapabilitiesErrorCode;
    if (errorCode != null) {
      throw TagWritePlatformException(errorCode);
    }
    final override = capabilityOverrides[key] ?? capabilitiesOverride;
    if (override != null) return override;
    if (FileSystemEntity.typeSync(path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw const TagWritePlatformException(TagWriteErrorCodes.trackMissing);
    }
    return TagCapabilities(
      readable: readable,
      writable: writable,
      playable: playable,
      format: format,
      reason: capabilityReason,
      encodingStatus: encodingStatus,
      encodingSuspiciousFrames: encodingSuspiciousFrames,
      coverWritable: coverWritable,
      coverReason: coverReason,
      fields: List<String>.of(fields),
    );
  }

  @override
  Future<TagWriteTempResult> writeTemp(
    String sourcePath,
    String tempPath,
    TagFieldChanges changes,
    TagCoverWrite cover,
  ) async {
    writeTempCalls++;
    lastSourcePath = sourcePath;
    lastTempPath = tempPath;
    lastChanges = Map<String, String?>.of(changes.changes);
    lastCoverWrite = cover;
    final sourceFile = File(sourcePath);
    if (!sourceFile.existsSync()) {
      throw const TagWritePlatformException('COPY_FAILED');
    }
    final sourceBytes = await sourceFile.readAsBytes();
    final sourceKey = testKey(sourcePath);
    final hasSourceCover = _coverByPath.containsKey(sourceKey);
    final sourceCover = _coverByPath[sourceKey];
    Uint8List? outputCover;
    switch (cover.action) {
      case TagCoverAction.keep:
        outputCover = hasSourceCover ? sourceCover : null;
      case TagCoverAction.remove:
        outputCover = null;
      case TagCoverAction.set:
        final coverPath = cover.coverJpegPath;
        if (coverPath == null || !File(coverPath).existsSync()) {
          throw const TagWritePlatformException('COVER_INVALID');
        }
        outputCover = await File(coverPath).readAsBytes();
    }
    final trailer = utf8.encode(
      '\n|TAGTEST|${_shaCalls.length}|${jsonEncode(<String, Object?>{'job': tempPath, 'changes': Map<String, String?>.of(changes.changes), 'cover': cover.action.name, 'repeat': sha256.convert(utf8.encode(tempPath + jsonEncode(changes.changes))).toString().substring(0, 8)})}',
    );
    final written = Uint8List(sourceBytes.length + trailer.length);
    written.setRange(0, sourceBytes.length, sourceBytes);
    written.setRange(sourceBytes.length, written.length, trailer);
    if (writeTempErrorCode != null && !writeTempFailAfterWrite) {
      if (writeTempCreateTempBeforeThrow) {
        await File(tempPath).writeAsBytes(written, flush: true);
        identities[testKey(tempPath)] = _newIdentity();
      }
      throw TagWritePlatformException(writeTempErrorCode!);
    }
    if (!writeTempSkipTempFile) {
      if (FileSystemEntity.typeSync(tempPath, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw const TagWritePlatformException('ALREADY_EXISTS');
      }
      await File(tempPath).writeAsBytes(written, flush: true);
      identities[testKey(tempPath)] = _newIdentity();
      _coverByPath[testKey(tempPath)] = outputCover;
    }
    if (afterWriteTempHook != null) {
      await afterWriteTempHook!();
    }
    final result = TagWriteTempResult(
      writtenSha256: testSha256Bytes(written),
      sizeBytes: written.length,
      format: format,
      changedFields: changes.changes.keys.toList(),
      coverAction: cover.action.name,
    );
    final finalResult = writeTempResultMutator == null
        ? result
        : writeTempResultMutator!(result);
    if (writeTempErrorCode != null && writeTempFailAfterWrite) {
      throw TagWritePlatformException(writeTempErrorCode!);
    }
    return finalResult;
  }

  @override
  Future<Uint8List?> readWrittenCover(String path) async {
    if (readWrittenCoverErrorCode != null) {
      throw TagWritePlatformException(readWrittenCoverErrorCode!);
    }
    if (readWrittenCoverOverride != null) {
      return readWrittenCoverOverride!(path);
    }
    return _coverByPath[testKey(path)];
  }

  @override
  Future<String> sha256File(String path) async {
    final key = testKey(path);
    final call = (_shaCalls[key] ?? 0) + 1;
    _shaCalls[key] = call;
    shaCallsByPath[key] = call;
    final failAt = shaFailOnCallByPath[key];
    if (failAt != null && failAt == call) {
      throw TagWritePlatformException(shaFailCode);
    }
    final file = File(path);
    if (!await file.exists()) {
      throw const TagWritePlatformException('TRACK_MISSING');
    }
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  @override
  Future<int> freeBytes(String path) async {
    if (freeBytesThrows) throw const TagWritePlatformException('FS_ERROR');
    return freeBytesValue;
  }

  @override
  Future<DirProbe> probeDirectory(String path) async {
    probeCalls.add(path);
    final key = testKey(path);
    if (probeFailureAll || probeFailures.contains(key)) {
      throw const TagWritePlatformException('FS_ERROR');
    }
    return DirProbe(
      canonicalPath: canonicalOverrides[key] ?? p.normalize(p.absolute(path)),
      driveKind: UploadDriveKind.fixed,
      freeBytes: freeBytesValue,
      isReparsePoint: reparsePaths.contains(key),
    );
  }

  Future<void> performReplace(String target, String temp, String backup) async {
    final targetFile = File(target);
    final tempFile = File(temp);
    final backupFile = File(backup);
    if (!targetFile.existsSync() || !tempFile.existsSync()) {
      throw const TagWritePlatformException('REPLACE_FAILED');
    }
    if (backupFile.existsSync()) {
      throw const TagWritePlatformException('BACKUP_EXISTS');
    }
    final targetId = identities[testKey(target)] ?? _defaultIdentity(target);
    final tempId = identities[testKey(temp)] ?? _defaultIdentity(temp);
    final targetCover = _coverByPath[testKey(target)];
    final tempCover = _coverByPath[testKey(temp)];
    await targetFile.rename(backup);
    await tempFile.rename(target);
    identities[testKey(backup)] = targetId;
    identities[testKey(target)] = tempId;
    identities.remove(testKey(temp));
    _coverByPath[testKey(backup)] = targetCover;
    _coverByPath[testKey(target)] = tempCover;
    _coverByPath.remove(testKey(temp));
  }

  Future<void> performRollback(String backup, String target) async {
    final backupFile = File(backup);
    final targetFile = File(target);
    if (!backupFile.existsSync()) {
      throw const TagWritePlatformException('RESTORE_FAILED');
    }
    final backupId = identities[testKey(backup)] ?? _defaultIdentity(backup);
    final backupCover = _coverByPath[testKey(backup)];
    if (targetFile.existsSync()) {
      await targetFile.delete();
    }
    await backupFile.rename(target);
    identities[testKey(target)] = backupId;
    identities.remove(testKey(backup));
    _coverByPath[testKey(target)] = backupCover;
    _coverByPath.remove(testKey(backup));
  }

  @override
  Future<TagReplaceOutcome> replaceTarget(
    String targetPath,
    String tempPath,
    String backupPath,
  ) async {
    replaceCalls++;
    replaceArgs
      ..clear()
      ..addAll(<String>[targetPath, tempPath, backupPath]);
    switch (replaceMode) {
      case FakeReplaceMode.normal:
        await performReplace(targetPath, tempPath, backupPath);
        return const TagReplaceOutcome(succeeded: true, win32Code: 0);
      case FakeReplaceMode.failLeaveOriginal:
        return TagReplaceOutcome(succeeded: false, win32Code: replaceWin32Code);
      case FakeReplaceMode.noOpSuccess:
        return const TagReplaceOutcome(succeeded: true, win32Code: 0);
      case FakeReplaceMode.throwBeforeAction:
        throw TagWritePlatformException(replaceErrorCode);
      case FakeReplaceMode.performThenThrow:
        await performReplace(targetPath, tempPath, backupPath);
        throw TagWritePlatformException(replaceErrorCode);
      case FakeReplaceMode.custom:
        return replaceCustom!(targetPath, tempPath, backupPath);
    }
  }

  @override
  Future<bool> rollback(String backupPath, String targetPath) async {
    rollbackCalls++;
    if (rollbackThrowsBefore) {
      throw TagWritePlatformException(rollbackErrorCode);
    }
    if (rollbackReturnFalse) {
      return false;
    }
    await performRollback(backupPath, targetPath);
    if (rollbackThrowsAfter) {
      throw TagWritePlatformException(rollbackErrorCode);
    }
    return true;
  }
}

class TagWriteTestEnv {
  TagWriteTestEnv._({
    required this.fixture,
    required this.platform,
    required this.service,
    required this.clock,
    required this.stageDir,
    required this.root,
    required this.relativePath,
    required this.targetFile,
    required this.trackId,
    required this.metadata,
    required this.reader,
  });

  final LibraryFixture fixture;
  final TagWriteTestPlatform platform;
  final TagWriteService service;
  final MutableClock clock;
  final Directory stageDir;
  final LibraryRoot root;
  final String relativePath;
  final File targetFile;
  final String trackId;
  final AudioMetadata metadata;
  final FakeMetadataReader reader;

  int _requestCounter = 0;
  int _extraTrackCounter = 0;

  String nextRequestId() =>
      'req-${(++_requestCounter).toString().padLeft(10, '0')}';

  String targetPath() => targetFile.path;

  String parentDir() => targetFile.parent.path;

  Future<int> version() async =>
      (await fixture.store.getTrackFileState(trackId))!.metadataVersion;

  Future<LibraryTrack> track() async =>
      (await fixture.store.getTrack(trackId))!;

  Future<TrackEditSnapshot> snapshot() => service.editSnapshot(trackId);

  Future<List<TagWriteJobRow>> jobs() =>
      fixture.store.runExclusive((tx) => tx.listAllJobs());

  Future<List<CoverStageRow>> stages() =>
      fixture.store.runExclusive((tx) => tx.listCoverStages());

  Future<CoverStageRow?> stage(String stageId) =>
      fixture.store.runExclusive((tx) => tx.readCoverStage(stageId));

  Future<TagWriteJobRow?> job(String jobId) =>
      fixture.store.runExclusive((tx) => tx.findJobById(jobId));

  /// Adds another real scanned track (for tests that need a second valid
  /// track_id / foreign key target).
  Future<LibraryTrack> addTrack({String? relativePath, String? title}) async {
    final rel = relativePath ?? 'extra/track-${++_extraTrackCounter}.mp3';
    if (title != null) {
      reader.metadata[rel] = AudioMetadata(title: title);
    }
    await fixture.writeAudio(rel, length: 32, seed: _extraTrackCounter + 21);
    await fixture.store.rescanRoot(root.id, reader.call);
    return (await fixture.store.listTracks()).firstWhere(
      (t) => t.relativePath == rel,
    );
  }

  Future<CoverStageInfo> makeStage({
    Uint8List? bytes,
    String contentType = 'image/jpeg',
  }) => service.stageCover(bytes ?? makeTestJpeg(seed: 3), contentType);

  TagWriteRequest request({
    String? requestId,
    String? trackId,
    int? baseVersion,
    Map<String, String?> fields = const <String, String?>{},
    TagCoverAction coverAction = TagCoverAction.keep,
    String? stageId,
  }) {
    return TagWriteRequest(
      requestId: requestId ?? nextRequestId(),
      trackId: trackId ?? this.trackId,
      baseVersion: baseVersion ?? 0,
      fields: fields,
      coverAction: coverAction,
      coverStageId: stageId,
    );
  }

  static Future<TagWriteTestEnv> create({
    String relativePath = 'album/song.mp3',
    AudioMetadata? metadata,
    bool withCover = false,
    int fileLength = 64,
    int fileSeed = 7,
    DateTime? now,
    String Function()? jobIdGenerator,
    bool inMemory = true,
    TagWriteServiceHooks? hooks,
  }) async {
    final fixture = await createLibraryFixture(inMemory: inMemory);
    await fixture.writeAudio(relativePath, length: fileLength, seed: fileSeed);
    final coverBytes = withCover
        ? makeTestJpeg(width: 24, height: 24, seed: 9)
        : null;
    final meta =
        metadata ??
        AudioMetadata(
          title: 'Old Title',
          artist: 'Old Artist',
          album: 'Old Album',
          albumArtist: 'Old Album Artist',
          genre: 'Old Genre',
          year: 2001,
          trackNumber: 2,
          discNumber: 1,
          durationMs: 120000,
          sampleRate: 44100,
          channels: 2,
          bitDepth: 16,
          coverBytes: coverBytes,
          coverMime: coverBytes == null ? null : 'image/jpeg',
        );
    final reader = FakeMetadataReader(
      fixture.rootDir,
      metadata: <String, AudioMetadata>{relativePath: meta},
    );
    final root = await fixture.addRoot();
    await fixture.store.rescanRoot(root.id, reader.call);
    final tracks = await fixture.store.listTracks();
    final track = tracks.firstWhere((t) => t.relativePath == relativePath);
    final platform = TagWriteTestPlatform();
    final stageDir = Directory(p.join(fixture.tempDir.path, 'cover_stage'))
      ..createSync(recursive: true);
    final clock = MutableClock(now ?? DateTime.utc(2026, 1, 1, 12, 0, 0));
    final service = TagWriteService(
      store: fixture.store,
      platform: platform,
      coverStageDir: stageDir.path,
      clock: () => clock.now,
      jobIdGenerator: jobIdGenerator,
      hooks: hooks,
    );
    final targetFile = File(fixture.absolutePath(relativePath));
    if (meta.coverBytes != null) {
      platform.setCoverBytes(targetFile.path, meta.coverBytes);
    } else {
      platform.setCoverBytes(targetFile.path, null);
    }
    return TagWriteTestEnv._(
      fixture: fixture,
      platform: platform,
      service: service,
      clock: clock,
      stageDir: stageDir,
      root: root,
      relativePath: relativePath,
      targetFile: targetFile,
      trackId: track.id,
      metadata: meta,
      reader: reader,
    );
  }
}

class SeededTagJob {
  SeededTagJob({
    required this.job,
    required this.request,
    required this.jobId,
    required this.targetPath,
    required this.tempPath,
    required this.backupPath,
    required this.writtenBytes,
    required this.originalBytes,
    required this.writtenSha,
    required this.originalSha,
  });

  final TagWriteJobRow job;
  final TagWriteRequest request;
  final String jobId;
  final String targetPath;
  final String tempPath;
  final String backupPath;
  final Uint8List writtenBytes;
  final Uint8List originalBytes;
  final String writtenSha;
  final String originalSha;
}

/// Seeds a real journal row + files at a chosen checkpoint. Identity columns
/// are left null so recovery uses hash-only classification.
Future<SeededTagJob> seedTagJob(
  TagWriteTestEnv env, {
  required String state,
  Map<String, String?> fields = const <String, String?>{'title': 'Seed Title'},
  TagCoverAction coverAction = TagCoverAction.keep,
  String? coverStageId,
  bool targetWritten = false,
  bool targetDeleted = false,
  Uint8List? targetBytesOverride,
  bool backupPresent = false,
  Uint8List? backupBytesOverride,
  bool tempPresent = false,
  Uint8List? tempBytesOverride,
  String? requestId,
  String? errorCode,
  String? errorMessage,
  DateTime? now,
  bool includeWrittenShaInPreparing = false,
}) async {
  final baseVersion = await env.version();
  final normalized = normalizeTagFieldChanges(fields);
  final request = TagWriteRequest(
    requestId: requestId ?? env.nextRequestId(),
    trackId: env.trackId,
    baseVersion: baseVersion,
    fields: fields,
    coverAction: coverAction,
    coverStageId: coverStageId,
  );
  final fingerprint = tagRequestFingerprint(
    trackId: env.trackId,
    baseVersion: baseVersion,
    normalizedFields: normalized,
    coverAction: coverAction,
    coverStageId: coverStageId,
  );
  final jobId = testUuidV4();
  final tempName = tagTempNameForJob(jobId);
  final backupName = tagBackupNameForJob(jobId);
  final targetPath = env.targetFile.path;
  final parent = env.targetFile.parent.path;
  final tempPath = p.join(parent, tempName);
  final backupPath = p.join(parent, backupName);
  final originalBytes = await env.targetFile.readAsBytes();
  final originalSha = testSha256Bytes(originalBytes);
  final writtenBytes = Uint8List.fromList(<int>[
    ...originalBytes,
    ...utf8.encode('|seed-written|$jobId'),
  ]);
  final writtenSha = testSha256Bytes(writtenBytes);
  final timestamp = now ?? env.clock.now;
  final terminal = tagTerminalJobStates.contains(state);
  String? coverSha;
  if (coverAction == TagCoverAction.set) {
    if (coverStageId == null) {
      throw ArgumentError('coverStageId required for cover set');
    }
    final stage = await env.stage(coverStageId);
    if (stage == null) throw StateError('stage missing');
    coverSha = stage.sha256;
  }
  final job = TagWriteJobRow(
    id: jobId,
    trackId: env.trackId,
    requestId: request.requestId,
    requestFingerprint: fingerprint,
    state: terminal ? state : 'preparing',
    baseVersion: baseVersion,
    targetVersion: baseVersion + 1,
    fieldsJson: encodeTagFieldsJson(normalized),
    coverAction: coverAction.name,
    coverStageId: coverStageId,
    coverSha256: null,
    rootId: env.root.id,
    relativePath: env.relativePath,
    tempName: tempName,
    backupName: backupName,
    originalSha256: originalSha,
    writtenSha256: includeWrittenShaInPreparing && state == 'preparing'
        ? writtenSha
        : null,
    originalVolumeSerialHex: null,
    originalFileIdHex: null,
    finalVolumeSerialHex: null,
    finalFileIdHex: null,
    errorCode: state == 'failed'
        ? (errorCode ?? TagWriteErrorCodes.replaceFailed)
        : (state == 'rolled_back'
              ? (errorCode ?? TagWriteErrorCodes.replaceFailed)
              : errorCode),
    errorMessage: errorMessage,
    recovered: 0,
    createdAt: timestamp,
    updatedAt: timestamp,
    terminalAt: terminal ? timestamp : null,
  );
  await env.fixture.store.runExclusive((tx) async {
    final claimed = await tx.insertJobClaimingStage(job, now: env.clock.now);
    if (!claimed) throw StateError('stage claim failed');
    if (!terminal) {
      if (state == 'replacing' || state == 'rolling_back') {
        final ok = await tx.setJobReplacing(
          jobId,
          writtenSha256: writtenSha,
          coverSha256: coverSha,
          now: env.clock.now,
        );
        if (!ok) throw StateError('setJobReplacing failed');
      }
      if (state == 'rolling_back') {
        final ok = await tx.setJobRollingBack(
          jobId,
          errorCode: errorCode ?? TagWriteErrorCodes.replaceFailed,
          errorMessage: errorMessage ?? 'seeded rolling back',
          now: env.clock.now,
        );
        if (!ok) throw StateError('setJobRollingBack failed');
      }
    }
  });
  // File layout after journal insertion.
  if (backupPresent) {
    await File(
      backupPath,
    ).writeAsBytes(backupBytesOverride ?? originalBytes, flush: true);
    env.platform.identities[testKey(backupPath)] = env.platform._newIdentity();
  }
  if (tempPresent) {
    await File(
      tempPath,
    ).writeAsBytes(tempBytesOverride ?? writtenBytes, flush: true);
    env.platform.identities[testKey(tempPath)] = env.platform._newIdentity();
  }
  if (targetDeleted) {
    if (env.targetFile.existsSync()) await env.targetFile.delete();
  } else if (targetBytesOverride != null) {
    await env.targetFile.writeAsBytes(targetBytesOverride, flush: true);
  } else if (targetWritten) {
    await env.targetFile.writeAsBytes(writtenBytes, flush: true);
  }
  final refreshed = (await env.job(jobId))!;
  return SeededTagJob(
    job: refreshed,
    request: request,
    jobId: jobId,
    targetPath: targetPath,
    tempPath: tempPath,
    backupPath: backupPath,
    writtenBytes: writtenBytes,
    originalBytes: originalBytes,
    writtenSha: writtenSha,
    originalSha: originalSha,
  );
}

/// Inserts a raw journal row for path-validation/recovery tests without
/// deriving temp/backup names.
Future<TagWriteJobRow> seedRawJob(
  TagWriteTestEnv env, {
  String state = 'replacing',
  String? relativePath,
  String? tempName,
  String? backupName,
  String? jobId,
  String? requestId,
  String? rootId,
  String? trackId,
  Map<String, String?> fields = const <String, String?>{'title': 'Hacked'},
  TagCoverAction coverAction = TagCoverAction.keep,
  String? coverStageId,
  String? errorCode,
  DateTime? timestamp,
  String? fieldsJsonOverride,
  String? coverActionOverride,
  int? targetVersionOverride,
  String? originalShaOverride,
  String? requestIdOverrideForValidity,
}) async {
  final id = jobId ?? testUuidV4();
  final now = timestamp ?? env.clock.now;
  final relative = relativePath ?? env.relativePath;
  final normalized = normalizeTagFieldChanges(fields);
  final row = TagWriteJobRow(
    id: id,
    trackId: trackId ?? env.trackId,
    requestId: requestIdOverrideForValidity ?? requestId ?? env.nextRequestId(),
    requestFingerprint: testSha256Bytes(utf8.encode('fingerprint:$id')),
    state: state,
    baseVersion: 1,
    targetVersion: targetVersionOverride ?? 2,
    fieldsJson: fieldsJsonOverride ?? encodeTagFieldsJson(normalized),
    coverAction: coverActionOverride ?? coverAction.name,
    coverStageId: coverStageId,
    coverSha256: null,
    rootId: rootId ?? env.root.id,
    relativePath: relative,
    tempName: tempName ?? tagTempNameForJob(id),
    backupName: backupName ?? tagBackupNameForJob(id),
    originalSha256:
        originalShaOverride ?? testSha256Bytes(utf8.encode('original:$id')),
    writtenSha256: testSha256Bytes(utf8.encode('written:$id')),
    originalVolumeSerialHex: null,
    originalFileIdHex: null,
    finalVolumeSerialHex: null,
    finalFileIdHex: null,
    errorCode: errorCode,
    errorMessage: null,
    recovered: 0,
    createdAt: now,
    updatedAt: now,
    terminalAt: tagTerminalJobStates.contains(state) ? now : null,
  );
  await env.fixture.store.runExclusive((tx) async {
    final ok = await tx.insertJobClaimingStage(row, now: env.clock.now);
    if (!ok) throw StateError('raw job stage claim failed');
  });
  return row;
}

/// Inserts a cover_stage row directly (for cleanup and path-safety tests).
Future<CoverStageRow> seedRawStage(
  TagWriteTestEnv env, {
  String? id,
  String? relPath,
  Uint8List? bytes,
  String? claimedByJobId,
  DateTime? expiresAt,
  String? sha256Override,
  String? mime,
}) async {
  final stageId = id ?? testUuidV4();
  final now = env.clock.now;
  final data = bytes ?? makeTestJpeg(seed: 2);
  final row = CoverStageRow(
    id: stageId,
    sha256: sha256Override ?? testSha256Bytes(data),
    mime: mime ?? 'image/jpeg',
    sizeBytes: data.length,
    relPath: relPath ?? '$stageId.jpg',
    createdAt: now,
    expiresAt: expiresAt ?? now.add(tagCoverStageTtl),
    claimedByJobId: claimedByJobId,
  );
  await env.fixture.store.runExclusive((tx) async {
    await tx.insertCoverStage(row);
  });
  return row;
}
