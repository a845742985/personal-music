import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pm_contract/pm_contract.dart'
    show ApiErrorCodes, UploadInitRequest, UploadLimits;
import 'package:unorm_dart/unorm_dart.dart' as unorm;

import '../library/errors.dart';
import '../library/library_store.dart';
import '../library/models.dart';
import 'upload_dir_validation.dart';
import 'upload_models.dart';
import 'upload_platform.dart';
import 'upload_store.dart';

/// Maximum size of one uploaded chunk (4 MiB); frozen in S2-05.
const int uploadChunkSize = UploadLimits.chunkSize;

/// Maximum JSON body accepted by POST /api/upload/init (16 KiB).
const int uploadMaxInitBodyBytes = UploadLimits.maxInitBodyBytes;

/// Free-space safety margin required before creating an upload task/chunk.
const int uploadSpaceSafetyMarginBytes = UploadLimits.spaceSafetyMarginBytes;

/// Maximum number of numeric suffix attempts for a conflicting target name.
const int uploadMaxSuffixAttempts = UploadLimits.maxSuffixAttempts;

/// Longest final absolute path accepted for an upload target (Windows
/// MAX_PATH minus the terminating NUL). Never truncated.
const int uploadMaxFinalPathLength = UploadLimits.maxFinalPathLength;

void _defaultLog(String message) {}

/// Whether [value] is a valid 64-hex SHA-256 digest (any case).
bool isValidUploadSha256Value(String value) =>
    normalizeUploadSha256(value) != null;

/// Shapes [rawFileName] following design §5.4: NFC, basename, replacement of
/// Windows-illegal and control characters with '_', trailing dots/spaces
/// removed, reserved device names prefixed with '_', lower-case extension and
/// an extension whitelist (mp3/flac/wav/ape/opus; .ogg is rejected). The
/// returned display name is at most 120 UTF-16 code units.
SanitizedUploadFileName sanitizeUploadFileName(String rawFileName) {
  var value = unorm.nfc(rawFileName);
  var lastSeparator = -1;
  for (var i = 0; i < value.length; i++) {
    final unit = value.codeUnitAt(i);
    if (unit == 0x2F || unit == 0x5C) lastSeparator = i;
  }
  if (lastSeparator >= 0) value = value.substring(lastSeparator + 1);
  if (value.isEmpty || value == '.' || value == '..') {
    return const SanitizedUploadFileName.invalid();
  }

  final buffer = StringBuffer();
  for (final rune in value.runes) {
    final char = String.fromCharCode(rune);
    final illegal =
        rune < 0x20 ||
        rune == 0x7f ||
        char == '<' ||
        char == '>' ||
        char == ':' ||
        char == '"' ||
        char == '|' ||
        char == '?' ||
        char == '*';
    buffer.write(illegal ? '_' : char);
  }
  value = buffer.toString();
  while (value.isNotEmpty && (value.endsWith('.') || value.endsWith(' '))) {
    value = value.substring(0, value.length - 1);
  }
  if (value.isEmpty || value == '.' || value == '..') {
    return const SanitizedUploadFileName.invalid();
  }

  // Windows reserves device names even with an extension (NUL.txt,
  // NUL.tar.gz). Check the part before the first dot, ignoring trailing
  // spaces that Windows discards.
  final firstDot = value.indexOf('.');
  final deviceStem = (firstDot >= 0 ? value.substring(0, firstDot) : value)
      .replaceFirst(RegExp(r' +$'), '')
      .toUpperCase();
  if (_reservedDeviceNames.contains(deviceStem)) {
    value = '_$value';
  }

  final lastDot = value.lastIndexOf('.');
  if (lastDot < 0) return const SanitizedUploadFileName.unsupported();
  final stem = value.substring(0, lastDot);
  final extension = value.substring(lastDot + 1).toLowerCase();
  if (!supportedUploadAudioExtensions.contains('.$extension')) {
    return const SanitizedUploadFileName.unsupported();
  }
  final name = '$stem.$extension';
  if (name.length > maxUploadFileNameLength ||
      !isSafeUploadDisplayFileName(name)) {
    return const SanitizedUploadFileName.invalid();
  }
  return SanitizedUploadFileName.valid(
    name: name,
    stem: stem,
    extension: extension,
  );
}

const Set<String> _reservedDeviceNames = <String>{
  'CON',
  'PRN',
  'AUX',
  'NUL',
  'COM1',
  'COM2',
  'COM3',
  'COM4',
  'COM5',
  'COM6',
  'COM7',
  'COM8',
  'COM9',
  'LPT1',
  'LPT2',
  'LPT3',
  'LPT4',
  'LPT5',
  'LPT6',
  'LPT7',
  'LPT8',
  'LPT9',
};

/// Reason a raw file name was rejected by [sanitizeUploadFileName].
enum UploadFileNameError { invalidName, unsupportedMedia }

/// Result of [sanitizeUploadFileName].
class SanitizedUploadFileName {
  const SanitizedUploadFileName.valid({
    required this.name,
    required this.stem,
    required this.extension,
  }) : error = null;

  const SanitizedUploadFileName.invalid()
    : name = null,
      stem = null,
      extension = null,
      error = UploadFileNameError.invalidName;

  const SanitizedUploadFileName.unsupported()
    : name = null,
      stem = null,
      extension = null,
      error = UploadFileNameError.unsupportedMedia;

  /// Sanitized display name (NFC, lower-case extension) or null on failure.
  final String? name;
  final String? stem;

  /// Extension without the dot (lower case) or null on failure.
  final String? extension;
  final UploadFileNameError? error;

  bool get isValid => error == null;
}

/// Formats a UTC timestamp as ISO-8601 without a fractional part, matching the
/// wire examples (2026-12-29T10:00:00Z).
String formatUploadTimestamp(DateTime value) {
  final iso = value.toUtc().toIso8601String();
  return iso.replaceFirst(RegExp(r'\.\d+Z$'), 'Z');
}

/// Failure of an upload service operation with the HTTP mapping. Messages are
/// safe for clients and never contain filesystem paths or credentials.
class UploadServiceException implements Exception {
  const UploadServiceException(
    this.statusCode,
    this.code,
    this.message, {
    this.headers = const <String, String>{},
  });

  final int statusCode;
  final String code;
  final String message;
  final Map<String, String> headers;

  @override
  String toString() => 'UploadServiceException($statusCode $code): $message';
}

/// Outcome of [UploadService.init]. [created] distinguishes HTTP 201 (new
/// task) from HTTP 200 (idempotent replay).
class UploadInitResult {
  const UploadInitResult.upload(this.task, {required this.created})
    : status = UploadInitStatus.upload,
      trackId = null;

  const UploadInitResult.duplicate(this.trackId)
    : status = UploadInitStatus.duplicate,
      task = null,
      created = false;

  final UploadInitStatus status;
  final UploadTask? task;
  final String? trackId;
  final bool created;

  bool get isDuplicate => status == UploadInitStatus.duplicate;
}

enum UploadInitStatus { upload, duplicate }

/// Outcome of [UploadService.appendChunk].
class UploadChunkResult {
  const UploadChunkResult(this.task);

  final UploadTask task;

  String get taskId => task.id;
  int get offsetBytes => task.offsetBytes;
  UploadTaskState get state => task.state;
  DateTime get expiresAt => task.expiresAt;
}

/// Ticket returned by [UploadService.prepareChunk] before reading the body.
class UploadChunkTicket {
  const UploadChunkTicket({
    required this.taskId,
    required this.offset,
    required this.length,
  });

  final String taskId;
  final int offset;
  final int length;
}

/// Outcome of [UploadService.status].
class UploadStatusResult {
  const UploadStatusResult(this.task);

  final UploadTask task;
}

/// Outcome of [UploadService.complete].
class UploadCompleteResult {
  const UploadCompleteResult({
    required this.status,
    required this.taskId,
    required this.trackId,
    required this.fileName,
    this.finalName,
  });

  /// completed or duplicate.
  final String status;
  final String taskId;
  final String trackId;
  final String fileName;
  final String? finalName;

  bool get isDuplicate => status == 'duplicate';
}

/// Outcome of [UploadService.abort].
class UploadAbortResult {
  const UploadAbortResult({required this.taskId, required this.state});

  final String taskId;
  final UploadTaskState state;
}

/// One non-fatal issue collected by recovery/cleanup.
class UploadCleanupIssue {
  const UploadCleanupIssue({
    required this.operation,
    required this.code,
    required this.message,
    this.taskId,
  });

  final String operation;
  final String code;
  final String message;
  final String? taskId;
}

/// Summary of [UploadService.recoverAndCleanup] / [UploadService.cleanup].
class UploadCleanupSummary {
  int expiredReceiving = 0;
  int deletedTerminalTasks = 0;
  int recoveredReceiving = 0;
  int recoveredMerging = 0;
  int failedTasks = 0;
  int skippedTasks = 0;
  int deletedTempFiles = 0;
  int deletedOrphanParts = 0;
  final List<UploadCleanupIssue> issues = <UploadCleanupIssue>[];

  bool get hasIssues => issues.isNotEmpty;

  void addIssue(
    String operation,
    String code,
    String message, {
    String? taskId,
  }) {
    issues.add(
      UploadCleanupIssue(
        operation: operation,
        code: code,
        message: message,
        taskId: taskId,
      ),
    );
  }
}

/// Test-only hooks used to simulate crashes/DB failures. Production callers
/// leave them unset.
class UploadServiceHooks {
  const UploadServiceHooks({this.beforeChunkOffsetUpdate, this.beforeIngest});

  /// Called after chunk bytes were written and flushed, before the persisted
  /// offset is advanced. Throwing simulates a failed DB update; the file stays
  /// longer than the DB offset until recovery truncates it.
  final FutureOr<void> Function(UploadTask task)? beforeChunkOffsetUpdate;

  /// Called after the final file has been renamed (or found already in place)
  /// and just before ingestion. Throwing simulates a DB failure after rename:
  /// the task stays merging and the final file is kept for retry/recovery.
  final FutureOr<void> Function(UploadTask task)? beforeIngest;
}

/// Upload state machine, validation, dedup, no-overwrite rename, ingestion and
/// recovery/cleanup (design §5/§6). Transport-agnostic: the HTTP layer maps
/// [UploadServiceException] to status/error envelopes.
class UploadService {
  UploadService({
    required LibraryStore store,
    required UploadPlatform platform,
    required AudioMetadataReader metadataReader,
    UploadWriteProbe? writeProbe,
    DateTime Function()? clock,
    UploadServiceHooks? hooks,
    void Function(String message)? logSink,
  }) : _store = store,
       _platform = platform,
       _metadataReader = metadataReader,
       _writeProbe = writeProbe ?? defaultUploadWriteProbe,
       _clock = clock ?? DateTime.now,
       _hooks = hooks ?? const UploadServiceHooks(),
       _logSink = logSink ?? _defaultLog;

  final LibraryStore _store;
  final UploadPlatform _platform;
  final AudioMetadataReader _metadataReader;
  final UploadWriteProbe _writeProbe;
  final DateTime Function() _clock;
  final UploadServiceHooks _hooks;
  final void Function(String message) _logSink;

