import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../support/sqlite_test_setup.dart';
import 'library_test_utils.dart';

const String _rootAId = '11111111-1111-4111-8111-111111111111';
const String _rootBId = '22222222-2222-4222-8222-222222222222';
const String _trackAId = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const String _trackZId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const String _trackBId = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
const String _runAId = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
const String _runBId = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';
const String _sha256A =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

DateTime _utc(int seconds) {
  return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
}

class _MigrationContext {
  _MigrationContext({
    required this.tempDir,
    required this.databasePath,
    required this.coverDir,
    required this.rootADir,
    required this.rootBDir,
    required this.rootCDir,
  });

  final Directory tempDir;
  final String databasePath;
  final Directory coverDir;
  final Directory rootADir;
  final Directory rootBDir;
  final Directory rootCDir;
}

Future<_MigrationContext> _buildV1Database() async {
  final tempDir = Directory.systemTemp.createTempSync('pc_core_migration_');
  addTearDown(() {
    try {
      tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Best-effort cleanup.
    }
  });
  final rootADir = Directory(p.join(tempDir.path, 'music_a'))
    ..createSync(recursive: true);
  final rootBDir = Directory(p.join(tempDir.path, 'music_b'))
    ..createSync(recursive: true);
  final rootCDir = Directory(p.join(tempDir.path, 'music_c'))
    ..createSync(recursive: true);
  final coverDir = Directory(p.join(tempDir.path, 'covers'));
  final databasePath = p.join(tempDir.path, 'library.sqlite');

  final db = sqlite3.open(databasePath);
  try {
    db.execute('PRAGMA foreign_keys = ON');
    db.execute('''
      CREATE TABLE library_roots (
        id TEXT NOT NULL,
        path TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        last_scan_at INTEGER NULL,
        PRIMARY KEY (id)
      )
    ''');
    db.execute('''
      CREATE TABLE tracks (
        id TEXT NOT NULL,
        root_id TEXT NOT NULL,
        relative_path TEXT NOT NULL,
        file_name TEXT NOT NULL,
        file_size INTEGER NOT NULL,
        file_mtime_ns INTEGER NOT NULL,
        title TEXT NOT NULL,
        artist TEXT NULL,
        album TEXT NULL,
        album_artist TEXT NULL,
        genre TEXT NULL,
        year INTEGER NULL,
        track_number INTEGER NULL,
        disc_number INTEGER NULL,
        duration_ms INTEGER NULL,
        sample_rate INTEGER NULL,
        channels INTEGER NULL,
        bit_depth INTEGER NULL,
        cover_rel_path TEXT NULL,
        cover_mime TEXT NULL,
        cover_sha256 TEXT NULL,
        is_missing INTEGER NOT NULL DEFAULT 0,
        missing_at INTEGER NULL,
        added_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        last_seen_at INTEGER NOT NULL,
        PRIMARY KEY (id),
        UNIQUE (root_id, relative_path),
        FOREIGN KEY (root_id) REFERENCES library_roots(id)
      )
    ''');
    db.execute('''
      CREATE TABLE scan_runs (
        id TEXT NOT NULL,
        root_id TEXT NOT NULL,
        started_at INTEGER NOT NULL,
        finished_at INTEGER NOT NULL,
        added INTEGER NOT NULL,
        updated INTEGER NOT NULL,
        unchanged INTEGER NOT NULL,
        missing INTEGER NOT NULL,
        errors INTEGER NOT NULL,
        error_text TEXT NULL,
        PRIMARY KEY (id),
        FOREIGN KEY (root_id) REFERENCES library_roots(id)
      )
    ''');
    db.execute(
      'INSERT INTO library_roots (id, path, created_at, last_scan_at) '
      'VALUES (?, ?, ?, ?)',
      <Object?>[_rootAId, rootADir.path, 10, 105],
    );
    db.execute(
      'INSERT INTO library_roots (id, path, created_at, last_scan_at) '
      'VALUES (?, ?, ?, ?)',
      <Object?>[_rootBId, rootBDir.path, 20, 205],
    );
    final insertTrack =
        'INSERT INTO tracks (id, root_id, relative_path, file_name, '
        'file_size, file_mtime_ns, title, artist, album, album_artist, '
        'genre, year, track_number, disc_number, duration_ms, sample_rate, '
        'channels, bit_depth, cover_rel_path, cover_mime, cover_sha256, '
        'is_missing, missing_at, added_at, updated_at, last_seen_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, '
        '?, ?, ?, ?, ?, ?)';
    db.execute(insertTrack, <Object?>[
      _trackZId,
      _rootAId,
      'z/song 10.mp3',
      'song 10.mp3',
      1111,
      2222000,
      '曲 10',
      'Artist',
      'Album 10',
      'AA',
      'Rock',
      2000,
      10,
      1,
      200,
      44100,
      2,
      16,
      null,
      null,
      null,
      0,
      null,
      100,
      101,
      102,
    ]);
    db.execute(insertTrack, <Object?>[
      _trackAId,
      _rootAId,
      'a.mp3',
      'a.mp3',
      2222,
      3333000,
      '曲 2',
      'Singer',
      'Album 2',
      null,
      'Pop',
      null,
      2,
      null,
      100,
      null,
      null,
      null,
      'abc.png',
      'image/png',
      'abc',
      1,
      150,
      110,
      120,
      130,
    ]);
    db.execute(insertTrack, <Object?>[
      _trackBId,
      _rootBId,
      'b.mp3',
      'b.mp3',
      3333,
      4444000,
      '北京',
      '歌手',
      '专辑',
      '群星',
      null,
      2010,
      3,
      2,
      null,
      48000,
      1,
      24,
      null,
      null,
      null,
      0,
      null,
      200,
      201,
      202,
    ]);
    db.execute(
      'INSERT INTO scan_runs (id, root_id, started_at, finished_at, added, '
      'updated, unchanged, missing, errors, error_text) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      <Object?>[_runAId, _rootAId, 100, 105, 2, 1, 3, 4, 0, null],
    );
    db.execute(
      'INSERT INTO scan_runs (id, root_id, started_at, finished_at, added, '
      'updated, unchanged, missing, errors, error_text) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      <Object?>[_runBId, _rootBId, 200, 205, 1, 2, 3, 4, 1, 'per-file failure'],
    );
    db.execute('PRAGMA user_version = 1');
  } finally {
    db.dispose();
  }
  return _MigrationContext(
    tempDir: tempDir,
    databasePath: databasePath,
    coverDir: coverDir,
    rootADir: rootADir,
    rootBDir: rootBDir,
    rootCDir: rootCDir,
  );
}

/// Adds the v2 schema and some manual-order state on top of the v1 fixture,
/// producing a database that looks like one last opened by schema version 2.
Future<_MigrationContext> _buildV2Database() async {
  final ctx = await _buildV1Database();
  final db = sqlite3.open(ctx.databasePath);
  try {
    db.execute('PRAGMA foreign_keys = ON');
    db.execute(
      'ALTER TABLE tracks ADD COLUMN manual_rank INTEGER NOT NULL DEFAULT 0',
    );
    db.execute(
      "ALTER TABLE tracks ADD COLUMN sort_title TEXT NOT NULL DEFAULT ''",
    );
    db.execute(
      "ALTER TABLE tracks ADD COLUMN sort_artist TEXT NOT NULL DEFAULT ''",
    );
    db.execute(
      "ALTER TABLE tracks ADD COLUMN sort_album TEXT NOT NULL DEFAULT ''",
    );
    db.execute(
      "ALTER TABLE tracks ADD COLUMN search_text TEXT NOT NULL DEFAULT ''",
    );
    db.execute('''
      CREATE TABLE library_state (
        id INTEGER NOT NULL,
        order_revision INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (id)
      )
    ''');
    db.execute(
      'INSERT INTO library_state (id, order_revision, updated_at) '
      'VALUES (1, 7, 500)',
    );
    const v2Indexes = <String>[
      'CREATE INDEX idx_tracks_manual_order ON tracks (manual_rank, id)',
      'CREATE INDEX idx_tracks_sort_title ON tracks (sort_title, id)',
      'CREATE INDEX idx_tracks_sort_artist ON tracks (sort_artist, id)',
      'CREATE INDEX idx_tracks_sort_album ON tracks (sort_album, id)',
      'CREATE INDEX idx_tracks_year ON tracks (year, id)',
      'CREATE INDEX idx_tracks_duration ON tracks (duration_ms, id)',
      'CREATE INDEX idx_tracks_added ON tracks (added_at, id)',
    ];
    for (final statement in v2Indexes) {
      db.execute(statement);
    }
    db.execute('UPDATE tracks SET manual_rank = 2 WHERE id = ?', [_trackAId]);
    db.execute('UPDATE tracks SET manual_rank = 1 WHERE id = ?', [_trackZId]);
    db.execute('UPDATE tracks SET manual_rank = 3 WHERE id = ?', [_trackBId]);
    db.execute(
      "UPDATE tracks SET sort_title = 'kept-a', sort_artist = 'kept-artist', "
      "sort_album = 'kept-album', search_text = 'kept a' WHERE id = ?",
      [_trackAId],
    );
    db.execute(
      "UPDATE tracks SET sort_title = 'kept-z', search_text = 'kept z' "
      'WHERE id = ?',
      [_trackZId],
    );
    db.execute(
      "UPDATE tracks SET sort_title = 'kept-b', search_text = 'kept b' "
      'WHERE id = ?',
      [_trackBId],
    );
    db.execute('PRAGMA user_version = 2');
  } finally {
    db.dispose();
  }
  return ctx;
}

/// Adds the v3 playback-state table and a non-default saved row on top of the
/// v2 fixture, producing a database last opened by schema version 3.
Future<_MigrationContext> _buildV3Database() async {
  final ctx = await _buildV2Database();
  final db = sqlite3.open(ctx.databasePath);
  try {
    db.execute('PRAGMA foreign_keys = ON');
    db.execute('''
      CREATE TABLE playback_state (
        id INTEGER NOT NULL,
        queue_json TEXT NOT NULL,
        current_index INTEGER NOT NULL,
        position_ms INTEGER NOT NULL,
        play_mode TEXT NOT NULL,
        volume REAL NOT NULL,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (id)
      )
    ''');
    db.execute(
      'INSERT INTO playback_state (id, queue_json, current_index, position_ms, '
      'play_mode, volume, updated_at) VALUES (1, ?, 2, 42000, ?, 0.25, 777)',
      <Object?>['["$_trackBId","unknown-track-id","$_trackBId"]', 'shuffle'],
    );
    db.execute('PRAGMA user_version = 3');
  } finally {
    db.dispose();
  }
  return ctx;
}

