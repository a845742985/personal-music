import 'dart:async';

import 'package:pm_update/pm_update.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

void main() {
  group('initial state and disclosure gate', () {
    test(
      'fresh controller defaults to notChecked, disclosure pending, auto on',
      () async {
        final clock = TestClock();
        final transport = FakeTransport();
        final controller = await buildController(
          transport: transport,
          clock: clock,
          confirmDisclosure: false,
        );

        expect(controller.status, UpdateStatus.notChecked);
        expect(controller.disclosureSeen, isFalse);
        expect(controller.autoCheckEnabled, isTrue);
        expect(controller.state.autoCheckDisabled, isFalse);
        expect(controller.isDevBuild, isFalse);
        expect(controller.checking, isFalse);
        expect(controller.lastCheckedAt, isNull);
        expect(controller.lastAutoCheckAt, isNull);
        expect(controller.lastAutoCheckFailed, isFalse);
        expect(controller.rateLimitedUntil, isNull);
        expect(controller.lastNotifiedVersion, isNull);
        expect(controller.release, isNull);
        expect(transport.callCount, 0);
      },
    );

    test(
      'no automatic request happens before the disclosure is confirmed',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[releaseResponse()]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
          confirmDisclosure: false,
        );

        clock.advance(UpdatePolicy.startupDelay);
        final blocked = await controller.maybeAutoCheck();
        expect(blocked.outcome, AutoCheckOutcome.disclosurePending);
        expect(transport.callCount, 0);
        expect(controller.lastCheckedAt, isNull);
        expect(controller.lastAutoCheckAt, isNull);

        await controller.markDisclosureSeen();
        expect(controller.disclosureSeen, isTrue);
        expect(controller.autoCheckEnabled, isTrue);
        expect(controller.status, UpdateStatus.notChecked);

        final allowed = await controller.maybeAutoCheck();
        expect(allowed.outcome, AutoCheckOutcome.checked);
        expect(transport.callCount, 1);
        expect(controller.status, UpdateStatus.updateAvailable);
        expect(controller.lastAutoCheckAt, clock.now);
        await controller.flush();
      },
    );

    test(
      'markDisclosureSeen is one-time and default enables automatic checks',
      () async {
        final transport = FakeTransport();
        final controller = await buildController(
          transport: transport,
          confirmDisclosure: false,
        );

        await controller.markDisclosureSeen();
        expect(controller.disclosureSeen, isTrue);
        expect(controller.autoCheckEnabled, isTrue);

        await controller.markDisclosureSeen(autoCheckEnabled: false);
        expect(
          controller.autoCheckEnabled,
          isTrue,
          reason: 'second call ignored',
        );

        await controller.setAutoCheckEnabled(false);
        expect(controller.autoCheckEnabled, isFalse);
        expect(controller.status, UpdateStatus.autoCheckDisabled);
        expect(controller.state.autoCheckDisabled, isTrue);

        await controller.setAutoCheckEnabled(true);
        expect(controller.status, UpdateStatus.notChecked);
      },
    );

    test(
      'confirming with autoCheckEnabled=false disables automatic checks only',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[releaseResponse()]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
          confirmDisclosure: false,
        );
        await controller.markDisclosureSeen(autoCheckEnabled: false);

        expect(controller.disclosureSeen, isTrue);
        expect(controller.autoCheckEnabled, isFalse);
        expect(controller.status, UpdateStatus.autoCheckDisabled);

        clock.advance(UpdatePolicy.startupDelay);
        final auto = await controller.maybeAutoCheck();
        expect(auto.outcome, AutoCheckOutcome.disabled);
        expect(transport.callCount, 0);

        final manual = await controller.checkNow();
        expect(manual.requestSent, isTrue);
        expect(transport.callCount, 1);
        expect(controller.status, UpdateStatus.updateAvailable);
        expect(controller.state.autoCheckDisabled, isTrue);
      },
    );

    test(
      'setAutoCheckEnabled(false) prevents the scheduled automatic check',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[releaseResponse()]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );
        await controller.setAutoCheckEnabled(false);
        clock.advance(UpdatePolicy.startupDelay);
        final auto = await controller.maybeAutoCheck();
        expect(auto.outcome, AutoCheckOutcome.disabled);
        expect(transport.callCount, 0);

        await controller.setAutoCheckEnabled(true);
        final enabledAgain = await controller.maybeAutoCheck();
        expect(enabledAgain.outcome, AutoCheckOutcome.checked);
        expect(transport.callCount, 1);
      },
    );

    test('manual checks work before the disclosure is confirmed', () async {
      final transport = FakeTransport(<Object>[releaseResponse()]);
      final controller = await buildController(
        transport: transport,
        confirmDisclosure: false,
      );
      final result = await controller.checkNow();
      expect(result.requestSent, isTrue);
      expect(controller.status, UpdateStatus.updateAvailable);
      expect(controller.disclosureSeen, isFalse);
    });
  });

  group('automatic check scheduling', () {
    test('automatic checks wait for the 15 second startup delay', () async {
      final clock = TestClock();
      final transport = FakeTransport(<Object>[releaseResponse()]);
      final controller = await buildController(
        transport: transport,
        clock: clock,
      );

      clock.advance(
        UpdatePolicy.startupDelay - const Duration(milliseconds: 1),
      );
      final early = await controller.maybeAutoCheck();
      expect(early.outcome, AutoCheckOutcome.tooEarly);
      expect(transport.callCount, 0);
      expect(controller.lastAutoCheckAt, isNull);

      clock.advance(const Duration(milliseconds: 1));
      final onTime = await controller.maybeAutoCheck();
      expect(onTime.outcome, AutoCheckOutcome.checked);
      expect(transport.callCount, 1);
      expect(controller.status, UpdateStatus.updateAvailable);
      expect(
        controller.lastAutoCheckAt,
        testStart.add(UpdatePolicy.startupDelay),
      );
      expect(controller.lastAutoCheckFailed, isFalse);
    });

    test(
      'at most one automatic check per process, even after 24 hours',
      () async {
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
        final first = await controller.maybeAutoCheck();
        expect(first.outcome, AutoCheckOutcome.checked);

        clock.advance(const Duration(hours: 25));
        final second = await controller.maybeAutoCheck();
        expect(second.outcome, AutoCheckOutcome.alreadyChecked);
        expect(transport.callCount, 1);
      },
    );

    test(
      'persisted lastAutoCheckAt enforces the 24 hour interval across runs',
      () async {
        final store = MemoryPrefsStore();
        final clockA = TestClock();
        final transportA = FakeTransport(<Object>[releaseResponse()]);
        final controllerA = await buildController(
          transport: transportA,
          clock: clockA,
          prefs: store,
        );
        clockA.advance(UpdatePolicy.startupDelay);
        final autoA = await controllerA.maybeAutoCheck();
        expect(autoA.outcome, AutoCheckOutcome.checked);
        await controllerA.flush();
        expect(store.data, isNotNull);

        final clockB = TestClock(testStart.add(const Duration(hours: 23)));
        final transportB = FakeTransport(<Object>[releaseResponse()]);
        final controllerB = await buildController(
          transport: transportB,
          clock: clockB,
          prefs: store,
        );
        expect(controllerB.disclosureSeen, isTrue);
        expect(
          controllerB.lastAutoCheckAt,
          testStart.add(UpdatePolicy.startupDelay),
        );
        clockB.advance(UpdatePolicy.startupDelay);
        final blocked = await controllerB.maybeAutoCheck();
        expect(blocked.outcome, AutoCheckOutcome.intervalNotElapsed);
        expect(transportB.callCount, 0);

        clockB.advance(const Duration(hours: 1));
        final allowed = await controllerB.maybeAutoCheck();
        expect(allowed.outcome, AutoCheckOutcome.checked);
        expect(transportB.callCount, 1);
        expect(controllerB.status, UpdateStatus.updateAvailable);
        expect(controllerB.lastAutoCheckAt, clockB.now);
      },
    );

    test(
      'a failed automatic check uses the single attempt and stays recorded',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[
          const UpdateHttpResponse(statusCode: 500, body: 'one'),
          const UpdateHttpResponse(statusCode: 500, body: 'two'),
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );
        clock.advance(UpdatePolicy.startupDelay);
        final auto = await controller.maybeAutoCheck();
        expect(auto.outcome, AutoCheckOutcome.checked);
        expect(controller.status, UpdateStatus.failed);
        expect(controller.reason, UpdateReason.serverError);
        expect(controller.lastAutoCheckFailed, isTrue);
        expect(transport.callCount, 2);
        expect(controller.consumeNotice(), isNull);

        final again = await controller.maybeAutoCheck();
        expect(again.outcome, AutoCheckOutcome.alreadyChecked);
        expect(transport.callCount, 2);
      },
    );

    test(
      'an active rate-limit pause suspends automatic checks, then resumes',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[
          const UpdateHttpResponse(
            statusCode: 429,
            body: 'limit',
            headers: <String, String>{'Retry-After': '120'},
          ),
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );

        await controller.checkNow();
        expect(controller.status, UpdateStatus.rateLimited);
        expect(transport.callCount, 1);

        clock.advance(const Duration(seconds: 16));
        final paused = await controller.maybeAutoCheck();
        expect(paused.outcome, AutoCheckOutcome.rateLimited);
        expect(transport.callCount, 1);
        expect(controller.lastAutoCheckAt, isNull);

        clock.advance(const Duration(seconds: 105));
        expect(controller.rateLimitedActive, isFalse);
        final resumed = await controller.maybeAutoCheck();
        expect(resumed.outcome, AutoCheckOutcome.checked);
        expect(transport.callCount, 2);
        expect(controller.status, UpdateStatus.updateAvailable);
        expect(controller.lastAutoCheckAt, clock.now);
        expect(controller.rateLimitedUntil, isNull);
        await controller.flush();
      },
    );

    test(
      'scheduleStartupAutoCheck waits ~15s, is idempotent and runs once',
      () async {
        final clock = TestClock();
        final delayer = FakeDelayer();
        final transport = FakeTransport(<Object>[releaseResponse()]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
          delayer: delayer,
        );

        final first = controller.scheduleStartupAutoCheck();
        final second = controller.scheduleStartupAutoCheck();
        expect(identical(first, second), isTrue);
        expect(delayer.requested, <Duration>[UpdatePolicy.startupDelay]);
        expect(transport.callCount, 0);

        clock.advance(UpdatePolicy.startupDelay);
        delayer.completeNext();
        final result = await first;
        expect(result, isNotNull);
        expect(result!.outcome, AutoCheckOutcome.checked);
        expect(transport.callCount, 1);
        expect(controller.status, UpdateStatus.updateAvailable);
        expect(controller.lastCheckedAt, clock.now);
      },
    );

    test(
      'scheduled startup check respects a still-pending disclosure',
      () async {
        final clock = TestClock();
        final delayer = FakeDelayer();
        final transport = FakeTransport(<Object>[releaseResponse()]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
          delayer: delayer,
          confirmDisclosure: false,
        );

        final future = controller.scheduleStartupAutoCheck();
        clock.advance(UpdatePolicy.startupDelay);
        delayer.completeNext();
        final result = await future;
        expect(result!.outcome, AutoCheckOutcome.disclosurePending);
        expect(transport.callCount, 0);
        expect(controller.lastAutoCheckAt, isNull);

        await controller.markDisclosureSeen();
        final later = await controller.maybeAutoCheck();
        expect(later.outcome, AutoCheckOutcome.checked);
        expect(transport.callCount, 1);
      },
    );

    test(
      'scheduleStartupAutoCheck does not re-wait when 15s already elapsed',
      () async {
        final clock = TestClock();
        final delayer = FakeDelayer();
        final transport = FakeTransport(<Object>[releaseResponse()]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
          delayer: delayer,
        );
        clock.advance(const Duration(seconds: 20));

        final result = await controller.scheduleStartupAutoCheck();
        expect(result!.outcome, AutoCheckOutcome.checked);
        expect(delayer.requested, isEmpty);
        expect(transport.callCount, 1);
      },
    );
  });

  group('manual cooldown', () {
    test(
      'manual checks have a 30 second cooldown measured from request start',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[
          releaseResponse(tag: 'v2.0.0'),
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );

        final first = await controller.checkNow();
        expect(first.requestSent, isTrue);
        expect(transport.callCount, 1);
        final checkedAt = controller.lastCheckedAt;

        final blocked = await controller.checkNow();
        expect(blocked.requestSent, isFalse);
        expect(blocked.skippedReason, CheckSkipReason.cooldown);
        expect(blocked.cooldownRemaining, UpdatePolicy.manualCooldown);
        expect(blocked.state.status, UpdateStatus.updateAvailable);
        expect(transport.callCount, 1);
        expect(controller.lastCheckedAt, checkedAt);

        clock.advance(const Duration(seconds: 29));
        final almost = await controller.checkNow();
        expect(almost.skippedReason, CheckSkipReason.cooldown);
        expect(almost.cooldownRemaining, const Duration(seconds: 1));
        expect(transport.callCount, 1);

        clock.advance(const Duration(seconds: 1));
        final second = await controller.checkNow();
        expect(second.requestSent, isTrue);
        expect(transport.callCount, 2);
      },
    );

    test(
      'cooldown counts from the start of a slow request, not its end',
      () async {
        final clock = TestClock();
        final completer = Completer<UpdateHttpResponse>();
        final transport = FakeTransport(<Object>[completer.future]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );

        final pending = controller.checkNow();
        clock.advance(const Duration(seconds: 20));
        completer.complete(releaseResponse(tag: 'v2.0.0'));
        await pending;
        expect(controller.lastCheckedAt, clock.now);

        final blocked = await controller.checkNow();
        expect(blocked.skippedReason, CheckSkipReason.cooldown);
        expect(blocked.cooldownRemaining, const Duration(seconds: 10));
        expect(transport.callCount, 1);
      },
    );

    test(
      'manual checks are not subject to the 24 hour automatic interval',
      () async {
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
        await controller.maybeAutoCheck();
        expect(transport.callCount, 1);

        final manual = await controller.checkNow();
        expect(manual.requestSent, isTrue);
        expect(transport.callCount, 2);
      },
    );

    test(
      'a manual check does not consume the single automatic check',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[
          releaseResponse(tag: 'v2.0.0'),
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );

        await controller.checkNow();
        expect(transport.callCount, 1);
        expect(controller.lastAutoCheckAt, isNull);

        clock.advance(UpdatePolicy.startupDelay);
        final auto = await controller.maybeAutoCheck();
        expect(auto.outcome, AutoCheckOutcome.checked);
        expect(transport.callCount, 2);
        expect(controller.lastAutoCheckAt, clock.now);
      },
    );
  });

  group('single request in flight', () {
    test(
      'a second manual check returns the same Future and sends one request',
      () async {
        final clock = TestClock();
        final completer = Completer<UpdateHttpResponse>();
        final transport = FakeTransport(<Object>[completer.future]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );

        final first = controller.checkNow();
        final second = controller.checkNow();
        expect(identical(first, second), isTrue);
        expect(transport.callCount, 1);
        expect(controller.status, UpdateStatus.checking);

        completer.complete(releaseResponse(tag: 'v2.0.0'));
        final resultA = await first;
        final resultB = await second;
        expect(identical(resultA, resultB), isTrue);
        expect(resultA.requestSent, isTrue);
        expect(transport.callCount, 1);
        expect(controller.status, UpdateStatus.updateAvailable);
      },
    );

    test(
      'automatic check reports inFlight while a manual check is running',
      () async {
        final clock = TestClock();
        final completer = Completer<UpdateHttpResponse>();
        final transport = FakeTransport(<Object>[completer.future]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );
        clock.advance(UpdatePolicy.startupDelay);

        final manualFuture = controller.checkNow();
        final auto = await controller.maybeAutoCheck();
        expect(auto.outcome, AutoCheckOutcome.inFlight);
        expect(transport.callCount, 1);

        completer.complete(releaseResponse(tag: 'v2.0.0'));
        final manual = await manualFuture;
        expect(manual.requestSent, isTrue);
        expect(controller.lastAutoCheckAt, isNull);
        expect(controller.status, UpdateStatus.updateAvailable);
      },
    );

    test(
      'manual check reuses an automatic check that is already in flight',
      () async {
        final clock = TestClock();
        final completer = Completer<UpdateHttpResponse>();
        final transport = FakeTransport(<Object>[completer.future]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );
        clock.advance(UpdatePolicy.startupDelay);

        final autoFuture = controller.maybeAutoCheck();
        final manualFuture = controller.checkNow();
        expect(transport.callCount, 1);
        expect(controller.status, UpdateStatus.checking);

        completer.complete(releaseResponse(tag: 'v2.0.0'));
        final manual = await manualFuture;
        final auto = await autoFuture;
        expect(manual.requestSent, isTrue);
        expect(auto.outcome, AutoCheckOutcome.checked);
        expect(transport.callCount, 1);
        expect(controller.status, UpdateStatus.updateAvailable);
      },
    );
  });

  group('clock rollback and robustness', () {
    test(
      'a clock rollback during the startup wait does not lose the scheduled check',
      () async {
        final clock = TestClock();
        final delayer = FakeDelayer();
        final transport = FakeTransport(<Object>[releaseResponse()]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
          delayer: delayer,
        );
        final scheduled = controller.scheduleStartupAutoCheck();
        expect(delayer.requested, <Duration>[UpdatePolicy.startupDelay]);

        // Wall clock moves back one hour while the 15 s timer is pending. The
        // timer (not wall time) is authoritative for the scheduled check.
        clock.now = clock.now.subtract(const Duration(hours: 1));
        delayer.completeNext();
        final result = await scheduled;
        expect(result, isNotNull);
        expect(result!.outcome, AutoCheckOutcome.checked);
        expect(transport.callCount, 1);
        expect(controller.status, UpdateStatus.updateAvailable);
        expect(controller.lastCheckedAt, clock.now);
        expect(controller.lastAutoCheckAt, clock.now);
        // The startup gate stays elapsed (sticky) after the rollback.
        final after = await controller.maybeAutoCheck();
        expect(after.outcome, AutoCheckOutcome.alreadyChecked);
      },
    );

    test(
      'a future-dated persisted lastAutoCheckAt is treated as elapsed after rollback',
      () async {
        final store = MemoryPrefsStore();
        final clockA = TestClock();
        final first = await buildController(
          transport: FakeTransport(<Object>[releaseResponse(tag: 'v2.0.0')]),
          clock: clockA,
          prefs: store,
        );
        clockA.advance(UpdatePolicy.startupDelay);
        final auto = await first.maybeAutoCheck();
        expect(auto.outcome, AutoCheckOutcome.checked);
        await first.flush();
        final lastAuto = testStart.add(UpdatePolicy.startupDelay);

        // New process whose clock is two hours behind the persisted check time.
        final clockB = TestClock(testStart.subtract(const Duration(hours: 2)));
        final transportB = FakeTransport(<Object>[
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final second = await buildController(
          transport: transportB,
          clock: clockB,
          prefs: store,
        );
        expect(second.lastAutoCheckAt, lastAuto);
        clockB.advance(UpdatePolicy.startupDelay);
        expect(clockB.now.isBefore(lastAuto), isTrue);

        final rolledBack = await second.maybeAutoCheck();
        expect(rolledBack.outcome, AutoCheckOutcome.checked);
        expect(transportB.callCount, 1);
        expect(second.status, UpdateStatus.updateAvailable);
        expect(second.lastAutoCheckAt, clockB.now);
        await second.flush();
      },
    );

    test(
      'a clock rollback does not extend the manual cooldown forever',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[
          releaseResponse(tag: 'v2.0.0'),
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );
        final first = await controller.checkNow();
        expect(first.requestSent, isTrue);

        clock.now = clock.now.subtract(const Duration(hours: 1));
        final second = await controller.checkNow();
        expect(second.requestSent, isTrue);
        expect(second.skippedReason, isNull);
        expect(transport.callCount, 2);
      },
    );

    test(
      'a throwing listener does not break checks or other listeners',
      () async {
        final transport = FakeTransport(<Object>[
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final controller = await buildController(transport: transport);
        var healthyListenerCalls = 0;
        controller.addListener(() {
          throw StateError('listener bug');
        });
        controller.addListener(() {
          healthyListenerCalls++;
        });

        final result = await controller.checkNow();
        expect(result.requestSent, isTrue);
        expect(controller.status, UpdateStatus.updateAvailable);
        expect(healthyListenerCalls, greaterThanOrEqualTo(1));
      },
    );

    test(
      'SystemUpdateDelayer cancel completes the wait without waiting',
      () async {
        const delayer = SystemUpdateDelayer();
        final longWait = delayer.delay(const Duration(hours: 1));
        var completed = false;
        final waiter = longWait.done.then((_) {
          completed = true;
        });
        longWait.cancel();
        await waiter;
        expect(completed, isTrue);
        longWait.cancel(); // idempotent

        final shortWait = delayer.delay(const Duration(milliseconds: 1));
        await shortWait.done;
      },
    );

    test(
      'a throwing completion clock still clears checking and completes the check',
      () async {
        final clock = TestClock();
        var calls = 0;
        DateTime flakyClock() {
          calls++;
          if (calls >= 3) {
            throw StateError('clock failed');
          }
          return clock.now;
        }

        final transport = FakeTransport(<Object>[
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final controller = await UpdateController.open(
          currentVersion: '1.0.0',
          platform: UpdatePlatform.windowsX64,
          transport: transport,
          clock: flakyClock,
          delayer: FakeDelayer(),
        );
        await controller.markDisclosureSeen();

        final result = await controller.checkNow();
        expect(result.requestSent, isTrue);
        expect(controller.checking, isFalse);
        // The result itself survives; only the completion timestamp is unknown.
        expect(controller.status, UpdateStatus.updateAvailable);
        expect(controller.lastCheckedAt, isNull);
        expect(transport.callCount, 1);
      },
    );

    test(
      'an unexpected exception while processing a check settles as failed/internalError',
      () async {
        final clock = TestClock();
        var calls = 0;
        DateTime flakyClock() {
          calls++;
          if (calls >= 3) {
            throw StateError('clock failed while parsing rate-limit headers');
          }
          return clock.now;
        }

        final transport = FakeTransport(<Object>[
          const UpdateHttpResponse(
            statusCode: 403,
            body: 'limit',
            headers: <String, String>{'Retry-After': '60'},
          ),
        ]);
        final controller = await UpdateController.open(
          currentVersion: '1.0.0',
          platform: UpdatePlatform.windowsX64,
          transport: transport,
          clock: flakyClock,
          delayer: FakeDelayer(),
        );
        await controller.markDisclosureSeen();

        final result = await controller.checkNow();
        expect(result.requestSent, isTrue);
        expect(controller.checking, isFalse);
        expect(controller.status, UpdateStatus.failed);
        expect(controller.reason, UpdateReason.internalError);
        expect(controller.lastCheckedAt, isNull);
        expect(controller.rateLimitedUntil, isNull);
        expect(controller.release, isNull);
        expect(transport.callCount, 1);
      },
    );

    test(
      'a failing injected delayer skips the auto check but leaves manual checks usable',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
          delayer: const ThrowingDelayer(),
        );
        final scheduled = await controller.scheduleStartupAutoCheck();
        expect(scheduled, isNull);
        expect(transport.callCount, 0);
        expect(controller.lastAutoCheckAt, isNull);

        clock.advance(UpdatePolicy.startupDelay);
        final manual = await controller.checkNow();
        expect(manual.requestSent, isTrue);
        expect(controller.status, UpdateStatus.updateAvailable);
      },
    );
  });

  group('dispose', () {
    test(
      'after dispose no request is sent and skipped results are returned',
      () async {
        final transport = FakeTransport(<Object>[releaseResponse()]);
        final controller = await buildController(transport: transport);
        var notifications = 0;
        controller.addListener(() {
          notifications++;
        });
        final before = notifications;
        controller.dispose();

        expect(
          (await controller.maybeAutoCheck()).outcome,
          AutoCheckOutcome.disposed,
        );
        final manual = await controller.checkNow();
        expect(manual.requestSent, isFalse);
        expect(manual.skippedReason, CheckSkipReason.disposed);
        expect(controller.consumeNotice(), isNull);
        await controller.markDisclosureSeen();
        await controller.setAutoCheckEnabled(false);
        expect(transport.callCount, 0);
        expect(notifications, before);
      },
    );

    test(
      'dispose cancels the pending startup timer and sends nothing',
      () async {
        final clock = TestClock();
        final delayer = FakeDelayer();
        final transport = FakeTransport(<Object>[releaseResponse()]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
          delayer: delayer,
        );
        final scheduled = controller.scheduleStartupAutoCheck();
        expect(delayer.handles, hasLength(1));
        final handle = delayer.handles.single;
        expect(handle.cancelled, isFalse);
        expect(
          identical(controller.scheduleStartupAutoCheck(), scheduled),
          isTrue,
        );

        controller.dispose();
        expect(handle.cancelled, isTrue);
        expect(handle.finished, isTrue);
        expect(delayer.pendingCount, 0);
        // Cancellation completes the scheduled wait promptly; no clock advance
        // or delayer completion is needed and nothing is requested.
        expect(await scheduled, isNull);
        clock.advance(UpdatePolicy.startupDelay);
        await controller.flush();
        expect(transport.callCount, 0);
        expect(controller.lastCheckedAt, isNull);
        expect(controller.lastAutoCheckAt, isNull);
        expect(controller.status, UpdateStatus.notChecked);
      },
    );

    test(
      'dispose during an in-flight check discards completion, state, prefs and notifications',
      () async {
        final clock = TestClock();
        final store = MemoryPrefsStore();
        final late = Completer<UpdateHttpResponse>();
        final transport = FakeTransport(<Object>[
          releaseResponse(tag: 'v1.0.0'),
          late.future,
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
          prefs: store,
        );

        // Establish a visible result first (equal versions -> upToDate).
        final first = await controller.checkNow();
        expect(first.requestSent, isTrue);
        expect(controller.status, UpdateStatus.upToDate);
        final firstCheckedAt = controller.lastCheckedAt;
        final firstRelease = controller.release!.versionText;
        await controller.flush();
        final savedBefore = store.data;

        var notifications = 0;
        controller.addListener(() {
          notifications++;
        });
        clock.advance(UpdatePolicy.manualCooldown);
        final inFlight = controller.checkNow();
        expect(controller.status, UpdateStatus.checking);
        final notificationsWhileChecking = notifications;
        await controller.flush();
        final savesWhileChecking = store.saveCount;

        controller.dispose();
        expect(controller.checking, isFalse);
        expect(controller.status, UpdateStatus.upToDate);

        // The response would have been updateAvailable, but it is discarded.
        late.complete(releaseResponse(tag: 'v2.0.0'));
        final result = await inFlight;
        expect(result.requestSent, isTrue);
        expect(result.skippedReason, isNull);
        expect(result.state.status, UpdateStatus.upToDate);
        expect(controller.status, UpdateStatus.upToDate);
        expect(controller.release!.versionText, firstRelease);
        expect(controller.lastCheckedAt, firstCheckedAt);
        expect(controller.consumeNotice(), isNull);
        expect(controller.lastNotifiedVersion, isNull);
        expect(notifications, notificationsWhileChecking);
        expect(store.saveCount, savesWhileChecking);
        expect(store.data, savedBefore);
        await controller.flush();
        expect(store.saveCount, savesWhileChecking);
      },
    );

    test(
      'dispose during an automatic check reports disposed and discards the result',
      () async {
        final clock = TestClock();
        final late = Completer<UpdateHttpResponse>();
        final transport = FakeTransport(<Object>[late.future]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );
        clock.advance(UpdatePolicy.startupDelay);
        final autoFuture = controller.maybeAutoCheck();
        expect(controller.status, UpdateStatus.checking);
        final startedAt = controller.lastAutoCheckAt;
        expect(startedAt, clock.now);

        controller.dispose();
        late.complete(releaseResponse(tag: 'v2.0.0'));
        final auto = await autoFuture;
        expect(auto.outcome, AutoCheckOutcome.disposed);
        expect(auto.check, isNotNull);
        expect(auto.check!.requestSent, isTrue);
        expect(controller.status, UpdateStatus.notChecked);
        expect(controller.release, isNull);
        expect(controller.lastCheckedAt, isNull);
        expect(controller.lastAutoCheckAt, startedAt);
        expect(controller.consumeNotice(), isNull);
        expect(transport.callCount, 1);
      },
    );
  });
}
