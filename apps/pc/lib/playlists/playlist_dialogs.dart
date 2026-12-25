import 'dart:async';

import 'package:flutter/services.dart'
    show LogicalKeyboardKey, MaxLengthEnforcement;
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';

import 'playlist_helpers.dart';

bool _isPlaylistConflict(Object error) =>
    error is LibraryException &&
    error.code == LibraryErrorCode.playlistConflict;

/// PC7: create a playlist from a snapshot of the play queue.
Future<PlaylistDetail?> showSaveQueuePlaylistDialog(
  BuildContext context, {
  required LibraryStore store,
  required List<String> queueTrackIds,
  required List<String> existingNames,
}) {
  final unique = dedupeQueueTrackIds(queueTrackIds);
  return showDialog<PlaylistDetail>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _SaveQueuePlaylistDialog(
      store: store,
      uniqueTrackIds: unique,
      duplicateCount: queueDuplicateCount(queueTrackIds),
      initialName: defaultPlaylistName(DateTime.now(), existingNames),
    ),
  );
}

class _SaveQueuePlaylistDialog extends StatefulWidget {
  const _SaveQueuePlaylistDialog({
    required this.store,
    required this.uniqueTrackIds,
    required this.duplicateCount,
    required this.initialName,
  });

  final LibraryStore store;
  final List<String> uniqueTrackIds;
  final int duplicateCount;
  final String initialName;

  @override
  State<_SaveQueuePlaylistDialog> createState() =>
      _SaveQueuePlaylistDialogState();
}

