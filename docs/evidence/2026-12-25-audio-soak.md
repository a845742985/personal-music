# 主会话 30 分钟音频长稳证据（2026-12-25）

> 执行人：lead｜程序：`pm-audio`（Rust 1.101 GNU 探针，未使用 MSVC/Flutter）｜设备：WASAPI shared 默认端点 `扬声器 (USBAudio2.0)`，2ch/f32，默认混音 48 kHz｜未做回环/人耳录音，结论仅限“真实端点开流、实时渲染、无流错误”。

## 命令

```powershell
$exe='D:\toolchains\cache\cargo-target\debug\pm-audio.exe'
& $exe play fixtures\audio\tone_44100_stereo.wav `
  fixtures\audio\tone_48000_stereo.flac `
  fixtures\audio\tone_96000_stereo.flac `
  fixtures\audio\tone_44100_stereo.mp3 `
  --loop --seconds 1800 --gain 0.01
```

输出重定向到 `D:\toolchains\cache\s0-audio-soak.log`（679,276 B，SHA-256 `331CA0728F5FCF671A452825F0CF62E0DEE20A3F4A4E26D67A93B94870B67BC0`）；stderr 为 0 B。采样脚本每约 15 s 写 [soak-2026-12-25-samples.csv](soak-2026-12-25-samples.csv)（119 样本；首尾墙钟 1,801 s）。

## 结果

- 进程退出：**exit 0**；summary：`stop_reason="seconds_limit"`、`tracks_started=1201`、`tracks_decoded=4`；队列循环 300 轮。
- 解码/流错误：`decode_failures=0`、`track_start_failures=0`、`stream_errors=0`、`clipped_samples=0`、`peak_abs=0.008`。
- 输出流：`stream_open_count=901`、`rebuild_count=900`、`stream_reuse_count=300`；实际渲染 `frames_rendered_session=104,515,137`。
- 重建（每轮 44.1→48→96→44.1）：900 次；`gap_ms` min/avg/max **5.222 / 7.710 / 114.342 ms**（日志值，控制侧口径，不含端点延迟；总 gap 6,939.385 ms）。
- 流重建 build：min/avg/max **4.463 / 6.413 / 76.688 ms**（900 次；总 build 5,771.577 ms）。
- 同格式复用（48 kHz FLAC→MP3）：300 次；gap 平均 0.016 ms、最大 0.088 ms（不重建）。
- 资源采样（119 样本，约每 15 s）：CPU 累计 16.75 s / 墙钟 1,786.9 s（约 0.94% 单核）；Working Set 16.8–17.4 MB；Private 5.4–5.6 MB。

## 核验与边界

- 由 summary 的 `exit_code=0` 与后台作业完成（exit 0）双重确认；`elapsed_s=1801` 由 Start-Process 轮询得到，采样 CSV 末行 1786.9 s。
- 默认设备与 cpal WASAPI shared 打开成功；未验证其他 5 个端点、默认设备切换、热插拔或流错误恢复（探针不实现恢复）。
- **未验证人耳听音/回环录音**：不能据此宣称物理扬声器可闻；S0-04 的完整验收仍需 Flutter UI、MSVC 工具链、真实试听确认与硬件/回环证据。
- 此长稳只覆盖 S0-04 的 Rust 音频探针，**不关闭 S0**；S0 仍因 Windows Flutter/FRB 与 Android 真机链路缺失而未通过。
