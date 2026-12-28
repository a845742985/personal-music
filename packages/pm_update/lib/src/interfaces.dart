import 'dart:async';

/// Wall-clock source. Injected for deterministic tests; values are normalised
/// to UTC by the controller before being stored or compared.
typedef UpdateClock = DateTime Function();

/// One HTTP response as returned by an injected [UpdateTransport].
final class UpdateHttpResponse {
  const UpdateHttpResponse({
    required this.statusCode,
    required this.body,
    this.headers = const <String, String>{},
  });

  /// HTTP status code.
  final int statusCode;

  /// Response body decoded as text (UTF-8 expected).
  final String body;

  /// Response headers; names are matched case-insensitively by the core.
  final Map<String, String> headers;
}

/// Minimal HTTP abstraction owned by the host application.
///
/// The core calls [fetch] only with UpdatePolicy.apiUrl and the controller's
/// configured timeout (default UpdatePolicy.requestTimeout = 8 s). The host
/// MUST:
/// - use HTTPS and request exactly UpdatePolicy.apiUrl (no mirror, no other
///   host);
/// - disable HTTP redirect following (`followRedirects = false` for
///   `dart:io`), or reject any redirect / final URI that differs from that
///   fixed URL. The core maps every non-200 response (including 3xx) to
///   `failed/unexpectedHttpStatus` and never follows a remote URL;
/// - set a GitHub-friendly `User-Agent` (app name, version, platform) and
///   `Accept: application/vnd.github+json`;
/// - never send credentials, cookies, library data or device identifiers;
/// - return all response headers and the body decoded as text.
///
/// It may throw [TimeoutException] or any network exception; the core retries
/// at most once for thrown exceptions and for HTTP 5xx responses.
abstract interface class UpdateTransport {
  /// Performs a GET for [url] and completes within [timeout].
  Future<UpdateHttpResponse> fetch(String url, {required Duration timeout});
}

/// A pending delay that can be cancelled.
abstract interface class UpdateDelay {
  /// Completes when the delay elapses or when [cancel] is called.
  Future<void> get done;

  /// Cancels the pending delay and completes [done]. Idempotent.
  void cancel();
}

/// Injectable delay provider used for the ~15 second startup wait.
///
/// The returned handle is cancelled by `UpdateController.dispose()` so a
/// disposed controller leaves no pending startup timer behind.
abstract interface class UpdateDelayer {
  /// Starts a delay of [duration] and returns a cancellable handle.
  UpdateDelay delay(Duration duration);
}

/// Default delayer backed by [Timer]; cancelling releases the timer.
final class SystemUpdateDelayer implements UpdateDelayer {
  /// Creates the system delayer.
  const SystemUpdateDelayer();

  @override
  UpdateDelay delay(Duration duration) => _SystemUpdateDelay(duration);
}

final class _SystemUpdateDelay implements UpdateDelay {
  _SystemUpdateDelay(Duration duration) {
    _timer = Timer(duration, _finish);
  }

  final Completer<void> _completer = Completer<void>();
  late final Timer _timer;
  bool _finished = false;

  @override
  Future<void> get done => _completer.future;

  @override
  void cancel() {
    if (_finished) {
      return;
    }
    _finished = true;
    _timer.cancel();
    _completer.complete();
  }

  void _finish() {
    if (_finished) {
      return;
    }
    _finished = true;
    _completer.complete();
  }
}

/// Persistence port for the serialized controller state.
///
/// [load] returns previously saved JSON (or `null` when nothing is stored).
/// [save] persists the complete JSON document. Both are best-effort from the
/// controller's point of view: throws are swallowed so a prefs failure never
/// breaks an update check.
abstract interface class UpdatePrefsStore {
  /// Loads the saved JSON document, or `null` when absent.
  Future<String?> load();

  /// Saves the complete JSON document.
  Future<void> save(String data);
}
