//! Minimal long-lived audio engine for the PC probe / early product path.
//!
//! It reuses the already-tested `Player` machinery from `app.rs` (S0 CLI), but
//! wraps it in a worker thread with a small command channel so Flutter can call
//! play / toggle-pause / seek / next / stop and poll a snapshot. Playback owns
//! the cpal stream; the caller never touches audio callbacks.
//!
//! Scope: S0-04 probe. Tracks are fully decoded up front and kept in memory;
//! the queue has one fixed order plus a loop flag. A later PC slice replaces
//! this with the real library/queue implementation.

use std::path::PathBuf;
use std::sync::{Arc, Mutex, MutexGuard, mpsc};
use std::thread::{self, JoinHandle};
use std::time::Duration;

use cpal::traits::StreamTrait;

use crate::app::{LoadedTrack, Player};
use crate::decode::decode_file;
use crate::dsp::EqSettings;
use crate::logging::display_name;
use crate::output::select_output_device;
use crate::playback::{OutputFormat, Queue, RenderState};

const CONTROL_POLL_MS: u64 = 3;
/// S0 probe gain: unity. Real media peaks near 1.0; hard clipping protection stays on.
const PROBE_GAIN: f32 = 1.0;
/// Upper bound of the runtime linear gain exposed by `AudioEngine::set_gain`.
/// (The CLI `--gain` option keeps its wider 0.0..=16.0 range for clipping tests.)
const RUNTIME_GAIN_MAX: f32 = 1.0;

/// Validate a runtime engine gain: finite and within 0.0..=RUNTIME_GAIN_MAX.
fn validate_runtime_gain(gain: f32) -> Result<f32, String> {
    if !gain.is_finite() || !(0.0..=RUNTIME_GAIN_MAX).contains(&gain) {
        return Err(format!(
            "gain must be a finite number within 0.0..={RUNTIME_GAIN_MAX:.1} (got {gain})"
        ));
    }
    Ok(gain)
}

/// Serializable snapshot of the engine, used by Flutter via FRB.
#[derive(Debug, Clone)]
pub struct EngineSnapshot {
    pub state: String,
    pub track_index: u32,
    pub track_count: u32,
    pub track_name: String,
    pub track_path: String,
    pub position_ms: f64,
    pub duration_ms: f64,
    pub source_rate: u32,
    pub stream_rate: u32,
    pub source_channels: u16,
    pub stream_channels: u16,
    pub output_format: String,
    pub device_name: String,
    pub paused: bool,
    pub finished: bool,
    pub looping: bool,
    /// Current engine-level linear gain (also retained while idle).
    pub gain: f32,
    /// True when the shared EQ is enabled and not flat (also retained while idle).
    pub eq_active: bool,
    pub rebuild_count: u32,
    pub stream_open_count: u32,
    pub stream_reuse_count: u32,
    pub stream_errors: u64,
    pub error: String,
}

impl EngineSnapshot {
    fn idle() -> Self {
        Self {
            state: "idle".to_string(),
            track_index: 0,
            track_count: 0,
            track_name: String::new(),
            track_path: String::new(),
            position_ms: 0.0,
            duration_ms: 0.0,
            source_rate: 0,
            stream_rate: 0,
            source_channels: 0,
            stream_channels: 0,
            output_format: String::new(),
            device_name: String::new(),
            paused: false,
            finished: false,
            looping: false,
            gain: PROBE_GAIN,
            eq_active: false,
            rebuild_count: 0,
            stream_open_count: 0,
            stream_reuse_count: 0,
            stream_errors: 0,
            error: String::new(),
        }
    }

    fn idle_with_gain(gain: f32) -> Self {
        let mut snap = Self::idle();
        snap.gain = gain;
        snap
    }

    /// Idle snapshot retaining both worker-level engine settings (gain + EQ).
    fn idle_with_engine_state(gain: f32, eq_active: bool) -> Self {
        let mut snap = Self::idle_with_gain(gain);
        snap.eq_active = eq_active;
        snap
    }
}

