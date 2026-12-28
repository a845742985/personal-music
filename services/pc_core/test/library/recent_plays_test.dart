import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../support/sqlite_test_setup.dart';
import 'library_test_utils.dart';
import 'query_test_utils.dart';

String _ts(DateTime value) {
  final utc = value.toUtc();
  String two(int part) => part.toString().padLeft(2, '0');
  final fraction = (utc.millisecond * 1000 + utc.microsecond)
      .toString()
      .padLeft(6, '0');
  final year = utc.year.toString().padLeft(4, '0');
  return '$year-${two(utc.month)}-${two(utc.day)}T${two(utc.hour)}:'
      '${two(utc.minute)}:${two(utc.second)}.$fraction'
      'Z';
}

Map<String, String> _idsByPath(ManualOrderSnapshot snapshot) {
  return <String, String>{
    for (final track in snapshot.tracks) track.relativePath: track.id,
  };
}

/// File-backed store helper for raw-SQL setup and close/reopen tests.
class _RecentFileLibrary {
  _RecentFileLibrary._({
    required this.tempDir,
    required this.rootDir,
    required this.coverDir,
    required this.databasePath,
    required this.store,
  });

  static Future<_RecentFileLibrary> create() async {
    configureSqliteForTests();
    final tempDir = Directory.systemTemp.createTempSync('pc_core_recent_test_');
    final rootDir = Directory(p.join(tempDir.path, 'music'))
      ..createSync(recursive: true);
    final coverDir = p.join(tempDir.path, 'covers');
    final databasePath = p.join(tempDir.path, 'library.sqlite');
    final store = await LibraryStore.open(
      databasePath: databasePath,
      coverCacheDir: coverDir,
    );
    // Force schema creation before any direct SQL is applied to the file.
    await store.listRecentTrackIds();
    return _RecentFileLibrary._(
      tempDir: tempDir,
      rootDir: rootDir,
      coverDir: coverDir,
      databasePath: databasePath,
      store: store,
    );
  }

  final Directory tempDir;
  final Directory rootDir;
  final String coverDir;
  final String databasePath;
  LibraryStore store;
  bool _isOpen = true;

  Future<void> close() async {
    if (!_isOpen) return;
    await store.close();
    _isOpen = false;
  }

  Future<void> reopen() async {
    await close();
    store = await LibraryStore.open(
      databasePath: databasePath,
      coverCacheDir: coverDir,
    );
    _isOpen = true;
  }

  /// Executes raw SQL statements while the store is closed, then reopens.
  Future<void> closeAndApplyRaw(
    List<(String, List<Object?>)> statements,
  ) async {
    await close();
    final db = sqlite3.open(databasePath);
    try {
      for (final (sql, parameters) in statements) {
        db.execute(sql, parameters);
      }
    } finally {
      db.dispose();
    }
    await reopen();
  }

