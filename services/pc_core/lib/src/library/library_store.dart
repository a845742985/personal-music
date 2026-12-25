import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;

import 'app_database.dart';
import 'cover_cache.dart';
import 'errors.dart';
import 'ids.dart';
import 'models.dart';

/// Maximum length of a stored scan error text.
const int maxScanErrorTextLength = 4000;

const Set<String> _supportedAudioExtensions = <String>{'.mp3', '.flac', '.wav'};

/// Library storage, manual scanning, and cover cache orchestration.
///
/// The store is the single writer for the [AppDatabase]. Mutating operations
/// (adding roots and scanning) are serialized in call order; queries may run at
/// any time. There are no timers or file watchers: scans happen only when the
/// caller invokes [rescanRoot] or [rescanAll].
class LibraryStore {
  LibraryStore._(this._db, this._coverCache);

  /// Opens (and, when needed, creates) a persistent database at [databasePath]
  /// and a cover cache directory at [coverCacheDir].
  static Future<LibraryStore> open({
    required String databasePath,
    required String coverCacheDir,
  }) async {
    final databaseFile = File(p.normalize(p.absolute(databasePath)));
    await databaseFile.parent.create(recursive: true);
    final coverCache = CoverCache(coverCacheDir);
    return LibraryStore._(
      AppDatabase(NativeDatabase(databaseFile)),
      coverCache,
    );
  }

  /// Opens an in-memory database for tests or ephemeral use. [coverCacheDir]
  /// is still a real directory for cover files.
  static Future<LibraryStore> openInMemory({
    required String coverCacheDir,
  }) async {
    final coverCache = CoverCache(coverCacheDir);
    return LibraryStore._(AppDatabase(NativeDatabase.memory()), coverCache);
  }

  final AppDatabase _db;
  final CoverCache _coverCache;
  Future<void> _serialTail = Future<void>.value();

  /// Absolute path of the directory holding content-addressed cover files.
  String get coverCacheDir => _coverCache.directoryPath;

  /// Absolute path of the cached cover for [track], or null when it has none.
  String? coverFilePath(LibraryTrack track) {
    final relativePath = track.coverRelPath;
    if (relativePath == null) return null;
    return _coverCache.pathFor(relativePath);
  }

  /// Waits for queued mutations and closes the database. Do not use the store
  /// after this completes.
  Future<void> close() async {
    await _serialTail;
    await _db.close();
  }

  /// Adds a normalized, existing directory as a root. Does not scan it.
  ///
  /// Duplicate roots and roots nested in either direction are rejected
  /// ([LibraryErrorCode.duplicateRoot], [LibraryErrorCode.nestedRoot]).
  /// Path comparison is case-insensitive on Windows.
  Future<LibraryRoot> addRoot(String path) {
    return _serialized(() => _addRoot(path));
  }

  /// Lists roots ordered by normalized path.
  Future<List<LibraryRoot>> listRoots() async {
    final rows = await (_db.select(
      _db.libraryRoots,
    )..orderBy([(t) => OrderingTerm.asc(t.path)])).get();
    return rows.map(_mapRoot).toList(growable: false);
  }

  /// Manually scans [rootId] with [metadataReader].
  ///
  /// New and size/mtime-changed files are passed to the reader with
  /// `includeCover: true`; unchanged files skip the reader. Removed files keep
  /// their row, ID, and metadata with `isMissing = true`. A failure for one
  /// file is counted and recorded without aborting the scan.
  Future<ScanSummary> rescanRoot(
    String rootId,
    AudioMetadataReader metadataReader,
  ) {
    return _serialized(() => _rescanRoot(rootId, metadataReader));
  }

  /// Manually scans every root in normalized-path order.
  ///
  /// Roots are scanned sequentially. A fatal failure aborts the remaining roots
  /// and is rethrown; completed roots keep their recorded scan runs.
  Future<List<ScanSummary>> rescanAll(AudioMetadataReader metadataReader) {
    return _serialized(() async {
      final roots = await (_db.select(
        _db.libraryRoots,
      )..orderBy([(t) => OrderingTerm.asc(t.path)])).get();
      final summaries = <ScanSummary>[];
      for (final root in roots) {
        summaries.add(await _rescanRoot(root.id, metadataReader));
      }
      return summaries;
    });
  }

  /// Lists all tracks, including rows currently marked as missing, ordered by
  /// root id and relative path.
  Future<List<LibraryTrack>> listTracks() async {
    final rows =
        await (_db.select(_db.tracks)..orderBy([
              (t) => OrderingTerm.asc(t.rootId),
              (t) => OrderingTerm.asc(t.relativePath),
            ]))
            .get();
    return rows.map(_mapTrack).toList(growable: false);
  }

