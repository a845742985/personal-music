//! Content and tag inspection for uploaded audio files (PC9 upload gate).
//!
//! [`inspect_upload`] checks a candidate file *by content* rather than
//! trusting its extension:
//! - Only the application's upload allowlist is accepted: `.mp3`, `.flac`,
//!   `.wav`, `.ape`, `.opus` (case-insensitive). `.ogg` is deliberately
//!   rejected even when it contains Ogg Opus, matching the scanner/upload
//!   allowlist; `decode.rs` itself still supports `.ogg`.
//! - The extension must match the content (for example APE bytes renamed
//!   `.mp3` are rejected). Detection uses lofty's content sniffing without an
//!   extension hint; MP3 additionally uses the same ID3/frame prefix check as
//!   `decode.rs`.
//! - Lightweight container checks catch obvious truncation: Ogg page walk
//!   (reusing `sidecar::validate_ogg_container`), RIFF declared size, FLAC
//!   metadata-block walk, and the APE `MAC ` signature.
//! - lofty then parses tags and audio properties with cover art disabled.
//!   A successful parse is required for both `tag_readable` and `playable`.
//!
//! Scope limits: this is a header/structure probe, not a full decoder. Tail
//! truncation *inside* MP3/FLAC/APE audio frames is not detected here; it is
//! detected later by the real decoder. Ogg and WAV are stricter because their
//! complete length is verifiable from container metadata. Errors from
//! opening/statting the path contain only the file's base name and, on
//! Windows, the raw OS code.

use std::fs::File;
use std::io::{self, BufReader, ErrorKind, Read, Seek, SeekFrom};
use std::path::Path;

use lofty::config::ParseOptions;
use lofty::file::{AudioFile, FileType};
use lofty::probe::Probe;

use crate::decode::{self, DecodeRoute, SymphoniaKind};
use crate::logging::display_name;
use crate::sidecar::{self, SidecarKind};

/// Result of inspecting a candidate upload file.
///
/// `playable` means: the extension is in the allowlist, the sniffed content
/// matches it, the lightweight container check passed, and lofty could read
/// audio properties (duration > 0, sample rate > 0, channels > 0). This is a
/// format/route check, not a full decode of every audio frame.
///
/// `tag_readable` is true when lofty parsed the container's tag region and
/// properties; files with no tags count as readable. If lofty's parse fails,
/// both `tag_readable` and `playable` are false and `reason` is
/// `CONTAINER_OR_TAGS_UNREADABLE`.
///
/// `reason` is `None` exactly when `playable` and `tag_readable` are true.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AudioUploadInspection {
    /// Sniffed format: `mp3`, `flac`, `wav`, `ape`, `opus`, or another lofty
    /// container name (`vorbis`, `aac`, `mp4`, …); `None` when unrecognized.
    pub detected_format: Option<String>,
    /// Whether the detected container matches the (allowlisted) extension.
    pub extension_matches: bool,
    /// Whether the file satisfies the upload playability gate described above.
    pub playable: bool,
    /// Whether lofty could parse the container's tags and properties.
    pub tag_readable: bool,
    /// Stable reason code when the file is not accepted; `None` on success.
    pub reason: Option<String>,
}

/// Structured error kind for [`inspect_upload`].
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UploadProbeErrorKind {
    /// The path does not exist.
    NotFound,
    /// The path exists but is not a regular file (for example a directory).
    NotAFile,
    /// Access was denied or the file is locked without read sharing.
    PermissionDenied,
    /// The path argument itself is invalid (for example contains NUL).
    InvalidInput,
    /// Any other I/O error.
    Io,
}

/// Safe error for opening/statting an upload candidate.
///
/// `message` only contains the operation, the file's base name and an optional
/// Win32 code; it never contains directories or raw OS message text.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UploadProbeError {
    /// Structured classification.
    pub kind: UploadProbeErrorKind,
    /// Raw OS error code (Win32 code on Windows), when available.
    pub win32_code: Option<u32>,
    /// Safe message: operation + base name + code only.
    pub message: String,
}

