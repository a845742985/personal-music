import '../library/models.dart';

/// Directory segment reserved for in-flight uploads. Scans skip any file whose
/// relative path contains this segment, and upload tasks place their `.part`
/// files at `<destination_rel_dir>/.personal-music-incoming/<taskId>.part`.
const String uploadIncomingDirName = '.personal-music-incoming';

/// Basename prefix reserved for tag write-back temporary/backup files.
/// Scans skip any file whose name starts with this prefix.
const String writebackTempFilePrefix = '.pm-writeback-';

/// Largest accepted upload payload (2 GiB), matching the PC9 design.
const int maxUploadBytes = 2 * 1024 * 1024 * 1024;

/// Maximum length of the sanitized display file name (in UTF-16 code units).
const int maxUploadFileNameLength = 120;

/// Allowed client idempotency keys: 8-64 characters of [A-Za-z0-9_-].
const int minUploadRequestIdLength = 8;
const int maxUploadRequestIdLength = 64;
final RegExp uploadRequestIdPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

/// Longest canonical upload directory path (in UTF-16 code units) accepted by
/// validation, leaving room for the incoming directory, task UUID and suffix.
const int maxUploadCanonicalDirLength = 180;

/// Maximum idle lifetime of a `receiving` task (refreshed by activity).
const Duration uploadReceivingTtl = Duration(hours: 24);

/// Retention after a task enters a terminal state (or `merging`, which also
/// uses this window for reporting/cleanup but is never auto-deleted).
const Duration uploadTerminalRetention = Duration(days: 7);

/// Volume class reported by [UploadPlatform.probeDirectory].
enum UploadDriveKind { fixed, removable, remote, unknown }

/// Result of resolving and inspecting one directory with the platform layer.
class DirProbe {
  const DirProbe({
    required this.canonicalPath,
    required this.driveKind,
    required this.freeBytes,
    this.isReparsePoint = false,
  });

  /// Fully resolved absolute path (junctions, symlinks and mapped drives
  /// resolved; no `\\\\?\\` prefix; backslash separators). The canonical
  /// form of a drive root keeps its trailing backslash (`C:\\`).
  final String canonicalPath;

  final UploadDriveKind driveKind;

  /// Bytes available to the current user on the volume containing the path.
  final int freeBytes;

  /// Whether the directory itself (or a component that was resolved) was a
  /// reparse point. Informational; validation compares [canonicalPath].
  final bool isReparsePoint;
}

/// Stable file identity from `FILE_ID_INFO` (lowercase hex, as produced by the
/// platform adapter). [volumeSerialHex] is 16 hex digits, [fileIdHex] 32.
class FileIdentity {
  const FileIdentity({required this.volumeSerialHex, required this.fileIdHex});

  final String volumeSerialHex;
  final String fileIdHex;

  bool get isWellFormed =>
      _hex16.hasMatch(volumeSerialHex) && _hex32.hasMatch(fileIdHex);

  static final RegExp _hex16 = RegExp(r'^[0-9a-fA-F]{16}$');
  static final RegExp _hex32 = RegExp(r'^[0-9a-fA-F]{32}$');

  @override
  bool operator ==(Object other) =>
      other is FileIdentity &&
      other.volumeSerialHex == volumeSerialHex &&
      other.fileIdHex == fileIdHex;

  @override
  int get hashCode => Object.hash(volumeSerialHex, fileIdHex);

  @override
  String toString() =>
      'FileIdentity(volumeSerialHex: $volumeSerialHex, fileIdHex: $fileIdHex)';
}

/// Structured outcomes of [UploadPlatform.moveNoReplace].
enum MoveNoReplaceStatus {
  /// Rename succeeded; the destination did not exist before.
  moved,

  /// Destination already exists (Win32 ERROR_ALREADY_EXISTS 183 / 80).
  alreadyExists,

  /// Source and destination are on different volumes (Win32 ERROR_NOT_SAME_DEVICE 17).
  crossVolume,

  /// Access denied / sharing violation.
  denied,

  /// Any other failure; [MoveNoReplaceResult.osErrorCode] carries the code.
  failed,
}

