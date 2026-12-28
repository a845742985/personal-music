//! FRB-exposed tag write-back API (WB / S4-03).
//!
//! Thin bridge over `pm_audio::tag_write`: the native module owns all
//! filesystem, encoding-gate, lofty and readback decisions. This layer only
//! maps wire DTOs (including the explicit three-state `TagChangesInput` and
//! `CoverInput`) and wraps every failure in a structured result, so no
//! business error is thrown across FRB. FRB runs these blocking functions off
//! the UI thread.
//!
//! Error messages come from `rust_core` and never contain directories, full
//! paths, tag text or cover bytes. Bridge-level validation failures use
//! `INVALID_FIELDS` (changed-field shape) or `COVER_INVALID` (cover action or
//! missing cover path) with fixed safe messages.

use std::path::{Path, PathBuf};

use pm_audio::tag_write as tag_core;

use crate::api::fs_ops::FsReplaceOutcome;

/// The six writable wire field names, in the canonical order used by
/// `pm_audio::tag_write` (`changed_fields` / `fields`).
const WRITABLE_FIELD_NAMES: [&str; 6] =
    ["title", "artist", "album", "genre", "year", "trackNumber"];

/// Structured tag write-back error, mirroring
/// `pm_audio::tag_write::TagWriteError`.
///
/// `code` is one of `TRACK_MISSING`, `UNSUPPORTED_FORMAT`,
/// `FORMAT_NOT_WRITABLE`, `ENCODING_SUSPECTED`, `ENCODING_UNVERIFIED`,
/// `INVALID_FIELDS`, `COVER_INVALID`, `COVER_TOO_LARGE`, `UNSUPPORTED_COVER`,
/// `ALREADY_EXISTS`, `INVALID_PATH`, `COPY_FAILED`, `TAG_WRITE_FAILED`,
/// `READBACK_MISMATCH`, `FSYNC_FAILED`, `ACCESS_DENIED`, `FS_ERROR`.
/// `message` is safe to show/log (no paths, tag values or cover bytes).
#[derive(Clone, Debug)]
pub struct TagWriteErrorInfo {
    pub code: String,
    pub message: String,
    /// Raw Win32/OS code when the failure came from an OS call.
    pub os_code: Option<u32>,
}

impl TagWriteErrorInfo {
    fn from_tag_error(error: tag_core::TagWriteError) -> Self {
        Self {
            code: error.code_str().to_string(),
            message: error.message,
            os_code: error.os_code,
        }
    }

    fn invalid_fields(message: impl Into<String>) -> Self {
        Self {
            code: tag_core::TagWriteErrorCode::InvalidFields
                .as_str()
                .to_string(),
            message: message.into(),
            os_code: None,
        }
    }

    fn cover_invalid(message: impl Into<String>) -> Self {
        Self {
            code: tag_core::TagWriteErrorCode::CoverInvalid
                .as_str()
                .to_string(),
            message: message.into(),
            os_code: None,
        }
    }
}

/// Capability snapshot for one track (mirrors
/// `pm_audio::tag_write::TagCapabilities` with the encoding report flattened).
#[derive(Clone, Debug)]
pub struct TagCapabilitiesDto {
    pub readable: bool,
    pub writable: bool,
    pub playable: bool,
    /// Sniffed container (`mp3`/`flac`/`wav`/`ape`/`opus`, ...).
    pub format: Option<String>,
    /// Stable reason code when `writable == false`.
    pub reason: Option<String>,
    /// `clean` | `suspected_gbk` | `invalid_utf8` | `unknown` | `unverified`.
    pub encoding_status: String,
    /// Count of text frames/items that triggered the encoding status.
    pub encoding_suspicious_frames: u32,
    pub cover_writable: bool,
    /// Stable reason code when `cover_writable == false`.
    pub cover_reason: Option<String>,
    /// Writable wire field names when `writable == true`; empty otherwise.
    pub fields: Vec<String>,
}

