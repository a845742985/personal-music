import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/upload/upload_dir_dialog.dart';
import 'package:personal_music_pc/upload/upload_ui_helpers.dart';

const String _raw = r'D:\Music Library\Uploads';
const String _root = r'D:\Music Library';

UploadDirPlan _insidePlan() => const UploadDirPlan(
  kind: UploadDirKind.insideRoot,
  rootId: 'root-1',
  canonicalPath: r'D:\Music Library\Uploads',
  relativeDir: 'Uploads',
  warnings: <UploadDirWarning>{},
  error: null,
);

UploadDirPlan _newRootPlan() => const UploadDirPlan(
  kind: UploadDirKind.newRoot,
  rootId: null,
  canonicalPath: r'\\server\share\Music Inbox',
  relativeDir: '',
  warnings: <UploadDirWarning>{
    UploadDirWarning.removable,
    UploadDirWarning.unc,
    UploadDirWarning.cloud,
  },
  error: null,
);

String _text(WidgetTester tester, Key key) {
  final widget = tester.widget<Text>(find.byKey(key));
  return widget.data ?? widget.textSpan?.toPlainText() ?? '';
}

class _DialogResult {
  UploadDirPlan? value;
  bool done = false;
}

Future<_DialogResult> _openDialog(
  WidgetTester tester, {
  required UploadDirPlan plan,
  required UploadDirSaver saveDirectory,
  String rawPath = _raw,
  String? rootPath = _root,
}) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final result = _DialogResult();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: OutlinedButton(
              key: const Key('open-dialog'),
              onPressed: () {
                unawaited(
                  showDialog<UploadDirPlan>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => UploadDirDialog(
                      rawPath: rawPath,
                      initialPlan: plan,
                      rootPath: rootPath,
                      saveDirectory: saveDirectory,
                    ),
                  ).then((value) {
                    result.value = value;
                    result.done = true;
                  }),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('open-dialog')));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('upload-dir-dialog')), findsOneWidget);
  return result;
}

Future<UploadDirPlan> _failSave(String _) async {
  fail('saveDirectory must not be called');
}

