# PC-first P0：Windows 真实音频探针验证（2026-12-25 后续）

> 执行：lead 主会话｜时间约 12:17–13:05 +08:00｜起点提交 `8ef01d1`（引擎/FRB/UI）及工作树测试修正｜**结论：PC-first P0 的 Windows 音频探针退出门通过（带下列限制）；不表示原始 S0 的 Android/LAN 全部通过。**

## 1. 这一轮做了什么

- `native/rust_core/src/engine.rs`：对既有 S0 `Player`（Symphonia 解码 → f32 → cpal WASAPI shared；按源采样率开流、同 key 复用/异 key 重建）加线程化 `AudioEngine`：命令通道 + 快照，支持多文件队列、加载并播放、暂停/继续、按毫秒 seek、下一首、停止、循环；每个曲目结束自动推进，队列结束/全部失败/设备失败有状态。测试使用的 `engine_soak` 可显式用安静增益（0.01）跑长稳，不打扰本机使用者。
- `apps/pc/rust`（FRB 桥接）：新增 `audio.rs`，暴露 `audioListDevices / audioPlay / audioTogglePause / audioSeekMs / audioNext / audioStop / audioSnapshot`；删除 `greet` demo。重生成 `lib/src/rust/**` 与 `frb_generated.rs`。
- `apps/pc/lib/audio_probe_page.dart`：最小产品化探针 UI（文件选择、设备下拉/刷新、加载并播放、暂停/继续、下一首、停止、循环开关、进度条 seek、状态/路径/设备/源采样率/输出流/重建计数/错误显示）；`main.dart` 启动 FRB 并加载该页。新增 `file_selector` 插件。
- 测试：`test/format_test.dart`（纯格式，1 个）；`integration_test/audio_bridge_smoke_test.dart`（FRB 设备枚举 + 空闲 UI，1 个）；`integration_test/audio_probe_test.dart`（真实播放/暂停/seek/下一首/停止，1 个）。
- 文档/构建入口：`scripts/pc-build.ps1`；本机中文路径绕行与工具链见 [PC 工具链与 FRB 接入验证](2026-12-25-pc-toolchain.md)。

## 2. 构建与静态检查

- `scripts/pc-build.ps1`（先 `flutter pub get`，从 subst P: 构建）：`flutter build windows --debug` **exit 0**，12.2 s；`personal_music_pc.exe` 1,029,120 B（SHA-256 `DB34A8DF96AE5009CA207A13503A9EAB031391CE4FDEF0CE5742BAE14EEC8130`）；`pm_bridge.dll` 4,307,456 B（SHA-256 `E5356CBC26FDFC04D2A8587CC51623A99F91DACFBB3B392651E974C917242968`）。
- `flutter analyze --no-pub`：**No issues found**（0）。日志 `D:\toolchains\cache\logs\pc-final-build.log`（1,172 B，SHA-256 `4A367CEB15C7B6A8523E73788D3467F358285EC4DC503037666C988CC97A8408`）。
- 构建日志若含 Cargokit；本机 P: 映射、`PM_CARGOKIT_TARGET_DIR`、Cargokit `chcp 65001`/short-target 绕行见工具链证据；本次构建不依赖 GNU 工具链。
- Rust：`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` exit 0；`cargo test --lib` **40 passed / 0 failed**。日志 `pc-final-cargo-test.log`（6,448 B，SHA-256 `01FED876276D8FB22A6C63816E6D6DDCFD544A75DD254EBA1D8A8A83AAA4F49F`）、`pc-final-clippy.log`。
- Flutter 单元测试：`flutter test --no-pub` **+1: All tests passed**（formatPosition）。日志 `pc-final-flutter-test.log`（288 B，SHA-256 `2B30EF16BEF88264C3947206666F83B267443A07971DF4073E12D547FDA69166`）。

## 3. Flutter ↔ FRB ↔ Rust ↔ WASAPI 端到端测试（`flutter test integration_test/... -d windows`）

### 3.1 无音频桥接冒烟

