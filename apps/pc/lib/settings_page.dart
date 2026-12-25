import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:personal_music_pc/playback/output_device.dart';
import 'package:personal_music_pc/playback/playback_controller.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.controller});

  final PlaybackController controller;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final FocusNode _outputButtonFocus = FocusNode(debugLabel: 'output-device');

  PlaybackController get controller => widget.controller;

  @override
  void dispose() {
    _outputButtonFocus.dispose();
    super.dispose();
  }

  Future<void> _openOutputDialog() async {
    if (!controller.outputFeature || controller.outputSwitching) return;
    final choice = await showDialog<_OutputChoice>(
      context: context,
      builder: (_) => _OutputDeviceDialog(controller: controller),
    );
    if (!mounted) return;
    if (_outputButtonFocus.context != null) {
      _outputButtonFocus.requestFocus();
    }
    if (choice == null) return;
    if (choice.follow) {
      await controller.selectOutputFollow();
    } else {
      await controller.selectOutputDevice(choice.endpointId!);
    }
    if (mounted && _outputButtonFocus.context != null) {
      _outputButtonFocus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final busy = controller.outputSwitching;
        final busyName = controller.outputSwitchingName;
        final valueLabel = busy
            ? '正在切换到 ${busyName ?? '输出设备'}…'
            : controller.outputValueLabel;
        final error = controller.outputError;
        final warning = controller.outputFeature && controller.outputUnavailable
            ? controller.outputBlockedMessage
            : null;
        final snapshotError = controller.outputSnapshotError;
        return ListView(
          key: const Key('settings-page'),
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
          children: <Widget>[
            Text(
              '设置',
              key: const Key('settings-title'),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 16),
            Text('播放与音效', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            Container(
              key: const Key('output-device-section'),
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFFD7E2DC)),
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.speaker_outlined, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '输出设备',
                          key: const Key('output-device-label'),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      if (warning != null)
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 18,
                          color: Theme.of(context).colorScheme.error,
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'WASAPI 共享模式 · 仅影响这台电脑的播放',
                    key: Key('output-device-description'),
                    style: TextStyle(fontSize: 12, color: Color(0xFF71807A)),
                  ),
                  if (snapshotError.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(
                      '输出设备状态读取异常：$snapshotError',
                      key: const Key('output-device-snapshot-error'),
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Semantics(
                    liveRegion: busy,
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        key: const Key('output-device-open'),
                        focusNode: _outputButtonFocus,
                        style: OutlinedButton.styleFrom(
                          alignment: Alignment.centerLeft,
                        ),
                        onPressed: !controller.outputFeature || busy
                            ? null
                            : () => unawaited(_openOutputDialog()),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                valueLabel,
                                key: const Key('output-device-value'),
                              ),
                            ),
                            const Icon(Icons.expand_more, size: 20),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (warning != null) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(
                      warning,
                      key: const Key('output-device-warning'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  if (error != null) ...<Widget>[
                    const SizedBox(height: 10),
                    Semantics(
                      role: SemanticsRole.alert,
                      container: true,
                      child: Text(
                        error,
                        key: const Key('output-device-error'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _OutputChoice {
  const _OutputChoice.follow() : follow = true, endpointId = null;
  const _OutputChoice.endpoint(this.endpointId) : follow = false;

  final bool follow;
  final String? endpointId;
}

class _OutputDeviceDialog extends StatefulWidget {
  const _OutputDeviceDialog({required this.controller});

  final PlaybackController controller;

  @override
  State<_OutputDeviceDialog> createState() => _OutputDeviceDialogState();
}

class _OutputDeviceDialogState extends State<_OutputDeviceDialog> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'output-device-dialog');

  PlaybackController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focusNode.canRequestFocus) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () {
          Navigator.of(context).maybePop();
        },
      },
      child: Focus(
        focusNode: _focusNode,
        child: Dialog(
          key: const Key('output-device-dialog'),
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              final labels = buildOutputOptionLabels(
                controller.outputEndpoints,
              );
              final busy = controller.outputSwitching;
              final selection = controller.outputSelection;
              final unavailable =
                  selection.isExplicit && controller.outputUnavailable;
              final defaultEndpoint = controller.outputDefaultEndpoint;
              final followLabel = defaultEndpoint == null
                  ? '跟随系统默认（未检测到输出设备）'
                  : '跟随系统默认（当前：${defaultEndpoint.name}）';
              return ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '输出设备',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            key: const Key('output-dialog-close'),
                            tooltip: '关闭',
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'WASAPI 共享模式 · 仅影响这台电脑的播放',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF71807A),
                        ),
                      ),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 420),
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              if (unavailable)
                                _option(
                                  key: const ValueKey<String>(
                                    'output-option-unavailable',
                                  ),
                                  label: '当前选择（不可用）：${selection.name ?? ''}',
                                  selected: true,
                                  enabled: false,
                                  onTap: null,
                                ),
                              _option(
                                key: const ValueKey<String>(
                                  'output-option-follow',
                                ),
                                label: followLabel,
                                selected: !selection.isExplicit,
                                enabled: !busy,
                                onTap: busy
                                    ? null
                                    : () => Navigator.of(context)
                                          .pop(const _OutputChoice.follow()),
                              ),
                              for (final endpoint in controller.outputEndpoints)
                                _option(
                                  key: ValueKey<String>(
                                    'output-option-${endpoint.id}',
                                  ),
                                  label:
                                      '${labels[endpoint.id] ?? outputEndpointBaseLabel(endpoint)}'
                                      '${endpoint.id == defaultEndpoint?.id ? '（系统默认）' : ''}',
                                  selected:
                                      selection.isExplicit &&
                                      selection.deviceId == endpoint.id,
                                  enabled: !busy,
                                  onTap: busy
                                      ? null
                                      : () => Navigator.of(context).pop(
                                          _OutputChoice.endpoint(endpoint.id),
                                        ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _option({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback? onTap,
    bool enabled = true,
  }) {
    final color = enabled ? null : const Color(0xFF8A9691);
    return Semantics(
      selected: selected,
      enabled: enabled,
      inMutuallyExclusiveGroup: enabled,
      button: true,
      container: true,
      child: InkWell(
        key: key,
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
          child: Row(
            children: <Widget>[
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 20,
                color: color,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(label, style: TextStyle(color: color)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
