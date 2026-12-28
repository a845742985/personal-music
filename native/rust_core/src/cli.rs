//! Command-line parsing for pm-audio (no external CLI crate; behaviour is unit tested).

use std::path::PathBuf;

use crate::playback::{DEFAULT_GAIN, OutputFormat, validate_gain};

pub const HELP: &str = "\
pm-audio — 最小音频探针（Symphonia + FFmpeg sidecar 解码 + cpal WASAPI 共享输出）

用法:
  pm-audio devices
      枚举 WASAPI 输出设备（序号、名称、是否默认、默认格式、支持的格式/采样率）。

  pm-audio outputs
      实时枚举活动 WASAPI 渲染端点（COM），输出一行 JSON 快照（含 default_id、revision、
      listener_active、error；id 为 cpal 兼容的 wasapi:<原始端点 id>）。

  pm-audio output-watch [--seconds <秒>]
      在 N 秒内轮询输出快照（默认 10 秒）；revision/端点/默认变化时输出最新 JSON 快照，
      用于本机验证默认设备切换与端点热插拔（--seconds 支持 --seconds=N）。

  pm-audio probe <文件...>
      解码 MP3/FLAC/WAV（Symphonia）与 APE/Opus/Ogg（FFmpeg sidecar）到 f32 PCM，
      输出源采样率、声道、帧数、时长（不解码到设备）。

  pm-audio play <文件...> [选项]
      按源采样率/声道/输出格式逐曲打开 cpal WASAPI 共享输出流；采样率/声道/格式变化时重建流。
      选项:
        --gain <线性增益>       默认 0.2，允许 0.0..=16.0（>1 时靠削波保护限制在满刻度内）
        --seconds <秒>          从开始播放起最多运行 N 秒（N > 0），到时正常停止并输出 summary
        --loop                  曲目列表循环；需配合 --seconds 或交互 quit（与 --scripted 同用时必须给 --seconds）
        --scripted              自动演示 pause -> seek -> resume（只在第 1 首触发），随后继续播放
        --device <名称|序号|id> 选择输出设备；默认使用 WASAPI 默认输出设备（序号为 devices 输出的 1 起始序号）
        --format <f32|i16|u16>  强制输出流样本格式；默认按 f32 -> i16 -> u16 选设备支持的第一个
        -h, --help              显示本帮助

  pm-audio help
      显示本帮助。

play 交互命令（每行一条；--scripted 时不读 stdin）:
  pause | resume | seek <秒> | next | quit | status

说明:
  * 不做应用级重采样；流采样率始终等于曲目源采样率，设备不支持时如实报错。
  * APE/Opus/Ogg 由独立 FFmpeg sidecar 解码：PM_FFMPEG_SIDECAR 可指向目录或 ffmpeg.exe，
    也查找可执行文件同目录及 ffmpeg 子目录；缺失或容器/编码不符时给出明确错误。
  * 通道数优先取源声道；设备只声明默认声道时按默认声道开流并在渲染器内做基础映射。
  * 日志为 JSON Lines（stdout）；只包含文件名，不包含完整路径。
";

/// Parsed command line.
#[derive(Debug, Clone, PartialEq)]
pub enum Cli {
    Help,
    Devices,
    Outputs,
    OutputWatch(OutputWatchOptions),
    Probe { files: Vec<PathBuf> },
    Play(PlayOptions),
}

/// Options for `output-watch`.
#[derive(Debug, Clone, PartialEq)]
pub struct OutputWatchOptions {
    pub seconds: f64,
}

/// Default duration of `output-watch` when `--seconds` is omitted.
pub const OUTPUT_WATCH_DEFAULT_SECONDS: f64 = 10.0;

/// Options for the `play` subcommand.
#[derive(Debug, Clone, PartialEq)]
pub struct PlayOptions {
    pub files: Vec<PathBuf>,
    pub looping: bool,
    pub gain: f32,
    pub seconds: Option<f64>,
    pub scripted: bool,
    pub device: Option<String>,
    pub format: Option<OutputFormat>,
}

