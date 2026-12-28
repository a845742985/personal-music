/// Stable machine-readable error codes carried in [ApiErrorEnvelope].
abstract final class ApiErrorCodes {
  static const String invalidRequest = 'INVALID_REQUEST';
  static const String payloadTooLarge = 'PAYLOAD_TOO_LARGE';
  static const String unauthorized = 'UNAUTHORIZED';
  static const String pinInvalid = 'PIN_INVALID';
  static const String pinExpired = 'PIN_EXPIRED';
  static const String pinAlreadyUsed = 'PIN_ALREADY_USED';
  static const String pinLocked = 'PIN_LOCKED';
  static const String notFound = 'NOT_FOUND';
  static const String methodNotAllowed = 'METHOD_NOT_ALLOWED';
  static const String trackNotFound = 'TRACK_NOT_FOUND';
  static const String rangeNotSatisfiable = 'RANGE_NOT_SATISFIABLE';
  static const String internalError = 'INTERNAL_ERROR';

  // Library/playlist protocol (S3-02). INVALID_CURSOR is returned with HTTP
  // 400 for malformed, tampered or cross-store page cursors.
  static const String invalidCursor = 'INVALID_CURSOR';

  // Upload protocol (S2-05 / PC9).
  static const String uploadInvalidFileName = 'UPLOAD_INVALID_FILE_NAME';
  static const String uploadForbiddenRemote = 'UPLOAD_FORBIDDEN_REMOTE';
  static const String uploadNotFound = 'UPLOAD_NOT_FOUND';
  static const String uploadRequestConflict = 'UPLOAD_REQUEST_CONFLICT';
  static const String uploadStateConflict = 'UPLOAD_STATE_CONFLICT';
  static const String uploadDirUnavailable = 'UPLOAD_DIR_UNAVAILABLE';
  static const String uploadIncomplete = 'UPLOAD_INCOMPLETE';
  static const String uploadRequestInProgress = 'UPLOAD_REQUEST_IN_PROGRESS';
  static const String uploadExpired = 'UPLOAD_EXPIRED';
  static const String lengthRequired = 'LENGTH_REQUIRED';
  static const String uploadUnsupportedMedia = 'UPLOAD_UNSUPPORTED_MEDIA';
  static const String uploadOffsetMismatch = 'UPLOAD_OFFSET_MISMATCH';
  static const String uploadChecksumMismatch = 'UPLOAD_CHECKSUM_MISMATCH';
  static const String uploadIoError = 'UPLOAD_IO_ERROR';
  static const String uploadInsufficientSpace = 'UPLOAD_INSUFFICIENT_SPACE';

  // Tag edit protocol (WB-D / S4-03). TRACK_NOT_FOUND above is shared with
  // stream requests; TRACK_BUSY etc. are specific to tag editing.
  static const String trackBusy = 'TRACK_BUSY';
  static const String preconditionFailed = 'PRECONDITION_FAILED';
  static const String coverStageExpired = 'COVER_STAGE_EXPIRED';
  static const String coverStageInUse = 'COVER_STAGE_IN_USE';
  static const String coverInvalid = 'COVER_INVALID';
  static const String coverTooLarge = 'COVER_TOO_LARGE';
  static const String unsupportedCover = 'UNSUPPORTED_COVER';
  static const String invalidFields = 'INVALID_FIELDS';
  static const String requestIdConflict = 'REQUEST_ID_CONFLICT';
  static const String trackChangedExternally = 'TRACK_CHANGED_EXTERNALLY';
  static const String notWritable = 'NOT_WRITABLE';
  static const String unsupportedFormat = 'UNSUPPORTED_FORMAT';
  static const String formatNotWritable = 'FORMAT_NOT_WRITABLE';
  static const String encodingSuspected = 'ENCODING_SUSPECTED';
  static const String encodingUnverified = 'ENCODING_UNVERIFIED';
  static const String sharedFileReadonly = 'SHARED_FILE_READONLY';

  /// Remote address rejected for authenticated data endpoints: library,
  /// cover, playlist and production-stream endpoints, and tag edit (HTTP 403).
  /// Upload endpoints keep their historical `UPLOAD_FORBIDDEN_REMOTE` code.
  static const String forbiddenRemote = 'FORBIDDEN_REMOTE';

  /// Not enough free space for the temporary copy (HTTP 507).
  static const String diskFull = 'DISK_FULL';

  // Stable server-side tag write failure codes (HTTP 500; DISK_FULL above is
  // the only 507 code). Unknown platform failures collapse to INTERNAL_ERROR.
  static const String accessDenied = 'ACCESS_DENIED';
  static const String fileLocked = 'FILE_LOCKED';
  static const String fsError = 'FS_ERROR';
  static const String copyFailed = 'COPY_FAILED';
  static const String tagWriteFailed = 'TAG_WRITE_FAILED';
  static const String readbackMismatch = 'READBACK_MISMATCH';
  static const String replaceFailed = 'REPLACE_FAILED';
  static const String fsyncFailed = 'FSYNC_FAILED';
  static const String crossVolume = 'CROSS_VOLUME';
  static const String backupExists = 'BACKUP_EXISTS';
  static const String alreadyExists = 'ALREADY_EXISTS';
  static const String journalError = 'JOURNAL_ERROR';
  static const String dbError = 'DB_ERROR';
  static const String recoveryAmbiguous = 'RECOVERY_AMBIGUOUS';
  static const String writeInterrupted = 'WRITE_INTERRUPTED';
}

/// Error envelope returned for non-success JSON responses.
///
/// Wire shape: `{"error": {"code": "...", "message": "..."}}`. The 412
/// `PRECONDITION_FAILED` response additionally carries a top-level `current`
/// snapshot object: `{"error": {...}, "current": {...}}`.
class ApiErrorEnvelope {
  const ApiErrorEnvelope({required this.code, required this.message});

  final String code;
  final String message;

  Map<String, Object?> toJson() => <String, Object?>{
    'error': <String, Object?>{'code': code, 'message': message},
  };

  factory ApiErrorEnvelope.fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const FormatException('Error envelope must be a JSON object.');
    }
    final error = json['error'];
    if (error is! Map<String, Object?>) {
      throw const FormatException(
        'Error envelope is missing the error object.',
      );
    }
    final code = error['code'];
    final message = error['message'];
    if (code is! String || code.isEmpty) {
      throw const FormatException('Error code must be a non-empty string.');
    }
    if (message is! String || message.isEmpty) {
      throw const FormatException('Error message must be a non-empty string.');
    }
    return ApiErrorEnvelope(code: code, message: message);
  }
}
