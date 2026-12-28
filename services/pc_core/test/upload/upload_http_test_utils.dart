import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import '../library/library_test_utils.dart';
import '../support/harness.dart';
import '../support/sqlite_test_setup.dart';
import 'upload_service_test_utils.dart';
import 'upload_test_utils.dart';

class UploadHttpHarness {
  UploadHttpHarness._({
    required this.tempDir,
    required this.rootDir,
    required this.mediaDir,
    required this.store,
    required this.platform,
    required this.service,
    required this.clock,
    required this.server,
    required this.client,
    required this.logs,
    required this.probe,
  });

  final Directory tempDir;
  final Directory rootDir;
  final Directory mediaDir;
  final LibraryStore store;
  final RealFsUploadPlatform platform;
  final UploadService service;
  final FakeClock clock;
  final PcCoreServer server;
  final HttpClient client;
  final List<String> logs;
  final RecordingWriteProbe probe;

  int get port => server.port;

  Uri uri(String path, [Map<String, String>? query]) => Uri(
    scheme: 'http',
    host: '127.0.0.1',
    port: port,
    path: path,
    queryParameters: (query == null || query.isEmpty) ? null : query,
  );

  Map<String, String> bearer(String token) => <String, String>{
    'authorization': 'Bearer $token',
  };

  Future<HttpResult> fetch(
    String method,
    Uri url, {
    Map<String, String> headers = const <String, String>{},
    String? body,
    List<int>? rawBody,
    int? rawContentLength,
    bool chunked = false,
  }) async {
    final request = await client.openUrl(method, url);
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    headers.forEach((name, value) => request.headers.set(name, value));
    if (rawBody != null) {
      if (!headers.keys.any((name) => name.toLowerCase() == 'content-type')) {
        request.headers.set(
          HttpHeaders.contentTypeHeader,
          'application/octet-stream',
        );
      }
      if (!chunked) {
        request.contentLength = rawContentLength ?? rawBody.length;
      }
      request.add(rawBody);
    } else if (body != null) {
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

  Future<String> pairAndGetToken() async {
    final response = await fetch(
      'POST',
      uri(ApiPaths.pair),
      body: jsonEncode(<String, String>{
        'pin': testPin,
        'deviceName': testDeviceName,
      }),
    );
    expect(response.statusCode, 201, reason: response.body);
    return PairResponse.fromJson(response.json).token;
  }

  Future<HttpResult> init(
    String token,
    String requestId,
    String fileName,
    List<int> bytes, {
    String? sha256Hex,
    int? size,
  }) {
    return fetch(
      'POST',
      uri(ApiPaths.uploadInit),
      headers: bearer(token),
      body: jsonEncode(<String, Object?>{
        'requestId': requestId,
        'fileName': fileName,
        'size': size ?? bytes.length,
        'sha256': sha256Hex ?? uploadSha256(bytes),
      }),
    );
  }

  Future<HttpResult> chunk(
    String token,
    String taskId,
    int offset,
    List<int> bytes, {
    bool chunked = false,
  }) {
    return fetch(
      'PUT',
      uri(ApiPaths.uploadChunk(taskId), <String, String>{'offset': '$offset'}),
      headers: bearer(token),
      rawBody: bytes,
      chunked: chunked,
    );
  }

  Future<HttpResult> status(String token, String taskId) =>
      fetch('GET', uri(ApiPaths.uploadStatus(taskId)), headers: bearer(token));

  Future<HttpResult> complete(String token, String taskId, {String? body}) =>
      fetch(
        'POST',
        uri(ApiPaths.uploadComplete(taskId)),
        headers: bearer(token),
        body: body,
      );

  Future<HttpResult> abort(String token, String taskId) =>
      fetch('POST', uri(ApiPaths.uploadAbort(taskId)), headers: bearer(token));

  Future<void> dispose() async {
    client.close(force: true);
    await server.close(force: true);
    await store.close();
    try {
      await tempDir.delete(recursive: true);
    } on FileSystemException {
      // Best-effort cleanup.
    }
  }
}

Future<UploadHttpHarness> createUploadHttpHarness({
  InternetAddress? remoteAddress,
  UploadServiceHooks? hooks,
  AudioMetadataReader? metadataReader,
  Future<void> Function(
    LibraryStore store,
    UploadService service,
    RealFsUploadPlatform platform,
  )?
  beforeStart,
}) async {
  configureSqliteForTests();
  final tempDir = await createSafeTestTempDirectory('pc_core_upload_http_');
  final rootDir = Directory(p.join(tempDir.path, 'music'))
    ..createSync(recursive: true);
  final mediaDir = Directory(p.join(tempDir.path, 'media'))
    ..createSync(recursive: true);
  await File(
    p.join(mediaDir.path, 'alpha.mp3'),
  ).writeAsBytes(uploadBytes(32, seed: 42), flush: true);
  final coverDir = Directory(p.join(tempDir.path, 'covers'));
  final platform = RealFsUploadPlatform();
  final probe = RecordingWriteProbe();
  final environment = testUploadEnvironment(userProfile: tempDir.path);
  final store = await LibraryStore.openInMemory(
    coverCacheDir: coverDir.path,
    uploadPlatform: platform,
    uploadWriteProbe: probe.call,
    uploadEnvironment: environment,
  );
  await store.addRoot(rootDir.path);
  final clock = FakeClock(DateTime.utc(2026, 12, 28, 10));
  final logs = <String>[];
  final service = UploadService(
    store: store,
    platform: platform,
    metadataReader: metadataReader ?? defaultUploadMetadataReader,
    writeProbe: probe.call,
    clock: () => clock.now,
    hooks: hooks ?? const UploadServiceHooks(),
    logSink: logs.add,
  );
  if (beforeStart != null) {
    await beforeStart(store, service, platform);
  }
  final config = ServiceConfig(
    host: '127.0.0.1',
    port: 0,
    mediaPath: mediaDir.path,
    pin: testPin,
  );
  final server = PcCoreServer(
    config: config,
    logSink: logs.add,
    now: () => clock.now,
    uploadService: service,
    uploadRemoteAddressResolver: remoteAddress == null
        ? null
        : (request) => remoteAddress,
  );
  try {
    await server.start();
  } catch (_) {
    await store.close();
    tempDir.deleteSync(recursive: true);
    rethrow;
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  final harness = UploadHttpHarness._(
    tempDir: tempDir,
    rootDir: rootDir,
    mediaDir: mediaDir,
    store: store,
    platform: platform,
    service: service,
    clock: clock,
    server: server,
    client: client,
    logs: logs,
    probe: probe,
  );
  addTearDown(harness.dispose);
  return harness;
}
