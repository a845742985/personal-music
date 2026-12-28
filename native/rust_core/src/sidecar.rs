//! FFmpeg sidecar discovery and decoding for APE / Opus / Ogg (Opus) files.
//!
//! The product never links FFmpeg: APE and Opus are decoded by a separate,
//! LGPL-only FFmpeg executable pair (ffmpeg.exe + ffprobe.exe). This module
//! finds that pair, asks ffprobe for the source sample rate / channel count
//! (plus container/codec names for extension validation), then streams
//! 'ffmpeg -f f32le' output into interleaved f32 samples.
//!
//! Errors only mention the input file name and a safe reason (or sanitized
//! container/codec tokens from ffprobe); they never contain directory paths or
//! raw child-process stderr.

use std::ffi::OsStr;
use std::io::{self, Read};
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdout, Command, ExitStatus, Stdio};
use std::sync::Arc;
use std::sync::mpsc::{self, RecvTimeoutError};
use std::thread;
use std::time::{Duration, Instant};

use anyhow::{Result, anyhow, bail};
use serde_json::Value;

use crate::decode::DecodedTrack;
use crate::logging::display_name;

/// Environment variable overriding sidecar discovery: a directory containing
/// ffmpeg.exe + ffprobe.exe, or a path to ffmpeg(.exe).
pub const SIDECAR_ENV: &str = "PM_FFMPEG_SIDECAR";
/// Sidecar decoder binary file name.
pub const FFMPEG_FILE: &str = "ffmpeg.exe";
/// Sidecar metadata probe binary file name.
pub const FFPROBE_FILE: &str = "ffprobe.exe";
const SIDECAR_LABEL: &str = "FFmpeg sidecar";
/// Wall-clock limit for the ffprobe metadata query.
const FFPROBE_TIMEOUT: Duration = Duration::from_secs(30);
/// Wall-clock limit for decoding one whole file (generous for long lossless tracks).
const DECODE_TIMEOUT: Duration = Duration::from_secs(300);
/// Upper bound on captured stderr: only checked for emptiness, never shown.
const MAX_STDERR_BYTES: usize = 8 * 1024;
/// Metadata sanity bounds (guards against absurd ffprobe values and allocations).
const MAX_SAMPLE_RATE: u64 = 1_536_000;
const MAX_CHANNELS: u64 = 64;
/// Allowed difference between decoded length and ffprobe's container duration.
/// APE is lossless with an exact duration; Ogg Opus container duration includes
/// pre-skip / end padding (measured about 6.5 ms for our 1.5 s fixture).
const DURATION_TOLERANCE_APE_SECS: f64 = 0.05;
const DURATION_TOLERANCE_OGG_SECS: f64 = 0.25;

/// The extension family routed to the sidecar.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum SidecarKind {
    /// .ape (Monkey's Audio).
    Ape,
    /// .opus (Ogg Opus).
    Opus,
    /// .ogg (sidecar's ogg demuxer + opus decoder).
    Ogg,
}

impl SidecarKind {
    fn extension(self) -> &'static str {
        match self {
            Self::Ape => ".ape",
            Self::Opus => ".opus",
            Self::Ogg => ".ogg",
        }
    }

    fn expected_format(self) -> &'static str {
        match self {
            Self::Ape => "ape",
            Self::Opus | Self::Ogg => "ogg",
        }
    }

    fn expected_format_label(self) -> &'static str {
        match self {
            Self::Ape => "APE",
            Self::Opus | Self::Ogg => "Ogg",
        }
    }

    fn expected_codec(self) -> &'static str {
        match self {
            Self::Ape => "ape",
            Self::Opus | Self::Ogg => "opus",
        }
    }

    fn probe_failure_kind(self) -> &'static str {
        match self {
            Self::Ape => "APE",
            Self::Opus | Self::Ogg => "Ogg Opus",
        }
    }

    fn duration_tolerance_secs(self) -> f64 {
        match self {
            Self::Ape => DURATION_TOLERANCE_APE_SECS,
            Self::Opus | Self::Ogg => DURATION_TOLERANCE_OGG_SECS,
        }
    }
}

/// Resolved sidecar executable paths.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SidecarPaths {
    /// ffmpeg.exe.
    pub ffmpeg: PathBuf,
    /// ffprobe.exe (normally in the same directory as ffmpeg.exe).
    pub ffprobe: PathBuf,
}

impl SidecarPaths {
    /// Resolve ffmpeg.exe and ffprobe.exe.
    ///
    /// Lookup order:
    /// 1. PM_FFMPEG_SIDECAR (authoritative when set): a directory containing
    ///    ffmpeg.exe, a path to ffmpeg.exe, or a path without the .exe suffix.
    ///    An invalid override fails instead of silently falling back.
    ///    ffprobe.exe is taken from the same directory.
    /// 2. <exe_dir>/ffmpeg.exe (beside the application executable).
    /// 3. <exe_dir>/ffmpeg/ffmpeg.exe (reserved packaging layout).
    ///
    /// Errors name the missing files but never include directory paths.
    pub fn discover() -> Result<Self> {
        let env_override = std::env::var_os(SIDECAR_ENV).map(PathBuf::from);
        let exe_dir = std::env::current_exe()
            .ok()
            .and_then(|path| path.parent().map(Path::to_path_buf));
        Self::discover_from(env_override.as_deref(), exe_dir.as_deref())
    }

