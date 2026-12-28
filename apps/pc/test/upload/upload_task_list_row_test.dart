import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/upload/upload_task_list_row.dart';
import 'package:personal_music_pc/upload/upload_ui_helpers.dart';

UploadTask _task({
  required UploadTaskState state,
  String id = 'task-1',
  int offset = 0,
  int size = 10,
  String? errorCode,
  DateTime? completedAt,
}) {
  final created = DateTime.utc(2026, 12, 28, 10);
  return UploadTask(
    id: id,
    requestId: 'req-12345678',
    state: state,
    fileName: '晴天 (Live).flac',
    sizeBytes: size,
    sha256: 'a' * 64,
    offsetBytes: offset,
    destinationRootId: 'root-1',
    destinationRelDir: 'Uploads',
    tempRelPath: '.personal-music-incoming/$id.part',
    recovered: 0,
    errorCode: errorCode,
    createdAt: created,
    updatedAt: created,
    expiresAt: created,
    completedAt: completedAt,
  );
}

String _text(WidgetTester tester, Key key) {
  final widget = tester.widget<Text>(find.byKey(key));
  return widget.data ?? widget.textSpan?.toPlainText() ?? '';
}

Future<void> _pumpRow(WidgetTester tester, UploadTaskListRow row) async {
  tester.view.physicalSize = const Size(1000, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: row,
        ),
      ),
    ),
  );
}

