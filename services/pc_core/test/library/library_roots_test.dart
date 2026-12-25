import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import '../support/sqlite_test_setup.dart';
import 'library_test_utils.dart';

Matcher _libraryError(LibraryErrorCode code) =>
    isA<LibraryException>().having((error) => error.code, 'code', code);

void main() {
  configureSqliteForTests();

  test('addRoot normalizes the path and does not auto-scan', () async {
    final f = await createLibraryFixture();
    await f.writeAudio('song.mp3', length: 10);

    final messy =
        '${f.rootDir.path}${Platform.pathSeparator}.${Platform.pathSeparator}';
    final root = await f.store.addRoot(messy);

    expect(root.id, matches(uuidV4Pattern));
    expect(root.path, p.normalize(p.absolute(f.rootDir.path)));
    expect(root.lastScanAt, isNull);
    expect(root.createdAt.isUtc, isTrue);

    final roots = await f.store.listRoots();
    expect(roots, hasLength(1));
    expect(roots.single.id, root.id);
    expect(roots.single.path, root.path);

    // No scanning happens on addRoot, and no watcher picks up files later.
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(await f.store.listTracks(), isEmpty);
    expect(await f.store.listScanRuns(), isEmpty);
  });

  test('addRoot rejects missing, empty, and non-directory paths', () async {
    final f = await createLibraryFixture();
    final file = await f.writeAudio('not-a-dir.mp3', length: 4);

    await expectLater(
      f.store.addRoot(''),
      throwsA(_libraryError(LibraryErrorCode.invalidRootPath)),
    );
    await expectLater(
      f.store.addRoot('   '),
      throwsA(_libraryError(LibraryErrorCode.invalidRootPath)),
    );
    await expectLater(
      f.store.addRoot(p.join(f.tempDir.path, 'does-not-exist')),
      throwsA(_libraryError(LibraryErrorCode.invalidRootPath)),
    );
    await expectLater(
      f.store.addRoot(file.path),
      throwsA(_libraryError(LibraryErrorCode.invalidRootPath)),
    );
    expect(await f.store.listRoots(), isEmpty);
  });

  test('addRoot rejects duplicates including trailing separators', () async {
    final f = await createLibraryFixture();
    final root = await f.store.addRoot(f.rootDir.path);

    final duplicates = <String>[
      f.rootDir.path,
      '${f.rootDir.path}${Platform.pathSeparator}',
      '${f.rootDir.path}${Platform.pathSeparator}.${Platform.pathSeparator}',
    ];
    for (final duplicate in duplicates) {
      await expectLater(
        f.store.addRoot(duplicate),
        throwsA(_libraryError(LibraryErrorCode.duplicateRoot)),
        reason: duplicate,
      );
    }
    final roots = await f.store.listRoots();
    expect(roots, hasLength(1));
    expect(roots.single.id, root.id);
  });

  test('addRoot rejects nested roots in both directions', () async {
    final insideFirst = await createLibraryFixture();
    final childDir = Directory(p.join(insideFirst.rootDir.path, 'child'))
      ..createSync();
    await insideFirst.store.addRoot(insideFirst.rootDir.path);
    await expectLater(
      insideFirst.store.addRoot(childDir.path),
      throwsA(_libraryError(LibraryErrorCode.nestedRoot)),
    );
    expect(await insideFirst.store.listRoots(), hasLength(1));

    final ancestorLast = await createLibraryFixture();
    final childDir2 = Directory(p.join(ancestorLast.rootDir.path, 'child'))
      ..createSync();
    await ancestorLast.store.addRoot(childDir2.path);
    await expectLater(
      ancestorLast.store.addRoot(ancestorLast.rootDir.path),
      throwsA(_libraryError(LibraryErrorCode.nestedRoot)),
    );
    final roots = await ancestorLast.store.listRoots();
    expect(roots, hasLength(1));
    expect(roots.single.path, p.normalize(p.absolute(childDir2.path)));
  });

  test('addRoot compares roots case-insensitively on Windows', () async {
    if (!Platform.isWindows) {
      markTestSkipped('Windows-only case-insensitive root comparison');
      return;
    }

    final duplicateFixture = await createLibraryFixture();
    await duplicateFixture.store.addRoot(duplicateFixture.rootDir.path);
    await expectLater(
      duplicateFixture.store.addRoot(
        duplicateFixture.rootDir.path.toUpperCase(),
      ),
      throwsA(_libraryError(LibraryErrorCode.duplicateRoot)),
    );

    final nestedFixture = await createLibraryFixture();
    final childDir = Directory(p.join(nestedFixture.rootDir.path, 'Child'))
      ..createSync();
    await nestedFixture.store.addRoot(nestedFixture.rootDir.path);
    await expectLater(
      nestedFixture.store.addRoot(childDir.path.toUpperCase()),
      throwsA(_libraryError(LibraryErrorCode.nestedRoot)),
    );

    final ancestorFixture = await createLibraryFixture();
    final childDir2 = Directory(p.join(ancestorFixture.rootDir.path, 'Child'))
      ..createSync();
    await ancestorFixture.store.addRoot(childDir2.path);
    await expectLater(
      ancestorFixture.store.addRoot(ancestorFixture.rootDir.path.toUpperCase()),
      throwsA(_libraryError(LibraryErrorCode.nestedRoot)),
    );
  });

  test('lists non-nested roots ordered by normalized path', () async {
    final f = await createLibraryFixture();
    final first = await f.addRoot();
    final second = await f.addSecondRoot();

    final roots = await f.store.listRoots();
    expect(roots.map((root) => root.id).toList(), <String>[
      first.id,
      second.id,
    ]);
    expect(roots.map((root) => root.path).toList(), <String>[
      p.normalize(p.absolute(f.rootDir.path)),
      p.normalize(p.absolute(f.secondRootDir.path)),
    ]);
  });

  test('rescanRoot rejects an unknown root id without writing a run', () async {
    final f = await createLibraryFixture();
    final reader = FakeMetadataReader(f.rootDir);

    await expectLater(
      f.store.rescanRoot('missing-root-id', reader.call),
      throwsA(_libraryError(LibraryErrorCode.rootNotFound)),
    );
    expect(await f.store.listScanRuns(), isEmpty);
    expect(reader.callCount, 0);
  });

  test('an unavailable root records a failed run and throws', () async {
    final f = await createLibraryFixture();
    final root = await f.addRoot();
    await f.rootDir.delete(recursive: true);
    final reader = FakeMetadataReader(f.rootDir);

    await expectLater(
      f.store.rescanRoot(root.id, reader.call),
      throwsA(_libraryError(LibraryErrorCode.rootUnavailable)),
    );

    final runs = await f.store.listScanRuns();
    expect(runs, hasLength(1));
    final run = runs.single;
    expect(run.rootId, root.id);
    expect(run.errors, 1);
    expect(run.added, 0);
    expect(run.updated, 0);
    expect(run.unchanged, 0);
    expect(run.missing, 0);
    expect(run.errorText, isNotNull);
    expect(run.errorText, isNotEmpty);
    expect(run.finishedAt.isBefore(run.startedAt), isFalse);
    expect(reader.callCount, 0);
    expect((await f.store.listRoots()).single.lastScanAt, isNull);
  });
}
