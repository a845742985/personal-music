# S0 环境快照（2026-12-25）

> 采集时间：2026-12-25 09:34–10:00，后续在 11:00 前后更新（Asia/Shanghai）。这是本轮实际安装与验证的结果，不是计划中的目标环境。

## 已安装并验证

| 组件 | 版本 | 本机路径 | 证据 |
| --- | --- | --- | --- |
| Flutter | 3.50.4 stable（2026-12-18） | `D:\toolchains\flutter\flutter` | `flutter --version`；`flutter doctor -v`：Flutter ✓ |
| Dart | 3.14.4 stable | `D:\toolchains\flutter\flutter\bin\dart.exe`（独立 SDK 在 `D:\toolchains\dart-sdk\dart-sdk`） | `dart --version` |
| Rust | 1.101.0 GNU 目标 | `D:\toolchains\rust` | `rustc --version`、`cargo --version`、`rustup show active-toolchain` |
| Rust 链接器 | sysroot 自带 rust-lld | `D:\toolchains\rust\rustup\toolchains\stable-x86_64-pc-windows-gnu\lib\rustlib\x86_64-pc-windows-gnu\bin\rust-lld.exe` | 用 `-C linker=...rust-lld.exe` 编译并运行 hello 成功（exit=0） |
| JDK | Microsoft OpenJDK 17.0.21.1 | `D:\toolchains\jdk17\jdk-17.0.21.1+2` | `java -version` |
| Android SDK | platform android-36、build-tools 36.0.0、platform-tools 37.0.3、NDK 28.2.13676358（Flutter 构建时自动下载） | `D:\toolchains\android-sdk` | `sdkmanager --list_installed`；licenses 已全部接受；S0 源码不使用 NDK |
| Rust 组件 | rustfmt、clippy（GNU 目标） | rustup 组件 | 从 `static.rust-lang.org` 安装成功；`cargo fmt --check`、`cargo clippy --all-targets -- -D warnings` 通过 |
| 构建期 binutils | MSYS2 mingw-w64-x86_64-binutils 2.47-5 及依赖（仅 GNU raw-dylib 需要） | `D:\toolchains\cache\msys2-dlltool\root\mingw64\bin` | `as.exe --version`、`dlltool.exe --version` 可用；不是产品依赖 |
| adb | 37.0.3（系统另有旧版 37.0.1 在 D:\android） | `D:\toolchains\android-sdk\platform-tools\adb.exe` | `adb devices -l` 返回空列表 |
| 开发用 FFmpeg | 2018 旧构建 N-92722（仅夹具编码，不发布） | `D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe` | `ffmpeg -version`；不是产品 sidecar |
| Git / Node | 2.54.0 / 24.15.0 | D:\git / D:\nodeJs | `git --version`、`node --version` |
| 构建内存/路径设置 | Gradle JVM `-Xmx4G -XX:MaxMetaspaceSize=1G`；`android.overridePathCheck=true` | `apps/app/android/gradle.properties` | 最终 APK 构建通过；路径开关为 AGP 中文路径兼容（实验性），不改变产物逻辑 |

## 当前缺口（阻塞或部分阻塞）

- **无管理员权限**：未安装 Visual Studio / MSVC C++ 工具链 / Windows SDK / CMake。`flutter doctor -v` 明确：`Visual Studio not installed`，无法构建 Flutter Windows 桌面应用。
- **Rust 使用 GNU + rust-lld 探针工具链**，不是计划锁定的 Windows MSVC 工具链；只用于本轮控制台音频可行性探针。
- **adb 无连接真机**：无法完成 S0-05 的真机安装、通知/锁屏/媒体键、后台/熄屏 5 分钟、Activity 被杀后服务存活验证。
- **网络**：`flutter doctor` 的 Network resources 对 maven.google.com、github.com 检查超时；Gradle/Media3 依赖下载可能阻塞。直接访问 github.com 443 不通，git fetch 走 `gh-proxy.com` 镜像。
- **Windows 防火墙入站放行/首次提示**尚未实测（无管理员，还需真实手机）。
- **CMake/Ninja**未安装；即使有 MSVC，也需要继续补齐。NDK 28.2 已由 Flutter 3.50.4 构建自动下载（约 2.1GB 解压后），但 Flutter Windows 仍需要 MSVC + CMake。