  final _KeyedMutex _taskLocks = _KeyedMutex();
  final _KeyedMutex _dirLocks = _KeyedMutex();
  final _KeyedMutex _recoveryLocks = _KeyedMutex();

  DateTime _nowUtc() => _clock().toUtc();

  bool _isExpired(UploadTask task) =>
      !_nowUtc().isBefore(task.expiresAt.toUtc());

  void _log(String message) {
    try {
      _logSink(message);
    } catch (_) {
      // Diagnostics must never break upload handling.
    }
  }

  // -------------------------------------------------------------------------
  // Public API
  // -------------------------------------------------------------------------

  /// Validates payload and creates a receiving task, or returns the existing
  /// task for the same requestId, or reports a known-content duplicate.
  Future<UploadInitResult> init(UploadInitRequest request) {
    return _guard(() async {
      if (!isValidUploadRequestId(request.requestId)) {
        throw _badRequest(
          'requestId must be 8-64 characters of [A-Za-z0-9_-].',
        );
      }
      if (request.size < 1) {
        throw _badRequest('size must be between 1 byte and 2 GiB.');
      }
      if (request.size > maxUploadBytes) {
        throw _error(
          413,
          ApiErrorCodes.payloadTooLarge,
          'Upload size exceeds 2 GiB.',
        );
      }
      final normalizedSha = normalizeUploadSha256(request.sha256);
      if (normalizedSha == null) {
        throw _badRequest('sha256 must be 64 hex characters.');
      }
      final sanitized = sanitizeUploadFileName(request.fileName);
      if (sanitized.error == UploadFileNameError.invalidName) {
        throw _error(
          400,
          ApiErrorCodes.uploadInvalidFileName,
          'The file name is not valid after sanitization.',
        );
      }
      if (sanitized.error == UploadFileNameError.unsupportedMedia) {
        throw _error(
          415,
          ApiErrorCodes.uploadUnsupportedMedia,
          'Only mp3, flac, wav, ape and opus uploads are supported.',
        );
      }
      final fileName = sanitized.name!;

      // Resolve the destination (only the default directory may be created
      // automatically). A saved setting that no longer resolves fails.
      final settings = await _store.getUploadSettings();
      final String rootId;
      final String relDir;
      if (settings == null) {
        final plan = await _store.ensureDefaultUploadDir(
          platform: _platform,
          writeProbe: _writeProbe,
          now: _nowUtc(),
        );
        if (plan.error != null || plan.rootId == null) {
          throw _dirUnavailable;
        }
        rootId = plan.rootId!;
        relDir = plan.relativeDir;
      } else {
        final root = await _store.getRoot(settings.rootId);
        if (root == null || !isSafeUploadRelativeDir(settings.relDir)) {
          throw _dirUnavailable;
        }
        rootId = settings.rootId;
        relDir = settings.relDir;
      }

      // Request-id idempotency (same requestId never creates a second task).
      final existing = await _store.findUploadTaskByRequestId(
        request.requestId,
      );
      if (existing != null) {
        if (existing.fileName != fileName ||
            existing.sizeBytes != request.size ||
            existing.sha256 != normalizedSha) {
          throw _error(
            409,
            ApiErrorCodes.uploadRequestConflict,
            'requestId was already used with a different payload.',
          );
        }
        return UploadInitResult.upload(existing, created: false);
      }

      // Known content: do not create a task or temporary directory.
      final known = await _store.findPresentTrackByContentHash(
        sizeBytes: request.size,
        sha256: normalizedSha,
      );
      if (known != null) return UploadInitResult.duplicate(known.id);

      // Fully validate the destination directory each time.
      final destination = await _resolveDestination(
        rootId: rootId,
        relDir: relDir,
      );
      final finalPathLength =
          destination.canonicalDir.length + 1 + fileName.length;
      if (finalPathLength > uploadMaxFinalPathLength) {
        throw _error(
          400,
          ApiErrorCodes.uploadInvalidFileName,
          'The final upload path is too long.',
        );
      }

      final free = await _freeBytes(destination.canonicalDir);
      if (free < request.size + uploadSpaceSafetyMarginBytes) {
        throw _insufficientSpace;
      }

      await _ensureIncomingDir(destination.canonicalDir);

      final created = await _store.createUploadTask(
        requestId: request.requestId,
        fileName: fileName,
        sizeBytes: request.size,
        sha256: normalizedSha,
        destinationRootId: rootId,
        destinationRelDir: relDir,
        now: _nowUtc(),
      );
      return UploadInitResult.upload(created.task, created: created.created);
    });
  }

  /// Pre-validates a chunk request without reading or writing its body. The
  /// HTTP layer calls this before buffering the body; [appendChunk] revalidates
  /// under the task lock.
  Future<UploadChunkTicket> prepareChunk(
    String taskId, {
    required int offset,
    required int length,
  }) {
    return _guard(() async {
      if (length < 1 || length > uploadChunkSize) {
        throw _payloadTooLarge;
      }
      if (offset < 0) {
        throw _badRequest('offset must be a non-negative integer.');
      }
      return _taskLocks.run(taskId, () async {
        final task = await _loadTaskForRequest(taskId);
        _requireReceiving(task);
        if (offset != task.offsetBytes) throw _offsetMismatch(task);
        if (offset + length > task.sizeBytes) throw _payloadTooLarge;
        return UploadChunkTicket(
          taskId: taskId,
          offset: offset,
          length: length,
        );
      });
    });
  }

  /// Appends [bytes] at [offset] after validating the task and the filesystem.
  ///
  /// Bytes are written and flushed before the persisted offset is advanced.
  /// If persisting the offset fails, the file may be longer than the DB offset;
  /// recovery truncates the file back to the persisted offset and the caller
  /// receives a 500 without a bogus progress response.
  Future<UploadChunkResult> appendChunk(
    String taskId,
    int offset,
    List<int> bytes,
  ) {
    return _guard(() async {
      if (bytes.isEmpty || bytes.length > uploadChunkSize) {
        throw _payloadTooLarge;
      }
      if (offset < 0) {
        throw _badRequest('offset must be a non-negative integer.');
      }
      return _taskLocks.run(taskId, () async {
        final task = await _loadTaskForRequest(taskId);
        _requireReceiving(task);
        if (offset != task.offsetBytes) throw _offsetMismatch(task);
        if (offset + bytes.length > task.sizeBytes) throw _payloadTooLarge;

        final paths = await _requireTaskPaths(task, requireTarget: false);
        await _ensureIncomingDir(paths.destination.canonicalDir);

        final tempType = await _entityType(paths.tempAbs);
        if (tempType == FileSystemEntityType.link ||
            tempType == FileSystemEntityType.directory) {
          await _recordErrorBestEffort(
            taskId,
            ApiErrorCodes.uploadDirUnavailable,
            'Temporary upload path is not a regular file.',
          );
          throw _dirUnavailable;
        }

        final free = await _freeBytes(paths.destination.canonicalDir);
        final remaining = task.sizeBytes - offset;
        if (free < remaining + uploadSpaceSafetyMarginBytes) {
          throw _insufficientSpace;
        }

        RandomAccessFile? raf;
        try {
          final file = File(paths.tempAbs);
          raf = await file.open(mode: FileMode.append);
          final length = await raf.length();
          if (length < offset) {
            await raf.close();
            raf = null;
            // The temporary file lost bytes. Align the DB offset downwards and
            // tell the client (416 + Upload-Offset) where to resume.
            final repaired = await _store.repairUploadTaskOffset(
              taskId,
              offsetBytes: length,
              now: _nowUtc(),
            );
            throw _offsetMismatch(repaired);
          }
          if (length > offset) {
            await raf.truncate(offset);
          }
          await raf.setPosition(offset);
          await raf.writeFrom(bytes);
          await raf.flush();
          await raf.close();
          raf = null;
        } on UploadServiceException {
          rethrow;
        } on UploadException catch (error) {
          throw _mapStoreError(error);
        } on FileSystemException {
          throw _ioError('Could not write the upload chunk.');
        } finally {
          if (raf != null) {
            try {
              await raf.close();
            } catch (_) {}
          }
        }

        try {
          final hook = _hooks.beforeChunkOffsetUpdate;
          if (hook != null) await hook(task);
        } catch (_) {
          throw _ioError('Could not record upload progress.');
        }

        try {
          final updated = await _store.updateUploadTaskOffset(
            taskId,
            expectedOffset: offset,
            newOffset: offset + bytes.length,
            now: _nowUtc(),
          );
          return UploadChunkResult(updated);
        } on UploadException catch (error) {
          if (error.code == UploadErrorCode.uploadOffsetMismatch) {
            final current = await _store.getUploadTask(taskId);
            if (current != null) throw _offsetMismatch(current);
          }
          if (error.code == UploadErrorCode.uploadStateConflict) {
            final current = await _store.getUploadTask(taskId);
            if (current != null && current.state == UploadTaskState.expired) {
              throw _expired;
            }
            throw _stateConflict;
          }
          if (error.code == UploadErrorCode.uploadTaskNotFound) {
            throw _notFound;
          }
          throw _ioError('Could not record upload progress.');
        } catch (_) {
          throw _ioError('Could not record upload progress.');
        }
      });
    });
  }

  /// Returns the current task snapshot. Lazy-expires receiving tasks whose TTL
  /// elapsed and reports 410 for expired or newly expired tasks.
  Future<UploadStatusResult> status(String taskId) {
    return _guard(() async {
      return _taskLocks.run(taskId, () async {
        final task = await _store.getUploadTask(taskId);
        if (task == null) throw _notFound;
        if (task.state == UploadTaskState.receiving && _isExpired(task)) {
          await _expireDueTasksAndParts();
          throw _expired;
        }
        if (task.state == UploadTaskState.expired) throw _expired;
        return UploadStatusResult(task);
      });
    });
  }

  /// Aborts a receiving task after deleting its own validated temporary file.
  /// Already-aborted tasks return idempotently. Other states conflict.
  Future<UploadAbortResult> abort(String taskId) {
    return _guard(() async {
      return _taskLocks.run(taskId, () async {
        final task = await _store.getUploadTask(taskId);
        if (task == null) throw _notFound;
        if (task.state == UploadTaskState.receiving && _isExpired(task)) {
          await _expireDueTasksAndParts();
          throw _expired;
        }
        if (task.state == UploadTaskState.expired) throw _expired;
        if (task.state == UploadTaskState.aborted) {
          return UploadAbortResult(
            taskId: taskId,
            state: UploadTaskState.aborted,
          );
        }
        if (task.state != UploadTaskState.receiving) throw _stateConflict;

        final paths = await _requireTaskPaths(task, requireTarget: false);
        final incomingExists = await _requireIncomingSafe(
          paths,
          allowMissing: true,
        );
        if (incomingExists) {
          final tempType = await _entityType(paths.tempAbs);
          if (tempType == FileSystemEntityType.link ||
              tempType == FileSystemEntityType.directory) {
            await _recordErrorBestEffort(
              taskId,
              ApiErrorCodes.uploadDirUnavailable,
              'Temporary upload path is not a regular file.',
            );
            throw _dirUnavailable;
          }
          if (tempType == FileSystemEntityType.file) {
            try {
              await File(paths.tempAbs).delete();
            } on FileSystemException {
              throw _ioError('Could not delete the temporary upload file.');
            }
          }
        }
        try {
          final aborted = await _store.abortUploadTask(taskId, now: _nowUtc());
          return UploadAbortResult(taskId: taskId, state: aborted.state);
        } on UploadException catch (error) {
          throw _mapStoreError(error);
        }
      });
    });
  }

