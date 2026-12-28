import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Handler invoked after the fake server recorded the request.
typedef FakeHandler = FutureOr<void> Function(HttpRequest request);

/// Immutable record of one request received by [FakePcServer].
class RecordedRequest {
  RecordedRequest({
    required this.method,
    required this.path,
    required this.segments,
    required this.query,
    required this.headers,
    required this.bodyBytes,
    required this.remotePort,
  });

  final String method;

  /// Encoded request path, for example `/api/library/tracks/a%20b`.
  final String path;

  /// Decoded path segments.
  final List<String> segments;

  /// Decoded query parameters.
  final Map<String, String> query;

  /// Request headers; names are lower-case and multiple values joined by
  /// `', '`.
  final Map<String, String> headers;

  final List<int> bodyBytes;

  /// Client-side TCP port; equal values mean connection reuse.
  final int? remotePort;

  String get body => utf8.decode(bodyBytes);

  Object? get jsonBody => jsonDecode(body);

  String? header(String name) => headers[name.toLowerCase()];
}

/// Loopback HTTP server used as a configurable fake PC core service.
///
/// Every request is buffered, recorded in [requests] and then handed to
/// [handler]. With no handler a `404 NOT_FOUND` error envelope is returned.
class FakePcServer {
  HttpServer? _server;

  /// All requests in arrival order.
  final List<RecordedRequest> requests = <RecordedRequest>[];

  /// Handler for the next requests; assign before calling the client.
  FakeHandler? handler;

  int get port => _server!.port;

  Uri get baseUri => Uri.parse('http://127.0.0.1:$port');

  Future<void> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen(_handle);
  }

  Future<void> close() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final bodyBytes = <int>[];
    try {
      await for (final chunk in request) {
        bodyBytes.addAll(chunk);
      }
    } catch (_) {
      // Client went away while sending the request.
    }
    final headers = <String, String>{};
    request.headers.forEach((name, values) {
      headers[name.toLowerCase()] = values.join(', ');
    });
    final recorded = RecordedRequest(
      method: request.method,
      path: request.uri.path,
      segments: List<String>.unmodifiable(request.uri.pathSegments),
      query: Map<String, String>.unmodifiable(request.uri.queryParameters),
      headers: Map<String, String>.unmodifiable(headers),
      bodyBytes: List<int>.unmodifiable(bodyBytes),
      remotePort: request.connectionInfo?.remotePort,
    );
    requests.add(recorded);
    try {
      final current = handler;
      if (current == null) {
        await sendError(request, 404, 'NOT_FOUND', 'Not found.');
      } else {
        await current(request);
      }
    } catch (_) {
      // The client may have aborted the connection after a timeout/close.
      try {
        await request.response.close();
      } catch (_) {
        // Ignore a response that can no longer be written.
      }
    }
  }
}

/// Sends [body] as JSON with an application/json content type.
Future<void> sendJson(
  HttpRequest request,
  Object? body, {
  int status = 200,
  Map<String, String> headers = const <String, String>{},
}) async {
  final response = request.response;
  response.statusCode = status;
  final bytes = utf8.encode(jsonEncode(body));
  response.headers.contentType = ContentType.json;
  response.headers.contentLength = bytes.length;
  headers.forEach(response.headers.set);
  response.add(bytes);
  await response.close();
}

/// Sends the standard error envelope, optionally with a `current` snapshot.
Future<void> sendError(
  HttpRequest request,
  int status,
  String code,
  String message, {
  Object? current,
}) {
  return sendJson(request, <String, Object?>{
    'error': <String, Object?>{'code': code, 'message': message},
    'current': ?current,
  }, status: status);
}

/// Sends [text] with the given content type.
Future<void> sendText(
  HttpRequest request,
  String text, {
  int status = 200,
  String contentType = 'text/plain; charset=utf-8',
}) async {
  final response = request.response;
  response.statusCode = status;
  response.headers.set(HttpHeaders.contentTypeHeader, contentType);
  final bytes = utf8.encode(text);
  response.headers.contentLength = bytes.length;
  response.add(bytes);
  await response.close();
}
