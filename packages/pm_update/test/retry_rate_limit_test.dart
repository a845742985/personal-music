import 'dart:async';

import 'package:pm_update/pm_update.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

final class SocketLikeException implements Exception {
  const SocketLikeException();

  @override
  String toString() => 'SocketLikeException';
}

void main() {
  group('timeouts, network errors and retry policy', () {
    test('a non-positive requestTimeout is rejected', () {
      expect(
        () => UpdateController(
          currentVersion: '1.0.0',
          platform: UpdatePlatform.windowsX64,
          transport: FakeTransport(),
          requestTimeout: Duration.zero,
        ),
        throwsArgumentError,
      );
    });

    test('one timeout is retried once and can succeed', () async {
      final clock = TestClock();
      final transport = FakeTransport(<Object>[
        TimeoutException('first attempt timed out'),
        releaseResponse(tag: 'v2.0.0'),
      ]);
      final controller = await buildController(
        transport: transport,
        clock: clock,
      );
      final result = await controller.checkNow();

      expect(result.requestSent, isTrue);
      expect(controller.status, UpdateStatus.updateAvailable);
      expect(controller.reason, UpdateReason.none);
      expect(controller.lastCheckedAt, clock.now);
      expect(transport.callCount, 2);
      expect(transport.requestedUrls, <String>[
        UpdatePolicy.apiUrl,
        UpdatePolicy.apiUrl,
      ]);
      expect(transport.requestedTimeouts, <Duration>[
        UpdatePolicy.requestTimeout,
        UpdatePolicy.requestTimeout,
      ]);
    });

    test('two timeouts fail closed after exactly two attempts', () async {
      final clock = TestClock();
      final transport = FakeTransport(<Object>[
        TimeoutException('one'),
        TimeoutException('two'),
        releaseResponse(tag: 'v2.0.0'),
      ]);
      final controller = await buildController(
        transport: transport,
        clock: clock,
      );
      await controller.checkNow();

      expect(controller.status, UpdateStatus.failed);
      expect(controller.reason, UpdateReason.timeout);
      expect(controller.release, isNull);
      expect(controller.lastCheckedAt, clock.now);
      expect(transport.callCount, 2);
      expect(controller.consumeNotice(), isNull);
    });

    test('a thrown network exception is retried once', () async {
      final transport = FakeTransport(<Object>[
        const SocketLikeException(),
        releaseResponse(tag: 'v2.0.0'),
      ]);
      final controller = await buildController(transport: transport);
      await controller.checkNow();

      expect(controller.status, UpdateStatus.updateAvailable);
      expect(transport.callCount, 2);
    });

    test('two thrown exceptions map to failed/networkError', () async {
      final transport = FakeTransport(<Object>[
        const SocketLikeException(),
        StateError('socket closed'),
      ]);
      final controller = await buildController(transport: transport);
      await controller.checkNow();

      expect(controller.status, UpdateStatus.failed);
      expect(controller.reason, UpdateReason.networkError);
      expect(transport.callCount, 2);
    });

    test('HTTP 5xx is retried once and can succeed', () async {
      final transport = FakeTransport(<Object>[
        const UpdateHttpResponse(statusCode: 500, body: 'oops'),
        releaseResponse(tag: 'v2.0.0'),
      ]);
      final controller = await buildController(transport: transport);
      await controller.checkNow();

      expect(controller.status, UpdateStatus.updateAvailable);
      expect(transport.callCount, 2);
    });

    test('HTTP 5xx twice fails with serverError and never loops', () async {
      final transport = FakeTransport(<Object>[
        const UpdateHttpResponse(statusCode: 500, body: 'one'),
        const UpdateHttpResponse(statusCode: 503, body: 'two'),
        releaseResponse(tag: 'v2.0.0'),
      ]);
      final controller = await buildController(transport: transport);
      await controller.checkNow();

      expect(controller.status, UpdateStatus.failed);
      expect(controller.reason, UpdateReason.serverError);
      expect(transport.callCount, 2);
      expect(controller.lastCheckedAt, isNotNull);
    });

    test('HTTP 404 is not retried', () async {
      final transport = FakeTransport(<Object>[
        const UpdateHttpResponse(statusCode: 404, body: 'no release'),
        releaseResponse(tag: 'v2.0.0'),
      ]);
      final controller = await buildController(transport: transport);
      await controller.checkNow();

      expect(controller.status, UpdateStatus.noRelease);
      expect(controller.reason, UpdateReason.notFound);
      expect(transport.callCount, 1);
    });

    test(
      'other non-200 statuses fail as unexpectedHttpStatus without retry',
      () async {
        for (final statusCode in <int>[301, 400, 401, 408, 418, 422]) {
          final transport = FakeTransport(<Object>[
            UpdateHttpResponse(statusCode: statusCode, body: 'nope'),
            releaseResponse(tag: 'v2.0.0'),
          ]);
          final controller = await buildController(transport: transport);
          await controller.checkNow();
          expect(controller.status, UpdateStatus.failed);
          expect(
            controller.reason,
            UpdateReason.unexpectedHttpStatus,
            reason: 'status $statusCode',
          );
          expect(transport.callCount, 1);
        }
      },
    );

    test(
      'the core timeout cuts off a hanging transport and retries once',
      () async {
        final first = Completer<UpdateHttpResponse>();
        final second = Completer<UpdateHttpResponse>();
        const timeout = Duration(milliseconds: 25);
        final transport = FakeTransport(<Object>[first.future, second.future]);
        final controller = await buildController(
          transport: transport,
          requestTimeout: timeout,
        );

        final result = await controller.checkNow();
        expect(result.requestSent, isTrue);
        expect(controller.requestTimeout, timeout);
        expect(controller.status, UpdateStatus.failed);
        expect(controller.reason, UpdateReason.timeout);
        expect(controller.checking, isFalse);
        expect(controller.lastCheckedAt, isNotNull);
        expect(transport.callCount, 2);
        expect(transport.requestedTimeouts, <Duration>[timeout, timeout]);

        // Late completions of the abandoned futures must not change state.
        final statusBefore = controller.status;
        final checkedAt = controller.lastCheckedAt;
        first.complete(releaseResponse(tag: 'v2.0.0'));
        second.complete(
          const UpdateHttpResponse(statusCode: 500, body: 'late'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 5));
        expect(controller.status, statusBefore);
        expect(controller.lastCheckedAt, checkedAt);
        expect(transport.callCount, 2);
      },
    );

    test(
      'failed automatic checks retry once and record lastAutoCheckFailed',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[
          TimeoutException('one'),
          TimeoutException('two'),
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );
        clock.advance(UpdatePolicy.startupDelay);
        final auto = await controller.maybeAutoCheck();

        expect(auto.outcome, AutoCheckOutcome.checked);
        expect(auto.check!.requestSent, isTrue);
        expect(controller.status, UpdateStatus.failed);
        expect(controller.reason, UpdateReason.timeout);
        expect(controller.lastAutoCheckFailed, isTrue);
        expect(controller.lastCheckedAt, clock.now);
        expect(controller.lastAutoCheckAt, clock.now);
        expect(controller.consumeNotice(), isNull);
        expect(transport.callCount, 2);
      },
    );
  });

  group('rate limiting', () {
    test(
      '403 pauses automatic checks; manual checks only respect their own cooldown',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[
          const UpdateHttpResponse(
            statusCode: 403,
            body: 'API rate limit exceeded',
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
        expect(controller.reason, UpdateReason.rateLimited);
        expect(
          controller.rateLimitedUntil,
          testStart.add(const Duration(seconds: 120)),
        );
        expect(controller.rateLimitedActive, isTrue);
        expect(controller.lastCheckedAt, testStart);
        expect(controller.lastAutoCheckFailed, isFalse);
        expect(controller.release, isNull);
        expect(controller.consumeNotice(), isNull);
        expect(transport.callCount, 1);

        // The rate-limit pause no longer skips manual checks; the 30 s manual
        // cooldown still does.
        final cooling = await controller.checkNow();
        expect(cooling.requestSent, isFalse);
        expect(cooling.skippedReason, CheckSkipReason.cooldown);
        expect(cooling.cooldownRemaining, UpdatePolicy.manualCooldown);
        expect(controller.status, UpdateStatus.rateLimited);
        expect(controller.lastCheckedAt, testStart);
        expect(transport.callCount, 1);

        clock.advance(const Duration(seconds: 29));
        final almost = await controller.checkNow();
        expect(almost.skippedReason, CheckSkipReason.cooldown);
        expect(almost.cooldownRemaining, const Duration(seconds: 1));
        expect(transport.callCount, 1);

        clock.advance(const Duration(seconds: 1));
        expect(controller.rateLimitedActive, isTrue);
        final manual = await controller.checkNow();
        expect(manual.requestSent, isTrue);
        expect(transport.callCount, 2);
        expect(controller.status, UpdateStatus.updateAvailable);
        expect(controller.rateLimitedUntil, isNull);
        expect(controller.lastCheckedAt, clock.now);
        await controller.flush();
      },
    );

    test(
      'a manual 403 during an active pause refreshes rateLimitedUntil and status',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[
          const UpdateHttpResponse(
            statusCode: 429,
            body: 'limit one',
            headers: <String, String>{'Retry-After': '120'},
          ),
          const UpdateHttpResponse(
            statusCode: 403,
            body: 'limit two',
            headers: <String, String>{'Retry-After': '45'},
          ),
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );
        await controller.checkNow();
        expect(
          controller.rateLimitedUntil,
          testStart.add(const Duration(seconds: 120)),
        );

        clock.advance(UpdatePolicy.manualCooldown);
        final second = await controller.checkNow();
        expect(second.requestSent, isTrue);
        expect(transport.callCount, 2);
        expect(controller.status, UpdateStatus.rateLimited);
        expect(controller.reason, UpdateReason.rateLimited);
        expect(
          controller.rateLimitedUntil,
          testStart.add(const Duration(seconds: 30 + 45)),
        );
        expect(controller.lastCheckedAt, clock.now);
        expect(controller.lastAutoCheckFailed, isFalse);

        final cooling = await controller.checkNow();
        expect(cooling.skippedReason, CheckSkipReason.cooldown);
        expect(transport.callCount, 2);
      },
    );

    test('429 Retry-After accepts an HTTP-date', () async {
      final clock = TestClock();
      final transport = FakeTransport(<Object>[
        const UpdateHttpResponse(
          statusCode: 429,
          body: 'slow down',
          headers: <String, String>{
            'retry-after': 'Mon, 28 Dec 2026 02:00:45 GMT',
          },
        ),
      ]);
      final controller = await buildController(
        transport: transport,
        clock: clock,
      );
      await controller.checkNow();

      expect(controller.status, UpdateStatus.rateLimited);
      expect(controller.rateLimitedUntil, DateTime.utc(2026, 12, 28, 2, 0, 45));
      expect(transport.callCount, 1);
    });

    test('obsolete RFC 850 and asctime HTTP-dates are accepted', () async {
      final cases = <String, DateTime>{
        'Monday, 28-Dec-26 02:00:45 GMT': DateTime.utc(2026, 12, 28, 2, 0, 45),
        'Mon Dec 28 02:00:45 2026': DateTime.utc(2026, 12, 28, 2, 0, 45),
      };
      for (final entry in cases.entries) {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[
          UpdateHttpResponse(
            statusCode: 429,
            body: 'slow',
            headers: <String, String>{'Retry-After': entry.key},
          ),
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );
        await controller.checkNow();
        expect(controller.rateLimitedUntil, entry.value, reason: entry.key);
      }
    });

    test(
      'x-ratelimit-reset epoch seconds is respected (case-insensitive header)',
      () async {
        final clock = TestClock();
        final reset = testStart.add(const Duration(seconds: 90));
        final transport = FakeTransport(<Object>[
          UpdateHttpResponse(
            statusCode: 403,
            body: 'rate limit',
            headers: <String, String>{
              'X-RateLimit-Reset': '${reset.millisecondsSinceEpoch ~/ 1000}',
            },
          ),
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );
        await controller.checkNow();

        expect(controller.status, UpdateStatus.rateLimited);
        expect(controller.rateLimitedUntil, reset);
        expect(transport.callCount, 1);
      },
    );

    test('when both headers are valid the later instant wins', () async {
      final scenarios = <List<Object>>[
        <Object>['30', 120, 120],
        <Object>['Mon, 28 Dec 2026 02:03:20 GMT', 120, 200],
      ];
      for (final scenario in scenarios) {
        final clock = TestClock();
        final retryAfter = scenario[0] as String;
        final resetOffset = scenario[1] as int;
        final expectedOffset = scenario[2] as int;
        final reset = testStart.add(Duration(seconds: resetOffset));
        final transport = FakeTransport(<Object>[
          UpdateHttpResponse(
            statusCode: 403,
            body: 'limit',
            headers: <String, String>{
              'Retry-After': retryAfter,
              'x-ratelimit-reset': '${reset.millisecondsSinceEpoch ~/ 1000}',
            },
          ),
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );
        await controller.checkNow();
        expect(
          controller.rateLimitedUntil,
          testStart.add(Duration(seconds: expectedOffset)),
          reason: 'retryAfter=$retryAfter reset=${resetOffset}s',
        );
      }
    });

    test(
      'missing or unusable headers fall back to a 60 second pause',
      () async {
        final headerCases = <Map<String, String>>[
          const <String, String>{},
          const <String, String>{
            'Retry-After': 'soon',
            'x-ratelimit-reset': 'not-epoch',
          },
          const <String, String>{
            'Retry-After': 'Mon, 32 Dec 2026 02:00:45 GMT',
          },
        ];
        for (final headers in headerCases) {
          final clock = TestClock();
          final transport = FakeTransport(<Object>[
            UpdateHttpResponse(
              statusCode: 403,
              body: 'limit',
              headers: headers,
            ),
          ]);
          final controller = await buildController(
            transport: transport,
            clock: clock,
          );
          await controller.checkNow();
          expect(controller.status, UpdateStatus.rateLimited);
          expect(
            controller.rateLimitedUntil,
            testStart.add(UpdatePolicy.defaultRateLimitPause),
            reason: 'headers=$headers',
          );
        }
      },
    );

    test(
      'Retry-After zero does not pause but still reports rateLimited',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[
          const UpdateHttpResponse(
            statusCode: 429,
            body: 'slow',
            headers: <String, String>{'Retry-After': '0'},
          ),
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );
        await controller.checkNow();

        expect(controller.status, UpdateStatus.rateLimited);
        expect(controller.rateLimitedUntil, testStart);
        expect(controller.rateLimitedActive, isFalse);
        expect(transport.callCount, 1);

        clock.advance(const Duration(seconds: 29));
        final cooling = await controller.checkNow();
        expect(cooling.skippedReason, CheckSkipReason.cooldown);
        expect(transport.callCount, 1);

        clock.advance(const Duration(seconds: 1));
        final second = await controller.checkNow();
        expect(second.requestSent, isTrue);
        expect(controller.status, UpdateStatus.updateAvailable);
        expect(controller.rateLimitedUntil, isNull);
        expect(transport.callCount, 2);
      },
    );

    test(
      'automatic 403 records the failure, the pause and does not prompt',
      () async {
        final clock = TestClock();
        final transport = FakeTransport(<Object>[
          const UpdateHttpResponse(
            statusCode: 403,
            body: 'limit',
            headers: <String, String>{'Retry-After': '300'},
          ),
          releaseResponse(tag: 'v2.0.0'),
        ]);
        final controller = await buildController(
          transport: transport,
          clock: clock,
        );
        clock.advance(UpdatePolicy.startupDelay);
        final auto = await controller.maybeAutoCheck();

        expect(auto.outcome, AutoCheckOutcome.checked);
        expect(controller.status, UpdateStatus.rateLimited);
        expect(
          controller.rateLimitedUntil,
          testStart.add(const Duration(seconds: 315)),
        );
        expect(controller.lastAutoCheckFailed, isTrue);
        expect(
          controller.lastAutoCheckAt,
          testStart.add(UpdatePolicy.startupDelay),
        );
        expect(
          controller.lastCheckedAt,
          testStart.add(UpdatePolicy.startupDelay),
        );
        expect(controller.consumeNotice(), isNull);
        expect(transport.callCount, 1);

        // Manual checks are not paused by the automatic rate-limit pause and
        // do not share the automatic cooldown.
        expect(controller.rateLimitedActive, isTrue);
        final manual = await controller.checkNow();
        expect(manual.requestSent, isTrue);
        expect(transport.callCount, 2);
        expect(controller.status, UpdateStatus.updateAvailable);
        expect(controller.rateLimitedUntil, isNull);
        expect(controller.lastAutoCheckFailed, isTrue);
        await controller.flush();
      },
    );
  });
}
