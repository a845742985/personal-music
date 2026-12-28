import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import '../support/harness.dart';
import '../support/sqlite_test_setup.dart';
import 'tag_write_test_utils.dart';

/// Real PcCoreServer + HttpClient fixture backed by a real temporary library
/// (in-memory SQLite), the WB-A TagWriteService and the real-file fake
/// TagWritePlatform from tag_write_test_utils.dart. No real audio or user
/// library is touched.
class TagWriteHttpHarness {
  TagWriteHttpHarness._({
    required this.env,
    required this.server,
    required this.client,
    required this.logs,
  });

  final TagWriteTestEnv env;
  final PcCoreServer server;
  final HttpClient client;
  final List<String> logs;

  /// Bearer token paired against [server] with the test PIN.
  String token = '';

  int get port => server.port;
  String get trackId => env.trackId;

  Uri uri(String path) =>
      Uri(scheme: 'http', host: '127.0.0.1', port: port, path: path);

  Map<String, String> bearer([String? value]) => <String, String>{
    'authorization': 'Bearer ${value ?? token}',
  };

  Future<HttpResult> fetch(
    String method,
    Uri url, {
    Map<String, String> headers = const <String, String>{},
    String? body,
    List<int>? rawBody,
    bool chunked = false,
  }) async {
    final request = await client.openUrl(method, url);
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    headers.forEach((name, value) => request.headers.set(name, value));
    if (rawBody != null) {
      if (!chunked) request.contentLength = rawBody.length;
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

  Future<HttpResult> pair({String pin = testPin}) => fetch(
    'POST',
    uri(ApiPaths.pair),
    body: jsonEncode(<String, String>{
      'pin': pin,
      'deviceName': testDeviceName,
    }),
  );

  Future<String> pairAndGetToken() async {
    final response = await pair();
    expect(response.statusCode, 201, reason: response.body);
    return PairResponse.fromJson(response.json).token;
  }

  Future<HttpResult> info() => fetch('GET', uri(ApiPaths.info));

  Future<HttpResult> getEdit({
    String? trackId,
    Map<String, String> headers = const <String, String>{},
    bool auth = true,
  }) => fetch(
    'GET',
    uri(ApiPaths.trackEdit(trackId ?? this.trackId)),
    headers: <String, String>{if (auth) ...bearer(), ...headers},
  );

  /// Sends a PATCH. [body] may be a JSON-encodable object or a raw string.
  /// Missing If-Match / Idempotency-Key are omitted when null.
  Future<HttpResult> patch(
    Object? body, {
    String? trackId,
    String? ifMatch,
    String? idempotencyKey,
    Map<String, String> headers = const <String, String>{},
    bool auth = true,
  }) {
    final encoded = body == null
        ? null
        : body is String
        ? body
        : jsonEncode(body);
    return fetch(
      'PATCH',
      uri(ApiPaths.trackEdit(trackId ?? this.trackId)),
      headers: <String, String>{
        if (auth) ...bearer(),
        'if-match': ?ifMatch,
        'idempotency-key': ?idempotencyKey,
        ...headers,
      },
      body: encoded,
    );
  }

  /// Sends a PATCH with the current metadata version as If-Match unless
  /// [ifMatch] is given (pass an explicit quoted string).
  Future<HttpResult> patchFields(
    Map<String, String?> fields, {
    String? ifMatch,
    String? idempotencyKey,
    Map<String, Object?>? cover,
    String? trackId,
  }) async {
    final version = ifMatch ?? '"${await env.version()}"';
    return patch(
      <String, Object?>{'fields': fields, 'cover': ?cover},
      trackId: trackId,
      ifMatch: version,
      idempotencyKey: idempotencyKey ?? env.nextRequestId(),
    );
  }

  Future<HttpResult> stage(
    List<int> bytes, {
    String? contentType = 'image/jpeg',
    bool auth = true,
    String? tokenOverride,
    Map<String, String> headers = const <String, String>{},
  }) => fetch(
    'POST',
    uri(ApiPaths.coverStage),
    headers: <String, String>{
      if (auth) ...bearer(tokenOverride),
      'content-type': ?contentType,
      ...headers,
    },
    rawBody: bytes,
  );

  Future<HttpResult> stageJpeg({
    int seed = 3,
    int width = 16,
    int height = 16,
  }) => stage(makeTestJpeg(width: width, height: height, seed: seed));

  TagEditSnapshot decodeSnapshot(HttpResult result) =>
      TagEditSnapshot.fromJson(result.json);

  CoverStageResponse decodeStage(HttpResult result) =>
      CoverStageResponse.fromJson(result.json);
}

Future<TagWriteHttpHarness> createTagWriteHttpHarness({
  bool injectTagWriteService = true,
  InternetAddress? remoteAddress,
  bool withCover = true,
  Future<void> Function(TagWriteTestEnv env)? beforeStart,
}) async {
  configureSqliteForTests();
  final env = await TagWriteTestEnv.create(withCover: withCover);
  if (beforeStart != null) await beforeStart(env);
  final mediaDir = Directory(p.join(env.fixture.tempDir.path, 'http_media'))
    ..createSync(recursive: true);
  await File(
    p.join(mediaDir.path, 'alpha.mp3'),
  ).writeAsBytes(<int>[1, 2, 3, 4, 5, 6, 7, 8], flush: true);
  final logs = <String>[];
  final config = ServiceConfig(
    host: '127.0.0.1',
    port: 0,
    mediaPath: mediaDir.path,
    pin: testPin,
  );
  final server = PcCoreServer(
    config: config,
    logSink: logs.add,
    now: () => env.clock.now,
    tagWriteService: injectTagWriteService ? env.service : null,
    uploadRemoteAddressResolver: remoteAddress == null
        ? null
        : (request) => remoteAddress,
  );
  try {
    await server.start();
  } catch (_) {
    await env.fixture.store.close();
    env.fixture.tempDir.deleteSync(recursive: true);
    rethrow;
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  final harness = TagWriteHttpHarness._(
    env: env,
    server: server,
    client: client,
    logs: logs,
  );
  addTearDown(() async {
    client.close(force: true);
    await server.close(force: true);
  });
  harness.token = await harness.pairAndGetToken();
  return harness;
}
