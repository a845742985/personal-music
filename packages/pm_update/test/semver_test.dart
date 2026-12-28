import 'package:pm_update/pm_update.dart';
import 'package:test/test.dart';

void main() {
  group('SemVer parsing', () {
    test('parses vMAJOR.MINOR.PATCH', () {
      final version = SemVer.tryParse('v1.2.3')!;
      expect(version.major, 1);
      expect(version.minor, 2);
      expect(version.patch, 3);
      expect(version.prerelease, isEmpty);
      expect(version.build, isEmpty);
      expect(version.isPrerelease, isFalse);
      expect(version.versionCore, '1.2.3');
      expect(version.precedenceText, '1.2.3');
      expect(version.toString(), '1.2.3');
    });

    test('accepts a missing v prefix and surrounding whitespace', () {
      final version = SemVer.tryParse('  1.2.3  ')!;
      expect(version.toString(), '1.2.3');
      expect(SemVer.tryParse('v0.0.0')!.toString(), '0.0.0');
    });

    test('parses pre-release and build metadata separately', () {
      final version = SemVer.tryParse('1.2.3-rc.1+build.5')!;
      expect(version.prerelease, <String>['rc', '1']);
      expect(version.build, <String>['build', '5']);
      expect(version.isPrerelease, isTrue);
      expect(version.precedenceText, '1.2.3-rc.1');
      expect(version.toString(), '1.2.3-rc.1+build.5');
    });

    test('accepts numeric identifiers and leading zeros in build metadata', () {
      expect(SemVer.tryParse('1.0.0+001')!.build, <String>['001']);
      expect(SemVer.tryParse('1.0.0-0a')!.prerelease, <String>['0a']);
      expect(SemVer.tryParse('1.0.0-0')!.prerelease, <String>['0']);
      expect(
        SemVer.tryParse('1.0.0-99999999999999999999')!.prerelease.single,
        '99999999999999999999',
      );
    });

    test('rejects malformed versions without throwing', () {
      const invalid = <String>[
        '',
        'v',
        '1',
        '1.2',
        '1.2.3.4',
        'v1.2.3.4',
        'V1.2.3',
        'v01.2.3',
        '1.02.3',
        '1.2.03',
        '1.2.3-',
        '1.2.3+',
        '1.2.3-alpha..1',
        '1.2.3-01',
        '1.2.3-alpha_1',
        '1.2.3+build_1',
        'abc',
        'v1.2.3 x',
        'vv1.2.3',
        '1.2.x',
        '999999999999999999999999.0.0',
      ];
      for (final input in invalid) {
        expect(SemVer.tryParse(input), isNull, reason: 'should reject $input');
      }
    });

    test('parse throws FormatException on invalid input', () {
      expect(() => SemVer.parse('nope'), throwsFormatException);
      expect(SemVer.parse('2.4.6').toString(), '2.4.6');
    });

    test('release tags must be exactly vMAJOR.MINOR.PATCH', () {
      expect(SemVer.tryParseReleaseTag('v1.2.3')!.toString(), '1.2.3');
      const invalid = <String>[
        '1.2.3',
        'v1.2',
        'v1.2.3-rc.1',
        'v1.2.3+build.1',
        'v01.2.3',
        'V1.2.3',
        'v1.2.3 ',
        ' v1.2.3',
        'release-v1.2.3',
        '',
      ];
      for (final tag in invalid) {
        expect(
          SemVer.tryParseReleaseTag(tag),
          isNull,
          reason: 'should reject tag $tag',
        );
      }
    });
  });

  group('SemVer precedence', () {
    test('orders numeric parts', () {
      const ordered = <String>['1.0.0', '1.0.1', '1.1.0', '2.0.0', '10.0.0'];
      for (var index = 0; index + 1 < ordered.length; index++) {
        final left = SemVer.parse(ordered[index]);
        final right = SemVer.parse(ordered[index + 1]);
        expect(left.compareTo(right), lessThan(0));
        expect(right.compareTo(left), greaterThan(0));
        expect(left == right, isFalse);
      }
    });

    test('follows the SemVer pre-release ordering chain', () {
      const ordered = <String>[
        '1.0.0-alpha',
        '1.0.0-alpha.1',
        '1.0.0-alpha.beta',
        '1.0.0-beta',
        '1.0.0-beta.2',
        '1.0.0-beta.11',
        '1.0.0-rc.1',
        '1.0.0',
      ];
      for (var index = 0; index + 1 < ordered.length; index++) {
        final left = SemVer.parse(ordered[index]);
        final right = SemVer.parse(ordered[index + 1]);
        expect(
          left.compareTo(right),
          lessThan(0),
          reason: '${ordered[index]} < ${ordered[index + 1]}',
        );
      }
    });

    test('numeric identifiers below the same number sort before stable', () {
      expect(SemVer.parse('1.2.3-rc.9') < SemVer.parse('1.2.3'), isTrue);
      expect(SemVer.parse('1.2.3') > SemVer.parse('1.2.3-rc.9'), isTrue);
      expect(SemVer.parse('1.2.3-dev') < SemVer.parse('1.2.3'), isTrue);
    });

    test('numeric identifiers compare numerically, not lexically', () {
      expect(SemVer.parse('1.0.0-2') < SemVer.parse('1.0.0-10'), isTrue);
      expect(
        SemVer.parse('1.0.0-99999999999999999999') > SemVer.parse('1.0.0-2'),
        isTrue,
      );
      expect(SemVer.parse('1.0.0-1') < SemVer.parse('1.0.0-alpha'), isTrue);
    });

    test(
      'a shorter pre-release list sorts before a longer one with the prefix',
      () {
        expect(
          SemVer.parse('1.0.0-alpha') < SemVer.parse('1.0.0-alpha.1'),
          isTrue,
        );
        expect(
          SemVer.parse('1.0.0-alpha.1') > SemVer.parse('1.0.0-alpha'),
          isTrue,
        );
      },
    );

    test('build metadata is ignored by comparison, equality and hashCode', () {
      final withBuild = SemVer.parse('1.2.3+1');
      final otherBuild = SemVer.parse('1.2.3+2');
      final plain = SemVer.parse('1.2.3');
      expect(withBuild.compareTo(otherBuild), 0);
      expect(withBuild.compareTo(plain), 0);
      expect(withBuild == otherBuild, isTrue);
      expect(withBuild == plain, isTrue);
      expect(withBuild.hashCode, otherBuild.hashCode);
      expect(withBuild.toString(), '1.2.3+1');
      expect(plain == SemVer.parse('1.2.4'), isFalse);
      expect(
        SemVer.parse('1.2.3+1').compareTo(SemVer.parse('1.2.4')),
        lessThan(0),
      );
    });

    test('equal precedence means compareTo 0 and equal', () {
      final left = SemVer.parse('v3.0.0-rc.1+abc');
      final right = SemVer.parse('3.0.0-rc.1+xyz');
      expect(left.compareTo(right), 0);
      expect(left == right, isTrue);
      expect(left.hashCode, right.hashCode);
    });
  });

  group('dev build markers', () {
    test('detects dev tokens in pre-release or build metadata', () {
      expect(versionHasDevMarker('0.2.0-dev'), isTrue);
      expect(versionHasDevMarker('0.2.0-dev.1'), isTrue);
      expect(versionHasDevMarker('0.2.0-dev1'), isTrue);
      expect(versionHasDevMarker('0.2.0+dev'), isTrue);
      expect(versionHasDevMarker('0.2.0+DEV.20261228'), isTrue);
      expect(versionHasDevMarker('v0.2.0-dev'), isTrue);
      expect(versionHasDevMarker('dev'), isTrue);
    });

    test('does not treat unrelated words as dev markers', () {
      expect(versionHasDevMarker('1.0.0'), isFalse);
      expect(versionHasDevMarker('1.0.0-preview.1'), isFalse);
      expect(versionHasDevMarker('1.0.0-alpha.1+20261228'), isFalse);
      expect(versionHasDevMarker('1.0.0-device'), isFalse);
      expect(versionHasDevMarker('1.0.0-sandev'), isFalse);
      expect(versionHasDevMarker(''), isFalse);
    });
  });
}
