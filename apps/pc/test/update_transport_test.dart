import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:personal_music_pc/update/http_update_transport.dart';
import 'package:pm_update/pm_update.dart';

const String _userAgent = 'personal-music/9.9.9 (Windows x64)';
const String _apiPath = '/repos/a845742985/personal-music/releases/latest';

Future<HttpServer> _startServer(
  Future<void> Function(HttpRequest request) handler,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    try {
      await handler(request);
    } catch (_) {
      // The client may close the connection on timeout; ignore server noise.
    }
  });
  addTearDown(() => server.close(force: true));
  return server;
}

Uri _endpoint(HttpServer server) =>
    Uri.parse('http://127.0.0.1:${server.port}$_apiPath');

void main() {
  test('returns 3xx as-is and never follows Location', () async {
    var redirectedRequests = 0;
    String? location;
    final server = await _startServer((request) async {
      if (request.uri.path == '/redirected') {
        redirectedRequests++;
        request.response.statusCode = HttpStatus.ok;
        await request.response.close();
        return;
      }
      location = '/redirected';
      request.response.statusCode = HttpStatus.found;
      request.response.headers.set(HttpHeaders.locationHeader, location!);
      request.response.write('moved');
      await request.response.close();
    });
    final transport = HttpUpdateTransport.forLocalTest(
      userAgent: _userAgent,
      endpoint: _endpoint(server),
    );
    final response = await transport.fetch(
      UpdatePolicy.apiUrl,
      timeout: const Duration(seconds: 2),
    );
    expect(response.statusCode, HttpStatus.found);
    expect(response.body, 'moved');
    expect(response.headers['location'], '/redirected');
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(redirectedRequests, 0, reason: 'must not follow the redirect');
  });

  test('sends GET with User-Agent/Accept and no credentials', () async {
    String? method;
    String? path;
    final headers = <String, String>{};
    final server = await _startServer((request) async {
      method = request.method;
      path = request.uri.path;
      request.headers.forEach((name, values) {
        headers[name.toLowerCase()] = values.join(',');
      });
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.set('retry-after', '120');
      request.response.headers.set('x-ratelimit-reset', '1790000000');
      request.response.add(utf8.encode('{"message":"中文说明"}'));
      await request.response.close();
    });
    final transport = HttpUpdateTransport.forLocalTest(
      userAgent: _userAgent,
      endpoint: _endpoint(server),
    );
    final response = await transport.fetch(
      UpdatePolicy.apiUrl,
      timeout: const Duration(seconds: 2),
    );
    expect(method, 'GET');
    expect(path, _apiPath);
    expect(headers['user-agent'], _userAgent);
    expect(headers['accept'], 'application/vnd.github+json');
    expect(headers.containsKey('authorization'), isFalse);
    expect(headers.containsKey('cookie'), isFalse);
    expect(response.statusCode, 200);
    expect(response.body, '{"message":"中文说明"}');
    expect(response.headers['retry-after'], '120');
    expect(response.headers['x-ratelimit-reset'], '1790000000');
  });

  test(
    'rejects any URL other than the fixed API URL without connecting',
    () async {
      var requests = 0;
      final server = await _startServer((request) async {
        requests++;
        request.response.statusCode = HttpStatus.ok;
        await request.response.close();
      });
      final local = HttpUpdateTransport.forLocalTest(
        userAgent: _userAgent,
        endpoint: _endpoint(server),
      );
      await expectLater(
        local.fetch(
          'http://127.0.0.1:${server.port}$_apiPath',
          timeout: const Duration(seconds: 1),
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        local.fetch(
          'https://example.com$_apiPath',
          timeout: const Duration(seconds: 1),
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        local.fetch(
          'https://api.github.com/other',
          timeout: const Duration(seconds: 1),
        ),
        throwsA(isA<StateError>()),
      );
      final production = HttpUpdateTransport(userAgent: _userAgent);
      await expectLater(
        production.fetch(
          'http://api.github.com$_apiPath',
          timeout: const Duration(seconds: 1),
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        production.fetch(
          'https://api.github.com/repos/other/repo/releases/latest',
          timeout: const Duration(seconds: 1),
        ),
        throwsA(isA<StateError>()),
      );
      expect(requests, 0);
    },
  );

  test('honors the timeout while waiting for response headers', () async {
    final hold = Completer<void>();
    final server = await _startServer((request) async {
      await hold.future;
      try {
        request.response.statusCode = HttpStatus.ok;
        await request.response.close();
      } catch (_) {}
    });
    addTearDown(() async {
      if (!hold.isCompleted) hold.complete();
    });
    final transport = HttpUpdateTransport.forLocalTest(
      userAgent: _userAgent,
      endpoint: _endpoint(server),
    );
    final stopwatch = Stopwatch()..start();
    await expectLater(
      transport.fetch(
        UpdatePolicy.apiUrl,
        timeout: const Duration(milliseconds: 250),
      ),
      throwsA(isA<TimeoutException>()),
    );
    stopwatch.stop();
    expect(stopwatch.elapsedMilliseconds, greaterThanOrEqualTo(200));
    expect(stopwatch.elapsedMilliseconds, lessThan(3000));
  });

  test('honors the timeout while a response body stalls', () async {
    final hold = Completer<void>();
    final server = await _startServer((request) async {
      request.response.statusCode = HttpStatus.ok;
      request.response.write('{"tag_name":"v9.9.9"');
      await request.response.flush();
      await hold.future;
      try {
        await request.response.close();
      } catch (_) {}
    });
    addTearDown(() async {
      if (!hold.isCompleted) hold.complete();
    });
    final transport = HttpUpdateTransport.forLocalTest(
      userAgent: _userAgent,
      endpoint: _endpoint(server),
    );
    await expectLater(
      transport.fetch(
        UpdatePolicy.apiUrl,
        timeout: const Duration(milliseconds: 250),
      ),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('rejects response bodies larger than the configured cap', () async {
    final server = await _startServer((request) async {
      request.response.statusCode = HttpStatus.ok;
      request.response.add(List<int>.filled(256, 0x61));
      await request.response.close();
    });
    final transport = HttpUpdateTransport.forLocalTest(
      userAgent: _userAgent,
      endpoint: _endpoint(server),
      maxBodyBytes: 64,
    );
    await expectLater(
      transport.fetch(UpdatePolicy.apiUrl, timeout: const Duration(seconds: 2)),
      throwsA(isA<FormatException>()),
    );
  });
}
