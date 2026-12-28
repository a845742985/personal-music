//! S4-03 tag writeback capability gate, safe temporary-file writer and
//! filesystem replacement wrappers (Rust side; FRB is a later task).
//!
//! # Scope
//!
//! Only the V1 allowlist is writable: `.mp3`, `.flac`, `.wav`, `.ape`, `.opus`
//! (case-insensitive). Other containers (including Ogg Vorbis `.ogg`) are
//! always reported read-only even when lofty could write them. Writing always
//! targets the primary tag only (ID3v2 for MP3/WAV, Vorbis comments for
//! FLAC/Opus, APE tag for APE); secondary tags are preserved (`remove_others =
//! false`).
//!
//! # Encoding gate
//!
//! Capabilities and [`tag_write_temp`] both run [`tag_encoding::check_file_encoding`].
//! Only `clean` allows writing. `suspected_gbk` maps to `ENCODING_SUSPECTED`;
//! `invalid_utf8` / `unknown` / `unverified` map to `ENCODING_UNVERIFIED`.
//! The whole track becomes read-only (text and cover); there is no
//! partial-field write and no transcoding UI in V1.
//!
//! # Write flow ([`tag_write_temp`])
//!
//! 1. Validate paths: `source` must exist as a regular file, `temp` must not
//!    exist (never overwritten) and must resolve to a different path than
//!    `source`.
//! 2. Gate on [`tag_capabilities`] (format allowlist, readable/playable,
//!    encoding, format/cover write matrix).
//! 3. Validate the whitelisted fields (`title`, `artist`, `album`, `genre`,
//!    `year`, `trackNumber`; limits in [`MAX_TITLE_CHARS`] etc.) and the
//!    normalized JPEG cover input (SOI/EOI, <= [`MAX_COVER_BYTES`]).
//! 4. Stream-copy `source` to a newly created `temp` (`create_new`, never
//!    overwrites), flush, then rewrite tags through lofty with
//!    `lossy_text_encoding(false)`, `implicit_truncation(false)`,
//!    `remove_others(false)`, `respect_read_only(true)`.
//! 5. Re-open `temp` and verify: every requested field equals the request,
//!    cleared fields are absent, unrequested fields keep their pre-write
//!    values, cover Keep/Remove/Set matches the original pictures.
//! 6. `sync_all` the temporary file, stream-hash it (SHA-256) and return size.
//!
//! The original file is never opened for writing. Any failure after the copy
//! removes `temp`; any failure before the copy leaves no file behind. Error
//! messages are fixed safe strings (plus an optional OS code) and never
//! contain directories, full paths, tag text or cover bytes.
//!
//! # Verified format matrix (lofty 0.26.0, real fixture round-trips)
//!
//! | format | text | cover | notes |
//! | --- | --- | --- | --- |
//! | mp3 | yes | yes | ID3v2; v2.3 sources keep v2.3, new tags are v2.4 |
//! | flac | yes | yes | Vorbis comments / picture block |
//! | wav | yes | yes | ID3v2 chunk; Symphonia decode regression tested |
//! | ape | yes | yes | APE tag; cover stored as binary `Cover Art (Front)` item |
//! | opus | yes | yes | Vorbis comments; sidecar decode regression tested |
//! | ogg / other | no | no | `UNSUPPORTED_FORMAT` |
//!
//! See `native/rust_core/README.md` (WB-B section) and
//! `docs/evidence/2026-12-28-wb-b-rust-write.md` for the measured matrix,
//! including the APE cover read-path note.
//!
//! # ID3v2 version policy
//!
//! Existing ID3v2.2/2.3 tags are rewritten as ID3v2.3; existing ID3v2.4 tags
//! and files without an ID3v2 tag are written as ID3v2.4 (lofty default).
//! This avoids silently downgrading v2.4-only frames while keeping UTF-16
//! support for Chinese/emoji on v2.3 sources. Text is written via lofty's
//! normal encoders (UTF-8 for v2.4, UTF-16 with BOM for v2.3 non-Latin-1);
//! no raw ID3 bytes are hand-written.

use std::fs::{self, File, OpenOptions};
use std::io::{self, Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};

use lofty::ape::{APE_PICTURE_TYPES, ApeFile, ApeItem, ApeTag};
use lofty::config::{ParseOptions, WriteOptions};
use lofty::file::{AudioFile, FileType, TaggedFile, TaggedFileExt};
use lofty::picture::{MimeType, Picture, PictureType};
use lofty::prelude::Accessor;
use lofty::probe::Probe;
use lofty::tag::items::Timestamp;
use lofty::tag::{ItemValue, Tag, TagExt};

pub use crate::fs_ops::ReplaceOutcome;
use crate::fs_ops::{self, FsError, FsErrorKind};
use crate::hash::{hex_encode, sha256, sha256_file};
use crate::tag_encoding::{
    self, EncodingReport, EncodingStatus, REASON_ENCODING_SUSPECTED, REASON_ENCODING_UNVERIFIED,
};
use crate::upload_probe::{self, UploadProbeErrorKind};

/// Capability `reason` / `cover_reason` when the extension/container is not in
/// the V1 allowlist or the file is unreadable/unplayable.
pub const REASON_UNSUPPORTED_FORMAT: &str = "UNSUPPORTED_FORMAT";
/// Capability `reason` when the format is known but deliberately read-only.
pub const REASON_FORMAT_NOT_WRITABLE: &str = "FORMAT_NOT_WRITABLE";
/// Capability `cover_reason` when text is writable but cover changes are not.
pub const REASON_UNSUPPORTED_COVER: &str = "UNSUPPORTED_COVER";

/// Maximum Unicode scalar values for `title`, `artist` and `album`.
pub const MAX_TITLE_CHARS: usize = 512;
/// Maximum Unicode scalar values for `artist`.
pub const MAX_ARTIST_CHARS: usize = 512;
/// Maximum Unicode scalar values for `album`.
pub const MAX_ALBUM_CHARS: usize = 512;
/// Maximum Unicode scalar values for `genre`.
pub const MAX_GENRE_CHARS: usize = 255;
/// Smallest accepted `year` (four-digit years).
pub const MIN_YEAR: u32 = 1000;
/// Largest accepted `year`.
pub const MAX_YEAR: u32 = 9999;
/// Smallest accepted `trackNumber`.
pub const MIN_TRACK_NUMBER: u32 = 1;
/// Largest accepted `trackNumber`.
pub const MAX_TRACK_NUMBER: u32 = 9999;
/// Maximum accepted normalized JPEG cover size (5 MiB, design §6).
pub const MAX_COVER_BYTES: usize = 5 * 1024 * 1024;

const ALLOWED_EXTENSIONS: [&str; 5] = ["mp3", "flac", "wav", "ape", "opus"];
const WRITABLE_FIELDS: [&str; 6] = ["title", "artist", "album", "genre", "year", "trackNumber"];

/// Structured error codes surfaced to the Dart service / FRB layer.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum TagWriteErrorCode {
    /// Source track is missing or not a regular file.
    TrackMissing,
    /// Extension/content is outside the V1 allowlist or not playable.
    UnsupportedFormat,
    /// Format is known but deliberately read-only.
    FormatNotWritable,
    /// Legacy GBK-like encoding was detected; whole track is read-only.
    EncodingSuspected,
    /// Encoding could not be verified (flags, invalid/incomplete data, ...).
    EncodingUnverified,
    /// Field whitelist / length / format validation failed.
    InvalidFields,
    /// Cover input is missing, unreadable or not a structurally valid JPEG.
    CoverInvalid,
    /// Cover input exceeds [`MAX_COVER_BYTES`].
    CoverTooLarge,
    /// Cover input is a different image format or the target format cannot
    /// store covers.
    UnsupportedCover,
    /// The requested temporary path already exists (never overwritten).
    AlreadyExists,
    /// The temporary path is invalid or resolves to the source path.
    InvalidPath,
    /// Streaming copy from source to temp failed.
    CopyFailed,
    /// lofty failed to write the tag.
    TagWriteFailed,
    /// Readback after writing did not match the request.
    ReadbackMismatch,
    /// `sync_all` on the temporary file failed.
    FsyncFailed,
    /// Access was denied by the OS.
    AccessDenied,
    /// Any other filesystem/I/O failure.
    FsError,
}

