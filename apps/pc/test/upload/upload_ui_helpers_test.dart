import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/upload/upload_ui_helpers.dart';

UploadTask _task({int offset = 0, int size = 10}) {
  final now = DateTime.utc(2026, 12, 28);
  return UploadTask(
    id: 'task-1',
    requestId: 'req-12345678',
    state: UploadTaskState.receiving,
    fileName: 'a.wav',
    sizeBytes: size,
    sha256: 'a' * 64,
    offsetBytes: offset,
    destinationRootId: 'root-1',
    destinationRelDir: '',
    tempRelPath: '.personal-music-incoming/task-1.part',
    recovered: 0,
    createdAt: now,
    updatedAt: now,
    expiresAt: now,
  );
}

void main() {
  test('Chinese labels cover every upload task state', () {
    expect(uploadTaskStateLabel(UploadTaskState.receiving), '接收中');
    expect(uploadTaskStateLabel(UploadTaskState.merging), '合并中');
    expect(uploadTaskStateLabel(UploadTaskState.completed), '已完成');
    expect(uploadTaskStateLabel(UploadTaskState.duplicate), '已存在');
    expect(uploadTaskStateLabel(UploadTaskState.failed), '失败');
    expect(uploadTaskStateLabel(UploadTaskState.aborted), '已取消');
    expect(uploadTaskStateLabel(UploadTaskState.expired), '已过期');
  });

  test('action labels cover every upload task state', () {
    expect(uploadTaskActionLabel(UploadTaskState.receiving), '取消上传');
    expect(uploadTaskActionLabel(UploadTaskState.merging), '重新入库');
    expect(uploadTaskActionLabel(UploadTaskState.completed), '打开文件夹');
    expect(uploadTaskActionLabel(UploadTaskState.duplicate), '打开文件夹');
    expect(uploadTaskActionLabel(UploadTaskState.failed), '清理');
    expect(uploadTaskActionLabel(UploadTaskState.aborted), '清理');
    expect(uploadTaskActionLabel(UploadTaskState.expired), '清理');
  });

  test('error codes map to Chinese with a safe fallback', () {
    expect(uploadTaskErrorLabel('UPLOAD_CHECKSUM_MISMATCH'), contains('校验失败'));
    expect(uploadTaskErrorLabel('UPLOAD_UNSUPPORTED_MEDIA'), contains('不支持'));
    expect(uploadTaskErrorLabel('UPLOAD_DIR_UNAVAILABLE'), contains('保存目录不可用'));
    expect(uploadTaskErrorLabel('UPLOAD_IO_ERROR'), '文件读写失败');
    expect(uploadTaskErrorLabel('UPLOAD_INSUFFICIENT_SPACE'), '磁盘空间不足');
    expect(uploadTaskErrorLabel('INTERNAL_ERROR'), '内部错误');
    expect(uploadTaskErrorLabel('SOMETHING_NEW'), '未知错误（SOMETHING_NEW）');
    expect(uploadTaskErrorLabel(null), '未知错误');
  });

  test('directory errors and warnings have complete Chinese copy', () {
    for (final error in UploadDirError.values) {
      expect(uploadDirErrorLabel(error), isNotEmpty);
    }
    expect(uploadDirErrorLabel(UploadDirError.invalidPath), contains('路径无效'));
    expect(uploadDirErrorLabel(UploadDirError.notExists), '目录不存在。');
    expect(uploadDirErrorLabel(UploadDirError.notDirectory), contains('不是文件夹'));
    expect(uploadDirErrorLabel(UploadDirError.noPermission), contains('权限'));
    expect(uploadDirErrorLabel(UploadDirError.diskRoot), contains('磁盘根目录'));
    expect(
      uploadDirErrorLabel(UploadDirError.systemProtected),
      contains('受系统保护'),
    );
    expect(
      uploadDirErrorLabel(UploadDirError.ancestorOfRoot),
      contains('包含已有媒体库文件夹'),
    );
    final removable = uploadDirWarningLabel(UploadDirWarning.removable);
    final unc = uploadDirWarningLabel(UploadDirWarning.unc);
    final cloud = uploadDirWarningLabel(UploadDirWarning.cloud);
    expect(removable, contains('断开时上传会失败'));
    expect(removable, contains('可移动'));
    expect(unc, contains('断开时上传会失败'));
    expect(unc, contains('网络'));
    expect(cloud, contains('OneDrive'));
    expect(cloud, contains('系统会把文件同步到云端'));
    expect(cloud, contains('本地优先'));
    expect(uploadDirKindLabel(UploadDirKind.insideRoot), '将复用已有媒体库文件夹');
    expect(uploadDirKindLabel(UploadDirKind.newRoot), contains('新建上传目录'));
    expect(uploadDirKindLabel(null), '无法使用此目录');
  });

  test('fixed confirmation notice matches the design copy', () {
    expect(uploadDirConfirmNotice, '此目录将加入媒体库；其中已有的音频也会被扫描，目录中未识别的文件不会移动或删除。');
  });

  test('byte counts and progress labels are deterministic', () {
    expect(formatUploadByteCount(0), '0 B');
    expect(formatUploadByteCount(512), '512 B');
    expect(formatUploadByteCount(1024), '1.0 KiB');
    expect(formatUploadByteCount(1536), '1.5 KiB');
    expect(formatUploadByteCount(5 * 1024 * 1024), '5.0 MiB');
    expect(formatUploadByteCount(2 * 1024 * 1024 * 1024), '2.0 GiB');
    expect(uploadTaskProgressPercent(_task(offset: 4, size: 10)), 40);
    expect(uploadTaskProgressPercent(_task(offset: 10, size: 10)), 100);
    expect(uploadTaskProgressPercent(_task(offset: 0, size: 0)), 0);
    expect(
      uploadTaskProgressLabel(_task(offset: 4, size: 10)),
      '4 B / 10 B（40%）',
    );
    expect(
      uploadTaskProgressLabel(_task(offset: 1024, size: 5 * 1024 * 1024)),
      '1.0 KiB / 5.0 MiB（0%）',
    );
  });

  test('timestamps format in local time', () {
    final local = DateTime(2026, 12, 28, 9, 5, 7);
    expect(formatUploadDateTime(local), '2026-12-28 09:05');
    expect(formatUploadClockTime(local), '09:05:07');
    final utc = DateTime.utc(2026, 12, 28, 9, 5, 7);
    expect(formatUploadDateTime(utc), formatUploadDateTime(utc.toLocal()));
  });

  test('friendly action error text maps service/store/library errors', () {
    expect(
      describeUploadActionError(
        const UploadServiceException(409, 'UPLOAD_STATE_CONFLICT', 'conflict'),
      ),
      '任务状态冲突',
    );
    expect(
      describeUploadActionError(
        const UploadServiceException(500, 'INTERNAL_ERROR', 'boom'),
      ),
      '内部错误',
    );
    expect(
      describeUploadActionError(
        const UploadException('x', code: UploadErrorCode.uploadTaskNotFound),
      ),
      '上传任务不存在',
    );
    expect(
      describeUploadActionError(
        const UploadException('x', code: UploadErrorCode.uploadStateConflict),
      ),
      contains('刷新后重试'),
    );
    expect(
      describeUploadActionError(
        const LibraryException('nested', code: LibraryErrorCode.nestedRoot),
      ),
      contains('冲突'),
    );
    expect(describeUploadActionError(StateError('raw')), '操作失败，请重试');
    expect(
      describeUploadSaveError(
        const UploadException('x', code: UploadErrorCode.uploadRootNotFound),
      ),
      '媒体库文件夹不存在',
    );
    expect(
      describeUploadSaveError(
        const UploadException('x', code: UploadErrorCode.invalidUploadTask),
      ),
      contains('冲突'),
    );
    expect(describeUploadSaveError(StateError('raw')), '操作失败，请重试');
  });

  test('explorer arguments keep spaces, special characters and UNC intact', () {
    const values = <String>[
      r'P:\apps\pc\build\My Music & More\100% 上传',
      r'\\server\share\音乐 目录',
      r'C:\Users\Alice\Music\personal-music\Uploads',
    ];
    for (final value in values) {
      final args = buildExplorerArguments(value);
      expect(args, hasLength(1));
      expect(args.single, value);
      expect(args.single, isNot(contains('"')));
    }
  });

  test(
    'default folder existence check reports dirs, files and missing paths',
    () async {
      final base = Directory(
        p.join(Directory.current.path, 'build', 'pm-test-tmp'),
      );
      await base.create(recursive: true);
      final temp = await base.createTemp('pm-pc9d-exists-');
      try {
        final dir = Directory(p.join(temp.path, 'dir'));
        await dir.create();
        final file = File(p.join(temp.path, 'file.txt'));
        await file.writeAsString('x');
        expect(defaultUploadFolderExists(dir.path), isTrue);
        expect(defaultUploadFolderExists(file.path), isFalse);
        expect(
          defaultUploadFolderExists(p.join(temp.path, 'missing')),
          isFalse,
        );
      } finally {
        if (temp.existsSync()) await temp.delete(recursive: true);
      }
    },
  );

  test('byte count unit boundaries and progress clamping', () {
    expect(formatUploadByteCount(1023), '1023 B');
    expect(formatUploadByteCount(1024 * 1024 - 1), '1024.0 KiB');
    expect(formatUploadByteCount(1024 * 1024), '1.0 MiB');
    expect(formatUploadByteCount(1024 * 1024 * 1024), '1.0 GiB');
    expect(formatUploadByteCount(1024 * 1024 * 1024 * 1024), '1.0 TiB');
    expect(uploadTaskProgressPercent(_task(offset: 20, size: 10)), 100);
    expect(uploadTaskProgressPercent(_task(offset: 1, size: 3)), 33);
    expect(uploadTaskProgressPercent(_task(offset: 3, size: 3)), 100);
  });

  test('all upload protocol error codes have Chinese copy', () {
    const codes = <String>[
      'UPLOAD_INVALID_FILE_NAME',
      'UPLOAD_FORBIDDEN_REMOTE',
      'UPLOAD_NOT_FOUND',
      'UPLOAD_REQUEST_CONFLICT',
      'UPLOAD_STATE_CONFLICT',
      'UPLOAD_DIR_UNAVAILABLE',
      'UPLOAD_INCOMPLETE',
      'UPLOAD_EXPIRED',
      'UPLOAD_UNSUPPORTED_MEDIA',
      'UPLOAD_OFFSET_MISMATCH',
      'UPLOAD_CHECKSUM_MISMATCH',
      'UPLOAD_IO_ERROR',
      'UPLOAD_INSUFFICIENT_SPACE',
      'INVALID_REQUEST',
      'PAYLOAD_TOO_LARGE',
      'INTERNAL_ERROR',
    ];
    for (final code in codes) {
      final label = uploadTaskErrorLabel(code);
      expect(label, isNotEmpty, reason: code);
      expect(label, isNot(contains('未知错误')), reason: code);
    }
    expect(
      uploadTaskErrorLabel('UPLOAD_REQUEST_IN_PROGRESS'),
      contains('未知错误'),
    );
  });

  test('library and store errors map with sensible fallbacks', () {
    expect(
      describeUploadActionError(
        const LibraryException('x', code: LibraryErrorCode.invalidRootPath),
      ),
      '目录路径无效',
    );
    expect(
      describeUploadActionError(
        const LibraryException('x', code: LibraryErrorCode.rootNotFound),
      ),
      '媒体库文件夹不存在',
    );
    expect(
      describeUploadActionError(
        const LibraryException('x', code: LibraryErrorCode.invalidFavorite),
      ),
      '操作失败，请重试',
    );
    expect(
      describeUploadActionError(
        const UploadException('x', code: UploadErrorCode.uploadRootNotFound),
      ),
      contains('媒体库文件夹不存在'),
    );
    expect(
      describeUploadActionError(
        const UploadException('x', code: UploadErrorCode.uploadRequestConflict),
      ),
      '上传请求冲突',
    );
    expect(
      describeUploadActionError(
        const UploadException('x', code: UploadErrorCode.uploadOffsetMismatch),
      ),
      '上传进度不一致',
    );
    expect(
      describeUploadActionError(
        const UploadException('x', code: UploadErrorCode.invalidUploadTask),
      ),
      '任务数据无效',
    );
    expect(
      describeUploadSaveError(
        const UploadException('x', code: UploadErrorCode.uploadRootNotFound),
      ),
      '媒体库文件夹不存在',
    );
  });

  test('save error helper keeps service errors and generic fallback', () {
    expect(
      describeUploadSaveError(
        const UploadServiceException(500, 'INTERNAL_ERROR', 'boom'),
      ),
      '内部错误',
    );
    expect(describeUploadSaveError(const FormatException('x')), '操作失败，请重试');
  });
}
