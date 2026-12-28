# S5-03 发布打包与人工放行清单（Release Checklist）

> 状态（2026-12-28）：**未完成 / 不可放行**。本清单用于 S5-03 打包与人工放行逐项核验；勾选项只有在对应证据归档后才可勾选。
> 生成器的 `--strict` PASS 仅覆盖 Dart/Rust 锁定依赖与 PC FFmpeg sidecar；Android Gradle/Maven、Android Media3 FFmpeg 扩展、根 README/下载说明、关于页离线嵌入、发布资产 SHA256SUMS 等仍需完成。

## A. 许可证与声明

| # | 检查项 | 要求 | 当前状态（2026-12-28） | 证据 / 命令 | 状态 |
| --- | --- | --- | --- | --- | --- |
| A1 | 仓库 LICENSE | MIT 原文、版权人/年份、根 LICENSE 校验 PASS | 已校验 PASS；根 LICENSE 未改 | [LICENSE](../../LICENSE)；生成器输出 `LICENSE check: PASS` | [x] |
| A2 | 学习声明、免责声明、隐私说明、开源许可与第三方声明 | 四份法律文本随发布物提供；与实现一致；发布前法务/所有者复核 | 文件已提供；privacy/licenses 已收紧未落地/未接入措辞；仍需发布前复核 | `docs/release/legal/{learning,disclaimer,privacy,licenses}.md` | [ ] |
| A3 | 第三方声明（THIRD_PARTY_NOTICES） | Dart/Rust 锁定依赖完整、UNRESOLVED 0、许可证/版权摘要、FFmpeg 章节、附录全文 | 已生成；`--strict` PASS；**不含 Android Gradle/Maven 与 Android Media3 FFmpeg 扩展** | [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)；生成命令见 README §3 | [ ] |
| A4 | SBOM | CycloneDX 1.5；Dart/Rust 组件 + FFmpeg PC 组件；固定 1.5 schema 0 错误；Android 依赖另补 | 已生成；325 组件（324+FFmpeg）；固定 schema 校验 0 错误；Android 未覆盖 | [sbom.cdx.json](sbom.cdx.json)；[tools/validate_sbom_schema.py](tools/validate_sbom_schema.py)；README §5 | [ ] |
| A5 | 每组件许可证原文包 | 从 pub/cargo/Flutter SDK 缓存复制各组件实际 LICENSE/AUTHORS/NOTICE 原文随发布物分发；不是只给哈希 | **未完成**：生成器只列文件名/哈希/代表性全文；需 S5-03 打包 | THIRD_PARTY_NOTICES 各组件表与附录 A/B；README §7 第 6 项 | [ ] |
| A6 | 版权/归属核验 | AUTHORS/NOTICE/版权行人工复核；多许可证组件逐个人工判定 | 版权行提取已修正；多许可证仍需人工判定 | 通知 §2、附录 C.3；README §7 第 7 项 | [ ] |

## B. FFmpeg 合规材料

| # | 检查项 | 要求 | 当前状态（2026-12-28） | 证据 / 命令 | 状态 |
| --- | --- | --- | --- | --- | --- |
| B1 | PC sidecar 构建与版本证据 | manifest、`config/ffmpeg-version.txt`、源码树名、源码归档名、实际 `-version` 一致为 9.1；manifest sha256 归档 | 已通过；实际执行 `ffmpeg.exe`/`ffprobe.exe -version`；manifest sha256 `fd7ec25a...` | 通知 §7.1；README §2/§6；证据 `2026-12-28-pc-compliance.md` | [x] |
| B2 | PC sidecar 二进制与哈希 | manifest 必填大小/SHA-256 并与实际匹配；二进制/材料在 `SHA256SUMS.txt` 中 | 已通过（ffmpeg.exe 2,935,296 B / `88fae6...`；ffprobe.exe 2,712,064 B / `263767...`；SHA256SUMS 51 条匹配） | 通知 §7；SBOM FFmpeg 组件 `hashes` | [x] |
| B3 | LGPL 政策 | 仅 LGPL-2.1-or-later 构建；`CONFIG_GPL=0`、`CONFIG_NONFREE=0`、`CONFIG_VERSION3=0`；实际版本输出含 `--disable-gpl/--disable-nonfree/--disable-version3` | 已通过 | 通知 §7.1；SBOM `pm:ffmpeg-configure` | [x] |
| B4 | PC sidecar 可重链接材料 | 发布物随附 `compliance/source/ffmpeg-9.1`（含 377 个 `.o`、静态库）、源码归档、`compliance/relink`（6 个 `.a`、143 个头文件、链接命令/脚本）、`config` 日志、许可证文本、`SHA256SUMS.txt`、`compliance/README.md` | 本机材料完整且自动检查 PASS；**尚未打包进发布资产**（仓库外材料） | README §6；通知 §7；证据 | [ ] |
| B5 | 上游 `LICENSE.md` 与 IJG 致谢 | `LICENSE.md`、`COPYING.LGPLv2.1` 原文随附；IJG/libjpeg 致谢与“未修改源码”说明（若修改则列明） | 通知/许可页已加入致谢与说明；发布物仍需携带 `compliance/licenses/LICENSE.md` 原文 | 通知 §7.2；legal/licenses.md §3.3 | [ ] |
| B6 | Android Media3 FFmpeg 扩展 | 若启用，另行收集静态链接可重链接材料（源码/目标文件、静态库、头文件、链接命令、configure、许可证）并写入通知/SBOM | **未完成（P1 阻塞）**；本轮不构建 Android，未收集，未纳入 | README §7 第 1 项；QA C-01 | [ ] |

