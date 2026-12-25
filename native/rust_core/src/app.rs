//! Engine behind the `devices`, `probe` and `play` subcommands.

use std::io::BufRead;
use std::sync::mpsc::{self, Receiver, RecvTimeoutError};
use std::sync::{Arc, Mutex, MutexGuard};
use std::thread;
use std::time::{Duration, Instant};

use cpal::Stream;
use cpal::traits::StreamTrait;
use serde_json::{Value, json};

use crate::cli::{Cli, HELP, OutputWatchOptions, PlayOptions};
use crate::decode::{DecodedTrack, decode_file};
use crate::endpoints::output_snapshot;
use crate::logging::{display_name, event, round};
use crate::output::{DeviceSummary, list_output_devices, open_output_stream, select_output_device};
use crate::playback::{
    Command, OutputFormat, Queue, RenderState, ScriptAction, ScriptedDemo, StreamPlan,
    frames_to_ms, parse_command, plan_stream, validate_gain,
};

const CONTROL_POLL_MS: u64 = 3;

/// Run the parsed CLI and return the process exit code.
pub fn run(cli: Cli) -> i32 {
    match cli {
        Cli::Help => {
            print!("{HELP}");
            0
        }
        Cli::Devices => run_devices(),
        Cli::Outputs => run_outputs(),
        Cli::OutputWatch(options) => run_output_watch(&options),
        Cli::Probe { files } => run_probe(&files),
        Cli::Play(options) => run_play(options),
    }
}

/// `devices`: list WASAPI output devices as JSON Lines.
fn run_devices() -> i32 {
    match list_output_devices() {
        Ok(devices) => {
            let default_output = devices
                .iter()
                .find(|device| device.is_default)
                .map(|device| device.name.clone());
            let default_index = devices
                .iter()
                .find(|device| device.is_default)
                .map(|device| device.index);
            event(
                "devices",
                json!({
                    "host": "WASAPI (cpal default host, shared mode)",
                    "output_device_count": devices.len(),
                    "default_output_index": default_index,
                    "default_output": default_output,
                }),
            );
            for device in &devices {
                event("device", device.to_json());
            }
            if devices.is_empty() {
                event(
                    "warning",
                    json!({"message": "no WASAPI output device was enumerated; play cannot open a stream on this machine"}),
                );
            }
            0
        }
        Err(err) => {
            event("fatal", json!({"error": format!("{err:#}")}));
            1
        }
    }
}

/// `outputs`: one real-time COM output snapshot as a single JSON line.
///
/// Exits 0 when both enumeration and the notification listener are healthy
/// (`error` empty), 1 when the snapshot carries an error.
fn run_outputs() -> i32 {
    let snapshot = output_snapshot();
    match serde_json::to_string(&snapshot.to_json()) {
        Ok(line) => println!("{line}"),
        Err(err) => {
            eprintln!("error: failed to serialize output snapshot: {err}");
            return 1;
        }
    }
    if snapshot.error.is_empty() { 0 } else { 1 }
}

/// `output-watch`: poll snapshots for `--seconds`, emitting a JSON line whenever
/// the snapshot (revision, endpoints, default or listener state) changes.
fn run_output_watch(options: &OutputWatchOptions) -> i32 {
    const POLL_MS: u64 = 100;
    let started = Instant::now();
    let mut snapshot = output_snapshot();
    let mut changes = 0usize;
    event(
        "outputs_watch_start",
        json!({
            "seconds": round(options.seconds, 3),
            "poll_ms": POLL_MS,
            "revision": snapshot.revision,
            "listener_active": snapshot.listener_active,
            "endpoint_count": snapshot.endpoints.len(),
            "default_id": snapshot.default_id,
            "error": snapshot.error,
        }),
    );
    event("outputs", snapshot.to_json());
    loop {
        let elapsed = started.elapsed().as_secs_f64();
        if elapsed >= options.seconds {
            break;
        }
        let remaining_ms = ((options.seconds - elapsed) * 1000.0).ceil() as u64;
        thread::sleep(Duration::from_millis(POLL_MS.min(remaining_ms.max(1))));
        let next = output_snapshot();
        if next != snapshot {
            changes += 1;
            event("outputs", next.to_json());
            snapshot = next;
        }
    }
    event(
        "outputs_watch_summary",
        json!({
            "seconds": round(options.seconds, 3),
            "elapsed_ms": round(started.elapsed().as_secs_f64() * 1000.0, 1),
            "changes": changes,
            "revision": snapshot.revision,
            "listener_active": snapshot.listener_active,
            "endpoint_count": snapshot.endpoints.len(),
            "default_id": snapshot.default_id,
            "error": snapshot.error,
        }),
    );
    0
}

