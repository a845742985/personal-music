// Support for the PC12 real OS process-kill recovery drill.
//
// This harness runs against real temporary files, a real file-backed SQLite
// LibraryStore, the real FrbTagWritePlatform / FrbUploadPlatform (Rust/FRB),
// the real TagWriteService and the real UploadService. Repository fixtures
// are copied read-only. Child phases terminate themselves with
// Process.killPid(Process.pid, ProcessSignal.sigterm) (TerminateProcess on
// Windows) inside a checkpoint hook; recover phases run in a fresh process.
//
// All scenarios are gated by PM_KILL_DRILL=1; see
// scripts/pc-kill-recovery-drill.ps1 for the orchestrator.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
// UploadInitRequest lives in pm_contract and reaches apps/pc transitively via
// pc_core; this drill is test-only, so the direct import is intentional.
// ignore: depend_on_referenced_packages
import 'package:pm_contract/pm_contract.dart' show UploadInitRequest;
import 'package:personal_music_pc/pc_metadata_reader.dart';
import 'package:personal_music_pc/src/rust/api/tag_write.dart' as frb_tag;
import 'package:personal_music_pc/tag_write/tag_write_platform_frb.dart';
import 'package:personal_music_pc/upload/upload_platform_frb.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

const String drillGateVariable = 'PM_KILL_DRILL';
const String drillScenarioVariable = 'PM_KILL_DRILL_SCENARIO';
const String drillPhaseVariable = 'PM_KILL_DRILL_PHASE';
const String drillRootVariable = 'PM_KILL_DRILL_ROOT';

const String drillScenarioWbA = 'wb-a';
const String drillScenarioWbB = 'wb-b';
const String drillScenarioUploadFinal = 'upload-final';
const String drillScenarioUploadChunk = 'upload-chunk';
const String drillScenarioBaseline = 'baseline';
const String drillScenarioLock = 'lock';

const String drillPhaseChild = 'child';
const String drillPhaseRecover = 'recover';
const String drillPhaseRun = 'run';

const String drillTargetRelativePath = 'wb_mp3.mp3';
const String drillUploadFileName = 'kill-upload.mp3';
const int drillChunkLength = 8000;
const String drillUploadSourceFixture = 'tone_48000_stereo.mp3';

/// Reads the drill gate/selection from the process environment.
class DrillConfig {
  const DrillConfig({
    required this.enabled,
    required this.scenario,
    required this.phase,
    required this.rootPath,
  });

  final bool enabled;
  final String scenario;
  final String phase;
  final String rootPath;

  static bool get gatedOn =>
      Platform.environment[drillGateVariable]?.trim() == '1';

  static DrillConfig fromEnvironment() {
    final env = Platform.environment;
    final enabled = env[drillGateVariable]?.trim() == '1';
    final scenario = (env[drillScenarioVariable] ?? '').trim();
    final phase = (env[drillPhaseVariable] ?? '').trim();
    final root = (env[drillRootVariable] ?? '').trim();
    if (!enabled) {
      return const DrillConfig(
        enabled: false,
        scenario: '',
        phase: '',
        rootPath: '',
      );
    }
    if (scenario.isEmpty || phase.isEmpty || root.isEmpty) {
      throw StateError(
        'PM_KILL_DRILL=1 requires PM_KILL_DRILL_SCENARIO, '
        'PM_KILL_DRILL_PHASE and PM_KILL_DRILL_ROOT.',
      );
    }
    return DrillConfig(
      enabled: true,
      scenario: scenario,
      phase: phase,
      rootPath: root,
    );
  }
}

/// Work-root layout shared by the child and recover processes.
class DrillWorkspace {
  DrillWorkspace(this.rootPath);

  final String rootPath;

  String get libraryDir => p.join(rootPath, 'library');
  String get coverDir => p.join(rootPath, 'covers');
  String get stageDir => p.join(rootPath, 'cover-stage');
  String get databasePath => p.join(rootPath, 'library.sqlite');
  String get stateDir => p.join(rootPath, 'state');
  String get seedPath => p.join(stateDir, 'seed.json');
  String get readyPath => p.join(stateDir, 'ready.json');
  String get resultPath => p.join(stateDir, 'result.json');
  String get donePath => p.join(stateDir, 'done.json');
  String get alivePath => p.join(stateDir, 'still-alive.json');

  /// Root-relative POSIX path to an absolute path under the library root.
  String libraryPath(String relativePosix) => p.joinAll(<String>[
    libraryDir,
    ...relativePosix.replaceAll('\\', '/').split('/'),
  ]);

  void ensureDirs() {
    Directory(libraryDir).createSync(recursive: true);
    Directory(coverDir).createSync(recursive: true);
    Directory(stageDir).createSync(recursive: true);
    Directory(stateDir).createSync(recursive: true);
  }

  Map<String, Object?> readJson(String path) {
    final decoded = jsonDecode(File(path).readAsStringSync());
    return Map<String, Object?>.from(decoded as Map);
  }

  void writeJson(String path, Map<String, Object?> data) {
    Directory(p.dirname(path)).createSync(recursive: true);
    File(path).writeAsStringSync(jsonEncode(data), flush: true);
  }
}

Object? _drillJsonSafe(Object? value) {
  if (value == null || value is num || value is bool || value is String) {
    return value;
  }
  if (value is Map) {
    return <String, Object?>{
      for (final entry in value.entries)
        '${entry.key}': _drillJsonSafe(entry.value),
    };
  }
  if (value is Set) {
    final items = value.map(_drillJsonSafe).toList(growable: false)
      ..sort((Object? a, Object? b) => jsonEncode(a).compareTo(jsonEncode(b)));
    return items;
  }
  if (value is Iterable) {
    return value.map(_drillJsonSafe).toList(growable: false);
  }
  return value.toString();
}

/// Records assertions in the result JSON and only fails at the end.
class DrillChecks {
  final List<Map<String, Object?>> entries = <Map<String, Object?>>[];
  final List<String> failures = <String>[];

  void equal(String name, Object? actual, Object? expected) {
    var ok = true;
    String? failure;
    try {
      expect(actual, expected);
    } on TestFailure catch (error) {
      ok = false;
      failure = error.message;
    }
    entries.add(<String, Object?>{
      'name': name,
      'ok': ok,
      'actual': _drillJsonSafe(actual),
      'expected': _drillJsonSafe(expected),
      'failure': ?failure,
    });
    if (!ok) failures.add(name);
  }

  void fail(String name, String reason, [String? stack]) {
    entries.add(<String, Object?>{
      'name': name,
      'ok': false,
      'failure': reason,
      'stack': ?stack,
    });
    failures.add(name);
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'total': entries.length,
    'passed': entries.where((Map<String, Object?> e) => e['ok'] == true).length,
    'failed': failures.length,
    'entries': entries,
  };
}

// ---------------------------------------------------------------------------
// Generic helpers
// ---------------------------------------------------------------------------