class _SaveQueuePlaylistDialogState extends State<_SaveQueuePlaylistDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _description = TextEditingController();
  final FocusNode _nameFocus = FocusNode(debugLabel: 'save-queue-name');
  final FocusNode _descriptionFocus = FocusNode(
    debugLabel: 'save-queue-description',
  );
  late final String _requestId;
  String? _nameError;
  String? _descriptionError;
  String? _error;
  bool _saving = false;
  bool _popping = false;

  @override
  void initState() {
    super.initState();
    _name.text = widget.initialName;
    _requestId = newPlaylistRequestId();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nameFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _nameFocus.dispose();
    _descriptionFocus.dispose();
    super.dispose();
  }

  void _cancel() {
    if (_saving || _popping) return;
    Navigator.of(context).maybePop();
  }

  void _finish(PlaylistDetail detail) {
    if (_popping || !mounted) return;
    _popping = true;
    setState(() => _saving = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(detail);
    });
  }

  Future<void> _submit() async {
    if (_saving || _popping) return;
    final nameError = playlistNameError(_name.text);
    final descriptionError = playlistDescriptionError(_description.text);
    if (nameError != null || descriptionError != null) {
      setState(() {
        _nameError = nameError;
        _descriptionError = descriptionError;
        _error = null;
      });
      (nameError != null ? _nameFocus : _descriptionFocus).requestFocus();
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _nameError = null;
      _descriptionError = null;
    });
    try {
      final detail = await widget.store.createPlaylist(
        requestId: _requestId,
        name: _name.text.trim(),
        description: _description.text.trim(),
        trackIds: widget.uniqueTrackIds,
      );
      _finish(detail);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '保存失败，请重试。';
      });
    }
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
          key: const Key('save-queue-dialog'),
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text('存为歌单', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(
                      '按播放队列顺序保存 ${widget.uniqueTrackIds.length} 首歌曲。',
                      key: const Key('save-queue-summary'),
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF5D6B66),
                      ),
                    ),
                    if (widget.duplicateCount > 0) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        '队列中有 ${widget.duplicateCount} 首重复歌曲，只保存首次出现的一首。',
                        key: const Key('save-queue-duplicates'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF8A5A1E),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('save-queue-name'),
                      controller: _name,
                      focusNode: _nameFocus,
                      enabled: !_saving,
                      maxLength: playlistNameMaxLength,
                      maxLengthEnforcement: MaxLengthEnforcement.none,
                      decoration: InputDecoration(
                        labelText: '歌单名称',
                        errorText: _nameError,
                        counterText: '',
                      ),
                      onChanged: (_) {
                        if (_nameError != null || _error != null) {
                          setState(() {
                            _nameError = null;
                            _error = null;
                          });
                        } else {
                          // Rebuild so PopScope.canPop reflects dirty state for
                          // barrier/back dismissal, not only the Cancel button.
                          setState(() {});
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('save-queue-description'),
                      controller: _description,
                      focusNode: _descriptionFocus,
                      enabled: !_saving,
                      minLines: 2,
                      maxLines: 4,
                      maxLength: playlistDescriptionMaxLength,
                      maxLengthEnforcement: MaxLengthEnforcement.none,
                      decoration: InputDecoration(
                        labelText: '描述（选填）',
                        errorText: _descriptionError,
                        alignLabelWithHint: true,
                        counterText:
                            '${_description.text.trim().length}/$playlistDescriptionMaxLength',
                      ),
                      onChanged: (_) {
                        if (_descriptionError != null || _error != null) {
                          setState(() {
                            _descriptionError = null;
                            _error = null;
                          });
                        } else {
                          setState(() {});
                        }
                      },
                    ),
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        _error!,
                        key: const Key('save-queue-error'),
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        TextButton(
                          key: const Key('save-queue-cancel'),
                          onPressed: _saving ? null : _cancel,
                          child: const Text('取消'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          key: const Key('save-queue-submit'),
                          onPressed: _saving || widget.uniqueTrackIds.isEmpty
                              ? null
                              : () => unawaited(_submit()),
                          child: Text(_saving ? '正在保存…' : '创建歌单'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// PC8: edit playlist name/description with optimistic-version (412) flow.
Future<PlaylistDetail?> showEditPlaylistDialog(
  BuildContext context, {
  required LibraryStore store,
  required PlaylistSummary playlist,
}) {
  return showDialog<PlaylistDetail>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _EditPlaylistDialog(store: store, playlist: playlist),
  );
}

class _EditPlaylistDialog extends StatefulWidget {
  const _EditPlaylistDialog({required this.store, required this.playlist});

  final LibraryStore store;
  final PlaylistSummary playlist;

  @override
  State<_EditPlaylistDialog> createState() => _EditPlaylistDialogState();
}

class _EditPlaylistDialogState extends State<_EditPlaylistDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _description = TextEditingController();
  final FocusNode _nameFocus = FocusNode(debugLabel: 'playlist-edit-name');
  final FocusNode _descriptionFocus = FocusNode(
    debugLabel: 'playlist-edit-description',
  );
  final FocusNode _reloadFocus = FocusNode(debugLabel: 'playlist-conflict');
  late String _initialName;
  late String _initialDescription;
  late int _baseVersion;
  PlaylistSummary? _conflictLatest;
  String? _nameError;
  String? _descriptionError;
  String? _error;
  bool _saving = false;
  bool _allowPop = false;
  bool _popping = false;
  bool _discardOpen = false;
  bool _gone = false;

  bool get _dirty =>
      _name.text != _initialName || _description.text != _initialDescription;

  @override
  void initState() {
    super.initState();
    _initialName = widget.playlist.name;
    _initialDescription = widget.playlist.description;
    _baseVersion = widget.playlist.version;
    _name.text = _initialName;
    _description.text = _initialDescription;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nameFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _nameFocus.dispose();
    _descriptionFocus.dispose();
    _reloadFocus.dispose();
    super.dispose();
  }

  void _pop(PlaylistDetail? result) {
    if (_popping || !mounted) return;
    _popping = true;
    setState(() {
      _allowPop = true;
      _saving = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(result);
    });
  }

  Future<void> _requestClose() async {
    if (_saving || _popping || _discardOpen) return;
    // A deleted playlist cannot be saved; allow leaving without a discard
    // prompt, then the page/sidebar refresh to the not-found state.
    if (_gone) {
      _pop(null);
      return;
    }
    if (!_dirty) {
      _pop(null);
      return;
    }
    setState(() => _discardOpen = true);
    final discard = await showDialog<bool>(
      context: context,
      builder: (_) => const _DiscardChangesDialog(),
    );
    if (!mounted) return;
    setState(() => _discardOpen = false);
    if (discard == true) _pop(null);
  }

  Future<void> _save() async {
    if (_saving || _popping || _gone) return;
    final nameError = playlistNameError(_name.text);
    final descriptionError = playlistDescriptionError(_description.text);
    if (nameError != null || descriptionError != null) {
      setState(() {
        _nameError = nameError;
        _descriptionError = descriptionError;
        _error = null;
      });
      (nameError != null ? _nameFocus : _descriptionFocus).requestFocus();
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _nameError = null;
      _descriptionError = null;
    });
    try {
      final updated = await widget.store.updatePlaylistInfo(
        playlistId: widget.playlist.id,
        expectedVersion: _baseVersion,
        name: _name.text.trim(),
        description: _description.text.trim(),
      );
      _pop(updated);
    } on LibraryException catch (error) {
      if (error.code == LibraryErrorCode.playlistNotFound) {
        _markGone();
        return;
      }
      if (_isPlaylistConflict(error)) {
        await _loadLatestForConflict();
      } else {
        _setGenericError();
      }
    } catch (_) {
      _setGenericError();
    }
  }

  void _markGone() {
    if (!mounted) return;
    setState(() {
      _saving = false;
      _gone = true;
      _conflictLatest = null;
      _error = '歌单已被删除';
    });
  }

  void _setGenericError() {
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = '保存失败，请重试。';
    });
  }

  Future<void> _loadLatestForConflict() async {
    PlaylistSummary? latest;
    var loadFailed = false;
    try {
      latest = (await widget.store.getPlaylist(widget.playlist.id))?.playlist;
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
        _conflictLatest = latest;
        _error = null;
      } else {
        _error = '保存失败，请重试。';
      }
    });
    if (latest != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reloadFocus.requestFocus();
      });
    }
  }

  void _reloadLatest() {
    final latest = _conflictLatest;
    if (latest == null || _saving) return;
    setState(() {
      _name.text = latest.name;
      _description.text = latest.description;
      _initialName = latest.name;
      _initialDescription = latest.description;
      _baseVersion = latest.version;
      _conflictLatest = null;
      _error = null;
      _nameError = null;
      _descriptionError = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nameFocus.requestFocus();
    });
  }

  Future<void> _retryLatest() async {
    final latest = _conflictLatest;
    if (latest == null || _saving) return;
    setState(() {
      _baseVersion = latest.version;
      _conflictLatest = null;
      _error = null;
    });
    await _save();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final latest = _conflictLatest;
    final locked = _saving || latest != null || _gone;
    return PopScope<Object?>(
      canPop: _allowPop || (!_saving && !_dirty && !_discardOpen),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_requestClose());
      },
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              unawaited(_requestClose()),
        },
        child: Dialog(
          key: const Key('playlist-edit-dialog'),
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text('编辑歌单信息', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 4),
                    const Text(
                      '名称 1–60 字；描述为纯文本，最多 300 字。',
                      key: Key('playlist-edit-helper'),
                      style: TextStyle(fontSize: 12, color: Color(0xFF5D6B66)),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('playlist-edit-name'),
                      controller: _name,
                      focusNode: _nameFocus,
                      enabled: !locked,
                      maxLength: playlistNameMaxLength,
                      maxLengthEnforcement: MaxLengthEnforcement.none,
                      decoration: InputDecoration(
                        labelText: '歌单名称',
                        errorText: _nameError,
                        counterText: '',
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
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('playlist-edit-description'),
                      controller: _description,
                      focusNode: _descriptionFocus,
                      enabled: !locked,
                      minLines: 2,
                      maxLines: 4,
                      maxLength: playlistDescriptionMaxLength,
                      maxLengthEnforcement: MaxLengthEnforcement.none,
                      decoration: InputDecoration(
                        labelText: '描述（选填）',
                        errorText: _descriptionError,
                        alignLabelWithHint: true,
                        counterText:
                            '${_description.text.trim().length}/$playlistDescriptionMaxLength',
                      ),
                      onChanged: (_) {
                        if (_descriptionError != null || _error != null) {
                          setState(() {
                            _descriptionError = null;
                            _error = null;
                          });
                        } else {
                          setState(() {});
                        }
                      },
                    ),
                    if (latest != null) ...<Widget>[
                      const SizedBox(height: 8),
                      Container(
                        key: const Key('playlist-edit-conflict'),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF3E0),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE6B36A)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            const Text(
                              '歌单已在电脑上更新',
                              key: Key('playlist-edit-conflict-title'),
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '电脑上的最新内容：名称“${latest.name}”，描述“${latest.description}”。你的修改尚未保存。',
                              key: const Key('playlist-edit-conflict-summary'),
                              style: const TextStyle(fontSize: 13),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.end,
                              children: <Widget>[
                                TextButton(
                                  key: const Key('playlist-edit-reload'),
                                  focusNode: _reloadFocus,
                                  onPressed: _saving ? null : _reloadLatest,
                                  child: const Text('重新载入并放弃我的修改'),
                                ),
                                FilledButton(
                                  key: const Key('playlist-edit-retry'),
                                  onPressed: _saving
                                      ? null
                                      : () => unawaited(_retryLatest()),
                                  child: const Text('基于最新版重试'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        _error!,
                        key: const Key('playlist-edit-error'),
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        TextButton(
                          key: const Key('playlist-edit-cancel'),
                          onPressed: _saving
                              ? null
                              : () => unawaited(_requestClose()),
                          child: const Text('取消'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          key: const Key('playlist-edit-save'),
                          onPressed: _saving || latest != null || _gone
                              ? null
                              : () => unawaited(_save()),
                          child: Text(_saving ? '正在保存…' : '保存'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DiscardChangesDialog extends StatefulWidget {
  const _DiscardChangesDialog();

  @override
  State<_DiscardChangesDialog> createState() => _DiscardChangesDialogState();
}

class _DiscardChangesDialogState extends State<_DiscardChangesDialog> {
  final FocusNode _continueFocus = FocusNode(debugLabel: 'discard-continue');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _continueFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _continueFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('discard-changes-dialog'),
      title: const Text('放弃未保存的修改？'),
      content: const Text('你修改了歌单信息，退出后这些修改不会保存。'),
      actions: <Widget>[
        TextButton(
          key: const Key('discard-changes-continue'),
          focusNode: _continueFocus,
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('继续编辑'),
        ),
        TextButton(
          key: const Key('discard-changes-discard'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('放弃修改'),
        ),
      ],
    );
  }
}

/// Result of a successful delete; carries the latest name so the toast uses
/// the version the user actually confirmed after a 412 refresh.
class PlaylistDeleteOutcome {
  const PlaylistDeleteOutcome({required this.name});

  final String name;
}

/// PC8: delete confirmation which performs the versioned delete itself, so a
/// failure stays in the confirmation with an inline message. On 412 it loads
/// and displays the latest name/summary before allowing another explicit click.
Future<PlaylistDeleteOutcome?> showDeletePlaylistDialog(
  BuildContext context, {
  required LibraryStore store,
  required PlaylistSummary playlist,
}) {
  return showDialog<PlaylistDeleteOutcome>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _DeletePlaylistDialog(store: store, playlist: playlist),
  );
}

class _DeletePlaylistDialog extends StatefulWidget {
  const _DeletePlaylistDialog({required this.store, required this.playlist});

  final LibraryStore store;
  final PlaylistSummary playlist;

  @override
  State<_DeletePlaylistDialog> createState() => _DeletePlaylistDialogState();
}

class _DeletePlaylistDialogState extends State<_DeletePlaylistDialog> {
  final FocusNode _cancelFocus = FocusNode(
    debugLabel: 'playlist-delete-cancel',
  );
  late int _expectedVersion;
  late String _displayName;
  String? _conflictName;
  String? _conflictDescription;
  int? _conflictCount;
  String? _error;
  bool _gone = false;
  bool _saving = false;
  bool _popping = false;

  @override
  void initState() {
    super.initState();
    _expectedVersion = widget.playlist.version;
    _displayName = widget.playlist.name;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cancelFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _cancelFocus.dispose();
    super.dispose();
  }

  void _close() {
    if (_saving || _popping) return;
    Navigator.of(context).maybePop();
  }

  void _finish() {
    if (_popping || !mounted) return;
    _popping = true;
    setState(() => _saving = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        Navigator.of(context).pop(PlaylistDeleteOutcome(name: _displayName));
      }
    });
  }

  void _markGone() {
    if (!mounted) return;
    setState(() {
      _saving = false;
      _gone = true;
      _conflictName = null;
      _conflictDescription = null;
      _conflictCount = null;
      _error = '歌单已被删除';
    });
  }

  Future<void> _delete() async {
    if (_saving || _popping) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.store.deletePlaylist(
        playlistId: widget.playlist.id,
        expectedVersion: _expectedVersion,
      );
      _finish();
    } on LibraryException catch (error) {
      if (!mounted) return;
      if (error.code == LibraryErrorCode.playlistNotFound) {
        _markGone();
        return;
      }
      if (_isPlaylistConflict(error)) {
        PlaylistDetail? latest;
        var loadFailed = false;
        try {
          latest = await widget.store.getPlaylist(widget.playlist.id);
        } catch (_) {
          loadFailed = true;
        }
        if (!mounted) return;
        if (latest != null) {
          // Show what the next confirm would delete; never bump silently.
          setState(() {
            _saving = false;
            _expectedVersion = latest!.playlist.version;
            _displayName = latest.playlist.name;
            _conflictName = latest.playlist.name;
            _conflictDescription = latest.playlist.description;
            _conflictCount = latest.items.length;
            _error = '删除失败，请重试。';
          });
        } else if (!loadFailed) {
          _markGone();
        } else {
          setState(() {
            _saving = false;
            _error = '删除失败，请重试。';
          });
        }
        return;
      }
      setState(() {
        _saving = false;
        _error = '删除失败，请重试。';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '删除失败，请重试。';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope<Object?>(
      canPop: !_saving,
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): _close,
        },
        child: AlertDialog(
          key: const Key('playlist-delete-dialog'),
          title: Text('删除歌单“$_displayName”？'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('只会删除歌单，不会删除音频文件、收藏、离线下载或当前播放队列。此操作无法撤销。'),
                if (_conflictName != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    '电脑上的最新内容：名称“$_conflictName”，描述“$_conflictDescription”'
                    '（$_conflictCount 首歌曲）。再次点击“删除歌单”将删除这个最新版本。',
                    key: const Key('playlist-delete-conflict-summary'),
                    style: const TextStyle(fontSize: 13),
                  ),
                ],
                if (_error != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    key: const Key('playlist-delete-error'),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              key: const Key('playlist-delete-cancel'),
              focusNode: _cancelFocus,
              onPressed: _saving ? null : _close,
              child: const Text('取消'),
            ),
            FilledButton(
              key: const Key('playlist-delete-confirm'),
              style: FilledButton.styleFrom(
                backgroundColor: theme.colorScheme.error,
              ),
              onPressed: _saving || _gone ? null : () => unawaited(_delete()),
              child: Text(_saving ? '正在删除…' : '删除歌单'),
            ),
          ],
        ),
      ),
    );
  }
}

/// PC8: batch-removal confirmation (no undo).
Future<bool?> showRemovePlaylistTracksConfirmDialog(
  BuildContext context, {
  required int count,
}) {
  return showDialog<bool>(
    context: context,
    builder: (_) => _RemoveTracksConfirmDialog(count: count),
  );
}

class _RemoveTracksConfirmDialog extends StatelessWidget {
  const _RemoveTracksConfirmDialog({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('playlist-remove-confirm-dialog'),
      title: Text('从歌单移除 $count 首歌曲？'),
      content: const SizedBox(
        width: 420,
        child: Text('只从歌单移除，不会停止播放、改变播放队列、删除音频文件、收藏或离线下载。此操作无法撤销。'),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('playlist-remove-confirm-cancel'),
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('playlist-remove-confirm-submit'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text('移除 $count 首'),
        ),
      ],
    );
  }
}
