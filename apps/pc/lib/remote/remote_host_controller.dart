import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/remote/remote_access_host.dart';
import 'package:personal_music_pc/remote/remote_access_prefs.dart';

/// Production factory for the embedded remote-access host used by HomeShell.
///
/// [dataDir] is the resolved PC data directory (`PM_PC_DATA_DIR` or
/// `%LOCALAPPDATA%\personal-music`); implementations store `remote_access.json`
/// there and never touch `library_view.json`.
typedef RemoteAccessHostFactory = RemoteAccessHost Function({
  required LibraryStore store,
  required UploadService? uploadService,
  required String dataDir,
});

/// Embedded remote-access host for the PC app (design §8).
///
/// Owns the real [PcCoreServer] lifecycle, the persisted [RemoteAccessPrefs],
/// the in-memory 6-digit pairing PIN, the 1-second snapshot refresh timer and
/// the loopback/LAN address list. All failures surface through safe Chinese
/// [RemoteAccessView.errorMessage] text (or safe thrown `StateError`s for
/// rejected actions); raw exception text, paths, ports, PINs and tokens are
/// never exposed by this class.
///
/// Lifecycle and settings operations ([initialize], [start], [stop],
/// [saveConnectionSettings]) are serialized in call order. A save that has
/// not completed yet is therefore applied to the view and persisted before a
/// following start reads the port/LAN settings, and a queued stop cannot be
/// overwritten by an earlier operation.
class RemoteHostController extends RemoteAccessHost {
  RemoteHostController({
    required this.store,
    required this.prefs,
    this.uploadService,
    this.tagWriteService,
    Random? random,
    this.logSink,
  }) : _random = random ?? Random.secure();

  final LibraryStore store;
  final RemoteAccessPrefsStore prefs;
  final UploadService? uploadService;
  final TagWriteService? tagWriteService;
  final Random _random;
  final void Function(String line)? logSink;

  RemoteAccessView _view = RemoteAccessView.initial;
  PcCoreServer? _server;
  Timer? _refreshTimer;
  Future<void> _opsTail = Future<void>.value();
  bool _disposed = false;
  int _lifecycleEpoch = 0;

  @override
  RemoteAccessView get view => _view;

  // -------------------------------------------------------------------------
  // Lifecycle (design §8)
  // -------------------------------------------------------------------------

