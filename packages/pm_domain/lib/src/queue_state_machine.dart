import 'dart:collection';
import 'dart:math';

import 'playback_mode.dart';
import 'queue_move.dart';

/// Pure Dart state machine for the playback queue and the four playback modes.
///
/// [trackIds] is always the user's queue order. Shuffle only changes the
/// playing arrangement, which is tracked by [shuffleHistory]; the queue itself
/// is never reordered by a mode change or by advancing playback.
///
/// Invariants maintained after every public operation:
/// - an empty queue has `currentIndex == -1`, `currentTrackId == null` and an
///   empty [shuffleHistory];
/// - a non-empty queue has `0 <= currentIndex < trackIds.length`;
/// - [shuffleHistory] is empty outside [PlaybackMode.shuffle]; in shuffle mode
///   it is non-empty, contains unique in-range indices and ends with
///   [currentIndex].
class QueueStateMachine {
  /// Creates an empty queue in [mode] (defaults to [PlaybackMode.sequential]).
  ///
  /// [random] is injectable for reproducible shuffle tests; it defaults to a
  /// fresh [Random].
  QueueStateMachine({
    PlaybackMode mode = PlaybackMode.sequential,
    Random? random,
  }) : _mode = mode,
       _random = random ?? Random();

  /// Restores a queue persisted by the host.
  ///
  /// An empty [trackIds] requires [currentIndex] to be `-1`; a non-empty queue
  /// requires `0 <= currentIndex < trackIds.length`. Any other combination
  /// throws an [ArgumentError].
  ///
  /// Old shuffle history is never persisted or restored: in
  /// [PlaybackMode.shuffle] the arrangement restarts with the current track
  /// (`shuffleHistory == [currentIndex]`), and every other mode starts with an
  /// empty history.
  QueueStateMachine.restored({
    required List<String> trackIds,
    required int currentIndex,
    required PlaybackMode mode,
    Random? random,
  }) : _mode = mode,
       _random = random ?? Random() {
    if (trackIds.isEmpty) {
      if (currentIndex != -1) {
        throw ArgumentError.value(
          currentIndex,
          'currentIndex',
          'must be -1 when trackIds is empty',
        );
      }
    } else if (currentIndex < 0 || currentIndex >= trackIds.length) {
      throw ArgumentError.value(
        currentIndex,
        'currentIndex',
        'must be in 0..${trackIds.length - 1} for a non-empty queue',
      );
    }
    _trackIds.addAll(trackIds);
    _currentIndex = currentIndex;
    if (_mode == PlaybackMode.shuffle && currentIndex >= 0) {
      _shuffleHistory.add(currentIndex);
    }
  }

  final Random _random;
  final List<String> _trackIds = <String>[];
  final List<int> _shuffleHistory = <int>[];
  PlaybackMode _mode;
  int _currentIndex = -1;

  /// The queue in the user's order, as an unmodifiable live view.
  List<String> get trackIds => UnmodifiableListView<String>(_trackIds);

  /// The index of the current track, or `-1` when the queue is empty.
  int get currentIndex => _currentIndex;

  /// The id of the current track, or `null` when the queue is empty.
  String? get currentTrackId =>
      _currentIndex >= 0 && _currentIndex < _trackIds.length
      ? _trackIds[_currentIndex]
      : null;

  /// The active playback mode.
  PlaybackMode get mode => _mode;

  /// Indices already visited in the current shuffled arrangement, as an
  /// unmodifiable live view.
  ///
  /// Empty outside [PlaybackMode.shuffle]. In shuffle mode the last element is
  /// always [currentIndex] and the list never repeats an index within one
  /// round.
  List<int> get shuffleHistory => UnmodifiableListView<int>(_shuffleHistory);

  /// Whether the queue has no tracks.
  bool get isEmpty => _trackIds.isEmpty;

  /// Whether the queue can be reduced to only the current track (length > 1).
  bool get canClear => _trackIds.length > 1;

