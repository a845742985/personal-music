//! Headless harness for the S0-04 audio engine: play files in a loop for N seconds
//! and print the final snapshot. Used for short verification and the 30-minute soak.
//!
//! Usage: cargo run --example engine_soak -- <seconds> <file> [file ...]

use std::path::PathBuf;
use std::thread;
use std::time::{Duration, Instant};

use pm_audio::engine::AudioEngine;

fn main() {
    let mut args = std::env::args().skip(1);
    let seconds: u64 = args
        .next()
        .and_then(|value| value.parse().ok())
        .unwrap_or(12);
    let paths: Vec<PathBuf> = args.map(PathBuf::from).collect();
    if paths.is_empty() {
        eprintln!("usage: engine_soak <seconds> <file> [file ...]");
        std::process::exit(2);
    }
    // Quiet gain for a long unattended soak: do not disturb the person using the PC.
    let engine = AudioEngine::start_with_gain(0.01);
    if let Err(message) = engine.play(paths, None, true) {
        eprintln!("engine play failed: {message}");
        std::process::exit(1);
    }
    let started = Instant::now();
    let mut next_log = Duration::from_secs(5);
    let mut last_state = String::new();
    loop {
        thread::sleep(Duration::from_millis(500));
        let snapshot = engine.snapshot();
        let elapsed = started.elapsed();
        if snapshot.state != last_state {
            eprintln!(
                "[engine_soak] t={:?} state={} track={}/{} name={} pos_ms={:.1} rate={} fmt={} rebuilds={} opens={} reuses={} errors={}",
                elapsed,
                snapshot.state,
                snapshot.track_index,
                snapshot.track_count,
                snapshot.track_name,
                snapshot.position_ms,
                snapshot.stream_rate,
                snapshot.output_format,
                snapshot.rebuild_count,
                snapshot.stream_open_count,
                snapshot.stream_reuse_count,
                snapshot.stream_errors,
            );
            last_state = snapshot.state.clone();
        }
        if elapsed >= Duration::from_secs(seconds) {
            if let Err(message) = engine.stop() {
                eprintln!("engine stop failed: {message}");
                std::process::exit(1);
            }
            let final_snap = engine.snapshot();
            eprintln!(
                "[engine_soak] DONE elapsed_s={:.1} state={} track_count={} rebuilds={} opens={} reuses={} stream_errors={} error={:?}",
                elapsed.as_secs_f64(),
                final_snap.state,
                final_snap.track_count,
                snapshot.rebuild_count,
                snapshot.stream_open_count,
                snapshot.stream_reuse_count,
                snapshot.stream_errors,
                snapshot.error,
            );
            if snapshot.error.is_empty() {
                std::process::exit(0);
            } else {
                std::process::exit(1);
            }
        }
        if elapsed >= next_log {
            eprintln!(
                "[engine_soak] t={:.1}s track={}/{} pos_ms={:.1} rebuilds={} reuses={} stream_errors={}",
                elapsed.as_secs_f64(),
                snapshot.track_index,
                snapshot.track_count,
                snapshot.position_ms,
                snapshot.rebuild_count,
                snapshot.stream_reuse_count,
                snapshot.stream_errors,
            );
            next_log += Duration::from_secs(5);
        }
        if snapshot.state == "error" {
            eprintln!("engine error: {}", snapshot.error);
            std::process::exit(1);
        }
    }
}
