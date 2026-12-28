import 'dart:io';

import 'package:drift/drift.dart';

import '../library/app_database.dart';
import '../library/cover_cache.dart';
import 'tag_write_models.dart';

class _StageClaimConflict implements Exception {
  const _StageClaimConflict();
}

class _FinalizeConflict implements Exception {
  const _FinalizeConflict();
}

/// Direct database/storage session for tag write-back. Instances are only
/// created by [LibraryStore.runExclusive] while the store's single-writer
/// queue is held; callers must not use a session outside that callback.
/// The service never re-enters serialized LibraryStore methods from here.
class TagWriteStoreSession {
  TagWriteStoreSession(this._db, this._coverCache);

  final AppDatabase _db;
  final CoverCache _coverCache;

  String get coverCacheDir => _coverCache.directoryPath;

  Future<TrackRow?> readTrackRow(String trackId) {
    return (_db.select(
      _db.tracks,
    )..where((t) => t.id.equals(trackId))).getSingleOrNull();
  }

  Future<LibraryRootRow?> readRootRow(String rootId) {
    return (_db.select(
      _db.libraryRoots,
    )..where((t) => t.id.equals(rootId))).getSingleOrNull();
  }

  Future<TagWriteJobRow?> findJobByRequestId(String requestId) {
    return (_db.select(
      _db.tagWriteJobs,
    )..where((t) => t.requestId.equals(requestId))).getSingleOrNull();
  }

  Future<TagWriteJobRow?> findJobById(String jobId) {
    return (_db.select(
      _db.tagWriteJobs,
    )..where((t) => t.id.equals(jobId))).getSingleOrNull();
  }

  /// All jobs ordered by creation time then id (deterministic recovery order).
  Future<List<TagWriteJobRow>> listAllJobs() {
    return (_db.select(_db.tagWriteJobs)..orderBy([
          (t) => OrderingTerm.asc(t.createdAt),
          (t) => OrderingTerm.asc(t.id),
        ]))
        .get();
  }

