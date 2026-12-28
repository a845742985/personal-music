import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/collections/collection_track_row.dart';
import 'package:personal_music_pc/favorites/favorites_controller.dart';

/// Loads recently played tracks newest first. The default reads the store;
/// tests may inject a failing loader to exercise the error/retry state.
typedef RecentTracksLoader = Future<List<LibraryTrack>> Function();

/// PC-local recent plays page (S2-04): newest first from `recent_plays`,
/// missing rows stay listed but cannot start playback, and the list reloads
/// whenever PlaybackController reports a new play session.
class RecentPage extends StatefulWidget {
  const RecentPage({
    super.key,
    required this.store,
    required this.favorites,
    required this.onPlayCollection,
    required this.recentRevision,
    this.onOpenAllSongs,
    this.loadTracks,
  });

  final LibraryStore store;
  final FavoritesController favorites;

  /// Plays [ids] as one queue context starting at [startTrackId].
  final Future<void> Function(List<String> ids, String startTrackId)
  onPlayCollection;

  /// Incremented by PlaybackController after a new play session has been
  /// recorded, so the page never reloads from a stale snapshot.
  final ValueListenable<int> recentRevision;
  final VoidCallback? onOpenAllSongs;
  final RecentTracksLoader? loadTracks;

  @override
  State<RecentPage> createState() => _RecentPageState();
}

class _RecentPageState extends State<RecentPage> {
  List<LibraryTrack> _tracks = <LibraryTrack>[];
  bool _loading = true;
  String? _loadError;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    widget.recentRevision.addListener(_onRecentChanged);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant RecentPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recentRevision != widget.recentRevision) {
      oldWidget.recentRevision.removeListener(_onRecentChanged);
      widget.recentRevision.addListener(_onRecentChanged);
    }
    if (oldWidget.store != widget.store ||
        oldWidget.loadTracks != widget.loadTracks) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    widget.recentRevision.removeListener(_onRecentChanged);
    super.dispose();
  }

  void _onRecentChanged() {
    if (!mounted) return;
    // Silent reload: keep the previous list visible until the fresh rows
    // arrive so a track change does not flash the loading state.
    unawaited(_load(silent: true));
  }

  Future<void> _load({bool silent = false}) async {
    final generation = ++_loadGeneration;
    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final tracks =
          await (widget.loadTracks ??
              () => widget.store.listRecentTracks(limit: 100))();
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _tracks = tracks;
        _loading = false;
        _loadError = null;
      });
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _loadError = '加载最近播放失败，请重试';
      });
    }
  }

  List<LibraryTrack> _playableTracks() =>
      _tracks.where((track) => !track.isMissing).toList(growable: false);

  Future<void> _playAll() async {
    final playable = _playableTracks();
    if (playable.isEmpty) return;
    await widget.onPlayCollection(
      playable.map((track) => track.id).toList(growable: false),
      playable.first.id,
    );
  }

  Future<void> _playTrack(LibraryTrack track) async {
    if (track.isMissing) return;
    final playable = _playableTracks();
    if (playable.isEmpty || !playable.any((item) => item.id == track.id)) {
      return;
    }
    await widget.onPlayCollection(
      playable.map((item) => item.id).toList(growable: false),
      track.id,
    );
  }

  Widget _header(List<LibraryTrack> playable) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(
                child: Text(
                  '最近播放',
                  key: Key('recent-title'),
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
              ),
              FilledButton.icon(
                key: const Key('recent-play-all'),
                onPressed: playable.isEmpty || _loading
                    ? null
                    : () => unawaited(_playAll()),
                icon: const Icon(Icons.play_arrow, size: 18),
                label: const Text('播放全部'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${_tracks.length} 首歌曲 · 最新在前',
            key: const Key('recent-count'),
            style: const TextStyle(fontSize: 12, color: Color(0xFF5D6B66)),
          ),
          if (_loadError != null && _tracks.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    _loadError!,
                    key: const Key('recent-banner-error'),
                    style: const TextStyle(color: Color(0xFFB3261E)),
                  ),
                ),
                TextButton(
                  key: const Key('recent-banner-retry'),
                  onPressed: () => unawaited(_load()),
                  child: const Text('重试'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.history, size: 42, color: Color(0xFF93A19B)),
            const SizedBox(height: 8),
            const Text(
              '最近没有播放记录',
              key: Key('recent-empty'),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            const Text(
              '播放歌曲后，这里会按最近播放时间列出。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Color(0xFF5D6B66)),
            ),
            if (widget.onOpenAllSongs != null) ...<Widget>[
              const SizedBox(height: 12),
              OutlinedButton(
                key: const Key('recent-go-all-songs'),
                onPressed: widget.onOpenAllSongs,
                child: const Text('去所有歌曲'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _body(List<LibraryTrack> playable) {
    if (_loading && _tracks.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(key: Key('recent-loading')),
      );
    }
    if (_loadError != null && _tracks.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(_loadError!, key: const Key('recent-error')),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('recent-retry'),
              onPressed: () => unawaited(_load()),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    if (_tracks.isEmpty) return _emptyState();
    return ListView.builder(
      key: const Key('recent-list'),
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: _tracks.length,
      itemBuilder: (context, index) {
        final track = _tracks[index];
        return CollectionTrackRow(
          store: widget.store,
          track: track,
          favorites: widget.favorites,
          rowKey: ValueKey<String>('recent-row-${track.id}'),
          playKey: ValueKey<String>('recent-play-${track.id}'),
          favoriteKey: ValueKey<String>('recent-heart-${track.id}'),
          onPlay: track.isMissing ? null : () => unawaited(_playTrack(track)),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final playable = _playableTracks();
    return Column(
      key: const Key('recent-page'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _header(playable),
        const Divider(height: 1),
        Expanded(child: _body(playable)),
      ],
    );
  }
}