## 磁盘余量（采集时）

| 盘 | 余量 | 说明 |
| --- | --- | --- |
| C: | 22.6 GB | 系统盘，未安装 VS/SDK |
| D: | 70.0 GB | 工具链落点 |
| E: | 16.2 GB | 仓库所在盘，仅放小型源码/文档 |
| F: | 72.9 GB | 未使用 |

工具链下载缓存 `D:\toolchains\downloads` 中 Flutter 1.87 GB、Dart 231 MB、JDK 188 MB、Android cmdline-tools 143 MB；用完可清理。没有完整 MinGW/GCC；只安装了 MSYS2 binutils 2.47-5 作为 Rust GNU raw-dylib 的构建期 `dlltool/as` 工具（`D:\toolchains\cache\msys2-dlltool\root\mingw64\bin`），不是产品依赖。Gradle 9.5、AGP 9.3.1、Kotlin 2.4.20、Media3 1.11.2 与 Flutter arm64 引擎缓存均在 `D:\toolchains\cache`。

## 如何复现当前会话环境

本机执行策略为 RemoteSigned，需 Bypass 后再 dot-source；`scripts/env.ps1` 已改为 ASCII 注释（原 UTF-8 中文注释在 Windows PowerShell 5.1 下会吞掉下一行，QA 发现后修复）。已实测：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; rustc --version; cargo test --manifest-path native\rust_core\Cargo.toml"
# 或在本会话中：
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
. .\scripts\env.ps1
flutter --version
cargo --version
adb devices -l
```

该脚本中的路径是本机专用；CI 应锁定版本而不是复用本机绝对路径。

## 验证边界

- 2026-12-25 的 Flutter/Android/APK 实测结果见 [Android 构建复核](2026-12-25-android-verification.md)；Dart/Rust 见 [开发记录](../开发记录/README.md) 与 [S0 证据索引](S0.md)。
- MSVC/CMake、真实 Android 设备、Windows 防火墙与 CI 远端仍未验证。

## PC-first 更新（2026-12-25 约 12:10 +08:00，覆盖上文“无 MSVC”的状态）

- 用户通过一次 UAC 授权完成安装：Visual Studio Build Tools 2022 17.14.47（VCTools 工作负载 + CMake 组件）到 `D:\toolchains\vs2022-buildtools`，MSVC 14.44.35207、Windows SDK 10.0.26100、CMake 3.31.6、Ninja 1.12.1；约 3.43 GB。`flutter doctor -v` 的 Windows 项已绿色。
- Rust 默认切换为 `stable-x86_64-pc-windows-msvc`；旧 GNU 探针工具链已卸载（Cargokit 按工具链列表选 stable，保留 GNU 会错用 mingw）。MSVC 下 `native/rust_core` 40 tests 通过。
- FRB 2.13.0 codegen 已放在 `D:\toolchains\flutter_rust_bridge_codegen\v2.13.0`；`apps/pc` 已接入本地 `pm_bridge` 桥接 crate + Cargokit。详细证据见 [PC 工具链与 FRB 接入验证](2026-12-25-pc-toolchain.md)。
- `scripts/env.ps1` 现为 MSVC-only（不再设置 GNU RUSTFLAGS；加入 CMake/Ninja/FRB 路径与 `PM_CARGOKIT_TARGET_DIR=D:\pc-cargokit`）；本机构建请用 `scripts/pc-build.ps1`（通过 subst ASCII 盘 P: 规避本机中文路径的 MSBuild/CMake 重跑乱码；首次真正 clean 构建 exit 0）。
- 后续（约 12:17–13:05）已完成真实音频引擎经 FRB 接入、探针 UI、播放/暂停/seek/下一首/停止 e2e、真实系统音频序列与新引擎 30 分钟长稳；PC-first P0 通过（带限制），详见 [PC 音频探针验证](2026-12-25-pc-audio-probe.md)。`apps/pc` 当前已不是 quickstart demo。仍未完成：P1/S1 产品曲库与队列、Windows release/安装包、Android 真机/LAN、CI 远端。"
