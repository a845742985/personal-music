import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:personal_music_pc/about/legal_documents.dart';
import 'package:personal_music_pc/app_info.dart';
import 'package:personal_music_pc/home_shell.dart';
import 'package:pm_update/pm_update.dart';
import 'package:personal_music_pc/update/external_opener.dart';

import 'support/s1_02_fixture.dart' show pumpUntil;
import 'support/s1_03_support.dart';
import 'support/update_support.dart';

const AppInfo _releaseInfo = AppInfo(
  version: '1.0.0',
  build: '1',
  releaseBuild: true,
);
const AppInfo _devInfo = AppInfo(
  version: '0.4.0',
  build: 'dev',
  releaseBuild: false,
);
const Key _statusKey = Key('update-status');
const Key _checkNowKey = Key('update-check-now');
const Key _noticeKey = Key('update-notice-snackbar');
const Key _disclosureKey = Key('update-disclosure-dialog');

String _text(WidgetTester tester, Key key) {
  final widget = tester.widget<Text>(find.byKey(key));
  return widget.data ?? widget.textSpan?.toPlainText() ?? '';
}

String? _textOrNull(WidgetTester tester, Key key) {
  if (find.byKey(key).evaluate().isEmpty) return null;
  return _text(tester, key);
}

/// A release or dev AppInfo matching the controller under test.
Future<void> _pumpHome(
  WidgetTester tester, {
  required S103Library library,
  required FakeAudioBackend backend,
  required UpdateController? updateController,
  AppInfo appInfo = _releaseInfo,
  ExternalUrlOpener? openUrl,
  UpdateClock? clock,
}) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: HomeShell(
        storeFactory: () async => library.store,
        prefsStore: library.prefs(),
        audioBackend: backend,
        playbackRandom: Random(7),
        updateController: updateController,
        appInfo: appInfo,
        openExternalUrl: openUrl,
        updateClock: clock,
      ),
    ),
  );
  await pumpUntil(
    tester,
    () => find.byKey(const Key('nav-settings')).evaluate().isNotEmpty,
    reason: 'HomeShell loads the library',
  );
}

Future<void> _openSettings(WidgetTester tester) async {
  if (find.byKey(const Key('settings-page')).evaluate().isNotEmpty) return;
  await tester.tap(find.byKey(const Key('nav-settings')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('settings-page')).evaluate().isNotEmpty,
    reason: 'settings opens',
  );
}

Future<void> _revealAbout(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('about-update-card')));
  await tester.pump();
}

/// Leaves and re-enters Settings. A fresh SettingsPage resets the local
/// manual-cooldown display while the core remains authoritative.
Future<void> _reopenSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('nav-all-songs')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('settings-page')).evaluate().isEmpty,
    reason: 'leave settings',
  );
  await tester.tap(find.byKey(const Key('nav-settings')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('settings-page')).evaluate().isNotEmpty,
    reason: 'reopen settings',
  );
  await _revealAbout(tester);
}

OutlinedButton _checkButton(WidgetTester tester) =>
    tester.widget<OutlinedButton>(find.byKey(_checkNowKey));

Future<void> _runManualCheck(
  WidgetTester tester,
  UpdateController controller,
  FakeUpdateTransport transport, {
  required UpdateStatus expected,
  required int expectedCalls,
  String? reason,
}) async {
  await _revealAbout(tester);
  await tester.ensureVisible(find.byKey(_checkNowKey));
  await tester.pump();
  expect(
    _checkButton(tester).onPressed,
    isNotNull,
    reason: 'check button must be enabled${reason == null ? '' : ': $reason'}',
  );
  await tester.tap(find.byKey(_checkNowKey));
  await pumpUntil(
    tester,
    () =>
        !controller.checking &&
        controller.status == expected &&
        transport.calls == expectedCalls,
    reason: reason ?? 'manual check settles as $expected',
  );
  await tester.pump();
}

