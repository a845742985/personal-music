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