/// `tag_capabilities` result.
#[derive(Clone, Debug)]
pub struct TagCapabilitiesResult {
    pub value: Option<TagCapabilitiesDto>,
    pub error: Option<TagWriteErrorInfo>,
}

impl From<tag_core::TagCapabilities> for TagCapabilitiesDto {
    fn from(capabilities: tag_core::TagCapabilities) -> Self {
        Self {
            readable: capabilities.readable,
            writable: capabilities.writable,
            playable: capabilities.playable,
            format: capabilities.format,
            reason: capabilities.reason,
            encoding_status: capabilities.encoding.status.as_str().to_string(),
            encoding_suspicious_frames: capabilities.encoding.suspicious_frames,
            cover_writable: capabilities.cover_writable,
            cover_reason: capabilities.cover_reason,
            fields: capabilities.fields,
        }
    }
}

/// Explicit three-state tag changes.
///
/// `changed_fields` lists the wire names the caller wants to touch
/// (`title`, `artist`, `album`, `genre`, `year`, `trackNumber`). For each
/// listed field: `Some(value)` sets it, `None` clears it. A field not listed
/// is left untouched and must have a `None` value; a listed field with no
/// value means clear, not "unchanged".
///
/// Unknown or duplicate names, or a non-`None` value for an unlisted field,
/// fail with `INVALID_FIELDS` before any file is touched. Value rules
/// (lengths, allowed characters, year/trackNumber ranges) are enforced by
/// `pm_audio::tag_write` with the same code.
#[derive(Clone, Debug)]
pub struct TagChangesInput {
    pub changed_fields: Vec<String>,
    pub title: Option<String>,
    pub artist: Option<String>,
    pub album: Option<String>,
    pub genre: Option<String>,
    pub year: Option<String>,
    pub track_number: Option<String>,
}

/// Cover action for `tag_write_temp`.
///
/// `action` is `keep`, `remove` or `set`. For `set`, `path` must be non-empty
/// (a normalized JPEG <= 5 MiB, validated natively); for `keep`/`remove` the
/// path is ignored. Other actions fail with `COVER_INVALID`.
#[derive(Clone, Debug)]
pub struct CoverInput {
    pub action: String,
    pub path: Option<String>,
}

/// Result of a successful `tag_write_temp` (mirrors
/// `pm_audio::tag_write::WriteTempResult`).
#[derive(Clone, Debug)]
pub struct WriteTempDto {
    /// Lowercase 64-hex SHA-256 of the finished temporary file.
    pub written_sha256: String,
    /// Size of the finished temporary file in bytes (Dart: `BigInt`).
    pub size_bytes: u64,
    /// Sniffed container name, matching `TagCapabilitiesDto.format`.
    pub format: String,
    /// Requested wire field names in canonical order (including cleared ones).
    pub changed_fields: Vec<String>,
    /// Cover action applied: `keep`, `remove` or `set`.
    pub cover_action: String,
}

impl From<tag_core::WriteTempResult> for WriteTempDto {
    fn from(result: tag_core::WriteTempResult) -> Self {
        Self {
            written_sha256: result.written_sha256,
            size_bytes: result.size_bytes,
            format: result.format,
            changed_fields: result.changed_fields,
            cover_action: result.cover_action,
        }
    }
}

/// `tag_write_temp` result.
#[derive(Clone, Debug)]
pub struct TagWriteTempResult {
    pub value: Option<WriteTempDto>,
    pub error: Option<TagWriteErrorInfo>,
}

/// `tag_replace` result. `outcome` mirrors `FsReplaceOutcome` (`succeeded`,
/// `win32Code`, `hresult`); a failed `ReplaceFileW` is still returned in
/// `outcome`, and `error` is reserved for rejected inputs / native errors.
#[derive(Clone, Debug)]
pub struct TagReplaceResult {
    pub outcome: Option<FsReplaceOutcome>,
    pub error: Option<TagWriteErrorInfo>,
}

/// `tag_rollback` result (`ok == true` when `MoveFileExW` succeeded).
#[derive(Clone, Debug)]
pub struct TagBoolResult {
    pub ok: bool,
    pub error: Option<TagWriteErrorInfo>,
}

