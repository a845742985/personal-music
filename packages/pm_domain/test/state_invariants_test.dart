import 'dart:math';

import 'package:pm_domain/pm_domain.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('state invariants under random operations', () {
    for (final mode in PlaybackMode.values) {
      test('mode ${mode.wireName} stays consistent for random operations', () {
        for (final seed in <int>[1, 7, 42, 20261225]) {
          final random = Random(seed);
          final machine = machineWith(
            List<String>.of(sixTracks),
            startIndex: 0,
            mode: mode,
            random: Random(seed + 1000),
          );
          for (var step = 0; step < 400; step++) {
            final blocked = <String>{};
            if (random.nextInt(3) == 0) blocked.add('t3');
            if (random.nextInt(3) == 0) blocked.add('t5');
            bool isPlayable(String id) => !blocked.contains(id);
            final operation = random.nextInt(12);
            switch (operation) {
              case 0:
              case 1:
                final beforeIds = machine.trackIds.toList();
                final beforeIndex = machine.currentIndex;
                final beforeHistory = machine.shuffleHistory.toList();
                final auto = machine.nextAuto(isPlayable: isPlayable);
                expect(machine.trackIds, beforeIds);
                if (auto.kind != QueueMoveKind.moved) {
                  expect(machine.currentIndex, beforeIndex);
                  expect(machine.shuffleHistory, beforeHistory);
                }
                break;
              case 2:
              case 3:
                final beforeIds = machine.trackIds.toList();
                final beforeIndex = machine.currentIndex;
                final beforeHistory = machine.shuffleHistory.toList();
                final can = machine.canNext(isPlayable: isPlayable);
                expect(machine.trackIds, beforeIds);
                expect(machine.currentIndex, beforeIndex);
                expect(machine.shuffleHistory, beforeHistory);
                final move = machine.nextManual(isPlayable: isPlayable);
                expect(machine.trackIds, beforeIds);
                expect(can, move.kind == QueueMoveKind.moved);
                if (!can) {
                  expect(machine.currentIndex, beforeIndex);
                  expect(machine.shuffleHistory, beforeHistory);
                }
                break;
              case 4:
                final beforeIds = machine.trackIds.toList();
                final beforeIndex = machine.currentIndex;
                final beforeHistory = machine.shuffleHistory.toList();
                final can = machine.canPrevious(isPlayable: isPlayable);
                expect(machine.trackIds, beforeIds);
                expect(machine.currentIndex, beforeIndex);
                expect(machine.shuffleHistory, beforeHistory);
                final move = machine.previousManual(isPlayable: isPlayable);
                expect(machine.trackIds, beforeIds);
                expect(can, move.kind == QueueMoveKind.moved);
                if (!can) {
                  expect(machine.currentIndex, beforeIndex);
                  expect(machine.shuffleHistory, beforeHistory);
                }
                break;
              case 5:
                machine.setMode(PlaybackMode.values[random.nextInt(4)]);
                break;
              case 6:
                final length = machine.trackIds.length;
                if (length > 0) {
                  final beforeIds = machine.trackIds.toList();
                  final beforeIndex = machine.currentIndex;
                  final index = random.nextInt(length);
                  final result = machine.removeAt(index);
                  expect(result.applied, isTrue);
                  expect(machine.trackIds.length, beforeIds.length - 1);
                  if (machine.isEmpty) {
                    expect(result.becameEmpty, isTrue);
                    expect(result.currentChanged, isTrue);
                    expect(result.positionReset, isTrue);
                    expect(machine.currentIndex, -1);
                  } else if (index == beforeIndex) {
                    expect(result.currentChanged, isTrue);
                    expect(result.positionReset, isTrue);
                    expect(result.becameEmpty, isFalse);
                  } else {
                    expect(result.currentChanged, isFalse);
                    expect(result.positionReset, isFalse);
                    expect(result.becameEmpty, isFalse);
                  }
                }
                break;
              case 7:
                final length = machine.trackIds.length;
                if (length > 0) {
                  final beforeIds = machine.trackIds.toList();
                  final beforeCurrent = machine.currentTrackId;
                  final from = random.nextInt(length);
                  final to = random.nextInt(length);
                  final result = machine.move(from, to);
                  expect(result.applied, isTrue);
                  expect(result.currentChanged, isFalse);
                  expect(result.positionReset, isFalse);
                  expect(result.becameEmpty, isFalse);
                  expect(machine.currentTrackId, beforeCurrent);
                  expect(machine.trackIds.length, beforeIds.length);
                  expect(machine.trackIds.toSet(), beforeIds.toSet());
                  if (machine.mode == PlaybackMode.shuffle) {
                    expect(machine.shuffleHistory, <int>[machine.currentIndex]);
                  }
                }
                break;
              case 8:
                final beforeIds = machine.trackIds.toList();
                final beforeIndex = machine.currentIndex;
                final beforeCurrent = machine.currentTrackId;
                final result = machine.clearKeepingCurrent();
                if (beforeIds.length > 1) {
                  expect(result.applied, isTrue);
                  expect(machine.trackIds, <String>[beforeCurrent!]);
                  expect(machine.currentIndex, 0);
                  expect(result.currentChanged, isFalse);
                  expect(result.positionReset, isFalse);
                  expect(result.becameEmpty, isFalse);
                } else {
                  expect(result.applied, isFalse);
                  expect(machine.trackIds, beforeIds);
                  expect(machine.currentIndex, beforeIndex);
                }
                break;
              case 9:
                final length = machine.trackIds.length;
                if (length > 0) {
                  machine.playAt(random.nextInt(length));
                }
                break;
              case 10:
                final next = List<String>.generate(
                  random.nextInt(5),
                  (index) => 'r${random.nextInt(4)}',
                );
                machine.startQueue(
                  next,
                  startIndex: next.isEmpty ? -1 : random.nextInt(next.length),
                );
                break;
              default:
                final beforeLen = machine.trackIds.length;
                final beforeIds = machine.trackIds.toList();
                final beforeIndex = machine.currentIndex;
                final beforeHistory = machine.shuffleHistory.toList();
                final index = random.nextInt(beforeLen + 3) - 1;
                final result = machine.removeAt(index);
                expect(result.applied, index >= 0 && index < beforeLen);
                if (!result.applied) {
                  expect(machine.trackIds, beforeIds);
                  expect(machine.currentIndex, beforeIndex);
                  expect(machine.shuffleHistory, beforeHistory);
                }
                break;
            }
            expectInvariants(machine);
            if (machine.mode == PlaybackMode.shuffle && !machine.isEmpty) {
              expect(machine.shuffleHistory.last, machine.currentIndex);
            }
          }
        }
      });
    }
  });
}
