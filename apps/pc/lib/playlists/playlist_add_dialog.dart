import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/playback/playback_widgets.dart';

bool _isConflict(Object error) =>
    error is LibraryException &&
    error.code == LibraryErrorCode.playlistConflict;

/// Result of one add-songs submission: the latest playlist plus how many
/// tracks this submission actually appended (for the success toast).
class PlaylistAddOutcome {
  const PlaylistAddOutcome({required this.detail, required this.addedCount});

  final PlaylistDetail detail;
  final int addedCount;
}

/// PC8: searchable multi-select picker; selected order is the append order.
Future<PlaylistAddOutcome?> showAddPlaylistTracksDialog(
  BuildContext context, {
  required LibraryStore store,
  required String playlistId,
  required int expectedVersion,
  required Set<String> existingTrackIds,
}) {
  return showDialog<PlaylistAddOutcome>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _AddPlaylistTracksDialog(
      store: store,
      playlistId: playlistId,
      expectedVersion: expectedVersion,
      existingTrackIds: existingTrackIds,
    ),
  );
}

class _AddPlaylistTracksDialog extends StatefulWidget {
  const _AddPlaylistTracksDialog({
    required this.store,
    required this.playlistId,
    required this.expectedVersion,
    required this.existingTrackIds,
  });

  final LibraryStore store;
  final String playlistId;
  final int expectedVersion;
  final Set<String> existingTrackIds;

  @override
  State<_AddPlaylistTracksDialog> createState() =>
      _AddPlaylistTracksDialogState();
}

class _AddPlaylistTracksDialogState extends State<_AddPlaylistTracksDialog> {
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode(debugLabel: 'playlist-add-search');
  Timer? _debounce;
  late Set<String> _existing;
  late int _baseVersion;
  List<LibraryTrack> _tracks = const <LibraryTrack>[];
  final List<String> _selected = <String>[];
  String? _error;
  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;
  bool _popping = false;
  bool _gone = false;
  int _loadEpoch = 0;

