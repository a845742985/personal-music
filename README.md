# personal-music

Windows 桌面端 + Android App 的本地优先音乐库/播放器：PC 管理本地曲库并作为唯一数据源，Android 通过自己的局域网连接 PC，播放远程曲库、管理歌单、播放本机音乐并从 PC 写回标签。项目无账号、无云同步、无项目服务器、无遥测。

> 当前阶段（2026-12-28）：**PC-first P2（S2）片末收口完成（S2-05 有条件通过，PC-first 范围）；P3 核心实现与自动化验证完成，但 P3/S5 门禁未全部通过**。S2-01（FFmpeg LGPL-only sidecar 与 APE/Opus 接入）、S2-02（基础 EQ）、S2-03（写回/身份探针）、S2-04（封面缓存/最近播放/3000 首基线）和 S2-05（片末自测、契约冻结）均带已记录的范围限制；**S2 收口不等同于 PC V1 全部完成**。P3 已落地 PC2 更新核心与 UI、PC9-A/B/C/FRB 与 PC9-D 设置/任务 UI、WB-A/B/C/D 与 FRB 适配、真实 Release 构建/安装器打包/静默安装卸载验证；**S3-02 PC 侧已实现**库/歌单/生产流 HTTP、`pm_client`、内嵌远程访问宿主（默认关闭；仅回环或显式 LAN；PIN 与会话仅内存）与配对管理，真实回环验证通过；R2 已在干净树 `@68ff4a0` 完成候选 0.5.0+5 真实 Release 构建、未签名安装器打包与 0.4.0+4→0.5.0+5 覆盖升级/已安装 exe 启动（存活≥5 s）/数据哨兵保留/静默卸载演练（独立测试目录；非正式发布，证据 [候选安装演练](docs/evidence/2026-12-28-pc-install-drill.md)）；PC12 已完成真实进程强杀恢复（上传两检查点/写回 A/B）、PC 发布依赖拆分与 A5 许可证原文包、重建候选 0.5.0+5 的默认数据目录/随包 FFmpeg/关于·法律·更新/内嵌远程访问/卸载数据保留走查（均本地证据，见下）——**正式发布、真实新版本发布网络、Android 与法务审核仍未完成**。**S1-07 未关闭**（真实个人 100+ 曲库连续使用 1 天、远端 CI）；**Android/App 侧按所有者决定暂缓，未验收**；S5 发布门禁（Android Gradle/Media3 FFmpeg 材料、法务审核等）未通过。任何未实测项不得当作通过；详细状态、限制与证据见 [开发记录 §21](docs/开发记录/README.md)。

## 当前进展（2026-12-28）

