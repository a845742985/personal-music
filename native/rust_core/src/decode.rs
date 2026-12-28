//! Decoding of MP3 / FLAC / WAV (Symphonia) and APE / Opus / Ogg (FFmpeg
//! sidecar, see `sidecar.rs`) into interleaved f32 PCM.
//!
//! The whole track is decoded into memory (S0 fixtures are short). The probe
//! keeps the decoded source sample rate and channel count and never resamples.

use std::fs::File;
use std::io::{ErrorKind, Read, Seek, SeekFrom};
use std::path::Path;
use std::sync::Arc;
use std::time::Instant;

use anyhow::{Context, Result, anyhow, bail};
use symphonia::core::audio::sample::Sample as _;
use symphonia::core::codecs::audio::AudioDecoderOptions;
use symphonia::core::errors::Error as SymphoniaError;
use symphonia::core::formats::probe::Hint;
use symphonia::core::formats::{FormatOptions, TrackType};
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::MetadataOptions;

use crate::sidecar::{self, SidecarKind};

/// A fully decoded track kept in memory as interleaved f32 samples.
#[derive(Debug, Clone)]
pub struct DecodedTrack {
    /// Source sample rate in Hz (44.1 / 48 / 96 kHz fixtures).
    pub sample_rate: u32,
    /// Source channel count (1 = mono, 2 = stereo, ...).
    pub channels: u16,
    /// Interleaved samples in `-1.0..=1.0`, exactly `frames * channels` long.
    pub samples: Arc<[f32]>,
    /// Packets skipped because one packet failed to decode (corrupt data tolerance).
    pub skipped_packets: usize,
    /// Wall time spent decoding (open + demux + decode), in milliseconds.
    pub decode_ms: f64,
}

impl DecodedTrack {
    /// Number of complete frames (one sample per channel).
    pub fn frames(&self) -> u64 {
        if self.channels == 0 {
            0
        } else {
            (self.samples.len() / self.channels as usize) as u64
        }
    }

    /// Duration in milliseconds derived from the decoded frames and source rate.
    pub fn duration_ms(&self) -> f64 {
        crate::playback::frames_to_ms(self.frames(), self.sample_rate)
    }
}

/// Symphonia-handled extension families.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum SymphoniaKind {
    Mp3,
    Flac,
    Wav,
}

impl SymphoniaKind {
    fn extension(self) -> &'static str {
        match self {
            Self::Mp3 => ".mp3",
            Self::Flac => ".flac",
            Self::Wav => ".wav",
        }
    }

    /// Container short name reported by Symphonia's FormatInfo.
    fn expected_container(self) -> &'static str {
        match self {
            Self::Mp3 => "mp3",
            Self::Flac => "flac",
            Self::Wav => "wave",
        }
    }
}

/// Decoder selected for a file by its extension.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum DecodeRoute {
    /// Symphonia handles MP3 / FLAC / WAV.
    Symphonia(SymphoniaKind),
    /// The FFmpeg sidecar handles APE / Opus / Ogg.
    Sidecar(SidecarKind),
    /// Unknown or missing extension: explicit unsupported error.
    Unsupported,
}

/// Extension-based routing (case-insensitive; never by trying one decoder and
/// falling back to the other).
pub(crate) fn route_for_path(path: &Path) -> DecodeRoute {
    let extension = path
        .extension()
        .and_then(|ext| ext.to_str())
        .map(str::to_ascii_lowercase);
    match extension.as_deref() {
        Some("mp3") => DecodeRoute::Symphonia(SymphoniaKind::Mp3),
        Some("flac") => DecodeRoute::Symphonia(SymphoniaKind::Flac),
        Some("wav") => DecodeRoute::Symphonia(SymphoniaKind::Wav),
        Some("ape") => DecodeRoute::Sidecar(SidecarKind::Ape),
        Some("opus") => DecodeRoute::Sidecar(SidecarKind::Opus),
        Some("ogg") => DecodeRoute::Sidecar(SidecarKind::Ogg),
        _ => DecodeRoute::Unsupported,
    }
}

