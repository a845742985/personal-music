//! Real-fixture integration tests for S4-03 WB-B tag writeback.
//!
//! Every test copies synthetic repository fixtures into a fresh temporary
//! directory on D: (override with `PM_WB_TEST_TMP`; falls back to the system
//! temp directory when D: is unavailable). Repository fixtures and user music
//! are never modified. Tests clean up their own directory.

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

use pm_audio::decode::decode_file;
use pm_audio::hash::{hex_encode, sha256, sha256_file};
use pm_audio::metadata::read_track_metadata;
use pm_audio::tag_encoding::{EncodingStatus, check_file_encoding};
use pm_audio::tag_write::{
    CoverWrite, MAX_COVER_BYTES, REASON_UNSUPPORTED_FORMAT, TagChanges, TagWriteErrorCode,
    read_written_cover, tag_capabilities, tag_replace, tag_rollback, tag_write_temp,
};

static NEXT_ID: AtomicU64 = AtomicU64::new(0);

struct TestDir {
    path: PathBuf,
}

impl TestDir {
    fn new(label: &str) -> Self {
        let base = std::env::var_os("PM_WB_TEST_TMP")
            .map(PathBuf::from)
            .unwrap_or_else(|| {
                let drive = PathBuf::from("D:\\");
                if drive.exists() {
                    PathBuf::from("D:\\pm-wb-b-test-root")
                } else {
                    std::env::temp_dir().join("pm-wb-b-test-root")
                }
            });
        let id = NEXT_ID.fetch_add(1, Ordering::SeqCst);
        let path = base.join(format!("{}-{}-{}", std::process::id(), id, label));
        fs::create_dir_all(&path).expect("create test directory");
        Self { path }
    }

    fn join(&self, name: impl AsRef<Path>) -> PathBuf {
        self.path.join(name)
    }
}

impl Drop for TestDir {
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

fn copy_fixture(dir: &TestDir, fixture: &str, local_name: &str) -> PathBuf {
    let destination = dir.join(local_name);
    fs::copy(fixtures_dir().join(fixture), &destination).expect("copy fixture");
    destination
}

fn tagged_fixtures_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("tests")
        .join("fixtures")
}

fn copy_tagged_fixture(dir: &TestDir, fixture: &str, local_name: &str) -> PathBuf {
    let destination = dir.join(local_name);
    fs::copy(tagged_fixtures_dir().join(fixture), &destination).expect("copy tagged fixture");
    destination
}

fn file_hash(path: &Path) -> String {
    hex_encode(&sha256_file(path).expect("hash file"))
}

fn bytes_hash(bytes: &[u8]) -> String {
    hex_encode(&sha256(bytes))
}

fn jpeg_cover() -> Vec<u8> {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("tests")
        .join("fixtures")
        .join("tagged_cover.flac");
    read_track_metadata(&path, true)
        .expect("read cover fixture")
        .cover_bytes
        .expect("tagged_cover.flac embeds a JPEG cover")
}

fn write_cover(dir: &TestDir) -> PathBuf {
    let path = dir.join("cover.jpg");
    fs::write(&path, jpeg_cover()).expect("write cover input");
    path
}

#[derive(Debug, PartialEq, Eq)]
struct Seen {
    title: Option<String>,
    artist: Option<String>,
    album: Option<String>,
    genre: Option<String>,
    year: Option<u32>,
    track: Option<u32>,
    cover: Option<Vec<u8>>,
}

fn seen(path: &Path) -> Seen {
    let metadata = read_track_metadata(path, true).expect("read metadata");
    Seen {
        title: metadata.title,
        artist: metadata.artist,
        album: metadata.album,
        genre: metadata.genre,
        year: metadata.year,
        track: metadata.track_number,
        cover: metadata.cover_bytes,
    }
}

fn replace_track(track: &Path, temp: &Path, dir: &TestDir, label: &str) {
    let backup = dir.join(format!("{label}.bak"));
    let before = file_hash(track);
    let expected = file_hash(temp);
    let outcome = tag_replace(track, temp, &backup).expect("tag_replace");
    assert!(
        outcome.succeeded,
        "ReplaceFileW failed for {label}: {outcome:?}"
    );
    assert_eq!(file_hash(track), expected, "target must equal written temp");
    assert_eq!(file_hash(&backup), before, "backup must equal original");
    fs::remove_file(&backup).expect("remove backup");
}

fn sidecar_configured() -> bool {
    std::env::var_os("PM_FFMPEG_SIDECAR").is_some()
}

fn decode_after_write(format: &str, path: &Path, expected_frames: u64) {
    match format {
        "mp3" | "flac" | "wav" => {
            let decoded = decode_file(path).expect("Symphonia decode after write");
            assert_eq!(
                decoded.frames(),
                expected_frames,
                "{format}: decoded frame count"
            );
            assert_eq!(decoded.skipped_packets, 0, "{format}: skipped packets");
            assert_eq!(decoded.sample_rate, 44_100, "{format}: sample rate");
            println!(
                "SYMPHONIA_DECODE executed format={format} frames={}",
                decoded.frames()
            );
        }
        "ape" | "opus" => {
            if sidecar_configured() {
                let decoded = decode_file(path).expect("sidecar decode after write");
                assert_eq!(
                    decoded.frames(),
                    expected_frames,
                    "{format}: decoded frame count"
                );
                assert_eq!(decoded.skipped_packets, 0, "{format}: skipped packets");
                if format == "opus" {
                    assert_eq!(decoded.sample_rate, 48_000, "opus: sample rate");
                } else {
                    assert_eq!(decoded.sample_rate, 44_100, "ape: sample rate");
                }
                println!(
                    "SIDECAR_DECODE executed format={format} frames={}",
                    decoded.frames()
                );
            } else {
                println!("SIDECAR_DECODE not_executed format={format} (PM_FFMPEG_SIDECAR not set)");
            }
        }
        _ => unreachable!("unexpected format"),
    }
}

