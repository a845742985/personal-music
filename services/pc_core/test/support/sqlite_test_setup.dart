import 'dart:ffi';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:sqlite3/open.dart';

bool _configured = false;

/// Configures package:sqlite3 to load an official SQLite DLL on Windows.
///
/// Resolution order:
/// 1. PM_SQLITE3_DLL environment variable (optional override).
/// 2. D:\toolchains\cache\sqlite3\sqlite3.dll (documented on-host cache).
/// 3. C:\Windows\System32\sqlite3.dll when present.
///
/// If none exists, package:sqlite3 keeps its default Windows lookup (for
/// example winsqlite3.dll). Call this once before opening any drift database.
void configureSqliteForTests() {
  if (_configured) return;
  _configured = true;
  // Tests intentionally create several independent in-memory databases in one
  // isolate; that is safe here, so silence drift's debug-only warning.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  if (!Platform.isWindows) return;

  final envDll = Platform.environment['PM_SQLITE3_DLL'];
  final candidates = <String>[
    if (envDll != null && envDll.isNotEmpty) envDll,
    r'D:\toolchains\cache\sqlite3\sqlite3.dll',
    r'C:\Windows\System32\sqlite3.dll',
  ];
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) {
      open.overrideFor(
        OperatingSystem.windows,
        () => DynamicLibrary.open(candidate),
      );
      return;
    }
  }
}