- **PC 基础（P0/P1）**：工具链（Flutter 3.50.4 / Dart 3.14.4 / VS Build Tools 2022+MSVC / Rust MSVC / FRB 2.13.0）已落 D 盘；P0 音频探针通过（带限制）；S1-01 曲库扫描/身份/SQLite、S1-02 所有歌曲/排序/搜索、S1-03 队列/四模式/持久化、S1-04 输出设备、S1-05 歌单、S1-06 播放页心形与＋号功能通过（均带范围限制，详见开发记录§19与对应证据）。真实个人曲库 1 天与远端 CI 仍开放（S1-07）。
- **S2（PC 完整与写回预检）**：
  - **S2-01**：FFmpeg 9.1 LGPL-only sidecar（`D:\toolchains\ffmpeg-sidecar`，静态 ffmpeg/ffprobe，含 relink/源码/许可证材料）+ Rust 解码/CLI 播放；原生支持 APE/Opus，Ogg EOS、内存上限 1 GiB、sidecar pinned SHA-256 校验与打包拷贝已补；正式 Release 构建已验证将 4 个 sidecar 文件复制到输出 `ffmpeg/`。QA 初轮 P1/P2 已修，产品路径 APE/Opus 集成测试在有 sidecar 时通过。证据：[sidecar](docs/evidence/2026-12-28-pc-s2-01-ffmpeg-sidecar.md)、[Rust 解码/播放](docs/evidence/2026-12-28-pc-s2-01-ape-opus.md)、[修复](docs/evidence/2026-12-28-pc-s2-01-s2-04-fixes.md)。限制：真实用户曲库、物理输出设备/真实安装运行未验证。
  - **S2-02**：基础 10 段 EQ+8 预设（规格/黄金向量/共享设置复验）完成；App EQ 不在本轮。证据：[EQ 验证](docs/evidence/2026-12-25-pc-eq-s2-02.md)。
  - **S2-03**：写回/身份/journal 探针通过（原独立 QA 0 P0/0 P1，3 个 P2 转为 S4-03 设计输入）；证据：[最终证据](docs/evidence/2026-12-28-pc-s2-03-writeback.md)、[QA](docs/evidence/2026-12-28-pc-s2-03-qa.md)、[实跑日志](docs/evidence/s2-03-probe-run.log)。
  - **S2-04**：封面 128/256/512 变体与 prune、最近播放 schema v6、收藏/最近页、3000 首性能基线完成；独立 QA 的 P2（prune 未接线、收藏竞态、取消失败提示）已修并提交（`7468dd3`）；证据：[UI](docs/evidence/2026-12-28-pc-s2-04-ui.md)、[性能](docs/evidence/2026-12-28-pc-s2-04-performance.json)、[QA](docs/evidence/2026-12-28-pc-s2-04-qa.md)、[修复](docs/evidence/2026-12-28-pc-s2-04-ui-fixes.md)。限制：真实用户库、UI 性能/DPR 选档未覆盖。
  - **S2-05（有条件通过）**：共享契约冻结草案与状态盘点已提交（`2bb0294`），lead 决定见 [契约冻结](docs/design/2026-12-28-s2-05-shared-contract-freeze.md) 与 [状态盘点](docs/evidence/2026-12-28-pc-s2-05-status.md)；格式集合冻结为 mp3/flac/wav/ape/opus（`.ogg` 拒绝），配对 token 仅内存，`apiVersion` 首个 wire 变更为 `s2-05`。**关闭依据**：独立干净 worktree @`35ae2e7` 全量 Windows 集成 **84 passed + 2 skipped（opt-in）**；真实 Release 构建（`-Release -PmVersion 0.4.0 -PmBuild 4`）exit 0、产物版本 0.4.0+4、bundled sidecar 哈希与 pinned 一致；lead 独立复跑 Rust 128+5/ignored 5、pc_core 228/275、WB-B 173+5。**未满足/限制**：S3-02 库/歌单/生产流 HTTP、`pm_client`、内嵌服务与配对管理未实现（S3-05 EQ 可直接开工，S3-01 需队列 JSON 向量，S3-02/03 需先补契约）；“PC 侧 V1 全量自测”待 P3；S2 全部证据见开发记录 §19 与 `docs/evidence/`。