    fn discover_from(env_override: Option<&Path>, exe_dir: Option<&Path>) -> Result<Self> {
        let env_override =
            env_override.filter(|path| !path.as_os_str().to_string_lossy().trim().is_empty());
        if let Some(value) = env_override {
            let ffmpeg = ffmpeg_from_override(value)?;
            let ffprobe =
                ffprobe_beside(&ffmpeg).ok_or_else(|| anyhow!("{}", missing_ffprobe_error()))?;
            return Ok(Self { ffmpeg, ffprobe });
        }

        let Some(exe_dir) = exe_dir else {
            bail!("{}", not_found_error());
        };
        let layouts = [
            exe_dir.join(FFMPEG_FILE),
            exe_dir.join("ffmpeg").join(FFMPEG_FILE),
        ];
        let mut ffmpeg_found = false;
        for ffmpeg in layouts {
            if ffmpeg.is_file() {
                ffmpeg_found = true;
                if let Some(ffprobe) = ffprobe_beside(&ffmpeg) {
                    return Ok(Self { ffmpeg, ffprobe });
                }
            }
        }
        if ffmpeg_found {
            bail!("{}", missing_ffprobe_error());
        }
        bail!("{}", not_found_error())
    }
}

fn ffmpeg_from_override(value: &Path) -> Result<PathBuf> {
    if value.is_dir() {
        if let Some(found) = find_in_dir(value, &[FFMPEG_FILE, "ffmpeg"]) {
            return Ok(found);
        }
        bail!("{}", override_missing_error());
    }
    if value.is_file() {
        return Ok(value.to_path_buf());
    }
    if !has_exe_extension(value) {
        let mut with_ext = value.as_os_str().to_os_string();
        with_ext.push(".exe");
        let candidate = PathBuf::from(with_ext);
        if candidate.is_file() {
            return Ok(candidate);
        }
    }
    bail!("{}", override_missing_error())
}

fn find_in_dir(dir: &Path, names: &[&str]) -> Option<PathBuf> {
    names
        .iter()
        .map(|name| dir.join(name))
        .find(|candidate| candidate.is_file())
}

fn ffprobe_beside(ffmpeg: &Path) -> Option<PathBuf> {
    let dir = ffmpeg.parent()?;
    find_in_dir(dir, &[FFPROBE_FILE, "ffprobe"])
}

fn has_exe_extension(path: &Path) -> bool {
    path.extension()
        .and_then(OsStr::to_str)
        .is_some_and(|ext| ext.eq_ignore_ascii_case("exe"))
}

fn not_found_error() -> String {
    format!(
        "{SIDECAR_LABEL} not found: {FFMPEG_FILE} and {FFPROBE_FILE} were not found; set {SIDECAR_ENV} to the sidecar directory or ffmpeg.exe, or place ffmpeg.exe and ffprobe.exe beside the application executable"
    )
}

fn missing_ffprobe_error() -> String {
    format!(
        "{SIDECAR_LABEL}: {FFPROBE_FILE} was not found beside {FFMPEG_FILE}; {SIDECAR_ENV} must point to a directory containing both executables"
    )
}

fn override_missing_error() -> String {
    format!(
        "{SIDECAR_LABEL} is not available: {FFMPEG_FILE} was not found at the {SIDECAR_ENV} location (expected a directory containing ffmpeg.exe or a path to ffmpeg.exe / ffmpeg)"
    )
}

/// Decode one .ape / .opus / .ogg file through the sidecar.
///
/// The caller routes by extension; this function discovers the sidecar,
/// validates metadata, runs the decode, and returns interleaved f32 PCM.
pub(crate) fn decode_sidecar(path: &Path, kind: SidecarKind) -> Result<DecodedTrack> {
    decode_sidecar_routed(path, kind, SidecarPaths::discover)
}

fn decode_sidecar_routed<F>(path: &Path, kind: SidecarKind, resolve: F) -> Result<DecodedTrack>
where
    F: FnOnce() -> Result<SidecarPaths>,
{
    let name = display_name(path);
    let sidecar = resolve().map_err(|err| anyhow!("{name}: {err:#}"))?;
    decode_sidecar_with_paths(path, kind, &sidecar)
}

fn decode_sidecar_with_paths(
    path: &Path,
    kind: SidecarKind,
    sidecar: &SidecarPaths,
) -> Result<DecodedTrack> {
    let name = display_name(path);
    let started = Instant::now();
    let probe = probe_stream(path, kind, sidecar, &name)?;
    let samples = decode_samples(path, kind, sidecar, &name, &probe)?;
    if samples.is_empty() {
        bail!("{name}: FFmpeg sidecar decoded zero audio frames");
    }
    let channels = usize::from(probe.channels);
    if samples.len() % channels != 0 {
        bail!(
            "{name}: FFmpeg sidecar returned an incomplete frame ({} samples for {} channels)",
            samples.len(),
            probe.channels
        );
    }
    let decoded_secs = (samples.len() / channels) as f64 / f64::from(probe.sample_rate);
    let tolerance = kind.duration_tolerance_secs();
    if (decoded_secs - probe.duration_secs).abs() > tolerance {
        bail!(
            "{name}: FFmpeg sidecar decoded {decoded_secs:.3} s but the file declares {:.3} s for {} (tolerance {tolerance:.2} s); refusing truncated or inconsistent audio",
            probe.duration_secs,
            kind.probe_failure_kind()
        );
    }
    Ok(DecodedTrack {
        sample_rate: probe.sample_rate,
        channels: probe.channels,
        samples: Arc::from(samples),
        skipped_packets: 0,
        decode_ms: started.elapsed().as_secs_f64() * 1000.0,
    })
}

#[derive(Debug, Clone, Copy, PartialEq)]
struct ProbeInfo {
    sample_rate: u32,
    channels: u16,
    duration_secs: f64,
}

fn probe_stream(
    path: &Path,
    kind: SidecarKind,
    sidecar: &SidecarPaths,
    name: &str,
) -> Result<ProbeInfo> {
    let mut command = sidecar_command(&sidecar.ffprobe);
    command
        .args([
            "-v",
            "error",
            "-select_streams",
            "a:0",
            "-show_entries",
            "stream=sample_rate,channels,codec_name:format=duration,format_name",
            "-of",
            "json",
        ])
        .arg(path)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    let child = command.spawn().map_err(|err| {
        anyhow!(
            "{name}: could not start FFmpeg sidecar {FFPROBE_FILE} ({})",
            io_reason(&err)
        )
    })?;
    let captured = run_sidecar_process(child, FFPROBE_TIMEOUT, name, FFPROBE_FILE, read_all)?;
    if !captured.status.success() {
        bail!(
            "{name}: not a valid {} file or its container does not match the {} extension (FFmpeg sidecar {FFPROBE_FILE} exited with code {})",
            kind.probe_failure_kind(),
            kind.extension(),
            exit_code_text(captured.status)
        );
    }
    parse_probe_output(&captured.output, kind, name)
}

