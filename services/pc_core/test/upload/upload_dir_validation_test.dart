import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import 'upload_test_utils.dart';

const String _rootId = 'root-music';
const String _baseRootPath = r'C:\Music';
final LibraryRoot _baseRoot = testRoot(_rootId, _baseRootPath);

UploadDirValidator _validator(
  FakeUploadPlatform platform,
  RecordingWriteProbe writeProbe, {
  List<LibraryRoot>? roots,
  Map<String, String>? environment,
}) {
  return UploadDirValidator(
    platform: platform,
    roots: roots ?? <LibraryRoot>[_baseRoot],
    environment: environment ?? testUploadEnvironment(),
    writeProbe: writeProbe.call,
  );
}

void main() {
  test(
    'reuses the existing root for the root itself and subdirectories',
    () async {
      final platform = FakeUploadPlatform()
        ..addDirectory(_baseRootPath)
        ..addDirectory(r'C:\Music\Uploads')
        ..addDirectory(r'C:\Music\Albums\2026');
      final writeProbe = RecordingWriteProbe();
      final validator = _validator(platform, writeProbe);

      final uploads = await validator.validateAndPlan(r'C:\Music\Uploads');
      expect(uploads.error, isNull);
      expect(uploads.kind, UploadDirKind.insideRoot);
      expect(uploads.rootId, _rootId);
      expect(uploads.canonicalPath, r'C:\Music\Uploads');
      expect(uploads.relativeDir, 'Uploads');
      expect(uploads.warnings, isEmpty);
      expect(writeProbe.calls, <String>[r'C:\Music\Uploads']);

      final rootItself = await validator.validateAndPlan(r'c:\MUSIC\');
      expect(rootItself.error, isNull);
      expect(rootItself.kind, UploadDirKind.insideRoot);
      expect(rootItself.rootId, _rootId);
      expect(rootItself.canonicalPath, _baseRootPath);
      expect(rootItself.relativeDir, '');
      expect(writeProbe.calls, <String>[r'C:\Music\Uploads', _baseRootPath]);

      final nested = await validator.validateAndPlan(r'C:\Music\Albums\2026');
      expect(nested.kind, UploadDirKind.insideRoot);
      expect(nested.rootId, _rootId);
      expect(nested.relativeDir, 'Albums/2026');
      expect(writeProbe.calls.last, r'C:\Music\Albums\2026');
    },
  );

  test('compares resolved paths for junctions and mapped aliases', () async {
    final platform = FakeUploadPlatform()
      ..addDirectory(
        r'C:\Link',
        canonicalPath: r'D:\Real',
        driveKind: UploadDriveKind.remote,
      )
      ..addDirectory(r'D:\Real')
      ..addDirectory(r'D:\Real\Uploads')
      ..addDirectory(r'C:\Link\Uploads', canonicalPath: r'D:\Real\Uploads');
    final writeProbe = RecordingWriteProbe();
    final roots = <LibraryRoot>[testRoot('root-link', r'C:\Link')];

    final direct = await _validator(
      platform,
      writeProbe,
      roots: roots,
    ).validateAndPlan(r'D:\Real\Uploads');
    expect(direct.error, isNull);
    expect(direct.kind, UploadDirKind.insideRoot);
    expect(direct.rootId, 'root-link');
    expect(direct.canonicalPath, r'D:\Real\Uploads');
    expect(direct.relativeDir, 'Uploads');

    final viaLink = await _validator(
      platform,
      writeProbe,
      roots: roots,
    ).validateAndPlan(r'C:\Link\Uploads');
    expect(viaLink.kind, UploadDirKind.insideRoot);
    expect(viaLink.rootId, 'root-link');
    expect(viaLink.canonicalPath, r'D:\Real\Uploads');
    expect(viaLink.relativeDir, 'Uploads');
  });

  test(
    'returns newRoot for a directory outside every root and probes once',
    () async {
      final platform = FakeUploadPlatform()
        ..addDirectory(_baseRootPath)
        ..addDirectory(r'D:\Incoming\Music');
      final writeProbe = RecordingWriteProbe();
      final plan = await _validator(
        platform,
        writeProbe,
      ).validateAndPlan(r'D:\Incoming\Music');

      expect(plan.error, isNull);
      expect(plan.kind, UploadDirKind.newRoot);
      expect(plan.rootId, isNull);
      expect(plan.canonicalPath, r'D:\Incoming\Music');
      expect(plan.relativeDir, '');
      expect(plan.warnings, isEmpty);
      expect(writeProbe.calls, <String>[r'D:\Incoming\Music']);
      // Root + candidate probes; no write happens in the fake platform.
      expect(
        platform.probeCalls,
        containsAll(<String>[_baseRootPath, r'D:\Incoming\Music']),
      );
    },
  );

  test(
    'rejects malformed relative and illegal raw paths before probing',
    () async {
      final platform = FakeUploadPlatform()..addDirectory(_baseRootPath);
      final writeProbe = RecordingWriteProbe();
      final validator = _validator(platform, writeProbe);
      final invalid = <String>[
        '',
        '   ',
        'Music',
        r'.\Music',
        r'..\Music',
        r'C:Music',
        r'C:\Music\..\Other',
        r'C:\Music\.',
        r'C:\Mu?sic',
        r'C:\Mu:sic',
        r'C:\Mu*ic',
        r'C:\Mu<ic',
        r'C:\Mu>ic',
        'C:\\Mu"ic',
        r'C:\Mu|ic',
        'C:\\Music\\\u0001bad',
        r'\\?\C:\Music',
        r'\\.\C:\Music',
        r'\\server',
        '/relative/abs',
      ];
      for (final raw in invalid) {
        final plan = await validator.validateAndPlan(raw);
        expect(plan.error, UploadDirError.invalidPath, reason: raw);
        expect(plan.kind, isNull, reason: raw);
        expect(plan.rootId, isNull, reason: raw);
        expect(plan.canonicalPath, '', reason: raw);
      }
      expect(platform.probeCalls, isEmpty);
      expect(writeProbe.calls, isEmpty);
    },
  );

  test('maps probe failures to public error codes', () async {
    final platform = FakeUploadPlatform()
      ..addDirectory(_baseRootPath)
      ..addFile(r'C:\Music\a-file.mp3')
      ..addDirectory(r'C:\Music\denied', noPermission: true)
      ..addDirectory(r'C:\Music\UploadsMissingButWriteFails')
      ..addDirectory(r'C:\Music\bad-path')
      ..failProbe(r'C:\Music\bad-path', UploadPlatformError.invalidPath)
      ..addDirectory(r'C:\Music\io-error')
      ..failProbe(r'C:\Music\io-error', UploadPlatformError.ioError);
    final writeProbe = RecordingWriteProbe();
    final validator = _validator(platform, writeProbe);

    expect(
      (await validator.validateAndPlan(r'C:\Music\missing')).error,
      UploadDirError.notExists,
    );
    expect(
      (await validator.validateAndPlan(r'C:\Music\a-file.mp3')).error,
      UploadDirError.notDirectory,
    );
    expect(
      (await validator.validateAndPlan(r'C:\Music\denied')).error,
      UploadDirError.noPermission,
    );
    expect(
      (await validator.validateAndPlan(r'C:\Music\bad-path')).error,
      UploadDirError.invalidPath,
    );
    expect(
      (await validator.validateAndPlan(r'C:\Music\io-error')).error,
      UploadDirError.noPermission,
    );

    final failingWrite = RecordingWriteProbe(fail: true);
    final writePlan = await _validator(
      platform,
      failingWrite,
    ).validateAndPlan(r'C:\Music\UploadsMissingButWriteFails');
    expect(writePlan.error, UploadDirError.noPermission);
    expect(failingWrite.calls, <String>[
      r'C:\Music\UploadsMissingButWriteFails',
    ]);
    expect(writeProbe.calls, isEmpty);
  });

  test('rejects drive roots and UNC share roots', () async {
    final platform = FakeUploadPlatform()
      ..addDirectory(_baseRootPath)
      ..addDirectory(r'C:\')
      ..addDirectory(r'\\server\share')
      ..addDirectory(r'\\server\share\Music');
    final writeProbe = RecordingWriteProbe();
    final validator = _validator(platform, writeProbe);

    for (final raw in <String>[
      r'C:\',
      'C:/',
      r'\\server\share',
      '//server/share/',
    ]) {
      final plan = await validator.validateAndPlan(raw);
      expect(plan.error, UploadDirError.diskRoot, reason: raw);
      expect(plan.kind, isNull, reason: raw);
    }
    expect(writeProbe.calls, isEmpty);

    final uncSubdir = await validator.validateAndPlan(r'\\server\share\Music');
    expect(uncSubdir.error, isNull);
    expect(uncSubdir.kind, UploadDirKind.newRoot);
    expect(uncSubdir.canonicalPath, r'\\server\share\Music');
    expect(uncSubdir.warnings, contains(UploadDirWarning.unc));
    expect(writeProbe.calls, <String>[r'\\server\share\Music']);
  });

  test(
    'rejects Windows, Program Files, ProgramData, AppData, home and users roots',
    () async {
      final platform = FakeUploadPlatform()..addDirectory(_baseRootPath);
      final protected = <String>[
        r'C:\Windows',
        r'C:\Windows\System32',
        r'C:\Program Files',
        r'C:\Program Files\App',
        r'C:\Program Files (x86)\App',
        r'C:\ProgramData\App',
        r'C:\Users',
        r'C:\Users\Alice',
        r'C:\Users\Alice\AppData',
        r'C:\Users\Alice\AppData\Local\Temp',
        r'C:\Users\Bob\AppData\Roaming',
        r'C:\$Recycle.Bin',
        r'C:\$Recycle.Bin\S-1-5-21',
        r'C:\System Volume Information',
        r'D:\Windows\System32',
        r'D:\Program Files\App',
        r'D:\$Recycle.Bin\foo',
      ];
      for (final path in protected) {
        platform.addDirectory(path);
      }
      final allowed = <String>[
        r'C:\Users\Alice\Music',
        r'C:\Users\Alice\Documents',
        r'C:\Users\Alice\Downloads',
        r'C:\MusicData',
        r'C:\WindowsMusic',
        r'C:\Users\Alice\Music\Uploads',
      ];
      for (final path in allowed) {
        platform.addDirectory(path);
      }
      final writeProbe = RecordingWriteProbe();
      final validator = _validator(platform, writeProbe);
      for (final path in protected) {
        final plan = await validator.validateAndPlan(path);
        expect(plan.error, UploadDirError.systemProtected, reason: path);
        expect(plan.kind, isNull, reason: path);
      }
      expect(writeProbe.calls, isEmpty);
      for (final path in allowed) {
        final plan = await validator.validateAndPlan(path);
        expect(plan.error, isNull, reason: path);
        expect(plan.kind, UploadDirKind.newRoot, reason: path);
      }

      // A profile outside the system drive protects the profile itself and its
      // AppData subtree but still allows Music/Documents.
      final customEnv = testUploadEnvironment(
        userProfile: r'D:\Profiles\alice',
      );
      final customPlatform = FakeUploadPlatform()
        ..addDirectory(r'D:\Profiles\alice')
        ..addDirectory(r'D:\Profiles\alice\AppData\Local')
        ..addDirectory(r'D:\Profiles\alice\Music');
      final customProbe = RecordingWriteProbe();
      final customValidator = _validator(
        customPlatform,
        customProbe,
        environment: customEnv,
      );
      expect(
        (await customValidator.validateAndPlan(r'D:\Profiles\alice')).error,
        UploadDirError.systemProtected,
      );
      expect(
        (await customValidator.validateAndPlan(
          r'D:\Profiles\alice\AppData\Local',
        )).error,
        UploadDirError.systemProtected,
      );
      final music = await customValidator.validateAndPlan(
        r'D:\Profiles\alice\Music',
      );
      expect(music.error, isNull);
      expect(music.kind, UploadDirKind.newRoot);
    },
  );

  test('rejects a candidate that is an ancestor of an existing root', () async {
    final platform = FakeUploadPlatform()
      ..addDirectory(r'C:\Music')
      ..addDirectory(r'C:\Music\Library')
      ..addDirectory(r'C:\Music\Library\Extra');
    final writeProbe = RecordingWriteProbe();
    final roots = <LibraryRoot>[testRoot('root-library', r'C:\Music\Library')];
    final validator = _validator(platform, writeProbe, roots: roots);

    final ancestor = await validator.validateAndPlan(r'C:\Music');
    expect(ancestor.error, UploadDirError.ancestorOfRoot);
    expect(ancestor.canonicalPath, r'C:\Music');
    expect(ancestor.kind, isNull);
    expect(writeProbe.calls, isEmpty);

    final same = await validator.validateAndPlan(r'c:\MUSIC\LIBRARY');
    expect(same.error, isNull);
    expect(same.kind, UploadDirKind.insideRoot);
    expect(same.rootId, 'root-library');
    expect(same.relativeDir, '');

    final inside = await validator.validateAndPlan(r'C:\Music\Library\Extra');
    expect(inside.kind, UploadDirKind.insideRoot);
    expect(inside.relativeDir, 'Extra');

    // Drive root wins over ancestor detection.
    platform.addDirectory(r'C:\');
    expect(
      (await validator.validateAndPlan(r'C:\')).error,
      UploadDirError.diskRoot,
    );

    // With overlapping (legacy) roots the deepest root wins.
    final overlapping = <LibraryRoot>[
      testRoot('root-music', r'C:\Music'),
      testRoot('root-library', r'C:\Music\Library'),
    ];
    final deepest = await _validator(
      platform,
      writeProbe,
      roots: overlapping,
    ).validateAndPlan(r'C:\Music\Library');
    expect(deepest.kind, UploadDirKind.insideRoot);
    expect(deepest.rootId, 'root-library');
  });

  test('enforces the 180-character canonical path limit', () async {
    final platform = FakeUploadPlatform()..addDirectory(_baseRootPath);
    final writeProbe = RecordingWriteProbe();
    final atLimit = r'C:\' + ('a' * 177);
    final tooLong = r'C:\' + ('a' * 178);
    expect(atLimit.length, 180);
    expect(tooLong.length, 181);
    platform.addDirectory(atLimit);
    platform.addDirectory(tooLong);
    final validator = _validator(platform, writeProbe);

    final ok = await validator.validateAndPlan(atLimit);
    expect(ok.error, isNull);
    expect(ok.kind, UploadDirKind.newRoot);
    expect(writeProbe.calls, <String>[atLimit]);

    final rejected = await validator.validateAndPlan(tooLong);
    expect(rejected.error, UploadDirError.invalidPath);
    expect(rejected.canonicalPath, tooLong);
    expect(rejected.kind, isNull);
    expect(writeProbe.calls, hasLength(1));
  });

  test('reports removable, UNC, mapped and cloud warnings', () async {
    final platform = FakeUploadPlatform()
      ..addDirectory(
        r'E:\Removable\Music',
        driveKind: UploadDriveKind.removable,
      )
      ..addDirectory(r'Z:\Mapped\Music', driveKind: UploadDriveKind.remote)
      ..addDirectory(r'\\nas\music\Share', canonicalPath: r'\\nas\music\Share')
      ..addDirectory(
        r'C:\Users\Alice\OneDrive\Music',
        canonicalPath: r'C:\Users\Alice\OneDrive\Music',
      )
      ..addDirectory(r'D:\Cloud\Music')
      ..addDirectory(r'C:\Users\Alice\Music');
    final env = testUploadEnvironment(
      oneDrive: r'C:\Users\Alice\OneDrive',
      oneDriveConsumer: r'D:\Cloud',
    );
    final writeProbe = RecordingWriteProbe();
    final validator = _validator(platform, writeProbe, environment: env);

    expect(
      (await validator.validateAndPlan(r'E:\Removable\Music')).warnings,
      <UploadDirWarning>{UploadDirWarning.removable},
    );
    expect(
      (await validator.validateAndPlan(r'Z:\Mapped\Music')).warnings,
      <UploadDirWarning>{UploadDirWarning.unc},
    );
    expect(
      (await validator.validateAndPlan(r'\\nas\music\Share')).warnings,
      <UploadDirWarning>{UploadDirWarning.unc},
    );
    expect(
      (await validator.validateAndPlan(
        r'C:\Users\Alice\OneDrive\Music',
      )).warnings,
      <UploadDirWarning>{UploadDirWarning.cloud},
    );
    expect(
      (await validator.validateAndPlan(r'D:\Cloud\Music')).warnings,
      <UploadDirWarning>{UploadDirWarning.cloud},
    );
    final plain = await validator.validateAndPlan(r'C:\Users\Alice\Music');
    expect(plain.warnings, isEmpty);

    final cloudOnlyPlatform = FakeUploadPlatform()
      ..addDirectory(r'C:\Users\Alice\OneDrive')
      ..addDirectory(r'C:\Users\Alice\OneDriveCommercial\Music');
    final commercialEnv = testUploadEnvironment(
      oneDriveCommercial: r'C:\Users\Alice\OneDriveCommercial',
    );
    final commercial = await _validator(
      cloudOnlyPlatform,
      writeProbe,
      environment: commercialEnv,
    ).validateAndPlan(r'C:\Users\Alice\OneDriveCommercial\Music');
    expect(commercial.warnings, <UploadDirWarning>{UploadDirWarning.cloud});
    final oneDriveItself = await _validator(
      cloudOnlyPlatform,
      writeProbe,
      environment: testUploadEnvironment(oneDrive: r'C:\Users\Alice\OneDrive'),
    ).validateAndPlan(r'C:\Users\Alice\OneDrive');
    expect(oneDriveItself.warnings, contains(UploadDirWarning.cloud));
  });

  test('normalizes and compares Windows paths through exported helpers', () {
    expect(normalizeUploadDirPath('C:/Music//Uploads/'), r'C:\Music\Uploads');
    expect(normalizeUploadDirPath(r'\\?\C:\Music'), r'C:\Music');
    expect(
      normalizeUploadDirPath(r'\\?\UNC\server\share\Music'),
      r'\\server\share\Music',
    );
    expect(normalizeUploadDirPath(r'\\server\share\'), r'\\server\share');
    expect(normalizeUploadDirPath('C:/'), r'C:\');
    expect(uploadDirPathKey(r'C:\Music'), r'c:\music');
    expect(
      isUploadDirPathWithinOrEqual(r'C:\Music', r'c:\MUSIC\Uploads'),
      isTrue,
    );
    expect(isUploadDirPathWithinOrEqual(r'C:\Music', r'C:\Music'), isTrue);
    expect(isUploadDirPathWithinOrEqual(r'C:\Music', r'C:\Music2'), isFalse);
    expect(joinUploadDirPath(r'C:\Music', 'a/b'), r'C:\Music\a\b');
    expect(joinUploadDirPath(r'C:\Music', ''), r'C:\Music');
    expect(joinUploadDirPath(r'C:\', 'a/b'), r'C:\a\b');
  });

  test('central path, identity and filename validators enforce design rules', () {
    expect(isWindowsAbsolutePath(r'C:\Music'), isTrue);
    expect(isWindowsAbsolutePath('C:/Music'), isTrue);
    expect(isWindowsAbsolutePath(r'\\server\share'), isTrue);
    expect(isWindowsAbsolutePath(r'C:Music'), isFalse);
    expect(isWindowsAbsolutePath('Music'), isFalse);

    expect(isSafeUploadRelativeDir(''), isTrue);
    expect(isSafeUploadRelativeDir('Uploads'), isTrue);
    expect(isSafeUploadRelativeDir('A/B'), isTrue);
    expect(isSafeUploadRelativeDir('', allowEmpty: false), isFalse);
    expect(isSafeUploadRelativeDir('/abs'), isFalse);
    expect(isSafeUploadRelativeDir('A/'), isFalse);
    expect(isSafeUploadRelativeDir('A//B'), isFalse);
    expect(isSafeUploadRelativeDir('A/../B'), isFalse);
    expect(isSafeUploadRelativeDir('A/./B'), isFalse);
    expect(isSafeUploadRelativeDir(r'A\B'), isFalse);
    expect(isSafeUploadRelativeDir('A:B'), isFalse);
    expect(isSafeUploadRelativeDir('A./B'), isFalse);
    expect(isSafeUploadRelativeDir('A /B'), isFalse);
    expect(isSafeUploadRelativeDir('A/\u0001B'), isFalse);

    expect(isSafeUploadTargetRelPath('song.mp3'), isTrue);
    expect(isSafeUploadTargetRelPath('Uploads/song.FLAC'), isTrue);
    expect(isSafeUploadTargetRelPath('Uploads/song (1).ape'), isTrue);
    expect(isSafeUploadTargetRelPath('Uploads/song.opus'), isTrue);
    expect(isSafeUploadTargetRelPath('Uploads/song.wav'), isTrue);
    expect(isSafeUploadTargetRelPath('Uploads/song.ogg'), isFalse);
    expect(isSafeUploadTargetRelPath('Uploads/song.flac.part'), isFalse);
    expect(
      isSafeUploadTargetRelPath('.personal-music-incoming/song.mp3'),
      isFalse,
    );
    expect(
      isSafeUploadTargetRelPath('Uploads/.personal-music-incoming/song.mp3'),
      isFalse,
    );
    expect(isSafeUploadTargetRelPath('Uploads/.pm-writeback-job.mp3'), isFalse);
    expect(isSafeUploadTargetRelPath(''), isFalse);
    expect(isSafeUploadTargetRelPath('../song.mp3'), isFalse);

    expect(isSafeUploadDisplayFileName('song.mp3'), isTrue);
    expect(isSafeUploadDisplayFileName('晴天 (Live).flac'), isTrue);
    expect(isSafeUploadDisplayFileName(''), isFalse);
    expect(isSafeUploadDisplayFileName('.'), isFalse);
    expect(isSafeUploadDisplayFileName('..'), isFalse);
    expect(isSafeUploadDisplayFileName('a/b'), isFalse);
    expect(isSafeUploadDisplayFileName(r'a\b'), isFalse);
    expect(isSafeUploadDisplayFileName('bad?.mp3'), isFalse);
    expect(isSafeUploadDisplayFileName('trailing.'), isFalse);
    expect(isSafeUploadDisplayFileName('trailing '), isFalse);
    expect(isSafeUploadDisplayFileName('a' * 120), isTrue);
    expect(isSafeUploadDisplayFileName('a' * 121), isFalse);
    expect(isSafeUploadDisplayFileName('bad\u0000name'), isFalse);

    expect(isValidUploadRequestId('abcd1234'), isTrue);
    expect(isValidUploadRequestId('abcd123'), isFalse);
    expect(isValidUploadRequestId('abcd 1234'), isFalse);
    expect(isValidUploadRequestId('a' * 64), isTrue);
    expect(isValidUploadRequestId('a' * 65), isFalse);
    expect(isValidUploadRequestId('valid_req-123'), isTrue);

    expect(isValidUploadTaskId('11111111-1111-4111-8111-111111111111'), isTrue);
    expect(isValidUploadTaskId('not-a-uuid'), isFalse);
    expect(
      isValidUploadTaskId('11111111-1111-1111-8111-111111111111'),
      isFalse,
    );

    final upperSha = 'A' * 64;
    expect(isValidUploadSha256(upperSha), isTrue);
    expect(normalizeUploadSha256(upperSha), 'a' * 64);
    expect(normalizeUploadSha256('xyz'), isNull);
    expect(normalizeUploadSha256('a' * 63), isNull);

    const taskId = '11111111-1111-4111-8111-111111111111';
    expect(
      buildUploadTempRelPath('', taskId),
      '.personal-music-incoming/11111111-1111-4111-8111-111111111111.part',
    );
    expect(
      buildUploadTempRelPath('Uploads/2026', taskId),
      'Uploads/2026/.personal-music-incoming/11111111-1111-4111-8111-111111111111.part',
    );
    expect(uploadIncomingRelDir(''), '.personal-music-incoming');
    expect(uploadIncomingRelDir('A/B'), 'A/B/.personal-music-incoming');

    expect(isExcludedUploadMediaPath('.personal-music-incoming/a.mp3'), isTrue);
    expect(
      isExcludedUploadMediaPath('Uploads/.personal-music-incoming/a.part'),
      isTrue,
    );
    expect(
      isExcludedUploadMediaPath('Uploads/.PERSONAL-MUSIC-INCOMING/a.mp3'),
      isTrue,
    );
    expect(isExcludedUploadMediaPath('.pm-writeback-job.mp3'), isTrue);
    expect(isExcludedUploadMediaPath('A/.pm-writeback-job.bak'), isTrue);
    expect(isExcludedUploadMediaPath(r'A\.pm-writeback-job.mp3'), isTrue);
    expect(isExcludedUploadMediaPath('A/song.mp3'), isFalse);
    expect(isExcludedUploadMediaPath('A/.pm-writebackish/song.mp3'), isFalse);
    expect(
      isExcludedUploadMediaPath('.personal-music-incoming-extra/a.mp3'),
      isFalse,
    );
  });
}