  /// Completes a receiving/merging task synchronously: validates size/SHA,
  /// inspects content, reads metadata, deduplicates, persists merging + target
  /// before a no-overwrite rename, and ingests in one transaction.
  Future<UploadCompleteResult> complete(String taskId) {
    return _guard(() async {
      return _taskLocks.run(taskId, () async {
        final task = await _store.getUploadTask(taskId);
        if (task == null) throw _notFound;
        final terminal = _terminalCompleteResult(task);
        if (terminal != null) return terminal;
        if (task.state == UploadTaskState.failed ||
            task.state == UploadTaskState.aborted) {
          throw _stateConflict;
        }
        if (task.state == UploadTaskState.receiving && _isExpired(task)) {
          await _expireDueTasksAndParts();
          throw _expired;
        }
        if (task.state == UploadTaskState.expired) throw _expired;
        if (task.state == UploadTaskState.receiving &&
            task.offsetBytes != task.sizeBytes) {
          throw _incomplete;
        }
        return _dirLocks.run(
          _dirLockKey(task.destinationRootId, task.destinationRelDir),
          () async {
            final current = await _store.getUploadTask(taskId);
            if (current == null) throw _notFound;
            final terminalInner = _terminalCompleteResult(current);
            if (terminalInner != null) return terminalInner;
            if (current.state == UploadTaskState.failed ||
                current.state == UploadTaskState.aborted) {
              throw _stateConflict;
            }
            if (current.state == UploadTaskState.expired) throw _expired;
            if (current.state == UploadTaskState.receiving) {
              if (current.offsetBytes != current.sizeBytes) throw _incomplete;
              return _completeReceivingLocked(current);
            }
            if (current.state == UploadTaskState.merging) {
              return _convergeMergingLocked(current);
            }
            throw _stateConflict;
          },
        );
      });
    });
  }

  /// Recovers interrupted tasks and cleans expiry/orphans. Idempotent and safe
  /// to call at startup and repeatedly.
  Future<UploadCleanupSummary> recoverAndCleanup() {
    return _recoveryLocks.run('recovery', () async {
      final summary = UploadCleanupSummary();
      await _expireAndPurgeInto(summary);
      await _recoverOpenTasks(summary);
      await _cleanupTerminalTempAndOrphans(summary);
      return summary;
    });
  }

  /// Expires/purges due task rows and removes terminal temp files and stale
  /// orphan .part files. Does not recover open merging/receiving tasks.
  Future<UploadCleanupSummary> cleanup() {
    return _recoveryLocks.run('recovery', () async {
      final summary = UploadCleanupSummary();
      await _expireAndPurgeInto(summary);
      await _cleanupTerminalTempAndOrphans(summary);
      return summary;
    });
  }

  // -------------------------------------------------------------------------
  // Complete paths
  // -------------------------------------------------------------------------

  UploadCompleteResult? _terminalCompleteResult(UploadTask task) {
    switch (task.state) {
      case UploadTaskState.completed:
        final trackId = task.resultTrackId;
        if (trackId == null) {
          throw _ioError('Completed upload task has no result track.');
        }
        final target = task.targetRelPath;
        return UploadCompleteResult(
          status: 'completed',
          taskId: task.id,
          trackId: trackId,
          fileName: task.fileName,
          finalName: target == null ? null : p.posix.basename(target),
        );
      case UploadTaskState.duplicate:
        final trackId = task.duplicateOfTrackId;
        if (trackId == null) {
          throw _ioError('Duplicate upload task has no duplicate track.');
        }
        return UploadCompleteResult(
          status: 'duplicate',
          taskId: task.id,
          trackId: trackId,
          fileName: task.fileName,
        );
      default:
        return null;
    }
  }

  Future<UploadCompleteResult> _completeReceivingLocked(UploadTask task) async {
    final paths = await _requireTaskPaths(task, requireTarget: false);
    await _requireIncomingSafe(paths, allowMissing: true);
    final tempType = await _entityType(paths.tempAbs);
    if (tempType == FileSystemEntityType.link ||
        tempType == FileSystemEntityType.directory) {
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadDirUnavailable,
        'Temporary upload path is not a regular file.',
      );
      throw _dirUnavailable;
    }
    if (tempType != FileSystemEntityType.file) {
      await _failAndCleanTemp(
        task,
        paths,
        ApiErrorCodes.uploadChecksumMismatch,
        'Upload data is missing.',
      );
      throw _checksumMismatch;
    }