  /// Reads rows through a second connection; the store may stay open.
  Future<List<Map<String, Object?>>> rawQuery(String sql) async {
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

  /// Writes and scans `name.mp3` files, returning IDs keyed by file name.
  Future<Map<String, String>> seedTracks(List<String> names) async {
    final reader = FakeMetadataReader(rootDir);
    for (final name in names) {
      await File(p.join(rootDir.path, '$name.mp3')).writeAsBytes(
        testBytes(16 + name.length, seed: name.codeUnitAt(0)),
        flush: true,
      );
    }
    final root = await store.addRoot(rootDir.path);
    final scan = await store.rescanRoot(root.id, reader.call);
    expect(scan.errors, 0);
    final snapshot = await store.loadManualOrder();
    return <String, String>{
      for (final track in snapshot.tracks)
        p.posix.basenameWithoutExtension(track.relativePath): track.id,
    };
  }

  Future<void> dispose() async {
    await close();
    try {
      tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Best-effort cleanup.
    }
  }
}

void main() {
  configureSqliteForTests();

  test('a new database has no recent plays and clearing is a no-op', () async {
    final fixture = await createLibraryFixture();
    expect(await fixture.store.listRecentTrackIds(), isEmpty);
    expect(await fixture.store.listRecentTracks(), isEmpty);
    await fixture.store.clearRecentPlays();
    expect(await fixture.store.listRecentTrackIds(), isEmpty);
    expect(await fixture.store.listRecentTracks(), isEmpty);
    expect(
      await fixture.store.pruneUnreferencedCovers(),
      0,
      reason: 'cover pruning is unrelated to recent plays',
    );
  });

  test('recordRecentPlay validates empty and unknown IDs without writing, and '
      'accepts missing-file rows', () async {
    final q = await createQueryFixture(<String, AudioMetadata>{
      'a.mp3': meta('Track A'),
      'b.mp3': meta('Track B'),
    });
    final ids = _idsByPath(await q.store.loadManualOrder());
    final a = ids['a.mp3']!;
    final b = ids['b.mp3']!;

    for (final emptyId in <String>['', '   ']) {
      final error = await errorOf(q.store.recordRecentPlay(emptyId));
      if (emptyId.isEmpty) {
        expect(error.code, LibraryErrorCode.invalidRecent);
        expect(error.message, 'Recent play track ID must not be empty.');
      } else {
        // IDs are not trimmed: whitespace is simply unknown.
        expect(error.code, LibraryErrorCode.invalidRecent);
        expect(error.message, 'Recent play references an unknown track ID.');
      }
      if (emptyId.isNotEmpty) {
        expect(error.toString(), isNot(contains(emptyId)));
      }
    }
    final unknown = await errorOf(q.store.recordRecentPlay('ghost-track'));
    expect(unknown.code, LibraryErrorCode.invalidRecent);
    expect(unknown.message, 'Recent play references an unknown track ID.');
    expect(unknown.toString(), isNot(contains('ghost-track')));
    expect(await q.store.listRecentTrackIds(), isEmpty);

    // Invalid calls never disturb an existing entry.
    final t0 = DateTime.utc(2026, 2, 1, 12);
    await q.store.recordRecentPlay(a, playedAt: t0);
    await errorOf(q.store.recordRecentPlay(''));
    await errorOf(q.store.recordRecentPlay('ghost-track'));
    expect(await q.store.listRecentTrackIds(), <String>[a]);
    expect(await q.store.listRecentTracks(), hasLength(1));

    // A row marked missing still counts as known and is returned with
    // isMissing = true; it stays in listRecentTrackIds as well.
    File(q.f.absolutePath('b.mp3')).deleteSync();
    final rescan = await q.rescan();
    expect(rescan.missing, 1);
    expect(rescan.errors, 0);
    await q.store.recordRecentPlay(
      b,
      playedAt: t0.add(const Duration(seconds: 1)),
    );
    expect(await q.store.listRecentTrackIds(), <String>[b, a]);
    final recent = await q.store.listRecentTracks();
    expect(recent.map((track) => track.id), <String>[b, a]);
    expect(recent.first.isMissing, isTrue);
    expect(recent.last.isMissing, isFalse);
  });

  test('recordRecentPlay updates played_at, keeps one row per track, and a '
      'replay moves to the top', () async {
    final env = await _RecentFileLibrary.create();
    addTearDown(env.dispose);
    final ids = await env.seedTracks(<String>['a', 'b', 'c']);
    final a = ids['a']!;
    final b = ids['b']!;
    final c = ids['c']!;
    final t0 = DateTime.utc(2026, 1, 2, 3, 4, 5, 678, 901);

    await env.store.recordRecentPlay(a, playedAt: t0);
    await env.store.recordRecentPlay(b, playedAt: t0);
    await env.store.recordRecentPlay(c, playedAt: t0);
    // Equal timestamps are broken by rowid descending: newest insert first.
    expect(await env.store.listRecentTrackIds(), <String>[c, b, a]);
    expect(
      await env.store.listRecentTracks().then(
        (tracks) => tracks.map((track) => track.id).toList(),
      ),
      <String>[c, b, a],
    );

    // Replaying a refreshes its rowid at the same timestamp, so it tops the
    // list without creating a duplicate row.
    await env.store.recordRecentPlay(a, playedAt: t0);
    expect(await env.store.listRecentTrackIds(), <String>[a, c, b]);
    final rows = await env.rawQuery(
      'SELECT track_id, played_at FROM recent_plays ORDER BY rowid',
    );
    expect(rows, hasLength(3));
    expect(rows.map((row) => row['track_id']).toSet(), <String>{a, b, c});
    expect(
      rows.firstWhere((row) => row['track_id'] == a)['played_at'],
      '2026-01-02T03:04:05.678901Z',
    );

    // A newer timestamp moves a row to the top even if its rowid is older.
    final t1 = t0.add(const Duration(microseconds: 1));
    await env.store.recordRecentPlay(b, playedAt: t1);
    expect(await env.store.listRecentTrackIds(), <String>[b, a, c]);

    // Local DateTime values are converted to UTC before storage.
    final local = DateTime(2026, 5, 6, 7, 8, 9, 10, 11);
    await env.store.recordRecentPlay(c, playedAt: local);
    expect(await env.store.listRecentTrackIds(), <String>[c, b, a]);
    final all = await env.rawQuery(
      'SELECT track_id, played_at FROM recent_plays',
    );
    expect(
      all.firstWhere((row) => row['track_id'] == c)['played_at'],
      _ts(local),
    );
    expect(_ts(local), endsWith('Z'));

    // Omitting playedAt uses the current time with microsecond precision.
    await env.store.recordRecentPlay(a);
    expect(await env.store.listRecentTrackIds(), <String>[a, c, b]);
    final rawDefault = await env.rawQuery(
      "SELECT played_at FROM recent_plays WHERE track_id = '$a'",
    );
    expect(
      rawDefault.single['played_at']! as String,
      matches(RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{6}Z$')),
    );
  });

  test('listRecentTrackIds orders by played_at then rowid and listRecentTracks '
      'skips stale IDs while preserving order and limit', () async {
    final env = await _RecentFileLibrary.create();
    addTearDown(env.dispose);
    final ids = await env.seedTracks(<String>['a', 'b', 'c', 'd']);
    final a = ids['a']!;
    final b = ids['b']!;
    final c = ids['c']!;
    final d = ids['d']!;
    const insert =
        'INSERT INTO recent_plays (track_id, played_at) VALUES (?, ?)';
    await env.closeAndApplyRaw(<(String, List<Object?>)>[
      (insert, <Object?>[b, '2000-01-01T00:00:02.000000Z']),
      (insert, <Object?>[a, '2000-01-01T00:00:01.000000Z']),
      (insert, <Object?>[c, '2000-01-01T00:00:01.000000Z']),
      (insert, <Object?>[d, '2000-01-01T00:00:00.000000Z']),
      (insert, <Object?>['ghost-track', '2030-01-01T00:00:00.000000Z']),
    ]);
    expect(await env.store.listRecentTrackIds(), <String>[
      'ghost-track',
      b,
      c,
      a,
      d,
    ]);
    final tracks = await env.store.listRecentTracks();
    expect(tracks.map((track) => track.id), <String>[b, c, a, d]);
    expect(tracks.map((track) => track.title), <String>[
      'Title b.mp3',
      'Title c.mp3',
      'Title a.mp3',
      'Title d.mp3',
    ]);
    // The limit applies after stale IDs are skipped, so the ghost row does
    // not consume a slot.
    expect(
      await env.store
          .listRecentTracks(limit: 1)
          .then((value) => value.map((track) => track.id).toList()),
      <String>[b],
    );
    expect(
      await env.store
          .listRecentTracks(limit: 2)
          .then((value) => value.map((track) => track.id).toList()),
      <String>[b, c],
    );

    // The results are unmodifiable snapshots.
    final idList = await env.store.listRecentTrackIds();
    expect(() => idList.add('x'), throwsUnsupportedError);
    expect(() => idList.removeLast(), throwsUnsupportedError);
    final trackList = await env.store.listRecentTracks();
    expect(() => trackList.clear(), throwsUnsupportedError);
    expect(() => trackList.add(trackList.first), throwsUnsupportedError);

    // A stale-only table still lists its IDs but materializes no tracks.
    await env.closeAndApplyRaw(<(String, List<Object?>)>[
      ('DELETE FROM recent_plays', <Object?>[]),
      (insert, <Object?>['ghost-1', '2030-01-01T00:00:00.000000Z']),
      (insert, <Object?>['ghost-2', '2030-01-01T00:00:01.000000Z']),
    ]);
    expect(await env.store.listRecentTrackIds(), <String>[
      'ghost-2',
      'ghost-1',
    ]);
    expect(await env.store.listRecentTracks(), isEmpty);
  });

  test('recent list limits are clamped to 1..200', () async {
    final env = await _RecentFileLibrary.create();
    addTearDown(env.dispose);
    final ids = await env.seedTracks(<String>['a', 'b', 'c']);
    final a = ids['a']!;
    final b = ids['b']!;
    final c = ids['c']!;

    await env.store.recordRecentPlay(a, playedAt: DateTime.utc(2026, 1, 1));
    await env.store.recordRecentPlay(b, playedAt: DateTime.utc(2026, 1, 2));
    await env.store.recordRecentPlay(c, playedAt: DateTime.utc(2026, 1, 3));
    List<String> trackIds(List<LibraryTrack> tracks) =>
        tracks.map((track) => track.id).toList();
    expect(await env.store.listRecentTrackIds(), <String>[c, b, a]);
    expect(await env.store.listRecentTrackIds(limit: 2), <String>[c, b]);
    expect(await env.store.listRecentTrackIds(limit: 0), <String>[c]);
    expect(await env.store.listRecentTrackIds(limit: -5), <String>[c]);
    expect(await env.store.listRecentTrackIds(limit: 1000), <String>[c, b, a]);
    expect(trackIds(await env.store.listRecentTracks()), <String>[c, b, a]);
    expect(trackIds(await env.store.listRecentTracks(limit: 2)), <String>[
      c,
      b,
    ]);
    expect(trackIds(await env.store.listRecentTracks(limit: 0)), <String>[c]);
    expect(trackIds(await env.store.listRecentTracks(limit: -1)), <String>[c]);
    expect(trackIds(await env.store.listRecentTracks(limit: 1000)), <String>[
      c,
      b,
      a,
    ]);

    // 250 stale IDs fill the table; the upper clamp is 200.
    const insert =
        'INSERT INTO recent_plays (track_id, played_at) VALUES (?, ?)';
    final statements = <(String, List<Object?>)>[
      ('DELETE FROM recent_plays', <Object?>[]),
      for (var index = 0; index < 250; index++)
        (
          insert,
          <Object?>[
            'ghost-${index.toString().padLeft(3, '0')}',
            _ts(DateTime.utc(2030, 1, 1).add(Duration(seconds: index))),
          ],
        ),
    ];
    await env.closeAndApplyRaw(statements);
    final newest = await env.store.listRecentTrackIds(limit: 1000);
    expect(newest, hasLength(200));
    expect(newest.first, 'ghost-249');
    expect(newest.last, 'ghost-050');
    expect(await env.store.listRecentTrackIds(), hasLength(50));
    expect(await env.store.listRecentTrackIds(), newest.take(50));
    expect(await env.store.listRecentTrackIds(limit: 0), hasLength(1));
  });

  test(
    'recent plays persist across close and reopen and clear persists',
    () async {
      final env = await _RecentFileLibrary.create();
      addTearDown(env.dispose);
      final ids = await env.seedTracks(<String>['a', 'b']);
      final a = ids['a']!;
      final b = ids['b']!;
      final t0 = DateTime.utc(2026, 3, 4, 5, 6, 7, 8, 9);
      await env.store.recordRecentPlay(a, playedAt: t0);
      await env.store.recordRecentPlay(b, playedAt: t0);
      await env.reopen();
      expect(await env.store.listRecentTrackIds(), <String>[b, a]);
      expect(
        await env.store.listRecentTracks().then(
          (tracks) => tracks.map((track) => track.id).toList(),
        ),
        <String>[b, a],
      );
      final raw = await env.rawQuery(
        'SELECT track_id, played_at FROM recent_plays ORDER BY rowid',
      );
      expect(raw, hasLength(2));
      expect(raw[0]['played_at'], _ts(t0));
      await env.store.clearRecentPlays();
      await env.reopen();
      expect(await env.store.listRecentTrackIds(), isEmpty);
      expect(await env.store.listRecentTracks(), isEmpty);
      expect(
        await env.rawQuery('SELECT COUNT(*) AS count FROM recent_plays'),
        <Map<String, Object?>>[
          <String, Object?>{'count': 0},
        ],
      );
    },
  );

  test(
    'recent mutations are serialized in call order and reads see prior writes',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('Track A'),
        'b.mp3': meta('Track B'),
        'c.mp3': meta('Track C'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final a = ids['a.mp3']!;
      final b = ids['b.mp3']!;
      final c = ids['c.mp3']!;
      final t0 = DateTime.utc(2026, 6, 1);
      final captured = <String, Object?>{};
      final futures = <Future<void>>[
        q.store.recordRecentPlay(a, playedAt: t0),
        q.store.recordRecentPlay(b, playedAt: t0),
        q.store.listRecentTrackIds().then((value) {
          captured['afterAdd'] = value;
        }),
        q.store.recordRecentPlay(a, playedAt: t0),
        q.store.listRecentTrackIds().then((value) {
          captured['afterReplay'] = value;
        }),
        q.store
            .recordRecentPlay('unknown-track')
            .then<void>(
              (_) {},
              onError: (Object error) {
                captured['error'] = error;
              },
            ),
        q.store.listRecentTrackIds().then((value) {
          captured['afterError'] = value;
        }),
        q.store.clearRecentPlays(),
        q.store.listRecentTrackIds().then((value) {
          captured['afterClear'] = value;
        }),
        q.store.recordRecentPlay(c, playedAt: t0),
        q.store.listRecentTracks().then((value) {
          captured['finalTracks'] = value;
        }),
      ];
      await Future.wait(futures);
      expect(captured['afterAdd'], <String>[b, a]);
      expect(captured['afterReplay'], <String>[a, b]);
      expect(
        (captured['error']! as LibraryException).code,
        LibraryErrorCode.invalidRecent,
      );
      expect(captured['afterError'], <String>[a, b]);
      expect(captured['afterClear'], isEmpty);
      expect(
        (captured['finalTracks']! as List<LibraryTrack>)
            .map((track) => track.id)
            .toList(),
        <String>[c],
      );
    },
  );

  test(
    'recent plays are isolated from other tables, scans, favorites, playlists, '
    'manual order, and playback',
    () async {
      final env = await _RecentFileLibrary.create();
      addTearDown(env.dispose);
      final ids = await env.seedTracks(<String>['a', 'b']);
      final a = ids['a']!;
      final b = ids['b']!;
      await env.store.setTrackFavorite(trackId: a, favorite: true);
      final playlist = await env.store.createPlaylist(
        requestId: 'recent-isolation',
        name: 'Isolation',
        trackIds: <String>[a],
      );
      final playback = PlaybackStateRecord(
        queueTrackIds: <String>[a, b],
        currentIndex: 0,
        positionMs: 1234,
        playMode: 'sequential',
        volume: 0.5,
      );
      await env.store.savePlaybackState(playback);
      final revision = await env.store.saveManualOrder(
        orderedTrackIds: <String>[b, a],
        expectedOrderRevision: 0,
      );
      expect(revision, 1);

      const otherTables = <String>[
        'library_roots',
        'tracks',
        'scan_runs',
        'library_state',
        'playback_state',
        'playlists',
        'playlist_items',
        'favorite_tracks',
      ];
      Future<Map<String, List<Map<String, Object?>>>> snapshotOthers() async {
        return <String, List<Map<String, Object?>>>{
          for (final table in otherTables)
            table: await env.rawQuery('SELECT * FROM $table ORDER BY rowid'),
        };
      }

      final otherBefore = await snapshotOthers();
      final t0 = DateTime.utc(2026, 7, 1);
      await env.store.recordRecentPlay(a, playedAt: t0);
      await env.store.recordRecentPlay(b, playedAt: t0);
      await env.store.recordRecentPlay(a, playedAt: t0);
      expect(await env.store.listRecentTrackIds(), <String>[a, b]);
      expect(await snapshotOthers(), otherBefore);
      await env.store.clearRecentPlays();
      expect(await snapshotOthers(), otherBefore);

      // Operations on other tables leave recent_plays untouched.
      await env.store.recordRecentPlay(a, playedAt: t0);
      await env.store.recordRecentPlay(b, playedAt: t0);
      final recentBefore = await env.rawQuery(
        'SELECT * FROM recent_plays ORDER BY rowid',
      );
      await env.store.setTrackFavorite(trackId: b, favorite: true);
      await env.store.addPlaylistTracks(
        playlistId: playlist.playlist.id,
        expectedVersion: 1,
        trackIds: <String>[b],
      );
      await env.store.savePlaybackState(
        PlaybackStateRecord(
          queueTrackIds: <String>[b, a],
          currentIndex: 1,
          positionMs: 999,
          playMode: 'shuffle',
          volume: 0.25,
        ),
      );
      await env.store.saveManualOrder(
        orderedTrackIds: <String>[a, b],
        expectedOrderRevision: 1,
      );
      final rescanReader = FakeMetadataReader(env.rootDir);
      expect((await env.store.rescanAll(rescanReader.call)).single.errors, 0);
      expect(
        await env.rawQuery('SELECT * FROM recent_plays ORDER BY rowid'),
        recentBefore,
      );
      expect(await env.store.listRecentTrackIds(), <String>[b, a]);

      final otherAfter = await snapshotOthers();
      await env.store.clearRecentPlays();
      expect(await env.store.listRecentTrackIds(), isEmpty);
      expect(await snapshotOthers(), otherAfter);
      expect(await env.store.getPlaylist(playlist.playlist.id), isNotNull);
      expect((await env.store.loadPlaybackState()).queueTrackIds, <String>[
        b,
        a,
      ]);
      expect(await env.store.listFavoriteTrackIds(), <String>[a, b]);
      expect((await env.store.loadManualOrder()).orderRevision, 2);
    },
  );
}

Future<LibraryException> errorOf(Future<void> future) async {
  try {
    await future;
  } on LibraryException catch (error) {
    return error;
  }
  fail('Expected a LibraryException.');
}