const FORMAT_CASES: [(&str, &str, u64); 5] = [
    ("mp3", "tone_44100_stereo.mp3", 66_150),
    ("flac", "tone_44100_stereo.flac", 66_150),
    ("wav", "tone_44100_stereo.wav", 66_150),
    ("ape", "tone_44100_stereo.ape", 66_150),
    ("opus", "tone_48000_stereo.opus", 72_000),
];

fn all_fields() -> TagChanges {
    TagChanges {
        title: Some(Some("原题 Original".to_string())),
        artist: Some(Some("原艺术家 Original Artist".to_string())),
        album: Some(Some("原专辑 Original Album".to_string())),
        genre: Some(Some("原流派 Original Genre".to_string())),
        year: Some(Some("2020".to_string())),
        track_number: Some(Some("3".to_string())),
    }
}

#[test]
fn capability_matrix_for_allowlisted_formats() {
    let dir = TestDir::new("caps");
    for (format, fixture, _) in FORMAT_CASES {
        let track = copy_fixture(&dir, fixture, fixture);
        let capabilities = tag_capabilities(&track).expect("capabilities");
        println!(
            "CAPABILITY format={} readable={} writable={} playable={} detected={:?} reason={:?} encoding={} suspicious_frames={} fields={:?} cover_writable={} cover_reason={:?}",
            format,
            capabilities.readable,
            capabilities.writable,
            capabilities.playable,
            capabilities.format,
            capabilities.reason,
            capabilities.encoding.status.as_str(),
            capabilities.encoding.suspicious_frames,
            capabilities.fields,
            capabilities.cover_writable,
            capabilities.cover_reason,
        );
        assert!(capabilities.readable, "{format}: readable");
        assert!(capabilities.writable, "{format}: writable");
        assert!(capabilities.playable, "{format}: playable");
        assert_eq!(capabilities.format.as_deref(), Some(format));
        assert_eq!(capabilities.reason, None);
        assert_eq!(capabilities.encoding.status, EncodingStatus::Clean);
        assert!(capabilities.cover_writable, "{format}: cover writable");
        assert_eq!(capabilities.cover_reason, None);
        assert_eq!(
            capabilities.fields,
            vec!["title", "artist", "album", "genre", "year", "trackNumber"]
        );
    }

    // `.ogg` is excluded from the V1 allowlist even when it contains Opus.
    let ogg = dir.join("opus_content.ogg");
    fs::copy(fixtures_dir().join("tone_48000_stereo.opus"), &ogg).expect("copy opus as ogg");
    let capabilities = tag_capabilities(&ogg).expect("ogg capabilities");
    println!(
        "CAPABILITY format=ogg-extension readable={} writable={} playable={} detected={:?} reason={:?} encoding={} cover_writable={}",
        capabilities.readable,
        capabilities.writable,
        capabilities.playable,
        capabilities.format,
        capabilities.reason,
        capabilities.encoding.status.as_str(),
        capabilities.cover_writable,
    );
    assert!(!capabilities.writable);
    assert!(!capabilities.playable);
    assert!(!capabilities.cover_writable);
    assert_eq!(
        capabilities.reason.as_deref(),
        Some(REASON_UNSUPPORTED_FORMAT)
    );
    assert!(capabilities.fields.is_empty());
    let failure = tag_write_temp(
        &ogg,
        &dir.join("ogg.tmp"),
        &TagChanges::default(),
        CoverWrite::Keep,
    )
    .expect_err("ogg write must be rejected");
    assert_eq!(failure.code, TagWriteErrorCode::UnsupportedFormat);
    assert!(!dir.join("ogg.tmp").exists());
}