fn read_all(mut stdout: ChildStdout) -> io::Result<Vec<u8>> {
    let mut bytes = Vec::new();
    stdout.read_to_end(&mut bytes)?;
    Ok(bytes)
}

fn decode_samples(
    path: &Path,
    kind: SidecarKind,
    sidecar: &SidecarPaths,
    name: &str,
    probe: &ProbeInfo,
) -> Result<Vec<f32>> {
    let channels = usize::from(probe.channels);
    let mut command = sidecar_command(&sidecar.ffmpeg);
    command
        .args(["-nostdin", "-hide_banner", "-v", "error", "-xerror", "-i"])
        .arg(path)
        .args([
            "-map",
            "0:a:0",
            "-vn",
            "-sn",
            "-dn",
            "-f",
            "f32le",
            "-acodec",
            "pcm_f32le",
            "-ac",
        ])
        .arg(probe.channels.to_string())
        .arg("-ar")
        .arg(probe.sample_rate.to_string())
        .arg("pipe:1")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    let child = command.spawn().map_err(|err| {
        anyhow!(
            "{name}: could not start FFmpeg sidecar {FFMPEG_FILE} ({})",
            io_reason(&err)
        )
    })?;
    let captured = run_sidecar_process(child, DECODE_TIMEOUT, name, FFMPEG_FILE, move |stdout| {
        read_f32le_stream(stdout, channels)
    })?;
    if !captured.status.success() {
        bail!(
            "{name}: FFmpeg sidecar {FFMPEG_FILE} could not decode this {} file (exit code {}); the data is corrupt or unsupported",
            kind.probe_failure_kind(),
            exit_code_text(captured.status)
        );
    }
    if !captured.stderr.is_empty() {
        // stderr content is intentionally never exposed: it can contain full
        // user paths. A non-empty error log with exit 0 is still a failed
        // decode (for example a truncated APE that FFmpeg decodes partially).
        bail!(
            "{name}: FFmpeg sidecar {FFMPEG_FILE} reported decode errors while reading this {} file; the data is corrupt, truncated, or unsupported",
            kind.probe_failure_kind()
        );
    }
    let streamed = captured.output;
    if streamed.trailing_bytes > 0 {
        bail!(
            "{name}: FFmpeg sidecar {FFMPEG_FILE} output ended with a partial frame ({} trailing bytes); refusing truncated audio",
            streamed.trailing_bytes
        );
    }
    Ok(streamed.samples)
}

/// Run a sidecar child process, draining stdout and stderr concurrently and
/// enforcing a wall-clock deadline. read_stdout decides how stdout is turned
/// into a value (probe JSON bytes or streamed f32 samples).
fn run_sidecar_process<T, F>(
    mut child: Child,
    timeout: Duration,
    name: &str,
    tool: &str,
    read_stdout: F,
) -> Result<Captured<T>>
where
    T: Send + 'static,
    F: FnOnce(ChildStdout) -> io::Result<T> + Send + 'static,
{
    let deadline = Instant::now() + timeout;
    let Some(stdout) = child.stdout.take() else {
        let _ = child.kill();
        let _ = child.wait();
        bail!("{name}: FFmpeg sidecar {tool} did not expose a stdout pipe");
    };
    let Some(stderr) = child.stderr.take() else {
        let _ = child.kill();
        let _ = child.wait();
        bail!("{name}: FFmpeg sidecar {tool} did not expose a stderr pipe");
    };
    let (done_tx, done_rx) = mpsc::channel::<()>();
    let stdout_done = done_tx.clone();
    let stdout_thread = thread::spawn(move || {
        let result = read_stdout(stdout);
        let _ = stdout_done.send(());
        result
    });
    let stderr_thread = thread::spawn(move || {
        let result = drain_bounded(stderr);
        let _ = done_tx.send(());
        result
    });

    let mut completed_readers = 0usize;
    let mut timed_out = false;
    while completed_readers < 2 {
        let remaining = deadline.saturating_duration_since(Instant::now());
        if remaining.is_zero() {
            timed_out = true;
            break;
        }
        match done_rx.recv_timeout(remaining) {
            Ok(()) => completed_readers += 1,
            Err(RecvTimeoutError::Timeout) => {
                timed_out = true;
                break;
            }
            Err(RecvTimeoutError::Disconnected) => break,
        }
    }
    if timed_out {
        let _ = child.kill();
        let _ = child.wait();
        let _ = stdout_thread.join();
        let _ = stderr_thread.join();
        bail!(
            "{name}: FFmpeg sidecar {tool} timed out after {} ms",
            timeout.as_millis()
        );
    }

    let output = match stdout_thread.join() {
        Ok(Ok(value)) => value,
        Ok(Err(err)) => {
            let _ = child.kill();
            let _ = child.wait();
            let _ = stderr_thread.join();
            bail!(
                "{name}: reading FFmpeg sidecar {tool} stdout failed ({})",
                io_reason(&err)
            );
        }
        Err(_) => {
            let _ = child.kill();
            let _ = child.wait();
            let _ = stderr_thread.join();
            bail!("{name}: FFmpeg sidecar {tool} stdout reader failed");
        }
    };
    let stderr = match stderr_thread.join() {
        Ok(Ok(bytes)) => bytes,
        Ok(Err(err)) => {
            let _ = child.kill();
            let _ = child.wait();
            bail!(
                "{name}: reading FFmpeg sidecar {tool} stderr failed ({})",
                io_reason(&err)
            );
        }
        Err(_) => {
            let _ = child.kill();
            let _ = child.wait();
            bail!("{name}: FFmpeg sidecar {tool} stderr reader failed");
        }
    };

    let status = loop {
        match child.try_wait() {
            Ok(Some(status)) => break status,
            Ok(None) => {
                if Instant::now() >= deadline {
                    let _ = child.kill();
                    let _ = child.wait();
                    bail!("{name}: FFmpeg sidecar {tool} timed out while waiting for exit");
                }
                thread::sleep(Duration::from_millis(2));
            }
            Err(err) => {
                let _ = child.kill();
                let _ = child.wait();
                bail!(
                    "{name}: waiting for FFmpeg sidecar {tool} failed ({})",
                    io_reason(&err)
                );
            }
        }
    };
    Ok(Captured {
        output,
        stderr,
        status,
    })
}

