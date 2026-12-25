import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 's1_02_fixture.dart' show pumpUntil;
import 's1_05_support.dart' show pumpS105App;
import 's1_03_support.dart';

String textByKey(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data ?? '';

Future<void> startTrackFromAllSongs(
  WidgetTester tester,
  S103Library library,
  FakeAudioBackend backend,
  String title,
) async {
  final track = library.byTitle(title);
  await tester.tap(find.byKey(ValueKey<String>('track-row-${track.id}')));
  await pumpUntil(
    tester,
    () =>
        backend.state == 'playing' &&
        textByKey(tester, const Key('player-title')) == title,
    reason: 'track $title starts playing',
  );
}

Future<void> openNowPlaying(WidgetTester tester, String title) async {
  await tester.tap(find.byKey(const Key('player-open-now-playing')));
  await pumpUntil(
    tester,
    () =>
        find.byKey(const Key('now-playing-page')).evaluate().isNotEmpty &&
        find.byKey(const Key('now-playing-title')).evaluate().isNotEmpty &&
        textByKey(tester, const Key('now-playing-title')) == title,
    reason: 'Now Playing opens for $title',
  );
  await pumpUntil(
    tester,
    () => find.byKey(const Key('player-mode')).evaluate().isEmpty,
    reason: 'Now Playing route transition finishes (PlayerBar offstage)',
  );
}

Future<void> waitFavoriteIds(
  WidgetTester tester,
  S103Library library,
  Set<String> expected,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  while (DateTime.now().isBefore(deadline)) {
    final ids = (await library.store.listFavoriteTrackIds()).toSet();
    if (ids.length == expected.length && ids.containsAll(expected)) return;
    await tester.pump(const Duration(milliseconds: 50));
  }
  fail('Timed out waiting for favorite ids $expected');
}

IconData favoriteIcon(WidgetTester tester, Key heartKey) {
  final icon = tester.widget<Icon>(
    find
        .descendant(of: find.byKey(heartKey), matching: find.byType(Icon))
        .first,
  );
  return icon.icon!;
}

FocusNode? heartFocusNode(WidgetTester tester, Key heartKey) {
  final descendant = find.descendant(
    of: find.byKey(heartKey),
    matching: find.byType(IconButton),
  );
  if (descendant.evaluate().isNotEmpty) {
    return tester.widget<IconButton>(descendant.first).focusNode;
  }
  return tester.widget<IconButton>(find.byKey(heartKey)).focusNode;
}

Future<void> openAddToPlaylistPicker(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('now-playing-add-playlist')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('add-to-playlist-dialog')).evaluate().isNotEmpty,
    reason: 'add-to-playlist dialog opens',
  );
  await pumpUntil(
    tester,
    () => find.byKey(const Key('add-to-playlist-loading')).evaluate().isEmpty,
    reason: 'add-to-playlist dialog finishes loading',
  );
}

Future<void> pumpWithLibrary(
  WidgetTester tester,
  S103Library library,
  FakeAudioBackend backend,
) => pumpS105App(tester, library, backend);
