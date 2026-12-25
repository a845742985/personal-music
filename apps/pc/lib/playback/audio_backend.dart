import 'package:personal_music_pc/src/rust/api/audio.dart' as rust_audio;

/// Immutable view of the audio engine used by the playback controller.
///
/// The engine only ever plays the single file the controller hands it; the
/// user-facing queue and the four play modes live in Dart and persist in
/// pc_core. This seam keeps UI/controller tests deterministic with a fake
/// engine and isolates the FRB generated API from the rest of the app.
class PlaybackAudioSnapshot {
  const PlaybackAudioSnapshot({
    required this.state,
    required this.trackPath,
    required this.trackName,
    required this.positionMs,
    required this.durationMs,
    required this.error,
    required this.gain,
    this.deviceName = '',
    this.outputFormat = '',
  });

  /// 'idle' | 'loading' | 'playing' | 'paused' | 'ended' | 'error'.
  final String state;
  final String trackPath;
  final String trackName;
  final int positionMs;
  final int durationMs;
  final String error;
  final double gain;
  final String deviceName;
  final String outputFormat;
}

/// Thin platform seam around the Rust audio engine.
abstract interface class AudioBackend {
  /// Plays one file on [device] (a Rust selector accepted by `audio_play`);
  /// null follows the current default output at stream-open time.
  Future<void> play(String absolutePath, {String? device});
  Future<void> togglePause();
  Future<void> seekMs(int ms);
  Future<void> stop();
  Future<void> setGain(double gain);

  /// Applies the shared EQ chain without reopening or restarting the current
  /// stream. [bandGains] has exactly 10 values (31.25 Hz..16 kHz) and
  /// [preampDb] the already-resolved preamp; validation stays in the backend.
  Future<void> setEq({
    required bool enabled,
    required List<double> bandGains,
    required double preampDb,
  });
  PlaybackAudioSnapshot snapshot();
}

/// Production backend: one FRB call per operation, cheap synchronous snapshot
/// for the controller's poll timer.
class FrbAudioBackend implements AudioBackend {
  const FrbAudioBackend();

  @override
  Future<void> play(String absolutePath, {String? device}) => rust_audio
      .audioPlay(paths: <String>[absolutePath], device: device, looping: false);

  @override
  Future<void> togglePause() => rust_audio.audioTogglePause();

  @override
  Future<void> seekMs(int ms) => rust_audio.audioSeekMs(ms: ms.toDouble());

  @override
  Future<void> stop() => rust_audio.audioStop();

  @override
  Future<void> setGain(double gain) => rust_audio.audioSetGain(gain: gain);

  @override
  Future<void> setEq({
    required bool enabled,
    required List<double> bandGains,
    required double preampDb,
  }) => rust_audio.audioSetEq(
    enabled: enabled,
    bandGains: bandGains,
    preampDb: preampDb,
  );

  @override
  PlaybackAudioSnapshot snapshot() {
    final snapshot = rust_audio.audioSnapshot();
    return PlaybackAudioSnapshot(
      state: snapshot.state,
      trackPath: snapshot.trackPath,
      trackName: snapshot.trackName,
      positionMs: snapshot.positionMs.round(),
      durationMs: snapshot.durationMs.round(),
      error: snapshot.error,
      gain: snapshot.gain,
      deviceName: snapshot.deviceName,
      outputFormat: snapshot.outputFormat,
    );
  }
}