  @override
  void initState() {
    super.initState();
    _existing = Set<String>.of(widget.existingTrackIds);
    _baseVersion = widget.expectedVersion;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
    unawaited(_loadTracks());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    setState(() => _loading = true);
    _debounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted) unawaited(_loadTracks());
    });
  }

  Future<void> _loadTracks() async {
    final epoch = ++_loadEpoch;
    if (mounted) {
      setState(() {
        _loading = true;
        _loadFailed = false;
      });
    }
    try {
      final search = _search.text.trim();
      final query = TrackQuery(
        search: search.isEmpty ? null : search,
        sort: const TrackSort(
          field: TrackSortField.custom,
          direction: SortDirection.asc,
        ),
      );
      final collected = <LibraryTrack>[];
      String? cursor;
      for (var page = 0; page < 100; page++) {
        final result = await widget.store.queryTracks(
          query: query,
          limit: 200,
          cursor: cursor,
        );
        collected.addAll(result.tracks);
        final next = result.nextCursor;
        if (next == null || next == cursor) break;
        cursor = next;
      }
      if (!mounted || epoch != _loadEpoch) return;
      setState(() {
        _tracks = collected;
        _loading = false;
        _loadFailed = false;
      });
    } catch (_) {
      if (!mounted || epoch != _loadEpoch) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  void _toggle(String trackId) {
    if (_saving || _existing.contains(trackId)) return;
    setState(() {
      if (_selected.contains(trackId)) {
        _selected.remove(trackId);
      } else {
        _selected.add(trackId);
      }
      _error = null;
    });
  }

  void _cancel() {
    if (_saving || _popping) return;
    Navigator.of(context).maybePop();
  }

  void _finish(PlaylistDetail detail, int addedCount) {
    if (_popping || !mounted) return;
    _popping = true;
    setState(() => _saving = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        Navigator.of(context)
            .pop(PlaylistAddOutcome(detail: detail, addedCount: addedCount));
      }
    });
  }

  void _markGone() {
    if (!mounted) return;
    setState(() {
      _saving = false;
      _gone = true;
      _selected.clear();
      _error = '歌单已被删除';
    });
  }

  Future<void> _submit() async {
    if (_saving || _popping || _selected.isEmpty || _gone) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final addedCount = _selected.length;
    try {
      final detail = await widget.store.addPlaylistTracks(
        playlistId: widget.playlistId,
        expectedVersion: _baseVersion,
        trackIds: List<String>.of(_selected),
      );
      _finish(detail, addedCount);
    } on LibraryException catch (error) {
      if (!mounted) return;
      if (error.code == LibraryErrorCode.playlistNotFound) {
        _markGone();
        return;
      }
      if (_isConflict(error)) {
        PlaylistDetail? latest;
        var loadFailed = false;
        try {
          latest = await widget.store.getPlaylist(widget.playlistId);
        } catch (_) {
          loadFailed = true;
        }
        if (!mounted) return;
        if (latest == null && !loadFailed) {
          _markGone();
          return;
        }
        setState(() {
          _saving = false;
          if (latest != null) {
            _existing = latest.items.map((item) => item.trackId).toSet();
            _selected.removeWhere(_existing.contains);
            _baseVersion = latest.playlist.version;
            _error = '歌单已更新，已为你重新校验，请确认后再试。';
          } else {
            _error = '保存失败，请重试。';
          }
        });
      } else {
        setState(() {
          _saving = false;
          _error = '保存失败，请重试。';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '保存失败，请重试。';
      });
    }
  }

  Widget _row(BuildContext context, LibraryTrack track) {
    final already = _existing.contains(track.id);
    final selected = _selected.contains(track.id);
    final artist = (track.artist ?? '').trim();
    final album = (track.album ?? '').trim();
    final duration = track.durationMs ?? 0;
    final subtitle = <String>[
      if (artist.isNotEmpty) artist,
      if (album.isNotEmpty) album,
      if (duration > 0) formatPlaybackClock(duration),
      if (track.isMissing) '文件不可用',
    ].join(' · ');
    final color = already
        ? const Color(0xFF8A9691)
        : (selected ? const Color(0xFF1F4F45) : null);
    return Material(
      color: already
          ? const Color(0xFFF1F3F2)
          : (selected ? const Color(0xFFE3F0EA) : Colors.transparent),
      child: InkWell(
        key: ValueKey<String>('playlist-add-row-${track.id}'),
        onTap: already || _saving ? null : () => _toggle(track.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: <Widget>[
              Icon(
                selected ? Icons.check_box : Icons.check_box_outline_blank,
                size: 20,
                color: color,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: color,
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
              if (already)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    '已添加',
                    key: ValueKey<String>('playlist-add-added-${track.id}'),
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF8A9691),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(key: Key('playlist-add-loading')),
        ),
      );
    }
    if (_loadFailed) {
      return Center(
        child: TextButton(
          key: const Key('playlist-add-retry'),
          onPressed: () => unawaited(_loadTracks()),
          child: const Text('加载歌曲失败，重试'),
        ),
      );
    }
    if (_tracks.isEmpty) {
      return const Center(
        child: Padding(padding: EdgeInsets.all(24), child: Text('没有找到匹配的歌曲')),
      );
    }
    return ListView.builder(
      key: const Key('playlist-add-list'),
      itemCount: _tracks.length,
      itemBuilder: (context, index) => _row(context, _tracks[index]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope<Object?>(
      canPop: !_saving,
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): _cancel,
        },
        child: Dialog(
          key: const Key('playlist-add-dialog'),
          insetPadding: const EdgeInsets.all(24),
          child: SizedBox(
            width: 600,
            height: 580,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text('添加歌曲', style: theme.textTheme.titleMedium),
                      ),
                      IconButton(
                        key: const Key('playlist-add-close'),
                        tooltip: '关闭',
                        onPressed: _saving ? null : _cancel,
                        icon: const Icon(Icons.close, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('playlist-add-search'),
                    controller: _search,
                    focusNode: _searchFocus,
                    enabled: !_saving,
                    decoration: const InputDecoration(
                      hintText: '搜索歌曲、艺术家或专辑',
                      prefixIcon: Icon(Icons.search, size: 20),
                      isDense: true,
                    ),
                    onChanged: _onSearchChanged,
                  ),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      key: const Key('playlist-add-error'),
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Expanded(child: _body()),
                  const Divider(height: 16),
                  Row(
                    children: <Widget>[
                      Text(
                        '已选 ${_selected.length} 首',
                        key: const Key('playlist-add-selected'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF5D6B66),
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        key: const Key('playlist-add-cancel'),
                        onPressed: _saving ? null : _cancel,
                        child: const Text('取消'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        key: const Key('playlist-add-submit'),
                        onPressed: _saving || _selected.isEmpty || _gone
                            ? null
                            : () => unawaited(_submit()),
                        child: Text(
                          _saving ? '正在添加…' : '添加 ${_selected.length} 首',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
