# fixtures/audio — S0-04 合成音频夹具

由 `scripts/gen-audio-fixtures.ps1` 生成，供 `native/rust_core` 的 `pm-audio` 探针做真实解码/输出验证。
所有文件都是 **合成的 440 Hz 正弦波**（幅度 0.8、16-bit、1.5 s、首尾 10 ms 线性淡入淡出），不含任何真实音乐或个人信息。

> FFmpeg 仅作为**开发期夹具编码器**使用（把合成 WAV 转成 FLAC/MP3），不是产品依赖，也不是产品 sidecar；产品运行时不调用、不打包、不声明依赖 FFmpeg。
> 本机本次使用的 ffmpeg：`D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe`，
> 版本 `ffmpeg version N-92722-gf22fcd4483`（含 `flac` 与 `libmp3lame` 编码器）。

## 文件

| 文件 | 容器/编码 | 源采样率 Hz | 声道 | 时长 | 大小（字节） | SHA-256（完整值见 manifest.json） |
| --- | --- | --- | --- | --- | --- | --- |
| `tone_44100_stereo.wav` | WAV PCM 16-bit | 44100 | 2 | 1.5 s | 264644 | `656bfc5a…1787814c` |
| `tone_48000_stereo.wav` | WAV PCM 16-bit | 48000 | 2 | 1.5 s | 288044 | `64cf7ee5…ddb2a312` |
| `tone_96000_stereo.wav` | WAV PCM 16-bit | 96000 | 2 | 1.5 s | 576044 | `5cae5302…5386db63` |
| `tone_44100_mono.wav` | WAV PCM 16-bit（额外：单声道） | 44100 | 1 | 1.5 s | 132344 | `6a089242…8c5c9405` |
| `tone_44100_stereo.flac` | FLAC（`-c:a flac -compression_level 5`） | 44100 | 2 | 1.5 s | 30720 | `ca2def87…0252aedf` |
| `tone_48000_stereo.flac` | FLAC | 48000 | 2 | 1.5 s | 35091 | `a16fdba1…61116ff6` |
| `tone_96000_stereo.flac` | FLAC（96 kHz 用 FLAC 覆盖，MP3 不支持 96 kHz 源） | 96000 | 2 | 1.5 s | 52195 | `33e95405…5fc1b1a7` |
| `tone_44100_stereo.mp3` | MP3（`-c:a libmp3lame -b:a 192k -ar 44100`） | 44100 | 2 | 1.5 s | 37660 | `c362978e…18cca2ab` |
| `tone_48000_stereo.mp3` | MP3（`-c:a libmp3lame -b:a 192k -ar 48000`） | 48000 | 2 | 1.5 s | 37485 | `edb14f52…2d9db7b4` |

- 完整 SHA-256、编码参数、ffmpeg 版本与生成时间见 `manifest.json`（由生成脚本写出；其中 `ffmpeg_path` 与 `generated_at_utc` 是生成机器/时间相关字段）。
- 96 kHz MP3 **有意不生成**：MP3 没有 96 kHz 源采样率；96 kHz 覆盖由 WAV + FLAC 承担。
- WAV 由脚本内纯 PowerShell 合成（不依赖 ffmpeg）；FLAC/MP3 由 ffmpeg 从对应 WAV 转码（ffmpeg 不可用时脚本仍生成全部 WAV，并明确提示 FLAC/MP3 被跳过）。
- MP3 解码帧数与源长度一致（Symphonia 默认 gapless 处理 LAME 延迟/填充）；音质有损，peak 略低于 0.8（实测 0.7762）。

## 重新生成

本机 PowerShell 执行策略禁止直接运行 .ps1，需用 Bypass：

```powershell
# 全部重新生成（WAV + FLAC + MP3）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\gen-audio-fixtures.ps1

# 无 ffmpeg 环境：只生成 WAV（FLAC/MP3 会提示 skipped）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\gen-audio-fixtures.ps1 -WavOnly

# 指定 ffmpeg / 输出目录 / 时长
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\gen-audio-fixtures.ps1 -Ffmpeg <ffmpeg.exe 路径> -OutDir fixtures\audio -Seconds 1.5
```

ffmpeg 查找顺序：`-Ffmpeg` 参数 → 环境变量 `PM_FFMPEG` → `D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe` → PATH 上的 `ffmpeg`。
重新生成会覆盖同名夹具并重写 `manifest.json`；不同 ffmpeg 版本转出的 FLAC/MP3 字节与哈希可能不同（WAV 由脚本合成，哈希只由脚本与参数决定）。