struct Captured<T> {
    output: T,
    stderr: Vec<u8>,
    status: ExitStatus,
}

fn drain_bounded(mut reader: impl Read) -> io::Result<Vec<u8>> {
    let mut kept = Vec::new();
    let mut buf = [0u8; 4096];
    loop {
        let count = match reader.read(&mut buf) {
            Ok(0) => break,
            Ok(count) => count,
            Err(err) if err.kind() == io::ErrorKind::Interrupted => continue,
            Err(err) => return Err(err),
        };
        if kept.len() < MAX_STDERR_BYTES {
            let take = (MAX_STDERR_BYTES - kept.len()).min(count);
            kept.extend_from_slice(&buf[..take]);
        }
    }
    Ok(kept)
}

struct StreamedSamples {
    samples: Vec<f32>,
    trailing_bytes: usize,
}

/// Convert little-endian f32 stdout to Vec<f32> while reading. Bytes that
/// cannot complete a whole frame (4 bytes * channels) are kept aside and
/// reported as trailing_bytes at EOF; the caller rejects a non-zero count.
fn read_f32le_stream<R: Read>(mut reader: R, channels: usize) -> io::Result<StreamedSamples> {
    let frame_bytes = match channels.checked_mul(4) {
        Some(bytes) if bytes > 0 => bytes,
        _ => {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "invalid channel count",
            ));
        }
    };
    let mut samples: Vec<f32> = Vec::new();
    let mut carry: Vec<u8> = Vec::with_capacity(frame_bytes);
    let mut buf = [0u8; 16 * 1024];
    loop {
        let count = match reader.read(&mut buf) {
            Ok(0) => break,
            Ok(count) => count,
            Err(err) if err.kind() == io::ErrorKind::Interrupted => continue,
            Err(err) => return Err(err),
        };
        append_f32le_bytes(&buf[..count], frame_bytes, &mut carry, &mut samples);
    }
    Ok(StreamedSamples {
        samples,
        trailing_bytes: carry.len(),
    })
}

fn append_f32le_bytes(
    chunk: &[u8],
    frame_bytes: usize,
    carry: &mut Vec<u8>,
    samples: &mut Vec<f32>,
) {
    let mut rest = chunk;
    if !carry.is_empty() {
        let need = frame_bytes - carry.len();
        if rest.len() < need {
            carry.extend_from_slice(rest);
            return;
        }
        carry.extend_from_slice(&rest[..need]);
        push_f32le_samples(carry, samples);
        carry.clear();
        rest = &rest[need..];
    }
    let whole = rest.len() - (rest.len() % frame_bytes);
    push_f32le_samples(&rest[..whole], samples);
    if whole < rest.len() {
        carry.extend_from_slice(&rest[whole..]);
    }
}

fn push_f32le_samples(bytes: &[u8], samples: &mut Vec<f32>) {
    debug_assert_eq!(bytes.len() % 4, 0);
    samples.reserve(bytes.len() / 4);
    for chunk in bytes.chunks_exact(4) {
        samples.push(f32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]));
    }
}

fn parse_probe_output(stdout: &[u8], kind: SidecarKind, name: &str) -> Result<ProbeInfo> {
    let root: Value = serde_json::from_slice(stdout).map_err(|_| {
        anyhow!(
            "{name}: FFmpeg sidecar {FFPROBE_FILE} returned unreadable metadata for the {} file",
            kind.extension()
        )
    })?;
    let stream = root
        .get("streams")
        .and_then(Value::as_array)
        .and_then(|streams| streams.first())
        .ok_or_else(|| {
            anyhow!(
                "{name}: FFmpeg sidecar {FFPROBE_FILE} found no audio stream in the {} file",
                kind.extension()
            )
        })?;
    let format_name = root
        .get("format")
        .and_then(|format| format.get("format_name"))
        .and_then(Value::as_str)
        .unwrap_or("");
    let codec_name = stream
        .get("codec_name")
        .and_then(Value::as_str)
        .unwrap_or("");
    let format_matches = format_name
        .split(',')
        .any(|token| token.trim().eq_ignore_ascii_case(kind.expected_format()));
    if !format_matches {
        bail!(
            "{name}: FFmpeg sidecar {FFPROBE_FILE} reports a file container that does not match the {} extension (probed '{}', expected {}; this sidecar supports APE and Ogg Opus only)",
            kind.extension(),
            sanitize_token(format_name),
            kind.expected_format_label()
        );
    }
    if !codec_name.eq_ignore_ascii_case(kind.expected_codec()) {
        bail!(
            "{name}: FFmpeg sidecar {FFPROBE_FILE} reports an audio codec that does not match the {} extension (probed '{}', expected '{}'; this sidecar decodes only APE and Opus)",
            kind.extension(),
            sanitize_token(codec_name),
            kind.expected_codec()
        );
    }
    let sample_rate = positive_integer(stream.get("sample_rate")).ok_or_else(|| {
        anyhow!(
            "{name}: FFmpeg sidecar {FFPROBE_FILE} reported an invalid sample rate for the {} file (expected a positive integer)",
            kind.extension()
        )
    })?;
    if sample_rate > MAX_SAMPLE_RATE {
        bail!(
            "{name}: FFmpeg sidecar {FFPROBE_FILE} reported a sample rate above {MAX_SAMPLE_RATE} Hz for the {} file",
            kind.extension()
        );
    }
    let channels = positive_integer(stream.get("channels")).ok_or_else(|| {
        anyhow!(
            "{name}: FFmpeg sidecar {FFPROBE_FILE} reported an invalid channel count for the {} file (expected a positive integer)",
            kind.extension()
        )
    })?;
    if channels > MAX_CHANNELS {
        bail!(
            "{name}: FFmpeg sidecar {FFPROBE_FILE} reported a channel count above {MAX_CHANNELS} for the {} file",
            kind.extension()
        );
    }
    let duration_secs = positive_f64(root.pointer("/format/duration")).ok_or_else(|| {
        anyhow!(
            "{name}: FFmpeg sidecar {FFPROBE_FILE} reported an invalid duration for the {} file (expected a finite positive number)",
            kind.extension()
        )
    })?;
    Ok(ProbeInfo {
        sample_rate: sample_rate as u32,
        channels: channels as u16,
        duration_secs,
    })
}

