import 'dart:typed_data';

import '../upload/upload_models.dart' show DirProbe, FileIdentity;
import 'tag_write_models.dart';

/// Structured failure from a [TagWritePlatform] implementation. [code] uses
/// the WB-B/FRB spellings (for example ACCESS_DENIED, READBACK_MISMATCH,
/// INVALID_FIELDS, ENCODING_SUSPECTED); [message] must be safe to show/log and
/// must never contain full paths, raw tag values or cover bytes.
class TagWritePlatformException implements Exception {
  const TagWritePlatformException(this.code, {this.message, this.osCode});

  final String code;
  final String? message;
  final int? osCode;

  @override
  String toString() {
    final detail = message == null ? '' : ': $message';
    return 'TagWritePlatformException($code)$detail';
  }
}

/// OS/file capabilities required by [TagWriteService]. Implemented by the app
/// layer over FRB (WB FRB API tag_capabilities/tag_write_temp/tag_replace/
/// tag_rollback/read_written_cover plus fs_ops identity, streaming SHA, free
/// bytes and directory probing). pc_core never imports FRB; tests inject a
/// fake that operates on real temporary files.
///
/// Contract:
/// - All methods are asynchronous and may run on a worker thread.
/// - capabilities throws [TagWritePlatformException] for TRACK_MISSING or
///   IO failures; it never writes.
/// - writeTemp must not modify [sourcePath], must not overwrite an existing
///   [tempPath], writes the copy + lofty changes + read-back verification,
///   fsyncs, computes the written SHA-256 and removes its temp on failure.
///   [TagCoverWrite.coverJpegPath] is an already normalized staged JPEG (Set).
/// - replaceTarget wraps ReplaceFileW(target, temp, backup); its return is
///   diagnostic only: callers always re-read target hashes/identity.
/// - rollback(backup, target) moves backup over target with replace-existing;
///   callers validate the backup hash/identity and paths first.
/// - sha256File is streaming (lowercase 64 hex); fileIdentity returns
///   lowercase 16/32 hex or null when the filesystem cannot provide it;
///   probeDirectory returns canonical path / reparse flag / free bytes.
abstract class TagWritePlatform {
  Future<TagCapabilities> capabilities(String path);

  Future<TagWriteTempResult> writeTemp(
    String sourcePath,
    String tempPath,
    TagFieldChanges changes,
    TagCoverWrite cover,
  );

  Future<Uint8List?> readWrittenCover(String path);

  Future<String> sha256File(String path);

  Future<FileIdentity?> fileIdentity(String path);

  Future<int> freeBytes(String path);

  Future<DirProbe> probeDirectory(String path);

  Future<TagReplaceOutcome> replaceTarget(
    String targetPath,
    String tempPath,
    String backupPath,
  );

  Future<bool> rollback(String backupPath, String targetPath);
}