- `integration_test/audio_bridge_smoke_test.dart`：`RustLib.init()` → `audioListDevices()` 返回非空设备（含默认设备，名称非空、index>0）→ `audioSnapshot().state == 'idle'` → pump `PcAudioProbePage` 并断言标题、加载按钮、未选择文件文案、空闲状态。**+1: All tests passed**。
- 日志 `pc-audio-bridge-smoke.log`（720 B，SHA-256 `3DB11B8446D82D661A42BAB14C5A58CB5752934A2811F86D67FDB5FFFCBAEF73`）。

### 3.2 完整播放/暂停/seek/切歌/停止 e2e

- `integration_test/audio_probe_test.dart`（用 `initialPaths` 测试钩子预选 4 个仓库合成夹具，避免自动化原生文件对话框）：点击“加载并播放”→快照 `playing`、4 首、设备非空、首曲 44.1k/源与流采样率 44100、格式非空，UI 显示“播放中”；等到位置前进；点击“暂停”→快照 `paused`、UI“已暂停”，500 ms 后位置变化 <5 ms；直接触发 Slider `onChangeEnd(900)`→暂停状态下位置到 900±25 ms；点击“继续”→`playing` 且位置继续前进；点击“下一首”→第 2 首 `tone_48000_stereo.flac`，源/流 48000；finally 停止，UI 回到“空闲”。**+1: All tests passed**（2 s 测试执行）。
- 日志 `pc-audio-probe-e2e.log`（702 B，SHA-256 `B8DAD474857EDBCF21A5DF69F567CACF825F99D2C8265B44729F6D91A36E35B1`）。
- 说明：该测试实际驱动了 Flutter 按钮/滑条回调、FRB 生成的 Dart API、Cargokit 加载的 DLL 和默认 WASAPI 设备；测试夹具为 1.5 s 合成音。

## 4. 30 分钟长稳（新的 `AudioEngine`，安静增益 0.01）

- 命令：`engine_soak.exe 1800 <4 个 fixture 绝对路径>`（`native/rust_core/examples/engine_soak.rs`，使用 `AudioEngine::start_with_gain(0.01)`，循环：44.1k WAV → 48k FLAC → 96k FLAC → 44.1k MP3）。工作目录仓库根；默认输出 `扬声器 (USBAudio2.0)`，WASAPI shared，f32，2 ch。
- 进程 1801.8 s 结束；`engine_soak` DONE：`elapsed_s=1800.1 state=idle track_count=0 rebuilds=897 opens=898 reuses=299 stream_errors=0 error=""`；退出成功。
- 解析 stdout 事件：`track_start` 1,197 次；`stream_opened` 1；`stream_rebuilt` 897；`stream_reused` 299；含 error/failed/fatal 的事件 0。
- 重建间隙（`gap_ms`，897 次）：min **5.509** / avg **7.583** / max **50.994** ms，合计 6,801.782 ms；重建自身 build_ms min 4.545 / avg 6.506 / max 29.253 ms。首轮冷启动个别重建较高（50.994、32.644、28.444…），后续稳定。
- CPU/内存（CSV 每 15 s，共 119 个样本）：CPU 累计 0.17→**17.92 s**（1801.8 s 约 **0.995% 单核**）；Working Set min 15.8 / avg 18.3 / max **20.0 MB**；Private min 5.4 / max 5.5 MB（两次采样）。
- 日志与哈希：stdout `D:\toolchains\cache\pc-engine-soak.log`（675,004 B，SHA-256 `FD721CD1E3F65119B0DA345CF817750B836E5A7A57925519797E763AC061B676`）；stderr `pc-engine-soak.err`（31,203 B，SHA-256 `E582C469C453E45F503156CCF0662565AB80299580B8E1711597B8560C4D6D96`）；采样 CSV `pc-engine-soak-samples.csv`（2,612 B，SHA-256 `09A545048E200948132BAC90063ED0E876189CF682E8CC863BB066680EE2E30B`）。
- 限制：**合成夹具，非真实音频**；用 0.01 增益避免打扰本机使用者；只测默认 USB 端点；无热插拔/切换设备/回环录音；运行的是 `cargo fmt` 前的同一功能构建（格式化后已重建并跑 e2e/真实音频测试）。

