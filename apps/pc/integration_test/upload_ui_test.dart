import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/home_shell.dart';
import 'package:personal_music_pc/upload/upload_ui_helpers.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/s1_02_fixture.dart' show pumpUntil;
import 'support/s1_03_support.dart' show FakeAudioBackend;
import 'support/upload_ui_support.dart';

String _text(WidgetTester tester, Key key) {
  final widget = tester.widget<Text>(find.byKey(key));
  return widget.data ?? widget.textSpan?.toPlainText() ?? '';
}

String _pathText(WidgetTester tester) => tester
    .widget<SelectableText>(find.byKey(const Key('upload-dir-path')))
    .data!;

OutlinedButton _outlined(WidgetTester tester, Key key) =>
    tester.widget<OutlinedButton>(find.byKey(key));

const String testExpiredSha =
    'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc';

OutlinedButton _outlinedButton(WidgetTester tester, String taskId) =>
    tester.widget<OutlinedButton>(
      find.byKey(ValueKey<String>('upload-task-action-$taskId')),
    );

String _actionText(WidgetTester tester, String taskId) => tester
    .widget<Text>(
      find.descendant(
        of: find.byKey(ValueKey<String>('upload-task-action-$taskId')),
        matching: find.byType(Text),
      ),
    )
    .data!;

String _tasksLabel(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(
        of: find.byKey(const Key('upload-tasks-open')),
        matching: find.byType(Text),
      ),
    )
    .data!;

Future<void> _waitFor(
  WidgetTester tester,
  Future<bool> Function() condition, {
  String? reason,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (await condition()) return;
    await tester.pump(const Duration(milliseconds: 80));
  }
  fail('Timed out waiting${reason == null ? '' : ': $reason'}');
}

Future<void> _waitTaskState(
  WidgetTester tester,
  LibraryStore store,
  String taskId,
  UploadTaskState state,
) async {
  await _waitFor(
    tester,
    () async => (await store.getUploadTask(taskId))?.state == state,
    reason: 'task $taskId becomes ${state.name}',
  );
}

Future<void> _tapKey(WidgetTester tester, Key key) async {
  final finder = find.byKey(key);
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

Future<void> _pumpHome(
  WidgetTester tester,
  UploadUiFixture fixture, {
  UploadPlatform? uploadPlatform,
  UploadService? uploadService,
  UploadWriteProbe? uploadWriteProbe,
  UploadDirectoryPicker? pickUploadDirectory,
  UploadFolderOpener? openUploadFolder,
  AudioMetadataReader? metadataReader,
  UploadRootRescanner? rescanUploadRoot,
}) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: HomeShell(
        storeFactory: () async => fixture.store,
        prefsStore: fixture.prefs(),
        audioBackend: FakeAudioBackend(),
        playbackRandom: Random(7),
        metadataReader: metadataReader ?? uploadUiTestMetadata,
        uploadPlatform: uploadPlatform,
        uploadService: uploadService,
        uploadWriteProbe: uploadWriteProbe ?? fixture.probe.call,
        pickUploadDirectory: pickUploadDirectory,
        openUploadFolder: openUploadFolder,
        rescanUploadRoot: rescanUploadRoot,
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
  await pumpUntil(
    tester,
    () =>
        find.byKey(const Key('upload-dir-path')).evaluate().isNotEmpty ||
        find.byKey(const Key('upload-unavailable')).evaluate().isNotEmpty ||
        find.byKey(const Key('upload-dir-resolve-error')).evaluate().isNotEmpty,
    reason: 'upload section renders',
  );
}

Future<void> _openTasksDialog(WidgetTester tester, {int? expectedCount}) async {
  await pumpUntil(
    tester,
    () => expectedCount == null
        ? _tasksLabel(tester).startsWith('查看上传任务')
        : _tasksLabel(tester) == '查看上传任务 ($expectedCount)',
    reason: 'task count shows $expectedCount',
  );
  await _tapKey(tester, const Key('upload-tasks-open'));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('upload-tasks-dialog')).evaluate().isNotEmpty,
    reason: 'task dialog opens',
  );
}

Future<void> _closeTasksDialog(WidgetTester tester) async {
  await _tapKey(tester, const Key('upload-tasks-done'));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('upload-tasks-dialog')).evaluate().isEmpty,
    reason: 'task dialog closes',
  );
}

class ControlledRecoveryService extends UploadService {
  ControlledRecoveryService({
    required super.store,
    required super.platform,
    required super.metadataReader,
    this.failFirst = false,
    this.failCleanupFirst = false,
  });

  final bool failFirst;
  final bool failCleanupFirst;
  int recoverCalls = 0;
  int cleanupCalls = 0;
  int abortCalls = 0;
  bool failAbortOnce = false;
  Completer<void>? gate;
  Completer<void>? abortGate;

  @override
  Future<UploadCleanupSummary> recoverAndCleanup() async {
    recoverCalls++;
    final pending = gate;
    if (pending != null) {
      gate = null;
      await pending.future;
    }
    if (failFirst && recoverCalls == 1) {
      throw const UploadServiceException(500, 'INTERNAL_ERROR', 'boom');
    }
    return UploadCleanupSummary();
  }

  @override
  Future<UploadCleanupSummary> cleanup() async {
    cleanupCalls++;
    if (failCleanupFirst && cleanupCalls == 1) {
      throw const UploadServiceException(500, 'INTERNAL_ERROR', 'cleanup');
    }
    return UploadCleanupSummary();
  }

