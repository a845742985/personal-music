import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import '../library/library_test_utils.dart';
import '../support/sqlite_test_setup.dart';

const String _sha1 =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const String _sha2 =
    'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const String _sha3 =
    'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc';

Uint8List _bytes(List<int> values) => Uint8List.fromList(values);

final Uint8List _coverA = _bytes(<int>[1, 2, 3, 4, 5, 6, 7, 8]);
final Uint8List _coverB = _bytes(<int>[8, 7, 6, 5, 4, 3, 2, 1]);

Future<String> _coverSha(Uint8List bytes) async =>
    sha256.convert(bytes).toString();

Matcher _uploadError(UploadErrorCode code) =>
    isA<UploadException>().having((error) => error.code, 'code', code);

Matcher _libraryError(LibraryErrorCode code) =>
    isA<LibraryException>().having((error) => error.code, 'code', code);

Future<IngestUploadedFileResult> _ingest(
  LibraryStore store, {
  required String rootId,
  required String relativePath,
  AudioMetadata metadata = const AudioMetadata(),
  String sha256 = _sha1,
  int fileSize = 10,
  int fileMtimeNs = 1,
  FileIdentity? identity,
  String? uploadTaskId,
  DateTime? now,
}) {
  return store.ingestUploadedFile(
    rootId: rootId,
    relativePath: relativePath,
    metadata: metadata,
    contentSha256: sha256,
    fileSize: fileSize,
    fileMtimeNs: fileMtimeNs,
    identity: identity,
    uploadTaskId: uploadTaskId,
    now: now,
  );
}

class _Fixture {
  _Fixture(this.f, this.root);

  final LibraryFixture f;
  final LibraryRoot root;

  LibraryStore get store => f.store;
}

Future<_Fixture> _setup() async {
  final f = await createLibraryFixture();
  final root = await f.addRoot();
  return _Fixture(f, root);
}

