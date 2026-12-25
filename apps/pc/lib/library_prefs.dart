import 'dart:convert';
import 'dart:io';

import 'package:pc_core/pc_core.dart';

/// Default sort for All Songs; custom order is the canonical library order.
const TrackSort defaultLibrarySort = TrackSort(
  field: TrackSortField.custom,
  direction: SortDirection.asc,
);

SortDirection defaultDirectionForField(TrackSortField field) {
  return field == TrackSortField.recentlyAdded
      ? SortDirection.desc
      : SortDirection.asc;
}

/// Small JSON file store for PC-local view preferences (currently sort order).
/// Not part of the library database; failure to read/write falls back safely.
class LibraryPrefsStore {
  LibraryPrefsStore(this.file);

  final File file;

  Future<TrackSort> load() async {
    try {
      if (!await file.exists()) return defaultLibrarySort;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return defaultLibrarySort;
      final fieldName = decoded['sortField'];
      final directionName = decoded['sortDirection'];
      final field = TrackSortField.values.firstWhere(
        (value) => value.name == fieldName,
        orElse: () => TrackSortField.custom,
      );
      final direction = SortDirection.values.firstWhere(
        (value) => value.name == directionName,
        orElse: () => defaultDirectionForField(field),
      );
      return TrackSort(
        field: field,
        direction: field == TrackSortField.custom
            ? SortDirection.asc
            : direction,
      );
    } catch (_) {
      return defaultLibrarySort;
    }
  }

  Future<void> save(TrackSort sort) async {
    try {
      await file.parent.create(recursive: true);
      final payload = jsonEncode(<String, String>{
        'sortField': sort.field.name,
        'sortDirection': sort.direction.name,
      });
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(payload, flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await temp.rename(file.path);
    } catch (_) {
      // Preferences are best-effort; the current sort stays usable in memory.
    }
  }
}

/// One piece of the library resolved as the currently playing track.
class PcCurrentTrack {
  const PcCurrentTrack({this.trackId, required this.title, this.artist});

  /// Library track id when the playing file belongs to the library; null for
  /// external files (e.g. selected in the audio probe and outside roots).
  final String? trackId;
  final String title;
  final String? artist;

  @override
  bool operator ==(Object other) =>
      other is PcCurrentTrack &&
      other.trackId == trackId &&
      other.title == title &&
      other.artist == artist;

  @override
  int get hashCode => Object.hash(trackId, title, artist);
}

/// Absolute file path for a library row using its root.
String libraryTrackFilePath(LibraryRoot root, LibraryTrack track) {
  final normalizedRoot = root.path;
  final separator = Platform.pathSeparator;
  final relative = track.relativePath.replaceAll('/', separator);
  final trimmedRoot =
      normalizedRoot.endsWith(separator) || normalizedRoot.endsWith('/')
      ? normalizedRoot.substring(0, normalizedRoot.length - 1)
      : normalizedRoot;
  return '$trimmedRoot$separator$relative';
}
