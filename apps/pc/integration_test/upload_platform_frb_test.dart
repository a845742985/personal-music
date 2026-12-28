// PC9 FRB bridge integration test: real Rust/FRB calls for `pm_audio::fs_ops`,
// `pm_audio::upload_probe` and `pm_audio::hash` through the generated bindings
// and `FrbUploadPlatform`. Uses real temporary files/directories under D:\ and
// cleans them up; never touches a real music library.
//
// Run from the subst drive, e.g.:
//   flutter test integration_test\upload_platform_frb_test.dart -d windows --no-pub

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/src/rust/api/fs_ops.dart' as frb_fs;
import 'package:personal_music_pc/src/rust/api/upload.dart' as frb_upload;
import 'package:personal_music_pc/src/rust/frb_generated.dart';
import 'package:personal_music_pc/upload/upload_platform_frb.dart';

/// SHA-256 of the ASCII bytes `abc`.
const String _abcSha256 =
    'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';

/// `fixtures/audio/manifest.json` digest for `tone_44100_stereo.flac`.
const String _flacSha256 =
    'ca2def8721f9499f286813fa9732579d46dbbcdd60d53ba5ad0a1e440252aedf';

Directory _findRepoRoot() {
  var dir = Directory.current;
  for (var i = 0; i < 10; i++) {
    final marker = File(p.join(dir.path, 'fixtures', 'audio', 'manifest.json'));
    final crate = Directory(p.join(dir.path, 'native', 'rust_core'));
    if (marker.existsSync() && crate.existsSync()) return dir;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError('repo root with fixtures/audio not found');
}

/// Creates a unique temporary directory, preferring D:\ (task requirement),
/// then falling back to the project build temp dir. In sandboxed shells the
/// Windows test app may only be allowed to write inside the project; every
/// base is tried in order. Override the first base with
/// `PM_PC9_FRB_TEST_TMP`.
Future<Directory> _createTempDir(String prefix) async {
  final override = Platform.environment['PM_PC9_FRB_TEST_TMP']?.trim();
  final bases = <String>[
    if (override != null && override.isNotEmpty) override,
    r'D:\toolchains\cache\pm9-frb-test-tmp',
    r'D:\pc9-frb-test-tmp',
    p.join(Directory.current.path, 'build', 'pm-test-tmp'),
  ];
  for (final base in bases) {
    try {
      final baseDir = Directory(base);
      if (!baseDir.existsSync()) await baseDir.create(recursive: true);
      return await baseDir.createTemp(prefix);
    } on FileSystemException {
      // Not writable from this process (for example a sandboxed test app).
    }
  }
  throw StateError('no writable temp base among: ${bases.join(', ')}');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await RustLib.init();
    final d = Directory(r'D:\').existsSync();
    final e = Directory(r'E:\').existsSync();
    // ignore: avoid_print
    print('FRB_TEST_DRIVES=D:$d E:$e');
  });

  testWidgets(
    'FRB probeDirectory: fixed/canonical/free space and error mapping',
    (WidgetTester tester) async {
      const UploadPlatform platform = FrbUploadPlatform();
      final base = await _createTempDir('pm9-frb-probe-');
      addTearDown(() async {
        if (base.existsSync()) await base.delete(recursive: true);
      });
      // ignore: avoid_print
      print('FRB_TEST_TMP_ROOT=${p.rootPrefix(base.path)}');
      final dir = Directory(p.join(base.path, '音乐 library'));
      await dir.create(recursive: true);

      final probe = await platform.probeDirectory(dir.path);
      final canonical = probe.canonicalPath;
      expect(p.isAbsolute(canonical), isTrue);
      expect(canonical.startsWith(r'\\?\'), isFalse);
      // The canonical path must resolve to the same directory; on a real fixed
      // drive it is also the same text (a subst/mapped path resolves to its
      // target volume path instead).
      expect(
        await platform.fileIdentity(canonical),
        await platform.fileIdentity(dir.path),
      );
      if (p.rootPrefix(dir.path).toLowerCase() == r'd:\') {
        expect(canonical.toLowerCase(), dir.path.toLowerCase());
      }
      expect(probe.driveKind, UploadDriveKind.fixed);
      expect(probe.freeBytes, greaterThan(0));
      expect(probe.isReparsePoint, isFalse);

      // freeBytes works for an existing directory and for a not-yet-created
      // descendant (the adapter walks up to the nearest existing ancestor).
      expect(await platform.freeBytes(dir.path), greaterThan(0));
      expect(
        await platform.freeBytes(p.join(dir.path, 'not-created', 'deeper')),
        greaterThan(0),
      );

      // Missing path -> notFound with a raw Win32 code and no path in the
      // message.
      final missing = p.join(dir.path, 'does-not-exist');
      await expectLater(
        platform.probeDirectory(missing),
        throwsA(
          isA<UploadPlatformException>()
              .having((e) => e.error, 'error', UploadPlatformError.notFound)
              .having((e) => e.osErrorCode, 'osErrorCode', anyOf(2, 3))
              .having(
                (e) => e.message ?? '',
                'message',
                isNot(contains(base.path)),
              )
              .having(
                (e) => e.message ?? '',
                'message',
                isNot(contains(dir.path)),
              ),
        ),
      );

      // Existing regular file -> notDirectory (Win32 267).
      final file = File(p.join(base.path, 'note.txt'))
        ..writeAsStringSync('not a directory');
      await expectLater(
        platform.probeDirectory(file.path),
        throwsA(
          isA<UploadPlatformException>()
              .having((e) => e.error, 'error', UploadPlatformError.notDirectory)
              .having((e) => e.osErrorCode, 'osErrorCode', 267)
              .having(
                (e) => e.message ?? '',
                'message',
                isNot(contains(base.path)),
              ),
        ),
      );

      // Interior NUL is rejected in Rust -> invalidPath (no OS call).
      await expectLater(
        platform.probeDirectory('${dir.path}\u0000bad'),
        throwsA(
          isA<UploadPlatformException>()
              .having((e) => e.error, 'error', UploadPlatformError.invalidPath)
              .having((e) => e.osErrorCode, 'osErrorCode', isNull)
              .having(
                (e) => e.message ?? '',
                'message',
                isNot(contains(dir.path)),
              ),
        ),
      );
    },
  );

  testWidgets('FRB fileIdentity + sha256File over real temporary files', (
    WidgetTester tester,
  ) async {
    const UploadPlatform platform = FrbUploadPlatform();
    final base = await _createTempDir('pm9-frb-files-');
    addTearDown(() async {
      if (base.existsSync()) await base.delete(recursive: true);
    });

    final abc = File(p.join(base.path, 'abc.txt'))..writeAsStringSync('abc');
    final abcDigest = await platform.sha256File(abc.path);
    expect(abcDigest, _abcSha256);
    expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(abcDigest), isTrue);

    // Copied fixture: streaming hash must match the manifest digest, and the
    // 128-bit identity must be lowercase 16/32 hex and stable for one path.
    final root = _findRepoRoot();
    final fixture = File(
      p.join(root.path, 'fixtures', 'audio', 'tone_44100_stereo.flac'),
    );
    final copyA = await fixture.copy(p.join(base.path, 'copy-a.flac'));
    final copyB = await fixture.copy(p.join(base.path, 'copy-b.flac'));
    expect(await platform.sha256File(copyA.path), _flacSha256);

    final identityA = await platform.fileIdentity(copyA.path);
    expect(identityA, isNotNull);
    expect(identityA!.isWellFormed, isTrue);
    expect(
      RegExp(r'^[0-9a-f]{16}$').hasMatch(identityA.volumeSerialHex),
      isTrue,
    );
    expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(identityA.fileIdHex), isTrue);
    expect(await platform.fileIdentity(copyA.path), identityA);
    expect(await platform.fileIdentity(base.path), isNotNull);

    // A copied file is a distinct file identity on the same volume.
    final identityB = await platform.fileIdentity(copyB.path);
    expect(identityB, isNotNull);
    expect(identityB!.volumeSerialHex, identityA.volumeSerialHex);
    expect(identityB.fileIdHex, isNot(identityA.fileIdHex));

    // Missing file identity is null (contract), sha256 throws notFound.
    final missing = p.join(base.path, 'missing.bin');
    expect(await platform.fileIdentity(missing), isNull);
    await expectLater(
      platform.sha256File(missing),
      throwsA(
        isA<UploadPlatformException>()
            .having((e) => e.error, 'error', UploadPlatformError.notFound)
            .having((e) => e.osErrorCode, 'osErrorCode', anyOf(2, 3))
            .having(
              (e) => e.message ?? '',
              'message',
              isNot(contains(base.path)),
            ),
      ),
    );
  });

  testWidgets(
    'FRB moveNoReplace: move, existing target, failed, cross volume',
    (WidgetTester tester) async {
      const UploadPlatform platform = FrbUploadPlatform();
      final base = await _createTempDir('pm9-frb-move-');
      addTearDown(() async {
        if (base.existsSync()) await base.delete(recursive: true);
      });

      final src = File(p.join(base.path, 'source.txt'))
        ..writeAsStringSync('payload');
      final beforeId = await platform.fileIdentity(src.path);
      expect(beforeId, isNotNull);
      final dstPath = p.join(base.path, 'moved.txt');
      final moved = await platform.moveNoReplace(src.path, dstPath);
      expect(moved.status, MoveNoReplaceStatus.moved);
      expect(moved.succeeded, isTrue);
      expect(moved.osErrorCode, isNull);
      expect(src.existsSync(), isFalse);
      expect(File(dstPath).readAsStringSync(), 'payload');
      // Rename preserves the 128-bit identity.
      expect(await platform.fileIdentity(dstPath), beforeId);

      // Existing destination: alreadyExists, source still there, target intact.
      final incoming = File(p.join(base.path, 'incoming.txt'))
        ..writeAsStringSync('source');
      final keep = File(p.join(base.path, 'keep.txt'))
        ..writeAsStringSync('destination');
      final conflict = await platform.moveNoReplace(incoming.path, keep.path);
      expect(conflict.status, MoveNoReplaceStatus.alreadyExists);
      expect(conflict.osErrorCode, isNull);
      expect(incoming.existsSync(), isTrue);
      expect(incoming.readAsStringSync(), 'source');
      expect(keep.readAsStringSync(), 'destination');

      // Missing source is a Failed outcome with the Win32 code, not a throw.
      final ghost = p.join(base.path, 'ghost.txt');
      final failed = await platform.moveNoReplace(
        p.join(base.path, 'no-such-source.txt'),
        ghost,
      );
      expect(failed.status, MoveNoReplaceStatus.failed);
      expect(failed.osErrorCode, anyOf(2, 3));
      expect(File(ghost).existsSync(), isFalse);

      // Rejected input (NUL) throws invalidPath before any Win32 rename.
      await expectLater(
        platform.moveNoReplace(
          '${incoming.path}\u0000x',
          p.join(base.path, 'x.txt'),
        ),
        throwsA(
          isA<UploadPlatformException>().having(
            (e) => e.error,
            'error',
            UploadPlatformError.invalidPath,
          ),
        ),
      );

      // D: -> E: is a real cross-volume rename when the test app can create
      // files on both volumes. A sandboxed app (low integrity / workspace-only
      // write access) cannot; print an explicit not_executed line with the OS
      // error instead of passing silently.
      Directory? dTemp;
      Directory? eTemp;
      final blocked = <String>[];
      for (final base in <String>[
        r'D:\toolchains\cache\pm9-frb-test-tmp',
        r'D:\pc9-frb-test-tmp',
      ]) {
        try {
          final dir = Directory(base);
          if (!dir.existsSync()) await dir.create(recursive: true);
          dTemp = await dir.createTemp('pm9-frb-cross-src-');
          break;
        } on FileSystemException catch (error) {
          blocked.add('$base (os error ${error.osError?.errorCode ?? '?'})');
        }
      }
      try {
        final dir = Directory(r'E:\pc9-frb-test-tmp');
        if (!dir.existsSync()) await dir.create(recursive: true);
        eTemp = await dir.createTemp('pm9-frb-cross-dst-');
      } on FileSystemException catch (error) {
        blocked.add(
          'E:\\pc9-frb-test-tmp (os error ${error.osError?.errorCode ?? '?'})',
        );
      }
      if (dTemp == null || eTemp == null) {
        // ignore: avoid_print
        print(
          'FRB_CROSS_VOLUME=not_executed (unwritable: ${blocked.join('; ')})',
        );
        if (dTemp != null && dTemp.existsSync()) {
          await dTemp.delete(recursive: true);
        }
        if (eTemp != null && eTemp.existsSync()) {
          await eTemp.delete(recursive: true);
        }
        return;
      }
      try {
        final crossSrc = File(p.join(dTemp.path, 'cross.txt'))
          ..writeAsStringSync('cross-volume');
        final crossDst = p.join(eTemp.path, 'cross.txt');
        final cross = await platform.moveNoReplace(crossSrc.path, crossDst);
        expect(cross.status, MoveNoReplaceStatus.crossVolume);
        expect(cross.osErrorCode, isNull);
        expect(crossSrc.existsSync(), isTrue);
        expect(File(crossDst).existsSync(), isFalse);
        // ignore: avoid_print
        print('FRB_CROSS_VOLUME=executed D:->E: status=${cross.status.name}');
      } finally {
        if (dTemp.existsSync()) {
          await dTemp.delete(recursive: true);
        }
        if (eTemp.existsSync()) {
          await eTemp.delete(recursive: true);
        }
      }
    },
  );

  testWidgets('FRB write-back primitives: replaceFileWithBackup and rollback', (
    WidgetTester tester,
  ) async {
    final base = await _createTempDir('pm9-frb-replace-');
    addTearDown(() async {
      if (base.existsSync()) await base.delete(recursive: true);
    });

    final target = File(p.join(base.path, 'target.txt'))
      ..writeAsStringSync('old');
    final replacement = File(p.join(base.path, 'replacement.txt'))
      ..writeAsStringSync('new');
    final backup = File(p.join(base.path, 'backup.txt'));
    final replaced = await frb_fs.replaceFileWithBackup(
      target: target.path,
      replacement: replacement.path,
      backup: backup.path,
    );
    expect(replaced.error, isNull);
    expect(replaced.outcome, isNotNull);
    expect(replaced.outcome!.succeeded, isTrue);
    expect(replaced.outcome!.win32Code, isNull);
    expect(target.readAsStringSync(), 'new');
    expect(backup.readAsStringSync(), 'old');
    expect(replacement.existsSync(), isFalse);

    final rollback = await frb_fs.moveReplaceValidated(
      backup: backup.path,
      target: target.path,
    );
    expect(rollback.error, isNull);
    expect(rollback.ok, isTrue);
    expect(target.readAsStringSync(), 'old');
    expect(backup.existsSync(), isFalse);

    // A failed ReplaceFileW is a structured outcome, not an FRB throw.
    final replacement2 = File(p.join(base.path, 'replacement2.txt'))
      ..writeAsStringSync('new2');
    final failed = await frb_fs.replaceFileWithBackup(
      target: p.join(base.path, 'missing-target.txt'),
      replacement: replacement2.path,
      backup: p.join(base.path, 'backup2.txt'),
    );
    expect(failed.error, isNull);
    expect(failed.outcome, isNotNull);
    expect(failed.outcome!.succeeded, isFalse);
    expect(failed.outcome!.win32Code, isNotNull);
    expect(failed.outcome!.hresult, isNotNull);
    expect(replacement2.existsSync(), isTrue);
  });

  testWidgets(
    'FRB inspectUpload: five fixtures accepted, mismatch/garbage/.ogg rejected',
    (WidgetTester tester) async {
      const UploadPlatform platform = FrbUploadPlatform();
      final base = await _createTempDir('pm9-frb-upload-');
      addTearDown(() async {
        if (base.existsSync()) await base.delete(recursive: true);
      });
      final root = _findRepoRoot();
      final fixtures = Directory(p.join(root.path, 'fixtures', 'audio'));

      const supported = <(String, String)>[
        ('tone_44100_stereo.mp3', 'mp3'),
        ('tone_44100_stereo.flac', 'flac'),
        ('tone_44100_stereo.wav', 'wav'),
        ('tone_44100_stereo.ape', 'ape'),
        ('tone_48000_stereo.opus', 'opus'),
      ];
      for (final (fixtureName, expectedFormat) in supported) {
        final copy = await File(p.join(fixtures.path, fixtureName))
            .copy(p.join(base.path, fixtureName));
        final inspection = await platform.inspectUpload(copy.path);
        expect(inspection.detectedFormat, expectedFormat, reason: fixtureName);
        expect(inspection.extensionMatches, isTrue, reason: fixtureName);
        expect(inspection.playable, isTrue, reason: fixtureName);
        expect(inspection.tagsReadable, isTrue, reason: fixtureName);
        expect(inspection.accepted, isTrue, reason: fixtureName);
        final raw = await frb_upload.inspectUpload(path: copy.path);
        expect(raw.error, isNull, reason: fixtureName);
        expect(raw.inspection!.reason, isNull, reason: fixtureName);
      }

      // Valid FLAC bytes behind a .mp3 extension: extension mismatch.
      final mismatch = await File(
        p.join(fixtures.path, 'tone_44100_stereo.flac'),
      ).copy(p.join(base.path, 'flac-as-mp3.mp3'));
      final mismatchInspection = await platform.inspectUpload(mismatch.path);
      expect(mismatchInspection.detectedFormat, 'flac');
      expect(mismatchInspection.extensionMatches, isFalse);
      expect(mismatchInspection.playable, isFalse);
      expect(mismatchInspection.tagsReadable, isFalse);
      expect(mismatchInspection.accepted, isFalse);
      final mismatchRaw = await frb_upload.inspectUpload(path: mismatch.path);
      expect(mismatchRaw.error, isNull);
      expect(mismatchRaw.inspection!.reason, 'EXTENSION_MISMATCH');

      // Garbage bytes with an allowed extension.
      final garbage = File(
        p.join(base.path, 'garbage.mp3'),
      )..writeAsStringSync('this is plain text, not an audio container at all');
      final garbageInspection = await platform.inspectUpload(garbage.path);
      expect(garbageInspection.detectedFormat, isNull);
      expect(garbageInspection.extensionMatches, isFalse);
      expect(garbageInspection.playable, isFalse);
      expect(garbageInspection.tagsReadable, isFalse);
      expect(garbageInspection.accepted, isFalse);
      final garbageRaw = await frb_upload.inspectUpload(path: garbage.path);
      expect(garbageRaw.error, isNull);
      expect(garbageRaw.inspection!.reason, 'UNRECOGNIZED_CONTENT');

      // Generic .ogg is rejected even with valid Ogg Opus bytes.
      final ogg = await File(p.join(fixtures.path, 'tone_48000_stereo.opus'))
          .copy(p.join(base.path, 'track.ogg'));
      final oggInspection = await platform.inspectUpload(ogg.path);
      expect(oggInspection.detectedFormat, isNull);
      expect(oggInspection.extensionMatches, isFalse);
      expect(oggInspection.playable, isFalse);
      expect(oggInspection.tagsReadable, isFalse);
      expect(oggInspection.accepted, isFalse);
      final oggRaw = await frb_upload.inspectUpload(path: ogg.path);
      expect(oggRaw.error, isNull);
      expect(oggRaw.inspection!.reason, 'UNSUPPORTED_EXTENSION');

      // Missing path -> notFound; directory -> ioError; no full path leaks.
      final missing = p.join(base.path, 'missing.mp3');
      await expectLater(
        platform.inspectUpload(missing),
        throwsA(
          isA<UploadPlatformException>()
              .having((e) => e.error, 'error', UploadPlatformError.notFound)
              .having((e) => e.osErrorCode, 'osErrorCode', anyOf(2, 3))
              .having(
                (e) => e.message ?? '',
                'message',
                isNot(contains(base.path)),
              ),
        ),
      );
      await expectLater(
        platform.inspectUpload(base.path),
        throwsA(
          isA<UploadPlatformException>()
              .having((e) => e.error, 'error', UploadPlatformError.ioError)
              .having(
                (e) => e.message ?? '',
                'message',
                isNot(contains(base.path)),
              ),
        ),
      );
    },
  );

  testWidgets('FRB knownMusicDirectory returns a safe absolute path or null', (
    WidgetTester tester,
  ) async {
    const UploadPlatform platform = FrbUploadPlatform();
    final music = await platform.knownMusicDirectory();
    if (music == null) {
      // ignore: avoid_print
      print('FRB_KNOWN_MUSIC_DIRECTORY=null');
      return;
    }
    // ignore: avoid_print
    print('FRB_KNOWN_MUSIC_DIRECTORY=set length=${music.length}');
    expect(music, isNotEmpty);
    expect(music.trim(), music);
    expect(music.startsWith(r'\\?\'), isFalse);
    expect(music.contains('\u0000'), isFalse);
    expect(music, matches(RegExp(r'^(?:[A-Za-z]:\\|\\\\)')));
  });
}