- **P3（核心实现完成，门禁未全部通过）**：
  - **PC2 更新检查/关于**：共享核心 `packages/pm_update` **126 tests**（lead 独立复跑）；UI 接入（版本/构建注入、固定 GitHub HTTPS transport、首次说明与自动检查门禁、关于/更新状态、四条离线法律文档、Esc/焦点回退）已提交 `35ae2e7`，unit **30**、`about_update_test` **10**、受影响既有集成通过；证据：[核心](docs/evidence/2026-12-28-pc2-update-core.md)、[核心修订](docs/evidence/2026-12-28-pc2-update-core-fixes.md)、[UI](docs/evidence/2026-12-28-pc2-about-update.md)。限制：真实 GitHub API/Release 与默认浏览器点击未验证（仓库尚无正式 Release）。
  - **PC9 上传**：设计 [pc9-upload-design.md](docs/design/pc9-upload-design.md)；**PC9-B** Rust `fs_ops`/`upload_probe` 已提交；**PC9-A** schema v7 共用迁移（含 upload/tag 表）、上传目录校验/任务存储/ingest/扫描排除已提交；**PC9 FRB** fs/upload API 与 `FrbUploadPlatform` 已提交（Rust 2 passed + 集成 6 项）；**PC9-C** UploadService（init/chunk/status/complete/abort、恢复/清理、并发锁）+ 5 个 HTTP 端点 + `pm_contract` `apiVersion s2-05`/`capabilities.upload`/15 个 UPLOAD_* 错误码已提交 `b3afc5d`（pc_core **359**、pm_contract **18**；干净 app 全量集成 90+2）；**PC9-D** 设置页媒体库（目录显示/确认弹层/警告/打开文件夹/后台重扫）+ 上传任务弹层（取消/重新入库/清理/打开文件夹）+ `main.dart` 注入 `FrbUploadPlatform`、HomeShell 创建唯一 UploadService 并启动 `recoverAndCleanup` 已提交 `b7f736a`（unit **61**、`upload_ui_test` **17**）。**限制**：真实 `.part` 扩展名经临时区自检文件复检兼容；未接真实 FRB 完整上传链路/真实手机/LAN（宿主内嵌 HTTP 已由 S3-02 PC 侧实现）；最终干净全量（@`5069038`）**140 passed + 2 skipped** 已覆盖 PC9-D `upload_ui_test` 17 项；PC9 上传真实手机/LAN/真实 FRB 完整链路与 PC9 专项故障注入验收仍未做。
  - **S4-03 标签写回**：设计 [tag-writeback-design.md](docs/design/tag-writeback-design.md)；**WB-B** Rust `tag_encoding`/`tag_write` 已提交（五格式文本+封面往返、GBK 可疑只读、回读校验，**173 passed+5 ignored**）；**WB FRB** tag API 与绑定已提交（Rust **19 tests**）；**WB-A** `TagWriteService`（editSnapshot/apply/stageCover/recover/cleanupCoverStages、全局串行写队列、journal 状态机与恢复、412/幂等/封面 stage/版本+1/排序搜索/封面缓存/扫描互斥）已提交 `daa25fd`（**pc_core 465 tests**）；**WB FRB 适配器** `FrbTagWritePlatform` + 真实 mp3 端到端集成 7 项已提交 `135bdaa`；**WB-D HTTP**（`GET/PATCH /api/tracks/<id>/edit`、`POST /api/covers/stage`、ETag/If-Match/Idempotency-Key/412 current、`capabilities.tagEdit`、错误码/媒体暂存限制与 `PcCoreServer` 注入）已提交 `a9f8e61`（pc_core **492**、pm_contract **25**，HTTP 27 项）；**WB-C 跨层测试**（真实 store+FRB+服务+文件/SQLite，五格式/封面/DB/412/幂等/并发/外部改动/GBK/.ogg/封面 TTL/扫描互斥 + 故障注入/两检查点恢复/路径越界）已提交 `5069038`（26 项，lead 独立复跑通过）。**未验证/限制**：真实进程强杀已由 PC12 真实 OS 强杀 drill 补测（上传两检查点 + 写回 A/B；见下 PC12 条目），真实第二卷（跨卷 not_executed）、真实磁盘满/断电/真实 ACL/SMB、写后真实播放/seek、真实手机/App3 仍未验证；PC 标签编辑 UI 属 1.x，不做；`apply` 对 .ogg 的 reason 为 INVALID_PATH（能力快照为 UNSUPPORTED_FORMAT）。证据：[WB-A](docs/evidence/2026-12-28-wb-a-tag-service.md)、[WB FRB 适配器](docs/evidence/2026-12-28-wb-frb-adapter.md)、[WB-D](docs/evidence/2026-12-28-wb-d-http.md)、[WB-C](docs/evidence/2026-12-28-wb-c-crosslayer.md)。
  - **S5 发布/合规**：SBOM（当前 PC 发布口径 146 组件，CycloneDX 1.5；旧全量审计口径 327 组件）、第三方声明、四份法律文本与 FFmpeg 实文件校验已生成（`e0260e0`，证据 [合规](docs/evidence/2026-12-28-pc-compliance.md)）；Inno Setup 7.1.1 已安装 D 盘（官方包 SHA-256/签名核对）；`scripts/package-windows.ps1`、安装器 `.iss`、版本注入方案与合成干跑完成（`daaf0d8`，证据 [打包准备](docs/evidence/2026-12-28-windows-packaging.md)）。**本轮进一步验证**：干净 worktree `@a9f8e61` 真实 Release 构建（0.4.0+4，bundled pinned sidecar）→ 真实安装器 `personal-music-0.4.0-windows-x64-setup.exe`（65,859,103 B，SHA-256 `d9df0e…32be`，未签名）→ 静默安装到独立测试目录（12,066 文件 / 303,125,111 B，含 sidecar/法律/SBOM/unins）→ 静默卸载（安装目录删除、未创建/删除用户数据）；证据 [Windows 安装验证](docs/evidence/2026-12-28-windows-install-validation.md)。**S3-02 合规更新（2026-12-28）**：按新增 `pm_client`/版本更新重新生成通知与 SBOM（当时全量审计口径 327 组件 = 326 锁定组件 + FFmpeg，`--strict` PASS；固定 1.5 schema 已由 R1b 在 327 组件版复跑通过：`validation_errors=0`，jsonschema 4.26.0 仅装临时目录），更新 privacy/licenses 并同步 `apps/pc/assets/legal`，详见 [S3-02 合规证据](docs/evidence/2026-12-28-s3-02-release-compliance.md)。**PC12 发布合规拆分（2026-12-28）**：默认发布口径改为 PC release 依赖图（Dart 58 + Rust 87 + FFmpeg 1 = 146 个 SBOM 组件；排除 dev/test/build-only 与平台外依赖），生成 A5 `docs/release/license-texts/`（146 个组件目录/266 个文件/4,051,177 B，其中 11 个嵌套合法声明文件 + manifest 与校验工具），打包脚本强制校验并复制到 `licenses\third-party-texts\`；`--scope full` 保留全量审计口径（327 组件）；`--strict`、固定 1.5 schema（146 组件与 327 组件版均 `validation_errors=0`）、A5 校验、legal 资源同步与 staging 干跑（12,331 文件/286.2 MB）均通过。**仍未完成**：A2/A6/D8 人工/法务复核、Android Gradle/Media3 FFmpeg 扩展（C1/B6，P1）、正式带 tag 发布、最终双端 `SHA256SUMS.txt` 与真实新版本发布网络场景；新口径下的 PC 安装器重建/安装/卸载数据保留已由 PC12 安装走查补做（见下条，仍未正式发布）；详见 [PC12 合规证据](docs/evidence/2026-12-28-pc12-compliance.md)。**R2 候选 0.5.0+5（2026-12-28）**：在干净树 `@68ff4a0` 完成真实 Release 构建（exe `0.5.0+5`/`0.5.0.5`，SHA-256 `1ad4d51b…92f9`）与未签名候选安装器打包（`personal-music-0.5.0-windows-x64-setup.exe`，66,072,244 B，SHA-256 `b8f22804…5fc17`），并在独立测试目录完成 0.4.0+4→0.5.0+5 静默覆盖升级、旧/新已安装 exe 启动（主窗口出现并存活≥5 s）、默认数据目录哨兵/有效空库 DB 保留与静默卸载；仍非带 tag、非正式发布，证据 [候选安装演练](docs/evidence/2026-12-28-pc-install-drill.md)。**S5-02 未完成**：Android Gradle/Media3 FFmpeg 依赖材料（P1 门禁）、法务审核、双端 `SHA256SUMS.txt`、带 tag 正式发布、干净 Win11/标准用户/快捷方式/签名/SmartScreen、真实更新网络/UI 功能巡检与 Android APK 未做；根 README 已补下载/未签名/哈希校验/联网更新说明文本（见“下载、校验与更新检查”），但正式下载页、Android 资产、哈希清单与法务必查未完成，C-05/C3/D6/F7 不关闭。
- **测试与验证快照（2026-12-28，S3-02 PC 侧判定后；P3 阶段 140+2 快照与历史保留在开发记录）**：Rust `cargo test --offline` **173 passed + 5 ignored**（lib 148 + bin 4 + 集成 7+14），`--ignored`（sidecar）**5 passed**，fmt/clippy 0；**pc_core 535**、**pm_contract 45**、**pm_client 77**、**pm_domain 281**、**pm_update 126**（均 lead 独立复跑）；apps unit **91**、analyze 0、format 0；**无并行 GUI 的 PC12 最终全量集成：143 passed + 3 skipped（2 项既有 opt-in + PC12 kill drill 门控）、exit 0**（日志 `D:\toolchains\cache\logs\pc12-full-integration.log`；此前 S3-02 143+2 快照保留在开发记录/证据）。**QA**：S3-02 分阶段 Q0/Q1 通过、Q2 唯一 P2 已修复并复验（P3 备忘见证据）。**Release 验证**：干净 worktree @`a9f8e61` 构建 0.4.0+4 并打包 `personal-music-0.4.0-windows-x64-setup.exe`（65,859,103 B，SHA-256 `d9df0e…32be`，未签名），静默安装 exit 0（12,066 文件/303,125,111 B）与静默卸载 exit 0（安装目录删除、未创建/删除用户数据）；R2 候选 0.5.0+5 在干净树 `@68ff4a0` 构建/打包（66,072,244 B，SHA-256 `b8f22804…5fc17`）并通过覆盖升级/旧新 exe 启动（存活≥5 s）/数据保留/静默卸载（详见 [候选安装演练](docs/evidence/2026-12-28-pc-install-drill.md)）。**PC12 补充已验证（详见下条）**：真实 OS 进程强杀（写回 beforeCommit/afterCommit、上传 beforeIngest/beforeChunkOffsetUpdate；6 场景 543 断言）、真实占用/只读失败、候选 0.5.0+5 重建安装器的默认数据目录启动/随包 FFmpeg APE·Opus/关于与离线法律/真实网络更新检查 noRelease/内嵌远程访问启停/卸载数据保留。**未完成**：真实手机/LAN、第二卷/跨卷、真实磁盘满/断电/真实 ACL/SMB、真实 GitHub 新版本发布会话、干净 Win11/标准用户/签名/SmartScreen、Android Gradle+Media3 FFmpeg、法务审核、双端 `SHA256SUMS.txt`、正式发布演练；PC 应用已内嵌 PcCoreServer 远程访问宿主（设置页可启用，默认关闭；真实回环验证通过；S3-02 PC 侧库/歌单/生产流 HTTP、`pm_client` 与配对管理已通过带限制判定），未接标签编辑 UI（属 1.x）；真机/LAN 与 Android/App 侧未验收；CI 未远端执行（新增 pm_client 测试步骤但未远端运行）。**独立 QA**：`qa-p3-core` 0 P0/0 P1/1 P2（文档口径，已修）/8 P3，报告 [P3 核心 QA](docs/evidence/2026-12-28-p3-core-qa.md)。
- **PC12 本地门禁收口（2026-12-28 晚，非正式发布）**：① 发布合规：生成器 v2.1.0 默认 PC release 依赖图（Dart 58 + Rust 87 + FFmpeg 1 = 146 SBOM 组件）；A5 `license-texts/`（146 组件/266 文件/4,051,177 B，含 11 个嵌套声明 + 清单校验）；`.gitattributes`/`.gitignore` 修复保证干净检出字节稳定；预生成图完整性校验、`--scope full` 子目录保护与打包强制校验；固定 1.5 schema（146 与全量 327 组件）均 0 错误。② 真实强杀：`TagWriteServiceHooks` + `scripts\pc-kill-recovery-drill.ps1`，真实 `TerminateProcess` 自毁后由全新进程恢复；wb-a 126/wb-b 128/upload-final 86/upload-chunk 79/baseline 77/lock 47 = **543 断言全过**（lead 独立复跑一次亦全过）；无生产恢复缺陷。③ 候选重建：Release `0.5.0+5`（commit `8683daa` 构建）→ 未签名安装器 **66,164,101 B / SHA-256 `5e3b32d0…65c6`** → 默认每用户路径静默安装 exit 0（12,333 文件/308,213,811 B，含 267 文件 A5 原文包与 FFmpeg 完整合规材料）→ 默认数据目录（无 env）启动、随包 FFmpeg 播放 APE/Opus、关于/离线隐私与许可/真实网络更新检查（暂无正式发布）/内嵌远程访问 `127.0.0.1:8765`（info 200、无 token 401、停止即关）→ 静默卸载 exit 0 且用户数据哈希不变；默认目录测试数据之后清理。**独立 QA**：`qa-pc12` 首轮 0 P0/1 P1/2 P2/6 P3，P1（A5 clean-checkout 缺文件/CRLF 归一化）与 P2（预生成图完整性校验、checklist 实证口径）已修并由 QA 复验；P3 已处理/登记（见 QA 报告）。**仍未通过/未完成**：S5 发布门禁与正式发布、A2/A6/D8 法务/所有者复核、Android Gradle/Media3 FFmpeg 扩展、真实第二卷/磁盘满/断电/ACL/SMB、真实新版本发布会话与下载页、干净 Win11/标准用户/签名/SmartScreen、双端 SHA256SUMS。证据：[PC12 综合](docs/evidence/2026-12-28-pc12.md)、[合规](docs/evidence/2026-12-28-pc12-compliance.md)、[真实强杀](docs/evidence/2026-12-28-pc12-kill-recovery.md)、[安装走查](docs/evidence/2026-12-28-pc12-installed-smoke.md)、[QA](docs/evidence/2026-12-28-pc12-qa.md)。
- **兼容性与格式**：扫描/上传/写回/播放路由允许 **mp3、flac、wav、ape、opus**；`.ogg` 明确拒绝（Opus 使用 `.opus`）；Android 侧 `ogg/m4a/aac` 的旧白名单不属生产契约。Windows 未签名安装包需披露 SmartScreen；当前**无正式发布物**。

## 下载、校验与更新检查（尚未正式发布）

- **当前没有正式发布物**：仓库尚无 GitHub 正式 Release，也没有可供分发的公开下载地址。`D:\toolchains\cache\pm-release-final-dist\personal-music-0.4.0-windows-x64-setup.exe`（65,859,103 B，SHA-256 `d9df0e1433615586d27ecca8f10eb276c2772383cc23654058ef1c02962732be`）只是本机验证用安装器，**未签名、不是发布物、请勿分发**；详见[安装验证](docs/evidence/2026-12-28-windows-install-validation.md)。另有候选 `personal-music-0.5.0-windows-x64-setup.exe`（66,072,244 B，SHA-256 `b8f228043bcf296fa51dd48c2c744e92ef4382dac4898328b99d44df78a5fc17`，位于 `D:\toolchains\cache\pm-s3-02-candidate-dist`）同为本机测试/演练用安装器，**未签名、非发布物、请勿分发**；该候选早于 PC12 发布口径拆分与 A5 许可证原文包，不能作为当前发布材料；证据 [候选安装演练](docs/evidence/2026-12-28-pc-install-drill.md)。
- **发布后的下载方式（计划）**：只从项目 GitHub Releases 下载 `personal-music-<X.Y.Z>-windows-x64-setup.exe`（Android APK 待 App 侧恢复后提供），并使用同一 Release 的 `SHA256SUMS.txt` 核对文件哈希；若下载页尚未提供该文件或哈希不一致，不要安装。校验示例：`Get-FileHash -Algorithm SHA256 .\personal-music-<X.Y.Z>-windows-x64-setup.exe`。
- **Windows 安装包未签名**：运行/安装时可能出现 SmartScreen 或未知发布者提示；发布说明须明确未签名状态，并给出哈希核对步骤。若未来购买证书，计划通过 `package-windows.ps1 -Sign` 接入（目前未验证真实证书签名）。
- **更新检查/联网披露**：应用仅在进行更新检查时通过 HTTPS 访问固定的 GitHub Releases API（`https://api.github.com/repos/a845742985/personal-music/releases/latest`），发送应用名、版本、平台（Windows x64）、User-Agent 与 GitHub 可见的 IP；不发送曲库、账号、设备 ID、Token 或 Cookie，不使用内嵌下载/自动安装，也没有遥测。首次使用前会显示一次性说明（默认自动检查可关闭），之后可在 设置→关于 中关闭自动检查或手动检查；开发构建不自动检查。无网络或失败不会影响播放/曲库。
- 下载/校验/未签名披露文本需在正式发布前由所有者/法务复核；发布清单见 [docs/release/README.md](docs/release/README.md)、[RELEASE_CHECKLIST.md](docs/release/RELEASE_CHECKLIST.md)、[WINDOWS_PACKAGING.md](docs/release/WINDOWS_PACKAGING.md)。

