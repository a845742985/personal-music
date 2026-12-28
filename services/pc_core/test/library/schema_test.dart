import 'package:drift/native.dart';
import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import '../support/sqlite_test_setup.dart';

Future<Set<String>> _columns(AppDatabase db, String table) async {
  final rows = await db.customSelect("PRAGMA table_info('$table')").get();
  return rows.map((row) => row.data['name']! as String).toSet();
}

Future<List<Map<String, Object?>>> _foreignKeys(
  AppDatabase db,
  String table,
) async {
  final rows = await db.customSelect("PRAGMA foreign_key_list('$table')").get();
  return rows.map((row) => Map<String, Object?>.of(row.data)).toList();
}

/// Column lists of every unique index/constraint on [table] (including the
/// implicit indexes backing primary keys and table-level UNIQUE constraints),
/// joined with commas so they can be compared as strings.
Future<Set<String>> _uniqueColumnKeys(AppDatabase db, String table) async {
  final result = <String>{};
  final indexes = await db.customSelect("PRAGMA index_list('$table')").get();
  for (final index in indexes) {
    if (index.data['unique'] != 1) continue;
    final name = index.data['name']! as String;
    final info = await db.customSelect("PRAGMA index_info('$name')").get();
    result.add(info.map((row) => row.data['name']! as String).join(','));
  }
  return result;
}

