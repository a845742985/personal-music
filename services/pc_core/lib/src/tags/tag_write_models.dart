import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Editable text/tag fields in the V1 write-back whitelist (no lyrics,
/// albumArtist or discNumber).
const List<String> tagEditableFields = <String>[
  'title',
  'artist',
  'album',
  'genre',
  'year',
  'trackNumber',
];

const int tagMaxTextLength = 512;
const int tagMaxGenreLength = 255;
const int tagMaxCoverUploadBytes = 10 * 1024 * 1024;
const int tagMaxCoverOutputBytes = 5 * 1024 * 1024;
const int tagCoverMaxEdge = 4096;
const int tagCoverJpegQuality = 85;
const Duration tagCoverStageTtl = Duration(hours: 2);
const int tagMinFreeSpaceMarginBytes = 64 * 1024 * 1024;
const Duration tagTerminalJobRetention = Duration(days: 7);
const int tagMinRequestIdLength = 8;
const int tagMaxRequestIdLength = 64;

/// Stable error/diagnostic codes used by the service and exceptions. FRB
/// platform codes use the same spellings where they overlap.
abstract final class TagWriteErrorCodes {
  // Request / validation
  static const String invalidFields = 'INVALID_FIELDS';
  static const String coverInvalid = 'COVER_INVALID';
  static const String coverTooLarge = 'COVER_TOO_LARGE';
  static const String unsupportedCover = 'UNSUPPORTED_COVER';
  static const String trackNotFound = 'TRACK_NOT_FOUND';

  // Capability reasons / conflict codes (409)
  static const String requestIdConflict = 'REQUEST_ID_CONFLICT';
  static const String trackBusy = 'TRACK_BUSY';
  static const String trackChangedExternally = 'TRACK_CHANGED_EXTERNALLY';
  static const String notWritable = 'NOT_WRITABLE';
  static const String coverStageInUse = 'COVER_STAGE_IN_USE';
  static const String sharedFileReadonly = 'SHARED_FILE_READONLY';

  // Capability diagnostics
  static const String trackMissing = 'TRACK_MISSING';
  static const String unsupportedFormat = 'UNSUPPORTED_FORMAT';
  static const String formatNotWritable = 'FORMAT_NOT_WRITABLE';
  static const String encodingSuspected = 'ENCODING_SUSPECTED';
  static const String encodingUnverified = 'ENCODING_UNVERIFIED';

  // Stage (410)
  static const String coverStageExpired = 'COVER_STAGE_EXPIRED';

  // Journal-only diagnostic codes
  static const String staleVersion = 'STALE_VERSION';
  static const String writeInterrupted = 'WRITE_INTERRUPTED';
  static const String recoveryAmbiguous = 'RECOVERY_AMBIGUOUS';

  // IO / execution
  static const String accessDenied = 'ACCESS_DENIED';
  static const String fileLocked = 'FILE_LOCKED';
  static const String diskFull = 'DISK_FULL';
  static const String fsError = 'FS_ERROR';
  static const String copyFailed = 'COPY_FAILED';
  static const String tagWriteFailed = 'TAG_WRITE_FAILED';
  static const String readbackMismatch = 'READBACK_MISMATCH';
  static const String replaceFailed = 'REPLACE_FAILED';
  static const String fsyncFailed = 'FSYNC_FAILED';
  static const String crossVolume = 'CROSS_VOLUME';
  static const String backupExists = 'BACKUP_EXISTS';
  static const String alreadyExists = 'ALREADY_EXISTS';
  static const String invalidPath = 'INVALID_PATH';
  static const String journalError = 'JOURNAL_ERROR';
  static const String dbError = 'DB_ERROR';
  static const String internalError = 'INTERNAL_ERROR';
}

/// Error codes accepted by [TagWritePlatformException] (WB-B/FRB spellings).
const Set<String> tagPlatformCapabilityCodes = <String>{
  TagWriteErrorCodes.trackMissing,
  TagWriteErrorCodes.unsupportedFormat,
  TagWriteErrorCodes.formatNotWritable,
  TagWriteErrorCodes.encodingSuspected,
  TagWriteErrorCodes.encodingUnverified,
  TagWriteErrorCodes.sharedFileReadonly,
};

const Set<String> tagPlatformValidationCodes = <String>{
  TagWriteErrorCodes.invalidFields,
  TagWriteErrorCodes.coverInvalid,
  TagWriteErrorCodes.coverTooLarge,
  TagWriteErrorCodes.unsupportedCover,
};

/// Terminal job states. Non-terminal states are preparing, replacing,
/// rolling_back and finalizing.
const Set<String> tagTerminalJobStates = <String>{
  'completed',
  'rolled_back',
  'failed',
};

const Set<String> tagActiveJobStates = <String>{
  'preparing',
  'replacing',
  'rolling_back',
  'finalizing',
};

const Set<String> tagKnownJobStates = <String>{
  'preparing',
  'replacing',
  'rolling_back',
  'finalizing',
  'completed',
  'rolled_back',
  'failed',
};

/// Cover action in a write request or platform write call.
enum TagCoverAction { keep, remove, set }

String tagCoverActionWire(TagCoverAction action) => action.name;

TagCoverAction? tagCoverActionFromWire(String value) {
  for (final action in TagCoverAction.values) {
    if (action.name == value) return action;
  }
  return null;
}

/// Three-state field changes: absent key = unchanged, null value = clear,
/// non-null value = set (canonical text / decimal string).
class TagFieldChanges {
  const TagFieldChanges([this.changes = const <String, String?>{}]);

  final Map<String, String?> changes;

  bool get isEmpty => changes.isEmpty;
  List<String> get fieldNames => changes.keys.toList(growable: false);
}

/// Cover input for [TagWritePlatform.writeTemp]: keep/remove have no path,
/// set carries the already-normalized staged JPEG path.
class TagCoverWrite {
  const TagCoverWrite.keep()
    : action = TagCoverAction.keep,
      coverJpegPath = null;
  const TagCoverWrite.remove()
    : action = TagCoverAction.remove,
      coverJpegPath = null;
  const TagCoverWrite.set(String path)
    : action = TagCoverAction.set,
      coverJpegPath = path;

  final TagCoverAction action;
  final String? coverJpegPath;
}

/// Result of [TagWritePlatform.writeTemp] (after native read-back validation).
class TagWriteTempResult {
  const TagWriteTempResult({
    required this.writtenSha256,
    required this.sizeBytes,
    required this.format,
    required this.changedFields,
    required this.coverAction,
  });

  final String writtenSha256;
  final int sizeBytes;
  final String format;
  final List<String> changedFields;
  final String coverAction;
}

/// Diagnostic ReplaceFileW outcome. Never used to decide forward/rollback.
class TagReplaceOutcome {
  const TagReplaceOutcome({
    required this.succeeded,
    this.win32Code,
    this.hresult,
  });

  final bool succeeded;
  final int? win32Code;
  final String? hresult;

  @override
  String toString() =>
      'TagReplaceOutcome(succeeded: $succeeded, win32Code: $win32Code)';
}

/// Capability view for a track file (also the snapshot's capability payload).
class TagCapabilities {
  const TagCapabilities({
    required this.readable,
    required this.writable,
    required this.playable,
    required this.format,
    required this.reason,
    required this.encodingStatus,
    required this.encodingSuspiciousFrames,
    required this.coverWritable,
    required this.coverReason,
    required this.fields,
  });

  final bool readable;
  final bool writable;
  final bool playable;
  final String? format;

  /// Primary capability reason (for example ENCODING_SUSPECTED,
  /// FORMAT_NOT_WRITABLE, TRACK_MISSING), or null.
  final String? reason;

  /// clean | suspected_gbk | invalid_utf8 | unknown | unverified
  final String encodingStatus;
  final int encodingSuspiciousFrames;
  final bool coverWritable;
  final String? coverReason;
  final List<String> fields;

  bool get encodingClean => encodingStatus == 'clean';
}

/// Alias matching the design's service-side name.
typedef TagCapabilitiesView = TagCapabilities;

/// Immutable snapshot returned by editSnapshot and apply.
class TrackEditSnapshot {
  const TrackEditSnapshot({
    required this.trackId,
    required this.metadataVersion,
    required this.fields,
    required this.coverSha256,
    required this.capabilities,
  });

  final String trackId;
  final int metadataVersion;

  /// Current editable values: title/artist/album/genre are String? and
  /// year/trackNumber are int? (DB representation).
  final Map<String, Object?> fields;
  final String? coverSha256;
  final TagCapabilities capabilities;
}

/// Successful result of apply.
class TagWriteResult {
  const TagWriteResult({required this.snapshot, this.replayed = false});

  final TrackEditSnapshot snapshot;

  /// True when the request matched an already completed job (no new version).
  final bool replayed;
}

/// Checkpoint names passed to [TagWriteHookContext.checkpoint].
abstract final class TagWriteCheckpoints {
  /// The final target file was verified to hold the written content (the
  /// replacement succeeded); the SQLite track row still has the old version
  /// and the journal is `replacing`.
  static const String beforeCommit = 'beforeCommit';

  /// The SQLite transaction that advanced the track version and moved the
  /// journal to `finalizing` has committed; backup/stage cleanup and marking
  /// the journal `completed` have not run yet.
  static const String afterCommit = 'afterCommit';
}

/// State visible at a [TagWriteServiceHooks] checkpoint.
class TagWriteHookContext {
  const TagWriteHookContext({
    required this.checkpoint,
    required this.jobId,
    required this.trackId,
    required this.requestId,
    required this.targetPath,
    required this.tempPath,
    required this.backupPath,
    required this.baseVersion,
    required this.targetVersion,
    required this.writtenSha256,
    required this.jobState,
  });

  /// [TagWriteCheckpoints.beforeCommit] or [TagWriteCheckpoints.afterCommit].
  final String checkpoint;
  final String jobId;
  final String trackId;
  final String requestId;
  final String targetPath;
  final String tempPath;
  final String backupPath;
  final int baseVersion;
  final int targetVersion;
  final String writtenSha256;

  /// Journal state in SQLite at this checkpoint: `replacing` before the DB
  /// commit, `finalizing` after it.
  final String jobState;
}

/// Test-only hooks around the two write-back durability checkpoints. Production
/// callers leave both callbacks unset, which keeps behavior identical.
///
/// Hooks are awaited only on the fresh apply path, after the store's single-
/// writer queue is held. They must not call back into [TagWriteService] or
/// [LibraryStore] (that would deadlock); file/stdout side effects only. A
/// successful apply records finalizing before `afterCommit`; recovering an
/// interrupted job (`recover()`, or convergence triggered by a later request)
/// never invokes either hook, so a recovery process that passes hooks cannot
/// re-enter a checkpoint accidentally.
class TagWriteServiceHooks {
  const TagWriteServiceHooks({this.beforeCommit, this.afterCommit});

  /// Checkpoint A: target verified as written, before the SQLite commit that
  /// advances `tracks.metadata_version` and moves the journal to `finalizing`.
  final FutureOr<void> Function(TagWriteHookContext context)? beforeCommit;

  /// Checkpoint B: SQLite commit finished (track version advanced, journal
  /// `finalizing`), before backup/temp/stage cleanup and `completed`.
  final FutureOr<void> Function(TagWriteHookContext context)? afterCommit;
}

/// Request for a transactional tag/cover write.
class TagWriteRequest {
  const TagWriteRequest({
    required this.requestId,
    required this.trackId,
    required this.baseVersion,
    this.fields = const <String, String?>{},
    this.coverAction = TagCoverAction.keep,
    this.coverStageId,
  });

  final String requestId;
  final String trackId;
  final int baseVersion;

  /// Three-state changes: absent = unchanged, null = clear, value = set.
  final Map<String, String?> fields;
  final TagCoverAction coverAction;
  final String? coverStageId;
}

/// Staged cover metadata returned by stageCover.
class CoverStageInfo {
  const CoverStageInfo({
    required this.stageId,
    required this.sha256,
    required this.mime,
    required this.sizeBytes,
    required this.expiresAt,
  });

  final String stageId;
  final String sha256;
  final String mime;
  final int sizeBytes;
  final DateTime expiresAt;
}

/// Base type for service exceptions. [code] is a stable string constant from
/// [TagWriteErrorCodes] (or a platform diagnostic code); [message] must never
/// contain full paths or raw tag values.
abstract class TagWriteException implements Exception {
  const TagWriteException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$runtimeType($code): $message';
}

/// 412 semantics: baseVersion differs from the current metadata_version.
/// [current] is the latest snapshot, including capabilities.
class StaleVersionException extends TagWriteException {
  const StaleVersionException(this.current)
    : super(TagWriteErrorCodes.staleVersion, 'track metadata version changed');

  final TrackEditSnapshot current;
}

/// 409 conflicts: REQUEST_ID_CONFLICT / TRACK_BUSY /
/// TRACK_CHANGED_EXTERNALLY / NOT_WRITABLE / COVER_STAGE_IN_USE (stage already
/// claimed by another job).
class TagWriteConflictException extends TagWriteException {
  const TagWriteConflictException(String code, {String? message, this.reason})
    : super(code, message ?? 'tag write conflict');

  /// Optional capability/cause detail (for example ENCODING_SUSPECTED).
  final String? reason;
}

/// 422 field/cover validation failures.
class TagWriteValidationException extends TagWriteException {
  const TagWriteValidationException(super.code, super.message);
}

/// 410 stage missing/expired.
class CoverStageExpiredException extends TagWriteException {
  const CoverStageExpiredException(this.stageId)
    : super(
        TagWriteErrorCodes.coverStageExpired,
        'cover stage is missing or expired',
      );

  final String? stageId;
}

/// 507/500 IO and platform execution failures. Codes are stable strings;
/// DISK_FULL corresponds to 507, most others to 500.
class TagWriteIoException extends TagWriteException {
  const TagWriteIoException(super.code, super.message, {this.osCode});

  final int? osCode;
}

/// 404 semantics for an unknown track id.
class TagWriteNotFoundException extends TagWriteException {
  const TagWriteNotFoundException(this.trackId)
    : super(TagWriteErrorCodes.trackNotFound, 'track not found');

  final String trackId;
}

bool isValidTagRequestId(String value) {
  if (value.length < tagMinRequestIdLength ||
      value.length > tagMaxRequestIdLength) {
    return false;
  }
  return RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(value);
}

bool isValidTagJobId(String value) => RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
).hasMatch(value);

