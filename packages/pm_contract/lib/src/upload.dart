/// Frozen upload limits and wire DTOs (S2-05 / PC9). The values must match
/// the pc_core implementation; both sides are covered by tests.
abstract final class UploadLimits {
  static const int chunkSize = 4 * 1024 * 1024;
  static const int maxUploadBytes = 2 * 1024 * 1024 * 1024;
  static const int maxInitBodyBytes = 16 * 1024;
  static const int maxFileNameLength = 120;
  static const int receivingTtlSeconds = 24 * 60 * 60;
  static const int terminalRetentionSeconds = 7 * 24 * 60 * 60;
  static const int maxSuffixAttempts = 99;
  static const int spaceSafetyMarginBytes = 64 * 1024 * 1024;
  static const int maxFinalPathLength = 259;
  static const String incomingDirectoryName = '.personal-music-incoming';
  static const Set<String> allowedAudioExtensions = <String>{
    'mp3',
    'flac',
    'wav',
    'ape',
    'opus',
  };
  static final RegExp requestIdPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');
  static final RegExp sha256Pattern = RegExp(r'^[0-9a-fA-F]{64}$');
  static final RegExp taskIdPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );
}

/// Request body for `POST /api/upload/init`.
///
/// The DTO validates JSON shape only. Semantic validation (requestId shape,
/// size range, SHA-256 shape, file-name sanitization, extensions) belongs to
/// the service and maps to the `UPLOAD_*` error codes.
class UploadInitRequest {
  const UploadInitRequest({
    required this.requestId,
    required this.fileName,
    required this.size,
    required this.sha256,
  });

  final String requestId;
  final String fileName;
  final int size;
  final String sha256;

  Map<String, Object?> toJson() => <String, Object?>{
    'requestId': requestId,
    'fileName': fileName,
    'size': size,
    'sha256': sha256,
  };

  /// Throws [FormatException] when the JSON value is not an object with the
  /// four required fields and the right primitive types. Unknown keys are
  /// ignored for forward compatibility.
  factory UploadInitRequest.fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const FormatException('Upload init request must be a JSON object.');
    }
    final requestId = json['requestId'];
    final fileName = json['fileName'];
    final size = json['size'];
    final sha256 = json['sha256'];
    if (requestId is! String) {
      throw const FormatException('requestId must be a string.');
    }
    if (fileName is! String) {
      throw const FormatException('fileName must be a string.');
    }
    if (size is! int || size is bool) {
      throw const FormatException('size must be an integer.');
    }
    if (sha256 is! String) {
      throw const FormatException('sha256 must be a string.');
    }
    return UploadInitRequest(
      requestId: requestId,
      fileName: fileName,
      size: size,
      sha256: sha256,
    );
  }
}