  /// Looks up one track by its stable ID, or returns null when unknown.
  Future<LibraryTrack?> getTrack(String trackId) async {
    final row = await (_db.select(
      _db.tracks,
    )..where((t) => t.id.equals(trackId))).getSingleOrNull();
    return row == null ? null : _mapTrack(row);
  }

  /// Lists scan history with the newest run first.
  Future<List<ScanSummary>> listScanRuns() async {
    final rows = await (_db.select(
      _db.scanRuns,
    )..orderBy([(t) => OrderingTerm.desc(t.rowId)])).get();
    return rows.map(_mapScanRun).toList(growable: false);
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final previous = _serialTail;
    final result = previous.then((_) => action());
    _serialTail = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return result;
  }

  Future<LibraryRoot> _addRoot(String path) async {
    if (path.trim().isEmpty) {
      throw const LibraryException(
        'Root path must not be empty.',
        code: LibraryErrorCode.invalidRootPath,
      );
    }
    final normalized = p.normalize(p.absolute(path));
    final FileSystemEntityType type;
    try {
      type = await FileSystemEntity.type(normalized, followLinks: true);
    } on FileSystemException {
      throw const LibraryException(
        'Root path could not be read.',
        code: LibraryErrorCode.invalidRootPath,
      );
    }
    if (type != FileSystemEntityType.directory) {
      throw const LibraryException(
        'Root path must be an existing directory.',
        code: LibraryErrorCode.invalidRootPath,
      );
    }

    final existing = await _db.select(_db.libraryRoots).get();
    for (final row in existing) {
      if (_samePath(row.path, normalized)) {
        throw const LibraryException(
          'Library root already exists.',
          code: LibraryErrorCode.duplicateRoot,
        );
      }
    }
    for (final row in existing) {
      if (_isNested(row.path, normalized) || _isNested(normalized, row.path)) {
        throw const LibraryException(
          'Library roots must not be nested.',
          code: LibraryErrorCode.nestedRoot,
        );
      }
    }

    final row = LibraryRootRow(
      id: generateUuidV4(),
      path: normalized,
      createdAt: _now(),
      lastScanAt: null,
    );
    await _db.into(_db.libraryRoots).insert(row);
    return _mapRoot(row);
  }

