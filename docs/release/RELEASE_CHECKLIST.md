# S5-03 发布打包与人工放行清单（Release Checklist）

> 状态（2026-12-28）：**未完成 / 不可放行**。本清单用于 S5-03 打包与人工放行逐项核验；勾选项只有在对应证据归档后才可勾选。
> 生成器默认 `--scope release` 现覆盖 PC 发布依赖图（`apps/pc` Dart 运行期闭包 + `apps/pc/rust` normal 闭包 + PC FFmpeg sidecar）与 A5 许可证原文包；`--scope full` 保留旧全量 lockfile 审计口径（326+FFmpeg=327）。Android Gradle/Maven、Android Media3 FFmpeg 扩展、正式下载页/Android 发布资产、最终双端 SHA256SUMS、人工/法务审核等仍需完成。PC 端关于页离线法律文档已接入（内容仍需法务复核）；发布口径 146 组件与全量审计 327 组件 SBOM 均已通过固定 1.5 schema（jsonschema 4.26.0，`validation_errors=0`）；后续发布版本变更后仍需重跑。
> 2026-12-28 更新（task-21 + lead 验证）：Windows 打包工具已准备，合成 Runner 干跑通过；Inno Setup 7.1.1 许可已记录（D4）；lead 随后在干净 worktree `@a9f8e61` 完成真实 Release 构建（0.4.0+4）、真实安装器产出（65,859,103 B，SHA-256 `d9df0e14…27be`，未签名）与独立测试目录静默安装/卸载验证。**仍未完成**：带 tag 的正式发布、干净 Win11/标准用户、签名/SmartScreen、版本资源补丁应用（零补丁已验证）与最终双端 SHA256SUMS（R2 候选的覆盖升级/已安装 exe 启动/数据保留见下条）；详见 F 节、[WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md)、[打包证据](../evidence/2026-12-28-windows-packaging.md) 与 [安装验证](../evidence/2026-12-28-windows-install-validation.md)。
> 2026-12-28 更新（S3-02）：PC 端库/歌单/生产流 HTTP、`pm_client`、内嵌远程访问宿主（默认关闭；默认回环、显式允许 LAN；PIN/会话仅内存；设置页解除会话）与配对管理已实现；`pm_client` 作为 `apps/pc` dev 依赖进入 lockfile，`pm_contract` 升至 `0.1.0-s3.02`。生成器已重跑 `--strict` PASS（326 锁定组件 + FFmpeg = 327 SBOM 组件）；R1b 已将 `jsonschema 4.26.0` 仅装到临时目录并下载固定 commit schema 复跑 327 组件版：`validation_errors=0`。`privacy.md`/`licenses.md` 已按远程访问与写回/上传后端实现更新并同步到 `apps/pc/assets/legal`。Android/App 侧、真机/LAN 物理网络未验收，仍非正式发布；详见[合规证据](../evidence/2026-12-28-s3-02-release-compliance.md)。
> 2026-12-28 更新（PC12 发布合规）：生成器默认改为 PC release 依赖图并拆分（Dart 58 + Rust 87 + FFmpeg 1 = 146 个 SBOM 组件；排除 Dart 20、Rust 图内 4、Cargo.lock 平台外 80；`--scope full` 仍可复现 327 组件全量审计）；生成 A5 `docs/release/license-texts/`（146 组件/266 文件/4,051,177 B（含 11 个嵌套合法声明文件/10 个组件） + `manifest.json`，7 个 Rust crate 使用标记的标准原文回退）；`package-windows.ps1` 强制校验并复制到 `licenses\third-party-texts\` 并对暂存 SBOM/通知/manifest 复核哈希；staging 干跑通过（0.5.0+5 runner，12,331 文件/286.2 MB，未编译新安装器）。A3/A4/A5/C2/D7/B4/B5/F9 据此勾选；A2/A6/D8、C1/B6、C3/C-05、F4/F5/F6/F7/F8、正式发布与干净 Win11 等仍未关闭。证据：[PC12 合规证据](../evidence/2026-12-28-pc12-compliance.md)。
> 2026-12-28 PC12 收口补充（lead）：A5 clean-checkout 稳定性修复（`.gitattributes` 对 `license-texts/** -text`、sbom/notices/legal `eol=lf`；`.gitignore` 例外；drift 的 `extension/devtools/build/assets/NOTICES` 入库；15 个 CRLF 原文原样入库；`plugins/android_media/pubspec.lock` 入库使 full 审计 8 锁文件可复现）。干净克隆（core.autocrlf=false/true）validator 0 错误、package preflight exit 0、生成器复跑无 diff。真实 PC12 安装器 **66,164,101 B / `5e3b32d0…65c6`**（未签名；最终 HEAD `05271a1` 干净树重打包为 **66,164,845 B / `04268433…16bb2`**，与已走查安装版载荷仅 `README.md` 与安装生成的 `unins000.dat` 不同，其余 12,331 文件逐字节一致；见 [PC12 安装走查](../evidence/2026-12-28-pc12-installed-smoke.md) §6）以默认每用户路径安装并走查：无 env 默认数据目录、随包 FFmpeg APE/Opus、关于/离线法律、真实网络更新检查（暂无正式发布）、内嵌远程访问启停、卸载保留用户数据（[PC12 安装走查](../evidence/2026-12-28-pc12-installed-smoke.md)）；B4/B5/F9 的 `[x]` 有实际安装证据支撑，F6 仍 `[ ]`。**S5 仍不可放行**：A2/A6/D8 法务/所有者复核、Android C1/B6、clean Win11/标准用户/签名/SmartScreen、正式 tag/发布与双端 SHA256SUMS 未完成。
> 2026-12-28 更新（R2 候选 0.5.0+5）：在干净树 `@68ff4a0` 完成真实 Release 构建（exit 0，91.8 s；exe FileVersion/ProductVersion 0.5.0+5、四段 0.5.0.5，SHA-256 `1ad4d51b…92f9`）与未签名候选安装器打包（`personal-music-0.5.0-windows-x64-setup.exe`，66,072,244 B，SHA-256 `b8f22804…5fc17`，`-SkipBuild`，未用 `-AllowDirty`/`-RequireTag`），并在独立测试目录完成 0.4.0+4→0.5.0+5 同目录静默覆盖升级（exit 0）、旧/新已安装 exe 启动（主窗口出现并存活≥5 s）、默认数据目录哨兵+有效空库 DB 保留（升级、启动、卸载后哈希一致）与静默卸载（exit 0，测试安装目录删除）。证据：[候选安装演练](../evidence/2026-12-28-pc-install-drill.md)。**仍为候选，非带 tag、非正式发布**；未做 clean Win11/标准用户、快捷方式、签名/SmartScreen、界面内播放/关于页/更新检查真实网络、默认数据目录启动（启动用 `PM_PC_DATA_DIR` 隔离目录）与 Android/双端 SHA256SUMS。

## A. 许可证与声明

| # | 检查项 | 要求 | 当前状态（2026-12-28） | 证据 / 命令 | 状态 |
| --- | --- | --- | --- | --- | --- |
| A1 | 仓库 LICENSE | MIT 原文、版权人/年份、根 LICENSE 校验 PASS | 已校验 PASS；根 LICENSE 未改 | [LICENSE](../../LICENSE)；生成器输出 `LICENSE check: PASS` | [x] |
| A2 | 学习声明、免责声明、隐私说明、开源许可与第三方声明 | 四份法律文本随发布物提供；与实现一致；发布前法务/所有者复核 | 文件已提供；privacy 已补远程访问（默认关闭、回环/显式 LAN、PIN/令牌仅内存、解除会话、`remote_access.json`、无遥测/中转）并修正写回/离线副本措辞；licenses 已补 `pm_client` 覆盖、PC 发布口径（146 组件）与 A5 原文包/回退现状；仍需发布前所有者/法务复核 | `docs/release/legal/{learning,disclaimer,privacy,licenses}.md` | [ ] |
| A3 | 第三方声明（THIRD_PARTY_NOTICES） | Dart/Rust 锁定依赖完整、UNRESOLVED 0、许可证/版权摘要、FFmpeg 章节、附录全文 | **PC 发布口径已完成（2026-12-28 PC12）**：145 个发布组件（Dart 58 = hosted 49 + SDK 4 + path 5；Rust 87 = registry 85 + local 2）+ FFmpeg = 146 SBOM 组件；`--strict` PASS、UNRESOLVED 0、GPL 0、原始文本仅非阻断提及；通知 149,647 B sha256 `dcc88e44…c2c1`；排除 20 个 Dart dev/test-only 包与 4 个 Rust 图内 dev/build 包；旧 full 审计口径（326+FFmpeg=327）也可复现。**不含 Android Gradle/Maven 与 Android Media3 FFmpeg 扩展（C1/B6）** | [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)；README §2/§4；[PC12 证据](../evidence/2026-12-28-pc12-compliance.md) | [x] |
| A4 | SBOM | CycloneDX 1.5；Dart/Rust 组件 + FFmpeg PC 组件；固定 1.5 schema 0 错误；Android 依赖另补 | **PC 发布口径已完成（2026-12-28 PC12）**：146 组件（145 + FFmpeg）、`metadata.component` 根应用 0.5.0+5、Scope/输入/图哈希/排除数写入 metadata；360,599 B sha256 `17fa919e…508a`、serial `urn:uuid:c6e80faa-…4fda`；固定 1.5 schema 复跑 `validation_errors=0`（jsonschema 4.26.0，临时目录；校验前后哈希不变）；full 审计 327 组件 SBOM 同样 0 错误；Android 依赖未覆盖（C1/B6） | [sbom.cdx.json](sbom.cdx.json)；[tools/validate_sbom_schema.py](tools/validate_sbom_schema.py)；README §5；[PC12 证据](../evidence/2026-12-28-pc12-compliance.md) | [x] |
| A5 | 每组件许可证原文包 | 从 pub/cargo/Flutter SDK 缓存复制各组件实际 LICENSE/AUTHORS/NOTICE 原文随发布物分发；不是只给哈希 | **已完成（PC 发布口径，2026-12-28 PC12；含 2026-12-28 追加嵌套收集）**：`docs/release/license-texts/` 覆盖全部 146 个 SBOM 组件（146 目录/266 文件/4,051,177 B，其中 **11 个嵌套合法声明文件/10 个组件**；含 Flutter SDK、自有一方、FFmpeg；manifest 184,841 B sha256 `67d491ab…3a82`）；`manifest.json` 记录相对路径、原文件名、role、sha256、bytes、来源类别与 `nested=true`，与 SBOM 一一对应并绑定 serialNumber；`validate_license_texts.py`（校验 nested 标记及 totals.nestedFiles/nestedComponents）与 `--strict` 均 0 错误/无缺失/无空包；7 个无顶层 LICENSE 的 Rust crate 用缓存标准原文回退并标记（需 A6 人工复核；嵌套文件在回退之后追加）；AUTHORS/NOTICE 与嵌套文件不参与识别；打包脚本强制校验并复制到 `licenses\third-party-texts\`；`.gitattributes`/`.gitignore` 修复后干净克隆（core.autocrlf=false/true）validator 均 0 错误、package preflight exit 0、生成器复跑无 diff（drift 的 `extension/devtools/build/assets/NOTICES` 已入库、15 个 CRLF 原文件按 `-text` 原样存储）；真实 PC12 安装器安装后该目录 **267 文件/4,236,018 B**、manifest 哈希一致（[PC12 安装走查](../evidence/2026-12-28-pc12-installed-smoke.md)） | [license-texts/manifest.json](license-texts/manifest.json)；[tools/validate_license_texts.py](tools/validate_license_texts.py)；README §4.2；[PC12 证据](../evidence/2026-12-28-pc12-compliance.md) | [x] |
| A6 | 版权/归属核验 | AUTHORS/NOTICE/版权行人工复核；多许可证组件逐个人工判定 | 版权行提取已修正；A5 原文包已随附顶层 AUTHORS/NOTICE 等与**嵌套合法声明文件**（11 个文件/10 个组件，`nested=true`，如 `characters/third_party/Wikipedia/License CC BY-SA 3.0.txt`、`characters/third_party/Unicode_Consortium/UNICODE_LICENSE.txt`、`crypto/third_party/wycheproof/LICENSE`、`drift/.../NOTICES`、`file_selector_*/pigeons/copyright.txt`、`sqlite3/example/custom_extension/LICENSE`、`dart-sys/dart-sdk/LICENSE`；均未参与许可证识别）；多许可证组件仍只能列家族、需人工判定；7 个 Rust crate 的标准原文回退**不是该 crate 自带文件**，必须人工复核；嵌套第三方条款（尤其 CC BY-SA 3.0、Unicode 许可、NOTICES 覆盖范围）与版权归属需 A6 专项核验；A6 未关闭 | 通知 §2、§8、附录 C.3；README §7 第 7 项；[PC12 证据](../evidence/2026-12-28-pc12-compliance.md) | [ ] |

## B. FFmpeg 合规材料

| # | 检查项 | 要求 | 当前状态（2026-12-28） | 证据 / 命令 | 状态 |
| --- | --- | --- | --- | --- | --- |
| B1 | PC sidecar 构建与版本证据 | manifest、`config/ffmpeg-version.txt`、源码树名、源码归档名、实际 `-version` 一致为 9.1；manifest sha256 归档 | 已通过；实际执行 `ffmpeg.exe`/`ffprobe.exe -version`；manifest sha256 `fd7ec25a...` | 通知 §7.1；README §2/§6；证据 `2026-12-28-pc-compliance.md` | [x] |
| B2 | PC sidecar 二进制与哈希 | manifest 必填大小/SHA-256 并与实际匹配；二进制/材料在 `SHA256SUMS.txt` 中 | 已通过（ffmpeg.exe 2,935,296 B / `88fae6...`；ffprobe.exe 2,712,064 B / `263767...`；SHA256SUMS 51 条匹配） | 通知 §7；SBOM FFmpeg 组件 `hashes` | [x] |
| B3 | LGPL 政策 | 仅 LGPL-2.1-or-later 构建；`CONFIG_GPL=0`、`CONFIG_NONFREE=0`、`CONFIG_VERSION3=0`；实际版本输出含 `--disable-gpl/--disable-nonfree/--disable-version3` | 已通过 | 通知 §7.1；SBOM `pm:ffmpeg-configure` | [x] |
| B4 | PC sidecar 可重链接材料 | 发布物随附 `compliance/source/ffmpeg-9.1`（含 377 个 `.o`、静态库）、源码归档、`compliance/relink`（6 个 `.a`、143 个头文件、链接命令/脚本）、`config` 日志、许可证文本、`SHA256SUMS.txt`、`compliance/README.md` | **已由打包脚本覆盖（2026-12-28 PC12 staging 干跑验证）**：材料完整、生成器/打包 preflight 校验通过（51 条 SHA256SUMS、.o/头文件/静态库）；`package-windows.ps1` 将整个 `compliance` 复制到 staging `licenses\ffmpeg\compliance\` 并断言必需文件；staging 12,331 文件/286.1 MB；**真实 PC12 安装器已产出并安装**（66,164,101 B，SHA-256 `5e3b32d0…65c6`，安装后 12,333 文件/308,213,811 B）；安装版 `licenses\ffmpeg\compliance\` 中 configure/LICENSE.md/COPYING/relink/source 等实测存在（[PC12 安装走查](../evidence/2026-12-28-pc12-installed-smoke.md)） | README §6；通知 §7；WINDOWS_PACKAGING §6；[PC12 证据](../evidence/2026-12-28-pc12-compliance.md) | [x] |
| B5 | 上游 `LICENSE.md` 与 IJG 致谢 | `LICENSE.md`、`COPYING.LGPLv2.1` 原文随附；IJG/libjpeg 致谢与“未修改源码”说明（若修改则列明） | **已由打包脚本覆盖（2026-12-28 PC12 staging 干跑验证）**：preflight 要求 `compliance/licenses/LICENSE.md`、`COPYING.LGPLv2.1`，整目录复制到 staging `licenses\ffmpeg\compliance\licenses\`；A5 原文包另有 `ffmpeg/ffmpeg@9.1/` 下 5 个许可证原文；通知 §7.2 与 legal/licenses.md §3.3 含 IJG 致谢/未修改源码说明（当前构建未打补丁）。PC12 真实安装器/安装后 `licenses\ffmpeg\compliance\licenses\LICENSE.md`、`COPYING.LGPLv2.1` 实测存在；**法务复核仍未做**（A2/A6） | 通知 §7.2；legal/licenses.md §3.3；README §6；[PC12 证据](../evidence/2026-12-28-pc12-compliance.md) | [x] |
| B6 | Android Media3 FFmpeg 扩展 | 若启用，另行收集静态链接可重链接材料（源码/目标文件、静态库、头文件、链接命令、configure、许可证）并写入通知/SBOM | **未完成（P1 阻塞）**；本轮不构建 Android，未收集，未纳入 | README §7 第 1 项；QA C-01 | [ ] |

## C. Android 与依赖范围

| # | 检查项 | 要求 | 当前状态（2026-12-28） | 证据 / 命令 | 状态 |
| --- | --- | --- | --- | --- | --- |
| C1 | Android Gradle/Maven 依赖 | Media3 1.11.2、AndroidX、Kotlin stdlib 等全部以 Gradle 依赖报告补入通知/SBOM | **未完成（P1 阻塞）**；默认 release 生成器只覆盖 PC 发布依赖图（apps/pc Dart + apps/pc/rust + FFmpeg），不含 Android/App 与 Gradle 依赖 | README §7 第 2 项；QA C-01 | [ ] |
| C2 | 发布依赖范围拆分 | 从 lockfile 全集中按 release 依赖图拆分随包组件（排除仅 dev/test/build 依赖），生成发布级 SBOM/许可证原文包 | **已完成（PC 发布口径，2026-12-28 PC12）**：默认生成器按 release 依赖图拆分 — Dart 从 `apps/pc` 根 `directDependencies` 沿 `dependencies` 可达 58（hosted 49 + SDK 4 + path 5；排除 20 个 dev/test-only）；Rust 从 `apps/pc/rust`（pm_bridge，cargokit 实际构建根）normal 可达 87（registry 85 + local 2；图内排除 4，Cargo.lock 平台外 80）；+ FFmpeg 1 = 146 SBOM 组件。未用 `native/rust_core` 单根（55，会漏 pm_bridge/FRB 等并产生版本错配）。`--scope full` 保留旧 326+FFmpeg=327 审计口径（含 dev/test/build，非发布口径，禁止写入 docs/release）。图和版本核对、排除明细、规范化图 SHA-256 写入 SBOM metadata；工具缺失报错不回退 | README §2/§4.1；通知 §1.1/§1.3；SBOM metadata `pm:scope-mode`/`pm:release-*`；[PC12 证据](../evidence/2026-12-28-pc12-compliance.md) | [x] |
| C3 | 根 README/下载说明 | 增加 docs/release 合规入口、更新检查 GitHub API 联网披露、Windows 未签名披露、SHA-256 下载核对、Android APK/版本说明 | **部分（C-05 未关闭）**：根 README 已包含发布/合规链接、“下载、校验与更新检查”节（未签名、SHA-256 核对、联网/更新披露）与未完成限制；PC12 同步了发布口径 146 组件、A5 原文包、`--scope full` 与旧候选早于 PC12 的说明，并链接 PC12 证据；旧 0.5.0 候选安装器不能作为当前发布材料。仍无正式下载页、Android APK/版本说明与法务确认；生成器 README 检查 PASS（非门禁） | README §7 第 4 项；生成器 `README check: PASS`；[PC12 证据](../evidence/2026-12-28-pc12-compliance.md) | [ ] |

## D. 发布资产、工具与人工门禁

| # | 检查项 | 要求 | 当前状态（2026-12-28） | 证据 / 命令 | 状态 |
| --- | --- | --- | --- | --- | --- |
| D1 | 关于页离线法律文档嵌入 | 应用内提供四份法律文档离线副本（S5-01） | **已接入（PC2）**：PC 关于页离线提供四份法律文本及完整 `THIRD_PARTY_NOTICES.md` 副本；本次已同步更新 `apps/pc/assets/legal`（与 docs/release 一致，`sync-legal-assets.py --check` 通过）；Android 端入口待接入；内容法务复核见 A2/D8 | README §7 第 3 项；legal/privacy.md §10；legal/licenses.md §5；[PC2 关于页/更新证据](../evidence/2026-12-28-pc2-about-update.md)；[合规证据](../evidence/2026-12-28-s3-02-release-compliance.md) | [x] |
| D2 | S4 标签写回 | 上传/标签写回与写回前备份按发布实现落地并复核隐私文案 | **后端已实现，PC 未接标签编辑 UI**：WB-A/B/C/D、FRB 适配器与 HTTP 后端已实现并测试；PC 设置页已有上传任务界面；PC 标签编辑 UI 属 1.x 未接入；`privacy.md` §4/§5 已按写回后端与临时副本/写回前备份机制更新；仍需发布前法务/最终实现复核 | legal/privacy.md §4/§5；[WB-C](../evidence/2026-12-28-wb-c-crosslayer.md) | [ ] |
| D3 | 更新检查 U-02 对齐 | 隐私说明/PRD 与核心对限流暂停期间手动检查的行为一致 | **待所有者/相关任务决定**；本任务未改行为或结论 | README §7 第 5 项 | [ ] |
| D4 | Inno Setup 许可记录 | Windows 安装包工具 Inno Setup 的许可与再分发条款记录到发布清单 | **已记录**：Inno Setup 7.1.1 x64（官方 GitHub Release `is-7_1_1`，2026-10-28；安装包 SHA-256 `8a5a6711...`；Authenticode Valid，发布者 Pyrsys B.V.；`ISCC.exe --version`=7.1.1；安装于 `D:\toolchains\inno-setup`）。`license.txt` 允许任何目的使用/修改/再分发（保留声明）；7.1.1 编译器未购商业许可时输出 `Non-commercial use only`，官方要求商业用户（年收入 > USD 5000 等）购买许可；本项目为个人非商业 MIT 项目，按非商业模式使用，若未来商业分发需所有者再评估/购买 | WINDOWS_PACKAGING §2；证据 §2 | [x] |
| D5 | 发布资产 SHA256SUMS | 为最终发布包（APK/安装器/合规材料包/SBOM/声明等）生成并公示 SHA-256 | **部分准备**：`package-windows.ps1` 干跑已生成并校验 Windows 安装器行（见证据）；**最终双端 Release SHA256SUMS 仍未生成**，需真实构建后合并 Windows setup、Android APK 与其它发布资产 | WINDOWS_PACKAGING §4–§5；证据 | [ ] |
| D6 | 未签名披露与下载指引 | 官方下载渠道、Windows 安装包未签名提示、SHA-256 核对、首次更新检查说明 | **部分（C-05 未关闭）**：根 README 已补未签名/SHA-256 核对/更新检查说明；仍无正式官方下载渠道/发布页与法务确认；安装器内说明页/文档已含未签名披露与核对指引，脚本输出也警告；未签名安装器已静默安装/卸载验证（非正式发布） | README §7 第 2 项；WINDOWS_PACKAGING §8 | [ ] |
| D7 | SBOM schema 复核 | 固定 CycloneDX 1.5 tag/commit 与文件 SHA-256，使用工具复跑；记录 jsonschema 版本与结果 | **已完成（PC12 复跑）**：固定 commit `c320fc0f…`、三个 schema 文件 SHA-256 与 README §5 一致；release 146 组件 SBOM（sha256 `17fa919e…508a`）与 full 审计 327 组件 SBOM（`5cae36c4…f926`）均 `validation_errors=0`（jsonschema 4.26.0；依赖/schema 仅在 `%TEMP%`，未改仓库）；校验前后 SBOM 哈希不变。发布版本/SBOM 变更后仍必须复跑并留证 | [tools/validate_sbom_schema.py](tools/validate_sbom_schema.py)；README §5；[PC12 证据](../evidence/2026-12-28-pc12-compliance.md) | [x] |
| D8 | 人工复核与放行 | 所有者/法务复核许可证、版权、FFmpeg、隐私与第三方声明；S5-03 CI/人工门禁签字 | **未完成**（所有自动检查不替代人工/法律复核） | README §8；证据文件“剩余项” | [ ] |

## E. 最小复现命令

在仓库根目录（Windows PowerShell 5.1 需 `-ExecutionPolicy Bypass`；本机 Python 使用 DSH 运行时 3.12.14，不使用 System Python）：

```powershell
. .\scripts\env.ps1

