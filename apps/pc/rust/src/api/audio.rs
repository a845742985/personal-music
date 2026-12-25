//! FRB-exposed audio API for the PC probe. Keep this layer thin: the audio
//! engine and decoding live in `native/rust_core` (`pm-audio`).

use std::path::PathBuf;
use std::sync::{Mutex, OnceLock};

use anyhow::{Result, anyhow};
use pm_audio::engine::{AudioEngine, EngineSnapshot};
use pm_audio::endpoints::output_snapshot;
use pm_audio::output::list_output_devices;

#[derive(Clone, Debug)]
pub struct AudioDeviceInfo {
    pub index: u32,
    pub name: String,
    pub id: String,
    pub is_default: bool,
    pub default_sample_rate: Option<u32>,
    pub default_channels: Option<u16>,
    pub default_format: Option<String>,
    pub supported_sample_rates: Vec<u32>,
}

/// One active Windows render endpoint from the COM output snapshot.
#[derive(Clone, Debug)]
pub struct AudioOutputEndpoint {
    /// cpal-compatible id (`wasapi:<raw endpoint id>`); valid selector for
    /// `audio_play`.
    pub id: String,
    pub name: String,
    /// `PKEY_DeviceInterface_FriendlyName` (empty when unavailable).
    pub adapter: String,
    /// `PKEY_Device_ContainerId` GUID string (empty when unavailable).
    pub container: String,
    pub is_default: bool,
}

/// Real-time COM output snapshot plus notification-listener state.
#[derive(Clone, Debug)]
pub struct AudioOutputSnapshot {
    pub endpoints: Vec<AudioOutputEndpoint>,
    pub default_id: Option<String>,
    /// Incremented by the COM notification listener on default/device changes.
    pub revision: u64,
    pub listener_active: bool,
    /// Enumeration/listener error text; empty in normal operation.
    pub error: String,
}

#[derive(Clone, Debug)]
pub struct AudioSnapshot {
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
    /// Current engine-level linear gain (0.0..=1.0); survives idle/stop.
    pub gain: f32,
    /// True while the shared 10-band EQ + preamp is enabled and not flat;
    /// survives idle/stop like `gain`.
    pub eq_active: bool,
    pub rebuild_count: u32,
    pub stream_open_count: u32,
    pub stream_reuse_count: u32,
    pub stream_errors: u32,
    pub error: String,
}

impl AudioSnapshot {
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
            gain: 1.0,
            eq_active: false,
            rebuild_count: 0,
            stream_open_count: 0,
            stream_reuse_count: 0,
            stream_errors: 0,
            error: String::new(),
        }
    }

    fn from_engine(snapshot: EngineSnapshot) -> Self {
        Self {
            state: snapshot.state,
            track_index: snapshot.track_index,
            track_count: snapshot.track_count,
            track_name: snapshot.track_name,
            track_path: snapshot.track_path,
            position_ms: snapshot.position_ms,
            duration_ms: snapshot.duration_ms,
            source_rate: snapshot.source_rate,
            stream_rate: snapshot.stream_rate,
            source_channels: snapshot.source_channels,
            stream_channels: snapshot.stream_channels,
            output_format: snapshot.output_format,
            device_name: snapshot.device_name,
            paused: snapshot.paused,
            finished: snapshot.finished,
            looping: snapshot.looping,
            gain: snapshot.gain,
            eq_active: snapshot.eq_active,
            rebuild_count: snapshot.rebuild_count,
            stream_open_count: snapshot.stream_open_count,
            stream_reuse_count: snapshot.stream_reuse_count,
            stream_errors: snapshot.stream_errors.min(u32::MAX as u64) as u32,
            error: snapshot.error,
        }
    }
}

static ENGINE: OnceLock<Mutex<Option<AudioEngine>>> = OnceLock::new();

fn with_engine<T>(work: impl FnOnce(&AudioEngine) -> Result<T>) -> Result<T> {
    let mut guard = ENGINE
        .get_or_init(|| Mutex::new(None))
        .lock()
        .map_err(|_| anyhow!("音频引擎状态锁已损坏"))?;
    if guard.is_none() {
        *guard = Some(AudioEngine::start());
    }
    work(guard.as_ref().expect("engine just initialized"))
}

