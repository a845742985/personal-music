import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:personal_music_pc/pc_data_directory.dart';
import 'package:pm_update/pm_update.dart';

/// [UpdatePrefsStore] backed by `<PC data dir>/update_state.json`.
///
/// The JSON document is owned by `pm_update`; this store only persists the
/// raw string. Missing, unreadable or corrupted data loads as `null` (the core
/// then starts from defaults). Saves are written to a unique temporary file
/// and renamed over the target; errors propagate so the core can ignore them
/// (update state is best-effort, never allowed to break the app).
class FileUpdatePrefsStore implements UpdatePrefsStore {
  FileUpdatePrefsStore(this.file);

  /// Default location beside `library.sqlite` and `library_view.json`.
  factory FileUpdatePrefsStore.defaultLocation() {
    return FileUpdatePrefsStore(
      File(p.join(defaultPcDataDirectory(), fileName)),
    );
  }

  /// File name inside the PC data directory.
  static const String fileName = 'update_state.json';

  /// Target file.
  final File file;

  int _writeCounter = 0;

  @override
  Future<String?> load() async {
    try {
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final Object? decoded;
      try {
        decoded = jsonDecode(raw);
      } on FormatException {
        return null;
      }
      if (decoded is! Map) return null;
      return raw;
    } catch (_) {
      // Unreadable/corrupt state falls back to defaults; never throws.
      return null;
    }
  }

  @override
  Future<void> save(String data) async {
    await file.parent.create(recursive: true);
    _writeCounter++;
    final temp = File(
      '${file.path}.$pid.$_writeCounter.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    try {
      await temp.writeAsString(data, flush: true);
      // Same-volume temp+rename. File.rename replaces an existing target on
      // Windows (MoveFileEx REPLACE_EXISTING) and POSIX.
      await temp.rename(file.path);
    } catch (_) {
      try {
        if (await temp.exists()) await temp.delete();
      } catch (_) {
        // Best-effort cleanup of the temp file.
      }
      rethrow;
    }
  }
}
