import 'dart:math';

import 'package:pm_domain/pm_domain.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('sequential unavailable tracks', () {
    bool isPlayable(String id) => !<String>{'t2', 't4', 't6'}.contains(id);

    test('auto and manual next skip unavailable tracks and count them', () {
      final machine = machineWith(sixTracks, startIndex: 0);
      expect(
        machine.nextAuto(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 0,
          toIndex: 2,
          trackId: 't3',
          skipped: 1,
        ),
      );
      expect(machine.currentIndex, 2);
      expect(
        machine.nextAuto(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 4,
          trackId: 't5',
          skipped: 1,
        ),
      );
      expect(machine.currentIndex, 4);
      expect(machine.canNext(isPlayable: isPlayable), isFalse);
      expect(
        machine.nextAuto(isPlayable: isPlayable),
        expectedMove(QueueMoveKind.stopped, fromIndex: 4, skipped: 1),
      );
      expect(machine.currentIndex, 4);
      expect(machine.currentTrackId, 't5');
      expect(
        machine.nextManual(isPlayable: isPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 4, skipped: 1),
      );
      expect(machine.currentIndex, 4);
      expect(
        machine.previousManual(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 4,
          toIndex: 2,
          trackId: 't3',
          skipped: 1,
        ),
      );
      expect(
        machine.previousManual(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 0,
          trackId: 't1',
          skipped: 1,
        ),
      );
      expect(
        machine.previousManual(isPlayable: isPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 0),
      );
      expectInvariants(machine);
    });

    test(
      'auto stops and manual next blocks when only unavailable tracks remain',
      () {
        final auto = machineWith(sixTracks, startIndex: 4);
        expect(
          auto.nextAuto(isPlayable: isPlayable),
          expectedMove(QueueMoveKind.stopped, fromIndex: 4, skipped: 1),
        );
        expect(auto.currentIndex, 4);
        expect(auto.currentTrackId, 't5');

        final manual = machineWith(sixTracks, startIndex: 4);
        expect(manual.canNext(isPlayable: isPlayable), isFalse);
        expect(
          manual.nextManual(isPlayable: isPlayable),
          expectedMove(QueueMoveKind.blocked, fromIndex: 4, skipped: 1),
        );
        expect(manual.currentIndex, 4);

        // The last track is unavailable: there is nothing left to scan after it.
        final tail = machineWith(sixTracks, startIndex: 5);
        expect(
          tail.nextAuto(isPlayable: isPlayable),
          expectedMove(QueueMoveKind.stopped, fromIndex: 5),
        );
        expect(
          tail.nextManual(isPlayable: isPlayable),
          expectedMove(QueueMoveKind.blocked, fromIndex: 5),
        );
        expect(tail.currentIndex, 5);
        expect(tail.currentTrackId, 't6');
        expect(
          tail.previousManual(isPlayable: isPlayable),
          expectedMove(
            QueueMoveKind.moved,
            fromIndex: 5,
            toIndex: 4,
            trackId: 't5',
          ),
        );
        expectInvariants(tail);
      },
    );

    test('previous skips unavailable tracks and blocks at the start', () {
      final machine = machineWith(sixTracks, startIndex: 2);
      expect(machine.canPrevious(isPlayable: isPlayable), isTrue);
      expect(
        machine.previousManual(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 0,
          trackId: 't1',
          skipped: 1,
        ),
      );
      expect(
        machine.previousManual(isPlayable: isPlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 0),
      );

      final atUnavailable = machineWith(sixTracks, startIndex: 3);
      expect(
        atUnavailable.previousManual(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 3,
          toIndex: 2,
          trackId: 't3',
        ),
      );
      expect(
        atUnavailable.nextAuto(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 4,
          trackId: 't5',
          skipped: 1,
        ),
      );
      expectInvariants(atUnavailable);
    });

    test(
      'reports every scanned unavailable track when nothing is playable',
      () {
        final first = machineWith(sixTracks, startIndex: 0);
        expect(
          first.nextAuto(isPlayable: nonePlayable),
          expectedMove(QueueMoveKind.stopped, fromIndex: 0, skipped: 5),
        );
        expect(
          first.nextManual(isPlayable: nonePlayable),
          expectedMove(QueueMoveKind.blocked, fromIndex: 0, skipped: 5),
        );
        expect(
          first.previousManual(isPlayable: nonePlayable),
          expectedMove(QueueMoveKind.blocked, fromIndex: 0),
        );
        expect(first.currentIndex, 0);
        expect(first.currentTrackId, 't1');

        final middle = machineWith(sixTracks, startIndex: 2);
        expect(
          middle.nextAuto(isPlayable: nonePlayable),
          expectedMove(QueueMoveKind.stopped, fromIndex: 2, skipped: 3),
        );
        expect(
          middle.nextManual(isPlayable: nonePlayable),
          expectedMove(QueueMoveKind.blocked, fromIndex: 2, skipped: 3),
        );
        expect(
          middle.previousManual(isPlayable: nonePlayable),
          expectedMove(QueueMoveKind.blocked, fromIndex: 2, skipped: 2),
        );
        expect(middle.currentIndex, 2);
        expect(middle.currentTrackId, 't3');
        expectInvariants(middle);
      },
    );
  });

  group('repeatAll unavailable tracks', () {
    bool isPlayable(String id) => !<String>{'t2', 't4', 't6'}.contains(id);

    test('wraps past unavailable tracks in both directions', () {
      final forward = machineWith(
        sixTracks,
        mode: PlaybackMode.repeatAll,
        startIndex: 4,
      );
      expect(
        forward.nextAuto(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 4,
          toIndex: 0,
          trackId: 't1',
          skipped: 1,
        ),
      );
      expect(
        forward.nextManual(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 0,
          toIndex: 2,
          trackId: 't3',
          skipped: 1,
        ),
      );
      expect(
        forward.previousManual(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 0,
          trackId: 't1',
          skipped: 1,
        ),
      );
      expect(
        forward.previousManual(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 0,
          toIndex: 4,
          trackId: 't5',
          skipped: 1,
        ),
      );
      expectInvariants(forward);

      final backward = machineWith(
        sixTracks,
        mode: PlaybackMode.repeatAll,
        startIndex: 2,
      );
      expect(
        backward.previousManual(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 0,
          trackId: 't1',
          skipped: 1,
        ),
      );
      expect(
        backward.previousManual(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 0,
          toIndex: 4,
          trackId: 't5',
          skipped: 1,
        ),
      );
      expectInvariants(backward);
    });

    test('auto replays the current track when it is the only playable one', () {
      bool onlyT3(String id) => id == 't3';
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.repeatAll,
        startIndex: 2,
      );
      expect(
        machine.nextAuto(isPlayable: onlyT3),
        expectedMove(
          QueueMoveKind.replayed,
          fromIndex: 2,
          toIndex: 2,
          trackId: 't3',
          skipped: 5,
        ),
      );
      expect(machine.currentIndex, 2);
      expect(machine.currentTrackId, 't3');
      expect(machine.canNext(isPlayable: onlyT3), isFalse);
      expect(machine.canPrevious(isPlayable: onlyT3), isFalse);
      expect(
        machine.nextManual(isPlayable: onlyT3),
        expectedMove(QueueMoveKind.blocked, fromIndex: 2, skipped: 5),
      );
      expect(
        machine.previousManual(isPlayable: onlyT3),
        expectedMove(QueueMoveKind.blocked, fromIndex: 2, skipped: 5),
      );
      expectInvariants(machine);
    });

    test('stops auto and blocks manual when nothing is playable', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.repeatAll,
        startIndex: 2,
      );
      expect(
        machine.nextAuto(isPlayable: nonePlayable),
        expectedMove(QueueMoveKind.stopped, fromIndex: 2, skipped: 6),
      );
      expect(machine.currentIndex, 2);
      expect(machine.currentTrackId, 't3');
      expect(
        machine.nextManual(isPlayable: nonePlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 2, skipped: 5),
      );
      expect(
        machine.previousManual(isPlayable: nonePlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 2, skipped: 5),
      );
      expectInvariants(machine);
    });
  });

  group('repeatOne unavailable tracks', () {
    test(
      'auto replays only the current track and blocks manual on nothing else',
      () {
        bool onlyT3(String id) => id == 't3';
        final machine = machineWith(
          sixTracks,
          mode: PlaybackMode.repeatOne,
          startIndex: 2,
        );
        expect(
          machine.nextAuto(isPlayable: onlyT3),
          expectedMove(
            QueueMoveKind.replayed,
            fromIndex: 2,
            toIndex: 2,
            trackId: 't3',
          ),
        );
        expect(machine.currentIndex, 2);
        expect(machine.canNext(isPlayable: onlyT3), isFalse);
        expect(
          machine.nextManual(isPlayable: onlyT3),
          expectedMove(QueueMoveKind.blocked, fromIndex: 2, skipped: 5),
        );
        expect(
          machine.previousManual(isPlayable: onlyT3),
          expectedMove(QueueMoveKind.blocked, fromIndex: 2, skipped: 5),
        );
        expectInvariants(machine);
      },
    );

    test(
      'auto stops when the current track is unavailable while others play',
      () {
        bool withoutT3(String id) => id != 't3';
        final machine = machineWith(
          sixTracks,
          mode: PlaybackMode.repeatOne,
          startIndex: 2,
        );
        expect(
          machine.nextAuto(isPlayable: withoutT3),
          expectedMove(QueueMoveKind.stopped, fromIndex: 2),
        );
        expect(machine.currentIndex, 2);
        expect(machine.currentTrackId, 't3');
        expect(machine.canNext(isPlayable: withoutT3), isTrue);
        expect(
          machine.nextManual(isPlayable: withoutT3),
          expectedMove(
            QueueMoveKind.moved,
            fromIndex: 2,
            toIndex: 3,
            trackId: 't4',
          ),
        );
        expect(
          machine.previousManual(isPlayable: withoutT3),
          expectedMove(
            QueueMoveKind.moved,
            fromIndex: 3,
            toIndex: 1,
            trackId: 't2',
            skipped: 1,
          ),
        );
        expect(
          machine.nextAuto(isPlayable: withoutT3),
          expectedMove(
            QueueMoveKind.replayed,
            fromIndex: 1,
            toIndex: 1,
            trackId: 't2',
          ),
        );
        expectInvariants(machine);
      },
    );

    test('manual switching skips unavailable tracks and counts them', () {
      bool isPlayable(String id) => !<String>{'t2', 't4', 't6'}.contains(id);
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.repeatOne,
        startIndex: 0,
      );
      expect(
        machine.nextManual(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 0,
          toIndex: 2,
          trackId: 't3',
          skipped: 1,
        ),
      );
      expect(
        machine.previousManual(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 0,
          trackId: 't1',
          skipped: 1,
        ),
      );
      expect(
        machine.nextManual(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 0,
          toIndex: 2,
          trackId: 't3',
          skipped: 1,
        ),
      );
      expect(
        machine.nextAuto(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.replayed,
          fromIndex: 2,
          toIndex: 2,
          trackId: 't3',
        ),
      );
      expectInvariants(machine);
    });
  });

  group('shuffle unavailable tracks', () {
    test('next skips unavailable unvisited tracks and reports them', () {
      bool isPlayable(String id) => !<String>{'t2', 't4'}.contains(id);
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      expect(
        machine.nextAuto(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 0,
          toIndex: 2,
          trackId: 't3',
          skipped: 2,
        ),
      );
      expect(machine.shuffleHistory, <int>[0, 2]);
      expect(
        machine.nextManual(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 2,
          toIndex: 4,
          trackId: 't5',
          skipped: 2,
        ),
      );
      expect(machine.shuffleHistory, <int>[0, 2, 4]);
      expect(
        machine.nextAuto(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 4,
          toIndex: 5,
          trackId: 't6',
          skipped: 2,
        ),
      );
      expect(machine.shuffleHistory, <int>[0, 2, 4, 5]);

      // Only unavailable tracks (1 and 3) are unvisited: a fresh round starts,
      // excluding the current track 5, and still reports the two unavailable
      // positions. The first candidate is 0.
      expect(
        machine.nextAuto(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 5,
          toIndex: 0,
          trackId: 't1',
          skipped: 2,
        ),
      );
      expect(machine.shuffleHistory, <int>[5, 0]);
      expect(machine.currentIndex, 0);
      expect(
        machine.nextManual(isPlayable: isPlayable),
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 0,
          toIndex: 2,
          trackId: 't3',
          skipped: 2,
        ),
      );
      expect(machine.shuffleHistory, <int>[5, 0, 2]);
      expectInvariants(machine);
    });

    test('never picks an unavailable track across many seeds and rounds', () {
      bool isPlayable(String id) => !<String>{'t2', 't4', 't6'}.contains(id);
      for (final seed in <int>[1, 2, 7, 42, 99, 2026]) {
        final machine = machineWith(
          sixTracks,
          mode: PlaybackMode.shuffle,
          random: Random(seed),
        );
        for (var step = 0; step < 100; step++) {
          final before = machine.currentIndex;
          final move = machine.nextAuto(isPlayable: isPlayable);
          expect(move.kind, QueueMoveKind.moved);
          expect(move.fromIndex, before);
          expect(move.toIndex, isNot(before));
          expect(move.trackId, isNot(isIn(<String>['t2', 't4', 't6'])));
          expect(move.skipped, 3);
          expect(machine.currentIndex, move.toIndex);
          expect(machine.shuffleHistory.last, move.toIndex);
          expectInvariants(machine);
        }
        expect(
          machine.shuffleHistory.every(
            (index) => <int>[0, 2, 4].contains(index),
          ),
          isTrue,
        );
      }
    });

    test('auto replays when only the current track is playable', () {
      bool onlyT3(String id) => id == 't3';
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
        startIndex: 2,
      );
      expect(
        machine.nextAuto(isPlayable: onlyT3),
        expectedMove(
          QueueMoveKind.replayed,
          fromIndex: 2,
          toIndex: 2,
          trackId: 't3',
          skipped: 5,
        ),
      );
      expect(machine.currentIndex, 2);
      expect(machine.shuffleHistory, <int>[2]);
      expect(machine.canNext(isPlayable: onlyT3), isFalse);
      expect(
        machine.nextManual(isPlayable: onlyT3),
        expectedMove(QueueMoveKind.blocked, fromIndex: 2, skipped: 5),
      );
      expect(machine.shuffleHistory, <int>[2]);
      expect(
        machine.previousManual(isPlayable: onlyT3),
        expectedMove(QueueMoveKind.blocked, fromIndex: 2),
      );
      expectInvariants(machine);
    });

    test('stops auto and blocks manual when nothing is playable', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
        startIndex: 2,
      );
      expect(
        machine.nextAuto(isPlayable: nonePlayable),
        expectedMove(QueueMoveKind.stopped, fromIndex: 2, skipped: 6),
      );
      expect(machine.currentIndex, 2);
      expect(machine.shuffleHistory, <int>[2]);
      expect(
        machine.nextManual(isPlayable: nonePlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 2, skipped: 5),
      );
      expect(
        machine.previousManual(isPlayable: nonePlayable),
        expectedMove(QueueMoveKind.blocked, fromIndex: 2),
      );
      expectInvariants(machine);
    });

    test(
      'previous skips unavailable history entries and keeps state when blocked',
      () {
        final machine = machineWith(
          sixTracks,
          mode: PlaybackMode.shuffle,
          random: FixedRandom(),
        );
        machine.nextAuto(isPlayable: allPlayable);
        machine.nextAuto(isPlayable: allPlayable);
        expect(machine.shuffleHistory, <int>[0, 1, 2]);

        // History is [t1, t2, t3]; t2 is unavailable but t1 is playable.
        bool skipT2(String id) => id != 't2';
        expect(
          machine.previousManual(isPlayable: skipT2),
          expectedMove(
            QueueMoveKind.moved,
            fromIndex: 2,
            toIndex: 0,
            trackId: 't1',
            skipped: 1,
          ),
        );
        expect(machine.shuffleHistory, <int>[0]);
        expect(machine.currentIndex, 0);
        expectInvariants(machine);
      },
    );

    test(
      'previous with no playable history entry is blocked without mutation',
      () {
        final machine = machineWith(
          sixTracks,
          mode: PlaybackMode.shuffle,
          random: FixedRandom(),
        );
        machine.nextAuto(isPlayable: allPlayable);
        machine.nextAuto(isPlayable: allPlayable);
        expect(machine.shuffleHistory, <int>[0, 1, 2]);

        // Only the current track (t3) is playable; earlier history entries are not.
        bool onlyT3(String id) => id == 't3';
        expect(machine.canPrevious(isPlayable: onlyT3), isFalse);
        expect(
          machine.previousManual(isPlayable: onlyT3),
          expectedMove(QueueMoveKind.blocked, fromIndex: 2, skipped: 2),
        );
        expect(machine.shuffleHistory, <int>[0, 1, 2]);
        expect(machine.currentIndex, 2);
        expect(machine.currentTrackId, 't3');

        // With everything playable again the untouched history still works.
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
        expectInvariants(machine);
      },
    );

    test('current unavailability does not hide other playable candidates', () {
      bool withoutT2(String id) => id != 't2';
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
        startIndex: 1,
      );
      final move = machine.nextAuto(isPlayable: withoutT2);
      expect(
        move,
        expectedMove(
          QueueMoveKind.moved,
          fromIndex: 1,
          toIndex: 0,
          trackId: 't1',
        ),
      );
      expect(machine.shuffleHistory, <int>[1, 0]);
      expectInvariants(machine);
    });
  });

  group('canNext/canPrevious agree with manual moves', () {
    void expectConsistent(
      QueueStateMachine machine,
      bool Function(String trackId) isPlayable,
    ) {
      final beforeIds = machine.trackIds.toList();
      final beforeIndex = machine.currentIndex;
      final beforeHistory = machine.shuffleHistory.toList();
      final canNext = machine.canNext(isPlayable: isPlayable);
      expect(machine.trackIds, beforeIds);
      expect(machine.currentIndex, beforeIndex);
      expect(machine.shuffleHistory, beforeHistory);
      final next = machine.nextManual(isPlayable: isPlayable);
      expect(canNext, next.kind == QueueMoveKind.moved);
      if (!canNext) {
        expect(machine.trackIds, beforeIds);
        expect(machine.currentIndex, beforeIndex);
        expect(machine.shuffleHistory, beforeHistory);
      }
      expectInvariants(machine);

      final beforeIds2 = machine.trackIds.toList();
      final beforeIndex2 = machine.currentIndex;
      final beforeHistory2 = machine.shuffleHistory.toList();
      final canPrevious = machine.canPrevious(isPlayable: isPlayable);
      expect(machine.trackIds, beforeIds2);
      expect(machine.currentIndex, beforeIndex2);
      expect(machine.shuffleHistory, beforeHistory2);
      final previous = machine.previousManual(isPlayable: isPlayable);
      expect(canPrevious, previous.kind == QueueMoveKind.moved);
      if (!canPrevious) {
        expect(machine.trackIds, beforeIds2);
        expect(machine.currentIndex, beforeIndex2);
        expect(machine.shuffleHistory, beforeHistory2);
      }
      expectInvariants(machine);
    }

    test('empty queue always reports false', () {
      expectConsistent(QueueStateMachine(), allPlayable);
      for (final mode in PlaybackMode.values) {
        expectConsistent(QueueStateMachine(mode: mode), allPlayable);
      }
    });

    test('matches across every mode, index and playability pattern', () {
      final playability = <bool Function(String)>[
        allPlayable,
        nonePlayable,
        (String id) => id == 't3',
        (String id) => !<String>{'t2', 't4', 't6'}.contains(id),
        (String id) => !<String>{'t1'}.contains(id),
        (String id) => !<String>{'t6'}.contains(id),
      ];
      for (final mode in PlaybackMode.values) {
        for (var index = 0; index < sixTracks.length; index++) {
          for (final isPlayable in playability) {
            expectConsistent(
              machineWith(
                sixTracks,
                startIndex: index,
                mode: mode,
                random: FixedRandom(),
              ),
              isPlayable,
            );
          }
        }
      }
    });

    test('matches after several shuffle moves have built history', () {
      final machine = machineWith(
        sixTracks,
        mode: PlaybackMode.shuffle,
        random: FixedRandom(),
      );
      machine.nextAuto(isPlayable: allPlayable);
      machine.nextAuto(isPlayable: allPlayable);
      expect(machine.shuffleHistory, <int>[0, 1, 2]);
      expectConsistent(machine, (String id) => !<String>{'t2'}.contains(id));
      expectConsistent(machine, (String id) => id == 't3');
      expectConsistent(machine, allPlayable);
    });

    test('matches on single-track and duplicate-id queues', () {
      for (final mode in PlaybackMode.values) {
        expectConsistent(
          machineWith(<String>['only'], mode: mode),
          allPlayable,
        );
        expectConsistent(
          machineWith(<String>['only'], mode: mode),
          nonePlayable,
        );
        expectConsistent(
          machineWith(
            <String>['a', 'a', 'b'],
            mode: mode,
            random: FixedRandom(),
          ),
          allPlayable,
        );
        expectConsistent(
          machineWith(
            <String>['a', 'a', 'b'],
            mode: mode,
            random: FixedRandom(),
          ),
          (String id) => id == 'b',
        );
      }
    });
  });
}
