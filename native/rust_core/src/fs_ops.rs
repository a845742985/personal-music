//! Windows filesystem primitives shared by PC9 upload publication and S4-03
//! tag writeback (file identity, directory probe, free space, known music
//! folder, no-replace move and `ReplaceFileW`).
//!
//! This module only performs filesystem *primitives*. It does not write
//! SQLite, decide rollback/forward semantics, validate business paths, or
//! hash file contents itself (`hash::sha256_file` stays the single streaming
//! SHA-256 implementation). Callers in `pc_core` own those decisions.
//!
//! Platform support:
//! - Windows: all functions are implemented through Win32 APIs. Errors carry a
//!   structured Win32 code (and HRESULT where available) plus a message that
//!   only contains the file's base name, never a directory.
//! - Other platforms: the crate still compiles. Every primitive returns
//!   `FsErrorKind::UnsupportedPlatform` (or `None` for
//!   `known_music_directory`) instead of panicking.
//!
//! Windows APIs used: `GetFileInformationByHandleEx(FileIdInfo)` (128-bit
//! `FILE_ID_INFO`, never `BY_HANDLE_FILE_INFORMATION`), `GetDriveTypeW`,
//! `GetDiskFreeSpaceExW`, `GetFileAttributesW`, `GetLastError`,
//! `std::fs::canonicalize`, `MoveFileExW`, `ReplaceFileW`,
//! `SHGetKnownFolderPath(FOLDERID_Music)` and `CoTaskMemFree`.

use std::fmt;
use std::path::Path;

#[cfg(windows)]
use crate::logging::display_name;

/// Length of [`FileIdentity::volume_serial_hex`] (lowercase hex digits).
pub const VOLUME_SERIAL_HEX_LEN: usize = 16;
/// Length of [`FileIdentity::file_id_hex`] (lowercase hex digits).
pub const FILE_ID_HEX_LEN: usize = 32;

/// Structured classification for [`FsError`].
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FsErrorKind {
    /// The path or one of its parents does not exist.
    NotFound,
    /// Access was denied or the volume is write-protected.
    PermissionDenied,
    /// A file is held open without the sharing mode needed for the operation.
    SharingViolation,
    /// The destination already exists.
    AlreadyExists,
    /// Source and destination are on different volumes.
    CrossVolume,
    /// The path exists but is not a directory where one is required.
    NotDirectory,
    /// A path argument was rejected before calling Win32 (for example NUL).
    InvalidInput,
    /// The primitive is only implemented on Windows.
    UnsupportedPlatform,
    /// Any other Win32 / I/O error; inspect `win32_code`.
    Other,
}

/// Safe filesystem error for [`crate::fs_ops`] primitives.
///
/// `message` only contains the operation and the file's base name (or no name
/// at all); it never contains directories. `win32_code` is the low 16-bit
/// Windows error code, and `hresult` is the full HRESULT string (`0x…`) when
/// available.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FsError {
    /// Structured classification (derived from the Win32 code when present).
    pub kind: FsErrorKind,
    /// Win32 error code (low 16 bits), when the failure came from an OS call.
    pub win32_code: Option<u32>,
    /// HRESULT formatted as `0x{:08X}`, when available.
    pub hresult: Option<String>,
    /// User/log-safe message: operation + base name + code; no directory.
    pub message: String,
}

impl FsError {
    #[cfg(windows)]
    fn with_code(operation: &str, path: &Path, code: u32, hresult: Option<String>) -> Self {
        Self {
            kind: classify_code(code),
            win32_code: Some(code),
            hresult: Some(hresult.unwrap_or_else(|| format!("0x{:08X}", 0x8007_0000u32 | code))),
            message: format!(
                "{operation} '{}' failed (win32 {code} {})",
                display_name(path),
                win32_code_name(code)
            ),
        }
    }

    #[cfg(windows)]
    fn from_code(operation: &str, path: &Path, code: u32) -> Self {
        Self::with_code(operation, path, code, None)
    }

    #[cfg(windows)]
    fn from_io(operation: &str, path: &Path, error: &std::io::Error) -> Self {
        match error.raw_os_error() {
            Some(code) => Self::from_code(operation, path, code as u32),
            None => Self {
                kind: match error.kind() {
                    std::io::ErrorKind::NotFound => FsErrorKind::NotFound,
                    std::io::ErrorKind::PermissionDenied => FsErrorKind::PermissionDenied,
                    std::io::ErrorKind::AlreadyExists => FsErrorKind::AlreadyExists,
                    std::io::ErrorKind::InvalidInput => FsErrorKind::InvalidInput,
                    _ => FsErrorKind::Other,
                },
                win32_code: None,
                hresult: None,
                message: format!(
                    "{operation} '{}' failed ({:?})",
                    display_name(path),
                    error.kind()
                ),
            },
        }
    }

    #[cfg(windows)]
    fn invalid_input(operation: &str, path: &Path) -> Self {
        Self {
            kind: FsErrorKind::InvalidInput,
            win32_code: None,
            hresult: None,
            message: format!(
                "{operation} '{}' rejected: path contains a NUL character",
                display_name(path)
            ),
        }
    }

    #[cfg(not(windows))]
    fn unsupported(operation: &str) -> Self {
        Self {
            kind: FsErrorKind::UnsupportedPlatform,
            win32_code: None,
            hresult: None,
            message: format!("{operation} is only available on Windows"),
        }
    }
}

impl fmt::Display for FsError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter.write_str(&self.message)
    }
}

impl std::error::Error for FsError {}

#[cfg(windows)]
fn classify_code(code: u32) -> FsErrorKind {
    match code {
        2 | 3 => FsErrorKind::NotFound,
        5 | 19 => FsErrorKind::PermissionDenied,
        32 | 33 => FsErrorKind::SharingViolation,
        80 | 183 => FsErrorKind::AlreadyExists,
        17 => FsErrorKind::CrossVolume,
        267 => FsErrorKind::NotDirectory,
        _ => FsErrorKind::Other,
    }
}

