//! Audio metadata and embedded cover-art extraction via lofty 0.26.
//!
//! The scanner-facing fields are flat and optional: missing tags stay `None`.
//! Errors only ever mention the file name, never the full path.

use std::path::Path;

use anyhow::{Context, Result};
use lofty::ape::{APE_PICTURE_TYPES, ApeFile};
use lofty::config::ParseOptions;
use lofty::file::{AudioFile, FileType, TaggedFile, TaggedFileExt};
use lofty::picture::{Picture, PictureType};
use lofty::prelude::Accessor;
use lofty::probe::Probe;
use lofty::tag::{ItemKey, ItemValue, Tag, TagExt};

use crate::logging::display_name;

/// Audio metadata (and optional embedded cover art) read from one file.
///
/// Numeric fields are `Option<u32>`; absent tags/properties stay `None`.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct TrackMetadata {
    pub title: Option<String>,
    pub artist: Option<String>,
    pub album: Option<String>,
    pub album_artist: Option<String>,
    pub genre: Option<String>,
    /// Release/recording year parsed from the tag date (e.g. `2024`).
    pub year: Option<u32>,
    pub track_number: Option<u32>,
    pub disc_number: Option<u32>,
    /// Track duration from lofty's audio properties in milliseconds (saturating at `u32::MAX`).
    pub duration_ms: Option<u32>,
    pub sample_rate: Option<u32>,
    pub channels: Option<u32>,
    /// PCM bit depth where the format provides it (e.g. FLAC/WAV); `None` for lossy MP3.
    pub bit_depth: Option<u32>,
    /// Raw embedded cover bytes. Only read when `include_cover` is `true`.
    pub cover_bytes: Option<Vec<u8>>,
    /// MIME type reported for the selected cover (e.g. `image/png`), when known.
    pub cover_mime: Option<String>,
}

/// Read tags, audio properties and (optionally) embedded cover art for `path`.
///
/// Supports the containers lofty 0.26 reads, including MP3, FLAC and WAV. The
/// file type is guessed from the content first and from the file extension as a
/// fallback. Missing tags remain `None`.
///
/// When `include_cover` is `false`, cover art is not decoded at all
/// (`ParseOptions::read_cover_art(false)`) and both cover fields are `None`.
/// When it is `true`, the front cover is preferred and the first non-empty
/// picture is used otherwise.
///
/// Errors contain only the file name, never the full path.
pub fn read_track_metadata(path: &Path, include_cover: bool) -> Result<TrackMetadata> {
    let name = display_name(path);
    let options = ParseOptions::new().read_cover_art(include_cover);
    let probe = Probe::open(path)
        .with_context(|| format!("open {name}"))?
        .options(options)
        .guess_file_type()
        .with_context(|| format!("sniff {name}"))?;
    let tagged = probe.read().with_context(|| format!("parse {name}"))?;

    let properties = tagged.properties();
    let duration = properties.duration();
    let mut metadata = TrackMetadata {
        duration_ms: (!duration.is_zero())
            .then(|| u32::try_from(duration.as_millis()).unwrap_or(u32::MAX)),
        sample_rate: properties.sample_rate(),
        channels: properties.channels().map(u32::from),
        bit_depth: properties.bit_depth().map(u32::from),
        ..TrackMetadata::default()
    };

    if let Some(tag) = pick_tag(&tagged) {
        metadata.title = tag.title().map(|value| value.into_owned());
        metadata.artist = tag.artist().map(|value| value.into_owned());
        metadata.album = tag.album().map(|value| value.into_owned());
        metadata.album_artist = tag.get_string(ItemKey::AlbumArtist).map(str::to_owned);
        metadata.genre = tag.genre().map(|value| value.into_owned());
        metadata.year = tag
            .date()
            .map(|date| u32::from(date.year))
            .filter(|year| *year != 0);
        metadata.track_number = tag.track();
        metadata.disc_number = tag.disk();

        if include_cover {
            if let Some(picture) = pick_cover(tag) {
                metadata.cover_mime = picture.mime_type().map(|mime| mime.as_str().to_owned());
                metadata.cover_bytes = Some(picture.data().to_vec());
            }
        }
    }

    // lofty 0.26 keeps APE cover art as binary tag items, so the generic tag
    // conversion above exposes no pictures for APE files. Read the binary
    // `Cover Art (...)` items directly through the APE reader so an APE cover
    // written by `tag_write` is visible to the scanner/metadata path.
    if include_cover && metadata.cover_bytes.is_none() && tagged.file_type() == FileType::Ape {
        if let Some((bytes, mime)) = read_ape_cover(path) {
            metadata.cover_bytes = Some(bytes);
            metadata.cover_mime = mime;
        }
    }

    Ok(metadata)
}

