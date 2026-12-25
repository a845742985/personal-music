//! Device-independent playback logic for the S0-04 probe: sample conversion with
//! clipping protection, gain validation, channel mapping, seek/frames math, the
//! play queue, stdin command parsing and the scripted pause -> seek -> resume demo.
//!
//! Everything here is pure (or only mutates [`RenderState`]) so it can be unit tested
//! without audio hardware. The cpal callback only locks the state and calls
//! [`render_into`].

use std::sync::Arc;
use std::time::Duration;

use crate::dsp::{EqProcessor, EqSettings};

/// Output sample formats supported by the probe (f32 / i16 / u16).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum OutputFormat {
    F32,
    I16,
    U16,
}

impl OutputFormat {
    /// Preference order used when `--format` is not specified.
    pub const ALL: [OutputFormat; 3] = [OutputFormat::F32, OutputFormat::I16, OutputFormat::U16];

    pub fn parse(text: &str) -> Option<Self> {
        match text.trim().to_ascii_lowercase().as_str() {
            "f32" => Some(Self::F32),
            "i16" => Some(Self::I16),
            "u16" => Some(Self::U16),
            _ => None,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::F32 => "f32",
            Self::I16 => "i16",
            Self::U16 => "u16",
        }
    }
}

/// How source channels are mapped onto the output stream channels.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ChannelMode {
    /// Same channel count on both sides.
    Direct,
    /// Mono source duplicated to every output channel.
    MonoToAll,
    /// Multi-channel source averaged down to one output channel.
    DownmixToMono,
    /// Output has fewer channels than the source: keep the leading channels.
    TakeFront,
    /// Output has more channels than the source: leading channels copied, rest silent.
    PadSilence,
}

impl ChannelMode {
    pub fn for_pair(source_channels: u16, output_channels: u16) -> Self {
        let src = source_channels.max(1);
        let out = output_channels.max(1);
        if src == out {
            Self::Direct
        } else if out == 1 {
            Self::DownmixToMono
        } else if src == 1 {
            Self::MonoToAll
        } else if out < src {
            Self::TakeFront
        } else {
            Self::PadSilence
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Direct => "direct",
            Self::MonoToAll => "mono_to_all",
            Self::DownmixToMono => "downmix_to_mono",
            Self::TakeFront => "take_front",
            Self::PadSilence => "pad_silence",
        }
    }
}

/// Output sample type the renderer can encode into. Conversion from the gained
/// f32 value is explicit so clipping behaviour is deterministic and testable.
pub trait OutputSample: Copy + Send + 'static {
    /// Encode one already-gained sample. Values outside -1.0..=1.0 are hard
    /// clipped to full scale (no wrap-around).
    fn encode_clipped(value: f32) -> Self;
    /// Digital silence for this sample type.
    const SILENCE: Self;
}

impl OutputSample for f32 {
    #[inline]
    fn encode_clipped(value: f32) -> Self {
        value.clamp(-1.0, 1.0)
    }
    const SILENCE: Self = 0.0;
}

impl OutputSample for i16 {
    #[inline]
    fn encode_clipped(value: f32) -> Self {
        let clamped = value.clamp(-1.0, 1.0);
        (clamped * i16::MAX as f32).round() as i16
    }
    const SILENCE: Self = 0;
}

impl OutputSample for u16 {
    #[inline]
    fn encode_clipped(value: f32) -> Self {
        let clamped = value.clamp(-1.0, 1.0);
        ((clamped * 0.5 + 0.5) * u16::MAX as f32).round() as u16
    }
    const SILENCE: Self = 32_768;
}

/// Default linear gain for `play` (`--gain`).
pub const DEFAULT_GAIN: f32 = 0.2;
/// Upper bound accepted for `--gain`. Unity (1.0) is allowed so clipping
/// protection can be exercised with normal fixtures.
pub const MAX_GAIN: f32 = 16.0;

/// Validate a linear gain value: finite and within 0.0..=MAX_GAIN.
pub fn validate_gain(gain: f32) -> Result<f32, String> {
    if !gain.is_finite() {
        return Err(format!("gain must be a finite number (got {gain})"));
    }
    if !(0.0..=MAX_GAIN).contains(&gain) {
        return Err(format!("gain must be within 0.0..={MAX_GAIN} (got {gain})"));
    }
    Ok(gain)
}

/// Milliseconds represented by `frames` at `sample_rate`.
pub fn frames_to_ms(frames: u64, sample_rate: u32) -> f64 {
    if sample_rate == 0 {
        return 0.0;
    }
    frames as f64 * 1000.0 / sample_rate as f64
}

/// Convert seconds to whole frames (rounded). Non-finite or non-positive input
/// yields 0; huge values saturate to u64::MAX.
pub fn seconds_to_frames(seconds: f64, sample_rate: u32) -> u64 {
    if !seconds.is_finite() || seconds <= 0.0 || sample_rate == 0 {
        return 0;
    }
    (seconds * sample_rate as f64).round() as u64
}

/// A sample-rate range supported by the device for one `(format, channels)` pair,
/// flattened from cpal's `SupportedStreamConfigRange`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct FormatRange {
    pub format: OutputFormat,
    pub channels: u16,
    pub min_rate: u32,
    pub max_rate: u32,
}

/// Concrete stream configuration chosen for the current track.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct StreamPlan {
    /// Output stream sample rate. Always equal to the source sample rate: the
    /// probe never resamples on the application side.
    pub sample_rate: u32,
    pub channels: u16,
    pub format: OutputFormat,
    pub channel_mode: ChannelMode,
    /// True when `channels` came from the device default instead of the source.
    pub used_device_default_channels: bool,
}

/// Choose the cpal output stream configuration for a track.
///
/// The stream is always opened at the source sample rate (cpal 0.18's WASAPI
/// backend sets AUTOCONVERTPCM + SRC_DEFAULT_QUALITY so the Windows audio engine
/// adapts to the endpoint mix format). Channel count prefers the source count;
/// if the device does not advertise it, the device's default channel count is
/// used and the renderer remaps channels. Sample format prefers f32, then i16,
/// then u16, or must match `requested_format` when given.
///
/// If no advertised configuration exists for `source_rate`, an error is returned;
/// the probe never silently resamples or falls back to another rate.
pub fn plan_stream(
    ranges: &[FormatRange],
    source_rate: u32,
    source_channels: u16,
    device_default_channels: u16,
    requested_format: Option<OutputFormat>,
) -> Result<StreamPlan, String> {
    if source_rate == 0 {
        return Err("source sample rate is 0 Hz".to_string());
    }
    let source_channels = source_channels.max(1);
    let mut candidates: Vec<u16> = vec![source_channels];
    if device_default_channels != 0 && device_default_channels != source_channels {
        candidates.push(device_default_channels);
    }

    for &channels in &candidates {
        for format in OutputFormat::ALL {
            if let Some(requested) = requested_format {
                if requested != format {
                    continue;
                }
            }
            let supported = ranges.iter().any(|r| {
                r.format == format
                    && r.channels == channels
                    && r.min_rate <= source_rate
                    && source_rate <= r.max_rate
            });
            if supported {
                return Ok(StreamPlan {
                    sample_rate: source_rate,
                    channels,
                    format,
                    channel_mode: ChannelMode::for_pair(source_channels, channels),
                    used_device_default_channels: channels != source_channels,
                });
            }
        }
    }

    let wanted_formats: Vec<OutputFormat> = match requested_format {
        Some(f) => vec![f],
        None => OutputFormat::ALL.to_vec(),
    };
    let mut detail = Vec::new();
    for format in wanted_formats {
        let matching: Vec<&FormatRange> = ranges.iter().filter(|r| r.format == format).collect();
        if matching.is_empty() {
            detail.push(format!("{}: not advertised by device", format.as_str()));
            continue;
        }
        let mut rates: Vec<String> = matching
            .iter()
            .map(|r| format!("{}..{}@{}ch", r.min_rate, r.max_rate, r.channels))
            .collect();
        rates.sort();
        rates.dedup();
        detail.push(format!("{}: {}", format.as_str(), rates.join(",")));
    }
    Err(format!(
        "device reports no supported output configuration at source sample_rate={source_rate} Hz, \
         source_channels={source_channels} (device default channels={device_default_channels}){}. \
         No application resampling and no silent fallback is performed. Device ranges: [{}]",
        match requested_format {
            Some(f) => format!(", requested format={}", f.as_str()),
            None => String::new(),
        },
        detail.join("; ")
    ))
}