#[cfg(windows)]
fn win32_code_name(code: u32) -> &'static str {
    match code {
        2 => "ERROR_FILE_NOT_FOUND",
        3 => "ERROR_PATH_NOT_FOUND",
        5 => "ERROR_ACCESS_DENIED",
        17 => "ERROR_NOT_SAME_DEVICE",
        19 => "ERROR_WRITE_PROTECT",
        32 => "ERROR_SHARING_VIOLATION",
        33 => "ERROR_LOCK_VIOLATION",
        80 => "ERROR_FILE_EXISTS",
        123 => "ERROR_INVALID_NAME",
        183 => "ERROR_ALREADY_EXISTS",
        267 => "ERROR_DIRECTORY",
        1175 => "ERROR_UNABLE_TO_REMOVE_REPLACED",
        1176 => "ERROR_UNABLE_TO_MOVE_REPLACEMENT",
        1177 => "ERROR_UNABLE_TO_MOVE_REPLACEMENT_2",
        _ => "WIN32_ERROR",
    }
}

/// 128-bit file identity from `FILE_ID_INFO`.
///
/// `file_id_hex` is the 32-character lowercase hex encoding of the raw 16-byte
/// `FILE_ID_INFO.FileId.Identifier` in memory order (matching the S2-03 probe
/// output). `volume_serial` is the raw 64-bit volume serial number and
/// `volume_serial_hex` is its 16-character lowercase hex form (no `0x` prefix).
/// Compare hex values case-insensitively. The Dart-facing 64-bit numeric
/// volume serial should be treated as an opaque identifier.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FileIdentity {
    /// Raw `FILE_ID_INFO.VolumeSerialNumber`.
    pub volume_serial: u64,
    /// Exactly 16 lowercase hex digits (no `0x` prefix).
    pub volume_serial_hex: String,
    /// Exactly 32 lowercase hex digits (128-bit FileId, raw byte order).
    pub file_id_hex: String,
}

/// Result of probing one directory (all fields are display/decision inputs).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DirProbe {
    /// Canonical path as a normal absolute path: the `\\?\` prefix is removed
    /// for drive-letter and UNC results, and `\\?\UNC\server\share` becomes
    /// `\\server\share`. Verbatim volume-GUID paths keep their prefix because
    /// removing it would produce an invalid path.
    pub canonical_path: String,
    /// `fixed` | `removable` | `remote` | `ramdisk` | `cdrom` | `unknown`.
    pub drive_kind: String,
    /// Free bytes available to the calling user on that volume.
    pub free_bytes: u64,
    /// Whether the *input* path itself has `FILE_ATTRIBUTE_REPARSE_POINT`.
    /// Ancestors are not checked here.
    pub is_reparse_point: bool,
}

/// Outcome of [`move_no_replace`] (`MoveFileExW` with flags = 0).
///
/// The Win32 call itself never returns `Err`: a missing source, an existing
/// destination, a cross-volume move, a lock and every other code are all
/// represented here. `Err` is reserved for rejected inputs (for example an
/// interior NUL) and non-Windows builds.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MoveNoReplaceOutcome {
    /// The file was moved; source no longer exists and destination is the same file.
    Moved,
    /// Destination already exists (Win32 183 `ERROR_ALREADY_EXISTS` or 80
    /// `ERROR_FILE_EXISTS`). Source and destination were not modified.
    AlreadyExists,
    /// Source and destination are on different volumes (Win32 17
    /// `ERROR_NOT_SAME_DEVICE`); no copy was attempted.
    CrossVolume,
    /// Access denied / write-protected / sharing or lock violation (Win32 5,
    /// 19, 32 or 33). Source and destination were not modified.
    Denied,
    /// Any other Win32 error code.
    Failed {
        /// Low 16-bit Win32 error code returned by `MoveFileExW`.
        win32_code: u32,
    },
}

/// Structured result of [`replace_file_with_backup`].
///
/// `ReplaceFileW` is not treated as atomic and its return code is diagnostic
/// only. Callers must re-read target/backup hashes and identity and decide
/// roll-forward/roll-back from their journal (see the S2-03 evidence).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReplaceOutcome {
    /// Whether `ReplaceFileW` returned success.
    pub succeeded: bool,
    /// Win32 error code when `succeeded == false`.
    pub win32_code: Option<u32>,
    /// HRESULT (`0x…`) when `succeeded == false`.
    pub hresult: Option<String>,
}

impl ReplaceOutcome {
    /// Successful `ReplaceFileW` return.
    pub fn success() -> Self {
        Self {
            succeeded: true,
            win32_code: None,
            hresult: None,
        }
    }

    /// Failed `ReplaceFileW` return with its Win32 code and HRESULT.
    pub fn failure(win32_code: u32, hresult: String) -> Self {
        Self {
            succeeded: false,
            win32_code: Some(win32_code),
            hresult: Some(hresult),
        }
    }
}

/// Reads the 128-bit file identity (`FILE_ID_INFO`) for `path`.
///
/// Works for files and directories. Errors when the path is missing, access is
/// denied, or the filesystem does not provide `FileIdInfo` (for example some
/// network/shared or non-NTFS volumes). The error message contains only the
/// base name.
pub fn file_identity(path: &Path) -> Result<FileIdentity, FsError> {
    imp::file_identity(path)
}

/// Compares the volume serial numbers of two existing files or directories.
///
/// Intended as a cheap same-volume pre-check for staging/temp/backup paths
/// before `MoveFileExW`/`ReplaceFileW`. It does not resolve reparse points.
pub fn same_volume(left: &Path, right: &Path) -> Result<bool, FsError> {
    Ok(file_identity(left)?.volume_serial == file_identity(right)?.volume_serial)
}

/// Probes a directory: canonical path, volume type, free space, reparse flag.
///
/// Missing paths produce `NotFound`; paths that exist but are not directories
/// produce `NotDirectory` (Win32 267 `ERROR_DIRECTORY`). The reparse flag is
/// read from the input path; canonicalization resolves it for `canonical_path`.
pub fn probe_directory(path: &Path) -> Result<DirProbe, FsError> {
    imp::probe_directory(path)
}