/// List WASAPI output devices. Selector accepted by `audio_play` is the returned
/// `id` (preferred) or the exact/unique-substring `name`.
pub fn audio_list_devices() -> Result<Vec<AudioDeviceInfo>> {
    let devices = list_output_devices().map_err(|err| anyhow!("{err:#}"))?;
    Ok(devices
        .into_iter()
        .map(|device| AudioDeviceInfo {
            index: device.index as u32,
            name: device.name,
            id: device.id,
            is_default: device.is_default,
            default_sample_rate: device.default_sample_rate,
            default_channels: device.default_channels,
            default_format: device.default_format,
            supported_sample_rates: device.supported_sample_rates,
        })
        .collect())
}

/// Enumerate active Windows render endpoints via COM, with the current default
/// output and a notification revision counter. Runs off the UI thread (FRB
/// async); enumeration/listener failures are reported in `error` rather than
/// thrown. Endpoint ids are cpal `wasapi:<raw>` ids accepted by `audio_play`.
pub fn audio_output_snapshot() -> AudioOutputSnapshot {
    let snapshot = output_snapshot();
    AudioOutputSnapshot {
        endpoints: snapshot
            .endpoints
            .into_iter()
            .map(|endpoint| AudioOutputEndpoint {
                id: endpoint.id,
                name: endpoint.name,
                adapter: endpoint.adapter,
                container: endpoint.container,
                is_default: endpoint.is_default,
            })
            .collect(),
        default_id: snapshot.default_id,
        revision: snapshot.revision,
        listener_active: snapshot.listener_active,
        error: snapshot.error,
    }
}

/// Decode `paths` and start playing them in order. `device` is an id/name/1-based
/// index; `None` follows the current default output device. Blocks until the
/// first stream is running or returns an error (FRB runs it off the UI thread).
pub fn audio_play(
    paths: Vec<String>,
    device: Option<String>,
    looping: bool,
) -> Result<()> {
    if paths.is_empty() {
        return Err(anyhow!("没有选择音频文件"));
    }
    let paths: Vec<PathBuf> = paths.into_iter().map(PathBuf::from).collect();
    let device = device.filter(|value| !value.trim().is_empty());
    with_engine(|engine| engine.play(paths, device, looping).map_err(anyhow::Error::msg))
}

pub fn audio_toggle_pause() -> Result<()> {
    with_engine(|engine| engine.toggle_pause().map_err(anyhow::Error::msg))
}

pub fn audio_seek_ms(ms: f64) -> Result<()> {
    with_engine(|engine| engine.seek_ms(ms).map_err(anyhow::Error::msg))
}

pub fn audio_next() -> Result<()> {
    with_engine(|engine| engine.next().map_err(anyhow::Error::msg))
}

pub fn audio_stop() -> Result<()> {
    with_engine(|engine| engine.stop().map_err(anyhow::Error::msg))
}

/// Set the engine-level linear gain (finite, 0.0..=1.0, inclusive).
/// Applies to the active session on its next buffer without reopening or
/// rebuilding its stream, and is retained for later play sessions.
pub fn audio_set_gain(gain: f32) -> Result<()> {
    with_engine(|engine| engine.set_gain(gain).map_err(anyhow::Error::msg))
}

/// Apply the shared 10-band EQ + preamp (finite band gains in -12..=12 dB,
/// preamp in -24..=12 dB, both in 0.5 dB steps, exactly ten bands). The active
/// session applies it on its next audio buffer without reopening or rebuilding
/// the output stream, and later play sessions retain it until changed again.
pub fn audio_set_eq(enabled: bool, band_gains: Vec<f64>, preamp_db: f64) -> Result<()> {
    with_engine(|engine| {
        engine
            .set_eq(enabled, band_gains, preamp_db)
            .map_err(anyhow::Error::msg)
    })
}

/// Cheap synchronous snapshot for a UI poll timer. If the engine has not been
/// started yet, returns an idle snapshot without spawning audio work.
#[flutter_rust_bridge::frb(sync)]
pub fn audio_snapshot() -> AudioSnapshot {
    let Some(lock) = ENGINE.get() else {
        return AudioSnapshot::idle();
    };
    let guard = lock.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
    match guard.as_ref() {
        Some(engine) => AudioSnapshot::from_engine(engine.snapshot()),
        None => AudioSnapshot::idle(),
    }
}

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}
