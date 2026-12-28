import 'dart:async';
import 'dart:ui' show FontFeature, SemanticsRole;

import 'package:flutter/services.dart'
    show
        FilteringTextInputFormatter,
        LengthLimitingTextInputFormatter,
        TextInputFormatter;
import 'package:material_ui/material_ui.dart';
import 'package:personal_music_pc/remote/remote_access_host.dart';
import 'package:personal_music_pc/remote/remote_access_prefs.dart';

const Color _cardBorder = Color(0xFFD7E2DC);
const Color _mutedText = Color(0xFF71807A);
const Color _okText = Color(0xFF2F6B5F);
const Color _warningText = Color(0xFF8A5A00);
const TextStyle _mono = TextStyle(
  fontFamily: 'Consolas',
  fontFamilyFallback: <String>['Courier New', 'monospace'],
  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
);

/// Settings → 远程访问 section (design §8).
///
/// Self-contained view over a [RemoteAccessHost]: status, enable/stop/retry,
/// loopback/LAN addresses, PIN with validity/used/lock state, rotate PIN,
/// paired-session list with per-device/all revoke, LAN switch and port form
/// (editable only while not running), firewall/security notes.
///
/// Background host notifications rebuild the view but never request focus, so
/// a 1-second countdown refresh cannot steal focus from the settings page or
/// overwrite a port being typed. The section never disposes [host].
class RemoteAccessSection extends StatefulWidget {
  const RemoteAccessSection({super.key, required this.host, this.clock});

  /// Host owned by the shell/caller; the section only listens to it.
  final RemoteAccessHost host;

  /// Injectable clock for PIN countdown/state tests; defaults to [DateTime.now].
  final DateTime Function()? clock;

  @override
  State<RemoteAccessSection> createState() => _RemoteAccessSectionState();
}

class _RemoteAccessSectionState extends State<RemoteAccessSection> {
  late final TextEditingController _portController;
  final FocusNode _toggleFocus = FocusNode(debugLabel: 'remote-access-toggle');
  final FocusNode _stopFocus = FocusNode(debugLabel: 'remote-access-stop');
  final FocusNode _rotateFocus = FocusNode(debugLabel: 'remote-access-rotate');
  final FocusNode _revokeAllFocus = FocusNode(
    debugLabel: 'remote-access-revoke-all',
  );
  final FocusNode _saveFocus = FocusNode(debugLabel: 'remote-access-save');
  final Map<String, FocusNode> _sessionFocus = <String, FocusNode>{};

  int _observedPort = defaultRemoteAccessPort;
  bool _observedAllowLan = false;
  bool _lanValue = false;
  final Set<String> _pending = <String>{};
  String? _actionError;
  String? _settingsError;
  String? _settingsNotice;

