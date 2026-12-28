import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/collections/collection_track_row.dart';
import 'package:personal_music_pc/favorites/favorites_controller.dart';

/// Loads the favorite track IDs in display order. The default reads the store;
/// tests may inject a failing loader to exercise the error/retry state.
typedef FavoriteIdsLoader = Future<List<String>> Function();

/// PC-local favorites page (S2-04): favorite IDs are resolved to tracks in
/// stored order, unknown/deleted IDs are skipped with a visible count, and
/// missing files stay listed but cannot start playback.
class FavoritesPage extends StatefulWidget {
  const FavoritesPage({
    super.key,
    required this.store,
    required this.favorites,
    required this.onPlayCollection,
    this.onOpenAllSongs,
    this.loadFavoriteIds,
  });

  final LibraryStore store;
  final FavoritesController favorites;

  /// Plays [ids] as one queue context starting at [startTrackId].
  final Future<void> Function(List<String> ids, String startTrackId)
  onPlayCollection;
  final VoidCallback? onOpenAllSongs;
  final FavoriteIdsLoader? loadFavoriteIds;

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  final FocusNode _playAllFocus = FocusNode(debugLabel: 'favorites-play-all');
  List<LibraryTrack> _tracks = <LibraryTrack>[];
  int _skippedUnknown = 0;
  bool _loading = true;
  String? _loadError;
  int _loadGeneration = 0;
  bool _resolvingNewFavorites = false;
  bool _resolveNewFavoritesAgain = false;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>?
  _favoriteErrorSnack;
  bool _favoriteErrorOpen = false;

