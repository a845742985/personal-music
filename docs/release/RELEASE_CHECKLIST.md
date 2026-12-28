# S5-03 发布打包与人工放行清单（Release Checklist）

> 状态（2026-12-28）：**未完成 / 不可放行**。本清单用于 S5-03 打包与人工放行逐项核验；勾选项只有在对应证据归档后才可勾选。
> 生成器的 `--strict` PASS 仅覆盖 Dart/Rust 锁定依赖与 PC FFmpeg sidecar；Android Gradle/Maven、Android Media3 FFmpeg 扩展、正式下载页/Android 发布资产、发布资产 SHA256SUMS、法务审核等仍需完成。PC 端关于页离线法律文档已接入（内容仍需法务复核）；S3-02 重生成后的 327 组件版固定 1.5 schema 已由 R1b 复跑通过（jsonschema 4.26.0，`validation_errors=0`），候选 0.5.0+5 再生成的 327 组件版亦由 R2 复核通过（0 错误）；后续发布版本变更后仍需重跑。
> 2026-12-28 更新（task-21 + lead 验证）：Windows 打包工具已准备，合成 Runner 干跑通过；Inno Setup 7.1.1 许可已记录（D4）；lead 随后在干净 worktree `@a9f8e61` 完成真实 Release 构建（0.4.0+4）、真实安装器产出（65,859,103 B，SHA-256 `d9df0e14…27be`，未签名）与独立测试目录静默安装/卸载验证。**仍未完成**：带 tag 的正式发布、干净 Win11/标准用户、签名/SmartScreen、版本资源补丁应用（零补丁已验证）与最终双端 SHA256SUMS（R2 候选的覆盖升级/已安装 exe 启动/数据保留见下条）；详见 F 节、[WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md)、[打包证据](../evidence/2026-12-28-windows-packaging.md) 与 [安装验证](../evidence/2026-12-28-windows-install-validation.md)。
> 2026-12-28 更新（S3-02）：PC 端库/歌单/生产流 HTTP、`pm_client`、内嵌远程访问宿主（默认关闭；默认回环、显式允许 LAN；PIN/会话仅内存；设置页解除会话）与配对管理已实现；`pm_client` 作为 `apps/pc` dev 依赖进入 lockfile，`pm_contract` 升至 `0.1.0-s3.02`。生成器已重跑 `--strict` PASS（326 锁定组件 + FFmpeg = 327 SBOM 组件）；R1b 已将 `jsonschema 4.26.0` 仅装到临时目录并下载固定 commit schema 复跑 327 组件版：`validation_errors=0`。`privacy.md`/`licenses.md` 已按远程访问与写回/上传后端实现更新并同步到 `apps/pc/assets/legal`。Android/App 侧、真机/LAN 物理网络未验收，仍非正式发布；详见[合规证据](../evidence/2026-12-28-s3-02-release-compliance.md)。
> 2026-12-28 更新（R2 候选 0.5.0+5）：在干净树 `@68ff4a0` 完成真实 Release 构建（exit 0，91.8 s；exe FileVersion/ProductVersion 0.5.0+5、四段 0.5.0.5，SHA-256 `1ad4d51b…92f9`）与未签名候选安装器打包（`personal-music-0.5.0-windows-x64-setup.exe`，66,072,244 B，SHA-256 `b8f22804…5fc17`，`-SkipBuild`，未用 `-AllowDirty`/`-RequireTag`），并在独立测试目录完成 0.4.0+4→0.5.0+5 同目录静默覆盖升级（exit 0）、旧/新已安装 exe 启动（主窗口出现并存活≥5 s）、默认数据目录哨兵+有效空库 DB 保留（升级、启动、卸载后哈希一致）与静默卸载（exit 0，测试安装目录删除）。证据：[候选安装演练](../evidence/2026-12-28-pc-install-drill.md)。**仍为候选，非带 tag、非正式发布**；未做 clean Win11/标准用户、快捷方式、签名/SmartScreen、界面内播放/关于页/更新检查真实网络、默认数据目录启动（启动用 `PM_PC_DATA_DIR` 隔离目录）与 Android/双端 SHA256SUMS。

## A. 许可证与声明

