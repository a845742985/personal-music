// ignore_for_file: prefer_interpolation_to_compose_strings
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';

const int _trackCount = 3000;
const int _tracksPerAlbum = 12;
const int _albumCount = _trackCount ~/ _tracksPerAlbum;
const int _pageSize = 50;
const int _queryIterations = 7;
const int _loadIterations = 7;
const int _saveIterations = 5;
const String _defaultEvidencePath =
    '../../docs/evidence/2026-12-28-pc-s2-04-performance.json';
const String _hostProbeCommand =
    r'$cpu=(Get-CimInstance Win32_Processor | Select-Object -First 1 -ExpandProperty Name); '
    r'$mem=[math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory/1MB); '
    r'$os=(Get-CimInstance Win32_OperatingSystem).Caption; '
    r'Write-Output $cpu; Write-Output $mem; Write-Output $os';

const List<String> _artists = <String>[
  '周杰伦',
  '林俊杰',
  '陈奕迅',
  '王菲',
  '邓紫棋',
  '五月天',
  '李荣浩',
  '毛不易',
  '孙燕姿',
  '张学友',
  '刘德华',
  '莫文蔚',
  '蔡依林',
  '薛之谦',
  '许嵩',
  '朴树',
  '汪峰',
  '赵雷',
  '宋冬野',
  '阿肆',
  'Aurora',
  'The Midnight',
  'Nova Lane',
  'Echo Park',
  'Luna Field',
  'Paper Kites',
  'Silver Fox',
  'Blue Harbor',
  'Neon Youth',
  'Velvet Sky',
  '周深',
  '汪苏泷',
  '华晨宇',
  '张杰',
  '陶喆',
  'Adele',
  'Coldplay',
  'Radiohead',
  'Daft Punk',
  'Muse',
];

const List<String> _genres = <String>[
  'Pop',
  'Rock',
  'Jazz',
  'Classical',
  'Electronic',
  'Folk',
  'R&B',
  'Soundtrack',
];

const List<String> _searchTerms = <String>[
  '夜',
  'love',
  '周杰伦',
  '夜曲专辑',
  '第10首',
  'ＬＯＶＥ',
  '100%',
  'track 1',
  'zzzz-no-such-term',
];

Future<void> main(List<String> args) async {
  final outputPath = _parseOutputPath(args);
  _configureSqlite();
  final totalWatch = Stopwatch()..start();
  final tempDir = Directory.systemTemp.createTempSync('pc_core_perf_3000_');
  Map<String, Object?>? measured;
  var tempRemoved = false;
  try {
    measured = await _runBenchmark(tempDir);
  } finally {
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      tempRemoved = !tempDir.existsSync();
    } catch (_) {
      tempRemoved = false;
    }
  }
  totalWatch.stop();

  final report = <String, Object?>{
    'schemaVersion': 1,
    'task': 'S2-04',
    'title': 'pc_core 3000-track performance baseline',
    'generatedAt': DateTime.now().toUtc().toIso8601String(),
    'command': 'dart run tool/performance_3000.dart',
    'environment': _environment(),
    'fixture': measured['fixture'],
    'methodology': measured['methodology'],
    'results': measured['results'],
    'cleanup': <String, Object?>{
      'temporaryDirectoryRemoved': tempRemoved,
      'tempDirectoryWasUnderSystemTemp': true,
    },
    'totalWallTimeMs': _ms(totalWatch.elapsedMicroseconds),
    'notes': <String>[
      'The fixture uses real temporary files on disk (nested artist/album directories), a real drift/SQLite database and cover-cache directory, and a fake in-memory metadata reader. No audio is decoded and no covers are generated.',
      'firstScan is a single run that includes directory enumeration, 3000 File.stat calls, 3000 fake metadata reads and 3000 inserts in one drift transaction.',
      'sort/search/locate/listAlbums/loadManualOrder/saveManualOrder values are p50 (lower median) and max over recorded samples after one warmup call. See methodology.iterations.',
      'The v5 database used for the migration measurement is the freshly populated v6 database with only recent_plays dropped and user_version reset to 5; all other tables and 3000 rows are retained.',
      'Measurements are from one Windows x64 machine and are not a cross-machine guarantee. Regular dart test does not run this tool.',
    ],
  };

  final outputFile = File(p.normalize(p.absolute(outputPath)));
  await outputFile.parent.create(recursive: true);
  await outputFile.writeAsString(
    const JsonEncoder.withIndent('  ').convert(report),
    flush: true,
  );
  stdout.writeln('Wrote ' + outputFile.path);
  stdout.writeln(
    'Total wall time: ' + totalWatch.elapsedMilliseconds.toString() + ' ms',
  );
}