enum EngineCommand {
    Play {
        paths: Vec<PathBuf>,
        device: Option<String>,
        looping: bool,
        reply: mpsc::SyncSender<Result<(), String>>,
    },
    TogglePause {
        reply: mpsc::SyncSender<Result<(), String>>,
    },
    Seek {
        ms: f64,
        reply: mpsc::SyncSender<Result<(), String>>,
    },
    Next {
        reply: mpsc::SyncSender<Result<(), String>>,
    },
    Stop {
        reply: mpsc::SyncSender<Result<(), String>>,
    },
    SetGain {
        gain: f32,
        reply: mpsc::SyncSender<Result<(), String>>,
    },
    SetEq {
        enabled: bool,
        band_gains: Vec<f64>,
        preamp_db: f64,
        reply: mpsc::SyncSender<Result<(), String>>,
    },
    Shutdown,
}

/// Handle to the playback worker. All methods are safe to call from FRB/Dart
/// worker threads; they block only for the duration of one control operation.
pub struct AudioEngine {
    commands: mpsc::Sender<EngineCommand>,
    snapshot: Arc<Mutex<EngineSnapshot>>,
    worker: Option<JoinHandle<()>>,
}

impl AudioEngine {
    pub fn start() -> Self {
        Self::start_with_gain(PROBE_GAIN)
    }

    /// Start with an explicit linear gain. The product UI uses `start()` (unity);
    /// the long stability harness uses a quiet gain to avoid disturbing the host.
    /// Invalid values (non-finite or outside 0.0..=1.0) fall back to unity.
    pub fn start_with_gain(gain: f32) -> Self {
        let gain = validate_runtime_gain(gain).unwrap_or(PROBE_GAIN);
        let (commands, receiver) = mpsc::channel::<EngineCommand>();
        let snapshot = Arc::new(Mutex::new(EngineSnapshot::idle_with_gain(gain)));
        let thread_snapshot = snapshot.clone();
        let worker = thread::Builder::new()
            .name("pm-audio-engine".to_string())
            .spawn(move || engine_loop(receiver, thread_snapshot, gain, EqSettings::flat()))
            .expect("failed to spawn audio engine thread");
        Self {
            commands,
            snapshot,
            worker: Some(worker),
        }
    }

    pub fn snapshot(&self) -> EngineSnapshot {
        self.snapshot
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone()
    }

    pub fn play(
        &self,
        paths: Vec<PathBuf>,
        device: Option<String>,
        looping: bool,
    ) -> Result<(), String> {
        let (reply, response) = mpsc::sync_channel(1);
        self.commands
            .send(EngineCommand::Play {
                paths,
                device,
                looping,
                reply,
            })
            .map_err(|_| "音频引擎线程已停止".to_string())?;
        response
            .recv()
            .map_err(|_| "音频引擎未返回播放结果".to_string())?
    }

    pub fn toggle_pause(&self) -> Result<(), String> {
        self.request(|reply| EngineCommand::TogglePause { reply })
    }

    pub fn seek_ms(&self, ms: f64) -> Result<(), String> {
        self.request(|reply| EngineCommand::Seek { ms, reply })
    }

    pub fn next(&self) -> Result<(), String> {
        self.request(|reply| EngineCommand::Next { reply })
    }

    pub fn stop(&self) -> Result<(), String> {
        self.request(|reply| EngineCommand::Stop { reply })
    }

    /// Set the engine-level linear gain. Accepts finite values in 0.0..=1.0
    /// (inclusive). An active session picks the new gain up on its next audio
    /// buffer without reopening or rebuilding its stream; later `play` sessions
    /// retain it until it is changed again or the engine is dropped.
    pub fn set_gain(&self, gain: f32) -> Result<(), String> {
        let gain = validate_runtime_gain(gain)?;
        self.request(|reply| EngineCommand::SetGain { gain, reply })
    }

    /// Set the shared 10-band EQ + preamp. Validates with [`EqSettings::new`]
    /// before sending: exactly ten finite band gains within -12..=12 dB and a
    /// finite preamp within -24..=12 dB, both in 0.5 dB steps. An active session
    /// picks the settings up on its next audio buffer without reopening or
    /// rebuilding its stream; later `play` sessions retain them until changed.
    pub fn set_eq(
        &self,
        enabled: bool,
        band_gains: Vec<f64>,
        preamp_db: f64,
    ) -> Result<(), String> {
        let settings = EqSettings::new(enabled, band_gains, preamp_db)?;
        self.request(|reply| EngineCommand::SetEq {
            enabled: settings.enabled,
            band_gains: settings.band_gains.to_vec(),
            preamp_db: settings.preamp_db,
            reply,
        })
    }