/// Returns the number of free bytes available to the calling user on the
/// volume containing an existing `path`. The path must exist (it may be a file
/// or a directory).
pub fn free_bytes(path: &Path) -> Result<u64, FsError> {
    imp::free_bytes(path)
}

/// Resolves the user's known Music folder (`SHGetKnownFolderPath` with
/// `FOLDERID_Music`). If the shell call fails, falls back to
/// `%USERPROFILE%\Music`; returns `None` when neither is available or on
/// non-Windows platforms. The returned path is not created or checked for
/// existence.
pub fn known_music_directory() -> Option<String> {
    imp::known_music_directory()
}

/// Moves `src` to `dst` without replacing an existing destination.
///
/// Uses `MoveFileExW(..., flags = 0)`: neither `MOVEFILE_REPLACE_EXISTING` nor
/// `MOVEFILE_COPY_ALLOWED` is set, so this is a same-volume rename only. It
/// never deletes or overwrites the destination and never copies across
/// volumes. See [`MoveNoReplaceOutcome`] for the mapping.
pub fn move_no_replace(src: &Path, dst: &Path) -> Result<MoveNoReplaceOutcome, FsError> {
    imp::move_no_replace(src, dst)
}

/// Replaces `target` with `replacement` and keeps the old target at `backup`
/// using `ReplaceFileW(target, replacement, backup, flags = 0)`.
///
/// All three paths must be on the same volume (otherwise `ReplaceFileW` may
/// fail with 1175; use `same_volume` to pre-check). An existing `backup` file
/// is overwritten by the old target. `succeeded == true` does not prove the
/// target was fully replaced; callers must verify hashes/identity afterwards.
/// Failures are returned as `Ok(ReplaceOutcome { succeeded: false, .. })` with
/// structured code/HRESULT; `Err` is only for rejected inputs/non-Windows.
pub fn replace_file_with_backup(
    target: &Path,
    replacement: &Path,
    backup: &Path,
) -> Result<ReplaceOutcome, FsError> {
    imp::replace_file_with_backup(target, replacement, backup)
}

/// Thin rollback primitive: `MoveFileExW(backup, target,
/// MOVEFILE_REPLACE_EXISTING)` (without `MOVEFILE_COPY_ALLOWED`).
///
/// This validates nothing. The caller must already have verified that `backup`
/// is the original file (hash and, when recorded, identity) and that both
/// paths are inside the allowed boundary and on the same volume. It is exposed
/// separately from [`replace_file_with_backup`] so the Dart service can decide
/// rollback semantics from its journal.
pub fn move_replace_validated(backup: &Path, target: &Path) -> Result<(), FsError> {
    imp::move_replace_validated(backup, target)
}

#[cfg(windows)]
mod imp {
    use std::fs::OpenOptions;
    use std::os::windows::ffi::OsStrExt;
    use std::os::windows::fs::OpenOptionsExt;
    use std::os::windows::io::AsRawHandle;
    use std::path::{Component, Path, Prefix};

    use windows::Win32::Foundation::{GetLastError, HANDLE};
    use windows::Win32::Storage::FileSystem::{
        FILE_ATTRIBUTE_DIRECTORY, FILE_ATTRIBUTE_REPARSE_POINT, FILE_FLAG_BACKUP_SEMANTICS,
        FILE_ID_INFO, FileIdInfo, GetDiskFreeSpaceExW, GetDriveTypeW, GetFileAttributesW,
        GetFileInformationByHandleEx, INVALID_FILE_ATTRIBUTES, MOVE_FILE_FLAGS,
        MOVEFILE_REPLACE_EXISTING, MoveFileExW, REPLACE_FILE_FLAGS, ReplaceFileW,
    };
    use windows::Win32::System::Com::CoTaskMemFree;
    use windows::Win32::UI::Shell::{FOLDERID_Music, KF_FLAG_DEFAULT, SHGetKnownFolderPath};
    use windows::core::PCWSTR;

    use super::{DirProbe, FileIdentity, FsError, MoveNoReplaceOutcome, ReplaceOutcome};

    // GetDriveTypeW return values. Defined here so this module does not need
    // the (large) Win32_System_WindowsProgramming feature just for these u32
    // constants; they are stable ABI values from winbase.h.
    const DRIVE_REMOVABLE: u32 = 2;
    const DRIVE_FIXED: u32 = 3;
    const DRIVE_REMOTE: u32 = 4;
    const DRIVE_CDROM: u32 = 5;
    const DRIVE_RAMDISK: u32 = 6;

    fn wide(path: &Path) -> Vec<u16> {
        path.as_os_str()
            .encode_wide()
            .chain(std::iter::once(0))
            .collect()
    }

    fn ensure_no_nul(path: &Path, operation: &str) -> Result<(), FsError> {
        if path.as_os_str().encode_wide().any(|unit| unit == 0) {
            Err(FsError::invalid_input(operation, path))
        } else {
            Ok(())
        }
    }

    fn win32_code(error: &windows::core::Error) -> u32 {
        (error.code().0 as u32) & 0xFFFF
    }

    fn error_from_win32(operation: &str, path: &Path, error: &windows::core::Error) -> FsError {
        FsError::with_code(
            operation,
            path,
            win32_code(error),
            Some(format!("0x{:08X}", error.code().0 as u32)),
        )
    }

    fn file_attributes(path: &Path, operation: &str) -> Result<u32, FsError> {
        ensure_no_nul(path, operation)?;
        let path_wide = wide(path);
        // GetFileAttributesW and GetLastError must not be separated by other
        // calls that could overwrite the thread's last-error value.
        let attributes = unsafe { GetFileAttributesW(PCWSTR(path_wide.as_ptr())) };
        if attributes == INVALID_FILE_ATTRIBUTES {
            let code = unsafe { GetLastError() }.0;
            Err(FsError::from_code(operation, path, code))
        } else {
            Ok(attributes)
        }
    }

    fn free_space(path: &Path, operation: &str) -> Result<u64, FsError> {
        ensure_no_nul(path, operation)?;
        let path_wide = wide(path);
        let mut available = 0u64;
        unsafe {
            GetDiskFreeSpaceExW(PCWSTR(path_wide.as_ptr()), Some(&mut available), None, None)
        }
        .map_err(|error| error_from_win32(operation, path, &error))?;
        Ok(available)
    }