String _parseOutputPath(List<String> args) {
  if (args.isEmpty) return _defaultEvidencePath;
  final argument = args.first;
  if (argument == '--help' || argument == '-h') {
    stdout.writeln(
      'Usage: dart run tool/performance_3000.dart [--output <path>]',
    );
    stdout.writeln(
      'Runs the 3000-track baseline in a temporary directory and writes JSON evidence.',
    );
    stdout.writeln('Default output: ' + _defaultEvidencePath);
    exit(0);
  }
  if (argument == '--output') {
    if (args.length != 2) {
      stderr.writeln('--output requires exactly one path');
      exit(64);
    }
    return args[1];
  }
  if (argument.startsWith('--output=')) {
    return argument.substring('--output='.length);
  }
  stderr.writeln('Unknown argument: ' + argument);
  exit(64);
}

void _configureSqlite() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  if (!Platform.isWindows) return;
  final envDll = Platform.environment['PM_SQLITE3_DLL'];
  final candidates = <String>[
    if (envDll != null && envDll.isNotEmpty) envDll,
    'D:/toolchains/cache/sqlite3/sqlite3.dll',
    'C:/Windows/System32/sqlite3.dll',
  ];
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) {
      open.overrideFor(
        OperatingSystem.windows,
        () => DynamicLibrary.open(candidate),
      );
      return;
    }
  }
}

String _pad(int value, int width) => value.toString().padLeft(width, '0');

String _titleFor(int index, int trackNumber) {
  final number = trackNumber.toString();
  if (index % 53 == 0) return '100% 第' + number + '首';
  if (index % 37 == 0) return 'ＬＯＶＥ ＳＯＮＧ ' + number;
  if (index % 3 == 0) return '夜的第' + number + '首';
  if (index % 3 == 1) return 'Love Song ' + number;
  return '第' + number + '首 Track ' + (index + 1).toString();
}

