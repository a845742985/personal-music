import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/upload/upload_ui_helpers.dart';

/// One row of the upload task list (design §7).
///
/// Shows the sanitized file name, Chinese state, target directory (or a
/// missing-root notice), progress for receiving/merging, mapped error text,
/// terminal time and the single state action with stable keys for tests.
class UploadTaskListRow extends StatelessWidget {
  const UploadTaskListRow({
    super.key,
    required this.task,
    required this.targetDirectory,
    required this.targetFolderExists,
    this.actionsEnabled = true,
    this.showBusyIndicator = false,
    this.onAction,
  });

  final UploadTask task;

  /// `root.path + destinationRelDir`, or null when the destination root is
  /// missing (shows "目标目录不可用（媒体库文件夹不存在）").
  final String? targetDirectory;

  /// Whether [targetDirectory] exists now (completed/duplicate open action).
  final bool targetFolderExists;

  /// False while any task action is in flight (all row actions disabled).
  final bool actionsEnabled;

  /// Shows a small progress indicator for this row's in-flight action.
  final bool showBusyIndicator;

  /// Invoked for the row's single action (取消上传/重新入库/清理/打开文件夹).
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final errorColor = theme.colorScheme.error;
    final isOpenState =
        task.state == UploadTaskState.completed ||
        task.state == UploadTaskState.duplicate;
    final actionEnabled =
        actionsEnabled &&
        onAction != null &&
        (!isOpenState || (targetDirectory != null && targetFolderExists));
    final errorCode = task.errorCode;
    final completedAt = task.completedAt;
    final targetMissing = targetDirectory == null;
    return Container(
      key: ValueKey<String>('upload-task-row-${task.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFD7E2DC)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Text(
                  task.fileName,
                  key: ValueKey<String>('upload-task-name-${task.id}'),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                uploadTaskStateLabel(task.state),
                key: ValueKey<String>('upload-task-state-${task.id}'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _stateColor(task.state, theme),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            targetMissing ? '目标目录不可用（媒体库文件夹不存在）' : '目标目录：$targetDirectory',
            key: ValueKey<String>('upload-task-target-${task.id}'),
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: targetMissing ? errorColor : const Color(0xFF4B5A55),
            ),
          ),
          if (task.state == UploadTaskState.receiving ||
              task.state == UploadTaskState.merging) ...<Widget>[
            const SizedBox(height: 2),
            Text(
              '进度：${uploadTaskProgressLabel(task)}',
              key: ValueKey<String>('upload-task-progress-${task.id}'),
              style: const TextStyle(fontSize: 12, color: Color(0xFF4B5A55)),
            ),
          ],
          if (errorCode != null) ...<Widget>[
            const SizedBox(height: 2),
            Text(
              '错误：${uploadTaskErrorLabel(errorCode)}（$errorCode）',
              key: ValueKey<String>('upload-task-error-${task.id}'),
              style: TextStyle(fontSize: 12, height: 1.4, color: errorColor),
            ),
          ],
          if (task.isTerminal && completedAt != null) ...<Widget>[
            const SizedBox(height: 2),
            Text(
              '结束时间：${formatUploadDateTime(completedAt)}',
              key: ValueKey<String>('upload-task-time-${task.id}'),
              style: const TextStyle(fontSize: 12, color: Color(0xFF4B5A55)),
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              if (showBusyIndicator)
                const SizedBox(
                  key: Key('upload-task-busy'),
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              const Spacer(),
              OutlinedButton(
                key: ValueKey<String>('upload-task-action-${task.id}'),
                onPressed: actionEnabled ? onAction : null,
                child: Text(uploadTaskActionLabel(task.state)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Color _stateColor(UploadTaskState state, ThemeData theme) => switch (state) {
    UploadTaskState.failed => theme.colorScheme.error,
    UploadTaskState.aborted ||
    UploadTaskState.expired => const Color(0xFF71807A),
    _ => const Color(0xFF2F6B5F),
  };
}
