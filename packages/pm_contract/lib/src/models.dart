import 'api.dart';

/// Maximum accepted PIN length, in UTF-16 code units, for the S0-06 probe.
const int maxPinLength = 128;

/// Maximum accepted device name length after trimming.
const int maxDeviceNameLength = 128;

/// Request body for `POST /api/pair`.
class PairRequest {
  const PairRequest({required this.pin, required this.deviceName});

  final String pin;
  final String deviceName;

  /// Parses and validates a decoded JSON value.
  ///
  /// [deviceName] is trimmed; [pin] is compared exactly and is never trimmed.
  factory PairRequest.fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const FormatException('Pair request must be a JSON object.');
    }
    final pin = json['pin'];
    if (pin is! String || pin.isEmpty || pin.length > maxPinLength) {
      throw const FormatException(
        'pin must be a non-empty string of at most $maxPinLength characters.',
      );
    }
    final rawDeviceName = json['deviceName'];
    if (rawDeviceName is! String) {
      throw const FormatException('deviceName must be a string.');
    }
    final deviceName = rawDeviceName.trim();
    if (deviceName.isEmpty || deviceName.length > maxDeviceNameLength) {
      throw const FormatException(
        'deviceName must be a non-empty string of at most '
        '$maxDeviceNameLength characters after trimming.',
      );
    }
    return PairRequest(pin: pin, deviceName: deviceName);
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'pin': pin,
    'deviceName': deviceName,
  };
}

/// Successful response body for `POST /api/pair` (HTTP 201).
class PairResponse {
  const PairResponse({
    required this.token,
    this.tokenType = ApiMetadata.bearerScheme,
  });

  final String token;
  final String tokenType;

  Map<String, Object?> toJson() => <String, Object?>{
    'token': token,
    'tokenType': tokenType,
  };

  factory PairResponse.fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const FormatException('Pair response must be a JSON object.');
    }
    final token = json['token'];
    final tokenType = json['tokenType'];
    if (token is! String || !pairingTokenRegExp.hasMatch(token)) {
      throw const FormatException(
        'token must be 32 random bytes encoded as 43 unpadded base64url '
        'characters.',
      );
    }
    if (tokenType is! String || tokenType != ApiMetadata.bearerScheme) {
      throw const FormatException('tokenType must be "Bearer".');
    }
    return PairResponse(token: token, tokenType: tokenType);
  }
}

/// Feature flags advertised by `GET /api/info`.
class ServerCapabilities {
  const ServerCapabilities({
    this.pairing = true,
    this.bearerAuth = true,
    this.byteRanges = true,
    this.etag = true,
    this.upload = false,
    this.tagEdit = false,
    this.library = false,
    this.playlists = false,
  });

  final bool pairing;
  final bool bearerAuth;
  final bool byteRanges;
  final bool etag;

  /// The upload endpoints are mounted and usable. Absent in old servers, which
  /// clients must treat as `false`.
  final bool upload;

  /// Tag editing endpoints are mounted and usable (a tag write-back service is
  /// injected). Absent in old servers, which clients must treat as `false`.
  final bool tagEdit;

  /// Library, album, cover and production-stream endpoints are mounted and
  /// usable (a library store is injected). Absent in old servers, which
  /// clients must treat as `false`.
  final bool library;

  /// Playlist endpoints are mounted and usable. Absent in old servers, which
  /// clients must treat as `false`.
  final bool playlists;

  Map<String, Object?> toJson() => <String, Object?>{
    'pairing': pairing,
    'bearerAuth': bearerAuth,
    'byteRanges': byteRanges,
    'etag': etag,
    'upload': upload,
    'tagEdit': tagEdit,
    'library': library,
    'playlists': playlists,
  };

  factory ServerCapabilities.fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const FormatException('capabilities must be a JSON object.');
    }
    bool readRequired(String key) {
      final value = json[key];
      if (value is! bool) {
        throw FormatException('capabilities.$key must be a boolean.');
      }
      return value;
    }

    bool readOptional(String key) {
      final value = json[key];
      if (value == null) return false;
      if (value is! bool) {
        throw FormatException('capabilities.$key must be a boolean.');
      }
      return value;
    }

    return ServerCapabilities(
      pairing: readRequired('pairing'),
      bearerAuth: readRequired('bearerAuth'),
      byteRanges: readRequired('byteRanges'),
      etag: readRequired('etag'),
      upload: readOptional('upload'),
      tagEdit: readOptional('tagEdit'),
      library: readOptional('library'),
      playlists: readOptional('playlists'),
    );
  }
}

/// Response body for `GET /api/info`.
///
/// It must never contain credentials, filesystem paths, track names, or
/// paired-device data.
class ServerInfo {
  const ServerInfo({
    required this.service,
    required this.version,
    required this.apiVersion,
    required this.capabilities,
    required this.trackCount,
  });

  final String service;
  final String version;
  final String apiVersion;
  final ServerCapabilities capabilities;
  final int trackCount;

  Map<String, Object?> toJson() => <String, Object?>{
    'service': service,
    'version': version,
    'apiVersion': apiVersion,
    'capabilities': capabilities.toJson(),
    'trackCount': trackCount,
  };

  factory ServerInfo.fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const FormatException('Server info must be a JSON object.');
    }
    final service = json['service'];
    final version = json['version'];
    final apiVersion = json['apiVersion'];
    final trackCount = json['trackCount'];
    if (service is! String || service.isEmpty) {
      throw const FormatException('service must be a non-empty string.');
    }
    if (version is! String || version.isEmpty) {
      throw const FormatException('version must be a non-empty string.');
    }
    if (apiVersion is! String || apiVersion.isEmpty) {
      throw const FormatException('apiVersion must be a non-empty string.');
    }
    if (trackCount is! int || trackCount < 0) {
      throw const FormatException('trackCount must be a non-negative integer.');
    }
    return ServerInfo(
      service: service,
      version: version,
      apiVersion: apiVersion,
      capabilities: ServerCapabilities.fromJson(json['capabilities']),
      trackCount: trackCount,
    );
  }
}
