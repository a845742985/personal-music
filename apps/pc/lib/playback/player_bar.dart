import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/favorites/favorites_controller.dart';
import 'package:personal_music_pc/favorites/track_favorite_button.dart';
import 'package:personal_music_pc/playback/playback_controller.dart';
import 'package:personal_music_pc/playback/playback_widgets.dart';

/// Bottom player bar: now-playing info, one mode button, transport controls,
/// progress, queue toggle and volume. Everything is a projection of
/// [PlaybackController]; no second playback state exists in the widget tree.
class PlayerBar extends StatefulWidget {
  const PlayerBar({
    super.key,
    required this.controller,
    required this.store,
    required this.favorites,
    required this.queueOpen,
    required this.onToggleQueue,
    required this.onOpenNowPlaying,
  });

  final PlaybackController controller;
  final LibraryStore store;
  final FavoritesController favorites;
  final bool queueOpen;
  final VoidCallback onToggleQueue;
  final VoidCallback onOpenNowPlaying;

  @override
  State<PlayerBar> createState() => _PlayerBarState();
}

class _PlayerBarState extends State<PlayerBar> {
  @override
  Widget build(BuildContext context) {
    return Material(
      key: const Key('player-bar'),
      color: const Color(0xFFF9FBFA),
      elevation: 8,
      child: Container(
        height: 100,
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Color(0xFFD7E2DC))),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final controller = widget.controller;
            final current = controller.currentTrack;
            final hasCurrent =
                !controller.isEmpty && controller.currentIndex >= 0;
            final title =
                current?.title ?? (hasCurrent ? '未知曲目（不可用）' : '队列为空 · 未在播放');
            final artist = (current?.artist ?? '').trim();
            final subtitle = hasCurrent
                ? <String>[
                    if (artist.isNotEmpty) artist else '未知艺术家',
                    if (current == null || current.isMissing) '文件不可用',
                  ].join(' · ')
                : '从音乐库选择歌曲播放';
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Expanded(
                  flex: 3,
                  child: Row(
                    children: <Widget>[
                      PlaybackArtwork(
                        store: widget.store,
                        track: current,
                        size: 48,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              title,
                              key: const Key('player-title'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              key: const Key('player-artist'),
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
                      if (hasCurrent && current != null)
                        TrackFavoriteButton(
                          key: const Key('player-fav'),
                          favorites: widget.favorites,
                          trackId: current.id,
                          title: title,
                          iconSize: 18,
                          compact: true,
                        )
                      else
                        IconButton(
                          key: const Key('player-fav'),
                          tooltip: '收藏',
                          onPressed: null,
                          icon: const Icon(Icons.favorite_border, size: 18),
                        ),
                      IconButton(
                        key: const Key('player-open-now-playing'),
                        tooltip: '打开正在播放',
                        onPressed: hasCurrent ? widget.onOpenNowPlaying : null,
                        icon: const Icon(Icons.open_in_full, size: 18),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          PlaybackModeButton(
                            controller: controller,
                            buttonKey: const Key('player-mode'),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            key: const Key('player-prev'),
                            tooltip: '上一首',
                            onPressed: controller.canPrevious
                                ? () => unawaited(controller.previous())
                                : null,
                            icon: const Icon(Icons.skip_previous),
                          ),
                          IconButton(
                            key: const Key('player-play-pause'),
                            tooltip: controller.playing ? '暂停' : '播放',
                            onPressed: controller.isEmpty
                                ? null
                                : () => unawaited(controller.togglePlay()),
                            icon: SizedBox(
                              width: 28,
                              height: 28,
                              child: DecoratedBox(
                                decoration: const BoxDecoration(
                                  color: Color(0xFF2F6B5F),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  controller.playing
                                      ? Icons.pause
                                      : Icons.play_arrow,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            key: const Key('player-next'),
                            tooltip: '下一首',
                            onPressed: controller.canNext
                                ? () => unawaited(controller.next())
                                : null,
                            icon: const Icon(Icons.skip_next),
                          ),
                        ],
                      ),
                      Row(
                        children: <Widget>[
                          SizedBox(
                            width: 42,
                            child: Text(
                              formatPlaybackClock(controller.positionMs),
                              key: const Key('player-position'),
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF5D6B66),
                              ),
                            ),
                          ),
                          Expanded(
                            child: PlaybackProgressSlider(
                              controller: controller,
                              sliderKey: const Key('player-progress'),
                            ),
                          ),
                          SizedBox(
                            width: 42,
                            child: Text(
                              formatPlaybackClock(controller.durationMs),
                              key: const Key('player-duration'),
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF5D6B66),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 300,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      IconButton(
                        key: const Key('player-queue-toggle'),
                        tooltip: '播放队列',
                        isSelected: widget.queueOpen,
                        onPressed: widget.onToggleQueue,
                        icon: const Icon(Icons.queue_music, size: 22),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        key: const Key('player-mute'),
                        tooltip: controller.volume <= 0.0001 ? '静音' : '音量',
                        onPressed: controller.volume <= 0.0001
                            ? () => unawaited(controller.setVolume(1.0))
                            : () => unawaited(controller.setVolume(0.0)),
                        icon: Icon(
                          controller.volume <= 0.0001
                              ? Icons.volume_off
                              : Icons.volume_up,
                          size: 20,
                        ),
                      ),
                      Expanded(
                        child: PlaybackVolumeSlider(
                          controller: controller,
                          sliderKey: const Key('player-volume'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
