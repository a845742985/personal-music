import 'package:pm_domain/pm_domain.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('construction and getters', () {
    test('defaults to an empty sequential queue', () {
      final machine = QueueStateMachine();
      expect(machine.mode, PlaybackMode.sequential);
      expect(machine.isEmpty, isTrue);
      expect(machine.trackIds, isEmpty);
      expect(machine.currentIndex, -1);
      expect(machine.currentTrackId, isNull);
      expect(machine.shuffleHistory, isEmpty);
      expect(machine.canClear, isFalse);
      expectInvariants(machine);
    });

    test('empty queue transitions do not throw and never call isPlayable', () {
      var calls = 0;
      bool isPlayable(String trackId) {
        calls += 1;
        return true;
      }

      final machine = QueueStateMachine();
      expect(
        machine.nextAuto(isPlayable: isPlayable),
        expectedMove(QueueMoveKind.stopped, fromIndex: -1),
      );
      expect(
        machine.nextManual(isPlayable: isPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: -1),
      );
      expect(
        machine.previousManual(isPlayable: isPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: -1),
      );
      expect(machine.canNext(isPlayable: isPlayable), isFalse);
      expect(machine.canPrevious(isPlayable: isPlayable), isFalse);
      expect(calls, 0);
      expectInvariants(machine);
    });

    test('empty queue edits are rejected without changing state', () {
      final machine = QueueStateMachine();
      expect(
        machine.removeAt(0),
        const QueueEditResult(
          applied: false,
          currentChanged: false,
          positionReset: false,
          becameEmpty: false,
        ),
      );
      expect(
        machine.move(0, 0),
        const QueueEditResult(
          applied: false,
          currentChanged: false,
          positionReset: false,
          becameEmpty: false,
        ),
      );
      expect(
        machine.clearKeepingCurrent(),
        const QueueEditResult(
          applied: false,
          currentChanged: false,
          positionReset: false,
          becameEmpty: false,
        ),
      );
      expect(machine.isEmpty, isTrue);
      expectInvariants(machine);
    });

    test('empty queue accepts every mode change but stays empty', () {
      final machine = QueueStateMachine();
      for (final mode in PlaybackMode.values) {
        machine.setMode(mode);
        expect(machine.mode, mode);
        expect(machine.isEmpty, isTrue);
        expect(machine.currentIndex, -1);
        expect(machine.shuffleHistory, isEmpty);
        expectInvariants(machine);
      }
    });

    test('canClear is true only for queues longer than one track', () {
      final empty = QueueStateMachine();
      expect(empty.canClear, isFalse);
      final single = machineWith(<String>['only']);
      expect(single.canClear, isFalse);
      final two = machineWith(<String>['a', 'b']);
      expect(two.canClear, isTrue);
      two.removeAt(1);
      expect(two.canClear, isFalse);
      two.startQueue(<String>[], startIndex: -1);
      expect(two.canClear, isFalse);
    });
  });

  group('startQueue', () {
    test('rejects invalid startIndex for empty and non-empty queues', () {
      final machine = QueueStateMachine();
      expect(
        () => machine.startQueue(<String>[], startIndex: 0),
        throwsArgumentError,
      );
      expect(
        () => machine.startQueue(<String>[], startIndex: -2),
        throwsArgumentError,
      );
      expect(
        () => machine.startQueue(<String>['a'], startIndex: -1),
        throwsArgumentError,
      );
      expect(
        () => machine.startQueue(<String>['a'], startIndex: 1),
        throwsArgumentError,
      );
      expect(
        () => machine.startQueue(<String>['a', 'b'], startIndex: 2),
        throwsArgumentError,
      );
      expect(
        () => machine.startQueue(<String>['a', 'b'], startIndex: -2),
        throwsArgumentError,
      );
    });

    test('failed startQueue calls leave the previous state untouched', () {
      final machine = machineWith(<String>['a', 'b'], startIndex: 1);
      expect(
        () => machine.startQueue(<String>[], startIndex: 1),
        throwsArgumentError,
      );
      expect(
        () => machine.startQueue(<String>['x', 'y', 'z'], startIndex: 3),
        throwsArgumentError,
      );
      expect(machine.trackIds, <String>['a', 'b']);
      expect(machine.currentIndex, 1);
      expect(machine.currentTrackId, 'b');
      expectInvariants(machine);
    });

    test('accepts an empty queue with startIndex -1 and clears the state', () {
      final machine = machineWith(
        sixTracks,
        startIndex: 3,
        mode: PlaybackMode.shuffle,
      );
      machine.startQueue(<String>[], startIndex: -1);
      expect(machine.isEmpty, isTrue);
      expect(machine.currentIndex, -1);
      expect(machine.currentTrackId, isNull);
      expect(machine.shuffleHistory, isEmpty);
      expect(machine.mode, PlaybackMode.shuffle);
      expectInvariants(machine);
    });

    test(
      'copies the list, keeps the mode and starts shuffle at startIndex',
      () {
        final input = <String>['a', 'b', 'c'];
        final machine = machineWith(
          sixTracks,
          startIndex: 4,
          mode: PlaybackMode.shuffle,
          random: FixedRandom(),
        );
        machine.startQueue(input, startIndex: 2);
        input.add('d');
        expect(machine.trackIds, <String>['a', 'b', 'c']);
        expect(machine.currentIndex, 2);
        expect(machine.currentTrackId, 'c');
        expect(machine.mode, PlaybackMode.shuffle);
        expect(machine.shuffleHistory, <int>[2]);
        expectInvariants(machine);
      },
    );

    test('clears shuffle history in non-shuffle modes', () {
      final machine = machineWith(sixTracks, mode: PlaybackMode.repeatOne);
      machine.startQueue(sixTracks, startIndex: 5);
      expect(machine.currentIndex, 5);
      expect(machine.shuffleHistory, isEmpty);
      expectInvariants(machine);
    });

    test('accepts its own live trackIds view as input', () {
      final machine = machineWith(
        sixTracks,
        startIndex: 2,
        mode: PlaybackMode.shuffle,
      );
      machine.startQueue(machine.trackIds, startIndex: 4);
      expect(machine.trackIds, sixTracks);
      expect(machine.currentIndex, 4);
      expect(machine.currentTrackId, 't5');
      expect(machine.shuffleHistory, <int>[4]);
      expectInvariants(machine);
    });

    test('allows duplicate track ids', () {
      final machine = machineWith(
        <String>['a', 'b', 'a', 'a'],
        startIndex: 2,
        mode: PlaybackMode.shuffle,
      );
      expect(machine.trackIds, <String>['a', 'b', 'a', 'a']);
      expect(machine.currentIndex, 2);
      expect(machine.currentTrackId, 'a');
      expect(machine.shuffleHistory, <int>[2]);
      expectInvariants(machine);
    });
  });

  group('playAt', () {
    test('validates the index', () {
      final empty = QueueStateMachine();
      expect(() => empty.playAt(0), throwsArgumentError);
      expect(() => empty.playAt(-1), throwsArgumentError);
      final machine = machineWith(sixTracks);
      expect(() => machine.playAt(-1), throwsArgumentError);
      expect(() => machine.playAt(6), throwsArgumentError);
      expect(machine.currentIndex, 0);
      expect(machine.shuffleHistory, isEmpty);
    });

    test('resets shuffle history to the selected track in shuffle mode', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(<int>[0, 0]),
      );
      expect(machine.shuffleHistory, <int>[0]);
      machine.nextAuto(isPlayable: allPlayable);
      machine.nextAuto(isPlayable: allPlayable);
      expect(machine.shuffleHistory, <int>[0, 1, 2]);
      machine.playAt(4);
      expect(machine.currentIndex, 4);
      expect(machine.currentTrackId, 't5');
      expect(machine.shuffleHistory, <int>[4]);
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 4),
      );
      expectInvariants(machine);
    });

    test('keeps history empty and changes only the index in other modes', () {
      for (final mode in <PlaybackMode>[
        PlaybackMode.sequential,
        PlaybackMode.repeatAll,
        PlaybackMode.repeatOne,
      ]) {
        final machine = machineWith(sixTracks, mode: mode);
        machine.playAt(3);
        expect(machine.currentIndex, 3);
        expect(machine.currentTrackId, 't4');
        expect(machine.shuffleHistory, isEmpty);
        expect(machine.mode, mode);
        expect(machine.trackIds, sixTracks);
        expectInvariants(machine);
      }
    });
  });

  group('read-only views', () {
    test('trackIds and shuffleHistory are live unmodifiable views', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      final idsView = machine.trackIds;
      final historyView = machine.shuffleHistory;
      expect(idsView, sixTracks);
      expect(historyView, <int>[0]);
      expect(() => idsView.add('x'), throwsUnsupportedError);
      expect(() => idsView.removeAt(0), throwsUnsupportedError);
      expect(() => idsView[0] = 'x', throwsUnsupportedError);
      expect(() => historyView.add(4), throwsUnsupportedError);
      expect(() => historyView[0] = 4, throwsUnsupportedError);
      machine.removeAt(1);
      expect(idsView, <String>['t1', 't3', 't4', 't5', 't6']);
      expect(historyView, <int>[0]);
      machine.nextAuto(isPlayable: allPlayable);
      expect(historyView, <int>[0, 1]);
      expectInvariants(machine);
    });
  });

  group('setMode', () {
    test('changes only the mode for every source/target pair', () {
      for (final from in PlaybackMode.values) {
        for (final to in PlaybackMode.values) {
          final machine = machineWith(sixTracks, startIndex: 3, mode: from);
          final beforeIds = machine.trackIds.toList();
          machine.setMode(to);
          expect(machine.mode, to);
          expect(machine.trackIds, beforeIds);
          expect(machine.currentIndex, 3);
          expect(machine.currentTrackId, 't4');
          if (to == PlaybackMode.shuffle) {
            expect(machine.shuffleHistory, <int>[3]);
          } else {
            expect(machine.shuffleHistory, isEmpty);
          }
          expectInvariants(machine);
        }
      }
    });

    test('entering shuffle starts a new arrangement at the current track', () {
      final machine = machineWith(
        sixTracks,
        startIndex: 3,
        mode: PlaybackMode.repeatAll,
        random: FixedRandom(),
      );
      expect(machine.shuffleHistory, isEmpty);
      machine.setMode(PlaybackMode.shuffle);
      expect(machine.shuffleHistory, <int>[3]);
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 3),
      );
      final move = machine.nextManual(isPlayable: allPlayable);
      expect(
        move,
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 3,
          toIndex: 0,
          trackId: 't1',
        ),
      );
      expect(machine.shuffleHistory, <int>[3, 0]);
      expectInvariants(machine);
    });

    test(
      'leaving shuffle clears history and applies the new mode at current',
      () {
        final machine = machineWith(
          sixTracks,
          mode: PlaybackMode.shuffle,
          random: FixedRandom(<int>[0, 0, 0]),
        );
        machine.nextManual(isPlayable: allPlayable);
        machine.nextManual(isPlayable: allPlayable);
        machine.nextManual(isPlayable: allPlayable);
        expect(machine.shuffleHistory, <int>[0, 1, 2, 3]);
        expect(machine.currentIndex, 3);
        machine.setMode(PlaybackMode.sequential);
        expect(machine.currentIndex, 3);
        expect(machine.trackIds, sixTracks);
        expect(machine.shuffleHistory, isEmpty);
        expect(
          machine.nextAuto(isPlayable: allPlayable),
          expectedMove(
            QueueMoveKind.moved,
            fromIndex: 3,
            toIndex: 4,
            trackId: 't5',
          ),
        );
        expect(
          machine.previousManual(isPlayable: allPlayable),
          expectedMove(
            QueueMoveKind.moved,
            fromIndex: 4,
            toIndex: 3,
            trackId: 't4',
          ),
        );
        expectInvariants(machine);
      },
    );

    test('leaving shuffle at the last track stops in sequential mode', () {
      final machine = machineWith(
        sixTracks,
        startIndex: 5,
        mode: PlaybackMode.shuffle,
      );
      machine.setMode(PlaybackMode.sequential);
      expect(machine.shuffleHistory, isEmpty);
      expect(
        machine.nextAuto(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.stopped, fromIndex: 5),
      );
      expect(
        machine.nextManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 5),
      );
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 5,
          toIndex: 4,
          trackId: 't5',
        ),
      );
      expectInvariants(machine);
    });

    test(
      'leaving shuffle at the first track blocks previous in sequential mode',
      () {
        final machine = machineWith(
          sixTracks,
          startIndex: 0,
          mode: PlaybackMode.shuffle,
        );
        machine.nextAuto(isPlayable: allPlayable);
        machine.playAt(0);
        machine.setMode(PlaybackMode.sequential);
        expect(
          machine.previousManual(isPlayable: allPlayable),
          expectedMove(QueueMoveKind.blocked, fromIndex: 0),
        );
        expect(
          machine.nextAuto(isPlayable: allPlayable),
          expectedMove(
            QueueMoveKind.moved,
            fromIndex: 0,
            toIndex: 1,
            trackId: 't2',
          ),
        );
      },
    );

    test('setting shuffle while already shuffling preserves the round', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      machine.nextAuto(isPlayable: allPlayable);
      machine.nextAuto(isPlayable: allPlayable);
      expect(machine.shuffleHistory, <int>[0, 1, 2]);
      machine.setMode(PlaybackMode.shuffle);
      expect(machine.shuffleHistory, <int>[0, 1, 2]);
      expect(machine.currentIndex, 2);
      machine.setMode(PlaybackMode.repeatAll);
      expect(machine.shuffleHistory, isEmpty);
      machine.setMode(PlaybackMode.repeatAll);
      expect(machine.shuffleHistory, isEmpty);
      expect(machine.currentIndex, 2);
      expect(machine.currentTrackId, 't3');
    });

    test('setting the same non-shuffle mode is a no-op', () {
      for (final mode in <PlaybackMode>[
        PlaybackMode.sequential,
        PlaybackMode.repeatAll,
        PlaybackMode.repeatOne,
      ]) {
        final machine = machineWith(sixTracks, startIndex: 2, mode: mode);
        machine.setMode(mode);
        expect(machine.mode, mode);
        expect(machine.currentIndex, 2);
        expect(machine.trackIds, sixTracks);
        expect(machine.shuffleHistory, isEmpty);
        expectInvariants(machine);
      }
    });
  });

  group('restored', () {
    test('restores an empty queue with currentIndex -1 for every mode', () {
      for (final mode in PlaybackMode.values) {
        final machine = QueueStateMachine.restored(
          trackIds: <String>[],
          currentIndex: -1,
          mode: mode,
        );
        expect(machine.mode, mode);
        expect(machine.isEmpty, isTrue);
        expect(machine.currentIndex, -1);
        expect(machine.currentTrackId, isNull);
        expect(machine.shuffleHistory, isEmpty);
        expect(machine.trackIds, isEmpty);
        expectInvariants(machine);
      }
    });

    test('restores a non-empty queue and rebuilds shuffle history', () {
      for (final mode in PlaybackMode.values) {
        final machine = QueueStateMachine.restored(
          trackIds: sixTracks,
          currentIndex: 3,
          mode: mode,
          random: FixedRandom(),
        );
        expect(machine.trackIds, sixTracks);
        expect(machine.currentIndex, 3);
        expect(machine.currentTrackId, 't4');
        expect(machine.mode, mode);
        if (mode == PlaybackMode.shuffle) {
          expect(machine.shuffleHistory, <int>[3]);
          expect(
            machine.previousManual(isPlayable: allPlayable),
            expectedMove(QueueMoveKind.blocked, fromIndex: 3),
          );
          final move = machine.nextManual(isPlayable: allPlayable);
          expect(
            move,
            expectedMove(
              QueueMoveKind.moved,
              fromIndex: 3,
              toIndex: 0,
              trackId: 't1',
            ),
          );
          expect(machine.shuffleHistory, <int>[3, 0]);
        } else {
          expect(machine.shuffleHistory, isEmpty);
        }
        expectInvariants(machine);
      }
    });

    test(
      'rejects invalid trackIds/currentIndex combinations with ArgumentError',
      () {
        for (final mode in PlaybackMode.values) {
          expect(
            () => QueueStateMachine.restored(
              trackIds: <String>[],
              currentIndex: 0,
              mode: mode,
            ),
            throwsArgumentError,
          );
          expect(
            () => QueueStateMachine.restored(
              trackIds: <String>[],
              currentIndex: -2,
              mode: mode,
            ),
            throwsArgumentError,
          );
          expect(
            () => QueueStateMachine.restored(
              trackIds: <String>['a'],
              currentIndex: -1,
              mode: mode,
            ),
            throwsArgumentError,
          );
          expect(
            () => QueueStateMachine.restored(
              trackIds: <String>['a'],
              currentIndex: 1,
              mode: mode,
            ),
            throwsArgumentError,
          );
          expect(
            () => QueueStateMachine.restored(
              trackIds: <String>['a', 'b'],
              currentIndex: 2,
              mode: mode,
            ),
            throwsArgumentError,
          );
          expect(
            () => QueueStateMachine.restored(
              trackIds: <String>['a', 'b'],
              currentIndex: -2,
              mode: mode,
            ),
            throwsArgumentError,
          );
        }
      },
    );

    test('copies the provided track list', () {
      final input = <String>['a', 'b', 'c'];
      final machine = QueueStateMachine.restored(
        trackIds: input,
        currentIndex: 1,
        mode: PlaybackMode.repeatAll,
      );
      input
        ..clear()
        ..add('z');
      expect(machine.trackIds, <String>['a', 'b', 'c']);
      expect(machine.currentTrackId, 'b');
      expect(machine.shuffleHistory, isEmpty);
      expectInvariants(machine);
    });

    test('does not persist or restore old shuffle history', () {
      final original = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      original.nextAuto(isPlayable: allPlayable);
      original.nextAuto(isPlayable: allPlayable);
      expect(original.shuffleHistory, <int>[0, 1, 2]);
      final restored = QueueStateMachine.restored(
        trackIds: original.trackIds,
        currentIndex: original.currentIndex,
        mode: PlaybackMode.shuffle,
      );
      expect(restored.currentIndex, 2);
      expect(restored.shuffleHistory, <int>[2]);
      expect(
        restored.previousManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 2),
      );
      expectInvariants(restored);
    });
  });

  group('sequential mode (six tracks)', () {
    test('auto plays 0..5 then stops and keeps the current track', () {
      final machine = machineWith(sixTracks);
      for (var index = 0; index < 5; index++) {
        final move = machine.nextAuto(isPlayable: allPlayable);
        expect(
          move,
          expectedMove(
            QueueMoveKind.moved,
            fromIndex: index,
            toIndex: index + 1,
            trackId: sixTracks[index + 1],
          ),
        );
        expect(machine.currentIndex, index + 1);
        expect(machine.currentTrackId, sixTracks[index + 1]);
        expect(machine.trackIds, sixTracks);
        expect(machine.shuffleHistory, isEmpty);
        expectInvariants(machine);
      }
      final stop = machine.nextAuto(isPlayable: allPlayable);
      expect(stop, expectedMove(QueueMoveKind.stopped, fromIndex: 5));
      expect(machine.currentIndex, 5);
      expect(machine.currentTrackId, 't6');
      expect(machine.trackIds, sixTracks);
      expect(machine.canNext(isPlayable: allPlayable), isFalse);
      expect(machine.canPrevious(isPlayable: allPlayable), isTrue);
      expectInvariants(machine);
    });

    test('manual next moves forward and is blocked at the last track', () {
      final machine = machineWith(sixTracks);
      for (var index = 0; index < 5; index++) {
        expect(machine.canNext(isPlayable: allPlayable), isTrue);
        final move = machine.nextManual(isPlayable: allPlayable);
        expect(
          move,
          expectedMove(
            QueueMoveKind.moved,
            fromIndex: index,
            toIndex: index + 1,
            trackId: sixTracks[index + 1],
          ),
        );
        expectInvariants(machine);
      }
      expect(machine.canNext(isPlayable: allPlayable), isFalse);
      expect(
        machine.nextManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 5),
      );
      expect(machine.currentIndex, 5);
      expect(machine.trackIds, sixTracks);
      expectInvariants(machine);
    });

    test(
      'manual previous moves backward and is blocked at the first track',
      () {
        final machine = machineWith(sixTracks, startIndex: 5);
        for (var index = 5; index > 0; index--) {
          expect(machine.canPrevious(isPlayable: allPlayable), isTrue);
          final move = machine.previousManual(isPlayable: allPlayable);
          expect(
            move,
            expectedMove(
              QueueMoveKind.moved,
              fromIndex: index,
              toIndex: index - 1,
              trackId: sixTracks[index - 1],
            ),
          );
          expectInvariants(machine);
        }
        expect(machine.canPrevious(isPlayable: allPlayable), isFalse);
        expect(
          machine.previousManual(isPlayable: allPlayable),
          expectedMove(QueueMoveKind.blocked, fromIndex: 0),
        );
        expect(machine.currentIndex, 0);
        expect(machine.currentTrackId, 't1');
      },
    );

    test('manual moves in the middle follow the queue order', () {
      final machine = machineWith(sixTracks, startIndex: 2);
      expect(machine.canNext(isPlayable: allPlayable), isTrue);
      expect(machine.canPrevious(isPlayable: allPlayable), isTrue);
      expect(
        machine.nextManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 3,
          trackId: 't4',
        ),
      );
      expect(
        machine.nextAuto(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 3,
          toIndex: 4,
          trackId: 't5',
        ),
      );
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 4,
          toIndex: 3,
          trackId: 't4',
        ),
      );
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 3,
          toIndex: 2,
          trackId: 't3',
        ),
      );
      expectInvariants(machine);
    });

    test('single-track queue stops after auto and blocks manual moves', () {
      final machine = machineWith(<String>['only']);
      expect(machine.canNext(isPlayable: allPlayable), isFalse);
      expect(machine.canPrevious(isPlayable: allPlayable), isFalse);
      expect(
        machine.nextAuto(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.stopped, fromIndex: 0),
      );
      expect(
        machine.nextManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 0),
      );
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 0),
      );
      expect(machine.currentIndex, 0);
      expect(machine.currentTrackId, 'only');
      expectInvariants(machine);
    });
  });

  group('repeatAll mode (six tracks)', () {
    test('auto advances and wraps from the last track to the first', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.repeatAll,
        startIndex: 4,
      );
      expect(
        machine.nextAuto(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 4,
          toIndex: 5,
          trackId: 't6',
        ),
      );
      expect(
        machine.nextAuto(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 5,
          toIndex: 0,
          trackId: 't1',
        ),
      );
      expect(
        machine.nextAuto(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 0,
          toIndex: 1,
          trackId: 't2',
        ),
      );
      expect(machine.currentIndex, 1);
      expect(machine.shuffleHistory, isEmpty);
      expectInvariants(machine);
    });

    test('manual next wraps from the last track to the first', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.repeatAll,
        startIndex: 5,
      );
      expect(machine.canNext(isPlayable: allPlayable), isTrue);
      expect(
        machine.nextManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 5,
          toIndex: 0,
          trackId: 't1',
        ),
      );
      expect(machine.currentIndex, 0);
      expectInvariants(machine);
    });

    test('manual previous wraps from the first track to the last', () {
      final machine = machineWith(sixTracks, mode: PlaybackMode.repeatAll);
      expect(machine.canPrevious(isPlayable: allPlayable), isTrue);
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 0,
          toIndex: 5,
          trackId: 't6',
        ),
      );
      expect(machine.currentIndex, 5);
      expectInvariants(machine);
    });

    test('manual moves in the middle follow list-loop order', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.repeatAll,
        startIndex: 2,
      );
      expect(
        machine.nextManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 3,
          trackId: 't4',
        ),
      );
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 3,
          toIndex: 2,
          trackId: 't3',
        ),
      );
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 1,
          trackId: 't2',
        ),
      );
      expectInvariants(machine);
    });

    test('single-track queue auto replays the current track', () {
      final machine = machineWith(<String>[
        'only',
      ], mode: PlaybackMode.repeatAll);
      expect(
        machine.nextAuto(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.replayed,
          fromIndex: 0,
          toIndex: 0,
          trackId: 'only',
        ),
      );
      expect(machine.currentIndex, 0);
      expect(machine.currentTrackId, 'only');
      expect(
        machine.nextManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 0),
      );
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 0),
      );
      expect(machine.canNext(isPlayable: allPlayable), isFalse);
      expect(machine.canPrevious(isPlayable: allPlayable), isFalse);
      expectInvariants(machine);
    });

    test('two-track queue wraps in both directions', () {
      final machine = machineWith(
        <String>['a', 'b'],
        mode: PlaybackMode.repeatAll,
        startIndex: 1,
      );
      expect(
        machine.nextAuto(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 1,
          toIndex: 0,
          trackId: 'a',
        ),
      );
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 0,
          toIndex: 1,
          trackId: 'b',
        ),
      );
      expect(
        machine.nextManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 1,
          toIndex: 0,
          trackId: 'a',
        ),
      );
      expectInvariants(machine);
    });
  });

  group('repeatOne mode (six tracks)', () {
    test('auto replays the current track without changing the index', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.repeatOne,
        startIndex: 2,
      );
      for (var i = 0; i < 3; i++) {
        expect(
          machine.nextAuto(isPlayable: allPlayable),
          expectedMove(
            QueueMoveKind.replayed,
            fromIndex: 2,
            toIndex: 2,
            trackId: 't3',
          ),
        );
        expect(machine.currentIndex, 2);
      }
      expect(
        machine.nextManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 3,
          trackId: 't4',
        ),
      );
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 3,
          toIndex: 2,
          trackId: 't3',
        ),
      );
      expect(
        machine.nextAuto(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.replayed,
          fromIndex: 2,
          toIndex: 2,
          trackId: 't3',
        ),
      );
      expect(machine.shuffleHistory, isEmpty);
      expectInvariants(machine);
    });

    test('manual next follows list-loop and wraps at the end', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.repeatOne,
        startIndex: 5,
      );
      expect(machine.canNext(isPlayable: allPlayable), isTrue);
      expect(
        machine.nextManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 5,
          toIndex: 0,
          trackId: 't1',
        ),
      );
      expect(machine.currentIndex, 0);
      expectInvariants(machine);
    });

    test('manual previous follows list-loop and wraps at the start', () {
      final machine = machineWith(sixTracks, mode: PlaybackMode.repeatOne);
      expect(machine.canPrevious(isPlayable: allPlayable), isTrue);
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 0,
          toIndex: 5,
          trackId: 't6',
        ),
      );
      expect(machine.currentIndex, 5);
      expectInvariants(machine);
    });

    test('manual moves in the middle follow list-loop order', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.repeatOne,
        startIndex: 2,
      );
      expect(
        machine.nextManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 3,
          trackId: 't4',
        ),
      );
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 3,
          toIndex: 2,
          trackId: 't3',
        ),
      );
      expect(
        machine.nextAuto(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.replayed,
          fromIndex: 2,
          toIndex: 2,
          trackId: 't3',
        ),
      );
      expectInvariants(machine);
    });

    test('single-track queue auto replays and manual moves are blocked', () {
      final machine = machineWith(<String>[
        'only',
      ], mode: PlaybackMode.repeatOne);
      expect(
        machine.nextAuto(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.replayed,
          fromIndex: 0,
          toIndex: 0,
          trackId: 'only',
        ),
      );
      expect(
        machine.nextManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 0),
      );
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 0),
      );
      expect(machine.canNext(isPlayable: allPlayable), isFalse);
      expect(machine.canPrevious(isPlayable: allPlayable), isFalse);
      expect(machine.currentIndex, 0);
      expectInvariants(machine);
    });
  });
}
