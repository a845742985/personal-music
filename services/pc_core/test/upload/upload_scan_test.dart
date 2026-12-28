import 'dart:typed_data';

import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import '../library/library_test_utils.dart';
import '../support/sqlite_test_setup.dart';

Uint8List _bytes(List<int> values) => Uint8List.fromList(values);

void main() {
  configureSqliteForTests();

  test(
    'scans skip incoming and writeback temporary paths, keep APE/Opus, and ignore .ogg',
    () async {
      final f = await createLibraryFixture();
      final root = await f.addRoot();
      await f.writeAudio('ok.mp3', length: 20);
      await f.writeAudio('nested/a.APE', length: 21);
      await f.writeAudio('nested/b.opus', length: 22);
      await f.writeAudio('nested/c.Opus', length: 23);
      await f.writeAudio('wav/d.WAV', length: 24);
      await f.writeAudio('flac/e.FLAC', length: 25);
      // Upload temporary area: excluded even when the name looks like audio.
      await f.writeAudio('.personal-music-incoming/hidden.mp3', length: 1);
      await f.writeAudio('.personal-music-incoming/queue.part', length: 1);
      await f.writeAudio(
        'nested/.personal-music-incoming/deeper/hidden.flac',
        length: 1,
      );
      await f.writeAudio('.Personal-Music-Incoming/case.mp3', length: 1);
      // Tag write-back temporary names: excluded by prefix.
      await f.writeAudio('.pm-writeback-job1.mp3', length: 1);
      await f.writeAudio('nested/.pm-writeback-job2.ape', length: 1);
      await f.writeAudio('.pm-writeback-dir/inside.mp3', length: 1);
      // Unsupported/ignored content.
      await f.writeAudio('ignored.ogg', length: 1);
      await f.writeAudio('nested/ignored.OGG', length: 1);
      await f.writeAudio('ignored.oga', length: 1);
      await f.writeAudio('notes.txt', length: 1);

      final reader = FakeMetadataReader(
        f.rootDir,
        metadata: <String, AudioMetadata>{
          'nested/a.APE': const AudioMetadata(title: 'APE Song'),
          'nested/b.opus': const AudioMetadata(title: 'Opus Song'),
          'nested/c.Opus': const AudioMetadata(title: 'Upper Opus'),
        },
      );
      final scan = await f.store.rescanRoot(root.id, reader.call);
      const expected = <String>[
        'flac/e.FLAC',
        'nested/a.APE',
        'nested/b.opus',
        'nested/c.Opus',
        'ok.mp3',
        'wav/d.WAV',
      ];
      expect(scan.added, 6);
      expect(scan.updated, 0);
      expect(scan.unchanged, 0);
      expect(scan.missing, 0);
      expect(scan.errors, 0);
      expect(reader.calls, expected);
      final tracks = await f.store.listTracks();
      expect(tracks.map((t) => t.relativePath).toList()..sort(), expected);
      expect(
        tracks.map((t) => t.title).toSet(),
        containsAll(<String>['APE Song', 'Opus Song', 'Upper Opus']),
      );
      expect(tracks.any((t) => t.relativePath.endsWith('.ogg')), isFalse);
      expect(tracks.any((t) => t.relativePath.endsWith('.oga')), isFalse);
      expect(
        tracks.any((t) => t.relativePath.contains('.personal-music-incoming')),
        isFalse,
      );
      expect(
        tracks.any((t) => t.relativePath.contains('.pm-writeback-')),
        isFalse,
      );

      // A later rescan keeps the same rows and IDs.
      final ids = tracks.map((t) => t.id).toList();
      final second = await f.store.rescanRoot(root.id, reader.call);
      expect(second.added, 0);
      expect(second.updated, 0);
      expect(second.unchanged, 6);
      expect(second.missing, 0);
      expect(second.errors, 0);
      expect((await f.store.listTracks()).map((t) => t.id).toList(), ids);
    },
  );

  test(
    'scan maintains metadata_version, invalidates content hash and identity, and keeps ids',
    () async {
      final f = await createLibraryFixture();
      final root = await f.addRoot();
      final coverA = _bytes(<int>[1, 3, 5, 7, 9, 11]);
      final coverB = _bytes(<int>[2, 4, 6, 8, 10, 12]);
      final reader = FakeMetadataReader(
        f.rootDir,
        metadata: <String, AudioMetadata>{
          'song.mp3': AudioMetadata(
            title: 'T',
            artist: 'A',
            coverBytes: coverA,
            coverMime: 'image/jpeg',
          ),
        },
      );

      final file = await f.writeAudio(
        'song.mp3',
        bytes: _bytes(List<int>.generate(20, (i) => i)),
      );
      var scan = await f.store.rescanRoot(root.id, reader.call);
      expect(scan.added, 1);
      expect(scan.errors, 0);
      var track = (await f.store.listTracks()).single;
      final id = track.id;
      var state = await f.store.getTrackFileState(id);
      expect(state!.metadataVersion, 1);
      expect(state.contentSha256, isNull);
      expect(state.volumeSerialHex, isNull);
      expect(state.fileIdHex, isNull);
      final coverAStored = track.coverRelPath;
      expect(coverAStored, isNotNull);
      final addedAt = track.addedAt;

      // Unchanged size/mtime skips the reader and does not bump the version.
      scan = await f.store.rescanRoot(root.id, reader.call);
      expect(scan.unchanged, 1);
      expect(scan.updated, 0);
      expect(reader.callCount, 1);
      state = await f.store.getTrackFileState(id);
      expect(state!.metadataVersion, 1);

      // Set v7 content hash and identity through ingest without changing tags.
      final stat = await file.stat();
      final seeded = await f.store.ingestUploadedFile(
        rootId: root.id,
        relativePath: 'song.mp3',
        metadata: AudioMetadata(
          title: 'T',
          artist: 'A',
          coverBytes: coverA,
          coverMime: 'image/jpeg',
        ),
        contentSha256: 'a' * 64,
        fileSize: stat.size,
        fileMtimeNs: stat.modified.microsecondsSinceEpoch * 1000,
        identity: const FileIdentity(
          volumeSerialHex: '3333333333333333',
          fileIdHex: '33333333333333333333333333333333',
        ),
        now: DateTime.utc(2027, 12, 1),
      );
      expect(seeded.metadataChanged, isFalse);
      expect(seeded.metadataVersion, 1);
      state = await f.store.getTrackFileState(id);
      expect(state!.contentSha256, 'a' * 64);
      expect(state.volumeSerialHex, '3333333333333333');
      expect(state.fileIdHex, '33333333333333333333333333333333');

      // Changing the file (size/mtime) re-reads metadata: version +1, stale
      // content hash and identity are cleared, title updates, id/addedAt stay.
      await f.writeAudio(
        'song.mp3',
        bytes: _bytes(List<int>.generate(30, (i) => i + 1)),
      );
      reader.metadata['song.mp3'] = AudioMetadata(
        title: 'T2',
        artist: 'A',
        coverBytes: coverA,
        coverMime: 'image/jpeg',
      );
      scan = await f.store.rescanRoot(root.id, reader.call);
      expect(scan.updated, 1);
      expect(scan.errors, 0);
      track = (await f.store.listTracks()).single;
      expect(track.id, id);
      expect(track.title, 'T2');
      expect(track.addedAt, addedAt);
      expect(track.coverRelPath, coverAStored);
      state = await f.store.getTrackFileState(id);
      expect(state!.metadataVersion, 2);
      expect(state.contentSha256, isNull);
      expect(state.volumeSerialHex, isNull);
      expect(state.fileIdHex, isNull);

      // A failed reader for a changed existing file keeps the old row/version.
      reader.metadata['song.mp3'] = AudioMetadata(
        title: 'T3',
        artist: 'A',
        coverBytes: coverA,
        coverMime: 'image/jpeg',
      );
      reader.failing.add('song.mp3');
      await f.writeAudio(
        'song.mp3',
        bytes: _bytes(List<int>.generate(40, (i) => i + 2)),
      );
      scan = await f.store.rescanRoot(root.id, reader.call);
      expect(scan.updated, 0);
      expect(scan.errors, 1);
      track = (await f.store.listTracks()).single;
      expect(track.title, 'T2');
      expect(track.fileSize, 30);
      state = await f.store.getTrackFileState(id);
      expect(state!.metadataVersion, 2);
      expect(state.contentSha256, isNull);

      // Retrying without the failure reads the changed file again -> version 3.
      reader.failing.remove('song.mp3');
      scan = await f.store.rescanRoot(root.id, reader.call);
      expect(scan.updated, 1);
      expect(scan.errors, 0);
      track = (await f.store.listTracks()).single;
      expect(track.title, 'T3');
      expect(track.fileSize, 40);
      state = await f.store.getTrackFileState(id);
      expect(state!.metadataVersion, 3);

      // Cover-only change on a later re-read bumps the version and swaps covers.
      reader.metadata['song.mp3'] = AudioMetadata(
        title: 'T3',
        artist: 'A',
        coverBytes: coverB,
        coverMime: 'image/jpeg',
      );
      await f.writeAudio(
        'song.mp3',
        bytes: _bytes(List<int>.generate(50, (i) => i + 3)),
      );
      scan = await f.store.rescanRoot(root.id, reader.call);
      expect(scan.updated, 1);
      track = (await f.store.listTracks()).single;
      expect(track.coverRelPath, isNot(coverAStored));
      state = await f.store.getTrackFileState(id);
      expect(state!.metadataVersion, 4);
      expect(state.contentSha256, isNull);

      // Failure while reading a new file inserts no row.
      await f.writeAudio('bad.mp3', length: 5);
      reader.failing.add('bad.mp3');
      scan = await f.store.rescanRoot(root.id, reader.call);
      expect(scan.added, 0);
      expect(scan.errors, 1);
      expect(await f.store.listTracks(), hasLength(1));
      state = await f.store.getTrackFileState(id);
      expect(state!.metadataVersion, 4);

      // Deleting the file marks the row missing without changing version/id.
      await file.delete();
      scan = await f.store.rescanRoot(root.id, reader.call);
      expect(scan.missing, 1);
      track = (await f.store.listTracks()).single;
      expect(track.id, id);
      expect(track.isMissing, isTrue);
      state = await f.store.getTrackFileState(id);
      expect(state!.metadataVersion, 4);
    },
  );
}
