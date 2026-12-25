import 'package:flutter_test/flutter_test.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/playlists/add_to_playlist_helpers.dart';

PlaylistSummary _summary(String id, String name, {String description = ''}) {
  final time = DateTime.utc(2026, 12, 25);
  return PlaylistSummary(
    id: id,
    name: name,
    description: description,
    version: 1,
    createdAt: time,
    updatedAt: time,
    trackCount: 1,
  );
}

void main() {
  test(
    'new playlist prefill uses 我的歌单 and numeric suffixes without reusing gaps',
    () {
      expect(nextCreatePlaylistName(const <String>[]), '我的歌单');
      expect(nextCreatePlaylistName(<String>['别的']), '我的歌单');
      expect(nextCreatePlaylistName(<String>['我的歌单']), '我的歌单 2');
      expect(nextCreatePlaylistName(<String>['我的歌单', '我的歌单 2']), '我的歌单 3');
      expect(nextCreatePlaylistName(<String>['我的歌单 2']), '我的歌单');
      expect(nextCreatePlaylistName(<String>[' 我的歌单 ', '我的歌单 2']), '我的歌单 3');
    },
  );

  test('picker search filters name/description case-insensitively and folds spaces', () {
    final playlists = <PlaylistSummary>[
      _summary('p1', 'Night Drive', description: '通勤'),
      _summary('p2', '夜车', description: 'Late Night  Mix'),
      _summary('p3', '空歌单'),
    ];
    expect(filterPlaylistsForPicker(playlists, '').map((p) => p.id), <String>[
      'p1',
      'p2',
      'p3',
    ]);
    expect(
      filterPlaylistsForPicker(playlists, 'night').map((p) => p.id),
      <String>['p1', 'p2'],
    );
    expect(filterPlaylistsForPicker(playlists, '通勤').map((p) => p.id), <String>[
      'p1',
    ]);
    expect(filterPlaylistsForPicker(playlists, 'late   night'), hasLength(1));
    expect(filterPlaylistsForPicker(playlists, '不存在'), isEmpty);
    expect(filterPlaylistsForPicker(playlists, '  '), hasLength(3));
  });
}
