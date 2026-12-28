import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/covers/cover_variants.dart';
import 'package:personal_music_pc/favorites/favorites_controller.dart';
import 'package:personal_music_pc/favorites/track_favorite_button.dart';

String _durationText(int? ms) {
  if (ms == null || ms < 0) return '--:--';
  final totalSeconds = ms ~/ 1000;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// One track row shared by the 收藏 and 最近播放 collections: cover variant,
/// title, artist/album, duration, heart and play. Missing rows stay visible
/// (marked 文件缺失) but cannot start playback.
class CollectionTrackRow extends StatelessWidget {
  const CollectionTrackRow({
    super.key,
    required this.store,
    required this.track,
    required this.favorites,
    required this.rowKey,
    required this.playKey,
    required this.favoriteKey,
    required this.onPlay,
    this.onToggleFavorite,
  });

  final LibraryStore store;
  final LibraryTrack track;
  final FavoritesController favorites;
  final Key rowKey;
  final Key playKey;
  final Key favoriteKey;

  /// Null when the track file is missing, which disables row/play taps.
  final VoidCallback? onPlay;

  /// Optional page-owned favorite toggle. When set, the page (not the heart
  /// button) reports write failures, because an optimistic unfavorite unmounts
  /// this row before the controller rolls back. Null keeps the button's own
  /// error SnackBar behavior used by the recent page and other surfaces.
  final Future<void> Function()? onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final artist = (track.artist ?? '').trim();
    final album = (track.album ?? '').trim();
    final parts = <String>[
      if (artist.isNotEmpty) artist,
      if (album.isNotEmpty) album,
      if (track.isMissing) '文件缺失',
    ];
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: rowKey,
        onTap: onPlay,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: <Widget>[
              _cover(),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: track.isMissing ? const Color(0xFF8A9691) : null,
                      ),
                    ),
                    if (parts.isNotEmpty)
                      Text(
                        parts.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF5D6B66),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _durationText(track.durationMs),
                style: const TextStyle(fontSize: 12, color: Color(0xFF5D6B66)),
              ),
              const SizedBox(width: 2),
              TrackFavoriteButton(
                key: favoriteKey,
                favorites: favorites,
                trackId: track.id,
                title: track.title,
                iconSize: 18,
                compact: true,
                onToggle: onToggleFavorite,
              ),
              IconButton(
                key: playKey,
                tooltip: onPlay == null ? '文件缺失，无法播放' : '播放 ${track.title}',
                onPressed: onPlay,
                icon: const Icon(Icons.play_arrow, size: 20),
                constraints: const BoxConstraints.tightFor(
                  width: 34,
                  height: 34,
                ),
                padding: const EdgeInsets.all(6),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cover() {
    const size = 44.0;
    Widget placeholder() => Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFDCE7E2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Icon(Icons.music_note, size: 22, color: Color(0xFF2F6B5F)),
    );
    final path = store.coverFilePath(track, size: coverVariantSizeFor(size));
    if (path != null) {
      final file = File(path);
      if (file.existsSync()) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Image.file(
            file,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => placeholder(),
          ),
        );
      }
    }
    return placeholder();
  }
}
