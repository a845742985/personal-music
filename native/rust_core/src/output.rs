//! cpal / WASAPI output: device enumeration and selection, stream construction.
//!
//! All streams are cpal default (shared-mode) WASAPI streams. cpal 0.18's WASAPI
//! output streams are initialised with AUTOCONVERTPCM + SRC_DEFAULT_QUALITY, so
//! Windows' audio engine converts the stream format to the endpoint mix format;
//! the probe itself never resamples.

use std::sync::{Arc, Mutex};

use anyhow::{Result, anyhow, bail};
use cpal::traits::{DeviceTrait, HostTrait};
use cpal::{BufferSize, Device, SampleFormat, Stream, StreamConfig};
use serde_json::{Value, json};

use crate::playback::{FormatRange, OutputFormat, OutputSample, RenderState, StreamPlan};

/// Plain-data description of one output device, used by `devices` and logs.
#[derive(Debug, Clone)]
pub struct DeviceSummary {
    /// 1-based position among output devices (0 only for an unlisted default).
    pub index: usize,
    pub name: String,
    pub id: String,
    pub is_default: bool,
    pub default_sample_rate: Option<u32>,
    pub default_channels: Option<u16>,
    pub default_format: Option<String>,
    /// Device period range in frames, when cpal reports one.
    pub default_buffer_frames: Option<(u32, u32)>,
    /// Output formats advertised at the device's default sample rate (u8/i16/i24/i32/i64/f32/f64).
    pub supported_formats: Vec<String>,
    /// Sample rates for which cpal advertises at least one output format (within cpal's probed set).
    pub supported_sample_rates: Vec<u32>,
    pub supported_channels: Vec<u16>,
    /// Full advertised (format, channels, rate range) list used by `plan_stream`.
    pub ranges: Vec<FormatRange>,
}

impl DeviceSummary {
    pub fn to_json(&self) -> Value {
        json!({
            "index": self.index,
            "name": self.name,
            "id": self.id,
            "is_default": self.is_default,
            "default_sample_rate": self.default_sample_rate,
            "default_channels": self.default_channels,
            "default_format": self.default_format,
            "default_buffer_frames_min": self.default_buffer_frames.map(|(min, _)| min),
            "default_buffer_frames_max": self.default_buffer_frames.map(|(_, max)| max),
            "supported_formats": self.supported_formats,
            "supported_sample_rates": self.supported_sample_rates,
            "supported_channels": self.supported_channels,
        })
    }
}

/// Selected output device plus its summary.
#[derive(Debug)]
pub struct SelectedOutputDevice {
    pub device: Device,
    pub summary: DeviceSummary,
}

/// Format name for cpal sample formats.
pub fn cpal_format_name(format: SampleFormat) -> String {
    match format {
        SampleFormat::I8 => "i8",
        SampleFormat::I16 => "i16",
        SampleFormat::I24 => "i24",
        SampleFormat::I32 => "i32",
        SampleFormat::I64 => "i64",
        SampleFormat::U8 => "u8",
        SampleFormat::U16 => "u16",
        SampleFormat::U24 => "u24",
        SampleFormat::U32 => "u32",
        SampleFormat::U64 => "u64",
        SampleFormat::F32 => "f32",
        SampleFormat::F64 => "f64",
        other => return format!("{other:?}"),
    }
    .to_string()
}

fn probe_output_format(format: SampleFormat) -> Option<OutputFormat> {
    match format {
        SampleFormat::F32 => Some(OutputFormat::F32),
        SampleFormat::I16 => Some(OutputFormat::I16),
        SampleFormat::U16 => Some(OutputFormat::U16),
        _ => None,
    }
}

fn device_name(device: &Device) -> String {
    device
        .description()
        .map(|description| description.name().to_string())
        .unwrap_or_else(|_| "<description unavailable>".to_string())
}

