import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;

import 'app_database.dart';
import 'cover_cache.dart';
import 'errors.dart';
import 'ids.dart';
import 'models.dart';
import 'sort_keys.dart';

/// Maximum length of a stored scan error text.
const int maxScanErrorTextLength = 4000;

/// Audio extensions accepted by library scans (case-insensitive).
///
/// `.ape` and `.opus` are decoded by the product's FFmpeg sidecar. `.ogg` is
/// intentionally **not** accepted: the sidecar only decodes Ogg Opus, so
/// scanning generic `.ogg` files would ingest Ogg Vorbis entries that cannot
/// be played. Ogg Opus files should use the `.opus` extension.
const Set<String> _supportedAudioExtensions = <String>{
  '.mp3',
  '.flac',
  '.wav',
  '.ape',
  '.opus',
};
const Set<String> _supportedPlayModes = <String>{
  'sequential',
  'repeatAll',
  'repeatOne',
  'shuffle',
};

/// Maximum playlist name length after trimming, in Dart [String.length]
/// units (the same measure the PC UI uses).
const int maxPlaylistNameLength = 60;

/// Maximum playlist description length after trimming, in Dart
/// [String.length] units.
const int maxPlaylistDescriptionLength = 300;

const String _searchLikePredicate = r"search_text LIKE ? ESCAPE '\'";

/// Library storage, manual scanning, and cover cache orchestration.
///
/// The store is the single writer for the [AppDatabase]. Mutating operations
/// (adding roots and scanning) are serialized in call order; queries may run at
/// any time. There are no timers or file watchers: scans happen only when the
/// caller invokes [rescanRoot] or [rescanAll].
class LibraryStore {
  LibraryStore._(this._db, this._coverCache);

  /// Opens (and, when needed, creates) a persistent database at [databasePath]
  /// and a cover cache directory at [coverCacheDir].
  static Future<LibraryStore> open({
    required String databasePath,
    required String coverCacheDir,
  }) async {
    final databaseFile = File(p.normalize(p.absolute(databasePath)));
    await databaseFile.parent.create(recursive: true);
    final coverCache = CoverCache(coverCacheDir);
    return LibraryStore._(
      AppDatabase(NativeDatabase(databaseFile)),
      coverCache,
    );
  }

  /// Opens an in-memory database for tests or ephemeral use. [coverCacheDir]
  /// is still a real directory for cover files.
  static Future<LibraryStore> openInMemory({
    required String coverCacheDir,
  }) async {
    final coverCache = CoverCache(coverCacheDir);
    return LibraryStore._(AppDatabase(NativeDatabase.memory()), coverCache);
  }

  final AppDatabase _db;
  final CoverCache _coverCache;
  Future<void> _serialTail = Future<void>.value();
  late final List<int> _cursorSecret = _newCursorSecret();

  /// Absolute path of the directory holding content-addressed cover files.
  String get coverCacheDir => _coverCache.directoryPath;

  /// Absolute path of the cached cover for [track], or null when it has none.
  ///
  /// With [size] null the original content-addressed cover is returned. With
  /// [size] 128, 256, or 512 the derived JPEG variant is returned when it
  /// exists on disk; otherwise (unsupported size, undecodable cover, or a
  /// variant that has not been generated) the original path is returned.
  ///
  /// A `coverRelPath` that is not a single safe file name (contains a path
  /// separator, `..`, a drive/colon prefix, or an absolute path) yields null;
  /// no file outside the cover cache directory is ever returned.
  String? coverFilePath(LibraryTrack track, {int? size}) =>
      _coverPathFor(track.coverRelPath, track.coverSha256, size);

  /// Absolute path of the cached cover for [album], or null when it has none.
  ///
  /// Mirrors [coverFilePath]: null [size] returns the original cover; 128, 256,
  /// or 512 returns the derived JPEG variant when present, otherwise the
  /// original. The source digest comes from [AlbumSummary.coverSha256] when
  /// present or is derived from a content-addressed `<sha256>.<ext>`
  /// [AlbumSummary.coverRelPath]; legacy non-content-addressed names fall back
  /// to the original. Invalid/unsafe relative paths yield null.
  String? albumCoverFilePath(AlbumSummary album, {int? size}) =>
      _coverPathFor(album.coverRelPath, album.coverSha256, size);

  String? _coverPathFor(String? relativePath, String? coverSha256, int? size) {
    if (relativePath == null || !CoverCache.isSafeCoverFileName(relativePath)) {
      return null;
    }
    final originalPath = _coverCache.pathFor(relativePath);
    if (size == null) return originalPath;
    final variantRelativePath = CoverCache.variantRelativePathForCover(
      relativePath,
      coverSha256,
      size,
    );
    if (variantRelativePath == null) return originalPath;
    final variantPath = _coverCache.pathFor(variantRelativePath);
    return File(variantPath).existsSync() ? variantPath : originalPath;
  }

