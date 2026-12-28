import 'dart:convert';

import 'models.dart';
import 'policy.dart';
import 'release_asset.dart';
import 'semver.dart';

/// Internal result of interpreting one HTTP 200 release body.
final class ReleaseCheckOutcome {
  /// Creates an outcome for a definitive release result.
  const ReleaseCheckOutcome.result(
    UpdateStatus lastResult,
    UpdateReason reason, {
    UpdateRelease? release,
  }) : this._(
         lastResult: lastResult,
         reason: reason,
         release: release,
         rateLimitedUntil: null,
       );

  const ReleaseCheckOutcome._({
    required this.lastResult,
    required this.reason,
    this.release,
    this.rateLimitedUntil,
  });

  /// A failed check with no release details.
  const ReleaseCheckOutcome.failed(UpdateReason reason)
    : this._(lastResult: UpdateStatus.failed, reason: reason);

  /// A `noRelease` result (HTTP 404, draft or pre-release).
  const ReleaseCheckOutcome.noRelease(UpdateReason reason)
    : this._(lastResult: UpdateStatus.noRelease, reason: reason);

  /// A rate-limited result with its pause end.
  const ReleaseCheckOutcome.rateLimited(DateTime until)
    : this._(
        lastResult: UpdateStatus.rateLimited,
        reason: UpdateReason.rateLimited,
        rateLimitedUntil: until,
      );

  final UpdateStatus lastResult;
  final UpdateReason reason;
  final UpdateRelease? release;
  final DateTime? rateLimitedUntil;
}

/// Cleans remote text for plain-text display without interpreting markup.
///
/// - `\r\n` / `\r` become `\n`.
/// - Control characters are removed; newlines and tabs are kept (or turned
///   into spaces when [singleLine] is true).
/// - Leading/trailing whitespace is trimmed.
/// - Text longer than [maxRunes] code points is cut to [maxRunes] code points
///   including a trailing ellipsis.
/// - HTML tags, entities and URLs are left exactly as text; nothing is parsed,
///   resolved or followed.
String sanitizePlainText(
  String? raw, {
  required int maxRunes,
  bool singleLine = false,
}) {
  if (raw == null || raw.isEmpty || maxRunes <= 0) {
    return '';
  }
  final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final buffer = StringBuffer();
  for (final rune in normalized.runes) {
    if (rune == 0x0A) {
      buffer.write(singleLine ? ' ' : '\n');
      continue;
    }
    if (rune == 0x09) {
      buffer.write(singleLine ? ' ' : '\t');
      continue;
    }
    final isControl =
        rune < 0x20 || rune == 0x7F || (rune >= 0x80 && rune <= 0x9F);
    if (isControl) {
      continue;
    }
    buffer.writeCharCode(rune);
  }
  final cleaned = buffer.toString().trim();
  if (cleaned.isEmpty) {
    return '';
  }
  final runes = cleaned.runes.toList(growable: false);
  if (runes.length <= maxRunes) {
    return cleaned;
  }
  if (maxRunes == 1) {
    return String.fromCharCodes(runes.take(1));
  }
  final prefix = String.fromCharCodes(runes.take(maxRunes - 1));
  return '$prefix…';
}

/// Lower-cases header names and trims values for case-insensitive lookups.
Map<String, String> normalizeHeaderMap(Map<String, String> headers) {
  final normalized = <String, String>{};
  headers.forEach((key, value) {
    normalized[key.trim().toLowerCase()] = value.trim();
  });
  return normalized;
}

/// Parses a `Retry-After` value: non-negative integer seconds or an HTTP-date.
///
/// Supported HTTP-date forms: IMF-fixdate, obsolete RFC 850 and asctime
/// (`GMT`/`UTC`). Anything else returns `null`.
DateTime? parseRetryAfterHeader(String? raw, DateTime now) {
  if (raw == null) {
    return null;
  }
  final value = raw.trim();
  if (value.isEmpty) {
    return null;
  }
  if (_delaySecondsPattern.hasMatch(value)) {
    final seconds = int.tryParse(value);
    if (seconds == null) {
      return null;
    }
    try {
      return now.add(Duration(seconds: seconds));
    } catch (_) {
      return null;
    }
  }
  return parseHttpDateHeader(value);
}

final RegExp _delaySecondsPattern = RegExp(r'^[0-9]+$');