fn summarize_device(device: &Device, index: usize, is_default: bool) -> DeviceSummary {
    let id = device.id().map(|id| id.to_string()).unwrap_or_default();
    let mut supported_formats: Vec<String> = Vec::new();
    let mut supported_sample_rates: Vec<u32> = Vec::new();
    let mut supported_channels: Vec<u16> = Vec::new();
    let ranges = match device.supported_output_configs() {
        Ok(configs) => {
            let mut ranges = Vec::new();
            for range in configs {
                let name = cpal_format_name(range.sample_format());
                if !supported_formats.contains(&name) {
                    supported_formats.push(name);
                }
                if !supported_channels.contains(&range.channels()) {
                    supported_channels.push(range.channels());
                }
                // cpal's WASAPI backend reports one rate-pair per probed sample rate;
                // keep both endpoints in the advertised-rate list.
                for rate in [range.min_sample_rate(), range.max_sample_rate()] {
                    if !supported_sample_rates.contains(&rate) {
                        supported_sample_rates.push(rate);
                    }
                }
                if let Some(format) = probe_output_format(range.sample_format()) {
                    ranges.push(FormatRange {
                        format,
                        channels: range.channels(),
                        min_rate: range.min_sample_rate(),
                        max_rate: range.max_sample_rate(),
                    });
                }
            }
            supported_sample_rates.sort_unstable();
            supported_channels.sort_unstable();
            ranges
        }
        Err(_) => Vec::new(),
    };
    let (default_sample_rate, default_channels, default_format, default_buffer_frames) =
        match device.default_output_config() {
            Ok(config) => (
                Some(config.sample_rate()),
                Some(config.channels()),
                Some(cpal_format_name(config.sample_format())),
                match config.buffer_size() {
                    cpal::SupportedBufferSize::Range { min, max } => Some((*min, *max)),
                    _ => None,
                },
            ),
            Err(_) => (None, None, None, None),
        };
    DeviceSummary {
        index,
        name: device_name(device),
        id,
        is_default,
        default_sample_rate,
        default_channels,
        default_format,
        default_buffer_frames,
        supported_formats,
        supported_sample_rates,
        supported_channels,
        ranges,
    }
}

struct EnumeratedDevice {
    device: Device,
    summary: DeviceSummary,
}

fn enumerate_output_devices(host: &cpal::Host) -> Result<Vec<EnumeratedDevice>> {
    let default_id = host
        .default_output_device()
        .and_then(|device| device.id().ok());
    let mut result = Vec::new();
    let devices = host
        .devices()
        .map_err(|err| anyhow!("cpal WASAPI device enumeration failed: {err}"))?;
    for device in devices {
        if !device.supports_output() {
            continue;
        }
        let id = device.id().ok();
        let is_default = match (&default_id, &id) {
            (Some(default), Some(id)) => *default == *id,
            _ => false,
        };
        let index = result.len() + 1;
        let summary = summarize_device(&device, index, is_default);
        result.push(EnumeratedDevice { device, summary });
    }
    Ok(result)
}

/// List WASAPI output devices (cpal default host). Capture-only endpoints are excluded.
pub fn list_output_devices() -> Result<Vec<DeviceSummary>> {
    let host = cpal::default_host();
    let devices = enumerate_output_devices(&host)?;
    Ok(devices.into_iter().map(|entry| entry.summary).collect())
}

/// Select the default output device, or the device named/indexed by `selector`.
///
/// * `None` — the WASAPI default output device (never silently another device).
/// * `Some("2")` — 1-based index as printed by `devices`.
/// * `Some("wasapi:...")` — a cpal device id.
/// * `Some("Speakers")` — case-insensitive exact name, then unique/preferred substring.
pub fn select_output_device(selector: Option<&str>) -> Result<SelectedOutputDevice> {
    let host = cpal::default_host();
    let devices = enumerate_output_devices(&host)?;

    let listing = || -> String {
        if devices.is_empty() {
            "<none>".to_string()
        } else {
            devices
                .iter()
                .map(|entry| {
                    format!(
                        "{}. {} [{}]",
                        entry.summary.index, entry.summary.name, entry.summary.id
                    )
                })
                .collect::<Vec<_>>()
                .join("; ")
        }
    };

    match selector.map(str::trim).filter(|text| !text.is_empty()) {
        None => {
            if let Some(entry) = devices.iter().find(|entry| entry.summary.is_default) {
                return Ok(SelectedOutputDevice {
                    device: entry.device.clone(),
                    summary: entry.summary.clone(),
                });
            }
            // Fall back to cpal's default device handle even if it was not in the
            // enumeration (e.g. it appeared between the two calls).
            match host.default_output_device() {
                Some(device) if device.supports_output() => {
                    let summary = summarize_device(&device, 0, true);
                    Ok(SelectedOutputDevice { device, summary })
                }
                _ => bail!(
                    "no default output device available (WASAPI default_output_device() returned none); \
                     output devices enumerated: {}",
                    listing()
                ),
            }
        }
        Some(selected) => {
            if let Ok(number) = selected.parse::<usize>() {
                if number == 0 || number > devices.len() {
                    bail!(
                        "output device index {number} is out of range (valid: 1..={}); available output devices: {}",
                        devices.len(),
                        listing()
                    );
                }
                let entry = &devices[number - 1];
                return Ok(SelectedOutputDevice {
                    device: entry.device.clone(),
                    summary: entry.summary.clone(),
                });
            }

            if let Ok(device_id) = selected.parse::<cpal::DeviceId>() {
                if let Some(entry) = devices
                    .iter()
                    .find(|entry| entry.summary.id == device_id.to_string())
                {
                    return Ok(SelectedOutputDevice {
                        device: entry.device.clone(),
                        summary: entry.summary.clone(),
                    });
                }
                if let Some(device) = host.device_by_id(&device_id) {
                    if !device.supports_output() {
                        bail!(
                            "device \"{selected}\" is not an output device; available output devices: {}",
                            listing()
                        );
                    }
                    let index = devices.len() + 1;
                    let summary = summarize_device(&device, index, false);
                    return Ok(SelectedOutputDevice { device, summary });
                }
                bail!(
                    "no output device matches id \"{selected}\"; available output devices: {}",
                    listing()
                );
            }

            let needle = selected.to_lowercase();
            let exact = devices
                .iter()
                .position(|entry| entry.summary.name.to_lowercase() == needle);
            let partial = || {
                devices
                    .iter()
                    .position(|entry| entry.summary.name.to_lowercase().contains(&needle))
            };
            match exact.or_else(partial) {
                Some(position) => {
                    let entry = &devices[position];
                    Ok(SelectedOutputDevice {
                        device: entry.device.clone(),
                        summary: entry.summary.clone(),
                    })
                }
                None => bail!(
                    "no output device matches \"{selected}\"; available output devices: {}",
                    listing()
                ),
            }
        }
    }
}

