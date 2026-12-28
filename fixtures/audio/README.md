# fixtures/audio — 合成音频夹具（S0-04 + S2-01 APE/Opus）

由 `scripts/gen-audio-fixtures.ps1` 生成，供 `native/rust_core` 的 `pm-audio` 探针做真实解码/输出验证。
所有文件都是 **合成的 440 Hz 正弦波**（幅度 0.8、16-bit、1.5 s、首尾 10 ms 线性淡入淡出），不含任何真实音乐或个人信息。

> **开发期编码器（不是产品依赖，也不随包分发）**：
> - FLAC / MP3 / Opus：`D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe`
>   （`ffmpeg version N-92722-gf22fcd4483`，GPL 构建，含 `flac` / `libmp3lame` / `libopus` 编码器）。
> - APE：`D:\toolchains\monkeysaudio\MAC.exe`（Monkey's Audio 13.73 CLI，`-c2000`）。
>
> 产品运行时只用单独构建的 **LGPL-only FFmpeg sidecar 9.1**（`D:\toolchains\ffmpeg-sidecar\bin\ffmpeg.exe` / `ffprobe.exe`）
> 解码 APE/Opus/OGG，不调用这些开发期编码器；该 sidecar 只有 `ape,ogg` demuxer 与 `ape,opus` decoder，没有编码能力。
> 开发期 ffmpeg 绝不能被当成产品 sidecar 或打包。S2-01 的 sidecar 构建/证据见
> `docs/evidence/2026-12-28-pc-s2-01-ffmpeg-sidecar.md`。

## 文件

| 文件 | 容器/编码 | 源采样率 Hz | 声道 | 时长 | 解码帧数 | 大小（字节） | SHA-256（完整值见 manifest.json） |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `tone_44100_stereo.wav` | WAV PCM 16-bit | 44100 | 2 | 1.5 s | 66150 | 264644 | `656bfc5a…1787814c` |
| `tone_48000_stereo.wav` | WAV PCM 16-bit | 48000 | 2 | 1.5 s | 72000 | 288044 | `64cf7ee5…ddb2a312` |
| `tone_96000_stereo.wav` | WAV PCM 16-bit | 96000 | 2 | 1.5 s | 144000 | 576044 | `5cae5302…5386db63` |
| `tone_44100_mono.wav` | WAV PCM 16-bit（额外：单声道） | 44100 | 1 | 1.5 s | 66150 | 132344 | `6a089242…8c5c9405` |
| `tone_44100_stereo.flac` | FLAC（`-c:a flac -compression_level 5`） | 44100 | 2 | 1.5 s | 66150 | 30720 | `ca2def87…0252aedf` |
| `tone_48000_stereo.flac` | FLAC | 48000 | 2 | 1.5 s | 72000 | 35091 | `a16fdba1…61116ff6` |
| `tone_96000_stereo.flac` | FLAC（96 kHz 用 FLAC 覆盖，MP3 不支持 96 kHz 源） | 96000 | 2 | 1.5 s | 144000 | 52195 | `33e95405…5fc1b1a7` |
| `tone_44100_stereo.mp3` | MP3（`-c:a libmp3lame -b:a 192k -ar 44100`） | 44100 | 2 | 1.5 s | 66150 | 37660 | `c362978e…18cca2ab` |
| `tone_48000_stereo.mp3` | MP3（`-c:a libmp3lame -b:a 192k -ar 48000`） | 48000 | 2 | 1.5 s | 72000 | 37485 | `edb14f52…2d9db7b4` |
| `tone_48000_stereo.opus` | Ogg Opus（`-fflags +bitexact -c:a libopus -b:a 96k -fflags +bitexact`） | 48000 | 2 | 1.5 s（容器标称 1.5065 s） | 72000 | 23010 | `76d83de3…73746be4` |
| `tone_44100_stereo.ape` | APE（Monkey's Audio `-c2000`，无损） | 44100 | 2 | 1.5 s | 66150 | 22792 | `fc172a1f…98d71f6a` |
| `tone_48000_stereo.ape` | APE（`-c2000`，无损） | 48000 | 2 | 1.5 s | 72000 | 23948 | `964e67db…5a4f2c89` |

