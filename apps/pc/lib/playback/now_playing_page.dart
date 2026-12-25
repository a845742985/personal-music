import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/playback/playback_controller.dart';
import 'package:personal_music_pc/playback/playback_widgets.dart';

/// Basic S1-03 now-playing page: cover/title/artist, mode button, transport,
/// progress and volume. Heart/plus menus/lyrics stay for S1-06 and beyond.
class NowPlayingPage extends StatelessWidget {
  const NowPlayingPage({
    super.key,
    required this.controller,
    required this.store,
  });

  final PlaybackController controller;
  final LibraryStore store;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('now-playing-page'),
      appBar: AppBar(
        title: const Text('正在播放'),
        leading: IconButton(
          key: const Key('now-playing-back'),
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final track = controller.currentTrack;
          final hasCurrent =
              !controller.isEmpty && controller.currentIndex >= 0;
          if (!hasCurrent) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.music_note, size: 64, color: Color(0xFF93A19B)),
                    SizedBox(height: 12),
                    Text(
                      '还没有正在播放的歌曲',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      '从所有歌曲里点一首歌开始播放。',
                      style: TextStyle(color: Color(0xFF5D6B66)),
                    ),
                  ],
                ),
              ),
            );
          }
          final title = track?.title ?? '未知曲目（不可用）';
          final artist = (track?.artist ?? '').trim();
          final subtitleParts = <String>[
            if (artist.isNotEmpty) artist,
            if (track == null || track.isMissing) '文件不可用',
          ];
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    PlaybackArtwork(store: store, track: track, size: 240),
                    const SizedBox(height: 20),
                    Text(
                      title,
                      key: const Key('now-playing-title'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subtitleParts.isEmpty
                          ? '未知艺术家'
                          : subtitleParts.join(' · '),
                      key: const Key('now-playing-artist'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 15,
                        color: Color(0xFF5D6B66),
                      ),
                    ),
                    const SizedBox(height: 24),
                    PlaybackModeButton(
                      controller: controller,
                      buttonKey: const Key('now-playing-mode'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        IconButton(
                          key: const Key('now-playing-prev'),
                          tooltip: '上一首',
                          iconSize: 32,
                          onPressed: controller.canPrevious
                              ? () => unawaited(controller.previous())
                              : null,
                          icon: const Icon(Icons.skip_previous),
                        ),
                        const SizedBox(width: 12),
                        IconButton.filled(
                          key: const Key('now-playing-play-pause'),
                          tooltip: controller.playing ? '暂停' : '播放',
                          iconSize: 34,
                          onPressed: controller.isEmpty
                              ? null
                              : () => unawaited(controller.togglePlay()),
                          icon: Icon(
                            controller.playing ? Icons.pause : Icons.play_arrow,
                          ),
                        ),
                        const SizedBox(width: 12),
                        IconButton(
                          key: const Key('now-playing-next'),
                          tooltip: '下一首',
                          iconSize: 32,
                          onPressed: controller.canNext
                              ? () => unawaited(controller.next())
                              : null,
                          icon: const Icon(Icons.skip_next),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: <Widget>[
                        SizedBox(
                          width: 46,
                          child: Text(
                            formatPlaybackClock(controller.positionMs),
                            key: const Key('now-playing-position'),
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF5D6B66),
                            ),
                          ),
                        ),
                        Expanded(
                          child: PlaybackProgressSlider(
                            controller: controller,
                            sliderKey: const Key('now-playing-progress'),
                          ),
                        ),
                        SizedBox(
                          width: 46,
                          child: Text(
                            formatPlaybackClock(controller.durationMs),
                            key: const Key('now-playing-duration'),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF5D6B66),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        Icon(
                          controller.volume <= 0.0001
                              ? Icons.volume_off
                              : Icons.volume_up,
                          size: 20,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: PlaybackVolumeSlider(
                            controller: controller,
                            sliderKey: const Key('now-playing-volume'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
