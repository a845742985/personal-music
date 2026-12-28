/// Protocol metadata shared by the PC core service and its clients.
abstract final class ApiMetadata {
  /// Value of the `service` field in `GET /api/info`.
  static const String serviceName = 'personal-music-pc-core';

  /// Pre-release version of the package implementing this contract.
  static const String serviceVersion = '0.1.0-s3.02';

  /// Contract revision. It changes whenever a wire-visible shape changes.
  ///
  /// `s3-02` adds the library, album, cover, production-stream and playlist
  /// endpoints plus the `library`/`playlists` capabilities. Previous revisions:
  /// `s2-05` (upload and tag-edit contract, semantics unchanged) and `s0-06`
  /// (probe).
  static const String apiVersion = 's3-02';

  /// Authorization scheme used for `GET /api/stream/<trackId>`.
  static const String bearerScheme = 'Bearer';
}

/// Paths of the HTTP endpoints exposed by the PC core service.
abstract final class ApiPaths {
  static const String info = '/api/info';
  static const String pair = '/api/pair';
  static const String streamPrefix = '/api/stream/';

  /// Library endpoints (S3-02).
  static const String libraryTracks = '/api/library/tracks';
  static const String libraryTracksPrefix = '/api/library/tracks/';
  static const String libraryAlbums = '/api/library/albums';

  /// Playlist endpoints (S3-02).
  static const String playlists = '/api/playlists';
  static const String playlistsPrefix = '/api/playlists/';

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

  // Library, production-stream and playlist endpoints (S3-02).

  /// Request-log route templates for the S3-02 endpoints. They never contain
  /// a real track id or playlist id; query strings are never logged.
  static const String streamTemplate = '/api/stream/<trackId>';
  static const String libraryTracksTemplate = '/api/library/tracks';
  static const String libraryTrackTemplate = '/api/library/tracks/<trackId>';
  static const String libraryTrackCoverTemplate =
      '/api/library/tracks/<trackId>/cover';
  static const String libraryAlbumsTemplate = '/api/library/albums';
  static const String playlistsTemplate = '/api/playlists';
  static const String playlistTemplate = '/api/playlists/<playlistId>';
  static const String playlistItemsTemplate =
      '/api/playlists/<playlistId>/items';
  static const String playlistItemsRemoveTemplate =
      '/api/playlists/<playlistId>/items/remove';

  /// Builds the library track path for [trackId], percent-encoding it as one
  /// path segment.
  static String libraryTrack(String trackId) =>
      '$libraryTracksPrefix${Uri.encodeComponent(trackId)}';

  /// Builds the cover path for [trackId]; when [size] is given, appends the
  /// `size` query parameter (the service accepts 128, 256 or 512).
  static String libraryTrackCover(String trackId, {int? size}) {
    final path = '${libraryTrack(trackId)}/cover';
    return size == null ? path : '$path?size=$size';
  }

  /// Builds the playlist path for [playlistId], percent-encoding it as one
  /// path segment.
  static String playlist(String playlistId) =>
      '$playlistsPrefix${Uri.encodeComponent(playlistId)}';

  /// Builds the add-items path for [playlistId].
  static String playlistItems(String playlistId) =>
      '${playlist(playlistId)}/items';

  /// Builds the remove-items path for [playlistId].
  static String playlistItemsRemove(String playlistId) =>
      '${playlist(playlistId)}/items/remove';
}

/// Exact shape of a pairing token: 32 random bytes as unpadded base64url.
///
/// 32 bytes encode to 43 base64url characters without padding.
final RegExp pairingTokenRegExp = RegExp(r'^[A-Za-z0-9_-]{43}$');
