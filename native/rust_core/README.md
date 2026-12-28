# pm-audio — S0-04 最小音频探针（Rust）

> **定位声明**：本目录是 S0-04 的可复核**探针**，不是完整的产品 `rust_core`，也不构成 S0 验收结论。
> 本轮编译使用 **Rust 1.101.0 GNU 目标（x86_64-pc-windows-gnu）+ sysroot 自带的 rust-lld**，只是因为当时本机没有 MSVC/MinGW 工具链而做的探针级自救；**它不是计划锁定的 Windows MSVC 工具链**，不得据此声称工具链验收通过或 S0 通过。
>
> **2026-12-25 后续 PC-first 更新**：VS Build Tools 2022/MSVC 已安装，Rust 默认切换到 `stable-x86_64-pc-windows-msvc`，旧 GNU 工具链已卸载；同一源码在 MSVC 下 `cargo test` **40 passed**（后续真实听到/FRB/UI 由 `apps/pc` 接线）。下文的 GNU 构建步骤与证据是首轮 CLI 探针历史记录。**2026-12-25 后续**，线程化 `AudioEngine`（`src/engine.rs`）在 MSVC 下完成 30 分钟长稳（1,800.1 s、1,197 次起播、897 次重建、0 流错误）及真实系统音频序列测试，见 [PC 音频探针验证](../../docs/evidence/2026-12-25-pc-audio-probe.md)。
> 未包含 Flutter UI/FRB（FRB 在 `apps/pc/rust`）、元数据写入、设备热插拔监听、SQLite、HTTP 等非本 crate 范围内容；**S2-02 增补**：已含基础 EQ DSP（10 段 RBJ peaking + preamp + bypass；集成到 RenderState/AudioEngine，FRB 在 `apps/pc/rust`）。**S1-01 增补**：已只读接入 `lofty = "=0.26.0"`（详见下文“S1-01 元数据与封面”一节），不改变上面的 S0-04 定位声明与工具链结论。**S1-04 增补**：`src/endpoints.rs` 通过 COM 枚举活动 WASAPI 渲染端点并监听默认/设备变化，CLI 新增 `outputs`/`output-watch`，`cargo test` 当前 **61 passed**；见下文“S1-04 输出端点与监听”。

实现内容：Symphonia 解码 MP3/FLAC/WAV 到 f32 PCM → 基础线性增益 + 硬削波保护 → cpal 0.18.2 WASAPI 共享输出；按曲目**源采样率**开流，采样率/声道/输出格式变化时重建流；44.1/48/96 kHz 混采切实测；交互 stdin 控制与 `--scripted` 自动演示。

## 实测结论摘要（2026-12-25，本机）

| 项 | 结果 | 证据 |
| --- | --- | --- |
| `cargo test` | **40 passed / 0 failed / 0 ignored**，0 warning（另有 main 0 项、doc-tests 0 项） | `evidence/cargo-test.log` |
| `cargo build` | exit 0（dev profile） | `evidence/cargo-build.log` |
| `devices` | 6 个 WASAPI 输出设备；默认 `扬声器 (USBAudio2.0)`（序号 4，is_default=true），默认混音 2ch/f32/48000 Hz | `evidence/devices.log` |
| `probe` | 9/9 夹具解码成功：WAV/FLAC/MP3 × 44.1/48/96 kHz，帧数 66150/72000/144000，时长 1500.0 ms，`skipped_packets=0` | `evidence/probe.log` |
| `play --scripted`（44.1 WAV→48 FLAC→96 FLAC→44.1 MP3） | exit 0，墙钟 6033 ms；4 次开流、**3 次重建**：gap 5.969 / 6.955 / 5.704 ms（合计 18.629 ms，build 合计 15.719 ms）；脚本 pause→seek→resume 全部成功（暂停期间位置增量 0 帧）；queue_end；stream_errors=0 | `evidence/play-scripted.log` |
| 交互 stdin（4 首，`pause/status/seek/resume/next/status…`） | exit 0，墙钟 5752 ms；pause 后 24850 帧保持不变；seek 1.0 s 应用到 44100 帧；44.1→48 重建 6.866 ms；同 (48 kHz, 2ch, f32) 换曲复用流 gap 0.013 ms；48→96 重建 5.602 ms；queue_end；stream_errors=0 | `evidence/play-interactive.log` |
| 削波保护（`--gain 2.0`，44100 WAV） | exit 0；peak_abs=1.6；clipped_samples=74732（按输出样本计）；输出被硬削到 ±1.0、无回绕 | `evidence/play-clip-f32-gain2.log` |
| `--format i16` 输出 | i16 @ 48000 流真实打开并播完两首（第二首同格式复用流，不重建）；exit 0 | `evidence/play-i16-reuse.log` |
| `--loop --seconds 3.6` | 列表循环：44.1→48→44.1 共 3 次开流、2 次重建（11.627 / 8.063 ms），到时限正常停止（seconds_limit），exit 0 | `evidence/play-loop-seconds.log` |
| `--format u16` | **如实失败** exit 1：`u16: not advertised by device`；未开流、未回退其它格式 | `evidence/play-u16-96k.log` |
| `--device USBAudio2.0` / `--device 99` | 名称子串选中默认设备并正常播完 / 越界错误并列出 6 个设备，exit 1 | `evidence/play-device-name.log` / `play-device-invalid.log` |
| 解码失败文件 | 跳过坏文件、其余正常播放，但因存在失败文件退出码为 1 | `evidence/play-decode-failure.log` |

完整日志、命令与未覆盖项见 [`evidence/README.md`](evidence/README.md)。

## 工具链与依赖版本

- OS：Windows 11 专业版 10.0.26300（AMD Ryzen 5 7500F，6 核）。
- Rust：`rustc 1.101.0 (4fe83d837 2026-12-22)`，`cargo 1.101.0 (6b5fa479c 2026-12-16)`；host `x86_64-pc-windows-gnu`；sysroot `D:\toolchains\rust\rustup\toolchains\stable-x86_64-pc-windows-gnu`。
- 直接依赖（`Cargo.toml` 精确锁定）：
  - `cpal = "=0.18.2"`（默认 features；Windows 上即 WASAPI 后端）
  - `symphonia = { version = "=0.6.1", default-features = false, features = ["mp3", "flac", "wav", "pcm", "id3v1", "id3v2"] }`（未启用 ogg/vorbis/aac/isomp4 等）
  - `anyhow = "=1.0.105"`，`serde_json = "=1.0.157"`（日志输出；`serde 1.0.230` 仅作为 serde_json 的传递依赖被 Cargo.lock 锁定，未直接使用）
  - `lofty = "=0.26.0"`（S1-01 元数据/封面读取；默认 features `id3v2_compression_support` → `flate2`；全部格式内置编译；`rust-version = 1.89`）
- 关键传递依赖（`Cargo.lock` 锁定）：`windows 0.62.2`、`windows-core 0.62.2`、`windows-link 0.2.1 / 0.100.0`、`windows-threading 0.2.1`、`windows-result 0.4.1`、`windows-strings 0.5.1`、`dasp_sample 0.11.0`、`symphonia-* 0.6.1`、`bitflags 2.13.2`、`lazy_static 1.5.1`。
- 链接器配置：`.cargo/config.toml` 写 `[target.x86_64-pc-windows-gnu] linker = "rust-lld"`，使用 sysroot `...\x86_64-pc-windows-gnu\bin\rust-lld.exe`（需在 PATH 中）。
- **构建期额外工具（重要）**：cpal 0.18.2 依赖 `windows` → `windows-link`，在 windows-gnu 上使用 `#[link(kind = "raw-dylib")]`。rustc 生成 import library 时需要调用 `dlltool.exe`，而 `dlltool` 又需要 `as.exe`。本机 `D:\toolchains\mingw64` 为空、`D:\toolchains\downloads\mingw64.zip` 是截断的 22 MB 文件；sysroot 自带的 `bin\self-contained\dlltool.exe`（GNU Binutils 2.44）单独运行会报 `CreateProcess` 失败（缺 `as.exe`）。
  解决：2026-12-25 从 `https://repo.msys2.org/mingw/mingw64/` 下载并解压到 `D:\toolchains\cache\msys2-dlltool\root\`（**仅构建工具，不入库、不是产品依赖**）：
  `mingw-w64-x86_64-binutils-2.47-5`（提供 `as.exe`、`dlltool.exe` 等；该包解压到 `dllwrap.exe` 处有截断告警，但 `as.exe --version` / `dlltool.exe --version` 正常且整个构建/测试通过）、`libiconv-1.19.1-1`、`gettext-runtime-1.0-1`、`zlib-1.4-3`、`zstd-1.6.0-1`、`libwinpthread-14.0.0.r98`、`gcc-libs-16.2.0-8`。
  把 `D:\toolchains\cache\msys2-dlltool\root\mingw64\bin` 放到 PATH 最前即可（任何可用的 MinGW `dlltool.exe`+`as.exe` 组合原理相同）。
- 目标目录：`CARGO_TARGET_DIR=D:\toolchains\cache\cargo-target`（**target 不在仓库内**，也不入库）。

## 目录结构

```
native/rust_core/
├── .cargo/config.toml        # linker = "rust-lld"
├── Cargo.toml / Cargo.lock   # 精确版本锁定
├── src/
│   ├── main.rs               # CLI 入口（devices | probe | play | help）
│   ├── lib.rs                # 模块声明
│   ├── cli.rs                # 参数解析（纯逻辑 + 单测）
│   ├── decode.rs             # Symphonia 解码 MP3/FLAC/WAV → f32（+ 夹具解码单测）
│   ├── metadata.rs           # lofty 0.26.0 元数据/内嵌封面读取（S1-01，+ 单测）
│   ├── playback.rs           # 增益/削波/格式转换/通道映射/seek/队列/命令/脚本演示（纯逻辑 + 单测）
│   ├── output.rs             # cpal 设备枚举/选择、开流（+ 小单测）
│   ├── app.rs                # devices/probe/play 引擎与控制循环
│   └── logging.rs            # JSON Lines 日志（只输出文件名）
├── evidence/                 # 首轮 S0-04 实测日志 + 说明（evidence/README.md）
├── tests/fixtures/           # S1-01 带标签/封面测试夹具 + README（3 个，共约 172 KB）
└── README.md
```

夹具与生成脚本在仓库其他位置：`fixtures/audio/`（9 个夹具 + `manifest.json` + `README.md`）、`scripts/gen-audio-fixtures.ps1`。

## 构建、测试与运行（可复现命令）

```powershell
$env:RUSTUP_HOME     = 'D:\toolchains\rust\rustup'
$env:CARGO_HOME      = 'D:\toolchains\rust\cargo'
$env:CARGO_TARGET_DIR = 'D:\toolchains\cache\cargo-target'
# 顺序重要：MSYS2 构建期 dlltool/as → cargo → sysroot bin（rust-lld）
$env:PATH = 'D:\toolchains\cache\msys2-dlltool\root\mingw64\bin;' +
            'D:\toolchains\rust\cargo\bin;' +
            'D:\toolchains\rust\rustup\toolchains\stable-x86_64-pc-windows-gnu\lib\rustlib\x86_64-pc-windows-gnu\bin;' +
            $env:PATH

Set-Location native\rust_core
cargo test          # 需要 fixtures/audio 已生成（缺失时相关单测给出明确失败信息）
cargo build

$exe = 'D:\toolchains\cache\cargo-target\debug\pm-audio.exe'
Set-Location ..\..
& $exe devices
& $exe probe (Get-ChildItem fixtures\audio -File | Where-Object { $_.Extension -in '.wav','.flac','.mp3' } | ForEach-Object FullName)

# 混合采样率实测（44.1 WAV → 48 FLAC → 96 FLAC → 44.1 MP3）+ 自动演示
& $exe play fixtures\audio\tone_44100_stereo.wav fixtures\audio\tone_48000_stereo.flac `
         fixtures\audio\tone_96000_stereo.flac fixtures\audio\tone_44100_stereo.mp3 --scripted --seconds 12

# 削波保护
& $exe play fixtures\audio\tone_44100_stereo.wav --gain 2.0 --seconds 4
```

夹具重新生成（PowerShell 执行策略禁止直接跑 .ps1，需 Bypass；详见 `fixtures/audio/README.md`）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\gen-audio-fixtures.ps1
```

## 命令说明

```text
pm-audio devices
pm-audio probe <文件...>
pm-audio play <文件...> [--loop] [--gain <线性增益>] [--seconds <秒>] [--scripted]
                           [--device <名称|序号|id>] [--format <f32|i16|u16>]
