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
//!
//! Additional hardening:
//! - Bundled sidecars (beside the application executable or in `ffmpeg/`) must
//!   match the pinned SHA-256 of ffmpeg.exe and ffprobe.exe. The result is
//!   cached for the process; a mismatch is an error and never falls back. The
//!   `PM_FFMPEG_SIDECAR` override is a development/test facility and skips the
//!   pinned check (production must not set it).
//! - `.opus` / `.ogg` inputs must be structurally complete Ogg streams (OggS
//!   pages from start to EOF, sequence/BOS/EOS/granule consistency, EOS on the
//!   last page) before ffprobe/ffmpeg run. Tail-truncated Ogg Opus files are
//!   therefore rejected instead of silently decoding to a shorter track.
//! - Decoded PCM is bounded: ffprobe's duration/rate/channels are checked
//!   against `MAX_DECODED_BYTES` (1 GiB) before ffmpeg starts, and the stdout
//!   reader kills the child as soon as the output exceeds the declared
//!   duration plus a short grace period.

use std::collections::HashMap;
use std::ffi::OsStr;
use std::fs::File;
use std::io::{self, BufReader, Read};
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdout, Command, ExitStatus, Stdio};
use std::sync::mpsc::{self, RecvTimeoutError};
use std::sync::{Arc, OnceLock};
use std::thread;
use std::time::{Duration, Instant};

use anyhow::{Result, anyhow, bail};
use serde_json::Value;

use crate::decode::DecodedTrack;
use crate::hash::{self, hex_encode};
use crate::logging::display_name;

/// Development/test override for sidecar discovery: a directory containing
/// ffmpeg.exe + ffprobe.exe, or a path to ffmpeg(.exe). When set, the pinned
/// SHA-256 verification is skipped, so production builds must not set it.
pub const SIDECAR_ENV: &str = "PM_FFMPEG_SIDECAR";
/// Sidecar decoder binary file name.
pub const FFMPEG_FILE: &str = "ffmpeg.exe";
/// Sidecar metadata probe binary file name.
pub const FFPROBE_FILE: &str = "ffprobe.exe";
const SIDECAR_LABEL: &str = "FFmpeg sidecar";
const VERIFICATION_FAILED: &str = "FFmpeg sidecar verification failed";
/// SHA-256 of the bundled ffmpeg.exe (S2-01 FFmpeg 9.1 LGPL-only build).
pub const PINNED_FFMPEG_SHA256: [u8; 32] =
    decode_hex32(b"88fae6abc7d4fe1d71b7c263ccc2bfadcdc2c9ba2b0ec2cb0a6f3c26d52d52ee");
/// SHA-256 of the bundled ffprobe.exe (S2-01 FFmpeg 9.1 LGPL-only build).
pub const PINNED_FFPROBE_SHA256: [u8; 32] =
    decode_hex32(b"263767a37bed72b1706fd6f74eeae5c0919374d116342c96335ec81e8f826a1d");
/// Wall-clock limit for the ffprobe metadata query.
const FFPROBE_TIMEOUT: Duration = Duration::from_secs(30);
/// Wall-clock limit for decoding one whole file (generous for long lossless tracks).
const DECODE_TIMEOUT: Duration = Duration::from_secs(300);
/// Upper bound on captured stderr: only checked for emptiness, never shown.
const MAX_STDERR_BYTES: usize = 8 * 1024;
/// Metadata sanity bounds (guards against absurd ffprobe values and allocations).
const MAX_SAMPLE_RATE: u64 = 1_536_000;
const MAX_CHANNELS: u64 = 64;
/// Hard upper bound on decoded interleaved f32 PCM for one sidecar decode
/// (1 GiB = 268,435,456 f32 samples). Tracks whose declared duration would
/// exceed this are rejected before ffmpeg starts; the streaming reader is
/// killed as soon as it passes the declared duration + grace or this cap.
pub const MAX_DECODED_BYTES: usize = 1024 * 1024 * 1024;
/// Extra seconds beyond ffprobe's declared duration allowed on ffmpeg's stdout.
/// The final decoded-duration check still uses the tighter per-format tolerance.
const DECODE_STREAM_GRACE_SECS: f64 = 1.5;
/// Prefix of the structured stdout-limit I/O error, surfaced verbatim (the rest
/// of an I/O error's message is still hidden behind `io_reason`).
const OUTPUT_LIMIT_PREFIX: &str = "FFmpeg sidecar output exceeded the decode limit";
/// Allowed difference between decoded length and ffprobe's container duration.
/// APE is lossless with an exact duration; Ogg Opus container duration includes
/// pre-skip / end padding (measured about 6.5 ms for our 1.5 s fixture).
const DURATION_TOLERANCE_APE_SECS: f64 = 0.05;
const DURATION_TOLERANCE_OGG_SECS: f64 = 0.25;

const fn decode_nibble(byte: u8) -> u8 {
    match byte {
        b'0'..=b'9' => byte - b'0',
        b'a'..=b'f' => byte - b'a' + 10,
        b'A'..=b'F' => byte - b'A' + 10,
        _ => panic!("invalid hex digit in pinned sidecar hash"),
    }
}

const fn decode_hex32(text: &[u8; 64]) -> [u8; 32] {
    let mut output = [0u8; 32];
    let mut index = 0;
    while index < 32 {
        output[index] = (decode_nibble(text[index * 2]) << 4) | decode_nibble(text[index * 2 + 1]);
        index += 1;
    }
    output
}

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
    /// 1. `PM_FFMPEG_SIDECAR` (authoritative when set, development/test only):
    ///    a directory containing ffmpeg.exe, a path to ffmpeg.exe, or a path
    ///    without the .exe suffix. An invalid override fails instead of
    ///    silently falling back. ffprobe.exe is taken from the same directory.
    ///    The override skips the pinned SHA-256 check below.
    /// 2. <exe_dir>/ffmpeg.exe (beside the application executable).
    /// 3. <exe_dir>/ffmpeg/ffmpeg.exe (bundled product layout, see
    ///    `scripts/pc-build.ps1`).
    ///
    /// Bundled pairs (2 and 3) must match [PINNED_FFMPEG_SHA256] and
    /// [PINNED_FFPROBE_SHA256]. The check runs once per process and its result
    /// is cached in a `OnceLock`; a mismatch or unreadable binary is an error
    /// (`FFmpeg sidecar verification failed`) and the sidecar is never executed.
    /// There is no PATH lookup and no fallback to a later layout.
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
        Self::discover_with(env_override, exe_dir, verify_bundled_sidecar_cached)
    }

    /// Discovery with an injectable verification step for tests. `verify` is
    /// called only for bundled pairs (never for the environment override).
    fn discover_with<F>(
        env_override: Option<&Path>,
        exe_dir: Option<&Path>,
        verify_bundled: F,
    ) -> Result<Self>
    where
        F: FnOnce(&SidecarPaths) -> std::result::Result<(), String>,
    {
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
                    let paths = Self { ffmpeg, ffprobe };
                    // Fail closed: a bundled pair with a wrong hash is never
                    // replaced by another layout or by the system PATH.
                    verify_bundled(&paths).map_err(|message| anyhow!("{message}"))?;
                    return Ok(paths);
                }
            }
        }
        if ffmpeg_found {
            bail!("{}", missing_ffprobe_error());
        }
        bail!("{}", not_found_error())
    }
}

/// Verify a bundled pair against the pinned digests, caching the outcome in a
/// process-wide `OnceLock`. The executable directory of a process does not
/// change, so the first bundled discovery fixes the result for the process.
fn verify_bundled_sidecar_cached(paths: &SidecarPaths) -> std::result::Result<(), String> {
    static VERIFIED: OnceLock<Result<(), String>> = OnceLock::new();
    VERIFIED
        .get_or_init(|| verify_sidecar_pair(paths, &PINNED_FFMPEG_SHA256, &PINNED_FFPROBE_SHA256))
        .clone()
}

