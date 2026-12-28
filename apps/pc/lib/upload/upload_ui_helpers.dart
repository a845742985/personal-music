import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:pc_core/pc_core.dart';

/// Picks an existing directory for uploads (native folder picker in
/// production; tests inject a recorder/canceller).
typedef UploadDirectoryPicker = Future<String?> Function();

/// Opens an upload target folder in the system file manager.
///
/// Production hands the path to `explorer.exe` as a single argument (never a
/// shell string) so spaces, `&`, `%` and UNC paths stay intact.
typedef UploadFolderOpener = Future<void> Function(String path);

/// Whether [path] currently exists as a folder (drives "打开文件夹" and the
/// "未创建" hint).
typedef UploadFolderExists = bool Function(String path);

/// Rescans a newly created upload root after `saveUploadDir` returned a
/// `newRoot` plan. The shell wires this to `LibraryStore.rescanRoot` with the
/// same metadata reader used for manual scans.
typedef UploadRootRescanner = Future<ScanSummary> Function(String rootId);

/// Default picker: the existing `file_selector` folder picker. It only returns
/// existing directories and returns null when the user cancels.
Future<String?> pickUploadDirectoryWithFileSelector() {
  return getDirectoryPath(confirmButtonText: '选择上传目录');
}

/// Argument vector for `explorer.exe`: one literal path, never shell syntax.
List<String> buildExplorerArguments(String path) => <String>[path];

/// Opens [path] with `explorer.exe` using a detached process and a safe
/// argument list (no shell). Windows-only, like the app.
Future<void> openUploadFolderInExplorer(String path) async {
  if (!Platform.isWindows) {
    throw UnsupportedError(
      'Opening folders with explorer.exe requires Windows.',
    );
  }
  await Process.start(
    'explorer.exe',
    buildExplorerArguments(path),
    mode: ProcessStartMode.detached,
  );
}

/// Default folder-existence check (read-only stat).
bool defaultUploadFolderExists(String path) => Directory(path).existsSync();

/// Chinese state label for upload tasks (design §7).
String uploadTaskStateLabel(UploadTaskState state) => switch (state) {
  UploadTaskState.receiving => '接收中',
  UploadTaskState.merging => '合并中',
  UploadTaskState.completed => '已完成',
  UploadTaskState.duplicate => '已存在',
  UploadTaskState.failed => '失败',
  UploadTaskState.aborted => '已取消',
  UploadTaskState.expired => '已过期',
};

/// Action label for the single safe action of a task state (design §7).
String uploadTaskActionLabel(UploadTaskState state) => switch (state) {
  UploadTaskState.receiving => '取消上传',
  UploadTaskState.merging => '重新入库',
  UploadTaskState.failed ||
  UploadTaskState.aborted ||
  UploadTaskState.expired => '清理',
  UploadTaskState.completed || UploadTaskState.duplicate => '打开文件夹',
};

/// Chinese explanation for a persisted `upload_tasks.error_code` (or an
/// `UploadServiceException.code`). Unknown codes fall back to the raw code.
String uploadTaskErrorLabel(String? code) => switch (code) {
  null => '未知错误',
  'UPLOAD_CHECKSUM_MISMATCH' => '文件校验失败（大小或 SHA-256 不一致）',
  'UPLOAD_UNSUPPORTED_MEDIA' => '不支持的音频文件或无法读取音频信息',
  'UPLOAD_DIR_UNAVAILABLE' => '保存目录不可用（目录或媒体库文件夹缺失/无效）',
  'UPLOAD_IO_ERROR' => '文件读写失败',
  'UPLOAD_INSUFFICIENT_SPACE' => '磁盘空间不足',
  'UPLOAD_INVALID_FILE_NAME' => '文件名无效',
  'UPLOAD_STATE_CONFLICT' => '任务状态冲突',
  'UPLOAD_INCOMPLETE' => '上传尚未完成',
  'UPLOAD_OFFSET_MISMATCH' => '上传进度不一致',
  'UPLOAD_REQUEST_CONFLICT' => '上传请求冲突',
  'UPLOAD_NOT_FOUND' => '上传任务不存在',
  'UPLOAD_EXPIRED' => '上传任务已过期',
  'UPLOAD_FORBIDDEN_REMOTE' => '仅允许局域网内设备上传',
  'INVALID_REQUEST' => '请求无效',
  'PAYLOAD_TOO_LARGE' => '文件过大',
  'INTERNAL_ERROR' => '内部错误',
  _ => '未知错误（$code）',
};

