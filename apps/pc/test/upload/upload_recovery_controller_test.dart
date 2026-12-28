import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/upload/upload_recovery_controller.dart';

void main() {
  test('start runs recovery once and exposes success state', () async {
    final completer = Completer<UploadCleanupSummary>();
    var calls = 0;
    final controller = UploadRecoveryController(
      run: () {
        calls++;
        return completer.future;
      },
    );
    addTearDown(controller.dispose);
    var notifications = 0;
    controller.addListener(() => notifications++);
    expect(controller.started, isFalse);
    expect(controller.running, isFalse);
    expect(controller.hasRun, isFalse);
    await controller.settled;
    final first = controller.start();
    expect(controller.started, isTrue);
    expect(controller.running, isTrue);
    expect(controller.attempts, 1);
    expect(calls, 1);
    final second = controller.start();
    expect(calls, 1, reason: 'start must be idempotent');
    final summary = UploadCleanupSummary()..deletedTerminalTasks = 2;
    completer.complete(summary);
    await Future.wait(<Future<void>>[first, second]);
    expect(controller.running, isFalse);
    expect(controller.hasRun, isTrue);
    expect(controller.succeeded, isTrue);
    expect(controller.error, isNull);
    expect(controller.summary, same(summary));
    expect(notifications, greaterThanOrEqualTo(2));
    await controller.start();
    expect(calls, 1, reason: 'a completed start is not rerun');
  });

  test('failure is captured as friendly text and retry can recover', () async {
    var calls = 0;
    final controller = UploadRecoveryController(
      run: () async {
        calls++;
        if (calls == 1) {
          throw const UploadServiceException(500, 'INTERNAL_ERROR', 'boom');
        }
        return UploadCleanupSummary()..recoveredMerging = 1;
      },
    );
    addTearDown(controller.dispose);
    await controller.start();
    expect(controller.succeeded, isFalse);
    expect(controller.error, '内部错误');
    expect(controller.hasRun, isTrue);
    expect(controller.running, isFalse);
    expect(controller.attempts, 1);
    await controller.retry();
    expect(calls, 2);
    expect(controller.succeeded, isTrue);
    expect(controller.error, isNull);
    expect(controller.attempts, 2);
    expect(controller.summary?.recoveredMerging, 1);
  });

  test('retry while running joins the current attempt', () async {
    final completer = Completer<UploadCleanupSummary>();
    var calls = 0;
    final controller = UploadRecoveryController(
      run: () {
        calls++;
        return completer.future;
      },
    );
    addTearDown(controller.dispose);
    final first = controller.start();
    final during = controller.retry();
    expect(calls, 1);
    expect(controller.attempts, 1);
    completer.complete(UploadCleanupSummary());
    await Future.wait(<Future<void>>[first, during]);
    expect(controller.succeeded, isTrue);
  });

  test('generic failures use the fallback message', () async {
    final controller = UploadRecoveryController(
      run: () async => throw StateError('raw detail'),
    );
    addTearDown(controller.dispose);
    await controller.start();
    expect(controller.error, '操作失败，请重试');
    expect(controller.succeeded, isFalse);
  });

  test(
    'disposing while recovery is running does not notify afterwards',
    () async {
      final completer = Completer<UploadCleanupSummary>();
      var notifications = 0;
      final controller = UploadRecoveryController(run: () => completer.future);
      controller.addListener(() => notifications++);
      final future = controller.start();
      final before = notifications;
      controller.dispose();
      completer.complete(UploadCleanupSummary());
      await future;
      expect(notifications, before);
      expect(controller.succeeded, isTrue);
    },
  );
}
