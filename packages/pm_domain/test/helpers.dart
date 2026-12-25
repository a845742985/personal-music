import 'dart:math';

import 'package:pm_domain/pm_domain.dart';
import 'package:test/test.dart';

/// Six playable tracks used by the mode/table tests.
const List<String> sixTracks = <String>['t1', 't2', 't3', 't4', 't5', 't6'];

bool allPlayable(String trackId) => true;

bool nonePlayable(String trackId) => false;

bool Function(String trackId) playableOnly(Set<String> ids) =>
    (String trackId) => ids.contains(trackId);

bool Function(String trackId) unplayableOnly(Set<String> ids) =>
    (String trackId) => !ids.contains(trackId);

/// Builds a machine and starts it with [trackIds] (or an empty queue when the
/// list is empty).
QueueStateMachine machineWith(
  List<String> trackIds, {
  int startIndex = 0,
  PlaybackMode mode = PlaybackMode.sequential,
  Random? random,
}) {
  final machine = QueueStateMachine(mode: mode, random: random);
  machine.startQueue(trackIds, startIndex: trackIds.isEmpty ? -1 : startIndex);
  return machine;
}

QueueMove expectedMove(
  QueueMoveKind kind, {
  required int fromIndex,
  int? toIndex,
  String? trackId,
  int skipped = 0,
}) {
  return QueueMove(
    kind: kind,
    fromIndex: fromIndex,
    toIndex: toIndex,
    trackId: trackId,
    skipped: skipped,
  );
}

/// Asserts all state invariants and that the exposed collections are read-only.
void expectInvariants(QueueStateMachine machine) {
  final ids = machine.trackIds.toList();
  if (ids.isEmpty) {
    expect(machine.isEmpty, isTrue);
    expect(machine.currentIndex, -1);
    expect(machine.currentTrackId, isNull);
    expect(machine.shuffleHistory, isEmpty);
    expect(machine.canClear, isFalse);
  } else {
    expect(machine.isEmpty, isFalse);
    expect(machine.currentIndex, inInclusiveRange(0, ids.length - 1));
    expect(machine.currentTrackId, ids[machine.currentIndex]);
    expect(machine.canClear, ids.length > 1);
    if (machine.mode == PlaybackMode.shuffle) {
      final history = machine.shuffleHistory;
      expect(history, isNotEmpty);
      expect(history.last, machine.currentIndex);
      expect(history.toSet().length, history.length);
      for (final index in history) {
        expect(index, inInclusiveRange(0, ids.length - 1));
      }
    } else {
      expect(machine.shuffleHistory, isEmpty);
    }
  }
  expect(() => machine.trackIds.add('extra'), throwsUnsupportedError);
  expect(() => machine.trackIds.clear(), throwsUnsupportedError);
  expect(() => machine.trackIds[0] = 'extra', throwsUnsupportedError);
  expect(() => machine.shuffleHistory.add(0), throwsUnsupportedError);
  expect(() => machine.shuffleHistory.clear(), throwsUnsupportedError);
}

/// A [Random] that returns the scripted values in order (then zero), so shuffle
/// pick order can be asserted exactly.
class FixedRandom implements Random {
  FixedRandom([List<int> values = const <int>[]])
    : _values = List<int>.of(values);

  final List<int> _values;

  int _next() {
    if (_values.isNotEmpty) return _values.removeAt(0);
    return 0;
  }

  @override
  int nextInt(int max) {
    if (max <= 0) {
      throw RangeError.range(max, 1, null, 'max');
    }
    return _next() % max;
  }

  @override
  double nextDouble() => 0;

  @override
  bool nextBool() => false;
}
