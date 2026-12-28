// Frozen limits, sort enums, DTOs and header parsers for the S3-02 library,
// album, cover, production-stream and playlist endpoints.
//
// The file is pure Dart with no I/O or runtime dependencies. Every fromJson
// factory validates JSON shape and primitive types strictly: a missing
// required field or a value of the wrong type throws FormatException, unknown
// keys are ignored for forward compatibility and absent optional fields parse
// as null. Semantic rules (playlist name/description lengths, unknown track
// ids, cursor integrity, versions) are validated by the PC store/service.

/// Frozen page-size limits and request constraints for the S3-02 endpoints.
abstract final class LibraryLimits {
  /// Smallest page size. Smaller `limit` query values are clamped up to it.
  static const int minPageSize = 1;

  /// Page size used when `limit` is omitted.
  static const int defaultPageSize = 50;

  /// Largest page size. Larger `limit` query values are clamped down to it.
  static const int maxPageSize = 200;

  /// Maximum raw JSON body accepted by `POST /api/playlists` (16 KiB).
  static const int maxCreateBodyBytes = 16 * 1024;

  /// Cover variant sizes accepted by `GET /api/library/tracks/<id>/cover`.
  ///
  /// When `size` is omitted, or a requested variant is unavailable, the
  /// service falls back to the original cover (same as the PC store).
  static const Set<int> allowedCoverSizes = <int>{128, 256, 512};

  /// Maximum playlist name length after trimming (UTF-16 code units), the
  /// same limit as the PC store.
  static const int maxPlaylistNameLength = 60;

  /// Maximum playlist description length after trimming (UTF-16 code units).
  static const int maxPlaylistDescriptionLength = 300;

  /// Shape of `Idempotency-Key` on playlist writes: 8-64 characters of
  /// `[A-Za-z0-9_-]` (the same shape as upload/tag-edit request ids).
  static final RegExp requestIdPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

  /// Lowercase SHA-256 hex digest shape of cover checksum fields.
  static final RegExp coverSha256Pattern = RegExp(r'^[0-9a-f]{64}$');
}

/// Sort field for `GET /api/library/tracks` (the `sort` query parameter).
///
/// The wire name is identical to the enum [name] (`custom`, `title`,
/// `artist`, `album`, `year`, `duration`, `recentlyAdded`).
enum LibrarySortField {
  /// Manual library order (the default).
  custom,
  title,
  artist,
  album,
  year,
  duration,
  recentlyAdded;

  /// The wire name; identical to [name].
  String get wireName => name;

  /// Returns the field whose [wireName] equals [value], or `null` if unknown.
  static LibrarySortField? tryFromWireName(String value) {
    for (final field in LibrarySortField.values) {
      if (field.wireName == value) return field;
    }
    return null;
  }

  /// Returns the field whose [wireName] equals [value].
  ///
  /// Throws an [ArgumentError] when [value] is not a known wire name.
  static LibrarySortField fromWireName(String value) {
    final field = tryFromWireName(value);
    if (field == null) {
      throw ArgumentError.value(
        value,
        'value',
        'Unknown LibrarySortField wire name',
      );
    }
    return field;
  }
}

/// Sort direction for `GET /api/library/tracks` (the `direction` parameter).
///
/// The wire name is identical to the enum [name] (`asc`, `desc`).
enum LibrarySortDirection {
  asc,
  desc;

  /// The wire name; identical to [name].
  String get wireName => name;

  /// Returns the direction whose [wireName] equals [value], or `null`.
  static LibrarySortDirection? tryFromWireName(String value) {
    for (final direction in LibrarySortDirection.values) {
      if (direction.wireName == value) return direction;
    }
    return null;
  }

  /// Returns the direction whose [wireName] equals [value].
  ///
  /// Throws an [ArgumentError] when [value] is not a known wire name.
  static LibrarySortDirection fromWireName(String value) {
    final direction = tryFromWireName(value);
    if (direction == null) {
      throw ArgumentError.value(
        value,
        'value',
        'Unknown LibrarySortDirection wire name',
      );
    }
    return direction;
  }
}

