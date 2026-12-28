import 'policy.dart';
import 'release_asset.dart';
import 'semver.dart';

/// Visible update states required by PRD §3.8.
///
/// [autoCheckDisabled] and [checking] are derived by [UpdateState.status];
/// the persisted last result never stores them.
enum UpdateStatus {
  /// No completed check yet (and automatic checks are available).
  notChecked,

  /// Automatic checks are off (or this is a development build) and no check
  /// has completed yet. Manual checks remain available.
  autoCheckDisabled,

  /// A check request is currently running.
  checking,

  /// The newest stable release is the local version.
  upToDate,

  /// A newer stable release exists and has exactly one matching asset.
  updateAvailable,

  /// The local version is newer than the newest stable release.
  currentNewer,

  /// GitHub has no published stable release (HTTP 404).
  noRelease,

  /// The newest stable release exists but has no (or an ambiguous) asset for
  /// this platform.
  noAsset,

  /// The check did not produce an answer (network, timeout, HTTP, JSON, tag).
  failed,

  /// GitHub answered 403/429; automatic checks are paused until
  /// [UpdateState.rateLimitedUntil]. Manual checks remain available (subject to
  /// the normal manual cooldown and single-request rules).
  rateLimited,
}

/// Machine-readable reason for the last completed check (diagnostics/UI copy).
enum UpdateReason {
  /// No problem; the check produced a definitive, valid result.
  none,

  /// HTTP 404: no stable release published yet.
  notFound,

  /// GitHub returned a draft release (not a published stable release).
  draftRelease,

  /// GitHub returned a pre-release (not a published stable release).
  prereleaseRelease,

  /// `tag_name` is not exactly `vMAJOR.MINOR.PATCH`.
  invalidTag,

  /// No asset matches this platform's exact release asset name.
  assetMissing,

  /// More than one asset matches this platform's exact release asset name.
  assetDuplicate,

  /// GitHub answered 403 or 429 (automatic checks paused; manual checks still
  /// allowed under the manual cooldown).
  rateLimited,

  /// The request exceeded the configured timeout (default 8 seconds).
  timeout,

  /// The transport threw a non-timeout exception.
  networkError,

  /// HTTP 5xx persisted after the single retry.
  serverError,

  /// Any other non-200 HTTP status (never retried).
  unexpectedHttpStatus,

  /// HTTP 200 with a body that is not the expected JSON shape (never retried).
  invalidJson,

  /// The local app version is not a valid SemVer value; comparisons fail closed.
  invalidLocalVersion,

  /// An unexpected non-transport failure occurred while processing a check
  /// (for example a host clock threw). The check still settled as `failed` and
  /// `checking` was cleared; this should be treated like other failures.
  internalError,
}

/// Why a manual check returned without sending a request.
///
/// A rate-limit pause only suspends automatic checks; manual checks are still
/// sent once their own cooldown has elapsed. A 403/429 answer to a manual check
/// updates `rateLimitedUntil` and the visible status as usual.
enum CheckSkipReason {
  /// The controller has been disposed.
  disposed,

  /// Fewer than ~30 seconds have passed since the last manual request started
  /// (wall clock rollback does not block manual checks).
  cooldown,
}

/// Outcome of [UpdateController.maybeAutoCheck].
enum AutoCheckOutcome {
  /// An automatic request was actually attempted (the nested check may still
  /// have ended in `failed` or `rateLimited`).
  checked,

  /// The one-time disclosure has not been confirmed yet; no request was sent.
  disclosurePending,

  /// Automatic checks are switched off; no request was sent.
  disabled,

  /// This is a development build; no automatic request was sent.
  devBuild,

  /// The local version cannot be compared; no automatic request was sent.
  invalidLocalVersion,

  /// The ~15 second startup delay has neither elapsed on the wall clock nor
  /// been completed by the startup timer from [scheduleStartupAutoCheck].
  tooEarly,

  /// Another check (manual or automatic) is currently running.
  inFlight,

  /// This process already performed its single automatic check.
  alreadyChecked,

  /// Fewer than 24 hours have passed since the last automatic check.
  intervalNotElapsed,

  /// A rate-limit pause is active; automatic checks are suspended.
  rateLimited,

  /// The controller has been disposed.
  disposed,
}

