import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pm_contract/pm_contract.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import 'config.dart';
import 'media.dart';
import 'pairing.dart';
import 'range.dart';

/// Shelf-based PC core service for the S0-06 pairing and Range probe.
class PcCoreServer {
  PcCoreServer({
    required this.config,
    void Function(String line)? logSink,
    DateTime Function()? now,
  }) : _logSink = logSink ?? _defaultLogSink,
       _now = now ?? DateTime.now;

  final ServiceConfig config;
  final void Function(String line) _logSink;
  final DateTime Function() _now;

  HttpServer? _httpServer;
  TrackRepository? _tracks;
  late PairingService _pairing;

  static const String _streamTemplate = '/api/stream/<trackId>';
  static const String _unmatchedTemplate = '<unmatched>';
  static const int _maxPairBodyBytes = 4096;

  static void _defaultLogSink(String line) => stdout.writeln(line);

  /// Actual bound TCP port. Throws [StateError] before [start].
  int get port {
    final server = _httpServer;
    if (server == null) throw StateError('Server is not started.');
    return server.port;
  }

  /// Loads the media snapshot and starts listening.
  Future<void> start() async {
    if (_httpServer != null) throw StateError('Server is already started.');
    final tracks = await TrackRepository.load(config.mediaPath);
    _tracks = tracks;
    _pairing = PairingService(
      pin: config.pin,
      pinTtl: config.pinTtl,
      maxPinAttempts: config.maxPinAttempts,
      lockDuration: config.lockDuration,
      now: _now,
    );
    final router = _buildRouter();
    final server = await shelf_io.serve(
      router.call,
      config.host,
      config.port,
      poweredByHeader: null,
    );
    _httpServer = server;
    final host = config.host.contains(':') ? '[${config.host}]' : config.host;
    _log(
      'pc_core listening on http://$host:${server.port} '
      '(tracks: ${tracks.length})',
    );
  }

  /// Stops listening. Safe to call more than once.
  Future<void> close({bool force = false}) async {
    final server = _httpServer;
    _httpServer = null;
    if (server != null) await server.close(force: force);
  }

  Router _buildRouter() {
    return Router(
        notFoundHandler: (Request request) => _logged(
          request,
          _unmatchedTemplate,
          () async =>
              _errorResponse(404, ApiErrorCodes.notFound, 'No such endpoint.'),
        ),
      )
      ..get(
        ApiPaths.info,
        (Request request) => _logged(request, ApiPaths.info, _handleInfo),
      )
      ..post(
        ApiPaths.pair,
        (Request request) =>
            _logged(request, ApiPaths.pair, () => _handlePair(request)),
      )
      ..get(_streamTemplate, (Request request) {
        final trackId = request.params['trackId']!;
        return _logged(
          request,
          _streamTemplate,
          () => _handleStream(request, trackId),
        );
      })
      ..all(
        ApiPaths.info,
        (Request request) => _logged(
          request,
          ApiPaths.info,
          () async => _methodNotAllowed('GET'),
        ),
      )
      ..all(
        ApiPaths.pair,
        (Request request) => _logged(
          request,
          ApiPaths.pair,
          () async => _methodNotAllowed('POST'),
        ),
      )
      ..all(
        _streamTemplate,
        (Request request) => _logged(
          request,
          _streamTemplate,
          () async => _methodNotAllowed('GET'),
        ),
      );
  }

  /// Wraps one route handler so that request logs contain only the method,
  /// route template, status code, and elapsed milliseconds.
  Future<Response> _logged(
    Request request,
    String template,
    Future<Response> Function() handler,
  ) async {
    final stopwatch = Stopwatch()..start();
    Response response;
    try {
      response = await handler();
    } on _RequestFailure catch (failure) {
      response = _errorResponse(
        failure.statusCode,
        failure.code,
        failure.message,
        headers: failure.headers,
      );
    } catch (_) {
      // Never expose or log exception details: messages may contain paths.
      response = _errorResponse(
        500,
        ApiErrorCodes.internalError,
        'An internal error occurred.',
      );
    }
    final method = _safeMethod(request.method);
    _log(
      '$method $template ${response.statusCode} '
      '${stopwatch.elapsedMilliseconds}ms',
    );
    return response;
  }

