import 'dart:async';
import 'dart:convert';

import 'interfaces.dart';
import 'models.dart';
import 'policy.dart';
import 'release_asset.dart';
import 'release_parse.dart';
import 'semver.dart';

/// Pure Dart state core for the GitHub Releases update check shared by PC/App.
///
/// The controller owns no HTTP implementation, no timers beyond the injected
/// [UpdateDelayer] and no UI. Hosts inject a transport, optional persistence
/// (`UpdatePrefsStore`), a clock and a delayer. State is exposed as immutable
/// [UpdateState] snapshots and change notifications via [addListener].
///
/// Policy summary (PRD §3.8):
/// - Nothing is requested automatically before [markDisclosureSeen].
/// - Automatic checks: at most once per process, ~15 s after creation, at
///   least 24 h after the previous automatic request, never for dev builds or
///   invalid local versions; failures are recorded but never prompted.
/// - Manual checks ([checkNow]): allowed any time except during the ~30 s
///   cooldown after a manual request; a rate-limit pause only suspends
///   automatic checks. An in-flight check returns the same Future.
/// - One timeout (8 s by default, optionally overridden for tests) plus at most
///   one retry for transport errors/timeouts and HTTP 5xx. 403/429 pause
///   automatic checks and surface `rateLimited`.
/// - Unexpected transport/core exceptions never leave `checking` stuck: the
///   check settles as `failed` (reason `networkError` or `internalError`).
/// - Disposing cancels the pending startup timer and discards in-flight
///   completions (state/prefs/listeners are not written by them).
/// - Clock rollback: the startup 15 s gate is sticky once the startup timer
///   completes, and future-dated `lastAutoCheckAt`/manual timestamps do not
///   block automatic/manual checks forever.
/// - Only the fixed [UpdatePolicy.apiUrl] is requested; download always points
///   to the fixed [UpdatePolicy.releasesPageUrl]. Remote URLs are ignored.
final class UpdateController {
  /// Creates a controller with default in-memory state.
  ///
  /// Call [loadPersisted] (or use [open]) to restore preferences first. No
  /// network request is made here. [isDevBuild] forces the development-build
  /// mode in addition to `dev` markers found in [currentVersion].
  ///
  /// [requestTimeout] defaults to [UpdatePolicy.requestTimeout] (8 s); hosts
  /// should omit it. Tests may inject a short timeout to exercise the real
  /// timeout/retry path without waiting 16 seconds.
  factory UpdateController({
    required String currentVersion,
    required UpdatePlatform platform,
    required UpdateTransport transport,
    UpdatePrefsStore? prefs,
    bool isDevBuild = false,
    UpdateClock? clock,
    UpdateDelayer? delayer,
    Duration? requestTimeout,
  }) {
    final timeout = requestTimeout ?? UpdatePolicy.requestTimeout;
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(
        requestTimeout,
        'requestTimeout',
        'must be positive',
      );
    }
    final resolvedClock = clock ?? _systemUtcNow;
    final createdAt = resolvedClock().toUtc();
    final localVersion = SemVer.tryParse(currentVersion);
    final effectiveDev = isDevBuild || versionHasDevMarker(currentVersion);
    final initial = UpdateState(
      localVersionText: currentVersion,
      localVersion: localVersion,
      isDevBuild: effectiveDev,
      platform: platform,
      disclosureSeen: false,
      autoCheckEnabled: true,
      checking: false,
      lastResult: UpdateStatus.notChecked,
      reason: UpdateReason.none,
      lastCheckedAt: null,
      lastAutoCheckAt: null,
      lastAutoCheckFailed: false,
      rateLimitedUntil: null,
      lastNotifiedVersion: null,
      release: null,
    );
    return UpdateController._(
      transport: transport,
      prefs: prefs,
      clock: resolvedClock,
      delayer: delayer ?? const SystemUpdateDelayer(),
      currentVersionText: currentVersion,
      localVersion: localVersion,
      isDevBuild: effectiveDev,
      platform: platform,
      createdAt: createdAt,
      requestTimeout: timeout,
      initialState: initial,
    );
  }

  UpdateController._({
    required UpdateTransport transport,
    required UpdatePrefsStore? prefs,
    required UpdateClock clock,
    required UpdateDelayer delayer,
    required String currentVersionText,
    required SemVer? localVersion,
    required bool isDevBuild,
    required UpdatePlatform platform,
    required DateTime createdAt,
    required Duration requestTimeout,
    required UpdateState initialState,
  }) : _transport = transport,
       _prefs = prefs,
       _clock = clock,
       _delayer = delayer,
       _currentVersionText = currentVersionText,
       _localVersion = localVersion,
       _isDevBuild = isDevBuild,
       _platform = platform,
       _createdAt = createdAt,
       _requestTimeout = requestTimeout,
       _state = initialState;

  /// Creates a controller and restores persisted state before returning.
  ///
  /// [currentVersion] is supplied by the host (for example the package/app
  /// version); it is not read from `pubspec.yaml` by this package.
  static Future<UpdateController> open({
    required String currentVersion,
    required UpdatePlatform platform,
    required UpdateTransport transport,
    UpdatePrefsStore? prefs,
    bool isDevBuild = false,
    UpdateClock? clock,
    UpdateDelayer? delayer,
    Duration? requestTimeout,
  }) async {
    final controller = UpdateController(
      currentVersion: currentVersion,
      platform: platform,
      transport: transport,
      prefs: prefs,
      isDevBuild: isDevBuild,
      clock: clock,
      delayer: delayer,
      requestTimeout: requestTimeout,
    );
    await controller.loadPersisted();
    return controller;
  }

  final UpdateTransport _transport;
  final UpdatePrefsStore? _prefs;
  final UpdateClock _clock;
  final UpdateDelayer _delayer;
  final String _currentVersionText;
  final SemVer? _localVersion;
  final bool _isDevBuild;
  final UpdatePlatform _platform;
  final DateTime _createdAt;
  final Duration _requestTimeout;
  UpdateState _state;
  Future<void> _saveChain = Future<void>.value();
  Future<UpdateCheckResult>? _inFlight;
  Future<AutoCheckResult?>? _startupFuture;
  UpdateDelay? _startupDelay;
  bool _startupDelayElapsed = false;
  DateTime? _lastManualCheckStartedAt;
  bool _autoCheckAttemptedThisProcess = false;
  bool _disposed = false;
  final List<void Function()> _listeners = <void Function()>[];

  /// Current immutable state snapshot.
  UpdateState get state => _state;

  /// Local version text exactly as supplied by the host.
  String get localVersionText => _state.localVersionText;

  /// Parsed local version, or `null` when the host supplied an invalid value.
  SemVer? get localVersion => _state.localVersion;

  /// Effective development-build flag (explicit flag or `dev` version marker).
  bool get isDevBuild => _state.isDevBuild;

  /// Platform used for asset matching.
  UpdatePlatform get platform => _state.platform;

  /// Per-attempt timeout used for checks (default 8 seconds).
  Duration get requestTimeout => _requestTimeout;

  /// Whether the one-time disclosure has been confirmed.
  bool get disclosureSeen => _state.disclosureSeen;

  /// Stored automatic-check preference (defaults to true).
  bool get autoCheckEnabled => _state.autoCheckEnabled;

  /// Whether a check is currently in flight.
  bool get checking => _state.checking;

  /// Visible status derived from the last result, in-flight state and prefs.
  UpdateStatus get status => _state.status;

  /// Machine-readable reason for the last completed check.
  UpdateReason get reason => _state.reason;

  /// Completion time of the last request that was sent (UTC).
  DateTime? get lastCheckedAt => _state.lastCheckedAt;

  /// Start time of the last automatic request that was sent (UTC).
  DateTime? get lastAutoCheckAt => _state.lastAutoCheckAt;

  /// Whether the last automatic check ended in `failed` or `rateLimited`.
  bool get lastAutoCheckFailed => _state.lastAutoCheckFailed;

  /// End of the current/known rate-limit pause (UTC), if any.
  DateTime? get rateLimitedUntil => _state.rateLimitedUntil;

  /// Whether a rate-limit pause is active at the current clock time.
  bool get rateLimitedActive {
    final until = _state.rateLimitedUntil;
    return until != null && _now().isBefore(until);
  }

  /// Version marker for which a reminder was already consumed.
  String? get lastNotifiedVersion => _state.lastNotifiedVersion;

  /// Parsed release details for the current definitive result, if any.
  UpdateRelease? get release => _state.release;

  /// Registers a listener called after every state/preference change.
  ///
  /// Listener exceptions are ignored so they cannot break the state machine.
  void addListener(void Function() listener) {
    if (_disposed) {
      return;
    }
    _listeners.add(listener);
  }

  /// Removes a listener previously registered with [addListener].
  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void _notify() {
    if (_listeners.isEmpty) {
      return;
    }
    for (final listener in List<void Function()>.of(_listeners)) {
      try {
        listener();
      } catch (error) {
        _ignoreError(error);
      }
    }
  }

  String get _localVersionKey =>
      _localVersion?.precedenceText ?? _currentVersionText.trim();

  DateTime _now() => _clock().toUtc();

  bool _isRateLimitedAt(DateTime now) {
    final until = _state.rateLimitedUntil;
    return until != null && now.isBefore(until);
  }

  /// Restores persisted preferences/state from the injected store.
  ///
  /// Missing, corrupt or unsupported data is ignored field-by-field and never
  /// throws. Call this once before use; [open] already does. A persisted
  /// result is discarded when the local version (ignoring build metadata)
  /// changed since it was written, so a stale `updateAvailable` cannot survive
  /// an app update. The cached result is also re-validated against the current
  /// local version: `updateAvailable`/`noAsset` require release > local,
  /// `currentNewer` requires release < local and `upToDate` requires equality;
  /// an inconsistent/corrupt result is reset to `notChecked` and can never
  /// produce a downgrade notice. Preferences, timestamps and
  /// `lastNotifiedVersion` survive such resets.
  Future<void> loadPersisted() async {
    final store = _prefs;
    if (store == null || _disposed) {
      return;
    }
    String? raw;
    try {
      raw = await store.load();
    } catch (error) {
      _ignoreError(error);
      return;
    }
    if (raw == null || raw.trim().isEmpty) {
      return;
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (decoded is! Map<String, dynamic> || decoded['schema'] != 1) {
      return;
    }
    final rawAuto = decoded['autoCheckEnabled'];
    final loadedAuto = rawAuto is bool ? rawAuto : true;
    var lastResult = _parseLastResult(decoded['lastResult']);
    var reason = _parseReason(decoded['reason']);
    var release = _readRelease(decoded['release'], _platform);
    final versionKey = decoded['localVersionKey'];
    if (versionKey is! String || versionKey != _localVersionKey) {
      lastResult = UpdateStatus.notChecked;
      reason = UpdateReason.none;
      release = null;
    } else {
      final needsRelease =
          lastResult == UpdateStatus.upToDate ||
          lastResult == UpdateStatus.updateAvailable ||
          lastResult == UpdateStatus.currentNewer ||
          lastResult == UpdateStatus.noAsset;
      if (!needsRelease) {
        release = null;
      }
      if (needsRelease && release == null) {
        lastResult = UpdateStatus.notChecked;
        reason = UpdateReason.none;
      }
      if (lastResult == UpdateStatus.notChecked) {
        reason = UpdateReason.none;
        release = null;
      } else if (needsRelease) {
        final local = _localVersion;
        final storedRelease = release;
        final consistent =
            local != null &&
            storedRelease != null &&
            _isConsistentPersistedResult(lastResult, storedRelease, local);
        if (!consistent) {
          lastResult = UpdateStatus.notChecked;
          reason = UpdateReason.none;
          release = null;
        }
      }
    }
    final rawNotified = decoded['lastNotifiedVersion'];
    String? notified;
    if (rawNotified is String) {
      final parsed = SemVer.tryParse(rawNotified);
      notified = parsed?.precedenceText;
    }
    _state = UpdateState(
      localVersionText: _currentVersionText,
      localVersion: _localVersion,
      isDevBuild: _isDevBuild,
      platform: _platform,
      disclosureSeen: decoded['disclosureSeen'] == true,
      autoCheckEnabled: loadedAuto,
      checking: false,
      lastResult: lastResult,
      reason: reason,
      lastCheckedAt: _readDate(decoded['lastCheckedAt']),
      lastAutoCheckAt: _readDate(decoded['lastAutoCheckAt']),
      lastAutoCheckFailed: decoded['lastAutoCheckFailed'] == true,
      rateLimitedUntil: _readDate(decoded['rateLimitedUntil']),
      lastNotifiedVersion: notified,
      release: release,
    );
    _notify();
  }

  /// Records the one-time disclosure as seen and applies the user's choice.
  ///
  /// Only the first call has an effect; later calls are ignored (use
  /// [setAutoCheckEnabled] to toggle afterwards). Confirming the disclosure
  /// with the default [autoCheckEnabled] = `true` enables automatic checks;
  /// pass `false` when the user skipped or unchecked it. No network request
  /// is made here.
  Future<void> markDisclosureSeen({bool autoCheckEnabled = true}) async {
    if (_disposed || _state.disclosureSeen) {
      return;
    }
    _state = _state.copyWith(
      disclosureSeen: true,
      autoCheckEnabled: autoCheckEnabled,
    );
    _notify();
    await _scheduleSave();
  }

  /// Turns automatic checks on/off (persisted). Manual checks stay available.
  Future<void> setAutoCheckEnabled(bool enabled) async {
    if (_disposed || _state.autoCheckEnabled == enabled) {
      return;
    }
    _state = _state.copyWith(autoCheckEnabled: enabled);
    _notify();
    await _scheduleSave();
  }

  /// Schedules the single startup automatic check ~15 s after creation.
  ///
  /// Idempotent: repeated calls return the same Future. The delay is started
  /// through [UpdateDelayer] and can be cancelled by [dispose]; the Future then
  /// completes with `null` without sending a request. Once the delay completes,
  /// the 15 s startup gate counts as elapsed even if the system wall clock was
  /// moved backwards meanwhile (the timer, not wall time, is authoritative for
  /// the scheduled check). If the disclosure is still pending or another gate
  /// blocks the request when the delay ends, nothing is sent; the host may call
  /// [maybeAutoCheck] again after the user confirms (for example immediately
  /// after [markDisclosureSeen]). A delayer that throws results in no automatic
  /// check (fail closed); manual checks remain available.
  Future<AutoCheckResult?> scheduleStartupAutoCheck() {
    final existing = _startupFuture;
    if (existing != null) {
      return existing;
    }
    final future = _runStartupAutoCheck();
    _startupFuture = future;
    return future;
  }

  Future<AutoCheckResult?> _runStartupAutoCheck() async {
    if (_disposed) {
      return null;
    }
    final DateTime now;
    try {
      now = _now();
    } catch (error) {
      _ignoreError(error);
      return null;
    }
    final dueAt = _createdAt.add(UpdatePolicy.startupDelay);
    var wait = dueAt.isAfter(now) ? dueAt.difference(now) : Duration.zero;
    if (wait > UpdatePolicy.startupDelay) {
      wait = UpdatePolicy.startupDelay;
    }
    if (wait > Duration.zero) {
      UpdateDelay? delay;
      try {
        delay = _delayer.delay(wait);
        if (_disposed) {
          delay.cancel();
          return null;
        }
        _startupDelay = delay;
        await delay.done;
      } catch (error) {
        _ignoreError(error);
        return null;
      } finally {
        if (identical(_startupDelay, delay)) {
          _startupDelay = null;
        }
      }
    }
    if (_disposed) {
      return null;
    }
    _startupDelayElapsed = true;
    return maybeAutoCheck();
  }

  /// Attempts the policy-gated automatic check and reports why it ran or not.
  ///
  /// Gate order: disposed, disclosure pending, automatic checks disabled, dev
  /// build, invalid local version, ~15 s startup wait, in-flight request,
  /// already checked in this process, less than 24 h since the last automatic
  /// request, active rate-limit pause. The startup wait passes once the wall
  /// clock reached 15 s or the startup timer from [scheduleStartupAutoCheck]
  /// completed; that decision is sticky, so clock rollback cannot silence the
  /// scheduled check. A future-dated `lastAutoCheckAt` (clock rollback) is
  /// treated as elapsed so automatic checks are not suppressed forever. No
  /// request is retried automatically and no missing gate is re-scheduled by
  /// the core. If the controller is disposed while the request is in flight,
  /// the result is discarded and the outcome is `disposed`.
  Future<AutoCheckResult> maybeAutoCheck() async {
    if (_disposed) {
      return const AutoCheckResult(AutoCheckOutcome.disposed);
    }
    if (!_state.disclosureSeen) {
      return const AutoCheckResult(AutoCheckOutcome.disclosurePending);
    }
    if (!_state.autoCheckEnabled) {
      return const AutoCheckResult(AutoCheckOutcome.disabled);
    }
    if (_state.isDevBuild) {
      return const AutoCheckResult(AutoCheckOutcome.devBuild);
    }
    if (_localVersion == null) {
      return const AutoCheckResult(AutoCheckOutcome.invalidLocalVersion);
    }
    final now = _now();
    if (now.difference(_createdAt) >= UpdatePolicy.startupDelay) {
      _startupDelayElapsed = true;
    }
    if (!_startupDelayElapsed) {
      return const AutoCheckResult(AutoCheckOutcome.tooEarly);
    }
    if (_inFlight != null) {
      return const AutoCheckResult(AutoCheckOutcome.inFlight);
    }
    if (_autoCheckAttemptedThisProcess) {
      return const AutoCheckResult(AutoCheckOutcome.alreadyChecked);
    }
    final lastAuto = _state.lastAutoCheckAt;
    if (lastAuto != null &&
        !now.isBefore(lastAuto) &&
        now.difference(lastAuto) < UpdatePolicy.autoCheckInterval) {
      return const AutoCheckResult(AutoCheckOutcome.intervalNotElapsed);
    }
    if (_isRateLimitedAt(now)) {
      return const AutoCheckResult(AutoCheckOutcome.rateLimited);
    }
    final result = await _startCheck(_CheckTrigger.auto, now);
    if (_disposed) {
      return AutoCheckResult(AutoCheckOutcome.disposed, check: result);
    }
    return AutoCheckResult(AutoCheckOutcome.checked, check: result);
  }

  /// Runs a manual check (about-page button).
  ///
  /// Manual checks do not require the disclosure, ignore the 24 h automatic
  /// interval/once-per-process rule and are allowed while automatic checks are
  /// off, in dev builds or during a rate-limit pause. A rate-limit pause only
  /// suspends automatic checks; manual checks remain available after the ~30 s
  /// cooldown measured from the start of the previous manual request. A 403/429
  /// answer to a manual check updates `rateLimitedUntil` and the visible
  /// `rateLimited` status as usual. Clock rollback (a previous manual timestamp
  /// in the future) does not keep the cooldown blocking. While any check is in
  /// flight, the same Future is returned instead of starting another request.
  /// Skipped calls send no request and do not change `lastCheckedAt`.
  Future<UpdateCheckResult> checkNow() {
    if (_disposed) {
      return Future<UpdateCheckResult>.value(
        UpdateCheckResult(
          requestSent: false,
          skippedReason: CheckSkipReason.disposed,
          state: _state,
        ),
      );
    }
    final running = _inFlight;
    if (running != null) {
      return running;
    }
    final now = _now();
    final lastManual = _lastManualCheckStartedAt;
    if (lastManual != null && !now.isBefore(lastManual)) {
      final elapsed = now.difference(lastManual);
      if (elapsed < UpdatePolicy.manualCooldown) {
        return Future<UpdateCheckResult>.value(
          UpdateCheckResult(
            requestSent: false,
            skippedReason: CheckSkipReason.cooldown,
            cooldownRemaining: UpdatePolicy.manualCooldown - elapsed,
            state: _state,
          ),
        );
      }
    }
    return _startCheck(_CheckTrigger.manual, now);
  }

  /// Consumes the once-per-version notice, or returns `null`.
  ///
  /// A notice exists only while the current result is `updateAvailable` for
  /// this platform with a matched asset, the build is not a dev build, and the
  /// version differs from `lastNotifiedVersion`. Consuming records the version
  /// (persisted) so the same version never notifies again. Download must open
  /// [UpdateNotice.downloadPageUrl] only ([UpdatePolicy.releasesPageUrl]).
  UpdateNotice? consumeNotice() {
    if (_disposed) {
      return null;
    }
    final state = _state;
    final release = state.release;
    if (state.lastResult != UpdateStatus.updateAvailable ||
        state.isDevBuild ||
        release == null) {
      return null;
    }
    final assetName = release.assetName;
    if (assetName == null) {
      return null;
    }
    final version = release.versionText;
    if (state.lastNotifiedVersion == version) {
      return null;
    }
    _state = state.copyWith(lastNotifiedVersion: version);
    _notify();
    unawaited(_scheduleSave());
    return UpdateNotice(
      version: version,
      tagName: release.tagName,
      releaseName: release.releaseName,
      notes: release.notes,
      assetName: assetName,
      publishedAt: release.publishedAt,
    );
  }

  /// Alias of [consumeNotice] kept for callers using the PRD wording.
  UpdateNotice? takeUpdateNotice() => consumeNotice();

  /// Waits until all queued best-effort preference saves have settled.
  Future<void> flush() => _saveChain;

  /// Stops listeners, cancels the pending startup timer and prevents further
  /// checks/requests.
  ///
  /// A request that is already in flight may still finish internally (the core
  /// does not abort the host transport), but its completion is discarded: it
  /// does not update `state`, notify listeners or persist anything. A visible
  /// `checking` flag is cleared here. The Future returned by [checkNow] or
  /// [maybeAutoCheck] still completes with the disposal-time state (and
  /// `requestSent` reflecting whether a request had been sent). After disposal
  /// [maybeAutoCheck] returns `disposed`, [checkNow] returns a skipped result,
  /// and [consumeNotice] returns `null`. Calling dispose again is a no-op.
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _listeners.clear();
    final delay = _startupDelay;
    _startupDelay = null;
    delay?.cancel();
    if (_state.checking) {
      _state = _state.copyWith(checking: false);
    }
  }

  Future<UpdateCheckResult> _startCheck(
    _CheckTrigger trigger,
    DateTime startedAt,
  ) {
    final completer = Completer<UpdateCheckResult>();
    final future = completer.future;
    _inFlight = future;
    if (trigger == _CheckTrigger.auto) {
      _autoCheckAttemptedThisProcess = true;
      _state = _state.copyWith(
        checking: true,
        lastAutoCheckAt: startedAt,
        rateLimitedUntil: null,
      );
    } else {
      _lastManualCheckStartedAt = startedAt;
      _state = _state.copyWith(checking: true, rateLimitedUntil: null);
    }
    if (!_disposed) {
      unawaited(_scheduleSave());
    }
    _notify();
    if (_disposed) {
      // A listener disposed the controller while being notified: nothing is
      // sent and no further state/prefs writes happen.
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
      completer.complete(
        UpdateCheckResult(
          requestSent: false,
          skippedReason: CheckSkipReason.disposed,
          state: _state,
        ),
      );
      return future;
    }
    _executeCheck(trigger).then(
      (result) {
        if (identical(_inFlight, future)) {
          _inFlight = null;
        }
        completer.complete(result);
      },
      onError: (Object error, StackTrace stackTrace) {
        _ignoreError(error);
        if (identical(_inFlight, future)) {
          _inFlight = null;
        }
        completer.complete(_recoverUnexpected(trigger));
      },
    );
    return future;
  }

  Future<UpdateCheckResult> _executeCheck(_CheckTrigger trigger) async {
    var attempts = 0;
    ReleaseCheckOutcome? outcome;
    try {
      while (!_disposed && attempts < UpdatePolicy.maxAttempts) {
        attempts++;
        final fetched = await _fetchOnce();
        if (_disposed) {
          return _disposedCheckResult(attempts);
        }
        final response = fetched.response;
        if (response == null) {
          outcome = ReleaseCheckOutcome.failed(
            fetched.reason ?? UpdateReason.networkError,
          );
          if (attempts < UpdatePolicy.maxAttempts) {
            continue;
          }
          break;
        }
        final statusCode = response.statusCode;
        if (statusCode == 200) {
          outcome = interpretReleaseBody(
            body: response.body,
            localVersion: _localVersion,
            platform: _platform,
          );
          break;
        }
        if (statusCode == 404) {
          outcome = const ReleaseCheckOutcome.noRelease(UpdateReason.notFound);
          break;
        }
        if (statusCode == 403 || statusCode == 429) {
          outcome = ReleaseCheckOutcome.rateLimited(
            computeRateLimitUntil(response.headers, _now()),
          );
          break;
        }
        if (statusCode >= 500 && statusCode <= 599) {
          outcome = const ReleaseCheckOutcome.failed(UpdateReason.serverError);
          if (attempts < UpdatePolicy.maxAttempts) {
            continue;
          }
          break;
        }
        outcome = const ReleaseCheckOutcome.failed(
          UpdateReason.unexpectedHttpStatus,
        );
        break;
      }
    } catch (error) {
      _ignoreError(error);
      if (_disposed) {
        return _disposedCheckResult(attempts);
      }
      outcome = const ReleaseCheckOutcome.failed(UpdateReason.internalError);
    }
    if (_disposed) {
      return _disposedCheckResult(attempts);
    }
    final settled =
        outcome ?? const ReleaseCheckOutcome.failed(UpdateReason.internalError);
    return _settleCheck(trigger, settled, attempts);
  }

  /// Settles a completed check, discarding everything when disposed or when the
  /// host clock throws while computing the completion timestamp.
  Future<UpdateCheckResult> _settleCheck(
    _CheckTrigger trigger,
    ReleaseCheckOutcome settled,
    int attempts,
  ) async {
    if (_disposed) {
      return _disposedCheckResult(attempts);
    }
    final resultStatus = settled.lastResult;
    final failedAuto =
        resultStatus == UpdateStatus.failed ||
        resultStatus == UpdateStatus.rateLimited;
    DateTime? completedAt;
    try {
      completedAt = _now();
    } catch (error) {
      _ignoreError(error);
    }
    if (_disposed) {
      return _disposedCheckResult(attempts);
    }
    _state = _state.copyWith(
      checking: false,
      lastResult: resultStatus,
      reason: settled.reason,
      lastCheckedAt: completedAt ?? _state.lastCheckedAt,
      lastAutoCheckFailed: trigger == _CheckTrigger.auto
          ? failedAuto
          : _state.lastAutoCheckFailed,
      rateLimitedUntil: settled.rateLimitedUntil,
      release: settled.release,
    );
    _notify();
    if (!_disposed) {
      await _scheduleSave();
    }
    return UpdateCheckResult(requestSent: attempts > 0, state: _state);
  }

  UpdateCheckResult _disposedCheckResult(int attempts) {
    return UpdateCheckResult(
      requestSent: attempts > 0,
      skippedReason: attempts == 0 ? CheckSkipReason.disposed : null,
      state: _state,
    );
  }

  /// Last-resort recovery if `_executeCheck` itself fails unexpectedly. The
  /// normal path already catches transport/processing errors and always clears
  /// `checking`; this keeps the state-machine invariant even if that code is
  /// refactored or the host clock throws at an awkward point.
  UpdateCheckResult _recoverUnexpected(_CheckTrigger trigger) {
    if (_disposed) {
      return _disposedCheckResult(1);
    }
    DateTime? completedAt;
    try {
      completedAt = _now();
    } catch (error) {
      _ignoreError(error);
    }
    _state = _state.copyWith(
      checking: false,
      lastResult: UpdateStatus.failed,
      reason: UpdateReason.internalError,
      lastCheckedAt: completedAt ?? _state.lastCheckedAt,
      lastAutoCheckFailed: trigger == _CheckTrigger.auto
          ? true
          : _state.lastAutoCheckFailed,
      release: null,
    );
    _notify();
    if (!_disposed) {
      unawaited(_scheduleSave());
    }
    return UpdateCheckResult(requestSent: true, state: _state);
  }

  Future<_FetchOutcome> _fetchOnce() async {
    try {
      final response = await Future<UpdateHttpResponse>.sync(
        () => _transport.fetch(UpdatePolicy.apiUrl, timeout: _requestTimeout),
      ).timeout(_requestTimeout);
      return _FetchOutcome(response: response);
    } on TimeoutException {
      return const _FetchOutcome(reason: UpdateReason.timeout);
    } catch (error) {
      _ignoreError(error);
      return const _FetchOutcome(reason: UpdateReason.networkError);
    }
  }

  Future<void> _scheduleSave() {
    final store = _prefs;
    if (store == null) {
      return Future<void>.value();
    }
    final payload = jsonEncode(_toJson());
    final next = _saveChain.then((_) async {
      try {
        await store.save(payload);
      } catch (error) {
        _ignoreError(error);
      }
    });
    _saveChain = next;
    return next;
  }

  Map<String, Object?> _toJson() {
    final snapshot = _state;
    final release = snapshot.release;
    return <String, Object?>{
      'schema': 1,
      'localVersionKey': _localVersionKey,
      'disclosureSeen': snapshot.disclosureSeen,
      'autoCheckEnabled': snapshot.autoCheckEnabled,
      'lastCheckedAt': snapshot.lastCheckedAt?.toUtc().toIso8601String(),
      'lastAutoCheckAt': snapshot.lastAutoCheckAt?.toUtc().toIso8601String(),
      'lastAutoCheckFailed': snapshot.lastAutoCheckFailed,
      'rateLimitedUntil': snapshot.rateLimitedUntil?.toUtc().toIso8601String(),
      'lastNotifiedVersion': snapshot.lastNotifiedVersion,
      'lastResult': snapshot.lastResult.name,
      'reason': snapshot.reason.name,
      'release': release == null
          ? null
          : <String, Object?>{
              'version': release.versionText,
              'tagName': release.tagName,
              'assetName': release.assetName,
              'releaseName': release.releaseName,
              'notes': release.notes,
              'publishedAt': release.publishedAt,
            },
    };
  }
}

