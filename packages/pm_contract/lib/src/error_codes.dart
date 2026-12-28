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
}

/// Error envelope returned for every non-success JSON response.
///
/// Wire shape: `{"error": {"code": "...", "message": "..."}}`.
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