  Future<ScanSummary> _rescanRoot(
    String rootId,
    AudioMetadataReader metadataReader,
  ) async {
    final rootRow = await (_db.select(
      _db.libraryRoots,
    )..where((t) => t.id.equals(rootId))).getSingleOrNull();
    if (rootRow == null) {
      throw const LibraryException(
        'Library root not found.',
        code: LibraryErrorCode.rootNotFound,
      );
    }

    final startedAt = _now();
    final runId = generateUuidV4();

    final List<_ScannedFile> files;
    try {
      files = await _listMediaFiles(rootRow.path);
    } on LibraryException catch (error) {
      await _recordFailedScan(
        rootId: rootId,
        runId: runId,
        startedAt: startedAt,
        error: error,
      );
      rethrow;
    } catch (_) {
      final failure = LibraryException(
        'Failed to scan the library root.',
        code: LibraryErrorCode.scanFailed,
      );
      await _recordFailedScan(
        rootId: rootId,
        runId: runId,
        startedAt: startedAt,
        error: failure,
      );
      throw failure;
    }

    try {
      return await _db.transaction(() async {
        final existingRows = await (_db.select(
          _db.tracks,
        )..where((t) => t.rootId.equals(rootId))).get();
        final rowsByPath = <String, TrackRow>{
          for (final row in existingRows) row.relativePath: row,
        };
        final seenPaths = <String>{};
        final errors = <String>[];
        final scanTime = _now();

        var added = 0;
        var updated = 0;
        var unchanged = 0;

        for (final file in files) {
          final existing = rowsByPath[file.relativePath];

          final FileStat stat;
          try {
            stat = await File(file.absolutePath).stat();
          } on FileSystemException catch (error) {
            errors.add(_formatFileError(file.relativePath, error));
            if (existing != null) seenPaths.add(file.relativePath);
            continue;
          }
          if (stat.type != FileSystemEntityType.file) {
            errors.add('${file.relativePath}: not a regular file');
            if (existing != null) seenPaths.add(file.relativePath);
            continue;
          }

          final size = stat.size;
          final mtimeNs = stat.modified.microsecondsSinceEpoch * 1000;

          if (existing != null &&
              existing.fileSize == size &&
              existing.fileMtimeNs == mtimeNs) {
            seenPaths.add(file.relativePath);
            unchanged++;
            if (existing.isMissing) {
              await _markPresent(existing.id, scanTime);
            } else {
              await (_db.update(_db.tracks)
                    ..where((t) => t.id.equals(existing.id)))
                  .write(TracksCompanion(lastSeenAt: Value(scanTime)));
            }
            continue;
          }

          final AudioMetadata metadata;
          final StoredCover? cover;
          try {
            metadata = await metadataReader(
              file.absolutePath,
              includeCover: true,
            );
            cover = await _coverCache.store(
              metadata.coverBytes,
              metadata.coverMime,
            );
          } catch (error) {
            errors.add(_formatFileError(file.relativePath, error));
            if (existing != null) seenPaths.add(file.relativePath);
            continue;
          }

          final title = _resolveTitle(metadata.title, file.relativePath);

          if (existing == null) {
            final newRow = TrackRow(
              id: generateUuidV4(),
              rootId: rootId,
              relativePath: file.relativePath,
              fileName: p.posix.basename(file.relativePath),
              fileSize: size,
              fileMtimeNs: mtimeNs,
              title: title,
              artist: metadata.artist,
              album: metadata.album,
              albumArtist: metadata.albumArtist,
              genre: metadata.genre,
              year: metadata.year,
              trackNumber: metadata.trackNumber,
              discNumber: metadata.discNumber,
              durationMs: metadata.durationMs,
              sampleRate: metadata.sampleRate,
              channels: metadata.channels,
              bitDepth: metadata.bitDepth,
              coverRelPath: cover?.relativePath,
              coverMime: cover?.mime,
              coverSha256: cover?.sha256,
              isMissing: false,
              missingAt: null,
              addedAt: scanTime,
              updatedAt: scanTime,
              lastSeenAt: scanTime,
            );
            await _db.into(_db.tracks).insert(newRow);
            seenPaths.add(file.relativePath);
            added++;
          } else {
            await (_db.update(
              _db.tracks,
            )..where((t) => t.id.equals(existing.id))).write(
              TracksCompanion(
                fileName: Value(p.posix.basename(file.relativePath)),
                fileSize: Value(size),
                fileMtimeNs: Value(mtimeNs),
                title: Value(title),
                artist: Value<String?>(metadata.artist),
                album: Value<String?>(metadata.album),
                albumArtist: Value<String?>(metadata.albumArtist),
                genre: Value<String?>(metadata.genre),
                year: Value<int?>(metadata.year),
                trackNumber: Value<int?>(metadata.trackNumber),
                discNumber: Value<int?>(metadata.discNumber),
                durationMs: Value<int?>(metadata.durationMs),
                sampleRate: Value<int?>(metadata.sampleRate),
                channels: Value<int?>(metadata.channels),
                bitDepth: Value<int?>(metadata.bitDepth),
                coverRelPath: Value<String?>(cover?.relativePath),
                coverMime: Value<String?>(cover?.mime),
                coverSha256: Value<String?>(cover?.sha256),
                isMissing: const Value<bool>(false),
                missingAt: const Value<DateTime?>(null),
                updatedAt: Value(scanTime),
                lastSeenAt: Value(scanTime),
              ),
            );
            seenPaths.add(file.relativePath);
            updated++;
          }
        }

        var missing = 0;
        for (final row in existingRows) {
          if (seenPaths.contains(row.relativePath)) continue;
          missing++;
          if (!row.isMissing) {
            await (_db.update(
              _db.tracks,
            )..where((t) => t.id.equals(row.id))).write(
              TracksCompanion(
                isMissing: const Value<bool>(true),
                missingAt: Value(scanTime),
                updatedAt: Value(scanTime),
              ),
            );
          }
        }

        final finishedAt = _now();
        final scanRow = ScanRunRow(
          id: runId,
          rootId: rootId,
          startedAt: startedAt,
          finishedAt: finishedAt,
          added: added,
          updated: updated,
          unchanged: unchanged,
          missing: missing,
          errors: errors.length,
          errorText: errors.isEmpty ? null : _boundErrorText(errors.join('\n')),
        );
        await _db.into(_db.scanRuns).insert(scanRow);
        await (_db.update(_db.libraryRoots)..where((t) => t.id.equals(rootId)))
            .write(LibraryRootsCompanion(lastScanAt: Value(finishedAt)));
        return _mapScanRun(scanRow);
      });
    } on LibraryException catch (error) {
      await _recordFailedScan(
        rootId: rootId,
        runId: runId,
        startedAt: startedAt,
        error: error,
      );
      rethrow;
    } catch (_) {
      final failure = LibraryException(
        'Failed to scan the library root.',
        code: LibraryErrorCode.scanFailed,
      );
      await _recordFailedScan(
        rootId: rootId,
        runId: runId,
        startedAt: startedAt,
        error: failure,
      );
      throw failure;
    }
  }