bool isTagSha256Hex(String value) =>
    RegExp(r'^[0-9a-f]{64}$').hasMatch(value.toLowerCase());

String? normalizeTagSha256(String? value) {
  if (value == null) return null;
  final lower = value.toLowerCase();
  return isTagSha256Hex(lower) ? lower : null;
}

String tagTempNameForJob(String jobId) => '.pm-writeback-$jobId.tmp';
String tagBackupNameForJob(String jobId) => '.pm-writeback-$jobId.bak';

bool _isControlRune(int rune) => rune < 0x20 || (rune >= 0x7f && rune <= 0x9f);

void _validateTextValue(String field, String value, int maxLength) {
  if (value.isEmpty || value.trim().isEmpty) {
    throw TagWriteValidationException(
      TagWriteErrorCodes.invalidFields,
      'field $field must not be empty; use null to clear',
    );
  }
  if (value.runes.length > maxLength) {
    throw TagWriteValidationException(
      TagWriteErrorCodes.invalidFields,
      'field $field is too long',
    );
  }
  for (final rune in value.runes) {
    if (_isControlRune(rune)) {
      throw TagWriteValidationException(
        TagWriteErrorCodes.invalidFields,
        'field $field contains control characters',
      );
    }
  }
}

/// Validates and normalizes request field changes. Returns a new map in
/// whitelist order. Throws [TagWriteValidationException] on invalid fields.
Map<String, String?> normalizeTagFieldChanges(Map<String, String?> raw) {
  for (final key in raw.keys) {
    if (!tagEditableFields.contains(key)) {
      throw TagWriteValidationException(
        TagWriteErrorCodes.invalidFields,
        'field $key is not editable',
      );
    }
  }
  final result = <String, String?>{};
  for (final field in tagEditableFields) {
    if (!raw.containsKey(field)) continue;
    final value = raw[field];
    if (value != null) {
      switch (field) {
        case 'title':
        case 'artist':
        case 'album':
          _validateTextValue(field, value, tagMaxTextLength);
        case 'genre':
          _validateTextValue(field, value, tagMaxGenreLength);
        case 'year':
          if (!RegExp(r'^[1-9][0-9]{3}$').hasMatch(value)) {
            throw TagWriteValidationException(
              TagWriteErrorCodes.invalidFields,
              'year must be a canonical decimal 1000..9999',
            );
          }
        case 'trackNumber':
          if (!RegExp(r'^[1-9][0-9]{0,3}$').hasMatch(value) ||
              int.parse(value) > 9999) {
            throw TagWriteValidationException(
              TagWriteErrorCodes.invalidFields,
              'trackNumber must be a canonical decimal 1..9999',
            );
          }
      }
    }
    result[field] = value;
  }
  return result;
}