Future<Map<String, Object?>> _runBenchmark(Directory tempDir) async {
  final rootDir = Directory(p.join(tempDir.path, 'music'))
    ..createSync(recursive: true);
  final coverDir = p.join(tempDir.path, 'covers');
  final databasePath = p.join(tempDir.path, 'library.sqlite');

  final generationWatch = Stopwatch()..start();
  final metadataByRelative = <String, AudioMetadata>{};
  final createdDirectories = <String>{};
  final formatCounts = <String, int>{'mp3': 0, 'flac': 0, 'wav': 0};
  var totalFileBytes = 0;
  for (var index = 0; index < _trackCount; index++) {
    final albumIndex = index ~/ _tracksPerAlbum;
    final trackNumber = index % _tracksPerAlbum + 1;
    final artist = _artists[albumIndex % _artists.length];
    final album = albumIndex.isEven
        ? '夜曲专辑 ' + _pad(albumIndex ~/ 2 + 1, 3)
        : 'Love Album ' + (albumIndex + 1).toString();
    final title = _titleFor(index, trackNumber);
    final extension = index % 10 < 5
        ? 'mp3'
        : (index % 10 < 8 ? 'flac' : 'wav');
    final albumDirectory = p.join(
      rootDir.path,
      artist,
      'album_' + _pad(albumIndex, 3),
    );
    if (createdDirectories.add(albumDirectory)) {
      Directory(albumDirectory).createSync(recursive: true);
    }
    final fileName = _pad(index + 1, 5) + ' ' + title + '.' + extension;
    final file = File(p.join(albumDirectory, fileName));
    final length = 16 + index % 33;
    final bytes = <int>[
      for (var offset = 0; offset < length; offset++)
        (index * 31 + offset * 17 + 3) & 0xFF,
    ];
    file.writeAsBytesSync(bytes, flush: false);
    totalFileBytes += length;
    formatCounts[extension] = (formatCounts[extension] ?? 0) + 1;
    final relativePath = p.posix.joinAll(
      p.split(p.relative(file.path, from: rootDir.path)),
    );
    metadataByRelative[relativePath] = AudioMetadata(
      title: title,
      artist: artist,
      album: album,
      albumArtist: artist,
      genre: _genres[index % _genres.length],
      year: albumIndex % 9 == 0 ? null : 1990 + albumIndex % 35,
      trackNumber: trackNumber,
      discNumber: (trackNumber - 1) ~/ 6 + 1,
      durationMs: index % 13 == 0 ? null : 120000 + (index * 7919) % 240000,
      sampleRate: extension == 'flac'
          ? (index % 4 == 0 ? 96000 : 44100)
          : (extension == 'wav' ? 48000 : 44100),
      channels: 2,
      bitDepth: extension == 'mp3'
          ? null
          : (extension == 'flac' && index % 3 == 0 ? 24 : 16),
    );
  }
  generationWatch.stop();

  var readerCalls = 0;
  Future<AudioMetadata> reader(
    String absolutePath, {
    required bool includeCover,
  }) async {
    readerCalls++;
    final relativePath = p.posix.joinAll(
      p.split(p.relative(absolutePath, from: rootDir.path)),
    );
    final metadata = metadataByRelative[relativePath];
    if (metadata == null) {
      throw StateError('Missing fixture metadata for ' + relativePath);
    }
    return metadata;
  }

  final store = await LibraryStore.open(
    databasePath: databasePath,
    coverCacheDir: coverDir,
  );
  final root = await store.addRoot(rootDir.path);
  final firstScanWatch = Stopwatch()..start();
  final scan = await store.rescanRoot(root.id, reader);
  firstScanWatch.stop();
  if (scan.added != _trackCount ||
      scan.errors != 0 ||
      scan.updated != 0 ||
      scan.missing != 0 ||
      readerCalls != _trackCount) {
    throw StateError(
      'Unexpected first scan result: added=' +
          scan.added.toString() +
          ' errors=' +
          scan.errors.toString() +
          ' readerCalls=' +
          readerCalls.toString(),
    );
  }
  final countAfterScan = await store.countTracks();
  if (countAfterScan != _trackCount) {
    throw StateError('Unexpected track count: ' + countAfterScan.toString());
  }

  final sorts = <Map<String, Object?>>[];
  for (final field in TrackSortField.values) {
    for (final direction in SortDirection.values) {
      final result = await _measureSort(store, field, direction);
      sorts.add(result);
      stdout.writeln(
        'sort ' +
            field.name +
            '/' +
            direction.name +
            ': first p50=' +
            _formatDouble(result['firstPageMs'] as double) +
            'ms last p50=' +
            _formatDouble(result['lastPageMs'] as double) +
            'ms',
      );
    }
  }

  final searches = <Map<String, Object?>>[];
  for (final term in _searchTerms) {
    final result = await _measureSearch(store, term);
    searches.add(result);
    stdout.writeln(
      'search ' +
          term +
          ': total=' +
          (result['totalMatches'] as int).toString() +
          ' query p50=' +
          _formatDouble(result['queryP50Ms'] as double) +
          'ms count p50=' +
          _formatDouble(result['countP50Ms'] as double) +
          'ms',
    );
  }

  final initial = await store.loadManualOrder();
  if (initial.tracks.length != _trackCount) {
    throw StateError('Unexpected manual order track count');
  }
  final forwardIds = <String>[for (final track in initial.tracks) track.id];
  final backwardIds = forwardIds.reversed.toList(growable: false);

  final locateResults = <Map<String, Object?>>[];
  locateResults.add(
    await _measureLocate(
      store,
      'first-custom',
      forwardIds.first,
      const TrackSort(
        field: TrackSortField.custom,
        direction: SortDirection.asc,
      ),
    ),
  );
  locateResults.add(
    await _measureLocate(
      store,
      'middle-custom',
      forwardIds[_trackCount ~/ 2],
      const TrackSort(
        field: TrackSortField.custom,
        direction: SortDirection.asc,
      ),
    ),
  );
  locateResults.add(
    await _measureLocate(
      store,
      'last-custom',
      forwardIds.last,
      const TrackSort(
        field: TrackSortField.custom,
        direction: SortDirection.asc,
      ),
    ),
  );
  locateResults.add(
    await _measureLocate(
      store,
      'unknown-custom',
      'perf-no-such-track',
      const TrackSort(
        field: TrackSortField.custom,
        direction: SortDirection.asc,
      ),
    ),
  );
  locateResults.add(
    await _measureLocate(
      store,
      'middle-title-asc',
      forwardIds[_trackCount ~/ 2],
      const TrackSort(
        field: TrackSortField.title,
        direction: SortDirection.asc,
      ),
    ),
  );

  await store.listAlbums();
  final albumStats = await _measure(() async {
    await store.listAlbums();
  }, _queryIterations);
  final albums = await store.listAlbums();

  await store.loadManualOrder();
  final loadStats = await _measure(() async {
    await store.loadManualOrder();
  }, _loadIterations);

  var revision = initial.orderRevision;
  var useBackward = true;
  revision = await store.saveManualOrder(
    orderedTrackIds: backwardIds,
    expectedOrderRevision: revision,
  );
  useBackward = false;
  final saveWarmupRevision = revision;
  final saveStats = await _measure(() async {
    final ids = useBackward ? backwardIds : forwardIds;
    revision = await store.saveManualOrder(
      orderedTrackIds: ids,
      expectedOrderRevision: revision,
    );
    useBackward = !useBackward;
  }, _saveIterations);
  final finalManual = await store.loadManualOrder();

  final firstPageSample = await store.queryTracks(
    query: const TrackQuery(),
    limit: _pageSize,
  );
  var lastPageSample = firstPageSample;
  while (lastPageSample.nextCursor != null) {
    lastPageSample = await store.queryTracks(
      query: const TrackQuery(),
      limit: _pageSize,
      cursor: lastPageSample.nextCursor,
    );
  }

  await store.close();

  final raw = sqlite3.open(databasePath);
  try {
    raw.execute('DROP TABLE recent_plays');
    raw.execute('PRAGMA user_version = 5');
  } finally {
    raw.dispose();
  }
  final openWatch = Stopwatch()..start();
  final migrated = await LibraryStore.open(
    databasePath: databasePath,
    coverCacheDir: coverDir,
  );
  openWatch.stop();
  final firstQueryWatch = Stopwatch()..start();
  final missingTrack = await migrated.getTrack('perf-no-such-track');
  firstQueryWatch.stop();
  final recentInitially = await migrated.listRecentTrackIds();
  final tracksAfterMigration = await migrated.countTracks();
  await migrated.recordRecentPlay(
    forwardIds.first,
    playedAt: DateTime.utc(2026, 1, 1),
  );
  final recentAfterOne = await migrated.listRecentTrackIds();
  final recentTracksAfterOne = await migrated.listRecentTracks();
  await migrated.close();
  final verify = sqlite3.open(databasePath);
  final userVersionAfter = verify
      .select('PRAGMA user_version')
      .single['user_version'];
  verify.dispose();

  final fixture = <String, Object?>{
    'trackCount': _trackCount,
    'fileCount': _trackCount,
    'albumCount': _albumCount,
    'artistCount': _artists.length,
    'filesByFormat': formatCounts,
    'totalFileBytes': totalFileBytes,
    'embeddedCoverCount': 0,
    'missingFileCount': 0,
    'fixtureGenerationMs': _ms(generationWatch.elapsedMicroseconds),
    'layout':
        'temporary music directory: <artist>/album_NNN/<00001..03000> <title>.<mp3|flac|wav>',
    'metadataReader':
        'fake in-memory AudioMetadataReader keyed by relative path; no FRB, no audio decoding',
    'temporary': true,
  };

  final methodology = <String, Object?>{
    'timer': 'Stopwatch elapsed microseconds reported as milliseconds',
    'rounding': 'milliseconds rounded to 3 decimals',
    'p50': 'lower median of recorded samples',
    'iterations': <String, Object?>{
      'firstScan': 1,
      'sortFirstPage': _queryIterations,
      'sortLastPage': _queryIterations,
      'searchQuery': _queryIterations,
      'searchCount': _queryIterations,
      'locate': _queryIterations,
      'listAlbums': _queryIterations,
      'loadManualOrder': _loadIterations,
      'saveManualOrder': _saveIterations,
      'v5ToV6Migration': 1,
    },
    'warmup':
        'Queries, reads, and listAlbums run one unrecorded warmup call before sampling. Manual-order save runs one unrecorded warmup save. First scan and migration are single cold-ish runs.',
    'pageSize': _pageSize,
    'sorts':
        '7 fields x asc/desc; custom ignores direction as documented. Last-page cursor is obtained by walking all pages before timing.',
    'search':
        'queryTracks(search: term, sort: title asc, limit: 50) and countTracks(search: term) for each term.',
    'locate':
        'locateTrack(trackId, query: custom asc or title asc, limit: 50) for first/middle/last/unknown IDs.',
    'manualOrder':
        'loadManualOrder over all 3000 rows; saveManualOrder alternates the original and reversed full ID lists, incrementing the order revision each time.',
    'migration':
        'The v5 database is the populated v6 database with recent_plays dropped and user_version reset to 5; LibraryStore.open plus the first getTrack query performs the v5-to-v6 migration.',
  };

  final results = <String, Object?>{
    'firstScan': <String, Object?>{
      'singleRunMs': _ms(firstScanWatch.elapsedMicroseconds),
      'added': scan.added,
      'updated': scan.updated,
      'unchanged': scan.unchanged,
      'missing': scan.missing,
      'errors': scan.errors,
      'readerCalls': readerCalls,
      'tracksAfterScan': countAfterScan,
    },
    'sorts': sorts,
    'searches': searches,
    'locate': locateResults,
    'listAlbums': <String, Object?>{
      'albumCount': albums.length,
      'sumOfTrackCounts': albums.fold<int>(
        0,
        (sum, album) => sum + album.trackCount,
      ),
      'samples': albumStats.toJson(),
    },
    'manualOrder': <String, Object?>{
      'trackCount': forwardIds.length,
      'initialOrderRevision': initial.orderRevision,
      'load': loadStats.toJson(),
      'save': <String, Object?>{
        ...saveStats.toJson(),
        'unrecordedWarmupWrites': 1,
        'warmupRevisionAfter': saveWarmupRevision,
        'finalOrderRevision': finalManual.orderRevision,
        'finalFirstRelativePath': finalManual.tracks.first.relativePath,
        'finalLastRelativePath': finalManual.tracks.last.relativePath,
        'orderStrategy': 'alternates original and reversed full ID lists',
        'measuredRevisionsMatch': revision == finalManual.orderRevision,
      },
    },
    'sanityChecks': <String, Object?>{
      'customFirstPageFirstId': firstPageSample.tracks.first.id,
      'customFirstPageRows': firstPageSample.tracks.length,
      'customLastPageRows': lastPageSample.tracks.length,
      'customLastPageHasNext': lastPageSample.nextCursor != null,
      'v5ToV6Migration': <String, Object?>{
        'openMs': _ms(openWatch.elapsedMicroseconds),
        'firstQueryMs': _ms(firstQueryWatch.elapsedMicroseconds),
        'openPlusFirstQueryMs': _ms(
          openWatch.elapsedMicroseconds + firstQueryWatch.elapsedMicroseconds,
        ),
        'missingLookupWasNull': missingTrack == null,
        'tracksAfterMigration': tracksAfterMigration,
        'recentRowsBefore': recentInitially.length,
        'recentRowsAfterOneRecord': recentAfterOne.length,
        'recentTracksMaterializedAfterOneRecord': recentTracksAfterOne.length,
        'userVersionAfter': userVersionAfter,
      },
    },
  };

  return <String, Object?>{
    'fixture': fixture,
    'methodology': methodology,
    'results': results,
  };
}

