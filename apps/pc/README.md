# personal-music · Windows 桌面端（PC-first）

本目录是 Windows PC 端 Flutter 应用。2026-12-25 后续所有者决定 **App 测试延后、先完成 PC 端开发**；当前 **P0（工具链 + FRB + 真实音频探针）已通过（lead 判定，带限制）**，下一步进入 P1（S1 日常核心）。

**当前实现是 S0-04 探针界面，不是完整曲库/播放器**：支持选择 MP3 / FLAC / WAV 文件、选择输出设备、列表循环、加载并播放、暂停/继续、下一首、停止、进度条 seek 和状态/重建设备计数显示。

## 架构

- `native/rust_core/src/engine.rs`：线程化 `AudioEngine`（命令通道 + 快照）；复用原 S0 `Player`（Symphonia 解码 → f32 → cpal WASAPI shared；按源采样率开流，同 key 复用、异 key 重建；硬削波保护；每曲自动推进）。
- `apps/pc/rust/src/api/audio.rs`：FRB 2.13.0 API：`audioListDevices / audioPlay / audioTogglePause / audioSeekMs / audioNext / audioStop / audioSnapshot`；`lib/src/rust/**` 为生成绑定。
- `lib/audio_probe_page.dart`：探针 UI；`initialPaths` 是测试钩子（原生文件选择对话框没有自动化覆盖）。`lib/main.dart` 启动 `RustLib.init()` 并加载该页。
- 依赖 `file_selector` 的 Windows 原生文件选择；无 headless 音频；没有绑定 Android。

## 构建（本机中文路径的必需入口）

```powershell
# 仓库根目录；自动建立 subst P: 映射并加载 scripts\env.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1
# 首次干净构建（删除 P: 内 build 缓存）：
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1 -Clean
# 运行：
.\apps\pc\build\windows\x64\runner\Debug\personal_music_pc.exe
```

- 本机中文路径绕行见 [PC 工具链与 FRB 接入验证](../../docs/evidence/2026-12-25-pc-toolchain.md)：`chcp 65001`（Cargokit 临时 pubspec）、`PM_CARGOKIT_TARGET_DIR=D:\pc-cargokit`（短 ASCII target，避 cl D8050）、`subst P:`（避免 MSBuild/CMake 重跑中文路径乱码）。CI/ASCII 路径不需要 subst。
- 工具链：Flutter 3.50.4 / Dart 3.14.4；VS Build Tools 2022（MSVC 14.44、CMake 3.31.6、Ninja 1.12.1）；Rust 1.101.0 `stable-x86_64-pc-windows-msvc`；FRB 2.13.0；默认输出设备 `扬声器 (USBAudio2.0)`（WASAPI shared，f32，2ch，480 帧默认缓冲）。

## 测试

```powershell
# 通过 subst P:（或 scripts/pc-build.ps1 同款环境），cd P:\apps\pc
flutter analyze --no-pub
flutter test --no-pub                                    # 1 个纯格式单测
flutter test integration_test\audio_bridge_smoke_test.dart -d windows --no-pub  # 不发声：FRB + 设备枚举 + 空闲 UI
flutter test integration_test\audio_probe_test.dart -d windows --no-pub         # 会短时间出声：播放/暂停/seek/下一首/停止
```

P0 验证结果（详细命令、日志哈希与限制见 [PC 音频探针验证](../../docs/evidence/2026-12-25-pc-audio-probe.md)）：
- Windows debug 构建 exit 0；`flutter analyze` 0 issue；Rust 40 tests、fmt、clippy 通过。
- 桥接冒烟 1 通过；完整 e2e 1 通过（44.1k WAV 播放→暂停保持→暂停中 seek 900 ms→继续→下一首 48k FLAC→停止）。
- 新引擎 30 分钟长稳：1,800.1 s、1,197 次起播、897 次重建（avg gap 7.583 ms，max 50.994 ms）、299 次复用、0 流错误；CPU≈0.995% 单核、Working Set 15.8–20.0 MB（合成夹具、安静增益 0.01）。
- 真实系统音频（Windows Media WAV）+ 由 48k 真实音频离线重采样到 96k 的 FLAC：44.1→48→96→44.1 序列 16 s、6 次重建（首轮 gap 6.54–8.88 ms）、0 流错误。
- **未验证/限制**：物理扬声器可闻性没有回环/人耳独立确认；真实 96k 是离线派生而非原生录音；30 分钟长稳用合成夹具；未做设备热插拔/多端点/独占模式；未测音量 UI/EQ；未跑 Windows release 构建/安装包；文件选择对话框未做 UI 自动化；未做产品级曲库/队列。

## 下一步（P1 / S1）

1. S1-01：扫描文件夹、元数据/封面、SQLite schema、稳定 `track_id`、手动重扫（无自动监听）；100+ 曲目真实扫描。
2. S1-02：所有歌曲/搜索/分页/排序/自定义顺序/当前曲定位/基本专辑。
3. S1-03：队列/四模式/持久化与重启恢复；S1-04 输出设备（默认/显式/掉线）；S1-05 歌单/412/去重；S1-06 播放页/心形/加号。
4. 当前 `AudioEngine` 以整文件解码入内存，是 P0 探针实现；P1 需要按真实曲库/队列语义替换/扩展，并保留现有测试与证据。
