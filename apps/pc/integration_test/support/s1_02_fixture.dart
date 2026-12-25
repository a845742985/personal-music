import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/library_prefs.dart';

class _FakeSpec {
  const _FakeSpec(
    this.title,
    this.artist,
    this.album,
    this.year,
    this.durationMs,
  );
  final String title;
  final String? artist;
  final String? album;
  final int? year;
  final int? durationMs;
}

const Map<String, _FakeSpec> _fakeSpecs = <String, _FakeSpec>{
  '001 曲 10.mp3': _FakeSpec('曲 10', '作者乙', '专辑 B', 2022, 10000),
  '002 曲 2.mp3': _FakeSpec('曲 2', '作者甲', '专辑 A', 2020, 2000),
  '003 爱曲.mp3': _FakeSpec('爱曲', '爱艺人', '专辑 A', 2021, 9000),
  '004 B 曲.mp3': _FakeSpec('B 曲', 'beta', '专辑 B', 2019, 3000),
  '005 中曲.mp3': _FakeSpec('中曲', '中艺人', '专辑 C', 2023, 5000),
  '006 Track 2.mp3': _FakeSpec('Track 2', 'Tester', 'Test Album', 2018, 4000),
  '007 Track 10.mp3': _FakeSpec('Track 10', 'Tester', 'Test Album', 2017, 6000),
  '008 无标签曲.mp3': _FakeSpec('无标签曲', null, null, null, null),
};

class S102Fixture {
  S102Fixture({
    required this.temp,
    required this.libraryDir,
    required this.store,
    required this.prefs,
    required this.tracks,
  });

  final Directory temp;
  final Directory libraryDir;
  final LibraryStore store;
  final LibraryPrefsStore prefs;
  final List<LibraryTrack> tracks;

  LibraryTrack byTitle(String title) =>
      tracks.firstWhere((track) => track.title == title);

  Future<void> dispose() async {
    await store.close();
    if (temp.existsSync()) {
      await temp.delete(recursive: true);
    }
  }
}

/// Creates 30 placeholder tracks with deterministic fake metadata under
/// apps/pc/build/pm-test-tmp (the Flutter integration runner can write there).
Future<S102Fixture> createS102Fixture({int fillerCount = 22}) async {
  final base = Directory(
    p.join(Directory.current.path, 'build', 'pm-test-tmp'),
  );
  await base.create(recursive: true);
  final temp = await base.createTemp('pm-s1-02-');
  final libraryDir = Directory(p.join(temp.path, 'library'));
  await libraryDir.create(recursive: true);
  for (final entry in _fakeSpecs.entries) {
    File(p.join(libraryDir.path, entry.key)).writeAsStringSync('fake');
  }
  final map = Map<String, _FakeSpec>.of(_fakeSpecs);
  for (var i = 1; i <= fillerCount; i++) {
    final n = i.toString().padLeft(2, '0');
    final name = '${(8 + i).toString().padLeft(3, '0')} 填充曲 $n.mp3';
    map[name] = _FakeSpec('填充曲 $n', '填充艺人', '填充专辑', 2024, 1000 + i * 100);
    File(p.join(libraryDir.path, name)).writeAsStringSync('fake');
  }
  // Replace the top-level fake map for fillers for the reader during this test.
  // Each fixture uses a reader bound to its own generated map so tests don't
  // leak into each other.
  Future<AudioMetadata> reader(
    String absolutePath, {
    required bool includeCover,
  }) async {
    final spec = map[p.basename(absolutePath)];
    if (spec == null) {
      throw StateError('no fake metadata for ${p.basename(absolutePath)}');
    }
    return AudioMetadata(
      title: spec.title,
      artist: spec.artist,
      album: spec.album,
      year: spec.year,
      durationMs: spec.durationMs,
    );
  }

  final covers = Directory(p.join(temp.path, 'covers'));
  await covers.create(recursive: true);
  final store = await LibraryStore.openInMemory(coverCacheDir: covers.path);
  final root = await store.addRoot(libraryDir.path);
  // Ignore the returned summary; tests verify data through queries.
  await store.rescanRoot(root.id, reader);
  final prefs = LibraryPrefsStore(File(p.join(temp.path, 'library_view.json')));
  final tracks = await store.listTracks();
  return S102Fixture(
    temp: temp,
    libraryDir: libraryDir,
    store: store,
    prefs: prefs,
    tracks: tracks,
  );
}

/// Poll frames until [condition] is true, real async work can complete.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 20),
  String? reason,
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 60));
    if (condition()) return;
  }
  fail('Timed out waiting${reason == null ? '' : ': $reason'}');
}

/// Whether a widget under [key] is marked selected via an ancestor Semantics.
bool isSelected(WidgetTester tester, Key key) {
  final ancestors = tester.widgetList<Semantics>(
    find.ancestor(of: find.byKey(key), matching: find.byType(Semantics)),
  );
  return ancestors.any((semantics) => semantics.properties.selected == true);
}

/// IDs of currently built All Songs rows ordered by their screen y position.
List<String> visibleTrackRowIds(WidgetTester tester) {
  final rows = find.byWidgetPredicate((widget) {
    final key = widget.key;
    return widget is InkWell &&
        key is ValueKey<String> &&
        key.value.startsWith('track-row-');
  });
  final entries = <MapEntry<String, double>>[];
  for (final element in rows.evaluate()) {
    final widget = element.widget as InkWell;
    final key = widget.key! as ValueKey<String>;
    final id = key.value.substring('track-row-'.length);
    final y = tester.getTopLeft(find.byWidget(widget)).dy;
    entries.add(MapEntry<String, double>(id, y));
  }
  entries.sort((a, b) => a.value.compareTo(b.value));
  return entries.map((entry) => entry.key).toList();
}