  /// Deletes cache files that are no longer referenced by any track row and
  /// returns the number of files deleted.
  ///
  /// The protected set is built from every current `tracks` row (including
  /// rows marked missing): each non-empty `cover_rel_path` plus, for
  /// content-addressed covers, all of its 128/256/512 variants. Therefore a
  /// shared cover stays intact while any other track still references it.
  /// Every other top-level regular file in the cover cache directory,
  /// including stale `.part` temporary files, is removed best-effort. The
  /// call shares the serial queue with scans and writes and never modifies
  /// the database.
  Future<int> pruneUnreferencedCovers() {
    return _serialized(() async {
      final rows = await _db
          .customSelect(
            'SELECT cover_rel_path, cover_sha256 FROM tracks '
            'WHERE cover_rel_path IS NOT NULL',
          )
          .get();
      final protectedNames = <String>{};
      for (final row in rows) {
        final relativePath = row.data['cover_rel_path'] as String?;
        if (relativePath == null || relativePath.isEmpty) continue;
        protectedNames.add(p.posix.basename(relativePath).toLowerCase());
        final sha = CoverCache.sourceSha256(
          row.data['cover_sha256'] as String?,
          relativePath,
        );
        if (sha == null) continue;
        for (final size in coverVariantSizes) {
          protectedNames.add(
            CoverCache.variantRelativePath(sha, size).toLowerCase(),
          );
        }
      }

      var deleted = 0;
      await for (final entity in Directory(
        coverCacheDir,
      ).list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path).toLowerCase();
        if (protectedNames.contains(name)) continue;
        try {
          await entity.delete();
          deleted++;
        } on FileSystemException {
          // Best-effort: another process may hold or already have removed it.
        }
      }
      return deleted;
    });
  }

  /// Waits for queued mutations and closes the database. Do not use the store
  /// after this completes.
  Future<void> close() async {
    await _serialTail;
    await _db.close();
  }

  /// Adds a normalized, existing directory as a root. Does not scan it.
  ///
  /// Duplicate roots and roots nested in either direction are rejected
  /// ([LibraryErrorCode.duplicateRoot], [LibraryErrorCode.nestedRoot]).
  /// Path comparison is case-insensitive on Windows.
  Future<LibraryRoot> addRoot(String path) {
    return _serialized(() => _addRoot(path));
  }

  /// Lists roots ordered by normalized path.
  Future<List<LibraryRoot>> listRoots() async {
    final rows = await (_db.select(
      _db.libraryRoots,
    )..orderBy([(t) => OrderingTerm.asc(t.path)])).get();
    return rows.map(_mapRoot).toList(growable: false);
  }

  /// Manually scans [rootId] with [metadataReader].
  ///
  /// New and size/mtime-changed files are passed to the reader with
  /// `includeCover: true`; unchanged files skip the reader. Removed files keep
  /// their row, ID, and metadata with `isMissing = true`. A failure for one
  /// file is counted and recorded without aborting the scan.
  Future<ScanSummary> rescanRoot(
    String rootId,
    AudioMetadataReader metadataReader,
  ) {
    return _serialized(() => _rescanRoot(rootId, metadataReader));
  }

  /// Manually scans every root in normalized-path order.
  ///
  /// Roots are scanned sequentially. A fatal failure aborts the remaining roots
  /// and is rethrown; completed roots keep their recorded scan runs.
  Future<List<ScanSummary>> rescanAll(AudioMetadataReader metadataReader) {
    return _serialized(() async {
      final roots = await (_db.select(
        _db.libraryRoots,
      )..orderBy([(t) => OrderingTerm.asc(t.path)])).get();
      final summaries = <ScanSummary>[];
      for (final root in roots) {
        summaries.add(await _rescanRoot(root.id, metadataReader));
      }
      return summaries;
    });
  }

  /// Lists all tracks, including rows currently marked as missing, ordered by
  /// root id and relative path.
  Future<List<LibraryTrack>> listTracks() async {
    final rows =
        await (_db.select(_db.tracks)..orderBy([
              (t) => OrderingTerm.asc(t.rootId),
              (t) => OrderingTerm.asc(t.relativePath),
            ]))
            .get();
    return rows.map(_mapTrack).toList(growable: false);
  }

  /// Looks up one track by its stable ID, or returns null when unknown.
  Future<LibraryTrack?> getTrack(String trackId) async {
    final row = await (_db.select(
      _db.tracks,
    )..where((t) => t.id.equals(trackId))).getSingleOrNull();
    return row == null ? null : _mapTrack(row);
  }

  /// Returns a page of tracks matching [query] in view order.
  ///
  /// [limit] is clamped to 1..200. A cursor is an opaque signed token scoped
  /// to this store and to the same normalized search, sort field, and
  /// direction. Malformed, tampered, or mismatched cursors throw
  /// [LibraryException] with [LibraryErrorCode.invalidCursor].
  ///
  /// Passing [backward] true with a cursor returns the rows immediately before
  /// that position (still in view order). A null cursor always starts at the
  /// first row, even when [backward] is true.
  Future<TrackPage> queryTracks({
    required TrackQuery query,
    int limit = 50,
    String? cursor,
    bool backward = false,
  }) async {
    final spec = _QuerySpec.forQuery(query);
    final pageLimit = _clampLimit(limit);
    final boundary = cursor == null ? null : _decodeCursor(cursor, spec);
    final total = await _countMatching(spec);

    if (boundary != null && backward) {
      final fetched = await _fetchTracks(
        spec,
        boundary: boundary,
        after: false,
        reverse: true,
        limit: pageLimit + 1,
      );
      final hasMoreBefore = fetched.length > pageLimit;
      final nearest = fetched.take(pageLimit).toList(growable: false);
      final pageRows = nearest.reversed.toList(growable: false);
      if (pageRows.isEmpty) {
        return TrackPage(tracks: const <LibraryTrack>[], total: total);
      }
      final firstPosition = _positionOf(pageRows.first, spec);
      final lastPosition = _positionOf(pageRows.last, spec);
      final previousCursor = hasMoreBefore
          ? _encodeCursor(spec, firstPosition)
          : null;
      final nextCursor = await _existsBeyond(spec, lastPosition, after: true)
          ? _encodeCursor(spec, lastPosition)
          : null;
      return TrackPage(
        tracks: pageRows.map(_mapTrack).toList(growable: false),
        total: total,
        nextCursor: nextCursor,
        previousCursor: previousCursor,
      );
    }

    final fetched = await _fetchTracks(
      spec,
      boundary: boundary,
      after: true,
      reverse: false,
      limit: pageLimit + 1,
    );
    final hasMoreAfter = fetched.length > pageLimit;
    final pageRows = fetched.take(pageLimit).toList(growable: false);
    if (pageRows.isEmpty) {
      return TrackPage(tracks: const <LibraryTrack>[], total: total);
    }
    final firstPosition = _positionOf(pageRows.first, spec);
    final lastPosition = _positionOf(pageRows.last, spec);
    final previousCursor =
        await _existsBeyond(spec, firstPosition, after: false)
        ? _encodeCursor(spec, firstPosition)
        : null;
    final nextCursor = hasMoreAfter ? _encodeCursor(spec, lastPosition) : null;
    return TrackPage(
      tracks: pageRows.map(_mapTrack).toList(growable: false),
      total: total,
      nextCursor: nextCursor,
      previousCursor: previousCursor,
    );
  }

  /// Returns a page around [trackId] in the view defined by [query].
  ///
  /// If the track exists and matches the query's search, the page contains it
  /// at [TrackPage.anchorIndex], preferring `(limit - 1) ~/ 2` rows before it
  /// and filling any remaining capacity from both sides. If the track is
  /// unknown or excluded by the search, the result is empty with
  /// [TrackPage.anchorIndex] and both cursors null, while [TrackPage.total] is
  /// still the number of matching tracks.
  Future<TrackPage> locateTrack({
    required String trackId,
    required TrackQuery query,
    int limit = 50,
  }) async {
    final spec = _QuerySpec.forQuery(query);
    final pageLimit = _clampLimit(limit);
    final total = await _countMatching(spec);
    final target = await _getTrackRow(trackId);
    if (target == null || !_matchesSearch(target, spec.normalizedSearch)) {
      return TrackPage(tracks: const <LibraryTrack>[], total: total);
    }

    final targetPosition = _positionOf(target, spec);
    final fetchLimit = pageLimit - 1;
    final List<TrackRow> beforeRows;
    final List<TrackRow> afterRows;
    if (fetchLimit > 0) {
      final fetchedBefore = await _fetchTracks(
        spec,
        boundary: targetPosition,
        after: false,
        reverse: true,
        limit: fetchLimit,
      );
      beforeRows = fetchedBefore.reversed.toList(growable: false);
      afterRows = await _fetchTracks(
        spec,
        boundary: targetPosition,
        after: true,
        reverse: false,
        limit: fetchLimit,
      );
    } else {
      beforeRows = const <TrackRow>[];
      afterRows = const <TrackRow>[];
    }

    var takeBefore = min((pageLimit - 1) ~/ 2, beforeRows.length);
    var takeAfter = min(pageLimit - 1 - takeBefore, afterRows.length);
    final unfilled = pageLimit - 1 - takeBefore - takeAfter;
    if (unfilled > 0) {
      takeBefore += min(unfilled, beforeRows.length - takeBefore);
      final remaining = pageLimit - 1 - takeBefore - takeAfter;
      if (remaining > 0) {
        takeAfter += min(remaining, afterRows.length - takeAfter);
      }
    }

    final pageRows = <TrackRow>[
      ...beforeRows.sublist(beforeRows.length - takeBefore),
      target,
      ...afterRows.take(takeAfter),
    ];
    final firstPosition = _positionOf(pageRows.first, spec);
    final lastPosition = _positionOf(pageRows.last, spec);
    final previousCursor =
        await _existsBeyond(spec, firstPosition, after: false)
        ? _encodeCursor(spec, firstPosition)
        : null;
    final nextCursor = await _existsBeyond(spec, lastPosition, after: true)
        ? _encodeCursor(spec, lastPosition)
        : null;
    return TrackPage(
      tracks: pageRows.map(_mapTrack).toList(growable: false),
      total: total,
      nextCursor: nextCursor,
      previousCursor: previousCursor,
      anchorIndex: takeBefore,
    );
  }

  /// Counts tracks matching [search], including rows marked missing.
  Future<int> countTracks({String? search}) {
    return _countNormalizedSearch(_normalizeSearchQuery(search));
  }

  /// Aggregates tracks by (album, albumArtist), including missing tracks.
  ///
  /// Empty album/albumArtist strings are treated like null. Rows are ordered
  /// by normalized album key, null album last; ties use normalized album
  /// artist (null last), raw labels, and first manual-order position. The
  /// cover and year come from the first track with a non-null value in manual
  /// order.
  Future<List<AlbumSummary>> listAlbums() async {
    final rows = await _db
        .customSelect(
          'SELECT album, album_artist, cover_rel_path, cover_mime, '
          'cover_sha256, year, manual_rank, id FROM tracks '
          'ORDER BY manual_rank ASC, id ASC',
        )
        .get();
    final groups = <(String?, String?), _AlbumAccumulator>{};
    for (final row in rows) {
      final data = row.data;
      final rawAlbum = data['album'] as String?;
      final rawAlbumArtist = data['album_artist'] as String?;
      final album = rawAlbum == null || rawAlbum.isEmpty ? null : rawAlbum;
      final albumArtist = rawAlbumArtist == null || rawAlbumArtist.isEmpty
          ? null
          : rawAlbumArtist;
      final key = (album, albumArtist);
      final group = groups.putIfAbsent(
        key,
        () => _AlbumAccumulator(
          album: album,
          albumArtist: albumArtist,
          firstManualRank: data['manual_rank'] as int,
          firstId: data['id'] as String,
        ),
      );
      group.add(
        coverRelPath: data['cover_rel_path'] as String?,
        coverMime: data['cover_mime'] as String?,
        coverSha256: data['cover_sha256'] as String?,
        year: data['year'] as int?,
      );
    }
    final ordered = groups.values.toList()..sort(_compareAlbumGroups);
    return ordered.map((group) => group.toSummary()).toList(growable: false);
  }

  /// Returns every track (including missing rows) in manual order plus the
  /// current order revision. Intended for editing mode.
  Future<ManualOrderSnapshot> loadManualOrder() {
    return _serialized(() async {
      final rows =
          await (_db.select(_db.tracks)..orderBy([
                (t) => OrderingTerm.asc(t.manualRank),
                (t) => OrderingTerm.asc(t.id),
              ]))
              .get();
      final revision = await _readOrderRevision();
      return ManualOrderSnapshot(
        tracks: rows.map(_mapTrack).toList(growable: false),
        orderRevision: revision,
      );
    });
  }

  /// Saves [orderedTrackIds] as the new manual order and returns the new
  /// revision.
  ///
  /// Validation (duplicate/unknown IDs -> [LibraryErrorCode.invalidOrder])
  /// happens before the revision check ([LibraryErrorCode.orderConflict]).
  /// Both failures leave the database unchanged. Current tracks omitted from
  /// [orderedTrackIds] (for example tracks added by a scan after the draft was
  /// loaded) are appended in their existing manual order. Scans do not change
  /// the order revision.
  Future<int> saveManualOrder({
    required List<String> orderedTrackIds,
    required int expectedOrderRevision,
  }) {
    return _serialized(() async {
      final rows =
          await (_db.select(_db.tracks)..orderBy([
                (t) => OrderingTerm.asc(t.manualRank),
                (t) => OrderingTerm.asc(t.id),
              ]))
              .get();
      if (orderedTrackIds.toSet().length != orderedTrackIds.length) {
        throw const LibraryException(
          'Manual order contains duplicate track IDs.',
          code: LibraryErrorCode.invalidOrder,
        );
      }
      final knownIds = <String>{for (final row in rows) row.id};
      for (final id in orderedTrackIds) {
        if (!knownIds.contains(id)) {
          throw const LibraryException(
            'Manual order references an unknown track ID.',
            code: LibraryErrorCode.invalidOrder,
          );
        }
      }
      final currentRevision = await _readOrderRevision();
      if (currentRevision != expectedOrderRevision) {
        throw const LibraryException(
          'Manual order revision is stale.',
          code: LibraryErrorCode.orderConflict,
        );
      }
      final included = orderedTrackIds.toSet();
      final finalOrder = <String>[
        ...orderedTrackIds,
        for (final row in rows)
          if (!included.contains(row.id)) row.id,
      ];
      final nextRevision = currentRevision + 1;
      final writtenAt = _now();
      await _db.transaction(() async {
        for (var index = 0; index < finalOrder.length; index++) {
          await (_db.update(_db.tracks)
                ..where((t) => t.id.equals(finalOrder[index])))
              .write(TracksCompanion(manualRank: Value(index + 1)));
        }
        await (_db.update(
          _db.libraryState,
        )..where((t) => t.id.equals(1))).write(
          LibraryStateCompanion(
            orderRevision: Value(nextRevision),
            updatedAt: Value(writtenAt),
          ),
        );
      });
      return nextRevision;
    });
  }

  /// Loads the persisted offline playback state.
  ///
  /// New and migrated databases contain a default row: an empty queue,
  /// `currentIndex = -1`, `positionMs = 0`, `playMode = sequential`, and
  /// `volume = 1.0`. Corrupt or invalid stored values throw [LibraryException]
  /// with [LibraryErrorCode.invalidPlaybackState]; the message never echoes
  /// stored data. Loads share the mutation queue, so a load observes every
  /// save started before it.
  Future<PlaybackStateRecord> loadPlaybackState() {
    return _serialized(_loadPlaybackState);
  }

  /// Persists [state] as the singleton playback state.
  ///
  /// Every queue track ID must be a non-empty string; duplicates and IDs not
  /// present in the library are allowed. An empty queue requires
  /// `currentIndex == -1`; a non-empty queue requires an index in
  /// `0..length - 1`. `positionMs` must be non-negative, `volume` must be
  /// finite and within `0.0..1.0`, and `playMode` must be one of
  /// `sequential`, `repeatAll`, `repeatOne`, or `shuffle`. Invalid input
  /// throws [LibraryException] with [LibraryErrorCode.invalidPlaybackState]
  /// and writes nothing.
  ///
  /// Saves share the serial mutation queue, so consecutive saves are applied
  /// in call order (last writer wins). Saving never modifies tracks, scans,
  /// manual order, or the order revision.
  Future<void> savePlaybackState(PlaybackStateRecord state) {
    return _serialized(() async {
      final validated = _validatePlaybackState(
        queueTrackIds: state.queueTrackIds,
        currentIndex: state.currentIndex,
        positionMs: state.positionMs,
        playMode: state.playMode,
        volume: state.volume,
      );
      final queueJson = jsonEncode(validated.queueTrackIds);
      await _db.transaction(() async {
        await _db
            .into(_db.playbackStates)
            .insertOnConflictUpdate(
              PlaybackStateRow(
                id: 1,
                queueJson: queueJson,
                currentIndex: validated.currentIndex,
                positionMs: validated.positionMs,
                playMode: validated.playMode,
                volume: validated.volume,
                updatedAt: _now(),
              ),
            );
      });
    });
  }

  /// Lists playlists in creation order: `createdAt` ascending, with insertion
  /// order (SQLite rowid) as the tie-break for equal timestamps.
  ///
  /// [PlaylistSummary.trackCount] counts all member rows, including tracks
  /// whose files are missing.
  Future<List<PlaylistSummary>> listPlaylists() {
    return _serialized(_listPlaylists);
  }

  /// Loads [playlistId] with its members ordered by position, or returns null
  /// when the playlist does not exist.
  ///
  /// Missing files are joined normally (`LibraryTrack.isMissing`); an item
  /// whose library row is absent has `track == null`. Reads share the mutation
  /// queue, so a read observes every write started before it.
  Future<PlaylistDetail?> getPlaylist(String playlistId) {
    return _serialized(() => _readPlaylistDetail(playlistId));
  }

  /// Creates a playlist with an optional ordered snapshot of [trackIds].
  ///
  /// The request ID is trimmed and must not be empty. Creation is idempotent
  /// per request ID: when a playlist with the same stored request ID already
  /// exists, its current detail is returned unchanged, without validating or
  /// applying this call's name, description, or track IDs. Removing the
  /// playlist also removes the mapping, so a later call with the same request
  /// ID creates a new playlist.
  ///
  /// Otherwise the name is trimmed (1..[maxPlaylistNameLength] characters), the
  /// description is trimmed (0..[maxPlaylistDescriptionLength] characters),
  /// and [trackIds] are deduplicated keeping the first occurrence and must all
  /// exist in the library. Positions become `0..N-1`. Invalid input throws
  /// [LibraryErrorCode.invalidPlaylist] and writes nothing.
  Future<PlaylistDetail> createPlaylist({
    required String requestId,
    required String name,
    String description = '',
    List<String> trackIds = const <String>[],
  }) {
    return _serialized(() async {
      final normalizedRequestId = requestId.trim();
      if (normalizedRequestId.isEmpty) {
        throw const LibraryException(
          'Playlist request ID must not be empty.',
          code: LibraryErrorCode.invalidPlaylist,
        );
      }
      return _db.transaction(() async {
        final existing =
            await (_db.select(_db.playlists)
                  ..where((t) => t.createRequestId.equals(normalizedRequestId)))
                .getSingleOrNull();
        if (existing != null) {
          return (await _readPlaylistDetail(existing.id))!;
        }
        final trimmedName = _validatePlaylistName(name);
        final trimmedDescription = _validatePlaylistDescription(description);
        final orderedTrackIds = _normalizePlaylistTrackIds(trackIds);
        await _requireKnownPlaylistTrackIds(orderedTrackIds);
        final id = generateUuidV4();
        final now = _now();
        await _db
            .into(_db.playlists)
            .insert(
              PlaylistRow(
                id: id,
                name: trimmedName,
                description: trimmedDescription,
                version: 1,
                createRequestId: normalizedRequestId,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await _replacePlaylistItems(id, orderedTrackIds);
        return (await _readPlaylistDetail(id))!;
      });
    });
  }

  /// Updates a playlist's name and description.
  ///
  /// The name and description are validated and trimmed first (invalid input
  /// wins over a missing playlist or stale version and throws
  /// [LibraryErrorCode.invalidPlaylist]). An unknown playlist throws
  /// [LibraryErrorCode.playlistNotFound]; a version other than
  /// [expectedVersion] throws [LibraryErrorCode.playlistConflict]. On success
  /// the version increases by one, `updatedAt` is refreshed, and the members
  /// are left untouched.
  Future<PlaylistDetail> updatePlaylistInfo({
    required String playlistId,
    required int expectedVersion,
    required String name,
    required String description,
  }) {
    return _serialized(() {
      return _db.transaction(() async {
        final trimmedName = _validatePlaylistName(name);
        final trimmedDescription = _validatePlaylistDescription(description);
        final row = await _requirePlaylistRow(playlistId);
        _checkPlaylistVersion(row, expectedVersion);
        await (_db.update(
          _db.playlists,
        )..where((t) => t.id.equals(playlistId))).write(
          PlaylistsCompanion(
            name: Value(trimmedName),
            description: Value(trimmedDescription),
            version: Value(row.version + 1),
            updatedAt: Value(_now()),
          ),
        );
        return (await _readPlaylistDetail(playlistId))!;
      });
    });
  }

  /// Appends [trackIds] in input order, skipping IDs already in the playlist.
  ///
  /// Every ID must be a non-empty string naming a known track; invalid or
  /// unknown IDs throw [LibraryErrorCode.invalidPlaylist] before the playlist
  /// and version checks. Duplicate input IDs are deduplicated to their first
  /// occurrence. An unknown playlist throws [LibraryErrorCode.playlistNotFound]
  /// and a version other than [expectedVersion] throws
  /// [LibraryErrorCode.playlistConflict]. Only when at least one ID is appended
  /// does the version increase by one and the members get rewritten to dense
  /// positions `0..N-1`; otherwise the current detail is returned unchanged.
  Future<PlaylistDetail> addPlaylistTracks({
    required String playlistId,
    required int expectedVersion,
    required List<String> trackIds,
  }) {
    return _serialized(() {
      return _db.transaction(() async {
        final requestedIds = _normalizePlaylistTrackIds(trackIds);
        await _requireKnownPlaylistTrackIds(requestedIds);
        final row = await _requirePlaylistRow(playlistId);
        _checkPlaylistVersion(row, expectedVersion);
        final orderedIds = <String>[
          for (final item in await _readPlaylistItems(playlistId)) item.trackId,
        ];
        final present = orderedIds.toSet();
        final appended = <String>[
          for (final trackId in requestedIds)
            if (!present.contains(trackId)) trackId,
        ];
        if (appended.isEmpty) {
          return (await _readPlaylistDetail(playlistId))!;
        }
        orderedIds.addAll(appended);
        await _replacePlaylistItems(playlistId, orderedIds);
        await _bumpPlaylistVersion(playlistId, row.version + 1);
        return (await _readPlaylistDetail(playlistId))!;
      });
    });
  }

  /// Removes the listed [trackIds] and compacts positions to `0..N-1`.
  ///
  /// Every ID must be a non-empty string; IDs do not need to exist in the
  /// library or in the playlist. Invalid IDs throw
  /// [LibraryErrorCode.invalidPlaylist] before the playlist and version checks.
  /// An unknown playlist throws [LibraryErrorCode.playlistNotFound] and a
  /// version other than [expectedVersion] throws
  /// [LibraryErrorCode.playlistConflict]. Only present IDs (at most one row per
  /// ID) are removed, and only when at least one was present does the version
  /// increase by one; otherwise the current detail is returned unchanged.
  /// Tracks, files, playlists other than this one, and the playback queue are
  /// never modified.
  Future<PlaylistDetail> removePlaylistTracks({
    required String playlistId,
    required int expectedVersion,
    required List<String> trackIds,
  }) {
    return _serialized(() {
      return _db.transaction(() async {
        final removalIds = _normalizePlaylistTrackIds(trackIds).toSet();
        final row = await _requirePlaylistRow(playlistId);
        _checkPlaylistVersion(row, expectedVersion);
        final orderedIds = <String>[
          for (final item in await _readPlaylistItems(playlistId)) item.trackId,
        ];
        final kept = <String>[
          for (final trackId in orderedIds)
            if (!removalIds.contains(trackId)) trackId,
        ];
        if (kept.length == orderedIds.length) {
          return (await _readPlaylistDetail(playlistId))!;
        }
        await _replacePlaylistItems(playlistId, kept);
        await _bumpPlaylistVersion(playlistId, row.version + 1);
        return (await _readPlaylistDetail(playlistId))!;
      });
    });
  }

  /// Re-inserts [trackId] at [position] (used by UI undo after a removal).
  ///
  /// [trackId] must be a non-empty string and [position] must not be negative;
  /// otherwise [LibraryErrorCode.invalidPlaylist] is thrown before the playlist
  /// and version checks. An unknown playlist throws
  /// [LibraryErrorCode.playlistNotFound] and a version other than
  /// [expectedVersion] throws [LibraryErrorCode.playlistConflict]. A track
  /// already in the playlist throws [LibraryErrorCode.invalidPlaylist].
  /// [position] is clamped to `0..current member count`. The restored ID does
  /// not have to exist in the library (it reads back with `track == null` when
  /// its row is absent); its membership row is always inserted, positions are
  /// renumbered `0..N-1`, and the version increases by one.
  Future<PlaylistDetail> restorePlaylistTrack({
    required String playlistId,
    required int expectedVersion,
    required String trackId,
    required int position,
  }) {
    return _serialized(() {
      return _db.transaction(() async {
        if (trackId.isEmpty) {
          throw const LibraryException(
            'Playlist track IDs must not be empty.',
            code: LibraryErrorCode.invalidPlaylist,
          );
        }
        if (position < 0) {
          throw const LibraryException(
            'Playlist position must not be negative.',
            code: LibraryErrorCode.invalidPlaylist,
          );
        }
        final row = await _requirePlaylistRow(playlistId);
        _checkPlaylistVersion(row, expectedVersion);
        final orderedIds = <String>[
          for (final item in await _readPlaylistItems(playlistId)) item.trackId,
        ];
        if (orderedIds.contains(trackId)) {
          throw const LibraryException(
            'Track is already in the playlist.',
            code: LibraryErrorCode.invalidPlaylist,
          );
        }
        final insertAt = position > orderedIds.length
            ? orderedIds.length
            : position;
        orderedIds.insert(insertAt, trackId);
        await _replacePlaylistItems(playlistId, orderedIds);
        await _bumpPlaylistVersion(playlistId, row.version + 1);
        return (await _readPlaylistDetail(playlistId))!;
      });
    });
  }

  /// Deletes a playlist and its member rows.
  ///
  /// An unknown playlist throws [LibraryErrorCode.playlistNotFound] and a
  /// version other than [expectedVersion] throws
  /// [LibraryErrorCode.playlistConflict]. Library tracks, files, the manual
  /// order, the order revision, and the playback state are not modified.
  /// Deleting also removes the playlist's request-ID mapping.
  Future<void> deletePlaylist({
    required String playlistId,
    required int expectedVersion,
  }) {
    return _serialized(() {
      return _db.transaction(() async {
        final row = await _requirePlaylistRow(playlistId);
        _checkPlaylistVersion(row, expectedVersion);
        await (_db.delete(
          _db.playlistItems,
        )..where((t) => t.playlistId.equals(playlistId))).go();
        await (_db.delete(
          _db.playlists,
        )..where((t) => t.id.equals(playlistId))).go();
      });
    });
  }

  /// Lists PC-local favorite track IDs ordered by `created_at` ascending with
  /// SQLite rowid as the tie-break for equal timestamps.
  ///
  /// The returned list is unmodifiable. An empty database returns an empty
  /// list. Reads share the serial mutation queue and never modify any data.
  Future<List<String>> listFavoriteTrackIds() {
    return _serialized(() async {
      final rows = await _db
          .customSelect(
            'SELECT track_id FROM favorite_tracks '
            'ORDER BY created_at ASC, rowid ASC',
          )
          .get();
      return List<String>.unmodifiable(
        rows.map((row) => row.data['track_id']! as String),
      );
    });
  }

  /// Adds or removes the PC-local favorite mark for [trackId].
  ///
  /// An empty [trackId] always throws [LibraryException] with
  /// [LibraryErrorCode.invalidFavorite]. With [favorite] `true`, the track must
  /// exist in `tracks` (rows marked missing count as existing); an unknown ID
  /// throws [LibraryErrorCode.invalidFavorite] and writes nothing. Favoriting
  /// an already-favorited track is a no-op that keeps its original
  /// `created_at`. With [favorite] `false`, the favorite row is deleted when
  /// present; unknown IDs and absent rows succeed as a no-op, which also allows
  /// cleaning up stale favorites. The call is one write transaction and does
  /// not modify any other table, timestamp, or revision.
  Future<void> setTrackFavorite({
    required String trackId,
    required bool favorite,
  }) {
    return _serialized(() {
      return _db.transaction(() async {
        if (trackId.isEmpty) {
          throw const LibraryException(
            'Favorite track ID must not be empty.',
            code: LibraryErrorCode.invalidFavorite,
          );
        }
        if (!favorite) {
          await (_db.delete(
            _db.favoriteTracks,
          )..where((t) => t.trackId.equals(trackId))).go();
          return;
        }
        final track = await (_db.select(
          _db.tracks,
        )..where((t) => t.id.equals(trackId))).getSingleOrNull();
        if (track == null) {
          throw const LibraryException(
            'Favorite references an unknown track ID.',
            code: LibraryErrorCode.invalidFavorite,
          );
        }
        final existing = await (_db.select(
          _db.favoriteTracks,
        )..where((t) => t.trackId.equals(trackId))).getSingleOrNull();
        if (existing != null) return;
        await _db
            .into(_db.favoriteTracks)
            .insert(
              FavoriteTracksCompanion.insert(
                trackId: trackId,
                createdAt: _now().toIso8601String(),
              ),
            );
      });
    });
  }

  /// Returns the IDs of all playlists whose members currently include
  /// [trackId].
  ///
  /// Unknown, empty, and non-member IDs return an empty set. The returned set
  /// is a fresh copy; this read shares the serial queue, observes every
  /// mutation started before it, and never modifies data.
  Future<Set<String>> playlistIdsContainingTrack(String trackId) {
    return _serialized(() async {
      if (trackId.isEmpty) return <String>{};
      final rows = await (_db.select(
        _db.playlistItems,
      )..where((t) => t.trackId.equals(trackId))).get();
      return <String>{for (final row in rows) row.playlistId};
    });
  }

  /// Records a play of [trackId] at [playedAt] (defaults to the current UTC
  /// time) and moves it to the top of the recent list.
  ///
  /// An empty [trackId] or one that has no row in `tracks` throws
  /// [LibraryException] with [LibraryErrorCode.invalidRecent] and writes
  /// nothing. Rows marked missing count as existing. Replaying an existing ID
  /// updates `played_at` and refreshes its rowid inside one write transaction,
  /// so it sorts before older rows even when timestamps tie. The stored
  /// timestamp is a fixed-width UTC ISO-8601 text value
  /// (`yyyy-MM-ddTHH:mm:ss.mmmuuuZ`). No other table is modified.
  Future<void> recordRecentPlay(String trackId, {DateTime? playedAt}) {
    return _serialized(() {
      return _db.transaction(() async {
        if (trackId.isEmpty) {
          throw const LibraryException(
            'Recent play track ID must not be empty.',
            code: LibraryErrorCode.invalidRecent,
          );
        }
        final track = await (_db.select(
          _db.tracks,
        )..where((t) => t.id.equals(trackId))).getSingleOrNull();
        if (track == null) {
          throw const LibraryException(
            'Recent play references an unknown track ID.',
            code: LibraryErrorCode.invalidRecent,
          );
        }
        final timestamp = _formatRecentTimestamp(playedAt ?? DateTime.now());
        // INSERT OR REPLACE keeps one row per track while refreshing rowid,
        // which is the documented tie-breaker for equal played_at values.
        await _db.customStatement(
          'INSERT OR REPLACE INTO recent_plays (track_id, played_at) '
          'VALUES (?, ?)',
          <Object?>[trackId, timestamp],
        );
      });
    });
  }

  /// Lists recent track IDs, newest first, ordered by `played_at DESC` then
  /// SQLite rowid descending.
  ///
  /// [limit] is clamped to 1..200 (the same range as query pages). The result
  /// is unmodifiable and includes IDs whose track row or file is no longer
  /// present (rows have no foreign key to `tracks`). The read shares the
  /// serial queue and never modifies data.
  Future<List<String>> listRecentTrackIds({int limit = 50}) {
    return _serialized(() async {
      final rows = await _db
          .customSelect(
            'SELECT track_id FROM recent_plays '
            'ORDER BY played_at DESC, rowid DESC LIMIT ?',
            variables: <Variable<Object>>[Variable.withInt(_clampLimit(limit))],
          )
          .get();
      return List<String>.unmodifiable(
        rows.map((row) => row.data['track_id']! as String),
      );
    });
  }

  /// Lists recently played tracks that still have a row in `tracks`, newest
  /// first, with the same ordering and limit rules as [listRecentTrackIds].
  ///
  /// Rows marked missing are returned (with `isMissing = true`); IDs with no
  /// `tracks` row are skipped. [limit] applies after those IDs are skipped,
  /// so stale rows never reduce the number of returned tracks. The result is
  /// unmodifiable and the read never modifies data.
  Future<List<LibraryTrack>> listRecentTracks({int limit = 50}) {
    return _serialized(() async {
      final rows = await _db
          .customSelect(
            'SELECT t.* FROM recent_plays AS r '
            'INNER JOIN tracks AS t ON t.id = r.track_id '
            'ORDER BY r.played_at DESC, r.rowid DESC LIMIT ?',
            variables: <Variable<Object>>[Variable.withInt(_clampLimit(limit))],
          )
          .get();
      return List<LibraryTrack>.unmodifiable(
        rows.map((row) => _mapTrack(_mapRawTrackRow(row))),
      );
    });
  }

  /// Deletes every recent-play row without touching any other table.
  Future<void> clearRecentPlays() {
    return _serialized(() async {
      await _db.delete(_db.recentPlays).go();
    });
  }

  /// Finds a track by an absolute file path below one of the library roots.
  ///
  /// Matching is case-insensitive on Windows (root, relative path, and
  /// separators); the deepest matching root wins. Rows marked missing are
  /// returned. Exact-case matches are preferred over case-insensitive ones.
  Future<LibraryTrack?> findTrackByFilePath(String absolutePath) async {
    if (absolutePath.trim().isEmpty) return null;
    final normalized = p.normalize(p.absolute(absolutePath));
    final targetKey = _pathKey(normalized);
    final roots = await _db.select(_db.libraryRoots).get();
    LibraryRootRow? bestRoot;
    String? bestRootKey;
    for (final root in roots) {
      final rootKey = _pathKey(root.path);
      if (!_isPathKeyWithin(rootKey, targetKey)) continue;
      if (bestRootKey == null || rootKey.length > bestRootKey.length) {
        bestRoot = root;
        bestRootKey = rootKey;
      }
    }
    if (bestRoot == null) return null;

    final targetSegments = p
        .split(normalized)
        .where((segment) => segment.isNotEmpty)
        .toList(growable: false);
    final rootSegments = p
        .split(p.normalize(bestRoot.path))
        .where((segment) => segment.isNotEmpty)
        .toList(growable: false);
    if (targetSegments.length <= rootSegments.length) return null;
    final relativePath = targetSegments.sublist(rootSegments.length).join('/');

    final exactRows = await _db
        .customSelect(
          'SELECT * FROM tracks WHERE root_id = ? AND relative_path = ? '
          'LIMIT 1',
          variables: <Variable<Object>>[
            Variable.withString(bestRoot.id),
            Variable.withString(relativePath),
          ],
        )
        .get();
    if (exactRows.isNotEmpty) {
      return _mapTrack(_mapRawTrackRow(exactRows.first));
    }
    if (!Platform.isWindows) return null;

    final targetRelative = relativePath.toLowerCase();
    final rows = await _db
        .customSelect(
          'SELECT * FROM tracks WHERE root_id = ? '
          'ORDER BY manual_rank ASC, id ASC',
          variables: <Variable<Object>>[Variable.withString(bestRoot.id)],
        )
        .get();
    for (final row in rows) {
      final trackRow = _mapRawTrackRow(row);
      if (trackRow.relativePath.toLowerCase() == targetRelative) {
        return _mapTrack(trackRow);
      }
    }
    return null;
  }

  /// Lists scan history with the newest run first.
  Future<List<ScanSummary>> listScanRuns() async {
    final rows = await (_db.select(
      _db.scanRuns,
    )..orderBy([(t) => OrderingTerm.desc(t.rowId)])).get();
    return rows.map(_mapScanRun).toList(growable: false);
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final previous = _serialTail;
    final result = previous.then((_) => action());
    _serialTail = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return result;
  }

  Future<LibraryRoot> _addRoot(String path) async {
    if (path.trim().isEmpty) {
      throw const LibraryException(
        'Root path must not be empty.',
        code: LibraryErrorCode.invalidRootPath,
      );
    }
    final normalized = p.normalize(p.absolute(path));
    final FileSystemEntityType type;
    try {
      type = await FileSystemEntity.type(normalized, followLinks: true);
    } on FileSystemException {
      throw const LibraryException(
        'Root path could not be read.',
        code: LibraryErrorCode.invalidRootPath,
      );
    }
    if (type != FileSystemEntityType.directory) {
      throw const LibraryException(
        'Root path must be an existing directory.',
        code: LibraryErrorCode.invalidRootPath,
      );
    }

    final existing = await _db.select(_db.libraryRoots).get();
    for (final row in existing) {
      if (_samePath(row.path, normalized)) {
        throw const LibraryException(
          'Library root already exists.',
          code: LibraryErrorCode.duplicateRoot,
        );
      }
    }
    for (final row in existing) {
      if (_isNested(row.path, normalized) || _isNested(normalized, row.path)) {
        throw const LibraryException(
          'Library roots must not be nested.',
          code: LibraryErrorCode.nestedRoot,
        );
      }
    }

    final row = LibraryRootRow(
      id: generateUuidV4(),
      path: normalized,
      createdAt: _now(),
      lastScanAt: null,
    );
    await _db.into(_db.libraryRoots).insert(row);
    return _mapRoot(row);
  }

  Future<ScanSummary> _rescanRoot(
    String rootId,
    AudioMetadataReader metadataReader,
  ) async {
    final rootRow = await (_db.select(
      _db.libraryRoots,
    )..where((t) => t.id.equals(rootId))).getSingleOrNull();
    if (rootRow == null) {
      throw const LibraryException(
        'Library root not found.',
        code: LibraryErrorCode.rootNotFound,
      );
    }

    final startedAt = _now();
    final runId = generateUuidV4();

    final List<_ScannedFile> files;
    try {
      files = await _listMediaFiles(rootRow.path);
    } on LibraryException catch (error) {
      await _recordFailedScan(
        rootId: rootId,
        runId: runId,
        startedAt: startedAt,
        error: error,
      );
      rethrow;
    } catch (_) {
      final failure = LibraryException(
        'Failed to scan the library root.',
        code: LibraryErrorCode.scanFailed,
      );
      await _recordFailedScan(
        rootId: rootId,
        runId: runId,
        startedAt: startedAt,
        error: failure,
      );
      throw failure;
    }

    try {
      return await _db.transaction(() async {
        final existingRows = await (_db.select(
          _db.tracks,
        )..where((t) => t.rootId.equals(rootId))).get();
        final rowsByPath = <String, TrackRow>{
          for (final row in existingRows) row.relativePath: row,
        };
        final seenPaths = <String>{};
        final errors = <String>[];
        final scanTime = _now();
        final nextRankRow = await _db
            .customSelect(
              'SELECT COALESCE(MAX(manual_rank), 0) AS max_rank FROM tracks',
            )
            .getSingle();
        var nextManualRank = (nextRankRow.data['max_rank'] as int) + 1;

        var added = 0;
        var updated = 0;
        var unchanged = 0;

        for (final file in files) {
          final existing = rowsByPath[file.relativePath];

          final FileStat stat;
          try {
            stat = await File(file.absolutePath).stat();
          } on FileSystemException catch (error) {
            errors.add(_formatFileError(file.relativePath, error));
            if (existing != null) seenPaths.add(file.relativePath);
            continue;
          }
          if (stat.type != FileSystemEntityType.file) {
            errors.add('${file.relativePath}: not a regular file');
            if (existing != null) seenPaths.add(file.relativePath);
            continue;
          }

          final size = stat.size;
          final mtimeNs = stat.modified.microsecondsSinceEpoch * 1000;

          if (existing != null &&
              existing.fileSize == size &&
              existing.fileMtimeNs == mtimeNs) {
            seenPaths.add(file.relativePath);
            unchanged++;
            if (existing.isMissing) {
              await _markPresent(existing.id, scanTime);
            } else {
              await (_db.update(_db.tracks)
                    ..where((t) => t.id.equals(existing.id)))
                  .write(TracksCompanion(lastSeenAt: Value(scanTime)));
            }
            continue;
          }

          final AudioMetadata metadata;
          final StoredCover? cover;
          try {
            metadata = await metadataReader(
              file.absolutePath,
              includeCover: true,
            );
            cover = await _coverCache.store(
              metadata.coverBytes,
              metadata.coverMime,
            );
          } catch (error) {
            errors.add(_formatFileError(file.relativePath, error));
            if (existing != null) seenPaths.add(file.relativePath);
            continue;
          }

          final title = _resolveTitle(metadata.title, file.relativePath);
          final sortTitle = normalizeSortKey(title);
          final sortArtist = normalizeSortKey(metadata.artist);
          final sortAlbum = normalizeSortKey(metadata.album);
          final searchText = buildSearchText(
            title: title,
            artist: metadata.artist,
            album: metadata.album,
            albumArtist: metadata.albumArtist,
          );

          if (existing == null) {
            final newRow = TrackRow(
              id: generateUuidV4(),
              rootId: rootId,
              relativePath: file.relativePath,
              fileName: p.posix.basename(file.relativePath),
              fileSize: size,
              fileMtimeNs: mtimeNs,
              title: title,
              artist: metadata.artist,
              album: metadata.album,
              albumArtist: metadata.albumArtist,
              genre: metadata.genre,
              year: metadata.year,
              trackNumber: metadata.trackNumber,
              discNumber: metadata.discNumber,
              durationMs: metadata.durationMs,
              sampleRate: metadata.sampleRate,
              channels: metadata.channels,
              bitDepth: metadata.bitDepth,
              coverRelPath: cover?.relativePath,
              coverMime: cover?.mime,
              coverSha256: cover?.sha256,
              isMissing: false,
              missingAt: null,
              addedAt: scanTime,
              updatedAt: scanTime,
              lastSeenAt: scanTime,
              manualRank: nextManualRank++,
              sortTitle: sortTitle,
              sortArtist: sortArtist,
              sortAlbum: sortAlbum,
              searchText: searchText,
            );
            await _db.into(_db.tracks).insert(newRow);
            seenPaths.add(file.relativePath);
            added++;
          } else {
            await (_db.update(
              _db.tracks,
            )..where((t) => t.id.equals(existing.id))).write(
              TracksCompanion(
                fileName: Value(p.posix.basename(file.relativePath)),
                fileSize: Value(size),
                fileMtimeNs: Value(mtimeNs),
                title: Value(title),
                artist: Value<String?>(metadata.artist),
                album: Value<String?>(metadata.album),
                albumArtist: Value<String?>(metadata.albumArtist),
                genre: Value<String?>(metadata.genre),
                year: Value<int?>(metadata.year),
                trackNumber: Value<int?>(metadata.trackNumber),
                discNumber: Value<int?>(metadata.discNumber),
                durationMs: Value<int?>(metadata.durationMs),
                sampleRate: Value<int?>(metadata.sampleRate),
                channels: Value<int?>(metadata.channels),
                bitDepth: Value<int?>(metadata.bitDepth),
                coverRelPath: Value<String?>(cover?.relativePath),
                coverMime: Value<String?>(cover?.mime),
                coverSha256: Value<String?>(cover?.sha256),
                sortTitle: Value(sortTitle),
                sortArtist: Value(sortArtist),
                sortAlbum: Value(sortAlbum),
                searchText: Value(searchText),
                isMissing: const Value<bool>(false),
                missingAt: const Value<DateTime?>(null),
                updatedAt: Value(scanTime),
                lastSeenAt: Value(scanTime),
              ),
            );
            seenPaths.add(file.relativePath);
            updated++;
          }
        }

        var missing = 0;
        for (final row in existingRows) {
          if (seenPaths.contains(row.relativePath)) continue;
          missing++;
          if (!row.isMissing) {
            await (_db.update(
              _db.tracks,
            )..where((t) => t.id.equals(row.id))).write(
              TracksCompanion(
                isMissing: const Value<bool>(true),
                missingAt: Value(scanTime),
                updatedAt: Value(scanTime),
              ),
            );
          }
        }

        final finishedAt = _now();
        final scanRow = ScanRunRow(
          id: runId,
          rootId: rootId,
          startedAt: startedAt,
          finishedAt: finishedAt,
          added: added,
          updated: updated,
          unchanged: unchanged,
          missing: missing,
          errors: errors.length,
          errorText: errors.isEmpty ? null : _boundErrorText(errors.join('\n')),
        );
        await _db.into(_db.scanRuns).insert(scanRow);
        await (_db.update(_db.libraryRoots)..where((t) => t.id.equals(rootId)))
            .write(LibraryRootsCompanion(lastScanAt: Value(finishedAt)));
        return _mapScanRun(scanRow);
      });
    } on LibraryException catch (error) {
      await _recordFailedScan(
        rootId: rootId,
        runId: runId,
        startedAt: startedAt,
        error: error,
      );
      rethrow;
    } catch (_) {
      final failure = LibraryException(
        'Failed to scan the library root.',
        code: LibraryErrorCode.scanFailed,
      );
      await _recordFailedScan(
        rootId: rootId,
        runId: runId,
        startedAt: startedAt,
        error: failure,
      );
      throw failure;
    }
  }

  Future<List<_ScannedFile>> _listMediaFiles(String rootPath) async {
    final directory = Directory(rootPath);
    if (!await directory.exists()) {
      throw const LibraryException(
        'Library root directory is not available.',
        code: LibraryErrorCode.rootUnavailable,
      );
    }

    final files = <_ScannedFile>[];
    try {
      await for (final entity in directory.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        if (!_isSupportedAudioFile(entity.path)) continue;
        final relative = p
            .split(p.relative(entity.path, from: rootPath))
            .join('/');
        files.add(
          _ScannedFile(relativePath: relative, absolutePath: entity.path),
        );
      }
    } on FileSystemException {
      throw const LibraryException(
        'Failed to enumerate media files.',
        code: LibraryErrorCode.scanFailed,
      );
    }

    files.sort((a, b) => a.relativePath.compareTo(b.relativePath));
    return files;
  }

  Future<void> _markPresent(String trackId, DateTime scanTime) {
    return (_db.update(_db.tracks)..where((t) => t.id.equals(trackId))).write(
      TracksCompanion(
        isMissing: const Value<bool>(false),
        missingAt: const Value<DateTime?>(null),
        updatedAt: Value(scanTime),
        lastSeenAt: Value(scanTime),
      ),
    );
  }

  Future<void> _recordFailedScan({
    required String rootId,
    required String runId,
    required DateTime startedAt,
    required LibraryException error,
  }) async {
    try {
      await _db
          .into(_db.scanRuns)
          .insert(
            ScanRunRow(
              id: runId,
              rootId: rootId,
              startedAt: startedAt,
              finishedAt: _now(),
              added: 0,
              updated: 0,
              unchanged: 0,
              missing: 0,
              errors: 1,
              errorText: _boundErrorText(error.message),
            ),
          );
    } catch (_) {
      // Recording a failed run must not mask the original failure.
    }
  }

  Future<TrackRow?> _getTrackRow(String trackId) async {
    final rows = await _db
        .customSelect(
          'SELECT * FROM tracks WHERE id = ? LIMIT 1',
          variables: <Variable<Object>>[Variable.withString(trackId)],
        )
        .get();
    if (rows.isEmpty) return null;
    return _mapRawTrackRow(rows.first);
  }

  TrackRow _mapRawTrackRow(QueryRow row) => _db.tracks.map(row.data);

  bool _matchesSearch(TrackRow row, String? normalizedSearch) {
    return normalizedSearch == null ||
        row.searchText.contains(normalizedSearch);
  }

  Future<int> _countMatching(_QuerySpec spec) {
    return _countNormalizedSearch(spec.normalizedSearch);
  }

  Future<int> _countNormalizedSearch(String? normalizedSearch) async {
    final rows = await _db
        .customSelect(
          normalizedSearch == null
              ? 'SELECT COUNT(*) AS c FROM tracks'
              : 'SELECT COUNT(*) AS c FROM tracks WHERE $_searchLikePredicate',
          variables: normalizedSearch == null
              ? const <Variable<Object>>[]
              : <Variable<Object>>[
                  Variable.withString(_likePattern(normalizedSearch)),
                ],
        )
        .getSingle();
    return (rows.data['c'] as int?) ?? 0;
  }

  Future<List<TrackRow>> _fetchTracks(
    _QuerySpec spec, {
    required _CursorPosition? boundary,
    required bool after,
    required bool reverse,
    required int limit,
  }) async {
    final buffer = StringBuffer('SELECT * FROM tracks');
    final variables = <Variable<Object>>[];
    final where = _whereClause(spec, boundary: boundary, after: after);
    if (where.sql.isNotEmpty) {
      buffer.write(' WHERE ');
      buffer.write(where.sql);
      variables.addAll(where.variables);
    }
    buffer.write(' ORDER BY ${_orderBy(spec, reverse: reverse)} LIMIT ?');
    variables.add(Variable.withInt(limit));
    final rows = await _db
        .customSelect(buffer.toString(), variables: variables)
        .get();
    return rows.map(_mapRawTrackRow).toList(growable: false);
  }

  _SqlWhere _whereClause(
    _QuerySpec spec, {
    _CursorPosition? boundary,
    required bool after,
  }) {
    final clauses = <String>[];
    final variables = <Variable<Object>>[];
    final search = spec.normalizedSearch;
    if (search != null) {
      clauses.add(_searchLikePredicate);
      variables.add(Variable.withString(_likePattern(search)));
    }
    if (boundary != null) {
      final keyset = _keysetClause(spec, boundary, after: after);
      clauses.add(keyset.sql);
      variables.addAll(keyset.variables);
    }
    return _SqlWhere(clauses.join(' AND '), variables);
  }

  _SqlWhere _keysetClause(
    _QuerySpec spec,
    _CursorPosition position, {
    required bool after,
  }) {
    final keyColumn = spec.keyColumn;
    final keyDirection = (after == spec.effectiveAscending) ? '>' : '<';
    final idDirection = keyDirection;
    Variable<Object> keyVariable() => _keyVariable(position.key, spec);
    final idVariable = Variable.withString(position.id);
    if (!spec.nullableKey) {
      return _SqlWhere(
        '($keyColumn $keyDirection ? OR '
        '($keyColumn = ? AND id $idDirection ?))',
        <Variable<Object>>[keyVariable(), keyVariable(), idVariable],
      );
    }
    if (position.key == null) {
      if (after) {
        return _SqlWhere(
          '($keyColumn IS NULL AND id $idDirection ?)',
          <Variable<Object>>[idVariable],
        );
      }
      return _SqlWhere(
        '($keyColumn IS NOT NULL OR '
        '($keyColumn IS NULL AND id $idDirection ?))',
        <Variable<Object>>[idVariable],
      );
    }
    if (after) {
      return _SqlWhere(
        '($keyColumn IS NULL OR ($keyColumn $keyDirection ? OR '
        '($keyColumn = ? AND id $idDirection ?)))',
        <Variable<Object>>[keyVariable(), keyVariable(), idVariable],
      );
    }
    return _SqlWhere(
      '($keyColumn IS NOT NULL AND ($keyColumn $keyDirection ? OR '
      '($keyColumn = ? AND id $idDirection ?)))',
      <Variable<Object>>[keyVariable(), keyVariable(), idVariable],
    );
  }

  Variable<Object> _keyVariable(Object? key, _QuerySpec spec) {
    final value = key;
    if (spec.keyIsText) {
      if (value is! String) {
        throw StateError('Cursor key must be a string for this sort.');
      }
      return Variable.withString(value);
    }
    if (value is! int) {
      throw StateError('Cursor key must be an integer for this sort.');
    }
    return Variable.withInt(value);
  }

  String _orderBy(_QuerySpec spec, {required bool reverse}) {
    final ascending = reverse
        ? !spec.effectiveAscending
        : spec.effectiveAscending;
    final direction = ascending ? 'ASC' : 'DESC';
    final keyColumn = spec.keyColumn;
    if (spec.nullableKey) {
      final nullDirection = reverse ? 'DESC' : 'ASC';
      return '($keyColumn IS NULL) $nullDirection, '
          '$keyColumn $direction, id $direction';
    }
    return '$keyColumn $direction, id $direction';
  }

  _CursorPosition _positionOf(TrackRow row, _QuerySpec spec) {
    final Object? key = switch (spec.sort.field) {
      TrackSortField.custom => row.manualRank,
      TrackSortField.title => row.sortTitle,
      TrackSortField.artist => row.sortArtist,
      TrackSortField.album => row.sortAlbum,
      TrackSortField.year => row.year,
      TrackSortField.duration => row.durationMs,
      TrackSortField.recentlyAdded =>
        row.addedAt.millisecondsSinceEpoch ~/ 1000,
    };
    return _CursorPosition(key: key, id: row.id);
  }

  Future<bool> _existsBeyond(
    _QuerySpec spec,
    _CursorPosition position, {
    required bool after,
  }) async {
    final where = _whereClause(spec, boundary: position, after: after);
    final rows = await _db
        .customSelect(
          'SELECT 1 FROM tracks WHERE ${where.sql} LIMIT 1',
          variables: where.variables,
        )
        .get();
    return rows.isNotEmpty;
  }

  String _encodeCursor(_QuerySpec spec, _CursorPosition position) {
    final payload = jsonEncode(<String, Object?>{
      'v': 1,
      'fp': spec.fingerprint,
      'k': position.key,
      'id': position.id,
    });
    final payloadPart = _base64UrlNoPad(utf8.encode(payload));
    final signature = Hmac(
      sha256,
      _cursorSecret,
    ).convert(ascii.encode(payloadPart)).bytes;
    return '$payloadPart.${_base64UrlNoPad(signature)}';
  }

  _CursorPosition _decodeCursor(String cursor, _QuerySpec spec) {
    try {
      if (cursor.isEmpty || cursor.length > 4096) {
        throw const FormatException('Invalid cursor encoding.');
      }
      final parts = cursor.split('.');
      if (parts.length != 2 || parts[0].isEmpty || parts[1].isEmpty) {
        throw const FormatException('Invalid cursor encoding.');
      }
      final expected = Hmac(
        sha256,
        _cursorSecret,
      ).convert(ascii.encode(parts[0])).bytes;
      final actual = _decodeBase64Url(parts[1]);
      if (!_constantTimeEquals(expected, actual)) {
        throw const FormatException('Invalid cursor signature.');
      }
      final decoded = jsonDecode(utf8.decode(_decodeBase64Url(parts[0])));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid cursor payload.');
      }
      if (decoded['v'] != 1 || decoded['fp'] != spec.fingerprint) {
        throw const FormatException('Cursor does not match this query.');
      }
      final id = decoded['id'];
      if (id is! String || id.isEmpty) {
        throw const FormatException('Invalid cursor id.');
      }
      final key = decoded['k'];
      if (spec.keyIsText) {
        if (key is! String) {
          throw const FormatException('Invalid cursor key.');
        }
      } else if (spec.nullableKey) {
        if (key != null && key is! int) {
          throw const FormatException('Invalid cursor key.');
        }
      } else if (key is! int) {
        throw const FormatException('Invalid cursor key.');
      }
      return _CursorPosition(key: key, id: id);
    } catch (_) {
      throw const LibraryException(
        'Invalid cursor.',
        code: LibraryErrorCode.invalidCursor,
      );
    }
  }

  Future<int> _readOrderRevision() async {
    final row = await (_db.select(
      _db.libraryState,
    )..where((t) => t.id.equals(1))).getSingleOrNull();
    if (row != null) return row.orderRevision;
    await _db
        .into(_db.libraryState)
        .insert(LibraryStateRow(id: 1, orderRevision: 0, updatedAt: _now()));
    return 0;
  }

  Future<PlaybackStateRecord> _loadPlaybackState() async {
    final rows = await _db
        .customSelect(
          'SELECT queue_json, current_index, position_ms, play_mode, volume '
          'FROM playback_state WHERE id = 1 LIMIT 1',
        )
        .get();
    if (rows.isEmpty) {
      throw const LibraryException(
        'Stored playback state is missing.',
        code: LibraryErrorCode.invalidPlaybackState,
      );
    }
    try {
      final data = rows.first.data;
      final queueJson = data['queue_json'];
      if (queueJson is! String) {
        throw const FormatException('Invalid playback queue.');
      }
      final decoded = jsonDecode(queueJson);
      if (decoded is! List) {
        throw const FormatException('Invalid playback queue.');
      }
      final queueTrackIds = <String>[];
      for (final Object? item in decoded) {
        if (item is! String || item.isEmpty) {
          throw const FormatException('Invalid playback queue.');
        }
        queueTrackIds.add(item);
      }
      final currentIndex = data['current_index'];
      final positionMs = data['position_ms'];
      final playMode = data['play_mode'];
      final volume = data['volume'];
      if (currentIndex is! int || positionMs is! int) {
        throw const FormatException('Invalid playback numbers.');
      }
      if (playMode is! String || volume is! num) {
        throw const FormatException('Invalid playback fields.');
      }
      return _validatePlaybackState(
        queueTrackIds: queueTrackIds,
        currentIndex: currentIndex,
        positionMs: positionMs,
        playMode: playMode,
        volume: volume.toDouble(),
      );
    } catch (_) {
      throw const LibraryException(
        'Stored playback state is invalid.',
        code: LibraryErrorCode.invalidPlaybackState,
      );
    }
  }

  static PlaybackStateRecord _validatePlaybackState({
    required List<String> queueTrackIds,
    required int currentIndex,
    required int positionMs,
    required String playMode,
    required double volume,
  }) {
    for (final trackId in queueTrackIds) {
      if (trackId.isEmpty) {
        throw const LibraryException(
          'Playback queue track IDs must not be empty.',
          code: LibraryErrorCode.invalidPlaybackState,
        );
      }
    }
    if (queueTrackIds.isEmpty) {
      if (currentIndex != -1) {
        throw const LibraryException(
          'An empty playback queue requires currentIndex -1.',
          code: LibraryErrorCode.invalidPlaybackState,
        );
      }
    } else if (currentIndex < 0 || currentIndex >= queueTrackIds.length) {
      throw const LibraryException(
        'Playback currentIndex is out of range.',
        code: LibraryErrorCode.invalidPlaybackState,
      );
    }
    if (positionMs < 0) {
      throw const LibraryException(
        'Playback positionMs must not be negative.',
        code: LibraryErrorCode.invalidPlaybackState,
      );
    }
    if (!volume.isFinite || volume < 0.0 || volume > 1.0) {
      throw const LibraryException(
        'Playback volume must be finite and between 0.0 and 1.0.',
        code: LibraryErrorCode.invalidPlaybackState,
      );
    }
    if (!_supportedPlayModes.contains(playMode)) {
      throw const LibraryException(
        'Playback playMode is not supported.',
        code: LibraryErrorCode.invalidPlaybackState,
      );
    }
    return PlaybackStateRecord(
      queueTrackIds: List<String>.unmodifiable(queueTrackIds),
      currentIndex: currentIndex,
      positionMs: positionMs,
      playMode: playMode,
      volume: volume,
    );
  }

  Future<List<PlaylistSummary>> _listPlaylists() async {
    final rows = await _db
        .customSelect(
          'SELECT p.id AS id, p.name AS name, p.description AS description, '
          'p.version AS version, p.created_at AS created_at, '
          'p.updated_at AS updated_at, '
          '(SELECT COUNT(*) FROM playlist_items AS i '
          'WHERE i.playlist_id = p.id) AS track_count '
          'FROM playlists AS p '
          'ORDER BY p.created_at ASC, p.rowid ASC',
        )
        .get();
    return rows
        .map((row) {
          final data = row.data;
          return PlaylistSummary(
            id: data['id'] as String,
            name: data['name'] as String,
            description: data['description'] as String,
            version: data['version'] as int,
            createdAt: _utcFromSeconds(data['created_at']),
            updatedAt: _utcFromSeconds(data['updated_at']),
            trackCount: data['track_count'] as int,
          );
        })
        .toList(growable: false);
  }

  Future<PlaylistDetail?> _readPlaylistDetail(String playlistId) async {
    final row = await (_db.select(
      _db.playlists,
    )..where((t) => t.id.equals(playlistId))).getSingleOrNull();
    if (row == null) return null;
    final items = await _readPlaylistItems(playlistId);
    return PlaylistDetail(
      playlist: PlaylistSummary(
        id: row.id,
        name: row.name,
        description: row.description,
        version: row.version,
        createdAt: row.createdAt.toUtc(),
        updatedAt: row.updatedAt.toUtc(),
        trackCount: items.length,
      ),
      items: items,
    );
  }

  Future<List<PlaylistItem>> _readPlaylistItems(String playlistId) async {
    final rows = await _db
        .customSelect(
          'SELECT i.track_id AS item_track_id, '
          'i.position AS item_position, t.* '
          'FROM playlist_items AS i '
          'LEFT JOIN tracks AS t ON t.id = i.track_id '
          'WHERE i.playlist_id = ? '
          'ORDER BY i.position ASC',
          variables: <Variable<Object>>[Variable.withString(playlistId)],
        )
        .get();
    final items = <PlaylistItem>[];
    for (final row in rows) {
      final data = row.data;
      items.add(
        PlaylistItem(
          trackId: data['item_track_id'] as String,
          position: data['item_position'] as int,
          track: data['id'] == null ? null : _mapTrack(_mapRawTrackRow(row)),
        ),
      );
    }
    return items;
  }

  /// Rewrites a playlist's members as dense positions `0..N-1`.
  Future<void> _replacePlaylistItems(
    String playlistId,
    List<String> orderedTrackIds,
  ) async {
    await (_db.delete(
      _db.playlistItems,
    )..where((t) => t.playlistId.equals(playlistId))).go();
    if (orderedTrackIds.isEmpty) return;
    await _db.batch((batch) {
      batch.insertAll(_db.playlistItems, <PlaylistItemRow>[
        for (var index = 0; index < orderedTrackIds.length; index++)
          PlaylistItemRow(
            playlistId: playlistId,
            trackId: orderedTrackIds[index],
            position: index,
          ),
      ]);
    });
  }

  Future<PlaylistRow> _requirePlaylistRow(String playlistId) async {
    final row = await (_db.select(
      _db.playlists,
    )..where((t) => t.id.equals(playlistId))).getSingleOrNull();
    if (row == null) {
      throw const LibraryException(
        'Playlist not found.',
        code: LibraryErrorCode.playlistNotFound,
      );
    }
    return row;
  }

  static void _checkPlaylistVersion(PlaylistRow row, int expectedVersion) {
    if (row.version != expectedVersion) {
      throw const LibraryException(
        'Playlist version is stale.',
        code: LibraryErrorCode.playlistConflict,
      );
    }
  }

  Future<void> _bumpPlaylistVersion(String playlistId, int nextVersion) async {
    await (_db.update(
      _db.playlists,
    )..where((t) => t.id.equals(playlistId))).write(
      PlaylistsCompanion(version: Value(nextVersion), updatedAt: Value(_now())),
    );
  }

  static String _validatePlaylistName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > maxPlaylistNameLength) {
      throw const LibraryException(
        'Playlist name must be 1 to 60 characters after trimming.',
        code: LibraryErrorCode.invalidPlaylist,
      );
    }
    return trimmed;
  }

  static String _validatePlaylistDescription(String description) {
    final trimmed = description.trim();
    if (trimmed.length > maxPlaylistDescriptionLength) {
      throw const LibraryException(
        'Playlist description must be at most 300 characters after trimming.',
        code: LibraryErrorCode.invalidPlaylist,
      );
    }
    return trimmed;
  }

  /// Validates non-empty IDs and deduplicates them, keeping first occurrences.
  static List<String> _normalizePlaylistTrackIds(List<String> trackIds) {
    final seen = <String>{};
    final normalized = <String>[];
    for (final trackId in trackIds) {
      if (trackId.isEmpty) {
        throw const LibraryException(
          'Playlist track IDs must not be empty.',
          code: LibraryErrorCode.invalidPlaylist,
        );
      }
      if (seen.add(trackId)) normalized.add(trackId);
    }
    return normalized;
  }

  Future<void> _requireKnownPlaylistTrackIds(List<String> trackIds) async {
    if (trackIds.isEmpty) return;
    final rows = await (_db.select(
      _db.tracks,
    )..where((t) => t.id.isIn(trackIds))).get();
    final known = <String>{for (final row in rows) row.id};
    for (final trackId in trackIds) {
      if (!known.contains(trackId)) {
        throw const LibraryException(
          'Playlist references an unknown track ID.',
          code: LibraryErrorCode.invalidPlaylist,
        );
      }
    }
  }

  /// Converts a raw `date_time` column (stored as UTC unix seconds).
  static DateTime _utcFromSeconds(Object? value) {
    return DateTime.fromMillisecondsSinceEpoch(
      (value! as int) * 1000,
      isUtc: true,
    );
  }

  static String? _normalizeSearchQuery(String? search) {
    if (search == null) return null;
    final normalized = normalizeSearchText(search);
    return normalized.isEmpty ? null : normalized;
  }

  static String _queryFingerprint(String? normalizedSearch, TrackSort sort) {
    final bytes = utf8.encode(
      jsonEncode(<String, Object?>{
        'search': normalizedSearch,
        'field': sort.field.name,
        'direction': sort.direction.name,
      }),
    );
    return sha256.convert(bytes).toString();
  }

  static String _likePattern(String normalizedSearch) {
    final escaped = normalizedSearch
        .replaceAll('\\', '\\\\')
        .replaceAll('%', '\\%')
        .replaceAll('_', '\\_');
    return '%$escaped%';
  }

  static int _clampLimit(int limit) {
    if (limit < 1) return 1;
    if (limit > 200) return 200;
    return limit;
  }

  static int _compareAlbumGroups(_AlbumAccumulator a, _AlbumAccumulator b) {
    final aAlbumNull = a.album == null;
    final bAlbumNull = b.album == null;
    if (aAlbumNull != bAlbumNull) return aAlbumNull ? 1 : -1;
    var result = a.albumSortKey.compareTo(b.albumSortKey);
    if (result != 0) return result;
    final aArtistNull = a.albumArtist == null;
    final bArtistNull = b.albumArtist == null;
    if (aArtistNull != bArtistNull) return aArtistNull ? 1 : -1;
    result = a.albumArtistSortKey.compareTo(b.albumArtistSortKey);
    if (result != 0) return result;
    result = (a.album ?? '').compareTo(b.album ?? '');
    if (result != 0) return result;
    result = (a.albumArtist ?? '').compareTo(b.albumArtist ?? '');
    if (result != 0) return result;
    result = a.firstManualRank.compareTo(b.firstManualRank);
    if (result != 0) return result;
    return a.firstId.compareTo(b.firstId);
  }

  static bool _isPathKeyWithin(String parentKey, String childKey) {
    if (childKey == parentKey) return false;
    final separator = p.separator;
    final prefix = parentKey.endsWith(separator)
        ? parentKey
        : '$parentKey$separator';
    return childKey.startsWith(prefix);
  }

  static String _base64UrlNoPad(List<int> bytes) {
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  static List<int> _decodeBase64Url(String value) {
    final remainder = value.length % 4;
    if (remainder == 1) {
      throw const FormatException('Invalid base64 length.');
    }
    final padded = remainder == 0
        ? value
        : value.padRight(value.length + (4 - remainder), '=');
    return base64Url.decode(padded);
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var difference = 0;
    for (var index = 0; index < a.length; index++) {
      difference |= a[index] ^ b[index];
    }
    return difference == 0;
  }

  static List<int> _newCursorSecret() {
    final random = Random.secure();
    return List<int>.generate(32, (_) => random.nextInt(256), growable: false);
  }

  LibraryRoot _mapRoot(LibraryRootRow row) {
    return LibraryRoot(
      id: row.id,
      path: row.path,
      createdAt: row.createdAt.toUtc(),
      lastScanAt: row.lastScanAt?.toUtc(),
    );
  }

  LibraryTrack _mapTrack(TrackRow row) {
    return LibraryTrack(
      id: row.id,
      rootId: row.rootId,
      relativePath: row.relativePath,
      fileName: row.fileName,
      fileSize: row.fileSize,
      fileMtimeNs: row.fileMtimeNs,
      title: row.title,
      artist: row.artist,
      album: row.album,
      albumArtist: row.albumArtist,
      genre: row.genre,
      year: row.year,
      trackNumber: row.trackNumber,
      discNumber: row.discNumber,
      durationMs: row.durationMs,
      sampleRate: row.sampleRate,
      channels: row.channels,
      bitDepth: row.bitDepth,
      coverRelPath: row.coverRelPath,
      coverMime: row.coverMime,
      coverSha256: row.coverSha256,
      isMissing: row.isMissing,
      missingAt: row.missingAt?.toUtc(),
      addedAt: row.addedAt.toUtc(),
      updatedAt: row.updatedAt.toUtc(),
      lastSeenAt: row.lastSeenAt.toUtc(),
    );
  }

  ScanSummary _mapScanRun(ScanRunRow row) {
    return ScanSummary(
      id: row.id,
      rootId: row.rootId,
      startedAt: row.startedAt.toUtc(),
      finishedAt: row.finishedAt.toUtc(),
      added: row.added,
      updated: row.updated,
      unchanged: row.unchanged,
      missing: row.missing,
      errors: row.errors,
      errorText: row.errorText,
    );
  }

  static DateTime _now() {
    final now = DateTime.now().toUtc();
    return DateTime.fromMillisecondsSinceEpoch(
      (now.millisecondsSinceEpoch ~/ 1000) * 1000,
      isUtc: true,
    );
  }

  /// Formats a fixed-width UTC timestamp so lexical order equals time order.
  static String _formatRecentTimestamp(DateTime value) {
    final utc = value.toUtc();
    String two(int part) => part.toString().padLeft(2, '0');
    final fraction = (utc.millisecond * 1000 + utc.microsecond)
        .toString()
        .padLeft(6, '0');
    return '${utc.year.toString().padLeft(4, '0')}-${two(utc.month)}-'
        '${two(utc.day)}T${two(utc.hour)}:${two(utc.minute)}:'
        '${two(utc.second)}.${fraction}Z';
  }

  static bool _samePath(String a, String b) => _pathKey(a) == _pathKey(b);

  static bool _isNested(String parent, String candidate) {
    return p.isWithin(_pathKey(parent), _pathKey(candidate));
  }

  static String _pathKey(String path) {
    final normalized = p.normalize(path);
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  static bool _isSupportedAudioFile(String path) {
    return _supportedAudioExtensions.contains(p.extension(path).toLowerCase());
  }

  static String _resolveTitle(String? title, String relativePath) {
    final trimmed = title?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return p.posix.basenameWithoutExtension(relativePath);
  }

  static String _formatFileError(String relativePath, Object error) {
    return '$relativePath: $error';
  }

  static String _boundErrorText(String text) {
    if (text.length <= maxScanErrorTextLength) return text;
    return text.substring(0, maxScanErrorTextLength);
  }
}

class _ScannedFile {
  const _ScannedFile({required this.relativePath, required this.absolutePath});

  final String relativePath;
  final String absolutePath;
}

class _QuerySpec {
  const _QuerySpec({
    required this.normalizedSearch,
    required this.sort,
    required this.keyColumn,
    required this.nullableKey,
    required this.effectiveAscending,
    required this.fingerprint,
  });

  factory _QuerySpec.forQuery(TrackQuery query) {
    final normalizedSearch = LibraryStore._normalizeSearchQuery(query.search);
    final sort = query.sort;
    final ascending = sort.direction == SortDirection.asc;
    final String keyColumn;
    final bool nullableKey;
    final bool effectiveAscending;
    switch (sort.field) {
      case TrackSortField.custom:
        keyColumn = 'manual_rank';
        nullableKey = false;
        effectiveAscending = true;
      case TrackSortField.title:
        keyColumn = 'sort_title';
        nullableKey = false;
        effectiveAscending = ascending;
      case TrackSortField.artist:
        keyColumn = 'sort_artist';
        nullableKey = false;
        effectiveAscending = ascending;
      case TrackSortField.album:
        keyColumn = 'sort_album';
        nullableKey = false;
        effectiveAscending = ascending;
      case TrackSortField.year:
        keyColumn = 'year';
        nullableKey = true;
        effectiveAscending = ascending;
      case TrackSortField.duration:
        keyColumn = 'duration_ms';
        nullableKey = true;
        effectiveAscending = ascending;
      case TrackSortField.recentlyAdded:
        keyColumn = 'added_at';
        nullableKey = false;
        effectiveAscending = ascending;
    }
    return _QuerySpec(
      normalizedSearch: normalizedSearch,
      sort: sort,
      keyColumn: keyColumn,
      nullableKey: nullableKey,
      effectiveAscending: effectiveAscending,
      fingerprint: LibraryStore._queryFingerprint(normalizedSearch, sort),
    );
  }

  final String? normalizedSearch;
  final TrackSort sort;
  final String keyColumn;
  final bool nullableKey;
  final bool effectiveAscending;
  final String fingerprint;

  bool get keyIsText =>
      sort.field == TrackSortField.title ||
      sort.field == TrackSortField.artist ||
      sort.field == TrackSortField.album;
}

class _SqlWhere {
  const _SqlWhere(this.sql, this.variables);

  final String sql;
  final List<Variable<Object>> variables;
}

class _CursorPosition {
  const _CursorPosition({required this.key, required this.id});

  final Object? key;
  final String id;
}

class _AlbumAccumulator {
  _AlbumAccumulator({
    required this.album,
    required this.albumArtist,
    required this.firstManualRank,
    required this.firstId,
  }) : albumSortKey = normalizeSortKey(album),
       albumArtistSortKey = normalizeSortKey(albumArtist);

  final String? album;
  final String? albumArtist;
  final String albumSortKey;
  final String albumArtistSortKey;
  final int firstManualRank;
  final String firstId;

  int trackCount = 0;
  int? year;
  String? coverRelPath;
  String? coverMime;
  String? coverSha256;

  void add({
    required String? coverRelPath,
    required String? coverMime,
    required String? coverSha256,
    required int? year,
  }) {
    trackCount++;
    if (this.coverRelPath == null && coverRelPath != null) {
      this.coverRelPath = coverRelPath;
      this.coverMime = coverMime;
      this.coverSha256 = coverSha256;
    }
    if (this.year == null && year != null) {
      this.year = year;
    }
  }

  AlbumSummary toSummary() {
    return AlbumSummary(
      album: album,
      albumArtist: albumArtist,
      trackCount: trackCount,
      coverRelPath: coverRelPath,
      coverMime: coverMime,
      coverSha256: coverSha256,
      year: year,
    );
  }
}
