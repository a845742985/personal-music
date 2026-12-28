import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:pm_contract/pm_contract.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import 'config.dart';
import 'library/errors.dart';
import 'library/library_store.dart';
import 'library/models.dart';
import 'media.dart';
import 'pairing.dart';
import 'range.dart';
import 'tags/tag_write_models.dart';
import 'tags/tag_write_service.dart';
import 'upload/upload_models.dart';
import 'upload/upload_service.dart';

/// Shelf-based PC core service for the S0-06 pairing and Range probe.
class PcCoreServer {
  PcCoreServer({
    required this.config,
    void Function(String line)? logSink,
    DateTime Function()? now,
    UploadService? uploadService,
    UploadRemoteAddressResolver? uploadRemoteAddressResolver,
    TagWriteService? tagWriteService,
    LibraryStore? libraryStore,
  }) : _logSink = logSink ?? _defaultLogSink,
       _now = now ?? DateTime.now,
       _uploadService = uploadService,
       _tagWriteService = tagWriteService,
       _libraryStore = libraryStore,
       _uploadRemoteAddressResolver =
           uploadRemoteAddressResolver ?? defaultUploadRemoteAddressResolver;

  final ServiceConfig config;
  final void Function(String line) _logSink;
  final DateTime Function() _now;
  final UploadService? _uploadService;
  final TagWriteService? _tagWriteService;
  final LibraryStore? _libraryStore;
  final UploadRemoteAddressResolver _uploadRemoteAddressResolver;

  HttpServer? _httpServer;
  TrackRepository? _tracks;
  PairingService? _pairing;
  final LinkedHashMap<String, _IdempotencyEntry> _idempotentWrites =
      LinkedHashMap<String, _IdempotencyEntry>();
  Future<void> _playlistWriteTail = Future<void>.value();

  static const String _streamTemplate = '/api/stream/<trackId>';
  static const String _unmatchedTemplate = '<unmatched>';
  static const int _maxPairBodyBytes = 4096;
  static const int _maxIdempotentWrites = 512;
  static const int _maxPlaylistWriteBodyBytes = 256 * 1024;

  static const Map<String, String> _productionStreamContentTypes =
      <String, String>{
        'mp3': 'audio/mpeg',
        'flac': 'audio/flac',
        'wav': 'audio/wav',
        'ape': 'audio/x-ape',
        'opus': 'audio/ogg',
      };

  /// Capability reasons that surface as the 409 error code itself instead of
  /// the umbrella `NOT_WRITABLE` code.
  static const Set<String> _tagCapabilityConflictCodes = <String>{
    TagWriteErrorCodes.unsupportedFormat,
    TagWriteErrorCodes.formatNotWritable,
    TagWriteErrorCodes.encodingSuspected,
    TagWriteErrorCodes.encodingUnverified,
    TagWriteErrorCodes.sharedFileReadonly,
  };

