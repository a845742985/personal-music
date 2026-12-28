//! S2-03 integration tests: spawn the real pm-writeback-probe binary.
//!
//! Every test works on generated copies under build/pm-test-tmp/s2-03-* (relative
//! to the repository root) and removes them on drop. No real library, database or
//! user audio file is read or written. Set PM_S2_03_KEEP_TMP=1 to keep the temp
//! directories for debugging. Cross-volume checks use PM_S2_03_OTHER_VOLUME or,
//! by default, D:\toolchains\cache and are skipped (with a note) if unavailable.

use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitStatus, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use serde_json::{Value, json};

const PROBE_BIN: &str = env!("CARGO_BIN_EXE_pm-writeback-probe");
const ORIGINAL_CONTENT: &str =
    "pm-s2-03 original audio payload | track=track-s2-03-probe | metadata_version=1\n";
const NEW_CONTENT: &str = "pm-s2-03 replacement audio payload | track=track-s2-03-probe | metadata_version=2 | title=S2-03 New Title\n";
// Independently computed with Windows Get-FileHash (SHA-256) for the two strings above.
const ORIGINAL_SHA256: &str = "698c41c210715cab77e7008394fef9a016323421f08842900407ef21d1b15496";
const NEW_SHA256: &str = "e5c7fb3845eb16586652a0710b71f345fa67ebc3472456b3d91fafe072bac659";
const TRACK_ID: &str = "track-s2-03-probe";
const ORIGINAL_TITLE: &str = "S2-03 Original Title";
const NEW_TITLE: &str = "S2-03 New Title";
const TARGET_FILE: &str = "probe-track.flac";
const TEMP_FILE: &str = "probe-track.flac.tmp";
const BACKUP_FILE: &str = "probe-track.flac.bak";
const JOURNAL_FILE: &str = "writeback.journal.json";
const DB_FILE: &str = "probe-library.db.json";
const PROBE_TIMEOUT: Duration = Duration::from_secs(30);

static NEXT_ID: AtomicU64 = AtomicU64::new(0);

fn normalized_test_base() -> PathBuf {
    let raw = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("build")
        .join("pm-test-tmp");
    fs::create_dir_all(&raw).expect("create build/pm-test-tmp");
    let canonical = fs::canonicalize(&raw).unwrap_or(raw);
    let text = canonical.to_string_lossy().into_owned();
    match text.strip_prefix(r"\\?\") {
        Some(stripped) => PathBuf::from(stripped),
        None => canonical,
    }
}

fn other_volume_test_base() -> Option<PathBuf> {
    let root = match std::env::var_os("PM_S2_03_OTHER_VOLUME") {
        Some(value) => PathBuf::from(value),
        None => {
            let default = PathBuf::from(r"D:\toolchains\cache");
            if !default.is_dir() {
                return None;
            }
            default
        }
    };
    if !root.is_dir() {
        return None;
    }
    Some(root.join("pm-test-tmp"))
}

/// Probe-owned temp directory, removed on drop (unless PM_S2_03_KEEP_TMP is set).
struct TempDir {
    path: PathBuf,
    keep: bool,
}

impl TempDir {
    fn new(label: &str) -> Self {
        let base = normalized_test_base();
        Self::new_in(&base, label)
    }

    fn new_in(base: &Path, label: &str) -> Self {
        fs::create_dir_all(base).expect("create temp base");
        let sequence = NEXT_ID.fetch_add(1, Ordering::SeqCst);
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_nanos();
        let path = base.join(format!(
            "s2-03-{label}-{}-{sequence}-{nanos}",
            std::process::id()
        ));
        fs::create_dir_all(&path).expect("create test temp directory");
        Self {
            path,
            keep: std::env::var_os("PM_S2_03_KEEP_TMP").is_some(),
        }
    }

    fn path(&self) -> &Path {
        &self.path
    }

    fn child(&self, name: &str) -> PathBuf {
        self.path.join(name)
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        if !self.keep {
            let _ = fs::remove_dir_all(&self.path);
        }
    }
}

fn path_text(path: &Path) -> String {
    path.to_str().expect("UTF-8 test path").to_string()
}

struct ProbeRun {
    status: ExitStatus,
    stdout: String,
    stderr: String,
    json: Value,
}

/// Spawn the real binary, drain stdout/stderr concurrently (the JSON reports are
/// larger than a Windows pipe buffer), and enforce a hard timeout so an aborting
/// child can never hang the test run.
fn run_probe(args: &[&str]) -> ProbeRun {
    let mut child = Command::new(PROBE_BIN)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap_or_else(|error| panic!("spawn {PROBE_BIN} with {args:?}: {error}"));
    let mut stdout_pipe = child.stdout.take().expect("child stdout pipe");
    let mut stderr_pipe = child.stderr.take().expect("child stderr pipe");
    let stdout_reader = std::thread::spawn(move || {
        let mut bytes = Vec::new();
        let _ = stdout_pipe.read_to_end(&mut bytes);
        bytes
    });
    let stderr_reader = std::thread::spawn(move || {
        let mut bytes = Vec::new();
        let _ = stderr_pipe.read_to_end(&mut bytes);
        bytes
    });
    let deadline = Instant::now() + PROBE_TIMEOUT;
    let status = loop {
        match child.try_wait().expect("try_wait on probe child") {
            Some(status) => break status,
            None if Instant::now() >= deadline => {
                let _ = child.kill();
                let _ = child.wait();
                panic!("probe process did not finish within {PROBE_TIMEOUT:?}: args={args:?}");
            }
            None => std::thread::sleep(Duration::from_millis(20)),
        }
    };
    let stdout_bytes = stdout_reader.join().expect("stdout reader thread");
    let stderr_bytes = stderr_reader.join().expect("stderr reader thread");
    let stdout = String::from_utf8_lossy(&stdout_bytes).into_owned();
    let stderr = String::from_utf8_lossy(&stderr_bytes).into_owned();
    let trimmed = stdout.trim();
    let json = if trimmed.is_empty() {
        Value::Null
    } else {
        serde_json::from_str(trimmed).unwrap_or_else(|error| {
            panic!(
                "stdout of {args:?} is not exactly one JSON document: {error}\nstdout: {stdout}\nstderr: {stderr}"
            )
        })
    };
    ProbeRun {
        status,
        stdout,
        stderr,
        json,
    }
}

impl ProbeRun {
    fn success(self) -> Value {
        assert!(
            self.status.success(),
            "expected success, exit={:?}\nstdout: {}\nstderr: {}",
            self.status.code(),
            self.stdout,
            self.stderr
        );
        assert_eq!(self.json["ok"], true, "unexpected JSON: {}", self.stdout);
        self.json
    }

    fn failed_exit(self) -> Value {
        assert!(
            !self.status.success(),
            "expected a non-zero exit, got {:?}\nstdout: {}\nstderr: {}",
            self.status.code(),
            self.stdout,
            self.stderr
        );
        self.json
    }
}

fn read_json(path: &Path) -> Value {
    let text =
        fs::read_to_string(path).unwrap_or_else(|error| panic!("read {}: {error}", path.display()));
    serde_json::from_str(&text)
        .unwrap_or_else(|error| panic!("parse {}: {error}\n{text}", path.display()))
}

fn identify(path: &Path) -> Value {
    let text = path_text(path);
    run_probe(&["identity", "--path", &text]).success()
}

fn read_db(dir: &Path) -> Value {
    read_json(&dir.join(DB_FILE))
}

/// Rewrite the fake DB back to the old (version 1) record to exercise the
/// finalizing + old-DB recovery branches that the two crash points do not produce.
fn write_old_db(dir: &Path, original_identity: &Value) {
    let old_db = json!({
        "track_id": TRACK_ID,
        "title": ORIGINAL_TITLE,
        "metadata_version": 1,
        "file_id": original_identity,
        "content_sha256": ORIGINAL_SHA256,
    });
    fs::write(
        dir.join(DB_FILE),
        serde_json::to_vec_pretty(&old_db).expect("serialize old DB"),
    )
    .expect("write old DB");
}

/// Write the new (version 2) DB record while the journal is still non-terminal,
/// to exercise the defensive branches that the two real crash points do not produce.
fn write_new_db(dir: &Path, final_identity: &Value) {
    let new_db = json!({
        "track_id": TRACK_ID,
        "title": NEW_TITLE,
        "metadata_version": 2,
        "file_id": final_identity,
        "content_sha256": NEW_SHA256,
    });
    fs::write(
        dir.join(DB_FILE),
        serde_json::to_vec_pretty(&new_db).expect("serialize new DB"),
    )
    .expect("write new DB");
}

