import 'package:drift/drift.dart';

part 'app_database.g.dart';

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

/// Drift database for the PC library. Schema version 1 is the S1-01 baseline.
@DriftDatabase(tables: [LibraryRoots, Tracks, ScanRuns])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
