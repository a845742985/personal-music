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

  test(
    'a hand-built v1 database migrates to v2 preserving every field',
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
    },
  );

  test(
    'migrated schema is v2 and new scans append without bumping revision',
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
        expect(raw.select('PRAGMA user_version').single['user_version'], 2);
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
          ]),
        );
        final tables = raw
            .select("SELECT name FROM sqlite_master WHERE type = 'table'")
            .map((row) => row['name']! as String)
            .toSet();
        expect(tables, contains('library_state'));
        final state = raw.select(
          'SELECT id, order_revision FROM library_state',
        );
        expect(state, hasLength(1));
        expect(state.single['id'], 1);
        expect(state.single['order_revision'], 0);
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
}
