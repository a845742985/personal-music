import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../library/app_database.dart'
    show CoverStageRow, TagWriteJobRow, TrackRow;
import '../library/ids.dart' show generateUuidV4;
import '../library/library_store.dart' show LibraryStore;
import '../library/sort_keys.dart' show buildSearchText, normalizeSortKey;
import '../upload/upload_dir_validation.dart'
    show
        isUploadDirPathWithinOrEqual,
        joinUploadDirPath,
        normalizeUploadDirPath,
        uploadDirPathKey;
import '../upload/upload_models.dart' show DirProbe, FileIdentity;
import '../upload/upload_store.dart' show isSafeUploadTargetRelPath;
import 'tag_write_models.dart';
import 'tag_write_platform.dart';
import 'tag_write_storage.dart';

/// Dart tag write-back service (design 5). It owns the journal state machine,
/// locking (through [LibraryStore.runExclusive]), file-fingerprint checks,
/// forward/rollback decisions by re-reading target hashes/identity, cover stage
/// lifecycle and the final track DB transaction. File primitives and lofty
/// tag writing are injected via [TagWritePlatform].
class TagWriteService {
  TagWriteService({
    required LibraryStore store,
    required TagWritePlatform platform,
    required String coverStageDir,
    DateTime Function()? clock,
    String Function()? jobIdGenerator,
    TagWriteServiceHooks? hooks,
  }) : _store = store,
       _platform = platform,
       _clock = clock ?? DateTime.now,
       _newJobId = jobIdGenerator ?? generateUuidV4,
       _hooks = hooks ?? const TagWriteServiceHooks(),
       coverStageDir = _normalizeCoverStageDir(coverStageDir);

  final LibraryStore _store;
  final TagWritePlatform _platform;
  final DateTime Function() _clock;
  final String Function() _newJobId;
  final TagWriteServiceHooks _hooks;

  /// Absolute directory holding staged cover JPEG files (UUIDv4.jpg).
  final String coverStageDir;

  // ---------------------------------------------------------------------------
  // Public API (design 5.1)
  // ---------------------------------------------------------------------------

  /// Reads the current editable track values/version plus live file
  /// capabilities. Read-only: never writes files or DB rows.
  Future<TrackEditSnapshot> editSnapshot(String trackId) async {
    final state = await _store.getTrackFileState(trackId);
    if (state == null) throw TagWriteNotFoundException(trackId);
    final track = state.track;
    final version = state.metadataVersion;
    final root = await _store.getRoot(track.rootId);
    TagCapabilities capabilities;
    if (root == null) {
      capabilities = _unavailableCapabilities(TagWriteErrorCodes.trackMissing);
    } else {
      capabilities = await _capabilitiesSafe(
        joinUploadDirPath(root.path, track.relativePath),
      );
    }
    return TrackEditSnapshot(
      trackId: trackId,
      metadataVersion: version,
      fields: <String, Object?>{
        'title': track.title,
        'artist': track.artist,
        'album': track.album,
        'genre': track.genre,
        'year': track.year,
        'trackNumber': track.trackNumber,
      },
      coverSha256: track.coverSha256,
      capabilities: capabilities,
    );
  }

  /// Transactional write-back. See README WB-A for the full state machine.
  Future<TagWriteResult> apply(TagWriteRequest request) async {
    try {
      return await _store.runExclusive((tx) => _applyLocked(tx, request));
    } finally {
      await _pruneCoverCacheBestEffort();
    }
  }

