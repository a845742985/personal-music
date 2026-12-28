import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pm_contract/pm_contract.dart';

import 'types.dart';

/// Pure Dart HTTP client for the personal-music PC core service.
///
/// The client speaks the `s3-02` contract from `pm_contract`: pairing,
/// library queries, albums, covers, playlists and the production stream.
/// It uses `dart:io` [HttpClient] directly and never depends on Flutter,
/// shelf or `pc_core`.
///
/// * The bearer token lives in memory only; it is set with [setToken] or
///   the constructor and is never added to exception messages or logs.
/// * Failed requests throw [PcClientException]. Network failures and
///   timeouts use [PcClientErrorCodes.networkError]; malformed responses
///   use [PcClientErrorCodes.invalidResponse]; error responses from the
///   service keep the status code and the envelope's safe message.
/// * `getTrack`, `getCover` and `getPlaylist` return `null` for not-found
///   responses instead of throwing; every other non-success response
///   throws.
/// * Redirects are not followed; a 3xx response is an error. Binary
///   requests (covers and streams) send `Accept-Encoding: identity` and
///   return the bytes as sent by the service.
/// * [close] force-closes the underlying [HttpClient], including an
///   injected one, and is idempotent.
class PcClient {
  /// Creates a client for the PC service at [baseUri].
  ///
  /// [baseUri] must use `http` or `https`, have a non-empty host and carry
  /// no query or fragment; an optional base path (for example `/pm`) is
  /// kept as a prefix for every request path. [token] is the optional
  /// bearer token for authenticated endpoints. [timeout] bounds the time
  /// until a buffered response has been read completely (for [openStream]:
  /// until the response headers have arrived) and defaults to 15 seconds.
  /// [httpClient] can be injected for tests or custom transport settings;
  /// the client takes ownership of it and closes it in [close].
  PcClient({
    required this.baseUri,
    String? token,
    this.timeout = const Duration(seconds: 15),
    HttpClient? httpClient,
  }) : _httpClient = httpClient ?? HttpClient() {
    // The constructor takes ownership of the HttpClient (created or injected).
    // If validation fails there is no PcClient to close it later, so close it
    // here instead of leaking sockets/resources.
    try {
      _validateBaseUri(baseUri);
      if (token != null) setToken(token);
    } catch (_) {
      _httpClient.close(force: true);
      rethrow;
    }
  }

  /// Base URI of the PC service, for example `http://127.0.0.1:8765`.
  final Uri baseUri;

  /// Request timeout; see the constructor for the exact semantics.
  final Duration timeout;

  final HttpClient _httpClient;
  String? _token;
  bool _closed = false;

  static final RegExp _tokenPattern = RegExp(r'^[A-Za-z0-9._~+/=-]+$');

  /// Replaces the in-memory bearer token used for subsequent requests.
  ///
  /// `null` or an empty string clears the token. The token is kept in
  /// memory only and is never included in exceptions or logs. Values with
  /// whitespace, control characters or other non-token characters are
  /// rejected with an [ArgumentError] that does not echo the token.
  void setToken(String? token) {
    if (token == null || token.isEmpty) {
      _token = null;
      return;
    }
    if (!_tokenPattern.hasMatch(token)) {
      throw ArgumentError(
        'token must contain only visible ASCII token characters '
        '(no whitespace or control characters).',
      );
    }
    _token = token;
  }

  /// Closes the client and force-closes the underlying [HttpClient].
  ///
  /// This includes an injected `httpClient`: do not share it with other
  /// users after closing this client. The token is cleared. The call is
  /// idempotent; afterwards every request method throws a
  /// [PcClientException] with code [PcClientErrorCodes.clientClosed].
  void close() {
    if (_closed) return;
    _closed = true;
    _token = null;
    _httpClient.close(force: true);
  }

  /// Reads `GET /api/info` and returns the service metadata and capabilities.
  Future<ServerInfo> fetchInfo() async {
    final raw = await _send(method: 'GET', apiPath: ApiPaths.info);
    final decoded = _successJson(raw);
    return _parseDto(raw.statusCode, () => ServerInfo.fromJson(decoded));
  }

