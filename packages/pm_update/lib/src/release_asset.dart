import 'semver.dart';

/// The platforms a release must provide an installable asset for.
///
/// Only the two V1 targets are modelled; there is no fallback and no
/// guessing based on other suffixes.
enum UpdatePlatform {
  /// Windows x64 installer (Inno Setup, per the V1 release plan).
  windowsX64,

  /// Android universal APK (single APK for all ABIs).
  androidUniversal;

  /// Exact asset-name suffix (including extension) for this platform.
  String get assetSuffix => switch (this) {
    UpdatePlatform.windowsX64 => '-windows-x64-setup.exe',
    UpdatePlatform.androidUniversal => '-android-universal.apk',
  };
}

/// Prefix shared by every platform release asset.
const String releaseAssetNamePrefix = 'personal-music-';

/// Mandatory checksum manifest asset for every stable release.
///
/// The core does not download assets, so it does not verify this file; it is
/// listed here so the release pipeline and the client share one contract.
const String releaseChecksumsAssetName = 'SHA256SUMS.txt';

/// Builds the exact asset name for [platform] and the numeric part of [version].
///
/// Example: `personal-music-1.2.3-windows-x64-setup.exe`.
/// The version in asset names never carries the tag's `v` prefix.
String releaseAssetNameFor(UpdatePlatform platform, SemVer version) {
  return '$releaseAssetNamePrefix${version.major}.${version.minor}.${version.patch}'
      '${platform.assetSuffix}';
}

/// Returns every asset whose name equals the platform asset exactly.
///
/// Comparison is case-sensitive and has no fuzzy fallback. The returned list
/// keeps duplicates, so callers can treat `length != 1` as `noAsset`
/// (missing or ambiguous matches both fail closed).
List<String> matchingReleaseAssetNames(
  Iterable<String> assetNames,
  UpdatePlatform platform,
  SemVer version,
) {
  final expected = releaseAssetNameFor(platform, version);
  return <String>[
    for (final name in assetNames)
      if (name == expected) name,
  ];
}