    /// Removes the verbatim prefix only when the result is still a normal,
    /// valid Win32 path. `\\?\Volume{GUID}` and other verbatim-only paths keep
    /// the prefix; UNC verbatim paths become ordinary `\\server\share` paths.
    fn normalized_display_path(raw: &str) -> String {
        if let Some(rest) = raw.strip_prefix("\\\\?\\UNC\\") {
            format!("\\\\{rest}")
        } else if let Some(rest) = raw.strip_prefix("\\\\?\\") {
            let bytes = rest.as_bytes();
            let looks_like_drive = bytes.len() >= 3
                && bytes[0].is_ascii_alphabetic()
                && bytes[1] == b':'
                && bytes[2] == b'\\';
            if looks_like_drive {
                rest.to_string()
            } else {
                raw.to_string()
            }
        } else {
            raw.to_string()
        }
    }

    fn drive_root(path: &Path) -> Option<String> {
        match path.components().next()? {
            Component::Prefix(prefix) => match prefix.kind() {
                Prefix::Disk(letter) | Prefix::VerbatimDisk(letter) => {
                    Some(format!("{}:\\", letter as char))
                }
                Prefix::UNC(server, share) | Prefix::VerbatimUNC(server, share) => Some(format!(
                    "\\\\{}\\{}",
                    server.to_string_lossy(),
                    share.to_string_lossy()
                )),
                _ => None,
            },
            _ => None,
        }
    }

    fn drive_kind(canonical: &Path) -> String {
        let Some(root) = drive_root(canonical) else {
            return "unknown".to_string();
        };
        let root_wide: Vec<u16> = root.encode_utf16().chain(std::iter::once(0)).collect();
        let value = unsafe { GetDriveTypeW(PCWSTR(root_wide.as_ptr())) };
        match value {
            DRIVE_REMOVABLE => "removable",
            DRIVE_FIXED => "fixed",
            DRIVE_REMOTE => "remote",
            DRIVE_CDROM => "cdrom",
            DRIVE_RAMDISK => "ramdisk",
            // DRIVE_UNKNOWN (0) and DRIVE_NO_ROOT_DIR (1) both map to
            // "unknown"; the input directory itself was already confirmed to
            // exist.
            _ => "unknown",
        }
        .to_string()
    }

    pub(super) fn file_identity(path: &Path) -> Result<FileIdentity, FsError> {
        ensure_no_nul(path, "file_identity")?;
        // FILE_FLAG_BACKUP_SEMANTICS lets the same primitive read directory
        // identities as well as file identities.
        let file = OpenOptions::new()
            .read(true)
            .custom_flags(FILE_FLAG_BACKUP_SEMANTICS.0)
            .open(path)
            .map_err(|error| FsError::from_io("file_identity", path, &error))?;
        let handle = HANDLE(file.as_raw_handle());
        let mut info = FILE_ID_INFO::default();
        let size = std::mem::size_of::<FILE_ID_INFO>() as u32;
        unsafe {
            GetFileInformationByHandleEx(
                handle,
                FileIdInfo,
                (&mut info as *mut FILE_ID_INFO).cast(),
                size,
            )
        }
        .map_err(|error| error_from_win32("file_identity", path, &error))?;
        let volume_serial = info.VolumeSerialNumber;
        Ok(FileIdentity {
            volume_serial,
            volume_serial_hex: format!("{volume_serial:016x}"),
            file_id_hex: crate::hash::hex_encode(&info.FileId.Identifier),
        })
    }

    pub(super) fn probe_directory(path: &Path) -> Result<DirProbe, FsError> {
        let attributes = file_attributes(path, "probe_directory")?;
        if attributes & FILE_ATTRIBUTE_DIRECTORY.0 == 0 {
            return Err(FsError::from_code("probe_directory", path, 267));
        }
        let canonical = std::fs::canonicalize(path)
            .map_err(|error| FsError::from_io("probe_directory", path, &error))?;
        let canonical_display = normalized_display_path(&canonical.to_string_lossy());
        let available = free_space(path, "probe_directory")?;
        Ok(DirProbe {
            canonical_path: canonical_display,
            drive_kind: drive_kind(&canonical),
            free_bytes: available,
            is_reparse_point: attributes & FILE_ATTRIBUTE_REPARSE_POINT.0 != 0,
        })
    }

    pub(super) fn free_bytes(path: &Path) -> Result<u64, FsError> {
        let _ = file_attributes(path, "free_bytes")?;
        free_space(path, "free_bytes")
    }

    pub(super) fn known_music_directory() -> Option<String> {
        if let Ok(pointer) = unsafe { SHGetKnownFolderPath(&FOLDERID_Music, KF_FLAG_DEFAULT, None) }
        {
            let text = if pointer.is_null() {
                None
            } else {
                unsafe { pointer.to_string().ok() }
            };
            // SHGetKnownFolderPath allocates with CoTaskMemAlloc; always free
            // the buffer, including when UTF-16 conversion failed.
            unsafe {
                CoTaskMemFree(Some(pointer.0 as *const core::ffi::c_void));
            }
            if let Some(text) = text.filter(|value| !value.trim().is_empty()) {
                return Some(normalized_display_path(&text));
            }
        }
        let profile = std::env::var_os("USERPROFILE")?;
        if profile.is_empty() {
            return None;
        }
        let mut fallback = std::path::PathBuf::from(profile);
        fallback.push("Music");
        Some(normalized_display_path(&fallback.to_string_lossy()))
    }

    pub(super) fn move_no_replace(src: &Path, dst: &Path) -> Result<MoveNoReplaceOutcome, FsError> {
        ensure_no_nul(src, "move_no_replace")?;
        ensure_no_nul(dst, "move_no_replace")?;
        let src_wide = wide(src);
        let dst_wide = wide(dst);
        match unsafe {
            MoveFileExW(
                PCWSTR(src_wide.as_ptr()),
                PCWSTR(dst_wide.as_ptr()),
                MOVE_FILE_FLAGS(0),
            )
        } {
            Ok(()) => Ok(MoveNoReplaceOutcome::Moved),
            Err(error) => Ok(move_outcome(win32_code(&error))),
        }
    }

