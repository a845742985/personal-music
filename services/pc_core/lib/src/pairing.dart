import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// A paired device record. It never contains the raw bearer token.
class PairedDevice {
  const PairedDevice({required this.deviceName, required this.issuedAt});

  final String deviceName;
  final DateTime issuedAt;
}

/// In-memory bearer token store keyed only by SHA-256 digests of the tokens.
class TokenStore {
  /// 32 random bytes per token, as required by the S0-06 contract.
  static const int tokenByteLength = 32;

  final Random _random = Random.secure();
  final Map<String, PairedDevice> _byDigest = <String, PairedDevice>{};

  /// Issues a fresh token and stores only its SHA-256 digest.
  ///
  /// The raw token is returned to the caller once and is never retained here.
  String issue({required String deviceName, required DateTime now}) {
    final token = _generateToken();
    _byDigest[_digestHex(token)] = PairedDevice(
      deviceName: deviceName,
      issuedAt: now,
    );
    return token;
  }

  /// Returns the device bound to [token], or null when the token is unknown.
  PairedDevice? authenticate(String token) => _byDigest[_digestHex(token)];

  /// Snapshot of stored records keyed by SHA-256 hex digest, never raw tokens.
  Map<String, PairedDevice> get storedRecords =>
      Map<String, PairedDevice>.unmodifiable(_byDigest);

  int get length => _byDigest.length;

  String _generateToken() {
    final bytes = List<int>.generate(
      tokenByteLength,
      (_) => _random.nextInt(256),
    );
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  static String _digestHex(String token) =>
      sha256.convert(utf8.encode(token)).toString();
}

/// Outcome of a pairing attempt.
enum PairStatus { success, pinInvalid, pinExpired, pinAlreadyUsed, locked }

/// Result of [PairingService.pair].
class PairResult {
  const PairResult._(this.status, {this.token, this.retryAfterSeconds});

  final PairStatus status;

  /// Raw bearer token, present only when [status] is [PairStatus.success].
  final String? token;

  /// Seconds until the lockout ends, present only when [status] is
  /// [PairStatus.locked].
  final int? retryAfterSeconds;

  bool get succeeded => status == PairStatus.success;
}

/// State machine for the single, one-time, time-limited pairing PIN.
///
/// Rules:
/// * The PIN is valid until the configured TTL elapses after construction.
/// * A correct PIN is consumed atomically; later attempts fail as already used.
/// * Five consecutive wrong attempts (configurable) lock pairing for the
///   configured lock duration. The attempt that triggers the lock is the first
///   one to return [PairStatus.locked]; every attempt while locked is also
///   locked, even with the correct PIN. The counter resets when the lock ends.
/// * Issued tokens remain valid until the process exits (in-memory store only).
class PairingService {
  PairingService({
    required String pin,
    required Duration pinTtl,
    required this.maxPinAttempts,
    required Duration lockDuration,
    DateTime Function()? now,
  }) : _pinDigest = sha256.convert(utf8.encode(pin)).bytes,
       _pinTtl = pinTtl,
       _lockDuration = lockDuration,
       _now = now ?? DateTime.now {
    if (pin.isEmpty) throw ArgumentError('pin must not be empty.');
    if (pinTtl <= Duration.zero) {
      throw ArgumentError('pinTtl must be greater than zero.');
    }
    if (maxPinAttempts < 1) {
      throw ArgumentError('maxPinAttempts must be at least 1.');
    }
    if (lockDuration <= Duration.zero) {
      throw ArgumentError('lockDuration must be greater than zero.');
    }
    _pinExpiresAt = _now().add(_pinTtl);
  }

  final int maxPinAttempts;
  final DateTime Function() _now;
  final List<int> _pinDigest;
  final Duration _pinTtl;
  final Duration _lockDuration;
  final TokenStore _tokens = TokenStore();

  late final DateTime _pinExpiresAt;
  DateTime? _lockedUntil;
  int _failedAttempts = 0;
  bool _pinConsumed = false;

  /// Attempts to pair with [pin]. State changes are synchronous, so concurrent
  /// requests cannot both consume the one-time PIN.
  PairResult pair({required String pin, required String deviceName}) {
    final current = _now();

    final lockedUntil = _lockedUntil;
    if (lockedUntil != null) {
      if (current.isBefore(lockedUntil)) {
        return PairResult._(
          PairStatus.locked,
          retryAfterSeconds: _secondsUntil(lockedUntil, current),
        );
      }
      _lockedUntil = null;
      _failedAttempts = 0;
    }

    if (_pinConsumed) {
      return const PairResult._(PairStatus.pinAlreadyUsed);
    }
    if (!current.isBefore(_pinExpiresAt)) {
      return const PairResult._(PairStatus.pinExpired);
    }

    final candidateDigest = sha256.convert(utf8.encode(pin)).bytes;
    if (!_constantTimeEquals(candidateDigest, _pinDigest)) {
      _failedAttempts += 1;
      if (_failedAttempts >= maxPinAttempts) {
        _failedAttempts = 0;
        _lockedUntil = current.add(_lockDuration);
        return PairResult._(
          PairStatus.locked,
          retryAfterSeconds: _ceilSeconds(_lockDuration),
        );
      }
      return const PairResult._(PairStatus.pinInvalid);
    }

    _pinConsumed = true;
    _failedAttempts = 0;
    final token = _tokens.issue(deviceName: deviceName, now: current);
    return PairResult._(PairStatus.success, token: token);
  }

  /// Authenticates a raw bearer token against the stored digests.
  PairedDevice? authenticate(String token) => _tokens.authenticate(token);

  static int _secondsUntil(DateTime deadline, DateTime current) {
    final remainingMs = deadline.difference(current).inMilliseconds;
    final seconds = (remainingMs / 1000).ceil();
    return seconds < 1 ? 1 : seconds;
  }

  static int _ceilSeconds(Duration duration) {
    final seconds = (duration.inMilliseconds / 1000).ceil();
    return seconds < 1 ? 1 : seconds;
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var difference = 0;
    for (var i = 0; i < a.length; i++) {
      difference |= a[i] ^ b[i];
    }
    return difference == 0;
  }
}