void main() {
  testWidgets('validation errors show mapped Chinese inline and never save', (
    WidgetTester tester,
  ) async {
    for (final error in UploadDirError.values) {
      final calls = <String>[];
      final result = await _openDialog(
        tester,
        plan: UploadDirPlan.error(error, canonicalPath: r'D:\'),
        rawPath: r'D:\',
        rootPath: null,
        saveDirectory: (path) async {
          calls.add(path);
          return _insidePlan();
        },
      );
      expect(_text(tester, const Key('upload-dir-dialog-title')), '无法使用此目录');
      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const Key('upload-dir-dialog-raw-path')),
            )
            .data,
        r'D:\',
      );
      expect(
        _text(tester, const Key('upload-dir-dialog-error')),
        uploadDirErrorLabel(error),
      );
      expect(
        find.byKey(const Key('upload-dir-dialog-unchanged')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('upload-dir-dialog-confirm')), findsNothing);
      expect(find.byKey(const Key('upload-dir-dialog-cancel')), findsNothing);
      expect(find.byKey(const Key('upload-dir-dialog-notice')), findsNothing);
      await tester.tap(find.byKey(const Key('upload-dir-dialog-dismiss')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('upload-dir-dialog')), findsNothing);
      expect(result.done, isTrue);
      expect(result.value, isNull);
      expect(calls, isEmpty);
    }
  });

  testWidgets('insideRoot plan shows path, reuse text, root and fixed notice', (
    WidgetTester tester,
  ) async {
    final calls = <String>[];
    final result = await _openDialog(
      tester,
      plan: _insidePlan(),
      saveDirectory: (path) async {
        calls.add(path);
        return _insidePlan();
      },
    );
    expect(_text(tester, const Key('upload-dir-dialog-title')), '确认上传目录');
    expect(
      tester
          .widget<SelectableText>(
            find.byKey(const Key('upload-dir-dialog-path')),
          )
          .data,
      r'D:\Music Library\Uploads',
    );
    expect(_text(tester, const Key('upload-dir-dialog-kind')), '将复用已有媒体库文件夹');
    expect(_text(tester, const Key('upload-dir-dialog-root')), contains(_root));
    expect(find.byKey(const Key('upload-dir-dialog-warnings')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('upload-dir-dialog-notice')),
        matching: find.text(uploadDirConfirmNotice),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('upload-dir-dialog-error')), findsNothing);
    await tester.tap(find.byKey(const Key('upload-dir-dialog-cancel')));
    await tester.pumpAndSettle();
    expect(result.done, isTrue);
    expect(result.value, isNull);
    expect(calls, isEmpty, reason: 'cancel must not write anything');
  });

  testWidgets('newRoot plan shows warnings and confirm passes the raw path', (
    WidgetTester tester,
  ) async {
    final calls = <String>[];
    const raw = r'\\server\share\Music Inbox\';
    final savedPlan = UploadDirPlan(
      kind: UploadDirKind.newRoot,
      rootId: 'new-root-id',
      canonicalPath: _newRootPlan().canonicalPath,
      relativeDir: '',
      warnings: _newRootPlan().warnings,
      error: null,
    );
    final result = await _openDialog(
      tester,
      plan: _newRootPlan(),
      rawPath: raw,
      saveDirectory: (path) async {
        calls.add(path);
        return savedPlan;
      },
    );
    expect(
      _text(tester, const Key('upload-dir-dialog-kind')),
      '将新建上传目录（加入媒体库）',
    );
    expect(find.byKey(const Key('upload-dir-dialog-root')), findsNothing);
    expect(
      _text(tester, const Key('upload-dir-warning-removable')),
      uploadDirWarningLabel(UploadDirWarning.removable),
    );
    expect(
      _text(tester, const Key('upload-dir-warning-unc')),
      uploadDirWarningLabel(UploadDirWarning.unc),
    );
    expect(
      _text(tester, const Key('upload-dir-warning-cloud')),
      uploadDirWarningLabel(UploadDirWarning.cloud),
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('upload-dir-dialog-notice')),
        matching: find.text(uploadDirConfirmNotice),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('upload-dir-dialog-confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('upload-dir-dialog')), findsNothing);
    expect(result.done, isTrue);
    expect(result.value, same(savedPlan));
    expect(calls, <String>[raw]);
  });

  testWidgets(
    'save error plan stays inline, disables buttons while saving and changes nothing',
    (WidgetTester tester) async {
      final calls = <String>[];
      final completer = Completer<UploadDirPlan>();
      final result = await _openDialog(
        tester,
        plan: _insidePlan(),
        saveDirectory: (path) {
          calls.add(path);
          return completer.future;
        },
      );
      await tester.tap(find.byKey(const Key('upload-dir-dialog-confirm')));
      await tester.pump();
      expect(find.byKey(const Key('upload-dir-dialog-saving')), findsOneWidget);
      TextButton button(String key) =>
          tester.widget<TextButton>(find.byKey(Key(key)));
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('upload-dir-dialog-confirm')),
            )
            .onPressed,
        isNull,
      );
      expect(button('upload-dir-dialog-cancel').onPressed, isNull);
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const Key('upload-dir-dialog-close')),
            )
            .onPressed,
        isNull,
      );
      // A second tap while saving must not call saveDirectory twice.
      await tester.tap(
        find.byKey(const Key('upload-dir-dialog-confirm')),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(calls, hasLength(1));
      completer.complete(const UploadDirPlan.error(UploadDirError.notExists));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('upload-dir-dialog')), findsOneWidget);
      expect(
        _text(tester, const Key('upload-dir-dialog-error')),
        '保存失败：${uploadDirErrorLabel(UploadDirError.notExists)}',
      );
      expect(result.done, isFalse);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('upload-dir-dialog-confirm')),
            )
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.byKey(const Key('upload-dir-dialog-cancel')));
      await tester.pumpAndSettle();
      expect(result.done, isTrue);
      expect(result.value, isNull);
      expect(calls, hasLength(1));
    },
  );

  testWidgets(
    'throwing save shows fallback inline error and confirm can retry',
    (WidgetTester tester) async {
      var attempt = 0;
      final savedPlan = UploadDirPlan(
        kind: UploadDirKind.newRoot,
        rootId: 'new-root-id',
        canonicalPath: _newRootPlan().canonicalPath,
        relativeDir: '',
        warnings: _newRootPlan().warnings,
        error: null,
      );
      final result = await _openDialog(
        tester,
        plan: _newRootPlan(),
        rawPath: _newRootPlan().canonicalPath,
        rootPath: null,
        saveDirectory: (path) async {
          attempt++;
          if (attempt == 1) throw StateError('disk on fire');
          return savedPlan;
        },
      );
      await tester.tap(find.byKey(const Key('upload-dir-dialog-confirm')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('upload-dir-dialog')), findsOneWidget);
      expect(
        _text(tester, const Key('upload-dir-dialog-error')),
        '保存失败：操作失败，请重试',
      );
      expect(result.done, isFalse);
      await tester.tap(find.byKey(const Key('upload-dir-dialog-confirm')));
      await tester.pumpAndSettle();
      expect(result.done, isTrue);
      expect(result.value, same(savedPlan));
      expect(attempt, 2);
    },
  );

  testWidgets('Esc cancels a valid dialog but is ignored while saving', (
    WidgetTester tester,
  ) async {
    final completer = Completer<UploadDirPlan>();
    final result = await _openDialog(
      tester,
      plan: _insidePlan(),
      saveDirectory: (_) => completer.future,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('upload-dir-dialog')), findsNothing);
    expect(result.done, isTrue);
    expect(result.value, isNull);

    final savingResult = await _openDialog(
      tester,
      plan: _insidePlan(),
      saveDirectory: (_) => completer.future,
    );
    await tester.tap(find.byKey(const Key('upload-dir-dialog-confirm')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('upload-dir-dialog')), findsOneWidget);
    expect(savingResult.done, isFalse);
    completer.complete(const UploadDirPlan.error(UploadDirError.noPermission));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('upload-dir-dialog')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('upload-dir-dialog')), findsNothing);
    expect(savingResult.done, isTrue);
    expect(savingResult.value, isNull);
  });

  testWidgets('empty raw path in an error dialog shows a placeholder', (
    WidgetTester tester,
  ) async {
    await _openDialog(
      tester,
      plan: const UploadDirPlan.error(UploadDirError.invalidPath),
      rawPath: '',
      rootPath: null,
      saveDirectory: _failSave,
    );
    expect(
      tester
          .widget<SelectableText>(
            find.byKey(const Key('upload-dir-dialog-raw-path')),
          )
          .data,
      '（未选择路径）',
    );
  });
}