/// Build a cpal output stream for `plan` whose callback renders from `state`.
///
/// The callback only locks `state` and calls [`RenderState::render_typed`]; no
/// allocation, I/O or logging happens on the audio thread. Stream errors from
/// cpal are collected in `stream_errors` for the control loop to log.
pub fn open_output_stream(
    device: &Device,
    state: Arc<Mutex<RenderState>>,
    plan: &StreamPlan,
    stream_errors: Arc<Mutex<Vec<String>>>,
) -> std::result::Result<Stream, String> {
    let config = StreamConfig {
        channels: plan.channels,
        sample_rate: plan.sample_rate,
        buffer_size: BufferSize::Default,
    };
    let result = match plan.format {
        OutputFormat::F32 => build_typed::<f32>(device, config, state, stream_errors),
        OutputFormat::I16 => build_typed::<i16>(device, config, state, stream_errors),
        OutputFormat::U16 => build_typed::<u16>(device, config, state, stream_errors),
    };
    result.map_err(|err| {
        format!(
            "cpal build_output_stream failed for {} Hz, {} ch, format {}: {err}",
            plan.sample_rate,
            plan.channels,
            plan.format.as_str()
        )
    })
}

fn build_typed<T>(
    device: &Device,
    config: StreamConfig,
    state: Arc<Mutex<RenderState>>,
    stream_errors: Arc<Mutex<Vec<String>>>,
) -> std::result::Result<Stream, cpal::Error>
where
    T: cpal::SizedSample + OutputSample + Send + 'static,
{
    let error_callback = move |err: cpal::Error| {
        let text = format!("{:?}: {err}", err.kind());
        if let Ok(mut guard) = stream_errors.lock() {
            guard.push(text);
        }
    };
    device.build_output_stream::<T, _, _>(
        config,
        move |data, _info| {
            let mut guard = state
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            guard.render_typed(data, 0);
        },
        error_callback,
        None,
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn non_default_sample(a: SampleFormat, b: SampleFormat) -> bool {
        a != b
    }

    #[test]
    fn cpal_format_names_are_stable() {
        let all = [
            SampleFormat::I8,
            SampleFormat::I16,
            SampleFormat::I24,
            SampleFormat::I32,
            SampleFormat::I64,
            SampleFormat::U8,
            SampleFormat::U16,
            SampleFormat::U24,
            SampleFormat::U32,
            SampleFormat::U64,
            SampleFormat::F32,
            SampleFormat::F64,
        ];
        for pair in all.windows(2) {
            assert!(non_default_sample(pair[0], pair[1]));
        }
        assert_eq!(cpal_format_name(SampleFormat::F32), "f32");
        assert_eq!(cpal_format_name(SampleFormat::I16), "i16");
        assert_eq!(cpal_format_name(SampleFormat::U16), "u16");
        assert_eq!(
            probe_output_format(SampleFormat::F32),
            Some(OutputFormat::F32)
        );
        assert_eq!(
            probe_output_format(SampleFormat::I16),
            Some(OutputFormat::I16)
        );
        assert_eq!(
            probe_output_format(SampleFormat::U16),
            Some(OutputFormat::U16)
        );
        assert_eq!(probe_output_format(SampleFormat::I24), None);
    }
}