#[test]
fn text_write_chinese_clear_and_preserve_roundtrip() {
    let dir = TestDir::new("text");
    for (format, fixture, expected_frames) in FORMAT_CASES {
        let track = copy_fixture(&dir, fixture, fixture);
        let original_hash = file_hash(&track);

        // 1) Set all six fields.
        let temp1 = dir.join(format!("{format}-set-all.tmp"));
        let result = tag_write_temp(&track, &temp1, &all_fields(), CoverWrite::Keep)
            .unwrap_or_else(|failure| panic!("{format}: set all: {failure}"));
        assert_eq!(result.format, format);
        assert_eq!(result.cover_action, "keep");
        assert_eq!(
            result.changed_fields,
            vec!["title", "artist", "album", "genre", "year", "trackNumber"]
        );
        assert_eq!(result.written_sha256, file_hash(&temp1));
        assert_eq!(result.size_bytes, fs::metadata(&temp1).unwrap().len());
        assert_eq!(
            file_hash(&track),
            original_hash,
            "{format}: source untouched by write_temp"
        );
        replace_track(&track, &temp1, &dir, &format!("{format}-1"));
        let first = seen(&track);
        assert_eq!(
            first.title.as_deref(),
            Some("原题 Original"),
            "{format}: title"
        );
        assert_eq!(first.artist.as_deref(), Some("原艺术家 Original Artist"));
        assert_eq!(first.album.as_deref(), Some("原专辑 Original Album"));
        assert_eq!(first.genre.as_deref(), Some("原流派 Original Genre"));
        assert_eq!(first.year, Some(2020));
        assert_eq!(first.track, Some(3));
        assert_eq!(first.cover, None);

        // 2) Chinese + emoji; clear album; keep genre untouched; change year/track.
        let temp2 = dir.join(format!("{format}-update.tmp"));
        let changes = TagChanges {
            title: Some(Some("中文标题 🎵".to_string())),
            artist: Some(Some("中文艺术家".to_string())),
            album: Some(None),
            genre: None,
            year: Some(Some("2024".to_string())),
            track_number: Some(Some("7".to_string())),
        };
        let source_before = file_hash(&track);
        let result = tag_write_temp(&track, &temp2, &changes, CoverWrite::Keep)
            .unwrap_or_else(|failure| panic!("{format}: update: {failure}"));
        assert_eq!(
            result.changed_fields,
            vec!["title", "artist", "album", "year", "trackNumber"]
        );
        assert_eq!(file_hash(&track), source_before);
        replace_track(&track, &temp2, &dir, &format!("{format}-2"));
        let second = seen(&track);
        assert_eq!(
            second.title.as_deref(),
            Some("中文标题 🎵"),
            "{format}: Chinese title"
        );
        assert_eq!(
            second.artist.as_deref(),
            Some("中文艺术家"),
            "{format}: Chinese artist"
        );
        assert_eq!(second.album, None, "{format}: cleared album");
        assert_eq!(
            second.genre.as_deref(),
            Some("原流派 Original Genre"),
            "{format}: untouched genre preserved"
        );
        assert_eq!(second.year, Some(2024), "{format}: year");
        assert_eq!(second.track, Some(7), "{format}: track");
        decode_after_write(format, &track, expected_frames);

        // 3) Clear every remaining field.
        let temp3 = dir.join(format!("{format}-clear.tmp"));
        let clear = TagChanges {
            title: Some(None),
            artist: Some(None),
            album: None,
            genre: Some(None),
            year: Some(None),
            track_number: Some(None),
        };
        tag_write_temp(&track, &temp3, &clear, CoverWrite::Keep)
            .unwrap_or_else(|failure| panic!("{format}: clear: {failure}"));
        replace_track(&track, &temp3, &dir, &format!("{format}-3"));
        let cleared = seen(&track);
        assert_eq!(cleared.title, None, "{format}: title cleared");
        assert_eq!(cleared.artist, None, "{format}: artist cleared");
        assert_eq!(cleared.album, None, "{format}: album cleared");
        assert_eq!(cleared.genre, None, "{format}: genre cleared");
        assert_eq!(cleared.year, None, "{format}: year cleared");
        assert_eq!(cleared.track, None, "{format}: track cleared");
        assert_eq!(cleared.cover, None);
        decode_after_write(format, &track, expected_frames);
    }
}

#[test]
fn cover_set_keep_remove_roundtrip_per_format() {
    let dir = TestDir::new("covers");
    let cover_path = write_cover(&dir);
    let cover = jpeg_cover();
    let cover_sha = bytes_hash(&cover);
    for (format, fixture, expected_frames) in FORMAT_CASES {
        let track = copy_fixture(&dir, fixture, fixture);
        let original_hash = file_hash(&track);

        // Set (with a text change in the same job).
        let temp = dir.join(format!("{format}-cover-set.tmp"));
        let changes = TagChanges {
            title: Some(Some("封面标题".to_string())),
            ..TagChanges::default()
        };
        let result = tag_write_temp(&track, &temp, &changes, CoverWrite::Set(cover_path.clone()))
            .unwrap_or_else(|failure| panic!("{format}: cover set: {failure}"));
        assert_eq!(result.cover_action, "set");
        assert_eq!(file_hash(&track), original_hash);
        replace_track(&track, &temp, &dir, &format!("{format}-cover-set"));
        let readback = read_written_cover(&track)
            .unwrap_or_else(|failure| panic!("{format}: read_written_cover: {failure}"))
            .unwrap_or_else(|| panic!("{format}: cover missing after set"));
        assert_eq!(bytes_hash(&readback), cover_sha, "{format}: set cover hash");
        let metadata = read_track_metadata(&track, true).unwrap();
        assert_eq!(
            metadata.cover_bytes.as_deref(),
            Some(cover.as_slice()),
            "{format}: metadata cover bytes"
        );
        assert_eq!(
            metadata.cover_mime.as_deref(),
            Some("image/jpeg"),
            "{format}: cover mime"
        );
        assert_eq!(metadata.title.as_deref(), Some("封面标题"));
        decode_after_write(format, &track, expected_frames);

        // Keep with no text change (empty job) must not alter the cover.
        let temp = dir.join(format!("{format}-cover-keep-empty.tmp"));
        let result = tag_write_temp(&track, &temp, &TagChanges::default(), CoverWrite::Keep)
            .unwrap_or_else(|failure| panic!("{format}: cover keep empty: {failure}"));
        assert!(result.changed_fields.is_empty());
        replace_track(&track, &temp, &dir, &format!("{format}-cover-keep-empty"));
        let kept = read_written_cover(&track).unwrap().expect("cover kept");
        assert_eq!(bytes_hash(&kept), cover_sha, "{format}: keep cover hash");
        decode_after_write(format, &track, expected_frames);

        // Keep while rewriting text: lofty must preserve the cover bytes.
        let temp = dir.join(format!("{format}-cover-keep.tmp"));
        let changes = TagChanges {
            artist: Some(Some("保留封面的艺术家".to_string())),
            ..TagChanges::default()
        };
        tag_write_temp(&track, &temp, &changes, CoverWrite::Keep)
            .unwrap_or_else(|failure| panic!("{format}: cover keep: {failure}"));
        replace_track(&track, &temp, &dir, &format!("{format}-cover-keep"));
        let kept = read_written_cover(&track)
            .unwrap()
            .expect("cover kept after text write");
        assert_eq!(
            bytes_hash(&kept),
            cover_sha,
            "{format}: keep cover hash after rewrite"
        );
        let metadata = read_track_metadata(&track, true).unwrap();
        assert_eq!(metadata.cover_bytes.as_deref(), Some(cover.as_slice()));
        assert_eq!(metadata.artist.as_deref(), Some("保留封面的艺术家"));
        decode_after_write(format, &track, expected_frames);

        // Remove all pictures.
        let temp = dir.join(format!("{format}-cover-remove.tmp"));
        let result = tag_write_temp(&track, &temp, &TagChanges::default(), CoverWrite::Remove)
            .unwrap_or_else(|failure| panic!("{format}: cover remove: {failure}"));
        assert_eq!(result.cover_action, "remove");
        replace_track(&track, &temp, &dir, &format!("{format}-cover-remove"));
        assert_eq!(
            read_written_cover(&track).unwrap(),
            None,
            "{format}: no cover after remove"
        );
        let metadata = read_track_metadata(&track, true).unwrap();
        assert_eq!(metadata.cover_bytes, None, "{format}: metadata no cover");
        assert_eq!(
            metadata.title.as_deref(),
            Some("封面标题"),
            "{format}: text preserved"
        );
        decode_after_write(format, &track, expected_frames);
    }
}