/// Read one source sample for output channel `out_ch` from an interleaved source frame.
pub fn map_channel(
    frame: &[f32],
    out_ch: usize,
    output_channels: usize,
    source_channels: usize,
) -> f32 {
    if source_channels == 0 || frame.len() < source_channels {
        return 0.0;
    }
    if output_channels == source_channels {
        frame[out_ch]
    } else if output_channels == 1 {
        frame[..source_channels].iter().sum::<f32>() / source_channels as f32
    } else if source_channels == 1 {
        frame[0]
    } else if out_ch < source_channels {
        frame[out_ch]
    } else {
        0.0
    }
}

/// Result of `RenderState::seek_to_seconds`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SeekOutcome {
    /// Frame the caller asked for (before clamping).
    pub requested_frame: u64,
    /// Frame actually applied (clamped to the track length).
    pub frame: u64,
    /// True when the request was beyond the end of the track.
    pub clamped: bool,
    /// True when playback will end immediately because `frame` is at the end.
    pub at_end: bool,
}

/// Mutable state shared between the control loop and the cpal output callback.
///
/// The callback only ever holds the mutex for the duration of one buffer render.
#[derive(Debug, Clone)]
pub struct RenderState {
    /// Interleaved source samples (post-decode, pre-gain) in `-1.0..=1.0`.
    pub samples: Arc<[f32]>,
    pub source_channels: u16,
    /// Channel count of the cpal stream currently attached. Kept in sync by the control loop.
    pub stream_channels: u16,
    pub sample_rate: u32,
    /// Next source frame to render.
    pub position: u64,
    pub total_frames: u64,
    /// User pause (set by `pause`/`resume`, mirrored by `Stream::pause`/`play`).
    pub paused: bool,
    /// Temporary silence while streams are rebuilt/swapped. Separate from `paused`
    /// so a rebuild never loses the user's pause state.
    pub muted: bool,
    /// Track reached its end; the control loop advances the queue (or restarts
    /// the track when the playlist is looping).
    pub finished: bool,
    pub gain: f32,
    /// Shared 10-band EQ + preamp processor. Defaults to flat (bypassed) and is
    /// configured per engine; its settings survive track changes within a session.
    pub eq: EqProcessor,
    /// Frames rendered for the current track (reset by `load_track`).
    pub track_played_frames: u64,
    /// Frames rendered since the engine started.
    pub session_played_frames: u64,
    /// Output samples whose gained magnitude exceeded 1.0 (counted per output sample).
    pub clipped_samples: u64,
    /// Largest |source * gain| seen since the engine started (pre-clip).
    pub peak_abs: f32,
}

impl RenderState {
    pub fn new(gain: f32) -> Self {
        Self {
            samples: Arc::from(Vec::<f32>::new()),
            source_channels: 0,
            stream_channels: 0,
            sample_rate: 0,
            position: 0,
            total_frames: 0,
            paused: false,
            muted: true,
            finished: true,
            gain: validate_gain(gain).unwrap_or(DEFAULT_GAIN),
            eq: EqProcessor::default(),
            track_played_frames: 0,
            session_played_frames: 0,
            clipped_samples: 0,
            peak_abs: 0.0,
        }
    }

    /// Install new shared EQ settings. Recomputes coefficients for the current
    /// sample rate/channel count and clears all filter history without touching
    /// the transport position, gain or counters. Takes effect on the next render.
    pub fn set_eq(&mut self, settings: EqSettings) {
        self.eq.set_settings(settings);
    }

    /// Install a decoded track for playback. Does not touch `muted`; the caller
    /// unmutes once the matching stream is running. Resets pause so a newly
    /// started track always begins playing.
    pub fn load_track(
        &mut self,
        samples: Arc<[f32]>,
        sample_rate: u32,
        source_channels: u16,
        stream_channels: u16,
    ) {
        self.source_channels = source_channels.max(1);
        self.stream_channels = stream_channels.max(1);
        let channels = self.source_channels as usize;
        let frames = samples.len() / channels;
        self.samples = samples;
        self.sample_rate = sample_rate;
        // Recompute EQ coefficients for this track's stream format and clear the
        // filter history so the new track starts from a clean state.
        let _ = self.eq.prepare(sample_rate, self.stream_channels as usize);
        self.total_frames = frames as u64;
        self.position = 0;
        self.finished = frames == 0;
        self.paused = false;
        self.track_played_frames = 0;
    }

    /// Frame index for a position in milliseconds (rounded down, clamped to the track).
    pub fn position_ms(&self) -> f64 {
        frames_to_ms(self.position, self.sample_rate)
    }

    pub fn duration_ms(&self) -> f64 {
        frames_to_ms(self.total_frames, self.sample_rate)
    }

    /// Seek in seconds. Negative or non-finite input is rejected; positions past
    /// the end are clamped to `total_frames` (the track then ends).
    pub fn seek_to_seconds(&mut self, seconds: f64) -> Result<SeekOutcome, String> {
        if !seconds.is_finite() {
            return Err(format!("seek seconds must be finite (got {seconds})"));
        }
        if seconds < 0.0 {
            return Err(format!("seek seconds must be >= 0 (got {seconds})"));
        }
        // A successful seek clears the EQ filter history (failed seeks leave it
        // untouched so the rejected call has no audible side effect).
        self.eq.reset();
        let requested = seconds_to_frames(seconds, self.sample_rate);
        let frame = requested.min(self.total_frames);
        self.position = frame;
        self.finished = frame >= self.total_frames;
        Ok(SeekOutcome {
            requested_frame: requested,
            frame,
            clamped: frame != requested,
            at_end: self.finished,
        })
    }

    /// Render `out` in place: frame-by-frame channel mapping, gain, clipping
    /// count and encoding. Output frames are whole `stream_channels` groups; any
    /// trailing partial group is silenced.
    pub fn render(&mut self, out: &mut [f32]) {
        self.render_typed(out, 0)
    }

