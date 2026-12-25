# personal-music

Windows 桌面端 + Android App 的本地优先音乐库/播放器：PC 管理本地曲库并作为唯一数据源，Android 通过自己的局域网连接 PC，播放远程曲库、管理歌单、播放本机音乐并从 PC 写回标签。项目无账号、无云同步、无项目服务器、无遥测。

> 当前阶段：**S0 骨架与声音（PC-first 进行中，S0 未通过）**。所有者已要求 App 测试延后、先完成 PC 端开发。仓库尚无正式发布物；任何未完成的能力都以[开发记录](docs/开发记录/README.md)为准，不把原型或编译通过当作真实验收。

## 当前进展（2026-12-25）

- 本地基线、MIT License、计划/PRD/开发记录已入库；远端推送因认证与网络阻塞，未完成。
- 工具链：Flutter 3.50.4 / Dart 3.14.4、JDK 17、Android SDK 36、Rust 1.101 MSVC 已落 D 盘；**VS Build Tools 2022（MSVC 14.44 / Windows SDK 10.0.26100 / CMake 3.31.6 / Ninja 1.12.1）已通过 UAC 安装，`flutter doctor` Windows 项绿色**；无 Android 真机。
- 可复核探针：Dart LAN 配对/Range 服务（106 项测试 + 真实 CLI HTTP 冒烟，含 HEAD 句柄修复）、Rust 解码/WASAPI 输出（40 项测试，默认端点真实输出、混合采样率切歌、30 分钟长稳）；Android 骨架产出 arm64 debug APK（Kotlin 12 项测试、签名/16KB 对齐核验），但未在真机运行。
- PC 端进行中：FRB 2.13.0 已接入（`apps/pc/rust` 为 `pm_bridge` 桥接 crate），`apps/pc` 可通过 MSVC 构建 Windows debug 应用；当前仍是 FRB quickstart demo，**真实音频引擎、产品 UI、真实试听与 30 分钟复核未完成**。
- 未关闭：Windows 真实音频 UI、Android 真机全部链路、手机端 LAN 流式、防火墙、远端 CI。完整边界见[开发记录](docs/开发记录/README.md)。
- **2026-12-25 后续范围调整**：所有者要求 **App 测试延后，先完成 PC 端开发**；当前按 [PC 优先开发计划](docs/开发记录/PC优先开发计划.md) 推进，MSVC/CMake 工具链缺口已解除并完成 Windows + FRB 构建验证，下一步完成 S0-04 PC 真实音频闭环，再进入 S1/S2。Android 代码保留为阶段性资产，不删除也不冒充完成。详见 [PC 工具链与 FRB 接入验证](docs/evidence/2026-12-25-pc-toolchain.md)。

## 文档入口

- [开发计划 v2.0](docs/开发计划/README.md)：范围、架构、切片与验收。
- [开发记录](docs/开发记录/README.md)：逐次开发进度、角色分工、判定与证据索引。
- [S0 证据索引](docs/evidence/S0.md)：命令、环境、日志与未验证项。
- [PRD 交互原型 v0.2](PRD/README.md)：静态原型，不是生产实现。

## 当前技术路线

- Windows：Flutter UI + Dart/shelf 本地服务 + Rust 音频核心（Symphonia、cpal、FRB）。
- Android：Flutter UI + Kotlin `MediaSessionService` + Media3 ExoPlayer；播放状态以原生服务为唯一真源。
- 共享：纯 Dart 契约/领域规则、DSP 规格与测试向量；不共享 PC 数据库 schema。

## 本地验证入口

- Dart 契约/服务：见 [pm_contract](packages/pm_contract/README.md) 与 [pc_core](services/pc_core/README.md)（`dart pub get && dart analyze && dart test`）。
- Rust 音频探针：见 [native/rust_core/README.md](native/rust_core/README.md)（当前默认 MSVC 工具链；旧 GNU 探针证据在 `evidence/`）。
- PC Windows 构建：`scripts\pc-build.ps1`（本机中文路径通过 subst P: 构建；详见 [apps/pc/README.md](apps/pc/README.md)）。
- Android 构建/插件：见 [apps/app/README.md](apps/app/README.md) 与 [plugins/android_media/README.md](plugins/android_media/README.md)。
- CI：`.github/workflows/ci.yml` 已建立但**未在远端执行**；Windows 构建 job 未在本机验证。

## 开发约束（摘要）

- 先有能听的 PC，再做手机远程、写入与发布；每个切片必须有真实证据。
- 不提交密钥、Token、证书、个人曲库或大体积构建产物。
- 测试只用复制/合成音频，不修改真实曲库。
- 未实测的设备、平台或版本缺口必须在开发记录中写明，不得写成通过。

## 许可证

MIT，版权人暂记为 `a845742985`。详见 [LICENSE](LICENSE)。