#[test]
fn keep_preserves_existing_fixture_covers_and_other_fields() {
    let dir = TestDir::new("existing-cover");
    let cases = [
        ("tagged_cover.mp3", "keep_existing.mp3", "mp3"),
        ("tagged_cover.flac", "keep_existing.flac", "flac"),
        ("tagged_nocover.wav", "keep_existing.wav", "wav"),
    ];
    for (fixture, name, format) in cases {
        let track = copy_tagged_fixture(&dir, fixture, name);
        let capabilities = tag_capabilities(&track).expect("capabilities");
        assert!(
            capabilities.writable,
            "{format}: tagged fixture writable, encoding={}",
            capabilities.encoding.status.as_str()
        );
        assert_eq!(
            capabilities.encoding.status,
            EncodingStatus::Clean,
            "{format}: tagged fixture encoding clean"
        );
        let before_meta = read_track_metadata(&track, true).expect("read before");
        let before_cover = read_written_cover(&track).expect("read cover before");
        assert_eq!(
            before_cover, before_meta.cover_bytes,
            "{format}: cover sources agree"
        );
        let before_cover_hash = before_cover.as_ref().map(|bytes| bytes_hash(bytes));
        let changes = TagChanges {
            title: Some(Some("改名后的标题".to_string())),
            ..TagChanges::default()
        };
        let temp = dir.join(format!("{format}-keep-existing.tmp"));
        tag_write_temp(&track, &temp, &changes, CoverWrite::Keep)
            .unwrap_or_else(|failure| panic!("{format}: keep existing cover: {failure}"));
        replace_track(&track, &temp, &dir, &format!("{format}-keep-existing"));
        let after_meta = read_track_metadata(&track, true).expect("read after");
        let after_cover = read_written_cover(&track).expect("read cover after");
        assert_eq!(
            before_cover_hash,
            after_cover.as_ref().map(|bytes| bytes_hash(bytes)),
            "{format}: existing cover hash preserved"
        );
        assert_eq!(after_meta.title.as_deref(), Some("改名后的标题"));
        assert_eq!(
            after_meta.artist, before_meta.artist,
            "{format}: artist preserved"
        );
        assert_eq!(
            after_meta.album, before_meta.album,
            "{format}: album preserved"
        );
        assert_eq!(
            after_meta.genre, before_meta.genre,
            "{format}: genre preserved"
        );
        assert_eq!(
            after_meta.year, before_meta.year,
            "{format}: year preserved"
        );
        assert_eq!(
            after_meta.track_number, before_meta.track_number,
            "{format}: track preserved"
        );
        let decoded = decode_file(&track)
            .unwrap_or_else(|failure| panic!("{format}: decode after keep: {failure:#}"));
        assert!(decoded.frames() > 0);
        assert_eq!(decoded.skipped_packets, 0);
    }
}