  /// Replaces the queue and makes [startIndex] current.
  ///
  /// An empty [trackIds] requires `startIndex == -1`; a non-empty queue
  /// requires `0 <= startIndex < trackIds.length`. Any other combination throws
  /// an [ArgumentError]. The list is copied. In shuffle mode the arrangement
  /// restarts at [startIndex]; in every other mode the history is cleared.
  void startQueue(List<String> trackIds, {required int startIndex}) {
    if (trackIds.isEmpty) {
      if (startIndex != -1) {
        throw ArgumentError.value(
          startIndex,
          'startIndex',
          'must be -1 when trackIds is empty',
        );
      }
    } else if (startIndex < 0 || startIndex >= trackIds.length) {
      throw ArgumentError.value(
        startIndex,
        'startIndex',
        'must be in 0..${trackIds.length - 1} for a non-empty queue',
      );
    }
    final copied = List<String>.of(trackIds);
    _trackIds
      ..clear()
      ..addAll(copied);
    _currentIndex = startIndex;
    _resetShuffleHistory();
  }

  /// Makes the track at [index] current (manual selection).
  ///
  /// Throws an [ArgumentError] when [index] is not a valid queue index. The
  /// shuffle arrangement restarts at that track in shuffle mode; the history is
  /// cleared in every other mode.
  void playAt(int index) {
    if (index < 0 || index >= _trackIds.length) {
      throw ArgumentError.value(index, 'index', 'must be a valid queue index');
    }
    _currentIndex = index;
    _resetShuffleHistory();
  }

  /// Switches the playback mode without changing the queue or current index.
  ///
  /// Entering [PlaybackMode.shuffle] with a non-empty queue starts a new
  /// arrangement at the current track (`shuffleHistory == [currentIndex]`);
  /// entering any other mode clears the history. Passing the already active
  /// mode does nothing, so an in-progress shuffle round is preserved.
  void setMode(PlaybackMode mode) {
    if (mode == _mode) return;
    _mode = mode;
    _resetShuffleHistory();
  }

  /// Removes the track at [index].
  ///
  /// Out-of-range indices return an unapplied result and leave the state
  /// untouched. Removing the current track keeps `min(index, newLength - 1)`
  /// as the current index; removing any other track keeps the same current
  /// track and shifts its index when necessary. Removing the last remaining
  /// track empties the queue. Every applied edit in shuffle mode resets
  /// [shuffleHistory] to `[currentIndex]` (or `[]` once empty).
  QueueEditResult removeAt(int index) {
    if (index < 0 || index >= _trackIds.length) {
      return const QueueEditResult(
        applied: false,
        currentChanged: false,
        positionReset: false,
        becameEmpty: false,
      );
    }
    final oldCurrent = _currentIndex;
    _trackIds.removeAt(index);
    if (_trackIds.isEmpty) {
      _currentIndex = -1;
      _shuffleHistory.clear();
      return const QueueEditResult(
        applied: true,
        currentChanged: true,
        positionReset: true,
        becameEmpty: true,
      );
    }
    if (index == oldCurrent) {
      _currentIndex = min(index, _trackIds.length - 1);
      _resetShuffleHistory();
      return const QueueEditResult(
        applied: true,
        currentChanged: true,
        positionReset: true,
        becameEmpty: false,
      );
    }
    if (index < oldCurrent) {
      _currentIndex = oldCurrent - 1;
    }
    _resetShuffleHistory();
    return const QueueEditResult(
      applied: true,
      currentChanged: false,
      positionReset: false,
      becameEmpty: false,
    );
  }