  /// Exchanges [pin] and [deviceName] for a bearer token at `POST /api/pair`.
  ///
  /// The returned token is **not** stored automatically; call [setToken]
  /// with `response.token` when it should be used for later requests.
  Future<PairResponse> pair({
    required String pin,
    required String deviceName,
  }) async {
    final raw = await _send(
      method: 'POST',
      apiPath: ApiPaths.pair,
      jsonBody: PairRequest(pin: pin, deviceName: deviceName).toJson(),
    );
    final decoded = _successJson(raw);
    return _parseDto(raw.statusCode, () => PairResponse.fromJson(decoded));
  }

  /// Queries one keyset page of library tracks at `GET /api/library/tracks`.
  ///
  /// Only non-null arguments are sent as query parameters. The service
  /// applies the defaults, clamps `limit` to 1..200 and resolves `locate`
  /// before `cursor`/`backward`; invalid values are reported by the service
  /// as [PcClientException] (for example `INVALID_CURSOR` for a bad cursor).
  Future<TrackPageDto> queryTracks({
    String? search,
    LibrarySortField? sort,
    LibrarySortDirection? direction,
    int? limit,
    String? cursor,
    bool? backward,
    String? locate,
  }) async {
    final query = <String, String>{
      'search': ?search,
      if (sort != null) 'sort': sort.wireName,
      if (direction != null) 'direction': direction.wireName,
      if (limit != null) 'limit': '$limit',
      'cursor': ?cursor,
      if (backward != null) 'backward': '$backward',
      'locate': ?locate,
    };
    final raw = await _send(
      method: 'GET',
      apiPath: ApiPaths.libraryTracks,
      query: query,
    );
    final decoded = _successJson(raw);
    return _parseDto(raw.statusCode, () => TrackPageDto.fromJson(decoded));
  }

  /// Reads one track at `GET /api/library/tracks/<trackId>`.
  ///
  /// Returns `null` only when the service answers `404` with error code
  /// `TRACK_NOT_FOUND`. Any other non-success response (including another
  /// 404 code or a malformed error body) throws [PcClientException].
  Future<TrackDto?> getTrack(String trackId) async {
    final raw = await _send(
      method: 'GET',
      apiPath: ApiPaths.libraryTrack(trackId),
    );
    if (raw.statusCode == HttpStatus.notFound) {
      final error = _exceptionFromErrorResponse(raw);
      if (error.code == ApiErrorCodes.trackNotFound) return null;
      throw error;
    }
    final decoded = _successJson(raw);
    return _parseDto(raw.statusCode, () => TrackDto.fromJson(decoded));
  }

  /// Lists every album group at `GET /api/library/albums` (not paginated).
  Future<List<AlbumDto>> listAlbums() async {
    final raw = await _send(method: 'GET', apiPath: ApiPaths.libraryAlbums);
    final decoded = _successJson(raw);
    return _parseDto(raw.statusCode, () {
      if (decoded is! Map<String, Object?>) {
        throw const FormatException('albums response must be an object.');
      }
      final albums = decoded['albums'];
      if (albums is! List<Object?>) {
        throw const FormatException('albums must be an array.');
      }
      return List<AlbumDto>.unmodifiable(
        albums.map((item) => AlbumDto.fromJson(item)),
      );
    });
  }

