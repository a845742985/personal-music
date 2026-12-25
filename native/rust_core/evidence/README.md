# pm-audio 实测证据（S0-04 探针）

- 日期：2026-12-25（Asia/Hong_Kong）
- 机器：Windows 11 专业版 10.0.26300，AMD Ryzen 5 7500F（6 核）
- 二进制：`cargo build`（dev profile）产物 `D:\toolchains\cache\cargo-target\debug\pm-audio.exe`。原 15 份功能日志由 2026-12-25 10:13 的预格式化构建生成（SHA-256 `7AAF71178E466FD3DECB5A5E9067B6A31135C3801A35C08D2B0FD1D3B7E19D4F`）；30 分钟长稳也使用该二进制。之后仅执行 `cargo fmt` 并重建，当前二进制 SHA-256 `82A58D499C59533FA5805E1485728E7877F79EADB5666C8A78C4E90CB99291A6`，新增 `play-scripted-postfmt.log` 复核格式化后行为一致。
- 工具链：rustc 1.101.0 (4fe83d837 2026-12-22) / cargo 1.101.0 (6b5fa479c 2026-12-16)，目标 x86_64-pc-windows-gnu，链接器 rust-lld；构建期另需 MSYS2 binutils 的 dlltool/as（详见 ../README.md）。**这是 GNU 探针工具链，不是计划锁定的 Windows MSVC 工具链；这些日志不构成工具链验收或 S0 通过。**
- 默认输出设备：`扬声器 (USBAudio2.0)`（`devices` 序号 4，is_default=true，默认混音 2ch / f32 / 48000 Hz，WASAPI 共享模式）。
- 运行时日志为 UTF-8 JSON Lines（stdout），只含文件名、不含完整路径；`cargo-test.log`/`cargo-build.log` 是构建工具输出，会含本机仓库/工具链路径，不含凭据。空 stderr（.err）文件已删除，全部运行 stderr 为空。

> 说明：`quit` 那轮交互测试里，队列在 `quit` 生效前已自然播完（summary.stop_reason = queue_end）；另有 `play-quit.log` 单独验证播放中 quit（stop_reason = quit）。

## 日志一览

