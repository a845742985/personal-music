import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/src/rust/api/fs_ops.dart' as frb_fs;
import 'package:personal_music_pc/src/rust/api/tag_write.dart' as frb_tag;

/// Production [TagWritePlatform] backed by the Rust `pm_audio` tag write-back
/// and filesystem primitives through FRB (WB FRB API → WB-A service).
///
/// The Rust layer never throws for expected failures: every result carries a
/// structured `error` DTO (or a diagnostic `outcome` for ReplaceFileW), which
/// this adapter converts to [TagWritePlatformException] while preserving the
/// stable wire code and raw OS code. Messages come from Rust (fixed safe text
/// or operation + base name + OS code only) or from fixed local strings; this
/// adapter never interpolates a path and drops any message that looks like it
/// carries a path separator, a drive-absolute prefix or a NUL byte. This is
/// defence in depth: platform errors eventually reach the tag journal and may
/// be shown in UI.
///
/// Inject into pc_core where the platform seam is accepted, for example:
/// `TagWriteService(store: store, platform: const FrbTagWritePlatform(), ...)`.
/// Nothing in this class creates, writes, scans or deletes a real library file
/// by itself; all mutations are the explicit primitives delegated to Rust.
class FrbTagWritePlatform implements TagWritePlatform {
  const FrbTagWritePlatform();

  static final RegExp _sha256Hex = RegExp(r'^[0-9a-f]{64}$');
  static final RegExp _volumeSerialHex = RegExp(r'^[0-9a-f]{16}$');
  static final RegExp _fileIdHex = RegExp(r'^[0-9a-f]{32}$');
  static final RegExp _driveRelative = RegExp(r'(^|[\s"\x27(\[])[A-Za-z]:');

  @override
  Future<TagCapabilities> capabilities(String path) {
    return _guard(() async {
      final result = await frb_tag.tagCapabilities(path: path);
      final error = result.error;
      if (error != null) throw _fromTagError(error);
      final value = result.value;
      if (value == null) {
        throw const TagWritePlatformException(
          TagWriteErrorCodes.fsError,
          message: 'tag capabilities returned no result',
        );
      }
      return TagCapabilities(
        readable: value.readable,
        writable: value.writable,
        playable: value.playable,
        format: value.format,
        reason: value.reason,
        encodingStatus: value.encodingStatus,
        encodingSuspiciousFrames: value.encodingSuspiciousFrames,
        coverWritable: value.coverWritable,
        coverReason: value.coverReason,
        fields: List<String>.unmodifiable(value.fields),
      );
    });
  }

  @override
  Future<TagWriteTempResult> writeTemp(
    String sourcePath,
    String tempPath,
    TagFieldChanges changes,
    TagCoverWrite cover,
  ) {
    return _guard(() async {
      final input = frb_tag.TagChangesInput(
        changedFields: changes.changes.keys.toList(growable: false),
        title: changes.changes['title'],
        artist: changes.changes['artist'],
        album: changes.changes['album'],
        genre: changes.changes['genre'],
        year: changes.changes['year'],
        trackNumber: changes.changes['trackNumber'],
      );
      final coverInput = frb_tag.CoverInput(
        action: cover.action.name,
        path: cover.coverJpegPath,
      );
      final result = await frb_tag.tagWriteTemp(
        source: sourcePath,
        temp: tempPath,
        changes: input,
        cover: coverInput,
      );
      final error = result.error;
      if (error != null) throw _fromTagError(error);
      final value = result.value;
      if (value == null) {
        throw const TagWritePlatformException(
          TagWriteErrorCodes.fsError,
          message: 'tag write returned no result',
        );
      }
      return TagWriteTempResult(
        writtenSha256: value.writtenSha256,
        sizeBytes: value.sizeBytes.toInt(),
        format: value.format,
        changedFields: List<String>.unmodifiable(value.changedFields),
        coverAction: value.coverAction,
      );
    });
  }

  @override
  Future<Uint8List?> readWrittenCover(String path) {
    return _guard(() async {
      final result = await frb_tag.readWrittenCover(path: path);
      final error = result.error;
      if (error != null) throw _fromTagError(error);
      return result.bytes;
    });
  }

  @override
  Future<String> sha256File(String path) {
    return _guard(() async {
      final result = await frb_fs.sha256File(path: path);
      final error = result.error;
      if (error != null) throw _fromFsError(error);
      final digest = result.sha256?.toLowerCase();
      if (digest == null || !_sha256Hex.hasMatch(digest)) {
        throw const TagWritePlatformException(
          TagWriteErrorCodes.fsError,
          message: 'streaming hash returned an invalid digest',
        );
      }
      return digest;
    });
  }

  @override
  Future<FileIdentity?> fileIdentity(String path) {
    return _guard(() async {
      final identity = await frb_fs.fileIdentity(path: path);
      if (identity == null) return null;
      final volume = identity.volumeSerialHex.toLowerCase();
      final fileId = identity.fileIdHex.toLowerCase();
      // Missing paths, access-denied files and unsupported filesystems are
      // null from Rust; a malformed value is treated the same way instead of
      // leaking bad hex into the journal.
      if (!_volumeSerialHex.hasMatch(volume) || !_fileIdHex.hasMatch(fileId)) {
        return null;
      }
      final value = FileIdentity(volumeSerialHex: volume, fileIdHex: fileId);
      return value.isWellFormed ? value : null;
    });
  }