| # | 检查项 | 要求 | 当前状态（2026-12-28） | 证据 / 命令 | 状态 |
| --- | --- | --- | --- | --- | --- |
| A1 | 仓库 LICENSE | MIT 原文、版权人/年份、根 LICENSE 校验 PASS | 已校验 PASS；根 LICENSE 未改 | [LICENSE](../../LICENSE)；生成器输出 `LICENSE check: PASS` | [x] |
| A2 | 学习声明、免责声明、隐私说明、开源许可与第三方声明 | 四份法律文本随发布物提供；与实现一致；发布前法务/所有者复核 | 文件已提供；privacy 已补远程访问（默认关闭、回环/显式 LAN、PIN/令牌仅内存、解除会话、`remote_access.json`、无遥测/中转）并修正写回/离线副本措辞；licenses 已补 `pm_client` 覆盖与离线副本现状；仍需发布前所有者/法务复核 | `docs/release/legal/{learning,disclaimer,privacy,licenses}.md` | [ ] |
| A3 | 第三方声明（THIRD_PARTY_NOTICES） | Dart/Rust 锁定依赖完整、UNRESOLVED 0、许可证/版权摘要、FFmpeg 章节、附录全文 | 已按 S3-02 lockfile 重新生成（2026-12-28）；`--strict` PASS；326 锁定组件（第三方 317 + 项目自有 9）+ 1 FFmpeg；新增 `pm_client@0.1.0`（direct dev）、`pm_update@0.1.0` 与 `pm_contract@0.1.0-s3.02`；**不含 Android Gradle/Maven 与 Android Media3 FFmpeg 扩展** | [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)；生成命令见 README §3 | [ ] |
| A4 | SBOM | CycloneDX 1.5；Dart/Rust 组件 + FFmpeg PC 组件；固定 1.5 schema 0 错误；Android 依赖另补 | 已重新生成；327 组件（326+FFmpeg）；固定 1.5 schema 已复跑通过：`validation_errors=0`（R1b，jsonschema 4.26.0，临时目录依赖/固定 commit schema；SBOM 未改）；325 组件版此前亦 0 错误；Android 未覆盖 | [sbom.cdx.json](sbom.cdx.json)；[tools/validate_sbom_schema.py](tools/validate_sbom_schema.py)；README §5 | [ ] |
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
| C3 | 根 README/下载说明 | 增加 docs/release 合规入口、更新检查 GitHub API 联网披露、Windows 未签名披露、SHA-256 下载核对、Android APK/版本说明 | **部分（C-05 未关闭）**：根 README 已于 2026-12-28 增加发布/合规链接、“下载、校验与更新检查”节（未签名、SHA-256 核对、联网/更新披露）与未完成限制；本次补充 S3-02 的 `pm_client` 与内嵌远程访问宿主（默认关闭、未真机/非正式发布）说明；仍无正式下载页、Android APK/版本说明与法务确认；生成器 README 检查已为 PASS（非门禁） | README §7 第 2 项；生成器 `README check: PASS` | [ ] |

## D. 发布资产、工具与人工门禁