  /// Validates, normalizes and stages a cover. Accepted content types are
  /// image/jpeg, image/png and image/webp; raw bytes <= 10 MiB, decoded and
  /// re-encoded as JPEG q85 (EXIF stripped, longest edge <= 4096, output
  /// <= 5 MiB). Nothing is written when validation/decoding fails.
  Future<CoverStageInfo> stageCover(Uint8List bytes, String contentType) async {
    final baseMime = contentType.split(';').first.trim().toLowerCase();
    if (baseMime != 'image/jpeg' &&
        baseMime != 'image/png' &&
        baseMime != 'image/webp') {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.unsupportedCover,
        'cover content type must be image/jpeg, image/png or image/webp',
      );
    }
    if (bytes.isEmpty) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.coverInvalid,
        'cover bytes are empty',
      );
    }
    if (bytes.length > tagMaxCoverUploadBytes) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.coverTooLarge,
        'cover upload exceeds 10 MiB',
      );
    }
    final img.Image? decoded;
    try {
      decoded = img.decodeImage(bytes);
    } catch (_) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.coverInvalid,
        'cover image cannot be decoded',
      );
    }
    if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.coverInvalid,
        'cover image cannot be decoded',
      );
    }
    img.Image processed;
    try {
      processed = img.bakeOrientation(decoded);
      processed.exif = img.ExifData();
      final longest = processed.width > processed.height
          ? processed.width
          : processed.height;
      if (longest > tagCoverMaxEdge) {
        if (processed.width >= processed.height) {
          final width = (processed.width * tagCoverMaxEdge / longest).round();
          processed = img.copyResize(
            processed,
            width: width < 1 ? 1 : width,
            interpolation: img.Interpolation.average,
          );
        } else {
          final height = (processed.height * tagCoverMaxEdge / longest).round();
          processed = img.copyResize(
            processed,
            height: height < 1 ? 1 : height,
            interpolation: img.Interpolation.average,
          );
        }
        processed.exif = img.ExifData();
      }
    } catch (_) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.coverInvalid,
        'cover image cannot be normalized',
      );
    }
    final Uint8List jpeg;
    try {
      jpeg = img.encodeJpg(processed, quality: tagCoverJpegQuality);
    } catch (_) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.coverInvalid,
        'cover image cannot be encoded',
      );
    }
    if (jpeg.isEmpty) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.coverInvalid,
        'normalized cover is empty',
      );
    }
    if (jpeg.length > tagMaxCoverOutputBytes) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.coverTooLarge,
        'normalized cover exceeds 5 MiB',
      );
    }
    final sha = sha256.convert(jpeg).toString();
    final stageId = generateUuidV4();
    return _store.runExclusive((tx) async {
      final now = _nowUtc();
      final expiresAt = now.add(tagCoverStageTtl);
      final relPath = '$stageId.jpg';
      final stageDir = Directory(coverStageDir);
      try {
        await stageDir.create(recursive: true);
      } on FileSystemException {
        throw const TagWriteIoException(
          TagWriteErrorCodes.fsError,
          'cannot create cover stage directory',
        );
      }
      final finalPath = p.join(coverStageDir, relPath);
      final tempPath = '$finalPath.tmp';
      try {
        final temp = File(tempPath);
        await temp.writeAsBytes(jpeg, flush: true);
        await temp.rename(finalPath);
      } on FileSystemException {
        try {
          final temp = File(tempPath);
          if (await temp.exists()) await temp.delete();
        } catch (_) {
          // Best-effort cleanup of the temporary file.
        }
        throw const TagWriteIoException(
          TagWriteErrorCodes.fsError,
          'cannot store staged cover',
        );
      }
      try {
        await tx.insertCoverStage(
          CoverStageRow(
            id: stageId,
            sha256: sha,
            mime: 'image/jpeg',
            sizeBytes: jpeg.length,
            relPath: relPath,
            createdAt: now,
            expiresAt: expiresAt,
            claimedByJobId: null,
          ),
        );
      } catch (_) {
        try {
          await File(finalPath).delete();
        } catch (_) {
          // Best-effort removal of the unreferenced stage file.
        }
        throw const TagWriteIoException(
          TagWriteErrorCodes.dbError,
          'cannot record cover stage',
        );
      }
      return CoverStageInfo(
        stageId: stageId,
        sha256: sha,
        mime: 'image/jpeg',
        sizeBytes: jpeg.length,
        expiresAt: expiresAt,
      );
    });
  }

  /// Startup convergence: recovers every journal row, cleans expired/unclaimed
  /// or orphan cover stages and deletes terminal job rows older than 7 days.
  /// Idempotent; can be called after every crash point.
  Future<void> recover() async {
    try {
      await _store.runExclusive((tx) async {
        final now = _nowUtc();
        final jobs = await tx.listAllJobs();
        for (final job in jobs) {
          try {
            await _recoverJobLocked(tx, job, markRecovered: true);
          } catch (_) {
            try {
              await _markAmbiguousById(tx, job.id, markRecovered: true);
            } catch (_) {
              // Keep going: the next recover call retries this row.
            }
          }
        }
        await _cleanupCoverStagesLocked(tx);
        await tx.deleteTerminalJobsBefore(
          now.subtract(tagTerminalJobRetention),
        );
      });
    } finally {
      await _pruneCoverCacheBestEffort();
    }
  }

  /// Removes expired/unclaimed stages, stages owned by terminal jobs and
  /// unreferenced stage files. Path validation precedes every deletion.
  Future<void> cleanupCoverStages() async {
    await _store.runExclusive((tx) async {
      await _cleanupCoverStagesLocked(tx);
    });
  }

  /// Deletes only terminal journal rows older than the 7-day retention (by
  /// terminal_at, falling back to updated_at). Never touches files.
  Future<int> cleanupTerminalJobs({DateTime? now}) async {
    final cutoff = _utcSecond(
      now ?? _clock(),
    ).subtract(tagTerminalJobRetention);
    return _store.runExclusive((tx) => tx.deleteTerminalJobsBefore(cutoff));
  }

  // ---------------------------------------------------------------------------
  // Apply state machine
  // ---------------------------------------------------------------------------

  Future<TagWriteResult> _applyLocked(
    TagWriteStoreSession tx,
    TagWriteRequest request,
  ) async {
    if (!isValidTagRequestId(request.requestId)) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.invalidFields,
        'requestId must be 8-64 characters of [A-Za-z0-9_-]',
      );
    }
    if (request.trackId.trim().isEmpty) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.invalidFields,
        'trackId must not be empty',
      );
    }
    if (request.baseVersion < 1) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.invalidFields,
        'baseVersion must be positive',
      );
    }
    final fields = normalizeTagFieldChanges(request.fields);
    final coverAction = request.coverAction;
    String? stageId;
    if (coverAction == TagCoverAction.set) {
      final candidate = request.coverStageId;
      if (candidate == null || !isValidTagJobId(candidate)) {
        throw const TagWriteValidationException(
          TagWriteErrorCodes.coverInvalid,
          'cover set requires a valid stageId',
        );
      }
      stageId = candidate;
    } else if (request.coverStageId != null) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.coverInvalid,
        'stageId is only allowed with cover set',
      );
    }
    if (fields.isEmpty && coverAction == TagCoverAction.keep) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.invalidFields,
        'request does not change any field or cover',
      );
    }
    final fingerprint = tagRequestFingerprint(
      trackId: request.trackId,
      baseVersion: request.baseVersion,
      normalizedFields: fields,
      coverAction: coverAction,
      coverStageId: stageId,
    );

    // Idempotency by requestId comes before stage expiry/412 checks so a
    // completed replay still succeeds after its stage was cleaned up.
    final existing = await tx.findJobByRequestId(request.requestId);
    if (existing != null) {
      if (existing.requestFingerprint != fingerprint) {
        throw const TagWriteConflictException(
          TagWriteErrorCodes.requestIdConflict,
        );
      }
      return _handleExistingJobForApply(tx, existing);
    }

    // Another unfinished job for the same track: try to converge it first.
    final active = await tx.findActiveJobForTrack(request.trackId);
    if (active != null) {
      await _recoverJobLocked(tx, active, markRecovered: true);
      final after = await tx.findJobById(active.id);
      if (after != null && tagActiveJobStates.contains(after.state)) {
        throw TagWriteConflictException(
          TagWriteErrorCodes.trackBusy,
          reason: after.errorCode,
        );
      }
    }

    // Stage must exist/unexpired/unclaimed before the 412 check for new jobs.
    _StageCandidate? stage;
    if (stageId != null) {
      stage = await _validateStageForNewRequest(tx, stageId);
    }

    final track = await tx.readTrackRow(request.trackId);
    if (track == null) throw TagWriteNotFoundException(request.trackId);
    if (track.metadataVersion != request.baseVersion) {
      throw StaleVersionException(
        await _snapshotFromSession(tx, request.trackId),
      );
    }

    final jobId = _newJobId();
    final tempName = tagTempNameForJob(jobId);
    final backupName = tagBackupNameForJob(jobId);
    final paths = await _resolvePaths(
      tx,
      rootId: track.rootId,
      relativePath: track.relativePath,
      tempName: tempName,
      backupName: backupName,
    );
    if (paths == null) {
      throw const TagWriteConflictException(
        TagWriteErrorCodes.notWritable,
        reason: TagWriteErrorCodes.invalidPath,
      );
    }

    final targetType = _entityType(paths.targetPath);
    if (targetType == FileSystemEntityType.link) {
      throw const TagWriteConflictException(
        TagWriteErrorCodes.trackChangedExternally,
        reason: 'TARGET_REPARSE',
      );
    }
    if (targetType != FileSystemEntityType.file) {
      throw const TagWriteConflictException(
        TagWriteErrorCodes.trackChangedExternally,
        reason: TagWriteErrorCodes.trackMissing,
      );
    }
    if (_entityType(paths.tempPath) != FileSystemEntityType.notFound) {
      throw const TagWriteIoException(
        TagWriteErrorCodes.alreadyExists,
        'job temporary file path already exists',
      );
    }
    if (_entityType(paths.backupPath) != FileSystemEntityType.notFound) {
      throw const TagWriteIoException(
        TagWriteErrorCodes.backupExists,
        'backup file path already exists',
      );
    }

    final capabilities = await _capabilitiesForApply(paths.targetPath);
    _requireWritable(capabilities, fields, coverAction);

    final stat = _statFile(paths.targetPath);
    if (stat == null) {
      throw const TagWriteConflictException(
        TagWriteErrorCodes.trackChangedExternally,
      );
    }
    final actualIdentity = await _identitySafe(paths.targetPath);
    final dbIdentity = _identityFromColumns(
      track.volumeSerialHex,
      track.fileIdHex,
    );
    if (dbIdentity != null) {
      if (actualIdentity == null || actualIdentity != dbIdentity) {
        throw const TagWriteConflictException(
          TagWriteErrorCodes.trackChangedExternally,
        );
      }
    } else {
      final mtimeNs = stat.modified.microsecondsSinceEpoch * 1000;
      if (stat.size != track.fileSize || mtimeNs != track.fileMtimeNs) {
        throw const TagWriteConflictException(
          TagWriteErrorCodes.trackChangedExternally,
        );
      }
    }
    final originalSize = stat.size;
    final originalMtimeNs = stat.modified.microsecondsSinceEpoch * 1000;

    await _requireSameVolume(paths.parentPath, actualIdentity);

    final free = await _freeBytesSafe(paths.parentPath);
    if (free == null || free < originalSize + tagMinFreeSpaceMarginBytes) {
      throw const TagWriteIoException(
        TagWriteErrorCodes.diskFull,
        'not enough free space for the temporary copy',
      );
    }

    final originalSha = await _sha256Platform(paths.targetPath);
    final originalIdentity = actualIdentity;
    if (originalSha == null) {
      throw const TagWriteIoException(
        TagWriteErrorCodes.fsError,
        'cannot compute the original file hash',
      );
    }

    final now = _nowUtc();
    final job = TagWriteJobRow(
      id: jobId,
      trackId: track.id,
      requestId: request.requestId,
      requestFingerprint: fingerprint,
      state: 'preparing',
      baseVersion: request.baseVersion,
      targetVersion: request.baseVersion + 1,
      fieldsJson: encodeTagFieldsJson(fields),
      coverAction: coverAction.name,
      coverStageId: stageId,
      coverSha256: null,
      rootId: track.rootId,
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
      createdAt: now,
      updatedAt: now,
      terminalAt: null,
    );
    bool inserted;
    try {
      inserted = await tx.insertJobClaimingStage(job, now: _nowUtc());
    } catch (_) {
      throw const TagWriteIoException(
        TagWriteErrorCodes.dbError,
        'cannot create tag write job',
      );
    }
    if (!inserted) {
      final latestStage = await tx.readCoverStage(stageId!);
      if (latestStage != null && latestStage.claimedByJobId != null) {
        throw const TagWriteConflictException(
          TagWriteErrorCodes.coverStageInUse,
        );
      }
      if (latestStage != null &&
          _nowUtc().isBefore(latestStage.expiresAt.toUtc())) {
        throw const TagWriteConflictException(
          TagWriteErrorCodes.coverStageInUse,
        );
      }
      throw CoverStageExpiredException(stageId);
    }

    final coverWrite = switch (coverAction) {
      TagCoverAction.keep => const TagCoverWrite.keep(),
      TagCoverAction.remove => const TagCoverWrite.remove(),
      TagCoverAction.set => TagCoverWrite.set(stage!.path),
    };
    TagWriteTempResult tempResult;
    try {
      tempResult = await _platform.writeTemp(
        paths.targetPath,
        paths.tempPath,
        TagFieldChanges(fields),
        coverWrite,
      );
    } catch (error) {
      final exception = _mapPlatformWriteError(error);
      await _failJobBeforeReplace(
        tx,
        job,
        paths,
        errorCode: exception.code,
        errorMessage: exception.message,
        markRecovered: false,
      );
      throw exception;
    }

    TagWriteException? verifyError;
    final writtenSha = normalizeTagSha256(tempResult.writtenSha256);
    if (writtenSha == null ||
        tempResult.sizeBytes <= 0 ||
        tempResult.changedFields.toSet().length != fields.length ||
        !tempResult.changedFields.toSet().containsAll(fields.keys) ||
        tempResult.coverAction != coverAction.name) {
      verifyError = const TagWriteIoException(
        TagWriteErrorCodes.readbackMismatch,
        'temporary write result does not match the request',
      );
    }
    if (verifyError == null) {
      if (_entityType(paths.tempPath) != FileSystemEntityType.file) {
        verifyError = const TagWriteIoException(
          TagWriteErrorCodes.readbackMismatch,
          'temporary file is missing after write',
        );
      } else {
        try {
          final tempStat = File(paths.tempPath).statSync();
          if (tempStat.size != tempResult.sizeBytes) {
            verifyError = const TagWriteIoException(
              TagWriteErrorCodes.readbackMismatch,
              'temporary file size does not match write result',
            );
          }
        } catch (_) {
          verifyError = const TagWriteIoException(
            TagWriteErrorCodes.readbackMismatch,
            'temporary file cannot be inspected',
          );
        }
      }
    }
    if (verifyError == null) {
      try {
        final independentSha = await _sha256Platform(paths.tempPath);
        if (independentSha == null || independentSha != writtenSha) {
          verifyError = const TagWriteIoException(
            TagWriteErrorCodes.readbackMismatch,
            'temporary file hash does not match write result',
          );
        }
      } catch (error) {
        verifyError = error is TagWriteException
            ? error
            : _mapPlatformWriteError(error);
      }
    }
    if (verifyError == null) {
      try {
        final coverBytes = await _platform.readWrittenCover(paths.tempPath);
        if (coverAction == TagCoverAction.set) {
          final expected = stage?.row.sha256;
          if (coverBytes == null ||
              expected == null ||
              sha256.convert(coverBytes).toString() != expected) {
            verifyError = const TagWriteIoException(
              TagWriteErrorCodes.readbackMismatch,
              'written cover does not match the staged cover',
            );
          }
        } else if (coverAction == TagCoverAction.remove) {
          if (coverBytes != null) {
            verifyError = const TagWriteIoException(
              TagWriteErrorCodes.readbackMismatch,
              'cover is still present after remove',
            );
          }
        }
      } catch (error) {
        verifyError = _mapPlatformWriteError(error);
      }
    }
    String? coverSha;
    if (verifyError == null && coverAction == TagCoverAction.set) {
      coverSha = normalizeTagSha256(stage?.row.sha256);
      if (coverSha == null || stage == null) {
        verifyError = const TagWriteIoException(
          TagWriteErrorCodes.coverInvalid,
          'staged cover digest is invalid',
        );
      } else {
        try {
          final bytes = await File(stage.path).readAsBytes();
          if (sha256.convert(bytes).toString() != coverSha) {
            verifyError = const TagWriteIoException(
              TagWriteErrorCodes.coverInvalid,
              'staged cover file changed while writing',
            );
          } else {
            final stored = await tx.storeCover(bytes, 'image/jpeg');
            if (stored == null ||
                stored.sha256 != coverSha ||
                stored.relativePath != '$coverSha.jpg' ||
                stored.mime != 'image/jpeg') {
              verifyError = const TagWriteIoException(
                TagWriteErrorCodes.readbackMismatch,
                'cover cache digest does not match the staged cover',
              );
            }
          }
        } on TagWriteIoException catch (error) {
          verifyError = error;
        } catch (_) {
          verifyError = const TagWriteIoException(
            TagWriteErrorCodes.fsError,
            'cannot materialize the cover cache file',
          );
        }
      }
    }
    if (verifyError != null) {
      await _failJobBeforeReplace(
        tx,
        job,
        paths,
        errorCode: verifyError.code,
        errorMessage: verifyError.message,
        markRecovered: false,
      );
      throw verifyError;
    }

    // Pre-replace re-check of DB version and original file fingerprint.
    final trackAgain = await tx.readTrackRow(track.id);
    if (trackAgain == null) {
      await _failJobBeforeReplace(
        tx,
        job,
        paths,
        errorCode: TagWriteErrorCodes.trackChangedExternally,
        errorMessage: 'track disappeared before replace',
        markRecovered: false,
      );
      throw const TagWriteConflictException(
        TagWriteErrorCodes.trackChangedExternally,
      );
    }
    if (trackAgain.metadataVersion != job.baseVersion) {
      await _failJobBeforeReplace(
        tx,
        job,
        paths,
        errorCode: TagWriteErrorCodes.staleVersion,
        errorMessage: 'track version changed before replace',
        markRecovered: false,
      );
      throw StaleVersionException(await _snapshotFromSession(tx, track.id));
    }
    final beforeReplaceStat = _statFile(paths.targetPath);
    final beforeReplaceIdentity = await _identitySafe(paths.targetPath);
    if (beforeReplaceStat == null ||
        beforeReplaceStat.size != originalSize ||
        beforeReplaceStat.modified.microsecondsSinceEpoch * 1000 !=
            originalMtimeNs ||
        beforeReplaceIdentity != originalIdentity) {
      await _failJobBeforeReplace(
        tx,
        job,
        paths,
        errorCode: TagWriteErrorCodes.trackChangedExternally,
        errorMessage: 'original file changed before replace',
        markRecovered: false,
      );
      throw const TagWriteConflictException(
        TagWriteErrorCodes.trackChangedExternally,
      );
    }

    final bool markedReplacing;
    try {
      markedReplacing = await tx.setJobReplacing(
        job.id,
        writtenSha256: writtenSha!,
        coverSha256: coverSha,
        now: _nowUtc(),
      );
    } catch (_) {
      await _failJobBeforeReplace(
        tx,
        job,
        paths,
        errorCode: TagWriteErrorCodes.dbError,
        errorMessage: 'cannot persist replacing checkpoint',
        markRecovered: false,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.dbError,
        'cannot persist replacing checkpoint',
      );
    }
    if (!markedReplacing) {
      await _failJobBeforeReplace(
        tx,
        job,
        paths,
        errorCode: TagWriteErrorCodes.journalError,
        errorMessage: 'job is not in preparing state',
        markRecovered: false,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.journalError,
        'job is not in preparing state',
      );
    }
    final replacingJob = await tx.findJobById(job.id) ?? job;

    // ReplaceFileW is diagnostic only. Always classify the target afterwards.
    TagReplaceOutcome? replaceOutcome;
    TagWritePlatformException? replaceError;
    try {
      replaceOutcome = await _platform.replaceTarget(
        paths.targetPath,
        paths.tempPath,
        paths.backupPath,
      );
    } on TagWritePlatformException catch (error) {
      replaceError = error;
    } catch (_) {
      replaceError = const TagWritePlatformException(
        TagWriteErrorCodes.fsError,
      );
    }
    final diagnostic = _diagnosticFromOutcome(replaceOutcome, replaceError);
    final targetAfter = await _readFileState(paths.targetPath);

    if (_matchesWritten(targetAfter, replacingJob)) {
      return _forwardRollLocked(
        tx,
        replacingJob,
        paths,
        capabilities: capabilities,
        markRecovered: false,
        emitHooks: true,
      );
    }
    if (_matchesOriginal(targetAfter, replacingJob)) {
      await _failWithOriginalIntact(
        tx,
        replacingJob,
        paths,
        errorCode: diagnostic.code,
        errorMessage: diagnostic.message,
        markRecovered: false,
      );
      final current = await tx.findJobById(replacingJob.id);
      if (current != null &&
          tagActiveJobStates.contains(current.state) &&
          current.state != 'replacing') {
        throw const TagWriteIoException(
          TagWriteErrorCodes.recoveryAmbiguous,
          'replacement state is ambiguous; recovery is required',
        );
      }
      throw TagWriteIoException(
        diagnostic.code,
        diagnostic.message,
        osCode: diagnostic.osCode,
      );
    }
    final backupState = await _readFileState(paths.backupPath);
    if (_matchesOriginal(backupState, replacingJob)) {
      await tx.setJobRollingBack(
        replacingJob.id,
        errorCode: diagnostic.code,
        errorMessage: diagnostic.message,
        now: _nowUtc(),
      );
      final rollingJob = await tx.findJobById(replacingJob.id) ?? replacingJob;
      await _executeRollbackLocked(
        tx,
        rollingJob,
        paths,
        errorCode: diagnostic.code,
        errorMessage: diagnostic.message,
        markRecovered: false,
      );
      final afterRollback = await tx.findJobById(replacingJob.id);
      if (afterRollback != null && afterRollback.state == 'rolling_back') {
        throw const TagWriteIoException(
          TagWriteErrorCodes.recoveryAmbiguous,
          'rollback did not converge; retry recovery',
        );
      }
      throw TagWriteIoException(
        diagnostic.code,
        diagnostic.message,
        osCode: diagnostic.osCode,
      );
    }
    await _markAmbiguous(
      tx,
      replacingJob,
      'target is missing or unknown and no original backup is available',
      markRecovered: false,
    );
    throw const TagWriteIoException(
      TagWriteErrorCodes.recoveryAmbiguous,
      'replacement state is ambiguous; recovery is required',
    );
  }

  Future<TagWriteResult> _handleExistingJobForApply(
    TagWriteStoreSession tx,
    TagWriteJobRow existing,
  ) async {
    var job = existing;
    if (tagTerminalJobStates.contains(job.state)) {
      if (job.state == 'completed') {
        return TagWriteResult(
          snapshot: await _snapshotFromSession(tx, job.trackId),
          replayed: true,
        );
      }
      await _throwStoredFailure(tx, job);
    }
    await _recoverJobLocked(tx, job, markRecovered: true);
    final after = await tx.findJobById(job.id);
    if (after == null) {
      throw const TagWriteIoException(
        TagWriteErrorCodes.dbError,
        'journal row disappeared during recovery',
      );
    }
    job = after;
    if (job.state == 'completed') {
      return TagWriteResult(
        snapshot: await _snapshotFromSession(tx, job.trackId),
        replayed: true,
      );
    }
    if (tagTerminalJobStates.contains(job.state)) {
      await _throwStoredFailure(tx, job);
    }
    if (job.errorCode == TagWriteErrorCodes.recoveryAmbiguous) {
      throw const TagWriteIoException(
        TagWriteErrorCodes.recoveryAmbiguous,
        'previous write job could not be converged safely',
      );
    }
    throw TagWriteConflictException(
      TagWriteErrorCodes.trackBusy,
      reason: job.errorCode,
    );
  }

  Future<Never> _throwStoredFailure(
    TagWriteStoreSession tx,
    TagWriteJobRow job,
  ) async {
    final code = job.errorCode ?? TagWriteErrorCodes.writeInterrupted;
    final message = job.errorMessage ?? 'tag write failed';
    if (code == TagWriteErrorCodes.staleVersion) {
      throw StaleVersionException(await _snapshotFromSession(tx, job.trackId));
    }
    if (tagPlatformValidationCodes.contains(code)) {
      throw TagWriteValidationException(code, message);
    }
    if (code == TagWriteErrorCodes.coverStageExpired) {
      throw CoverStageExpiredException(job.coverStageId);
    }
    if (code == TagWriteErrorCodes.requestIdConflict ||
        code == TagWriteErrorCodes.trackBusy ||
        code == TagWriteErrorCodes.trackChangedExternally ||
        code == TagWriteErrorCodes.notWritable ||
        code == TagWriteErrorCodes.coverStageInUse) {
      throw TagWriteConflictException(code, message: message);
    }
    if (code == TagWriteErrorCodes.trackNotFound) {
      throw TagWriteNotFoundException(job.trackId);
    }
    throw TagWriteIoException(code, message);
  }

  Future<void> _failJobBeforeReplace(
    TagWriteStoreSession tx,
    TagWriteJobRow job,
    _ResolvedPaths paths, {
    required String errorCode,
    String? errorMessage,
    required bool markRecovered,
  }) async {
    final tempClean = await _deleteOwnFile(paths.tempPath);
    if (!tempClean) {
      await _markAmbiguous(
        tx,
        job,
        'cannot clean the job temporary file',
        markRecovered: markRecovered,
      );
      return;
    }
    if (job.coverStageId != null) {
      try {
        await tx.releaseCoverStage(job.coverStageId!, job.id);
      } catch (_) {
        // The stage stays claimed; cleanupCoverStages/TTL handles it later.
      }
    }
    await tx.setJobFailed(
      job.id,
      errorCode: errorCode,
      errorMessage: errorMessage,
      now: _nowUtc(),
      markRecovered: markRecovered,
    );
  }

  /// Target is verified original and DB is still old: optionally clean temp, a
  /// backup proven original, and the job stage, then mark failed.
  Future<void> _failWithOriginalIntact(
    TagWriteStoreSession tx,
    TagWriteJobRow job,
    _ResolvedPaths paths, {
    required String errorCode,
    String? errorMessage,
    required bool markRecovered,
  }) async {
    final backupState = await _readFileState(
      paths.backupPath,
      includeHash: true,
    );
    if (backupState.exists && !_matchesOriginal(backupState, job)) {
      await _markAmbiguous(
        tx,
        job,
        'backup exists but does not match the original file',
        markRecovered: markRecovered,
      );
      return;
    }
    final tempClean = await _deleteOwnFile(paths.tempPath);
    if (!tempClean) {
      await _markAmbiguous(
        tx,
        job,
        'cannot clean the job temporary file',
        markRecovered: markRecovered,
      );
      return;
    }
    if (backupState.exists) {
      final backupClean = await _deleteOwnFile(paths.backupPath);
      if (!backupClean) {
        await _markAmbiguous(
          tx,
          job,
          'cannot clean the verified original backup',
          markRecovered: markRecovered,
        );
        return;
      }
    }
    await _cleanupStagesClaimedByJob(tx, job.id, strict: false);
    final ok = await tx.setJobFailed(
      job.id,
      errorCode: errorCode,
      errorMessage: errorMessage,
      now: _nowUtc(),
      markRecovered: markRecovered,
    );
    if (!ok) {
      await _markAmbiguousById(tx, job.id, markRecovered: markRecovered);
    }
  }

  /// Forward roll: verify target == written, ensure the cover cache for set,
  /// commit tracks + finalizing in one DB transaction, then verify/clean and
  /// mark completed. Never marks completed solely from ReplaceFileW output.
  Future<TagWriteResult> _forwardRollLocked(
    TagWriteStoreSession tx,
    TagWriteJobRow job,
    _ResolvedPaths paths, {
    TagCapabilities? capabilities,
    required bool markRecovered,
    bool emitHooks = false,
  }) async {
    final shape = _parseJobShape(job);
    if (shape == null) {
      await _markAmbiguous(
        tx,
        job,
        'journal fields are invalid',
        markRecovered: markRecovered,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.recoveryAmbiguous,
        'tag write journal is invalid',
      );
    }
    final writtenSha = shape.writtenSha;
    if (writtenSha == null) {
      await _markAmbiguous(
        tx,
        job,
        'journal has no written hash',
        markRecovered: markRecovered,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.recoveryAmbiguous,
        'tag write journal has no written hash',
      );
    }
    final targetState = await _readFileState(paths.targetPath);
    if (!_matchesWritten(targetState, job)) {
      await _markAmbiguous(
        tx,
        job,
        'target no longer matches the written hash',
        markRecovered: markRecovered,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.recoveryAmbiguous,
        'target no longer matches the written hash',
      );
    }
    final backupCheck = await _readFileState(paths.backupPath);
    if (backupCheck.exists && !_matchesOriginal(backupCheck, job)) {
      await _markAmbiguous(
        tx,
        job,
        'backup does not match the original file',
        markRecovered: markRecovered,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.recoveryAmbiguous,
        'backup does not match the original file',
      );
    }
    final track = await tx.readTrackRow(job.trackId);
    if (track == null) {
      await _markAmbiguous(
        tx,
        job,
        'track row is missing',
        markRecovered: markRecovered,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.recoveryAmbiguous,
        'track row is missing',
      );
    }
    if (track.metadataVersion != job.baseVersion) {
      await _markAmbiguous(
        tx,
        job,
        'track version changed before commit',
        markRecovered: markRecovered,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.recoveryAmbiguous,
        'track version changed before commit',
      );
    }
    final fields = shape.fields;
    final coverAction = shape.coverAction;
    String? finalCoverRel;
    String? finalCoverMime;
    String? finalCoverSha;
    if (coverAction == TagCoverAction.set) {
      final coverSha = normalizeTagSha256(job.coverSha256);
      if (coverSha == null) {
        await _markAmbiguous(
          tx,
          job,
          'journal has no cover hash for set',
          markRecovered: markRecovered,
        );
        throw const TagWriteIoException(
          TagWriteErrorCodes.recoveryAmbiguous,
          'journal has no cover hash for set',
        );
      }
      if (!tx.hasCachedCover(coverSha)) {
        final materialized = await _materializeCoverFromStage(
          tx,
          job,
          coverSha,
        );
        if (!materialized) {
          await _markAmbiguous(
            tx,
            job,
            'cover cache cannot be materialized',
            markRecovered: markRecovered,
          );
          throw const TagWriteIoException(
            TagWriteErrorCodes.recoveryAmbiguous,
            'cover cache cannot be materialized',
          );
        }
      }
      finalCoverRel = '$coverSha.jpg';
      finalCoverMime = 'image/jpeg';
      finalCoverSha = coverSha;
    } else if (coverAction == TagCoverAction.keep) {
      finalCoverRel = track.coverRelPath;
      finalCoverMime = track.coverMime;
      finalCoverSha = track.coverSha256;
    }
    final title = fields.containsKey('title')
        ? (fields['title'] ?? _titleFallback(track.relativePath))
        : track.title;
    final artist = fields.containsKey('artist')
        ? fields['artist']
        : track.artist;
    final album = fields.containsKey('album') ? fields['album'] : track.album;
    final genre = fields.containsKey('genre') ? fields['genre'] : track.genre;
    final year = fields.containsKey('year')
        ? (fields['year'] == null ? null : int.tryParse(fields['year']!))
        : track.year;
    final trackNumber = fields.containsKey('trackNumber')
        ? (fields['trackNumber'] == null
              ? null
              : int.tryParse(fields['trackNumber']!))
        : track.trackNumber;
    final sortTitle = normalizeSortKey(title);
    final sortArtist = normalizeSortKey(artist);
    final sortAlbum = normalizeSortKey(album);
    final searchText = buildSearchText(
      title: title,
      artist: artist,
      album: album,
      albumArtist: track.albumArtist,
    );
    final targetStat = _statFile(paths.targetPath);
    if (targetStat == null) {
      await _markAmbiguous(
        tx,
        job,
        'target cannot be inspected',
        markRecovered: markRecovered,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.recoveryAmbiguous,
        'target cannot be inspected',
      );
    }
    final finalIdentity = targetState.identity;
    final fileMtimeNs = targetStat.modified.microsecondsSinceEpoch * 1000;
    if (emitHooks) {
      final beforeCommit = _hooks.beforeCommit;
      if (beforeCommit != null) {
        await beforeCommit(
          TagWriteHookContext(
            checkpoint: TagWriteCheckpoints.beforeCommit,
            jobId: job.id,
            trackId: track.id,
            requestId: job.requestId,
            targetPath: paths.targetPath,
            tempPath: paths.tempPath,
            backupPath: paths.backupPath,
            baseVersion: job.baseVersion,
            targetVersion: job.targetVersion,
            writtenSha256: writtenSha,
            jobState: job.state,
          ),
        );
      }
    }
    final bool committed;
    try {
      committed = await tx.commitFinalizing(
        jobId: job.id,
        trackId: track.id,
        baseVersion: job.baseVersion,
        targetVersion: job.targetVersion,
        title: title,
        artist: artist,
        album: album,
        genre: genre,
        year: year,
        trackNumber: trackNumber,
        sortTitle: sortTitle,
        sortArtist: sortArtist,
        sortAlbum: sortAlbum,
        searchText: searchText,
        coverRelPath: finalCoverRel,
        coverMime: finalCoverMime,
        coverSha256: finalCoverSha,
        fileSize: targetStat.size,
        fileMtimeNs: fileMtimeNs,
        contentSha256: writtenSha,
        volumeSerialHex: finalIdentity?.volumeSerialHex,
        fileIdHex: finalIdentity?.fileIdHex,
        finalVolumeSerialHex: finalIdentity?.volumeSerialHex,
        finalFileIdHex: finalIdentity?.fileIdHex,
        now: _nowUtc(),
        markRecovered: markRecovered,
      );
    } catch (_) {
      await _markAmbiguous(
        tx,
        job,
        'database commit failed',
        markRecovered: markRecovered,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.dbError,
        'database commit failed; DB version was not advanced',
      );
    }
    if (!committed) {
      await _markAmbiguous(
        tx,
        job,
        'track version changed; DB was not advanced',
        markRecovered: markRecovered,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.recoveryAmbiguous,
        'track version changed; DB was not advanced',
      );
    }
    final committedJob = await tx.findJobById(job.id);
    if (committedJob == null) {
      throw const TagWriteIoException(
        TagWriteErrorCodes.dbError,
        'journal row disappeared after commit',
      );
    }
    if (emitHooks) {
      final afterCommit = _hooks.afterCommit;
      if (afterCommit != null) {
        await afterCommit(
          TagWriteHookContext(
            checkpoint: TagWriteCheckpoints.afterCommit,
            jobId: committedJob.id,
            trackId: committedJob.trackId,
            requestId: committedJob.requestId,
            targetPath: paths.targetPath,
            tempPath: paths.tempPath,
            backupPath: paths.backupPath,
            baseVersion: committedJob.baseVersion,
            targetVersion: committedJob.targetVersion,
            writtenSha256: writtenSha,
            jobState: committedJob.state,
          ),
        );
      }
    }
    return _cleanupAfterCommit(
      tx,
      committedJob,
      paths,
      capabilities: capabilities,
      markRecovered: markRecovered,
    );
  }

  Future<TagWriteResult> _cleanupAfterCommit(
    TagWriteStoreSession tx,
    TagWriteJobRow job,
    _ResolvedPaths paths, {
    TagCapabilities? capabilities,
    required bool markRecovered,
  }) async {
    final shape = _parseJobShape(job);
    if (shape == null) {
      await _markAmbiguous(
        tx,
        job,
        'journal invalid after commit',
        markRecovered: markRecovered,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.recoveryAmbiguous,
        'tag write journal is invalid',
      );
    }
    final finalIdentity = shape.finalIdentity;
    final targetState = await _readFileState(paths.targetPath);
    if (!_matchesWritten(targetState, job, requiredFinal: finalIdentity)) {
      await _markAmbiguous(
        tx,
        job,
        'target verification failed before completion',
        markRecovered: markRecovered,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.recoveryAmbiguous,
        'target verification failed before completion',
      );
    }
    final backupState = await _readFileState(paths.backupPath);
    if (backupState.exists && !_matchesOriginal(backupState, job)) {
      await _markAmbiguous(
        tx,
        job,
        'backup does not match the original file',
        markRecovered: markRecovered,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.recoveryAmbiguous,
        'backup does not match the original file',
      );
    }
    final tempClean = await _deleteOwnFile(paths.tempPath);
    if (!tempClean) {
      await _markAmbiguous(
        tx,
        job,
        'cannot clean the job temporary file',
        markRecovered: markRecovered,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.recoveryAmbiguous,
        'cannot clean the job temporary file',
      );
    }
    if (backupState.exists) {
      final backupClean = await _deleteOwnFile(paths.backupPath);
      if (!backupClean) {
        await _markAmbiguous(
          tx,
          job,
          'cannot clean the verified original backup',
          markRecovered: markRecovered,
        );
        throw const TagWriteIoException(
          TagWriteErrorCodes.recoveryAmbiguous,
          'cannot clean the verified original backup',
        );
      }
    }
    final stageClean = await _cleanupStagesClaimedByJob(
      tx,
      job.id,
      strict: true,
    );
    if (!stageClean) {
      await _markAmbiguous(
        tx,
        job,
        'cannot clean the claimed cover stage',
        markRecovered: markRecovered,
      );
      throw const TagWriteIoException(
        TagWriteErrorCodes.recoveryAmbiguous,
        'cannot clean the claimed cover stage',
      );
    }
    final completed = await tx.setJobCompleted(
      job.id,
      now: _nowUtc(),
      markRecovered: markRecovered,
    );
    if (!completed) {
      final current = await tx.findJobById(job.id);
      if (current == null || current.state != 'completed') {
        await _markAmbiguous(
          tx,
          job,
          'cannot mark job completed',
          markRecovered: markRecovered,
        );
        throw const TagWriteIoException(
          TagWriteErrorCodes.dbError,
          'cannot mark job completed',
        );
      }
    }
    final track = await tx.readTrackRow(job.trackId);
    if (track == null) {
      throw TagWriteNotFoundException(job.trackId);
    }
    var caps = capabilities;
    caps ??= await _capabilitiesSafe(paths.targetPath);
    return TagWriteResult(snapshot: _snapshotFromTrackRow(track, caps));
  }

  Future<bool> _materializeCoverFromStage(
    TagWriteStoreSession tx,
    TagWriteJobRow job,
    String coverSha,
  ) async {
    final stageId = job.coverStageId;
    if (stageId == null) return false;
    final stage = await tx.readCoverStage(stageId);
    if (stage == null) return false;
    if (normalizeTagSha256(stage.sha256) != coverSha) return false;
    final path = _stageFilePath(stage);
    if (path == null) return false;
    if (_entityType(path) != FileSystemEntityType.file) return false;
    try {
      final bytes = await File(path).readAsBytes();
      if (sha256.convert(bytes).toString() != coverSha) return false;
      final stored = await tx.storeCover(bytes, 'image/jpeg');
      return stored != null &&
          stored.sha256 == coverSha &&
          stored.relativePath == '$coverSha.jpg';
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Recovery
  // ---------------------------------------------------------------------------

  Future<void> _recoverJobLocked(
    TagWriteStoreSession tx,
    TagWriteJobRow job, {
    required bool markRecovered,
  }) async {
    final isTerminal = tagTerminalJobStates.contains(job.state);
    final shape = _parseJobShape(job);
    if (shape == null) {
      if (!isTerminal) {
        await _markAmbiguous(
          tx,
          job,
          'journal fields, names or state are invalid',
          markRecovered: markRecovered,
        );
      }
      return;
    }
    final paths = await _resolvePaths(
      tx,
      rootId: job.rootId,
      relativePath: job.relativePath,
      tempName: job.tempName,
      backupName: job.backupName,
    );
    if (paths == null) {
      if (!isTerminal) {
        await _markAmbiguous(
          tx,
          job,
          'journal paths failed boundary validation',
          markRecovered: markRecovered,
        );
      }
      return;
    }
    if (isTerminal) {
      await _cleanupTerminalJob(tx, job, paths);
      return;
    }
    switch (job.state) {
      case 'preparing':
        await _recoverPreparing(tx, job, paths, markRecovered: markRecovered);
      case 'replacing':
        await _recoverReplacing(tx, job, paths, markRecovered: markRecovered);
      case 'rolling_back':
        await _recoverRollingBack(tx, job, paths, markRecovered: markRecovered);
      case 'finalizing':
        await _recoverFinalizing(tx, job, paths, markRecovered: markRecovered);
      default:
        await _markAmbiguous(
          tx,
          job,
          'unknown job state',
          markRecovered: markRecovered,
        );
    }
  }

  Future<void> _recoverPreparing(
    TagWriteStoreSession tx,
    TagWriteJobRow job,
    _ResolvedPaths paths, {
    required bool markRecovered,
  }) async {
    final target = await _readFileState(paths.targetPath);
    final backup = await _readFileState(paths.backupPath);
    if (_matchesOriginal(target, job)) {
      if (backup.exists && !_matchesOriginal(backup, job)) {
        await _markAmbiguous(
          tx,
          job,
          'preparing job has an unknown backup file',
          markRecovered: markRecovered,
        );
        return;
      }
      await _failWithOriginalIntact(
        tx,
        job,
        paths,
        errorCode: TagWriteErrorCodes.writeInterrupted,
        errorMessage: 'tag write was interrupted before replacement',
        markRecovered: markRecovered,
      );
      return;
    }
    if (_matchesWritten(target, job)) {
      if (backup.exists && _matchesOriginal(backup, job)) {
        final writtenSha = normalizeTagSha256(job.writtenSha256)!;
        var coverSha = normalizeTagSha256(job.coverSha256);
        if (tagCoverActionFromWire(job.coverAction) == TagCoverAction.set &&
            coverSha == null) {
          final stageId = job.coverStageId;
          if (stageId != null) {
            final stage = await tx.readCoverStage(stageId);
            coverSha = stage == null ? null : normalizeTagSha256(stage.sha256);
          }
        }
        final moved = await tx.setJobReplacing(
          job.id,
          writtenSha256: writtenSha,
          coverSha256: coverSha,
          now: _nowUtc(),
          markRecovered: markRecovered,
        );
        if (!moved) {
          await _markAmbiguous(
            tx,
            job,
            'cannot persist replacing checkpoint for a written target',
            markRecovered: markRecovered,
          );
          return;
        }
        final replacing = await tx.findJobById(job.id);
        if (replacing == null) return;
        try {
          await _forwardRollLocked(
            tx,
            replacing,
            paths,
            markRecovered: markRecovered,
          );
        } catch (_) {
          // State/error already recorded; the next recover retries.
        }
        return;
      }
      await _markAmbiguous(
        tx,
        job,
        'preparing job target matches written but no valid backup exists',
        markRecovered: markRecovered,
      );
      return;
    }
    if (backup.exists && _matchesOriginal(backup, job)) {
      final okay = await tx.setJobRollingBack(
        job.id,
        errorCode: TagWriteErrorCodes.replaceFailed,
        errorMessage: 'interrupted write requires backup rollback',
        now: _nowUtc(),
        markRecovered: markRecovered,
      );
      if (!okay) {
        await _markAmbiguous(
          tx,
          job,
          'cannot persist rolling_back',
          markRecovered: markRecovered,
        );
        return;
      }
      final rolling = await tx.findJobById(job.id);
      if (rolling == null) return;
      await _executeRollbackLocked(
        tx,
        rolling,
        paths,
        errorCode: TagWriteErrorCodes.replaceFailed,
        errorMessage: 'interrupted write was rolled back',
        markRecovered: markRecovered,
      );
      return;
    }
    await _markAmbiguous(
      tx,
      job,
      'preparing job target/backup state is unknown',
      markRecovered: markRecovered,
    );
  }

  Future<void> _recoverReplacing(
    TagWriteStoreSession tx,
    TagWriteJobRow job,
    _ResolvedPaths paths, {
    required bool markRecovered,
  }) async {
    final target = await _readFileState(paths.targetPath);
    final track = await tx.readTrackRow(job.trackId);
    if (_matchesWritten(target, job)) {
      if (track == null) {
        await _markAmbiguous(
          tx,
          job,
          'track row is missing',
          markRecovered: markRecovered,
        );
        return;
      }
      if (track.metadataVersion == job.baseVersion) {
        try {
          await _forwardRollLocked(
            tx,
            job,
            paths,
            markRecovered: markRecovered,
          );
        } catch (_) {
          // _forwardRollLocked records its own errors.
        }
        return;
      }
      if (track.metadataVersion == job.targetVersion &&
          track.contentSha256 == job.writtenSha256) {
        final finalId = target.identity;
        final marked = await tx.markJobFinalizing(
          job.id,
          writtenSha256: job.writtenSha256!,
          coverSha256: job.coverSha256,
          finalVolumeSerialHex: finalId?.volumeSerialHex,
          finalFileIdHex: finalId?.fileIdHex,
          now: _nowUtc(),
          markRecovered: markRecovered,
        );
        if (!marked) {
          await _markAmbiguous(
            tx,
            job,
            'cannot normalize replacing/finalizing state',
            markRecovered: markRecovered,
          );
          return;
        }
        final normalized = await tx.findJobById(job.id);
        if (normalized == null) return;
        try {
          await _cleanupAfterCommit(
            tx,
            normalized,
            paths,
            markRecovered: markRecovered,
          );
        } catch (_) {
          // Error recorded; next recover retries cleanup.
        }
        return;
      }
      await _markAmbiguous(
        tx,
        job,
        'replacing job target is written but DB state is inconsistent',
        markRecovered: markRecovered,
      );
      return;
    }
    if (_matchesOriginal(target, job)) {
      await _failWithOriginalIntact(
        tx,
        job,
        paths,
        errorCode: TagWriteErrorCodes.replaceFailed,
        errorMessage: 'replacement did not take effect; original file intact',
        markRecovered: markRecovered,
      );
      return;
    }
    final backup = await _readFileState(paths.backupPath);
    if (backup.exists && _matchesOriginal(backup, job)) {
      final okay = await tx.setJobRollingBack(
        job.id,
        errorCode: TagWriteErrorCodes.replaceFailed,
        errorMessage: 'replacement outcome unknown; rolling back from backup',
        now: _nowUtc(),
        markRecovered: markRecovered,
      );
      if (!okay) {
        await _markAmbiguous(
          tx,
          job,
          'cannot persist rolling_back',
          markRecovered: markRecovered,
        );
        return;
      }
      final rolling = await tx.findJobById(job.id);
      if (rolling == null) return;
      await _executeRollbackLocked(
        tx,
        rolling,
        paths,
        errorCode: TagWriteErrorCodes.replaceFailed,
        errorMessage: 'replacement failed and was rolled back',
        markRecovered: markRecovered,
      );
      return;
    }
    await _markAmbiguous(
      tx,
      job,
      'replacing job target is unknown/missing and no valid backup exists',
      markRecovered: markRecovered,
    );
  }

  Future<void> _recoverRollingBack(
    TagWriteStoreSession tx,
    TagWriteJobRow job,
    _ResolvedPaths paths, {
    required bool markRecovered,
  }) async {
    final track = await tx.readTrackRow(job.trackId);
    if (track == null || track.metadataVersion != job.baseVersion) {
      await _markAmbiguous(
        tx,
        job,
        'rolling_back job has unexpected DB version or missing track',
        markRecovered: markRecovered,
      );
      return;
    }
    final target = await _readFileState(paths.targetPath);
    final errorCode = job.errorCode ?? TagWriteErrorCodes.replaceFailed;
    final errorMessage = job.errorMessage ?? 'write rolled back';
    if (_matchesOriginal(target, job)) {
      await _finishRollbackAfterTargetOriginal(
        tx,
        job,
        paths,
        errorCode: errorCode,
        errorMessage: errorMessage,
        markRecovered: markRecovered,
      );
      return;
    }
    final backup = await _readFileState(paths.backupPath);
    if (backup.exists && _matchesOriginal(backup, job)) {
      await _executeRollbackLocked(
        tx,
        job,
        paths,
        errorCode: errorCode,
        errorMessage: errorMessage,
        markRecovered: markRecovered,
      );
      return;
    }
    await _markAmbiguous(
      tx,
      job,
      'rolling_back job has no valid original backup',
      markRecovered: markRecovered,
    );
  }

  Future<void> _executeRollbackLocked(
    TagWriteStoreSession tx,
    TagWriteJobRow job,
    _ResolvedPaths paths, {
    required String errorCode,
    String? errorMessage,
    required bool markRecovered,
  }) async {
    final backupBefore = await _readFileState(paths.backupPath);
    if (!backupBefore.exists || !_matchesOriginal(backupBefore, job)) {
      final target = await _readFileState(paths.targetPath);
      if (_matchesOriginal(target, job)) {
        await _finishRollbackAfterTargetOriginal(
          tx,
          job,
          paths,
          errorCode: errorCode,
          errorMessage: errorMessage,
          markRecovered: markRecovered,
        );
      } else {
        await _markAmbiguous(
          tx,
          job,
          'rollback backup is missing or does not match the original',
          markRecovered: markRecovered,
        );
      }
      return;
    }
    final targetBefore = await _readFileState(paths.targetPath);
    if (!_matchesOriginal(targetBefore, job)) {
      var moved = false;
      try {
        moved = await _platform.rollback(paths.backupPath, paths.targetPath);
      } catch (_) {
        moved = false;
      }
      final targetAfter = await _readFileState(paths.targetPath);
      if (!_matchesOriginal(targetAfter, job)) {
        await tx.setJobError(
          job.id,
          errorCode: errorCode,
          errorMessage: moved
              ? 'rollback target verification failed; retry required'
              : 'rollback move failed; retry required',
          now: _nowUtc(),
          markRecovered: markRecovered,
        );
        return;
      }
    }
    await _finishRollbackAfterTargetOriginal(
      tx,
      job,
      paths,
      errorCode: errorCode,
      errorMessage: errorMessage,
      markRecovered: markRecovered,
    );
  }

  Future<void> _finishRollbackAfterTargetOriginal(
    TagWriteStoreSession tx,
    TagWriteJobRow job,
    _ResolvedPaths paths, {
    required String errorCode,
    String? errorMessage,
    required bool markRecovered,
  }) async {
    final target = await _readFileState(paths.targetPath);
    if (!_matchesOriginal(target, job)) {
      await _markAmbiguous(
        tx,
        job,
        'rollback target is not the original file',
        markRecovered: markRecovered,
      );
      return;
    }
    final backup = await _readFileState(paths.backupPath);
    if (backup.exists) {
      if (!_matchesOriginal(backup, job)) {
        await _markAmbiguous(
          tx,
          job,
          'rollback backup does not match the original file',
          markRecovered: markRecovered,
        );
        return;
      }
      final backupClean = await _deleteOwnFile(paths.backupPath);
      if (!backupClean) {
        await _markAmbiguous(
          tx,
          job,
          'cannot clean the verified original backup after rollback',
          markRecovered: markRecovered,
        );
        return;
      }
    }
    final tempClean = await _deleteOwnFile(paths.tempPath);
    if (!tempClean) {
      await _markAmbiguous(
        tx,
        job,
        'cannot clean the job temporary file after rollback',
        markRecovered: markRecovered,
      );
      return;
    }
    await _cleanupStagesClaimedByJob(tx, job.id, strict: false);
    final ok = await tx.setJobRolledBack(
      job.id,
      errorCode: errorCode,
      errorMessage: errorMessage,
      now: _nowUtc(),
      markRecovered: markRecovered,
    );
    if (!ok) {
      await _markAmbiguousById(tx, job.id, markRecovered: markRecovered);
    }
  }

  Future<void> _recoverFinalizing(
    TagWriteStoreSession tx,
    TagWriteJobRow job,
    _ResolvedPaths paths, {
    required bool markRecovered,
  }) async {
    final shape = _parseJobShape(job);
    if (shape == null) {
      await _markAmbiguous(
        tx,
        job,
        'finalizing journal is invalid',
        markRecovered: markRecovered,
      );
      return;
    }
    final track = await tx.readTrackRow(job.trackId);
    if (track == null ||
        track.metadataVersion != job.targetVersion ||
        track.contentSha256 != job.writtenSha256) {
      await _markAmbiguous(
        tx,
        job,
        'finalizing job does not match the committed DB row',
        markRecovered: markRecovered,
      );
      return;
    }
    final target = await _readFileState(paths.targetPath);
    if (!_matchesWritten(target, job, requiredFinal: shape.finalIdentity)) {
      await _markAmbiguous(
        tx,
        job,
        'finalizing target does not match the written file',
        markRecovered: markRecovered,
      );
      return;
    }
    final backup = await _readFileState(paths.backupPath);
    if (backup.exists && !_matchesOriginal(backup, job)) {
      await _markAmbiguous(
        tx,
        job,
        'finalizing backup does not match the original file',
        markRecovered: markRecovered,
      );
      return;
    }
    final tempClean = await _deleteOwnFile(paths.tempPath);
    if (!tempClean) {
      await _markAmbiguous(
        tx,
        job,
        'cannot clean the job temporary file',
        markRecovered: markRecovered,
      );
      return;
    }
    if (backup.exists) {
      final backupClean = await _deleteOwnFile(paths.backupPath);
      if (!backupClean) {
        await _markAmbiguous(
          tx,
          job,
          'cannot clean the verified original backup',
          markRecovered: markRecovered,
        );
        return;
      }
    }
    final stageClean = await _cleanupStagesClaimedByJob(
      tx,
      job.id,
      strict: true,
    );
    if (!stageClean) {
      await _markAmbiguous(
        tx,
        job,
        'cannot clean the claimed cover stage',
        markRecovered: markRecovered,
      );
      return;
    }
    final completed = await tx.setJobCompleted(
      job.id,
      now: _nowUtc(),
      markRecovered: markRecovered,
    );
    if (!completed) {
      final current = await tx.findJobById(job.id);
      if (current == null || current.state != 'completed') {
        await _markAmbiguous(
          tx,
          job,
          'cannot mark job completed',
          markRecovered: markRecovered,
        );
      }
    }
  }

  Future<void> _cleanupTerminalJob(
    TagWriteStoreSession tx,
    TagWriteJobRow job,
    _ResolvedPaths paths,
  ) async {
    await _deleteOwnFile(paths.tempPath);
    final backup = await _readFileState(paths.backupPath);
    if (backup.exists && _matchesOriginal(backup, job)) {
      await _deleteOwnFile(paths.backupPath);
    }
    await _cleanupStagesClaimedByJob(tx, job.id, strict: false);
  }

  Future<void> _markAmbiguous(
    TagWriteStoreSession tx,
    TagWriteJobRow job,
    String message, {
    required bool markRecovered,
  }) async {
    if (job.errorCode == TagWriteErrorCodes.recoveryAmbiguous &&
        job.recovered == 1) {
      return;
    }
    final current = await tx.findJobById(job.id);
    if (current == null) return;
    if (tagTerminalJobStates.contains(current.state)) return;
    if (current.errorCode == TagWriteErrorCodes.recoveryAmbiguous &&
        current.recovered == 1) {
      return;
    }
    await tx.setJobError(
      job.id,
      errorCode: TagWriteErrorCodes.recoveryAmbiguous,
      errorMessage: message,
      now: _nowUtc(),
      markRecovered: markRecovered,
    );
  }

  Future<void> _markAmbiguousById(
    TagWriteStoreSession tx,
    String jobId, {
    required bool markRecovered,
  }) async {
    final current = await tx.findJobById(jobId);
    if (current == null) return;
    if (tagTerminalJobStates.contains(current.state)) return;
    if (current.errorCode == TagWriteErrorCodes.recoveryAmbiguous &&
        current.recovered == 1) {
      return;
    }
    await tx.setJobError(
      jobId,
      errorCode: TagWriteErrorCodes.recoveryAmbiguous,
      errorMessage: 'recovery could not converge this job safely',
      now: _nowUtc(),
      markRecovered: markRecovered,
    );
  }

  // ---------------------------------------------------------------------------
  // Cover stage cleanup
  // ---------------------------------------------------------------------------

  Future<void> _cleanupCoverStagesLocked(TagWriteStoreSession tx) async {
    final now = _nowUtc();
    final jobs = await tx.listAllJobs();
    final jobsById = <String, TagWriteJobRow>{
      for (final job in jobs) job.id: job,
    };
    final stages = await tx.listCoverStages();
    final referencedFiles = <String>{};
    for (final stage in stages) {
      final safePath = _stageFilePath(stage);
      if (safePath == null) continue;
      final claimedBy = stage.claimedByJobId;
      var remove = false;
      if (claimedBy == null) {
        remove = !now.isBefore(stage.expiresAt.toUtc());
      } else {
        final owner = jobsById[claimedBy];
        remove = owner == null || tagTerminalJobStates.contains(owner.state);
      }
      if (!remove) {
        referencedFiles.add(p.basename(safePath));
        continue;
      }
      final fileClean = await _deleteOwnFile(safePath);
      if (!fileClean) {
        referencedFiles.add(p.basename(safePath));
        continue;
      }
      try {
        await tx.deleteCoverStage(stage.id);
      } catch (_) {
        // Keep the row for a later cleanup attempt.
      }
    }
    final dir = Directory(coverStageDir);
    if (!await dir.exists()) return;
    List<FileSystemEntity> entries;
    try {
      entries = await dir.list(followLinks: false).toList();
    } catch (_) {
      return;
    }
    for (final entity in entries) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      final isStageName = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.jpg$',
      ).hasMatch(name);
      final isTempName = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.jpg\.tmp$',
      ).hasMatch(name);
      if (!isStageName && !isTempName) continue;
      if (isStageName && referencedFiles.contains(name)) continue;
      try {
        if (isTempName) {
          final stat = entity.statSync();
          final age = now.difference(stat.modified.toUtc());
          if (age.inMinutes < 120) continue;
        }
        await entity.delete();
      } catch (_) {
        // Best-effort orphan cleanup.
      }
    }
  }

  Future<bool> _cleanupStagesClaimedByJob(
    TagWriteStoreSession tx,
    String jobId, {
    required bool strict,
  }) async {
    List<CoverStageRow> stages;
    try {
      stages = await tx.listCoverStagesClaimedByJob(jobId);
    } catch (_) {
      return !strict;
    }
    for (final stage in stages) {
      final safePath = _stageFilePath(stage);
      if (safePath == null) {
        if (strict) return false;
        continue;
      }
      final fileClean = await _deleteOwnFile(safePath);
      if (!fileClean) {
        if (strict) return false;
        continue;
      }
      try {
        await tx.deleteCoverStage(stage.id);
      } catch (_) {
        if (strict) return false;
      }
    }
    return true;
  }

  Future<bool> _deleteOwnFile(String path) async {
    final type = _entityType(path);
    if (type == FileSystemEntityType.notFound) return true;
    if (type != FileSystemEntityType.file) return false;
    try {
      await File(path).delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Validates a stage row's stored rel_path: UUIDv4.jpg basename, no path
  /// separators, inside coverStageDir. Returns the full path or null.
  String? _stageFilePath(CoverStageRow stage) {
    if (!isValidTagJobId(stage.id)) return null;
    if (stage.mime != 'image/jpeg') return null;
    if (stage.relPath != '${stage.id}.jpg') return null;
    final rel = stage.relPath;
    if (rel.contains('/') ||
        rel.contains(r'\') ||
        rel.contains(':') ||
        p.isAbsolute(rel)) {
      return null;
    }
    final full = p.normalize(p.join(coverStageDir, rel));
    if (p.dirname(full) != coverStageDir) return null;
    return full;
  }

  Future<_StageCandidate> _validateStageForNewRequest(
    TagWriteStoreSession tx,
    String stageId,
  ) async {
    final now = _nowUtc();
    final row = await tx.readCoverStage(stageId);
    if (row == null) throw CoverStageExpiredException(stageId);
    if (row.claimedByJobId != null) {
      throw const TagWriteConflictException(TagWriteErrorCodes.coverStageInUse);
    }
    if (!now.isBefore(row.expiresAt.toUtc())) {
      throw CoverStageExpiredException(stageId);
    }
    if (!isTagSha256Hex(row.sha256)) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.coverInvalid,
        'staged cover digest is invalid',
      );
    }
    final path = _stageFilePath(row);
    if (path == null) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.coverInvalid,
        'staged cover path is invalid',
      );
    }
    final type = _entityType(path);
    if (type == FileSystemEntityType.notFound) {
      throw CoverStageExpiredException(stageId);
    }
    if (type != FileSystemEntityType.file) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.coverInvalid,
        'staged cover is not a regular file',
      );
    }
    try {
      final bytes = await File(path).readAsBytes();
      if (sha256.convert(bytes).toString() != row.sha256.toLowerCase()) {
        throw const TagWriteValidationException(
          TagWriteErrorCodes.coverInvalid,
          'staged cover does not match its digest',
        );
      }
    } on TagWriteValidationException {
      rethrow;
    } catch (_) {
      throw const TagWriteValidationException(
        TagWriteErrorCodes.coverInvalid,
        'staged cover cannot be read',
      );
    }
    return _StageCandidate(row: row, path: path);
  }

  // ---------------------------------------------------------------------------
  // Path, hashing, capability and DB helpers
  // ---------------------------------------------------------------------------

  DateTime _nowUtc() => _utcSecond(_clock());

  Future<void> _pruneCoverCacheBestEffort() async {
    try {
      await _store.pruneUnreferencedCovers();
    } catch (_) {
      // Best effort only; write-back success does not depend on pruning.
    }
  }

  Future<_ResolvedPaths?> _resolvePaths(
    TagWriteStoreSession tx, {
    required String rootId,
    required String relativePath,
    required String? tempName,
    required String? backupName,
  }) async {
    if (!isSafeUploadTargetRelPath(relativePath)) return null;
    if (tempName != null && tempName != p.basename(tempName)) return null;
    if (backupName != null && backupName != p.basename(backupName)) return null;
    final root = await tx.readRootRow(rootId);
    if (root == null) return null;
    final DirProbe rootProbe;
    try {
      rootProbe = await _platform.probeDirectory(root.path);
    } catch (_) {
      return null;
    }
    if (rootProbe.isReparsePoint) return null;
    final canonicalRoot = normalizeUploadDirPath(rootProbe.canonicalPath);
    if (canonicalRoot.isEmpty) return null;
    final segments = relativePath.split('/');
    if (segments.isEmpty) return null;
    final fileName = segments.last;
    final parentRel = segments.length == 1
        ? ''
        : segments.sublist(0, segments.length - 1).join('/');
    final parentRaw = parentRel.isEmpty
        ? root.path
        : joinUploadDirPath(root.path, parentRel);
    final DirProbe parentProbe;
    try {
      parentProbe = await _platform.probeDirectory(parentRaw);
    } catch (_) {
      return null;
    }
    if (parentProbe.isReparsePoint) return null;
    final canonicalParent = normalizeUploadDirPath(parentProbe.canonicalPath);
    final expectedParent = parentRel.isEmpty
        ? canonicalRoot
        : normalizeUploadDirPath(joinUploadDirPath(canonicalRoot, parentRel));
    if (uploadDirPathKey(canonicalParent) != uploadDirPathKey(expectedParent)) {
      return null;
    }
    if (!isUploadDirPathWithinOrEqual(canonicalRoot, canonicalParent)) {
      return null;
    }
    if (fileName.isEmpty ||
        fileName == '.' ||
        fileName == '..' ||
        fileName.contains('/') ||
        fileName.contains(r'\')) {
      return null;
    }
    final canonicalTarget = normalizeUploadDirPath(
      joinUploadDirPath(canonicalParent, fileName),
    );
    final canonicalTemp = tempName == null
        ? ''
        : normalizeUploadDirPath(joinUploadDirPath(canonicalParent, tempName));
    final canonicalBackup = backupName == null
        ? ''
        : normalizeUploadDirPath(
            joinUploadDirPath(canonicalParent, backupName),
          );
    for (final candidate in <String>[
      canonicalTarget,
      if (tempName != null) canonicalTemp,
      if (backupName != null) canonicalBackup,
    ]) {
      if (_entityType(candidate) == FileSystemEntityType.link) return null;
    }
    return _ResolvedPaths(
      targetPath: canonicalTarget,
      tempPath: canonicalTemp,
      backupPath: canonicalBackup,
      parentPath: canonicalParent,
    );
  }

  _JobShape? _parseJobShape(TagWriteJobRow job) {
    if (!isValidTagJobId(job.id)) return null;
    if (!isValidTagRequestId(job.requestId)) return null;
    if (!tagKnownJobStates.contains(job.state)) return null;
    if (job.tempName != tagTempNameForJob(job.id)) return null;
    if (job.backupName != tagBackupNameForJob(job.id)) return null;
    if (job.baseVersion < 1) return null;
    if (job.targetVersion != job.baseVersion + 1) return null;
    if (!isTagSha256Hex(job.originalSha256)) return null;
    final written = normalizeTagSha256(job.writtenSha256);
    if (job.writtenSha256 != null && written == null) return null;
    if (job.coverSha256 != null &&
        normalizeTagSha256(job.coverSha256) == null) {
      return null;
    }
    final coverAction = tagCoverActionFromWire(job.coverAction);
    if (coverAction == null) return null;
    if (coverAction == TagCoverAction.set) {
      if (job.coverStageId == null || !isValidTagJobId(job.coverStageId!)) {
        return null;
      }
    } else if (job.coverStageId != null) {
      return null;
    }
    if (!_identityColumnsValid(
          job.originalVolumeSerialHex,
          job.originalFileIdHex,
        ) ||
        !_identityColumnsValid(job.finalVolumeSerialHex, job.finalFileIdHex)) {
      return null;
    }
    Map<String, String?> fields;
    try {
      final decoded = decodeTagFieldsJson(job.fieldsJson);
      normalizeTagFieldChanges(decoded);
      fields = decoded;
    } catch (_) {
      return null;
    }
    if (fields.isEmpty && coverAction == TagCoverAction.keep) return null;
    return _JobShape(
      coverAction: coverAction,
      fields: fields,
      writtenSha: written,
      finalIdentity: _identityFromColumns(
        job.finalVolumeSerialHex,
        job.finalFileIdHex,
      ),
    );
  }

  Future<_FileState> _readFileState(
    String path, {
    bool includeHash = true,
  }) async {
    final type = _entityType(path);
    if (type == FileSystemEntityType.notFound) {
      return const _FileState(exists: false, isRegular: false);
    }
    if (type != FileSystemEntityType.file) {
      return const _FileState(exists: true, isRegular: false);
    }
    final stat = _statFile(path);
    if (stat == null) {
      return const _FileState(exists: true, isRegular: false);
    }
    String? hash;
    if (includeHash) {
      try {
        final raw = await _platform.sha256File(path);
        hash = normalizeTagSha256(raw);
      } catch (_) {
        hash = null;
      }
    }
    return _FileState(
      exists: true,
      isRegular: true,
      hash: hash,
      identity: await _identitySafe(path),
    );
  }

  bool _matchesOriginal(_FileState state, TagWriteJobRow job) {
    if (!state.exists || !state.isRegular || state.hash == null) return false;
    if (state.hash != normalizeTagSha256(job.originalSha256)) return false;
    final recorded = _identityFromColumns(
      job.originalVolumeSerialHex,
      job.originalFileIdHex,
    );
    if (recorded != null) {
      if (state.identity == null || state.identity != recorded) return false;
    }
    return true;
  }

  bool _matchesWritten(
    _FileState state,
    TagWriteJobRow job, {
    FileIdentity? requiredFinal,
  }) {
    final written = normalizeTagSha256(job.writtenSha256);
    if (written == null) return false;
    if (!state.exists || !state.isRegular || state.hash != written) {
      return false;
    }
    if (requiredFinal != null) {
      if (state.identity == null || state.identity != requiredFinal) {
        return false;
      }
    }
    return true;
  }

  Future<TagCapabilities> _capabilitiesSafe(String path) async {
    try {
      return await _platform.capabilities(path);
    } on TagWritePlatformException catch (error) {
      return _unavailableCapabilities(error.code);
    } catch (_) {
      return _unavailableCapabilities(TagWriteErrorCodes.fsError);
    }
  }

  Future<TagCapabilities> _capabilitiesForApply(String path) async {
    try {
      return await _platform.capabilities(path);
    } on TagWritePlatformException catch (error) {
      if (tagPlatformCapabilityCodes.contains(error.code)) {
        throw TagWriteConflictException(
          TagWriteErrorCodes.notWritable,
          reason: error.code,
        );
      }
      throw _ioFromPlatformError(error);
    } catch (_) {
      throw const TagWriteIoException(
        TagWriteErrorCodes.fsError,
        'capability check failed',
      );
    }
  }

  TagCapabilities _unavailableCapabilities(String reason) {
    return TagCapabilities(
      readable: false,
      writable: false,
      playable: false,
      format: null,
      reason: reason,
      encodingStatus: 'unknown',
      encodingSuspiciousFrames: 0,
      coverWritable: false,
      coverReason: reason,
      fields: const <String>[],
    );
  }

  void _requireWritable(
    TagCapabilities capabilities,
    Map<String, String?> fields,
    TagCoverAction coverAction,
  ) {
    if (!capabilities.readable || !capabilities.writable) {
      throw TagWriteConflictException(
        TagWriteErrorCodes.notWritable,
        reason: capabilities.reason ?? TagWriteErrorCodes.notWritable,
      );
    }
    if (coverAction != TagCoverAction.keep && !capabilities.coverWritable) {
      throw TagWriteConflictException(
        TagWriteErrorCodes.notWritable,
        reason: capabilities.coverReason ?? TagWriteErrorCodes.notWritable,
      );
    }
    for (final field in fields.keys) {
      if (!capabilities.fields.contains(field)) {
        throw TagWriteConflictException(
          TagWriteErrorCodes.notWritable,
          reason: 'FIELD_NOT_WRITABLE:$field',
        );
      }
    }
  }

  Future<TrackEditSnapshot> _snapshotFromSession(
    TagWriteStoreSession tx,
    String trackId,
  ) async {
    final track = await tx.readTrackRow(trackId);
    if (track == null) throw TagWriteNotFoundException(trackId);
    final root = await tx.readRootRow(track.rootId);
    TagCapabilities capabilities;
    if (root == null) {
      capabilities = _unavailableCapabilities(TagWriteErrorCodes.trackMissing);
    } else {
      capabilities = await _capabilitiesSafe(
        joinUploadDirPath(root.path, track.relativePath),
      );
    }
    return _snapshotFromTrackRow(track, capabilities);
  }

  TrackEditSnapshot _snapshotFromTrackRow(
    TrackRow track,
    TagCapabilities capabilities,
  ) {
    return TrackEditSnapshot(
      trackId: track.id,
      metadataVersion: track.metadataVersion,
      fields: <String, Object?>{
        'title': track.title,
        'artist': track.artist,
        'album': track.album,
        'genre': track.genre,
        'year': track.year,
        'trackNumber': track.trackNumber,
      },
      coverSha256: track.coverSha256,
      capabilities: capabilities,
    );
  }

  Future<void> _requireSameVolume(
    String parentPath,
    FileIdentity? targetIdentity,
  ) async {
    if (targetIdentity == null) return;
    final parentIdentity = await _identitySafe(parentPath);
    if (parentIdentity == null) return;
    if (parentIdentity.volumeSerialHex != targetIdentity.volumeSerialHex) {
      throw const TagWriteIoException(
        TagWriteErrorCodes.crossVolume,
        'target and temporary/backup directory are on different volumes',
      );
    }
  }

  Future<int?> _freeBytesSafe(String path) async {
    try {
      return await _platform.freeBytes(path);
    } catch (_) {
      return null;
    }
  }

  Future<String?> _sha256Platform(String path) async {
    try {
      final raw = await _platform.sha256File(path);
      return normalizeTagSha256(raw);
    } on TagWritePlatformException catch (error) {
      throw _ioFromPlatformError(error);
    } catch (_) {
      throw const TagWriteIoException(
        TagWriteErrorCodes.fsError,
        'streaming hash failed',
      );
    }
  }

  Future<FileIdentity?> _identitySafe(String path) async {
    try {
      return _normalizeIdentity(await _platform.fileIdentity(path));
    } catch (_) {
      return null;
    }
  }

  TagWriteException _mapPlatformWriteError(Object error) {
    if (error is TagWriteException) return error;
    if (error is TagWritePlatformException) {
      if (tagPlatformValidationCodes.contains(error.code)) {
        return TagWriteValidationException(
          error.code,
          error.message ?? 'invalid tag write input',
        );
      }
      if (tagPlatformCapabilityCodes.contains(error.code)) {
        return TagWriteConflictException(
          TagWriteErrorCodes.notWritable,
          reason: error.code,
          message: error.message,
        );
      }
      return TagWriteIoException(
        error.code.isEmpty ? TagWriteErrorCodes.fsError : error.code,
        error.message ?? 'tag write failed',
        osCode: error.osCode,
      );
    }
    return const TagWriteIoException(
      TagWriteErrorCodes.fsError,
      'tag write failed',
    );
  }

  TagWriteIoException _ioFromPlatformError(TagWritePlatformException error) {
    return TagWriteIoException(
      error.code.isEmpty ? TagWriteErrorCodes.fsError : error.code,
      error.message ?? 'file operation failed',
      osCode: error.osCode,
    );
  }

  _ReplaceDiagnostic _diagnosticFromOutcome(
    TagReplaceOutcome? outcome,
    TagWritePlatformException? error,
  ) {
    if (error != null) {
      final code = error.code.isEmpty
          ? TagWriteErrorCodes.replaceFailed
          : error.code;
      return _ReplaceDiagnostic(
        code: code,
        message: 'ReplaceFileW failed',
        osCode: error.osCode,
      );
    }
    final win32 = outcome?.win32Code;
    if (outcome == null) {
      return const _ReplaceDiagnostic(
        code: TagWriteErrorCodes.replaceFailed,
        message: 'ReplaceFileW outcome unavailable',
      );
    }
    if (win32 == 5 || win32 == 19 || win32 == 32 || win32 == 33) {
      return _ReplaceDiagnostic(
        code: TagWriteErrorCodes.accessDenied,
        message: 'ReplaceFileW access denied (win32=${win32 ?? 0})',
        osCode: win32,
      );
    }
    if (win32 == 17 || win32 == 1175) {
      return _ReplaceDiagnostic(
        code: TagWriteErrorCodes.crossVolume,
        message: 'ReplaceFileW cross-volume failure (win32=${win32 ?? 0})',
        osCode: win32,
      );
    }
    return _ReplaceDiagnostic(
      code: TagWriteErrorCodes.replaceFailed,
      message: outcome.succeeded
          ? 'ReplaceFileW reported success but the target did not match the written file'
          : 'ReplaceFileW failed (win32=${win32 ?? 0})',
      osCode: win32,
    );
  }

  static String _titleFallback(String relativePath) {
    return p.posix.basenameWithoutExtension(relativePath);
  }

  static String _normalizeCoverStageDir(String value) {
    if (value.trim().isEmpty) {
      throw ArgumentError.value(value, 'coverStageDir');
    }
    return p.normalize(p.absolute(value));
  }

  static FileSystemEntityType _entityType(String path) {
    return FileSystemEntity.typeSync(path, followLinks: false);
  }

  static FileStat? _statFile(String path) {
    try {
      return File(path).statSync();
    } catch (_) {
      return null;
    }
  }

  static DateTime _utcSecond(DateTime value) {
    final utc = value.toUtc();
    return DateTime.fromMillisecondsSinceEpoch(
      (utc.millisecondsSinceEpoch ~/ 1000) * 1000,
      isUtc: true,
    );
  }
}

