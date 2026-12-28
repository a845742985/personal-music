import 'package:flutter/foundation.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/upload/upload_ui_helpers.dart';

/// Owns the shell-level startup recovery (`UploadService.recoverAndCleanup`).
///
/// Recovery runs after the library store is open and before any upload task
/// list is shown (the list awaits [settled]). Failures are captured as stable
/// Chinese text instead of being thrown, so playback/library UI never blocks
/// and the settings page can show a visible, retryable error.
class UploadRecoveryController extends ChangeNotifier {
  UploadRecoveryController({required this.run});

  /// Usually `UploadService.recoverAndCleanup`; injectable for tests.
  final Future<UploadCleanupSummary> Function() run;

  bool _started = false;
  bool _running = false;
  bool _hasRun = false;
  bool _succeeded = false;
  String? _error;
  UploadCleanupSummary? _summary;
  int _attempts = 0;
  bool _disposed = false;
  Future<void>? _current;

  /// Whether [start] has been called at least once.
  bool get started => _started;

  /// True while a recovery attempt is in flight.
  bool get running => _running;

  /// True once an attempt has settled (success or failure).
  bool get hasRun => _hasRun;

  /// True when the latest finished attempt succeeded.
  bool get succeeded => _succeeded;

  /// Friendly Chinese error of the latest failed attempt, otherwise null.
  String? get error => _error;

  /// Summary returned by the latest successful attempt.
  UploadCleanupSummary? get summary => _summary;

  /// Number of started attempts (useful as a refresh generation).
  int get attempts => _attempts;

  /// Completes when the current/last attempt settles.
  Future<void> get settled => _current ?? Future<void>.value();

  /// Starts recovery once; later calls return the same run. A failed run is
  /// not restarted automatically — call [retry] from the UI.
  Future<void> start() {
    if (_started) return settled;
    return _launch();
  }

  /// Runs recovery again after a failure (or on explicit user request).
  Future<void> retry() {
    if (_running) return settled;
    return _launch();
  }

  Future<void> _launch() {
    _started = true;
    _running = true;
    _succeeded = false;
    _error = null;
    _attempts++;
    _notify();
    final future = _execute();
    _current = future;
    return future;
  }

  Future<void> _execute() async {
    try {
      final result = await run();
      _summary = result;
      _succeeded = true;
      _error = null;
    } catch (error) {
      _succeeded = false;
      _error = describeUploadActionError(error);
    } finally {
      _running = false;
      _hasRun = true;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
