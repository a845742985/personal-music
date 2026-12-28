import 'dart:convert';

import 'package:pm_update/pm_update.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

void main() {
  group('persistence round-trip', () {
    test('preferences, result and notice marker survive a restart', () async {
      final store = MemoryPrefsStore();
      final clock = TestClock();
      final transportA = FakeTransport(<Object>[
        releaseResponse(tag: 'v2.0.0'),
      ]);
      final first = await buildController(
        transport: transportA,
        clock: clock,
        prefs: store,
        autoCheckEnabled: false,
      );
      await first.setAutoCheckEnabled(true);
      await first.checkNow();
      final notice = first.consumeNotice();
      expect(notice, isNotNull);
      await first.flush();

      final raw = store.data;
      expect(raw, isNotNull);
      final decoded = jsonDecode(raw!) as Map<String, dynamic>;
      expect(decoded['schema'], 1);
      expect(decoded['localVersionKey'], '1.0.0');
      expect(decoded['disclosureSeen'], isTrue);
      expect(decoded['autoCheckEnabled'], isTrue);
      expect(decoded['lastResult'], 'updateAvailable');
      expect(decoded['lastNotifiedVersion'], '2.0.0');
      expect(
        (decoded['release'] as Map<String, dynamic>)['assetName'],
        'personal-music-2.0.0-windows-x64-setup.exe',
      );

      final transportB = FakeTransport(<Object>[
        releaseResponse(tag: 'v2.0.0'),
      ]);
      final second = await buildController(
        transport: transportB,
        clock: clock,
        prefs: store,
      );
      expect(second.disclosureSeen, isTrue);
      expect(second.autoCheckEnabled, isTrue);
      expect(second.status, UpdateStatus.updateAvailable);
      expect(second.reason, UpdateReason.none);
      expect(second.lastCheckedAt, clock.now);
      expect(second.lastAutoCheckAt, isNull);
      expect(second.lastAutoCheckFailed, isFalse);
      expect(second.lastNotifiedVersion, '2.0.0');
      expect(second.state.noticePending, isFalse);
      expect(second.consumeNotice(), isNull);

      final release = second.release!;
      expect(release.versionText, '2.0.0');
      expect(release.tagName, 'v2.0.0');
      expect(release.releaseName, 'personal-music 2.0.0');
      expect(release.notes, 'Plain notes');
      expect(release.publishedAt, '2026-12-28T00:00:00Z');
      expect(release.assetName, 'personal-music-2.0.0-windows-x64-setup.exe');

      // Manual cooldown is in-memory only, so the new controller may check now.
      final again = await second.checkNow();
      expect(again.requestSent, isTrue);
      expect(transportB.callCount, 1);
      expect(second.consumeNotice(), isNull);
      await second.flush();
    });

    test(
      'automatic failure record and lastAutoCheckAt survive a restart',
      () async {
        final store = MemoryPrefsStore();
        final clockA = TestClock();
        final first = await buildController(
          transport: FakeTransport(<Object>[
            const UpdateHttpResponse(statusCode: 500, body: 'one'),
            const UpdateHttpResponse(statusCode: 500, body: 'two'),
          ]),
          clock: clockA,
          prefs: store,
        );
        clockA.advance(UpdatePolicy.startupDelay);
        final auto = await first.maybeAutoCheck();
        expect(auto.outcome, AutoCheckOutcome.checked);
        expect(first.lastAutoCheckFailed, isTrue);
        await first.flush();
        final failedAt = testStart.add(UpdatePolicy.startupDelay);

        final clockB = TestClock(testStart.add(const Duration(seconds: 20)));
        final transportB = FakeTransport(<Object>[
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final second = await buildController(
          transport: transportB,
          clock: clockB,
          prefs: store,
        );
        expect(second.lastAutoCheckFailed, isTrue);
        expect(second.reason, UpdateReason.serverError);
        expect(second.status, UpdateStatus.failed);
        expect(second.lastAutoCheckAt, failedAt);
        expect(second.lastCheckedAt, failedAt);

        clockB.advance(UpdatePolicy.startupDelay);
        final stillBlocked = await second.maybeAutoCheck();
        expect(stillBlocked.outcome, AutoCheckOutcome.intervalNotElapsed);
        expect(transportB.callCount, 0);

        clockB.advance(const Duration(hours: 24));
        final retried = await second.maybeAutoCheck();
        expect(retried.outcome, AutoCheckOutcome.checked);
        expect(transportB.callCount, 1);
        expect(second.status, UpdateStatus.updateAvailable);
        expect(second.lastAutoCheckFailed, isFalse);
        await second.flush();
      },
    );

    test('rate-limit pause and until survive a restart', () async {
      final store = MemoryPrefsStore();
      final clockA = TestClock();
      final first = await buildController(
        transport: FakeTransport(<Object>[
          const UpdateHttpResponse(
            statusCode: 429,
            body: 'limit',
            headers: <String, String>{'Retry-After': '120'},
          ),
        ]),
        clock: clockA,
        prefs: store,
      );
      await first.checkNow();
      expect(first.status, UpdateStatus.rateLimited);
      await first.flush();

      final clockB = TestClock(testStart.add(const Duration(seconds: 10)));
      final transportB = FakeTransport(<Object>[
        releaseResponse(tag: 'v2.0.0'),
      ]);
      final second = await buildController(
        transport: transportB,
        clock: clockB,
        prefs: store,
      );
      expect(
        second.rateLimitedUntil,
        testStart.add(const Duration(seconds: 120)),
      );
      expect(second.rateLimitedActive, isTrue);
      expect(second.status, UpdateStatus.rateLimited);
      expect(second.lastCheckedAt, testStart);

      // The persisted pause still suspends automatic checks after the ~15 s
      // startup delay.
      clockB.advance(UpdatePolicy.startupDelay);
      final auto = await second.maybeAutoCheck();
      expect(auto.outcome, AutoCheckOutcome.rateLimited);
      expect(transportB.callCount, 0);
      expect(second.lastAutoCheckAt, isNull);

      // Manual checks are not paused; the manual cooldown is not persisted, so
      // a new controller may send immediately. This 200 clears the pause.
      expect(second.rateLimitedActive, isTrue);
      final manual = await second.checkNow();
      expect(manual.requestSent, isTrue);
      expect(transportB.callCount, 1);
      expect(second.status, UpdateStatus.updateAvailable);
      expect(second.rateLimitedUntil, isNull);
      expect(second.lastCheckedAt, clockB.now);
      await second.flush();
    });

    test(
      'changing the local version discards only the cached result',
      () async {
        final store = MemoryPrefsStore();
        final clock = TestClock();
        final first = await buildController(
          transport: FakeTransport(<Object>[releaseResponse(tag: 'v2.0.0')]),
          clock: clock,
          prefs: store,
        );
        await first.checkNow();
        expect(first.consumeNotice(), isNotNull);
        await first.flush();

        final second = await buildController(
          transport: FakeTransport(),
          clock: clock,
          prefs: store,
          version: '2.0.0',
        );
        expect(second.disclosureSeen, isTrue);
        expect(second.autoCheckEnabled, isTrue);
        expect(second.status, UpdateStatus.notChecked);
        expect(second.reason, UpdateReason.none);
        expect(second.release, isNull);
        expect(second.lastCheckedAt, clock.now);
        expect(second.lastNotifiedVersion, '2.0.0');
        expect(second.consumeNotice(), isNull);
      },
    );

    test('build metadata changes do not discard the cached result', () async {
      final store = MemoryPrefsStore();
      final clock = TestClock();
      final first = await buildController(
        transport: FakeTransport(<Object>[releaseResponse(tag: 'v2.0.0')]),
        clock: clock,
        prefs: store,
        version: '1.0.0+1',
      );
      await first.checkNow();
      await first.flush();

      final second = await buildController(
        transport: FakeTransport(),
        clock: clock,
        prefs: store,
        version: '1.0.0+2',
      );
      expect(second.status, UpdateStatus.updateAvailable);
      expect(second.release!.versionText, '2.0.0');
    });
  });

  group('corrupt or failing persistence never breaks the controller', () {
    test('invalid JSON and unsupported schema fall back to defaults', () async {
      final store = MemoryPrefsStore();
      store.data = 'not json';
      final clock = TestClock();
      final first = await UpdateController.open(
        currentVersion: '1.0.0',
        platform: UpdatePlatform.windowsX64,
        transport: FakeTransport(),
        prefs: store,
        clock: clock.call,
      );
      expect(first.disclosureSeen, isFalse);
      expect(first.autoCheckEnabled, isTrue);
      expect(first.status, UpdateStatus.notChecked);
      expect(first.lastNotifiedVersion, isNull);

      store.data = jsonEncode(<String, Object?>{
        'schema': 99,
        'localVersionKey': '1.0.0',
        'disclosureSeen': true,
        'autoCheckEnabled': false,
        'lastResult': 'updateAvailable',
      });
      final second = await UpdateController.open(
        currentVersion: '1.0.0',
        platform: UpdatePlatform.windowsX64,
        transport: FakeTransport(),
        prefs: store,
        clock: clock.call,
      );
      expect(second.disclosureSeen, isFalse);
      expect(second.autoCheckEnabled, isTrue);
      expect(second.status, UpdateStatus.notChecked);
    });

    test(
      'wrong field types and unsupported values are ignored field-by-field',
      () async {
        final store = MemoryPrefsStore();
        store.data = jsonEncode(<String, Object?>{
          'schema': 1,
          'localVersionKey': '1.0.0',
          'disclosureSeen': 'yes',
          'autoCheckEnabled': 'no',
          'lastCheckedAt': 'bad-date',
          'lastAutoCheckAt': 123,
          'lastAutoCheckFailed': 'yes',
          'rateLimitedUntil': null,
          'lastNotifiedVersion': 'nope',
          'lastResult': 'checking',
          'reason': 'bogus',
          'release': <String, Object?>{'version': '2.0.0'},
        });
        final clock = TestClock();
        final controller = await UpdateController.open(
          currentVersion: '1.0.0',
          platform: UpdatePlatform.windowsX64,
          transport: FakeTransport(),
          prefs: store,
          clock: clock.call,
        );
        expect(controller.disclosureSeen, isFalse);
        expect(controller.autoCheckEnabled, isTrue);
        expect(controller.lastCheckedAt, isNull);
        expect(controller.lastAutoCheckAt, isNull);
        expect(controller.lastAutoCheckFailed, isFalse);
        expect(controller.lastNotifiedVersion, isNull);
        expect(controller.reason, UpdateReason.none);
        expect(controller.release, isNull);
        expect(controller.status, UpdateStatus.notChecked);
      },
    );

    test(
      'updateAvailable without a valid release is reset to notChecked',
      () async {
        final base = <String, Object?>{
          'schema': 1,
          'localVersionKey': '1.0.0',
          'disclosureSeen': true,
          'autoCheckEnabled': false,
          'lastCheckedAt': '2026-12-28T02:00:00.000Z',
          'lastResult': 'updateAvailable',
          'reason': 'none',
        };
        final cases = <Map<String, Object?>>[
          base,
          <String, Object?>{
            ...base,
            'release': <String, Object?>{
              'version': '2.0.0',
              'tagName': 'v2.0.0',
              'assetName': null,
            },
          },
          <String, Object?>{
            ...base,
            'release': <String, Object?>{
              'version': '2.0.0',
              'tagName': 'v2.0.0',
              'assetName': 'personal-music-2.0.0-android-universal.apk',
            },
          },
          <String, Object?>{
            ...base,
            'release': <String, Object?>{
              'version': '2.0.0',
              'tagName': 'v9.9.9',
              'assetName': 'personal-music-2.0.0-windows-x64-setup.exe',
            },
          },
          // Older than the local version: must never produce a downgrade notice.
          <String, Object?>{
            ...base,
            'release': <String, Object?>{
              'version': '0.9.0',
              'tagName': 'v0.9.0',
              'assetName': 'personal-music-0.9.0-windows-x64-setup.exe',
            },
          },
          // Equal to the local version: not an update.
          <String, Object?>{
            ...base,
            'release': <String, Object?>{
              'version': '1.0.0',
              'tagName': 'v1.0.0',
              'assetName': 'personal-music-1.0.0-windows-x64-setup.exe',
            },
          },
        ];
        final clock = TestClock();
        for (final payload in cases) {
          final store = MemoryPrefsStore()..data = jsonEncode(payload);
          final controller = await UpdateController.open(
            currentVersion: '1.0.0',
            platform: UpdatePlatform.windowsX64,
            transport: FakeTransport(),
            prefs: store,
            clock: clock.call,
          );
          expect(controller.state.lastResult, UpdateStatus.notChecked);
          expect(controller.status, UpdateStatus.autoCheckDisabled);
          expect(controller.release, isNull);
          expect(controller.lastCheckedAt, DateTime.utc(2026, 12, 28, 2));
          expect(controller.disclosureSeen, isTrue);
          expect(controller.autoCheckEnabled, isFalse);
          expect(controller.consumeNotice(), isNull);
        }
      },
    );

    test(
      'a corrupted persisted updateAvailable with a release not newer than local never notifies',
      () async {
        // Reproduces the QA probe: local 1.0.0, stored updateAvailable for 0.9.0
        // with an otherwise well-formed Windows asset name.
        final store = MemoryPrefsStore()
          ..data = jsonEncode(<String, Object?>{
            'schema': 1,
            'localVersionKey': '1.0.0',
            'disclosureSeen': true,
            'autoCheckEnabled': true,
            'lastCheckedAt': '2026-12-28T02:00:00.000Z',
            'lastResult': 'updateAvailable',
            'reason': 'none',
            'release': <String, Object?>{
              'version': '0.9.0',
              'tagName': 'v0.9.0',
              'assetName': 'personal-music-0.9.0-windows-x64-setup.exe',
              'releaseName': 'old release',
              'notes': 'old notes',
            },
          });
        final clock = TestClock();
        final controller = await UpdateController.open(
          currentVersion: '1.0.0',
          platform: UpdatePlatform.windowsX64,
          transport: FakeTransport(),
          prefs: store,
          clock: clock.call,
        );
        expect(controller.state.lastResult, UpdateStatus.notChecked);
        expect(controller.status, UpdateStatus.notChecked);
        expect(controller.reason, UpdateReason.none);
        expect(controller.release, isNull);
        expect(controller.lastCheckedAt, DateTime.utc(2026, 12, 28, 2));
        expect(controller.state.noticePending, isFalse);
        expect(controller.consumeNotice(), isNull);
        expect(controller.lastNotifiedVersion, isNull);
        // Preferences survive the discarded result.
        expect(controller.disclosureSeen, isTrue);
        expect(controller.autoCheckEnabled, isTrue);
      },
    );

    test(
      'a valid persisted updateAvailable keeps the once-per-version notice semantics',
      () async {
        final base = <String, Object?>{
          'schema': 1,
          'localVersionKey': '1.0.0',
          'disclosureSeen': true,
          'autoCheckEnabled': true,
          'lastCheckedAt': '2026-12-28T02:00:00.000Z',
          'lastResult': 'updateAvailable',
          'reason': 'none',
          'release': <String, Object?>{
            'version': '2.0.0',
            'tagName': 'v2.0.0',
            'assetName': 'personal-music-2.0.0-windows-x64-setup.exe',
            'releaseName': 'release 2.0.0',
            'notes': 'notes',
          },
        };
        final clock = TestClock();

        Future<UpdateController> openWith(Map<String, Object?> payload) {
          final store = MemoryPrefsStore()..data = jsonEncode(payload);
          return UpdateController.open(
            currentVersion: '1.0.0',
            platform: UpdatePlatform.windowsX64,
            transport: FakeTransport(),
            prefs: store,
            clock: clock.call,
          );
        }

        // No marker yet: the restored updateAvailable may notify exactly once.
        final fresh = await openWith(base);
        expect(fresh.status, UpdateStatus.updateAvailable);
        expect(fresh.state.noticePending, isTrue);
        final notice = fresh.consumeNotice();
        expect(notice, isNotNull);
        expect(notice!.version, '2.0.0');
        expect(fresh.consumeNotice(), isNull);
        expect(fresh.lastNotifiedVersion, '2.0.0');
        await fresh.flush();

        // Already notified 2.0.0: the valid result reloads but stays silent.
        final alreadyNotified = await openWith(<String, Object?>{
          ...base,
          'lastNotifiedVersion': '2.0.0',
        });
        expect(alreadyNotified.status, UpdateStatus.updateAvailable);
        expect(alreadyNotified.lastNotifiedVersion, '2.0.0');
        expect(alreadyNotified.state.noticePending, isFalse);
        expect(alreadyNotified.consumeNotice(), isNull);

        // A marker for an older version does not suppress the newer one.
        final olderMarker = await openWith(<String, Object?>{
          ...base,
          'lastNotifiedVersion': '1.5.0',
        });
        final newer = olderMarker.consumeNotice();
        expect(newer, isNotNull);
        expect(newer!.version, '2.0.0');
        expect(olderMarker.lastNotifiedVersion, '2.0.0');
        expect(olderMarker.consumeNotice(), isNull);
      },
    );

    test(
      'persisted cached results must agree with the local version comparison',
      () async {
        Map<String, Object?> payload({
          required String status,
          required String releaseVersion,
          String? assetName,
        }) {
          return <String, Object?>{
            'schema': 1,
            'localVersionKey': '1.0.0',
            'disclosureSeen': true,
            'autoCheckEnabled': true,
            'lastResult': status,
            'reason': 'none',
            'release': <String, Object?>{
              'version': releaseVersion,
              'tagName': 'v$releaseVersion',
              'assetName': ?assetName,
              'releaseName': 'release',
              'notes': 'notes',
            },
          };
        }

        final clock = TestClock();
        Future<UpdateController> openWith(Map<String, Object?> data) {
          final store = MemoryPrefsStore()..data = jsonEncode(data);
          return UpdateController.open(
            currentVersion: '1.0.0',
            platform: UpdatePlatform.windowsX64,
            transport: FakeTransport(),
            prefs: store,
            clock: clock.call,
          );
        }

        // Valid combinations survive.
        final upToDate = await openWith(
          payload(status: 'upToDate', releaseVersion: '1.0.0'),
        );
        expect(upToDate.status, UpdateStatus.upToDate);
        expect(upToDate.release!.versionText, '1.0.0');

        final currentNewer = await openWith(
          payload(status: 'currentNewer', releaseVersion: '0.9.0'),
        );
        expect(currentNewer.status, UpdateStatus.currentNewer);

        final noAsset = await openWith(
          payload(status: 'noAsset', releaseVersion: '2.0.0'),
        );
        expect(noAsset.status, UpdateStatus.noAsset);

        // Inconsistent combinations are reset to notChecked.
        final badCases = <Map<String, Object?>>[
          payload(status: 'upToDate', releaseVersion: '0.9.0'),
          payload(status: 'currentNewer', releaseVersion: '2.0.0'),
          payload(status: 'noAsset', releaseVersion: '1.0.0'),
          payload(status: 'updateAvailable', releaseVersion: '2.0.0'),
        ];
        for (final data in badCases) {
          final controller = await openWith(data);
          expect(
            controller.state.lastResult,
            UpdateStatus.notChecked,
            reason:
                'status=${data['lastResult']} version=${(data['release'] as Map<String, Object?>)['version']}',
          );
          expect(controller.status, UpdateStatus.notChecked);
          expect(controller.release, isNull);
          expect(controller.consumeNotice(), isNull);
        }
      },
    );

    test('a load failure falls back to defaults without throwing', () async {
      final store = MemoryPrefsStore()..failOnLoad = true;
      final controller = await UpdateController.open(
        currentVersion: '1.0.0',
        platform: UpdatePlatform.windowsX64,
        transport: FakeTransport(),
        prefs: store,
      );
      expect(store.loadCount, 1);
      expect(controller.disclosureSeen, isFalse);
      expect(controller.status, UpdateStatus.notChecked);
    });

    test('a save failure does not break checks, notices or flush', () async {
      final store = MemoryPrefsStore()..failOnSave = true;
      final transport = FakeTransport(<Object>[releaseResponse(tag: 'v2.0.0')]);
      final controller = await buildController(
        transport: transport,
        prefs: store,
      );
      expect(store.saveCount, greaterThan(0));
      final result = await controller.checkNow();
      expect(result.requestSent, isTrue);
      expect(controller.status, UpdateStatus.updateAvailable);
      final notice = controller.consumeNotice();
      expect(notice, isNotNull);
      await controller.flush();
      expect(store.saveCount, greaterThan(0));
      expect(controller.lastNotifiedVersion, '2.0.0');
    });
  });
}
