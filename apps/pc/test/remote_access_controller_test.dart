import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/remote/remote_access_prefs.dart';
import 'package:personal_music_pc/remote/remote_host_controller.dart';

Future<int> _findFreePort() async {
  for (var attempt = 0; attempt < 5; attempt++) {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    if (port != 8765 && port >= 1024) return port;
  }
  throw StateError('could not find a free high port');
}

Future<bool> _canConnect(InternetAddress address, int port) async {
  try {
    final socket = await Socket.connect(
      address,
      port,
      timeout: const Duration(milliseconds: 300),
    );
    socket.destroy();
    return true;
  } on SocketException {
    return false;
  } on TimeoutException {
    return false;
  }
}

Future<int> _httpGetStatus(int port, String path) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri.parse('http://127.0.0.1:$port$path'),
    );
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode;
  } finally {
    client.close(force: true);
  }
}

Future<List<String>> _lanAddresses() async {
  final result = <String>[];
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: true,
    );
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (address.type != InternetAddressType.IPv4) continue;
        if (address.isLoopback) continue;
        if (!isAllowedUploadRemoteAddress(address)) continue;
        result.add(address.address);
      }
    }
  } catch (_) {
    // Best effort: the LAN-binding assertion is skipped without interfaces.
  }
  return result;
}

class _ControllablePrefsStore implements RemoteAccessPrefsStore {
  _ControllablePrefsStore(this.current);

  RemoteAccessPrefs current;
  final List<RemoteAccessPrefs> saves = <RemoteAccessPrefs>[];
  Completer<void>? loadGate;
  Completer<void>? loadStarted;
  Completer<void>? saveGate;
  Completer<void>? saveStarted;
  bool failNextSave = false;
  bool failNextLoad = false;

  void blockNextLoad() {
    loadGate = Completer<void>();
    loadStarted = Completer<void>();
  }

  void blockNextSave() {
    saveGate = Completer<void>();
    saveStarted = Completer<void>();
  }

  @override
  Future<RemoteAccessPrefs> load() async {
    final started = loadStarted;
    loadStarted = null;
    if (started != null && !started.isCompleted) started.complete();
    final gate = loadGate;
    loadGate = null;
    if (gate != null) await gate.future;
    if (failNextLoad) {
      failNextLoad = false;
      throw const FileSystemException('load failed');
    }
    return current;
  }

  @override
  Future<void> save(RemoteAccessPrefs next) async {
    saves.add(next);
    final started = saveStarted;
    saveStarted = null;
    if (started != null && !started.isCompleted) started.complete();
    final gate = saveGate;
    saveGate = null;
    if (gate != null) await gate.future;
    if (failNextSave) {
      failNextSave = false;
      throw const FileSystemException('save failed');
    }
    current = next;
  }
}

class _Harness {
  _Harness({
    required this.temp,
    required this.store,
    required this.prefs,
    required this.controller,
  });

  final Directory temp;
  final LibraryStore store;
  final _ControllablePrefsStore prefs;
  final RemoteHostController controller;

  Future<void> dispose() async {
    try {
      await controller.stop();
    } catch (_) {}
    controller.dispose();
    await store.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  }
}

Future<_Harness> _createHarness(RemoteAccessPrefs initial) async {
  final base = Directory(
    p.join(Directory.current.path, 'build', 'pm-test-tmp'),
  );
  await base.create(recursive: true);
  final temp = await base.createTemp('pm-remote-ctrl-');
  final covers = Directory(p.join(temp.path, 'covers'));
  await covers.create(recursive: true);
  final store = await LibraryStore.openInMemory(coverCacheDir: covers.path);
  final prefs = _ControllablePrefsStore(initial);
  final controller = RemoteHostController(
    store: store,
    prefs: prefs,
    logSink: (_) {},
  );
  return _Harness(
    temp: temp,
    store: store,
    prefs: prefs,
    controller: controller,
  );
}