# 1) 生成发布口径合规材料并跑发布门禁（默认 --scope release；输出 docs/release）
& <python> scripts/generate-release-compliance.py --scope release --strict

# 2) A5 许可证原文包机检（组件一一对应、文件/哈希/空包/缺失）
& <python> -X utf8 docs/release/tools/validate_license_texts.py `
  --sbom docs/release/sbom.cdx.json --license-texts docs/release/license-texts

# 3) 固定 CycloneDX 1.5 schema 校验（jsonschema 仅临时目录）
$env:PYTHONPATH = Join-Path $env:TEMP 'pm-jsonschema'
& <python> -X utf8 docs/release/tools/validate_sbom_schema.py `
  --sbom docs/release/sbom.cdx.json --schema-dir (Join-Path $env:TEMP 'pm-cdx15-schema')

# 4) 同步 PC 离线法律资源并复核
& <python> -X utf8 scripts/sync-legal-assets.py
& <python> -X utf8 scripts/sync-legal-assets.py --check

# 5) 旧全量审计口径（可选，非发布口径；必须输出到 docs/release 之外）
& <python> -X utf8 scripts/generate-release-compliance.py --scope full `
  --out-dir D:\toolchains\cache\pm-compliance-full --strict
```

- 默认 release 口径等价于 `--scope release --cargo-manifest apps/pc/rust/Cargo.toml --out-dir docs/release`；默认依赖图调用本机 flutter/cargo，或用 `--dart-deps-json`/`--cargo-metadata-json` 复用预生成图（生成器校验图根/版本与锁文件一致，工具或图不可用时报错，不回退全量口径）。完整参数见 README §3。
- `--strict` PASS 仅代表生成器覆盖的门禁通过；**不能**替代 A2/A6/D8 人工/法务复核、C1/B6 Android 合规、正式发布验证或 D8 放行。
- 当前发布门禁结论：**不通过（S5 未完成，不可放行）**。
- 2026-12-28 PC12 实际执行（Python 3.12.14；已加载 `env.ps1`）：
  - `generate-release-compliance.py --scope release --strict` 退出码 0、`STRICT GATE: PASS`；146 SBOM 组件（145+FFmpeg）、UNRESOLVED 0；SBOM sha256 `17fa919e6a878736dfe7b9aa5c9ce32d1fa2198268b821900049dfa3ef4d508a`、通知 sha256 `dcc88e44ddbfdf31e012c5817d4f06dbf86a8bb7a1794b0148a45d753c8dc2c1`、`license-texts/manifest.json` sha256 `67d491ab145cb9c03021aca01d2e1a2947a16c774ea3055117cb4d26ef343a82`（146 组件/266 文件/4,051,177 B（含 11 个嵌套合法声明文件/10 个组件），7 个标准原文回退）。
  - `validate_license_texts.py`：`validation_errors=0`、`missing_components=0`、`nested_files=11`、`nested_components=10`。
  - 固定 1.5 schema：release 146 组件与 full 327 组件均 `validation_errors=0`（jsonschema 4.26.0；schema 固定 SHA-256 见 README §5）。
  - `sync-legal-assets.py` 已同步 `THIRD_PARTY_NOTICES.md` 与 `legal/licenses.md` 到 `apps/pc/assets/legal`（分次执行）；`--check` 输出 `legal assets in sync: 5 files + pubspec entries`。
  - `--scope full --out-dir D:\toolchains\cache\pm-compliance-full --strict` 退出码 0：8 个 Dart + 2 个 Cargo 锁文件，326 锁定组件 + FFmpeg = 327 SBOM 组件；输出不在仓库内、不生成 license-texts。
  - `package-windows.ps1 -Version 0.5.0 -Build 5 -SkipBuild -SkipInstallerCompile -AllowDirty` staging 干跑退出码 0（工作区当时 30 项脏；未编译/安装新安装器）：preflight 校验 license-texts 146 组件/266 文件/nested 11/4,051,177 B 与 manifest hash；staging 12,331 文件/286.2 MB；staged sbom/notices/manifest 哈希与源一致；`licenses\third-party-texts\` 267 文件（含 manifest，4,236,018 B）；staging 保留于 `D:\toolchains\cache\pm-package\pm-0.5.0-b5-20261228-202052-313c1b30`。
  - 旧 S3-02（327 组件 full 审计）与 R2 候选记录仍见[合规证据](../evidence/2026-12-28-s3-02-release-compliance.md)、[候选安装演练](../evidence/2026-12-28-pc-install-drill.md)；它们早于本次发布口径与 A5 原文包，不能当作新发布材料。

```powershell
# 6) Windows 正式发布打包（真实发布；前置与最终演练见 docs/release/WINDOWS_PACKAGING.md §4/§11）
#    pubspec/SBOM 先更新为 X.Y.Z+N 并重新生成（release 口径，生成 license-texts）；工作区干净；tag vX.Y.Z 指向 HEAD
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\package-windows.ps1 `
  -Version <X.Y.Z> -Build <N> -RequireTag

# 7) Windows 打包干跑（只用于验证脚本/安装器结构，产物不是发布物）
#    当前 PC12 staging 干跑命令与结果见 docs/evidence/2026-12-28-pc12-compliance.md
```