  /// Downloads the cover image of [trackId] at
  /// `GET /api/library/tracks/<trackId>/cover`, optionally for one variant
  /// [size] (the service accepts 128, 256 or 512 and falls back to the
  /// original cover).
  ///
  /// Returns `null` for an HTTP `404` (unknown track, no cover or an
  /// unreadable cover). Any other non-success response throws
  /// [PcClientException]. A successful response without a non-empty
  /// `Content-Type` or `ETag` header is reported as `INVALID_RESPONSE`.
  Future<PcCover?> getCover(String trackId, {int? size}) async {
    final raw = await _send(
      method: 'GET',
      apiPath: ApiPaths.libraryTrackCover(trackId),
      query: size == null ? null : <String, String>{'size': '$size'},
      binary: true,
    );
    if (raw.statusCode == HttpStatus.notFound) return null;
    if (raw.statusCode < 200 || raw.statusCode >= 300) {
      throw _exceptionFromErrorResponse(raw);
    }
    final mimeType = _trimmedHeader(raw.headers, HttpHeaders.contentTypeHeader);
    final etag = _trimmedHeader(raw.headers, HttpHeaders.etagHeader);
    if (mimeType == null || etag == null) {
      throw _invalidResponse(
        raw.statusCode,
        'The server returned a malformed cover response.',
      );
    }
    return PcCover(bytes: raw.body, mimeType: mimeType, etag: etag);
  }

  /// Lists every playlist summary at `GET /api/playlists` in creation order.
  Future<List<PlaylistSummaryDto>> listPlaylists() async {
    final raw = await _send(method: 'GET', apiPath: ApiPaths.playlists);
    final decoded = _successJson(raw);
    return _parseDto(raw.statusCode, () {
      if (decoded is! Map<String, Object?>) {
        throw const FormatException('playlists response must be an object.');
      }
      final playlists = decoded['playlists'];
      if (playlists is! List<Object?>) {
        throw const FormatException('playlists must be an array.');
      }
      return List<PlaylistSummaryDto>.unmodifiable(
        playlists.map((item) => PlaylistSummaryDto.fromJson(item)),
      );
    });
  }

  /// Reads one playlist detail at `GET /api/playlists/<playlistId>`.
  ///
  /// Returns `null` for an HTTP `404`; any other non-success response
  /// throws [PcClientException].
  Future<PlaylistDetailDto?> getPlaylist(String playlistId) async {
    final raw = await _send(
      method: 'GET',
      apiPath: ApiPaths.playlist(playlistId),
    );
    if (raw.statusCode == HttpStatus.notFound) return null;
    final decoded = _successJson(raw);
    return _parseDto(raw.statusCode, () => PlaylistDetailDto.fromJson(decoded));
  }

  /// Creates a playlist at `POST /api/playlists`.
  ///
  /// [idempotencyKey] is sent as the `Idempotency-Key` header (required by
  /// the service; 8-64 characters of `[A-Za-z0-9_-]`). Retrying with the
  /// same key and the same payload replays the first successful result;
  /// reusing the key with a different payload raises `409
  /// REQUEST_ID_CONFLICT` as a [PcClientException].
  Future<PlaylistDetailDto> createPlaylist({
    required String idempotencyKey,
    required String name,
    String? description,
    List<String>? trackIds,
  }) async {
    final raw = await _send(
      method: 'POST',
      apiPath: ApiPaths.playlists,
      headers: <String, String>{'Idempotency-Key': idempotencyKey},
      jsonBody: PlaylistCreateRequest(
        name: name,
        description: description,
        trackIds: trackIds,
      ).toJson(),
    );
    final decoded = _successJson(raw);
    return _parseDto(raw.statusCode, () => PlaylistDetailDto.fromJson(decoded));
  }

  /// Updates name and description at `PATCH /api/playlists/<playlistId>`.
  ///
  /// Sends `Idempotency-Key` and `If-Match: "<expectedVersion>"`. On `412`
  /// `PRECONDITION_FAILED` the thrown [PcClientException] carries the latest
  /// playlist in [PcClientException.currentPlaylist] when the service
  /// included a valid `current` snapshot.
  Future<PlaylistDetailDto> updatePlaylist({
    required String playlistId,
    required String idempotencyKey,
    required int expectedVersion,
    required String name,
    required String description,
  }) async {
    final raw = await _send(
      method: 'PATCH',
      apiPath: ApiPaths.playlist(playlistId),
      headers: <String, String>{
        'Idempotency-Key': idempotencyKey,
        HttpHeaders.ifMatchHeader: _ifMatch(expectedVersion),
      },
      jsonBody: PlaylistUpdateRequest(
        name: name,
        description: description,
      ).toJson(),
    );
    final decoded = _successJson(raw);
    return _parseDto(raw.statusCode, () => PlaylistDetailDto.fromJson(decoded));
  }

