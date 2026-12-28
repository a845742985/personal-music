import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:pm_domain/pm_domain.dart';
import 'package:personal_music_pc/covers/cover_variants.dart';
import 'package:personal_music_pc/playback/playback_controller.dart';

const Color _accent = Color(0xFF2F6B5F);
const Color _muted = Color(0xFF5D6B66);

String formatPlaybackClock(int ms) {
  if (ms <= 0) return '0:00';
  final totalSeconds = ms ~/ 1000;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

IconData playbackModeIcon(PlaybackMode mode) {
  switch (mode) {
    case PlaybackMode.sequential:
      return Icons.format_list_numbered;
    case PlaybackMode.repeatAll:
      return Icons.repeat;
    case PlaybackMode.repeatOne:
      return Icons.repeat_one;
    case PlaybackMode.shuffle:
      return Icons.shuffle;
  }
}

String playbackModeHint(PlaybackController controller) {
  final length = controller.queueLength;
  if (length == 0) {
    return '队列为空：选择只保存播放模式，下次播放生效。';
  }
  if (length == 1) {
    return '队列只有 1 首歌曲：顺序播放播完后停止；列表循环、单曲循环与随机播放会继续播放这首歌。';
  }
  return '切换模式不会改变队列顺序、当前曲目、播放进度或播放状态。';
}

/// Single playback-mode button (one per player view). Opens the four-option
/// radio-style menu, applies the choice, then returns focus to this button.
class PlaybackModeButton extends StatefulWidget {
  const PlaybackModeButton({
    super.key,
    required this.controller,
    required this.buttonKey,
    this.compact = false,
  });

  final PlaybackController controller;
  final Key buttonKey;
  final bool compact;

  @override
  State<PlaybackModeButton> createState() => _PlaybackModeButtonState();
}

class _PlaybackModeButtonState extends State<PlaybackModeButton> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'play-mode');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _openModeDialog() async {
    final controller = widget.controller;
    final hint = playbackModeHint(controller);
    final selected = await showDialog<PlaybackMode>(
      context: context,
      builder: (dialogContext) => _PlaybackModeDialog(
        controller: controller,
        initialMode: controller.mode,
        hint: hint,
      ),
    );
    if (selected != null) {
      await controller.setMode(selected);
    }
    if (mounted) {
      _focusNode.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final mode = widget.controller.mode;
        return Semantics(
          button: true,
          label: '播放模式：${mode.label}',
          child: OutlinedButton.icon(
            key: widget.buttonKey,
            focusNode: _focusNode,
            onPressed: () => unawaited(_openModeDialog()),
            icon: Icon(playbackModeIcon(mode), size: 18),
            label: Text(
              widget.compact ? mode.label : '播放模式：${mode.label}',
              overflow: TextOverflow.ellipsis,
            ),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: _accent,
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
          ),
        );
      },
    );
  }
}

class _PlaybackModeDialog extends StatelessWidget {
  const _PlaybackModeDialog({
    required this.controller,
    required this.initialMode,
    required this.hint,
  });