void main() {
  const targetPath = r'D:\Music\Library\Uploads';

  testWidgets('renders Chinese labels and the single action per state', (
    WidgetTester tester,
  ) async {
    const expected = <UploadTaskState, (String, String)>{
      UploadTaskState.receiving: ('接收中', '取消上传'),
      UploadTaskState.merging: ('合并中', '重新入库'),
      UploadTaskState.completed: ('已完成', '打开文件夹'),
      UploadTaskState.duplicate: ('已存在', '打开文件夹'),
      UploadTaskState.failed: ('失败', '清理'),
      UploadTaskState.aborted: ('已取消', '清理'),
      UploadTaskState.expired: ('已过期', '清理'),
    };
    for (final entry in expected.entries) {
      final task = _task(
        state: entry.key,
        offset: entry.key == UploadTaskState.receiving ? 4 : 10,
        completedAt: entry.key.isTerminal
            ? DateTime.utc(2026, 12, 28, 10, 30)
            : null,
      );
      await _pumpRow(
        tester,
        UploadTaskListRow(
          task: task,
          targetDirectory: targetPath,
          targetFolderExists: true,
          onAction: () {},
        ),
      );
      expect(
        _text(tester, const ValueKey('upload-task-name-task-1')),
        task.fileName,
      );
      expect(
        _text(tester, const ValueKey('upload-task-state-task-1')),
        entry.value.$1,
      );
      expect(
        _text(tester, const ValueKey('upload-task-target-task-1')),
        '目标目录：$targetPath',
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('upload-task-action-task-1')),
            )
            .child,
        isA<Text>().having((text) => text.data, 'data', entry.value.$2),
      );
    }
  });

  testWidgets('progress, error code, terminal time and missing root hints', (
    WidgetTester tester,
  ) async {
    final completedAt = DateTime.utc(2026, 12, 28, 10, 30);
    final receiving = _task(
      state: UploadTaskState.receiving,
      offset: 4,
      size: 10,
    );
    await _pumpRow(
      tester,
      UploadTaskListRow(
        task: receiving,
        targetDirectory: targetPath,
        targetFolderExists: true,
        onAction: () {},
      ),
    );
    expect(
      _text(tester, const ValueKey('upload-task-progress-task-1')),
      '进度：4 B / 10 B（40%）',
    );
    expect(
      find.byKey(const ValueKey('upload-task-error-task-1')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('upload-task-time-task-1')), findsNothing);
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const ValueKey('upload-task-action-task-1')),
          )
          .onPressed,
      isNotNull,
    );

    final failed = _task(
      id: 'task-2',
      state: UploadTaskState.failed,
      offset: 10,
      errorCode: 'UPLOAD_CHECKSUM_MISMATCH',
      completedAt: completedAt,
    );
    await _pumpRow(
      tester,
      UploadTaskListRow(
        task: failed,
        targetDirectory: null,
        targetFolderExists: false,
        onAction: () {},
      ),
    );
    expect(
      find.byKey(const ValueKey('upload-task-progress-task-2')),
      findsNothing,
    );
    expect(
      _text(tester, const ValueKey('upload-task-target-task-2')),
      '目标目录不可用（媒体库文件夹不存在）',
    );
    expect(
      _text(tester, const ValueKey('upload-task-error-task-2')),
      '错误：${uploadTaskErrorLabel('UPLOAD_CHECKSUM_MISMATCH')}（UPLOAD_CHECKSUM_MISMATCH）',
    );
    expect(
      _text(tester, const ValueKey('upload-task-time-task-2')),
      '结束时间：${formatUploadDateTime(completedAt)}',
    );

    final merging = _task(
      id: 'task-3',
      state: UploadTaskState.merging,
      offset: 10,
      size: 10,
    );
    await _pumpRow(
      tester,
      UploadTaskListRow(
        task: merging,
        targetDirectory: targetPath,
        targetFolderExists: true,
        onAction: () {},
      ),
    );
    expect(
      _text(tester, const ValueKey('upload-task-progress-task-3')),
      '进度：10 B / 10 B（100%）',
    );
  });

  testWidgets('completed/duplicate actions require an existing target folder', (
    WidgetTester tester,
  ) async {
    var taps = 0;
    final task = _task(
      state: UploadTaskState.completed,
      offset: 10,
      completedAt: DateTime.utc(2026, 12, 28, 10, 30),
    );
    await _pumpRow(
      tester,
      UploadTaskListRow(
        task: task,
        targetDirectory: targetPath,
        targetFolderExists: false,
        onAction: () => taps++,
      ),
    );
    final button = find.byKey(const ValueKey('upload-task-action-task-1'));
    expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
    await tester.tap(button, warnIfMissed: false);
    expect(taps, 0);

    await _pumpRow(
      tester,
      UploadTaskListRow(
        task: task,
        targetDirectory: targetPath,
        targetFolderExists: true,
        onAction: () => taps++,
      ),
    );
    expect(tester.widget<OutlinedButton>(button).onPressed, isNotNull);
    await tester.tap(button);
    expect(taps, 1);

    for (final state in <UploadTaskState>[
      UploadTaskState.failed,
      UploadTaskState.aborted,
      UploadTaskState.expired,
      UploadTaskState.receiving,
      UploadTaskState.merging,
    ]) {
      await _pumpRow(
        tester,
        UploadTaskListRow(
          task: _task(
            state: state,
            offset: 5,
            completedAt: completedAtFor(state),
          ),
          targetDirectory: null,
          targetFolderExists: false,
          onAction: () => taps++,
        ),
      );
      expect(
        tester.widget<OutlinedButton>(button).onPressed,
        isNotNull,
        reason: '$state action does not depend on the target folder',
      );
    }
  });

  testWidgets(
    'actions disable and a busy indicator shows while an action runs',
    (WidgetTester tester) async {
      final task = _task(state: UploadTaskState.receiving, offset: 4);
      await _pumpRow(
        tester,
        UploadTaskListRow(
          task: task,
          targetDirectory: targetPath,
          targetFolderExists: true,
          actionsEnabled: false,
          showBusyIndicator: true,
          onAction: () {},
        ),
      );
      expect(find.byKey(const Key('upload-task-busy')), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('upload-task-action-task-1')),
            )
            .onPressed,
        isNull,
      );
      await _pumpRow(
        tester,
        UploadTaskListRow(
          task: task,
          targetDirectory: targetPath,
          targetFolderExists: true,
          onAction: () {},
        ),
      );
      expect(find.byKey(const Key('upload-task-busy')), findsNothing);
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('upload-task-action-task-1')),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'missing root still allows non-folder actions and shows busy key',
    (WidgetTester tester) async {
      final task = _task(state: UploadTaskState.duplicate, offset: 10);
      await _pumpRow(
        tester,
        UploadTaskListRow(
          task: task,
          targetDirectory: null,
          targetFolderExists: true,
          onAction: () {},
        ),
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('upload-task-action-task-1')),
            )
            .onPressed,
        isNull,
      );
      expect(
        _text(tester, const ValueKey('upload-task-target-task-1')),
        '目标目录不可用（媒体库文件夹不存在）',
      );
    },
  );
}

DateTime? completedAtFor(UploadTaskState state) =>
    state.isTerminal ? DateTime.utc(2026, 12, 28, 10, 30) : null;
