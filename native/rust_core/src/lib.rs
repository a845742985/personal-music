//! S0-04 minimal audio probe for personal-music.
//!
//! Pipeline: Symphonia decode (MP3 / FLAC / WAV) -> interleaved f32 PCM -> shared
//! 10-band EQ + preamp (bypassable) -> linear gain with hard clipping protection ->
//! cpal WASAPI shared output, opened at the source sample rate. Streams are rebuilt
//! when the (sample rate, channels, output format) key changes; there is no
//! application-level resampling.
//!
//! This is the product `rust_core` audio engine used through FRB by the PC app;
//! it has no embedded Flutter integration of its own.

pub mod app;
pub mod cli;
pub mod decode;
pub mod dsp;
pub mod endpoints;
pub mod engine;
pub mod logging;
pub mod metadata;
pub mod output;
pub mod playback;
