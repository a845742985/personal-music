/// A Semantic Versioning 2.0.0 value as used by the update channel.
///
/// Parsing is deliberately strict: an optional lowercase `v` prefix,
/// `MAJOR.MINOR.PATCH`, optional `-prerelease` and optional `+build` metadata.
/// Build metadata is ignored when comparing (and for equality), while
/// pre-release versions sort below the stable version with the same numbers.
/// Invalid input never throws from [tryParse]; [parse] throws [FormatException].
final class SemVer implements Comparable<SemVer> {
  SemVer._(
    this.major,
    this.minor,
    this.patch,
    List<String> prerelease,
    List<String> build,
  ) : prerelease = List<String>.unmodifiable(prerelease),
      build = List<String>.unmodifiable(build);

  /// Major version number.
  final int major;

  /// Minor version number.
  final int minor;

  /// Patch version number.
  final int patch;

  /// Pre-release identifiers (empty for a stable version).
  final List<String> prerelease;

  /// Build metadata identifiers (never part of precedence).
  final List<String> build;

  static final RegExp _versionPattern = RegExp(
    r'^v?((?:0|[1-9]\d*))\.((?:0|[1-9]\d*))\.((?:0|[1-9]\d*))'
    r'(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?'
    r'(?:\+([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$',
  );
  static final RegExp _stableTagPattern = RegExp(
    r'^v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$',
  );
  static final RegExp _digitsPattern = RegExp(r'^[0-9]+$');

  /// Parses [input] after trimming surrounding whitespace, or returns `null`.
  ///
  /// A single lowercase `v` prefix is accepted. Uppercase `V` is not.
  static SemVer? tryParse(String input) {
    final text = input.trim();
    final match = _versionPattern.firstMatch(text);
    if (match == null) {
      return null;
    }
    final major = int.tryParse(match.group(1)!);
    final minor = int.tryParse(match.group(2)!);
    final patch = int.tryParse(match.group(3)!);
    if (major == null || minor == null || patch == null) {
      return null;
    }
    final rawPrerelease = match.group(4);
    final prerelease = rawPrerelease == null
        ? const <String>[]
        : rawPrerelease.split('.');
    for (final identifier in prerelease) {
      if (_digitsPattern.hasMatch(identifier) &&
          identifier.length > 1 &&
          identifier.startsWith('0')) {
        return null;
      }
    }
    final rawBuild = match.group(5);
    final build = rawBuild == null ? const <String>[] : rawBuild.split('.');
    return SemVer._(major, minor, patch, prerelease, build);
  }

  /// Parses [input] or throws [FormatException] when it is not valid.
  static SemVer parse(String input) {
    final parsed = tryParse(input);
    if (parsed == null) {
      throw FormatException('Not a semantic version', input);
    }
    return parsed;
  }

  /// Parses a stable release tag, which must be exactly `vMAJOR.MINOR.PATCH`.
  ///
  /// Pre-release suffixes, build metadata, a missing `v` prefix, leading
  /// zeros, whitespace and any other decoration are rejected (returns `null`).
  static SemVer? tryParseReleaseTag(String tag) {
    if (!_stableTagPattern.hasMatch(tag)) {
      return null;
    }
    return tryParse(tag);
  }

  /// Whether this is a pre-release version.
  bool get isPrerelease => prerelease.isNotEmpty;

  /// `MAJOR.MINOR.PATCH` without pre-release or build metadata.
  String get versionCore => '$major.$minor.$patch';

  /// Precedence-bearing text: numeric core plus pre-release, without build.
  String get precedenceText =>
      isPrerelease ? '$versionCore-${prerelease.join('.')}' : versionCore;

  @override
  int compareTo(SemVer other) {
    final numeric = major != other.major
        ? major.compareTo(other.major)
        : minor != other.minor
        ? minor.compareTo(other.minor)
        : patch.compareTo(other.patch);
    if (numeric != 0) {
      return numeric;
    }
    if (prerelease.isEmpty && other.prerelease.isEmpty) {
      return 0;
    }
    if (prerelease.isEmpty) {
      return 1;
    }
    if (other.prerelease.isEmpty) {
      return -1;
    }
    final shared = prerelease.length < other.prerelease.length
        ? prerelease.length
        : other.prerelease.length;
    for (var index = 0; index < shared; index++) {
      final left = prerelease[index];
      final right = other.prerelease[index];
      final leftNumeric = _digitsPattern.hasMatch(left);
      final rightNumeric = _digitsPattern.hasMatch(right);
      int result;
      if (leftNumeric && rightNumeric) {
        result = BigInt.parse(left).compareTo(BigInt.parse(right));
      } else if (leftNumeric) {
        result = -1;
      } else if (rightNumeric) {
        result = 1;
      } else {
        result = left.compareTo(right);
      }
      if (result != 0) {
        return result;
      }
    }
    return prerelease.length.compareTo(other.prerelease.length);
  }

  /// Precedence comparison: `this < other`.
  bool operator <(SemVer other) => compareTo(other) < 0;

  /// Precedence comparison: `this <= other`.
  bool operator <=(SemVer other) => compareTo(other) <= 0;

  /// Precedence comparison: `this > other`.
  bool operator >(SemVer other) => compareTo(other) > 0;

  /// Precedence comparison: `this >= other`.
  bool operator >=(SemVer other) => compareTo(other) >= 0;

  /// Build metadata is intentionally ignored, matching [compareTo].
  @override
  bool operator ==(Object other) => other is SemVer && compareTo(other) == 0;

  @override
  int get hashCode =>
      Object.hash(major, minor, patch, Object.hashAll(prerelease));

  /// Renders the version, including pre-release and build metadata.
  @override
  String toString() =>
      build.isEmpty ? precedenceText : '$precedenceText+${build.join('.')}';
}

/// Whether a local app version text carries a `dev` build marker.
///
/// A marker is the token `dev` (case-insensitive) delimited by the start of
/// the string, `.`, `+`, `-`, a digit or the end of the string. Examples that
/// count: `0.2.0-dev`, `0.2.0-dev.1`, `0.2.0-dev1`, `0.2.0+dev`, `dev`.
/// `0.2.0-device` and `1.0.0-preview.1` do not count.
bool versionHasDevMarker(String versionText) {
  return _devMarkerPattern.hasMatch(versionText.trim());
}

final RegExp _devMarkerPattern = RegExp(
  r'(^|[.+\-])dev([.+\-\d]|$)',
  caseSensitive: false,
);