    final FileStat stat;
    try {
      stat = await File(paths.tempAbs).stat();
    } on FileSystemException {
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Could not read the temporary upload file.',
      );
      throw _ioError('Could not read the temporary upload file.');
    }
    if (stat.type != FileSystemEntityType.file || stat.size != task.sizeBytes) {
      await _failAndCleanTemp(
        task,
        paths,
        ApiErrorCodes.uploadChecksumMismatch,
        'Upload size does not match the declared size.',
      );
      throw _checksumMismatch;
    }

    String? hash;
    try {
      hash = await _hashFile(paths.tempAbs);
    } on UploadServiceException catch (error) {
      await _recordErrorBestEffort(task.id, error.code, error.message);
      rethrow;
    }
    if (hash == null || hash != task.sha256) {
      await _failAndCleanTemp(
        task,
        paths,
        ApiErrorCodes.uploadChecksumMismatch,
        'Upload checksum does not match.',
      );
      throw _checksumMismatch;
    }

    final content = await _inspectAndReadMetadataForReceiving(task, paths);

    if (!content.needsFinalInspection) {
      final duplicateTrackId = await _findDuplicate(task, paths);
      if (duplicateTrackId != null) {
        try {
          await _store.setUploadTaskDuplicate(
            task.id,
            duplicateOfTrackId: duplicateTrackId,
            now: _nowUtc(),
          );
        } on UploadException catch (error) {
          throw _mapStoreError(error);
        } catch (_) {
          throw _ioError('Could not record the duplicate upload.');
        }
        await _deleteFileBestEffort(paths.tempAbs);
        return UploadCompleteResult(
          status: 'duplicate',
          taskId: task.id,
          trackId: duplicateTrackId,
          fileName: task.fileName,
        );
      }
    }

    return _moveAndIngestFromTemp(
      task,
      paths,
      content,
      sourceAbs: paths.tempAbs,
      sourceIsTemp: true,
      forceNewTarget: false,
    );
  }

  Future<_ContentCheck> _inspectAndReadMetadataForReceiving(
    UploadTask task,
    _TaskPaths paths,
  ) async {
    final AudioUploadInspection inspection;
    try {
      inspection = await _platform.inspectUpload(paths.tempAbs);
    } on UploadPlatformException catch (error) {
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Could not inspect the uploaded file.',
      );
      if (error.error == UploadPlatformError.notFound) {
        await _failAndCleanTemp(
          task,
          paths,
          ApiErrorCodes.uploadChecksumMismatch,
          'Upload data is missing.',
        );
        throw _checksumMismatch;
      }
      throw _ioError('Could not inspect the uploaded file.');
    } catch (_) {
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Could not inspect the uploaded file.',
      );
      throw _ioError('Could not inspect the uploaded file.');
    }
    final AudioMetadata metadata;
    try {
      metadata = await _metadataReader(paths.tempAbs, includeCover: true);
    } catch (_) {
      await _failAndCleanTemp(
        task,
        paths,
        ApiErrorCodes.uploadUnsupportedMedia,
        'Audio metadata could not be read.',
      );
      throw _unsupportedMedia;
    }
    if (!inspection.accepted) {
      // A platform may reject the temporary `.part` extension before sniffing
      // the bytes (the Rust probe compares content with the path extension).
      // Read metadata from the temp bytes now, move the file to its final
      // extension under the directory lock, and re-inspect the final path
      // before ingestion (see _moveAndIngestFromTemp).
      return _ContentCheck(metadata: metadata, needsFinalInspection: true);
    }
    return _ContentCheck(metadata: metadata, needsFinalInspection: false);
  }

  /// Converges a task already persisted as merging (design §6.4).
  Future<UploadCompleteResult> _convergeMergingLocked(UploadTask task) async {
    final paths = await _requireTaskPaths(task, requireTarget: true);
    await _requireIncomingSafe(paths, allowMissing: true);
    final targetRel = task.targetRelPath!;
    final targetAbs = paths.targetAbs!;
    final targetType = await _entityType(targetAbs);
    final tempType = await _entityType(paths.tempAbs);
    final inspectAbs = _inspectionAbsPath(task, paths);
    final inspectType = await _entityType(inspectAbs);
    if (tempType == FileSystemEntityType.link ||
        tempType == FileSystemEntityType.directory ||
        inspectType == FileSystemEntityType.link ||
        inspectType == FileSystemEntityType.directory) {
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadDirUnavailable,
        'Temporary upload path is not a regular file.',
      );
      throw _dirUnavailable;
    }
    final tempExists = tempType == FileSystemEntityType.file;
    final inspectExists = inspectType == FileSystemEntityType.file;
    if (tempExists && inspectExists) {
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Upload temporary state is inconsistent.',
      );
      throw _ioError('Upload temporary state is inconsistent.');
    }
    final hasSource = tempExists || inspectExists;
    final sourceAbs = tempExists
        ? paths.tempAbs
        : (inspectExists ? inspectAbs : null);

    if (targetType != FileSystemEntityType.notFound) {
      if (!hasSource) {
        if (targetType == FileSystemEntityType.file &&
            await _fileMatches(task, targetAbs)) {
          return _completeFromExistingTarget(task, paths, targetRel, targetAbs);
        }
        await _markTaskFailedOnly(
          task.id,
          ApiErrorCodes.uploadIoError,
          'Temporary upload data is missing and the target path is occupied.',
        );
        throw _ioError(
          'Temporary upload data is missing and the target path is occupied.',
        );
      }
      // Our source still exists alongside a target file: the target is not
      // ours (never overwrite/delete it); validate our source and retarget.
      final content = tempExists
          ? await _validateTempForMerging(task, paths)
          : await _validateInspectSourceForMerging(task, paths, inspectAbs);
      if (!content.needsFinalInspection) {
        final duplicateTrackId = await _findDuplicate(task, paths);
        if (duplicateTrackId != null) {
          return _markDuplicateAndDropTemp(
            task,
            paths,
            duplicateTrackId,
            deleteOtherPath: null,
          );
        }
      }
      return _moveAndIngestFromTemp(
        task,
        paths,
        content,
        sourceAbs: sourceAbs!,
        sourceIsTemp: tempExists,
        forceNewTarget: true,
      );
    }

    if (!hasSource) {
      await _markTaskFailedOnly(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Temporary upload data is missing.',
      );
      throw _ioError('Temporary upload data is missing.');
    }
    final content = tempExists
        ? await _validateTempForMerging(task, paths)
        : await _validateInspectSourceForMerging(task, paths, inspectAbs);
    if (!content.needsFinalInspection) {
      final duplicateTrackId = await _findDuplicate(task, paths);
      if (duplicateTrackId != null) {
        return _markDuplicateAndDropTemp(
          task,
          paths,
          duplicateTrackId,
          deleteOtherPath: null,
        );
      }
    }
    return _moveAndIngestFromTemp(
      task,
      paths,
      content,
      sourceAbs: sourceAbs!,
      sourceIsTemp: tempExists,
      forceNewTarget: false,
    );
  }

  /// Validates a file that was already renamed from `.part` to our
  /// `<taskId>.<ext>` inspection name inside the incoming directory (crash
  /// after the pre-inspection rename). It has the final extension, so the
  /// platform probe can check content and extension match.
  Future<_ContentCheck> _validateInspectSourceForMerging(
    UploadTask task,
    _TaskPaths paths,
    String inspectAbs,
  ) async {
    final FileStat stat;
    try {
      stat = await File(inspectAbs).stat();
    } on FileSystemException {
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Could not read the temporary upload file.',
      );
      throw _ioError('Could not read the temporary upload file.');
    }
    if (stat.type != FileSystemEntityType.file || stat.size != task.sizeBytes) {
      await _failAndCleanFile(
        task,
        inspectAbs,
        ApiErrorCodes.uploadChecksumMismatch,
        'Upload size does not match the declared size.',
      );
      throw _checksumMismatch;
    }
    String? hash;
    try {
      hash = await _hashFile(inspectAbs);
    } on UploadServiceException catch (error) {
      await _recordErrorBestEffort(task.id, error.code, error.message);
      rethrow;
    }
    if (hash == null || hash != task.sha256) {
      await _failAndCleanFile(
        task,
        inspectAbs,
        ApiErrorCodes.uploadChecksumMismatch,
        'Upload checksum does not match.',
      );
      throw _checksumMismatch;
    }
    final AudioUploadInspection inspection;
    try {
      inspection = await _platform.inspectUpload(inspectAbs);
    } on UploadPlatformException catch (error) {
      if (error.error == UploadPlatformError.notFound) {
        await _failAndCleanFile(
          task,
          inspectAbs,
          ApiErrorCodes.uploadChecksumMismatch,
          'Upload data is missing.',
        );
        throw _checksumMismatch;
      }
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Could not inspect the uploaded file.',
      );
      throw _ioError('Could not inspect the uploaded file.');
    } catch (_) {
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Could not inspect the uploaded file.',
      );
      throw _ioError('Could not inspect the uploaded file.');
    }
    if (!inspection.accepted) {
      await _failAndCleanFile(
        task,
        inspectAbs,
        ApiErrorCodes.uploadUnsupportedMedia,
        'The uploaded file is not a supported audio file.',
      );
      throw _unsupportedMedia;
    }
    try {
      final metadata = await _metadataReader(inspectAbs, includeCover: true);
      return _ContentCheck(metadata: metadata, needsFinalInspection: false);
    } catch (_) {
      await _failAndCleanFile(
        task,
        inspectAbs,
        ApiErrorCodes.uploadUnsupportedMedia,
        'Audio metadata could not be read.',
      );
      throw _unsupportedMedia;
    }
  }

  Future<_ContentCheck> _validateTempForMerging(
    UploadTask task,
    _TaskPaths paths,
  ) async {
    final FileStat stat;
    try {
      stat = await File(paths.tempAbs).stat();
    } on FileSystemException {
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Could not read the temporary upload file.',
      );
      throw _ioError('Could not read the temporary upload file.');
    }
    if (stat.type != FileSystemEntityType.file || stat.size != task.sizeBytes) {
      await _failAndCleanTemp(
        task,
        paths,
        ApiErrorCodes.uploadChecksumMismatch,
        'Upload size does not match the declared size.',
      );
      throw _checksumMismatch;
    }
    String? hash;
    try {
      hash = await _hashFile(paths.tempAbs);
    } on UploadServiceException catch (error) {
      await _recordErrorBestEffort(task.id, error.code, error.message);
      rethrow;
    }
    if (hash == null || hash != task.sha256) {
      await _failAndCleanTemp(
        task,
        paths,
        ApiErrorCodes.uploadChecksumMismatch,
        'Upload checksum does not match.',
      );
      throw _checksumMismatch;
    }
    final AudioUploadInspection inspection;
    try {
      inspection = await _platform.inspectUpload(paths.tempAbs);
    } on UploadPlatformException catch (error) {
      if (error.error == UploadPlatformError.notFound) {
        await _failAndCleanTemp(
          task,
          paths,
          ApiErrorCodes.uploadChecksumMismatch,
          'Upload data is missing.',
        );
        throw _checksumMismatch;
      }
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Could not inspect the uploaded file.',
      );
      throw _ioError('Could not inspect the uploaded file.');
    } catch (_) {
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Could not inspect the uploaded file.',
      );
      throw _ioError('Could not inspect the uploaded file.');
    }
    final AudioMetadata metadata;
    try {
      metadata = await _metadataReader(paths.tempAbs, includeCover: true);
    } catch (_) {
      await _failAndCleanTemp(
        task,
        paths,
        ApiErrorCodes.uploadUnsupportedMedia,
        'Audio metadata could not be read.',
      );
      throw _unsupportedMedia;
    }
    return _ContentCheck(
      metadata: metadata,
      needsFinalInspection: !inspection.accepted,
    );
  }

  Future<bool> _fileMatches(UploadTask task, String path) async {
    final FileStat stat;
    try {
      stat = await File(path).stat();
    } on FileSystemException {
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Could not read the target upload file.',
      );
      throw _ioError('Could not read the target upload file.');
    }
    if (stat.type != FileSystemEntityType.file || stat.size != task.sizeBytes) {
      return false;
    }
    try {
      final hash = await _hashFile(path);
      return hash != null && hash == task.sha256;
    } on UploadServiceException catch (error) {
      await _recordErrorBestEffort(task.id, error.code, error.message);
      rethrow;
    }
  }

  /// Target already exists with matching content and our temporary file is
  /// gone (the rename succeeded before a crash). Complete/duplicate/ingest it
  /// without renaming again.
  Future<UploadCompleteResult> _completeFromExistingTarget(
    UploadTask task,
    _TaskPaths paths,
    String targetRel,
    String targetAbs,
  ) async {
    final LibraryTrack? existing;
    try {
      existing = await _store.findTrackByFilePath(targetAbs);
    } catch (_) {
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Could not look up the target track.',
      );
      throw _ioError('Could not look up the target track.');
    }
    if (existing != null) {
      try {
        await _store.completeUploadTask(
          task.id,
          resultTrackId: existing.id,
          now: _nowUtc(),
        );
      } on UploadException {
        final current = await _safeGetTask(task.id);
        if (current != null &&
            current.state == UploadTaskState.completed &&
            current.resultTrackId == existing.id) {
          // Idempotent outcome.
        } else {
          await _recordErrorBestEffort(
            task.id,
            ApiErrorCodes.uploadIoError,
            'Could not complete the upload task.',
          );
          throw _ioError('Could not complete the upload task.');
        }
      } catch (_) {
        await _recordErrorBestEffort(
          task.id,
          ApiErrorCodes.uploadIoError,
          'Could not complete the upload task.',
        );
        throw _ioError('Could not complete the upload task.');
      }
      return UploadCompleteResult(
        status: 'completed',
        taskId: task.id,
        trackId: existing.id,
        fileName: task.fileName,
        finalName: p.posix.basename(targetRel),
      );
    }

    final duplicateTrackId = await _findDuplicate(task, paths);
    if (duplicateTrackId != null) {
      return _markDuplicateAndDropTemp(
        task,
        paths,
        duplicateTrackId,
        deleteOtherPath: targetAbs,
      );
    }

    final AudioUploadInspection inspection;
    try {
      inspection = await _platform.inspectUpload(targetAbs);
    } on UploadPlatformException catch (error) {
      if (error.error == UploadPlatformError.notFound) {
        await _markTaskFailedOnly(
          task.id,
          ApiErrorCodes.uploadIoError,
          'The target upload file disappeared.',
        );
        throw _ioError('The target upload file disappeared.');
      }
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Could not inspect the uploaded file.',
      );
      throw _ioError('Could not inspect the uploaded file.');
    } catch (_) {
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Could not inspect the uploaded file.',
      );
      throw _ioError('Could not inspect the uploaded file.');
    }
    if (!inspection.accepted) {
      await _failAndCleanFile(
        task,
        targetAbs,
        ApiErrorCodes.uploadUnsupportedMedia,
        'The uploaded file is not a supported audio file.',
      );
      throw _unsupportedMedia;
    }
    final AudioMetadata metadata;
    try {
      metadata = await _metadataReader(targetAbs, includeCover: true);
    } catch (_) {
      await _failAndCleanFile(
        task,
        targetAbs,
        ApiErrorCodes.uploadUnsupportedMedia,
        'Audio metadata could not be read.',
      );
      throw _unsupportedMedia;
    }
    return _ingestFinal(
      task,
      targetRelPath: targetRel,
      targetAbs: targetAbs,
      metadata: metadata,
    );
  }

  Future<UploadCompleteResult> _markDuplicateAndDropTemp(
    UploadTask task,
    _TaskPaths paths,
    String duplicateTrackId, {
    required String? deleteOtherPath,
  }) async {
    try {
      await _store.setUploadTaskDuplicate(
        task.id,
        duplicateOfTrackId: duplicateTrackId,
        now: _nowUtc(),
      );
    } on UploadException catch (error) {
      throw _mapStoreError(error);
    } catch (_) {
      throw _ioError('Could not record the duplicate upload.');
    }
    await _deleteFileBestEffort(paths.tempAbs);
    if (deleteOtherPath != null) {
      await _deleteFileBestEffort(deleteOtherPath);
    }
    return UploadCompleteResult(
      status: 'duplicate',
      taskId: task.id,
      trackId: duplicateTrackId,
      fileName: task.fileName,
    );
  }

  Future<UploadCompleteResult> _moveAndIngestFromTemp(
    UploadTask task,
    _TaskPaths paths,
    _ContentCheck content, {
    required String sourceAbs,
    required bool sourceIsTemp,
    required bool forceNewTarget,
  }) async {
    final isReceiving = task.state == UploadTaskState.receiving;
    String targetRel;
    int currentIndex;
    if (isReceiving) {
      final selected = await _selectFreeTarget(task, paths, startIndex: 0);
      if (selected == null) {
        await _failAndCleanFile(
          task,
          sourceAbs,
          ApiErrorCodes.uploadIoError,
          'No available target file name.',
        );
        throw _ioError('No available target file name.');
      }
      targetRel = selected.relPath;
      currentIndex = selected.index;
      try {
        await _store.setUploadTaskMerging(
          task.id,
          targetRelPath: targetRel,
          now: _nowUtc(),
        );
      } on UploadException catch (error) {
        throw _mapStoreError(error);
      } catch (_) {
        throw _ioError('Could not record the upload target.');
      }
    } else if (!forceNewTarget) {
      targetRel = task.targetRelPath!;
      currentIndex = _suffixIndexForTarget(
        task.fileName,
        p.posix.basename(targetRel),
      );
    } else {
      final selected = await _selectFreeTarget(task, paths, startIndex: 0);
      if (selected == null) {
        await _failAndCleanFile(
          task,
          sourceAbs,
          ApiErrorCodes.uploadIoError,
          'No available target file name.',
        );
        throw _ioError('No available target file name.');
      }
      targetRel = selected.relPath;
      currentIndex = selected.index;
      try {
        await _store.updateUploadTaskMergingTarget(
          task.id,
          targetRelPath: targetRel,
          now: _nowUtc(),
        );
      } on UploadException catch (error) {
        throw _mapStoreError(error);
      } catch (_) {
        throw _ioError('Could not record the upload target.');
      }
    }

    // Persist the target first, then flush the source. A final-named file is
    // never created before content checks have passed.
    try {
      await _flushTempFile(sourceAbs);
    } on UploadServiceException catch (error) {
      await _recordErrorBestEffort(task.id, error.code, error.message);
      rethrow;
    }

    var currentSource = sourceAbs;
    if (content.needsFinalInspection) {
      // The temp path was rejected by the platform content probe before it
      // sniffed the bytes (the Rust probe checks the .part extension first).
      // Rename it to <taskId>.<ext> *inside the scan-excluded incoming
      // directory*, re-inspect there, and only then make it visible.
      if (!sourceIsTemp) {
        await _recordErrorBestEffort(
          task.id,
          ApiErrorCodes.uploadIoError,
          'Upload inspection state is inconsistent.',
        );
        throw _ioError('Upload inspection state is inconsistent.');
      }
      final inspectAbs = _inspectionAbsPath(task, paths);
      final MoveNoReplaceResult prep;
      try {
        prep = await _platform.moveNoReplace(paths.tempAbs, inspectAbs);
      } on UploadPlatformException catch (_) {
        await _recordErrorBestEffort(
          task.id,
          ApiErrorCodes.uploadIoError,
          'Could not prepare the upload for final inspection.',
        );
        throw _ioError('Could not prepare the upload for final inspection.');
      } catch (_) {
        await _recordErrorBestEffort(
          task.id,
          ApiErrorCodes.uploadIoError,
          'Could not prepare the upload for final inspection.',
        );
        throw _ioError('Could not prepare the upload for final inspection.');
      }
      if (prep.status != MoveNoReplaceStatus.moved) {
        await _recordErrorBestEffort(
          task.id,
          ApiErrorCodes.uploadIoError,
          'Could not prepare the upload for final inspection.',
        );
        throw _ioError('Could not prepare the upload for final inspection.');
      }
      currentSource = inspectAbs;
      final AudioUploadInspection inspection;
      try {
        inspection = await _platform.inspectUpload(inspectAbs);
      } on UploadPlatformException catch (error) {
        if (error.error == UploadPlatformError.notFound) {
          await _failAndCleanFile(
            task,
            inspectAbs,
            ApiErrorCodes.uploadChecksumMismatch,
            'Upload data is missing.',
          );
          throw _checksumMismatch;
        }
        await _recordErrorBestEffort(
          task.id,
          ApiErrorCodes.uploadIoError,
          'Could not inspect the uploaded file.',
        );
        throw _ioError('Could not inspect the uploaded file.');
      } catch (_) {
        await _recordErrorBestEffort(
          task.id,
          ApiErrorCodes.uploadIoError,
          'Could not inspect the uploaded file.',
        );
        throw _ioError('Could not inspect the uploaded file.');
      }
      if (!inspection.accepted) {
        await _failAndCleanFile(
          task,
          inspectAbs,
          ApiErrorCodes.uploadUnsupportedMedia,
          'The uploaded file is not a supported audio file.',
        );
        throw _unsupportedMedia;
      }
      final duplicateTrackId = await _findDuplicate(task, paths);
      if (duplicateTrackId != null) {
        return await _markDuplicateAndDropTemp(
          task,
          paths,
          duplicateTrackId,
          deleteOtherPath: inspectAbs,
        );
      }
    }

    while (true) {
      final targetAbs = joinUploadDirPath(
        paths.destination.canonicalRoot,
        targetRel,
      );
      final MoveNoReplaceResult result;
      try {
        result = await _platform.moveNoReplace(currentSource, targetAbs);
      } on UploadPlatformException catch (_) {
        await _recordErrorBestEffort(
          task.id,
          ApiErrorCodes.uploadIoError,
          'Rename failed.',
        );
        throw _ioError('Rename failed.');
      } catch (_) {
        await _recordErrorBestEffort(
          task.id,
          ApiErrorCodes.uploadIoError,
          'Rename failed.',
        );
        throw _ioError('Rename failed.');
      }
      switch (result.status) {
        case MoveNoReplaceStatus.moved:
          final FileStat stat;
          try {
            stat = await File(targetAbs).stat();
          } on FileSystemException {
            await _recordErrorBestEffort(
              task.id,
              ApiErrorCodes.uploadIoError,
              'Could not inspect the saved file.',
            );
            throw _ioError('Could not inspect the saved file.');
          }
          if (stat.type != FileSystemEntityType.file ||
              stat.size != task.sizeBytes) {
            await _recordErrorBestEffort(
              task.id,
              ApiErrorCodes.uploadIoError,
              'Saved file size does not match.',
            );
            throw _ioError('Saved file size does not match.');
          }
          return _ingestFinal(
            task,
            targetRelPath: targetRel,
            targetAbs: targetAbs,
            metadata: content.metadata,
            stat: stat,
          );
        case MoveNoReplaceStatus.alreadyExists:
          final next = await _selectFreeTarget(
            task,
            paths,
            startIndex: currentIndex + 1,
          );
          if (next == null) {
            await _failAndCleanFile(
              task,
              currentSource,
              ApiErrorCodes.uploadIoError,
              'No available target file name.',
            );
            throw _ioError('No available target file name.');
          }
          try {
            await _store.updateUploadTaskMergingTarget(
              task.id,
              targetRelPath: next.relPath,
              now: _nowUtc(),
            );
          } on UploadException catch (error) {
            throw _mapStoreError(error);
          } catch (_) {
            throw _ioError('Could not record the upload target.');
          }
          targetRel = next.relPath;
          currentIndex = next.index;
          continue;
        case MoveNoReplaceStatus.crossVolume:
          await _markTaskFailedOnly(
            task.id,
            ApiErrorCodes.uploadIoError,
            'Cross-volume rename is not supported.',
          );
          await _deleteFileBestEffort(currentSource);
          throw _ioError('Cross-volume rename is not supported.');
        case MoveNoReplaceStatus.denied:
        case MoveNoReplaceStatus.failed:
          await _recordErrorBestEffort(
            task.id,
            ApiErrorCodes.uploadIoError,
            'Rename failed.',
          );
          throw _ioError('Rename failed.');
      }
    }
  }

  Future<UploadCompleteResult> _ingestFinal(
    UploadTask task, {
    required String targetRelPath,
    required String targetAbs,
    required AudioMetadata metadata,
    FileStat? stat,
  }) async {
    try {
      final finalStat = stat ?? await File(targetAbs).stat();
      if (finalStat.type != FileSystemEntityType.file) {
        throw _ioError('Saved file is unavailable.');
      }
      FileIdentity? identity;
      try {
        identity = await _platform.fileIdentity(targetAbs);
      } catch (_) {
        identity = null;
      }
      if (identity != null && !identity.isWellFormed) identity = null;
      final hook = _hooks.beforeIngest;
      if (hook != null) await hook(task);
      final result = await _store.ingestUploadedFile(
        rootId: task.destinationRootId,
        relativePath: targetRelPath,
        metadata: metadata,
        contentSha256: task.sha256,
        fileSize: finalStat.size,
        fileMtimeNs: finalStat.modified.microsecondsSinceEpoch * 1000,
        identity: identity,
        uploadTaskId: task.id,
        now: _nowUtc(),
      );
      return UploadCompleteResult(
        status: 'completed',
        taskId: task.id,
        trackId: result.track.id,
        fileName: task.fileName,
        finalName: p.posix.basename(targetRelPath),
      );
    } on UploadServiceException {
      rethrow;
    } on LibraryException catch (error) {
      if (error.code == LibraryErrorCode.rootNotFound) {
        await _recordErrorBestEffort(
          task.id,
          ApiErrorCodes.uploadDirUnavailable,
          'Upload destination is unavailable.',
        );
        throw _dirUnavailable;
      }
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Upload ingestion failed.',
      );
      throw _ioError('Upload ingestion failed.');
    } on UploadException catch (error) {
      final current = await _safeGetTask(task.id);
      if (current != null &&
          current.state == UploadTaskState.completed &&
          current.resultTrackId != null) {
        return UploadCompleteResult(
          status: 'completed',
          taskId: task.id,
          trackId: current.resultTrackId!,
          fileName: task.fileName,
          finalName: p.posix.basename(targetRelPath),
        );
      }
      if (error.code == UploadErrorCode.uploadTaskNotFound) throw _notFound;
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Upload ingestion failed.',
      );
      throw _ioError('Upload ingestion failed.');
    } catch (_) {
      // DB/hook failure after rename: keep merging + final file for retry.
      await _recordErrorBestEffort(
        task.id,
        ApiErrorCodes.uploadIoError,
        'Upload ingestion failed.',
      );
      throw _ioError('Upload ingestion failed.');
    }
  }

  // -------------------------------------------------------------------------
  // Target naming / move helpers
  // -------------------------------------------------------------------------

  String _dirLockKey(String rootId, String relDir) =>
      '$rootId\u0000${relDir.toLowerCase()}';

  /// Scan-excluded path used to re-inspect the temp bytes once they carry the
  /// final extension: `<incoming>/<taskId>.<ext>`. Never a library-visible
  /// name; only created after the task is persisted as merging.
  String _inspectionAbsPath(UploadTask task, _TaskPaths paths) {
    final extension = _extensionOf(task.fileName);
    if (extension == null) throw _dirUnavailable;
    return joinUploadDirPath(paths.incomingAbs, '${task.id}.$extension');
  }

  Future<_TargetCandidate?> _selectFreeTarget(
    UploadTask task,
    _TaskPaths paths, {
    required int startIndex,
  }) async {
    final dot = task.fileName.lastIndexOf('.');
    if (dot < 0) return null;
    final stem = task.fileName.substring(0, dot);
    final extension = task.fileName.substring(dot + 1);
    for (var index = startIndex; index <= uploadMaxSuffixAttempts; index++) {
      final name = index == 0 ? task.fileName : '$stem ($index).$extension';
      if (name.length > maxUploadFileNameLength) return null;
      if (!isSafeUploadDisplayFileName(name)) return null;
      final targetRel = paths.destination.relDir.isEmpty
          ? name
          : '${paths.destination.relDir}/$name';
      if (!isSafeUploadTargetRelPath(targetRel)) return null;
      final targetAbs = joinUploadDirPath(paths.destination.canonicalDir, name);
      if (targetAbs.length > uploadMaxFinalPathLength) return null;
      final type = await _entityType(targetAbs);
      if (type == FileSystemEntityType.notFound) {
        return _TargetCandidate(
          index: index,
          relPath: targetRel,
          absPath: targetAbs,
        );
      }
    }
    return null;
  }

  int _suffixIndexForTarget(String fileName, String leaf) {
    if (leaf == fileName) return 0;
    final dot = fileName.lastIndexOf('.');
    if (dot < 0) return 0;
    final stem = fileName.substring(0, dot);
    final extension = fileName.substring(dot + 1);
    final prefix = '$stem (';
    final suffix = ').$extension';
    if (!leaf.startsWith(prefix) || !leaf.endsWith(suffix)) return 0;
    final digits = leaf.substring(prefix.length, leaf.length - suffix.length);
    if (!RegExp(r'^[0-9]{1,2}$').hasMatch(digits)) return 0;
    final index = int.parse(digits);
    return index >= 1 && index <= uploadMaxSuffixAttempts ? index : 0;
  }

  Future<void> _flushTempFile(String path) async {
    RandomAccessFile? raf;
    try {
      raf = await File(path).open(mode: FileMode.append);
      await raf.flush();
    } on FileSystemException {
      throw _ioError('Could not flush the temporary upload file.');
    } finally {
      if (raf != null) {
        try {
          await raf.close();
        } catch (_) {}
      }
    }
  }

  // -------------------------------------------------------------------------
  // Dedup
  // -------------------------------------------------------------------------

  Future<String?> _findDuplicate(UploadTask task, _TaskPaths paths) async {
    try {
      final known = await _store.findPresentTrackByContentHash(
        sizeBytes: task.sizeBytes,
        sha256: task.sha256,
      );
      if (known != null) return known.id;
    } on UploadException catch (error) {
      throw _mapStoreError(error);
    } catch (_) {
      throw _ioError('Could not look up duplicate uploads.');
    }

    final List<TrackContentCandidate> candidates;
    try {
      candidates = await _store.listContentCandidatesBySize(task.sizeBytes);
    } catch (_) {
      throw _ioError('Could not look up duplicate uploads.');
    }
    final rootCache = <String, LibraryRoot?>{};
    for (final candidate in candidates) {
      final stored = candidate.contentSha256;
      if (stored != null) {
        if (normalizeUploadSha256(stored) == task.sha256) {
          return candidate.trackId;
        }
        continue;
      }
      if (!isSafeUploadRelativeDir(candidate.relativePath, allowEmpty: false) ||
          isExcludedUploadMediaPath(candidate.relativePath)) {
        _log('upload: skipped dedup candidate with unsafe path');
        continue;
      }
      if (!rootCache.containsKey(candidate.rootId)) {
        try {
          rootCache[candidate.rootId] = await _store.getRoot(candidate.rootId);
        } catch (_) {
          rootCache[candidate.rootId] = null;
        }
      }
      final root = rootCache[candidate.rootId];
      if (root == null || !isWindowsAbsolutePath(root.path)) {
        _log('upload: skipped dedup candidate with unavailable root');
        continue;
      }
      final absolute = joinUploadDirPath(root.path, candidate.relativePath);
      if (!isUploadDirPathWithinOrEqual(root.path, absolute)) {
        _log('upload: skipped dedup candidate outside its root');
        continue;
      }
      final type = await _entityType(absolute);
      if (type != FileSystemEntityType.file) {
        _log('upload: skipped unavailable dedup candidate');
        continue;
      }
      String? hash;
      try {
        hash = await _hashFile(absolute);
      } on UploadServiceException {
        _log('upload: skipped unreadable dedup candidate');
        continue;
      }
      if (hash == null) {
        _log('upload: skipped missing dedup candidate');
        continue;
      }
      try {
        await _store.setTrackContentSha256(candidate.trackId, hash);
      } catch (_) {
        _log('upload: could not backfill a dedup candidate hash');
      }
      if (hash == task.sha256) return candidate.trackId;
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // Failure helpers
  // -------------------------------------------------------------------------

  Future<void> _failAndCleanTemp(
    UploadTask task,
    _TaskPaths paths,
    String code,
    String message,
  ) async {
    await _markTaskFailedOnly(task.id, code, message);
    await _deleteFileBestEffort(paths.tempAbs);
  }

  Future<void> _failAndCleanFile(
    UploadTask task,
    String path,
    String code,
    String message,
  ) async {
    await _markTaskFailedOnly(task.id, code, message);
    await _deleteFileBestEffort(path);
  }

  Future<void> _markTaskFailedOnly(
    String taskId,
    String code,
    String message,
  ) async {
    try {
      await _store.setUploadTaskFailed(
        taskId,
        errorCode: code,
        errorMessage: message,
        now: _nowUtc(),
      );
    } on UploadException catch (error) {
      final current = await _safeGetTask(taskId);
      if (current != null && current.state == UploadTaskState.failed) return;
      throw _mapStoreError(error);
    } catch (_) {
      throw _ioError('Could not update the upload task.');
    }
  }

  Future<void> _deleteFileBestEffort(String path) async {
    try {
      final type = await _entityType(path);
      if (type == FileSystemEntityType.file) {
        await File(path).delete();
      }
    } catch (_) {
      // Orphan cleanup is best-effort; never fail the terminal transition.
    }
  }

  Future<void> _recordErrorBestEffort(
    String taskId,
    String code,
    String message,
  ) async {
    try {
      final current = await _store.getUploadTask(taskId);
      if (current == null || current.state.isTerminal) return;
      await _store.setUploadTaskError(
        taskId,
        errorCode: code,
        errorMessage: message,
        now: _nowUtc(),
      );
    } catch (_) {
      // Recording a retryable error must not mask the primary failure.
    }
  }

  // -------------------------------------------------------------------------
  // Recovery / cleanup internals
  // -------------------------------------------------------------------------

  Future<void> _expireDueTasksAndParts() async {
    final summary = UploadCleanupSummary();
    await _expireAndPurgeInto(summary);
  }

  Future<void> _expireAndPurgeInto(UploadCleanupSummary summary) async {
    final UploadTaskCleanupResult result;
    try {
      result = await _store.expireAndPurgeUploadTasks(now: _nowUtc());
    } catch (_) {
      summary.addIssue(
        'expire',
        ApiErrorCodes.uploadIoError,
        'Could not expire upload tasks.',
      );
      return;
    }
    summary.expiredReceiving += result.expiredReceiving.length;
    summary.deletedTerminalTasks += result.deletedTerminal.length;
    for (final task in result.expiredReceiving) {
      await _deleteTaskTempInto(summary, task, 'expire');
    }
    for (final task in result.deletedTerminal) {
      await _deleteTaskTempInto(summary, task, 'purge');
    }
  }

  Future<void> _recoverOpenTasks(UploadCleanupSummary summary) async {
    final List<UploadTask> tasks;
    try {
      tasks = await _store.listUploadTasks();
    } catch (_) {
      summary.addIssue(
        'recover',
        ApiErrorCodes.uploadIoError,
        'Could not list upload tasks for recovery.',
      );
      return;
    }
    for (final listed in tasks) {
      if (listed.state != UploadTaskState.receiving &&
          listed.state != UploadTaskState.merging) {
        continue;
      }
      await _taskLocks.run(listed.id, () async {
        final task = await _safeGetTask(listed.id);
        if (task == null) return;
        if (task.state == UploadTaskState.receiving && _isExpired(task)) {
          await _expireAndPurgeInto(summary);
          return;
        }
        if (task.state == UploadTaskState.receiving) {
          try {
            await _recoverReceivingLocked(task);
            summary.recoveredReceiving += 1;
          } on UploadServiceException catch (error) {
            final current = await _safeGetTask(task.id);
            if (current != null && current.state == UploadTaskState.failed) {
              summary.failedTasks += 1;
            } else {
              summary.skippedTasks += 1;
            }
            summary.addIssue(
              'recover',
              error.code,
              error.message,
              taskId: task.id,
            );
          } catch (_) {
            summary.skippedTasks += 1;
            summary.addIssue(
              'recover',
              ApiErrorCodes.uploadIoError,
              'Receiving upload recovery failed.',
              taskId: task.id,
            );
          }
          await _markRecoveredInto(summary, task.id);
          return;
        }
        // merging
        try {
          await _dirLocks.run(
            _dirLockKey(task.destinationRootId, task.destinationRelDir),
            () async {
              final current = await _safeGetTask(task.id);
              if (current == null || current.state != UploadTaskState.merging) {
                return;
              }
              try {
                await _convergeMergingLocked(current);
                summary.recoveredMerging += 1;
              } on UploadServiceException catch (error) {
                final after = await _safeGetTask(task.id);
                if (after != null && after.state == UploadTaskState.failed) {
                  summary.failedTasks += 1;
                } else {
                  summary.skippedTasks += 1;
                }
                summary.addIssue(
                  'recover',
                  error.code,
                  error.message,
                  taskId: task.id,
                );
              } catch (_) {
                summary.skippedTasks += 1;
                summary.addIssue(
                  'recover',
                  ApiErrorCodes.uploadIoError,
                  'Merging upload recovery failed.',
                  taskId: task.id,
                );
              }
            },
          );
        } catch (_) {
          summary.skippedTasks += 1;
          summary.addIssue(
            'recover',
            ApiErrorCodes.uploadIoError,
            'Upload recovery failed.',
            taskId: task.id,
          );
        }
        await _markRecoveredInto(summary, task.id);
      });
    }
  }

  Future<void> _recoverReceivingLocked(UploadTask task) async {
    final paths = await _resolveTaskPaths(task, requireTarget: false);
    final incomingExists = await _requireIncomingSafe(
      paths,
      allowMissing: true,
    );
    FileSystemEntityType type = FileSystemEntityType.notFound;
    if (incomingExists) {
      type = await _entityType(paths.tempAbs);
    }
    if (type == FileSystemEntityType.link ||
        type == FileSystemEntityType.directory) {
      throw _dirUnavailable;
    }
    if (type == FileSystemEntityType.file) {
      final FileStat stat;
      try {
        stat = await File(paths.tempAbs).stat();
      } on FileSystemException {
        throw _ioError('Could not read the temporary upload file.');
      }
      final length = stat.size;
      final dbOffset = task.offsetBytes;
      if (length > dbOffset) {
        RandomAccessFile? raf;
        try {
          raf = await File(paths.tempAbs).open(mode: FileMode.append);
          await raf.truncate(dbOffset);
          await raf.flush();
        } on FileSystemException {
          throw _ioError('Could not truncate the temporary upload file.');
        } finally {
          if (raf != null) {
            try {
              await raf.close();
            } catch (_) {}
          }
        }
      } else if (length < dbOffset) {
        try {
          await _store.repairUploadTaskOffset(
            task.id,
            offsetBytes: length,
            now: _nowUtc(),
            expiresAt: task.expiresAt,
          );
        } on UploadException catch (error) {
          throw _mapStoreError(error);
        }
      }
      return;
    }
    if (task.offsetBytes > 0) {
      try {
        await _store.repairUploadTaskOffset(
          task.id,
          offsetBytes: 0,
          now: _nowUtc(),
          expiresAt: task.expiresAt,
        );
      } on UploadException catch (error) {
        throw _mapStoreError(error);
      }
    }
  }

  Future<void> _markRecoveredInto(
    UploadCleanupSummary summary,
    String taskId,
  ) async {
    try {
      final current = await _safeGetTask(taskId);
      if (current == null || current.recovered != 0) return;
      await _store.markUploadTaskRecovered(taskId, now: _nowUtc());
    } catch (_) {
      summary.addIssue(
        'recover',
        ApiErrorCodes.uploadIoError,
        'Could not mark the upload task as recovered.',
        taskId: taskId,
      );
    }
  }

  Future<void> _cleanupTerminalTempAndOrphans(
    UploadCleanupSummary summary,
  ) async {
    final List<UploadTask> tasks;
    try {
      tasks = await _store.listUploadTasks();
    } catch (_) {
      summary.addIssue(
        'cleanup',
        ApiErrorCodes.uploadIoError,
        'Could not list upload tasks for cleanup.',
      );
      return;
    }
    final activeTaskIds = <String>{};
    final incomingDirs = <String, _IncomingDirCandidate>{};
    for (final task in tasks) {
      if (task.state == UploadTaskState.receiving ||
          task.state == UploadTaskState.merging) {
        activeTaskIds.add(task.id);
      } else {
        await _deleteTaskTempInto(summary, task, 'cleanup-terminal');
      }
      if (isValidUploadTaskId(task.id) &&
          isSafeUploadRelativeDir(task.destinationRelDir)) {
        final dir = _IncomingDirCandidate(
          rootId: task.destinationRootId,
          relDir: task.destinationRelDir,
        );
        incomingDirs['${task.destinationRootId}\u0000${task.destinationRelDir.toLowerCase()}'] =
            dir;
      }
    }
    try {
      final roots = await _store.listRoots();
      for (final root in roots) {
        incomingDirs['${root.id}\u0000'] = _IncomingDirCandidate(
          rootId: root.id,
          relDir: '',
        );
      }
      final settings = await _store.getUploadSettings();
      if (settings != null && isSafeUploadRelativeDir(settings.relDir)) {
        incomingDirs['${settings.rootId}\u0000${settings.relDir.toLowerCase()}'] =
            _IncomingDirCandidate(
              rootId: settings.rootId,
              relDir: settings.relDir,
            );
      }
    } catch (_) {
      summary.addIssue(
        'cleanup',
        ApiErrorCodes.uploadIoError,
        'Could not enumerate upload directories.',
      );
    }

    final cutoff = _nowUtc().subtract(uploadReceivingTtl);
    for (final candidate in incomingDirs.values) {
      await _purgeOrphanPartsInIncoming(
        summary,
        candidate,
        activeTaskIds,
        cutoff,
      );
    }
  }

  Future<void> _deleteTaskTempInto(
    UploadCleanupSummary summary,
    UploadTask task,
    String operation,
  ) async {
    try {
      final paths = await _resolveTaskPaths(task, requireTarget: false);
      final incomingExists = await _requireIncomingSafe(
        paths,
        allowMissing: true,
      );
      if (!incomingExists) return;
      final candidates = <String>[
        paths.tempAbs,
        _inspectionAbsPath(task, paths),
      ];
      for (final candidate in candidates) {
        final type = await _entityType(candidate);
        if (type == FileSystemEntityType.notFound) continue;
        if (type != FileSystemEntityType.file) {
          summary.addIssue(
            operation,
            ApiErrorCodes.uploadDirUnavailable,
            'Temporary upload path is not a regular file.',
            taskId: task.id,
          );
          continue;
        }
        try {
          await File(candidate).delete();
          summary.deletedTempFiles += 1;
        } on FileSystemException {
          summary.addIssue(
            operation,
            ApiErrorCodes.uploadIoError,
            'Could not delete the temporary upload file.',
            taskId: task.id,
          );
        }
      }
    } on UploadServiceException catch (error) {
      summary.addIssue(operation, error.code, error.message, taskId: task.id);
    } on FileSystemException {
      summary.addIssue(
        operation,
        ApiErrorCodes.uploadIoError,
        'Could not delete the temporary upload file.',
        taskId: task.id,
      );
    }
  }

  Future<void> _purgeOrphanPartsInIncoming(
    UploadCleanupSummary summary,
    _IncomingDirCandidate candidate,
    Set<String> activeTaskIds,
    DateTime cutoff,
  ) async {
    final _ResolvedDestination destination;
    try {
      destination = await _resolveDestination(
        rootId: candidate.rootId,
        relDir: candidate.relDir,
      );
    } on UploadServiceException catch (error) {
      summary.addIssue('cleanup-orphans', error.code, error.message);
      return;
    }
    final incomingPath = joinUploadDirPath(
      destination.canonicalDir,
      uploadIncomingDirName,
    );
    try {
      final probe = await _platform.probeDirectory(incomingPath);
      if (probe.isReparsePoint ||
          uploadDirPathKey(normalizeUploadDirPath(probe.canonicalPath)) !=
              uploadDirPathKey(incomingPath)) {
        summary.addIssue(
          'cleanup-orphans',
          ApiErrorCodes.uploadDirUnavailable,
          'Upload incoming directory is not safe.',
        );
        return;
      }
    } on UploadPlatformException catch (error) {
      if (error.error == UploadPlatformError.notFound) return;
      summary.addIssue(
        'cleanup-orphans',
        ApiErrorCodes.uploadDirUnavailable,
        'Upload incoming directory is unavailable.',
      );
      return;
    } catch (_) {
      summary.addIssue(
        'cleanup-orphans',
        ApiErrorCodes.uploadDirUnavailable,
        'Upload incoming directory is unavailable.',
      );
      return;
    }
    try {
      await for (final entity in Directory(
        incomingPath,
      ).list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        final match =
            _partNamePattern.firstMatch(name) ??
            _inspectionNamePattern.firstMatch(name);
        if (match == null) continue;
        final taskId = match.group(1)!;
        if (activeTaskIds.contains(taskId)) continue;
        final FileStat stat;
        try {
          stat = await entity.stat();
        } on FileSystemException {
          summary.addIssue(
            'cleanup-orphans',
            ApiErrorCodes.uploadIoError,
            'Could not inspect an orphan upload part.',
          );
          continue;
        }
        if (stat.type != FileSystemEntityType.file) continue;
        if (!stat.modified.isBefore(cutoff)) continue;
        try {
          await entity.delete();
          summary.deletedOrphanParts += 1;
        } on FileSystemException {
          summary.addIssue(
            'cleanup-orphans',
            ApiErrorCodes.uploadIoError,
            'Could not delete an orphan upload part.',
          );
        }
      }
    } on FileSystemException {
      summary.addIssue(
        'cleanup-orphans',
        ApiErrorCodes.uploadIoError,
        'Could not scan the upload incoming directory.',
      );
    }
  }

  // -------------------------------------------------------------------------
  // Path / platform helpers
  // -------------------------------------------------------------------------

  /// Resolves the task's root and destination directory, validating every
  /// segment is a normal directory (no reparse points, canonical path equals
  /// the expected path) and that the temporary/target paths stay inside.
  Future<_ResolvedDestination> _resolveDestination({
    required String rootId,
    required String relDir,
  }) async {
    if (!isSafeUploadRelativeDir(relDir)) throw _dirUnavailable;
    final root = await _store.getRoot(rootId);
    if (root == null || !isWindowsAbsolutePath(root.path)) {
      throw _dirUnavailable;
    }
    final DirProbe rootProbe;
    try {
      rootProbe = await _platform.probeDirectory(root.path);
    } on UploadPlatformException {
      throw _dirUnavailable;
    } catch (_) {
      throw _dirUnavailable;
    }
    if (rootProbe.isReparsePoint) throw _dirUnavailable;
    final canonicalRoot = normalizeUploadDirPath(rootProbe.canonicalPath);
    if (canonicalRoot.isEmpty || !isWindowsAbsolutePath(canonicalRoot)) {
      throw _dirUnavailable;
    }
    var current = canonicalRoot;
    if (relDir.isNotEmpty) {
      for (final segment in relDir.split('/')) {
        final next = joinUploadDirPath(current, segment);
        final DirProbe probe;
        try {
          probe = await _platform.probeDirectory(next);
        } on UploadPlatformException {
          throw _dirUnavailable;
        } catch (_) {
          throw _dirUnavailable;
        }
        if (probe.isReparsePoint) throw _dirUnavailable;
        final canonicalNext = normalizeUploadDirPath(probe.canonicalPath);
        if (uploadDirPathKey(canonicalNext) != uploadDirPathKey(next)) {
          throw _dirUnavailable;
        }
        current = canonicalNext;
      }
    }
    return _ResolvedDestination(
      rootId: rootId,
      canonicalRoot: canonicalRoot,
      relDir: relDir,
      canonicalDir: current,
    );
  }

  Future<_TaskPaths> _requireTaskPaths(
    UploadTask task, {
    required bool requireTarget,
  }) async {
    try {
      return await _resolveTaskPaths(task, requireTarget: requireTarget);
    } on UploadServiceException catch (error) {
      await _recordErrorBestEffort(task.id, error.code, error.message);
      rethrow;
    }
  }

  Future<_TaskPaths> _resolveTaskPaths(
    UploadTask task, {
    required bool requireTarget,
  }) async {
    if (!isValidUploadTaskId(task.id)) throw _dirUnavailable;
    if (!isSafeUploadDisplayFileName(task.fileName) ||
        unorm.nfc(task.fileName) != task.fileName ||
        _extensionOf(task.fileName) == null) {
      throw _dirUnavailable;
    }
    if (task.sizeBytes < 1 ||
        task.sizeBytes > maxUploadBytes ||
        task.offsetBytes < 0 ||
        task.offsetBytes > task.sizeBytes ||
        normalizeUploadSha256(task.sha256) != task.sha256) {
      throw _dirUnavailable;
    }
    if (!isSafeUploadRelativeDir(task.destinationRelDir)) {
      throw _dirUnavailable;
    }
    final expectedTemp = buildUploadTempRelPath(
      task.destinationRelDir,
      task.id,
    );
    if (task.tempRelPath != expectedTemp) throw _dirUnavailable;

    final destination = await _resolveDestination(
      rootId: task.destinationRootId,
      relDir: task.destinationRelDir,
    );
    final tempAbs = joinUploadDirPath(
      destination.canonicalRoot,
      task.tempRelPath,
    );
    if (!isUploadDirPathWithinOrEqual(destination.canonicalRoot, tempAbs)) {
      throw _dirUnavailable;
    }
    final incomingAbs = joinUploadDirPath(
      destination.canonicalDir,
      uploadIncomingDirName,
    );
    String? targetRel;
    String? targetAbs;
    if (requireTarget) {
      targetRel = task.targetRelPath;
      if (targetRel == null || !isSafeUploadTargetRelPath(targetRel)) {
        throw _dirUnavailable;
      }
      final prefix = destination.relDir.isEmpty ? '' : '${destination.relDir}/';
      if (!targetRel.startsWith(prefix)) throw _dirUnavailable;
      final leaf = targetRel.substring(prefix.length);
      if (leaf.isEmpty ||
          leaf.contains('/') ||
          !isSafeUploadDisplayFileName(leaf) ||
          _extensionOf(leaf) == null) {
        throw _dirUnavailable;
      }
      targetAbs = joinUploadDirPath(destination.canonicalDir, leaf);
      if (!isUploadDirPathWithinOrEqual(destination.canonicalDir, targetAbs)) {
        throw _dirUnavailable;
      }
    }
    return _TaskPaths(
      task: task,
      destination: destination,
      tempAbs: tempAbs,
      incomingAbs: incomingAbs,
      targetRel: targetRel,
      targetAbs: targetAbs,
    );
  }

  Future<bool> _requireIncomingSafe(
    _TaskPaths paths, {
    required bool allowMissing,
  }) async {
    final incoming = paths.incomingAbs;
    try {
      final probe = await _platform.probeDirectory(incoming);
      if (probe.isReparsePoint) throw _dirUnavailable;
      final canonical = normalizeUploadDirPath(probe.canonicalPath);
      if (uploadDirPathKey(canonical) != uploadDirPathKey(incoming)) {
        throw _dirUnavailable;
      }
      return true;
    } on UploadPlatformException catch (error) {
      if (error.error == UploadPlatformError.notFound) {
        if (allowMissing) return false;
        throw _dirUnavailable;
      }
      throw _dirUnavailable;
    } catch (_) {
      throw _dirUnavailable;
    }
  }

  Future<void> _ensureIncomingDir(String canonicalDir) async {
    final incomingPath = joinUploadDirPath(canonicalDir, uploadIncomingDirName);
    try {
      final probe = await _platform.probeDirectory(incomingPath);
      if (probe.isReparsePoint) throw _dirUnavailable;
      final canonical = normalizeUploadDirPath(probe.canonicalPath);
      if (uploadDirPathKey(canonical) != uploadDirPathKey(incomingPath)) {
        throw _dirUnavailable;
      }
      return;
    } on UploadPlatformException catch (error) {
      if (error.error != UploadPlatformError.notFound) {
        throw _dirUnavailable;
      }
    } catch (_) {
      throw _dirUnavailable;
    }
    FileSystemException? createError;
    try {
      await Directory(incomingPath).create();
    } on FileSystemException catch (error) {
      createError = error;
    }
    try {
      final probe = await _platform.probeDirectory(incomingPath);
      if (probe.isReparsePoint) throw _dirUnavailable;
      final canonical = normalizeUploadDirPath(probe.canonicalPath);
      if (uploadDirPathKey(canonical) != uploadDirPathKey(incomingPath)) {
        throw _dirUnavailable;
      }
    } on UploadPlatformException {
      if (createError != null &&
          (createError.osError?.errorCode == 112 ||
              createError.osError?.errorCode == 39)) {
        throw _insufficientSpace;
      }
      throw _dirUnavailable;
    } catch (_) {
      if (createError != null &&
          (createError.osError?.errorCode == 112 ||
              createError.osError?.errorCode == 39)) {
        throw _insufficientSpace;
      }
      throw _dirUnavailable;
    }
  }

  Future<int> _freeBytes(String path) async {
    try {
      return await _platform.freeBytes(path);
    } on UploadPlatformException catch (error) {
      if (error.error == UploadPlatformError.notFound ||
          error.error == UploadPlatformError.notDirectory ||
          error.error == UploadPlatformError.noPermission) {
        throw _dirUnavailable;
      }
      throw _ioError('Could not check free disk space.');
    } catch (_) {
      throw _ioError('Could not check free disk space.');
    }
  }

  Future<String?> _hashFile(String path) async {
    try {
      final raw = await _platform.sha256File(path);
      final normalized = raw.toLowerCase();
      if (!isValidUploadSha256(normalized)) {
        throw _ioError('Could not verify the uploaded file.');
      }
      return normalized;
    } on UploadPlatformException catch (error) {
      if (error.error == UploadPlatformError.notFound) return null;
      throw _ioError('Could not verify the uploaded file.');
    } on UploadServiceException {
      rethrow;
    } catch (_) {
      throw _ioError('Could not verify the uploaded file.');
    }
  }

  Future<FileSystemEntityType> _entityType(String path) async {
    try {
      return await FileSystemEntity.type(path, followLinks: false);
    } on FileSystemException {
      throw _ioError('Could not inspect the upload file.');
    }
  }

  Future<UploadTask> _loadTaskForRequest(String taskId) async {
    final task = await _store.getUploadTask(taskId);
    if (task == null) throw _notFound;
    if (task.state == UploadTaskState.receiving && _isExpired(task)) {
      await _expireDueTasksAndParts();
      throw _expired;
    }
    if (task.state == UploadTaskState.expired) throw _expired;
    return task;
  }

  void _requireReceiving(UploadTask task) {
    if (task.state != UploadTaskState.receiving) throw _stateConflict;
  }

  Future<UploadTask?> _safeGetTask(String taskId) async {
    try {
      return await _store.getUploadTask(taskId);
    } catch (_) {
      return null;
    }
  }

  String? _extensionOf(String fileName) {
    final dot = fileName.lastIndexOf('.');
    if (dot < 0 || dot == fileName.length - 1) return null;
    final extension = fileName.substring(dot + 1).toLowerCase();
    return supportedUploadAudioExtensions.contains('.$extension')
        ? extension
        : null;
  }

  // -------------------------------------------------------------------------
  // Error mapping
  // -------------------------------------------------------------------------

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on UploadServiceException {
      rethrow;
    } on UploadException catch (error) {
      throw _mapStoreError(error);
    } on LibraryException catch (error) {
      if (error.code == LibraryErrorCode.rootNotFound) {
        throw _dirUnavailable;
      }
      throw _error(
        500,
        ApiErrorCodes.internalError,
        'An internal error occurred.',
      );
    } on FileSystemException {
      throw _ioError('Upload storage operation failed.');
    } catch (_) {
      throw _error(
        500,
        ApiErrorCodes.internalError,
        'An internal error occurred.',
      );
    }
  }

  UploadServiceException _mapStoreError(UploadException error) {
    switch (error.code) {
      case UploadErrorCode.uploadTaskNotFound:
        return _notFound;
      case UploadErrorCode.uploadRequestConflict:
        return _error(
          409,
          ApiErrorCodes.uploadRequestConflict,
          'requestId was already used with a different payload.',
        );
      case UploadErrorCode.uploadStateConflict:
        return _stateConflict;
      case UploadErrorCode.uploadOffsetMismatch:
        return _error(
          416,
          ApiErrorCodes.uploadOffsetMismatch,
          'Chunk offset does not match the current upload offset.',
        );
      case UploadErrorCode.uploadRootNotFound:
        return _dirUnavailable;
      case UploadErrorCode.invalidUploadTask:
        return _badRequest('Invalid upload request.');
    }
  }

  UploadServiceException get _notFound =>
      _error(404, ApiErrorCodes.uploadNotFound, 'Upload task not found.');

  UploadServiceException get _expired =>
      _error(410, ApiErrorCodes.uploadExpired, 'The upload task has expired.');

  UploadServiceException get _stateConflict => _error(
    409,
    ApiErrorCodes.uploadStateConflict,
    'The upload task is not in a valid state for this request.',
  );

  UploadServiceException get _dirUnavailable => _error(
    409,
    ApiErrorCodes.uploadDirUnavailable,
    'The upload destination is unavailable.',
  );

  UploadServiceException get _incomplete => _error(
    409,
    ApiErrorCodes.uploadIncomplete,
    'The upload has not been fully received.',
  );

  UploadServiceException get _checksumMismatch => _error(
    422,
    ApiErrorCodes.uploadChecksumMismatch,
    'The uploaded file failed size or checksum validation.',
  );

  UploadServiceException get _unsupportedMedia => _error(
    415,
    ApiErrorCodes.uploadUnsupportedMedia,
    'The uploaded file is not a supported audio file.',
  );

  UploadServiceException get _payloadTooLarge => _error(
    413,
    ApiErrorCodes.payloadTooLarge,
    'The request payload is too large.',
  );

  UploadServiceException get _insufficientSpace => _error(
    507,
    ApiErrorCodes.uploadInsufficientSpace,
    'There is not enough free space for this upload.',
  );

  UploadServiceException _offsetMismatch(UploadTask task) => _error(
    416,
    ApiErrorCodes.uploadOffsetMismatch,
    'Chunk offset does not match the current upload offset.',
    headers: <String, String>{
      'upload-offset': '${task.offsetBytes}',
      'upload-expires': formatUploadTimestamp(task.expiresAt),
    },
  );

  UploadServiceException _badRequest(String message) =>
      _error(400, ApiErrorCodes.invalidRequest, message);

  UploadServiceException _ioError(String message) =>
      _error(500, ApiErrorCodes.uploadIoError, message);

  UploadServiceException _error(
    int status,
    String code,
    String message, {
    Map<String, String> headers = const <String, String>{},
  }) => UploadServiceException(status, code, message, headers: headers);
}

