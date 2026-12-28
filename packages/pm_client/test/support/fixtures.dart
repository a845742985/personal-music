/// Shared JSON fixtures for the pm_client tests.
library;

final String testToken = 'A' * 43;
final String otherToken = 'B' * 43;

Map<String, Object?> fullTrackJson({
  String trackId = 'trk-1',
  String title = '夜曲',
}) => <String, Object?>{
  'trackId': trackId,
  'title': title,
  'artist': '周杰伦',
  'album': '十一月的萧邦',
  'albumArtist': '周杰伦',
  'genre': 'Pop',
  'year': 2005,
  'trackNumber': 1,
  'discNumber': 1,
  'durationMs': 226000,
  'sampleRate': 44100,
  'channels': 2,
  'bitDepth': 16,
  'coverSha256': 'a' * 64,
  'coverMime': 'image/jpeg',
  'isMissing': false,
  'addedAt': '2026-12-28T10:00:00Z',
  'updatedAt': '2026-12-28T10:00:01.250Z',
};

Map<String, Object?> minimalTrackJson({
  String trackId = 'trk-min',
  String title = 'Minimal',
  bool isMissing = false,
}) => <String, Object?>{
  'trackId': trackId,
  'title': title,
  'isMissing': isMissing,
  'addedAt': '2026-12-28T10:00:00Z',
  'updatedAt': '2026-12-28T10:00:00Z',
};

Map<String, Object?> trackPageJson({
  List<Object?>? tracks,
  int total = 1,
  String? nextCursor,
  String? previousCursor,
  int? anchorIndex,
}) => <String, Object?>{
  'tracks': tracks ?? <Object?>[fullTrackJson()],
  'total': total,
  'nextCursor': nextCursor,
  'previousCursor': previousCursor,
  'anchorIndex': anchorIndex,
};

Map<String, Object?> albumJson({
  String? album = '十一月的萧邦',
  String? albumArtist = '周杰伦',
  int trackCount = 12,
  int? year = 2005,
}) => <String, Object?>{
  'album': album,
  'albumArtist': albumArtist,
  'trackCount': trackCount,
  'year': year,
  'coverSha256': 'a' * 64,
  'coverMime': 'image/jpeg',
};

Map<String, Object?> playlistSummaryJson({
  String id = 'pl-1',
  String name = '跑步',
  String description = '晨跑歌单',
  int version = 2,
  int trackCount = 2,
}) => <String, Object?>{
  'id': id,
  'name': name,
  'description': description,
  'version': version,
  'createdAt': '2026-12-28T11:00:00Z',
  'updatedAt': '2026-12-28T11:30:00Z',
  'trackCount': trackCount,
};

Map<String, Object?> playlistDetailJson({
  String id = 'pl-1',
  String name = '跑步',
  String description = '晨跑歌单',
  int version = 2,
  int? trackCount,
  List<Object?>? items,
}) {
  final list =
      items ??
      <Object?>[
        <String, Object?>{
          'trackId': 'trk-1',
          'position': 0,
          'track': fullTrackJson(),
        },
        <String, Object?>{'trackId': 'trk-gone', 'position': 1, 'track': null},
      ];
  return <String, Object?>{
    ...playlistSummaryJson(
      id: id,
      name: name,
      description: description,
      version: version,
      trackCount: trackCount ?? list.length,
    ),
    'items': list,
  };
}

Map<String, Object?> serverInfoJson({
  bool library = true,
  bool playlists = true,
  int trackCount = 7,
}) => <String, Object?>{
  'service': 'personal-music-pc-core',
  'version': '0.1.0-s3.02',
  'apiVersion': 's3-02',
  'capabilities': <String, Object?>{
    'pairing': true,
    'bearerAuth': true,
    'byteRanges': true,
    'etag': true,
    'upload': false,
    'tagEdit': true,
    'library': library,
    'playlists': playlists,
  },
  'trackCount': trackCount,
};

Map<String, Object?> pairResponseJson({String? token}) => <String, Object?>{
  'token': token ?? testToken,
  'tokenType': 'Bearer',
};
