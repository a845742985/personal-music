import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:personal_music_pc/playlists/playlist_helpers.dart';

void main() {
  test('playlist name and description validation messages', () {
    expect(playlistNameError(''), '请输入歌单名称');
    expect(playlistNameError('   '), '请输入歌单名称');
    expect(playlistNameError(' 夜车 '), isNull);
    expect(playlistNameError('a' * 60), isNull);
    expect(playlistNameError('a' * 61), '歌单名称不能超过 60 个字');
    expect(playlistDescriptionError(''), isNull);
    expect(playlistDescriptionError('d' * 300), isNull);
    expect(playlistDescriptionError('d' * 301), '描述不能超过 300 个字');
  });

  test('queue default name uses local minute and adds full-width ordinal', () {
    final now = DateTime(2026, 12, 25, 18, 5);
    expect(formatDefaultPlaylistName(now), '播放队列 2026-12-25 18:05');
    expect(defaultPlaylistName(now, const <String>[]), '播放队列 2026-12-25 18:05');
    expect(
      defaultPlaylistName(now, const <String>['播放队列 2026-12-25 18:05']),
      '播放队列 2026-12-25 18:05（2）',
    );
    expect(
      defaultPlaylistName(now, const <String>[
        '播放队列 2026-12-25 18:05',
        '播放队列 2026-12-25 18:05（2）',
        '另一个歌单',
      ]),
      '播放队列 2026-12-25 18:05（3）',
    );
  });

  test('queue snapshot dedupes by first occurrence and counts duplicates', () {
    const ids = <String>['a', 'b', 'a', 'c', 'b', 'b', 'd'];
    expect(dedupeQueueTrackIds(ids), <String>['a', 'b', 'c', 'd']);
    expect(queueDuplicateCount(ids), 3);
    expect(queueDuplicateCount(const <String>[]), 0);
    expect(dedupeQueueTrackIds(const <String>[]), isEmpty);
  });

  test(
    'request ids are non-empty, deterministic with a supplied RNG, and differ',
    () {
      final first = newPlaylistRequestId(random: Random(1));
      final second = newPlaylistRequestId(random: Random(2));
      expect(first, startsWith('playlist-'));
      expect(first, isNot(second));
      expect(newPlaylistRequestId(random: Random(7)), isNotEmpty);
    },
  );
}
