import 'package:drift/drift.dart';

import 'sort_keys.dart';

part 'app_database.g.dart';

int _unixNowSeconds() => DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;

const List<String> _v2IndexStatements = <String>[
  'CREATE INDEX IF NOT EXISTS idx_tracks_manual_order ON tracks (manual_rank, id)',
  'CREATE INDEX IF NOT EXISTS idx_tracks_sort_title ON tracks (sort_title, id)',
  'CREATE INDEX IF NOT EXISTS idx_tracks_sort_artist ON tracks (sort_artist, id)',
  'CREATE INDEX IF NOT EXISTS idx_tracks_sort_album ON tracks (sort_album, id)',
  'CREATE INDEX IF NOT EXISTS idx_tracks_year ON tracks (year, id)',
  'CREATE INDEX IF NOT EXISTS idx_tracks_duration ON tracks (duration_ms, id)',
  'CREATE INDEX IF NOT EXISTS idx_tracks_added ON tracks (added_at, id)',
];

/// Manually added library roots.
@DataClassName('LibraryRootRow')
class LibraryRoots extends Table {
  @override
  String get tableName => 'library_roots';

  TextColumn get id => text()();
  TextColumn get path => text()();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get lastScanAt =>
      dateTime().nullable().named('last_scan_at')();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

/// One row per recognized audio file. IDs are stable UUIDs assigned on first
/// successful scan; missing files keep their row, ID, and metadata.
@DataClassName('TrackRow')
@TableIndex(name: 'idx_tracks_manual_order', columns: {#manualRank, #id})
@TableIndex(name: 'idx_tracks_sort_title', columns: {#sortTitle, #id})
@TableIndex(name: 'idx_tracks_sort_artist', columns: {#sortArtist, #id})
@TableIndex(name: 'idx_tracks_sort_album', columns: {#sortAlbum, #id})
@TableIndex(name: 'idx_tracks_year', columns: {#year, #id})
@TableIndex(name: 'idx_tracks_duration', columns: {#durationMs, #id})
@TableIndex(name: 'idx_tracks_added', columns: {#addedAt, #id})
class Tracks extends Table {
  @override
  String get tableName => 'tracks';

  TextColumn get id => text()();
  TextColumn get rootId => text().named('root_id')();
  TextColumn get relativePath => text().named('relative_path')();
  TextColumn get fileName => text().named('file_name')();
  IntColumn get fileSize => integer().named('file_size')();
  IntColumn get fileMtimeNs => integer().named('file_mtime_ns')();
  TextColumn get title => text()();
  TextColumn get artist => text().nullable()();
  TextColumn get album => text().nullable()();
  TextColumn get albumArtist => text().nullable().named('album_artist')();
  TextColumn get genre => text().nullable()();
  IntColumn get year => integer().nullable()();
  IntColumn get trackNumber => integer().nullable().named('track_number')();
  IntColumn get discNumber => integer().nullable().named('disc_number')();
  IntColumn get durationMs => integer().nullable().named('duration_ms')();
  IntColumn get sampleRate => integer().nullable().named('sample_rate')();
  IntColumn get channels => integer().nullable()();
  IntColumn get bitDepth => integer().nullable().named('bit_depth')();
  TextColumn get coverRelPath => text().nullable().named('cover_rel_path')();
  TextColumn get coverMime => text().nullable().named('cover_mime')();
  TextColumn get coverSha256 => text().nullable().named('cover_sha256')();
  BoolColumn get isMissing =>
      boolean().withDefault(const Constant(false)).named('is_missing')();
  DateTimeColumn get missingAt => dateTime().nullable().named('missing_at')();
  DateTimeColumn get addedAt => dateTime().named('added_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();
  DateTimeColumn get lastSeenAt => dateTime().named('last_seen_at')();

  /// 1-based position in the user's manual order. New tracks append with
  /// max + 1; [LibraryStore.saveManualOrder] compacts to 1..N.
  IntColumn get manualRank =>
      integer().withDefault(const Constant(0)).named('manual_rank')();

  /// Stored normalized sort keys (see `sort_keys.dart`).
  TextColumn get sortTitle =>
      text().withDefault(const Constant('')).named('sort_title')();
  TextColumn get sortArtist =>
      text().withDefault(const Constant('')).named('sort_artist')();
  TextColumn get sortAlbum =>
      text().withDefault(const Constant('')).named('sort_album')();

  /// Stored normalized search haystack (title, artist, album, album artist).
  TextColumn get searchText =>
      text().withDefault(const Constant('')).named('search_text')();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};

  @override
  List<Set<Column<Object>>>? get uniqueKeys => <Set<Column<Object>>>[
    <Column<Object>>{rootId, relativePath},
  ];

  @override
  List<String> get customConstraints => <String>[
    'FOREIGN KEY (root_id) REFERENCES library_roots(id)',
  ];
}

/// Stored summary for every completed or aborted scan.
@DataClassName('ScanRunRow')
class ScanRuns extends Table {
  @override
  String get tableName => 'scan_runs';

  TextColumn get id => text()();
  TextColumn get rootId => text().named('root_id')();
  DateTimeColumn get startedAt => dateTime().named('started_at')();
  DateTimeColumn get finishedAt => dateTime().named('finished_at')();
  IntColumn get added => integer()();
  IntColumn get updated => integer()();
  IntColumn get unchanged => integer()();
  IntColumn get missing => integer()();
  IntColumn get errors => integer()();
  TextColumn get errorText => text().nullable().named('error_text')();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};

  @override
  List<String> get customConstraints => <String>[
    'FOREIGN KEY (root_id) REFERENCES library_roots(id)',
  ];
}

/// Singleton row (`id = 1`) holding the manual-order revision.
@DataClassName('LibraryStateRow')
class LibraryState extends Table {
  @override
  String get tableName => 'library_state';

  IntColumn get id => integer()();
  IntColumn get orderRevision =>
      integer().withDefault(const Constant(0)).named('order_revision')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

/// Singleton row (`id = 1`) holding the persisted offline playback state.
@DataClassName('PlaybackStateRow')
class PlaybackStates extends Table {
  @override
  String get tableName => 'playback_state';

  IntColumn get id => integer()();
  TextColumn get queueJson => text().named('queue_json')();
  IntColumn get currentIndex => integer().named('current_index')();
  IntColumn get positionMs => integer().named('position_ms')();
  TextColumn get playMode => text().named('play_mode')();
  RealColumn get volume => real()();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

/// One row per playlist. [createRequestId] makes creation idempotent per
/// client request; SQLite allows multiple NULLs in this UNIQUE column.
@DataClassName('PlaylistRow')
class Playlists extends Table {
  @override
  String get tableName => 'playlists';

  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  IntColumn get version => integer().withDefault(const Constant(1))();
  TextColumn get createRequestId =>
      text().nullable().named('create_request_id')();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};

  @override
  List<Set<Column<Object>>>? get uniqueKeys => <Set<Column<Object>>>[
    <Column<Object>>{createRequestId},
  ];
}

/// Dense, zero-based membership rows of a playlist. There is deliberately no
/// foreign key to `tracks`: missing files and stale IDs stay representable.
@DataClassName('PlaylistItemRow')
class PlaylistItems extends Table {
  @override
  String get tableName => 'playlist_items';

  TextColumn get playlistId => text().named('playlist_id')();
  TextColumn get trackId => text().named('track_id')();
  IntColumn get position => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{playlistId, position};

  @override
  List<Set<Column<Object>>>? get uniqueKeys => <Set<Column<Object>>>[
    <Column<Object>>{playlistId, trackId},
  ];

  @override
  List<String> get customConstraints => <String>[
    'FOREIGN KEY (playlist_id) REFERENCES playlists(id) ON DELETE CASCADE',
  ];
}

/// PC-local favorite tracks. There is deliberately no foreign key to
/// `tracks`: stale or unknown IDs stay representable and can be removed with
/// an explicit unfavorite. `created_at` is a UTC ISO-8601 text timestamp so
/// `ORDER BY created_at, rowid` is chronological.
@DataClassName('FavoriteTrackRow')
class FavoriteTracks extends Table {
  @override
  String get tableName => 'favorite_tracks';

  TextColumn get trackId => text().named('track_id')();
  TextColumn get createdAt => text().named('created_at')();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{trackId};
}

/// PC-local recently played tracks, newest first by `played_at` with rowid
/// as the tie-break. There is deliberately no foreign key to `tracks`: stale
/// IDs stay representable and can be cleaned with an explicit clear, while
/// [LibraryStore.listRecentTracks] joins `tracks` for materialized rows.
/// `played_at` is a fixed-width UTC ISO-8601 text timestamp
/// (`yyyy-MM-ddTHH:mm:ss.mmmuuuZ`) so lexical order equals time order.
@DataClassName('RecentPlayRow')
class RecentPlays extends Table {
  @override
  String get tableName => 'recent_plays';

  TextColumn get trackId => text().named('track_id')();
  TextColumn get playedAt => text().named('played_at')();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{trackId};
}

/// Drift database for the PC library. Schema version 3 adds the singleton
/// playback-state row; version 2 added manual order, stored sort/search keys,
/// and the singleton order-revision row; version 4 adds playlists and
/// playlist members; version 5 adds PC-local favorite tracks; version 6 adds
/// recent plays.
@DriftDatabase(
  tables: [
    LibraryRoots,
    Tracks,
    ScanRuns,
    LibraryState,
    PlaybackStates,
    Playlists,
    PlaylistItems,
    FavoriteTracks,
    RecentPlays,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _seedLibraryState();
      await _seedPlaybackState();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await _migrateFromV1(m);
      }
      if (from < 3) {
        await _migrateFromV2(m);
      }
      if (from < 4) {
        await _migrateFromV3(m);
      }
      if (from < 5) {
        await _migrateFromV4(m);
      }
      if (from < 6) {
        await _migrateFromV5(m);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  Future<void> _seedLibraryState() async {
    await customStatement(
      'INSERT INTO library_state (id, order_revision, updated_at) '
      'VALUES (1, 0, ?)',
      <Object?>[_unixNowSeconds()],
    );
  }

  /// Seeds the singleton playback-state row with the default offline state.
  Future<void> _seedPlaybackState() async {
    await customStatement(
      'INSERT INTO playback_state '
      '(id, queue_json, current_index, position_ms, play_mode, volume, '
      'updated_at) VALUES (1, \'[]\', -1, 0, \'sequential\', 1.0, ?)',
      <Object?>[_unixNowSeconds()],
    );
  }

  /// Upgrades a v2 database to v3 by adding the playback-state table and
  /// seeding its default singleton row. Existing library rows are untouched.
  Future<void> _migrateFromV2(Migrator m) async {
    await m.createTable(playbackStates);
    await _seedPlaybackState();
  }

  /// Upgrades a v3 database to v4 by adding the two playlist tables. Existing
  /// library, manual-order, and playback rows are untouched.
  Future<void> _migrateFromV3(Migrator m) async {
    await m.createTable(playlists);
    await m.createTable(playlistItems);
  }

  /// Upgrades a v4 database to v5 by adding the empty favorite-tracks table.
  /// Existing library, order, playback, and playlist rows are untouched.
  Future<void> _migrateFromV4(Migrator m) async {
    await m.createTable(favoriteTracks);
  }

  /// Upgrades a v5 database to v6 by adding the empty recent-plays table.
  /// Existing library, order, playback, playlist, and favorite rows are
  /// untouched.
  Future<void> _migrateFromV5(Migrator m) async {
    await m.createTable(recentPlays);
  }

  /// Upgrades a v1 database in place without dropping rows, roots, scan runs,
  /// IDs, missing state, or metadata.
  Future<void> _migrateFromV1(Migrator m) async {
    await m.addColumn(tracks, tracks.manualRank);
    await m.addColumn(tracks, tracks.sortTitle);
    await m.addColumn(tracks, tracks.sortArtist);
    await m.addColumn(tracks, tracks.sortAlbum);
    await m.addColumn(tracks, tracks.searchText);
    await m.createTable(libraryState);
    await _seedLibraryState();
    for (final statement in _v2IndexStatements) {
      await customStatement(statement);
    }

    // v1 display order was (root_id, relative_path). Backfill manual ranks in
    // that order and compute stored sort/search keys from existing metadata.
    final rows = await customSelect(
      'SELECT id, title, artist, album, album_artist FROM tracks '
      'ORDER BY root_id ASC, relative_path ASC, id ASC',
    ).get();
    for (var index = 0; index < rows.length; index++) {
      final data = rows[index].data;
      final title = data['title'] as String;
      final artist = data['artist'] as String?;
      final album = data['album'] as String?;
      final albumArtist = data['album_artist'] as String?;
      await customStatement(
        'UPDATE tracks SET manual_rank = ?, sort_title = ?, sort_artist = ?, '
        'sort_album = ?, search_text = ? WHERE id = ?',
        <Object?>[
          index + 1,
          normalizeSortKey(title),
          normalizeSortKey(artist),
          normalizeSortKey(album),
          buildSearchText(
            title: title,
            artist: artist,
            album: album,
            albumArtist: albumArtist,
          ),
          data['id'],
        ],
      );
    }
  }
}