/// Reads the selectable APE cover (front cover preferred, otherwise the first
/// non-empty `Cover Art (...)` binary item) for `path`.
fn read_ape_cover(path: &Path) -> Option<(Vec<u8>, Option<String>)> {
    let mut file = std::fs::File::open(path).ok()?;
    let ape_file = ApeFile::read_from(&mut file, ParseOptions::new().read_cover_art(true)).ok()?;
    let tag = ape_file.ape()?;
    let mut fallback: Option<Picture> = None;
    for key in APE_PICTURE_TYPES {
        let Some(item) = tag.get(key) else {
            continue;
        };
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
            return Some((
                picture.data().to_vec(),
                picture.mime_type().map(|mime| mime.as_str().to_owned()),
            ));
        }
        if fallback.is_none() {
            fallback = Some(picture);
        }
    }
    fallback.map(|picture| {
        (
            picture.data().to_vec(),
            picture.mime_type().map(|mime| mime.as_str().to_owned()),
        )
    })
}

/// Prefer the primary tag (ID3v2 for MP3/WAV, Vorbis comments for FLAC), falling
/// back to the first non-empty tag (e.g. RIFF INFO or ID3v1).
fn pick_tag(tagged: &TaggedFile) -> Option<&Tag> {
    tagged
        .primary_tag()
        .filter(|tag| !tag.is_empty())
        .or_else(|| tagged.tags().iter().find(|tag| !tag.is_empty()))
}

