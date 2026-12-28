# 开源许可与第三方声明

适用版本：personal-music V1（2026-12-28）

## 1. 项目许可证（MIT）

本项目自身代码采用 MIT 许可证，版权人为 `a845742985`，年份为 2026。仓库根 [LICENSE](../../../LICENSE) 的完整原文如下：

```text
MIT License

Copyright (c) 2026 a845742985

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

MIT 许可证允许使用、复制、修改、合并、发布、分发、再许可和销售软件副本，前提是保留版权声明与许可声明；软件按“现状”提供，不附带担保。学习声明（[learning.md](learning.md)）仅说明开发目的，不构成许可证的附加限制；项目源代码仓库：<https://github.com/a845742985/personal-music>。

## 2. 第三方组件声明与 SBOM

- **第三方声明**：[THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)。按 Dart 与 Rust 分组列出名称、版本、许可证、来源、锁文件与本地许可证文本摘要，并单独列出 UNRESOLVED 项与 FFmpeg 合规章节。
- **机器可读 SBOM**：[sbom.cdx.json](../sbom.cdx.json)。CycloneDX 1.5，含 `metadata.component`、每个组件的 `bom-ref`、可用的 `purl`（无法构造时以 `pm:purl-status` 明确记为缺失）、`licenses` 与可用的锁文件哈希。状态 `ok` 时，PC FFmpeg sidecar 作为 `FFmpeg` 组件纳入 `components`（含两个二进制 SHA-256、LGPL-2.1-or-later 表达式、configure/重链接材料/源码归档属性）；Android Media3 FFmpeg 扩展不在其中。
- **当前覆盖范围**：仓库内自动发现的 Dart `pubspec.lock`（`apps/pc`、`apps/app`、`services/pc_core`、`packages/*`、`plugins/*`，含新增包）与 Rust `Cargo.lock`（`native/rust_core`、`apps/pc/rust`）；Flutter SDK 子包按 SDK LICENSE 单列；项目自有 path/workspace 包单列并适用本仓库 MIT 许可证。`cargokit` 随源码 vendored 的构建工具不随产品分发，默认不纳入。2026-12-28 S3-02 新增的纯 Dart 客户端 `packages/pm_client`（0.1.0）在 `apps/pc/pubspec.lock` 中为 `direct dev` 依赖，仅用于测试、不被 PC 应用运行时代码引用；其自身 `pubspec.lock` 中的 50 个锁定条目及其在 `apps/pc/pubspec.lock` 中的 path 组件已纳入第三方声明与 SBOM，并在 SBOM 中标记 `pm:direct-dev-only=true`。`pm_contract` 版本升至 `0.1.0-s3.02`，`pm_update@0.1.0` 随当前 `apps/pc/pubspec.lock` 纳入；本次再生成未新增第三方组件或许可证变化。
- **尚未覆盖**：Android Gradle/Maven 依赖（Media3/ExoPlayer、AndroidX、Kotlin 等）与 Android Media3 FFmpeg 扩展不由 lockfile 生成器捕获；PC FFmpeg sidecar 由合规材料核对后纳入 SBOM。Android 发布前必须用 Gradle 依赖报告补入第三方声明与 SBOM，并按第 3 节补齐 FFmpeg 扩展材料。
- **生成方式**：`scripts/generate-release-compliance.py` 只读取本机 pub/cargo 缓存与 Flutter SDK，不访问网络；Dart 许可证由 `pubspec.yaml` 的 `license` 字段或 `LICENSE*` 文本识别，Rust 读取 `Cargo.toml` 的 `license`/`license-file`，Flutter 读取 SDK LICENSE。许可证识别是工程辅助，**0 个 UNRESOLVED 不等于法律审查完成**，发布前必须由所有者人工复核。
- **如何取得许可证原文**：每个组件的实际 LICENSE 文件位于其 pub/cargo 缓存或上游包中，清单列明文件名、字节数与 SHA-256；代表性全文见 THIRD_PARTY_NOTICES.md 附录 A，FFmpeg LGPL 全文见附录 B。发布打包时需从依赖缓存复制各组件的原始许可证文本并随附；上游来源：`https://pub.dev/packages/<name>`、`https://crates.io/crates/<name>`、Flutter SDK LICENSE、FFmpeg 源码包。
- **弱 copyleft 与 GPL 扫描**：当前清单中包含 MPL-2.0 的 Symphonia 系列 crate。MPL-2.0 不是 GPL；分发二进制时需按 MPL-2.0 提供被覆盖文件的源码、许可证文本与修改说明（如适用）并保留版权声明。生成器在 Dart/Rust 依赖中未检出 GPL/AGPL/LGPL/nonfree 类表达式；原始许可证文本扫描未发现白名单外 GPL-family 正文（MPL 兼容条款中的 GPL/LGPL 引用已按白名单跳过；`sky_engine` 合并声明中 LLVM Exception 的 `GPLv2` 提及作为非阻断提示记录，需人工复核）。若后续新增，须先评估并在发布前处理。

## 3. FFmpeg 与 LGPL

FFmpeg 上游以 LGPL-2.1+ 为主，部分可选文件/功能为 GPL。本项目**只接受 LGPL 兼容构建**（当前目标为 LGPL-2.1-or-later），不启用 GPL（`--disable-gpl`）、nonfree（`--disable-nonfree`）与 version3（`--disable-version3`）。`version3`/LGPLv3 变更需所有者单独确认并更新声明。

### 3.1 PC sidecar：静态链接也必须提供可重链接材料

PC 端 FFmpeg 作为独立进程的 sidecar 使用，当前构建为静态链接（`--enable-static --disable-shared`）。静态链接不免除 LGPL 义务：发布包含 `ffmpeg.exe`/`ffprobe.exe` 的版本时，必须随发布物提供对应源码与可重链接材料（不接受仅“书面要约”），至少包括：

- `compliance/source/ffmpeg-<版本>/`：完整源码与构建树（含目标文件、静态库与生成的配置）及原始源码归档；
- `compliance/relink/libs/`、`compliance/relink/include/`：安装的 FFmpeg 静态库与头文件；
- `compliance/relink/ffmpeg-link-command.txt`、`compliance/relink/relink-ffmpeg.sh`：精确链接命令与重链接脚本；
- `compliance/config/`：configure 参数、`config.h`、构建/重链接日志与版本输出；
- `compliance/licenses/`：FFmpeg 许可证文本（`LICENSE.md`、`COPYING.LGPLv2.1` 等）。

若某发布物改为动态链接 DLL，则须随附对应 DLL、许可证文本与相应源码/可重链接材料，并同步更新第三方声明；静态与动态两种方式的合规义务都需要实际材料，不能只给链接或书面承诺。

### 3.2 Android Media3 FFmpeg 扩展

Android 端若启用 Media3 FFmpeg 扩展，为静态链接进 APK 的原生库，须按同样要求另行收集并随 Android 发布物提供可重链接材料（源码、目标文件/静态库、链接命令、configure 与许可证文本），并并入第三方声明与 SBOM。PC 端 `--ffmpeg-compliance-dir` 的检查只覆盖 PC sidecar，不覆盖 Android 扩展。

### 3.3 当前构建记录与材料位置

- 实际 FFmpeg 版本、configure、启用的解码器/解复用器/协议、二进制 SHA-256、材料检查结果与待补项，以随发布物提供的 [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) 第 7 节为准；FFmpeg LGPL-2.1 全文见其附录 B。
- FFmpeg 对应源码可从 <https://ffmpeg.org/releases/> 获取，并随发布物料提供；本项目仓库中的 `scripts/build-ffmpeg-sidecar.ps1` 记录 PC sidecar 的构建流程。
- 材料缺失、检查未通过或状态为待补时，不发布包含 FFmpeg sidecar 或 Android FFmpeg 扩展的构建物；上游材料包中附带的 `COPYING.GPLv2`/`COPYING.GPLv3` 是 FFmpeg 源码树的组成部分，不代表本项目启用了 GPL 组件。
- **IJG/libjpeg 致谢**：FFmpeg 上游 `LICENSE.md` 对取自 libjpeg 的文件（如 `libavcodec/jfdctfst.c`、`libavcodec/jfdctint_template.c`、`libavcodec/jrevdct.c`）要求在随程序文档中致谢 IJG 并说明修改。发布物随附 `compliance/licenses/LICENSE.md` 原文并保留该致谢；当前构建脚本不对 FFmpeg 上游源码打补丁（仅 configure/make）。若未来修改 FFmpeg 源码，须在发布说明中列明修改并继续保留 IJG credit。

## 4. 商标与无隶属关系

Windows、Android、GitHub、Flutter、FFmpeg、Media3、Symphonia 等名称与商标归各自权利人所有。本项目与上述主体无隶属、合作或背书关系，不使用其标识暗示认可。

## 5. 更新与联系

许可证与第三方声明随版本更新，并随发布物提供。PC 端关于页已提供学习声明、免责声明、隐私说明、本文件及完整 `THIRD_PARTY_NOTICES.md` 的离线副本（随安装包 `assets/legal` 打包），Android 端应用内入口待接入；若应用内入口不可用，以随发布物或仓库 `docs/release/legal/` 中的文档为准。发现遗漏或错误，可通过项目 GitHub 仓库的 Issues 反馈（公开页面，请勿提交敏感信息）。本文件不是法律意见。

相关文档：[学习声明](learning.md)、[免责声明](disclaimer.md)、[隐私说明](privacy.md)、[第三方组件声明](../THIRD_PARTY_NOTICES.md)、[SBOM](../sbom.cdx.json)。
