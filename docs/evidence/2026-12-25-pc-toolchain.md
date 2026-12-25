# PC 工具链安装与 FRB 接入验证（2026-12-25 后续）

> 执行：lead 主会话 + 用户 UAC 提权；时间约 11:44–12:10 +08:00｜本文件记录 P0 的工具链与 FRB 桥接里程碑；成稿时尚未接真实音频引擎/产品 UI。后续真实音频探针、UI 与 e2e/30 分钟验证见 [PC 音频探针验证](2026-12-25-pc-audio-probe.md)。

## 1. 用户授权与安装

- 所有者指示：App 测试延后，先完成 PC 端开发；并选择“我现在触发 UAC”。
- 非管理员包装 `scripts/request-pc-toolchain-install.ps1` 触发 UAC；用户点“是”后，提升的 PowerShell 运行 `scripts/install-pc-toolchain.ps1`。
- 引导器：`D:\toolchains\downloads\vs_BuildTools.exe`（4,472,472 B，SHA-256 `DE480153078779146CADDA957CF99C535A54FAF6EC23BD7BD8B419DE8C55B929`，与 winget 清单一致）。
- 安装命令参数：`--quiet --wait --norestart --installPath D:\toolchains\vs2022-buildtools --add Microsoft.VisualStudio.Workload.VCTools --add Microsoft.VisualStudio.Component.VC.CMake.Project --includeRecommended`。
- 结果：exit 0，安装路径 `D:\toolchains\vs2022-buildtools`，约 3,430.9 MB（15,051 文件）；`vswhere` 找到 VCTools。日志 `D:\toolchains\cache\logs\vs-buildtools-install.log`（855 B，SHA-256 `D582C388AE4481DCA843D2B6E40C1FF1417E7277605F22490EE7E0EE1C16083E`）。
- 实测版本：Build Tools 2022 17.14.47 / MSVC 14.44.35207 / cl 19.44.35230 / Windows SDK 10.0.26100.0 / CMake 3.31.6-msvc6 / Ninja 1.12.1。
- `flutter doctor -v`：**Visual Studio - develop Windows apps 已变为绿色**（Visual Studio 生成工具 2022 17.14.47）；Android toolchain 绿；Chrome 与 Network resources(maven.google.com 超时) 仍有警告。

## 2. Rust 与 Windows/FRB

- Rust：安装 `stable-x86_64-pc-windows-msvc`（rustc/cargo 1.101.0，rustfmt/clippy 组件均在）；设为其默认工具链。
- 卸载原 `stable-x86_64-pc-windows-gnu`：Cargokit 用 `rustup run stable`，会按安装顺序选中 GNU 而尝试 `x86_64-w64-mingw32-gcc` 链接（失败）；卸载后只剩 MSVC，Cargokit 自动选用 MSVC。旧 GNU 探针证据/日志保留在 `native/rust_core/evidence/` 为历史记录。
- 以 MSVC 重跑 `native\rust_core`：`cargo test` **40 passed / 0 failed**（fmt/clippy 组件在位；Tee 日志 `pc-rust-msvc-cargo-test.log`）。
- FRB codegen：v2.13.0 官方预编译 Windows x64 zip（4,629,161 B）下载，SHA-256 `58B949AC436440015FBAE0372F35564E88C4B5EEF119EE7B69FE80245F74D495`，与 GitHub release asset digest 一致；解压到 `D:\toolchains\flutter_rust_bridge_codegen\v2.13.0\flutter_rust_bridge_codegen.exe`，`--version` 报 2.13.0。
- `flutter_rust_bridge_codegen integrate --rust-crate-dir rust --rust-crate-name pm_bridge --no-integration-test` 在 `apps\pc` exit 0：
  - `apps\pc\rust` 新建桥接 crate `pm_bridge`（依赖 `flutter_rust_bridge =2.13.0`）；
  - `apps\pc\rust_builder` 为 Cargokit 集成插件，`pubspec.yaml` 加入 `flutter_rust_bridge: 2.13.0` 与本地 `pm_bridge`；
  - 生成 `flutter_rust_bridge.yaml`、`lib/src/rust/**`、`windows/flutter/generated_plugins.cmake` 更新；临时 `main.dart` 替换为 quickstart demo（下一步会被真实 UI 替换）。
  - 日志 `D:\toolchains\cache\logs\frb-integrate.log`（3,832 B，SHA-256 `E81F44D3B0981A426CE76DD9560591DF156DC66A54FAA26388F84513E853E896`）。
