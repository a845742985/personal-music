import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/playback/audio_backend.dart';
import 'package:personal_music_pc/playback/playback_controller.dart';
import 'package:personal_music_pc/remote/remote_access_host.dart';
import 'package:personal_music_pc/remote/remote_access_section.dart';
import 'package:personal_music_pc/settings_page.dart';

const Key _statusKey = Key('remote-access-status');
const Key _errorKey = Key('remote-access-error');
const Key _actionErrorKey = Key('remote-access-action-error');
const Key _toggleKey = Key('remote-access-toggle');
const Key _stopKey = Key('remote-access-stop');
const Key _pinKey = Key('remote-access-pin');
const Key _pinExpiryKey = Key('remote-access-pin-expiry');
const Key _pinUsedKey = Key('remote-access-pin-used');
const Key _pinLockKey = Key('remote-access-pin-lock');
const Key _rotateKey = Key('remote-access-rotate-pin');
const Key _revokeAllKey = Key('remote-access-revoke-all');
const Key _lanSwitchKey = Key('remote-access-lan-switch');
const Key _lanNoteKey = Key('remote-access-lan-note');
const Key _portFieldKey = Key('remote-access-port-field');
const Key _saveKey = Key('remote-access-settings-save');
const Key _settingsErrorKey = Key('remote-access-settings-error');
const Key _settingsNoticeKey = Key('remote-access-settings-notice');
const Key _settingsLockedKey = Key('remote-access-settings-locked');
const Key _loopbackAddressKey = Key('remote-access-address-loopback');
const Key _firewallKey = Key('remote-access-firewall-note');
const Key _privacyKey = Key('remote-access-privacy-note');

final DateTime _now = DateTime(2026, 12, 28, 17, 5, 12);

final List<RemoteAccessSession> _sessions = <RemoteAccessSession>[
  RemoteAccessSession(
    id: 's1',
    deviceName: 'Pixel 9',
    issuedAt: DateTime(2026, 12, 28, 17, 0),
  ),
  RemoteAccessSession(
    id: 's2',
    deviceName: '办公室平板',
    issuedAt: DateTime(2026, 12, 27, 9, 30),
  ),
];

List<RemoteAccessAddress> _addresses({bool lan = true, int port = 8765}) {
  return <RemoteAccessAddress>[
    RemoteAccessAddress(
      uri: Uri.parse('http://127.0.0.1:$port'),
      kind: RemoteAccessAddressKind.loopback,
    ),
    if (lan)
      RemoteAccessAddress(
        uri: Uri.parse('http://192.168.1.20:$port'),
        kind: RemoteAccessAddressKind.lan,
      ),
  ];
}

RemoteAccessView _runningView({
  String pin = '012345',
  DateTime? pinExpiresAt,
  bool pinConsumed = false,
  DateTime? lockedUntil,
  List<RemoteAccessSession>? sessions,
  bool allowLan = true,
  int port = 8765,
}) {
  return RemoteAccessView(
    status: RemoteAccessStatus.running,
    enabled: true,
    pin: pin,
    pinExpiresAt:
        pinExpiresAt ?? _now.add(const Duration(minutes: 4, seconds: 30)),
    pinConsumed: pinConsumed,
    lockedUntil: lockedUntil,
    addresses: _addresses(lan: allowLan, port: port),
    sessions: sessions ?? _sessions,
    port: port,
    allowLan: allowLan,
  );
}

class _FakeRemoteAccessHost extends RemoteAccessHost {
  _FakeRemoteAccessHost([RemoteAccessView? initial])
    : _view = initial ?? const RemoteAccessView();

  RemoteAccessView _view;

  @override
  RemoteAccessView get view => _view;

  int setEnabledCalls = 0;
  bool? lastEnabled;
  int rotateCalls = 0;
  int revokeAllCalls = 0;
  final List<String> revokedIds = <String>[];
  int saveCalls = 0;
  int? savedPort;
  bool? savedAllowLan;

  Future<void> Function(bool enabled)? onSetEnabled;
  Future<void> Function()? onRotate;
  Future<void> Function(String id)? onRevoke;
  Future<void> Function()? onRevokeAll;
  Future<void> Function(int port, bool allowLan)? onSave;

  void update(RemoteAccessView next) {
    _view = next;
    notifyListeners();
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> start() => setEnabled(true);

  @override
  Future<void> stop() => setEnabled(false);

  @override
  Future<void> setEnabled(bool enabled) async {
    setEnabledCalls++;
    lastEnabled = enabled;
    await onSetEnabled?.call(enabled);
  }

  @override
  Future<void> rotatePin() async {
    rotateCalls++;
    await onRotate?.call();
  }

  @override
  Future<void> revokeSession(String id) async {
    revokedIds.add(id);
    await onRevoke?.call(id);
  }

  @override
  Future<void> revokeAllSessions() async {
    revokeAllCalls++;
    await onRevokeAll?.call();
  }

  @override
  Future<void> saveConnectionSettings({
    required int port,
    required bool allowLan,
  }) async {
    saveCalls++;
    savedPort = port;
    savedAllowLan = allowLan;
    await onSave?.call(port, allowLan);
  }
}

String _text(WidgetTester tester, Key key) {
  final widget = tester.widget<Text>(find.byKey(key));
  return widget.data ?? widget.textSpan?.toPlainText() ?? '';
}

String _selectableText(WidgetTester tester, Key key) {
  return tester.widget<SelectableText>(find.byKey(key)).data ?? '';
}

String _buttonText(WidgetTester tester, Key key) {
  final finder = find.descendant(
    of: find.byKey(key),
    matching: find.byType(Text),
  );
  final widget = tester.widget<Text>(finder.first);
  return widget.data ?? widget.textSpan?.toPlainText() ?? '';
}

bool _hasAlertRole(WidgetTester tester, Finder finder) {
  final ancestors = find
      .ancestor(of: finder, matching: find.byType(Semantics))
      .evaluate();
  return ancestors.any((element) {
    final widget = element.widget as Semantics;
    return widget.properties.role == SemanticsRole.alert;
  });
}

Widget _sectionApp(_FakeRemoteAccessHost host) {
  return MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: RemoteAccessSection(host: host, clock: () => _now),
      ),
    ),
  );
}