    fn request(
        &self,
        make: impl FnOnce(mpsc::SyncSender<Result<(), String>>) -> EngineCommand,
    ) -> Result<(), String> {
        let (reply, response) = mpsc::sync_channel(1);
        self.commands
            .send(make(reply))
            .map_err(|_| "音频引擎线程已停止".to_string())?;
        response
            .recv()
            .map_err(|_| "音频引擎未返回结果".to_string())?
    }
}

impl Drop for AudioEngine {
    fn drop(&mut self) {
        let _ = self.commands.send(EngineCommand::Shutdown);
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }
}

struct Session {
    player: Player,
    queue: Queue,
    paths: Vec<String>,
    ended: bool,
    failed: Option<String>,
    looping: bool,
    last_format: String,
}

fn engine_loop(
    receiver: mpsc::Receiver<EngineCommand>,
    snapshot: Arc<Mutex<EngineSnapshot>>,
    mut gain: f32,
    mut eq_settings: EqSettings,
) {
    let mut session: Option<Session> = None;
    loop {
        let timeout = if session.is_some() {
            Duration::from_millis(CONTROL_POLL_MS)
        } else {
            Duration::from_millis(100)
        };
        match receiver.recv_timeout(timeout) {
            Ok(EngineCommand::Shutdown) => break,
            Ok(EngineCommand::Play {
                paths,
                device,
                looping,
                reply,
            }) => {
                // Drop any previous stream before opening a new one: WASAPI
                // shared output should not hold two streams from one probe.
                session = None;
                let eq_active = eq_settings.dsp_active();
                set_snapshot(&snapshot, |snap| {
                    *snap = EngineSnapshot::idle_with_engine_state(gain, eq_active);
                    snap.state = "loading".to_string();
                    snap.track_count = paths.len() as u32;
                    snap.looping = looping;
                });
                match build_session(paths, device, looping, gain, eq_settings.clone()) {
                    Ok(new_session) => {
                        update_snapshot(&snapshot, &new_session);
                        session = Some(new_session);
                        let _ = reply.send(Ok(()));
                    }
                    Err(message) => {
                        set_snapshot(&snapshot, |snap| {
                            *snap = EngineSnapshot::idle_with_engine_state(gain, eq_active);
                            snap.state = "error".to_string();
                            snap.error = message.clone();
                        });
                        let _ = reply.send(Err(message));
                    }
                }
            }
            Ok(EngineCommand::TogglePause { reply }) => {
                let result = match session.as_mut() {
                    None => Err("尚未加载音频".to_string()),
                    Some(s) if s.ended => Err("播放已结束；请重新选择文件".to_string()),
                    Some(s) => toggle_pause(s),
                };
                if let Some(s) = session.as_ref() {
                    update_snapshot(&snapshot, s);
                }
                let _ = reply.send(result);
            }
            Ok(EngineCommand::Seek { ms, reply }) => {
                let result = match session.as_mut() {
                    None => Err("尚未加载音频".to_string()),
                    Some(s) if s.ended => Err("播放已结束；请重新选择文件".to_string()),
                    Some(s) => seek_ms(s, ms),
                };
                if let Some(s) = session.as_ref() {
                    update_snapshot(&snapshot, s);
                }
                let _ = reply.send(result);
            }
            Ok(EngineCommand::Next { reply }) => {
                let result = match session.as_mut() {
                    None => Err("尚未加载音频".to_string()),
                    Some(s) => advance_manual(s),
                };
                if let Some(s) = session.as_ref() {
                    update_snapshot(&snapshot, s);
                }
                let _ = reply.send(result);
            }
            Ok(EngineCommand::Stop { reply }) => {
                session = None;
                let eq_active = eq_settings.dsp_active();
                set_snapshot(&snapshot, |snap| {
                    *snap = EngineSnapshot::idle_with_engine_state(gain, eq_active)
                });
                let _ = reply.send(Ok(()));
            }
            Ok(EngineCommand::SetGain {
                gain: new_gain,
                reply,
            }) => {
                gain = new_gain;
                if let Some(s) = session.as_mut() {
                    let player = &mut s.player;
                    apply_session_gain(&mut player.gain, &player.state, new_gain);
                }
                set_snapshot(&snapshot, |snap| snap.gain = new_gain);
                let _ = reply.send(Ok(()));
            }
            Ok(EngineCommand::SetEq {
                enabled,
                band_gains,
                preamp_db,
                reply,
            }) => match EqSettings::new(enabled, band_gains, preamp_db) {
                Ok(settings) => {
                    if let Some(s) = session.as_ref() {
                        apply_session_eq(&s.player.state, settings.clone());
                    }
                    eq_settings = settings;
                    match session.as_ref() {
                        Some(s) => update_snapshot(&snapshot, s),
                        None => set_snapshot(&snapshot, |snap| {
                            snap.eq_active = eq_settings.dsp_active();
                        }),
                    }
                    let _ = reply.send(Ok(()));
                }
                Err(message) => {
                    let _ = reply.send(Err(message));
                }
            },
            Err(mpsc::RecvTimeoutError::Timeout) => {}
            Err(mpsc::RecvTimeoutError::Disconnected) => break,
        }

        if let Some(s) = session.as_mut() {
            s.player.drain_stream_errors();
            if s.failed.is_none() && !s.ended {
                let finished = {
                    let state = lock_state(&s.player.state);
                    state.finished && !state.muted && !state.paused
                };
                if finished {
                    match s.queue.peek_next() {
                        Some(next) => {
                            s.queue.advance(next);
                            if !s.player.start_from(next, "track_end", &mut s.queue) {
                                fail_session(s, "所有剩余曲目均无法播放".to_string());
                            }
                        }
                        None => finish_session(s),
                    }
                }
            }
            update_snapshot(&snapshot, s);
        }
    }
}