final RegExp _versionIfMatchPattern = RegExp(r'^"([1-9][0-9]{0,17})"$');

/// Parses an `If-Match` header value as a playlist version.
///
/// Only a strong quoted validator `"<n>"` is accepted, where `<n>` is a
/// canonical positive decimal of 1-18 digits without a leading zero.
/// Surrounding optional whitespace is ignored. Returns `null` for missing,
/// empty, bare (`2`), weak (`W/"2"`), wildcard (`*`), list and malformed
/// values. Unlike `parseTagEditIfMatch`, the bare form is rejected because
/// the S3-02 playlist writes require a strong validator.
int? parseVersionIfMatch(String? value) {
  if (value == null) return null;
  final match = _versionIfMatchPattern.firstMatch(value.trim());
  if (match == null) return null;
  final digits = match.group(1);
  if (digits == null) return null;
  final parsed = int.tryParse(digits);
  if (parsed == null || parsed < 1) return null;
  return parsed;
}

String _formatTimestamp(DateTime value) => value.toUtc().toIso8601String();

Map<dynamic, dynamic> _asObject(Object? json, String label) {
  if (json is! Map) {
    throw FormatException('$label must be a JSON object.');
  }
  return json;
}

String _requireString(
  Map<dynamic, dynamic> map,
  String key, {
  bool nonEmpty = false,
}) {
  final value = map[key];
  if (value is! String || (nonEmpty && value.isEmpty)) {
    throw FormatException(
      nonEmpty ? '$key must be a non-empty string.' : '$key must be a string.',
    );
  }
  return value;
}

String? _optionalString(
  Map<dynamic, dynamic> map,
  String key, {
  bool nonEmpty = false,
}) {
  final value = map[key];
  if (value == null) return null;
  if (value is! String || (nonEmpty && value.isEmpty)) {
    throw FormatException(
      nonEmpty
          ? '$key must be a non-empty string or null.'
          : '$key must be a string or null.',
    );
  }
  return value;
}

int _requireInt(Map<dynamic, dynamic> map, String key, {int? min}) {
  final value = map[key];
  if (value is! int) {
    throw FormatException('$key must be an integer.');
  }
  if (min != null && value < min) {
    throw FormatException('$key must be at least $min.');
  }
  return value;
}

int? _optionalInt(Map<dynamic, dynamic> map, String key, {int? min}) {
  final value = map[key];
  if (value == null) return null;
  if (value is! int) {
    throw FormatException('$key must be an integer or null.');
  }
  if (min != null && value < min) {
    throw FormatException('$key must be at least $min.');
  }
  return value;
}

bool _requireBool(Map<dynamic, dynamic> map, String key) {
  final value = map[key];
  if (value is! bool) {
    throw FormatException('$key must be a boolean.');
  }
  return value;
}

DateTime _requireTimestamp(Map<dynamic, dynamic> map, String key) {
  final value = map[key];
  if (value is! String || value.isEmpty) {
    throw FormatException(
      '$key must be an ISO-8601 timestamp string with a UTC timezone.',
    );
  }
  DateTime? parsed;
  try {
    parsed = DateTime.parse(value);
  } on FormatException {
    parsed = null;
  }
  if (parsed == null) {
    throw FormatException(
      '$key must be an ISO-8601 timestamp string with a UTC timezone.',
    );
  }
  if (!parsed.isUtc) {
    throw FormatException(
      '$key must include a UTC timezone designator (Z or an offset).',
    );
  }
  return parsed.toUtc();
}

String? _optionalCoverSha256(Map<dynamic, dynamic> map, String key) {
  final value = map[key];
  if (value == null) return null;
  if (value is! String || !LibraryLimits.coverSha256Pattern.hasMatch(value)) {
    throw FormatException('$key must be 64 lowercase hex characters or null.');
  }
  return value;
}

List<String> _requireStringList(Map<dynamic, dynamic> map, String key) {
  final value = map[key];
  if (value is! List) {
    throw FormatException('$key must be a JSON array of strings.');
  }
  final result = <String>[];
  for (final item in value) {
    if (item is! String) {
      throw FormatException('$key must contain only strings.');
    }
    result.add(item);
  }
  return result;
}

