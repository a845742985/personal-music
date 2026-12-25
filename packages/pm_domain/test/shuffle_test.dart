import 'dart:math';

import 'package:pm_domain/pm_domain.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('shuffle basics', () {
    test('starts at the current index with history [currentIndex]', () {
      final machine = machineWith(
        sixTracks,
        startIndex: 4,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      expect(machine.shuffleHistory, <int>[4]);
      expect(machine.currentIndex, 4);
      expect(machine.currentTrackId, 't5');
      expect(machine.canPrevious(isPlayable: allPlayable), isFalse);
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 4),
      );
      expect(machine.shuffleHistory, <int>[4]);
      expectInvariants(machine);
    });

    test('manual next walks unvisited entries then starts a new round', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      expect(machine.shuffleHistory, <int>[0]);
      for (var expected = 1; expected < 6; expected++) {
        final beforeHistory = machine.shuffleHistory.toList();
        final move = machine.nextManual(isPlayable: allPlayable);
        expect(
          move,
          expectedMove(
            QueueMoveKind.moved,
            fromIndex: expected - 1,
            toIndex: expected,
            trackId: sixTracks[expected],
          ),
        );
        expect(beforeHistory, isNot(contains(expected)));
        expect(machine.shuffleHistory, <int>[...beforeHistory, expected]);
        expect(machine.currentIndex, expected);
        expect(machine.trackIds, sixTracks);
        expectInvariants(machine);
      }
      expect(machine.shuffleHistory, <int>[0, 1, 2, 3, 4, 5]);

      // Round exhausted: candidates exclude the current index (5), so the
      // first candidate is 0 and history becomes [5, 0].
      final rollover = machine.nextManual(isPlayable: allPlayable);
      expect(
        rollover,
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 5,
          toIndex: 0,
          trackId: 't1',
        ),
      );
      expect(machine.shuffleHistory, <int>[5, 0]);
      expect(machine.currentIndex, 0);
      expectInvariants(machine);
    });

    test('auto next follows the same unvisited walk and new-round rule', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      for (var expected = 1; expected < 6; expected++) {
        final move = machine.nextAuto(isPlayable: allPlayable);
        expect(
          move,
          expectedMove(
            QueueMoveKind.moved,
            fromIndex: expected - 1,
            toIndex: expected,
            trackId: sixTracks[expected],
          ),
        );
      }
      expect(machine.shuffleHistory, <int>[0, 1, 2, 3, 4, 5]);
      final rollover = machine.nextAuto(isPlayable: allPlayable);
      expect(
        rollover,
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 5,
          toIndex: 0,
          trackId: 't1',
        ),
      );
      expect(machine.shuffleHistory, <int>[5, 0]);
      expect(machine.currentIndex, 0);
      expectInvariants(machine);
    });

    test('fresh-round first pick never equals the just-finished track', () {
      final rng = FixedRandom();
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: rng,
      );
      for (var round = 0; round < 8; round++) {
        while (machine.shuffleHistory.length < sixTracks.length) {
          final beforeHistory = machine.shuffleHistory.toList();
          final move = machine.nextAuto(isPlayable: allPlayable);
          expect(move.kind, QueueMoveKind.moved);
          expect(beforeHistory, isNot(contains(move.toIndex)));
          expect(machine.shuffleHistory, <int>[
            ...beforeHistory,
            move.toIndex!,
          ]);
        }
        expect(machine.shuffleHistory.toSet(), <int>{0, 1, 2, 3, 4, 5});
        final finished = machine.currentIndex;
        final rollover = machine.nextAuto(isPlayable: allPlayable);
        expect(rollover.kind, QueueMoveKind.moved);
        expect(rollover.fromIndex, finished);
        expect(rollover.toIndex, isNot(finished));
        expect(rollover.trackId, sixTracks[rollover.toIndex!]);
        expect(machine.shuffleHistory, <int>[finished, rollover.toIndex!]);
        expect(machine.currentIndex, rollover.toIndex);
        expect(machine.trackIds, sixTracks);
        expectInvariants(machine);
      }
    });

    test('manual previous walks only shuffle history', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      machine.nextAuto(isPlayable: allPlayable);
      machine.nextAuto(isPlayable: allPlayable);
      expect(machine.shuffleHistory, <int>[0, 1, 2]);

      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 1,
          trackId: 't2',
        ),
      );
      expect(machine.shuffleHistory, <int>[0, 1]);
      expect(machine.currentIndex, 1);

      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 1,
          toIndex: 0,
          trackId: 't1',
        ),
      );
      expect(machine.shuffleHistory, <int>[0]);
      expect(machine.currentIndex, 0);

      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 0),
      );
      expect(machine.shuffleHistory, <int>[0]);
      expect(machine.currentIndex, 0);
      expectInvariants(machine);

      // Going forward again picks from the unvisited set, which now includes
      // the tracks that were dropped when history was rewound.
      expect(
        machine.nextManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 0,
          toIndex: 1,
          trackId: 't2',
        ),
      );
      expect(machine.shuffleHistory, <int>[0, 1]);
      expect(
        machine.nextManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 1,
          toIndex: 2,
          trackId: 't3',
        ),
      );
      expect(machine.shuffleHistory, <int>[0, 1, 2]);
      expectInvariants(machine);
    });

    test('manual previous after a round rollover crosses the round boundary', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      while (machine.shuffleHistory.length < sixTracks.length) {
        machine.nextAuto(isPlayable: allPlayable);
      }
      final finished = machine.currentIndex;
      final rollover = machine.nextAuto(isPlayable: allPlayable);
      expect(machine.shuffleHistory, <int>[finished, rollover.toIndex!]);

      // The first slot of the new round is the just-finished track, so previous
      // returns to it (but does not wrap into the previous round).
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: rollover.toIndex!,
          toIndex: finished,
          trackId: sixTracks[finished],
        ),
      );
      expect(machine.shuffleHistory, <int>[finished]);
      expect(machine.currentIndex, finished);
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: finished),
      );
    });

    test('playAt resets the arrangement so the selected track is first', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      machine.nextAuto(isPlayable: allPlayable);
      machine.nextAuto(isPlayable: allPlayable);
      expect(machine.shuffleHistory, <int>[0, 1, 2]);
      machine.playAt(4);
      expect(machine.shuffleHistory, <int>[4]);
      expect(machine.currentTrackId, 't5');
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 4),
      );
      expect(
        machine.nextManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 4,
          toIndex: 0,
          trackId: 't1',
        ),
      );
      expect(machine.shuffleHistory, <int>[4, 0]);
      expectInvariants(machine);
    });

    test('startQueue while shuffling restarts the arrangement', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      machine.nextAuto(isPlayable: allPlayable);
      expect(machine.shuffleHistory, <int>[0, 1]);
      machine.startQueue(<String>['x', 'y', 'z', 'w'], startIndex: 2);
      expect(machine.shuffleHistory, <int>[2]);
      expect(machine.currentTrackId, 'z');
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 2),
      );
      expect(
        machine.nextAuto(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 0,
          trackId: 'x',
        ),
      );
      expect(machine.shuffleHistory, <int>[2, 0]);

      machine.startQueue(<String>[], startIndex: -1);
      expect(machine.isEmpty, isTrue);
      expect(machine.shuffleHistory, isEmpty);

      machine.startQueue(<String>['p', 'q'], startIndex: 1);
      expect(machine.shuffleHistory, <int>[1]);
      expectInvariants(machine);
    });

    test('single-track shuffle auto replays and manual moves are blocked', () {
      final machine = machineWith(<String>['only'], mode: PlaybackMode.shuffle);
      expect(machine.shuffleHistory, <int>[0]);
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
      expect(machine.shuffleHistory, <int>[0]);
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

    test('duplicate ids are tracked by queue index in shuffle', () {
      final machine = machineWith(
        <String>['a', 'a', 'a'],
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      expect(
        machine.nextAuto(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 0,
          toIndex: 1,
          trackId: 'a',
        ),
      );
      expect(
        machine.nextAuto(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 1,
          toIndex: 2,
          trackId: 'a',
        ),
      );
      expect(machine.shuffleHistory, <int>[0, 1, 2]);
      final rollover = machine.nextAuto(isPlayable: allPlayable);
      expect(
        rollover,
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 0,
          trackId: 'a',
        ),
      );
      expect(machine.shuffleHistory, <int>[2, 0]);
      expect(machine.trackIds, <String>['a', 'a', 'a']);
      expectInvariants(machine);
    });
  });

  group('shuffle and playback modes', () {
    test(
      'entering shuffle from every other mode starts at the current index',
      () {
        for (final mode in <PlaybackMode>[
          PlaybackMode.sequential,
          PlaybackMode.repeatAll,
          PlaybackMode.repeatOne,
        ]) {
          final machine = machineWith(
            sixTracks,
            startIndex: 3,
            mode: mode,
            random: FixedRandom(),
          );
          expect(machine.shuffleHistory, isEmpty);
          machine.setMode(PlaybackMode.shuffle);
          expect(machine.shuffleHistory, <int>[3]);
          expect(machine.currentIndex, 3);
          expect(
            machine.previousManual(isPlayable: allPlayable),
            expectedMove(QueueMoveKind.blocked, fromIndex: 3),
          );
          final move = machine.nextAuto(isPlayable: allPlayable);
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
        }
      },
    );

    test('leaving shuffle applies each mode at the current index', () {
      final sequential = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      sequential.nextAuto(isPlayable: allPlayable);
      sequential.nextAuto(isPlayable: allPlayable);
      expect(sequential.currentIndex, 2);
      sequential.setMode(PlaybackMode.sequential);
      expect(sequential.shuffleHistory, isEmpty);
      expect(
        sequential.nextAuto(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 3,
          trackId: 't4',
        ),
      );

      final repeatAll = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      repeatAll.nextAuto(isPlayable: allPlayable);
      repeatAll.nextAuto(isPlayable: allPlayable);
      repeatAll.setMode(PlaybackMode.repeatAll);
      expect(repeatAll.shuffleHistory, isEmpty);
      expect(
        repeatAll.previousManual(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 1,
          trackId: 't2',
        ),
      );

      final repeatOne = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      repeatOne.nextAuto(isPlayable: allPlayable);
      repeatOne.nextAuto(isPlayable: allPlayable);
      repeatOne.setMode(PlaybackMode.repeatOne);
      expect(repeatOne.shuffleHistory, isEmpty);
      expect(
        repeatOne.nextAuto(isPlayable: allPlayable),
        expectedMove(
          QueueMoveKind.replayed,
          fromIndex: 2,
          toIndex: 2,
          trackId: 't3',
        ),
      );
    });

    test('re-entering shuffle restarts at the current index', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      machine.nextAuto(isPlayable: allPlayable);
      machine.nextAuto(isPlayable: allPlayable);
      expect(machine.shuffleHistory, <int>[0, 1, 2]);
      machine.setMode(PlaybackMode.sequential);
      expect(machine.shuffleHistory, isEmpty);
      machine.setMode(PlaybackMode.shuffle);
      expect(machine.shuffleHistory, <int>[2]);
      expect(machine.currentIndex, 2);
      expect(
        machine.previousManual(isPlayable: allPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 2),
      );
      expectInvariants(machine);
    });
  });

  group('shuffle randomness', () {
    test(
      'seeded shuffle never repeats in a round or immediately across rounds',
      () {
        final machine = machineWith(
          sixTracks,
          mode: PlaybackMode.shuffle,
          random: Random(20261225),
        );
        for (var round = 0; round < 50; round++) {
          while (machine.shuffleHistory.length < sixTracks.length) {
            final beforeHistory = machine.shuffleHistory.toList();
            final before = machine.currentIndex;
            final move = machine.nextAuto(isPlayable: allPlayable);
            expect(move.kind, QueueMoveKind.moved);
            expect(move.fromIndex, before);
            expect(move.toIndex, isNot(before));
            expect(move.trackId, sixTracks[move.toIndex!]);
            expect(move.skipped, 0);
            expect(beforeHistory, isNot(contains(move.toIndex)));
            expect(machine.shuffleHistory, <int>[
              ...beforeHistory,
              move.toIndex!,
            ]);
            expect(machine.currentIndex, move.toIndex);
            expectInvariants(machine);
          }
          expect(machine.shuffleHistory.toSet(), <int>{0, 1, 2, 3, 4, 5});
          final finished = machine.currentIndex;
          final rollover = machine.nextAuto(isPlayable: allPlayable);
          expect(rollover.kind, QueueMoveKind.moved);
          expect(rollover.fromIndex, finished);
          expect(rollover.toIndex, isNot(finished));
          expect(rollover.trackId, sixTracks[rollover.toIndex!]);
          expect(machine.shuffleHistory, <int>[finished, rollover.toIndex!]);
          expect(machine.currentIndex, rollover.toIndex);
          expect(machine.trackIds, sixTracks);
          expectInvariants(machine);
        }
      },
    );

    test(
      'same seed reproduces the sequence and canNext/canPrevious consume no random',
      () {
        final control = machineWith(
          sixTracks,
          mode: PlaybackMode.shuffle,
          random: Random(20261225),
        );
        final probed = machineWith(
          sixTracks,
          mode: PlaybackMode.shuffle,
          random: Random(20261225),
        );
        for (var step = 0; step < 60; step++) {
          final controlMove = control.nextManual(isPlayable: allPlayable);
          probed.canNext(isPlayable: allPlayable);
          probed.canPrevious(isPlayable: allPlayable);
          final probedMove = probed.nextManual(isPlayable: allPlayable);
          expect(probedMove, controlMove);
          expect(probed.shuffleHistory, control.shuffleHistory);
          expect(probed.currentIndex, control.currentIndex);
          expectInvariants(probed);
        }
      },
    );

    test('shuffle selection varies with the random source', () {
      final first = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(<int>[0]),
      );
      final second = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(<int>[1]),
      );
      final firstMove = first.nextAuto(isPlayable: allPlayable);
      final secondMove = second.nextAuto(isPlayable: allPlayable);
      expect(firstMove.trackId, 't2');
      expect(secondMove.trackId, 't3');
      expect(first.shuffleHistory, <int>[0, 1]);
      expect(second.shuffleHistory, <int>[0, 2]);
    });
  });
}