  final PlaybackController controller;
  final PlaybackMode initialMode;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () {
          Navigator.of(context).maybePop();
        },
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          key: const Key('playback-mode-dialog'),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Expanded(
                        child: Text(
                          '播放模式',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        key: const Key('mode-dialog-close'),
                        tooltip: '关闭',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    hint,
                    key: const Key('mode-dialog-hint'),
                    style: const TextStyle(fontSize: 13, color: _muted),
                  ),
                  const SizedBox(height: 8),
                  for (final mode in PlaybackMode.values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Semantics(
                        selected: mode == initialMode,
                        button: true,
                        label: '${mode.label}：${mode.description}',
                        child: Material(
                          color: mode == initialMode
                              ? const Color(0xFFE3F0EA)
                              : const Color(0xFFF7F9F8),
                          borderRadius: BorderRadius.circular(8),
                          child: InkWell(
                            key: Key('mode-option-${mode.wireName}'),
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => Navigator.of(context).pop(mode),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Icon(
                                      playbackModeIcon(mode),
                                      size: 20,
                                      color: _accent,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          mode.label,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          mode.description,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: _muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    mode == initialMode
                                        ? Icons.radio_button_checked
                                        : Icons.radio_button_unchecked,
                                    size: 20,
                                    color: mode == initialMode
                                        ? _accent
                                        : const Color(0xFF93A19B),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 4),
                  const Text(
                    '单曲循环下仍可手动上一首/下一首（按列表循环首尾规则）；随机播放只生成播放次序，不会重排队列。',
                    style: TextStyle(fontSize: 12, color: _muted),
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

/// A slider that keeps its own drag position to avoid seeking/DB-writing on
/// every pointer move; the committed value is applied on release.
class PlaybackProgressSlider extends StatefulWidget {
  const PlaybackProgressSlider({
    super.key,
    required this.controller,
    required this.sliderKey,
    this.semanticLabel = '播放进度',
  });

  final PlaybackController controller;
  final Key sliderKey;
  final String semanticLabel;

  @override
  State<PlaybackProgressSlider> createState() => _PlaybackProgressSliderState();
}

class _PlaybackProgressSliderState extends State<PlaybackProgressSlider> {
  double? _dragValue;

  @override
  void didUpdateWidget(covariant PlaybackProgressSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _dragValue = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final duration = controller.durationMs;
    final enabled = !controller.isEmpty && duration > 0;
    final maxValue = duration > 0 ? duration.toDouble() : 1.0;
    var value = (_dragValue ?? controller.positionMs.toDouble());
    value = value.clamp(0.0, maxValue).toDouble();
    return Semantics(
      label: widget.semanticLabel,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 3,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
        ),
        child: Slider(
          key: widget.sliderKey,
          min: 0,
          max: maxValue,
          value: value,
          onChanged: enabled
              ? (next) => setState(() => _dragValue = next)
              : null,
          onChangeEnd: enabled
              ? (next) {
                  setState(() => _dragValue = null);
                  unawaited(controller.seek(next.round()));
                }
              : null,
        ),
      ),
    );
  }
}

class PlaybackVolumeSlider extends StatefulWidget {
  const PlaybackVolumeSlider({
    super.key,
    required this.controller,
    required this.sliderKey,
  });

  final PlaybackController controller;
  final Key sliderKey;

  @override
  State<PlaybackVolumeSlider> createState() => _PlaybackVolumeSliderState();
}

class _PlaybackVolumeSliderState extends State<PlaybackVolumeSlider> {
  double? _dragValue;

  @override
  void didUpdateWidget(covariant PlaybackVolumeSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) _dragValue = null;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final value = (_dragValue ?? controller.volume).clamp(0.0, 1.0).toDouble();
    return Semantics(
      label: '音量',
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 3,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
        ),
        child: Slider(
          key: widget.sliderKey,
          min: 0,
          max: 1,
          value: value,
          onChanged: (next) => setState(() => _dragValue = next),
          onChangeEnd: (next) {
            setState(() => _dragValue = null);
            unawaited(controller.setVolume(next));
          },
        ),
      ),
    );
  }
}

class PlaybackArtwork extends StatelessWidget {
  const PlaybackArtwork({
    super.key,
    required this.store,
    required this.track,
    required this.size,
  });

  final LibraryStore store;
  final LibraryTrack? track;
  final double size;

  @override
  Widget build(BuildContext context) {
    Widget placeholder() => Container(
      width: size,
      height: size,
      color: const Color(0xFFDCEBE4),
      alignment: Alignment.center,
      child: Icon(Icons.music_note, size: size * 0.5, color: _accent),
    );
    Widget child = placeholder();
    final current = track;
    if (current != null) {
      final path = store.coverFilePath(
        current,
        size: coverVariantSizeFor(size),
      );
      if (path != null) {
        child = Image.file(
          File(path),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => placeholder(),
        );
      }
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(width: size, height: size, child: child),
    );
  }
}

String trackSubtitle(LibraryTrack? track) {
  if (track == null) return '未知曲目';
  final parts = <String>[
    if ((track.artist ?? '').trim().isNotEmpty) track.artist!.trim(),
    if (track.isMissing) '文件不可用',
  ];
  return parts.join(' · ');
}