List<String>? _optionalStringList(Map<dynamic, dynamic> map, String key) {
  if (!map.containsKey(key) || map[key] == null) return null;
  return _requireStringList(map, key);
}

/// A track row returned by the library endpoints.
///
/// It never contains filesystem paths, root ids or file names. Timestamps
/// are UTC; `toJson` emits ISO-8601 strings ending in `Z` and `fromJson`
/// requires a timezone designator (`Z` or an offset), normalizing to UTC.
class TrackDto {
  const TrackDto({
    required this.trackId,
    required this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.genre,
    this.year,
    this.trackNumber,
    this.discNumber,
    this.durationMs,
    this.sampleRate,
    this.channels,
    this.bitDepth,
    this.coverSha256,
    this.coverMime,
    required this.isMissing,
    required this.addedAt,
    required this.updatedAt,
  });

  final String trackId;
  final String title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? genre;
  final int? year;
  final int? trackNumber;
  final int? discNumber;
  final int? durationMs;
  final int? sampleRate;
  final int? channels;
  final int? bitDepth;

  /// Lowercase 64-hex SHA-256 of the original cover bytes, when present.
  final String? coverSha256;
  final String? coverMime;
  final bool isMissing;
  final DateTime addedAt;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => <String, Object?>{
    'trackId': trackId,
    'title': title,
    'artist': artist,
    'album': album,
    'albumArtist': albumArtist,
    'genre': genre,
    'year': year,
    'trackNumber': trackNumber,
    'discNumber': discNumber,
    'durationMs': durationMs,
    'sampleRate': sampleRate,
    'channels': channels,
    'bitDepth': bitDepth,
    'coverSha256': coverSha256,
    'coverMime': coverMime,
    'isMissing': isMissing,
    'addedAt': _formatTimestamp(addedAt),
    'updatedAt': _formatTimestamp(updatedAt),
  };

  /// Parses a track object; unknown keys are ignored.
  factory TrackDto.fromJson(Object? json) {
    final map = _asObject(json, 'Track');
    return TrackDto(
      trackId: _requireString(map, 'trackId', nonEmpty: true),
      title: _requireString(map, 'title', nonEmpty: true),
      artist: _optionalString(map, 'artist'),
      album: _optionalString(map, 'album'),
      albumArtist: _optionalString(map, 'albumArtist'),
      genre: _optionalString(map, 'genre'),
      year: _optionalInt(map, 'year'),
      trackNumber: _optionalInt(map, 'trackNumber'),
      discNumber: _optionalInt(map, 'discNumber'),
      durationMs: _optionalInt(map, 'durationMs'),
      sampleRate: _optionalInt(map, 'sampleRate'),
      channels: _optionalInt(map, 'channels'),
      bitDepth: _optionalInt(map, 'bitDepth'),
      coverSha256: _optionalCoverSha256(map, 'coverSha256'),
      coverMime: _optionalString(map, 'coverMime'),
      isMissing: _requireBool(map, 'isMissing'),
      addedAt: _requireTimestamp(map, 'addedAt'),
      updatedAt: _requireTimestamp(map, 'updatedAt'),
    );
  }
}

/// Response body of `GET /api/library/tracks` (one keyset page).
///
/// `total` counts every matching track including missing rows and does not
/// depend on the cursor. `anchorIndex` is only set by a `locate` query.
class TrackPageDto {
  const TrackPageDto({
    required this.tracks,
    required this.total,
    this.nextCursor,
    this.previousCursor,
    this.anchorIndex,
  });

  final List<TrackDto> tracks;
  final int total;
  final String? nextCursor;
  final String? previousCursor;
  final int? anchorIndex;

  Map<String, Object?> toJson() => <String, Object?>{
    'tracks': tracks.map((track) => track.toJson()).toList(growable: false),
    'total': total,
    'nextCursor': nextCursor,
    'previousCursor': previousCursor,
    'anchorIndex': anchorIndex,
  };