- 完整 SHA-256、编码参数、ffmpeg/MAC 版本与生成时间见 `manifest.json`（由生成脚本写出；其中 `ffmpeg_path`/`mac_path`/`generated_at_utc` 是生成机器/时间相关字段）。
- 所有源文件为 1.5 s、16-bit、440 Hz 正弦（幅度 0.8、10 ms 淡入淡出）；WAV/FLAC/APE/MP3 帧数均为 44.1 kHz=66150、48 kHz=72000、96 kHz=144000。`bits: 16` 表示源 PCM 位深（manifest 延续既有字段）。
- MP3 解码帧数与源长度一致（Symphonia 默认 gapless 处理 LAME 延迟/填充）；音质有损，peak 略低于 0.8（实测 0.7762）。
- APE 为无损编码：sidecar 解码后 44.1 kHz=66150 帧、48 kHz=72000 帧，时长 1500.0 ms，peak 0.799988；APE 完整解码与源 PCM 逐位一致由阶段一脚本验证（测试 2/3，见 sidecar 证据），Rust 侧只做夹具解码断言。
- Opus 始终以 48 kHz 编码/解码，所以**不生成 44.1 kHz Opus 夹具**。该文件由 48 kHz WAV 经 96 kbps libopus 编码；`+bitexact` 避免开发 ffmpeg 写入随机 Ogg stream serial，使同一版本编码可复现。ffprobe 容器时长为 1.5065 s（含 pre-skip/尾部 padding），Rust sidecar 实际解码 72000 帧 = 1.500 s；Rust 测试对 Opus 时长使用首尾延迟容差（测试断言 ±100 ms；解码后时长与 ffprobe 容器时长差 ≤0.25 s）。
- APE 由 `MAC.exe <input.wav> <output.ape> -c2000` 编码。MAC.exe 不兼容含中文的绝对路径参数（会报 Input file not found），所以脚本把工作目录设为输出目录、只传 ASCII 文件名；Rust 侧解码支持中文/空格路径（由 sidecar 的宽字符 `Command` 参数与阶段一 Python 测试验证）。
- **96 kHz MP3 有意不生成**：MP3 没有 96 kHz 源采样率；96 kHz 覆盖由 WAV + FLAC 承担。
- **`.ogg` 没有单独夹具**：Rust ignored 测试把 Opus 夹具字节复制为 `.ogg`/大写扩展名验证 `.ogg` 路由与大小写不敏感；本 sidecar 只解 Ogg Opus，Ogg Vorbis 不支持并返回明确错误。
- WAV 由脚本内纯 PowerShell 合成（不依赖 ffmpeg）；FLAC/MP3/Opus 由 ffmpeg 从对应 WAV 转码，APE 由 MAC.exe 从对应 WAV 编码。ffmpeg/MAC 不可用时脚本仍生成全部 WAV，并明确提示对应格式被跳过。

## 重新生成

本机 PowerShell 执行策略禁止直接运行 .ps1，需用 Bypass：

```powershell
# 全部重新生成（WAV + FLAC + MP3 + Opus + APE）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\gen-audio-fixtures.ps1

# 无 ffmpeg/MAC 环境：只生成 WAV（FLAC/MP3/Opus/APE 会提示 skipped）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\gen-audio-fixtures.ps1 -WavOnly

# 指定 ffmpeg / MAC / 输出目录 / 时长
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\gen-audio-fixtures.ps1 -Ffmpeg <ffmpeg.exe 路径> -MacExe <MAC.exe 路径> -OutDir fixtures\audio -Seconds 1.5
```

- ffmpeg 查找顺序：`-Ffmpeg` 参数 → 环境变量 `PM_FFMPEG` → `D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe` → PATH 上的 `ffmpeg`。
- MAC 查找顺序：`-MacExe` 参数 → 环境变量 `PM_MAC_EXE` → `D:\toolchains\monkeysaudio\MAC.exe` → PATH 上的 `mac`。
- 重新生成会覆盖同名夹具并重写 `manifest.json`；同一 ffmpeg/MAC 版本下 WAV/FLAC/MP3/APE 字节可复现，Opus 在启用 `+bitexact` 后也可复现；不同 ffmpeg/MAC 版本或不同平台编码器的哈希可能不同，以 `manifest.json` 为准。
- `scripts/gen-audio-fixtures.ps1` 为 ASCII-only，兼容 Windows PowerShell 5.1。