fn find_scenario<'a>(doc: &'a Value, name: &str) -> &'a Value {
    doc["scenarios"]
        .as_array()
        .unwrap_or_else(|| panic!("scenarios array missing in {doc}"))
        .iter()
        .find(|scenario| scenario["name"].as_str() == Some(name))
        .unwrap_or_else(|| panic!("scenario [{name}] missing"))
}

fn sha_text(value: &Value) -> &str {
    value.as_str().expect("expected a JSON string")
}

// ---------------------------------------------------------------------------
// 1. Normal run: ReplaceFileW / FILE_ID_INFO identity + backup consumed
// ---------------------------------------------------------------------------

#[test]
fn normal_run_replaces_target_identity_and_commits_db_once() {
    let tmp = TempDir::new("normal");
    let state_dir = tmp.child("state");
    let state_text = path_text(&state_dir);

    // FILE_ID_INFO on a hand-written file: 128-bit FileId (32 hex chars) + volume serial, stable across opens.
    let handwritten = tmp.child("handwritten.bin");
    fs::write(&handwritten, b"abc").expect("write handwritten file");
    let first = identify(&handwritten);
    let second = identify(&handwritten);
    assert_eq!(
        first["content_sha256"],
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    );
    let first_id = sha_text(&first["identity"]["file_id_hex"]);
    assert_eq!(first_id.len(), 32, "128-bit FileId must be 32 hex chars");
    assert!(
        first_id
            .chars()
            .all(|character| character.is_ascii_hexdigit())
    );
    assert!(
        first["identity"]["volume_serial_number"]
            .as_u64()
            .unwrap_or(0)
            > 0
    );
    assert_eq!(
        first["identity"]["file_id_hex"],
        second["identity"]["file_id_hex"]
    );
    assert_eq!(
        first["identity"]["volume_serial_number"],
        second["identity"]["volume_serial_number"]
    );
    assert!(
        !first["identity"]["file_id_decimal"]
            .as_str()
            .unwrap_or_default()
            .is_empty()
    );

    let run = run_probe(&["run", "--dir", &state_text, "--crash", "none"]).success();
    assert_eq!(run["phase"], "completed");
    assert_eq!(run["journal_state"], "completed");
    assert_eq!(run["completed"], true);
    assert_eq!(run["original_sha256"], ORIGINAL_SHA256);
    assert_eq!(run["written_sha256"], NEW_SHA256);
    for check in [
        "replace_succeeded",
        "target_content_matches_written_sha256",
        "target_identity_equals_replacement_pre_replace_identity",
        "target_identity_differs_from_original",
        "backup_content_matches_original_sha256",
        "backup_identity_equals_original_identity",
        "replacement_path_consumed",
        "backup_created",
    ] {
        assert_eq!(run["checks"][check], true, "check [{check}] failed: {run}");
    }

    let original_id = sha_text(&run["original_identity"]["file_id_hex"]).to_string();
    let replacement_id = sha_text(&run["replacement_identity"]["file_id_hex"]).to_string();
    let final_id = sha_text(&run["final_identity"]["file_id_hex"]).to_string();
    assert_eq!(original_id.len(), 32);
    assert_eq!(replacement_id.len(), 32);
    assert_ne!(
        original_id, replacement_id,
        "replacement must have its own FileId"
    );
    assert_eq!(
        final_id, replacement_id,
        "target must end up with the replacement FileId"
    );
    assert_ne!(final_id, original_id);
    assert_eq!(
        run["original_identity"]["volume_serial_number"],
        run["replacement_identity"]["volume_serial_number"],
        "target and replacement must be on the same volume"
    );
    assert_eq!(
        run["original_identity"]["volume_serial_number"],
        run["final_identity"]["volume_serial_number"]
    );
    assert_eq!(
        run["backup_after_replace"]["identity"]["file_id_hex"],
        original_id
    );
    assert_eq!(run["backup_after_replace"]["sha256"], ORIGINAL_SHA256);
    assert_eq!(
        run["target_after_replace"]["identity"]["file_id_hex"],
        replacement_id
    );
    assert_eq!(run["target_after_replace"]["sha256"], NEW_SHA256);
    assert_eq!(
        run["temp_after_replace"]["exists"], false,
        "replacement path must be consumed"
    );

    // Persisted files after normal completion.
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        NEW_CONTENT.as_bytes()
    );
    assert!(!state_dir.join(TEMP_FILE).exists());
    assert!(!state_dir.join(BACKUP_FILE).exists());
    let db = read_db(&state_dir);
    assert_eq!(db["metadata_version"], 2);
    assert_eq!(db["title"], NEW_TITLE);
    assert_eq!(db["track_id"], TRACK_ID);
    assert_eq!(db["content_sha256"], NEW_SHA256);
    assert_eq!(db["file_id"]["file_id_hex"], final_id);
    let journal = read_json(&state_dir.join(JOURNAL_FILE));
    assert_eq!(journal["state"], "completed");
    assert_eq!(journal["final_identity"]["file_id_hex"], final_id);
    assert_eq!(journal["original_identity"]["file_id_hex"], original_id);
    assert_eq!(journal["original_sha256"], ORIGINAL_SHA256);
    assert_eq!(journal["written_sha256"], NEW_SHA256);
    let target_now = identify(&state_dir.join(TARGET_FILE));
    assert_eq!(target_now["identity"]["file_id_hex"], final_id);
    assert_eq!(target_now["content_sha256"], NEW_SHA256);

    // A terminal journal must never be re-applied: recover is a no-op.
    let recovered = run_probe(&["recover", "--dir", &state_text]).success();
    assert_eq!(recovered["action"], "already_terminal");
    assert_eq!(recovered["state_before"], "completed");
    assert_eq!(recovered["state_after"], "completed");
    assert_eq!(recovered["db_version_after"], 2);
    assert_eq!(recovered["db_changed"], false);
    assert_eq!(read_db(&state_dir)["metadata_version"], 2);
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        NEW_CONTENT.as_bytes()
    );
}

// ---------------------------------------------------------------------------
// 2. Checkpoint A: abort after ReplaceFileW, before DB commit -> roll forward
// ---------------------------------------------------------------------------