enum _CheckTrigger { manual, auto }

final class _FetchOutcome {
  const _FetchOutcome({this.response, this.reason});

  final UpdateHttpResponse? response;
  final UpdateReason? reason;
}

DateTime _systemUtcNow() => DateTime.now().toUtc();

void _ignoreError(Object error) {}

DateTime? _readDate(Object? value) {
  if (value is! String) {
    return null;
  }
  return DateTime.tryParse(value)?.toUtc();
}

UpdateStatus _parseLastResult(Object? value) {
  if (value is! String) {
    return UpdateStatus.notChecked;
  }
  return switch (value) {
    'upToDate' => UpdateStatus.upToDate,
    'updateAvailable' => UpdateStatus.updateAvailable,
    'currentNewer' => UpdateStatus.currentNewer,
    'noRelease' => UpdateStatus.noRelease,
    'noAsset' => UpdateStatus.noAsset,
    'failed' => UpdateStatus.failed,
    'rateLimited' => UpdateStatus.rateLimited,
    _ => UpdateStatus.notChecked,
  };
}

UpdateReason _parseReason(Object? value) {
  if (value is String) {
    for (final reason in UpdateReason.values) {
      if (reason.name == value) {
        return reason;
      }
    }
  }
  return UpdateReason.none;
}

bool _isConsistentPersistedResult(
  UpdateStatus status,
  UpdateRelease release,
  SemVer localVersion,
) {
  final comparison = release.version.compareTo(localVersion);
  return switch (status) {
    UpdateStatus.upToDate => comparison == 0 && release.assetName == null,
    UpdateStatus.currentNewer => comparison < 0 && release.assetName == null,
    UpdateStatus.updateAvailable => comparison > 0 && release.assetName != null,
    UpdateStatus.noAsset => comparison > 0 && release.assetName == null,
    _ => false,
  };
}