Future<void> _dismissApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'first-run disclosure appears before any automatic request; Esc chooses manual only',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final clock = FakeUpdateClock(DateTime.utc(2026, 12, 28, 4));
      final prefs = FakeUpdatePrefsStore();
      final delayer = FakeUpdateDelayer();
      final transport = FakeUpdateTransport(
        (call, url) async => releaseResponse(tag: 'v1.0.0'),
      );
      UpdateController? controller;
      try {
        controller = await openFakeUpdateController(
          transport: transport,
          prefs: prefs,
          clock: clock,
          delayer: delayer,
        );
        await _pumpHome(
          tester,
          library: library,
          backend: backend,
          updateController: controller,
          clock: clock.call,
        );
        await pumpUntil(
          tester,
          () => find.byKey(_disclosureKey).evaluate().isNotEmpty,
          reason: 'first-run disclosure shows',
        );
        expect(transport.calls, 0, reason: 'no request before disclosure');
        expect(delayer.requested, isEmpty, reason: 'nothing scheduled yet');
        expect(
          tester
              .widget<Checkbox>(
                find.byKey(const Key('update-disclosure-checkbox')),
              )
              .value,
          isTrue,
          reason: 'automatic checks are enabled by default',
        );
        for (final fragment in <String>[
          'GitHub Releases API',
          '约 15 秒',
          '24 小时',
          'User-Agent',
          '不会发送曲库',
          'IP',
        ]) {
          expect(
            find.textContaining(fragment),
            findsWidgets,
            reason: 'disclosure mentions $fragment',
          );
        }
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpUntil(
          tester,
          () => find.byKey(_disclosureKey).evaluate().isEmpty,
          reason: 'Esc closes the disclosure',
        );
        await pumpUntil(
          tester,
          () => controller!.disclosureSeen,
          reason: 'disclosure is recorded',
        );
        expect(controller.autoCheckEnabled, isFalse);
        await controller.flush();
        expect(
          delayer.requested,
          isEmpty,
          reason: 'manual-only schedules nothing',
        );
        await Future<void>.delayed(const Duration(milliseconds: 350));
        await tester.pump();
        expect(transport.calls, 0, reason: 'no automatic request after 15 s');
        expect(controller.state.status, UpdateStatus.autoCheckDisabled);
        expect(find.byKey(_noticeKey), findsNothing);
      } finally {
        await _dismissApp(tester);
        controller?.dispose();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'unchecking the disclosure checkbox and confirming also schedules nothing',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final clock = FakeUpdateClock(DateTime.utc(2026, 12, 28, 4));
      final prefs = FakeUpdatePrefsStore();
      final delayer = FakeUpdateDelayer();
      final transport = FakeUpdateTransport(
        (call, url) async => releaseResponse(tag: 'v1.0.0'),
      );
      UpdateController? controller;
      try {
        controller = await openFakeUpdateController(
          transport: transport,
          prefs: prefs,
          clock: clock,
          delayer: delayer,
        );
        await _pumpHome(
          tester,
          library: library,
          backend: backend,
          updateController: controller,
          clock: clock.call,
        );
        await pumpUntil(
          tester,
          () => find.byKey(_disclosureKey).evaluate().isNotEmpty,
          reason: 'first-run disclosure shows',
        );
        await tester.tap(find.byKey(const Key('update-disclosure-checkbox')));
        await tester.pump();
        expect(
          tester
              .widget<Checkbox>(
                find.byKey(const Key('update-disclosure-checkbox')),
              )
              .value,
          isFalse,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('update-disclosure-confirm')),
            matching: find.text('确认（仅手动检查）'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('update-disclosure-confirm')));
        await pumpUntil(
          tester,
          () => find.byKey(_disclosureKey).evaluate().isEmpty,
          reason: 'confirm closes the disclosure',
        );
        await pumpUntil(tester, () => controller!.disclosureSeen);
        expect(controller.autoCheckEnabled, isFalse);
        await controller.flush();
        expect(delayer.requested, isEmpty);
        expect(transport.calls, 0);
        await Future<void>.delayed(const Duration(milliseconds: 350));
        await tester.pump();
        expect(transport.calls, 0, reason: 'manual-only never auto-requests');
      } finally {
        await _dismissApp(tester);
        controller?.dispose();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'confirming the checked disclosure schedules exactly one auto check when the delay completes',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final clock = FakeUpdateClock(DateTime.utc(2026, 12, 28, 4));
      final prefs = FakeUpdatePrefsStore();
      final delayer = FakeUpdateDelayer();
      final transport = FakeUpdateTransport(
        (call, url) async => releaseResponse(tag: 'v1.0.0'),
      );
      UpdateController? controller;
      try {
        controller = await openFakeUpdateController(
          transport: transport,
          prefs: prefs,
          clock: clock,
          delayer: delayer,
        );
        await _pumpHome(
          tester,
          library: library,
          backend: backend,
          updateController: controller,
          clock: clock.call,
        );
        await pumpUntil(
          tester,
          () => find.byKey(_disclosureKey).evaluate().isNotEmpty,
          reason: 'first-run disclosure shows',
        );
        await tester.tap(find.byKey(const Key('update-disclosure-confirm')));
        await pumpUntil(
          tester,
          () => find.byKey(_disclosureKey).evaluate().isEmpty,
          reason: 'confirm closes the disclosure',
        );
        await pumpUntil(tester, () => controller!.disclosureSeen);
        expect(controller.autoCheckEnabled, isTrue);
        await pumpUntil(
          tester,
          () => delayer.pendingCount == 1,
          reason: 'startup auto check is scheduled after confirmation',
        );
        expect(transport.calls, 0, reason: 'delay has not elapsed yet');
        expect(delayer.requested, <Duration>[UpdatePolicy.startupDelay]);
        delayer.completeNext();
        await pumpUntil(
          tester,
          () =>
              transport.calls == 1 &&
              !controller!.checking &&
              controller.status == UpdateStatus.upToDate,
          reason: 'exactly one automatic request after the delay',
        );
        expect(transport.urls, <String>[UpdatePolicy.apiUrl]);
        expect(transport.timeouts, <Duration>[UpdatePolicy.requestTimeout]);
        await tester.pump();
        expect(find.byKey(_noticeKey), findsNothing);
        await controller.flush();
        expect(prefs.decoded()?['disclosureSeen'], isTrue);
        expect(prefs.decoded()?['autoCheckEnabled'], isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 250));
        await tester.pump();
        expect(transport.calls, 1, reason: 'no duplicate automatic request');
      } finally {
        await _dismissApp(tester);
        controller?.dispose();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'auto check shows a once-per-version non-focus snackbar; 查看 opens About and download uses the fixed Releases URL',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final clock = FakeUpdateClock(DateTime.utc(2026, 12, 28, 4));
      final prefs = FakeUpdatePrefsStore();
      final delayer = FakeUpdateDelayer();
      const body = '更新说明：<b>纯文本</b> https://example.invalid/x';
      final opened = <Uri>[];
      final transport = FakeUpdateTransport(
        (call, url) async => releaseResponse(
          tag: 'v1.2.3',
          name: 'v1.2.3 更新标题',
          body: body,
          assets: <String>[windowsAssetFor('1.2.3')],
        ),
      );
      UpdateController? controller;
      UpdateController? restarted;
      try {
        controller = await openFakeUpdateController(
          transport: transport,
          prefs: prefs,
          clock: clock,
          delayer: delayer,
        );
        await controller.markDisclosureSeen(autoCheckEnabled: true);
        await controller.flush();
        await _pumpHome(
          tester,
          library: library,
          backend: backend,
          updateController: controller,
          clock: clock.call,
          openUrl: (url) async {
            opened.add(url);
            return true;
          },
        );
        await pumpUntil(
          tester,
          () => delayer.pendingCount == 1,
          reason: 'startup auto check is scheduled for a confirmed preference',
        );
        expect(transport.calls, 0);
        delayer.completeNext();
        await pumpUntil(
          tester,
          () => find.byKey(_noticeKey).evaluate().isNotEmpty,
          reason: 'update notice SnackBar appears',
        );
        // Let the SnackBar entrance animation finish before hitting its action.
        await tester.pump(const Duration(milliseconds: 350));
        expect(_text(tester, const Key('update-notice-text')), '发现新版本 v1.2.3');
        expect(
          find.descendant(
            of: find.byKey(_noticeKey),
            matching: find.byIcon(Icons.close),
          ),
          findsOneWidget,
          reason: 'the notice can be dismissed',
        );
        expect(opened, isEmpty, reason: 'nothing opens automatically');
        await tester.tap(
          find.descendant(
            of: find.byKey(_noticeKey),
            matching: find.text('查看'),
          ),
        );
        await pumpUntil(
          tester,
          () => find.byKey(const Key('settings-page')).evaluate().isNotEmpty,
          reason: '查看 opens settings',
        );
        await pumpUntil(
          tester,
          () => _textOrNull(tester, _statusKey) == '发现新版本 v1.2.3',
          reason: 'About update card shows the new version inline',
        );
        await tester.pump();
        final cardRect = tester.getRect(
          find.byKey(const Key('about-update-card')),
        );
        expect(cardRect.top, greaterThanOrEqualTo(0));
        expect(cardRect.top, lessThan(900), reason: 'scrolled to About');
        expect(cardRect.bottom, greaterThan(0));
        await pumpUntil(
          tester,
          () => find.byKey(_noticeKey).evaluate().isEmpty,
          reason: 'the notice closes after 查看',
        );
        final notes = _text(tester, const Key('update-release-notes'));
        expect(notes, contains('<b>纯文本</b>'), reason: 'notes stay plain text');
        expect(notes, contains('https://example.invalid/x'));
        expect(find.byKey(const Key('update-download')), findsOneWidget);
        expect(find.byKey(const Key('update-open-releases')), findsNothing);
        expect(opened, isEmpty, reason: 'still nothing opened automatically');
        await tester.tap(find.byKey(const Key('update-download')));
        await tester.pump();
        expect(opened, <Uri>[Uri.parse(UpdatePolicy.releasesPageUrl)]);
        expect(
          opened.single.toString(),
          isNot(contains('example.invalid')),
          reason: 'remote URLs from the release JSON are never followed',
        );
        // Repository button uses the fixed repository URL only.
        await tester.ensureVisible(
          find.byKey(const Key('about-open-repository')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('about-open-repository')));
        await tester.pump();
        expect(opened, <Uri>[
          Uri.parse(UpdatePolicy.releasesPageUrl),
          Uri.parse(AppInfo.repositoryUrl),
        ]);
        // A second check of the same version inside About consumes silently
        // (the core's once-per-version marker is persisted).
        clock.advance(const Duration(seconds: 31));
        await tester.pump();
        await _runManualCheck(
          tester,
          controller,
          transport,
          expected: UpdateStatus.updateAvailable,
          expectedCalls: 2,
          reason: 'repeat manual check keeps updateAvailable',
        );
        expect(controller.lastNotifiedVersion, '1.2.3');
        expect(controller.state.noticePending, isFalse);
        await tester.pump();
        expect(find.byKey(_noticeKey), findsNothing);
        // A later check while another page is open must not re-notify either.
        await tester.tap(find.byKey(const Key('nav-all-songs')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('settings-page')).evaluate().isEmpty,
          reason: 'leave settings for a background check',
        );
        clock.advance(const Duration(seconds: 31));
        await tester.pump();
        final repeatResult = await controller.checkNow();
        expect(repeatResult.requestSent, isTrue);
        expect(repeatResult.state.status, UpdateStatus.updateAvailable);
        await pumpUntil(
          tester,
          () => transport.calls == 3 && !controller!.checking,
          reason: 'repeat check sends one request',
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(_noticeKey), findsNothing);
        expect(controller.state.noticePending, isFalse);
        // Restart: the persisted lastNotifiedVersion suppresses the reminder.
        await controller.flush();
        await _dismissApp(tester);
        controller.dispose();
        controller = null;
        clock.advance(const Duration(hours: 25));
        await tester.pump();
        final delayer2 = FakeUpdateDelayer();
        restarted = await openFakeUpdateController(
          transport: transport,
          prefs: prefs,
          clock: clock,
          delayer: delayer2,
        );
        expect(restarted.disclosureSeen, isTrue);
        expect(restarted.lastNotifiedVersion, '1.2.3');
        await _pumpHome(
          tester,
          library: library,
          backend: backend,
          updateController: restarted,
          clock: clock.call,
          openUrl: (url) async {
            opened.add(url);
            return true;
          },
        );
        expect(find.byKey(_disclosureKey), findsNothing);
        await pumpUntil(
          tester,
          () => delayer2.pendingCount == 1,
          reason: 'restart schedules another auto check after 24 h',
        );
        delayer2.completeNext();
        await pumpUntil(
          tester,
          () =>
              transport.calls == 4 &&
              !restarted!.checking &&
              restarted.lastCheckedAt != null,
          reason: 'restart auto check completes',
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.byKey(_noticeKey),
          findsNothing,
          reason: 'no duplicate reminder after restart',
        );
        expect(restarted.state.noticePending, isFalse);
        expect(restarted.state.status, UpdateStatus.updateAvailable);
      } finally {
        await _dismissApp(tester);
        controller?.dispose();
        restarted?.dispose();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'manual check covers the full status matrix, rate limits and inline errors',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final clock = FakeUpdateClock(DateTime.utc(2026, 12, 28, 4));
      final prefs = FakeUpdatePrefsStore();
      final delayer = FakeUpdateDelayer();
      final transport = FakeUpdateTransport(
        (call, url) async => releaseResponse(tag: 'v1.0.0'),
      );
      UpdateController? controller;
      try {
        controller = await openFakeUpdateController(
          transport: transport,
          prefs: prefs,
          clock: clock,
          delayer: delayer,
        );
        await controller.markDisclosureSeen(autoCheckEnabled: false);
        await controller.flush();
        await _pumpHome(
          tester,
          library: library,
          backend: backend,
          updateController: controller,
          clock: clock.call,
        );
        await _openSettings(tester);
        await _revealAbout(tester);
        expect(_text(tester, _statusKey), '自动检查已关闭');
        expect(find.byKey(const Key('update-auto-off-note')), findsOneWidget);
        expect(delayer.requested, isEmpty);
        expect(transport.calls, 0);

        Future<void> nextCase() async {
          clock.advance(const Duration(seconds: 31));
          await tester.pump();
          await _reopenSettings(tester);
        }

        // upToDate
        transport.handler = (call, url) async =>
            releaseResponse(tag: 'v1.0.0', assets: <String>[]);
        await _runManualCheck(
          tester,
          controller,
          transport,
          expected: UpdateStatus.upToDate,
          expectedCalls: 1,
          reason: 'upToDate',
        );
        expect(_text(tester, _statusKey), '已是最新版本');
        expect(find.byKey(const Key('update-download')), findsNothing);
        expect(find.byKey(const Key('update-open-releases')), findsNothing);
        expect(find.byKey(_noticeKey), findsNothing);

        // updateAvailable (consumed silently while About is open)
        await nextCase();
        transport.handler = (call, url) async => releaseResponse(
          tag: 'v1.2.3',
          name: 'v1.2.3 更新标题',
          body: '更新说明：<b>纯文本</b> https://example.invalid/x',
          assets: <String>[windowsAssetFor('1.2.3')],
        );
        await _runManualCheck(
          tester,
          controller,
          transport,
          expected: UpdateStatus.updateAvailable,
          expectedCalls: 2,
          reason: 'updateAvailable',
        );
        expect(_text(tester, _statusKey), '发现新版本 v1.2.3');
        expect(
          _text(tester, const Key('update-release-notes')),
          contains('<b>纯文本</b>'),
        );
        expect(find.byKey(const Key('update-download')), findsOneWidget);
        expect(find.byKey(const Key('update-open-releases')), findsNothing);
        expect(find.byKey(_noticeKey), findsNothing);
        expect(controller.lastNotifiedVersion, '1.2.3');
        expect(controller.state.noticePending, isFalse);

        // currentNewer
        await nextCase();
        transport.handler = (call, url) async =>
            releaseResponse(tag: 'v0.9.0', assets: <String>[]);
        await _runManualCheck(
          tester,
          controller,
          transport,
          expected: UpdateStatus.currentNewer,
          expectedCalls: 3,
          reason: 'currentNewer',
        );
        expect(_text(tester, _statusKey), '当前版本较新');
        expect(find.byKey(const Key('update-download')), findsNothing);

        // noRelease (404)
        await nextCase();
        transport.handler = (call, url) async => jsonResponse(<String, Object?>{
          'message': 'Not Found',
        }, statusCode: 404);
        await _runManualCheck(
          tester,
          controller,
          transport,
          expected: UpdateStatus.noRelease,
          expectedCalls: 4,
          reason: 'noRelease',
        );
        expect(_text(tester, _statusKey), '暂无正式发布');
        expect(find.byKey(const Key('update-open-releases')), findsOneWidget);

        // noAsset
        await nextCase();
        transport.handler = (call, url) async => releaseResponse(
          tag: 'v1.2.3',
          assets: <String>[windowsAssetFor('1.2.4')],
        );
        await _runManualCheck(
          tester,
          controller,
          transport,
          expected: UpdateStatus.noAsset,
          expectedCalls: 5,
          reason: 'noAsset',
        );
        expect(_text(tester, _statusKey), '本平台暂无安装包');
        expect(
          _text(tester, const Key('update-status-detail')),
          contains('v1.2.3'),
        );
        expect(find.byKey(const Key('update-open-releases')), findsOneWidget);

        // failed (500 retried once by the core)
        await nextCase();
        transport.handler = (call, url) async =>
            jsonResponse(<String, Object?>{'message': 'boom'}, statusCode: 500);
        await _runManualCheck(
          tester,
          controller,
          transport,
          expected: UpdateStatus.failed,
          expectedCalls: 7,
          reason: 'failed after retry',
        );
        expect(_text(tester, _statusKey), '上次检查失败');
        expect(
          _text(tester, const Key('update-status-detail')),
          contains('5xx'),
        );
        expect(find.byKey(const Key('update-open-releases')), findsOneWidget);
        expect(find.byKey(_noticeKey), findsNothing);
        expect(controller.state.lastAutoCheckFailed, isFalse);

        // rateLimited (429 + Retry-After); manual stays possible after cooldown
        await nextCase();
        transport.handler = (call, url) async => jsonResponse(
          <String, Object?>{'message': 'rate limited'},
          statusCode: 429,
          headers: <String, String>{'retry-after': '90'},
        );
        await _runManualCheck(
          tester,
          controller,
          transport,
          expected: UpdateStatus.rateLimited,
          expectedCalls: 8,
          reason: '429 rate limited',
        );
        expect(_text(tester, _statusKey), '被 GitHub 限流');
        expect(
          _text(tester, const Key('update-status-detail')),
          contains('Retry-After'),
        );
        expect(
          _text(tester, const Key('update-status-detail')),
          contains('自动检查已暂停'),
        );
        expect(find.byKey(const Key('update-open-releases')), findsOneWidget);
        expect(find.byKey(_noticeKey), findsNothing);
        expect(controller.rateLimitedActive, isTrue);
        await nextCase();
        expect(
          controller.rateLimitedActive,
          isTrue,
          reason: 'still inside the 90 s pause',
        );
        transport.handler = (call, url) async =>
            releaseResponse(tag: 'v1.0.0', assets: <String>[]);
        await _runManualCheck(
          tester,
          controller,
          transport,
          expected: UpdateStatus.upToDate,
          expectedCalls: 9,
          reason: 'manual check during rate-limit pause after cooldown',
        );
        expect(_text(tester, _statusKey), '已是最新版本');

        // rateLimited (403 + Retry-After) then recover manually again
        await nextCase();
        transport.handler = (call, url) async => jsonResponse(
          <String, Object?>{'message': 'forbidden'},
          statusCode: 403,
          headers: <String, String>{'retry-after': '120'},
        );
        await _runManualCheck(
          tester,
          controller,
          transport,
          expected: UpdateStatus.rateLimited,
          expectedCalls: 10,
          reason: '403 rate limited',
        );
        expect(_text(tester, _statusKey), '被 GitHub 限流');
        await nextCase();
        transport.handler = (call, url) async =>
            releaseResponse(tag: 'v1.0.0', assets: <String>[]);
        await _runManualCheck(
          tester,
          controller,
          transport,
          expected: UpdateStatus.upToDate,
          expectedCalls: 11,
          reason: 'manual check during 403 pause after cooldown',
        );
        expect(_text(tester, _statusKey), '已是最新版本');
        expect(find.byKey(_noticeKey), findsNothing);
      } finally {
        await _dismissApp(tester);
        controller?.dispose();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'checking and cooldown disable the button; a skipped cooldown shows 请稍候 N 秒',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final clock = FakeUpdateClock(DateTime.utc(2026, 12, 28, 4));
      final prefs = FakeUpdatePrefsStore();
      final delayer = FakeUpdateDelayer();
      final gate = Completer<UpdateHttpResponse>();
      final transport = FakeUpdateTransport((call, url) async {
        if (call == 1) return gate.future;
        return releaseResponse(tag: 'v1.0.0', assets: <String>[]);
      });
      UpdateController? controller;
      try {
        controller = await openFakeUpdateController(
          transport: transport,
          prefs: prefs,
          clock: clock,
          delayer: delayer,
        );
        await controller.markDisclosureSeen(autoCheckEnabled: false);
        await controller.flush();
        await _pumpHome(
          tester,
          library: library,
          backend: backend,
          updateController: controller,
          clock: clock.call,
        );
        await _openSettings(tester);
        await _revealAbout(tester);
        await tester.ensureVisible(find.byKey(_checkNowKey));
        await tester.pump();
        await tester.tap(find.byKey(_checkNowKey));
        await pumpUntil(
          tester,
          () => controller!.checking,
          reason: 'manual check starts',
        );
        expect(_checkButton(tester).onPressed, isNull);
        expect(
          find.descendant(
            of: find.byKey(_checkNowKey),
            matching: find.text('检查中…'),
          ),
          findsOneWidget,
        );
        gate.complete(releaseResponse(tag: 'v1.0.0', assets: <String>[]));
        await pumpUntil(
          tester,
          () =>
              !controller!.checking &&
              controller.status == UpdateStatus.upToDate &&
              transport.calls == 1,
          reason: 'manual check completes',
        );
        await tester.pump();
        expect(
          _checkButton(tester).onPressed,
          isNull,
          reason: 'cooldown disables the button',
        );
        expect(find.byKey(const Key('update-cooldown-hint')), findsOneWidget);
        expect(
          _text(tester, const Key('update-cooldown-hint')),
          contains('请稍候'),
        );
        // Recreate the page while the core cooldown is still active: the new
        // page has no local cooldown, so the core skips the request and the UI
        // shows the skipped cooldown as 请稍候 N 秒.
        await _reopenSettings(tester);
        expect(_checkButton(tester).onPressed, isNotNull);
        await tester.tap(find.byKey(_checkNowKey));
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('update-cooldown-hint'))
                  .evaluate()
                  .isNotEmpty &&
              _checkButton(tester).onPressed == null,
          reason: 'core cooldown skip is shown inline',
        );
        expect(transport.calls, 1, reason: 'cooldown skip sends no request');
        expect(
          _text(tester, const Key('update-cooldown-hint')),
          contains('请稍候'),
        );
        expect(_text(tester, _statusKey), '已是最新版本');
        // Advance the shared clock and let the 1 s ticker clear the cooldown.
        clock.advance(const Duration(seconds: 31));
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        await tester.pump();
        await pumpUntil(
          tester,
          () => _checkButton(tester).onPressed != null,
          reason: 'cooldown ends',
        );
        expect(find.byKey(const Key('update-cooldown-hint')), findsNothing);
        await tester.tap(find.byKey(_checkNowKey));
        await pumpUntil(
          tester,
          () => transport.calls == 2 && !controller!.checking,
          reason: 'manual check works after cooldown',
        );
        expect(controller.status, UpdateStatus.upToDate);
      } finally {
        if (!gate.isCompleted) {
          gate.complete(releaseResponse(tag: 'v1.0.0', assets: <String>[]));
        }
        await _dismissApp(tester);
        controller?.dispose();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'automatic failure never notifies but records last auto check failure on the card',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final clock = FakeUpdateClock(DateTime.utc(2026, 12, 28, 4));
      final prefs = FakeUpdatePrefsStore();
      final delayer = FakeUpdateDelayer();
      final transport = FakeUpdateTransport(
        (call, url) async =>
            jsonResponse(<String, Object?>{'message': 'boom'}, statusCode: 500),
      );
      UpdateController? controller;
      try {
        controller = await openFakeUpdateController(
          transport: transport,
          prefs: prefs,
          clock: clock,
          delayer: delayer,
        );
        await controller.markDisclosureSeen(autoCheckEnabled: true);
        await controller.flush();
        await _pumpHome(
          tester,
          library: library,
          backend: backend,
          updateController: controller,
          clock: clock.call,
        );
        await pumpUntil(tester, () => delayer.pendingCount == 1);
        expect(transport.calls, 0);
        delayer.completeNext();
        await pumpUntil(
          tester,
          () =>
              transport.calls == 2 &&
              !controller!.checking &&
              controller.lastAutoCheckFailed &&
              controller.lastCheckedAt != null,
          reason: 'auto check fails after one retry',
        );
        await tester.pump();
        expect(
          find.byKey(_noticeKey),
          findsNothing,
          reason: 'automatic failure never shows a SnackBar',
        );
        await _openSettings(tester);
        await _revealAbout(tester);
        expect(find.byKey(const Key('update-auto-failed')), findsOneWidget);
        expect(_text(tester, const Key('update-auto-failed')), '上次自动检查未成功');
        expect(_text(tester, _statusKey), '上次检查失败');
        expect(
          _text(tester, const Key('update-status-detail')),
          contains('5xx'),
        );
        expect(find.byKey(const Key('update-open-releases')), findsOneWidget);
        expect(find.byKey(_checkNowKey), findsOneWidget);
        final lastChecked = _text(tester, const Key('update-last-checked'));
        expect(lastChecked, startsWith('上次检查：'));
        expect(lastChecked, isNot(contains('尚未检查')));
        expect(find.byKey(_noticeKey), findsNothing);
      } finally {
        await _dismissApp(tester);
        controller?.dispose();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'auto check switch persists off across a controller rebuild and stops scheduling',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final clock = FakeUpdateClock(DateTime.utc(2026, 12, 28, 4));
      final prefs = FakeUpdatePrefsStore();
      final transport = FakeUpdateTransport(
        (call, url) async => releaseResponse(tag: 'v1.0.0', assets: <String>[]),
      );
      final controllers = <UpdateController>[];
      try {
        final delayer = FakeUpdateDelayer();
        final controller = await openFakeUpdateController(
          transport: transport,
          prefs: prefs,
          clock: clock,
          delayer: delayer,
        );
        controllers.add(controller);
        await controller.markDisclosureSeen(autoCheckEnabled: true);
        await controller.flush();
        await _pumpHome(
          tester,
          library: library,
          backend: backend,
          updateController: controller,
          clock: clock.call,
        );
        await pumpUntil(tester, () => delayer.pendingCount == 1);
        await _openSettings(tester);
        await _revealAbout(tester);
        expect(
          tester
              .widget<Switch>(find.byKey(const Key('update-auto-switch')))
              .value,
          isTrue,
        );
        await tester.tap(find.byKey(const Key('update-auto-switch')));
        await pumpUntil(tester, () => !controller.autoCheckEnabled);
        await tester.pump();
        expect(
          tester
              .widget<Switch>(find.byKey(const Key('update-auto-switch')))
              .value,
          isFalse,
        );
        expect(find.byKey(const Key('update-auto-off-note')), findsOneWidget);
        await controller.flush();
        expect(prefs.decoded()?['autoCheckEnabled'], isFalse);
        // A pending startup delay that fires after disabling must not request.
        delayer.completeNext();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await tester.pump();
        expect(transport.calls, 0);
        // Rebuild the controller from the same persisted store.
        await _dismissApp(tester);
        controller.dispose();
        final delayer2 = FakeUpdateDelayer();
        final controller2 = await openFakeUpdateController(
          transport: transport,
          prefs: prefs,
          clock: clock,
          delayer: delayer2,
        );
        controllers.add(controller2);
        expect(controller2.disclosureSeen, isTrue);
        expect(controller2.autoCheckEnabled, isFalse);
        await _pumpHome(
          tester,
          library: library,
          backend: backend,
          updateController: controller2,
          clock: clock.call,
        );
        expect(find.byKey(_disclosureKey), findsNothing);
        await Future<void>.delayed(const Duration(milliseconds: 250));
        await tester.pump();
        expect(
          delayer2.requested,
          isEmpty,
          reason: 'disabled auto check is not scheduled',
        );
        expect(transport.calls, 0);
        await _openSettings(tester);
        await _revealAbout(tester);
        expect(
          tester
              .widget<Switch>(find.byKey(const Key('update-auto-switch')))
              .value,
          isFalse,
        );
        // Turning it back on persists as well.
        await tester.tap(find.byKey(const Key('update-auto-switch')));
        await pumpUntil(tester, () => controller2.autoCheckEnabled);
        await controller2.flush();
        expect(prefs.decoded()?['autoCheckEnabled'], isTrue);
        await _dismissApp(tester);
        controller2.dispose();
        final delayer3 = FakeUpdateDelayer();
        final controller3 = await openFakeUpdateController(
          transport: transport,
          prefs: prefs,
          clock: clock,
          delayer: delayer3,
        );
        controllers.add(controller3);
        expect(controller3.disclosureSeen, isTrue);
        expect(controller3.autoCheckEnabled, isTrue);
      } finally {
        await _dismissApp(tester);
        for (final controller in controllers) {
          controller.dispose();
        }
        await library.dispose();
      }
    },
  );

  testWidgets(
    'dev build shows 开发构建, never discloses or auto-checks, but manual checks work silently',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final clock = FakeUpdateClock(DateTime.utc(2026, 12, 28, 4));
      final prefs = FakeUpdatePrefsStore();
      final delayer = FakeUpdateDelayer();
      final transport = FakeUpdateTransport(
        (call, url) async => releaseResponse(
          tag: 'v1.2.3',
          assets: <String>[windowsAssetFor('1.2.3')],
        ),
      );
      UpdateController? controller;
      try {
        controller = await openFakeUpdateController(
          transport: transport,
          prefs: prefs,
          clock: clock,
          delayer: delayer,
          currentVersion: '0.4.0',
          isDevBuild: true,
        );
        await _pumpHome(
          tester,
          library: library,
          backend: backend,
          updateController: controller,
          appInfo: _devInfo,
          clock: clock.call,
        );
        expect(find.byKey(_disclosureKey), findsNothing);
        await Future<void>.delayed(const Duration(milliseconds: 250));
        await tester.pump();
        expect(
          delayer.requested,
          isEmpty,
          reason: 'dev build schedules nothing',
        );
        expect(transport.calls, 0, reason: 'dev build never auto-checks');
        await _openSettings(tester);
        await _revealAbout(tester);
        expect(_text(tester, const Key('about-version')), contains('开发构建'));
        expect(find.byKey(const Key('update-dev-badge')), findsOneWidget);
        expect(
          _text(tester, const Key('update-current-version')),
          contains('v0.4.0'),
        );
        expect(
          _text(tester, const Key('update-current-version')),
          contains('Windows x64'),
        );
        expect(_text(tester, _statusKey), '开发构建');
        expect(
          tester
              .widget<Switch>(find.byKey(const Key('update-auto-switch')))
              .onChanged,
          isNull,
          reason: 'the auto switch is disabled for dev builds',
        );
        expect(_checkButton(tester).onPressed, isNotNull);
        await _runManualCheck(
          tester,
          controller,
          transport,
          expected: UpdateStatus.updateAvailable,
          expectedCalls: 1,
          reason: 'dev build manual check',
        );
        expect(_text(tester, _statusKey), '发现新版本 v1.2.3');
        expect(find.byKey(const Key('update-download')), findsOneWidget);
        await tester.pump();
        expect(
          find.byKey(_noticeKey),
          findsNothing,
          reason: 'dev builds never notify',
        );
        expect(controller.lastNotifiedVersion, isNull);
        expect(controller.state.noticePending, isFalse);
        expect(controller.lastAutoCheckAt, isNull);
        await Future<void>.delayed(const Duration(milliseconds: 250));
        await tester.pump();
        expect(delayer.requested, isEmpty);
        expect(transport.calls, 1);
      } finally {
        await _dismissApp(tester);
        controller?.dispose();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'without an update controller no disclosure appears; About still shows identity, declarations and fixed repository link',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 2);
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final opened = <Uri>[];
      try {
        await _pumpHome(
          tester,
          library: library,
          backend: backend,
          updateController: null,
          openUrl: (url) async {
            opened.add(url);
            return true;
          },
        );
        expect(find.byKey(_disclosureKey), findsNothing);
        expect(opened, isEmpty);
        await _openSettings(tester);
        await _revealAbout(tester);
        expect(_text(tester, const Key('about-app-name')), 'personal-music');
        expect(_text(tester, const Key('about-version')), contains('v1.0.0'));
        expect(
          _text(tester, const Key('about-build-platform')),
          contains('Windows x64'),
        );
        expect(find.byKey(const Key('update-disabled-notice')), findsOneWidget);
        expect(
          _text(tester, const Key('update-disabled-notice')),
          contains('更新检查未启用'),
        );
        expect(find.byKey(const Key('update-auto-switch')), findsNothing);
        expect(find.byKey(_checkNowKey), findsNothing);
        expect(find.byKey(const Key('update-download')), findsNothing);
        expect(opened, isEmpty, reason: 'About never opens URLs on its own');

        const fragments = <String, List<String>>{
          'learning': <String>['学习声明', '学习、自用和技术实践', 'MIT'],
          'disclaimer': <String>['免责声明', '按“现状”提供', '听力'],
          'privacy': <String>['隐私说明', 'GitHub Releases API', '不发送'],
          'licenses': <String>['开源许可与第三方声明', 'MIT License', 'FFmpeg'],
        };
        for (final document in legalDocuments) {
          final openKey = Key('legal-open-${document.id}');
          await tester.ensureVisible(find.byKey(openKey));
          await tester.pump();
          await tester.tap(find.byKey(openKey));
          await pumpUntil(
            tester,
            () =>
                find
                    .byKey(Key('legal-page-${document.id}'))
                    .evaluate()
                    .isNotEmpty &&
                (_textOrNull(tester, Key('legal-content-${document.id}')) ?? '')
                    .isNotEmpty,
            reason: '${document.id} document opens offline',
          );
          expect(
            _text(tester, Key('legal-title-${document.id}')),
            document.title,
          );
          final content = _text(tester, Key('legal-content-${document.id}'));
          for (final fragment in fragments[document.id]!) {
            expect(
              content,
              contains(fragment),
              reason: '${document.id} contains $fragment',
            );
          }
          expect(opened, isEmpty, reason: 'opening documents never opens URLs');

          if (document.id == 'licenses') {
            // Open the complete THIRD_PARTY_NOTICES.md offline from the
            // licenses page and verify focus returns to the related button.
            final relatedKey = const Key('legal-open-third-party');
            await tester.ensureVisible(find.byKey(relatedKey));
            await tester.pump();
            await tester.tap(find.byKey(relatedKey));
            await pumpUntil(
              tester,
              () =>
                  find
                      .byKey(const Key('legal-page-third-party'))
                      .evaluate()
                      .isNotEmpty &&
                  (_textOrNull(
                            tester,
                            const Key('legal-content-third-party'),
                          ) ??
                          '')
                      .isNotEmpty,
              reason: 'THIRD_PARTY_NOTICES opens offline',
            );
            final thirdParty = _text(
              tester,
              const Key('legal-content-third-party'),
            );
            expect(thirdParty, contains('THIRD_PARTY_NOTICES'));
            expect(thirdParty, contains('Dart 组件'));
            expect(thirdParty, contains('Rust'));
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await pumpUntil(
              tester,
              () => find
                  .byKey(const Key('legal-page-third-party'))
                  .evaluate()
                  .isEmpty,
              reason: 'Esc closes THIRD_PARTY_NOTICES',
            );
            await pumpUntil(tester, () {
              final finder = find.byKey(relatedKey);
              if (finder.evaluate().isEmpty) return false;
              return tester
                      .widget<OutlinedButton>(finder)
                      .focusNode
                      ?.hasFocus ??
                  false;
            }, reason: 'focus returns to the third-party trigger');
            expect(
              find.byKey(const Key('legal-page-licenses')),
              findsOneWidget,
            );
            await tester.tap(find.byKey(const Key('legal-close-licenses')));
          } else if (document.id == 'learning' || document.id == 'privacy') {
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          } else {
            await tester.tap(find.byKey(Key('legal-close-${document.id}')));
          }
          await pumpUntil(
            tester,
            () =>
                find.byKey(Key('legal-page-${document.id}')).evaluate().isEmpty,
            reason: '${document.id} document closes',
          );
          await pumpUntil(tester, () {
            final finder = find.byKey(openKey);
            if (finder.evaluate().isEmpty) return false;
            return tester.widget<OutlinedButton>(finder).focusNode?.hasFocus ??
                false;
          }, reason: 'focus returns to the ${document.id} trigger');
        }
        expect(opened, isEmpty);
        // Repository link opens only the fixed repository URL, on click.
        await tester.ensureVisible(
          find.byKey(const Key('about-open-repository')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('about-open-repository')));
        await tester.pump();
        expect(opened, <Uri>[Uri.parse(AppInfo.repositoryUrl)]);
        expect(find.byKey(const Key('legal-page-learning')), findsNothing);
      } finally {
        await _dismissApp(tester);
        await library.dispose();
      }
    },
  );
}