/// Pick the front cover when present (and non-empty), otherwise the first
/// non-empty embedded picture.
fn pick_cover(tag: &Tag) -> Option<&Picture> {
    let non_empty = || {
        tag.pictures()
            .iter()
            .filter(|picture| !picture.data().is_empty())
    };
    non_empty()
        .find(|picture| picture.pic_type() == PictureType::CoverFront)
        .or_else(|| non_empty().next())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    fn repo_root() -> PathBuf {
        PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
    }

    fn tagged_fixture(name: &str) -> PathBuf {
        PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("tests")
            .join("fixtures")
            .join(name)
    }

    fn untagged_fixture(name: &str) -> PathBuf {
        repo_root().join("fixtures").join("audio").join(name)
    }

    fn assert_exists(path: &Path) {
        assert!(
            path.exists(),
            "missing fixture {} — run scripts/gen-audio-fixtures.ps1 and restore native/rust_core/tests/fixtures",
            path.display()
        );
    }

    #[test]
    fn tagged_mp3_tags_properties_and_cover() {
        let path = tagged_fixture("tagged_cover.mp3");
        assert_exists(&path);
        let metadata = read_track_metadata(&path, true).expect("read tagged mp3");

        assert_eq!(metadata.title.as_deref(), Some("Tagged Probe Song"));
        assert_eq!(metadata.artist.as_deref(), Some("Probe Artist"));
        assert_eq!(metadata.album.as_deref(), Some("Probe Album"));
        assert_eq!(metadata.album_artist.as_deref(), Some("Probe Album Artist"));
        assert_eq!(metadata.genre.as_deref(), Some("Test Genre"));
        assert_eq!(metadata.year, Some(2024));
        assert_eq!(metadata.track_number, Some(3));
        assert_eq!(metadata.disc_number, Some(2));
        assert_eq!(metadata.sample_rate, Some(44_100));
        assert_eq!(metadata.channels, Some(2));
        assert_eq!(metadata.bit_depth, None, "MP3 is lossy: no PCM bit depth");
        let duration_ms = metadata.duration_ms.expect("mp3 duration");
        assert!(
            (1_300..=1_700).contains(&duration_ms),
            "unexpected mp3 duration_ms {duration_ms}"
        );

        let cover = metadata.cover_bytes.as_ref().expect("mp3 cover bytes");
        assert!(!cover.is_empty());
        assert_eq!(
            cover.get(..4),
            Some(&[0x89, b'P', b'N', b'G'][..]),
            "PNG signature"
        );
        assert_eq!(metadata.cover_mime.as_deref(), Some("image/png"));
    }

    #[test]
    fn tagged_flac_tags_properties_and_cover() {
        let path = tagged_fixture("tagged_cover.flac");
        assert_exists(&path);
        let metadata = read_track_metadata(&path, true).expect("read tagged flac");

        assert_eq!(metadata.title.as_deref(), Some("Tagged FLAC Song"));
        assert_eq!(metadata.artist.as_deref(), Some("Probe Artist"));
        assert_eq!(metadata.album.as_deref(), Some("Probe Album"));
        assert_eq!(metadata.album_artist.as_deref(), Some("Probe Album Artist"));
        assert_eq!(metadata.genre.as_deref(), Some("Test Genre"));
        assert_eq!(metadata.year, Some(2025));
        assert_eq!(metadata.track_number, Some(7));
        assert_eq!(metadata.disc_number, Some(1));
        assert_eq!(metadata.sample_rate, Some(44_100));
        assert_eq!(metadata.channels, Some(2));
        assert_eq!(metadata.bit_depth, Some(16));
        let duration_ms = metadata.duration_ms.expect("flac duration");
        assert!(
            (1_450..=1_550).contains(&duration_ms),
            "unexpected flac duration_ms {duration_ms}"
        );

        let cover = metadata.cover_bytes.as_ref().expect("flac cover bytes");
        assert!(!cover.is_empty());
        assert_eq!(cover.get(..2), Some(&[0xFF, 0xD8][..]), "JPEG signature");
        assert_eq!(metadata.cover_mime.as_deref(), Some("image/jpeg"));
    }

    #[test]
    fn tagged_wav_tags_and_no_cover() {
        let path = tagged_fixture("tagged_nocover.wav");
        assert_exists(&path);
        let metadata = read_track_metadata(&path, true).expect("read tagged wav");

        assert_eq!(metadata.title.as_deref(), Some("Tagged WAV Song"));
        assert_eq!(metadata.artist.as_deref(), Some("Probe Artist"));
        assert_eq!(metadata.album.as_deref(), Some("Probe Album"));
        assert_eq!(metadata.album_artist.as_deref(), Some("Probe Album Artist"));
        assert_eq!(metadata.genre.as_deref(), Some("Test Genre"));
        assert_eq!(metadata.year, Some(2023));
        assert_eq!(metadata.track_number, Some(5));
        assert_eq!(metadata.disc_number, Some(1));
        assert_eq!(metadata.sample_rate, Some(44_100));
        assert_eq!(metadata.channels, Some(1));
        assert_eq!(metadata.bit_depth, Some(16));
        assert_eq!(metadata.duration_ms, Some(1_500));
        assert_eq!(metadata.cover_bytes, None, "fixture has no embedded cover");
        assert_eq!(metadata.cover_mime, None);
    }

    #[test]
    fn include_cover_false_never_reads_cover_art() {
        for name in ["tagged_cover.mp3", "tagged_cover.flac"] {
            let path = tagged_fixture(name);
            assert_exists(&path);
            let metadata = read_track_metadata(&path, false).expect("read without cover");
            assert!(metadata.title.is_some(), "{name}: tags must still be read");
            assert_eq!(
                metadata.cover_bytes, None,
                "{name}: cover bytes must not be read"
            );
            assert_eq!(
                metadata.cover_mime, None,
                "{name}: cover mime must not be read"
            );
        }
    }

    #[test]
    fn untagged_fixtures_keep_tags_none_and_still_report_properties() {
        // MP3 / FLAC / WAV without any tags (existing generated S0-04 fixtures).
        let mp3 = read_track_metadata(&untagged_fixture("tone_44100_stereo.mp3"), true).unwrap();
        assert_eq!(mp3.title, None);
        assert_eq!(mp3.artist, None);
        assert_eq!(mp3.album, None);
        assert_eq!(mp3.album_artist, None);
        assert_eq!(mp3.genre, None);
        assert_eq!(mp3.year, None);
        assert_eq!(mp3.track_number, None);
        assert_eq!(mp3.disc_number, None);
        assert_eq!(mp3.cover_bytes, None);
        assert_eq!(mp3.cover_mime, None);
        assert_eq!(mp3.sample_rate, Some(44_100));
        assert_eq!(mp3.channels, Some(2));
        let duration_ms = mp3.duration_ms.expect("mp3 duration");
        assert!(
            (1_400..=1_600).contains(&duration_ms),
            "unexpected mp3 duration_ms {duration_ms}"
        );

        let flac = read_track_metadata(&untagged_fixture("tone_44100_stereo.flac"), true).unwrap();
        assert_eq!(flac.title, None);
        assert_eq!(flac.artist, None);
        assert_eq!(flac.album, None);
        assert_eq!(flac.cover_bytes, None);
        assert_eq!(flac.sample_rate, Some(44_100));
        assert_eq!(flac.channels, Some(2));
        assert_eq!(flac.bit_depth, Some(16));
        assert_eq!(flac.duration_ms, Some(1_500));

        let wav = read_track_metadata(&untagged_fixture("tone_48000_stereo.wav"), false).unwrap();
        assert_eq!(wav.title, None);
        assert_eq!(wav.artist, None);
        assert_eq!(wav.genre, None);
        assert_eq!(wav.cover_bytes, None);
        assert_eq!(wav.sample_rate, Some(48_000));
        assert_eq!(wav.channels, Some(2));
        assert_eq!(wav.bit_depth, Some(16));
        assert_eq!(wav.duration_ms, Some(1_500));
        assert_eq!(
            wav,
            read_track_metadata(&untagged_fixture("tone_48000_stereo.wav"), true).unwrap()
        );
    }

    #[test]
    fn ape_and_opus_fixtures_report_audio_properties() {
        // lofty 0.26 reads Monkey's Audio and Ogg/Opus natively. The library
        // scanner needs at least a usable duration and sample rate/channels so
        // newly allowed .ape/.opus files ingest without metadata errors.
        let ape = read_track_metadata(&untagged_fixture("tone_44100_stereo.ape"), true)
            .expect("read APE fixture with lofty");
        assert_eq!(ape.title, None);
        assert_eq!(ape.artist, None);
        assert_eq!(ape.album, None);
        assert_eq!(ape.cover_bytes, None);
        assert_eq!(ape.sample_rate, Some(44_100), "APE sample rate");
        assert_eq!(ape.channels, Some(2), "APE channels");
        assert_eq!(ape.bit_depth, Some(16), "APE bit depth");
        let ape_duration = ape.duration_ms.expect("APE duration must be available");
        assert!(
            (1_450..=1_550).contains(&ape_duration),
            "unexpected APE duration_ms {ape_duration}"
        );

        let opus = read_track_metadata(&untagged_fixture("tone_48000_stereo.opus"), true)
            .expect("read Opus fixture with lofty");
        assert_eq!(opus.title, None);
        assert_eq!(opus.cover_bytes, None);
        assert_eq!(opus.sample_rate, Some(48_000), "Opus sample rate");
        assert_eq!(opus.channels, Some(2), "Opus channels");
        assert_eq!(opus.bit_depth, None, "Opus is lossy: no PCM bit depth");
        let opus_duration = opus.duration_ms.expect("Opus duration must be available");
        assert!(
            (1_450..=1_600).contains(&opus_duration),
            "unexpected Opus duration_ms {opus_duration}"
        );
    }
    #[test]
    fn malformed_and_missing_files_error_with_only_the_file_name() {
        let dir = std::env::temp_dir().join("pm_audio_metadata_secret_dir");
        std::fs::create_dir_all(&dir).unwrap();
        let garbage = dir.join("garbage_probe.mp3");
        std::fs::write(
            &garbage,
            b"this is definitely not an audio file, only garbage bytes",
        )
        .unwrap();

        let err = read_track_metadata(&garbage, true).unwrap_err();
        let text = format!("{err:#}");
        assert!(
            text.contains("garbage_probe.mp3"),
            "error names the file: {text}"
        );
        assert!(
            !text.contains("secret_dir"),
            "error must not leak directories: {text}"
        );
        assert!(
            !text.contains(&dir.to_string_lossy().to_string()),
            "error must not leak the temp path: {text}"
        );
        let _ = std::fs::remove_file(&garbage);
        let _ = std::fs::remove_dir(&dir);

        let missing = Path::new("Z:/definitely/not/here/secret_dir/missing_metadata.mp3");
        let err = read_track_metadata(missing, false).unwrap_err();
        let text = format!("{err:#}");
        assert!(
            text.contains("missing_metadata.mp3"),
            "error names the file: {text}"
        );
        assert!(
            !text.contains("secret_dir"),
            "error must not leak directories: {text}"
        );
    }
}
