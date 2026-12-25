import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import '../support/sqlite_test_setup.dart';

final RegExp uuidV4Pattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

Uint8List testBytes(int length, {int seed = 0}) {
  return Uint8List.fromList(
    List<int>.generate(length, (i) => (seed * 31 + i * 17 + 3) & 0xFF),
  );
}

/// Fixture with a temp workspace, memory DB, and real cover cache directory.
class LibraryFixture {
  LibraryFixture._({
    required this.tempDir,
    required this.rootDir,
    required this.secondRootDir,
    required this.coverDir,
    required this.databasePath,
    required this.store,
  });

  final Directory tempDir;
  final Directory rootDir;
  final Directory secondRootDir;
  final Directory coverDir;
  final String databasePath;
  final LibraryStore store;

  Future<LibraryRoot> addRoot() => store.addRoot(rootDir.path);

  Future<LibraryRoot> addSecondRoot() => store.addRoot(secondRootDir.path);

  String absolutePath(String relativePath, {Directory? root}) {
    final base = root ?? rootDir;
    return p.join(base.path, p.joinAll(relativePath.split('/')));
  }

  Future<File> writeAudio(
    String relativePath, {
    int length = 32,
    int seed = 0,
    Uint8List? bytes,
    Directory? root,
    bool overwrite = true,
  }) async {
    final file = File(absolutePath(relativePath, root: root));
    await file.parent.create(recursive: true);
    if (overwrite) {
      await file.writeAsBytes(
        bytes ?? testBytes(length, seed: seed),
        flush: true,
      );
    }
    return file;
  }

  Future<void> dispose() async {
    await store.close();
    try {
      await tempDir.delete(recursive: true);
    } on FileSystemException {
      // Best-effort cleanup of the temporary fixture.
    }
  }
}

Future<LibraryFixture> createLibraryFixture({bool inMemory = true}) async {
  configureSqliteForTests();
  final tempDir = Directory.systemTemp.createTempSync('pc_core_library_test_');
  final rootDir = Directory(p.join(tempDir.path, 'music'))
    ..createSync(recursive: true);
  final secondRootDir = Directory(p.join(tempDir.path, 'music2'))
    ..createSync(recursive: true);
  final coverDir = Directory(p.join(tempDir.path, 'covers'));
  final databasePath = p.join(tempDir.path, 'library.sqlite');

  final store = inMemory
      ? await LibraryStore.openInMemory(coverCacheDir: coverDir.path)
      : await LibraryStore.open(
          databasePath: databasePath,
          coverCacheDir: coverDir.path,
        );
  final fixture = LibraryFixture._(
    tempDir: tempDir,
    rootDir: rootDir,
    secondRootDir: secondRootDir,
    coverDir: coverDir,
    databasePath: databasePath,
    store: store,
  );
  addTearDown(fixture.dispose);
  return fixture;
}

/// Fake metadata reader keyed by path relative to [rootDir].
class FakeMetadataReader {
  FakeMetadataReader(
    this.rootDir, {
    Map<String, AudioMetadata>? metadata,
    Set<String>? failing,
    this.failureMessage = 'metadata failure',
  }) : metadata = metadata ?? <String, AudioMetadata>{},
       failing = failing ?? <String>{};

  final Directory rootDir;
  final Map<String, AudioMetadata> metadata;
  final Set<String> failing;
  final List<String> calls = <String>[];
  final List<bool> includeCoverFlags = <bool>[];
  String failureMessage;

  int get callCount => calls.length;

  String relativeOf(String absolutePath) =>
      p.split(p.relative(absolutePath, from: rootDir.path)).join('/');

  Future<AudioMetadata> call(
    String absolutePath, {
    required bool includeCover,
  }) async {
    final relative = relativeOf(absolutePath);
    calls.add(relative);
    includeCoverFlags.add(includeCover);
    if (failing.contains(relative)) {
      throw StateError(failureMessage);
    }
    return metadata[relative] ?? AudioMetadata(title: 'Title $relative');
  }
}