pm-audio help
```

- `devices`：输出 `{"event":"devices",...}` 与每个输出设备的 `{"event":"device",...}`（1 起始序号、名称、id、是否默认、默认格式、支持的格式/采样率/声道）。仅列 WASAPI 输出端点（不含纯采集端点）。
- `probe <文件...>`：只解码到内存，不开设备；输出源采样率、声道、帧数、样本数、时长、跳过包数、解码耗时、peak。任一文件失败则退出码 1。
- `play <文件...>`：
  - 先把所有文件解码进内存（夹具很短；失败的文件记录 `track_decode_failed` 并跳过；全部失败则退出 1）。
  - 默认使用 WASAPI 默认输出设备；`--device` 可用 `devices` 的 1 起始序号、`wasapi:...` 设备 id、或名称（忽略大小写，先精确后子串）。
  - `--gain` 默认 **0.2**，允许 0.0..=16.0（非有限值/负值/超界在 CLI 层拒绝）。增益在渲染时线性乘到源样本上。
  - `--seconds N` 从第一首开始播放起最多运行 N 秒，到时限以 `stop_reason=seconds_limit` 正常停止（exit 0）。
  - `--loop` 循环**整个曲目列表**（不是单曲循环；单曲列表即单曲循环），通常与 `--seconds` 或交互 `quit` 搭配。`--scripted` 与 `--loop` 同用时必须给 `--seconds`（CLI 拒绝无限脚本运行）。
  - `--scripted`：不读 stdin；在第 1 首播放到 25% 时长（上限 0.25 s）时自动 pause，保持 250 ms，seek 到 50% 时长，再等 150 ms，然后 resume，随后继续正常播放到队尾（或 `--seconds`）。若第 1 首在触发前已结束/被跳过/切歌，则记 `script_skipped` 并继续正常播放。
  - `--format f32|i16|u16`：指定输出流样本格式；默认按 f32 → i16 → u16 选择设备声明的第一个。
  - **交互命令**（stdin 每行一条，大小写不敏感；`--scripted` 时不读）：
    - `pause` / `resume`：置`RenderState.paused`并调用 cpal `Stream::pause()` / `play()`；暂停期间回调不推进位置。
    - `seek <秒>`：绝对位置（秒），按当前源采样率四舍五入到帧并夹在 `[0, 总帧数]`；负数/NaN/Infinity 拒绝并记 `command_rejected`。越界 seek 会立即结束（或由队列循环）。
    - `next`：切到队列下一首（`--loop` 时末首回卷到第 1 首；否则末首的 next 以 `next_at_end` 结束，exit 0）。
    - `status`：输出当前曲目、暂停/结束状态、位置帧/毫秒、本曲/全会话已播帧数、重建次数、削波计数、peak。
    - `quit`：停止并输出 summary，exit 0。
    - stdin EOF 不会停止播放（日志 `stdin_closed`），继续到队尾/时限。
- 退出码：`0` 正常结束（queue_end / seconds_limit / quit / next_at_end）；`1` fatal、无曲目可播、任一请求文件解码失败、任一曲目起播失败、或出现 cpal 流错误；`2` CLI 用法错误（参数/子命令）。
- 日志：stdout 为 UTF-8 JSON Lines（每行一个对象，含 `event` 字段）；只包含文件名（不含完整路径）；错误回调里的流错误文本也不含路径。CLI 用法错误写到 stderr。

## 开流、重建与计数语义

- **解码**：Symphonia 0.6.1，`decode_file` 全量解码到 `Arc<[f32]>`（交错、-1..1）。单包 `DecodeError`/`IoError` 跳过并计入 `skipped_packets`；其它错误失败。解码中若采样率/声道变化则报错（探针不支持）。源采样率/声道/帧数完全保留，不做重采样或声道合并。
- **流参数规划**（`playback::plan_stream`，纯函数）：
  - 采样率：**始终等于当前曲目源采样率**；设备 `supported_output_configs()` 未声明该 (格式, 声道, 采样率) 组合时**报错**（`track_start_failed`），绝不重采样、绝不静默改到设备率。
  - 声道：优先源声道数；若设备未声明该声道数，则用设备默认输出配置的声道数开流，并在渲染器里做基础映射（`direct / mono_to_all / downmix_to_mono / take_front / pad_silence`，单测覆盖）。日志字段 `channel_mode`、`used_device_default_channels` 记录实际选择。
  - 输出格式：优先 f32，其次 i16，再次 u16（只考虑 cpal 声明的 F32/I16/U16；WASAPI 0.18.2 实际声明 u8/i16/i24/i32/i64/f32/f64，**没有 u16**）。`--format` 强制时若设备未声明则报错。
  - 设备侧采样率转换：cpal 0.18.2 的 WASAPI 输出流在 `build_output_stream_raw_inner` 中以 `AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY` 初始化（见 cargo registry 中 `cpal-0.18.2/src/host/wasapi/device.rs` 约 971–982 行），即由 Windows 音频引擎把流格式转换到端点混音格式；**应用/探针不做 SRC**。这不是应用级重采样。
- **重建条件 / 流键**：`(sample_rate, channels, format)`。切歌时键不同 → 新建 cpal 流；键相同 → 复用现有流（`stream_reused`，不重建）。
- **切歌顺序**（`app::Player::start_track`）：先置 `muted=true`（旧流只会输出静音）→ 按新曲目规划并 `load_track` → 不同键则 `build_output_stream` 新建流并 `play()` → `drop` 旧流 → 解除静音。同键则 `play()`（暂停后换曲时需要）并解除静音。任何一步失败都会保持静音，记录 `track_start_failed` 并尝试队列中的下一首（最多尝试 `曲目数` 次，循环队列也不会死循环）。
- **重建耗时/间隙口径**（避免夸大）：
  - `build_ms`：`build_output_stream` 调用耗时（含 WASAPI 客户端初始化；不含之前的规划）。
  - `play_ms`：新流 `Stream::play()` 调用耗时。
  - `drop_old_ms`：`drop` 旧流的耗时。
  - `gap_ms`：从控制循环决定切歌起（主循环观察到上一首结束/收到 next 命令后进入 `start_track`）到新流已 `play()`、旧流已 `drop`、渲染器解除静音为止的墙钟时间。
  - 这是**控制侧测得的间隙**，不是声学/设备级测量：不包含 WASAPI 缓冲与端点延迟，也未对默认输出做回环录音；日志 `gap_ms` 用于同一机器上的相对比较。
- **渲染与回调**：cpal 回调里只做 `state.lock()` + `RenderState::render_typed`（不分配、不做 I/O、不打日志）；每帧做通道映射、乘增益、峰值统计、削波计数与格式转换。f32/i16/u16 的转换均为显式实现：
  - f32：`clamp(-1.0, 1.0)`；i16：`(clamp(v,-1,1) * 32767).round()`；u16：`((clamp(v,-1,1) * 0.5 + 0.5) * 65535).round()`（0 → 32768）。非有限源样本按 0（静音）处理。
  - `clipped_samples` 按**输出样本**计数（立体声 1 帧最多计 2 次）；|源样本×增益| > 1.0 即计数并削到满刻度，无回绕；`peak_abs` 是削波前的 `|源样本×增益|` 最大值。
  - `frames_rendered_session` / `frames_rendered_current_track` 是**实际渲染送往设备的帧数**（暂停、静音重建、seek 跳过、队列结束后都不计）。所以 seek 后会话帧数会小于各曲目总帧数（`play-scripted` 中 326404 = 348300 − 21896）。
- **暂停/恢复**：`paused` 与 cpal `Stream::pause()/play()` 同时使用；恢复先清 `paused` 再 `play()`。重建/换曲会重置暂停状态（新曲目从暂停状态换曲后会开始播放）。
- **seek**：只读改变内存解码缓冲的读取位置；不重新解码、不重建流。
- **循环**：`RenderState` 不自行循环单曲；单曲/列表循环都由 `Queue` 在曲目结束时推进（`--loop` 时末首回到第 0 首），同键复用流、异键重建。单曲循环在曲尾有队列轮询间隔（约 3–5 ms）与 `load_track` 开销，不做无缝拼接保证。

## 已验证（本次，均有证据日志）

1. 单测/解码/纯逻辑：`cargo test` 40 项全过（见下节“测试覆盖”）。
2. 设备枚举：6 个 WASAPI 输出设备与默认设备（`扬声器 (USBAudio2.0)`，2ch/f32/48000）。
3. `probe`：9 个夹具（WAV/FLAC 44.1/48/96 kHz、MP3 44.1/48 kHz、额外 mono WAV 44.1 kHz），帧数 66150/72000/144000，时长 1500.0 ms，`skipped_packets=0`；MP3 解码帧数与源长度一致（gapless）。
4. 真实输出（WASAPI 共享，默认设备）：`--scripted` 4 首混采样率（44.1 WAV → 48 FLAC → 96 FLAC → 44.1 MP3）完整播放，3 次重建，间隙 5.969/6.955/5.704 ms；脚本 pause/seek/resume 成功、暂停期间 0 帧推进；queue_end，exit 0，stream_errors=0。
5. 交互 stdin：pause/status/seek/status/resume/status/next/status/next/status/status 全程正常；混合采样率与同格式复用（gap 0.013 ms）均按预期；exit 0。
6. 列表循环（44.1↔48 kHz，--seconds 3.6）：2 次重建（11.627/8.063 ms），到时限停止 exit 0。
7. 削波保护：`--gain 2.0` → peak 1.6、74732 个输出样本被削波，硬限幅无回绕。
8. 输出格式：f32 与 i16 在真实设备上打开并播完；i16 流在 cpal 中真实工作。
9. 设备选择：名称子串（`USBAudio2.0`）选中默认端点并播放；非法序号/不存在文件给出明确错误与退出码。
10. stdin EOF 继续播放、播放中 `quit`（exit 0, stop_reason=quit）。
11. **30 分钟长稳（主会话执行）**：`play` 4 首混采样率 `--loop --seconds 1800 --gain 0.01`，实际 1,801 s，exit 0 / `seconds_limit`；1,201 起播、900 次重建（avg gap 7.710 ms，max 114.342 ms）、300 次同格式复用；`stream_errors=0`、`decode_failures=0`、`clipped_samples=0`；CPU 16.75 s / 1,786.9 s（约 0.94% 单核）；Working Set 16.8–17.4 MB。详见 [30 分钟长稳证据](../../docs/evidence/2026-12-25-audio-soak.md)。
12. **rustfmt 后重建复核**：源码经 `cargo fmt` 后重新 `cargo build`，当前二进制 SHA-256 `82A58D499C59533FA5805E1485728E7877F79EADB5666C8A78C4E90CB99291A6`；重跑 `--scripted --seconds 12` exit 0，`rebuild_count=3`、`frames_rendered_session=326404`、`stream_errors=0`（`evidence/play-scripted-postfmt.log`）。30 分钟长稳运行的是格式化前的二进制 `7AAF7117…B7E19D4F`。
13. **新 `AudioEngine` 30 分钟长稳（MSVC，2026-12-25 后续）**：`engine_soak.exe 1800`，4 个混采率 fixture 循环，安静增益 0.01；1,800.1 s、1,197 次起播、897 次重建（avg gap 7.583 ms，max 50.994 ms）、299 次复用、0 流错误；CPU 17.92 s，Working Set 15.8–20.0 MB。真实系统音频序列（44.1→48→96→44.1，96k 为离线派生）16 s、6 次重建、0 流错误。详见 [PC 音频探针验证](../../docs/evidence/2026-12-25-pc-audio-probe.md)。

## 测试覆盖（`cargo test`：S0-04 时 40 项；含 S1-01 metadata 共 46 项）

- `playback.rs`：增益校验、默认增益 0.2、帧/时长换算、f32/i16/u16 编码与硬削波（含 ±2.0 不回绕）、默认增益渲染、gain=0 仍推进、曲尾静音与 finished、暂停/静音不推进、通道映射（mono↔stereo、pad、take_front）、非有限源样本、seek 夹取/拒绝/重新打开已结束曲目、`load_track` 重置、队列顺序/循环/单曲/空队列、stdin 命令解析、脚本演示（几何、pause→seek→resume、暂停期间位移检测、跳过条件、采样率缩放）、`plan_stream`（源率不变、格式优先级/强制/不可用报错、无重采样、声道回退、空配置报错）。
- `decode.rs`：解码 9 个真实夹具（WAV 含 mono、FLAC 44.1/48/96、MP3 44.1/48）校验采样率/声道/帧数/peak/无跳过包；缺失文件与垃圾文件的错误信息只含文件名、不含目录。
- `cli.rs`：子命令、默认值、完整选项、内联 `--flag=value`、参数顺序、非法值/未知选项拒绝、`--scripted --loop` 必须配 `--seconds`。
- `output.rs`：cpal 格式名与 f32/i16/u16 映射小单测。
- `metadata.rs`（S1-01，6 项）：带标签+封面的 MP3/FLAC、带标签无封面的 WAV（ID3v2）、`include_cover=false` 不读取封面、无标签 MP3/FLAC/WAV 保持 `None` 且属性正确、缺失/垃圾文件错误只含文件名不含路径。

## S1-01 增补：元数据与封面（lofty 0.26.0，2026-12-25）

- 代码：`src/metadata.rs`（`pub mod metadata`）——`TrackMetadata` 与 `read_track_metadata(path: &Path, include_cover: bool) -> anyhow::Result<TrackMetadata>`。
  - 字段：`title, artist, album, album_artist, genre: Option<String>`；`year, track_number, disc_number, duration_ms, sample_rate, channels, bit_depth: Option<u32>`；`cover_bytes: Option<Vec<u8>>`、`cover_mime: Option<String>`。缺失标签/属性保持 `None`。
  - 解析：`lofty::probe::Probe::open(path)` + `ParseOptions::new().read_cover_art(include_cover)` + `guess_file_type()` + `read()` —— 内容嗅探优先、扩展名兜底；主标签（MP3/WAV→ID3v2、FLAC→Vorbis comments）为空时回退首个非空标签。`year` 取 lofty `Tag::date()` 的年份（0 视为 `None`）；`album_artist` 取 `ItemKey::AlbumArtist`；`duration_ms` 取 lofty 音频属性毫秒并饱和到 `u32`。
  - 封面：仅 `include_cover=true` 时解码，优先 `PictureType::CoverFront`，否则首个非空图片；`cover_mime` 取 lofty `MimeType::as_str()`（无 MIME 则 `None`，字节仍返回）；`include_cover=false` 时 lofty 不解析封面且两字段恒为 `None`。
  - 错误：`anyhow` 上下文只写文件名（`display_name`），不写目录/完整路径；已用带 `secret_dir` 的垃圾文件与缺失路径单测断言。
- FRB 暴露（在 `apps/pc/rust`，不属于本 crate）：`src/api/metadata.rs` 定义 `AudioFileMetadata` 与 `audio_read_metadata(path: String, include_cover: bool) -> anyhow::Result<AudioFileMetadata>`，`src/api/mod.rs` 注册 `pub mod metadata;`。`flutter_rust_bridge_codegen generate`（2.13.0，在 `apps/pc`）重新生成 `apps/pc/rust/src/frb_generated.rs`、`apps/pc/lib/src/rust/frb_generated*.dart` 及新文件 `apps/pc/lib/src/rust/api/metadata.dart`（Dart：`Future<AudioFileMetadata> audioReadMetadata({required String path, required bool includeCover})`，`coverBytes` 为 `Uint8List?`）。
- 测试夹具：[`tests/fixtures/README.md`](tests/fixtures/README.md)（`tagged_cover.mp3` 带 ID3v2+PNG 封面、`tagged_cover.flac` 带 Vorbis+JPEG 封面、`tagged_nocover.wav` 带 ID3v2 无封面；均来自现有合成音频，开发期 FFmpeg 2018 构建编码，不是产品依赖/sidecar；WAV 标签由 lofty 写入）。无标签用例复用 `fixtures/audio/` 既有 MP3/FLAC/WAV。

### S1-01 本轮实际执行与结果（`scripts/env.ps1`：MSVC + `CARGO_TARGET_DIR=D:\toolchains\cache\cargo-target-msvc`）

| 命令（工作目录） | 退出码 | 结果 |
| --- | --- | --- |
| `cargo fmt`、`cargo fmt --check`（`native/rust_core`） | 0 / 0 | 仅新文件参与格式化，未改动既有文件排版 |
| `cargo clippy --all-targets -- -D warnings`（`native/rust_core`） | 0 | 0 warning |
| `cargo test`（`native/rust_core`） | 0 | **46 passed, 0 failed, 0 ignored**（40 既有 + 6 metadata）；main 0 项、doc-tests 0 项 |
| `flutter_rust_bridge_codegen generate`（`apps/pc`） | 0 | FRB 2.13.0 重新生成 Rust/Dart 绑定（新增 metadata 模块；有 lifetime 选项的提示信息日志，无错误） |
| `cargo check`（`apps/pc/rust`） | 0 | pm_bridge 检查通过（MSVC，lofty 0.26.0 一并编译） |
| `dart analyze`（`apps/pc`） | 0 | `Analyzing pc... No issues found!`（Dart 3.14.4） |

说明：任务原文要求 `dart analyze --no-pub`，但本机 Dart 3.14.4 的 `dart analyze` 已无 `--no-pub` 选项（报 `Could not find an option named "--no-pub"`，exit 64）；改用 `dart analyze` 基于现有 package config 直接分析通过。另：`apps/pc/rust` 下 `cargo fmt --check` 会报告既有的 `src/api/audio.rs` 未按当前 rustfmt 排版（非本任务文件，未改动）；本任务新增的 `src/api/metadata.rs` 已用 rustfmt 格式化。

### S1-01 未验证 / 限制

- 未在 Dart/Flutter 运行时通过 FRB 实际调用 `audioReadMetadata`（未改 UI/main，按范围仅验证 codegen、`cargo check`、`dart analyze`）；封面经 FRB → `Uint8List` 的运行时传输未实测。
- 未测试多图/后封面/无 MIME 图片/超大封面；`pick_cover` 的选择逻辑只有带单封面的夹具覆盖。
- 未验证 WAV RIFF INFO 标签、非 ID3v2 的 WAV 标签、AAC/MP4/OGG 等 lofty 其它容器；`duration_ms` 用 `u32` 上限饱和（>49.7 天会截断，未实测）。
- 未对标签文本做 trim/编码修复（原样返回 lofty 解码结果）；未做封面大小限制或 MIME 嗅探兜底。
- S1-01 执行结果未另存日志到 `evidence/`（`evidence/` 仍为首轮 S0-04 GNU CLI 探针的历史日志）；可用本节命令复跑。

## S1-04 输出端点与监听（2026-12-25 后续）

- `src/endpoints.rs`：COM `IMMDeviceEnumerator::EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE)` + `GetDefaultAudioEndpoint(eRender, eConsole)`；id 归一化为 `wasapi:<raw endpoint id>`（与 cpal `DeviceId` 一致）；name/adapter/container 分别来自 `DEVPKEY_Device_FriendlyName`（缺失回退 `DeviceDesc`）/`DEVPKEY_DeviceInterface_FriendlyName`/`DEVPKEY_Device_ContainerId`；独立 MTA 线程注册 `IMMNotificationClient`，默认（仅 eRender+eConsole）/add/remove/state 回调只递增原子 revision，无锁/无分配/不阻塞；枚举/监听失败写入 `error` 不 panic；COM 资源 RAII 释放。枚举先于默认查询，降低默认/枚举竞态。
- CLI：`pm-audio outputs`（单行 JSON：`endpoints`/`default_id`/`revision`/`listener_active`/`error`，error 非空退出 1）；`pm-audio output-watch [--seconds N]`（默认 10 s，100 ms 轮询，变化时输出最新 JSON + start/summary）；原 `devices` 不变。
- 本机实测（2026-12-25）：`outputs` exit 0，6 个活动端点、默认 `扬声器 (USBAudio2.0)`、`listener_active=true`、error 空；6/6 ID 与 cpal `devices` 顺序一致；`output-watch --seconds 1` changes=0。真实 Windows 默认切换验证见 [apps/pc README](../../apps/pc/README.md) 与 [S1-04 证据](../../docs/evidence/2026-12-25-pc-output-device-s1-04.md)（opt-in helper 临时改默认并恢复；回调 revision 0→1→2；无物理拔插）。
- 验证：`cargo fmt --check` 0、`cargo test --offline` **61 passed**（+11 endpoints/CLI）、`cargo clippy --offline --all-targets -- -D warnings` 0、`apps/pc/rust cargo check --offline` 0；FRB 生成与 Dart 集成由 apps/pc 完成。
- 限制：未物理拔插 USB/HDMI/蓝牙；真实通知投递仅通过默认切换的 revision 观测，add/remove/state 回调的真实端点路径未触发（回调计数由 Windows 单测覆盖）；Dart 侧仍 250ms 轮询，不推送事件；每 250ms 快照会实时枚举 COM（开销未基准）；`error`/`listener_active` 目前在设置页仅显示 error 文本，listenerActive=false 未上屏。

## 未验证、限制与偏离（如实列出）

- **CLI 探针的 30 分钟长稳早于 `cargo fmt`**：1,801 s、exit 0、0 流错误/0 解码失败/0 削波（[长稳证据](../../docs/evidence/2026-12-25-audio-soak.md)）；运行的是格式化前构建的二进制 `7AAF71178E466FD3DECB5A5E9067B6A31135C3801A35C08D2B0FD1D3B7E19D4F`，未在格式化后的二进制上重跑完整 30 分钟。后续新 `AudioEngine` 的 30 分钟长稳已在 MSVC + 格式化后代码上完成（见第 13 项与新证据）。
- **未做声学/回环录音或人耳听音核验**：“真实输出”指 WASAPI 共享流成功打开、cpal 回调按实时节奏渲染并消费了预期帧数、无流错误、退出码 0。默认设备是 USB 音频端点，但本探针没有测量物理扬声器是否发声或音量。
- **u16 输出在真实设备上不可用**：cpal 0.18.2 的 WASAPI 后端只声明 u8/i16/i24/i32/i64/f32/f64（`devices` 可见），不声明 u16；`--format u16` 以清晰错误失败（exit 1），没有静默回退。u16 转换/削波只有单测覆盖。
- **只实测了默认设备**（及用名字/序号选中的同一端点）；其余 5 个端点（HDMI/Steam 虚拟设备等）未起流验证；未测试默认设备切换、热插拔、流无效/设备丢失后的恢复（cpal 流错误仅记录并计入退出码，不自动重建）。
- **未在真实设备播放 mono 源**：设备声明声道只有 2，因此 mono 会走“设备默认声道 + mono_to_all”路径；该映射仅单测。4 声道等其它通道组合也未在真实设备验证（无对应夹具）。
- **仅支持 MP3 / FLAC / WAV(PCM)**（symphonia features 仅启用 mp3/flac/wav/pcm/id3v1/id3v2）；其它容器/编码不在本轮范围（例如 M4A/OGG/Opus/AAC/APE）。96 kHz MP3 夹具不存在（MP3 格式不支持 96 kHz 源率）。
- **不提供应用级重采样**；设备若对某采样率/格式不声明支持则起播失败（本次设备声明到 384 kHz，44.1/48/96 均被声明；未构造设备不支持的采样率夹具来实测“拒绝”路径，该路径由 `plan_stream` 单测覆盖）。
- **全部曲目预先解码进内存**；大文件/超长曲目未测试，探针不做流式解码或磁盘缓存。
- **暂停/恢复依赖 cpal WASAPI 的 `Stream::pause()/play()` 与状态标志双保险**；本次实测两者均 ok。未测试长时间暂停（>30 s）或暂停期间设备变化。
- **seek 仅在内存缓冲中跳转**；未对 MP3 做帧精确 seek 重新解码（因为已全量解码，seek 由帧索引决定）；seek 到末尾/负数/NaN 仅单测，未逐一在真实设备验证。
- **`--scripted` 只在第 1 首触发一次**；`--loop` 与 `--scripted` 同用时的完整循环演示未单独跑（仅验证了无 scripted 的循环 3.6 s）；脚本演示依赖曲目足够长（1.5 s 夹具在 0.25 s 触发）。
- **构建依赖外部 MSYS2 binutils（dlltool/as）**：这是当时 windows-gnu + raw-dylib 的构建期补丁，不属于产品依赖；GNU 工具链现已卸载，当前产品路径使用 MSVC（同一源码 40 tests 通过）。上文 GNU 构建说明只用于理解历史证据；MSVC 下的真实输出/30 分钟复跑与 FRB/UI 尚未完成，仍不得据此声称 S0 通过。
- **证据日志中的设备名含中文**（UTF-8）；在 Windows PowerShell 5.1 下查看请用 `Get-Content -Encoding UTF8`，否则可能显示乱码。
- 其他说明：根 `.gitignore` 忽略 `*.log`；`evidence/.gitignore` 用 `!*.log` 让本目录证据日志可入库（target 始终在仓库外 `D:\toolchains\cache\cargo-target`）。

## 证据

- 日志与说明：[`evidence/README.md`](evidence/README.md)
- 夹具与 manifest：[`../../fixtures/audio/README.md`](../../fixtures/audio/README.md)
- 生成脚本：[`../../scripts/gen-audio-fixtures.ps1`](../../scripts/gen-audio-fixtures.ps1)

## S2-02 基础 EQ DSP（2026-12-25 后续）

- **共享规格**：`packages/pm_domain/testdata/dsp/v1/{spec,presets,vectors,manifest}.json` 与 `packages/pm_domain/lib/src/dsp/eq_dsp.dart`（specVersion 1；10 段 31.25–16k Hz、Q=1.414、±12 dB/0.5 步进；preamp −24..+12 dB/0.5；8 个内置预设 flat/pop/rock/classical/jazz/electronic/vocal/bass；bypass/dspActive；自动 preamp = −max(0, 各段最大增益)）。M1 范围不含简单三音色/M2 参数 EQ/夜听/ReplayGain/三档 UI/自定义预设；夜听预设留 M2。
- **Rust 实现**：`src/dsp.rs`（`EqSettings` 校验、RBJ peaking 系数 f64、`EqProcessor` 10 段串联+preamp+bypass；0 dB 段处理时跳过但系数仍按 RBJ；频点 ≥0.49×采样率时段系数恒等并跳过；每声道独立状态；Direct Form I）；`src/playback.rs` 的 `RenderState` 在映射声道后、增益/削波统计前应用 EQ（`load_track`/成功 `seek`/`set_eq` 清状态，失败 seek 不清）；默认 flat bypass 与原 S1-03 输出逐位一致。
- **引擎/FRB**：`AudioEngine::set_eq(enabled, band_gains, preamp_db)` 校验后通过 `EngineCommand::SetEq` 更新 worker 与活跃 RenderState，不重建/不重开输出流、不动位置/增益/计数；设置跨会话保留；`EngineSnapshot/AudioSnapshot` 新增 `eq_active`；FRB `audioSetEq` 由 codegen 生成（`apps/pc/rust/src/api/audio.rs` + `apps/pc/lib/src/rust/*`）。
- **验证（本机 2026-12-25）**：`cargo fmt --check` 0、`cargo test --offline` **84 passed**（原 61 + 新 23：dsp 13、playback 7、engine 3；含读取 19 个黄金向量 case 的系数 1e-6 相对/输出 1e-4 绝对比对、bypass 逐位、`single_1k_boost_manual_48000` RMS 0.1442→0.2317 可测）、`cargo clippy --offline --all-targets -- -D warnings` 0；`apps/pc/rust cargo check --offline` 0（FRB codegen 后）。真实引擎集成见 [S2-02 证据](../../docs/evidence/2026-12-25-pc-eq-s2-02.md)（预设/开关不重开流）。
- **限制**：共享向量为 19 个单声道 64 帧 case（多声道独立状态由 Dart/Rust 单测覆盖，无立体声黄金向量）；参考为 f64、产品处理器按 1e-4 容差比对；未做回环/人耳频响与“爆音”听感验证（仅向量/样本级/真实引擎计数与无 NaN 检查）；当前引擎源采样率=流采样率（无重采样），系数按源采样率计算；EQ 位于音量增益之前；App EQ 实现属 S3；默认 enabled=true+flat 即 bypass。

## S2-03 写回/身份探针（Windows，2026-12-28 定稿）

> 历史 WIP 记录见 [`docs/evidence/2026-12-25-pc-s2-03-wip.md`](../../docs/evidence/2026-12-25-pc-s2-03-wip.md)（第 9 轮中断时快照，未完成/未验收）；本节与 [`2026-12-28-pc-s2-03-writeback.md`](../../docs/evidence/2026-12-28-pc-s2-03-writeback.md)、[`s2-03-probe-run.log`](../../docs/evidence/s2-03-probe-run.log) 是最终定稿。探针是 S2-03 一次性 spike（`src/bin/writeback_probe.rs` + `tests/writeback_probe.rs`），**不是生产写回代码**，不修改 `pm_audio` 库模块、应用或真实曲库。

### 用途与边界

 - 在生成的临时副本上验证：`FILE_ID_INFO`（卷序列号 + 128 位 FileId）、`ReplaceFileW` 替换及 FileID 变化、journal 两检查点强杀恢复、`std::fs::rename` 覆盖行为与 `MoveFileExW(flags=0)` 不覆盖原语、`ReplaceFileW` 实测失败码（2/32/5/1175）与 `MoveFileExW` 码（183/17）、1175–1177 映射、按 journal+内容哈希恢复。
- 输入夹具只有固定字符串内容（`probe-track.flac` 是伪造载荷，非真实音频）；所有写入限定在 `--dir`（以及 `--other-volume` 指定的跨卷夹具目录）内。真实曲库、真实数据库、真实音乐文件不读不写。
- 与生产 lib 的关系：bin 不调用 `pm_audio` 库模块；仅新增 `[[bin]]` 目标和 `windows` 的 `Win32_Storage_FileSystem` feature（见 `Cargo.toml`），无新 crate。

### 命令

```text
pm-writeback-probe run --dir <dir> [--crash none|after-replace-before-db|after-db-before-cleanup]
pm-writeback-probe recover --dir <dir>
pm-writeback-probe rename-tests --dir <dir> [--other-volume <dir>]
pm-writeback-probe replace-failure-tests --dir <dir> [--other-volume <dir>]
pm-writeback-probe identity --path <file>
pm-writeback-probe help
```

- 每次调用 stdout **恰好一个 JSON 文档**；出错也输出 JSON：`{"ok":false,"probe":"pm-writeback-probe","command":"...","error":{"message","win32_code","win32_code_name","hresult"},"usage":"..."}`。
- 退出码：`0` 命令完成且 `ok=true`（`recover` 的 `recovery_failed` 不算成功）；`1` 命令级错误或 `ok=false`；`--crash` 的两种子进程模式打印 JSON 后真实 `abort`，本机退出码 `0xC0000409`（十进制 `3221226505`），不是正常的 0/1。
- `run --dir`：先校验 `--crash`；目录已有非终态 journal 时拒绝启动（exit 1，提示先 `recover`）；已有终态 journal 时只重置探针自有文件；无 journal 但目录里已有探针文件名时拒绝启动，避免误删。
- `recover --dir`：只读取 `--dir/writeback.journal.json`；journal 中记录绝对路径并以其为准。journal 缺失 → exit 1 错误 JSON。终态 journal 的 `recover` 返回 `action=already_terminal`。
- `rename-tests` / `replace-failure-tests`：`--dir` 下创建干净工作目录并重跑全部场景；`--other-volume` 缺省/不是目录/与 `--dir` 同卷时，跨卷场景输出 `skipped=true` 和 `reason`（不是静默通过）。
- 夹具目录内固定文件名：`probe-track.flac`（目标）、`probe-track.flac.tmp`（替换/临时）、`probe-track.flac.bak`（备份）、`writeback.journal.json`（journal）、`probe-library.db.json`（fake DB）；journal/DB 原子写入时另有同名 `.tmp` 瞬态文件。

### JSON 契约（字段摘要）

- `identity`：`ok, probe, command, path, len, content_sha256, identity{volume_serial_number(u64), volume_serial_hex("0x…16位"), file_id_hex(32 位小写 hex，原始 16 字节 FILE_ID_INFO 顺序), file_id_decimal(仅显示用), source}, api`；`api` 写明 `GetFileInformationByHandleEx(FileIdInfo) -> FILE_ID_INFO`，不使用 64 位 `BY_HANDLE_FILE_INFORMATION`。
- `run`：`ok, probe, command="run", crash_mode, dir, track_id, original_title, new_title, original_metadata_version, new_metadata_version, original_sha256, written_sha256, original_identity, replacement_identity, final_identity, target_path, temp_path, backup_path, journal_path, db_path, replace_api, target_after_replace, temp_after_replace, backup_after_replace, checks{8 项}, phase, journal_state, db_on_disk, completed`；正常完成另有 `target_final, temp_exists_after_cleanup, backup_exists_after_cleanup`。`phase` 为 `completed` / `after_replace_before_db_commit` / `after_db_commit_before_cleanup`；两种崩溃文档含 `crash_checkpoint, aborting_process=true, completed=false`。
  - `checks`：`replace_succeeded, target_content_matches_written_sha256, target_identity_equals_replacement_pre_replace_identity, target_identity_differs_from_original, backup_content_matches_original_sha256, backup_identity_equals_original_identity, replacement_path_consumed, backup_created`。
- `recover`（以及 `replace-failure-tests` 中每个 `recovery`）：`ok, command, dir, journal_path, action, state, state_before, state_after, target_hash_before, target_hash_class_before("written"|"original"|"unknown"|"missing"), backup_hash_before, backup_was_original_before, temp_existed_before, db_before, db_after, db_version_before, db_version_after, db_changed, target, backup, temp, target_hash_class_after, journal_final_identity, journal_written_sha256, journal_original_sha256, checks{5 项}, messages, error`（`target`/`backup`/`temp` 每个文件含 `path, exists, len, sha256, identity`，不存在时仅 `path, exists=false`）。
  - `checks`：`target_matches_db_content, target_matches_db_identity, journal_final_identity_matches_target, target_matches_written_sha256, target_matches_original_sha256`。
  - `action`：`already_terminal, rolled_forward, completed_after_db_commit, redid_db_commit, rolled_back_from_backup, failed_original_intact, recovery_failed`。
  - 注意：`replace-failure-tests` 的夹具 journal 在 `ReplaceFileW` 前未写 `final_identity`（成功替换后才会记录），因此这些场景的 `recover` 报告中 `journal_final_identity_matches_target=false` 属预期；`rolled_forward` 提交 DB 时使用的是恢复时从目标实时读到的 FileID。`journal_final_identity` 只在 `run` 的替换成功后或从该状态恢复的 journal 中存在。
- `rename-tests`：`ok, probe, command, dir, work_dir, platform{os:"windows"}, scenarios{std_fs_rename_overwrite, move_no_replace_existing_destination, same_volume_part_to_final, cross_volume_without_copy_allowed}, scanner_exclusion_note`。
  - 每个场景含 `description, result{ok, win32_code, win32_code_name, hresult, message}, ...` 及各场景的路径、sha256、FileID。`std_fs_rename_overwrite` 含 `destination_was_overwritten, source_exists_after`；不覆盖场景含 `move_file_ex_flags{value:0, MOVEFILE_REPLACE_EXISTING:false, MOVEFILE_COPY_ALLOWED:false}, source_intact, destination_unchanged, failed_with_expected_code_and_state`；同卷场景含 `same_volume_serial, moved_ok, destination_identity_after`；跨卷场景含 `skipped, distinct_volumes, source_intact, destination_exists_after, failed_with_error_not_same_device_17`（被跳过时只有 `skipped, reason...`）。
- `replace-failure-tests`：`ok, probe, command, dir, work_dir, documented_failure_codes{1175,1176,1177}, observed_1175_1177_codes, scenarios[6], notes, scanner_exclusion_note`。
  - `documented_failure_codes[code]`：`code, name, class, documented_state, recovery_rule, atomicity_guaranteed=false`（1175 `unable_to_remove_replaced`、1176 `unable_to_move_replacement`、1177 `unable_to_move_replacement_2`）。
  - 每个场景：`name, description, scenario_dir, journal_path, db_path, pre_replace{target_original_identity, replacement_pre_replace_identity, backup_before, db_before, journal_state_before}, replace_file_w{ok, win32_code, win32_code_name, hresult, message}, replace_failure_mapping, triggered_1175_1177_code, file_states_after_replace{target, temp, backup, target_hash_class}, recovery`。跨卷 backup 被跳过时只有 `name, skipped, reason, ...`。
  - `observed_1175_1177_codes` 从本次实际返回的 `triggered_1175_1177_code` 派生，只列真实观察到的码；1175–1177 映射表不是“已触发”声明。

### journal、fake DB 与恢复决策

- journal JSON：`schema_version=1, probe, state, track_id, original_title, new_title, original_metadata_version, new_metadata_version, original_sha256, written_sha256, original_identity, replacement_identity, final_identity, target_path, temp_path, backup_path, db_path`；`new_metadata_version` 必须等于 `original_metadata_version + 1`，否则读取失败。
- 状态：`replacing`（ReplaceFileW 之前写入）→ `finalizing`（ReplaceFileW 成功并记录 `final_identity` 后、DB 提交前）→ `completed`（DB 提交且清理后）；终态还有 `rolled_back`、`failed`。终态 = `completed | rolled_back | failed`。
- fake DB（`probe-library.db.json`）：`track_id, title, metadata_version, file_id(同一个 FILE_ID_INFO 结构), content_sha256`；`metadata_version` 1→2。它**不是 SQLite**，没有事务/WAL/并发控制；只是探针用的 JSON 文件。
- journal 和 fake DB 都通过“写 `<文件>.tmp` → `sync_all` → `MoveFileExW(MOVEFILE_REPLACE_EXISTING)` → 再 `sync_all`”写入；`write_synced` 也 `sync_all`。没有目录/卷级 fsync，也不是电源故障级崩溃一致性证明。
- 决策只看 journal 状态 + 目标/备份内容哈希，**不根据 ReplaceFileW 错误码决定**（`HASH_RECOVERY_RULE`：`target hash == written_sha256` → 前滚；`== original_sha256` → 标记失败并清理；都不是且 backup 哈希为原始 → 从 backup 还原；其它 → 保留全部文件并报 `recovery_failed`）。目标哈希分类为 `written | original | unknown | missing`。

| journal 状态 | 目标哈希 | DB 状态 | 备份 | 动作 | 新 journal 状态 | DB/文件处理 |
| --- | --- | --- | --- | --- | --- | --- |
| 任一终态 | 任意 | 任意 | 任意 | `already_terminal` | 不变 | 不改任何文件/DB |
| `replacing` | `written` | 非新记录 | 任意 | `rolled_forward` | `completed` | 读取目标实时 FileID 提交新 DB；清理 temp/backup |
| `replacing` | `written` | 已是新记录 | 任意 | `rolled_forward` | `completed` | 不重复递增 DB；清理 temp/backup |
| `replacing` | `original` | 非新记录 | 任意 | `failed_original_intact` | `failed` | DB 不变；清理 temp/backup |
| `replacing` | `original` | 已是新记录 | 任意 | `recovery_failed` | 保持 `replacing` | 保留全部文件；exit 1（安全优先，真实检查点不可达） |
| `replacing` | `unknown`/`missing` | 非新记录 | 哈希为原始内容 | `rolled_back_from_backup` | `rolled_back` | `MoveFileExW(REPLACE_EXISTING)` 把 backup 移回目标并复核哈希；DB 不变；清理 temp/backup |
| `replacing` | `unknown`/`missing` | 非新记录 | 无有效原始备份 | `recovery_failed` | 保持 `replacing` | 保留全部文件；exit 1 |
| `replacing` | `unknown`/`missing` | 已是新记录 | 任意 | `recovery_failed` | 保持 `replacing` | 保留全部文件；exit 1 |
| `finalizing` | `written` | 已是新记录 | 任意 | `completed_after_db_commit` | `completed` | 只清理 temp/backup；DB 版本不变 |
| `finalizing` | `written` | 非新记录 | 任意 | `redid_db_commit` | `completed` | 读取目标实时 FileID 补提交新 DB；清理 temp/backup |
| `finalizing` | `original` | 非新记录 | 任意 | `failed_original_intact` | `failed` | DB 不变；清理 temp/backup |
| `finalizing` | `original` | 已是新记录 | 任意 | `recovery_failed` | 保持 `finalizing` | 保留全部文件；exit 1（安全优先） |
| `finalizing` | `unknown`/`missing` | 任意 | 任意 | `recovery_failed` | 保持 `finalizing` | 保留全部文件；exit 1 |
| 未知状态 | 任意 | 任意 | 任意 | `recovery_failed` | 不写 journal | 保留文件；exit 1（未知 journal 状态） |

- `failed_original_intact` 即“写回失败、原目标内容仍在”：真实 `ReplaceFileW` 失败时目标未被替换，原目标字节与原 FileID 保持不变，DB 仍为旧版本；journal 终态为 `failed`（之后 `recover` 只返回 `already_terminal`）。若是人为把原字节原地写回已被替换的目标，则内容哈希仍为 `original` 并得到同一动作，但目标 FileID 可能仍是替换文件的 FileID（见“限制与未验证”）。
- `run` 的顺序：写原目标+DB v1 → 写 temp → 写 `replacing` journal → `ReplaceFileW(target, temp, backup)` → 记录 `final_identity` → 写 `finalizing` journal → 原子提交 DB v2（`file_id` 用目标当前 FileID）→ 清理 temp/backup → 写 `completed` journal。`--crash after-replace-before-db` 在 A 点 `abort`，`--crash after-db-before-cleanup` 在 B 点 `abort`。

### 实际 Windows 观测（2026-12-28，本机）

环境：Windows 11 10.0.26300 / AMD64，`rustc 1.101.0`、`cargo 1.101.0`（MSVC），debug 构建 `pm-writeback-probe.exe`（SHA-256 `C460603CFDDF6918A06E9CE75BE5CA24CD51B8E62BC5E7A20CAABD4BE0DC7DF8`）。手动运行完整日志：[`s2-03-probe-run.log`](../../docs/evidence/s2-03-probe-run.log)（全部夹具在 `D:\toolchains\cache\pm-s2-03-manual` 与 `E:\pm-s2-03-other-volume`，运行后已删除）。卷序列号：D: `0xC6A22763A2275769`，E: `0x06C03B6DC03B625B`。以下 FileID 为一次运行值，每次运行都会分配新值，但关系/码值可复现。

- **FILE_ID_INFO**：`identity` 对同一文件两次返回相同 `file_id_hex`、`volume_serial`（32 个 hex 字符 = 128 位；例如夹具 `04920500000002000000000000000000`）；`content_sha256` 与外部 `sha256("abc")` 一致。
- **正常 ReplaceFileW（run）**：原目标 FileID `08920500000002000000000000000000` → 替换文件/最终目标 FileID `0b920500000004000000000000000000`（与替换前 replacement 相同、与原目标不同）；backup 保留原 FileID 和原始字节；temp 路径被消耗；8 项 `checks` 全 true；DB `metadata_version=2`、`title="S2-03 New Title"`、`file_id` 为最终 FileID；清理后 temp/backup 不存在；再次 `recover` → `already_terminal`。
- **检查点 A（after-replace-before-db）**：子进程真实 `abort`（exit `0xC0000409`）；磁盘 journal=`replacing`、DB=`v1`、目标新内容/新 FileID、backup 原内容、temp 不存在。`recover` → `rolled_forward`（replacing→completed），DB 1→2，目标与 DB 内容/FileID 一致；再次 `recover` → `already_terminal`，DB 仍为 2。非终态 journal 时再次 `run` 被拒绝（exit 1，不覆盖）。
- **检查点 B（after-db-before-cleanup）**：子进程真实 `abort`；journal=`finalizing`、DB=`v2`（已新记录）、backup 仍在。`recover` → `completed_after_db_commit`（finalizing→completed），DB 2→2（不重复 +1，`db_changed=false`），backup/temp 清理；再次 `recover` → `already_terminal`。
- **回滚分支（人为改坏目标）**：检查点 A 后用未知字节原地覆盖目标（目标 FileID 仍是替换后的 FileID），备份仍是原始哈希；`recover` → `rolled_back_from_backup`（replacing→rolled_back），把 backup 移回目标并把原字节与**原 FileID** 还原（`20920500000002000000000000000000`），DB 仍为 v1；再次 `recover` → `already_terminal`。
- **recovery_failed 分支**：检查点 A + 未知目标 + 删除备份后 `recover` → exit 1、`action=recovery_failed`、journal 保持 `replacing`、DB v1 不变、文件保留（不清理）。
- **不覆盖改名**：`std::fs::rename(src, 已存在 dst)` 在本机**实际覆盖目标**（`destination_was_overwritten=true`，源消失，目标哈希变源哈希）→ 上传发布不得用它。`MoveFileExW(flags=0)` 对已存在目标失败 **183 ERROR_ALREADY_EXISTS**（HRESULT `0x800700B7`），源完好、目标不变；同卷 `incoming/upload_0001.part → library/final_track.flac` 成功（`moved_ok=true`，新 FileID `38920500000003000000000000000000`）；跨卷（D: 源 → E: 目标）失败 **17 ERROR_NOT_SAME_DEVICE**（HRESULT `0x80070011`），源完好、目标未出现。`std::fs::rename` 与 `MoveFileExW` 均在本机实测，不依赖文档推断。
- **ReplaceFileW 失败场景**（`replace-failure-tests --other-volume E:\pm-s2-03-other-volume`；每次失败后先快照再按上表恢复）：

| 场景 | ReplaceFileW 结果 | 调用后磁盘状态 | recover 动作 / 结果 |
| --- | --- | --- | --- |
| `missing_replacement` | 失败 2 `ERROR_FILE_NOT_FOUND` | 目标原始字节/原 FileID，temp 不存在 | `failed_original_intact`；DB v1，终态 `failed` |
| `locked_target`（目标只共享读） | 失败 32 `ERROR_SHARING_VIOLATION` | 目标原始字节/原 FileID，temp（新字节）仍在 | `failed_original_intact`；清理 temp，DB v1 |
| `locked_replacement` | 失败 32 `ERROR_SHARING_VIOLATION` | 目标原始字节/原 FileID，temp 仍在 | `failed_original_intact`；清理 temp，DB v1 |
| `readonly_target` | 失败 5 `ERROR_ACCESS_DENIED` | 目标原始字节/原 FileID，temp 仍在 | `failed_original_intact`；清理 temp，DB v1 |
| `existing_backup` | **成功**（先有备份文件也不报错，原目标内容写入 backup） | 目标新字节/新 FileID，backup 为原始内容，temp 被消耗 | `rolled_forward`；DB 1→2，终态 `completed` |
| `backup_on_other_volume`（backup 在 E:，目标/temp 在 D:） | 失败 **1175 ERROR_UNABLE_TO_REMOVE_REPLACED**（HRESULT `0x80070497`） | 目标原始字节/原 FileID；temp（新字节）仍在；E: 上没有创建 backup | `failed_original_intact`；清理 temp，DB v1，终态 `failed` |

- 本次 `observed_1175_1177_codes=[1175]`。**1176、1177 没有在此次运行中实际触发**；只有确定性映射（文档化状态 + 同一 `HASH_RECOVERY_RULE`）和 bin 单测 `replace_failure_mapping_covers_1175_1177` 覆盖，二者都不把错误码当作磁盘状态的证明。跨卷 backup 的 1175 是本机（Windows 11 26300/NTFS）实际观察；恢复决策本身不依赖 1175。
- `replace-failure-tests` 的跨卷 backup 场景会生成 `other_volume_backup.bak` 的路径但不会在另一卷创建它（失败后 `exists=false`）。本机观测与测试预期一致。
- 探针未实现 `.personal-music-incoming` 目录扫描排除：S2-03 只说明 temp/backup 用 `.tmp/.bak` 后缀（非音频扩展名），同卷改名夹具使用普通 `incoming/`；扫描排除是 S4 工作。

### 限制与未验证

- **fake DB 不是 SQLite/WAL**：`probe-library.db.json` 是单文件 JSON；无真实 schema、事务、并发读写、锁、迁移或回滚日志；DB“提交”只是原子替换该 JSON。生产需把 journal/版本递增与 SQLite 事务/幂等键结合（见下节 S4 结论）。
- **没有 lofty 写回、没有真实音频**：目标与替换内容是短文本载荷（文件名仅为 `.flac` 演示）；不验证标签/封面写入、音频校验、编码/解码、文件大小/时长、`lofty` 保存失败、写后回读、真实文件哈希。S4 的真实写回必须把本探针的“写 temp”换成真实元数据写入并复核。
- **失败分支多数是人工构造**：锁定/只读/已有备份/删除备份/篡改目标/手工改 DB 都是测试或手动夹具制造；真实世界中的杀毒软件干扰、磁盘满、ACL/权限、SMB/UNC、加密/压缩文件、网络驱动器、文件被占用等未覆盖。1176/1177 未实际触发；`redid_db_commit` 仅在测试中通过把 DB 改回旧版构造，真实两检查点不产生；“DB 已是新版本”与“未知 journal 状态”等安全分支由代码与新增集成测试覆盖（见最终证据），但正常崩溃路径不可达。
- **人工“原字节原地写回”不校验 FileID**：真实 `ReplaceFileW` 失败时目标未被替换，内容与 FileID 都保持原样；但若人为把原字节原地写回已被替换的目标，内容哈希会分类为 `original` 并触发 `failed_original_intact`，此时目标 FileID 可能仍是替换文件的 FileID，而 DB 仍是旧 FileID（`target_matches_db_identity=false`）。两个真实崩溃点不会产生该组合；集成测试 `original_target_after_checkpoint_a_fails_intact_and_cleans_up` 只断言内容哈希/DB/清理，没有断言这种人工场景的 FileID 一致。
- **非原子、非电源故障级**：`ReplaceFileW`、journal 与 DB 提交之间没有跨文件事务，只靠 journal 状态和内容哈希恢复；只验证了进程 `abort` 的两个检查点，没有真实断电/断网/蓝屏/写缓存丢失测试。写入使用 `sync_all`，但没有目录/卷级 fsync 或 NTFS 事务保证；`MoveFileExW(MOVEFILE_REPLACE_EXISTING)` 在 journal/DB 原子替换中的元数据持久性未在断电条件下验证。
- **跨卷限制**：`MoveFileExW(flags=0)` 跨卷返回 17，`ReplaceFileW` 的 backup 跨卷返回 1175（本机观察）；因此 staging/backup 必须与目标同卷。跨卷测试在缺第二卷时会跳过（`rename-tests` 输出 `skipped=true`；集成测试 `cross_volume_move...` 在无 `D:\toolchains\cache` / `PM_S2_03_OTHER_VOLUME` 时直接返回而不失败）；本机确有 D:/E: 两卷，跨卷场景实际执行。其它文件系统（exFAT/FAT32/ReFS/SMB）的 FILE_ID_INFO 与错误码未测。
- **硬编码观测**：集成测试对跨卷 backup 断言 `win32_code == 1175`（本机观察，注释已写明）；`std::fs::rename` 覆盖断言同样只代表本机 Windows/NTFS；另一 Windows 版本或文件系统可能不同，但恢复逻辑不以错误码判断结果。
- **探针本身非生产**：`run` 的夹具内容是内置常量、固定 `track_id`/版本 1→2、单文件；不支持多曲目、真实并发扫描、取消/重试；终态 journal 存在时再次 `run` 会重置探针自有文件；真实日志/指标/UI 集成、`.personal-music-incoming` 的扫描排除、真实上传去重/冲突体验均属 S4。
- **测试与 CI**：探针测试依赖 Windows API 与本地两卷（本机通过；无远端/CI 运行记录）。手动日志使用 debug 二进制，墙钟毫秒只用于显示，不是性能基线（`abort` 子进程约 2.9 s 是该机器 abort 处理开销）。未另派独立 QA（本轮由同一开发者完成收尾与自验）。
- 探针 JSON 报告包含本机绝对路径；这是探针报告，不是面向用户的应用日志。

### 为 S4（写回实现）提供的结论

1. **替换原语**：同卷目标用 `ReplaceFileW(target, temp, backup)`（flags 0）替换；替换后目标 FileID 变为替换文件 FileID，**不是原 FileID**，必须用 `GetFileInformationByHandleEx(FileIdInfo)` 读取替换后的 FILE_ID_INFO（卷序列号 + 128 位 `FileId.Identifier`）并写入 DB；backup 保留原目标字节与本机测试中的原 FileID。不要使用 `BY_HANDLE_FILE_INFORMATION` 的 32 位文件索引。
2. **发布/改名原语**：不要用 `std::fs::rename` 发布上传（本机会静默覆盖已存在目标）；用 `MoveFileExW(..., flags=0)`（不带 `MOVEFILE_REPLACE_EXISTING`、不带 `MOVEFILE_COPY_ALLOWED`），已存在目标时把 183/80 当作明确的“目标已存在/冲突”处理，不覆盖。staging 目录 `.personal-music-incoming` 必须与目标库同卷（否则 17）；`ReplaceFileW` 的 backup 也必须与目标同卷（跨卷 backup 实测 1175）。
3. **journal + 恢复**：在调用 `ReplaceFileW` 前把 `replacing` journal（原始/新哈希、原 FileID、路径、版本）原子落盘；替换成功后立刻记录 `final_identity`，再写 `finalizing`，再提交 DB，最后清理 backup/temp 并写 `completed`。启动/重试时按“journal 状态 + 目标/备份内容哈希”恢复，不按 ReplaceFileW 错误码；规则：written→前滚提交 DB 一次（用目标实时 FileID）；original→标记失败、清理（DB 不变）；unknown 且有原始 backup→恢复原始字节并记录其 FileID/状态；其它→保留全部文件并明确报 `recovery_failed` 供人工处理。确保 DB 版本/幂等键使“DB 已是新版本”时绝不重复 +1。
4. **清理时机**：只有 DB 确认新版本后才删除 backup/temp；检查点 B 证明 commit 后崩溃可由 `completed_after_db_commit` 只清理、不重复提交；检查点 A 证明替换后 DB 前崩溃可前滚。回滚恢复把原 backup 移回目标时，目标 FileID 回到原 FileID（本机观测），DB 若引用 FileID 需确认仍一致。
5. **失败处理**：`ReplaceFileW` 失败时保持 `replacing` journal 并让用户/恢复流程走同一恢复规则；`failed_original_intact` 的终态是 `failed`，不自动重试，也不要在失败后假报写回成功。1175–1177 仅作为诊断映射与日志提示（1175 文档状态：被替换文件无法删除而保留原名；1176/1177 见映射），不能代替哈希检查；若实际遇到 1176/1177，先记录实际磁盘状态，再按恢复表处理。
6. **S4-03 待补验证**：在真实曲库副本上验证 lofty 写回（temp 同卷、写后复核）、SQLite 事务与 journal/版本幂等、真实文件被占用/权限/磁盘满、网络盘与其它文件系统、断电级故障、`.personal-music-incoming` 的扫描排除与清理、真实用户曲库的回归与 UI 错误呈现。S2-03 的结论是“同卷 ReplaceFileW + MoveFileExW 不覆盖 + journal/hash 恢复在本机可行，ReplaceFileW 非原子且需完整处理失败与恢复”，不是真实写回已交付。

### 验证（本机 2026-12-28，最终 WIP 收尾）

- 工具链：`rustc 1.101.0` / `cargo 1.101.0`，MSVC；`CARGO_TARGET_DIR=D:\toolchains\cache\cargo-target-msvc`；`cargo fmt --check` 通过（0）；`cargo clippy --offline --all-targets -- -D warnings` 通过（0 warning）；`cargo test --offline` **102 passed**（lib 84 + main 0 + bin 4 + 集成 14 + doc 0；0 failed/0 ignored）。
- 本次收尾修复/补强（未弱化安全断言）：bin 的 `is_replace_failure_1175_1177` 把 `matches!(code, 1175 | 1176 | 1177)` 改为 `matches!(code, 1175..=1177)`（clippy `manual_range_patterns`，行为完全相同）；集成测试删除 3 行重复注释并新增 2 个安全优先分支测试（`already_new_db_with_written_target_rolls_forward_without_incrementing`、`already_new_db_with_original_target_is_recovery_failed_and_keeps_files`），使“DB 已是新版本”场景的恢复有直接测试。
- 手动运行 `pm-writeback-probe` 的完整记录（identity / run / 检查点 A、B / 回滚 / recovery_failed / rename-tests / replace-failure-tests）见 [`s2-03-probe-run.log`](../../docs/evidence/s2-03-probe-run.log)。
- 最终证据（起点提交、WIP 哈希、命令/计数/耗时、恢复分支表、限制、S4 建议）：[`2026-12-28-pc-s2-03-writeback.md`](../../docs/evidence/2026-12-28-pc-s2-03-writeback.md)。

## S2-01 APE/Opus 接入（FFmpeg sidecar，2026-12-28）

> 本节取代上文 S0-04 限制中“仅支持 MP3 / FLAC / WAV”的旧说明；历史 S0 日志保持原样。阶段一 sidecar 构建/合规材料见 [`2026-12-28-pc-s2-01-ffmpeg-sidecar.md`](../../docs/evidence/2026-12-28-pc-s2-01-ffmpeg-sidecar.md)，阶段二接入/测试/真实播放证据见 [`2026-12-28-pc-s2-01-ape-opus.md`](../../docs/evidence/2026-12-28-pc-s2-01-ape-opus.md)，2026-12-28 QA 修订（Ogg EOS/输出上限/pinned 校验/扫描扩展）见 [`2026-12-28-pc-s2-01-s2-04-fixes.md`](../../docs/evidence/2026-12-28-pc-s2-01-s2-04-fixes.md)。**未 git commit/push**。

### 范围与产物

- 新增 `src/sidecar.rs`（独立模块，`pub mod sidecar`）：sidecar 路径发现、ffprobe 元数据校验、ffmpeg `f32le` 流式解码、进程超时/清理、错误脱敏。没有新增 crate 依赖，`Cargo.toml`/`Cargo.lock` 未改。
- 新增 `src/hash.rs`（`pub mod hash`）：自包含流式 SHA-256（`Sha256::{new,update,finalize}`、`sha256`、`sha256_file -> io::Result<[u8;32]>`、`hex_encode`），64 KiB 分块读文件；FIPS/NIST 向量测试（空串、`abc`、448/896-bit 长串、100 万 `a`）及分块边界测试。不新增依赖。
- `src/decode.rs`：新增 `route_for_path` 与 `SymphoniaKind`；`decode_file` 签名不变（`&Path -> Result<DecodedTrack>`），内部按扩展名路由并校验容器；`lib.rs` 增加 `sidecar` 模块；`cli.rs` 帮助文字提及 APE/Opus/Ogg sidecar 与 `PM_FFMPEG_SIDECAR`。FRB 契约、`apps/pc` 未改。
- 夹具/脚本：`fixtures/audio/` 新增 `tone_44100_stereo.ape`、`tone_48000_stereo.ape`、`tone_48000_stereo.opus`（合成 1.5 s 440 Hz，哈希见 `fixtures/audio/manifest.json` 与证据）；`scripts/gen-audio-fixtures.ps1` 扩展 APE（MAC.exe `-c2000`）与 Opus（dev ffmpeg libopus 96k + `+bitexact`）；`fixtures/audio/README.md` 同步。
- sidecar 二进制（S2-01 阶段一构建，未随包分发）：`D:\toolchains\ffmpeg-sidecar\bin\ffmpeg.exe` SHA-256 `88fae6ab…d52d52ee`、`ffprobe.exe` SHA-256 `263767a3…26a1d`（完整值见 manifest 与阶段一证据），FFmpeg 9.1 LGPL-only 静态构建，启用 demuxer `ape,ogg`、decoder `ape,opus`、协议 `file,pipe`。
- 打包/探测（QA P2-3）：`sidecar.rs` 内置 pinned SHA-256 常量（`PINNED_FFMPEG_SHA256`/`PINNED_FFPROBE_SHA256`，完整 64 位 hex 见代码），对 exe 同目录或 `ffmpeg/` 子目录的 bundled pair **首次发现时校验两个二进制**，结果用 `OnceLock` 进程级缓存（线程安全）；不匹配/不可读 → `FFmpeg sidecar verification failed: ...`，不回退 PATH、不回退另一布局、不执行。`scripts/pc-build.ps1` 在 `flutter build windows` 成功后调用 `scripts/copy-pc-sidecar.ps1`，把 `ffmpeg.exe`/`ffprobe.exe`/`manifest.json`/`SHA256SUMS.txt` 复制到 `apps/pc/build/windows/x64/runner/<Debug|Release>/ffmpeg/`（校验 pinned 哈希与 manifest 一致；env 未设置/源缺失/哈希不符均明确失败）。

### 路由表（扩展名大小写不敏感；不互相回退）

| 扩展名 | 解码器 | 容器/编解码校验 |
| --- | --- | --- |
| `.mp3` | Symphonia | 探测前要求文件开头是 `ID3` 标签或结构有效的 MPEG 帧头；探测后 `FormatInfo.short_name` 必须为 `mp3` |
| `.flac` | Symphonia | `FormatInfo.short_name` 必须为 `flac` |
| `.wav` | Symphonia | `FormatInfo.short_name` 必须为 `wave` |
| `.ape` | FFmpeg sidecar | ffprobe `format_name` 必须含 `ape`、`codec_name` 为 `ape` |
| `.opus`、`.ogg` | FFmpeg sidecar | ffprobe `format_name` 必须含 `ogg`、`codec_name` 为 `opus`（本 sidecar 仅解 Ogg Opus；Ogg Vorbis 不支持） |
| 其他/无扩展名 | 明确 unsupported 错误 | 不再交给 Symphonia 内容嗅探，也不走 sidecar |

- 不因 Symphonia 失败而回退 sidecar，反之亦然；容器与扩展不符时给明确错误（含文件名、检测到的容器/编解码与期望值，不含目录）。Symphonia 的 MP3 探测会扫描任意数据里的同步字（实测 APE 字节放进 `.mp3/.flac/.wav` 会被误判为 MP3），因此本轮增加前缀/容器校验，而不仅是按扩展名选解码器。
- `.ogg` 路由到 sidecar 是因为本次 sidecar 构建启用 `ape,ogg` demuxer 与 `ape,opus` decoder；若未来 sidecar 不含 ogg demuxer，会在 ffprobe 阶段得到明确错误。

### Sidecar 查找顺序、pinned 校验与打包

1. `PM_FFMPEG_SIDECAR`（**仅开发/测试覆盖**）：一旦设置即权威（无效即报错，不静默回退）。可为含 `ffmpeg.exe` 的目录，或 `ffmpeg.exe`/`ffmpeg` 的文件路径（带/不带 `.exe` 均可）；`ffprobe` 取同目录的 `ffprobe.exe`（或 `ffprobe`）。**此路径跳过 pinned SHA-256 校验**（为了用 D: 构建产物/临时副本调试）；产品环境与安装器不得设置该变量，S5 需在发布检查中确认未设置。开发机 `scripts/env.ps1` 在变量未设置时默认填 `PM_FFMPEG_SIDECAR=D:\toolchains\ffmpeg-sidecar\bin`（已有值不覆盖）；验证缺 sidecar 或 bundled 校验分支时需先 `Remove-Item Env:PM_FFMPEG_SIDECAR`。
2. `<exe_dir>/ffmpeg.exe`（bundled，应用同目录）。
3. `<exe_dir>/ffmpeg/ffmpeg.exe`（bundled 产品布局；`scripts/pc-build.ps1` 默认复制到这里）。
- **pinned 校验（2/3）**：首次发现 bundled pair 时对 `ffmpeg.exe`、`ffprobe.exe` 流式计算 SHA-256，必须分别等于 `PINNED_FFMPEG_SHA256` / `PINNED_FFPROBE_SHA256`（S2-01 构建值：`88fae6abc7d4fe1d71b7c263ccc2bfadcdc2c9ba2b0ec2cb0a6f3c26d52d52ee` / `263767a37bed72b1706fd6f74eeae5c0919374d116342c96335ec81e8f826a1d`）。结果用 `OnceLock` 缓存（线程安全、进程内只算一次）；不一致/读失败返回 `FFmpeg sidecar verification failed: ...`（只含文件名与哈希，不含目录），**不执行**、不回退 PATH、不回退另一布局。若将来重建 sidecar，必须同步更新 Rust 常量与 `scripts/copy-pc-sidecar.ps1` 的 pinned 值并重跑测试。
- 无需 `ffprobe.exe` 的版本/设备探测以外的 PATH 查找：从不调用系统 `ffmpeg`/`ffprobe`。
- 找不到时错误形如 `FFmpeg sidecar not found: ffmpeg.exe and ffprobe.exe were not found; set PM_FFMPEG_SIDECAR ...`（含 “FFmpeg sidecar” 与文件名，不含任何用户目录）；ffprobe 缺失也有独立明确错误。
- **打包**：`scripts/pc-build.ps1` 在构建成功后调用 `scripts/copy-pc-sidecar.ps1`：需要先设置 `PM_FFMPEG_SIDECAR`（指向 sidecar 根目录如 `D:\toolchains\ffmpeg-sidecar` 或其 `bin` 目录）；脚本先校验源二进制 SHA-256 是否等于 pinned 值、是否与 `manifest.json` 一致，再复制 `ffmpeg.exe`、`ffprobe.exe`、`manifest.json`、`SHA256SUMS.txt` 到 `apps/pc/build/windows/x64/runner/<Debug|Release>/ffmpeg/`。env 未设置/源缺失/哈希不符均明确失败（不静默跳过）；默认行为不提供跳过开关。**本轮未跑 flutter build**，仅用临时目标目录验证复制函数；最终安装包与 S5 由 lead/S5 处理。
- **分发状态**：`ffmpeg.exe`/`ffprobe.exe` 仍未进入真实安装器、签名/发布包或关于页；开发用 `D:\toolchains\ffmpeg-dev`（GPL dev ffmpeg）与 `MAC.exe` 只用于夹具编码，绝不随包。S5 安装器必须携带 `ffmpeg/` 下四个文件与阶段一归档的 LGPL 源码/可重链接/compliance 材料（`D:\toolchains\ffmpeg-sidecar` 的 compliance 目录），并做法律/对外提供审核。

### 解码协议与校验

- ffprobe：`ffprobe.exe -v error -select_streams a:0 -show_entries stream=sample_rate,channels,codec_name:format=duration,format_name -of json <file>`。按退出码 `success()` 判断（FFmpeg 错误码不是固定 1，不硬编码）；解析失败/无音频流/采样率或声道非正整数或越界/时长非正有限值/容器或 codec 与扩展不符时均给明确错误。上限：采样率 ≤ 1,536,000 Hz、声道 ≤ 64（防御性校验）。
- **Ogg 容器完整性预校验（`.opus`/`.ogg`，在 ffprobe 之前）**：逐页解析 Ogg page——`OggS` capture、版本 0、header_type 位（BOS `0x02`/EOS `0x04`/continued `0x01`，保留位必须为 0）、granule（-1 或无包完成；其余不得小于 -1 且同流非递减）、serial、sequence、255 段表与页体。文件必须由完整页组成到 EOF（任何尾部残留/半页/捕获丢失报错）；每个 logical stream 首页必须是 BOS+sequence 0、后续 sequence 递增且不得在 EOS 后出现、continuation 与上一页 lacing 末尾 255 一致；EOF 时**所有流都带 EOS**，且**最后一个完整页必须带 EOS**（EOS 页必须有非负 granule）。支持多路复用（不同 serial 交错）与链式（前一流 EOS 后新 serial BOS）以及跨页包；同 serial 在 EOS 后复用会被拒绝。任何失败 → `FFmpeg sidecar refused an incomplete or corrupt Ogg container (...)`，不启动 ffprobe/ffmpeg，也不落成“较短的合法音频”。夹具有 4 页（最后页 offset 15,128，EOS，granule 72,312）；尾裁 1/100/5,000 字节、截掉整页、追加任意字节都会被拒绝。**EOF 后的额外标签/垃圾字节同样视为不完整**（严格边界，README 下方限制已披露）。
- ffmpeg：`ffmpeg.exe -nostdin -hide_banner -v error -xerror -i <file> -map 0:a:0 -vn -sn -dn -f f32le -acodec pcm_f32le -ac <channels> -ar <sample_rate> pipe:1`。`-ac/-ar` 使用 ffprobe 的源声道/采样率，不做应用级重采样；stdin 为 null、stdout 管道读取、stderr 独立线程有界读取（最多 8 KiB，仅用于判断是否为空，不写入错误信息或日志）。
- 必须按 `status.success()` 判失败；stderr 非空或 `-xerror` 非零退出都视为解码失败（阶段一实测截断 APE 默认会 exit 0 并输出部分 PCM，`-xerror` 后非零）。stdout 流式转为小端 `f32` 交错样本；尾部不足一帧（`4 × channels` 字节）的残留直接报错拒绝；零帧也报错。
- 完整性：解码后帧数/时长与 ffprobe `format.duration` 比较，容差 APE=0.05 s、Ogg Opus=0.25 s（Opus 容器时长含 pre-skip/尾部 padding：夹具 ffprobe=1.5065 s，实际 PCM=72000 帧=1.500 s）。超出容差报 “refusing truncated or inconsistent audio”。
- **输出/内存上限（解码前预检 + 流式 kill）**：`MAX_DECODED_BYTES = 1,073,741,824`（1 GiB 解码 PCM，即 268,435,456 个 f32）。ffprobe 返回后先校验 duration 为正有限数、rate ∈ 1..=1,536,000、channels ∈ 1..=64；按 `ceil(duration × rate) × channels × 4` 计算期望字节，> 1 GiB 立即报 `FFmpeg sidecar decode limit: ... MAX_DECODED_BYTES=...; refusing to start the decoder`（不启动 ffmpeg）。否则读取上限 = `min((duration + 1.5 s) × rate × channels × 4, 1 GiB)`（1.5 s 为流式 grace；解码后的时长校验仍用 APE 0.05 s / Ogg 0.25 s 的较紧容差）。stdout 读取线程按读取总字节累计，一旦超过上限立即返回 `FFmpeg sidecar output exceeded the decode limit: ...`；主线程收到 stdout 线程失败事件后**立即 kill 子进程并 wait**，回收 stderr/所有读取线程后报错（不等待超时）。`Vec<f32>` 按读取上限 `try_reserve_exact` 预分配，容量不会越界增长（最大 1 GiB；分配失败报 OutOfMemory 并走同一清理路径）。正常 1.5 s 夹具的预算：APE 44.1k 期望 529,200 B / 上限 1,058,400 B；Opus 48k 期望 578,496 B / 上限 1,154,496 B。
- 进程：Windows `CREATE_NO_WINDOW`（`CommandExt::creation_flags`）；ffprobe 超时 30 s、ffmpeg 解码超时 300 s（覆盖整文件全解码；超时会 kill+wait 并回收读取线程）；stdout/stderr 后台线程防管道死锁，stdout 读错误/上限触发时先 kill+wait 再回收 stderr 线程，不留下僵尸或挂起读线程；错误只含输入文件名、安全原因与经净化（只允许 ASCII 字母数字与 `_ - , .`，截断 32 字符）的 ffprobe 容器/codec 名，绝不原样输出 stderr 或完整路径。
- 返回 `DecodedTrack { sample_rate, channels, samples: Arc<[f32]>, skipped_packets: 0, decode_ms }`；`decode_ms` 包含 sidecar 解析、ffprobe、ffmpeg 启动与解码的墙钟时间。整曲解码进内存（与 Symphonia 路径相同），暂不支持流式播放/边解边播。
- seek：当前引擎/CLI 的 seek 仍是对内存 PCM 的帧索引跳转，不重启 sidecar；阶段一独立验证了 sidecar `-ss` 输入 seek 与连续解码切片一致，但 Rust 生产接入没有使用 `-ss`（因为 `decode_file` 一次性全解码）。这是已知限制，不是本轮的流式 seek。

### 测试与真实播放结果（本机，2026-12-28）

- 工具链：`rustc 1.101.0`/`cargo 1.101.0`，MSVC，`CARGO_TARGET_DIR=D:\toolchains\cache\cargo-target-msvc`，加载 `scripts/env.ps1`。
- `cargo fmt --all -- --check`：退出 0；`cargo clippy --offline --all-targets -- -D warnings`：退出 0（0 warning）；`cargo check --offline --all-targets`：退出 0。
- `cargo test --offline`（不设置 `PM_FFMPEG_SIDECAR`，QA 修订后）：**lib 110 passed / 0 failed / 5 ignored**；bin 4 passed；集成 14 passed；doc 0。共 **128 passed + 5 ignored**（阶段二时为 115 + 4）。lib 较阶段二净增 13 个常跑用例（97→110）：`hash.rs` 3（NIST 向量/分块/百万 `a`/文件流式）、`sidecar.rs` 净增 9（替换 1 个旧布局用例后新增 10：bundled 校验/不回退、env 覆盖跳过校验、pinned 常量、校验 helper 篡改、f32 预算停止、decode 预算与 1 GiB 上限、3 个 Ogg page walk 用例、stdout 超限快速 kill）、`metadata.rs` 1（lofty 读 APE/Opus 夹具属性）。ignored 4→5（新增真实二进制 pinned 校验与篡改副本用例）。
- 5 个 `#[ignore]` 测试（每个 reason 写明需要 sidecar）实际执行命令：`$env:PM_FFMPEG_SIDECAR='D:\toolchains\ffmpeg-sidecar\bin'; cargo test --offline -- --ignored` → **5 passed / 0 failed**（lib；`real_sidecar_decodes_ape_fixtures`、`real_sidecar_decodes_opus_fixture_with_delay_tolerance`、`real_sidecar_decodes_ogg_and_uppercase_extensions`、`corrupt_truncated_and_mislabeled_files_report_safe_errors`、`pinned_verification_accepts_the_real_sidecar_and_rejects_tampered_copies`）。无 sidecar 的 CI 中这些会显示为 ignored，不会静默跳过；坏样本与扩展解码用例开头显式 `SidecarPaths::discover()`，缺 sidecar 时直接以 “requires a discoverable FFmpeg sidecar” 失败，不再假通过。
- 路由/错误常跑测试覆盖：大写混合扩展名（ape/opus/ogg/mp3/flac/wav）、未知/缺扩展名明确 unsupported、APE 字节改成 `.mp3`/`.bin` 不走 sidecar、Symphonia 容器与扩展不符（FLAC↔WAV/MP3）、`PM_FFMPEG_SIDECAR` 目录/文件/无扩展 `.exe` 形式、覆盖优先于 exe 目录且无效覆盖不回退、bundled exe 同目录/`ffmpeg/` 子目录布局（注入校验器测试查找顺序、首个 pair 校验失败即停不回落下一布局、首布局缺 ffprobe 时落到子目录）、env 覆盖不触发校验、缺 sidecar/缺 ffprobe 错误不含目录、ffprobe 元数据非法/容器与 codec 不符；`hash` NIST/分块/百万 `a`；`sidecar` Ogg fixture 4 页完整通过与尾裁 1/100/5000、整页缺失、尾部残留、capture/version/header_type/sequence/serial/granule/EOS 位损坏、多路复用/链式/跨页 continuation/各错误分支；预算计算（正常、接近上限、超 1 GiB、NaN/Inf/0/负/1e300、非法采样率/声道、极短时长）、f32 流式 29 字节边界与无限流提前停止、`Vec` 预分配上限、子进程超时 kill（ping，150 ms）与 stdout 超限时提前 kill（ping 60 s 被立即终止，<10 s）。
- 真实 sidecar 测试覆盖：`tone_44100_stereo.ape`（66150 帧，1500.0 ms）、`tone_48000_stereo.ape`（72000 帧，1500.0 ms）、`tone_48000_stereo.opus`（72000 帧，1500.0 ms，±100 ms 断言）、把 Opus 字节复制为 `.ogg`/`.OGG`/`.OPUS` 与 APE 复制为 `.APE` 的大写扩展真实解码；垃圾 APE/Opus、50% 截断 APE/Opus、**Opus 尾裁 1/100/5000 字节、截掉含 EOS 的最后整页（15,128 字节处）、FLAC 改名 `.ape/.ogg/.opus`、APE 改名 `.ogg/.opus`** 均失败，错误含文件名与 “FFmpeg sidecar”，不含临时目录、不含原始 stderr 文本（`Invalid data found`/`Error opening input`/`[in#0`）；Ogg 截断断言匹配 `truncated`/`EOS`/`missing OggS capture`。新增忽略用例验证真实 `D:` 二进制 SHA-256 等于 pinned 值、无 env 的 bundled 发现走 pinned 校验成功、把 ffmpeg 或 ffprobe 临时副本末字节翻转后 `verify_sidecar_pair` 以 “FFmpeg sidecar verification failed” 拒绝且错误不含临时目录。
- 元数据（lofty 0.26）：`metadata.rs` 新增测试读仓库 APE/Opus 夹具——`tone_44100_stereo.ape`：`sample_rate=44100`、`channels=2`、`bit_depth=16`、`duration_ms≈1500`、无标签/封面；`tone_48000_stereo.opus`：`sample_rate=48000`、`channels=2`、`bit_depth=None`（有损）、`duration_ms≈1500`、无标签/封面。两者 `read_track_metadata` 均成功，扫描可入库；`LibraryStore` 的 Dart 扫描测试使用假 reader，不依赖 Rust。
- CLI 真实输出（`PM_FFMPEG_SIDECAR=D:\toolchains\ffmpeg-sidecar\bin`，`--gain 0.05`，已确认默认 WASAPI 共享端点 `扬声器 (USBAudio2.0)`、f32/48 kHz 混音；无回环/人耳测量）：
  - `pm-audio probe tone_44100_stereo.ape tone_48000_stereo.ape tone_48000_stereo.opus tone_44100_stereo.wav` → 4 个 `ok:true`，采样率/声道/帧数/时长/峰值正确（APE 44.1/48 peak 0.8；Opus peak 0.8066；WAV 基线不变）。
  - `pm-audio play tone_44100_stereo.ape --scripted --gain 0.05 --seconds 5` → exit 0，`queue_end`，`frames_rendered_session=44254`，`final_position_ms=1500.0`，`script_completed=true`，pause→seek 33075 帧（750.0 ms）→resume 成功且 `paused_frames_delta=0`，`stream_errors=0`、`clipped_samples=0`，1 次开流。
  - `pm-audio play tone_48000_stereo.opus --scripted --gain 0.05 --seconds 5` → exit 0，`queue_end`，`frames_rendered_session=48096`，`final_position_ms=1500.0`，seek 36000 帧（750.0 ms）成功，`seek_position_ok=true`，`stream_errors=0`、`clipped_samples=0`，48 kHz 直接以 f32 开流。
  - `pm-audio play tone_44100_stereo.ape tone_48000_stereo.opus --gain 0.05 --seconds 8` → exit 0，`queue_end`，`tracks_decoded=2`，2 次开流、1 次重建（44.1→48 kHz，gap 7.651 ms），`frames_rendered_session=138150`，`stream_errors=0`、`decode_failures=0`、`clipped_samples=0`，第二首 48 kHz 播完。
  - 未设置 `PM_FFMPEG_SIDECAR` 时 `pm-audio probe tone_44100_stereo.ape` → exit 1，错误为 `tone_44100_stereo.ape: FFmpeg sidecar not found: ffmpeg.exe and ffprobe.exe were not found; ... set PM_FFMPEG_SIDECAR ...`，不含目录；`PM_FFMPEG_SIDECAR=...\bin\ffmpeg.exe`（文件路径形式）时 Opus probe 成功 exit 0。
  - 完整命令/原始输出摘要与夹具哈希见 [`2026-12-28-pc-s2-01-ape-opus.md`](../../docs/evidence/2026-12-28-pc-s2-01-ape-opus.md)。

### 限制与未验证（如实）

- **整曲解码进内存 + 1 GiB 硬上限**：APE/Opus 与既有 Symphonia 路径一样一次性解出全部 `f32` 交错样本（1.5 s 夹具约 0.5–0.6 MB），未做流式播放/边解边播；本轮只给 sidecar 路径加了上限（Symphonia 路径未加）。`MAX_DECODED_BYTES=1 GiB`（`MAX_DECODED_BYTES` 常量，错误文案明示）对应 44.1 kHz/2ch 约 50.7 分钟、48 kHz/2ch 约 46.6 分钟；超过按终止性错误拒绝（ffprobe 声明时长在解码前拒绝，输出超过声明时长+1.5 s 在读取线程中 kill）。解码期间 `Vec<f32>` 按上限预分配且不越界增长，但进程内存仍约为整曲 PCM（近上限曲目可达 ~1 GiB）；未做分块/内存映射/低内存降级。超过上限的长曲会报错不可播，属已披露产品限制。未在 Rust 接入里实测长于 1.5 s 的真实曲目（阶段一用 8 s 夹具验证过 sidecar 进程；长曲/超限只由单测预算与无限流 helper 覆盖，未用真实长 ffmpeg 输出触发 kill）。
- **Opus 特性**：只测了 48 kHz 双声道 96k 的 1.5 s 夹具；Opus 容器时长总是含 pre-skip/尾部 padding（1.5065 s vs 解码 1.500 s），跨容器/其它编码器/短于容差的片段未测；如果实际 Opus 的容器时长偏差超过 0.25 s，会按截断/不一致拒绝。
- **仅支持 APE、Opus（含 .ogg 容器内的 Opus）**：Ogg Vorbis、WAV/MP3/FLAC through sidecar、MKA/WebM/MP4 里的 Opus 都不支持；这些路径会由 Ogg 容器校验/ffprobe/容器校验给出明确错误（单元测试覆盖了 codec/容器不符，Ogg Vorbis 真实文件未作为夹具测试）。`.ogg` 没有独立夹具，用 Opus 夹具复制验证。`pc_core` 曲库扫描只接受 `.mp3/.flac/.wav/.ape/.opus`，**不接受 `.ogg`**（避免 Ogg Vorbis 入库后不可播）；Rust `decode_file` 仍支持 `.ogg` 路由（仅 Ogg Opus）。
- **Ogg 严格性**：Ogg 校验要求文件完全由完整页组成到 EOF 且末页 EOS（所有流都结束）；EOS 后追加的标签/垃圾字节（如某些工具追加的 ID3v1）会被判为不完整而拒绝；多路复用/链式流与跨页包已支持，但同一 serial 在 EOS 后复用会被拒绝；不检查页 CRC（完整性由 ffprobe/ffmpeg 解码与最终时长校验补足）。真实世界带尾部标签的 Ogg 文件未做兼容性测试。
- **pinned 校验与 env 覆盖**：SHA-256 只在 bundled 路径（exe 同目录或 `ffmpeg/` 子目录）强制，`PM_FFMPEG_SIDECAR` 覆盖按设计跳过（开发/测试）；若生产环境被设置该变量即可绕过校验，需由安装器/启动环境保证不设置。pinned 值依赖当前 S2-01 构建；重建 sidecar 后需同步 Rust 常量与 `scripts/copy-pc-sidecar.ps1`，否则会被拒绝。未做数字签名验证或 `manifest.json` 版本字段运行时校验（仅构建脚本校验哈希与 manifest 一致）；哈希校验仅覆盖两个 exe，不校验运行时的其他 sidecar 文件。
- **Symphonia 前置校验的取舍**：`.mp3` 现在要求文件以 ID3v2 标签或合法 MPEG 帧头开始（不接受前导垃圾字节后再扫描，哪怕 Symphonia 以前可能扫描到）；`.flac`/`.wav` 以 Symphonia `FormatInfo.short_name` 校验容器（`flac`/`wave`）。这修复了实测中 APE 字节被 MP3 探测误识别并解成噪声的问题，但极少数带非标准前导数据的 MP3 可能被拒绝；真实曲库的边界样本未测。
- **两个子进程 + 固定超时**：每次 `decode_file` 先 ffprobe 再 ffmpeg，切换曲目/整曲解码都会各起一次；30 s / 300 s 是硬墙钟上限（极大文件/极慢磁盘可能超过 300 s 而被判超时失败），并发解码会并发起多组子进程；未做 sidecar 进程常驻/池化。超时单测用一个 150 ms 的 `ping` 子进程验证 kill/回收，stdout 超限路径用 60 s 的 `ping` 验证 <10 s 内 kill/join；均未对真实 ffmpeg 触发 300 s 超时或真实超限输出。
- **错误分类是字符串消息**：当前 `decode_file` 仍返回 `anyhow::Error` 文本（如 “not a valid ... / does not match ... / could not decode ...”），未引入稳定错误码枚举；阶段一建议的 `SidecarUnavailable/UnsupportedOrCorruptFormat/DecodeFailed/...` 分类未在 Rust API 中落地，上层如需稳定分类需后续在 `decode.rs`/FRB 增加错误码（不在本任务范围）。
- **真实设备验证范围**：只验证了默认 WASAPI 共享端点上的 APE 44.1 kHz 与 Opus 48 kHz 单曲 scripted 播放/seek，以及 APE→Opus 跨采样率切歌；未物理拔插/切换设备，未在多个端点验证，未做声学回环或人耳听音；`gain=0.05` 仅用于控制音量。seek 是内存跳转，不是 sidecar `-ss` 重启解码。
- **平台/路径**：仅在 Windows 11 x64 + 本机 sidecar 9.1 上运行；Rust 夹具路径含中文（仓库根路径），验证了 ffmpeg/ffprobe 宽字符参数可处理，但未在 Rust 集成测试中单独覆盖空格/UNC/长路径（阶段一 Python 覆盖了中文+空格路径）。`cfg(not(windows))` 未编译/测试（`CREATE_NO_WINDOW` 仅 Windows 生效；其余代码是 std）。
- **S5 分发/合规仍未完成**：`pc-build.ps1` 现在会把 `ffmpeg.exe`/`ffprobe.exe`/`manifest.json`/`SHA256SUMS.txt` 复制到构建输出 `ffmpeg/`，Rust 首次发现时校验 pinned SHA-256；但**尚未**构建/签名真实安装器、尚未在安装后的机器上验证 bundled 播放、未更新安装器/关于页/第三方声明、未在运行时校验 manifest 版本/清单；对外分发 LGPL 源码/可重链接材料、SBOM/声明接入与法律审核仍属 S5。S5 安装器必须携带 sidecar 四文件与阶段一归档的 compliance 材料（`D:\toolchains\ffmpeg-sidecar\compliance`）。开发用 `D:\toolchains\ffmpeg-dev`（GPL）与 `MAC.exe` 未随包、也不能随包。

## PC9-B Rust 文件原语与上传内容探测（2026-12-28）

> PC9-B 的 Rust 侧交付：`src/fs_ops.rs`（Windows 文件/身份原语）与 `src/upload_probe.rs`（上传内容嗅探）。**不含 FRB、`apps/pc`、`services/pc_core` 或 SQLite/HTTP/上传状态机**（这些属后续任务）。证据与未验证项见 [2026-12-28-pc9-b-rust-ops.md](../../docs/evidence/2026-12-28-pc9-b-rust-ops.md)。未 git commit/push。

### 范围、文件与依赖改动

- 新增 `src/fs_ops.rs`：`FILE_ID_INFO` 128 位身份、目录探测、可用空间、已知音乐目录、`MoveFileExW(flags=0)` 不覆盖改名、`ReplaceFileW`+备份、回滚用 `MoveFileExW(MOVEFILE_REPLACE_EXISTING)` 薄封装；同时提供 `same_volume`。错误仅含 OS 码/HRESULT 与 base name，不含目录。
- 新增 `src/upload_probe.rs`：`inspect_upload(&Path)` 对上传候选做内容嗅探、扩展名强校验、容器轻量完整性检查和 lofty 标签/音频属性解析。
- `src/lib.rs` 注册 `pub mod fs_ops;`、`pub mod upload_probe;`。
- `src/decode.rs` 仅把 `looks_like_mp3` 从私有改为 `pub(crate)`；`src/sidecar.rs` 仅把 `validate_ogg_container` 改为 `pub(crate)`；**行为未改**。
- `Cargo.toml` 的 `windows` 依赖新增 `Win32_UI_Shell` feature（`SHGetKnownFolderPath(FOLDERID_Music)` + `CoTaskMemFree`）；无新 crate，`Cargo.lock` 未改，`hash.rs` 未改。
- 不修改 `apps/pc`、`services/pc_core`、`scripts`、开发文档；未触碰真实曲库；测试临时目录在 D:（跨卷目标在 E:）并在结束后清理。

### `fs_ops` 公共 API

```rust
pub const VOLUME_SERIAL_HEX_LEN: usize = 16;
pub const FILE_ID_HEX_LEN: usize = 32;

pub enum FsErrorKind { NotFound, PermissionDenied, SharingViolation, AlreadyExists, CrossVolume, NotDirectory, InvalidInput, UnsupportedPlatform, Other }
pub struct FsError { pub kind: FsErrorKind, pub win32_code: Option<u32>, pub hresult: Option<String>, pub message: String }

pub struct FileIdentity { pub volume_serial: u64, pub volume_serial_hex: String, pub file_id_hex: String }
pub struct DirProbe { pub canonical_path: String, pub drive_kind: String, pub free_bytes: u64, pub is_reparse_point: bool }
pub enum MoveNoReplaceOutcome { Moved, AlreadyExists, CrossVolume, Denied, Failed { win32_code: u32 } }
pub struct ReplaceOutcome { pub succeeded: bool, pub win32_code: Option<u32>, pub hresult: Option<String> }

pub fn file_identity(path: &Path) -> Result<FileIdentity, FsError>;
pub fn same_volume(left: &Path, right: &Path) -> Result<bool, FsError>;
pub fn probe_directory(path: &Path) -> Result<DirProbe, FsError>;
pub fn free_bytes(path: &Path) -> Result<u64, FsError>;
pub fn known_music_directory() -> Option<String>;
pub fn move_no_replace(src: &Path, dst: &Path) -> Result<MoveNoReplaceOutcome, FsError>;
pub fn replace_file_with_backup(target: &Path, replacement: &Path, backup: &Path) -> Result<ReplaceOutcome, FsError>;
pub fn move_replace_validated(backup: &Path, target: &Path) -> Result<(), FsError>;
```

- `file_identity`：`GetFileInformationByHandleEx(FileIdInfo)` 读取 `FILE_ID_INFO`（卷序列号 u64 + 128 位 `FileId.Identifier`），从未使用 `BY_HANDLE_FILE_INFORMATION`。支持文件与目录（`FILE_FLAG_BACKUP_SEMANTICS`）。`file_id_hex` 为原始 16 字节的 32 位小写 hex；`volume_serial_hex` 为 16 位小写 hex（**不带** `0x`，与 S2-03 探针输出的 `0x…` 显示格式仅差前缀/大小写）；比较时按大小写不敏感处理。缺失/无权限/文件系统不提供该信息时返回 `FsError`；非 Windows 返回 `UnsupportedPlatform`。
- 错误：`FsError.message` 形如 `file_identity 'song.flac' failed (win32 5 ERROR_ACCESS_DENIED)`，只含操作、base name、Win32 码；不拼接目录。`hresult` 为 API 返回的 HRESULT，或由 Win32 码合成的 `0x8007xxxx`。`Display` 输出即 `message`。
- `probe_directory`：`GetFileAttributesW`（目录/重解析点）、`std::fs::canonicalize`、`GetDriveTypeW`、`GetDiskFreeSpaceExW`。`canonical_path` 输出去掉 `\\?\` 的普通绝对路径（`\\?\UNC\server\share` → `\\server\share`）；**保留** `\\?\Volume{GUID}` 等去掉前缀会非法的 verbatim 路径。`drive_kind` ∈ `fixed|removable|remote|ramdisk|cdrom|unknown`。`free_bytes` 是调用者可用字节（quota-aware）。`is_reparse_point` 只看**输入路径自身**的属性，不检查祖先；canonical/卷类型按解析后的目标计算。非目录返回 `NotDirectory`（win32 267）；缺失/无权限返回结构化的 2/3/5 等。长路径（>MAX_PATH）未单独处理/验证，Win32 调用使用调用方传入的路径。
- `free_bytes`：要求路径存在（文件或目录均可），否则明确返回 `NotFound`/权限错误；返回该卷对调用者可用字节。
- `known_music_directory`：先 `SHGetKnownFolderPath(FOLDERID_Music, KF_FLAG_DEFAULT, None)`（用 `CoTaskMemFree` 释放）；失败则回退 `%USERPROFILE%\Music`；都不可用或非 Windows 返回 `None`。不创建目录、不检查存在。实测本机返回 `C:\Users\<user>\Music` 并与 shell 已知文件夹一致（无需显式 `CoInitializeEx`；本模块未调用 COM 初始化）。
- `move_no_replace`：`MoveFileExW(src, dst, flags = 0)`，**不带** `MOVEFILE_REPLACE_EXISTING`、不带 `MOVEFILE_COPY_ALLOWED`。Win32 失败全部作为 `Ok(MoveNoReplaceOutcome)`：183/80 → `AlreadyExists`，17 → `CrossVolume`，5/19/32/33 → `Denied`，其它 → `Failed{win32_code}`；`Err` 只用于路径含 NUL 等被拒输入和非 Windows。不覆盖、不删源、不跨卷复制；缺失源为 `Failed{win32_code: 2|3}`。`same_volume(src, dst_parent)` 可用卷序列号做前置同卷检查（可选，本原语自身不预检）。
- `replace_file_with_backup`：`ReplaceFileW(target, replacement, backup, flags = 0, None, None)`，总是带 backup；若 backup 已存在会被旧目标覆盖（S2-03 已实测）。成功/失败都以 `Ok(ReplaceOutcome)` 返回（`succeeded`、`win32_code`、`hresult`）；`Err` 只用于被拒输入/非 Windows。**`ReplaceFileW` 不保证原子**：成功也可能目标异常、失败也可能已替换；调用方必须重新读目标的 SHA-256 与身份，按 journal 决定前滚/回滚（S2-03 结论未变）。`ReplaceFileW` 的成功/失败与 1175–1177 仅作诊断，不作为恢复依据。三路径（target/replacement/backup）必须同卷；跨卷 backup 实测 1175。
- `move_replace_validated`：`MoveFileExW(backup, target, MOVEFILE_REPLACE_EXISTING)`（无 `COPY_ALLOWED`）薄封装，**不校验**哈希/身份/路径边界/卷；调用方（Dart WB 服务）已校验 backup 哈希=原始后才调用。成功时 backup 路径被消耗、目标内容/身份回到 backup（本机测试与 S2-03 一致）。失败返回 `FsError`（含码/安全消息），不做回滚决策。
- SHA-256：不重写。`hash::sha256_file(&Path) -> io::Result<[u8; 32]>` 已是 `pub`；`fs_ops` 只用 `hash::hex_encode` 生成 `file_id_hex`，测试用 `hash::sha256_file` 对临时复制的 FLAC 夹具核对已知 hash。FRB 层可直接绑定 `hash::sha256_file`。

### `upload_probe` 公共 API

```rust
pub struct AudioUploadInspection { pub detected_format: Option<String>, pub extension_matches: bool, pub playable: bool, pub tag_readable: bool, pub reason: Option<String> }
pub enum UploadProbeErrorKind { NotFound, NotAFile, PermissionDenied, InvalidInput, Io }
pub struct UploadProbeError { pub kind: UploadProbeErrorKind, pub win32_code: Option<u32>, pub message: String }
pub fn inspect_upload(path: &Path) -> Result<AudioUploadInspection, UploadProbeError>;
```

- 扩展白名单直接由 `decode::route_for_path` 派生（`.mp3/.flac/.wav/.ape/.opus`，大小写不敏感），因此与解码路由同进同退；`.ogg` 虽然仍由 `decode_file` 支持，但上传/扫描白名单**明确拒绝**。
- 嗅探使用 `lofty::Probe::new(BufReader<File>)`（无扩展名 hint）的 `guess_file_type()`，只信内容；扩展与 detected 不一致即 `EXTENSION_MISMATCH`。MP3 另用与 `decode.rs` 相同的 `looks_like_mp3` 前缀检查。
- 轻量容器检查：`.ape` 要求 offset 0 为 `MAC `（pinned ffprobe 实测拒绝带 ID3v2 前缀的 APE，故同样拒绝）；`.mp3` 要求 ID3/MPEG 帧头前缀；`.wav` 校验 RIFF 声明大小 + 8 ≤ 实际长度（容忍尾部多余字节；不支持 RF64）；`.flac` 走元数据块（首个 STREAMINFO 长度 34、块边界不越界、元数据后存在 FLAC 帧同步），允许前导 ID3v2（Symphonia 接受，实测 lofty 也能读）；`.opus` 复用 `sidecar::validate_ogg_container` 的完整 Ogg 页/BOS/EOS 校验。
- 结构/类型检查通过后，lofty 一次 `probe.read()`（`ParseOptions::read_cover_art(false)`，不读封面）解析标签与音频属性。`tag_readable = true` 表示容器/标签区可解析（无标签也算可读）；解析失败时 `tag_readable=false` 且 `playable=false`。`playable=true` 要求扩展匹配、结构检查、lofty 读取成功且 duration>0/sample_rate>0/channels>0。
- `reason` 为 `None` 当且仅当 `playable && tag_readable`；稳定原因码：`UNSUPPORTED_EXTENSION`、`UNRECOGNIZED_CONTENT`、`EXTENSION_MISMATCH`、`MP3_SIGNATURE_MISSING`、`APE_SIGNATURE_MISSING`、`FLAC_STRUCTURE_INVALID`、`WAV_RIFF_TRUNCATED`、`WAV_RIFF_INVALID`、`OGG_CONTAINER_INCOMPLETE`、`CONTAINER_OR_TAGS_UNREADABLE`、`AUDIO_PROPERTIES_UNREADABLE`。`detected_format`：`mp3/flac/wav/ape/opus`，或 lofty 识别出的其它容器（`vorbis/aac/mp4/...`）；无法识别为 `None`。
- 错误（`Err`）：只用于文件不存在、不是普通文件（目录等）、权限/共享冲突、其他 I/O；`message` 只含操作、base name 与可选 Win32 码，不含目录。检测失败（错配/垃圾/截断/标签坏）是 `Ok(playable=false)`，由调用方按 reason 记录。
- **接受条件（给 PC9-C）**：`inspection.playable && inspection.extension_matches && inspection.tag_readable`（当前实现中 `reason == None` 与三者同时为真等价）。

### 与 FRB / PC9-C / S4-03 WB 的后续接入点（本任务未实现）

- FRB 薄层（`apps/pc/rust/src/api/`，后续任务）：为上述函数加 `#[frb]` 包装 + Dart DTO；`FileIdentity` 建议向 Dart 暴露 `volumeSerialHex`/`fileIdHex` 两个 hex 字符串（`volume_serial: u64` 在 Dart int/JSON 上有符号与精度风险，可不暴露或转字符串）；`FsError`/`UploadProbeError` 映射为 `CODE: message` 字符串（只含 message，不含路径）。FRB 生成文件由后续任务更新，本任务未生成。
- PC9-C：`UploadPlatform` 的 `probeDirectory/freeBytes/fileIdentity/sha256File/moveNoReplace/inspectUpload/knownMusicDirectory` 与本模块方法一一对应；`MoveNoReplaceOutcome` 五态映射到 Dart `moved/alreadyExists/crossVolume/denied/failed(code)`；失败 outcome 不抛异常。complete 阶段在流式 SHA/大小校验后调用 `inspect_upload`；`playable=false` → `UPLOAD_UNSUPPORTED_MEDIA`（含错配、`.ogg`、垃圾、浅层截断、损坏标签）。staging/temp/目标同卷可用 `same_volume` 预检；`.ogg` 仍被拒绝，扫描扩展须与解码路由一致（APE/Opus 已支持）。
- WB（S4-03）：`tag_replace` 使用 `replace_file_with_backup`；回滚在 Dart 校验 backup 哈希=原始且路径边界/同卷后调用 `move_replace_validated`。ReplaceFileW 返回码只记录/诊断；始终重新读目标 FILE_ID_INFO + SHA-256 后按 journal+哈希决策；临时/备份/目标必须同卷（用 `same_volume`/卷序列号预检，不能依赖 ReplaceFileW 报 1175）。
- 不实现 FRB、不修改 `apps/pc` 与 `services/pc_core`（遵守并行任务边界）。

### 平台、限制与未验证项

- Windows 11 x64/NTFS 上验证；`fs_ops` 为 Windows-only，非 Windows 版本只提供返回 `UnsupportedPlatform` 的桩（编译未在本轮非 Windows 目标上实际验证）；`upload_probe` 的解析路径主要是跨平台 std/lofty，但非 Windows 未测试。
- 未测 FAT32/exFAT/ReFS/SMB/UNC、无盘符卷、加密/压缩文件、ACL/提权、独占锁/杀毒软件；D:/E: 跨卷已实测，长路径与 UNC 未测。FileIdentity 在文件系统不支持 FileIdInfo 时返回错误（FRB 可按需映射为 null）。
- `ReplaceFileW` 本任务单测覆盖 4 例：成功（目标=替换文件身份、backup=原目标身份）、目标缺失（2/`0x80070002`）、目标只共享读锁定（32/`0x80070020`）、只读目标（5/`0x80070005`）；未重跑 1175–1177 场景（沿用 S2-03 既有证据）。
- `upload_probe` 是头部/结构探测，不完整解码：MP3/FLAC/APE 音频帧内部的尾部截断不被发现（后续真正解码才报错）；Ogg 与 WAV 因容器可校验而严格；Ogg 继承 S2-01 的严格规则（EOS 后不能有标签/垃圾）；RF64 未支持；真实 Ogg Vorbis 改名 `.opus` 未用真实夹具测（`detected_format` 会为 `vorbis` 并 mismatch，检测逻辑已覆盖）。带标签夹具（MP3/FLAC/WAV）均通过；ID3 前缀 FLAC 通过、ID3 前缀 APE 拒绝已测。
- 未运行 FRB codegen/Flutter 构建；未在真实曲库或真实上传任务上跑；未做性能/并发/超长文件基准。临时目录（D: 测试基目录、跨卷 E: 目录）已清理。

### 测试（本机 2026-12-28）

- 基线（改动前，HEAD `7468dd3`）：`cargo test --offline` → lib 110 passed/5 ignored + bin 4 + 集成 14 = **128 passed + 5 ignored**。
- 最终：`cargo fmt --all -- --check` exit 0；`cargo clippy --offline --all-targets -- -D warnings` exit 0（0 warning）；`cargo test --offline` → lib **131 passed/5 ignored** + main 0 + bin 4 + 集成 14 + doc 0 = **149 passed + 5 ignored**。新增 21 个 lib 单测：`fs_ops::tests` 11 个、`upload_probe::tests` 10 个。
- `fs_ops::tests`：身份长度 16/32、hex、稳定、同目录同卷/不同文件不同 ID、目录身份、`hash::sha256_file` 夹具向量；目录探测 canonical/`fixed`/free>0/非重解析点、junction 重解析点（`mklink /J`，实际执行）、文件/缺失错误安全消息；MoveNoReplace 成功保身份、已存在不覆盖、缺失源 Failed；跨卷（D:→E:，实际执行）`CrossVolume` 且不复制；ReplaceFileW 成功+3 个失败码（2/32/5）；move_replace_validated 回滚+缺失源安全错误；known_music_directory 与 shell 已知文件夹一致。
- 跨卷实测：`PC9B_CROSS_VOLUME=executed source_volume=c6a22763a2275769 target_volume=06c03b6dc03b625b`（D: → E:）；缺第二卷时会打印 `PC9B_CROSS_VOLUME=not_executed (...)` 而非静默假通过（本轮实际执行）。
- `upload_probe::tests`：5 种真实夹具 mp3/flac/wav/ape/opus 通过；带标签 MP3/FLAC/WAV 通过；错配扩展 5 例全部 `EXTENSION_MISMATCH`；`.ogg`/`.OGG` 拒绝（Opus 字节）与未知扩展；垃圾内容 5 种扩展；截断（Opus 尾裁 1 字节、WAV 1000 B、FLAC 16 B、MP3/APE 仅头部）均不可播放；不存在/目录安全错误；中文+空格目录中 FLAC/Opus 通过；大写扩展通过；ID3 前缀 FLAC 通过、ID3 前缀 APE 拒绝。
- 既有 5 个 `#[ignore]` sidecar 用例：`PM_FFMPEG_SIDECAR=... cargo test --offline -- --ignored` → **5 passed/0 failed**，未因本任务改动回归（本轮仅改 sidecar 可见性，未改行为）。


## WB-B Rust/lofty 标签写回模块与编码门禁（2026-12-28）

> 交付：`src/tag_encoding.rs`、`src/tag_write.rs`、`tests/tag_writeback.rs`，以及 `src/metadata.rs` 的 APE 封面读取小改；`Cargo.toml` 仅为 `windows` 增加 `Win32_Globalization` feature，无新 crate、`Cargo.lock` 未变。**不含 FRB、`apps/pc`、`services/pc_core`、SQLite 或 HTTP**；未 git commit/push。证据与未验证项见 [2026-12-28-wb-b-rust-write.md](../../docs/evidence/2026-12-28-wb-b-rust-write.md)。

### 范围、文件与依赖改动

- 新增 `src/tag_encoding.rs`：按容器读取原始主标签区并做严格编码检查（ID3v2.2/2.3/2.4、ID3v1 可疑来源、WAV ID3 chunk、FLAC/Opus/Ogg-Vorbis 注释、APEv2 文本项）。GBK/GB18030 严格解码与回编码使用 Windows 代码页 API（CP936 主、CP54936 回退；`Win32_Globalization`），非 Windows 用编译桩（`unverified`）。
- 新增 `src/tag_write.rs`：`tag_capabilities` / `tag_write_temp` / `read_written_cover`；`tag_replace` / `tag_rollback` 是 `fs_ops` 原语的薄封装；`ReplaceOutcome` 从 `fs_ops` 重导出。
- `src/metadata.rs`：lofty 0.26 把 APE 封面保存为二进制 `Cover Art (...)` item，通用 `Tag` 转换后 `Tag::pictures()` 为空；为让 APE 封面写回可被扫描/元数据读取看到，`read_track_metadata(include_cover=true)` 在 APE 主标签无图片时用 `ApeFile` 读取二进制封面（`Cover Art (Front)` 优先，其次第一个非空 picture item）。既有 MP3/FLAC/WAV/Opus 读取路径未改。
- `src/lib.rs` 注册 `tag_encoding`、`tag_write`；`Cargo.toml` 的 `windows` 依赖新增 `Win32_Globalization`（`MultiByteToWideChar`/`WideCharToMultiByte`）。`Cargo.lock` 未改。
- 不修改 `apps/pc`、`services/pc_core`、`scripts`、开发文档；不触碰真实曲库；测试夹具只读，写入全部在 D: 临时目录（`PM_WB_TEST_TMP` 可覆盖，结束后清理）。

### `tag_encoding` 公共 API

```rust
pub const REASON_ENCODING_SUSPECTED: &str = "ENCODING_SUSPECTED";
pub const REASON_ENCODING_UNVERIFIED: &str = "ENCODING_UNVERIFIED";

pub enum EncodingStatus { Clean, SuspectedGbk, InvalidUtf8, Unknown, Unverified }
impl EncodingStatus {
    pub const fn as_str(self) -> &'static str; // clean|suspected_gbk|invalid_utf8|unknown|unverified
    pub const fn is_clean(self) -> bool;
}
pub struct EncodingReport { pub status: EncodingStatus, pub suspicious_frames: u32 }
impl EncodingReport {
    pub const fn clean() -> Self;
    pub const fn is_clean(&self) -> bool;
    pub fn reason_code(&self) -> Option<&'static str>; // suspected_gbk -> SUSPECTED; 其余非 clean -> UNVERIFIED
}
pub fn check_file_encoding(path: &Path) -> EncodingReport;
```

- **reason 映射**：`clean` 无原因；`suspected_gbk` → `ENCODING_SUSPECTED`；`invalid_utf8` / `unknown` / `unverified` → `ENCODING_UNVERIFIED`。`EncodingReport.suspicious_frames` 统计触发 GBK 嫌疑或严格解码失败的文本帧/项；结构性/标志性问题可能为 0。
- **ID3v2**：从文件开头（MP3）或 RIFF `id3 `/`ID3 ` chunk（WAV）定位；校验版本 2.2/2.3/2.4、syncsafe 大小、帧边界、帧 ID（`[A-Z0-9]`）、v2.2 的 3 字节帧长/帧头、v2.3/v2.4 的状态/格式标志。文本帧 = `T*` 与 `COMM`/`USLT`（v2.2 `COM`/`ULT`）；`TXXX` 与普通 `T*` 按同一编码整帧严格解码；`COMM`/`USLT` 按“编码 + 3 字节语言 + 描述 + 文本”分段严格解码（UTF-16 按对齐找 `00 00` 终止符）。`W*` 与已知非文本帧（APIC/PRIV/GEOB/CHAP/CTOC/…）跳过；未知帧 ID → `unverified`；未知版本 → `unknown`。
- **编码规则**：ID3v2.2/v2.3 仅允许编码 0（ISO-8859-1）与 1（带 BOM 的 UTF-16）；ID3v2.4 允许 0/1/2（UTF-16BE）/3（UTF-8）。所有声明编码都做严格解码并回编码比对；非法 UTF-8、缺 BOM/奇数长度/孤立代理项等 → `invalid_utf8`（含非法 UTF-16）。编码 0 的帧若含非 ASCII 字节，尝试 CP936 后 CP54936 严格解码 + 回编码；解出 CJK/CJK 标点/全角字符即判 `suspected_gbk`（宁可误判只读）；非 Windows 上这类帧 → `unverified`。
- **标志 fail-closed**：ID3v2 标签级 unsynchronisation（0x80）、扩展头（0x40）、v2.2 压缩、experimental（0x20）或保留位 → `unverified` 并停止帧遍历（v2.4 footer 0x10 允许）；任意帧的压缩/加密/分组/帧级 unsync/data-length-indicator（格式标志非 0）或未知状态位 → `unverified`。
- **ID3v1**：仅作可疑来源（固定 128 字节；title/artist/album/comment；ID3v1.1 的 28 字节 comment 也支持）。字段含非 ASCII 且 CP936/CP54936 严格解码出 CJK → `suspected_gbk`；纯 ASCII 不影响；不因 ID3v1 本身判非法 UTF-8。非 Windows 非 ASCII → `unverified`。
- **APE**：定位文件尾（或 ID3v1 前）的 APEv2 footer/header；按 footer 的 size/item_count 解析 item；item flags 按 lofty/APEv2 规范（bit0 read-only，bits1-2 类型：0 text、1 binary、2 locator、3 reserved）。text/locator 值必须严格 UTF-8，否则 `invalid_utf8`；binary 跳过；类型 3、结构/长度/键非法 → `unverified`。
- **Vorbis comment（FLAC/Opus/Ogg Vorbis）**：FLAC 遍历 metadata block（跳过可选前导 ID3v2）；Opus 先复用 `sidecar::validate_ogg_container` 校验 Ogg 页，再重组首个逻辑流的 `OpusHead`+`OpusTags` 包（可跨页；Ogg Vorbis 亦支持 `\x01vorbis`/`\x03vorbis`）；vendor 与每条 comment 必须严格 UTF-8（值/键/长度结构），非法 → `invalid_utf8`/结构错误 → `unverified`。接受 OpusTags/FLAC 注释尾部的全 0 padding（lofty 写 Opus 封面时会把包补 0 到页边界；实测）。Ogg Vorbis 的 `0x01` framing 字节被接受。
- **资源上限**：ID3v2 标签 ≤32 MiB、≤4096 帧；APE/FLAC 注释块 ≤16 MiB；Ogg 至多 256 页、重组包 ≤2 MiB；超限 → `unverified`/结构失败 → `unknown`，不会无界分配。遇到标签级不可判定标志早停，避免解析被 unsync 破坏的帧。

### `tag_write` 公共 API

```rust
pub const REASON_UNSUPPORTED_FORMAT: &str = "UNSUPPORTED_FORMAT";
pub const REASON_FORMAT_NOT_WRITABLE: &str = "FORMAT_NOT_WRITABLE";
pub const REASON_UNSUPPORTED_COVER: &str = "UNSUPPORTED_COVER";
pub const MAX_TITLE_CHARS: usize = 512;
pub const MAX_ARTIST_CHARS: usize = 512;
pub const MAX_ALBUM_CHARS: usize = 512;
pub const MAX_GENRE_CHARS: usize = 255;
pub const MIN_YEAR: u32 = 1000;
pub const MAX_YEAR: u32 = 9999;
pub const MIN_TRACK_NUMBER: u32 = 1;
pub const MAX_TRACK_NUMBER: u32 = 9999;
pub const MAX_COVER_BYTES: usize = 5 * 1024 * 1024;

pub enum TagWriteErrorCode {
    TrackMissing, UnsupportedFormat, FormatNotWritable, EncodingSuspected, EncodingUnverified,
    InvalidFields, CoverInvalid, CoverTooLarge, UnsupportedCover, AlreadyExists, InvalidPath,
    CopyFailed, TagWriteFailed, ReadbackMismatch, FsyncFailed, AccessDenied, FsError,
}
pub struct TagWriteError { pub code: TagWriteErrorCode, pub message: String, pub os_code: Option<u32> }
impl TagWriteError { pub fn new(...) -> Self; pub const fn code_str(&self) -> &'static str; }

pub struct TagCapabilities {
    pub readable: bool, pub writable: bool, pub playable: bool,
    pub format: Option<String>, pub reason: Option<String>,
    pub encoding: EncodingReport,
    pub cover_writable: bool, pub cover_reason: Option<String>,
    pub fields: Vec<String>,
}
pub struct TagChanges {
    pub title: Option<Option<String>>,
    pub artist: Option<Option<String>>,
    pub album: Option<Option<String>>,
    pub genre: Option<Option<String>>,
    pub year: Option<Option<String>>,
    pub track_number: Option<Option<String>>,
}
impl TagChanges { pub fn is_empty(&self) -> bool; }
pub enum CoverWrite { #[default] Keep, Remove, Set(PathBuf) }
pub struct WriteTempResult {
    pub written_sha256: String, pub size_bytes: u64, pub format: String,
    pub changed_fields: Vec<String>, pub cover_action: String,
}
pub use crate::fs_ops::ReplaceOutcome;

pub fn tag_capabilities(path: &Path) -> Result<TagCapabilities, TagWriteError>;
pub fn tag_write_temp(source: &Path, temp: &Path, changes: &TagChanges, cover: CoverWrite)
    -> Result<WriteTempResult, TagWriteError>;
pub fn tag_replace(target: &Path, temp: &Path, backup: &Path) -> Result<ReplaceOutcome, TagWriteError>;
pub fn tag_rollback(backup: &Path, target: &Path) -> Result<(), TagWriteError>;
pub fn read_written_cover(path: &Path) -> Result<Option<Vec<u8>>, TagWriteError>;
```

- **`TagChanges` 语义**：外层 `None` 不改；`Some(None)` 清除；`Some(Some(value))` 设置。字段白名单即六个字段（`changed_fields` 用 wire 名 `trackNumber`，Rust 字段名 `track_number`）。`year` / `track_number` 是规范十进制字符串（不允许前导 0、`+`、`3/12` 等；写入时转成原生数值，回读按数值比较）。title/artist/album ≤512 个 Unicode 标量值、genre ≤255；空串/纯空白/控制字符拒绝；year ∈ 1000..=9999；trackNumber ∈ 1..=9999。不支持字段/非法值 → `INVALID_FIELDS`（消息只含字段名，不含值/路径）。
- **封面输入**：`Set(path)` 只接受已规范化 JPEG（`FF D8 FF` 开头、`FF D9` 结尾、≤5 MiB）；非图片/截断 → `COVER_INVALID`；可识别的 PNG/GIF/BMP/WebP/TIFF → `UNSUPPORTED_COVER`；超限 → `COVER_TOO_LARGE`。只做结构校验，不重新编码/缩放（规范化由调用方负责）。`Keep` 不改图片；`Remove` 删除全部内嵌图片（确保元数据读取无封面可选）；`Set` 仅替换 `CoverFront`（移除已有 front 后追加新 front），其他 picture 类型保留；不修改未请求字段。APE 的 `Set`/`Remove` 操作 `Cover Art (...)` 二进制 item。
- **`tag_capabilities`**：按内容嗅探/lofty 文件类型 + 上传白名单（`.mp3/.flac/.wav/.ape/.opus`，大小写不敏感）判定；`.ogg`/其他扩展即使 lofty 可写也 `writable=false`、`reason=UNSUPPORTED_FORMAT`、`playable=false`（`readable` 可仍为 true）；损坏/错配/不可识别 → `UNSUPPORTED_FORMAT`。`readable`/`playable` 复用 `upload_probe::inspect_upload`（内容嗅探 + 容器结构 + lofty 音频属性）。编码非 clean → `writable=false`、`cover_writable=false`、`fields=[]`，`reason` 为编码原因；**即使文件可播放也整首只读**。clean 时五格式 `writable=true`、`fields=["title","artist","album","genre","year","trackNumber"]`、`cover_writable=true`。缺失/非普通文件：`tag_capabilities` 返回 `Err(TRACK_MISSING)`。
- **`tag_write_temp` 流程**：校验 source 是普通文件、temp 尚不存在且与 source 解析后不同路径（不相同则 `INVALID_PATH`；temp 已存在则 `ALREADY_EXISTS`，不覆盖）→ 字段/封面校验 → 能力门禁（编码/格式/封面）→ 以 `create_new` 流式复制 source→temp 并 flush → lofty 重写主标签 → 重新打开 temp 做回读验证 → `sync_all(temp)` → 流式 SHA-256 + 大小 → 返回。任何一步失败都删除本次创建的 temp；source 从不以写方式打开。**可选空间预检未在 Rust 内做**（设计允许）；由 pc_core 在调用前检查。
- **lofty 选项**：显式 `WriteOptions::new().lossy_text_encoding(false).implicit_truncation(false).remove_others(false).respect_read_only(true)`；主标签：MP3/WAV 为 ID3v2，FLAC/Opus 为 Vorbis comments，APE 为 APE tag（`ApeFile`/`ApeTag` 直接读写，确保二进制封面 item）。**ID3v2 版本**：现有 v2.2/v2.3 重写为 v2.3；现有 v2.4 或无 ID3v2 时写 v2.4（中文/emoji 走 lofty 编码器：UTF-8 或带 BOM 的 UTF-16，不手写原始字节）。v2.2 → v2.3 升级，其余未请求帧保留（lofty 常规路径）。
- **回读验证**：逐项核对每个请求设置字段完全相等、清除字段不存在、未请求白名单字段保持写前值（主标签为空但存在次级标签如 ID3v1/ID3v2 时，新主标签先从旧标签 seed 六个字段与图片，再应用变更，避免建立主标签后丢字段/封面）；封面 `Keep` 比对所有图片的 (类型,MIME,SHA-256) 多重集不变，`Remove` 断言无图片，`Set` 断言非 front 图片保持 + 恰有一个新 front（SHA-256=输入 JPEG）。失败 → `READBACK_MISMATCH`，删除 temp。
- **`tag_replace`**：只调用 `fs_ops::replace_file_with_backup`（`ReplaceFileW(target, temp, backup)`）；返回 `ReplaceOutcome { succeeded, win32_code, hresult }`。**返回码仅诊断**：调用方必须按 journal + 目标/备份 SHA-256 + 身份重读决定前滚/回滚。**`tag_rollback`**：`fs_ops::move_replace_validated` 薄封装，校验由调用方完成。
- **错误消息安全**：固定安全文本（`INVALID_FIELDS` 仅附字段名）；I/O 错误仅附 OS 码（`os_code`），`tag_replace`/`tag_rollback` 透传 `fs_ops` 的“操作 + base name + win32 码”消息；不含目录、完整路径、标签值或封面字节。`Display` 为 `CODE: message`（可选 `(os N)`）。

### 实测能力矩阵（lofty 0.26.0，真实夹具复制到 D: 后往返）

| 格式/容器 | readable | playable | 文本写 | 封面 Set/Keep/Remove | fields | capability reason |
| --- | --- | --- | --- | --- | --- | --- |
| .mp3（Mpeg/ID3v2） | 是 | 是（Symphonia） | 可（中文/emoji/清除/保留） | 可（APIC；保持原封面哈希） | 六项 | 无（clean 时） |
| .flac（FLAC/Vorbis） | 是 | 是（Symphonia） | 可 | 可（picture block） | 六项 | 无 |
| .wav（RIFF+ID3v2） | 是 | 是（Symphonia；写后全解码 66150 帧） | 可 | 可（APIC） | 六项 | 无 |
| .ape（APE tag） | 是 | 是（sidecar 写后解码 66150 帧） | 可 | 可（`Cover Art (Front)` 二进制 item；metadata 读取已补 APE 封面） | 六项 | 无 |
| .opus（Ogg Opus/Vorbis） | 是 | 是（sidecar 写后解码 72000 帧） | 可 | 可（`METADATA_BLOCK_PICTURE`） | 六项 | 无 |
| .ogg（Opus 内容）/其他 | 可/视内容 | 否 | 否 | 否 | 空 | `UNSUPPORTED_FORMAT` |
| GBK 可疑 MP3 | 是 | 是 | 否 | 否 | 空 | `ENCODING_SUSPECTED` |
| ID3v2 unsync 等不可判定 | 是 | 是 | 否 | 否 | 空 | `ENCODING_UNVERIFIED` |
| FLAC/Opus 非法 UTF-8 Vorbis comment | 实测 true（lofty 仍可读） | 是 | 否 | 否 | 空 | `ENCODING_UNVERIFIED` |
| APE text item GBK 字节（非法 UTF-8） | false | false | 否 | 否 | 空 | `ENCODING_UNVERIFIED` |

- 上表为实际运行结果（日志见证据）；不存在“lofty 可写但本模块只读”的 allowlist 格式。曾发现两个必须修正的兼容点（均已修并覆盖测试）：APE item flags 的类型位是 bits1-2（不是 bits0-1）；lofty 写 Opus 封面时 OpusTags 包尾部以 0 填充到页边界（编码门禁接受尾部 NUL padding）。
- 封面 `Keep` 在带既有封面的 `tagged_cover.mp3`/`tagged_cover.flac` 与 `tagged_nocover.wav` 上回读哈希一致；所有未请求字段（artist/album/genre/year/track）保持不变。
- `tag_capabilities` 里 `cover_writable` 只在 clean 且格式 allowlist 内为 true；`fields` 仅在 `writable=true` 时为六项。

### 错误码（`TagWriteErrorCode::as_str`）

`TRACK_MISSING`、`UNSUPPORTED_FORMAT`、`FORMAT_NOT_WRITABLE`、`ENCODING_SUSPECTED`、`ENCODING_UNVERIFIED`、`INVALID_FIELDS`、`COVER_INVALID`、`COVER_TOO_LARGE`、`UNSUPPORTED_COVER`、`ALREADY_EXISTS`（temp 已存在不覆盖）、`INVALID_PATH`（temp=source 等）、`COPY_FAILED`、`TAG_WRITE_FAILED`、`READBACK_MISMATCH`、`FSYNC_FAILED`、`ACCESS_DENIED`、`FS_ERROR`。能力原因码：`UNSUPPORTED_FORMAT`、`FORMAT_NOT_WRITABLE`、`ENCODING_SUSPECTED`、`ENCODING_UNVERIFIED`、`UNSUPPORTED_COVER`。

### 给 FRB / WB-A 的后续适配点（本任务未实现 FRB）

- 函数为同步 Rust 库 API；FRB 薄层建议放后台线程并直接绑定 `tag_capabilities`/`tag_write_temp`/`tag_replace`/`tag_rollback`/`read_written_cover` 与 `tag_encoding::check_file_encoding`。`Path` 参数在 FRB 层用 `String` 转 `Path`；`CoverWrite` 在 Dart 侧用枚举 + 可选路径，`TagChanges` 用可空字段（外层“未改” vs 内层“清除”需三态）。
- `EncodingReport.status` 是枚举，FRB/Dart 用 `as_str()`（`clean|suspected_gbk|invalid_utf8|unknown|unverified`）；`reason_code()` 与 `TagCapabilities.reason`/`cover_reason` 都已是稳定字符串。
- 错误映射：`TagWriteError` 建议暴露 `code`、`message`、`os_code`，或拼成 `CODE: message`（`code_str()`）；Dart 端按 `code` 映射设计 §4.4 的错误分类，未知转 INTERNAL；不得把完整路径/标签值写入日志。
- `tag_replace` 返回的重导出 `ReplaceOutcome` 需映射为 `{succeeded, win32Code?, hresult?}`；`tag_rollback` 供 Dart 在验证 backup 哈希/路径边界/同卷后调用。`fs_ops::same_volume`/`file_identity`/`sha256_file` 已在既有模块中。
- `WriteTempResult.changed_fields` 使用 wire 名 `trackNumber`；封面动作为 `keep|remove|set`；`written_sha256` 为 64 位小写 hex。
- `TagCapabilities` 不携带当前字段值（WB-A 仍用既有 metadata 读取/DB）；封面当前值/哈希由既有封面缓存与 `read_written_cover` 辅助验证。

### 限制与未验证

- 仅在 Windows 11 x64/NTFS + MSVC 上编译/运行；非 Windows 只编译桩（`GBK` 相关帧 → `unverified`），未在非 Windows 目标实测。未测 FAT32/exFAT/ReFS/SMB/UNC、只读属性/ACL 拒绝、磁盘满、并发写同一文件、超长路径或 >2 GiB 文件；空间预检留给调用方。
- 写后播放回归验证的是 `decode::decode_file` 全量解码（MP3/FLAC/WAV 用 Symphonia，APE/Opus 用 sidecar，需 `PM_FFMPEG_SIDECAR`；未设置时测试打印 `SIDECAR_DECODE not_executed` 而不静默通过）；未单独测试播放中的 seek/跳转与真实播放器占用句柄。
- 编码检查是原始标签区扫描：不扫描 FLAC 前导 ID3v2（只读次级标签）、WAV 的 RIFF INFO/LIST、MP3 的 APE 标签（APE 检查仅用于 .ape 与 MP3 尾部 APE 文本项；WiM 不相关）；不验证 MP3 音频帧/标签 CRC；不检查 ID3v2.4 多值分隔语义之外的字段语义。ID3v2.2 仅有单元测试构造字节，未用真实 v2.2 文件。
- 未做 GBK 显式转码（V1 设计不做）；不能运行 CP936/54936 严格解码时按 `unverified` 只读；ape/opus/ogg 的注释尾部 NUL padding 被接受；非法 UTF-8 的 APE item 会让 lofty 无法读取（capabilities readable=false）。
- 未在真实曲库/真实音乐文件上运行；未做性能基准；未更新 FRB、Dart 或 apps/pc。`metadata.rs` 的 APE 封面读取变更只验证了本模块写出的 APE 封面与既有夹具，未做真实曲库扫描回归（夹具均为合成音频）。
- ID3v2 新标签默认 v2.4；旧 v2.2/v2.3 会被统一写成 v2.3（v2.2 帧 ID 会随 lofty 转换），这是有意的版本策略，但未验证第三方播放器兼容性。

### 测试（本机 2026-12-28，WB-B 增补）

- 基线（改动前 HEAD `671c1d7`，PC9-B 已含）：`cargo test --offline` → **149 passed + 5 ignored**（lib 131+5 ignored、bin 4、集成 14）。
- 最终：`cargo fmt --all -- --check` exit 0；`cargo clippy --offline --all-targets -- -D warnings` exit 0；`cargo test --offline` → lib **148 passed/5 ignored** + main 0 + bin(writeback_probe) 4 + 集成 `tag_writeback` 7 + 集成 `writeback_probe` 14 + doc 0 = **173 passed + 5 ignored**。`PM_FFMPEG_SIDECAR=... cargo test --offline -- --ignored` → **5 passed**。
- 新增：`tag_encoding::tests` 12 个（UTF-8/UTF-16 中文 clean、v2.2/v2.3 编码限制、GBK 嫌疑、ID3 标志/压缩/未知帧 → unverified、非法 UTF-8/UTF-16、Vorbis comment、APE item、ID3v1、大/多帧上限）、`tag_write::tests` 5 个（字段校验与上限、JPEG 校验、错误码/消息安全、图片指纹、回读 mismatch 全路径）、集成 `tests/tag_writeback.rs` 7 个（能力矩阵、五格式中文/清除/保留往返、Set/Keep/Remove、既有封面 Keep、错误/不支持/损坏/过大/已存在拒绝、GBK/UTF-16/flags/FLAC/Opus/APE 非法编码、tag_replace+rollback、写后 Symphonia/sidecar 解码）。
- 符号/日志：能力日志行如 `CAPABILITY format=flac readable=true writable=true playable=true ...`；解码日志含 `SYMPHONIA_DECODE executed format=wav frames=66150`、`SIDECAR_DECODE executed format=ape frames=66150`、`SIDECAR_DECODE executed format=opus frames=72000`；GBK 行 `ENCODING gbk status=suspected_gbk suspicious_frames=1`。完整输出与计数见证据文档。