fn positive_integer(value: Option<&Value>) -> Option<u64> {
    match value? {
        Value::Number(number) => number.as_u64().filter(|value| *value > 0),
        Value::String(text) => text.trim().parse::<u64>().ok().filter(|value| *value > 0),
        _ => None,
    }
}

fn positive_f64(value: Option<&Value>) -> Option<f64> {
    let parsed = match value? {
        Value::Number(number) => number.as_f64(),
        Value::String(text) => text.trim().parse::<f64>().ok(),
        _ => None,
    };
    parsed.filter(|value| value.is_finite() && *value > 0.0)
}

fn sanitize_token(raw: &str) -> String {
    let cleaned: String = raw
        .chars()
        .filter(|ch| ch.is_ascii_alphanumeric() || matches!(ch, '_' | '-' | ',' | '.'))
        .take(32)
        .collect();
    if cleaned.is_empty() {
        "unknown".to_string()
    } else {
        cleaned
    }
}

fn sidecar_command(program: &Path) -> Command {
    let mut command = Command::new(program);
    hide_console_window(&mut command);
    command
}

#[cfg(windows)]
fn hide_console_window(command: &mut Command) {
    use std::os::windows::process::CommandExt;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    command.creation_flags(CREATE_NO_WINDOW);
}

#[cfg(not(windows))]
fn hide_console_window(_command: &mut Command) {}

fn io_reason(err: &io::Error) -> String {
    match err.raw_os_error() {
        Some(code) => format!("{:?}, OS error {code}", err.kind()),
        None => format!("{:?}", err.kind()),
    }
}

fn exit_code_text(status: ExitStatus) -> String {
    status
        .code()
        .map(|code| code.to_string())
        .unwrap_or_else(|| "terminated".to_string())
}

#[cfg(test)]
pub(crate) mod test_support {
    use std::path::{Path, PathBuf};
    use std::sync::atomic::{AtomicU64, Ordering};

    static NEXT_ID: AtomicU64 = AtomicU64::new(0);

    /// Self-cleaning unique temp directory for tests (no external crates).
    pub(crate) struct TempDir {
        path: PathBuf,
    }

    impl TempDir {
        pub(crate) fn new(tag: &str) -> Self {
            let id = NEXT_ID.fetch_add(1, Ordering::Relaxed);
            let path = std::env::temp_dir().join(format!(
                "pm_audio_sidecar_test_{}_{}_{}",
                std::process::id(),
                tag,
                id
            ));
            let _ = std::fs::remove_dir_all(&path);
            std::fs::create_dir_all(&path).expect("create temp dir");
            Self { path }
        }

        pub(crate) fn path(&self) -> &Path {
            &self.path
        }

        pub(crate) fn write(&self, relative: &str, bytes: &[u8]) -> PathBuf {
            let path = self.path.join(relative);
            if let Some(parent) = path.parent() {
                std::fs::create_dir_all(parent).expect("create temp parent");
            }
            std::fs::write(&path, bytes).expect("write temp file");
            path
        }
    }

    impl Drop for TempDir {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.path);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::decode::decode_file;
    use crate::sidecar::test_support::TempDir;
    use serde_json::json;

    fn fixtures_dir() -> PathBuf {
        PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("fixtures")
            .join("audio")
    }

    fn fixture_path(name: &str) -> PathBuf {
        fixtures_dir().join(name)
    }

    fn read_fixture_bytes(name: &str) -> Vec<u8> {
        let path = fixture_path(name);
        assert!(
            path.is_file(),
            "missing fixture {name}; run scripts/gen-audio-fixtures.ps1 first"
        );
        std::fs::read(&path).expect("read fixture")
    }

    fn decode_fixture(name: &str) -> DecodedTrack {
        let path = fixture_path(name);
        assert!(
            path.is_file(),
            "missing fixture {name}; run scripts/gen-audio-fixtures.ps1 first"
        );
        decode_file(&path).unwrap_or_else(|err| panic!("decode {name} failed: {err:#}"))
    }

    fn write_dummy_pair(temp: &TempDir) {
        temp.write(FFMPEG_FILE, b"dummy ffmpeg");
        temp.write(FFPROBE_FILE, b"dummy ffprobe");
    }

    fn probe_payload(
        format_name: &str,
        codec_name: &str,
        sample_rate: Value,
        channels: Value,
    ) -> Vec<u8> {
        probe_payload_with(
            format_name,
            codec_name,
            sample_rate,
            channels,
            json!("1.500000"),
        )
    }

