import 'dart:io';
import 'dart:isolate';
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

/// Base directory for tests that create real directories which later go
/// through upload-directory validation.
///
/// The default OS temp folder on Windows is under
/// `C:\Users\<name>\AppData\Local\Temp`, which the production upload guard
/// intentionally rejects as AppData. Such tests must not rely on TEMP being
/// redirected. By default they use `<package>/.dart_tool/pm_test_tmp` (inside
/// the writable repository checkout, outside protected Windows locations).
/// Set `PM_TEST_TMP` to an explicit safe writable directory to override it.
Future<Directory> safeTestTempBase() async {
  final override = Platform.environment['PM_TEST_TMP']?.trim();
  if (override != null && override.isNotEmpty) {
    final directory = Directory(p.normalize(p.absolute(override)));
    await directory.create(recursive: true);
    return directory;
  }
  Directory? base;
  try {
    final packageUri = await Isolate.resolvePackageUri(
      Uri.parse('package:pc_core/pc_core.dart'),
    );
    if (packageUri != null && packageUri.scheme == 'file') {
      final packageRoot = Directory(
        p.dirname(p.dirname(packageUri.toFilePath())),
      );
      base = Directory(p.join(packageRoot.path, '.dart_tool', 'pm_test_tmp'));
    }
  } catch (_) {
    base = null;
  }
  base ??= Directory(
    p.join(Directory.current.path, '.dart_tool', 'pm_test_tmp'),
  );
  await base.create(recursive: true);
  return base;
}

/// Creates a unique temporary directory under [safeTestTempBase].
Future<Directory> createSafeTestTempDirectory(String prefix) async {
  final base = await safeTestTempBase();
  return base.createTempSync(prefix);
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

Future<LibraryFixture> createLibraryFixture({
  bool inMemory = true,
  UploadPlatform? uploadPlatform,
  UploadWriteProbe? uploadWriteProbe,
  Map<String, String>? uploadEnvironment,
}) async {
  configureSqliteForTests();
  final tempDir = await createSafeTestTempDirectory('pc_core_library_test_');
  final rootDir = Directory(p.join(tempDir.path, 'music'))
    ..createSync(recursive: true);
  final secondRootDir = Directory(p.join(tempDir.path, 'music2'))
    ..createSync(recursive: true);
  final coverDir = Directory(p.join(tempDir.path, 'covers'));
  final databasePath = p.join(tempDir.path, 'library.sqlite');

  final store = inMemory
      ? await LibraryStore.openInMemory(
          coverCacheDir: coverDir.path,
          uploadPlatform: uploadPlatform,
          uploadWriteProbe: uploadWriteProbe,
          uploadEnvironment: uploadEnvironment,
        )
      : await LibraryStore.open(
          databasePath: databasePath,
          coverCacheDir: coverDir.path,
          uploadPlatform: uploadPlatform,
          uploadWriteProbe: uploadWriteProbe,
          uploadEnvironment: uploadEnvironment,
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
