import 'dart:typed_data';

/// Reads audio metadata for [absolutePath]. Implemented by the app layer
/// (for example an FRB adapter); the library scanner owns orchestration.
///
/// When [includeCover] is true the reader should include embedded cover bytes
/// when present. Returning no cover for a changed file clears the old cover.
typedef AudioMetadataReader =
    Future<AudioMetadata> Function(
      String absolutePath, {
      required bool includeCover,
    });

/// Metadata returned for one audio file. Every field is optional because tags
/// and technical properties may be absent; the scanner falls back to the file
/// stem when [title] is null or blank.
class AudioMetadata {
  const AudioMetadata({
    this.title,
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
    this.coverBytes,
    this.coverMime,
  });

  final String? title;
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
  final Uint8List? coverBytes;
  final String? coverMime;
}

/// A manually added library root.
class LibraryRoot {
  const LibraryRoot({
    required this.id,
    required this.path,
    required this.createdAt,
    this.lastScanAt,
    this.kind = 'music',
  });

  final String id;

  /// Normalized absolute directory path.
  final String path;

  final DateTime createdAt;
  final DateTime? lastScanAt;

  /// `'music'` (the default, for manually added library roots) or `'upload'`
  /// for a root that was created only because an upload directory outside
  /// every existing root was chosen. Existing v6 roots migrate as `'music'`.
  final String kind;

  bool get isUploadRoot => kind == libraryRootKindUpload;
}

/// Values stored in `library_roots.kind`.
const String libraryRootKindMusic = 'music';
const String libraryRootKindUpload = 'upload';

/// A track row from the library. [id] is a stable UUID assigned on first scan.
class LibraryTrack {
  const LibraryTrack({
    required this.id,
    required this.rootId,
    required this.relativePath,
    required this.fileName,
    required this.fileSize,
    required this.fileMtimeNs,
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
    this.coverRelPath,
    this.coverMime,
    this.coverSha256,
    required this.isMissing,
    this.missingAt,
    required this.addedAt,
    required this.updatedAt,
    required this.lastSeenAt,
  });

  final String id;
  final String rootId;

  /// Path inside the root, normalized with '/' separators.
  final String relativePath;
  final String fileName;
  final int fileSize;

  /// File modification time in nanoseconds (derived from dart:io microseconds).
  final int fileMtimeNs;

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

  /// Cover file name relative to [LibraryStore.coverCacheDir].
  final String? coverRelPath;
  final String? coverMime;
  final String? coverSha256;

  final bool isMissing;
  final DateTime? missingAt;
  final DateTime addedAt;
  final DateTime updatedAt;
  final DateTime lastSeenAt;
}

/// Result of one scan and an entry in the scan history.
class ScanSummary {
  const ScanSummary({
    required this.id,
    required this.rootId,
    required this.startedAt,
    required this.finishedAt,
    required this.added,
    required this.updated,
    required this.unchanged,
    required this.missing,
    required this.errors,
    this.errorText,
  });

  final String id;
  final String rootId;
  final DateTime startedAt;
  final DateTime finishedAt;
  final int added;
  final int updated;
  final int unchanged;
  final int missing;
  final int errors;

  /// Bounded diagnostic text for per-file failures or an aborted scan.
  final String? errorText;
}

/// Fields that can order the library track list.
enum TrackSortField {
  custom,
  title,
  artist,
  album,
  year,
  duration,
  recentlyAdded,
}

/// Direction of a track sort. Custom order always ascends manual order and
/// ignores this; numeric missing values sort last in both directions.
enum SortDirection { asc, desc }

/// Sort selection for [LibraryStore.queryTracks].
class TrackSort {
  const TrackSort({required this.field, required this.direction});

  final TrackSortField field;
  final SortDirection direction;
}

/// Search and ordering for a track page. A null or blank [search] means no
/// filter.
class TrackQuery {
  const TrackQuery({
    this.search,
    this.sort = const TrackSort(
      field: TrackSortField.custom,
      direction: SortDirection.asc,
    ),
  });

  final String? search;
  final TrackSort sort;
}