impl TagWriteErrorCode {
    /// Stable wire/display code (matches the design/error list).
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::TrackMissing => "TRACK_MISSING",
            Self::UnsupportedFormat => "UNSUPPORTED_FORMAT",
            Self::FormatNotWritable => "FORMAT_NOT_WRITABLE",
            Self::EncodingSuspected => "ENCODING_SUSPECTED",
            Self::EncodingUnverified => "ENCODING_UNVERIFIED",
            Self::InvalidFields => "INVALID_FIELDS",
            Self::CoverInvalid => "COVER_INVALID",
            Self::CoverTooLarge => "COVER_TOO_LARGE",
            Self::UnsupportedCover => "UNSUPPORTED_COVER",
            Self::AlreadyExists => "ALREADY_EXISTS",
            Self::InvalidPath => "INVALID_PATH",
            Self::CopyFailed => "COPY_FAILED",
            Self::TagWriteFailed => "TAG_WRITE_FAILED",
            Self::ReadbackMismatch => "READBACK_MISMATCH",
            Self::FsyncFailed => "FSYNC_FAILED",
            Self::AccessDenied => "ACCESS_DENIED",
            Self::FsError => "FS_ERROR",
        }
    }
}

impl std::fmt::Display for TagWriteErrorCode {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        formatter.write_str(self.as_str())
    }
}

/// Error returned by all writeback entry points.
///
/// `message` is a fixed safe text (optionally naming a single field such as
/// `title`); it never contains directories, full paths, tag values or cover
/// bytes. `os_code` carries the raw Win32/OS error code when available.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TagWriteError {
    /// Structured code.
    pub code: TagWriteErrorCode,
    /// Safe user/log message (no paths, no tag text).
    pub message: String,
    /// Raw OS error code when the failure came from an OS call.
    pub os_code: Option<u32>,
}

impl TagWriteError {
    /// Creates an error with a safe message.
    pub fn new(code: TagWriteErrorCode, message: impl Into<String>) -> Self {
        Self {
            code,
            message: message.into(),
            os_code: None,
        }
    }

    fn with_os(code: TagWriteErrorCode, message: impl Into<String>, os_code: Option<u32>) -> Self {
        Self {
            code,
            message: message.into(),
            os_code,
        }
    }

    /// Stable code string (for `CODE: message` FRB strings).
    pub const fn code_str(&self) -> &'static str {
        self.code.as_str()
    }
}

impl std::fmt::Display for TagWriteError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self.os_code {
            Some(code) => write!(
                formatter,
                "{}: {} (os {code})",
                self.code.as_str(),
                self.message
            ),
            None => write!(formatter, "{}: {}", self.code.as_str(), self.message),
        }
    }
}

impl std::error::Error for TagWriteError {}

/// Capability snapshot for one track. `reason` is `Some` when `writable` is
/// `false`; `cover_reason` is `Some` when `cover_writable` is `false`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TagCapabilities {
    /// Container tags could be parsed (even if encoding is suspicious).
    pub readable: bool,
    /// Text and cover writes are allowed (requires clean encoding).
    pub writable: bool,
    /// Content sniffing + structural/audio-properties checks passed.
    pub playable: bool,
    /// Sniffed container (`mp3`/`flac`/`wav`/`ape`/`opus`, or other lofty name).
    pub format: Option<String>,
    /// Stable reason code when `writable == false`.
    pub reason: Option<String>,
    /// Raw-tag encoding gate report.
    pub encoding: EncodingReport,
    /// Whether cover Set/Remove is supported for this file (text may still be
    /// writable when this is false).
    pub cover_writable: bool,
    /// Stable reason code when `cover_writable == false`.
    pub cover_reason: Option<String>,
    /// Writable whitelist fields (the six canonical `trackNumber` names) when
    /// `writable == true`; empty otherwise.
    pub fields: Vec<String>,
}

/// Whitelisted text changes.
///
/// Outer `None` leaves a field untouched; `Some(None)` removes the field;
/// `Some(Some(value))` sets it. `year` and `trackNumber` are canonical decimal
/// strings (`"2024"`, `"7"`) validated by [`tag_write_temp`] (they are set as
/// native numeric tag values and compared numerically on readback).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct TagChanges {
    /// Title (`TIT2` / `TITLE` / `Title`).
    pub title: Option<Option<String>>,
    /// Artist (`TPE1` / `ARTIST` / `Artist`).
    pub artist: Option<Option<String>>,
    /// Album (`TALB` / `ALBUM` / `Album`).
    pub album: Option<Option<String>>,
    /// Genre (`TCON` / `GENRE` / `GENRE`).
    pub genre: Option<Option<String>>,
    /// Four-digit year (`1000..=9999`).
    pub year: Option<Option<String>>,
    /// Positive track number (`1..=9999`), canonical decimal.
    pub track_number: Option<Option<String>>,
}

impl TagChanges {
    /// All-untouched changes.
    pub fn is_empty(&self) -> bool {
        self.title.is_none()
            && self.artist.is_none()
            && self.album.is_none()
            && self.genre.is_none()
            && self.year.is_none()
            && self.track_number.is_none()
    }
}

/// Cover action for [`tag_write_temp`].
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub enum CoverWrite {
    /// Leave the existing embedded pictures untouched and verify they survive
    /// the tag rewrite byte-for-byte (hash + type + MIME).
    #[default]
    Keep,
    /// Remove all embedded pictures (so no cover is selectable).
    Remove,
    /// Replace the front cover with this normalized JPEG file; other picture
    /// types are preserved. Path is read once, before any file mutation.
    Set(PathBuf),
}

/// Result of [`tag_write_temp`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WriteTempResult {
    /// Lowercase 64-hex SHA-256 of the finished temporary file.
    pub written_sha256: String,
    /// Size of the finished temporary file in bytes.
    pub size_bytes: u64,
    /// Sniffed container name (matches [`TagCapabilities::format`]).
    pub format: String,
    /// Requested text fields (canonical names, including cleared ones).
    pub changed_fields: Vec<String>,
    /// Cover action actually applied: `keep`, `remove` or `set`.
    pub cover_action: String,
}

/// Thin wrapper over [`fs_ops::replace_file_with_backup`].
///
/// `ReplaceFileW` success/failure is diagnostic only: the caller must re-read
/// target/backup hashes and identity, then decide roll-forward/rollback from
/// its journal. `Err` is only for rejected inputs / non-Windows / fs errors.
pub fn tag_replace(
    target: &Path,
    temp: &Path,
    backup: &Path,
) -> Result<ReplaceOutcome, TagWriteError> {
    fs_ops::replace_file_with_backup(target, temp, backup).map_err(map_fs_error)
}

/// Rollback primitive: thin wrapper over [`fs_ops::move_replace_validated`].
///
/// Validates nothing. The caller must already have verified that `backup` is
/// the original file (hash and, when recorded, identity), that both paths are
/// inside the allowed boundary and on the same volume.
pub fn tag_rollback(backup: &Path, target: &Path) -> Result<(), TagWriteError> {
    fs_ops::move_replace_validated(backup, target).map_err(map_fs_error)
}

fn map_fs_error(error: FsError) -> TagWriteError {
    let code = match error.kind {
        FsErrorKind::PermissionDenied => TagWriteErrorCode::AccessDenied,
        FsErrorKind::AlreadyExists => TagWriteErrorCode::AlreadyExists,
        _ => TagWriteErrorCode::FsError,
    };
    TagWriteError::with_os(code, error.message, error.win32_code)
}

fn fixed_message(code: TagWriteErrorCode) -> &'static str {
    match code {
        TagWriteErrorCode::TrackMissing => "source track is missing or not a regular file",
        TagWriteErrorCode::UnsupportedFormat => "unsupported or unreadable audio format",
        TagWriteErrorCode::FormatNotWritable => "this format is read-only",
        TagWriteErrorCode::EncodingSuspected => "legacy encoding suspected; track is read-only",
        TagWriteErrorCode::EncodingUnverified => {
            "tag encoding could not be verified; track is read-only"
        }
        TagWriteErrorCode::InvalidFields => "invalid field value",
        TagWriteErrorCode::CoverInvalid => "cover image is invalid",
        TagWriteErrorCode::CoverTooLarge => "cover image is too large",
        TagWriteErrorCode::UnsupportedCover => "cover image format is not supported",
        TagWriteErrorCode::AlreadyExists => "temporary path already exists",
        TagWriteErrorCode::InvalidPath => "temporary path is invalid",
        TagWriteErrorCode::CopyFailed => "failed to copy the track to the temporary file",
        TagWriteErrorCode::TagWriteFailed => "failed to write tags",
        TagWriteErrorCode::ReadbackMismatch => "tag readback verification failed",
        TagWriteErrorCode::FsyncFailed => "failed to flush the temporary file",
        TagWriteErrorCode::AccessDenied => "access denied",
        TagWriteErrorCode::FsError => "filesystem operation failed",
    }
}