/// Result of [UploadPlatform.moveNoReplace]. Expected rename outcomes are
/// returned here rather than thrown.
class MoveNoReplaceResult {
  const MoveNoReplaceResult(this.status, {this.osErrorCode});

  const MoveNoReplaceResult.moved() : this(MoveNoReplaceStatus.moved);

  const MoveNoReplaceResult.alreadyExists()
    : this(MoveNoReplaceStatus.alreadyExists);

  const MoveNoReplaceResult.crossVolume()
    : this(MoveNoReplaceStatus.crossVolume);

  const MoveNoReplaceResult.denied() : this(MoveNoReplaceStatus.denied);

  const MoveNoReplaceResult.failed(int code)
    : this(MoveNoReplaceStatus.failed, osErrorCode: code);

  final MoveNoReplaceStatus status;

  /// Raw OS error code for [MoveNoReplaceStatus.failed] (or extra detail for
  /// other statuses), never a path or message.
  final int? osErrorCode;

  bool get succeeded => status == MoveNoReplaceStatus.moved;
}

/// Content inspection of a file about to enter the library. Produced by the
/// platform layer (`inspectUpload`) using the same support set as decoding:
/// mp3 / flac / wav / ape / opus. Generic `.ogg` is not accepted.
class AudioUploadInspection {
  const AudioUploadInspection({
    required this.detectedFormat,
    required this.extensionMatches,
    required this.playable,
    required this.tagsReadable,
  });

  /// Lower-case format id (`mp3`, `flac`, `wav`, `ape`, `opus`) or null when
  /// the content was not recognized.
  final String? detectedFormat;

  /// Whether the container detected in the file matches the file extension.
  final bool extensionMatches;

  /// Whether the product's decode route can play the detected container/codec.
  final bool playable;

  /// Whether tags could be read (metadata reader is expected to work).
  final bool tagsReadable;

  /// True only when the file may be ingested.
  bool get accepted =>
      detectedFormat != null && extensionMatches && playable && tagsReadable;
}

/// Failure kinds a platform implementation can report. Validation maps these
/// to [UploadDirError] where applicable.
enum UploadPlatformError {
  notFound,
  notDirectory,
  noPermission,
  invalidPath,
  ioError,
  unsupported,
}

/// Structured platform failure. Messages must never contain full paths,
/// tokens or raw tag text; callers use [error] and [osErrorCode].
class UploadPlatformException implements Exception {
  const UploadPlatformException(this.error, {this.osErrorCode, this.message});

  final UploadPlatformError error;
  final int? osErrorCode;
  final String? message;

  @override
  String toString() {
    final code = osErrorCode == null ? '' : ' (os error $osErrorCode)';
    final detail = message == null ? '' : ': $message';
    return 'UploadPlatformException(${error.name}$code)$detail';
  }
}

/// How a validated upload directory relates to the registered library roots.
enum UploadDirKind {
  /// The directory equals or is inside an existing root; that root is reused.
  insideRoot,

  /// The directory is outside every root; saving creates a `kind='upload'` root.
  newRoot,
}

/// Non-blocking warnings for an accepted upload directory.
enum UploadDirWarning {
  /// The volume is removable (DRIVE_REMOVABLE): uploads fail when it is gone.
  removable,

  /// UNC or mapped network drive: uploads fail when the share is unreachable.
  unc,

  /// Heuristic: the path is under a OneDrive environment root.
  cloud,
}

/// Rejection reasons from [UploadDirValidator.validateAndPlan].
enum UploadDirError {
  invalidPath,
  notExists,
  notDirectory,
  noPermission,
  diskRoot,
  systemProtected,
  ancestorOfRoot,
}

/// Result of validating a candidate upload directory (design §4.2).
///
/// [kind] and [rootId] are non-null exactly when [error] is null. On error
/// [canonicalPath] is the resolved path when known and `''` otherwise.
class UploadDirPlan {
  const UploadDirPlan({
    required this.kind,
    required this.rootId,
    required this.canonicalPath,
    required this.relativeDir,
    required this.warnings,
    required this.error,
  });