/// `read_written_cover` result. `bytes == None` with `error == None` means the
/// file has no embedded cover.
#[derive(Clone, Debug)]
pub struct TagCoverBytesResult {
    pub bytes: Option<Vec<u8>>,
    pub error: Option<TagWriteErrorInfo>,
}

fn convert_changes(input: &TagChangesInput) -> Result<tag_core::TagChanges, TagWriteErrorInfo> {
    let mut listed = [false; 6];
    for field in &input.changed_fields {
        let Some(index) = WRITABLE_FIELD_NAMES
            .iter()
            .position(|name| *name == field.as_str())
        else {
            return Err(TagWriteErrorInfo::invalid_fields(
                "unknown field in changedFields",
            ));
        };
        if listed[index] {
            return Err(TagWriteErrorInfo::invalid_fields(format!(
                "duplicate field in changedFields: {field}"
            )));
        }
        listed[index] = true;
    }
    let values = [
        &input.title,
        &input.artist,
        &input.album,
        &input.genre,
        &input.year,
        &input.track_number,
    ];
    for (index, value) in values.iter().enumerate() {
        if value.is_some() && !listed[index] {
            return Err(TagWriteErrorInfo::invalid_fields(format!(
                "field is not listed in changedFields but has a value: {}",
                WRITABLE_FIELD_NAMES[index]
            )));
        }
    }
    let pick = |index: usize, value: &Option<String>| {
        if listed[index] {
            Some(value.clone())
        } else {
            None
        }
    };
    Ok(tag_core::TagChanges {
        title: pick(0, &input.title),
        artist: pick(1, &input.artist),
        album: pick(2, &input.album),
        genre: pick(3, &input.genre),
        year: pick(4, &input.year),
        track_number: pick(5, &input.track_number),
    })
}

fn convert_cover(input: &CoverInput) -> Result<tag_core::CoverWrite, TagWriteErrorInfo> {
    match input.action.as_str() {
        "keep" => Ok(tag_core::CoverWrite::Keep),
        "remove" => Ok(tag_core::CoverWrite::Remove),
        "set" => match input.path.as_deref() {
            Some(path) if !path.is_empty() => Ok(tag_core::CoverWrite::Set(PathBuf::from(path))),
            _ => Err(TagWriteErrorInfo::cover_invalid(
                "cover action 'set' requires a non-empty path",
            )),
        },
        _ => Err(TagWriteErrorInfo::cover_invalid(
            "cover action must be one of: keep, remove, set",
        )),
    }
}

/// Capability snapshot for `path` (readability/writability/playability,
/// format, encoding gate report, cover writability and writable fields).
/// Missing or non-regular paths return `TRACK_MISSING` in `error`.
pub fn tag_capabilities(path: String) -> TagCapabilitiesResult {
    match tag_core::tag_capabilities(Path::new(&path)) {
        Ok(capabilities) => TagCapabilitiesResult {
            value: Some(capabilities.into()),
            error: None,
        },
        Err(error) => TagCapabilitiesResult {
            value: None,
            error: Some(TagWriteErrorInfo::from_tag_error(error)),
        },
    }
}

/// Writes the requested tag/cover changes to a fresh temporary copy
/// (`source` is never modified) and verifies them by reading the copy back.
/// `temp` must not already exist. On failure any temp created by this call is
/// removed by the native layer.
pub fn tag_write_temp(
    source: String,
    temp: String,
    changes: TagChangesInput,
    cover: CoverInput,
) -> TagWriteTempResult {
    let native_changes = match convert_changes(&changes) {
        Ok(value) => value,
        Err(error) => {
            return TagWriteTempResult {
                value: None,
                error: Some(error),
            };
        }
    };
    let native_cover = match convert_cover(&cover) {
        Ok(value) => value,
        Err(error) => {
            return TagWriteTempResult {
                value: None,
                error: Some(error),
            };
        }
    };
    match tag_core::tag_write_temp(
        Path::new(&source),
        Path::new(&temp),
        &native_changes,
        native_cover,
    ) {
        Ok(result) => TagWriteTempResult {
            value: Some(result.into()),
            error: None,
        },
        Err(error) => TagWriteTempResult {
            value: None,
            error: Some(TagWriteErrorInfo::from_tag_error(error)),
        },
    }
}