void main() {
  configureSqliteForTests();

  test(
    'ingestUploadedFile inserts a new track with v7 fields, cover and side-effect isolation',
    () async {
      final envFixture = await _setup();
      final root = envFixture.root;
      final store = envFixture.store;
      final playlist = await store.createPlaylist(
        requestId: 'ingest-playlist-req',
        name: 'Keep me',
      );
      final playbackBefore = await store.loadPlaybackState();
      final metadata = AudioMetadata(
        title: '  夜曲  ',
        artist: '周杰伦',
        album: '十一月的萧邦',
        albumArtist: '周杰伦',
        genre: 'Pop',
        year: 2005,
        trackNumber: 1,
        discNumber: 2,
        durationMs: 123456,
        sampleRate: 44100,
        channels: 2,
        bitDepth: 16,
        coverBytes: _coverA,
        coverMime: 'image/jpeg',
      );
      final coverDigest = await _coverSha(_coverA);
      final now = DateTime.utc(2027, 8, 1, 12, 0, 0, 750);
      final result = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Albums/夜曲.flac',
        metadata: metadata,
        sha256: _sha1.toUpperCase(),
        fileSize: 10,
        fileMtimeNs: 123456789000,
        identity: const FileIdentity(
          volumeSerialHex: '0123456789ABCDEF',
          fileIdHex: '0123456789ABCDEF0123456789ABCDEF',
        ),
        now: now,
      );
      expect(result.inserted, isTrue);
      expect(result.metadataChanged, isTrue);
      expect(result.metadataVersion, 1);
      final track = result.track;
      expect(track.id, matches(uuidV4Pattern));
      expect(track.rootId, root.id);
      expect(track.relativePath, 'Albums/夜曲.flac');
      expect(track.fileName, '夜曲.flac');
      expect(track.fileSize, 10);
      expect(track.fileMtimeNs, 123456789000);
      expect(track.title, '夜曲');
      expect(track.artist, '周杰伦');
      expect(track.album, '十一月的萧邦');
      expect(track.albumArtist, '周杰伦');
      expect(track.genre, 'Pop');
      expect(track.year, 2005);
      expect(track.trackNumber, 1);
      expect(track.discNumber, 2);
      expect(track.durationMs, 123456);
      expect(track.sampleRate, 44100);
      expect(track.channels, 2);
      expect(track.bitDepth, 16);
      expect(track.coverSha256, coverDigest);
      expect(track.coverMime, 'image/jpeg');
      expect(track.coverRelPath, '$coverDigest.jpg');
      expect(track.isMissing, isFalse);
      expect(track.missingAt, isNull);
      expect(track.addedAt, DateTime.utc(2027, 8, 1, 12));
      expect(track.updatedAt, DateTime.utc(2027, 8, 1, 12));
      expect(track.lastSeenAt, DateTime.utc(2027, 8, 1, 12));

      final coverPath = store.coverFilePath(track);
      expect(coverPath, isNotNull);
      expect(File(coverPath!).existsSync(), isTrue);
      final fileState = await store.getTrackFileState(track.id);
      expect(fileState, isNotNull);
      expect(fileState!.track.id, track.id);
      expect(fileState.contentSha256, _sha1);
      expect(fileState.metadataVersion, 1);
      expect(fileState.volumeSerialHex, '0123456789abcdef');
      expect(fileState.fileIdHex, '0123456789abcdef0123456789abcdef');
      expect(await store.getTrackFileState('missing-track'), isNull);

      final manual = await store.loadManualOrder();
      expect(manual.orderRevision, 0);
      expect(manual.tracks.map((t) => t.id), <String>[track.id]);
      expect(await store.countTracks(search: '夜曲'), 1);
      expect(await store.countTracks(search: '周杰伦'), 1);
      // Genre is not part of the stored search haystack.
      expect(await store.countTracks(search: 'POP'), 0);
      expect(await store.countTracks(search: '十一月的萧邦'), 1);
      expect(
        (await store.queryTracks(query: const TrackQuery(search: '蕭邦'))).total,
        0,
      );
      // Playlist, playback, favorites, recent plays and order are untouched.
      expect(await store.getPlaylist(playlist.playlist.id), playlist);
      expect(await store.loadPlaybackState(), playbackBefore);
      expect(await store.listFavoriteTrackIds(), isEmpty);
      expect(await store.listRecentTrackIds(), isEmpty);
      expect((await store.loadManualOrder()).orderRevision, 0);

      // A second ingest of the same bytes at the same path is a no-op for the
      // metadata version and reuses the UUID.
      final repeat = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Albums/夜曲.flac',
        metadata: metadata,
        sha256: _sha1,
        fileSize: 10,
        fileMtimeNs: 123456789000,
        now: DateTime.utc(2027, 8, 2),
      );
      expect(repeat.inserted, isFalse);
      expect(repeat.metadataChanged, isFalse);
      expect(repeat.metadataVersion, 1);
      expect(repeat.track.id, track.id);
      expect(repeat.track.addedAt, track.addedAt);
      expect(repeat.track.updatedAt, DateTime.utc(2027, 8, 2));
      expect(await store.listTracks(), hasLength(1));
      expect(await store.loadPlaybackState(), playbackBefore);
      expect(await store.getPlaylist(playlist.playlist.id), playlist);
    },
  );

  test(
    'ingestUploadedFile uses the file stem when the title is blank and keeps metadata/search rules',
    () async {
      final envFixture = await _setup();
      final store = envFixture.store;
      final root = envFixture.root;
      final untitled = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Folder/My Song.flac',
        metadata: const AudioMetadata(artist: 'Artist'),
      );
      expect(untitled.track.title, 'My Song');
      final blank = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Folder/Blank.wav',
        metadata: const AudioMetadata(title: '   ', artist: 'Artist'),
        sha256: _sha2,
        fileSize: 11,
        fileMtimeNs: 2,
      );
      expect(blank.track.title, 'Blank');
      final untagged = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Folder/Untagged.mp3',
        sha256: _sha3,
        fileSize: 12,
        fileMtimeNs: 3,
      );
      expect(untagged.track.title, 'Untagged');
      expect(untagged.track.artist, isNull);
      expect(await store.countTracks(search: 'My Song'), 1);
      expect(await store.countTracks(search: 'Untagged'), 1);
      expect(await store.countTracks(search: 'Folder'), 0);

      // Title sort order uses normalized keys (natural digits, pinyin).
      await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Folder/SortB.flac',
        metadata: const AudioMetadata(title: '曲 10'),
        fileSize: 13,
        fileMtimeNs: 4,
      );
      await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Folder/SortA.flac',
        metadata: const AudioMetadata(title: '曲 2'),
        fileSize: 14,
        fileMtimeNs: 5,
      );
      final sorted = await store.queryTracks(
        query: const TrackQuery(
          sort: TrackSort(
            field: TrackSortField.title,
            direction: SortDirection.asc,
          ),
        ),
        limit: 200,
      );
      final titles = sorted.tracks.map((t) => t.title).toList();
      expect(titles.indexOf('曲 2'), lessThan(titles.indexOf('曲 10')));
      expect(sorted.total, 5);
    },
  );

  test(
    'ingestUploadedFile bumps metadata_version only when tags or cover change',
    () async {
      final envFixture = await _setup();
      final f = envFixture.f;
      final store = envFixture.store;
      final root = envFixture.root;
      await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Updates/keep.mp3',
        metadata: const AudioMetadata(title: 'Other'),
        sha256: _sha2,
        fileSize: 5,
        fileMtimeNs: 5,
      );
      var metadata = const AudioMetadata(
        title: 'Old',
        artist: 'Artist A',
        album: 'Album',
        albumArtist: 'AA',
        genre: 'Rock',
        year: 2000,
        trackNumber: 3,
        discNumber: 1,
        durationMs: 1000,
        sampleRate: 44100,
        channels: 2,
        bitDepth: 16,
        coverMime: 'image/jpeg',
      );
      final first = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Updates/song.flac',
        metadata: AudioMetadata(
          title: metadata.title,
          artist: metadata.artist,
          album: metadata.album,
          albumArtist: metadata.albumArtist,
          genre: metadata.genre,
          year: metadata.year,
          trackNumber: metadata.trackNumber,
          discNumber: metadata.discNumber,
          durationMs: metadata.durationMs,
          sampleRate: metadata.sampleRate,
          channels: metadata.channels,
          bitDepth: metadata.bitDepth,
          coverBytes: _coverA,
          coverMime: metadata.coverMime,
        ),
        now: DateTime.utc(2027, 9, 1),
      );
      final id = first.track.id;
      expect(first.metadataVersion, 1);
      final coverA = first.track.coverRelPath!;
      expect(coverA, '${await _coverSha(_coverA)}.jpg');
      final orderBefore = await store.loadManualOrder();
      // Existing manual order of both tracks is [other, song] by rank.
      expect(orderBefore.tracks.map((t) => t.id).last, id);

      // Same tags/cover but different size, mtime, hash and identity: no bump.
      final same = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Updates/song.flac',
        metadata: AudioMetadata(
          title: metadata.title,
          artist: metadata.artist,
          album: metadata.album,
          albumArtist: metadata.albumArtist,
          genre: metadata.genre,
          year: metadata.year,
          trackNumber: metadata.trackNumber,
          discNumber: metadata.discNumber,
          durationMs: metadata.durationMs,
          sampleRate: metadata.sampleRate,
          channels: metadata.channels,
          bitDepth: metadata.bitDepth,
          coverBytes: _coverA,
          coverMime: metadata.coverMime,
        ),
        sha256: _sha3,
        fileSize: 77,
        fileMtimeNs: 777,
        identity: const FileIdentity(
          volumeSerialHex: '1111111111111111',
          fileIdHex: '11111111111111111111111111111111',
        ),
        now: DateTime.utc(2027, 9, 2),
      );
      expect(same.inserted, isFalse);
      expect(same.metadataChanged, isFalse);
      expect(same.metadataVersion, 1);
      expect(same.track.id, id);
      expect(same.track.fileSize, 77);
      expect(same.track.fileMtimeNs, 777);
      expect(same.track.coverRelPath, coverA);
      expect(same.track.addedAt, first.track.addedAt);
      var state = await store.getTrackFileState(id);
      expect(state!.contentSha256, _sha3);
      expect(state.metadataVersion, 1);
      expect(state.volumeSerialHex, '1111111111111111');

      // Tag change bumps by one.
      final tagsChanged = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Updates/song.flac',
        metadata: AudioMetadata(
          title: 'New',
          artist: 'Artist A',
          album: 'Album',
          albumArtist: 'AA',
          genre: 'Rock',
          year: 2000,
          trackNumber: 3,
          discNumber: 1,
          durationMs: 1000,
          sampleRate: 44100,
          channels: 2,
          bitDepth: 16,
          coverBytes: _coverA,
          coverMime: 'image/jpeg',
        ),
        sha256: _sha3,
        fileSize: 77,
        fileMtimeNs: 778,
        now: DateTime.utc(2027, 9, 3),
      );
      expect(tagsChanged.metadataChanged, isTrue);
      expect(tagsChanged.metadataVersion, 2);
      expect(tagsChanged.track.title, 'New');
      expect(tagsChanged.track.id, id);
      final again = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Updates/song.flac',
        metadata: AudioMetadata(
          title: 'New',
          artist: 'Artist A',
          album: 'Album',
          albumArtist: 'AA',
          genre: 'Rock',
          year: 2000,
          trackNumber: 3,
          discNumber: 1,
          durationMs: 1000,
          sampleRate: 44100,
          channels: 2,
          bitDepth: 16,
          coverBytes: _coverA,
          coverMime: 'image/jpeg',
        ),
        sha256: _sha3,
        fileSize: 77,
        fileMtimeNs: 778,
        now: DateTime.utc(2027, 9, 4),
      );
      expect(again.metadataChanged, isFalse);
      expect(again.metadataVersion, 2);

      // Cover-only change bumps by one; the old cache file remains until prune.
      final coverChanged = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Updates/song.flac',
        metadata: AudioMetadata(
          title: 'New',
          artist: 'Artist A',
          album: 'Album',
          albumArtist: 'AA',
          genre: 'Rock',
          year: 2000,
          trackNumber: 3,
          discNumber: 1,
          durationMs: 1000,
          sampleRate: 44100,
          channels: 2,
          bitDepth: 16,
          coverBytes: _coverB,
          coverMime: 'image/jpeg',
        ),
        sha256: _sha3,
        fileSize: 77,
        fileMtimeNs: 779,
        now: DateTime.utc(2027, 9, 5),
      );
      expect(coverChanged.metadataChanged, isTrue);
      expect(coverChanged.metadataVersion, 3);
      final coverB = coverChanged.track.coverRelPath!;
      expect(coverB, '${await _coverSha(_coverB)}.jpg');
      expect(coverB, isNot(coverA));
      final oldCoverPath = p.join(f.coverDir.path, coverA);
      final newCoverPath = p.join(f.coverDir.path, coverB);
      expect(File(oldCoverPath).existsSync(), isTrue);
      expect(File(newCoverPath).existsSync(), isTrue);
      final pruned = await store.pruneUnreferencedCovers();
      expect(pruned, greaterThanOrEqualTo(1));
      expect(File(oldCoverPath).existsSync(), isFalse);
      expect(File(newCoverPath).existsSync(), isTrue);

      // Removing the cover bumps once more and clears the fields.
      final coverRemoved = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Updates/song.flac',
        metadata: AudioMetadata(
          title: 'New',
          artist: 'Artist A',
          album: 'Album',
          albumArtist: 'AA',
          genre: 'Rock',
          year: 2000,
          trackNumber: 3,
          discNumber: 1,
          durationMs: 1000,
          sampleRate: 44100,
          channels: 2,
          bitDepth: 16,
        ),
        sha256: _sha3,
        fileSize: 77,
        fileMtimeNs: 780,
        now: DateTime.utc(2027, 9, 6),
      );
      expect(coverRemoved.metadataChanged, isTrue);
      expect(coverRemoved.metadataVersion, 4);
      expect(coverRemoved.track.coverRelPath, isNull);
      expect(coverRemoved.track.coverMime, isNull);
      expect(coverRemoved.track.coverSha256, isNull);
      expect(coverRemoved.track.id, id);
      expect(File(newCoverPath).existsSync(), isTrue);
      await store.pruneUnreferencedCovers();
      expect(File(newCoverPath).existsSync(), isFalse);

      // Manual order and other library state never changed.
      final orderAfter = await store.loadManualOrder();
      expect(orderAfter.orderRevision, 0);
      expect(
        orderAfter.tracks.map((t) => t.id),
        orderBefore.tracks.map((t) => t.id),
      );
      expect(await store.listTracks(), hasLength(2));
    },
  );

  test(
    'ingestUploadedFile reuses case-variant paths and missing rows with stable ids',
    () async {
      if (!Platform.isWindows) {
        markTestSkipped('Windows-only case-insensitive path reuse');
        return;
      }
      final envFixture = await _setup();
      final f = envFixture.f;
      final store = envFixture.store;
      final root = envFixture.root;
      final first = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Folder/Song.mp3',
        metadata: const AudioMetadata(title: 'Old'),
        now: DateTime.utc(2027, 10, 1),
      );
      final other = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Other/keep.mp3',
        metadata: const AudioMetadata(title: 'Keep'),
        sha256: _sha2,
        fileSize: 11,
        fileMtimeNs: 2,
        now: DateTime.utc(2027, 10, 1),
      );
      final reCased = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'folder/song.MP3',
        metadata: const AudioMetadata(title: 'New'),
        now: DateTime.utc(2027, 10, 2),
      );
      expect(reCased.inserted, isFalse);
      expect(reCased.metadataChanged, isTrue);
      expect(reCased.metadataVersion, 2);
      expect(reCased.track.id, first.track.id);
      expect(reCased.track.relativePath, 'folder/song.MP3');
      expect(reCased.track.fileName, 'song.MP3');
      expect(reCased.track.addedAt, first.track.addedAt);
      final tracks = await store.listTracks();
      expect(tracks, hasLength(2));
      expect(tracks.map((t) => t.id).toSet(), <String>{
        first.track.id,
        other.track.id,
      });
      final order = await store.loadManualOrder();
      expect(order.tracks.map((t) => t.id), <String>[
        first.track.id,
        other.track.id,
      ]);

      // Missing row recovery: mark both ingested rows missing via a scan (the
      // files do not exist on disk), then re-ingest the same path.
      final reader = FakeMetadataReader(f.rootDir);
      final missingScan = await store.rescanRoot(root.id, reader.call);
      expect(missingScan.added, 0);
      expect(missingScan.missing, 2);
      expect(reader.callCount, 0);
      expect((await store.getTrack(first.track.id))!.isMissing, isTrue);
      final recovered = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'folder/song.MP3',
        metadata: const AudioMetadata(title: 'New'),
        now: DateTime.utc(2027, 10, 3),
      );
      expect(recovered.inserted, isFalse);
      expect(recovered.metadataChanged, isFalse);
      expect(recovered.metadataVersion, 2);
      expect(recovered.track.id, first.track.id);
      expect(recovered.track.isMissing, isFalse);
      expect(recovered.track.missingAt, isNull);
      expect(recovered.track.addedAt, first.track.addedAt);
      expect((await store.getTrack(other.track.id))!.isMissing, isTrue);
    },
  );

  test(
    'ingestUploadedFile appends manual order, preserves edits, and scans do not duplicate',
    () async {
      final envFixture = await _setup();
      final f = envFixture.f;
      final store = envFixture.store;
      final root = envFixture.root;
      final a = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Order/a.mp3',
        metadata: const AudioMetadata(title: 'A'),
        sha256: _sha1,
        fileSize: 20,
        fileMtimeNs: 1,
      );
      final b = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Order/b.mp3',
        metadata: const AudioMetadata(title: 'B'),
        sha256: _sha2,
        fileSize: 20,
        fileMtimeNs: 2,
      );
      var order = await store.loadManualOrder();
      expect(order.orderRevision, 0);
      expect(order.tracks.map((t) => t.id), <String>[a.track.id, b.track.id]);

      final revision = await store.saveManualOrder(
        orderedTrackIds: <String>[b.track.id, a.track.id],
        expectedOrderRevision: 0,
      );
      expect(revision, 1);
      final c = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Order/c.mp3',
        metadata: const AudioMetadata(title: 'C'),
        sha256: _sha3,
        fileSize: 20,
        fileMtimeNs: 3,
      );
      order = await store.loadManualOrder();
      expect(order.orderRevision, 1);
      expect(order.tracks.map((t) => t.id), <String>[
        b.track.id,
        a.track.id,
        c.track.id,
      ]);

      // Favorites and playlists reference existing ids and survive re-ingest.
      await store.setTrackFavorite(trackId: a.track.id, favorite: true);
      final playlist = await store.createPlaylist(
        requestId: 'ingest-order-playlist',
        name: 'Ordered',
        trackIds: <String>[a.track.id, b.track.id],
      );
      final updated = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Order/a.mp3',
        metadata: const AudioMetadata(title: 'A2'),
        sha256: _sha1,
        fileSize: 21,
        fileMtimeNs: 4,
      );
      expect(updated.track.id, a.track.id);
      expect(updated.metadataVersion, 2);
      order = await store.loadManualOrder();
      expect(order.orderRevision, 1);
      expect(order.tracks.map((t) => t.id), <String>[
        b.track.id,
        a.track.id,
        c.track.id,
      ]);
      expect(await store.listFavoriteTrackIds(), <String>[a.track.id]);
      final detail = await store.getPlaylist(playlist.playlist.id);
      expect(detail!.playlist, playlist.playlist);
      expect(detail.items.map((i) => i.trackId), <String>[
        a.track.id,
        b.track.id,
      ]);

      // Scan after ingest: an actual file with matching size/mtime is unchanged
      // and never re-read; no duplicate row is created and orderRevision stays.
      final file = await f.writeAudio(
        'Order/actual.mp3',
        bytes: _bytes(List<int>.generate(30, (i) => i + 1)),
      );
      final stat = await file.stat();
      final actual = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Order/actual.mp3',
        metadata: const AudioMetadata(title: 'Actual', artist: 'Reader'),
        sha256: _sha1,
        fileSize: stat.size,
        fileMtimeNs: stat.modified.microsecondsSinceEpoch * 1000,
        identity: const FileIdentity(
          volumeSerialHex: '2222222222222222',
          fileIdHex: '22222222222222222222222222222222',
        ),
      );
      expect(actual.metadataVersion, 1);
      final reader = FakeMetadataReader(f.rootDir);
      final scan = await store.rescanRoot(root.id, reader.call);
      expect(scan.added, 0);
      expect(scan.updated, 0);
      expect(scan.errors, 0);
      expect(scan.missing, 3);
      expect(reader.callCount, 0);
      expect((await store.getTrack(actual.track.id))!.isMissing, isFalse);
      final state = await store.getTrackFileState(actual.track.id);
      expect(state!.metadataVersion, 1);
      expect(state.contentSha256, _sha1);
      expect(state.volumeSerialHex, '2222222222222222');
      expect(await store.listTracks(), hasLength(4));
      expect((await store.loadManualOrder()).orderRevision, 1);
    },
  );

  test(
    'ingestUploadedFile rejects invalid roots, paths, hashes, sizes, and identities',
    () async {
      final envFixture = await _setup();
      final store = envFixture.store;
      final root = envFixture.root;
      final existing = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Valid/base.mp3',
        metadata: const AudioMetadata(title: 'Base'),
      );

      await expectLater(
        _ingest(store, rootId: 'missing-root', relativePath: 'Valid/other.mp3'),
        throwsA(_libraryError(LibraryErrorCode.rootNotFound)),
      );
      for (final bad in <String>[
        '',
        '/abs/song.mp3',
        'a/../b.mp3',
        'a/./b.mp3',
        r'a\b.mp3',
        'a//b.mp3',
        'a/.personal-music-incoming/b.mp3',
        '.personal-music-incoming/b.mp3',
        'a/.pm-writeback-x.mp3',
        'a/song.ogg',
        'a/song.txt',
        'a/song',
        'a/song.mp3/',
      ]) {
        await expectLater(
          _ingest(store, rootId: root.id, relativePath: bad),
          throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
          reason: bad,
        );
      }
      for (final bad in <String>['xyz', 'a' * 63, 'g' * 64]) {
        await expectLater(
          _ingest(
            store,
            rootId: root.id,
            relativePath: 'Valid/bad-sha.mp3',
            sha256: bad,
          ),
          throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
          reason: bad,
        );
      }
      await expectLater(
        _ingest(
          store,
          rootId: root.id,
          relativePath: 'Valid/neg.mp3',
          fileSize: -1,
        ),
        throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
      );
      await expectLater(
        _ingest(
          store,
          rootId: root.id,
          relativePath: 'Valid/neg.mp3',
          fileMtimeNs: -1,
        ),
        throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
      );
      for (final identity in <FileIdentity>[
        FileIdentity(volumeSerialHex: '1234', fileIdHex: '1' * 32),
        FileIdentity(volumeSerialHex: '1' * 16, fileIdHex: '1' * 31),
        FileIdentity(volumeSerialHex: 'z' * 16, fileIdHex: '1' * 32),
      ]) {
        await expectLater(
          _ingest(
            store,
            rootId: root.id,
            relativePath: 'Valid/bad-id.mp3',
            identity: identity,
          ),
          throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
        );
      }
      final tracks = await store.listTracks();
      expect(tracks, hasLength(1));
      expect(tracks.single.id, existing.track.id);
      expect(tracks.single.title, 'Base');
      // Missing track ids fail with the dedicated task error and insert nothing.
      await expectLater(
        _ingest(
          store,
          rootId: root.id,
          relativePath: 'Valid/other.mp3',
          uploadTaskId: 'missing-task',
        ),
        throwsA(_uploadError(UploadErrorCode.uploadTaskNotFound)),
      );
      expect(await store.listTracks(), hasLength(1));
    },
  );

  test(
    'ingestUploadedFile with uploadTaskId completes atomically and is idempotent',
    () async {
      final envFixture = await _setup();
      final f = envFixture.f;
      final store = envFixture.store;
      final root = envFixture.root;
      final secondRoot = await f.addSecondRoot();

      final created = await store.createUploadTask(
        requestId: 'ingest-task-1',
        fileName: 'song.flac',
        sizeBytes: 10,
        sha256: _sha1,
        destinationRootId: root.id,
        destinationRelDir: 'Uploads',
        now: DateTime.utc(2027, 11, 1),
      );
      final id = created.task.id;
      await store.updateUploadTaskOffset(
        id,
        expectedOffset: 0,
        newOffset: 10,
        now: DateTime.utc(2027, 11, 1, 0, 1),
      );
      await store.setUploadTaskMerging(
        id,
        targetRelPath: 'Uploads/song.flac',
        now: DateTime.utc(2027, 11, 1, 0, 2),
      );
      final result = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Uploads/song.flac',
        metadata: const AudioMetadata(title: 'Song'),
        uploadTaskId: id,
        now: DateTime.utc(2027, 11, 1, 0, 3),
      );
      expect(result.inserted, isTrue);
      expect(result.metadataVersion, 1);
      var task = await store.getUploadTask(id);
      expect(task!.state, UploadTaskState.completed);
      expect(task.resultTrackId, result.track.id);
      expect(task.completedAt, DateTime.utc(2027, 11, 1, 0, 3));
      expect(task.expiresAt, DateTime.utc(2027, 11, 8, 0, 3));
      expect(task.updatedAt, DateTime.utc(2027, 11, 1, 0, 3));
      expect(task.offsetBytes, 10);
      expect(task.targetRelPath, 'Uploads/song.flac');
      expect(task.errorCode, isNull);
      expect(task.errorMessage, isNull);
      expect(task.recovered, 0);

      // Repeating ingest with the completed task returns the same row and does
      // not change the task or bump the version.
      final replay = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Uploads/song.flac',
        metadata: const AudioMetadata(title: 'Song'),
        uploadTaskId: id,
        now: DateTime.utc(2027, 11, 2),
      );
      expect(replay.inserted, isFalse);
      expect(replay.metadataChanged, isFalse);
      expect(replay.metadataVersion, 1);
      expect(replay.track.id, result.track.id);
      task = await store.getUploadTask(id);
      expect(task!.state, UploadTaskState.completed);
      expect(task.resultTrackId, result.track.id);
      expect(task.completedAt, DateTime.utc(2027, 11, 1, 0, 3));
      expect(task.updatedAt, DateTime.utc(2027, 11, 1, 0, 3));

      // Wrong root, wrong target, or not-yet-merging tasks are rejected before
      // any row is written.
      final targetTask = await _receiveTask(
        store,
        root.id,
        requestId: 'ingest-task-target',
        sizeBytes: 20,
        sha256: _sha2,
        targetRelPath: 'Uploads/target.mp3',
        now: DateTime.utc(2027, 11, 3),
      );
      await expectLater(
        _ingest(
          store,
          rootId: secondRoot.id,
          relativePath: 'Uploads/target.mp3',
          sha256: _sha2,
          fileSize: 20,
          uploadTaskId: targetTask.id,
        ),
        throwsA(_uploadError(UploadErrorCode.uploadStateConflict)),
      );
      await expectLater(
        _ingest(
          store,
          rootId: root.id,
          relativePath: 'Uploads/other.mp3',
          metadata: const AudioMetadata(title: 'Other'),
          sha256: _sha2,
          fileSize: 20,
          uploadTaskId: targetTask.id,
        ),
        throwsA(_uploadError(UploadErrorCode.uploadStateConflict)),
      );
      final receiving = await store.createUploadTask(
        requestId: 'ingest-task-receiving',
        fileName: 'receiving.mp3',
        sizeBytes: 5,
        sha256: _sha1,
        destinationRootId: root.id,
        destinationRelDir: 'Uploads',
        now: DateTime.utc(2027, 11, 4),
      );
      await expectLater(
        _ingest(
          store,
          rootId: root.id,
          relativePath: 'Uploads/receiving.mp3',
          fileSize: 5,
          uploadTaskId: receiving.task.id,
        ),
        throwsA(_uploadError(UploadErrorCode.uploadStateConflict)),
      );
      expect((await store.listTracks()).map((t) => t.rootId), <String>[
        root.id,
      ]);
      expect(await store.listTracks().then((t) => t.length), 1);
      expect(
        (await store.getUploadTask(targetTask.id))!.state,
        UploadTaskState.merging,
      );
      expect(
        (await store.getUploadTask(receiving.task.id))!.state,
        UploadTaskState.receiving,
      );

      // Rollback: a task already completed for a different track makes the
      // post-ingest completion check fail, rolling the new track back too.
      final trackA = result.track.id;
      final rollbackTask = await _receiveTask(
        store,
        root.id,
        requestId: 'ingest-task-rollback',
        sizeBytes: 30,
        sha256: _sha3,
        targetRelPath: 'Uploads/rollback.mp3',
        now: DateTime.utc(2027, 11, 5),
      );
      await store.completeUploadTask(
        rollbackTask.id,
        resultTrackId: trackA,
        now: DateTime.utc(2027, 11, 5, 0, 1),
      );
      await expectLater(
        _ingest(
          store,
          rootId: root.id,
          relativePath: 'Uploads/rollback.mp3',
          metadata: const AudioMetadata(title: 'Rollback'),
          sha256: _sha3,
          fileSize: 30,
          uploadTaskId: rollbackTask.id,
          now: DateTime.utc(2027, 11, 5, 0, 2),
        ),
        throwsA(_uploadError(UploadErrorCode.uploadStateConflict)),
      );
      final afterRollback = await store.loadManualOrder();
      expect(afterRollback.tracks.map((t) => t.id), <String>[trackA]);
      expect(
        afterRollback.tracks.where(
          (t) => t.relativePath == 'Uploads/rollback.mp3',
        ),
        isEmpty,
      );
      final rollbackRow = await store.getUploadTask(rollbackTask.id);
      expect(rollbackRow!.state, UploadTaskState.completed);
      expect(rollbackRow.resultTrackId, trackA);
      expect(rollbackRow.completedAt, DateTime.utc(2027, 11, 5, 0, 1));
    },
  );

  test(
    'content hash helpers read new columns, backfill without version bumps, and skip missing tracks',
    () async {
      final envFixture = await _setup();
      final f = envFixture.f;
      final store = envFixture.store;
      final root = envFixture.root;
      final a = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Dedup/a.mp3',
        metadata: const AudioMetadata(title: 'A'),
        sha256: _sha1,
        fileSize: 100,
        fileMtimeNs: 1,
      );
      final b = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Dedup/b.mp3',
        metadata: const AudioMetadata(title: 'B'),
        sha256: _sha2,
        fileSize: 100,
        fileMtimeNs: 2,
      );
      final c = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Dedup/c.mp3',
        metadata: const AudioMetadata(title: 'C'),
        sha256: _sha3,
        fileSize: 200,
        fileMtimeNs: 3,
      );
      final bySha = await store.findPresentTrackByContentHash(
        sizeBytes: 100,
        sha256: _sha1.toUpperCase(),
      );
      expect(bySha!.id, a.track.id);
      expect(
        (await store.findPresentTrackByContentHash(
          sizeBytes: 100,
          sha256: _sha2,
        ))!.id,
        b.track.id,
      );
      expect(
        await store.findPresentTrackByContentHash(
          sizeBytes: 200,
          sha256: _sha1,
        ),
        isNull,
      );
      expect(
        await store.findPresentTrackByContentHash(
          sizeBytes: 100,
          sha256: _sha3,
        ),
        isNull,
      );
      await expectLater(
        store.findPresentTrackByContentHash(sizeBytes: 100, sha256: 'bad'),
        throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
      );

      final candidates100 = await store.listContentCandidatesBySize(100);
      expect(candidates100.map((x) => x.trackId), <String>[
        a.track.id,
        b.track.id,
      ]);
      expect(candidates100.map((x) => x.rootId), <String>[root.id, root.id]);
      expect(candidates100.map((x) => x.relativePath), <String>[
        'Dedup/a.mp3',
        'Dedup/b.mp3',
      ]);
      expect(candidates100.map((x) => x.fileSize), <int>[100, 100]);
      expect(candidates100.map((x) => x.contentSha256), <String>[_sha1, _sha2]);
      final candidates200 = await store.listContentCandidatesBySize(200);
      expect(candidates200.map((x) => x.trackId), <String>[c.track.id]);
      expect(await store.listContentCandidatesBySize(50), isEmpty);

      final d = await _ingest(
        store,
        rootId: root.id,
        relativePath: 'Dedup/d.mp3',
        metadata: const AudioMetadata(title: 'D'),
        sha256: _sha3,
        fileSize: 300,
        fileMtimeNs: 4,
      );
      final before = await store.getTrackFileState(d.track.id);
      final set = await store.setTrackContentSha256(
        d.track.id,
        _sha2.toUpperCase(),
      );
      expect(set, isTrue);
      final after = await store.getTrackFileState(d.track.id);
      expect(after!.contentSha256, _sha2);
      expect(after.metadataVersion, before!.metadataVersion);
      expect(after.track.updatedAt, before.track.updatedAt);
      expect(
        await store.setTrackContentSha256('missing-track', _sha1),
        isFalse,
      );
      await expectLater(
        store.setTrackContentSha256(d.track.id, 'bad'),
        throwsA(_uploadError(UploadErrorCode.invalidUploadTask)),
      );
      expect(
        (await store.findPresentTrackByContentHash(
          sizeBytes: 300,
          sha256: _sha2,
        ))!.id,
        d.track.id,
      );

      // Missing tracks are excluded from content-hash dedup and candidates.
      final scan = await store.rescanRoot(
        root.id,
        FakeMetadataReader(f.rootDir).call,
      );
      expect(scan.added, 0);
      expect(scan.missing, 4);
      expect(
        await store.findPresentTrackByContentHash(
          sizeBytes: 100,
          sha256: _sha1,
        ),
        isNull,
      );
      expect(await store.listContentCandidatesBySize(300), isEmpty);
      expect((await store.getTrackFileState(d.track.id))!.contentSha256, _sha2);
    },
  );
}

Future<UploadTask> _receiveTask(
  LibraryStore store,
  String rootId, {
  required String requestId,
  required int sizeBytes,
  required String sha256,
  required String targetRelPath,
  DateTime? now,
}) async {
  final created = await store.createUploadTask(
    requestId: requestId,
    fileName: 'file.mp3',
    sizeBytes: sizeBytes,
    sha256: sha256,
    destinationRootId: rootId,
    destinationRelDir: 'Uploads',
    now: now ?? DateTime.utc(2027, 11, 1),
  );
  await store.updateUploadTaskOffset(
    created.task.id,
    expectedOffset: 0,
    newOffset: sizeBytes,
    now: now ?? DateTime.utc(2027, 11, 1),
  );
  return store.setUploadTaskMerging(
    created.task.id,
    targetRelPath: targetRelPath,
    now: now ?? DateTime.utc(2027, 11, 1),
  );
}
