import 'upload_models.dart';

/// OS / filesystem capabilities injected into pc_core. The app layer adapts
/// this interface to Rust/FRB (PC9-B); pc_core never imports FRB. Tests use a
/// pure-Dart fake.
///
/// Contract notes:
/// - Implementations never expose full paths in exception messages or logs.
/// - `probeDirectory` resolves junctions/symlinks/mapped drives and returns
///   the canonical path (no `\\\\?\\` prefix). Missing/mis-typed/unreadable paths
///   throw [UploadPlatformException] with the matching [UploadPlatformError].
/// - `moveNoReplace` never overwrites an existing destination and returns
///   structured outcomes instead of throwing for expected rename results.
abstract class UploadPlatform {
  /// Resolves [path] and reports its canonical path, volume kind and free
  /// space. Does not create, write or probe write access.
  ///
  /// Throws [UploadPlatformException] with [UploadPlatformError.notFound],
  /// [UploadPlatformError.notDirectory], [UploadPlatformError.noPermission],
  /// [UploadPlatformError.invalidPath] or [UploadPlatformError.ioError].
  Future<DirProbe> probeDirectory(String path);

  /// Free bytes for the volume containing [path] (which need not exist when
  /// the volume does). Throws [UploadPlatformException] on failure.
  Future<int> freeBytes(String path);

  /// `FILE_ID_INFO` identity for the file at [path], or null when identity is
  /// unavailable (unsupported filesystem, file missing, access denied).
  /// Returned hex strings must be lowercase and well-formed
  /// ([FileIdentity.isWellFormed]).
  Future<FileIdentity?> fileIdentity(String path);

  /// Streams the file at [path] through SHA-256 and returns 64 lowercase hex
  /// characters. Must not load the whole file into memory. Throws
  /// [UploadPlatformException] on read failure.
  Future<String> sha256File(String path);

  /// Renames [srcPath] to [dstPath] without replacing an existing destination
  /// (Win32 `MoveFileExW(flags=0)` semantics on Windows). Returns
  /// [MoveNoReplaceStatus.moved] on success, [MoveNoReplaceStatus.alreadyExists]
  /// for 183/80, [MoveNoReplaceStatus.crossVolume] for 17, or another status
  /// with an OS code. [srcPath] and [dstPath] are absolute paths.
  Future<MoveNoReplaceResult> moveNoReplace(String srcPath, String dstPath);

  /// Sniffs [path]'s content and reports container/extension/playability/tag
  /// readability. Acceptable content is limited to mp3, flac, wav, ape and
  /// opus (generic .ogg is rejected). Returns an [AudioUploadInspection] even
  /// for unrecognized/unsupported content; throws [UploadPlatformException]
  /// only when the file cannot be read.
  Future<AudioUploadInspection> inspectUpload(String path);

  /// KnownFolder Music directory (with a sensible fallback), or null when it
  /// cannot be determined. Must not create directories.
  Future<String?> knownMusicDirectory();
}