  /// Queues [operation] behind every previously requested lifecycle/settings
  /// operation and completes with its result. Failures complete the returned
  /// future (so callers can surface safe errors) while the queue itself keeps
  /// running so later operations are not blocked.
  Future<void> _enqueue(Future<void> Function() operation) {
    final result = _opsTail.then((_) => operation());
    _opsTail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  Future<void> initialize() {
    if (_disposed) return Future<void>.value();
    return _enqueue(_initializeLocked);
  }

  Future<void> _initializeLocked() async {
    if (_disposed || _view.isRunning || _view.isStarting || _server != null) {
      return;
    }
    final epoch = _lifecycleEpoch;
    RemoteAccessPrefs loaded;
    try {
      loaded = await prefs.load();
    } catch (_) {
      loaded = RemoteAccessPrefs.defaults;
    }
    if (!isValidRemoteAccessPort(loaded.port)) {
      loaded = RemoteAccessPrefs.defaults;
    }
    if (_disposed ||
        epoch != _lifecycleEpoch ||
        _view.isRunning ||
        _view.isStarting ||
        _server != null) {
      return;
    }
    _view = _view.copyWith(
      status: RemoteAccessStatus.stopped,
      enabled: loaded.enabled,
      port: loaded.port,
      allowLan: loaded.allowLan,
      pin: '',
      pinExpiresAt: null,
      pinConsumed: false,
      lockedUntil: null,
      addresses: const <RemoteAccessAddress>[],
      sessions: const <RemoteAccessSession>[],
      errorMessage: null,
    );
    if (loaded.enabled) {
      await _startLocked();
    } else {
      notifyListeners();
    }
  }

  @override
  Future<void> start() {
    if (_disposed) return Future<void>.value();
    return _enqueue(_startLocked);
  }

  Future<void> _startLocked() async {
    if (_disposed || _view.isStarting || _view.isRunning || _server != null) {
      return;
    }
    final epoch = ++_lifecycleEpoch;
    final port = _view.port;
    final allowLan = _view.allowLan;
    final pin = _generatePin();
    _view = _view.copyWith(
      status: RemoteAccessStatus.starting,
      enabled: true,
      pin: '',
      pinExpiresAt: null,
      pinConsumed: false,
      lockedUntil: null,
      addresses: const <RemoteAccessAddress>[],
      sessions: const <RemoteAccessSession>[],
      errorMessage: null,
    );
    notifyListeners();

    // Persist the user's intent before touching the network. A failure here
    // cancels the start with a safe message rather than starting a service
    // that would silently vanish on the next launch.
    try {
      await prefs.save(
        RemoteAccessPrefs(enabled: true, port: port, allowLan: allowLan),
      );
    } catch (_) {
      if (_disposed || epoch != _lifecycleEpoch) return;
      _view = _view.copyWith(
        status: RemoteAccessStatus.failed,
        enabled: true,
        errorMessage: '无法保存远程访问设置，请检查数据目录后重试。',
      );
      notifyListeners();
      return;
    }
    if (_disposed || epoch != _lifecycleEpoch) return;

    PcCoreServer? candidate;
    try {
      candidate = PcCoreServer(
        config: ServiceConfig.embedded(
          host: allowLan ? '0.0.0.0' : '127.0.0.1',
          port: port,
          pin: pin,
        ),
        libraryStore: store,
        uploadService: uploadService,
        tagWriteService: tagWriteService,
        logSink: logSink,
      );
      await candidate.start();
    } catch (error) {
      await _closeQuietly(candidate);
      if (_disposed || epoch != _lifecycleEpoch) return;
      _view = _view.copyWith(
        status: RemoteAccessStatus.failed,
        enabled: true,
        pin: '',
        pinExpiresAt: null,
        pinConsumed: false,
        lockedUntil: null,
        addresses: const <RemoteAccessAddress>[],
        sessions: const <RemoteAccessSession>[],
        errorMessage: _startFailureMessage(error),
      );
      notifyListeners();
      return;
    }

    final boundPort = candidate.port;
    final addresses = await _collectAddresses(
      port: boundPort,
      allowLan: allowLan,
    );
    if (_disposed || epoch != _lifecycleEpoch) {
      await _closeQuietly(candidate);
      return;
    }
    _server = candidate;
    _view = _view.copyWith(pin: pin);
    _refreshSnapshotQuietly();
    _view = _view.copyWith(
      status: RemoteAccessStatus.running,
      enabled: true,
      addresses: addresses,
      errorMessage: null,
    );
    _startRefreshTimer();
    notifyListeners();
  }

  @override
  Future<void> stop() {
    if (_disposed) return Future<void>.value();
    return _enqueue(_stopLocked);
  }

  Future<void> _stopLocked() async {
    if (_disposed) return;
    final epoch = ++_lifecycleEpoch;
    _stopRefreshTimer();
    final server = _server;
    _server = null;
    String? error;
    try {
      await prefs.save(
        RemoteAccessPrefs(
          enabled: false,
          port: _view.port,
          allowLan: _view.allowLan,
        ),
      );
    } catch (_) {
      error = '已停止远程访问，但无法保存设置，下次启动时可能仍会自动启用。';
    }
    if (server != null) {
      try {
        await server.close();
      } catch (_) {
        error ??= '停止远程访问时出现错误，请稍后重试。';
      }
    }
    // A newer lifecycle operation (or dispose) changed the epoch while the
    // prefs write/listener close was in flight; never overwrite that view.
    if (_disposed || epoch != _lifecycleEpoch) return;
    _view = _view.copyWith(
      status: RemoteAccessStatus.stopped,
      enabled: false,
      pin: '',
      pinExpiresAt: null,
      pinConsumed: false,
      lockedUntil: null,
      addresses: const <RemoteAccessAddress>[],
      sessions: const <RemoteAccessSession>[],
      errorMessage: error,
    );
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Settings / pairing actions
  // -------------------------------------------------------------------------

  @override
  Future<void> saveConnectionSettings({
    required int port,
    required bool allowLan,
  }) {
    if (_disposed) return Future<void>.value();
    return _enqueue(
      () => _saveConnectionSettingsLocked(port: port, allowLan: allowLan),
    );
  }

  Future<void> _saveConnectionSettingsLocked({
    required int port,
    required bool allowLan,
  }) async {
    if (_disposed) return;
    // Re-checked when this queued operation actually runs: an earlier queued
    // start may have moved the host to starting/running in the meantime.
    if (!_view.canEditSettings) {
      throw StateError('远程访问运行中，无法修改连接设置。');
    }
    if (!isValidRemoteAccessPort(port)) {
      throw ArgumentError('端口必须在 1–65535 之间。');
    }
    try {
      await prefs.save(
        RemoteAccessPrefs(
          enabled: _view.enabled,
          port: port,
          allowLan: allowLan,
        ),
      );
    } catch (_) {
      throw StateError('保存连接设置失败，请稍后重试。');
    }
    if (_disposed) return;
    _view = _view.copyWith(port: port, allowLan: allowLan);
    notifyListeners();
  }

  @override
  Future<void> rotatePin() async {
    final server = _server;
    if (_disposed || !_view.isRunning || server == null) {
      throw StateError('远程访问未运行，无法重新生成 PIN。');
    }
    final pin = _generatePin();
    try {
      server.rotatePairingPin(pin);
      _refreshSnapshot();
    } catch (_) {
      throw StateError('重新生成 PIN 失败，请稍后重试。');
    }
    if (_disposed || !identical(_server, server)) return;
    _view = _view.copyWith(pin: pin, errorMessage: null);
    notifyListeners();
  }

  @override
  Future<void> revokeSession(String id) async {
    final server = _server;
    if (_disposed || !_view.isRunning || server == null) {
      throw StateError('远程访问未运行，无法断开设备。');
    }
    try {
      server.revokePairedSession(id);
      _refreshSnapshot();
    } catch (_) {
      throw StateError('断开设备失败，请稍后重试。');
    }
    if (_disposed || !identical(_server, server)) return;
    notifyListeners();
  }

  @override
  Future<void> revokeAllSessions() async {
    final server = _server;
    if (_disposed || !_view.isRunning || server == null) {
      throw StateError('远程访问未运行，无法断开设备。');
    }
    try {
      server.revokeAllPairedSessions();
      _refreshSnapshot();
    } catch (_) {
      throw StateError('断开全部设备失败，请稍后重试。');
    }
    if (_disposed || !identical(_server, server)) return;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _lifecycleEpoch++;
    _stopRefreshTimer();
    final server = _server;
    _server = null;
    unawaited(_closeQuietly(server));
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // Internals
  // -------------------------------------------------------------------------

  String _generatePin() => _random.nextInt(1000000).toString().padLeft(6, '0');

  void _startRefreshTimer() {
    _stopRefreshTimer();
    _refreshTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final server = _server;
      if (_disposed || !_view.isRunning || server == null) return;
      try {
        _refreshSnapshot();
      } catch (_) {
        return;
      }
      notifyListeners();
    });
  }

  void _stopRefreshTimer() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
  }