impl UploadProbeError {
    fn from_io(operation: &str, path: &Path, error: &io::Error) -> Self {
        let win32_code = error.raw_os_error().map(|code| code as u32);
        let kind = match win32_code {
            Some(2 | 3) => UploadProbeErrorKind::NotFound,
            Some(5 | 19 | 32 | 33) => UploadProbeErrorKind::PermissionDenied,
            _ => match error.kind() {
                ErrorKind::NotFound => UploadProbeErrorKind::NotFound,
                ErrorKind::PermissionDenied => UploadProbeErrorKind::PermissionDenied,
                ErrorKind::InvalidInput => UploadProbeErrorKind::InvalidInput,
                _ => UploadProbeErrorKind::Io,
            },
        };
        let message = match win32_code {
            Some(code) => format!(
                "{operation} '{}' failed (win32 {code} {})",
                display_name(path),
                win32_code_name(code)
            ),
            None => format!(
                "{operation} '{}' failed ({:?})",
                display_name(path),
                error.kind()
            ),
        };
        Self {
            kind,
            win32_code,
            message,
        }
    }

    fn not_a_file(path: &Path) -> Self {
        Self {
            kind: UploadProbeErrorKind::NotAFile,
            win32_code: None,
            message: format!(
                "inspect_upload '{}' failed: path is not a regular file",
                display_name(path)
            ),
        }
    }
}

impl std::fmt::Display for UploadProbeError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        formatter.write_str(&self.message)
    }
}

impl std::error::Error for UploadProbeError {}

fn win32_code_name(code: u32) -> &'static str {
    match code {
        2 => "ERROR_FILE_NOT_FOUND",
        3 => "ERROR_PATH_NOT_FOUND",
        5 => "ERROR_ACCESS_DENIED",
        19 => "ERROR_WRITE_PROTECT",
        32 => "ERROR_SHARING_VIOLATION",
        33 => "ERROR_LOCK_VIOLATION",
        123 => "ERROR_INVALID_NAME",
        _ => "WIN32_ERROR",
    }
}

/// Inspects one upload candidate at `path`.
///
/// Missing paths, directories and other non-regular files are errors with safe
/// messages (see [`UploadProbeError`]). For an existing regular file the
/// function returns an [`AudioUploadInspection`]; failed extension/content/
/// structure/tag checks are reported as `playable = false` with a stable
/// `reason` code rather than as an error.
pub fn inspect_upload(path: &Path) -> Result<AudioUploadInspection, UploadProbeError> {
    let metadata = std::fs::metadata(path)
        .map_err(|error| UploadProbeError::from_io("inspect_upload", path, &error))?;
    if !metadata.is_file() {
        return Err(UploadProbeError::not_a_file(path));
    }

    // The upload allowlist is exactly the decode routing minus .ogg. Using
    // decode::route_for_path here keeps the two lists from drifting.
    let Some(expected) = expected_format(path) else {
        return Ok(AudioUploadInspection {
            detected_format: None,
            extension_matches: false,
            playable: false,
            tag_readable: false,
            reason: Some("UNSUPPORTED_EXTENSION".to_string()),
        });
    };

    let file = File::open(path)
        .map_err(|error| UploadProbeError::from_io("inspect_upload", path, &error))?;
    // Do not pass an extension hint: the file type must come from the bytes.
    let probe = Probe::new(BufReader::new(file))
        .options(ParseOptions::new().read_cover_art(false))
        .guess_file_type()
        .map_err(|error| UploadProbeError::from_io("sniff upload", path, &error))?;
    let Some(detected) = probe.file_type() else {
        return Ok(rejected(None, false, "UNRECOGNIZED_CONTENT"));
    };
    let detected_name = format_name(detected);
    if detected_name != expected {
        return Ok(rejected(Some(detected_name), false, "EXTENSION_MISMATCH"));
    }

    if let Err(reason) = validate_container(path, expected, metadata.len()) {
        return Ok(AudioUploadInspection {
            detected_format: Some(detected_name.to_string()),
            extension_matches: true,
            playable: false,
            tag_readable: false,
            reason: Some(reason.to_string()),
        });
    }

    match probe.read() {
        Ok(tagged) => {
            let properties = tagged.properties();
            let has_audio_properties = !properties.duration().is_zero()
                && properties.sample_rate().is_some_and(|rate| rate > 0)
                && properties.channels().is_some_and(|channels| channels > 0);
            if has_audio_properties {
                Ok(AudioUploadInspection {
                    detected_format: Some(detected_name.to_string()),
                    extension_matches: true,
                    playable: true,
                    tag_readable: true,
                    reason: None,
                })
            } else {
                Ok(AudioUploadInspection {
                    detected_format: Some(detected_name.to_string()),
                    extension_matches: true,
                    playable: false,
                    tag_readable: true,
                    reason: Some("AUDIO_PROPERTIES_UNREADABLE".to_string()),
                })
            }
        }
        Err(_) => Ok(AudioUploadInspection {
            detected_format: Some(detected_name.to_string()),
            extension_matches: true,
            playable: false,
            tag_readable: false,
            reason: Some("CONTAINER_OR_TAGS_UNREADABLE".to_string()),
        }),
    }
}