## 5. 真实音频内容测试（Windows 系统音频 + 本地派生 96k）

- 测试文件（不入库）：`C:\Windows\Media\chimes.wav`（44.1k/2ch，实际系统音频）、`C:\Windows\Media\Windows Foreground.wav`（48k/2ch）、`C:\Windows\Media\Windows Print complete.wav`（44.1k/2ch）、`D:\toolchains\cache\pc-real-audio\real_96000_foreground.flac`（从 Windows Foreground 用旧开发 FFmpeg 离线重采样到 96k 的派生文件；**非原生 96k 录音**）。
- 解码检查（`pm-audio probe`，无播放）：4 个文件均 `ok=true, skipped_packets=0`；96k 派生 FLAC 为 96,000 Hz / 2ch / 2,109.354 ms / 0 skipped，SHA-256 `E0696535451E0CD9FB23351AB1B256C05A0C2828E703975633D5D68EB5CA1896`。
- `engine_soak.exe 16 <上述4文件>`（安静增益 0.01）：16.0 s 结束，**exit 0**；`opens=7, rebuilds=6, reuses=2, stream_errors=0, error=""`；发生 44,100→48,000→96,000→44,100 的完整循环两次（首轮 gap：6.540 / 8.014 / 8.884 ms；第二次 44.1→44.1 复用；后续 8.208 / 7.365 / 7.886 ms），全部在默认设备 f32/2ch 输出，曲目 4 首起始/推进正常。
- 日志：`D:\toolchains\cache\pc-real-audio-play.log`（10,050 B，SHA-256 `890F5275FFF8A0D67B08BA044B8BDB5EDED869E19696FF786A2CE5E4A69FF5B1`）、`pc-real-audio-play.err`（1,692 B，SHA-256 `49D498227A88AA3A95EE7FD8EE28431C2C85FF0C0216915F6F2C91F423CAF693`）。
- 这说明 3–5 个真实录音内容（含 22.05k 单声道/44.1k/48k 及两声道）能经同一引擎解码并在 44.1→48→96→44.1 序列输出；原生 96k 录音仍未作为真实素材验证。

## 6. 设备/缓冲与未验证边界

- 实测设备：`扬声器 (USBAudio2.0)`（默认输出；USB 音频端点）；WASAPI shared；cpal 0.18.2；f32/2ch。设备默认 480 帧缓冲（48k 时 10 ms；来自 `native/rust_core/evidence/devices.log`）。历史设备列表含 6 个端点，本轮只用默认端点；另有 Steam/NVIDIA 等端未复测。
- **没有独立验证物理扬声器可闻性**（无回环录音/人耳听音；e2e 与长稳靠流成功、回调消费/曲目推进、无流错误和 UI/FRB 快照证明）。这沿用首轮 S0-04 探针的同一限制。
- 未做/未声称：设备热插拔、默认设备切换、蓝牙/HDMI 端点、独占模式、音量 UI/EQ、跨格式 gapless、长时间暂停、UI 时钟漂移、系统休眠/音频服务重启；曲库/队列真实产品语义仍属 S1/S2。
- 当前 UI 是 S0-04 探针，不是完整产品播放页；`initialPaths` 仅测试钩子；原生文件对话框的手工自动化未覆盖（文件选择按钮存在，未做 UI 自动化点击；选择后播放路径由 e2e 钩子覆盖）。
- 真实音频提供者：Windows 系统自带 WAV；96k 派生 FLAC 仅本机缓存、不随仓库分发；没有复制用户曲库文件。

## 7. 本轮判定

- **PC-first P0 的 Windows 真实音频探针退出门：通过（lead 判定）**：工具链/FRB/Flutter 构建、真实播放/暂停/seek/下一首/停止、44.1/48/96k 切歌、30 分钟稳定、设备/间隙/CPU/内存记录、单元/集成测试均完成；证据与限制见上。
- 不移动原始 S0 的 Android 真机/LAN 端到端门；这些仍按所有者决定延后，因此“原始三项链路全部通过的 S0”仍不成立。下一片按 PC 优先计划进入 S1（PC 曲库/SQLite/队列/歌单等）。
