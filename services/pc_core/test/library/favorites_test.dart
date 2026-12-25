import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../support/sqlite_test_setup.dart';
import 'library_test_utils.dart';
import 'query_test_utils.dart';

Map<String, String> _idsByPath(ManualOrderSnapshot snapshot) {
  return <String, String>{
    for (final track in snapshot.tracks) track.relativePath: track.id,
  };
}

/// File-backed store helper for raw-SQL setup, ordering, and close/reopen
/// tests.
class _FileLibrary {
  _FileLibrary._({
    required this.tempDir,
    required this.rootDir,
    required this.coverDir,
    required this.databasePath,
    required this.store,
  });

  static Future<_FileLibrary> create() async {
    configureSqliteForTests();
    final tempDir = Directory.systemTemp.createTempSync(
      'pc_core_favorites_test_',
    );
    final rootDir = Directory(p.join(tempDir.path, 'music'))
      ..createSync(recursive: true);
    final coverDir = p.join(tempDir.path, 'covers');
    final databasePath = p.join(tempDir.path, 'library.sqlite');
    final store = await LibraryStore.open(
      databasePath: databasePath,
      coverCacheDir: coverDir,
    );
    // Force schema creation before any direct SQL is applied to the file.
    await store.listFavoriteTrackIds();
    return _FileLibrary._(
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

  test(
    'a new database has no favorites and clearing an unknown ID is a no-op',
    () async {
      final fixture = await createLibraryFixture();
      expect(await fixture.store.listFavoriteTrackIds(), isEmpty);
      expect(
        await fixture.store.playlistIdsContainingTrack('ghost-track'),
        isEmpty,
      );
      expect(await fixture.store.playlistIdsContainingTrack(''), isEmpty);

      // Unfavoriting an unknown track succeeds as a no-op so stale favorites
      // can always be cleaned up.
      await fixture.store.setTrackFavorite(
        trackId: 'ghost-track',
        favorite: false,
      );
      expect(await fixture.store.listFavoriteTrackIds(), isEmpty);

      final ids = await fixture.store.listFavoriteTrackIds();
      expect(() => ids.add('x'), throwsUnsupportedError);
      expect(await fixture.store.listFavoriteTrackIds(), isEmpty);
    },
  );

  test('setTrackFavorite adds and removes favorites, and repeat favorite keeps '
      'created_at', () async {
    final env = await _FileLibrary.create();
    addTearDown(env.dispose);
    final ids = await env.seedTracks(<String>['a', 'b', 'c']);
    final a = ids['a']!;
    final b = ids['b']!;
    expect(await env.store.listFavoriteTrackIds(), isEmpty);

    await env.store.setTrackFavorite(trackId: a, favorite: true);
    expect(await env.store.listFavoriteTrackIds(), <String>[a]);
    final first = await env.rawQuery(
      'SELECT track_id, created_at, rowid FROM favorite_tracks',
    );
    expect(first, hasLength(1));
    expect(first.single['track_id'], a);
    final createdAt = first.single['created_at']! as String;
    expect(createdAt.endsWith('Z'), isTrue);
    expect(DateTime.parse(createdAt).isUtc, isTrue);
    final originalRowId = first.single['rowid'];

    // Re-favoriting is an idempotent no-op: same row, timestamp, and rowid.
    await env.store.setTrackFavorite(trackId: a, favorite: true);
    await env.store.setTrackFavorite(trackId: a, favorite: true);
    final again = await env.rawQuery(
      'SELECT track_id, created_at, rowid FROM favorite_tracks',
    );
    expect(again, first);
    expect(again.single['rowid'], originalRowId);
    expect(await env.store.listFavoriteTrackIds(), <String>[a]);

    await env.store.setTrackFavorite(trackId: b, favorite: true);
    expect(await env.store.listFavoriteTrackIds(), <String>[a, b]);

    await env.store.setTrackFavorite(trackId: a, favorite: false);
    expect(await env.store.listFavoriteTrackIds(), <String>[b]);
    await env.store.setTrackFavorite(trackId: a, favorite: false);
    expect(await env.store.listFavoriteTrackIds(), <String>[b]);
    final afterRemove = await env.rawQuery(
      'SELECT track_id FROM favorite_tracks ORDER BY rowid',
    );
    expect(afterRemove.map((row) => row['track_id']).toList(), <String>[b]);

    await env.store.setTrackFavorite(trackId: b, favorite: false);
    expect(await env.store.listFavoriteTrackIds(), isEmpty);
    expect(
      await env.rawQuery('SELECT COUNT(*) AS count FROM favorite_tracks'),
      <Map<String, Object?>>[
        <String, Object?>{'count': 0},
      ],
    );
  });

  test(
    'missing tracks can be favorited and stay favorited across rescans',
    () async {
      final env = await _FileLibrary.create();
      addTearDown(env.dispose);
      final ids = await env.seedTracks(<String>['a', 'b']);
      final a = ids['a']!;
      final rootId = (await env.store.listRoots()).single.id;
      await File(p.join(env.rootDir.path, 'a.mp3')).delete();
      final reader = FakeMetadataReader(env.rootDir);
      final scan = await env.store.rescanRoot(rootId, reader.call);
      expect(scan.missing, 1);
      final missing = await env.store.getTrack(a);
      expect(missing, isNotNull);
      expect(missing!.isMissing, isTrue);

      // A missing row still exists in `tracks`, so it can be favorited.
      await env.store.setTrackFavorite(trackId: a, favorite: true);
      expect(await env.store.listFavoriteTrackIds(), <String>[a]);
      // Rescanning leaves the favorite row alone.
      await env.store.rescanRoot(rootId, reader.call);
      expect(await env.store.listFavoriteTrackIds(), <String>[a]);
      expect((await env.store.getTrack(a))!.isMissing, isTrue);

      await env.store.setTrackFavorite(trackId: a, favorite: false);
      expect(await env.store.listFavoriteTrackIds(), isEmpty);
      // Clearing the favorite never removes the missing track row.
      expect((await env.store.getTrack(a))!.isMissing, isTrue);
    },
  );

  test(
    'setTrackFavorite rejects empty and unknown IDs with fixed English errors',
    () async {
      final env = await _FileLibrary.create();
      addTearDown(env.dispose);
      final ids = await env.seedTracks(<String>['a']);
      final a = ids['a']!;

      Future<LibraryException> errorOf(Future<Object?> future) async {
        try {
          await future;
        } on LibraryException catch (error) {
          return error;
        }
        fail('Expected a LibraryException');
      }

      for (final favorite in <bool>[true, false]) {
        final error = await errorOf(
          env.store.setTrackFavorite(trackId: '', favorite: favorite),
        );
        expect(error.code, LibraryErrorCode.invalidFavorite);
        expect(error.message, 'Favorite track ID must not be empty.');
        expect(error.message, isNot(contains('SQLite')));
      }

      final unknown = await errorOf(
        env.store.setTrackFavorite(trackId: 'ghost-track', favorite: true),
      );
      expect(unknown.code, LibraryErrorCode.invalidFavorite);
      expect(unknown.message, 'Favorite references an unknown track ID.');
      expect(unknown.message, isNot(contains('ghost-track')));
      expect(unknown.toString(), isNot(contains('ghost-track')));
      expect(await env.store.listFavoriteTrackIds(), isEmpty);
      expect(
        await env.rawQuery('SELECT COUNT(*) AS count FROM favorite_tracks'),
        <Map<String, Object?>>[
          <String, Object?>{'count': 0},
        ],
      );

      // IDs are not trimmed: a blank ID is simply unknown for favorite=true,
      // and a harmless no-op for favorite=false.
      final blank = await errorOf(
        env.store.setTrackFavorite(trackId: '   ', favorite: true),
      );
      expect(blank.code, LibraryErrorCode.invalidFavorite);
      await env.store.setTrackFavorite(trackId: '   ', favorite: false);
      expect(await env.store.listFavoriteTrackIds(), isEmpty);

      // Invalid calls never disturb an existing favorite.
      await env.store.setTrackFavorite(trackId: a, favorite: true);
      await errorOf(env.store.setTrackFavorite(trackId: '', favorite: true));
      await errorOf(env.store.setTrackFavorite(trackId: '', favorite: false));
      await errorOf(
        env.store.setTrackFavorite(trackId: 'ghost-track', favorite: true),
      );
      expect(await env.store.listFavoriteTrackIds(), <String>[a]);
    },
  );

  test('listFavoriteTrackIds orders by created_at then rowid', () async {
    final env = await _FileLibrary.create();
    addTearDown(env.dispose);
    final ids = await env.seedTracks(<String>['a', 'b', 'c', 'd', 'e']);
    // Raw rowids are b=1, a=2, c=3, d=4. Timestamps are 2000-01-01 00:00:02
    // (b), :01 (a), :01 (c), and :00 (d). Expected order: d (earliest), then
    // a before c (equal timestamp, rowid tie-break), then b.
    final insert =
        'INSERT INTO favorite_tracks (track_id, created_at) VALUES (?, ?)';
    await env.closeAndApplyRaw(<(String, List<Object?>)>[
      (insert, <Object?>[ids['b'], '2000-01-01T00:00:02.000Z']),
      (insert, <Object?>[ids['a'], '2000-01-01T00:00:01.000Z']),
      (insert, <Object?>[ids['c'], '2000-01-01T00:00:01.000Z']),
      (insert, <Object?>[ids['d'], '2000-01-01T00:00:00.000Z']),
    ]);
    expect(await env.store.listFavoriteTrackIds(), <String>[
      ids['d']!,
      ids['a']!,
      ids['c']!,
      ids['b']!,
    ]);

    // An API favorite uses the current time and a newer rowid, so it sorts
    // after the year-2000 rows. Clearing a row affects only that ID.
    await env.store.setTrackFavorite(trackId: ids['e']!, favorite: true);
    expect(await env.store.listFavoriteTrackIds(), <String>[
      ids['d']!,
      ids['a']!,
      ids['c']!,
      ids['b']!,
      ids['e']!,
    ]);
    await env.store.setTrackFavorite(trackId: ids['a']!, favorite: false);
    expect(await env.store.listFavoriteTrackIds(), <String>[
      ids['d']!,
      ids['c']!,
      ids['b']!,
      ids['e']!,
    ]);
  });

  test('favorite mutations are serialized in call order and reads see prior '
      'writes', () async {
    final q = await createQueryFixture(<String, AudioMetadata>{
      'a.mp3': meta('Track A'),
      'b.mp3': meta('Track B'),
      'c.mp3': meta('Track C'),
    });
    final ids = _idsByPath(await q.store.loadManualOrder());
    final a = ids['a.mp3']!;
    final b = ids['b.mp3']!;
    final c = ids['c.mp3']!;
    final captured = <String, Object?>{};
    final futures = <Future<void>>[
      q.store.setTrackFavorite(trackId: a, favorite: true),
      q.store.setTrackFavorite(trackId: b, favorite: true),
      q.store.listFavoriteTrackIds().then((value) {
        captured['afterAdd'] = value;
      }),
      q.store.setTrackFavorite(trackId: a, favorite: false),
      q.store.listFavoriteTrackIds().then((value) {
        captured['afterRemove'] = value;
      }),
      q.store.setTrackFavorite(trackId: c, favorite: true),
      q.store
          .setTrackFavorite(trackId: 'unknown-track', favorite: true)
          .then<void>(
            (_) {},
            onError: (Object error) {
              captured['error'] = error;
            },
          ),
      q.store.setTrackFavorite(trackId: a, favorite: true),
      q.store.listFavoriteTrackIds().then((value) {
        captured['final'] = value;
      }),
    ];
    await Future.wait(futures);
    expect(captured['afterAdd'], <String>[a, b]);
    expect(captured['afterRemove'], <String>[b]);
    expect(
      (captured['error']! as LibraryException).code,
      LibraryErrorCode.invalidFavorite,
    );
    // a was removed and re-added, so its rowid is newer than b and c.
    expect(captured['final'], <String>[b, c, a]);
  });

  test('favorites persist across close and reopen', () async {
    final env = await _FileLibrary.create();
    addTearDown(env.dispose);
    final ids = await env.seedTracks(<String>['a', 'b']);
    final a = ids['a']!;
    final b = ids['b']!;
    await env.store.setTrackFavorite(trackId: a, favorite: true);
    await env.store.setTrackFavorite(trackId: b, favorite: true);
    await env.reopen();
    expect(await env.store.listFavoriteTrackIds(), <String>[a, b]);
    await env.store.setTrackFavorite(trackId: a, favorite: false);
    await env.reopen();
    expect(await env.store.listFavoriteTrackIds(), <String>[b]);
    final raw = await env.rawQuery(
      'SELECT track_id, created_at FROM favorite_tracks',
    );
    expect(raw, hasLength(1));
    expect(raw.single['track_id'], b);
    expect(raw.single['created_at'], isA<String>());
  });

  test(
    'favorites are isolated from tracks, scans, manual order, playlists, and '
    'playback',
    () async {
      final env = await _FileLibrary.create();
      addTearDown(env.dispose);
      final ids = await env.seedTracks(<String>['a', 'b']);
      final a = ids['a']!;
      final b = ids['b']!;
      final playlist = await env.store.createPlaylist(
        requestId: 'favorite-isolation',
        name: 'Isolation',
        trackIds: <String>[a],
      );
      final playback = PlaybackStateRecord(
        queueTrackIds: <String>[a, b, 'unknown-track'],
        currentIndex: 1,
        positionMs: 4200,
        playMode: 'shuffle',
        volume: 0.25,
      );
      await env.store.savePlaybackState(playback);
      final revision = await env.store.saveManualOrder(
        orderedTrackIds: <String>[b, a],
        expectedOrderRevision: 0,
      );
      expect(revision, 1);

      final manualBefore = await env.store.loadManualOrder();
      final playlistsBefore = await env.store.listPlaylists();
      final playlistBefore = await env.store.getPlaylist(playlist.playlist.id);
      final tracksBefore = await env.rawQuery(
        'SELECT * FROM tracks ORDER BY id',
      );
      final scanRunsBefore = await env.rawQuery(
        'SELECT * FROM scan_runs ORDER BY id',
      );
      final stateBefore = await env.rawQuery(
        'SELECT * FROM library_state ORDER BY id',
      );
      final playlistRowsBefore = await env.rawQuery(
        'SELECT * FROM playlists ORDER BY id',
      );
      final itemRowsBefore = await env.rawQuery(
        'SELECT * FROM playlist_items ORDER BY playlist_id, position',
      );
      final playbackBefore = await env.rawQuery(
        'SELECT * FROM playback_state ORDER BY id',
      );

      await env.store.setTrackFavorite(trackId: a, favorite: true);
      await env.store.setTrackFavorite(trackId: b, favorite: true);
      await env.store.setTrackFavorite(trackId: a, favorite: false);
      await env.store.setTrackFavorite(trackId: a, favorite: true);
      expect(await env.store.listFavoriteTrackIds(), <String>[b, a]);

      // Favorite writes touched no other table or timestamp.
      expect(
        await env.rawQuery('SELECT * FROM tracks ORDER BY id'),
        tracksBefore,
      );
      expect(
        await env.rawQuery('SELECT * FROM scan_runs ORDER BY id'),
        scanRunsBefore,
      );
      expect(
        await env.rawQuery('SELECT * FROM library_state ORDER BY id'),
        stateBefore,
      );
      expect(
        await env.rawQuery('SELECT * FROM playlists ORDER BY id'),
        playlistRowsBefore,
      );
      expect(
        await env.rawQuery(
          'SELECT * FROM playlist_items ORDER BY playlist_id, position',
        ),
        itemRowsBefore,
      );
      expect(
        await env.rawQuery('SELECT * FROM playback_state ORDER BY id'),
        playbackBefore,
      );

      final manualAfter = await env.store.loadManualOrder();
      expect(manualAfter.orderRevision, 1);
      expect(manualAfter.tracks.map((track) => track.id).toList(), <String>[
        b,
        a,
      ]);
      expect(manualBefore.orderRevision, 1);
      expect(manualBefore.tracks.map((track) => track.id).toList(), <String>[
        b,
        a,
      ]);
      expect(await env.store.loadPlaybackState(), playback);
      expect(await env.store.listPlaylists(), playlistsBefore);
      expect(await env.store.getPlaylist(playlist.playlist.id), playlistBefore);
      expect(await env.store.getPlaylist(playlist.playlist.id), playlist);
    },
  );

  test('unfavorite cleans up stale favorites for unknown track IDs', () async {
    final env = await _FileLibrary.create();
    addTearDown(env.dispose);
    final ids = await env.seedTracks(<String>['a']);
    final a = ids['a']!;
    final insert =
        'INSERT INTO favorite_tracks (track_id, created_at) VALUES (?, ?)';
    await env.closeAndApplyRaw(<(String, List<Object?>)>[
      (insert, <Object?>['ghost-track', '2000-01-01T00:00:00.000Z']),
      (insert, <Object?>[a, '2000-01-01T00:00:01.000Z']),
    ]);
    expect(await env.store.getTrack('ghost-track'), isNull);
    expect(await env.store.listFavoriteTrackIds(), <String>['ghost-track', a]);
    final tracksBefore = await env.rawQuery('SELECT * FROM tracks ORDER BY id');

    // Unknown IDs stay repairable only by explicit unfavorite: favorite=true
    // rejects them and leaves the stale row in place.
    await expectLater(
      env.store.setTrackFavorite(trackId: 'ghost-track', favorite: true),
      throwsA(
        isA<LibraryException>().having(
          (error) => error.code,
          'code',
          LibraryErrorCode.invalidFavorite,
        ),
      ),
    );
    expect(await env.store.listFavoriteTrackIds(), <String>['ghost-track', a]);

    await env.store.setTrackFavorite(trackId: 'ghost-track', favorite: false);
    expect(await env.store.listFavoriteTrackIds(), <String>[a]);
    // Clearing an ID that never existed is also a successful no-op.
    await env.store.setTrackFavorite(trackId: 'never-existed', favorite: false);
    expect(await env.store.listFavoriteTrackIds(), <String>[a]);
    expect(
      await env.rawQuery('SELECT * FROM tracks ORDER BY id'),
      tracksBefore,
    );
  });

  test('playlistIdsContainingTrack reports membership across playlists without '
      'modifying data', () async {
    final q = await createQueryFixture(<String, AudioMetadata>{
      'a.mp3': meta('A'),
      'b.mp3': meta('B'),
      'c.mp3': meta('C'),
      'd.mp3': meta('D'),
    });
    final ids = _idsByPath(await q.store.loadManualOrder());
    final a = ids['a.mp3']!;
    final b = ids['b.mp3']!;
    final c = ids['c.mp3']!;
    final d = ids['d.mp3']!;
    final p1 = await q.store.createPlaylist(
      requestId: 'p1',
      name: 'P1',
      trackIds: <String>[a, b],
    );
    final p2 = await q.store.createPlaylist(
      requestId: 'p2',
      name: 'P2',
      trackIds: <String>[b, c],
    );
    final p3 = await q.store.createPlaylist(requestId: 'p3', name: 'Empty');
    final p4 = await q.store.createPlaylist(
      requestId: 'p4',
      name: 'Former',
      trackIds: <String>[a],
    );
    final p4After = await q.store.removePlaylistTracks(
      playlistId: p4.playlist.id,
      expectedVersion: 1,
      trackIds: <String>[a],
    );
    expect(p4After.playlist.version, 2);
    expect(p4After.items, isEmpty);

    final playlistsBefore = await q.store.listPlaylists();
    final p1Before = await q.store.getPlaylist(p1.playlist.id);
    final p2Before = await q.store.getPlaylist(p2.playlist.id);
    final p3Before = await q.store.getPlaylist(p3.playlist.id);
    final p4Before = await q.store.getPlaylist(p4.playlist.id);

    expect(await q.store.playlistIdsContainingTrack(b), <String>{
      p1.playlist.id,
      p2.playlist.id,
    });
    expect(await q.store.playlistIdsContainingTrack(a), <String>{
      p1.playlist.id,
    });
    expect(await q.store.playlistIdsContainingTrack(c), <String>{
      p2.playlist.id,
    });
    expect(await q.store.playlistIdsContainingTrack(d), isEmpty);
    expect(await q.store.playlistIdsContainingTrack('unknown-track'), isEmpty);
    expect(await q.store.playlistIdsContainingTrack(''), isEmpty);

    // The returned set is a fresh copy; mutating it does not affect the
    // store or subsequent queries.
    final copy = await q.store.playlistIdsContainingTrack(b);
    copy.add('fake-playlist');
    copy.remove(p1.playlist.id);
    expect(await q.store.playlistIdsContainingTrack(b), <String>{
      p1.playlist.id,
      p2.playlist.id,
    });

    // The queries changed nothing.
    expect(await q.store.listPlaylists(), playlistsBefore);
    expect(await q.store.getPlaylist(p1.playlist.id), p1Before);
    expect(await q.store.getPlaylist(p2.playlist.id), p2Before);
    expect(await q.store.getPlaylist(p3.playlist.id), p3Before);
    expect(await q.store.getPlaylist(p4.playlist.id), p4Before);
    expect(await q.store.listFavoriteTrackIds(), isEmpty);
  });

  test(
    'playlistIdsContainingTrack reflects removals, deletes, and queued writes',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('A'),
        'b.mp3': meta('B'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final a = ids['a.mp3']!;
      final b = ids['b.mp3']!;
      final p1 = await q.store.createPlaylist(
        requestId: 'p1',
        name: 'P1',
        trackIds: <String>[a, b],
      );
      final p2 = await q.store.createPlaylist(
        requestId: 'p2',
        name: 'P2',
        trackIds: <String>[b],
      );
      final p1Id = p1.playlist.id;
      final p2Id = p2.playlist.id;

      // Favorite state is independent of playlist membership.
      await q.store.setTrackFavorite(trackId: b, favorite: true);

      // Queued without awaiting: the read is serialized after the removal.
      final removeFuture = q.store.removePlaylistTracks(
        playlistId: p1Id,
        expectedVersion: 1,
        trackIds: <String>[b],
      );
      final readFuture = q.store.playlistIdsContainingTrack(b);
      final removed = await removeFuture;
      expect(removed.playlist.version, 2);
      expect(await readFuture, <String>{p2Id});
      expect(await q.store.listFavoriteTrackIds(), <String>[b]);

      // Deleting a playlist removes only its own memberships.
      await q.store.deletePlaylist(playlistId: p2Id, expectedVersion: 1);
      expect(await q.store.playlistIdsContainingTrack(b), isEmpty);
      expect(await q.store.listFavoriteTrackIds(), <String>[b]);
      expect(await q.store.playlistIdsContainingTrack(a), <String>{p1Id});

      // A queued query observes earlier queued writes.
      final createdFuture = q.store.createPlaylist(
        requestId: 'p3',
        name: 'P3',
        trackIds: <String>[b],
      );
      final queuedRead = q.store.playlistIdsContainingTrack(b);
      final created = await createdFuture;
      expect(await queuedRead, <String>{created.playlist.id});
    },
  );
}
