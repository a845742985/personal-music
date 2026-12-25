import 'package:pc_core/pc_core.dart';

const String kDefaultNewPlaylistBaseName = '我的歌单';

/// Prefill for the "新建歌单" form: `我的歌单`, then `我的歌单 2`, `我的歌单 3`...
String nextCreatePlaylistName(Iterable<String> existingNames) {
  final taken = existingNames.map((name) => name.trim()).toSet();
  if (!taken.contains(kDefaultNewPlaylistBaseName)) {
    return kDefaultNewPlaylistBaseName;
  }
  for (var index = 2; ; index++) {
    final candidate = '$kDefaultNewPlaylistBaseName $index';
    if (!taken.contains(candidate)) return candidate;
  }
}

String _foldPlaylistQuery(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

/// Search by name or description (case/whitespace folded); empty query keeps
/// the given order and does not copy unnecessary data.
List<PlaylistSummary> filterPlaylistsForPicker(
  List<PlaylistSummary> playlists,
  String query,
) {
  final folded = _foldPlaylistQuery(query);
  if (folded.isEmpty) return playlists;
  return playlists
      .where(
        (playlist) =>
            _foldPlaylistQuery(playlist.name).contains(folded) ||
            _foldPlaylistQuery(playlist.description).contains(folded),
      )
      .toList(growable: false);
}
