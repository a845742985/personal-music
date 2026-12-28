//! S2-03 isolated writeback / file-identity probe for Windows (spike code).
//!
//! This binary is deliberately self-contained: it does not call into the `pm_audio`
//! library, never touches the user library or database, and only writes generated
//! copies under the `--dir` supplied on the command line. See README.md (S2-03
//! section) for the JSON contract and the recovery table.
//!
//! Subcommands:
//!   run --dir <dir> [--crash none|after-replace-before-db|after-db-before-cleanup]
//!   recover --dir <dir>
//!   rename-tests --dir <dir> [--other-volume <dir>]
//!   replace-failure-tests --dir <dir> [--other-volume <dir>]
//!   identity --path <file>
//!
//! Every invocation prints exactly one JSON document on stdout. Exit code 0 means
//! the command ran (and, for recover, produced a non-`recovery_failed` outcome);
//! exit code 1 means a command-level error or a `recovery_failed` outcome. The
//! `--crash` child modes abort the process on purpose (see `emit_and_abort`).

use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::os::windows::ffi::OsStrExt;
use std::os::windows::fs::OpenOptionsExt;
use std::os::windows::io::AsRawHandle;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

use serde_json::{Value, json};
use windows::Win32::Foundation::HANDLE;
use windows::Win32::Storage::FileSystem::{
    FILE_ID_INFO, FileIdInfo, GetFileInformationByHandleEx, MOVE_FILE_FLAGS,
    MOVEFILE_REPLACE_EXISTING, MoveFileExW, REPLACE_FILE_FLAGS, ReplaceFileW,
};
use windows::core::PCWSTR;

const PROBE_NAME: &str = "pm-writeback-probe";
const JOURNAL_SCHEMA_VERSION: u64 = 1;
const TRACK_ID: &str = "track-s2-03-probe";
const ORIGINAL_TITLE: &str = "S2-03 Original Title";
const NEW_TITLE: &str = "S2-03 New Title";
const ORIGINAL_METADATA_VERSION: u64 = 1;
const NEW_METADATA_VERSION: u64 = ORIGINAL_METADATA_VERSION + 1;
const ORIGINAL_CONTENT: &str =
    "pm-s2-03 original audio payload | track=track-s2-03-probe | metadata_version=1\n";
const NEW_CONTENT: &str = "pm-s2-03 replacement audio payload | track=track-s2-03-probe | metadata_version=2 | title=S2-03 New Title\n";
const TARGET_FILE: &str = "probe-track.flac";
const TEMP_SUFFIX: &str = ".tmp";
const BACKUP_SUFFIX: &str = ".bak";
const JOURNAL_FILE: &str = "writeback.journal.json";
const DB_FILE: &str = "probe-library.db.json";

const STATE_REPLACING: &str = "replacing";
const STATE_FINALIZING: &str = "finalizing";
const STATE_COMPLETED: &str = "completed";
const STATE_ROLLED_BACK: &str = "rolled_back";
const STATE_FAILED: &str = "failed";

const SCANNER_EXCLUSION_NOTE: &str = "Writeback temp/backup files are <target>.tmp and <target>.bak (suffixes .tmp/.bak, never audio extensions). The real staging directory is .personal-music-incoming and its scanner exclusion is S4 work, NOT implemented in this S2-03 probe; the same-volume rename test uses a plain incoming/ fixture folder and MoveFileExW with flags 0.";

const USAGE: &str = "pm-writeback-probe run --dir <dir> [--crash none|after-replace-before-db|after-db-before-cleanup] | recover --dir <dir> | rename-tests --dir <dir> [--other-volume <dir>] | replace-failure-tests --dir <dir> [--other-volume <dir>] | identity --path <file>";

// ---------------------------------------------------------------------------
// Errors, Win32 call outcomes and small helpers
// ---------------------------------------------------------------------------

#[derive(Debug, Clone)]
struct Fail {
    message: String,
    win32_code: Option<u32>,
    hresult: Option<String>,
}

impl Fail {
    fn new(message: impl Into<String>) -> Self {
        Self {
            message: message.into(),
            win32_code: None,
            hresult: None,
        }
    }

    fn from_io(context: &str, error: &std::io::Error) -> Self {
        Self {
            message: format!("{context}: {error}"),
            win32_code: error.raw_os_error().map(|code| code as u32),
            hresult: None,
        }
    }

    fn from_win32(context: &str, error: &windows::core::Error) -> Self {
        Self {
            message: format!("{context}: {error}"),
            win32_code: Some(win32_code_of(error)),
            hresult: Some(format!("0x{:08X}", error.code().0 as u32)),
        }
    }

    fn to_json(&self) -> Value {
        json!({
            "message": self.message,
            "win32_code": self.win32_code,
            "win32_code_name": self.win32_code.map(win32_code_name),
            "hresult": self.hresult,
        })
    }
}

type ProbeResult<T> = Result<T, Fail>;

fn win32_code_of(error: &windows::core::Error) -> u32 {
    (error.code().0 as u32) & 0xFFFF
}

fn win32_code_name(code: u32) -> &'static str {
    match code {
        0 => "ERROR_SUCCESS",
        2 => "ERROR_FILE_NOT_FOUND",
        3 => "ERROR_PATH_NOT_FOUND",
        5 => "ERROR_ACCESS_DENIED",
        17 => "ERROR_NOT_SAME_DEVICE",
        32 => "ERROR_SHARING_VIOLATION",
        33 => "ERROR_LOCK_VIOLATION",
        80 => "ERROR_FILE_EXISTS",
        123 => "ERROR_INVALID_NAME",
        183 => "ERROR_ALREADY_EXISTS",
        1175 => "ERROR_UNABLE_TO_REMOVE_REPLACED",
        1176 => "ERROR_UNABLE_TO_MOVE_REPLACEMENT",
        1177 => "ERROR_UNABLE_TO_MOVE_REPLACEMENT_2",
        _ => "UNKNOWN_CODE",
    }
}

/// Result of one Win32/std call whose failure is an observation, not a probe error.
#[derive(Debug, Clone)]
struct CallOutcome {
    ok: bool,
    win32_code: Option<u32>,
    hresult: Option<String>,
    message: Option<String>,
}

impl CallOutcome {
    fn ok() -> Self {
        Self {
            ok: true,
            win32_code: None,
            hresult: None,
            message: None,
        }
    }

    fn from_win32(result: windows::core::Result<()>) -> Self {
        match result {
            Ok(()) => Self::ok(),
            Err(error) => Self {
                ok: false,
                win32_code: Some(win32_code_of(&error)),
                hresult: Some(format!("0x{:08X}", error.code().0 as u32)),
                message: Some(error.message()),
            },
        }
    }

    fn from_io(result: std::io::Result<()>) -> Self {
        match result {
            Ok(()) => Self::ok(),
            Err(error) => Self {
                ok: false,
                win32_code: error.raw_os_error().map(|code| code as u32),
                hresult: None,
                message: Some(error.to_string()),
            },
        }
    }

    fn to_json(&self) -> Value {
        json!({
            "ok": self.ok,
            "win32_code": self.win32_code,
            "win32_code_name": self.win32_code.map(win32_code_name),
            "hresult": self.hresult,
            "message": self.message,
        })
    }
}

fn wide(path: &Path) -> Vec<u16> {
    path.as_os_str()
        .encode_wide()
        .chain(std::iter::once(0))
        .collect()
}

fn path_string(path: &Path) -> String {
    path.to_string_lossy().into_owned()
}

fn absolute_path(path: &Path) -> ProbeResult<PathBuf> {
    std::path::absolute(path).map_err(|error| {
        Fail::from_io(&format!("resolve absolute path {}", path.display()), &error)
    })
}

fn with_suffix(path: &Path, suffix: &str) -> PathBuf {
    let mut text = path.as_os_str().to_os_string();
    text.push(suffix);
    PathBuf::from(text)
}

fn is_terminal(state: &str) -> bool {
    matches!(state, STATE_COMPLETED | STATE_ROLLED_BACK | STATE_FAILED)
}

// ---------------------------------------------------------------------------
// Thin Win32 wrappers (ReplaceFileW, MoveFileExW, FILE_ID_INFO)
// ---------------------------------------------------------------------------

fn replace_file_w(
    target: &Path,
    replacement: &Path,
    backup: Option<&Path>,
) -> windows::core::Result<()> {
    let target_wide = wide(target);
    let replacement_wide = wide(replacement);
    let backup_wide = backup.map(wide);
    let backup_ptr = backup_wide
        .as_ref()
        .map_or(PCWSTR::null(), |value| PCWSTR(value.as_ptr()));
    // flags 0, lpExclude = None, lpReserved = None
    unsafe {
        ReplaceFileW(
            PCWSTR(target_wide.as_ptr()),
            PCWSTR(replacement_wide.as_ptr()),
            backup_ptr,
            REPLACE_FILE_FLAGS(0),
            None,
            None,
        )
    }
}

fn move_with_flags(from: &Path, to: &Path, flags: MOVE_FILE_FLAGS) -> windows::core::Result<()> {
    let from_wide = wide(from);
    let to_wide = wide(to);
    unsafe { MoveFileExW(PCWSTR(from_wide.as_ptr()), PCWSTR(to_wide.as_ptr()), flags) }
}

/// Non-overwriting move primitive: MoveFileExW without MOVEFILE_REPLACE_EXISTING and
/// without MOVEFILE_COPY_ALLOWED (flags = 0). An existing destination must fail.
fn move_no_replace(from: &Path, to: &Path) -> windows::core::Result<()> {
    move_with_flags(from, to, MOVE_FILE_FLAGS(0))
}

fn move_replace_existing(from: &Path, to: &Path) -> windows::core::Result<()> {
    move_with_flags(from, to, MOVEFILE_REPLACE_EXISTING)
}

// ---------------------------------------------------------------------------
// File identity: FILE_ID_INFO (volume serial + 128-bit FileId), never
// BY_HANDLE_FILE_INFORMATION.
// ---------------------------------------------------------------------------

#[derive(Clone, Debug, PartialEq, Eq)]
struct Identity {
    volume_serial_number: u64,
    file_id: [u8; 16],
}

impl Identity {
    fn from_parts(volume_serial_number: u64, file_id: [u8; 16]) -> Self {
        Self {
            volume_serial_number,
            file_id,
        }
    }

    fn file_id_hex(&self) -> String {
        hex_bytes(&self.file_id)
    }

    fn to_json(&self) -> Value {
        json!({
            "volume_serial_number": self.volume_serial_number,
            "volume_serial_hex": format!("0x{:016X}", self.volume_serial_number),
            "file_id_hex": self.file_id_hex(),
            // Raw FILE_ID_128.Identifier byte order; decimal is a display convenience only.
            "file_id_decimal": u128::from_be_bytes(self.file_id).to_string(),
            "source": "FILE_ID_INFO via GetFileInformationByHandleEx(FileIdInfo)",
        })
    }