fn rejected(
    detected: Option<&str>,
    extension_matches: bool,
    reason: &str,
) -> AudioUploadInspection {
    AudioUploadInspection {
        detected_format: detected.map(str::to_string),
        extension_matches,
        playable: false,
        tag_readable: false,
        reason: Some(reason.to_string()),
    }
}

/// Upload allowlist derived from the decoder route (minus `.ogg`).
fn expected_format(path: &Path) -> Option<&'static str> {
    match decode::route_for_path(path) {
        DecodeRoute::Symphonia(SymphoniaKind::Mp3) => Some("mp3"),
        DecodeRoute::Symphonia(SymphoniaKind::Flac) => Some("flac"),
        DecodeRoute::Symphonia(SymphoniaKind::Wav) => Some("wav"),
        DecodeRoute::Sidecar(SidecarKind::Ape) => Some("ape"),
        DecodeRoute::Sidecar(SidecarKind::Opus) => Some("opus"),
        // .ogg decodes in decode.rs, but the product allowlist rejects it.
        DecodeRoute::Sidecar(SidecarKind::Ogg) | DecodeRoute::Unsupported => None,
    }
}

fn format_name(file_type: FileType) -> &'static str {
    match file_type {
        FileType::Mpeg => "mp3",
        FileType::Flac => "flac",
        FileType::Wav => "wav",
        FileType::Ape => "ape",
        FileType::Opus => "opus",
        FileType::Vorbis => "vorbis",
        FileType::Speex => "speex",
        FileType::Aac => "aac",
        FileType::Aiff => "aiff",
        FileType::Mp4 => "mp4",
        FileType::Mpc => "mpc",
        FileType::WavPack => "wavpack",
        FileType::Dsf => "dsf",
        FileType::Dff => "dff",
        FileType::Custom(name) => name,
        _ => "other",
    }
}

fn validate_container(path: &Path, expected: &str, file_len: u64) -> Result<(), &'static str> {
    match expected {
        "mp3" => validate_mp3_prefix(path),
        "flac" => validate_flac_structure(path, file_len),
        "wav" => validate_wav_riff(path, file_len),
        "ape" => validate_ape_signature(path),
        "opus" => sidecar::validate_ogg_container(path).map_err(|_| "OGG_CONTAINER_INCOMPLETE"),
        _ => Err("CONTAINER_INVALID"),
    }
}

fn read_up_to(file: &mut File, buffer: &mut [u8]) -> io::Result<usize> {
    let mut filled = 0usize;
    while filled < buffer.len() {
        match file.read(&mut buffer[filled..]) {
            Ok(0) => break,
            Ok(count) => filled += count,
            Err(error) if error.kind() == ErrorKind::Interrupted => continue,
            Err(error) => return Err(error),
        }
    }
    Ok(filled)
}

fn read_prefix(path: &Path, buffer: &mut [u8]) -> io::Result<usize> {
    let mut file = File::open(path)?;
    read_up_to(&mut file, buffer)
}

/// Same conservative ID3/frame prefix check used by `decode.rs` for `.mp3`.
fn validate_mp3_prefix(path: &Path) -> Result<(), &'static str> {
    let mut prefix = [0u8; 4];
    let filled = read_prefix(path, &mut prefix).map_err(|_| "MP3_SIGNATURE_MISSING")?;
    if decode::looks_like_mp3(&prefix[..filled]) {
        Ok(())
    } else {
        Err("MP3_SIGNATURE_MISSING")
    }
}

