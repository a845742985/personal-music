import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/src/rust/api/fs_ops.dart' as frb_fs;
import 'package:personal_music_pc/src/rust/api/upload.dart' as frb_upload;

/// Production [UploadPlatform] backed by the Rust `pm_audio` filesystem/hash/
/// upload-probe primitives through FRB (PC9-B → PC9 FRB bridge).
///
/// Rust never throws for expected filesystem failures: it returns structured
/// `kind`/Win32 codes in result DTOs, which are converted here to
/// [UploadPlatformException] with the matching [UploadPlatformError] and raw
/// OS code. Messages come from Rust (operation + base name + OS code only) or
/// are fixed local strings; this adapter never interpolates a path. Expected
/// `moveNoReplace` outcomes are returned as [MoveNoReplaceResult] values, not
/// thrown. Nothing in this class creates, writes, or scans a real library.
///
/// Inject into pc_core where the platform seam is accepted, for example:
/// `LibraryStore.open(..., uploadPlatform: const FrbUploadPlatform())`.
class FrbUploadPlatform implements UploadPlatform {
  const FrbUploadPlatform();

  static final RegExp _sha256Hex = RegExp(r'^[0-9a-f]{64}$');

  @override
  Future<DirProbe> probeDirectory(String path) async {
    final result = await frb_fs.probeDirectory(path: path);
    final error = result.error;
    if (error != null) throw _fromFsError(error);
    final probe = result.probe;
    if (probe == null || probe.canonicalPath.isEmpty) {
      throw const UploadPlatformException(UploadPlatformError.ioError);
    }
    return DirProbe(
      canonicalPath: probe.canonicalPath,
      driveKind: _driveKind(probe.driveKind),
      freeBytes: probe.freeBytes.toInt(),
      isReparsePoint: probe.isReparsePoint,
    );
  }

  @override
  Future<int> freeBytes(String path) async {
    // The Rust primitive requires an existing path; the UploadPlatform
    // contract allows a not-yet-created path when its volume exists. On
    // notFound, retry with the nearest existing ancestor (dirname keeps the
    // volume root stable), and keep the original error when none exists.
    var candidate = path;
    frb_fs.FsFreeBytesResult result = await frb_fs.freeBytes(path: candidate);
    while (result.error != null && result.error!.kind == 'notFound') {
      final parent = p.dirname(candidate);
      if (parent == candidate || parent.isEmpty) break;
      candidate = parent;
      result = await frb_fs.freeBytes(path: candidate);
    }
    final error = result.error;
    if (error != null) throw _fromFsError(error);
    final freeBytes = result.freeBytes;
    if (freeBytes == null) {
      throw const UploadPlatformException(UploadPlatformError.ioError);
    }
    return freeBytes.toInt();
  }

  @override
  Future<FileIdentity?> fileIdentity(String path) async {
    final identity = await frb_fs.fileIdentity(path: path);
    if (identity == null) return null;
    final value = FileIdentity(
      volumeSerialHex: identity.volumeSerialHex.toLowerCase(),
      fileIdHex: identity.fileIdHex.toLowerCase(),
    );
    // Missing/access-denied/unsupported filesystems are null from Rust; a
    // malformed value is treated the same way instead of leaking bad hex.
    return value.isWellFormed ? value : null;
  }

  @override
  Future<String> sha256File(String path) async {
    final result = await frb_fs.sha256File(path: path);
    final error = result.error;
    if (error != null) throw _fromFsError(error);
    final digest = result.sha256?.toLowerCase();
    if (digest == null || !_sha256Hex.hasMatch(digest)) {
      throw const UploadPlatformException(UploadPlatformError.ioError);
    }
    return digest;
  }

  @override
  Future<MoveNoReplaceResult> moveNoReplace(
    String srcPath,
    String dstPath,
  ) async {
    final result = await frb_fs.moveNoReplace(src: srcPath, dst: dstPath);
    final error = result.error;
    // `error` is only for rejected inputs (for example NUL) or non-Windows;
    // all Win32 rename results are in `outcome`.
    if (error != null) throw _fromFsError(error);
    final outcome = result.outcome;
    if (outcome == null) {
      throw const UploadPlatformException(UploadPlatformError.ioError);
    }
    switch (outcome.status) {
      case 'moved':
        return const MoveNoReplaceResult.moved();
      case 'alreadyExists':
        return const MoveNoReplaceResult.alreadyExists();
      case 'crossVolume':
        return const MoveNoReplaceResult.crossVolume();
      case 'denied':
        return MoveNoReplaceResult(
          MoveNoReplaceStatus.denied,
          osErrorCode: outcome.osErrorCode,
        );
      case 'failed':
        return MoveNoReplaceResult.failed(outcome.osErrorCode ?? 0);
      default:
        // Unknown status from a future Rust version: keep the OS code and
        // surface it as a generic failure rather than guessing.
        return MoveNoReplaceResult.failed(outcome.osErrorCode ?? 0);
    }
  }

  @override
  Future<AudioUploadInspection> inspectUpload(String path) async {
    final result = await frb_upload.inspectUpload(path: path);
    final error = result.error;
    if (error != null) throw _fromProbeError(error);
    final inspection = result.inspection;
    if (inspection == null) {
      throw const UploadPlatformException(UploadPlatformError.ioError);
    }
    // The stable `reason` code (UNSUPPORTED_EXTENSION, EXTENSION_MISMATCH,
    // UNRECOGNIZED_CONTENT, ...) has no field on AudioUploadInspection; it
    // stays available on the generated `frb_upload.inspectUpload` DTO.
    return AudioUploadInspection(
      detectedFormat: inspection.detectedFormat,
      extensionMatches: inspection.extensionMatches,
      playable: inspection.playable,
      tagsReadable: inspection.tagReadable,
    );
  }

  @override
  Future<String?> knownMusicDirectory() async {
    final value = await frb_fs.knownMusicDirectory();
    if (value == null) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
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

  static UploadPlatformException _fromFsError(frb_fs.FsErrorInfo error) {
    final mapped = switch (error.kind) {
      'notFound' => UploadPlatformError.notFound,
      'notDirectory' => UploadPlatformError.notDirectory,
      'permissionDenied' || 'sharingViolation' =>
        UploadPlatformError.noPermission,
      'invalidInput' => UploadPlatformError.invalidPath,
      'unsupportedPlatform' => UploadPlatformError.unsupported,
      _ => UploadPlatformError.ioError,
    };
    return UploadPlatformException(
      mapped,
      osErrorCode: error.win32Code,
      message: _safeMessage(error.message, error.kind),
    );
  }

  static UploadPlatformException _fromProbeError(
    frb_upload.UploadProbeErrorInfo error,
  ) {
    final mapped = switch (error.kind) {
      'notFound' => UploadPlatformError.notFound,
      'notAFile' => UploadPlatformError.ioError,
      'permissionDenied' => UploadPlatformError.noPermission,
      'invalidInput' => UploadPlatformError.invalidPath,
      _ => UploadPlatformError.ioError,
    };
    return UploadPlatformException(
      mapped,
      osErrorCode: error.win32Code,
      message: _safeMessage(error.message, error.kind),
    );
  }

  /// Rust messages are already base-name-only; as defence in depth, drop any
  /// message that looks like it carries a path separator or drive-absolute
  /// path, falling back to the stable error kind.
  static String _safeMessage(String raw, String fallback) {
    if (raw.contains('/') || raw.contains('\\')) return fallback;
    if (RegExp(r'[A-Za-z]:[\\/]').hasMatch(raw)) return fallback;
    return raw;
  }
}
