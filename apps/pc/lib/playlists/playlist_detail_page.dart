import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/favorites/favorites_controller.dart';
import 'package:personal_music_pc/favorites/track_favorite_button.dart';
import 'package:personal_music_pc/playback/playback_controller.dart';
import 'package:personal_music_pc/playback/playback_widgets.dart';

import 'playlist_add_dialog.dart';
import 'playlist_dialogs.dart';

enum _PlaylistMoreAction { edit, add, delete }

class _RemovedTrack {
  const _RemovedTrack({
    required this.trackId,
    required this.title,
    required this.position,
    required this.afterVersion,
  });

  final String trackId;
  final String title;
  final int position;
  final int afterVersion;
}

/// PC8 playlist detail: play, edit info, add songs, single remove + undo,
/// batch remove and delete. Never touches files, favourites or the play queue.
class PlaylistPage extends StatefulWidget {
  const PlaylistPage({
    super.key,
    required this.playlistId,
    required this.store,
    required this.controller,
    required this.favorites,
    required this.onPlaylistsChanged,
    required this.onPlaylistDeleted,
    this.summary,
    this.reloadNonce = 0,
    this.onBack,
  });

  final String playlistId;
  final LibraryStore store;
  final PlaybackController controller;
  final FavoritesController favorites;
  final PlaylistSummary? summary;

  /// Changes when the sidebar re-selects this same playlist; asks the page to
  /// retry loading even if its previous load failed.
  final int reloadNonce;
  final VoidCallback onPlaylistsChanged;
  final void Function(String playlistId, String name) onPlaylistDeleted;
  final VoidCallback? onBack;

  @override
  State<PlaylistPage> createState() => _PlaylistPageState();
}