    fn move_outcome(code: u32) -> MoveNoReplaceOutcome {
        match code {
            // ERROR_ALREADY_EXISTS / ERROR_FILE_EXISTS
            183 | 80 => MoveNoReplaceOutcome::AlreadyExists,
            // ERROR_NOT_SAME_DEVICE
            17 => MoveNoReplaceOutcome::CrossVolume,
            // ERROR_ACCESS_DENIED / ERROR_WRITE_PROTECT /
            // ERROR_SHARING_VIOLATION / ERROR_LOCK_VIOLATION
            5 | 19 | 32 | 33 => MoveNoReplaceOutcome::Denied,
            other => MoveNoReplaceOutcome::Failed { win32_code: other },
        }
    }

    pub(super) fn replace_file_with_backup(
        target: &Path,
        replacement: &Path,
        backup: &Path,
    ) -> Result<ReplaceOutcome, FsError> {
        ensure_no_nul(target, "replace_file_with_backup")?;
        ensure_no_nul(replacement, "replace_file_with_backup")?;
        ensure_no_nul(backup, "replace_file_with_backup")?;
        let target_wide = wide(target);
        let replacement_wide = wide(replacement);
        let backup_wide = wide(backup);
        match unsafe {
            ReplaceFileW(
                PCWSTR(target_wide.as_ptr()),
                PCWSTR(replacement_wide.as_ptr()),
                PCWSTR(backup_wide.as_ptr()),
                REPLACE_FILE_FLAGS(0),
                None,
                None,
            )
        } {
            Ok(()) => Ok(ReplaceOutcome::success()),
            Err(error) => Ok(ReplaceOutcome::failure(
                win32_code(&error),
                format!("0x{:08X}", error.code().0 as u32),
            )),
        }
    }

    pub(super) fn move_replace_validated(backup: &Path, target: &Path) -> Result<(), FsError> {
        ensure_no_nul(backup, "move_replace_validated")?;
        ensure_no_nul(target, "move_replace_validated")?;
        let backup_wide = wide(backup);
        let target_wide = wide(target);
        unsafe {
            MoveFileExW(
                PCWSTR(backup_wide.as_ptr()),
                PCWSTR(target_wide.as_ptr()),
                MOVEFILE_REPLACE_EXISTING,
            )
        }
        .map_err(|error| error_from_win32("move_replace_validated", target, &error))
    }
}

#[cfg(not(windows))]
mod imp {
    use std::path::Path;

    use super::{DirProbe, FileIdentity, FsError, MoveNoReplaceOutcome, ReplaceOutcome};

    pub(super) fn file_identity(_path: &Path) -> Result<FileIdentity, FsError> {
        Err(FsError::unsupported("file_identity"))
    }

    pub(super) fn probe_directory(_path: &Path) -> Result<DirProbe, FsError> {
        Err(FsError::unsupported("probe_directory"))
    }

    pub(super) fn free_bytes(_path: &Path) -> Result<u64, FsError> {
        Err(FsError::unsupported("free_bytes"))
    }

    pub(super) fn known_music_directory() -> Option<String> {
        None
    }

    pub(super) fn move_no_replace(
        _src: &Path,
        _dst: &Path,
    ) -> Result<MoveNoReplaceOutcome, FsError> {
        Err(FsError::unsupported("move_no_replace"))
    }

    pub(super) fn replace_file_with_backup(
        _target: &Path,
        _replacement: &Path,
        _backup: &Path,
    ) -> Result<ReplaceOutcome, FsError> {
        Err(FsError::unsupported("replace_file_with_backup"))
    }

    pub(super) fn move_replace_validated(_backup: &Path, _target: &Path) -> Result<(), FsError> {
        Err(FsError::unsupported("move_replace_validated"))
    }
}

#[cfg(all(test, windows))]
mod tests {
    use super::*;
    use std::fs::{self, OpenOptions};
    use std::os::windows::ffi::OsStrExt;
    use std::os::windows::fs::OpenOptionsExt;
    use std::path::{Path, PathBuf};
    use std::process::{Command, Stdio};
    use std::sync::atomic::{AtomicU64, Ordering};

    use windows::Win32::Storage::FileSystem::{
        FILE_ATTRIBUTE_NORMAL, FILE_ATTRIBUTE_READONLY, FILE_FLAGS_AND_ATTRIBUTES,
        SetFileAttributesW,
    };
    use windows::Win32::System::Com::CoTaskMemFree;
    use windows::Win32::UI::Shell::{FOLDERID_Music, KF_FLAG_DEFAULT, SHGetKnownFolderPath};
    use windows::core::PCWSTR;

    static NEXT_ID: AtomicU64 = AtomicU64::new(0);

