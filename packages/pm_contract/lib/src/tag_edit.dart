import 'error_codes.dart';

/// Frozen limits and patterns for the tag edit endpoints (WB-D / S4-03). The
/// values must match the `services/pc_core` implementation; both sides are
/// covered by tests.
abstract final class TagEditLimits {
  /// Maximum accepted JSON body for `PATCH /api/tracks/<trackId>/edit`.
  static const int maxPatchBodyBytes = 64 * 1024;

  /// Maximum raw body for `POST /api/covers/stage` (10 MiB).
  static const int maxCoverUploadBytes = 10 * 1024 * 1024;

  /// Maximum normalized JPEG produced by cover staging (5 MiB).
  static const int maxCoverOutputBytes = 5 * 1024 * 1024;

  /// Cover stage TTL (2 hours).
  static const int coverStageTtlSeconds = 2 * 60 * 60;

  /// Longest accepted normalized image edge.
  static const int maxCoverEdge = 4096;

  /// JPEG quality used by cover normalization.
  static const int coverJpegQuality = 85;

  /// Maximum Unicode scalar length for title/artist/album.
  static const int maxTextLength = 512;

  /// Maximum Unicode scalar length for genre.
  static const int maxGenreLength = 255;

  /// Editable fields in canonical snapshot order (no lyrics, albumArtist or
  /// discNumber in this revision).
  static const List<String> editableFields = <String>[
    'title',
    'artist',
    'album',
    'genre',
    'year',
    'trackNumber',
  ];

  /// Shape of `Idempotency-Key` and of tag write request ids: 8-64 characters
  /// of `[A-Za-z0-9_-]` (same as the upload request id).
  static final RegExp requestIdPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

  /// Strict `If-Match` shape: a positive decimal version wrapped in double
  /// quotes (`"2"`) or bare (`2`). Leading zeros, weak validators, wildcards,
  /// signs and lists are rejected.
  static final RegExp ifMatchPattern = RegExp(
    r'^(?:"([1-9][0-9]{0,17})"|([1-9][0-9]{0,17}))$',
  );

  /// Accepted raw cover MIME types (before normalization to JPEG).
  static const Set<String> coverInputMimeTypes = <String>{
    'image/jpeg',
    'image/png',
    'image/webp',
  };

  /// MIME type of every normalized staged cover.
  static const String normalizedCoverMime = 'image/jpeg';
}

/// Parses an `If-Match` header value as a track metadata version.
///
/// Accepts `"<n>"` or `<n>` where `<n>` is a canonical positive decimal
/// (1-18 digits, no leading zero). Returns null for anything else, including
/// missing/empty values, `*`, weak `W/"n"` validators and lists. Surrounding
/// optional whitespace is ignored.
int? parseTagEditIfMatch(String? value) {
  if (value == null) return null;
  final match = TagEditLimits.ifMatchPattern.firstMatch(value.trim());
  if (match == null) return null;
  final digits = match.group(1) ?? match.group(2);
  if (digits == null) return null;
  final parsed = int.tryParse(digits);
  if (parsed == null || parsed < 1) return null;
  return parsed;
}

/// Formats a UTC timestamp as ISO-8601 without fractional seconds
/// (`2026-12-29T10:00:00Z`), matching upload `expiresAt` values.
String formatTagEditTimestamp(DateTime value) {
  final iso = value.toUtc().toIso8601String();
  return iso.replaceFirst(RegExp(r'\.\d+Z$'), 'Z');
}

/// Cover edit mode in a patch request.
enum TagEditCoverMode { keep, set, remove }

/// Cover instruction in `PATCH /api/tracks/<trackId>/edit`.
class TagEditCover {
  const TagEditCover.keep() : mode = TagEditCoverMode.keep, stageId = null;
  const TagEditCover.remove() : mode = TagEditCoverMode.remove, stageId = null;
  const TagEditCover.set(this.stageId) : mode = TagEditCoverMode.set;

  final TagEditCoverMode mode;

  /// Non-null only for [TagEditCoverMode.set]. Must be a stage id previously
  /// returned by `POST /api/covers/stage`; the service validates the UUID shape.
  final String? stageId;