/// One page of tracks in view order plus keyset cursors. [anchorIndex] is only
/// set by [LibraryStore.locateTrack].
class TrackPage {
  const TrackPage({
    required this.tracks,
    required this.total,
    this.nextCursor,
    this.previousCursor,
    this.anchorIndex,
  });

  final List<LibraryTrack> tracks;
  final int total;
  final String? nextCursor;
  final String? previousCursor;
  final int? anchorIndex;
}

/// Aggregated album view row. A null [album] groups tracks with no album tag.
class AlbumSummary {
  const AlbumSummary({
    this.album,
    this.albumArtist,
    required this.trackCount,
    this.coverRelPath,
    this.coverMime,
    this.coverSha256,
    this.year,
  });

  final String? album;
  final String? albumArtist;
  final int trackCount;
  final String? coverRelPath;
  final String? coverMime;

  /// SHA-256 of the original cover bytes, when known. Populated by
  /// [LibraryStore.listAlbums] from the selected cover row; optional for
  /// callers that construct summaries by hand (the variant lookup can also
  /// derive the digest from a content-addressed [coverRelPath]).
  final String? coverSha256;
  final int? year;
}

/// All tracks in manual order plus the revision used for optimistic updates.
class ManualOrderSnapshot {
  const ManualOrderSnapshot({
    required this.tracks,
    required this.orderRevision,
  });

  final List<LibraryTrack> tracks;
  final int orderRevision;
}

/// Persisted offline playback state.
///
/// [queueTrackIds] preserves queue order and duplicates; IDs do not have to
/// exist in the library. New databases start with an empty queue,
/// [currentIndex] `-1`, [positionMs] `0`, [playMode] `sequential`, and
/// [volume] `1.0`.
class PlaybackStateRecord {
  const PlaybackStateRecord({
    required List<String> queueTrackIds,
    required this.currentIndex,
    required this.positionMs,
    required this.playMode,
    required this.volume,
  }) : _queueTrackIds = queueTrackIds;

  final List<String> _queueTrackIds;

  /// Queue track IDs in play order.
  ///
  /// The returned list is unmodifiable and is not backed by the record's
  /// internal list, so callers cannot mutate the record through it.
  List<String> get queueTrackIds => List<String>.unmodifiable(_queueTrackIds);

  final int currentIndex;
  final int positionMs;
  final String playMode;
  final double volume;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PlaybackStateRecord &&
        other.currentIndex == currentIndex &&
        other.positionMs == positionMs &&
        other.playMode == playMode &&
        other.volume == volume &&
        _stringListsEqual(other._queueTrackIds, _queueTrackIds);
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(_queueTrackIds),
    currentIndex,
    positionMs,
    playMode,
    volume,
  );

  @override
  String toString() {
    return 'PlaybackStateRecord(queueTrackIds: $_queueTrackIds, '
        'currentIndex: $currentIndex, positionMs: $positionMs, '
        'playMode: $playMode, volume: $volume)';
  }
}

bool _stringListsEqual(List<String> a, List<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var index = 0; index < a.length; index++) {
    if (a[index] != b[index]) return false;
  }
  return true;
}

/// Summary row for a playlist. [trackCount] counts every member row, including
/// tracks whose files are missing or whose library row is absent.
class PlaylistSummary {
  const PlaylistSummary({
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

  /// Optimistic-concurrency version. Starts at 1 and increases by one for
  /// every successful mutation that changes playlist data.
  final int version;

  final DateTime createdAt;
  final DateTime updatedAt;
  final int trackCount;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PlaylistSummary &&
        other.id == id &&
        other.name == name &&
        other.description == description &&
        other.version == version &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt &&
        other.trackCount == trackCount;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    description,
    version,
    createdAt,
    updatedAt,
    trackCount,
  );

  @override
  String toString() {
    return 'PlaylistSummary(id: $id, name: $name, description: $description, '
        'version: $version, createdAt: $createdAt, updatedAt: $updatedAt, '
        'trackCount: $trackCount)';
  }
}

/// One membership row of a playlist. [position] is zero-based and dense
/// (`0..trackCount - 1`). [track] is null when the library has no row for
/// [trackId]; missing files still have a row with `isMissing = true` and are
/// joined normally.
class PlaylistItem {
  const PlaylistItem({
    required this.trackId,
    required this.position,
    this.track,
  });

