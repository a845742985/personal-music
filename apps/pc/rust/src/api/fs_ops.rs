//! FRB-exposed filesystem primitives for PC9 uploads and S4-03 tag write-back.
//!
//! This layer is intentionally thin: all Win32 semantics live in
//! `pm_audio::fs_ops` / `pm_audio::hash`. Fallible calls return structured
//! result DTOs (never throwing across FRB) so Dart can map `kind`/OS codes to
//! `UploadPlatformException` without parsing messages. Error messages come from
//! `rust_core` and contain at most the file's base name and an OS code, never
//! a directory or full path.

use std::io;
use std::path::Path;

use pm_audio::fs_ops as fs_core;
use pm_audio::hash;
use pm_audio::logging::display_name;

/// Canonical directory probe result (mirrors `pm_audio::fs_ops::DirProbe`).
#[derive(Clone, Debug)]
pub struct FsDirProbe {
    /// Fully resolved absolute path without the `\\?\` prefix.
    pub canonical_path: String,
    /// `fixed` | `removable` | `remote` | `ramdisk` | `cdrom` | `unknown`.
    pub drive_kind: String,
    /// Free bytes available to the calling user on the volume.
    pub free_bytes: u64,
    /// Whether the input directory itself is a reparse point.
    pub is_reparse_point: bool,
}

/// Stable `FILE_ID_INFO` identity; both hex strings are lowercase.
#[derive(Clone, Debug)]
pub struct FsFileIdentity {
    /// Exactly 16 lowercase hex digits (no `0x` prefix).
    pub volume_serial_hex: String,
    /// Exactly 32 lowercase hex digits.
    pub file_id_hex: String,
}

/// Structured, path-safe filesystem error.
///
/// `kind` is one of `notFound`, `permissionDenied`, `sharingViolation`,
/// `alreadyExists`, `crossVolume`, `notDirectory`, `invalidInput`,
/// `unsupportedPlatform`, `other`.
#[derive(Clone, Debug)]
pub struct FsErrorInfo {
    pub kind: String,
    pub win32_code: Option<u32>,
    pub hresult: Option<String>,
    pub message: String,
}

impl FsErrorInfo {
    fn from_fs_error(error: fs_core::FsError) -> Self {
        Self {
            kind: fs_error_kind(error.kind).to_string(),
            win32_code: error.win32_code,
            hresult: error.hresult,
            message: error.message,
        }
    }

    /// Safe error for `hash::sha256_file` failures (`io::Error` has no base
    /// name or Win32 code attached by itself).
    fn from_io(operation: &str, path: &Path, error: &io::Error) -> Self {
        let win32_code = error.raw_os_error().map(|code| code as u32);
        let kind = match win32_code {
            Some(2 | 3) => "notFound",
            Some(5 | 19 | 32 | 33) => "permissionDenied",
            Some(123) => "invalidInput",
            _ => match error.kind() {
                io::ErrorKind::NotFound => "notFound",
                io::ErrorKind::PermissionDenied => "permissionDenied",
                io::ErrorKind::InvalidInput => "invalidInput",
                _ => "other",
            },
        };
        let message = match win32_code {
            Some(code) => {
                format!("{operation} '{}' failed (win32 {code})", display_name(path))
            }
            None => format!(
                "{operation} '{}' failed ({:?})",
                display_name(path),
                error.kind()
            ),
        };
        Self {
            kind: kind.to_string(),
            win32_code,
            hresult: None,
            message,
        }
    }
}

fn fs_error_kind(kind: fs_core::FsErrorKind) -> &'static str {
    use fs_core::FsErrorKind as Kind;
    match kind {
        Kind::NotFound => "notFound",
        Kind::PermissionDenied => "permissionDenied",
        Kind::SharingViolation => "sharingViolation",
        Kind::AlreadyExists => "alreadyExists",
        Kind::CrossVolume => "crossVolume",
        Kind::NotDirectory => "notDirectory",
        Kind::InvalidInput => "invalidInput",
        Kind::UnsupportedPlatform => "unsupportedPlatform",
        Kind::Other => "other",
    }
}

#[derive(Clone, Debug)]
pub struct FsProbeResult {
    pub probe: Option<FsDirProbe>,
    pub error: Option<FsErrorInfo>,
}

#[derive(Clone, Debug)]
pub struct FsFreeBytesResult {
    pub free_bytes: Option<u64>,
    pub error: Option<FsErrorInfo>,
}

#[derive(Clone, Debug)]
pub struct FsSha256Result {
    pub sha256: Option<String>,
    pub error: Option<FsErrorInfo>,
}

/// Outcome of `move_no_replace`. `status` is `moved`, `alreadyExists`,
/// `crossVolume`, `denied` or `failed`; `os_error_code` is the Win32 code for
/// `failed` (and absent for the expected outcomes).
#[derive(Clone, Debug)]
pub struct FsMoveOutcome {
    pub status: String,
    pub os_error_code: Option<u32>,
}

