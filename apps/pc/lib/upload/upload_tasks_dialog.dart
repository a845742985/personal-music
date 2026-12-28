import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/upload/upload_recovery_controller.dart';
import 'package:personal_music_pc/upload/upload_task_list_row.dart';
import 'package:personal_music_pc/upload/upload_ui_helpers.dart';

/// Upload task list (design §7): status, progress, target directory, error
/// code and terminal time with the only safe actions per state.
///
/// Opening/refreshing awaits startup recovery ([recovery]) when present, then
/// runs `UploadService.cleanup()` (expires/purges due rows, best-effort file
/// cleanup) and reads `store.listUploadTasks(limit: 100)` plus `listRoots()`.
/// No action ever retries sending bytes: PC has no source file.
class UploadTasksDialog extends StatefulWidget {
  const UploadTasksDialog({
    super.key,
    required this.store,
    required this.service,
    this.recovery,
    this.openFolder,
    this.folderExists,
    this.clock,
    this.onTasksChanged,
    this.onLibraryChanged,
  });

  final LibraryStore store;
  final UploadService service;

  /// Startup recovery state; the task list is only loaded after it settles
  /// successfully. A failure is shown with a retry button instead of rows.
  final UploadRecoveryController? recovery;

  final UploadFolderOpener? openFolder;
  final UploadFolderExists? folderExists;
  final DateTime Function()? clock;

  /// Called after rows were reloaded (used to refresh the task count badge).
  final VoidCallback? onTasksChanged;

  /// Called after a successful "重新入库" so the shell can refresh the library.
  final VoidCallback? onLibraryChanged;

  @override
  State<UploadTasksDialog> createState() => _UploadTasksDialogState();
}

class _UploadTasksDialogState extends State<UploadTasksDialog> {
  final FocusNode _dialogFocus = FocusNode(debugLabel: 'upload-tasks-dialog');
  List<UploadTask> _tasks = const <UploadTask>[];
  Map<String, LibraryRoot> _rootsById = const <String, LibraryRoot>{};
  bool _loading = true;
  bool _retryingRecovery = false;
  String? _loadError;
  String? _actionError;
  String? _notice;
  String? _busyTaskId;
  DateTime? _loadedAt;