  Map<String, Object?> toJson() => <String, Object?>{
    'mode': mode.name,
    if (mode == TagEditCoverMode.set) 'stageId': stageId,
  };

  /// Parses a cover object. Absent/null values are treated as keep. Any other
  /// malformed value throws [TagEditRequestException] with
  /// [ApiErrorCodes.coverInvalid].
  factory TagEditCover.fromJson(Object? value) {
    if (value == null) return const TagEditCover.keep();
    if (value is! Map) {
      throw const TagEditRequestException(
        ApiErrorCodes.coverInvalid,
        'cover must be an object.',
      );
    }
    final mode = value['mode'];
    switch (mode) {
      case 'keep':
        _rejectStageId(value);
        return const TagEditCover.keep();
      case 'remove':
        _rejectStageId(value);
        return const TagEditCover.remove();
      case 'set':
        final stageId = value['stageId'];
        if (stageId is! String || stageId.isEmpty) {
          throw const TagEditRequestException(
            ApiErrorCodes.coverInvalid,
            'cover.stageId must be a non-empty string when mode is set.',
          );
        }
        return TagEditCover.set(stageId);
      default:
        throw const TagEditRequestException(
          ApiErrorCodes.coverInvalid,
          'cover.mode must be keep, set or remove.',
        );
    }
  }

  static void _rejectStageId(Map<dynamic, dynamic> value) {
    final stageId = value['stageId'];
    if (stageId != null) {
      throw const TagEditRequestException(
        ApiErrorCodes.coverInvalid,
        'cover.stageId is only allowed when mode is set.',
      );
    }
  }
}

/// Error raised while parsing a tag edit request body.
///
/// [code] is one of [ApiErrorCodes.invalidRequest],
/// [ApiErrorCodes.invalidFields] or [ApiErrorCodes.coverInvalid].
class TagEditRequestException implements Exception {
  const TagEditRequestException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'TagEditRequestException($code): $message';
}

/// Request body for `PATCH /api/tracks/<trackId>/edit`.
///
/// [fields] is a three-state map: an absent key leaves the field unchanged, a
/// null value clears it and a non-null string sets it. Values are validated
/// semantically by the service (whitelist, non-empty text, control characters,
/// lengths, `year` 1000..9999 and `trackNumber` 1..9999 as canonical decimal
/// strings). `year`/`trackNumber` values are strings on the request wire;
/// snapshots return them as JSON numbers.
class TagEditPatchRequest {
  const TagEditPatchRequest({
    this.fields = const <String, String?>{},
    this.cover = const TagEditCover.keep(),
  });

  final Map<String, String?> fields;
  final TagEditCover cover;

  Map<String, Object?> toJson() => <String, Object?>{
    'fields': fields,
    'cover': cover.toJson(),
  };

  /// Parses a decoded JSON body. Structural and type errors throw
  /// [TagEditRequestException]; semantic field validation is left to the
  /// service (HTTP 422 `INVALID_FIELDS`). Unknown top-level keys are ignored
  /// for forward compatibility.
  factory TagEditPatchRequest.fromJson(Object? json) {
    if (json is! Map) {
      throw const TagEditRequestException(
        ApiErrorCodes.invalidRequest,
        'Patch body must be a JSON object.',
      );
    }
    final fields = <String, String?>{};
    if (json.containsKey('fields')) {
      final rawFields = json['fields'];
      if (rawFields is! Map) {
        throw const TagEditRequestException(
          ApiErrorCodes.invalidFields,
          'fields must be an object.',
        );
      }
      for (final key in rawFields.keys) {
        if (key is! String || !TagEditLimits.editableFields.contains(key)) {
          throw const TagEditRequestException(
            ApiErrorCodes.invalidFields,
            'fields contains a field that is not editable.',
          );
        }
      }
      for (final field in TagEditLimits.editableFields) {
        if (!rawFields.containsKey(field)) continue;
        final value = rawFields[field];
        if (value != null && value is! String) {
          throw TagEditRequestException(
            ApiErrorCodes.invalidFields,
            'fields.$field must be a string or null.',
          );
        }
        fields[field] = value as String?;
      }
    }
    final cover = json.containsKey('cover')
        ? TagEditCover.fromJson(json['cover'])
        : const TagEditCover.keep();
    return TagEditPatchRequest(fields: fields, cover: cover);
  }
}