#[derive(Clone, Debug)]
pub struct FsMoveResult {
    pub outcome: Option<FsMoveOutcome>,
    pub error: Option<FsErrorInfo>,
}

/// Structured `ReplaceFileW` result. `succeeded == false` is still `Ok` in the
/// core API; `error` is reserved for rejected inputs/non-Windows builds.
#[derive(Clone, Debug)]
pub struct FsReplaceOutcome {
    pub succeeded: bool,
    pub win32_code: Option<u32>,
    pub hresult: Option<String>,
}

#[derive(Clone, Debug)]
pub struct FsReplaceResult {
    pub outcome: Option<FsReplaceOutcome>,
    pub error: Option<FsErrorInfo>,
}

#[derive(Clone, Debug)]
pub struct FsBoolResult {
    pub ok: bool,
    pub error: Option<FsErrorInfo>,
}

/// Probes `path`: canonical path, volume kind, free space, reparse flag.
/// Missing paths yield `notFound`, existing non-directories `notDirectory`.
pub fn probe_directory(path: String) -> FsProbeResult {
    match fs_core::probe_directory(Path::new(&path)) {
        Ok(probe) => FsProbeResult {
            probe: Some(FsDirProbe {
                canonical_path: probe.canonical_path,
                drive_kind: probe.drive_kind,
                free_bytes: probe.free_bytes,
                is_reparse_point: probe.is_reparse_point,
            }),
            error: None,
        },
        Err(error) => FsProbeResult {
            probe: None,
            error: Some(FsErrorInfo::from_fs_error(error)),
        },
    }
}

/// Free bytes available to the caller on the volume containing `path`.
/// The path must exist (directory or file); Dart walks up to an existing
/// ancestor when the interface contract allows a not-yet-created path.
pub fn free_bytes(path: String) -> FsFreeBytesResult {
    match fs_core::free_bytes(Path::new(&path)) {
        Ok(free_bytes) => FsFreeBytesResult {
            free_bytes: Some(free_bytes),
            error: None,
        },
        Err(error) => FsFreeBytesResult {
            free_bytes: None,
            error: Some(FsErrorInfo::from_fs_error(error)),
        },
    }
}

/// 128-bit `FILE_ID_INFO` identity, or `None` when unavailable (missing,
/// access denied, unsupported filesystem).
pub fn file_identity(path: String) -> Option<FsFileIdentity> {
    fs_core::file_identity(Path::new(&path))
        .ok()
        .map(|identity| FsFileIdentity {
            volume_serial_hex: identity.volume_serial_hex,
            file_id_hex: identity.file_id_hex,
        })
}

/// Streaming SHA-256 of the file at `path`, 64 lowercase hex characters.
/// Never loads the whole file into memory (core reads 64 KiB chunks).
pub fn sha256_file(path: String) -> FsSha256Result {
    let path = Path::new(&path);
    match hash::sha256_file(path) {
        Ok(digest) => FsSha256Result {
            sha256: Some(hash::hex_encode(&digest)),
            error: None,
        },
        Err(error) => FsSha256Result {
            sha256: None,
            error: Some(FsErrorInfo::from_io("sha256_file", path, &error)),
        },
    }
}

/// Same-volume rename without replacing an existing destination
/// (`MoveFileExW(flags = 0)`). Expected rename outcomes are returned in
/// `outcome`; `error` is only for rejected inputs/non-Windows builds.
pub fn move_no_replace(src: String, dst: String) -> FsMoveResult {
    match fs_core::move_no_replace(Path::new(&src), Path::new(&dst)) {
        Ok(outcome) => {
            use fs_core::MoveNoReplaceOutcome as Outcome;
            let dto = match outcome {
                Outcome::Moved => FsMoveOutcome {
                    status: "moved".to_string(),
                    os_error_code: None,
                },
                Outcome::AlreadyExists => FsMoveOutcome {
                    status: "alreadyExists".to_string(),
                    os_error_code: None,
                },
                Outcome::CrossVolume => FsMoveOutcome {
                    status: "crossVolume".to_string(),
                    os_error_code: None,
                },
                Outcome::Denied => FsMoveOutcome {
                    status: "denied".to_string(),
                    os_error_code: None,
                },
                Outcome::Failed { win32_code } => FsMoveOutcome {
                    status: "failed".to_string(),
                    os_error_code: Some(win32_code),
                },
            };
            FsMoveResult {
                outcome: Some(dto),
                error: None,
            }
        }
        Err(error) => FsMoveResult {
            outcome: None,
            error: Some(FsErrorInfo::from_fs_error(error)),
        },
    }
}

/// The user's known Music folder (shell resolution with a fallback), or
/// `None`. Does not create or check the directory.
pub fn known_music_directory() -> Option<String> {
    fs_core::known_music_directory()
}