/// Parses an HTTP-date (IMF-fixdate, RFC 850 or asctime) as UTC, or `null`.
DateTime? parseHttpDateHeader(String raw) {
  final value = raw.trim();
  final imf = _imfFixdatePattern.firstMatch(value);
  if (imf != null) {
    return _buildUtcDate(
      year: int.parse(imf.group(3)!),
      monthName: imf.group(2)!,
      day: int.parse(imf.group(1)!),
      hour: int.parse(imf.group(4)!),
      minute: int.parse(imf.group(5)!),
      second: int.parse(imf.group(6)!),
    );
  }
  final rfc850 = _rfc850Pattern.firstMatch(value);
  if (rfc850 != null) {
    final shortYear = int.parse(rfc850.group(3)!);
    final year = shortYear >= 70 ? 1900 + shortYear : 2000 + shortYear;
    return _buildUtcDate(
      year: year,
      monthName: rfc850.group(2)!,
      day: int.parse(rfc850.group(1)!),
      hour: int.parse(rfc850.group(4)!),
      minute: int.parse(rfc850.group(5)!),
      second: int.parse(rfc850.group(6)!),
    );
  }
  final asctime = _asctimePattern.firstMatch(value);
  if (asctime != null) {
    return _buildUtcDate(
      year: int.parse(asctime.group(6)!),
      monthName: asctime.group(1)!,
      day: int.parse(asctime.group(2)!),
      hour: int.parse(asctime.group(3)!),
      minute: int.parse(asctime.group(4)!),
      second: int.parse(asctime.group(5)!),
    );
  }
  return null;
}

final RegExp _imfFixdatePattern = RegExp(
  r'^[A-Za-z]{3},\s+([0-9]{1,2})\s+([A-Za-z]{3})\s+([0-9]{4})\s+'
  r'([0-9]{2}):([0-9]{2}):([0-9]{2})\s+(?:GMT|UTC)$',
  caseSensitive: false,
);
final RegExp _rfc850Pattern = RegExp(
  r'^[A-Za-z]{6,9},\s+([0-9]{2})-([A-Za-z]{3})-([0-9]{2})\s+'
  r'([0-9]{2}):([0-9]{2}):([0-9]{2})\s+(?:GMT|UTC)$',
  caseSensitive: false,
);
final RegExp _asctimePattern = RegExp(
  r'^[A-Za-z]{3}\s+([A-Za-z]{3})\s+([0-9]{1,2})\s+'
  r'([0-9]{2}):([0-9]{2}):([0-9]{2})\s+([0-9]{4})$',
  caseSensitive: false,
);

