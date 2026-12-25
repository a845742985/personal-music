import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../support/sqlite_test_setup.dart';
import 'library_test_utils.dart';
import 'query_test_utils.dart';

Future<void> _expectError(Future<Object?> future, LibraryErrorCode code) async {
  await expectLater(
    future,
    throwsA(
      isA<LibraryException>().having((error) => error.code, 'code', code),
    ),
  );
}

Map<String, String> _idsByPath(ManualOrderSnapshot snapshot) {
  return <String, String>{
    for (final track in snapshot.tracks) track.relativePath: track.id,
  };
}

List<String> _itemIds(PlaylistDetail detail) {
  return detail.items.map((item) => item.trackId).toList(growable: false);
}

List<int> _positions(PlaylistDetail detail) {
  return detail.items.map((item) => item.position).toList(growable: false);
}

Map<String, Object?> _trackSignature(LibraryTrack track) {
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

Map<String, Object?> _scanSignature(ScanSummary run) {
  return <String, Object?>{
    'id': run.id,
    'rootId': run.rootId,
    'startedAt': run.startedAt,
    'finishedAt': run.finishedAt,
    'added': run.added,
    'updated': run.updated,
    'unchanged': run.unchanged,
    'missing': run.missing,
    'errors': run.errors,
    'errorText': run.errorText,
  };
}

Map<String, Object?> _albumSignature(AlbumSummary album) {
  return <String, Object?>{
    'album': album.album,
    'albumArtist': album.albumArtist,
    'trackCount': album.trackCount,
    'coverRelPath': album.coverRelPath,
    'coverMime': album.coverMime,
    'year': album.year,
  };
}

/// File-backed store helper for raw-SQL setup and close/reopen tests.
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
      'pc_core_playlist_test_',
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
    await store.listPlaylists();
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

  /// Executes [sql] on a raw connection. The store must be closed.
  Future<void> applyRaw(
    String sql, [
    List<Object?> parameters = const <Object?>[],
  ]) async {
    final db = sqlite3.open(databasePath);
    try {
      db.execute(sql, parameters);
    } finally {
      db.dispose();
    }
  }

  Future<void> applyRawAndReopen(
    String sql, [
    List<Object?> parameters = const <Object?>[],
  ]) async {
    await close();
    await applyRaw(sql, parameters);
    await reopen();
  }

  /// Writes and scans `a.mp3`-style files, returning IDs keyed by path.
  Future<Map<String, String>> seedTracks(List<String> names) async {
    final reader = FakeMetadataReader(
      rootDir,
      metadata: <String, AudioMetadata>{
        for (final name in names)
          '$name.mp3': meta('Track ${name.toUpperCase()}'),
      },
    );
    for (final name in names) {
      await File(p.join(rootDir.path, '$name.mp3')).writeAsBytes(
        testBytes(16 + name.length, seed: name.codeUnitAt(0)),
        flush: true,
      );
    }
    final roots = await store.listRoots();
    final root = roots.isEmpty
        ? await store.addRoot(rootDir.path)
        : roots.single;
    await store.rescanRoot(root.id, reader.call);
    final snapshot = await store.loadManualOrder();
    return <String, String>{
      for (final track in snapshot.tracks) track.relativePath: track.id,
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

  test('a new database has no playlists and unknown IDs return null', () async {
    final fixture = await createLibraryFixture();
    expect(await fixture.store.listPlaylists(), isEmpty);
    expect(await fixture.store.getPlaylist('unknown-playlist'), isNull);
    expect(await fixture.store.getPlaylist(''), isNull);
  });

  test(
    'createPlaylist trims fields, starts at version 1, and allows empty playlists',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('Track A'),
      });
      final created = await q.store.createPlaylist(
        requestId: '  request-empty-1  ',
        name: '  Road Trip  ',
        description: '  Songs for the road  ',
      );
      final playlist = created.playlist;
      expect(playlist.id, matches(uuidV4Pattern));
      expect(playlist.name, 'Road Trip');
      expect(playlist.description, 'Songs for the road');
      expect(playlist.version, 1);
      expect(playlist.trackCount, 0);
      expect(playlist.createdAt.isUtc, isTrue);
      expect(playlist.updatedAt, playlist.createdAt);
      expect(playlist.createdAt.millisecondsSinceEpoch % 1000, 0);
      expect(created.items, isEmpty);
      expect(await q.store.getPlaylist(playlist.id), created);
      expect(await q.store.listPlaylists(), <PlaylistSummary>[playlist]);

      // The description defaults to the empty string and whitespace-only
      // descriptions are stored trimmed.
      final plain = await q.store.createPlaylist(
        requestId: 'request-empty-2',
        name: 'Plain',
      );
      expect(plain.playlist.description, '');
      final blankDescription = await q.store.createPlaylist(
        requestId: 'request-empty-3',
        name: 'Blank',
        description: '   \t\n ',
      );
      expect(blankDescription.playlist.description, '');
    },
  );

  test(
    'createPlaylist validates trimmed name and description lengths',
    () async {
      final q = await createQueryFixture();
      final invalidNames = <String>[
        '',
        '   ',
        '\t\n',
        'a' * 61,
        '  ${'a' * 61}  ',
        '名' * 61,
        // 62 UTF-16 code units in Dart String.length (31 surrogate pairs).
        '😀' * 31,
      ];
      var request = 0;
      for (final name in invalidNames) {
        await _expectError(
          q.store.createPlaylist(
            requestId: 'invalid-name-${request++}',
            name: name,
            description: 'ok',
          ),
          LibraryErrorCode.invalidPlaylist,
        );
      }
      final tooLongDescription = 'd' * 301;
      await _expectError(
        q.store.createPlaylist(
          requestId: 'invalid-description-1',
          name: 'Valid',
          description: tooLongDescription,
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      await _expectError(
        q.store.createPlaylist(
          requestId: 'invalid-description-2',
          name: 'Valid',
          description: '  $tooLongDescription  ',
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      // Nothing invalid was persisted.
      expect(await q.store.listPlaylists(), isEmpty);

      // Boundaries are inclusive after trimming.
      final name60 = 'a' * 60;
      final description300 = 'd' * 300;
      final max = await q.store.createPlaylist(
        requestId: 'boundary-1',
        name: '  $name60  ',
        description: '  $description300  ',
      );
      expect(max.playlist.name, name60);
      expect(max.playlist.description, description300);
      final cjk = await q.store.createPlaylist(
        requestId: 'boundary-2',
        name: '名' * 60,
        description: '名' * 300,
      );
      expect(cjk.playlist.name, '名' * 60);
      expect(cjk.playlist.description.length, 300);
      final emoji = await q.store.createPlaylist(
        requestId: 'boundary-3',
        name: '😀' * 30,
      );
      expect(emoji.playlist.name, '😀' * 30);
      expect(emoji.playlist.name.length, 60);
      expect(await q.store.listPlaylists(), hasLength(3));
    },
  );

  test(
    'createPlaylist validates request IDs and known track IDs before writing',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('Track A'),
        'b.mp3': meta('Track B'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      for (final requestId in <String>['', '   ', '\t']) {
        await _expectError(
          q.store.createPlaylist(requestId: requestId, name: 'Valid'),
          LibraryErrorCode.invalidPlaylist,
        );
      }
      await _expectError(
        q.store.createPlaylist(
          requestId: 'request-1',
          name: 'Valid',
          trackIds: <String>[''],
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      await _expectError(
        q.store.createPlaylist(
          requestId: 'request-2',
          name: 'Valid',
          trackIds: <String>[ids['a.mp3']!, 'unknown-track'],
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      await _expectError(
        q.store.createPlaylist(
          requestId: 'request-3',
          name: 'Valid',
          trackIds: <String>['unknown-track'],
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      expect(await q.store.listPlaylists(), isEmpty);

      // Failed requests consumed nothing: reusing a request ID creates normally.
      final created = await q.store.createPlaylist(
        requestId: 'request-2',
        name: 'Valid',
        trackIds: <String>[ids['a.mp3']!, ids['a.mp3']!],
      );
      expect(_itemIds(created), <String>[ids['a.mp3']!]);
      expect(await q.store.listPlaylists(), hasLength(1));
    },
  );

  test(
    'createPlaylist deduplicates queue-style track IDs and preserves first-occurrence order',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('Track A'),
        'b.mp3': meta('Track B'),
        'c.mp3': meta('Track C'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final detail = await q.store.createPlaylist(
        requestId: 'queue-snapshot',
        name: 'From queue',
        trackIds: <String>[
          ids['b.mp3']!,
          ids['a.mp3']!,
          ids['b.mp3']!,
          ids['c.mp3']!,
          ids['a.mp3']!,
          ids['c.mp3']!,
        ],
      );
      expect(_itemIds(detail), <String>[
        ids['b.mp3']!,
        ids['a.mp3']!,
        ids['c.mp3']!,
      ]);
      expect(_positions(detail), <int>[0, 1, 2]);
      expect(detail.playlist.trackCount, 3);
      expect(detail.items.map((item) => item.track?.title).toList(), <String>[
        'Track B',
        'Track A',
        'Track C',
      ]);
      for (final item in detail.items) {
        expect(item.track, isNotNull);
        expect(item.track!.id, item.trackId);
        expect(item.track!.isMissing, isFalse);
      }
    },
  );

  test(
    'createPlaylist is idempotent by request ID and allows duplicate names',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('Track A'),
        'b.mp3': meta('Track B'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final first = await q.store.createPlaylist(
        requestId: 'create-once',
        name: 'Evening',
        description: 'first payload',
        trackIds: <String>[ids['a.mp3']!, ids['b.mp3']!],
      );

      // Same request ID (trimmed) returns the stored playlist unchanged even
      // though the payload differs, and no second playlist is created.
      final replay = await q.store.createPlaylist(
        requestId: '  create-once  ',
        name: 'Different name',
        description: 'different description',
        trackIds: <String>[ids['b.mp3']!],
      );
      expect(replay, first);
      expect((await q.store.listPlaylists()).single.id, first.playlist.id);
      expect(
        (await q.store.getPlaylist(first.playlist.id))!.playlist.version,
        1,
      );

      // Replay does not validate the new payload: the request was already applied.
      final replayWithInvalidPayload = await q.store.createPlaylist(
        requestId: 'create-once',
        name: '   ',
        description: 'x' * 301,
        trackIds: const <String>['unknown-track'],
      );
      expect(replayWithInvalidPayload, first);

      // After the playlist changes, replay returns its current detail without
      // bumping its version.
      final renamed = await q.store.updatePlaylistInfo(
        playlistId: first.playlist.id,
        expectedVersion: 1,
        name: 'Evening v2',
        description: 'changed',
      );
      final replayAfterChange = await q.store.createPlaylist(
        requestId: 'create-once',
        name: 'Yet another',
        trackIds: const <String>[],
      );
      expect(replayAfterChange, renamed);
      expect(replayAfterChange.playlist.version, 2);
      expect(replayAfterChange.playlist.name, 'Evening v2');
      expect((await q.store.listPlaylists()).single.version, 2);

      // Different request IDs may reuse a name and create distinct playlists.
      final duplicateA = await q.store.createPlaylist(
        requestId: 'duplicate-a',
        name: 'Evening v2',
      );
      final duplicateB = await q.store.createPlaylist(
        requestId: 'duplicate-b',
        name: 'Evening v2',
      );
      expect(duplicateA.playlist.id, isNot(first.playlist.id));
      expect(duplicateB.playlist.id, isNot(first.playlist.id));
      expect(duplicateA.playlist.id, isNot(duplicateB.playlist.id));
      expect(
        (await q.store.listPlaylists()).map((item) => item.name).toList(),
        <String>['Evening v2', 'Evening v2', 'Evening v2'],
      );

      // Deleting removes the request-ID mapping: reusing it creates a new one.
      await q.store.deletePlaylist(
        playlistId: first.playlist.id,
        expectedVersion: 2,
      );
      final recreated = await q.store.createPlaylist(
        requestId: 'create-once',
        name: 'Evening v2',
      );
      expect(recreated.playlist.id, isNot(first.playlist.id));
      expect(recreated.playlist.version, 1);
      expect(recreated.items, isEmpty);
      expect(
        (await q.store.listPlaylists()).map((item) => item.id).toSet(),
        <String>{
          duplicateA.playlist.id,
          duplicateB.playlist.id,
          recreated.playlist.id,
        },
      );

      // Concurrent creates with one request ID also produce a single playlist.
      final concurrent =
          await Future.wait<PlaylistDetail>(<Future<PlaylistDetail>>[
            q.store.createPlaylist(
              requestId: 'concurrent-1',
              name: 'Concurrent one',
            ),
            q.store.createPlaylist(
              requestId: 'concurrent-1',
              name: 'Concurrent two',
            ),
          ]);
      expect(concurrent[0].playlist.id, concurrent[1].playlist.id);
      expect(concurrent[1], concurrent[0]);
      expect(concurrent[0].playlist.name, 'Concurrent one');
      expect(concurrent[0].playlist.version, 1);
      expect(
        (await q.store.listPlaylists())
            .where((item) => item.name.startsWith('Concurrent'))
            .length,
        1,
      );
    },
  );

  test(
    'listPlaylists orders by creation time with an insertion tie-break and counts members',
    () async {
      final env = await _FileLibrary.create();
      addTearDown(env.dispose);
      final ids = await env.seedTracks(<String>['a', 'b', 'c']);
      final p1 = await env.store.createPlaylist(
        requestId: 'order-1',
        name: 'First',
        trackIds: <String>[ids['a.mp3']!],
      );
      final p2 = await env.store.createPlaylist(
        requestId: 'order-2',
        name: 'Second',
      );
      final p3 = await env.store.createPlaylist(
        requestId: 'order-3',
        name: 'Third',
        trackIds: <String>[ids['c.mp3']!, ids['b.mp3']!, ids['c.mp3']!],
      );
      var listed = await env.store.listPlaylists();
      expect(listed.map((item) => item.id).toList(), <String>[
        p1.playlist.id,
        p2.playlist.id,
        p3.playlist.id,
      ]);
      expect(listed.map((item) => item.trackCount).toList(), <int>[1, 0, 2]);

      // Force equal created_at values: insertion order (rowid) must decide.
      await env.close();
      await env.applyRaw('UPDATE playlists SET created_at = 5000');
      await env.reopen();
      listed = await env.store.listPlaylists();
      expect(listed.map((item) => item.id).toList(), <String>[
        p1.playlist.id,
        p2.playlist.id,
        p3.playlist.id,
      ]);
      expect(listed.map((item) => item.createdAt).toSet(), <DateTime>{
        DateTime.fromMillisecondsSinceEpoch(5000 * 1000, isUtc: true),
      });

      // created_at still takes priority over insertion order.
      await env.close();
      await env.applyRaw(
        'UPDATE playlists SET created_at = 6000 WHERE id = ?',
        <Object?>[p1.playlist.id],
      );
      await env.applyRaw(
        'UPDATE playlists SET created_at = 4000 WHERE id = ?',
        <Object?>[p2.playlist.id],
      );
      await env.applyRaw(
        'UPDATE playlists SET created_at = 5000 WHERE id = ?',
        <Object?>[p3.playlist.id],
      );
      await env.reopen();
      listed = await env.store.listPlaylists();
      expect(listed.map((item) => item.id).toList(), <String>[
        p2.playlist.id,
        p3.playlist.id,
        p1.playlist.id,
      ]);
      expect(listed.map((item) => item.trackCount).toList(), <int>[0, 2, 1]);
    },
  );

  test(
    'getPlaylist returns members in position order with joined track data',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('Track A', artist: 'Artist', album: 'Album'),
        'b.mp3': meta('Track B'),
        'c.mp3': meta('Track C'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final created = await q.store.createPlaylist(
        requestId: 'detail-1',
        name: 'Ordered',
        trackIds: <String>[ids['c.mp3']!, ids['a.mp3']!, ids['b.mp3']!],
      );
      final detail = await q.store.getPlaylist(created.playlist.id);
      expect(detail, isNotNull);
      expect(detail!.playlist, created.playlist);
      expect(_itemIds(detail), <String>[
        ids['c.mp3']!,
        ids['a.mp3']!,
        ids['b.mp3']!,
      ]);
      expect(_positions(detail), <int>[0, 1, 2]);
      for (final item in detail.items) {
        final track = await q.store.getTrack(item.trackId);
        expect(track, isNotNull);
        expect(_trackSignature(item.track!), _trackSignature(track!));
        expect(item.track!.id, item.trackId);
      }
      expect(detail.items[1].track!.title, 'Track A');
      expect(detail.items[1].track!.artist, 'Artist');
      expect(detail.items[1].track!.album, 'Album');
      // Members are exposed as an unmodifiable view.
      expect(
        () => detail.items.add(detail.items.first),
        throwsUnsupportedError,
      );
      expect(() => detail.items.clear(), throwsUnsupportedError);
      expect(detail.items, hasLength(3));
    },
  );

  test('missing-file tracks stay in playlists and are counted', () async {
    final q = await createQueryFixture(<String, AudioMetadata>{
      'a.mp3': meta('Track A'),
      'b.mp3': meta('Track B'),
      'c.mp3': meta('Track C'),
    });
    final ids = _idsByPath(await q.store.loadManualOrder());
    final created = await q.store.createPlaylist(
      requestId: 'missing-1',
      name: 'With missing',
      trackIds: <String>[ids['a.mp3']!, ids['b.mp3']!, ids['c.mp3']!],
    );
    expect(
      created.items.every(
        (item) => item.track != null && !item.track!.isMissing,
      ),
      isTrue,
    );
    await File(q.f.absolutePath('b.mp3')).delete();
    final scan = await q.rescan();
    expect(scan.missing, 1);

    final detail = (await q.store.getPlaylist(created.playlist.id))!;
    // A rescan is not a playlist mutation and does not bump the version.
    expect(detail.playlist.version, 1);
    expect(detail.playlist.trackCount, 3);
    expect(_itemIds(detail), <String>[
      ids['a.mp3']!,
      ids['b.mp3']!,
      ids['c.mp3']!,
    ]);
    final missingItem = detail.items[1];
    expect(missingItem.track, isNotNull);
    expect(missingItem.track!.id, ids['b.mp3']!);
    expect(missingItem.track!.isMissing, isTrue);
    expect(
      _trackSignature(missingItem.track!),
      _trackSignature((await q.store.getTrack(ids['b.mp3']!))!),
    );
    expect((await q.store.listPlaylists()).single.trackCount, 3);

    // Removing the missing track works normally and compacts positions.
    final removed = await q.store.removePlaylistTracks(
      playlistId: created.playlist.id,
      expectedVersion: 1,
      trackIds: <String>[ids['b.mp3']!],
    );
    expect(removed.playlist.version, 2);
    expect(removed.playlist.trackCount, 2);
    expect(_itemIds(removed), <String>[ids['a.mp3']!, ids['c.mp3']!]);
    expect(_positions(removed), <int>[0, 1]);
  });

  test(
    'a member whose library row is absent still counts and joins as a null track',
    () async {
      final env = await _FileLibrary.create();
      addTearDown(env.dispose);
      final ids = await env.seedTracks(<String>['a', 'b']);
      final created = await env.store.createPlaylist(
        requestId: 'orphan-1',
        name: 'Orphans',
        trackIds: <String>[ids['a.mp3']!, ids['b.mp3']!],
      );
      // The app has no delete-track API; remove the row with raw SQL to simulate
      // a stale member reference. There is no FK from playlist_items to tracks.
      await env.applyRawAndReopen('DELETE FROM tracks WHERE id = ?', <Object?>[
        ids['b.mp3']!,
      ]);
      expect(await env.store.getTrack(ids['b.mp3']!), isNull);
      final detail = (await env.store.getPlaylist(created.playlist.id))!;
      expect(detail.playlist.version, 1);
      expect(detail.playlist.trackCount, 2);
      expect(_itemIds(detail), <String>[ids['a.mp3']!, ids['b.mp3']!]);
      expect(_positions(detail), <int>[0, 1]);
      expect(detail.items[0].track, isNotNull);
      expect(detail.items[1].track, isNull);
      expect((await env.store.listPlaylists()).single.trackCount, 2);

      // Remove does not require the ID to exist in the library.
      final removed = await env.store.removePlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 1,
        trackIds: <String>[ids['b.mp3']!],
      );
      expect(removed.playlist.version, 2);
      expect(_itemIds(removed), <String>[ids['a.mp3']!]);
      expect(removed.playlist.trackCount, 1);
    },
  );

  test(
    'updatePlaylistInfo trims fields, bumps version, and leaves members and other playlists alone',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('A'),
        'b.mp3': meta('B'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final first = await q.store.createPlaylist(
        requestId: 'update-1',
        name: 'First',
        description: 'old',
        trackIds: <String>[ids['a.mp3']!],
      );
      final second = await q.store.createPlaylist(
        requestId: 'update-2',
        name: 'Second',
        description: 'other',
      );
      final updated = await q.store.updatePlaylistInfo(
        playlistId: first.playlist.id,
        expectedVersion: 1,
        name: '  First renamed  ',
        description: '  new description  ',
      );
      expect(updated.playlist.id, first.playlist.id);
      expect(updated.playlist.name, 'First renamed');
      expect(updated.playlist.description, 'new description');
      expect(updated.playlist.version, 2);
      expect(updated.playlist.createdAt, first.playlist.createdAt);
      expect(updated.playlist.updatedAt.isUtc, isTrue);
      expect(
        updated.playlist.updatedAt.isBefore(first.playlist.updatedAt),
        isFalse,
      );
      expect(updated.playlist.trackCount, 1);
      expect(updated.items, first.items);
      expect(await q.store.getPlaylist(first.playlist.id), updated);
      expect(
        (await q.store.getPlaylist(second.playlist.id))!.playlist,
        second.playlist,
      );
      expect(
        (await q.store.listPlaylists())
            .map((item) => (item.id, item.name, item.description, item.version))
            .toList(),
        <(String, String, String, int)>[
          (first.playlist.id, 'First renamed', 'new description', 2),
          (second.playlist.id, 'Second', 'other', 1),
        ],
      );

      // A second update uses the new version and bumps it again.
      final again = await q.store.updatePlaylistInfo(
        playlistId: first.playlist.id,
        expectedVersion: 2,
        name: 'Final',
        description: '',
      );
      expect(again.playlist.version, 3);
      expect(again.playlist.name, 'Final');
      expect(again.playlist.description, '');
      final unchanged = (await q.store.getPlaylist(second.playlist.id))!;
      expect(unchanged.playlist, second.playlist);
      expect(unchanged.items, isEmpty);
    },
  );

  test(
    'updatePlaylistInfo validates fields before playlist and version checks',
    () async {
      final q = await createQueryFixture();
      final created = await q.store.createPlaylist(
        requestId: 'update-validation',
        name: 'Original',
        description: 'keep',
      );
      final id = created.playlist.id;

      // Invalid fields win over a stale version and over a missing playlist.
      await _expectError(
        q.store.updatePlaylistInfo(
          playlistId: id,
          expectedVersion: 99,
          name: '   ',
          description: 'ok',
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      await _expectError(
        q.store.updatePlaylistInfo(
          playlistId: id,
          expectedVersion: 1,
          name: 'ok',
          description: 'd' * 301,
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      await _expectError(
        q.store.updatePlaylistInfo(
          playlistId: 'missing',
          expectedVersion: 99,
          name: '',
          description: 'ok',
        ),
        LibraryErrorCode.invalidPlaylist,
      );

      // With valid fields: a missing playlist is reported before the version.
      await _expectError(
        q.store.updatePlaylistInfo(
          playlistId: 'missing',
          expectedVersion: 1,
          name: 'Valid',
          description: 'ok',
        ),
        LibraryErrorCode.playlistNotFound,
      );
      await _expectError(
        q.store.updatePlaylistInfo(
          playlistId: id,
          expectedVersion: 2,
          name: 'Valid',
          description: 'ok',
        ),
        LibraryErrorCode.playlistConflict,
      );
      await _expectError(
        q.store.updatePlaylistInfo(
          playlistId: id,
          expectedVersion: 0,
          name: 'Valid',
          description: 'ok',
        ),
        LibraryErrorCode.playlistConflict,
      );
      // No failed call wrote anything.
      expect(await q.store.getPlaylist(id), created);
      expect((await q.store.listPlaylists()).single, created.playlist);

      final updated = await q.store.updatePlaylistInfo(
        playlistId: id,
        expectedVersion: 1,
        name: 'Valid',
        description: 'ok',
      );
      expect(updated.playlist.version, 2);
    },
  );

  test(
    'addPlaylistTracks appends in input order, skips duplicates, and bumps version only when needed',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('A'),
        'b.mp3': meta('B'),
        'c.mp3': meta('C'),
        'd.mp3': meta('D'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final created = await q.store.createPlaylist(
        requestId: 'add-1',
        name: 'Add',
        trackIds: <String>[ids['a.mp3']!],
      );
      final added = await q.store.addPlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 1,
        trackIds: <String>[
          ids['d.mp3']!,
          ids['b.mp3']!,
          ids['d.mp3']!,
          ids['a.mp3']!,
          ids['c.mp3']!,
          ids['b.mp3']!,
        ],
      );
      expect(added.playlist.version, 2);
      expect(added.playlist.createdAt, created.playlist.createdAt);
      expect(_itemIds(added), <String>[
        ids['a.mp3']!,
        ids['d.mp3']!,
        ids['b.mp3']!,
        ids['c.mp3']!,
      ]);
      expect(_positions(added), <int>[0, 1, 2, 3]);
      expect(added.playlist.trackCount, 4);

      // IDs already present are skipped; duplicates in the input collapse.
      final noop = await q.store.addPlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 2,
        trackIds: <String>[ids['c.mp3']!, ids['a.mp3']!, ids['c.mp3']!],
      );
      expect(noop, added);
      expect(noop.playlist.version, 2);
      // An empty input list is a valid no-op after the checks.
      final emptyNoop = await q.store.addPlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 2,
        trackIds: const <String>[],
      );
      expect(emptyNoop, added);
      // No-ops with a stale version still conflict.
      await _expectError(
        q.store.addPlaylistTracks(
          playlistId: created.playlist.id,
          expectedVersion: 1,
          trackIds: const <String>[],
        ),
        LibraryErrorCode.playlistConflict,
      );
      await _expectError(
        q.store.addPlaylistTracks(
          playlistId: created.playlist.id,
          expectedVersion: 1,
          trackIds: <String>[ids['a.mp3']!],
        ),
        LibraryErrorCode.playlistConflict,
      );
      expect(await q.store.getPlaylist(created.playlist.id), added);
    },
  );

  test(
    'addPlaylistTracks validates IDs and tracks before playlist and version checks',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('A'),
        'b.mp3': meta('B'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final created = await q.store.createPlaylist(
        requestId: 'add-validation',
        name: 'Original',
        trackIds: <String>[ids['a.mp3']!],
      );
      final id = created.playlist.id;
      // Invalid or unknown IDs win over a stale version or missing playlist.
      await _expectError(
        q.store.addPlaylistTracks(
          playlistId: id,
          expectedVersion: 99,
          trackIds: <String>[''],
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      await _expectError(
        q.store.addPlaylistTracks(
          playlistId: id,
          expectedVersion: 99,
          trackIds: <String>[ids['b.mp3']!, ''],
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      await _expectError(
        q.store.addPlaylistTracks(
          playlistId: id,
          expectedVersion: 99,
          trackIds: <String>[ids['b.mp3']!, 'unknown-track'],
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      await _expectError(
        q.store.addPlaylistTracks(
          playlistId: 'missing',
          expectedVersion: 1,
          trackIds: <String>['unknown-track'],
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      // With valid known IDs: missing playlist first, then the stale version.
      await _expectError(
        q.store.addPlaylistTracks(
          playlistId: 'missing',
          expectedVersion: 1,
          trackIds: <String>[ids['a.mp3']!],
        ),
        LibraryErrorCode.playlistNotFound,
      );
      await _expectError(
        q.store.addPlaylistTracks(
          playlistId: id,
          expectedVersion: 2,
          trackIds: <String>[ids['b.mp3']!],
        ),
        LibraryErrorCode.playlistConflict,
      );
      // Nothing invalid or partial was appended.
      expect(await q.store.getPlaylist(id), created);
      expect(await q.store.getPlaylist('missing'), isNull);
      final appended = await q.store.addPlaylistTracks(
        playlistId: id,
        expectedVersion: 1,
        trackIds: <String>[ids['b.mp3']!],
      );
      expect(_itemIds(appended), <String>[ids['a.mp3']!, ids['b.mp3']!]);
    },
  );

  test(
    'removePlaylistTracks removes present IDs, compacts positions, and skips no-ops',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('A'),
        'b.mp3': meta('B'),
        'c.mp3': meta('C'),
        'd.mp3': meta('D'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final created = await q.store.createPlaylist(
        requestId: 'remove-1',
        name: 'Remove',
        trackIds: <String>[
          ids['a.mp3']!,
          ids['b.mp3']!,
          ids['c.mp3']!,
          ids['d.mp3']!,
        ],
      );
      final removed = await q.store.removePlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 1,
        trackIds: <String>[
          ids['b.mp3']!,
          ids['d.mp3']!,
          ids['b.mp3']!,
          'not-in-library',
          'not-in-library',
        ],
      );
      expect(removed.playlist.version, 2);
      expect(_itemIds(removed), <String>[ids['a.mp3']!, ids['c.mp3']!]);
      expect(_positions(removed), <int>[0, 1]);
      expect(removed.playlist.trackCount, 2);
      expect(removed.playlist.createdAt, created.playlist.createdAt);

      // Removing the first member compacts the rest to position 0.
      final removedFirst = await q.store.removePlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 2,
        trackIds: <String>[ids['a.mp3']!],
      );
      expect(removedFirst.playlist.version, 3);
      expect(_itemIds(removedFirst), <String>[ids['c.mp3']!]);
      expect(_positions(removedFirst), <int>[0]);

      // IDs that are not present (including unknown library IDs) are no-ops.
      final noop = await q.store.removePlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 3,
        trackIds: <String>[ids['a.mp3']!, ids['b.mp3']!, 'not-in-library'],
      );
      expect(noop.playlist.version, 3);
      expect(_itemIds(noop), <String>[ids['c.mp3']!]);
      // An empty removal list is a valid no-op after the checks.
      final emptyNoop = await q.store.removePlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 3,
        trackIds: const <String>[],
      );
      expect(emptyNoop.playlist.version, 3);
      expect(_itemIds(emptyNoop), <String>[ids['c.mp3']!]);
      // No-ops with a stale version still conflict.
      await _expectError(
        q.store.removePlaylistTracks(
          playlistId: created.playlist.id,
          expectedVersion: 2,
          trackIds: const <String>[],
        ),
        LibraryErrorCode.playlistConflict,
      );
      await _expectError(
        q.store.removePlaylistTracks(
          playlistId: created.playlist.id,
          expectedVersion: 2,
          trackIds: <String>[ids['a.mp3']!],
        ),
        LibraryErrorCode.playlistConflict,
      );
      expect(await q.store.getPlaylist(created.playlist.id), noop);
    },
  );

  test(
    'removePlaylistTracks validates IDs before checks and requires playlist and version',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('A'),
        'b.mp3': meta('B'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final created = await q.store.createPlaylist(
        requestId: 'remove-validation',
        name: 'Keep',
        trackIds: <String>[ids['a.mp3']!, ids['b.mp3']!],
      );
      final id = created.playlist.id;
      await _expectError(
        q.store.removePlaylistTracks(
          playlistId: id,
          expectedVersion: 99,
          trackIds: <String>[''],
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      await _expectError(
        q.store.removePlaylistTracks(
          playlistId: id,
          expectedVersion: 99,
          trackIds: <String>[ids['a.mp3']!, ''],
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      await _expectError(
        q.store.removePlaylistTracks(
          playlistId: 'missing',
          expectedVersion: 1,
          trackIds: <String>[''],
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      await _expectError(
        q.store.removePlaylistTracks(
          playlistId: 'missing',
          expectedVersion: 1,
          trackIds: <String>[ids['a.mp3']!],
        ),
        LibraryErrorCode.playlistNotFound,
      );
      // Unknown library IDs are not validated, but the version still is.
      await _expectError(
        q.store.removePlaylistTracks(
          playlistId: id,
          expectedVersion: 2,
          trackIds: <String>[ids['a.mp3']!],
        ),
        LibraryErrorCode.playlistConflict,
      );
      await _expectError(
        q.store.removePlaylistTracks(
          playlistId: id,
          expectedVersion: 2,
          trackIds: const <String>['not-in-library'],
        ),
        LibraryErrorCode.playlistConflict,
      );
      expect(await q.store.getPlaylist(id), created);
      expect(await q.store.getPlaylist('missing'), isNull);
      // Unknown library IDs with the current version are a no-op.
      final noop = await q.store.removePlaylistTracks(
        playlistId: id,
        expectedVersion: 1,
        trackIds: const <String>['not-in-library'],
      );
      expect(noop, created);
    },
  );

  test(
    'restorePlaylistTrack inserts at a position, clamps to the end, and bumps version',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('A'),
        'b.mp3': meta('B'),
        'c.mp3': meta('C'),
        'd.mp3': meta('D'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final created = await q.store.createPlaylist(
        requestId: 'restore-1',
        name: 'Restore',
        trackIds: <String>[ids['a.mp3']!, ids['b.mp3']!, ids['c.mp3']!],
      );
      final withoutB = await q.store.removePlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 1,
        trackIds: <String>[ids['b.mp3']!],
      );
      expect(withoutB.playlist.version, 2);
      expect(_itemIds(withoutB), <String>[ids['a.mp3']!, ids['c.mp3']!]);

      // Restore in the middle at the original position (UI undo).
      final restored = await q.store.restorePlaylistTrack(
        playlistId: created.playlist.id,
        expectedVersion: 2,
        trackId: ids['b.mp3']!,
        position: 1,
      );
      expect(restored.playlist.version, 3);
      expect(_itemIds(restored), <String>[
        ids['a.mp3']!,
        ids['b.mp3']!,
        ids['c.mp3']!,
      ]);
      expect(_positions(restored), <int>[0, 1, 2]);
      expect(restored.items[1].track?.title, 'B');

      // Restore at the front.
      final withoutA = await q.store.removePlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 3,
        trackIds: <String>[ids['a.mp3']!],
      );
      expect(withoutA.playlist.version, 4);
      final front = await q.store.restorePlaylistTrack(
        playlistId: created.playlist.id,
        expectedVersion: 4,
        trackId: ids['a.mp3']!,
        position: 0,
      );
      expect(front.playlist.version, 5);
      expect(_itemIds(front), <String>[
        ids['a.mp3']!,
        ids['b.mp3']!,
        ids['c.mp3']!,
      ]);

      // Restoring at the current count appends at the end.
      final atEnd = await q.store.restorePlaylistTrack(
        playlistId: created.playlist.id,
        expectedVersion: 5,
        trackId: ids['d.mp3']!,
        position: 3,
      );
      expect(atEnd.playlist.version, 6);
      expect(_itemIds(atEnd), <String>[
        ids['a.mp3']!,
        ids['b.mp3']!,
        ids['c.mp3']!,
        ids['d.mp3']!,
      ]);

      // Positions beyond the current member count are clamped to the end.
      final withoutC = await q.store.removePlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 6,
        trackIds: <String>[ids['c.mp3']!],
      );
      expect(withoutC.playlist.version, 7);
      final clamped = await q.store.restorePlaylistTrack(
        playlistId: created.playlist.id,
        expectedVersion: 7,
        trackId: ids['c.mp3']!,
        position: 999,
      );
      expect(clamped.playlist.version, 8);
      expect(_itemIds(clamped), <String>[
        ids['a.mp3']!,
        ids['b.mp3']!,
        ids['d.mp3']!,
        ids['c.mp3']!,
      ]);
      expect(_positions(clamped), <int>[0, 1, 2, 3]);

      // A stale library ID can be restored (no FK to tracks): it keeps its
      // position and reads back with a null track.
      final ghost = await q.store.restorePlaylistTrack(
        playlistId: created.playlist.id,
        expectedVersion: 8,
        trackId: 'removed-library-track',
        position: 0,
      );
      expect(ghost.playlist.version, 9);
      expect(ghost.items.first.trackId, 'removed-library-track');
      expect(ghost.items.first.track, isNull);
      expect(ghost.playlist.trackCount, 5);
      expect(_positions(ghost), <int>[0, 1, 2, 3, 4]);
    },
  );

  test(
    'restorePlaylistTrack validates payload first and rejects duplicates and conflicts',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('A'),
        'b.mp3': meta('B'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final created = await q.store.createPlaylist(
        requestId: 'restore-validation',
        name: 'Original',
        trackIds: <String>[ids['a.mp3']!],
      );
      final id = created.playlist.id;
      // Payload validation wins over a stale version and a missing playlist.
      await _expectError(
        q.store.restorePlaylistTrack(
          playlistId: id,
          expectedVersion: 99,
          trackId: '',
          position: 0,
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      await _expectError(
        q.store.restorePlaylistTrack(
          playlistId: id,
          expectedVersion: 99,
          trackId: ids['b.mp3']!,
          position: -1,
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      await _expectError(
        q.store.restorePlaylistTrack(
          playlistId: 'missing',
          expectedVersion: 1,
          trackId: '',
          position: 0,
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      await _expectError(
        q.store.restorePlaylistTrack(
          playlistId: 'missing',
          expectedVersion: 1,
          trackId: ids['b.mp3']!,
          position: -5,
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      await _expectError(
        q.store.restorePlaylistTrack(
          playlistId: 'missing',
          expectedVersion: 1,
          trackId: ids['b.mp3']!,
          position: 0,
        ),
        LibraryErrorCode.playlistNotFound,
      );
      // The version is checked before the already-present rule.
      await _expectError(
        q.store.restorePlaylistTrack(
          playlistId: id,
          expectedVersion: 2,
          trackId: ids['a.mp3']!,
          position: 0,
        ),
        LibraryErrorCode.playlistConflict,
      );
      await _expectError(
        q.store.restorePlaylistTrack(
          playlistId: id,
          expectedVersion: 2,
          trackId: ids['b.mp3']!,
          position: 0,
        ),
        LibraryErrorCode.playlistConflict,
      );
      // A track already in the playlist is rejected without a write.
      await _expectError(
        q.store.restorePlaylistTrack(
          playlistId: id,
          expectedVersion: 1,
          trackId: ids['a.mp3']!,
          position: 0,
        ),
        LibraryErrorCode.invalidPlaylist,
      );
      expect(await q.store.getPlaylist(id), created);
      // Restoring another track still works after the rejected duplicate.
      final restored = await q.store.restorePlaylistTrack(
        playlistId: id,
        expectedVersion: 1,
        trackId: ids['b.mp3']!,
        position: 0,
      );
      expect(restored.playlist.version, 2);
      expect(_itemIds(restored), <String>[ids['b.mp3']!, ids['a.mp3']!]);
    },
  );

  test(
    'deletePlaylist removes only that playlist and its member rows',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('A'),
        'b.mp3': meta('B'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final doomed = await q.store.createPlaylist(
        requestId: 'delete-doomed',
        name: 'Doomed',
        trackIds: <String>[ids['a.mp3']!, ids['b.mp3']!],
      );
      final survivor = await q.store.createPlaylist(
        requestId: 'delete-survivor',
        name: 'Survivor',
        trackIds: <String>[ids['b.mp3']!],
      );
      final tracksBefore = (await q.store.listTracks())
          .map(_trackSignature)
          .toList(growable: false);

      // A stale version does not delete anything.
      await _expectError(
        q.store.deletePlaylist(
          playlistId: doomed.playlist.id,
          expectedVersion: 2,
        ),
        LibraryErrorCode.playlistConflict,
      );
      expect(await q.store.getPlaylist(doomed.playlist.id), doomed);

      await q.store.deletePlaylist(
        playlistId: doomed.playlist.id,
        expectedVersion: 1,
      );
      expect(await q.store.getPlaylist(doomed.playlist.id), isNull);
      await _expectError(
        q.store.deletePlaylist(
          playlistId: doomed.playlist.id,
          expectedVersion: 1,
        ),
        LibraryErrorCode.playlistNotFound,
      );
      await _expectError(
        q.store.deletePlaylist(playlistId: 'missing', expectedVersion: 1),
        LibraryErrorCode.playlistNotFound,
      );

      final listed = await q.store.listPlaylists();
      expect(listed.map((item) => item.id).toList(), <String>[
        survivor.playlist.id,
      ]);
      expect(listed.single.trackCount, 1);
      final surviving = (await q.store.getPlaylist(survivor.playlist.id))!;
      expect(surviving, survivor);
      expect(_itemIds(surviving), <String>[ids['b.mp3']!]);
      expect(
        (await q.store.listTracks())
            .map(_trackSignature)
            .toList(growable: false),
        tracksBefore,
      );
    },
  );

  test(
    'playlist mutations run in call order and reads observe preceding writes',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('A'),
        'b.mp3': meta('B'),
        'c.mp3': meta('C'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final created = await q.store.createPlaylist(
        requestId: 'serial-1',
        name: 'Serial',
        trackIds: <String>[ids['a.mp3']!],
      );
      final id = created.playlist.id;

      // Queue every mutation without awaiting so they are scheduled in call order.
      final addB = q.store.addPlaylistTracks(
        playlistId: id,
        expectedVersion: 1,
        trackIds: <String>[ids['b.mp3']!],
      );
      final addC = q.store.addPlaylistTracks(
        playlistId: id,
        expectedVersion: 2,
        trackIds: <String>[ids['c.mp3']!],
      );
      final rename = q.store.updatePlaylistInfo(
        playlistId: id,
        expectedVersion: 3,
        name: 'Serial v4',
        description: 'renamed',
      );
      final removeB = q.store.removePlaylistTracks(
        playlistId: id,
        expectedVersion: 4,
        trackIds: <String>[ids['b.mp3']!],
      );
      final restoreB = q.store.restorePlaylistTrack(
        playlistId: id,
        expectedVersion: 5,
        trackId: ids['b.mp3']!,
        position: 1,
      );
      final readBefore = q.store.getPlaylist(id);
      final listAfter = q.store.listPlaylists();
      final results = await Future.wait<PlaylistDetail>(
        <Future<PlaylistDetail>>[addB, addC, rename, removeB, restoreB],
      );
      expect(results.map((detail) => detail.playlist.version).toList(), <int>[
        2,
        3,
        4,
        5,
        6,
      ]);
      expect(results[2].playlist.name, 'Serial v4');
      expect(results[2].playlist.description, 'renamed');
      expect(results[4].playlist.name, 'Serial v4');
      expect(_itemIds(results[4]), <String>[
        ids['a.mp3']!,
        ids['b.mp3']!,
        ids['c.mp3']!,
      ]);
      expect(await readBefore, results[4]);
      final listed = await listAfter;
      expect(listed, hasLength(1));
      expect(listed.single.version, 6);
      expect(listed.single.trackCount, 3);
      // A stale-version call issued after the chain conflicts without writing.
      await _expectError(
        q.store.addPlaylistTracks(
          playlistId: id,
          expectedVersion: 2,
          trackIds: <String>[ids['c.mp3']!],
        ),
        LibraryErrorCode.playlistConflict,
      );
      expect((await q.store.getPlaylist(id))!.playlist.version, 6);
    },
  );

  test(
    'playlist operations leave tracks, manual order, order revision, and playback state untouched',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('Track A', artist: 'Artist', album: 'Album'),
        'b.mp3': meta('Track B', artist: 'Artist', album: 'Album'),
        'c.mp3': meta('Track C', artist: 'Other', album: 'Album 2'),
      });
      final initial = await q.store.loadManualOrder();
      final ids = _idsByPath(initial);
      expect(
        await q.store.saveManualOrder(
          orderedTrackIds: <String>[
            ids['c.mp3']!,
            ids['a.mp3']!,
            ids['b.mp3']!,
          ],
          expectedOrderRevision: 0,
        ),
        1,
      );
      final playback = PlaybackStateRecord(
        queueTrackIds: <String>[
          ids['b.mp3']!,
          'unknown-track-id',
          ids['b.mp3']!,
        ],
        currentIndex: 2,
        positionMs: 4321,
        playMode: 'shuffle',
        volume: 0.5,
      );
      await q.store.savePlaybackState(playback);

      final tracksBefore = (await q.store.listTracks())
          .map(_trackSignature)
          .toList(growable: false);
      final orderBefore = await q.store.loadManualOrder();
      final scansBefore = (await q.store.listScanRuns())
          .map(_scanSignature)
          .toList(growable: false);
      final albumsBefore = (await q.store.listAlbums())
          .map(_albumSignature)
          .toList(growable: false);
      final playbackBefore = await q.store.loadPlaybackState();
      final playlistsBefore = await q.store.listPlaylists();

      final created = await q.store.createPlaylist(
        requestId: 'isolation-1',
        name: 'Isolation',
        description: 'desc',
        trackIds: <String>[ids['a.mp3']!, ids['b.mp3']!, ids['c.mp3']!],
      );
      await q.store.updatePlaylistInfo(
        playlistId: created.playlist.id,
        expectedVersion: 1,
        name: 'Isolation 2',
        description: 'desc 2',
      );
      await q.store.addPlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 2,
        trackIds: <String>[ids['b.mp3']!],
      );
      await q.store.removePlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 2,
        trackIds: <String>[ids['b.mp3']!],
      );
      await q.store.restorePlaylistTrack(
        playlistId: created.playlist.id,
        expectedVersion: 3,
        trackId: ids['b.mp3']!,
        position: 1,
      );
      await q.store.deletePlaylist(
        playlistId: created.playlist.id,
        expectedVersion: 4,
      );

      expect(
        (await q.store.listTracks())
            .map(_trackSignature)
            .toList(growable: false),
        tracksBefore,
      );
      final orderAfter = await q.store.loadManualOrder();
      expect(orderAfter.orderRevision, 1);
      expect(
        orderAfter.tracks.map(_trackSignature).toList(growable: false),
        orderBefore.tracks.map(_trackSignature).toList(growable: false),
      );
      expect(
        (await q.store.listScanRuns())
            .map(_scanSignature)
            .toList(growable: false),
        scansBefore,
      );
      expect(
        (await q.store.listAlbums())
            .map(_albumSignature)
            .toList(growable: false),
        albumsBefore,
      );
      expect(await q.store.loadPlaybackState(), playbackBefore);
      expect(
        await q.store.loadPlaybackState().then((s) => s.queueTrackIds),
        playback.queueTrackIds,
      );
      expect(await q.store.listPlaylists(), playlistsBefore);
      final custom = await q.store.queryTracks(
        query: const TrackQuery(),
        limit: 200,
      );
      expect(
        custom.tracks.map((track) => track.relativePath).toList(),
        <String>['c.mp3', 'a.mp3', 'b.mp3'],
      );
    },
  );

  test(
    'playlists, members, and versions persist across close and reopen',
    () async {
      final env = await _FileLibrary.create();
      addTearDown(env.dispose);
      final ids = await env.seedTracks(<String>['a', 'b', 'c']);
      final created = await env.store.createPlaylist(
        requestId: 'persist-1',
        name: 'Persisted',
        description: 'across restart',
        trackIds: <String>[ids['a.mp3']!, ids['b.mp3']!],
      );
      await env.store.addPlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 1,
        trackIds: <String>[ids['c.mp3']!],
      );
      final updated = await env.store.updatePlaylistInfo(
        playlistId: created.playlist.id,
        expectedVersion: 2,
        name: 'Persisted v3',
        description: 'updated',
      );
      final second = await env.store.createPlaylist(
        requestId: 'persist-2',
        name: 'Second',
      );
      expect(second.playlist.version, 1);
      final before = await env.store.listPlaylists();

      await env.reopen();
      expect(await env.store.listPlaylists(), before);
      final detail = await env.store.getPlaylist(created.playlist.id);
      expect(detail, updated);
      expect(detail!.playlist.version, 3);
      expect(_itemIds(detail), <String>[
        ids['a.mp3']!,
        ids['b.mp3']!,
        ids['c.mp3']!,
      ]);
      // The request-ID mapping also survives reopen.
      final replay = await env.store.createPlaylist(
        requestId: 'persist-1',
        name: 'Other payload',
      );
      expect(replay.playlist.id, created.playlist.id);
      expect(replay.playlist.version, 3);

      // Deletions persist too, and the member rows are gone from the file.
      await env.store.deletePlaylist(
        playlistId: created.playlist.id,
        expectedVersion: 3,
      );
      await env.reopen();
      expect(await env.store.getPlaylist(created.playlist.id), isNull);
      expect(
        (await env.store.listPlaylists()).map((item) => item.id).toList(),
        <String>[second.playlist.id],
      );
      await env.close();
      final raw = sqlite3.open(env.databasePath);
      try {
        expect(
          raw
              .select('SELECT COUNT(*) AS count FROM playlist_items')
              .single['count'],
          0,
        );
        final rows = raw.select(
          'SELECT id, name, description, version, create_request_id FROM playlists',
        );
        expect(rows, hasLength(1));
        expect(rows.single['id'], second.playlist.id);
        expect(rows.single['name'], 'Second');
        expect(rows.single['description'], '');
        expect(rows.single['version'], 1);
        expect(rows.single['create_request_id'], 'persist-2');
      } finally {
        raw.dispose();
      }
    },
  );

  test('PlaylistSummary compares by value across every field', () {
    PlaylistSummary summary({
      String id = 'p1',
      String name = 'Name',
      String description = 'Desc',
      int version = 2,
      DateTime? createdAt,
      DateTime? updatedAt,
      int trackCount = 3,
    }) {
      return PlaylistSummary(
        id: id,
        name: name,
        description: description,
        version: version,
        createdAt: createdAt ?? DateTime.utc(2026, 1, 1),
        updatedAt: updatedAt ?? DateTime.utc(2026, 1, 2),
        trackCount: trackCount,
      );
    }

    final a = summary();
    expect(a, summary());
    expect(a.hashCode, summary().hashCode);
    expect(a.toString(), contains('Name'));
    expect(a.toString(), contains('p1'));
    final variants = <String, PlaylistSummary>{
      'id': summary(id: 'p2'),
      'name': summary(name: 'Other'),
      'description': summary(description: 'Other'),
      'version': summary(version: 3),
      'createdAt': summary(createdAt: DateTime.utc(2025, 12, 31)),
      'updatedAt': summary(updatedAt: DateTime.utc(2026, 1, 3)),
      'trackCount': summary(trackCount: 4),
    };
    for (final entry in variants.entries) {
      expect(a, isNot(entry.value), reason: entry.key);
    }
    expect(a, isNot('not a playlist'));
  });

  test(
    'playlist items and details compare by value and expose unmodifiable items',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('Track A', artist: 'Artist'),
        'b.mp3': meta('Track B'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final created = await q.store.createPlaylist(
        requestId: 'model-1',
        name: 'Model',
        trackIds: <String>[ids['a.mp3']!, ids['b.mp3']!],
      );
      final firstRead = (await q.store.getPlaylist(created.playlist.id))!;
      final secondRead = (await q.store.getPlaylist(created.playlist.id))!;
      // Separate reads build separate object graphs, but they compare equal.
      expect(identical(firstRead, secondRead), isFalse);
      expect(
        identical(firstRead.items[0].track, secondRead.items[0].track),
        isFalse,
      );
      expect(firstRead, secondRead);
      expect(firstRead.hashCode, secondRead.hashCode);
      expect(firstRead.items[0], secondRead.items[0]);
      expect(firstRead.items[0].hashCode, secondRead.items[0].hashCode);
      expect(firstRead.items[0], isNot(firstRead.items[1]));
      expect(
        firstRead,
        isNot(
          PlaylistDetail(
            playlist: firstRead.playlist,
            items: firstRead.items.reversed.take(1).toList(),
          ),
        ),
      );
      expect(
        firstRead,
        isNot(
          PlaylistDetail(
            playlist: PlaylistSummary(
              id: firstRead.playlist.id,
              name: 'Other name',
              description: firstRead.playlist.description,
              version: firstRead.playlist.version,
              createdAt: firstRead.playlist.createdAt,
              updatedAt: firstRead.playlist.updatedAt,
              trackCount: firstRead.playlist.trackCount,
            ),
            items: firstRead.items,
          ),
        ),
      );
      // Every read returns a fresh unmodifiable view.
      final exposed = firstRead.items;
      expect(() => exposed.add(firstRead.items.first), throwsUnsupportedError);
      expect(() => exposed.removeLast(), throwsUnsupportedError);
      expect(() => exposed.clear(), throwsUnsupportedError);
      expect(firstRead.items, hasLength(2));

      const plain = PlaylistItem(trackId: 't1', position: 0);
      expect(plain, const PlaylistItem(trackId: 't1', position: 0));
      expect(
        plain.hashCode,
        const PlaylistItem(trackId: 't1', position: 0).hashCode,
      );
      expect(plain.track, isNull);
      expect(plain.trackId, 't1');
      expect(plain.position, 0);
      expect(plain, isNot(const PlaylistItem(trackId: 't2', position: 0)));
      expect(plain, isNot(const PlaylistItem(trackId: 't1', position: 1)));
      expect(plain.toString(), contains('t1'));
      // A plain item and an item with the same ID/position plus a joined track
      // differ.
      expect(plain, isNot(firstRead.items[0]));
    },
  );

  test('playlist errors use fixed English messages without raw data', () async {
    final q = await createQueryFixture(<String, AudioMetadata>{
      'a.mp3': meta('A'),
    });
    final ids = _idsByPath(await q.store.loadManualOrder());
    final created = await q.store.createPlaylist(
      requestId: 'messages-1',
      name: 'Messages',
      trackIds: <String>[ids['a.mp3']!],
    );
    final errors = <(LibraryErrorCode, String)>[];
    Future<void> capture(Future<Object?> future) async {
      try {
        await future;
        fail('Expected a LibraryException');
      } on LibraryException catch (error) {
        errors.add((error.code, error.message));
      }
    }

    await capture(q.store.createPlaylist(requestId: '   ', name: 'Valid'));
    await capture(q.store.createPlaylist(requestId: 'messages-2', name: '  '));
    await capture(
      q.store.createPlaylist(
        requestId: 'messages-3',
        name: 'Valid',
        trackIds: const <String>['unknown-track-id-marker'],
      ),
    );
    await capture(
      q.store.addPlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 1,
        trackIds: const <String>['unknown-track-id-marker'],
      ),
    );
    await capture(
      q.store.updatePlaylistInfo(
        playlistId: created.playlist.id,
        expectedVersion: 99,
        name: 'Valid',
        description: '',
      ),
    );
    await capture(
      q.store.restorePlaylistTrack(
        playlistId: created.playlist.id,
        expectedVersion: 1,
        trackId: ids['a.mp3']!,
        position: 0,
      ),
    );
    expect(errors.map((entry) => entry.$1).toList(), <LibraryErrorCode>[
      LibraryErrorCode.invalidPlaylist,
      LibraryErrorCode.invalidPlaylist,
      LibraryErrorCode.invalidPlaylist,
      LibraryErrorCode.invalidPlaylist,
      LibraryErrorCode.playlistConflict,
      LibraryErrorCode.invalidPlaylist,
    ]);
    for (final (code, message) in errors) {
      expect(message, isNotEmpty, reason: code.name);
      expect(message.trim(), message, reason: code.name);
      expect(message, isNot(contains('unknown-track-id-marker')));
      expect(message, isNot(contains('SQLITE')));
      expect(message, isNot(contains('Exception')));
      expect(message, isNot(contains('messages-')));
      expect(message, isNot(contains(created.playlist.id)));
      expect(message, isNot(contains(ids['a.mp3']!)));
    }
    // Fixed lookup and duplicate messages.
    await expectLater(
      q.store.updatePlaylistInfo(
        playlistId: 'missing-playlist-marker',
        expectedVersion: 1,
        name: 'Valid',
        description: '',
      ),
      throwsA(
        isA<LibraryException>()
            .having(
              (error) => error.code,
              'code',
              LibraryErrorCode.playlistNotFound,
            )
            .having((error) => error.message, 'message', 'Playlist not found.'),
      ),
    );
    await expectLater(
      q.store.restorePlaylistTrack(
        playlistId: created.playlist.id,
        expectedVersion: 1,
        trackId: ids['a.mp3']!,
        position: 0,
      ),
      throwsA(
        isA<LibraryException>()
            .having(
              (error) => error.code,
              'code',
              LibraryErrorCode.invalidPlaylist,
            )
            .having(
              (error) => error.message,
              'message',
              'Track is already in the playlist.',
            ),
      ),
    );
    await expectLater(
      q.store.deletePlaylist(
        playlistId: created.playlist.id,
        expectedVersion: 99,
      ),
      throwsA(
        isA<LibraryException>()
            .having(
              (error) => error.code,
              'code',
              LibraryErrorCode.playlistConflict,
            )
            .having(
              (error) => error.message,
              'message',
              'Playlist version is stale.',
            ),
      ),
    );
    expect(
      errors.map((entry) => entry.$2).toSet(),
      isNot(contains('Playlist not found.')),
    );
  });

  test(
    'an empty playlist accepts tracks, can be emptied, and counts versions per mutation',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'a.mp3': meta('A'),
        'b.mp3': meta('B'),
      });
      final ids = _idsByPath(await q.store.loadManualOrder());
      final created = await q.store.createPlaylist(
        requestId: 'lifecycle-1',
        name: 'Empty start',
      );
      expect(created.playlist.version, 1);
      expect(created.items, isEmpty);
      expect(created.playlist.trackCount, 0);

      // Add to an empty playlist: positions start at 0 and the version bumps once.
      final added = await q.store.addPlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 1,
        trackIds: <String>[ids['b.mp3']!, ids['a.mp3']!, ids['b.mp3']!],
      );
      expect(added.playlist.version, 2);
      expect(_itemIds(added), <String>[ids['b.mp3']!, ids['a.mp3']!]);
      expect(_positions(added), <int>[0, 1]);
      expect(added.playlist.trackCount, 2);

      // Remove every member with one call: one version bump, empty but valid.
      final emptied = await q.store.removePlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 2,
        trackIds: <String>[ids['a.mp3']!, ids['b.mp3']!, ids['a.mp3']!],
      );
      expect(emptied.playlist.version, 3);
      expect(emptied.items, isEmpty);
      expect(emptied.playlist.trackCount, 0);
      expect((await q.store.listPlaylists()).single.trackCount, 0);

      // Re-adding tracks after emptying works: they are no longer members.
      final readded = await q.store.addPlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 3,
        trackIds: <String>[ids['a.mp3']!],
      );
      expect(readded.playlist.version, 4);
      expect(_itemIds(readded), <String>[ids['a.mp3']!]);

      // Restore into an empty playlist after removing the last member.
      final emptiedAgain = await q.store.removePlaylistTracks(
        playlistId: created.playlist.id,
        expectedVersion: 4,
        trackIds: <String>[ids['a.mp3']!],
      );
      expect(emptiedAgain.playlist.version, 5);
      expect(emptiedAgain.items, isEmpty);
      final restored = await q.store.restorePlaylistTrack(
        playlistId: created.playlist.id,
        expectedVersion: 5,
        trackId: ids['b.mp3']!,
        position: 0,
      );
      expect(restored.playlist.version, 6);
      expect(_itemIds(restored), <String>[ids['b.mp3']!]);
      expect(_positions(restored), <int>[0]);
      expect(restored.items.single.track?.title, 'B');
    },
  );
}
