# personal-music · Windows 桌面端（PC-first）

本目录是 Windows PC 端 Flutter 应用。2026-12-25 后续所有者决定 **App 测试延后、先完成 PC 端开发**；本目录当前处于 P0（工具链 + FRB 桥接）阶段。

**当前状态：可用 MSVC 构建 Windows debug 应用，并已接入 FRB 2.13.0 与本地 Rust 桥接 crate `pm_bridge`；`lib/main.dart` 仍是 FRB quickstart demo，真实音频引擎、产品 UI、真实试听与 30 分钟复核尚未完成。P0 未通过。**

## 已落地

- Flutter 3.50.4 / Dart 3.14.4；VS Build Tools 2022 17.14.47（MSVC 14.44.35207、Windows SDK 10.0.26100、CMake 3.31.6、Ninja 1.12.1）已安装并由 `flutter doctor -v` 识别（Windows 项绿色）。
- Rust 默认工具链 `stable-x86_64-pc-windows-msvc`；旧 GNU 探针工具链已卸载。
- `lib/src/rust/**` 为 FRB 2.13.0 生成的 Dart 绑定；`rust/` 为桥接 crate `pm_bridge`（`flutter_rust_bridge =2.13.0`）；`rust_builder/` 为 Cargokit 集成插件；`flutter_rust_bridge.yaml` 指定 `rust_input: crate::api` / `rust_root: rust/` / `dart_output: lib/src/rust`。
- 可执行文件：`build/windows/x64/runner/Debug/personal_music_pc.exe`；Rust 动态库：`build/windows/x64/plugins/pm_bridge/Debug/pm_bridge.dll`。
- 证据：[PC 工具链与 FRB 接入验证](../../docs/evidence/2026-12-25-pc-toolchain.md)。

## 构建（本机中文路径的必需入口）

```powershell
# 从仓库根目录；脚本会自动建立 subst P: 映射并加载 env.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1
# 首次干净构建：
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1 -Clean
# 发布构建（尚未验证产品发布，仅命令入口）：
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1 -Release
```

本机仓库在含中文的 `E:\AI内容\GitHub项目\personal-music`。直接在此路径 clean 构建时，MSBuild 的 CMake 重跑会把该路径变成乱码（CMake source directory does not exist）；从 `subst P:` 映射后的 ASCII 盘符构建则成功。`scripts/pc-build.ps1` 自动完成映射；如 P: 已被其他目标占用会报错。

其他本机绕行（记录在 `scripts/env.ps1` 与 `docs/evidence/2026-12-25-pc-toolchain.md`）：
- `env.ps1` 设置 MSVC、CMake/Ninja、FRB 路径，清除 GNU RUSTFLAGS，并设 `PM_CARGOKIT_TARGET_DIR=D:\pc-cargokit`（短 ASCII target 目录，避免 MSVC `cl` 的 D8050）。
- `rust_builder/cargokit/run_build_tool.cmd` 加 `chcp 65001`（生成临时 pubspec 用 UTF-8）；`rust_builder/cargokit/cmake/cargokit.cmake` 允许 `PM_CARGOKIT_TARGET_DIR` 覆盖 Cargokit cargo target 目录。
- 这些是对 vendored Cargokit 的本地环境适配，不改变 Rust 构建逻辑；CI/ASCII 路径环境不需要 subst。

## 当前代码/边界

- `lib/main.dart`：FRB quickstart（`RustLib.init()` + `greet` demo），**不是产品界面**，不要当作 S0-04 完成。
- `rust/src/api/simple.rs`：临时 `greet` 示例；下一步将替换为音频 API（设备枚举、加载/播放、暂停/继续、seek、快照）。
- `native/rust_core`：现有 Rust 解码/WASAPI 探针（40 tests，MSVC 下通过）；尚未通过 FRB 暴露给 Flutter，也未实现队列/模式的正式产品引擎。
- 未做：真实音频试听、暂停/seek、44.1/48/96k 切换的 UI 复核、30 分钟长稳复跑、安装包、release 构建、Windows 签名/更新；App/Android 测试按所有者要求延后。
- `flutter test` 还没有本目录测试；此前仅做过 `flutter analyze --no-pub` 与 Windows debug 构建。

## 下一步（P0 剩余）

1. 在 `native/rust_core` 或桥接 crate 中实现正式音频引擎（复用现有解码/输出逻辑，处理多曲目队列、设备、自动推进），通过 FRB 暴露给 Dart。
2. 用最小产品 UI 替换 quickstart demo：文件选择/曲目列表、播放/暂停、seek、输出设备、状态与错误显示。
3. 用 3–5 首真实可播放音频完成实际试听与切歌/seek/暂停验证；复跑 30 分钟长稳；把结果写入证据与开发记录。
4. P0 退出门通过后再进入 S1（扫描/曲库/SQLite、队列模式、播放列表等）。
