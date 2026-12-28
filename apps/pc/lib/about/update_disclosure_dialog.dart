import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

/// Shows the one-time automatic update-check disclosure.
///
/// Returns `true` only when the user confirms with the (default checked)
/// "启动后自动检查更新" checkbox. Closing, pressing Esc, or choosing "仅手动检查"
/// returns `false`. The dialog never requests network access by itself.
Future<bool> showUpdateDisclosureDialog(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const UpdateDisclosureDialog(),
  );
  // Any unexpected dismissal is treated as "manual only" (fail closed).
  return result ?? false;
}

/// One-time explanation shown before the first automatic update request.
class UpdateDisclosureDialog extends StatefulWidget {
  const UpdateDisclosureDialog({super.key});

  @override
  State<UpdateDisclosureDialog> createState() => _UpdateDisclosureDialogState();
}

class _UpdateDisclosureDialogState extends State<UpdateDisclosureDialog> {
  final FocusNode _dialogFocus = FocusNode(debugLabel: 'update-disclosure');
  bool _autoCheckEnabled = true;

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

  void _close(bool autoCheckEnabled) {
    Navigator.of(context).pop(autoCheckEnabled);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () => _close(false),
      },
      child: Focus(
        focusNode: _dialogFocus,
        child: Dialog(
          key: const Key('update-disclosure-dialog'),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.privacy_tip_outlined, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '更新检查说明',
                          key: const Key('update-disclosure-title'),
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        key: const Key('update-disclosure-close'),
                        tooltip: '关闭（仅手动检查）',
                        onPressed: () => _close(false),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'personal-music 会通过 HTTPS 访问 GitHub Releases API'
                    '（api.github.com），检查是否发布了新版本。',
                    key: Key('update-disclosure-body-api'),
                    style: TextStyle(fontSize: 13, height: 1.55),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '自动检查在启动稳定运行约 15 秒后最多执行一次，两次自动检查'
                    '之间至少间隔 24 小时，同一进程最多一次。手动检查不受 24 小时'
                    '限制，但有约 30 秒冷却，且同一时间只允许一个请求。',
                    key: Key('update-disclosure-body-timing'),
                    style: TextStyle(fontSize: 13, height: 1.55),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '请求只发送应用名、版本、平台（User-Agent）以及普通 HTTPS'
                    '请求都会携带的 IP 等网络层信息；不会发送曲库、账号、设备 ID、'
                    'Token 或 Cookie。',
                    key: Key('update-disclosure-body-privacy'),
                    style: TextStyle(fontSize: 13, height: 1.55),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '发现新版本时只提示版本并提供一个可关闭、不抢焦点的提醒；'
                    '下载需你点击后打开固定的 GitHub Releases 页面，应用不会自动'
                    '下载或安装。发布说明按纯文本显示，不执行远程 HTML 或脚本。',
                    key: Key('update-disclosure-body-behavior'),
                    style: TextStyle(fontSize: 13, height: 1.55),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '你可以随时在“设置 → 关于”关闭自动检查；关闭后不会自动发起'
                    '请求，仍可手动检查。',
                    style: TextStyle(fontSize: 13, height: 1.55),
                  ),
                  const SizedBox(height: 10),
                  MergeSemantics(
                    child: Row(
                      children: <Widget>[
                        Checkbox(
                          key: const Key('update-disclosure-checkbox'),
                          value: _autoCheckEnabled,
                          onChanged: (value) {
                            setState(() => _autoCheckEnabled = value ?? false);
                          },
                        ),
                        const Expanded(child: Text('启动后自动检查更新（默认开启，可取消勾选）')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      TextButton(
                        key: const Key('update-disclosure-manual-only'),
                        onPressed: () => _close(false),
                        child: const Text('仅手动检查'),
                      ),
                      FilledButton(
                        key: const Key('update-disclosure-confirm'),
                        onPressed: () => _close(_autoCheckEnabled),
                        child: Text(
                          _autoCheckEnabled ? '确认并开启自动检查' : '确认（仅手动检查）',
                        ),
                      ),
                    ],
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