  void _log(String line) {
    try {
      _logSink(line);
    } catch (_) {
      // Logging must never break request handling.
    }
  }

  Future<Response> _handleInfo() async {
    final tracks = _tracks!;
    final info = ServerInfo(
      service: ApiMetadata.serviceName,
      version: ApiMetadata.serviceVersion,
      apiVersion: ApiMetadata.apiVersion,
      capabilities: const ServerCapabilities(),
      trackCount: tracks.length,
    );
    return _jsonResponse(200, info.toJson());
  }

  Future<Response> _handlePair(Request request) async {
    final PairRequest pairRequest;
    try {
      pairRequest = PairRequest.fromJson(await _readJsonBody(request));
    } on FormatException {
      throw const _RequestFailure(
        400,
        ApiErrorCodes.invalidRequest,
        'Request body must be a JSON object with non-empty pin and '
        'deviceName strings.',
      );
    }

    final result = _pairing.pair(
      pin: pairRequest.pin,
      deviceName: pairRequest.deviceName,
    );
    switch (result.status) {
      case PairStatus.success:
        final token = result.token;
        if (token == null) {
          throw StateError('Successful pairing without a token.');
        }
        return _jsonResponse(201, PairResponse(token: token).toJson());
      case PairStatus.pinInvalid:
        throw const _RequestFailure(
          401,
          ApiErrorCodes.pinInvalid,
          'The PIN is incorrect.',
        );
      case PairStatus.pinExpired:
        throw const _RequestFailure(
          401,
          ApiErrorCodes.pinExpired,
          'The PIN has expired.',
        );
      case PairStatus.pinAlreadyUsed:
        throw const _RequestFailure(
          401,
          ApiErrorCodes.pinAlreadyUsed,
          'The PIN has already been used.',
        );
      case PairStatus.locked:
        final retryAfter = result.retryAfterSeconds ?? 1;
        throw _RequestFailure(
          429,
          ApiErrorCodes.pinLocked,
          'Too many failed PIN attempts. Try again later.',
          headers: <String, String>{'retry-after': '$retryAfter'},
        );
    }
  }

  Future<Object?> _readJsonBody(Request request) async {
    final builder = BytesBuilder(copy: false);
    var tooLarge = false;
    await for (final chunk in request.read()) {
      if (tooLarge) {
        // Drain the rest without buffering it so the 413 response can be
        // written cleanly and the connection stays reusable.
        continue;
      }
      if (builder.length + chunk.length > _maxPairBodyBytes) {
        tooLarge = true;
        builder.clear();
        continue;
      }
      builder.add(chunk);
    }
    if (tooLarge) {
      throw const _RequestFailure(
        413,
        ApiErrorCodes.payloadTooLarge,
        'Request body is too large.',
      );
    }
    final bytes = builder.takeBytes();
    if (bytes.isEmpty) throw const FormatException('Empty request body.');
    return jsonDecode(utf8.decode(bytes));
  }

  Future<Response> _handleStream(Request request, String rawTrackId) async {
    _authenticate(request);
    final track = _tracks!.find(_decodeTrackId(rawTrackId));
    if (track == null) {
      throw const _RequestFailure(
        404,
        ApiErrorCodes.trackNotFound,
        'Track not found.',
      );
    }

    final rangeHeader = request.headers['range'];
    ByteRange? range;
    if (rangeHeader != null) {
      range = parseByteRange(rangeHeader, track.size);
      if (range == null) {
        throw _RequestFailure(
          416,
          ApiErrorCodes.rangeNotSatisfiable,
          'The requested byte range is not satisfiable.',
          headers: <String, String>{
            'content-range': 'bytes */${track.size}',
            'accept-ranges': 'bytes',
          },
        );
      }
    }

    // Open before committing headers. A file deleted or locked after startup
    // becomes a normal JSON error instead of an unhandled async stream error
    // whose message would contain the host filesystem path.
    final RandomAccessFile reader;
    try {
      reader = await File(track.filePath).open(mode: FileMode.read);
    } on FileSystemException {
      throw _trackUnavailable;
    }

    final status = range == null ? 200 : 206;
    final length = range?.length ?? track.size;
    final headers = <String, String>{
      'content-type': track.contentType,
      'content-length': '$length',
      'accept-ranges': 'bytes',
      'etag': track.etag,
      if (range != null)
        'content-range': 'bytes ${range.start}-${range.end}/${track.size}',
    };

    // shelf_router answers HEAD by discarding the GET body without listening
    // to it. A lazy async* body would never reach its finally block and the
    // open reader would stay locked. Close it here and send headers only.
    if (request.method == 'HEAD') {
      await reader.close();
      return Response(status, headers: headers);
    }

    return Response(
      status,
      body: _readRange(reader, range?.start ?? 0, length),
      headers: headers,
    );
  }