## 从源码构建 Windows 安装包

仓库包含构建当前 Windows 候选版 **0.5.0+5** 所需的源码、锁文件、预生成合规材料与打包脚本；PRD 交互原型随仓库提供，内部调研/审查报告等非构建资料不随仓库发布。按下面步骤可在 Windows 11 x64 上构建出同版本、同功能的 Release 应用和未签名安装器。

### 构建输入

| 输入 | 要求 | 作者本机默认位置（见 `scripts/env.ps1`） |
| --- | --- | --- |
| Flutter / Dart | **Flutter 3.50.4 / Dart 3.14.4** | `D:\toolchains\flutter\flutter`、`D:\toolchains\dart-sdk\dart-sdk\bin` |
| Rust | **1.101.0**，MSVC 工具链 `stable-x86_64-pc-windows-msvc` | `D:\toolchains\rust\cargo\bin`、`D:\toolchains\rust\rustup` |
| Visual Studio | **2022 Build Tools**：MSVC 14.44、CMake 3.31.6、Ninja 1.12.1 | `D:\toolchains\vs2022-buildtools` |
| Inno Setup | **7.1.1** | `D:\toolchains\inno-setup\ISCC.exe` |
| FFmpeg sidecar | **LGPL-only FFmpeg 9.1**，由仓库脚本从固定源码重建 | `D:\toolchains\ffmpeg-sidecar` |
| Git / PowerShell | Git for Windows、Windows PowerShell 5.1（`powershell.exe`） | 系统 PATH |