fn error(code: TagWriteErrorCode) -> TagWriteError {
    TagWriteError::new(code, fixed_message(code))
}

fn invalid_fields(field: &str) -> TagWriteError {
    TagWriteError::new(
        TagWriteErrorCode::InvalidFields,
        format!("invalid field: {field}"),
    )
}

fn readback_mismatch(field: &str) -> TagWriteError {
    TagWriteError::new(
        TagWriteErrorCode::ReadbackMismatch,
        format!("tag readback verification failed for {field}"),
    )
}

fn io_error_code(error: &io::Error) -> Option<u32> {
    error.raw_os_error().map(|code| code as u32)
}

fn is_access_denied(error: &io::Error) -> bool {
    matches!(io_error_code(error), Some(5 | 19 | 32 | 33))
        || error.kind() == io::ErrorKind::PermissionDenied
}

fn map_io_error(error: &io::Error, fallback: TagWriteErrorCode) -> TagWriteError {
    let code = if is_access_denied(error) {
        TagWriteErrorCode::AccessDenied
    } else {
        fallback
    };
    TagWriteError::with_os(code, fixed_message(code), io_error_code(error))
}

/// Computes the writability/capability snapshot for `path`.
///
/// Missing or non-file paths return `TRACK_MISSING`. Existing files return a
/// snapshot: unsupported/unreadable/unplayable files are `readable = false` or
/// `playable = false` with `writable = false`; encoding problems are reported
/// through `encoding` and `reason`; formats outside the V1 allowlist are
/// read-only (`UNSUPPORTED_FORMAT`). The capability matrix is the static,
/// test-verified matrix documented at module level.
pub fn tag_capabilities(path: &Path) -> Result<TagCapabilities, TagWriteError> {
    let metadata = fs::metadata(path).map_err(|failure| match failure.kind() {
        io::ErrorKind::PermissionDenied => map_io_error(&failure, TagWriteErrorCode::AccessDenied),
        _ => map_io_error(&failure, TagWriteErrorCode::TrackMissing),
    })?;
    if !metadata.is_file() {
        return Err(error(TagWriteErrorCode::TrackMissing));
    }
    let encoding = tag_encoding::check_file_encoding(path);
    if !extension_allowed(path) {
        let (format, readable) = probe_content(path);
        return Ok(read_only_capability(
            readable,
            false,
            format,
            encoding,
            REASON_UNSUPPORTED_FORMAT,
        ));
    }
    let inspection = upload_probe::inspect_upload(path).map_err(map_upload_error)?;
    let format = inspection.detected_format.clone();
    let readable = inspection.tag_readable;
    let playable = inspection.playable && inspection.extension_matches;
    let Some(format_name) = format.clone() else {
        return Ok(read_only_capability(
            readable,
            playable,
            None,
            encoding,
            REASON_UNSUPPORTED_FORMAT,
        ));
    };
    if !inspection.extension_matches {
        return Ok(read_only_capability(
            false,
            false,
            Some(format_name),
            encoding,
            REASON_UNSUPPORTED_FORMAT,
        ));
    }
    if encoding.status == EncodingStatus::SuspectedGbk {
        return Ok(read_only_capability(
            readable,
            playable,
            Some(format_name),
            encoding,
            REASON_ENCODING_SUSPECTED,
        ));
    }
    if !readable || !playable {
        let reason = match encoding.status {
            EncodingStatus::InvalidUtf8 | EncodingStatus::Unverified => REASON_ENCODING_UNVERIFIED,
            _ => REASON_UNSUPPORTED_FORMAT,
        };
        return Ok(read_only_capability(
            readable,
            playable,
            Some(format_name),
            encoding,
            reason,
        ));
    }
    if !encoding.is_clean() {
        let reason = encoding.reason_code().unwrap_or(REASON_ENCODING_UNVERIFIED);
        return Ok(read_only_capability(
            readable,
            playable,
            Some(format_name),
            encoding,
            reason,
        ));
    }
    if !format_writable(&format_name) {
        return Ok(read_only_capability(
            readable,
            playable,
            Some(format_name),
            encoding,
            REASON_FORMAT_NOT_WRITABLE,
        ));
    }
    let cover_writable = format_writable(&format_name);
    Ok(TagCapabilities {
        readable,
        writable: true,
        playable,
        format: Some(format_name),
        reason: None,
        encoding,
        cover_writable,
        cover_reason: (!cover_writable).then(|| REASON_UNSUPPORTED_COVER.to_string()),
        fields: WRITABLE_FIELDS
            .iter()
            .map(|field| (*field).to_string())
            .collect(),
    })
}

fn read_only_capability(
    readable: bool,
    playable: bool,
    format: Option<String>,
    encoding: EncodingReport,
    reason: &str,
) -> TagCapabilities {
    TagCapabilities {
        readable,
        writable: false,
        playable,
        format,
        reason: Some(reason.to_string()),
        encoding,
        cover_writable: false,
        cover_reason: Some(reason.to_string()),
        fields: Vec::new(),
    }
}

fn map_upload_error(failure: upload_probe::UploadProbeError) -> TagWriteError {
    let code = match failure.kind {
        UploadProbeErrorKind::NotFound | UploadProbeErrorKind::NotAFile => {
            TagWriteErrorCode::TrackMissing
        }
        UploadProbeErrorKind::PermissionDenied => TagWriteErrorCode::AccessDenied,
        UploadProbeErrorKind::InvalidInput | UploadProbeErrorKind::Io => TagWriteErrorCode::FsError,
    };
    TagWriteError::with_os(code, fixed_message(code), failure.win32_code)
}

/// Static, test-verified matrix: all five allowlisted formats support text and
/// cover writes. `.ogg` and other containers never reach this function because
/// they are rejected before format inspection.
fn format_writable(format: &str) -> bool {
    matches!(format, "mp3" | "flac" | "wav" | "ape" | "opus")
}