/// Encoding gate report nested in [TagEditCapabilities.encoding].
class TagEditEncoding {
  const TagEditEncoding({required this.status, this.suspiciousFrames = 0});

  /// `clean` | `suspected_gbk` | `invalid_utf8` | `unknown` | `unverified`
  /// (passed through from the tag write platform).
  final String status;

  /// Number of text frames that triggered the encoding gate (0 when clean).
  final int suspiciousFrames;

  Map<String, Object?> toJson() => <String, Object?>{
    'status': status,
    'suspiciousFrames': suspiciousFrames,
  };

  factory TagEditEncoding.fromJson(Object? json) {
    if (json is! Map) {
      throw const FormatException('capabilities.encoding must be an object.');
    }
    final status = json['status'];
    if (status is! String || status.isEmpty) {
      throw const FormatException(
        'capabilities.encoding.status must be a non-empty string.',
      );
    }
    final frames = json['suspiciousFrames'];
    if (frames != null && (frames is! int || frames < 0)) {
      throw const FormatException(
        'capabilities.encoding.suspiciousFrames must be a non-negative integer.',
      );
    }
    return TagEditEncoding(
      status: status,
      suspiciousFrames: frames is int ? frames : 0,
    );
  }
}

/// Capability payload of [TagEditSnapshot]. All keys are non-sensitive.
class TagEditCapabilities {
  const TagEditCapabilities({
    required this.readable,
    required this.writable,
    required this.reason,
    required this.encoding,
    required this.coverWritable,
    required this.coverReason,
    required this.playable,
  });

  final bool readable;
  final bool writable;
  final String? reason;
  final TagEditEncoding encoding;
  final bool coverWritable;
  final String? coverReason;
  final bool playable;

  Map<String, Object?> toJson() => <String, Object?>{
    'readable': readable,
    'writable': writable,
    'reason': reason,
    'encoding': encoding.toJson(),
    'coverWritable': coverWritable,
    'coverReason': coverReason,
    'playable': playable,
  };

  factory TagEditCapabilities.fromJson(Object? json) {
    if (json is! Map) {
      throw const FormatException('capabilities must be a JSON object.');
    }
    bool readBool(String key) {
      final value = json[key];
      if (value is! bool) {
        throw FormatException('capabilities.$key must be a boolean.');
      }
      return value;
    }

    String? readNullableString(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is! String) {
        throw FormatException('capabilities.$key must be a string or null.');
      }
      return value;
    }

    return TagEditCapabilities(
      readable: readBool('readable'),
      writable: readBool('writable'),
      reason: readNullableString('reason'),
      encoding: TagEditEncoding.fromJson(json['encoding']),
      coverWritable: readBool('coverWritable'),
      coverReason: readNullableString('coverReason'),
      playable: readBool('playable'),
    );
  }
}

/// Snapshot JSON returned by `GET /api/tracks/<trackId>/edit` and by a
/// successful `PATCH` (also embedded as `current` in a 412 response).
///
/// `fields` always carries the six editable keys in [TagEditLimits] order:
/// title/artist/album/genre are strings or null, year/trackNumber are integers
/// or null. No filesystem path is ever present.
class TagEditSnapshot {
  const TagEditSnapshot({
    required this.trackId,
    required this.metadataVersion,
    required this.fields,
    required this.coverSha256,
    required this.capabilities,
  });

  final String trackId;
  final int metadataVersion;
  final Map<String, Object?> fields;
  final String? coverSha256;
  final TagEditCapabilities capabilities;

  Map<String, Object?> toJson() => <String, Object?>{
    'trackId': trackId,
    'metadataVersion': metadataVersion,
    'fields': fields,
    'coverSha256': coverSha256,
    'capabilities': capabilities.toJson(),
  };