UpdateRelease? _readRelease(Object? raw, UpdatePlatform platform) {
  if (raw is! Map<String, dynamic>) {
    return null;
  }
  final rawVersion = raw['version'];
  final rawTag = raw['tagName'];
  if (rawVersion is! String || rawTag is! String) {
    return null;
  }
  final tagVersion = SemVer.tryParseReleaseTag(rawTag);
  final version = SemVer.tryParse(rawVersion);
  if (tagVersion == null || version == null || tagVersion != version) {
    return null;
  }
  final rawAssetName = raw['assetName'];
  final String? assetName = rawAssetName is String && rawAssetName.isNotEmpty
      ? rawAssetName
      : null;
  if (assetName != null &&
      assetName != releaseAssetNameFor(platform, version)) {
    return null;
  }
  final rawName = raw['releaseName'];
  final sanitizedName = sanitizePlainText(
    rawName is String ? rawName : null,
    maxRunes: UpdatePolicy.maxReleaseNameRunes,
    singleLine: true,
  );
  final rawNotes = raw['notes'];
  final notes = sanitizePlainText(
    rawNotes is String ? rawNotes : null,
    maxRunes: UpdatePolicy.maxReleaseNotesRunes,
  );
  final rawPublished = raw['publishedAt'];
  final published = rawPublished is String
      ? sanitizePlainText(rawPublished, maxRunes: 64, singleLine: true)
      : '';
  return UpdateRelease(
    version: version,
    tagName: rawTag,
    releaseName: sanitizedName.isEmpty ? rawTag : sanitizedName,
    notes: notes,
    publishedAt: published.isEmpty ? null : published,
    assetName: assetName,
  );
}
