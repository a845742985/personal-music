// Shared support for WB-C cross-layer tag write-back integration tests.
//
// Runs against real temporary files, a real file-backed SQLite LibraryStore, a
// real cover cache directory, the real FrbTagWritePlatform (Rust/FRB) wrapped
// by a fault-injecting decorator, and the real TagWriteService. Repository
// fixtures are only ever copied read-only; no real music library is touched.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/pc_metadata_reader.dart';
import 'package:personal_music_pc/src/rust/api/tag_write.dart' as frb_tag;
import 'package:personal_music_pc/tag_write/tag_write_platform_frb.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

/// The five writable allowlist formats with manifest digests.
class WbCFixtureSpec {
  const WbCFixtureSpec({
    required this.fixture,
    required this.format,
    required this.sha256,
  });

  final String fixture;
  final String format;
  final String sha256;

  String get trackName => 'wb_$format';
  String get relativePath => '$trackName.$format';
}

const List<WbCFixtureSpec> wbCFiveFixtures = <WbCFixtureSpec>[
  WbCFixtureSpec(
    fixture: 'tone_44100_stereo.mp3',
    format: 'mp3',
    sha256: 'c362978e788e9bd621115a2e20d1807d41309c13adba12008a0e160e18cca2ab',
  ),
  WbCFixtureSpec(
    fixture: 'tone_44100_stereo.flac',
    format: 'flac',
    sha256: 'ca2def8721f9499f286813fa9732579d46dbbcdd60d53ba5ad0a1e440252aedf',
  ),
  WbCFixtureSpec(
    fixture: 'tone_44100_stereo.wav',
    format: 'wav',
    sha256: '656bfc5aa761a743d01ede1024ed696a7af90178d5d78504afd81d2a1787814c',
  ),
  WbCFixtureSpec(
    fixture: 'tone_44100_stereo.ape',
    format: 'ape',
    sha256: 'fc172a1f2837f6c2164025d108f7d6f5ca5a51db6f53598609cfb27398d71f6a',
  ),
  WbCFixtureSpec(
    fixture: 'tone_48000_stereo.opus',
    format: 'opus',
    sha256: '76d83de3f7d2c360598971309e6c5f81a6b31421517581d0e39e2b7973746be4',
  ),
];

/// A second valid MP3 fixture used as an external on-disk change.
const String wbCExternalMp3Fixture = 'tone_48000_stereo.mp3';
const String wbCExternalMp3Sha256 =
    'edb14f52af7dd3fdb43caa998cc169c779f86e179192beb68619d4512d9db7b4';

WbCFixtureSpec wbCFixtureFor(String format) =>
    wbCFiveFixtures.firstWhere((WbCFixtureSpec spec) => spec.format == format);

String wbCSha256(List<int> bytes) => sha256.convert(bytes).toString();