fn extension_allowed(path: &Path) -> bool {
    path.extension()
        .and_then(|extension| extension.to_str())
        .is_some_and(|extension| {
            let lower = extension.to_ascii_lowercase();
            ALLOWED_EXTENSIONS.contains(&lower.as_str())
        })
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

fn probe_content(path: &Path) -> (Option<String>, bool) {
    let Ok(probe) = Probe::open(path) else {
        return (None, false);
    };
    let Ok(probe) = probe
        .options(ParseOptions::new().read_cover_art(false))
        .guess_file_type()
    else {
        return (None, false);
    };
    let Some(file_type) = probe.file_type() else {
        return (None, false);
    };
    let name = format_name(file_type).to_string();
    match probe.read() {
        Ok(_) => (Some(name), true),
        Err(_) => (Some(name), false),
    }
}

#[derive(Debug, Clone)]
struct ValidatedChanges {
    title: Option<Option<String>>,
    artist: Option<Option<String>>,
    album: Option<Option<String>>,
    genre: Option<Option<String>>,
    year: Option<Option<u32>>,
    track_number: Option<Option<u32>>,
}

impl ValidatedChanges {
    fn is_empty(&self) -> bool {
        self.title.is_none()
            && self.artist.is_none()
            && self.album.is_none()
            && self.genre.is_none()
            && self.year.is_none()
            && self.track_number.is_none()
    }

    fn changed_fields(&self) -> Vec<String> {
        let mut fields = Vec::new();
        if self.title.is_some() {
            fields.push("title".to_string());
        }
        if self.artist.is_some() {
            fields.push("artist".to_string());
        }
        if self.album.is_some() {
            fields.push("album".to_string());
        }
        if self.genre.is_some() {
            fields.push("genre".to_string());
        }
        if self.year.is_some() {
            fields.push("year".to_string());
        }
        if self.track_number.is_some() {
            fields.push("trackNumber".to_string());
        }
        fields
    }
}

fn validate_changes(changes: &TagChanges) -> Result<ValidatedChanges, TagWriteError> {
    Ok(ValidatedChanges {
        title: validate_text(&changes.title, "title", MAX_TITLE_CHARS)?,
        artist: validate_text(&changes.artist, "artist", MAX_ARTIST_CHARS)?,
        album: validate_text(&changes.album, "album", MAX_ALBUM_CHARS)?,
        genre: validate_text(&changes.genre, "genre", MAX_GENRE_CHARS)?,
        year: validate_number(&changes.year, "year", MIN_YEAR, MAX_YEAR)?,
        track_number: validate_number(
            &changes.track_number,
            "trackNumber",
            MIN_TRACK_NUMBER,
            MAX_TRACK_NUMBER,
        )?,
    })
}

fn validate_text(
    value: &Option<Option<String>>,
    field: &str,
    max_chars: usize,
) -> Result<Option<Option<String>>, TagWriteError> {
    match value {
        None => Ok(None),
        Some(None) => Ok(Some(None)),
        Some(Some(text)) => {
            if text.trim().is_empty()
                || text.chars().count() > max_chars
                || text.chars().any(char::is_control)
            {
                return Err(invalid_fields(field));
            }
            Ok(Some(Some(text.clone())))
        }
    }
}

fn validate_number(
    value: &Option<Option<String>>,
    field: &str,
    min: u32,
    max: u32,
) -> Result<Option<Option<u32>>, TagWriteError> {
    match value {
        None => Ok(None),
        Some(None) => Ok(Some(None)),
        Some(Some(text)) => {
            if text.is_empty() || !text.bytes().all(|byte| byte.is_ascii_digit()) {
                return Err(invalid_fields(field));
            }
            let Ok(number) = text.parse::<u32>() else {
                return Err(invalid_fields(field));
            };
            if number < min || number > max || *text != number.to_string() {
                return Err(invalid_fields(field));
            }
            Ok(Some(Some(number)))
        }
    }
}

fn load_cover(path: &Path) -> Result<Vec<u8>, TagWriteError> {
    let metadata = fs::metadata(path).map_err(|_| error(TagWriteErrorCode::CoverInvalid))?;
    if !metadata.is_file() {
        return Err(error(TagWriteErrorCode::CoverInvalid));
    }
    if metadata.len() > MAX_COVER_BYTES as u64 {
        return Err(error(TagWriteErrorCode::CoverTooLarge));
    }
    let bytes = fs::read(path).map_err(|_| error(TagWriteErrorCode::CoverInvalid))?;
    if bytes.len() > MAX_COVER_BYTES {
        return Err(error(TagWriteErrorCode::CoverTooLarge));
    }
    validate_jpeg(&bytes)?;
    Ok(bytes)
}

fn validate_jpeg(bytes: &[u8]) -> Result<(), TagWriteError> {
    let is_jpeg = bytes.len() >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
    if !is_jpeg {
        if bytes.starts_with(&[0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A])
            || bytes.starts_with(b"GIF87a")
            || bytes.starts_with(b"GIF89a")
            || bytes.starts_with(b"BM")
            || (bytes.len() >= 12 && &bytes[0..4] == b"RIFF" && &bytes[8..12] == b"WEBP")
            || bytes.starts_with(&[0x49, 0x49, 0x2A, 0x00])
            || bytes.starts_with(&[0x4D, 0x4D, 0x00, 0x2A])
        {
            return Err(error(TagWriteErrorCode::UnsupportedCover));
        }
        return Err(error(TagWriteErrorCode::CoverInvalid));
    }
    if !bytes.ends_with(&[0xFF, 0xD9]) {
        return Err(error(TagWriteErrorCode::CoverInvalid));
    }
    Ok(())
}

/// Writes changed tags (and the cover action) to a fresh temporary copy of
/// `source` and verifies the result by reading it back.
///
/// See the module-level documentation for the exact flow. On error, `temp` is
/// removed if this call created it; `source` is never modified.
pub fn tag_write_temp(
    source: &Path,
    temp: &Path,
    changes: &TagChanges,
    cover: CoverWrite,
) -> Result<WriteTempResult, TagWriteError> {
    let source_meta = fs::metadata(source).map_err(|failure| match failure.kind() {
        io::ErrorKind::PermissionDenied => map_io_error(&failure, TagWriteErrorCode::AccessDenied),
        _ => map_io_error(&failure, TagWriteErrorCode::TrackMissing),
    })?;
    if !source_meta.is_file() {
        return Err(error(TagWriteErrorCode::TrackMissing));
    }
    let validated = validate_changes(changes)?;
    let cover_bytes = match &cover {
        CoverWrite::Set(path) => Some(load_cover(path)?),
        CoverWrite::Keep | CoverWrite::Remove => None,
    };
    ensure_temp_usable(source, temp)?;
    let capabilities = tag_capabilities(source)?;
    if !capabilities.writable {
        let reason = capabilities
            .reason
            .as_deref()
            .unwrap_or(REASON_UNSUPPORTED_FORMAT);
        let code = match reason {
            REASON_ENCODING_SUSPECTED => TagWriteErrorCode::EncodingSuspected,
            REASON_ENCODING_UNVERIFIED => TagWriteErrorCode::EncodingUnverified,
            REASON_FORMAT_NOT_WRITABLE => TagWriteErrorCode::FormatNotWritable,
            _ => TagWriteErrorCode::UnsupportedFormat,
        };
        return Err(error(code));
    }
    if !matches!(cover, CoverWrite::Keep) && !capabilities.cover_writable {
        return Err(error(TagWriteErrorCode::UnsupportedCover));
    }
    let format = capabilities
        .format
        .clone()
        .ok_or_else(|| error(TagWriteErrorCode::UnsupportedFormat))?;
    copy_source(source, temp)?;
    let result = if format == "ape" {
        rewrite_ape(temp, &validated, &cover, cover_bytes.as_deref())
    } else {
        rewrite_generic(temp, &format, &validated, &cover, cover_bytes.as_deref())
    };
    if let Err(failure) = result {
        let _ = fs::remove_file(temp);
        return Err(failure);
    }
    if let Err(failure) = sync_temp(temp) {
        let _ = fs::remove_file(temp);
        return Err(failure);
    }
    let digest = match sha256_file(temp) {
        Ok(digest) => digest,
        Err(failure) => {
            let _ = fs::remove_file(temp);
            return Err(map_io_error(&failure, TagWriteErrorCode::FsError));
        }
    };
    let size_bytes = match fs::metadata(temp) {
        Ok(metadata) => metadata.len(),
        Err(failure) => {
            let _ = fs::remove_file(temp);
            return Err(map_io_error(&failure, TagWriteErrorCode::FsError));
        }
    };
    let written_sha256 = hex_encode(&digest);
    let cover_action = match cover {
        CoverWrite::Keep => "keep",
        CoverWrite::Remove => "remove",
        CoverWrite::Set(_) => "set",
    };
    Ok(WriteTempResult {
        written_sha256,
        size_bytes,
        format,
        changed_fields: validated.changed_fields(),
        cover_action: cover_action.to_string(),
    })
}

fn ensure_temp_usable(source: &Path, temp: &Path) -> Result<(), TagWriteError> {
    let Some(file_name) = temp.file_name() else {
        return Err(error(TagWriteErrorCode::InvalidPath));
    };
    let parent = temp
        .parent()
        .filter(|parent| !parent.as_os_str().is_empty())
        .unwrap_or_else(|| Path::new("."));
    let parent_canonical = fs::canonicalize(parent)
        .map_err(|failure| map_io_error(&failure, TagWriteErrorCode::CopyFailed))?;
    let candidate = parent_canonical.join(file_name);
    let source_canonical = fs::canonicalize(source)
        .map_err(|failure| map_io_error(&failure, TagWriteErrorCode::TrackMissing))?;
    if same_path(&source_canonical, &candidate) {
        return Err(error(TagWriteErrorCode::InvalidPath));
    }
    match fs::symlink_metadata(temp) {
        Ok(_) => return Err(error(TagWriteErrorCode::AlreadyExists)),
        Err(failure) if failure.kind() == io::ErrorKind::NotFound => {}
        Err(failure) => return Err(map_io_error(&failure, TagWriteErrorCode::FsError)),
    }
    Ok(())
}

fn same_path(left: &Path, right: &Path) -> bool {
    if left == right {
        return true;
    }
    #[cfg(windows)]
    {
        left.to_string_lossy()
            .eq_ignore_ascii_case(&right.to_string_lossy())
    }
    #[cfg(not(windows))]
    {
        false
    }
}

fn copy_source(source: &Path, temp: &Path) -> Result<(), TagWriteError> {
    let mut input = File::open(source).map_err(|failure| {
        let code = if is_access_denied(&failure) {
            TagWriteErrorCode::AccessDenied
        } else {
            TagWriteErrorCode::CopyFailed
        };
        TagWriteError::with_os(code, fixed_message(code), io_error_code(&failure))
    })?;
    let mut output = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(temp)
        .map_err(|failure| {
            let code = if failure.kind() == io::ErrorKind::AlreadyExists {
                TagWriteErrorCode::AlreadyExists
            } else if is_access_denied(&failure) {
                TagWriteErrorCode::AccessDenied
            } else {
                TagWriteErrorCode::CopyFailed
            };
            TagWriteError::with_os(code, fixed_message(code), io_error_code(&failure))
        })?;
    let result = (|| -> io::Result<()> {
        io::copy(&mut input, &mut output)?;
        output.flush()?;
        Ok(())
    })();
    drop(output);
    drop(input);
    if let Err(failure) = result {
        let _ = fs::remove_file(temp);
        let fallback = if is_access_denied(&failure) {
            TagWriteErrorCode::AccessDenied
        } else {
            TagWriteErrorCode::CopyFailed
        };
        return Err(TagWriteError::with_os(
            fallback,
            fixed_message(fallback),
            io_error_code(&failure),
        ));
    }
    Ok(())
}

fn sync_temp(temp: &Path) -> Result<(), TagWriteError> {
    let file = OpenOptions::new()
        .write(true)
        .open(temp)
        .map_err(|failure| {
            let code = if is_access_denied(&failure) {
                TagWriteErrorCode::AccessDenied
            } else {
                TagWriteErrorCode::FsyncFailed
            };
            TagWriteError::with_os(code, fixed_message(code), io_error_code(&failure))
        })?;
    file.sync_all().map_err(|failure| {
        TagWriteError::with_os(
            TagWriteErrorCode::FsyncFailed,
            fixed_message(TagWriteErrorCode::FsyncFailed),
            io_error_code(&failure),
        )
    })
}

fn base_write_options() -> WriteOptions {
    WriteOptions::new()
        .lossy_text_encoding(false)
        .implicit_truncation(false)
        .remove_others(false)
        .respect_read_only(true)
}

fn read_tagged_file(path: &Path) -> Result<TaggedFile, ()> {
    let probe = Probe::open(path).map_err(|_| ())?;
    let probe = probe
        .options(ParseOptions::new().read_cover_art(true))
        .guess_file_type()
        .map_err(|_| ())?;
    probe.read().map_err(|_| ())
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
struct FieldSnapshot {
    title: Option<String>,
    artist: Option<String>,
    album: Option<String>,
    genre: Option<String>,
    year: Option<u32>,
    track_number: Option<u32>,
}

fn snapshot_of<T: Accessor>(tag: &T) -> FieldSnapshot {
    FieldSnapshot {
        title: tag.title().map(|value| value.into_owned()),
        artist: tag.artist().map(|value| value.into_owned()),
        album: tag.album().map(|value| value.into_owned()),
        genre: tag.genre().map(|value| value.into_owned()),
        year: tag.date().map(|date| u32::from(date.year)),
        track_number: tag.track(),
    }
}

fn seed_fields<T: Accessor>(tag: &mut T, snapshot: &FieldSnapshot) {
    if let Some(title) = &snapshot.title {
        tag.set_title(title.clone());
    }
    if let Some(artist) = &snapshot.artist {
        tag.set_artist(artist.clone());
    }
    if let Some(album) = &snapshot.album {
        tag.set_album(album.clone());
    }
    if let Some(genre) = &snapshot.genre {
        tag.set_genre(genre.clone());
    }
    if let Some(year) = snapshot.year {
        set_year(tag, year);
    }
    if let Some(track) = snapshot.track_number {
        tag.set_track(track);
    }
}

fn set_year<T: Accessor>(tag: &mut T, year: u32) {
    tag.set_date(Timestamp {
        year: u16::try_from(year).unwrap_or(u16::MAX),
        month: None,
        day: None,
        hour: None,
        minute: None,
        second: None,
    });
}

fn apply_changes<T: Accessor>(tag: &mut T, changes: &ValidatedChanges) {
    match &changes.title {
        None => {}
        Some(None) => tag.remove_title(),
        Some(Some(value)) => tag.set_title(value.clone()),
    }
    match &changes.artist {
        None => {}
        Some(None) => tag.remove_artist(),
        Some(Some(value)) => tag.set_artist(value.clone()),
    }
    match &changes.album {
        None => {}
        Some(None) => tag.remove_album(),
        Some(Some(value)) => tag.set_album(value.clone()),
    }
    match &changes.genre {
        None => {}
        Some(None) => tag.remove_genre(),
        Some(Some(value)) => tag.set_genre(value.clone()),
    }
    match changes.year {
        None => {}
        Some(None) => tag.remove_date(),
        Some(Some(value)) => set_year(tag, value),
    }
    match changes.track_number {
        None => {}
        Some(None) => tag.remove_track(),
        Some(Some(value)) => tag.set_track(value),
    }
}

type PictureFingerprint = (u8, Option<String>, String);

fn fingerprint(picture: &Picture) -> PictureFingerprint {
    (
        picture.pic_type().as_u8(),
        picture.mime_type().map(|mime| mime.as_str().to_string()),
        hex_encode(&sha256(picture.data())),
    )
}

fn fingerprints(pictures: &[Picture]) -> Vec<PictureFingerprint> {
    let mut result: Vec<PictureFingerprint> = pictures.iter().map(fingerprint).collect();
    result.sort();
    result
}

fn seed_tag(target: &mut Tag, source: &Tag) {
    let snapshot = snapshot_of(source);
    seed_fields(target, &snapshot);
    for picture in source.pictures() {
        target.push_picture(picture.clone());
    }
}

fn seed_ape_tag(target: &mut ApeTag, source: &Tag) {
    let snapshot = snapshot_of(source);
    seed_fields(target, &snapshot);
    for picture in source.pictures() {
        if let Some(key) = picture.pic_type().as_ape_key() {
            if let Ok(item) =
                ApeItem::new(key.to_string(), ItemValue::Binary(picture.as_ape_bytes()))
            {
                target.insert(item);
            }
        }
    }
}

fn apply_cover(
    tag: &mut Tag,
    cover: &CoverWrite,
    cover_bytes: Option<&[u8]>,
) -> Result<(), TagWriteError> {
    match cover {
        CoverWrite::Keep => {}
        CoverWrite::Remove => {
            while !tag.pictures().is_empty() {
                let _ = tag.remove_picture(0);
            }
        }
        CoverWrite::Set(_) => {
            tag.remove_picture_type(PictureType::CoverFront);
            let bytes = cover_bytes.ok_or_else(|| error(TagWriteErrorCode::CoverInvalid))?;
            let picture = Picture::unchecked(bytes.to_vec())
                .pic_type(PictureType::CoverFront)
                .mime_type(MimeType::Jpeg)
                .build();
            tag.push_picture(picture);
        }
    }
    Ok(())
}

fn verify_fields(
    pre: &FieldSnapshot,
    post: &FieldSnapshot,
    changes: &ValidatedChanges,
) -> Result<(), TagWriteError> {
    verify_text("title", &pre.title, &post.title, &changes.title)?;
    verify_text("artist", &pre.artist, &post.artist, &changes.artist)?;
    verify_text("album", &pre.album, &post.album, &changes.album)?;
    verify_text("genre", &pre.genre, &post.genre, &changes.genre)?;
    verify_number("year", pre.year, post.year, changes.year)?;
    verify_number(
        "trackNumber",
        pre.track_number,
        post.track_number,
        changes.track_number,
    )?;
    Ok(())
}

fn verify_text(
    field: &str,
    pre: &Option<String>,
    post: &Option<String>,
    change: &Option<Option<String>>,
) -> Result<(), TagWriteError> {
    match change {
        None => {
            if pre != post {
                return Err(readback_mismatch(field));
            }
        }
        Some(None) => {
            if post.is_some() {
                return Err(readback_mismatch(field));
            }
        }
        Some(Some(expected)) => {
            if post.as_deref() != Some(expected.as_str()) {
                return Err(readback_mismatch(field));
            }
        }
    }
    Ok(())
}

fn verify_number(
    field: &str,
    pre: Option<u32>,
    post: Option<u32>,
    change: Option<Option<u32>>,
) -> Result<(), TagWriteError> {
    match change {
        None => {
            if pre != post {
                return Err(readback_mismatch(field));
            }
        }
        Some(None) => {
            if post.is_some() {
                return Err(readback_mismatch(field));
            }
        }
        Some(Some(expected)) => {
            if post != Some(expected) {
                return Err(readback_mismatch(field));
            }
        }
    }
    Ok(())
}

fn verify_pictures(
    pre: &[PictureFingerprint],
    post: &[PictureFingerprint],
    cover: &CoverWrite,
    cover_bytes: Option<&[u8]>,
) -> Result<(), TagWriteError> {
    match cover {
        CoverWrite::Keep => {
            if pre != post {
                return Err(readback_mismatch("cover"));
            }
        }
        CoverWrite::Remove => {
            if !post.is_empty() {
                return Err(readback_mismatch("cover"));
            }
        }
        CoverWrite::Set(_) => {
            let bytes = cover_bytes.ok_or_else(|| error(TagWriteErrorCode::CoverInvalid))?;
            let mut expected: Vec<PictureFingerprint> = pre
                .iter()
                .filter(|fingerprint| fingerprint.0 != PictureType::CoverFront.as_u8())
                .cloned()
                .collect();
            expected.push((
                PictureType::CoverFront.as_u8(),
                Some("image/jpeg".to_string()),
                hex_encode(&sha256(bytes)),
            ));
            expected.sort();
            let mut actual = post.to_vec();
            actual.sort();
            if actual != expected {
                return Err(readback_mismatch("cover"));
            }
        }
    }
    Ok(())
}

fn rewrite_generic(
    temp: &Path,
    format: &str,
    changes: &ValidatedChanges,
    cover: &CoverWrite,
    cover_bytes: Option<&[u8]>,
) -> Result<(), TagWriteError> {
    let mut tagged =
        read_tagged_file(temp).map_err(|_| error(TagWriteErrorCode::TagWriteFailed))?;
    if format_name(tagged.file_type()) != format {
        return Err(error(TagWriteErrorCode::TagWriteFailed));
    }
    let primary_type = tagged.primary_tag_type();
    let primary_nonempty = tagged.primary_tag().is_some_and(|tag| !tag.is_empty());
    let fallback: Option<Tag> = if primary_nonempty {
        None
    } else {
        tagged.tags().iter().find(|tag| !tag.is_empty()).cloned()
    };
    let pre_fields = if primary_nonempty {
        tagged.primary_tag().map(snapshot_of).unwrap_or_default()
    } else {
        fallback.as_ref().map(snapshot_of).unwrap_or_default()
    };
    let pre_pictures = if primary_nonempty {
        tagged
            .primary_tag()
            .map(|tag| fingerprints(tag.pictures()))
            .unwrap_or_default()
    } else {
        fallback
            .as_ref()
            .map(|tag| fingerprints(tag.pictures()))
            .unwrap_or_default()
    };
    let needs_tag = !changes.is_empty() || !matches!(cover, CoverWrite::Keep);
    if needs_tag {
        if tagged.primary_tag().is_none() {
            let mut new_tag = Tag::new(primary_type);
            if let Some(source) = &fallback {
                seed_tag(&mut new_tag, source);
            }
            tagged.insert_tag(new_tag);
        } else if let Some(source) = &fallback {
            if let Some(tag) = tagged.primary_tag_mut() {
                seed_tag(tag, source);
            }
        }
        let tag = tagged
            .primary_tag_mut()
            .ok_or_else(|| error(TagWriteErrorCode::TagWriteFailed))?;
        apply_changes(tag, changes);
        apply_cover(tag, cover, cover_bytes)?;
        let mut options = base_write_options();
        if (format == "mp3" || format == "wav")
            && matches!(existing_id3v2_major(temp, format), Some(2 | 3))
        {
            options.use_id3v23(true);
        }
        tag.save_to_path(temp, options)
            .map_err(|_| error(TagWriteErrorCode::TagWriteFailed))?;
    }
    let readback = read_tagged_file(temp).map_err(|_| readback_mismatch("tags"))?;
    if format_name(readback.file_type()) != format {
        return Err(readback_mismatch("format"));
    }
    let post_fields = readback.primary_tag().map(snapshot_of).unwrap_or_default();
    let post_pictures = readback
        .primary_tag()
        .map(|tag| fingerprints(tag.pictures()))
        .unwrap_or_default();
    verify_fields(&pre_fields, &post_fields, changes)?;
    verify_pictures(&pre_pictures, &post_pictures, cover, cover_bytes)?;
    Ok(())
}

fn rewrite_ape(
    temp: &Path,
    changes: &ValidatedChanges,
    cover: &CoverWrite,
    cover_bytes: Option<&[u8]>,
) -> Result<(), TagWriteError> {
    let mut file = File::open(temp).map_err(|_| error(TagWriteErrorCode::TagWriteFailed))?;
    let mut ape_file = ApeFile::read_from(&mut file, ParseOptions::new().read_cover_art(true))
        .map_err(|_| error(TagWriteErrorCode::TagWriteFailed))?;
    let primary_nonempty = ape_file.ape().is_some_and(|tag| !tag.is_empty());
    let fallback: Option<Tag> = if primary_nonempty {
        None
    } else {
        let from_v2 = ape_file
            .id3v2()
            .map(|tag| Tag::from(tag.clone()))
            .filter(|tag| !tag.is_empty());
        from_v2.or_else(|| {
            ape_file
                .id3v1()
                .map(|tag| Tag::from(tag.clone()))
                .filter(|tag| !tag.is_empty())
        })
    };
    let pre_fields = if primary_nonempty {
        ape_file.ape().map(snapshot_of).unwrap_or_default()
    } else {
        fallback.as_ref().map(snapshot_of).unwrap_or_default()
    };
    let pre_pictures = if primary_nonempty {
        ape_file
            .ape()
            .map(ape_picture_fingerprints)
            .unwrap_or_default()
    } else {
        fallback
            .as_ref()
            .map(|tag| fingerprints(tag.pictures()))
            .unwrap_or_default()
    };
    let needs_tag = !changes.is_empty() || !matches!(cover, CoverWrite::Keep);
    if needs_tag {
        if ape_file.ape().is_none() {
            ape_file.set_ape(ApeTag::new());
        }
        let tag = ape_file
            .ape_mut()
            .ok_or_else(|| error(TagWriteErrorCode::TagWriteFailed))?;
        if let Some(source) = &fallback {
            seed_ape_tag(tag, source);
        }
        apply_changes(tag, changes);
        apply_ape_cover(tag, cover, cover_bytes)?;
        tag.save_to_path(temp, base_write_options())
            .map_err(|_| error(TagWriteErrorCode::TagWriteFailed))?;
    }
    drop(ape_file);
    drop(file);
    let mut read_file = File::open(temp).map_err(|_| readback_mismatch("tags"))?;
    let readback = ApeFile::read_from(&mut read_file, ParseOptions::new().read_cover_art(true))
        .map_err(|_| readback_mismatch("tags"))?;
    let post_fields = readback.ape().map(snapshot_of).unwrap_or_default();
    let post_pictures = readback
        .ape()
        .map(ape_picture_fingerprints)
        .unwrap_or_default();
    verify_fields(&pre_fields, &post_fields, changes)?;
    verify_pictures(&pre_pictures, &post_pictures, cover, cover_bytes)?;
    Ok(())
}

fn apply_ape_cover(
    tag: &mut ApeTag,
    cover: &CoverWrite,
    cover_bytes: Option<&[u8]>,
) -> Result<(), TagWriteError> {
    match cover {
        CoverWrite::Keep => {}
        CoverWrite::Remove => {
            for key in APE_PICTURE_TYPES {
                tag.remove(key);
            }
        }
        CoverWrite::Set(_) => {
            tag.remove("Cover Art (Front)");
            let bytes = cover_bytes.ok_or_else(|| error(TagWriteErrorCode::CoverInvalid))?;
            let picture = Picture::unchecked(bytes.to_vec())
                .pic_type(PictureType::CoverFront)
                .mime_type(MimeType::Jpeg)
                .build();
            let item = ApeItem::new(
                "Cover Art (Front)".to_string(),
                ItemValue::Binary(picture.as_ape_bytes()),
            )
            .map_err(|_| error(TagWriteErrorCode::CoverInvalid))?;
            tag.insert(item);
        }
    }
    Ok(())
}

fn ape_picture_fingerprints(tag: &ApeTag) -> Vec<PictureFingerprint> {
    let mut result = Vec::new();
    for item in tag {
        let key = item.key();
        if !APE_PICTURE_TYPES
            .iter()
            .any(|candidate| candidate.eq_ignore_ascii_case(key))
        {
            continue;
        }
        let picture_type = PictureType::from_ape_key(key).as_u8();
        match item.value() {
            ItemValue::Binary(bytes) => match Picture::from_ape_bytes(key, bytes) {
                Ok(picture) => result.push((
                    picture_type,
                    picture.mime_type().map(|mime| mime.as_str().to_string()),
                    hex_encode(&sha256(picture.data())),
                )),
                Err(_) => result.push((picture_type, None, hex_encode(&sha256(bytes)))),
            },
            _ => result.push((picture_type, None, String::new())),
        }
    }
    result.sort();
    result
}

fn existing_id3v2_major(path: &Path, format: &str) -> Option<u8> {
    let mut file = File::open(path).ok()?;
    match format {
        "mp3" => {
            let mut header = [0u8; 10];
            file.read_exact(&mut header).ok()?;
            if &header[0..3] == b"ID3" {
                Some(header[3])
            } else {
                None
            }
        }
        "wav" => {
            let mut riff = [0u8; 12];
            file.read_exact(&mut riff).ok()?;
            if &riff[0..4] != b"RIFF" || &riff[8..12] != b"WAVE" {
                return None;
            }
            let length = file.metadata().ok()?.len();
            let mut position: u64 = 12;
            while position + 8 <= length {
                file.seek(SeekFrom::Start(position)).ok()?;
                let mut chunk = [0u8; 8];
                file.read_exact(&mut chunk).ok()?;
                let size = u32::from_le_bytes([chunk[4], chunk[5], chunk[6], chunk[7]]) as u64;
                if chunk[0..4].eq_ignore_ascii_case(b"id3 ") {
                    let mut header = [0u8; 10];
                    file.read_exact(&mut header).ok()?;
                    return if &header[0..3] == b"ID3" {
                        Some(header[3])
                    } else {
                        None
                    };
                }
                position += 8 + size + (size & 1);
            }
            None
        }
        _ => None,
    }
}

/// Reads the currently selectable cover bytes from `path` (front cover
/// preferred, otherwise the first non-empty picture). Format-aware: APE
/// covers are binary items and are read through the APE tag reader; all other
/// formats use the primary/first tag's pictures.
pub fn read_written_cover(path: &Path) -> Result<Option<Vec<u8>>, TagWriteError> {
    let probe = Probe::open(path)
        .map_err(|_| error(TagWriteErrorCode::TagWriteFailed))?
        .options(ParseOptions::new().read_cover_art(true))
        .guess_file_type()
        .map_err(|_| error(TagWriteErrorCode::TagWriteFailed))?;
    let Some(file_type) = probe.file_type() else {
        return Err(error(TagWriteErrorCode::TagWriteFailed));
    };
    let tagged = probe
        .read()
        .map_err(|_| error(TagWriteErrorCode::TagWriteFailed))?;
    if file_type == FileType::Ape {
        let mut file = File::open(path).map_err(|_| error(TagWriteErrorCode::TagWriteFailed))?;
        let ape_file = ApeFile::read_from(&mut file, ParseOptions::new().read_cover_art(true))
            .map_err(|_| error(TagWriteErrorCode::TagWriteFailed))?;
        return Ok(ape_cover_bytes(ape_file.ape()));
    }
    let tag = tagged
        .primary_tag()
        .filter(|tag| {
            tag.pictures()
                .iter()
                .any(|picture| !picture.data().is_empty())
        })
        .or_else(|| {
            tagged.tags().iter().find(|tag| {
                tag.pictures()
                    .iter()
                    .any(|picture| !picture.data().is_empty())
            })
        });
    Ok(tag.and_then(select_cover_bytes))
}

fn select_cover_bytes(tag: &Tag) -> Option<Vec<u8>> {
    let pictures = || {
        tag.pictures()
            .iter()
            .filter(|picture| !picture.data().is_empty())
    };
    pictures()
        .find(|picture| picture.pic_type() == PictureType::CoverFront)
        .or_else(|| pictures().next())
        .map(|picture| picture.data().to_vec())
}

fn ape_cover_bytes(tag: Option<&ApeTag>) -> Option<Vec<u8>> {
    let tag = tag?;
    let mut fallback: Option<Vec<u8>> = None;
    for item in tag {
        let key = item.key();
        if !APE_PICTURE_TYPES
            .iter()
            .any(|candidate| candidate.eq_ignore_ascii_case(key))
        {
            continue;
        }
        let ItemValue::Binary(bytes) = item.value() else {
            continue;
        };
        let Ok(picture) = Picture::from_ape_bytes(key, bytes) else {
            continue;
        };
        if picture.data().is_empty() {
            continue;
        }
        if key.eq_ignore_ascii_case("Cover Art (Front)") {
            return Some(picture.data().to_vec());
        }
        if fallback.is_none() {
            fallback = Some(picture.data().to_vec());
        }
    }
    fallback
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_jpeg() -> Vec<u8> {
        let mut bytes = vec![0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10];
        bytes.extend_from_slice(b"JFIF\0");
        bytes.extend_from_slice(&[0x00; 16]);
        bytes.extend_from_slice(&[0xFF, 0xD9]);
        bytes
    }

    #[test]
    fn validation_accepts_whitelist_and_rejects_bad_values() {
        let valid = TagChanges {
            title: Some(Some("中文标题".to_string())),
            artist: Some(Some("艺术家".to_string())),
            album: Some(None),
            genre: Some(Some("流派".to_string())),
            year: Some(Some("2024".to_string())),
            track_number: Some(Some("7".to_string())),
        };
        let parsed = validate_changes(&valid).expect("valid changes");
        assert_eq!(
            parsed.changed_fields(),
            vec!["title", "artist", "album", "genre", "year", "trackNumber"]
        );

        let too_long = "x".repeat(MAX_TITLE_CHARS + 1);
        for changes in [
            TagChanges {
                title: Some(Some(String::new())),
                ..Default::default()
            },
            TagChanges {
                title: Some(Some("   ".to_string())),
                ..Default::default()
            },
            TagChanges {
                title: Some(Some("bad\nline".to_string())),
                ..Default::default()
            },
            TagChanges {
                title: Some(Some(too_long)),
                ..Default::default()
            },
            TagChanges {
                artist: Some(Some("x".repeat(MAX_ARTIST_CHARS + 1))),
                ..Default::default()
            },
            TagChanges {
                album: Some(Some("x".repeat(MAX_ALBUM_CHARS + 1))),
                ..Default::default()
            },
            TagChanges {
                genre: Some(Some("x".repeat(MAX_GENRE_CHARS + 1))),
                ..Default::default()
            },
            TagChanges {
                year: Some(Some("999".to_string())),
                ..Default::default()
            },
            TagChanges {
                year: Some(Some("10000".to_string())),
                ..Default::default()
            },
            TagChanges {
                year: Some(Some("2024-01".to_string())),
                ..Default::default()
            },
            TagChanges {
                year: Some(Some("02024".to_string())),
                ..Default::default()
            },
            TagChanges {
                track_number: Some(Some("0".to_string())),
                ..Default::default()
            },
            TagChanges {
                track_number: Some(Some("-1".to_string())),
                ..Default::default()
            },
            TagChanges {
                track_number: Some(Some("3/12".to_string())),
                ..Default::default()
            },
            TagChanges {
                track_number: Some(Some("10000".to_string())),
                ..Default::default()
            },
        ] {
            let failure = validate_changes(&changes).expect_err("must reject");
            assert_eq!(failure.code, TagWriteErrorCode::InvalidFields);
            assert!(!failure.message.contains("bad\nline"));
        }
        assert!(
            validate_changes(&TagChanges {
                title: Some(Some("a".repeat(MAX_TITLE_CHARS))),
                ..Default::default()
            })
            .is_ok()
        );
        assert!(
            validate_changes(&TagChanges {
                genre: Some(Some("g".repeat(MAX_GENRE_CHARS))),
                ..Default::default()
            })
            .is_ok()
        );
        assert!(
            validate_changes(&TagChanges {
                title: Some(Some("😀 中文".to_string())),
                ..Default::default()
            })
            .is_ok()
        );
    }

    #[test]
    fn jpeg_structure_validation() {
        assert!(validate_jpeg(&sample_jpeg()).is_ok());
        assert_eq!(
            validate_jpeg(b"not an image").unwrap_err().code,
            TagWriteErrorCode::CoverInvalid
        );
        let mut truncated = sample_jpeg();
        truncated.truncate(truncated.len() - 2);
        assert_eq!(
            validate_jpeg(&truncated).unwrap_err().code,
            TagWriteErrorCode::CoverInvalid
        );
        assert_eq!(
            validate_jpeg(b"\x89PNG\r\n\x1a\n").unwrap_err().code,
            TagWriteErrorCode::UnsupportedCover
        );
        assert_eq!(
            validate_jpeg(b"GIF89a").unwrap_err().code,
            TagWriteErrorCode::UnsupportedCover
        );
    }

    #[test]
    fn error_strings_are_safe_and_coded() {
        let failure = invalid_fields("title");
        assert_eq!(failure.code_str(), "INVALID_FIELDS");
        assert_eq!(failure.to_string(), "INVALID_FIELDS: invalid field: title");
        assert!(failure.message.contains("title"));
        let readback = readback_mismatch("cover");
        assert_eq!(readback.code_str(), "READBACK_MISMATCH");
        // Every code has a non-empty stable string and safe fixed message.
        let codes = [
            TagWriteErrorCode::TrackMissing,
            TagWriteErrorCode::UnsupportedFormat,
            TagWriteErrorCode::FormatNotWritable,
            TagWriteErrorCode::EncodingSuspected,
            TagWriteErrorCode::EncodingUnverified,
            TagWriteErrorCode::InvalidFields,
            TagWriteErrorCode::CoverInvalid,
            TagWriteErrorCode::CoverTooLarge,
            TagWriteErrorCode::UnsupportedCover,
            TagWriteErrorCode::AlreadyExists,
            TagWriteErrorCode::InvalidPath,
            TagWriteErrorCode::CopyFailed,
            TagWriteErrorCode::TagWriteFailed,
            TagWriteErrorCode::ReadbackMismatch,
            TagWriteErrorCode::FsyncFailed,
            TagWriteErrorCode::AccessDenied,
            TagWriteErrorCode::FsError,
        ];
        for code in codes {
            assert!(!code.as_str().is_empty());
            let failure = error(code);
            assert_eq!(failure.code, code);
            assert!(!failure.message.contains('/') && !failure.message.contains('\\'));
        }
    }

    #[test]
    fn readback_verification_rejects_every_mismatch_kind() {
        let pre = FieldSnapshot {
            title: Some("old".to_string()),
            artist: Some("artist".to_string()),
            album: None,
            genre: Some("genre".to_string()),
            year: Some(2020),
            track_number: Some(3),
        };
        let ok = FieldSnapshot {
            title: Some("new".to_string()),
            album: Some("album".to_string()),
            ..pre.clone()
        };
        let changes = ValidatedChanges {
            title: Some(Some("new".to_string())),
            album: Some(Some("album".to_string())),
            artist: None,
            genre: None,
            year: None,
            track_number: None,
        };
        assert!(verify_fields(&pre, &ok, &changes).is_ok());

        // Requested set differs.
        let wrong_value = FieldSnapshot {
            title: Some("other".to_string()),
            ..ok.clone()
        };
        assert_eq!(
            verify_fields(&pre, &wrong_value, &changes)
                .unwrap_err()
                .code,
            TagWriteErrorCode::ReadbackMismatch
        );
        // Requested clear still present.
        let still_present = FieldSnapshot {
            album: Some("album".to_string()),
            ..ok.clone()
        };
        let clear = ValidatedChanges {
            album: Some(None),
            ..changes.clone()
        };
        assert_eq!(
            verify_fields(&pre, &still_present, &clear)
                .unwrap_err()
                .code,
            TagWriteErrorCode::ReadbackMismatch
        );
        // Unrequested field changed.
        let changed_other = FieldSnapshot {
            artist: Some("changed".to_string()),
            ..ok.clone()
        };
        assert_eq!(
            verify_fields(&pre, &changed_other, &changes)
                .unwrap_err()
                .code,
            TagWriteErrorCode::ReadbackMismatch
        );
        // Unrequested numeric field changed.
        let changed_year = FieldSnapshot {
            year: Some(2021),
            ..ok
        };
        assert_eq!(
            verify_fields(&pre, &changed_year, &changes)
                .unwrap_err()
                .code,
            TagWriteErrorCode::ReadbackMismatch
        );

        let front = (
            PictureType::CoverFront.as_u8(),
            Some("image/jpeg".to_string()),
            bytes_hash_of(b"a"),
        );
        let back = (
            PictureType::CoverBack.as_u8(),
            Some("image/png".to_string()),
            bytes_hash_of(b"b"),
        );
        let pre_pictures = vec![front.clone(), back.clone()];
        // Keep: any change is a mismatch.
        assert!(verify_pictures(&pre_pictures, &pre_pictures, &CoverWrite::Keep, None).is_ok());
        assert_eq!(
            verify_pictures(
                &pre_pictures,
                std::slice::from_ref(&front),
                &CoverWrite::Keep,
                None
            )
            .unwrap_err()
            .code,
            TagWriteErrorCode::ReadbackMismatch
        );
        // Remove: remaining pictures are a mismatch.
        assert!(verify_pictures(&pre_pictures, &[], &CoverWrite::Remove, None).is_ok());
        assert_eq!(
            verify_pictures(
                &pre_pictures,
                std::slice::from_ref(&front),
                &CoverWrite::Remove,
                None
            )
            .unwrap_err()
            .code,
            TagWriteErrorCode::ReadbackMismatch
        );
        // Set: front is replaced, other picture types stay.
        let new_cover = b"jpeg";
        let new_front = (
            PictureType::CoverFront.as_u8(),
            Some("image/jpeg".to_string()),
            bytes_hash_of(new_cover),
        );
        let mut expected = vec![back.clone(), new_front.clone()];
        expected.sort();
        assert!(
            verify_pictures(
                &pre_pictures,
                &expected,
                &CoverWrite::Set(PathBuf::from("cover.jpg")),
                Some(new_cover)
            )
            .is_ok()
        );
        let mut wrong = vec![
            back,
            (
                PictureType::CoverFront.as_u8(),
                Some("image/jpeg".to_string()),
                bytes_hash_of(b"other"),
            ),
        ];
        wrong.sort();
        assert_eq!(
            verify_pictures(
                &pre_pictures,
                &wrong,
                &CoverWrite::Set(PathBuf::from("cover.jpg")),
                Some(new_cover)
            )
            .unwrap_err()
            .code,
            TagWriteErrorCode::ReadbackMismatch
        );
    }

    fn bytes_hash_of(bytes: &[u8]) -> String {
        hex_encode(&sha256(bytes))
    }

    #[test]
    fn picture_fingerprints_are_order_independent_and_detect_change() {
        let jpeg = sample_jpeg();
        let picture_a = Picture::unchecked(jpeg.clone())
            .pic_type(PictureType::CoverFront)
            .mime_type(MimeType::Jpeg)
            .build();
        let picture_b = Picture::unchecked(vec![0x89, b'P', b'N', b'G', 1, 2, 3, 4])
            .pic_type(PictureType::CoverBack)
            .mime_type(MimeType::Png)
            .build();
        let first = fingerprints(&[picture_a.clone(), picture_b.clone()]);
        let second = fingerprints(&[picture_b, picture_a]);
        assert_eq!(first, second);
        let mut changed = jpeg;
        changed[10] ^= 0xFF;
        let picture_c = Picture::unchecked(changed)
            .pic_type(PictureType::CoverFront)
            .mime_type(MimeType::Jpeg)
            .build();
        assert_ne!(first, fingerprints(&[picture_c]));
    }
}
