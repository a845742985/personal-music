import 'dart:math';

const int playlistNameMaxLength = 60;
const int playlistDescriptionMaxLength = 300;

/// Validation error for a playlist name, or null when valid.
///
/// The service layer uses the same trimmed-length rules; these exact messages
/// are shown inline by the PC7/PC8 forms.
String? playlistNameError(String raw) {
  final name = raw.trim();
  if (name.isEmpty) return '请输入歌单名称';
  if (name.length > playlistNameMaxLength) return '歌单名称不能超过 60 个字';
  return null;
}

/// Validation error for a playlist description, or null when valid.
String? playlistDescriptionError(String raw) {
  if (raw.trim().length > playlistDescriptionMaxLength) {
    return '描述不能超过 300 个字';
  }
  return null;
}

String formatDefaultPlaylistName(DateTime now) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '播放队列 ${now.year}-${two(now.month)}-${two(now.day)} '
      '${two(now.hour)}:${two(now.minute)}';
}

/// Default queue-save name, adding （2）, （3）... when the base name is taken.
String defaultPlaylistName(DateTime now, Iterable<String> existingNames) {
  final base = formatDefaultPlaylistName(now);
  final used = existingNames.map((name) => name.trim()).toSet();
  if (!used.contains(base)) return base;
  for (var ordinal = 2; ; ordinal++) {
    final candidate = '$base（$ordinal）';
    if (!used.contains(candidate)) return candidate;
  }
}

/// Queue track IDs in first-occurrence order (queue snapshot for PC7).
List<String> dedupeQueueTrackIds(Iterable<String> queueTrackIds) {
  final seen = <String>{};
  final unique = <String>[];
  for (final id in queueTrackIds) {
    if (seen.add(id)) unique.add(id);
  }
  return unique;
}

/// Number of duplicate entries the queue snapshot will drop.
int queueDuplicateCount(Iterable<String> queueTrackIds) {
  final ids = queueTrackIds.toList(growable: false);
  return ids.length - dedupeQueueTrackIds(ids).length;
}

/// Non-deterministic request ID reused for all retries of one create form.
String newPlaylistRequestId({Random? random}) {
  final source = random ?? Random.secure();
  final timestamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final salt = source.nextInt(0x7fffffff).toRadixString(36);
  return 'playlist-$timestamp-$salt';
}