    fn from_json(value: &Value) -> ProbeResult<Self> {
        let volume_serial_number = req_u64(value, "volume_serial_number")?;
        let file_id_hex = req_str(value, "file_id_hex")?;
        Ok(Self {
            volume_serial_number,
            file_id: parse_file_id_hex(file_id_hex)?,
        })
    }
}

fn parse_file_id_hex(text: &str) -> ProbeResult<[u8; 16]> {
    if !text.is_ascii() || text.len() != 32 {
        return Err(Fail::new(format!(
            "file_id_hex must be 32 ASCII hex chars, got {} chars",
            text.len()
        )));
    }
    let mut bytes = [0u8; 16];
    for (index, slot) in bytes.iter_mut().enumerate() {
        let pair = &text[index * 2..index * 2 + 2];
        *slot = u8::from_str_radix(pair, 16)
            .map_err(|_| Fail::new(format!("invalid hex pair `{pair}` in file_id_hex")))?;
    }
    Ok(bytes)
}

fn file_identity(path: &Path) -> ProbeResult<Identity> {
    let file = File::open(path).map_err(|error| {
        Fail::from_io(&format!("open {} for FILE_ID_INFO", path.display()), &error)
    })?;
    let handle = HANDLE(file.as_raw_handle());
    let mut info = FILE_ID_INFO::default();
    let size = u32::try_from(std::mem::size_of::<FILE_ID_INFO>())
        .map_err(|_| Fail::new("FILE_ID_INFO size does not fit in u32"))?;
    unsafe {
        GetFileInformationByHandleEx(
            handle,
            FileIdInfo,
            (&mut info as *mut FILE_ID_INFO).cast(),
            size,
        )
    }
    .map_err(|error| {
        Fail::from_win32(
            &format!(
                "GetFileInformationByHandleEx(FileIdInfo) for {}",
                path.display()
            ),
            &error,
        )
    })?;
    Ok(Identity::from_parts(
        info.VolumeSerialNumber,
        info.FileId.Identifier,
    ))
}

fn file_identity_opt(path: &Path) -> ProbeResult<Option<Identity>> {
    match fs::metadata(path) {
        Ok(_) => Ok(Some(file_identity(path)?)),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(error) => Err(Fail::from_io(
            &format!("metadata {}", path.display()),
            &error,
        )),
    }
}

fn identity_volume_serial(path: &Path) -> ProbeResult<u64> {
    Ok(file_identity(path)?.volume_serial_number)
}

// ---------------------------------------------------------------------------
// SHA-256 (self-contained: the sha2 crate is not available in the offline cache)
// ---------------------------------------------------------------------------

const SHA256_K: [u32; 64] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

const SHA256_H0: [u32; 8] = [
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
];

fn sha256(data: &[u8]) -> [u8; 32] {
    let bit_len = (data.len() as u64).wrapping_mul(8);
    let mut padded = Vec::with_capacity(data.len() + 72);
    padded.extend_from_slice(data);
    padded.push(0x80);
    while padded.len() % 64 != 56 {
        padded.push(0);
    }
    padded.extend_from_slice(&bit_len.to_be_bytes());

    let mut hash = SHA256_H0;
    for chunk in padded.chunks_exact(64) {
        let mut schedule = [0u32; 64];
        for (index, word) in chunk.chunks_exact(4).enumerate() {
            schedule[index] = u32::from_be_bytes([word[0], word[1], word[2], word[3]]);
        }
        for index in 16..64 {
            let w15 = schedule[index - 15];
            let w2 = schedule[index - 2];
            let s0 = w15.rotate_right(7) ^ w15.rotate_right(18) ^ (w15 >> 3);
            let s1 = w2.rotate_right(17) ^ w2.rotate_right(19) ^ (w2 >> 10);
            schedule[index] = schedule[index - 16]
                .wrapping_add(s0)
                .wrapping_add(schedule[index - 7])
                .wrapping_add(s1);
        }
        let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut h] = hash;
        for index in 0..64 {
            let s1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
            let choice = (e & f) ^ ((!e) & g);
            let temp1 = h
                .wrapping_add(s1)
                .wrapping_add(choice)
                .wrapping_add(SHA256_K[index])
                .wrapping_add(schedule[index]);
            let s0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
            let majority = (a & b) ^ (a & c) ^ (b & c);
            let temp2 = s0.wrapping_add(majority);
            h = g;
            g = f;
            f = e;
            e = d.wrapping_add(temp1);
            d = c;
            c = b;
            b = a;
            a = temp1.wrapping_add(temp2);
        }
        hash[0] = hash[0].wrapping_add(a);
        hash[1] = hash[1].wrapping_add(b);
        hash[2] = hash[2].wrapping_add(c);
        hash[3] = hash[3].wrapping_add(d);
        hash[4] = hash[4].wrapping_add(e);
        hash[5] = hash[5].wrapping_add(f);
        hash[6] = hash[6].wrapping_add(g);
        hash[7] = hash[7].wrapping_add(h);
    }
    let mut output = [0u8; 32];
    for (index, word) in hash.iter().enumerate() {
        output[index * 4..index * 4 + 4].copy_from_slice(&word.to_be_bytes());
    }
    output
}

fn hex_bytes(bytes: &[u8]) -> String {
    let mut text = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        use std::fmt::Write as _;
        let _ = write!(text, "{byte:02x}");
    }
    text
}

fn sha256_hex_str(text: &str) -> String {
    hex_bytes(&sha256(text.as_bytes()))
}

fn sha256_file(path: &Path) -> ProbeResult<String> {
    let mut file = File::open(path)
        .map_err(|error| Fail::from_io(&format!("open {} for SHA-256", path.display()), &error))?;
    let mut bytes = Vec::new();
    file.read_to_end(&mut bytes)
        .map_err(|error| Fail::from_io(&format!("read {} for SHA-256", path.display()), &error))?;
    Ok(hex_bytes(&sha256(&bytes)))
}

fn file_sha256_opt(path: &Path) -> ProbeResult<Option<String>> {
    match fs::metadata(path) {
        Ok(_) => Ok(Some(sha256_file(path)?)),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(error) => Err(Fail::from_io(
            &format!("metadata {}", path.display()),
            &error,
        )),
    }
}

// ---------------------------------------------------------------------------
// Synced / atomic file helpers
// ---------------------------------------------------------------------------

/// Create/truncate, write all bytes, then fsync the file contents.
fn write_synced(path: &Path, bytes: &[u8]) -> ProbeResult<()> {
    let mut file = File::create(path)
        .map_err(|error| Fail::from_io(&format!("create {}", path.display()), &error))?;
    file.write_all(bytes)
        .map_err(|error| Fail::from_io(&format!("write {}", path.display()), &error))?;
    file.sync_all()
        .map_err(|error| Fail::from_io(&format!("sync_all {}", path.display()), &error))
}

/// Write `<path>.tmp`, fsync it, atomically rename it over `<path>` with
/// MoveFileExW(MOVEFILE_REPLACE_EXISTING), then fsync the renamed file again.
fn atomic_write_bytes(path: &Path, bytes: &[u8]) -> ProbeResult<()> {
    let temp = with_suffix(path, TEMP_SUFFIX);
    write_synced(&temp, bytes)?;
    move_replace_existing(&temp, path).map_err(|error| {
        Fail::from_win32(
            &format!(
                "MoveFileExW(MOVEFILE_REPLACE_EXISTING) {} -> {}",
                temp.display(),
                path.display()
            ),
            &error,
        )
    })?;
    let file = OpenOptions::new()
        .read(true)
        .write(true)
        .open(path)
        .map_err(|error| Fail::from_io(&format!("open {} after rename", path.display()), &error))?;
    file.sync_all()
        .map_err(|error| Fail::from_io(&format!("fsync {} after rename", path.display()), &error))
}

fn write_value_atomic(path: &Path, value: &Value) -> ProbeResult<()> {
    let mut bytes = serde_json::to_vec_pretty(value)
        .map_err(|error| Fail::new(format!("serialize {}: {error}", path.display())))?;
    bytes.push(b'\n');
    atomic_write_bytes(path, &bytes)
}

fn read_json_value(path: &Path) -> ProbeResult<Value> {
    let text = fs::read_to_string(path)
        .map_err(|error| Fail::from_io(&format!("read {}", path.display()), &error))?;
    serde_json::from_str(&text)
        .map_err(|error| Fail::new(format!("invalid JSON in {}: {error}", path.display())))
}

fn remove_if_exists(path: &Path) -> ProbeResult<()> {
    match fs::remove_file(path) {
        Ok(()) => Ok(()),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(()),
        Err(error) => Err(Fail::from_io(&format!("remove {}", path.display()), &error)),
    }
}

fn req_str<'a>(value: &'a Value, key: &str) -> ProbeResult<&'a str> {
    value
        .get(key)
        .and_then(Value::as_str)
        .ok_or_else(|| Fail::new(format!("missing or non-string JSON field `{key}`")))
}

fn req_u64(value: &Value, key: &str) -> ProbeResult<u64> {
    value
        .get(key)
        .and_then(Value::as_u64)
        .ok_or_else(|| Fail::new(format!("missing or non-integer JSON field `{key}`")))
}

fn req_path(value: &Value, key: &str) -> ProbeResult<PathBuf> {
    Ok(PathBuf::from(req_str(value, key)?))
}

// ---------------------------------------------------------------------------
// File layout, journal and fake DB
// ---------------------------------------------------------------------------

#[derive(Clone, Debug)]
struct FileSet {
    target: PathBuf,
    temp: PathBuf,
    backup: PathBuf,
    journal: PathBuf,
    journal_tmp: PathBuf,
    db: PathBuf,
    db_tmp: PathBuf,
}

impl FileSet {
    fn for_dir(dir: &Path) -> Self {
        let target = dir.join(TARGET_FILE);
        let journal = dir.join(JOURNAL_FILE);
        let db = dir.join(DB_FILE);
        Self {
            temp: with_suffix(&target, TEMP_SUFFIX),
            backup: with_suffix(&target, BACKUP_SUFFIX),
            journal_tmp: with_suffix(&journal, TEMP_SUFFIX),
            db_tmp: with_suffix(&db, TEMP_SUFFIX),
            target,
            journal,
            db,
        }
    }