/// `ReplaceFileW(target, temp, backup)`: replaces the original with the
/// temporary file and keeps the original as `backup`. The return is diagnostic
/// only: callers must re-read target/backup hashes and identity and decide
/// roll-forward/rollback from their journal.
pub fn tag_replace(target: String, temp: String, backup: String) -> TagReplaceResult {
    match tag_core::tag_replace(Path::new(&target), Path::new(&temp), Path::new(&backup)) {
        Ok(outcome) => TagReplaceResult {
            outcome: Some(FsReplaceOutcome {
                succeeded: outcome.succeeded,
                win32_code: outcome.win32_code,
                hresult: outcome.hresult,
            }),
            error: None,
        },
        Err(error) => TagReplaceResult {
            outcome: None,
            error: Some(TagWriteErrorInfo::from_tag_error(error)),
        },
    }
}

/// Moves `backup` over `target` with replace-existing (same-volume rollback
/// primitive). Validates nothing: callers must already have verified the
/// backup hash/identity, path boundary and same volume.
pub fn tag_rollback(backup: String, target: String) -> TagBoolResult {
    match tag_core::tag_rollback(Path::new(&backup), Path::new(&target)) {
        Ok(()) => TagBoolResult {
            ok: true,
            error: None,
        },
        Err(error) => TagBoolResult {
            ok: false,
            error: Some(TagWriteErrorInfo::from_tag_error(error)),
        },
    }
}

