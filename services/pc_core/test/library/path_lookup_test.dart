import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import 'library_test_utils.dart';
import 'query_test_utils.dart';

void main() {
  test(
    'findTrackByFilePath resolves normalized and separator-variant paths',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'sub/track.mp3': meta('Track'),
      });
      final track = (await q.store.listTracks()).single;
      final root = q.root;

      Future<LibraryTrack?> find(String path) =>
          q.store.findTrackByFilePath(path);

      expect((await find(baselinePath(q, 'sub/track.mp3')))?.id, track.id);

      final slashPrefix = root.path.split(Platform.pathSeparator).join('/');
      final forward = '$slashPrefix/sub//./track.mp3';
      expect((await find(forward))?.id, track.id);

      final redundant = p.join(root.path, 'sub', '..', 'sub', '.', 'track.mp3');
      expect((await find(redundant))?.id, track.id);

      final duplicateSeparators = <String>[
        root.path,
        '',
        'sub',
        'track.mp3',
      ].join(Platform.pathSeparator);
      expect((await find(duplicateSeparators))?.id, track.id);

      expect(await find(''), isNull);
      expect(await find('   '), isNull);
      expect(
        await find(p.join(q.f.tempDir.path, 'outside', 'track.mp3')),
        isNull,
      );
      expect(await find(root.path), isNull);
    },
  );

  test(
    'findTrackByFilePath matches root and relative path case-insensitively on Windows',
    () async {
      if (!Platform.isWindows) return;
      final q = await createQueryFixture(<String, AudioMetadata>{
        'sub/Track.MP3': meta('Track'),
      });
      final track = (await q.store.listTracks()).single;
      final root = q.root;
      final separator = Platform.pathSeparator;

      final upperRootAndRelative = <String>[
        root.path.toUpperCase(),
        'SUB',
        'TRACK.MP3',
      ].join(separator);
      expect(
        (await q.store.findTrackByFilePath(upperRootAndRelative))?.id,
        track.id,
      );

      final mixedRelative = <String>[
        root.path,
        'Sub',
        'track.mp3',
      ].join(separator);
      expect((await q.store.findTrackByFilePath(mixedRelative))?.id, track.id);

      final lowerRootAndRelative = <String>[
        root.path.toLowerCase(),
        'sub',
        'track.mp3',
      ].join(separator);
      expect(
        (await q.store.findTrackByFilePath(lowerRootAndRelative))?.id,
        track.id,
      );
    },
  );

  test(
    'findTrackByFilePath returns missing rows and null for unscanned paths',
    () async {
      final q = await createQueryFixture(<String, AudioMetadata>{
        'sub/track.mp3': meta('Track'),
      });
      final track = (await q.store.listTracks()).single;
      final path = baselinePath(q, 'sub/track.mp3');
      expect((await q.store.findTrackByFilePath(path))?.id, track.id);

      await File(path).delete();
      final scan = await q.rescan();
      expect(scan.missing, 1);
      final missing = await q.store.findTrackByFilePath(path);
      expect(missing, isNotNull);
      expect(missing!.id, track.id);
      expect(missing.isMissing, isTrue);

      await q.f.writeAudio('unscanned.mp3', length: 19, seed: 8);
      expect(
        await q.store.findTrackByFilePath(baselinePath(q, 'unscanned.mp3')),
        isNull,
      );
    },
  );

  test(
    'findTrackByFilePath selects the right root for shared path prefixes',
    () async {
      final f = await createLibraryFixture();
      final rootA = await f.addRoot();
      final rootB = await f.addSecondRoot();
      await f.writeAudio('sub/fromA.mp3', length: 11, seed: 1);
      await f.writeAudio(
        'sub/fromB.mp3',
        length: 12,
        seed: 2,
        root: f.secondRootDir,
      );
      Future<AudioMetadata> reader(
        String absolutePath, {
        required bool includeCover,
      }) async {
        return AudioMetadata(title: p.basenameWithoutExtension(absolutePath));
      }

      final scanA = await f.store.rescanRoot(rootA.id, reader);
      final scanB = await f.store.rescanRoot(rootB.id, reader);
      expect(scanA.added, 1);
      expect(scanB.added, 1);

      final pathA = f.absolutePath('sub/fromA.mp3');
      final pathB = f.absolutePath('sub/fromB.mp3', root: f.secondRootDir);
      final trackA = await f.store.findTrackByFilePath(pathA);
      final trackB = await f.store.findTrackByFilePath(pathB);
      expect(trackA, isNotNull);
      expect(trackA!.rootId, rootA.id);
      expect(trackA.relativePath, 'sub/fromA.mp3');
      expect(trackA.title, 'fromA');
      expect(trackB, isNotNull);
      expect(trackB!.rootId, rootB.id);
      expect(trackB.relativePath, 'sub/fromB.mp3');
      expect(trackB.title, 'fromB');

      final sibling = Directory(p.join(f.tempDir.path, 'music_other'))
        ..createSync(recursive: true);
      final siblingFile = File(p.join(sibling.path, 'fromA.mp3'))
        ..writeAsBytesSync(testBytes(8, seed: 3));
      expect(await f.store.findTrackByFilePath(siblingFile.path), isNull);
      expect(await f.store.findTrackByFilePath(rootA.path), isNull);
      expect(await f.store.findTrackByFilePath(rootB.path), isNull);
    },
  );
}

String baselinePath(QueryFixture q, String relativePath) {
  return q.f.absolutePath(relativePath);
}
