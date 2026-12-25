/// Protocol metadata shared by the PC core service and its clients.
abstract final class ApiMetadata {
  /// Value of the `service` field in `GET /api/info`.
  static const String serviceName = 'personal-music-pc-core';

  /// Pre-release version of the package implementing this contract.
  static const String serviceVersion = '0.0.1-s0.6';

  /// Contract revision. It changes whenever a wire-visible shape changes.
  static const String apiVersion = 's0-06';

  /// Authorization scheme used for `GET /api/stream/<trackId>`.
  static const String bearerScheme = 'Bearer';
}

/// Paths of the endpoints implemented by the S0-06 probe.
abstract final class ApiPaths {
  static const String info = '/api/info';
  static const String pair = '/api/pair';
  static const String streamPrefix = '/api/stream/';

  /// Builds the stream path for [trackId], percent-encoding it as one segment.
  static String stream(String trackId) =>
      '$streamPrefix${Uri.encodeComponent(trackId)}';
}

/// Exact shape of a pairing token: 32 random bytes as unpadded base64url.
///
/// 32 bytes encode to 43 base64url characters without padding.
final RegExp pairingTokenRegExp = RegExp(r'^[A-Za-z0-9_-]{43}$');