  /// Moves the track at [fromIndex] to [toIndex].
  ///
  /// [toIndex] is the final index after the removal (the element is removed at
  /// [fromIndex] and inserted at [toIndex]); both indices must be in
  /// `0..length - 1`. Out-of-range indices return an unapplied result and leave
  /// the state untouched. A move preserves the current track (its element and
  /// id), reports `currentChanged == false` even when the current element
  /// itself was moved, and resets [shuffleHistory] to `[currentIndex]` in
  /// shuffle mode (or clears it otherwise). Passing `fromIndex == toIndex` is
  /// accepted (`applied == true`), leaves the order unchanged and still
  /// performs that history reset.
  QueueEditResult move(int fromIndex, int toIndex) {
    final length = _trackIds.length;
    if (fromIndex < 0 ||
        fromIndex >= length ||
        toIndex < 0 ||
        toIndex >= length) {
      return const QueueEditResult(
        applied: false,
        currentChanged: false,
        positionReset: false,
        becameEmpty: false,
      );
    }
    if (fromIndex != toIndex) {
      final oldCurrent = _currentIndex;
      final movedTrack = _trackIds.removeAt(fromIndex);
      _trackIds.insert(toIndex, movedTrack);
      if (fromIndex == oldCurrent) {
        _currentIndex = toIndex;
      } else {
        var next = oldCurrent;
        if (fromIndex < oldCurrent) {
          next -= 1;
        }
        if (toIndex <= next) {
          next += 1;
        }
        _currentIndex = next;
      }
    }
    _resetShuffleHistory();
    return const QueueEditResult(
      applied: true,
      currentChanged: false,
      positionReset: false,
      becameEmpty: false,
    );
  }

  /// Reduces the queue to the current track as the only element, at index 0.
  ///
  /// Only applies when the queue has more than one track ([canClear]); for an
  /// empty or single-track queue it returns an unapplied result and leaves the
  /// state untouched. The current track is kept (one copy, even when the same
  /// id appears several times), `currentChanged`, `positionReset` and
  /// `becameEmpty` stay `false`, and [shuffleHistory] is reset to `[0]` in
  /// shuffle mode.
  QueueEditResult clearKeepingCurrent() {
    if (_trackIds.length <= 1) {
      return const QueueEditResult(
        applied: false,
        currentChanged: false,
        positionReset: false,
        becameEmpty: false,
      );
    }
    final currentId = _trackIds[_currentIndex];
    _trackIds
      ..clear()
      ..add(currentId);
    _currentIndex = 0;
    _resetShuffleHistory();
    return const QueueEditResult(
      applied: true,
      currentChanged: false,
      positionReset: false,
      becameEmpty: false,
    );
  }

  /// Advances automatically when the current track finishes.
  ///
  /// - [PlaybackMode.sequential]: moves to the next playable track, or stops at
  ///   the end without wrapping and keeps the current index.
  /// - [PlaybackMode.repeatAll]: moves to the next playable track, wrapping to
  ///   the start. If only the current track is playable it is replayed; if
  ///   nothing is playable playback stops.
  /// - [PlaybackMode.repeatOne]: replays the current track when it is playable;
  ///   otherwise playback stops (other tracks are never chosen).
  /// - [PlaybackMode.shuffle]: moves to a uniformly random unvisited playable
  ///   track in the current round; when the round is exhausted a new round is
  ///   shuffled from all other playable tracks. If only the current track is
  ///   playable it is replayed; if nothing is playable playback stops.
  ///
  /// Calling this on an empty queue returns [QueueMoveKind.stopped] and does
  /// not throw.
  QueueMove nextAuto({required bool Function(String trackId) isPlayable}) {
    return _apply(_planNext(isPlayable, auto: true, rng: _random));
  }

  /// Manual "next track".
  ///
  /// Follows the list-loop table in every mode except shuffle, where it moves
  /// to a uniformly random unvisited playable track (starting a new round when
  /// the current round is exhausted). The current track is never a switch
  /// target; if no other playable track exists the result is
  /// [QueueMoveKind.blocked] and the state is unchanged. An empty queue returns
  /// [QueueMoveKind.blocked].
  QueueMove nextManual({required bool Function(String trackId) isPlayable}) {
    return _apply(_planNext(isPlayable, auto: false, rng: _random));
  }