/// Hash both sidecar executables and compare them with the expected digests.
/// Error text names files and hashes only; directories never appear.
fn verify_sidecar_pair(
    paths: &SidecarPaths,
    expected_ffmpeg: &[u8; 32],
    expected_ffprobe: &[u8; 32],
) -> std::result::Result<(), String> {
    verify_sidecar_file(&paths.ffmpeg, FFMPEG_FILE, expected_ffmpeg)?;
    verify_sidecar_file(&paths.ffprobe, FFPROBE_FILE, expected_ffprobe)
}

fn verify_sidecar_file(
    path: &Path,
    file_name: &str,
    expected: &[u8; 32],
) -> std::result::Result<(), String> {
    let actual = hash::sha256_file(path).map_err(|err| {
        format!(
            "{VERIFICATION_FAILED}: could not compute the SHA-256 of {file_name} ({})",
            io_reason(&err)
        )
    })?;
    if &actual != expected {
        return Err(format!(
            "{VERIFICATION_FAILED}: {file_name} SHA-256 does not match the pinned value (expected {}, got {}); refusing to run an unverified sidecar",
            hex_encode(expected),
            hex_encode(&actual)
        ));
    }
    Ok(())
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
    if matches!(kind, SidecarKind::Opus | SidecarKind::Ogg) {
        // Tail-truncated Ogg files otherwise look like valid, shorter streams
        // to ffprobe/ffmpeg (the incomplete final page is silently dropped), so
        // require a complete page walk with an EOS page before trusting them.
        validate_ogg_container(path).map_err(|detail| {
            anyhow!(
                "{name}: FFmpeg sidecar refused an incomplete or corrupt Ogg container ({detail}); the file is truncated or not a complete Ogg Opus stream"
            )
        })?;
    }
    let probe = probe_stream(path, kind, sidecar, &name)?;
    let budget = plan_decode_budget(&probe).map_err(|detail| anyhow!("{name}: {detail}"))?;
    let samples = decode_samples(path, kind, sidecar, &name, &probe, budget)?;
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

/// Per-stream state for the Ogg page walk. Ogg allows multiplexed logical
/// streams (different serials interleaved) and chained streams (a new serial
/// starting with BOS after an earlier stream ended), so state is keyed by the
/// stream serial number rather than assuming a single sequence.
struct OggStreamState {
    next_sequence: u32,
    pending_continuation: bool,
    last_granule: Option<u64>,
    ended: bool,
}

/// Parse and validate a complete Ogg container at `path`.
///
/// The file must consist solely of complete Ogg pages up to EOF. Every page
/// must start with the `OggS` capture, use version 0, have valid header_type
/// bits, a well-formed segment table, and a complete body. Per serial number
/// the first page must be BOS with sequence 0, following pages must increment
/// the sequence, continuation flags must match the previous page's lacing,
/// granule positions must not go backwards, and no page may follow EOS. At EOF
/// every stream must have ended and the last complete page must carry EOS.
/// Nothing after the last complete page (trailing bytes or a partial page) is
/// allowed. The returned detail is safe to include in errors (no paths).
pub(crate) fn validate_ogg_container(path: &Path) -> std::result::Result<(), String> {
    let file = File::open(path).map_err(|err| {
        format!(
            "cannot open the file for Ogg validation ({})",
            io_reason(&err)
        )
    })?;
    validate_ogg_stream(BufReader::new(file))
}

fn validate_ogg_stream<R: Read>(mut reader: R) -> std::result::Result<(), String> {
    let mut streams: HashMap<u32, OggStreamState> = HashMap::new();
    let mut page_index: u64 = 0;
    let mut offset: u64 = 0;
    let mut last_page_had_eos = false;
    let mut header = [0u8; 27];
    loop {
        let filled = read_up_to(&mut reader, &mut header).map_err(|err| {
            format!(
                "cannot read the file during Ogg validation ({})",
                io_reason(&err)
            )
        })?;
        if filled == 0 {
            break;
        }
        if filled < header.len() {
            if page_index == 0 {
                return Err(format!(
                    "file is too short to hold a complete Ogg page ({filled} bytes)"
                ));
            }
            return Err(format!(
                "found {filled} trailing bytes at offset {offset} after the last complete Ogg page; the file is truncated or has trailing data"
            ));
        }
        if &header[0..4] != b"OggS" {
            return Err(format!(
                "missing OggS capture at page {page_index} (offset {offset})"
            ));
        }
        let version = header[4];
        if version != 0 {
            return Err(format!(
                "unsupported Ogg page version {version} at page {page_index} (offset {offset})"
            ));
        }
        let header_type = header[5];
        if header_type & !0x07 != 0 {
            return Err(format!(
                "invalid Ogg header_type 0x{header_type:02x} (reserved bits set) at page {page_index} (offset {offset})"
            ));
        }
        let granule = i64::from_le_bytes(
            header[6..14]
                .try_into()
                .expect("granule position is eight bytes"),
        );
        let serial = u32::from_le_bytes(
            header[14..18]
                .try_into()
                .expect("serial number is four bytes"),
        );
        let sequence = u32::from_le_bytes(
            header[18..22]
                .try_into()
                .expect("sequence number is four bytes"),
        );
        let segment_count = usize::from(header[26]);
        let mut segments = [0u8; 255];
        if segment_count > 0 {
            let got = read_up_to(&mut reader, &mut segments[..segment_count]).map_err(|err| {
                format!(
                    "cannot read the segment table of page {page_index} ({})",
                    io_reason(&err)
                )
            })?;
            if got < segment_count {
                return Err(format!(
                    "Ogg page {page_index} at offset {offset} is truncated in its segment table ({got} of {segment_count} bytes)"
                ));
            }
        }
        let body_len: usize = segments[..segment_count]
            .iter()
            .map(|value| usize::from(*value))
            .sum();
        let mut body_remaining = body_len;
        let mut discard = [0u8; 8 * 1024];
        while body_remaining > 0 {
            let take = body_remaining.min(discard.len());
            let got = read_up_to(&mut reader, &mut discard[..take]).map_err(|err| {
                format!(
                    "cannot read the body of page {page_index} ({})",
                    io_reason(&err)
                )
            })?;
            if got < take {
                let read_so_far = body_len - body_remaining + got;
                return Err(format!(
                    "Ogg page {page_index} at offset {offset} is truncated in its body ({read_so_far} of {body_len} bytes)"
                ));
            }
            body_remaining -= take;
        }

        let continued = header_type & 0x01 != 0;
        let bos = header_type & 0x02 != 0;
        let eos = header_type & 0x04 != 0;
        if granule < -1 {
            return Err(format!(
                "invalid granule position {granule} at page {page_index} of stream {serial:#010x}"
            ));
        }
        let pending_after = segment_count > 0 && segments[segment_count - 1] == 255;
        let granule_value = (granule >= 0).then_some(granule as u64);

        match streams.get_mut(&serial) {
            None => {
                if !bos {
                    return Err(format!(
                        "page {page_index} at offset {offset} is the first page of stream {serial:#010x} but does not have the BOS flag"
                    ));
                }
                if sequence != 0 {
                    return Err(format!(
                        "the first page of stream {serial:#010x} has sequence {sequence} instead of 0"
                    ));
                }
                if continued {
                    return Err(format!(
                        "the first page of stream {serial:#010x} is marked as a continued packet"
                    ));
                }
                if eos && granule < 0 {
                    return Err(format!(
                        "EOS page {page_index} of stream {serial:#010x} has no granule position"
                    ));
                }
                streams.insert(
                    serial,
                    OggStreamState {
                        next_sequence: sequence.wrapping_add(1),
                        pending_continuation: pending_after,
                        last_granule: granule_value,
                        ended: eos,
                    },
                );
            }
            Some(state) => {
                if state.ended {
                    return Err(format!(
                        "page {page_index} at offset {offset} appears after the EOS page of stream {serial:#010x}"
                    ));
                }
                if bos {
                    return Err(format!(
                        "unexpected BOS flag on page {page_index} of stream {serial:#010x}"
                    ));
                }
                if sequence != state.next_sequence {
                    return Err(format!(
                        "out-of-order sequence {sequence} (expected {}) on page {page_index} of stream {serial:#010x}",
                        state.next_sequence
                    ));
                }
                if continued != state.pending_continuation {
                    return Err(if continued {
                        format!(
                            "page {page_index} of stream {serial:#010x} is marked as continued but the previous page ended on a packet boundary"
                        )
                    } else {
                        format!(
                            "page {page_index} of stream {serial:#010x} does not continue the packet started on the previous page"
                        )
                    });
                }
                if let Some(value) = granule_value {
                    if let Some(previous) = state.last_granule {
                        if value < previous {
                            return Err(format!(
                                "granule position went backwards ({value} < {previous}) on page {page_index} of stream {serial:#010x}"
                            ));
                        }
                    }
                    state.last_granule = Some(value);
                }
                if eos && granule < 0 {
                    return Err(format!(
                        "EOS page {page_index} of stream {serial:#010x} has no granule position"
                    ));
                }
                state.next_sequence = sequence.wrapping_add(1);
                state.pending_continuation = pending_after;
                state.ended = eos;
            }
        }

        last_page_had_eos = eos;
        offset += 27u64 + segment_count as u64 + body_len as u64;
        page_index += 1;
    }

    if page_index == 0 {
        return Err("file contains no complete Ogg page".to_string());
    }
    if !last_page_had_eos {
        return Err(format!(
            "the last complete Ogg page (page {}) does not have the EOS flag; the file is truncated or incomplete",
            page_index - 1
        ));
    }
    for (serial, state) in &streams {
        if !state.ended {
            return Err(format!(
                "logical stream {serial:#010x} has no EOS page; the file is truncated or incomplete"
            ));
        }
    }
    Ok(())
}

/// Reads until `buffer` is full or EOF. Returns the number of bytes read;
/// fewer than `buffer.len()` means EOF was reached.
fn read_up_to(reader: &mut impl Read, buffer: &mut [u8]) -> io::Result<usize> {
    let mut filled = 0;
    while filled < buffer.len() {
        match reader.read(&mut buffer[filled..]) {
            Ok(0) => break,
            Ok(count) => filled += count,
            Err(err) if err.kind() == io::ErrorKind::Interrupted => continue,
            Err(err) => return Err(err),
        }
    }
    Ok(filled)
}

/// Maximum decoded PCM size for one sidecar decode, derived from ffprobe's
/// duration/rate/channels. `expected_bytes` is the size implied by the declared
/// duration; `max_stream_bytes` additionally allows the grace period but never
/// exceeds [MAX_DECODED_BYTES].
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct DecodeBudget {
    expected_bytes: usize,
    max_stream_bytes: usize,
}

/// Validate the probed metadata and derive the pre-decode byte limits.
fn plan_decode_budget(probe: &ProbeInfo) -> std::result::Result<DecodeBudget, String> {
    let rate = u64::from(probe.sample_rate);
    let channels = u64::from(probe.channels);
    if rate == 0 || rate > MAX_SAMPLE_RATE {
        return Err(format!(
            "FFmpeg sidecar decode limit: invalid sample rate {rate} Hz (must be 1..={MAX_SAMPLE_RATE})"
        ));
    }
    if channels == 0 || channels > MAX_CHANNELS {
        return Err(format!(
            "FFmpeg sidecar decode limit: invalid channel count {channels} (must be 1..={MAX_CHANNELS})"
        ));
    }
    if !probe.duration_secs.is_finite() || probe.duration_secs <= 0.0 {
        return Err(
            "FFmpeg sidecar decode limit: the declared duration is not a finite positive number"
                .to_string(),
        );
    }
    let bytes_per_frame = channels
        .checked_mul(4)
        .ok_or_else(|| "FFmpeg sidecar decode limit: channel count overflow".to_string())?;
    let expected_frames = (probe.duration_secs * rate as f64).ceil();
    let bytes_per_second = bytes_per_frame as f64 * rate as f64;
    if !expected_frames.is_finite() || expected_frames < 1.0 || !bytes_per_second.is_finite() {
        return Err(format!(
            "FFmpeg sidecar decode limit: the declared duration {:.3} s at {rate} Hz / {channels} channels cannot be represented as a finite PCM size",
            probe.duration_secs
        ));
    }
    let expected_bytes_f = expected_frames * bytes_per_frame as f64;
    if !expected_bytes_f.is_finite() || expected_bytes_f > MAX_DECODED_BYTES as f64 {
        let mebibytes = expected_bytes_f / (1024.0 * 1024.0);
        return Err(format!(
            "FFmpeg sidecar decode limit: the file declares {:.3} s at {rate} Hz / {channels} channels (about {mebibytes:.1} MiB of decoded PCM), above MAX_DECODED_BYTES={MAX_DECODED_BYTES} bytes (1 GiB); refusing to start the decoder",
            probe.duration_secs
        ));
    }
    let expected_bytes = expected_bytes_f as usize;
    let grace_frames = (DECODE_STREAM_GRACE_SECS * rate as f64).ceil();
    let max_stream_bytes_f =
        ((expected_frames + grace_frames) * bytes_per_frame as f64).min(MAX_DECODED_BYTES as f64);
    let max_stream_bytes = max_stream_bytes_f as usize;
    Ok(DecodeBudget {
        expected_bytes,
        max_stream_bytes: max_stream_bytes.max(expected_bytes),
    })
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
    budget: DecodeBudget,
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
        read_f32le_stream(stdout, channels, budget)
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

/// Identifies which reader thread finished first so stdout errors (for
/// example the decode-size limit) can stop the child immediately instead of
/// waiting for stderr to reach EOF or the wall-clock deadline.
enum ReaderFinished {
    Stdout,
    Stderr,
}

/// Run a sidecar child process, draining stdout and stderr concurrently and
/// enforcing a wall-clock deadline. read_stdout decides how stdout is turned
/// into a value (probe JSON bytes or streamed f32 samples).
///
/// Failure paths always kill and wait for the child, then join every reader
/// thread that has not finished yet, so no zombie process or blocked reader is
/// left behind. When the stdout reader fails (e.g. the output-size limit is
/// exceeded), the child is killed at once and stderr is drained after exit.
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
    let (done_tx, done_rx) = mpsc::channel::<ReaderFinished>();
    let stdout_done = done_tx.clone();
    let mut stdout_thread = Some(thread::spawn(move || {
        let result = read_stdout(stdout);
        let _ = stdout_done.send(ReaderFinished::Stdout);
        result
    }));
    let mut stderr_thread = Some(thread::spawn(move || {
        let result = drain_bounded(stderr);
        let _ = done_tx.send(ReaderFinished::Stderr);
        result
    }));

    let mut stdout_result: Option<thread::Result<io::Result<T>>> = None;
    let mut stderr_result: Option<thread::Result<io::Result<Vec<u8>>>> = None;
    let mut timed_out = false;
    while stdout_result.is_none() || stderr_result.is_none() {
        let remaining = deadline.saturating_duration_since(Instant::now());
        if remaining.is_zero() {
            timed_out = true;
            break;
        }
        match done_rx.recv_timeout(remaining) {
            Ok(ReaderFinished::Stdout) => {
                let joined = stdout_thread.take().map(|handle| handle.join());
                let failed = !matches!(&joined, Some(Ok(Ok(_))));
                stdout_result = joined;
                if failed {
                    break;
                }
            }
            Ok(ReaderFinished::Stderr) => {
                let joined = stderr_thread.take().map(|handle| handle.join());
                let failed = !matches!(&joined, Some(Ok(Ok(_))));
                stderr_result = joined;
                if failed {
                    break;
                }
            }
            Err(RecvTimeoutError::Timeout) => {
                timed_out = true;
                break;
            }
            Err(RecvTimeoutError::Disconnected) => break,
        }
    }

    let stdout_ok = matches!(&stdout_result, Some(Ok(Ok(_))));
    let stderr_ok = matches!(&stderr_result, Some(Ok(Ok(_))));
    if timed_out || !stdout_ok || !stderr_ok {
        let _ = child.kill();
        let _ = child.wait();
        if stdout_result.is_none() {
            stdout_result = stdout_thread.take().map(|handle| handle.join());
        }
        if stderr_result.is_none() {
            stderr_result = stderr_thread.take().map(|handle| handle.join());
        }
        if timed_out {
            bail!(
                "{name}: FFmpeg sidecar {tool} timed out after {} ms",
                timeout.as_millis()
            );
        }
        match &stdout_result {
            Some(Err(_)) => bail!("{name}: FFmpeg sidecar {tool} stdout reader failed"),
            Some(Ok(Err(err))) => bail!("{name}: {}", stdout_error_message(tool, err)),
            _ => {}
        }
        match &stderr_result {
            Some(Err(_)) => bail!("{name}: FFmpeg sidecar {tool} stderr reader failed"),
            Some(Ok(Err(err))) => bail!(
                "{name}: reading FFmpeg sidecar {tool} stderr failed ({})",
                io_reason(err)
            ),
            _ => {}
        }
        bail!("{name}: FFmpeg sidecar {tool} reader stopped before EOF");
    }

    let output = match stdout_result {
        Some(Ok(Ok(value))) => value,
        _ => {
            let _ = child.kill();
            let _ = child.wait();
            bail!("{name}: FFmpeg sidecar {tool} stdout reader failed");
        }
    };
    let stderr = match stderr_result {
        Some(Ok(Ok(bytes))) => bytes,
        _ => {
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

/// Formats a stdout-reader I/O error. Only the decode-limit message is
/// surfaced verbatim (it is constructed locally and contains no paths); all
/// other I/O errors keep the old sanitized reason.
fn stdout_error_message(tool: &str, err: &io::Error) -> String {
    let text = err.to_string();
    if err.kind() == io::ErrorKind::InvalidData && text.starts_with(OUTPUT_LIMIT_PREFIX) {
        text
    } else {
        format!(
            "reading FFmpeg sidecar {tool} stdout failed ({})",
            io_reason(err)
        )
    }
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

#[derive(Debug)]
struct StreamedSamples {
    samples: Vec<f32>,
    trailing_bytes: usize,
}

/// Error returned by the stdout reader when the decoder produces more PCM
/// than the budget allows. Surfaced verbatim (it contains no paths).
fn output_limit_error(budget: DecodeBudget) -> io::Error {
    io::Error::new(
        io::ErrorKind::InvalidData,
        format!(
            "{OUTPUT_LIMIT_PREFIX}: more than {} bytes of PCM (declared duration plus {DECODE_STREAM_GRACE_SECS:.1} s grace; expected about {} bytes, hard-capped at MAX_DECODED_BYTES={MAX_DECODED_BYTES}); the decoder was stopped",
            budget.max_stream_bytes, budget.expected_bytes
        ),
    )
}

/// Convert little-endian f32 stdout to Vec<f32> while reading. Bytes that
/// cannot complete a whole frame (4 bytes * channels) are kept aside and
/// reported as trailing_bytes at EOF; the caller rejects a non-zero count.
///
/// The buffer is preallocated to the budget's maximum and no read can grow it
/// beyond that: as soon as more than `budget.max_stream_bytes` bytes have been
/// read the function returns an error and the caller kills the child. The
/// caller (run_sidecar_process) then waits for the child and joins the reader
/// threads.
fn read_f32le_stream<R: Read>(
    mut reader: R,
    channels: usize,
    budget: DecodeBudget,
) -> io::Result<StreamedSamples> {
    let frame_bytes = match channels.checked_mul(4) {
        Some(bytes) if bytes > 0 => bytes,
        _ => {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "invalid channel count",
            ));
        }
    };
    let max_samples = budget.max_stream_bytes / 4;
    let mut samples: Vec<f32> = Vec::new();
    samples.try_reserve_exact(max_samples).map_err(|_| {
        io::Error::new(
            io::ErrorKind::OutOfMemory,
            "could not reserve memory for decoded audio within the decode limit",
        )
    })?;
    let mut carry: Vec<u8> = Vec::with_capacity(frame_bytes);
    let mut buf = [0u8; 16 * 1024];
    let mut total_bytes: usize = 0;
    loop {
        let count = match reader.read(&mut buf) {
            Ok(0) => break,
            Ok(count) => count,
            Err(err) if err.kind() == io::ErrorKind::Interrupted => continue,
            Err(err) => return Err(err),
        };
        total_bytes = match total_bytes.checked_add(count) {
            Some(total) => total,
            None => return Err(output_limit_error(budget)),
        };
        if total_bytes > budget.max_stream_bytes {
            return Err(output_limit_error(budget));
        }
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

    type OggMutation = Box<dyn Fn(&mut Vec<u8>)>;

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
    fn bundled_layouts_are_verified_and_fail_closed_without_fallback() {
        // Layout 1: beside the executable. The injected verifier receives
        // exactly the discovered pair and its failure is returned verbatim.
        let exe_dir = TempDir::new("exe_layout");
        write_dummy_pair(&exe_dir);
        exe_dir.write("ffmpeg/ffmpeg.exe", b"alt");
        exe_dir.write("ffmpeg/ffprobe.exe", b"alt");
        let mut verified: Vec<SidecarPaths> = Vec::new();
        let paths = SidecarPaths::discover_with(None, Some(exe_dir.path()), |candidate| {
            verified.push(candidate.clone());
            Ok(())
        })
        .unwrap();
        assert_eq!(paths.ffmpeg, exe_dir.path().join(FFMPEG_FILE));
        assert_eq!(paths.ffprobe, exe_dir.path().join(FFPROBE_FILE));
        assert_eq!(verified, vec![paths.clone()]);

        // Layout 2: ffmpeg/ subdirectory (blank env counts as absent).
        let alt = TempDir::new("alt_layout");
        alt.write("ffmpeg/ffmpeg.exe", b"alt");
        alt.write("ffmpeg/ffprobe.exe", b"alt");
        let mut calls = 0usize;
        let paths = SidecarPaths::discover_with(Some(Path::new("   ")), Some(alt.path()), |p| {
            calls += 1;
            assert!(p.ffmpeg.starts_with(alt.path().join("ffmpeg")));
            Ok(())
        })
        .unwrap();
        assert_eq!(calls, 1);
        assert_eq!(paths.ffmpeg, alt.path().join("ffmpeg").join(FFMPEG_FILE));
        assert_eq!(paths.ffprobe, alt.path().join("ffmpeg").join(FFPROBE_FILE));

        // A verification failure is final: the second layout (which also has a
        // complete pair) is never considered and its verifier never runs.
        let both = TempDir::new("both_layouts_bad");
        write_dummy_pair(&both);
        both.write("ffmpeg/ffmpeg.exe", b"alt");
        both.write("ffmpeg/ffprobe.exe", b"alt");
        let mut attempts = 0usize;
        let err = SidecarPaths::discover_with(None, Some(both.path()), |_| {
            attempts += 1;
            Err(format!("{VERIFICATION_FAILED}: synthetic mismatch"))
        })
        .unwrap_err();
        let text = format!("{err:#}");
        assert_eq!(attempts, 1, "must not fall back to another layout");
        assert!(
            text.contains("FFmpeg sidecar verification failed"),
            "{text}"
        );
        assert!(
            !text.contains(both.path().to_string_lossy().as_ref()),
            "leaked dir: {text}"
        );

        // A pair in the first layout whose ffprobe is missing still falls
        // through to the second layout, as before.
        let partial = TempDir::new("partial_then_subdir");
        partial.write(FFMPEG_FILE, b"top only");
        partial.write("ffmpeg/ffmpeg.exe", b"alt");
        partial.write("ffmpeg/ffprobe.exe", b"alt");
        let paths = SidecarPaths::discover_with(None, Some(partial.path()), |_| Ok(())).unwrap();
        assert_eq!(
            paths.ffmpeg,
            partial.path().join("ffmpeg").join(FFMPEG_FILE)
        );
        assert_eq!(
            paths.ffprobe,
            partial.path().join("ffmpeg").join(FFPROBE_FILE)
        );
    }

    #[test]
    fn env_override_skips_bundled_verification_even_when_bundled_files_exist() {
        let override_dir = TempDir::new("override_skips_verify");
        write_dummy_pair(&override_dir);
        let exe_dir = TempDir::new("bundled_present");
        write_dummy_pair(&exe_dir);
        let paths =
            SidecarPaths::discover_with(Some(override_dir.path()), Some(exe_dir.path()), |_| {
                panic!("the env override must not run pinned verification")
            })
            .unwrap();
        assert_eq!(paths.ffmpeg, override_dir.path().join(FFMPEG_FILE));
        assert_eq!(paths.ffprobe, override_dir.path().join(FFPROBE_FILE));
    }

    #[test]
    fn pinned_constants_match_known_sha256_values() {
        assert_eq!(
            hex_encode(&PINNED_FFMPEG_SHA256),
            "88fae6abc7d4fe1d71b7c263ccc2bfadcdc2c9ba2b0ec2cb0a6f3c26d52d52ee"
        );
        assert_eq!(
            hex_encode(&PINNED_FFPROBE_SHA256),
            "263767a37bed72b1706fd6f74eeae5c0919374d116342c96335ec81e8f826a1d"
        );
    }

    #[test]
    fn verification_helper_accepts_matching_pair_and_rejects_tampering_safely() {
        let temp = TempDir::new("verify_helper");
        temp.write(FFMPEG_FILE, b"matching ffmpeg bytes");
        temp.write(FFPROBE_FILE, b"matching ffprobe bytes");
        let paths = SidecarPaths {
            ffmpeg: temp.path().join(FFMPEG_FILE),
            ffprobe: temp.path().join(FFPROBE_FILE),
        };
        let good_ffmpeg = hash::sha256(b"matching ffmpeg bytes");
        let good_ffprobe = hash::sha256(b"matching ffprobe bytes");
        verify_sidecar_pair(&paths, &good_ffmpeg, &good_ffprobe).unwrap();

        // Tampered ffmpeg: error names the file and hashes, never the directory.
        temp.write(FFMPEG_FILE, b"matching ffmpeg bytes!");
        let err = verify_sidecar_pair(&paths, &good_ffmpeg, &good_ffprobe).unwrap_err();
        assert!(
            err.starts_with("FFmpeg sidecar verification failed"),
            "{err}"
        );
        assert!(err.contains(FFMPEG_FILE), "{err}");
        assert!(err.contains(&hex_encode(&good_ffmpeg)), "{err}");
        assert!(
            !err.contains(temp.path().to_string_lossy().as_ref()),
            "leaked dir: {err}"
        );

        // Restore ffmpeg, tamper ffprobe.
        temp.write(FFMPEG_FILE, b"matching ffmpeg bytes");
        temp.write(FFPROBE_FILE, b"matching ffprobe bytes");
        let err = verify_sidecar_pair(&paths, &good_ffmpeg, &[0xAA; 32]).unwrap_err();
        assert!(
            err.starts_with("FFmpeg sidecar verification failed"),
            "{err}"
        );
        assert!(err.contains(FFPROBE_FILE), "{err}");
        assert!(
            !err.contains(temp.path().to_string_lossy().as_ref()),
            "leaked dir: {err}"
        );

        // Missing binary: explicit verification failure, no directory leak.
        let missing = SidecarPaths {
            ffmpeg: temp.path().join("missing_ffmpeg.exe"),
            ffprobe: paths.ffprobe.clone(),
        };
        let err = verify_sidecar_pair(&missing, &good_ffmpeg, &good_ffprobe).unwrap_err();
        assert!(
            err.starts_with("FFmpeg sidecar verification failed"),
            "{err}"
        );
        assert!(err.contains(FFMPEG_FILE), "{err}");
        assert!(
            !err.contains(temp.path().to_string_lossy().as_ref()),
            "leaked dir: {err}"
        );

        // Production discovery without env must fail verification for dummy
        // binaries rather than returning them (fail closed, no PATH fallback).
        let text = {
            let err = SidecarPaths::discover_with(None, Some(temp.path()), |p| {
                verify_sidecar_pair(p, &PINNED_FFMPEG_SHA256, &PINNED_FFPROBE_SHA256)
            })
            .unwrap_err();
            format!("{err:#}")
        };
        assert!(
            text.contains("FFmpeg sidecar verification failed"),
            "{text}"
        );
        assert!(
            !text.contains(temp.path().to_string_lossy().as_ref()),
            "leaked dir: {text}"
        );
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

    fn budget_for(expected_bytes: usize, max_stream_bytes: usize) -> DecodeBudget {
        DecodeBudget {
            expected_bytes,
            max_stream_bytes,
        }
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
        let generous = budget_for(24, 32);
        for step in [1usize, 2, 3, 5, 7, 8, 1024] {
            let streamed = read_f32le_stream(Chunked { bytes: &raw, step }, 2, generous).unwrap();
            assert_eq!(streamed.samples, values, "step {step}");
            assert_eq!(streamed.trailing_bytes, 5, "step {step}");
        }

        let streamed = read_f32le_stream(&b"abc"[..], 1, budget_for(3, 64)).unwrap();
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
            budget_for(8, 32),
        )
        .unwrap();
        assert_eq!(streamed.samples, [0.25, -0.5]);
        assert_eq!(streamed.trailing_bytes, 1);

        assert!(read_f32le_stream(&b""[..], 0, budget_for(0, 0)).is_err());
    }

    struct EndlessF32 {
        produced: usize,
    }

    impl Read for EndlessF32 {
        fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
            let count = buf.len().min(16 * 1024);
            buf[..count].fill(0);
            self.produced += count;
            Ok(count)
        }
    }

    #[test]
    fn f32le_streaming_enforces_the_byte_budget_and_stops_early() {
        let values: [f32; 6] = [0.5, -0.25, 1.0, -1.0, 0.125, 0.0];
        let mut raw = Vec::new();
        for value in values {
            raw.extend_from_slice(&value.to_le_bytes());
        }
        raw.extend_from_slice(&[0xAA, 0xBB, 0xCC, 0xDD, 0xEE]);
        // Exactly 29 bytes are allowed; 28 must fail (the read chunk crosses it).
        assert!(read_f32le_stream(&raw[..], 2, budget_for(24, 29)).is_ok());
        let err = read_f32le_stream(&raw[..], 2, budget_for(24, 28)).unwrap_err();
        assert_eq!(err.kind(), io::ErrorKind::InvalidData);
        let text = err.to_string();
        assert!(
            text.starts_with("FFmpeg sidecar output exceeded the decode limit"),
            "{text}"
        );
        assert!(text.contains("MAX_DECODED_BYTES"), "{text}");
        assert!(text.contains("28"), "{text}");

        // An infinite stdout stream stops after the first chunk past the
        // budget instead of growing without bound.
        let mut endless = EndlessF32 { produced: 0 };
        let err = read_f32le_stream(&mut endless, 2, budget_for(4096, 4096)).unwrap_err();
        assert_eq!(err.kind(), io::ErrorKind::InvalidData);
        assert!(
            endless.produced <= 16 * 1024,
            "reader kept consuming bytes: {}",
            endless.produced
        );
        assert!(endless.produced >= 4096);
    }

    #[test]
    fn decode_budget_derives_expected_bytes_and_enforces_the_hard_limit() {
        let normal = ProbeInfo {
            sample_rate: 48_000,
            channels: 2,
            duration_secs: 1.5,
        };
        let budget = plan_decode_budget(&normal).unwrap();
        assert_eq!(budget.expected_bytes, 72_000 * 2 * 4);
        // Declared duration plus the 1.5 s streaming grace.
        assert_eq!(budget.max_stream_bytes, (72_000 + 72_000) * 2 * 4);

        let bytes_per_second = 48_000.0 * 2.0 * 4.0;
        let limit_seconds = MAX_DECODED_BYTES as f64 / bytes_per_second;
        let near = ProbeInfo {
            duration_secs: limit_seconds - 1.0,
            ..normal
        };
        let capped = plan_decode_budget(&near).unwrap();
        assert!(capped.expected_bytes < MAX_DECODED_BYTES);
        assert_eq!(capped.max_stream_bytes, MAX_DECODED_BYTES);

        let over = ProbeInfo {
            duration_secs: limit_seconds + 1.0,
            ..normal
        };
        let err = plan_decode_budget(&over).unwrap_err();
        assert!(err.contains("FFmpeg sidecar decode limit"), "{err}");
        assert!(err.contains("MAX_DECODED_BYTES"), "{err}");
        assert!(err.contains("refusing to start the decoder"), "{err}");

        for duration in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY, 0.0, -1.0, 1e300] {
            let probe = ProbeInfo {
                duration_secs: duration,
                ..normal
            };
            let err = plan_decode_budget(&probe).unwrap_err();
            assert!(
                err.contains("FFmpeg sidecar decode limit"),
                "{duration}: {err}"
            );
        }
        for (rate, channels) in [
            (0u32, 2u16),
            (MAX_SAMPLE_RATE as u32 + 1, 2),
            (48_000, 0),
            (48_000, MAX_CHANNELS as u16 + 1),
        ] {
            let probe = ProbeInfo {
                sample_rate: rate,
                channels,
                ..normal
            };
            let err = plan_decode_budget(&probe).unwrap_err();
            assert!(
                err.contains("FFmpeg sidecar decode limit"),
                "{rate}/{channels}: {err}"
            );
        }

        // A tiny duration still budgets at least one frame.
        let tiny = ProbeInfo {
            duration_secs: 1e-9,
            ..normal
        };
        let budget = plan_decode_budget(&tiny).unwrap();
        assert_eq!(budget.expected_bytes, 2 * 4);
        assert_eq!(budget.max_stream_bytes, (1.0 + 72_000.0) as usize * 2 * 4);
    }

    const OGG_BOS: u8 = 0x02;
    const OGG_EOS: u8 = 0x04;
    const OGG_CONTINUED: u8 = 0x01;

    /// Builds a structurally valid Ogg page (the SHA-256 page CRC is not
    /// checked by the page walk, so the field stays zero).
    fn ogg_page(
        serial: u32,
        sequence: u32,
        flags: u8,
        granule: i64,
        lacing: &[u8],
        body_len: usize,
    ) -> Vec<u8> {
        assert_eq!(
            lacing
                .iter()
                .map(|value| usize::from(*value))
                .sum::<usize>(),
            body_len,
            "body_len must match the lacing sum"
        );
        assert!(lacing.len() <= 255, "at most 255 segments per page");
        let mut page = Vec::with_capacity(27 + lacing.len() + body_len);
        page.extend_from_slice(b"OggS");
        page.push(0); // stream structure version
        page.push(flags);
        page.extend_from_slice(&granule.to_le_bytes());
        page.extend_from_slice(&serial.to_le_bytes());
        page.extend_from_slice(&sequence.to_le_bytes());
        page.extend_from_slice(&[0u8; 4]); // page checksum
        page.push(lacing.len() as u8);
        page.extend_from_slice(lacing);
        page.resize(page.len() + body_len, 0);
        page
    }

    fn two_page_stream(serial: u32) -> Vec<u8> {
        let mut stream = ogg_page(serial, 0, OGG_BOS, 0, &[4], 4);
        stream.extend_from_slice(&ogg_page(serial, 1, OGG_EOS, 48_000, &[4], 4));
        stream
    }

    #[test]
    fn ogg_fixture_passes_page_walk_and_tail_damage_is_rejected() {
        let bytes = read_fixture_bytes("tone_48000_stereo.opus");
        validate_ogg_stream(&bytes[..]).expect("fixture must be a complete Ogg stream");

        for cut in [1usize, 100, 5_000] {
            let mut truncated = bytes.clone();
            truncated.truncate(bytes.len() - cut);
            let err = validate_ogg_stream(&truncated[..]).unwrap_err();
            assert!(err.contains("truncated"), "tail cut {cut}: {err}");
        }
        // Removing the whole last page leaves an EOS-less complete page.
        let mut cut_last_page = bytes.clone();
        cut_last_page.truncate(15_128);
        let err = validate_ogg_stream(&cut_last_page[..]).unwrap_err();
        assert!(err.contains("EOS"), "{err}");
        // Any trailing suffix is rejected, even after a complete EOS page.
        let mut trailing = bytes.clone();
        trailing.extend_from_slice(&[0, 0, 0]);
        let err = validate_ogg_stream(&trailing[..]).unwrap_err();
        assert!(err.contains("found 3 trailing bytes"), "{err}");

        // Page structure / header_type / sequence / serial / granule damage.
        let cases: Vec<(&str, OggMutation, &str)> = vec![
            (
                "capture",
                Box::new(|data| data[47] = b'X'),
                "missing OggS capture at page 1",
            ),
            (
                "version",
                Box::new(|data| data[47 + 4] = 1),
                "unsupported Ogg page version 1",
            ),
            (
                "reserved flag",
                Box::new(|data| data[47 + 5] = 0x08),
                "reserved bits",
            ),
            (
                "sequence gap",
                Box::new(|data| {
                    data[15_128 + 18..15_128 + 22].copy_from_slice(&9u32.to_le_bytes())
                }),
                "out-of-order sequence 9",
            ),
            (
                "serial change",
                Box::new(|data| data[121 + 14..121 + 18].copy_from_slice(&7u32.to_le_bytes())),
                "does not have the BOS flag",
            ),
            (
                "granule backwards",
                Box::new(|data| {
                    data[15_128 + 6..15_128 + 14].copy_from_slice(&100i64.to_le_bytes())
                }),
                "granule position went backwards",
            ),
            (
                "missing EOS",
                Box::new(|data| data[15_128 + 5] = 0),
                "does not have the EOS flag",
            ),
        ];
        for (label, mutate, expected) in cases {
            let mut damaged = bytes.clone();
            mutate(&mut damaged);
            let err = validate_ogg_stream(&damaged[..]).unwrap_err();
            assert!(err.contains(expected), "{label}: {err}");
            assert!(!err.contains("pm_audio"), "{label}: {err}");
        }
    }

    #[test]
    fn ogg_validation_handles_multiplexed_chained_and_continued_packets() {
        validate_ogg_stream(&two_page_stream(0x1111)[..]).unwrap();

        // Multiplexed: two serials interleaved, each with its own sequence.
        let mut multiplexed = ogg_page(1, 0, OGG_BOS, 0, &[4], 4);
        multiplexed.extend_from_slice(&ogg_page(2, 0, OGG_BOS, 0, &[4], 4));
        multiplexed.extend_from_slice(&ogg_page(1, 1, OGG_EOS, 48_000, &[4], 4));
        multiplexed.extend_from_slice(&ogg_page(2, 1, OGG_EOS, 44_100, &[4], 4));
        validate_ogg_stream(&multiplexed[..]).unwrap();

        // Chained: a new serial starts with BOS after the previous EOS.
        let mut chained = ogg_page(3, 0, OGG_BOS | OGG_EOS, 0, &[1], 1);
        chained.extend_from_slice(&ogg_page(4, 0, OGG_BOS | OGG_EOS, 0, &[1], 1));
        validate_ogg_stream(&chained[..]).unwrap();

        // A packet that spans pages: lacing 255 on page 0, continued on page 1.
        let mut continued = ogg_page(5, 0, OGG_BOS, -1, &[255], 255);
        continued.extend_from_slice(&ogg_page(5, 1, OGG_CONTINUED | OGG_EOS, 48_000, &[1], 1));
        validate_ogg_stream(&continued[..]).unwrap();

        // Missing continuation flag after a 255 lacing value.
        let mut missing_flag = ogg_page(6, 0, OGG_BOS, -1, &[255], 255);
        missing_flag.extend_from_slice(&ogg_page(6, 1, OGG_EOS, 48_000, &[1], 1));
        let err = validate_ogg_stream(&missing_flag[..]).unwrap_err();
        assert!(err.contains("does not continue the packet"), "{err}");

        // Continuation flag on a page boundary.
        let mut spurious_flag = ogg_page(7, 0, OGG_BOS, 0, &[1], 1);
        spurious_flag.extend_from_slice(&ogg_page(7, 1, OGG_CONTINUED | OGG_EOS, 48_000, &[1], 1));
        let err = validate_ogg_stream(&spurious_flag[..]).unwrap_err();
        assert!(err.contains("marked as continued"), "{err}");

        // A page after EOS is not allowed, even if it claims to continue.
        let mut after_eos = two_page_stream(8);
        after_eos.extend_from_slice(&ogg_page(8, 2, 0, 48_100, &[1], 1));
        let err = validate_ogg_stream(&after_eos[..]).unwrap_err();
        assert!(err.contains("appears after the EOS page"), "{err}");

        // Multiplexed stream where one serial never ends: EOS on the last
        // physical page is not enough.
        let mut one_open = ogg_page(9, 0, OGG_BOS, 0, &[4], 4);
        one_open.extend_from_slice(&ogg_page(10, 0, OGG_BOS | OGG_EOS, 0, &[1], 1));
        let err = validate_ogg_stream(&one_open[..]).unwrap_err();
        assert!(err.contains("has no EOS page"), "{err}");
    }

    #[test]
    fn ogg_validation_rejects_bad_headers_state_and_truncated_pages() {
        let cases: Vec<(&str, Vec<u8>, &str)> = vec![
            ("empty", Vec::new(), "no complete Ogg page"),
            (
                "short header",
                b"OggS".to_vec(),
                "too short to hold a complete Ogg page",
            ),
            (
                "bad capture",
                b"XXXX"
                    .iter()
                    .copied()
                    .chain(std::iter::repeat_n(0u8, 40))
                    .collect(),
                "missing OggS capture",
            ),
            (
                "bad version",
                {
                    let mut page = two_page_stream(1);
                    page[4] = 1;
                    page
                },
                "unsupported Ogg page version 1",
            ),
            (
                "reserved bits",
                {
                    let mut page = two_page_stream(1);
                    page[5] |= 0xF8;
                    page
                },
                "reserved bits",
            ),
            (
                "first page without BOS",
                ogg_page(1, 0, 0, 0, &[1], 1),
                "does not have the BOS flag",
            ),
            (
                "first sequence not zero",
                ogg_page(1, 7, OGG_BOS | OGG_EOS, 0, &[1], 1),
                "sequence 7 instead of 0",
            ),
            (
                "first page continued",
                ogg_page(1, 0, OGG_BOS | OGG_CONTINUED, 0, &[1], 1),
                "marked as a continued packet",
            ),
            (
                "repeated BOS",
                {
                    let mut data = ogg_page(1, 0, OGG_BOS, 0, &[1], 1);
                    data.extend_from_slice(&ogg_page(1, 1, OGG_BOS | OGG_EOS, 0, &[1], 1));
                    data
                },
                "unexpected BOS flag",
            ),
            (
                "granule below -1",
                ogg_page(1, 0, OGG_BOS | OGG_EOS, -2, &[1], 1),
                "invalid granule position",
            ),
            (
                "EOS without granule",
                ogg_page(1, 0, OGG_BOS | OGG_EOS, -1, &[1], 1),
                "has no granule position",
            ),
            (
                "granule goes backwards",
                {
                    let mut data = ogg_page(1, 0, OGG_BOS, 100, &[1], 1);
                    data.extend_from_slice(&ogg_page(1, 1, OGG_EOS, 50, &[1], 1));
                    data
                },
                "granule position went backwards",
            ),
            (
                "missing EOS on last page",
                {
                    let mut data = ogg_page(1, 0, OGG_BOS, 0, &[1], 1);
                    data.extend_from_slice(&ogg_page(1, 1, 0, 48_000, &[1], 1));
                    data
                },
                "does not have the EOS flag",
            ),
            (
                "integer overflow style granule",
                ogg_page(1, 0, OGG_BOS | OGG_EOS, i64::MIN, &[1], 1),
                "invalid granule position",
            ),
        ];
        for (label, data, expected) in cases {
            let err = validate_ogg_stream(&data[..]).unwrap_err();
            assert!(err.contains(expected), "{label}: {err}");
        }

        // Segment table truncated after two of four entries.
        let mut page = ogg_page(1, 0, OGG_BOS, 0, &[1, 1, 1, 1], 4);
        page.truncate(29);
        let err = validate_ogg_stream(&page[..]).unwrap_err();
        assert!(
            err.contains("truncated in its segment table (2 of 4 bytes)"),
            "{err}"
        );

        // Body truncated: the page header and segment table are complete.
        let mut body = ogg_page(1, 0, OGG_BOS, 0, &[1, 1, 1, 1], 4);
        body.truncate(32);
        let err = validate_ogg_stream(&body[..]).unwrap_err();
        assert!(
            err.contains("truncated in its body (1 of 4 bytes)"),
            "{err}"
        );

        // Residual bytes after a complete page (< 27 bytes) are trailing data.
        let mut residual = two_page_stream(1);
        residual.extend_from_slice(&[0xAA; 5]);
        let err = validate_ogg_stream(&residual[..]).unwrap_err();
        assert!(err.contains("found 5 trailing bytes"), "{err}");
    }

    #[cfg(windows)]
    #[test]
    fn stdout_limit_error_kills_child_promptly_and_joins_readers() {
        // ping keeps stdout/stderr open for about a minute; a reader that fails
        // immediately must make the runner kill it instead of waiting for EOF
        // or the 30 s timeout.
        let mut command = Command::new("ping");
        command
            .args(["-n", "60", "127.0.0.1"])
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        let child = command.spawn().expect("spawn ping helper");
        let started = Instant::now();
        let err = run_sidecar_process(
            child,
            Duration::from_secs(30),
            "limit.opus",
            FFMPEG_FILE,
            |mut stdout| -> io::Result<Vec<u8>> {
                let mut first = [0u8; 1];
                stdout.read_exact(&mut first)?;
                Err(output_limit_error(budget_for(1, 1)))
            },
        )
        .err()
        .expect("expected the output limit error");
        let text = format!("{err:#}");
        assert!(text.contains("limit.opus"), "{text}");
        assert!(
            text.contains("FFmpeg sidecar output exceeded the decode limit"),
            "{text}"
        );
        assert!(text.contains("MAX_DECODED_BYTES"), "{text}");
        assert!(
            started.elapsed() < Duration::from_secs(10),
            "early kill/join took too long: {:?}",
            started.elapsed()
        );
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
        SidecarPaths::discover().unwrap_or_else(|err| {
            panic!("this ignored test requires a discoverable FFmpeg sidecar: {err:#}")
        });
        let temp = TempDir::new("sidecar_ext");
        let opus = read_fixture_bytes("tone_48000_stereo.opus");
        let ape = read_fixture_bytes("tone_44100_stereo.ape");
        for (file_name, bytes, rate) in [
            ("copy.ogg", opus.clone(), 48_000u32),
            ("copy.OGG", opus.clone(), 48_000u32),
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
        // Guard against a false pass when no sidecar is installed: without this
        // check every case below would also "fail" with "sidecar not found".
        SidecarPaths::discover().unwrap_or_else(|err| {
            panic!(
                "this ignored test requires a discoverable FFmpeg sidecar (set PM_FFMPEG_SIDECAR): {err:#}"
            )
        });
        let temp = TempDir::new("sidecar_bad");
        let ape = read_fixture_bytes("tone_44100_stereo.ape");
        let opus = read_fixture_bytes("tone_48000_stereo.opus");
        let mut half_ape = ape.clone();
        half_ape.truncate(ape.len() / 2);
        let mut half_opus = opus.clone();
        half_opus.truncate(opus.len() / 2);
        let mut tail1_opus = opus.clone();
        tail1_opus.truncate(opus.len() - 1);
        let mut tail100_opus = opus.clone();
        tail100_opus.truncate(opus.len() - 100);
        let mut tail5000_opus = opus.clone();
        tail5000_opus.truncate(opus.len() - 5_000);
        // The fixture is 23,010 bytes with four pages; the last page starts at
        // 15,128 and carries EOS. Dropping it leaves a complete, EOS-less file.
        let mut last_page_cut_opus = opus.clone();
        last_page_cut_opus.truncate(15_128);
        let flac = read_fixture_bytes("tone_44100_stereo.flac");
        let cases: Vec<(&str, Vec<u8>, &str)> = vec![
            (
                "garbage.ape",
                b"this is not an ape file, just garbage bytes for the sidecar".to_vec(),
                "",
            ),
            (
                "garbage.opus",
                b"this is not an ogg opus file, just garbage bytes for the sidecar".to_vec(),
                "missing OggS capture",
            ),
            ("truncated.ape", half_ape, ""),
            ("truncated.opus", half_opus, "truncated"),
            ("tail1.opus", tail1_opus, "truncated"),
            ("tail100.opus", tail100_opus, "truncated"),
            ("tail5000.opus", tail5000_opus, "truncated"),
            ("cut_last_page.opus", last_page_cut_opus, "EOS"),
            ("flac_as.ape", flac.clone(), ""),
            ("flac_as.ogg", flac.clone(), "missing OggS capture"),
            ("flac_as.opus", flac, "missing OggS capture"),
            ("ape_as.ogg", ape.clone(), "missing OggS capture"),
            ("ape_as.opus", ape, "missing OggS capture"),
        ];
        let dir = temp.path().to_string_lossy().into_owned();
        for (file_name, bytes, expected) in cases {
            let path = temp.write(file_name, &bytes);
            let err = match decode_file(&path) {
                Ok(_) => panic!("{file_name} unexpectedly decoded"),
                Err(err) => err,
            };
            let text = format!("{err:#}");
            assert!(text.contains(file_name), "{file_name}: {text}");
            assert!(text.contains("FFmpeg sidecar"), "{file_name}: {text}");
            assert!(
                !text.contains("sidecar not found"),
                "{file_name}: sidecar was not discovered: {text}"
            );
            assert!(
                !text.contains("set PM_FFMPEG_SIDECAR"),
                "{file_name}: sidecar was not discovered: {text}"
            );
            if !expected.is_empty() {
                assert!(
                    text.contains(expected),
                    "{file_name}: expected {expected:?} in {text}"
                );
            }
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

    #[test]
    #[ignore = "requires FFmpeg sidecar; set PM_FFMPEG_SIDECAR and run: cargo test --offline -- --ignored"]
    fn pinned_verification_accepts_the_real_sidecar_and_rejects_tampered_copies() {
        let sidecar = SidecarPaths::discover().unwrap_or_else(|err| {
            panic!("this ignored test requires a discoverable FFmpeg sidecar: {err:#}")
        });
        verify_sidecar_pair(&sidecar, &PINNED_FFMPEG_SHA256, &PINNED_FFPROBE_SHA256)
            .expect("the configured real sidecar must match the pinned SHA-256 values");

        // Bundled discovery (no env override) of the real bin directory runs
        // the pinned verification through the OnceLock cache and succeeds.
        let bin_dir = sidecar.ffmpeg.parent().expect("ffmpeg parent directory");
        let bundled = SidecarPaths::discover_from(None, Some(bin_dir))
            .expect("bundled discovery with pinned hashes");
        assert_eq!(bundled.ffmpeg, sidecar.ffmpeg);
        assert_eq!(bundled.ffprobe, sidecar.ffprobe);

        let ffmpeg_bytes = std::fs::read(&sidecar.ffmpeg).expect("read real ffmpeg");
        let ffprobe_bytes = std::fs::read(&sidecar.ffprobe).expect("read real ffprobe");
        let temp = TempDir::new("pinned_tamper");
        let leak = temp.path().to_string_lossy().into_owned();

        let mut tampered_ffmpeg = ffmpeg_bytes.clone();
        let last = tampered_ffmpeg.len() - 1;
        tampered_ffmpeg[last] ^= 0xFF;
        let bad_ffmpeg = temp.write(FFMPEG_FILE, &tampered_ffmpeg);
        let good_ffprobe = temp.write(FFPROBE_FILE, &ffprobe_bytes);
        let err = verify_sidecar_pair(
            &SidecarPaths {
                ffmpeg: bad_ffmpeg,
                ffprobe: good_ffprobe,
            },
            &PINNED_FFMPEG_SHA256,
            &PINNED_FFPROBE_SHA256,
        )
        .unwrap_err();
        assert!(
            err.starts_with("FFmpeg sidecar verification failed"),
            "{err}"
        );
        assert!(err.contains(FFMPEG_FILE), "{err}");
        assert!(!err.contains(&leak), "leaked dir: {err}");

        let good_ffmpeg = temp.write(FFMPEG_FILE, &ffmpeg_bytes);
        let mut tampered_ffprobe = ffprobe_bytes.clone();
        let last = tampered_ffprobe.len() - 1;
        tampered_ffprobe[last] ^= 0xFF;
        let bad_ffprobe = temp.write(FFPROBE_FILE, &tampered_ffprobe);
        let err = verify_sidecar_pair(
            &SidecarPaths {
                ffmpeg: good_ffmpeg,
                ffprobe: bad_ffprobe,
            },
            &PINNED_FFMPEG_SHA256,
            &PINNED_FFPROBE_SHA256,
        )
        .unwrap_err();
        assert!(
            err.starts_with("FFmpeg sidecar verification failed"),
            "{err}"
        );
        assert!(err.contains(FFPROBE_FILE), "{err}");
        assert!(!err.contains(&leak), "leaked dir: {err}");
    }
}