> `scripts/env.ps1` 中的 `D:\toolchains\...` 是作者本机布局；如果你的工具装在其它目录，请先修改该脚本中对应变量再构建；修改该受版本控制的文件后，打包命令需追加 `-AllowDirty`（仅本机构建，跳过“工作区干净”检查，不改变产物；使用默认路径时无需）。**请确保盘符 `P:` 未被占用**：`pc-build.ps1` 会临时把仓库映射到 `P:`，以绕开 MSVC/Cargokit 对中文/长路径的限制。Release 构建不需要 Android 工具链；FRB 生成的 Dart/Rust 绑定已入库，通常无需重新运行 codegen。

### 步骤（在仓库根目录执行）

```powershell
# 1. 从源码构建 FFmpeg sidecar（首次构建执行；需要联网访问 GitHub、MSYS2 镜像与 ffmpeg.org）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-ffmpeg-sidecar.ps1 -BootstrapMsys
# 产物默认在 D:\toolchains\ffmpeg-sidecar；已有匹配的 sidecar 包时跳过本步

# 2. 构建 Release 应用并打包安装器（工作区须干净）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\package-windows.ps1 -Version 0.5.0 -Build 5

# 3. 校验产物（脚本已写出 SHA256SUMS.txt）
Get-FileHash .\dist\personal-music-0.5.0-windows-x64-setup.exe -Algorithm SHA256
Get-Content .\dist\SHA256SUMS.txt
```

