import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:pc_core/pc_core.dart';
import 'package:pm_domain/pm_domain.dart';
import 'package:personal_music_pc/library_prefs.dart';
import 'package:personal_music_pc/playback/audio_backend.dart';

String _errorText(Object error) {
  if (error is LibraryException) return error.message;
  final text = error.toString();
  return text.startsWith('Exception: ') ? text.substring(11) : text;
}

/// PC playback controller for S1-03.
///
/// The user queue, current index, four-mode logic and persisted state live in
/// Dart (pm_domain + pc_core). The Rust engine only ever receives the single
/// file the controller asks it to play; a 200 ms snapshot poll drives progress,
/// natural track-end handling and external-engine detachment.
class PlaybackController extends ChangeNotifier {
  PlaybackController({
    required this.store,
    required this.pathResolver,
    required this.backend,
    this.random,
    this.onNotice,
    this.pollInterval = const Duration(milliseconds: 200),
  });

  final LibraryStore store;
  final String Function(LibraryTrack track) pathResolver;
  final AudioBackend backend;
  final Random? random;
  final Duration pollInterval;
  void Function(String message)? onNotice;

  /// Current track for All Songs highlight/follow. `trackId == null` means
  /// the current id is not resolvable in the library.
  final ValueNotifier<PcCurrentTrack?> currentInfo =
      ValueNotifier<PcCurrentTrack?>(null);

  late QueueStateMachine _queue;
  Map<String, LibraryTrack> _tracksById = <String, LibraryTrack>{};
  Future<void> _opChain = Future<void>.value();
  Future<void>? _persistInFlight;
  bool _persistAgain = false;
  Timer? _pollTimer;
  bool _initialized = false;
  bool _disposed = false;
  bool _playing = false;
  bool _engineOwned = false;
  bool _autoTransitionPending = false;
  bool _polling = false;
  bool _persistErrorReported = false;
  int _engineEpoch = 0;
  String? _activePath;
  int _positionMs = 0;
  int _engineDurationMs = 0;
  double _volume = 1.0;
  String? _lastError;
  DateTime _lastPersistTick = DateTime.fromMillisecondsSinceEpoch(0);

  bool get initialized => _initialized;
  PlaybackMode get mode => _queue.mode;
  bool get playing => _playing;
  bool get isEmpty => _queue.isEmpty;
  int get currentIndex => _queue.currentIndex;
  int get queueLength => _queue.trackIds.length;
  List<String> get queueIds => _queue.trackIds;
  List<int> get shuffleHistory => _queue.shuffleHistory;
  String? get currentId => _queue.currentTrackId;
  int get positionMs => _positionMs;
  double get volume => _volume;
  String? get lastError => _lastError;
  bool get canClear => _queue.canClear;
  bool get canPrevious => _queue.canPrevious(isPlayable: _isPlayable);
  bool get canNext => _queue.canNext(isPlayable: _isPlayable);

  LibraryTrack? get currentTrack {
    final id = _queue.currentTrackId;
    return id == null ? null : _tracksById[id];
  }

  LibraryTrack? trackAt(int index) {
    final ids = _queue.trackIds;
    if (index < 0 || index >= ids.length) return null;
    return _tracksById[ids[index]];
  }

  List<LibraryTrack?> get queueTracks => <LibraryTrack?>[
    for (final id in _queue.trackIds) _tracksById[id],
  ];

  int get durationMs {
    if (_engineOwned && _engineDurationMs > 0) return _engineDurationMs;
    final tag = currentTrack?.durationMs;
    return tag != null && tag > 0 ? tag : 0;
  }

  bool _isPlayable(String trackId) {
    final track = _tracksById[trackId];
    return track != null && !track.isMissing;
  }