| 日志 | 命令（在仓库根执行，`$exe` = 上述二进制） | 退出码 | 关键结果 |
| --- | --- | --- | --- |
| `cargo-test.log` | `cargo test`（在 native/rust_core） | 0 | 40 passed, 0 failed, 0 ignored；main/doc-tests 各 0 项；0 条 warning |
| `cargo-build.log` | `cargo build` | 0 | dev profile 构建成功（依赖版本见 Cargo.lock） |
| `devices.log` | `$exe devices` | 0 | 枚举到 6 个 WASAPI 输出设备；默认序号 4 `扬声器 (USBAudio2.0)`；6 个设备均声明 2ch、f32 默认、采样率 8000..384000 中的常见值（含 44100/48000/96000）、格式 u8/i16/i24/i32/i64/f32/f64（**无 u16**） |
| `probe.log` | `$exe probe fixtures\audio\tone_*.{wav,flac,mp3}`（9 个文件，按文件名排序） | 0 | 9/9 ok；见下表 |
| `play-scripted.log` | `$exe play <44100.wav> <48000.flac> <96000.flac> <44100.mp3> --scripted --seconds 12` | 0 | 实际播放 4 首；4 次开流、3 次重建（44.1→48→96→44.1 kHz），gap 5.969 / 6.955 / 5.704 ms，合计 18.629 ms；脚本 pause→seek→resume 全部完成；queue_end；墙钟 6033 ms |
| `play-interactive.log` + `play-interactive.stdin.txt` | `$exe play <44100.wav> <48000.flac> <48000.mp3> <96000.flac> --seconds 15`，经 stdin 在约 0.7/1.2/1.4/1.7/2.0/2.6/2.8/3.3/3.4/3.8/5.4/5.7 s 依次发送 pause, status, seek 1.0, status, resume, status, next, status, next, status, status, quit | 0 | pause 后位置 24850 帧在 status 间保持不变；seek 1.0 → 44100 帧；resume 正常；44.1→48 重建 6.866 ms；next 到同格式 48 kHz MP3 复用流（0.013 ms）；next 到 96 kHz 重建 5.602 ms；第 4 首自然播完；rebuild_count=2、reuse=1、frames=235636、stream_errors=0；墙钟 5752 ms |
| `play-quit.log` | `$exe play <44100.wav> <48000.flac> --seconds 10`，约 0.7 s 时 stdin 发送 `quit` | 0 | stop_reason=quit；已播 27496 帧（623.5 ms）；流正常停止；rebuild_count=0 |
| `play-stdin-eof.log` + `play-stdin-eof.stdin.txt` | `$exe play <48000.flac> <48000.mp3> < play-stdin-eof.stdin.txt`（无 --seconds；输入 status/pause/status/resume/status 后立即 EOF） | 0 | 5 条命令全部处理，stdin_closed 后继续播放；48 kHz FLAC 播完后复用流播 48 kHz MP3；queue_end；frames=144000；reuse=1、rebuild=0 |
| `play-clip-f32-gain2.log` | `$exe play <44100.wav> --gain 2.0 --seconds 4` | 0 | 输出流 f32；peak_abs=1.6；clipped_samples=74732（按输出样本计数）；硬削波到 ±1.0、无回绕；frames=66150；queue_end |
| `play-i16-reuse.log` | `$exe play <48000.wav> <48000.flac> --format i16 --seconds 5` | 0 | 输出流 i16 @ 48000；第 2 首同 (48000, 2ch, i16) 复用流，gap 0.013 ms；rebuild=0、reuse=1；frames=144000；queue_end |
| `play-loop-seconds.log` | `$exe play <44100.wav> <48000.flac> --loop --seconds 3.6` | 0 | 列表循环：44.1→48 重建（11.627 ms），48→44.1 重建（8.063 ms），回到第 1 首后继续播放到 seconds_limit；开流 3 次、重建 2 次、tracks_started=3、frames=164764（66150+72000+26614） |
| `play-u16-96k.log` | `$exe play <96000.flac> --format u16 --seconds 4` | 1 | **如实失败**：`u16: not advertised by device`，未开流、未回退其它格式；stop_reason=no_track_started |
| `play-device-name.log` | `$exe play <44100.wav> --device USBAudio2.0 --seconds 4` | 0 | 按名称子串选中序号 4 的默认设备（requested_device=USBAudio2.0），正常播完 66150 帧 |
| `play-device-invalid.log` | `$exe play <44100.wav> --device 99` | 1 | fatal：`output device index 99 is out of range (valid: 1..=6)`，并列出 6 个设备；未开流 |
| `play-decode-failure.log` | `$exe play fixtures\audio\does_not_exist.wav fixtures\audio\tone_44100_stereo.wav --seconds 4` | 1 | 不存在的文件解码失败并跳过（decode_failures=1），可播放文件正常播完 66150 帧；因为有请求文件失败，退出码为 1（不掩盖失败） |
| `play-scripted-postfmt.log` | `cargo fmt` 后重建，`$exe play <44.1 WAV> <48 FLAC> <96 FLAC> <44.1 MP3> --scripted --seconds 12` | 0 | 当前二进制复核：开流 4 次、重建 3 次（total gap 18.493 ms），`frames_rendered_session=326404`、`stream_errors=0`、`script_completed=true`、`queue_end`；SHA-256 `9A3A5F182945F9790A55E80E88E50EC7733F165F404280AA0A23F8245830D476` |

### probe.log 明细

| 文件 | 格式 | 源采样率 Hz | 声道 | 解码帧数 | 时长 ms | peak | skipped_packets |
| --- | --- | --- | --- | --- | --- | --- | --- |
| tone_44100_mono.wav | WAV PCM16 | 44100 | 1 | 66150 | 1500.0 | 0.8 | 0 |
| tone_44100_stereo.wav | WAV PCM16 | 44100 | 2 | 66150 | 1500.0 | 0.8 | 0 |
| tone_44100_stereo.flac | FLAC | 44100 | 2 | 66150 | 1500.0 | 0.8 | 0 |
| tone_44100_stereo.mp3 | MP3 (libmp3lame 192k) | 44100 | 2 | 66150 | 1500.0 | 0.7762 | 0 |
| tone_48000_stereo.wav | WAV PCM16 | 48000 | 2 | 72000 | 1500.0 | 0.8 | 0 |
| tone_48000_stereo.flac | FLAC | 48000 | 2 | 72000 | 1500.0 | 0.8 | 0 |
| tone_48000_stereo.mp3 | MP3 | 48000 | 2 | 72000 | 1500.0 | 0.7762 | 0 |
| tone_96000_stereo.wav | WAV PCM16 | 96000 | 2 | 144000 | 1500.0 | 0.8 | 0 |
| tone_96000_stereo.flac | FLAC | 96000 | 2 | 144000 | 1500.0 | 0.8 | 0 |

MP3 解码帧数与 1.5 s 源长度完全一致（Symphonia 默认 gapless 裁掉编码器延迟/填充）；9 个文件均无跳过包，单文件解码耗时 7.6–32.1 ms（dev profile）。

## play-scripted.log 关键行（原文摘录）