  @override
  Future<int> freeBytes(String path) {
    return _guard(() async {
      // The Rust primitive requires an existing path; the platform contract
      // allows a not-yet-created path while its volume exists. On notFound,
      // retry with the nearest existing ancestor and keep the last error when
      // no ancestor exists.
      var candidate = path;
      var result = await frb_fs.freeBytes(path: candidate);
      while (result.error != null && result.error!.kind == 'notFound') {
        final parent = p.dirname(candidate);
        if (parent == candidate || parent.isEmpty) break;
        candidate = parent;
        result = await frb_fs.freeBytes(path: candidate);
      }
      final error = result.error;
      if (error != null) throw _fromFsError(error);
      final free = result.freeBytes;
      if (free == null) {
        throw const TagWritePlatformException(
          TagWriteErrorCodes.fsError,
          message: 'free space query returned no result',
        );
      }
      return free.toInt();
    });
  }

  @override
  Future<DirProbe> probeDirectory(String path) {
    return _guard(() async {
      final result = await frb_fs.probeDirectory(path: path);
      final error = result.error;
      if (error != null) throw _fromFsError(error);
      final probe = result.probe;
      if (probe == null || probe.canonicalPath.isEmpty) {
        throw const TagWritePlatformException(
          TagWriteErrorCodes.fsError,
          message: 'directory probe returned no result',
        );
      }
      return DirProbe(
        canonicalPath: probe.canonicalPath,
        driveKind: _driveKind(probe.driveKind),
        freeBytes: probe.freeBytes.toInt(),
        isReparsePoint: probe.isReparsePoint,
      );
    });
  }

  @override
  Future<TagReplaceOutcome> replaceTarget(
    String targetPath,
    String tempPath,
    String backupPath,
  ) {
    return _guard(() async {
      final result = await frb_tag.tagReplace(
        target: targetPath,
        temp: tempPath,
        backup: backupPath,
      );
      final error = result.error;
      if (error != null) throw _fromTagError(error);
      final outcome = result.outcome;
      if (outcome == null) {
        throw const TagWritePlatformException(
          TagWriteErrorCodes.replaceFailed,
          message: 'ReplaceFileW outcome unavailable',
        );
      }
      return TagReplaceOutcome(
        succeeded: outcome.succeeded,
        win32Code: outcome.win32Code,
        hresult: outcome.hresult,
      );
    });
  }

  @override
  Future<bool> rollback(String backupPath, String targetPath) {
    return _guard(() async {
      final result = await frb_tag.tagRollback(
        backup: backupPath,
        target: targetPath,
      );
      final error = result.error;
      if (error != null) throw _fromTagError(error);
      if (result.ok) return true;
      throw const TagWritePlatformException(
        TagWriteErrorCodes.fsError,
        message: 'rollback move failed',
      );
    });
  }

  /// Converts an unexpected FRB/runtime failure into the platform exception
  /// type so callers never see a raw FRB exception.
  static Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on TagWritePlatformException {
      rethrow;
    } catch (_) {
      throw const TagWritePlatformException(
        TagWriteErrorCodes.fsError,
        message: 'native tag operation failed',
      );
    }
  }

  static UploadDriveKind _driveKind(String value) {
    switch (value) {
      case 'fixed':
        return UploadDriveKind.fixed;
      case 'removable':
        return UploadDriveKind.removable;
      case 'remote':
        return UploadDriveKind.remote;
      default:
        // ramdisk / cdrom / unknown are not distinguished by the contract.
        return UploadDriveKind.unknown;
    }
  }

  static TagWritePlatformException _fromTagError(
    frb_tag.TagWriteErrorInfo error,
  ) {
    final code = error.code.isEmpty ? TagWriteErrorCodes.fsError : error.code;
    return TagWritePlatformException(
      code,
      message: _safeMessage(error.message, code),
      osCode: error.osCode,
    );
  }

  static TagWritePlatformException _fromFsError(frb_fs.FsErrorInfo error) {
    final code = switch (error.kind) {
      'notFound' => TagWriteErrorCodes.trackMissing,
      'permissionDenied' => TagWriteErrorCodes.accessDenied,
      'sharingViolation' => TagWriteErrorCodes.fileLocked,
      'alreadyExists' => TagWriteErrorCodes.alreadyExists,
      'crossVolume' => TagWriteErrorCodes.crossVolume,
      'notDirectory' || 'invalidInput' => TagWriteErrorCodes.invalidPath,
      _ => TagWriteErrorCodes.fsError,
    };
    return TagWritePlatformException(
      code,
      message: _safeMessage(error.message, code),
      osCode: error.win32Code,
    );
  }

  /// Rust messages are already fixed/base-name safe. As defence in depth, any
  /// message that could carry a path separator, a drive prefix or a NUL byte
  /// falls back to the stable error code only.
  static String _safeMessage(String raw, String code) {
    final fallback = code.isEmpty ? TagWriteErrorCodes.fsError : code;
    final message = raw.trim();
    if (message.isEmpty) return fallback;
    if (message.contains('/') ||
        message.contains('\\') ||
        message.contains('\u0000') ||
        _driveRelative.hasMatch(message)) {
      return fallback;
    }
    return message;
  }
}
