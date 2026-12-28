import 'package:flutter_test/flutter_test.dart';
import 'package:personal_music_pc/app_info.dart';
import 'package:personal_music_pc/update/external_opener.dart';
import 'package:pm_update/pm_update.dart';

void main() {
  test('AppInfo derives dev/release mode, labels and User-Agent', () {
    const dev = AppInfo(version: '0.4.0', build: 'dev', releaseBuild: false);
    expect(dev.isDevBuild, isTrue);
    expect(dev.versionLabel, 'v0.4.0');
    expect(dev.build, 'dev');
    expect(dev.userAgent, 'personal-music/0.4.0 (Windows x64)');

    const release = AppInfo(version: '1.2.3', build: '42', releaseBuild: true);
    expect(release.isDevBuild, isFalse);
    expect(release.versionLabel, 'v1.2.3');
    expect(release.build, '42');
    expect(release.userAgent, 'personal-music/1.2.3 (Windows x64)');

    expect(AppInfo.platformLabel, 'Windows x64');
    expect(
      AppInfo.repositoryUrl,
      'https://github.com/a845742985/personal-music',
    );
    expect(AppInfo.appName, 'personal-music');
    expect(AppInfo.current.version, isNotEmpty);
  });

  test(
    'external opener allowlist accepts only the repository and Releases URLs',
    () {
      expect(isAllowedExternalUrl(Uri.parse(AppInfo.repositoryUrl)), isTrue);
      expect(
        isAllowedExternalUrl(Uri.parse(UpdatePolicy.releasesPageUrl)),
        isTrue,
      );
      expect(isAllowedExternalUrl(Uri.parse(UpdatePolicy.apiUrl)), isFalse);
      expect(
        isAllowedExternalUrl(
          Uri.parse(
            'https://github.com/a845742985/personal-music/releases/tag/v1.0.0',
          ),
        ),
        isFalse,
      );
      expect(
        isAllowedExternalUrl(
          Uri.parse(
            'https://github.com/a845742985/personal-music/releases?x=1',
          ),
        ),
        isFalse,
      );
      expect(
        isAllowedExternalUrl(
          Uri.parse('http://github.com/a845742985/personal-music'),
        ),
        isFalse,
      );
      expect(isAllowedExternalUrl(Uri.parse('https://evil.example/')), isFalse);
    },
  );
}