```json
{"event":"script_step","position_frames":11179,"position_ms":253.492,"step":"pause","stream_error":null,"stream_pause":"ok"}
{"applied_frame":33075,"at_end":false,"clamped":false,"event":"script_step","paused_frames_delta":0,"position_ms":750.0,"requested_frame":33075,"requested_seconds":0.75,"step":"seek"}
{"event":"script_step","expected_seek_frame":33075,"frame_after_seek":33075,"paused_frames_delta":0,"position_frames":33075,"position_ms":750.0,"seek_position_ok":true,"step":"resume","stream_error":null,"stream_play":"ok"}
{"build_ms":4.91,"channel_mode":"direct","drop_old_ms":1.046,"event":"stream_rebuilt","from_channels":2,"from_format":"f32","from_rate":44100,"gap_ms":5.969,"play_ms":0.004,"reason":"track_end","rebuild_count":1,"to_channels":2,"to_format":"f32","to_rate":48000,"total_rebuild_gap_ms":5.969,"used_device_default_channels":false}
{"build_ms":6.004,"channel_mode":"direct","drop_old_ms":0.936,"event":"stream_rebuilt","from_channels":2,"from_format":"f32","from_rate":48000,"gap_ms":6.955,"play_ms":0.004,"reason":"track_end","rebuild_count":2,"to_channels":2,"to_format":"f32","to_rate":96000,"total_rebuild_gap_ms":12.925,"used_device_default_channels":false}
{"build_ms":4.805,"channel_mode":"direct","drop_old_ms":0.877,"event":"stream_rebuilt","from_channels":2,"from_format":"f32","from_rate":96000,"gap_ms":5.704,"play_ms":0.004,"reason":"track_end","rebuild_count":3,"to_channels":2,"to_format":"f32","to_rate":44100,"total_rebuild_gap_ms":18.629,"used_device_default_channels":false}
```

`summary`：`exit_code=0, stop_reason=queue_end, rebuild_count=3, stream_open_count=4, frames_rendered_session=326404, clipped_samples=0, peak_abs=0.16, stream_errors=0, script_completed=true`。
326404 = 348300（4 首总帧数 66150+72000+144000+66150）− 21896（脚本 seek 从 11179 跳到 33075 而跳过、未渲染的帧）。这是按“实际渲染并送往设备的帧”计数，不是源文件总时长。

## 复核方式

在仓库根用同一环境重新运行（见 ../README.md 的“构建与测试”）：

```powershell
$exe = 'D:\toolchains\cache\cargo-target\debug\pm-audio.exe'
& $exe devices
& $exe probe (Get-ChildItem fixtures\audio -File | Where-Object { $_.Extension -in '.wav','.flac','.mp3' } | ForEach-Object FullName)
& $exe play fixtures\audio\tone_44100_stereo.wav fixtures\audio\tone_48000_stereo.flac fixtures\audio\tone_96000_stereo.flac fixtures\audio\tone_44100_stereo.mp3 --scripted --seconds 12
& $exe play fixtures\audio\tone_44100_stereo.wav --gain 2.0 --seconds 4
```

注意：`play` 会向本机默认输出设备真实输出声音；数字随机器、设备与系统负载变化，但字段与判定逻辑一致。

## 本证据未覆盖（不得据此推断）

- 30 分钟长稳与 CPU/内存采样由 lead 另行执行并完成（1,801 s，exit 0，900 次重建，0 流错误；见 [30 分钟长稳证据](../../../docs/evidence/2026-12-25-audio-soak.md)）；运行于预格式化二进制，未在格式化后二进制重跑 30 分钟。
- 未做声学或回环录音核验，也没有人耳听音确认；“真实输出”的证据是：WASAPI 流成功打开、cpal 回调按实时节奏渲染/消费了预期帧数、`stream_errors=0`、退出码 0。默认设备是 USB 音频（`USBAudio2.0`），但声音是否被物理扬声器放出未由本探针测量。
- 未测试其它 5 个输出端点（HDMI/虚拟设备）、默认设备切换、热插拔或流错误恢复；`DeviceChanged` 等流错误只记录不恢复。
- 未在真实设备上播放 mono 源（通道映射仅单测）；未在真实设备验证除 f32/i16 以外的输出格式（u16 不被 cpal WASAPI 声明）。
- 本目录的历史日志未覆盖 MSVC 下的真实输出/30 分钟复跑、Flutter UI、FRB 真实音频、EQ/DSP、元数据、热插拔监听等范围。（2026-12-25 后续：MSVC 已安装，`cargo test` 40 项通过；新 `AudioEngine` 的 30 分钟 MSVC 长稳、Flutter UI/FRB 真实音频验证见 [PC 音频探针验证](../../../docs/evidence/2026-12-25-pc-audio-probe.md)，未在本目录生成同名日志。）