/// Decode one audio file to interleaved f32 PCM.
///
/// MP3 / FLAC / WAV use Symphonia. `.ape`, `.opus` and `.ogg` are decoded by
/// the FFmpeg sidecar (case-insensitive extension routing). Unknown or missing
/// extensions are rejected explicitly. A Symphonia failure never falls back to
/// the sidecar, and vice versa; the file container must match the extension.
///
/// Error messages only contain the file name (plus safe container/codec
/// tokens), never the full path, so callers can log them safely.
pub fn decode_file(path: &Path) -> Result<DecodedTrack> {
    match route_for_path(path) {
        DecodeRoute::Symphonia(kind) => decode_symphonia(path, kind),
        DecodeRoute::Sidecar(kind) => sidecar::decode_sidecar(path, kind),
        DecodeRoute::Unsupported => {
            let name = path
                .file_name()
                .and_then(|n| n.to_str())
                .unwrap_or("<unnamed>")
                .to_string();
            bail!(
                "{name}: unsupported audio file extension (supported: .mp3, .flac, .wav, .ape, .opus, .ogg)"
            );
        }
    }
}

fn decode_symphonia(path: &Path, kind: SymphoniaKind) -> Result<DecodedTrack> {
    let name = path
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("<unnamed>")
        .to_string();
    let started = Instant::now();

    let mut file = File::open(path).with_context(|| format!("open {name}"))?;
    if kind == SymphoniaKind::Mp3 {
        // Symphonia's MP3 probe scans for sync words and can accept arbitrary
        // binary data (for example an APE file renamed .mp3). Require an ID3
        // tag or a structurally valid MPEG audio header at the start instead.
        let mut prefix = [0u8; 4];
        let filled = read_prefix(&mut file, &mut prefix).with_context(|| format!("open {name}"))?;
        if !looks_like_mp3(&prefix[..filled]) {
            bail!(
                "{name}: file container does not match the .mp3 extension (no ID3 tag or MPEG audio header); refusing to decode"
            );
        }
        file.seek(SeekFrom::Start(0))
            .with_context(|| format!("open {name}"))?;
    }
    let mss = MediaSourceStream::new(Box::new(file), Default::default());

    // The extension is only a hint; the probe still inspects the content.
    let mut hint = Hint::new();
    if let Some(ext) = path.extension().and_then(|e| e.to_str()) {
        hint.with_extension(ext);
    }

    let mut format = symphonia::default::get_probe()
        .probe(
            &hint,
            mss,
            FormatOptions::default(),
            MetadataOptions::default(),
        )
        .with_context(|| format!("probe {name}: unsupported or unreadable audio container"))?;

    let detected = format.format_info().short_name;
    if !detected.eq_ignore_ascii_case(kind.expected_container()) {
        bail!(
            "{name}: file container does not match the {} extension (detected '{}', expected '{}'); refusing to decode",
            kind.extension(),
            detected,
            kind.expected_container()
        );
    }

    let (track_id, audio_params) = {
        let track = format
            .default_track(TrackType::Audio)
            .ok_or_else(|| anyhow!("{name}: no audio track found"))?;
        let params = track
            .codec_params
            .as_ref()
            .and_then(|p| p.audio())
            .cloned()
            .ok_or_else(|| anyhow!("{name}: audio track has no codec parameters"))?;
        (track.id, params)
    };

    let mut decoder = symphonia::default::get_codecs()
        .make_audio_decoder(&audio_params, &AudioDecoderOptions::default())
        .with_context(|| format!("{name}: no decoder for this codec"))?;

    // Pre-size from container metadata when available, but trust decoded frames
    // for the final counts.
    let mut samples: Vec<f32> = Vec::new();
    let mut sample_rate: u32 = audio_params.sample_rate.unwrap_or(0);
    let mut channels: u16 = audio_params
        .channels
        .as_ref()
        .map(|c| c.count() as u16)
        .unwrap_or(0);
    let mut skipped_packets: usize = 0;

    loop {
        let packet = match format.next_packet() {
            Ok(Some(packet)) => packet,
            Ok(None) => break,
            Err(SymphoniaError::IoError(err)) if err.kind() == ErrorKind::UnexpectedEof => break,
            Err(SymphoniaError::ResetRequired) => {
                bail!("{name}: track list changed mid-stream; this probe does not handle resets");
            }
            Err(err) => return Err(anyhow!("{name}: demux failed: {err}")),
        };

        if packet.track_id != track_id {
            continue;
        }

        match decoder.decode(&packet) {
            Ok(buffer) => {
                let spec = buffer.spec();
                let rate = spec.rate();
                let channel_count = spec.channels().count();
                if rate == 0 || channel_count == 0 {
                    continue;
                }
                if sample_rate == 0 {
                    sample_rate = rate;
                }
                if channels == 0 {
                    channels = channel_count as u16;
                }
                if rate != sample_rate || channel_count != channels as usize {
                    bail!(
                        "{name}: decoded format changed mid-stream ({} Hz/{} ch -> {} Hz/{} ch); unsupported by this probe",
                        sample_rate,
                        channels,
                        rate,
                        channel_count
                    );
                }
                let sample_count = buffer.samples_interleaved();
                if sample_count == 0 {
                    continue;
                }
                let start = samples.len();
                samples.resize(start + sample_count, f32::MID);
                buffer.copy_to_slice_interleaved(&mut samples[start..]);
            }
            // A single corrupt packet is tolerated (skipped) like the upstream example;
            // any other error is fatal.
            Err(SymphoniaError::DecodeError(_)) | Err(SymphoniaError::IoError(_)) => {
                skipped_packets += 1;
            }
            Err(err) => return Err(anyhow!("{name}: decode failed: {err}")),
        }
    }

    if sample_rate == 0 || channels == 0 {
        bail!("{name}: could not determine sample rate / channel count");
    }
    let frames = samples.len() / channels as usize;
    if frames == 0 {
        bail!("{name}: decoded zero audio frames");
    }
    // Keep only whole frames.
    samples.truncate(frames * channels as usize);

    Ok(DecodedTrack {
        sample_rate,
        channels,
        samples: Arc::from(samples),
        skipped_packets,
        decode_ms: started.elapsed().as_secs_f64() * 1000.0,
    })
}

