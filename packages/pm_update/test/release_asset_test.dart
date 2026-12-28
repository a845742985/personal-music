import 'package:pm_update/pm_update.dart';
import 'package:test/test.dart';

void main() {
  group('UpdatePolicy constants', () {
    test('fixed API and Releases page URLs', () {
      expect(
        UpdatePolicy.apiUrl,
        'https://api.github.com/repos/a845742985/personal-music/releases/latest',
      );
      expect(
        UpdatePolicy.releasesPageUrl,
        'https://github.com/a845742985/personal-music/releases',
      );
    });

    test('fixed timing and retry policy', () {
      expect(UpdatePolicy.requestTimeout, const Duration(seconds: 8));
      expect(UpdatePolicy.startupDelay, const Duration(seconds: 15));
      expect(UpdatePolicy.autoCheckInterval, const Duration(hours: 24));
      expect(UpdatePolicy.manualCooldown, const Duration(seconds: 30));
      expect(UpdatePolicy.defaultRateLimitPause, const Duration(seconds: 60));
      expect(UpdatePolicy.maxAttempts, 2);
      expect(UpdatePolicy.maxReleaseNotesRunes, 2000);
      expect(UpdatePolicy.maxReleaseNameRunes, 120);
    });
  });

  group('release asset contract', () {
    final version = SemVer.parse('1.2.3');
    const windows = 'personal-music-1.2.3-windows-x64-setup.exe';
    const android = 'personal-music-1.2.3-android-universal.apk';

    test('builds exact platform asset names', () {
      expect(releaseAssetNameFor(UpdatePlatform.windowsX64, version), windows);
      expect(
        releaseAssetNameFor(UpdatePlatform.androidUniversal, version),
        android,
      );
      expect(releaseAssetNamePrefix, 'personal-music-');
      expect(releaseChecksumsAssetName, 'SHA256SUMS.txt');
      expect(UpdatePlatform.values, hasLength(2));
    });

    test('matches exactly one platform asset and ignores everything else', () {
      final names = <String>[
        'Source code (zip)',
        windows,
        android,
        'SHA256SUMS.txt',
        'personal-music-1.2.3-windows-x64-portable.zip',
        'personal-music-1.2.3-windows-arm64-setup.exe',
        'personal-music-1.2.3-android-arm64.apk',
        'personal-music-1.2.2-windows-x64-setup.exe',
      ];
      expect(
        matchingReleaseAssetNames(names, UpdatePlatform.windowsX64, version),
        <String>[windows],
      );
      expect(
        matchingReleaseAssetNames(
          names,
          UpdatePlatform.androidUniversal,
          version,
        ),
        <String>[android],
      );
    });

    test('missing platform asset yields an empty match list', () {
      expect(
        matchingReleaseAssetNames(
          <String>[android, 'SHA256SUMS.txt'],
          UpdatePlatform.windowsX64,
          version,
        ),
        isEmpty,
      );
      expect(
        matchingReleaseAssetNames(
          <String>[windows, 'SHA256SUMS.txt'],
          UpdatePlatform.androidUniversal,
          version,
        ),
        isEmpty,
      );
      expect(
        matchingReleaseAssetNames(
          const <String>[],
          UpdatePlatform.windowsX64,
          version,
        ),
        isEmpty,
      );
    });

    test(
      'duplicate matching names are all returned so callers fail closed',
      () {
        expect(
          matchingReleaseAssetNames(
            <String>[windows, windows, android],
            UpdatePlatform.windowsX64,
            version,
          ),
          <String>[windows, windows],
        );
      },
    );

    test('matching is case-sensitive and version-specific', () {
      for (final wrong in <String>[
        'Personal-Music-1.2.3-windows-x64-setup.exe',
        'personal-music-1.2.3-windows-x64-setup.EXE',
        'personal-music-1.2.3-Windows-x64-setup.exe',
        'personal-music-v1.2.3-windows-x64-setup.exe',
        'personal-music-1.2.4-windows-x64-setup.exe',
        'personal-music-1.2-windows-x64-setup.exe',
      ]) {
        expect(
          matchingReleaseAssetNames(
            <String>[wrong],
            UpdatePlatform.windowsX64,
            version,
          ),
          isEmpty,
          reason: 'should not match $wrong',
        );
      }
    });

    test('asset names use the numeric part of a v-prefixed stable version', () {
      expect(
        releaseAssetNameFor(UpdatePlatform.windowsX64, SemVer.parse('v9.8.7')),
        'personal-music-9.8.7-windows-x64-setup.exe',
      );
    });
  });
}
