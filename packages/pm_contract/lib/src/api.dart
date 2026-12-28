/// Protocol metadata shared by the PC core service and its clients.
abstract final class ApiMetadata {
  /// Value of the `service` field in `GET /api/info`.
  static const String serviceName = 'personal-music-pc-core';

  /// Pre-release version of the package implementing this contract.
  static const String serviceVersion = '0.0.1-s0.6';

  /// Contract revision. It changes whenever a wire-visible shape changes.
  ///
  /// `s2-05` is the first revision with the upload endpoints/capabilities
  /// frozen in the S2-05 shared-contract freeze (previously `s0-06`).
  static const String apiVersion = 's2-05';

  /// Authorization scheme used for `GET /api/stream/<trackId>`.
  static const String bearerScheme = 'Bearer';
}

/// Paths of the endpoints implemented by the S0-06 probe.
abstract final class ApiPaths {
  static const String info = '/api/info';
  static const String pair = '/api/pair';
  static const String streamPrefix = '/api/stream/';

  /// Upload endpoints (PC9).
  static const String uploadInit = '/api/upload/init';
  static const String uploadPrefix = '/api/upload/';

  /// Request-log route templates for the upload endpoints. They never contain
  /// a real task id, file name or query value.
  static const String uploadInitTemplate = '/api/upload/init';
  static const String uploadChunkTemplate = '/api/upload/<taskId>/chunk';
  static const String uploadStatusTemplate = '/api/upload/<taskId>/status';
  static const String uploadCompleteTemplate = '/api/upload/<taskId>/complete';
  static const String uploadAbortTemplate = '/api/upload/<taskId>/abort';

  /// Builds the stream path for [trackId], percent-encoding it as one segment.
  static String stream(String trackId) =>
      '$streamPrefix${Uri.encodeComponent(trackId)}';

  /// Tag edit endpoints (WB-D / S4-03).
  static const String trackEditPrefix = '/api/tracks/';
  static const String coverStage = '/api/covers/stage';

  /// Request-log route templates for the tag edit endpoints. They never
  /// contain a real track id.
  static const String trackEditTemplate = '/api/tracks/<trackId>/edit';
  static const String coverStageTemplate = '/api/covers/stage';

  /// Builds the edit path for [trackId], percent-encoding it as one segment.
  static String trackEdit(String trackId) =>
      '$trackEditPrefix${Uri.encodeComponent(trackId)}/edit';

  /// Builds the chunk path for [taskId]; when [offset] is given, appends the
  /// `offset` query parameter.
  static String uploadChunk(String taskId, {int? offset}) {
    final path = '$uploadPrefix${Uri.encodeComponent(taskId)}/chunk';
    return offset == null ? path : '$path?offset=$offset';
  }

  static String uploadStatus(String taskId) =>
      '$uploadPrefix${Uri.encodeComponent(taskId)}/status';

  static String uploadComplete(String taskId) =>
      '$uploadPrefix${Uri.encodeComponent(taskId)}/complete';

  static String uploadAbort(String taskId) =>
      '$uploadPrefix${Uri.encodeComponent(taskId)}/abort';
}

/// Exact shape of a pairing token: 32 random bytes as unpadded base64url.
///
/// 32 bytes encode to 43 base64url characters without padding.
final RegExp pairingTokenRegExp = RegExp(r'^[A-Za-z0-9_-]{43}$');