  Future<List<_ScannedFile>> _listMediaFiles(String rootPath) async {
    final directory = Directory(rootPath);
    if (!await directory.exists()) {
      throw const LibraryException(
        'Library root directory is not available.',
        code: LibraryErrorCode.rootUnavailable,
      );
    }

    final files = <_ScannedFile>[];
    try {
      await for (final entity in directory.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        if (!_isSupportedAudioFile(entity.path)) continue;
        final relative = p
            .split(p.relative(entity.path, from: rootPath))
            .join('/');
        files.add(
          _ScannedFile(relativePath: relative, absolutePath: entity.path),
        );
      }
    } on FileSystemException {
      throw const LibraryException(
        'Failed to enumerate media files.',
        code: LibraryErrorCode.scanFailed,
      );
    }

    files.sort((a, b) => a.relativePath.compareTo(b.relativePath));
    return files;
  }

  Future<void> _markPresent(String trackId, DateTime scanTime) {
    return (_db.update(_db.tracks)..where((t) => t.id.equals(trackId))).write(
      TracksCompanion(
        isMissing: const Value<bool>(false),
        missingAt: const Value<DateTime?>(null),
        updatedAt: Value(scanTime),
        lastSeenAt: Value(scanTime),
      ),
    );
  }

  Future<void> _recordFailedScan({
    required String rootId,
    required String runId,
    required DateTime startedAt,
    required LibraryException error,
  }) async {
    try {
      await _db
          .into(_db.scanRuns)
          .insert(
            ScanRunRow(
              id: runId,
              rootId: rootId,
              startedAt: startedAt,
              finishedAt: _now(),
              added: 0,
              updated: 0,
              unchanged: 0,
              missing: 0,
              errors: 1,
              errorText: _boundErrorText(error.message),
            ),
          );
    } catch (_) {
      // Recording a failed run must not mask the original failure.
    }
  }

  LibraryRoot _mapRoot(LibraryRootRow row) {
    return LibraryRoot(
      id: row.id,
      path: row.path,
      createdAt: row.createdAt.toUtc(),
      lastScanAt: row.lastScanAt?.toUtc(),
    );
  }

  LibraryTrack _mapTrack(TrackRow row) {
    return LibraryTrack(
      id: row.id,
      rootId: row.rootId,
      relativePath: row.relativePath,
      fileName: row.fileName,
      fileSize: row.fileSize,
      fileMtimeNs: row.fileMtimeNs,
      title: row.title,
      artist: row.artist,
      album: row.album,
      albumArtist: row.albumArtist,
      genre: row.genre,
      year: row.year,
      trackNumber: row.trackNumber,
      discNumber: row.discNumber,
      durationMs: row.durationMs,
      sampleRate: row.sampleRate,
      channels: row.channels,
      bitDepth: row.bitDepth,
      coverRelPath: row.coverRelPath,
      coverMime: row.coverMime,
      coverSha256: row.coverSha256,
      isMissing: row.isMissing,
      missingAt: row.missingAt?.toUtc(),
      addedAt: row.addedAt.toUtc(),
      updatedAt: row.updatedAt.toUtc(),
      lastSeenAt: row.lastSeenAt.toUtc(),
    );
  }

  ScanSummary _mapScanRun(ScanRunRow row) {
    return ScanSummary(
      id: row.id,
      rootId: row.rootId,
      startedAt: row.startedAt.toUtc(),
      finishedAt: row.finishedAt.toUtc(),
      added: row.added,
      updated: row.updated,
      unchanged: row.unchanged,
      missing: row.missing,
      errors: row.errors,
      errorText: row.errorText,
    );
  }

  static DateTime _now() {
    final now = DateTime.now().toUtc();
    return DateTime.fromMillisecondsSinceEpoch(
      (now.millisecondsSinceEpoch ~/ 1000) * 1000,
      isUtc: true,
    );
  }

  static bool _samePath(String a, String b) => _pathKey(a) == _pathKey(b);

  static bool _isNested(String parent, String candidate) {
    return p.isWithin(_pathKey(parent), _pathKey(candidate));
  }

  static String _pathKey(String path) {
    final normalized = p.normalize(path);
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  static bool _isSupportedAudioFile(String path) {
    return _supportedAudioExtensions.contains(p.extension(path).toLowerCase());
  }

  static String _resolveTitle(String? title, String relativePath) {
    final trimmed = title?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return p.posix.basenameWithoutExtension(relativePath);
  }

  static String _formatFileError(String relativePath, Object error) {
    return '$relativePath: $error';
  }

  static String _boundErrorText(String text) {
    if (text.length <= maxScanErrorTextLength) return text;
    return text.substring(0, maxScanErrorTextLength);
  }
}

class _ScannedFile {
  const _ScannedFile({required this.relativePath, required this.absolutePath});

  final String relativePath;
  final String absolutePath;
}
