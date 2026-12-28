// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:pc_core/pc_core.dart';

/// PC-local favorites (heart) state shared by every visible heart button.
///
/// The controller is optimistic for immediate local sync, serializes writes,
/// and rolls back to the last persisted value when the latest write fails.
class FavoritesController extends ChangeNotifier {
  FavoritesController({
    required Future<List<String>> Function() loadFavoriteIds,
    required Future<void> Function(String trackId, bool favorite) writeFavorite,
  }) : _loadFavoriteIds = loadFavoriteIds,
       _writeFavorite = writeFavorite;

  factory FavoritesController.fromStore(LibraryStore store) =>
      FavoritesController(
        loadFavoriteIds: store.listFavoriteTrackIds,
        writeFavorite: (trackId, favorite) =>
            store.setTrackFavorite(trackId: trackId, favorite: favorite),
      );

  final Future<List<String>> Function() _loadFavoriteIds;
  final Future<void> Function(String trackId, bool favorite) _writeFavorite;
  final Set<String> _ids = <String>{};
  final Set<String> _persisted = <String>{};
  final Map<String, int> _latestRevision = <String, int>{};
  Future<void> _writeChain = Future<void>.value();
  bool _loaded = false;
  bool _loadFailed = false;
  bool _disposed = false;

  bool get loaded => _loaded;
  bool get loadFailed => _loadFailed;
  bool isFavorite(String trackId) => _ids.contains(trackId);

  /// Snapshot of the current favorite IDs, including optimistic toggles that
  /// have not been written yet. Used by the favorites page to resolve tracks
  /// favorited from other surfaces (for example the PlayerBar heart).
  Set<String> get favoriteIds => Set<String>.unmodifiable(_ids);

  /// Loads the persisted favorites once. Failure is kept as state (empty set)
  /// rather than mirroring a fake success; toggles still attempt real writes.
  Future<void> load() async {
    try {
      final ids = await _loadFavoriteIds();
      if (_disposed) return;
      _ids
        ..clear()
        ..addAll(ids);
      _persisted
        ..clear()
        ..addAll(ids);
      _loaded = true;
      _loadFailed = false;
    } catch (_) {
      if (_disposed) return;
      _loaded = true;
      _loadFailed = true;
    }
    notifyListeners();
  }

  /// Toggles optimistically. Returns null on success/superseded failure, or a
  /// user-safe error message when the latest write failed and was rolled back.
  Future<String?> toggle(String trackId) {
    if (trackId.isEmpty || _disposed) return Future<String?>.value();
    final desired = !_ids.contains(trackId);
    if (desired) {
      _ids.add(trackId);
    } else {
      _ids.remove(trackId);
    }
    notifyListeners();
    final revision = (_latestRevision[trackId] ?? 0) + 1;
    _latestRevision[trackId] = revision;
    final completer = Completer<String?>();
    _writeChain = _writeChain.then((_) async {
      String? error;
      try {
        await _writeFavorite(trackId, desired);
        if (desired) {
          _persisted.add(trackId);
        } else {
          _persisted.remove(trackId);
        }
      } catch (_) {
        // Only the newest operation may roll back the visible state; an older
        // failure must not clobber a newer optimistic toggle.
        if (_latestRevision[trackId] == revision) {
          if (_persisted.contains(trackId)) {
            _ids.add(trackId);
          } else {
            _ids.remove(trackId);
          }
          if (!_disposed) notifyListeners();
          error = desired ? '收藏失败，请重试。' : '取消收藏失败，请重试。';
        }
      } finally {
        if (_latestRevision[trackId] == revision) {
          _latestRevision.remove(trackId);
        }
      }
      if (!completer.isCompleted) completer.complete(error);
    });
    return completer.future;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
