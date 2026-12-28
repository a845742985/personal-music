import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import '../library/library_test_utils.dart';
import 'upload_test_utils.dart';

void main() {
  test(
    'validateUploadDir needs a platform; saveUploadDir persists insideRoot settings',
    () async {
      final f = await createLibraryFixture();
      final root = await f.addRoot();
      expect(root.kind, libraryRootKindMusic);
      expect((await f.store.getRoot(root.id))!.kind, libraryRootKindMusic);
      expect(await f.store.getRoot('missing-root'), isNull);
      await expectLater(
        f.store.validateUploadDir(f.rootDir.path),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        f.store.saveUploadDir(f.rootDir.path),
        throwsA(isA<StateError>()),
      );
      expect(await f.store.getUploadSettings(), isNull);

      final platform = FakeUploadPlatform()
        ..addDirectory(f.rootDir.path)
        ..addDirectory(p.join(f.rootDir.path, 'Uploads'))
        ..addDirectory(p.join(f.rootDir.path, 'Music'));
      final writeProbe = RecordingWriteProbe();
      final env = testUploadEnvironment();
      final uploadsPath = p.join(f.rootDir.path, 'Uploads');
      final validated = await f.store.validateUploadDir(
        uploadsPath,
        platform: platform,
        writeProbe: writeProbe.call,
        environment: env,
      );
      expect(validated.error, isNull);
      expect(validated.kind, UploadDirKind.insideRoot);
      expect(validated.rootId, root.id);
      expect(validated.relativeDir, 'Uploads');
      expect(writeProbe.calls, <String>[normalizeUploadDirPath(uploadsPath)]);
      // Validation alone writes nothing.
      expect(await f.store.getUploadSettings(), isNull);

      final t1 = DateTime.utc(2027, 1, 1, 0, 0, 30);
      final saved = await f.store.saveUploadDir(
        uploadsPath,
        platform: platform,
        writeProbe: writeProbe.call,
        environment: env,
        now: t1,
      );
      expect(saved.error, isNull);
      expect(saved.kind, UploadDirKind.insideRoot);
      expect(saved.rootId, root.id);
      var settings = await f.store.getUploadSettings();
      expect(settings, isNotNull);
      expect(settings!.rootId, root.id);
      expect(settings.relDir, 'Uploads');
      expect(settings.createdAt, t1);
      expect(settings.updatedAt, t1);
      expect(
        await f.store.resolveUploadDirPath(
          platform: platform,
          environment: env,
        ),
        p.join(f.rootDir.path, 'Uploads'),
      );
      expect((await f.store.listRoots()), hasLength(1));

      // Changing the directory replaces the single settings row; created_at is
      // preserved and updated_at moves. The old directory/root is untouched.
      final t2 = DateTime.utc(2027, 1, 1, 0, 1);
      final musicPath = p.join(f.rootDir.path, 'Music');
      final changed = await f.store.saveUploadDir(
        musicPath,
        platform: platform,
        writeProbe: writeProbe.call,
        environment: env,
        now: t2,
      );
      expect(changed.kind, UploadDirKind.insideRoot);
      expect(changed.relativeDir, 'Music');
      settings = await f.store.getUploadSettings();
      expect(settings!.rootId, root.id);
      expect(settings.relDir, 'Music');
      expect(settings.createdAt, t1);
      expect(settings.updatedAt, t2);
      expect(
        await f.store.resolveUploadDirPath(
          platform: platform,
          environment: env,
        ),
        musicPath,
      );
      expect((await f.store.listRoots()).single.id, root.id);

      // Validation failures return an error plan and do not touch settings.
      final missing = await f.store.saveUploadDir(
        p.join(f.rootDir.path, 'Missing'),
        platform: platform,
        writeProbe: writeProbe.call,
        environment: env,
        now: DateTime.utc(2027, 2),
      );
      expect(missing.error, UploadDirError.notExists);
      expect((await f.store.getUploadSettings())!.relDir, 'Music');
    },
  );

  test(
    'saveUploadDir creates a kind=upload root and reuses it deterministically',
    () async {
      final f = await createLibraryFixture();
      final root = await f.addRoot();
      await f.writeAudio('existing.mp3', length: 8);
      final newRootPath = p.join(f.tempDir.path, 'new-uploads');
      final nestedPath = p.join(newRootPath, 'nested');
      final platform = FakeUploadPlatform()
        ..addDirectory(f.rootDir.path)
        ..addDirectory(newRootPath)
        ..addDirectory(nestedPath);
      final writeProbe = RecordingWriteProbe();
      final env = testUploadEnvironment();

      final planned = await f.store.validateUploadDir(
        newRootPath,
        platform: platform,
        writeProbe: writeProbe.call,
        environment: env,
      );
      expect(planned.error, isNull);
      expect(planned.kind, UploadDirKind.newRoot);
      expect(planned.rootId, isNull);
      expect(planned.relativeDir, '');
      expect((await f.store.listRoots()).map((r) => r.id), <String>[root.id]);
      expect(await f.store.getUploadSettings(), isNull);

      final t1 = DateTime.utc(2027, 3, 1, 12);
      final saved = await f.store.saveUploadDir(
        newRootPath,
        platform: platform,
        writeProbe: writeProbe.call,
        environment: env,
        now: t1,
      );
      expect(saved.error, isNull);
      expect(saved.kind, UploadDirKind.newRoot);
      expect(saved.rootId, matches(uuidV4Pattern));
      expect(saved.relativeDir, '');
      final roots = await f.store.listRoots();
      expect(roots, hasLength(2));
      final uploadRoot = roots.singleWhere((r) => r.id == saved.rootId);
      expect(uploadRoot.kind, libraryRootKindUpload);
      expect(uploadRoot.path, normalizeUploadDirPath(newRootPath));
      expect(uploadRoot.createdAt, t1);
      expect(uploadRoot.lastScanAt, isNull);
      expect(
        roots.singleWhere((r) => r.id == root.id).kind,
        libraryRootKindMusic,
      );
      final settings = await f.store.getUploadSettings();
      expect(settings!.rootId, uploadRoot.id);
      expect(settings.relDir, '');
      expect(settings.createdAt, t1);

      // Saving the same path again reuses the upload root (insideRoot) and
      // creates no second root; created_at stays.
      final t2 = DateTime.utc(2027, 3, 1, 12, 1);
      final again = await f.store.saveUploadDir(
        newRootPath,
        platform: platform,
        writeProbe: writeProbe.call,
        environment: env,
        now: t2,
      );
      expect(again.kind, UploadDirKind.insideRoot);
      expect(again.rootId, uploadRoot.id);
      expect(again.relativeDir, '');
      expect((await f.store.listRoots()), hasLength(2));
      final afterAgain = await f.store.getUploadSettings();
      expect(afterAgain!.rootId, uploadRoot.id);
      expect(afterAgain.createdAt, t1);
      expect(afterAgain.updatedAt, t2);

      // Subdirectories of the new upload root are insideRoot.
      final nested = await f.store.saveUploadDir(
        nestedPath,
        platform: platform,
        writeProbe: writeProbe.call,
        environment: env,
        now: DateTime.utc(2027, 3, 1, 12, 2),
      );
      expect(nested.kind, UploadDirKind.insideRoot);
      expect(nested.rootId, uploadRoot.id);
      expect(nested.relativeDir, 'nested');
      // The original music root remains registered and the existing file was
      // neither moved nor scanned.
      final finalRoots = await f.store.listRoots();
      expect(finalRoots, hasLength(2));
      expect(finalRoots.any((r) => r.id == root.id), isTrue);
      expect(await f.store.listTracks(), isEmpty);
      expect(
        await File(p.join(f.rootDir.path, 'existing.mp3')).exists(),
        isTrue,
      );
    },
  );

  test(
    'saveUploadDir rejects ancestor and invalid candidates without writing',
    () async {
      final f = await createLibraryFixture();
      final root = await f.addRoot();
      final platform = FakeUploadPlatform()
        ..addDirectory(f.rootDir.path)
        ..addDirectory(f.tempDir.path);
      final writeProbe = RecordingWriteProbe();
      final env = testUploadEnvironment();

      final ancestor = await f.store.saveUploadDir(
        f.tempDir.path,
        platform: platform,
        writeProbe: writeProbe.call,
        environment: env,
      );
      expect(ancestor.error, UploadDirError.ancestorOfRoot);
      expect(ancestor.kind, isNull);
      expect(writeProbe.calls, isEmpty);
      expect((await f.store.listRoots()).map((r) => r.id), <String>[root.id]);
      expect(await f.store.getUploadSettings(), isNull);

      final invalid = await f.store.saveUploadDir(
        r'relative\path',
        platform: platform,
        writeProbe: writeProbe.call,
        environment: env,
      );
      expect(invalid.error, UploadDirError.invalidPath);
      expect(writeProbe.calls, isEmpty);
      expect((await f.store.listRoots()), hasLength(1));
      expect(await f.store.getUploadSettings(), isNull);
    },
  );

  test(
    'resolveUploadDirPath and resolveDefaultUploadDir do not create roots or directories',
    () async {
      final f = await createLibraryFixture();
      final platform = FakeUploadPlatform()..musicDirectory = r'D:\KnownMusic';
      final env = testUploadEnvironment(userProfile: r'D:\Profiles\alice');

      final defaultDir = await f.store.resolveDefaultUploadDir(
        platform: platform,
        environment: env,
      );
      expect(defaultDir, isNotNull);
      expect(defaultDir!.path, r'D:\KnownMusic\personal-music\Uploads');
      expect(defaultDir.needsNewRoot, isTrue);
      expect(defaultDir.rootId, isNull);
      expect(defaultDir.rootPath, isNull);
      expect(defaultDir.relDir, '');
      expect(
        await f.store.resolveUploadDirPath(
          platform: platform,
          environment: env,
        ),
        r'D:\KnownMusic\personal-music\Uploads',
      );
      expect(await f.store.listRoots(), isEmpty);
      expect(await f.store.getUploadSettings(), isNull);

      // Fallback to %USERPROFILE%\Music when the known music directory is absent.
      platform.musicDirectory = null;
      final profileFallback = await f.store.resolveDefaultUploadDir(
        platform: platform,
        environment: env,
      );
      expect(
        profileFallback!.path,
        r'D:\Profiles\alice\Music\personal-music\Uploads',
      );
      expect(profileFallback.needsNewRoot, isTrue);

      // No platform and no roots: env USERPROFILE still supplies the fallback.
      expect(
        await f.store.resolveUploadDirPath(environment: env),
        r'D:\Profiles\alice\Music\personal-music\Uploads',
      );
      // With an empty environment nothing can be resolved.
      final unresolved = await f.store.resolveDefaultUploadDir(
        environment: <String, String>{},
      );
      expect(unresolved, isNull);
      expect(
        await f.store.resolveUploadDirPath(environment: <String, String>{}),
        isNull,
      );
      expect(await f.store.listRoots(), isEmpty);
    },
  );

  test(
    'default resolution prefers the earliest music root over earlier upload roots',
    () async {
      final f = await createLibraryFixture();
      final root = await f.addRoot();
      final oldUploadRootPath = p.join(f.tempDir.path, 'old-uploads');
      final platform = FakeUploadPlatform()
        ..addDirectory(f.rootDir.path)
        ..addDirectory(oldUploadRootPath);
      final env = testUploadEnvironment();
      final created = await f.store.saveUploadDir(
        oldUploadRootPath,
        platform: platform,
        writeProbe: RecordingWriteProbe().call,
        environment: env,
        now: DateTime.utc(2020),
      );
      expect(created.kind, UploadDirKind.newRoot);

      final defaultDir = await f.store.resolveDefaultUploadDir(
        environment: env,
      );
      expect(defaultDir, isNotNull);
      expect(defaultDir!.rootId, root.id);
      expect(defaultDir.rootPath, root.path);
      expect(defaultDir.relDir, 'Uploads');
      expect(defaultDir.needsNewRoot, isFalse);
      expect(defaultDir.path, joinUploadDirPath(root.path, 'Uploads'));

      // With only upload roots, the earliest-created (created_at, id) root wins.
      final f2 = await createLibraryFixture();
      final firstPath = p.join(f2.tempDir.path, 'first-uploads');
      final secondPath = p.join(f2.tempDir.path, 'second-uploads');
      final platform2 = FakeUploadPlatform()
        ..addDirectory(firstPath)
        ..addDirectory(secondPath);
      final first = await f2.store.saveUploadDir(
        firstPath,
        platform: platform2,
        writeProbe: RecordingWriteProbe().call,
        environment: env,
        now: DateTime.utc(2020),
      );
      final second = await f2.store.saveUploadDir(
        secondPath,
        platform: platform2,
        writeProbe: RecordingWriteProbe().call,
        environment: env,
        now: DateTime.utc(2021),
      );
      expect(first.kind, UploadDirKind.newRoot);
      expect(second.kind, UploadDirKind.newRoot);
      final onlyUpload = await f2.store.resolveDefaultUploadDir(
        environment: env,
      );
      expect(onlyUpload!.rootId, first.rootId);
      expect(onlyUpload.relDir, 'Uploads');
      expect(onlyUpload.path, joinUploadDirPath(firstPath, 'Uploads'));
    },
  );

  test(
    'explicit settings drive resolveUploadDirPath while default resolution ignores them',
    () async {
      final f = await createLibraryFixture();
      final root = await f.addRoot();
      final platform = FakeUploadPlatform()
        ..addDirectory(f.rootDir.path)
        ..addDirectory(p.join(f.rootDir.path, 'Other'));
      final env = testUploadEnvironment();
      final saved = await f.store.saveUploadDir(
        p.join(f.rootDir.path, 'Other'),
        platform: platform,
        writeProbe: RecordingWriteProbe().call,
        environment: env,
        now: DateTime.utc(2027),
      );
      expect(saved.kind, UploadDirKind.insideRoot);
      expect(
        await f.store.resolveUploadDirPath(environment: env),
        p.join(f.rootDir.path, 'Other'),
      );
      final defaultDir = await f.store.resolveDefaultUploadDir(
        environment: env,
      );
      expect(defaultDir!.relDir, 'Uploads');
      expect(defaultDir.path, p.join(f.rootDir.path, 'Uploads'));

      // An explicit settings argument overrides the stored row for display.
      final manual = UploadSettingsRecord(
        rootId: root.id,
        relDir: 'Manual/Sub',
        createdAt: DateTime.utc(2027),
        updatedAt: DateTime.utc(2027),
      );
      expect(
        await f.store.resolveUploadDirPath(settings: manual, environment: env),
        p.join(f.rootDir.path, 'Manual', 'Sub'),
      );
    },
  );

  test(
    'ensureDefaultUploadDir creates Uploads under the earliest root and saves settings',
    () async {
      final f = await createLibraryFixture();
      final root = await f.addRoot();
      final platform = TestFsUploadPlatform();
      final env = testUploadEnvironment(
        userProfile: p.join(f.tempDir.path, 'profile'),
      );
      final uploadsPath = p.join(f.rootDir.path, 'Uploads');
      expect(Directory(uploadsPath).existsSync(), isFalse);

      final plan = await f.store.ensureDefaultUploadDir(
        platform: platform,
        environment: env,
        now: DateTime.utc(2027, 4, 1),
      );
      expect(plan.error, isNull);
      expect(plan.kind, UploadDirKind.insideRoot);
      expect(plan.rootId, root.id);
      expect(plan.relativeDir, 'Uploads');
      expect(plan.canonicalPath, p.join(f.rootDir.path, 'Uploads'));
      expect(Directory(uploadsPath).existsSync(), isTrue);
      expect(Directory(uploadsPath).listSync(), isEmpty);
      final settings = await f.store.getUploadSettings();
      expect(settings!.rootId, root.id);
      expect(settings.relDir, 'Uploads');
      expect(settings.createdAt, DateTime.utc(2027, 4, 1));
      final roots = await f.store.listRoots();
      expect(roots, hasLength(1));
      expect(roots.single.kind, libraryRootKindMusic);

      // Repeated calls reuse the saved settings and create no new root.
      final again = await f.store.ensureDefaultUploadDir(
        platform: platform,
        environment: env,
        now: DateTime.utc(2027, 4, 2),
      );
      expect(again.error, isNull);
      expect(again.kind, UploadDirKind.insideRoot);
      expect(again.rootId, root.id);
      expect((await f.store.listRoots()), hasLength(1));
      expect(
        (await f.store.getUploadSettings())!.updatedAt,
        settings.updatedAt,
      );
    },
  );

  test(
    'ensureDefaultUploadDir registers a new upload root when no roots exist',
    () async {
      final f = await createLibraryFixture();
      final platform = TestFsUploadPlatform();
      final knownMusic = p.join(f.tempDir.path, 'KnownMusic');
      platform.musicDirectory = knownMusic;
      final env = testUploadEnvironment(
        userProfile: p.join(f.tempDir.path, 'profile'),
      );
      final expectedPath = joinUploadDirPath(
        joinUploadDirPath(knownMusic, 'personal-music'),
        'Uploads',
      );
      // Resolution is read-only: the default candidate is not created yet.
      final defaultDir = await f.store.resolveDefaultUploadDir(
        platform: platform,
        environment: env,
      );
      expect(defaultDir!.path, expectedPath);
      expect(defaultDir.needsNewRoot, isTrue);
      expect(Directory(expectedPath).existsSync(), isFalse);

      final plan = await f.store.ensureDefaultUploadDir(
        platform: platform,
        environment: env,
        now: DateTime.utc(2027, 5, 1),
      );
      expect(plan.error, isNull);
      expect(plan.kind, UploadDirKind.newRoot);
      expect(plan.rootId, matches(uuidV4Pattern));
      expect(plan.relativeDir, '');
      expect(plan.canonicalPath.toLowerCase(), expectedPath.toLowerCase());
      expect(Directory(expectedPath).existsSync(), isTrue);
      final roots = await f.store.listRoots();
      expect(roots, hasLength(1));
      expect(roots.single.id, plan.rootId);
      expect(roots.single.kind, libraryRootKindUpload);
      expect(roots.single.path.toLowerCase(), expectedPath.toLowerCase());
      final settings = await f.store.getUploadSettings();
      expect(settings!.rootId, plan.rootId);
      expect(settings.relDir, '');
      expect(
        await f.store.resolveUploadDirPath(environment: env),
        joinUploadDirPath(roots.single.path, ''),
      );

      final again = await f.store.ensureDefaultUploadDir(
        platform: platform,
        environment: env,
        now: DateTime.utc(2027, 5, 2),
      );
      expect(again.error, isNull);
      expect(again.kind, UploadDirKind.insideRoot);
      expect(again.rootId, plan.rootId);
      expect(again.relativeDir, '');
      expect((await f.store.listRoots()), hasLength(1));

      // Fallback: knownMusicDirectory unavailable -> %USERPROFILE%\Music.
      final f2 = await createLibraryFixture();
      final platform2 = TestFsUploadPlatform()..musicDirectory = null;
      final profileDir = p.join(f2.tempDir.path, 'profile');
      final fallbackEnv = testUploadEnvironment(userProfile: profileDir);
      final fallbackPlan = await f2.store.ensureDefaultUploadDir(
        platform: platform2,
        environment: fallbackEnv,
        now: DateTime.utc(2027, 5, 3),
      );
      expect(fallbackPlan.error, isNull);
      expect(fallbackPlan.kind, UploadDirKind.newRoot);
      final expectedFallback = joinUploadDirPath(
        joinUploadDirPath(
          joinUploadDirPath(profileDir, 'Music'),
          'personal-music',
        ),
        'Uploads',
      );
      expect(
        fallbackPlan.canonicalPath.toLowerCase(),
        expectedFallback.toLowerCase(),
      );
      expect(Directory(expectedFallback).existsSync(), isTrue);
      expect((await f2.store.listRoots()).single.kind, libraryRootKindUpload);
    },
  );

  test(
    'ensureDefaultUploadDir never creates or falls back for invalid explicit settings',
    () async {
      final f = await createLibraryFixture();
      final root = await f.addRoot();
      final platform = TestFsUploadPlatform();
      final env = testUploadEnvironment(
        userProfile: p.join(f.tempDir.path, 'profile'),
      );
      final savedDir = Directory(p.join(f.rootDir.path, 'SavedUploads'))
        ..createSync(recursive: true);
      final saved = await f.store.saveUploadDir(
        savedDir.path,
        platform: platform,
        environment: env,
        now: DateTime.utc(2027, 6, 1),
      );
      expect(saved.error, isNull);
      expect(saved.kind, UploadDirKind.insideRoot);
      expect(saved.relativeDir, 'SavedUploads');

      await savedDir.delete(recursive: true);
      final plan = await f.store.ensureDefaultUploadDir(
        platform: platform,
        environment: env,
        now: DateTime.utc(2027, 6, 2),
      );
      expect(plan.error, UploadDirError.notExists);
      expect(plan.kind, isNull);
      expect(Directory(savedDir.path).existsSync(), isFalse);
      expect(
        Directory(p.join(f.rootDir.path, 'Uploads')).existsSync(),
        isFalse,
      );
      final settings = await f.store.getUploadSettings();
      expect(settings!.rootId, root.id);
      expect(settings.relDir, 'SavedUploads');
      expect(settings.createdAt, DateTime.utc(2027, 6, 1));
      expect((await f.store.listRoots()), hasLength(1));
    },
  );

  test(
    'ensureDefaultUploadDir reports missing writable default locations as noPermission',
    () async {
      final f = await createLibraryFixture();
      final platform = FakeUploadPlatform()..musicDirectory = null;
      final emptyEnv = testUploadEnvironment(userProfile: '');
      final plan = await f.store.ensureDefaultUploadDir(
        platform: platform,
        environment: emptyEnv,
      );
      expect(plan.error, UploadDirError.notExists);
      expect(await f.store.listRoots(), isEmpty);
      expect(await f.store.getUploadSettings(), isNull);

      // knownMusicDirectory points at a regular file, so creating the default
      // tree fails and maps to noPermission without writing a root.
      final blocked = p.join(f.tempDir.path, 'blocked');
      await File(blocked).writeAsBytes(const <int>[1, 2, 3]);
      final platform2 = TestFsUploadPlatform()..musicDirectory = blocked;
      final plan2 = await f.store.ensureDefaultUploadDir(
        platform: platform2,
        environment: emptyEnv,
      );
      expect(plan2.error, UploadDirError.noPermission);
      expect(await f.store.listRoots(), isEmpty);
      expect(await f.store.getUploadSettings(), isNull);
    },
  );
}
