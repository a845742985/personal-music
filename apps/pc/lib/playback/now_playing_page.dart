import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/favorites/favorites_controller.dart';
import 'package:personal_music_pc/favorites/track_favorite_button.dart';
import 'package:personal_music_pc/playback/playback_controller.dart';
import 'package:personal_music_pc/playback/playback_widgets.dart';
import 'package:personal_music_pc/playlists/add_to_playlist_dialog.dart';

/// PC6 immersive now-playing page: cover/title/artist, heart (local favorite),
/// add-to-playlist, the single mode button, transport, progress and volume.
/// The page has one short entrance animation; heart/modal actions never rebuild
/// it, so the animation is not replayed and focus/progress are preserved.
class NowPlayingPage extends StatefulWidget {
  const NowPlayingPage({
    super.key,
    required this.controller,
    required this.store,
    required this.favorites,
    required this.onPlaylistsChanged,
  });

  final PlaybackController controller;
  final LibraryStore store;
  final FavoritesController favorites;
  final VoidCallback onPlaylistsChanged;

  @override
  State<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends State<NowPlayingPage> {
  final FocusNode _addFocus = FocusNode(debugLabel: 'now-playing-add-playlist');
  final FocusNode _favFocus = FocusNode(debugLabel: 'now-playing-fav');

  @override
  void dispose() {
    _addFocus.dispose();
    _favFocus.dispose();
    super.dispose();
  }

  Future<void> _openAddToPlaylist() async {
    final track = widget.controller.currentTrack;
    if (track == null) return;
    final outcome = await showAddToPlaylistDialog(
      context,
      store: widget.store,
      track: track,
    );
    if (!mounted) return;
    _addFocus.requestFocus();
    if (outcome == null) return;
    widget.onPlaylistsChanged();
    final message = outcome.created
        ? '已创建“${outcome.playlistName}”并添加这首歌'
        : '已添加到“${outcome.playlistName}”';
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Semantics(liveRegion: true, child: Text(message)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: <Widget>[
          IconButton(
            key: const Key('now-playing-back'),
            tooltip: '返回',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.expand_more, size: 28),
          ),
          const Expanded(
            child: Center(
              child: Text(
                '正在播放 · 来自电脑曲库',
                style: TextStyle(
                  fontSize: 12,
                  letterSpacing: 0.4,
                  color: Color(0xFF5D6B66),
                ),
              ),
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  Widget _actions(BuildContext context, LibraryTrack? track, String title) {
    final favorite = track == null
        ? IconButton(
            key: const Key('now-playing-fav'),
            tooltip: '收藏',
            iconSize: 30,
            onPressed: null,
            icon: const Icon(Icons.favorite_border),
          )
        : TrackFavoriteButton(
            key: const Key('now-playing-fav'),
            favorites: widget.favorites,
            focusNode: _favFocus,
            trackId: track.id,
            title: title,
            iconSize: 30,
          );
    final addButton = Semantics(
      button: true,
      label: '添加到歌单',
      onTap: track == null ? null : () => unawaited(_openAddToPlaylist()),
      excludeSemantics: true,
      child: Tooltip(
        message: '添加到歌单',
        child: TextButton.icon(
          key: const Key('now-playing-add-playlist'),
          focusNode: _addFocus,
          onPressed: track == null
              ? null
              : () => unawaited(_openAddToPlaylist()),
          icon: const Icon(Icons.add, size: 20),
          label: const Text('添加到歌单'),
        ),
      ),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[favorite, const SizedBox(width: 10), addButton],
    );
  }

  Widget _buildBody(BuildContext context) {
    final controller = widget.controller;
    final track = controller.currentTrack;
    final hasCurrent = !controller.isEmpty && controller.currentIndex >= 0;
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
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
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
    final artistText = subtitleParts.isEmpty
        ? '未知艺术家'
        : subtitleParts.join(' · ');
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 8, 28, 28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              // One-time entrance animation owned by this page. Heart/modal
              // interactions do not rebuild the page, so it is never replayed.
              TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: 1),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                builder: (context, value, child) => Opacity(
                  opacity: value,
                  child: Transform.translate(
                    offset: Offset(0, 12 * (1 - value)),
                    child: child,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    PlaybackArtwork(
                      store: widget.store,
                      track: track,
                      size: 270,
                    ),
                    const SizedBox(height: 18),
                    Text(
                      title,
                      key: const Key('now-playing-title'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      artistText,
                      key: const Key('now-playing-artist'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 15,
                        color: Color(0xFF5D6B66),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _actions(context, track, title),
                  ],
                ),
              ),
              const SizedBox(height: 18),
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
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('now-playing-page'),
      backgroundColor: const Color(0xFFF3F8F6),
      body: Stack(
        children: <Widget>[
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    Color(0xFFDCEBE4),
                    Color(0xFFF6F8F5),
                    Color(0xFFE7EFEA),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: <Widget>[
                _header(context),
                Expanded(
                  child: ListenableBuilder(
                    listenable: widget.controller,
                    builder: (context, _) => _buildBody(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
