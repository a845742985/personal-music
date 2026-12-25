//! FRB-exposed metadata API for the PC scanner. Keep this layer thin: tag and
//! cover parsing live in `native/rust_core` (`pm_audio::metadata`).

use std::path::Path;

use anyhow::Result;
use pm_audio::metadata::{read_track_metadata, TrackMetadata};

/// Audio file metadata plus optional embedded cover art, mirroring
/// `pm_audio::metadata::TrackMetadata` for Dart.
#[derive(Clone, Debug)]
pub struct AudioFileMetadata {
    pub title: Option<String>,
    pub artist: Option<String>,
    pub album: Option<String>,
    pub album_artist: Option<String>,
    pub genre: Option<String>,
    pub year: Option<u32>,
    pub track_number: Option<u32>,
    pub disc_number: Option<u32>,
    pub duration_ms: Option<u32>,
    pub sample_rate: Option<u32>,
    pub channels: Option<u32>,
    pub bit_depth: Option<u32>,
    pub cover_bytes: Option<Vec<u8>>,
    pub cover_mime: Option<String>,
}

impl From<TrackMetadata> for AudioFileMetadata {
    fn from(metadata: TrackMetadata) -> Self {
        Self {
            title: metadata.title,
            artist: metadata.artist,
            album: metadata.album,
            album_artist: metadata.album_artist,
            genre: metadata.genre,
            year: metadata.year,
            track_number: metadata.track_number,
            disc_number: metadata.disc_number,
            duration_ms: metadata.duration_ms,
            sample_rate: metadata.sample_rate,
            channels: metadata.channels,
            bit_depth: metadata.bit_depth,
            cover_bytes: metadata.cover_bytes,
            cover_mime: metadata.cover_mime,
        }
    }
}

/// Read audio metadata from `path` (MP3/FLAC/WAV and other lofty 0.26 formats).
///
/// `include_cover` controls whether embedded cover art is decoded and returned
/// in `cover_bytes`/`cover_mime`; when false both stay `None`. Missing tags
/// stay `None`. Errors contain only the file name, never the full path. FRB
/// runs this off the UI thread.
pub fn audio_read_metadata(path: String, include_cover: bool) -> Result<AudioFileMetadata> {
    read_track_metadata(Path::new(&path), include_cover).map(AudioFileMetadata::from)
}