  /// Parses a track page; unknown keys are ignored.
  factory TrackPageDto.fromJson(Object? json) {
    final map = _asObject(json, 'Track page');
    final rawTracks = map['tracks'];
    if (rawTracks is! List) {
      throw const FormatException('tracks must be a JSON array.');
    }
    final tracks = <TrackDto>[];
    for (final rawTrack in rawTracks) {
      tracks.add(TrackDto.fromJson(rawTrack));
    }
    return TrackPageDto(
      tracks: tracks,
      total: _requireInt(map, 'total', min: 0),
      nextCursor: _optionalString(map, 'nextCursor', nonEmpty: true),
      previousCursor: _optionalString(map, 'previousCursor', nonEmpty: true),
      anchorIndex: _optionalInt(map, 'anchorIndex', min: 0),
    );
  }
}

/// One album group returned in `GET /api/library/albums` (`{"albums":[...]}`).
///
/// A null [album] groups tracks without an album tag. [trackCount] includes
/// missing tracks, matching the PC store.
class AlbumDto {
  const AlbumDto({
    this.album,
    this.albumArtist,
    required this.trackCount,
    this.year,
    this.coverSha256,
    this.coverMime,
  });

  final String? album;
  final String? albumArtist;
  final int trackCount;
  final int? year;
  final String? coverSha256;
  final String? coverMime;

  Map<String, Object?> toJson() => <String, Object?>{
    'album': album,
    'albumArtist': albumArtist,
    'trackCount': trackCount,
    'year': year,
    'coverSha256': coverSha256,
    'coverMime': coverMime,
  };

  /// Parses an album object; unknown keys are ignored.
  factory AlbumDto.fromJson(Object? json) {
    final map = _asObject(json, 'Album');
    return AlbumDto(
      album: _optionalString(map, 'album'),
      albumArtist: _optionalString(map, 'albumArtist'),
      trackCount: _requireInt(map, 'trackCount', min: 0),
      year: _optionalInt(map, 'year'),
      coverSha256: _optionalCoverSha256(map, 'coverSha256'),
      coverMime: _optionalString(map, 'coverMime'),
    );
  }
}

/// Playlist header returned by `GET /api/playlists` (and flattened into
/// [PlaylistDetailDto]).
class PlaylistSummaryDto {
  const PlaylistSummaryDto({
    required this.id,
    required this.name,
    required this.description,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
    required this.trackCount,
  });

  final String id;
  final String name;
  final String description;

  /// Optimistic-concurrency version, starting at 1. The ETag header is
  /// `"<version>"`.
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int trackCount;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'description': description,
    'version': version,
    'createdAt': _formatTimestamp(createdAt),
    'updatedAt': _formatTimestamp(updatedAt),
    'trackCount': trackCount,
  };

  /// Parses a playlist summary; unknown keys are ignored.
  factory PlaylistSummaryDto.fromJson(Object? json) {
    final map = _asObject(json, 'Playlist summary');
    return PlaylistSummaryDto(
      id: _requireString(map, 'id', nonEmpty: true),
      name: _requireString(map, 'name', nonEmpty: true),
      description: _requireString(map, 'description'),
      version: _requireInt(map, 'version', min: 1),
      createdAt: _requireTimestamp(map, 'createdAt'),
      updatedAt: _requireTimestamp(map, 'updatedAt'),
      trackCount: _requireInt(map, 'trackCount', min: 0),
    );
  }
}

/// One membership row of a playlist.
///
/// [position] is zero-based and dense. [track] is `null` when the library has
/// no row for [trackId]; missing files still have a track object with
/// `isMissing = true`.
class PlaylistItemDto {
  const PlaylistItemDto({
    required this.trackId,
    required this.position,
    this.track,
  });

  final String trackId;
  final int position;
  final TrackDto? track;

  Map<String, Object?> toJson() => <String, Object?>{
    'trackId': trackId,
    'position': position,
    'track': track?.toJson(),
  };