  /// Manual "previous track".
  ///
  /// Follows the list-loop table in sequential/list-loop/single-loop modes. In
  /// shuffle mode it only walks back through [shuffleHistory], skipping
  /// unplayable history entries; when no earlier playable history entry exists
  /// it returns [QueueMoveKind.blocked] and leaves the state unchanged (the
  /// current index is kept, history is not popped). An empty queue returns
  /// [QueueMoveKind.blocked].
  QueueMove previousManual({
    required bool Function(String trackId) isPlayable,
  }) {
    return _apply(_planPrevious(isPlayable));
  }

  /// Whether [nextManual] would move to another track, without changing state
  /// and without consuming random numbers.
  bool canNext({required bool Function(String trackId) isPlayable}) {
    return _planNext(isPlayable, auto: false, rng: null).kind ==
        QueueMoveKind.moved;
  }

  /// Whether [previousManual] would move to another track, without changing
  /// state.
  bool canPrevious({required bool Function(String trackId) isPlayable}) {
    return _planPrevious(isPlayable).kind == QueueMoveKind.moved;
  }

  void _resetShuffleHistory() {
    _shuffleHistory.clear();
    if (_mode == PlaybackMode.shuffle && _currentIndex >= 0) {
      _shuffleHistory.add(_currentIndex);
    }
  }

  QueueMove _apply(_Decision decision) {
    final fromIndex = _currentIndex;
    if (decision.kind == QueueMoveKind.moved) {
      _currentIndex = decision.toIndex!;
      final history = decision.history;
      if (history != null) {
        _shuffleHistory
          ..clear()
          ..addAll(history);
      }
    }
    final hasTarget =
        decision.kind == QueueMoveKind.moved ||
        decision.kind == QueueMoveKind.replayed;
    return QueueMove(
      kind: decision.kind,
      fromIndex: fromIndex,
      toIndex: hasTarget ? _currentIndex : null,
      trackId: hasTarget ? _trackIds[_currentIndex] : null,
      skipped: decision.skipped,
    );
  }

  _Decision _planNext(
    bool Function(String trackId) isPlayable, {
    required bool auto,
    required Random? rng,
  }) {
    final length = _trackIds.length;
    if (length == 0) {
      return auto ? const _Decision.stopped() : const _Decision.blocked();
    }
    switch (_mode) {
      case PlaybackMode.sequential:
        var skipped = 0;
        for (var i = _currentIndex + 1; i < length; i++) {
          if (isPlayable(_trackIds[i])) {
            return _Decision.moved(i, skipped: skipped);
          }
          skipped++;
        }
        return auto
            ? _Decision.stopped(skipped: skipped)
            : _Decision.blocked(skipped: skipped);
      case PlaybackMode.repeatAll:
        var skipped = 0;
        for (var step = 1; step < length; step++) {
          final i = (_currentIndex + step) % length;
          if (isPlayable(_trackIds[i])) {
            return _Decision.moved(i, skipped: skipped);
          }
          skipped++;
        }
        if (auto) {
          if (isPlayable(_trackIds[_currentIndex])) {
            return _Decision.replayed(skipped: skipped);
          }
          return _Decision.stopped(skipped: skipped + 1);
        }
        return _Decision.blocked(skipped: skipped);
      case PlaybackMode.repeatOne:
        if (auto) {
          if (isPlayable(_trackIds[_currentIndex])) {
            return const _Decision.replayed();
          }
          return const _Decision.stopped();
        }
        var skipped = 0;
        for (var step = 1; step < length; step++) {
          final i = (_currentIndex + step) % length;
          if (isPlayable(_trackIds[i])) {
            return _Decision.moved(i, skipped: skipped);
          }
          skipped++;
        }
        return _Decision.blocked(skipped: skipped);
      case PlaybackMode.shuffle:
        final plan = _planShuffleNext(isPlayable);
        if (plan.candidates.isNotEmpty) {
          final pick = rng == null
              ? plan.candidates.first
              : plan.candidates[rng.nextInt(plan.candidates.length)];
          final history = plan.freshRound
              ? <int>[_currentIndex, pick]
              : <int>[..._shuffleHistory, pick];
          return _Decision.moved(pick, history: history, skipped: plan.skipped);
        }
        if (auto) {
          if (isPlayable(_trackIds[_currentIndex])) {
            return _Decision.replayed(skipped: plan.skipped);
          }
          return _Decision.stopped(skipped: plan.skipped + 1);
        }
        return _Decision.blocked(skipped: plan.skipped);
    }
  }