  /// Deletes a playlist at `DELETE /api/playlists/<playlistId>`.
  ///
  /// Sends `If-Match: "<expectedVersion>"` (no `Idempotency-Key`; the
  /// service does not require one for DELETE). A `204` (or any other 2xx)
  /// completes normally; `412` throws a [PcClientException] that carries
  /// [PcClientException.currentPlaylist] when present.
  Future<void> deletePlaylist({
    required String playlistId,
    required int expectedVersion,
  }) async {
    final raw = await _send(
      method: 'DELETE',
      apiPath: ApiPaths.playlist(playlistId),
      headers: <String, String>{
        HttpHeaders.ifMatchHeader: _ifMatch(expectedVersion),
      },
    );
    if (raw.statusCode < 200 || raw.statusCode >= 300) {
      throw _exceptionFromErrorResponse(raw);
    }
  }

  /// Appends tracks at `POST /api/playlists/<playlistId>/items`.
  ///
  /// Sends `Idempotency-Key` and `If-Match: "<expectedVersion>"` with the
  /// JSON body `{trackIds: [...]}`. Order and duplicates are sent as given;
  /// the service deduplicates and only appends.
  Future<PlaylistDetailDto> addPlaylistTracks({
    required String playlistId,
    required String idempotencyKey,
    required int expectedVersion,
    required List<String> trackIds,
  }) async {
    return _writePlaylistItems(
      apiPath: ApiPaths.playlistItems(playlistId),
      idempotencyKey: idempotencyKey,
      expectedVersion: expectedVersion,
      trackIds: trackIds,
    );
  }

  /// Removes tracks at `POST /api/playlists/<playlistId>/items/remove`.
  ///
  /// Sends `Idempotency-Key` and `If-Match: "<expectedVersion>"` with the
  /// JSON body `{trackIds: [...]}`. Ids that are unknown or not in the
  /// playlist are ignored by the service.
  Future<PlaylistDetailDto> removePlaylistTracks({
    required String playlistId,
    required String idempotencyKey,
    required int expectedVersion,
    required List<String> trackIds,
  }) async {
    return _writePlaylistItems(
      apiPath: ApiPaths.playlistItemsRemove(playlistId),
      idempotencyKey: idempotencyKey,
      expectedVersion: expectedVersion,
      trackIds: trackIds,
    );
  }