#[test]
fn checkpoint_a_after_replace_before_db_rolls_forward_exactly_once() {
    let tmp = TempDir::new("checkpoint-a");
    let state_dir = tmp.child("state");
    let state_text = path_text(&state_dir);

    let crashed = run_probe(&[
        "run",
        "--dir",
        &state_text,
        "--crash",
        "after-replace-before-db",
    ]);
    assert!(
        !crashed.status.success(),
        "checkpoint A child must really abort (exit={:?})",
        crashed.status.code()
    );
    let doc = crashed.json;
    assert_eq!(doc["crash_checkpoint"], "after-replace-before-db");
    assert_eq!(doc["phase"], "after_replace_before_db_commit");
    assert_eq!(doc["journal_state"], "replacing");
    assert_eq!(doc["db_on_disk"]["metadata_version"], 1);
    assert_eq!(doc["checks"]["replace_succeeded"], true);
    let original_id = sha_text(&doc["original_identity"]["file_id_hex"]).to_string();
    let replacement_id = sha_text(&doc["replacement_identity"]["file_id_hex"]).to_string();
    let final_id = sha_text(&doc["final_identity"]["file_id_hex"]).to_string();
    assert_eq!(final_id, replacement_id);
    assert_ne!(final_id, original_id);

    // State persisted by the aborted child: target new, backup original, temp consumed, journal replacing, DB old.
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        NEW_CONTENT.as_bytes()
    );
    assert_eq!(
        fs::read(state_dir.join(BACKUP_FILE)).expect("read backup"),
        ORIGINAL_CONTENT.as_bytes()
    );
    assert!(
        !state_dir.join(TEMP_FILE).exists(),
        "replacement path must be consumed"
    );
    let journal = read_json(&state_dir.join(JOURNAL_FILE));
    assert_eq!(journal["state"], "replacing");
    assert_eq!(journal["final_identity"]["file_id_hex"], final_id);
    assert_eq!(journal["original_identity"]["file_id_hex"], original_id);
    let db = read_db(&state_dir);
    assert_eq!(
        db["metadata_version"], 1,
        "DB must still be old at checkpoint A"
    );
    assert_eq!(db["title"], ORIGINAL_TITLE);
    assert_eq!(db["content_sha256"], ORIGINAL_SHA256);
    assert_eq!(db["file_id"]["file_id_hex"], original_id);
    let target_after_crash = identify(&state_dir.join(TARGET_FILE));
    assert_eq!(
        target_after_crash["identity"]["file_id_hex"],
        replacement_id
    );
    assert_eq!(target_after_crash["content_sha256"], NEW_SHA256);

    // A second run must refuse to clobber a non-terminal journal.
    let refused = run_probe(&["run", "--dir", &state_text, "--crash", "none"]).failed_exit();
    assert_eq!(refused["ok"], false);
    assert!(
        refused["error"]["message"]
            .as_str()
            .unwrap_or_default()
            .contains("non-terminal")
    );
    assert_eq!(
        read_json(&state_dir.join(JOURNAL_FILE))["state"],
        "replacing"
    );
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        NEW_CONTENT.as_bytes()
    );

    let recovered = run_probe(&["recover", "--dir", &state_text]).success();
    assert_eq!(recovered["action"], "rolled_forward");
    assert_eq!(recovered["state_before"], "replacing");
    assert_eq!(recovered["state_after"], "completed");
    assert_eq!(recovered["target_hash_class_before"], "written");
    assert_eq!(recovered["db_version_before"], 1);
    assert_eq!(recovered["db_version_after"], 2);
    assert_eq!(recovered["db_changed"], true);
    assert_eq!(recovered["checks"]["target_matches_db_content"], true);
    assert_eq!(recovered["checks"]["target_matches_db_identity"], true);
    assert_eq!(
        recovered["checks"]["journal_final_identity_matches_target"],
        true
    );
    assert_eq!(recovered["backup"]["exists"], false);
    assert_eq!(recovered["temp"]["exists"], false);

    // Final disk state: no half-written target, version was incremented once, identities line up.
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        NEW_CONTENT.as_bytes()
    );
    assert!(!state_dir.join(TEMP_FILE).exists());
    assert!(!state_dir.join(BACKUP_FILE).exists());
    let db = read_db(&state_dir);
    assert_eq!(db["metadata_version"], 2);
    assert_eq!(db["title"], NEW_TITLE);
    assert_eq!(db["content_sha256"], NEW_SHA256);
    assert_eq!(db["file_id"]["file_id_hex"], final_id);
    let journal = read_json(&state_dir.join(JOURNAL_FILE));
    assert_eq!(journal["state"], "completed");
    assert_eq!(journal["final_identity"]["file_id_hex"], final_id);
    let target_now = identify(&state_dir.join(TARGET_FILE));
    assert_eq!(target_now["identity"]["file_id_hex"], final_id);
    assert_eq!(target_now["content_sha256"], NEW_SHA256);

    // Recover again: completed is terminal, DB version must stay exactly 2.
    let again = run_probe(&["recover", "--dir", &state_text]).success();
    assert_eq!(again["action"], "already_terminal");
    assert_eq!(again["state_after"], "completed");
    assert_eq!(again["db_version_after"], 2);
    assert_eq!(again["db_changed"], false);
    assert_eq!(read_db(&state_dir)["metadata_version"], 2);
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        NEW_CONTENT.as_bytes()
    );
}

// ---------------------------------------------------------------------------
// 3. Checkpoint B: abort after DB commit, before cleanup -> cleanup without +1
// ---------------------------------------------------------------------------

#[test]
fn checkpoint_b_after_db_commit_cleans_up_without_double_increment() {
    let tmp = TempDir::new("checkpoint-b");
    let state_dir = tmp.child("state");
    let state_text = path_text(&state_dir);

    let crashed = run_probe(&[
        "run",
        "--dir",
        &state_text,
        "--crash",
        "after-db-before-cleanup",
    ]);
    assert!(
        !crashed.status.success(),
        "checkpoint B child must really abort (exit={:?})",
        crashed.status.code()
    );
    let doc = crashed.json;
    assert_eq!(doc["crash_checkpoint"], "after-db-before-cleanup");
    assert_eq!(doc["phase"], "after_db_commit_before_cleanup");
    assert_eq!(doc["journal_state"], "finalizing");
    assert_eq!(doc["db_on_disk"]["metadata_version"], 2);
    let original_id = sha_text(&doc["original_identity"]["file_id_hex"]).to_string();
    let final_id = sha_text(&doc["final_identity"]["file_id_hex"]).to_string();

    // State persisted by the aborted child: DB new, target new, backup still present, journal finalizing.
    let db = read_db(&state_dir);
    assert_eq!(
        db["metadata_version"], 2,
        "DB must already be committed at checkpoint B"
    );
    assert_eq!(db["title"], NEW_TITLE);
    assert_eq!(db["content_sha256"], NEW_SHA256);
    assert_eq!(db["file_id"]["file_id_hex"], final_id);
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        NEW_CONTENT.as_bytes()
    );
    assert_eq!(
        fs::read(state_dir.join(BACKUP_FILE)).expect("read backup"),
        ORIGINAL_CONTENT.as_bytes()
    );
    assert!(!state_dir.join(TEMP_FILE).exists());
    let journal = read_json(&state_dir.join(JOURNAL_FILE));
    assert_eq!(journal["state"], "finalizing");
    assert_eq!(journal["final_identity"]["file_id_hex"], final_id);
    assert_eq!(journal["original_identity"]["file_id_hex"], original_id);

    let recovered = run_probe(&["recover", "--dir", &state_text]).success();
    assert_eq!(recovered["action"], "completed_after_db_commit");
    assert_eq!(recovered["state_before"], "finalizing");
    assert_eq!(recovered["state_after"], "completed");
    assert_eq!(recovered["target_hash_class_before"], "written");
    assert_eq!(recovered["db_version_before"], 2);
    assert_eq!(
        recovered["db_version_after"], 2,
        "DB version must NOT be incremented a second time"
    );
    assert_eq!(recovered["db_changed"], false);
    assert_eq!(recovered["checks"]["target_matches_db_content"], true);
    assert_eq!(recovered["checks"]["target_matches_db_identity"], true);
    assert_eq!(
        recovered["checks"]["journal_final_identity_matches_target"],
        true
    );
    assert_eq!(recovered["backup"]["exists"], false);
    assert_eq!(recovered["temp"]["exists"], false);

    // Cleanup happened, without touching target/DB content.
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        NEW_CONTENT.as_bytes()
    );
    assert!(!state_dir.join(TEMP_FILE).exists());
    assert!(!state_dir.join(BACKUP_FILE).exists());
    let db = read_db(&state_dir);
    assert_eq!(db["metadata_version"], 2);
    assert_eq!(db["title"], NEW_TITLE);
    assert_eq!(db["content_sha256"], NEW_SHA256);
    assert_eq!(db["file_id"]["file_id_hex"], final_id);
    assert_eq!(
        read_json(&state_dir.join(JOURNAL_FILE))["state"],
        "completed"
    );
    let target_now = identify(&state_dir.join(TARGET_FILE));
    assert_eq!(target_now["identity"]["file_id_hex"], final_id);
    assert_eq!(target_now["content_sha256"], NEW_SHA256);

    let again = run_probe(&["recover", "--dir", &state_text]).success();
    assert_eq!(again["action"], "already_terminal");
    assert_eq!(again["state_after"], "completed");
    assert_eq!(again["db_version_after"], 2);
    assert_eq!(read_db(&state_dir)["metadata_version"], 2);
}

// ---------------------------------------------------------------------------
// 4. Checkpoint A + unknown target + original-hash backup -> rollback from backup
// ---------------------------------------------------------------------------

