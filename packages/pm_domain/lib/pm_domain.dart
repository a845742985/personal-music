/// Pure Dart playback queue and four-mode state machine for personal-music.
///
/// This package contains no Flutter, I/O or persistence code. It models the PC
/// queue order, the four mutually exclusive playback modes and the shuffle
/// arrangement as an in-memory state machine.
library;

export 'src/playback_mode.dart';
export 'src/queue_move.dart';
export 'src/queue_state_machine.dart';