  Future<TagWriteJobRow?> findActiveJobForTrack(String trackId) async {
    final rows =
        await (_db.select(_db.tagWriteJobs)
              ..where(
                (t) =>
                    t.trackId.equals(trackId) &
                    t.state.isIn(tagActiveJobStates),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
            .get();
    return rows.isEmpty ? null : rows.first;
  }

  Future<CoverStageRow?> readCoverStage(String stageId) {
    return (_db.select(
      _db.coverStages,
    )..where((t) => t.id.equals(stageId))).getSingleOrNull();
  }

  Future<List<CoverStageRow>> listCoverStages() {
    return (_db.select(_db.coverStages)..orderBy([
          (t) => OrderingTerm.asc(t.createdAt),
          (t) => OrderingTerm.asc(t.id),
        ]))
        .get();
  }

  Future<List<CoverStageRow>> listCoverStagesClaimedByJob(String jobId) {
    return (_db.select(
      _db.coverStages,
    )..where((t) => t.claimedByJobId.equals(jobId))).get();
  }

  Future<void> insertCoverStage(CoverStageRow row) async {
    await _db.into(_db.coverStages).insert(row);
  }

  Future<void> deleteCoverStage(String stageId) async {
    await (_db.delete(
      _db.coverStages,
    )..where((t) => t.id.equals(stageId))).go();
  }

  /// Releases a stage owned by [jobId] (sets claimed_by_job_id = NULL) so a
  /// later request can reuse it until TTL. Only the owning job can release it.
  Future<bool> releaseCoverStage(String stageId, String jobId) async {
    final rows =
        await (_db.update(_db.coverStages)..where(
              (t) => t.id.equals(stageId) & t.claimedByJobId.equals(jobId),
            ))
            .write(
              const CoverStagesCompanion(claimedByJobId: Value<String?>(null)),
            );
    return rows == 1;
  }

  /// Inserts [job] and, when [job.coverStageId] is set, atomically claims that
  /// stage (must be unclaimed and unexpired at [now]). Returns false when the
  /// claim fails; in that case the job insert is rolled back too.
  Future<bool> insertJobClaimingStage(
    TagWriteJobRow job, {
    required DateTime now,
  }) async {
    try {
      await _db.transaction(() async {
        await _db.into(_db.tagWriteJobs).insert(job);
        final stageId = job.coverStageId;
        if (stageId != null) {
          final rows =
              await (_db.update(_db.coverStages)..where(
                    (t) =>
                        t.id.equals(stageId) &
                        t.claimedByJobId.isNull() &
                        t.expiresAt.isBiggerThanValue(now),
                  ))
                  .write(
                    CoverStagesCompanion(
                      claimedByJobId: Value<String?>(job.id),
                    ),
                  );
          if (rows != 1) throw const _StageClaimConflict();
        }
      });
      return true;
    } on _StageClaimConflict {
      return false;
    }
  }

  Future<bool> setJobReplacing(
    String jobId, {
    required String writtenSha256,
    String? coverSha256,
    required DateTime now,
    bool markRecovered = false,
  }) async {
    final rows =
        await (_db.update(_db.tagWriteJobs)
              ..where((t) => t.id.equals(jobId) & t.state.equals('preparing')))
            .write(
              TagWriteJobsCompanion(
                state: const Value<String>('replacing'),
                writtenSha256: Value<String?>(writtenSha256),
                coverSha256: Value<String?>(coverSha256),
                errorCode: const Value<String?>(null),
                errorMessage: const Value<String?>(null),
                updatedAt: Value<DateTime>(now),
                recovered: Value<int>(markRecovered ? 1 : 0),
              ),
            );
    return rows == 1;
  }

  Future<bool> setJobRollingBack(
    String jobId, {
    required String? errorCode,
    required String? errorMessage,
    required DateTime now,
    bool markRecovered = false,
  }) async {
    final rows =
        await (_db.update(_db.tagWriteJobs)..where(
              (t) =>
                  t.id.equals(jobId) &
                  t.state.isIn(<String>[
                    'preparing',
                    'replacing',
                    'rolling_back',
                  ]),
            ))
            .write(
              TagWriteJobsCompanion(
                state: const Value<String>('rolling_back'),
                errorCode: Value<String?>(errorCode),
                errorMessage: Value<String?>(errorMessage),
                updatedAt: Value<DateTime>(now),
                recovered: Value<int>(markRecovered ? 1 : 0),
              ),
            );
    return rows == 1;
  }

  Future<bool> setJobError(
    String jobId, {
    required String errorCode,
    String? errorMessage,
    required DateTime now,
    bool markRecovered = false,
  }) async {
    final rows =
        await (_db.update(_db.tagWriteJobs)..where(
              (t) => t.id.equals(jobId) & t.state.isNotIn(tagTerminalJobStates),
            ))
            .write(
              TagWriteJobsCompanion(
                errorCode: Value<String?>(errorCode),
                errorMessage: Value<String?>(errorMessage),
                updatedAt: Value<DateTime>(now),
                recovered: Value<int>(markRecovered ? 1 : 0),
              ),
            );
    return rows == 1;
  }

  Future<bool> setJobFailed(
    String jobId, {
    required String errorCode,
    String? errorMessage,
    required DateTime now,
    bool markRecovered = false,
  }) async {
    final rows =
        await (_db.update(_db.tagWriteJobs)..where(
              (t) => t.id.equals(jobId) & t.state.isIn(tagActiveJobStates),
            ))
            .write(
              TagWriteJobsCompanion(
                state: const Value<String>('failed'),
                errorCode: Value<String?>(errorCode),
                errorMessage: Value<String?>(errorMessage),
                updatedAt: Value<DateTime>(now),
                terminalAt: Value<DateTime?>(now),
                recovered: Value<int>(markRecovered ? 1 : 0),
              ),
            );
    return rows == 1;
  }

  Future<bool> setJobRolledBack(
    String jobId, {
    required String errorCode,
    String? errorMessage,
    required DateTime now,
    bool markRecovered = false,
  }) async {
    final rows =
        await (_db.update(_db.tagWriteJobs)..where(
              (t) => t.id.equals(jobId) & t.state.equals('rolling_back'),
            ))
            .write(
              TagWriteJobsCompanion(
                state: const Value<String>('rolled_back'),
                errorCode: Value<String?>(errorCode),
                errorMessage: Value<String?>(errorMessage),
                updatedAt: Value<DateTime>(now),
                terminalAt: Value<DateTime?>(now),
                recovered: Value<int>(markRecovered ? 1 : 0),
              ),
            );
    return rows == 1;
  }

  /// Transitions replacing -> finalizing without touching tracks (recovery of
  /// the abnormal "job still replacing but DB already new" state).
  Future<bool> markJobFinalizing(
    String jobId, {
    required String writtenSha256,
    String? coverSha256,
    String? finalVolumeSerialHex,
    String? finalFileIdHex,
    required DateTime now,
    bool markRecovered = false,
  }) async {
    final rows =
        await (_db.update(_db.tagWriteJobs)
              ..where((t) => t.id.equals(jobId) & t.state.equals('replacing')))
            .write(
              TagWriteJobsCompanion(
                state: const Value<String>('finalizing'),
                writtenSha256: Value<String?>(writtenSha256),
                coverSha256: Value<String?>(coverSha256),
                finalVolumeSerialHex: Value<String?>(finalVolumeSerialHex),
                finalFileIdHex: Value<String?>(finalFileIdHex),
                errorCode: const Value<String?>(null),
                errorMessage: const Value<String?>(null),
                updatedAt: Value<DateTime>(now),
                terminalAt: const Value<DateTime?>(null),
                recovered: Value<int>(markRecovered ? 1 : 0),
              ),
            );
    return rows == 1;
  }

  /// Atomic checkpoint B: conditionally updates the track (id + base version)
  /// and moves the job replacing -> finalizing in one SQLite transaction.
  /// Returns false when either precondition fails; nothing is changed then.
  Future<bool> commitFinalizing({
    required String jobId,
    required String trackId,
    required int baseVersion,
    required int targetVersion,
    required String title,
    required String? artist,
    required String? album,
    required String? genre,
    required int? year,
    required int? trackNumber,
    required String sortTitle,
    required String sortArtist,
    required String sortAlbum,
    required String searchText,
    required String? coverRelPath,
    required String? coverMime,
    required String? coverSha256,
    required int fileSize,
    required int fileMtimeNs,
    required String contentSha256,
    required String? volumeSerialHex,
    required String? fileIdHex,
    required String? finalVolumeSerialHex,
    required String? finalFileIdHex,
    required DateTime now,
    bool markRecovered = false,
  }) async {
    try {
      return await _db.transaction(() async {
        final trackRows =
            await (_db.update(_db.tracks)..where(
                  (t) =>
                      t.id.equals(trackId) &
                      t.metadataVersion.equals(baseVersion),
                ))
                .write(
                  TracksCompanion(
                    title: Value<String>(title),
                    artist: Value<String?>(artist),
                    album: Value<String?>(album),
                    genre: Value<String?>(genre),
                    year: Value<int?>(year),
                    trackNumber: Value<int?>(trackNumber),
                    sortTitle: Value<String>(sortTitle),
                    sortArtist: Value<String>(sortArtist),
                    sortAlbum: Value<String>(sortAlbum),
                    searchText: Value<String>(searchText),
                    coverRelPath: Value<String?>(coverRelPath),
                    coverMime: Value<String?>(coverMime),
                    coverSha256: Value<String?>(coverSha256),
                    metadataVersion: Value<int>(targetVersion),
                    fileSize: Value<int>(fileSize),
                    fileMtimeNs: Value<int>(fileMtimeNs),
                    volumeSerialHex: Value<String?>(volumeSerialHex),
                    fileIdHex: Value<String?>(fileIdHex),
                    contentSha256: Value<String?>(contentSha256),
                    updatedAt: Value<DateTime>(now),
                    lastSeenAt: Value<DateTime>(now),
                  ),
                );
        if (trackRows != 1) return false;
        final jobRows =
            await (_db.update(_db.tagWriteJobs)..where(
                  (t) => t.id.equals(jobId) & t.state.equals('replacing'),
                ))
                .write(
                  TagWriteJobsCompanion(
                    state: const Value<String>('finalizing'),
                    finalVolumeSerialHex: Value<String?>(finalVolumeSerialHex),
                    finalFileIdHex: Value<String?>(finalFileIdHex),
                    errorCode: const Value<String?>(null),
                    errorMessage: const Value<String?>(null),
                    updatedAt: Value<DateTime>(now),
                    terminalAt: const Value<DateTime?>(null),
                    recovered: Value<int>(markRecovered ? 1 : 0),
                  ),
                );
        if (jobRows != 1) throw const _FinalizeConflict();
        return true;
      });
    } on _FinalizeConflict {
      return false;
    }
  }

  Future<bool> setJobCompleted(
    String jobId, {
    required DateTime now,
    bool markRecovered = false,
  }) async {
    final rows =
        await (_db.update(_db.tagWriteJobs)
              ..where((t) => t.id.equals(jobId) & t.state.equals('finalizing')))
            .write(
              TagWriteJobsCompanion(
                state: const Value<String>('completed'),
                errorCode: const Value<String?>(null),
                errorMessage: const Value<String?>(null),
                updatedAt: Value<DateTime>(now),
                terminalAt: Value<DateTime?>(now),
                recovered: Value<int>(markRecovered ? 1 : 0),
              ),
            );
    return rows == 1;
  }

  /// Deletes terminal job rows whose terminal_at (falling back to updated_at)
  /// is strictly before [cutoff]. Non-terminal rows are never deleted here.
  Future<int> deleteTerminalJobsBefore(DateTime cutoff) async {
    final rows = await (_db.select(
      _db.tagWriteJobs,
    )..where((t) => t.state.isIn(tagTerminalJobStates))).get();
    var deleted = 0;
    for (final row in rows) {
      final ended = (row.terminalAt ?? row.updatedAt).toUtc();
      if (!ended.isBefore(cutoff)) continue;
      await (_db.delete(
        _db.tagWriteJobs,
      )..where((t) => t.id.equals(row.id))).go();
      deleted++;
    }
    return deleted;
  }

  bool hasCachedCover(String sha256) {
    if (!isTagSha256Hex(sha256)) return false;
    return File(_coverCache.pathFor('$sha256.jpg')).existsSync();
  }

  Future<StoredCover?> storeCover(Uint8List bytes, String mime) =>
      _coverCache.store(bytes, mime);
}