  @override
  void initState() {
    super.initState();
    widget.favorites.addListener(_onFavoritesChanged);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant FavoritesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.favorites != widget.favorites) {
      oldWidget.favorites.removeListener(_onFavoritesChanged);
      widget.favorites.addListener(_onFavoritesChanged);
    }
    if (oldWidget.store != widget.store ||
        oldWidget.loadFavoriteIds != widget.loadFavoriteIds) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    widget.favorites.removeListener(_onFavoritesChanged);
    _playAllFocus.dispose();
    super.dispose();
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
      // The heart state on every row comes from FavoritesController. Retry a
      // failed controller load here so the page never shows DB favorites with
      // empty hearts (or vice versa).
      if (!widget.favorites.loaded || widget.favorites.loadFailed) {
        await widget.favorites.load();
        if (widget.favorites.loadFailed) {
          throw StateError('favorites load failed');
        }
      }
      final ids =
          await (widget.loadFavoriteIds ?? widget.store.listFavoriteTrackIds)();
      final tracks = <LibraryTrack>[];
      var skipped = 0;
      for (final id in ids) {
        final track = await widget.store.getTrack(id);
        if (track == null) {
          skipped++;
        } else {
          tracks.add(track);
        }
      }
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _tracks = tracks;
        _skippedUnknown = skipped;
        _loading = false;
        _loadError = null;
      });
      // A favorite added elsewhere while this load was in flight was resolved
      // into the list above (and then overwritten by the older snapshot).
      // Merge the controller's current favorites back in; the resolve pass is
      // serialized and deduplicates against [_tracks].
      unawaited(_resolveNewFavorites());
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _loadError = '加载收藏失败，请重试';
      });
    }
  }

  void _onFavoritesChanged() {
    if (!mounted) return;
    // FavoritesController owns the immediate optimistic state; the loaded
    // ordered list is filtered through it so unfavorite hides the row at once
    // and a failed write brings it back when the controller rolls back.
    setState(() {});
    unawaited(_resolveNewFavorites());
  }

  /// A favorite added elsewhere (for example PlayerBar heart) may not be in
  /// the loaded list yet. Resolve and append those tracks without waiting for
  /// a page rebuild; the DB favorite write and the track row are independent.
  ///
  /// Passes are serialized: a notification arriving while a resolve is in
  /// flight only schedules one extra pass, so a burst of toggles does not
  /// fetch the same missing ID once per notification. Every pass re-reads the
  /// controller's current IDs. A track unfavorited while its lookup is in
  /// flight may remain cached in [_tracks], but rendering always filters by
  /// the controller's live state, so it never reappears as a favorite row.
  Future<void> _resolveNewFavorites() async {
    if (_resolvingNewFavorites) {
      _resolveNewFavoritesAgain = true;
      return;
    }
    _resolvingNewFavorites = true;
    try {
      do {
        _resolveNewFavoritesAgain = false;
        if (!mounted) return;
        final known = _tracks.map((track) => track.id).toSet();
        final missing = widget.favorites.favoriteIds
            .where((id) => !known.contains(id))
            .toList(growable: false);
        if (missing.isEmpty) continue;
        final resolved = <LibraryTrack>[];
        for (final id in missing) {
          try {
            final track = await widget.store.getTrack(id);
            if (track != null && mounted) resolved.add(track);
          } catch (_) {
            // Best effort; a later notification or retry can resolve it.
          }
        }
        if (!mounted) return;
        if (resolved.isEmpty) continue;
        setState(() {
          final existing = _tracks.map((track) => track.id).toSet();
          _tracks = <LibraryTrack>[
            ..._tracks,
            ...resolved.where((track) => !existing.contains(track.id)),
          ];
        });
      } while (_resolveNewFavoritesAgain && mounted);
    } finally {
      _resolvingNewFavorites = false;
    }
  }

  /// The page owns the favorite toggle for its rows. When a row starts the
  /// unfavorite the row unmounts immediately (optimistic hide), so its own
  /// heart button can no longer show the failure SnackBar. This callback lives
  /// on the still-mounted page state and reports the controller's rollback
  /// message after the row has been restored.
  Future<void> _toggleFavorite(LibraryTrack track) async {
    final error = await widget.favorites.toggle(track.id);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    if (error != null) {
      messenger.hideCurrentSnackBar();
      final controller = messenger.showSnackBar(
        SnackBar(
          content: Semantics(liveRegion: true, child: Text(error)),
          duration: const Duration(seconds: 3),
        ),
      );
      _favoriteErrorSnack = controller;
      _favoriteErrorOpen = true;
      unawaited(
        controller.closed.then((_) {
          if (!mounted) return;
          if (identical(_favoriteErrorSnack, controller)) {
            _favoriteErrorSnack = null;
            _favoriteErrorOpen = false;
          }
        }),
      );
    } else if (_favoriteErrorOpen) {
      // A successful retry must not leave the previous failure on screen.
      messenger.hideCurrentSnackBar();
      _favoriteErrorOpen = false;
    }
  }

  List<LibraryTrack> _visibleTracks() => _tracks
      .where((track) => widget.favorites.isFavorite(track.id))
      .toList(growable: false);

  List<LibraryTrack> _playableTracks(List<LibraryTrack> visible) =>
      visible.where((track) => !track.isMissing).toList(growable: false);

  Future<void> _playAll() async {
    final playable = _playableTracks(_visibleTracks());
    if (playable.isEmpty) return;
    await widget.onPlayCollection(
      playable.map((track) => track.id).toList(growable: false),
      playable.first.id,
    );
  }

  Future<void> _playTrack(LibraryTrack track) async {
    if (track.isMissing) return;
    final playable = _playableTracks(_visibleTracks());
    if (playable.isEmpty || !playable.any((item) => item.id == track.id)) {
      return;
    }
    await widget.onPlayCollection(
      playable.map((item) => item.id).toList(growable: false),
      track.id,
    );
  }

  Widget _header(List<LibraryTrack> visible, List<LibraryTrack> playable) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(
                child: Text(
                  '收藏',
                  key: Key('favorites-title'),
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
              ),
              FilledButton.icon(
                key: const Key('favorites-play-all'),
                focusNode: _playAllFocus,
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
            '${visible.length} 首歌曲',
            key: const Key('favorites-count'),
            style: const TextStyle(fontSize: 12, color: Color(0xFF5D6B66)),
          ),
          if (_skippedUnknown > 0) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              '已跳过 $_skippedUnknown 个失效收藏（曲库中已不存在）',
              key: const Key('favorites-skipped'),
              style: const TextStyle(fontSize: 12, color: Color(0xFF9A6A00)),
            ),
          ],
          if (_loadError != null && _tracks.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    _loadError!,
                    key: const Key('favorites-banner-error'),
                    style: const TextStyle(color: Color(0xFFB3261E)),
                  ),
                ),
                TextButton(
                  key: const Key('favorites-banner-retry'),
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
            const Icon(
              Icons.favorite_border,
              size: 42,
              color: Color(0xFF93A19B),
            ),
            const SizedBox(height: 8),
            const Text(
              '还没有收藏的歌曲',
              key: Key('favorites-empty'),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            const Text(
              '到“所有歌曲”点心形，把喜欢的歌曲收藏到这里。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Color(0xFF5D6B66)),
            ),
            if (widget.onOpenAllSongs != null) ...<Widget>[
              const SizedBox(height: 12),
              OutlinedButton(
                key: const Key('favorites-go-all-songs'),
                onPressed: widget.onOpenAllSongs,
                child: const Text('去所有歌曲'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _body(List<LibraryTrack> visible, List<LibraryTrack> playable) {
    if (_loading && _tracks.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(key: Key('favorites-loading')),
      );
    }
    if (_loadError != null && _tracks.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(_loadError!, key: const Key('favorites-error')),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('favorites-retry'),
              onPressed: () => unawaited(_load()),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    if (visible.isEmpty) return _emptyState();
    return ListView.builder(
      key: const Key('favorites-list'),
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: visible.length,
      itemBuilder: (context, index) {
        final track = visible[index];
        return CollectionTrackRow(
          store: widget.store,
          track: track,
          favorites: widget.favorites,
          rowKey: ValueKey<String>('favorite-row-${track.id}'),
          playKey: ValueKey<String>('favorite-play-${track.id}'),
          favoriteKey: ValueKey<String>('favorite-heart-${track.id}'),
          onPlay: track.isMissing ? null : () => unawaited(_playTrack(track)),
          onToggleFavorite: () => _toggleFavorite(track),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleTracks();
    final playable = _playableTracks(visible);
    return Column(
      key: const Key('favorites-page'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _header(visible, playable),
        const Divider(height: 1),
        Expanded(child: _body(visible, playable)),
      ],
    );
  }
}
