import 'dart:convert';
import 'dart:io';

import 'package:pc_core/pc_core.dart';
import 'package:pm_domain/pm_domain.dart';
import 'package:personal_music_pc/playback/output_device.dart';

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

/// Small JSON file store for PC-local view preferences: sort order, the PC
/// output-device selection (`state.pc.output`), and the shared EQ state
/// (`state.eq`). Settings and the EQ dialog read the same persisted output
/// value. Not part of the library database; failures fall back safely and
/// unknown keys are preserved when saving.
class LibraryPrefsStore {
  LibraryPrefsStore(this.file);

  final File file;

  /// Serializes read-modify-write preference saves on this store so a sort
  /// save and an output-device save cannot clobber each other.
  Future<void> _writeChain = Future<void>.value();
  int _writeCounter = 0;

  Future<Map<String, dynamic>?> _readMap() async {
    try {
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      return Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeMap(Map<String, dynamic> map) async {
    try {
      await file.parent.create(recursive: true);
      _writeCounter++;
      final temp = File(
        '${file.path}.$pid.$_writeCounter.${DateTime.now().microsecondsSinceEpoch}.tmp',
      );
      await temp.writeAsString(jsonEncode(map), flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await temp.rename(file.path);
    } catch (_) {
      // Preferences are best-effort; the in-memory state stays usable.
    }
  }

  Future<void> _mutate(void Function(Map<String, dynamic> map) change) {
    final next = _writeChain.then((_) async {
      final map = await _readMap() ?? <String, dynamic>{};
      change(map);
      await _writeMap(map);
    });
    _writeChain = next.catchError((_) {});
    return next;
  }

  Future<TrackSort> load() async {
    try {
      final decoded = await _readMap();
      if (decoded == null) return defaultLibrarySort;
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

  Future<void> save(TrackSort sort) {
    return _mutate((map) {
      map['sortField'] = sort.field.name;
      map['sortDirection'] = sort.direction.name;
    });
  }

  /// Loads the persisted PC output selection. Missing/malformed values fall
  /// back to `follow` (which stores no device id).
  Future<OutputSelection> loadOutputSelection() async {
    final map = await _readMap();
    final output = map?['output'];
    if (output is! Map) return OutputSelection.followSelection;
    final mode = output['mode'];
    if (mode != 'explicit') return OutputSelection.followSelection;
    final id = output['id'];
    final name = output['name'];
    final container = output['container'];
    if (id is! String || id.trim().isEmpty) {
      return OutputSelection.followSelection;
    }
    // An endpoint can rarely expose an empty friendly name; keep the binding
    // by id and fall back to the id for display instead of dropping to follow.
    final displayName = name is String && name.trim().isNotEmpty ? name : id;
    return OutputSelection.explicit(
      deviceId: id,
      name: displayName,
      container: container is String ? container : '',
    );
  }

  /// Saves the output selection without touching other preference keys.
  /// `follow` deliberately stores no device id (PC1).
  Future<void> saveOutputSelection(OutputSelection selection) {
    return _mutate((map) {
      if (selection.isExplicit) {
        map['output'] = <String, String>{
          'mode': 'explicit',
          'id': selection.deviceId!,
          'name': selection.name!,
          'container': selection.container ?? '',
        };
      } else {
        map['output'] = <String, String>{'mode': 'follow'};
      }
    });
  }

  /// Loads shared EQ state (`state.eq`). Missing/malformed values fall back to
  /// the flat default; the output and sort keys are never touched by EQ.
  Future<EqSettings> loadEqSettings() async {
    final map = await _readMap();
    return EqSettings.tryFromJson(map?['eq']) ?? EqSettings.flat();
  }

  /// Saves EQ state without touching sort/output or unknown keys.
  Future<void> saveEqSettings(EqSettings settings) {
    return _mutate((map) {
      map['eq'] = settings.toJson();
    });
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