/// Finds the repository root (fixtures + native crate) by walking up from cwd.
/// When launched from P:\\apps\\pc this resolves to P:\\ because the drive
/// mapping contains the repository root entries.
Directory wbCFindRepoRoot() {
  var dir = Directory.current;
  for (var i = 0; i < 10; i++) {
    final marker = File(p.join(dir.path, 'fixtures', 'audio', 'manifest.json'));
    final crate = Directory(p.join(dir.path, 'native', 'rust_core'));
    if (marker.existsSync() && crate.existsSync()) return dir;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError('repo root with fixtures/audio not found');
}

/// Creates a unique temporary directory. Prefers the task-provided D: bases
/// (the sandboxed test app may not be able to write them, in which case it
/// falls back to `<cwd>/build/pm-test-tmp`). Override the first base with
/// PM_WB_C_TEST_TMP.
Future<Directory> wbCCreateTempDir(String prefix) async {
  final override = Platform.environment['PM_WB_C_TEST_TMP']?.trim();
  final bases = <String>[
    if (override != null && override.isNotEmpty) override,
    r'D:\toolchains\cache\pm-wb-c-test-tmp',
    r'D:\pm-wb-c-test-tmp',
    p.join(Directory.current.path, 'build', 'pm-test-tmp'),
  ];
  for (final base in bases) {
    try {
      final baseDir = Directory(base);
      if (!baseDir.existsSync()) await baseDir.create(recursive: true);
      return await baseDir.createTemp(prefix);
    } on FileSystemException {
      // Not writable from this process; try the next base.
    }
  }
  throw StateError('no writable temp base among: ${bases.join(', ')}');
}

Future<File> wbCCopyFixture(
  Directory repo,
  Directory dest,
  String fixture, {
  String? asName,
}) async {
  final destination = File(p.join(dest.path, asName ?? fixture));
  await File(p.join(repo.path, 'fixtures', 'audio', fixture))
      .copy(destination.path);
  return destination;
}

Future<Uint8List> _readEmbeddedCover(String path) async {
  final result = await frb_tag.readWrittenCover(path: path);
  expect(result.error, isNull, reason: 'native readWrittenCover failed');
  final bytes = result.bytes;
  expect(bytes, isNotNull, reason: 'no embedded cover for fixture');
  return bytes!;
}

/// JPEG cover bytes embedded in the read-only native fixture
/// native/rust_core/tests/fixtures/tagged_cover.flac.
Future<Uint8List> wbCFixtureCoverJpeg(Directory repo) async {
  final bytes = await _readEmbeddedCover(
    p.join(
      repo.path,
      'native',
      'rust_core',
      'tests',
      'fixtures',
      'tagged_cover.flac',
    ),
  );
  expect(bytes.sublist(0, 3), <int>[0xFF, 0xD8, 0xFF]);
  return bytes;
}

/// PNG cover bytes embedded in the read-only native fixture
/// native/rust_core/tests/fixtures/tagged_cover.mp3.
Future<Uint8List> wbCFixtureCoverPng(Directory repo) async {
  final bytes = await _readEmbeddedCover(
    p.join(
      repo.path,
      'native',
      'rust_core',
      'tests',
      'fixtures',
      'tagged_cover.mp3',
    ),
  );
  expect(bytes.sublist(0, 8), <int>[
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
  ]);
  return bytes;
}

Uint8List _syncSafe(int value) => Uint8List.fromList(<int>[
  (value >> 21) & 0x7F,
  (value >> 14) & 0x7F,
  (value >> 7) & 0x7F,
  value & 0x7F,
]);

/// ID3v2.3 tag with one ISO-8859-1 TIT2 frame holding GBK bytes for 中文
/// (D6 D0 CE C4), mirroring native/rust_core/tests/tag_writeback.rs and the
/// existing WB FRB adapter integration test.
Uint8List wbCBuildGbkId3v23Tag() {
  final payload = <int>[0x00, 0xD6, 0xD0, 0xCE, 0xC4];
  final body = <int>[];
  body.addAll('TIT2'.codeUnits);
  body.addAll(<int>[
    (payload.length >> 24) & 0xFF,
    (payload.length >> 16) & 0xFF,
    (payload.length >> 8) & 0xFF,
    payload.length & 0xFF,
  ]);
  body.addAll(<int>[0, 0]);
  body.addAll(payload);
  final tag = <int>[];
  tag.addAll('ID3'.codeUnits);
  tag.addAll(<int>[3, 0, 0]);
  tag.addAll(_syncSafe(body.length));
  tag.addAll(body);
  return Uint8List.fromList(tag);
}

Uint8List wbCStripId3v2(Uint8List bytes) {
  if (bytes.length >= 10 &&
      bytes[0] == 0x49 &&
      bytes[1] == 0x44 &&
      bytes[2] == 0x33) {
    final size =
        ((bytes[6] & 0x7F) << 21) |
        ((bytes[7] & 0x7F) << 14) |
        ((bytes[8] & 0x7F) << 7) |
        (bytes[9] & 0x7F);
    final footer = (bytes[3] == 4 && (bytes[5] & 0x10) != 0) ? 10 : 0;
    final start = 10 + size + footer;
    if (start <= bytes.length) {
      return Uint8List.fromList(bytes.sublist(start));
    }
  }
  return bytes;
}

/// Prepends a GBK-suspicious ID3v2.3 TIT2 frame to the audio frames of a valid
/// MP3 fixture.
Uint8List wbCBuildGbkSuspiciousMp3(Uint8List fixtureBytes) {
  final out = BytesBuilder(copy: false);
  out.add(wbCBuildGbkId3v23Tag());
  out.add(wbCStripId3v2(fixtureBytes));
  return out.toBytes();
}

class WbCMutableClock {
  WbCMutableClock(this.now);

  DateTime now;

  void advance(Duration duration) {
    now = now.add(duration);
  }
}

typedef WbCTempResultMutator = TagWriteTempResult Function(TagWriteTempResult);

/// Fault-injecting decorator over a real [TagWritePlatform]. All file
/// primitives still go to the real platform unless an override simulates a
/// failure; real files/hashes/identities remain the source of truth.
class WbCFaultPlatform implements TagWritePlatform {
  WbCFaultPlatform({TagWritePlatform? inner})
    : inner = inner ?? const FrbTagWritePlatform();

  final TagWritePlatform inner;
  final List<String> calls = <String>[];

  /// When set, writeTemp throws [writeTempFailCode] before delegating. When
  /// [writeTempFailAfterDelegate] is also set it throws after the real temp
  /// file has been written (so the service must clean it up).
  String? writeTempFailCode;
  bool writeTempFailAfterDelegate = false;

  /// Mutates the successful writeTemp result (wrong hash/size/changedFields).
  WbCTempResultMutator? mutateWriteTempResult;

  /// Overrides readWrittenCover (for a cover read-back mismatch).
  Future<Uint8List?> Function(String path)? readWrittenCoverOverride;

  /// Replaces the replaceTarget implementation (fail/no-op/wrong content/etc).
  /// The override can delegate to [inner].
  Future<TagReplaceOutcome> Function(
    String targetPath,
    String tempPath,
    String backupPath,
  )?
  replaceOverride;

  bool rollbackReturnFalse = false;
  String? rollbackThrowCode;

  /// When true, fileIdentity always returns null (degraded filesystem path).
  bool identityReturnsNull = false;

  /// When set, freeBytes returns this value instead of the real volume space.
  int? freeBytesOverride;

  /// Optional hook invoked before writeTemp/replaceTarget (used for delays).
  Future<void> Function(String method)? onEnter;

  int writeTempCalls = 0;
  int replaceCalls = 0;
  int rollbackCalls = 0;

  Future<T> _enter<T>(String method, Future<T> Function() action) async {
    calls.add(method);
    final hook = onEnter;
    if (hook != null) await hook(method);
    return action();
  }

  @override
  Future<TagCapabilities> capabilities(String path) => inner.capabilities(path);

  @override
  Future<TagWriteTempResult> writeTemp(
    String sourcePath,
    String tempPath,
    TagFieldChanges changes,
    TagCoverWrite cover,
  ) {
    return _enter('writeTemp', () async {
      writeTempCalls++;
      if (writeTempFailCode != null && !writeTempFailAfterDelegate) {
        throw TagWritePlatformException(writeTempFailCode!);
      }
      final result = await inner.writeTemp(
        sourcePath,
        tempPath,
        changes,
        cover,
      );
      if (writeTempFailCode != null && writeTempFailAfterDelegate) {
        throw TagWritePlatformException(writeTempFailCode!);
      }
      final mutate = mutateWriteTempResult;
      return mutate == null ? result : mutate(result);
    });
  }

  @override
  Future<Uint8List?> readWrittenCover(String path) {
    calls.add('readWrittenCover');
    final override = readWrittenCoverOverride;
    if (override != null) return override(path);
    return inner.readWrittenCover(path);
  }

  @override
  Future<String> sha256File(String path) => inner.sha256File(path);

  @override
  Future<FileIdentity?> fileIdentity(String path) async {
    if (identityReturnsNull) return null;
    return inner.fileIdentity(path);
  }

  @override
  Future<int> freeBytes(String path) async {
    final override = freeBytesOverride;
    if (override != null) return override;
    return inner.freeBytes(path);
  }

  @override
  Future<DirProbe> probeDirectory(String path) => inner.probeDirectory(path);

  @override
  Future<TagReplaceOutcome> replaceTarget(
    String targetPath,
    String tempPath,
    String backupPath,
  ) {
    return _enter('replaceTarget', () async {
      replaceCalls++;
      final override = replaceOverride;
      if (override != null) {
        return override(targetPath, tempPath, backupPath);
      }
      return inner.replaceTarget(targetPath, tempPath, backupPath);
    });
  }

  @override
  Future<bool> rollback(String backupPath, String targetPath) async {
    calls.add('rollback');
    rollbackCalls++;
    final throwCode = rollbackThrowCode;
    if (throwCode != null) {
      throw TagWritePlatformException(throwCode);
    }
    if (rollbackReturnFalse) return false;
    return inner.rollback(backupPath, targetPath);
  }
}

/// Complete cross-layer environment: temp library + real SQLite/cover cache +
/// real TagWriteService + fault-injectable wrapper over FrbTagWritePlatform.
class WbCEnv {
  WbCEnv._({
    required this.label,
    required this.repoRoot,
    required this.tempDir,
    required this.libraryDir,
    required this.coverDir,
    required this.stageDir,
    required this.databasePath,
    required this.platform,
    required this.clock,
    required this.store,
    required this.service,
    required this.root,
    required this.tracks,
  });

  final String label;
  final Directory repoRoot;
  final Directory tempDir;
  final Directory libraryDir;
  final Directory coverDir;
  final Directory stageDir;
  final String databasePath;
  final WbCFaultPlatform platform;
  final WbCMutableClock clock;
  LibraryStore store;
  TagWriteService service;
  final LibraryRoot root;
  List<LibraryTrack> tracks;
  bool _storeClosed = false;

  static Future<WbCEnv> create({
    required String label,
    List<String> formats = const <String>['mp3'],
    Future<void> Function(WbCEnv env)? beforeScan,
    DateTime? now,
  }) async {
    final repo = wbCFindRepoRoot();
    final tempDir = await wbCCreateTempDir('pm-wb-c-$label-');
    final libraryDir = Directory(p.join(tempDir.path, 'library'))
      ..createSync(recursive: true);
    final coverDir = Directory(p.join(tempDir.path, 'covers'))
      ..createSync(recursive: true);
    final stageDir = Directory(p.join(tempDir.path, 'cover_stage'))
      ..createSync(recursive: true);
    final fixturesDir = Directory(p.join(tempDir.path, 'fixtures'))
      ..createSync(recursive: true);
    final databasePath = p.join(tempDir.path, 'library.sqlite');
    final platform = WbCFaultPlatform();
    final clock = WbCMutableClock(
      (now ?? DateTime.utc(2026, 12, 29, 4, 0, 0)).toUtc(),
    );
    final store = await LibraryStore.open(
      databasePath: databasePath,
      coverCacheDir: coverDir.path,
    );
    var service = TagWriteService(
      store: store,
      platform: platform,
      coverStageDir: stageDir.path,
      clock: () => clock.now,
    );
    for (final format in formats) {
      final spec = wbCFixtureFor(format);
      await wbCCopyFixture(
        repo,
        libraryDir,
        spec.fixture,
        asName: spec.relativePath,
      );
    }
    final root = await store.addRoot(libraryDir.path);
    final env = WbCEnv._(
      label: label,
      repoRoot: repo,
      tempDir: tempDir,
      libraryDir: libraryDir,
      coverDir: coverDir,
      stageDir: stageDir,
      databasePath: databasePath,
      platform: platform,
      clock: clock,
      store: store,
      service: service,
      root: root,
      tracks: const <LibraryTrack>[],
    );
    env.fixturesDir = fixturesDir;
    if (beforeScan != null) await beforeScan(env);
    final summary = await env.scan();
    if (summary.errors != 0) {
      throw StateError('WB-C scan had ${summary.errors} errors');
    }
    env.tracks = await store.listTracks();
    return env;
  }

  /// Scratch directory copy of repository fixtures (not part of the library).
  late Directory fixturesDir;

  LibraryTrack trackFor(String format) => tracks.firstWhere(
    (LibraryTrack track) =>
        p.extension(track.relativePath).toLowerCase() == '.$format',
    orElse: () => throw StateError('no track for format $format'),
  );

  Future<ScanSummary> scan() =>
      store.rescanRoot(root.id, readAudioMetadataWithFrb);

  Future<void> refreshTracks() async {
    tracks = await store.listTracks();
  }

  Future<TagWriteJobRow?> job(String jobId) =>
      store.runExclusive((TagWriteStoreSession tx) => tx.findJobById(jobId));

  Future<TagWriteJobRow?> jobByRequestId(String requestId) =>
      store.runExclusive(
        (TagWriteStoreSession tx) => tx.findJobByRequestId(requestId),
      );

  Future<List<TagWriteJobRow>> jobs() =>
      store.runExclusive((TagWriteStoreSession tx) => tx.listAllJobs());

  Future<List<CoverStageRow>> stages() =>
      store.runExclusive((TagWriteStoreSession tx) => tx.listCoverStages());

  Future<CoverStageRow?> stage(String stageId) => store.runExclusive(
    (TagWriteStoreSession tx) => tx.readCoverStage(stageId),
  );

  Future<Map<String, Object?>> rawTrack(String trackId) async {
    final db = sqlite.sqlite3.open(
      databasePath,
      mode: sqlite.OpenMode.readOnly,
    );
    try {
      final rows = db.select('SELECT * FROM tracks WHERE id = ?', <Object?>[
        trackId,
      ]);
      if (rows.isEmpty) throw StateError('raw track row missing');
      return Map<String, Object?>.from(rows.first);
    } finally {
      db.dispose();
    }
  }

  Future<int> rawCount(String table) async {
    final db = sqlite.sqlite3.open(
      databasePath,
      mode: sqlite.OpenMode.readOnly,
    );
    try {
      final rows = db.select('SELECT COUNT(*) AS n FROM $table');
      return rows.first['n']! as int;
    } finally {
      db.dispose();
    }
  }

  Future<void> rawExecute(String sql, [List<Object?> params = const []]) async {
    final db = sqlite.sqlite3.open(databasePath);
    try {
      db.execute(sql, params);
    } finally {
      db.dispose();
    }
  }

  Future<Uint8List> coverJpeg() => wbCFixtureCoverJpeg(repoRoot);

  Future<Uint8List> coverPng() => wbCFixtureCoverPng(repoRoot);

  Future<Uint8List> fixtureBytes(String fixture) =>
      File(p.join(repoRoot.path, 'fixtures', 'audio', fixture)).readAsBytes();

  /// Canonical path as the real platform's probeDirectory sees it (needed when
  /// seeding journal rows because the service resolves canonical paths).
  Future<String> canonicalTargetPath(LibraryTrack track) async {
    final rootRow = await store.getRoot(track.rootId);
    if (rootRow == null) throw StateError('root missing');
    final rawTarget = p.joinAll(<String>[
      rootRow.path,
      ...track.relativePath.split('/'),
    ]);
    final probe = await platform.probeDirectory(p.dirname(rawTarget));
    return p.normalize(p.join(probe.canonicalPath, p.basename(rawTarget)));
  }

  Future<void> closeStore() async {
    if (_storeClosed) return;
    await store.close();
    _storeClosed = true;
  }

  /// Simulates a process restart: closes the SQLite store and reopens the same
  /// DB/cover directory with a fresh TagWriteService.
  Future<void> reopen({bool recover = false}) async {
    await closeStore();
    store = await LibraryStore.open(
      databasePath: databasePath,
      coverCacheDir: coverDir.path,
    );
    _storeClosed = false;
    service = TagWriteService(
      store: store,
      platform: platform,
      coverStageDir: stageDir.path,
      clock: () => clock.now,
    );
    tracks = await store.listTracks();
    if (recover) await service.recover();
  }

  Future<void> dispose() async {
    if (!_storeClosed) {
      try {
        await store.close();
      } catch (_) {
        // Best-effort cleanup of the fixture store.
      }
      _storeClosed = true;
    }
    try {
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    } on FileSystemException {
      // Best-effort cleanup of the temporary directory.
    }
  }
}

/// A journal row + real files at a seeded checkpoint.
class WbCSeededJob {
  WbCSeededJob({
    required this.jobId,
    required this.requestId,
    required this.request,
    required this.track,
    required this.baseVersion,
    required this.targetPath,
    required this.parentPath,
    required this.tempPath,
    required this.backupPath,
    required this.fields,
    required this.coverAction,
    required this.stage,
    required this.originalBytes,
    required this.originalSha256,
    required this.originalIdentity,
    required this.writeResult,
  });

  final String jobId;
  final String requestId;
  final TagWriteRequest request;
  final LibraryTrack track;
  final int baseVersion;
  final String targetPath;
  final String parentPath;
  final String tempPath;
  final String backupPath;
  final Map<String, String?> fields;
  final TagCoverAction coverAction;
  final CoverStageInfo? stage;
  final Uint8List originalBytes;
  final String originalSha256;
  final FileIdentity? originalIdentity;
  final TagWriteTempResult writeResult;
}

/// Seeds a real journal row at the "replacing" checkpoint: job state is
/// replacing with written/cover hashes, the real temp file was written by the
/// real Rust path, cover cache is materialized, and ReplaceFileW has really
/// swapped target to the written content leaving the original in backup. DB
/// track version is unchanged.
Future<WbCSeededJob> seedWbCReplacingJob(
  WbCEnv env, {
  required LibraryTrack track,
  required String jobId,
  required String requestId,
  Map<String, String?> fields = const <String, String?>{},
  required TagCoverAction coverAction,
  CoverStageInfo? stage,
}) async {
  if (coverAction == TagCoverAction.set && stage == null) {
    throw ArgumentError('stage required for cover set');
  }
  final baseVersion = (await env.store.getTrackFileState(track.id))!
      .metadataVersion;
  final normalized = normalizeTagFieldChanges(fields);
  final stageId = stage?.stageId;
  final fingerprint = tagRequestFingerprint(
    trackId: track.id,
    baseVersion: baseVersion,
    normalizedFields: normalized,
    coverAction: coverAction,
    coverStageId: stageId,
  );
  final targetPath = await env.canonicalTargetPath(track);
  final parentPath = p.dirname(targetPath);
  final tempName = tagTempNameForJob(jobId);
  final backupName = tagBackupNameForJob(jobId);
  final tempPath = p.join(parentPath, tempName);
  final backupPath = p.join(parentPath, backupName);
  final originalBytes = await File(targetPath).readAsBytes();
  final originalSha = wbCSha256(originalBytes);
  final originalIdentity = await env.platform.inner.fileIdentity(targetPath);
  final stamp = env.clock.now.toUtc();
  final TagCoverWrite coverWrite = switch (coverAction) {
    TagCoverAction.keep => const TagCoverWrite.keep(),
    TagCoverAction.remove => const TagCoverWrite.remove(),
    TagCoverAction.set => TagCoverWrite.set(
      p.join(env.stageDir.path, '${stage!.stageId}.jpg'),
    ),
  };
  final result = await env.platform.inner.writeTemp(
    targetPath,
    tempPath,
    TagFieldChanges(normalized),
    coverWrite,
  );
  if (result.writtenSha256 != await env.platform.inner.sha256File(tempPath)) {
    throw StateError('seed writeTemp digest mismatch');
  }
  if (coverAction == TagCoverAction.set) {
    final bytes = await File(p.join(env.stageDir.path, '${stage!.stageId}.jpg'))
        .readAsBytes();
    final stored = await env.store.runExclusive(
      (TagWriteStoreSession tx) => tx.storeCover(bytes, 'image/jpeg'),
    );
    if (stored == null || stored.sha256 != stage.sha256) {
      throw StateError('seed cover cache materialization failed');
    }
  }
  final job = TagWriteJobRow(
    id: jobId,
    trackId: track.id,
    requestId: requestId,
    requestFingerprint: fingerprint,
    state: 'preparing',
    baseVersion: baseVersion,
    targetVersion: baseVersion + 1,
    fieldsJson: encodeTagFieldsJson(normalized),
    coverAction: coverAction.name,
    coverStageId: stageId,
    coverSha256: null,
    rootId: rootOfTrack(track),
    relativePath: track.relativePath,
    tempName: tempName,
    backupName: backupName,
    originalSha256: originalSha,
    writtenSha256: null,
    originalVolumeSerialHex: originalIdentity?.volumeSerialHex,
    originalFileIdHex: originalIdentity?.fileIdHex,
    finalVolumeSerialHex: null,
    finalFileIdHex: null,
    errorCode: null,
    errorMessage: null,
    recovered: 0,
    createdAt: stamp,
    updatedAt: stamp,
    terminalAt: null,
  );
  final seeded = await env.store.runExclusive((TagWriteStoreSession tx) async {
    final claimed = await tx.insertJobClaimingStage(job, now: stamp);
    if (!claimed) return false;
    return tx.setJobReplacing(
      jobId,
      writtenSha256: result.writtenSha256,
      coverSha256: stage?.sha256,
      now: stamp,
    );
  });
  if (!seeded) throw StateError('seed journal checkpoint failed');
  final outcome = await env.platform.inner.replaceTarget(
    targetPath,
    tempPath,
    backupPath,
  );
  if (!outcome.succeeded) {
    throw StateError('seed ReplaceFileW failed: ${outcome.win32Code}');
  }
  if (await env.platform.inner.sha256File(targetPath) != result.writtenSha256) {
    throw StateError('seed target does not hold written content');
  }
  return WbCSeededJob(
    jobId: jobId,
    requestId: requestId,
    request: TagWriteRequest(
      requestId: requestId,
      trackId: track.id,
      baseVersion: baseVersion,
      fields: fields,
      coverAction: coverAction,
      coverStageId: stageId,
    ),
    track: track,
    baseVersion: baseVersion,
    targetPath: targetPath,
    parentPath: parentPath,
    tempPath: tempPath,
    backupPath: backupPath,
    fields: fields,
    coverAction: coverAction,
    stage: stage,
    originalBytes: originalBytes,
    originalSha256: originalSha,
    originalIdentity: originalIdentity,
    writeResult: result,
  );
}

/// The root id of a track row (seeding helper; LibraryTrack already has it).
String rootOfTrack(LibraryTrack track) => track.rootId;

/// Completes checkpoint B for a seeded replacing job: commits the new track
/// metadata and moves the job replacing -> finalizing in one SQLite
/// transaction, leaving target written, backup + stage still present. Text
/// fields must be unchanged by this helper (use cover-only checkpoints); the
/// current sort/search keys are read from the DB so they stay consistent.
Future<void> commitWbCFinalizing(
  WbCEnv env,
  WbCSeededJob seed, {
  required TagCoverAction coverAction,
  CoverStageInfo? stage,
}) async {
  if (coverAction == TagCoverAction.set && stage == null) {
    throw ArgumentError('stage required for cover set');
  }
  final targetPath = seed.targetPath;
  final targetSha = await env.platform.inner.sha256File(targetPath);
  if (targetSha != seed.writeResult.writtenSha256) {
    throw StateError('checkpoint B target is not the written content');
  }
  final track = (await env.store.getTrack(seed.track.id))!;
  final raw = await env.rawTrack(track.id);
  final stat = File(targetPath).statSync();
  final identity = await env.platform.inner.fileIdentity(targetPath);
  final String? coverRel;
  final String? coverMime;
  final String? coverSha;
  switch (coverAction) {
    case TagCoverAction.keep:
      coverRel = track.coverRelPath;
      coverMime = track.coverMime;
      coverSha = track.coverSha256;
    case TagCoverAction.remove:
      coverRel = null;
      coverMime = null;
      coverSha = null;
    case TagCoverAction.set:
      coverRel = '${stage!.sha256}.jpg';
      coverMime = 'image/jpeg';
      coverSha = stage.sha256;
  }
  final now = env.clock.now.toUtc();
  final committed = await env.store.runExclusive(
    (TagWriteStoreSession tx) => tx.commitFinalizing(
      jobId: seed.jobId,
      trackId: track.id,
      baseVersion: seed.baseVersion,
      targetVersion: seed.baseVersion + 1,
      title: track.title,
      artist: track.artist,
      album: track.album,
      genre: track.genre,
      year: track.year,
      trackNumber: track.trackNumber,
      sortTitle: raw['sort_title']! as String,
      sortArtist: raw['sort_artist']! as String,
      sortAlbum: raw['sort_album']! as String,
      searchText: raw['search_text']! as String,
      coverRelPath: coverRel,
      coverMime: coverMime,
      coverSha256: coverSha,
      fileSize: stat.size,
      fileMtimeNs: stat.modified.microsecondsSinceEpoch * 1000,
      contentSha256: targetSha,
      volumeSerialHex: identity?.volumeSerialHex,
      fileIdHex: identity?.fileIdHex,
      finalVolumeSerialHex: identity?.volumeSerialHex,
      finalFileIdHex: identity?.fileIdHex,
      now: now,
    ),
  );
  if (!committed) throw StateError('checkpoint B commitFinalizing failed');
}

/// Inserts a raw journal row for recovery/path/backup branch tests. Derived
/// temp/backup names can be overridden to seed malformed journals.
Future<TagWriteJobRow> seedWbCRawJob(
  WbCEnv env, {
  required String jobId,
  required String requestId,
  required String state,
  required LibraryTrack track,
  Map<String, String?> fields = const <String, String?>{'title': 'Seed'},
  TagCoverAction coverAction = TagCoverAction.keep,
  String? coverStageId,
  String? writtenSha256,
  String? originalSha256,
  String? errorCode,
  String? errorMessage,
  String? relativePathOverride,
  String? tempNameOverride,
  String? backupNameOverride,
  String? requestIdOverride,
  String? fieldsJsonOverride,
  String? coverActionOverride,
  int? targetVersionOverride,
  DateTime? timestamp,
}) async {
  final baseVersion = (await env.store.getTrackFileState(track.id))!
      .metadataVersion;
  final normalized = normalizeTagFieldChanges(fields);
  final stamp = timestamp ?? env.clock.now.toUtc();
  final terminal = tagTerminalJobStates.contains(state);
  final row = TagWriteJobRow(
    id: jobId,
    trackId: track.id,
    requestId: requestIdOverride ?? requestId,
    requestFingerprint: wbCSha256(utf8.encode('fingerprint:$jobId')),
    state: state,
    baseVersion: baseVersion,
    targetVersion: targetVersionOverride ?? baseVersion + 1,
    fieldsJson: fieldsJsonOverride ?? encodeTagFieldsJson(normalized),
    coverAction: coverActionOverride ?? coverAction.name,
    coverStageId: coverStageId,
    coverSha256: null,
    rootId: track.rootId,
    relativePath: relativePathOverride ?? track.relativePath,
    tempName: tempNameOverride ?? tagTempNameForJob(jobId),
    backupName: backupNameOverride ?? tagBackupNameForJob(jobId),
    originalSha256: originalSha256 ?? wbCSha256(utf8.encode('original:$jobId')),
    writtenSha256: writtenSha256,
    originalVolumeSerialHex: null,
    originalFileIdHex: null,
    finalVolumeSerialHex: null,
    finalFileIdHex: null,
    errorCode: errorCode,
    errorMessage: errorMessage,
    recovered: 0,
    createdAt: stamp,
    updatedAt: stamp,
    terminalAt: terminal ? stamp : null,
  );
  final inserted = await env.store.runExclusive(
    (TagWriteStoreSession tx) => tx.insertJobClaimingStage(row, now: stamp),
  );
  if (!inserted) throw StateError('raw journal seed claim failed');
  return row;
}

Future<TagWriteConflictException> wbCExpectConflict(
  Future<Object?> Function() action, {
  String? code,
  String? reason,
}) async {
  try {
    await action();
  } on TagWriteConflictException catch (error) {
    if (code != null) expect(error.code, code, reason: error.toString());
    if (reason != null) expect(error.reason, reason, reason: error.toString());
    return error;
  } catch (error) {
    fail(
      'expected TagWriteConflictException, got ${error.runtimeType}: $error',
    );
  }
  fail('expected TagWriteConflictException');
}

Future<StaleVersionException> wbCExpectStale(
  Future<Object?> Function() action,
) async {
  try {
    await action();
  } on StaleVersionException catch (error) {
    return error;
  } catch (error) {
    fail('expected StaleVersionException, got ${error.runtimeType}: $error');
  }
  fail('expected StaleVersionException');
}

Future<TagWriteIoException> wbCExpectIo(
  Future<Object?> Function() action, {
  String? code,
}) async {
  try {
    await action();
  } on TagWriteIoException catch (error) {
    if (code != null) expect(error.code, code, reason: error.toString());
    return error;
  } catch (error) {
    fail('expected TagWriteIoException, got ${error.runtimeType}: $error');
  }
  fail('expected TagWriteIoException');
}

Future<CoverStageExpiredException> wbCExpectStageExpired(
  Future<Object?> Function() action,
) async {
  try {
    await action();
  } on CoverStageExpiredException catch (error) {
    return error;
  } catch (error) {
    fail(
      'expected CoverStageExpiredException, got ${error.runtimeType}: $error',
    );
  }
  fail('expected CoverStageExpiredException');
}