/// `decode.rs` routes `.ape` to the FFmpeg sidecar, whose ffprobe rejects APE
/// with a leading ID3v2 tag; require the APE `MAC ` signature at offset 0.
fn validate_ape_signature(path: &Path) -> Result<(), &'static str> {
    let mut signature = [0u8; 4];
    let filled = read_prefix(path, &mut signature).map_err(|_| "APE_SIGNATURE_MISSING")?;
    if filled == signature.len() && &signature == b"MAC " {
        Ok(())
    } else {
        Err("APE_SIGNATURE_MISSING")
    }
}

/// Standard RIFF/WAVE size check: the declared RIFF size must fit the file.
/// Extra trailing bytes are tolerated; RF64 (`RF64`/`RIFF` size 0xFFFFFFFF) is
/// outside this product's upload set and will be rejected as truncated.
fn validate_wav_riff(path: &Path, file_len: u64) -> Result<(), &'static str> {
    let mut header = [0u8; 12];
    let filled = read_prefix(path, &mut header).map_err(|_| "WAV_RIFF_TRUNCATED")?;
    if filled != header.len() || &header[0..4] != b"RIFF" || &header[8..12] != b"WAVE" {
        return Err("WAV_RIFF_INVALID");
    }
    let declared = u64::from(u32::from_le_bytes([
        header[4], header[5], header[6], header[7],
    ]));
    let needed = declared.checked_add(8).ok_or("WAV_RIFF_INVALID")?;
    if needed > file_len {
        return Err("WAV_RIFF_TRUNCATED");
    }
    Ok(())
}