/// Apply a validated runtime gain to the active session: the player remembers
/// it for the next track of the same session and the render state applies it
/// to the audio callback's next buffer. Stream counters, position, pause and
/// finished flags are left untouched.
fn apply_session_gain(player_gain: &mut f32, state: &Arc<Mutex<RenderState>>, gain: f32) {
    *player_gain = gain;
    lock_state(state).gain = gain;
}

/// Apply validated EQ settings to the active session's render state. Position,
/// pause/finished flags, gain and stream counters are untouched; filter history
/// is reset by `set_eq` so preset/band changes never carry stale ringing.
fn apply_session_eq(state: &Arc<Mutex<RenderState>>, settings: EqSettings) {
    lock_state(state).set_eq(settings);
}

fn build_session(
    paths: Vec<PathBuf>,
    device: Option<String>,
    looping: bool,
    gain: f32,
    eq_settings: EqSettings,
) -> Result<Session, String> {
    if paths.is_empty() {
        return Err("没有选择音频文件".to_string());
    }
    let mut tracks: Vec<LoadedTrack> = Vec::with_capacity(paths.len());
    let mut path_strings: Vec<String> = Vec::with_capacity(paths.len());
    for path in &paths {
        let file = display_name(path);
        let decoded = decode_file(path).map_err(|err| format!("无法解码 {file}：{err:#}"))?;
        tracks.push(LoadedTrack {
            file,
            track: decoded,
        });
        path_strings.push(path.to_string_lossy().into_owned());
    }
    let selected = select_output_device(device.as_deref())
        .map_err(|err| format!("无法选择输出设备：{err:#}"))?;
    let state = Arc::new(Mutex::new(RenderState::new(gain)));
    // Install the engine-level EQ before the first track starts so it applies
    // to the first track too (load_track prepares it for the track's format).
    lock_state(&state).set_eq(eq_settings);
    let stream_errors: Arc<Mutex<Vec<String>>> = Arc::new(Mutex::new(Vec::new()));
    let requested_format: Option<OutputFormat> = None;
    let mut player = Player {
        device: selected.device,
        device_summary: selected.summary,
        requested_format,
        gain,
        looping,
        state,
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
    let mut queue =
        Queue::new(player.tracks.len(), looping).ok_or_else(|| "没有可播放曲目".to_string())?;
    if !player.start_from(0, "initial", &mut queue) {
        return Err("首曲无法开始播放".to_string());
    }
    Ok(Session {
        player,
        queue,
        paths: path_strings,
        ended: false,
        failed: None,
        looping,
        last_format: String::new(),
    })
}

fn toggle_pause(session: &mut Session) -> Result<(), String> {
    let (was_paused, position, rate) = {
        let mut state = lock_state(&session.player.state);
        let was = state.paused;
        state.paused = !was;
        (was, state.position, state.sample_rate)
    };
    let target_paused = !was_paused;
    let stream_result = match session.player.stream.as_ref() {
        Some(active) => {
            if target_paused {
                active.stream.pause()
            } else {
                active.stream.play()
            }
        }
        None => {
            lock_state(&session.player.state).paused = was_paused;
            return Err("没有活动的输出流".to_string());
        }
    };
    if let Err(err) = stream_result {
        lock_state(&session.player.state).paused = was_paused;
        return Err(format!(
            "{} 失败（{} ms @ {} Hz）：{err:?}",
            if target_paused {
                "暂停"
            } else {
                "继续播放"
            },
            position as f64 * 1000.0 / rate.max(1) as f64,
            rate
        ));
    }
    Ok(())
}

fn seek_ms(session: &mut Session, ms: f64) -> Result<(), String> {
    if !ms.is_finite() || ms < 0.0 {
        return Err(format!("seek 目标必须是非负有限毫秒数（收到 {ms}）"));
    }
    let mut state = lock_state(&session.player.state);
    state
        .seek_to_seconds(ms / 1000.0)
        .map(|_| ())
        .map_err(|err| err.to_string())
}

fn advance_manual(session: &mut Session) -> Result<(), String> {
    if session.ended {
        return Err("播放已结束；请重新选择文件".to_string());
    }
    let next = session
        .queue
        .peek_next()
        .ok_or_else(|| "已经是最后一首".to_string())?;
    session.queue.advance(next);
    if session
        .player
        .start_from(next, "next_command", &mut session.queue)
    {
        session.failed = None;
        Ok(())
    } else {
        let message = "下一首无法播放".to_string();
        fail_session(session, message.clone());
        Err(message)
    }
}

fn remember_format(session: &mut Session) {
    if let Some(active) = session.player.stream.as_ref() {
        session.last_format = active.key.format.as_str().to_string();
    }
}

fn finish_session(session: &mut Session) {
    remember_format(session);
    session.ended = true;
    {
        let mut state = lock_state(&session.player.state);
        state.muted = true;
    }
    session.player.stream = None;
}

fn fail_session(session: &mut Session, message: String) {
    remember_format(session);
    session.failed = Some(message);
    session.ended = true;
    {
        let mut state = lock_state(&session.player.state);
        state.muted = true;
    }
    session.player.stream = None;
}

fn update_snapshot(snapshot: &Arc<Mutex<EngineSnapshot>>, session: &Session) {
    let index = session.queue.index();
    let current_path = session.paths.get(index).cloned().unwrap_or_default();
    let track_name = session
        .player
        .tracks
        .get(index)
        .map(|track| track.file.clone())
        .unwrap_or_default();
    let (
        paused,
        finished,
        position,
        rate,
        total,
        source_channels,
        stream_channels,
        played_frames,
        gain,
        eq_active,
    ) = {
        let state = lock_state(&session.player.state);
        (
            state.paused,
            state.finished,
            state.position,
            state.sample_rate,
            state.total_frames,
            state.source_channels,
            state.stream_channels,
            state.track_played_frames,
            state.gain,
            state.eq.dsp_active(),
        )
    };
    let (format, stream_rate) = match session.player.stream.as_ref() {
        Some(active) => (
            active.key.format.as_str().to_string(),
            active.key.sample_rate,
        ),
        None => (
            if session.last_format.is_empty() {
                String::new()
            } else {
                session.last_format.clone()
            },
            rate,
        ),
    };
    let state_label = if session.failed.is_some() {
        "error"
    } else if session.ended {
        "ended"
    } else if paused {
        "paused"
    } else {
        "playing"
    };
    let _ = played_frames;
    set_snapshot(snapshot, |snap| {
        snap.state = state_label.to_string();
        snap.track_index = (index + 1) as u32;
        snap.track_count = session.queue.len() as u32;
        snap.track_name = track_name;
        snap.track_path = current_path;
        snap.position_ms = frames_to_ms(position, rate);
        snap.duration_ms = frames_to_ms(total, rate);
        snap.source_rate = rate;
        snap.stream_rate = stream_rate;
        snap.source_channels = source_channels;
        snap.stream_channels = stream_channels;
        snap.output_format = format;
        snap.device_name = session.player.device_summary.name.clone();
        snap.paused = paused;
        snap.finished = finished;
        snap.looping = session.looping;
        snap.gain = gain;
        snap.eq_active = eq_active;
        snap.rebuild_count = session.player.rebuilds;
        snap.stream_open_count = session.player.builds;
        snap.stream_reuse_count = session.player.reuses;
        snap.stream_errors = session.player.stream_error_count;
        snap.error = session.failed.clone().unwrap_or_default();
    });
}

fn frames_to_ms(frames: u64, rate: u32) -> f64 {
    if rate == 0 {
        0.0
    } else {
        frames as f64 * 1000.0 / rate as f64
    }
}

fn set_snapshot(snapshot: &Arc<Mutex<EngineSnapshot>>, update: impl FnOnce(&mut EngineSnapshot)) {
    let mut snap = snapshot
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    update(&mut snap);
}

fn lock_state(state: &Arc<Mutex<RenderState>>) -> MutexGuard<'_, RenderState> {
    state
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn runtime_gain_validation_accepts_bounds_and_rejects_invalid() {
        for valid in [0.0f32, 0.5, 1.0] {
            assert_eq!(validate_runtime_gain(valid), Ok(valid));
        }
        for invalid in [
            -0.01f32,
            -1.0,
            1.01,
            2.0,
            f32::NAN,
            f32::INFINITY,
            f32::NEG_INFINITY,
        ] {
            let err = validate_runtime_gain(invalid).unwrap_err();
            assert!(err.contains("gain"), "error names gain: {err}");
            assert!(
                err.contains("finite"),
                "error requires a finite value: {err}"
            );
            assert!(err.contains("0.0..=1.0"), "error states the range: {err}");
        }
    }

    #[test]
    fn start_with_gain_sets_idle_snapshot_gain_and_falls_back_to_unity() {
        let engine = AudioEngine::start();
        let snap = engine.snapshot();
        assert_eq!(snap.state, "idle");
        assert_eq!(snap.gain, 1.0);

        let engine = AudioEngine::start_with_gain(0.25);
        let snap = engine.snapshot();
        assert_eq!(snap.state, "idle");
        assert_eq!(snap.gain, 0.25, "idle snapshot keeps the engine gain");

        for invalid in [-0.5f32, 1.5, f32::NAN, f32::INFINITY, f32::NEG_INFINITY] {
            let engine = AudioEngine::start_with_gain(invalid);
            assert_eq!(
                engine.snapshot().gain,
                1.0,
                "invalid initial gain {invalid} must fall back to unity"
            );
        }
    }

    #[test]
    fn set_gain_updates_snapshot_and_rejects_without_changing_it() {
        let engine = AudioEngine::start_with_gain(0.25);
        engine.set_gain(0.5).unwrap();
        assert_eq!(engine.snapshot().gain, 0.5);
        assert_eq!(engine.snapshot().state, "idle");

        for invalid in [
            -0.01f32,
            1.000_1,
            f32::NAN,
            f32::INFINITY,
            f32::NEG_INFINITY,
        ] {
            let err = engine.set_gain(invalid).unwrap_err();
            assert!(err.contains("0.0..=1.0"), "error states the range: {err}");
            assert_eq!(
                engine.snapshot().gain,
                0.5,
                "rejected gain {invalid} must not change the engine gain"
            );
        }

        engine.set_gain(0.0).unwrap();
        assert_eq!(engine.snapshot().gain, 0.0, "0.0 is accepted");
        engine.set_gain(1.0).unwrap();
        assert_eq!(engine.snapshot().gain, 1.0, "1.0 is accepted");

        engine.set_gain(0.125).unwrap();
        engine.stop().unwrap();
        let snap = engine.snapshot();
        assert_eq!(snap.state, "idle");
        assert_eq!(
            snap.gain, 0.125,
            "gain is retained while there is no session"
        );
    }

    #[test]
    fn set_gain_only_changes_gain_and_later_sessions_retain_it() {
        // Exercise the exact propagation used by the engine loop's SetGain
        // command without opening a real cpal stream.
        let state = Arc::new(Mutex::new(RenderState::new(1.0)));
        {
            let mut st = lock_state(&state);
            st.load_track(Arc::from(vec![0.5f32; 4]), 44_100, 2, 2);
            st.muted = false;
            let mut out = [0.0f32; 2];
            st.render(&mut out);
            assert_eq!(out, [0.5, 0.5]);
        }
        let before = {
            let st = lock_state(&state);
            (
                st.position,
                st.paused,
                st.muted,
                st.finished,
                st.track_played_frames,
                st.session_played_frames,
                st.clipped_samples,
                st.peak_abs,
                st.total_frames,
                st.sample_rate,
                st.stream_channels,
            )
        };
        let mut player_gain = 1.0f32;
        apply_session_gain(&mut player_gain, &state, 0.5);
        assert_eq!(
            player_gain, 0.5,
            "player remembers the gain for its next track"
        );
        let (after_gain, after_rest) = {
            let st = lock_state(&state);
            (
                st.gain,
                (
                    st.position,
                    st.paused,
                    st.muted,
                    st.finished,
                    st.track_played_frames,
                    st.session_played_frames,
                    st.clipped_samples,
                    st.peak_abs,
                    st.total_frames,
                    st.sample_rate,
                    st.stream_channels,
                ),
            )
        };
        assert_eq!(after_gain, 0.5, "only RenderState.gain changed");
        assert_eq!(
            after_rest, before,
            "position, flags, played/clipped counters and format must be untouched"
        );
        let mut out = [0.0f32; 2];
        lock_state(&state).render(&mut out);
        assert_eq!(
            out,
            [0.25, 0.25],
            "active session picks the new gain up directly"
        );

        // A later session is constructed from the engine's retained gain.
        let mut next = RenderState::new(0.5);
        next.load_track(Arc::from(vec![0.8f32; 2]), 48_000, 2, 2);
        next.muted = false;
        assert_eq!(next.gain, 0.5);
        let mut out = [0.0f32; 2];
        next.render(&mut out);
        assert!((out[0] - 0.4).abs() < 1e-6 && (out[1] - 0.4).abs() < 1e-6);
    }

    #[test]
    fn set_eq_updates_idle_snapshot_and_survives_stop_and_play_error() {
        let engine = AudioEngine::start();
        assert!(!engine.snapshot().eq_active, "fresh engine starts bypassed");
        let flat = vec![0.0; 10];
        engine.set_eq(true, flat.clone(), 0.0).unwrap();
        assert!(!engine.snapshot().eq_active, "flat is bypass");
        engine.set_eq(true, flat.clone(), -3.0).unwrap();
        assert!(engine.snapshot().eq_active, "non-zero preamp activates DSP");
        assert_eq!(engine.snapshot().state, "idle");
        engine.set_eq(false, vec![6.0; 10], 0.0).unwrap();
        assert!(!engine.snapshot().eq_active, "disabled bypasses DSP");
        let mut bands = vec![0.0; 10];
        bands[5] = 6.0;
        engine.set_eq(true, bands, -6.0).unwrap();
        assert!(engine.snapshot().eq_active);
        engine.stop().unwrap();
        let snap = engine.snapshot();
        assert_eq!(snap.state, "idle");
        assert!(snap.eq_active, "eq_active is retained while idle");
        assert_eq!(snap.gain, 1.0);
        // A Play that fails before opening a stream (empty paths) still resets
        // to an idle/error snapshot retaining the worker's EQ state.
        assert!(engine.play(Vec::new(), None, false).is_err());
        let snap = engine.snapshot();
        assert_eq!(snap.state, "error");
        assert!(
            snap.eq_active,
            "eq_active survives Play loading/error idle snapshots"
        );
        assert_eq!(snap.gain, 1.0);
        engine.set_eq(true, flat, 0.0).unwrap();
        assert!(!engine.snapshot().eq_active);
        assert_eq!(engine.snapshot().gain, 1.0);
    }

    #[test]
    fn set_eq_invalid_values_are_rejected_without_changing_snapshot() {
        let engine = AudioEngine::start();
        let mut bands = vec![0.0; 10];
        bands[5] = 6.0;
        engine.set_eq(true, bands.clone(), -6.0).unwrap();
        let before = engine.snapshot();
        assert!(before.eq_active);
        let mut nan_bands = bands.clone();
        nan_bands[0] = f64::NAN;
        let mut inf_bands = bands.clone();
        inf_bands[1] = f64::INFINITY;
        let mut high_bands = bands.clone();
        high_bands[2] = 12.5;
        let mut low_bands = bands.clone();
        low_bands[3] = -12.5;
        let mut step_bands = bands.clone();
        step_bands[4] = 0.3;
        let invalid_calls = vec![
            (true, vec![0.0; 9], 0.0),
            (true, vec![0.0; 11], 0.0),
            (true, nan_bands, -6.0),
            (true, inf_bands, -6.0),
            (true, high_bands, -6.0),
            (true, low_bands, -6.0),
            (true, step_bands, -6.0),
            (true, bands.clone(), f64::NAN),
            (true, bands.clone(), f64::INFINITY),
            (true, bands.clone(), 12.5),
            (true, bands.clone(), -24.5),
            (true, bands.clone(), 0.3),
        ];
        for (enabled, candidate, preamp) in invalid_calls {
            let err = engine.set_eq(enabled, candidate, preamp).unwrap_err();
            assert!(!err.is_empty(), "validation error must be descriptive");
            let after = engine.snapshot();
            assert_eq!(after.eq_active, before.eq_active);
            assert_eq!(after.state, before.state);
            assert_eq!(after.gain, before.gain);
            assert_eq!(after.error, before.error);
            assert_eq!(after.track_count, before.track_count);
        }
    }

    #[test]
    fn apply_session_eq_updates_active_session_without_touching_transport() {
        use crate::dsp::EqProcessor;
        let state = Arc::new(Mutex::new(RenderState::new(1.0)));
        {
            let mut st = lock_state(&state);
            st.load_track(
                Arc::from(vec![0.0f32, 0.0, 0.5, 0.0, 0.0, 0.0]),
                48_000,
                1,
                1,
            );
            st.muted = false;
            let mut out = [9.0f32; 2];
            st.render(&mut out); // two silent frames before the impulse
            assert_eq!(out, [0.0, 0.0]);
        }
        let transport = |st: &RenderState| {
            (
                st.position,
                st.paused,
                st.muted,
                st.finished,
                st.track_played_frames,
                st.session_played_frames,
                st.clipped_samples,
                st.peak_abs,
                st.sample_rate,
                st.stream_channels,
                st.gain,
            )
        };
        let before = transport(&lock_state(&state));
        let mut bands = vec![0.0; 10];
        bands[5] = 6.0;
        let settings = EqSettings::new(true, bands, 0.0).unwrap();
        apply_session_eq(&state, settings.clone());
        {
            let st = lock_state(&state);
            assert!(st.eq.is_active());
            assert_eq!(
                transport(&st),
                before,
                "apply_session_eq must only change EQ, not transport/gain"
            );
        }
        let mut out = [0.0f32; 2];
        lock_state(&state).render(&mut out);
        let mut reference = EqProcessor::default();
        reference.prepare(48_000, 1).unwrap();
        reference.set_settings(settings);
        let expected = [reference.process(0, 0.5), reference.process(0, 0.0)];
        assert_eq!(
            out, expected,
            "active session picks up EQ on the next render"
        );
        assert_ne!(out[0], 0.5);
        assert_eq!(lock_state(&state).gain, 1.0, "gain is untouched by EQ");

        // Bound values are accepted through the validating command API.
        let engine = AudioEngine::start();
        engine.set_eq(true, vec![-12.0; 10], -24.0).unwrap();
        assert!(engine.snapshot().eq_active);
        engine.set_eq(true, vec![12.0; 10], 12.0).unwrap();
        assert!(engine.snapshot().eq_active);
        engine.set_eq(false, vec![12.0; 10], 12.0).unwrap();
        assert!(!engine.snapshot().eq_active);
    }
}
