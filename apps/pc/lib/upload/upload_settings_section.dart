import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/upload/upload_dir_dialog.dart';
import 'package:personal_music_pc/upload/upload_recovery_controller.dart';
import 'package:personal_music_pc/upload/upload_tasks_dialog.dart';
import 'package:personal_music_pc/upload/upload_ui_helpers.dart';

/// Settings → 媒体库 section (design §7).
///
/// Top card: current upload directory (resolved without creating anything),
/// "更改…" (pick → `validateUploadDir` → confirmation dialog → `saveUploadDir`
/// → optional background rescan for a new root) and "打开文件夹" (enabled only
/// when the directory exists; injectable opener).
///
/// Below: startup recovery status/retry (from the shell's
/// [UploadRecoveryController]) and "查看上传任务 (N)" opening
/// [UploadTasksDialog]. Without a platform/service the section degrades to a
/// visible "未启用" card instead of throwing, so existing settings tests and
/// embedded uses keep working.
class UploadSettingsSection extends StatefulWidget {
  const UploadSettingsSection({
    super.key,
    required this.store,
    this.platform,
    this.uploadService,
    this.uploadRecovery,
    this.uploadWriteProbe,
    this.pickDirectory,
    this.openFolder,
    this.folderExists,
    this.rescanRoot,
    this.clock,
    this.onLibraryChanged,
  });

  final LibraryStore store;

  /// Upload platform used by `resolveUploadDirPath`/`validateUploadDir`/
  /// `saveUploadDir`. Null makes the directory part unavailable.
  final UploadPlatform? platform;

  /// Upload service for task list actions/cleanup. Null disables the list.
  final UploadService? uploadService;

  /// Shell-owned startup recovery state, shown/retried here.
  final UploadRecoveryController? uploadRecovery;

  /// Injectable write probe (`defaultUploadWriteProbe` when null).
  final UploadWriteProbe? uploadWriteProbe;

  final UploadDirectoryPicker? pickDirectory;
  final UploadFolderOpener? openFolder;
  final UploadFolderExists? folderExists;

  /// Rescans a newly created upload root in the background; failures are shown
  /// as non-blocking inline errors.
  final UploadRootRescanner? rescanRoot;

  /// Injectable clock for the task-list refresh time.
  final DateTime Function()? clock;

  /// Refreshes the shell (track count/roots) when a task completion or
  /// recovery changes the library.
  final VoidCallback? onLibraryChanged;

  @override
  State<UploadSettingsSection> createState() => _UploadSettingsSectionState();
}

class _UploadSettingsSectionState extends State<UploadSettingsSection> {
  final FocusNode _changeFocus = FocusNode(debugLabel: 'upload-dir-change');
  bool _dirLoaded = false;
  String? _path;
  bool _explicit = false;
  bool _dirExists = false;
  String? _loadError;
  bool _dirBusy = false;
  String? _dirError;
  String? _notice;
  bool _rescanRunning = false;
  ScanSummary? _rescanResult;
  String? _rescanError;
  int _rescanSerial = 0;
  int? _taskCount;
  bool _taskCountFailed = false;
  int _recoveryRefreshAttempt = 0;

  bool get _enabled => widget.platform != null || widget.uploadService != null;
  bool get _tasksAvailable => widget.uploadService != null;
  UploadFolderExists get _folderExists =>
      widget.folderExists ?? defaultUploadFolderExists;

  @override
  void initState() {
    super.initState();
    widget.uploadRecovery?.addListener(_onRecoveryChanged);
    _recoveryRefreshAttempt = widget.uploadRecovery?.attempts ?? 0;
    if (widget.platform != null) unawaited(_loadDirectory());
    if (_tasksAvailable) unawaited(_refreshTaskCount());
  }

