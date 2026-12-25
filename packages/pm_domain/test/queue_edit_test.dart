import 'package:pm_domain/pm_domain.dart';
import 'package:test/test.dart';

import 'helpers.dart';

const QueueEditResult _rejected = QueueEditResult(
  applied: false,
  currentChanged: false,
  positionReset: false,
  becameEmpty: false,
);

const QueueEditResult _plainApplied = QueueEditResult(
  applied: true,
  currentChanged: false,
  positionReset: false,
  becameEmpty: false,
);

const QueueEditResult _currentRemoved = QueueEditResult(
  applied: true,
  currentChanged: true,
  positionReset: true,
  becameEmpty: false,
);

const QueueEditResult _emptied = QueueEditResult(
  applied: true,
  currentChanged: true,
  positionReset: true,
  becameEmpty: true,
);

void main() {
  group('removeAt', () {
    test('rejects out-of-range indices without changing state', () {
      final empty = QueueStateMachine();
      expect(empty.removeAt(0), _rejected);
      expect(empty.removeAt(-1), _rejected);

      final machine = machineWith(sixTracks, startIndex: 3);
      expect(machine.removeAt(-1), _rejected);
      expect(machine.removeAt(6), _rejected);
      expect(machine.removeAt(100), _rejected);
      expect(machine.trackIds, sixTracks);
      expect(machine.currentIndex, 3);
      expect(machine.currentTrackId, 't4');
      expectInvariants(machine);
    });

    test(
      'removing before the current shifts its index and keeps the track',
      () {
        final machine = machineWith(sixTracks, startIndex: 3);
        expect(machine.removeAt(0), _plainApplied);
        expect(machine.trackIds, <String>['t2', 't3', 't4', 't5', 't6']);
        expect(machine.currentIndex, 2);
        expect(machine.currentTrackId, 't4');
        expect(machine.canClear, isTrue);
        expectInvariants(machine);
      },
    );

    test('removing after the current leaves its index unchanged', () {
      final machine = machineWith(sixTracks, startIndex: 3);
      expect(machine.removeAt(5), _plainApplied);
      expect(machine.trackIds, <String>['t1', 't2', 't3', 't4', 't5']);
      expect(machine.currentIndex, 3);
      expect(machine.currentTrackId, 't4');
      expectInvariants(machine);

      final middle = machineWith(sixTracks, startIndex: 1);
      expect(middle.removeAt(4), _plainApplied);
      expect(middle.currentIndex, 1);
      expect(middle.currentTrackId, 't2');
      expectInvariants(middle);
    });

    test('removing the current track selects min(index, newLength - 1)', () {
      final middle = machineWith(sixTracks, startIndex: 3);
      expect(middle.removeAt(3), _currentRemoved);
      expect(middle.trackIds, <String>['t1', 't2', 't3', 't5', 't6']);
      expect(middle.currentIndex, 3);
      expect(middle.currentTrackId, 't5');
      expectInvariants(middle);

      final last = machineWith(sixTracks, startIndex: 5);
      expect(last.removeAt(5), _currentRemoved);
      expect(last.trackIds, <String>['t1', 't2', 't3', 't4', 't5']);
      expect(last.currentIndex, 4);
      expect(last.currentTrackId, 't5');
      expectInvariants(last);

      final first = machineWith(sixTracks, startIndex: 0);
      expect(first.removeAt(0), _currentRemoved);
      expect(first.currentIndex, 0);
      expect(first.currentTrackId, 't2');
      expectInvariants(first);
    });

    test(
      'removing the final track empties the queue and clears shuffle state',
      () {
        final machine = machineWith(<String>[
          'only',
        ], mode: PlaybackMode.shuffle);
        expect(machine.removeAt(0), _emptied);
        expect(machine.isEmpty, isTrue);
        expect(machine.currentIndex, -1);
        expect(machine.currentTrackId, isNull);
        expect(machine.shuffleHistory, isEmpty);
        expect(machine.canClear, isFalse);
        expect(
          machine.nextAuto(isPlayable: allPlayable),
          expectedMove(QueueMoveKind.stopped, fromIndex: -1),
        );
        expect(
          machine.nextManual(isPlayable: allPlayable),
          expectedMove(QueueMoveKind.blocked, fromIndex: -1),
        );
        expectInvariants(machine);
      },
    );

    test('removing one by one reports the flags for each step', () {
      final machine = machineWith(<String>['a', 'b', 'c'], startIndex: 1);
      expect(machine.removeAt(0), _plainApplied);
      expect(machine.trackIds, <String>['b', 'c']);
      expect(machine.currentIndex, 0);
      expect(machine.currentTrackId, 'b');

      expect(machine.removeAt(0), _currentRemoved);
      expect(machine.trackIds, <String>['c']);
      expect(machine.currentIndex, 0);
      expect(machine.currentTrackId, 'c');

      expect(machine.removeAt(0), _emptied);
      expect(machine.isEmpty, isTrue);
      expect(machine.currentIndex, -1);
      expectInvariants(machine);
    });

    test('works by index with duplicate track ids', () {
      final nonCurrent = machineWith(<String>[
        'a',
        'b',
        'a',
        'c',
      ], startIndex: 2);
      expect(nonCurrent.currentTrackId, 'a');
      expect(nonCurrent.removeAt(0), _plainApplied);
      expect(nonCurrent.trackIds, <String>['b', 'a', 'c']);
      expect(nonCurrent.currentIndex, 1);
      expect(nonCurrent.currentTrackId, 'a');
      expectInvariants(nonCurrent);

      final current = machineWith(<String>['a', 'b', 'a', 'c'], startIndex: 2);
      expect(current.removeAt(2), _currentRemoved);
      expect(current.trackIds, <String>['a', 'b', 'c']);
      expect(current.currentIndex, 2);
      expect(current.currentTrackId, 'c');
      expectInvariants(current);

      final duplicateRemains = machineWith(<String>[
        'a',
        'a',
        'b',
      ], startIndex: 0);
      expect(duplicateRemains.removeAt(0), _currentRemoved);
      expect(duplicateRemains.trackIds, <String>['a', 'b']);
      expect(duplicateRemains.currentIndex, 0);
      expect(duplicateRemains.currentTrackId, 'a');
      expectInvariants(duplicateRemains);
    });

    test('resets shuffle history to the new current index after every edit', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      machine.nextAuto(isPlayable: allPlayable);
      machine.nextAuto(isPlayable: allPlayable);
      expect(machine.shuffleHistory, <int>[0, 1, 2]);

      expect(machine.removeAt(5), _plainApplied);
      expect(machine.currentIndex, 2);
      expect(machine.shuffleHistory, <int>[2]);

      machine.nextAuto(isPlayable: allPlayable);
      machine.nextAuto(isPlayable: allPlayable);
      expect(machine.shuffleHistory, <int>[2, 0, 1]);

      // Two auto moves picked 0 then 1, so the current track is t2 at index 1.
      // Remove an element before it: [t1, t2, t3, t4, t5] -> [t2, t3, t4, t5].
      expect(machine.removeAt(0), _plainApplied);
      expect(machine.currentIndex, 0);
      expect(machine.currentTrackId, 't2');
      expect(machine.shuffleHistory, <int>[0]);

      machine.nextAuto(isPlayable: allPlayable);
      expect(machine.shuffleHistory.length, 2);

      final current = machine.currentIndex;
      expect(machine.removeAt(current), _currentRemoved);
      expect(machine.shuffleHistory, <int>[machine.currentIndex]);
      expectInvariants(machine);
    });
  });

  group('move', () {
    test('rejects out-of-range indices without changing state', () {
      final empty = QueueStateMachine();
      expect(empty.move(0, 0), _rejected);

      final machine = machineWith(sixTracks, startIndex: 2);
      expect(machine.move(-1, 0), _rejected);
      expect(machine.move(0, -1), _rejected);
      expect(machine.move(6, 0), _rejected);
      expect(machine.move(0, 6), _rejected);
      expect(machine.move(6, 6), _rejected);
      expect(machine.move(-7, -3), _rejected);
      expect(machine.trackIds, sixTracks);
      expect(machine.currentIndex, 2);
      expect(machine.currentTrackId, 't3');
      expectInvariants(machine);
    });

    test('uses remove-then-insert indices for non-current moves', () {
      final first = machineWith(<String>[
        'a',
        'b',
        'c',
        'd',
        'e',
      ], startIndex: 2);
      expect(first.move(0, 4), _plainApplied);
      expect(first.trackIds, <String>['b', 'c', 'd', 'e', 'a']);
      expect(first.currentIndex, 1);
      expect(first.currentTrackId, 'c');
      expectInvariants(first);

      final last = machineWith(<String>[
        'a',
        'b',
        'c',
        'd',
        'e',
      ], startIndex: 2);
      expect(last.move(4, 0), _plainApplied);
      expect(last.trackIds, <String>['e', 'a', 'b', 'c', 'd']);
      expect(last.currentIndex, 3);
      expect(last.currentTrackId, 'c');
      expectInvariants(last);

      final beforeToAfter = machineWith(<String>[
        'a',
        'b',
        'c',
        'd',
        'e',
      ], startIndex: 2);
      expect(beforeToAfter.move(1, 3), _plainApplied);
      expect(beforeToAfter.trackIds, <String>['a', 'c', 'd', 'b', 'e']);
      expect(beforeToAfter.currentIndex, 1);
      expect(beforeToAfter.currentTrackId, 'c');
      expectInvariants(beforeToAfter);

      final afterToBefore = machineWith(<String>[
        'a',
        'b',
        'c',
        'd',
        'e',
      ], startIndex: 2);
      expect(afterToBefore.move(3, 1), _plainApplied);
      expect(afterToBefore.trackIds, <String>['a', 'd', 'b', 'c', 'e']);
      expect(afterToBefore.currentIndex, 3);
      expect(afterToBefore.currentTrackId, 'c');
      expectInvariants(afterToBefore);
    });

    test(
      'moving the current element preserves its id and updates its index',
      () {
        final forward = machineWith(<String>[
          'a',
          'b',
          'c',
          'd',
          'e',
        ], startIndex: 2);
        expect(forward.move(2, 4), _plainApplied);
        expect(forward.trackIds, <String>['a', 'b', 'd', 'e', 'c']);
        expect(forward.currentIndex, 4);
        expect(forward.currentTrackId, 'c');
        expect(forward.shuffleHistory, isEmpty);
        expectInvariants(forward);

        final backward = machineWith(<String>[
          'a',
          'b',
          'c',
          'd',
          'e',
        ], startIndex: 2);
        expect(backward.move(2, 0), _plainApplied);
        expect(backward.trackIds, <String>['c', 'a', 'b', 'd', 'e']);
        expect(backward.currentIndex, 0);
        expect(backward.currentTrackId, 'c');
        expectInvariants(backward);

        final same = machineWith(<String>[
          'a',
          'b',
          'c',
          'd',
          'e',
        ], startIndex: 2);
        expect(same.move(2, 2), _plainApplied);
        expect(same.trackIds, <String>['a', 'b', 'c', 'd', 'e']);
        expect(same.currentIndex, 2);
        expect(same.currentTrackId, 'c');
        expectInvariants(same);

        final unrelatedSame = machineWith(<String>[
          'a',
          'b',
          'c',
          'd',
          'e',
        ], startIndex: 2);
        expect(unrelatedSame.move(0, 0), _plainApplied);
        expect(unrelatedSame.trackIds, <String>['a', 'b', 'c', 'd', 'e']);
        expect(unrelatedSame.currentIndex, 2);
        expect(unrelatedSame.currentTrackId, 'c');
        expectInvariants(unrelatedSame);
      },
    );

    test(
      'duplicate ids are moved by index and the current element is preserved',
      () {
        final machine = machineWith(<String>[
          'a',
          'b',
          'a',
          'c',
        ], startIndex: 2);
        expect(machine.move(0, 3), _plainApplied);
        expect(machine.trackIds, <String>['b', 'a', 'c', 'a']);
        expect(machine.currentIndex, 1);
        expect(machine.currentTrackId, 'a');
        expectInvariants(machine);

        final currentMoved = machineWith(<String>[
          'a',
          'b',
          'a',
          'c',
        ], startIndex: 2);
        expect(currentMoved.move(2, 0), _plainApplied);
        expect(currentMoved.trackIds, <String>['a', 'a', 'b', 'c']);
        expect(currentMoved.currentIndex, 0);
        expect(currentMoved.currentTrackId, 'a');
        expectInvariants(currentMoved);
      },
    );

    test('resets shuffle history after every applied move', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      machine.nextAuto(isPlayable: allPlayable);
      machine.nextAuto(isPlayable: allPlayable);
      expect(machine.shuffleHistory, <int>[0, 1, 2]);
      expect(machine.currentTrackId, 't3');

      expect(machine.move(0, 4), _plainApplied);
      expect(machine.trackIds, <String>['t2', 't3', 't4', 't5', 't1', 't6']);
      expect(machine.currentIndex, 1);
      expect(machine.currentTrackId, 't3');
      expect(machine.shuffleHistory, <int>[1]);
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 1),
      );

      expect(machine.move(1, 4), _plainApplied);
      expect(machine.trackIds, <String>['t2', 't4', 't5', 't1', 't3', 't6']);
      expect(machine.currentIndex, 4);
      expect(machine.currentTrackId, 't3');
      expect(machine.shuffleHistory, <int>[4]);

      machine.nextAuto(isPlayable: allPlayable);
      expect(machine.shuffleHistory, <int>[4, 0]);
      expect(machine.currentIndex, 0);
      expect(machine.currentTrackId, 't2');

      expect(machine.move(2, 0), _plainApplied);
      expect(machine.trackIds, <String>['t5', 't2', 't4', 't1', 't3', 't6']);
      expect(machine.currentIndex, 1);
      expect(machine.currentTrackId, 't2');
      expect(machine.shuffleHistory, <int>[1]);
      expectInvariants(machine);
    });
  });

  group('clearKeepingCurrent', () {
    test('reduces a multi-track queue to the current track at index 0', () {
      final machine = machineWith(sixTracks, startIndex: 3);
      expect(machine.clearKeepingCurrent(), _plainApplied);
      expect(machine.trackIds, <String>['t4']);
      expect(machine.currentIndex, 0);
      expect(machine.currentTrackId, 't4');
      expect(machine.canClear, isFalse);
      expect(machine.isEmpty, isFalse);
      expect(machine.shuffleHistory, isEmpty);
      expect(machine.canNext(isPlayable: allPlayable), isFalse);
      expect(machine.canPrevious(isPlayable: allPlayable), isFalse);
      expect(
        machine.nextAuto(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.stopped, fromIndex: 0),
      );
      expectInvariants(machine);
    });

    test('keeps only one copy when the current id is duplicated', () {
      final machine = machineWith(<String>[
        'a',
        'b',
        'a',
        'c',
        'a',
      ], startIndex: 2);
      expect(machine.clearKeepingCurrent(), _plainApplied);
      expect(machine.trackIds, <String>['a']);
      expect(machine.currentIndex, 0);
      expect(machine.currentTrackId, 'a');
      expectInvariants(machine);

      final lastDuplicate = machineWith(<String>[
        'a',
        'b',
        'a',
        'c',
        'a',
      ], startIndex: 4);
      expect(lastDuplicate.clearKeepingCurrent(), _plainApplied);
      expect(lastDuplicate.trackIds, <String>['a']);
      expect(lastDuplicate.currentIndex, 0);
      expectInvariants(lastDuplicate);
    });

    test('is rejected for empty and single-track queues without changes', () {
      final empty = QueueStateMachine();
      expect(empty.clearKeepingCurrent(), _rejected);
      expect(empty.isEmpty, isTrue);

      final single = machineWith(<String>['only'], mode: PlaybackMode.shuffle);
      final historyBefore = single.shuffleHistory.toList();
      expect(single.clearKeepingCurrent(), _rejected);
      expect(single.trackIds, <String>['only']);
      expect(single.currentIndex, 0);
      expect(single.currentTrackId, 'only');
      expect(single.shuffleHistory, historyBefore);
      expectInvariants(single);
    });

    test('resets shuffle history to [0] in shuffle mode', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(<int>[0, 0]),
      );
      machine.nextAuto(isPlayable: allPlayable);
      machine.nextAuto(isPlayable: allPlayable);
      expect(machine.shuffleHistory, <int>[0, 1, 2]);
      expect(machine.clearKeepingCurrent(), _plainApplied);
      expect(machine.trackIds, <String>['t3']);
      expect(machine.currentIndex, 0);
      expect(machine.shuffleHistory, <int>[0]);
      expectInvariants(machine);
    });

    test('cleared single-track queue replays in loop modes', () {
      for (final mode in <PlaybackMode>[
        PlaybackMode.repeatAll,
        PlaybackMode.repeatOne,
        PlaybackMode.shuffle,
      ]) {
        final machine = machineWith(sixTracks, startIndex: 4, mode: mode);
        expect(machine.clearKeepingCurrent(), _plainApplied);
        expect(machine.trackIds, <String>['t5']);
        expect(
          machine.nextAuto(isPlayable: allPlayable),
          expectedMove(
            QueueMoveKind.replayed,
            fromIndex: 0,
            toIndex: 0,
            trackId: 't5',
          ),
        );
        expect(machine.currentIndex, 0);
        expect(
          machine.nextManual(isPlayable: allPlayable),
          expectedMove(QueueMoveKind.blocked, fromIndex: 0),
        );
        expect(
          machine.previousManual(isPlayable: allPlayable),
          expectedMove(QueueMoveKind.blocked, fromIndex: 0),
        );
        expectInvariants(machine);
      }
    });
  });
}