// ---------------------------------------------------------------------------
// Internal value types
// ---------------------------------------------------------------------------

class _ResolvedPaths {
  const _ResolvedPaths({
    required this.targetPath,
    required this.tempPath,
    required this.backupPath,
    required this.parentPath,
  });

  final String targetPath;
  final String tempPath;
  final String backupPath;
  final String parentPath;
}

class _StageCandidate {
  const _StageCandidate({required this.row, required this.path});

  final CoverStageRow row;
  final String path;
}

class _JobShape {
  const _JobShape({
    required this.coverAction,
    required this.fields,
    required this.writtenSha,
    required this.finalIdentity,
  });

  final TagCoverAction coverAction;
  final Map<String, String?> fields;
  final String? writtenSha;
  final FileIdentity? finalIdentity;
}

class _FileState {
  const _FileState({
    required this.exists,
    required this.isRegular,
    this.hash,
    this.identity,
  });

  final bool exists;
  final bool isRegular;
  final String? hash;
  final FileIdentity? identity;
}

class _ReplaceDiagnostic {
  const _ReplaceDiagnostic({
    required this.code,
    required this.message,
    this.osCode,
  });

  final String code;
  final String message;
  final int? osCode;
}

bool _identityColumnsValid(String? volumeSerialHex, String? fileIdHex) {
  if (volumeSerialHex == null && fileIdHex == null) return true;
  if (volumeSerialHex == null || fileIdHex == null) return false;
  return RegExp(r'^[0-9a-fA-F]{16}$').hasMatch(volumeSerialHex) &&
      RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(fileIdHex);
}

FileIdentity? _identityFromColumns(String? volumeSerialHex, String? fileIdHex) {
  if (volumeSerialHex == null || fileIdHex == null) return null;
  if (!_identityColumnsValid(volumeSerialHex, fileIdHex)) return null;
  return FileIdentity(
    volumeSerialHex: volumeSerialHex.toLowerCase(),
    fileIdHex: fileIdHex.toLowerCase(),
  );
}

FileIdentity? _normalizeIdentity(FileIdentity? identity) {
  if (identity == null) return null;
  if (!identity.isWellFormed) return null;
  return FileIdentity(
    volumeSerialHex: identity.volumeSerialHex.toLowerCase(),
    fileIdHex: identity.fileIdHex.toLowerCase(),
  );
}