/// Parse arguments after the program name.
pub fn parse_args(args: &[String]) -> Result<Cli, String> {
    let Some(first) = args.first() else {
        return Ok(Cli::Help);
    };
    match first.as_str() {
        "help" | "-h" | "--help" => Ok(Cli::Help),
        "devices" => {
            if args.len() > 1 {
                return Err(format!(
                    "\"devices\" takes no arguments (got {:?})",
                    &args[1..]
                ));
            }
            Ok(Cli::Devices)
        }
        "outputs" => {
            if args.len() > 1 {
                return Err(format!(
                    "\"outputs\" takes no arguments (got {:?})",
                    &args[1..]
                ));
            }
            Ok(Cli::Outputs)
        }
        "output-watch" => parse_output_watch(&args[1..]),
        "probe" => {
            let files: Vec<PathBuf> = args[1..]
                .iter()
                .filter(|arg| arg.as_str() != "--")
                .map(PathBuf::from)
                .collect();
            if files.is_empty() {
                return Err("usage: pm-audio probe <file>...".to_string());
            }
            Ok(Cli::Probe { files })
        }
        "play" => parse_play(&args[1..]),
        other => Err(format!(
            "unknown subcommand \"{other}\" (expected devices | outputs | output-watch | probe | play | help)"
        )),
    }
}

fn option_value<'a>(
    flag: &str,
    inline: Option<&'a str>,
    args: &'a [String],
    index: &mut usize,
) -> Result<&'a str, String> {
    if let Some(value) = inline {
        return Ok(value);
    }
    *index += 1;
    args.get(*index)
        .map(String::as_str)
        .ok_or_else(|| format!("{flag} requires a value"))
}

fn parse_output_watch(args: &[String]) -> Result<Cli, String> {
    let mut seconds = OUTPUT_WATCH_DEFAULT_SECONDS;
    let mut index = 0usize;
    while index < args.len() {
        let arg = args[index].as_str();
        let (flag, inline): (&str, Option<&str>) = match arg.split_once('=') {
            Some((flag, value)) if flag.starts_with("--") => (flag, Some(value)),
            _ => (arg, None),
        };
        match flag {
            "-h" | "--help" if inline.is_none() => return Ok(Cli::Help),
            "--seconds" => {
                let raw = option_value(flag, inline, args, &mut index)?;
                let value: f64 = raw
                    .parse()
                    .map_err(|_| format!("--seconds: not a number (got \"{raw}\")"))?;
                if !value.is_finite() || value <= 0.0 {
                    return Err(format!(
                        "--seconds must be a finite number > 0 (got \"{raw}\")"
                    ));
                }
                seconds = value;
            }
            other if other.starts_with("--") => {
                return Err(format!(
                    "unknown option \"{arg}\"; run \"pm-audio help\" for usage"
                ));
            }
            _ => {
                return Err(format!("unexpected argument \"{arg}\" for output-watch"));
            }
        }
        index += 1;
    }
    Ok(Cli::OutputWatch(OutputWatchOptions { seconds }))
}

