import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import 'library_test_utils.dart';
import 'query_test_utils.dart';

Future<QueryFixture> _seedOrderFixture([int count = 5]) async {
  final names = 'abcde'.substring(0, count).split('');
  return createQueryFixture(<String, AudioMetadata>{
    for (final name in names) '$name.mp3': meta('Track ${name.toUpperCase()}'),
  });
}

Map<String, String> _idsByPath(ManualOrderSnapshot snapshot) {
  return <String, String>{
    for (final track in snapshot.tracks) track.relativePath: track.id,
  };
}

List<String> _paths(ManualOrderSnapshot snapshot) {
  return snapshot.tracks
      .map((track) => track.relativePath)
      .toList(growable: false);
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

Future<void> _expectCode(Future<Object?> future, LibraryErrorCode code) async {
  await expectLater(
    future,
    throwsA(
      isA<LibraryException>().having((error) => error.code, 'code', code),
    ),
  );
}

void main() {
  test('loadManualOrder returns all tracks including missing rows', () async {
    final q = await _seedOrderFixture();
    await File(q.f.absolutePath('c.mp3')).delete();
    await q.rescan();
    final snapshot = await q.store.loadManualOrder();
    expect(snapshot.orderRevision, 0);
    expect(_paths(snapshot), <String>[
      'a.mp3',
      'b.mp3',
      'c.mp3',
      'd.mp3',
      'e.mp3',
    ]);
    expect(
      snapshot.tracks
          .firstWhere((track) => track.relativePath == 'c.mp3')
          .isMissing,
      isTrue,
    );

    final customAsc = await q.store.queryTracks(
      query: const TrackQuery(),
      limit: 200,
    );
    expect(
      customAsc.tracks.map((track) => track.id),
      snapshot.tracks.map((track) => track.id),
    );
    final customDesc = await q.store.queryTracks(
      query: const TrackQuery(
        sort: TrackSort(
          field: TrackSortField.custom,
          direction: SortDirection.desc,
        ),
      ),
      limit: 200,
    );
    expect(
      customDesc.tracks.map((track) => track.id),
      snapshot.tracks.map((track) => track.id),
    );
  });

  test(
    'saveManualOrder persists order and revision without changing track data',
    () async {
      final q = await _seedOrderFixture();
      final before = await q.store.loadManualOrder();
      expect(before.orderRevision, 0);
      final ids = _idsByPath(before);
      final beforeById = <String, Map<String, Object?>>{
        for (final track in before.tracks) track.id: _trackSignature(track),
      };

      final newRevision = await q.store.saveManualOrder(
        orderedTrackIds: <String>[
          ids['e.mp3']!,
          ids['b.mp3']!,
          ids['d.mp3']!,
          ids['a.mp3']!,
          ids['c.mp3']!,
        ],
        expectedOrderRevision: 0,
      );
      expect(newRevision, 1);

      final after = await q.store.loadManualOrder();
      expect(after.orderRevision, 1);
      expect(_paths(after), <String>[
        'e.mp3',
        'b.mp3',
        'd.mp3',
        'a.mp3',
        'c.mp3',
      ]);
      for (final track in after.tracks) {
        expect(_trackSignature(track), beforeById[track.id]);
      }
      final custom = await q.store.queryTracks(
        query: const TrackQuery(),
        limit: 200,
      );
      expect(custom.tracks.map((track) => track.relativePath), <String>[
        'e.mp3',
        'b.mp3',
        'd.mp3',
        'a.mp3',
        'c.mp3',
      ]);
    },
  );

  test(
    'a partial manual order appends omitted tracks in existing order',
    () async {
      final q = await _seedOrderFixture();
      final before = await q.store.loadManualOrder();
      final ids = _idsByPath(before);
      final revision = await q.store.saveManualOrder(
        orderedTrackIds: <String>[ids['c.mp3']!, ids['a.mp3']!],
        expectedOrderRevision: 0,
      );
      expect(revision, 1);
      final after = await q.store.loadManualOrder();
      expect(after.orderRevision, 1);
      expect(_paths(after), <String>[
        'c.mp3',
        'a.mp3',
        'b.mp3',
        'd.mp3',
        'e.mp3',
      ]);
      expect(after.tracks, hasLength(5));
    },
  );

  test(
    'an empty manual order keeps existing tracks and increments revision',
    () async {
      final q = await _seedOrderFixture();
      final initial = await q.store.loadManualOrder();
      final ids = _idsByPath(initial);
      expect(
        await q.store.saveManualOrder(
          orderedTrackIds: <String>[
            ids['e.mp3']!,
            ids['d.mp3']!,
            ids['c.mp3']!,
            ids['b.mp3']!,
            ids['a.mp3']!,
          ],
          expectedOrderRevision: 0,
        ),
        1,
      );
      expect(
        await q.store.saveManualOrder(
          orderedTrackIds: const <String>[],
          expectedOrderRevision: 1,
        ),
        2,
      );
      final after = await q.store.loadManualOrder();
      expect(after.orderRevision, 2);
      expect(_paths(after), <String>[
        'e.mp3',
        'd.mp3',
        'c.mp3',
        'b.mp3',
        'a.mp3',
      ]);
    },
  );

  test(
    'a scan queued before save appends new tracks and keeps the revision',
    () async {
      final q = await _seedOrderFixture(4);
      final before = await q.store.loadManualOrder();
      final ids = _idsByPath(before);
      final reorderedOld = <String>[
        ids['d.mp3']!,
        ids['b.mp3']!,
        ids['a.mp3']!,
        ids['c.mp3']!,
      ];
      await q.addFile('e.mp3', meta('Track E'));

      final scanFuture = q.rescan();
      final saveFuture = q.store.saveManualOrder(
        orderedTrackIds: reorderedOld,
        expectedOrderRevision: 0,
      );
      final scan = await scanFuture;
      final revision = await saveFuture;
      expect(scan.added, 1);
      expect(scan.updated, 0);
      expect(revision, 1);

      final after = await q.store.loadManualOrder();
      expect(after.orderRevision, 1);
      expect(_paths(after), <String>[
        'd.mp3',
        'b.mp3',
        'a.mp3',
        'c.mp3',
        'e.mp3',
      ]);
      expect(after.tracks.last.relativePath, 'e.mp3');

      await q.rescan();
      final afterSecondScan = await q.store.loadManualOrder();
      expect(afterSecondScan.orderRevision, 1);
      expect(_paths(afterSecondScan), _paths(after));
    },
  );

  test(
    'a stale revision conflicts without changing the saved order and retries',
    () async {
      final q = await _seedOrderFixture(3);
      final initial = await q.store.loadManualOrder();
      final ids = _idsByPath(initial);
      expect(
        await q.store.saveManualOrder(
          orderedTrackIds: <String>[
            ids['c.mp3']!,
            ids['b.mp3']!,
            ids['a.mp3']!,
          ],
          expectedOrderRevision: 0,
        ),
        1,
      );
      await _expectCode(
        q.store.saveManualOrder(
          orderedTrackIds: <String>[
            ids['a.mp3']!,
            ids['b.mp3']!,
            ids['c.mp3']!,
          ],
          expectedOrderRevision: 0,
        ),
        LibraryErrorCode.orderConflict,
      );
      final conflicted = await q.store.loadManualOrder();
      expect(conflicted.orderRevision, 1);
      expect(_paths(conflicted), <String>['c.mp3', 'b.mp3', 'a.mp3']);

      final retried = await q.store.saveManualOrder(
        orderedTrackIds: <String>[ids['a.mp3']!, ids['c.mp3']!, ids['b.mp3']!],
        expectedOrderRevision: 1,
      );
      expect(retried, 2);
      final after = await q.store.loadManualOrder();
      expect(after.orderRevision, 2);
      expect(_paths(after), <String>['a.mp3', 'c.mp3', 'b.mp3']);
    },
  );

  test('duplicate or unknown IDs are rejected atomically', () async {
    final q = await _seedOrderFixture(3);
    final initial = await q.store.loadManualOrder();
    final ids = _idsByPath(initial);

    await _expectCode(
      q.store.saveManualOrder(
        orderedTrackIds: <String>[ids['a.mp3']!, ids['b.mp3']!, ids['a.mp3']!],
        expectedOrderRevision: 0,
      ),
      LibraryErrorCode.invalidOrder,
    );
    await _expectCode(
      q.store.saveManualOrder(
        orderedTrackIds: <String>[
          ids['a.mp3']!,
          'unknown-track-id',
          ids['c.mp3']!,
        ],
        expectedOrderRevision: 0,
      ),
      LibraryErrorCode.invalidOrder,
    );

    final unchanged = await q.store.loadManualOrder();
    expect(unchanged.orderRevision, 0);
    expect(_paths(unchanged), <String>['a.mp3', 'b.mp3', 'c.mp3']);
    final custom = await q.store.queryTracks(
      query: const TrackQuery(),
      limit: 200,
    );
    expect(custom.tracks.map((track) => track.relativePath), <String>[
      'a.mp3',
      'b.mp3',
      'c.mp3',
    ]);

    expect(
      await q.store.saveManualOrder(
        orderedTrackIds: <String>[ids['c.mp3']!, ids['b.mp3']!, ids['a.mp3']!],
        expectedOrderRevision: 0,
      ),
      1,
    );
  });

  test('saved order and revision persist across close and reopen', () async {
    final tempDir = Directory.systemTemp.createTempSync(
      'pc_core_order_reopen_',
    );
    addTearDown(() async {
      try {
        await tempDir.delete(recursive: true);
      } on FileSystemException {
        // Best-effort cleanup.
      }
    });
    final rootDir = Directory(p.join(tempDir.path, 'music'))
      ..createSync(recursive: true);
    final coverDir = p.join(tempDir.path, 'covers');
    final databasePath = p.join(tempDir.path, 'library.sqlite');
    final reader = FakeMetadataReader(
      rootDir,
      metadata: <String, AudioMetadata>{
        'a.mp3': meta('Track A'),
        'b.mp3': meta('Track B'),
        'c.mp3': meta('Track C'),
      },
    );
    for (final name in <String>['a.mp3', 'b.mp3', 'c.mp3']) {
      await File(p.join(rootDir.path, name)).writeAsBytes(
        testBytes(20 + name.length, seed: name.codeUnitAt(0)),
        flush: true,
      );
    }

    final firstStore = await LibraryStore.open(
      databasePath: databasePath,
      coverCacheDir: coverDir,
    );
    try {
      final root = await firstStore.addRoot(rootDir.path);
      final scan = await firstStore.rescanRoot(root.id, reader.call);
      expect(scan.added, 3);
      final snapshot = await firstStore.loadManualOrder();
      final ids = _idsByPath(snapshot);
      expect(
        await firstStore.saveManualOrder(
          orderedTrackIds: <String>[
            ids['c.mp3']!,
            ids['a.mp3']!,
            ids['b.mp3']!,
          ],
          expectedOrderRevision: 0,
        ),
        1,
      );
    } finally {
      await firstStore.close();
    }

    final secondStore = await LibraryStore.open(
      databasePath: databasePath,
      coverCacheDir: coverDir,
    );
    try {
      final snapshot = await secondStore.loadManualOrder();
      expect(snapshot.orderRevision, 1);
      expect(_paths(snapshot), <String>['c.mp3', 'a.mp3', 'b.mp3']);
      final custom = await secondStore.queryTracks(
        query: const TrackQuery(),
        limit: 200,
      );
      expect(custom.tracks.map((track) => track.relativePath), <String>[
        'c.mp3',
        'a.mp3',
        'b.mp3',
      ]);
    } finally {
      await secondStore.close();
    }
  });
}