    /// Recovery trusts the paths persisted in the journal, not the current --dir.
    fn from_journal(journal_path: &Path, journal: &Journal) -> Self {
        let db = journal.db_path.clone();
        let journal_file = journal_path.to_path_buf();
        Self {
            target: journal.target_path.clone(),
            temp: journal.temp_path.clone(),
            backup: journal.backup_path.clone(),
            journal_tmp: with_suffix(&journal_file, TEMP_SUFFIX),
            db_tmp: with_suffix(&db, TEMP_SUFFIX),
            journal: journal_file,
            db,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
struct FakeDb {
    track_id: String,
    title: String,
    metadata_version: u64,
    file_id: Identity,
    content_sha256: String,
}

impl FakeDb {
    fn to_json(&self) -> Value {
        json!({
            "track_id": self.track_id,
            "title": self.title,
            "metadata_version": self.metadata_version,
            "file_id": self.file_id.to_json(),
            "content_sha256": self.content_sha256,
        })
    }

    fn from_json(value: &Value) -> ProbeResult<Self> {
        let file_id = value
            .get("file_id")
            .ok_or_else(|| Fail::new("fake DB is missing `file_id`"))?;
        Ok(Self {
            track_id: req_str(value, "track_id")?.to_string(),
            title: req_str(value, "title")?.to_string(),
            metadata_version: req_u64(value, "metadata_version")?,
            file_id: Identity::from_json(file_id)?,
            content_sha256: req_str(value, "content_sha256")?.to_string(),
        })
    }
}

#[derive(Clone, Debug)]
struct Journal {
    state: String,
    track_id: String,
    original_title: String,
    new_title: String,
    original_metadata_version: u64,
    new_metadata_version: u64,
    original_sha256: String,
    written_sha256: String,
    original_identity: Identity,
    replacement_identity: Option<Identity>,
    final_identity: Option<Identity>,
    target_path: PathBuf,
    temp_path: PathBuf,
    backup_path: PathBuf,
    db_path: PathBuf,
}

impl Journal {
    fn to_json(&self) -> Value {
        json!({
            "schema_version": JOURNAL_SCHEMA_VERSION,
            "probe": PROBE_NAME,
            "state": self.state,
            "track_id": self.track_id,
            "original_title": self.original_title,
            "new_title": self.new_title,
            "original_metadata_version": self.original_metadata_version,
            "new_metadata_version": self.new_metadata_version,
            "original_sha256": self.original_sha256,
            "written_sha256": self.written_sha256,
            "original_identity": self.original_identity.to_json(),
            "replacement_identity": self.replacement_identity.as_ref().map(Identity::to_json),
            "final_identity": self.final_identity.as_ref().map(Identity::to_json),
            "target_path": path_string(&self.target_path),
            "temp_path": path_string(&self.temp_path),
            "backup_path": path_string(&self.backup_path),
            "db_path": path_string(&self.db_path),
        })
    }

    fn from_json(value: &Value) -> ProbeResult<Self> {
        let schema_version = req_u64(value, "schema_version")?;
        if schema_version != JOURNAL_SCHEMA_VERSION {
            return Err(Fail::new(format!(
                "unsupported journal schema_version {schema_version} (expected {JOURNAL_SCHEMA_VERSION})"
            )));
        }
        let original_metadata_version = req_u64(value, "original_metadata_version")?;
        let new_metadata_version = req_u64(value, "new_metadata_version")?;
        let expected_new = original_metadata_version
            .checked_add(1)
            .ok_or_else(|| Fail::new("journal original_metadata_version overflows u64"))?;
        if new_metadata_version != expected_new {
            return Err(Fail::new(format!(
                "journal new_metadata_version {new_metadata_version} is not original + 1 ({expected_new})"
            )));
        }
        let original_identity = value
            .get("original_identity")
            .ok_or_else(|| Fail::new("journal is missing `original_identity`"))?;
        let replacement_identity = parse_optional_identity(value, "replacement_identity")?;
        let final_identity = parse_optional_identity(value, "final_identity")?;
        Ok(Self {
            state: req_str(value, "state")?.to_string(),
            track_id: req_str(value, "track_id")?.to_string(),
            original_title: req_str(value, "original_title")?.to_string(),
            new_title: req_str(value, "new_title")?.to_string(),
            original_metadata_version,
            new_metadata_version,
            original_sha256: req_str(value, "original_sha256")?.to_string(),
            written_sha256: req_str(value, "written_sha256")?.to_string(),
            original_identity: Identity::from_json(original_identity)?,
            replacement_identity,
            final_identity,
            target_path: req_path(value, "target_path")?,
            temp_path: req_path(value, "temp_path")?,
            backup_path: req_path(value, "backup_path")?,
            db_path: req_path(value, "db_path")?,
        })
    }
}

fn parse_optional_identity(value: &Value, key: &str) -> ProbeResult<Option<Identity>> {
    match value.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(identity) => Ok(Some(Identity::from_json(identity)?)),
    }
}

fn write_journal(path: &Path, journal: &Journal) -> ProbeResult<()> {
    write_value_atomic(path, &journal.to_json())
}

fn read_journal(path: &Path) -> ProbeResult<Journal> {
    Journal::from_json(&read_json_value(path)?)
}

fn read_db_if_exists(path: &Path) -> ProbeResult<Option<FakeDb>> {
    match fs::read_to_string(path) {
        Ok(text) => {
            let value: Value = serde_json::from_str(&text).map_err(|error| {
                Fail::new(format!("invalid JSON in {}: {error}", path.display()))
            })?;
            Ok(Some(FakeDb::from_json(&value)?))
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(error) => Err(Fail::from_io(&format!("read {}", path.display()), &error)),
    }
}

fn commit_db(path: &Path, db: &FakeDb) -> ProbeResult<()> {
    write_value_atomic(path, &db.to_json())
}

/// Remove the writeback temporaries (target temp, backup, DB/journal temp files).
/// The live target and DB are never removed here.
fn cleanup_transients(files: &FileSet) -> ProbeResult<()> {
    for path in [
        &files.temp,
        &files.backup,
        &files.db_tmp,
        &files.journal_tmp,
    ] {
        remove_if_exists(path)?;
    }
    Ok(())
}

/// Remove probe-owned files when a terminal journal is being reset for a new run.
fn reset_probe_files(files: &FileSet) -> ProbeResult<()> {
    for path in [
        &files.temp,
        &files.backup,
        &files.db_tmp,
        &files.db,
        &files.journal_tmp,
        &files.journal,
    ] {
        remove_if_exists(path)?;
    }
    remove_if_exists(&files.target)
}

fn db_matches_new(db: &FakeDb, journal: &Journal) -> bool {
    db.metadata_version == journal.new_metadata_version
        && db.content_sha256 == journal.written_sha256
        && db.title == journal.new_title
        && db.track_id == journal.track_id
        && journal
            .final_identity
            .as_ref()
            .is_none_or(|identity| &db.file_id == identity)
}

fn classify_hash(hash: Option<&str>, journal: &Journal) -> &'static str {
    match hash {
        Some(value) if value == journal.written_sha256 => "written",
        Some(value) if value == journal.original_sha256 => "original",
        Some(_) => "unknown",
        None => "missing",
    }
}

// ---------------------------------------------------------------------------
// ReplaceFileW 1175-1177 mapping (mapping-only unless a code is actually observed)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum ReplaceFailureClass {
    UnableToRemoveReplaced,
    UnableToMoveReplacement,
    UnableToMoveReplacement2,
    Other,
}

impl ReplaceFailureClass {
    fn as_str(self) -> &'static str {
        match self {
            Self::UnableToRemoveReplaced => "unable_to_remove_replaced",
            Self::UnableToMoveReplacement => "unable_to_move_replacement",
            Self::UnableToMoveReplacement2 => "unable_to_move_replacement_2",
            Self::Other => "other",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct ReplaceFailureInfo {
    code: u32,
    name: &'static str,
    class: ReplaceFailureClass,
    documented_state: &'static str,
    recovery_rule: &'static str,
}

/// Shared journal + hash recovery rule. ReplaceFileW is not treated as atomic and the
/// error code alone never decides the outcome; the on-disk hashes do.
const HASH_RECOVERY_RULE: &str = "No atomic guarantee. Decide from the journal and content hashes, not from the code: target hash == written_sha256 -> roll forward (commit DB new version with the final target FILE_ID_INFO, then clean temp/backup); target hash == original_sha256 -> mark failed and clean temp/backup (DB unchanged); target hash is neither and backup hash == original_sha256 -> restore original from backup, verify, mark rolled_back; anything else -> keep every file and report recovery_failed.";

fn is_replace_failure_1175_1177(code: u32) -> bool {
    matches!(code, 1175..=1177)
}

/// Deterministic classification/mapping for ReplaceFileW failure codes.
/// 1175-1177 are documented state hints only; they are not proof of the on-disk state.
fn classify_replace_failure(code: u32) -> ReplaceFailureInfo {
    let (name, class, documented_state) = match code {
        1175 => (
            "ERROR_UNABLE_TO_REMOVE_REPLACED",
            ReplaceFailureClass::UnableToRemoveReplaced,
            "Microsoft documents: the replaced file could not be deleted; the replaced and replacement files retain their original file names.",
        ),
        1176 => (
            "ERROR_UNABLE_TO_MOVE_REPLACEMENT",
            ReplaceFailureClass::UnableToMoveReplacement,
            "Microsoft documents: the replacement file could not be renamed. If a backup name was supplied, the replaced and replacement files retain their original file names; otherwise the replaced file no longer exists and the replacement file exists under the replaced file's original name.",
        ),
        1177 => (
            "ERROR_UNABLE_TO_MOVE_REPLACEMENT_2",
            ReplaceFailureClass::UnableToMoveReplacement2,
            "Microsoft documents: the replacement file could not be moved. It still exists under its original name but inherited streams/attributes from the replaced file; the replaced file still exists under a different name (the supplied backup name when given).",
        ),
        _ => (
            win32_code_name(code),
            ReplaceFailureClass::Other,
            "No ReplaceFileW-specific state documented here; inspect the actual target/temp/backup state (and the journal hashes) before acting.",
        ),
    };
    ReplaceFailureInfo {
        code,
        name,
        class,
        documented_state,
        recovery_rule: HASH_RECOVERY_RULE,
    }
}

fn replace_failure_info_json(code: u32) -> Value {
    let info = classify_replace_failure(code);
    json!({
        "code": info.code,
        "name": info.name,
        "class": info.class.as_str(),
        "documented_state": info.documented_state,
        "recovery_rule": info.recovery_rule,
        "atomicity_guaranteed": false,
    })
}

// ---------------------------------------------------------------------------
// Basic file description used by all reports
// ---------------------------------------------------------------------------

fn describe_file(path: &Path) -> ProbeResult<Value> {
    match fs::metadata(path) {
        Ok(metadata) => {
            let sha256 = sha256_file(path)?;
            let identity = file_identity(path)?;
            Ok(json!({
                "path": path_string(path),
                "exists": true,
                "len": metadata.len(),
                "sha256": sha256,
                "identity": identity.to_json(),
            }))
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(json!({
            "path": path_string(path),
            "exists": false,
        })),
        Err(error) => Err(Fail::from_io(
            &format!("metadata {}", path.display()),
            &error,
        )),
    }
}

// ---------------------------------------------------------------------------
// Recovery
// ---------------------------------------------------------------------------

struct RecoveryOutcome {
    action: &'static str,
    messages: Vec<String>,
    journal: Journal,
    error: Option<Fail>,
}

/// Read the final FileID for the DB from the target itself (the content hash was
/// already checked by the caller). This is the "read final identity" step.
fn new_db_for(journal: &Journal, files: &FileSet) -> ProbeResult<FakeDb> {
    let identity = file_identity(&files.target)?;
    Ok(FakeDb {
        track_id: journal.track_id.clone(),
        title: journal.new_title.clone(),
        metadata_version: journal.new_metadata_version,
        file_id: identity,
        content_sha256: journal.written_sha256.clone(),
    })
}

fn apply_recovery(journal_path: &Path, journal: &Journal) -> ProbeResult<RecoveryOutcome> {
    let mut next = journal.clone();
    let files = FileSet::from_journal(journal_path, journal);
    let db_before = read_db_if_exists(&files.db)?;
    let db_committed = db_before
        .as_ref()
        .is_some_and(|db| db_matches_new(db, journal));
    let target_hash = file_sha256_opt(&files.target)?;
    let target_class = classify_hash(target_hash.as_deref(), journal);
    let backup_is_original =
        file_sha256_opt(&files.backup)?.as_deref() == Some(journal.original_sha256.as_str());
    let mut messages = Vec::new();

    let (action, terminal_state) = match journal.state.as_str() {
        STATE_REPLACING => match target_class {
            "written" => {
                match db_before.as_ref() {
                    Some(db) if db_matches_new(db, journal) => {
                        messages.push(
                            "DB already records the new version; not incrementing again"
                                .to_string(),
                        );
                    }
                    _ => {
                        let db_new = new_db_for(journal, &files)?;
                        commit_db(&files.db, &db_new)?;
                        messages.push(format!(
                            "rolled forward: DB metadata_version set to {}",
                            db_new.metadata_version
                        ));
                    }
                }
                cleanup_transients(&files)?;
                ("rolled_forward", STATE_COMPLETED)
            }
            "original" => {
                if db_committed {
                    return Err(Fail::new(
                        "DB already records the new version while target hash is the original; keeping all files",
                    ));
                }
                cleanup_transients(&files)?;
                ("failed_original_intact", STATE_FAILED)
            }
            _ => {
                if db_committed {
                    return Err(Fail::new(
                        "DB already records the new version but the target hash is neither original nor written; keeping all files",
                    ));
                }
                if !backup_is_original {
                    return Err(Fail::new(
                        "target hash is neither original nor written, and no backup with the original hash exists; keeping all files",
                    ));
                }
                move_replace_existing(&files.backup, &files.target).map_err(|error| {
                    Fail::from_win32(
                        &format!(
                            "restore backup {} -> target {}",
                            files.backup.display(),
                            files.target.display()
                        ),
                        &error,
                    )
                })?;
                let restored = file_sha256_opt(&files.target)?;
                if restored.as_deref() != Some(journal.original_sha256.as_str()) {
                    return Err(Fail::new(
                        "restored target hash does not match original_sha256 after moving the backup back; keeping files",
                    ));
                }
                cleanup_transients(&files)?;
                messages.push("restored original content by moving the original-hash backup back onto the target".to_string());
                ("rolled_back_from_backup", STATE_ROLLED_BACK)
            }
        },
        STATE_FINALIZING => match target_class {
            "written" => {
                if db_committed {
                    cleanup_transients(&files)?;
                    messages.push(
                        "DB already records the new version; only backup/temp cleanup was needed, version was not incremented again"
                            .to_string(),
                    );
                    ("completed_after_db_commit", STATE_COMPLETED)
                } else {
                    let db_new = new_db_for(journal, &files)?;
                    commit_db(&files.db, &db_new)?;
                    cleanup_transients(&files)?;
                    messages.push(format!(
                        "redid DB commit: metadata_version set to {}",
                        db_new.metadata_version
                    ));
                    ("redid_db_commit", STATE_COMPLETED)
                }
            }
            "original" => {
                if db_committed {
                    return Err(Fail::new(
                        "DB already records the new version while target hash is the original; keeping all files",
                    ));
                }
                cleanup_transients(&files)?;
                ("failed_original_intact", STATE_FAILED)
            }
            _ => {
                return Err(Fail::new(
                    "finalizing: target hash matches neither original nor written; keeping all files for manual inspection",
                ));
            }
        },
        other => return Err(Fail::new(format!("unknown journal state `{other}`"))),
    };

    next.state = terminal_state.to_string();
    write_journal(journal_path, &next)?;
    Ok(RecoveryOutcome {
        action,
        messages,
        journal: next,
        error: None,
    })
}

/// Recover one writeback directory described by its journal and return the full JSON report.
fn recover_at(journal_path: &Path) -> ProbeResult<Value> {
    let journal_before = read_journal(journal_path)?;
    let files = FileSet::from_journal(journal_path, &journal_before);
    let state_before = journal_before.state.clone();
    let db_before = read_db_if_exists(&files.db)?;
    let target_sha_before = file_sha256_opt(&files.target)?;
    let backup_sha_before = file_sha256_opt(&files.backup)?;
    let temp_existed_before = files.temp.exists();
    let target_class_before = classify_hash(target_sha_before.as_deref(), &journal_before);
    let backup_was_original_before =
        backup_sha_before.as_deref() == Some(journal_before.original_sha256.as_str());

    let outcome = if is_terminal(&journal_before.state) {
        RecoveryOutcome {
            action: "already_terminal",
            messages: vec![format!(
                "journal state `{}` is already terminal; no files or DB were modified",
                journal_before.state
            )],
            journal: journal_before.clone(),
            error: None,
        }
    } else {
        match apply_recovery(journal_path, &journal_before) {
            Ok(outcome) => outcome,
            Err(error) => {
                let persisted =
                    read_journal(journal_path).unwrap_or_else(|_| journal_before.clone());
                RecoveryOutcome {
                    action: "recovery_failed",
                    messages: vec![format!(
                        "recovery stopped without writing a terminal journal; files were kept: {}",
                        error.message
                    )],
                    journal: persisted,
                    error: Some(error),
                }
            }
        }
    };

    // Re-read everything from disk after the attempt so the report reflects persisted state.
    let journal_after = read_journal(journal_path).unwrap_or_else(|_| outcome.journal.clone());
    let db_after = read_db_if_exists(&files.db)?;
    let target_after = describe_file(&files.target)?;
    let backup_after = describe_file(&files.backup)?;
    let temp_after = describe_file(&files.temp)?;
    let target_sha_after = target_after.get("sha256").and_then(Value::as_str);
    let target_identity_after = match target_after.get("identity") {
        Some(value) => Some(Identity::from_json(value).map_err(|error| {
            Fail::new(format!(
                "recovery report could not parse target identity: {}",
                error.message
            ))
        })?),
        None => None,
    };
    let target_matches_db_content = match (&db_after, target_sha_after) {
        (Some(db), Some(hash)) => db.content_sha256 == hash,
        _ => false,
    };
    let target_matches_db_identity = match (&db_after, &target_identity_after) {
        (Some(db), Some(identity)) => &db.file_id == identity,
        _ => false,
    };
    let journal_final_matches_target = match (&journal_after.final_identity, &target_identity_after)
    {
        (Some(journal_identity), Some(target_identity)) => journal_identity == target_identity,
        _ => false,
    };

    Ok(json!({
        "ok": outcome.action != "recovery_failed",
        "command": "recover",
        "journal_path": path_string(journal_path),
        "action": outcome.action,
        "state": journal_after.state,
        "state_before": state_before,
        "state_after": journal_after.state,
        "target_hash_before": target_sha_before,
        "target_hash_class_before": target_class_before,
        "backup_hash_before": backup_sha_before,
        "backup_was_original_before": backup_was_original_before,
        "temp_existed_before": temp_existed_before,
        "db_before": db_before.as_ref().map(FakeDb::to_json),
        "db_after": db_after.as_ref().map(FakeDb::to_json),
        "db_version_before": db_before.as_ref().map(|db| db.metadata_version),
        "db_version_after": db_after.as_ref().map(|db| db.metadata_version),
        "db_changed": db_before != db_after,
        "target": target_after,
        "backup": backup_after,
        "temp": temp_after,
        "target_hash_class_after": classify_hash(target_sha_after, &journal_after),
        "journal_final_identity": journal_after.final_identity.as_ref().map(Identity::to_json),
        "journal_written_sha256": journal_after.written_sha256,
        "journal_original_sha256": journal_after.original_sha256,
        "checks": {
            "target_matches_db_content": target_matches_db_content,
            "target_matches_db_identity": target_matches_db_identity,
            "journal_final_identity_matches_target": journal_final_matches_target,
            "target_matches_written_sha256": target_sha_after == Some(journal_after.written_sha256.as_str()),
            "target_matches_original_sha256": target_sha_after == Some(journal_after.original_sha256.as_str()),
        },
        "messages": outcome.messages,
        "error": outcome.error.as_ref().map(|error| error.to_json()),
    }))
}

fn cmd_recover(dir_arg: &str) -> ProbeResult<Value> {
    let dir = absolute_path(Path::new(dir_arg))?;
    let journal_path = dir.join(JOURNAL_FILE);
    if !journal_path.exists() {
        return Err(Fail::new(format!(
            "journal not found at {}; nothing to recover",
            journal_path.display()
        )));
    }
    let mut document = recover_at(&journal_path)?;
    if let Some(object) = document.as_object_mut() {
        object.insert("dir".to_string(), Value::String(path_string(&dir)));
        object.insert("command".to_string(), Value::String("recover".to_string()));
    }
    Ok(document)
}

// ---------------------------------------------------------------------------
// run: writeback with two real hard-kill checkpoints
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum CrashMode {
    None,
    AfterReplaceBeforeDb,
    AfterDbBeforeCleanup,
}

impl CrashMode {
    fn parse(text: &str) -> ProbeResult<Self> {
        match text {
            "none" => Ok(Self::None),
            "after-replace-before-db" => Ok(Self::AfterReplaceBeforeDb),
            "after-db-before-cleanup" => Ok(Self::AfterDbBeforeCleanup),
            other => Err(Fail::new(format!(
                "invalid --crash value `{other}`; expected none|after-replace-before-db|after-db-before-cleanup"
            ))),
        }
    }

    fn as_str(self) -> &'static str {
        match self {
            Self::None => "none",
            Self::AfterReplaceBeforeDb => "after-replace-before-db",
            Self::AfterDbBeforeCleanup => "after-db-before-cleanup",
        }
    }
}

fn cmd_run(dir_arg: &str, crash_arg: &str) -> ProbeResult<Value> {
    let crash = CrashMode::parse(crash_arg)?;
    let dir = absolute_path(Path::new(dir_arg))?;
    fs::create_dir_all(&dir)
        .map_err(|error| Fail::from_io(&format!("create_dir_all {}", dir.display()), &error))?;
    let files = FileSet::for_dir(&dir);

    if files.journal.exists() {
        let existing = read_journal(&files.journal)?;
        if !is_terminal(&existing.state) {
            return Err(Fail::new(format!(
                "refusing to start: journal {} is in non-terminal state `{}`; run `recover --dir <dir>` first",
                files.journal.display(),
                existing.state
            )));
        }
        // Probe-owned directory with a terminal journal: reset only the known probe files.
        reset_probe_files(&files)?;
    } else {
        let leftovers = [&files.target, &files.temp, &files.backup, &files.db]
            .into_iter()
            .filter(|path| path.exists())
            .map(|path| path_string(path))
            .collect::<Vec<_>>();
        if !leftovers.is_empty() {
            return Err(Fail::new(format!(
                "refusing to start: {} contains probe files but no journal ({}); use a fresh --dir",
                dir.display(),
                leftovers.join(", ")
            )));
        }
    }

    run_fresh(&dir, &files, crash)
}

fn with_run_phase(
    doc: &Value,
    phase: &str,
    journal_state: &str,
    db_on_disk: &FakeDb,
    crash_checkpoint: Option<&str>,
) -> Value {
    let mut doc = doc.clone();
    if let Some(object) = doc.as_object_mut() {
        object.insert("phase".to_string(), json!(phase));
        object.insert("journal_state".to_string(), json!(journal_state));
        object.insert("db_on_disk".to_string(), db_on_disk.to_json());
        object.insert(
            "completed".to_string(),
            json!(crash_checkpoint.is_none() && phase == "completed"),
        );
        if let Some(checkpoint) = crash_checkpoint {
            object.insert("crash_checkpoint".to_string(), json!(checkpoint));
            object.insert("aborting_process".to_string(), json!(true));
        }
    }
    doc
}

fn run_fresh(dir: &Path, files: &FileSet, crash: CrashMode) -> ProbeResult<Value> {
    let original_sha256 = sha256_hex_str(ORIGINAL_CONTENT);
    let written_sha256 = sha256_hex_str(NEW_CONTENT);

    // 1. Original target copy and the fake DB row that points at it.
    write_synced(&files.target, ORIGINAL_CONTENT.as_bytes())?;
    let original_identity = file_identity(&files.target)?;
    let old_db = FakeDb {
        track_id: TRACK_ID.to_string(),
        title: ORIGINAL_TITLE.to_string(),
        metadata_version: ORIGINAL_METADATA_VERSION,
        file_id: original_identity.clone(),
        content_sha256: original_sha256.clone(),
    };
    commit_db(&files.db, &old_db)?;

    // 2. Replacement copy in the same directory (same volume), written and fsynced.
    write_synced(&files.temp, NEW_CONTENT.as_bytes())?;
    let replacement_identity = file_identity(&files.temp)?;

    // 3. Journal `replacing` BEFORE ReplaceFileW.
    let mut journal = Journal {
        state: STATE_REPLACING.to_string(),
        track_id: TRACK_ID.to_string(),
        original_title: ORIGINAL_TITLE.to_string(),
        new_title: NEW_TITLE.to_string(),
        original_metadata_version: ORIGINAL_METADATA_VERSION,
        new_metadata_version: NEW_METADATA_VERSION,
        original_sha256: original_sha256.clone(),
        written_sha256: written_sha256.clone(),
        original_identity: original_identity.clone(),
        replacement_identity: Some(replacement_identity.clone()),
        final_identity: None,
        target_path: files.target.clone(),
        temp_path: files.temp.clone(),
        backup_path: files.backup.clone(),
        db_path: files.db.clone(),
    };
    write_journal(&files.journal, &journal)?;

    // 4. The real replacement.
    if let Err(error) = replace_file_w(&files.target, &files.temp, Some(&files.backup)) {
        // Journal stays `replacing`; recovery inspects what ReplaceFileW left on disk.
        return Err(Fail::from_win32(
            "ReplaceFileW(target, temp, backup) failed; journal left in `replacing` for `recover`",
            &error,
        ));
    }

    let target_after_replace = describe_file(&files.target)?;
    let temp_after_replace = describe_file(&files.temp)?;
    let backup_after_replace = describe_file(&files.backup)?;
    let target_sha_after_replace = sha256_file(&files.target)?;
    let backup_sha_after_replace = sha256_file(&files.backup)?;
    let final_identity = file_identity(&files.target)?;
    let backup_identity = file_identity(&files.backup)?;
    let checks = json!({
        "replace_succeeded": true,
        "target_content_matches_written_sha256": target_sha_after_replace == written_sha256,
        "target_identity_equals_replacement_pre_replace_identity": final_identity == replacement_identity,
        "target_identity_differs_from_original": final_identity != original_identity,
        "backup_content_matches_original_sha256": backup_sha_after_replace == original_sha256,
        "backup_identity_equals_original_identity": backup_identity == original_identity,
        "replacement_path_consumed": !files.temp.exists(),
        "backup_created": files.backup.exists(),
    });

    // 5. Persist the final identity observed through the target handle, before any DB work.
    journal.final_identity = Some(final_identity.clone());
    write_journal(&files.journal, &journal)?;

    let base = json!({
        "ok": true,
        "probe": PROBE_NAME,
        "command": "run",
        "crash_mode": crash.as_str(),
        "dir": path_string(dir),
        "track_id": TRACK_ID,
        "original_title": ORIGINAL_TITLE,
        "new_title": NEW_TITLE,
        "original_metadata_version": ORIGINAL_METADATA_VERSION,
        "new_metadata_version": NEW_METADATA_VERSION,
        "original_sha256": original_sha256,
        "written_sha256": written_sha256,
        "original_identity": original_identity.to_json(),
        "replacement_identity": replacement_identity.to_json(),
        "final_identity": final_identity.to_json(),
        "target_path": path_string(&files.target),
        "temp_path": path_string(&files.temp),
        "backup_path": path_string(&files.backup),
        "journal_path": path_string(&files.journal),
        "db_path": path_string(&files.db),
        "replace_api": "ReplaceFileW(target, replacement, backup, REPLACE_FILE_FLAGS(0), None, None)",
        "target_after_replace": target_after_replace,
        "temp_after_replace": temp_after_replace,
        "backup_after_replace": backup_after_replace,
        "checks": checks,
        "scanner_exclusion_note": SCANNER_EXCLUSION_NOTE,
    });

    // Checkpoint A: target is replaced, journal says `replacing`, DB still old. Hard abort.
    if crash == CrashMode::AfterReplaceBeforeDb {
        let document = with_run_phase(
            &base,
            "after_replace_before_db_commit",
            STATE_REPLACING,
            &old_db,
            Some("after-replace-before-db"),
        );
        emit_and_abort(&document);
    }

    // 6. Journal `finalizing`, then commit the fake DB atomically (temp + fsync + rename + fsync).
    journal.state = STATE_FINALIZING.to_string();
    write_journal(&files.journal, &journal)?;
    let new_db = FakeDb {
        track_id: TRACK_ID.to_string(),
        title: NEW_TITLE.to_string(),
        metadata_version: NEW_METADATA_VERSION,
        file_id: final_identity.clone(),
        content_sha256: written_sha256.clone(),
    };
    commit_db(&files.db, &new_db)?;
    let readback = read_db_if_exists(&files.db)?;
    if readback.as_ref() != Some(&new_db) {
        return Err(Fail::new(
            "DB readback after atomic commit does not match the new record",
        ));
    }

    // Checkpoint B: DB committed, journal says `finalizing`, backup/temp still exist. Hard abort.
    if crash == CrashMode::AfterDbBeforeCleanup {
        let document = with_run_phase(
            &base,
            "after_db_commit_before_cleanup",
            STATE_FINALIZING,
            &new_db,
            Some("after-db-before-cleanup"),
        );
        emit_and_abort(&document);
    }

    // 7. Normal completion: cleanup, journal `completed`.
    cleanup_transients(files)?;
    journal.state = STATE_COMPLETED.to_string();
    write_journal(&files.journal, &journal)?;
    let target_final = describe_file(&files.target)?;
    let db_final = read_db_if_exists(&files.db)?;
    if files.temp.exists() || files.backup.exists() {
        return Err(Fail::new("cleanup left the temp or backup file behind"));
    }
    if db_final.as_ref() != Some(&new_db) {
        return Err(Fail::new("final DB on disk does not match the new record"));
    }
    let mut document = with_run_phase(&base, "completed", STATE_COMPLETED, &new_db, None);
    if let Some(object) = document.as_object_mut() {
        object.insert("target_final".to_string(), target_final);
        object.insert("temp_exists_after_cleanup".to_string(), json!(false));
        object.insert("backup_exists_after_cleanup".to_string(), json!(false));
    }
    Ok(document)
}

// ---------------------------------------------------------------------------
// identity command
// ---------------------------------------------------------------------------

fn cmd_identity(path_arg: &str) -> ProbeResult<Value> {
    let path = absolute_path(Path::new(path_arg))?;
    let metadata = fs::metadata(&path)
        .map_err(|error| Fail::from_io(&format!("metadata {}", path.display()), &error))?;
    if !metadata.is_file() {
        return Err(Fail::new(format!("not a regular file: {}", path.display())));
    }
    let identity = file_identity(&path)?;
    let content_sha256 = sha256_file(&path)?;
    Ok(json!({
        "ok": true,
        "probe": PROBE_NAME,
        "command": "identity",
        "path": path_string(&path),
        "len": metadata.len(),
        "identity": identity.to_json(),
        "content_sha256": content_sha256,
        "api": "GetFileInformationByHandleEx(FileIdInfo) -> FILE_ID_INFO { VolumeSerialNumber: u64, FileId.Identifier: [u8; 16] }",
    }))
}

// ---------------------------------------------------------------------------
// rename-tests: std::fs::rename overwrite vs MoveFileExW no-replace
// ---------------------------------------------------------------------------

fn prepare_suite_workdir(base_arg: &str, suite: &str) -> ProbeResult<(PathBuf, PathBuf)> {
    let base = absolute_path(Path::new(base_arg))?;
    fs::create_dir_all(&base)
        .map_err(|error| Fail::from_io(&format!("create_dir_all {}", base.display()), &error))?;
    let work = base.join(suite);
    if work.exists() {
        fs::remove_dir_all(&work).map_err(|error| {
            Fail::from_io(&format!("remove old suite dir {}", work.display()), &error)
        })?;
    }
    fs::create_dir_all(&work)
        .map_err(|error| Fail::from_io(&format!("create_dir_all {}", work.display()), &error))?;
    Ok((base, work))
}

fn std_rename_overwrite_case(work: &Path) -> ProbeResult<Value> {
    let source = work.join("std_rename_source.bin");
    let destination = work.join("std_rename_destination.bin");
    let source_content = b"std::fs::rename source content (new)";
    let destination_content = b"std::fs::rename destination content (old, must be overwritten)";
    write_synced(&source, source_content)?;
    write_synced(&destination, destination_content)?;
    let source_sha = sha256_hex_str(std::str::from_utf8(source_content).unwrap_or_default());
    let destination_sha_before =
        sha256_hex_str(std::str::from_utf8(destination_content).unwrap_or_default());
    let outcome = CallOutcome::from_io(fs::rename(&source, &destination));
    let destination_sha_after = file_sha256_opt(&destination)?;
    let source_exists_after = source.exists();
    let destination_was_overwritten = outcome.ok
        && destination_sha_after.as_deref() == Some(source_sha.as_str())
        && !source_exists_after;
    let interpretation = if destination_was_overwritten {
        "std::fs::rename replaced the existing destination on this Windows machine; it therefore must not be used for no-overwrite upload moves."
    } else {
        "std::fs::rename did not replace the existing destination in this run; the probe does not rely on it either way."
    };
    Ok(json!({
        "description": "Call std::fs::rename(src, dst) where dst already exists; records the actual behavior on this machine.",
        "source_path": path_string(&source),
        "destination_path": path_string(&destination),
        "source_sha256": source_sha,
        "destination_sha256_before": destination_sha_before,
        "result": outcome.to_json(),
        "source_exists_after": source_exists_after,
        "destination_sha256_after": destination_sha_after,
        "destination_was_overwritten": destination_was_overwritten,
        "interpretation": interpretation,
    }))
}

fn move_no_replace_existing_case(work: &Path) -> ProbeResult<Value> {
    let source = work.join("move_no_replace_source.part");
    let destination = work.join("move_no_replace_existing_destination.bin");
    let source_content = "incoming content (must stay at source when destination exists)";
    let destination_content = "existing destination content (must stay unchanged)";
    write_synced(&source, source_content.as_bytes())?;
    write_synced(&destination, destination_content.as_bytes())?;
    let source_sha_before = sha256_hex_str(source_content);
    let destination_sha_before = sha256_hex_str(destination_content);
    let outcome = CallOutcome::from_win32(move_no_replace(&source, &destination));
    let source_sha_after = file_sha256_opt(&source)?;
    let destination_sha_after = file_sha256_opt(&destination)?;
    let source_exists_after = source.exists();
    let source_intact =
        source_exists_after && source_sha_after.as_deref() == Some(source_sha_before.as_str());
    let destination_unchanged =
        destination_sha_after.as_deref() == Some(destination_sha_before.as_str());
    let failed_with_expected_code = !outcome.ok
        && matches!(outcome.win32_code, Some(183 | 80))
        && source_intact
        && destination_unchanged;
    Ok(json!({
        "description": "MoveFileExW(source, existing_destination, flags=0): no MOVEFILE_REPLACE_EXISTING and no MOVEFILE_COPY_ALLOWED.",
        "source_path": path_string(&source),
        "destination_path": path_string(&destination),
        "source_sha256": source_sha_before,
        "destination_sha256_before": destination_sha_before,
        "move_file_ex_flags": { "value": 0, "MOVEFILE_REPLACE_EXISTING": false, "MOVEFILE_COPY_ALLOWED": false },
        "result": outcome.to_json(),
        "expected_win32_codes": [183, 80],
        "source_exists_after": source_exists_after,
        "source_sha256_after": source_sha_after,
        "destination_sha256_after": destination_sha_after,
        "source_intact": source_intact,
        "destination_unchanged": destination_unchanged,
        "failed_with_expected_code_and_state": failed_with_expected_code,
    }))
}

fn same_volume_incoming_rename_case(work: &Path) -> ProbeResult<Value> {
    let incoming = work.join("incoming");
    let library = work.join("library");
    fs::create_dir_all(&incoming).map_err(|error| {
        Fail::from_io(&format!("create_dir_all {}", incoming.display()), &error)
    })?;
    fs::create_dir_all(&library)
        .map_err(|error| Fail::from_io(&format!("create_dir_all {}", library.display()), &error))?;
    let source = incoming.join("upload_0001.part");
    let destination = library.join("final_track.flac");
    let content = "same-volume incoming payload moved with MoveFileExW(flags=0)";
    write_synced(&source, content.as_bytes())?;
    remove_if_exists(&destination)?;
    let source_volume = identity_volume_serial(&source)?;
    let marker = library.join("volume_probe.tmp");
    write_synced(&marker, b"volume probe")?;
    let destination_volume = identity_volume_serial(&marker)?;
    remove_if_exists(&marker)?;
    let outcome = CallOutcome::from_win32(move_no_replace(&source, &destination));
    let destination_sha_after = file_sha256_opt(&destination)?;
    let content_sha = sha256_hex_str(content);
    let source_exists_after = source.exists();
    let moved_ok = outcome.ok
        && !source_exists_after
        && destination_sha_after.as_deref() == Some(content_sha.as_str());
    let destination_identity = file_identity_opt(&destination)?;
    Ok(json!({
        "description": "Same-volume incoming/<name>.part -> library/<name>.flac with MoveFileExW(flags=0); destination does not exist beforehand.",
        "source_path": path_string(&source),
        "destination_path": path_string(&destination),
        "source_sha256": content_sha,
        "same_volume_serial": source_volume == destination_volume,
        "source_volume_serial_number": source_volume,
        "destination_volume_serial_number": destination_volume,
        "move_file_ex_flags": { "value": 0, "MOVEFILE_REPLACE_EXISTING": false, "MOVEFILE_COPY_ALLOWED": false },
        "result": outcome.to_json(),
        "source_exists_after": source_exists_after,
        "destination_sha256_after": destination_sha_after,
        "destination_identity_after": destination_identity.as_ref().map(Identity::to_json),
        "moved_ok": moved_ok,
    }))
}

fn cross_volume_move_case(work: &Path, other_volume: Option<&Path>) -> ProbeResult<Value> {
    let other_volume = match other_volume {
        None => {
            return Ok(json!({
                "skipped": true,
                "reason": "--other-volume was not provided; cross-volume MoveFileExW check skipped",
            }));
        }
        Some(path) if !path.is_dir() => {
            return Ok(json!({
                "skipped": true,
                "reason": format!("--other-volume directory does not exist or is not a directory: {}", path.display()),
                "other_volume": path_string(path),
            }));
        }
        Some(path) => path,
    };
    let other_dir = other_volume.join("pm-s2-03-cross");
    fs::create_dir_all(&other_dir).map_err(|error| {
        Fail::from_io(&format!("create_dir_all {}", other_dir.display()), &error)
    })?;
    let source = work.join("cross_volume_source.bin");
    let destination = other_dir.join("cross_volume_destination.bin");
    let content = "cross-volume source payload (must stay intact when the move is refused)";
    write_synced(&source, content.as_bytes())?;
    remove_if_exists(&destination)?;
    let source_volume = identity_volume_serial(&source)?;
    let marker = other_dir.join("volume_probe.tmp");
    write_synced(&marker, b"volume probe")?;
    let destination_volume = identity_volume_serial(&marker)?;
    remove_if_exists(&marker)?;
    if source_volume == destination_volume {
        return Ok(json!({
            "skipped": true,
            "reason": "--other-volume resolves to the same volume serial as --dir; not a cross-volume check",
            "other_volume": path_string(other_volume),
            "other_dir": path_string(&other_dir),
            "source_volume_serial_number": source_volume,
            "destination_volume_serial_number": destination_volume,
        }));
    }
    let outcome = CallOutcome::from_win32(move_no_replace(&source, &destination));
    let source_sha_before = sha256_hex_str(content);
    let source_sha_after = file_sha256_opt(&source)?;
    let source_exists_after = source.exists();
    let destination_exists_after = destination.exists();
    let source_intact =
        source_exists_after && source_sha_after.as_deref() == Some(source_sha_before.as_str());
    let failed_with_not_same_device =
        !outcome.ok && outcome.win32_code == Some(17) && source_intact && !destination_exists_after;
    Ok(json!({
        "skipped": false,
        "description": "MoveFileExW(source, destination, flags=0) across distinct volumes without MOVEFILE_COPY_ALLOWED.",
        "other_volume": path_string(other_volume),
        "other_dir": path_string(&other_dir),
        "source_path": path_string(&source),
        "destination_path": path_string(&destination),
        "source_volume_serial_number": source_volume,
        "destination_volume_serial_number": destination_volume,
        "distinct_volumes": true,
        "move_file_ex_flags": { "value": 0, "MOVEFILE_REPLACE_EXISTING": false, "MOVEFILE_COPY_ALLOWED": false },
        "expected_win32_code": 17,
        "result": outcome.to_json(),
        "source_exists_after": source_exists_after,
        "source_sha256_after": source_sha_after,
        "destination_exists_after": destination_exists_after,
        "source_intact": source_intact,
        "failed_with_error_not_same_device_17": failed_with_not_same_device,
    }))
}

fn cmd_rename_tests(dir_arg: &str, other_volume_arg: Option<&str>) -> ProbeResult<Value> {
    let (base, work) = prepare_suite_workdir(dir_arg, "rename-tests")?;
    let other_volume = match other_volume_arg {
        Some(text) => Some(absolute_path(Path::new(text))?),
        None => None,
    };
    let std_rename = std_rename_overwrite_case(&work)?;
    let no_replace = move_no_replace_existing_case(&work)?;
    let same_volume = same_volume_incoming_rename_case(&work)?;
    let cross_volume = cross_volume_move_case(&work, other_volume.as_deref())?;
    Ok(json!({
        "ok": true,
        "probe": PROBE_NAME,
        "command": "rename-tests",
        "dir": path_string(&base),
        "work_dir": path_string(&work),
        "platform": { "os": "windows" },
        "scenarios": {
            "std_fs_rename_overwrite": std_rename,
            "move_no_replace_existing_destination": no_replace,
            "same_volume_part_to_final": same_volume,
            "cross_volume_without_copy_allowed": cross_volume,
        },
        "scanner_exclusion_note": SCANNER_EXCLUSION_NOTE,
    }))
}

// ---------------------------------------------------------------------------
// replace-failure-tests: realistic failures on generated copies
// ---------------------------------------------------------------------------

fn open_without_delete_sharing(path: &Path) -> ProbeResult<File> {
    // FILE_SHARE_READ only: while this handle is held, write/delete opens (and renames) fail.
    OpenOptions::new()
        .read(true)
        .share_mode(0x0000_0001)
        .open(path)
        .map_err(|error| Fail::from_io(&format!("open lock handle {}", path.display()), &error))
}

struct ScenarioBase {
    files: FileSet,
    original_identity: Identity,
    replacement_identity: Option<Identity>,
    old_db: FakeDb,
    journal: Journal,
}

fn prepare_scenario_base(
    case_dir: &Path,
    backup_override: Option<PathBuf>,
    write_temp: bool,
) -> ProbeResult<ScenarioBase> {
    if case_dir.exists() {
        fs::remove_dir_all(case_dir).map_err(|error| {
            Fail::from_io(
                &format!("remove old scenario dir {}", case_dir.display()),
                &error,
            )
        })?;
    }
    fs::create_dir_all(case_dir).map_err(|error| {
        Fail::from_io(&format!("create_dir_all {}", case_dir.display()), &error)
    })?;
    let mut files = FileSet::for_dir(case_dir);
    if let Some(backup) = backup_override {
        files.backup = backup;
    }

    let original_sha256 = sha256_hex_str(ORIGINAL_CONTENT);
    let written_sha256 = sha256_hex_str(NEW_CONTENT);
    write_synced(&files.target, ORIGINAL_CONTENT.as_bytes())?;
    let original_identity = file_identity(&files.target)?;
    let replacement_identity = if write_temp {
        write_synced(&files.temp, NEW_CONTENT.as_bytes())?;
        Some(file_identity(&files.temp)?)
    } else {
        remove_if_exists(&files.temp)?;
        None
    };
    let old_db = FakeDb {
        track_id: TRACK_ID.to_string(),
        title: ORIGINAL_TITLE.to_string(),
        metadata_version: ORIGINAL_METADATA_VERSION,
        file_id: original_identity.clone(),
        content_sha256: original_sha256.clone(),
    };
    commit_db(&files.db, &old_db)?;
    let journal = Journal {
        state: STATE_REPLACING.to_string(),
        track_id: TRACK_ID.to_string(),
        original_title: ORIGINAL_TITLE.to_string(),
        new_title: NEW_TITLE.to_string(),
        original_metadata_version: ORIGINAL_METADATA_VERSION,
        new_metadata_version: NEW_METADATA_VERSION,
        original_sha256,
        written_sha256,
        original_identity: original_identity.clone(),
        replacement_identity: replacement_identity.clone(),
        final_identity: None,
        target_path: files.target.clone(),
        temp_path: files.temp.clone(),
        backup_path: files.backup.clone(),
        db_path: files.db.clone(),
    };
    write_journal(&files.journal, &journal)?;
    Ok(ScenarioBase {
        files,
        original_identity,
        replacement_identity,
        old_db,
        journal,
    })
}

fn run_replace_failure_case(work: &Path, name: &str, description: &str) -> ProbeResult<Value> {
    let case_dir = work.join(name);
    let base = prepare_scenario_base(&case_dir, None, name != "missing_replacement")?;
    let files = &base.files;
    let mut journal = base.journal.clone();

    if name == "existing_backup" {
        write_synced(
            &files.backup,
            b"pre-existing backup content (not the target)",
        )?;
    }
    let backup_before = describe_file(&files.backup)?;

    // Preconditions that make the ReplaceFileW call fail (or misbehave) in a realistic way.
    let mut lock: Option<File> = None;
    match name {
        "locked_target" => lock = Some(open_without_delete_sharing(&files.target)?),
        "locked_replacement" => lock = Some(open_without_delete_sharing(&files.temp)?),
        "readonly_target" => {
            let mut permissions = fs::metadata(&files.target)
                .map_err(|error| {
                    Fail::from_io(&format!("metadata {}", files.target.display()), &error)
                })?
                .permissions();
            permissions.set_readonly(true);
            fs::set_permissions(&files.target, permissions).map_err(|error| {
                Fail::from_io(&format!("set_readonly {}", files.target.display()), &error)
            })?;
        }
        _ => {}
    }

    let outcome = CallOutcome::from_win32(replace_file_w(
        &files.target,
        &files.temp,
        Some(&files.backup),
    ));
    let target_after = describe_file(&files.target)?;
    let temp_after = describe_file(&files.temp)?;
    let backup_after = describe_file(&files.backup)?;
    let target_sha_after = target_after.get("sha256").and_then(Value::as_str);
    let target_class_after = classify_hash(target_sha_after, &journal);

    // Release locks before journal recovery, as a crash + restart would.
    drop(lock);
    let recovery = recover_at(&files.journal)?;
    let observed_code = outcome.win32_code;
    let triggered = observed_code.filter(|code| is_replace_failure_1175_1177(*code));
    let mapping = observed_code.map(replace_failure_info_json);

    // The live journal now contains the terminal state written by recovery.
    journal.state = recovery
        .get("state_after")
        .and_then(Value::as_str)
        .unwrap_or_default()
        .to_string();

    Ok(json!({
        "name": name,
        "description": description,
        "scenario_dir": path_string(&case_dir),
        "journal_path": path_string(&files.journal),
        "db_path": path_string(&files.db),
        "pre_replace": {
            "target_original_identity": base.original_identity.to_json(),
            "replacement_pre_replace_identity": base.replacement_identity.as_ref().map(Identity::to_json),
            "backup_before": backup_before,
            "db_before": base.old_db.to_json(),
            "journal_state_before": STATE_REPLACING,
        },
        "replace_file_w": outcome.to_json(),
        "replace_failure_mapping": mapping,
        "triggered_1175_1177_code": triggered,
        "file_states_after_replace": {
            "target": target_after,
            "temp": temp_after,
            "backup": backup_after,
            "target_hash_class": target_class_after,
        },
        "recovery": recovery,
    }))
}

fn run_cross_volume_backup_case(work: &Path, other_volume: Option<&Path>) -> ProbeResult<Value> {
    let name = "backup_on_other_volume";
    let other_volume = match other_volume {
        None => {
            return Ok(json!({
                "name": name,
                "skipped": true,
                "reason": "--other-volume was not provided; cross-volume backup check skipped",
            }));
        }
        Some(path) if !path.is_dir() => {
            return Ok(json!({
                "name": name,
                "skipped": true,
                "reason": format!("--other-volume directory does not exist or is not a directory: {}", path.display()),
                "other_volume": path_string(path),
            }));
        }
        Some(path) => path,
    };
    let other_root = other_volume.join("pm-s2-03-replace-failure");
    let other_case = other_root.join(name);
    if other_case.exists() {
        fs::remove_dir_all(&other_case).map_err(|error| {
            Fail::from_io(
                &format!(
                    "remove old other-volume scenario dir {}",
                    other_case.display()
                ),
                &error,
            )
        })?;
    }
    fs::create_dir_all(&other_case).map_err(|error| {
        Fail::from_io(&format!("create_dir_all {}", other_case.display()), &error)
    })?;
    let other_backup = other_case.join("other_volume_backup.bak");
    let case_dir = work.join(name);
    let base = prepare_scenario_base(&case_dir, Some(other_backup.clone()), true)?;
    let files = &base.files;

    let target_volume = identity_volume_serial(&files.target)?;
    let marker = other_case.join("volume_probe.tmp");
    write_synced(&marker, b"volume probe")?;
    let other_volume_serial = identity_volume_serial(&marker)?;
    remove_if_exists(&marker)?;
    if target_volume == other_volume_serial {
        return Ok(json!({
            "name": name,
            "skipped": true,
            "reason": "--other-volume resolves to the same volume serial as the target; not a cross-volume backup",
            "other_volume": path_string(other_volume),
            "other_case_dir": path_string(&other_case),
            "target_volume_serial_number": target_volume,
            "other_volume_serial_number": other_volume_serial,
        }));
    }

    let outcome = CallOutcome::from_win32(replace_file_w(
        &files.target,
        &files.temp,
        Some(&files.backup),
    ));
    let target_after = describe_file(&files.target)?;
    let temp_after = describe_file(&files.temp)?;
    let backup_after = describe_file(&files.backup)?;
    let target_sha_after = target_after.get("sha256").and_then(Value::as_str);
    let target_class_after = classify_hash(target_sha_after, &base.journal);
    let recovery = recover_at(&files.journal)?;
    let observed_code = outcome.win32_code;
    let triggered = observed_code.filter(|code| is_replace_failure_1175_1177(*code));
    let mapping = observed_code.map(replace_failure_info_json);

    Ok(json!({
        "name": name,
        "skipped": false,
        "description": "Target and replacement are in --dir; the backup path is on a different volume (ReplaceFileW requires backup, replaced and replacement files to share a volume).",
        "scenario_dir": path_string(&case_dir),
        "other_case_dir": path_string(&other_case),
        "journal_path": path_string(&files.journal),
        "db_path": path_string(&files.db),
        "target_volume_serial_number": target_volume,
        "other_volume_serial_number": other_volume_serial,
        "pre_replace": {
            "target_original_identity": base.original_identity.to_json(),
            "replacement_pre_replace_identity": base.replacement_identity.as_ref().map(Identity::to_json),
            "backup_before": describe_file(&files.backup)?,
            "db_before": base.old_db.to_json(),
            "journal_state_before": STATE_REPLACING,
        },
        "replace_file_w": outcome.to_json(),
        "replace_failure_mapping": mapping,
        "triggered_1175_1177_code": triggered,
        "file_states_after_replace": {
            "target": target_after,
            "temp": temp_after,
            "backup": backup_after,
            "target_hash_class": target_class_after,
        },
        "recovery": recovery,
    }))
}

fn cmd_replace_failure_tests(dir_arg: &str, other_volume_arg: Option<&str>) -> ProbeResult<Value> {
    let (base, work) = prepare_suite_workdir(dir_arg, "replace-failure-tests")?;
    let other_volume = match other_volume_arg {
        Some(text) => Some(absolute_path(Path::new(text))?),
        None => None,
    };
    let cases = [
        (
            "missing_replacement",
            "No replacement/temp file exists when ReplaceFileW is called.",
        ),
        (
            "locked_target",
            "Target is held open with FILE_SHARE_READ only (no write/delete sharing) during ReplaceFileW.",
        ),
        (
            "locked_replacement",
            "Replacement/temp is held open with FILE_SHARE_READ only (no write/delete sharing) during ReplaceFileW.",
        ),
        (
            "readonly_target",
            "Target has the read-only attribute set when ReplaceFileW is called.",
        ),
        (
            "existing_backup",
            "A file already exists at the backup path before ReplaceFileW is called.",
        ),
    ];
    let mut scenarios = Vec::new();
    for (name, description) in cases {
        scenarios.push(run_replace_failure_case(&work, name, description)?);
    }
    scenarios.push(run_cross_volume_backup_case(
        &work,
        other_volume.as_deref(),
    )?);

    let observed_codes: Vec<u64> = scenarios
        .iter()
        .filter_map(|scenario| {
            scenario
                .get("triggered_1175_1177_code")
                .and_then(Value::as_u64)
        })
        .collect();
    let documented_codes = json!({
        "1175": replace_failure_info_json(1175),
        "1176": replace_failure_info_json(1176),
        "1177": replace_failure_info_json(1177),
    });
    Ok(json!({
        "ok": true,
        "probe": PROBE_NAME,
        "command": "replace-failure-tests",
        "dir": path_string(&base),
        "work_dir": path_string(&work),
        "documented_failure_codes": documented_codes,
        "observed_1175_1177_codes": observed_codes,
        "scenarios": scenarios,
        "notes": [
            "Only codes listed in observed_1175_1177_codes were actually returned by ReplaceFileW in this run. The 1175/1176/1177 entries are deterministic mapping + unit tests, not a claim that those codes were triggered.",
            "ReplaceFileW is not treated as atomic. Each scenario leaves the journal in replacing and then runs the same journal+hash recovery as `recover`: written target -> roll forward; original target -> failed with original intact; unknown target + original-hash backup -> restore backup; otherwise keep files and report recovery_failed.",
            "Scenarios operate on generated copies only (target, temp, backup, fake DB and journal under the suite directory).",
        ],
        "scanner_exclusion_note": SCANNER_EXCLUSION_NOTE,
    }))
}

// ---------------------------------------------------------------------------
// CLI parsing and output
// ---------------------------------------------------------------------------

fn next_arg(args: &[String], index: &mut usize, flag: &str) -> ProbeResult<String> {
    *index += 1;
    args.get(*index)
        .cloned()
        .ok_or_else(|| Fail::new(format!("{flag} requires a value")))
}

fn parse_run_args(args: &[String]) -> ProbeResult<(String, String)> {
    let mut dir = None;
    let mut crash = None;
    let mut index = 0;
    while index < args.len() {
        match args[index].as_str() {
            "--dir" => dir = Some(next_arg(args, &mut index, "--dir")?),
            "--crash" => crash = Some(next_arg(args, &mut index, "--crash")?),
            other => return Err(Fail::new(format!("unexpected argument `{other}` for run"))),
        }
        index += 1;
    }
    let dir = dir.ok_or_else(|| Fail::new("run requires --dir <dir>"))?;
    Ok((dir, crash.unwrap_or_else(|| "none".to_string())))
}

fn parse_dir_required(args: &[String], command: &str) -> ProbeResult<String> {
    let mut dir = None;
    let mut index = 0;
    while index < args.len() {
        if args[index] == "--dir" {
            dir = Some(next_arg(args, &mut index, "--dir")?);
        } else {
            return Err(Fail::new(format!(
                "unexpected argument `{}` for {command}",
                args[index]
            )));
        }
        index += 1;
    }
    dir.ok_or_else(|| Fail::new(format!("{command} requires --dir <dir>")))
}

fn parse_dir_and_other(args: &[String], command: &str) -> ProbeResult<(String, Option<String>)> {
    let mut dir = None;
    let mut other = None;
    let mut index = 0;
    while index < args.len() {
        match args[index].as_str() {
            "--dir" => dir = Some(next_arg(args, &mut index, "--dir")?),
            "--other-volume" => other = Some(next_arg(args, &mut index, "--other-volume")?),
            unexpected => {
                return Err(Fail::new(format!(
                    "unexpected argument `{unexpected}` for {command}"
                )));
            }
        }
        index += 1;
    }
    let dir = dir.ok_or_else(|| Fail::new(format!("{command} requires --dir <dir>")))?;
    Ok((dir, other))
}

fn parse_path_arg(args: &[String]) -> ProbeResult<String> {
    let mut path = None;
    let mut index = 0;
    while index < args.len() {
        if args[index] == "--path" {
            path = Some(next_arg(args, &mut index, "--path")?);
        } else {
            return Err(Fail::new(format!(
                "unexpected argument `{}` for identity",
                args[index]
            )));
        }
        index += 1;
    }
    path.ok_or_else(|| Fail::new("identity requires --path <file>"))
}

fn emit_json(value: &Value) {
    let stdout = std::io::stdout();
    let mut lock = stdout.lock();
    let _ = serde_json::to_writer(&mut lock, value);
    let _ = lock.write_all(b"\n");
    let _ = lock.flush();
}

/// Emit the checkpoint JSON document, then hard-abort the process. All journal / DB /
/// target writes have already been fsynced (write_synced / atomic_write_bytes).
fn emit_and_abort(value: &Value) -> ! {
    emit_json(value);
    std::process::abort();
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let command = args.first().cloned().unwrap_or_default();
    let result: ProbeResult<Value> = match command.as_str() {
        "run" => parse_run_args(&args[1..]).and_then(|(dir, crash)| cmd_run(&dir, &crash)),
        "recover" => parse_dir_required(&args[1..], "recover").and_then(|dir| cmd_recover(&dir)),
        "rename-tests" => parse_dir_and_other(&args[1..], "rename-tests")
            .and_then(|(dir, other)| cmd_rename_tests(&dir, other.as_deref())),
        "replace-failure-tests" => parse_dir_and_other(&args[1..], "replace-failure-tests")
            .and_then(|(dir, other)| cmd_replace_failure_tests(&dir, other.as_deref())),
        "identity" => parse_path_arg(&args[1..]).and_then(|path| cmd_identity(&path)),
        "help" | "--help" | "-h" => {
            Ok(json!({ "ok": true, "probe": PROBE_NAME, "command": "help", "usage": USAGE }))
        }
        _ => Err(Fail::new(format!(
            "unknown or missing subcommand `{command}`; expected run|recover|rename-tests|replace-failure-tests|identity"
        ))),
    };
    match result {
        Ok(document) => {
            let ok = document.get("ok").and_then(Value::as_bool).unwrap_or(true);
            emit_json(&document);
            if ok {
                ExitCode::SUCCESS
            } else {
                ExitCode::from(1)
            }
        }
        Err(error) => {
            emit_json(&json!({
                "ok": false,
                "probe": PROBE_NAME,
                "command": command,
                "error": error.to_json(),
                "usage": USAGE,
            }));
            ExitCode::from(1)
        }
    }
}

// ---------------------------------------------------------------------------
// Unit tests (bin target): SHA-256 vectors, failure mapping, identity parsing
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sha256_matches_known_vectors() {
        assert_eq!(
            sha256_hex_str("abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
        assert_eq!(
            sha256_hex_str(""),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        );
        assert_eq!(
            sha256_hex_str("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
            "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
        );
        let million_a = "a".repeat(1_000_000);
        assert_eq!(
            sha256_hex_str(&million_a),
            "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0"
        );
    }

    #[test]
    fn replace_failure_mapping_covers_1175_1177() {
        let remove = classify_replace_failure(1175);
        assert_eq!(remove.code, 1175);
        assert_eq!(remove.name, "ERROR_UNABLE_TO_REMOVE_REPLACED");
        assert_eq!(remove.class, ReplaceFailureClass::UnableToRemoveReplaced);
        assert!(
            remove
                .documented_state
                .contains("replaced file could not be deleted")
        );

        let move_replacement = classify_replace_failure(1176);
        assert_eq!(move_replacement.code, 1176);
        assert_eq!(move_replacement.name, "ERROR_UNABLE_TO_MOVE_REPLACEMENT");
        assert_eq!(
            move_replacement.class,
            ReplaceFailureClass::UnableToMoveReplacement
        );
        assert!(
            move_replacement
                .documented_state
                .contains("replacement file could not be renamed")
        );

        let move_replacement_2 = classify_replace_failure(1177);
        assert_eq!(move_replacement_2.code, 1177);
        assert_eq!(
            move_replacement_2.name,
            "ERROR_UNABLE_TO_MOVE_REPLACEMENT_2"
        );
        assert_eq!(
            move_replacement_2.class,
            ReplaceFailureClass::UnableToMoveReplacement2
        );
        assert!(
            move_replacement_2
                .documented_state
                .contains("inherited streams/attributes")
        );

        for info in [remove, move_replacement, move_replacement_2] {
            assert_eq!(info.recovery_rule, HASH_RECOVERY_RULE);
            assert!(info.recovery_rule.contains("written_sha256"));
            assert!(info.recovery_rule.contains("original_sha256"));
            assert!(info.recovery_rule.contains("recovery_failed"));
            assert!(info.recovery_rule.contains("No atomic guarantee"));
            assert!(is_replace_failure_1175_1177(info.code));
        }

        let other = classify_replace_failure(2);
        assert_eq!(other.code, 2);
        assert_eq!(other.name, "ERROR_FILE_NOT_FOUND");
        assert_eq!(other.class, ReplaceFailureClass::Other);
        assert!(!is_replace_failure_1175_1177(2));
        assert!(
            other
                .recovery_rule
                .contains("Decide from the journal and content hashes")
        );
        let json = replace_failure_info_json(1177);
        assert_eq!(json["code"], 1177);
        assert_eq!(json["atomicity_guaranteed"], false);
        assert_eq!(json["class"], "unable_to_move_replacement_2");
    }

    #[test]
    fn identity_hex_and_json_roundtrip() {
        let identity = Identity::from_parts(
            0x0123_4567_89ab_cdef,
            [
                0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd,
                0xee, 0xff,
            ],
        );
        assert_eq!(identity.file_id_hex(), "00112233445566778899aabbccddeeff");
        let json = identity.to_json();
        assert_eq!(json["volume_serial_number"], 0x0123_4567_89ab_cdef_u64);
        assert_eq!(json["volume_serial_hex"], "0x0123456789ABCDEF");
        assert_eq!(json["file_id_hex"], "00112233445566778899aabbccddeeff");
        assert_eq!(
            json["file_id_decimal"],
            u128::from_be_bytes(identity.file_id).to_string()
        );
        assert_eq!(Identity::from_json(&json).expect("identity json"), identity);
        assert!(parse_file_id_hex("abcd").is_err());
        assert!(parse_file_id_hex("zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz").is_err());
    }

    #[test]
    fn hash_classification_is_content_based() {
        let journal = Journal {
            state: STATE_REPLACING.to_string(),
            track_id: TRACK_ID.to_string(),
            original_title: ORIGINAL_TITLE.to_string(),
            new_title: NEW_TITLE.to_string(),
            original_metadata_version: 1,
            new_metadata_version: 2,
            original_sha256: sha256_hex_str(ORIGINAL_CONTENT),
            written_sha256: sha256_hex_str(NEW_CONTENT),
            original_identity: Identity::from_parts(1, [1u8; 16]),
            replacement_identity: None,
            final_identity: None,
            target_path: PathBuf::from("target"),
            temp_path: PathBuf::from("temp"),
            backup_path: PathBuf::from("backup"),
            db_path: PathBuf::from("db"),
        };
        assert_eq!(
            classify_hash(Some(&journal.original_sha256), &journal),
            "original"
        );
        assert_eq!(
            classify_hash(Some(&journal.written_sha256), &journal),
            "written"
        );
        assert_eq!(classify_hash(Some("deadbeef"), &journal), "unknown");
        assert_eq!(classify_hash(None, &journal), "missing");
    }
}