    /// Typed render used by the cpal callback. `generation` is accepted for
    /// clarity by callers; it is not interpreted here.
    pub fn render_typed<T: OutputSample>(&mut self, out: &mut [T], _generation: u64) {
        let out_channels = self.stream_channels.max(1) as usize;
        let in_channels = self.source_channels.max(1) as usize;
        let frames = out.len() / out_channels;
        let silence = T::SILENCE;

        for frame in 0..frames {
            let base = frame * out_channels;
            if self.paused || self.muted || self.finished {
                out[base..base + out_channels].fill(silence);
                continue;
            }
            if self.position >= self.total_frames {
                self.finished = true;
                out[base..base + out_channels].fill(silence);
                continue;
            }
            let start = self.position as usize * in_channels;
            let end = start + in_channels;
            let source: &[f32] = if end <= self.samples.len() {
                &self.samples[start..end]
            } else {
                &[]
            };
            for out_ch in 0..out_channels {
                let raw = map_channel(source, out_ch, out_channels, in_channels);
                // Shared EQ runs before the gain stage and clipping statistics;
                // bypass returns `raw` unchanged, preserving the old output.
                let filtered = self.eq.process(out_ch, raw);
                let scaled = if filtered.is_finite() {
                    filtered * self.gain
                } else {
                    0.0
                };
                let magnitude = scaled.abs();
                if magnitude > self.peak_abs {
                    self.peak_abs = magnitude;
                }
                if magnitude > 1.0 {
                    self.clipped_samples += 1;
                }
                out[base + out_ch] = T::encode_clipped(scaled);
            }
            self.position += 1;
            self.track_played_frames += 1;
            self.session_played_frames += 1;
        }
        let remainder = frames * out_channels;
        out[remainder..].fill(silence);
    }
}

/// Play queue order for a fixed list of tracks.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Queue {
    len: usize,
    index: usize,
    looping: bool,
}

impl Queue {
    pub fn new(len: usize, looping: bool) -> Option<Self> {
        if len == 0 {
            None
        } else {
            Some(Self {
                len,
                index: 0,
                looping,
            })
        }
    }

    pub fn len(&self) -> usize {
        self.len
    }

    pub fn is_empty(&self) -> bool {
        self.len == 0
    }

    pub fn index(&self) -> usize {
        self.index
    }

    pub fn looping(&self) -> bool {
        self.looping
    }

    /// Index that should play after the current track ends, or when `next` is
    /// requested. `None` means the queue is finished (last track and not looping).
    pub fn peek_next(&self) -> Option<usize> {
        if self.len == 0 {
            None
        } else if self.index + 1 < self.len {
            Some(self.index + 1)
        } else if self.looping {
            Some(0)
        } else {
            None
        }
    }

    /// Move to `next`. Returns false when the index is out of range.
    pub fn advance(&mut self, next: usize) -> bool {
        if next < self.len {
            self.index = next;
            true
        } else {
            false
        }
    }
}

/// Commands accepted on stdin by `play` (one per line).
#[derive(Debug, Clone, PartialEq)]
pub enum Command {
    Pause,
    Resume,
    /// Seek to an absolute position in seconds from the start of the current track.
    Seek(f64),
    Next,
    Quit,
    Status,
}

/// Parse one stdin command line. Commands are case-insensitive.
pub fn parse_command(line: &str) -> Result<Command, String> {
    let trimmed = line.trim();
    if trimmed.is_empty() {
        return Err("empty command".to_string());
    }
    let mut parts = trimmed.split_whitespace();
    let name = parts.next().unwrap_or_default().to_ascii_lowercase();
    let args: Vec<&str> = parts.collect();
    match name.as_str() {
        "pause" => no_args(&args, "pause").map(|()| Command::Pause),
        "resume" => no_args(&args, "resume").map(|()| Command::Resume),
        "next" => no_args(&args, "next").map(|()| Command::Next),
        "quit" => no_args(&args, "quit").map(|()| Command::Quit),
        "status" => no_args(&args, "status").map(|()| Command::Status),
        "seek" => {
            if args.len() != 1 {
                return Err("usage: seek <seconds>".to_string());
            }
            let seconds: f64 = args[0]
                .parse()
                .map_err(|_| format!("invalid seconds \"{}\"", args[0]))?;
            if !seconds.is_finite() || seconds < 0.0 {
                return Err(format!(
                    "seek seconds must be a finite number >= 0 (got \"{}\")",
                    args[0]
                ));
            }
            Ok(Command::Seek(seconds))
        }
        _ => Err(format!(
            "unknown command \"{name}\" (expected pause | resume | seek <seconds> | next | quit | status)"
        )),
    }
}

fn no_args(args: &[&str], name: &str) -> Result<(), String> {
    if args.is_empty() {
        Ok(())
    } else {
        Err(format!("\"{name}\" takes no arguments"))
    }
}

/// Actions emitted by the scripted demo in `play --scripted`.
#[derive(Debug, Clone, PartialEq)]
pub enum ScriptAction {
    Pause,
    Seek(f64),
    Resume,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum ScriptStage {
    WaitingStart,
    HoldingPause,
    AfterSeek,
    Done,
}

/// Automatic pause -> seek -> resume demonstration for the first track.
///
/// Starts when playback first reaches `start_frame` (25% of the track, at most
/// 250 ms), holds the pause for `pause_hold`, seeks to the middle of the track,
/// waits `post_seek_hold` while paused, then resumes. `tick` is a pure state
/// machine fed with the control loop's clock and playback state, so the whole
/// sequence is unit tested.
#[derive(Debug, Clone)]
pub struct ScriptedDemo {
    /// Position in the first track at which the script pauses playback.
    pub start_frame: u64,
    /// Absolute position (seconds from track start) used for the seek.
    pub seek_seconds: f64,
    /// Expected frame after seeking (the middle of the track).
    pub seek_frame: u64,
    /// How long the demo keeps playback paused before seeking.
    pub pause_hold: Duration,
    /// How long the demo stays paused after seeking before resuming.
    pub post_seek_hold: Duration,
    stage: ScriptStage,
    paused_at_frame: Option<u64>,
    deadline: Option<Duration>,
    /// Frames advanced while paused; must be 0 when the pause really held.
    pub paused_delta_frames: Option<u64>,
    /// Position observed just before resuming; should equal `seek_frame`.
    pub frame_after_seek: Option<u64>,
    /// Why the demo did not run, if it was skipped.
    pub skipped_reason: Option<&'static str>,
}

impl ScriptedDemo {
    /// Build the demo for a first track with `total_frames` at `sample_rate`.
    pub fn for_track(total_frames: u64, sample_rate: u32) -> Self {
        let start_frame = if total_frames == 0 {
            0
        } else {
            let quarter = total_frames / 4;
            let max_start = seconds_to_frames(0.25, sample_rate);
            quarter.min(max_start).max(1).min(total_frames - 1)
        };
        let seek_frame = total_frames / 2;
        let seek_seconds = if sample_rate == 0 {
            0.0
        } else {
            seek_frame as f64 / sample_rate as f64
        };
        Self {
            start_frame,
            seek_seconds,
            seek_frame,
            pause_hold: Duration::from_millis(250),
            post_seek_hold: Duration::from_millis(150),
            stage: ScriptStage::WaitingStart,
            paused_at_frame: None,
            deadline: None,
            paused_delta_frames: None,
            frame_after_seek: None,
            skipped_reason: None,
        }
    }

    /// True once the demo has emitted its last action or was skipped.
    pub fn is_done(&self) -> bool {
        self.stage == ScriptStage::Done
    }

    /// True once all three actions (pause, seek, resume) were emitted.
    pub fn completed(&self) -> bool {
        self.stage == ScriptStage::Done && self.skipped_reason.is_none()
    }

