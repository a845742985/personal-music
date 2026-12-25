import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:personal_music_pc/favorites/favorites_controller.dart';

void main() {
  test(
    'load populates favorites and reports load failure without throwing',
    () async {
      final controller = FavoritesController(
        loadFavoriteIds: () async => <String>['a', 'b'],
        writeFavorite: (_, _) async {},
      );
      await controller.load();
      expect(controller.loaded, isTrue);
      expect(controller.loadFailed, isFalse);
      expect(controller.isFavorite('a'), isTrue);
      expect(controller.isFavorite('b'), isTrue);
      expect(controller.isFavorite('c'), isFalse);
      controller.dispose();

      final failing = FavoritesController(
        loadFavoriteIds: () async => throw StateError('db down'),
        writeFavorite: (_, _) async {},
      );
      await failing.load();
      expect(failing.loaded, isTrue);
      expect(failing.loadFailed, isTrue);
      expect(failing.isFavorite('a'), isFalse);
      failing.dispose();
    },
  );

  test('toggle updates optimistically, serializes writes and returns null on success', () async {
    final writes = <(String, bool)>[];
    final gate = Completer<void>();
    final controller = FavoritesController(
      loadFavoriteIds: () async => <String>[],
      writeFavorite: (id, favorite) {
        writes.add((id, favorite));
        return gate.future;
      },
    );
    await controller.load();
    final future = controller.toggle('a');
    expect(controller.isFavorite('a'), isTrue, reason: 'optimistic local sync');
    await Future<void>.delayed(Duration.zero);
    expect(writes, <(String, bool)>[('a', true)]);
    gate.complete();
    expect(await future, isNull);
    expect(controller.isFavorite('a'), isTrue);
    controller.dispose();
  });

  test(
    'failed favorite and unfavorite roll back to persisted state with messages',
    () async {
      var fail = true;
      final controller = FavoritesController(
        loadFavoriteIds: () async => <String>['a'],
        writeFavorite: (_, _) async {
          if (fail) throw StateError('forced');
        },
      );
      await controller.load();
      expect(await controller.toggle('a'), '取消收藏失败，请重试。');
      expect(
        controller.isFavorite('a'),
        isTrue,
        reason: 'unfavorite rolled back',
      );
      fail = false;
      expect(await controller.toggle('a'), isNull);
      expect(controller.isFavorite('a'), isFalse);
      fail = true;
      expect(await controller.toggle('a'), '收藏失败，请重试。');
      expect(
        controller.isFavorite('a'),
        isFalse,
        reason: 'favorite rolled back',
      );
      controller.dispose();
    },
  );

  test('two queued writes: older failure is superseded; latest failure restores last persisted state', () async {
    final gates = <Completer<void>>[];
    final writes = <(String, bool)>[];
    final controller = FavoritesController(
      loadFavoriteIds: () async => <String>[],
      writeFavorite: (id, favorite) {
        writes.add((id, favorite));
        final gate = Completer<void>();
        gates.add(gate);
        return gate.future;
      },
    );
    await controller.load();
    final first = controller.toggle('a'); // desired true, starts first
    final second = controller.toggle('a'); // desired false, queued
    expect(controller.isFavorite('a'), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(writes.length, 1);
    // Fail the older write; the newer optimistic state must remain.
    gates[0].completeError(StateError('forced 1'));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(await first, isNull, reason: 'superseded error is not surfaced');
    expect(controller.isFavorite('a'), isFalse);
    expect(writes.length, 2);
    expect(writes[1], ('a', false));
    // Fail the latest write too: revert to the last persisted value (absent).
    gates[1].completeError(StateError('forced 2'));
    expect(await second, '取消收藏失败，请重试。');
    expect(
      controller.isFavorite('a'),
      isFalse,
      reason: 'last persisted (not favorite)',
    );
    controller.dispose();
  });
}