void main() {
  configureSqliteForTests();

  late AppDatabase db;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() async {
    await db.close();
  });

  test('schema version 6 creates all tables, columns, and indices', () async {
    await db.customSelect('SELECT 1').get();

    expect(db.schemaVersion, 6);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.data.values.first, 6);

    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    final tableNames = tables.map((row) => row.data['name']! as String).toSet();
    expect(
      tableNames,
      containsAll(<String>[
        'library_roots',
        'tracks',
        'scan_runs',
        'library_state',
        'playback_state',
        'playlists',
        'playlist_items',
        'favorite_tracks',
        'recent_plays',
      ]),
    );

    expect(await _columns(db, 'library_roots'), <String>{
      'id',
      'path',
      'created_at',
      'last_scan_at',
    });

    expect(await _columns(db, 'tracks'), <String>{
      'id',
      'root_id',
      'relative_path',
      'file_name',
      'file_size',
      'file_mtime_ns',
      'title',
      'artist',
      'album',
      'album_artist',
      'genre',
      'year',
      'track_number',
      'disc_number',
      'duration_ms',
      'sample_rate',
      'channels',
      'bit_depth',
      'cover_rel_path',
      'cover_mime',
      'cover_sha256',
      'is_missing',
      'missing_at',
      'added_at',
      'updated_at',
      'last_seen_at',
      'manual_rank',
      'sort_title',
      'sort_artist',
      'sort_album',
      'search_text',
    });

    expect(await _columns(db, 'library_state'), <String>{
      'id',
      'order_revision',
      'updated_at',
    });
    final state = await db
        .customSelect('SELECT id, order_revision FROM library_state')
        .getSingle();
    expect(state.data['id'], 1);
    expect(state.data['order_revision'], 0);

    expect(await _columns(db, 'playback_state'), <String>{
      'id',
      'queue_json',
      'current_index',
      'position_ms',
      'play_mode',
      'volume',
      'updated_at',
    });
    final playbackRows = await db
        .customSelect(
          'SELECT id, queue_json, current_index, position_ms, play_mode, '
          'volume, updated_at FROM playback_state',
        )
        .get();
    expect(playbackRows, hasLength(1));
    final playback = playbackRows.single.data;
    expect(playback['id'], 1);
    expect(playback['queue_json'], '[]');
    expect(playback['current_index'], -1);
    expect(playback['position_ms'], 0);
    expect(playback['play_mode'], 'sequential');
    expect(playback['volume'], 1.0);
    expect(playback['updated_at'], isA<int>());

    expect(await _columns(db, 'playlists'), <String>{
      'id',
      'name',
      'description',
      'version',
      'create_request_id',
      'created_at',
      'updated_at',
    });
    expect(await _columns(db, 'playlist_items'), <String>{
      'playlist_id',
      'track_id',
      'position',
    });
    final emptyPlaylists = await db
        .customSelect('SELECT COUNT(*) AS count FROM playlists')
        .getSingle();
    expect(emptyPlaylists.data['count'], 0);
    final emptyPlaylistItems = await db
        .customSelect('SELECT COUNT(*) AS count FROM playlist_items')
        .getSingle();
    expect(emptyPlaylistItems.data['count'], 0);

    // Schema v5: PC-local favorites keyed by an arbitrary track ID, with a
    // required text timestamp and no foreign key to tracks.
    expect(await _columns(db, 'favorite_tracks'), <String>{
      'track_id',
      'created_at',
    });
    final favoriteColumns = await db
        .customSelect("PRAGMA table_info('favorite_tracks')")
        .get();
    expect(favoriteColumns, hasLength(2));
    final trackIdColumn = favoriteColumns.singleWhere(
      (row) => row.data['name'] == 'track_id',
    );
    expect(trackIdColumn.data['pk'], 1);
    expect(trackIdColumn.data['notnull'], 1);
    final createdAtColumn = favoriteColumns.singleWhere(
      (row) => row.data['name'] == 'created_at',
    );
    expect(createdAtColumn.data['pk'], 0);
    expect(createdAtColumn.data['notnull'], 1);
    final emptyFavorites = await db
        .customSelect('SELECT COUNT(*) AS count FROM favorite_tracks')
        .getSingle();
    expect(emptyFavorites.data['count'], 0);

    // Schema v6: recent plays keyed by an arbitrary track ID, with a required
    // fixed-width text timestamp and no foreign key to tracks.
    expect(await _columns(db, 'recent_plays'), <String>{
      'track_id',
      'played_at',
    });
    final recentColumns = await db
        .customSelect("PRAGMA table_info('recent_plays')")
        .get();
    expect(recentColumns, hasLength(2));
    final recentTrackIdColumn = recentColumns.singleWhere(
      (row) => row.data['name'] == 'track_id',
    );
    expect(recentTrackIdColumn.data['pk'], 1);
    expect(recentTrackIdColumn.data['notnull'], 1);
    final playedAtColumn = recentColumns.singleWhere(
      (row) => row.data['name'] == 'played_at',
    );
    expect(playedAtColumn.data['pk'], 0);
    expect(playedAtColumn.data['notnull'], 1);
    final emptyRecent = await db
        .customSelect('SELECT COUNT(*) AS count FROM recent_plays')
        .getSingle();
    expect(emptyRecent.data['count'], 0);

    final indices = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'index'")
        .get();
    final indexNames = indices
        .map((row) => row.data['name']! as String)
        .toSet();
    expect(
      indexNames,
      containsAll(<String>[
        'idx_tracks_manual_order',
        'idx_tracks_sort_title',
        'idx_tracks_sort_artist',
        'idx_tracks_sort_album',
        'idx_tracks_year',
        'idx_tracks_duration',
        'idx_tracks_added',
      ]),
    );

    expect(await _columns(db, 'scan_runs'), <String>{
      'id',
      'root_id',
      'started_at',
      'finished_at',
      'added',
      'updated',
      'unchanged',
      'missing',
      'errors',
      'error_text',
    });
  });

  test('foreign keys and unique constraints are present', () async {
    await db.customSelect('SELECT 1').get();

    final fkEnabled = await db.customSelect('PRAGMA foreign_keys').getSingle();
    expect(fkEnabled.data.values.first, 1);

    for (final table in <String>['tracks', 'scan_runs']) {
      final fks = await _foreignKeys(db, table);
      expect(fks, hasLength(1), reason: table);
      expect(fks.single['table'], 'library_roots', reason: table);
      expect(fks.single['from'], 'root_id', reason: table);
      expect(fks.single['to'], 'id', reason: table);
    }

    // Playback state stores queue IDs as JSON and intentionally has no
    // foreign keys to tracks.
    expect(await _foreignKeys(db, 'playback_state'), isEmpty);

    // Playlist members reference their playlist with ON DELETE CASCADE and
    // deliberately have no foreign key to tracks.
    final playlistItemFks = await _foreignKeys(db, 'playlist_items');
    expect(playlistItemFks, hasLength(1));
    expect(playlistItemFks.single['table'], 'playlists');
    expect(playlistItemFks.single['from'], 'playlist_id');
    expect(playlistItemFks.single['to'], 'id');
    expect(playlistItemFks.single['on_delete'], 'CASCADE');
    expect(await _foreignKeys(db, 'playlists'), isEmpty);
    expect(await _foreignKeys(db, 'library_state'), isEmpty);
    // Favorites are PC-local and deliberately have no foreign key to tracks.
    expect(await _foreignKeys(db, 'favorite_tracks'), isEmpty);
    // Recent plays follow the same rule so stale IDs stay representable.
    expect(await _foreignKeys(db, 'recent_plays'), isEmpty);

    expect(
      await _uniqueColumnKeys(db, 'tracks'),
      contains('root_id,relative_path'),
    );
    expect(
      await _uniqueColumnKeys(db, 'playlists'),
      containsAll(<String>['id', 'create_request_id']),
    );
    expect(
      await _uniqueColumnKeys(db, 'playlist_items'),
      containsAll(<String>['playlist_id,position', 'playlist_id,track_id']),
    );
    expect(
      await _uniqueColumnKeys(db, 'favorite_tracks'),
      contains('track_id'),
    );
    expect(await _uniqueColumnKeys(db, 'recent_plays'), contains('track_id'));
  });

  test('foreign keys are enforced by SQLite', () async {
    final now = DateTime.utc(2026, 1, 1);
    await expectLater(
      db
          .into(db.scanRuns)
          .insert(
            ScanRunRow(
              id: 'run-without-root',
              rootId: 'missing-root',
              startedAt: now,
              finishedAt: now,
              added: 0,
              updated: 0,
              unchanged: 0,
              missing: 0,
              errors: 0,
              errorText: null,
            ),
          ),
      throwsA(isA<Exception>()),
    );
  });

  test(
    'playlist constraints allow multiple NULL request IDs and unknown tracks',
    () async {
      await db.customSelect('SELECT 1').get();
      final now = DateTime.utc(2026, 1, 1);

      PlaylistRow playlist(String id, {String? requestId}) {
        return PlaylistRow(
          id: id,
          name: 'Playlist $id',
          description: '',
          version: 1,
          createRequestId: requestId,
          createdAt: now,
          updatedAt: now,
        );
      }

      PlaylistItemRow item(String playlistId, String trackId, int position) {
        return PlaylistItemRow(
          playlistId: playlistId,
          trackId: trackId,
          position: position,
        );
      }

      // A member requires an existing playlist.
      await expectLater(
        db.into(db.playlistItems).insert(item('missing', 'track-1', 0)),
        throwsA(isA<Exception>()),
      );

      // Multiple NULL request IDs are allowed; a duplicate non-null ID is not.
      await db.into(db.playlists).insert(playlist('p1'));
      await db.into(db.playlists).insert(playlist('p2'));
      await db.into(db.playlists).insert(playlist('p3', requestId: 'req-1'));
      await expectLater(
        db.into(db.playlists).insert(playlist('p4', requestId: 'req-1')),
        throwsA(isA<Exception>()),
      );

      // Description and version defaults are applied when omitted.
      await db.customStatement(
        'INSERT INTO playlists (id, name, created_at, updated_at) '
        "VALUES ('p-default', 'Default', 1, 2)",
      );
      final defaults = await (db.select(
        db.playlists,
      )..where((t) => t.id.equals('p-default'))).getSingle();
      expect(defaults.description, '');
      expect(defaults.version, 1);
      expect(defaults.createRequestId, isNull);

      // There is no foreign key to tracks: unknown track IDs can be stored.
      await db.into(db.playlistItems).insert(item('p1', 'unknown-track', 0));
      await expectLater(
        db.into(db.playlistItems).insert(item('p1', 'unknown-track', 1)),
        throwsA(isA<Exception>()),
      );
      await expectLater(
        db.into(db.playlistItems).insert(item('p1', 'other-track', 0)),
        throwsA(isA<Exception>()),
      );
      await db.into(db.playlistItems).insert(item('p2', 'unknown-track', 0));

      // Deleting a playlist cascades to its own members only.
      await (db.delete(db.playlists)..where((t) => t.id.equals('p1'))).go();
      final remaining = await db.select(db.playlistItems).get();
      expect(remaining.map((row) => row.playlistId), <String>['p2']);
    },
  );

  test(
    'favorite_tracks accepts arbitrary IDs, requires timestamps, and is unique',
    () async {
      await db.customSelect('SELECT 1').get();
      const first = '2026-01-01T00:00:00.000Z';
      const second = '2026-01-01T00:00:01.000Z';

      // No foreign key to tracks: unknown, missing, and deleted track IDs can
      // all be stored and removed only explicitly.
      await db
          .into(db.favoriteTracks)
          .insert(
            const FavoriteTrackRow(trackId: 'unknown-track', createdAt: first),
          );
      await db
          .into(db.favoriteTracks)
          .insert(const FavoriteTrackRow(trackId: '', createdAt: first));
      final rows = await db
          .customSelect(
            'SELECT track_id FROM favorite_tracks ORDER BY rowid ASC',
          )
          .get();
      expect(rows.map((row) => row.data['track_id']).toList(), <String>[
        'unknown-track',
        '',
      ]);

      // The primary key is track_id: a duplicate is rejected even when the
      // timestamp differs.
      await expectLater(
        db
            .into(db.favoriteTracks)
            .insert(
              const FavoriteTrackRow(
                trackId: 'unknown-track',
                createdAt: second,
              ),
            ),
        throwsA(isA<Exception>()),
      );
      // created_at and track_id are NOT NULL.
      await expectLater(
        db.customStatement(
          "INSERT INTO favorite_tracks (track_id) VALUES ('no-timestamp')",
        ),
        throwsA(isA<Exception>()),
      );
      await expectLater(
        db.customStatement(
          "INSERT INTO favorite_tracks (created_at) VALUES ('$second')",
        ),
        throwsA(isA<Exception>()),
      );
      final after = await db.select(db.favoriteTracks).get();
      expect(after.map((row) => row.trackId).toSet(), <String>{
        'unknown-track',
        '',
      });
    },
  );

  test(
    'recent_plays accepts arbitrary IDs, requires timestamps, and is unique',
    () async {
      await db.customSelect('SELECT 1').get();
      const first = '2026-01-01T00:00:00.000000Z';
      const second = '2026-01-01T00:00:01.000000Z';

      // No foreign key to tracks: unknown, missing, and deleted track IDs can
      // all be stored and removed only explicitly.
      await db
          .into(db.recentPlays)
          .insert(
            const RecentPlayRow(trackId: 'unknown-track', playedAt: first),
          );
      await db
          .into(db.recentPlays)
          .insert(const RecentPlayRow(trackId: '', playedAt: first));
      final rows = await db
          .customSelect('SELECT track_id FROM recent_plays ORDER BY rowid ASC')
          .get();
      expect(rows.map((row) => row.data['track_id']).toList(), <String>[
        'unknown-track',
        '',
      ]);

      // The primary key is track_id: a duplicate is rejected even when the
      // timestamp differs.
      await expectLater(
        db
            .into(db.recentPlays)
            .insert(
              const RecentPlayRow(trackId: 'unknown-track', playedAt: second),
            ),
        throwsA(isA<Exception>()),
      );
      // played_at and track_id are NOT NULL.
      await expectLater(
        db.customStatement(
          "INSERT INTO recent_plays (track_id) VALUES ('no-timestamp')",
        ),
        throwsA(isA<Exception>()),
      );
      await expectLater(
        db.customStatement(
          "INSERT INTO recent_plays (played_at) VALUES ('$second')",
        ),
        throwsA(isA<Exception>()),
      );
      final after = await db.select(db.recentPlays).get();
      expect(after.map((row) => row.trackId).toSet(), <String>{
        'unknown-track',
        '',
      });
    },
  );
}
