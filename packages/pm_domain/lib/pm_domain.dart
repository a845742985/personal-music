/// Pure Dart playback queue, four-mode state machine and shared M1 EQ DSP
/// specification for personal-music.
///
/// This package contains no Flutter, I/O or persistence code. It models the PC
/// queue order, the four mutually exclusive playback modes, the shuffle
/// arrangement as an in-memory state machine, and the frozen spec v1
/// equalizer (10-band RBJ peaking EQ, preamp, presets, bypass) shared with the
/// Rust audio processor (implemented) and the planned Kotlin processor (S3).
library;

export 'src/dsp/eq_dsp.dart';
export 'src/playback_mode.dart';
export 'src/queue_move.dart';
export 'src/queue_state_machine.dart';