  factory TagEditSnapshot.fromJson(Object? json) {
    if (json is! Map) {
      throw const FormatException('Snapshot must be a JSON object.');
    }
    final trackId = json['trackId'];
    if (trackId is! String || trackId.isEmpty) {
      throw const FormatException('trackId must be a non-empty string.');
    }
    final metadataVersion = json['metadataVersion'];
    if (metadataVersion is! int || metadataVersion < 1) {
      throw const FormatException(
        'metadataVersion must be a positive integer.',
      );
    }
    final rawFields = json['fields'];
    if (rawFields is! Map) {
      throw const FormatException('fields must be a JSON object.');
    }
    for (final key in rawFields.keys) {
      if (key is! String || !TagEditLimits.editableFields.contains(key)) {
        throw const FormatException('fields contains an unknown field.');
      }
    }
    final fields = <String, Object?>{};
    for (final field in TagEditLimits.editableFields) {
      if (!rawFields.containsKey(field)) {
        throw FormatException('fields is missing $field.');
      }
      final value = rawFields[field];
      if (value == null) {
        fields[field] = null;
        continue;
      }
      final numeric = field == 'year' || field == 'trackNumber';
      if (numeric && value is int) {
        fields[field] = value;
      } else if (!numeric && value is String) {
        fields[field] = value;
      } else {
        throw FormatException('fields.$field has an invalid type.');
      }
    }
    final coverSha256 = json['coverSha256'];
    if (coverSha256 != null &&
        (coverSha256 is! String ||
            !RegExp(r'^[0-9a-f]{64}$').hasMatch(coverSha256))) {
      throw const FormatException(
        'coverSha256 must be 64 lowercase hex characters or null.',
      );
    }
    return TagEditSnapshot(
      trackId: trackId,
      metadataVersion: metadataVersion,
      fields: fields,
      coverSha256: coverSha256 as String?,
      capabilities: TagEditCapabilities.fromJson(json['capabilities']),
    );
  }
}

/// Response body for `POST /api/covers/stage` (HTTP 201).
class CoverStageResponse {
  const CoverStageResponse({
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

  /// UTC instant; serialized as ISO-8601 without fractional seconds.
  final DateTime expiresAt;

  Map<String, Object?> toJson() => <String, Object?>{
    'stageId': stageId,
    'sha256': sha256,
    'mime': mime,
    'sizeBytes': sizeBytes,
    'expiresAt': formatTagEditTimestamp(expiresAt),
  };

  factory CoverStageResponse.fromJson(Object? json) {
    final uuidV4 = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    if (json is! Map) {
      throw const FormatException('Cover stage response must be an object.');
    }
    final stageId = json['stageId'];
    if (stageId is! String || !uuidV4.hasMatch(stageId)) {
      throw const FormatException('stageId must be a lowercase UUIDv4.');
    }
    final sha256 = json['sha256'];
    if (sha256 is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha256)) {
      throw const FormatException(
        'sha256 must be 64 lowercase hex characters.',
      );
    }
    final mime = json['mime'];
    if (mime != TagEditLimits.normalizedCoverMime) {
      throw const FormatException('mime must be image/jpeg.');
    }
    final sizeBytes = json['sizeBytes'];
    if (sizeBytes is! int ||
        sizeBytes < 1 ||
        sizeBytes > TagEditLimits.maxCoverOutputBytes) {
      throw const FormatException('sizeBytes is out of range.');
    }
    final rawExpiresAt = json['expiresAt'];
    if (rawExpiresAt is! String || rawExpiresAt.isEmpty) {
      throw const FormatException('expiresAt must be a timestamp string.');
    }
    final expiresAt = DateTime.tryParse(rawExpiresAt);
    if (expiresAt == null || !expiresAt.isUtc) {
      throw const FormatException(
        'expiresAt must be a UTC ISO-8601 timestamp.',
      );
    }
    return CoverStageResponse(
      stageId: stageId,
      sha256: sha256,
      mime: mime as String,
      sizeBytes: sizeBytes,
      expiresAt: expiresAt,
    );
  }
}
