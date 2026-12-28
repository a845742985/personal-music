import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/library_prefs.dart' show libraryTrackFilePath;
import 'package:personal_music_pc/pc_metadata_reader.dart';
import 'package:personal_music_pc/playback/audio_backend.dart';
import 'package:personal_music_pc/playback/playback_controller.dart';
import 'package:personal_music_pc/src/rust/api/audio.dart' as rust_audio;
import 'package:personal_music_pc/src/rust/frb_generated.dart';

/// The sidecar override must name a non-empty path. The Rust layer resolves
/// the directory/ffmpeg.exe forms; this test only decides whether to run.
String? _ffmpegSidecarSetting() {
  final value = Platform.environment['PM_FFMPEG_SIDECAR'];
  if (value == null || value.trim().isEmpty) return null;
  return value.trim();
}

Directory _findRepoRoot() {
  var dir = Directory.current;
  for (var i = 0; i < 12; i++) {
    if (File(p.join(dir.path, 'fixtures', 'audio', 'tone_44100_stereo.ape'))
            .existsSync() &&
        File(p.join(dir.path, 'fixtures', 'audio', 'tone_48000_stereo.opus'))
            .existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError(
    'repo root with fixtures/audio APE/Opus fixtures not found from '
    '${Directory.current.path}',
  );
}

Future<void> _waitFor(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 20),
  String? reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await tester.pump();
  }
  fail('Timed out waiting${reason == null ? '' : ': $reason'}');
}

