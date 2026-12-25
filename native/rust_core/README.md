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