## F. Windows 安装器打包（S5-03，2026-12-28 准备）

| # | 检查项 | 要求 | 当前状态（2026-12-28） | 证据 / 命令 | 状态 |
| --- | --- | --- | --- | --- | --- |
| F1 | Inno Setup 工具与许可 | 官方/可信来源、版本/哈希/签名核验、D 盘安装、许可记录、ISCC 路径确认 | **已完成**：7.1.1 x64 安装到 `D:\toolchains\inno-setup`，哈希/签名/版本核验通过；D4 已记录 | WINDOWS_PACKAGING §2；证据 §2 | [x] |
| F2 | 打包脚本与 .iss | ASCII-only/PS 5.1；`-Version`（必填，无开发版默认）/`-Build`/`-OutputDir`/`-SkipBuild`/`-SkipInstallerCompile`/`-Sign` 接口；构建前后校验 runner/ffmpeg/SBOM/合规；组装暂存；ISCC 编译；SHA256SUMS；失败非零退出并清理 | **工具与干跑通过**：PS 语法解析通过（PC12 后复跑 0 错误）；9 项参数负向 + 5 项打包负向通过；合成 Runner 干跑（`lzma2/fast`）暂存 12,050 文件/242.6 MB，编译 77,400,658 B 安装器，版本 0.4.0+4/0.4.0.4，未签名，SHA256SUMS 校验一致；`-SkipInstallerCompile` 保留暂存路径通过。**PC12（2026-12-28）**：新增 `Assert-LicenseTextsBundle`（manifest/组件/文件/哈希/totals/无空包/无未列文件）与 staging 哈希核对；PS 语法解析通过；0.5.0+5 staging 干跑（`-SkipBuild -SkipInstallerCompile -AllowDirty`）通过（12,331 文件/286.2 MB，`licenses\third-party-texts\` 267 文件含 manifest）；未编译新安装器 | scripts/package-windows.ps1、scripts/installer/personal-music.iss；[PC12 证据](../evidence/2026-12-28-pc12-compliance.md)；旧证据 §4–§6 | [x]（仅工具/干跑） |
| F3 | 版本资源注入 | exe/安装器版本与 tag/build 一致；推荐零补丁（`--build-name/--build-number`）；可选补丁是否应用由 lead 决定 | **零补丁已验证（候选）**：`pc-build.ps1 -Release` 在干净 worktree `@a9f8e61`（0.4.0+4）与干净树 `@68ff4a0`（候选 0.5.0+5）真实构建成功，exe `0.4.0+4`/`0.4.0.4` 与 `0.5.0+5`/`0.5.0.5`；可选补丁 `docs/release/windows-version-resource.patch` 未应用，`git apply --check` 与临时 RC 编译通过；打包脚本强制校验版本。正式发布前仍需在 tag 上验证版本一致 | WINDOWS_PACKAGING §7；[候选安装演练](../evidence/2026-12-28-pc-install-drill.md) §2 | [ ] |
| F4 | 发布版本元数据/合规再生成 | `apps/pc/pubspec.yaml` 与 SBOM 根版本为 `X.Y.Z+N`；tag `vX.Y.Z`；干净工作区；compliance `--strict` 与 schema 校验重跑 | **版本仍为 0.5.0+5，未打 tag；合规材料已按 PC12 发布口径重生成但未提交**：`apps/pc/pubspec.yaml` 与 SBOM 根版本均为 `0.5.0+5`；`docs/release` 当前 release 口径为 146 组件（SBOM sha256 `17fa919e…508a`；通知 `dcc88e44…c2c1`；A5 manifest `67d491ab…3a82`），`--strict` PASS、固定 1.5 schema `validation_errors=0`；`--scope full` 327 组件审计仍可复现。此前 `@68ff4a0` 候选为旧 full 口径 327 组件（SBOM `aa5341b1…038c`）。当前工作区含未提交改动/并行改动，**未在干净 tag 上重建/再生成/校验**；正式发布前须由 lead 审查提交后打 tag、按 tag 重建并复跑生成器/schema/A5/sync | README §2/§3；[PC12 证据](../evidence/2026-12-28-pc12-compliance.md)；[候选安装演练](../evidence/2026-12-28-pc-install-drill.md) §1/§2 | [ ] |
| F5 | 真实 Release 构建与打包 | 在干净 tag 上执行 `package-windows.ps1 -RequireTag`；产出 `dist/personal-music-X.Y.Z-windows-x64-setup.exe` + `SHA256SUMS.txt`；记录产物大小/SHA-256/日志 | **部分完成（候选 0.5.0+5，未带 tag）**：干净树 `@68ff4a0` 以 `pc-build.ps1 -Release -PmVersion 0.5.0 -PmBuild 5` 真实构建（exit 0，91.8 s）；以 `package-windows.ps1 -Version 0.5.0 -Build 5 -SkipBuild -RunnerDir ... -OutputDir D:\toolchains\cache\pm-s3-02-candidate-dist`（未用 `-AllowDirty`/`-RequireTag`）产出 `personal-music-0.5.0-windows-x64-setup.exe`（66,072,244 B，SHA-256 `b8f22804…5fc17`，未签名）与本地 `SHA256SUMS.txt`（仅 Windows 行）。**PC12（2026-12-28）**仅用已有 0.5.0+5 runner 完成带 A5 新产物的 staging 干跑（`-SkipBuild -SkipInstallerCompile -AllowDirty`，exit 0），**未重建 Release、未编译/安装新安装器**；旧候选安装器早于 PC12 发布口径/A5，仍需在干净 tag 上重新构建、打包、安装演练（`-RequireTag` 正式发布流程尚未执行） | [候选安装演练](../evidence/2026-12-28-pc-install-drill.md) §2/§3；[PC12 证据](../evidence/2026-12-28-pc12-compliance.md) | [ ] |
| F6 | 安装/升级/卸载实测与数据保留 | 干净 Win11 x64：核对哈希→未签名安装→无管理员/UAC→快捷方式→启动→无 env 下 APE/Opus 使用随包 ffmpeg→关于/法律页→卸载保留 `%LOCALAPPDATA%\personal-music`/媒体库/下载/上传/写回备份→上一版覆盖升级数据保留 | **部分完成（测试目录候选演练）**：旧版 0.4.0+4 静默安装到 `D:\toolchains\cache\pm-upgrade-drill`（exit 0，12,066 文件/303,149,629 B）；在默认 `%LOCALAPPDATA%\personal-music`（原不存在）放入哨兵+夹具 `library.sqlite`（SQLite 有效，13 表、空库）+空 `covers\` 封面哨兵；旧 exe 启动（PID 28132，主窗口 0.85 s 出现，标题 `personal_music_pc`，存活≥5 s）；0.5.0+5 覆盖安装同一目录（exit 0，12,066 文件/307,091,730 B），exe 版本由 0.4.0.4 变为 0.5.0.5、SHA-256 由 `d928104e…bba9` 变为 `1ad4d51b…92f9`；新 exe 启动（PID 24388，主窗口 0.58 s 出现，存活≥5 s）；升级/启动/卸载后默认数据目录 3 文件哈希均与基线一致；静默卸载 exit 0、测试安装目录删除；演练创建的默认/隔离数据目录已清理。[证据](../evidence/2026-12-28-pc-install-drill.md)。**PC12 补充（候选 0.5.0+5 重建，2026-12-28）**：`personal-music-0.5.0-windows-x64-setup.exe` 66,164,101 B，SHA-256 `5e3b32d0…65c6`（未签名，clean tree 正常打包）；默认每用户路径静默安装 exit 0（16.43 s；12,333 文件/308,213,811 B）；开始菜单两项快捷方式存在（桌面快捷方式默认未勾选）；**不设 `PM_PC_DATA_DIR`/`PM_FFMPEG_SIDECAR`**，以默认 `%LOCALAPPDATA%\personal-music`（真实 SQLite 4 首夹具）启动，随包 APE/Opus 播放、关于/离线隐私与许可、真实网络更新检查（暂无正式发布）、内嵌远程访问启停均走查通过；静默卸载 exit 0（4.15 s），安装目录/快捷方式删除，用户数据 3 文件哈希不变；测试数据之后清理。**最终 HEAD `05271a1` 干净树重打包**（`04268433…16bb2`，66,164,845 B）与已走查安装器载荷逐文件比较：仅 `README.md` 与安装生成的 `unins000.dat` 不同，其余 12,331 文件逐字节一致（最终安装器在测试目录静默安装/卸载 exit 0）。**仍未做**：干净 Win11、标准用户/UAC 交互式安装、签名/SmartScreen、0.4.0→PC12 覆盖升级重做、真实曲库、可闻音频/物理输出；**F6 保持 [ ]**。证据：[PC12 安装走查](../evidence/2026-12-28-pc12-installed-smoke.md)。 | [候选安装演练](../evidence/2026-12-28-pc-install-drill.md)；[旧安装验证](../evidence/2026-12-28-windows-install-validation.md)；[PC12 安装走查](../evidence/2026-12-28-pc12-installed-smoke.md) | [ ] |
| F7 | 最终 SHA256SUMS 与下载披露 | 完整 `SHA256SUMS.txt` 覆盖 Windows setup + Android APK 等全部发布资产；下载页/根 README 含未签名、SHA-256 核对、更新检查披露（C-05 关闭） | **未完成**：脚本只写 Windows 行；根 README 下载/未签名/SHA-256/更新说明已补文本（2026-12-28），但正式下载页/Android APK/版本说明与法务确认未产出；最终双端 SHA256SUMS 未生成 | D5/D6/C3；WINDOWS_PACKAGING §5/§8 | [ ] |
| F8 | 代码签名（可选，默认否） | 默认不签名并如实披露；如所有者提供证书，按接口签 Setup/卸载器并验证；密钥不入库/日志 | **未配置证书**：默认未签名已验证（`NotSigned`）；`-Sign` 接口与 .iss 预处理验证通过但未用真实证书测试；安装后的 exe/DLL/ffmpeg 未纳入签名 | WINDOWS_PACKAGING §8；证据 §6 | [ ]（默认路径须由所有者确认“不签名并披露”） |
| F9 | 每组件许可证原文包（A5） | `docs/release/license-texts/` 随包复制到 `licenses/third-party-texts` | **已完成（PC12，2026-12-28）**：`docs/release/license-texts/` 覆盖 146 个 SBOM 组件（266 文件/4,051,177 B）并含 `manifest.json`（sha256 `67d491ab…3a82`）；`package-windows.ps1` preflight 强制校验（缺失/不一致即失败）并复制到 staging `licenses\third-party-texts\`；staging 与真实 PC12 安装器安装后均确认 **267 个文件**（266 + manifest，4,236,018 B）与源哈希一致；`.gitattributes`/`.gitignore` 修复后干净克隆（autocrlf=false/true）validator 0 错误、package preflight exit 0、生成器复跑无 diff（详见 [PC12 安装走查](../evidence/2026-12-28-pc12-installed-smoke.md)）。7 个 Rust crate 为标记的标准原文回退，仍需 A6 人工复核；A6 仍 [ ] | A5；README §4.2；[PC12 证据](../evidence/2026-12-28-pc12-compliance.md) | [x] |
