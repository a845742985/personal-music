//! FRB-exposed upload content probe for PC9. Keep this layer thin: sniffing,
//! container validation and lofty parsing live in `pm_audio::upload_probe`.
//! Errors cross the bridge as structured data with stable kind codes and a
//! base-name-only message (never a directory or full path).

use std::path::Path;

use pm_audio::upload_probe as probe;

/// Result of inspecting one upload candidate (mirrors
/// `pm_audio::upload_probe::AudioUploadInspection`).
#[derive(Clone, Debug)]
pub struct UploadInspection {
    /// Sniffed format (`mp3`, `flac`, `wav`, `ape`, `opus`, or another lofty
    /// container name); `None` when unrecognized.
    pub detected_format: Option<String>,
    /// Whether the detected container matches the (allowlisted) extension.
    pub extension_matches: bool,
    /// Whether the file satisfies the upload playability gate.
    pub playable: bool,
    /// Whether lofty could parse the container's tags and properties.
    pub tag_readable: bool,
    /// Stable reason code when rejected; `None` on success.
    pub reason: Option<String>,
}

/// Path-safe `inspect_upload` error. `kind` is one of `notFound`, `notAFile`,
/// `permissionDenied`, `invalidInput`, `io`.
#[derive(Clone, Debug)]
pub struct UploadProbeErrorInfo {
    pub kind: String,
    pub win32_code: Option<u32>,
    pub message: String,
}

#[derive(Clone, Debug)]
pub struct InspectUploadResult {
    pub inspection: Option<UploadInspection>,
    pub error: Option<UploadProbeErrorInfo>,
}

fn error_kind(kind: probe::UploadProbeErrorKind) -> &'static str {
    use probe::UploadProbeErrorKind as Kind;
    match kind {
        Kind::NotFound => "notFound",
        Kind::NotAFile => "notAFile",
        Kind::PermissionDenied => "permissionDenied",
        Kind::InvalidInput => "invalidInput",
        Kind::Io => "io",
    }
}

/// Inspects `path` by content (allowlist: mp3/flac/wav/ape/opus; `.ogg` is
/// rejected). Existing files always return an inspection, with `playable =
/// false` + stable `reason` when rejected. `error` is only for unreadable
/// paths / non-regular files.
pub fn inspect_upload(path: String) -> InspectUploadResult {
    match probe::inspect_upload(Path::new(&path)) {
        Ok(inspection) => InspectUploadResult {
            inspection: Some(UploadInspection {
                detected_format: inspection.detected_format,
                extension_matches: inspection.extension_matches,
                playable: inspection.playable,
                tag_readable: inspection.tag_readable,
                reason: inspection.reason,
            }),
            error: None,
        },
        Err(error) => InspectUploadResult {
            inspection: None,
            error: Some(UploadProbeErrorInfo {
                kind: error_kind(error.kind).to_string(),
                win32_code: error.win32_code,
                message: error.message,
            }),
        },
    }
}