Future<Map<String, Object?>> _measureSort(
  LibraryStore store,
  TrackSortField field,
  SortDirection direction,
) async {
  final query = TrackQuery(
    sort: TrackSort(field: field, direction: direction),
  );
  final firstWarm = await store.queryTracks(query: query, limit: _pageSize);
  var page = firstWarm;
  String? lastCursor;
  var pages = 1;
  while (page.nextCursor != null) {
    lastCursor = page.nextCursor;
    page = await store.queryTracks(
      query: query,
      limit: _pageSize,
      cursor: lastCursor,
    );
    pages++;
  }
  final firstStats = await _measure(() async {
    await store.queryTracks(query: query, limit: _pageSize);
  }, _queryIterations);
  final lastStats = await _measure(() async {
    await store.queryTracks(query: query, limit: _pageSize, cursor: lastCursor);
  }, _queryIterations);
  final firstPage = await store.queryTracks(query: query, limit: _pageSize);
  final lastPage = await store.queryTracks(
    query: query,
    limit: _pageSize,
    cursor: lastCursor,
  );
  return <String, Object?>{
    'field': field.name,
    'direction': direction.name,
    'limit': _pageSize,
    'total': firstPage.total,
    'pagesWalked': pages,
    'firstPage': <String, Object?>{
      ...firstStats.toJson(),
      'rows': firstPage.tracks.length,
      'hasNext': firstPage.nextCursor != null,
      'hasPrevious': firstPage.previousCursor != null,
    },
    'firstPageMs': firstStats.p50Ms,
    'lastPage': <String, Object?>{
      ...lastStats.toJson(),
      'rows': lastPage.tracks.length,
      'hasNext': lastPage.nextCursor != null,
      'hasPrevious': lastPage.previousCursor != null,
    },
    'lastPageMs': lastStats.p50Ms,
  };
}