/// A stable release parsed from `/releases/latest`.
///
/// Only the fields needed for display are kept. Remote URLs (`html_url`, asset
/// `browser_download_url`, ...) are deliberately never stored or followed.
final class UpdateRelease {
  /// Creates a release value.
  const UpdateRelease({
    required this.version,
    required this.tagName,
    required this.releaseName,
    required this.notes,
    this.publishedAt,
    this.assetName,
  });

  /// Numeric semantic version parsed from [tagName].
  final SemVer version;

  /// Raw stable tag, exactly `vMAJOR.MINOR.PATCH`.
  final String tagName;

  /// Plain-text release title (sanitized, truncated to 120 code points).
  final String releaseName;

  /// Plain-text release notes (sanitized, truncated to 2000 code points).
  /// HTML tags and links are kept literally and never interpreted.
  final String notes;

  /// `published_at` from the API, sanitized to a short single-line text.
  final String? publishedAt;

  /// Exact matched asset name for the current platform, or `null` when the
  /// asset was not needed or did not match exactly one asset.
  final String? assetName;

  /// Version text without the tag prefix, e.g. `1.2.3`.
  String get versionText => version.precedenceText;

  /// Returns a copy with [assetName] replaced.
  UpdateRelease withAssetName(String? assetName) {
    return UpdateRelease(
      version: version,
      tagName: tagName,
      releaseName: releaseName,
      notes: notes,
      publishedAt: publishedAt,
      assetName: assetName,
    );
  }
}

/// The once-per-version update reminder value.
///
/// The download button must open [downloadPageUrl] only; this value never
/// contains a URL supplied by the GitHub response.
final class UpdateNotice {
  /// Creates a notice for a discovered newer version.
  const UpdateNotice({
    required this.version,
    required this.tagName,
    required this.releaseName,
    required this.notes,
    required this.assetName,
    this.publishedAt,
  });

  /// Normalized version text, e.g. `1.2.3` (also the persisted
  /// `lastNotifiedVersion` marker).
  final String version;

  /// Stable tag, e.g. `v1.2.3`.
  final String tagName;

  /// Plain-text release title.
  final String releaseName;

  /// Plain-text release notes.
  final String notes;

  /// Exact platform asset name that matched (for display only).
  final String assetName;

  /// Sanitized `published_at` text, if present.
  final String? publishedAt;

  /// Fixed, trusted Releases page. Only this URL may be opened for download.
  String get downloadPageUrl => UpdatePolicy.releasesPageUrl;
}

/// Immutable snapshot of the update-check state.
final class UpdateState {
  /// Creates a state snapshot.
  const UpdateState({
    required this.localVersionText,
    required this.localVersion,
    required this.isDevBuild,
    required this.platform,
    required this.disclosureSeen,
    required this.autoCheckEnabled,
    required this.checking,
    required this.lastResult,
    required this.reason,
    required this.lastCheckedAt,
    required this.lastAutoCheckAt,
    required this.lastAutoCheckFailed,
    required this.rateLimitedUntil,
    required this.lastNotifiedVersion,
    required this.release,
  });

  /// Local version text as provided by the host application.
  final String localVersionText;

  /// Parsed local version, or `null` when the host supplied an invalid value.
  final SemVer? localVersion;

  /// Effective development-build marker (`isDevBuild` flag or `dev` token in
  /// the local version). Development builds never auto-check or notify.
  final bool isDevBuild;

  /// Platform used for asset matching.
  final UpdatePlatform platform;

  /// Whether the one-time automatic-check disclosure has been confirmed.
  final bool disclosureSeen;

  /// Stored preference for automatic checks (defaults to true).
  final bool autoCheckEnabled;

  /// Whether a check is in flight.
  final bool checking;

  /// Result of the last completed request: one of `notChecked`, `upToDate`,
  /// `updateAvailable`, `currentNewer`, `noRelease`, `noAsset`, `failed` or
  /// `rateLimited`.
  final UpdateStatus lastResult;

  /// Machine-readable reason for [lastResult].
  final UpdateReason reason;

  /// Completion time of the last request that was actually sent (UTC).
  final DateTime? lastCheckedAt;

  /// Start time of the last automatic request that was actually sent (UTC).
  final DateTime? lastAutoCheckAt;

  /// Whether the last automatic check ended in `failed` or `rateLimited`.
  /// Manual checks never change this flag.
  final bool lastAutoCheckFailed;

  /// End of the current/known GitHub rate-limit pause (UTC), if any.
  final DateTime? rateLimitedUntil;

