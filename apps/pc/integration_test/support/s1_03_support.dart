import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/library_prefs.dart';
import 'package:personal_music_pc/playback/audio_backend.dart';

/// Generates a valid silent mono 16-bit PCM WAV of [durationMs].
Uint8List silentWavBytes(int durationMs, {int sampleRate = 48000}) {
  final frames = (sampleRate * durationMs / 1000).round();
  final dataBytes = frames * 2;
  final bytes = Uint8List(44 + dataBytes);
  final data = ByteData.sublistView(bytes);
  void ascii(int offset, String value) {
    for (var i = 0; i < value.length; i++) {
      bytes[offset + i] = value.codeUnitAt(i);
    }
  }

  ascii(0, 'RIFF');
  data.setUint32(4, 36 + dataBytes, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little); // PCM
  data.setUint16(22, 1, Endian.little); // mono
  data.setUint32(24, sampleRate, Endian.little);
  data.setUint32(28, sampleRate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  data.setUint32(40, dataBytes, Endian.little);
  return bytes;
}

/// A small deterministic library of valid silent WAV files with fixture tags.
///
/// Used for S1-03: real files/SQLite, and real audio engine when desired, while
/// metadata is supplied by a test reader. Not a user library.
class S103Library {
  S103Library._({
    required this.temp,
    required this.libraryDir,
    required this.coversDir,
    required this.prefsFile,
    required this.dbPath,
    required this.store,
    required this.tracks,
    required this.durationByPath,
    required this.reader,
  });

  final Directory temp;
  final Directory libraryDir;
  final Directory coversDir;
  final File prefsFile;
  final String? dbPath;
  LibraryStore store;
  List<LibraryTrack> tracks;
  final Map<String, int> durationByPath;
  final AudioMetadataReader reader;
  bool _storeClosed = false;

  LibraryPrefsStore prefs() => LibraryPrefsStore(prefsFile);

  String pathFor(LibraryTrack track) =>
      p.join(libraryDir.path, track.relativePath);

  LibraryTrack byTitle(String title) =>
      tracks.firstWhere((track) => track.title == title);

  /// Deletes the file behind [title] and rescans; the row stays with the
  /// missing flag (S1-01 identity semantics).
  Future<void> deleteFileAndRescan(String title) async {
    final track = byTitle(title);
    final file = File(pathFor(track));
    if (file.existsSync()) file.deleteSync();
    await store.rescanAll(reader);
    tracks = await store.listTracks();
  }

  void closeStoreSyncMarker() {
    _storeClosed = true;
  }

  Future<void> closeStore() async {
    if (_storeClosed) return;
    _storeClosed = true;
    await store.close();
  }

  /// Reopens the on-disk store (persistent libraries only). The caller must
  /// have closed the previous store.
  Future<LibraryStore> reopenStore() async {
    final path = dbPath;
    if (path == null) {
      throw StateError('this fixture is in-memory and cannot be reopened');
    }
    _storeClosed = false;
    store = await LibraryStore.open(
      databasePath: path,
      coverCacheDir: coversDir.path,
    );
    tracks = await store.listTracks();
    return store;
  }

  Future<void> dispose() async {
    await closeStore();
    if (temp.existsSync()) {
      await temp.delete(recursive: true);
    }
  }
}

const List<int> _durations = <int>[4000, 3000, 5000, 2500, 3500, 4500];

Future<S103Library> createS103Library({
  int count = 6,
  bool persistent = false,
  Map<int, Uint8List> covers = const <int, Uint8List>{},
  Map<int, String> coverMimes = const <int, String>{},
}) async {
  final base = Directory(
    p.join(Directory.current.path, 'build', 'pm-test-tmp'),
  );
  await base.create(recursive: true);
  final temp = await base.createTemp('pm-s1-03-');
  final libraryDir = Directory(p.join(temp.path, 'library'));
  final coversDir = Directory(p.join(temp.path, 'covers'));
  await libraryDir.create(recursive: true);
  await coversDir.create(recursive: true);
  final prefsFile = File(p.join(temp.path, 'view.json'));
  final metadataByBase = <String, AudioMetadata>{};
  final durationByPath = <String, int>{};
  for (var i = 0; i < count; i++) {
    final n = (i + 1).toString().padLeft(2, '0');
    final title = '静音曲 $n';
    final artist = '静音艺人 ${(i % 2) + 1}';
    final duration = _durations[i % _durations.length];
    final fileName = '$n - $title.wav';
    final path = p.join(libraryDir.path, fileName);
    File(path).writeAsBytesSync(silentWavBytes(duration));
    durationByPath[path] = duration;
    metadataByBase[fileName] = AudioMetadata(
      title: title,
      artist: artist,
      album: '测试专辑 ${(i % 2) + 1}',
      year: 2025,
      durationMs: duration,
      sampleRate: 48000,
      channels: 1,
      bitDepth: 16,
      coverBytes: covers[i],
      coverMime: covers.containsKey(i) ? (coverMimes[i] ?? 'image/png') : null,
    );
  }
  Future<AudioMetadata> reader(
    String absolutePath, {
    required bool includeCover,
  }) async {
    final meta = metadataByBase[p.basename(absolutePath)];
    if (meta == null) throw StateError('no fixture metadata for $absolutePath');
    return meta;
  }

  final dbPath = persistent ? p.join(temp.path, 'library.sqlite') : null;
  final store = persistent
      ? await LibraryStore.open(
          databasePath: dbPath!,
          coverCacheDir: coversDir.path,
        )
      : await LibraryStore.openInMemory(coverCacheDir: coversDir.path);
  final root = await store.addRoot(libraryDir.path);
  final summary = await store.rescanRoot(root.id, reader);
  if (summary.errors != 0) {
    await store.close();
    throw StateError('fixture scan errors: ${summary.errors}');
  }
  final tracks = await store.listTracks();
  final library = S103Library._(
    temp: temp,
    libraryDir: libraryDir,
    coversDir: coversDir,
    prefsFile: prefsFile,
    dbPath: dbPath,
    store: store,
    tracks: tracks,
    durationByPath: durationByPath,
    reader: reader,
  );
  return library;
}

/// Deterministic fake audio backend for UI/controller tests. It records every
/// command and lets tests finish/tick the current track to drive mode logic.
class FakeAudioBackend implements AudioBackend {
  FakeAudioBackend({Map<String, int> durations = const <String, int>{}})
    : durationByPath = Map<String, int>.of(durations);

  final Map<String, int> durationByPath;
  final List<String> calls = <String>[];

  /// EQ commands are logged separately from transport commands so S1-03..06
  /// call-sequence assertions stay focused on playback while S2-02 can assert
  /// the exact chain sent to the engine.
  final List<String> eqCalls = <String>[];
  bool eqEnabled = true;
  List<double> eqBandGains = List<double>.filled(10, 0.0);
  double eqPreampDb = 0.0;

  /// If true, the next `setEq` call throws without applying; consumed once.
  bool failNextEq = false;

  /// Device selector passed to each play call (null = follow/default).
  final List<String?> playDevices = <String?>[];
  String state = 'idle';
  String trackPath = '';
  String trackName = '';
  int positionMs = 0;
  int durationMs = 0;
  double gain = 1.0;
  String error = '';

  /// If set, the next `setGain` call waits this long before recording and
  /// applying the gain (used to hold the command chain open while a poll sees
  /// the natural end). The delay is consumed by that one call.
  Duration? nextGainDelay;

  /// If set, the next play call waits this long before recording/applying.
  /// Consumed by that one call.
  Duration? nextPlayDelay;

  /// If true, the next play call records its call and throws without starting.
  /// Consumed by that one call.
  bool failNextPlay = false;

  @override
  Future<void> play(String absolutePath, {String? device}) async {
    final delay = nextPlayDelay;
    nextPlayDelay = null;
    final shouldFail = failNextPlay;
    failNextPlay = false;
    if (delay != null && delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    calls.add('play:${p.basename(absolutePath)}');
    playDevices.add(device);
    trackPath = absolutePath;
    trackName = p.basename(absolutePath);
    positionMs = 0;
    durationMs = durationByPath[absolutePath] ?? 60000;
    if (shouldFail) {
      state = 'error';
      error = '模拟播放失败';
      throw StateError('模拟播放失败');
    }
    state = 'playing';
    error = '';
  }

  @override
  Future<void> togglePause() async {
    calls.add('togglePause');
    if (state == 'playing') {
      state = 'paused';
    } else if (state == 'paused') {
      state = 'playing';
    } else {
      throw StateError('尚未加载音频');
    }
  }

  @override
  Future<void> seekMs(int ms) async {
    calls.add('seek:$ms');
    if (state != 'playing' && state != 'paused') {
      throw StateError('尚未加载音频');
    }
    positionMs = ms.clamp(0, durationMs);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    state = 'idle';
    trackPath = '';
    trackName = '';
    positionMs = 0;
    durationMs = 0;
  }

  @override
  Future<void> setGain(double value) async {
    final delay = nextGainDelay;
    nextGainDelay = null;
    if (delay != null && delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    calls.add('gain:${value.toStringAsFixed(2)}');
    gain = value;
  }

  @override
  Future<void> setEq({
    required bool enabled,
    required List<double> bandGains,
    required double preampDb,
  }) async {
    eqCalls.add(
      'eq:${enabled ? 1 : 0}:${bandGains.map((g) => g.toStringAsFixed(1)).join(',')}:${preampDb.toStringAsFixed(1)}',
    );
    if (failNextEq) {
      failNextEq = false;
      throw StateError('模拟均衡器失败');
    }
    eqEnabled = enabled;
    eqBandGains = List<double>.of(bandGains);
    eqPreampDb = preampDb;
  }

  @override
  PlaybackAudioSnapshot snapshot() => PlaybackAudioSnapshot(
    state: state,
    trackPath: trackPath,
    trackName: trackName,
    positionMs: positionMs,
    durationMs: durationMs,
    error: error,
    gain: gain,
  );

  /// Simulates the engine reaching the natural end of the current file.
  void finishCurrent() {
    if (state == 'playing' || state == 'paused') {
      state = 'ended';
      positionMs = durationMs;
    }
  }

  void tick(int ms) {
    if (state == 'playing') {
      positionMs = math.min(durationMs, positionMs + ms);
    }
  }
}