## C. Android 与依赖范围

| # | 检查项 | 要求 | 当前状态（2026-12-28） | 证据 / 命令 | 状态 |
| --- | --- | --- | --- | --- | --- |
| C1 | Android Gradle/Maven 依赖 | Media3 1.11.2、AndroidX、Kotlin stdlib 等全部以 Gradle 依赖报告补入通知/SBOM | **未完成（P1 阻塞）**；生成器只读 pubspec.lock/Cargo.lock | README §7 第 1 项；QA C-01 | [ ] |
| C2 | 发布依赖范围拆分 | 从 lockfile 全集中按 release 依赖图拆分随包组件（排除仅 dev/test/build 依赖），生成发布级 SBOM/许可证原文包 | **未完成**；当前通知/SBOM 是 lockfile 全集（已披露 `pm:dependency-kinds`/`pm:direct-dev-only`） | 通知 §1.3；SBOM metadata `pm:dependency-scope-note` | [ ] |
| C3 | 根 README/下载说明 | 增加 docs/release 合规入口、更新检查 GitHub API 联网披露、Windows 未签名披露、SHA-256 下载核对、Android APK/版本说明 | **未完成（C-05）**；根 README 不在 task-15 修改范围；生成器 README 检查 WARN 非门禁 | README §7 第 2 项；生成器 `README check: WARN` | [ ] |

## D. 发布资产、工具与人工门禁

| # | 检查项 | 要求 | 当前状态（2026-12-28） | 证据 / 命令 | 状态 |
| --- | --- | --- | --- | --- | --- |
| D1 | 关于页离线法律文档嵌入 | 应用内提供四份法律文档离线副本（S5-01） | **未完成**；privacy/licenses 已标注“待 S5-01 接入” | README §7 第 3 项；legal/privacy.md §10；legal/licenses.md §5 | [ ] |
| D2 | S4 标签写回 | 上传/标签写回与写回前备份按发布实现落地并复核隐私文案 | **未落地**；文案已按未落地措辞处理 | legal/privacy.md §4/§5 | [ ] |
| D3 | 更新检查 U-02 对齐 | 隐私说明/PRD 与核心对限流暂停期间手动检查的行为一致 | **待所有者/相关任务决定**；本任务未改行为或结论 | README §7 第 5 项 | [ ] |
| D4 | Inno Setup 许可记录 | Windows 安装包工具 Inno Setup 的许可与再分发条款记录到发布清单 | **未记录** | README §7 第 7 项；QA C-13 | [ ] |
| D5 | 发布资产 SHA256SUMS | 为最终发布包（APK/安装器/合规材料包/SBOM/声明等）生成并公示 SHA-256 | **未生成**（当前仅有 FFmpeg 材料自身 `SHA256SUMS.txt`） | README §6；S5-03 | [ ] |
| D6 | 未签名披露与下载指引 | 官方下载渠道、Windows 安装包未签名提示、SHA-256 核对、首次更新检查说明 | **未完成**（根 README/下载说明缺失） | README §7 第 2 项 | [ ] |
| D7 | SBOM schema 复核 | 固定 CycloneDX 1.5 tag/commit 与文件 SHA-256，使用工具复跑；记录 jsonschema 版本与结果 | 已完成一次：jsonschema 4.26.0，`validation_errors=0`；发布前再复跑 | [tools/validate_sbom_schema.py](tools/validate_sbom_schema.py)；README §5 | [ ] |
| D8 | 人工复核与放行 | 所有者/法务复核许可证、版权、FFmpeg、隐私与第三方声明；S5-03 CI/人工门禁签字 | **未完成**（所有自动检查不替代人工/法律复核） | README §8；证据文件“剩余项” | [ ] |

## E. 最小复现命令

```powershell
# 1) 重新生成并跑生成器门禁
& python scripts/generate-release-compliance.py `
  --pub-cache <pub 缓存 hosted/pub.dev> `
  --cargo-registry <cargo registry src> `
  --ffmpeg-compliance-dir <ffmpeg-sidecar/compliance> `
  --out-dir docs/release `
  --strict

# 2) 固定 CycloneDX 1.5 schema 校验（需可选 jsonschema；示例路径）
$env:PYTHONPATH = Join-Path $env:TEMP 'pm-jsonschema'
& python docs/release/tools/validate_sbom_schema.py `
  --sbom docs/release/sbom.cdx.json `
  --schema-dir (Join-Path $env:TEMP 'pm-cdx15-schema') --fetch
```

- 生成器 `--strict` PASS **不能**勾选 A3/A4 的完整发布放行，也不能替代 C1/B6 的 Android 阻塞修复与人工复核。
- 当前发布门禁结论：**不通过（S5-02 未完成）**。更新本清单时将每项对应证据（通知/SBOM 哈希、材料包哈希、截图/命令输出）附到发布记录；不要只勾选无证据项。