#[test]
fn unknown_target_with_original_backup_rolls_back_from_backup() {
    let tmp = TempDir::new("rollback");
    let state_dir = tmp.child("state");
    let state_text = path_text(&state_dir);

    let crashed = run_probe(&[
        "run",
        "--dir",
        &state_text,
        "--crash",
        "after-replace-before-db",
    ]);
    assert!(
        !crashed.status.success(),
        "checkpoint A child must really abort"
    );
    let doc = crashed.json;
    let original_id = sha_text(&doc["original_identity"]["file_id_hex"]).to_string();
    let replacement_id = sha_text(&doc["replacement_identity"]["file_id_hex"]).to_string();
    assert_ne!(original_id, replacement_id);

    // Simulate an unknown target state: content matches neither original_sha256 nor written_sha256.
    let tampered = b"tampered/partial bytes that match neither recorded hash";
    fs::write(state_dir.join(TARGET_FILE), tampered).expect("tamper target");
    let tampered_id = identify(&state_dir.join(TARGET_FILE));
    assert_eq!(
        tampered_id["identity"]["file_id_hex"], replacement_id,
        "in-place rewrite keeps the replaced target FileId"
    );
    assert_ne!(tampered_id["content_sha256"], ORIGINAL_SHA256);
    assert_ne!(tampered_id["content_sha256"], NEW_SHA256);
    assert_eq!(
        fs::read(state_dir.join(BACKUP_FILE)).expect("read backup"),
        ORIGINAL_CONTENT.as_bytes()
    );
    assert!(!state_dir.join(TEMP_FILE).exists());

    let recovered = run_probe(&["recover", "--dir", &state_text]).success();
    assert_eq!(recovered["action"], "rolled_back_from_backup");
    assert_eq!(recovered["state_before"], "replacing");
    assert_eq!(recovered["state_after"], "rolled_back");
    assert_eq!(recovered["target_hash_class_before"], "unknown");
    assert_eq!(recovered["backup_was_original_before"], true);
    assert_eq!(recovered["db_version_before"], 1);
    assert_eq!(
        recovered["db_version_after"], 1,
        "DB must stay unchanged on rollback"
    );
    assert_eq!(recovered["db_changed"], false);
    assert_eq!(recovered["checks"]["target_matches_db_content"], true);
    assert_eq!(recovered["checks"]["target_matches_db_identity"], true);
    assert_eq!(recovered["backup"]["exists"], false);
    assert_eq!(recovered["temp"]["exists"], false);

    // Original bytes are back and the original FileId was restored by moving the backup back.
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        ORIGINAL_CONTENT.as_bytes()
    );
    assert!(!state_dir.join(TEMP_FILE).exists());
    assert!(!state_dir.join(BACKUP_FILE).exists());
    let target_now = identify(&state_dir.join(TARGET_FILE));
    assert_eq!(target_now["identity"]["file_id_hex"], original_id);
    assert_eq!(target_now["content_sha256"], ORIGINAL_SHA256);
    let db = read_db(&state_dir);
    assert_eq!(db["metadata_version"], 1);
    assert_eq!(db["title"], ORIGINAL_TITLE);
    assert_eq!(db["content_sha256"], ORIGINAL_SHA256);
    assert_eq!(db["file_id"]["file_id_hex"], original_id);
    assert_eq!(
        read_json(&state_dir.join(JOURNAL_FILE))["state"],
        "rolled_back"
    );

    let again = run_probe(&["recover", "--dir", &state_text]).success();
    assert_eq!(again["action"], "already_terminal");
    assert_eq!(again["state_after"], "rolled_back");
    assert_eq!(again["db_version_after"], 1);
    assert_eq!(again["db_changed"], false);
}

// ---------------------------------------------------------------------------
// 5. Defensive branches: failed_original_intact, redid_db_commit, recovery_failed
// ---------------------------------------------------------------------------

#[test]
fn original_target_after_checkpoint_a_fails_intact_and_cleans_up() {
    let tmp = TempDir::new("failed-intact");
    let state_dir = tmp.child("state");
    let state_text = path_text(&state_dir);
    let crashed = run_probe(&[
        "run",
        "--dir",
        &state_text,
        "--crash",
        "after-replace-before-db",
    ]);
    assert!(!crashed.status.success());
    let original_id = sha_text(&crashed.json["original_identity"]["file_id_hex"]).to_string();

    // Out-of-model tampering: rewrite the target path with original bytes (content hash is now original).
    fs::write(state_dir.join(TARGET_FILE), ORIGINAL_CONTENT)
        .expect("rewrite target with original bytes");
    assert_eq!(
        fs::read(state_dir.join(BACKUP_FILE)).expect("read backup"),
        ORIGINAL_CONTENT.as_bytes()
    );

    let recovered = run_probe(&["recover", "--dir", &state_text]).success();
    assert_eq!(recovered["action"], "failed_original_intact");
    assert_eq!(recovered["state_before"], "replacing");
    assert_eq!(recovered["state_after"], "failed");
    assert_eq!(recovered["db_version_before"], 1);
    assert_eq!(recovered["db_version_after"], 1);
    assert_eq!(recovered["db_changed"], false);
    assert_eq!(recovered["target_hash_class_before"], "original");
    assert_eq!(recovered["backup"]["exists"], false);
    assert_eq!(recovered["temp"]["exists"], false);
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        ORIGINAL_CONTENT.as_bytes()
    );
    assert!(!state_dir.join(BACKUP_FILE).exists());
    assert!(!state_dir.join(TEMP_FILE).exists());
    let db = read_db(&state_dir);
    assert_eq!(db["metadata_version"], 1);
    assert_eq!(db["title"], ORIGINAL_TITLE);
    assert_eq!(db["content_sha256"], ORIGINAL_SHA256);
    assert_eq!(db["file_id"]["file_id_hex"], original_id);
    assert_eq!(read_json(&state_dir.join(JOURNAL_FILE))["state"], "failed");

    let again = run_probe(&["recover", "--dir", &state_text]).success();
    assert_eq!(again["action"], "already_terminal");
    assert_eq!(again["state_after"], "failed");
    assert_eq!(again["db_version_after"], 1);
}

#[test]
fn finalizing_with_old_db_redoes_the_db_commit_exactly_once() {
    let tmp = TempDir::new("redo-db");
    let state_dir = tmp.child("state");
    let state_text = path_text(&state_dir);
    let crashed = run_probe(&[
        "run",
        "--dir",
        &state_text,
        "--crash",
        "after-db-before-cleanup",
    ]);
    assert!(!crashed.status.success());
    let doc = crashed.json;
    let original_identity = doc["original_identity"].clone();
    let final_id = sha_text(&doc["final_identity"]["file_id_hex"]).to_string();

    // Out-of-model: DB is old again while the journal is finalizing and the target is new with backup present.
    write_old_db(&state_dir, &original_identity);
    assert_eq!(read_db(&state_dir)["metadata_version"], 1);
    assert_eq!(
        fs::read(state_dir.join(BACKUP_FILE)).expect("read backup"),
        ORIGINAL_CONTENT.as_bytes()
    );

    let recovered = run_probe(&["recover", "--dir", &state_text]).success();
    assert_eq!(recovered["action"], "redid_db_commit");
    assert_eq!(recovered["state_before"], "finalizing");
    assert_eq!(recovered["state_after"], "completed");
    assert_eq!(recovered["db_version_before"], 1);
    assert_eq!(recovered["db_version_after"], 2);
    assert_eq!(recovered["db_changed"], true);
    assert_eq!(recovered["checks"]["target_matches_db_content"], true);
    assert_eq!(recovered["checks"]["target_matches_db_identity"], true);
    assert_eq!(recovered["backup"]["exists"], false);
    assert_eq!(recovered["temp"]["exists"], false);
    let db = read_db(&state_dir);
    assert_eq!(db["metadata_version"], 2);
    assert_eq!(db["title"], NEW_TITLE);
    assert_eq!(db["content_sha256"], NEW_SHA256);
    assert_eq!(db["file_id"]["file_id_hex"], final_id);
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        NEW_CONTENT.as_bytes()
    );
    assert!(!state_dir.join(BACKUP_FILE).exists());
    assert_eq!(
        read_json(&state_dir.join(JOURNAL_FILE))["state"],
        "completed"
    );

    let again = run_probe(&["recover", "--dir", &state_text]).success();
    assert_eq!(again["action"], "already_terminal");
    assert_eq!(again["db_version_after"], 2);
    assert_eq!(read_db(&state_dir)["metadata_version"], 2);
}