  @override
  void didUpdateWidget(covariant UploadSettingsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uploadRecovery != widget.uploadRecovery) {
      oldWidget.uploadRecovery?.removeListener(_onRecoveryChanged);
      widget.uploadRecovery?.addListener(_onRecoveryChanged);
      _recoveryRefreshAttempt = widget.uploadRecovery?.attempts ?? 0;
    }
    if (oldWidget.store != widget.store ||
        oldWidget.platform != widget.platform) {
      _dirLoaded = false;
      _path = null;
      _dirExists = false;
      _loadError = null;
      if (widget.platform != null) unawaited(_loadDirectory());
    }
    if (oldWidget.uploadService == null && widget.uploadService != null) {
      unawaited(_refreshTaskCount());
    }
  }

  @override
  void dispose() {
    widget.uploadRecovery?.removeListener(_onRecoveryChanged);
    _changeFocus.dispose();
    super.dispose();
  }

  void _onRecoveryChanged() {
    if (!mounted) return;
    setState(() {});
    final recovery = widget.uploadRecovery;
    if (recovery != null &&
        recovery.succeeded &&
        recovery.attempts != _recoveryRefreshAttempt) {
      _recoveryRefreshAttempt = recovery.attempts;
      if (_tasksAvailable) unawaited(_refreshTaskCount());
    }
  }

  Future<void> _loadDirectory() async {
    final store = widget.store;
    final platform = widget.platform;
    if (platform == null) return;
    try {
      final settings = await store.getUploadSettings();
      final path = await store.resolveUploadDirPath(platform: platform);
      final exists = path != null && _folderExists(path);
      if (!mounted) return;
      setState(() {
        _dirLoaded = true;
        _explicit = settings != null;
        _path = path;
        _dirExists = exists;
        _loadError = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _dirLoaded = true;
        _explicit = false;
        _path = null;
        _dirExists = false;
        _loadError = '无法读取上传目录设置，请重试。';
      });
    }
  }

  Future<void> _refreshTaskCount() async {
    if (!_tasksAvailable) return;
    try {
      final tasks = await widget.store.listUploadTasks(limit: 100);
      if (!mounted) return;
      setState(() {
        _taskCount = tasks.length;
        _taskCountFailed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _taskCountFailed = true);
    }
  }

  void _focusChange() {
    if (!mounted) return;
    // The button is disabled while a picker/dialog is open; request focus only
    // after the enabling rebuild so it can accept focus again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_changeFocus.context != null) _changeFocus.requestFocus();
    });
  }

  Future<void> _retryRecovery() async {
    final recovery = widget.uploadRecovery;
    if (recovery == null || recovery.running) return;
    await recovery.retry();
    if (!mounted) return;
    if (recovery.succeeded) widget.onLibraryChanged?.call();
  }

  Future<void> _pickAndChange() async {
    final platform = widget.platform;
    if (_dirBusy || platform == null) return;
    final picker = widget.pickDirectory ?? pickUploadDirectoryWithFileSelector;
    setState(() {
      _dirBusy = true;
      _dirError = null;
      _notice = null;
    });
    String? picked;
    var pickerFailed = false;
    try {
      picked = await picker();
    } catch (_) {
      pickerFailed = true;
    }
    if (!mounted) return;
    if (pickerFailed) {
      setState(() {
        _dirBusy = false;
        _dirError = '选择目录失败，请重试。';
      });
      _focusChange();
      return;
    }
    if (picked == null) {
      setState(() => _dirBusy = false);
      _focusChange();
      return;
    }
    final raw = picked.trim();
    UploadDirPlan? plan;
    String? rootPath;
    try {
      plan = await widget.store.validateUploadDir(
        raw,
        platform: platform,
        writeProbe: widget.uploadWriteProbe,
      );
      final rootId = plan.rootId;
      if (plan.isValid &&
          plan.kind == UploadDirKind.insideRoot &&
          rootId != null) {
        rootPath = (await widget.store.getRoot(rootId))?.path;
      }
    } catch (_) {
      plan = null;
    }
    if (!mounted) return;
    if (plan == null) {
      setState(() {
        _dirBusy = false;
        _dirError = '校验上传目录失败，请重试。';
      });
      _focusChange();
      return;
    }
    final initialPlan = plan;
    final saved = await showDialog<UploadDirPlan>(
      context: context,
      barrierDismissible: false,
      builder: (_) => UploadDirDialog(
        rawPath: raw,
        initialPlan: initialPlan,
        rootPath: rootPath,
        saveDirectory: (path) => widget.store.saveUploadDir(
          path,
          platform: platform,
          writeProbe: widget.uploadWriteProbe,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _dirBusy = false);
    _focusChange();
    if (saved == null || !saved.isValid) return;
    await _loadDirectory();
    if (!mounted) return;
    widget.onLibraryChanged?.call();
    if (saved.kind == UploadDirKind.newRoot && saved.rootId != null) {
      setState(() {
        _notice = '已保存上传目录；正在后台扫描新目录中的音频。';
      });
      unawaited(_scanNewRoot(saved.rootId!));
    } else {
      setState(() {
        _notice = '已保存上传目录。';
        _rescanError = null;
        _rescanResult = null;
      });
    }
  }

  Future<void> _scanNewRoot(String rootId) async {
    final serial = ++_rescanSerial;
    final rescanner = widget.rescanRoot;
    if (rescanner == null) {
      setState(() {
        _rescanRunning = false;
        _rescanResult = null;
        _rescanError = '未配置音频扫描，新目录中的音频请稍后在“音乐库”中手动扫描。';
      });
      return;
    }
    setState(() {
      _rescanRunning = true;
      _rescanResult = null;
      _rescanError = null;
    });
    try {
      final summary = await rescanner(rootId);
      if (!mounted || serial != _rescanSerial) return;
      setState(() {
        _rescanRunning = false;
        _rescanResult = summary;
        _rescanError = summary.errors > 0
            ? '新目录扫描完成，但有 ${summary.errors} 个文件无法读取，可在“音乐库”中重试扫描。'
            : null;
      });
    } catch (_) {
      if (!mounted || serial != _rescanSerial) return;
      setState(() {
        _rescanRunning = false;
        _rescanResult = null;
        _rescanError = '新目录后台扫描失败，可在“音乐库”中重试扫描。';
      });
    }
  }

  Future<void> _openFolder() async {
    final path = _path;
    if (path == null || !_dirExists || _dirBusy) return;
    setState(() {
      _dirBusy = true;
      _dirError = null;
    });
    try {
      await (widget.openFolder ?? openUploadFolderInExplorer)(path);
    } catch (_) {
      if (mounted) {
        setState(() {
          _dirError = '无法打开文件夹，请确认目录存在且资源管理器可用。';
        });
      }
    } finally {
      if (mounted) setState(() => _dirBusy = false);
    }
  }

  Future<void> _openTasks() async {
    final service = widget.uploadService;
    if (service == null) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => UploadTasksDialog(
        store: widget.store,
        service: service,
        recovery: widget.uploadRecovery,
        openFolder: widget.openFolder,
        folderExists: widget.folderExists,
        clock: widget.clock,
        onTasksChanged: () {
          if (mounted) unawaited(_refreshTaskCount());
        },
        onLibraryChanged: widget.onLibraryChanged,
      ),
    );
    if (mounted) unawaited(_refreshTaskCount());
  }

  Widget _unavailableCard() {
    return Container(
      key: const Key('upload-unavailable'),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFD7E2DC)),
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.all(16),
      child: const Row(
        children: <Widget>[
          Icon(Icons.info_outline, size: 20),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              '上传功能未启用：未配置上传平台与上传服务。',
              key: Key('upload-unavailable-text'),
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: Color(0xFF71807A),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _recoveryWidgets(ThemeData theme) {
    final recovery = widget.uploadRecovery;
    if (recovery == null) return const <Widget>[];
    if (recovery.running) {
      return <Widget>[
        const Padding(
          padding: EdgeInsets.only(bottom: 4),
          child: Row(
            key: Key('upload-recovery-running'),
            children: <Widget>[
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  '正在恢复上传任务…',
                  style: TextStyle(fontSize: 12, color: Color(0xFF71807A)),
                ),
              ),
            ],
          ),
        ),
      ];
    }
    final error = recovery.error;
    if (error != null) {
      return <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(
              Icons.warning_amber_rounded,
              size: 18,
              color: theme.colorScheme.error,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '上传任务恢复失败：$error',
                key: const Key('upload-recovery-error'),
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('upload-recovery-retry'),
            onPressed: () => unawaited(_retryRecovery()),
            child: const Text('重试'),
          ),
        ),
      ];
    }
    return const <Widget>[];
  }

  Widget _directoryBody(ThemeData theme) {
    if (widget.platform == null) {
      return const Text(
        '上传目录设置不可用（未启用上传平台）。',
        key: Key('upload-dir-unavailable'),
        style: TextStyle(fontSize: 12, color: Color(0xFF71807A)),
      );
    }
    if (!_dirLoaded) {
      return const Row(
        key: Key('upload-dir-loading'),
        children: <Widget>[
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              '正在读取上传目录…',
              style: TextStyle(fontSize: 12, color: Color(0xFF71807A)),
            ),
          ),
        ],
      );
    }
    if (_loadError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            _loadError!,
            key: const Key('upload-dir-resolve-error'),
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: theme.colorScheme.error,
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('upload-dir-retry'),
              onPressed: _dirBusy ? null : () => unawaited(_loadDirectory()),
              child: const Text('重试'),
            ),
          ),
        ],
      );
    }
    final path = _path;
    if (path == null) {
      return Text(
        _explicit
            ? '已保存的上传目录不可用：对应的媒体库文件夹不存在或无法读取，请重新选择目录。'
            : '无法确定上传目录：尚未设置媒体库文件夹，且无法读取系统音乐文件夹。',
        key: const Key('upload-dir-resolve-error'),
        style: TextStyle(
          fontSize: 12,
          height: 1.4,
          color: theme.colorScheme.error,
        ),
      );
    }
    String? hint;
    String? hintKey;
    if (_explicit) {
      if (!_dirExists) {
        hint = '目录不存在，上传会失败；请重新选择目录。';
        hintKey = 'upload-dir-missing-hint';
      }
    } else if (!_dirExists) {
      hint = '未创建（首次上传时自动创建）';
      hintKey = 'upload-dir-default-hint';
    } else {
      hint = '默认目录（首次上传时使用）';
      hintKey = 'upload-dir-default-hint';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          _explicit ? '当前上传目录' : '默认上传目录',
          style: const TextStyle(fontSize: 12, color: Color(0xFF71807A)),
        ),
        const SizedBox(height: 2),
        SelectableText(
          path,
          key: const Key('upload-dir-path'),
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        if (hint != null) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            hint,
            key: Key(hintKey!),
            style: const TextStyle(
              fontSize: 12,
              height: 1.4,
              color: Color(0xFF71807A),
            ),
          ),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            OutlinedButton(
              key: const Key('upload-dir-change'),
              focusNode: _changeFocus,
              onPressed: _dirBusy ? null : () => unawaited(_pickAndChange()),
              child: const Text('更改…'),
            ),
            OutlinedButton(
              key: const Key('upload-dir-open'),
              onPressed: (_dirBusy || !_dirExists)
                  ? null
                  : () => unawaited(_openFolder()),
              child: const Text('打开文件夹'),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '媒体库',
          key: const Key('media-library-title'),
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 10),
        if (!_enabled)
          _unavailableCard()
        else
          Container(
            key: const Key('upload-section'),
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
                    const Icon(Icons.library_music_outlined, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '上传音乐保存目录',
                        key: const Key('upload-dir-label'),
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  '手机上传的歌曲会保存到这里，并自动加入音乐库。',
                  key: Key('upload-dir-description'),
                  style: TextStyle(fontSize: 12, color: Color(0xFF71807A)),
                ),
                const SizedBox(height: 10),
                _directoryBody(theme),
                if (_dirError != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    _dirError!,
                    key: const Key('upload-dir-error'),
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
                if (_notice != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    _notice!,
                    key: const Key('upload-dir-notice'),
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: Color(0xFF2F6B5F),
                    ),
                  ),
                ],
                if (_rescanRunning) ...<Widget>[
                  const SizedBox(height: 8),
                  const Row(
                    key: Key('upload-rescan-progress'),
                    children: <Widget>[
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '正在后台扫描新目录中的音频…',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF71807A),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (_rescanError != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    _rescanError!,
                    key: const Key('upload-rescan-error'),
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: theme.colorScheme.error,
                    ),
                  ),
                ] else if (!_rescanRunning &&
                    _rescanResult != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    '新目录扫描完成：新增 ${_rescanResult!.added} 首，'
                    '更新 ${_rescanResult!.updated} 首，缺失 ${_rescanResult!.missing} 首。',
                    key: const Key('upload-rescan-result'),
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: Color(0xFF4B5A55),
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                const Divider(height: 1),
                const SizedBox(height: 4),
                ..._recoveryWidgets(theme),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text('上传任务', style: theme.textTheme.titleSmall),
                    ),
                    OutlinedButton(
                      key: const Key('upload-tasks-open'),
                      onPressed: (_tasksAvailable && !_dirBusy)
                          ? () => unawaited(_openTasks())
                          : null,
                      child: Text(
                        _taskCount == null ? '查看上传任务' : '查看上传任务 ($_taskCount)',
                      ),
                    ),
                  ],
                ),
                if (!_tasksAvailable)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      '上传任务列表不可用（未启用上传服务）。',
                      key: Key('upload-tasks-unavailable'),
                      style: TextStyle(fontSize: 12, color: Color(0xFF71807A)),
                    ),
                  ),
                if (_tasksAvailable && _taskCountFailed)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      '上传任务数量读取失败，仍可打开列表查看。',
                      style: TextStyle(fontSize: 12, color: Color(0xFF71807A)),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
