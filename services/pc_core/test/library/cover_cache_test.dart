import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import '../support/sqlite_test_setup.dart';
import 'library_test_utils.dart';

void main() {
  configureSqliteForTests();

  test(
    'cover cache dedupes shared bytes by content and mime extension',
    () async {
      final f = await createLibraryFixture();
      await f.writeAudio('a.mp3', length: 10);
      await f.writeAudio('b.mp3', length: 11);
      await f.writeAudio('c.mp3', length: 12);
      final coverBytes = testBytes(64, seed: 9);
      final root = await f.addRoot();
      final reader = FakeMetadataReader(
        f.rootDir,
        metadata: <String, AudioMetadata>{
          'a.mp3': AudioMetadata(
            title: 'A',
            coverBytes: coverBytes,
            coverMime: 'image/png',
          ),
          'b.mp3': AudioMetadata(
            title: 'B',
            coverBytes: Uint8List.fromList(coverBytes),
            coverMime: 'image/png',
          ),
          'c.mp3': AudioMetadata(
            title: 'C',
            coverBytes: testBytes(32, seed: 4),
            coverMime: 'image/jpeg',
          ),
        },
      );

      final summary = await f.store.rescanRoot(root.id, reader.call);
      expect(summary.added, 3);
      expect(summary.errors, 0);

      final tracks = <String, LibraryTrack>{
        for (final track in await f.store.listTracks())
          track.relativePath: track,
      };
      final a = tracks['a.mp3']!;
      final b = tracks['b.mp3']!;
      final c = tracks['c.mp3']!;
      final digest = sha256.convert(coverBytes).toString();

      expect(a.coverSha256, digest);
      expect(b.coverSha256, digest);
      expect(a.coverRelPath, '$digest.png');
      expect(b.coverRelPath, a.coverRelPath);
      expect(a.coverMime, 'image/png');
      expect(b.coverMime, 'image/png');

      final aPath = f.store.coverFilePath(a)!;
      final bPath = f.store.coverFilePath(b)!;
      expect(aPath, bPath);
      expect(File(aPath).readAsBytesSync(), orderedEquals(coverBytes));
      expect(p.isWithin(f.store.coverCacheDir, aPath), isTrue);
      expect(f.store.coverCacheDir, p.normalize(p.absolute(f.coverDir.path)));

      expect(c.coverSha256, isNot(digest));
      expect(c.coverRelPath, endsWith('.jpg'));
      expect(c.coverMime, 'image/jpeg');
      expect(File(f.store.coverFilePath(c)!).existsSync(), isTrue);

      final cacheFiles = f.coverDir.listSync().whereType<File>().toList();
      expect(cacheFiles, hasLength(2));
      for (final file in cacheFiles) {
        final name = p.basename(file.path);
        expect(
          RegExp(r'^[0-9a-f]{64}\.(png|jpg)$').hasMatch(name),
          isTrue,
          reason: name,
        );
      }
      expect(
        cacheFiles.where((file) => p.basename(file.path).contains('.part')),
        isEmpty,
      );
    },
  );

  test(
    'mime normalization, unknown mime extensions, and empty covers',
    () async {
      final f = await createLibraryFixture();
      await f.writeAudio('d.mp3', length: 10);
      await f.writeAudio('e.mp3', length: 11);
      await f.writeAudio('f.mp3', length: 12);
      await f.writeAudio('g.mp3', length: 13);
      final shared = testBytes(24, seed: 7);
      final root = await f.addRoot();
      final reader = FakeMetadataReader(
        f.rootDir,
        metadata: <String, AudioMetadata>{
          'd.mp3': AudioMetadata(
            title: 'D',
            coverBytes: Uint8List.fromList(shared),
            coverMime: 'image/jpeg; charset=binary',
          ),
          'e.mp3': AudioMetadata(
            title: 'E',
            coverBytes: Uint8List.fromList(shared),
            coverMime: 'image/png',
          ),
          'f.mp3': AudioMetadata(
            title: 'F',
            coverBytes: Uint8List(0),
            coverMime: 'image/png',
          ),
          'g.mp3': AudioMetadata(
            title: 'G',
            coverBytes: Uint8List.fromList(shared),
            coverMime: 'image/unknown',
          ),
        },
      );

      final summary = await f.store.rescanRoot(root.id, reader.call);
      expect(summary.added, 4);
      expect(summary.errors, 0);

      final tracks = <String, LibraryTrack>{
        for (final track in await f.store.listTracks())
          track.relativePath: track,
      };
      final digest = sha256.convert(shared).toString();
      final d = tracks['d.mp3']!;
      final e = tracks['e.mp3']!;
      final fTrack = tracks['f.mp3']!;
      final g = tracks['g.mp3']!;

      expect(d.coverMime, 'image/jpeg');
      expect(d.coverRelPath, '$digest.jpg');
      expect(d.coverSha256, digest);
      expect(e.coverMime, 'image/png');
      expect(e.coverRelPath, '$digest.png');
      expect(e.coverSha256, digest);
      expect(g.coverMime, 'image/unknown');
      expect(g.coverRelPath, '$digest.bin');
      expect(g.coverSha256, digest);
      expect(fTrack.coverMime, isNull);
      expect(fTrack.coverRelPath, isNull);
      expect(fTrack.coverSha256, isNull);
      expect(f.store.coverFilePath(fTrack), isNull);

      final names = f.coverDir
          .listSync()
          .whereType<File>()
          .map((file) => p.basename(file.path))
          .toSet();
      expect(names, <String>{'$digest.jpg', '$digest.png', '$digest.bin'});
    },
  );

  test('a changed file with no cover clears old cover fields', () async {
    final f = await createLibraryFixture();
    await f.writeAudio('song.mp3', length: 12, seed: 1);
    final root = await f.addRoot();
    final cover = testBytes(30, seed: 8);
    final reader = FakeMetadataReader(
      f.rootDir,
      metadata: <String, AudioMetadata>{
        'song.mp3': AudioMetadata(
          title: 'With Cover',
          coverBytes: cover,
          coverMime: 'image/png',
        ),
      },
    );
    final first = await f.store.rescanRoot(root.id, reader.call);
    expect(first.added, 1);
    final oldTrack = (await f.store.listTracks()).single;
    final oldCoverPath = f.store.coverFilePath(oldTrack)!;
    expect(File(oldCoverPath).existsSync(), isTrue);
    expect(f.coverDir.listSync().whereType<File>(), hasLength(1));

    await f.writeAudio('song.mp3', length: 15, seed: 2);
    reader.metadata['song.mp3'] = const AudioMetadata(title: 'No Cover');
    final second = await f.store.rescanRoot(root.id, reader.call);
    expect(second.updated, 1);
    expect(second.errors, 0);

    final updated = (await f.store.getTrack(oldTrack.id))!;
    expect(updated.id, oldTrack.id);
    expect(updated.title, 'No Cover');
    expect(updated.coverRelPath, isNull);
    expect(updated.coverMime, isNull);
    expect(updated.coverSha256, isNull);
    expect(f.store.coverFilePath(updated), isNull);
    // Content-addressed files are not eagerly garbage-collected.
    expect(File(oldCoverPath).existsSync(), isTrue);
  });
}