#[test]
fn rejects_missing_unsupported_mismatched_and_bad_inputs() {
    let dir = TestDir::new("rejects");
    let missing = dir.join("missing.mp3");
    assert_eq!(
        tag_capabilities(&missing).unwrap_err().code,
        TagWriteErrorCode::TrackMissing
    );
    let missing_temp = dir.join("missing.tmp");
    assert_eq!(
        tag_write_temp(
            &missing,
            &missing_temp,
            &TagChanges::default(),
            CoverWrite::Keep
        )
        .unwrap_err()
        .code,
        TagWriteErrorCode::TrackMissing
    );
    assert_eq!(
        tag_capabilities(&dir.path).unwrap_err().code,
        TagWriteErrorCode::TrackMissing
    );
    assert!(!missing_temp.exists());

    // Garbage with an allowed extension.
    let garbage = dir.join("garbage.mp3");
    fs::write(&garbage, b"this is not an audio file").unwrap();
    let capabilities = tag_capabilities(&garbage).expect("garbage capabilities");
    assert!(!capabilities.writable);
    assert!(!capabilities.playable);
    assert_eq!(
        capabilities.reason.as_deref(),
        Some(REASON_UNSUPPORTED_FORMAT)
    );
    let temp = dir.join("garbage.tmp");
    assert_eq!(
        tag_write_temp(&garbage, &temp, &TagChanges::default(), CoverWrite::Keep)
            .unwrap_err()
            .code,
        TagWriteErrorCode::UnsupportedFormat
    );
    assert!(!temp.exists());

    // Extension/content mismatch: FLAC bytes named .mp3.
    let mismatch = dir.join("mismatch.mp3");
    fs::copy(fixtures_dir().join("tone_44100_stereo.flac"), &mismatch).unwrap();
    let capabilities = tag_capabilities(&mismatch).expect("mismatch capabilities");
    assert!(!capabilities.writable);
    assert!(!capabilities.playable);
    assert_eq!(capabilities.format.as_deref(), Some("flac"));
    assert_eq!(
        capabilities.reason.as_deref(),
        Some(REASON_UNSUPPORTED_FORMAT)
    );
    let temp = dir.join("mismatch.tmp");
    assert_eq!(
        tag_write_temp(&mismatch, &temp, &TagChanges::default(), CoverWrite::Keep)
            .unwrap_err()
            .code,
        TagWriteErrorCode::UnsupportedFormat
    );
    assert!(!temp.exists());

    // Source hash must never change on rejected requests.
    let track = copy_fixture(&dir, "tone_44100_stereo.mp3", "reject_source.mp3");
    let source_hash = file_hash(&track);
    let existing = dir.join("existing.tmp");
    fs::write(&existing, b"keep me").unwrap();
    let failure = tag_write_temp(&track, &existing, &all_fields(), CoverWrite::Keep)
        .expect_err("existing temp must be rejected");
    assert_eq!(failure.code, TagWriteErrorCode::AlreadyExists);
    assert_eq!(fs::read(&existing).unwrap(), b"keep me");
    assert_eq!(file_hash(&track), source_hash);

    // temp == source
    let failure = tag_write_temp(&track, &track, &TagChanges::default(), CoverWrite::Keep)
        .expect_err("same path must be rejected");
    assert_eq!(failure.code, TagWriteErrorCode::InvalidPath);
    assert_eq!(file_hash(&track), source_hash);

    // Field validation
    for changes in [
        TagChanges {
            title: Some(Some(String::new())),
            ..TagChanges::default()
        },
        TagChanges {
            year: Some(Some("abc".to_string())),
            ..TagChanges::default()
        },
        TagChanges {
            year: Some(Some("999".to_string())),
            ..TagChanges::default()
        },
        TagChanges {
            track_number: Some(Some("0".to_string())),
            ..TagChanges::default()
        },
        TagChanges {
            track_number: Some(Some("3/12".to_string())),
            ..TagChanges::default()
        },
        TagChanges {
            genre: Some(Some("x".repeat(256))),
            ..TagChanges::default()
        },
    ] {
        let temp = dir.join("invalid-fields.tmp");
        let failure = tag_write_temp(&track, &temp, &changes, CoverWrite::Keep)
            .expect_err("invalid field must be rejected");
        assert_eq!(failure.code, TagWriteErrorCode::InvalidFields);
        assert!(!temp.exists());
        assert!(
            !failure
                .message
                .contains(dir.path.to_string_lossy().as_ref())
        );
    }
    assert_eq!(file_hash(&track), source_hash);

    // Cover validation
    let bad_cover = dir.join("bad.jpg");
    fs::write(&bad_cover, b"not a jpeg").unwrap();
    let png_cover = dir.join("cover.png");
    fs::write(&png_cover, b"\x89PNG\r\n\x1a\nrest").unwrap();
    let truncated = dir.join("truncated.jpg");
    let mut jpeg = jpeg_cover();
    jpeg.truncate(jpeg.len() - 2);
    fs::write(&truncated, &jpeg).unwrap();
    let oversized = dir.join("oversized.jpg");
    let mut big = vec![0xFF, 0xD8, 0xFF];
    big.resize(MAX_COVER_BYTES + 1, 0);
    big.extend_from_slice(&[0xFF, 0xD9]);
    fs::write(&oversized, &big).unwrap();
    for (cover_path, expected) in [
        (bad_cover.as_path(), TagWriteErrorCode::CoverInvalid),
        (truncated.as_path(), TagWriteErrorCode::CoverInvalid),
        (
            dir.join("missing-cover.jpg").as_path(),
            TagWriteErrorCode::CoverInvalid,
        ),
        (png_cover.as_path(), TagWriteErrorCode::UnsupportedCover),
        (oversized.as_path(), TagWriteErrorCode::CoverTooLarge),
    ] {
        let temp = dir.join("cover-reject.tmp");
        let failure = tag_write_temp(
            &track,
            &temp,
            &TagChanges::default(),
            CoverWrite::Set(cover_path.to_path_buf()),
        )
        .expect_err("bad cover must be rejected");
        assert_eq!(failure.code, expected, "cover rejection code");
        assert!(!temp.exists());
        assert!(
            !failure
                .message
                .contains(dir.path.to_string_lossy().as_ref())
        );
    }
    assert_eq!(file_hash(&track), source_hash);
}

