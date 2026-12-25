import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/playback/playback_controller.dart';
import 'package:personal_music_pc/playback/playback_widgets.dart';

/// Queue panel (S1-03/S1-05): rename/remove/reorder/play/clear while keeping
/// the current track; save the queue snapshot as a playlist (PC7).
class QueuePanel extends StatefulWidget {
  const QueuePanel({
    super.key,
    required this.controller,
    required this.store,
    required this.onClose,
    this.onSaveAsPlaylist,
  });

  final PlaybackController controller;
  final LibraryStore store;
  final VoidCallback onClose;

  /// Opens the save-as-playlist form; the queue itself never changes.
  final Future<void> Function()? onSaveAsPlaylist;

  @override
  State<QueuePanel> createState() => _QueuePanelState();
}

class _QueuePanelState extends State<QueuePanel> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'queue-panel');
  final FocusNode _saveFocus = FocusNode(debugLabel: 'queue-save-playlist');

  PlaybackController get controller => widget.controller;
  LibraryStore get store => widget.store;
  VoidCallback get onClose => widget.onClose;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focusNode.canRequestFocus) {
        _focusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _saveFocus.dispose();
    super.dispose();
  }

  Future<void> _handleSaveAsPlaylist() async {
    final callback = widget.onSaveAsPlaylist;
    if (callback == null) return;
    await callback();
    if (mounted && _saveFocus.canRequestFocus) _saveFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): onClose,
      },
      child: Focus(
        focusNode: _focusNode,
        child: Material(
          key: const Key('queue-panel'),
          elevation: 12,
          color: const Color(0xFFFBFDFC),
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              final tracks = controller.queueTracks;
              final count = tracks.length;
              final status = count == 0
                  ? '队列为空'
                  : (controller.playing ? '正在播放' : '已暂停');
              final clearReason = count == 0
                  ? '队列为空，无需清空'
                  : (count == 1 ? '队列中只有当前歌曲，无需清空' : '保留当前歌曲，清空其余队列');
              final currentTrack = controller.currentTrack;
              final currentTitle = count == 0
                  ? '队列为空'
                  : (currentTrack?.title ?? '未知曲目（不可用）');
              final footNote = count == 0
                  ? '队列为空时仍可切换播放模式，模式偏好会被保存。'
                  : (count == 1
                        ? '当前：$currentTitle · 单曲队列：顺序播放播完停止，其余模式会重复当前歌曲'
                        : '当前：$currentTitle');
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Text(
                                '播放队列',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '$count 首 · $status · ${controller.mode.label}',
                                key: const Key('queue-summary'),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF5D6B66),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Tooltip(
                          message: count == 0 ? '队列为空，无法存为歌单' : '将当前播放队列存为歌单',
                          child: TextButton(
                            key: const Key('queue-save-playlist'),
                            focusNode: _saveFocus,
                            onPressed:
                                count == 0 || widget.onSaveAsPlaylist == null
                                ? null
                                : () => unawaited(_handleSaveAsPlaylist()),
                            child: const Text('存为歌单'),
                          ),
                        ),
                        Tooltip(
                          message: clearReason,
                          child: TextButton(
                            key: const Key('queue-clear'),
                            onPressed: controller.canClear
                                ? () => unawaited(
                                    controller.clearQueueKeepingCurrent(),
                                  )
                                : null,
                            child: const Text('清空'),
                          ),
                        ),
                        IconButton(
                          key: const Key('queue-close'),
                          tooltip: '关闭播放队列',
                          onPressed: onClose,
                          icon: const Icon(Icons.close, size: 20),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: count == 0
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    Icons.queue_music,
                                    size: 40,
                                    color: Color(0xFF93A19B),
                                  ),
                                  SizedBox(height: 8),
                                  Text(
                                    '队列是空的',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  SizedBox(height: 4),
                                  Text(
                                    '从音乐库播放专辑、歌单或歌曲，队列会出现在这里。',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF5D6B66),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : ReorderableListView.builder(
                            key: const Key('queue-list'),
                            buildDefaultDragHandles: false,
                            padding: EdgeInsets.zero,
                            itemCount: count,
                            onReorderItem: (from, to) =>
                                unawaited(controller.moveQueueItem(from, to)),
                            itemBuilder: (context, index) =>
                                _row(context, index, tracks[index], count),
                          ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                    child: Text(
                      footNote,
                      key: const Key('queue-footnote'),
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF5D6B66),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, int index, LibraryTrack? track, int count) {
    final current = index == controller.currentIndex;
    final title = track?.title ?? '未知曲目（不可用）';
    final artist = (track?.artist ?? '').trim();
    final unavailable = track == null || track.isMissing;
    final durationMs = track?.durationMs ?? 0;
    final subtitleParts = <String>[
      if (artist.isNotEmpty) artist,
      if (durationMs > 0) formatPlaybackClock(durationMs),
      if (unavailable) '文件不可用',
    ];
    return Material(
      key: ValueKey<String>('queue-row-$index'),
      color: current ? const Color(0xFFE3F0EA) : Colors.transparent,
      child: SizedBox(
        height: 64,
        child: Row(
          children: <Widget>[
            ReorderableDragStartListener(
              index: index,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.drag_handle,
                  size: 20,
                  color: Color(0xFF93A19B),
                ),
              ),
            ),
            Expanded(
              child: InkWell(
                key: ValueKey<String>('queue-play-$index'),
                onTap: () => unawaited(controller.playQueueIndex(index)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  child: Row(
                    children: <Widget>[
                      PlaybackArtwork(store: store, track: track, size: 36),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                if (current) ...<Widget>[
                                  const SizedBox(width: 6),
                                  const Text(
                                    '正在播放',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: Color(0xFF2F6B5F),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            if (subtitleParts.isNotEmpty)
                              Text(
                                subtitleParts.join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF5D6B66),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              key: ValueKey<String>('queue-up-$index'),
              tooltip: '上移 $title',
              visualDensity: VisualDensity.compact,
              onPressed: index == 0
                  ? null
                  : () => unawaited(controller.moveQueueItem(index, index - 1)),
              icon: const Icon(Icons.arrow_upward, size: 16),
            ),
            IconButton(
              key: ValueKey<String>('queue-down-$index'),
              tooltip: '下移 $title',
              visualDensity: VisualDensity.compact,
              onPressed: index == count - 1
                  ? null
                  : () => unawaited(controller.moveQueueItem(index, index + 1)),
              icon: const Icon(Icons.arrow_downward, size: 16),
            ),
            IconButton(
              key: ValueKey<String>('queue-remove-$index'),
              tooltip: '从队列移除 $title',
              visualDensity: VisualDensity.compact,
              onPressed: () => unawaited(controller.removeQueueIndex(index)),
              icon: const Icon(Icons.delete_outline, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}
