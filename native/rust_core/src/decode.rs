//! Symphonia-based decoding of MP3 / FLAC / WAV into interleaved f32 PCM.
//!
//! The whole track is decoded into memory (S0 fixtures are short). The probe
//! keeps the decoded source sample rate and channel count and never resamples.

use std::fs::File;
use std::io::ErrorKind;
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

/// Decode one MP3 / FLAC / WAV file to interleaved f32 PCM.
///
/// Error messages only contain the file name, never the full path, so callers
/// can log them safely.
pub fn decode_file(path: &Path) -> Result<DecodedTrack> {
    let name = path
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("<unnamed>")
        .to_string();
    let started = Instant::now();

    let file = File::open(path).with_context(|| format!("open {name}"))?;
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

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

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
}