/// `ReplaceFileW(target, replacement, backup, flags = 0)` for S4-03 write-back.
/// Not atomic; callers must verify hashes/identity from their journal.
pub fn replace_file_with_backup(
    target: String,
    replacement: String,
    backup: String,
) -> FsReplaceResult {
    match fs_core::replace_file_with_backup(
        Path::new(&target),
        Path::new(&replacement),
        Path::new(&backup),
    ) {
        Ok(outcome) => FsReplaceResult {
            outcome: Some(FsReplaceOutcome {
                succeeded: outcome.succeeded,
                win32_code: outcome.win32_code,
                hresult: outcome.hresult,
            }),
            error: None,
        },
        Err(error) => FsReplaceResult {
            outcome: None,
            error: Some(FsErrorInfo::from_fs_error(error)),
        },
    }
}

/// Rollback primitive: move `backup` over `target` with replace existing
/// (no cross-volume copy). Validates nothing; the Dart service must have
/// verified hash/identity/boundary/same-volume before calling.
pub fn move_replace_validated(backup: String, target: String) -> FsBoolResult {
    match fs_core::move_replace_validated(Path::new(&backup), Path::new(&target)) {
        Ok(()) => FsBoolResult {
            ok: true,
            error: None,
        },
        Err(error) => FsBoolResult {
            ok: false,
            error: Some(FsErrorInfo::from_fs_error(error)),
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use pm_audio::fs_ops::FsErrorKind;

    #[test]
    fn fs_error_kind_names_are_stable_for_dart_mapping() {
        let cases = [
            (FsErrorKind::NotFound, "notFound"),
            (FsErrorKind::PermissionDenied, "permissionDenied"),
            (FsErrorKind::SharingViolation, "sharingViolation"),
            (FsErrorKind::AlreadyExists, "alreadyExists"),
            (FsErrorKind::CrossVolume, "crossVolume"),
            (FsErrorKind::NotDirectory, "notDirectory"),
            (FsErrorKind::InvalidInput, "invalidInput"),
            (FsErrorKind::UnsupportedPlatform, "unsupportedPlatform"),
            (FsErrorKind::Other, "other"),
        ];
        for (kind, expected) in cases {
            assert_eq!(fs_error_kind(kind), expected);
        }
    }

    /// Wrapper-level D: -> E: cross-volume check. Run from `cargo test`
    /// (the sandboxed Flutter test app may be unable to write outside the
    /// project workspace). Prints not_executed when D:/E: are unavailable.
    #[cfg(windows)]
    #[test]
    fn move_no_replace_maps_d_to_e_cross_volume() {
        use std::fs;
        use std::path::PathBuf;
        use std::time::{SystemTime, UNIX_EPOCH};

        let src_base = PathBuf::from(r"D:\toolchains\cache\pm9-frb-test-tmp");
        let dst_base = PathBuf::from(r"E:\pc9-frb-test-tmp");
        if fs::create_dir_all(&src_base).is_err() {
            println!("PC9_FRB_CROSS_VOLUME=not_executed (D: base not writable)");
            return;
        }
        if fs::create_dir_all(&dst_base).is_err() {
            println!("PC9_FRB_CROSS_VOLUME=not_executed (E: base not writable)");
            return;
        }
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|duration| duration.as_nanos())
            .unwrap_or(0);
        let suffix = format!("{}_{nanos}", std::process::id());
        let src_dir = src_base.join(format!("pm9_frb_cross_src_{suffix}"));
        let dst_dir = dst_base.join(format!("pm9_frb_cross_dst_{suffix}"));
        if fs::create_dir_all(&src_dir).is_err() || fs::create_dir_all(&dst_dir).is_err() {
            println!("PC9_FRB_CROSS_VOLUME=not_executed (temp dirs not writable)");
            return;
        }
        let src = src_dir.join("cross.txt");
        let dst = dst_dir.join("cross.txt");
        fs::write(&src, b"cross-volume").expect("write cross-volume source");
        let result = move_no_replace(
            src.to_string_lossy().into_owned(),
            dst.to_string_lossy().into_owned(),
        );
        assert!(
            result.error.is_none(),
            "unexpected error: {:?}",
            result.error
        );
        let outcome = result.outcome.expect("move outcome");
        assert_eq!(outcome.status, "crossVolume");
        assert_eq!(outcome.os_error_code, None);
        assert!(
            src.is_file(),
            "source must remain after cross-volume failure"
        );
        assert!(!dst.exists(), "destination must not be created");
        println!(
            "PC9_FRB_CROSS_VOLUME=executed D:->E: status={}",
            outcome.status
        );
        let _ = fs::remove_dir_all(&src_dir);
        let _ = fs::remove_dir_all(&dst_dir);
        let _ = fs::remove_dir(&src_base);
        let _ = fs::remove_dir(&dst_base);
    }
}
