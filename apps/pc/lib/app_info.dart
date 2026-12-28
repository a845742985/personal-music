/// Build-time application identity for the Windows PC app.
///
/// Values come from `--dart-define` so the same source tree can produce dev
/// and release builds without reading `pubspec.yaml` at runtime:
///
/// ```text
/// --dart-define=PM_VERSION=<tag number, no leading v>
/// --dart-define=PM_RELEASE_BUILD=true
/// --dart-define=PM_BUILD=<build number/label>
/// ```
///
/// The defaults describe the current development build (version 0.4.0,
/// build `dev`, not a release build). Release pipelines MUST pass all three
/// defines; see `apps/pc/README.md`.
class AppInfo {
  const AppInfo({
    required this.version,
    required this.build,
    required this.releaseBuild,
  });

  /// Application version injected at build time (`PM_VERSION`). Expected to
  /// be the release tag without its leading `v`, e.g. `1.2.3`.
  final String version;

  /// Build number/label injected at build time (`PM_BUILD`, default `dev`).
  /// Never used as the version for SemVer comparison.
  final String build;

  /// `PM_RELEASE_BUILD` (default `false`). Development builds never run
  /// automatic update checks and never show update reminders.
  final bool releaseBuild;

  /// Product name shown in About and in the update User-Agent.
  static const String appName = 'personal-music';

  /// Default development version when `PM_VERSION` is not passed.
  static const String defaultVersion = '0.4.0';

  /// Default development build label when `PM_BUILD` is not passed.
  static const String defaultBuild = 'dev';

  /// Default release-build flag when `PM_RELEASE_BUILD` is not passed.
  static const bool defaultReleaseBuild = false;

  /// Fixed platform label for the PC app (also sent in the User-Agent).
  static const String platformLabel = 'Windows x64';

  /// Fixed source-code repository link (the only repository URL the app opens).
  static const String repositoryUrl =
      'https://github.com/a845742985/personal-music';

  /// Build-time identity compiled into this binary.
  static const AppInfo current = AppInfo(
    version: String.fromEnvironment('PM_VERSION', defaultValue: defaultVersion),
    build: String.fromEnvironment('PM_BUILD', defaultValue: defaultBuild),
    releaseBuild: bool.fromEnvironment(
      'PM_RELEASE_BUILD',
      defaultValue: defaultReleaseBuild,
    ),
  );

  /// Whether this is a development build. Release pipelines set
  /// `PM_RELEASE_BUILD=true`; everything else (including plain `flutter run`)
  /// is a development build.
  bool get isDevBuild => !releaseBuild;

  /// Version text for display. A leading `v` is added only when missing.
  String get versionLabel => version.startsWith('v') ? version : 'v$version';

  /// User-Agent for the fixed GitHub Releases API: app name, version and
  /// platform only. No credentials, cookies, device or library data.
  String get userAgent => '$appName/$version ($platformLabel)';
}