  @override
  Future<UploadAbortResult> abort(String taskId) async {
    abortCalls++;
    final pending = abortGate;
    if (pending != null) {
      abortGate = null;
      await pending.future;
    }
    if (failAbortOnce && abortCalls == 1) {
      throw const UploadServiceException(
        409,
        'UPLOAD_STATE_CONFLICT',
        'conflict',
      );
    }
    return super.abort(taskId);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'PC9-D no platform: media section says unavailable and existing settings stay usable',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture();
      try {
        await _pumpHome(tester, fixture);
        await _openSettings(tester);
        expect(find.byKey(const Key('upload-section')), findsNothing);
        expect(find.byKey(const Key('upload-unavailable')), findsOneWidget);
        expect(
          _text(tester, const Key('upload-unavailable-text')),
          '上传功能未启用：未配置上传平台与上传服务。',
        );
        expect(find.byKey(const Key('upload-dir-change')), findsNothing);
        expect(find.byKey(const Key('upload-tasks-open')), findsNothing);
        expect(find.byKey(const Key('output-device-section')), findsOneWidget);
        expect(find.byKey(const Key('eq-section')), findsOneWidget);
        expect(find.byKey(const Key('eq-open')), findsOneWidget);
        final mediaTop = tester
            .getTopLeft(find.byKey(const Key('media-library-title')))
            .dy;
        final playbackTop = tester.getTopLeft(find.text('播放与音效')).dy;
        expect(mediaTop, lessThan(playbackTop));
        // Settings page still scrolls to About and EQ triggers work.
        await tester.ensureVisible(find.byKey(const Key('eq-open')));
        await tester.pump();
        expect(find.byKey(const Key('eq-open')), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D default upload dir without roots shows KnownFolder path as not created',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture(withRoot: false);
      try {
        await _pumpHome(tester, fixture, uploadPlatform: fixture.platform);
        await _openSettings(tester);
        final expected = joinUploadDirPath(
          joinUploadDirPath(fixture.knownMusicDir.path, 'personal-music'),
          'Uploads',
        );
        expect(_pathText(tester), expected);
        expect(
          _text(tester, const Key('upload-dir-default-hint')),
          '未创建（首次上传时自动创建）',
        );
        expect(
          _outlined(tester, const Key('upload-dir-open')).onPressed,
          isNull,
        );
        expect(
          _outlined(tester, const Key('upload-dir-change')).onPressed,
          isNotNull,
        );
        expect(Directory(expected).existsSync(), isFalse);
        expect(await fixture.store.listRoots(), isEmpty);
        expect(await fixture.store.getUploadSettings(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D change flow: picker cancel, validation error dialog, insideRoot reuse and focus return',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture();
      try {
        final subDir = p.join(fixture.rootDir.path, 'Uploads', 'Sub Dir');
        final missing = p.join(fixture.temp.path, 'Missing Dir');
        final driveRoot = p.rootPrefix(fixture.temp.path);
        final notADir = File(p.join(fixture.temp.path, 'not-a-dir.txt'));
        await notADir.writeAsString('x');
        final ancestor = fixture.temp.path;
        final picks = <String?>[
          null,
          missing,
          driveRoot,
          notADir.path,
          ancestor,
          subDir,
          subDir,
        ];
        var pickIndex = 0;
        final opened = <String>[];
        await _pumpHome(
          tester,
          fixture,
          uploadPlatform: fixture.platform,
          pickUploadDirectory: () async => picks[pickIndex++],
          openUploadFolder: (path) async => opened.add(path),
        );
        await _openSettings(tester);
        bool changeHasFocus() =>
            _outlined(
              tester,
              const Key('upload-dir-change'),
            ).focusNode?.hasFocus ??
            false;
        await pumpUntil(
          tester,
          () => find.byKey(const Key('upload-dir-path')).evaluate().isNotEmpty,
          reason: 'default dir resolves',
        );
        expect(
          _pathText(tester),
          joinUploadDirPath(fixture.rootDir.path, 'Uploads'),
        );
        // 1) Picker cancel: nothing changes, focus returns to 更改….
        await _tapKey(tester, const Key('upload-dir-change'));
        await tester.pump(const Duration(milliseconds: 80));
        expect(find.byKey(const Key('upload-dir-dialog')), findsNothing);
        await pumpUntil(
          tester,
          changeHasFocus,
          reason: 'focus after picker cancel',
        );
        expect(await fixture.store.getUploadSettings(), isNull);
        expect(fixture.probe.calls, isEmpty);
        // 2) Validation errors: inline in the dialog, no writes.
        final errorCases = <(String, String)>[
          (missing, '目录不存在。'),
          (driveRoot, uploadDirErrorLabel(UploadDirError.diskRoot)),
          (notADir.path, '所选路径不是文件夹。'),
          (ancestor, uploadDirErrorLabel(UploadDirError.ancestorOfRoot)),
        ];
        for (final (path, expectedError) in errorCases) {
          await _tapKey(tester, const Key('upload-dir-change'));
          await pumpUntil(
            tester,
            () => find
                .byKey(const Key('upload-dir-dialog'))
                .evaluate()
                .isNotEmpty,
            reason: 'error dialog opens for $path',
          );
          expect(
            _text(tester, const Key('upload-dir-dialog-title')),
            '无法使用此目录',
          );
          expect(
            tester
                .widget<SelectableText>(
                  find.byKey(const Key('upload-dir-dialog-raw-path')),
                )
                .data,
            path,
          );
          expect(
            _text(tester, const Key('upload-dir-dialog-error')),
            expectedError,
          );
          expect(
            find.byKey(const Key('upload-dir-dialog-confirm')),
            findsNothing,
          );
          expect(fixture.probe.calls, isEmpty);
          expect(await fixture.store.getUploadSettings(), isNull);
          await _tapKey(tester, const Key('upload-dir-dialog-dismiss'));
          await pumpUntil(
            tester,
            () => find.byKey(const Key('upload-dir-dialog')).evaluate().isEmpty,
            reason: 'error dialog closes',
          );
          await pumpUntil(
            tester,
            changeHasFocus,
            reason: 'focus after error dialog',
          );
          expect(await fixture.store.getUploadSettings(), isNull);
          expect((await fixture.store.listRoots()).length, 1);
          expect(
            _pathText(tester),
            joinUploadDirPath(fixture.rootDir.path, 'Uploads'),
          );
        }
        // 3) insideRoot selection: confirmation then save; reuse existing root.
        await _tapKey(tester, const Key('upload-dir-change'));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('upload-dir-dialog')).evaluate().isNotEmpty,
          reason: 'confirm dialog opens',
        );
        expect(
          tester
              .widget<SelectableText>(
                find.byKey(const Key('upload-dir-dialog-path')),
              )
              .data,
          subDir,
        );
        expect(
          _text(tester, const Key('upload-dir-dialog-kind')),
          '将复用已有媒体库文件夹',
        );
        expect(
          _text(tester, const Key('upload-dir-dialog-root')),
          '所属媒体库文件夹：${fixture.root!.path}',
        );
        expect(
          find.byKey(const Key('upload-dir-dialog-warnings')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('upload-dir-dialog-notice')),
            matching: find.text(uploadDirConfirmNotice),
          ),
          findsOneWidget,
        );
        expect(fixture.probe.calls, hasLength(1));
        // Cancelling the confirmation changes nothing and returns focus.
        await _tapKey(tester, const Key('upload-dir-dialog-cancel'));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('upload-dir-dialog')).evaluate().isEmpty,
          reason: 'confirmation cancel closes',
        );
        await pumpUntil(tester, changeHasFocus, reason: 'focus after cancel');
        expect(await fixture.store.getUploadSettings(), isNull);
        expect(fixture.probe.calls, hasLength(1));
        expect(
          _pathText(tester),
          joinUploadDirPath(fixture.rootDir.path, 'Uploads'),
        );
        // Select again and confirm: validate + save probe the directory twice.
        await _tapKey(tester, const Key('upload-dir-change'));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('upload-dir-dialog')).evaluate().isNotEmpty,
          reason: 'confirm dialog reopens',
        );
        expect(fixture.probe.calls, hasLength(2));
        await _tapKey(tester, const Key('upload-dir-dialog-confirm'));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('upload-dir-dialog')).evaluate().isEmpty &&
              find.byKey(const Key('upload-dir-notice')).evaluate().isNotEmpty,
          reason: 'save completes with notice',
        );
        expect(_text(tester, const Key('upload-dir-notice')), '已保存上传目录。');
        final settings = await fixture.store.getUploadSettings();
        expect(settings, isNotNull);
        expect(settings!.rootId, fixture.root!.id);
        expect(settings.relDir, 'Uploads/Sub Dir');
        expect((await fixture.store.listRoots()).length, 1);
        expect(fixture.probe.calls, hasLength(3));
        expect(_pathText(tester), subDir);
        await pumpUntil(tester, changeHasFocus, reason: 'focus after save');
        await tester.pump();
        expect(
          _outlined(tester, const Key('upload-dir-open')).onPressed,
          isNotNull,
        );
        await _tapKey(tester, const Key('upload-dir-open'));
        await _waitFor(
          tester,
          () async => opened.length == 1,
          reason: 'opener called',
        );
        expect(opened, <String>[subDir]);
        expect(await fixture.store.listTracks(), isEmpty);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D newRoot: warnings, save, background rescan, and old task target stays unchanged',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture();
      try {
        final outside = Directory(p.join(fixture.temp.path, 'other', 'Inbox'));
        await outside.create(recursive: true);
        final song = File(p.join(outside.path, 'new song.wav'));
        await song.writeAsBytes(syntheticUploadBytes('new song', length: 512));
        fixture.platform.setDriveKind(outside.path, UploadDriveKind.removable);
        final oldBytes = syntheticUploadBytes('old task', length: 16);
        final oldTask = await seedReceivingTask(
          fixture,
          root: fixture.root!,
          relDir: 'Uploads',
          fileName: 'old task.wav',
          bytes: oldBytes,
          offset: 4,
        );
        final opened = <String>[];
        await _pumpHome(
          tester,
          fixture,
          uploadPlatform: fixture.platform,
          pickUploadDirectory: () async => outside.path,
          openUploadFolder: (path) async => opened.add(path),
        );
        await _waitTaskState(
          tester,
          fixture.store,
          oldTask.id,
          UploadTaskState.receiving,
        );
        await _openSettings(tester);
        await _tapKey(tester, const Key('upload-dir-change'));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('upload-dir-dialog')).evaluate().isNotEmpty,
          reason: 'new root dialog opens',
        );
        expect(
          _text(tester, const Key('upload-dir-dialog-kind')),
          '将新建上传目录（加入媒体库）',
        );
        expect(
          _text(tester, const Key('upload-dir-warning-removable')),
          uploadDirWarningLabel(UploadDirWarning.removable),
        );
        expect(find.byKey(const Key('upload-dir-warning-cloud')), findsNothing);
        await _tapKey(tester, const Key('upload-dir-dialog-confirm'));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('upload-dir-dialog')).evaluate().isEmpty &&
              find.byKey(const Key('upload-dir-notice')).evaluate().isNotEmpty,
          reason: 'new root saved',
        );
        final settings = await fixture.store.getUploadSettings();
        expect(settings, isNotNull);
        expect(settings!.rootId, isNot(fixture.root!.id));
        expect(settings.relDir, '');
        final newRoot = await fixture.store.getRoot(settings.rootId);
        expect(newRoot, isNotNull);
        expect(newRoot!.kind, libraryRootKindUpload);
        expect(
          newRoot.path.toLowerCase(),
          normalizeUploadDirPath(p.normalize(p.absolute(outside.path)))
              .toLowerCase(),
        );
        expect(
          (await fixture.store.listRoots()).map((root) => root.id),
          contains(fixture.root!.id),
        );
        await _waitFor(
          tester,
          () async => (await fixture.store.listTracks()).any(
            (track) => track.relativePath == 'new song.wav',
          ),
          reason: 'background rescan adds the existing song',
        );
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('upload-rescan-result'))
                  .evaluate()
                  .isNotEmpty &&
              find.textContaining('所有歌曲 (1)').evaluate().isNotEmpty,
          reason: 'scan summary and refreshed track count appear',
        );
        expect(
          _text(tester, const Key('upload-rescan-result')),
          '新目录扫描完成：新增 1 首，更新 0 首，缺失 0 首。',
        );
        expect(_pathText(tester), newRoot.path);
        await tester.pump();
        expect(
          _outlined(tester, const Key('upload-dir-open')).onPressed,
          isNotNull,
        );
        // Old root and the old task are untouched, including in the UI list.
        final unchanged = await fixture.store.getUploadTask(oldTask.id);
        expect(unchanged, isNotNull);
        expect(unchanged!.destinationRootId, fixture.root!.id);
        expect(unchanged.destinationRelDir, 'Uploads');
        expect(unchanged.state, UploadTaskState.receiving);
        expect(
          (await fixture.store.listTracks()).where(
            (track) => track.rootId == fixture.root!.id,
          ),
          isEmpty,
          reason: 'old root is not rescanned or moved',
        );
        await _openTasksDialog(tester, expectedCount: 1);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('upload-task-row-${oldTask.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'old task row appears',
        );
        expect(
          _text(tester, ValueKey<String>('upload-task-target-${oldTask.id}')),
          '目标目录：${joinUploadDirPath(fixture.root!.path, 'Uploads')}',
        );
        expect(_actionText(tester, oldTask.id), '取消上传');
        await _closeTasksDialog(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D save failure stays inline in the dialog and writes nothing',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture();
      try {
        final subDir = p.join(fixture.rootDir.path, 'Uploads', 'Sub Dir');
        fixture.probe.failOnCalls.add(2);
        await _pumpHome(
          tester,
          fixture,
          uploadPlatform: fixture.platform,
          pickUploadDirectory: () async => subDir,
        );
        await _openSettings(tester);
        await _tapKey(tester, const Key('upload-dir-change'));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('upload-dir-dialog')).evaluate().isNotEmpty,
          reason: 'dialog opens',
        );
        await _tapKey(tester, const Key('upload-dir-dialog-confirm'));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('upload-dir-dialog-error'))
              .evaluate()
              .isNotEmpty,
          reason: 'save error appears',
        );
        expect(
          _text(tester, const Key('upload-dir-dialog-error')),
          '保存失败：${uploadDirErrorLabel(UploadDirError.noPermission)}',
        );
        expect(find.byKey(const Key('upload-dir-dialog')), findsOneWidget);
        expect(await fixture.store.getUploadSettings(), isNull);
        expect((await fixture.store.listRoots()).length, 1);
        expect(fixture.probe.calls, hasLength(2));
        await _tapKey(tester, const Key('upload-dir-dialog-cancel'));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('upload-dir-dialog')).evaluate().isEmpty,
          reason: 'dialog closes after cancel',
        );
        await pumpUntil(
          tester,
          () =>
              _outlined(
                tester,
                const Key('upload-dir-change'),
              ).focusNode?.hasFocus ??
              false,
          reason: 'focus returns to 更改…',
        );
        expect(find.byKey(const Key('upload-dir-notice')), findsNothing);
        expect(
          _pathText(tester),
          joinUploadDirPath(fixture.rootDir.path, 'Uploads'),
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D startup recovery converges a crashed merging task before the settings task list',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture();
      try {
        final bytes = syntheticUploadBytes('recover me', length: 2048);
        final merging = await seedMergingTask(
          fixture,
          root: fixture.root!,
          relDir: 'Uploads',
          fileName: 'recovered.wav',
          bytes: bytes,
        );
        expect(merging.state, UploadTaskState.merging);
        final opened = <String>[];
        await _pumpHome(
          tester,
          fixture,
          uploadPlatform: fixture.platform,
          openUploadFolder: (path) async => opened.add(path),
        );
        await _waitTaskState(
          tester,
          fixture.store,
          merging.id,
          UploadTaskState.completed,
        );
        final target = File(
          p.join(fixture.rootDir.path, 'Uploads', 'recovered.wav'),
        );
        expect(target.existsSync(), isTrue);
        expect(await target.readAsBytes(), bytes);
        expect(await fixture.store.listTracks(), hasLength(1));
        final incoming = Directory(
          p.join(fixture.rootDir.path, 'Uploads', uploadIncomingDirName),
        );
        expect(
          incoming.existsSync()
              ? incoming.listSync().whereType<File>().where(
                  (file) => file.path.endsWith('.part'),
                )
              : const <File>[],
          isEmpty,
        );
        await pumpUntil(
          tester,
          () => find.textContaining('所有歌曲 (1)').evaluate().isNotEmpty,
          reason: 'library count refreshes after recovery',
        );
        await _openSettings(tester);
        expect(find.byKey(const Key('upload-recovery-error')), findsNothing);
        await _openTasksDialog(tester, expectedCount: 1);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('upload-task-row-${merging.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'recovered task row appears',
        );
        expect(
          _text(tester, ValueKey<String>('upload-task-state-${merging.id}')),
          '已完成',
        );
        expect(
          _text(tester, ValueKey<String>('upload-task-target-${merging.id}')),
          '目标目录：${joinUploadDirPath(fixture.root!.path, 'Uploads')}',
        );
        expect(
          find.byKey(ValueKey<String>('upload-task-time-${merging.id}')),
          findsOneWidget,
        );
        expect(_actionText(tester, merging.id), '打开文件夹');
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('upload-task-action-${merging.id}')),
        );
        await tester.tap(
          find.byKey(ValueKey<String>('upload-task-action-${merging.id}')),
        );
        await _waitFor(
          tester,
          () async => opened.length == 1,
          reason: 'opener called',
        );
        expect(opened, <String>[
          joinUploadDirPath(fixture.root!.path, 'Uploads'),
        ]);
        await _closeTasksDialog(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D real service: receiving abort, expired cleanup at startup, row cleanup',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture();
      try {
        final bytes = syntheticUploadBytes('aborting', length: 16);
        final receiving = await seedReceivingTask(
          fixture,
          root: fixture.root!,
          relDir: 'Uploads',
          fileName: 'aborting.wav',
          bytes: bytes,
          offset: 4,
        );
        final expired = (await fixture.store.createUploadTask(
          requestId: 'req-expired-0001',
          fileName: 'expired.wav',
          sizeBytes: 16,
          sha256: testExpiredSha,
          destinationRootId: fixture.root!.id,
          destinationRelDir: 'Uploads',
          expiresAt: DateTime.now().toUtc().subtract(const Duration(hours: 2)),
        )).task;
        final incomingPath = p.join(
          fixture.rootDir.path,
          'Uploads',
          uploadIncomingDirName,
        );
        final expiredPart = File(p.join(incomingPath, '${expired.id}.part'));
        await expiredPart.writeAsBytes(bytes.sublist(0, 4), flush: true);
        await _pumpHome(tester, fixture, uploadPlatform: fixture.platform);
        await _waitTaskState(
          tester,
          fixture.store,
          expired.id,
          UploadTaskState.expired,
        );
        await _waitFor(
          tester,
          () async => !expiredPart.existsSync(),
          reason: 'startup cleanup removes the expired temp file',
        );
        await _openSettings(tester);
        await _openTasksDialog(tester, expectedCount: 2);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('upload-task-row-${receiving.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'rows appear',
        );
        expect(
          _text(tester, ValueKey<String>('upload-task-state-${receiving.id}')),
          '接收中',
        );
        expect(
          _text(
            tester,
            ValueKey<String>('upload-task-progress-${receiving.id}'),
          ),
          '进度：4 B / 16 B（25%）',
        );
        expect(_actionText(tester, receiving.id), '取消上传');
        expect(
          _text(tester, ValueKey<String>('upload-task-state-${expired.id}')),
          '已过期',
        );
        expect(_actionText(tester, expired.id), '清理');
        final part = File(p.join(incomingPath, '${receiving.id}.part'));
        expect(part.existsSync(), isTrue);
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('upload-task-action-${receiving.id}')),
        );
        await tester.tap(
          find.byKey(ValueKey<String>('upload-task-action-${receiving.id}')),
        );
        await pumpUntil(
          tester,
          () =>
              _text(
                tester,
                ValueKey<String>('upload-task-state-${receiving.id}'),
              ) ==
              '已取消',
          reason: 'abort updates the row',
        );
        expect(part.existsSync(), isFalse);
        expect(
          (await fixture.store.getUploadTask(receiving.id))!.state,
          UploadTaskState.aborted,
        );
        expect(
          _text(tester, const Key('upload-tasks-notice')),
          '已取消上传：aborting.wav',
        );
        await pumpUntil(
          tester,
          () =>
              _actionText(tester, receiving.id) == '清理' &&
              (_outlinedButton(tester, receiving.id).onPressed != null),
          reason: 'clean action enabled after abort',
        );
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('upload-task-action-${receiving.id}')),
        );
        await tester.tap(
          find.byKey(ValueKey<String>('upload-task-action-${receiving.id}')),
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('upload-task-row-${receiving.id}'))
              .evaluate()
              .isEmpty,
          reason: 'clean removes the row',
        );
        expect(await fixture.store.getUploadTask(receiving.id), isNull);
        expect(
          _text(tester, const Key('upload-tasks-notice')),
          '已清理任务：aborting.wav',
        );
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('upload-task-action-${expired.id}')),
        );
        await tester.tap(
          find.byKey(ValueKey<String>('upload-task-action-${expired.id}')),
        );
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('upload-tasks-empty')).evaluate().isNotEmpty,
          reason: 'empty state after cleaning expired row',
        );
        expect(await fixture.store.getUploadTask(expired.id), isNull);
        await _closeTasksDialog(tester);
        await pumpUntil(
          tester,
          () => _tasksLabel(tester) == '查看上传任务 (0)',
          reason: 'count refreshes after closing',
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D real service: merging re-ingest success, duplicate, folder open and failure row',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture();
      try {
        final opened = <String>[];
        await _pumpHome(
          tester,
          fixture,
          uploadPlatform: fixture.platform,
          openUploadFolder: (path) async => opened.add(path),
        );
        final bytes = syntheticUploadBytes('same content', length: 2048);
        final first = await seedMergingTask(
          fixture,
          root: fixture.root!,
          relDir: '',
          fileName: 'reingest one.wav',
          bytes: bytes,
        );
        final second = await seedMergingTask(
          fixture,
          root: fixture.root!,
          relDir: '',
          fileName: 'reingest dup.wav',
          bytes: bytes,
        );
        final bad = await seedMergingTask(
          fixture,
          root: fixture.root!,
          relDir: '',
          fileName: 'reingest bad.wav',
          bytes: syntheticUploadBytes('bad content', length: 1024),
          declaredSha: 'b' * 64,
        );
        await _openSettings(tester);
        await _openTasksDialog(tester, expectedCount: 3);
        for (final task in <UploadTask>[first, second, bad]) {
          await pumpUntil(
            tester,
            () => find
                .byKey(ValueKey<String>('upload-task-row-${task.id}'))
                .evaluate()
                .isNotEmpty,
            reason: 'row appears',
          );
          expect(
            _text(tester, ValueKey<String>('upload-task-state-${task.id}')),
            '合并中',
          );
          expect(
            _text(tester, ValueKey<String>('upload-task-progress-${task.id}')),
            '进度：${formatUploadByteCount(task.sizeBytes)} / '
            '${formatUploadByteCount(task.sizeBytes)}（100%）',
          );
          expect(_actionText(tester, task.id), '重新入库');
        }
        // First merging task: real complete moves, ingests and refreshes the shell.
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('upload-task-action-${first.id}')),
        );
        await tester.tap(
          find.byKey(ValueKey<String>('upload-task-action-${first.id}')),
        );
        await pumpUntil(
          tester,
          () =>
              _text(
                tester,
                ValueKey<String>('upload-task-state-${first.id}'),
              ) ==
              '已完成',
          reason: 're-ingest completes the first task',
        );
        expect(
          _text(tester, const Key('upload-tasks-notice')),
          '已重新入库：reingest one.wav',
        );
        final firstFile = File(
          p.join(fixture.rootDir.path, 'reingest one.wav'),
        );
        expect(firstFile.existsSync(), isTrue);
        expect(await firstFile.readAsBytes(), bytes);
        expect(await fixture.store.listTracks(), hasLength(1));
        await pumpUntil(
          tester,
          () => find.textContaining('所有歌曲 (1)').evaluate().isNotEmpty,
          reason: 're-ingest refreshes the library count',
        );
        await pumpUntil(
          tester,
          () => _actionText(tester, first.id) == '打开文件夹',
          reason: 'first row now opens the target folder',
        );
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('upload-task-action-${first.id}')),
        );
        await tester.tap(
          find.byKey(ValueKey<String>('upload-task-action-${first.id}')),
        );
        await _waitFor(
          tester,
          () async => opened.length == 1,
          reason: 'open folder for completed task',
        );
        expect(opened, <String>[fixture.root!.path]);
        // Second merging task: same content becomes duplicate, target dir still opens.
        await pumpUntil(
          tester,
          () =>
              _outlinedButton(tester, second.id).onPressed != null &&
              _actionText(tester, second.id) == '重新入库',
          reason: 'second action enabled',
        );
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('upload-task-action-${second.id}')),
        );
        await tester.tap(
          find.byKey(ValueKey<String>('upload-task-action-${second.id}')),
        );
        await pumpUntil(
          tester,
          () =>
              _text(
                tester,
                ValueKey<String>('upload-task-state-${second.id}'),
              ) ==
              '已存在',
          reason: 'second merging task becomes duplicate',
        );
        expect(
          _text(tester, const Key('upload-tasks-notice')),
          '内容已存在，已标记为重复：reingest dup.wav',
        );
        expect(
          File(p.join(fixture.rootDir.path, 'reingest dup.wav')).existsSync(),
          isFalse,
        );
        expect(await fixture.store.listTracks(), hasLength(1));
        await pumpUntil(
          tester,
          () => _actionText(tester, second.id) == '打开文件夹',
          reason: 'duplicate row opens the target folder',
        );
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('upload-task-action-${second.id}')),
        );
        await tester.tap(
          find.byKey(ValueKey<String>('upload-task-action-${second.id}')),
        );
        await _waitFor(
          tester,
          () async => opened.length == 2,
          reason: 'open folder for duplicate task',
        );
        expect(opened, <String>[fixture.root!.path, fixture.root!.path]);
        expect(
          find.byKey(ValueKey<String>('upload-task-time-${first.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('upload-task-time-${second.id}')),
          findsOneWidget,
        );
        // Third merging task: checksum mismatch fails, row survives with mapped error.
        await pumpUntil(
          tester,
          () =>
              _outlinedButton(tester, bad.id).onPressed != null &&
              _actionText(tester, bad.id) == '重新入库',
          reason: 'bad action enabled',
        );
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('upload-task-action-${bad.id}')),
        );
        await tester.tap(
          find.byKey(ValueKey<String>('upload-task-action-${bad.id}')),
        );
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('upload-tasks-action-error'))
                  .evaluate()
                  .isNotEmpty &&
              _text(tester, ValueKey<String>('upload-task-state-${bad.id}')) ==
                  '失败',
          reason: 'failed complete shows the error and refreshes the row',
        );
        expect(
          _text(tester, const Key('upload-tasks-action-error')),
          '操作失败：${uploadTaskErrorLabel('UPLOAD_CHECKSUM_MISMATCH')}。',
        );
        expect(
          _text(tester, ValueKey<String>('upload-task-error-${bad.id}')),
          contains('UPLOAD_CHECKSUM_MISMATCH'),
        );
        expect(
          (await fixture.store.getUploadTask(bad.id))!.state,
          UploadTaskState.failed,
        );
        await pumpUntil(
          tester,
          () => _actionText(tester, bad.id) == '清理',
          reason: 'failed row can be cleaned',
        );
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('upload-task-action-${bad.id}')),
        );
        await tester.tap(
          find.byKey(ValueKey<String>('upload-task-action-${bad.id}')),
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('upload-task-row-${bad.id}'))
              .evaluate()
              .isEmpty,
          reason: 'failed row cleaned',
        );
        expect(await fixture.store.getUploadTask(bad.id), isNull);
        await _closeTasksDialog(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D startup recovery failure is visible, retryable and blocks the task list until retried',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture();
      try {
        final failed = (await fixture.store.createUploadTask(
          requestId: 'req-failed-0001',
          fileName: 'failed song.flac',
          sizeBytes: 16,
          sha256: testExpiredSha,
          destinationRootId: fixture.root!.id,
          destinationRelDir: '',
        )).task;
        await fixture.store.setUploadTaskFailed(
          failed.id,
          errorCode: 'UPLOAD_CHECKSUM_MISMATCH',
        );
        final service = ControlledRecoveryService(
          store: fixture.store,
          platform: fixture.platform,
          metadataReader: uploadUiTestMetadata,
          failFirst: true,
          failCleanupFirst: true,
        );
        await _pumpHome(
          tester,
          fixture,
          uploadPlatform: fixture.platform,
          uploadService: service,
        );
        expect(service.recoverCalls, 1);
        // Library/settings UI remains usable while recovery is in error state.
        await _openSettings(tester);
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('upload-recovery-error'))
              .evaluate()
              .isNotEmpty,
          reason: 'startup recovery error appears',
        );
        expect(
          _text(tester, const Key('upload-recovery-error')),
          '上传任务恢复失败：内部错误',
        );
        expect(find.byKey(const Key('eq-section')), findsOneWidget);
        expect(find.byKey(const Key('upload-recovery-retry')), findsOneWidget);
        await _openTasksDialog(tester, expectedCount: 1);
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('upload-tasks-recovery-error'))
              .evaluate()
              .isNotEmpty,
          reason: 'dialog shows the recovery error instead of rows',
        );
        expect(
          _text(tester, const Key('upload-tasks-recovery-error')),
          '上传任务恢复失败：内部错误',
        );
        expect(find.byKey(const Key('upload-tasks-empty')), findsNothing);
        expect(service.cleanupCalls, 0);
        await _tapKey(tester, const Key('upload-tasks-recovery-retry'));
        // Recovery succeeds, but the first cleanup fails: the list shows a
        // retryable load error instead of rows.
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('upload-tasks-error')).evaluate().isNotEmpty,
          reason: 'cleanup failure is retryable',
        );
        expect(service.recoverCalls, 2);
        expect(service.cleanupCalls, 1);
        expect(_text(tester, const Key('upload-tasks-error')), '读取上传任务失败：内部错误');
        expect(
          find.byKey(ValueKey<String>('upload-task-row-${failed.id}')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('upload-tasks-recovery-error')),
          findsNothing,
        );
        await _tapKey(tester, const Key('upload-tasks-retry'));
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('upload-task-row-${failed.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'retry loads the task list',
        );
        expect(service.cleanupCalls, 2);
        expect(find.byKey(const Key('upload-tasks-error')), findsNothing);
        expect(
          _text(tester, ValueKey<String>('upload-task-state-${failed.id}')),
          '失败',
        );
        await _closeTasksDialog(tester);
        expect(find.byKey(const Key('upload-recovery-error')), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D task list waits for in-flight startup recovery before cleanup and rows',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture();
      try {
        final gate = Completer<void>();
        final service = ControlledRecoveryService(
          store: fixture.store,
          platform: fixture.platform,
          metadataReader: uploadUiTestMetadata,
        )..gate = gate;
        await _pumpHome(
          tester,
          fixture,
          uploadPlatform: fixture.platform,
          uploadService: service,
        );
        await _openSettings(tester);
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('upload-recovery-running'))
              .evaluate()
              .isNotEmpty,
          reason: 'running recovery state visible in settings',
        );
        await _openTasksDialog(tester, expectedCount: 0);
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('upload-tasks-recovery-running'))
              .evaluate()
              .isNotEmpty,
          reason: 'dialog waits for recovery',
        );
        expect(find.byKey(const Key('upload-tasks-empty')), findsNothing);
        expect(service.cleanupCalls, 0);
        gate.complete();
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('upload-tasks-empty')).evaluate().isNotEmpty,
          reason: 'rows load after recovery finishes',
        );
        expect(service.recoverCalls, 1);
        expect(service.cleanupCalls, 1);
        await _closeTasksDialog(tester);
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('upload-recovery-running'))
              .evaluate()
              .isEmpty,
          reason: 'settings recovery indicator clears',
        );
        expect(find.byKey(const Key('upload-recovery-error')), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D default upload dir with an existing root is not created and disables open-folder',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture(prepareUploadsDir: false);
      try {
        await _pumpHome(tester, fixture, uploadPlatform: fixture.platform);
        await _openSettings(tester);
        final expected = joinUploadDirPath(fixture.rootDir.path, 'Uploads');
        expect(_pathText(tester), expected);
        expect(
          _text(tester, const Key('upload-dir-default-hint')),
          '未创建（首次上传时自动创建）',
        );
        expect(
          _outlined(tester, const Key('upload-dir-open')).onPressed,
          isNull,
        );
        expect(
          _outlined(tester, const Key('upload-dir-change')).onPressed,
          isNotNull,
        );
        expect(Directory(expected).existsSync(), isFalse);
        expect(await fixture.store.getUploadSettings(), isNull);
        expect(await fixture.store.listRoots(), hasLength(1));
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D newRoot background rescan failure is inline and keeps the saved directory',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture();
      try {
        final outside = Directory(p.join(fixture.temp.path, 'other', 'Inbox'));
        await outside.create(recursive: true);
        await _pumpHome(
          tester,
          fixture,
          uploadPlatform: fixture.platform,
          pickUploadDirectory: () async => outside.path,
          rescanUploadRoot: (_) async => throw StateError('scan failed'),
        );
        await _openSettings(tester);
        await _tapKey(tester, const Key('upload-dir-change'));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('upload-dir-dialog')).evaluate().isNotEmpty,
          reason: 'dialog opens',
        );
        await _tapKey(tester, const Key('upload-dir-dialog-confirm'));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('upload-rescan-error'))
              .evaluate()
              .isNotEmpty,
          reason: 'rescan failure appears inline',
        );
        expect(
          _text(tester, const Key('upload-rescan-error')),
          '新目录后台扫描失败，可在“音乐库”中重试扫描。',
        );
        expect(find.byKey(const Key('upload-rescan-progress')), findsNothing);
        expect(find.byKey(const Key('upload-dir-notice')), findsOneWidget);
        final settings = await fixture.store.getUploadSettings();
        expect(settings, isNotNull);
        final newRoot = await fixture.store.getRoot(settings!.rootId);
        expect(newRoot, isNotNull);
        expect(newRoot!.kind, libraryRootKindUpload);
        await tester.pump();
        expect(
          _outlined(tester, const Key('upload-dir-open')).onPressed,
          isNotNull,
        );
        await pumpUntil(
          tester,
          () => find.byKey(const Key('upload-dir-dialog')).evaluate().isEmpty,
          reason: 'dialog closes',
        );
        expect(find.byKey(const Key('upload-dir-dialog')), findsNothing);
        expect(find.byKey(const Key('upload-dir-error')), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D abort failure keeps the row, disables while in flight, and a retry succeeds',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture();
      try {
        final bytes = syntheticUploadBytes('abort-retry', length: 16);
        final task = await seedReceivingTask(
          fixture,
          root: fixture.root!,
          relDir: 'Uploads',
          fileName: 'retry abort.wav',
          bytes: bytes,
          offset: 4,
        );
        final part = File(
          p.join(
            fixture.rootDir.path,
            'Uploads',
            uploadIncomingDirName,
            '${task.id}.part',
          ),
        );
        expect(part.existsSync(), isTrue);
        final gate = Completer<void>();
        final service =
            ControlledRecoveryService(
                store: fixture.store,
                platform: fixture.platform,
                metadataReader: uploadUiTestMetadata,
              )
              ..failAbortOnce = true
              ..abortGate = gate;
        await _pumpHome(
          tester,
          fixture,
          uploadPlatform: fixture.platform,
          uploadService: service,
        );
        await _openSettings(tester);
        await _openTasksDialog(tester, expectedCount: 1);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('upload-task-row-${task.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'row loads',
        );
        final actionFinder = find.byKey(
          ValueKey<String>('upload-task-action-${task.id}'),
        );
        await tester.ensureVisible(actionFinder);
        await tester.pump();
        await tester.tap(actionFinder);
        await tester.pump();
        // In-flight: the row action, refresh and close controls are disabled.
        expect(tester.widget<OutlinedButton>(actionFinder).onPressed, isNull);
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key('upload-tasks-refresh')))
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<TextButton>(find.byKey(const Key('upload-tasks-done')))
              .onPressed,
          isNull,
        );
        gate.complete();
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('upload-tasks-action-error'))
              .evaluate()
              .isNotEmpty,
          reason: 'abort failure shows error',
        );
        expect(
          _text(tester, const Key('upload-tasks-action-error')),
          '操作失败：任务状态冲突。',
        );
        expect(
          _text(tester, ValueKey<String>('upload-task-state-${task.id}')),
          '接收中',
        );
        expect(part.existsSync(), isTrue);
        expect(service.abortCalls, 1);
        await pumpUntil(
          tester,
          () => tester.widget<OutlinedButton>(actionFinder).onPressed != null,
          reason: 'action enabled after failure',
        );
        await tester.tap(actionFinder);
        await pumpUntil(
          tester,
          () =>
              _text(tester, ValueKey<String>('upload-task-state-${task.id}')) ==
              '已取消',
          reason: 'retry abort succeeds',
        );
        expect(service.abortCalls, 2);
        expect(part.existsSync(), isFalse);
        expect(
          (await fixture.store.getUploadTask(task.id))!.state,
          UploadTaskState.aborted,
        );
        expect(
          _text(tester, const Key('upload-tasks-notice')),
          '已取消上传：retry abort.wav',
        );
        expect(
          find.byKey(const Key('upload-tasks-action-error')),
          findsNothing,
        );
        await _closeTasksDialog(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D refresh rereads tasks added elsewhere and updates the count badge',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture();
      try {
        await _pumpHome(tester, fixture, uploadPlatform: fixture.platform);
        await _openSettings(tester);
        await _openTasksDialog(tester, expectedCount: 0);
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('upload-tasks-empty')).evaluate().isNotEmpty,
          reason: 'empty state',
        );
        final added = (await fixture.store.createUploadTask(
          requestId: 'req-refresh-0001',
          fileName: 'added later.wav',
          sizeBytes: 10,
          sha256: testExpiredSha,
          destinationRootId: fixture.root!.id,
          destinationRelDir: 'Uploads',
        )).task;
        await fixture.store.setUploadTaskFailed(
          added.id,
          errorCode: 'UPLOAD_IO_ERROR',
        );
        await _tapKey(tester, const Key('upload-tasks-refresh'));
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('upload-task-row-${added.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'refresh shows the new task',
        );
        expect(
          _text(tester, ValueKey<String>('upload-task-error-${added.id}')),
          contains('文件读写失败'),
        );
        await _closeTasksDialog(tester);
        await pumpUntil(
          tester,
          () => _tasksLabel(tester) == '查看上传任务 (1)',
          reason: 'count badge refreshes',
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D completed task open-folder failure shows a fallback error and keeps the row',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture();
      try {
        final seededTrack = await fixture.store.ingestUploadedFile(
          rootId: fixture.root!.id,
          relativePath: 'existing.wav',
          metadata: const AudioMetadata(title: 'Existing'),
          contentSha256: testExpiredSha,
          fileSize: 0,
          fileMtimeNs: 0,
        );
        final task = (await fixture.store.createUploadTask(
          requestId: 'req-open-fail-01',
          fileName: 'completed.wav',
          sizeBytes: 10,
          sha256: testExpiredSha,
          destinationRootId: fixture.root!.id,
          destinationRelDir: 'Uploads',
        )).task;
        await fixture.store.updateUploadTaskOffset(
          task.id,
          expectedOffset: 0,
          newOffset: 10,
        );
        await fixture.store.setUploadTaskMerging(
          task.id,
          targetRelPath: 'Uploads/completed.wav',
        );
        await fixture.store.completeUploadTask(
          task.id,
          resultTrackId: seededTrack.track.id,
        );
        await _pumpHome(
          tester,
          fixture,
          uploadPlatform: fixture.platform,
          openUploadFolder: (_) async => throw StateError('explorer failed'),
        );
        await _openSettings(tester);
        await _openTasksDialog(tester, expectedCount: 1);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('upload-task-row-${task.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'row loads',
        );
        await _tapKey(
          tester,
          ValueKey<String>('upload-task-action-${task.id}'),
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('upload-tasks-action-error'))
              .evaluate()
              .isNotEmpty,
          reason: 'open-folder error appears',
        );
        expect(
          _text(tester, const Key('upload-tasks-action-error')),
          '无法打开文件夹，请确认目标目录存在且资源管理器可用。',
        );
        expect(
          find
              .byKey(ValueKey<String>('upload-task-row-${task.id}'))
              .evaluate()
              .isNotEmpty,
          isTrue,
        );
        expect(
          _text(tester, ValueKey<String>('upload-task-state-${task.id}')),
          '已完成',
        );
        await _closeTasksDialog(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D task whose library root disappeared shows the unavailable-target hint',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture(persistent: true);
      try {
        final seededTrack = await fixture.store.ingestUploadedFile(
          rootId: fixture.root!.id,
          relativePath: 'existing.wav',
          metadata: const AudioMetadata(title: 'Existing'),
          contentSha256: testExpiredSha,
          fileSize: 0,
          fileMtimeNs: 0,
        );
        final task = (await fixture.store.createUploadTask(
          requestId: 'req-missing-root-01',
          fileName: 'orphan.wav',
          sizeBytes: 10,
          sha256: testExpiredSha,
          destinationRootId: fixture.root!.id,
          destinationRelDir: 'Uploads',
        )).task;
        await fixture.store.updateUploadTaskOffset(
          task.id,
          expectedOffset: 0,
          newOffset: 10,
        );
        await fixture.store.setUploadTaskMerging(
          task.id,
          targetRelPath: 'Uploads/orphan.wav',
        );
        await fixture.store.completeUploadTask(
          task.id,
          resultTrackId: seededTrack.track.id,
        );
        final raw = sqlite.sqlite3.open(fixture.dbPath!);
        try {
          raw.execute('PRAGMA foreign_keys = OFF');
          raw.execute('DELETE FROM library_roots WHERE id = ?', <Object?>[
            fixture.root!.id,
          ]);
        } finally {
          raw.dispose();
        }
        expect(await fixture.store.listRoots(), isEmpty);
        final service = ControlledRecoveryService(
          store: fixture.store,
          platform: fixture.platform,
          metadataReader: uploadUiTestMetadata,
        );
        await _pumpHome(
          tester,
          fixture,
          uploadPlatform: fixture.platform,
          uploadService: service,
        );
        await _openSettings(tester);
        await _openTasksDialog(tester, expectedCount: 1);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('upload-task-row-${task.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'orphan task row loads',
        );
        expect(
          _text(tester, ValueKey<String>('upload-task-target-${task.id}')),
          '目标目录不可用（媒体库文件夹不存在）',
        );
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(ValueKey<String>('upload-task-action-${task.id}')),
              )
              .onPressed,
          isNull,
        );
        await _closeTasksDialog(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );

  testWidgets(
    'PC9-D merging complete failure from a missing temp keeps the row with mapped error',
    (WidgetTester tester) async {
      final fixture = await createUploadUiFixture();
      try {
        await _pumpHome(tester, fixture, uploadPlatform: fixture.platform);
        // The target path is occupied by an unrelated file and the temp file
        // has been deleted: recovery marks the merging task failed while
        // keeping the row (and never deletes the external target).
        final bytes = syntheticUploadBytes('occupied', length: 512);
        final task = await seedMergingTask(
          fixture,
          root: fixture.root!,
          relDir: 'Uploads',
          fileName: 'occupied.wav',
          bytes: bytes,
        );
        final part = File(
          p.join(
            fixture.rootDir.path,
            'Uploads',
            uploadIncomingDirName,
            '${task.id}.part',
          ),
        );
        await part.delete();
        final target = File(
          p.join(fixture.rootDir.path, 'Uploads', 'occupied.wav'),
        );
        await target.writeAsBytes(syntheticUploadBytes('external', length: 7));
        await _openSettings(tester);
        await _openTasksDialog(tester, expectedCount: 1);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('upload-task-row-${task.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'row loads',
        );
        await _tapKey(
          tester,
          ValueKey<String>('upload-task-action-${task.id}'),
        );
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(const Key('upload-tasks-action-error'))
                  .evaluate()
                  .isNotEmpty &&
              _text(tester, ValueKey<String>('upload-task-state-${task.id}')) ==
                  '失败',
          reason: 'failed complete updates the row and shows the action error',
        );
        expect(
          _text(tester, const Key('upload-tasks-action-error')),
          '操作失败：${uploadTaskErrorLabel('UPLOAD_IO_ERROR')}。',
        );
        expect(
          find
              .byKey(ValueKey<String>('upload-task-row-${task.id}'))
              .evaluate()
              .isNotEmpty,
          isTrue,
        );
        expect(
          _text(tester, ValueKey<String>('upload-task-error-${task.id}')),
          contains('UPLOAD_IO_ERROR'),
        );
        expect(
          target.existsSync(),
          isTrue,
          reason: 'external target is untouched',
        );
        expect(await target.readAsBytes(), hasLength(7));
        await _closeTasksDialog(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await fixture.dispose();
      }
    },
  );
}