  /// Parses a playlist item; unknown keys are ignored.
  factory PlaylistItemDto.fromJson(Object? json) {
    final map = _asObject(json, 'Playlist item');
    final rawTrack = map['track'];
    return PlaylistItemDto(
      trackId: _requireString(map, 'trackId', nonEmpty: true),
      position: _requireInt(map, 'position', min: 0),
      track: rawTrack == null ? null : TrackDto.fromJson(rawTrack),
    );
  }
}

/// Playlist detail returned by create/read/update/delete additions, with the
/// summary fields flattened at the top level plus [items] in position order.
class PlaylistDetailDto {
  const PlaylistDetailDto({
    required this.id,
    required this.name,
    required this.description,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
    required this.trackCount,
    required this.items,
  });

  final String id;
  final String name;
  final String description;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int trackCount;
  final List<PlaylistItemDto> items;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'description': description,
    'version': version,
    'createdAt': _formatTimestamp(createdAt),
    'updatedAt': _formatTimestamp(updatedAt),
    'trackCount': trackCount,
    'items': items.map((item) => item.toJson()).toList(growable: false),
  };

  /// Parses a playlist detail; unknown keys are ignored.
  factory PlaylistDetailDto.fromJson(Object? json) {
    final map = _asObject(json, 'Playlist detail');
    final summary = PlaylistSummaryDto.fromJson(map);
    final rawItems = map['items'];
    if (rawItems is! List) {
      throw const FormatException('items must be a JSON array.');
    }
    final items = <PlaylistItemDto>[];
    for (final rawItem in rawItems) {
      items.add(PlaylistItemDto.fromJson(rawItem));
    }
    return PlaylistDetailDto(
      id: summary.id,
      name: summary.name,
      description: summary.description,
      version: summary.version,
      createdAt: summary.createdAt,
      updatedAt: summary.updatedAt,
      trackCount: summary.trackCount,
      items: items,
    );
  }
}

/// Request body for `POST /api/playlists` (at most 16 KiB).
///
/// Only JSON shape and types are validated here; name/description trimming
/// and length limits, track-id deduplication and existence checks belong to
/// the store. Absent or null optional fields parse as `null` and are omitted
/// from [toJson].
class PlaylistCreateRequest {
  const PlaylistCreateRequest({
    required this.name,
    this.description,
    this.trackIds,
  });

  final String name;
  final String? description;
  final List<String>? trackIds;

  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    if (description != null) 'description': description,
    if (trackIds != null) 'trackIds': trackIds,
  };

  /// Parses a create request; unknown keys are ignored.
  factory PlaylistCreateRequest.fromJson(Object? json) {
    final map = _asObject(json, 'Playlist create request');
    return PlaylistCreateRequest(
      name: _requireString(map, 'name'),
      description: _optionalString(map, 'description'),
      trackIds: _optionalStringList(map, 'trackIds'),
    );
  }
}

/// Request body for `PATCH /api/playlists/<playlistId>`.
///
/// Both [name] and [description] are required strings on the wire (the store
/// validates and trims them). Only shape and types are checked here.
class PlaylistUpdateRequest {
  const PlaylistUpdateRequest({required this.name, required this.description});

  final String name;
  final String description;

  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    'description': description,
  };

  /// Parses an update request; unknown keys are ignored.
  factory PlaylistUpdateRequest.fromJson(Object? json) {
    final map = _asObject(json, 'Playlist update request');
    return PlaylistUpdateRequest(
      name: _requireString(map, 'name'),
      description: _requireString(map, 'description'),
    );
  }
}

/// Request body for `POST /api/playlists/<playlistId>/items` and
/// `POST /api/playlists/<playlistId>/items/remove`.
///
/// [trackIds] is required and must be an array of strings; order and
/// duplicates are preserved for the store to normalize. Only shape and types
/// are checked here.
class PlaylistItemsRequest {
  const PlaylistItemsRequest({required this.trackIds});

  final List<String> trackIds;

  Map<String, Object?> toJson() => <String, Object?>{'trackIds': trackIds};

  /// Parses an items request; unknown keys are ignored.
  factory PlaylistItemsRequest.fromJson(Object? json) {
    final map = _asObject(json, 'Playlist items request');
    return PlaylistItemsRequest(trackIds: _requireStringList(map, 'trackIds'));
  }
}