    /// Advance the script. Returns at most one action per call. The demo only
    /// runs while the queue is still on track 0.
    #[allow(clippy::too_many_arguments)]
    pub fn tick(
        &mut self,
        now: Duration,
        queue_index: usize,
        position_frames: u64,
        paused: bool,
        finished: bool,
        total_frames: u64,
        sample_rate: u32,
    ) -> Option<ScriptAction> {
        match self.stage {
            ScriptStage::WaitingStart => {
                if queue_index > 0 {
                    self.stage = ScriptStage::Done;
                    self.skipped_reason = Some("track_changed_before_script_started");
                    return None;
                }
                if finished {
                    self.stage = ScriptStage::Done;
                    self.skipped_reason = Some("track_finished_before_script_started");
                    return None;
                }
                if total_frames == 0 || sample_rate == 0 {
                    self.stage = ScriptStage::Done;
                    self.skipped_reason = Some("empty_track");
                    return None;
                }
                if !paused && position_frames >= self.start_frame {
                    self.paused_at_frame = Some(position_frames);
                    self.deadline = Some(now + self.pause_hold);
                    self.stage = ScriptStage::HoldingPause;
                    return Some(ScriptAction::Pause);
                }
                None
            }
            ScriptStage::HoldingPause => {
                let deadline = self.deadline.unwrap_or(now);
                if now >= deadline {
                    let before = self.paused_at_frame.unwrap_or(position_frames);
                    self.paused_delta_frames = Some(position_frames.saturating_sub(before));
                    self.deadline = Some(now + self.post_seek_hold);
                    self.stage = ScriptStage::AfterSeek;
                    return Some(ScriptAction::Seek(self.seek_seconds));
                }
                None
            }
            ScriptStage::AfterSeek => {
                let deadline = self.deadline.unwrap_or(now);
                if now >= deadline {
                    self.frame_after_seek = Some(position_frames);
                    self.stage = ScriptStage::Done;
                    return Some(ScriptAction::Resume);
                }
                None
            }
            ScriptStage::Done => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn track_state(
        samples: &[f32],
        rate: u32,
        source_channels: u16,
        stream_channels: u16,
        gain: f32,
    ) -> RenderState {
        let mut state = RenderState::new(gain);
        state.load_track(
            Arc::from(samples.to_vec()),
            rate,
            source_channels,
            stream_channels,
        );
        state.muted = false;
        state
    }

    #[test]
    fn default_gain_is_0_2() {
        assert_eq!(DEFAULT_GAIN, 0.2);
        assert_eq!(validate_gain(DEFAULT_GAIN), Ok(0.2));
    }

    #[test]
    fn gain_validation_rejects_invalid_values() {
        assert!(validate_gain(f32::NAN).is_err());
        assert!(validate_gain(f32::INFINITY).is_err());
        assert!(validate_gain(f32::NEG_INFINITY).is_err());
        assert!(validate_gain(-0.01).is_err());
        assert!(validate_gain(16.01).is_err());
        assert_eq!(validate_gain(0.0), Ok(0.0));
        assert_eq!(validate_gain(1.0), Ok(1.0));
        assert_eq!(validate_gain(16.0), Ok(16.0));
    }

    #[test]
    fn frames_and_duration_math() {
        assert_eq!(seconds_to_frames(1.5, 44_100), 66_150);
        assert_eq!(seconds_to_frames(1.5, 48_000), 72_000);
        assert_eq!(seconds_to_frames(1.5, 96_000), 144_000);
        assert_eq!(seconds_to_frames(0.0, 44_100), 0);
        assert_eq!(seconds_to_frames(-1.0, 44_100), 0);
        assert_eq!(seconds_to_frames(f64::NAN, 44_100), 0);
        assert!((frames_to_ms(66_150, 44_100) - 1500.0).abs() < 1e-9);
        assert!((frames_to_ms(144_000, 96_000) - 1500.0).abs() < 1e-9);
        assert_eq!(frames_to_ms(100, 0), 0.0);
    }

    #[test]
    fn decode_duration_is_frames_over_rate() {
        // 3 stereo frames at 48 kHz -> 3/48000 s = 0.0625 ms
        let state = track_state(&[0.1, -0.1, 0.2, -0.2, 0.3, -0.3], 48_000, 2, 2, 0.2);
        assert_eq!(state.total_frames, 3);
        assert!((state.duration_ms() - 0.0625).abs() < 1e-12);
        // Odd trailing sample is not a frame.
        let state = track_state(&[0.1, -0.1, 0.2], 48_000, 2, 2, 0.2);
        assert_eq!(state.total_frames, 1);
    }

    #[test]
    fn output_sample_encoding_clips_without_wrapping() {
        // f32: hard clamp
        assert_eq!(f32::encode_clipped(0.5), 0.5);
        assert_eq!(f32::encode_clipped(1.25), 1.0);
        assert_eq!(f32::encode_clipped(-1.25), -1.0);
        // i16: +-full scale, never wrap-around
        assert_eq!(i16::encode_clipped(0.0), 0);
        assert_eq!(i16::encode_clipped(1.0), i16::MAX);
        assert_eq!(i16::encode_clipped(-1.0), -i16::MAX);
        assert_eq!(i16::encode_clipped(2.0), i16::MAX);
        assert_eq!(i16::encode_clipped(-2.0), -i16::MAX);
        // u16: 0.0 maps to midpoint, full scale to 0 / 65535
        assert_eq!(u16::encode_clipped(0.0), 32_768);
        assert_eq!(u16::SILENCE, 32_768);
        assert_eq!(u16::encode_clipped(-1.0), 0);
        assert_eq!(u16::encode_clipped(1.0), u16::MAX);
        assert_eq!(u16::encode_clipped(3.0), u16::MAX);
        assert_eq!(u16::encode_clipped(-3.0), 0);
    }

    #[test]
    fn render_applies_gain_and_clipping_protection() {
        let samples = [0.5, -0.5, 0.8, -0.8];
        // gain 0.2 -> [0.1, -0.1, 0.16, -0.16], no clipping
        let mut st = track_state(&samples, 44_100, 2, 2, 0.2);
        let mut out = [0.0f32; 4];
        st.render(&mut out);
        for (got, want) in out.iter().zip([0.1f32, -0.1, 0.16, -0.16]) {
            assert!((got - want).abs() < 1e-6, "got {got}, want {want}");
        }
        assert_eq!(st.position, 2);
        assert_eq!(st.track_played_frames, 2);
        assert_eq!(st.session_played_frames, 2);
        assert_eq!(st.clipped_samples, 0);
        assert!((st.peak_abs - 0.16).abs() < 1e-6);
        assert!(!st.finished);

        // gain 2.0 -> 0.5*2=1.0 (not clipped), 0.8*2=1.6 -> clipped to 1.0, 2 samples clipped
        let mut st = track_state(&samples, 44_100, 2, 2, 2.0);
        let mut out = [0.0f32; 4];
        st.render(&mut out);
        assert_eq!(out, [1.0, -1.0, 1.0, -1.0]);
        assert_eq!(st.clipped_samples, 2);
        assert!((st.peak_abs - 1.6).abs() < 1e-6);

        // i16 conversion uses the same clipping path
        let mut st = track_state(&samples, 44_100, 2, 2, 1.0);
        let mut out = [0i16; 4];
        st.render_typed(&mut out, 0);
        assert_eq!(out[0], 16_384); // 0.5 * 32767 = 16383.5 -> 16384
        assert_eq!(out[1], -16_384);
        assert_eq!(st.clipped_samples, 0);

        // u16 conversion: 0.5 -> (0.75 * 65535) = 49151.25 -> 49151; -0.5 -> 16384;
        // 0.8 -> (0.9 * 65535) = 58981.5 -> 58982; -0.8 -> 6553.4996 -> 6553.
        let mut st = track_state(&samples, 44_100, 2, 2, 1.0);
        let mut out = [0u16; 4];
        st.render_typed(&mut out, 0);
        assert_eq!(out, [49_151, 16_384, 58_982, 6_553]);
        assert_eq!(st.clipped_samples, 0);
    }

    #[test]
    fn gain_zero_produces_silence_but_advances() {
        let mut st = track_state(&[0.9, -0.9, 0.9, -0.9], 44_100, 2, 2, 0.0);
        let mut out = [9.0f32; 4];
        st.render(&mut out);
        assert_eq!(out, [0.0; 4]);
        assert_eq!(st.position, 2);
        assert_eq!(st.clipped_samples, 0);
    }

    #[test]
    fn render_finishes_at_end_and_outputs_silence() {
        let mut st = track_state(&[0.5, 0.5], 48_000, 2, 2, 0.2);
        let mut out = [9.0f32; 8]; // 4 frames requested, 1 available
        st.render(&mut out);
        assert!((out[0] - 0.1).abs() < 1e-6);
        assert!((out[1] - 0.1).abs() < 1e-6);
        assert_eq!(&out[2..], &[0.0; 6]);
        assert!(st.finished);
        assert_eq!(st.position, 1);
        assert_eq!(st.track_played_frames, 1);
        // Further renders are silent and do not advance.
        let mut out2 = [9.0f32; 4];
        st.render(&mut out2);
        assert_eq!(out2, [0.0; 4]);
        assert_eq!(st.position, 1);
        assert_eq!(st.track_played_frames, 1);
    }

    #[test]
    fn paused_and_muted_render_silence_without_advancing() {
        let mut st = track_state(&[0.5, -0.5, 0.25, -0.25], 44_100, 2, 2, 1.0);
        st.paused = true;
        let mut out = [9.0f32; 4];
        st.render(&mut out);
        assert_eq!(out, [0.0; 4]);
        assert_eq!(st.position, 0);
        assert_eq!(st.track_played_frames, 0);

        st.paused = false;
        st.muted = true;
        let mut out = [9.0f32; 4];
        st.render(&mut out);
        assert_eq!(out, [0.0; 4]);
        assert_eq!(st.position, 0);

        // A partial trailing frame is silenced, not rendered.
        st.muted = false;
        let mut out = [9.0f32; 5];
        st.render(&mut out);
        assert_eq!(out, [0.5, -0.5, 0.25, -0.25, 0.0]);
        assert_eq!(st.position, 2);
    }

    #[test]
    fn channel_mode_pairs() {
        assert_eq!(ChannelMode::for_pair(2, 2), ChannelMode::Direct);
        assert_eq!(ChannelMode::for_pair(1, 2), ChannelMode::MonoToAll);
        assert_eq!(ChannelMode::for_pair(1, 1), ChannelMode::Direct);
        assert_eq!(ChannelMode::for_pair(2, 1), ChannelMode::DownmixToMono);
        assert_eq!(ChannelMode::for_pair(4, 2), ChannelMode::TakeFront);
        assert_eq!(ChannelMode::for_pair(2, 4), ChannelMode::PadSilence);
        assert_eq!(ChannelMode::for_pair(6, 1), ChannelMode::DownmixToMono);
    }

    #[test]
    fn render_maps_channels() {
        // mono -> stereo duplicates
        let mut st = track_state(&[0.5, -0.25], 44_100, 1, 2, 1.0);
        let mut out = [0.0f32; 4];
        st.render(&mut out);
        assert_eq!(out, [0.5, 0.5, -0.25, -0.25]);

        // stereo -> mono averages
        let mut st = track_state(&[0.5, -0.25, 0.5, 0.25], 44_100, 2, 1, 1.0);
        let mut out = [0.0f32; 2];
        st.render(&mut out);
        assert!((out[0] - 0.125).abs() < 1e-6);
        assert!((out[1] - 0.375).abs() < 1e-6);

        // stereo -> 4 channels pads with silence
        let mut st = track_state(&[0.5, -0.5], 44_100, 2, 4, 1.0);
        let mut out = [9.0f32; 4];
        st.render(&mut out);
        assert_eq!(out, [0.5, -0.5, 0.0, 0.0]);

        // 4 channels -> stereo keeps the leading pair
        let mut st = track_state(&[0.1, 0.2, 0.3, 0.4], 44_100, 4, 2, 1.0);
        let mut out = [0.0f32; 2];
        st.render(&mut out);
        assert_eq!(out, [0.1, 0.2]);
    }

    #[test]
    fn non_finite_source_samples_become_silence() {
        let mut st = track_state(&[f32::NAN, 0.5, f32::INFINITY, -0.5], 44_100, 2, 2, 1.0);
        let mut out = [9.0f32; 4];
        st.render(&mut out);
        assert_eq!(out, [0.0, 0.5, 0.0, -0.5]);
        assert_eq!(st.clipped_samples, 0);
        assert_eq!(st.peak_abs, 0.5);
    }

    #[test]
    fn seek_clamps_and_rejects_invalid() {
        let mut st = track_state(&[0.1; 200], 100, 1, 1, 0.2); // 200 frames @ 100 Hz = 2 s
        assert_eq!(st.total_frames, 200);
        let out = st.seek_to_seconds(0.5).unwrap();
        assert_eq!(out.frame, 50);
        assert!(!out.clamped);
        assert_eq!(st.position, 50);
        assert!((st.position_ms() - 500.0).abs() < 1e-9);

        let out = st.seek_to_seconds(99.0).unwrap();
        assert_eq!(out.frame, 200);
        assert_eq!(out.requested_frame, 9900);
        assert!(out.clamped);
        assert!(out.at_end);
        assert!(st.finished);

        // Seeking back re-opens the track after it finished.
        let out = st.seek_to_seconds(0.25).unwrap();
        assert_eq!(out.frame, 25);
        assert!(!out.at_end);
        assert!(!st.finished);

        assert!(st.seek_to_seconds(-0.1).is_err());
        assert!(st.seek_to_seconds(f64::NAN).is_err());
        assert!(st.seek_to_seconds(f64::INFINITY).is_err());
        assert_eq!(st.position, 25, "failed seeks leave the position untouched");
    }

    #[test]
    fn load_track_resets_position_and_finished() {
        let mut st = RenderState::new(0.2);
        st.load_track(Arc::from(vec![0.5f32; 10]), 44_100, 2, 2);
        assert_eq!(st.total_frames, 5);
        assert!(!st.finished);
        assert_eq!(st.position, 0);
        let mut out = [0.0f32; 10];
        st.muted = false;
        st.render(&mut out);
        st.paused = true;
        st.load_track(Arc::from(vec![0.25f32; 4]), 48_000, 2, 2);
        assert_eq!(st.total_frames, 2);
        assert_eq!(st.position, 0);
        assert_eq!(st.track_played_frames, 0);
        assert!(!st.paused, "a newly loaded track always starts playing");
        assert_eq!(st.session_played_frames, 5, "session counter is preserved");
        assert_eq!(st.sample_rate, 48_000);
        assert_eq!(st.session_played_frames, 5);
        // The new track plays from its own start with the state's gain (0.2):
        // 2 stereo frames of 0.25 -> 4 output samples of 0.05, then silence.
        let mut out = [0.0f32; 6];
        st.render(&mut out);
        assert_eq!(out, [0.05, 0.05, 0.05, 0.05, 0.0, 0.0]);
        assert!(st.finished);
    }

    #[test]
    fn queue_order_without_loop_and_with_loop() {
        let mut q = Queue::new(3, false).unwrap();
        assert_eq!(q.index(), 0);
        assert_eq!(q.peek_next(), Some(1));
        assert!(q.advance(1));
        assert_eq!(q.peek_next(), Some(2));
        assert!(q.advance(2));
        assert_eq!(q.peek_next(), None);
        assert!(!q.advance(3));
        assert_eq!(q.index(), 2);

        let mut q = Queue::new(3, true).unwrap();
        assert_eq!(q.peek_next(), Some(1));
        q.advance(2);
        assert_eq!(q.peek_next(), Some(0), "looping wraps after the last track");
        assert!(q.advance(0));
        assert_eq!(q.index(), 0);

        let single = Queue::new(1, true).unwrap();
        assert_eq!(single.peek_next(), Some(0));
        let single_once = Queue::new(1, false).unwrap();
        assert_eq!(single_once.peek_next(), None);
        assert!(Queue::new(0, true).is_none());
    }

    #[test]
    fn command_parsing() {
        assert_eq!(parse_command("pause"), Ok(Command::Pause));
        assert_eq!(parse_command("  PAUSE  "), Ok(Command::Pause));
        assert_eq!(parse_command("resume"), Ok(Command::Resume));
        assert_eq!(parse_command("next"), Ok(Command::Next));
        assert_eq!(parse_command("quit"), Ok(Command::Quit));
        assert_eq!(parse_command("status"), Ok(Command::Status));
        assert_eq!(parse_command("seek 0.75"), Ok(Command::Seek(0.75)));
        assert_eq!(parse_command("seek 2"), Ok(Command::Seek(2.0)));
        assert_eq!(parse_command("seek  1.5 "), Ok(Command::Seek(1.5)));
        assert!(parse_command("seek").is_err());
        assert!(parse_command("seek -1").is_err());
        assert!(parse_command("seek NaN").is_err());
        assert!(parse_command("seek inf").is_err());
        assert!(parse_command("seek abc").is_err());
        assert!(parse_command("seek 1 2").is_err());
        assert!(parse_command("pause now").is_err());
        assert!(parse_command("volume 3").is_err());
        assert!(parse_command("").is_err());
    }

    fn script_for_fixture() -> ScriptedDemo {
        // 1.5 s at 44.1 kHz = 66150 frames; start at 0.25 s, seek to 0.75 s.
        ScriptedDemo::for_track(66_150, 44_100)
    }

    #[test]
    fn scripted_demo_geometry() {
        let demo = script_for_fixture();
        assert_eq!(demo.start_frame, 11_025);
        assert_eq!(demo.seek_frame, 33_075);
        assert!((demo.seek_seconds - 0.75).abs() < 1e-12);
        assert_eq!(demo.pause_hold, Duration::from_millis(250));
        assert_eq!(demo.post_seek_hold, Duration::from_millis(150));
        assert!(!demo.is_done());

        // Short track: start is clamped below the track length.
        let short = ScriptedDemo::for_track(10, 44_100);
        assert_eq!(short.start_frame, 2);
        assert_eq!(short.seek_frame, 5);
        assert_eq!(ScriptedDemo::for_track(0, 44_100).skipped_reason, None);
    }

    #[test]
    fn scripted_demo_runs_pause_seek_resume() {
        let mut demo = script_for_fixture();
        let t0 = Duration::from_millis(100);

        // Not yet at the trigger position.
        assert_eq!(demo.tick(t0, 0, 11_024, false, false, 66_150, 44_100), None);
        // Reaches the trigger -> pause.
        assert_eq!(
            demo.tick(
                t0 + Duration::from_millis(1),
                0,
                11_025,
                false,
                false,
                66_150,
                44_100
            ),
            Some(ScriptAction::Pause)
        );
        // Paused position stays fixed during the hold.
        let paused_at = t0 + Duration::from_millis(1);
        assert_eq!(
            demo.tick(
                paused_at + Duration::from_millis(100),
                0,
                11_025,
                true,
                false,
                66_150,
                44_100
            ),
            None
        );
        assert_eq!(
            demo.tick(
                paused_at + Duration::from_millis(249),
                0,
                11_025,
                true,
                false,
                66_150,
                44_100
            ),
            None
        );
        // Hold elapsed -> seek to the middle.
        assert_eq!(
            demo.tick(
                paused_at + Duration::from_millis(250),
                0,
                11_025,
                true,
                false,
                66_150,
                44_100
            ),
            Some(ScriptAction::Seek(0.75))
        );
        assert_eq!(demo.paused_delta_frames, Some(0));
        // Still paused at the seek target; no resume before the post-seek hold ends.
        assert_eq!(
            demo.tick(
                paused_at + Duration::from_millis(300),
                0,
                33_075,
                true,
                false,
                66_150,
                44_100
            ),
            None
        );
        assert_eq!(
            demo.tick(
                paused_at + Duration::from_millis(400),
                0,
                33_075,
                true,
                false,
                66_150,
                44_100
            ),
            Some(ScriptAction::Resume)
        );
        assert_eq!(demo.frame_after_seek, Some(33_075));
        assert!(demo.is_done());
        assert!(demo.completed());
        assert_eq!(demo.paused_delta_frames, Some(0));
        // No further actions.
        assert_eq!(
            demo.tick(
                paused_at + Duration::from_secs(10),
                0,
                33_075,
                false,
                false,
                66_150,
                44_100
            ),
            None
        );
    }

    #[test]
    fn scripted_demo_detects_movement_while_paused() {
        let mut demo = script_for_fixture();
        let now = Duration::from_millis(10);
        assert_eq!(
            demo.tick(now, 0, 20_000, false, false, 66_150, 44_100),
            Some(ScriptAction::Pause)
        );
        // Position moved 5 frames while paused -> recorded as violation evidence.
        assert_eq!(
            demo.tick(
                now + demo.pause_hold,
                0,
                20_005,
                true,
                false,
                66_150,
                44_100
            ),
            Some(ScriptAction::Seek(0.75))
        );
        assert_eq!(demo.paused_delta_frames, Some(5));
    }

    #[test]
    fn scripted_demo_skips_when_track_is_past_or_finished() {
        let mut demo = script_for_fixture();
        let now = Duration::from_millis(5);
        assert_eq!(demo.tick(now, 0, 66_150, false, true, 66_150, 44_100), None);
        assert!(demo.is_done());
        assert_eq!(
            demo.skipped_reason,
            Some("track_finished_before_script_started")
        );
        assert!(!demo.completed());

        let mut demo = script_for_fixture();
        assert_eq!(demo.tick(now, 1, 100, false, false, 66_150, 44_100), None);
        assert_eq!(
            demo.skipped_reason,
            Some("track_changed_before_script_started")
        );
        assert!(!demo.completed());
    }

    #[test]
    fn scripted_demo_start_scales_with_rate() {
        // 96 kHz fixture: start at 0.25 s (24000 frames), seek to middle (72000 frames = 0.75 s).
        let demo = ScriptedDemo::for_track(144_000, 96_000);
        assert_eq!(demo.start_frame, 24_000);
        assert_eq!(demo.seek_frame, 72_000);
        assert!((demo.seek_seconds - 0.75).abs() < 1e-12);
        // 10 s track: start is capped at 0.25 s rather than a full quarter.
        let demo = ScriptedDemo::for_track(441_000, 44_100);
        assert_eq!(demo.start_frame, 11_025);
        assert_eq!(demo.seek_frame, 220_500);
    }

    #[test]
    fn plan_stream_prefers_source_channels_and_f32() {
        let ranges = [
            FormatRange {
                format: OutputFormat::F32,
                channels: 2,
                min_rate: 8_000,
                max_rate: 384_000,
            },
            FormatRange {
                format: OutputFormat::I16,
                channels: 2,
                min_rate: 8_000,
                max_rate: 384_000,
            },
            FormatRange {
                format: OutputFormat::U16,
                channels: 2,
                min_rate: 8_000,
                max_rate: 384_000,
            },
        ];
        let plan = plan_stream(&ranges, 96_000, 2, 2, None).unwrap();
        assert_eq!(
            plan.sample_rate, 96_000,
            "stream rate always equals the source rate"
        );
        assert_eq!(plan.channels, 2);
        assert_eq!(plan.format, OutputFormat::F32);
        assert_eq!(plan.channel_mode, ChannelMode::Direct);
        assert!(!plan.used_device_default_channels);
    }

    #[test]
    fn plan_stream_honours_requested_format_and_falls_back_in_order() {
        let ranges = [
            FormatRange {
                format: OutputFormat::I16,
                channels: 2,
                min_rate: 44_100,
                max_rate: 48_000,
            },
            FormatRange {
                format: OutputFormat::U16,
                channels: 2,
                min_rate: 44_100,
                max_rate: 48_000,
            },
        ];
        // f32 not advertised -> best available is i16.
        let plan = plan_stream(&ranges, 48_000, 2, 2, None).unwrap();
        assert_eq!(plan.format, OutputFormat::I16);
        // Explicit u16 is honoured.
        let plan = plan_stream(&ranges, 48_000, 2, 2, Some(OutputFormat::U16)).unwrap();
        assert_eq!(plan.format, OutputFormat::U16);
        // Explicit f32 is not available -> error, no silent switch to another format.
        let err = plan_stream(&ranges, 48_000, 2, 2, Some(OutputFormat::F32)).unwrap_err();
        assert!(
            err.contains("f32"),
            "error mentions the requested format: {err}"
        );
        assert!(err.contains("no supported output configuration"));
    }

    #[test]
    fn plan_stream_errors_instead_of_resampling() {
        let ranges = [FormatRange {
            format: OutputFormat::F32,
            channels: 2,
            min_rate: 44_100,
            max_rate: 48_000,
        }];
        // 96 kHz is outside the advertised range: must fail, never resample.
        let err = plan_stream(&ranges, 96_000, 2, 2, None).unwrap_err();
        assert!(err.contains("sample_rate=96000"));
        assert!(err.contains("No application resampling"));
        // 44.1 kHz is inside the range -> accepted at source rate.
        let plan = plan_stream(&ranges, 44_100, 2, 2, None).unwrap();
        assert_eq!(plan.sample_rate, 44_100);
        assert_eq!(plan.format, OutputFormat::F32);
    }

    #[test]
    fn plan_stream_channel_fallback() {
        // Device only advertises its default stereo configuration; a mono source
        // is opened as stereo and mapped (mono_to_all) instead of failing.
        let ranges = [FormatRange {
            format: OutputFormat::F32,
            channels: 2,
            min_rate: 44_100,
            max_rate: 96_000,
        }];
        let plan = plan_stream(&ranges, 44_100, 1, 2, None).unwrap();
        assert_eq!(plan.channels, 2);
        assert_eq!(plan.channel_mode, ChannelMode::MonoToAll);
        assert!(plan.used_device_default_channels);

        // Device advertises the mono configuration -> kept as mono, no mapping.
        let ranges = [
            FormatRange {
                format: OutputFormat::F32,
                channels: 1,
                min_rate: 8_000,
                max_rate: 96_000,
            },
            FormatRange {
                format: OutputFormat::F32,
                channels: 2,
                min_rate: 8_000,
                max_rate: 96_000,
            },
        ];
        let plan = plan_stream(&ranges, 44_100, 1, 2, None).unwrap();
        assert_eq!(plan.channels, 1);
        assert_eq!(plan.channel_mode, ChannelMode::Direct);
        assert!(!plan.used_device_default_channels);

        // 4-channel source on a stereo-only device -> take_front mapping.
        let ranges = [FormatRange {
            format: OutputFormat::F32,
            channels: 2,
            min_rate: 44_100,
            max_rate: 48_000,
        }];
        let plan = plan_stream(&ranges, 44_100, 4, 2, None).unwrap();
        assert_eq!(plan.channels, 2);
        assert_eq!(plan.channel_mode, ChannelMode::TakeFront);
    }

    #[test]
    fn plan_stream_empty_ranges_is_an_error() {
        let err = plan_stream(&[], 44_100, 2, 2, None).unwrap_err();
        assert!(err.contains("not advertised"));
    }

    #[test]
    fn eq_render_applies_before_gain_and_clip_stats() {
        use crate::dsp::EqProcessor;
        let settings = EqSettings::new(
            true,
            vec![0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 0.0, 0.0, 0.0, 0.0],
            0.0,
        )
        .unwrap();
        let rate = 48_000u32;
        let samples: Vec<f32> = (0..64)
            .map(|i| {
                (2.0 * std::f64::consts::PI * 1000.0 * i as f64 / rate as f64).sin() as f32 * 0.5
            })
            .collect();
        let mut st = track_state(&samples, rate, 1, 1, 2.0);
        st.set_eq(settings.clone());
        assert!(st.eq.is_active());
        let mut out = vec![0.0f32; samples.len()];
        st.render(&mut out);

        let mut reference = EqProcessor::default();
        reference.prepare(rate, 1).unwrap();
        reference.set_settings(settings);
        let mut expected = Vec::with_capacity(samples.len());
        let mut expected_peak = 0.0f32;
        let mut expected_clipped = 0u64;
        for &sample in &samples {
            let scaled = reference.process(0, sample) * 2.0;
            expected_peak = expected_peak.max(scaled.abs());
            if scaled.abs() > 1.0 {
                expected_clipped += 1;
            }
            expected.push(scaled.clamp(-1.0, 1.0));
        }
        assert_eq!(out, expected, "EQ output feeds gain then hard clipping");
        assert_eq!(st.clipped_samples, expected_clipped);
        assert!(
            expected_clipped > 3,
            "test should exercise clipping after EQ"
        );
        assert_eq!(
            st.peak_abs, expected_peak,
            "peak is measured after EQ and gain"
        );
        assert_eq!(st.position, samples.len() as u64);
    }

    #[test]
    fn eq_bypass_preserves_render_bit_exactly() {
        let samples = [0.5f32, -0.5, 0.8, -0.8, 0.123_456_79, -0.000_1, 0.0, 1.0];
        let mut st = track_state(&samples, 48_000, 2, 2, 1.0);
        assert!(st.eq.bypass());
        assert!(!st.eq.is_active());
        assert!(st.eq.settings().bypass());
        let mut out = [0.0f32; 8];
        st.render(&mut out);
        assert_eq!(out, samples, "default flat EQ must be a transparent bypass");
        assert_eq!(st.peak_abs, 1.0);
        assert_eq!(st.clipped_samples, 0);

        // Explicit flat settings are equally transparent.
        let mut st = track_state(&samples, 48_000, 2, 2, 1.0);
        st.set_eq(EqSettings::flat());
        assert!(st.eq.bypass());
        let mut out = [0.0f32; 8];
        st.render(&mut out);
        assert_eq!(out, samples);

        // Disabled non-flat settings bypass the whole chain.
        let mut st = track_state(&samples, 48_000, 2, 2, 1.0);
        st.set_eq(EqSettings::new(false, vec![12.0; 10], 12.0).unwrap());
        assert!(st.eq.bypass());
        assert!(!st.eq.is_active());
        let mut out = [0.0f32; 8];
        st.render(&mut out);
        assert_eq!(out, samples);
    }

    #[test]
    fn eq_settings_set_before_load_track_apply_to_first_track() {
        use crate::dsp::EqProcessor;
        let settings = EqSettings::new(
            true,
            vec![0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 0.0, 0.0, 0.0, 0.0],
            0.0,
        )
        .unwrap();
        let rate = 48_000u32;
        let samples: Vec<f32> = (0..32)
            .map(|i| {
                (2.0 * std::f64::consts::PI * 1000.0 * i as f64 / rate as f64).sin() as f32 * 0.25
            })
            .collect();
        let mut st = RenderState::new(1.0);
        st.set_eq(settings.clone());
        assert!(st.eq.is_active());
        st.load_track(Arc::from(samples.clone()), rate, 1, 1);
        st.muted = false;
        assert!(st.eq.is_active());
        let mut out = vec![0.0f32; samples.len()];
        st.render(&mut out);
        let mut reference = EqProcessor::default();
        reference.prepare(rate, 1).unwrap();
        reference.set_settings(settings);
        for (i, &sample) in samples.iter().enumerate() {
            assert_eq!(out[i], reference.process(0, sample), "frame {i}");
        }
        assert_ne!(out, samples, "active EQ must alter the signal at 1 kHz");
    }

    #[test]
    fn eq_seek_resets_filter_state_and_failed_seek_does_not() {
        let settings = EqSettings::new(
            true,
            vec![0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 0.0, 0.0, 0.0, 0.0],
            0.0,
        )
        .unwrap();
        let rate = 48_000u32;
        let samples = [1.0f32, 0.0, 0.5, -0.25, 0.0, 0.0, 0.0, 0.0];
        // Reference: uninterrupted playback for the first 4 frames.
        let mut full = track_state(&samples, rate, 1, 1, 1.0);
        full.set_eq(settings.clone());
        let mut full_out = [0.0f32; 4];
        full.render(&mut full_out);

        // First 2 frames, successful seek back to 0, same 2 frames again.
        let mut st = track_state(&samples, rate, 1, 1, 1.0);
        st.set_eq(settings.clone());
        let mut first = [0.0f32; 2];
        st.render(&mut first);
        st.seek_to_seconds(0.0).unwrap();
        let mut again = [0.0f32; 2];
        st.render(&mut again);
        assert_eq!(first.as_slice(), &full_out[..2]);
        assert_eq!(again, first, "successful seek must clear EQ history");

        // Failed seeks leave the filter history untouched.
        let mut st = track_state(&samples, rate, 1, 1, 1.0);
        st.set_eq(settings);
        let mut first_two = [0.0f32; 2];
        st.render(&mut first_two);
        assert!(st.seek_to_seconds(-0.1).is_err());
        assert!(st.seek_to_seconds(f64::NAN).is_err());
        let mut next_two = [0.0f32; 2];
        st.render(&mut next_two);
        assert_eq!(
            next_two.as_slice(),
            &full_out[2..4],
            "failed seek must not reset EQ state"
        );
    }

    #[test]
    fn eq_load_track_resets_history_and_recomputes_at_new_rate() {
        use crate::dsp::EqProcessor;
        let settings = EqSettings::new(
            true,
            vec![0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 0.0, 0.0, 0.0, 0.0],
            0.0,
        )
        .unwrap();
        let samples = [0.5f32, 0.0, 0.5, -0.25];
        let mut st = track_state(&samples, 48_000, 1, 1, 1.0);
        st.set_eq(settings.clone());
        let mut warmup = [0.0f32; 4];
        st.render(&mut warmup);
        st.load_track(Arc::from(samples.to_vec()), 96_000, 1, 1);
        st.muted = false;
        let mut at_96k = [0.0f32; 2];
        st.render(&mut at_96k);
        let mut reference = EqProcessor::default();
        reference.prepare(96_000, 1).unwrap();
        reference.set_settings(settings.clone());
        let expected = [
            reference.process(0, samples[0]),
            reference.process(0, samples[1]),
        ];
        assert_eq!(
            at_96k, expected,
            "load_track must prepare/recompute/reset the EQ"
        );
        let mut reference_48k = EqProcessor::default();
        reference_48k.prepare(48_000, 1).unwrap();
        reference_48k.set_settings(settings);
        assert_ne!(
            at_96k[0],
            reference_48k.process(0, samples[0]),
            "coefficients must follow the new sample rate"
        );
    }

    #[test]
    fn eq_set_eq_resets_history_at_current_sample_rate() {
        use crate::dsp::EqProcessor;
        let settings = EqSettings::new(
            true,
            vec![0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 0.0, 0.0, 0.0, 0.0],
            0.0,
        )
        .unwrap();
        let rate = 48_000u32;
        let samples = [0.0f32, 1.0, 0.5, -0.25, 0.0, 0.0, 0.0, 0.0];
        let mut st = track_state(&samples, rate, 1, 1, 1.0);
        st.set_eq(settings.clone());
        let mut warmup = [0.0f32; 2];
        st.render(&mut warmup);
        // Re-applying settings clears the history: frames 2..4 must equal a
        // fresh chain fed samples[2..4].
        st.set_eq(settings.clone());
        let mut rest = [0.0f32; 2];
        st.render(&mut rest);
        let mut reference = EqProcessor::default();
        reference.prepare(rate, 1).unwrap();
        reference.set_settings(settings);
        let expected = [
            reference.process(0, samples[2]),
            reference.process(0, samples[3]),
        ];
        assert_eq!(rest, expected, "set_eq must reset filter history");
        assert_eq!(st.position, 4);
        assert_eq!(st.sample_rate, rate);
        assert_eq!(st.stream_channels, 1);
        assert_eq!(st.gain, 1.0);
    }

    #[test]
    fn eq_render_keeps_channels_independent() {
        let settings = EqSettings::new(
            true,
            vec![0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 0.0, 0.0, 0.0, 0.0],
            0.0,
        )
        .unwrap();
        // Stereo: left impulse at frame 0, right always silent. The impulse
        // stays below full scale so the +6 dB boost does not hit output clipping.
        let samples = [0.5f32, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
        let mut st = track_state(&samples, 48_000, 2, 2, 1.0);
        st.set_eq(settings);
        let mut out = [0.0f32; 8];
        st.render(&mut out);
        assert_ne!(out[0], 0.5, "left channel must be filtered");
        for frame in 0..4 {
            assert_eq!(
                out[frame * 2 + 1],
                0.0,
                "right channel must stay silent (independent state)"
            );
        }
        assert_ne!(out[2], 0.0, "left channel filter rings into the next frame");
    }
}