- FFmpeg sidecar 固定二进制：`ffmpeg.exe` SHA-256 = `88fae6abc7d4fe1d71b7c263ccc2bfadcdc2c9ba2b0ec2cb0a6f3c26d52d52ee`；`ffprobe.exe` SHA-256 = `263767a37bed72b1706fd6f74eeae5c0919374d116342c96335ec81e8f826a1d`。**从源码重建时请保持默认 `-Root D:\toolchains\ffmpeg-sidecar`**：FFmpeg 会把构建路径写进二进制（`.rdata`）并影响 PE 校验和，换根重建的 SHA-256 与 pinned 不同，会被打包/运行校验拒绝。`package-windows.ps1` 会再次校验 pinned 哈希、manifest、LGPL-only configure、`SHA256SUMS.txt` 中列出的全部文件（官方归档 51 条；全新重建 50 条，少的是测试产物 `compliance/config/relink-helper-test.log`）及合规材料，不匹配即失败。
- 第 1、2 步都可能需要联网：第 1 步下载 MSYS2 组件与 FFmpeg 源码，首次第 2 步下载 Dart/Rust 依赖（版本由 `pubspec.lock`/`Cargo.lock` 固定）。如需代理，请为 PowerShell 与 MSYS2/pacman 子进程配置代理（pacman 使用 `http_proxy`/`https_proxy` 环境变量）。
- 如果工具装在其它位置，可给 `package-windows.ps1` 传入 `-IsccPath <ISCC.exe>`、`-FfmpegSidecarDir <sidecar 根目录>`、`-WorkRoot <D 盘临时目录>`、`-OutputDir <输出目录>`；完整参数、步骤与版本规则见 [Windows 打包说明](docs/release/WINDOWS_PACKAGING.md)。
- 重新构建或更换 sidecar 后，必须重新执行完整 Release 构建（不要用 `-SkipBuild` 复用旧 runner）：打包脚本会核对 runner 内 `ffmpeg\` 与输入 sidecar 包的二进制、manifest 和清单一致。
- 仓库内的 `docs/release/sbom.cdx.json`、`THIRD_PARTY_NOTICES.md`、`license-texts/` 是针对 **0.5.0+5** 预生成的合规材料，打包前会强制校验。使用归档 sidecar 包、只构建当前候选版时无需重新生成；若修改版本，或重建 sidecar 后需要对外分发，请按 [docs/release/README.md](docs/release/README.md) §3 同步/重新生成（重建的 sidecar manifest 构建时间/清单哈希会变化，预生成 SBOM/通知中的 FFmpeg 元数据需同步；需要 Python 3.12、已填充的 pub/cargo 缓存与同版本 sidecar）。
- **可复现性边界**：Dart/Rust 依赖由 `pubspec.lock` / `Cargo.lock` 锁定，FFmpeg 二进制与合规材料由 SHA-256 锁定，因此同一提交、同一工具链可得到同版本、同功能与同随包文件的应用和安装器；但 Flutter/Inno Setup 的时间戳与压缩、以及外部工具版本可能使最终安装器的字节级 SHA-256 不同。FFmpeg sidecar 从零重建还受 MSYS2 pacman 滚动包版本影响（作者所用版本记录在 sidecar 的 `compliance/config/toolchain-versions.txt`）；需要严格同哈希时，请使用已归档的同版本 sidecar 包。
- 安装器**未签名**，运行/安装时可能出现 SmartScreen 或未知发布者提示；这是本地构建产物，不是 GitHub 正式 Release，请勿把它当作官方发布物分发。正式发布门禁与流程见 [RELEASE_CHECKLIST.md](docs/release/RELEASE_CHECKLIST.md)。

## 文档入口

- [开发计划 v2.0](docs/开发计划/README.md)：范围、架构、切片与验收。
- [开发记录 §20](docs/开发记录/README.md)：逐轮进度、角色分工、判定与证据索引（当前状态以该文件为准）。
- [PC 优先开发计划](docs/开发记录/PC优先开发计划.md)：所有者 2026-12-25 决定（App 测试暂缓，先完成 PC）。
- [S2-05 契约冻结](docs/design/2026-12-28-s2-05-shared-contract-freeze.md)、[S2-05 状态盘点](docs/evidence/2026-12-28-pc-s2-05-status.md)。
- 证据索引：[S0 索引](docs/evidence/S0.md)（S0 专册）、[S2 证据索引](docs/evidence/S2.md)、[S3 证据索引](docs/evidence/S3.md)（PC 侧先行）、[P3 证据索引](docs/evidence/P3.md)、[S3-02 PC 验证](docs/evidence/2026-12-28-pc-s3-02.md)、[P3 核心独立 QA](docs/evidence/2026-12-28-p3-core-qa.md)、[PC12 综合](docs/evidence/2026-12-28-pc12.md)、[PC12 合规](docs/evidence/2026-12-28-pc12-compliance.md)、[PC12 真实强杀](docs/evidence/2026-12-28-pc12-kill-recovery.md)、[PC12 安装走查](docs/evidence/2026-12-28-pc12-installed-smoke.md)、[PC12 QA](docs/evidence/2026-12-28-pc12-qa.md)；各 S1/S2/P3 细节证据与报告在 `docs/evidence/`。
- [PRD 交互原型 v0.2](PRD/README.md)：静态原型，不是生产实现。
- 内部调研/审查报告保留在本地，不随仓库发布（部分开发文档中引用它们的链接不可用）。
- [Windows 打包说明](docs/release/WINDOWS_PACKAGING.md)、[发布清单](docs/release/RELEASE_CHECKLIST.md)、[发布 README](docs/release/README.md)。
- S3-02 PC 远程访问[设计](docs/design/2026-12-28-s3-02-pc-remote-host.md)与 [S3-02 合规证据](docs/evidence/2026-12-28-s3-02-release-compliance.md)；[PC12 发布合规实现证据](docs/evidence/2026-12-28-pc12-compliance.md)。

## 当前技术路线

- Windows：Flutter UI + Dart/shelf 本地服务与 drift/SQLite 曲库（schema v7；PC9 上传/写回表已建）+ Rust 音频/元数据/文件原语核心（Symphonia、cpal、lofty、FRB 2.13；APE/Opus 经 FFmpeg sidecar）+ FFmpeg 子进程。
- Android：Flutter UI + Kotlin `MediaSessionService` + Media3 ExoPlayer；播放状态以原生服务为唯一真源；当前按所有者决定暂缓客户端验收，旧骨架保留。
- 共享：纯 Dart 契约/领域规则（`pm_contract`、`pm_domain`）、HTTP 客户端 `pm_client`、更新核心 `pm_update`、DSP 规格与测试向量；不共享 PC 数据库 schema。

## 本地验证入口

- Dart 契约/领域/更新/客户端：见 [pm_contract](packages/pm_contract/README.md)、[pm_domain](packages/pm_domain/README.md)、[pm_update](packages/pm_update/README.md)、[pm_client](packages/pm_client/README.md)（PC 应用仅作 dev/测试依赖）。
- 服务与曲库：见 [pc_core](services/pc_core/README.md)（`dart pub get && dart analyze && dart test`）。
- Rust 核心：见 [native/rust_core](native/rust_core/README.md)（MSVC；`cargo test --offline`，sidecar 用例需 `PM_FFMPEG_SIDECAR`，env.ps1 默认设置）。
- PC Windows 构建/测试：见 [apps/pc](apps/pc/README.md) 与 `scripts\pc-build.ps1`（Release 需显式 `-PmVersion/-PmBuild`；本机中文路径通过 subst；打包见 [WINDOWS_PACKAGING](docs/release/WINDOWS_PACKAGING.md)）；从零构建安装器见[从源码构建 Windows 安装包](#从源码构建-windows-安装包)。
- Android 构建/插件：见 [apps/app](apps/app/README.md) 与 [android_media](plugins/android_media/README.md)（未真机验收/暂缓）。
- CI：`.github/workflows/ci.yml` 已建立但**未在远端执行**；本机验证以各证据日志为准。

## 开发约束（摘要）

- 先有能听的 PC，再做手机远程、写入与发布；每个切片必须有真实证据。
- 不提交密钥、Token、证书、个人曲库或大体积构建产物。
- 测试只用复制/合成音频，不修改真实曲库。
- 未实测的设备、平台或版本缺口必须在开发记录中写明，不得写成通过；写回/上传坚持不假成功、不改原文件、不覆盖用户数据。

## 许可证

MIT，版权人暂记为 `a845742985`。详见 [LICENSE](LICENSE)。
