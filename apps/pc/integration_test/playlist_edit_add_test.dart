import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';

import 'support/s1_02_fixture.dart' show pumpUntil;
import 'support/s1_03_support.dart';
import 'support/s1_05_support.dart';

String _text(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data ?? '';

Future<void> _waitQueueIds(
  WidgetTester tester,
  S103Library library,
  List<String> expected,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  while (DateTime.now().isBefore(deadline)) {
    final state = await library.store.loadPlaybackState();
    final ids = state.queueTrackIds;
    if (ids.length == expected.length) {
      var same = true;
      for (var i = 0; i < ids.length; i++) {
        if (ids[i] != expected[i]) {
          same = false;
          break;
        }
      }
      if (same) return;
    }
    await tester.pump(const Duration(milliseconds: 50));
  }
  fail('Timed out waiting for queue $expected');
}

Future<void> _openEditDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('playlist-edit')));
  await pumpUntil(
    tester,
    () => find.byKey(const Key('playlist-edit-dialog')).evaluate().isNotEmpty,
    reason: 'edit dialog opens',
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'S1-05 PC8 playlist detail: play all, add songs search/order/already-added, selection order',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 6);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final t3 = library.byTitle('静音曲 03');
      final t4 = library.byTitle('静音曲 04');
      final t5 = library.byTitle('静音曲 05');
      final t6 = library.byTitle('静音曲 06');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final seeded = await seedPlaylist(
        library,
        requestId: 'seed-detail-1',
        name: '夜车歌单',
        description: '夜间驾驶',
        tracks: <LibraryTrack>[t1, t2, t3],
      );
      try {
        await pumpS105App(tester, library, backend);
        await openPlaylistFromSidebar(tester, seeded);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('playlist-row-${t1.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'playlist rows load',
        );
        expect(_text(tester, const Key('playlist-title')), '夜车歌单');
        expect(_text(tester, const Key('playlist-description')), '夜间驾驶');
        expect(_text(tester, const Key('playlist-count')), '3 首歌曲');
        expect(
          find.byKey(ValueKey<String>('playlist-row-${t2.id}')),
          findsOneWidget,
        );

        // 播放全部 builds the queue from the playlist snapshot, starting at 01.
        await tester.tap(find.byKey(const Key('playlist-play-all')));
        await pumpUntil(
          tester,
          () =>
              backend.state == 'playing' &&
              _text(tester, const Key('player-title')) == '静音曲 01',
          reason: 'play all starts first playlist item',
        );
        await _waitQueueIds(tester, library, <String>[t1.id, t2.id, t3.id]);
        expect(backend.calls.last, 'play:01 - 静音曲 01.wav');

        // Clicking a row plays from that row inside the same playlist queue.
        await tester.tap(find.byKey(ValueKey<String>('playlist-row-${t2.id}')));
        await pumpUntil(
          tester,
          () =>
              backend.state == 'playing' &&
              _text(tester, const Key('player-title')) == '静音曲 02',
          reason: 'row click plays the clicked playlist item',
        );
        await _waitQueueIds(tester, library, <String>[t1.id, t2.id, t3.id]);
        final callsBeforeAdd = List<String>.of(backend.calls);

        // Open the add-songs picker; already-added songs are disabled and marked.
        await tester.tap(find.byKey(const Key('playlist-add-songs')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-add-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'add dialog opens',
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('playlist-add-row-${t4.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'add picker loads tracks',
        );
        expect(
          tester
              .widget<InkWell>(
                find.byKey(ValueKey<String>('playlist-add-row-${t1.id}')),
              )
              .onTap,
          isNull,
          reason: 'already-added row is disabled',
        );
        expect(
          find.byKey(ValueKey<String>('playlist-add-added-${t1.id}')),
          findsOneWidget,
        );
        expect(find.text('已选 0 首'), findsOneWidget);

        // Search, then no results, then clear.
        await tester.enterText(
          find.byKey(const Key('playlist-add-search')),
          '静音曲 05',
        );
        await pumpUntil(
          tester,
          () =>
              find
                  .byKey(ValueKey<String>('playlist-add-row-${t5.id}'))
                  .evaluate()
                  .isNotEmpty &&
              find
                  .byKey(ValueKey<String>('playlist-add-row-${t4.id}'))
                  .evaluate()
                  .isEmpty,
          reason: 'search filters to 静音曲 05',
        );
        await tester.enterText(
          find.byKey(const Key('playlist-add-search')),
          '完全不存在',
        );
        await pumpUntil(
          tester,
          () => find.text('没有找到匹配的歌曲').evaluate().isNotEmpty,
          reason: 'no-results message',
        );
        await tester.enterText(
          find.byKey(const Key('playlist-add-search')),
          '',
        );
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('playlist-add-row-${t4.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'clearing search restores all rows',
        );

        // Toggle one row off/on, then select in a deliberate order.
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('playlist-add-row-${t5.id}')),
        );
        await tester.tap(
          find.byKey(ValueKey<String>('playlist-add-row-${t5.id}')),
        );
        await tester.pump();
        expect(find.text('已选 1 首'), findsOneWidget);
        await tester.tap(
          find.byKey(ValueKey<String>('playlist-add-row-${t5.id}')),
        );
        await tester.pump();
        expect(find.text('已选 0 首'), findsOneWidget);
        for (final track in <LibraryTrack>[t5, t6, t4]) {
          await tester.ensureVisible(
            find.byKey(ValueKey<String>('playlist-add-row-${track.id}')),
          );
          await tester.tap(
            find.byKey(ValueKey<String>('playlist-add-row-${track.id}')),
          );
          await tester.pump();
        }
        expect(find.text('已选 3 首'), findsOneWidget);
        expect(find.text('添加 3 首'), findsOneWidget);
        await tester.tap(find.byKey(const Key('playlist-add-submit')));
        await pumpUntil(
          tester,
          () => find.byKey(const Key('playlist-add-dialog')).evaluate().isEmpty,
          reason: 'add dialog closes after submit',
        );
        await pumpUntil(
          tester,
          () => find.text('已添加 3 首歌曲').evaluate().isNotEmpty,
          reason: 'added toast shown',
        );
        final allTracks = library.tracks;
        final t4x = allTracks.firstWhere((track) => track.id == t4.id);
        expect(t4x.title, '静音曲 04');
        final afterAdd = (await library.store.getPlaylist(seeded.playlist.id))!;
        expect(afterAdd.items.map((item) => item.trackId).toList(), <String>[
          t1.id,
          t2.id,
          t3.id,
          t5.id,
          t6.id,
          t4.id,
        ], reason: 'append order follows selection order');
        expect(afterAdd.playlist.version, 2);
        expect(_text(tester, const Key('playlist-count')), '6 首歌曲');
        expect(
          backend.calls,
          callsBeforeAdd,
          reason: 'playlist edits never call the engine',
        );
        expect(backend.state, 'playing');
        expect(_text(tester, const Key('player-title')), '静音曲 02');
        await _waitQueueIds(tester, library, <String>[t1.id, t2.id, t3.id]);
        await pumpUntil(
          tester,
          () => tester
              .widget<OutlinedButton>(
                find.byKey(const Key('playlist-add-songs')),
              )
              .focusNode!
              .hasFocus,
          reason: 'focus returns to add songs after adding',
        );
        expect(
          find.byKey(ValueKey<String>('playlist-row-${t4.id}')),
          findsOneWidget,
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );

  testWidgets(
    'S1-05 PC8 edit info: validation, dirty discard, save, 412 reload and retry',
    (WidgetTester tester) async {
      final library = await createS103Library(count: 4);
      final t1 = library.byTitle('静音曲 01');
      final t2 = library.byTitle('静音曲 02');
      final backend = FakeAudioBackend(durations: library.durationByPath);
      final seeded = await seedPlaylist(
        library,
        requestId: 'seed-edit-1',
        name: '夜车歌单',
        description: '旧描述',
        tracks: <LibraryTrack>[t1, t2],
      );
      final id = seeded.playlist.id;
      try {
        await pumpS105App(tester, library, backend);
        await openPlaylistFromSidebar(tester, seeded);
        await pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('playlist-row-${t1.id}'))
              .evaluate()
              .isNotEmpty,
          reason: 'edit fixture detail loads',
        );

        await _openEditDialog(tester);
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('playlist-edit-name')))
              .controller!
              .text,
          '夜车歌单',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('playlist-edit-description')),
              )
              .controller!
              .text,
          '旧描述',
        );
        expect(find.text('名称 1–60 字；描述为纯文本，最多 300 字。'), findsOneWidget);
        // Dirty cancel asks for confirmation; 继续编辑 keeps our input.
        await tester.enterText(
          find.byKey(const Key('playlist-edit-name')),
          '未保存名字',
        );
        await tester.pump();
        // Editing only the name must also arm the barrier/back dirty guard.
        await tester.tapAt(const Offset(5, 300));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('discard-changes-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'dirty barrier dismiss opens discard confirmation',
        );
        expect(find.text('放弃未保存的修改？'), findsOneWidget);
        expect(find.text('你修改了歌单信息，退出后这些修改不会保存。'), findsOneWidget);
        await tester.tap(find.byKey(const Key('discard-changes-continue')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('discard-changes-dialog'))
              .evaluate()
              .isEmpty,
          reason: 'continue editing closes discard confirmation',
        );
        expect(find.byKey(const Key('playlist-edit-dialog')), findsOneWidget);
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('playlist-edit-name')))
              .controller!
              .text,
          '未保存名字',
        );
        await tester.tap(find.byKey(const Key('playlist-edit-cancel')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('discard-changes-dialog'))
              .evaluate()
              .isNotEmpty,
          reason: 'second dirty cancel asks again',
        );
        await tester.tap(find.byKey(const Key('discard-changes-discard')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-edit-dialog')).evaluate().isEmpty,
          reason: 'discard closes edit dialog',
        );
        expect(_text(tester, const Key('playlist-title')), '夜车歌单');
        expect((await library.store.getPlaylist(id))!.playlist.version, 1);

        // Normal save.
        await _openEditDialog(tester);
        await tester.enterText(
          find.byKey(const Key('playlist-edit-name')),
          '我的歌单',
        );
        await tester.enterText(
          find.byKey(const Key('playlist-edit-description')),
          '我的描述',
        );
        await tester.tap(find.byKey(const Key('playlist-edit-save')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-edit-dialog')).evaluate().isEmpty,
          reason: 'edit dialog closes on save',
        );
        await pumpUntil(
          tester,
          () => find.text('歌单信息已保存').evaluate().isNotEmpty,
          reason: 'saved toast',
        );
        expect(_text(tester, const Key('playlist-title')), '我的歌单');
        expect(_text(tester, const Key('playlist-description')), '我的描述');
        final saved = (await library.store.getPlaylist(id))!;
        expect(saved.playlist.version, 2);
        expect(saved.playlist.name, '我的歌单');
        expect(saved.playlist.description, '我的描述');
        await pumpUntil(
          tester,
          () => tester
              .widget<TextButton>(find.byKey(const Key('playlist-edit')))
              .focusNode!
              .hasFocus,
          reason: 'focus returns to edit after save',
        );

        // 412 reload: external update lands between open and save.
        await _openEditDialog(tester);
        await tester.enterText(
          find.byKey(const Key('playlist-edit-name')),
          '冲突中的名字',
        );
        await library.store.updatePlaylistInfo(
          playlistId: id,
          expectedVersion: 2,
          name: '电脑最新',
          description: '电脑最新描述',
        );
        await tester.tap(find.byKey(const Key('playlist-edit-save')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-edit-conflict'))
              .evaluate()
              .isNotEmpty,
          reason: '412 conflict panel appears',
        );
        expect(find.text('歌单已在电脑上更新'), findsOneWidget);
        expect(
          _text(tester, const Key('playlist-edit-conflict-summary')),
          '电脑上的最新内容：名称“电脑最新”，描述“电脑最新描述”。你的修改尚未保存。',
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('playlist-edit-name')))
              .enabled,
          isFalse,
        );
        await pumpUntil(
          tester,
          () => tester
              .widget<TextButton>(find.byKey(const Key('playlist-edit-reload')))
              .focusNode!
              .hasFocus,
          reason: 'focus enters the conflict panel',
        );
        await tester.tap(find.byKey(const Key('playlist-edit-reload')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-edit-conflict'))
              .evaluate()
              .isEmpty,
          reason: 'reload latest clears conflict',
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('playlist-edit-name')))
              .controller!
              .text,
          '电脑最新',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('playlist-edit-description')),
              )
              .controller!
              .text,
          '电脑最新描述',
        );
        expect((await library.store.getPlaylist(id))!.playlist.version, 3);
        // Clean after reload: cancel closes without discard confirmation and
        // refreshes the page/sidebar to the externally updated values.
        await tester.tap(find.byKey(const Key('playlist-edit-cancel')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-edit-dialog')).evaluate().isEmpty,
          reason: 'clean cancel closes edit dialog',
        );
        expect(find.byKey(const Key('discard-changes-dialog')), findsNothing);
        await pumpUntil(
          tester,
          () => _text(tester, const Key('playlist-title')) == '电脑最新',
          reason: 'page reloads externally updated playlist',
        );
        await pumpUntil(
          tester,
          () => find.text('电脑最新').evaluate().isNotEmpty,
          reason: 'sidebar reflects latest name',
        );

        // 412 retry with latest version.
        await _openEditDialog(tester);
        await tester.enterText(
          find.byKey(const Key('playlist-edit-name')),
          '我的重试',
        );
        await library.store.updatePlaylistInfo(
          playlistId: id,
          expectedVersion: 3,
          name: '第二次电脑更新',
          description: 'v4',
        );
        await tester.tap(find.byKey(const Key('playlist-edit-save')));
        await pumpUntil(
          tester,
          () => find
              .byKey(const Key('playlist-edit-conflict'))
              .evaluate()
              .isNotEmpty,
          reason: 'second conflict panel appears',
        );
        await tester.tap(find.byKey(const Key('playlist-edit-retry')));
        await pumpUntil(
          tester,
          () =>
              find.byKey(const Key('playlist-edit-dialog')).evaluate().isEmpty,
          reason: 'retry with latest saves and closes',
        );
        await pumpUntil(
          tester,
          () => _text(tester, const Key('playlist-title')) == '我的重试',
          reason: 'retried title applied',
        );
        final finalDetail = (await library.store.getPlaylist(id))!;
        expect(finalDetail.playlist.name, '我的重试');
        // Description was not edited after the reload, so retry submits the
        // latest server description together with my name edit.
        expect(finalDetail.playlist.description, '电脑最新描述');
        expect(finalDetail.playlist.version, 5);
        expect(find.text('我的重试'), findsWidgets);
        await pumpUntil(
          tester,
          () => tester
              .widget<TextButton>(find.byKey(const Key('playlist-edit')))
              .focusNode!
              .hasFocus,
          reason: 'focus returns to edit after retry save',
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await library.dispose();
      }
    },
  );
}
