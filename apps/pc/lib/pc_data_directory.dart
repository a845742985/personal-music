import 'dart:io';

import 'package:path/path.dart' as p;

/// Resolves the PC data directory shared by the library database, view prefs
/// and the update-check state: `PM_PC_DATA_DIR` when set, otherwise
/// `%LOCALAPPDATA%\personal-music`.
///
/// Throws [StateError] when neither variable is available; callers that must
/// keep running without persistence (for example update preferences in main)
/// catch this and degrade closed.
String defaultPcDataDirectory() {
  final override = Platform.environment['PM_PC_DATA_DIR'];
  if (override != null && override.trim().isNotEmpty) {
    return override.trim();
  }
  final local = Platform.environment['LOCALAPPDATA'];
  if (local == null || local.trim().isEmpty) {
    throw StateError('无法定位 LOCALAPPDATA 应用数据目录');
  }
  return p.join(local, 'personal-music');
}
