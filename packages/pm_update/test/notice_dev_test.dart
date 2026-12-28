import 'package:pm_update/pm_update.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

void main() {
  group('once-per-version notice', () {
    test('a new version produces one notice, then stays silent', () async {
      final clock = TestClock();
      final transport = FakeTransport(<Object>[
        releaseResponse(tag: 'v2.0.0'),
        releaseResponse(tag: 'v2.0.0'),
        releaseResponse(tag: 'v2.1.0'),
      ]);
      final controller = await buildController(
        transport: transport,
        clock: clock,
      );

      await controller.checkNow();
      expect(controller.status, UpdateStatus.updateAvailable);
      expect(controller.state.noticePending, isTrue);

      final notice = controller.consumeNotice();
      expect(notice, isNotNull);
      expect(notice!.version, '2.0.0');
      expect(notice.tagName, 'v2.0.0');
      expect(notice.releaseName, 'personal-music 2.0.0');
      expect(notice.notes, 'Plain notes');
      expect(notice.publishedAt, '2026-12-28T00:00:00Z');
      expect(notice.assetName, 'personal-music-2.0.0-windows-x64-setup.exe');
      expect(notice.downloadPageUrl, UpdatePolicy.releasesPageUrl);
      expect(controller.lastNotifiedVersion, '2.0.0');
      expect(controller.state.noticePending, isFalse);

      expect(controller.consumeNotice(), isNull);

      clock.advance(UpdatePolicy.manualCooldown);
      await controller.checkNow();
      expect(controller.status, UpdateStatus.updateAvailable);
      expect(controller.state.noticePending, isFalse);
      expect(controller.consumeNotice(), isNull);
      expect(controller.lastNotifiedVersion, '2.0.0');

      clock.advance(UpdatePolicy.manualCooldown);
      await controller.checkNow();
      expect(controller.status, UpdateStatus.updateAvailable);
      expect(controller.release!.versionText, '2.1.0');
      expect(controller.state.noticePending, isTrue);
      final next = controller.consumeNotice();
      expect(next, isNotNull);
      expect(next!.version, '2.1.0');
      expect(controller.lastNotifiedVersion, '2.1.0');
      expect(controller.consumeNotice(), isNull);
      expect(transport.callCount, 3);
      await controller.flush();
    });

    test(
      'takeUpdateNotice is an alias with the same once-per-version semantics',
      () async {
        final transport = FakeTransport(<Object>[
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final controller = await buildController(transport: transport);
        await controller.checkNow();

        final first = controller.takeUpdateNotice();
        expect(first, isNotNull);
        expect(first!.version, '2.0.0');
        expect(controller.takeUpdateNotice(), isNull);
        await controller.flush();
      },
    );

    test('an automatic discovery also yields exactly one notice', () async {
      final clock = TestClock();
      final transport = FakeTransport(<Object>[
        releaseResponse(tag: 'v2.0.0'),
        releaseResponse(tag: 'v2.0.0'),
      ]);
      final controller = await buildController(
        transport: transport,
        clock: clock,
      );
      clock.advance(UpdatePolicy.startupDelay);
      final auto = await controller.maybeAutoCheck();
      expect(auto.outcome, AutoCheckOutcome.checked);
      expect(controller.status, UpdateStatus.updateAvailable);
      expect(controller.state.noticePending, isTrue);

      final notice = controller.consumeNotice();
      expect(notice, isNotNull);
      expect(notice!.version, '2.0.0');
      expect(controller.consumeNotice(), isNull);

      final manual = await controller.checkNow();
      expect(manual.requestSent, isTrue);
      expect(controller.consumeNotice(), isNull);
      await controller.flush();
    });

    test('no notice is produced for non-update outcomes', () async {
      final transportA = FakeTransport(<Object>[
        const UpdateHttpResponse(statusCode: 404, body: 'none'),
      ]);
      final noRelease = await buildController(transport: transportA);
      await noRelease.checkNow();
      expect(noRelease.status, UpdateStatus.noRelease);
      expect(noRelease.consumeNotice(), isNull);

      final transportB = FakeTransport(<Object>[
        const UpdateHttpResponse(
          statusCode: 403,
          body: 'limit',
          headers: <String, String>{'Retry-After': '5'},
        ),
      ]);
      final rateLimited = await buildController(transport: transportB);
      await rateLimited.checkNow();
      expect(rateLimited.status, UpdateStatus.rateLimited);
      expect(rateLimited.consumeNotice(), isNull);

      final transportC = FakeTransport(<Object>[
        releaseResponse(tag: 'v2.0.0'),
        releaseResponse(tag: 'v2.0.0'),
      ]);
      final noAsset = await buildController(transport: transportC);
      await noAsset.checkNow();
      expect(noAsset.status, UpdateStatus.updateAvailable);
      // Consume once, then a noAsset release must not revive the notice.
      expect(noAsset.consumeNotice(), isNotNull);

      final noAssetController = await buildController(
        transport: FakeTransport(<Object>[
          jsonResponse(releaseJson(tag: 'v2.0.0', assets: <Object>[])),
        ]),
      );
      await noAssetController.checkNow();
      expect(noAssetController.status, UpdateStatus.noAsset);
      expect(noAssetController.consumeNotice(), isNull);
      expect(noAssetController.lastNotifiedVersion, isNull);

      final upToDate = await buildController(
        transport: FakeTransport(<Object>[releaseResponse(tag: 'v2.0.0')]),
        version: '2.0.0',
      );
      await upToDate.checkNow();
      expect(upToDate.status, UpdateStatus.upToDate);
      expect(upToDate.consumeNotice(), isNull);

      final newerLocal = await buildController(
        transport: FakeTransport(<Object>[releaseResponse(tag: 'v2.0.0')]),
        version: '3.0.0',
      );
      await newerLocal.checkNow();
      expect(newerLocal.status, UpdateStatus.currentNewer);
      expect(newerLocal.consumeNotice(), isNull);

      final failed = await buildController(
        transport: FakeTransport(<Object>[
          const UpdateHttpResponse(statusCode: 500, body: 'one'),
          const UpdateHttpResponse(statusCode: 500, body: 'two'),
        ]),
      );
      await failed.checkNow();
      expect(failed.status, UpdateStatus.failed);
      expect(failed.consumeNotice(), isNull);
    });

    test('a current-newer result never produces a downgrade notice', () async {
      final transport = FakeTransport(<Object>[releaseResponse(tag: 'v1.9.0')]);
      final controller = await buildController(
        transport: transport,
        version: '2.0.0',
      );
      await controller.checkNow();
      expect(controller.status, UpdateStatus.currentNewer);
      expect(controller.state.noticePending, isFalse);
      expect(controller.consumeNotice(), isNull);
      expect(controller.lastNotifiedVersion, isNull);
      expect(controller.release!.versionText, '1.9.0');
      expect(controller.release!.assetName, isNull);
    });
  });

  group('development builds', () {
    test(
      'isDevBuild=true shows dev mode and blocks automatic checks',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
          isDevBuild: true,
        );
        expect(controller.isDevBuild, isTrue);
        expect(controller.state.autoCheckDisabled, isTrue);
        expect(controller.status, UpdateStatus.autoCheckDisabled);

        clock.advance(UpdatePolicy.startupDelay);
        final auto = await controller.maybeAutoCheck();
        expect(auto.outcome, AutoCheckOutcome.devBuild);
        expect(transport.callCount, 0);
        expect(controller.lastCheckedAt, isNull);
      },
    );

    test(
      'manual check on a dev build reports status but never notifies',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
          isDevBuild: true,
        );
        final result = await controller.checkNow();
        expect(result.requestSent, isTrue);
        expect(controller.status, UpdateStatus.updateAvailable);
        expect(controller.release!.versionText, '2.0.0');
        expect(controller.state.noticePending, isFalse);
        expect(controller.consumeNotice(), isNull);
        expect(controller.takeUpdateNotice(), isNull);
        expect(controller.lastNotifiedVersion, isNull);
        expect(controller.lastCheckedAt, clock.now);
        expect(transport.callCount, 1);
        await controller.flush();

        final second = await buildController(
          transport: FakeTransport(<Object>[releaseResponse(tag: 'v2.0.0')]),
          clock: clock,
          isDevBuild: true,
        );
        await second.checkNow();
        expect(second.consumeNotice(), isNull);
      },
    );

    test(
      'a dev marker in the version enables dev mode without the flag',
      () async {
        for (final version in <String>[
          '1.0.0-dev',
          '1.0.0-dev.1',
          '1.0.0+dev',
          'v1.0.0-dev.20261228',
        ]) {
          final clock = TestClock();
          final transport = FakeTransport(<Object>[
            releaseResponse(tag: 'v2.0.0'),
          ]);
          final controller = await buildController(
            transport: transport,
            clock: clock,
            version: version,
          );
          expect(controller.isDevBuild, isTrue, reason: version);
          expect(
            controller.status,
            UpdateStatus.autoCheckDisabled,
            reason: version,
          );
          clock.advance(UpdatePolicy.startupDelay);
          final auto = await controller.maybeAutoCheck();
          expect(auto.outcome, AutoCheckOutcome.devBuild, reason: version);
          expect(transport.callCount, 0, reason: version);
        }
      },
    );

    test(
      'a versioned dev build still allows manual checks without notice',
      () async {
        final transport = FakeTransport(<Object>[
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final controller = await buildController(
          transport: transport,
          version: '1.0.0-dev.1',
        );
        expect(controller.isDevBuild, isTrue);
        expect(controller.localVersion!.prerelease, <String>['dev', '1']);
        final result = await controller.checkNow();
        expect(result.requestSent, isTrue);
        expect(controller.status, UpdateStatus.updateAvailable);
        expect(controller.consumeNotice(), isNull);
        expect(controller.lastNotifiedVersion, isNull);
        expect(transport.callCount, 1);
      },
    );

    test(
      'a stable-looking version with isDevBuild=false is not a dev build',
      () async {
        final transport = FakeTransport(<Object>[
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final controller = await buildController(
          transport: transport,
          version: '1.0.0',
        );
        expect(controller.isDevBuild, isFalse);
        expect(controller.status, UpdateStatus.notChecked);
        await controller.checkNow();
        expect(controller.consumeNotice(), isNotNull);
        await controller.flush();
      },
    );
  });
}