/// Adds the v4 playlist tables and non-default playlist rows on top of the v3
/// fixture, producing a database last opened by schema version 4.
Future<_MigrationContext> _buildV4Database() async {
  final ctx = await _buildV3Database();
  final db = sqlite3.open(ctx.databasePath);
  try {
    db.execute('PRAGMA foreign_keys = ON');
    db.execute('''
      CREATE TABLE playlists (
        id TEXT NOT NULL,
        name TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        version INTEGER NOT NULL DEFAULT 1,
        create_request_id TEXT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (id),
        UNIQUE (create_request_id)
      )
    ''');
    db.execute('''
      CREATE TABLE playlist_items (
        playlist_id TEXT NOT NULL,
        track_id TEXT NOT NULL,
        position INTEGER NOT NULL,
        PRIMARY KEY (playlist_id, position),
        UNIQUE (playlist_id, track_id),
        FOREIGN KEY (playlist_id) REFERENCES playlists (id)
          ON DELETE CASCADE
      )
    ''');
    db.execute(
      'INSERT INTO playlists (id, name, description, version, '
      'create_request_id, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      <Object?>[
        'playlist-a',
        'Road Trip',
        'Saved from queue',
        3,
        'req-v4-a',
        300,
        305,
      ],
    );
    db.execute(
      'INSERT INTO playlists (id, name, description, version, '
      'create_request_id, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      <Object?>['playlist-b', 'Empty', '', 1, null, 400, 400],
    );
    const insertItem =
        'INSERT INTO playlist_items (playlist_id, track_id, position) '
        'VALUES (?, ?, ?)';
    db.execute(insertItem, <Object?>['playlist-a', _trackAId, 0]);
    db.execute(insertItem, <Object?>['playlist-a', _trackBId, 1]);
    db.execute(insertItem, <Object?>['playlist-a', 'unknown-track-id', 2]);
    db.execute('PRAGMA user_version = 4');
  } finally {
    db.dispose();
  }
  return ctx;
}

/// Adds the v5 favorite table and non-default favorite rows on top of the v4
/// fixture, producing a database last opened by schema version 5.
Future<_MigrationContext> _buildV5Database() async {
  final ctx = await _buildV4Database();
  final db = sqlite3.open(ctx.databasePath);
  try {
    db.execute('PRAGMA foreign_keys = ON');
    db.execute('''
      CREATE TABLE favorite_tracks (
        track_id TEXT NOT NULL,
        created_at TEXT NOT NULL,
        PRIMARY KEY (track_id)
      )
    ''');
    db.execute(
      'INSERT INTO favorite_tracks (track_id, created_at) VALUES (?, ?)',
      <Object?>[_trackAId, '2026-01-01T00:00:00.000Z'],
    );
    db.execute(
      'INSERT INTO favorite_tracks (track_id, created_at) VALUES (?, ?)',
      <Object?>['unknown-track-id', '2026-01-01T00:00:01.000Z'],
    );
    db.execute('PRAGMA user_version = 5');
  } finally {
    db.dispose();
  }
  return ctx;
}

/// Adds the v6 recent-plays table and rows on top of the v5 fixture,
/// producing a database last opened by schema version 6.
Future<_MigrationContext> _buildV6Database() async {
  final ctx = await _buildV5Database();
  final db = sqlite3.open(ctx.databasePath);
  try {
    db.execute('PRAGMA foreign_keys = ON');
    db.execute('''
      CREATE TABLE recent_plays (
        track_id TEXT NOT NULL,
        played_at TEXT NOT NULL,
        PRIMARY KEY (track_id)
      )
    ''');
    db.execute(
      'INSERT INTO recent_plays (track_id, played_at) VALUES (?, ?)',
      <Object?>[_trackBId, '2026-01-02T00:00:00.000000Z'],
    );
    db.execute(
      'INSERT INTO recent_plays (track_id, played_at) VALUES (?, ?)',
      <Object?>['unknown-track-id', '2026-01-02T00:00:01.000000Z'],
    );
    db.execute('PRAGMA user_version = 6');
  } finally {
    db.dispose();
  }
  return ctx;
}

List<Map<String, Object?>> _rawRows(String databasePath, String sql) {
  final db = sqlite3.open(databasePath);
  try {
    return <Map<String, Object?>>[
      for (final row in db.select(sql))
        <String, Object?>{for (final key in row.keys) key: row[key]},
    ];
  } finally {
    db.dispose();
  }
}

/// Columns present before v7; used to compare pre-existing rows across the
/// v7 migration without including the new columns.
const String _legacyLibraryRootColumns = 'id, path, created_at, last_scan_at';
const String _legacyTrackColumns =
    'id, root_id, relative_path, file_name, file_size, file_mtime_ns, title, '
    'artist, album, album_artist, genre, year, track_number, disc_number, '
    'duration_ms, sample_rate, channels, bit_depth, cover_rel_path, '
    'cover_mime, cover_sha256, is_missing, missing_at, added_at, updated_at, '
    'last_seen_at, manual_rank, sort_title, sort_artist, sort_album, search_text';

Future<AudioMetadata> _newReader(
  String absolutePath, {
  required bool includeCover,
}) async {
  return const AudioMetadata(title: 'New Song', artist: 'New Artist');
}

Map<String, Object?> _trackFields(LibraryTrack track) {
  return <String, Object?>{
    'id': track.id,
    'rootId': track.rootId,
    'relativePath': track.relativePath,
    'fileName': track.fileName,
    'fileSize': track.fileSize,
    'fileMtimeNs': track.fileMtimeNs,
    'title': track.title,
    'artist': track.artist,
    'album': track.album,
    'albumArtist': track.albumArtist,
    'genre': track.genre,
    'year': track.year,
    'trackNumber': track.trackNumber,
    'discNumber': track.discNumber,
    'durationMs': track.durationMs,
    'sampleRate': track.sampleRate,
    'channels': track.channels,
    'bitDepth': track.bitDepth,
    'coverRelPath': track.coverRelPath,
    'coverMime': track.coverMime,
    'coverSha256': track.coverSha256,
    'isMissing': track.isMissing,
    'missingAt': track.missingAt,
    'addedAt': track.addedAt,
    'updatedAt': track.updatedAt,
    'lastSeenAt': track.lastSeenAt,
  };
}