| # | 检查项 | 要求 | 当前状态（2026-12-28） | 证据 / 命令 | 状态 |
| --- | --- | --- | --- | --- | --- |
| D1 | 关于页离线法律文档嵌入 | 应用内提供四份法律文档离线副本（S5-01） | **已接入（PC2）**：PC 关于页离线提供四份法律文本及完整 `THIRD_PARTY_NOTICES.md` 副本；本次已同步更新 `apps/pc/assets/legal`（与 docs/release 一致，`sync-legal-assets.py --check` 通过）；Android 端入口待接入；内容法务复核见 A2/D8 | README §7 第 3 项；legal/privacy.md §10；legal/licenses.md §5；[PC2 关于页/更新证据](../evidence/2026-12-28-pc2-about-update.md)；[合规证据](../evidence/2026-12-28-s3-02-release-compliance.md) | [x] |
| D2 | S4 标签写回 | 上传/标签写回与写回前备份按发布实现落地并复核隐私文案 | **后端已实现，PC 未接标签编辑 UI**：WB-A/B/C/D、FRB 适配器与 HTTP 后端已实现并测试；PC 设置页已有上传任务界面；PC 标签编辑 UI 属 1.x 未接入；`privacy.md` §4/§5 已按写回后端与临时副本/写回前备份机制更新；仍需发布前法务/最终实现复核 | legal/privacy.md §4/§5；[WB-C](../evidence/2026-12-28-wb-c-crosslayer.md) | [ ] |
| D3 | 更新检查 U-02 对齐 | 隐私说明/PRD 与核心对限流暂停期间手动检查的行为一致 | **待所有者/相关任务决定**；本任务未改行为或结论 | README §7 第 5 项 | [ ] |
| D4 | Inno Setup 许可记录 | Windows 安装包工具 Inno Setup 的许可与再分发条款记录到发布清单 | **已记录**：Inno Setup 7.1.1 x64（官方 GitHub Release `is-7_1_1`，2026-10-28；安装包 SHA-256 `8a5a6711...`；Authenticode Valid，发布者 Pyrsys B.V.；`ISCC.exe --version`=7.1.1；安装于 `D:\toolchains\inno-setup`）。`license.txt` 允许任何目的使用/修改/再分发（保留声明）；7.1.1 编译器未购商业许可时输出 `Non-commercial use only`，官方要求商业用户（年收入 > USD 5000 等）购买许可；本项目为个人非商业 MIT 项目，按非商业模式使用，若未来商业分发需所有者再评估/购买 | WINDOWS_PACKAGING §2；证据 §2 | [x] |
| D5 | 发布资产 SHA256SUMS | 为最终发布包（APK/安装器/合规材料包/SBOM/声明等）生成并公示 SHA-256 | **部分准备**：`package-windows.ps1` 干跑已生成并校验 Windows 安装器行（见证据）；**最终双端 Release SHA256SUMS 仍未生成**，需真实构建后合并 Windows setup、Android APK 与其它发布资产 | WINDOWS_PACKAGING §4–§5；证据 | [ ] |
| D6 | 未签名披露与下载指引 | 官方下载渠道、Windows 安装包未签名提示、SHA-256 核对、首次更新检查说明 | **部分（C-05 未关闭）**：根 README 已补未签名/SHA-256 核对/更新检查说明；仍无正式官方下载渠道/发布页与法务确认；安装器内说明页/文档已含未签名披露与核对指引，脚本输出也警告；未签名安装器已静默安装/卸载验证（非正式发布） | README §7 第 2 项；WINDOWS_PACKAGING §8 | [ ] |
| D7 | SBOM schema 复核 | 固定 CycloneDX 1.5 tag/commit 与文件 SHA-256，使用工具复跑；记录 jsonschema 版本与结果 | 已完成：325 组件版此前 0 错误；2026-12-28 R1b 对 327 组件版复跑通过（jsonschema 4.26.0，`validation_errors=0`，固定 commit/SHA-256、依赖与 schema 在临时目录）；发布版本/SBOM 变更后仍必须按 README §5 复跑并留证 | [tools/validate_sbom_schema.py](tools/validate_sbom_schema.py)；README §5 | [ ] |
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
- 2026-12-28 S3-02 实际执行记录：`python scripts/generate-release-compliance.py --out-dir docs/release --strict`（默认缓存参数；Python 3.12.14）退出码 0、`STRICT GATE: PASS`；SBOM 固定 1.5 schema 由 R1b 复跑通过（327 组件版，`validation_errors=0`，jsonschema 4.26.0 装于临时目录），详见[合规证据](../evidence/2026-12-28-s3-02-release-compliance.md)。
- 2026-12-28 R2 候选 0.5.0+5 实际执行记录：干净树 `@68ff4a0` 上 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File P:\scripts\pc-build.ps1 -Release -PmVersion 0.5.0 -PmBuild 5`（exit 0，91.8 s）→ `powershell.exe -NoProfile -ExecutionPolicy Bypass -File P:\scripts\package-windows.ps1 -Version 0.5.0 -Build 5 -SkipBuild -RunnerDir P:\apps\pc\build\windows\x64\runner\Release -OutputDir D:\toolchains\cache\pm-s3-02-candidate-dist`（exit 0）；安装/覆盖升级/启动/卸载演练 exit 0，日志在 `D:\toolchains\cache\logs\pc-s3-02-candidate-0.5.0-*.log`，详见[候选安装演练](../evidence/2026-12-28-pc-install-drill.md)。未打 tag、未正式发布。

```powershell
# 3) Windows 打包（真实发布；前置与最终演练见 docs/release/WINDOWS_PACKAGING.md §4/§11）
#    pubspec/SBOM 先更新为 X.Y.Z+N 并重新生成；工作区干净；tag vX.Y.Z 指向 HEAD
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\package-windows.ps1 `
  -Version <X.Y.Z> -Build <N> -RequireTag

# 4) Windows 打包干跑（合成 Runner；只用于验证脚本/安装器结构，产物不是发布物）
#    实际命令与结果见 docs/evidence/2026-12-28-windows-packaging.md
```