Future<void> _waitForRecent(
  WidgetTester tester,
  LibraryStore store,
  List<String> expected, {
  String? reason,
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  var last = const <String>[];
  while (DateTime.now().isBefore(deadline)) {
    last = await store.listRecentTrackIds();
    if (last.length == expected.length) {
      var same = true;
      for (var i = 0; i < expected.length; i++) {
        if (last[i] != expected[i]) same = false;
      }
      if (same) return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await tester.pump();
  }
  fail(
    'Timed out waiting for recent_plays $expected (last: $last)'
    '${reason == null ? '' : ': $reason'}',
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final sidecar = _ffmpegSidecarSetting();
  if (sidecar == null) {
    // This skip is deliberate and must not be counted as a real APE/Opus
    // pass. Run with PM_FFMPEG_SIDECAR=<sidecar bin dir> to execute it.
    // ignore: avoid_print
    print(
      'SKIP ape_opus_playback_test: PM_FFMPEG_SIDECAR is not set. '
      'Set PM_FFMPEG_SIDECAR to the FFmpeg sidecar bin directory '
      '(for example D:\\toolchains\\ffmpeg-sidecar\\bin) to run the real '
      'APE/Opus scan and playback test.',
    );
  }

  setUpAll(() async {
    await RustLib.init();
  });

  testWidgets(
    'S2-01 product path: APE and Opus are scanned with real FRB metadata and play through the real engine',
    (WidgetTester tester) async {
      final repoRoot = _findRepoRoot();
      final fixtures = Directory(p.join(repoRoot.path, 'fixtures', 'audio'));
      final base = Directory(
        p.join(Directory.current.path, 'build', 'pm-test-tmp'),
      );
      await base.create(recursive: true);
      final temp = await base.createTemp('pm-s2-01-ape-opus-');
      final libraryDir = Directory(p.join(temp.path, 'library'));
      final coversDir = Directory(p.join(temp.path, 'covers'));
      await libraryDir.create(recursive: true);
      await coversDir.create(recursive: true);
      // Real fixtures, copied under names without tags: the scanner must
      // fall back to the file-name title for these untagged files.
      File(p.join(fixtures.path, 'tone_44100_stereo.ape'))
          .copySync(p.join(libraryDir.path, 'tone_44100_stereo.ape'));
      File(p.join(fixtures.path, 'tone_48000_stereo.opus'))
          .copySync(p.join(libraryDir.path, 'tone_48000_stereo.opus'));
      // A byte-copy of the Opus stream named .ogg: the product allowlist is
      // .ape/.opus only, so the scanner must ignore it (Ogg Vorbis is not
      // playable by the LGPL-only sidecar).
      File(p.join(fixtures.path, 'tone_48000_stereo.opus'))
          .copySync(p.join(libraryDir.path, 'ignored_vorbis_placeholder.ogg'));

      LibraryStore? store;
      PlaybackController? controller;
      try {
        store = await LibraryStore.open(
          databasePath: p.join(temp.path, 'library.sqlite'),
          coverCacheDir: coversDir.path,
        );
        final root = await store.addRoot(libraryDir.path);
        final summary = await store.rescanRoot(
          root.id,
          readAudioMetadataWithFrb,
        );
        expect(summary.added, 2, reason: 'only .ape and .opus are scanned');
        expect(summary.updated, 0);
        expect(summary.unchanged, 0);
        expect(summary.missing, 0);
        expect(summary.errors, 0);
        final tracks = await store.listTracks();
        expect(tracks, hasLength(2));
        expect(await store.countTracks(), 2);
        expect(
          tracks.map((track) => track.relativePath),
          isNot(contains('ignored_vorbis_placeholder.ogg')),
        );

        final apeTrack = tracks.firstWhere(
          (track) => track.relativePath.endsWith('.ape'),
        );
        final opusTrack = tracks.firstWhere(
          (track) => track.relativePath.endsWith('.opus'),
        );
        expect(apeTrack.relativePath, 'tone_44100_stereo.ape');
        expect(opusTrack.relativePath, 'tone_48000_stereo.opus');
        expect(apeTrack.isMissing, isFalse);
        expect(opusTrack.isMissing, isFalse);
        // The fixtures carry no title tags, so the scanner falls back to the
        // file name; metadata is read by lofty through the real FRB call.
        expect(apeTrack.title, 'tone_44100_stereo');
        expect(opusTrack.title, 'tone_48000_stereo');
        expect(apeTrack.sampleRate, 44100);
        expect(apeTrack.channels, 2);
        expect(apeTrack.durationMs, isNotNull);
        expect(apeTrack.durationMs!, inInclusiveRange(1400, 1600));
        expect(opusTrack.sampleRate, 48000);
        expect(opusTrack.channels, 2);
        expect(opusTrack.durationMs, isNotNull);
        expect(opusTrack.durationMs!, inInclusiveRange(1400, 1700));

        final playback = PlaybackController(
          store: store,
          pathResolver: (track) => libraryTrackFilePath(root, track),
          backend: const FrbAudioBackend(),
        );
        controller = playback;
        await playback.initialize();
        await playback.setVolume(0.05);
        expect(
          (rust_audio.audioSnapshot().gain - 0.05).abs(),
          lessThan(0.001),
          reason: 'low volume reaches the real engine before playback',
        );

        await playback.startQueueFromIds(<String>[
          apeTrack.id,
          opusTrack.id,
        ], startTrackId: apeTrack.id);
        await _waitFor(tester, () {
          final snap = rust_audio.audioSnapshot();
          return playback.playing &&
              playback.currentTrack?.id == apeTrack.id &&
              snap.state == 'playing' &&
              snap.trackPath.endsWith('tone_44100_stereo.ape') &&
              snap.positionMs > 0;
        }, reason: 'real APE playback starts and position advances');
        var snap = rust_audio.audioSnapshot();
        expect(snap.sourceRate, 44100);
        expect(snap.sourceChannels, 2);
        expect(snap.durationMs, inInclusiveRange(1400, 1600));
        expect(snap.streamErrors, 0);
        expect(snap.error, isEmpty);
        expect((snap.gain - 0.05).abs(), lessThan(0.001));
        expect(playback.playing, isTrue);
        await _waitForRecent(tester, store, <String>[
          apeTrack.id,
        ], reason: 'APE play is recorded in recent_plays');

        // Next queue entry is the Opus fixture: a fresh engine session through
        // the real controller/backend, decoded by the FFmpeg sidecar.
        await playback.next();
        await _waitFor(
          tester,
          () {
            final snap = rust_audio.audioSnapshot();
            return playback.playing &&
                playback.currentTrack?.id == opusTrack.id &&
                snap.state == 'playing' &&
                snap.trackPath.endsWith('tone_48000_stereo.opus') &&
                snap.positionMs > 0;
          },
          reason: 'real Opus playback starts after Next and position advances',
        );
        snap = rust_audio.audioSnapshot();
        expect(snap.sourceRate, 48000);
        expect(snap.sourceChannels, 2);
        expect(snap.durationMs, inInclusiveRange(1400, 1700));
        expect(snap.streamErrors, 0);
        expect(snap.error, isEmpty);
        expect((snap.gain - 0.05).abs(), lessThan(0.001));
        expect(playback.currentTrack?.title, 'tone_48000_stereo');
        await _waitForRecent(tester, store, <String>[
          opusTrack.id,
          apeTrack.id,
        ], reason: 'Opus play is recorded in recent_plays');

        // Stop promptly after confirming playback/progress (1.5 s fixtures).
        playback.dispose();
        controller = null;
        await rust_audio.audioStop();
        await tester.pump(const Duration(milliseconds: 150));
        final stopped = rust_audio.audioSnapshot();
        expect(stopped.state, 'idle');
        expect(stopped.positionMs, 0);
      } finally {
        controller?.dispose();
        await rust_audio.audioStop();
        await tester.pump(const Duration(milliseconds: 150));
        await store?.close();
        if (temp.existsSync()) {
          await temp.delete(recursive: true);
        }
      }
    },
    skip: sidecar == null,
  );
}
