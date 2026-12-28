import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:pm_contract/pm_contract.dart' show maxPinLength;

/// A paired device record. It never contains the raw bearer token.
class PairedDevice {
  const PairedDevice({required this.deviceName, required this.issuedAt});

  final String deviceName;
  final DateTime issuedAt;
}

/// A locally manageable paired session.
///
/// [id] is an opaque process-local sequence such as `s1`. It is never a
/// token, a token digest, or any other credential: it is only used by the
/// local host UI to list and revoke sessions.
class PairedSession {
  const PairedSession({
    required this.id,
    required this.deviceName,
    required this.issuedAt,
  });

  final String id;
  final String deviceName;
  final DateTime issuedAt;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'deviceName': deviceName,
    'issuedAt': issuedAt.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      other is PairedSession &&
      other.id == id &&
      other.deviceName == deviceName &&
      other.issuedAt == issuedAt;

  @override
  int get hashCode => Object.hash(id, deviceName, issuedAt);
}

/// A read-only snapshot of pairing state for the local host UI.
///
/// It never contains the PIN, a raw bearer token, or a token digest.
class PairingSnapshot {
  PairingSnapshot({
    required this.pinExpiresAt,
    required this.pinConsumed,
    required this.lockedUntil,
    required List<PairedSession> sessions,
  }) : sessions = List<PairedSession>.unmodifiable(sessions);

  final DateTime pinExpiresAt;
  final bool pinConsumed;
  final DateTime? lockedUntil;
  final List<PairedSession> sessions;

  Map<String, Object?> toJson() => <String, Object?>{
    'pinExpiresAt': pinExpiresAt.toUtc().toIso8601String(),
    'pinConsumed': pinConsumed,
    'lockedUntil': lockedUntil?.toUtc().toIso8601String(),
    'sessions': <Map<String, Object?>>[
      for (final session in sessions) session.toJson(),
    ],
  };
}

/// In-memory bearer token store keyed only by SHA-256 digests of the tokens.
class TokenStore {
  /// 32 random bytes per token, as required by the S0-06 contract.
  static const int tokenByteLength = 32;

  final Random _random = Random.secure();
  final Map<String, PairedDevice> _byDigest = <String, PairedDevice>{};
  final Map<String, String> _sessionIdByDigest = <String, String>{};
  final Map<String, String> _digestBySessionId = <String, String>{};
  int _nextSessionNumber = 0;

  /// Issues a fresh token and stores only its SHA-256 digest.
  ///
  /// The raw token is returned to the caller once and is never retained here.
  String issue({required String deviceName, required DateTime now}) {
    final token = _generateToken();
    final digest = _digestHex(token);
    final sessionId = 's${++_nextSessionNumber}';
    _byDigest[digest] = PairedDevice(deviceName: deviceName, issuedAt: now);
    _sessionIdByDigest[digest] = sessionId;
    _digestBySessionId[sessionId] = digest;
    return token;
  }

  /// Returns the device bound to [token], or null when the token is unknown.
  PairedDevice? authenticate(String token) => _byDigest[_digestHex(token)];

  /// Current paired sessions in issuance order (oldest first).
  ///
  /// Revoked sessions disappear immediately. Session ids are opaque local
  /// sequence names and never expose tokens or digests.
  List<PairedSession> get sessions =>
      List<PairedSession>.unmodifiable(<PairedSession>[
        for (final entry in _byDigest.entries)
          PairedSession(
            id: _sessionIdByDigest[entry.key]!,
            deviceName: entry.value.deviceName,
            issuedAt: entry.value.issuedAt,
          ),
      ]);

  /// Immediately revokes the session with [id]. Returns whether it existed.
  bool revokeSession(String id) {
    final digest = _digestBySessionId.remove(id);
    if (digest == null) return false;
    _sessionIdByDigest.remove(digest);
    _byDigest.remove(digest);
    return true;
  }