/// Chinese mapping for a directory-validation rejection. Never touches data.
String uploadDirErrorLabel(UploadDirError error) => switch (error) {
  UploadDirError.invalidPath => '目录路径无效（不支持相对路径、“..”、非法字符或过长路径）。',
  UploadDirError.notExists => '目录不存在。',
  UploadDirError.notDirectory => '所选路径不是文件夹。',
  UploadDirError.noPermission => '没有访问或写入该目录的权限。',
  UploadDirError.diskRoot => '不能使用磁盘根目录或网络共享根目录，请选择其中的子文件夹。',
  UploadDirError.systemProtected =>
    '该目录受系统保护（如 Windows、Program Files、ProgramData、用户主目录或 AppData），请选择其他文件夹。',
  UploadDirError.ancestorOfRoot => '该目录包含已有媒体库文件夹，不能作为上传目录；请选择该媒体库文件夹本身或其子文件夹。',
};

/// Non-blocking warnings shown in the confirmation dialog (design §4.2).
String uploadDirWarningLabel(UploadDirWarning warning) => switch (warning) {
  UploadDirWarning.removable => '可移动磁盘：设备断开时上传会失败。',
  UploadDirWarning.unc => '网络位置（UNC 或映射的网络盘）：网络断开时上传会失败。',
  UploadDirWarning.cloud => '云同步目录（如 OneDrive）：系统会把文件同步到云端，可能不符合本地优先预期。',
};

/// Fixed confirmation copy required before `saveUploadDir` writes anything.
const String uploadDirConfirmNotice =
    '此目录将加入媒体库；其中已有的音频也会被扫描，目录中未识别的文件不会移动或删除。';

/// Short kind text for the confirmation dialog.
String uploadDirKindLabel(UploadDirKind? kind) => switch (kind) {
  UploadDirKind.insideRoot => '将复用已有媒体库文件夹',
  UploadDirKind.newRoot => '将新建上传目录（加入媒体库）',
  null => '无法使用此目录',
};

/// Human-readable byte count (binary units) for upload progress.
String formatUploadByteCount(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = <String>['KiB', 'MiB', 'GiB', 'TiB'];
  var value = bytes.toDouble();
  var unit = -1;
  do {
    value /= 1024;
    unit++;
  } while (value >= 1024 && unit < units.length - 1);
  return '${value.toStringAsFixed(1)} ${units[unit]}';
}

/// Integer percentage clamped to 0..100.
int uploadTaskProgressPercent(UploadTask task) {
  if (task.sizeBytes <= 0) return 0;
  return ((task.offsetBytes * 100) ~/ task.sizeBytes).clamp(0, 100);
}

/// `offset / size (percent)` line for receiving/merging tasks.
String uploadTaskProgressLabel(UploadTask task) =>
    '${formatUploadByteCount(task.offsetBytes)} / '
    '${formatUploadByteCount(task.sizeBytes)}'
    '（${uploadTaskProgressPercent(task)}%）';

String _two(int value) => value.toString().padLeft(2, '0');

/// Local `yyyy-MM-dd HH:mm` for terminal timestamps (`completedAt`).
String formatUploadDateTime(DateTime value) {
  final local = value.toLocal();
  return '${local.year}-${_two(local.month)}-${_two(local.day)} '
      '${_two(local.hour)}:${_two(local.minute)}';
}

/// Local `HH:mm:ss` used for the task-list refresh time.
String formatUploadClockTime(DateTime value) {
  final local = value.toLocal();
  return '${_two(local.hour)}:${_two(local.minute)}:${_two(local.second)}';
}

/// Friendly one-line reason for a failed upload action/recovery. Messages are
/// stable Chinese UI copy; raw exception text is never shown.
String describeUploadActionError(Object error) {
  if (error is UploadServiceException) return uploadTaskErrorLabel(error.code);
  if (error is UploadException) {
    return switch (error.code) {
      UploadErrorCode.uploadTaskNotFound => '上传任务不存在',
      UploadErrorCode.uploadStateConflict => '任务状态已变化，请刷新后重试',
      UploadErrorCode.uploadRequestConflict => '上传请求冲突',
      UploadErrorCode.uploadOffsetMismatch => '上传进度不一致',
      UploadErrorCode.uploadRootNotFound => '保存目录不可用（媒体库文件夹不存在）',
      UploadErrorCode.invalidUploadTask => '任务数据无效',
    };
  }
  if (error is LibraryException) {
    return switch (error.code) {
      LibraryErrorCode.rootNotFound => '媒体库文件夹不存在',
      LibraryErrorCode.duplicateRoot ||
      LibraryErrorCode.nestedRoot => '该目录与已有媒体库文件夹冲突，请重新选择',
      LibraryErrorCode.invalidRootPath => '目录路径无效',
      LibraryErrorCode.rootUnavailable => '媒体库文件夹不可用',
      _ => '操作失败，请重试',
    };
  }
  return '操作失败，请重试';
}

/// Friendly failure text for saving a directory plan (inline in the dialog).
String describeUploadSaveError(Object error) {
  if (error is UploadException) {
    return switch (error.code) {
      UploadErrorCode.uploadRootNotFound => '媒体库文件夹不存在',
      UploadErrorCode.invalidUploadTask => '目录与已有媒体库文件夹冲突，请重新选择',
      _ => '无法保存上传目录，请重试',
    };
  }
  return describeUploadActionError(error);
}