  UploadFolderExists get _folderExists =>
      widget.folderExists ?? defaultUploadFolderExists;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _dialogFocus.context != null) _dialogFocus.requestFocus();
    });
    unawaited(Future<void>.microtask(_initialize));
  }

  @override
  void dispose() {
    _dialogFocus.dispose();
    super.dispose();
  }

  void _close() {
    if (_busyTaskId != null) return;
    Navigator.of(context).pop();
  }

  Future<void> _initialize() async {
    final recovery = widget.recovery;
    if (recovery != null) {
      if (!recovery.started) unawaited(recovery.start());
      await recovery.settled;
      if (!mounted) return;
      if (recovery.error != null) {
        setState(() => _loading = false);
        return;
      }
    }
    await _loadTasks();
  }

  Future<void> _loadTasks({bool showSpinner = true}) async {
    if (!mounted) return;
    setState(() {
      if (showSpinner) _loading = true;
      _loadError = null;
    });
    final recovery = widget.recovery;
    if (recovery != null) {
      await recovery.settled;
      if (!mounted) return;
      if (recovery.error != null) {
        setState(() => _loading = false);
        return;
      }
    }
    try {
      await widget.service.cleanup();
      final tasks = await widget.store.listUploadTasks(limit: 100);
      final roots = await widget.store.listRoots();
      if (!mounted) return;
      setState(() {
        _tasks = tasks;
        _rootsById = <String, LibraryRoot>{
          for (final root in roots) root.id: root,
        };
        _loadedAt = (widget.clock ?? DateTime.now)();
        _loading = false;
        _loadError = null;
      });
      widget.onTasksChanged?.call();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = describeUploadActionError(error);
      });
    }
  }

  Future<void> _retryLoad() async {
    if (_busyTaskId != null || _loading) return;
    setState(() {
      _actionError = null;
      _notice = null;
    });
    await _loadTasks();
  }

  Future<void> _retryRecovery() async {
    final recovery = widget.recovery;
    if (recovery == null || recovery.running || _retryingRecovery) return;
    setState(() {
      _retryingRecovery = true;
      _actionError = null;
      _notice = null;
    });
    await recovery.retry();
    if (!mounted) return;
    setState(() => _retryingRecovery = false);
    if (recovery.error != null) return;
    widget.onLibraryChanged?.call();
    await _loadTasks();
  }

  Future<void> _refresh() async {
    final recovery = widget.recovery;
    if (recovery != null && recovery.error != null) {
      await _retryRecovery();
      return;
    }
    setState(() {
      _actionError = null;
      _notice = null;
    });
    await _loadTasks();
  }

  /// Reloads rows after an action without replacing them with a spinner and
  /// without clearing the action's own notice/error. Cleanup failures here
  /// are best effort: the action result stays visible and rows are re-read.
  Future<void> _refreshRowsAfterAction() async {
    try {
      await widget.service.cleanup();
    } catch (_) {
      // Best effort; the action's own result is authoritative.
    }
    try {
      final tasks = await widget.store.listUploadTasks(limit: 100);
      final roots = await widget.store.listRoots();
      if (!mounted) return;
      setState(() {
        _tasks = tasks;
        _rootsById = <String, LibraryRoot>{
          for (final root in roots) root.id: root,
        };
        _loadedAt = (widget.clock ?? DateTime.now)();
        _loading = false;
      });
      widget.onTasksChanged?.call();
    } catch (_) {
      // Keep the rows already shown; the next refresh/retry can recover.
    }
  }

  Future<void> _runTaskAction(
    UploadTask task,
    Future<String> Function() action, {
    bool libraryMayChange = false,
  }) async {
    if (_busyTaskId != null) return;
    setState(() {
      _busyTaskId = task.id;
      _actionError = null;
      _notice = null;
    });
    String? message;
    String? failure;
    try {
      message = await action();
    } catch (error) {
      failure = describeUploadActionError(error);
    }
    if (!mounted) return;
    if (message != null) {
      setState(() => _notice = message);
      if (libraryMayChange) widget.onLibraryChanged?.call();
    } else {
      setState(() => _actionError = '操作失败：$failure。');
    }
    await _refreshRowsAfterAction();
    if (!mounted) return;
    setState(() => _busyTaskId = null);
  }

  Future<void> _abort(UploadTask task) {
    return _runTaskAction(task, () async {
      await widget.service.abort(task.id);
      return '已取消上传：${task.fileName}';
    });
  }

  Future<void> _reIngest(UploadTask task) {
    return _runTaskAction(task, () async {
      final result = await widget.service.complete(task.id);
      return result.isDuplicate
          ? '内容已存在，已标记为重复：${task.fileName}'
          : '已重新入库：${task.fileName}';
    }, libraryMayChange: true);
  }

  Future<void> _clean(UploadTask task) {
    return _runTaskAction(task, () async {
      final deleted = await widget.store.deleteUploadTask(task.id);
      return deleted ? '已清理任务：${task.fileName}' : '任务已不存在，已刷新列表';
    });
  }

  Future<void> _openTaskFolder(UploadTask task, String directory) async {
    if (_busyTaskId != null) return;
    setState(() {
      _busyTaskId = task.id;
      _actionError = null;
      _notice = null;
    });
    try {
      await (widget.openFolder ?? openUploadFolderInExplorer)(directory);
    } catch (_) {
      if (mounted) {
        setState(() {
          _actionError = '无法打开文件夹，请确认目标目录存在且资源管理器可用。';
        });
      }
    } finally {
      if (mounted) setState(() => _busyTaskId = null);
    }
  }

  Future<void> _runStateAction(UploadTask task) {
    return switch (task.state) {
      UploadTaskState.receiving => _abort(task),
      UploadTaskState.merging => _reIngest(task),
      UploadTaskState.failed ||
      UploadTaskState.aborted ||
      UploadTaskState.expired => _clean(task),
      UploadTaskState.completed ||
      UploadTaskState.duplicate => Future<void>.value(),
    };
  }

  Widget _banner({
    required Key key,
    required String text,
    required Color color,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        text,
        key: key,
        style: TextStyle(fontSize: 13, height: 1.4, color: color),
      ),
    );
  }

  Widget _buildTaskRow(UploadTask task, ThemeData theme) {
    final root = _rootsById[task.destinationRootId];
    final targetDir = root == null
        ? null
        : joinUploadDirPath(root.path, task.destinationRelDir);
    final isOpenState =
        task.state == UploadTaskState.completed ||
        task.state == UploadTaskState.duplicate;
    return UploadTaskListRow(
      task: task,
      targetDirectory: targetDir,
      targetFolderExists: targetDir != null && _folderExists(targetDir),
      actionsEnabled: _busyTaskId == null,
      showBusyIndicator: _busyTaskId == task.id,
      onAction: () {
        if (isOpenState) {
          if (targetDir != null) unawaited(_openTaskFolder(task, targetDir));
        } else {
          unawaited(_runStateAction(task));
        }
      },
    );
  }

  List<Widget> _buildBody(ThemeData theme) {
    final recovery = widget.recovery;
    final errorColor = theme.colorScheme.error;
    final recoveryPending =
        recovery != null && (recovery.running || _retryingRecovery);
    final recoveryFailed =
        recovery != null && !recoveryPending && recovery.error != null;
    return <Widget>[
      if (_notice != null)
        _banner(
          key: const Key('upload-tasks-notice'),
          text: _notice!,
          color: const Color(0xFF2F6B5F),
        ),
      if (_actionError != null)
        _banner(
          key: const Key('upload-tasks-action-error'),
          text: _actionError!,
          color: errorColor,
        ),
      if (recoveryPending)
        const Row(
          key: Key('upload-tasks-recovery-running'),
          children: <Widget>[
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 8),
            Expanded(child: Text('正在恢复上传任务…')),
          ],
        )
      else if (recoveryFailed) ...<Widget>[
        _banner(
          key: const Key('upload-tasks-recovery-error'),
          text: '上传任务恢复失败：${recovery.error}',
          color: errorColor,
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            key: const Key('upload-tasks-recovery-retry'),
            onPressed: _retryingRecovery
                ? null
                : () => unawaited(_retryRecovery()),
            child: const Text('重试恢复'),
          ),
        ),
      ] else if (_loading)
        const Row(
          key: Key('upload-tasks-loading'),
          children: <Widget>[
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 8),
            Expanded(child: Text('正在读取上传任务…')),
          ],
        )
      else ...<Widget>[
        if (_loadError != null) ...<Widget>[
          _banner(
            key: const Key('upload-tasks-error'),
            text: '读取上传任务失败：$_loadError',
            color: errorColor,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              key: const Key('upload-tasks-retry'),
              onPressed: _busyTaskId != null
                  ? null
                  : () => unawaited(_retryLoad()),
              child: const Text('重试'),
            ),
          ),
        ],
        if (_loadError == null && _tasks.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Center(
              child: Text(
                '暂无上传任务',
                key: Key('upload-tasks-empty'),
                style: TextStyle(fontSize: 13, color: Color(0xFF71807A)),
              ),
            ),
          ),
        for (final task in _tasks) _buildTaskRow(task, theme),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recovery = widget.recovery;
    final busy = _busyTaskId != null;
    final showUpdatedAt =
        _loadedAt != null &&
        !_loading &&
        _loadError == null &&
        !(recovery != null && recovery.error != null);
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _close,
      },
      child: Focus(
        focusNode: _dialogFocus,
        child: Dialog(
          key: const Key('upload-tasks-dialog'),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760, maxHeight: 660),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.cloud_upload_outlined, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '上传任务',
                          key: const Key('upload-tasks-title'),
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      if (showUpdatedAt)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(
                            '更新于 ${formatUploadClockTime(_loadedAt!)}',
                            key: const Key('upload-tasks-updated-at'),
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF71807A),
                            ),
                          ),
                        ),
                      IconButton(
                        key: const Key('upload-tasks-refresh'),
                        tooltip: '刷新',
                        onPressed: (busy || _loading || _retryingRecovery)
                            ? null
                            : () => unawaited(_refresh()),
                        icon: const Icon(Icons.refresh),
                      ),
                      IconButton(
                        key: const Key('upload-tasks-close'),
                        tooltip: '关闭',
                        onPressed: busy ? null : _close,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _buildBody(theme),
                    ),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      TextButton(
                        key: const Key('upload-tasks-done'),
                        onPressed: busy ? null : _close,
                        child: const Text('关闭'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
