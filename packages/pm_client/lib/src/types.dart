import 'dart:typed_data';

import 'package:pm_contract/pm_contract.dart';

/// Error codes produced by `PcClient` itself, as opposed to codes returned
/// by the PC service inside an `ApiErrorEnvelope`.
abstract final class PcClientErrorCodes {
  /// The request could not reach the service, timed out or was interrupted.
  static const String networkError = 'NETWORK_ERROR';

  /// The response was not valid JSON, did not match the contract shape or
  /// was an error response without a valid error envelope.
  static const String invalidResponse = 'INVALID_RESPONSE';

  /// A method was called after `PcClient.close`.
  static const String clientClosed = 'CLIENT_CLOSED';
}

/// Error thrown by every `PcClient` method that fails.
///
/// [message] is either the fixed safe message of the service's error
/// envelope or a fixed client-side message. It never contains the pairing
/// token, the base URI or credentials embedded in a base URI.
class PcClientException implements Exception {
  const PcClientException({
    this.statusCode,
    required this.code,
    required this.message,
    this.currentPlaylist,
  });

  /// HTTP status code of the response, or `null` when no HTTP response was
  /// received (network failure, timeout, closed client).
  final int? statusCode;

  /// Stable machine-readable error code: one of [PcClientErrorCodes] or an
  /// error code from the service's error envelope (for example
  /// `UNAUTHORIZED`, `INVALID_CURSOR` or `PRECONDITION_FAILED`).
  final String code;

  /// Human-readable safe message.
  final String message;

  /// Latest playlist detail returned with a `412 PRECONDITION_FAILED`
  /// response, when the service included a valid `current` snapshot.
  final PlaylistDetailDto? currentPlaylist;

  @override
  String toString() {
    final status = statusCode == null ? '' : '$statusCode ';
    return 'PcClientException($status$code): $message';
  }
}

/// Cover bytes and metadata returned by `PcClient.getCover`.
class PcCover {
  const PcCover({
    required this.bytes,
    required this.mimeType,
    required this.etag,
  });

  /// Raw image bytes; never re-encoded, resized or buffered twice.
  final Uint8List bytes;

  /// Value of the response `Content-Type` header (non-empty).
  final String mimeType;

  /// Value of the response `ETag` header (strong validator, non-empty).
  final String etag;
}

/// Opened production stream returned by `PcClient.openStream`.
///
/// The response body is not buffered. The caller owns [body] and must
/// either consume it to completion or cancel its subscription; otherwise
/// the underlying HTTP connection stays occupied. `PcClient.close`
/// force-closes the underlying client and aborts any body still open.
class PcStreamResponse {
  const PcStreamResponse({
    required this.statusCode,
    required this.contentLength,
    required this.contentType,
    required this.etag,
    required this.contentRange,
    required this.body,
  });

  /// `200` (full stream) or `206` (partial content for a Range request).
  final int statusCode;

  /// `Content-Length` header when present and non-negative.
  final int? contentLength;

  /// `Content-Type` header value when present.
  final String? contentType;

  /// `ETag` header value when present.
  final String? etag;

  /// `Content-Range` header value when present (206 responses).
  final String? contentRange;

  /// Response body chunks. For a `HEAD` request this is an empty stream.
  /// Errors while consuming it are reported as [PcClientException] with
  /// code [PcClientErrorCodes.networkError].
  final Stream<List<int>> body;
}