  DateTime _now() => widget.clock?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    final host = widget.host;
    final view = host.view;
    _portController = TextEditingController(text: view.port.toString());
    _observedPort = view.port;
    _observedAllowLan = view.allowLan;
    _lanValue = view.allowLan;
    host.addListener(_onHostChanged);
  }

  @override
  void didUpdateWidget(covariant RemoteAccessSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.host != widget.host) {
      oldWidget.host.removeListener(_onHostChanged);
      widget.host.addListener(_onHostChanged);
      final view = widget.host.view;
      _observedPort = view.port;
      _observedAllowLan = view.allowLan;
      _portController.text = view.port.toString();
      _lanValue = view.allowLan;
      _actionError = null;
      _settingsError = null;
      _settingsNotice = null;
      _pending.clear();
    }
  }

  @override
  void dispose() {
    widget.host.removeListener(_onHostChanged);
    _portController.dispose();
    _toggleFocus.dispose();
    _stopFocus.dispose();
    _rotateFocus.dispose();
    _revokeAllFocus.dispose();
    _saveFocus.dispose();
    for (final node in _sessionFocus.values) {
      node.dispose();
    }
    _sessionFocus.clear();
    super.dispose();
  }

  /// Keeps the editable port/LAN controls in sync with host-owned settings.
  /// Only updates the text when the host's own port value changed, so a
  /// background notify (PIN countdown, session change) never clobbers typing.
  void _onHostChanged() {
    if (!mounted) return;
    final view = widget.host.view;
    final portChanged = view.port != _observedPort;
    final lanChanged = view.allowLan != _observedAllowLan;
    if (!portChanged && !lanChanged) return;
    setState(() {
      if (portChanged) {
        _observedPort = view.port;
        _portController.text = view.port.toString();
      }
      if (lanChanged) {
        _observedAllowLan = view.allowLan;
        _lanValue = view.allowLan;
      }
    });
  }

  /// Restores focus to [preferred] (or the toggle) after a user-initiated
  /// action finishes, unless the user moved focus elsewhere meanwhile or the
  /// widget switched to another host. A focused button that becomes disabled
  /// during the action may be moved by Flutter to a neighbouring control;
  /// [watch] records that automatic fallback so it can be restored, while a
  /// subsequent user-initiated focus change is respected.
  void _restoreFocus(
    FocusNode preferred,
    _FocusReturn watch, {
    RemoteAccessHost? host,
  }) {
    if (!watch.hadFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (host != null && !identical(widget.host, host)) return;
      if (!watch.allowsRestore) return;
      var target = preferred;
      if (target.context == null || !target.canRequestFocus) {
        target = _toggleFocus;
      }
      if (target.context != null && target.canRequestFocus) {
        target.requestFocus();
      }
    });
  }

  FocusNode _sessionNode(String id) {
    return _sessionFocus.putIfAbsent(
      id,
      () => FocusNode(debugLabel: 'remote-access-disconnect-$id'),
    );
  }

  Future<bool> _runAction({
    required String key,
    required RemoteAccessHost host,
    required Future<void> Function() action,
    required String failureMessage,
  }) async {
    if (_pending.contains(key)) return false;
    setState(() {
      _pending.add(key);
      _actionError = null;
    });
    var ok = true;
    try {
      await action();
    } catch (_) {
      ok = false;
      if (mounted && identical(widget.host, host)) {
        setState(() => _actionError = failureMessage);
      }
    } finally {
      if (mounted && identical(widget.host, host)) {
        setState(() => _pending.remove(key));
      }
    }
    return ok;
  }

  Future<void> _setEnabled(bool enabled) async {
    if (_pending.contains('toggle') || _pending.contains('save')) return;
    final host = widget.host;
    final stopHadFocus = _stopFocus.hasPrimaryFocus;
    final watch = _FocusReturn(
      stopHadFocus ? _stopFocus : _toggleFocus,
      stopHadFocus || _toggleFocus.hasPrimaryFocus,
    )..start();
    try {
      await _runAction(
        key: 'toggle',
        host: host,
        action: () => host.setEnabled(enabled),
        failureMessage: enabled ? '启用远程访问失败，请重试。' : '停止远程访问失败，请重试。',
      );
    } finally {
      watch.stop();
    }
    if (!mounted || !identical(widget.host, host)) return;
    _restoreFocus(_toggleFocus, watch, host: host);
  }

  Future<void> _rotatePin() async {
    final host = widget.host;
    if (_pending.contains('rotate') ||
        _pending.contains('save') ||
        !host.view.isRunning) {
      return;
    }
    final watch = _FocusReturn(_rotateFocus, _rotateFocus.hasPrimaryFocus)
      ..start();
    try {
      await _runAction(
        key: 'rotate',
        host: host,
        action: host.rotatePin,
        failureMessage: '重新生成 PIN 失败，请重试。',
      );
    } finally {
      watch.stop();
    }
    if (!mounted || !identical(widget.host, host)) return;
    _restoreFocus(_rotateFocus, watch, host: host);
  }

  Future<void> _revokeSession(String id) async {
    if (_pending.contains('save')) return;
    final host = widget.host;
    final node = _sessionNode(id);
    final index = host.view.sessions.indexWhere((session) => session.id == id);
    final watch = _FocusReturn(node, node.hasPrimaryFocus)..start();
    try {
      await _runAction(
        key: 'session-$id',
        host: host,
        action: () => host.revokeSession(id),
        failureMessage: '断开设备失败，请重试。',
      );
    } finally {
      watch.stop();
    }
    if (!mounted || !identical(widget.host, host) || !watch.hadFocus) return;
    final remaining = host.view.sessions;
    if (remaining.any((session) => session.id == id)) {
      // The revoke failed; return focus to the same row's button.
      _restoreFocus(node, watch, host: host);
    } else if (remaining.isNotEmpty) {
      // The row disappeared: fall back to the next/previous remaining row.
      final nextIndex = index < 0 ? 0 : index.clamp(0, remaining.length - 1);
      _restoreFocus(_sessionNode(remaining[nextIndex].id), watch, host: host);
    } else {
      // No paired devices remain: fall back to the primary action button.
      _restoreFocus(_toggleFocus, watch, host: host);
    }
  }

  Future<void> _revokeAllSessions() async {
    if (_pending.contains('revoke-all') || _pending.contains('save')) return;
    final host = widget.host;
    final watch = _FocusReturn(_revokeAllFocus, _revokeAllFocus.hasPrimaryFocus)
      ..start();
    try {
      await _runAction(
        key: 'revoke-all',
        host: host,
        action: host.revokeAllSessions,
        failureMessage: '断开全部设备失败，请重试。',
      );
    } finally {
      watch.stop();
    }
    if (!mounted || !identical(widget.host, host)) return;
    _restoreFocus(_revokeAllFocus, watch, host: host);
  }

  Future<void> _saveSettings() async {
    final host = widget.host;
    final view = host.view;
    if (!view.canEditSettings ||
        _pending.contains('save') ||
        _pending.contains('toggle')) {
      return;
    }
    final port = int.tryParse(_portController.text.trim());
    if (port == null || !isValidRemoteAccessPort(port)) {
      setState(() {
        _settingsError = '端口必须是 1–65535 之间的整数。';
        _settingsNotice = null;
      });
      return;
    }
    final watch = _FocusReturn(_saveFocus, _saveFocus.hasPrimaryFocus)..start();
    final allowLan = _lanValue;
    setState(() {
      _pending.add('save');
      _settingsError = null;
      _settingsNotice = null;
      _actionError = null;
    });
    var ok = true;
    try {
      await host.saveConnectionSettings(port: port, allowLan: allowLan);
    } catch (_) {
      ok = false;
    } finally {
      watch.stop();
    }
    if (!mounted || !identical(widget.host, host)) return;
    setState(() {
      _pending.remove('save');
      if (ok) {
        _settingsNotice = '已保存，下次启用时生效。';
        // Treat accepted values as the new host baseline so a later host view
        // change (even one that reverts allowLan) still syncs the controls.
        _observedPort = port;
        _observedAllowLan = allowLan;
      } else {
        _settingsError = '保存连接设置失败，请重试。';
      }
    });
    _restoreFocus(_saveFocus, watch, host: host);
  }

  void _onPortChanged(String _) {
    if (_settingsError == null && _settingsNotice == null) return;
    setState(() {
      _settingsError = null;
      _settingsNotice = null;
    });
  }

  void _onLanChanged(bool value) {
    setState(() {
      _lanValue = value;
      _settingsError = null;
      _settingsNotice = null;
    });
  }

  String _formatDuration(Duration duration) {
    final total = duration.inSeconds < 0 ? 0 : duration.inSeconds;
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    String two(int value) => value.toString().padLeft(2, '0');
    return hours > 0
        ? '$hours:${two(minutes)}:${two(seconds)}'
        : '${two(minutes)}:${two(seconds)}';
  }

  String _formatClock(DateTime value) {
    final local = value.toLocal();
    String two(int part) => part.toString().padLeft(2, '0');
    return '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  String _formatDateTime(DateTime value) {
    final local = value.toLocal();
    String two(int part) => part.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  List<Widget> _alertWidgets(ThemeData theme, String message, Key key) {
    return <Widget>[
      const SizedBox(height: 8),
      Semantics(
        role: SemanticsRole.alert,
        container: true,
        child: Row(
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
                message,
                key: key,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _statusRow(ThemeData theme, RemoteAccessView view) {
    final String label;
    final Color color;
    switch (view.status) {
      case RemoteAccessStatus.stopped:
        label = '已关闭';
        color = _mutedText;
      case RemoteAccessStatus.starting:
        label = '启动中…';
        color = _warningText;
      case RemoteAccessStatus.running:
        label = '运行中';
        color = _okText;
      case RemoteAccessStatus.failed:
        label = '启动失败';
        color = theme.colorScheme.error;
    }
    return Row(
      children: <Widget>[
        Semantics(
          liveRegion: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                '状态：$label',
                key: const Key('remote-access-status'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
        if (view.isStarting) ...<Widget>[
          const SizedBox(width: 10),
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ],
      ],
    );
  }

  List<Widget> _primaryActions(RemoteAccessView view) {
    final busy = _pending.contains('toggle');
    final blocked = busy || _pending.contains('save');
    if (view.isStarting) {
      return <Widget>[
        OutlinedButton.icon(
          key: const Key('remote-access-toggle'),
          focusNode: _toggleFocus,
          onPressed: null,
          icon: const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          label: const Text('正在启动…'),
        ),
      ];
    }
    if (view.isRunning) {
      return <Widget>[
        OutlinedButton(
          key: const Key('remote-access-toggle'),
          focusNode: _toggleFocus,
          onPressed: blocked ? null : () => unawaited(_setEnabled(false)),
          child: Text(busy ? '正在停止…' : '停止远程访问'),
        ),
      ];
    }
    if (view.isFailed && view.enabled) {
      return <Widget>[
        OutlinedButton(
          key: const Key('remote-access-toggle'),
          focusNode: _toggleFocus,
          onPressed: blocked ? null : () => unawaited(_setEnabled(true)),
          child: Text(busy ? '正在重试…' : '重试'),
        ),
        TextButton(
          key: const Key('remote-access-stop'),
          focusNode: _stopFocus,
          onPressed: blocked ? null : () => unawaited(_setEnabled(false)),
          child: const Text('停止远程访问'),
        ),
      ];
    }
    return <Widget>[
      OutlinedButton(
        key: const Key('remote-access-toggle'),
        focusNode: _toggleFocus,
        onPressed: blocked ? null : () => unawaited(_setEnabled(true)),
        child: Text(busy ? '正在启用…' : '启用远程访问'),
      ),
    ];
  }

  Widget _addressRow(String label, RemoteAccessAddress address, Key key) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 72,
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                label,
                style: const TextStyle(fontSize: 12, color: _mutedText),
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              address.url,
              key: key,
              style: _mono.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _pinStatusLines(
    ThemeData theme,
    RemoteAccessView view,
    DateTime now,
  ) {
    final expiresAt = view.pinExpiresAt;
    final lockedUntil = view.lockedUntil;
    final locked = lockedUntil != null && lockedUntil.isAfter(now);
    final expired = expiresAt != null && !expiresAt.isAfter(now);
    final String expiryText;
    Color expiryColor = _mutedText;
    if (expiresAt == null) {
      expiryText = '有效期：未知';
    } else if (expired) {
      expiryText = '有效期：已过期（请重新生成 PIN）';
      expiryColor = theme.colorScheme.error;
    } else {
      expiryText =
          '有效期：剩余 ${_formatDuration(expiresAt.difference(now))}'
          '（至 ${_formatClock(expiresAt)}）';
    }
    return <Widget>[
      Text(
        expiryText,
        key: const Key('remote-access-pin-expiry'),
        style: TextStyle(fontSize: 12, color: expiryColor),
      ),
      const SizedBox(height: 2),
      Text(
        view.pinConsumed ? '使用状态：已使用（每个 PIN 仅可配对一台设备，需重新生成 PIN）' : '使用状态：未使用',
        key: const Key('remote-access-pin-used'),
        style: TextStyle(
          fontSize: 12,
          color: view.pinConsumed ? _warningText : _mutedText,
        ),
      ),
      const SizedBox(height: 2),
      if (locked)
        Text(
          '锁定状态：已锁定，剩余 ${_formatDuration(lockedUntil.difference(now))}'
          '（尝试次数过多，请稍后再试）',
          key: const Key('remote-access-pin-lock'),
          style: TextStyle(fontSize: 12, color: theme.colorScheme.error),
        )
      else
        const Text(
          '锁定状态：未锁定',
          key: Key('remote-access-pin-lock'),
          style: TextStyle(fontSize: 12, color: _mutedText),
        ),
    ];
  }

  Widget _connectionDetails(
    BuildContext context,
    ThemeData theme,
    RemoteAccessView view,
    DateTime now,
  ) {
    final loopback = view.addresses
        .where((address) => address.kind == RemoteAccessAddressKind.loopback)
        .toList();
    final lan = view.addresses
        .where((address) => address.kind == RemoteAccessAddressKind.lan)
        .toList();
    final rotating = _pending.contains('rotate');
    final rotateBlocked = rotating || _pending.contains('save');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('连接地址', style: theme.textTheme.titleSmall),
        const SizedBox(height: 2),
        if (view.addresses.isEmpty)
          const Text(
            '暂无可用访问地址。',
            key: Key('remote-access-addresses-empty'),
            style: TextStyle(fontSize: 12, color: _mutedText),
          )
        else ...<Widget>[
          for (var i = 0; i < loopback.length; i++)
            _addressRow(
              '本机地址',
              loopback[i],
              i == 0
                  ? const Key('remote-access-address-loopback')
                  : ValueKey<String>('remote-access-address-loopback-$i'),
            ),
          for (var i = 0; i < lan.length; i++)
            _addressRow(
              '局域网地址',
              lan[i],
              ValueKey<String>('remote-access-address-lan-$i'),
            ),
        ],
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(child: Text('配对 PIN', style: theme.textTheme.titleSmall)),
            OutlinedButton(
              key: const Key('remote-access-rotate-pin'),
              focusNode: _rotateFocus,
              onPressed: rotateBlocked ? null : () => unawaited(_rotatePin()),
              child: Text(rotating ? '正在重新生成…' : '重新生成 PIN'),
            ),
          ],
        ),
        const SizedBox(height: 2),
        SelectableText(
          view.pin.isEmpty ? '—' : view.pin,
          key: const Key('remote-access-pin'),
          style: _mono.copyWith(
            fontSize: 24,
            fontWeight: FontWeight.w600,
            letterSpacing: 3,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 6),
        ..._pinStatusLines(theme, view, now),
      ],
    );
  }

  Widget _sessionsSection(
    BuildContext context,
    ThemeData theme,
    RemoteAccessView view,
  ) {
    final sessions = view.sessions;
    final revokeAllBusy = _pending.contains('revoke-all');
    final saving = _pending.contains('save');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: Text('已配对设备', style: theme.textTheme.titleSmall)),
            OutlinedButton(
              key: const Key('remote-access-revoke-all'),
              focusNode: _revokeAllFocus,
              onPressed: (sessions.isEmpty || revokeAllBusy || saving)
                  ? null
                  : () => unawaited(_revokeAllSessions()),
              child: Text(revokeAllBusy ? '正在断开…' : '断开全部'),
            ),
          ],
        ),
        if (sessions.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Text(
              '暂无已配对设备。',
              key: Key('remote-access-sessions-empty'),
              style: TextStyle(fontSize: 12, color: _mutedText),
            ),
          )
        else ...<Widget>[
          const SizedBox(height: 2),
          const Text(
            '每台设备使用配对时获得的令牌访问；断开后该设备需重新配对。',
            style: TextStyle(fontSize: 12, color: _mutedText),
          ),
          for (final session in sessions) _sessionRow(theme, session),
        ],
      ],
    );
  }

  Widget _sessionRow(ThemeData theme, RemoteAccessSession session) {
    final busy = _pending.contains('session-${session.id}');
    final saving = _pending.contains('save');
    final name = session.deviceName.trim().isEmpty
        ? '未命名设备'
        : session.deviceName.trim();
    return Padding(
      key: ValueKey<String>('remote-access-session-${session.id}'),
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: <Widget>[
          const Icon(Icons.smartphone_outlined, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  name,
                  key: ValueKey<String>(
                    'remote-access-session-name-${session.id}',
                  ),
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 2),
                Text(
                  '签发时间：${_formatDateTime(session.issuedAt)}',
                  key: ValueKey<String>(
                    'remote-access-session-issued-${session.id}',
                  ),
                  style: const TextStyle(fontSize: 12, color: _mutedText),
                ),
              ],
            ),
          ),
          OutlinedButton(
            key: ValueKey<String>(
              'remote-access-session-disconnect-${session.id}',
            ),
            focusNode: _sessionNode(session.id),
            onPressed: (busy || saving)
                ? null
                : () => unawaited(_revokeSession(session.id)),
            child: Text(busy ? '正在断开…' : '断开'),
          ),
        ],
      ),
    );
  }

  Widget _settingsSection(
    BuildContext context,
    ThemeData theme,
    RemoteAccessView view,
  ) {
    final canEdit = view.canEditSettings;
    final saveBusy = _pending.contains('save');
    final toggleBusy = _pending.contains('toggle');
    final inputsEnabled = canEdit && !saveBusy && !toggleBusy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('连接设置', style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text('允许局域网访问', style: TextStyle(fontSize: 13)),
                  const SizedBox(height: 2),
                  Text(
                    _lanValue
                        ? '同一局域网内的设备可以通过局域网地址连接；仅在可信局域网使用。'
                        : '仅本机可访问（127.0.0.1），其他设备无法连接。',
                    key: const Key('remote-access-lan-note'),
                    style: TextStyle(
                      fontSize: 12,
                      color: _lanValue ? _warningText : _mutedText,
                    ),
                  ),
                ],
              ),
            ),
            Semantics(
              label: '允许局域网访问',
              child: Switch(
                key: const Key('remote-access-lan-switch'),
                value: _lanValue,
                onChanged: inputsEnabled ? _onLanChanged : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: 180,
              child: TextField(
                key: const Key('remote-access-port-field'),
                controller: _portController,
                enabled: inputsEnabled,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(5),
                ],
                onChanged: _onPortChanged,
                decoration: const InputDecoration(
                  labelText: '端口（1–65535）',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              key: const Key('remote-access-settings-save'),
              focusNode: _saveFocus,
              onPressed: !inputsEnabled
                  ? null
                  : () => unawaited(_saveSettings()),
              child: Text(saveBusy ? '正在保存…' : '保存'),
            ),
          ],
        ),
        if (!canEdit) ...<Widget>[
          const SizedBox(height: 6),
          const Text(
            '停止远程访问后可修改端口和局域网访问。',
            key: Key('remote-access-settings-locked'),
            style: TextStyle(fontSize: 12, color: _mutedText),
          ),
        ],
        if (_settingsError != null) ...<Widget>[
          const SizedBox(height: 6),
          Semantics(
            role: SemanticsRole.alert,
            container: true,
            child: Text(
              _settingsError!,
              key: const Key('remote-access-settings-error'),
              style: TextStyle(fontSize: 12, color: theme.colorScheme.error),
            ),
          ),
        ],
        if (_settingsNotice != null) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            _settingsNotice!,
            key: const Key('remote-access-settings-notice'),
            style: const TextStyle(fontSize: 12, color: _okText),
          ),
        ],
      ],
    );
  }

  Widget _notes() {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '首次启用可能弹出 Windows 防火墙提示，请仅允许专用网络/信任网络；仅在可信局域网使用。',
          key: Key('remote-access-firewall-note'),
          style: TextStyle(fontSize: 12, height: 1.4, color: _mutedText),
        ),
        SizedBox(height: 4),
        Text(
          '本页不会显示配对令牌或任何文件路径；PIN 与配对令牌仅保存在内存中，停止服务或重启应用后需重新配对。',
          key: Key('remote-access-privacy-note'),
          style: TextStyle(fontSize: 12, height: 1.4, color: _mutedText),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.host,
      builder: (context, _) {
        final theme = Theme.of(context);
        final view = widget.host.view;
        final now = _now();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '远程访问',
              key: const Key('remote-access-title'),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            Container(
              key: const Key('remote-access-section'),
              decoration: BoxDecoration(
                border: Border.all(color: _cardBorder),
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.lan_outlined, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '远程访问',
                          key: const Key('remote-access-label'),
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    '在同一网络内，用其他设备访问这台电脑的音乐库、歌单与播放流。默认关闭，仅在需要时启用。',
                    key: Key('remote-access-description'),
                    style: TextStyle(fontSize: 12, color: _mutedText),
                  ),
                  const SizedBox(height: 12),
                  KeyedSubtree(
                    key: const ValueKey<String>('remote-access-status-block'),
                    child: _statusRow(theme, view),
                  ),
                  if (view.errorMessage != null)
                    KeyedSubtree(
                      key: const ValueKey<String>('remote-access-error-block'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _alertWidgets(
                          theme,
                          view.errorMessage!,
                          const Key('remote-access-error'),
                        ),
                      ),
                    ),
                  if (_actionError != null)
                    KeyedSubtree(
                      key: const ValueKey<String>(
                        'remote-access-action-error-block',
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _alertWidgets(
                          theme,
                          _actionError!,
                          const Key('remote-access-action-error'),
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  KeyedSubtree(
                    key: const ValueKey<String>('remote-access-actions'),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: _primaryActions(view),
                    ),
                  ),
                  if (view.isRunning) ...<Widget>[
                    const SizedBox(height: 12),
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    KeyedSubtree(
                      key: const ValueKey<String>('remote-access-details'),
                      child: _connectionDetails(context, theme, view, now),
                    ),
                  ],
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 12),
                  KeyedSubtree(
                    key: const ValueKey<String>('remote-access-sessions'),
                    child: _sessionsSection(context, theme, view),
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 12),
                  KeyedSubtree(
                    key: const ValueKey<String>('remote-access-settings'),
                    child: _settingsSection(context, theme, view),
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 10),
                  KeyedSubtree(
                    key: const ValueKey<String>('remote-access-notes'),
                    child: _notes(),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Tracks focus while one user-initiated action runs.
///
/// When the focused trigger button is disabled for the duration of the action,
/// Flutter moves focus to a neighbouring focusable control (or the scope).
/// That single automatic displacement is recorded so focus can be returned
/// after completion; any later focus change means the user moved focus and is
/// respected instead of being overwritten.
class _FocusReturn {
  _FocusReturn(this.trigger, this.hadFocus);

  final FocusNode trigger;
  final bool hadFocus;

  bool _started = false;
  bool _triggerLost = false;
  FocusNode? _displaced;
  bool _userMoved = false;

  void start() {
    if (!hadFocus || _started) return;
    _started = true;
    FocusManager.instance.addListener(_onFocusChanged);
  }

  void stop() {
    if (!_started) return;
    _started = false;
    FocusManager.instance.removeListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    final primary = FocusManager.instance.primaryFocus;
    if (!_triggerLost) {
      if (identical(primary, trigger)) return;
      _triggerLost = true;
      _displaced = primary;
      return;
    }
    if (!identical(primary, _displaced)) _userMoved = true;
  }

  /// True when focus is still where the action left it (or where Flutter's
  /// automatic fallback put it) and has not been moved by the user since.
  bool get allowsRestore {
    if (!hadFocus || _userMoved) return false;
    final primary = FocusManager.instance.primaryFocus;
    if (primary == null || primary is FocusScopeNode) return true;
    if (identical(primary, trigger)) return true;
    return _displaced != null && identical(primary, _displaced);
  }
}