fn read_prefix(file: &mut File, buf: &mut [u8]) -> std::io::Result<usize> {
    let mut filled = 0usize;
    while filled < buf.len() {
        match file.read(&mut buf[filled..]) {
            Ok(0) => break,
            Ok(count) => filled += count,
            Err(err) if err.kind() == ErrorKind::Interrupted => continue,
            Err(err) => return Err(err),
        }
    }
    Ok(filled)
}

/// Conservative MP3 prefix check: ID3v2 tag or one structurally valid MPEG
/// audio frame header (MPEG 1/2/2.5, any layer, valid bitrate/sample-rate bits).
pub(crate) fn looks_like_mp3(prefix: &[u8]) -> bool {
    if prefix.starts_with(b"ID3") {
        return true;
    }
    if prefix.len() < 3 {
        return false;
    }
    let (b0, b1, b2) = (prefix[0], prefix[1], prefix[2]);
    if b0 != 0xFF || (b1 & 0xE0) != 0xE0 {
        return false;
    }
    let version = (b1 >> 3) & 0x03;
    let layer = (b1 >> 1) & 0x03;
    let bitrate_index = (b2 >> 4) & 0x0F;
    let sample_rate_index = (b2 >> 2) & 0x03;
    version != 0b01 && layer != 0b00 && bitrate_index != 0x0F && sample_rate_index != 0x03
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    use crate::sidecar::test_support::TempDir;

    fn fixtures_dir() -> PathBuf {
        // CARGO_MANIFEST_DIR = <repo>/native/rust_core
        PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("fixtures")
            .join("audio")
    }

    fn decode_fixture(name: &str) -> DecodedTrack {
        let path = fixtures_dir().join(name);
        assert!(
            path.exists(),
            "missing fixture {} — run scripts/gen-audio-fixtures.ps1 first",
            path.display()
        );
        decode_file(&path).unwrap_or_else(|e| panic!("decode {name} failed: {e:#}"))
    }

    #[test]
    fn decoded_track_frames_duration() {
        let track = DecodedTrack {
            sample_rate: 44_100,
            channels: 2,
            samples: Arc::from(vec![0.0f32; 66_150 * 2]),
            skipped_packets: 0,
            decode_ms: 0.0,
        };
        assert_eq!(track.frames(), 66_150);
        assert!((track.duration_ms() - 1500.0).abs() < 1e-9);
    }

    #[test]
    fn wav_fixtures_decode_at_their_source_rates() {
        for (name, rate, channels) in [
            ("tone_44100_stereo.wav", 44_100u32, 2u16),
            ("tone_48000_stereo.wav", 48_000, 2),
            ("tone_96000_stereo.wav", 96_000, 2),
            ("tone_44100_mono.wav", 44_100, 1),
        ] {
            let track = decode_fixture(name);
            assert_eq!(track.sample_rate, rate, "{name} sample rate");
            assert_eq!(track.channels, channels, "{name} channels");
            assert_eq!(track.frames(), (rate as f64 * 1.5) as u64, "{name} frames");
            assert_eq!(
                track.samples.len(),
                track.frames() as usize * channels as usize
            );
            assert_eq!(track.skipped_packets, 0, "{name}");
            let peak = track.samples.iter().fold(0.0f32, |m, v| m.max(v.abs()));
            assert!(peak > 0.7 && peak <= 0.85, "{name} peak {peak}");
            assert!(track.samples.iter().all(|v| v.is_finite()));
        }
    }

    #[test]
    fn flac_fixtures_decode_at_their_source_rates() {
        for (name, rate) in [
            ("tone_44100_stereo.flac", 44_100u32),
            ("tone_48000_stereo.flac", 48_000),
            ("tone_96000_stereo.flac", 96_000),
        ] {
            let track = decode_fixture(name);
            assert_eq!(track.sample_rate, rate, "{name} sample rate");
            assert_eq!(track.channels, 2, "{name} channels");
            assert_eq!(track.frames(), (rate as f64 * 1.5) as u64, "{name} frames");
            assert_eq!(track.skipped_packets, 0, "{name}");
            let peak = track.samples.iter().fold(0.0f32, |m, v| m.max(v.abs()));
            assert!(peak > 0.7 && peak <= 0.85, "{name} peak {peak}");
        }
    }

    #[test]
    fn mp3_fixtures_decode_at_their_source_rates() {
        for (name, rate) in [
            ("tone_44100_stereo.mp3", 44_100u32),
            ("tone_48000_stereo.mp3", 48_000),
        ] {
            let track = decode_fixture(name);
            assert_eq!(track.sample_rate, rate, "{name} sample rate");
            assert_eq!(track.channels, 2, "{name} channels");
            // MP3 is lossy and encoders add delay/padding. With Symphonia's default
            // gapless trimming the decoded frame count should be the 1.5 s source
            // length, but tolerate a small LAME/gapless discrepancy and report it.
            let expected = (rate as f64 * 1.5) as u64;
            let delta = track.frames().abs_diff(expected);
            assert!(
                delta <= 2400,
                "{name}: decoded {} frames, expected about {expected} (delta {delta})",
                track.frames()
            );
            assert_eq!(track.skipped_packets, 0, "{name}");
            let peak = track.samples.iter().fold(0.0f32, |m, v| m.max(v.abs()));
            assert!(peak > 0.7 && peak <= 0.9, "{name} peak {peak}");
        }
    }

    #[test]
    fn decoding_a_missing_or_garbage_file_is_an_error_without_path() {
        let err = decode_file(Path::new("Z:/definitely/not/here/secret_dir/tone.mp3")).unwrap_err();
        let text = format!("{err:#}");
        assert!(text.contains("tone.mp3"));
        assert!(
            !text.contains("secret_dir"),
            "error must not leak directories: {text}"
        );

        let tmp = std::env::temp_dir().join("pm_audio_garbage_fixture.wav");
        std::fs::write(
            &tmp,
            b"this is not a wav file, just garbage bytes for the probe",
        )
        .unwrap();
        let err = decode_file(&tmp).unwrap_err();
        let text = format!("{err:#}");
        assert!(
            text.contains("pm_audio_garbage_fixture.wav"),
            "unexpected error: {text}"
        );
        let _ = std::fs::remove_file(&tmp);
    }

    #[test]
    fn routing_uses_case_insensitive_extensions() {
        for (path, expected) in [
            ("tone.ape", DecodeRoute::Sidecar(SidecarKind::Ape)),
            ("tone.APE", DecodeRoute::Sidecar(SidecarKind::Ape)),
            ("tone.ApE", DecodeRoute::Sidecar(SidecarKind::Ape)),
            ("tone.opus", DecodeRoute::Sidecar(SidecarKind::Opus)),
            ("tone.OPUS", DecodeRoute::Sidecar(SidecarKind::Opus)),
            ("tone.OpUs", DecodeRoute::Sidecar(SidecarKind::Opus)),
            ("tone.ogg", DecodeRoute::Sidecar(SidecarKind::Ogg)),
            ("tone.OGG", DecodeRoute::Sidecar(SidecarKind::Ogg)),
            ("tone.OgG", DecodeRoute::Sidecar(SidecarKind::Ogg)),
            ("tone.mp3", DecodeRoute::Symphonia(SymphoniaKind::Mp3)),
            ("tone.MP3", DecodeRoute::Symphonia(SymphoniaKind::Mp3)),
            ("tone.flac", DecodeRoute::Symphonia(SymphoniaKind::Flac)),
            ("tone.FLAC", DecodeRoute::Symphonia(SymphoniaKind::Flac)),
            ("tone.wav", DecodeRoute::Symphonia(SymphoniaKind::Wav)),
            ("tone.WAV", DecodeRoute::Symphonia(SymphoniaKind::Wav)),
        ] {
            assert_eq!(route_for_path(Path::new(path)), expected, "{path}");
        }
    }

    #[test]
    fn unknown_or_missing_extensions_are_explicitly_unsupported() {
        for path in [
            "tone.m4a",
            "tone.aac",
            "tone.wma",
            "tone.bin",
            "tone.ape.bak",
            "tone",
            "tone.",
        ] {
            assert_eq!(
                route_for_path(Path::new(path)),
                DecodeRoute::Unsupported,
                "{path}"
            );
        }
    }

    #[test]
    fn symphonia_route_never_falls_back_to_sidecar() {
        let tmp = TempDir::new("no_fallback");
        let ape = std::fs::read(fixtures_dir().join("tone_44100_stereo.ape"))
            .expect("read APE fixture; run scripts/gen-audio-fixtures.ps1 first");
        let disguised = tmp.write("tone_disguised.mp3", &ape);
        let err = decode_file(&disguised).unwrap_err();
        let text = format!("{err:#}");
        assert!(text.contains("tone_disguised.mp3"), "{text}");
        assert!(text.contains("does not match the .mp3 extension"), "{text}");
        assert!(
            !text.contains("FFmpeg sidecar"),
            "failed mp3 must not fall back to sidecar: {text}"
        );
        let dir = tmp.path().to_string_lossy().into_owned();
        assert!(!text.contains(&dir), "path leaked: {text}");
    }

    #[test]
    fn unknown_extension_never_routes_to_sidecar() {
        let tmp = TempDir::new("unknown_ext");
        let ape = std::fs::read(fixtures_dir().join("tone_44100_stereo.ape"))
            .expect("read APE fixture; run scripts/gen-audio-fixtures.ps1 first");
        let disguised = tmp.write("tone_disguised.bin", &ape);
        let err = decode_file(&disguised).unwrap_err();
        let text = format!("{err:#}");
        assert!(text.contains("tone_disguised.bin"), "{text}");
        assert!(text.contains("unsupported audio file extension"), "{text}");
        assert!(
            !text.contains("FFmpeg sidecar"),
            "unknown extension must not route to sidecar: {text}"
        );
        let dir = tmp.path().to_string_lossy().into_owned();
        assert!(!text.contains(&dir), "path leaked: {text}");
    }

    #[test]
    fn symphonia_containers_must_match_their_extensions() {
        let tmp = TempDir::new("symphonia_mismatch");
        let flac = std::fs::read(fixtures_dir().join("tone_44100_stereo.flac"))
            .expect("read FLAC fixture");
        let wav =
            std::fs::read(fixtures_dir().join("tone_44100_stereo.wav")).expect("read WAV fixture");
        let dir = tmp.path().to_string_lossy().into_owned();
        for (name, bytes, extension) in [
            ("flac_as.wav", flac.clone(), ".wav"),
            ("wav_as.flac", wav.clone(), ".flac"),
            ("flac_as.mp3", flac.clone(), ".mp3"),
            ("wav_as.mp3", wav.clone(), ".mp3"),
        ] {
            let path = tmp.write(name, &bytes);
            let err = match decode_file(&path) {
                Ok(_) => panic!("{name} unexpectedly decoded"),
                Err(err) => err,
            };
            let text = format!("{err:#}");
            assert!(text.contains(name), "{name}: {text}");
            assert!(text.contains("does not match"), "{name}: {text}");
            assert!(text.contains(extension), "{name}: {text}");
            assert!(!text.contains("FFmpeg sidecar"), "{name}: {text}");
            assert!(!text.contains(&dir), "{name}: dir leaked: {text}");
        }
    }
}