void main() {
  configureSqliteForTests();

  test('a hand-built v1 database migrates through v2, v3, v4, v5, and v6 '
      'to v7 '
      'preserving fields', () async {
    final ctx = await _buildV1Database();
    final store = await LibraryStore.open(
      databasePath: ctx.databasePath,
      coverCacheDir: ctx.coverDir.path,
    );
    var closed = false;
    addTearDown(() async {
      if (!closed) await store.close();
    });

    final manual = await store.loadManualOrder();
    expect(manual.orderRevision, 0);
    expect(manual.tracks.map((track) => track.relativePath), <String>[
      'a.mp3',
      'z/song 10.mp3',
      'b.mp3',
    ]);
    expect(manual.tracks.map((track) => track.id), <String>[
      _trackAId,
      _trackZId,
      _trackBId,
    ]);

    final playback = await store.loadPlaybackState();
    expect(playback.queueTrackIds, isEmpty);
    expect(playback.currentIndex, -1);
    expect(playback.positionMs, 0);
    expect(playback.playMode, 'sequential');
    expect(playback.volume, 1.0);

    // The v4 playlist, v5 favorites, and v6 recent-play tables exist.
    expect(await store.listPlaylists(), isEmpty);
    expect(await store.getPlaylist('missing-playlist-id'), isNull);
    expect(await store.listFavoriteTrackIds(), isEmpty);
    expect(await store.listRecentTrackIds(), isEmpty);
    // A migrated missing track row still exists and can be favorited.
    await store.setTrackFavorite(trackId: _trackAId, favorite: true);
    expect(await store.listFavoriteTrackIds(), <String>[_trackAId]);
    await store.setTrackFavorite(trackId: _trackAId, favorite: false);
    expect(await store.listFavoriteTrackIds(), isEmpty);
    // Recent plays work on the migrated schema, including for the missing row,
    // and do not alter favorites or manual order.
    await store.recordRecentPlay(_trackBId, playedAt: DateTime.utc(2026, 3, 1));
    await store.recordRecentPlay(
      _trackAId,
      playedAt: DateTime.utc(2026, 3, 1, 0, 0, 1),
    );
    expect(await store.listRecentTrackIds(), <String>[_trackAId, _trackBId]);
    expect(
      await store.listRecentTracks().then(
        (tracks) => tracks.map((track) => track.id).toList(),
      ),
      <String>[_trackAId, _trackBId],
    );
    expect((await store.listRecentTracks()).first.isMissing, isTrue);
    expect((await store.loadManualOrder()).orderRevision, 0);

    final trackA = manual.tracks[0];
    expect(_trackFields(trackA), <String, Object?>{
      'id': _trackAId,
      'rootId': _rootAId,
      'relativePath': 'a.mp3',
      'fileName': 'a.mp3',
      'fileSize': 2222,
      'fileMtimeNs': 3333000,
      'title': '曲 2',
      'artist': 'Singer',
      'album': 'Album 2',
      'albumArtist': null,
      'genre': 'Pop',
      'year': null,
      'trackNumber': 2,
      'discNumber': null,
      'durationMs': 100,
      'sampleRate': null,
      'channels': null,
      'bitDepth': null,
      'coverRelPath': 'abc.png',
      'coverMime': 'image/png',
      'coverSha256': 'abc',
      'isMissing': true,
      'missingAt': _utc(150),
      'addedAt': _utc(110),
      'updatedAt': _utc(120),
      'lastSeenAt': _utc(130),
    });

    final trackZ = manual.tracks[1];
    expect(_trackFields(trackZ), <String, Object?>{
      'id': _trackZId,
      'rootId': _rootAId,
      'relativePath': 'z/song 10.mp3',
      'fileName': 'song 10.mp3',
      'fileSize': 1111,
      'fileMtimeNs': 2222000,
      'title': '曲 10',
      'artist': 'Artist',
      'album': 'Album 10',
      'albumArtist': 'AA',
      'genre': 'Rock',
      'year': 2000,
      'trackNumber': 10,
      'discNumber': 1,
      'durationMs': 200,
      'sampleRate': 44100,
      'channels': 2,
      'bitDepth': 16,
      'coverRelPath': null,
      'coverMime': null,
      'coverSha256': null,
      'isMissing': false,
      'missingAt': null,
      'addedAt': _utc(100),
      'updatedAt': _utc(101),
      'lastSeenAt': _utc(102),
    });

    final trackB = manual.tracks[2];
    expect(_trackFields(trackB), <String, Object?>{
      'id': _trackBId,
      'rootId': _rootBId,
      'relativePath': 'b.mp3',
      'fileName': 'b.mp3',
      'fileSize': 3333,
      'fileMtimeNs': 4444000,
      'title': '北京',
      'artist': '歌手',
      'album': '专辑',
      'albumArtist': '群星',
      'genre': null,
      'year': 2010,
      'trackNumber': 3,
      'discNumber': 2,
      'durationMs': null,
      'sampleRate': 48000,
      'channels': 1,
      'bitDepth': 24,
      'coverRelPath': null,
      'coverMime': null,
      'coverSha256': null,
      'isMissing': false,
      'missingAt': null,
      'addedAt': _utc(200),
      'updatedAt': _utc(201),
      'lastSeenAt': _utc(202),
    });

    final roots = await store.listRoots();
    expect(roots, hasLength(2));
    expect(roots[0].id, _rootAId);
    expect(roots[0].path, ctx.rootADir.path);
    expect(roots[0].createdAt, _utc(10));
    expect(roots[0].lastScanAt, _utc(105));
    expect(roots[1].id, _rootBId);
    expect(roots[1].path, ctx.rootBDir.path);
    expect(roots[1].createdAt, _utc(20));
    expect(roots[1].lastScanAt, _utc(205));

    final runs = await store.listScanRuns();
    expect(runs, hasLength(2));
    expect(runs[0].id, _runBId);
    expect(runs[0].rootId, _rootBId);
    expect(runs[0].startedAt, _utc(200));
    expect(runs[0].finishedAt, _utc(205));
    expect(runs[0].added, 1);
    expect(runs[0].updated, 2);
    expect(runs[0].unchanged, 3);
    expect(runs[0].missing, 4);
    expect(runs[0].errors, 1);
    expect(runs[0].errorText, 'per-file failure');
    expect(runs[1].id, _runAId);
    expect(runs[1].rootId, _rootAId);
    expect(runs[1].startedAt, _utc(100));
    expect(runs[1].finishedAt, _utc(105));
    expect(runs[1].added, 2);
    expect(runs[1].updated, 1);
    expect(runs[1].unchanged, 3);
    expect(runs[1].missing, 4);
    expect(runs[1].errors, 0);
    expect(runs[1].errorText, isNull);

    final titleAsc = await store.queryTracks(
      query: const TrackQuery(
        sort: TrackSort(
          field: TrackSortField.title,
          direction: SortDirection.asc,
        ),
      ),
      limit: 200,
    );
    expect(titleAsc.tracks.map((track) => track.relativePath), <String>[
      'b.mp3',
      'a.mp3',
      'z/song 10.mp3',
    ]);
    final titleDesc = await store.queryTracks(
      query: const TrackQuery(
        sort: TrackSort(
          field: TrackSortField.title,
          direction: SortDirection.desc,
        ),
      ),
      limit: 200,
    );
    expect(titleDesc.tracks.map((track) => track.relativePath), <String>[
      'z/song 10.mp3',
      'a.mp3',
      'b.mp3',
    ]);
    expect(await store.countTracks(search: '歌手'), 1);
    expect(await store.countTracks(search: 'SINGER'), 1);
    expect(await store.countTracks(search: 'album'), 2);
    expect(await store.countTracks(search: '北京'), 1);
    expect(
      (await store.queryTracks(
        query: const TrackQuery(search: '北京'),
        limit: 200,
      )).tracks.single.id,
      _trackBId,
    );
  });

  test(
    'migrated schema is v7 and new scans append without bumping revision',
    () async {
      final ctx = await _buildV1Database();
      final store = await LibraryStore.open(
        databasePath: ctx.databasePath,
        coverCacheDir: ctx.coverDir.path,
      );
      var closed = false;
      addTearDown(() async {
        if (!closed) await store.close();
      });

      final before = await store.loadManualOrder();
      expect(before.orderRevision, 0);
      final rootC = await store.addRoot(ctx.rootCDir.path);
      await File(
        p.join(ctx.rootCDir.path, 'new.mp3'),
      ).writeAsBytes(testBytes(20, seed: 7));
      final scan = await store.rescanRoot(rootC.id, _newReader);
      expect(scan.added, 1);
      expect(scan.errors, 0);

      final after = await store.loadManualOrder();
      expect(after.orderRevision, 0);
      expect(after.tracks.map((track) => track.relativePath), <String>[
        'a.mp3',
        'z/song 10.mp3',
        'b.mp3',
        'new.mp3',
      ]);
      final added = after.tracks.last;
      expect(added.title, 'New Song');
      expect(added.artist, 'New Artist');
      expect(added.id, isNot(anyOf(_trackAId, _trackZId, _trackBId)));
      // Favorites work on the migrated schema and do not alter tracks or order.
      await store.setTrackFavorite(trackId: added.id, favorite: true);
      await store.setTrackFavorite(trackId: _trackAId, favorite: true);
      expect(await store.listFavoriteTrackIds(), <String>[added.id, _trackAId]);
      expect((await store.loadManualOrder()).orderRevision, 0);
      // Recent plays work on the migrated schema; the missing migrated row is
      // accepted and materializes with isMissing = true.
      await store.recordRecentPlay(
        added.id,
        playedAt: DateTime.utc(2026, 3, 1),
      );
      await store.recordRecentPlay(
        _trackAId,
        playedAt: DateTime.utc(2026, 3, 1, 0, 0, 1),
      );
      expect(await store.listRecentTrackIds(), <String>[_trackAId, added.id]);
      expect(
        await store.listRecentTracks().then(
          (tracks) => tracks.map((track) => track.id).toList(),
        ),
        <String>[_trackAId, added.id],
      );
      expect((await store.listRecentTracks()).first.isMissing, isTrue);
      expect((await store.loadManualOrder()).orderRevision, 0);
      expect(after.tracks.take(3).map((track) => track.id), <String>[
        _trackAId,
        _trackZId,
        _trackBId,
      ]);
      expect(await store.countTracks(search: 'new song'), 1);
      final sorted = await store.queryTracks(
        query: const TrackQuery(
          sort: TrackSort(
            field: TrackSortField.title,
            direction: SortDirection.asc,
          ),
        ),
        limit: 200,
      );
      expect(sorted.tracks.map((track) => track.relativePath), <String>[
        'b.mp3',
        'new.mp3',
        'a.mp3',
        'z/song 10.mp3',
      ]);

      await store.close();
      closed = true;

      final raw = sqlite3.open(ctx.databasePath);
      try {
        expect(raw.select('PRAGMA user_version').single['user_version'], 7);
        final columns = raw
            .select("PRAGMA table_info('tracks')")
            .map((row) => row['name']! as String)
            .toSet();
        expect(
          columns,
          containsAll(<String>[
            'manual_rank',
            'sort_title',
            'sort_artist',
            'sort_album',
            'search_text',
            'content_sha256',
            'metadata_version',
            'volume_serial_hex',
            'file_id_hex',
          ]),
        );
        final tables = raw
            .select("SELECT name FROM sqlite_master WHERE type = 'table'")
            .map((row) => row['name']! as String)
            .toSet();
        expect(
          tables,
          containsAll(<String>[
            'library_state',
            'playback_state',
            'playlists',
            'playlist_items',
            'favorite_tracks',
            'recent_plays',
            'upload_settings',
            'upload_tasks',
            'cover_stage',
            'tag_write_jobs',
          ]),
        );
        final playlistFks = raw.select(
          "PRAGMA foreign_key_list('playlist_items')",
        );
        expect(playlistFks, hasLength(1));
        expect(playlistFks.single['table'], 'playlists');
        expect(playlistFks.single['from'], 'playlist_id');
        expect(playlistFks.single['to'], 'id');
        expect(playlistFks.single['on_delete'], 'CASCADE');
        expect(
          raw.select('SELECT COUNT(*) AS count FROM playlists').single['count'],
          0,
        );
        expect(
          raw
              .select('SELECT COUNT(*) AS count FROM playlist_items')
              .single['count'],
          0,
        );
        final favoriteColumns = raw
            .select("PRAGMA table_info('favorite_tracks')")
            .map((row) => row['name']! as String)
            .toSet();
        expect(favoriteColumns, <String>{'track_id', 'created_at'});
        expect(
          raw.select("PRAGMA foreign_key_list('favorite_tracks')"),
          isEmpty,
        );
        final favorites = raw.select(
          'SELECT track_id, created_at FROM favorite_tracks ORDER BY rowid',
        );
        expect(favorites.map((row) => row['track_id']).toList(), <String>[
          added.id,
          _trackAId,
        ]);
        for (final row in favorites) {
          final createdAt = row['created_at']! as String;
          expect(createdAt.endsWith('Z'), isTrue);
          expect(DateTime.parse(createdAt).isUtc, isTrue);
        }
        final recentColumns = raw
            .select("PRAGMA table_info('recent_plays')")
            .map((row) => row['name']! as String)
            .toSet();
        expect(recentColumns, <String>{'track_id', 'played_at'});
        expect(raw.select("PRAGMA foreign_key_list('recent_plays')"), isEmpty);
        final recentRows = raw.select(
          'SELECT track_id, played_at FROM recent_plays '
          'ORDER BY played_at DESC, rowid DESC',
        );
        expect(recentRows.map((row) => row['track_id']).toList(), <String>[
          _trackAId,
          added.id,
        ]);
        expect(recentRows.first['played_at'], '2026-03-01T00:00:01.000000Z');
        expect(recentRows.last['played_at'], '2026-03-01T00:00:00.000000Z');
        final state = raw.select(
          'SELECT id, order_revision FROM library_state',
        );
        expect(state, hasLength(1));
        expect(state.single['id'], 1);
        expect(state.single['order_revision'], 0);
        final playbackRows = raw.select(
          'SELECT id, queue_json, current_index, position_ms, play_mode, '
          'volume, updated_at FROM playback_state',
        );
        expect(playbackRows, hasLength(1));
        final playback = playbackRows.single;
        expect(playback['id'], 1);
        expect(playback['queue_json'], '[]');
        expect(playback['current_index'], -1);
        expect(playback['position_ms'], 0);
        expect(playback['play_mode'], 'sequential');
        expect(playback['volume'], 1.0);
        expect(playback['updated_at'], isA<int>());
        final indexes = raw
            .select("SELECT name FROM sqlite_master WHERE type = 'index'")
            .map((row) => row['name']! as String)
            .toSet();
        expect(
          indexes,
          containsAll(<String>[
            'idx_tracks_manual_order',
            'idx_tracks_sort_title',
            'idx_tracks_sort_artist',
            'idx_tracks_sort_album',
            'idx_tracks_year',
            'idx_tracks_duration',
            'idx_tracks_added',
            'idx_tracks_size_content',
            'idx_upload_tasks_state_expires',
            'idx_cover_stage_expires',
            'idx_tag_jobs_state_updated',
            'uq_tag_jobs_active_track',
          ]),
        );
        final fks = raw.select("PRAGMA foreign_key_list('tracks')");
        expect(fks, hasLength(1));
        expect(fks.single['table'], 'library_roots');
        expect(fks.single['from'], 'root_id');
        expect(fks.single['to'], 'id');
        final ordered = raw.select(
          'SELECT id, relative_path, manual_rank, sort_title, sort_album, '
          'search_text FROM tracks ORDER BY manual_rank ASC, id ASC',
        );
        expect(ordered.map((row) => row['relative_path']).toList(), <String>[
          'a.mp3',
          'z/song 10.mp3',
          'b.mp3',
          'new.mp3',
        ]);
        expect(ordered.map((row) => row['manual_rank']).toList(), <int>[
          1,
          2,
          3,
          4,
        ]);
        expect(ordered[0]['sort_title'], 'qu 000000000002');
        expect(ordered[0]['sort_album'], 'album 000000000002');
        expect(ordered[0]['search_text'], '曲 2 singer album 2');
        expect(ordered[1]['sort_title'], 'qu 000000000010');
        expect(ordered[1]['sort_album'], 'album 000000000010');
        expect(ordered[1]['search_text'], '曲 10 artist album 10 aa');
        expect(ordered[2]['sort_title'], 'beijing');
        expect(ordered[2]['search_text'], '北京 歌手 专辑 群星');
        expect(ordered[3]['sort_title'], 'new song');
        expect(ordered[3]['search_text'], 'new song new artist');
      } finally {
        raw.dispose();
      }
    },
  );

  test('a hand-built v2 database migrates to v7 preserving library data and '
      'seeding default playback state', () async {
    final ctx = await _buildV2Database();
    final libraryRootsBefore = _rawRows(
      ctx.databasePath,
      'SELECT $_legacyLibraryRootColumns FROM library_roots ORDER BY id',
    );
    final tracksBefore = _rawRows(
      ctx.databasePath,
      'SELECT $_legacyTrackColumns FROM tracks ORDER BY id',
    );
    final scanRunsBefore = _rawRows(
      ctx.databasePath,
      'SELECT * FROM scan_runs ORDER BY id',
    );
    final libraryStateBefore = _rawRows(
      ctx.databasePath,
      'SELECT * FROM library_state ORDER BY id',
    );

    final store = await LibraryStore.open(
      databasePath: ctx.databasePath,
      coverCacheDir: ctx.coverDir.path,
    );
    var closed = false;
    addTearDown(() async {
      if (!closed) await store.close();
    });

    final defaultPlayback = await store.loadPlaybackState();
    expect(defaultPlayback.queueTrackIds, isEmpty);
    expect(defaultPlayback.currentIndex, -1);
    expect(defaultPlayback.positionMs, 0);
    expect(defaultPlayback.playMode, 'sequential');
    expect(defaultPlayback.volume, 1.0);

    final manual = await store.loadManualOrder();
    expect(manual.orderRevision, 7);
    expect(manual.tracks.map((track) => track.id), <String>[
      _trackZId,
      _trackAId,
      _trackBId,
    ]);
    final byId = <String, LibraryTrack>{
      for (final track in manual.tracks) track.id: track,
    };
    final trackA = byId[_trackAId]!;
    expect(trackA.title, '曲 2');
    expect(trackA.relativePath, 'a.mp3');
    expect(trackA.isMissing, isTrue);
    expect(trackA.missingAt, _utc(150));
    expect(byId[_trackZId]!.title, '曲 10');
    expect(byId[_trackBId]!.title, '北京');
    final roots = await store.listRoots();
    expect(roots.map((root) => root.id), <String>[_rootAId, _rootBId]);
    final runs = await store.listScanRuns();
    expect(runs.map((run) => run.id), <String>[_runBId, _runAId]);

    // Saving playback state must not touch any v2 library data.
    await store.savePlaybackState(
      const PlaybackStateRecord(
        queueTrackIds: <String>[_trackBId, 'unknown-track-id', _trackBId],
        currentIndex: 2,
        positionMs: 42000,
        playMode: 'shuffle',
        volume: 0.25,
      ),
    );
    expect((await store.loadManualOrder()).orderRevision, 7);
    final saved = await store.loadPlaybackState();
    expect(saved.queueTrackIds, <String>[
      _trackBId,
      'unknown-track-id',
      _trackBId,
    ]);
    expect(saved.currentIndex, 2);
    expect(saved.positionMs, 42000);
    expect(saved.playMode, 'shuffle');
    expect(saved.volume, 0.25);

    // The v5 favorite and v6 recent-play tables start empty, and their writes
    // touch only themselves, not playback, library rows, scan history, or
    // manual order.
    expect(await store.listFavoriteTrackIds(), isEmpty);
    expect(await store.listRecentTrackIds(), isEmpty);
    await store.setTrackFavorite(trackId: _trackBId, favorite: true);
    expect(await store.listFavoriteTrackIds(), <String>[_trackBId]);
    await store.recordRecentPlay(_trackBId, playedAt: DateTime.utc(2026, 3, 2));
    await store.recordRecentPlay(
      _trackAId,
      playedAt: DateTime.utc(2026, 3, 2, 0, 0, 1),
    );
    expect(await store.listRecentTrackIds(), <String>[_trackAId, _trackBId]);
    expect(
      await store.listRecentTracks().then(
        (tracks) => tracks.map((track) => track.id).toList(),
      ),
      <String>[_trackAId, _trackBId],
    );
    expect((await store.listRecentTracks()).first.isMissing, isTrue);
    expect(await store.listFavoriteTrackIds(), <String>[_trackBId]);
    expect(await store.loadPlaybackState(), saved);
    expect((await store.loadManualOrder()).orderRevision, 7);

    await store.close();
    closed = true;

    final raw = sqlite3.open(ctx.databasePath);
    try {
      expect(raw.select('PRAGMA user_version').single['user_version'], 7);
      final columns = raw
          .select("PRAGMA table_info('playback_state')")
          .map((row) => row['name']! as String)
          .toSet();
      expect(columns, <String>{
        'id',
        'queue_json',
        'current_index',
        'position_ms',
        'play_mode',
        'volume',
        'updated_at',
      });
      final playbackRows = raw.select(
        'SELECT id, queue_json, current_index, position_ms, play_mode, '
        'volume, updated_at FROM playback_state',
      );
      expect(playbackRows, hasLength(1));
      final row = playbackRows.single;
      expect(row['id'], 1);
      expect(
        row['queue_json'],
        '["$_trackBId","unknown-track-id","$_trackBId"]',
      );
      expect(row['current_index'], 2);
      expect(row['position_ms'], 42000);
      expect(row['play_mode'], 'shuffle');
      expect(row['volume'], 0.25);
      expect(row['updated_at'], isA<int>());
      final tables = raw
          .select("SELECT name FROM sqlite_master WHERE type = 'table'")
          .map((row) => row['name']! as String)
          .toSet();
      expect(
        tables,
        containsAll(<String>[
          'playlists',
          'playlist_items',
          'favorite_tracks',
          'recent_plays',
        ]),
      );
      expect(
        raw.select('SELECT COUNT(*) AS count FROM playlists').single['count'],
        0,
      );
      expect(
        raw
            .select('SELECT COUNT(*) AS count FROM playlist_items')
            .single['count'],
        0,
      );
      final favoriteRows = raw.select(
        'SELECT track_id, created_at FROM favorite_tracks ORDER BY rowid',
      );
      expect(favoriteRows, hasLength(1));
      expect(favoriteRows.single['track_id'], _trackBId);
      expect(favoriteRows.single['created_at'], isA<String>());
      expect(raw.select("PRAGMA foreign_key_list('favorite_tracks')"), isEmpty);
      final recentColumns = raw
          .select("PRAGMA table_info('recent_plays')")
          .map((row) => row['name']! as String)
          .toSet();
      expect(recentColumns, <String>{'track_id', 'played_at'});
      expect(raw.select("PRAGMA foreign_key_list('recent_plays')"), isEmpty);
      final recentRows = raw.select(
        'SELECT track_id, played_at FROM recent_plays '
        'ORDER BY played_at DESC, rowid DESC',
      );
      expect(recentRows.map((row) => row['track_id']).toList(), <String>[
        _trackAId,
        _trackBId,
      ]);
      expect(recentRows.first['played_at'], '2026-03-02T00:00:01.000000Z');
      expect(recentRows.last['played_at'], '2026-03-02T00:00:00.000000Z');
      final indexes = raw
          .select("SELECT name FROM sqlite_master WHERE type = 'index'")
          .map((row) => row['name']! as String)
          .toSet();
      expect(
        indexes,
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
    } finally {
      raw.dispose();
    }

    expect(
      _rawRows(
        ctx.databasePath,
        'SELECT $_legacyLibraryRootColumns FROM library_roots ORDER BY id',
      ),
      libraryRootsBefore,
    );
    expect(
      _rawRows(
        ctx.databasePath,
        'SELECT $_legacyTrackColumns FROM tracks ORDER BY id',
      ),
      tracksBefore,
    );
    expect(
      _rawRows(ctx.databasePath, 'SELECT * FROM scan_runs ORDER BY id'),
      scanRunsBefore,
    );
    expect(
      _rawRows(ctx.databasePath, 'SELECT * FROM library_state ORDER BY id'),
      libraryStateBefore,
    );
  });

  test(
    'a hand-built v3 database migrates to v7 preserving library data, manual '
    'order, and playback state',
    () async {
      final ctx = await _buildV3Database();
      final libraryRootsBefore = _rawRows(
        ctx.databasePath,
        'SELECT $_legacyLibraryRootColumns FROM library_roots ORDER BY id',
      );
      final tracksBefore = _rawRows(
        ctx.databasePath,
        'SELECT $_legacyTrackColumns FROM tracks ORDER BY id',
      );
      final scanRunsBefore = _rawRows(
        ctx.databasePath,
        'SELECT * FROM scan_runs ORDER BY id',
      );
      final libraryStateBefore = _rawRows(
        ctx.databasePath,
        'SELECT * FROM library_state ORDER BY id',
      );
      final playbackBefore = _rawRows(
        ctx.databasePath,
        'SELECT * FROM playback_state ORDER BY id',
      );

      final store = await LibraryStore.open(
        databasePath: ctx.databasePath,
        coverCacheDir: ctx.coverDir.path,
      );
      var closed = false;
      addTearDown(() async {
        if (!closed) await store.close();
      });

      // The new playlist, favorite, and recent-play tables start empty.
      expect(await store.listPlaylists(), isEmpty);
      expect(await store.getPlaylist('missing-playlist-id'), isNull);
      expect(await store.listFavoriteTrackIds(), isEmpty);
      expect(await store.listRecentTrackIds(), isEmpty);

      // Saved playback state survives the upgrade.
      final playback = await store.loadPlaybackState();
      expect(playback.queueTrackIds, <String>[
        _trackBId,
        'unknown-track-id',
        _trackBId,
      ]);
      expect(playback.currentIndex, 2);
      expect(playback.positionMs, 42000);
      expect(playback.playMode, 'shuffle');
      expect(playback.volume, 0.25);

      // Manual order, revision, metadata, and missing state are preserved.
      final manual = await store.loadManualOrder();
      expect(manual.orderRevision, 7);
      expect(manual.tracks.map((track) => track.id), <String>[
        _trackZId,
        _trackAId,
        _trackBId,
      ]);
      expect(manual.tracks.map((track) => track.relativePath), <String>[
        'z/song 10.mp3',
        'a.mp3',
        'b.mp3',
      ]);
      expect(manual.tracks[0].title, '曲 10');
      expect(manual.tracks[1].title, '曲 2');
      expect(manual.tracks[1].isMissing, isTrue);
      expect(manual.tracks[1].missingAt, _utc(150));
      expect(manual.tracks[2].title, '北京');
      final roots = await store.listRoots();
      expect(roots.map((root) => root.id), <String>[_rootAId, _rootBId]);
      final runs = await store.listScanRuns();
      expect(runs.map((run) => run.id), <String>[_runBId, _runAId]);

      // Playlists can reference migrated tracks (including a missing file),
      // and playlist mutations leave the migrated data alone.
      final created = await store.createPlaylist(
        requestId: 'migration-request',
        name: 'Migrated',
        description: 'from v3',
        trackIds: <String>[_trackAId, _trackBId, _trackAId],
      );
      expect(created.playlist.version, 1);
      expect(created.playlist.trackCount, 2);
      expect(created.items.map((item) => item.trackId), <String>[
        _trackAId,
        _trackBId,
      ]);
      expect(created.items[0].track?.isMissing, isTrue);

      final added = await store.addPlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 1,
        trackIds: <String>[_trackZId],
      );
      expect(added.playlist.version, 2);
      expect(added.items.map((item) => item.trackId), <String>[
        _trackAId,
        _trackBId,
        _trackZId,
      ]);
      expect(await store.loadPlaybackState(), playback);
      expect((await store.loadManualOrder()).orderRevision, 7);

      // Favorites on the migrated schema are independent of playlists: adding
      // them leaves playlist rows/versions and the migrated state untouched.
      await store.setTrackFavorite(trackId: _trackAId, favorite: true);
      await store.setTrackFavorite(trackId: _trackBId, favorite: true);
      expect(await store.listFavoriteTrackIds(), <String>[
        _trackAId,
        _trackBId,
      ]);
      expect(await store.playlistIdsContainingTrack(_trackBId), <String>{
        created.playlist.id,
      });
      expect(await store.getPlaylist(created.playlist.id), added);
      expect(await store.loadPlaybackState(), playback);
      expect((await store.loadManualOrder()).orderRevision, 7);

      // Recent plays on the migrated schema accept missing rows, order by
      // played_at descending, and leave playlists/favorites/playback untouched.
      await store.recordRecentPlay(
        _trackAId,
        playedAt: DateTime.utc(2026, 3, 3),
      );
      await store.recordRecentPlay(
        _trackZId,
        playedAt: DateTime.utc(2026, 3, 4),
      );
      expect(await store.listRecentTrackIds(), <String>[_trackZId, _trackAId]);
      expect(
        await store.listRecentTracks().then(
          (tracks) => tracks.map((track) => track.id).toList(),
        ),
        <String>[_trackZId, _trackAId],
      );
      expect((await store.listRecentTracks()).last.isMissing, isTrue);
      expect(await store.getPlaylist(created.playlist.id), added);
      expect(await store.listFavoriteTrackIds(), <String>[
        _trackAId,
        _trackBId,
      ]);
      expect(await store.loadPlaybackState(), playback);
      expect((await store.loadManualOrder()).orderRevision, 7);

      await store.close();
      closed = true;

      final raw = sqlite3.open(ctx.databasePath);
      try {
        expect(raw.select('PRAGMA user_version').single['user_version'], 7);
        final playlistColumns = raw
            .select("PRAGMA table_info('playlists')")
            .map((row) => row['name']! as String)
            .toSet();
        expect(playlistColumns, <String>{
          'id',
          'name',
          'description',
          'version',
          'create_request_id',
          'created_at',
          'updated_at',
        });
        final playlistItemColumns = raw
            .select("PRAGMA table_info('playlist_items')")
            .map((row) => row['name']! as String)
            .toSet();
        expect(playlistItemColumns, <String>{
          'playlist_id',
          'track_id',
          'position',
        });
        final fks = raw.select("PRAGMA foreign_key_list('playlist_items')");
        expect(fks, hasLength(1));
        expect(fks.single['table'], 'playlists');
        expect(fks.single['from'], 'playlist_id');
        expect(fks.single['to'], 'id');
        expect(fks.single['on_delete'], 'CASCADE');
        expect(raw.select("PRAGMA foreign_key_list('playlists')"), isEmpty);
        final uniqueKeys = <String>{};
        for (final index in raw.select("PRAGMA index_list('playlist_items')")) {
          if (index['unique'] != 1) continue;
          final name = index['name']! as String;
          uniqueKeys.add(
            raw
                .select("PRAGMA index_info('$name')")
                .map((row) => row['name']! as String)
                .join(','),
          );
        }
        expect(
          uniqueKeys,
          containsAll(<String>['playlist_id,position', 'playlist_id,track_id']),
        );
        final playlistRows = raw.select(
          'SELECT id, name, description, version, create_request_id, '
          'created_at, updated_at FROM playlists',
        );
        expect(playlistRows, hasLength(1));
        expect(playlistRows.single['id'], created.playlist.id);
        expect(playlistRows.single['name'], 'Migrated');
        expect(playlistRows.single['description'], 'from v3');
        expect(playlistRows.single['version'], 2);
        expect(playlistRows.single['create_request_id'], 'migration-request');
        expect(playlistRows.single['created_at'], isA<int>());
        expect(playlistRows.single['updated_at'], isA<int>());
        final items = raw.select(
          'SELECT playlist_id, track_id, position FROM playlist_items '
          'ORDER BY position ASC',
        );
        expect(items.map((row) => row['track_id']).toList(), <String>[
          _trackAId,
          _trackBId,
          _trackZId,
        ]);
        expect(items.map((row) => row['position']).toList(), <int>[0, 1, 2]);
        expect(
          items.every((row) => row['playlist_id'] == created.playlist.id),
          isTrue,
        );
        final favoriteColumns = raw
            .select("PRAGMA table_info('favorite_tracks')")
            .map((row) => row['name']! as String)
            .toSet();
        expect(favoriteColumns, <String>{'track_id', 'created_at'});
        expect(
          raw.select("PRAGMA foreign_key_list('favorite_tracks')"),
          isEmpty,
        );
        final favoriteRows = raw.select(
          'SELECT track_id, created_at FROM favorite_tracks ORDER BY rowid',
        );
        expect(favoriteRows.map((row) => row['track_id']).toList(), <String>[
          _trackAId,
          _trackBId,
        ]);
        for (final favorite in favoriteRows) {
          expect(
            DateTime.parse(favorite['created_at']! as String).isUtc,
            isTrue,
          );
        }
        final recentColumns = raw
            .select("PRAGMA table_info('recent_plays')")
            .map((row) => row['name']! as String)
            .toSet();
        expect(recentColumns, <String>{'track_id', 'played_at'});
        expect(raw.select("PRAGMA foreign_key_list('recent_plays')"), isEmpty);
        final recentRows = raw.select(
          'SELECT track_id, played_at FROM recent_plays '
          'ORDER BY played_at DESC, rowid DESC',
        );
        expect(recentRows.map((row) => row['track_id']).toList(), <String>[
          _trackZId,
          _trackAId,
        ]);
        expect(recentRows.first['played_at'], '2026-03-04T00:00:00.000000Z');
        expect(recentRows.last['played_at'], '2026-03-03T00:00:00.000000Z');
      } finally {
        raw.dispose();
      }

      expect(
        _rawRows(
          ctx.databasePath,
          'SELECT $_legacyLibraryRootColumns FROM library_roots ORDER BY id',
        ),
        libraryRootsBefore,
      );
      expect(
        _rawRows(
          ctx.databasePath,
          'SELECT $_legacyTrackColumns FROM tracks ORDER BY id',
        ),
        tracksBefore,
      );
      expect(
        _rawRows(ctx.databasePath, 'SELECT * FROM scan_runs ORDER BY id'),
        scanRunsBefore,
      );
      expect(
        _rawRows(ctx.databasePath, 'SELECT * FROM library_state ORDER BY id'),
        libraryStateBefore,
      );
      expect(
        _rawRows(ctx.databasePath, 'SELECT * FROM playback_state ORDER BY id'),
        playbackBefore,
      );
    },
  );

  test('a hand-built v4 database migrates to v7 preserving library data and '
      'playlists while adding empty favorite and recent tables', () async {
    final ctx = await _buildV4Database();
    final rootsBefore = _rawRows(
      ctx.databasePath,
      'SELECT $_legacyLibraryRootColumns FROM library_roots ORDER BY id',
    );
    final tracksBefore = _rawRows(
      ctx.databasePath,
      'SELECT $_legacyTrackColumns FROM tracks ORDER BY id',
    );
    final scanRunsBefore = _rawRows(
      ctx.databasePath,
      'SELECT * FROM scan_runs ORDER BY id',
    );
    final libraryStateBefore = _rawRows(
      ctx.databasePath,
      'SELECT * FROM library_state ORDER BY id',
    );
    final playbackBefore = _rawRows(
      ctx.databasePath,
      'SELECT * FROM playback_state ORDER BY id',
    );
    final playlistsBefore = _rawRows(
      ctx.databasePath,
      'SELECT * FROM playlists ORDER BY id',
    );
    final playlistItemsBefore = _rawRows(
      ctx.databasePath,
      'SELECT * FROM playlist_items ORDER BY playlist_id, position',
    );

    final store = await LibraryStore.open(
      databasePath: ctx.databasePath,
      coverCacheDir: ctx.coverDir.path,
    );
    var closed = false;
    addTearDown(() async {
      if (!closed) await store.close();
    });

    // The new v5 favorite and v6 recent tables start empty; nothing from the
    // v4 tables is lost.
    expect(await store.listFavoriteTrackIds(), isEmpty);
    expect(await store.listRecentTrackIds(), isEmpty);
    final playback = await store.loadPlaybackState();
    expect(playback.queueTrackIds, <String>[
      _trackBId,
      'unknown-track-id',
      _trackBId,
    ]);
    expect(playback.currentIndex, 2);
    expect(playback.positionMs, 42000);
    expect(playback.playMode, 'shuffle');
    expect(playback.volume, 0.25);
    final manual = await store.loadManualOrder();
    expect(manual.orderRevision, 7);
    expect(manual.tracks.map((track) => track.id), <String>[
      _trackZId,
      _trackAId,
      _trackBId,
    ]);
    expect(manual.tracks[1].isMissing, isTrue);
    expect(manual.tracks[1].missingAt, _utc(150));
    expect(manual.tracks[1].title, '曲 2');
    final roots = await store.listRoots();
    expect(roots.map((root) => root.id), <String>[_rootAId, _rootBId]);
    final runs = await store.listScanRuns();
    expect(runs.map((run) => run.id), <String>[_runBId, _runAId]);

    final playlists = await store.listPlaylists();
    expect(playlists.map((playlist) => playlist.id), <String>[
      'playlist-a',
      'playlist-b',
    ]);
    final roadTrip = playlists.first;
    expect(roadTrip.name, 'Road Trip');
    expect(roadTrip.description, 'Saved from queue');
    expect(roadTrip.version, 3);
    expect(roadTrip.trackCount, 3);
    expect(roadTrip.createdAt, _utc(300));
    expect(roadTrip.updatedAt, _utc(305));
    expect(playlists.last.name, 'Empty');
    expect(playlists.last.trackCount, 0);
    final detail = (await store.getPlaylist('playlist-a'))!;
    expect(detail.items.map((item) => item.trackId), <String>[
      _trackAId,
      _trackBId,
      'unknown-track-id',
    ]);
    expect(detail.items.map((item) => item.position), <int>[0, 1, 2]);
    expect(detail.items[0].track?.isMissing, isTrue);
    expect(detail.items[1].track?.title, '北京');
    expect(detail.items[2].track, isNull);

    // Favorites work on migrated tracks (including missing rows) and leave
    // playlists, playback, order, and library rows untouched.
    await store.setTrackFavorite(trackId: _trackAId, favorite: true);
    await store.setTrackFavorite(trackId: _trackBId, favorite: true);
    expect(await store.listFavoriteTrackIds(), <String>[_trackAId, _trackBId]);
    expect(await store.playlistIdsContainingTrack(_trackAId), <String>{
      'playlist-a',
    });
    // Unknown IDs cannot be favorited but do not disturb existing favorites.
    await expectLater(
      store.setTrackFavorite(trackId: 'unknown-track-id', favorite: true),
      throwsA(
        isA<LibraryException>().having(
          (error) => error.code,
          'code',
          LibraryErrorCode.invalidFavorite,
        ),
      ),
    );
    expect(await store.listFavoriteTrackIds(), <String>[_trackAId, _trackBId]);
    await store.recordRecentPlay(_trackAId, playedAt: DateTime.utc(2026, 3, 5));
    await store.recordRecentPlay(_trackBId, playedAt: DateTime.utc(2026, 3, 6));
    expect(await store.listRecentTrackIds(), <String>[_trackBId, _trackAId]);
    expect(
      await store.listRecentTracks().then(
        (tracks) => tracks.map((track) => track.id).toList(),
      ),
      <String>[_trackBId, _trackAId],
    );
    expect((await store.listRecentTracks()).last.isMissing, isTrue);
    expect(await store.listFavoriteTrackIds(), <String>[_trackAId, _trackBId]);
    expect(await store.getPlaylist('playlist-a'), detail);
    expect(await store.loadPlaybackState(), playback);
    expect((await store.loadManualOrder()).orderRevision, 7);

    // The migration itself left every pre-existing v4 row unchanged.
    expect(
      _rawRows(ctx.databasePath, 'SELECT * FROM playlists ORDER BY id'),
      playlistsBefore,
    );
    expect(
      _rawRows(
        ctx.databasePath,
        'SELECT * FROM playlist_items ORDER BY playlist_id, position',
      ),
      playlistItemsBefore,
    );

    // Playlist mutations after migration still work and keep favorites.
    final afterRemove = await store.removePlaylistTracks(
      playlistId: 'playlist-a',
      expectedVersion: 3,
      trackIds: const <String>['unknown-track-id'],
    );
    expect(afterRemove.playlist.version, 4);
    expect(afterRemove.items.map((item) => item.trackId), <String>[
      _trackAId,
      _trackBId,
    ]);
    expect(await store.playlistIdsContainingTrack(_trackBId), <String>{
      'playlist-a',
    });
    expect(await store.listFavoriteTrackIds(), <String>[_trackAId, _trackBId]);

    await store.close();
    closed = true;

    final raw = sqlite3.open(ctx.databasePath);
    try {
      expect(raw.select('PRAGMA user_version').single['user_version'], 7);
      final favoriteColumns = raw
          .select("PRAGMA table_info('favorite_tracks')")
          .map((row) => row['name']! as String)
          .toSet();
      expect(favoriteColumns, <String>{'track_id', 'created_at'});
      expect(raw.select("PRAGMA foreign_key_list('favorite_tracks')"), isEmpty);
      final favoriteRows = raw.select(
        'SELECT track_id, created_at FROM favorite_tracks ORDER BY rowid',
      );
      expect(favoriteRows.map((row) => row['track_id']).toList(), <String>[
        _trackAId,
        _trackBId,
      ]);
      for (final favorite in favoriteRows) {
        expect(DateTime.parse(favorite['created_at']! as String).isUtc, isTrue);
      }
      final recentColumns = raw
          .select("PRAGMA table_info('recent_plays')")
          .map((row) => row['name']! as String)
          .toSet();
      expect(recentColumns, <String>{'track_id', 'played_at'});
      expect(raw.select("PRAGMA foreign_key_list('recent_plays')"), isEmpty);
      final recentRows = raw.select(
        'SELECT track_id, played_at FROM recent_plays '
        'ORDER BY played_at DESC, rowid DESC',
      );
      expect(recentRows.map((row) => row['track_id']).toList(), <String>[
        _trackBId,
        _trackAId,
      ]);
      expect(recentRows.first['played_at'], '2026-03-06T00:00:00.000000Z');
      expect(recentRows.last['played_at'], '2026-03-05T00:00:00.000000Z');
      // The migrated v4 tables kept their schema and constraints.
      expect(raw.select("PRAGMA foreign_key_list('playlists')"), isEmpty);
      final itemFks = raw.select("PRAGMA foreign_key_list('playlist_items')");
      expect(itemFks, hasLength(1));
      expect(itemFks.single['table'], 'playlists');
      expect(itemFks.single['from'], 'playlist_id');
      expect(itemFks.single['to'], 'id');
      expect(itemFks.single['on_delete'], 'CASCADE');
      final playlistRows = raw.select(
        'SELECT id, name, description, version, create_request_id, '
        'created_at, updated_at FROM playlists ORDER BY id',
      );
      expect(playlistRows, hasLength(2));
      expect(playlistRows.first['id'], 'playlist-a');
      expect(playlistRows.first['version'], 4);
      expect(playlistRows.first['create_request_id'], 'req-v4-a');
      expect(playlistRows.last['id'], 'playlist-b');
      expect(playlistRows.last['version'], 1);
      expect(playlistRows.last['create_request_id'], isNull);
      final itemRows = raw.select(
        'SELECT playlist_id, track_id, position FROM playlist_items '
        'ORDER BY playlist_id, position',
      );
      expect(itemRows.map((row) => row['track_id']).toList(), <String>[
        _trackAId,
        _trackBId,
      ]);
      expect(itemRows.map((row) => row['position']).toList(), <int>[0, 1]);
    } finally {
      raw.dispose();
    }

    final rootsAfter = _rawRows(
      ctx.databasePath,
      'SELECT $_legacyLibraryRootColumns FROM library_roots ORDER BY id',
    );
    expect(rootsAfter, rootsBefore);
    expect(
      _rawRows(
        ctx.databasePath,
        'SELECT $_legacyTrackColumns FROM tracks ORDER BY id',
      ),
      tracksBefore,
    );
    expect(
      _rawRows(ctx.databasePath, 'SELECT * FROM scan_runs ORDER BY id'),
      scanRunsBefore,
    );
    expect(
      _rawRows(ctx.databasePath, 'SELECT * FROM library_state ORDER BY id'),
      libraryStateBefore,
    );
    expect(
      _rawRows(ctx.databasePath, 'SELECT * FROM playback_state ORDER BY id'),
      playbackBefore,
    );
    // playlist-b was not touched by the playlist-a mutation above.
    expect(
      _rawRows(
        ctx.databasePath,
        "SELECT * FROM playlists WHERE id = 'playlist-b'",
      ),
      <Map<String, Object?>>[
        playlistsBefore.singleWhere((row) => row['id'] == 'playlist-b'),
      ],
    );
  });

  test('a hand-built v5 database migrates to v7 preserving library, playlists, '
      'and favorites while adding an empty recent table', () async {
    final ctx = await _buildV5Database();
    final rootsBefore = _rawRows(
      ctx.databasePath,
      'SELECT $_legacyLibraryRootColumns FROM library_roots ORDER BY id',
    );
    final tracksBefore = _rawRows(
      ctx.databasePath,
      'SELECT $_legacyTrackColumns FROM tracks ORDER BY id',
    );
    final scanRunsBefore = _rawRows(
      ctx.databasePath,
      'SELECT * FROM scan_runs ORDER BY id',
    );
    final libraryStateBefore = _rawRows(
      ctx.databasePath,
      'SELECT * FROM library_state ORDER BY id',
    );
    final playbackBefore = _rawRows(
      ctx.databasePath,
      'SELECT * FROM playback_state ORDER BY id',
    );
    final playlistsBefore = _rawRows(
      ctx.databasePath,
      'SELECT * FROM playlists ORDER BY id',
    );
    final playlistItemsBefore = _rawRows(
      ctx.databasePath,
      'SELECT * FROM playlist_items ORDER BY playlist_id, position',
    );
    final favoritesBefore = _rawRows(
      ctx.databasePath,
      'SELECT * FROM favorite_tracks ORDER BY rowid',
    );

    final store = await LibraryStore.open(
      databasePath: ctx.databasePath,
      coverCacheDir: ctx.coverDir.path,
    );
    var closed = false;
    addTearDown(() async {
      if (!closed) await store.close();
    });

    // The v6 table starts empty; every v5 table is preserved.
    expect(await store.listRecentTrackIds(), isEmpty);
    expect(await store.listRecentTracks(), isEmpty);
    expect(await store.listFavoriteTrackIds(), <String>[
      _trackAId,
      'unknown-track-id',
    ]);
    final playback = await store.loadPlaybackState();
    expect(playback.queueTrackIds, <String>[
      _trackBId,
      'unknown-track-id',
      _trackBId,
    ]);
    expect(playback.currentIndex, 2);
    expect(playback.positionMs, 42000);
    expect(playback.playMode, 'shuffle');
    expect(playback.volume, 0.25);
    final manual = await store.loadManualOrder();
    expect(manual.orderRevision, 7);
    expect(manual.tracks.map((track) => track.id), <String>[
      _trackZId,
      _trackAId,
      _trackBId,
    ]);
    expect(manual.tracks[1].isMissing, isTrue);
    expect(manual.tracks[1].title, '曲 2');
    final playlists = await store.listPlaylists();
    expect(playlists.map((playlist) => playlist.id), <String>[
      'playlist-a',
      'playlist-b',
    ]);
    final detail = (await store.getPlaylist('playlist-a'))!;
    expect(detail.items.map((item) => item.trackId), <String>[
      _trackAId,
      _trackBId,
      'unknown-track-id',
    ]);
    expect(detail.items[0].track?.isMissing, isTrue);
    expect(detail.items[2].track, isNull);

    // Recent plays work immediately: existing and missing rows are accepted
    // and materialized, and a replay moves the row back to the top.
    await store.recordRecentPlay(_trackAId, playedAt: DateTime.utc(2026, 3, 7));
    await store.recordRecentPlay(_trackBId, playedAt: DateTime.utc(2026, 3, 8));
    expect(await store.listRecentTrackIds(), <String>[_trackBId, _trackAId]);
    expect(
      await store.listRecentTracks().then(
        (tracks) => tracks.map((track) => track.id).toList(),
      ),
      <String>[_trackBId, _trackAId],
    );
    expect((await store.listRecentTracks()).last.isMissing, isTrue);
    await store.recordRecentPlay(_trackAId, playedAt: DateTime.utc(2026, 3, 9));
    expect(await store.listRecentTrackIds(), <String>[_trackAId, _trackBId]);
    expect((await store.listRecentTracks()).first.isMissing, isTrue);

    // Recent writes touched no pre-existing row.
    expect(await store.listFavoriteTrackIds(), <String>[
      _trackAId,
      'unknown-track-id',
    ]);
    expect(await store.listPlaylists(), playlists);
    expect(await store.getPlaylist('playlist-a'), detail);
    expect(await store.loadPlaybackState(), playback);
    expect((await store.loadManualOrder()).orderRevision, 7);
    expect(
      _rawRows(
        ctx.databasePath,
        'SELECT $_legacyLibraryRootColumns FROM library_roots ORDER BY id',
      ),
      rootsBefore,
    );
    expect(
      _rawRows(
        ctx.databasePath,
        'SELECT $_legacyTrackColumns FROM tracks ORDER BY id',
      ),
      tracksBefore,
    );
    for (final entry in <String, List<Map<String, Object?>>>{
      'scan_runs ORDER BY id': scanRunsBefore,
      'library_state ORDER BY id': libraryStateBefore,
      'playback_state ORDER BY id': playbackBefore,
      'playlists ORDER BY id': playlistsBefore,
      'playlist_items ORDER BY playlist_id, position': playlistItemsBefore,
      'favorite_tracks ORDER BY rowid': favoritesBefore,
    }.entries) {
      expect(
        _rawRows(ctx.databasePath, 'SELECT * FROM ${entry.key}'),
        entry.value,
        reason: entry.key,
      );
    }

    await store.close();
    closed = true;

    final raw = sqlite3.open(ctx.databasePath);
    try {
      expect(raw.select('PRAGMA user_version').single['user_version'], 7);
      final tables = raw
          .select("SELECT name FROM sqlite_master WHERE type = 'table'")
          .map((row) => row['name']! as String)
          .toSet();
      expect(
        tables,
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
      final recentColumns = raw
          .select("PRAGMA table_info('recent_plays')")
          .map((row) => row['name']! as String)
          .toSet();
      expect(recentColumns, <String>{'track_id', 'played_at'});
      expect(raw.select("PRAGMA foreign_key_list('recent_plays')"), isEmpty);
      final recentRows = raw.select(
        'SELECT track_id, played_at FROM recent_plays '
        'ORDER BY played_at DESC, rowid DESC',
      );
      expect(recentRows.map((row) => row['track_id']).toList(), <String>[
        _trackAId,
        _trackBId,
      ]);
      expect(recentRows.first['played_at'], '2026-03-09T00:00:00.000000Z');
      expect(recentRows.last['played_at'], '2026-03-08T00:00:00.000000Z');
      // The v5 favorite rows kept their exact stored values.
      final favoriteRows = raw.select(
        'SELECT track_id, created_at FROM favorite_tracks ORDER BY rowid',
      );
      expect(favoriteRows.map((row) => row['track_id']).toList(), <String>[
        _trackAId,
        'unknown-track-id',
      ]);
      expect(favoriteRows.first['created_at'], '2026-01-01T00:00:00.000Z');
    } finally {
      raw.dispose();
    }
    expect(
      _rawRows(
        ctx.databasePath,
        'SELECT * FROM favorite_tracks ORDER BY rowid',
      ),
      favoritesBefore,
    );
    expect(
      _rawRows(ctx.databasePath, 'SELECT * FROM playlists ORDER BY id'),
      playlistsBefore,
    );
    expect(
      _rawRows(
        ctx.databasePath,
        'SELECT * FROM playlist_items ORDER BY playlist_id, position',
      ),
      playlistItemsBefore,
    );
  });

  test(
    'v1 through v6 databases migrate to v7 with new columns, tables, indexes and defaults',
    () async {
      final builders = <(int, Future<_MigrationContext> Function())>[
        (1, _buildV1Database),
        (2, _buildV2Database),
        (3, _buildV3Database),
        (4, _buildV4Database),
        (5, _buildV5Database),
        (6, _buildV6Database),
      ];
      for (final (version, builder) in builders) {
        final ctx = await builder();
        final store = await LibraryStore.open(
          databasePath: ctx.databasePath,
          coverCacheDir: ctx.coverDir.path,
        );
        final roots = await store.listRoots();
        expect(roots, isNotEmpty, reason: 'v$version roots');
        expect(
          roots.every((root) => root.kind == libraryRootKindMusic),
          isTrue,
          reason: 'v$version kind defaults to music',
        );
        await store.close();

        final raw = sqlite3.open(ctx.databasePath);
        try {
          expect(
            raw.select('PRAGMA user_version').single['user_version'],
            7,
            reason: 'v$version user_version',
          );
          raw.execute('PRAGMA foreign_keys = ON');
          final tables = raw
              .select("SELECT name FROM sqlite_master WHERE type = 'table'")
              .map((row) => row['name']! as String)
              .toSet();
          expect(
            tables,
            containsAll(<String>[
              'upload_settings',
              'upload_tasks',
              'cover_stage',
              'tag_write_jobs',
            ]),
            reason: 'v$version tables',
          );
          final indexes = raw
              .select("SELECT name FROM sqlite_master WHERE type = 'index'")
              .map((row) => row['name']! as String)
              .toSet();
          expect(
            indexes,
            containsAll(<String>[
              'idx_tracks_size_content',
              'idx_upload_tasks_state_expires',
              'idx_cover_stage_expires',
              'idx_tag_jobs_state_updated',
              'uq_tag_jobs_active_track',
            ]),
            reason: 'v$version indexes',
          );
          final rootInfo = <String, Row>{
            for (final row in raw.select("PRAGMA table_info('library_roots')"))
              row['name']! as String: row,
          };
          expect(rootInfo['kind']!['notnull'], 1);
          expect(rootInfo['kind']!['dflt_value'], "'music'");
          final trackInfo = <String, Row>{
            for (final row in raw.select("PRAGMA table_info('tracks')"))
              row['name']! as String: row,
          };
          expect(trackInfo['content_sha256']!['notnull'], 0);
          expect(trackInfo['metadata_version']!['notnull'], 1);
          expect(trackInfo['metadata_version']!['dflt_value'], '1');
          expect(trackInfo['volume_serial_hex']!['notnull'], 0);
          expect(trackInfo['file_id_hex']!['notnull'], 0);
          for (final row in raw.select('SELECT kind FROM library_roots')) {
            expect(row['kind'], 'music', reason: 'v$version root kind');
          }
          for (final row in raw.select(
            'SELECT content_sha256, metadata_version, volume_serial_hex, '
            'file_id_hex FROM tracks',
          )) {
            expect(row['content_sha256'], isNull, reason: 'v$version');
            expect(row['metadata_version'], 1, reason: 'v$version');
            expect(row['volume_serial_hex'], isNull, reason: 'v$version');
            expect(row['file_id_hex'], isNull, reason: 'v$version');
          }
          for (final table in <String>[
            'upload_settings',
            'upload_tasks',
            'cover_stage',
            'tag_write_jobs',
          ]) {
            expect(
              raw.select('SELECT COUNT(*) AS c FROM $table').single['c'],
              0,
              reason: 'v$version $table starts empty',
            );
          }
          // CHECK(id = 1) and the root foreign key are effective after migration.
          final rootId =
              raw.select('SELECT id FROM library_roots LIMIT 1').single['id']
                  as String;
          expect(
            () => raw.execute(
              "INSERT INTO upload_settings (id, root_id, rel_dir, created_at, updated_at) VALUES (2, ?, '', 1, 1)",
              <Object?>[rootId],
            ),
            throwsA(isA<SqliteException>()),
            reason: 'v$version upload_settings check',
          );
          expect(
            () => raw.execute(
              "INSERT INTO upload_settings (id, root_id, rel_dir, created_at, updated_at) VALUES (1, 'missing-root', '', 1, 1)",
            ),
            throwsA(isA<SqliteException>()),
            reason: 'v$version upload_settings fk',
          );
          raw.execute(
            "INSERT INTO upload_settings (id, root_id, rel_dir, created_at, updated_at) VALUES (1, ?, '', 1, 1)",
            <Object?>[rootId],
          );
          expect(
            raw.select('SELECT root_id FROM upload_settings').single['root_id'],
            rootId,
          );
        } finally {
          raw.dispose();
        }
      }
    },
  );

  test(
    'a hand-built v6 database migrates to v7 preserving rows, order, playlists, favorites and recent plays',
    () async {
      final ctx = await _buildV6Database();
      final rootsBefore = _rawRows(
        ctx.databasePath,
        'SELECT $_legacyLibraryRootColumns FROM library_roots ORDER BY id',
      );
      final tracksBefore = _rawRows(
        ctx.databasePath,
        'SELECT $_legacyTrackColumns FROM tracks ORDER BY id',
      );
      final otherBefore = <String, List<Map<String, Object?>>>{
        'scan_runs ORDER BY id': _rawRows(
          ctx.databasePath,
          'SELECT * FROM scan_runs ORDER BY id',
        ),
        'library_state ORDER BY id': _rawRows(
          ctx.databasePath,
          'SELECT * FROM library_state ORDER BY id',
        ),
        'playback_state ORDER BY id': _rawRows(
          ctx.databasePath,
          'SELECT * FROM playback_state ORDER BY id',
        ),
        'playlists ORDER BY id': _rawRows(
          ctx.databasePath,
          'SELECT * FROM playlists ORDER BY id',
        ),
        'playlist_items ORDER BY playlist_id, position': _rawRows(
          ctx.databasePath,
          'SELECT * FROM playlist_items ORDER BY playlist_id, position',
        ),
        'favorite_tracks ORDER BY rowid': _rawRows(
          ctx.databasePath,
          'SELECT * FROM favorite_tracks ORDER BY rowid',
        ),
        'recent_plays ORDER BY rowid': _rawRows(
          ctx.databasePath,
          'SELECT * FROM recent_plays ORDER BY rowid',
        ),
      };

      final store = await LibraryStore.open(
        databasePath: ctx.databasePath,
        coverCacheDir: ctx.coverDir.path,
      );
      var closed = false;
      addTearDown(() async {
        if (!closed) await store.close();
      });

      final manual = await store.loadManualOrder();
      expect(manual.orderRevision, 7);
      expect(manual.tracks.map((track) => track.id), <String>[
        _trackZId,
        _trackAId,
        _trackBId,
      ]);
      final roots = await store.listRoots();
      expect(roots.map((root) => root.id), <String>[_rootAId, _rootBId]);
      expect(roots.map((root) => root.kind), <String>[
        libraryRootKindMusic,
        libraryRootKindMusic,
      ]);
      expect(await store.listRecentTrackIds(), <String>[
        'unknown-track-id',
        _trackBId,
      ]);
      expect(
        (await store.listRecentTracks()).map((track) => track.id).toList(),
        <String>[_trackBId],
      );
      expect(await store.listFavoriteTrackIds(), <String>[
        _trackAId,
        'unknown-track-id',
      ]);
      final playlist = (await store.getPlaylist('playlist-a'))!;
      expect(playlist.items.map((item) => item.trackId), <String>[
        _trackAId,
        _trackBId,
        'unknown-track-id',
      ]);

      // v7 columns on migrated rows default without changing the row.
      final stateA = await store.getTrackFileState(_trackAId);
      expect(stateA, isNotNull);
      expect(stateA!.track.id, _trackAId);
      expect(stateA.track.isMissing, isTrue);
      expect(stateA.metadataVersion, 1);
      expect(stateA.contentSha256, isNull);
      expect(stateA.volumeSerialHex, isNull);
      expect(stateA.fileIdHex, isNull);
      final stateZ = await store.getTrackFileState(_trackZId);
      expect(stateZ!.track.title, '曲 10');
      expect(stateZ.metadataVersion, 1);

      // Upload settings/tasks start empty and default resolution uses the
      // earliest-created music root.
      expect(await store.getUploadSettings(), isNull);
      expect(await store.listUploadTasks(), isEmpty);
      final defaultDir = await store.resolveDefaultUploadDir();
      expect(defaultDir, isNotNull);
      expect(defaultDir!.rootId, _rootAId);
      expect(defaultDir.relDir, 'Uploads');
      expect(defaultDir.needsNewRoot, isFalse);
      expect(defaultDir.path, p.join(ctx.rootADir.path, 'Uploads'));

      // v7 task storage works on the migrated schema and leaves existing rows
      // untouched; abort + cleanup return the task tables to empty.
      final created = await store.createUploadTask(
        requestId: 'v6-migrated-req',
        fileName: 'song.mp3',
        sizeBytes: 32,
        sha256: _sha256A,
        destinationRootId: _rootAId,
        destinationRelDir: 'Uploads',
        now: DateTime.utc(2027),
      );
      expect(created.created, isTrue);
      expect(created.task.state, UploadTaskState.receiving);
      expect(
        created.task.tempRelPath,
        'Uploads/.personal-music-incoming/${created.task.id}.part',
      );
      expect(created.task.sha256, _sha256A);
      await store.abortUploadTask(
        created.task.id,
        now: DateTime.utc(2027, 1, 1, 0, 1),
      );
      expect(
        (await store.getUploadTask(created.task.id))!.state,
        UploadTaskState.aborted,
      );
      expect(await store.deleteUploadTask(created.task.id), isTrue);
      expect(await store.listUploadTasks(), isEmpty);
      expect((await store.loadManualOrder()).orderRevision, 7);
      expect(await store.listFavoriteTrackIds(), <String>[
        _trackAId,
        'unknown-track-id',
      ]);

      await store.close();
      closed = true;

      final raw = sqlite3.open(ctx.databasePath);
      try {
        expect(raw.select('PRAGMA user_version').single['user_version'], 7);
        final indexes = raw
            .select("SELECT name FROM sqlite_master WHERE type = 'index'")
            .map((row) => row['name']! as String)
            .toSet();
        expect(
          indexes,
          containsAll(<String>[
            'idx_tracks_size_content',
            'idx_upload_tasks_state_expires',
            'idx_cover_stage_expires',
            'idx_tag_jobs_state_updated',
            'uq_tag_jobs_active_track',
          ]),
        );
        for (final row in raw.select('SELECT kind FROM library_roots')) {
          expect(row['kind'], 'music');
        }
        for (final row in raw.select(
          'SELECT content_sha256, metadata_version, volume_serial_hex, '
          'file_id_hex FROM tracks',
        )) {
          expect(row['content_sha256'], isNull);
          expect(row['metadata_version'], 1);
          expect(row['volume_serial_hex'], isNull);
          expect(row['file_id_hex'], isNull);
        }
        for (final table in <String>[
          'upload_settings',
          'upload_tasks',
          'cover_stage',
          'tag_write_jobs',
        ]) {
          expect(
            raw.select('SELECT COUNT(*) AS c FROM $table').single['c'],
            0,
            reason: table,
          );
        }
        final recentRows = raw.select(
          'SELECT track_id, played_at FROM recent_plays ORDER BY rowid',
        );
        expect(recentRows.map((row) => row['track_id']).toList(), <String>[
          _trackBId,
          'unknown-track-id',
        ]);
        final taskFks = raw.select("PRAGMA foreign_key_list('upload_tasks')");
        expect(taskFks, hasLength(1));
        expect(taskFks.single['table'], 'library_roots');
        final settingsFks = raw.select(
          "PRAGMA foreign_key_list('upload_settings')",
        );
        expect(settingsFks, hasLength(1));
        expect(settingsFks.single['table'], 'library_roots');
        final jobFks = raw.select("PRAGMA foreign_key_list('tag_write_jobs')");
        expect(jobFks, hasLength(1));
        expect(jobFks.single['table'], 'tracks');
        expect(raw.select("PRAGMA foreign_key_list('cover_stage')"), isEmpty);
      } finally {
        raw.dispose();
      }

      expect(
        _rawRows(
          ctx.databasePath,
          'SELECT $_legacyLibraryRootColumns FROM library_roots ORDER BY id',
        ),
        rootsBefore,
      );
      expect(
        _rawRows(
          ctx.databasePath,
          'SELECT $_legacyTrackColumns FROM tracks ORDER BY id',
        ),
        tracksBefore,
      );
      for (final entry in otherBefore.entries) {
        expect(
          _rawRows(ctx.databasePath, 'SELECT * FROM ${entry.key}'),
          entry.value,
          reason: entry.key,
        );
      }
    },
  );
}
