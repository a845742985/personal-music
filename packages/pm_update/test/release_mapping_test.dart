import 'dart:async';

import 'package:pm_update/pm_update.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

Future<UpdateController> checkOnce({
  required UpdateHttpResponse response,
  String version = '1.0.0',
  UpdatePlatform platform = UpdatePlatform.windowsX64,
  TestClock? clock,
  bool isDevBuild = false,
}) async {
  final controller = await buildController(
    transport: FakeTransport(<Object>[response]),
    version: version,
    platform: platform,
    clock: clock,
    isDevBuild: isDevBuild,
  );
  await controller.checkNow();
  return controller;
}

void main() {
  group('successful release mapping', () {
    test(
      'a newer release with the Windows asset becomes updateAvailable',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[releaseResponse()]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );
        final result = await controller.checkNow();

        expect(result.requestSent, isTrue);
        expect(result.skippedReason, isNull);
        expect(result.skipped, isFalse);
        expect(controller.status, UpdateStatus.updateAvailable);
        expect(controller.reason, UpdateReason.none);
        expect(controller.checking, isFalse);
        expect(controller.lastCheckedAt, clock.now);
        expect(controller.lastAutoCheckFailed, isFalse);
        expect(controller.lastNotifiedVersion, isNull);

        final release = controller.release!;
        expect(release.version.toString(), '2.0.0');
        expect(release.versionText, '2.0.0');
        expect(release.tagName, 'v2.0.0');
        expect(release.releaseName, 'personal-music 2.0.0');
        expect(release.notes, 'Plain notes');
        expect(release.publishedAt, '2026-12-28T00:00:00Z');
        expect(release.assetName, 'personal-music-2.0.0-windows-x64-setup.exe');
        expect(controller.state.noticePending, isTrue);

        expect(transport.requestedUrls, <String>[UpdatePolicy.apiUrl]);
        expect(transport.requestedTimeouts, <Duration>[
          UpdatePolicy.requestTimeout,
        ]);
      },
    );

    test('picks the Android universal APK on the Android platform', () async {
      final controller = await checkOnce(
        response: releaseResponse(),
        platform: UpdatePlatform.androidUniversal,
      );
      expect(controller.status, UpdateStatus.updateAvailable);
      expect(
        controller.release!.assetName,
        'personal-music-2.0.0-android-universal.apk',
      );
      final notice = controller.consumeNotice()!;
      expect(notice.assetName, 'personal-music-2.0.0-android-universal.apk');
      await controller.flush();
    });

    test(
      'equal versions are upToDate, ignoring local build metadata',
      () async {
        final controller = await checkOnce(
          response: releaseResponse(tag: 'v2.0.0'),
          version: '2.0.0+17',
        );
        expect(controller.status, UpdateStatus.upToDate);
        expect(controller.reason, UpdateReason.none);
        expect(controller.release!.versionText, '2.0.0');
        expect(controller.release!.assetName, isNull);
        expect(controller.state.noticePending, isFalse);
        expect(controller.consumeNotice(), isNull);
      },
    );

    test(
      'a newer local version is currentNewer and never offers a downgrade',
      () async {
        final controller = await checkOnce(
          response: releaseResponse(tag: 'v2.0.0'),
          version: '3.0.0',
        );
        expect(controller.status, UpdateStatus.currentNewer);
        expect(controller.reason, UpdateReason.none);
        expect(controller.state.noticePending, isFalse);
        expect(controller.consumeNotice(), isNull);
      },
    );

    test(
      'a stable release is newer than a pre-release of the same numbers',
      () async {
        final controller = await checkOnce(
          response: releaseResponse(tag: 'v2.0.0'),
          version: '2.0.0-rc.1',
        );
        expect(controller.status, UpdateStatus.updateAvailable);
        expect(
          controller.release!.assetName,
          'personal-music-2.0.0-windows-x64-setup.exe',
        );
      },
    );

    test('HTTP 404 is noRelease and still records lastCheckedAt', () async {
      final clock = TestClock();
      final controller = await checkOnce(
        clock: clock,
        response: const UpdateHttpResponse(
          statusCode: 404,
          body: '<html>Not Found</html>',
        ),
      );
      expect(controller.status, UpdateStatus.noRelease);
      expect(controller.reason, UpdateReason.notFound);
      expect(controller.lastCheckedAt, clock.now);
      expect(controller.release, isNull);
      expect(controller.state.noticePending, isFalse);
      expect(controller.consumeNotice(), isNull);
    });

    test(
      'a draft response is noRelease (not a published stable release)',
      () async {
        final controller = await checkOnce(
          response: jsonResponse(
            releaseJson(draft: true, assets: assetsFor('2.0.0')),
          ),
        );
        expect(controller.status, UpdateStatus.noRelease);
        expect(controller.reason, UpdateReason.draftRelease);
        expect(controller.release, isNull);
        expect(controller.consumeNotice(), isNull);
      },
    );

    test('a pre-release response is noRelease', () async {
      final controller = await checkOnce(
        response: jsonResponse(
          releaseJson(prerelease: true, assets: assetsFor('2.0.0')),
        ),
      );
      expect(controller.status, UpdateStatus.noRelease);
      expect(controller.reason, UpdateReason.prereleaseRelease);
    });

    test('draft/prerelease are ignored before tag validation', () async {
      final controller = await checkOnce(
        response: jsonResponse(releaseJson(tag: 'not-a-tag', draft: true)),
      );
      expect(controller.status, UpdateStatus.noRelease);
      expect(controller.reason, UpdateReason.draftRelease);
    });
  });

  group('invalid tag', () {
    test('non-contract tags fail closed without retrying', () async {
      for (final tag in <String>[
        '2.0.0',
        'v2.0',
        'v2.0.0-rc.1',
        'v2.0.0+build.1',
        'v02.0.0',
        'v2.0.0 ',
        'v2.0.0\n',
        'V2.0.0',
      ]) {
        final transport = FakeTransport(<Object>[
          jsonResponse(releaseJson(tag: tag, assets: assetsFor('2.0.0'))),
        ]);
        final controller = await buildController(transport: transport);
        final result = await controller.checkNow();
        expect(result.requestSent, isTrue);
        expect(
          controller.status,
          UpdateStatus.failed,
          reason: 'tag $tag should fail',
        );
        expect(controller.reason, UpdateReason.invalidTag);
        expect(controller.lastCheckedAt, isNotNull);
        expect(controller.release, isNull);
        expect(controller.consumeNotice(), isNull);
        expect(transport.callCount, 1, reason: 'tag $tag must not retry');
      }
    });

    test('missing or non-string tag_name is invalidTag', () async {
      for (final body in <String>[
        '{"assets": []}',
        '{"tag_name": 123, "assets": []}',
        '{"tag_name": null, "assets": []}',
      ]) {
        final controller = await checkOnce(
          response: UpdateHttpResponse(statusCode: 200, body: body),
        );
        expect(controller.status, UpdateStatus.failed);
        expect(controller.reason, UpdateReason.invalidTag);
      }
    });
  });

  group('asset matching on a newer release', () {
    test('missing Windows asset is noAsset and never prompts', () async {
      final assets = assetsFor('2.0.0')
          .where(
            (asset) =>
                asset['name'] != 'personal-music-2.0.0-windows-x64-setup.exe',
          )
          .toList();
      final controller = await checkOnce(
        response: releaseResponse(assets: assets),
      );
      expect(controller.status, UpdateStatus.noAsset);
      expect(controller.reason, UpdateReason.assetMissing);
      expect(controller.release!.versionText, '2.0.0');
      expect(controller.release!.assetName, isNull);
      expect(controller.state.noticePending, isFalse);
      expect(controller.consumeNotice(), isNull);
    });

    test('duplicate matching assets are noAsset (ambiguous)', () async {
      final windows = assetsFor('2.0.0').firstWhere(
        (asset) =>
            asset['name'] == 'personal-music-2.0.0-windows-x64-setup.exe',
      );
      final controller = await checkOnce(
        response: releaseResponse(
          assets: <Map<String, Object?>>[windows, windows],
        ),
      );
      expect(controller.status, UpdateStatus.noAsset);
      expect(controller.reason, UpdateReason.assetDuplicate);
      expect(controller.release!.assetName, isNull);
      expect(controller.consumeNotice(), isNull);
    });

    test('only wrong-platform or wrong-suffix assets are noAsset', () async {
      final controller = await checkOnce(
        response: releaseResponse(
          assets: <Map<String, Object?>>[
            <String, Object?>{
              'name': 'personal-music-2.0.0-windows-x64-setup.msi',
            },
            <String, Object?>{
              'name': 'personal-music-2.0.0-windows-arm64-setup.exe',
            },
            <String, Object?>{
              'name': 'personal-music-2.0.0-windows-x64-portable.exe',
            },
            <String, Object?>{
              'name': 'personal-music-2.0.0-android-universal.apk',
            },
            <String, Object?>{'name': 'SHA256SUMS.txt'},
          ],
        ),
      );
      expect(controller.status, UpdateStatus.noAsset);
      expect(controller.reason, UpdateReason.assetMissing);
    });

    test('case-sensitive asset names fail closed', () async {
      final controller = await checkOnce(
        response: releaseResponse(
          assets: <Map<String, Object?>>[
            <String, Object?>{
              'name': 'Personal-Music-2.0.0-Windows-x64-setup.exe',
            },
          ],
        ),
      );
      expect(controller.status, UpdateStatus.noAsset);
      expect(controller.reason, UpdateReason.assetMissing);
    });

    test('empty assets list or missing assets field is noAsset', () async {
      final empty = await checkOnce(
        response: jsonResponse(releaseJson(tag: 'v2.0.0', assets: <Object>[])),
      );
      expect(empty.status, UpdateStatus.noAsset);
      expect(empty.reason, UpdateReason.assetMissing);

      final absent = await checkOnce(
        response: jsonResponse(releaseJson(tag: 'v2.0.0')),
      );
      expect(absent.status, UpdateStatus.noAsset);
      expect(absent.reason, UpdateReason.assetMissing);
    });

    test('assets are only consulted when the release is newer', () async {
      final same = await checkOnce(
        response: jsonResponse(releaseJson(tag: 'v2.0.0', assets: <Object>[])),
        version: '2.0.0',
      );
      expect(same.status, UpdateStatus.upToDate);

      final older = await checkOnce(
        response: jsonResponse(releaseJson(tag: 'v2.0.0', assets: <Object>[])),
        version: '3.0.0',
      );
      expect(older.status, UpdateStatus.currentNewer);
    });

    test(
      'non-list assets is invalid JSON, malformed entries are ignored',
      () async {
        final malformed = await checkOnce(
          response: jsonResponse(
            releaseJson(tag: 'v2.0.0', assets: 'not-a-list'),
          ),
        );
        expect(malformed.status, UpdateStatus.failed);
        expect(malformed.reason, UpdateReason.invalidJson);

        final tolerant = await checkOnce(
          response: jsonResponse(
            releaseJson(
              tag: 'v2.0.0',
              assets: <Object?>[
                null,
                'junk',
                <String, Object?>{'name': 42},
                <String, Object?>{
                  'name': 'personal-music-2.0.0-windows-x64-setup.exe',
                },
              ],
            ),
          ),
        );
        expect(tolerant.status, UpdateStatus.updateAvailable);
      },
    );
  });

  group('invalid JSON', () {
    test('non-JSON bodies map to failed/invalidJson without retry', () async {
      for (final body in <String>[
        'not json',
        '',
        '<html>Not JSON</html>',
        '[]',
        'null',
        '"text"',
        '{',
      ]) {
        final transport = FakeTransport(<Object>[
          UpdateHttpResponse(statusCode: 200, body: body),
        ]);
        final controller = await buildController(transport: transport);
        await controller.checkNow();
        expect(
          controller.status,
          UpdateStatus.failed,
          reason: 'body should be invalid JSON',
        );
        expect(controller.reason, UpdateReason.invalidJson);
        expect(controller.release, isNull);
        expect(transport.callCount, 1);
      }
    });
  });

  group('plain-text release fields', () {
    test('notes keep markup literally and strip control characters', () async {
      const rawNotes =
          '<b>Hello</b>\r\n<script>alert(1)</script>\u0000 [link](https://evil.example)\u0007\tend';
      final controller = await checkOnce(
        response: jsonResponse(
          releaseJson(
            tag: 'v2.0.0',
            assets: assetsFor('2.0.0'),
            body: rawNotes,
          ),
        ),
      );
      final notes = controller.release!.notes;
      expect(
        notes,
        '<b>Hello</b>\n<script>alert(1)</script> [link](https://evil.example)\tend',
      );
      expect(notes, contains('<script>'));
      expect(notes, contains('https://evil.example'));
      expect(notes.contains('\u0000'), isFalse);
      expect(notes.contains('\u0007'), isFalse);
    });

    test('release name is single-line sanitized with tag fallback', () async {
      final named = await checkOnce(
        response: jsonResponse(
          releaseJson(
            tag: 'v2.0.0',
            assets: assetsFor('2.0.0'),
            name: '  My\nRelease\u0000  ',
          ),
        ),
      );
      expect(named.release!.releaseName, 'My Release');

      final unnamed = await checkOnce(
        response: jsonResponse(
          releaseJson(tag: 'v2.0.0', assets: assetsFor('2.0.0'), name: '   '),
        ),
      );
      expect(unnamed.release!.releaseName, 'v2.0.0');

      final nullNotes = await checkOnce(
        response: jsonResponse(
          releaseJson(tag: 'v2.0.0', assets: assetsFor('2.0.0'), body: null),
        ),
      );
      expect(nullNotes.release!.notes, '');
    });

    test('notes and names are truncated to their rune budgets', () async {
      final longNotes = 'a' * 2100;
      final longName = 'b' * 200;
      final controller = await checkOnce(
        response: jsonResponse(
          releaseJson(
            tag: 'v2.0.0',
            assets: assetsFor('2.0.0'),
            body: longNotes,
            name: longName,
          ),
        ),
      );
      final notes = controller.release!.notes;
      expect(notes.runes.length, UpdatePolicy.maxReleaseNotesRunes);
      expect(notes.endsWith('\u2026'), isTrue);
      expect(notes.startsWith('aaa'), isTrue);

      final name = controller.release!.releaseName;
      expect(name.runes.length, UpdatePolicy.maxReleaseNameRunes);
      expect(name.endsWith('\u2026'), isTrue);

      final emojiController = await checkOnce(
        response: jsonResponse(
          releaseJson(
            tag: 'v2.0.0',
            assets: assetsFor('2.0.0'),
            body: '\u{1F600}' * 2100,
          ),
        ),
      );
      final emojiNotes = emojiController.release!.notes;
      expect(emojiNotes.runes.length, UpdatePolicy.maxReleaseNotesRunes);
      expect(emojiNotes.endsWith('\u2026'), isTrue);
      expect(emojiNotes.contains('\uFFFD'), isFalse);
    });

    test(
      'remote URLs are ignored; only the fixed API and Releases page exist',
      () async {
        final transport = FakeTransport(<Object>[
          jsonResponse(
            releaseJson(
              tag: 'v2.0.0',
              assets: assetsFor('2.0.0'),
              htmlUrl: 'https://evil.example/release',
              assetsUrl: 'https://evil.example/assets',
              uploadUrl: 'https://evil.example/upload',
            ),
          ),
        ]);
        final controller = await buildController(transport: transport);
        await controller.checkNow();
        final notice = controller.consumeNotice()!;
        expect(notice.downloadPageUrl, UpdatePolicy.releasesPageUrl);
        expect(notice.downloadPageUrl.contains('evil'), isFalse);
        expect(notice.assetName, 'personal-music-2.0.0-windows-x64-setup.exe');
        expect(transport.requestedUrls, <String>[UpdatePolicy.apiUrl]);
        expect(controller.release!.notes.contains('evil'), isFalse);
        await controller.flush();
      },
    );
  });

  group('invalid local version', () {
    test(
      'automatic checks are skipped and manual checks fail closed',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[releaseResponse()]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
          version: 'not-a-version',
        );
        expect(controller.localVersion, isNull);
        expect(controller.state.hasValidLocalVersion, isFalse);
        expect(controller.status, UpdateStatus.notChecked);

        clock.advance(UpdatePolicy.startupDelay);
        final auto = await controller.maybeAutoCheck();
        expect(auto.outcome, AutoCheckOutcome.invalidLocalVersion);
        expect(transport.callCount, 0);

        final result = await controller.checkNow();
        expect(result.requestSent, isTrue);
        expect(controller.status, UpdateStatus.failed);
        expect(controller.reason, UpdateReason.invalidLocalVersion);
        expect(controller.release, isNull);
        expect(controller.consumeNotice(), isNull);
        expect(transport.callCount, 1);
      },
    );
  });

  group('derived status', () {
    test(
      'autoCheckDisabled replaces notChecked until a manual result exists',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[releaseResponse()]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
          autoCheckEnabled: false,
        );
        expect(controller.status, UpdateStatus.autoCheckDisabled);
        expect(controller.autoCheckEnabled, isFalse);
        expect(controller.state.autoCheckDisabled, isTrue);

        await controller.setAutoCheckEnabled(true);
        expect(controller.status, UpdateStatus.notChecked);
        await controller.setAutoCheckEnabled(false);
        expect(controller.status, UpdateStatus.autoCheckDisabled);

        await controller.checkNow();
        expect(controller.status, UpdateStatus.updateAvailable);
        expect(controller.state.autoCheckDisabled, isTrue);
        expect(controller.lastCheckedAt, clock.now);
        await controller.flush();
      },
    );

    test('checking is visible while the request is in flight', () async {
      final completer = Completer<UpdateHttpResponse>();
      final clock = TestClock();
      final transport = FakeTransport(<Object>[completer.future]);
      final controller = await buildController(
        transport: transport,
        clock: clock,
      );
      final seen = <UpdateStatus>[];
      controller.addListener(() {
        seen.add(controller.status);
      });

      final future = controller.checkNow();
      expect(controller.status, UpdateStatus.checking);
      expect(controller.checking, isTrue);
      expect(controller.lastCheckedAt, isNull);

      completer.complete(releaseResponse());
      final result = await future;
      expect(result.requestSent, isTrue);
      expect(controller.status, UpdateStatus.updateAvailable);
      expect(controller.checking, isFalse);
      expect(seen, <UpdateStatus>[
        UpdateStatus.checking,
        UpdateStatus.updateAvailable,
      ]);
    });
  });
}