final RegExp _partNamePattern = RegExp(
  r'^([0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12})\.part$',
);

final RegExp _inspectionNamePattern = RegExp(
  r'^([0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12})\.(mp3|flac|wav|ape|opus)$',
);

class _ResolvedDestination {
  const _ResolvedDestination({
    required this.rootId,
    required this.canonicalRoot,
    required this.relDir,
    required this.canonicalDir,
  });

  final String rootId;
  final String canonicalRoot;
  final String relDir;
  final String canonicalDir;
}

class _TaskPaths {
  const _TaskPaths({
    required this.task,
    required this.destination,
    required this.tempAbs,
    required this.incomingAbs,
    this.targetRel,
    this.targetAbs,
  });

  final UploadTask task;
  final _ResolvedDestination destination;
  final String tempAbs;
  final String incomingAbs;
  final String? targetRel;
  final String? targetAbs;
}

class _ContentCheck {
  const _ContentCheck({
    required this.metadata,
    required this.needsFinalInspection,
  });

  final AudioMetadata metadata;

  /// The temp path was rejected by the platform's content probe (typically
  /// because the Rust probe checks the `.part` extension). The service then
  /// re-inspects the file under its final extension before ingesting.
  final bool needsFinalInspection;
}

class _TargetCandidate {
  const _TargetCandidate({
    required this.index,
    required this.relPath,
    required this.absPath,
  });

  final int index;
  final String relPath;
  final String absPath;
}

class _IncomingDirCandidate {
  const _IncomingDirCandidate({required this.rootId, required this.relDir});

  final String rootId;
  final String relDir;
}

/// Simple async mutex keyed by string. Re-entrant use of the same key would
/// deadlock, so callers always acquire task locks before directory locks.
class _KeyedMutex {
  final Map<String, Future<void>> _tails = <String, Future<void>>{};

  Future<T> run<T>(String key, Future<T> Function() action) async {
    final previous = _tails[key] ?? Future<void>.value();
    final gate = Completer<void>();
    _tails[key] = gate.future;
    try {
      await previous;
      return await action();
    } finally {
      gate.complete();
      if (identical(_tails[key], gate.future)) {
        _tails.remove(key);
      }
    }
  }
}