  const UploadDirPlan.error(UploadDirError error, {String canonicalPath = ''})
    : this(
        kind: null,
        rootId: null,
        canonicalPath: canonicalPath,
        relativeDir: '',
        warnings: const <UploadDirWarning>{},
        error: error,
      );

  final UploadDirKind? kind;

  /// Root reused/created for this directory. For [UploadDirKind.newRoot] it is
  /// filled after [LibraryStore.saveUploadDir] created the root; a raw
  /// validation plan has a null root id for new roots.
  final String? rootId;

  final String canonicalPath;

  /// Posix-style path relative to the root; `''` for the root itself (and for
  /// a new root that does not exist yet).
  final String relativeDir;

  final Set<UploadDirWarning> warnings;

  final UploadDirError? error;

  bool get isValid => error == null;
}

/// Candidate default upload directory (design §4.1) before validation or
/// creation. Returned by [LibraryStore.resolveDefaultUploadDir]; nothing is
/// created or written by that call.
class UploadDefaultDir {
  const UploadDefaultDir({
    required this.path,
    required this.rootId,
    required this.rootPath,
    required this.relDir,
    required this.needsNewRoot,
  });

  /// Full absolute path of the default upload directory (may not exist yet).
  final String path;

  /// Existing root that will contain the directory, or null when no root
  /// exists and the default will be registered as a new `kind='upload'` root.
  final String? rootId;
  final String? rootPath;

  /// Posix-style directory relative to [rootPath]; `'Uploads'` when an
  /// existing root is used, `''` when a new root is needed.
  final String relDir;

  final bool needsNewRoot;
}

/// Persisted row of the singleton `upload_settings` table.
class UploadSettingsRecord {
  const UploadSettingsRecord({
    required this.rootId,
    required this.relDir,
    required this.createdAt,
    required this.updatedAt,
  });

  final String rootId;

  /// Posix-style directory relative to the root; `''` is the root itself.
  final String relDir;
  final DateTime createdAt;
  final DateTime updatedAt;
}

/// Signature of the write-access probe used by directory validation.
///
/// The default implementation ([defaultUploadWriteProbe]) creates and deletes
/// `<canonicalPath>/.personal-music-probe-<uuid>` with `dart:io`. Tests inject
/// a fake so no real directory is touched. Throwing any error means
/// NO_PERMISSION.
typedef UploadWriteProbe = Future<void> Function(String canonicalPath);

/// Lifecycle states stored in `upload_tasks.state` (design §3).
enum UploadTaskState {
  receiving,
  merging,
  completed,
  duplicate,
  failed,
  aborted,
  expired;

  bool get isTerminal => this != receiving && this != merging;

  static UploadTaskState? tryParse(String value) {
    for (final state in values) {
      if (state.name == value) return state;
    }
    return null;
  }
}

/// Public view of an `upload_tasks` row (all columns, no joins).
class UploadTask {
  const UploadTask({
    required this.id,
    required this.requestId,
    required this.state,
    required this.fileName,
    required this.sizeBytes,
    required this.sha256,
    required this.offsetBytes,
    required this.destinationRootId,
    required this.destinationRelDir,
    required this.tempRelPath,
    this.targetRelPath,
    this.resultTrackId,
    this.duplicateOfTrackId,
    this.deviceName,
    this.errorCode,
    this.errorMessage,
    required this.recovered,
    required this.createdAt,
    required this.updatedAt,
    required this.expiresAt,
    this.completedAt,
  });

  final String id;
  final String requestId;
  final UploadTaskState state;

  /// Sanitized display name (never contains path separators).
  final String fileName;
  final int sizeBytes;

  /// Lowercase 64-hex declared digest of the whole file.
  final String sha256;

  /// Bytes persisted so far (sequential append only).
  final int offsetBytes;

  final String destinationRootId;

  /// Posix-style directory relative to the root; `''` is the root itself.
  final String destinationRelDir;

  /// Root-relative path of the `.part` file:
  /// `<destination_rel_dir>/.personal-music-incoming/<id>.part`.
  final String tempRelPath;

  /// Final root-relative target selected before renaming; persisted together
  /// with `state=merging`.
  final String? targetRelPath;
  final String? resultTrackId;
  final String? duplicateOfTrackId;