class _PlaylistPageState extends State<PlaylistPage> {
  final FocusNode _playAllFocus = FocusNode(debugLabel: 'playlist-play-all');
  final FocusNode _addFocus = FocusNode(debugLabel: 'playlist-add');
  final FocusNode _editFocus = FocusNode(debugLabel: 'playlist-edit');
  final FocusNode _selectFocus = FocusNode(debugLabel: 'playlist-select');
  PlaylistDetail? _detail;
  bool _loading = true;
  bool _loadFailed = false;
  bool _busy = false;
  bool _selectionMode = false;
  final List<String> _selected = <String>[];
  String? _bannerError;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant PlaylistPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playlistId != widget.playlistId) {
      _detail = null;
      _loading = true;
      _loadFailed = false;
      _busy = false;
      _selectionMode = false;
      _selected.clear();
      _bannerError = null;
      unawaited(_load());
      return;
    }
    if (oldWidget.reloadNonce != widget.reloadNonce) {
      unawaited(_load(silent: _detail != null));
      return;
    }
    final summary = widget.summary;
    final detail = _detail;
    if (summary != null &&
        detail != null &&
        summary.version != detail.playlist.version &&
        !_loading) {
      unawaited(_load(silent: true));
    }
  }

  @override
  void dispose() {
    _playAllFocus.dispose();
    _addFocus.dispose();
    _editFocus.dispose();
    _selectFocus.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _loadFailed = false;
        _bannerError = null;
      });
    }
    try {
      final detail = await widget.store.getPlaylist(widget.playlistId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
        _loadFailed = false;
        // A later successful load supersedes any older inline action error.
        _bannerError = null;
        if (detail != null && _selectionMode) {
          final ids = detail.items.map((item) => item.trackId).toSet();
          _selected.removeWhere((id) => !ids.contains(id));
        }
        if (detail == null) {
          _selectionMode = false;
          _selected.clear();
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
        if (_detail != null) _bannerError = '加载歌单失败，请重试。';
      });
    }
  }

  Future<void> _markDeleted() async {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _detail = null;
      _loadFailed = false;
      _bannerError = null;
      _selectionMode = false;
      _selected.clear();
    });
    widget.onPlaylistsChanged();
  }

  /// Conflict recovery shared by single remove, batch remove and undo. Returns
  /// true when the latest playlist was loaded and the caller may retry.
  Future<bool> _reloadAfterConflict({
    required String conflictMessage,
    required bool keepSelection,
  }) async {
    PlaylistDetail? latest;
    var failed = false;
    try {
      latest = await widget.store.getPlaylist(widget.playlistId);
    } catch (_) {
      failed = true;
    }
    if (!mounted) return false;
    if (latest == null && !failed) {
      await _markDeleted();
      return false;
    }
    setState(() {
      _busy = false;
      if (latest != null) {
        _detail = latest;
        _bannerError = conflictMessage;
        if (keepSelection && _selectionMode) {
          final ids = latest.items.map((item) => item.trackId).toSet();
          _selected.removeWhere((id) => !ids.contains(id));
        } else {
          _selectionMode = false;
          _selected.clear();
        }
      } else {
        _bannerError = '加载歌单失败，请重试。';
      }
    });
    widget.onPlaylistsChanged();
    return latest != null;
  }

  void _applyDetail(PlaylistDetail detail) {
    setState(() {
      _detail = detail;
      _bannerError = null;
    });
    if (_selectionMode) {
      final ids = detail.items.map((item) => item.trackId).toSet();
      _selected.removeWhere((id) => !ids.contains(id));
    }
    widget.onPlaylistsChanged();
  }

  void _showSnack(
    String message, {
    SnackBarAction? action,
    Duration? duration,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: duration ?? const Duration(seconds: 4),
        action: action,
      ),
    );
  }

  void _playAll() {
    final detail = _detail;
    if (detail == null || detail.items.isEmpty || _busy) return;
    final ids = detail.items
        .map((item) => item.trackId)
        .toList(growable: false);
    unawaited(
      widget.controller.startQueueFromIds(ids, startTrackId: ids.first),
    );
  }

  void _playItem(String trackId) {
    final detail = _detail;
    if (detail == null || _busy) return;
    final ids = detail.items
        .map((item) => item.trackId)
        .toList(growable: false);
    unawaited(widget.controller.startQueueFromIds(ids, startTrackId: trackId));
  }

  void _enterSelection() {
    if (_busy || (_detail?.items.isEmpty ?? true)) return;
    setState(() {
      _selectionMode = true;
      _selected.clear();
      _bannerError = null;
    });
  }

  void _cancelSelection() {
    if (_busy) return;
    setState(() {
      _selectionMode = false;
      _selected.clear();
      _bannerError = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _selectFocus.requestFocus();
    });
  }

  void _toggleSelection(String trackId) {
    if (_busy) return;
    setState(() {
      if (_selected.contains(trackId)) {
        _selected.remove(trackId);
      } else {
        _selected.add(trackId);
      }
    });
  }

  Future<void> _editInfo() async {
    final detail = _detail;
    if (detail == null || _busy) return;
    final updated = await showEditPlaylistDialog(
      context,
      store: widget.store,
      playlist: detail.playlist,
    );
    if (!mounted) return;
    if (updated == null) {
      // The edit dialog may have loaded a newer server state before the user
      // cancelled/reloaded; refresh this page and the sidebar summary so
      // neither shows a stale title.
      unawaited(_load(silent: true));
      widget.onPlaylistsChanged();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _editFocus.requestFocus();
      });
      return;
    }
    _applyDetail(updated);
    _showSnack('歌单信息已保存');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _editFocus.requestFocus();
    });
  }

  Future<void> _addTracks() async {
    final detail = _detail;
    if (detail == null || _busy) return;
    final existing = detail.items.map((item) => item.trackId).toSet();
    final outcome = await showAddPlaylistTracksDialog(
      context,
      store: widget.store,
      playlistId: widget.playlistId,
      expectedVersion: detail.playlist.version,
      existingTrackIds: existing,
    );
    if (!mounted) return;
    if (outcome == null) {
      // The add dialog may have loaded a newer playlist after a 412 before
      // being cancelled; refresh the page/sidebar so they are never stale.
      unawaited(_load(silent: true));
      widget.onPlaylistsChanged();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _addFocus.requestFocus();
      });
      return;
    }
    _applyDetail(outcome.detail);
    if (outcome.addedCount > 0) {
      _showSnack('已添加 ${outcome.addedCount} 首歌曲');
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _addFocus.requestFocus();
    });
  }

  Future<void> _deletePlaylist() async {
    final detail = _detail;
    if (detail == null || _busy) return;
    final outcome = await showDeletePlaylistDialog(
      context,
      store: widget.store,
      playlist: detail.playlist,
    );
    if (!mounted) return;
    if (outcome != null) {
      widget.onPlaylistDeleted(widget.playlistId, outcome.name);
      return;
    }
    // The confirmation may have loaded a 412 version or discovered that the
    // playlist was deleted externally before the user cancelled; refresh both
    // the page and sidebar so neither keeps stale data.
    unawaited(_load(silent: _detail != null));
    widget.onPlaylistsChanged();
  }

  Future<void> _onMoreSelected(_PlaylistMoreAction action) async {
    switch (action) {
      case _PlaylistMoreAction.edit:
        await _editInfo();
      case _PlaylistMoreAction.add:
        await _addTracks();
      case _PlaylistMoreAction.delete:
        await _deletePlaylist();
    }
  }

  void _showUndoSnack(_RemovedTrack entry) {
    _showSnack(
      '已从歌单移除“${entry.title}”，播放队列不受影响',
      duration: const Duration(seconds: 6),
      action: SnackBarAction(
        label: '撤销',
        onPressed: () => unawaited(_undoRemove(entry)),
      ),
    );
  }

  Future<void> _removeAt(int index) async {
    final detail = _detail;
    if (detail == null || _busy) return;
    if (index < 0 || index >= detail.items.length) return;
    final item = detail.items[index];
    final title = item.track?.title ?? '未知曲目（不可用）';
    final expectedVersion = detail.playlist.version;
    setState(() {
      _busy = true;
      _bannerError = null;
    });
    try {
      final updated = await widget.store.removePlaylistTracks(
        playlistId: widget.playlistId,
        expectedVersion: expectedVersion,
        trackIds: <String>[item.trackId],
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _detail = updated;
        _selectionMode = false;
        _selected.clear();
        _bannerError = null;
      });
      widget.onPlaylistsChanged();
      _showUndoSnack(
        _RemovedTrack(
          trackId: item.trackId,
          title: title,
          position: index,
          afterVersion: updated.playlist.version,
        ),
      );
    } on LibraryException catch (error) {
      if (!mounted) return;
      if (error.code == LibraryErrorCode.playlistNotFound) {
        await _markDeleted();
        return;
      }
      if (error.code == LibraryErrorCode.playlistConflict) {
        await _reloadAfterConflict(
          conflictMessage: '歌单已更新，已为你重新校验，请确认后再试。',
          keepSelection: false,
        );
      } else {
        setState(() {
          _busy = false;
          _bannerError = '保存失败，请重试。';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _bannerError = '保存失败，请重试。';
      });
    }
  }

  Future<void> _undoRemove(_RemovedTrack entry) async {
    if (!mounted || _busy) return;
    setState(() {
      _busy = true;
      _bannerError = null;
    });
    try {
      final updated = await widget.store.restorePlaylistTrack(
        playlistId: widget.playlistId,
        expectedVersion: entry.afterVersion,
        trackId: entry.trackId,
        position: entry.position,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _detail = updated;
        _selectionMode = false;
        _selected.clear();
        _bannerError = null;
      });
      widget.onPlaylistsChanged();
    } on LibraryException catch (error) {
      if (!mounted) return;
      if (error.code == LibraryErrorCode.playlistNotFound) {
        await _markDeleted();
        return;
      }
      if (error.code == LibraryErrorCode.playlistConflict) {
        await _reloadAfterConflict(
          conflictMessage: '无法撤销：歌单已更新',
          keepSelection: false,
        );
      } else {
        setState(() {
          _busy = false;
          _bannerError = '无法撤销，请重试。';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _bannerError = '无法撤销，请重试。';
      });
    }
  }

  Future<void> _removeSelected() async {
    final detail = _detail;
    if (detail == null || _busy || _selected.isEmpty) return;
    final ids = List<String>.of(_selected);
    final expectedVersion = detail.playlist.version;
    final confirmed = await showRemovePlaylistTracksConfirmDialog(
      context,
      count: ids.length,
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _bannerError = null;
    });
    try {
      final updated = await widget.store.removePlaylistTracks(
        playlistId: widget.playlistId,
        expectedVersion: expectedVersion,
        trackIds: ids,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _detail = updated;
        _selectionMode = false;
        _selected.clear();
        _bannerError = null;
      });
      widget.onPlaylistsChanged();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _selectFocus.requestFocus();
      });
    } on LibraryException catch (error) {
      if (!mounted) return;
      if (error.code == LibraryErrorCode.playlistNotFound) {
        await _markDeleted();
        return;
      }
      if (error.code == LibraryErrorCode.playlistConflict) {
        await _reloadAfterConflict(
          conflictMessage: '歌单已更新，已为你重新校验，请确认后再试。',
          keepSelection: true,
        );
      } else {
        setState(() {
          _busy = false;
          _bannerError = '保存失败，请重试。';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _bannerError = '保存失败，请重试。';
      });
    }
  }

  Widget _actionButtons(BuildContext context) {
    final detail = _detail;
    if (detail == null) return const SizedBox.shrink();
    if (_selectionMode) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            '已选 ${_selected.length} 首',
            key: const Key('playlist-selected-count'),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          FilledButton(
            key: const Key('playlist-remove-selected'),
            onPressed: _busy || _selected.isEmpty
                ? null
                : () => unawaited(_removeSelected()),
            child: const Text('移除所选'),
          ),
          TextButton(
            key: const Key('playlist-cancel-select'),
            onPressed: _busy ? null : _cancelSelection,
            child: const Text('取消'),
          ),
        ],
      );
    }
    final empty = detail.items.isEmpty;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        FilledButton(
          key: const Key('playlist-play-all'),
          focusNode: _playAllFocus,
          onPressed: empty || _busy ? null : _playAll,
          child: const Text('播放全部'),
        ),
        OutlinedButton(
          key: const Key('playlist-add-songs'),
          focusNode: _addFocus,
          onPressed: _busy ? null : () => unawaited(_addTracks()),
          child: const Text('添加歌曲'),
        ),
        TextButton(
          key: const Key('playlist-edit'),
          focusNode: _editFocus,
          onPressed: _busy ? null : () => unawaited(_editInfo()),
          child: const Text('编辑'),
        ),
        PopupMenuButton<_PlaylistMoreAction>(
          key: const Key('playlist-more'),
          tooltip: '更多歌单操作',
          enabled: !_busy,
          icon: const Icon(Icons.more_horiz, size: 20),
          onSelected: (action) => unawaited(_onMoreSelected(action)),
          itemBuilder: (_) => <PopupMenuEntry<_PlaylistMoreAction>>[
            const PopupMenuItem<_PlaylistMoreAction>(
              key: Key('playlist-more-edit'),
              value: _PlaylistMoreAction.edit,
              child: Text('编辑歌单信息'),
            ),
            const PopupMenuItem<_PlaylistMoreAction>(
              key: Key('playlist-more-add'),
              value: _PlaylistMoreAction.add,
              child: Text('添加歌曲'),
            ),
            const PopupMenuItem<_PlaylistMoreAction>(
              key: Key('playlist-more-delete'),
              value: _PlaylistMoreAction.delete,
              child: Text('删除歌单…'),
            ),
          ],
        ),
        TextButton(
          key: const Key('playlist-select'),
          focusNode: _selectFocus,
          onPressed: empty || _busy ? null : _enterSelection,
          child: const Text('选择'),
        ),
      ],
    );
  }

  Widget _emptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.queue_music, size: 42, color: Color(0xFF93A19B)),
            const SizedBox(height: 8),
            const Text(
              '这个歌单还是空的',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            const Text(
              '从电脑曲库添加歌曲。也可以把播放队列存为歌单。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Color(0xFF5D6B66)),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('playlist-empty-add'),
              onPressed: _busy ? null : () => unawaited(_addTracks()),
              child: const Text('添加歌曲'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, int index, PlaylistItem item) {
    final track = item.track;
    final title = track?.title ?? '未知曲目（不可用）';
    final artist = (track?.artist ?? '').trim();
    final album = (track?.album ?? '').trim();
    final duration = track?.durationMs ?? 0;
    final unavailable = track == null || track.isMissing;
    final subtitle = <String>[
      if (artist.isNotEmpty) artist,
      if (album.isNotEmpty) album,
      if (duration > 0) formatPlaybackClock(duration),
      if (unavailable) '文件不可用',
    ].join(' · ');
    final selected = _selected.contains(item.trackId);
    return Material(
      color: _selectionMode && selected
          ? const Color(0xFFE3F0EA)
          : Colors.transparent,
      child: InkWell(
        key: ValueKey<String>('playlist-row-${item.trackId}'),
        onTap: _busy
            ? null
            : () {
                if (_selectionMode) {
                  _toggleSelection(item.trackId);
                } else {
                  _playItem(item.trackId);
                }
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: <Widget>[
              if (_selectionMode) ...<Widget>[
                Checkbox(
                  key: ValueKey<String>('playlist-check-${item.trackId}'),
                  value: selected,
                  onChanged: _busy
                      ? null
                      : (_) => _toggleSelection(item.trackId),
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: 4),
              ],
              PlaybackArtwork(store: widget.store, track: track, size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: unavailable ? const Color(0xFF8A9691) : null,
                      ),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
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
              if (!_selectionMode)
                if (track != null)
                  TrackFavoriteButton(
                    key: ValueKey<String>('playlist-fav-${item.trackId}'),
                    favorites: widget.favorites,
                    trackId: item.trackId,
                    title: title,
                    iconSize: 18,
                    compact: true,
                  )
                else
                  IconButton(
                    key: ValueKey<String>('playlist-fav-${item.trackId}'),
                    tooltip: '收藏',
                    onPressed: null,
                    icon: const Icon(Icons.favorite_border, size: 18),
                    constraints: const BoxConstraints.tightFor(
                      width: 34,
                      height: 34,
                    ),
                    padding: const EdgeInsets.all(6),
                  ),
              if (!_selectionMode)
                PopupMenuButton<_TrackAction>(
                  key: ValueKey<String>('playlist-track-menu-${item.trackId}'),
                  tooltip: '更多操作：$title',
                  enabled: !_busy,
                  padding: const EdgeInsets.all(4),
                  icon: const Icon(Icons.more_vert, size: 18),
                  onSelected: (_) => unawaited(_removeAt(index)),
                  itemBuilder: (_) => <PopupMenuEntry<_TrackAction>>[
                    PopupMenuItem<_TrackAction>(
                      key: ValueKey<String>(
                        'playlist-track-remove-${item.trackId}',
                      ),
                      value: _TrackAction.remove,
                      child: const Text('从歌单移除'),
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
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(key: Key('playlist-loading')),
      );
    }
    final detail = _detail;
    if (detail == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              _loadFailed ? '加载歌单失败，请重试。' : '找不到这个歌单',
              key: const Key('playlist-missing-message'),
            ),
            if (_loadFailed) ...<Widget>[
              const SizedBox(height: 8),
              TextButton(
                key: const Key('playlist-load-retry'),
                onPressed: () => unawaited(_load()),
                child: const Text('重试'),
              ),
            ],
            if (widget.onBack != null) ...<Widget>[
              const SizedBox(height: 8),
              TextButton(
                key: const Key('playlist-back-fallback'),
                onPressed: widget.onBack,
                child: const Text('返回'),
              ),
            ],
          ],
        ),
      );
    }
    final items = detail.items;
    return Column(
      key: const Key('playlist-page'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                detail.playlist.name,
                key: const Key('playlist-title'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              if (detail.playlist.description.isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  detail.playlist.description,
                  key: const Key('playlist-description'),
                  style: const TextStyle(color: Color(0xFF5D6B66)),
                ),
              ],
              const SizedBox(height: 4),
              Text(
                '${items.length} 首歌曲',
                key: const Key('playlist-count'),
                style: const TextStyle(fontSize: 12, color: Color(0xFF5D6B66)),
              ),
              if (_bannerError != null) ...<Widget>[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF3E0),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _bannerError!,
                    key: const Key('playlist-error'),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              _actionButtons(context),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: items.isEmpty
              ? _emptyState(context)
              : ListView.builder(
                  key: const Key('playlist-track-list'),
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 16),
                  itemCount: items.length,
                  itemBuilder: (context, index) =>
                      _row(context, index, items[index]),
                ),
        ),
      ],
    );
  }
}

enum _TrackAction { remove }