  void _refreshSnapshotQuietly() {
    try {
      _refreshSnapshot();
    } catch (_) {
      // Pairing state is in memory and only unavailable if the server was
      // closed concurrently; the timer retries.
    }
  }

  void _refreshSnapshot() {
    final server = _server;
    if (server == null) return;
    final snapshot = server.pairingSnapshot;
    final sessions = snapshot.sessions
        .map(
          (session) => RemoteAccessSession(
            id: session.id,
            deviceName: session.deviceName,
            issuedAt: session.issuedAt,
          ),
        )
        .toList(growable: false);
    _view = _view.copyWith(
      pinExpiresAt: snapshot.pinExpiresAt,
      pinConsumed: snapshot.pinConsumed,
      lockedUntil: snapshot.lockedUntil,
      sessions: List<RemoteAccessSession>.unmodifiable(sessions),
    );
  }

  Future<List<RemoteAccessAddress>> _collectAddresses({
    required int port,
    required bool allowLan,
  }) async {
    final addresses = <RemoteAccessAddress>[
      RemoteAccessAddress(
        uri: Uri(scheme: 'http', host: '127.0.0.1', port: port),
        kind: RemoteAccessAddressKind.loopback,
      ),
    ];
    if (!allowLan) {
      return List<RemoteAccessAddress>.unmodifiable(addresses);
    }
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: true,
      );
      final seen = <String>{'127.0.0.1'};
      final lan = <String>[];
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (address.type != InternetAddressType.IPv4) continue;
          if (address.isLoopback) continue;
          if (!isAllowedUploadRemoteAddress(address)) continue;
          if (seen.add(address.address)) lan.add(address.address);
        }
      }
      lan.sort();
      for (final host in lan) {
        addresses.add(
          RemoteAccessAddress(
            uri: Uri(scheme: 'http', host: host, port: port),
            kind: RemoteAccessAddressKind.lan,
          ),
        );
      }
    } catch (_) {
      // Interface enumeration is best-effort; loopback always remains.
    }
    return List<RemoteAccessAddress>.unmodifiable(addresses);
  }

  String _startFailureMessage(Object error) {
    if (error is SocketException) {
      final code = error.osError?.errorCode;
      final detail = '${error.message} ${error.osError?.message ?? ''}'
          .toLowerCase();
      // Dart reports a same-process duplicate bind with OS code -1 and a
      // message about the "shared flag", while a foreign listener usually
      // yields 10048 (Windows) / 98 (Linux) / 48 (macOS). Match both shapes
      // without ever surfacing the raw message.
      final addressInUse =
          code == 98 ||
          code == 48 ||
          code == 10048 ||
          detail.contains('address already in use') ||
          detail.contains('only one usage of each socket address') ||
          detail.contains('shared flag to bind()');
      if (addressInUse) {
        return '端口已被占用，请更换端口后重试。';
      }
      final permissionDenied =
          code == 13 ||
          code == 10013 ||
          detail.contains('permission denied') ||
          detail.contains('access is denied') ||
          detail.contains('access denied');
      if (permissionDenied) {
        return '没有权限监听所选端口，请更换端口后重试。';
      }
      return '启动远程访问失败，请稍后重试。';
    }
    if (error is ConfigException) {
      return '远程访问配置无效，请检查端口设置后重试。';
    }
    if (error is StateError) {
      return '远程访问服务暂时不可用，请稍后重试。';
    }
    return '启动远程访问失败，请稍后重试。';
  }

  Future<void> _closeQuietly(PcCoreServer? server) async {
    if (server == null) return;
    try {
      await server.close();
    } catch (_) {
      // Closing is best-effort; the controller already forgets the server.
    }
  }
}