/// `probe`: decode files and report source format, frame count and duration.
fn run_probe(files: &[std::path::PathBuf]) -> i32 {
    let mut failures = 0usize;
    for path in files {
        let file = display_name(path);
        match decode_file(path) {
            Ok(track) => {
                event(
                    "probe",
                    json!({
                        "ok": true,
                        "file": file,
                        "sample_rate": track.sample_rate,
                        "channels": track.channels,
                        "frames": track.frames(),
                        "samples": track.samples.len(),
                        "duration_ms": round(track.duration_ms(), 3),
                        "skipped_packets": track.skipped_packets,
                        "decode_ms": round(track.decode_ms, 3),
                        "peak": round(track.samples.iter().fold(0.0f32, |m, v| m.max(v.abs())) as f64, 4),
                    }),
                );
            }
            Err(err) => {
                failures += 1;
                event(
                    "probe",
                    json!({"ok": false, "file": file, "error": format!("{err:#}")}),
                );
            }
        }
    }
    if failures > 0 { 1 } else { 0 }
}

fn lock_state(state: &Arc<Mutex<RenderState>>) -> MutexGuard<'_, RenderState> {
    state
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// Stream identity: a new stream is built whenever any of these changes.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct StreamKey {
    pub(crate) sample_rate: u32,
    pub(crate) channels: u16,
    pub(crate) format: OutputFormat,
}

pub(crate) struct ActiveStream {
    pub(crate) stream: Stream,
    pub(crate) key: StreamKey,
}

pub(crate) struct LoadedTrack {
    /// File name only (never the directory) for logs.
    pub(crate) file: String,
    pub(crate) track: DecodedTrack,
}

pub(crate) struct Player {
    pub(crate) device: cpal::Device,
    pub(crate) device_summary: DeviceSummary,
    pub(crate) requested_format: Option<OutputFormat>,
    pub(crate) gain: f32,
    pub(crate) looping: bool,
    pub(crate) state: Arc<Mutex<RenderState>>,
    pub(crate) stream_errors: Arc<Mutex<Vec<String>>>,
    pub(crate) stream: Option<ActiveStream>,
    /// Number of stream rebuilds after the initial stream was opened.
    pub(crate) rebuilds: u32,
    /// Number of streams built in total (initial open + rebuilds).
    pub(crate) builds: u32,
    /// Number of times the existing stream was reused for the next track.
    pub(crate) reuses: u32,
    pub(crate) total_rebuild_gap_ms: f64,
    pub(crate) total_rebuild_build_ms: f64,
    pub(crate) total_reuse_gap_ms: f64,
    pub(crate) stream_error_count: u64,
    pub(crate) tracks: Vec<LoadedTrack>,
    pub(crate) started_tracks: u32,
    pub(crate) start_failures: u32,
}

impl Player {
    /// Try to start the track at `start_idx`. On failure, log it and try the next
    /// track in queue order. At most `tracks.len()` attempts are made, so a
    /// looping queue whose tracks all fail still terminates.
    pub(crate) fn start_from(&mut self, start_idx: usize, reason: &str, queue: &mut Queue) -> bool {
        let mut index = start_idx;
        let attempts = self.tracks.len().max(1);
        for _ in 0..attempts {
            match self.start_track(index, reason) {
                Ok(()) => {
                    self.started_tracks += 1;
                    return true;
                }
                Err(err) => {
                    self.start_failures += 1;
                    event(
                        "track_start_failed",
                        json!({
                            "index": index + 1,
                            "count": self.tracks.len(),
                            "file": self.tracks[index].file,
                            "reason": reason,
                            "error": err,
                        }),
                    );
                    match queue.peek_next() {
                        Some(next) => {
                            if !queue.advance(next) {
                                break;
                            }
                            index = next;
                        }
                        None => break,
                    }
                }
            }
        }
        false
    }