Future<void> _pumpSection(
  WidgetTester tester,
  _FakeRemoteAccessHost host,
) async {
  tester.view.physicalSize = const Size(1300, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(_sectionApp(host));
  await tester.pump();
}

void main() {
  testWidgets(
    'stopped state shows disabled status, local-only note and enable action',
    (WidgetTester tester) async {
      final host = _FakeRemoteAccessHost(
        const RemoteAccessView(port: 9000, allowLan: false),
      );
      await _pumpSection(tester, host);

      expect(_text(tester, _statusKey), '状态：已关闭');
      expect(_buttonText(tester, _toggleKey), '启用远程访问');
      expect(find.byKey(_pinKey), findsNothing);
      expect(find.byKey(_loopbackAddressKey), findsNothing);
      expect(find.byKey(_rotateKey), findsNothing);
      expect(find.byKey(_errorKey), findsNothing);
      expect(
        _text(tester, const Key('remote-access-sessions-empty')),
        '暂无已配对设备。',
      );
      expect(
        tester.widget<OutlinedButton>(find.byKey(_revokeAllKey)).onPressed,
        isNull,
      );
      expect(_text(tester, _lanNoteKey), '仅本机可访问（127.0.0.1），其他设备无法连接。');
      expect(
        _text(tester, _firewallKey),
        '首次启用可能弹出 Windows 防火墙提示，请仅允许专用网络/信任网络；仅在可信局域网使用。',
      );
      expect(_text(tester, _privacyKey), contains('不会显示配对令牌或任何文件路径'));
      expect(_text(tester, _privacyKey), contains('仅保存在内存中'));

      final portField = tester.widget<TextField>(find.byKey(_portFieldKey));
      expect(portField.controller!.text, '9000');
      expect(portField.enabled, isTrue);
      expect(
        tester.widget<Switch>(find.byKey(_lanSwitchKey)).onChanged,
        isNotNull,
      );
      expect(find.byKey(_settingsLockedKey), findsNothing);

      await tester.tap(find.byKey(_toggleKey));
      await tester.pump();
      expect(host.setEnabledCalls, 1);
      expect(host.lastEnabled, isTrue);
    },
  );

  testWidgets(
    'starting state disables fields and rebuilds to running via host notify',
    (WidgetTester tester) async {
      final host = _FakeRemoteAccessHost(
        const RemoteAccessView(
          status: RemoteAccessStatus.starting,
          enabled: true,
          port: 8765,
        ),
      );
      await _pumpSection(tester, host);

      expect(_text(tester, _statusKey), '状态：启动中…');
      expect(_buttonText(tester, _toggleKey), '正在启动…');
      expect(
        tester.widget<OutlinedButton>(find.byKey(_toggleKey)).onPressed,
        isNull,
      );
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      expect(find.byKey(_pinKey), findsNothing);
      expect(
        tester.widget<TextField>(find.byKey(_portFieldKey)).enabled,
        isFalse,
      );
      expect(
        tester.widget<Switch>(find.byKey(_lanSwitchKey)).onChanged,
        isNull,
      );
      expect(
        tester.widget<OutlinedButton>(find.byKey(_saveKey)).onPressed,
        isNull,
      );
      expect(find.byKey(_settingsLockedKey), findsOneWidget);

      await tester.tap(find.byKey(_toggleKey));
      await tester.pump();
      expect(host.setEnabledCalls, 0);

      host.update(_runningView());
      await tester.pump();

      expect(_text(tester, _statusKey), '状态：运行中');
      expect(_buttonText(tester, _toggleKey), '停止远程访问');
      expect(_selectableText(tester, _pinKey), '012345');
      expect(
        _selectableText(tester, _loopbackAddressKey),
        'http://127.0.0.1:8765',
      );
      expect(
        tester.widget<TextField>(find.byKey(_portFieldKey)).enabled,
        isFalse,
      );

      await tester.tap(find.byKey(_toggleKey));
      await tester.pump();
      expect(host.setEnabledCalls, 1);
      expect(host.lastEnabled, isFalse);
    },
  );

  testWidgets(
    'running state shows addresses, PIN, sessions and enforces read-only settings',
    (WidgetTester tester) async {
      final host = _FakeRemoteAccessHost(_runningView());
      host.onRotate = () async {
        host.update(
          host.view.copyWith(
            pin: '654321',
            pinExpiresAt: _now.add(const Duration(seconds: 30)),
            pinConsumed: false,
            lockedUntil: null,
          ),
        );
      };
      host.onRevoke = (id) async {
        host.update(
          host.view.copyWith(
            sessions: host.view.sessions
                .where((session) => session.id != id)
                .toList(growable: false),
          ),
        );
      };
      host.onRevokeAll = () async {
        host.update(
          host.view.copyWith(sessions: const <RemoteAccessSession>[]),
        );
      };
      await _pumpSection(tester, host);

      expect(_text(tester, _statusKey), '状态：运行中');
      expect(_buttonText(tester, _toggleKey), '停止远程访问');
      expect(
        _selectableText(tester, _loopbackAddressKey),
        'http://127.0.0.1:8765',
      );
      expect(
        _selectableText(
          tester,
          const ValueKey<String>('remote-access-address-lan-0'),
        ),
        'http://192.168.1.20:8765',
      );

      final pinText = tester.widget<SelectableText>(find.byKey(_pinKey));
      expect(pinText.data, '012345');
      expect(pinText.style?.fontFamily, 'Consolas');
      expect(pinText.style?.fontSize, 24);
      expect(_text(tester, _pinExpiryKey), '有效期：剩余 04:30（至 17:09:42）');
      expect(_text(tester, _pinUsedKey), '使用状态：未使用');
      expect(_text(tester, _pinLockKey), '锁定状态：未锁定');
      expect(_text(tester, _lanNoteKey), '同一局域网内的设备可以通过局域网地址连接；仅在可信局域网使用。');

      expect(
        find.byKey(const ValueKey<String>('remote-access-session-s1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('remote-access-session-s2')),
        findsOneWidget,
      );
      expect(
        _text(tester, const ValueKey<String>('remote-access-session-name-s1')),
        'Pixel 9',
      );
      expect(
        _text(
          tester,
          const ValueKey<String>('remote-access-session-issued-s2'),
        ),
        '签发时间：2026-12-27 09:30',
      );

      expect(
        tester.widget<TextField>(find.byKey(_portFieldKey)).enabled,
        isFalse,
      );
      expect(
        tester.widget<Switch>(find.byKey(_lanSwitchKey)).onChanged,
        isNull,
      );
      expect(
        tester.widget<OutlinedButton>(find.byKey(_saveKey)).onPressed,
        isNull,
      );
      expect(find.byKey(_settingsLockedKey), findsOneWidget);

      await tester.tap(find.byKey(_rotateKey));
      await tester.pump();
      await tester.pump();
      expect(host.rotateCalls, 1);
      expect(_selectableText(tester, _pinKey), '654321');
      expect(_text(tester, _pinExpiryKey), '有效期：剩余 00:30（至 17:05:42）');

      await tester.tap(
        find.byKey(
          const ValueKey<String>('remote-access-session-disconnect-s1'),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(host.revokedIds, <String>['s1']);
      expect(
        find.byKey(const ValueKey<String>('remote-access-session-s1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('remote-access-session-s2')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(_revokeAllKey));
      await tester.pump();
      await tester.pump();
      expect(host.revokeAllCalls, 1);
      expect(
        find.byKey(const Key('remote-access-sessions-empty')),
        findsOneWidget,
      );
      expect(
        tester.widget<OutlinedButton>(find.byKey(_revokeAllKey)).onPressed,
        isNull,
      );

      await tester.tap(find.byKey(_toggleKey));
      await tester.pump();
      expect(host.lastEnabled, isFalse);
    },
  );

  testWidgets('PIN status reflects expiry, consumed and lock states', (
    WidgetTester tester,
  ) async {
    final host = _FakeRemoteAccessHost(_runningView());
    await _pumpSection(tester, host);

    expect(_text(tester, _pinExpiryKey), contains('剩余 04:30'));
    expect(_text(tester, _pinUsedKey), '使用状态：未使用');
    expect(_text(tester, _pinLockKey), '锁定状态：未锁定');

    host.update(host.view.copyWith(pinConsumed: true));
    await tester.pump();
    expect(_text(tester, _pinUsedKey), contains('已使用'));

    host.update(
      host.view.copyWith(
        pinExpiresAt: _now.subtract(const Duration(seconds: 1)),
        lockedUntil: _now.add(const Duration(seconds: 45)),
      ),
    );
    await tester.pump();
    expect(_text(tester, _pinExpiryKey), '有效期：已过期（请重新生成 PIN）');
    expect(_text(tester, _pinLockKey), contains('已锁定'));
    expect(_text(tester, _pinLockKey), contains('剩余 00:45'));

    host.update(
      host.view.copyWith(
        pinConsumed: false,
        pinExpiresAt: _now.add(const Duration(minutes: 1)),
        lockedUntil: _now.subtract(const Duration(seconds: 1)),
      ),
    );
    await tester.pump();
    expect(_text(tester, _pinExpiryKey), '有效期：剩余 01:00（至 17:06:12）');
    expect(_text(tester, _pinLockKey), '锁定状态：未锁定');
    expect(_text(tester, _pinUsedKey), '使用状态：未使用');

    host.update(
      host.view.copyWith(pin: '', pinExpiresAt: null, lockedUntil: null),
    );
    await tester.pump();
    expect(_selectableText(tester, _pinKey), '—');
    expect(_text(tester, _pinExpiryKey), '有效期：未知');
  });

  testWidgets(
    'failed state shows role=alert error with retry/stop and editable settings',
    (WidgetTester tester) async {
      final host = _FakeRemoteAccessHost(
        const RemoteAccessView(
          status: RemoteAccessStatus.failed,
          enabled: true,
          errorMessage: '端口 8765 已被占用，请更换端口后重试。',
        ),
      );
      await _pumpSection(tester, host);

      expect(_text(tester, _statusKey), '状态：启动失败');
      expect(_text(tester, _errorKey), '端口 8765 已被占用，请更换端口后重试。');
      expect(_hasAlertRole(tester, find.byKey(_errorKey)), isTrue);
      expect(_buttonText(tester, _toggleKey), '重试');
      expect(_buttonText(tester, _stopKey), '停止远程访问');
      expect(find.byKey(_pinKey), findsNothing);
      expect(find.byKey(_loopbackAddressKey), findsNothing);
      expect(
        tester.widget<TextField>(find.byKey(_portFieldKey)).enabled,
        isTrue,
      );
      expect(
        tester.widget<Switch>(find.byKey(_lanSwitchKey)).onChanged,
        isNotNull,
      );
      expect(
        tester.widget<OutlinedButton>(find.byKey(_saveKey)).onPressed,
        isNotNull,
      );
      expect(find.byKey(_settingsLockedKey), findsNothing);

      await tester.tap(find.byKey(_toggleKey));
      await tester.pump();
      expect(host.setEnabledCalls, 1);
      expect(host.lastEnabled, isTrue);
      await tester.tap(find.byKey(_stopKey));
      await tester.pump();
      expect(host.setEnabledCalls, 2);
      expect(host.lastEnabled, isFalse);

      // A failed start with enabled=false offers only the enable action.
      host.update(
        const RemoteAccessView(
          status: RemoteAccessStatus.failed,
          enabled: false,
          errorMessage: '启动失败，请稍后重试。',
        ),
      );
      await tester.pump();
      expect(_buttonText(tester, _toggleKey), '启用远程访问');
      expect(find.byKey(_stopKey), findsNothing);

      // Exceptions thrown by the host become a safe generic alert, never raw
      // error text.
      host.onSetEnabled = (_) async {
        throw StateError('secret C:\\Users\\private');
      };
      await tester.tap(find.byKey(_toggleKey));
      await tester.pump();
      await tester.pump();
      expect(_text(tester, _actionErrorKey), '启用远程访问失败，请重试。');
      expect(_hasAlertRole(tester, find.byKey(_actionErrorKey)), isTrue);
      expect(find.textContaining('secret'), findsNothing);
      expect(host.lastEnabled, isTrue);
    },
  );

  testWidgets(
    'port validation and save pass LAN/port to the host with safe errors',
    (WidgetTester tester) async {
      final host = _FakeRemoteAccessHost(
        const RemoteAccessView(port: 8765, allowLan: false),
      );
      await _pumpSection(tester, host);

      for (final bad in <String>['0', '65536', '', 'abc']) {
        await tester.enterText(find.byKey(_portFieldKey), bad);
        await tester.pump();
        await tester.tap(find.byKey(_saveKey));
        await tester.pump();
        expect(host.saveCalls, 0, reason: 'bad port "$bad" must not save');
        expect(_text(tester, _settingsErrorKey), '端口必须是 1–65535 之间的整数。');
        expect(_hasAlertRole(tester, find.byKey(_settingsErrorKey)), isTrue);
        expect(find.byKey(_settingsNoticeKey), findsNothing);
      }

      await tester.enterText(find.byKey(_portFieldKey), '65535');
      await tester.pump();
      expect(find.byKey(_settingsErrorKey), findsNothing);
      await tester.tap(find.byKey(_lanSwitchKey));
      await tester.pump();
      expect(_text(tester, _lanNoteKey), '同一局域网内的设备可以通过局域网地址连接；仅在可信局域网使用。');
      await tester.tap(find.byKey(_saveKey));
      await tester.pump();
      await tester.pump();
      expect(host.saveCalls, 1);
      expect(host.savedPort, 65535);
      expect(host.savedAllowLan, isTrue);
      expect(_text(tester, _settingsNoticeKey), '已保存，下次启用时生效。');

      // Host-owned settings changes sync back into the controls.
      host.update(host.view.copyWith(port: 9999, allowLan: false));
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byKey(_portFieldKey)).controller!.text,
        '9999',
      );
      expect(tester.widget<Switch>(find.byKey(_lanSwitchKey)).value, isFalse);
      expect(_text(tester, _lanNoteKey), '仅本机可访问（127.0.0.1），其他设备无法连接。');

      // A host save failure shows a safe inline message without a notice.
      host.onSave = (port, allowLan) async {
        throw StateError('secret E:\\private');
      };
      await tester.enterText(find.byKey(_portFieldKey), '8766');
      await tester.pump();
      await tester.tap(find.byKey(_saveKey));
      await tester.pump();
      await tester.pump();
      expect(host.saveCalls, 2);
      expect(_text(tester, _settingsErrorKey), '保存连接设置失败，请重试。');
      expect(find.byKey(_settingsNoticeKey), findsNothing);
      expect(find.textContaining('secret'), findsNothing);
    },
  );

  testWidgets(
    'background notifications rebuild without stealing focus or overwriting typing',
    (WidgetTester tester) async {
      final host = _FakeRemoteAccessHost(const RemoteAccessView(port: 8765));
      await _pumpSection(tester, host);

      await tester.enterText(find.byKey(_portFieldKey), '9123');
      await tester.pump();
      final fieldFocus = FocusManager.instance.primaryFocus;
      expect(fieldFocus, isNotNull);

      host.update(host.view.copyWith(errorMessage: '后台错误提示。'));
      await tester.pump();
      expect(_text(tester, _errorKey), '后台错误提示。');
      expect(
        FocusManager.instance.primaryFocus,
        same(fieldFocus),
        reason: 'inserting an alert must not steal focus from the port field',
      );
      expect(
        tester.widget<TextField>(find.byKey(_portFieldKey)).controller!.text,
        '9123',
        reason: 'a background notify must not overwrite in-progress input',
      );

      host.update(host.view.copyWith(errorMessage: null));
      await tester.pump();
      expect(find.byKey(_errorKey), findsNothing);
      expect(FocusManager.instance.primaryFocus, same(fieldFocus));

      // While running, focus on the rotate button survives countdown notifies.
      host.update(_runningView());
      await tester.pump();
      final rotateButton = tester.widget<OutlinedButton>(
        find.byKey(_rotateKey),
      );
      rotateButton.focusNode!.requestFocus();
      await tester.pump();
      final buttonFocus = FocusManager.instance.primaryFocus;
      expect(buttonFocus, rotateButton.focusNode);

      host.update(
        host.view.copyWith(
          pinExpiresAt: _now.add(const Duration(minutes: 4, seconds: 29)),
        ),
      );
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, same(buttonFocus));
      expect(_text(tester, _pinExpiryKey), '有效期：剩余 04:29（至 17:09:41）');
    },
  );

  testWidgets(
    'switching the host swaps listeners without keeping stale state',
    (WidgetTester tester) async {
      final first = _FakeRemoteAccessHost(const RemoteAccessView(port: 8000));
      final second = _FakeRemoteAccessHost(_runningView(port: 9100));
      await _pumpSection(tester, first);
      expect(_text(tester, _statusKey), '状态：已关闭');

      await tester.pumpWidget(_sectionApp(second));
      await tester.pump();
      expect(_text(tester, _statusKey), '状态：运行中');
      expect(_selectableText(tester, _pinKey), '012345');
      expect(
        tester.widget<TextField>(find.byKey(_portFieldKey)).controller!.text,
        '9100',
      );

      first.update(_runningView(pin: '111111'));
      await tester.pump();
      expect(_selectableText(tester, _pinKey), '012345');

      second.update(second.view.copyWith(pin: '222222'));
      await tester.pump();
      expect(_selectableText(tester, _pinKey), '222222');
    },
  );

  testWidgets('non-running states still render the paired-device list', (
    WidgetTester tester,
  ) async {
    final host = _FakeRemoteAccessHost(
      RemoteAccessView(port: 8765, sessions: _sessions),
    );
    await _pumpSection(tester, host);

    for (final status in <RemoteAccessStatus>[
      RemoteAccessStatus.stopped,
      RemoteAccessStatus.starting,
      RemoteAccessStatus.failed,
    ]) {
      host.update(
        host.view.copyWith(
          status: status,
          enabled: status != RemoteAccessStatus.stopped,
          errorMessage: status == RemoteAccessStatus.failed ? '启动失败' : null,
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('remote-access-session-s1')),
        findsOneWidget,
        reason: '$status',
      );
      expect(
        _text(tester, const ValueKey<String>('remote-access-session-name-s1')),
        'Pixel 9',
      );
      expect(
        find.byKey(
          const ValueKey<String>('remote-access-session-disconnect-s1'),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<OutlinedButton>(find.byKey(_revokeAllKey)).onPressed,
        isNotNull,
      );
      expect(
        find.byKey(const Key('remote-access-sessions-empty')),
        findsNothing,
      );
    }

    for (final status in <RemoteAccessStatus>[
      RemoteAccessStatus.stopped,
      RemoteAccessStatus.starting,
      RemoteAccessStatus.failed,
    ]) {
      host.update(
        RemoteAccessView(
          status: status,
          enabled: status != RemoteAccessStatus.stopped,
          port: 8765,
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('remote-access-sessions-empty')),
        findsOneWidget,
        reason: '$status',
      );
      expect(
        tester.widget<OutlinedButton>(find.byKey(_revokeAllKey)).onPressed,
        isNull,
      );
    }
  });

  testWidgets('failed state can save settings and retry', (
    WidgetTester tester,
  ) async {
    final host = _FakeRemoteAccessHost(
      const RemoteAccessView(
        status: RemoteAccessStatus.failed,
        enabled: true,
        errorMessage: '端口已被占用，请更换端口后重试。',
      ),
    );
    await _pumpSection(tester, host);

    await tester.enterText(find.byKey(_portFieldKey), '9100');
    await tester.pump();
    await tester.tap(find.byKey(_saveKey));
    await tester.pump();
    await tester.pump();
    expect(host.saveCalls, 1);
    expect(host.savedPort, 9100);
    expect(host.savedAllowLan, isFalse);
    expect(_text(tester, _settingsNoticeKey), '已保存，下次启用时生效。');

    await tester.tap(find.byKey(_toggleKey));
    await tester.pump();
    expect(host.setEnabledCalls, 1);
    expect(host.lastEnabled, isTrue);
  });

  testWidgets(
    'start and stop complete asynchronously and return focus to the toggle',
    (WidgetTester tester) async {
      final host = _FakeRemoteAccessHost(const RemoteAccessView(port: 8765));
      final startGate = Completer<void>();
      final stopGate = Completer<void>();
      host.onSetEnabled = (enabled) async {
        if (enabled) {
          host.update(
            const RemoteAccessView(
              status: RemoteAccessStatus.starting,
              enabled: true,
              port: 8765,
            ),
          );
          await startGate.future;
          host.update(_runningView());
        } else {
          await stopGate.future;
          host.update(
            const RemoteAccessView(
              status: RemoteAccessStatus.stopped,
              port: 8765,
            ),
          );
        }
      };
      await _pumpSection(tester, host);

      final toggleNode = tester
          .widget<OutlinedButton>(find.byKey(_toggleKey))
          .focusNode!;
      toggleNode.requestFocus();
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, toggleNode);

      await tester.tap(find.byKey(_toggleKey));
      await tester.pump();
      expect(_text(tester, _statusKey), '状态：启动中…');
      expect(_buttonText(tester, _toggleKey), '正在启动…');
      expect(
        tester.widget<OutlinedButton>(find.byKey(_toggleKey)).onPressed,
        isNull,
      );
      expect(host.isRunning, isFalse);

      startGate.complete();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(host.isRunning, isTrue);
      expect(_buttonText(tester, _toggleKey), '停止远程访问');
      expect(
        FocusManager.instance.primaryFocus,
        toggleNode,
        reason: 'focus returns after the start Future completes',
      );

      await tester.tap(find.byKey(_toggleKey));
      await tester.pump();
      expect(_buttonText(tester, _toggleKey), '正在停止…');
      expect(
        tester.widget<OutlinedButton>(find.byKey(_toggleKey)).onPressed,
        isNull,
      );
      expect(host.isRunning, isTrue, reason: 'stop has not completed yet');

      stopGate.complete();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(host.isStopped, isTrue);
      expect(_buttonText(tester, _toggleKey), '启用远程访问');
      expect(
        FocusManager.instance.primaryFocus,
        toggleNode,
        reason: 'focus returns after the stop Future completes',
      );
    },
  );

  testWidgets(
    'a moved focus is left alone and a failed action still restores focus',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1300, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final outsideA = FocusNode(debugLabel: 'outside-a');
      final outsideB = FocusNode(debugLabel: 'outside-b');
      addTearDown(outsideA.dispose);
      addTearDown(outsideB.dispose);
      final host = _FakeRemoteAccessHost(const RemoteAccessView(port: 8765));
      final gate = Completer<void>();
      host.onSetEnabled = (enabled) async {
        host.update(
          host.view.copyWith(
            status: RemoteAccessStatus.starting,
            enabled: true,
          ),
        );
        await gate.future;
        throw StateError('bounded failure');
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    OutlinedButton(
                      key: const Key('outside-a'),
                      focusNode: outsideA,
                      onPressed: () {},
                      child: const Text('A'),
                    ),
                    OutlinedButton(
                      key: const Key('outside-b'),
                      focusNode: outsideB,
                      onPressed: () {},
                      child: const Text('B'),
                    ),
                  ],
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: RemoteAccessSection(host: host, clock: () => _now),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final toggleNode = tester
          .widget<OutlinedButton>(find.byKey(_toggleKey))
          .focusNode!;
      toggleNode.requestFocus();
      await tester.pump();
      await tester.tap(find.byKey(_toggleKey));
      await tester.pump();
      expect(_buttonText(tester, _toggleKey), '正在启动…');

      // Disabling the focused button moved focus automatically; the user then
      // explicitly moves focus to a different control while still pending.
      final autoFallback = FocusManager.instance.primaryFocus;
      final targetNode = identical(autoFallback, outsideA)
          ? outsideB
          : outsideA;
      targetNode.requestFocus();
      await tester.pump();
      final movedFocus = FocusManager.instance.primaryFocus;
      expect(movedFocus, targetNode);
      expect(movedFocus, isNot(toggleNode));

      gate.complete();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus,
        same(movedFocus),
        reason: 'completion must not steal focus the user moved elsewhere',
      );
      expect(_text(tester, _actionErrorKey), '启用远程访问失败，请重试。');

      // A user-initiated failure while focus is on the toggle restores it,
      // even though disabling the button auto-moved focus to a neighbour.
      host.update(
        host.view.copyWith(status: RemoteAccessStatus.failed, enabled: true),
      );
      await tester.pump();
      expect(_buttonText(tester, _toggleKey), '重试');
      final failGate = Completer<void>();
      host.onSetEnabled = (enabled) async {
        await failGate.future;
        throw StateError('bounded failure');
      };
      expect(toggleNode.canRequestFocus, isTrue);
      toggleNode.requestFocus();
      await tester.pump();
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, toggleNode);
      await tester.tap(find.byKey(_toggleKey));
      await tester.pump();
      expect(_buttonText(tester, _toggleKey), '正在重试…');
      failGate.complete();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(_text(tester, _actionErrorKey), '启用远程访问失败，请重试。');
      expect(FocusManager.instance.primaryFocus, toggleNode);
    },
  );

  testWidgets(
    'single-device disconnect moves focus to the next device, then to the toggle',
    (WidgetTester tester) async {
      final host = _FakeRemoteAccessHost(_runningView());
      host.onRevoke = (id) async {
        host.update(
          host.view.copyWith(
            sessions: host.view.sessions
                .where((session) => session.id != id)
                .toList(growable: false),
          ),
        );
      };
      await _pumpSection(tester, host);

      final s1Finder = find.byKey(
        const ValueKey<String>('remote-access-session-disconnect-s1'),
      );
      final s1Node = tester.widget<OutlinedButton>(s1Finder).focusNode!;
      s1Node.requestFocus();
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, s1Node);

      await tester.tap(s1Finder);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(host.revokedIds, <String>['s1']);
      final s2Finder = find.byKey(
        const ValueKey<String>('remote-access-session-disconnect-s2'),
      );
      final s2Node = tester.widget<OutlinedButton>(s2Finder).focusNode!;
      expect(
        FocusManager.instance.primaryFocus,
        s2Node,
        reason: 'focus falls back to the next remaining device',
      );

      await tester.tap(s2Finder);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(host.revokedIds, <String>['s1', 's2']);
      expect(
        find.byKey(const Key('remote-access-sessions-empty')),
        findsOneWidget,
      );
      final toggleNode = tester
          .widget<OutlinedButton>(find.byKey(_toggleKey))
          .focusNode!;
      expect(
        FocusManager.instance.primaryFocus,
        toggleNode,
        reason: 'focus falls back to the primary action when no devices remain',
      );
    },
  );

  testWidgets(
    'in-flight actions from the previous host are isolated after a host switch',
    (WidgetTester tester) async {
      final hostA = _FakeRemoteAccessHost(const RemoteAccessView(port: 8765));
      final hostB = _FakeRemoteAccessHost(const RemoteAccessView(port: 8765));
      final gateA = Completer<void>();
      final gateB = Completer<void>();
      hostA.onSetEnabled = (enabled) async {
        hostA.update(
          hostA.view.copyWith(
            status: RemoteAccessStatus.starting,
            enabled: true,
          ),
        );
        await gateA.future;
        throw StateError('stale host failure');
      };
      hostB.onSetEnabled = (enabled) async {
        await gateB.future;
        hostB.update(_runningView());
      };
      await _pumpSection(tester, hostA);
      await tester.tap(find.byKey(_toggleKey));
      await tester.pump();
      expect(_buttonText(tester, _toggleKey), '正在启动…');

      await tester.pumpWidget(_sectionApp(hostB));
      await tester.pump();
      expect(_text(tester, _statusKey), '状态：已关闭');
      expect(_buttonText(tester, _toggleKey), '启用远程访问');
      expect(find.byKey(_actionErrorKey), findsNothing);

      // Start an action on host B that stays pending.
      await tester.tap(find.byKey(_toggleKey));
      await tester.pump();
      expect(_buttonText(tester, _toggleKey), '正在启用…');
      expect(
        tester.widget<OutlinedButton>(find.byKey(_toggleKey)).onPressed,
        isNull,
      );

      // The old host's action fails late: no stale error and B stays pending.
      gateA.complete();
      await tester.pump();
      await tester.pump();
      expect(_buttonText(tester, _toggleKey), '正在启用…');
      expect(_text(tester, _statusKey), '状态：已关闭');
      expect(find.byKey(_actionErrorKey), findsNothing);
      expect(
        tester.widget<OutlinedButton>(find.byKey(_toggleKey)).onPressed,
        isNull,
      );

      gateB.complete();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(_text(tester, _statusKey), '状态：运行中');
      expect(_buttonText(tester, _toggleKey), '停止远程访问');
      expect(find.byKey(_actionErrorKey), findsNothing);
    },
  );

  testWidgets('unmounting stops listening to the host', (
    WidgetTester tester,
  ) async {
    final host = _FakeRemoteAccessHost(const RemoteAccessView(port: 8765));
    await _pumpSection(tester, host);
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pump();
    host.update(_runningView());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'save pending disables enable, retry, stop and conflicting edit controls',
    (WidgetTester tester) async {
      // Stopped: saving must block the enable action and the edit controls.
      final host = _FakeRemoteAccessHost(const RemoteAccessView(port: 8765));
      final saveGate = Completer<void>();
      host.onSave = (port, allowLan) async {
        await saveGate.future;
        host.update(host.view.copyWith(port: port, allowLan: allowLan));
      };
      await _pumpSection(tester, host);
      await tester.enterText(find.byKey(_portFieldKey), '9100');
      await tester.pump();
      await tester.tap(find.byKey(_saveKey));
      await tester.pump();
      expect(host.saveCalls, 1);
      expect(
        tester.widget<OutlinedButton>(find.byKey(_saveKey)).onPressed,
        isNull,
      );
      expect(
        tester.widget<OutlinedButton>(find.byKey(_toggleKey)).onPressed,
        isNull,
      );
      expect(_buttonText(tester, _toggleKey), '启用远程访问');
      expect(
        tester.widget<TextField>(find.byKey(_portFieldKey)).enabled,
        isFalse,
      );
      expect(
        tester.widget<Switch>(find.byKey(_lanSwitchKey)).onChanged,
        isNull,
      );
      await tester.tap(find.byKey(_toggleKey));
      await tester.pump();
      expect(host.setEnabledCalls, 0);
      saveGate.complete();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(_text(tester, _settingsNoticeKey), '已保存，下次启用时生效。');
      expect(
        tester.widget<OutlinedButton>(find.byKey(_toggleKey)).onPressed,
        isNotNull,
      );
      expect(
        tester.widget<OutlinedButton>(find.byKey(_saveKey)).onPressed,
        isNotNull,
      );
      expect(
        tester.widget<TextField>(find.byKey(_portFieldKey)).enabled,
        isTrue,
      );

      // Failed: both retry and stop stay disabled while the save is pending.
      final failedHost = _FakeRemoteAccessHost(
        const RemoteAccessView(
          status: RemoteAccessStatus.failed,
          enabled: true,
          port: 8765,
        ),
      );
      final failedGate = Completer<void>();
      failedHost.onSave = (port, allowLan) async {
        await failedGate.future;
      };
      await _pumpSection(tester, failedHost);
      await tester.enterText(find.byKey(_portFieldKey), '9200');
      await tester.pump();
      await tester.tap(find.byKey(_saveKey));
      await tester.pump();
      expect(
        tester.widget<OutlinedButton>(find.byKey(_saveKey)).onPressed,
        isNull,
      );
      expect(
        tester.widget<OutlinedButton>(find.byKey(_toggleKey)).onPressed,
        isNull,
      );
      expect(tester.widget<TextButton>(find.byKey(_stopKey)).onPressed, isNull);
      expect(_buttonText(tester, _toggleKey), '重试');
      await tester.tap(find.byKey(_toggleKey));
      await tester.tap(find.byKey(_stopKey));
      await tester.pump();
      expect(failedHost.setEnabledCalls, 0);
      failedGate.complete();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(
        tester.widget<OutlinedButton>(find.byKey(_toggleKey)).onPressed,
        isNotNull,
      );
      expect(
        tester.widget<TextButton>(find.byKey(_stopKey)).onPressed,
        isNotNull,
      );

      // A pending enable also locks the save/edit controls until it settles.
      final startingHost = _FakeRemoteAccessHost(
        const RemoteAccessView(port: 8765),
      );
      final enableGate = Completer<void>();
      startingHost.onSetEnabled = (enabled) async {
        await enableGate.future;
        startingHost.update(_runningView());
      };
      await _pumpSection(tester, startingHost);
      expect(
        tester.widget<OutlinedButton>(find.byKey(_saveKey)).onPressed,
        isNotNull,
      );
      await tester.tap(find.byKey(_toggleKey));
      await tester.pump();
      expect(_buttonText(tester, _toggleKey), '正在启用…');
      expect(
        tester.widget<OutlinedButton>(find.byKey(_saveKey)).onPressed,
        isNull,
      );
      expect(
        tester.widget<TextField>(find.byKey(_portFieldKey)).enabled,
        isFalse,
      );
      enableGate.complete();
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(_text(tester, _statusKey), '状态：运行中');
      expect(
        tester.widget<OutlinedButton>(find.byKey(_saveKey)).onPressed,
        isNull,
      );
    },
  );
  testWidgets(
    'SettingsPage shows the remote section only when injected, between library and playback',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = PlaybackController(
        store: _UnusedLibraryStore(),
        pathResolver: (_) => '',
        backend: _NoopAudioBackend(),
      );
      final host = _FakeRemoteAccessHost(const RemoteAccessView(port: 8765));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsPage(
              controller: controller,
              store: _UnusedLibraryStore(),
              remoteAccess: host,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('media-library-title')), findsOneWidget);
      expect(find.byKey(const Key('remote-access-section')), findsOneWidget);
      final libraryY = tester
          .getTopLeft(find.byKey(const Key('media-library-title')))
          .dy;
      final remoteY = tester
          .getTopLeft(find.byKey(const Key('remote-access-title')))
          .dy;
      final playbackY = tester.getTopLeft(find.text('播放与音效')).dy;
      expect(libraryY, lessThan(remoteY));
      expect(remoteY, lessThan(playbackY));

      await tester.tap(find.byKey(_toggleKey));
      await tester.pump();
      expect(host.setEnabledCalls, 1);
      expect(host.lastEnabled, isTrue);

      // Without remoteAccess the section is hidden and nothing is started.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsPage(
              controller: controller,
              store: _UnusedLibraryStore(),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('remote-access-section')), findsNothing);
      expect(find.byKey(const Key('remote-access-title')), findsNothing);
      expect(find.byKey(const Key('media-library-title')), findsOneWidget);
      expect(find.text('播放与音效'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );
}

class _UnusedLibraryStore implements LibraryStore {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw StateError(
      'LibraryStore.${invocation.memberName} should not be called in this test',
    );
  }
}

class _NoopAudioBackend implements AudioBackend {
  @override
  Future<void> play(String absolutePath, {String? device}) async {}

  @override
  Future<void> togglePause() async {}

  @override
  Future<void> seekMs(int ms) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> setGain(double gain) async {}

  @override
  Future<void> setEq({
    required bool enabled,
    required List<double> bandGains,
    required double preampDb,
  }) async {}

  @override
  PlaybackAudioSnapshot snapshot() => const PlaybackAudioSnapshot(
    state: 'idle',
    trackPath: '',
    trackName: '',
    positionMs: 0,
    durationMs: 0,
    error: '',
    gain: 1,
  );
}