## F. Windows 安装器打包（S5-03，2026-12-28 准备）

| # | 检查项 | 要求 | 当前状态（2026-12-28） | 证据 / 命令 | 状态 |
| --- | --- | --- | --- | --- | --- |
| F1 | Inno Setup 工具与许可 | 官方/可信来源、版本/哈希/签名核验、D 盘安装、许可记录、ISCC 路径确认 | **已完成**：7.1.1 x64 安装到 `D:\toolchains\inno-setup`，哈希/签名/版本核验通过；D4 已记录 | WINDOWS_PACKAGING §2；证据 §2 | [x] |
| F2 | 打包脚本与 .iss | ASCII-only/PS 5.1；`-Version`（必填，无开发版默认）/`-Build`/`-OutputDir`/`-SkipBuild`/`-SkipInstallerCompile`/`-Sign` 接口；构建前后校验 runner/ffmpeg/SBOM/合规；组装暂存；ISCC 编译；SHA256SUMS；失败非零退出并清理 | **工具与干跑通过**：PS 语法解析通过；9 项参数负向 + 5 项打包负向通过；合成 Runner 干跑（`lzma2/fast`）暂存 12,050 文件/242.6 MB，编译 77,400,658 B 安装器，版本 0.4.0+4/0.4.0.4，未签名，SHA256SUMS 校验一致；`-SkipInstallerCompile` 保留暂存路径通过 | scripts/package-windows.ps1、scripts/installer/personal-music.iss；证据 §4–§6 | [x]（仅工具/干跑） |
| F3 | 版本资源注入 | exe/安装器版本与 tag/build 一致；推荐零补丁（`--build-name/--build-number`）；可选补丁是否应用由 lead 决定 | **零补丁已验证（候选）**：`pc-build.ps1 -Release` 在干净 worktree `@a9f8e61`（0.4.0+4）与干净树 `@68ff4a0`（候选 0.5.0+5）真实构建成功，exe `0.4.0+4`/`0.4.0.4` 与 `0.5.0+5`/`0.5.0.5`；可选补丁 `docs/release/windows-version-resource.patch` 未应用，`git apply --check` 与临时 RC 编译通过；打包脚本强制校验版本。正式发布前仍需在 tag 上验证版本一致 | WINDOWS_PACKAGING §7；[候选安装演练](../evidence/2026-12-28-pc-install-drill.md) §2 | [ ] |
| F4 | 发布版本元数据/合规再生成 | `apps/pc/pubspec.yaml` 与 SBOM 根版本为 `X.Y.Z+N`；tag `vX.Y.Z`；干净工作区；compliance `--strict` 与 schema 校验重跑 | **候选元数据已准备但未打 tag**：提交 `68ff4a0` 将 `apps/pc/pubspec.yaml`/SBOM 根版本准备为 `0.5.0+5`（327 组件，SBOM sha256 `aa5341b1…038c`）；该提交说明记录 `--strict` PASS、schema 0 错误，本任务复跑固定 1.5 schema 亦 `validation_errors=0`；构建/打包时工作树 clean @`68ff4a0`。**未创建 tag `v0.5.0`**，正式发布前仍须打 tag、按 tag 重建并复跑生成器/schema | [候选安装演练](../evidence/2026-12-28-pc-install-drill.md) §1/§2；WINDOWS_PACKAGING §3/§11 | [ ] |
| F5 | 真实 Release 构建与打包 | 在干净 tag 上执行 `package-windows.ps1 -RequireTag`；产出 `dist/personal-music-X.Y.Z-windows-x64-setup.exe` + `SHA256SUMS.txt`；记录产物大小/SHA-256/日志 | **部分完成（候选 0.5.0+5，未带 tag）**：干净树 `@68ff4a0` 以 `pc-build.ps1 -Release -PmVersion 0.5.0 -PmBuild 5` 真实构建（exit 0，91.8 s）；以 `package-windows.ps1 -Version 0.5.0 -Build 5 -SkipBuild -RunnerDir ... -OutputDir D:\toolchains\cache\pm-s3-02-candidate-dist`（未用 `-AllowDirty`/`-RequireTag`）产出 `personal-music-0.5.0-windows-x64-setup.exe`（66,072,244 B，SHA-256 `b8f22804…5fc17`，未签名）与本地 `SHA256SUMS.txt`（仅 Windows 行）。仍**未**在 tag 上执行 `-RequireTag` 正式发布流程 | [候选安装演练](../evidence/2026-12-28-pc-install-drill.md) §2/§3 | [ ] |
| F6 | 安装/升级/卸载实测与数据保留 | 干净 Win11 x64：核对哈希→未签名安装→无管理员/UAC→快捷方式→启动→无 env 下 APE/Opus 使用随包 ffmpeg→关于/法律页→卸载保留 `%LOCALAPPDATA%\personal-music`/媒体库/下载/上传/写回备份→上一版覆盖升级数据保留 | **部分完成（测试目录候选演练）**：旧版 0.4.0+4 静默安装到 `D:\toolchains\cache\pm-upgrade-drill`（exit 0，12,066 文件/303,149,629 B）；在默认 `%LOCALAPPDATA%\personal-music`（原不存在）放入哨兵+夹具 `library.sqlite`（SQLite 有效，13 表、空库）+空 `covers\` 封面哨兵；旧 exe 启动（PID 28132，主窗口 0.85 s 出现，标题 `personal_music_pc`，存活≥5 s）；0.5.0+5 覆盖安装同一目录（exit 0，12,066 文件/307,091,730 B），exe 版本由 0.4.0.4 变为 0.5.0.5、SHA-256 由 `d928104e…bba9` 变为 `1ad4d51b…92f9`；新 exe 启动（PID 24388，主窗口 0.58 s 出现，存活≥5 s）；升级/启动/卸载后默认数据目录 3 文件哈希均与基线一致；静默卸载 exit 0、测试安装目录删除；演练创建的默认/隔离数据目录已清理。[证据](../evidence/2026-12-28-pc-install-drill.md)。**未做**：干净 Win11/标准用户/UAC、快捷方式（本次 `/NOICONS`）、签名/SmartScreen、UI 播放/关于页/法律页/更新检查、无 env 下 APE/Opus 随包 ffmpeg、真实曲库、不设 `PM_PC_DATA_DIR` 的默认数据目录启动（本次 exe 启动用隔离目录，默认目录仅做安装器数据保留哨兵）；运行目录为测试目录而非 `%LOCALAPPDATA%\Programs` | [候选安装演练](../evidence/2026-12-28-pc-install-drill.md)；[旧安装验证](../evidence/2026-12-28-windows-install-validation.md) | [ ] |
| F7 | 最终 SHA256SUMS 与下载披露 | 完整 `SHA256SUMS.txt` 覆盖 Windows setup + Android APK 等全部发布资产；下载页/根 README 含未签名、SHA-256 核对、更新检查披露（C-05 关闭） | **未完成**：脚本只写 Windows 行；根 README 下载/未签名/SHA-256/更新说明已补文本（2026-12-28），但正式下载页/Android APK/版本说明与法务确认未产出；最终双端 SHA256SUMS 未生成 | D5/D6/C3；WINDOWS_PACKAGING §5/§8 | [ ] |
| F8 | 代码签名（可选，默认否） | 默认不签名并如实披露；如所有者提供证书，按接口签 Setup/卸载器并验证；密钥不入库/日志 | **未配置证书**：默认未签名已验证（`NotSigned`）；`-Sign` 接口与 .iss 预处理验证通过但未用真实证书测试；安装后的 exe/DLL/ffmpeg 未纳入签名 | WINDOWS_PACKAGING §8；证据 §6 | [ ]（默认路径须由所有者确认“不签名并披露”） |
| F9 | 每组件许可证原文包（A5） | `docs/release/license-texts/` 随包复制到 `licenses/third-party-texts` | **未提供**：目录不存在，脚本告警但不阻断；发布前必须补齐或由所有者裁定 | A5；证据 §5 | [ ] |
