/// Machine-readable reasons a library operation can fail.
enum LibraryErrorCode {
  invalidRootPath,
  duplicateRoot,
  nestedRoot,
  rootNotFound,
  rootUnavailable,
  scanFailed,
  invalidCursor,
  invalidOrder,
  orderConflict,
  invalidPlaybackState,
  invalidPlaylist,
  playlistNotFound,
  playlistConflict,
  invalidFavorite,
  invalidRecent,
}

/// Failure of a library operation. Messages are safe for UI display and never
/// contain the pairing PIN or other credentials.
class LibraryException implements Exception {
  const LibraryException(
    this.message, {
    this.code = LibraryErrorCode.scanFailed,
  });

  final String message;
  final LibraryErrorCode code;

  @override
  String toString() => 'LibraryException(${code.name}): $message';
}