  _Decision _planPrevious(bool Function(String trackId) isPlayable) {
    final length = _trackIds.length;
    if (length == 0) {
      return const _Decision.blocked();
    }
    switch (_mode) {
      case PlaybackMode.sequential:
        var skipped = 0;
        for (var i = _currentIndex - 1; i >= 0; i--) {
          if (isPlayable(_trackIds[i])) {
            return _Decision.moved(i, skipped: skipped);
          }
          skipped++;
        }
        return _Decision.blocked(skipped: skipped);
      case PlaybackMode.repeatAll:
      case PlaybackMode.repeatOne:
        var skipped = 0;
        for (var step = 1; step < length; step++) {
          final i = (_currentIndex - step) % length;
          if (isPlayable(_trackIds[i])) {
            return _Decision.moved(i, skipped: skipped);
          }
          skipped++;
        }
        return _Decision.blocked(skipped: skipped);
      case PlaybackMode.shuffle:
        var skipped = 0;
        for (var j = _shuffleHistory.length - 2; j >= 0; j--) {
          final i = _shuffleHistory[j];
          if (isPlayable(_trackIds[i])) {
            return _Decision.moved(
              i,
              history: _shuffleHistory.sublist(0, j + 1),
              skipped: skipped,
            );
          }
          skipped++;
        }
        return _Decision.blocked(skipped: skipped);
    }
  }

  _ShuffleNext _planShuffleNext(bool Function(String trackId) isPlayable) {
    final visited = _shuffleHistory.toSet();
    final candidates = <int>[];
    var skipped = 0;
    for (var i = 0; i < _trackIds.length; i++) {
      if (i == _currentIndex || visited.contains(i)) continue;
      if (isPlayable(_trackIds[i])) {
        candidates.add(i);
      } else {
        skipped++;
      }
    }
    if (candidates.isNotEmpty) {
      return _ShuffleNext(
        candidates: candidates,
        freshRound: false,
        skipped: skipped,
      );
    }
    final fresh = <int>[];
    var freshSkipped = 0;
    for (var i = 0; i < _trackIds.length; i++) {
      if (i == _currentIndex) continue;
      if (isPlayable(_trackIds[i])) {
        fresh.add(i);
      } else {
        freshSkipped++;
      }
    }
    return _ShuffleNext(
      candidates: fresh,
      freshRound: fresh.isNotEmpty,
      skipped: freshSkipped,
    );
  }
}

class _Decision {
  const _Decision({
    required this.kind,
    this.toIndex,
    this.history,
    this.skipped = 0,
  });

  const _Decision.moved(int index, {List<int>? history, int skipped = 0})
    : this(
        kind: QueueMoveKind.moved,
        toIndex: index,
        history: history,
        skipped: skipped,
      );

  const _Decision.replayed({int skipped = 0})
    : this(kind: QueueMoveKind.replayed, skipped: skipped);

  const _Decision.stopped({int skipped = 0})
    : this(kind: QueueMoveKind.stopped, skipped: skipped);

  const _Decision.blocked({int skipped = 0})
    : this(kind: QueueMoveKind.blocked, skipped: skipped);

  final QueueMoveKind kind;
  final int? toIndex;
  final List<int>? history;
  final int skipped;
}

class _ShuffleNext {
  const _ShuffleNext({
    required this.candidates,
    required this.freshRound,
    required this.skipped,
  });

  final List<int> candidates;
  final bool freshRound;
  final int skipped;
}
