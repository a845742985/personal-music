import 'dart:async';
import 'dart:convert';

import 'package:pm_update/pm_update.dart';

/// Fixed test start instant: 2026-12-28 02:00:00 UTC.
final DateTime testStart = DateTime.utc(2026, 12, 28, 2, 0, 0);

/// Manually advanced clock.
final class TestClock {
  TestClock([DateTime? start]) : now = start ?? testStart;

  DateTime now;

  DateTime call() => now;

  void advance(Duration duration) {
    now = now.add(duration);
  }
}

/// Transport that replays a queue of responses, futures or thrown errors.
final class FakeTransport implements UpdateTransport {
  FakeTransport([Iterable<Object> responses = const <Object>[]])
    : _responses = List<Object>.of(responses);

  final List<Object> _responses;
  final List<String> requestedUrls = <String>[];
  final List<Duration> requestedTimeouts = <Duration>[];

  int get callCount => requestedUrls.length;

  @override
  Future<UpdateHttpResponse> fetch(String url, {required Duration timeout}) {
    requestedUrls.add(url);
    requestedTimeouts.add(timeout);
    if (_responses.isEmpty) {
      throw StateError('FakeTransport has no queued response for url');
    }
    final next = _responses.removeAt(0);
    if (next is UpdateHttpResponse) {
      return Future<UpdateHttpResponse>.value(next);
    }
    if (next is Future<UpdateHttpResponse>) {
      return next;
    }
    throw next;
  }
}

/// In-memory persistence with failure injection and save logging.
final class MemoryPrefsStore implements UpdatePrefsStore {
  String? data;
  int loadCount = 0;
  int saveCount = 0;
  bool failOnLoad = false;
  bool failOnSave = false;
  final List<String> savedPayloads = <String>[];

  @override
  Future<String?> load() async {
    loadCount++;
    if (failOnLoad) {
      throw StateError('load failed');
    }
    return data;
  }

  @override
  Future<void> save(String value) async {
    saveCount++;
    if (failOnSave) {
      throw StateError('save failed');
    }
    data = value;
    savedPayloads.add(value);
  }
}

/// One fake delay. It completes only when the test asks or when cancelled.
final class FakeDelay implements UpdateDelay {
  FakeDelay(this.duration);

  final Duration duration;
  final Completer<void> _completer = Completer<void>();
  bool _finished = false;
  bool _cancelled = false;

  /// Whether [cancel] ended this delay.
  bool get cancelled => _cancelled;

  /// Whether this delay has completed or been cancelled.
  bool get finished => _finished;

  @override
  Future<void> get done => _completer.future;

  @override
  void cancel() {
    if (_finished) {
      return;
    }
    _finished = true;
    _cancelled = true;
    _completer.complete();
  }

  /// Simulates the delay elapsing.
  void complete() {
    if (_finished) {
      return;
    }
    _finished = true;
    _completer.complete();
  }
}

/// Delayer whose waits complete only when the test asks.
final class FakeDelayer implements UpdateDelayer {
  final List<Duration> requested = <Duration>[];
  final List<FakeDelay> handles = <FakeDelay>[];

  int get pendingCount => handles.where((handle) => !handle.finished).length;

  @override
  UpdateDelay delay(Duration duration) {
    requested.add(duration);
    final handle = FakeDelay(duration);
    handles.add(handle);
    return handle;
  }

  void completeNext() {
    final pending = handles.where((handle) => !handle.finished).toList();
    if (pending.isEmpty) {
      throw StateError('no pending delay');
    }
    pending.first.complete();
  }
}

/// Delayer that throws synchronously to exercise fail-closed timer handling.
final class ThrowingDelayer implements UpdateDelayer {
  const ThrowingDelayer();

  @override
  UpdateDelay delay(Duration duration) => throw StateError('timer failed');
}

/// HTTP 200 JSON response helper.
UpdateHttpResponse jsonResponse(
  Object? json, {
  int statusCode = 200,
  Map<String, String> headers = const <String, String>{},
}) {
  return UpdateHttpResponse(
    statusCode: statusCode,
    body: jsonEncode(json),
    headers: headers,
  );
}

/// Asset entries for a version, including hostile URLs that must be ignored.
List<Map<String, Object?>> assetsFor(String version) {
  return <Map<String, Object?>>[
    <String, Object?>{
      'name': 'personal-music-$version-windows-x64-setup.exe',
      'browser_download_url': 'https://evil.example/windows.exe',
    },
    <String, Object?>{
      'name': 'personal-music-$version-android-universal.apk',
      'browser_download_url': 'https://evil.example/android.apk',
    },
    <String, Object?>{
      'name': 'SHA256SUMS.txt',
      'browser_download_url': 'https://evil.example/SHA256SUMS.txt',
    },
    <String, Object?>{
      'name': 'Source code (zip)',
      'browser_download_url': 'https://evil.example/source.zip',
    },
  ];
}

/// Release JSON body with optional overrides.
Map<String, Object?> releaseJson({
  String tag = 'v2.0.0',
  bool draft = false,
  bool prerelease = false,
  Object? assets,
  String? name = 'personal-music 2.0.0',
  Object? body = 'Plain notes',
  String? publishedAt = '2026-12-28T00:00:00Z',
  String? htmlUrl = 'https://evil.example/release',
  String? assetsUrl = 'https://evil.example/assets',
  String? uploadUrl = 'https://evil.example/upload',
}) {
  return <String, Object?>{
    'tag_name': tag,
    'draft': draft,
    'prerelease': prerelease,
    'name': name,
    'body': body,
    'published_at': publishedAt,
    'html_url': htmlUrl,
    'assets_url': assetsUrl,
    'upload_url': uploadUrl,
    'assets': ?assets,
  };
}

/// HTTP 200 response for a valid release newer than the default local version.
UpdateHttpResponse releaseResponse({
  String tag = 'v2.0.0',
  List<Map<String, Object?>>? assets,
  Map<String, String> headers = const <String, String>{},
  Object? body = 'Plain notes',
}) {
  final numeric = tag.replaceFirst('v', '');
  return jsonResponse(
    releaseJson(tag: tag, assets: assets ?? assetsFor(numeric), body: body),
    headers: headers,
  );
}

/// Builds a controller for tests and optionally confirms the disclosure.
Future<UpdateController> buildController({
  required FakeTransport transport,
  TestClock? clock,
  MemoryPrefsStore? prefs,
  UpdateDelayer? delayer,
  Duration? requestTimeout,
  String version = '1.0.0',
  UpdatePlatform platform = UpdatePlatform.windowsX64,
  bool isDevBuild = false,
  bool confirmDisclosure = true,
  bool autoCheckEnabled = true,
}) async {
  final resolvedClock = clock ?? TestClock();
  final controller = await UpdateController.open(
    currentVersion: version,
    platform: platform,
    transport: transport,
    prefs: prefs,
    isDevBuild: isDevBuild,
    clock: resolvedClock.call,
    delayer: delayer ?? FakeDelayer(),
    requestTimeout: requestTimeout,
  );
  if (confirmDisclosure) {
    await controller.markDisclosureSeen(autoCheckEnabled: autoCheckEnabled);
  }
  return controller;
}
