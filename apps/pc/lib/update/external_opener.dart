import 'dart:io';

import 'package:personal_music_pc/app_info.dart';
import 'package:pm_update/pm_update.dart';

/// Opens one external URL in the system default browser.
///
/// Tests inject a recorder instead of this function; production only ever
/// calls it from an explicit user click on the repository/download/open
/// Releases buttons.
typedef ExternalUrlOpener = Future<bool> Function(Uri url);

/// Fixed allowlist: the source repository and the fixed Releases page only.
/// The GitHub API URL and arbitrary release notes links are never opened.
const Set<String> allowedExternalUrls = <String>{
  AppInfo.repositoryUrl,
  UpdatePolicy.releasesPageUrl,
};

/// Whether [url] is exactly one of the two fixed, trusted pages.
bool isAllowedExternalUrl(Uri url) {
  return url.scheme == 'https' &&
      !url.hasPort &&
      url.userInfo.isEmpty &&
      url.hasQuery == false &&
      url.hasFragment == false &&
      allowedExternalUrls.contains(url.toString());
}

/// Default Windows opener: hands the fixed HTTPS URL to the default browser
/// via the shell URL handler. Never called automatically by the app.
Future<bool> openExternalUrl(Uri url) async {
  if (!isAllowedExternalUrl(url)) return false;
  if (!Platform.isWindows) return false;
  try {
    await Process.start('rundll32.exe', <String>[
      'url.dll,FileProtocolHandler',
      url.toString(),
    ], mode: ProcessStartMode.detached);
    return true;
  } catch (_) {
    return false;
  }
}
