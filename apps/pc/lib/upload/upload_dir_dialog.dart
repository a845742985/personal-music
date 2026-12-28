import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/upload/upload_ui_helpers.dart';

/// Saves the chosen directory through `LibraryStore.saveUploadDir` (which
/// re-validates inside the store write queue). Injectable for tests.
typedef UploadDirSaver = Future<UploadDirPlan> Function(String rawPath);

/// Confirmation / rejection dialog for changing the upload directory.
///
/// * Invalid [initialPlan] (validation error): shows the mapped Chinese error
///   inline, offers only close, and never calls [saveDirectory].
/// * Valid plan: shows the canonical path, reuse/new-root status, warnings and
///   the fixed notice before anything is written; confirming calls
///   [saveDirectory] and pops the saved plan. Save failures stay in the dialog
///   as inline text (nothing changes). Cancel/Esc/close pop `null`.
class UploadDirDialog extends StatefulWidget {
  const UploadDirDialog({
    super.key,
    required this.rawPath,
    required this.initialPlan,
    required this.saveDirectory,
    this.rootPath,
  });

  /// The directory path returned by the picker (re-validated on save).
  final String rawPath;

  /// Result of `LibraryStore.validateUploadDir` for [rawPath].
  final UploadDirPlan initialPlan;

  /// Persists the plan; called only after explicit confirmation.
  final UploadDirSaver saveDirectory;

  /// Existing root path for `insideRoot` plans (display only).
  final String? rootPath;

  @override
  State<UploadDirDialog> createState() => _UploadDirDialogState();
}

class _UploadDirDialogState extends State<UploadDirDialog> {
  final FocusNode _dialogFocus = FocusNode(debugLabel: 'upload-dir-dialog');
  bool _saving = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _dialogFocus.context != null) _dialogFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _dialogFocus.dispose();
    super.dispose();
  }

  void _close() {
    if (_saving) return;
    Navigator.of(context).pop();
  }

  Future<void> _confirm() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final saved = await widget.saveDirectory(widget.rawPath);
      if (!mounted) return;
      final error = saved.error;
      if (error != null) {
        setState(() {
          _saving = false;
          _saveError = uploadDirErrorLabel(error);
        });
        return;
      }
      Navigator.of(context).pop(saved);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = describeUploadSaveError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plan = widget.initialPlan;
    final error = plan.error;
    final errorColor = theme.colorScheme.error;
    const warningColor = Color(0xFF9A5B00);
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _close,
      },
      child: Focus(
        focusNode: _dialogFocus,
        child: Dialog(
          key: const Key('upload-dir-dialog'),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620, maxHeight: 640),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        error != null
                            ? Icons.folder_off_outlined
                            : Icons.drive_folder_upload_outlined,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          error != null ? '无法使用此目录' : '确认上传目录',
                          key: const Key('upload-dir-dialog-title'),
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        key: const Key('upload-dir-dialog-close'),
                        tooltip: '关闭',
                        onPressed: _saving ? null : _close,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (error != null) ...<Widget>[
                    const Text(
                      '所选目录',
                      style: TextStyle(fontSize: 12, color: Color(0xFF71807A)),
                    ),
                    const SizedBox(height: 2),
                    SelectableText(
                      widget.rawPath.isEmpty ? '（未选择路径）' : widget.rawPath,
                      key: const Key('upload-dir-dialog-raw-path'),
                      style: const TextStyle(fontSize: 13, height: 1.4),
                    ),
                    const SizedBox(height: 10),
                    _InlineMessage(
                      messageKey: const Key('upload-dir-dialog-error'),
                      text: uploadDirErrorLabel(error),
                      color: errorColor,
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      '未修改上传目录。',
                      key: Key('upload-dir-dialog-unchanged'),
                      style: TextStyle(fontSize: 12, color: Color(0xFF71807A)),
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        key: const Key('upload-dir-dialog-dismiss'),
                        onPressed: _close,
                        child: const Text('关闭'),
                      ),
                    ),
                  ] else ...<Widget>[
                    const Text(
                      '完整路径',
                      style: TextStyle(fontSize: 12, color: Color(0xFF71807A)),
                    ),
                    const SizedBox(height: 2),
                    SelectableText(
                      plan.canonicalPath,
                      key: const Key('upload-dir-dialog-path'),
                      style: const TextStyle(fontSize: 13, height: 1.4),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      uploadDirKindLabel(plan.kind),
                      key: const Key('upload-dir-dialog-kind'),
                      style: theme.textTheme.titleSmall,
                    ),
                    if (plan.kind == UploadDirKind.insideRoot &&
                        widget.rootPath != null) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        '所属媒体库文件夹：${widget.rootPath}',
                        key: const Key('upload-dir-dialog-root'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF71807A),
                        ),
                      ),
                    ],
                    if (plan.warnings.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 10),
                      Column(
                        key: const Key('upload-dir-dialog-warnings'),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          for (final warning in UploadDirWarning.values)
                            if (plan.warnings.contains(warning))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    const Padding(
                                      padding: EdgeInsets.only(top: 1),
                                      child: Icon(
                                        Icons.warning_amber_rounded,
                                        size: 16,
                                        color: warningColor,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        uploadDirWarningLabel(warning),
                                        key: Key(
                                          'upload-dir-warning-${warning.name}',
                                        ),
                                        style: const TextStyle(
                                          fontSize: 12,
                                          height: 1.4,
                                          color: warningColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    Container(
                      key: const Key('upload-dir-dialog-notice'),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3F7F5),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFD7E2DC)),
                      ),
                      child: const Text(
                        uploadDirConfirmNotice,
                        style: TextStyle(fontSize: 12, height: 1.45),
                      ),
                    ),
                    if (_saveError != null) ...<Widget>[
                      const SizedBox(height: 10),
                      _InlineMessage(
                        messageKey: const Key('upload-dir-dialog-error'),
                        text: '保存失败：$_saveError',
                        color: errorColor,
                      ),
                    ],
                    if (_saving) ...<Widget>[
                      const SizedBox(height: 10),
                      const Row(
                        key: Key('upload-dir-dialog-saving'),
                        children: <Widget>[
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 8),
                          Text(
                            '正在保存…',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF71807A),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        TextButton(
                          key: const Key('upload-dir-dialog-cancel'),
                          onPressed: _saving ? null : _close,
                          child: const Text('取消'),
                        ),
                        FilledButton(
                          key: const Key('upload-dir-dialog-confirm'),
                          onPressed: _saving
                              ? null
                              : () => unawaited(_confirm()),
                          child: Text(_saving ? '正在保存…' : '确认更改'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InlineMessage extends StatelessWidget {
  const _InlineMessage({
    required this.messageKey,
    required this.text,
    required this.color,
  });

  final Key messageKey;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        text,
        key: messageKey,
        style: TextStyle(fontSize: 13, height: 1.4, color: color),
      ),
    );
  }
}
