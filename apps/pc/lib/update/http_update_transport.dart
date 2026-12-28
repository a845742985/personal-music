import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pm_update/pm_update.dart';

/// Host [UpdateTransport] for the fixed GitHub Releases API.
///
/// Hard requirements from the `pm_update` contract (QA U-01):
/// - request exactly [UpdatePolicy.apiUrl] (fixed HTTPS host and path);
/// - never follow redirects: `followRedirects = false` and any 3xx is
///   returned unchanged so the core fails closed as `unexpectedHttpStatus`;
/// - send a GitHub-friendly User-Agent (app name, version, platform) and
///   `Accept: application/vnd.github+json`; no Authorization/Cookie/credentials;
/// - honor the caller's timeout and always close the underlying HTTP client,
///   including on timeout or body overflow;
/// - cap the response body (1 MiB by default) and decode it as UTF-8 text;
///   nothing here renders remote HTML or follows URLs from the response.
final class HttpUpdateTransport implements UpdateTransport {
  /// Production transport: the target is always [UpdatePolicy.apiUrl].
  HttpUpdateTransport({
    required this.userAgent,
    HttpClient Function()? clientFactory,
    this.maxBodyBytes = defaultMaxBodyBytes,
  }) : _clientFactory = clientFactory ?? HttpClient.new,
       _endpointOverride = null;

  /// Test-only seam that redirects the fixed API request to a loopback
  /// `HttpServer`. [fetch] still accepts only [UpdatePolicy.apiUrl]; the
  /// override merely changes where that one fixed request is sent. Production
  /// code must use the default constructor.
  HttpUpdateTransport.forLocalTest({
    required this.userAgent,
    required Uri endpoint,
    HttpClient Function()? clientFactory,
    this.maxBodyBytes = defaultMaxBodyBytes,
  }) : _clientFactory = clientFactory ?? HttpClient.new,
       _endpointOverride = endpoint;

  /// Hard cap on the response body (1 MiB). The real GitHub `releases/latest`
  /// payload is a few KiB; anything larger is rejected instead of buffered.
  static const int defaultMaxBodyBytes = 1024 * 1024;

  /// Accept header required by the update contract.
  static const String acceptHeader = 'application/vnd.github+json';

  /// User-Agent containing only app name, version and platform.
  final String userAgent;

  /// Maximum number of response-body bytes accepted.
  final int maxBodyBytes;

  final HttpClient Function() _clientFactory;
  final Uri? _endpointOverride;

  @override
  Future<UpdateHttpResponse> fetch(
    String url, {
    required Duration timeout,
  }) async {
    if (url != UpdatePolicy.apiUrl) {
      throw StateError('unexpected update URL');
    }
    final apiUri = Uri.parse(url);
    final target = _endpointOverride ?? apiUri;
    if (_endpointOverride == null) {
      // Defense in depth: the policy constant is the only allowed host/path.
      if (apiUri.scheme != 'https' ||
          apiUri.host != 'api.github.com' ||
          apiUri.hasPort ||
          apiUri.userInfo.isNotEmpty ||
          apiUri.path != '/repos/a845742985/personal-music/releases/latest' ||
          apiUri.hasQuery ||
          apiUri.hasFragment) {
        throw StateError('unexpected update URL');
      }
    } else if (target.scheme != 'http' && target.scheme != 'https') {
      throw StateError('unexpected update endpoint');
    }
    if (_endpointOverride != null && !_isLoopbackHost(target.host)) {
      // The test seam may only point at a loopback server; it can never be
      // used to redirect production checks to an arbitrary host.
      throw StateError('test update endpoint must be loopback');
    }

    final client = _clientFactory();
    client.connectionTimeout = timeout;
    try {
      final request = await client.getUrl(target).timeout(timeout);
      // Hard requirement: never follow HTTP redirects. With this false, a
      // 3xx response is returned as-is (including its Location header) and
      // the core maps it to failed/unexpectedHttpStatus.
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      request.headers.set(HttpHeaders.acceptHeader, acceptHeader);
      // No credentials are ever attached. Remove defensively in case a test
      // or future wrapper injected defaults.
      request.headers.removeAll(HttpHeaders.authorizationHeader);
      request.headers.removeAll(HttpHeaders.cookieHeader);
      final response = await request.close().timeout(timeout);
      final bytes = await _readBody(response).timeout(timeout);
      final headers = <String, String>{};
      response.headers.forEach((name, values) {
        headers[name] = values.join(',');
      });
      return UpdateHttpResponse(
        statusCode: response.statusCode,
        body: utf8.decode(bytes),
        headers: headers,
      );
    } finally {
      // Always release the socket/connection pool, including on timeout,
      // redirects, oversized bodies and transport errors.
      client.close(force: true);
    }
  }

  Future<Uint8List> _readBody(HttpClientResponse response) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
      if (builder.length > maxBodyBytes) {
        throw const FormatException('update response body too large');
      }
    }
    return builder.takeBytes();
  }
}

bool _isLoopbackHost(String host) {
  return host == '127.0.0.1' || host == 'localhost' || host == '::1';
}
