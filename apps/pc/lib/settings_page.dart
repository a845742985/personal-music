import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:pm_domain/pm_domain.dart';
import 'package:pm_update/pm_update.dart';
import 'package:personal_music_pc/about/about_section.dart';
import 'package:personal_music_pc/app_info.dart';
import 'package:personal_music_pc/playback/output_device.dart';
import 'package:personal_music_pc/playback/playback_controller.dart';
import 'package:personal_music_pc/remote/remote_access_host.dart';
import 'package:personal_music_pc/remote/remote_access_section.dart';
import 'package:personal_music_pc/update/external_opener.dart';
import 'package:personal_music_pc/upload/upload_recovery_controller.dart';
import 'package:personal_music_pc/upload/upload_settings_section.dart';
import 'package:personal_music_pc/upload/upload_ui_helpers.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.controller,
    this.updateController,
    this.appInfo = AppInfo.current,
    this.openUrl,
    this.clock,
    this.scrollToAbout = false,
    this.onAboutRevealed,
    this.store,
    this.uploadPlatform,
    this.uploadService,
    this.uploadRecovery,
    this.uploadWriteProbe,
    this.pickUploadDirectory,
    this.openUploadFolder,
    this.uploadFolderExists,
    this.rescanUploadRoot,
    this.uploadClock,
    this.onLibraryChanged,
    this.remoteAccess,
  });

  final PlaybackController controller;

  /// Optional update core controller. Null keeps About (identity + legal
  /// documents) available while the update card explains that update
  /// checking is not enabled in this build/test.
  final UpdateController? updateController;

  /// Build-time app identity (injectable for tests).
  final AppInfo appInfo;

  /// Injectable external opener (repository/Releases buttons only).
  final ExternalUrlOpener? openUrl;

  /// Injectable clock for the manual-check cooldown display.
  final UpdateClock? clock;

  /// When true (set after clicking the update notice's “查看”), scrolls to the
  /// About group after the first frame.
  final bool scrollToAbout;

  /// Called once the About group scroll has been requested; the shell uses it
  /// to clear its one-shot flag.
  final VoidCallback? onAboutRevealed;

  /// Library store backing the 媒体库 (upload directory/tasks) section. Null
  /// (standalone SettingsPage tests) hides that section entirely.
  final LibraryStore? store;

  /// Upload platform for directory resolution/validation/saving.
  final UploadPlatform? uploadPlatform;

  /// Upload service for task list actions; owned by the caller.
  final UploadService? uploadService;

  /// Shell-owned startup recovery state (visible error + retry).
  final UploadRecoveryController? uploadRecovery;

  /// Optional write probe override (tests); null uses the store/default probe.
  final UploadWriteProbe? uploadWriteProbe;

  /// Injectable directory picker/opener/existence check for the 媒体库 card.
  final UploadDirectoryPicker? pickUploadDirectory;
  final UploadFolderOpener? openUploadFolder;
  final UploadFolderExists? uploadFolderExists;

  /// Background rescan for a newly created upload root.
  final UploadRootRescanner? rescanUploadRoot;

  /// Clock for the upload task list's refresh time (tests).
  final DateTime Function()? uploadClock;

  /// Notifies the shell that the library may have changed (new upload root
  /// rescanned, upload task re-ingested or recovered).
  final VoidCallback? onLibraryChanged;

  /// Optional embedded remote-access host. Null (existing tests and embedded
  /// uses) hides the 远程访问 section entirely and never starts a server.
  final RemoteAccessHost? remoteAccess;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final FocusNode _outputButtonFocus = FocusNode(debugLabel: 'output-device');
  final FocusNode _eqButtonFocus = FocusNode(debugLabel: 'eq-settings');
  final GlobalKey _aboutKey = GlobalKey();

  PlaybackController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    if (widget.scrollToAbout) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealAbout());
    }
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scrollToAbout && !oldWidget.scrollToAbout) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealAbout());
    }
  }

  void _revealAbout() {
    if (!mounted) return;
    final target = _aboutKey.currentContext;
    if (target != null) {
      // Instant jump so “查看” lands on the update card without an animation
      // that could steal focus or leave the card off-screen.
      Scrollable.ensureVisible(target, alignment: 0.0);
    }
    widget.onAboutRevealed?.call();
  }

  @override
  void dispose() {
    _outputButtonFocus.dispose();
    _eqButtonFocus.dispose();
    super.dispose();
  }

  Future<void> _openEqDialog() async {
    await showDialog<void>(
      context: context,
      builder: (_) => _EqDialog(controller: controller),
    );
    if (!mounted) return;
    if (_eqButtonFocus.context != null) _eqButtonFocus.requestFocus();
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
        return SingleChildScrollView(
          key: const Key('settings-page'),
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '设置',
                key: const Key('settings-title'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),
              if (widget.store != null) ...<Widget>[
                UploadSettingsSection(
                  store: widget.store!,
                  platform: widget.uploadPlatform,
                  uploadService: widget.uploadService,
                  uploadRecovery: widget.uploadRecovery,
                  uploadWriteProbe: widget.uploadWriteProbe,
                  pickDirectory: widget.pickUploadDirectory,
                  openFolder: widget.openUploadFolder,
                  folderExists: widget.uploadFolderExists,
                  rescanRoot: widget.rescanUploadRoot,
                  clock: widget.uploadClock,
                  onLibraryChanged: widget.onLibraryChanged,
                ),
                const SizedBox(height: 24),
              ],
              if (widget.remoteAccess != null) ...<Widget>[
                RemoteAccessSection(host: widget.remoteAccess!),
                const SizedBox(height: 24),
              ],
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
              const SizedBox(height: 16),
              Container(
                key: const Key('eq-section'),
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
                        const Icon(Icons.graphic_eq, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '音效',
                            key: const Key('eq-section-label'),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '当前：${controller.eqPresetName}',
                      key: const Key('eq-settings-current'),
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF71807A),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      '双端共用预设与参数；输出设备读写上方同一设置，不随 EQ 预设保存。',
                      style: TextStyle(fontSize: 12, color: Color(0xFF71807A)),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        key: const Key('eq-open'),
                        focusNode: _eqButtonFocus,
                        style: OutlinedButton.styleFrom(
                          alignment: Alignment.centerLeft,
                        ),
                        onPressed: () => unawaited(_openEqDialog()),
                        child: Row(
                          children: <Widget>[
                            const Expanded(child: Text('调整音效')),
                            const Icon(Icons.expand_more, size: 20),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              KeyedSubtree(
                key: _aboutKey,
                child: AboutSection(
                  updateController: widget.updateController,
                  appInfo: widget.appInfo,
                  openUrl: widget.openUrl,
                  clock: widget.clock,
                ),
              ),
            ],
          ),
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

const List<String> _eqBandLabels = <String>[
  '31.25',
  '62.5',
  '125',
  '250',
  '500',
  '1k',
  '2k',
  '4k',
  '8k',
  '16k',
];

String _formatEqDb(double value) {
  final text = value.toStringAsFixed(1);
  return value > 0 ? '+$text dB' : '$text dB';
}

/// PC M1 EQ dialog: 8 shared presets, 10-band graphic EQ, preamp/headroom and
/// the same output-device setting read/written by Settings (PC1). Preset/toggle
/// changes call the engine without reopening its stream; slider drags update
/// the engine live and persist on release.
class _EqDialog extends StatefulWidget {
  const _EqDialog({required this.controller});

  final PlaybackController controller;

  @override
  State<_EqDialog> createState() => _EqDialogState();
}

class _EqDialogState extends State<_EqDialog> {
  final FocusNode _enabledFocus = FocusNode(debugLabel: 'eq-enabled');
  final FocusNode _outputFocus = FocusNode(debugLabel: 'eq-output');
  final Map<int, double> _dragBands = <int, double>{};
  double? _dragPreamp;

  PlaybackController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _enabledFocus.canRequestFocus) {
        _enabledFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _enabledFocus.dispose();
    _outputFocus.dispose();
    super.dispose();
  }

  Future<void> _changeOutput() async {
    if (!controller.outputFeature || controller.outputSwitching) return;
    final choice = await showDialog<_OutputChoice>(
      context: context,
      builder: (_) => _OutputDeviceDialog(controller: controller),
    );
    if (!mounted) return;
    if (_outputFocus.context != null) _outputFocus.requestFocus();
    if (choice == null) return;
    if (choice.follow) {
      await controller.selectOutputFollow();
    } else {
      await controller.selectOutputDevice(choice.endpointId!);
    }
    if (mounted && _outputFocus.context != null) _outputFocus.requestFocus();
  }

  void _selectPreset(String id) {
    setState(() {
      _dragBands.clear();
      _dragPreamp = null;
    });
    unawaited(controller.applyEqPreset(id));
  }

  void _reset() {
    setState(() {
      _dragBands.clear();
      _dragPreamp = null;
    });
    unawaited(controller.resetEq());
  }

  void _onBandChanged(int index, double value) {
    setState(() => _dragBands[index] = value);
    unawaited(controller.setEqBandGain(index, value, persist: false));
  }

  Future<void> _commitBand(int index, double value) async {
    await controller.setEqBandGain(index, value, persist: true);
    if (mounted && _dragBands[index] == value) {
      setState(() => _dragBands.remove(index));
    }
  }

  void _onPreampChanged(double value) {
    setState(() => _dragPreamp = value);
    unawaited(controller.setEqPreampDb(value, persist: false));
  }

  Future<void> _commitPreamp(double value) async {
    await controller.setEqPreampDb(value, persist: true);
    if (mounted && _dragPreamp == value) {
      setState(() => _dragPreamp = null);
    }
  }

  Widget _bandRow(BuildContext context, EqSettings settings, int index) {
    final value = _dragBands[index] ?? settings.bandGains[index];
    return SizedBox(
      height: 48,
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 52,
            child: Text(
              _eqBandLabels[index],
              style: const TextStyle(fontSize: 12, color: Color(0xFF5D6B66)),
            ),
          ),
          Expanded(
            child: Slider(
              key: ValueKey<String>('eq-band-$index'),
              min: eqMinBandGainDb,
              max: eqMaxBandGainDb,
              divisions: 48,
              value: value.clamp(eqMinBandGainDb, eqMaxBandGainDb).toDouble(),
              label: _formatEqDb(value),
              onChanged: (next) => _onBandChanged(index, next),
              onChangeEnd: (next) => unawaited(_commitBand(index, next)),
            ),
          ),
          SizedBox(
            width: 68,
            child: Text(
              _formatEqDb(value),
              key: ValueKey<String>('eq-band-value-$index'),
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 12, color: Color(0xFF5D6B66)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(BuildContext context) {
    final settings = controller.eqSettings;
    final theme = Theme.of(context);
    final preamp = _dragPreamp ?? settings.preampDb;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760, maxHeight: 780),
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
                    '音效',
                    key: const Key('eq-title'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  key: const Key('eq-dialog-close'),
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 2),
            const Text(
              '同一套预设与参数，让 Windows 与 Android 听感一致；输出设备与设置页共用同一设置，不随 EQ 预设保存。',
              style: TextStyle(fontSize: 12, color: Color(0xFF71807A)),
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Text('均衡器', style: theme.textTheme.titleSmall),
                const SizedBox(width: 10),
                Text(
                  settings.enabled ? '已开启' : '已关闭',
                  key: const Key('eq-enabled-state'),
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF71807A),
                  ),
                ),
                const Spacer(),
                Semantics(
                  label: '均衡器开关',
                  child: Switch(
                    key: const Key('eq-enabled'),
                    focusNode: _enabledFocus,
                    value: settings.enabled,
                    onChanged: (value) =>
                        unawaited(controller.setEqEnabled(value)),
                  ),
                ),
              ],
            ),
            const Divider(height: 14),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text('预设', style: theme.textTheme.titleSmall),
                        const Spacer(),
                        Text(
                          '当前：${controller.eqPresetName}',
                          key: const Key('eq-dialog-current'),
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF5D6B66),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: <Widget>[
                        for (final preset in eqPresets)
                          Tooltip(
                            message: preset.tagline,
                            child: ChoiceChip(
                              key: ValueKey<String>('eq-preset-${preset.id}'),
                              label: Text(preset.name),
                              selected: settings.presetId == preset.id,
                              showCheckmark: false,
                              onSelected: (_) => _selectPreset(preset.id),
                            ),
                          ),
                      ],
                    ),
                    if (controller.eqError != null) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(
                        controller.eqError!,
                        key: const Key('eq-error'),
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text('均衡器（10 段）', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    for (var i = 0; i < eqBandCount; i++)
                      _bandRow(context, settings, i),
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        Text('前置增益', style: theme.textTheme.titleSmall),
                        const Spacer(),
                        Tooltip(
                          message: '自动前置增益 = −max(0, 各段最大增益)',
                          child: ChoiceChip(
                            key: const Key('eq-preamp-auto'),
                            label: const Text('自动'),
                            selected: settings.preampAuto,
                            showCheckmark: false,
                            onSelected: (selected) {
                              if (!selected) return;
                              setState(() => _dragPreamp = null);
                              unawaited(controller.setEqPreampAuto());
                            },
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: <Widget>[
                        const SizedBox(width: 52),
                        Expanded(
                          child: Slider(
                            key: const Key('eq-preamp'),
                            min: eqMinPreampDb,
                            max: eqMaxPreampDb,
                            divisions: 72,
                            value: preamp
                                .clamp(eqMinPreampDb, eqMaxPreampDb)
                                .toDouble(),
                            label: _formatEqDb(preamp),
                            onChanged: _onPreampChanged,
                            onChangeEnd: (value) =>
                                unawaited(_commitPreamp(value)),
                          ),
                        ),
                        SizedBox(
                          width: 68,
                          child: Text(
                            _formatEqDb(preamp),
                            key: const Key('eq-preamp-value'),
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF5D6B66),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Text(
                      '自动前置增益 = −max(0, 各段最大增益)；手动调节会覆盖自动值。',
                      style: TextStyle(fontSize: 12, color: Color(0xFF71807A)),
                    ),
                    const SizedBox(height: 14),
                    const Divider(height: 1),
                    const SizedBox(height: 10),
                    Text('输出设备', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    const Text(
                      '与设置页读写同一输出设置，不随 EQ 预设保存。',
                      style: TextStyle(fontSize: 12, color: Color(0xFF71807A)),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      key: const Key('eq-output-open'),
                      focusNode: _outputFocus,
                      style: OutlinedButton.styleFrom(
                        alignment: Alignment.centerLeft,
                      ),
                      onPressed:
                          !controller.outputFeature ||
                              controller.outputSwitching
                          ? null
                          : () => unawaited(_changeOutput()),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              controller.outputValueLabel,
                              key: const Key('eq-output-value'),
                            ),
                          ),
                          const Icon(Icons.expand_more, size: 20),
                        ],
                      ),
                    ),
                    if (controller.outputError != null) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(
                        controller.outputError!,
                        key: const Key('eq-output-error'),
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(height: 14),
            Row(
              children: <Widget>[
                TextButton.icon(
                  key: const Key('eq-reset'),
                  onPressed: _reset,
                  icon: const Icon(Icons.restart_alt, size: 18),
                  label: const Text('恢复默认'),
                ),
                const Spacer(),
                FilledButton(
                  key: const Key('eq-close'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('完成'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () {
          Navigator.of(context).maybePop();
        },
      },
      child: Dialog(
        key: const Key('eq-dialog'),
        insetPadding: const EdgeInsets.all(24),
        child: Semantics(
          namesRoute: true,
          label: '音效',
          container: true,
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => _content(context),
          ),
        ),
      ),
    );
  }
}
