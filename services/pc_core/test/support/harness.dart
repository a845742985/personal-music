import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pc_core/pc_core.dart';
import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

const String testPin = '742913';
const String wrongPin = '000000';
const String testDeviceName = 'Test Pixel';

/// Deterministic synthetic bytes. They are not valid audio and are never
/// submitted as real audio evidence.
Uint8List syntheticBytes(int length, {int seed = 1}) {
  final bytes = Uint8List(length);
  for (var i = 0; i < length; i++) {
    bytes[i] = (seed * 31 + i * 17 + (i ~/ 7) * 13) & 0xFF;
  }
  return bytes;
}

/// Controllable clock so TTL and lockout tests need no wall-clock sleeps.
class FakeClock {
  FakeClock(this.now);

  DateTime now;

  void advance(Duration duration) {
    now = now.add(duration);
  }
}

/// Captured HTTP response.
class HttpResult {
  HttpResult({
    required this.statusCode,
    required this.headers,
    required this.bodyBytes,
  });

  final int statusCode;
  final Map<String, List<String>> headers;
  final List<int> bodyBytes;

  String get body => utf8.decode(bodyBytes);

  Object? get json => jsonDecode(body);

  String? header(String name) {
    final values = headers[name.toLowerCase()];
    if (values == null || values.isEmpty) return null;
    return values.join(', ');
  }

  ApiErrorEnvelope get error => ApiErrorEnvelope.fromJson(json);
}

/// Asserts the uniform JSON error envelope and that it contains nothing else.
void expectErrorEnvelope(
  HttpResult result, {
  required int status,
  required String code,
  String? reason,
}) {
  expect(result.statusCode, status, reason: reason ?? result.body);
  expect(result.header('content-type'), contains('application/json'));
  final decoded = result.json;
  expect(decoded, isA<Map<String, Object?>>());
  final envelope = ApiErrorEnvelope.fromJson(decoded);
  expect(envelope.code, code);
  expect(envelope.message, isNotEmpty);

  final map = decoded! as Map<String, dynamic>;
  expect(map.keys.toSet(), <String>{'error'});
  final inner = map['error']! as Map<String, dynamic>;
  expect(inner.keys.toSet(), <String>{'code', 'message'});
}

/// A running server bound to 127.0.0.1 on an ephemeral port, plus fixtures.
class PcCoreHarness {
  PcCoreHarness._({
    required this.server,
    required this.logs,
    required this.client,
    required this.tempDir,
    required this.clock,
    required this.files,
    required this.config,
  });

  final PcCoreServer server;
  final List<String> logs;
  final HttpClient client;
  final Directory tempDir;
  final FakeClock clock;
  final Map<String, List<int>> files;
  final ServiceConfig config;

  int get port => server.port;

  Uri uri(String path, [Map<String, String>? query]) => Uri(
    scheme: 'http',
    host: '127.0.0.1',
    port: port,
    path: path,
    queryParameters: (query == null || query.isEmpty) ? null : query,
  );

  Uri streamUri(String trackId) => Uri(
    scheme: 'http',
    host: '127.0.0.1',
    port: port,
    pathSegments: <String>['api', 'stream', trackId],
  );

  Map<String, String> bearer(String token) => <String, String>{
    'authorization': 'Bearer $token',
  };

  Future<HttpResult> fetch(
    String method,
    Uri url, {
    Map<String, String> headers = const <String, String>{},
    String? body,
  }) async {
    final request = await client.openUrl(method, url);
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    headers.forEach((name, value) => request.headers.set(name, value));
    if (body != null) {
      final encoded = utf8.encode(body);
      if (!headers.keys.any((name) => name.toLowerCase() == 'content-type')) {
        request.headers.set(
          HttpHeaders.contentTypeHeader,
          'application/json; charset=utf-8',
        );
      }
      request.contentLength = encoded.length;
      request.add(encoded);
    } else if (method != 'GET' && method != 'HEAD') {
      request.contentLength = 0;
    }
    final response = await request.close();
    final responseBody = await response.fold<List<int>>(<int>[], (
      buffer,
      chunk,
    ) {
      buffer.addAll(chunk);
      return buffer;
    });
    final responseHeaders = <String, List<String>>{};
    response.headers.forEach((name, values) {
      responseHeaders[name.toLowerCase()] = List<String>.of(values);
    });
    return HttpResult(
      statusCode: response.statusCode,
      headers: responseHeaders,
      bodyBytes: responseBody,
    );
  }

  Future<HttpResult> pair({
    String pin = testPin,
    String deviceName = testDeviceName,
  }) {
    return fetch(
      'POST',
      uri(ApiPaths.pair),
      body: jsonEncode(<String, String>{'pin': pin, 'deviceName': deviceName}),
    );
  }

  Future<String> pairAndGetToken() async {
    final response = await pair();
    expect(response.statusCode, 201, reason: response.body);
    return PairResponse.fromJson(response.json).token;
  }
}

/// Starts a fixture server on 127.0.0.1 with an ephemeral port.
///
/// Every test gets a fresh temp directory and fresh pairing state. Files with
/// a slash in their key are written into nested directories; directory scans
/// only admit top-level audio files.
Future<PcCoreHarness> startHarness({
  Map<String, List<int>>? files,
  int port = 0,
  String pin = testPin,
  int pinTtlSeconds = defaultPinTtlSeconds,
  int maxPinAttempts = defaultMaxPinAttempts,
  int lockSeconds = defaultLockSeconds,
  bool singleFileMode = false,
}) async {
  final effectiveFiles =
      files ??
      <String, List<int>>{
        'alpha.mp3': syntheticBytes(257, seed: 1),
        'beta.flac': syntheticBytes(64, seed: 2),
      };
  final tempDir = Directory.systemTemp.createTempSync('pc_core_http_test_');
  for (final entry in effectiveFiles.entries) {
    final file = File(
      '${tempDir.path}${Platform.pathSeparator}'
      '${entry.key.replaceAll('/', Platform.pathSeparator)}',
    );
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(entry.value, flush: true);
  }

  if (singleFileMode && effectiveFiles.length != 1) {
    throw ArgumentError('singleFileMode requires exactly one file.');
  }
  final mediaPath = singleFileMode
      ? File(
          '${tempDir.path}${Platform.pathSeparator}'
          '${effectiveFiles.keys.single}',
        ).path
      : tempDir.path;

  final clock = FakeClock(DateTime.utc(2026, 12, 25, 12));
  final logs = <String>[];
  final config = ServiceConfig(
    host: '127.0.0.1',
    port: port,
    mediaPath: mediaPath,
    pin: pin,
    pinTtlSeconds: pinTtlSeconds,
    maxPinAttempts: maxPinAttempts,
    lockSeconds: lockSeconds,
  );
  final server = PcCoreServer(
    config: config,
    logSink: logs.add,
    now: () => clock.now,
  );
  try {
    await server.start();
  } catch (_) {
    tempDir.deleteSync(recursive: true);
    rethrow;
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  final harness = PcCoreHarness._(
    server: server,
    logs: logs,
    client: client,
    tempDir: tempDir,
    clock: clock,
    files: effectiveFiles,
    config: config,
  );
  addTearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    try {
      tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Best-effort cleanup of the temporary fixture.
    }
  });
  return harness;
}