#[test]
fn unknown_target_without_original_backup_reports_failure_and_keeps_files() {
    let tmp = TempDir::new("recovery-failed");
    let state_dir = tmp.child("state");
    let state_text = path_text(&state_dir);
    let crashed = run_probe(&[
        "run",
        "--dir",
        &state_text,
        "--crash",
        "after-replace-before-db",
    ]);
    assert!(!crashed.status.success());
    let original_id = sha_text(&crashed.json["original_identity"]["file_id_hex"]).to_string();

    // Unknown target content and no usable backup: recovery must keep everything and say so.
    fs::write(
        state_dir.join(TARGET_FILE),
        b"unknown target bytes (neither hash)",
    )
    .expect("tamper target");
    fs::remove_file(state_dir.join(BACKUP_FILE)).expect("remove backup");
    let journal_before = read_json(&state_dir.join(JOURNAL_FILE));
    let db_before = read_db(&state_dir);

    let recovered = run_probe(&["recover", "--dir", &state_text]).failed_exit();
    assert_eq!(recovered["ok"], false);
    assert_eq!(recovered["action"], "recovery_failed");
    assert_eq!(recovered["state_before"], "replacing");
    assert_eq!(
        recovered["state_after"], "replacing",
        "journal must stay non-terminal for manual inspection"
    );
    assert_eq!(recovered["target_hash_class_before"], "unknown");
    assert_eq!(recovered["backup_was_original_before"], false);
    assert!(
        recovered["error"].is_object(),
        "failure details must be reported: {recovered}"
    );
    assert_eq!(recovered["db_version_after"], 1);
    assert_eq!(recovered["db_changed"], false);

    // Files are kept as-is (nothing cleaned, nothing committed).
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        b"unknown target bytes (neither hash)"
    );
    assert!(!state_dir.join(BACKUP_FILE).exists());
    assert_eq!(read_json(&state_dir.join(JOURNAL_FILE)), journal_before);
    assert_eq!(read_db(&state_dir), db_before);
    assert_eq!(read_db(&state_dir)["metadata_version"], 1);
    assert_eq!(
        crashed.json["original_identity"]["file_id_hex"],
        original_id
    );
}

#[test]
fn finalizing_with_original_or_unknown_target_follows_the_safe_branches() {
    // (a) finalizing + old DB + original target -> failed_original_intact, cleanup, DB unchanged.
    let tmp = TempDir::new("finalizing-original");
    let state_dir = tmp.child("state");
    let state_text = path_text(&state_dir);
    let crashed = run_probe(&[
        "run",
        "--dir",
        &state_text,
        "--crash",
        "after-db-before-cleanup",
    ]);
    assert!(!crashed.status.success());
    write_old_db(&state_dir, &crashed.json["original_identity"]);
    fs::write(state_dir.join(TARGET_FILE), ORIGINAL_CONTENT)
        .expect("rewrite target with original bytes");
    let recovered = run_probe(&["recover", "--dir", &state_text]).success();
    assert_eq!(recovered["action"], "failed_original_intact");
    assert_eq!(recovered["state_before"], "finalizing");
    assert_eq!(recovered["state_after"], "failed");
    assert_eq!(recovered["db_version_after"], 1);
    assert_eq!(recovered["db_changed"], false);
    assert_eq!(recovered["backup"]["exists"], false);
    assert_eq!(recovered["temp"]["exists"], false);
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        ORIGINAL_CONTENT.as_bytes()
    );
    assert!(!state_dir.join(BACKUP_FILE).exists());
    assert_eq!(read_db(&state_dir)["metadata_version"], 1);
    assert_eq!(read_json(&state_dir.join(JOURNAL_FILE))["state"], "failed");

    // (b) finalizing + old DB + unknown target (even with an original-hash backup) -> recovery_failed, keep files.
    let tmp = TempDir::new("finalizing-unknown");
    let state_dir = tmp.child("state");
    let state_text = path_text(&state_dir);
    let crashed = run_probe(&[
        "run",
        "--dir",
        &state_text,
        "--crash",
        "after-db-before-cleanup",
    ]);
    assert!(!crashed.status.success());
    write_old_db(&state_dir, &crashed.json["original_identity"]);
    fs::write(
        state_dir.join(TARGET_FILE),
        b"unknown target bytes (neither hash)",
    )
    .expect("tamper target");
    let journal_before = read_json(&state_dir.join(JOURNAL_FILE));
    let db_before = read_db(&state_dir);
    let recovered = run_probe(&["recover", "--dir", &state_text]).failed_exit();
    assert_eq!(recovered["ok"], false);
    assert_eq!(recovered["action"], "recovery_failed");
    assert_eq!(recovered["state_before"], "finalizing");
    assert_eq!(recovered["state_after"], "finalizing");
    assert_eq!(recovered["db_version_after"], 1);
    assert!(recovered["error"].is_object());
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        b"unknown target bytes (neither hash)"
    );
    assert_eq!(
        fs::read(state_dir.join(BACKUP_FILE)).expect("read backup"),
        ORIGINAL_CONTENT.as_bytes()
    );
    assert_eq!(read_json(&state_dir.join(JOURNAL_FILE)), journal_before);
    assert_eq!(read_db(&state_dir), db_before);
}

// ---------------------------------------------------------------------------
// 5b. Safety-first branches when the DB already records the new version
// ---------------------------------------------------------------------------

#[test]
fn already_new_db_with_written_target_rolls_forward_without_incrementing() {
    let tmp = TempDir::new("db-new-written");
    let state_dir = tmp.child("state");
    let state_text = path_text(&state_dir);
    let crashed = run_probe(&[
        "run",
        "--dir",
        &state_text,
        "--crash",
        "after-replace-before-db",
    ]);
    assert!(!crashed.status.success());
    let final_identity = crashed.json["final_identity"].clone();
    write_new_db(&state_dir, &final_identity);
    assert_eq!(read_db(&state_dir)["metadata_version"], 2);
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        NEW_CONTENT.as_bytes()
    );

    let recovered = run_probe(&["recover", "--dir", &state_text]).success();
    assert_eq!(recovered["action"], "rolled_forward");
    assert_eq!(recovered["state_before"], "replacing");
    assert_eq!(recovered["state_after"], "completed");
    assert_eq!(recovered["db_version_before"], 2);
    assert_eq!(
        recovered["db_version_after"], 2,
        "DB version must not be incremented again"
    );
    assert_eq!(recovered["db_changed"], false);
    for check in [
        "target_matches_db_content",
        "target_matches_db_identity",
        "journal_final_identity_matches_target",
        "target_matches_written_sha256",
    ] {
        assert_eq!(
            recovered["checks"][check], true,
            "check [{check}] failed: {recovered}"
        );
    }
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        NEW_CONTENT.as_bytes()
    );
    let db = read_db(&state_dir);
    assert_eq!(db["metadata_version"], 2);
    assert_eq!(db["title"], NEW_TITLE);
    assert_eq!(db["content_sha256"], NEW_SHA256);
    assert_eq!(db["file_id"]["file_id_hex"], final_identity["file_id_hex"]);
    assert!(!state_dir.join(BACKUP_FILE).exists());
    assert!(!state_dir.join(TEMP_FILE).exists());
    assert_eq!(
        read_json(&state_dir.join(JOURNAL_FILE))["state"],
        "completed"
    );

    let again = run_probe(&["recover", "--dir", &state_text]).success();
    assert_eq!(again["action"], "already_terminal");
    assert_eq!(again["db_version_after"], 2);
    assert_eq!(read_db(&state_dir)["metadata_version"], 2);
}

#[test]
fn already_new_db_with_original_target_is_recovery_failed_and_keeps_files() {
    // (a) journal replacing, DB already new, target suddenly has the original bytes again.
    let tmp = TempDir::new("db-new-original-replacing");
    let state_dir = tmp.child("state");
    let state_text = path_text(&state_dir);
    let crashed = run_probe(&[
        "run",
        "--dir",
        &state_text,
        "--crash",
        "after-replace-before-db",
    ]);
    assert!(!crashed.status.success());
    let final_identity = crashed.json["final_identity"].clone();
    write_new_db(&state_dir, &final_identity);
    fs::write(state_dir.join(TARGET_FILE), ORIGINAL_CONTENT).expect("rewrite target original");
    let journal_before = read_json(&state_dir.join(JOURNAL_FILE));
    let db_before = read_db(&state_dir);
    let backup_before = fs::read(state_dir.join(BACKUP_FILE)).expect("read backup");

    let recovered = run_probe(&["recover", "--dir", &state_text]).failed_exit();
    assert_eq!(recovered["ok"], false);
    assert_eq!(recovered["action"], "recovery_failed");
    assert_eq!(recovered["state_before"], "replacing");
    assert_eq!(recovered["state_after"], "replacing");
    assert_eq!(recovered["db_version_before"], 2);
    assert_eq!(recovered["db_version_after"], 2);
    assert!(recovered["error"].is_object());
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        ORIGINAL_CONTENT.as_bytes()
    );
    assert_eq!(
        fs::read(state_dir.join(BACKUP_FILE)).expect("read backup"),
        backup_before
    );
    assert_eq!(read_json(&state_dir.join(JOURNAL_FILE)), journal_before);
    assert_eq!(read_db(&state_dir), db_before);
    assert_eq!(read_db(&state_dir)["metadata_version"], 2);

    // (b) journal finalizing, DB already new, target suddenly has the original bytes again.
    let tmp = TempDir::new("db-new-original-finalizing");
    let state_dir = tmp.child("state");
    let state_text = path_text(&state_dir);
    let crashed = run_probe(&[
        "run",
        "--dir",
        &state_text,
        "--crash",
        "after-db-before-cleanup",
    ]);
    assert!(!crashed.status.success());
    assert_eq!(read_db(&state_dir)["metadata_version"], 2);
    fs::write(state_dir.join(TARGET_FILE), ORIGINAL_CONTENT).expect("rewrite target original");
    let journal_before = read_json(&state_dir.join(JOURNAL_FILE));
    let db_before = read_db(&state_dir);
    let backup_before = fs::read(state_dir.join(BACKUP_FILE)).expect("read backup");

    let recovered = run_probe(&["recover", "--dir", &state_text]).failed_exit();
    assert_eq!(recovered["ok"], false);
    assert_eq!(recovered["action"], "recovery_failed");
    assert_eq!(recovered["state_before"], "finalizing");
    assert_eq!(recovered["state_after"], "finalizing");
    assert_eq!(recovered["db_version_before"], 2);
    assert_eq!(recovered["db_version_after"], 2);
    assert!(recovered["error"].is_object());
    assert_eq!(
        fs::read(state_dir.join(TARGET_FILE)).expect("read target"),
        ORIGINAL_CONTENT.as_bytes()
    );
    assert_eq!(
        fs::read(state_dir.join(BACKUP_FILE)).expect("read backup"),
        backup_before
    );
    assert_eq!(journal_before["state"], "finalizing");
    assert_eq!(read_json(&state_dir.join(JOURNAL_FILE)), journal_before);
    assert_eq!(read_db(&state_dir), db_before);
    assert_eq!(read_db(&state_dir)["metadata_version"], 2);
}