/// Reads the embedded cover of `path` (front cover first, otherwise the first
/// non-empty picture) for post-write verification; at most 5 MiB. `bytes =
/// None` with no `error` means the file has no cover.
pub fn read_written_cover(path: String) -> TagCoverBytesResult {
    match tag_core::read_written_cover(Path::new(&path)) {
        Ok(bytes) => TagCoverBytesResult { bytes, error: None },
        Err(error) => TagCoverBytesResult {
            bytes: None,
            error: Some(TagWriteErrorInfo::from_tag_error(error)),
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    use std::fs;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn empty_changes() -> TagChangesInput {
        TagChangesInput {
            changed_fields: Vec::new(),
            title: None,
            artist: None,
            album: None,
            genre: None,
            year: None,
            track_number: None,
        }
    }

    fn fixture(relative: &str) -> String {
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("..")
            .join(relative)
            .to_string_lossy()
            .into_owned()
    }

    fn input(changed_fields: &[&str]) -> TagChangesInput {
        TagChangesInput {
            changed_fields: changed_fields
                .iter()
                .map(|field| (*field).to_string())
                .collect(),
            ..empty_changes()
        }
    }

    fn keep_cover() -> CoverInput {
        CoverInput {
            action: "keep".to_string(),
            path: None,
        }
    }

    /// Unique temp directory removed by `Drop`, even when an assertion fails.
    struct TestDir {
        path: PathBuf,
    }

    impl TestDir {
        fn new(label: &str) -> Self {
            let nanos = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|duration| duration.as_nanos())
                .unwrap_or(0);
            let path = std::env::temp_dir()
                .join(format!("pm-frb-tag-{label}-{}-{nanos}", std::process::id()));
            fs::create_dir_all(&path).expect("create test temp dir");
            Self { path }
        }

        fn join(&self, name: &str) -> String {
            self.path.join(name).to_string_lossy().into_owned()
        }
    }

    impl Drop for TestDir {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.path);
        }
    }

    #[test]
    fn changes_map_three_states_and_track_number_wire_name() {
        let changes = TagChangesInput {
            changed_fields: vec![
                "trackNumber".to_string(),
                "title".to_string(),
                "artist".to_string(),
                "year".to_string(),
            ],
            title: Some("New Title".to_string()),
            artist: None,
            year: None,
            track_number: Some("7".to_string()),
            ..empty_changes()
        };
        let native = convert_changes(&changes).expect("valid changes");
        assert_eq!(native.title, Some(Some("New Title".to_string())));
        assert_eq!(native.artist, Some(None));
        assert_eq!(native.album, None);
        assert_eq!(native.genre, None);
        assert_eq!(native.year, Some(None));
        assert_eq!(native.track_number, Some(Some("7".to_string())));
        assert!(!native.is_empty());
        assert!(convert_changes(&empty_changes())
            .expect("empty changes")
            .is_empty());
    }

    #[test]
    fn changes_reject_unknown_field_without_echoing_values() {
        let mut changes = input(&["title", "lyrics"]);
        changes.title = Some("PRIVATE-TAG-VALUE".to_string());
        let error = convert_changes(&changes).expect_err("unknown field");
        assert_eq!(error.code, "INVALID_FIELDS");
        assert!(error.message.contains("unknown field"));
        assert!(!error.message.contains("lyrics"));
        assert!(!error.message.contains("PRIVATE-TAG-VALUE"));
        assert_eq!(error.os_code, None);
    }

    #[test]
    fn changes_reject_duplicate_field() {
        let error = convert_changes(&input(&["artist", "artist"])).expect_err("duplicate");
        assert_eq!(error.code, "INVALID_FIELDS");
        assert_eq!(error.message, "duplicate field in changedFields: artist");
        assert_eq!(error.os_code, None);
    }

    #[test]
    fn changes_reject_value_for_unlisted_field() {
        let mut changes = input(&[]);
        changes.track_number = Some("3".to_string());
        let error = convert_changes(&changes).expect_err("unlisted value");
        assert_eq!(error.code, "INVALID_FIELDS");
        assert_eq!(
            error.message,
            "field is not listed in changedFields but has a value: trackNumber"
        );
        assert!(!error.message.contains("3"));
    }

    #[test]
    fn cover_maps_actions_and_ignores_path_for_keep_remove() {
        let keep = convert_cover(&CoverInput {
            action: "keep".to_string(),
            path: Some("ignored/front.jpg".to_string()),
        })
        .expect("keep");
        assert_eq!(keep, tag_core::CoverWrite::Keep);
        let remove = convert_cover(&CoverInput {
            action: "remove".to_string(),
            path: Some("ignored/front.jpg".to_string()),
        })
        .expect("remove");
        assert_eq!(remove, tag_core::CoverWrite::Remove);
        let set = convert_cover(&CoverInput {
            action: "set".to_string(),
            path: Some("covers/front.jpg".to_string()),
        })
        .expect("set");
        assert_eq!(
            set,
            tag_core::CoverWrite::Set(PathBuf::from("covers/front.jpg"))
        );
    }

    #[test]
    fn cover_set_requires_non_empty_path() {
        for path in [None, Some(String::new())] {
            let error = convert_cover(&CoverInput {
                action: "set".to_string(),
                path,
            })
            .expect_err("missing path");
            assert_eq!(error.code, "COVER_INVALID");
            assert_eq!(
                error.message,
                "cover action 'set' requires a non-empty path"
            );
            assert_eq!(error.os_code, None);
        }
    }

    #[test]
    fn cover_rejects_unknown_or_case_sensitive_action() {
        for action in ["", "SET", "delete", " keep"] {
            let error = convert_cover(&CoverInput {
                action: action.to_string(),
                path: Some("covers/front.jpg".to_string()),
            })
            .expect_err("bad action");
            assert_eq!(error.code, "COVER_INVALID");
            assert_eq!(
                error.message,
                "cover action must be one of: keep, remove, set"
            );
            assert_eq!(error.os_code, None);
        }
    }

    #[test]
    fn error_info_maps_every_native_code_to_stable_wire_name() {
        use tag_core::TagWriteErrorCode as Code;
        let cases = [
            (Code::TrackMissing, "TRACK_MISSING"),
            (Code::UnsupportedFormat, "UNSUPPORTED_FORMAT"),
            (Code::FormatNotWritable, "FORMAT_NOT_WRITABLE"),
            (Code::EncodingSuspected, "ENCODING_SUSPECTED"),
            (Code::EncodingUnverified, "ENCODING_UNVERIFIED"),
            (Code::InvalidFields, "INVALID_FIELDS"),
            (Code::CoverInvalid, "COVER_INVALID"),
            (Code::CoverTooLarge, "COVER_TOO_LARGE"),
            (Code::UnsupportedCover, "UNSUPPORTED_COVER"),
            (Code::AlreadyExists, "ALREADY_EXISTS"),
            (Code::InvalidPath, "INVALID_PATH"),
            (Code::CopyFailed, "COPY_FAILED"),
            (Code::TagWriteFailed, "TAG_WRITE_FAILED"),
            (Code::ReadbackMismatch, "READBACK_MISMATCH"),
            (Code::FsyncFailed, "FSYNC_FAILED"),
            (Code::AccessDenied, "ACCESS_DENIED"),
            (Code::FsError, "FS_ERROR"),
        ];
        for (code, expected) in cases {
            let info =
                TagWriteErrorInfo::from_tag_error(tag_core::TagWriteError::new(code, "safe"));
            assert_eq!(info.code, expected);
            assert_eq!(info.message, "safe");
            assert_eq!(info.os_code, None);
        }
    }

    #[test]
    fn error_info_preserves_message_and_os_code() {
        let native = tag_core::TagWriteError {
            code: tag_core::TagWriteErrorCode::AccessDenied,
            message: "access denied".to_string(),
            os_code: Some(5),
        };
        let info = TagWriteErrorInfo::from_tag_error(native);
        assert_eq!(info.code, "ACCESS_DENIED");
        assert_eq!(info.message, "access denied");
        assert_eq!(info.os_code, Some(5));
    }

    #[test]
    fn capabilities_maps_clean_writable_mp3_fixture() {
        let result = tag_capabilities(fixture("fixtures/audio/tone_44100_stereo.mp3"));
        assert!(
            result.error.is_none(),
            "unexpected error: {:?}",
            result.error
        );
        let value = result.value.expect("capabilities");
        assert!(value.readable);
        assert!(value.writable);
        assert!(value.playable);
        assert_eq!(value.format.as_deref(), Some("mp3"));
        assert_eq!(value.reason, None);
        assert_eq!(value.encoding_status, "clean");
        assert_eq!(value.encoding_suspicious_frames, 0);
        assert!(value.cover_writable);
        assert_eq!(value.cover_reason, None);
        assert_eq!(
            value.fields,
            vec!["title", "artist", "album", "genre", "year", "trackNumber"]
        );
    }

    #[test]
    fn capabilities_missing_path_is_structured_and_path_safe() {
        let result = tag_capabilities(fixture("fixtures/audio/definitely-missing-pm-frb.mp3"));
        assert!(result.value.is_none());
        let error = result.error.expect("error");
        assert_eq!(error.code, "TRACK_MISSING");
        assert_eq!(
            error.message,
            "source track is missing or not a regular file"
        );
        assert!(!error.message.contains("definitely-missing"));
    }

    #[test]
    fn write_temp_rejects_invalid_changes_before_touching_files() {
        let result = tag_write_temp(
            fixture("fixtures/audio/definitely-missing-pm-frb-source.mp3"),
            fixture("fixtures/audio/definitely-missing-pm-frb-temp.tmp"),
            input(&["lyrics"]),
            keep_cover(),
        );
        assert!(result.value.is_none());
        let error = result.error.expect("error");
        assert_eq!(error.code, "INVALID_FIELDS");
        assert!(error.message.contains("unknown field"));
        assert_eq!(error.os_code, None);
    }

    #[test]
    fn write_temp_rejects_invalid_cover_before_touching_files() {
        let result = tag_write_temp(
            fixture("fixtures/audio/definitely-missing-pm-frb-source.mp3"),
            fixture("fixtures/audio/definitely-missing-pm-frb-temp.tmp"),
            empty_changes(),
            CoverInput {
                action: "set".to_string(),
                path: None,
            },
        );
        assert!(result.value.is_none());
        let error = result.error.expect("error");
        assert_eq!(error.code, "COVER_INVALID");
        assert_eq!(
            error.message,
            "cover action 'set' requires a non-empty path"
        );
    }

    #[test]
    fn write_temp_roundtrip_uses_three_state_dto() {
        let dir = TestDir::new("write");
        let temp = dir.join("written.mp3");
        let changes = TagChangesInput {
            changed_fields: vec![
                "genre".to_string(),
                "trackNumber".to_string(),
                "title".to_string(),
            ],
            title: Some("FRB 标题".to_string()),
            genre: None,
            track_number: Some("5".to_string()),
            ..empty_changes()
        };
        let result = tag_write_temp(
            fixture("fixtures/audio/tone_44100_stereo.mp3"),
            temp.clone(),
            changes,
            keep_cover(),
        );
        assert!(
            result.error.is_none(),
            "unexpected error: {:?}",
            result.error
        );
        let value = result.value.expect("write result");
        assert_eq!(value.written_sha256.len(), 64);
        assert!(value
            .written_sha256
            .bytes()
            .all(|byte| byte.is_ascii_digit() || (b'a'..=b'f').contains(&byte)));
        assert!(value.size_bytes > 0);
        assert_eq!(value.format, "mp3");
        assert_eq!(value.changed_fields, vec!["title", "genre", "trackNumber"]);
        assert_eq!(value.cover_action, "keep");
        assert!(Path::new(&temp).is_file(), "temp must exist after success");
        let cover = read_written_cover(temp);
        assert!(cover.error.is_none(), "unexpected error: {:?}", cover.error);
        assert!(
            cover.bytes.is_none(),
            "source fixture has no embedded cover"
        );
    }

    #[test]
    fn read_written_cover_returns_fixture_cover_bytes() {
        let result =
            read_written_cover(fixture("native/rust_core/tests/fixtures/tagged_cover.mp3"));
        assert!(
            result.error.is_none(),
            "unexpected error: {:?}",
            result.error
        );
        let bytes = result.bytes.expect("cover bytes");
        assert_eq!(
            &bytes[..8],
            &[0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A]
        );
    }

    #[cfg(windows)]
    #[test]
    fn replace_wrapper_maps_native_outcome_without_error() {
        let result = tag_replace(
            fixture("fixtures/audio/definitely-missing-pm-frb-target.mp3"),
            fixture("fixtures/audio/definitely-missing-pm-frb-temp.tmp"),
            fixture("fixtures/audio/definitely-missing-pm-frb-backup.tmp"),
        );
        assert!(
            result.error.is_none(),
            "unexpected error: {:?}",
            result.error
        );
        let outcome = result.outcome.expect("outcome");
        assert!(!outcome.succeeded);
        assert!(matches!(outcome.win32_code, Some(2 | 3)));
        assert!(outcome
            .hresult
            .as_deref()
            .is_some_and(|value| value.starts_with("0x")));
    }

    #[cfg(windows)]
    #[test]
    fn rollback_wrapper_maps_missing_backup_to_structured_error() {
        let dir = TestDir::new("rollback");
        let target = dir.join("target.mp3");
        fs::write(&target, b"original").expect("write target");
        let backup = dir.join("missing-backup.tmp");
        let result = tag_rollback(backup, target.clone());
        assert!(!result.ok);
        let error = result.error.expect("error");
        assert_eq!(error.code, "FS_ERROR");
        assert!(error.os_code.is_some());
        assert!(!error.message.contains("pm-frb-tag-rollback"));
        assert!(!error
            .message
            .contains(&dir.path.to_string_lossy().into_owned()));
        assert_eq!(fs::read(&target).expect("target readable"), b"original");
    }
}