    /// Start `tracks[index]`: plan the stream from the source format, install the
    /// selected track in the render state, rebuild the cpal stream if the
    /// (rate, channels, format) key changed (otherwise reuse it) and unmute.
    fn start_track(&mut self, index: usize, reason: &str) -> Result<(), String> {
        let switch_start = Instant::now();
        // Silence whatever is currently playing before doing anything else: an old
        // stream that is still alive during a rebuild can only output silence.
        lock_state(&self.state).muted = true;

        let (file, samples, source_rate, source_channels, total_frames, duration_ms) = {
            let track = &self.tracks[index].track;
            (
                self.tracks[index].file.clone(),
                track.samples.clone(),
                track.sample_rate,
                track.channels,
                track.frames(),
                track.duration_ms(),
            )
        };

        let default_channels = self
            .device_summary
            .default_channels
            .unwrap_or(source_channels);
        let plan: StreamPlan = plan_stream(
            &self.device_summary.ranges,
            source_rate,
            source_channels,
            default_channels,
            self.requested_format,
        )?;
        let key = StreamKey {
            sample_rate: plan.sample_rate,
            channels: plan.channels,
            format: plan.format,
        };

        {
            let mut state = lock_state(&self.state);
            state.gain = self.gain;
            state.load_track(samples, source_rate, source_channels, plan.channels);
        }

        let need_rebuild = match self.stream.as_ref() {
            Some(active) => active.key != key,
            None => true,
        };
        let previous_key = self.stream.as_ref().map(|active| active.key);

        if need_rebuild {
            let build_start = Instant::now();
            let new_stream = open_output_stream(
                &self.device,
                self.state.clone(),
                &plan,
                self.stream_errors.clone(),
            )?;
            let build_ms = build_start.elapsed().as_secs_f64() * 1000.0;
            self.builds += 1;

            let play_start = Instant::now();
            new_stream.play().map_err(|err| {
                format!(
                    "cpal Stream::play failed for {} Hz, {} ch, format {}: {err}",
                    plan.sample_rate,
                    plan.channels,
                    plan.format.as_str()
                )
            })?;
            let play_ms = play_start.elapsed().as_secs_f64() * 1000.0;

            // Swap: the new stream is already playing (and muted). Dropping the old
            // stream before unmuting guarantees no double render, at the cost of the
            // old stream's silence during the drop.
            let old = self.stream.take();
            let mut drop_ms = 0.0f64;
            if let Some(old) = old {
                let drop_start = Instant::now();
                drop(old.stream);
                drop_ms = drop_start.elapsed().as_secs_f64() * 1000.0;
                self.rebuilds += 1;
            }
            self.stream = Some(ActiveStream {
                stream: new_stream,
                key,
            });
            lock_state(&self.state).muted = false;
            let gap_ms = switch_start.elapsed().as_secs_f64() * 1000.0;

            match previous_key {
                None => event(
                    "stream_opened",
                    json!({
                        "reason": reason,
                        "device": self.device_summary.name,
                        "sample_rate": plan.sample_rate,
                        "channels": plan.channels,
                        "format": plan.format.as_str(),
                        "channel_mode": plan.channel_mode.as_str(),
                        "used_device_default_channels": plan.used_device_default_channels,
                        "build_ms": round(build_ms, 3),
                        "play_ms": round(play_ms, 3),
                        "gap_ms": round(gap_ms, 3),
                    }),
                ),
                Some(from) => {
                    self.total_rebuild_gap_ms += gap_ms;
                    self.total_rebuild_build_ms += build_ms;
                    event(
                        "stream_rebuilt",
                        json!({
                            "reason": reason,
                            "from_rate": from.sample_rate,
                            "to_rate": plan.sample_rate,
                            "from_channels": from.channels,
                            "to_channels": plan.channels,
                            "from_format": from.format.as_str(),
                            "to_format": plan.format.as_str(),
                            "channel_mode": plan.channel_mode.as_str(),
                            "used_device_default_channels": plan.used_device_default_channels,
                            "build_ms": round(build_ms, 3),
                            "play_ms": round(play_ms, 3),
                            "drop_old_ms": round(drop_ms, 3),
                            "gap_ms": round(gap_ms, 3),
                            "rebuild_count": self.rebuilds,
                            "total_rebuild_gap_ms": round(self.total_rebuild_gap_ms, 3),
                        }),
                    );
                }
            }
        } else {
            // Same (rate, channels, format): reuse the running stream. play() is
            // needed when the stream was paused through the device API by `pause`.
            let play_result = match self.stream.as_ref() {
                Some(active) => active
                    .stream
                    .play()
                    .map_err(|err| format!("cpal Stream::play failed on reuse: {err}")),
                None => Err("no active stream to reuse".to_string()),
            };
            play_result?;
            lock_state(&self.state).muted = false;
            self.reuses += 1;
            let gap_ms = switch_start.elapsed().as_secs_f64() * 1000.0;
            self.total_reuse_gap_ms += gap_ms;
            event(
                "stream_reused",
                json!({
                    "reason": reason,
                    "sample_rate": key.sample_rate,
                    "channels": key.channels,
                    "format": key.format.as_str(),
                    "gap_ms": round(gap_ms, 3),
                }),
            );
        }

        event(
            "track_start",
            json!({
                "index": index + 1,
                "count": self.tracks.len(),
                "file": file,
                "reason": reason,
                "source_rate": source_rate,
                "source_channels": source_channels,
                "frames": total_frames,
                "duration_ms": round(duration_ms, 3),
                "stream_rate": plan.sample_rate,
                "stream_channels": plan.channels,
                "stream_format": plan.format.as_str(),
                "channel_mode": plan.channel_mode.as_str(),
                "gain": round(self.gain as f64, 6),
                "looping": self.looping,
            }),
        );
        Ok(())
    }