Directory drillFindRepoRoot() {
  var dir = Directory.current;
  for (var i = 0; i < 12; i++) {
    final marker = File(p.join(dir.path, 'fixtures', 'audio', 'manifest.json'));
    final crate = Directory(p.join(dir.path, 'native', 'rust_core'));
    if (marker.existsSync() && crate.existsSync()) return dir;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError('repo root with fixtures/audio not found');
}

String drillSha256(List<int> bytes) => sha256.convert(bytes).toString();

String drillFileSha(String path) => drillSha256(File(path).readAsBytesSync());

Map<String, Object?> drillMap(Object? value) =>
    Map<String, Object?>.from(value! as Map);

List<Map<String, Object?>> drillRows(Object? value) {
  if (value == null) return const <Map<String, Object?>>[];
  return (value as List)
      .map((Object? e) => Map<String, Object?>.from(e! as Map))
      .toList(growable: false);
}

Map<String, Object?>? drillFindRow(
  Object? rows,
  bool Function(Map<String, Object?> row) test,
) {
  for (final row in drillRows(rows)) {
    if (test(row)) return row;
  }
  return null;
}

List<Map<String, Object?>> drillOtherTracks(Object? tracks, String targetId) {
  return drillRows(tracks)
      .where((Map<String, Object?> row) => row['id'] != targetId)
      .toList(growable: false);
}

Future<Uint8List> drillFixtureCoverJpeg(Directory repo) async {
  final result = await frb_tag.readWrittenCover(
    path: p.join(
      repo.path,
      'native',
      'rust_core',
      'tests',
      'fixtures',
      'tagged_cover.flac',
    ),
  );
  final bytes = result.bytes;
  if (result.error != null || bytes == null || bytes.isEmpty) {
    throw StateError('cannot read embedded JPEG cover from native fixture');
  }
  if (bytes[0] != 0xFF || bytes[1] != 0xD8 || bytes[2] != 0xFF) {
    throw StateError('native cover fixture is not JPEG');
  }
  return bytes;
}

// ---------------------------------------------------------------------------
// Raw SQLite / filesystem snapshots
// ---------------------------------------------------------------------------

List<Map<String, Object?>> _rows(sqlite.Database db, String sql) {
  return db
      .select(sql)
      .map((sqlite.Row row) => Map<String, Object?>.from(row))
      .toList(growable: false);
}

/// Read-only snapshot of the tables relevant to the drill.
Map<String, Object?> drillCaptureDb(String databasePath) {
  final db = sqlite.sqlite3.open(databasePath, mode: sqlite.OpenMode.readOnly);
  try {
    return <String, Object?>{
      'tracks': _rows(
        db,
        'SELECT id, root_id, relative_path, file_name, file_size, file_mtime_ns, '
        'title, artist, album, genre, year, track_number, cover_rel_path, '
        'cover_mime, cover_sha256, metadata_version, content_sha256, '
        'volume_serial_hex, '
        'file_id_hex, manual_rank, is_missing, sort_title, sort_artist, '
        'sort_album, search_text FROM tracks ORDER BY manual_rank, id',
      ),
      'tag_write_jobs': _rows(
        db,
        'SELECT id, track_id, request_id, state, base_version, target_version, '
        'fields_json, cover_action, cover_stage_id, cover_sha256, '
        'original_sha256, written_sha256, error_code, error_message, '
        'recovered, terminal_at, updated_at FROM tag_write_jobs '
        'ORDER BY created_at, id',
      ),
      'cover_stage': _rows(
        db,
        'SELECT id, sha256, mime, size_bytes, rel_path, claimed_by_job_id, '
        'expires_at FROM cover_stage ORDER BY created_at, id',
      ),
      'upload_tasks': _rows(
        db,
        'SELECT id, request_id, state, file_name, size_bytes, sha256, '
        'offset_bytes, destination_root_id, destination_rel_dir, '
        'temp_rel_path, target_rel_path, result_track_id, duplicate_of_track_id, '
        'error_code, error_message, recovered, completed_at FROM upload_tasks '
        'ORDER BY created_at, id',
      ),
      'favorite_tracks': _rows(
        db,
        'SELECT track_id, created_at FROM favorite_tracks '
        'ORDER BY created_at, track_id',
      ),
      'playlists': _rows(
        db,
        'SELECT id, name, description, version, create_request_id FROM playlists '
        'ORDER BY id',
      ),
      'playlist_items': _rows(
        db,
        'SELECT playlist_id, track_id, position FROM playlist_items '
        'ORDER BY playlist_id, position',
      ),
      'library_state': _rows(
        db,
        'SELECT id, order_revision FROM library_state ORDER BY id',
      ),
      'scan_runs': _rows(db, 'SELECT COUNT(*) AS n FROM scan_runs'),
    };
  } finally {
    db.dispose();
  }
}

/// Recursive file listing: relative POSIX path -> size (+ SHA-256 when asked).
Map<String, Object?> drillCaptureFiles(
  String rootDir, {
  bool includeHashes = true,
}) {
  final dir = Directory(rootDir);
  final result = <String, Object?>{};
  if (!dir.existsSync()) return result;
  final entities =
      dir
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .toList(growable: false)
        ..sort((File a, File b) => a.path.compareTo(b.path));
  for (final file in entities) {
    final rel = p.relative(file.path, from: rootDir).replaceAll('\\', '/');
    final stat = file.statSync();
    result[rel] = <String, Object?>{
      'size': stat.size,
      if (includeHashes) 'sha256': drillFileSha(file.path),
    };
  }
  return result;
}

List<String> drillFileNames(String dirPath) {
  final dir = Directory(dirPath);
  if (!dir.existsSync()) return const <String>[];
  final names =
      dir
          .listSync(recursive: false, followLinks: false)
          .whereType<File>()
          .map((File f) => p.basename(f.path))
          .toList(growable: false)
        ..sort();
  return names;
}

/// `.pm-writeback-<jobId>.tmp/.bak` leftovers anywhere under the library root.
Map<String, Object?> drillFilesWithoutWriteback(Map<String, Object?> files) {
  return <String, Object?>{
    for (final entry in files.entries)
      if (!p.basename(entry.key).startsWith('.pm-writeback-'))
        entry.key: entry.value,
  };
}

List<String> drillResidualWritebackFiles(String libraryDir) {
  final dir = Directory(libraryDir);
  if (!dir.existsSync()) return const <String>[];
  final result = <String>[];
  for (final entity in dir.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final name = p.basename(entity.path);
    if (name.startsWith('.pm-writeback-')) {
      result.add(
        p.relative(entity.path, from: libraryDir).replaceAll('\\', '/'),
      );
    }
  }
  result.sort();
  return result;
}

/// Every file inside any `.personal-music-incoming` directory.
List<String> drillIncomingFiles(String libraryDir) {
  final dir = Directory(libraryDir);
  if (!dir.existsSync()) return const <String>[];
  final result = <String>[];
  for (final entity in dir.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final rel = p.relative(entity.path, from: libraryDir).replaceAll('\\', '/');
    if (rel.contains('.personal-music-incoming/')) result.add(rel);
  }
  result.sort();
  return result;
}

List<String> drillListFilesUnder(String rootDir, String marker) {
  final dir = Directory(rootDir);
  if (!dir.existsSync()) return const <String>[];
  final result = <String>[];
  for (final entity in dir.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final rel = p.relative(entity.path, from: rootDir).replaceAll('\\', '/');
    if (rel.contains(marker)) result.add(rel);
  }
  result.sort();
  return result;
}

// ---------------------------------------------------------------------------
// Self-kill helper
// ---------------------------------------------------------------------------

Future<void> _writeStillAlive(
  DrillWorkspace ws,
  Map<String, Object?> payload,
  String reason,
) async {
  try {
    ws.writeJson(ws.alivePath, <String, Object?>{
      ...payload,
      'reason': reason,
      'stillAliveAtUtc': DateTime.now().toUtc().toIso8601String(),
    });
  } catch (_) {
    // Best effort: the orchestrator also checks the child exit code.
  }
}

/// Writes ready.json (flushed) and then terminates this process with
/// TerminateProcess (ProcessSignal.sigterm maps to TerminateProcess on
/// Windows). Only returns/throws when the kill did not terminate the process.
Future<void> drillWriteReadyAndKill(
  DrillWorkspace ws,
  Map<String, Object?> data,
) async {
  final payload = <String, Object?>{
    ...data,
    'pid': pid,
    'killAttempted': true,
    'killApi': 'Process.killPid(Process.pid, ProcessSignal.sigterm)',
    'writtenAtUtc': DateTime.now().toUtc().toIso8601String(),
  };
  await File(ws.readyPath).writeAsString(jsonEncode(payload), flush: true);
  await Future<void>.delayed(const Duration(milliseconds: 200));
  final bool accepted;
  try {
    accepted = Process.killPid(pid, ProcessSignal.sigterm);
  } catch (error) {
    await _writeStillAlive(ws, payload, 'killPid threw: $error');
    rethrow;
  }
  if (!accepted) {
    await _writeStillAlive(ws, payload, 'Process.killPid returned false');
    throw StateError('self-kill was not accepted by the OS');
  }
  await Future<void>.delayed(const Duration(seconds: 15));
  await _writeStillAlive(
    ws,
    payload,
    'still alive 15s after self-kill was accepted',
  );
  throw StateError('self-kill did not terminate the process');
}

// ---------------------------------------------------------------------------
// Environment / seeding
// ---------------------------------------------------------------------------

Future<LibraryStore> drillOpenStore(DrillWorkspace ws) {
  return LibraryStore.open(
    databasePath: ws.databasePath,
    coverCacheDir: ws.coverDir,
    uploadPlatform: const FrbUploadPlatform(),
  );
}

/// Repo fixtures copied (never modified in the repository) into the library.
const Map<String, String> drillWbFixtureCopies = <String, String>{
  'mp3': 'wb_mp3.mp3',
  'flac': 'wb_flac.flac',
  'wav': 'wb_wav.wav',
};

const Map<String, String> drillWbFixtureSources = <String, String>{
  'mp3': 'tone_44100_stereo.mp3',
  'flac': 'tone_44100_stereo.flac',
  'wav': 'tone_44100_stereo.wav',
};

Future<void> _copyFixtures(Directory repo, DrillWorkspace ws) async {
  for (final format in drillWbFixtureCopies.keys) {
    final source = File(
      p.join(repo.path, 'fixtures', 'audio', drillWbFixtureSources[format]!),
    );
    await source.copy(ws.libraryPath(drillWbFixtureCopies[format]!));
  }
}

/// Seeds a three-track library with favorites, a playlist, manual order and a
/// staged cover. Returns the seed document written to state/seed.json. The
/// pre-apply DB/file snapshots are the reference for invariants.
Future<Map<String, Object?>> drillSeedWbLibrary({
  required DrillWorkspace ws,
  required Directory repo,
  required LibraryStore store,
  required TagWriteService tagService,
  required String scenario,
  bool withCover = true,
}) async {
  if ((await store.listRoots()).isNotEmpty) {
    throw StateError('workspace library is not empty');
  }
  await _copyFixtures(repo, ws);
  final root = await store.addRoot(ws.libraryDir);
  final scan = await store.rescanRoot(root.id, readAudioMetadataWithFrb);
  if (scan.errors != 0 || scan.added != 3) {
    throw StateError(
      'seed scan failed: added=${scan.added} errors=${scan.errors}',
    );
  }
  final tracks = await store.listTracks();
  LibraryTrack trackByRel(String rel) =>
      tracks.firstWhere((LibraryTrack t) => t.relativePath == rel);
  final mp3 = trackByRel('wb_mp3.mp3');
  final flac = trackByRel('wb_flac.flac');
  final wav = trackByRel('wb_wav.wav');
  await store.setTrackFavorite(trackId: mp3.id, favorite: true);
  await store.setTrackFavorite(trackId: flac.id, favorite: true);
  final playlist = await store.createPlaylist(
    requestId: 'kill-drill-playlist-0001',
    name: 'Kill Drill Playlist',
    description: 'must survive kill recovery',
    trackIds: <String>[flac.id, mp3.id, wav.id],
  );
  final orderBefore = await store.loadManualOrder();
  final savedOrder = <String>[wav.id, flac.id, mp3.id];
  final orderRevision = await store.saveManualOrder(
    orderedTrackIds: savedOrder,
    expectedOrderRevision: orderBefore.orderRevision,
  );
  final orderAfterSave = await store.loadManualOrder();
  if (orderAfterSave.tracks.map((LibraryTrack t) => t.id).join(',') !=
      savedOrder.join(',')) {
    throw StateError('seed manual order did not persist');
  }
  if (orderAfterSave.orderRevision != orderRevision) {
    throw StateError('seed manual order revision mismatch');
  }
  final CoverStageInfo? cover = withCover
      ? await tagService.stageCover(
          await drillFixtureCoverJpeg(repo),
          'image/jpeg',
        )
      : null;
  final requestId = 'kill-$scenario-0001';
  final fields = <String, String?>{
    'title': 'killdrill $scenario v2 标题',
    'artist': 'Drill Artist',
    'album': 'Drill Album',
    'genre': '电子',
    'year': '2026',
    'trackNumber': '7',
  };
  final targetPath = ws.libraryPath(drillTargetRelativePath);
  final targetBytes = File(targetPath).readAsBytesSync();
  final identity = await const FrbTagWritePlatform().fileIdentity(targetPath);
  final seed = <String, Object?>{
    'scenario': scenario,
    'createdAtUtc': DateTime.now().toUtc().toIso8601String(),
    'databasePath': ws.databasePath,
    'libraryDir': ws.libraryDir,
    'coverDir': ws.coverDir,
    'stageDir': ws.stageDir,
    'rootId': root.id,
    'targetRelativePath': drillTargetRelativePath,
    'targetTrackId': mp3.id,
    'trackIds': <String, Object?>{
      'mp3': mp3.id,
      'flac': flac.id,
      'wav': wav.id,
    },
    'baseVersion': 1,
    'originalTitle': mp3.title,
    'originalArtist': mp3.artist,
    'originalCoverSha256': mp3.coverSha256,
    'originalFileSha256': drillSha256(targetBytes),
    'originalFileSize': targetBytes.length,
    'originalIdentity': <String, Object?>{
      'volumeSerialHex': identity?.volumeSerialHex,
      'fileIdHex': identity?.fileIdHex,
    },
    'requestId': requestId,
    'fields': fields,
    'cover': cover == null
        ? null
        : <String, Object?>{
            'action': TagCoverAction.set.name,
            'stageId': cover.stageId,
            'sha256': cover.sha256,
            'mime': cover.mime,
            'sizeBytes': cover.sizeBytes,
          },
    'favorites': await store.listFavoriteTrackIds(),
    'playlist': <String, Object?>{
      'id': playlist.playlist.id,
      'version': playlist.playlist.version,
      'trackIds': playlist.items
          .map((PlaylistItem item) => item.trackId)
          .toList(growable: false),
    },
    'orderTrackIds': savedOrder,
    'orderRevision': orderRevision,
    'preApplyDb': drillCaptureDb(ws.databasePath),
    'preApplyFiles': drillCaptureFiles(ws.libraryDir),
  };
  ws.writeJson(ws.seedPath, seed);
  return seed;
}

/// Starts an empty library root for upload scenarios.
Future<Map<String, Object?>> drillSeedUploadLibrary({
  required DrillWorkspace ws,
  required LibraryStore store,
  required String scenario,
}) async {
  if ((await store.listRoots()).isNotEmpty) {
    throw StateError('workspace library is not empty');
  }
  final root = await store.addRoot(ws.libraryDir);
  final seed = <String, Object?>{
    'scenario': scenario,
    'createdAtUtc': DateTime.now().toUtc().toIso8601String(),
    'databasePath': ws.databasePath,
    'libraryDir': ws.libraryDir,
    'coverDir': ws.coverDir,
    'stageDir': ws.stageDir,
    'rootId': root.id,
    'preApplyDb': drillCaptureDb(ws.databasePath),
  };
  ws.writeJson(ws.seedPath, seed);
  return seed;
}

TagWriteRequest drillOriginalRequest(Map<String, Object?> seed) {
  final fields = <String, String?>{};
  for (final entry in drillMap(seed['fields']).entries) {
    fields[entry.key] = entry.value as String?;
  }
  final cover = drillMap(seed['cover']);
  return TagWriteRequest(
    requestId: seed['requestId']! as String,
    trackId: seed['targetTrackId']! as String,
    baseVersion: seed['baseVersion']! as int,
    fields: fields,
    coverAction: TagCoverAction.set,
    coverStageId: cover['stageId']! as String,
  );
}

// ---------------------------------------------------------------------------
// Child phases (self-kill)
// ---------------------------------------------------------------------------

Future<void> drillChildPhase(
  DrillConfig cfg,
  DrillWorkspace ws,
  DrillChecks checks,
) async {
  final repo = drillFindRepoRoot();
  ws.ensureDirs();
  if (File(ws.seedPath).existsSync() || File(ws.readyPath).existsSync()) {
    throw StateError('child requires a fresh work root (state already exists)');
  }
  switch (cfg.scenario) {
    case drillScenarioWbA:
    case drillScenarioWbB:
      await _drillWbChild(cfg, ws, repo);
    case drillScenarioUploadFinal:
      await _drillUploadFinalChild(cfg, ws, repo);
    case drillScenarioUploadChunk:
      await _drillUploadChunkChild(cfg, ws, repo);
    default:
      throw StateError('unsupported kill scenario: ${cfg.scenario}');
  }
}

Future<void> _drillWbChild(
  DrillConfig cfg,
  DrillWorkspace ws,
  Directory repo,
) async {
  final store = await drillOpenStore(ws);
  Future<void> kill(TagWriteHookContext context) {
    return drillWriteReadyAndKill(ws, <String, Object?>{
      'scenario': cfg.scenario,
      'checkpoint': context.checkpoint,
      'jobId': context.jobId,
      'trackId': context.trackId,
      'requestId': context.requestId,
      'baseVersion': context.baseVersion,
      'targetVersion': context.targetVersion,
      'writtenSha256': context.writtenSha256,
      'jobState': context.jobState,
      'targetPath': context.targetPath,
      'tempPath': context.tempPath,
      'backupPath': context.backupPath,
    });
  }

  final hooks = cfg.scenario == drillScenarioWbA
      ? TagWriteServiceHooks(beforeCommit: kill)
      : TagWriteServiceHooks(afterCommit: kill);
  final service = TagWriteService(
    store: store,
    platform: const FrbTagWritePlatform(),
    coverStageDir: ws.stageDir,
    hooks: hooks,
  );
  final seed = await drillSeedWbLibrary(
    ws: ws,
    repo: repo,
    store: store,
    tagService: service,
    scenario: cfg.scenario,
  );
  final result = await service.apply(drillOriginalRequest(seed));
  ws.writeJson(ws.donePath, <String, Object?>{
    'scenario': cfg.scenario,
    'phase': 'child',
    'unexpectedCompletion': true,
    'replayed': result.replayed,
    'version': result.snapshot.metadataVersion,
    'finishedAtUtc': DateTime.now().toUtc().toIso8601String(),
  });
  throw StateError(
    'apply completed without reaching the kill hook '
    '(replayed=${result.replayed}, version=${result.snapshot.metadataVersion})',
  );
}

Future<void> _drillUploadFinalChild(
  DrillConfig cfg,
  DrillWorkspace ws,
  Directory repo,
) async {
  final store = await drillOpenStore(ws);
  final seed = await drillSeedUploadLibrary(
    ws: ws,
    store: store,
    scenario: cfg.scenario,
  );
  final bytes = await File(
    p.join(repo.path, 'fixtures', 'audio', drillUploadSourceFixture),
  ).readAsBytes();
  final sha = drillSha256(bytes);
  const requestId = 'kill-upload-final-0001';
  final hooks = UploadServiceHooks(
    beforeIngest: (UploadTask task) async {
      // The hook receives the stale receiving-state snapshot that started
      // complete(); the persisted row has already moved to merging with the
      // final target. This scenario has no name collision, so the final
      // target is the default upload dir plus the sanitized file name.
      final targetRel = 'Uploads/${task.fileName}';
      final targetAbs = ws.libraryPath(targetRel);
      if (!File(targetAbs).existsSync()) {
        throw StateError('final upload file is missing at beforeIngest');
      }
      await drillWriteReadyAndKill(ws, <String, Object?>{
        'scenario': cfg.scenario,
        'checkpoint': 'beforeIngest',
        'taskId': task.id,
        'requestId': task.requestId,
        'fileName': task.fileName,
        'targetRelPath': targetRel,
        'targetPath': targetAbs,
        'sizeBytes': task.sizeBytes,
        'offsetBytes': task.offsetBytes,
        'sha256': task.sha256,
        'taskSnapshotState': task.state.name,
      });
    },
  );
  final service = UploadService(
    store: store,
    platform: const FrbUploadPlatform(),
    metadataReader: readAudioMetadataWithFrb,
    hooks: hooks,
  );
  final init = await service.init(
    UploadInitRequest(
      requestId: requestId,
      fileName: drillUploadFileName,
      size: bytes.length,
      sha256: sha,
    ),
  );
  final task = init.task;
  if (task == null) throw StateError('upload init reported a duplicate');
  await service.appendChunk(task.id, 0, bytes);
  seed['upload'] = <String, Object?>{
    'requestId': requestId,
    'fileName': drillUploadFileName,
    'sha256': sha,
    'sizeBytes': bytes.length,
    'taskId': task.id,
    'fixture': drillUploadSourceFixture,
  };
  seed['preCompleteDb'] = drillCaptureDb(ws.databasePath);
  ws.writeJson(ws.seedPath, seed);
  final result = await service.complete(task.id);
  ws.writeJson(ws.donePath, <String, Object?>{
    'scenario': cfg.scenario,
    'phase': 'child',
    'unexpectedCompletion': true,
    'status': result.status,
    'trackId': result.trackId,
    'finishedAtUtc': DateTime.now().toUtc().toIso8601String(),
  });
  throw StateError('upload complete returned without reaching beforeIngest');
}

Future<void> _drillUploadChunkChild(
  DrillConfig cfg,
  DrillWorkspace ws,
  Directory repo,
) async {
  final store = await drillOpenStore(ws);
  final seed = await drillSeedUploadLibrary(
    ws: ws,
    store: store,
    scenario: cfg.scenario,
  );
  final bytes = await File(
    p.join(repo.path, 'fixtures', 'audio', drillUploadSourceFixture),
  ).readAsBytes();
  final sha = drillSha256(bytes);
  const requestId = 'kill-upload-chunk-0001';
  final chunk = bytes.sublist(0, drillChunkLength);
  final chunkSha = drillSha256(chunk);
  final hooks = UploadServiceHooks(
    beforeChunkOffsetUpdate: (UploadTask task) async {
      final partAbs = ws.libraryPath(task.tempRelPath);
      final partFile = File(partAbs);
      await drillWriteReadyAndKill(ws, <String, Object?>{
        'scenario': cfg.scenario,
        'checkpoint': 'beforeChunkOffsetUpdate',
        'taskId': task.id,
        'requestId': task.requestId,
        'fileName': task.fileName,
        'offsetBytesInTask': task.offsetBytes,
        'chunkLength': chunk.length,
        'chunkSha256': chunkSha,
        'partRelPath': task.tempRelPath,
        'partPath': partAbs,
        'partSizeAtHook': partFile.existsSync() ? partFile.lengthSync() : null,
        'state': task.state.name,
      });
    },
  );
  final service = UploadService(
    store: store,
    platform: const FrbUploadPlatform(),
    metadataReader: readAudioMetadataWithFrb,
    hooks: hooks,
  );
  final init = await service.init(
    UploadInitRequest(
      requestId: requestId,
      fileName: drillUploadFileName,
      size: bytes.length,
      sha256: sha,
    ),
  );
  final task = init.task;
  if (task == null) throw StateError('upload init reported a duplicate');
  seed['upload'] = <String, Object?>{
    'requestId': requestId,
    'fileName': drillUploadFileName,
    'sha256': sha,
    'sizeBytes': bytes.length,
    'taskId': task.id,
    'fixture': drillUploadSourceFixture,
    'chunkLength': chunk.length,
    'chunkSha256': chunkSha,
  };
  seed['preChunkDb'] = drillCaptureDb(ws.databasePath);
  ws.writeJson(ws.seedPath, seed);
  final result = await service.appendChunk(task.id, 0, chunk);
  ws.writeJson(ws.donePath, <String, Object?>{
    'scenario': cfg.scenario,
    'phase': 'child',
    'unexpectedCompletion': true,
    'offsetBytes': result.offsetBytes,
    'finishedAtUtc': DateTime.now().toUtc().toIso8601String(),
  });
  throw StateError(
    'appendChunk returned without reaching beforeChunkOffsetUpdate',
  );
}

// ---------------------------------------------------------------------------
// Recovery phases and invariants
// ---------------------------------------------------------------------------

void drillCheckPreservedTables(
  DrillChecks checks,
  String prefix,
  Map<String, Object?> db,
  Map<String, Object?> reference,
) {
  checks.equal(
    '$prefix: favorite_tracks unchanged',
    db['favorite_tracks'],
    reference['favorite_tracks'],
  );
  checks.equal(
    '$prefix: playlists unchanged',
    db['playlists'],
    reference['playlists'],
  );
  checks.equal(
    '$prefix: playlist_items unchanged',
    db['playlist_items'],
    reference['playlist_items'],
  );
  checks.equal(
    '$prefix: library_state (manual order revision) unchanged',
    db['library_state'],
    reference['library_state'],
  );
}

Map<String, Object?> drillFilesWithout(
  Map<String, Object?> files,
  String relativePath,
) {
  return <String, Object?>{
    for (final entry in files.entries)
      if (entry.key != relativePath) entry.key: entry.value,
  };
}

List<Map<String, Object?>> drillJobs(Map<String, Object?> db, String state) =>
    drillRows(db['tag_write_jobs'])
        .where((Map<String, Object?> j) => j['state'] == state)
        .toList(growable: false);

Future<void> drillRecoverWb(
  DrillConfig cfg,
  DrillWorkspace ws,
  DrillChecks c,
  Map<String, Object?> evidence,
) async {
  final seed = ws.readJson(ws.seedPath);
  final ready = ws.readJson(ws.readyPath);
  final isA = cfg.scenario == drillScenarioWbA;
  final step = isA ? 'A' : 'B';
  final baseVersion = seed['baseVersion']! as int;
  final targetTrackId = seed['targetTrackId']! as String;
  final targetRel = seed['targetRelativePath']! as String;
  final targetPath = ws.libraryPath(targetRel);
  final fields = drillMap(seed['fields']);
  final cover = drillMap(seed['cover']);
  final coverSha = cover['sha256']! as String;
  final stageId = cover['stageId']! as String;
  final stagePath = p.join(ws.stageDir, '$stageId.jpg');
  final coverPath = p.join(ws.coverDir, '$coverSha.jpg');
  final writtenSha = ready['writtenSha256']! as String;
  final jobId = ready['jobId']! as String;
  final backupPath = ready['backupPath']! as String;
  final tempPath = ready['tempPath']! as String;
  final originalSha = seed['originalFileSha256']! as String;
  final preApplyDb = drillMap(seed['preApplyDb']);
  final preApplyFiles = drillMap(seed['preApplyFiles']);
  final requestId = seed['requestId']! as String;
  final playlistSeed = drillMap(seed['playlist']);
  final expectedFavorites = (seed['favorites']! as List).cast<String>();
  final expectedOrder = (seed['orderTrackIds']! as List).cast<String>();
  final expectedOrderRevision = seed['orderRevision']! as int;
  final store = await drillOpenStore(ws);
  const platform = FrbTagWritePlatform();
  final service = TagWriteService(
    store: store,
    platform: platform,
    coverStageDir: ws.stageDir,
  );

  c.equal(
    '$step: child ready checkpoint',
    ready['checkpoint'],
    isA ? TagWriteCheckpoints.beforeCommit : TagWriteCheckpoints.afterCommit,
  );
  c.equal('$step: journal id in ready.json', ready['jobId'], jobId);
  c.equal(
    '$step: ready requestId is the seeded request',
    ready['requestId'],
    requestId,
  );
  c.equal(
    '$step: ready targetVersion',
    ready['targetVersion'],
    baseVersion + 1,
  );
  c.equal(
    '$step: ready jobState',
    ready['jobState'],
    isA ? 'replacing' : 'finalizing',
  );
  c.equal(
    '$step: ready written hash is 64 hex',
    RegExp(r'^[0-9a-f]{64}$').hasMatch(writtenSha),
    true,
  );
  c.equal('$step: child ready pid recorded', ready['pid'] is int, true);
  c.equal(
    '$step: child done.json absent',
    File(ws.donePath).existsSync(),
    false,
  );
  c.equal(
    '$step: child still-alive.json absent',
    File(ws.alivePath).existsSync(),
    false,
  );

  final preDb = drillCaptureDb(ws.databasePath);
  final preFiles = drillCaptureFiles(ws.libraryDir);
  final preStageFiles = drillCaptureFiles(ws.stageDir);
  final preCovers = drillFileNames(ws.coverDir);
  final preResiduals = drillResidualWritebackFiles(ws.libraryDir);
  final preIncoming = drillIncomingFiles(ws.libraryDir);
  final preTargetSha = drillFileSha(targetPath);
  final preBackupExists = File(backupPath).existsSync();
  final preBackupSha = preBackupExists ? drillFileSha(backupPath) : null;
  final preTempExists = File(tempPath).existsSync();
  final preTrack = drillFindRow(
    preDb['tracks'],
    (Map<String, Object?> r) => r['id'] == targetTrackId,
  );
  final preJob = drillFindRow(
    preDb['tag_write_jobs'],
    (Map<String, Object?> r) => r['id'] == jobId,
  );
  final preStages = drillRows(preDb['cover_stage']);
  evidence['preRecovery'] = <String, Object?>{
    'db': preDb,
    'libraryFiles': preFiles,
    'stageFiles': preStageFiles,
    'coverCacheFiles': preCovers,
    'residualWritebackFiles': preResiduals,
    'incomingFiles': preIncoming,
    'targetSha256': preTargetSha,
    'backupExists': preBackupExists,
    'backupSha256': preBackupSha,
    'tempExists': preTempExists,
  };

  // --- State proven before recovery runs (the child was killed here). -----
  c.equal(
    '$step: exactly one journal row',
    drillRows(preDb['tag_write_jobs']).length,
    1,
  );
  c.equal('$step: exactly three tracks', drillRows(preDb['tracks']).length, 3);
  c.equal(
    '$step: journal state',
    preJob?['state'],
    isA ? 'replacing' : 'finalizing',
  );
  c.equal(
    '$step: journal written_sha256',
    preJob?['written_sha256'],
    writtenSha,
  );
  c.equal('$step: journal base_version', preJob?['base_version'], baseVersion);
  c.equal(
    '$step: journal target_version',
    preJob?['target_version'],
    baseVersion + 1,
  );
  c.equal('$step: journal cover_sha256', preJob?['cover_sha256'], coverSha);
  c.equal(
    '$step: journal original_sha256',
    preJob?['original_sha256'],
    originalSha,
  );
  c.equal('$step: journal error_code', preJob?['error_code'], null);
  c.equal('$step: journal not yet completed', preJob?['terminal_at'], null);
  c.equal('$step: target file holds written content', preTargetSha, writtenSha);
  c.equal('$step: backup holds original content', preBackupSha, originalSha);
  c.equal('$step: replacement moved temp away', preTempExists, false);
  c.equal('$step: stage still claimed before recovery', preStages.length, 1);
  c.equal('$step: stage owner', preStages.first['claimed_by_job_id'], jobId);
  c.equal(
    '$step: stage file still present',
    File(stagePath).existsSync(),
    true,
  );
  c.equal(
    '$step: cover cache materialized',
    File(coverPath).existsSync(),
    true,
  );
  if (isA) {
    c.equal(
      'A: DB metadata_version still base (1)',
      preTrack?['metadata_version'],
      baseVersion,
    );
    c.equal(
      'A: DB title still original',
      preTrack?['title'],
      seed['originalTitle'],
    );
    c.equal(
      'A: DB content_sha256 not committed',
      preTrack?['content_sha256'],
      null,
    );
    c.equal(
      'A: DB cover_sha256 not committed',
      preTrack?['cover_sha256'],
      seed['originalCoverSha256'],
    );
  } else {
    c.equal(
      'B: DB metadata_version already 2',
      preTrack?['metadata_version'],
      baseVersion + 1,
    );
    c.equal('B: DB title already written', preTrack?['title'], fields['title']);
    c.equal(
      'B: DB artist already written',
      preTrack?['artist'],
      fields['artist'],
    );
    c.equal(
      'B: DB content_sha256 committed',
      preTrack?['content_sha256'],
      writtenSha,
    );
    c.equal(
      'B: DB cover already committed',
      <Object?>[
        preTrack?['cover_rel_path'],
        preTrack?['cover_mime'],
        preTrack?['cover_sha256'],
      ],
      <Object?>['$coverSha.jpg', 'image/jpeg', coverSha],
    );
    c.equal(
      'B: journal still finalizing (cleanup not reached)',
      preJob?['state'],
      'finalizing',
    );
  }
  c.equal(
    '$step: non-target files unchanged before recovery',
    drillFilesWithout(drillFilesWithoutWriteback(preFiles), targetRel),
    drillFilesWithout(preApplyFiles, targetRel),
  );
  c.equal(
    '$step: only the original backup remains before recovery',
    preResiduals,
    <String>[p.basename(backupPath)],
  );
  c.equal('$step: no incoming files before recovery', preIncoming, <String>[]);
  drillCheckPreservedTables(c, '$step pre-recovery', preDb, preApplyDb);
  c.equal(
    '$step: other tracks unchanged before recovery',
    drillOtherTracks(preDb['tracks'], targetTrackId),
    drillOtherTracks(preApplyDb['tracks'], targetTrackId),
  );

  // --- Recovery in a fresh process, with no hooks. ------------------------
  await service.recover();

  final postDb = drillCaptureDb(ws.databasePath);
  final postFiles = drillCaptureFiles(ws.libraryDir);
  final postStageFiles = drillCaptureFiles(ws.stageDir);
  final postCovers = drillFileNames(ws.coverDir);
  final postResiduals = drillResidualWritebackFiles(ws.libraryDir);
  final postIncoming = drillIncomingFiles(ws.libraryDir);
  final postTrack = drillFindRow(
    postDb['tracks'],
    (Map<String, Object?> r) => r['id'] == targetTrackId,
  );
  final postJob = drillFindRow(
    postDb['tag_write_jobs'],
    (Map<String, Object?> r) => r['id'] == jobId,
  );
  final targetStat = File(targetPath).statSync();
  final targetIdentity = await platform.fileIdentity(targetPath);
  final postSha = drillFileSha(targetPath);
  evidence['firstRecovery'] = <String, Object?>{
    'db': postDb,
    'libraryFiles': postFiles,
    'stageFiles': postStageFiles,
    'coverCacheFiles': postCovers,
    'residualWritebackFiles': postResiduals,
    'incomingFiles': postIncoming,
    'targetSha256': postSha,
    'targetIdentity': <String, Object?>{
      'volumeSerialHex': targetIdentity?.volumeSerialHex,
      'fileIdHex': targetIdentity?.fileIdHex,
    },
  };

  c.equal('post: journal completed', postJob?['state'], 'completed');
  c.equal('post: journal recovered flag', postJob?['recovered'], 1);
  c.equal('post: journal error_code', postJob?['error_code'], null);
  c.equal(
    'post: journal terminal_at set',
    postJob?['terminal_at'] != null,
    true,
  );
  c.equal(
    'post: track version advanced exactly once (2)',
    postTrack?['metadata_version'],
    baseVersion + 1,
  );
  c.equal('post: DB title', postTrack?['title'], fields['title']);
  c.equal('post: DB artist', postTrack?['artist'], fields['artist']);
  c.equal('post: DB album', postTrack?['album'], fields['album']);
  c.equal('post: DB genre', postTrack?['genre'], fields['genre']);
  c.equal('post: DB year', postTrack?['year'], 2026);
  c.equal('post: DB track_number', postTrack?['track_number'], 7);
  c.equal('post: DB content_sha256', postTrack?['content_sha256'], writtenSha);
  c.equal('post: target file sha256', postSha, writtenSha);
  c.equal('post: DB file_size', postTrack?['file_size'], targetStat.size);
  c.equal(
    'post: DB file_mtime_ns',
    postTrack?['file_mtime_ns'],
    targetStat.modified.microsecondsSinceEpoch * 1000,
  );
  c.equal(
    'post: DB identity volume_serial matches file',
    postTrack?['volume_serial_hex'],
    targetIdentity?.volumeSerialHex,
  );
  c.equal(
    'post: DB identity file_id matches file',
    postTrack?['file_id_hex'],
    targetIdentity?.fileIdHex,
  );
  c.equal('post: identity present', targetIdentity != null, true);
  c.equal(
    'post: DB cover fields',
    <Object?>[
      postTrack?['cover_rel_path'],
      postTrack?['cover_mime'],
      postTrack?['cover_sha256'],
    ],
    <Object?>['$coverSha.jpg', 'image/jpeg', coverSha],
  );
  c.equal(
    'post: cover cache original exists',
    File(coverPath).existsSync(),
    true,
  );
  c.equal(
    'post: cover stage rows cleaned',
    drillRows(postDb['cover_stage']).length,
    0,
  );
  c.equal(
    'post: cover stage files cleaned',
    postStageFiles,
    <String, Object?>{},
  );
  c.equal('post: backup deleted', File(backupPath).existsSync(), false);
  c.equal('post: temp absent', File(tempPath).existsSync(), false);
  c.equal('post: no .pm-writeback-* files', postResiduals, <String>[]);
  c.equal('post: no incoming files', postIncoming, <String>[]);
  c.equal(
    'post: library still has three files',
    postFiles.keys.toSet(),
    <String>{'wb_mp3.mp3', 'wb_flac.flac', 'wb_wav.wav'},
  );
  c.equal(
    'post: non-target files unchanged',
    drillFilesWithout(postFiles, targetRel),
    drillFilesWithout(preApplyFiles, targetRel),
  );
  c.equal('post: still three tracks', drillRows(postDb['tracks']).length, 3);
  c.equal(
    'post: other tracks unchanged',
    drillOtherTracks(postDb['tracks'], targetTrackId),
    drillOtherTracks(preApplyDb['tracks'], targetTrackId),
  );
  drillCheckPreservedTables(c, 'post', postDb, preApplyDb);
  c.equal(
    'post: total completed jobs',
    drillJobs(postDb, 'completed').length,
    1,
  );

  // Store-level views: favorites, playlist, manual order, search, snapshot.
  c.equal(
    'post store: favorites',
    await store.listFavoriteTrackIds(),
    expectedFavorites,
  );
  final detail = await store.getPlaylist(playlistSeed['id']! as String);
  c.equal('post store: playlist exists', detail != null, true);
  c.equal(
    'post store: playlist name',
    detail?.playlist.name,
    'Kill Drill Playlist',
  );
  c.equal(
    'post store: playlist version',
    detail?.playlist.version,
    playlistSeed['version'],
  );
  c.equal(
    'post store: playlist track order',
    detail?.items.map((PlaylistItem i) => i.trackId).toList(growable: false),
    (playlistSeed['trackIds']! as List).cast<String>(),
  );
  final order = await store.loadManualOrder();
  c.equal(
    'post store: manual order',
    order.tracks.map((LibraryTrack t) => t.id).toList(growable: false),
    expectedOrder,
  );
  c.equal(
    'post store: order revision',
    order.orderRevision,
    expectedOrderRevision,
  );
  final search = await store.queryTracks(
    query: TrackQuery(search: 'killdrill ${cfg.scenario} v2'),
  );
  c.equal(
    'post store: search hits target',
    [for (final t in search.tracks) t.id],
    <String>[targetTrackId],
  );
  c.equal('post store: search total', search.total, 1);
  final sorted = await store.queryTracks(
    query: TrackQuery(
      search: 'killdrill ${cfg.scenario} v2',
      sort: const TrackSort(
        field: TrackSortField.title,
        direction: SortDirection.asc,
      ),
    ),
  );
  c.equal(
    'post store: title sort hits target',
    [for (final t in sorted.tracks) t.id],
    <String>[targetTrackId],
  );
  final snapshot = await service.editSnapshot(targetTrackId);
  c.equal(
    'post store: snapshot version',
    snapshot.metadataVersion,
    baseVersion + 1,
  );
  c.equal(
    'post store: snapshot title',
    snapshot.fields['title'],
    fields['title'],
  );
  c.equal('post store: snapshot cover', snapshot.coverSha256, coverSha);

  // --- Idempotent second recover. -----------------------------------------
  await service.recover();
  final post2Db = drillCaptureDb(ws.databasePath);
  final post2Files = drillCaptureFiles(ws.libraryDir);
  final post2StageFiles = drillCaptureFiles(ws.stageDir);
  final post2Residuals = drillResidualWritebackFiles(ws.libraryDir);
  final post2Track = drillFindRow(
    post2Db['tracks'],
    (Map<String, Object?> r) => r['id'] == targetTrackId,
  );
  c.equal('second recover: DB snapshot unchanged', post2Db, postDb);
  c.equal('second recover: library files unchanged', post2Files, postFiles);
  c.equal(
    'second recover: stage files still empty',
    post2StageFiles,
    <String, Object?>{},
  );
  c.equal('second recover: residuals still empty', post2Residuals, <String>[]);
  c.equal(
    'second recover: track version still 2',
    post2Track?['metadata_version'],
    baseVersion + 1,
  );
  c.equal(
    'second recover: job count still 1',
    drillRows(post2Db['tag_write_jobs']).length,
    1,
  );
  c.equal(
    'second recover: job still completed',
    drillJobs(post2Db, 'completed').length,
    1,
  );
  evidence['secondRecover'] = <String, Object?>{
    'db': post2Db,
    'libraryFiles': post2Files,
  };

  // --- Completed replay of the same requestId. ----------------------------
  final replay = await service.apply(drillOriginalRequest(seed));
  final replayDb = drillCaptureDb(ws.databasePath);
  final replayTrack = drillFindRow(
    replayDb['tracks'],
    (Map<String, Object?> r) => r['id'] == targetTrackId,
  );
  c.equal('replay: replayed flag', replay.replayed, true);
  c.equal(
    'replay: version unchanged',
    replay.snapshot.metadataVersion,
    baseVersion + 1,
  );
  c.equal(
    'replay: title unchanged',
    replay.snapshot.fields['title'],
    fields['title'],
  );
  c.equal('replay: track row unchanged', replayTrack, postTrack);
  c.equal(
    'replay: target file sha unchanged',
    drillFileSha(targetPath),
    writtenSha,
  );
  c.equal(
    'replay: job count still 1',
    drillRows(replayDb['tag_write_jobs']).length,
    1,
  );
  c.equal(
    'replay: no writeback residuals',
    drillResidualWritebackFiles(ws.libraryDir),
    <String>[],
  );

  // --- A new requestId must build on the recovered version 2. -------------
  final v3Title = 'killdrill ${cfg.scenario} v3 标题';
  final v3 = await service.apply(
    TagWriteRequest(
      requestId: '$requestId-v3',
      trackId: targetTrackId,
      baseVersion: baseVersion + 1,
      fields: <String, String?>{'title': v3Title, 'genre': '古典'},
      coverAction: TagCoverAction.keep,
    ),
  );
  final v3Db = drillCaptureDb(ws.databasePath);
  final v3Files = drillCaptureFiles(ws.libraryDir);
  final v3Track = drillFindRow(
    v3Db['tracks'],
    (Map<String, Object?> r) => r['id'] == targetTrackId,
  );
  final v3Sha = drillFileSha(targetPath);
  final v3Identity = await platform.fileIdentity(targetPath);
  c.equal('v3: replayed flag', v3.replayed, false);
  c.equal(
    'v3: snapshot version 3',
    v3.snapshot.metadataVersion,
    baseVersion + 2,
  );
  c.equal('v3: track version 3', v3Track?['metadata_version'], baseVersion + 2);
  c.equal('v3: title', v3Track?['title'], v3Title);
  c.equal('v3: genre', v3Track?['genre'], '古典');
  c.equal('v3: artist retained', v3Track?['artist'], fields['artist']);
  c.equal('v3: album retained', v3Track?['album'], fields['album']);
  c.equal('v3: year retained', v3Track?['year'], 2026);
  c.equal('v3: track_number retained', v3Track?['track_number'], 7);
  c.equal('v3: content_sha256 matches file', v3Track?['content_sha256'], v3Sha);
  c.equal('v3: file changed from v2', v3Sha == writtenSha, false);
  final v3FileEntry = drillMap(v3Files[targetRel]);
  c.equal(
    'v3: library file snapshot sha matches',
    v3FileEntry['sha256'],
    v3Sha,
  );
  c.equal(
    'v3: DB identity matches file',
    <Object?>[v3Track?['volume_serial_hex'], v3Track?['file_id_hex']],
    <Object?>[v3Identity?.volumeSerialHex, v3Identity?.fileIdHex],
  );
  c.equal(
    'v3: cover retained',
    <Object?>[v3Track?['cover_rel_path'], v3Track?['cover_sha256']],
    <Object?>['$coverSha.jpg', coverSha],
  );
  c.equal('v3: two completed jobs', drillJobs(v3Db, 'completed').length, 2);
  c.equal('v3: total jobs 2', drillRows(v3Db['tag_write_jobs']).length, 2);
  c.equal(
    'v3: no writeback residuals',
    drillResidualWritebackFiles(ws.libraryDir),
    <String>[],
  );
  c.equal(
    'v3: no incoming files',
    drillIncomingFiles(ws.libraryDir),
    <String>[],
  );
  c.equal('v3: still three tracks', drillRows(v3Db['tracks']).length, 3);
  c.equal(
    'v3: other tracks unchanged',
    drillOtherTracks(v3Db['tracks'], targetTrackId),
    drillOtherTracks(preApplyDb['tracks'], targetTrackId),
  );
  drillCheckPreservedTables(c, 'v3', v3Db, preApplyDb);
  final v3Search = await store.queryTracks(
    query: TrackQuery(search: 'killdrill ${cfg.scenario} v3'),
  );
  c.equal(
    'v3: search hits target',
    [for (final t in v3Search.tracks) t.id],
    <String>[targetTrackId],
  );
  c.equal(
    'v3: old v2 search no longer matches',
    (await store.queryTracks(
      query: TrackQuery(search: 'killdrill ${cfg.scenario} v2'),
    )).total,
    0,
  );
  evidence['replay'] = <String, Object?>{
    'replayed': replay.replayed,
    'version': replay.snapshot.metadataVersion,
    'db': replayDb,
  };
  evidence['v3Apply'] = <String, Object?>{
    'requestId': '$requestId-v3',
    'baseVersion': baseVersion + 1,
    'version': v3.snapshot.metadataVersion,
    'fileSha256': v3Sha,
    'db': v3Db,
    'libraryFiles': v3Files,
  };
  await store.close();
}

/// Shared assertions for a completed upload: task, track, file and DB agree.
Future<void> drillCheckUploadCompleted({
  required DrillChecks c,
  required String prefix,
  required DrillWorkspace ws,
  required Map<String, Object?> db,
  required Map<String, Object?> files,
  required String taskId,
  required String targetRel,
  required String sha,
  required int size,
  required String fileName,
  required String rootId,
  required Map<String, Object?> referenceDb,
  int expectedTrackCount = 1,
  bool onlyLibraryFile = true,
  int expectedRecovered = 1,
}) async {
  const platform = FrbUploadPlatform();
  final targetPath = ws.libraryPath(targetRel);
  final taskRow = drillFindRow(
    db['upload_tasks'],
    (Map<String, Object?> r) => r['id'] == taskId,
  );
  final tracks = drillRows(db['tracks']);
  c.equal(
    '$prefix: upload task count 1',
    drillRows(db['upload_tasks']).length,
    1,
  );
  c.equal('$prefix: task state completed', taskRow?['state'], 'completed');
  c.equal(
    '$prefix: task recovered flag',
    taskRow?['recovered'],
    expectedRecovered,
  );
  c.equal('$prefix: task error_code', taskRow?['error_code'], null);
  c.equal(
    '$prefix: task completed_at set',
    taskRow?['completed_at'] != null,
    true,
  );
  c.equal(
    '$prefix: task target_rel_path',
    taskRow?['target_rel_path'],
    targetRel,
  );
  c.equal('$prefix: task offset_bytes', taskRow?['offset_bytes'], size);
  c.equal('$prefix: task sha256', taskRow?['sha256'], sha);
  final resultTrackId = taskRow?['result_track_id'] as String?;
  c.equal('$prefix: task has result track', resultTrackId != null, true);
  c.equal('$prefix: track count', tracks.length, expectedTrackCount);
  final track = drillFindRow(
    db['tracks'],
    (Map<String, Object?> r) => r['id'] == resultTrackId,
  );
  c.equal('$prefix: result track id matches row', track?['id'], resultTrackId);
  c.equal('$prefix: track relative_path', track?['relative_path'], targetRel);
  c.equal('$prefix: track root_id', track?['root_id'], rootId);
  c.equal('$prefix: track file_name', track?['file_name'], fileName);
  c.equal('$prefix: track content_sha256', track?['content_sha256'], sha);
  c.equal(
    '$prefix: track metadata_version is 1',
    track?['metadata_version'],
    1,
  );
  c.equal('$prefix: track is_missing 0', track?['is_missing'], 0);
  final targetStat = File(targetPath).statSync();
  c.equal('$prefix: track file_size', track?['file_size'], size);
  c.equal('$prefix: target file size', targetStat.size, size);
  c.equal(
    '$prefix: track file_mtime_ns',
    track?['file_mtime_ns'],
    targetStat.modified.microsecondsSinceEpoch * 1000,
  );
  final targetSha = drillFileSha(targetPath);
  c.equal('$prefix: target file sha256', targetSha, sha);
  final identity = await platform.fileIdentity(targetPath);
  c.equal(
    '$prefix: DB identity matches file',
    <Object?>[track?['volume_serial_hex'], track?['file_id_hex']],
    <Object?>[identity?.volumeSerialHex, identity?.fileIdHex],
  );
  c.equal('$prefix: identity present', identity != null, true);
  final meta = await readAudioMetadataWithFrb(targetPath, includeCover: true);
  final metaTitle = (meta.title?.trim().isNotEmpty ?? false)
      ? meta.title!.trim()
      : p.posix.basenameWithoutExtension(targetRel);
  c.equal(
    '$prefix: live metadata title matches track',
    track?['title'],
    metaTitle,
  );
  c.equal(
    '$prefix: live metadata artist matches track',
    track?['artist'],
    meta.artist,
  );
  c.equal(
    '$prefix: live metadata album matches track',
    track?['album'],
    meta.album,
  );
  c.equal(
    '$prefix: live metadata year matches track',
    track?['year'],
    meta.year,
  );
  c.equal(
    '$prefix: live metadata track_number matches track',
    track?['track_number'],
    meta.trackNumber,
  );
  if (onlyLibraryFile) {
    c.equal(
      '$prefix: library files are just the uploaded file',
      files.keys.toSet(),
      <String>{targetRel},
    );
  }
  c.equal(
    '$prefix: no .pm-writeback-* files',
    drillResidualWritebackFiles(ws.libraryDir),
    <String>[],
  );
  c.equal(
    '$prefix: no incoming temp files',
    drillIncomingFiles(ws.libraryDir),
    <String>[],
  );
  c.equal(
    '$prefix: no .part files left',
    drillListFilesUnder(ws.libraryDir, '.part'),
    <String>[],
  );
  drillCheckPreservedTables(c, prefix, db, referenceDb);
}

Future<void> drillRecoverUploadFinal(
  DrillConfig cfg,
  DrillWorkspace ws,
  DrillChecks c,
  Map<String, Object?> evidence,
) async {
  final seed = ws.readJson(ws.seedPath);
  final ready = ws.readJson(ws.readyPath);
  final upload = drillMap(seed['upload']);
  final taskId = upload['taskId']! as String;
  final sha = upload['sha256']! as String;
  final size = upload['sizeBytes']! as int;
  final fileName = upload['fileName']! as String;
  final targetRel = ready['targetRelPath']! as String;
  final targetPath = ws.libraryPath(targetRel);
  final rootId = seed['rootId']! as String;
  final referenceDb = drillMap(seed['preApplyDb']);
  final store = await drillOpenStore(ws);
  final service = UploadService(
    store: store,
    platform: const FrbUploadPlatform(),
    metadataReader: readAudioMetadataWithFrb,
  );

  c.equal('ready checkpoint', ready['checkpoint'], 'beforeIngest');
  c.equal('ready taskId matches seed', ready['taskId'], taskId);
  c.equal(
    'ready requestId matches seed',
    ready['requestId'],
    upload['requestId'],
  );
  c.equal('ready sha256 matches seed', ready['sha256'], sha);
  c.equal(
    'ready hook snapshot state (complete() started from receiving)',
    ready['taskSnapshotState'],
    'receiving',
  );
  c.equal('ready offset at size', ready['offsetBytes'], size);
  c.equal('done.json absent', File(ws.donePath).existsSync(), false);
  c.equal('still-alive.json absent', File(ws.alivePath).existsSync(), false);

  final preDb = drillCaptureDb(ws.databasePath);
  final preFiles = drillCaptureFiles(ws.libraryDir);
  final preIncoming = drillIncomingFiles(ws.libraryDir);
  final preResiduals = drillResidualWritebackFiles(ws.libraryDir);
  final preTask = drillFindRow(
    preDb['upload_tasks'],
    (Map<String, Object?> r) => r['id'] == taskId,
  );
  final preTracks = drillRows(preDb['tracks']);
  final preTargetExists = File(targetPath).existsSync();
  final preTargetSha = preTargetExists ? drillFileSha(targetPath) : null;
  evidence['preRecovery'] = <String, Object?>{
    'db': preDb,
    'libraryFiles': preFiles,
    'incomingFiles': preIncoming,
    'residualWritebackFiles': preResiduals,
    'targetExists': preTargetExists,
    'targetSha256': preTargetSha,
    'ready': ready,
  };

  // The rename already produced the final file; ingestion has not run.
  c.equal('pre: task state merging', preTask?['state'], 'merging');
  c.equal(
    'pre: task target_rel_path persisted',
    preTask?['target_rel_path'],
    targetRel,
  );
  c.equal('pre: task offset at size', preTask?['offset_bytes'], size);
  c.equal('pre: task result_track_id null', preTask?['result_track_id'], null);
  c.equal('pre: task error_code null', preTask?['error_code'], null);
  c.equal('pre: task not recovered yet', preTask?['recovered'], 0);
  c.equal('pre: no tracks ingested', preTracks.length, 0);
  c.equal('pre: final file exists', preTargetExists, true);
  c.equal('pre: final file holds declared sha', preTargetSha, sha);
  c.equal(
    'pre: final file size',
    preTargetExists ? File(targetPath).lengthSync() : null,
    size,
  );
  c.equal(
    'pre: library files are just final file',
    preFiles.keys.toSet(),
    <String>{targetRel},
  );
  c.equal('pre: .part moved to final name', preIncoming, <String>[]);
  c.equal('pre: no writeback residuals', preResiduals, <String>[]);
  c.equal(
    'pre: no .part files anywhere',
    drillListFilesUnder(ws.libraryDir, '.part'),
    <String>[],
  );
  c.equal(
    'pre: upload task count 1',
    drillRows(preDb['upload_tasks']).length,
    1,
  );

  final summary1 = await service.recoverAndCleanup();
  final postDb = drillCaptureDb(ws.databasePath);
  final postFiles = drillCaptureFiles(ws.libraryDir);
  evidence['firstRecovery'] = <String, Object?>{
    'summary': <String, Object?>{
      'expiredReceiving': summary1.expiredReceiving,
      'deletedTerminalTasks': summary1.deletedTerminalTasks,
      'recoveredReceiving': summary1.recoveredReceiving,
      'recoveredMerging': summary1.recoveredMerging,
      'failedTasks': summary1.failedTasks,
      'skippedTasks': summary1.skippedTasks,
      'deletedTempFiles': summary1.deletedTempFiles,
      'deletedOrphanParts': summary1.deletedOrphanParts,
      'issues': <Map<String, Object?>>[
        for (final issue in summary1.issues)
          <String, Object?>{
            'operation': issue.operation,
            'code': issue.code,
            'message': issue.message,
            'taskId': issue.taskId,
          },
      ],
    },
    'db': postDb,
    'libraryFiles': postFiles,
  };
  c.equal('recover: recoveredMerging', summary1.recoveredMerging, 1);
  c.equal('recover: recoveredReceiving', summary1.recoveredReceiving, 0);
  c.equal('recover: failedTasks', summary1.failedTasks, 0);
  c.equal('recover: skippedTasks', summary1.skippedTasks, 0);
  c.equal('recover: issues empty', summary1.issues, <Object?>[]);
  await drillCheckUploadCompleted(
    c: c,
    prefix: 'recovered',
    ws: ws,
    db: postDb,
    files: postFiles,
    taskId: taskId,
    targetRel: targetRel,
    sha: sha,
    size: size,
    fileName: fileName,
    rootId: rootId,
    referenceDb: referenceDb,
  );
  final recoveredTask = await store.getUploadTask(taskId);
  c.equal(
    'recovered store: task completed',
    recoveredTask?.state,
    UploadTaskState.completed,
  );
  c.equal(
    'recovered store: result track id',
    recoveredTask?.resultTrackId,
    drillRows(postDb['tracks']).first['id'],
  );
  c.equal(
    'recovered store: track queryable',
    (await store.getTrack(recoveredTask!.resultTrackId!))?.relativePath,
    targetRel,
  );
  c.equal('recovered store: countTracks 1', await store.countTracks(), 1);

  // Repeated recoverAndCleanup and complete() are idempotent.
  final summary2 = await service.recoverAndCleanup();
  final post2Db = drillCaptureDb(ws.databasePath);
  final post2Files = drillCaptureFiles(ws.libraryDir);
  c.equal('recover2: recoveredMerging 0', summary2.recoveredMerging, 0);
  c.equal('recover2: recoveredReceiving 0', summary2.recoveredReceiving, 0);
  c.equal('recover2: failedTasks 0', summary2.failedTasks, 0);
  c.equal('recover2: skippedTasks 0', summary2.skippedTasks, 0);
  c.equal('recover2: issues empty', summary2.issues, <Object?>[]);
  c.equal('recover2: DB snapshot unchanged', post2Db, postDb);
  c.equal('recover2: files unchanged', post2Files, postFiles);
  final completeAgain = await service.complete(taskId);
  c.equal(
    'complete again: status completed',
    completeAgain.status,
    'completed',
  );
  c.equal(
    'complete again: same track',
    completeAgain.trackId,
    recoveredTask.resultTrackId,
  );
  final post3Db = drillCaptureDb(ws.databasePath);
  c.equal('complete again: DB unchanged', post3Db, postDb);
  final summary3 = await service.recoverAndCleanup();
  c.equal('recover3: no issues', summary3.issues, <Object?>[]);

  // A manual rescan must not duplicate the uploaded track or bump its version.
  final scan = await store.rescanRoot(rootId, readAudioMetadataWithFrb);
  final postScanDb = drillCaptureDb(ws.databasePath);
  final scanTrack = drillFindRow(
    postScanDb['tracks'],
    (Map<String, Object?> r) => r['id'] == recoveredTask.resultTrackId,
  );
  c.equal('rescan: added 0', scan.added, 0);
  c.equal('rescan: updated 0', scan.updated, 0);
  c.equal('rescan: unchanged 1', scan.unchanged, 1);
  c.equal('rescan: errors 0', scan.errors, 0);
  c.equal('rescan: still one track', drillRows(postScanDb['tracks']).length, 1);
  c.equal('rescan: version still 1', scanTrack?['metadata_version'], 1);
  c.equal('rescan: content_sha256 kept', scanTrack?['content_sha256'], sha);
  evidence['secondRecovery'] = <String, Object?>{
    'db': post2Db,
    'libraryFiles': post2Files,
  };
  evidence['afterRescan'] = <String, Object?>{'db': postScanDb};
  await store.close();
}

Future<void> drillRecoverUploadChunk(
  DrillConfig cfg,
  DrillWorkspace ws,
  DrillChecks c,
  Map<String, Object?> evidence,
) async {
  final repo = drillFindRepoRoot();
  final seed = ws.readJson(ws.seedPath);
  final ready = ws.readJson(ws.readyPath);
  final upload = drillMap(seed['upload']);
  final taskId = upload['taskId']! as String;
  final sha = upload['sha256']! as String;
  final size = upload['sizeBytes']! as int;
  final fileName = upload['fileName']! as String;
  final rootId = seed['rootId']! as String;
  final chunkLength = upload['chunkLength']! as int;
  final chunkSha = upload['chunkSha256']! as String;
  final referenceDb = drillMap(seed['preApplyDb']);
  final bytes = await File(
    p.join(repo.path, 'fixtures', 'audio', drillUploadSourceFixture),
  ).readAsBytes();
  final partRel = ready['partRelPath']! as String;
  final partPath = ws.libraryPath(partRel);
  final store = await drillOpenStore(ws);
  final service = UploadService(
    store: store,
    platform: const FrbUploadPlatform(),
    metadataReader: readAudioMetadataWithFrb,
  );

  c.equal('ready checkpoint', ready['checkpoint'], 'beforeChunkOffsetUpdate');
  c.equal('ready taskId matches seed', ready['taskId'], taskId);
  c.equal('ready chunkLength matches seed', ready['chunkLength'], chunkLength);
  c.equal('ready chunkSha256 matches seed', ready['chunkSha256'], chunkSha);
  c.equal(
    'ready task offset before DB update is 0',
    ready['offsetBytesInTask'],
    0,
  );
  c.equal('done.json absent', File(ws.donePath).existsSync(), false);
  c.equal('still-alive.json absent', File(ws.alivePath).existsSync(), false);

  final preDb = drillCaptureDb(ws.databasePath);
  final preTask = drillFindRow(
    preDb['upload_tasks'],
    (Map<String, Object?> r) => r['id'] == taskId,
  );
  final partExists = File(partPath).existsSync();
  final partSize = partExists ? File(partPath).lengthSync() : null;
  final partSha = partExists ? drillFileSha(partPath) : null;
  evidence['preRecovery'] = <String, Object?>{
    'db': preDb,
    'libraryFiles': drillCaptureFiles(ws.libraryDir),
    'partPath': partPath,
    'partExists': partExists,
    'partSize': partSize,
    'partSha256': partSha,
    'incomingFiles': drillIncomingFiles(ws.libraryDir),
    'ready': ready,
  };
  c.equal('pre: task state receiving', preTask?['state'], 'receiving');
  c.equal('pre: DB offset not advanced', preTask?['offset_bytes'], 0);
  c.equal('pre: task target_rel_path null', preTask?['target_rel_path'], null);
  c.equal('pre: task result_track_id null', preTask?['result_track_id'], null);
  c.equal('pre: task not recovered yet', preTask?['recovered'], 0);
  c.equal('pre: no tracks', drillRows(preDb['tracks']).length, 0);
  c.equal('pre: part file exists', partExists, true);
  c.equal(
    'pre: part file holds unpersisted chunk bytes',
    partSize,
    chunkLength,
  );
  c.equal('pre: part file sha equals chunk sha', partSha, chunkSha);
  c.equal(
    'pre: final target file not created',
    File(ws.libraryPath('Uploads/$fileName')).existsSync(),
    false,
  );
  c.equal(
    'pre: incoming files just the part',
    drillIncomingFiles(ws.libraryDir),
    <String>[partRel],
  );

  final summary1 = await service.recoverAndCleanup();
  final postDb = drillCaptureDb(ws.databasePath);
  final postTask = drillFindRow(
    postDb['upload_tasks'],
    (Map<String, Object?> r) => r['id'] == taskId,
  );
  final partSizeAfter = File(partPath).lengthSync();
  evidence['firstRecovery'] = <String, Object?>{
    'summary': <String, Object?>{
      'recoveredReceiving': summary1.recoveredReceiving,
      'recoveredMerging': summary1.recoveredMerging,
      'failedTasks': summary1.failedTasks,
      'skippedTasks': summary1.skippedTasks,
      'deletedTempFiles': summary1.deletedTempFiles,
      'deletedOrphanParts': summary1.deletedOrphanParts,
      'issues': <Map<String, Object?>>[
        for (final issue in summary1.issues)
          <String, Object?>{
            'operation': issue.operation,
            'code': issue.code,
            'message': issue.message,
            'taskId': issue.taskId,
          },
      ],
    },
    'db': postDb,
    'partSize': partSizeAfter,
  };
  c.equal('recover: recoveredReceiving', summary1.recoveredReceiving, 1);
  c.equal('recover: recoveredMerging', summary1.recoveredMerging, 0);
  c.equal('recover: failedTasks', summary1.failedTasks, 0);
  c.equal('recover: skippedTasks', summary1.skippedTasks, 0);
  c.equal('recover: issues empty', summary1.issues, <Object?>[]);
  c.equal('recover: task stays receiving', postTask?['state'], 'receiving');
  c.equal('recover: DB offset stays 0', postTask?['offset_bytes'], 0);
  c.equal('recover: task recovered flag', postTask?['recovered'], 1);
  c.equal('recover: part truncated to DB offset', partSizeAfter, 0);
  c.equal('recover: part still exists', File(partPath).existsSync(), true);
  c.equal('recover: no tracks', drillRows(postDb['tracks']).length, 0);
  c.equal(
    'recover: target still absent',
    File(ws.libraryPath('Uploads/$fileName')).existsSync(),
    false,
  );

  final summary2 = await service.recoverAndCleanup();
  final post2Db = drillCaptureDb(ws.databasePath);
  // recoverAndCleanup re-examines every open receiving task on each call;
  // the second pass still sees the open task but must not change bytes/DB.
  c.equal(
    'recover2: open receiving task examined again',
    summary2.recoveredReceiving,
    1,
  );
  c.equal('recover2: failedTasks 0', summary2.failedTasks, 0);
  c.equal('recover2: issues empty', summary2.issues, <Object?>[]);
  c.equal('recover2: DB snapshot unchanged', post2Db, postDb);
  c.equal('recover2: part still length 0', File(partPath).lengthSync(), 0);

  // Resume from the persisted offset and finish normally in this process.
  final status = await service.status(taskId);
  c.equal(
    'resume: status exposes persisted offset 0',
    status.task.offsetBytes,
    0,
  );
  final chunk = await service.appendChunk(taskId, 0, bytes);
  c.equal('resume: offset after full chunk', chunk.offsetBytes, size);
  final completed = await service.complete(taskId);
  final postDb2 = drillCaptureDb(ws.databasePath);
  final postFiles2 = drillCaptureFiles(ws.libraryDir);
  final completedTask = await store.getUploadTask(taskId);
  final targetRel = completedTask!.targetRelPath!;
  c.equal('resume: complete status completed', completed.status, 'completed');
  c.equal(
    'resume: target is final Uploads path',
    targetRel,
    'Uploads/$fileName',
  );
  evidence['resumeCompletion'] = <String, Object?>{
    'targetRelPath': targetRel,
    'trackId': completed.trackId,
    'db': postDb2,
    'libraryFiles': postFiles2,
  };
  await drillCheckUploadCompleted(
    c: c,
    prefix: 'resumed',
    ws: ws,
    db: postDb2,
    files: postFiles2,
    taskId: taskId,
    targetRel: targetRel,
    sha: sha,
    size: size,
    fileName: fileName,
    rootId: rootId,
    referenceDb: referenceDb,
  );
  final summary3 = await service.recoverAndCleanup();
  final post3Db = drillCaptureDb(ws.databasePath);
  c.equal(
    'resume recover: recoveredReceiving 0',
    summary3.recoveredReceiving,
    0,
  );
  c.equal('resume recover: recoveredMerging 0', summary3.recoveredMerging, 0);
  c.equal('resume recover: issues empty', summary3.issues, <Object?>[]);
  c.equal('resume recover: DB snapshot unchanged', post3Db, postDb2);
  await store.close();
}

// ---------------------------------------------------------------------------
// Normal baseline (no kill): apply/upload, recover twice, replay.
// ---------------------------------------------------------------------------

Future<void> drillRunBaseline(
  DrillConfig cfg,
  DrillWorkspace ws,
  DrillChecks c,
  Map<String, Object?> evidence,
) async {
  final repo = drillFindRepoRoot();
  ws.ensureDirs();
  if (File(ws.seedPath).existsSync() || File(ws.readyPath).existsSync()) {
    throw StateError('baseline requires a fresh work root');
  }
  final store = await drillOpenStore(ws);
  const tagPlatform = FrbTagWritePlatform();
  final tagService = TagWriteService(
    store: store,
    platform: tagPlatform,
    coverStageDir: ws.stageDir,
  );
  final seed = await drillSeedWbLibrary(
    ws: ws,
    repo: repo,
    store: store,
    tagService: tagService,
    scenario: 'baseline',
  );
  final baseVersion = seed['baseVersion']! as int;
  final targetTrackId = seed['targetTrackId']! as String;
  final targetRel = seed['targetRelativePath']! as String;
  final targetPath = ws.libraryPath(targetRel);
  final fields = drillMap(seed['fields']);
  final cover = drillMap(seed['cover']);
  final coverSha = cover['sha256']! as String;
  final preApplyDb = drillMap(seed['preApplyDb']);

  // --- Normal apply (no hooks). -------------------------------------------
  final applied = await tagService.apply(drillOriginalRequest(seed));
  final applyDb = drillCaptureDb(ws.databasePath);
  final applyFiles = drillCaptureFiles(ws.libraryDir);
  final applyTrack = drillFindRow(
    applyDb['tracks'],
    (Map<String, Object?> r) => r['id'] == targetTrackId,
  );
  final applyJob = drillRows(applyDb['tag_write_jobs']).first;
  final applySha = drillFileSha(targetPath);
  c.equal('baseline apply: replayed false', applied.replayed, false);
  c.equal(
    'baseline apply: version 2',
    applied.snapshot.metadataVersion,
    baseVersion + 1,
  );
  c.equal('baseline apply: title', applyTrack?['title'], fields['title']);
  c.equal(
    'baseline apply: DB content_sha256',
    applyTrack?['content_sha256'],
    applySha,
  );
  c.equal('baseline apply: job completed', applyJob['state'], 'completed');
  c.equal('baseline apply: job recovered flag 0', applyJob['recovered'], 0);
  c.equal(
    'baseline apply: stage cleaned',
    drillRows(applyDb['cover_stage']).length,
    0,
  );
  c.equal(
    'baseline apply: stage dir empty',
    drillCaptureFiles(ws.stageDir),
    <String, Object?>{},
  );
  c.equal(
    'baseline apply: cover cache exists',
    File(p.join(ws.coverDir, '$coverSha.jpg')).existsSync(),
    true,
  );
  c.equal(
    'baseline apply: no residuals',
    drillResidualWritebackFiles(ws.libraryDir),
    <String>[],
  );
  c.equal(
    'baseline apply: temp gone',
    File(p.join(ws.libraryDir, tagTempNameForJob(applyJob['id']! as String)))
        .existsSync(),
    false,
  );
  c.equal(
    'baseline apply: backup gone',
    File(p.join(ws.libraryDir, tagBackupNameForJob(applyJob['id']! as String)))
        .existsSync(),
    false,
  );
  c.equal(
    'baseline apply: non-target files unchanged',
    drillFilesWithout(applyFiles, targetRel),
    drillFilesWithout(drillMap(seed['preApplyFiles']), targetRel),
  );
  drillCheckPreservedTables(c, 'baseline apply', applyDb, preApplyDb);
  c.equal(
    'baseline apply: other tracks unchanged',
    drillOtherTracks(applyDb['tracks'], targetTrackId),
    drillOtherTracks(preApplyDb['tracks'], targetTrackId),
  );
  final applyIdentity = await tagPlatform.fileIdentity(targetPath);
  c.equal(
    'baseline apply: DB identity matches file',
    <Object?>[applyTrack?['volume_serial_hex'], applyTrack?['file_id_hex']],
    <Object?>[applyIdentity?.volumeSerialHex, applyIdentity?.fileIdHex],
  );

  // --- Two normal recover() calls are no-ops. ------------------------------
  await tagService.recover();
  final recover1Db = drillCaptureDb(ws.databasePath);
  final recover1Files = drillCaptureFiles(ws.libraryDir);
  c.equal('baseline recover1: DB unchanged', recover1Db, applyDb);
  c.equal('baseline recover1: files unchanged', recover1Files, applyFiles);
  await tagService.recover();
  final recover2Db = drillCaptureDb(ws.databasePath);
  final recover2Files = drillCaptureFiles(ws.libraryDir);
  c.equal('baseline recover2: DB unchanged', recover2Db, recover1Db);
  c.equal('baseline recover2: files unchanged', recover2Files, recover1Files);
  final recover2Track = drillFindRow(
    recover2Db['tracks'],
    (Map<String, Object?> r) => r['id'] == targetTrackId,
  );
  c.equal(
    'baseline recover2: version still 2',
    recover2Track?['metadata_version'],
    baseVersion + 1,
  );
  c.equal(
    'baseline recover2: still one completed job',
    drillJobs(recover2Db, 'completed').length,
    1,
  );
  evidence['baselineWb'] = <String, Object?>{
    'applyDb': applyDb,
    'recover1Db': recover1Db,
    'recover2Db': recover2Db,
    'libraryFiles': recover2Files,
  };

  // --- Completed replay of the same requestId. ----------------------------
  final replay = await tagService.apply(drillOriginalRequest(seed));
  final replayDb = drillCaptureDb(ws.databasePath);
  c.equal('baseline replay: replayed true', replay.replayed, true);
  c.equal(
    'baseline replay: version unchanged',
    replay.snapshot.metadataVersion,
    baseVersion + 1,
  );
  c.equal('baseline replay: DB unchanged', replayDb, recover2Db);

  // --- Normal upload + two recoverAndCleanup calls (no kill). -------------
  final bytes = await File(
    p.join(repo.path, 'fixtures', 'audio', drillUploadSourceFixture),
  ).readAsBytes();
  final uploadSha = drillSha256(bytes);
  const uploadName = 'baseline-upload.mp3';
  final uploadService = UploadService(
    store: store,
    platform: const FrbUploadPlatform(),
    metadataReader: readAudioMetadataWithFrb,
  );
  final init = await uploadService.init(
    UploadInitRequest(
      requestId: 'kill-baseline-upload-0001',
      fileName: uploadName,
      size: bytes.length,
      sha256: uploadSha,
    ),
  );
  final task = init.task;
  if (task == null) throw StateError('baseline upload init reported duplicate');
  await uploadService.appendChunk(task.id, 0, bytes);
  final completed = await uploadService.complete(task.id);
  final uploadedTask = await store.getUploadTask(task.id);
  final uploadRel = uploadedTask!.targetRelPath!;
  final uploadDb = drillCaptureDb(ws.databasePath);
  final uploadFiles = drillCaptureFiles(ws.libraryDir);
  c.equal('baseline upload: status completed', completed.status, 'completed');
  c.equal('baseline upload: target path', uploadRel, 'Uploads/$uploadName');
  await drillCheckUploadCompleted(
    c: c,
    prefix: 'baseline upload',
    ws: ws,
    db: uploadDb,
    files: uploadFiles,
    taskId: task.id,
    targetRel: uploadRel,
    sha: uploadSha,
    size: bytes.length,
    fileName: uploadName,
    rootId: seed['rootId']! as String,
    referenceDb: preApplyDb,
    expectedTrackCount: 4,
    onlyLibraryFile: false,
    expectedRecovered: 0,
  );
  final uploadTrackRow = drillFindRow(
    uploadDb['tracks'],
    (Map<String, Object?> r) => r['id'] == completed.trackId,
  );
  c.equal(
    'baseline upload: earlier three tracks unchanged',
    drillRows(uploadDb['tracks'])
        .where((Map<String, Object?> r) => r['id'] != completed.trackId)
        .toList(growable: false),
    drillRows(recover2Db['tracks']),
  );
  c.equal('baseline upload: track row exists', uploadTrackRow != null, true);
  final upSummary1 = await uploadService.recoverAndCleanup();
  final upDb1 = drillCaptureDb(ws.databasePath);
  final upFiles1 = drillCaptureFiles(ws.libraryDir);
  c.equal(
    'baseline upload recover1: recoveredMerging 0',
    upSummary1.recoveredMerging,
    0,
  );
  c.equal(
    'baseline upload recover1: recoveredReceiving 0',
    upSummary1.recoveredReceiving,
    0,
  );
  c.equal('baseline upload recover1: skipped 0', upSummary1.skippedTasks, 0);
  c.equal('baseline upload recover1: failed 0', upSummary1.failedTasks, 0);
  c.equal(
    'baseline upload recover1: issues empty',
    upSummary1.issues,
    <Object?>[],
  );
  c.equal('baseline upload recover1: DB unchanged', upDb1, uploadDb);
  c.equal('baseline upload recover1: files unchanged', upFiles1, uploadFiles);
  final upSummary2 = await uploadService.recoverAndCleanup();
  final upDb2 = drillCaptureDb(ws.databasePath);
  c.equal(
    'baseline upload recover2: recoveredMerging 0',
    upSummary2.recoveredMerging,
    0,
  );
  c.equal(
    'baseline upload recover2: issues empty',
    upSummary2.issues,
    <Object?>[],
  );
  c.equal('baseline upload recover2: DB unchanged', upDb2, upDb1);
  evidence['baselineUpload'] = <String, Object?>{
    'taskId': task.id,
    'trackId': completed.trackId,
    'targetRelPath': uploadRel,
    'uploadDb': uploadDb,
    'recover1Db': upDb1,
    'recover2Db': upDb2,
    'libraryFiles': upFiles1,
  };
  await store.close();
}

// ---------------------------------------------------------------------------
// Real file occupancy / read-only attribute (no ACL edits, no elevation).
// ---------------------------------------------------------------------------

Future<void> drillRunLock(
  DrillConfig cfg,
  DrillWorkspace ws,
  DrillChecks c,
  Map<String, Object?> evidence,
) async {
  final repo = drillFindRepoRoot();
  ws.ensureDirs();
  if (File(ws.seedPath).existsSync() || File(ws.readyPath).existsSync()) {
    throw StateError('lock scenario requires a fresh work root');
  }
  final store = await drillOpenStore(ws);
  const platform = FrbTagWritePlatform();
  final service = TagWriteService(
    store: store,
    platform: platform,
    coverStageDir: ws.stageDir,
  );
  final seed = await drillSeedWbLibrary(
    ws: ws,
    repo: repo,
    store: store,
    tagService: service,
    scenario: 'lock',
    withCover: false,
  );
  final baseVersion = seed['baseVersion']! as int;
  final targetTrackId = seed['targetTrackId']! as String;
  final targetRel = seed['targetRelativePath']! as String;
  final targetPath = ws.libraryPath(targetRel);
  final originalSha = seed['originalFileSha256']! as String;
  final preApplyDb = drillMap(seed['preApplyDb']);
  final originalTitle = seed['originalTitle'];

  List<Map<String, Object?>> activeJobs(Map<String, Object?> db) =>
      drillRows(db['tag_write_jobs'])
          .where(
            (Map<String, Object?> j) => tagActiveJobStates.contains(j['state']),
          )
          .toList(growable: false);

  Future<(TagWriteException?, Object?, Map<String, Object?>)> attempt(
    String label,
    String requestId, {
    bool targetReadable = true,
  }) async {
    TagWriteException? structured;
    Object? other;
    try {
      await service.apply(
        TagWriteRequest(
          requestId: requestId,
          trackId: targetTrackId,
          baseVersion: baseVersion,
          fields: <String, String?>{'title': 'killdrill $label 标题'},
          coverAction: TagCoverAction.keep,
        ),
      );
    } on TagWriteException catch (error) {
      structured = error;
    } catch (error) {
      other = error;
    }
    final db = drillCaptureDb(ws.databasePath);
    c.equal(
      '$label: rejected with TagWriteException',
      structured != null,
      true,
    );
    c.equal('$label: no unexpected exception type', other, null);
    if (targetReadable) {
      c.equal(
        '$label: original file bytes unchanged',
        drillFileSha(targetPath),
        originalSha,
      );
    } else {
      var blocked = false;
      try {
        drillFileSha(targetPath);
      } on FileSystemException {
        blocked = true;
      }
      c.equal(
        '$label: target still exclusively locked while held',
        blocked,
        true,
      );
    }
    final track = drillFindRow(
      db['tracks'],
      (Map<String, Object?> r) => r['id'] == targetTrackId,
    );
    c.equal(
      '$label: DB version stays 1',
      track?['metadata_version'],
      baseVersion,
    );
    c.equal('$label: DB title stays original', track?['title'], originalTitle);
    c.equal(
      '$label: DB content_sha256 stays null',
      track?['content_sha256'],
      null,
    );
    c.equal('$label: no active journal', activeJobs(db), <Object?>[]);
    c.equal(
      '$label: no writeback temp/backup files',
      drillResidualWritebackFiles(ws.libraryDir),
      <String>[],
    );
    c.equal('$label: still three tracks', drillRows(db['tracks']).length, 3);
    drillCheckPreservedTables(c, label, db, preApplyDb);
    return (structured, other, db);
  }

  // --- 1. Exclusive handle held by another real OS process. ----------------
  final holderScript = File(p.join(ws.stateDir, 'hold-exclusive.ps1'));
  holderScript.writeAsStringSync(
    <String>[
      r'$path = $args[0]',
      r'$ready = $args[1]',
      r'$fs = [System.IO.File]::Open($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)',
      'try {',
      r"  Set-Content -LiteralPath $ready -Value 'LOCKED' -Encoding ASCII",
      '  Start-Sleep -Seconds 120',
      '} finally {',
      r'  $fs.Close()',
      '}',
      '',
    ].join('\n'),
    flush: true,
  );
  final readyFile = p.join(ws.stateDir, 'exclusive-lock-ready.txt');
  if (File(readyFile).existsSync()) File(readyFile).deleteSync();
  Process? holder;
  try {
    holder = await Process.start('powershell.exe', <String>[
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      holderScript.path,
      targetPath,
      readyFile,
    ]);
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (!File(readyFile).existsSync() && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    final locked = File(readyFile).existsSync();
    c.equal(
      'exclusive lock: holder process opened target with FileShare.None',
      locked,
      true,
    );
    if (locked) {
      final (error, other, db) = await attempt(
        'exclusive-lock',
        'kill-lock-exclusive-0001',
        targetReadable: false,
      );
      evidence['exclusiveLock'] = <String, Object?>{
        'holderPid': holder.pid,
        'errorCode': error?.code,
        'errorMessage': error?.message,
        'otherError': other?.toString(),
        'db': db,
      };
    }
  } finally {
    if (holder != null) {
      holder.kill();
      try {
        await holder.exitCode.timeout(const Duration(seconds: 5));
      } catch (_) {
        // The holder is a disposable helper that exits after 120s anyway.
      }
    }
  }
  c.equal(
    'exclusive lock: target file bytes unchanged after release',
    drillFileSha(targetPath),
    originalSha,
  );

  // --- 2. Read-only attribute on the target file. --------------------------
  final setRo = await Process.run('attrib', <String>['+R', targetPath]);
  c.equal('read-only: attrib +R exit code', setRo.exitCode, 0);
  Map<String, Object?> roDb = <String, Object?>{};
  try {
    final (error, other, db) = await attempt(
      'read-only',
      'kill-lock-readonly-0001',
    );
    roDb = db;
    evidence['readOnlyAttribute'] = <String, Object?>{
      'errorCode': error?.code,
      'errorMessage': error?.message,
      'otherError': other?.toString(),
      'db': db,
    };
  } finally {
    final clearRo = await Process.run('attrib', <String>['-R', targetPath]);
    c.equal('read-only: attrib -R exit code', clearRo.exitCode, 0);
  }

  // After releasing the attribute a fresh request succeeds on version 1.
  final recovered = await service.apply(
    TagWriteRequest(
      requestId: 'kill-lock-after-0001',
      trackId: targetTrackId,
      baseVersion: baseVersion,
      fields: <String, String?>{'title': 'killdrill lock v2 标题'},
      coverAction: TagCoverAction.keep,
    ),
  );
  final postDb = drillCaptureDb(ws.databasePath);
  final postTrack = drillFindRow(
    postDb['tracks'],
    (Map<String, Object?> r) => r['id'] == targetTrackId,
  );
  final postSha = drillFileSha(targetPath);
  c.equal('after release: apply replayed false', recovered.replayed, false);
  c.equal(
    'after release: version 2',
    postTrack?['metadata_version'],
    baseVersion + 1,
  );
  c.equal('after release: title', postTrack?['title'], 'killdrill lock v2 标题');
  c.equal(
    'after release: DB content_sha256 matches file',
    postTrack?['content_sha256'],
    postSha,
  );
  c.equal('after release: file changed', postSha == originalSha, false);
  c.equal(
    'after release: completed job exists',
    drillJobs(postDb, 'completed').length,
    1,
  );
  c.equal('after release: no active journal', activeJobs(postDb), <Object?>[]);
  c.equal(
    'after release: no residuals',
    drillResidualWritebackFiles(ws.libraryDir),
    <String>[],
  );
  c.equal(
    'after release: no backup/temp files',
    drillCaptureFiles(ws.stageDir),
    <String, Object?>{},
  );
  c.equal(
    'after release: other tracks unchanged',
    drillOtherTracks(postDb['tracks'], targetTrackId),
    drillOtherTracks(preApplyDb['tracks'], targetTrackId),
  );
  drillCheckPreservedTables(c, 'after release', postDb, preApplyDb);
  await service.recover();
  final recoverDb = drillCaptureDb(ws.databasePath);
  c.equal('after release: recover leaves DB unchanged', recoverDb, postDb);
  await service.recover();
  final recover2Db = drillCaptureDb(ws.databasePath);
  c.equal(
    'after release: second recover leaves DB unchanged',
    recover2Db,
    recoverDb,
  );
  c.equal(
    'read-only attempt left only terminal jobs',
    activeJobs(roDb),
    <Object?>[],
  );
  evidence['afterRelease'] = <String, Object?>{
    'roDb': roDb,
    'postDb': postDb,
    'recoverDb': recoverDb,
    'recover2Db': recover2Db,
  };
  await store.close();
}
// ---------------------------------------------------------------------------
// Entry point used by the gated test.
// ---------------------------------------------------------------------------

Future<Map<String, Object?>> drillExecute(DrillConfig cfg) async {
  final ws = DrillWorkspace(cfg.rootPath);
  final checks = DrillChecks();
  final evidence = <String, Object?>{};
  if (cfg.phase != drillPhaseRecover) ws.ensureDirs();
  try {
    if (cfg.phase == drillPhaseChild) {
      await drillChildPhase(cfg, ws, checks);
      checks.fail('child-returned', 'child phase returned without self-kill');
    } else if (cfg.phase == drillPhaseRecover) {
      switch (cfg.scenario) {
        case drillScenarioWbA:
        case drillScenarioWbB:
          await drillRecoverWb(cfg, ws, checks, evidence);
        case drillScenarioUploadFinal:
          await drillRecoverUploadFinal(cfg, ws, checks, evidence);
        case drillScenarioUploadChunk:
          await drillRecoverUploadChunk(cfg, ws, checks, evidence);
        default:
          throw StateError('scenario ${cfg.scenario} has no recover phase');
      }
    } else if (cfg.phase == drillPhaseRun) {
      if (cfg.scenario == drillScenarioBaseline) {
        await drillRunBaseline(cfg, ws, checks, evidence);
      } else if (cfg.scenario == drillScenarioLock) {
        await drillRunLock(cfg, ws, checks, evidence);
      } else {
        throw StateError('scenario ${cfg.scenario} has no run phase');
      }
    } else {
      throw StateError('unsupported drill phase: ${cfg.phase}');
    }
  } catch (error, stack) {
    checks.fail('unhandled-exception', '$error', stack.toString());
  }
  final result = <String, Object?>{
    'scenario': cfg.scenario,
    'phase': cfg.phase,
    'ok': checks.failures.isEmpty,
    'failures': checks.failures,
    'checks': checks.toJson(),
    'evidence': evidence,
    'finishedAtUtc': DateTime.now().toUtc().toIso8601String(),
  };
  ws.writeJson(ws.resultPath, result);
  if (cfg.phase != drillPhaseChild) {
    ws.writeJson(ws.donePath, <String, Object?>{
      'scenario': cfg.scenario,
      'phase': cfg.phase,
      'ok': result['ok'],
      'completedAtUtc': DateTime.now().toUtc().toIso8601String(),
    });
  }
  return result;
}