fn syncsafe(value: usize) -> [u8; 4] {
    [
        ((value >> 21) & 0x7F) as u8,
        ((value >> 14) & 0x7F) as u8,
        ((value >> 7) & 0x7F) as u8,
        (value & 0x7F) as u8,
    ]
}

fn build_id3v2(major: u8, flags: u8, frames: &[(&str, &[u8])]) -> Vec<u8> {
    let mut body = Vec::new();
    for (id, payload) in frames {
        body.extend_from_slice(id.as_bytes());
        let size = payload.len();
        if major == 2 {
            body.extend_from_slice(&[(size >> 16) as u8, (size >> 8) as u8, size as u8]);
        } else if major == 4 {
            body.extend_from_slice(&syncsafe(size));
            body.extend_from_slice(&[0, 0]);
        } else {
            body.extend_from_slice(&(size as u32).to_be_bytes());
            body.extend_from_slice(&[0, 0]);
        }
        body.extend_from_slice(payload);
    }
    let mut tag = vec![b'I', b'D', b'3', major, 0, flags];
    tag.extend_from_slice(&syncsafe(body.len()));
    tag.extend_from_slice(&body);
    tag
}

fn strip_id3v2(bytes: &[u8]) -> &[u8] {
    if bytes.len() >= 10 && &bytes[0..3] == b"ID3" {
        let size = ((bytes[6] as usize) << 21)
            | ((bytes[7] as usize) << 14)
            | ((bytes[8] as usize) << 7)
            | bytes[9] as usize;
        let footer = if bytes[3] == 4 && bytes[5] & 0x10 != 0 {
            10
        } else {
            0
        };
        &bytes[10 + size + footer..]
    } else {
        bytes
    }
}

fn mp3_with_tag(dir: &TestDir, name: &str, tag: &[u8]) -> PathBuf {
    let audio = fs::read(fixtures_dir().join("tone_44100_stereo.mp3")).unwrap();
    let mut bytes = tag.to_vec();
    bytes.extend_from_slice(strip_id3v2(&audio));
    let path = dir.join(name);
    fs::write(&path, bytes).unwrap();
    path
}

