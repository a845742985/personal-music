/// Shared policy constants for the update-check core.
///
/// The values mirror PRD §3.8 (personal-music v1.0). They are fixed on
/// purpose: the core must not be configured to call mirrors or other hosts.
abstract final class UpdatePolicy {
  /// The only endpoint the update core ever requests.
  static const String apiUrl =
      'https://api.github.com/repos/a845742985/personal-music/releases/latest';

  /// The only download / release page the UI may open.
  static const String releasesPageUrl =
      'https://github.com/a845742985/personal-music/releases';

  /// Timeout passed to the transport (and enforced defensively by the core).
  static const Duration requestTimeout = Duration(seconds: 8);

  /// Delay after controller creation before an automatic check may run.
  static const Duration startupDelay = Duration(seconds: 15);

  /// Minimum distance between two automatic checks (persisted across runs).
  static const Duration autoCheckInterval = Duration(hours: 24);

  /// Minimum distance between two manual check requests (in-memory only).
  static const Duration manualCooldown = Duration(seconds: 30);

  /// Pause applied to a rate-limited response without usable headers.
  static const Duration defaultRateLimitPause = Duration(seconds: 60);

  /// One initial attempt plus at most one retry for network/timeout/5xx.
  static const int maxAttempts = 2;

  /// Plain-text release notes are truncated to this many Unicode code points.
  static const int maxReleaseNotesRunes = 2000;

  /// Plain-text release name is truncated to this many Unicode code points.
  static const int maxReleaseNameRunes = 120;
}
