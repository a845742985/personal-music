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

void main() {
  configureSqliteForTests();

  late AppDatabase db;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() async {
    await db.close();
  });

  test('schema version 3 creates all tables, columns, and indices', () async {
    await db.customSelect('SELECT 1').get();

    expect(db.schemaVersion, 3);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.data.values.first, 3);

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

  test(
    'foreign keys and the unique (root_id, relative_path) are present',
    () async {
      await db.customSelect('SELECT 1').get();

      final fkEnabled = await db
          .customSelect('PRAGMA foreign_keys')
          .getSingle();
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

      final indexes = await db
          .customSelect("PRAGMA index_list('tracks')")
          .get();
      var foundUnique = false;
      for (final index in indexes) {
        if (index.data['unique'] != 1) continue;
        final name = index.data['name']! as String;
        final info = await db.customSelect("PRAGMA index_info('$name')").get();
        final columns = info.map((row) => row.data['name']! as String).toList();
        if (columns.length == 2 &&
            columns[0] == 'root_id' &&
            columns[1] == 'relative_path') {
          foundUnique = true;
        }
      }
      expect(foundUnique, isTrue);
    },
  );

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
}