  /// Streams [length] bytes starting at [start] from an already-open reader.
  ///
  /// Read errors are swallowed by ending the stream (headers may already be
  /// sent) and the reader is always closed; filesystem paths never reach the
  /// server log or an unhandled async error.
  Stream<List<int>> _readRange(
    RandomAccessFile reader,
    int start,
    int length,
  ) async* {
    try {
      await reader.setPosition(start);
      var remaining = length;
      while (remaining > 0) {
        final chunk = await reader.read(remaining < 65536 ? remaining : 65536);
        if (chunk.isEmpty) break;
        remaining -= chunk.length;
        yield chunk;
      }
    } on FileSystemException {
      // Headers (200/206) may already be committed; close cleanly without
      // exposing the exception message or stack.
    } finally {
      await reader.close();
    }
  }

  void _authenticate(Request request) {
    final header = request.headers['authorization'];
    if (header == null) throw _unauthorized;
    final parts = header.trim().split(' ');
    if (parts.length != 2) throw _unauthorized;
    if (parts[0].toLowerCase() != 'bearer') throw _unauthorized;
    final token = parts[1];
    if (!pairingTokenRegExp.hasMatch(token)) throw _unauthorized;
    if (_pairing.authenticate(token) == null) throw _unauthorized;
  }

  static String _decodeTrackId(String rawTrackId) {
    try {
      return Uri.decodeComponent(rawTrackId);
    } on ArgumentError {
      throw _trackNotFound;
    } on FormatException {
      throw _trackNotFound;
    }
  }

  Response _methodNotAllowed(String allow) => _errorResponse(
    405,
    ApiErrorCodes.methodNotAllowed,
    'Method not allowed.',
    headers: <String, String>{'allow': allow},
  );

  Response _errorResponse(
    int status,
    String code,
    String message, {
    Map<String, String> headers = const <String, String>{},
  }) {
    return _jsonResponse(
      status,
      ApiErrorEnvelope(code: code, message: message).toJson(),
      headers: headers,
    );
  }

  Response _jsonResponse(
    int status,
    Object? body, {
    Map<String, String> headers = const <String, String>{},
  }) {
    return Response(
      status,
      body: jsonEncode(body),
      headers: <String, String>{
        'content-type': 'application/json; charset=utf-8',
        ...headers,
      },
    );
  }

  static String _safeMethod(String method) {
    final upper = method.toUpperCase();
    if (upper.isEmpty || upper.length > 10) return '<other>';
    for (final unit in upper.codeUnits) {
      if (unit < 0x41 || unit > 0x5A) return '<other>';
    }
    return upper;
  }
}

class _RequestFailure implements Exception {
  const _RequestFailure(
    this.statusCode,
    this.code,
    this.message, {
    this.headers = const <String, String>{},
  });

  final int statusCode;
  final String code;
  final String message;
  final Map<String, String> headers;
}

const _RequestFailure _unauthorized = _RequestFailure(
  401,
  ApiErrorCodes.unauthorized,
  'Authentication required.',
  headers: <String, String>{'www-authenticate': 'Bearer'},
);

const _RequestFailure _trackNotFound = _RequestFailure(
  404,
  ApiErrorCodes.trackNotFound,
  'Track not found.',
);

const _RequestFailure _trackUnavailable = _RequestFailure(
  404,
  ApiErrorCodes.trackNotFound,
  'Track file is no longer available.',
);