/// Walks FLAC metadata blocks (`STREAMINFO` first with length 34) and requires
/// the beginning of an audio frame after the last metadata block. An optional
/// leading ID3v2 tag is skipped because Symphonia's FLAC probe accepts one.
///
/// This catches metadata/header truncation and a missing audio payload. Tail
/// truncation inside later FLAC frames is not detected at inspection time.
fn validate_flac_structure(path: &Path, file_len: u64) -> Result<(), &'static str> {
    const INVALID: &str = "FLAC_STRUCTURE_INVALID";
    let mut file = File::open(path).map_err(|_| INVALID)?;
    let mut first = [0u8; 10];
    let filled = read_up_to(&mut file, &mut first).map_err(|_| INVALID)?;
    let flac_offset = if filled == first.len() && &first[0..3] == b"ID3" {
        let major = first[3];
        let flags = first[5];
        if first[6..10].iter().any(|byte| byte & 0x80 != 0) {
            return Err(INVALID);
        }
        let tag_size = (u64::from(first[6]) << 21)
            | (u64::from(first[7]) << 14)
            | (u64::from(first[8]) << 7)
            | u64::from(first[9]);
        let mut offset = 10 + tag_size;
        if major == 4 && flags & 0x10 != 0 {
            offset = offset.checked_add(10).ok_or(INVALID)?;
        }
        offset
    } else {
        0
    };
    if flac_offset > file_len.saturating_sub(4) {
        return Err(INVALID);
    }
    file.seek(SeekFrom::Start(flac_offset))
        .map_err(|_| INVALID)?;
    let mut magic = [0u8; 4];
    file.read_exact(&mut magic).map_err(|_| INVALID)?;
    if &magic != b"fLaC" {
        return Err(INVALID);
    }
    let mut offset = flac_offset + 4;
    let mut saw_streaminfo = false;
    loop {
        if offset.checked_add(4).is_none_or(|end| end > file_len) {
            return Err(INVALID);
        }
        let mut header = [0u8; 4];
        file.read_exact(&mut header).map_err(|_| INVALID)?;
        let is_last = header[0] & 0x80 != 0;
        let block_type = header[0] & 0x7F;
        let length =
            (u64::from(header[1]) << 16) | (u64::from(header[2]) << 8) | u64::from(header[3]);
        if block_type == 127 {
            return Err(INVALID);
        }
        let block_end = offset
            .checked_add(4)
            .and_then(|value| value.checked_add(length))
            .ok_or(INVALID)?;
        if block_end > file_len {
            return Err(INVALID);
        }
        if !saw_streaminfo {
            if block_type != 0 || length != 34 {
                return Err(INVALID);
            }
            saw_streaminfo = true;
        } else if block_type == 0 {
            // STREAMINFO must appear exactly once.
            return Err(INVALID);
        }
        offset = block_end;
        if is_last {
            break;
        }
        file.seek(SeekFrom::Start(offset)).map_err(|_| INVALID)?;
    }
    // A FLAC stream must contain at least one audio frame after metadata;
    // its header starts with sync bits 0xFFF8/0xFFF9 (mask 0xFC).
    if offset.checked_add(2).is_none_or(|end| end > file_len) {
        return Err(INVALID);
    }
    file.seek(SeekFrom::Start(offset)).map_err(|_| INVALID)?;
    let mut frame_sync = [0u8; 2];
    file.read_exact(&mut frame_sync).map_err(|_| INVALID)?;
    if frame_sync[0] != 0xFF || frame_sync[1] & 0xFC != 0xF8 {
        return Err(INVALID);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::path::{Path, PathBuf};
    use std::sync::atomic::{AtomicU64, Ordering};

    static NEXT_ID: AtomicU64 = AtomicU64::new(0);

    /// Test temp base lives on D: when available (the workspace is on E:);
    /// override with PM_PC9B_TEST_TMP. Falls back to std temp_dir elsewhere.
    fn test_base() -> PathBuf {
        if let Some(value) = std::env::var_os("PM_PC9B_TEST_TMP") {
            if !value.is_empty() {
                return PathBuf::from(value);
            }
        }
        #[cfg(windows)]
        {
            let preferred = PathBuf::from(r"D:\toolchains\cache\pm9b-test-tmp");
            if Path::new("D:\\").is_dir() && fs::create_dir_all(&preferred).is_ok() {
                return preferred;
            }
        }
        std::env::temp_dir().join("pm9b-test-tmp")
    }

    struct TempDir {
        path: PathBuf,
    }

    impl TempDir {
        fn new(tag: &str) -> Self {
            let id = NEXT_ID.fetch_add(1, Ordering::Relaxed);
            let base = test_base();
            fs::create_dir_all(&base).expect("create test base");
            let path = base.join(format!("pm9b_upload_{}_{}_{}", std::process::id(), tag, id));
            let _ = fs::remove_dir_all(&path);
            fs::create_dir_all(&path).expect("create test dir");
            Self { path }
        }

        fn path(&self) -> &Path {
            &self.path
        }

        fn write(&self, relative: &str, bytes: &[u8]) -> PathBuf {
            let path = self.path.join(relative);
            if let Some(parent) = path.parent() {
                fs::create_dir_all(parent).expect("create temp parent");
            }
            fs::write(&path, bytes).expect("write temp file");
            path
        }
    }

    impl Drop for TempDir {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.path);
        }
    }

    fn fixture(name: &str) -> PathBuf {
        let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("fixtures")
            .join("audio")
            .join(name);
        assert!(
            path.is_file(),
            "missing fixture {}; run scripts/gen-audio-fixtures.ps1 first",
            path.display()
        );
        path
    }

    fn fixture_bytes(name: &str) -> Vec<u8> {
        fs::read(fixture(name)).expect("read fixture bytes")
    }

    fn tagged_fixture(name: &str) -> PathBuf {
        let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("tests")
            .join("fixtures")
            .join(name);
        assert!(path.is_file(), "missing tagged fixture {}", path.display());
        path
    }

    #[test]
    fn five_supported_fixtures_are_playable_with_matching_extension() {
        for (name, expected_format) in [
            ("tone_44100_stereo.mp3", "mp3"),
            ("tone_44100_stereo.flac", "flac"),
            ("tone_44100_stereo.wav", "wav"),
            ("tone_44100_stereo.ape", "ape"),
            ("tone_48000_stereo.opus", "opus"),
        ] {
            let inspection =
                inspect_upload(&fixture(name)).unwrap_or_else(|error| panic!("{name}: {error}"));
            assert_eq!(
                inspection.detected_format.as_deref(),
                Some(expected_format),
                "{name}"
            );
            assert!(inspection.extension_matches, "{name}: {inspection:?}");
            assert!(inspection.playable, "{name}: {inspection:?}");
            assert!(inspection.tag_readable, "{name}: {inspection:?}");
            assert_eq!(inspection.reason, None, "{name}: {inspection:?}");
        }
    }

    #[test]
    fn tagged_fixtures_report_readable_tags() {
        for (name, expected_format) in [
            ("tagged_cover.mp3", "mp3"),
            ("tagged_cover.flac", "flac"),
            ("tagged_nocover.wav", "wav"),
        ] {
            let inspection = inspect_upload(&tagged_fixture(name))
                .unwrap_or_else(|error| panic!("{name}: {error}"));
            assert_eq!(
                inspection.detected_format.as_deref(),
                Some(expected_format),
                "{name}"
            );
            assert!(inspection.extension_matches, "{name}: {inspection:?}");
            assert!(inspection.playable, "{name}: {inspection:?}");
            assert!(inspection.tag_readable, "{name}: {inspection:?}");
            assert_eq!(inspection.reason, None, "{name}: {inspection:?}");
        }
    }

    #[test]
    fn mismatched_extensions_are_rejected_even_with_valid_audio_bytes() {
        let tmp = TempDir::new("mismatch");
        for (file_name, fixture_name, detected_format) in [
            ("ape-as-mp3.mp3", "tone_44100_stereo.ape", "ape"),
            ("flac-as-wav.wav", "tone_44100_stereo.flac", "flac"),
            ("wav-as-flac.flac", "tone_44100_stereo.wav", "wav"),
            ("opus-as-mp3.mp3", "tone_48000_stereo.opus", "opus"),
            ("mp3-as-opus.opus", "tone_44100_stereo.mp3", "mp3"),
        ] {
            let path = tmp.write(file_name, &fixture_bytes(fixture_name));
            let inspection = inspect_upload(&path).expect("inspection");
            assert_eq!(
                inspection.detected_format.as_deref(),
                Some(detected_format),
                "{file_name}: {inspection:?}"
            );
            assert!(!inspection.extension_matches, "{file_name}: {inspection:?}");
            assert!(!inspection.playable, "{file_name}: {inspection:?}");
            assert!(!inspection.tag_readable, "{file_name}: {inspection:?}");
            assert_eq!(
                inspection.reason.as_deref(),
                Some("EXTENSION_MISMATCH"),
                "{file_name}: {inspection:?}"
            );
        }
    }

    #[test]
    fn ogg_extension_is_rejected_even_for_valid_opus_content() {
        let tmp = TempDir::new("ogg");
        for file_name in ["track.ogg", "track.OGG"] {
            let path = tmp.write(file_name, &fixture_bytes("tone_48000_stereo.opus"));
            let inspection = inspect_upload(&path).expect("inspection");
            assert_eq!(inspection.detected_format, None, "{file_name}");
            assert!(!inspection.extension_matches, "{file_name}");
            assert!(!inspection.playable, "{file_name}");
            assert!(!inspection.tag_readable, "{file_name}");
            assert_eq!(
                inspection.reason.as_deref(),
                Some("UNSUPPORTED_EXTENSION"),
                "{file_name}"
            );
        }
        // Unknown extensions are rejected for the same reason, even with audio bytes.
        let path = tmp.write("track.txt", &fixture_bytes("tone_44100_stereo.mp3"));
        let inspection = inspect_upload(&path).expect("inspection");
        assert_eq!(inspection.reason.as_deref(), Some("UNSUPPORTED_EXTENSION"));
        assert!(!inspection.playable);
    }

    #[test]
    fn garbage_content_is_unrecognized_for_every_allowed_extension() {
        let tmp = TempDir::new("garbage");
        for extension in ["mp3", "flac", "wav", "ape", "opus"] {
            let file_name = format!("garbage.{extension}");
            let path = tmp.write(
                &file_name,
                b"this is plain text, not an audio container at all",
            );
            let inspection = inspect_upload(&path).expect("inspection");
            assert_eq!(
                inspection.detected_format, None,
                "{file_name}: {inspection:?}"
            );
            assert!(!inspection.extension_matches, "{file_name}");
            assert!(!inspection.playable, "{file_name}");
            assert!(!inspection.tag_readable, "{file_name}");
            assert_eq!(
                inspection.reason.as_deref(),
                Some("UNRECOGNIZED_CONTENT"),
                "{file_name}: {inspection:?}"
            );
        }
    }

    #[test]
    fn truncated_containers_are_rejected_or_marked_not_playable() {
        let tmp = TempDir::new("truncated");

        // Ogg: cutting the tail by one byte breaks the complete-page/EOS walk.
        let opus = fixture_bytes("tone_48000_stereo.opus");
        let path = tmp.write("tail-cut.opus", &opus[..opus.len() - 1]);
        let inspection = inspect_upload(&path).expect("inspection");
        assert_eq!(inspection.detected_format.as_deref(), Some("opus"));
        assert!(inspection.extension_matches);
        assert!(!inspection.playable, "{inspection:?}");
        assert!(!inspection.tag_readable);
        assert_eq!(
            inspection.reason.as_deref(),
            Some("OGG_CONTAINER_INCOMPLETE")
        );

        // WAV: the RIFF declared size exceeds the truncated file.
        let wav = fixture_bytes("tone_44100_stereo.wav");
        let path = tmp.write("tail-cut.wav", &wav[..1_000]);
        let inspection = inspect_upload(&path).expect("inspection");
        assert_eq!(inspection.detected_format.as_deref(), Some("wav"));
        assert!(inspection.extension_matches);
        assert!(!inspection.playable, "{inspection:?}");
        assert!(!inspection.tag_readable);
        assert_eq!(inspection.reason.as_deref(), Some("WAV_RIFF_TRUNCATED"));

        // FLAC: truncated inside STREAMINFO.
        let flac = fixture_bytes("tone_44100_stereo.flac");
        let path = tmp.write("header-cut.flac", &flac[..16]);
        let inspection = inspect_upload(&path).expect("inspection");
        assert_eq!(inspection.detected_format.as_deref(), Some("flac"));
        assert!(inspection.extension_matches);
        assert!(!inspection.playable, "{inspection:?}");
        assert_eq!(inspection.reason.as_deref(), Some("FLAC_STRUCTURE_INVALID"));

        // MP3: only the ID3 header, no MPEG frames.
        let mp3 = fixture_bytes("tone_44100_stereo.mp3");
        let path = tmp.write("header-cut.mp3", &mp3[..10]);
        let inspection = inspect_upload(&path).expect("inspection");
        assert!(!inspection.playable, "{inspection:?}");
        assert!(!inspection.tag_readable, "{inspection:?}");
        assert!(inspection.reason.is_some(), "{inspection:?}");

        // APE: only the signature, no usable header.
        let ape = fixture_bytes("tone_44100_stereo.ape");
        let path = tmp.write("header-cut.ape", &ape[..10]);
        let inspection = inspect_upload(&path).expect("inspection");
        assert_eq!(inspection.detected_format.as_deref(), Some("ape"));
        assert!(!inspection.playable, "{inspection:?}");
        assert!(inspection.reason.is_some(), "{inspection:?}");
    }

    #[test]
    fn missing_and_directory_paths_return_safe_errors() {
        let tmp = TempDir::new("errors");
        let secret_dir = tmp.path().join("secret_directory_name");
        fs::create_dir_all(&secret_dir).expect("create secret dir");
        let missing = secret_dir.join("missing song.mp3");
        let parent = tmp.path().to_string_lossy().into_owned();

        let error = inspect_upload(&missing).unwrap_err();
        assert_eq!(error.kind, UploadProbeErrorKind::NotFound);
        assert!(matches!(error.win32_code, Some(2 | 3)), "{error:?}");
        assert!(error.message.contains("missing song.mp3"), "{error:?}");
        assert!(
            !error.message.contains("secret_directory_name"),
            "{error:?}"
        );
        assert!(!error.message.contains(&parent), "{error:?}");
        assert!(!error.to_string().contains("secret_directory_name"));

        let error = inspect_upload(&secret_dir).unwrap_err();
        assert_eq!(error.kind, UploadProbeErrorKind::NotAFile);
        assert!(error.message.contains("secret_directory_name"), "{error:?}");
        assert!(!error.message.contains(&parent), "{error:?}");
        assert!(!error.to_string().contains(&parent));
    }

    #[test]
    fn chinese_and_space_paths_are_accepted() {
        let tmp = TempDir::new("unicode");
        let flac = tmp.write(
            "中文 空格 目录/我的 歌曲.flac",
            &fixture_bytes("tone_44100_stereo.flac"),
        );
        let inspection = inspect_upload(&flac).expect("inspect Chinese/space FLAC path");
        assert_eq!(inspection.detected_format.as_deref(), Some("flac"));
        assert!(inspection.extension_matches, "{inspection:?}");
        assert!(inspection.playable, "{inspection:?}");
        assert!(inspection.tag_readable, "{inspection:?}");
        assert_eq!(inspection.reason, None);

        let opus = tmp.write(
            "中文 空格 目录/测试 音频.opus",
            &fixture_bytes("tone_48000_stereo.opus"),
        );
        let inspection = inspect_upload(&opus).expect("inspect Chinese/space Opus path");
        assert_eq!(inspection.detected_format.as_deref(), Some("opus"));
        assert!(inspection.extension_matches, "{inspection:?}");
        assert!(inspection.playable, "{inspection:?}");
        assert!(inspection.tag_readable, "{inspection:?}");
        assert_eq!(inspection.reason, None);
    }

    #[test]
    fn uppercase_extensions_are_case_insensitive() {
        let tmp = TempDir::new("uppercase");
        for (file_name, fixture_name, expected_format) in [
            ("TONE.OPUS", "tone_48000_stereo.opus", "opus"),
            ("TONE.MP3", "tone_44100_stereo.mp3", "mp3"),
            ("TONE.APE", "tone_44100_stereo.ape", "ape"),
        ] {
            let path = tmp.write(file_name, &fixture_bytes(fixture_name));
            let inspection = inspect_upload(&path).expect("inspection");
            assert_eq!(
                inspection.detected_format.as_deref(),
                Some(expected_format),
                "{file_name}: {inspection:?}"
            );
            assert!(inspection.extension_matches, "{file_name}: {inspection:?}");
            assert!(inspection.playable, "{file_name}: {inspection:?}");
            assert!(inspection.tag_readable, "{file_name}: {inspection:?}");
            assert_eq!(inspection.reason, None, "{file_name}: {inspection:?}");
        }
    }

    #[test]
    fn id3_prefixed_flac_is_accepted_but_id3_prefixed_ape_is_not() {
        let tmp = TempDir::new("id3-prefix");
        let id3_header = [0x49, 0x44, 0x33, 0x04, 0x00, 0x00, 0, 0, 0, 0];

        // Symphonia's FLAC probe accepts a leading ID3v2 tag, so the upload
        // gate does too; lofty reads tags/properties through the prefix.
        let mut flac = id3_header.to_vec();
        flac.extend_from_slice(&fixture_bytes("tone_44100_stereo.flac"));
        let path = tmp.write("id3-prefixed.flac", &flac);
        let inspection = inspect_upload(&path).expect("inspection");
        assert_eq!(inspection.detected_format.as_deref(), Some("flac"));
        assert!(inspection.extension_matches, "{inspection:?}");
        assert!(inspection.playable, "{inspection:?}");
        assert!(inspection.tag_readable, "{inspection:?}");
        assert_eq!(inspection.reason, None);

        // The FFmpeg sidecar used for .ape rejects ID3-prefixed APE (verified
        // with the pinned ffprobe), so the upload gate does as well.
        let mut ape = id3_header.to_vec();
        ape.extend_from_slice(&fixture_bytes("tone_44100_stereo.ape"));
        let path = tmp.write("id3-prefixed.ape", &ape);
        let inspection = inspect_upload(&path).expect("inspection");
        assert_eq!(inspection.detected_format.as_deref(), Some("ape"));
        assert!(inspection.extension_matches, "{inspection:?}");
        assert!(!inspection.playable, "{inspection:?}");
        assert!(!inspection.tag_readable, "{inspection:?}");
        assert_eq!(inspection.reason.as_deref(), Some("APE_SIGNATURE_MISSING"));
    }
}