  /// Display-only device name; there is no device table.
  final String? deviceName;
  final String? errorCode;
  final String? errorMessage;

  /// 1 once startup recovery has processed the row.
  final int recovered;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// receiving: last activity + 24h; merging/terminal: last transition + 7d.
  final DateTime expiresAt;

  /// Time the task entered a terminal state (completed/duplicate/failed/
  /// aborted/expired); null while receiving/merging.
  final DateTime? completedAt;

  bool get isTerminal => state.isTerminal;

  @override
  String toString() =>
      'UploadTask(id: $id, requestId: $requestId, state: ${state.name}, '
      'offsetBytes: $offsetBytes/$sizeBytes)';
}

/// Outcome of [LibraryStore.createUploadTask]. [created] is false when an
/// existing task with the same requestId and identical immutable fields was
/// returned (idempotent replay); destination/device/expiry differences do not
/// conflict.
class UploadTaskCreateResult {
  const UploadTaskCreateResult({required this.task, required this.created});

  final UploadTask task;
  final bool created;
}

/// Outcome of [LibraryStore.expireAndPurgeUploadTasks].
class UploadTaskCleanupResult {
  const UploadTaskCleanupResult({
    required this.expiredReceiving,
    required this.deletedTerminal,
  });

  /// Tasks transitioned from receiving to expired by this call (now terminal
  /// with a fresh 7-day retention). Callers delete their `.part` files.
  final List<UploadTask> expiredReceiving;

  /// Terminal task rows deleted because their retention elapsed.
  final List<UploadTask> deletedTerminal;
}

/// A track row plus the v7 columns that are deliberately absent from
/// [LibraryTrack]. Used by upload/dedup and tag write-back flows.
class TrackFileState {
  const TrackFileState({
    required this.track,
    required this.contentSha256,
    required this.metadataVersion,
    required this.volumeSerialHex,
    required this.fileIdHex,
  });

  final LibraryTrack track;
  final String? contentSha256;
  final int metadataVersion;
  final String? volumeSerialHex;
  final String? fileIdHex;
}

/// Lightweight projection used by lazy content deduplication.
class TrackContentCandidate {
  const TrackContentCandidate({
    required this.trackId,
    required this.rootId,
    required this.relativePath,
    required this.fileSize,
    required this.contentSha256,
  });

  final String trackId;
  final String rootId;
  final String relativePath;
  final int fileSize;

  /// Stored lowercase 64-hex digest or null when it has not been computed.
  final String? contentSha256;
}

/// Result of [LibraryStore.ingestUploadedFile].
class IngestUploadedFileResult {
  const IngestUploadedFileResult({
    required this.track,
    required this.inserted,
    required this.metadataChanged,
    required this.metadataVersion,
  });

  final LibraryTrack track;

  /// True when a new track row (and stable UUID) was inserted.
  final bool inserted;

  /// True when tags or cover changed on an existing row (or always true for
  /// an inserted row). Drives the metadata_version bump.
  final bool metadataChanged;

  /// Stored metadata_version after the operation (1 for a new row; unchanged
  /// when [metadataChanged] is false; previous + 1 when true).
  final int metadataVersion;
}

/// Error codes for upload store operations. They are distinct from the HTTP
/// error codes in `pm_contract`; PC9-C maps them to HTTP responses.
enum UploadErrorCode {
  /// Invalid argument or invariant (requestId/fileName/sha256/size/path/etc.).
  invalidUploadTask,

  /// No upload task row with the given id.
  uploadTaskNotFound,

  /// Same requestId but different immutable fields (fileName/size/sha256).
  uploadRequestConflict,

  /// The task is not in a state that allows the requested transition.
  uploadStateConflict,

  /// Expected offset does not match the stored offset.
  uploadOffsetMismatch,

  /// The referenced library root does not exist.
  uploadRootNotFound,
}

/// Failure of an upload task/store operation. Messages never echo credentials
/// or raw input beyond the field name.
class UploadException implements Exception {
  const UploadException(this.message, {required this.code});

  final String message;
  final UploadErrorCode code;

  @override
  String toString() => 'UploadException(${code.name}): $message';
}