    fn probe_payload_with(
        format_name: &str,
        codec_name: &str,
        sample_rate: Value,
        channels: Value,
        duration: Value,
    ) -> Vec<u8> {
        let payload = json!({
            "streams": [{
                "codec_name": codec_name,
                "sample_rate": sample_rate,
                "channels": channels
            }],
            "format": { "format_name": format_name, "duration": duration }
        });
        serde_json::to_vec(&payload).expect("serialize probe payload")
    }

    struct Chunked<'a> {
        bytes: &'a [u8],
        step: usize,
    }

    impl Read for Chunked<'_> {
        fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
            let count = self.step.min(self.bytes.len()).min(buf.len());
            buf[..count].copy_from_slice(&self.bytes[..count]);
            self.bytes = &self.bytes[count..];
            Ok(count)
        }
    }

    #[test]
    fn env_override_accepts_directory_file_and_extensionless_paths() {
        let temp = TempDir::new("override_forms");
        write_dummy_pair(&temp);
        let expected_ffmpeg = temp.path().join(FFMPEG_FILE);
        let expected_ffprobe = temp.path().join(FFPROBE_FILE);
        for form in [
            temp.path().to_path_buf(),
            expected_ffmpeg.clone(),
            temp.path().join("ffmpeg"),
        ] {
            let paths = SidecarPaths::discover_from(Some(&form), None)
                .unwrap_or_else(|err| panic!("{form:?}: {err:#}"));
            assert_eq!(paths.ffmpeg, expected_ffmpeg, "{form:?}");
            assert_eq!(paths.ffprobe, expected_ffprobe, "{form:?}");
        }
    }

    #[test]
    fn env_override_wins_over_exe_dir_and_invalid_override_does_not_fall_back() {
        let exe_dir = TempDir::new("exe_dir");
        write_dummy_pair(&exe_dir);
        let override_dir = TempDir::new("override_dir");
        write_dummy_pair(&override_dir);
        let paths =
            SidecarPaths::discover_from(Some(override_dir.path()), Some(exe_dir.path())).unwrap();
        assert_eq!(paths.ffmpeg, override_dir.path().join(FFMPEG_FILE));
        assert_eq!(paths.ffprobe, override_dir.path().join(FFPROBE_FILE));

        let missing = Path::new("Z:/not/here/secret_dir/ffmpeg.exe");
        let err = SidecarPaths::discover_from(Some(missing), Some(exe_dir.path())).unwrap_err();
        let text = format!("{err:#}");
        assert!(text.contains("FFmpeg sidecar"), "{text}");
        assert!(text.contains(FFMPEG_FILE), "{text}");
        assert!(!text.contains("secret_dir"), "env path leaked: {text}");
        assert!(!text.contains("Z:"), "env path leaked: {text}");
        let exe_text = exe_dir.path().to_string_lossy().into_owned();
        assert!(!text.contains(&exe_text), "exe dir leaked: {text}");
    }

    #[test]
    fn exe_dir_layouts_are_searched_when_env_override_is_absent() {
        let exe_dir = TempDir::new("exe_layout");
        write_dummy_pair(&exe_dir);
        exe_dir.write("ffmpeg/ffmpeg.exe", b"alt");
        exe_dir.write("ffmpeg/ffprobe.exe", b"alt");
        let paths = SidecarPaths::discover_from(None, Some(exe_dir.path())).unwrap();
        assert_eq!(paths.ffmpeg, exe_dir.path().join(FFMPEG_FILE));
        assert_eq!(paths.ffprobe, exe_dir.path().join(FFPROBE_FILE));

        let alt = TempDir::new("alt_layout");
        alt.write("ffmpeg/ffmpeg.exe", b"alt");
        alt.write("ffmpeg/ffprobe.exe", b"alt");
        let paths = SidecarPaths::discover_from(Some(Path::new("   ")), Some(alt.path())).unwrap();
        assert_eq!(paths.ffmpeg, alt.path().join("ffmpeg").join(FFMPEG_FILE));
        assert_eq!(paths.ffprobe, alt.path().join("ffmpeg").join(FFPROBE_FILE));
    }

    #[test]
    fn missing_sidecar_errors_are_explicit_and_never_leak_directories() {
        let empty = TempDir::new("no_sidecar_secret");
        let err = SidecarPaths::discover_from(None, Some(empty.path())).unwrap_err();
        let text = format!("{err:#}");
        assert!(text.contains("FFmpeg sidecar"), "{text}");
        assert!(text.contains(FFMPEG_FILE), "{text}");
        assert!(text.contains(FFPROBE_FILE), "{text}");
        assert!(
            !text.contains(empty.path().to_string_lossy().as_ref()),
            "leaked dir: {text}"
        );

        let partial = TempDir::new("partial_secret");
        partial.write(FFMPEG_FILE, b"dummy");
        let err = SidecarPaths::discover_from(Some(partial.path()), None).unwrap_err();
        let text = format!("{err:#}");
        assert!(text.contains("FFmpeg sidecar"), "{text}");
        assert!(text.contains(FFPROBE_FILE), "{text}");
        assert!(
            !text.contains(partial.path().to_string_lossy().as_ref()),
            "leaked dir: {text}"
        );

        let err = SidecarPaths::discover_from(None, None).unwrap_err();
        let text = format!("{err:#}");
        assert!(text.contains("FFmpeg sidecar"), "{text}");
        assert!(text.contains(FFMPEG_FILE), "{text}");
    }

    #[test]
    fn routed_ape_decode_without_sidecar_reports_explicit_error() {
        let empty = TempDir::new("routed_no_sidecar");
        let err = decode_sidecar_routed(
            Path::new("Z:/private_music/tone.ape"),
            SidecarKind::Ape,
            || SidecarPaths::discover_from(None, Some(empty.path())),
        )
        .unwrap_err();
        let text = format!("{err:#}");
        assert!(text.contains("tone.ape"), "{text}");
        assert!(text.contains("FFmpeg sidecar"), "{text}");
        assert!(text.contains(FFMPEG_FILE), "{text}");
        assert!(!text.contains("private_music"), "input dir leaked: {text}");
        assert!(
            !text.contains(empty.path().to_string_lossy().as_ref()),
            "sidecar dir leaked: {text}"
        );
    }

    #[test]
    fn probe_metadata_is_validated_and_container_mismatches_are_clear() {
        let ape_ok = parse_probe_output(
            &probe_payload("ape", "ape", json!("44100"), json!(2)),
            SidecarKind::Ape,
            "tone.ape",
        )
        .unwrap();
        assert_eq!(
            ape_ok,
            ProbeInfo {
                sample_rate: 44_100,
                channels: 2,
                duration_secs: 1.5
            }
        );
        for kind in [SidecarKind::Opus, SidecarKind::Ogg] {
            let ogg_ok = parse_probe_output(
                &probe_payload("ogg", "opus", json!(48000), json!(2)),
                kind,
                "tone.ogg",
            )
            .unwrap();
            assert_eq!(
                ogg_ok,
                ProbeInfo {
                    sample_rate: 48_000,
                    channels: 2,
                    duration_secs: 1.5
                }
            );
        }

        let err = parse_probe_output(
            &probe_payload("ape", "ape", json!("44100"), json!(2)),
            SidecarKind::Ogg,
            "tone.ogg",
        )
        .unwrap_err();
        let text = format!("{err:#}");
        assert!(
            text.contains("container that does not match the .ogg extension"),
            "{text}"
        );
        assert!(text.contains("probed 'ape'"), "{text}");

        let err = parse_probe_output(
            &probe_payload("ogg", "vorbis", json!("44100"), json!(2)),
            SidecarKind::Ogg,
            "tone.ogg",
        )
        .unwrap_err();
        let text = format!("{err:#}");
        assert!(
            text.contains("codec that does not match the .ogg extension"),
            "{text}"
        );
        assert!(text.contains("probed 'vorbis'"), "{text}");
        assert!(text.contains("expected 'opus'"), "{text}");

        for (rate, channels) in [
            (json!("0"), json!(2)),
            (json!("abc"), json!(2)),
            (json!("44100"), json!(0)),
            (json!("44100"), json!("two")),
            (json!("44100"), json!(65)),
            (json!("2000000"), json!(2)),
        ] {
            let err = parse_probe_output(
                &probe_payload("ape", "ape", rate.clone(), channels.clone()),
                SidecarKind::Ape,
                "tone.ape",
            )
            .unwrap_err();
            let text = format!("{err:#}");
            assert!(text.contains("tone.ape"), "{text}");
            assert!(
                text.contains("sample rate") || text.contains("channel count"),
                "{text}"
            );
        }

        for duration in [
            json!(null),
            json!(0),
            json!(-1),
            json!("0"),
            json!("-1"),
            json!("abc"),
        ] {
            let err = parse_probe_output(
                &probe_payload_with("ape", "ape", json!("44100"), json!(2), duration),
                SidecarKind::Ape,
                "tone.ape",
            )
            .unwrap_err();
            let text = format!("{err:#}");
            assert!(text.contains("invalid duration"), "{text}");
        }

        let err = parse_probe_output(
            br#"{"streams":[],"format":{"format_name":"ape"}}"#,
            SidecarKind::Ape,
            "tone.ape",
        )
        .unwrap_err();
        assert!(format!("{err:#}").contains("no audio stream"), "{err:#}");

        let err = parse_probe_output(b"not json", SidecarKind::Ape, "tone.ape").unwrap_err();
        assert!(
            format!("{err:#}").contains("unreadable metadata"),
            "{err:#}"
        );
    }

    #[test]
    fn f32le_streaming_handles_chunk_boundaries_and_reports_partial_frames() {
        let values: [f32; 6] = [0.5, -0.25, 1.0, -1.0, 0.125, 0.0];
        let mut raw = Vec::new();
        for value in values {
            raw.extend_from_slice(&value.to_le_bytes());
        }
        // Three stereo frames (24 bytes) plus 5 bytes that cannot complete a frame.
        raw.extend_from_slice(&[0xAA, 0xBB, 0xCC, 0xDD, 0xEE]);
        for step in [1usize, 2, 3, 5, 7, 8, 1024] {
            let streamed = read_f32le_stream(Chunked { bytes: &raw, step }, 2).unwrap();
            assert_eq!(streamed.samples, values, "step {step}");
            assert_eq!(streamed.trailing_bytes, 5, "step {step}");
        }

        let streamed = read_f32le_stream(&b"abc"[..], 1).unwrap();
        assert!(streamed.samples.is_empty());
        assert_eq!(streamed.trailing_bytes, 3);

        let mut mono = Vec::new();
        for value in [0.25f32, -0.5] {
            mono.extend_from_slice(&value.to_le_bytes());
        }
        mono.push(0x7F);
        let streamed = read_f32le_stream(
            Chunked {
                bytes: &mono,
                step: 3,
            },
            1,
        )
        .unwrap();
        assert_eq!(streamed.samples, [0.25, -0.5]);
        assert_eq!(streamed.trailing_bytes, 1);

        assert!(read_f32le_stream(&b""[..], 0).is_err());
    }

    #[cfg(windows)]
    #[test]
    fn timeout_kills_the_child_and_reports_a_safe_error() {
        let mut command = Command::new("ping");
        command
            .args(["-n", "6", "127.0.0.1"])
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        let child = command.spawn().expect("spawn ping helper");
        let started = Instant::now();
        let err = run_sidecar_process(
            child,
            Duration::from_millis(150),
            "timeout.ape",
            FFMPEG_FILE,
            |mut stdout| {
                let mut bytes = Vec::new();
                stdout.read_to_end(&mut bytes)?;
                Ok(bytes)
            },
        )
        .err()
        .expect("expected a timeout");
        let text = format!("{err:#}");
        assert!(text.contains("timeout.ape"), "{text}");
        assert!(text.contains("timed out"), "{text}");
        assert!(text.contains("FFmpeg sidecar"), "{text}");
        assert!(
            started.elapsed() < Duration::from_secs(3),
            "timeout cleanup took too long: {:?}",
            started.elapsed()
        );
    }

    #[test]
    #[ignore = "requires FFmpeg sidecar; set PM_FFMPEG_SIDECAR and run: cargo test --offline -- --ignored"]
    fn real_sidecar_decodes_ape_fixtures() {
        for (name, rate) in [
            ("tone_44100_stereo.ape", 44_100u32),
            ("tone_48000_stereo.ape", 48_000),
        ] {
            let track = decode_fixture(name);
            assert_eq!(track.sample_rate, rate, "{name} sample rate");
            assert_eq!(track.channels, 2, "{name} channels");
            let expected = (rate as f64 * 1.5) as u64;
            assert_eq!(track.frames(), expected, "{name} frames");
            assert_eq!(track.samples.len(), expected as usize * 2, "{name} len");
            assert_eq!(track.skipped_packets, 0, "{name}");
            let peak = track.samples.iter().fold(0.0f32, |m, v| m.max(v.abs()));
            assert!(peak > 0.7 && peak <= 0.85, "{name} peak {peak}");
            assert!(track.samples.iter().all(|v| v.is_finite()), "{name}");
            assert!(track.decode_ms.is_finite(), "{name} decode_ms");
        }
    }

    #[test]
    #[ignore = "requires FFmpeg sidecar; set PM_FFMPEG_SIDECAR and run: cargo test --offline -- --ignored"]
    fn real_sidecar_decodes_opus_fixture_with_delay_tolerance() {
        let track = decode_fixture("tone_48000_stereo.opus");
        assert_eq!(track.sample_rate, 48_000);
        assert_eq!(track.channels, 2);
        let expected = 72_000u64;
        let delta = track.frames().abs_diff(expected);
        assert!(
            delta <= 4_800,
            "opus decoded {} frames, expected about {expected} (delta {delta}; 100 ms tolerance for pre-skip/end trimming)",
            track.frames()
        );
        assert_eq!(track.samples.len() as u64, track.frames() * 2);
        assert_eq!(track.skipped_packets, 0);
        let peak = track.samples.iter().fold(0.0f32, |m, v| m.max(v.abs()));
        assert!(peak > 0.7 && peak <= 0.9, "opus peak {peak}");
        assert!(track.samples.iter().all(|v| v.is_finite()));
    }

    #[test]
    #[ignore = "requires FFmpeg sidecar; set PM_FFMPEG_SIDECAR and run: cargo test --offline -- --ignored"]
    fn real_sidecar_decodes_ogg_and_uppercase_extensions() {
        let temp = TempDir::new("sidecar_ext");
        let opus = read_fixture_bytes("tone_48000_stereo.opus");
        let ape = read_fixture_bytes("tone_44100_stereo.ape");
        for (file_name, bytes, rate) in [
            ("copy.ogg", opus.clone(), 48_000u32),
            ("copy.OPUS", opus, 48_000u32),
            ("copy.APE", ape, 44_100u32),
        ] {
            let path = temp.write(file_name, &bytes);
            let track = decode_file(&path)
                .unwrap_or_else(|err| panic!("decode {file_name} failed: {err:#}"));
            assert_eq!(track.sample_rate, rate, "{file_name}");
            assert_eq!(track.channels, 2, "{file_name}");
            assert!(
                track.frames() > 60_000,
                "{file_name} frames {}",
                track.frames()
            );
            assert!(track.samples.iter().all(|v| v.is_finite()), "{file_name}");
        }
    }

    #[test]
    #[ignore = "requires FFmpeg sidecar; set PM_FFMPEG_SIDECAR and run: cargo test --offline -- --ignored"]
    fn corrupt_truncated_and_mislabeled_files_report_safe_errors() {
        let temp = TempDir::new("sidecar_bad");
        let ape = read_fixture_bytes("tone_44100_stereo.ape");
        let opus = read_fixture_bytes("tone_48000_stereo.opus");
        let mut half_ape = ape.clone();
        half_ape.truncate(ape.len() / 2);
        let mut half_opus = opus.clone();
        half_opus.truncate(opus.len() / 2);
        let flac = read_fixture_bytes("tone_44100_stereo.flac");
        let cases: Vec<(&str, Vec<u8>)> = vec![
            (
                "garbage.ape",
                b"this is not an ape file, just garbage bytes for the sidecar".to_vec(),
            ),
            (
                "garbage.opus",
                b"this is not an ogg opus file, just garbage bytes for the sidecar".to_vec(),
            ),
            ("truncated.ape", half_ape),
            ("truncated.opus", half_opus),
            ("flac_as.ape", flac.clone()),
            ("flac_as.ogg", flac.clone()),
            ("flac_as.opus", flac),
            ("ape_as.ogg", ape.clone()),
            ("ape_as.opus", ape),
        ];
        let dir = temp.path().to_string_lossy().into_owned();
        for (file_name, bytes) in cases {
            let path = temp.write(file_name, &bytes);
            let err = match decode_file(&path) {
                Ok(_) => panic!("{file_name} unexpectedly decoded"),
                Err(err) => err,
            };
            let text = format!("{err:#}");
            assert!(text.contains(file_name), "{file_name}: {text}");
            assert!(text.contains("FFmpeg sidecar"), "{file_name}: {text}");
            assert!(!text.contains(&dir), "{file_name}: dir leaked: {text}");
            assert!(
                !text.to_ascii_lowercase().contains("invalid data found"),
                "{file_name}: raw stderr leaked: {text}"
            );
            assert!(
                !text.contains("Error opening input"),
                "{file_name}: raw stderr leaked: {text}"
            );
            assert!(
                !text.contains("[in#0"),
                "{file_name}: raw stderr leaked: {text}"
            );
        }
    }
}