  /// Revokes every paired session and returns how many were removed.
  int revokeAllSessions() {
    final count = _byDigest.length;
    _byDigest.clear();
    _sessionIdByDigest.clear();
    _digestBySessionId.clear();
    return count;
  }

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
/// * The PIN is valid until the configured TTL elapses after construction or
///   the last [rotatePin].
/// * A correct PIN is consumed atomically; later attempts fail as already used.
/// * Five consecutive wrong attempts (configurable) lock pairing for the
///   configured lock duration. The attempt that triggers the lock is the first
///   one to return [PairStatus.locked]; every attempt while locked is also
///   locked, even with the correct PIN. The counter resets when the lock ends.
/// * Issued tokens remain valid until explicitly revoked, or until the process
///   exits (in-memory store only). [rotatePin] preserves issued tokens.
class PairingService {
  PairingService({
    required String pin,
    required Duration pinTtl,
    required this.maxPinAttempts,
    required Duration lockDuration,
    DateTime Function()? now,
  }) : _pinTtl = pinTtl,
       _lockDuration = lockDuration,
       _now = now ?? DateTime.now {
    if (pin.isEmpty) throw ArgumentError('pin must not be empty.');
    if (pin.length > maxPinLength) {
      throw ArgumentError('pin must be at most $maxPinLength characters.');
    }
    if (pinTtl <= Duration.zero) {
      throw ArgumentError('pinTtl must be greater than zero.');
    }
    if (maxPinAttempts < 1) {
      throw ArgumentError('maxPinAttempts must be at least 1.');
    }
    if (lockDuration <= Duration.zero) {
      throw ArgumentError('lockDuration must be greater than zero.');
    }
    _pinDigest = sha256.convert(utf8.encode(pin)).bytes;
    _pinExpiresAt = _now().add(_pinTtl);
  }

  final int maxPinAttempts;
  final DateTime Function() _now;
  final Duration _pinTtl;
  final Duration _lockDuration;
  final TokenStore _tokens = TokenStore();

  List<int> _pinDigest = const <int>[];
  late DateTime _pinExpiresAt;
  DateTime? _lockedUntil;
  int _failedAttempts = 0;
  bool _pinConsumed = false;

  /// When the current PIN expires. Reset by [rotatePin].
  DateTime get pinExpiresAt => _pinExpiresAt;

  /// Whether the current PIN has been consumed by a successful pairing.
  bool get pinConsumed => _pinConsumed;

  /// End of the active lockout window, or null when pairing is not locked.
  ///
  /// Returns null once the stored deadline has passed, even before the next
  /// pairing attempt clears the internal counter.
  DateTime? get lockedUntil {
    final until = _lockedUntil;
    if (until == null) return null;
    return _now().isBefore(until) ? until : null;
  }

  /// Current paired sessions in issuance order (oldest first).
  List<PairedSession> get sessions => _tokens.sessions;

  /// A read-only snapshot of PIN and session state. Never exposes the PIN or
  /// any token/token digest.
  PairingSnapshot get snapshot => PairingSnapshot(
    pinExpiresAt: _pinExpiresAt,
    pinConsumed: _pinConsumed,
    lockedUntil: lockedUntil,
    sessions: _tokens.sessions,
  );

  /// Immediately revokes one paired session by its local opaque id.
  bool revokeSession(String id) => _tokens.revokeSession(id);

  /// Immediately revokes every paired session; returns how many existed.
  int revokeAllSessions() => _tokens.revokeAllSessions();

  /// Replaces the pairing PIN, resetting its TTL, consumption flag, failure
  /// counter, and lockout. Already paired tokens remain valid.
  void rotatePin(String newPin) {
    if (newPin.isEmpty) throw ArgumentError('pin must not be empty.');
    if (newPin.length > maxPinLength) {
      throw ArgumentError('pin must be at most $maxPinLength characters.');
    }
    _pinDigest = sha256.convert(utf8.encode(newPin)).bytes;
    _pinExpiresAt = _now().add(_pinTtl);
    _pinConsumed = false;
    _failedAttempts = 0;
    _lockedUntil = null;
  }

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