  /// Opens the production audio stream at `GET /api/stream/<trackId>`.
  ///
  /// Sends `GET` (or `HEAD` when [head] is true) with an optional single
  /// byte range: `rangeStart` only sends `Range: bytes=<start>-`, both
  /// bounds send `Range: bytes=<start>-<end>` (inclusive). `rangeEnd`
  /// without `rangeStart`, negative bounds and `rangeEnd < rangeStart` throw
  /// an [ArgumentError] before any request is made.
  ///
  /// The returned [PcStreamResponse.body] is the live response stream and is
  /// **not** buffered: the caller must consume it to completion or cancel
  /// its subscription. [timeout] only bounds opening the response (connect
  /// and response headers, plus reading the empty HEAD response); it does
  /// not limit how long consuming the body may take. A `HEAD` response
  /// returns an empty body stream.
  ///
  /// Only `200` and `206` are successful. Any other status (including `404`
  /// `TRACK_NOT_FOUND` and `416` `RANGE_NOT_SATISFIABLE`) reads and cleans
  /// up the error response, then throws [PcClientException]. Errors while
  /// consuming a successfully opened body surface as [PcClientException]
  /// with code [PcClientErrorCodes.networkError].
  Future<PcStreamResponse> openStream(
    String trackId, {
    int? rangeStart,
    int? rangeEnd,
    bool head = false,
  }) async {
    final rangeHeader = _rangeHeader(rangeStart, rangeEnd);
    _ensureOpen();
    final stopwatch = Stopwatch()..start();
    final token = _token;
    final uri = _buildUri(ApiPaths.stream(trackId));
    try {
      final request = await _openRequest(
        method: head ? 'HEAD' : 'GET',
        uri: uri,
        token: token,
        stopwatch: stopwatch,
        accept: '*/*',
        identityEncoding: true,
        extraHeaders: rangeHeader == null
            ? const <String, String>{}
            : <String, String>{HttpHeaders.rangeHeader: rangeHeader},
      );
      final response = await _closeRequest(request, stopwatch);
      final statusCode = response.statusCode;
      if (statusCode == HttpStatus.ok ||
          statusCode == HttpStatus.partialContent) {
        final contentLength = _contentLength(response.headers);
        final contentType = _trimmedHeader(
          response.headers,
          HttpHeaders.contentTypeHeader,
        );
        final etag = _trimmedHeader(response.headers, HttpHeaders.etagHeader);
        final contentRange = _trimmedHeader(
          response.headers,
          HttpHeaders.contentRangeHeader,
        );
        final Stream<List<int>> body;
        if (head) {
          // A HEAD response has no body. Consume it (it is empty) so the
          // connection is released before returning to the caller.
          await _readResponseBody(response, _remaining(stopwatch));
          body = const Stream<List<int>>.empty();
        } else {
          body = _mapBodyErrors(response);
        }
        return PcStreamResponse(
          statusCode: statusCode,
          contentLength: contentLength,
          contentType: contentType,
          etag: etag,
          contentRange: contentRange,
          body: body,
        );
      }
      // Error response: read the whole body (which also cleans up the
      // response and releases the connection) before throwing.
      final errorBody = await _readResponseBody(
        response,
        _remaining(stopwatch),
      );
      throw _exceptionFromErrorResponse(
        _BufferedResponse(
          statusCode: statusCode,
          headers: response.headers,
          body: errorBody,
        ),
      );
    } on PcClientException {
      rethrow;
    } on TimeoutException {
      throw const PcClientException(
        code: PcClientErrorCodes.networkError,
        message: 'The request timed out.',
      );
    } on IOException {
      throw const PcClientException(
        code: PcClientErrorCodes.networkError,
        message: 'The request failed due to a network error.',
      );
    } on StateError {
      throw const PcClientException(
        code: PcClientErrorCodes.networkError,
        message: 'The request failed due to a network error.',
      );
    }
  }

  Future<PlaylistDetailDto> _writePlaylistItems({
    required String apiPath,
    required String idempotencyKey,
    required int expectedVersion,
    required List<String> trackIds,
  }) async {
    final raw = await _send(
      method: 'POST',
      apiPath: apiPath,
      headers: <String, String>{
        'Idempotency-Key': idempotencyKey,
        HttpHeaders.ifMatchHeader: _ifMatch(expectedVersion),
      },
      jsonBody: PlaylistItemsRequest(trackIds: trackIds).toJson(),
    );
    final decoded = _successJson(raw);
    return _parseDto(raw.statusCode, () => PlaylistDetailDto.fromJson(decoded));
  }

  Future<_BufferedResponse> _send({
    required String method,
    required String apiPath,
    Map<String, String>? query,
    Map<String, String>? headers,
    Object? jsonBody,
    bool binary = false,
  }) async {
    _ensureOpen();
    final uri = _buildUri(apiPath, query: query);
    final stopwatch = Stopwatch()..start();
    final token = _token;
    try {
      final request = await _openRequest(
        method: method,
        uri: uri,
        token: token,
        stopwatch: stopwatch,
        accept: binary ? '*/*' : 'application/json',
        identityEncoding: binary,
        extraHeaders: headers ?? const <String, String>{},
      );
      if (jsonBody != null) {
        final bytes = utf8.encode(jsonEncode(jsonBody));
        request.headers.contentType = ContentType.json;
        request.contentLength = bytes.length;
        request.add(bytes);
      }
      final response = await _closeRequest(request, stopwatch);
      final body = await _readResponseBody(response, _remaining(stopwatch));
      return _BufferedResponse(
        statusCode: response.statusCode,
        headers: response.headers,
        body: body,
      );
    } on PcClientException {
      rethrow;
    } on TimeoutException {
      throw const PcClientException(
        code: PcClientErrorCodes.networkError,
        message: 'The request timed out.',
      );
    } on IOException {
      throw const PcClientException(
        code: PcClientErrorCodes.networkError,
        message: 'The request failed due to a network error.',
      );
    } on StateError {
      throw const PcClientException(
        code: PcClientErrorCodes.networkError,
        message: 'The request failed due to a network error.',
      );
    }
  }