// ---------------------------------------------------------------------------
// 6. rename-tests: std::fs::rename overwrite, MoveFileExW no-replace, same volume
// ---------------------------------------------------------------------------

#[test]
fn rename_tests_show_std_rename_overwrites_but_no_replace_primitive_refuses() {
    let tmp = TempDir::new("rename");
    let dir = tmp.child("rename");
    let dir_text = path_text(&dir);
    let doc = run_probe(&["rename-tests", "--dir", &dir_text]).success();
    assert_eq!(doc["command"], "rename-tests");
    let work = PathBuf::from(sha_text(&doc["work_dir"]));
    assert_eq!(work, dir.join("rename-tests"));

    // std::fs::rename(src, existing dst) actually replaces the destination on this Windows machine.
    let std_rename = &doc["scenarios"]["std_fs_rename_overwrite"];
    assert_eq!(std_rename["result"]["ok"], true, "observed: {std_rename}");
    assert_eq!(std_rename["destination_was_overwritten"], true);
    assert_eq!(std_rename["source_exists_after"], false);
    assert_eq!(
        std_rename["destination_sha256_after"],
        std_rename["source_sha256"]
    );
    assert_ne!(
        std_rename["destination_sha256_before"],
        std_rename["destination_sha256_after"]
    );
    assert_eq!(
        fs::read(work.join("std_rename_destination.bin")).expect("read std rename destination"),
        b"std::fs::rename source content (new)"
    );
    assert!(!work.join("std_rename_source.bin").exists());

    // MoveFileExW without MOVEFILE_REPLACE_EXISTING must fail on an existing destination.
    let no_replace = &doc["scenarios"]["move_no_replace_existing_destination"];
    assert_eq!(no_replace["result"]["ok"], false, "observed: {no_replace}");
    let code = no_replace["result"]["win32_code"]
        .as_u64()
        .expect("win32 code recorded");
    assert!(
        code == 183 || code == 80,
        "expected 183 or 80, observed {code}: {no_replace}"
    );
    assert_eq!(no_replace["source_exists_after"], true);
    assert_eq!(no_replace["source_intact"], true);
    assert_eq!(no_replace["destination_unchanged"], true);
    assert_eq!(no_replace["failed_with_expected_code_and_state"], true);
    assert_eq!(
        fs::read(work.join("move_no_replace_existing_destination.bin"))
            .expect("read existing destination"),
        b"existing destination content (must stay unchanged)"
    );
    assert_eq!(
        fs::read(work.join("move_no_replace_source.part")).expect("read source"),
        b"incoming content (must stay at source when destination exists)"
    );

    // Same-volume incoming/<name>.part -> library/<name>.flac works with MoveFileExW(flags=0).
    let same_volume = &doc["scenarios"]["same_volume_part_to_final"];
    assert_eq!(same_volume["same_volume_serial"], true);
    assert_eq!(same_volume["result"]["ok"], true, "observed: {same_volume}");
    assert_eq!(same_volume["moved_ok"], true);
    assert_eq!(same_volume["source_exists_after"], false);
    assert_eq!(
        same_volume["destination_sha256_after"],
        same_volume["source_sha256"]
    );
    let moved_identity = sha_text(&same_volume["destination_identity_after"]["file_id_hex"]);
    assert_eq!(moved_identity.len(), 32);
    assert_eq!(
        fs::read(work.join("library").join("final_track.flac")).expect("read moved file"),
        b"same-volume incoming payload moved with MoveFileExW(flags=0)"
    );
    assert!(!work.join("incoming").join("upload_0001.part").exists());

    // Without --other-volume, cross-volume is explicitly reported as skipped, not silently passed.
    let cross = &doc["scenarios"]["cross_volume_without_copy_allowed"];
    assert_eq!(cross["skipped"], true);
    assert!(
        cross["reason"]
            .as_str()
            .unwrap_or_default()
            .contains("--other-volume")
    );

    // Scanner-exclusion note: .tmp/.bak suffixes; .personal-music-incoming exclusion is S4, not implemented here.
    let note = sha_text(&doc["scanner_exclusion_note"]);
    assert!(note.contains(".tmp"));
    assert!(note.contains(".bak"));
    assert!(note.contains(".personal-music-incoming"));
    assert!(note.contains("S4"));
    assert!(note.contains("NOT implemented"));
    let files: Vec<String> = fs::read_dir(&work)
        .expect("list rename work dir")
        .filter_map(|entry| {
            entry
                .ok()
                .map(|value| value.file_name().to_string_lossy().into_owned())
        })
        .collect();
    assert!(
        files
            .iter()
            .all(|name| !name.ends_with(".flac.tmp") && !name.ends_with(".flac.bak"))
    );
}

// ---------------------------------------------------------------------------
// 7. Cross-volume checks (when a distinct volume is available)
// ---------------------------------------------------------------------------