Future<Map<String, Object?>> _measureSearch(
  LibraryStore store,
  String term,
) async {
  final query = TrackQuery(
    search: term,
    sort: const TrackSort(
      field: TrackSortField.title,
      direction: SortDirection.asc,
    ),
  );
  await store.queryTracks(query: query, limit: _pageSize);
  final queryStats = await _measure(() async {
    await store.queryTracks(query: query, limit: _pageSize);
  }, _queryIterations);
  await store.countTracks(search: term);
  final countStats = await _measure(() async {
    await store.countTracks(search: term);
  }, _queryIterations);
  final sample = await store.queryTracks(query: query, limit: _pageSize);
  final count = await store.countTracks(search: term);
  return <String, Object?>{
    'term': term,
    'totalMatches': sample.total,
    'countTracks': count,
    'returnedRows': sample.tracks.length,
    'sort': 'title asc',
    'query': queryStats.toJson(),
    'count': countStats.toJson(),
    'queryP50Ms': queryStats.p50Ms,
    'queryMaxMs': queryStats.maxMs,
    'countP50Ms': countStats.p50Ms,
    'countMaxMs': countStats.maxMs,
  };
}

Future<Map<String, Object?>> _measureLocate(
  LibraryStore store,
  String label,
  String trackId,
  TrackSort sort,
) async {
  final query = TrackQuery(sort: sort);
  await store.locateTrack(trackId: trackId, query: query, limit: _pageSize);
  final stats = await _measure(() async {
    await store.locateTrack(trackId: trackId, query: query, limit: _pageSize);
  }, _queryIterations);
  final sample = await store.locateTrack(
    trackId: trackId,
    query: query,
    limit: _pageSize,
  );
  return <String, Object?>{
    ...stats.toJson(),
    'label': label,
    'sortField': sort.field.name,
    'sortDirection': sort.direction.name,
    'limit': _pageSize,
    'found': sample.tracks.any((track) => track.id == trackId),
    'anchorIndex': sample.anchorIndex,
    'returnedRows': sample.tracks.length,
    'total': sample.total,
    'hasPreviousCursor': sample.previousCursor != null,
    'hasNextCursor': sample.nextCursor != null,
  };
}