- 在 FRB 之前先验证了纯 Flutter Windows 空壳构建：`flutter build windows --debug` exit 0，48.2 s（`pc-shell-win-build.log`，SHA-256 `C7D4F0768E921AE538D6066408D187D922F291F1F7C4B91437DAC4658DB45455`）。

## 3. 本机中文路径的三处绕行（已写入仓库）

1. **Cargokit 生成 pubspec 编码**：`run_build_tool.cmd` 通过 cmd echo 把含中文工作区路径写入临时 `pubspec.yaml`，Dart 报 “Failed to decode data using encoding 'utf-8'”。在 `apps/pc/rust_builder/cargokit/run_build_tool.cmd` 开头加入 `chcp 65001 >nul`（带注释的本地修复）。
2. **Cargokit 目标目录过长/过深**：Cargo 在嵌套的 `build/windows/x64/plugins/...` 下编译 `dart-sys` 时，MSVC `cl.exe` 报 `D8050`（无法执行 c1.dll / 命令行放入调试记录失败）。`cargokit.cmake` 增加可选环境变量 `PM_CARGOKIT_TARGET_DIR` 覆盖 `CARGOKIT_TEMP_DIR`；`scripts/env.ps1` 设为 `D:\pc-cargokit`。短 ASCII 目标目录下 `cargo build` 成功。
3. **首次 clean 构建的 CMake 重跑路径乱码**：从 `E:\AI内容\GitHub项目\...` 直接 clean 构建时，MSBuild 的 CMake 重跑把路径变成乱码，报 source directory 不存在；重试才成功。改用 `subst P: <repo>` 从 ASCII 盘符构建，并在 `scripts/pc-build.ps1` 中封装（自动建立 P: 映射、先 dot-source `env.ps1`、执行 `flutter pub get` 与 `flutter build windows`）。**首次真正 clean 的 P: 构建（`flutter clean` + `pub get` + `build windows --debug`）exit 0，41.5 s**；日志 `D:\toolchains\cache\logs\pc-frb-demo-build-p-clean.log`（274 B，SHA-256 `FE7CCE2469D2973A6071CC63B842F693D61E3BC9087F1BAF16FF15FA2BDFD396`）。
- 说明：这些是**本机中文路径/工具链环境绕行**，不改变产品设计；CI/ASCII 路径环境不需要 subst 或编码补丁，但保留它们对中文本地构建无副作用。未改 Cargokit 的 Rust 构建逻辑。

## 4. 当前验证结果与边界

- `apps/pc`：`flutter analyze --no-pub` → No issues found；`flutter build windows --debug` → exit 0；生成 `build/windows/x64/runner/Debug/personal_music_pc.exe`（1,028,608 B）和 `build/windows/x64/plugins/pm_bridge/Debug/pm_bridge.dll`（886,272 B，SHA-256 `DDFB908C0F5F608699E0712CDADF9979ACF5527F6D786A301A90F7ADBCEB21CE`）。
- 截至工具链里程碑，已验证的是“Flutter Windows + 本地 Rust crate + FRB 2.13 生成物 + Cargokit 构建”可产出可执行文件；当时的 `apps/pc/lib/main.dart` 是 FRB quickstart demo。**后续（约 12:17–13:05）已完成**：真实 `AudioEngine` 暴露给 FRB、探针 UI、FRB 桥接冒烟、播放/暂停/seek/下一首/停止 e2e、真实系统音频序列和新引擎 30 分钟长稳；详见 [PC 音频探针验证](2026-12-25-pc-audio-probe.md)。
- 曾尝试启动 demo exe，但命令因 GUI 子进程句柄挂起未拿到可靠结论；该次尝试不作为运行时验收；运行时验收以上述后续集成测试为准。
- 本机重启后 subst P: 映射会消失；需用 `scripts/pc-build.ps1` 或在构建前重建。`P:` 被其它映射占用时脚本会报错。