/// Canonical JSON for the changed fields (only requested keys, whitelist
/// order). Empty changes encode as '{}'.
String encodeTagFieldsJson(Map<String, String?> normalizedFields) {
  final ordered = <String, String?>{};
  for (final field in tagEditableFields) {
    if (normalizedFields.containsKey(field)) {
      ordered[field] = normalizedFields[field];
    }
  }
  return jsonEncode(ordered);
}

/// Parses fields_json written by [encodeTagFieldsJson]. Throws
/// [FormatException] when the stored JSON is malformed or contains unknown
/// fields / non-string values.
Map<String, String?> decodeTagFieldsJson(String value) {
  final decoded = jsonDecode(value);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('fields_json is not an object');
  }
  final result = <String, String?>{};
  for (final entry in decoded.entries) {
    if (!tagEditableFields.contains(entry.key)) {
      throw FormatException('unknown field in fields_json');
    }
    final fieldValue = entry.value;
    if (fieldValue != null && fieldValue is! String) {
      throw const FormatException('field value is not a string');
    }
    result[entry.key] = fieldValue as String?;
  }
  return result;
}

/// Deterministic request fingerprint (sha256 hex) over trackId, baseVersion,
/// normalized fields and cover action/stage.
String tagRequestFingerprint({
  required String trackId,
  required int baseVersion,
  required Map<String, String?> normalizedFields,
  required TagCoverAction coverAction,
  String? coverStageId,
}) {
  final orderedFields = <String, String?>{};
  for (final field in tagEditableFields) {
    if (normalizedFields.containsKey(field)) {
      orderedFields[field] = normalizedFields[field];
    }
  }
  final payload = <String, Object?>{
    'trackId': trackId,
    'baseVersion': baseVersion,
    'fields': orderedFields,
    'cover': <String, Object?>{
      'action': coverAction.name,
      if (coverAction == TagCoverAction.set) 'stageId': coverStageId,
    },
  };
  final canonical = jsonEncode(payload);
  return sha256.convert(utf8.encode(canonical)).toString();
}
