import 'dart:async';

import 'package:flutter/services.dart'
    show LogicalKeyboardKey, MaxLengthEnforcement;
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/playback/playback_widgets.dart';

import 'add_to_playlist_helpers.dart';
import 'playlist_helpers.dart';

/// Result of a successful picker action; the caller shows the PRD Toast and
/// refreshes playlist summaries.
class AddToPlaylistOutcome {
  const AddToPlaylistOutcome({
    required this.playlistName,
    required this.created,
  });

  final String playlistName;
  final bool created;
}

/// PC6: add the current track to one playlist. Opening this dialog never
/// changes playback, the queue, or the page underneath; closing it only asks
/// the page to refocus the plus button.
Future<AddToPlaylistOutcome?> showAddToPlaylistDialog(
  BuildContext context, {
  required LibraryStore store,
  required LibraryTrack track,
}) {
  return showDialog<AddToPlaylistOutcome>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _AddToPlaylistDialog(store: store, track: track),
  );
}

class _AddToPlaylistDialog extends StatefulWidget {
  const _AddToPlaylistDialog({required this.store, required this.track});

  final LibraryStore store;
  final LibraryTrack track;

  @override
  State<_AddToPlaylistDialog> createState() => _AddToPlaylistDialogState();
}

class _AddToPlaylistDialogState extends State<_AddToPlaylistDialog> {
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode(debugLabel: 'add-playlist-search');
  final FocusNode _newFocus = FocusNode(debugLabel: 'add-playlist-new');
  final FocusNode _retryFocus = FocusNode(debugLabel: 'add-playlist-retry');
  final FocusNode _nameFocus = FocusNode(debugLabel: 'add-playlist-name');
  final FocusNode _backFocus = FocusNode(debugLabel: 'add-playlist-back');