  final String trackId;
  final int position;
  final LibraryTrack? track;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PlaylistItem ||
        other.trackId != trackId ||
        other.position != position) {
      return false;
    }
    final otherTrack = other.track;
    final thisTrack = track;
    if (identical(thisTrack, otherTrack)) return true;
    if (thisTrack == null || otherTrack == null) return false;
    return _libraryTracksEqual(thisTrack, otherTrack);
  }

  @override
  int get hashCode => Object.hash(
    trackId,
    position,
    track == null ? null : _libraryTrackHash(track!),
  );

  @override
  String toString() {
    return 'PlaylistItem(trackId: $trackId, position: $position, '
        'track: ${track?.id})';
  }
}

/// A playlist with its members in position order.
///
/// The constructor is `const` for consistency with the other record types, so
/// the list passed to it is kept by reference; callers must not mutate that
/// list after construction. [items] always returns a fresh unmodifiable view.
class PlaylistDetail {
  const PlaylistDetail({
    required this.playlist,
    required List<PlaylistItem> items,
  }) : _items = items;

  final PlaylistSummary playlist;
  final List<PlaylistItem> _items;

  /// Members ordered by position.
  ///
  /// The returned list is unmodifiable and is not backed by the detail's
  /// internal list, so callers cannot mutate the detail through it.
  List<PlaylistItem> get items => List<PlaylistItem>.unmodifiable(_items);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PlaylistDetail || other.playlist != playlist) return false;
    return _playlistItemsEqual(other._items, _items);
  }

  @override
  int get hashCode => Object.hash(playlist, Object.hashAll(_items));

  @override
  String toString() => 'PlaylistDetail(playlist: $playlist, items: $_items)';
}

bool _libraryTracksEqual(LibraryTrack a, LibraryTrack b) {
  if (identical(a, b)) return true;
  return a.id == b.id &&
      a.rootId == b.rootId &&
      a.relativePath == b.relativePath &&
      a.fileName == b.fileName &&
      a.fileSize == b.fileSize &&
      a.fileMtimeNs == b.fileMtimeNs &&
      a.title == b.title &&
      a.artist == b.artist &&
      a.album == b.album &&
      a.albumArtist == b.albumArtist &&
      a.genre == b.genre &&
      a.year == b.year &&
      a.trackNumber == b.trackNumber &&
      a.discNumber == b.discNumber &&
      a.durationMs == b.durationMs &&
      a.sampleRate == b.sampleRate &&
      a.channels == b.channels &&
      a.bitDepth == b.bitDepth &&
      a.coverRelPath == b.coverRelPath &&
      a.coverMime == b.coverMime &&
      a.coverSha256 == b.coverSha256 &&
      a.isMissing == b.isMissing &&
      a.missingAt == b.missingAt &&
      a.addedAt == b.addedAt &&
      a.updatedAt == b.updatedAt &&
      a.lastSeenAt == b.lastSeenAt;
}

int _libraryTrackHash(LibraryTrack track) {
  return Object.hashAll(<Object?>[
    track.id,
    track.rootId,
    track.relativePath,
    track.fileName,
    track.fileSize,
    track.fileMtimeNs,
    track.title,
    track.artist,
    track.album,
    track.albumArtist,
    track.genre,
    track.year,
    track.trackNumber,
    track.discNumber,
    track.durationMs,
    track.sampleRate,
    track.channels,
    track.bitDepth,
    track.coverRelPath,
    track.coverMime,
    track.coverSha256,
    track.isMissing,
    track.missingAt,
    track.addedAt,
    track.updatedAt,
    track.lastSeenAt,
  ]);
}

bool _playlistItemsEqual(List<PlaylistItem> a, List<PlaylistItem> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var index = 0; index < a.length; index++) {
    if (a[index] != b[index]) return false;
  }
  return true;
}
