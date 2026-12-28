import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:pc_core/pc_core.dart';
import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

const String _pin = '742913';
const String _wrongPin = '000000';

String _fill(int length, [String character = 'A']) =>
    List.filled(length, character).join();

PairingService _service({
  DateTime Function()? now,
  int maxPinAttempts = 5,
  Duration pinTtl = const Duration(seconds: 300),
  Duration lockDuration = const Duration(seconds: 60),
}) {
  return PairingService(
    pin: _pin,
    pinTtl: pinTtl,
    maxPinAttempts: maxPinAttempts,
    lockDuration: lockDuration,
    now: now,
  );
}

void main() {
  group('TokenStore', () {
    test('issues 32-byte base64url tokens and stores only SHA-256', () {
      final store = TokenStore();
      final issuedAt = DateTime.utc(2026, 12, 25, 12);
      final token = store.issue(deviceName: 'Pixel 8', now: issuedAt);

      expect(token, matches(pairingTokenRegExp));
      expect(token, hasLength(43));
      expect(base64Url.decode('$token='), hasLength(32));

      final digest = sha256.convert(utf8.encode(token)).toString();
      expect(store.length, 1);
      expect(store.storedRecords.keys.toList(), <String>[digest]);
      expect(store.storedRecords.keys.single, isNot(token));

      final record = store.storedRecords[digest]!;
      expect(record.deviceName, 'Pixel 8');
      expect(record.issuedAt, issuedAt);

      final serialized = jsonEncode(<String, Object?>{
        for (final entry in store.storedRecords.entries)
          entry.key: <String, Object?>{
            'deviceName': entry.value.deviceName,
            'issuedAt': entry.value.issuedAt.toIso8601String(),
          },
      });
      expect(serialized, isNot(contains(token)));
    });

    test('authenticates only an issued token', () {
      final store = TokenStore();
      final token = store.issue(
        deviceName: 'Pixel 8',
        now: DateTime.utc(2026, 12, 25, 12),
      );

      expect(store.authenticate(token)?.deviceName, 'Pixel 8');
      expect(store.authenticate(_fill(43)), isNull);
      expect(store.authenticate(token.substring(1)), isNull);
      expect(store.authenticate(''), isNull);
    });

    test('returns an immutable snapshot and issues unique tokens', () {
      final store = TokenStore();
      final now = DateTime.utc(2026, 12, 25, 12);
      final first = store.issue(deviceName: 'Phone A', now: now);
      final snapshot = store.storedRecords;

      expect(
        () =>
            snapshot['some-key'] = PairedDevice(deviceName: 'x', issuedAt: now),
        throwsUnsupportedError,
      );

      final second = store.issue(deviceName: 'Phone B', now: now);
      expect(second, isNot(first));
      expect(snapshot, hasLength(1));
      expect(store.storedRecords, hasLength(2));
      expect(store.authenticate(first)?.deviceName, 'Phone A');
      expect(store.authenticate(second)?.deviceName, 'Phone B');
    });
  });

  group('PairingService', () {
    test('pairs once with the correct PIN and authenticates the token', () {
      final now = DateTime.utc(2026, 12, 25, 12);
      final service = _service(now: () => now);

      final result = service.pair(pin: _pin, deviceName: 'Pixel 8');
      expect(result.status, PairStatus.success);
      expect(result.succeeded, isTrue);
      expect(result.token, isNotNull);
      expect(result.token, matches(pairingTokenRegExp));
      expect(base64Url.decode('${result.token!}='), hasLength(32));

      final device = service.authenticate(result.token!);
      expect(device, isNotNull);
      expect(device!.deviceName, 'Pixel 8');
      expect(device.issuedAt, now);
      expect(service.authenticate(_fill(43)), isNull);
    });

    test('a PIN can be used only once but the token stays valid', () {
      final service = _service();

      final first = service.pair(pin: _pin, deviceName: 'Phone A');
      expect(first.status, PairStatus.success);
      final second = service.pair(pin: _pin, deviceName: 'Phone B');
      expect(second.status, PairStatus.pinAlreadyUsed);
      expect(second.succeeded, isFalse);
      expect(second.token, isNull);
      expect(second.retryAfterSeconds, isNull);
      expect(service.authenticate(first.token!)?.deviceName, 'Phone A');
    });

    test('wrong PIN attempts do not consume the PIN before the threshold', () {
      final service = _service();

      for (var attempt = 1; attempt <= 4; attempt++) {
        final result = service.pair(pin: _wrongPin, deviceName: 'Phone A');
        expect(
          result.status,
          PairStatus.pinInvalid,
          reason: 'attempt $attempt',
        );
        expect(result.token, isNull);
        expect(result.retryAfterSeconds, isNull);
      }
      expect(service.authenticate(_fill(43)), isNull);

      final accepted = service.pair(pin: _pin, deviceName: 'Phone A');
      expect(accepted.status, PairStatus.success);
      expect(accepted.token, isNotNull);
    });

    test('PIN comparison is exact and does not trim whitespace', () {
      final service = _service();

      expect(
        service.pair(pin: ' $_pin', deviceName: 'Phone A').status,
        PairStatus.pinInvalid,
      );
      expect(
        service.pair(pin: '$_pin ', deviceName: 'Phone A').status,
        PairStatus.pinInvalid,
      );
      expect(
        service.pair(pin: _pin, deviceName: 'Phone A').status,
        PairStatus.success,
      );
    });

    test('locks for 60 seconds after five consecutive wrong attempts', () {
      var now = DateTime.utc(2026, 12, 25, 12);
      final service = _service(now: () => now);

      for (var attempt = 1; attempt <= 4; attempt++) {
        final result = service.pair(pin: _wrongPin, deviceName: 'Phone A');
        expect(
          result.status,
          PairStatus.pinInvalid,
          reason: 'attempt $attempt',
        );
      }

      final fifth = service.pair(pin: _wrongPin, deviceName: 'Phone A');
      expect(fifth.status, PairStatus.locked);
      expect(fifth.retryAfterSeconds, 60);
      expect(fifth.token, isNull);

      final whileLocked = service.pair(pin: _pin, deviceName: 'Phone A');
      expect(whileLocked.status, PairStatus.locked);
      expect(whileLocked.retryAfterSeconds, 60);
      expect(whileLocked.token, isNull);

      now = now.add(const Duration(seconds: 30));
      final halfway = service.pair(pin: _pin, deviceName: 'Phone A');
      expect(halfway.status, PairStatus.locked);
      expect(halfway.retryAfterSeconds, 30);

      now = now.add(const Duration(seconds: 29, milliseconds: 500));
      final almostDone = service.pair(pin: _wrongPin, deviceName: 'Phone A');
      expect(almostDone.status, PairStatus.locked);
      expect(almostDone.retryAfterSeconds, 1);
      expect(almostDone.token, isNull);

      now = now.add(const Duration(milliseconds: 500));
      final unlocked = service.pair(pin: _pin, deviceName: 'Phone A');
      expect(unlocked.status, PairStatus.success);
      expect(unlocked.token, isNotNull);
    });

    test('resets the failure counter after a lock expires', () {
      var now = DateTime.utc(2026, 12, 25, 12);
      final service = _service(now: () => now);

      for (var attempt = 1; attempt <= 5; attempt++) {
        service.pair(pin: _wrongPin, deviceName: 'Phone A');
      }
      expect(
        service.pair(pin: _pin, deviceName: 'Phone A').status,
        PairStatus.locked,
      );

      now = now.add(const Duration(seconds: 60));
      final afterLock = service.pair(pin: _wrongPin, deviceName: 'Phone A');
      expect(afterLock.status, PairStatus.pinInvalid);
      expect(afterLock.retryAfterSeconds, isNull);

      final accepted = service.pair(pin: _pin, deviceName: 'Phone A');
      expect(accepted.status, PairStatus.success);
    });

    test('expires the PIN at the TTL boundary', () {
      var now = DateTime.utc(2026, 12, 25, 12);
      final service = _service(now: () => now);

      now = now.add(const Duration(seconds: 299, milliseconds: 999));
      expect(
        service.pair(pin: _wrongPin, deviceName: 'Phone A').status,
        PairStatus.pinInvalid,
      );
      now = now.add(const Duration(milliseconds: 1));
      final expired = service.pair(pin: _pin, deviceName: 'Phone A');
      expect(expired.status, PairStatus.pinExpired);
      expect(expired.token, isNull);
      expect(expired.retryAfterSeconds, isNull);

      now = now.add(const Duration(days: 1));
      expect(
        service.pair(pin: _pin, deviceName: 'Phone A').status,
        PairStatus.pinExpired,
      );
    });

    test('honours custom TTL, attempt threshold, and lock duration', () {
      var now = DateTime.utc(2026, 12, 25, 12);
      final locking = _service(
        now: () => now,
        maxPinAttempts: 2,
        lockDuration: const Duration(seconds: 7),
        pinTtl: const Duration(seconds: 10),
      );

      expect(
        locking.pair(pin: _wrongPin, deviceName: 'Phone A').status,
        PairStatus.pinInvalid,
      );
      final second = locking.pair(pin: _wrongPin, deviceName: 'Phone A');
      expect(second.status, PairStatus.locked);
      expect(second.retryAfterSeconds, 7);
      now = now.add(const Duration(seconds: 7));
      expect(
        locking.pair(pin: _pin, deviceName: 'Phone A').status,
        PairStatus.success,
      );

      var otherNow = DateTime.utc(2026, 12, 25, 12);
      final expiring = _service(
        now: () => otherNow,
        pinTtl: const Duration(seconds: 10),
      );
      otherNow = otherNow.add(const Duration(seconds: 10));
      expect(
        expiring.pair(pin: _pin, deviceName: 'Phone A').status,
        PairStatus.pinExpired,
      );
    });

    test('rejects invalid constructor parameters', () {
      final now = DateTime.utc(2026, 12, 25, 12);
      expect(
        () => PairingService(
          pin: '',
          pinTtl: const Duration(seconds: 1),
          maxPinAttempts: 5,
          lockDuration: const Duration(seconds: 1),
          now: () => now,
        ),
        throwsArgumentError,
      );
      expect(
        () => PairingService(
          pin: _pin,
          pinTtl: Duration.zero,
          maxPinAttempts: 5,
          lockDuration: const Duration(seconds: 1),
          now: () => now,
        ),
        throwsArgumentError,
      );
      expect(
        () => PairingService(
          pin: _pin,
          pinTtl: const Duration(seconds: 1),
          maxPinAttempts: 0,
          lockDuration: const Duration(seconds: 1),
          now: () => now,
        ),
        throwsArgumentError,
      );
      expect(
        () => PairingService(
          pin: _pin,
          pinTtl: const Duration(seconds: 1),
          maxPinAttempts: 5,
          lockDuration: Duration.zero,
          now: () => now,
        ),
        throwsArgumentError,
      );
    });
  });

  group('sessions and PIN rotation', () {
    test('TokenStore sessions have opaque ids and revoke immediately', () {
      final store = TokenStore();
      final now = DateTime.utc(2026, 12, 25, 12);
      expect(store.sessions, isEmpty);
      final first = store.issue(deviceName: 'Phone A', now: now);
      final second = store.issue(
        deviceName: 'Phone B',
        now: now.add(const Duration(seconds: 1)),
      );
      final sessions = store.sessions;
      expect(sessions.map((session) => session.id).toList(), <String>[
        's1',
        's2',
      ]);
      expect(sessions[0].deviceName, 'Phone A');
      expect(sessions[0].issuedAt, now);
      expect(sessions[1].deviceName, 'Phone B');
      expect(sessions[1].issuedAt, now.add(const Duration(seconds: 1)));
      final firstDigest = sha256.convert(utf8.encode(first)).toString();
      final secondDigest = sha256.convert(utf8.encode(second)).toString();
      for (final session in sessions) {
        expect(session.id, isNot(first));
        expect(session.id, isNot(second));
        expect(session.id, isNot(firstDigest));
        expect(session.id, isNot(secondDigest));
      }
      expect(store.revokeSession('missing'), isFalse);
      expect(store.revokeSession('s1'), isTrue);
      expect(store.revokeSession('s1'), isFalse);
      expect(store.authenticate(first), isNull);
      expect(store.authenticate(second)?.deviceName, 'Phone B');
      expect(store.sessions.map((session) => session.id).toList(), <String>[
        's2',
      ]);
      expect(store.length, 1);
      final third = store.issue(deviceName: 'Phone C', now: now);
      expect(store.sessions.map((session) => session.id).toList(), <String>[
        's2',
        's3',
      ]);
      expect(store.revokeAllSessions(), 2);
      expect(store.sessions, isEmpty);
      expect(store.authenticate(second), isNull);
      expect(store.authenticate(third), isNull);
      expect(store.revokeAllSessions(), 0);
      expect(store.length, 0);
    });

    test(
      'PairingService lists and revokes sessions without touching others',
      () {
        final now = DateTime.utc(2026, 12, 25, 12);
        final service = _service(now: () => now);
        expect(service.sessions, isEmpty);
        expect(service.pinConsumed, isFalse);
        expect(service.pinExpiresAt, now.add(const Duration(seconds: 300)));
        expect(service.lockedUntil, isNull);

        final first = service.pair(pin: _pin, deviceName: 'Phone A');
        expect(first.status, PairStatus.success);
        final tokenA = first.token!;
        expect(service.pinConsumed, isTrue);
        service.rotatePin(_pin);
        final second = service.pair(pin: _pin, deviceName: 'Phone B');
        expect(second.status, PairStatus.success);
        final tokenB = second.token!;

        final sessions = service.sessions;
        expect(sessions.map((session) => session.id).toList(), <String>[
          's1',
          's2',
        ]);
        expect(sessions[0].deviceName, 'Phone A');
        expect(sessions[0].issuedAt, now);
        expect(sessions[1].deviceName, 'Phone B');
        final digestA = sha256.convert(utf8.encode(tokenA)).toString();
        final digestB = sha256.convert(utf8.encode(tokenB)).toString();
        for (final session in sessions) {
          expect(session.id, isNot(tokenA));
          expect(session.id, isNot(tokenB));
          expect(session.id, isNot(digestA));
          expect(session.id, isNot(digestB));
        }
        expect(service.authenticate(tokenA)?.deviceName, 'Phone A');
        expect(service.revokeSession('nope'), isFalse);
        expect(service.revokeSession('s1'), isTrue);
        expect(service.authenticate(tokenA), isNull);
        expect(service.authenticate(tokenB)?.deviceName, 'Phone B');
        expect(service.sessions.single.id, 's2');
        final snapshot = service.snapshot;
        expect(snapshot.sessions.single.id, 's2');
        expect(snapshot.pinConsumed, isTrue);
        expect(snapshot.pinExpiresAt, service.pinExpiresAt);
        expect(snapshot.lockedUntil, isNull);
        expect(service.revokeAllSessions(), 1);
        expect(service.authenticate(tokenB), isNull);
        expect(service.sessions, isEmpty);
        expect(service.revokeAllSessions(), 0);
      },
    );

    test(
      'rotatePin resets TTL, consumption, failures and lock, keeping tokens',
      () {
        var now = DateTime.utc(2026, 12, 25, 12);
        final service = _service(
          now: () => now,
          pinTtl: const Duration(seconds: 100),
          maxPinAttempts: 3,
          lockDuration: const Duration(seconds: 60),
        );
        for (var attempt = 0; attempt < 3; attempt++) {
          service.pair(pin: _wrongPin, deviceName: 'Phone');
        }
        expect(service.lockedUntil, now.add(const Duration(seconds: 60)));
        expect(service.pinConsumed, isFalse);
        now = now.add(const Duration(seconds: 10));
        service.rotatePin('654321');
        expect(service.lockedUntil, isNull);
        expect(service.pinConsumed, isFalse);
        expect(service.pinExpiresAt, now.add(const Duration(seconds: 100)));
        expect(
          service.pair(pin: _wrongPin, deviceName: 'Phone').status,
          PairStatus.pinInvalid,
        );
        expect(
          service.pair(pin: _wrongPin, deviceName: 'Phone').status,
          PairStatus.pinInvalid,
        );
        final paired = service.pair(pin: '654321', deviceName: 'Phone A');
        expect(paired.status, PairStatus.success);
        final token = paired.token!;
        expect(service.pinConsumed, isTrue);
        now = now.add(const Duration(seconds: 50));
        service.rotatePin('111222');
        expect(service.pinConsumed, isFalse);
        expect(service.pinExpiresAt, now.add(const Duration(seconds: 100)));
        expect(service.authenticate(token)?.deviceName, 'Phone A');
        expect(
          service.pair(pin: '654321', deviceName: 'Phone B').status,
          PairStatus.pinInvalid,
        );
        final second = service.pair(pin: '111222', deviceName: 'Phone B');
        expect(second.status, PairStatus.success);
        expect(service.sessions.map((session) => session.id).toList(), <String>[
          's1',
          's2',
        ]);
        now = now.add(const Duration(seconds: 100));
        service.rotatePin('777888');
        expect(service.pinConsumed, isFalse);
        now = now.add(const Duration(seconds: 100));
        expect(
          service.pair(pin: '777888', deviceName: 'Phone C').status,
          PairStatus.pinExpired,
        );
        expect(service.authenticate(token)?.deviceName, 'Phone A');
      },
    );

    test('rotatePin validates the new PIN', () {
      final now = DateTime.utc(2026, 12, 25, 12);
      final service = _service(now: () => now);
      expect(() => service.rotatePin(''), throwsArgumentError);
      expect(
        () => service.rotatePin('1' * (maxPinLength + 1)),
        throwsArgumentError,
      );
      expect(service.pinConsumed, isFalse);
      service.rotatePin('123456');
      expect(service.pinConsumed, isFalse);
      expect(service.pinExpiresAt, now.add(const Duration(seconds: 300)));
      expect(
        () => PairingService(
          pin: '1' * (maxPinLength + 1),
          pinTtl: const Duration(seconds: 1),
          maxPinAttempts: 5,
          lockDuration: const Duration(seconds: 1),
          now: () => now,
        ),
        throwsArgumentError,
      );
    });
  });
}