  List<PlaylistSummary> _playlists = const <PlaylistSummary>[];
  Set<String> _contains = const <String>{};
  bool _loading = true;
  bool _loadFailed = false;
  bool _creating = false;
  bool _saving = false;
  bool _popping = false;
  String? _addingId;
  String? _error;
  String? _nameError;
  String _requestId = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _search.dispose();
    _name.dispose();
    _searchFocus.dispose();
    _newFocus.dispose();
    _retryFocus.dispose();
    _nameFocus.dispose();
    _backFocus.dispose();
    super.dispose();
  }

  final TextEditingController _name = TextEditingController();

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _loadFailed = false;
        _error = null;
      });
    }
    try {
      final playlists = await widget.store.listPlaylists();
      final contains = await widget.store.playlistIdsContainingTrack(
        widget.track.id,
      );
      if (!mounted) return;
      setState(() {
        _playlists = playlists;
        _contains = contains;
        _loading = false;
        _loadFailed = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_playlists.isEmpty) {
          _newFocus.requestFocus();
        } else {
          _searchFocus.requestFocus();
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _retryFocus.requestFocus();
      });
    }
  }

  void _enterCreate() {
    if (_saving || _loading || _loadFailed) return;
    final defaultName = nextCreatePlaylistName(
      _playlists.map((playlist) => playlist.name),
    );
    _name.text = defaultName;
    setState(() {
      _creating = true;
      _error = null;
      _nameError = null;
      _requestId = newPlaylistRequestId();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nameFocus.requestFocus();
    });
  }

  void _backToList() {
    if (_saving) return;
    setState(() {
      _creating = false;
      _error = null;
      _nameError = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_playlists.isEmpty) {
        _newFocus.requestFocus();
      } else {
        _searchFocus.requestFocus();
      }
    });
  }

  void _cancelOrClose() {
    if (_saving) return;
    if (_creating) {
      _backToList();
      return;
    }
    Navigator.of(context).maybePop();
  }

  void _clearSearch() {
    if (_saving) return;
    _search.clear();
    setState(() {});
    _searchFocus.requestFocus();
  }

  void _finish(AddToPlaylistOutcome outcome) {
    if (_popping || !mounted) return;
    _popping = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(outcome);
    });
  }

  Future<void> _createAndAdd() async {
    if (_saving || _popping) return;
    final nameError = playlistNameError(_name.text);
    if (nameError != null) {
      setState(() {
        _nameError = nameError;
        _error = null;
      });
      _nameFocus.requestFocus();
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _nameError = null;
    });
    try {
      final detail = await widget.store.createPlaylist(
        requestId: _requestId,
        name: _name.text.trim(),
        description: '',
        trackIds: <String>[widget.track.id],
      );
      _finish(
        AddToPlaylistOutcome(playlistName: detail.playlist.name, created: true),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '添加失败，请重试。';
      });
    }
  }

  Future<void> _addToPlaylist(PlaylistSummary playlist) async {
    if (_saving || _popping || _contains.contains(playlist.id)) return;
    setState(() {
      _saving = true;
      _addingId = playlist.id;
      _error = null;
    });
    try {
      final detail = await widget.store.addPlaylistTracks(
        playlistId: playlist.id,
        expectedVersion: playlist.version,
        trackIds: <String>[widget.track.id],
      );
      _finish(
        AddToPlaylistOutcome(
          playlistName: detail.playlist.name,
          created: false,
        ),
      );
    } on LibraryException catch (error) {
      if (!mounted) return;
      if (error.code == LibraryErrorCode.playlistConflict) {
        await _reloadAfterFailure('歌单已在其他设备上更新，已载入最新内容，请重试。');
      } else if (error.code == LibraryErrorCode.playlistNotFound) {
        await _reloadAfterFailure('添加失败，请重试。');
      } else {
        _setGenericError();
      }
    } catch (_) {
      _setGenericError();
    }
  }

  void _setGenericError() {
    if (!mounted) return;
    setState(() {
      _saving = false;
      _addingId = null;
      _error = '添加失败，请重试。';
    });
  }

  Future<void> _reloadAfterFailure(String message) async {
    try {
      final playlists = await widget.store.listPlaylists();
      final contains = await widget.store.playlistIdsContainingTrack(
        widget.track.id,
      );
      if (!mounted) return;
      setState(() {
        _playlists = playlists;
        _contains = contains;
        _saving = false;
        _addingId = null;
        _error = message;
      });
    } catch (_) {
      _setGenericError();
    }
  }

  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            _creating ? '新建歌单' : '添加到歌单',
            key: const Key('add-to-playlist-title'),
            style: theme.textTheme.titleMedium,
          ),
        ),
        IconButton(
          key: const Key('add-to-playlist-close'),
          tooltip: _creating ? '返回歌单列表' : '关闭',
          onPressed: _saving ? null : _cancelOrClose,
          icon: const Icon(Icons.close, size: 20),
        ),
      ],
    );
  }

  Widget _trackStrip() {
    final track = widget.track;
    final artist = (track.artist ?? '').trim();
    final subtitle = <String>[
      if (artist.isNotEmpty) artist else '未知艺术家',
      if (track.isMissing) '文件不可用',
    ].join(' · ');
    return Row(
      children: <Widget>[
        PlaybackArtwork(store: widget.store, track: track, size: 44),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                track.title,
                key: const Key('add-to-playlist-track-title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Color(0xFF5D6B66)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _errorText(BuildContext context) {
    if (_error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        liveRegion: true,
        child: Text(
          _error!,
          key: const Key('add-to-playlist-error'),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, PlaylistSummary playlist) {
    final added = _contains.contains(playlist.id);
    final busy = _saving && _addingId == playlist.id;
    final theme = Theme.of(context);
    final label = added
        ? '${playlist.name}，${playlist.trackCount} 首，已添加这首歌'
        : '${playlist.name}，${playlist.trackCount} 首，添加到这个歌单';
    return Material(
      color: added ? const Color(0xFFF1F3F2) : Colors.transparent,
      child: Semantics(
        button: true,
        enabled: !added && !_saving,
        label: label,
        onTap: added || _saving
            ? null
            : () => unawaited(_addToPlaylist(playlist)),
        excludeSemantics: true,
        child: InkWell(
          key: ValueKey<String>('add-to-playlist-row-${playlist.id}'),
          onTap: added || _saving
              ? null
              : () => unawaited(_addToPlaylist(playlist)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.queue_music,
                  size: 22,
                  color: added
                      ? const Color(0xFF8A9691)
                      : theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        playlist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: added ? const Color(0xFF8A9691) : null,
                        ),
                      ),
                      Text(
                        '${playlist.trackCount} 首',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF5D6B66),
                        ),
                      ),
                    ],
                  ),
                ),
                if (busy)
                  const Text(
                    '正在添加…',
                    style: TextStyle(fontSize: 12, color: Color(0xFF5D6B66)),
                  )
                else if (added)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      '已添加',
                      key: ValueKey<String>(
                        'add-to-playlist-added-${playlist.id}',
                      ),
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF8A9691),
                      ),
                    ),
                  )
                else
                  Icon(Icons.add, size: 20, color: theme.colorScheme.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _listBody(BuildContext context) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(key: Key('add-to-playlist-loading')),
      );
    }
    if (_loadFailed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('加载歌单失败，请重试。'),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('add-to-playlist-retry'),
              focusNode: _retryFocus,
              onPressed: () => unawaited(_load()),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    if (_playlists.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _errorText(context),
          const Expanded(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.queue_music, size: 44, color: Color(0xFF93A19B)),
                    SizedBox(height: 8),
                    Text(
                      '还没有歌单',
                      key: Key('add-to-playlist-empty-title'),
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    SizedBox(height: 4),
                    Text(
                      '创建一个歌单，把这首歌收进去。',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Color(0xFF5D6B66)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }
    final filtered = filterPlaylistsForPicker(_playlists, _search.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: TextField(
            key: const Key('add-to-playlist-search'),
            controller: _search,
            focusNode: _searchFocus,
            enabled: !_saving,
            decoration: const InputDecoration(
              hintText: '搜索歌单',
              prefixIcon: Icon(Icons.search, size: 20),
              isDense: true,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        _errorText(context),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Text(
                        '没有找到歌单',
                        key: Key('add-to-playlist-no-results'),
                      ),
                      TextButton(
                        key: const Key('add-to-playlist-clear-search'),
                        onPressed: _saving ? null : _clearSearch,
                        child: const Text('清除搜索'),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  key: const Key('add-to-playlist-list'),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) =>
                      _row(context, filtered[index]),
                ),
        ),
      ],
    );
  }

  Widget _createBody(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(
            key: const Key('add-to-playlist-name'),
            controller: _name,
            focusNode: _nameFocus,
            enabled: !_saving,
            maxLength: playlistNameMaxLength,
            maxLengthEnforcement: MaxLengthEnforcement.none,
            decoration: InputDecoration(
              labelText: '歌单名称',
              errorText: _nameError,
              counterText: '${_name.text.trim().length}/$playlistNameMaxLength',
            ),
            onChanged: (_) {
              if (_nameError != null || _error != null) {
                setState(() {
                  _nameError = null;
                  _error = null;
                });
              } else {
                setState(() {});
              }
            },
            onSubmitted: (_) => unawaited(_createAndAdd()),
          ),
          _errorText(context),
        ],
      ),
    );
  }

  Widget _footer(BuildContext context) {
    if (_creating) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: <Widget>[
          TextButton(
            key: const Key('add-to-playlist-back'),
            focusNode: _backFocus,
            onPressed: _saving ? null : _backToList,
            child: const Text('返回歌单列表'),
          ),
          const SizedBox(width: 8),
          FilledButton(
            key: const Key('add-to-playlist-create'),
            onPressed: _saving ? null : () => unawaited(_createAndAdd()),
            child: Text(_saving ? '正在添加…' : '创建并添加'),
          ),
        ],
      );
    }
    final canCreate = !_loading && !_loadFailed;
    final empty = canCreate && _playlists.isEmpty;
    final newLabel = '新建歌单…';
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: <Widget>[
        if (canCreate && empty)
          FilledButton(
            key: const Key('add-to-playlist-new'),
            focusNode: _newFocus,
            onPressed: _saving ? null : _enterCreate,
            child: Text(newLabel),
          ),
        if (canCreate && !empty)
          OutlinedButton(
            key: const Key('add-to-playlist-new'),
            focusNode: _newFocus,
            onPressed: _saving ? null : _enterCreate,
            child: Text(newLabel),
          ),
        const SizedBox(width: 8),
        TextButton(
          key: const Key('add-to-playlist-cancel'),
          onPressed: _saving ? null : _cancelOrClose,
          child: const Text('取消'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: !_saving && !_creating,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || _saving) return;
        if (_creating) _backToList();
      },
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): _cancelOrClose,
        },
        child: FocusTraversalGroup(
          child: Dialog(
            key: const Key('add-to-playlist-dialog'),
            insetPadding: const EdgeInsets.all(24),
            child: Semantics(
              namesRoute: true,
              label: _creating ? '新建歌单' : '添加到歌单',
              container: true,
              child: SizedBox(
                width: 560,
                height: 560,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _header(context),
                      _trackStrip(),
                      const Divider(height: 18),
                      Expanded(
                        child: _creating
                            ? _createBody(context)
                            : _listBody(context),
                      ),
                      const Divider(height: 18),
                      _footer(context),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