  Future<HttpClientRequest> _openRequest({
    required String method,
    required Uri uri,
    required String? token,
    required Stopwatch stopwatch,
    required String accept,
    required bool identityEncoding,
    required Map<String, String> extraHeaders,
  }) async {
    final openFuture = _httpClient.openUrl(method, uri);
    final HttpClientRequest request;
    try {
      request = await openFuture.timeout(_remaining(stopwatch));
    } on TimeoutException {
      // The request may still be created after the deadline; abort it as
      // soon as it exists so no connection is left behind.
      unawaited(
        openFuture.then<void>(
          (lateRequest) => lateRequest.abort(),
          onError: (Object _) {},
        ),
      );
      rethrow;
    }
    try {
      request.followRedirects = false;
      if (identityEncoding) {
        request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      }
      request.headers.set(HttpHeaders.acceptHeader, accept);
      if (token != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      extraHeaders.forEach(request.headers.set);
      return request;
    } catch (_) {
      request.abort();
      rethrow;
    }
  }

  Future<HttpClientResponse> _closeRequest(
    HttpClientRequest request,
    Stopwatch stopwatch,
  ) async {
    try {
      return await request.close().timeout(_remaining(stopwatch));
    } on TimeoutException {
      request.abort();
      rethrow;
    }
  }

  /// Reads a whole response body, enforcing [limit] as a total deadline.
  ///
  /// On timeout or error the response subscription is cancelled so the
  /// underlying connection is released or closed.
  Future<Uint8List> _readResponseBody(
    HttpClientResponse response,
    Duration limit,
  ) {
    final completer = Completer<Uint8List>();
    final builder = BytesBuilder(copy: false);
    final StreamSubscription<List<int>> subscription;
    Timer? timer;
    subscription = response.listen(
      builder.add,
      onDone: () {
        timer?.cancel();
        if (!completer.isCompleted) {
          completer.complete(builder.takeBytes());
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        timer?.cancel();
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
      cancelOnError: true,
    );
    timer = Timer(limit, () {
      unawaited(subscription.cancel().catchError((Object _) {}));
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('The request timed out.', timeout),
        );
      }
    });
    return completer.future;
  }

  Stream<List<int>> _mapBodyErrors(Stream<List<int>> source) async* {
    try {
      await for (final chunk in source) {
        yield chunk;
      }
    } catch (_) {
      throw const PcClientException(
        code: PcClientErrorCodes.networkError,
        message: 'The response stream was interrupted.',
      );
    }
  }

  Object? _successJson(_BufferedResponse raw) {
    if (raw.statusCode < 200 || raw.statusCode >= 300) {
      throw _exceptionFromErrorResponse(raw);
    }
    try {
      return jsonDecode(utf8.decode(raw.body));
    } on FormatException {
      throw _invalidResponse(
        raw.statusCode,
        'The server returned a malformed response.',
      );
    }
  }

  T _parseDto<T>(int statusCode, T Function() parse) {
    try {
      return parse();
    } on FormatException {
      throw _invalidResponse(
        statusCode,
        'The server returned a malformed response.',
      );
    }
  }

  PcClientException _exceptionFromErrorResponse(_BufferedResponse raw) {
    final statusCode = raw.statusCode;
    PcClientException malformed() => _invalidResponse(
      statusCode,
      'The server returned a malformed error response.',
    );
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(raw.body));
    } on FormatException {
      return malformed();
    }
    if (decoded is! Map<String, Object?>) return malformed();
    try {
      final envelope = ApiErrorEnvelope.fromJson(decoded);
      PlaylistDetailDto? currentPlaylist;
      if (statusCode == HttpStatus.preconditionFailed) {
        final rawCurrent = decoded['current'];
        if (rawCurrent != null) {
          currentPlaylist = PlaylistDetailDto.fromJson(rawCurrent);
        }
      }
      return PcClientException(
        statusCode: statusCode,
        code: envelope.code,
        message: envelope.message,
        currentPlaylist: currentPlaylist,
      );
    } on FormatException {
      return malformed();
    }
  }

  PcClientException _invalidResponse(int statusCode, String message) {
    return PcClientException(
      statusCode: statusCode,
      code: PcClientErrorCodes.invalidResponse,
      message: message,
    );
  }

  void _ensureOpen() {
    if (_closed) {
      throw const PcClientException(
        code: PcClientErrorCodes.clientClosed,
        message: 'The client is closed.',
      );
    }
  }

  Uri _buildUri(String apiPath, {Map<String, String>? query}) {
    if (!apiPath.startsWith('/')) {
      throw ArgumentError('API paths must start with "/".');
    }
    final baseSegments = baseUri.pathSegments.toList();
    while (baseSegments.isNotEmpty && baseSegments.last.isEmpty) {
      baseSegments.removeLast();
    }
    final apiSegments = <String>[];
    for (final rawSegment in apiPath.substring(1).split('/')) {
      final segment = Uri.decodeComponent(rawSegment);
      // A '.' or '..' id would be normalized away by Uri and could reach a
      // different endpoint; reject it before any request is made.
      if (segment == '.' || segment == '..') {
        throw ArgumentError('Resource ids must not be "." or "..".');
      }
      apiSegments.add(segment);
    }
    return baseUri.replace(
      pathSegments: <String>[...baseSegments, ...apiSegments],
      queryParameters: (query == null || query.isEmpty) ? null : query,
    );
  }

  Duration _remaining(Stopwatch stopwatch) {
    final left = timeout - stopwatch.elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  static void _validateBaseUri(Uri baseUri) {
    final scheme = baseUri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      throw ArgumentError('baseUri must use the http or https scheme.');
    }
    if (baseUri.host.isEmpty) {
      throw ArgumentError('baseUri must have a non-empty host.');
    }
    if (baseUri.hasQuery) {
      throw ArgumentError('baseUri must not contain a query.');
    }
    if (baseUri.hasFragment) {
      throw ArgumentError('baseUri must not contain a fragment.');
    }
  }

  static String _ifMatch(int expectedVersion) => '"$expectedVersion"';

  static String? _rangeHeader(int? rangeStart, int? rangeEnd) {
    if (rangeStart == null) {
      if (rangeEnd != null) {
        throw ArgumentError('rangeEnd requires rangeStart.');
      }
      return null;
    }
    if (rangeStart < 0) {
      throw ArgumentError('rangeStart must not be negative.');
    }
    if (rangeEnd == null) return 'bytes=$rangeStart-';
    if (rangeEnd < 0) {
      throw ArgumentError('rangeEnd must not be negative.');
    }
    if (rangeEnd < rangeStart) {
      throw ArgumentError('rangeEnd must not be less than rangeStart.');
    }
    return 'bytes=$rangeStart-$rangeEnd';
  }

  static String? _trimmedHeader(HttpHeaders headers, String name) {
    final value = headers.value(name)?.trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  static int? _contentLength(HttpHeaders headers) {
    final raw = headers.value(HttpHeaders.contentLengthHeader);
    if (raw == null) return null;
    final parsed = int.tryParse(raw.trim());
    return (parsed == null || parsed < 0) ? null : parsed;
  }
}

class _BufferedResponse {
  const _BufferedResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
  });

  final int statusCode;
  final HttpHeaders headers;
  final Uint8List body;
}