Future<_Stats> _measure(Future<void> Function() action, int iterations) async {
  final samples = <int>[];
  for (var index = 0; index < iterations; index++) {
    final watch = Stopwatch()..start();
    await action();
    watch.stop();
    samples.add(watch.elapsedMicroseconds);
  }
  return _Stats(samples);
}

class _Stats {
  _Stats(this.samplesMicros);

  final List<int> samplesMicros;

  List<int> get _sorted {
    final sorted = List<int>.from(samplesMicros)..sort();
    return sorted;
  }

  double get p50Ms => _ms(_sorted[(_sorted.length - 1) ~/ 2]);

  double get minMs => _ms(_sorted.first);

  double get maxMs => _ms(_sorted.last);

  double get meanMs => _ms(
    (_sorted.fold<int>(0, (sum, value) => sum + value)) ~/ _sorted.length,
  );

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'samples': samplesMicros.length,
      'p50Ms': p50Ms,
      'minMs': minMs,
      'maxMs': maxMs,
      'meanMs': meanMs,
      'samplesMs': <double>[for (final micros in samplesMicros) _ms(micros)],
    };
  }
}

double _ms(int microseconds) =>
    ((microseconds / 1000.0) * 1000).round() / 1000.0;

String _formatDouble(double value) => value.toStringAsFixed(3);