    /// Test temp base lives on D: when available (the workspace is on E:);
    /// override with PM_PC9B_TEST_TMP. Falls back to std temp_dir elsewhere.
    fn test_base() -> PathBuf {
        if let Some(value) = std::env::var_os("PM_PC9B_TEST_TMP") {
            if !value.is_empty() {
                return PathBuf::from(value);
            }
        }
        let preferred = PathBuf::from(r"D:\toolchains\cache\pm9b-test-tmp");
        if Path::new(r"D:\").is_dir() && fs::create_dir_all(&preferred).is_ok() {
            return preferred;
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
            let path = base.join(format!("pm9b_fs_{}_{}_{}", std::process::id(), tag, id));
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

    fn fixtures_dir() -> PathBuf {
        PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("fixtures")
            .join("audio")
    }

    /// Sets or clears the Win32 read-only attribute (the Windows test host
    /// should not rely on std's cross-platform Permissions for this).
    fn set_readonly_attribute(path: &Path, readonly: bool) {
        let wide: Vec<u16> = path
            .as_os_str()
            .encode_wide()
            .chain(std::iter::once(0))
            .collect();
        let attributes = if readonly {
            FILE_ATTRIBUTE_READONLY
        } else {
            FILE_ATTRIBUTE_NORMAL
        };
        unsafe {
            SetFileAttributesW(
                PCWSTR(wide.as_ptr()),
                FILE_FLAGS_AND_ATTRIBUTES(attributes.0),
            )
        }
        .expect("set test file attributes");
    }

    #[test]
    fn file_identity_is_stable_128_bit_and_reports_volume() {
        let tmp = TempDir::new("identity");
        let first = tmp.write("first.bin", b"first payload");
        let second = tmp.write("second.bin", b"second payload");

        let first_id = file_identity(&first).expect("identity first");
        let first_again = file_identity(&first).expect("identity first again");
        let second_id = file_identity(&second).expect("identity second");
        assert_eq!(first_id, first_again, "identity must be stable");
        assert_eq!(first_id.file_id_hex.len(), FILE_ID_HEX_LEN);
        assert_eq!(first_id.volume_serial_hex.len(), VOLUME_SERIAL_HEX_LEN);
        assert!(
            first_id
                .file_id_hex
                .bytes()
                .all(|byte| byte.is_ascii_hexdigit())
        );
        assert!(
            first_id
                .volume_serial_hex
                .bytes()
                .all(|byte| byte.is_ascii_hexdigit())
        );
        assert_eq!(
            first_id.file_id_hex,
            first_id.file_id_hex.to_ascii_lowercase()
        );
        assert_eq!(
            first_id.volume_serial_hex,
            format!("{:016x}", first_id.volume_serial)
        );
        assert_eq!(
            first_id.volume_serial, second_id.volume_serial,
            "same directory must report the same volume"
        );
        assert_ne!(
            first_id.file_id_hex, second_id.file_id_hex,
            "distinct files must have distinct 128-bit ids"
        );
        assert!(same_volume(&first, &second).expect("compare volumes"));

        // The same primitive opens directories for identity.
        let directory_id = file_identity(tmp.path()).expect("identity directory");
        assert_eq!(directory_id.volume_serial, first_id.volume_serial);

        // fs_ops reuses the shared streaming SHA-256 (known fixture hash).
        let fixture = fixtures_dir().join("tone_44100_stereo.flac");
        let fixture_bytes = fs::read(&fixture).expect("read FLAC fixture");
        let copy = tmp.write("hash-copy.flac", &fixture_bytes);
        let digest = crate::hash::sha256_file(&copy).expect("hash fixture copy");
        assert_eq!(
            crate::hash::hex_encode(&digest),
            "ca2def8721f9499f286813fa9732579d46dbbcdd60d53ba5ad0a1e440252aedf"
        );
    }

    #[test]
    fn probe_directory_reports_canonical_path_fixed_volume_and_free_space() {
        let tmp = TempDir::new("probe");
        let probe = probe_directory(tmp.path()).expect("probe directory");
        assert_eq!(probe.drive_kind, "fixed");
        assert!(probe.free_bytes > 0);
        assert!(!probe.is_reparse_point);
        assert!(!probe.canonical_path.starts_with("\\\\?\\"));
        assert!(Path::new(&probe.canonical_path).is_absolute());

        let canonical = fs::canonicalize(tmp.path()).expect("canonicalize test dir");
        let canonical_text = canonical.to_string_lossy();
        let expected = canonical_text
            .strip_prefix("\\\\?\\")
            .unwrap_or(&canonical_text);
        assert!(
            probe.canonical_path.eq_ignore_ascii_case(expected),
            "{} != {}",
            probe.canonical_path,
            expected
        );
        assert!(free_bytes(tmp.path()).expect("free bytes") > 0);

        // A regular file is not a directory: explicit NotDirectory (267).
        let file = tmp.write("not-a-directory.mp3", b"not audio");
        let error = probe_directory(&file).unwrap_err();
        assert_eq!(error.kind, FsErrorKind::NotDirectory);
        assert_eq!(error.win32_code, Some(267));
        assert!(error.message.contains("not-a-directory.mp3"));

        // Missing directories and free_bytes errors are safe (no parent path).
        let secret = tmp
            .path()
            .join("secret_dir_should_not_appear")
            .join("missing-dir");
        let parent = tmp
            .path()
            .join("secret_dir_should_not_appear")
            .to_string_lossy()
            .into_owned();
        let error = probe_directory(&secret).unwrap_err();
        assert_eq!(error.kind, FsErrorKind::NotFound);
        assert!(matches!(error.win32_code, Some(2 | 3)), "{error:?}");
        assert!(error.message.contains("missing-dir"));
        assert!(!error.message.contains(&parent));
        assert!(!error.to_string().contains(&parent));

        let error = free_bytes(&secret).unwrap_err();
        assert_eq!(error.kind, FsErrorKind::NotFound);
        assert!(!error.message.contains(&parent));
    }

    #[test]
    fn move_no_replace_moves_without_overwriting_and_preserves_identity() {
        let tmp = TempDir::new("move");
        let source = tmp.write("incoming.part", b"payload A");
        let destination = tmp.path().join("final.flac");
        let before = file_identity(&source).expect("identity before move");
        let outcome = move_no_replace(&source, &destination).expect("same-volume move");
        assert_eq!(outcome, MoveNoReplaceOutcome::Moved);
        assert!(!source.exists());
        assert_eq!(
            fs::read(&destination).expect("read moved file"),
            b"payload A"
        );
        let after = file_identity(&destination).expect("identity after move");
        assert_eq!(before.file_id_hex, after.file_id_hex);
        assert_eq!(before.volume_serial, after.volume_serial);

        // An existing destination is never replaced; both files stay intact.
        let source2 = tmp.write("incoming2.part", b"payload B");
        let destination2 = tmp.write("existing.flac", b"payload C");
        let destination2_id = file_identity(&destination2).expect("destination identity");
        let outcome = move_no_replace(&source2, &destination2).expect("existing destination");
        assert_eq!(outcome, MoveNoReplaceOutcome::AlreadyExists);
        assert!(source2.exists());
        assert_eq!(fs::read(&source2).expect("source intact"), b"payload B");
        assert_eq!(
            fs::read(&destination2).expect("destination intact"),
            b"payload C"
        );
        assert_eq!(
            file_identity(&destination2).expect("destination identity after"),
            destination2_id
        );

        // A missing source is an explicit Failed outcome, never a panic.
        let ghost = tmp.path().join("ghost.part");
        let fresh = tmp.path().join("fresh.flac");
        let outcome = move_no_replace(&ghost, &fresh).expect("missing source outcome");
        assert!(
            matches!(outcome, MoveNoReplaceOutcome::Failed { win32_code: 2 | 3 }),
            "{outcome:?}"
        );
        assert!(!fresh.exists());
    }

    #[test]
    fn cross_volume_move_no_replace_is_reported_and_never_copies() {
        let tmp = TempDir::new("cross-volume-source");
        let source = tmp.write("upload.part", b"cross volume payload");
        let same_file = tmp.write("same-volume.bin", b"same volume");
        assert!(same_volume(&source, &same_file).expect("same-volume comparison"));
        let source_volume = file_identity(tmp.path())
            .expect("source volume identity")
            .volume_serial;

        let candidates: Vec<PathBuf> = match std::env::var_os("PM_PC9B_OTHER_VOLUME") {
            Some(value) if !value.is_empty() => vec![PathBuf::from(value)],
            _ => ["E:\\", "F:\\", "C:\\", "D:\\"]
                .iter()
                .map(PathBuf::from)
                .collect(),
        };
        let mut other: Option<TempDir> = None;
        let mut skipped: Vec<String> = Vec::new();
        for root in candidates {
            if !root.is_dir() {
                continue;
            }
            let id = NEXT_ID.fetch_add(1, Ordering::Relaxed);
            let path = root.join(format!("pm9b_fs_cross_{}_{}", std::process::id(), id));
            let _ = fs::remove_dir_all(&path);
            if let Err(error) = fs::create_dir_all(&path) {
                skipped.push(format!(
                    "root {} create failed ({:?})",
                    root.display(),
                    error.raw_os_error()
                ));
                continue;
            }
            let guard = TempDir { path };
            match file_identity(guard.path()) {
                Ok(identity) if identity.volume_serial != source_volume => {
                    other = Some(guard);
                    break;
                }
                Ok(_) => skipped.push(format!("root {} is the source volume", root.display())),
                Err(error) => skipped.push(format!(
                    "root {} identity failed ({})",
                    root.display(),
                    error.message
                )),
            }
        }
        let Some(other) = other else {
            // Explicitly report not_executed instead of a silent pass.
            eprintln!(
                "PC9B_CROSS_VOLUME=not_executed (no distinct writable volume: {})",
                skipped.join("; ")
            );
            return;
        };
        let target_volume = file_identity(other.path())
            .expect("target volume identity")
            .volume_serial;
        eprintln!(
            "PC9B_CROSS_VOLUME=executed source_volume={source_volume:016x} target_volume={target_volume:016x}"
        );
        assert!(
            !same_volume(&source, other.path()).expect("distinct-volume comparison"),
            "cross-volume fixture roots unexpectedly share a volume"
        );

        let destination = other.path().join("final.flac");
        let outcome = move_no_replace(&source, &destination).expect("cross-volume move");
        assert_eq!(outcome, MoveNoReplaceOutcome::CrossVolume);
        assert!(source.exists());
        assert_eq!(
            fs::read(&source).expect("source intact after cross-volume move"),
            b"cross volume payload"
        );
        assert!(!destination.exists());
    }

    #[test]
    fn replace_file_with_backup_succeeds_and_keeps_old_target_as_backup() {
        let tmp = TempDir::new("replace-ok");
        let target = tmp.write("song.flac", b"original audio bytes");
        let replacement = tmp.write("song.flac.tmp", b"replacement audio bytes");
        let backup = tmp.path().join("song.flac.bak");
        let original_id = file_identity(&target).expect("original identity");
        let replacement_id = file_identity(&replacement).expect("replacement identity");

        let outcome =
            replace_file_with_backup(&target, &replacement, &backup).expect("replace succeeds");
        assert!(outcome.succeeded, "{outcome:?}");
        assert_eq!(outcome.win32_code, None);
        assert_eq!(outcome.hresult, None);
        assert_eq!(
            fs::read(&target).expect("read target"),
            b"replacement audio bytes"
        );
        assert_eq!(
            fs::read(&backup).expect("read backup"),
            b"original audio bytes"
        );
        assert!(!replacement.exists(), "replacement is consumed");

        let target_id = file_identity(&target).expect("target identity");
        let backup_id = file_identity(&backup).expect("backup identity");
        assert_eq!(target_id.file_id_hex, replacement_id.file_id_hex);
        assert_eq!(backup_id.file_id_hex, original_id.file_id_hex);
    }

    #[test]
    fn replace_file_with_backup_reports_missing_target() {
        let tmp = TempDir::new("replace-missing");
        let target = tmp.path().join("missing-target.flac");
        let replacement = tmp.write("replacement.tmp", b"replacement bytes");
        let backup = tmp.path().join("backup.bak");

        let outcome = replace_file_with_backup(&target, &replacement, &backup)
            .expect("ReplaceFileW failure is a structured outcome");
        assert!(!outcome.succeeded, "{outcome:?}");
        assert_eq!(outcome.win32_code, Some(2), "{outcome:?}");
        assert_eq!(outcome.hresult.as_deref(), Some("0x80070002"));
        assert!(!target.exists());
        assert!(replacement.exists());
        assert_eq!(
            fs::read(&replacement).expect("replacement intact"),
            b"replacement bytes"
        );
        assert!(!backup.exists());
    }

    #[test]
    fn replace_file_with_backup_reports_locked_target_without_modifying_files() {
        let tmp = TempDir::new("replace-locked");
        let target = tmp.write("song.flac", b"original bytes");
        let replacement = tmp.write("song.flac.tmp", b"new bytes");
        let backup = tmp.path().join("song.flac.bak");
        let original_id = file_identity(&target).expect("original identity");
        // FILE_SHARE_READ only: no write/delete sharing, so ReplaceFileW fails.
        let lock = OpenOptions::new()
            .read(true)
            .share_mode(0x0000_0001)
            .open(&target)
            .expect("hold target with read-only sharing");

        let outcome = replace_file_with_backup(&target, &replacement, &backup)
            .expect("locked target is a structured outcome");
        assert!(!outcome.succeeded, "{outcome:?}");
        assert_eq!(outcome.win32_code, Some(32), "{outcome:?}");
        assert_eq!(outcome.hresult.as_deref(), Some("0x80070020"));
        assert_eq!(fs::read(&target).expect("target intact"), b"original bytes");
        assert_eq!(
            fs::read(&replacement).expect("replacement intact"),
            b"new bytes"
        );
        assert!(!backup.exists());
        drop(lock);
        assert_eq!(
            file_identity(&target).expect("target identity"),
            original_id
        );
    }

    #[test]
    fn replace_file_with_backup_reports_readonly_target() {
        let tmp = TempDir::new("replace-readonly");
        let target = tmp.write("song.flac", b"original bytes");
        let replacement = tmp.write("song.flac.tmp", b"new bytes");
        let backup = tmp.path().join("song.flac.bak");
        let original_id = file_identity(&target).expect("original identity");
        set_readonly_attribute(&target, true);

        let outcome = replace_file_with_backup(&target, &replacement, &backup)
            .expect("readonly target is a structured outcome");
        set_readonly_attribute(&target, false);

        assert!(!outcome.succeeded, "{outcome:?}");
        assert_eq!(outcome.win32_code, Some(5), "{outcome:?}");
        assert_eq!(outcome.hresult.as_deref(), Some("0x80070005"));
        assert_eq!(fs::read(&target).expect("target intact"), b"original bytes");
        assert_eq!(
            fs::read(&replacement).expect("replacement intact"),
            b"new bytes"
        );
        assert!(!backup.exists());
        assert_eq!(file_identity(&target).expect("identity"), original_id);
    }

    #[test]
    fn move_replace_validated_restores_backup_and_reports_safe_errors() {
        let tmp = TempDir::new("move-replace");
        let backup = tmp.write("song.flac.bak", b"original bytes");
        let target = tmp.write("song.flac", b"new bytes");
        let backup_id = file_identity(&backup).expect("backup identity");

        move_replace_validated(&backup, &target).expect("replace with rollback backup");
        assert!(!backup.exists());
        assert_eq!(
            fs::read(&target).expect("restored target"),
            b"original bytes"
        );
        let target_id = file_identity(&target).expect("target identity");
        assert_eq!(target_id.file_id_hex, backup_id.file_id_hex);

        // Missing source -> structured error, only the destination base name.
        let missing = tmp.path().join("does-not-exist.bak");
        let error = move_replace_validated(&missing, &target).unwrap_err();
        assert_eq!(error.kind, FsErrorKind::NotFound);
        assert_eq!(error.win32_code, Some(2), "{error:?}");
        assert_eq!(error.hresult.as_deref(), Some("0x80070002"));
        assert!(error.message.contains("song.flac"));
        assert!(!error.message.contains("does-not-exist.bak"));
        assert!(
            !error
                .message
                .contains(&tmp.path().to_string_lossy().into_owned())
        );
        assert_eq!(
            fs::read(&target).expect("target still intact"),
            b"original bytes"
        );
    }

    #[test]
    fn known_music_directory_is_absolute_and_matches_the_shell_folder() {
        let directory = known_music_directory().expect("a Windows music directory");
        assert!(!directory.trim().is_empty());
        assert!(Path::new(&directory).is_absolute());
        assert!(!directory.starts_with("\\\\?\\"));
        assert_eq!(
            known_music_directory().as_deref(),
            Some(directory.as_str()),
            "repeated calls must be stable"
        );

        if let Ok(pointer) = unsafe { SHGetKnownFolderPath(&FOLDERID_Music, KF_FLAG_DEFAULT, None) }
        {
            let expected = if pointer.is_null() {
                None
            } else {
                unsafe { pointer.to_string().ok() }
            };
            unsafe {
                CoTaskMemFree(Some(pointer.0 as *const core::ffi::c_void));
            }
            if let Some(expected) = expected.filter(|value| !value.trim().is_empty()) {
                let expected = expected.strip_prefix("\\\\?\\").unwrap_or(&expected);
                assert_eq!(directory, expected);
                return;
            }
        }
        let profile = std::env::var("USERPROFILE").expect("USERPROFILE for the fallback path");
        assert_eq!(
            directory,
            Path::new(&profile).join("Music").to_string_lossy()
        );
    }

    #[test]
    fn probe_directory_marks_a_junction_as_reparse_point() {
        let tmp = TempDir::new("junction");
        let target = tmp.path().join("junction-target");
        fs::create_dir_all(&target).expect("create junction target");
        let link = tmp.path().join("junction-link");
        let status = Command::new("cmd")
            .args([
                "/C",
                "mklink",
                "/J",
                &link.to_string_lossy(),
                &target.to_string_lossy(),
            ])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        let created = matches!(status, Ok(value) if value.success());
        if !created {
            // Junctions normally need no privilege; if the host refuses, say so
            // explicitly instead of silently treating the field as verified.
            eprintln!("PC9B_REPARSE=not_executed (mklink /J failed)");
            return;
        }

        let probe = probe_directory(&link).expect("probe junction");
        assert!(probe.is_reparse_point, "{probe:?}");
        assert_eq!(probe.drive_kind, "fixed");
        assert!(probe.free_bytes > 0);
        let canonical_target = fs::canonicalize(&target).expect("canonicalize junction target");
        let canonical_target = canonical_target.to_string_lossy();
        let expected = canonical_target
            .strip_prefix("\\\\?\\")
            .unwrap_or(&canonical_target);
        assert!(
            probe.canonical_path.eq_ignore_ascii_case(expected),
            "{} != {}",
            probe.canonical_path,
            expected
        );

        // Remove the junction itself before TempDir removes the parent; the
        // target directory must survive until TempDir's Drop.
        fs::remove_dir(&link).expect("remove junction");
        assert!(target.is_dir());
    }
}