#[test]
fn cross_volume_move_fails_with_17_and_cross_volume_backup_observes_1175() {
    let Some(other_base) = other_volume_test_base() else {
        eprintln!(
            "SKIP cross-volume checks: no D:\\toolchains\\cache (or PM_S2_03_OTHER_VOLUME) available"
        );
        return;
    };
    let tmp = TempDir::new("cross-rename");
    let other = TempDir::new_in(&other_base, "cross-rename-other");
    let dir_text = path_text(&tmp.child("rename"));
    let other_text = path_text(other.path());
    let doc = run_probe(&[
        "rename-tests",
        "--dir",
        &dir_text,
        "--other-volume",
        &other_text,
    ])
    .success();
    let cross = &doc["scenarios"]["cross_volume_without_copy_allowed"];
    assert_eq!(
        cross["skipped"], false,
        "cross-volume scenario was skipped: {cross}"
    );
    assert_eq!(cross["distinct_volumes"], true);
    assert_ne!(
        cross["source_volume_serial_number"],
        cross["destination_volume_serial_number"]
    );
    assert_eq!(
        cross["result"]["ok"], false,
        "MoveFileExW without MOVEFILE_COPY_ALLOWED must fail across volumes: {cross}"
    );
    assert_eq!(
        cross["result"]["win32_code"], 17,
        "expected ERROR_NOT_SAME_DEVICE: {cross}"
    );
    assert_eq!(cross["failed_with_error_not_same_device_17"], true);
    assert_eq!(cross["source_exists_after"], true);
    assert_eq!(cross["source_intact"], true);
    assert_eq!(cross["destination_exists_after"], false);
    let source_path = PathBuf::from(sha_text(&cross["source_path"]));
    let destination_path = PathBuf::from(sha_text(&cross["destination_path"]));
    assert!(
        source_path.is_file(),
        "cross-volume source must remain intact"
    );
    assert!(
        !destination_path.exists(),
        "cross-volume destination must not appear after a failed move"
    );
    let source_identity = identify(&source_path);
    assert_eq!(
        source_identity["identity"]["volume_serial_number"],
        cross["source_volume_serial_number"]
    );
    assert_eq!(
        source_identity["content_sha256"],
        cross["source_sha256_after"]
    );

    // ReplaceFileW with the backup path on another volume.
    let fail_tmp = TempDir::new("cross-fail");
    let other_fail = TempDir::new_in(&other_base, "cross-fail-other");
    let fail_dir_text = path_text(&fail_tmp.child("fail"));
    let other_fail_text = path_text(other_fail.path());
    let fail_doc = run_probe(&[
        "replace-failure-tests",
        "--dir",
        &fail_dir_text,
        "--other-volume",
        &other_fail_text,
    ])
    .success();
    let cross_backup = find_scenario(&fail_doc, "backup_on_other_volume");
    assert_eq!(
        cross_backup["skipped"], false,
        "cross-volume backup scenario was skipped: {cross_backup}"
    );
    assert_ne!(
        cross_backup["target_volume_serial_number"],
        cross_backup["other_volume_serial_number"]
    );
    assert_eq!(
        cross_backup["replace_file_w"]["ok"], false,
        "cross-volume backup must fail: {cross_backup}"
    );
    let code = cross_backup["replace_file_w"]["win32_code"]
        .as_u64()
        .expect("observed code recorded");
    // Observed on this machine (Windows 11 26300, NTFS, distinct volume serials): ReplaceFileW returned
    // ERROR_UNABLE_TO_REMOVE_REPLACED (1175). This is a recorded observation, not an assumption used by recovery.
    assert_eq!(
        code, 1175,
        "observed ReplaceFileW code for cross-volume backup: {cross_backup}"
    );
    assert_eq!(
        cross_backup["replace_file_w"]["win32_code_name"],
        "ERROR_UNABLE_TO_REMOVE_REPLACED"
    );
    assert_eq!(cross_backup["triggered_1175_1177_code"], 1175);
    assert_eq!(
        cross_backup["replace_failure_mapping"]["atomicity_guaranteed"],
        false
    );
    assert!(
        cross_backup["replace_failure_mapping"]["recovery_rule"]
            .as_str()
            .unwrap_or_default()
            .contains("journal")
    );
    assert_eq!(
        cross_backup["file_states_after_replace"]["target_hash_class"],
        "original"
    );
    let scenario_dir = PathBuf::from(sha_text(&cross_backup["scenario_dir"]));
    let other_case_dir = PathBuf::from(sha_text(&cross_backup["other_case_dir"]));
    let original_identity = &cross_backup["pre_replace"]["target_original_identity"];
    // The suite snapshots the state immediately after the failed ReplaceFileW, before running recovery:
    // the target is byte-for-byte original with the original FileId, the replacement/temp still exists with
    // the new bytes, and the backup was never created on the other volume.
    assert_eq!(
        fs::read(scenario_dir.join(TARGET_FILE)).expect("read target"),
        ORIGINAL_CONTENT.as_bytes()
    );
    assert_eq!(
        cross_backup["file_states_after_replace"]["target"]["sha256"],
        ORIGINAL_SHA256
    );
    assert_eq!(
        cross_backup["file_states_after_replace"]["target"]["identity"]["file_id_hex"],
        original_identity["file_id_hex"]
    );
    assert_eq!(
        cross_backup["file_states_after_replace"]["temp"]["exists"],
        true
    );
    assert_eq!(
        cross_backup["file_states_after_replace"]["temp"]["sha256"],
        NEW_SHA256
    );
    assert_eq!(
        cross_backup["file_states_after_replace"]["backup"]["exists"],
        false
    );
    assert!(!other_case_dir.join("other_volume_backup.bak").exists());
    // Then journal recovery classifies the original-hash target: failed_original_intact, DB unchanged, temp cleaned.
    assert_eq!(cross_backup["recovery"]["action"], "failed_original_intact");
    assert_eq!(cross_backup["recovery"]["state_before"], "replacing");
    assert_eq!(cross_backup["recovery"]["state_after"], "failed");
    assert_eq!(cross_backup["recovery"]["db_version_before"], 1);
    assert_eq!(cross_backup["recovery"]["db_version_after"], 1);
    assert_eq!(cross_backup["recovery"]["db_changed"], false);
    assert_eq!(
        cross_backup["recovery"]["checks"]["target_matches_db_content"],
        true
    );
    assert_eq!(
        cross_backup["recovery"]["checks"]["target_matches_db_identity"],
        true
    );
    assert_eq!(
        fs::read(scenario_dir.join(TARGET_FILE)).expect("read target"),
        ORIGINAL_CONTENT.as_bytes()
    );
    assert!(!scenario_dir.join(TEMP_FILE).exists());
    assert!(!scenario_dir.join(BACKUP_FILE).exists());
    let db = read_db(&scenario_dir);
    assert_eq!(db["metadata_version"], 1);
    assert_eq!(db["title"], ORIGINAL_TITLE);
    assert_eq!(db["content_sha256"], ORIGINAL_SHA256);
    assert_eq!(
        db["file_id"]["file_id_hex"],
        original_identity["file_id_hex"]
    );
    assert_eq!(
        read_json(&scenario_dir.join(JOURNAL_FILE))["state"],
        "failed"
    );
    let target_now = identify(&scenario_dir.join(TARGET_FILE));
    assert_eq!(
        target_now["identity"]["file_id_hex"],
        original_identity["file_id_hex"]
    );
    assert_eq!(target_now["content_sha256"], ORIGINAL_SHA256);

    // The reported 1175 list is derived from actually observed scenario codes, never from the mapping table.
    let scenarios = fail_doc["scenarios"].as_array().expect("scenarios array");
    let derived: Vec<u64> = scenarios
        .iter()
        .filter_map(|scenario| scenario["triggered_1175_1177_code"].as_u64())
        .collect();
    let reported: Vec<u64> = fail_doc["observed_1175_1177_codes"]
        .as_array()
        .expect("observed list")
        .iter()
        .filter_map(Value::as_u64)
        .collect();
    assert_eq!(reported, derived);
    assert!(reported.contains(&1175));
    for code in ["1175", "1176", "1177"] {
        assert_eq!(
            fail_doc["documented_failure_codes"][code]["atomicity_guaranteed"],
            false
        );
        assert!(
            fail_doc["documented_failure_codes"][code]["recovery_rule"]
                .as_str()
                .unwrap_or_default()
                .contains("written_sha256")
        );
    }
}

// ---------------------------------------------------------------------------
// 8. replace-failure-tests without a second volume: always-available scenarios
// ---------------------------------------------------------------------------

