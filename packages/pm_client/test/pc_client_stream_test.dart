import 'dart:async';
import 'dart:io';

import 'package:pm_client/pm_client.dart';
import 'package:test/test.dart';

import 'support/fake_pc_server.dart';
import 'support/fixtures.dart';

Future<List<int>> _readAll(Stream<List<int>> stream) async {
  final chunks = await stream.toList();
  return <int>[for (final chunk in chunks) ...chunk];
}

void main() {
  late FakePcServer server;
  final List<PcClient> clients = <PcClient>[];

  PcClient newClient({
    String? token,
    Duration timeout = const Duration(seconds: 15),
  }) {
    final client = PcClient(
      baseUri: server.baseUri,
      token: token,
      timeout: timeout,
    );
    clients.add(client);
    return client;
  }

  setUp(() async {
    server = FakePcServer();
    await server.start();
  });

  tearDown(() async {
    for (final client in clients) {
      client.close();
    }
    clients.clear();
    await server.close();
  });

  group('openStream', () {
    test('GET 200 returns headers and a live body stream', () async {
      server.handler = (request) async {
        final response = request.response;
        response.statusCode = 200;
        response.headers.set(HttpHeaders.contentTypeHeader, 'audio/mpeg');
        response.headers.set(HttpHeaders.etagHeader, '"stream-etag-1"');
        response.headers.contentLength = 5;
        response.add(<int>[1, 2, 3, 4, 5]);
        await response.close();
      };
      final client = newClient(token: testToken);
      final stream = await client.openStream('a b/c?#周');
      expect(stream.statusCode, 200);
      expect(stream.contentLength, 5);
      expect(stream.contentType, 'audio/mpeg');
      expect(stream.etag, '"stream-etag-1"');
      expect(stream.contentRange, isNull);
      expect(await _readAll(stream.body), <int>[1, 2, 3, 4, 5]);
      final recorded = server.requests.single;
      expect(recorded.method, 'GET');
      expect(recorded.path, '/api/stream/a%20b%2Fc%3F%23%E5%91%A8');
      expect(recorded.segments.last, 'a b/c?#周');
      expect(recorded.header('authorization'), 'Bearer $testToken');
      expect(recorded.header('accept'), '*/*');
      expect(recorded.header('accept-encoding'), 'identity');
      expect(recorded.header('range'), isNull);
      expect(recorded.header('content-type'), isNull);
    });

    test('sends a closed Range header and returns 206 metadata', () async {
      server.handler = (request) async {
        final response = request.response;
        response.statusCode = 206;
        response.headers.set(HttpHeaders.contentTypeHeader, 'audio/flac');
        response.headers.set(HttpHeaders.etagHeader, '"stream-etag-2"');
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes 2-5/10');
        response.headers.contentLength = 4;
        response.add(<int>[3, 4, 5, 6]);
        await response.close();
      };
      final client = newClient();
      final stream = await client.openStream(
        'trk-1',
        rangeStart: 2,
        rangeEnd: 5,
      );
      expect(stream.statusCode, 206);
      expect(stream.contentRange, 'bytes 2-5/10');
      expect(stream.contentLength, 4);
      expect(stream.contentType, 'audio/flac');
      expect(stream.etag, '"stream-etag-2"');
      expect(await _readAll(stream.body), <int>[3, 4, 5, 6]);
      expect(server.requests.single.header('range'), 'bytes=2-5');
    });

    test('supports open-ended and single-byte ranges', () async {
      server.handler = (request) async {
        final response = request.response;
        response.statusCode = 206;
        response.headers.set(HttpHeaders.contentTypeHeader, 'audio/wav');
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes 7-9/10');
        response.headers.contentLength = 3;
        response.add(<int>[8, 9, 10]);
        await response.close();
      };
      final client = newClient();
      final openEnded = await client.openStream('trk-1', rangeStart: 7);
      expect(await _readAll(openEnded.body), <int>[8, 9, 10]);
      expect(server.requests.last.header('range'), 'bytes=7-');
      final single = await client.openStream(
        'trk-1',
        rangeStart: 0,
        rangeEnd: 0,
      );
      expect(await _readAll(single.body), <int>[8, 9, 10]);
      expect(server.requests.last.header('range'), 'bytes=0-0');
    });

    test('validates range bounds before making a request', () async {
      server.handler = (request) =>
          sendError(request, 500, 'INTERNAL_ERROR', 'x');
      final client = newClient();
      await expectLater(
        client.openStream('trk-1', rangeEnd: 10),
        throwsArgumentError,
      );
      await expectLater(
        client.openStream('trk-1', rangeStart: -1),
        throwsArgumentError,
      );
      await expectLater(
        client.openStream('trk-1', rangeStart: 0, rangeEnd: -1),
        throwsArgumentError,
      );
      await expectLater(
        client.openStream('trk-1', rangeStart: 10, rangeEnd: 5),
        throwsArgumentError,
      );
      expect(server.requests, isEmpty);
    });

    test(
      'HEAD returns headers with an empty body and releases the connection',
      () async {
        server.handler = (request) async {
          if (request.uri.path == '/api/info') {
            await sendJson(request, serverInfoJson());
            return;
          }
          final response = request.response;
          expect(request.method, 'HEAD');
          response.statusCode = 200;
          response.headers.set(HttpHeaders.contentTypeHeader, 'audio/mpeg');
          response.headers.set(HttpHeaders.contentLengthHeader, '1234');
          response.headers.set(HttpHeaders.etagHeader, '"head-etag"');
          await response.close();
        };
        final client = newClient();
        final stream = await client.openStream('trk-1', head: true);
        expect(stream.statusCode, 200);
        expect(stream.contentLength, 1234);
        expect(stream.contentType, 'audio/mpeg');
        expect(stream.etag, '"head-etag"');
        expect(stream.contentRange, isNull);
        expect(await _readAll(stream.body), isEmpty);
        final headRequest = server.requests.single;
        expect(headRequest.method, 'HEAD');
        expect(headRequest.path, '/api/stream/trk-1');
        expect(headRequest.header('range'), isNull);
        // The HEAD response was consumed, so the connection is reusable.
        await client.fetchInfo();
        expect(server.requests, hasLength(2));
        expect(server.requests[1].remotePort, headRequest.remotePort);
      },
    );

    test(
      'reads and cleans up a 404 TRACK_NOT_FOUND error before throwing',
      () async {
        server.handler = (request) async {
          if (request.uri.path == '/api/info') {
            await sendJson(request, serverInfoJson());
            return;
          }
          await sendError(request, 404, 'TRACK_NOT_FOUND', 'Track not found.');
        };
        final client = newClient(token: testToken);
        try {
          await client.openStream('missing');
          fail('expected PcClientException');
        } on PcClientException catch (error) {
          expect(error.statusCode, 404);
          expect(error.code, 'TRACK_NOT_FOUND');
          expect(error.message, 'Track not found.');
          expect(error.currentPlaylist, isNull);
        }
        // The error body was fully drained, so the connection is reused.
        await client.fetchInfo();
        expect(server.requests, hasLength(2));
        expect(server.requests[1].remotePort, server.requests[0].remotePort);
      },
    );

    test('reads and cleans up a 416 RANGE_NOT_SATISFIABLE error', () async {
      server.handler = (request) async {
        if (request.uri.path == '/api/info') {
          await sendJson(request, serverInfoJson());
          return;
        }
        await sendJson(
          request,
          <String, Object?>{
            'error': <String, Object?>{
              'code': 'RANGE_NOT_SATISFIABLE',
              'message': 'The requested range is not satisfiable.',
            },
          },
          status: 416,
          headers: <String, String>{
            'content-range': 'bytes */10',
            'accept-ranges': 'bytes',
          },
        );
      };
      final client = newClient();
      try {
        await client.openStream('trk-1', rangeStart: 50);
        fail('expected PcClientException');
      } on PcClientException catch (error) {
        expect(error.statusCode, 416);
        expect(error.code, 'RANGE_NOT_SATISFIABLE');
      }
      await client.fetchInfo();
      expect(server.requests, hasLength(2));
      expect(server.requests[1].remotePort, server.requests[0].remotePort);
    });

    test(
      'cleans up malformed non-JSON error responses before throwing',
      () async {
        server.handler = (request) async {
          if (request.uri.path == '/api/info') {
            await sendJson(request, serverInfoJson());
            return;
          }
          await sendText(
            request,
            '<html>proxy error</html>',
            status: 500,
            contentType: 'text/html',
          );
        };
        final client = newClient();
        final error = await _capture(client.openStream('trk-1'));
        expect(error.statusCode, 500);
        expect(error.code, PcClientErrorCodes.invalidResponse);
        expect(
          error.message,
          'The server returned a malformed error response.',
        );
        expect(error.toString(), isNot(contains('proxy error')));
        await client.fetchInfo();
        expect(server.requests, hasLength(2));
        expect(server.requests[1].remotePort, server.requests[0].remotePort);
      },
    );

    test('does not buffer the response body before returning', () async {
      final gate = Completer<void>();
      server.handler = (request) async {
        final response = request.response;
        response.bufferOutput = false;
        response.statusCode = 200;
        response.headers.set(HttpHeaders.contentTypeHeader, 'audio/ogg');
        response.headers.set(HttpHeaders.etagHeader, '"live"');
        response.add(<int>[1, 2, 3]);
        await response.flush();
        await gate.future;
        response.add(<int>[4, 5]);
        await response.close();
      };
      final client = newClient();
      try {
        final stream = await client
            .openStream('trk-1')
            .timeout(const Duration(seconds: 5));
        expect(stream.statusCode, 200);
        expect(stream.contentLength, isNull);
        final bytes = <int>[];
        final gotFirst = Completer<void>();
        final done = Completer<void>();
        void completeDone() {
          if (!done.isCompleted) done.complete();
        }

        stream.body.listen(
          (chunk) {
            bytes.addAll(chunk);
            if (bytes.length >= 3 && !gotFirst.isCompleted) {
              gotFirst.complete();
            }
          },
          onDone: completeDone,
          onError: (Object error, StackTrace stackTrace) {
            if (!done.isCompleted) done.completeError(error, stackTrace);
          },
        );
        await gotFirst.future.timeout(const Duration(seconds: 5));
        expect(bytes, <int>[1, 2, 3]);
        expect(gate.isCompleted, isFalse);
        expect(done.isCompleted, isFalse);
        gate.complete();
        await done.future.timeout(const Duration(seconds: 5));
        expect(bytes, <int>[1, 2, 3, 4, 5]);
      } finally {
        if (!gate.isCompleted) gate.complete();
      }
    });

    test(
      'does not apply the request timeout while consuming the body',
      () async {
        final gate = Completer<void>();
        server.handler = (request) async {
          final response = request.response;
          response.bufferOutput = false;
          response.statusCode = 200;
          response.headers.set(HttpHeaders.contentTypeHeader, 'audio/mpeg');
          response.add(<int>[1, 2]);
          await response.flush();
          await gate.future;
          response.add(<int>[3, 4]);
          await response.close();
        };
        final client = newClient(timeout: const Duration(milliseconds: 150));
        try {
          final stream = await client.openStream('trk-1');
          final bytes = <int>[];
          final done = Completer<void>();
          void completeDone() {
            if (!done.isCompleted) done.complete();
          }

          stream.body.listen(
            bytes.addAll,
            onDone: completeDone,
            onError: (Object error, StackTrace stackTrace) {
              if (!done.isCompleted) done.completeError(error, stackTrace);
            },
          );
          // Longer than the request timeout while the server holds the body.
          await Future<void>.delayed(const Duration(milliseconds: 300));
          expect(bytes, <int>[1, 2]);
          expect(done.isCompleted, isFalse);
          gate.complete();
          await done.future.timeout(const Duration(seconds: 5));
          expect(bytes, <int>[1, 2, 3, 4]);
        } finally {
          if (!gate.isCompleted) gate.complete();
        }
      },
    );

    test('times out when response headers do not arrive', () async {
      final gate = Completer<void>();
      server.handler = (request) async {
        await gate.future;
        final response = request.response;
        response.statusCode = 200;
        response.add(<int>[1]);
        await response.close();
      };
      final client = newClient(timeout: const Duration(milliseconds: 100));
      try {
        final error = await _capture(client.openStream('trk-1'));
        expect(error.statusCode, isNull);
        expect(error.code, PcClientErrorCodes.networkError);
        expect(error.message, 'The request timed out.');
      } finally {
        gate.complete();
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    test('maps a body interrupted mid-stream to NETWORK_ERROR', () async {
      server.handler = (request) async {
        final response = request.response;
        response.statusCode = 200;
        response.headers.set(HttpHeaders.contentTypeHeader, 'audio/mpeg');
        response.headers.contentLength = 10;
        response.add(<int>[1, 2, 3]);
        await response.flush();
        try {
          await response.close();
        } catch (_) {
          // The fake server refuses to close a response shorter than its
          // declared Content-Length; the client sees a truncated stream.
        }
      };
      final client = newClient();
      final stream = await client.openStream('trk-1');
      expect(stream.statusCode, 200);
      expect(stream.contentLength, 10);
      final error = await _capture(_readAll(stream.body));
      expect(error.code, PcClientErrorCodes.networkError);
      expect(error.statusCode, isNull);
      expect(error.message, 'The response stream was interrupted.');
    });
  });
}

/// Captures the [PcClientException] thrown by [future].
Future<PcClientException> _capture(Future<Object?> future) async {
  try {
    await future;
  } on PcClientException catch (error) {
    return error;
  }
  fail('expected PcClientException');
}