#[test]
fn encoding_gate_gbk_utf16_flags_and_invalid_comments() {
    let dir = TestDir::new("encoding");
    let cover_path = write_cover(&dir);

    // Clean UTF-16 (v2.3) and UTF-8 (v2.4) tags are writable.
    let utf16_title: Vec<u8> = {
        let mut payload = vec![1, 0xFF, 0xFE];
        for unit in "中文标题".encode_utf16() {
            payload.extend_from_slice(&unit.to_le_bytes());
        }
        payload
    };
    let utf16_mp3 = mp3_with_tag(
        &dir,
        "utf16_clean.mp3",
        &build_id3v2(3, 0, &[("TIT2", &utf16_title)]),
    );
    assert_eq!(
        check_file_encoding(&utf16_mp3).status,
        EncodingStatus::Clean
    );
    let capabilities = tag_capabilities(&utf16_mp3).expect("utf16 capabilities");
    assert!(
        capabilities.writable,
        "utf16 clean mp3 writable: {:?}",
        capabilities.reason
    );
    let temp = dir.join("utf16-clean.tmp");
    let changes = TagChanges {
        title: Some(Some("改写标题".to_string())),
        ..TagChanges::default()
    };
    tag_write_temp(&utf16_mp3, &temp, &changes, CoverWrite::Keep).expect("utf16 clean write");
    assert_eq!(
        read_track_metadata(&temp, false).unwrap().title.as_deref(),
        Some("改写标题")
    );
    assert!(temp.exists());
    let _ = fs::remove_file(&temp);

    let mut utf8_payload = vec![3];
    utf8_payload.extend_from_slice("中文标题".as_bytes());
    let utf8_tag = build_id3v2(4, 0, &[("TIT2", &utf8_payload)]);
    let utf8_mp3 = mp3_with_tag(&dir, "utf8_clean.mp3", &utf8_tag);
    assert_eq!(check_file_encoding(&utf8_mp3).status, EncodingStatus::Clean);
    assert!(tag_capabilities(&utf8_mp3).unwrap().writable);

    // GBK bytes declared as ISO-8859-1 in ID3v2.3: 中文 = D6 D0 CE C4.
    let gbk_payload = vec![0u8, 0xD6, 0xD0, 0xCE, 0xC4];
    let gbk_tag = build_id3v2(3, 0, &[("TIT2", &gbk_payload)]);
    let gbk_mp3 = mp3_with_tag(&dir, "gbk_suspicious.mp3", &gbk_tag);
    let report = check_file_encoding(&gbk_mp3);
    println!(
        "ENCODING gbk status={} suspicious_frames={}",
        report.status.as_str(),
        report.suspicious_frames
    );
    assert_eq!(report.status, EncodingStatus::SuspectedGbk);
    assert!(report.suspicious_frames >= 1);
    assert_eq!(report.reason_code(), Some("ENCODING_SUSPECTED"));
    let capabilities = tag_capabilities(&gbk_mp3).expect("gbk capabilities");
    println!(
        "CAPABILITY format=mp3-gbk writable={} playable={} reason={:?} encoding={} cover_writable={} fields={:?}",
        capabilities.writable,
        capabilities.playable,
        capabilities.reason,
        capabilities.encoding.status.as_str(),
        capabilities.cover_writable,
        capabilities.fields
    );
    assert!(capabilities.readable);
    assert!(!capabilities.writable);
    assert_eq!(capabilities.reason.as_deref(), Some("ENCODING_SUSPECTED"));
    assert!(!capabilities.cover_writable);
    assert_eq!(
        capabilities.cover_reason.as_deref(),
        Some("ENCODING_SUSPECTED")
    );
    assert!(capabilities.fields.is_empty());
    let gbk_source_hash = file_hash(&gbk_mp3);
    let temp = dir.join("gbk-reject.tmp");
    let failure = tag_write_temp(&gbk_mp3, &temp, &TagChanges::default(), CoverWrite::Keep)
        .expect_err("gbk track must be read-only");
    assert_eq!(failure.code, TagWriteErrorCode::EncodingSuspected);
    assert!(!temp.exists());
    let failure = tag_write_temp(
        &gbk_mp3,
        &temp,
        &TagChanges::default(),
        CoverWrite::Set(cover_path.clone()),
    )
    .expect_err("gbk track cover write must be rejected");
    assert_eq!(failure.code, TagWriteErrorCode::EncodingSuspected);
    assert_eq!(file_hash(&gbk_mp3), gbk_source_hash);

    // ID3v2 unsynchronisation flag: cannot verify -> unverified/read-only.
    let unsync_tag = build_id3v2(3, 0x80, &[]);
    let unsync_mp3 = mp3_with_tag(&dir, "unsync.mp3", &unsync_tag);
    assert_eq!(
        check_file_encoding(&unsync_mp3).status,
        EncodingStatus::Unverified
    );
    let capabilities = tag_capabilities(&unsync_mp3).expect("unsync capabilities");
    println!(
        "CAPABILITY format=mp3-unsync readable={} playable={} writable={} reason={:?} encoding={}",
        capabilities.readable,
        capabilities.playable,
        capabilities.writable,
        capabilities.reason,
        capabilities.encoding.status.as_str()
    );
    assert!(!capabilities.writable);
    assert_eq!(capabilities.reason.as_deref(), Some("ENCODING_UNVERIFIED"));
    assert!(!capabilities.cover_writable);
    let temp = dir.join("unsync-reject.tmp");
    let failure = tag_write_temp(&unsync_mp3, &temp, &TagChanges::default(), CoverWrite::Keep)
        .expect_err("unverified track must be read-only");
    assert_eq!(failure.code, TagWriteErrorCode::EncodingUnverified);
    assert!(!temp.exists());

    // Invalid UTF-8 inside a FLAC VORBIS_COMMENT block.
    let bad_flac = copy_fixture(&dir, "tone_44100_stereo.flac", "invalid_utf8.flac");
    patch_flac_comment(&bad_flac);
    let report = check_file_encoding(&bad_flac);
    println!(
        "ENCODING flac-invalid-utf8 status={} suspicious_frames={}",
        report.status.as_str(),
        report.suspicious_frames
    );
    assert_eq!(report.status, EncodingStatus::InvalidUtf8);
    assert!(report.suspicious_frames >= 1);
    let capabilities = tag_capabilities(&bad_flac).expect("bad flac capabilities");
    println!(
        "CAPABILITY format=flac-invalid-utf8 readable={} playable={} writable={} reason={:?} encoding={}",
        capabilities.readable,
        capabilities.playable,
        capabilities.writable,
        capabilities.reason,
        capabilities.encoding.status.as_str()
    );
    assert!(!capabilities.writable);
    assert_eq!(capabilities.reason.as_deref(), Some("ENCODING_UNVERIFIED"));
    let temp = dir.join("bad-flac.tmp");
    let failure = tag_write_temp(&bad_flac, &temp, &TagChanges::default(), CoverWrite::Keep)
        .expect_err("invalid utf8 flac must be read-only");
    assert_eq!(failure.code, TagWriteErrorCode::EncodingUnverified);
    assert!(!temp.exists());

    // Invalid UTF-8 inside OpusTags.
    let bad_opus = copy_fixture(&dir, "tone_48000_stereo.opus", "invalid_utf8.opus");
    patch_opus_comment(&bad_opus);
    let report = check_file_encoding(&bad_opus);
    println!(
        "ENCODING opus-invalid-utf8 status={} suspicious_frames={}",
        report.status.as_str(),
        report.suspicious_frames
    );
    assert_eq!(report.status, EncodingStatus::InvalidUtf8);
    let capabilities = tag_capabilities(&bad_opus).expect("bad opus capabilities");
    println!(
        "CAPABILITY format=opus-invalid-utf8 readable={} playable={} writable={} reason={:?} encoding={}",
        capabilities.readable,
        capabilities.playable,
        capabilities.writable,
        capabilities.reason,
        capabilities.encoding.status.as_str()
    );
    assert!(!capabilities.writable);
    assert_eq!(capabilities.reason.as_deref(), Some("ENCODING_UNVERIFIED"));
    let temp = dir.join("bad-opus.tmp");
    let failure = tag_write_temp(&bad_opus, &temp, &TagChanges::default(), CoverWrite::Keep)
        .expect_err("invalid utf8 opus must be read-only");
    assert_eq!(failure.code, TagWriteErrorCode::EncodingUnverified);
    assert!(!temp.exists());

    // GBK bytes in an APE text item (must be UTF-8).
    let bad_ape = dir.join("invalid_utf8.ape");
    let source_ape = fs::read(fixtures_dir().join("tone_44100_stereo.ape")).unwrap();
    fs::write(&bad_ape, ape_with_gbk_title(&source_ape)).unwrap();
    let report = check_file_encoding(&bad_ape);
    println!(
        "ENCODING ape-gbk status={} suspicious_frames={}",
        report.status.as_str(),
        report.suspicious_frames
    );
    assert_eq!(report.status, EncodingStatus::InvalidUtf8);
    let capabilities = tag_capabilities(&bad_ape).expect("bad ape capabilities");
    println!(
        "CAPABILITY format=ape-invalid-utf8 readable={} playable={} writable={} reason={:?} encoding={}",
        capabilities.readable,
        capabilities.playable,
        capabilities.writable,
        capabilities.reason,
        capabilities.encoding.status.as_str()
    );
    assert!(!capabilities.writable);
    assert_eq!(capabilities.reason.as_deref(), Some("ENCODING_UNVERIFIED"));
    let temp = dir.join("bad-ape.tmp");
    let failure = tag_write_temp(&bad_ape, &temp, &TagChanges::default(), CoverWrite::Keep)
        .expect_err("invalid utf8 ape must be read-only");
    assert_eq!(failure.code, TagWriteErrorCode::EncodingUnverified);
    assert!(!temp.exists());
}

