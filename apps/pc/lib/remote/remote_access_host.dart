import 'package:flutter/foundation.dart';
import 'package:personal_music_pc/remote/remote_access_prefs.dart';

/// Lifecycle state of the embedded remote-access host.
enum RemoteAccessStatus { stopped, starting, running, failed }

/// Where a displayed access address can be reached from.
enum RemoteAccessAddressKind { loopback, lan }

/// One URL exposed by the running host (loopback or LAN).
class RemoteAccessAddress {
  const RemoteAccessAddress({required this.uri, required this.kind});

  final Uri uri;
  final RemoteAccessAddressKind kind;

  /// Full URL including scheme and port, e.g. `http://127.0.0.1:8765`.
  String get url => uri.toString();

  @override
  String toString() => 'RemoteAccessAddress($kind: $url)';
}

/// One paired device session as shown in the local settings UI.
///
/// [id] is the opaque local session id; it is never a token or token digest.
class RemoteAccessSession {
  const RemoteAccessSession({
    required this.id,
    required this.deviceName,
    required this.issuedAt,
  });

  final String id;
  final String deviceName;
  final DateTime issuedAt;

  @override
  String toString() => 'RemoteAccessSession($id, $deviceName, $issuedAt)';
}

const Object _unset = Object();

/// Immutable view rendered by `RemoteAccessSection`.
///
/// The view deliberately carries no token, file path or other secret. The PIN
/// is only held in memory by the host and shown to the local user.
class RemoteAccessView {
  const RemoteAccessView({
    this.status = RemoteAccessStatus.stopped,
    this.enabled = false,
    this.pin = '',
    this.pinExpiresAt,
    this.pinConsumed = false,
    this.lockedUntil,
    this.addresses = const <RemoteAccessAddress>[],
    this.sessions = const <RemoteAccessSession>[],
    this.port = defaultRemoteAccessPort,
    this.allowLan = false,
    this.errorMessage,
  });

  /// Safe initial state: stopped, defaults, no PIN/sessions/addresses.
  static const RemoteAccessView initial = RemoteAccessView();

  final RemoteAccessStatus status;

  /// Persisted user intent (true after enabling, even while starting).
  final bool enabled;

  /// Current 6-digit PIN, empty when no PIN is held.
  final String pin;

  /// When the current PIN expires (null when none is shown).
  final DateTime? pinExpiresAt;

  /// Whether the current PIN has already paired one device.
  final bool pinConsumed;

  /// While in the future, PIN pairing is locked after too many attempts.
  final DateTime? lockedUntil;

  /// Loopback and (when allowed) LAN addresses, with port included.
  final List<RemoteAccessAddress> addresses;

  /// Paired sessions in issue order.
  final List<RemoteAccessSession> sessions;

  /// Configured listening port (1..65535).
  final int port;

  /// Whether LAN access is configured.
  final bool allowLan;

  /// Safe Chinese error text for the last failure; null when healthy.
  final String? errorMessage;

  bool get isRunning => status == RemoteAccessStatus.running;
  bool get isStarting => status == RemoteAccessStatus.starting;
  bool get isStopped => status == RemoteAccessStatus.stopped;
  bool get isFailed => status == RemoteAccessStatus.failed;

  /// Connection settings can only be edited while the service is not active.
  bool get canEditSettings => isStopped || isFailed;

  /// Whether a PIN is currently available for display/rotation.
  bool get hasPin => pin.isNotEmpty;

  /// Returns a copy with selected fields replaced. Pass `null` explicitly to
  /// [pinExpiresAt], [lockedUntil] or [errorMessage] to clear them.
  RemoteAccessView copyWith({
    RemoteAccessStatus? status,
    bool? enabled,
    String? pin,
    Object? pinExpiresAt = _unset,
    bool? pinConsumed,
    Object? lockedUntil = _unset,
    List<RemoteAccessAddress>? addresses,
    List<RemoteAccessSession>? sessions,
    int? port,
    bool? allowLan,
    Object? errorMessage = _unset,
  }) {
    return RemoteAccessView(
      status: status ?? this.status,
      enabled: enabled ?? this.enabled,
      pin: pin ?? this.pin,
      pinExpiresAt: identical(pinExpiresAt, _unset)
          ? this.pinExpiresAt
          : pinExpiresAt as DateTime?,
      pinConsumed: pinConsumed ?? this.pinConsumed,
      lockedUntil: identical(lockedUntil, _unset)
          ? this.lockedUntil
          : lockedUntil as DateTime?,
      addresses: addresses ?? this.addresses,
      sessions: sessions ?? this.sessions,
      port: port ?? this.port,
      allowLan: allowLan ?? this.allowLan,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }
}

/// ChangeNotifier seam between the settings UI and the embedded HTTP host.
///
/// H0 defines the contract and a fake-able base class; H1's production
/// `RemoteHostController` implements it with the real store/server. The UI
/// listens to [view] and never mutates host state directly.
///
/// Implementations must:
/// * call [notifyListeners] whenever [view] changes;
/// * notify `status = starting` before awaiting a slow start;
/// * notify at least once per second while running so PIN countdowns refresh
///   (the UI never calls `requestFocus` on those notifications);
/// * report failures via a safe Chinese [RemoteAccessView.errorMessage] that
///   contains no path, token, PIN or raw exception text;
/// * keep [RemoteAccessView.addresses] and [RemoteAccessView.sessions] empty
///   unless running (stop, failed start and initialize clear the in-memory
///   PIN/session state);
/// * keep [RemoteAccessView.pin] and sessions in memory only.
abstract class RemoteAccessHost extends ChangeNotifier {
  /// Current immutable view.
  RemoteAccessView get view;

  RemoteAccessStatus get status => view.status;
  bool get isRunning => view.isRunning;
  bool get isStarting => view.isStarting;
  bool get isStopped => view.isStopped;
  bool get hasFailed => view.isFailed;
  bool get enabled => view.enabled;
  bool get canEditSettings => view.canEditSettings;
  String get pin => view.pin;
  DateTime? get pinExpiresAt => view.pinExpiresAt;
  bool get pinConsumed => view.pinConsumed;
  DateTime? get lockedUntil => view.lockedUntil;
  List<RemoteAccessAddress> get addresses => view.addresses;
  List<RemoteAccessSession> get sessions => view.sessions;
  int get port => view.port;
  bool get allowLan => view.allowLan;
  String? get errorMessage => view.errorMessage;

  /// Loads persisted prefs and auto-starts only when `enabled=true` was saved.
  /// Failures are reported through [view.errorMessage], never thrown.
  Future<void> initialize();

  /// Persists `enabled=true` and starts the host. Must be safe to call as a
  /// retry after a failed start.
  Future<void> start();

  /// Stops the host and persists `enabled=false`.
  Future<void> stop();

  /// Main UI toggle: [start] when true, [stop] when false.
  Future<void> setEnabled(bool enabled) => enabled ? start() : stop();

  /// Persists connection settings. Only valid while not starting/running
  /// (`view.canEditSettings`); the UI disables the fields otherwise and
  /// validates 1..65535 before calling. Implementations reject invalid ports
  /// and running-state changes. New values take effect on the next start.
  Future<void> saveConnectionSettings({
    required int port,
    required bool allowLan,
  });

  /// Rotates the PIN while running: resets expiry, consumed and lock state,
  /// keeps already-paired sessions, and updates [view.pin].
  Future<void> rotatePin();

  /// Revokes one paired session immediately; the old token then gets 401.
  Future<void> revokeSession(String id);

  /// Revokes every paired session immediately.
  Future<void> revokeAllSessions();
}
