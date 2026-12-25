import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/home_shell.dart';

import 's1_02_fixture.dart' show pumpUntil, visibleTrackRowIds;
import 's1_03_support.dart';

Future<PlaylistDetail> seedPlaylist(
  S103Library library, {
  required String requestId,
  required String name,
  String description = '',
  List<LibraryTrack> tracks = const <LibraryTrack>[],
}) {
  return library.store.createPlaylist(
    requestId: requestId,
    name: name,
    description: description,
    trackIds: tracks.map((track) => track.id).toList(growable: false),
  );
}

Future<void> pumpS105App(
  WidgetTester tester,
  S103Library library,
  FakeAudioBackend backend,
) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: HomeShell(
        storeFactory: () async => library.store,
        prefsStore: library.prefs(),
        audioBackend: backend,
        playbackRandom: Random(7),
      ),
    ),
  );
  final expectedCount = '${library.tracks.length} 首 · 按自定义顺序';
  await pumpUntil(
    tester,
    () =>
        find.textContaining(expectedCount).evaluate().isNotEmpty &&
        visibleTrackRowIds(tester).isNotEmpty,
    reason: 'S1-05 All Songs loaded',
  );
}

Future<void> openPlaylistFromSidebar(
  WidgetTester tester,
  PlaylistDetail detail,
) async {
  await tester.tap(find.byKey(Key('nav-playlist-${detail.playlist.id}')));
  await pumpUntil(
    tester,
    () =>
        find.byKey(const Key('playlist-page')).evaluate().isNotEmpty &&
        find.byKey(const Key('playlist-title')).evaluate().isNotEmpty,
    reason: 'playlist detail opens',
  );
}

Future<void> pumpPlaylistPageLoaded(
  WidgetTester tester,
  PlaylistDetail detail, {
  String? expectedTitle,
}) async {
  await openPlaylistFromSidebar(tester, detail);
  await pumpUntil(
    tester,
    () =>
        find
            .text(expectedTitle ?? detail.playlist.name)
            .evaluate()
            .isNotEmpty &&
        (find.byKey(const Key('playlist-track-list')).evaluate().isNotEmpty ||
            find.byKey(const Key('playlist-empty-add')).evaluate().isNotEmpty),
    reason: 'playlist detail content loaded',
  );
}