fn patch_flac_comment(path: &Path) {
    let mut bytes = fs::read(path).unwrap();
    let flac_start = if bytes.starts_with(b"ID3") {
        10 + (((bytes[6] as usize) << 21)
            | ((bytes[7] as usize) << 14)
            | ((bytes[8] as usize) << 7)
            | bytes[9] as usize)
    } else {
        0
    };
    assert_eq!(&bytes[flac_start..flac_start + 4], b"fLaC");
    let mut position = flac_start + 4;
    loop {
        let last = bytes[position] & 0x80 != 0;
        let block_type = bytes[position] & 0x7F;
        let length = ((bytes[position + 1] as usize) << 16)
            | ((bytes[position + 2] as usize) << 8)
            | bytes[position + 3] as usize;
        let data = position + 4;
        if block_type == 4 {
            let vendor_len = u32::from_le_bytes(bytes[data..data + 4].try_into().unwrap()) as usize;
            let mut cursor = data + 4 + vendor_len;
            let count = u32::from_le_bytes(bytes[cursor..cursor + 4].try_into().unwrap());
            cursor += 4;
            assert!(count >= 1, "fixture must carry at least one Vorbis comment");
            let comment_len =
                u32::from_le_bytes(bytes[cursor..cursor + 4].try_into().unwrap()) as usize;
            cursor += 4;
            assert!(comment_len >= 1);
            bytes[cursor + comment_len - 1] = 0xFF;
            fs::write(path, bytes).unwrap();
            return;
        }
        position = data + length;
        assert!(!last, "no VORBIS_COMMENT block in FLAC fixture");
    }
}

fn patch_opus_comment(path: &Path) {
    let mut bytes = fs::read(path).unwrap();
    // The FFmpeg fixture uses a lowercase `encoder=` key; lofty writes `ENCODER=`.
    let position = [b"ENCODER=".as_slice(), b"encoder=".as_slice()]
        .into_iter()
        .find_map(|needle| {
            bytes
                .windows(needle.len())
                .position(|window| window == needle)
                .map(|start| (start, needle.len()))
        })
        .expect("OpusTags encoder comment");
    let value_start = position.0 + position.1;
    bytes[value_start] = 0xFF;
    fs::write(path, bytes).unwrap();
}

fn ape_with_gbk_title(source: &[u8]) -> Vec<u8> {
    let value = [0xD6u8, 0xD0, 0xCE, 0xC4];
    let mut items = Vec::new();
    items.extend_from_slice(&(value.len() as u32).to_le_bytes());
    items.extend_from_slice(&0u32.to_le_bytes());
    items.extend_from_slice(b"Title\0");
    items.extend_from_slice(&value);
    let size = (items.len() + 32) as u32;
    let mut footer = Vec::new();
    footer.extend_from_slice(b"APETAGEX");
    footer.extend_from_slice(&2000u32.to_le_bytes());
    footer.extend_from_slice(&size.to_le_bytes());
    footer.extend_from_slice(&1u32.to_le_bytes());
    footer.extend_from_slice(&(1u32 << 30).to_le_bytes());
    footer.extend_from_slice(&[0u8; 8]);
    let mut bytes = source.to_vec();
    bytes.extend_from_slice(&items);
    bytes.extend_from_slice(&footer);
    bytes
}

#[test]
fn replace_and_rollback_wrappers() {
    let dir = TestDir::new("replace");
    let track = copy_fixture(&dir, "tone_44100_stereo.mp3", "replace_track.mp3");
    let original_hash = file_hash(&track);
    let temp = dir.join("replace.tmp");
    let changes = TagChanges {
        title: Some(Some("替换测试".to_string())),
        ..TagChanges::default()
    };
    let result = tag_write_temp(&track, &temp, &changes, CoverWrite::Keep).expect("write temp");
    let backup = dir.join("replace.bak");
    let outcome = tag_replace(&track, &temp, &backup).expect("tag_replace");
    assert!(outcome.succeeded, "tag_replace outcome: {outcome:?}");
    assert_eq!(file_hash(&track), result.written_sha256);
    assert_eq!(file_hash(&backup), original_hash);
    assert!(!temp.exists());
    assert_eq!(seen(&track).title.as_deref(), Some("替换测试"));
    tag_rollback(&backup, &track).expect("tag_rollback");
    assert_eq!(
        file_hash(&track),
        original_hash,
        "rollback restores original bytes"
    );
    assert!(!backup.exists());
    assert_eq!(seen(&track).title, None);
}