const Map<String, int> _monthNumbers = <String, int>{
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

DateTime? _buildUtcDate({
  required int year,
  required String monthName,
  required int day,
  required int hour,
  required int minute,
  required int second,
}) {
  final month = _monthNumbers[monthName.toLowerCase()];
  if (month == null || year < 0 || day < 1 || hour > 23 || minute > 59) {
    return null;
  }
  if (second > 59) {
    return null;
  }
  final value = DateTime.utc(year, month, day, hour, minute, second);
  if (value.year != year ||
      value.month != month ||
      value.day != day ||
      value.hour != hour ||
      value.minute != minute ||
      value.second != second) {
    return null;
  }
  return value;
}

/// Computes the rate-limit pause end from GitHub headers.
///
/// Uses `Retry-After` (seconds or HTTP-date) and `x-ratelimit-reset` (Unix
/// epoch seconds). When both are valid the later instant wins, so both signals
/// are respected. With neither valid the pause defaults to 60 seconds.
DateTime computeRateLimitUntil(Map<String, String> headers, DateTime now) {
  final normalized = normalizeHeaderMap(headers);
  final retryAfter = parseRetryAfterHeader(normalized['retry-after'], now);
  final reset = _parseRateLimitReset(normalized['x-ratelimit-reset']);
  if (retryAfter != null && reset != null) {
    return reset.isAfter(retryAfter) ? reset : retryAfter;
  }
  if (retryAfter != null) {
    return retryAfter;
  }
  if (reset != null) {
    return reset;
  }
  return now.add(UpdatePolicy.defaultRateLimitPause);
}

DateTime? _parseRateLimitReset(String? raw) {
  if (raw == null) {
    return null;
  }
  final seconds = int.tryParse(raw.trim());
  if (seconds == null || seconds < 0) {
    return null;
  }
  try {
    return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
  } catch (_) {
    return null;
  }
}

/// Interprets a HTTP 200 `/releases/latest` JSON body.
///
/// `draft`/`prerelease` map to `noRelease`; a tag that is not exactly
/// `vMAJOR.MINOR.PATCH` maps to `failed` with [UpdateReason.invalidTag].
/// The version comparison happens before asset matching: assets are only
/// consulted when the release is newer than the local version. The release
/// is newer and has exactly one matching asset name => `updateAvailable`; zero
/// or several matches => `noAsset` (fail closed). Remote URLs are ignored.
ReleaseCheckOutcome interpretReleaseBody({
  required String body,
  required SemVer? localVersion,
  required UpdatePlatform platform,
}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on FormatException {
    return const ReleaseCheckOutcome.failed(UpdateReason.invalidJson);
  }
  if (decoded is! Map<String, dynamic>) {
    return const ReleaseCheckOutcome.failed(UpdateReason.invalidJson);
  }
  if (decoded['draft'] == true) {
    return const ReleaseCheckOutcome.noRelease(UpdateReason.draftRelease);
  }
  if (decoded['prerelease'] == true) {
    return const ReleaseCheckOutcome.noRelease(UpdateReason.prereleaseRelease);
  }
  final rawTag = decoded['tag_name'];
  if (rawTag is! String) {
    return const ReleaseCheckOutcome.failed(UpdateReason.invalidTag);
  }
  final version = SemVer.tryParseReleaseTag(rawTag);
  if (version == null) {
    return const ReleaseCheckOutcome.failed(UpdateReason.invalidTag);
  }
  final rawAssets = decoded['assets'];
  final assetNames = <String>[];
  if (rawAssets != null) {
    if (rawAssets is! List<Object?>) {
      return const ReleaseCheckOutcome.failed(UpdateReason.invalidJson);
    }
    for (final asset in rawAssets) {
      if (asset is Map<String, dynamic>) {
        final assetName = asset['name'];
        if (assetName is String) {
          assetNames.add(assetName);
        }
      }
    }
  }
  final rawName = decoded['name'];
  final sanitizedName = sanitizePlainText(
    rawName is String ? rawName : null,
    maxRunes: UpdatePolicy.maxReleaseNameRunes,
    singleLine: true,
  );
  final releaseName = sanitizedName.isEmpty ? rawTag : sanitizedName;
  final rawNotes = decoded['body'];
  final notes = sanitizePlainText(
    rawNotes is String ? rawNotes : null,
    maxRunes: UpdatePolicy.maxReleaseNotesRunes,
  );
  final rawPublished = decoded['published_at'];
  final published = rawPublished is String
      ? sanitizePlainText(rawPublished, maxRunes: 64, singleLine: true)
      : '';
  final baseRelease = UpdateRelease(
    version: version,
    tagName: rawTag,
    releaseName: releaseName,
    notes: notes,
    publishedAt: published.isEmpty ? null : published,
  );
  final local = localVersion;
  if (local == null) {
    return const ReleaseCheckOutcome.failed(UpdateReason.invalidLocalVersion);
  }
  final comparison = version.compareTo(local);
  if (comparison == 0) {
    return ReleaseCheckOutcome.result(
      UpdateStatus.upToDate,
      UpdateReason.none,
      release: baseRelease,
    );
  }
  if (comparison < 0) {
    return ReleaseCheckOutcome.result(
      UpdateStatus.currentNewer,
      UpdateReason.none,
      release: baseRelease,
    );
  }
  final matches = matchingReleaseAssetNames(assetNames, platform, version);
  if (matches.length == 1) {
    return ReleaseCheckOutcome.result(
      UpdateStatus.updateAvailable,
      UpdateReason.none,
      release: baseRelease.withAssetName(matches.single),
    );
  }
  if (matches.isEmpty) {
    return ReleaseCheckOutcome.result(
      UpdateStatus.noAsset,
      UpdateReason.assetMissing,
      release: baseRelease,
    );
  }
  return ReleaseCheckOutcome.result(
    UpdateStatus.noAsset,
    UpdateReason.assetDuplicate,
    release: baseRelease,
  );
}