    /// Collect and log cpal stream errors queued by the audio callback.
    pub(crate) fn drain_stream_errors(&mut self) -> usize {
        let drained: Vec<String> = {
            let mut guard = self
                .stream_errors
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            std::mem::take(&mut *guard)
        };
        let mut count = 0usize;
        for message in drained {
            count += 1;
            self.stream_error_count += 1;
            event(
                "stream_error",
                json!({"message": message, "count": self.stream_error_count}),
            );
        }
        count
    }

    /// Handle one stdin command. Returns `Some(stop_reason)` when playback should stop.
    fn handle_command(&mut self, command: Command, queue: &mut Queue) -> Option<&'static str> {
        match command {
            Command::Pause => {
                let (was_paused, position, rate) = {
                    let mut state = lock_state(&self.state);
                    let was_paused = state.paused;
                    state.paused = true;
                    (was_paused, state.position, state.sample_rate)
                };
                let stream_result = match self.stream.as_ref() {
                    Some(active) => active
                        .stream
                        .pause()
                        .map_err(|err| format!("{:?}: {err}", err.kind())),
                    None => Err("no active stream".to_string()),
                };
                event(
                    "control",
                    json!({
                        "action": "pause",
                        "already_paused": was_paused,
                        "position_frames": position,
                        "position_ms": round(frames_to_ms(position, rate), 3),
                        "stream_pause": if stream_result.is_ok() { "ok" } else { "error" },
                        "stream_error": stream_result.err(),
                    }),
                );
                None
            }
            Command::Resume => {
                let (was_paused, position, rate) = {
                    let mut state = lock_state(&self.state);
                    let was_paused = state.paused;
                    state.paused = false;
                    (was_paused, state.position, state.sample_rate)
                };
                let stream_result = match self.stream.as_ref() {
                    Some(active) => active
                        .stream
                        .play()
                        .map_err(|err| format!("{:?}: {err}", err.kind())),
                    None => Err("no active stream".to_string()),
                };
                event(
                    "control",
                    json!({
                        "action": "resume",
                        "was_paused": was_paused,
                        "position_frames": position,
                        "position_ms": round(frames_to_ms(position, rate), 3),
                        "stream_play": if stream_result.is_ok() { "ok" } else { "error" },
                        "stream_error": stream_result.err(),
                    }),
                );
                None
            }
            Command::Seek(seconds) => {
                let result = {
                    let mut state = lock_state(&self.state);
                    let outcome = state.seek_to_seconds(seconds);
                    outcome.map(|outcome| (outcome, state.position_ms(), state.finished))
                };
                match result {
                    Ok((outcome, position_ms, at_end)) => event(
                        "control",
                        json!({
                            "action": "seek",
                            "requested_seconds": round(seconds, 6),
                            "requested_frame": outcome.requested_frame,
                            "applied_frame": outcome.frame,
                            "position_ms": round(position_ms, 3),
                            "clamped": outcome.clamped,
                            "at_end": at_end,
                        }),
                    ),
                    Err(err) => event(
                        "command_rejected",
                        json!({"action": "seek", "requested_seconds": round(seconds, 6), "error": err}),
                    ),
                }
                None
            }
            Command::Next => match queue.peek_next() {
                Some(next) => {
                    queue.advance(next);
                    event(
                        "control",
                        json!({"action": "next", "to_index": next + 1, "file": self.tracks[next].file}),
                    );
                    if self.start_from(next, "next_command", queue) {
                        None
                    } else {
                        Some("all_remaining_tracks_failed")
                    }
                }
                None => {
                    event(
                        "control",
                        json!({"action": "next", "to_index": Value::Null, "note": "last track and not looping"}),
                    );
                    Some("next_at_end")
                }
            },
            Command::Status => {
                let (
                    paused,
                    finished,
                    position,
                    rate,
                    total,
                    track_played,
                    session_played,
                    clipped,
                    peak,
                ) = {
                    let state = lock_state(&self.state);
                    (
                        state.paused,
                        state.finished,
                        state.position,
                        state.sample_rate,
                        state.total_frames,
                        state.track_played_frames,
                        state.session_played_frames,
                        state.clipped_samples,
                        state.peak_abs,
                    )
                };
                let index = queue.index();
                event(
                    "control",
                    json!({
                        "action": "status",
                        "track_index": index + 1,
                        "track_count": self.tracks.len(),
                        "file": self.tracks[index].file,
                        "paused": paused,
                        "finished": finished,
                        "position_frames": position,
                        "position_ms": round(frames_to_ms(position, rate), 3),
                        "duration_ms": round(frames_to_ms(total, rate), 3),
                        "track_played_frames": track_played,
                        "session_played_frames": session_played,
                        "rebuild_count": self.rebuilds,
                        "stream_open_count": self.builds,
                        "stream_reuse_count": self.reuses,
                        "clipped_samples": clipped,
                        "peak_abs": round(peak as f64, 4),
                    }),
                );
                None
            }
            Command::Quit => {
                event("control", json!({"action": "quit"}));
                Some("quit")
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn summary(
        &self,
        stop_reason: &str,
        decode_failures: usize,
        tracks_requested: usize,
        exit_code: i32,
        current_track: Option<usize>,
        script_completed: Option<bool>,
    ) -> Value {
        let (position, rate, total, track_played, session_played, clipped, peak) = {
            let state = lock_state(&self.state);
            (
                state.position,
                state.sample_rate,
                state.total_frames,
                state.track_played_frames,
                state.session_played_frames,
                state.clipped_samples,
                state.peak_abs,
            )
        };
        let current_file = current_track.map(|index| self.tracks[index].file.clone());
        json!({
            "stop_reason": stop_reason,
            "exit_code": exit_code,
            "tracks_requested": tracks_requested,
            "tracks_decoded": self.tracks.len(),
            "decode_failures": decode_failures,
            "tracks_started": self.started_tracks,
            "track_start_failures": self.start_failures,
            "rebuild_count": self.rebuilds,
            "stream_open_count": self.builds,
            "stream_reuse_count": self.reuses,
            "total_rebuild_gap_ms": round(self.total_rebuild_gap_ms, 3),
            "total_rebuild_build_ms": round(self.total_rebuild_build_ms, 3),
            "total_stream_reuse_gap_ms": round(self.total_reuse_gap_ms, 3),
            "frames_rendered_session": session_played,
            "frames_rendered_current_track": track_played,
            "current_track_index": current_track.map(|index| index + 1),
            "current_track_file": current_file,
            "final_position_frames": position,
            "final_position_ms": round(frames_to_ms(position, rate), 3),
            "final_track_duration_ms": round(frames_to_ms(total, rate), 3),
            "clipped_samples": clipped,
            "peak_abs": round(peak as f64, 4),
            "stream_errors": self.stream_error_count,
            "script_completed": script_completed,
        })
    }
}

/// Read stdin lines on a background thread so the control loop keeps polling playback.
fn spawn_stdin_reader() -> Receiver<String> {
    let (sender, receiver) = mpsc::channel::<String>();
    thread::spawn(move || {
        let stdin = std::io::stdin();
        let mut locked = stdin.lock();
        loop {
            let mut line = String::new();
            match locked.read_line(&mut line) {
                Ok(0) => break,
                Ok(_) => {
                    if sender.send(line).is_err() {
                        break;
                    }
                }
                Err(_) => break,
            }
        }
    });
    receiver
}

/// `play`: decode the files, open WASAPI shared output at each track's source rate
/// and advance through the queue, rebuilding the stream whenever the stream key
/// (rate, channels, output format) changes.
fn run_play(options: PlayOptions) -> i32 {
    let gain = match validate_gain(options.gain) {
        Ok(value) => value,
        Err(err) => {
            event("fatal", json!({"error": format!("--gain: {err}")}));
            return 2;
        }
    };

    // 1. Decode everything up front (S0 fixtures are short). Failures are logged and
    //    counted; remaining files still play.
    let mut tracks: Vec<LoadedTrack> = Vec::new();
    let mut decode_failures = 0usize;
    for path in &options.files {
        let file = display_name(path);
        match decode_file(path) {
            Ok(track) => {
                event(
                    "track_decoded",
                    json!({
                        "file": file,
                        "source_rate": track.sample_rate,
                        "source_channels": track.channels,
                        "frames": track.frames(),
                        "duration_ms": round(track.duration_ms(), 3),
                        "skipped_packets": track.skipped_packets,
                        "decode_ms": round(track.decode_ms, 3),
                    }),
                );
                tracks.push(LoadedTrack { file, track });
            }
            Err(err) => {
                decode_failures += 1;
                event(
                    "track_decode_failed",
                    json!({"file": file, "error": format!("{err:#}")}),
                );
            }
        }
    }
    let tracks_requested = options.files.len();
    if tracks.is_empty() {
        event(
            "fatal",
            json!({
                "error": "no track could be decoded; nothing to play",
                "tracks_requested": tracks_requested,
                "decode_failures": decode_failures,
            }),
        );
        return 1;
    }

    // 2. Select the output device (default unless --device was given).
    let selected = match select_output_device(options.device.as_deref()) {
        Ok(selected) => selected,
        Err(err) => {
            event("fatal", json!({"error": format!("{err:#}")}));
            return 1;
        }
    };
    let device = selected.device;
    let device_summary = selected.summary;
    event(
        "device_selected",
        json!({
            "name": device_summary.name,
            "index": device_summary.index,
            "is_default": device_summary.is_default,
            "id": device_summary.id,
            "default_sample_rate": device_summary.default_sample_rate,
            "default_channels": device_summary.default_channels,
            "default_format": device_summary.default_format,
            "mode": "WASAPI shared (cpal default host)",
            "requested_format": options.format.map(|format| format.as_str()),
            "requested_device": options.device,
        }),
    );

    let state = Arc::new(Mutex::new(RenderState::new(gain)));
    let stream_errors: Arc<Mutex<Vec<String>>> = Arc::new(Mutex::new(Vec::new()));
    let mut player = Player {
        device,
        device_summary,
        requested_format: options.format,
        gain,
        looping: options.looping,
        state: state.clone(),
        stream_errors,
        stream: None,
        rebuilds: 0,
        builds: 0,
        reuses: 0,
        total_rebuild_gap_ms: 0.0,
        total_rebuild_build_ms: 0.0,
        total_reuse_gap_ms: 0.0,
        stream_error_count: 0,
        tracks,
        started_tracks: 0,
        start_failures: 0,
    };

    let mut queue = match Queue::new(player.tracks.len(), options.looping) {
        Some(queue) => queue,
        None => unreachable!("tracks is non-empty"),
    };

    // 3. Open the first stream and start playing.
    if !player.start_from(0, "initial", &mut queue) {
        let _ = player.drain_stream_errors();
        let exit_code = 1;
        let summary = player.summary(
            "no_track_started",
            decode_failures,
            tracks_requested,
            exit_code,
            None,
            None,
        );
        event("summary", summary);
        return exit_code;
    }

    let play_start = Instant::now();

    let mut scripted = if options.scripted {
        let track = &player.tracks[queue.index()].track;
        let demo = ScriptedDemo::for_track(track.frames(), track.sample_rate);
        event(
            "script_plan",
            json!({
                "sequence": ["pause", "seek", "resume"],
                "track_index": queue.index() + 1,
                "file": player.tracks[queue.index()].file,
                "trigger_frame": demo.start_frame,
                "trigger_ms": round(frames_to_ms(demo.start_frame, track.sample_rate), 3),
                "seek_frame": demo.seek_frame,
                "seek_seconds": round(demo.seek_seconds, 6),
                "pause_hold_ms": 250,
                "post_seek_hold_ms": 150,
            }),
        );
        Some(demo)
    } else {
        None
    };
    let mut script_finished_logged = false;

    let mut receiver = if options.scripted {
        None
    } else {
        Some(spawn_stdin_reader())
    };
    if receiver.is_some() {
        event(
            "stdin_ready",
            json!({
                "commands": ["pause", "resume", "seek <seconds>", "next", "quit", "status"],
                "note": "one command per line; EOF leaves playback running until the queue ends or --seconds elapses",
            }),
        );
    }

    // 4. Control loop: scripted demo, stdin commands, natural track ends, time limit.
    let stop_reason: &'static str;
    loop {
        let _ = player.drain_stream_errors();

        if let Some(limit) = options.seconds {
            if play_start.elapsed().as_secs_f64() >= limit {
                stop_reason = "seconds_limit";
                break;
            }
        }

        if let Some(demo) = scripted.as_mut() {
            let now = play_start.elapsed();
            let (track_index, position, paused, finished, total_frames, rate) = {
                let state = lock_state(&state);
                (
                    queue.index(),
                    state.position,
                    state.paused,
                    state.finished,
                    state.total_frames,
                    state.sample_rate,
                )
            };
            if let Some(action) = demo.tick(
                now,
                track_index,
                position,
                paused,
                finished,
                total_frames,
                rate,
            ) {
                match action {
                    ScriptAction::Pause => {
                        lock_state(&state).paused = true;
                        let result = match player.stream.as_ref() {
                            Some(active) => active.stream.pause().map_err(|err| err.to_string()),
                            None => Err("no active stream".to_string()),
                        };
                        event(
                            "script_step",
                            json!({
                                "step": "pause",
                                "position_frames": position,
                                "position_ms": round(frames_to_ms(position, rate), 3),
                                "stream_pause": if result.is_ok() { "ok" } else { "error" },
                                "stream_error": result.err(),
                            }),
                        );
                    }
                    ScriptAction::Seek(seconds) => {
                        let result = {
                            let mut state = lock_state(&state);
                            let outcome = state.seek_to_seconds(seconds);
                            outcome.map(|outcome| (outcome, state.position_ms(), state.finished))
                        };
                        match result {
                            Ok((outcome, position_ms, at_end)) => event(
                                "script_step",
                                json!({
                                    "step": "seek",
                                    "requested_seconds": round(seconds, 6),
                                    "requested_frame": outcome.requested_frame,
                                    "applied_frame": outcome.frame,
                                    "position_ms": round(position_ms, 3),
                                    "clamped": outcome.clamped,
                                    "at_end": at_end,
                                    "paused_frames_delta": demo.paused_delta_frames,
                                }),
                            ),
                            Err(err) => event("script_step", json!({"step": "seek", "error": err})),
                        }
                    }
                    ScriptAction::Resume => {
                        let frame_after_seek = demo.frame_after_seek;
                        let expected = demo.seek_frame;
                        lock_state(&state).paused = false;
                        let result = match player.stream.as_ref() {
                            Some(active) => active.stream.play().map_err(|err| err.to_string()),
                            None => Err("no active stream".to_string()),
                        };
                        let (position_now, rate_now) = {
                            let state = lock_state(&state);
                            (state.position, state.sample_rate)
                        };
                        event(
                            "script_step",
                            json!({
                                "step": "resume",
                                "frame_after_seek": frame_after_seek,
                                "expected_seek_frame": expected,
                                "seek_position_ok": frame_after_seek == Some(expected),
                                "paused_frames_delta": demo.paused_delta_frames,
                                "position_frames": position_now,
                                "position_ms": round(frames_to_ms(position_now, rate_now), 3),
                                "stream_play": if result.is_ok() { "ok" } else { "error" },
                                "stream_error": result.err(),
                            }),
                        );
                    }
                }
            }
            if demo.is_done() && !script_finished_logged {
                script_finished_logged = true;
                match demo.skipped_reason {
                    Some(reason) => event("script_skipped", json!({"reason": reason})),
                    None => event(
                        "script_step",
                        json!({
                            "step": "done",
                            "demo_completed": true,
                            "paused_frames_delta": demo.paused_delta_frames,
                            "frame_after_seek": demo.frame_after_seek,
                            "expected_seek_frame": demo.seek_frame,
                        }),
                    ),
                }
            }
        }

        if let Some(stdin) = receiver.as_ref() {
            match stdin.recv_timeout(Duration::from_millis(5)) {
                Ok(line) => {
                    let trimmed = line.trim();
                    if !trimmed.is_empty() {
                        match parse_command(trimmed) {
                            Ok(command) => {
                                if let Some(reason) = player.handle_command(command, &mut queue) {
                                    stop_reason = reason;
                                    break;
                                }
                            }
                            Err(err) => {
                                event("command_rejected", json!({"input": trimmed, "error": err}))
                            }
                        }
                    }
                }
                Err(RecvTimeoutError::Timeout) => {}
                Err(RecvTimeoutError::Disconnected) => {
                    receiver = None;
                    event(
                        "stdin_closed",
                        json!({"note": "stdin EOF; playback continues until the queue ends or --seconds elapses"}),
                    );
                }
            }
        } else {
            thread::sleep(Duration::from_millis(CONTROL_POLL_MS));
        }

        // Natural end of the current track.
        let finished = {
            let state = lock_state(&state);
            state.finished && !state.muted && !state.paused
        };
        if finished {
            match queue.peek_next() {
                Some(next) => {
                    queue.advance(next);
                    if !player.start_from(next, "track_end", &mut queue) {
                        stop_reason = "all_remaining_tracks_failed";
                        break;
                    }
                }
                None => {
                    stop_reason = "queue_end";
                    break;
                }
            }
        }
    }

    // 5. Stop the stream, collect any last errors, then report the session summary.
    lock_state(&state).muted = true;
    player.stream = None;
    let _ = player.drain_stream_errors();
    let error_total =
        decode_failures + player.start_failures as usize + player.stream_error_count as usize;
    let exit_code = if player.started_tracks == 0 || error_total > 0 {
        1
    } else {
        0
    };
    let script_completed = scripted.as_ref().map(|demo| demo.completed());
    let summary = player.summary(
        stop_reason,
        decode_failures,
        tracks_requested,
        exit_code,
        Some(queue.index()),
        script_completed,
    );
    event("summary", summary);
    exit_code
}