void main() {
  test('P2-1: an un-awaited save completes before a following start reads port/LAN', () async {
    final oldPort = await _findFreePort();
    var newPort = await _findFreePort();
    while (newPort == oldPort) {
      newPort = await _findFreePort();
    }
    final h = await _createHarness(
      RemoteAccessPrefs(enabled: false, port: oldPort, allowLan: true),
    );
    addTearDown(h.dispose);
    await h.controller.initialize();
    expect(h.controller.view.port, oldPort);
    expect(h.controller.view.allowLan, isTrue);
    expect(h.controller.view.isStopped, isTrue);

    h.prefs.blockNextSave();
    final saveStarted = h.prefs.saveStarted!;
    final saveGate = h.prefs.saveGate!;
    final saveFuture = h.controller.saveConnectionSettings(
      port: newPort,
      allowLan: false,
    );
    await saveStarted.future;
    var saveDone = false;
    var startDone = false;
    unawaited(saveFuture.then((_) => saveDone = true));
    final startFuture = h.controller.start();
    unawaited(startFuture.then((_) => startDone = true));

    // While the save is blocked, the queued start must not run with stale
    // settings or start a listener.
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(saveDone, isFalse);
    expect(startDone, isFalse);
    expect(h.controller.view.isRunning, isFalse);
    expect(h.controller.view.isStarting, isFalse);
    expect(h.controller.view.port, oldPort);
    expect(h.prefs.saves.length, 1);
    expect(await _canConnect(InternetAddress.loopbackIPv4, oldPort), isFalse);

    saveGate.complete();
    await saveFuture;
    await startFuture;

    expect(h.controller.view.isRunning, isTrue);
    expect(h.controller.view.enabled, isTrue);
    expect(h.controller.view.port, newPort);
    expect(h.controller.view.allowLan, isFalse);
    expect(h.controller.view.addresses.single.url, 'http://127.0.0.1:$newPort');
    expect(h.prefs.saves, <RemoteAccessPrefs>[
      RemoteAccessPrefs(enabled: false, port: newPort, allowLan: false),
      RemoteAccessPrefs(enabled: true, port: newPort, allowLan: false),
    ]);
    expect(h.prefs.current.enabled, isTrue);
    expect(h.prefs.current.port, newPort);
    expect(h.prefs.current.allowLan, isFalse);

    // The server really bound the new port and not the old one.
    expect(await _canConnect(InternetAddress.loopbackIPv4, oldPort), isFalse);
    expect(await _canConnect(InternetAddress.loopbackIPv4, newPort), isTrue);
    expect(await _httpGetStatus(newPort, '/api/info'), 200);
    // allowLan=false must not bind 0.0.0.0: best-effort probe of any
    // allowed LAN IPv4 when the machine has one.
    final lanAddresses = await _lanAddresses();
    for (final host in lanAddresses) {
      expect(
        await _canConnect(InternetAddress(host), newPort),
        isFalse,
        reason: 'allowLan=false must not expose the LAN address $host',
      );
    }
  });

  test('P3-1: start waits for an in-flight initialize and uses the loaded settings', () async {
    final loadedPort = await _findFreePort();
    final h = await _createHarness(
      RemoteAccessPrefs(enabled: false, port: loadedPort, allowLan: false),
    );
    addTearDown(h.dispose);
    h.prefs.blockNextLoad();
    final loadStarted = h.prefs.loadStarted!;
    final loadGate = h.prefs.loadGate!;
    final initializeFuture = h.controller.initialize();
    await loadStarted.future;

    var startDone = false;
    final startFuture = h.controller.start();
    unawaited(startFuture.then((_) => startDone = true));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(startDone, isFalse, reason: 'start must wait for initialize');
    expect(h.controller.view.isRunning, isFalse);
    expect(h.prefs.saves, isEmpty, reason: 'no prefs write with default 8765');

    loadGate.complete();
    await initializeFuture;
    await startFuture;

    expect(h.controller.view.isRunning, isTrue);
    expect(h.controller.view.port, loadedPort);
    expect(h.controller.view.allowLan, isFalse);
    expect(
      h.controller.view.addresses.single.url,
      'http://127.0.0.1:$loadedPort',
    );
    expect(h.prefs.current.enabled, isTrue);
    expect(h.prefs.current.port, loadedPort);
    expect(await _canConnect(InternetAddress.loopbackIPv4, loadedPort), isTrue);
  });

  test('P3-1: a stop queued behind a slow start runs afterwards and settles stopped', () async {
    final port = await _findFreePort();
    final h = await _createHarness(
      RemoteAccessPrefs(enabled: false, port: port, allowLan: false),
    );
    addTearDown(h.dispose);
    await h.controller.initialize();
    h.prefs.blockNextSave();
    final saveStarted = h.prefs.saveStarted!;
    final saveGate = h.prefs.saveGate!;
    var startDone = false;
    var stopDone = false;
    final startFuture = h.controller.start();
    unawaited(startFuture.then((_) => startDone = true));
    await saveStarted.future;
    final stopFuture = h.controller.stop();
    unawaited(stopFuture.then((_) => stopDone = true));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(startDone, isFalse);
    expect(stopDone, isFalse);
    expect(h.controller.view.isStarting, isTrue);

    saveGate.complete();
    await startFuture;
    await stopFuture;

    expect(h.controller.view.isStopped, isTrue);
    expect(h.controller.view.enabled, isFalse);
    expect(h.controller.view.pin, isEmpty);
    expect(h.controller.view.addresses, isEmpty);
    expect(h.controller.view.sessions, isEmpty);
    expect(h.controller.view.port, port);
    expect(h.controller.view.allowLan, isFalse);
    expect(h.prefs.current.enabled, isFalse);
    expect(h.prefs.current.port, port);
    expect(
      h.prefs.saves.last,
      RemoteAccessPrefs(enabled: false, port: port, allowLan: false),
    );
    expect(await _canConnect(InternetAddress.loopbackIPv4, port), isFalse);
  });

  test('P3-1: dispose during a delayed stop still closes the listener without a late view update', () async {
    final port = await _findFreePort();
    final h = await _createHarness(
      RemoteAccessPrefs(enabled: false, port: port, allowLan: false),
    );
    addTearDown(h.dispose);
    await h.controller.initialize();
    await h.controller.start();
    h.prefs.blockNextSave();
    final saveStarted = h.prefs.saveStarted!;
    final saveGate = h.prefs.saveGate!;
    final stopFuture = h.controller.stop();
    await saveStarted.future;
    final viewBeforeDispose = h.controller.view;
    h.controller.dispose();
    saveGate.complete();
    await stopFuture;

    // The stop already owned the server, so it still closes it; the late
    // view update is skipped because dispose advanced the epoch.
    expect(identical(h.controller.view, viewBeforeDispose), isTrue);
    expect(h.controller.view.isRunning, isTrue);
    expect(await _canConnect(InternetAddress.loopbackIPv4, port), isFalse);
  });
}