String _sqliteVersion() {
  final db = sqlite3.openInMemory();
  try {
    return db.select('SELECT sqlite_version() AS version').single['version']!
        as String;
  } finally {
    db.dispose();
  }
}

Map<String, Object?> _environment() {
  final info = <String, Object?>{
    'hostname': Platform.localHostname,
    'operatingSystem': Platform.operatingSystem,
    'operatingSystemVersion': Platform.operatingSystemVersion,
    'osCaption': null,
    'cpuModel': null,
    'totalMemoryMB': null,
    'processorCount': Platform.numberOfProcessors,
    'processorIdentifier': Platform.environment['PROCESSOR_IDENTIFIER'],
    'dartVersion': Platform.version,
    'dartExecutable': Platform.resolvedExecutable,
    'sqliteVersion': _sqliteVersion(),
    'currentDirectory': Directory.current.path,
    'gitCommit': null,
    'packageWorkingTreeDirty': null,
  };
  if (Platform.isWindows) {
    try {
      final result = Process.runSync('powershell', <String>[
        '-NoProfile',
        '-Command',
        _hostProbeCommand,
      ]);
      if (result.exitCode == 0) {
        final lines = LineSplitter.split(
          result.stdout as String,
        ).map((line) => line.trim()).where((line) => line.isNotEmpty).toList();
        if (lines.isNotEmpty) info['cpuModel'] = lines[0];
        if (lines.length > 1) info['totalMemoryMB'] = int.tryParse(lines[1]);
        if (lines.length > 2) info['osCaption'] = lines[2];
      }
    } catch (_) {
      // Host probing is best-effort and not part of the measured baseline.
    }
  }
  try {
    final head = Process.runSync('git', <String>[
      'rev-parse',
      '--short',
      'HEAD',
    ]);
    if (head.exitCode == 0) {
      info['gitCommit'] = (head.stdout as String).trim();
    }
    final status = Process.runSync('git', <String>[
      'status',
      '--porcelain',
      '--',
      '.',
    ]);
    if (status.exitCode == 0) {
      info['packageWorkingTreeDirty'] = (status.stdout as String)
          .trim()
          .isNotEmpty;
    }
  } catch (_) {
    // git metadata is optional.
  }
  return info;
}
