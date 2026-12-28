import 'dart:async';
import 'dart:convert';

import 'package:pm_update/pm_update.dart';

/// Mutable clock shared by the update core and the About card.
class FakeUpdateClock {
  FakeUpdateClock(this.now);

  DateTime now;

  DateTime call() => now;

  void advance(Duration duration) {
    now = now.add(duration);
  }
}

/// One cancellable delay handle created by [FakeUpdateDelayer].
class FakeUpdateDelay implements UpdateDelay {
  final Completer<void> _done = Completer<void>();
  bool cancelled = false;
  bool completed = false;

  @override
  Future<void> get done => _done.future;

  bool get isDone => _done.isCompleted;

  @override
  void cancel() {
    if (_done.isCompleted) return;
    cancelled = true;
    _done.complete();
  }

  void complete() {
    if (_done.isCompleted) return;
    completed = true;
    _done.complete();
  }
}

/// Deterministic [UpdateDelayer]: tests decide exactly when the ~15 s startup
/// delay elapses by calling [completeNext].
class FakeUpdateDelayer implements UpdateDelayer {
  final List<FakeUpdateDelay> _pending = <FakeUpdateDelay>[];
  final List<Duration> requested = <Duration>[];
  int cancelCount = 0;

  @override
  UpdateDelay delay(Duration duration) {
    requested.add(duration);
    final handle = FakeUpdateDelay();
    _pending.add(handle);
    return handle;
  }

  int get pendingCount => _pending.where((handle) => !handle.isDone).length;

  bool get hasPending => pendingCount > 0;

  FakeUpdateDelay? _nextPending() {
    for (final handle in _pending) {
      if (!handle.isDone) return handle;
    }
    return null;
  }

  /// Completes the oldest pending startup delay (as if 15 s elapsed).
  bool completeNext() {
    final handle = _nextPending();
    if (handle == null) return false;
    handle.complete();
    return true;
  }

  void completeAll() {
    while (completeNext()) {}
  }

  /// Cancels the oldest pending startup delay (mirrors controller dispose).
  void cancelNext() {
    final handle = _nextPending();
    if (handle == null) return;
    handle.cancel();
    cancelCount++;
  }
}

/// In-memory [UpdatePrefsStore] that survives a controller rebuild.
class FakeUpdatePrefsStore implements UpdatePrefsStore {
  FakeUpdatePrefsStore([this.data]);

  String? data;
  int loads = 0;
  int saves = 0;

  @override
  Future<String?> load() async {
    loads++;
    return data;
  }

  @override
  Future<void> save(String value) async {
    saves++;
    data = value;
  }

  Map<String, dynamic>? decoded() {
    final raw = data;
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    return decoded is Map<String, dynamic> ? decoded : null;
  }
}

/// Fake transport used by the UI tests. Never touches the network.
class FakeUpdateTransport implements UpdateTransport {
  FakeUpdateTransport([this.handler]);

  Future<UpdateHttpResponse> Function(int call, String url)? handler;
  final List<String> urls = <String>[];
  final List<Duration> timeouts = <Duration>[];
  int calls = 0;

  @override
  Future<UpdateHttpResponse> fetch(String url, {required Duration timeout}) {
    urls.add(url);
    timeouts.add(timeout);
    calls++;
    final current = handler;
    if (current == null) {
      throw StateError('FakeUpdateTransport has no handler');
    }
    return current(calls, url);
  }
}

/// JSON HTTP response helper.
UpdateHttpResponse jsonResponse(
  Object? body, {
  int statusCode = 200,
  Map<String, String> headers = const <String, String>{},
}) {
  return UpdateHttpResponse(
    statusCode: statusCode,
    body: jsonEncode(body),
    headers: headers,
  );
}

/// Exact Windows asset name for a version (release contract).
String windowsAssetFor(String version) {
  return 'personal-music-$version-windows-x64-setup.exe';
}

/// Builds a `/releases/latest` JSON body accepted by `pm_update`.
Map<String, Object?> releaseBody({
  required String tag,
  String? name,
  String body = '',
  List<String>? assets,
  bool draft = false,
  bool prerelease = false,
  String publishedAt = '2026-12-28T00:00:00Z',
}) {
  final version = tag.startsWith('v') ? tag.substring(1) : tag;
  final names = assets ?? <String>[windowsAssetFor(version)];
  return <String, Object?>{
    'tag_name': tag,
    'name': name ?? 'personal-music $tag',
    'body': body,
    'draft': draft,
    'prerelease': prerelease,
    'published_at': publishedAt,
    // Remote URLs are deliberately included so tests can prove the UI never
    // opens or follows them.
    'html_url': 'https://example.invalid/release/$tag',
    'assets_url': 'https://example.invalid/assets/$tag',
    'assets': <Map<String, Object?>>[
      for (final asset in names)
        <String, Object?>{
          'name': asset,
          'browser_download_url': 'https://example.invalid/download/$asset',
        },
    ],
  };
}

/// 200 response for a release.
UpdateHttpResponse releaseResponse({
  required String tag,
  String? name,
  String body = '',
  List<String>? assets,
  bool draft = false,
  bool prerelease = false,
}) {
  return jsonResponse(
    releaseBody(
      tag: tag,
      name: name,
      body: body,
      assets: assets,
      draft: draft,
      prerelease: prerelease,
    ),
  );
}

/// Opens a controller wired to the fake seams.
Future<UpdateController> openFakeUpdateController({
  required FakeUpdateTransport transport,
  required FakeUpdatePrefsStore prefs,
  required FakeUpdateClock clock,
  required FakeUpdateDelayer delayer,
  String currentVersion = '1.0.0',
  bool isDevBuild = false,
}) {
  return UpdateController.open(
    currentVersion: currentVersion,
    platform: UpdatePlatform.windowsX64,
    transport: transport,
    prefs: prefs,
    isDevBuild: isDevBuild,
    clock: clock.call,
    delayer: delayer,
  );
}