  /// Version marker for which a reminder was already consumed, e.g. `1.2.3`.
  final String? lastNotifiedVersion;

  /// Parsed release details for the last definitive result, otherwise `null`.
  final UpdateRelease? release;

  /// Whether the local version is a valid SemVer value.
  bool get hasValidLocalVersion => localVersion != null;

  /// Derived: automatic checks are switched off or this is a dev build.
  bool get autoCheckDisabled => isDevBuild || !autoCheckEnabled;

  /// Visible status. `checking` wins while a request is running; otherwise
  /// `autoCheckDisabled` replaces `notChecked` when automatic checks are off.
  UpdateStatus get status {
    if (checking) {
      return UpdateStatus.checking;
    }
    if (lastResult == UpdateStatus.notChecked && autoCheckDisabled) {
      return UpdateStatus.autoCheckDisabled;
    }
    return lastResult;
  }

  /// Whether [UpdateController.consumeNotice] would yield a notice now.
  bool get noticePending {
    final current = release;
    return lastResult == UpdateStatus.updateAvailable &&
        !isDevBuild &&
        current != null &&
        current.assetName != null &&
        lastNotifiedVersion != current.versionText;
  }

  static const Object _unset = Object();

  /// Returns a copy with selected fields replaced.
  ///
  /// Nullable fields use a sentinel so that passing `null` clears them.
  UpdateState copyWith({
    bool? disclosureSeen,
    bool? autoCheckEnabled,
    bool? checking,
    UpdateStatus? lastResult,
    UpdateReason? reason,
    Object? lastCheckedAt = _unset,
    Object? lastAutoCheckAt = _unset,
    bool? lastAutoCheckFailed,
    Object? rateLimitedUntil = _unset,
    Object? lastNotifiedVersion = _unset,
    Object? release = _unset,
  }) {
    return UpdateState(
      localVersionText: localVersionText,
      localVersion: localVersion,
      isDevBuild: isDevBuild,
      platform: platform,
      disclosureSeen: disclosureSeen ?? this.disclosureSeen,
      autoCheckEnabled: autoCheckEnabled ?? this.autoCheckEnabled,
      checking: checking ?? this.checking,
      lastResult: lastResult ?? this.lastResult,
      reason: reason ?? this.reason,
      lastCheckedAt: identical(lastCheckedAt, _unset)
          ? this.lastCheckedAt
          : lastCheckedAt as DateTime?,
      lastAutoCheckAt: identical(lastAutoCheckAt, _unset)
          ? this.lastAutoCheckAt
          : lastAutoCheckAt as DateTime?,
      lastAutoCheckFailed: lastAutoCheckFailed ?? this.lastAutoCheckFailed,
      rateLimitedUntil: identical(rateLimitedUntil, _unset)
          ? this.rateLimitedUntil
          : rateLimitedUntil as DateTime?,
      lastNotifiedVersion: identical(lastNotifiedVersion, _unset)
          ? this.lastNotifiedVersion
          : lastNotifiedVersion as String?,
      release: identical(release, _unset)
          ? this.release
          : release as UpdateRelease?,
    );
  }
}

/// Result of [UpdateController.checkNow].
final class UpdateCheckResult {
  /// Creates a manual check result.
  const UpdateCheckResult({
    required this.requestSent,
    required this.state,
    this.skippedReason,
    this.cooldownRemaining,
  });

  /// Whether this invocation was backed by an actual request (it may still
  /// have ended in `failed` or `rateLimited`). `false` for skipped calls.
  final bool requestSent;

  /// State snapshot when the call settled.
  final UpdateState state;

  /// Why no request was sent, when [requestSent] is `false`.
  final CheckSkipReason? skippedReason;

  /// Remaining manual cooldown when [skippedReason] is `cooldown`.
  final Duration? cooldownRemaining;

  /// Convenience: no request was sent.
  bool get skipped => !requestSent;
}

/// Result of [UpdateController.maybeAutoCheck].
final class AutoCheckResult {
  /// Creates an automatic-check result.
  const AutoCheckResult(this.outcome, {this.check})
    : assert(outcome != AutoCheckOutcome.checked || check != null);

  /// Why the automatic check ran or was skipped.
  final AutoCheckOutcome outcome;

  /// The completed check when [outcome] is [AutoCheckOutcome.checked].
  final UpdateCheckResult? check;
}
