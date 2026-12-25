/// What a next/previous transition did.
enum QueueMoveKind {
  /// The current index moved to another queue position.
  moved,

  /// The same current track restarts from the beginning.
  replayed,

  /// Automatic playback reached its natural end; the current index is kept.
  stopped,

  /// The manual request could not proceed; the state is unchanged.
  blocked,
}

/// Immutable result of [QueueStateMachine.nextAuto],
/// [QueueStateMachine.nextManual] and [QueueStateMachine.previousManual].
///
/// [fromIndex] is always the current index before the transition (`-1` for an
/// empty queue). [toIndex] and [trackId] are set only for [QueueMoveKind.moved]
/// and [QueueMoveKind.replayed]; they are `null` for [QueueMoveKind.stopped]
/// and [QueueMoveKind.blocked]. [skipped] reports how many unplayable queue
/// positions were bypassed while resolving the transition.
class QueueMove {
  const QueueMove({
    required this.kind,
    required this.fromIndex,
    this.toIndex,
    this.trackId,
    this.skipped = 0,
  });

  final QueueMoveKind kind;
  final int fromIndex;
  final int? toIndex;
  final String? trackId;
  final int skipped;

  @override
  bool operator ==(Object other) {
    return other is QueueMove &&
        other.kind == kind &&
        other.fromIndex == fromIndex &&
        other.toIndex == toIndex &&
        other.trackId == trackId &&
        other.skipped == skipped;
  }

  @override
  int get hashCode => Object.hash(kind, fromIndex, toIndex, trackId, skipped);

  @override
  String toString() {
    return 'QueueMove(kind: ${kind.name}, fromIndex: $fromIndex, '
        'toIndex: $toIndex, trackId: $trackId, skipped: $skipped)';
  }
}

/// Immutable result of a queue edit ([QueueStateMachine.removeAt],
/// [QueueStateMachine.move], [QueueStateMachine.clearKeepingCurrent]).
///
/// When [applied] is `false` the edit was rejected and the state is unchanged;
/// the other three flags are then always `false`.
class QueueEditResult {
  const QueueEditResult({
    required this.applied,
    required this.currentChanged,
    required this.positionReset,
    required this.becameEmpty,
  });

  /// Whether the edit was accepted (the queue is non-empty and indices were
  /// valid).
  final bool applied;

  /// Whether the current track changed (it was removed or the queue emptied).
  final bool currentChanged;

  /// Whether the playback position must reset (true whenever the current track
  /// was removed, including removal of the last remaining track).
  final bool positionReset;

  /// Whether this edit removed the last remaining track.
  final bool becameEmpty;

  @override
  bool operator ==(Object other) {
    return other is QueueEditResult &&
        other.applied == applied &&
        other.currentChanged == currentChanged &&
        other.positionReset == positionReset &&
        other.becameEmpty == becameEmpty;
  }

  @override
  int get hashCode =>
      Object.hash(applied, currentChanged, positionReset, becameEmpty);

  @override
  String toString() {
    return 'QueueEditResult(applied: $applied, '
        'currentChanged: $currentChanged, positionReset: $positionReset, '
        'becameEmpty: $becameEmpty)';
  }
}