  void _notice(String message) {
    if (_disposed) return;
    _lastError = message;
    onNotice?.call(message);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _refreshCurrentInfo() {
    if (_disposed) return;
    final track = currentTrack;
    PcCurrentTrack? next;
    if (track != null) {
      next = PcCurrentTrack(
        trackId: track.id,
        title: track.title,
        artist: track.artist,
      );
    } else if (_queue.currentTrackId != null) {
      next = const PcCurrentTrack(
        trackId: null,
        title: '未知曲目（不可用）',
        artist: null,
      );
    }
    if (currentInfo.value != next) currentInfo.value = next;
  }

  Future<Map<String, LibraryTrack>> _loadTracks() async {
    final tracks = await store.listTracks();
    return <String, LibraryTrack>{for (final track in tracks) track.id: track};
  }

  /// Loads the persisted queue/mode/progress/volume and resolves track rows.
  /// Never auto-plays: a restored current track stays paused.
  Future<void> initialize() async {
    if (_initialized || _disposed) return;
    String? initError;
    var canPersist = true;
    try {
      final saved = await store.loadPlaybackState();
      final tracks = await _loadTracks();
      final filtered = <String>[];
      var mappedIndex = -1;
      var currentResolved = false;
      for (var i = 0; i < saved.queueTrackIds.length; i++) {
        final id = saved.queueTrackIds[i];
        if (!tracks.containsKey(id)) continue;
        if (i == saved.currentIndex) {
          mappedIndex = filtered.length;
          currentResolved = true;
        }
        filtered.add(id);
      }
      if (filtered.isEmpty) {
        mappedIndex = -1;
      } else if (mappedIndex < 0) {
        mappedIndex = 0;
      }
      final restoredMode =
          PlaybackMode.tryFromWireName(saved.playMode) ??
          PlaybackMode.sequential;
      var restoredPosition = saved.positionMs < 0 ? 0 : saved.positionMs;
      if (mappedIndex >= 0) {
        // Never apply the old current track's progress to a different track
        // chosen as replacement when the original current was filtered out.
        if (!currentResolved) {
          restoredPosition = 0;
        } else {
          final dur = tracks[filtered[mappedIndex]]?.durationMs;
          if (dur != null && dur > 0 && restoredPosition > dur) {
            restoredPosition = dur;
          }
        }
      } else {
        restoredPosition = 0;
      }
      _tracksById = tracks;
      _volume = saved.volume.isFinite
          ? saved.volume.clamp(0.0, 1.0).toDouble()
          : 1.0;
      _positionMs = restoredPosition;
      _queue = QueueStateMachine.restored(
        trackIds: filtered,
        currentIndex: mappedIndex,
        mode: restoredMode,
        random: random,
      );
      _playing = false;
      _engineOwned = false;
      _activePath = null;
      _engineDurationMs = 0;
    } catch (error) {
      final corrupt =
          error is LibraryException &&
          error.code == LibraryErrorCode.invalidPlaybackState;
      // Only a proven corrupt/missing playback row is repaired by writing the
      // empty default. A transient read failure must leave the stored state
      // untouched for the next launch.
      canPersist = corrupt;
      initError = corrupt ? '读取播放状态失败，已从空队列开始' : '读取播放状态失败，未改动已保存的播放状态';
      _tracksById = <String, LibraryTrack>{};
      _volume = 1.0;
      _positionMs = 0;
      _queue = QueueStateMachine(random: random);
      _playing = false;
      _engineOwned = false;
      _activePath = null;
      _engineDurationMs = 0;
    }
    _initialized = true;
    if (initError != null) _lastError = initError;
    _refreshCurrentInfo();
    _notify();
    _startPolling();
    if (canPersist) await _persist();
  }

  /// Reloads track metadata after a scan/rescan without touching the queue.
  Future<void> reloadLibrary() async {
    if (!_initialized || _disposed) return;
    try {
      final tracks = await _loadTracks();
      if (_disposed) return;
      _tracksById = tracks;
      _refreshCurrentInfo();
      _notify();
    } catch (_) {
      // Keep the last known rows; a later scan/retry can recover.
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(pollInterval, (_) => _poll());
    _poll();
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _opChain.then((_) async {
      if (_disposed || !_initialized) return;
      try {
        await action();
      } catch (error) {
        _lastError = _errorText(error);
        _notice('操作失败：${_errorText(error)}');
        _notify();
      }
    });
    _opChain = next;
    return next;
  }

  /// Whether the current track is unavailable (missing file/unresolvable).
  bool get currentUnavailable {
    final id = _queue.currentTrackId;
    return id != null && !_isPlayable(id);
  }

  // ---------------------------------------------------------------------
  // Persistence
  // ---------------------------------------------------------------------
  PlaybackStateRecord _snapshotForPersistence() {
    final ids = _queue.trackIds;
    final index = _queue.currentIndex;
    final pos = _positionMs < 0 ? 0 : _positionMs;
    return PlaybackStateRecord(
      queueTrackIds: List<String>.of(ids),
      currentIndex: ids.isEmpty ? -1 : index,
      positionMs: pos,
      playMode: _queue.mode.wireName,
      volume: _volume,
    );
  }

  Future<void> _persist() async {
    if (!_initialized || _disposed) return;
    if (_persistInFlight != null) {
      _persistAgain = true;
      await _persistInFlight;
      return;
    }
    final future = _writePersistLoop();
    _persistInFlight = future;
    try {
      await future;
    } finally {
      _persistInFlight = null;
    }
  }

  Future<void> _writePersistLoop() async {
    do {
      _persistAgain = false;
      final snapshot = _snapshotForPersistence();
      try {
        await store.savePlaybackState(snapshot);
        if (_persistErrorReported) {
          _persistErrorReported = false;
          if (_lastError != null && _lastError!.startsWith('保存播放状态失败：')) {
            _lastError = null;
          }
        }
      } catch (error) {
        final message = '保存播放状态失败：${_errorText(error)}';
        _lastError = message;
        if (!_persistErrorReported) {
          _persistErrorReported = true;
          _notice(message);
          _notify();
        }
      }
    } while (_persistAgain && !_disposed);
  }

  /// Waits until the latest snapshot has been written (used by tests and
  /// callers that need a durability barrier).
  Future<void> flush() async {
    if (!_initialized || _disposed) return;
    await _persist();
    await _persistInFlight;
  }

  // ---------------------------------------------------------------------
  // Engine helpers
  // ---------------------------------------------------------------------
  Future<void> _stopEngineCleanly() async {
    _engineEpoch++;
    if (_engineOwned) {
      try {
        await backend.stop();
      } catch (_) {
        // The engine may already be idle/ended; state flags are still reset.
      }
    }
    _engineOwned = false;
    _activePath = null;
    _engineDurationMs = 0;
  }

  int _clampPosition(int positionMs, {int? durationOverride}) {
    final dur = durationOverride ?? durationMs;
    var value = positionMs < 0 ? 0 : positionMs;
    if (dur > 0 && value > dur) value = dur;
    return value;
  }

  /// Finds the first playable track at/after the current index, wrapping.
  /// Moves the current index if needed (via playAt, which resets shuffle
  /// history as a manual jump). Returns how many unavailable positions were
  /// skipped.
  ({bool ok, int skipped}) _ensureCurrentPlayableForward() {
    final ids = _queue.trackIds;
    final n = ids.length;
    if (n == 0) return (ok: false, skipped: 0);
    final start = _queue.currentIndex < 0 ? 0 : _queue.currentIndex;
    var skipped = 0;
    for (var step = 0; step < n; step++) {
      final index = (start + step) % n;
      if (_isPlayable(ids[index])) {
        if (index != _queue.currentIndex) {
          _queue.playAt(index);
          _positionMs = 0;
          _engineDurationMs = 0;
        }
        return (ok: true, skipped: skipped);
      }
      skipped++;
    }
    return (ok: false, skipped: skipped);
  }

  /// Stops the current engine session (if owned) and starts the current
  /// track. `fromBeginning` restarts at 0 and never resumes a paused session;
  /// otherwise a paused session on the same file is resumed, and a fresh
  /// session starts at [startPositionMs].
  Future<bool> _startCurrent({
    required bool fromBeginning,
    int? startPositionMs,
  }) async {
    final track = currentTrack;
    if (track == null || _queue.currentIndex < 0 || !_isPlayable(track.id)) {
      _playing = false;
      return false;
    }
    final String path;
    try {
      path = pathResolver(track);
    } catch (error) {
      await _stopEngineCleanly();
      _playing = false;
      _engineDurationMs = 0;
      final message = _errorText(error);
      _lastError = '播放失败：$message';
      _notice(_lastError!);
      _refreshCurrentInfo();
      _notify();
      await _persist();
      return false;
    }
    final targetPosition = fromBeginning ? 0 : (startPositionMs ?? _positionMs);
    final snapshot = backend.snapshot();
    if (!fromBeginning &&
        _engineOwned &&
        _activePath == path &&
        snapshot.trackPath == path) {
      if (snapshot.state == 'paused') {
        try {
          await backend.togglePause();
          _engineEpoch++;
          _playing = true;
          _positionMs = snapshot.positionMs < 0
              ? 0
              : snapshot.positionMs.round();
          if (snapshot.durationMs > 0) {
            _engineDurationMs = snapshot.durationMs.round();
          }
          _lastError = null;
          _notify();
          await _persist();
          return true;
        } catch (error) {
          _lastError = '播放失败：${_errorText(error)}';
          _notice('播放失败：${_errorText(error)}');
          _playing = false;
          _notify();
          return false;
        }
      }
      if (snapshot.state == 'playing') {
        _playing = true;
        _notify();
        return true;
      }
    }
    if (_engineOwned) {
      await _stopEngineCleanly();
    }
    _playing = false;
    try {
      await backend.setGain(_volume);
    } catch (_) {
      // best-effort volume; do not block playback
    }
    try {
      await backend.play(path);
      _engineEpoch++;
      _engineOwned = true;
      _activePath = path;
      _playing = true;
      _engineDurationMs = 0;
    } catch (error) {
      _playing = false;
      _engineOwned = false;
      _activePath = null;
      _engineDurationMs = 0;
      final message = _errorText(error);
      _lastError = '播放失败：$message';
      _notice('播放失败：$message');
      _refreshCurrentInfo();
      _notify();
      await _persist();
      return false;
    }
    final after = backend.snapshot();
    if (after.durationMs > 0) _engineDurationMs = after.durationMs.round();
    final duration = durationMs;
    var position = targetPosition < 0 ? 0 : targetPosition;
    if (duration > 0 && position > duration) position = duration;
    if (position > 0) {
      try {
        await backend.seekMs(position);
      } catch (error) {
        _lastError = '跳转进度失败：${_errorText(error)}';
        _notice('跳转进度失败：${_errorText(error)}');
        position = 0;
      }
    }
    _positionMs = position;
    _lastError = null;
    _refreshCurrentInfo();
    _notify();
    await _persist();
    return true;
  }

  // ---------------------------------------------------------------------
  // Public playback commands
  // ---------------------------------------------------------------------
  /// Starts a queue context (ids already in queue order).
  Future<void> startQueueFromIds(
    List<String> ids, {
    required String startTrackId,
  }) {
    return _enqueue(() async {
      var startIndex = ids.indexOf(startTrackId);
      if (ids.isEmpty) {
        await _replaceQueueInternal(const <String>[], startIndex: -1);
        return;
      }
      if (startIndex < 0) startIndex = 0;
      await _replaceQueueInternal(ids, startIndex: startIndex);
    });
  }

  /// Plays a row in All Songs: the queue is the whole library in manual order,
  /// independent of the current sort/search view.
  Future<void> playFromLibrary(LibraryTrack track) {
    return _enqueue(() async {
      final snapshot = await store.loadManualOrder();
      final ids = snapshot.tracks.map((item) => item.id).toList();
      if (ids.isEmpty) return;
      var startIndex = ids.indexOf(track.id);
      if (startIndex < 0) return;
      await _replaceQueueInternal(ids, startIndex: startIndex);
    });
  }

  Future<void> _replaceQueueInternal(
    List<String> ids, {
    required int startIndex,
  }) async {
    await _stopEngineCleanly();
    _playing = false;
    _positionMs = 0;
    _engineDurationMs = 0;
    _lastError = null;
    if (ids.isEmpty) {
      _queue.startQueue(const <String>[], startIndex: -1);
      _refreshCurrentInfo();
      _notify();
      await _persist();
      return;
    }
    _queue.startQueue(List<String>.of(ids), startIndex: startIndex);
    _refreshCurrentInfo();
    final ensured = _ensureCurrentPlayableForward();
    if (!ensured.ok) {
      _notice('队列里没有可播放的歌曲');
      _refreshCurrentInfo();
      _notify();
      await _persist();
      return;
    }
    if (ensured.skipped > 0) {
      _notice('已跳过 ${ensured.skipped} 首不可用歌曲');
    }
    await _startCurrent(fromBeginning: true, startPositionMs: 0);
  }

  Future<void> playQueueIndex(int index) {
    return _enqueue(() async {
      if (index < 0 || index >= _queue.trackIds.length) return;
      await _stopEngineCleanly();
      _playing = false;
      _positionMs = 0;
      _engineDurationMs = 0;
      _queue.playAt(index);
      _refreshCurrentInfo();
      final ensured = _ensureCurrentPlayableForward();
      if (!ensured.ok) {
        _notice('队列里没有可播放的歌曲');
        _notify();
        await _persist();
        return;
      }
      if (ensured.skipped > 0) {
        _notice('已跳过 ${ensured.skipped} 首不可用歌曲');
      }
      await _startCurrent(fromBeginning: true, startPositionMs: 0);
    });
  }

  Future<void> togglePlay() => _enqueue(() async {
    if (_queue.isEmpty) return;
    if (_playing) {
      await _pauseInternal();
    } else {
      await _playInternal();
    }
  });

  Future<void> play() => _enqueue(() async {
    if (_queue.isEmpty || _playing) return;
    await _playInternal();
  });

  Future<void> pause() => _enqueue(() async {
    if (_queue.isEmpty || !_playing) return;
    await _pauseInternal();
  });

  Future<void> _playInternal() async {
    if (_queue.isEmpty) return;
    final ensured = _ensureCurrentPlayableForward();
    if (!ensured.ok) {
      _notice('队列里没有可播放的歌曲');
      _playing = false;
      _refreshCurrentInfo();
      _notify();
      await _persist();
      return;
    }
    if (ensured.skipped > 0) {
      _notice('已跳过 ${ensured.skipped} 首不可用歌曲');
    }
    await _startCurrent(fromBeginning: false, startPositionMs: _positionMs);
  }

  Future<void> _pauseInternal() async {
    if (!_playing) return;
    final path = _activePath;
    final before = backend.snapshot();
    if (_engineOwned &&
        path != null &&
        before.trackPath == path &&
        before.state == 'ended') {
      // The file already finished; let the poll/auto-end path advance or stop
      // it instead of calling togglePause on an ended engine (which would
      // raise a spurious 'pause failed' error).
      return;
    }
    try {
      await backend.togglePause();
    } catch (error) {
      _lastError = '暂停失败：${_errorText(error)}';
      _notice('暂停失败：${_errorText(error)}');
      _notify();
      return;
    }
    _playing = false;
    final snapshot = backend.snapshot();
    if (path != null && snapshot.trackPath == path) {
      if (snapshot.positionMs >= 0) {
        _positionMs = _clampPosition(snapshot.positionMs.round());
      }
      if (snapshot.durationMs > 0) {
        _engineDurationMs = snapshot.durationMs.round();
      }
    }
    _refreshCurrentInfo();
    _notify();
    await _persist();
  }

  Future<void> next() => _enqueue(() async {
    if (_queue.isEmpty) return;
    final result = _queue.nextManual(isPlayable: _isPlayable);
    if (result.kind != QueueMoveKind.moved) return;
    await _stopEngineCleanly();
    _playing = false;
    _positionMs = 0;
    _engineDurationMs = 0;
    _refreshCurrentInfo();
    if (result.skipped > 0) {
      _notice('已跳过 ${result.skipped} 首不可用歌曲');
    }
    // Manual next/previous always start playing (including from paused state).
    await _startCurrent(fromBeginning: true, startPositionMs: 0);
  });

  Future<void> previous() => _enqueue(() async {
    if (_queue.isEmpty) return;
    final result = _queue.previousManual(isPlayable: _isPlayable);
    if (result.kind != QueueMoveKind.moved) return;
    await _stopEngineCleanly();
    _playing = false;
    _positionMs = 0;
    _engineDurationMs = 0;
    _refreshCurrentInfo();
    if (result.skipped > 0) {
      _notice('已跳过 ${result.skipped} 首不可用歌曲');
    }
    await _startCurrent(fromBeginning: true, startPositionMs: 0);
  });

  Future<void> setMode(PlaybackMode mode) => _enqueue(() async {
    if (_queue.mode == mode) return;
    _queue.setMode(mode);
    _refreshCurrentInfo();
    _notify();
    await _persist();
  });

  Future<void> seek(int ms) => _enqueue(() async {
    if (_queue.isEmpty) return;
    var target = ms < 0 ? 0 : ms;
    final dur = durationMs;
    if (dur > 0 && target > dur) target = dur;
    final track = currentTrack;
    final path = track == null || _queue.currentIndex < 0
        ? null
        : pathResolver(track);
    if (_engineOwned &&
        path != null &&
        _activePath == path &&
        track != null &&
        _isPlayable(track.id)) {
      final snap = backend.snapshot();
      if (snap.state == 'playing' || snap.state == 'paused') {
        try {
          await backend.seekMs(target);
        } catch (error) {
          _lastError = '跳转进度失败：${_errorText(error)}';
          _notice('跳转进度失败：${_errorText(error)}');
          _notify();
          return;
        }
      }
    }
    _positionMs = target;
    _lastError = null;
    _notify();
    await _persist();
  });

  Future<void> setVolume(double value) => _enqueue(() async {
    if (!value.isFinite) return;
    final next = value.clamp(0.0, 1.0).toDouble();
    if ((next - _volume).abs() < 1e-9) return;
    final previous = _volume;
    try {
      await backend.setGain(next);
    } catch (error) {
      _lastError = '音量设置失败：${_errorText(error)}';
      _notice('音量设置失败：${_errorText(error)}');
      _volume = previous;
      _notify();
      return;
    }
    _volume = next;
    _notify();
    await _persist();
  });

  // ---------------------------------------------------------------------
  // Queue editing
  // ---------------------------------------------------------------------
  Future<void> removeQueueIndex(int index) => _enqueue(() async {
    final wasPlaying = _playing;
    final result = _queue.removeAt(index);
    if (!result.applied) return;
    if (result.becameEmpty) {
      await _stopEngineCleanly();
      _playing = false;
      _positionMs = 0;
      _refreshCurrentInfo();
      _notify();
      await _persist();
      return;
    }
    if (result.currentChanged) {
      await _stopEngineCleanly();
      _playing = false;
      _positionMs = 0;
      _engineDurationMs = 0;
      final ensured = _ensureCurrentPlayableForward();
      if (!ensured.ok) {
        _notice('队列里没有可播放的歌曲');
        _refreshCurrentInfo();
        _notify();
        await _persist();
        return;
      }
      if (ensured.skipped > 0) {
        _notice('已跳过 ${ensured.skipped} 首不可用歌曲');
      }
      if (wasPlaying) {
        await _startCurrent(fromBeginning: true, startPositionMs: 0);
      } else {
        _refreshCurrentInfo();
        _notify();
        await _persist();
      }
      return;
    }
    _refreshCurrentInfo();
    _notify();
    await _persist();
  });

  Future<void> moveQueueItem(int fromIndex, int toIndex) => _enqueue(() async {
    final result = _queue.move(fromIndex, toIndex);
    if (!result.applied) return;
    _refreshCurrentInfo();
    _notify();
    await _persist();
  });

  Future<void> clearQueueKeepingCurrent() => _enqueue(() async {
    final result = _queue.clearKeepingCurrent();
    if (!result.applied) return;
    _refreshCurrentInfo();
    _notify();
    _notice('已清空队列，保留当前歌曲');
    await _persist();
  });

  /// Stops the controller-owned engine session before handing the engine to
  /// the debug probe page; queue/current/position stay (paused).
  Future<void> suspendForExternalAudio() => _enqueue(() async {
    await _stopEngineCleanly();
    _playing = false;
    _refreshCurrentInfo();
    _notify();
    await _persist();
  });

  // ---------------------------------------------------------------------
  // Snapshot polling / natural track-end handling
  // ---------------------------------------------------------------------
  void _poll() {
    if (_disposed || !_initialized || _polling) return;
    if (!_engineOwned) return;
    _polling = true;
    try {
      final snapshot = backend.snapshot();
      final path = _activePath;
      if (path == null) return;
      if (snapshot.trackPath != path) {
        final wasPlaying = _playing;
        _engineOwned = false;
        _activePath = null;
        _engineDurationMs = 0;
        if (wasPlaying) {
          _playing = false;
          _notify();
          unawaited(_persist());
        }
        return;
      }
      switch (snapshot.state) {
        case 'playing':
          final changed = _updateFromSnapshot(snapshot);
          if (!_playing) {
            _playing = true;
            _lastError = null;
            _notify();
          } else if (changed) {
            _notify();
          }
          final now = DateTime.now();
          if (now.difference(_lastPersistTick) >= const Duration(seconds: 1)) {
            _lastPersistTick = now;
            unawaited(_persist());
          }
          break;
        case 'paused':
          final changed = _updateFromSnapshot(snapshot);
          if (_playing) {
            _playing = false;
            _notify();
            unawaited(_persist());
          } else if (changed) {
            _notify();
          }
          break;
        case 'ended':
          if (_playing && !_autoTransitionPending) {
            _scheduleAutoEnd();
          }
          break;
        case 'error':
          if (_playing) {
            _playing = false;
            _engineOwned = false;
            _activePath = null;
            _engineDurationMs = 0;
            _lastError = snapshot.error.isEmpty
                ? '播放出错'
                : '播放出错：${snapshot.error}';
            _notice(_lastError!);
            _notify();
            unawaited(_persist());
          }
          break;
        case 'idle':
          if (_playing) {
            _playing = false;
            _notify();
            unawaited(_persist());
          }
          break;
        default:
          // loading/unknown: keep the current state.
          break;
      }
    } finally {
      _polling = false;
    }
  }

  bool _updateFromSnapshot(PlaybackAudioSnapshot snapshot) {
    final dur = snapshot.durationMs > 0
        ? snapshot.durationMs.round()
        : _engineDurationMs;
    final newDuration = dur != _engineDurationMs;
    if (snapshot.durationMs > 0) _engineDurationMs = dur;
    final maxDur = durationMs;
    var pos = snapshot.positionMs < 0 ? 0 : snapshot.positionMs.round();
    if (maxDur > 0 && pos > maxDur) pos = maxDur;
    final newPosition = pos != _positionMs;
    _positionMs = pos;
    return newDuration || newPosition;
  }

  void _scheduleAutoEnd() {
    if (_autoTransitionPending || _disposed) return;
    final endedPath = _activePath;
    final endedTrackId = _queue.currentTrackId;
    if (endedPath == null || endedTrackId == null) return;
    final epoch = _engineEpoch;
    _autoTransitionPending = true;
    unawaited(
      _enqueue(() async {
        try {
          // A queued manual command/queue context change may have executed
          // before this handler. Only advance if the exact ended session is
          // still current, otherwise Next/Previous/Play/Remove could skip an
          // extra track.
          if (!_isEndedSessionCurrent(
            endedPath: endedPath,
            endedTrackId: endedTrackId,
            epoch: epoch,
          )) {
            return;
          }
          await _handleAutoEnd();
        } finally {
          _autoTransitionPending = false;
        }
      }),
    );
  }

  bool _isEndedSessionCurrent({
    required String endedPath,
    required String endedTrackId,
    required int epoch,
  }) {
    if (_disposed || !_playing || !_engineOwned) return false;
    if (_engineEpoch != epoch ||
        _activePath != endedPath ||
        _queue.currentTrackId != endedTrackId) {
      return false;
    }
    final snapshot = backend.snapshot();
    return snapshot.trackPath == endedPath && snapshot.state == 'ended';
  }

  Future<void> _handleAutoEnd() async {
    final result = _queue.nextAuto(isPlayable: _isPlayable);
    switch (result.kind) {
      case QueueMoveKind.moved:
        _positionMs = 0;
        _engineDurationMs = 0;
        _refreshCurrentInfo();
        if (result.skipped > 0) {
          _notice('已跳过 ${result.skipped} 首不可用歌曲');
        }
        await _startCurrent(fromBeginning: true, startPositionMs: 0);
        break;
      case QueueMoveKind.replayed:
        _positionMs = 0;
        _engineDurationMs = 0;
        await _stopEngineCleanly();
        _playing = false;
        _refreshCurrentInfo();
        if (result.skipped > 0) {
          _notice('已跳过 ${result.skipped} 首不可用歌曲');
        }
        await _startCurrent(fromBeginning: true, startPositionMs: 0);
        break;
      case QueueMoveKind.stopped:
        final anyPlayable = _queue.trackIds.any(_isPlayable);
        await _stopEngineCleanly();
        _playing = false;
        _positionMs = 0;
        _engineDurationMs = 0;
        _refreshCurrentInfo();
        if (!anyPlayable && !_queue.isEmpty) {
          _notice('队列里没有可播放的歌曲');
        } else if (result.skipped > 0) {
          _notice('已跳过 ${result.skipped} 首不可用歌曲');
        }
        _notify();
        await _persist();
        break;
      case QueueMoveKind.blocked:
        break;
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _pollTimer?.cancel();
    _pollTimer = null;
    if (_engineOwned) {
      try {
        unawaited(backend.stop().catchError((_) {}));
      } catch (_) {
        // backend not ready / already gone
      }
    }
    currentInfo.dispose();
    super.dispose();
  }
}