  /// WB-A IO/DB codes forwarded as HTTP 500 error codes. Unknown platform
  /// codes collapse to `INTERNAL_ERROR`; `DISK_FULL` is handled as HTTP 507.
  static const Set<String> _tagIoErrorCodes = <String>{
    ApiErrorCodes.accessDenied,
    ApiErrorCodes.fileLocked,
    ApiErrorCodes.fsError,
    ApiErrorCodes.copyFailed,
    ApiErrorCodes.tagWriteFailed,
    ApiErrorCodes.readbackMismatch,
    ApiErrorCodes.replaceFailed,
    ApiErrorCodes.fsyncFailed,
    ApiErrorCodes.crossVolume,
    ApiErrorCodes.backupExists,
    ApiErrorCodes.alreadyExists,
    ApiErrorCodes.journalError,
    ApiErrorCodes.dbError,
    ApiErrorCodes.recoveryAmbiguous,
    ApiErrorCodes.writeInterrupted,
    ApiErrorCodes.internalError,
  };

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
    final store = _libraryStore;
    final mediaPath = config.mediaPath;
    if (store == null && (mediaPath == null || mediaPath.trim().isEmpty)) {
      throw StateError(
        'A library store or a media path is required to start the server.',
      );
    }
    final tracks = store == null
        ? await TrackRepository.load(mediaPath!)
        : null;
    final pairing = PairingService(
      pin: config.pin,
      pinTtl: config.pinTtl,
      maxPinAttempts: config.maxPinAttempts,
      lockDuration: config.lockDuration,
      now: _now,
    );
    final trackCount = tracks?.length ?? await store!.countTracks();
    final uploadService = _uploadService;
    if (uploadService != null) {
      await uploadService.recoverAndCleanup();
    }
    // Journal convergence and expired cover-stage cleanup must finish before
    // the tag edit routes can serve requests.
    final tagWriteService = _tagWriteService;
    if (tagWriteService != null) {
      await tagWriteService.recover();
    }
    final router = _buildRouter();
    HttpServer? server;
    try {
      server = await shelf_io.serve(
        router.call,
        config.host,
        config.port,
        poweredByHeader: null,
      );
    } catch (_) {
      // A failed start must not leave a listener or half-initialized pairing
      // state behind; a later start() can be attempted again.
      if (server != null) await server.close(force: true);
      _pairing = null;
      _tracks = null;
      rethrow;
    }
    _pairing = pairing;
    _tracks = tracks;
    _httpServer = server;
    final host = config.host.contains(':') ? '[${config.host}]' : config.host;
    _log(
      'pc_core listening on http://$host:${server.port} '
      '(tracks: $trackCount)',
    );
  }

  /// Stops listening. Safe to call more than once.
  Future<void> close({bool force = false}) async {
    final server = _httpServer;
    _httpServer = null;
    if (server != null) await server.close(force: force);
  }

  /// Snapshot of pairing state for the local host UI. Throws [StateError]
  /// before [start] or after [close].
  PairingSnapshot get pairingSnapshot {
    _ensureStarted();
    return _pairing!.snapshot;
  }

  /// Replaces the pairing PIN (and resets its TTL, consumption, failure count
  /// and lockout) while keeping already paired sessions valid. Throws
  /// [StateError] before [start] or after [close].
  void rotatePairingPin(String pin) {
    _ensureStarted();
    _pairing!.rotatePin(pin);
  }

  /// Immediately revokes one paired session by its local opaque id. Returns
  /// whether the session existed. Throws [StateError] when not started.
  bool revokePairedSession(String id) {
    _ensureStarted();
    return _pairing!.revokeSession(id);
  }

  /// Immediately revokes all paired sessions and returns how many existed.
  /// Throws [StateError] when not started.
  int revokeAllPairedSessions() {
    _ensureStarted();
    return _pairing!.revokeAllSessions();
  }

  void _ensureStarted() {
    if (_httpServer == null) throw StateError('Server is not started.');
  }

  Router _buildRouter() {
    final production = _libraryStore != null;
    final router =
        Router(
            notFoundHandler: (Request request) => _logged(
              request,
              _unmatchedTemplate,
              () async => _errorResponse(
                404,
                ApiErrorCodes.notFound,
                'No such endpoint.',
              ),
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
              () async => _methodNotAllowed(production ? 'GET, HEAD' : 'GET'),
            ),
          );
    if (_uploadService != null) {
      const taskPrefix = ApiPaths.uploadPrefix;
      router
        ..post(
          ApiPaths.uploadInit,
          (Request request) => _loggedUpload(
            request,
            ApiPaths.uploadInitTemplate,
            () => _handleUploadInit(request),
          ),
        )
        ..put('$taskPrefix<taskId>/chunk', (Request request) {
          final taskId = request.params['taskId']!;
          return _loggedUpload(
            request,
            ApiPaths.uploadChunkTemplate,
            () => _handleUploadChunk(request, taskId),
          );
        })
        ..get('$taskPrefix<taskId>/status', (Request request) {
          final taskId = request.params['taskId']!;
          return _loggedUpload(
            request,
            ApiPaths.uploadStatusTemplate,
            () => _handleUploadStatus(taskId),
          );
        })
        ..post('$taskPrefix<taskId>/complete', (Request request) {
          final taskId = request.params['taskId']!;
          return _loggedUpload(
            request,
            ApiPaths.uploadCompleteTemplate,
            () => _handleUploadComplete(request, taskId),
          );
        })
        ..post('$taskPrefix<taskId>/abort', (Request request) {
          final taskId = request.params['taskId']!;
          return _loggedUpload(
            request,
            ApiPaths.uploadAbortTemplate,
            () => _handleUploadAbort(request, taskId),
          );
        })
        ..all(
          ApiPaths.uploadInit,
          (Request request) => _logged(
            request,
            ApiPaths.uploadInitTemplate,
            () async => _methodNotAllowed('POST'),
          ),
        )
        ..all(
          '$taskPrefix<taskId>/chunk',
          (Request request) => _logged(
            request,
            ApiPaths.uploadChunkTemplate,
            () async => _methodNotAllowed('PUT'),
          ),
        )
        ..all(
          '$taskPrefix<taskId>/status',
          (Request request) => _logged(
            request,
            ApiPaths.uploadStatusTemplate,
            () async => _methodNotAllowed('GET'),
          ),
        )
        ..all(
          '$taskPrefix<taskId>/complete',
          (Request request) => _logged(
            request,
            ApiPaths.uploadCompleteTemplate,
            () async => _methodNotAllowed('POST'),
          ),
        )
        ..all(
          '$taskPrefix<taskId>/abort',
          (Request request) => _logged(
            request,
            ApiPaths.uploadAbortTemplate,
            () async => _methodNotAllowed('POST'),
          ),
        );
    }
    if (_tagWriteService != null) {
      router
        ..get(
          ApiPaths.trackEditTemplate,
          (Request request) => _loggedTag(
            request,
            ApiPaths.trackEditTemplate,
            () => _handleTrackEditSnapshot(request),
          ),
        )
        ..patch(
          ApiPaths.trackEditTemplate,
          (Request request) => _loggedTag(
            request,
            ApiPaths.trackEditTemplate,
            () => _handleTrackEditPatch(request),
          ),
        )
        ..post(
          ApiPaths.coverStage,
          (Request request) => _loggedTag(
            request,
            ApiPaths.coverStageTemplate,
            () => _handleCoverStage(request),
          ),
        )
        ..all(
          ApiPaths.trackEditTemplate,
          (Request request) => _logged(
            request,
            ApiPaths.trackEditTemplate,
            () async => _methodNotAllowed('GET, PATCH'),
          ),
        )
        ..all(
          ApiPaths.coverStage,
          (Request request) => _logged(
            request,
            ApiPaths.coverStageTemplate,
            () async => _methodNotAllowed('POST'),
          ),
        );
    }
    if (production) {
      _mountLibraryRoutes(router);
    }
    return router;
  }

  /// Mounts the S3-02 production data endpoints. Only called when a
  /// [LibraryStore] is injected; every route authenticates and applies the
  /// production remote-address allow-list before touching the store.
  void _mountLibraryRoutes(Router router) {
    const tracks = ApiPaths.libraryTracks;
    final trackTemplate = '${ApiPaths.libraryTracksPrefix}<trackId>';
    final coverTemplate = '${ApiPaths.libraryTracksPrefix}<trackId>/cover';
    const albums = ApiPaths.libraryAlbums;
    const playlists = ApiPaths.playlists;
    final playlistTemplate = '${ApiPaths.playlistsPrefix}<playlistId>';
    final playlistItemsTemplate = '$playlistTemplate/items';
    final playlistItemsRemoveTemplate = '$playlistTemplate/items/remove';

    Response methodNotAllowed(String template, String allow) => _errorResponse(
      405,
      ApiErrorCodes.methodNotAllowed,
      'Method not allowed.',
      headers: <String, String>{'allow': allow},
    );

    // Explicit HEAD handlers must be registered before GET because
    // shelf_router otherwise routes HEAD to the GET handler.
    router
      ..head(
        tracks,
        (Request request) => _logged(
          request,
          ApiPaths.libraryTracksTemplate,
          () async => methodNotAllowed(ApiPaths.libraryTracksTemplate, 'GET'),
        ),
      )
      ..get(
        tracks,
        (Request request) => _loggedData(
          request,
          ApiPaths.libraryTracksTemplate,
          () => _handleLibraryTracks(request),
        ),
      )
      ..all(
        tracks,
        (Request request) => _logged(
          request,
          ApiPaths.libraryTracksTemplate,
          () async => methodNotAllowed(ApiPaths.libraryTracksTemplate, 'GET'),
        ),
      )
      ..head(
        trackTemplate,
        (Request request) => _logged(
          request,
          ApiPaths.libraryTrackTemplate,
          () async => methodNotAllowed(ApiPaths.libraryTrackTemplate, 'GET'),
        ),
      )
      ..get(trackTemplate, (Request request) {
        final trackId = request.params['trackId']!;
        return _loggedData(
          request,
          ApiPaths.libraryTrackTemplate,
          () => _handleLibraryTrack(trackId),
        );
      })
      ..all(
        trackTemplate,
        (Request request) => _logged(
          request,
          ApiPaths.libraryTrackTemplate,
          () async => methodNotAllowed(ApiPaths.libraryTrackTemplate, 'GET'),
        ),
      )
      ..head(
        coverTemplate,
        (Request request) => _logged(
          request,
          ApiPaths.libraryTrackCoverTemplate,
          () async =>
              methodNotAllowed(ApiPaths.libraryTrackCoverTemplate, 'GET'),
        ),
      )
      ..get(coverTemplate, (Request request) {
        final trackId = request.params['trackId']!;
        return _loggedData(
          request,
          ApiPaths.libraryTrackCoverTemplate,
          () => _handleLibraryCover(request, trackId),
        );
      })
      ..all(
        coverTemplate,
        (Request request) => _logged(
          request,
          ApiPaths.libraryTrackCoverTemplate,
          () async =>
              methodNotAllowed(ApiPaths.libraryTrackCoverTemplate, 'GET'),
        ),
      )
      ..head(
        albums,
        (Request request) => _logged(
          request,
          ApiPaths.libraryAlbumsTemplate,
          () async => methodNotAllowed(ApiPaths.libraryAlbumsTemplate, 'GET'),
        ),
      )
      ..get(
        albums,
        (Request request) => _loggedData(
          request,
          ApiPaths.libraryAlbumsTemplate,
          _handleLibraryAlbums,
        ),
      )
      ..all(
        albums,
        (Request request) => _logged(
          request,
          ApiPaths.libraryAlbumsTemplate,
          () async => methodNotAllowed(ApiPaths.libraryAlbumsTemplate, 'GET'),
        ),
      )
      ..head(
        playlists,
        (Request request) => _logged(
          request,
          ApiPaths.playlistsTemplate,
          () async => methodNotAllowed(ApiPaths.playlistsTemplate, 'GET, POST'),
        ),
      )
      ..get(
        playlists,
        (Request request) => _loggedData(
          request,
          ApiPaths.playlistsTemplate,
          _handleListPlaylists,
        ),
      )
      ..post(
        playlists,
        (Request request) => _loggedData(
          request,
          ApiPaths.playlistsTemplate,
          () => _handleCreatePlaylist(request),
        ),
      )
      ..all(
        playlists,
        (Request request) => _logged(
          request,
          ApiPaths.playlistsTemplate,
          () async => methodNotAllowed(ApiPaths.playlistsTemplate, 'GET, POST'),
        ),
      )
      ..head(
        playlistItemsRemoveTemplate,
        (Request request) => _logged(
          request,
          ApiPaths.playlistItemsRemoveTemplate,
          () async =>
              methodNotAllowed(ApiPaths.playlistItemsRemoveTemplate, 'POST'),
        ),
      )
      ..post(playlistItemsRemoveTemplate, (Request request) {
        final playlistId = request.params['playlistId']!;
        return _loggedData(
          request,
          ApiPaths.playlistItemsRemoveTemplate,
          () => _handleRemovePlaylistItems(request, playlistId),
        );
      })
      ..all(
        playlistItemsRemoveTemplate,
        (Request request) => _logged(
          request,
          ApiPaths.playlistItemsRemoveTemplate,
          () async =>
              methodNotAllowed(ApiPaths.playlistItemsRemoveTemplate, 'POST'),
        ),
      )
      ..head(
        playlistItemsTemplate,
        (Request request) => _logged(
          request,
          ApiPaths.playlistItemsTemplate,
          () async => methodNotAllowed(ApiPaths.playlistItemsTemplate, 'POST'),
        ),
      )
      ..post(playlistItemsTemplate, (Request request) {
        final playlistId = request.params['playlistId']!;
        return _loggedData(
          request,
          ApiPaths.playlistItemsTemplate,
          () => _handleAddPlaylistItems(request, playlistId),
        );
      })
      ..all(
        playlistItemsTemplate,
        (Request request) => _logged(
          request,
          ApiPaths.playlistItemsTemplate,
          () async => methodNotAllowed(ApiPaths.playlistItemsTemplate, 'POST'),
        ),
      )
      ..head(
        playlistTemplate,
        (Request request) => _logged(
          request,
          ApiPaths.playlistTemplate,
          () async =>
              methodNotAllowed(ApiPaths.playlistTemplate, 'GET, PATCH, DELETE'),
        ),
      )
      ..get(playlistTemplate, (Request request) {
        final playlistId = request.params['playlistId']!;
        return _loggedData(
          request,
          ApiPaths.playlistTemplate,
          () => _handleGetPlaylist(playlistId),
        );
      })
      ..patch(playlistTemplate, (Request request) {
        final playlistId = request.params['playlistId']!;
        return _loggedData(
          request,
          ApiPaths.playlistTemplate,
          () => _handleUpdatePlaylist(request, playlistId),
        );
      })
      ..delete(playlistTemplate, (Request request) {
        final playlistId = request.params['playlistId']!;
        return _loggedData(
          request,
          ApiPaths.playlistTemplate,
          () => _handleDeletePlaylist(request, playlistId),
        );
      })
      ..all(
        playlistTemplate,
        (Request request) => _logged(
          request,
          ApiPaths.playlistTemplate,
          () async =>
              methodNotAllowed(ApiPaths.playlistTemplate, 'GET, PATCH, DELETE'),
        ),
      );
  }

  /// Wraps a production data handler: Bearer auth first (401), then the
  /// loopback/private/link-local remote allow-list (403), then the handler.
  Future<Response> _loggedData(
    Request request,
    String template,
    Future<Response> Function() handler,
  ) {
    return _logged(request, template, () async {
      _authenticate(request);
      _ensureRemoteAllowed(request, _forbiddenDataRemote);
      return handler();
    });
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
    } on UploadServiceException catch (failure) {
      response = _errorResponse(
        failure.statusCode,
        failure.code,
        failure.message,
        headers: failure.headers,
      );
    } on LibraryException catch (error) {
      response = _libraryErrorResponse(error);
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
    final store = _libraryStore;
    final trackCount = store == null
        ? _tracks!.length
        : await store.countTracks();
    final info = ServerInfo(
      service: ApiMetadata.serviceName,
      version: ApiMetadata.serviceVersion,
      apiVersion: ApiMetadata.apiVersion,
      capabilities: ServerCapabilities(
        upload: _uploadService != null,
        tagEdit: _tagWriteService != null,
        library: store != null,
        playlists: store != null,
      ),
      trackCount: trackCount,
    );
    return _jsonResponse(200, info.toJson());
  }

  Future<Response> _handlePair(Request request) async {
    final PairRequest pairRequest;
    try {
      pairRequest = PairRequest.fromJson(
        await _readJsonBody(request, maxBytes: _maxPairBodyBytes),
      );
    } on FormatException {
      throw const _RequestFailure(
        400,
        ApiErrorCodes.invalidRequest,
        'Request body must be a JSON object with non-empty pin and '
        'deviceName strings.',
      );
    }

    final result = _pairing!.pair(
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

  Future<Object?> _readJsonBody(
    Request request, {
    required int maxBytes,
  }) async {
    final builder = BytesBuilder(copy: false);
    var tooLarge = false;
    await for (final chunk in request.read()) {
      if (tooLarge) {
        // Drain the rest without buffering it so the 413 response can be
        // written cleanly and the connection stays reusable.
        continue;
      }
      if (builder.length + chunk.length > maxBytes) {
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
    final store = _libraryStore;
    if (store != null) {
      _authenticate(request);
      _ensureRemoteAllowed(request, _forbiddenDataRemote);
      final trackId = _decodeTrackId(rawTrackId);
      final track = await store.getTrack(trackId);
      if (track == null) throw _trackNotFound;
      final extension = _extensionOfPath(track.relativePath);
      final contentType = _productionStreamContentTypes[extension];
      if (contentType == null) throw _trackNotFound;
      final root = await store.getRoot(track.rootId);
      if (root == null) throw _trackNotFound;
      final filePath = _resolveTrackFilePath(root.path, track.relativePath);
      if (filePath == null) throw _trackNotFound;
      final FileStat stat;
      try {
        stat = await File(filePath).stat();
      } on FileSystemException {
        throw _trackUnavailable;
      }
      if (stat.type != FileSystemEntityType.file) throw _trackUnavailable;
      final size = stat.size;
      final etag =
          '"${stat.modified.microsecondsSinceEpoch.toRadixString(16)}'
          '-${size.toRadixString(16)}"';
      return _serveStreamFile(
        request,
        filePath: filePath,
        size: size,
        contentType: contentType,
        etag: etag,
      );
    }

    _authenticate(request);
    final track = _tracks!.find(_decodeTrackId(rawTrackId));
    if (track == null) throw _trackNotFound;
    return _serveStreamFile(
      request,
      filePath: track.filePath,
      size: track.size,
      contentType: track.contentType,
      etag: track.etag,
    );
  }

  /// Validates the optional single range, opens the file and returns the
  /// 200/206 (or headers-only HEAD) response. Open failures are reported as
  /// safe JSON 404 responses; the reader is always closed.
  Future<Response> _serveStreamFile(
    Request request, {
    required String filePath,
    required int size,
    required String contentType,
    required String etag,
  }) async {
    final rangeHeader = request.headers['range'];
    ByteRange? range;
    if (rangeHeader != null) {
      range = parseByteRange(rangeHeader, size);
      if (range == null) {
        throw _RequestFailure(
          416,
          ApiErrorCodes.rangeNotSatisfiable,
          'The requested byte range is not satisfiable.',
          headers: <String, String>{
            'content-range': 'bytes */$size',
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
      reader = await File(filePath).open(mode: FileMode.read);
    } on FileSystemException {
      throw _trackUnavailable;
    }

    final status = range == null ? 200 : 206;
    final length = range?.length ?? size;
    final headers = <String, String>{
      'content-type': contentType,
      'content-length': '$length',
      'accept-ranges': 'bytes',
      'etag': etag,
      if (range != null)
        'content-range': 'bytes ${range.start}-${range.end}/$size',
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
    if (_pairing!.authenticate(token) == null) throw _unauthorized;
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

  // -----------------------------------------------------------------------
  // Library, album, cover and playlist endpoints (S3-02). Only mounted in
  // production mode (a LibraryStore is injected).
  // -----------------------------------------------------------------------

  static String _extensionOfPath(String path) {
    final normalized = path.replaceAll('\\', '/');
    final slash = normalized.lastIndexOf('/');
    final base = slash >= 0 ? normalized.substring(slash + 1) : normalized;
    final dot = base.lastIndexOf('.');
    if (dot <= 0 || dot == base.length - 1) return '';
    return base.substring(dot + 1).toLowerCase();
  }

  /// Resolves a stored root-relative posix path inside [rootPath].
  ///
  /// Returns null for empty, '.', '..', absolute-looking or escaping paths so
  /// no request can ever read outside the registered root.
  static String? _resolveTrackFilePath(String rootPath, String relativePath) {
    final root = p.normalize(p.absolute(rootPath));
    final segments = relativePath.replaceAll('\\', '/').split('/');
    if (segments.isEmpty) return null;
    for (final segment in segments) {
      if (segment.isEmpty || segment == '.' || segment == '..') return null;
      // Reject drive/alternate-stream syntax so a stored relative path can
      // never resolve to another volume or NTFS stream.
      if (segment.contains(':')) return null;
    }
    final candidate = p.normalize(p.joinAll(<String>[root, ...segments]));
    if (!p.isWithin(root, candidate)) return null;
    return candidate;
  }

  static String _coverContentType(String filePath) {
    switch (_extensionOfPath(filePath)) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        return 'application/octet-stream';
    }
  }

  static TrackSortField _storeSortField(LibrarySortField field) {
    switch (field) {
      case LibrarySortField.custom:
        return TrackSortField.custom;
      case LibrarySortField.title:
        return TrackSortField.title;
      case LibrarySortField.artist:
        return TrackSortField.artist;
      case LibrarySortField.album:
        return TrackSortField.album;
      case LibrarySortField.year:
        return TrackSortField.year;
      case LibrarySortField.duration:
        return TrackSortField.duration;
      case LibrarySortField.recentlyAdded:
        return TrackSortField.recentlyAdded;
    }
  }

  static SortDirection _storeDirection(LibrarySortDirection direction) {
    switch (direction) {
      case LibrarySortDirection.asc:
        return SortDirection.asc;
      case LibrarySortDirection.desc:
        return SortDirection.desc;
    }
  }

  TrackDto _trackDto(LibraryTrack track) {
    return TrackDto(
      trackId: track.id,
      title: track.title,
      artist: track.artist,
      album: track.album,
      albumArtist: track.albumArtist,
      genre: track.genre,
      year: track.year,
      trackNumber: track.trackNumber,
      discNumber: track.discNumber,
      durationMs: track.durationMs,
      sampleRate: track.sampleRate,
      channels: track.channels,
      bitDepth: track.bitDepth,
      coverSha256: track.coverSha256,
      coverMime: track.coverMime,
      isMissing: track.isMissing,
      addedAt: track.addedAt,
      updatedAt: track.updatedAt,
    );
  }

  Map<String, Object?> _trackPageJson(TrackPage page) {
    return TrackPageDto(
      tracks: <TrackDto>[for (final track in page.tracks) _trackDto(track)],
      total: page.total,
      nextCursor: page.nextCursor,
      previousCursor: page.previousCursor,
      anchorIndex: page.anchorIndex,
    ).toJson();
  }

  Future<Response> _handleLibraryTracks(Request request) async {
    final params = request.url.queryParameters;

    final rawSort = params['sort'];
    final LibrarySortField sortField;
    if (rawSort == null) {
      sortField = LibrarySortField.custom;
    } else {
      final parsed = LibrarySortField.tryFromWireName(rawSort);
      if (parsed == null) throw _invalidLibraryQuery;
      sortField = parsed;
    }

    final rawDirection = params['direction'];
    final LibrarySortDirection sortDirection;
    if (rawDirection == null) {
      sortDirection = LibrarySortDirection.asc;
    } else {
      final parsed = LibrarySortDirection.tryFromWireName(rawDirection);
      if (parsed == null) throw _invalidLibraryQuery;
      sortDirection = parsed;
    }

    var limit = LibraryLimits.defaultPageSize;
    final rawLimit = params['limit'];
    if (rawLimit != null) {
      final parsed = int.tryParse(rawLimit);
      if (parsed == null) throw _invalidLibraryQuery;
      limit = parsed;
    }

    final hasLocate = params.containsKey('locate');
    var backward = false;
    if (!hasLocate) {
      final rawBackward = params['backward'];
      if (rawBackward != null) {
        if (rawBackward == 'true') {
          backward = true;
        } else if (rawBackward != 'false') {
          throw _invalidLibraryQuery;
        }
      }
    }

    final query = TrackQuery(
      search: params['search'],
      sort: TrackSort(
        field: _storeSortField(sortField),
        direction: _storeDirection(sortDirection),
      ),
    );
    final store = _libraryStore!;
    final TrackPage page;
    if (hasLocate) {
      page = await store.locateTrack(
        trackId: params['locate'] ?? '',
        query: query,
        limit: limit,
      );
    } else {
      page = await store.queryTracks(
        query: query,
        limit: limit,
        cursor: params['cursor'],
        backward: backward,
      );
    }
    return _jsonResponse(200, _trackPageJson(page));
  }

  Future<Response> _handleLibraryTrack(String rawTrackId) async {
    final trackId = _decodeTrackId(rawTrackId);
    final track = await _libraryStore!.getTrack(trackId);
    if (track == null) throw _trackNotFound;
    return _jsonResponse(200, _trackDto(track).toJson());
  }

  Future<Response> _handleLibraryCover(
    Request request,
    String rawTrackId,
  ) async {
    final trackId = _decodeTrackId(rawTrackId);
    int? size;
    final rawSize = request.url.queryParameters['size'];
    if (rawSize != null) {
      switch (rawSize) {
        case '128':
          size = 128;
        case '256':
          size = 256;
        case '512':
          size = 512;
        default:
          throw _invalidCoverSize;
      }
    }
    final store = _libraryStore!;
    final track = await store.getTrack(trackId);
    if (track == null) throw _coverNotFound;
    final coverPath = store.coverFilePath(track, size: size);
    if (coverPath == null) throw _coverNotFound;
    final coverFile = File(coverPath);
    final FileStat stat;
    try {
      stat = await coverFile.stat();
    } on FileSystemException {
      throw _coverNotFound;
    }
    if (stat.type != FileSystemEntityType.file) throw _coverNotFound;
    final sha256 = track.coverSha256;
    final String etag;
    if (sha256 != null && sha256.isNotEmpty) {
      etag = '"$sha256-${size ?? 'original'}"';
    } else {
      etag =
          '"${stat.modified.microsecondsSinceEpoch.toRadixString(16)}'
          '-${stat.size.toRadixString(16)}"';
    }
    final cacheHeaders = <String, String>{
      'etag': etag,
      'cache-control': 'private, no-cache',
    };
    if (_ifNoneMatch(request.headers['if-none-match'], etag)) {
      return Response(304, headers: cacheHeaders);
    }
    final Uint8List bytes;
    try {
      bytes = await coverFile.readAsBytes();
    } on FileSystemException {
      throw _coverNotFound;
    }
    return Response(
      200,
      body: bytes,
      headers: <String, String>{
        ...cacheHeaders,
        'content-type': _coverContentType(coverPath),
        'content-length': '${bytes.length}',
      },
    );
  }

  static bool _ifNoneMatch(String? header, String etag) {
    if (header == null) return false;
    for (final rawPart in header.split(',')) {
      var part = rawPart.trim();
      if (part == '*') return true;
      if (part.startsWith('W/')) part = part.substring(2).trim();
      if (part == etag) return true;
    }
    return false;
  }

  Future<Response> _handleLibraryAlbums() async {
    final albums = await _libraryStore!.listAlbums();
    return _jsonResponse(200, <String, Object?>{
      'albums': <Map<String, Object?>>[
        for (final album in albums)
          AlbumDto(
            album: album.album,
            albumArtist: album.albumArtist,
            trackCount: album.trackCount,
            year: album.year,
            coverSha256: album.coverSha256,
            coverMime: album.coverMime,
          ).toJson(),
      ],
    });
  }

  static String _decodePlaylistId(String rawPlaylistId) {
    try {
      return Uri.decodeComponent(rawPlaylistId);
    } on ArgumentError {
      throw _playlistNotFound;
    } on FormatException {
      throw _playlistNotFound;
    }
  }

  Future<Response> _handleListPlaylists() async {
    final playlists = await _libraryStore!.listPlaylists();
    return _jsonResponse(200, <String, Object?>{
      'playlists': <Map<String, Object?>>[
        for (final playlist in playlists)
          PlaylistSummaryDto(
            id: playlist.id,
            name: playlist.name,
            description: playlist.description,
            version: playlist.version,
            createdAt: playlist.createdAt,
            updatedAt: playlist.updatedAt,
            trackCount: playlist.trackCount,
          ).toJson(),
      ],
    });
  }

  Future<Response> _handleGetPlaylist(String rawPlaylistId) async {
    final playlistId = _decodePlaylistId(rawPlaylistId);
    final detail = await _libraryStore!.getPlaylist(playlistId);
    if (detail == null) throw _playlistNotFound;
    return _jsonResponse(
      200,
      _playlistDetailJson(detail),
      headers: _playlistEtagHeaders(detail),
    );
  }

  Map<String, String> _playlistEtagHeaders(PlaylistDetail detail) =>
      <String, String>{'etag': '"${detail.playlist.version}"'};

  Map<String, Object?> _playlistDetailJson(PlaylistDetail detail) {
    final summary = detail.playlist;
    return PlaylistDetailDto(
      id: summary.id,
      name: summary.name,
      description: summary.description,
      version: summary.version,
      createdAt: summary.createdAt,
      updatedAt: summary.updatedAt,
      trackCount: summary.trackCount,
      items: <PlaylistItemDto>[
        for (final item in detail.items)
          PlaylistItemDto(
            trackId: item.trackId,
            position: item.position,
            track: item.track == null ? null : _trackDto(item.track!),
          ),
      ],
    ).toJson();
  }

  String _requirePlaylistIdempotencyKey(Request request) {
    final key = request.headers['idempotency-key'];
    if (key == null || !LibraryLimits.requestIdPattern.hasMatch(key)) {
      throw _invalidIdempotencyKey;
    }
    return key;
  }

  int _requirePlaylistIfMatch(Request request) {
    final version = parseVersionIfMatch(request.headers['if-match']);
    if (version == null) throw _invalidIfMatch;
    return version;
  }

  Future<Object?> _readPlaylistJsonBody(
    Request request, {
    required int maxBytes,
  }) async {
    try {
      return await _readJsonBody(request, maxBytes: maxBytes);
    } on FormatException {
      throw _invalidPlaylistBody;
    }
  }

  static String _canonicalJson(Object? value) =>
      jsonEncode(_canonicalizeJson(value));

  static Object? _canonicalizeJson(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((key) => key.toString()).toList()..sort();
      return <String, Object?>{
        for (final key in keys) key: _canonicalizeJson(value[key]),
      };
    }
    if (value is List) {
      return value.map(_canonicalizeJson).toList(growable: false);
    }
    return value;
  }

  static String _playlistFingerprint({
    required String method,
    required String path,
    required String ifMatch,
    required Object? body,
  }) {
    return '$method\n$path\n${ifMatch.trim()}\n${_canonicalJson(body)}';
  }

  /// Serializes every playlist write behind a single in-process queue so
  /// same-key concurrent requests cannot both execute.
  Future<T> _serializePlaylistWrite<T>(Future<T> Function() action) async {
    final previous = _playlistWriteTail;
    final done = Completer<void>();
    _playlistWriteTail = done.future;
    await previous;
    try {
      return await action();
    } finally {
      done.complete();
    }
  }

  /// Runs one playlist write through the serial queue, the bounded
  /// idempotency cache and the store.
  Future<Response> _runPlaylistWrite({
    required Request request,
    required String? idempotencyKey,
    required String fingerprint,
    required Future<_CachedHttpResponse> Function() action,
  }) {
    final method = request.method.toUpperCase();
    final path = request.url.path;
    final cacheKey = idempotencyKey == null
        ? null
        : '$method\n$path\n$idempotencyKey';
    return _serializePlaylistWrite<Response>(() async {
      if (cacheKey != null) {
        final existing = _idempotentWrites.remove(cacheKey);
        if (existing != null) {
          _idempotentWrites[cacheKey] = existing;
          if (existing.fingerprint != fingerprint) {
            throw _requestIdConflict;
          }
          return existing.response.toResponse();
        }
      }
      final result = await action();
      if (cacheKey != null &&
          result.statusCode >= 200 &&
          result.statusCode < 300) {
        _idempotentWrites[cacheKey] = _IdempotencyEntry(
          fingerprint: fingerprint,
          response: result,
        );
        while (_idempotentWrites.length > _maxIdempotentWrites) {
          _idempotentWrites.remove(_idempotentWrites.keys.first);
        }
      }
      return result.toResponse();
    });
  }

  _CachedHttpResponse _jsonResult(
    int statusCode,
    Object? body, {
    Map<String, String> headers = const <String, String>{},
  }) {
    return _CachedHttpResponse(
      statusCode: statusCode,
      headers: <String, String>{
        'content-type': 'application/json; charset=utf-8',
        ...headers,
      },
      body: utf8.encode(jsonEncode(body)),
    );
  }

  _CachedHttpResponse _playlistDetailResult(
    int statusCode,
    PlaylistDetail detail,
  ) {
    return _jsonResult(
      statusCode,
      _playlistDetailJson(detail),
      headers: _playlistEtagHeaders(detail),
    );
  }

  _CachedHttpResponse _playlistConflictResult(PlaylistDetail current) {
    return _jsonResult(412, <String, Object?>{
      'error': <String, Object?>{
        'code': ApiErrorCodes.preconditionFailed,
        'message':
            'The playlist changed since it was loaded; reload the current '
            'playlist.',
      },
      'current': _playlistDetailJson(current),
    }, headers: _playlistEtagHeaders(current));
  }

  Future<_CachedHttpResponse> _mapPlaylistWriteError(
    LibraryException error,
    String playlistId,
  ) async {
    switch (error.code) {
      case LibraryErrorCode.playlistConflict:
        final current = await _libraryStore!.getPlaylist(playlistId);
        if (current == null) throw _playlistNotFound;
        return _playlistConflictResult(current);
      case LibraryErrorCode.invalidPlaylist:
        throw _invalidPlaylistRequest;
      case LibraryErrorCode.playlistNotFound:
        throw _playlistNotFound;
      case LibraryErrorCode.invalidCursor:
        throw _invalidCursor;
      default:
        throw _internalErrorFailure;
    }
  }

  Future<Response> _handleCreatePlaylist(Request request) async {
    final idempotencyKey = _requirePlaylistIdempotencyKey(request);
    final decoded = await _readPlaylistJsonBody(
      request,
      maxBytes: LibraryLimits.maxCreateBodyBytes,
    );
    final PlaylistCreateRequest body;
    try {
      body = PlaylistCreateRequest.fromJson(decoded);
    } on FormatException {
      throw _invalidPlaylistBody;
    }
    final fingerprint = _playlistFingerprint(
      method: 'POST',
      path: request.url.path,
      ifMatch: request.headers['if-match'] ?? '',
      body: body.toJson(),
    );
    return _runPlaylistWrite(
      request: request,
      idempotencyKey: idempotencyKey,
      fingerprint: fingerprint,
      action: () async {
        try {
          final detail = await _libraryStore!.createPlaylist(
            requestId: idempotencyKey,
            name: body.name,
            description: body.description ?? '',
            trackIds: body.trackIds ?? const <String>[],
          );
          return _playlistDetailResult(201, detail);
        } on LibraryException catch (error) {
          throw _libraryPlaylistFailure(error);
        }
      },
    );
  }

  Future<Response> _handleUpdatePlaylist(
    Request request,
    String rawPlaylistId,
  ) async {
    final idempotencyKey = _requirePlaylistIdempotencyKey(request);
    final baseVersion = _requirePlaylistIfMatch(request);
    final decoded = await _readPlaylistJsonBody(
      request,
      maxBytes: _maxPlaylistWriteBodyBytes,
    );
    final PlaylistUpdateRequest body;
    try {
      body = PlaylistUpdateRequest.fromJson(decoded);
    } on FormatException {
      throw _invalidPlaylistBody;
    }
    final playlistId = _decodePlaylistId(rawPlaylistId);
    final fingerprint = _playlistFingerprint(
      method: 'PATCH',
      path: request.url.path,
      ifMatch: '$baseVersion',
      body: body.toJson(),
    );
    return _runPlaylistWrite(
      request: request,
      idempotencyKey: idempotencyKey,
      fingerprint: fingerprint,
      action: () async {
        try {
          final detail = await _libraryStore!.updatePlaylistInfo(
            playlistId: playlistId,
            expectedVersion: baseVersion,
            name: body.name,
            description: body.description,
          );
          return _playlistDetailResult(200, detail);
        } on LibraryException catch (error) {
          return _mapPlaylistWriteError(error, playlistId);
        }
      },
    );
  }

  Future<Response> _handleDeletePlaylist(
    Request request,
    String rawPlaylistId,
  ) async {
    final baseVersion = _requirePlaylistIfMatch(request);
    final playlistId = _decodePlaylistId(rawPlaylistId);
    final fingerprint = _playlistFingerprint(
      method: 'DELETE',
      path: request.url.path,
      ifMatch: '$baseVersion',
      body: null,
    );
    return _runPlaylistWrite(
      request: request,
      idempotencyKey: null,
      fingerprint: fingerprint,
      action: () async {
        try {
          await _libraryStore!.deletePlaylist(
            playlistId: playlistId,
            expectedVersion: baseVersion,
          );
          return const _CachedHttpResponse(
            statusCode: 204,
            headers: <String, String>{'cache-control': 'no-store'},
            body: <int>[],
          );
        } on LibraryException catch (error) {
          return _mapPlaylistWriteError(error, playlistId);
        }
      },
    );
  }

  Future<Response> _handleAddPlaylistItems(
    Request request,
    String rawPlaylistId,
  ) async {
    final idempotencyKey = _requirePlaylistIdempotencyKey(request);
    final baseVersion = _requirePlaylistIfMatch(request);
    final decoded = await _readPlaylistJsonBody(
      request,
      maxBytes: _maxPlaylistWriteBodyBytes,
    );
    final PlaylistItemsRequest body;
    try {
      body = PlaylistItemsRequest.fromJson(decoded);
    } on FormatException {
      throw _invalidPlaylistBody;
    }
    final playlistId = _decodePlaylistId(rawPlaylistId);
    final fingerprint = _playlistFingerprint(
      method: 'POST',
      path: request.url.path,
      ifMatch: '$baseVersion',
      body: body.toJson(),
    );
    return _runPlaylistWrite(
      request: request,
      idempotencyKey: idempotencyKey,
      fingerprint: fingerprint,
      action: () async {
        try {
          final detail = await _libraryStore!.addPlaylistTracks(
            playlistId: playlistId,
            expectedVersion: baseVersion,
            trackIds: body.trackIds,
          );
          return _playlistDetailResult(200, detail);
        } on LibraryException catch (error) {
          return _mapPlaylistWriteError(error, playlistId);
        }
      },
    );
  }

  Future<Response> _handleRemovePlaylistItems(
    Request request,
    String rawPlaylistId,
  ) async {
    final idempotencyKey = _requirePlaylistIdempotencyKey(request);
    final baseVersion = _requirePlaylistIfMatch(request);
    final decoded = await _readPlaylistJsonBody(
      request,
      maxBytes: _maxPlaylistWriteBodyBytes,
    );
    final PlaylistItemsRequest body;
    try {
      body = PlaylistItemsRequest.fromJson(decoded);
    } on FormatException {
      throw _invalidPlaylistBody;
    }
    final playlistId = _decodePlaylistId(rawPlaylistId);
    final fingerprint = _playlistFingerprint(
      method: 'POST',
      path: request.url.path,
      ifMatch: '$baseVersion',
      body: body.toJson(),
    );
    return _runPlaylistWrite(
      request: request,
      idempotencyKey: idempotencyKey,
      fingerprint: fingerprint,
      action: () async {
        try {
          final detail = await _libraryStore!.removePlaylistTracks(
            playlistId: playlistId,
            expectedVersion: baseVersion,
            trackIds: body.trackIds,
          );
          return _playlistDetailResult(200, detail);
        } on LibraryException catch (error) {
          return _mapPlaylistWriteError(error, playlistId);
        }
      },
    );
  }

  _RequestFailure _libraryPlaylistFailure(LibraryException error) {
    switch (error.code) {
      case LibraryErrorCode.invalidPlaylist:
        return _invalidPlaylistRequest;
      case LibraryErrorCode.playlistNotFound:
        return _playlistNotFound;
      case LibraryErrorCode.invalidCursor:
        return _invalidCursor;
      case LibraryErrorCode.playlistConflict:
        return const _RequestFailure(
          412,
          ApiErrorCodes.preconditionFailed,
          'The playlist changed since it was loaded; reload the current '
          'playlist.',
        );
      default:
        return _internalErrorFailure;
    }
  }

  Response _libraryErrorResponse(LibraryException error) {
    switch (error.code) {
      case LibraryErrorCode.invalidCursor:
        return _errorResponse(
          400,
          ApiErrorCodes.invalidCursor,
          'The page cursor is invalid.',
        );
      case LibraryErrorCode.invalidPlaylist:
        return _errorResponse(
          400,
          ApiErrorCodes.invalidRequest,
          'The playlist request is invalid.',
        );
      case LibraryErrorCode.playlistNotFound:
        return _errorResponse(
          404,
          ApiErrorCodes.notFound,
          'Playlist not found.',
        );
      case LibraryErrorCode.playlistConflict:
        return _errorResponse(
          412,
          ApiErrorCodes.preconditionFailed,
          'The playlist changed since it was loaded; reload the current '
          'playlist.',
        );
      default:
        return _errorResponse(
          500,
          ApiErrorCodes.internalError,
          'An internal error occurred.',
        );
    }
  }

  // -----------------------------------------------------------------------
  // Upload endpoints (PC9). Only mounted when an UploadService is injected.
  // -----------------------------------------------------------------------

  Future<Response> _loggedUpload(
    Request request,
    String template,
    Future<Response> Function() handler,
  ) {
    return _logged(request, template, () async {
      _authenticate(request);
      _ensureUploadRemoteAllowed(request);
      return handler();
    });
  }

  void _ensureUploadRemoteAllowed(Request request) {
    _ensureRemoteAllowed(request, _uploadForbiddenRemote);
  }

  void _ensureRemoteAllowed(Request request, _RequestFailure forbidden) {
    final address = _uploadRemoteAddressResolver(request);
    if (address == null) {
      // A loopback-only bind cannot receive remote connections; when the
      // context has no connection info (custom hosts/tests) this is the only
      // safe fallback. Non-loopback binds must resolve a LAN address.
      if (_isLoopbackBindHost(config.host)) return;
      throw forbidden;
    }
    if (!isAllowedUploadRemoteAddress(address)) {
      throw forbidden;
    }
  }

  static bool _isLoopbackBindHost(String host) {
    var value = host.trim().toLowerCase();
    if (value.startsWith('[') && value.endsWith(']')) {
      value = value.substring(1, value.length - 1);
    }
    if (value.isEmpty) return false;
    if (value == 'localhost' || value == '::1') return true;
    return value.startsWith('127.');
  }

  Future<Response> _handleUploadInit(Request request) async {
    final Object? decoded;
    try {
      decoded = await _readJsonBody(request, maxBytes: uploadMaxInitBodyBytes);
    } on FormatException {
      throw _invalidUploadRequest;
    }
    final UploadInitRequest initRequest;
    try {
      initRequest = UploadInitRequest.fromJson(decoded);
    } on FormatException {
      throw _invalidUploadRequest;
    }
    final result = await _uploadService!.init(initRequest);
    if (result.isDuplicate) {
      return _jsonResponse(200, <String, Object?>{
        'status': 'duplicate',
        'trackId': result.trackId,
      });
    }
    final task = result.task!;
    return _jsonResponse(result.created ? 201 : 200, _uploadInitSnapshot(task));
  }

  Future<Response> _handleUploadChunk(Request request, String taskId) async {
    final contentLength = request.contentLength;
    if (contentLength == null) {
      await _drainBodyUpTo(request, 1024 * 1024);
      throw const _RequestFailure(
        411,
        ApiErrorCodes.lengthRequired,
        'Content-Length is required for upload chunks.',
      );
    }
    if (contentLength < 1 || contentLength > uploadChunkSize) {
      // Drain a bounded amount so clients that already sent a slightly
      // oversized body can still read the response; never buffer it.
      await _drainBodyUpTo(request, uploadChunkSize * 4);
      throw const _RequestFailure(
        413,
        ApiErrorCodes.payloadTooLarge,
        'Chunk size is out of range.',
      );
    }
    final offset = _parseUploadOffset(request.url.queryParameters['offset']);
    if (offset == null) {
      await _drainBodyUpTo(request, 1024 * 1024);
      throw const _RequestFailure(
        400,
        ApiErrorCodes.invalidRequest,
        'offset must be a non-negative integer.',
      );
    }
    await _uploadService!.prepareChunk(
      taskId,
      offset: offset,
      length: contentLength,
    );
    final bytes = await _readChunkBody(request, contentLength);
    final result = await _uploadService.appendChunk(taskId, offset, bytes);
    return _jsonResponse(200, <String, Object?>{
      'taskId': result.task.id,
      'offsetBytes': result.offsetBytes,
      'state': result.state.name,
    });
  }

  Future<Response> _handleUploadStatus(String taskId) async {
    final result = await _uploadService!.status(taskId);
    return _jsonResponse(200, _uploadStatusSnapshot(result.task));
  }

  Future<Response> _handleUploadComplete(Request request, String taskId) async {
    await _readOptionalJsonObject(request);
    final result = await _uploadService!.complete(taskId);
    if (result.isDuplicate) {
      return _jsonResponse(200, <String, Object?>{
        'status': 'duplicate',
        'taskId': result.taskId,
        'trackId': result.trackId,
      });
    }
    return _jsonResponse(200, <String, Object?>{
      'status': 'completed',
      'taskId': result.taskId,
      'trackId': result.trackId,
      'fileName': result.fileName,
      'finalName': result.finalName ?? result.fileName,
    });
  }

  Future<Response> _handleUploadAbort(Request request, String taskId) async {
    await _drainBodyUpTo(request, 64 * 1024);
    final result = await _uploadService!.abort(taskId);
    return _jsonResponse(200, <String, Object?>{
      'taskId': result.taskId,
      'state': result.state.name,
    });
  }

  Map<String, Object?> _uploadInitSnapshot(UploadTask task) {
    return <String, Object?>{
      'status': task.state == UploadTaskState.duplicate
          ? 'duplicate'
          : 'upload',
      'taskId': task.id,
      'state': task.state.name,
      'chunkSize': uploadChunkSize,
      'offsetBytes': task.offsetBytes,
      'sizeBytes': task.sizeBytes,
      'sha256': task.sha256,
      'fileName': task.fileName,
      'expiresAt': formatUploadTimestamp(task.expiresAt),
    };
  }

  Map<String, Object?> _uploadStatusSnapshot(UploadTask task) {
    final map = <String, Object?>{
      'status': task.state == UploadTaskState.duplicate
          ? 'duplicate'
          : 'upload',
      'taskId': task.id,
      'state': task.state.name,
      'offsetBytes': task.offsetBytes,
      'sizeBytes': task.sizeBytes,
      'sha256': task.sha256,
      'fileName': task.fileName,
      'expiresAt': formatUploadTimestamp(task.expiresAt),
      'recovered': task.recovered != 0,
    };
    final target = task.targetRelPath;
    if (target != null) {
      final slash = target.lastIndexOf('/');
      map['finalName'] = slash >= 0 ? target.substring(slash + 1) : target;
    }
    final trackId = task.resultTrackId ?? task.duplicateOfTrackId;
    if (trackId != null) map['trackId'] = trackId;
    if (task.duplicateOfTrackId != null) {
      map['duplicate'] = task.duplicateOfTrackId;
    }
    final errorCode = task.errorCode;
    if (errorCode != null) {
      final errorMessage = task.errorMessage;
      map['error'] = <String, Object?>{
        'code': errorCode,
        'message': (errorMessage == null || errorMessage.isEmpty)
            ? 'Upload failed.'
            : errorMessage,
      };
    }
    return map;
  }

  Future<List<int>> _readChunkBody(Request request, int length) async {
    final builder = BytesBuilder(copy: false);
    var total = 0;
    var tooMany = false;
    try {
      await for (final chunk in request.read()) {
        total += chunk.length;
        if (total > length) {
          tooMany = true;
          continue;
        }
        builder.add(chunk);
      }
    } catch (_) {
      throw const _RequestFailure(
        400,
        ApiErrorCodes.invalidRequest,
        'The request body could not be read.',
      );
    }
    if (tooMany || builder.length != length) {
      throw const _RequestFailure(
        400,
        ApiErrorCodes.invalidRequest,
        'The request body does not match Content-Length.',
      );
    }
    return builder.takeBytes();
  }

  Future<void> _readOptionalJsonObject(Request request) async {
    final builder = BytesBuilder(copy: false);
    var total = 0;
    var tooLarge = false;
    try {
      await for (final chunk in request.read()) {
        total += chunk.length;
        if (total > uploadMaxInitBodyBytes) {
          tooLarge = true;
          continue;
        }
        builder.add(chunk);
      }
    } catch (_) {
      throw const _RequestFailure(
        400,
        ApiErrorCodes.invalidRequest,
        'The request body could not be read.',
      );
    }
    if (tooLarge) {
      throw const _RequestFailure(
        413,
        ApiErrorCodes.payloadTooLarge,
        'Request body is too large.',
      );
    }
    final bytes = builder.takeBytes();
    if (bytes.isEmpty) return;
    final String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      throw _invalidUploadRequest;
    }
    if (text.trim().isEmpty) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw _invalidUploadRequest;
    }
    if (decoded is! Map) throw _invalidUploadRequest;
  }

  Future<void> _drainBodyUpTo(Request request, int maxBytes) async {
    var drained = 0;
    try {
      await for (final chunk in request.read()) {
        drained += chunk.length;
        if (drained >= maxBytes) break;
      }
    } catch (_) {
      // The response is more important than consuming an oversized body.
    }
  }

  static int? _parseUploadOffset(String? raw) {
    if (raw == null || raw.isEmpty || raw.length > 19) return null;
    for (final unit in raw.codeUnits) {
      if (unit < 0x30 || unit > 0x39) return null;
    }
    return int.tryParse(raw);
  }

  // -----------------------------------------------------------------------
  // Tag edit endpoints (WB-D). Only mounted when a TagWriteService is
  // injected. Authentication and the remote allow-list share the upload
  // helpers; logs never contain real track ids, field values or file names.
  // -----------------------------------------------------------------------

  Future<Response> _loggedTag(
    Request request,
    String template,
    Future<Response> Function() handler,
  ) {
    return _logged(request, template, () async {
      _authenticate(request);
      _ensureRemoteAllowed(request, _forbiddenRemote);
      return handler();
    });
  }

  Future<Response> _handleTrackEditSnapshot(Request request) async {
    final trackId = _decodeTrackId(request.params['trackId']!);
    try {
      final snapshot = await _tagWriteService!.editSnapshot(trackId);
      return _tagSnapshotResponse(200, snapshot);
    } on TagWriteException catch (error) {
      throw _tagHttpFailure(error);
    }
  }

  Future<Response> _handleTrackEditPatch(Request request) async {
    final trackId = _decodeTrackId(request.params['trackId']!);
    final baseVersion = parseTagEditIfMatch(request.headers['if-match']);
    if (baseVersion == null) throw _invalidIfMatch;
    final requestId = request.headers['idempotency-key'];
    if (requestId == null ||
        !TagEditLimits.requestIdPattern.hasMatch(requestId)) {
      throw _invalidIdempotencyKey;
    }
    final Object? decoded;
    try {
      decoded = await _readJsonBody(
        request,
        maxBytes: TagEditLimits.maxPatchBodyBytes,
      );
    } on FormatException {
      throw _invalidTagPatchBody;
    }
    final TagEditPatchRequest patch;
    try {
      patch = TagEditPatchRequest.fromJson(decoded);
    } on TagEditRequestException catch (error) {
      if (error.code == ApiErrorCodes.invalidFields) {
        throw _invalidTagPatchFields;
      }
      if (error.code == ApiErrorCodes.coverInvalid) {
        throw _invalidTagPatchCover;
      }
      throw _invalidTagPatchBody;
    }
    final tagRequest = TagWriteRequest(
      requestId: requestId,
      trackId: trackId,
      baseVersion: baseVersion,
      fields: patch.fields,
      coverAction: switch (patch.cover.mode) {
        TagEditCoverMode.keep => TagCoverAction.keep,
        TagEditCoverMode.remove => TagCoverAction.remove,
        TagEditCoverMode.set => TagCoverAction.set,
      },
      coverStageId: patch.cover.stageId,
    );
    try {
      final result = await _tagWriteService!.apply(tagRequest);
      return _tagSnapshotResponse(200, result.snapshot);
    } on StaleVersionException catch (error) {
      return _jsonResponse(412, <String, Object?>{
        'error': <String, Object?>{
          'code': ApiErrorCodes.preconditionFailed,
          'message':
              'The track changed since it was loaded; reload the current '
              'snapshot.',
        },
        'current': _tagSnapshotJson(error.current),
      });
    } on TagWriteException catch (error) {
      throw _tagHttpFailure(error);
    }
  }

  Future<Response> _handleCoverStage(Request request) async {
    final rawContentType = request.headers['content-type'];
    if (rawContentType == null) throw _unsupportedCoverType;
    final baseMime = rawContentType.split(';').first.trim().toLowerCase();
    if (!TagEditLimits.coverInputMimeTypes.contains(baseMime)) {
      throw _unsupportedCoverType;
    }
    final bytes = await _readBoundedBody(
      request,
      maxBytes: TagEditLimits.maxCoverUploadBytes,
      tooLarge: _coverStageTooLarge,
    );
    try {
      final info = await _tagWriteService!.stageCover(bytes, baseMime);
      return _jsonResponse(
        201,
        CoverStageResponse(
          stageId: info.stageId,
          sha256: info.sha256,
          mime: info.mime,
          sizeBytes: info.sizeBytes,
          expiresAt: info.expiresAt,
        ).toJson(),
      );
    } on TagWriteValidationException catch (error) {
      if (error.code == TagWriteErrorCodes.coverTooLarge) {
        throw const _RequestFailure(
          413,
          ApiErrorCodes.coverTooLarge,
          'The normalized cover exceeds 5 MiB.',
        );
      }
      if (error.code == TagWriteErrorCodes.unsupportedCover) {
        throw _unsupportedCoverType;
      }
      throw const _RequestFailure(
        422,
        ApiErrorCodes.coverInvalid,
        'The cover is invalid.',
      );
    } on TagWriteException catch (error) {
      throw _tagHttpFailure(error);
    }
  }

  Response _tagSnapshotResponse(int status, TrackEditSnapshot snapshot) {
    return _jsonResponse(
      status,
      _tagSnapshotJson(snapshot),
      headers: <String, String>{'etag': '"${snapshot.metadataVersion}"'},
    );
  }

  /// Stable snapshot JSON built through the contract DTO. `fields` always
  /// contains the six editable keys in whitelist order; capabilities expose
  /// the flat encoding status/frame count as a nested `encoding` object. No
  /// path, file name or raw tag value beyond the editable values is included.
  Map<String, Object?> _tagSnapshotJson(TrackEditSnapshot snapshot) {
    final caps = snapshot.capabilities;
    return TagEditSnapshot(
      trackId: snapshot.trackId,
      metadataVersion: snapshot.metadataVersion,
      fields: <String, Object?>{
        for (final field in TagEditLimits.editableFields)
          field: snapshot.fields[field],
      },
      coverSha256: snapshot.coverSha256,
      capabilities: TagEditCapabilities(
        readable: caps.readable,
        writable: caps.writable,
        reason: caps.reason,
        encoding: TagEditEncoding(
          status: caps.encodingStatus,
          suspiciousFrames: caps.encodingSuspiciousFrames,
        ),
        coverWritable: caps.coverWritable,
        coverReason: caps.coverReason,
        playable: caps.playable,
      ),
    ).toJson();
  }

  /// Reads at most [maxBytes] of the request body. Bytes beyond the limit are
  /// drained without being buffered so the client can read the 413 response
  /// and the connection stays reusable.
  Future<Uint8List> _readBoundedBody(
    Request request, {
    required int maxBytes,
    required _RequestFailure tooLarge,
  }) async {
    final builder = BytesBuilder(copy: false);
    var exceeded = false;
    try {
      await for (final chunk in request.read()) {
        if (exceeded) continue;
        if (builder.length + chunk.length > maxBytes) {
          exceeded = true;
          builder.clear();
          continue;
        }
        builder.add(chunk);
      }
    } catch (_) {
      throw const _RequestFailure(
        400,
        ApiErrorCodes.invalidRequest,
        'The request body could not be read.',
      );
    }
    if (exceeded) throw tooLarge;
    return builder.takeBytes();
  }

  /// Maps a tag write service exception to HTTP. Messages are fixed safe
  /// strings and never echo raw field values, cover bytes, paths or stacks.
  _RequestFailure _tagHttpFailure(TagWriteException error) {
    if (error is TagWriteNotFoundException) {
      return const _RequestFailure(
        404,
        ApiErrorCodes.trackNotFound,
        'Track not found.',
      );
    }
    if (error is TagWriteConflictException) {
      final code = _tagConflictCode(error);
      return _RequestFailure(409, code, _tagConflictMessage(code));
    }
    if (error is TagWriteValidationException) {
      final code = _tagValidationCode(error.code);
      return _RequestFailure(422, code, _tagValidationMessage(code));
    }
    if (error is CoverStageExpiredException) {
      return const _RequestFailure(
        410,
        ApiErrorCodes.coverStageExpired,
        'The cover stage is missing or expired; upload the cover again.',
      );
    }
    if (error is TagWriteIoException) {
      if (error.code == TagWriteErrorCodes.diskFull) {
        return const _RequestFailure(
          507,
          ApiErrorCodes.diskFull,
          'Not enough free space to write tags.',
        );
      }
      final code = _tagIoErrorCodes.contains(error.code)
          ? error.code
          : ApiErrorCodes.internalError;
      return _RequestFailure(500, code, 'Tag write failed.');
    }
    return const _RequestFailure(
      500,
      ApiErrorCodes.internalError,
      'An internal error occurred.',
    );
  }

  /// Capability reasons that surface as the 409 error code itself; every
  /// other NOT_WRITABLE conflict keeps the `NOT_WRITABLE` code.
  static String _tagConflictCode(TagWriteConflictException error) {
    final reason = error.reason;
    if (reason != null && _tagCapabilityConflictCodes.contains(reason)) {
      return reason;
    }
    return error.code;
  }

  static String _tagConflictMessage(String code) {
    switch (code) {
      case ApiErrorCodes.requestIdConflict:
        return 'The Idempotency-Key was already used with a different '
            'request.';
      case ApiErrorCodes.trackBusy:
        return 'Another tag write for this track is in progress.';
      case ApiErrorCodes.trackChangedExternally:
        return 'The track file changed outside the library; rescan it '
            'before editing.';
      case ApiErrorCodes.coverStageInUse:
        return 'The cover stage is already in use.';
      case ApiErrorCodes.unsupportedFormat:
        return 'The track format is not supported for tag editing.';
      case ApiErrorCodes.formatNotWritable:
        return 'The track format cannot be written.';
      case ApiErrorCodes.encodingSuspected:
        return 'The track encoding is suspected to be legacy or invalid and '
            'is read-only.';
      case ApiErrorCodes.encodingUnverified:
        return 'The track encoding could not be verified and is read-only.';
      case ApiErrorCodes.sharedFileReadonly:
        return 'The track is read-only because its file is shared.';
      default:
        return 'The track or the requested fields are read-only.';
    }
  }

  static String _tagValidationCode(String code) {
    if (code == TagWriteErrorCodes.coverInvalid) {
      return ApiErrorCodes.coverInvalid;
    }
    if (code == TagWriteErrorCodes.coverTooLarge) {
      return ApiErrorCodes.coverTooLarge;
    }
    if (code == TagWriteErrorCodes.unsupportedCover) {
      return ApiErrorCodes.unsupportedCover;
    }
    return ApiErrorCodes.invalidFields;
  }

  static String _tagValidationMessage(String code) {
    if (code == ApiErrorCodes.coverInvalid) return 'The cover is invalid.';
    if (code == ApiErrorCodes.coverTooLarge) return 'The cover is too large.';
    if (code == ApiErrorCodes.unsupportedCover) {
      return 'The cover type is not supported.';
    }
    return 'One or more fields are invalid.';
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

const _RequestFailure _invalidUploadRequest = _RequestFailure(
  400,
  ApiErrorCodes.invalidRequest,
  'Request body must be a JSON object with requestId, fileName, size and '
  'sha256 fields.',
);

const _RequestFailure _uploadForbiddenRemote = _RequestFailure(
  403,
  ApiErrorCodes.uploadForbiddenRemote,
  'Uploads are only allowed from loopback or private networks.',
);

const _RequestFailure _forbiddenRemote = _RequestFailure(
  403,
  ApiErrorCodes.forbiddenRemote,
  'Tag editing is only allowed from loopback or private networks.',
);

const _RequestFailure _forbiddenDataRemote = _RequestFailure(
  403,
  ApiErrorCodes.forbiddenRemote,
  'Library access is only allowed from loopback or private networks.',
);

const _RequestFailure _invalidLibraryQuery = _RequestFailure(
  400,
  ApiErrorCodes.invalidRequest,
  'Invalid library query parameters.',
);

const _RequestFailure _invalidCursor = _RequestFailure(
  400,
  ApiErrorCodes.invalidCursor,
  'The page cursor is invalid.',
);

const _RequestFailure _invalidCoverSize = _RequestFailure(
  400,
  ApiErrorCodes.invalidRequest,
  'size must be 128, 256 or 512.',
);

const _RequestFailure _coverNotFound = _RequestFailure(
  404,
  ApiErrorCodes.notFound,
  'Cover not found.',
);

const _RequestFailure _invalidPlaylistBody = _RequestFailure(
  400,
  ApiErrorCodes.invalidRequest,
  'Request body must be valid JSON with the expected fields.',
);

const _RequestFailure _invalidPlaylistRequest = _RequestFailure(
  400,
  ApiErrorCodes.invalidRequest,
  'The playlist request is invalid.',
);

const _RequestFailure _playlistNotFound = _RequestFailure(
  404,
  ApiErrorCodes.notFound,
  'Playlist not found.',
);

const _RequestFailure _requestIdConflict = _RequestFailure(
  409,
  ApiErrorCodes.requestIdConflict,
  'The Idempotency-Key was already used with a different request.',
);

const _RequestFailure _internalErrorFailure = _RequestFailure(
  500,
  ApiErrorCodes.internalError,
  'An internal error occurred.',
);

/// A fully materialized response that can be replayed from the idempotency
/// cache without touching the store again.
class _CachedHttpResponse {
  const _CachedHttpResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
  });

  final int statusCode;
  final Map<String, String> headers;
  final List<int> body;

  Response toResponse() {
    final copiedHeaders = Map<String, String>.of(headers);
    if (body.isEmpty) return Response(statusCode, headers: copiedHeaders);
    return Response(statusCode, body: body, headers: copiedHeaders);
  }
}

class _IdempotencyEntry {
  const _IdempotencyEntry({required this.fingerprint, required this.response});

  final String fingerprint;
  final _CachedHttpResponse response;
}

const _RequestFailure _invalidIfMatch = _RequestFailure(
  400,
  ApiErrorCodes.invalidRequest,
  'If-Match must be a quoted positive integer metadata version.',
);

const _RequestFailure _invalidIdempotencyKey = _RequestFailure(
  400,
  ApiErrorCodes.invalidRequest,
  'Idempotency-Key must be 8-64 characters of [A-Za-z0-9_-].',
);

const _RequestFailure _invalidTagPatchBody = _RequestFailure(
  400,
  ApiErrorCodes.invalidRequest,
  'Request body must be a JSON object.',
);

const _RequestFailure _invalidTagPatchFields = _RequestFailure(
  422,
  ApiErrorCodes.invalidFields,
  'One or more fields are invalid.',
);

const _RequestFailure _invalidTagPatchCover = _RequestFailure(
  422,
  ApiErrorCodes.coverInvalid,
  'The cover instruction is invalid.',
);

const _RequestFailure _coverStageTooLarge = _RequestFailure(
  413,
  ApiErrorCodes.coverTooLarge,
  'The cover body exceeds 10 MiB.',
);

const _RequestFailure _unsupportedCoverType = _RequestFailure(
  415,
  ApiErrorCodes.unsupportedCover,
  'Cover must be image/jpeg, image/png or image/webp.',
);

/// Resolves the remote peer address used by the upload allow-list. Tests can
/// inject a resolver; the default reads shelf_io's connection info.
typedef UploadRemoteAddressResolver =
    InternetAddress? Function(Request request);

InternetAddress? defaultUploadRemoteAddressResolver(Request request) {
  final info = request.context['shelf.io.connection_info'];
  if (info is HttpConnectionInfo) {
    try {
      return info.remoteAddress;
    } catch (_) {
      return null;
    }
  }
  return null;
}

/// Whether [address] is loopback, private (RFC 1918 / fc00::/7) or link-local
/// (169.254/16 / fe80::/10). IPv4-mapped IPv6 addresses are classified by
/// their embedded IPv4 bytes. Everything else is rejected.
bool isAllowedUploadRemoteAddress(InternetAddress address) {
  final raw = address.rawAddress;
  if (raw.length == 4) return _isAllowedIpv4(raw[0], raw[1], raw[2], raw[3]);
  if (raw.length != 16) return false;
  var mapped = true;
  for (var i = 0; i < 10; i++) {
    if (raw[i] != 0) {
      mapped = false;
      break;
    }
  }
  if (mapped && raw[10] == 0xff && raw[11] == 0xff) {
    return _isAllowedIpv4(raw[12], raw[13], raw[14], raw[15]);
  }
  var loopback = true;
  for (var i = 0; i < 15; i++) {
    if (raw[i] != 0) {
      loopback = false;
      break;
    }
  }
  if (loopback && raw[15] == 1) return true;
  if ((raw[0] & 0xfe) == 0xfc) return true;
  if (raw[0] == 0xfe && (raw[1] & 0xc0) == 0x80) return true;
  return false;
}

bool _isAllowedIpv4(int a, int b, int c, int d) {
  if (a == 127) return true;
  if (a == 10) return true;
  if (a == 172 && b >= 16 && b <= 31) return true;
  if (a == 192 && b == 168) return true;
  if (a == 169 && b == 254) return true;
  return false;
}
