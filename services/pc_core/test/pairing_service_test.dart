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
}