fn parse_play(args: &[String]) -> Result<Cli, String> {
    let mut files: Vec<PathBuf> = Vec::new();
    let mut looping = false;
    let mut scripted = false;
    let mut gain: f32 = DEFAULT_GAIN;
    let mut seconds: Option<f64> = None;
    let mut device: Option<String> = None;
    let mut format: Option<OutputFormat> = None;

    let mut index = 0usize;
    while index < args.len() {
        let arg = args[index].as_str();
        let (flag, inline): (&str, Option<&str>) = match arg.split_once('=') {
            Some((flag, value)) if flag.starts_with("--") => (flag, Some(value)),
            _ => (arg, None),
        };
        if inline.is_none() {
            match flag {
                "--loop" => {
                    looping = true;
                    index += 1;
                    continue;
                }
                "--scripted" => {
                    scripted = true;
                    index += 1;
                    continue;
                }
                "-h" | "--help" => return Ok(Cli::Help),
                _ => {}
            }
        }
        match flag {
            "--gain" => {
                let raw = option_value(flag, inline, args, &mut index)?;
                let value: f32 = raw
                    .parse()
                    .map_err(|_| format!("--gain: not a number (got \"{raw}\")"))?;
                gain = validate_gain(value).map_err(|err| format!("--gain: {err}"))?;
            }
            "--seconds" => {
                let raw = option_value(flag, inline, args, &mut index)?;
                let value: f64 = raw
                    .parse()
                    .map_err(|_| format!("--seconds: not a number (got \"{raw}\")"))?;
                if !value.is_finite() || value <= 0.0 {
                    return Err(format!(
                        "--seconds must be a finite number > 0 (got \"{raw}\")"
                    ));
                }
                seconds = Some(value);
            }
            "--device" => {
                let raw = option_value(flag, inline, args, &mut index)?;
                if raw.trim().is_empty() {
                    return Err("--device requires a non-empty name, index or id".to_string());
                }
                device = Some(raw.trim().to_string());
            }
            "--format" => {
                let raw = option_value(flag, inline, args, &mut index)?;
                format = Some(OutputFormat::parse(raw).ok_or_else(|| {
                    format!("--format must be one of f32 | i16 | u16 (got \"{raw}\")")
                })?);
            }
            other if other.starts_with("--") => {
                return Err(format!(
                    "unknown option \"{arg}\"; run \"pm-audio help\" for usage"
                ));
            }
            _ => files.push(PathBuf::from(arg)),
        }
        index += 1;
    }

    if files.is_empty() {
        return Err(
            "play requires at least one file: pm-audio play <file>... [options]".to_string(),
        );
    }
    if scripted && looping && seconds.is_none() {
        return Err(
            "--scripted with --loop requires --seconds N (otherwise the demo would never end)"
                .to_string(),
        );
    }

    Ok(Cli::Play(PlayOptions {
        files,
        looping,
        gain,
        seconds,
        scripted,
        device,
        format,
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn args(list: &[&str]) -> Vec<String> {
        list.iter().map(|s| s.to_string()).collect()
    }

    #[test]
    fn empty_args_shows_help() {
        assert_eq!(parse_args(&[]), Ok(Cli::Help));
        assert_eq!(parse_args(&args(&["help"])), Ok(Cli::Help));
        assert_eq!(parse_args(&args(&["--help"])), Ok(Cli::Help));
    }

    #[test]
    fn devices_command() {
        assert_eq!(parse_args(&args(&["devices"])), Ok(Cli::Devices));
        assert!(parse_args(&args(&["devices", "extra"])).is_err());
    }

    #[test]
    fn outputs_command() {
        assert_eq!(parse_args(&args(&["outputs"])), Ok(Cli::Outputs));
        assert!(parse_args(&args(&["outputs", "extra"])).is_err());
    }

    #[test]
    fn output_watch_command() {
        assert_eq!(
            parse_args(&args(&["output-watch"])),
            Ok(Cli::OutputWatch(OutputWatchOptions {
                seconds: OUTPUT_WATCH_DEFAULT_SECONDS
            }))
        );
        assert_eq!(
            parse_args(&args(&["output-watch", "--seconds", "2.5"])),
            Ok(Cli::OutputWatch(OutputWatchOptions { seconds: 2.5 }))
        );
        assert_eq!(
            parse_args(&args(&["output-watch", "--seconds=0.25"])),
            Ok(Cli::OutputWatch(OutputWatchOptions { seconds: 0.25 }))
        );
        assert_eq!(
            parse_args(&args(&["output-watch", "--help"])),
            Ok(Cli::Help)
        );
        for bad in [
            vec!["output-watch", "--seconds"],
            vec!["output-watch", "--seconds", "0"],
            vec!["output-watch", "--seconds", "-1"],
            vec!["output-watch", "--seconds", "NaN"],
            vec!["output-watch", "--seconds", "inf"],
            vec!["output-watch", "--seconds", "abc"],
            vec!["output-watch", "--bogus"],
            vec!["output-watch", "extra"],
        ] {
            assert!(
                parse_args(&args(&bad)).is_err(),
                "expected error for {bad:?}"
            );
        }
    }

    #[test]
    fn probe_command() {
        assert_eq!(
            parse_args(&args(&["probe", "a.wav", "b.flac"])),
            Ok(Cli::Probe {
                files: vec![PathBuf::from("a.wav"), PathBuf::from("b.flac")]
            })
        );
        assert!(parse_args(&args(&["probe"])).is_err());
    }

    #[test]
    fn play_defaults() {
        let parsed = parse_args(&args(&["play", "tone.wav"])).unwrap();
        let Cli::Play(options) = parsed else {
            panic!("expected play")
        };
        assert_eq!(options.files, vec![PathBuf::from("tone.wav")]);
        assert!(!options.looping);
        assert!(!options.scripted);
        assert_eq!(options.gain, 0.2);
        assert_eq!(options.seconds, None);
        assert_eq!(options.device, None);
        assert_eq!(options.format, None);
    }

    #[test]
    fn play_full_options() {
        let parsed = parse_args(&args(&[
            "play",
            "a.wav",
            "--loop",
            "--gain",
            "0.5",
            "--seconds=2.5",
            "--scripted",
            "--device",
            "Speakers",
            "--format",
            "i16",
            "b.mp3",
        ]))
        .unwrap();
        let Cli::Play(options) = parsed else {
            panic!("expected play")
        };
        assert_eq!(
            options.files,
            vec![PathBuf::from("a.wav"), PathBuf::from("b.mp3")]
        );
        assert!(options.looping);
        assert!(options.scripted);
        assert_eq!(options.gain, 0.5);
        assert_eq!(options.seconds, Some(2.5));
        assert_eq!(options.device.as_deref(), Some("Speakers"));
        assert_eq!(options.format, Some(OutputFormat::I16));
    }

    #[test]
    fn play_accepts_inline_values_and_flags_after_files() {
        let parsed = parse_args(&args(&[
            "play",
            "a.wav",
            "--gain=1.5",
            "--device=2",
            "--format=f32",
        ]))
        .unwrap();
        let Cli::Play(options) = parsed else {
            panic!("expected play")
        };
        assert_eq!(options.gain, 1.5);
        assert_eq!(options.device.as_deref(), Some("2"));
        assert_eq!(options.format, Some(OutputFormat::F32));
    }

    #[test]
    fn play_rejects_invalid_values() {
        for bad in [
            vec!["play"],
            vec!["play", "a.wav", "--gain"],
            vec!["play", "a.wav", "--gain", "-0.1"],
            vec!["play", "a.wav", "--gain", "17"],
            vec!["play", "a.wav", "--gain", "NaN"],
            vec!["play", "a.wav", "--gain", "abc"],
            vec!["play", "a.wav", "--seconds", "0"],
            vec!["play", "a.wav", "--seconds", "-2"],
            vec!["play", "a.wav", "--seconds", "NaN"],
            vec!["play", "a.wav", "--seconds"],
            vec!["play", "a.wav", "--device", "  "],
            vec!["play", "a.wav", "--format", "s24"],
            vec!["play", "a.wav", "--bogus"],
            vec!["play", "a.wav", "--scripted", "--loop"],
        ] {
            assert!(
                parse_args(&args(&bad)).is_err(),
                "expected error for {bad:?}"
            );
        }
        // --scripted + --loop is fine when bounded by --seconds.
        let parsed = parse_args(&args(&[
            "play",
            "a.wav",
            "--scripted",
            "--loop",
            "--seconds",
            "3",
        ]))
        .unwrap();
        let Cli::Play(options) = parsed else {
            panic!("expected play")
        };
        assert!(options.looping && options.scripted && options.seconds == Some(3.0));
    }

    #[test]
    fn unknown_subcommand_is_an_error() {
        let err = parse_args(&args(&["serve", "a.wav"])).unwrap_err();
        assert!(err.contains("unknown subcommand"), "{err}");
    }
}