#[test]
fn replace_failure_suite_records_missing_replacement_and_locked_target_intact() {
    let tmp = TempDir::new("failures");
    let dir = tmp.child("failures");
    let dir_text = path_text(&dir);
    let doc = run_probe(&["replace-failure-tests", "--dir", &dir_text]).success();
    assert_eq!(doc["command"], "replace-failure-tests");
    let scenarios = doc["scenarios"].as_array().expect("scenarios array");
    assert_eq!(scenarios.len(), 6);

    // --other-volume omitted: the cross-volume backup scenario is explicitly skipped.
    let cross = find_scenario(&doc, "backup_on_other_volume");
    assert_eq!(cross["skipped"], true);
    assert!(
        cross["reason"]
            .as_str()
            .unwrap_or_default()
            .contains("--other-volume")
    );
    assert!(
        doc["observed_1175_1177_codes"]
            .as_array()
            .expect("observed list")
            .is_empty()
    );

    // Missing replacement: ERROR_FILE_NOT_FOUND (2); target + DB stay original; recovery cleans temp.
    let missing = find_scenario(&doc, "missing_replacement");
    assert_eq!(missing["replace_file_w"]["ok"], false);
    assert_eq!(
        missing["replace_file_w"]["win32_code"], 2,
        "observed: {missing}"
    );
    assert_eq!(
        missing["replace_file_w"]["win32_code_name"],
        "ERROR_FILE_NOT_FOUND"
    );
    assert_eq!(missing["triggered_1175_1177_code"], Value::Null);
    assert_eq!(missing["replace_failure_mapping"]["code"], 2);
    assert_eq!(missing["replace_failure_mapping"]["class"], "other");
    assert_eq!(
        missing["file_states_after_replace"]["target_hash_class"],
        "original"
    );
    assert_eq!(
        missing["file_states_after_replace"]["target"]["sha256"],
        ORIGINAL_SHA256
    );
    assert_eq!(
        missing["file_states_after_replace"]["target"]["exists"],
        true
    );
    assert_eq!(
        missing["file_states_after_replace"]["backup"]["exists"],
        false
    );
    assert_eq!(missing["recovery"]["action"], "failed_original_intact");
    assert_eq!(missing["recovery"]["state_before"], "replacing");
    assert_eq!(missing["recovery"]["state_after"], "failed");
    assert_eq!(missing["recovery"]["db_version_before"], 1);
    assert_eq!(missing["recovery"]["db_version_after"], 1);
    assert_eq!(
        missing["recovery"]["checks"]["target_matches_db_content"],
        true
    );
    assert_eq!(
        missing["recovery"]["checks"]["target_matches_db_identity"],
        true
    );
    let missing_dir = PathBuf::from(sha_text(&missing["scenario_dir"]));
    assert_eq!(
        fs::read(missing_dir.join(TARGET_FILE)).expect("read target"),
        ORIGINAL_CONTENT.as_bytes()
    );
    assert!(!missing_dir.join(TEMP_FILE).exists());
    assert!(!missing_dir.join(BACKUP_FILE).exists());
    let db = read_db(&missing_dir);
    assert_eq!(db["metadata_version"], 1);
    assert_eq!(db["title"], ORIGINAL_TITLE);
    assert_eq!(db["content_sha256"], ORIGINAL_SHA256);
    assert_eq!(
        db["file_id"]["file_id_hex"],
        missing["pre_replace"]["target_original_identity"]["file_id_hex"]
    );
    assert_eq!(
        read_json(&missing_dir.join(JOURNAL_FILE))["state"],
        "failed"
    );

    // Locked target (no write/delete sharing): observed ERROR_SHARING_VIOLATION (32); target unchanged.
    let locked = find_scenario(&doc, "locked_target");
    assert_eq!(locked["replace_file_w"]["ok"], false);
    assert_eq!(
        locked["replace_file_w"]["win32_code"], 32,
        "observed: {locked}"
    );
    assert_eq!(
        locked["replace_file_w"]["win32_code_name"],
        "ERROR_SHARING_VIOLATION"
    );
    assert_eq!(
        locked["file_states_after_replace"]["target_hash_class"],
        "original"
    );
    assert_eq!(
        locked["file_states_after_replace"]["target"]["sha256"],
        ORIGINAL_SHA256
    );
    assert_eq!(
        locked["file_states_after_replace"]["target"]["identity"]["file_id_hex"],
        locked["pre_replace"]["target_original_identity"]["file_id_hex"]
    );
    assert_eq!(
        locked["file_states_after_replace"]["temp"]["exists"], true,
        "locked target must leave the replacement/temp untouched"
    );
    assert_eq!(locked["recovery"]["action"], "failed_original_intact");
    assert_eq!(locked["recovery"]["db_version_after"], 1);
    assert_eq!(
        locked["recovery"]["checks"]["target_matches_db_content"],
        true
    );
    assert_eq!(
        locked["recovery"]["checks"]["target_matches_db_identity"],
        true
    );
    let locked_dir = PathBuf::from(sha_text(&locked["scenario_dir"]));
    assert_eq!(
        fs::read(locked_dir.join(TARGET_FILE)).expect("read target"),
        ORIGINAL_CONTENT.as_bytes()
    );
    assert!(!locked_dir.join(TEMP_FILE).exists());
    assert!(!locked_dir.join(BACKUP_FILE).exists());
    assert_eq!(read_json(&locked_dir.join(JOURNAL_FILE))["state"], "failed");

    // Locked replacement: observed ERROR_SHARING_VIOLATION (32); target unchanged; recovery cleans temp.
    let locked_replacement = find_scenario(&doc, "locked_replacement");
    assert_eq!(locked_replacement["replace_file_w"]["ok"], false);
    assert_eq!(
        locked_replacement["replace_file_w"]["win32_code"], 32,
        "observed: {locked_replacement}"
    );
    assert_eq!(
        locked_replacement["recovery"]["action"],
        "failed_original_intact"
    );
    assert_eq!(
        locked_replacement["file_states_after_replace"]["target_hash_class"],
        "original"
    );

    // Read-only target: observed ERROR_ACCESS_DENIED (5); target and DB unchanged.
    let readonly = find_scenario(&doc, "readonly_target");
    assert_eq!(readonly["replace_file_w"]["ok"], false);
    assert_eq!(
        readonly["replace_file_w"]["win32_code"], 5,
        "observed: {readonly}"
    );
    assert_eq!(
        readonly["replace_file_w"]["win32_code_name"],
        "ERROR_ACCESS_DENIED"
    );
    assert_eq!(
        readonly["file_states_after_replace"]["target_hash_class"],
        "original"
    );
    assert_eq!(readonly["recovery"]["action"], "failed_original_intact");
    assert_eq!(readonly["recovery"]["db_version_after"], 1);
    let readonly_dir = PathBuf::from(sha_text(&readonly["scenario_dir"]));
    assert_eq!(
        fs::read(readonly_dir.join(TARGET_FILE)).expect("read target"),
        ORIGINAL_CONTENT.as_bytes()
    );
    assert_eq!(
        readonly["recovery"]["checks"]["target_matches_db_content"],
        true
    );

    // Existing backup: ReplaceFileW succeeds on this machine (observed); recovery rolls the replacement forward.
    let existing = find_scenario(&doc, "existing_backup");
    assert_eq!(
        existing["replace_file_w"]["ok"], true,
        "observed: {existing}"
    );
    assert_eq!(
        existing["file_states_after_replace"]["target_hash_class"],
        "written"
    );
    assert_eq!(existing["recovery"]["action"], "rolled_forward");
    assert_eq!(existing["recovery"]["state_after"], "completed");
    assert_eq!(existing["recovery"]["db_version_after"], 2);
    assert_eq!(
        existing["recovery"]["checks"]["target_matches_db_content"],
        true
    );
    assert_eq!(
        existing["recovery"]["checks"]["target_matches_db_identity"],
        true
    );
    let existing_dir = PathBuf::from(sha_text(&existing["scenario_dir"]));
    assert_eq!(
        fs::read(existing_dir.join(TARGET_FILE)).expect("read target"),
        NEW_CONTENT.as_bytes()
    );
    assert!(!existing_dir.join(BACKUP_FILE).exists());
    assert!(!existing_dir.join(TEMP_FILE).exists());
    assert_eq!(read_db(&existing_dir)["metadata_version"], 2);
    assert_eq!(read_db(&existing_dir)["title"], NEW_TITLE);
    assert_eq!(
        read_db(&existing_dir)["file_id"]["file_id_hex"],
        existing["recovery"]["target"]["identity"]["file_id_hex"]
    );

    // No scenario actually observed one of 1175-1177 in this run without --other-volume; the mapping table is not a claim.
    for scenario in scenarios {
        let code = scenario["replace_file_w"]["win32_code"].as_u64();
        let triggered = scenario["triggered_1175_1177_code"].as_u64();
        if let Some(observed) = code {
            assert_eq!(
                triggered,
                (1175..=1177).contains(&observed).then_some(observed)
            );
        } else {
            assert_eq!(triggered, None);
        }
    }
    let notes = doc["notes"].as_array().expect("notes array");
    assert!(!notes.is_empty());
    assert!(
        notes
            .iter()
            .any(|note| note.as_str().unwrap_or_default().contains("not a claim"))
    );
}

#[test]
fn help_and_unknown_subcommand_emit_single_json_documents() {
    let help = run_probe(&["help"]).success();
    assert_eq!(help["command"], "help");
    assert!(
        help["usage"]
            .as_str()
            .unwrap_or_default()
            .contains("recover --dir")
    );
    let unknown = run_probe(&["frobnicate"]).failed_exit();
    assert_eq!(unknown["ok"], false);
    assert!(
        unknown["error"]["message"]
            .as_str()
            .unwrap_or_default()
            .contains("unknown or missing subcommand")
    );
    // --crash parsing is validated before any file is touched.
    let tmp = TempDir::new("bad-crash");
    let dir_text = path_text(&tmp.child("state"));
    let bad = run_probe(&["run", "--dir", &dir_text, "--crash", "sometimes"]).failed_exit();
    assert!(
        bad["error"]["message"]
            .as_str()
            .unwrap_or_default()
            .contains("invalid --crash")
    );
    assert!(
        !tmp.child("state").exists(),
        "invalid arguments must not create state files"
    );
}
