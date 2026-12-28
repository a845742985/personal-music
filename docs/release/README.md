# 发布合规材料说明（docs/release）

> **状态（2026-12-28，PC 发布口径）**：A3/A4/A5/C2 的 PC 侧发布合规实现已完成并通过自动校验（生成器 `--strict`、固定 CycloneDX 1.5 schema、A5 许可证原文包校验、打包脚本 staging 干跑）。**这不等于 S5 发布门禁通过**：所有者/法务人工复核（A2/A6/D8）、Android Gradle/Maven 与 Android Media3 FFmpeg 扩展（C1/B6）、带 tag 的正式发布、真实安装器重建/安装验证与最终双端 `SHA256SUMS.txt` 仍未完成。版本仍为 `0.5.0+5`，本轮未升级版本。
> 本目录的 `THIRD_PARTY_NOTICES.md`、`sbom.cdx.json`、`license-texts/` 均由 `scripts/generate-release-compliance.py` v2.1.0 生成；**默认口径为 PC release（Windows x64）发布依赖图**：`apps/pc` 运行期 Dart 依赖 + `apps/pc/rust`（`pm_bridge`，cargokit 实际构建根）normal Rust 依赖 + PC FFmpeg sidecar。
> 全量 lockfile 审计口径（含 dev/test/build 依赖）改用 `--scope full` 并必须输出到 `docs/release` 之外的独立目录；它不再覆盖本目录，也不是发布口径。

## 1. 目录与角色

| 文件 | 角色 | 当前状态（2026-12-28） |
| --- | --- | --- |
| [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) | PC 发布范围第三方组件声明、FFmpeg 章节、A5 说明、许可证全文附录 | 由生成器 v2.1.0 以 release 口径重新生成；`--strict` PASS；149,647 B，SHA-256 `dcc88e44ddbfdf31e012c5817d4f06dbf86a8bb7a1794b0148a45d753c8dc2c1`。覆盖 145 个发布范围 Dart/Rust 组件 + FFmpeg = 146 SBOM 组件；不含 dev/test/build-only 组件与 Android 依赖 |
| [sbom.cdx.json](sbom.cdx.json) | CycloneDX 1.5 SBOM（PC release 口径） | 146 个 `components`（145 + FFmpeg），根应用在 `metadata.component`；360,599 B，SHA-256 `17fa919e6a878736dfe7b9aa5c9ce32d1fa2198268b821900049dfa3ef4d508a`，`serialNumber=urn:uuid:c6e80faa-a980-52fc-a8ad-4995c1f54fda`；固定 1.5 schema `validation_errors=0` |
| [license-texts/](license-texts/) + [license-texts/manifest.json](license-texts/manifest.json) | **A5** 每组件许可证/法律原文包与确定性清单 | 146 个组件目录（与 SBOM `components` 一一对应，含 Flutter SDK、自有包与 FFmpeg）、266 个文件、4,051,177 B（其中 11 个嵌套合法声明文件，涉及 10 个组件）；manifest 184,841 B / SHA-256 `67d491ab145cb9c03021aca01d2e1a2947a16c774ea3055117cb4d26ef343a82`；7 个 Rust crate 使用标准原文回退（见 §4.2） |
| [legal/learning.md](legal/learning.md)、[legal/disclaimer.md](legal/disclaimer.md)、[legal/privacy.md](legal/privacy.md)、[legal/licenses.md](legal/licenses.md) | 四份产品法律文本 | 已提供；`licenses.md` 本次仅按 PC 发布口径与 A5 事实同步；**仍需所有者/法务复核（A2/D8 未关闭）** |
| [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) | S5-03 发布打包与人工放行清单 | A3/A4/A5/C2（PC 口径）及 B4/B5/F9 已按证据更新；A2/A6/D8/Android/正式发布等仍未关闭，整体**不可放行** |
| [tools/validate_sbom_schema.py](tools/validate_sbom_schema.py) | 固定 CycloneDX 1.5 schema 校验工具（需临时 `jsonschema`） | 已复跑：release 146 组件版与 full 327 组件版均 `validation_errors=0`（jsonschema 4.26.0，固定 commit） |
| [tools/validate_license_texts.py](tools/validate_license_texts.py) | A5 原文包校验工具（仅标准库） | 新增；对 release 输出：`components=146, files=266, nested_files=11, nested_components=10, fallback=7, validation_errors=0`（校验 nested 标记与 totals.nestedFiles/nestedComponents） |
| [WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md) | Windows 打包/安装器说明 | 已同步：A5 缺失改为**强制阻断**，staging 复制到 `licenses\third-party-texts\` 并校验 manifest/文件哈希；本轮只做 staging 干跑，未重新编译/安装真实安装器 |
| [docs/evidence/2026-12-28-pc12-compliance.md](../evidence/2026-12-28-pc12-compliance.md) | 本次合规实现证据（C2/A5/打包/文档） | 新证据记录命令、计数、哈希、schema、打包干跑与未覆盖项（2026-12-28） |
| 历史证据 | [s3-02-release-compliance](../evidence/2026-12-28-s3-02-release-compliance.md)、[pc-compliance](../evidence/2026-12-28-pc-compliance.md)、[windows-packaging](../evidence/2026-12-28-windows-packaging.md)、[windows-install-validation](../evidence/2026-12-28-windows-install-validation.md)、[pc-install-drill](../evidence/2026-12-28-pc-install-drill.md) | 旧证据未修改；其中 326/327 组件与 schema 结果属于旧的 full lockfile 口径或候选构建时点，不能当作当前发布口径 |
| `scripts/generate-release-compliance.py`（仓库 `scripts/`） | 生成器 v2.1.0 | 默认 `--scope release`；仅标准库；可调用本机 `flutter`/`cargo` 生成依赖图或读取预生成 JSON；原子写入 |
| [scripts/package-windows.ps1](../../scripts/package-windows.ps1) | Windows 打包主脚本（ASCII-only / PS 5.1） | 新增 `Assert-LicenseTextsBundle`，preflight/staging 强制校验 A5 原文包 |

## 2. 当前自动核对结果（2026-12-28）

- **生成器 release `--strict`：PASS（退出码 0）**。命令见 §3（已加载 `scripts/env.ps1`；Python 3.12.14；本机 Flutter 3.50.4 / Cargo/Rust 1.101.0）。`UNRESOLVED` 0；GPL 类表达式 0；原始文本无阻断命中（仅 `sky_engine` 合并声明的非阻断 `GPLv2` 提及）；MPL-2.0 的 Symphonia 8 个 crate 仍为弱 copyleft 清单；FFmpeg `ok`；LICENSE PASS；README 检查 PASS（非门禁）。
- **发布范围计数（实跑结果，不硬编码）**：
  - Dart：`apps/pc/pubspec.lock` 78 条 = 发布图可达 **58**（hosted 49、Flutter SDK 4、path 5、other 0）+ 排除 **20**（root 及其 dev 依赖路径；含 `flutter_test`、`flutter_lints`、`integration_test`、`pm_client@0.1.0` 等）。`crypto`、`sqlite3` 在 lockfile 中标记为 dev，但被运行期依赖可达，按图保留。依赖图：`flutter pub deps --json`（在 `apps/pc`）；root `personal_music_pc@0.5.0+5` 位于 SBOM `metadata.component`，不计入 `components`。规范化图 SHA-256 `6ce4421c96f26037d24d5c1036e475265bb1f681e6a8351a052791458db62fcd`。
  - Rust：**发布根为 `apps/pc/rust/Cargo.toml`（`pm_bridge@0.1.0`，cargokit 在 Windows 实际构建的根；`native/rust_core` 的 `pm-audio` 通过路径依赖纳入）**。`apps/pc/rust/Cargo.lock` 171 条；`cargo metadata --offline --locked --filter-platform x86_64-pc-windows-msvc` 解析 91 个候选（含 root）→ normal 可达 **87**（registry 85 + 自有一方 2：`pm_bridge`、`pm-audio`）+ 图内排除 **4**（dev/build-only：`autocfg@1.1.0`、`build-target@0.4.0`、`cc@1.0.83`、`version_check@0.9.4`）；其余 **80** 个 Cargo.lock 条目不在该 Windows 平台过滤图中。规范化图 SHA-256 `be78eb3f0c08093c6628b4a360af7f5291bf48f8bd00829f9f27e6b523d6e2b8`。
  - **为什么不用 `native/rust_core` 单根**：实测 `native/rust_core` 单根仅 56 个候选 → 55 个 normal 可达（registry 54 + `pm-audio`），会漏掉实际链接进 exe 的 `pm_bridge` 与 `flutter_rust_bridge` 等（以及其传递依赖），并且重叠 crate 的锁定版本可能与 `apps/pc/rust/Cargo.lock` 不同。默认发布口径采用真实构建根；`--cargo-manifest native/rust_core/Cargo.toml` 仅用于审计（可复现 114 组件：58+55+FFmpeg）。
  - 合计：发布范围组件 **145** = 第三方 138 + 项目自有 7（Dart path 5、Rust local 2）；FFmpeg sidecar 1；**SBOM 组件 146**。旧 full 审计口径仍可复现：8 个 Dart + 2 个 Cargo 锁文件、326 个锁定组件 + FFmpeg = **327** 个 SBOM 组件（与旧证据的 326/327 一致；当前 full 输出哈希因生成器版本/范围标识更新而变化，见 §3）。
- **A5 许可证原文包**：146 个组件目录、266 个文件、4,051,177 B（其中 11 个嵌套合法声明文件，涉及 10 个组件）。文件来源：pub 缓存（Dart hosted，含 `LICENSE-other.md` 等多许可证文件与 26 个 `AUTHORS` 等附属文件）、cargo registry、Flutter SDK（`sky_engine` 的合并 `license` 约 1.3 MB）、仓库根 `LICENSE`（自有包）、FFmpeg `compliance/licenses/`（5 个文件）。`AUTHORS`/`NOTICE`/`PATENTS`/`COPYRIGHT` 仅随附，不参与许可证识别。嵌套合法声明文件按统一规则递归收集（pub/cargo 组件根、basename 以 LICENSE/COPYING/UNLICENSE/NOTICE/AUTHORS/PATENTS/COPYRIGHT 开头或含 licen[sc]e、文本文件、单文件≤8 MiB、每组件≤64 候选、深度≤16、不跟符号链接、不越出组件根）；本次 11 个候选全部为 UTF-8 文本（最大 drift NOTICES 1,498,914 B），无跳过、无二进制/编码/超限警告：`characters` 的 `third_party/Wikipedia/License CC BY-SA 3.0.txt` 与 `third_party/Unicode_Consortium/UNICODE_LICENSE.txt`、`crypto` 的 `third_party/wycheproof/LICENSE`、`drift` 的 `extension/devtools/build/assets/NOTICES`、`file_selector_{android,ios,linux,macos,windows}` 的 `pigeons/copyright.txt`、`sqlite3` 的 `example/custom_extension/LICENSE`、`dart-sys` 的 `dart-sdk/LICENSE`；它们在 manifest 中 `nested=true`，不参与许可证识别，CC BY-SA 3.0 与 Unicode 条款仍需 A6 人工复核。清单与文件校验：`validation_errors=0`、`missing_components=0`（见 §5 命令）。
- **A5 回退声明（7 个 Rust crate）**：`dart-sys@4.1.5`、`dasp_sample@0.11.0`、`flutter_rust_bridge@2.13.0`、`flutter_rust_bridge_macros@2.13.0`、`lofty@0.26.0`、`lofty_attr@0.14.0`、`ogg_pager@0.8.0` 的 crates.io 发布包未包含该 crate 自己的顶层 LICENSE 文件（仅 `Cargo.toml` 声明 `MIT` 或 `MIT OR Apache-2.0`；`dart-sys` 另有嵌套 `dart-sdk/LICENSE` 已收入 A5）。原文包使用缓存中内容经精确识别为同一许可证的标准原文替代，清单中 `origin=canonical-license-fallback`、`fallbackSource` 记录来源缓存相对路径（共 12 个回退文件）。**这不是这些 crate 自带文件，需 A6 人工复核**。
- **生成物哈希**：见 §1 表；生成器两次连续运行得到相同 SBOM/通知/清单哈希（确定性）；预生成图模式与工具图模式得到相同组件集合与图哈希，但 SBOM/清单会因记录图获取方式的元数据不同而哈希不同（组件集合、A5 内容一致）。
- **固定 CycloneDX 1.5 schema**：release 146 组件 SBOM 与 full 327 组件 SBOM 均 `validation_errors=0`（jsonschema 4.26.0；schema 固定 SHA-256 与 §5 一致；SBOM 校验前后哈希不变）。
- **离线法律资产**：`python scripts/sync-legal-assets.py` 已复制 `legal/licenses.md` 与 `THIRD_PARTY_NOTICES.md` 到 `apps/pc/assets/legal/`；`--check` 通过（5 个文件 + pubspec 条目）。
- **打包 staging 干跑（本轮）**：`package-windows.ps1 -Version 0.5.0 -Build 5 -SkipBuild -SkipInstallerCompile -AllowDirty` 对已存在的 0.5.0+5 Release runner（exe SHA-256 `1ad4d51b…92f9`）通过；preflight 校验 SBOM 根版本、license-texts（146/266/nested 11/4,051,177，manifest sha256 `67d491ab…3a82`）、FFmpeg 材料；staging 12,331 文件 / 286.2 MB，暂存的 `sbom.cdx.json`/`THIRD_PARTY_NOTICES.md`/`licenses\third-party-texts\manifest.json` 哈希与源一致，`licenses\third-party-texts\` 共 267 个文件（266 + manifest，4,236,018 B）。**未编译新安装器、未安装；未重新构建 Release**（因工作区脏且预算/范围如此；完整证据见 [pc12-compliance](../evidence/2026-12-28-pc12-compliance.md)）。
- **full 审计口径复现**：`--scope full --out-dir D:\toolchains\cache\pm-compliance-full --strict` 退出码 0；Dart 8 lockfiles / 412 条目 / 133 唯一，Cargo 2 lockfiles / 288 条目 / 193 唯一，合计 326 + FFmpeg = 327 个 SBOM 组件；该输出**不在仓库内**、不生成 `license-texts`，仅证明旧全量口径仍可复现。对 `D:\toolchains\cache\pm-compliance-full\sbom.cdx.json` 的固定 1.5 schema 校验 `validation_errors=0`。

## 3. 重新生成与门禁

在仓库根（Windows PowerShell 5.1 需 `-ExecutionPolicy Bypass`）：

```powershell
. .\scripts\env.ps1
& 'C:\Users\84574\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' `
  scripts/generate-release-compliance.py --scope release --strict
```

- 默认参数等价于 `--scope release --cargo-manifest apps/pc/rust/Cargo.toml --out-dir docs/release`；输出为 `THIRD_PARTY_NOTICES.md`、`sbom.cdx.json`、`license-texts/`（整目录原子替换）。生成器不写入当前运行时间戳；SBOM 的 FFmpeg 组件属性 `pm:ffmpeg-build-utc` 与通知中的构建时间来自 FFmpeg 输入元数据（合规证据），仅在显式传入 `--timestamp` 时再写 SBOM `metadata.timestamp`；`serialNumber` 由规范化内容派生。
- release 依赖图默认调用本机工具（需要 `flutter` 在 `apps/pc` 可运行 `pub deps --json`，`cargo` 可运行 `metadata --format-version 1 --offline --locked --filter-platform x86_64-pc-windows-msvc --manifest-path apps/pc/rust/Cargo.toml`）。工具可从 `--flutter-exe`/`--cargo-exe` 指定；生成器会校验图根、每个可达包的版本/来源与锁文件一致，并做依赖图完整性校验：Dart 的 `apps/pc/pubspec.yaml` 运行期 `dependencies` 必须全部出现在 root `directDependencies` 且可达（缺失或多余均报错），`pubspec.lock` 中 `dependency: direct main` 的包必须可达；Cargo 根包的非可选、非目标过滤 normal 依赖必须出现在 `resolve.nodes[root].deps` 且可达，并与 `Cargo.lock` 的根依赖声明交叉校验。工具图与预生成图均执行上述校验。**工具缺失/图与锁文件不一致/图完整性校验失败/JSON 非法时在生成前明确报错退出 1（不写输出、不回退），绝不静默退回全量 lockfile 口径。**
- 离线/固定图复现：`--dart-deps-json <flutter pub deps --json 输出>` 与 `--cargo-metadata-json <cargo metadata --format-version 1 --offline --locked --filter-platform x86_64-pc-windows-msvc --manifest-path apps/pc/rust/Cargo.toml 输出>`；两者可同时或单独提供，仍会与 `pubspec.yaml` 的运行期直接依赖、根包 normal 依赖及锁文件做上述完整性校验。预生成图只读 JSON，不写回锁文件。**受信边界（QA P3-7）**：完整性校验覆盖图根、root 的直接/运行期依赖与锁文件 direct main（Dart）/根 normal 依赖（Rust），以及每个可达包的版本/来源；非根的传递依赖边仍以输入图为准（不逐边复核）。正式发布请优先使用本机 `flutter pub deps`/`cargo metadata` 工具模式，并在干净克隆中复算图/哈希；预生成图仅用于离线审计/复现，不应来自不受信来源。
- 其他 release 参数：`--pub-cache`、`--cargo-registry`、`--flutter-root`、`--ffmpeg-compliance-dir`、`--ffmpeg-metadata`、`--no-ffmpeg-exec`、`--cargo-manifest`（审计替代根，默认不使用）、`--timestamp`。
- 全量审计口径（**非发布口径**，含 dev/test/build 与全部 workspace 锁文件独占依赖）；`plugins/android_media/pubspec.lock` 虽源自插件模板但已刻意入库，保证干净检出下自动发现 8 个 Dart 锁文件、full 审计（326+FFmpeg=327）可复现；若修改该插件依赖，请同步提交锁文件并重跑 full/发布核对：

```powershell
& <python> scripts/generate-release-compliance.py --scope full --out-dir docs/release-full-audit --strict
```

  `--scope full` 必须输出到 `docs/release` 之外的目录（按解析后的路径拒绝 `docs/release` 及其任何子目录）；不生成/不校验 `license-texts`；可与 release 产物并存。旧参数 `--include-build-tools`、`--extra-dart-lockfile`、`--extra-cargo-lockfile` 仅 full 可用。
- `--strict` 门禁（失败退出 2，文件仍写出供审阅）：LICENSE 校验失败；UNRESOLVED > 0；GPL 类表达式或原始文本白名单外命中；FFmpeg 状态非 `ok`；依赖图/锁文件不一致或图不可得；**release 的 license-texts 存在缺失组件、缺失许可证原文、空文件/空包、失败的回退**。README 检查仅告警。依赖图完整性校验（pubspec/根依赖/直接依赖交叉核对）属于生成前校验，失败退出 1 且不写出文件。
- `--out-dir` 不是默认目录时，通知内的相对链接会被替换为代码形式的路径；SBOM/清单内容不依赖输出目录。A5 `manifest.json` 与依赖图/清单的 `sourceRef` 使用缓存/仓库相对路径，不含本机绝对路径；生成器不写入当前运行时间戳。**SBOM/通知的 FFmpeg 合规元数据是上游输入证据**：`pm:ffmpeg-configure` 保留构建前缀（如 `/d/toolchains/ffmpeg-sidecar/build/install`），FFmpeg 组件属性 `pm:ffmpeg-build-utc` 与通知中的构建时间保留 `2026-12-28T02:53:59Z`；这些是 FFmpeg 合规材料的一部分，不是生成器运行时间或生成器写入的本机路径，生成时不做脱敏。
- 重新生成后必须执行：
  1. `python docs/release/tools/validate_license_texts.py --sbom docs/release/sbom.cdx.json --license-texts docs/release/license-texts`（应看到 `validation_errors=0`、`missing_components=0`）。
  2. 固定 schema 校验（§5）。
  3. `python scripts/sync-legal-assets.py` 后 `python scripts/sync-legal-assets.py --check`。
  4. 清点并删除临时图/日志文件（如 `docs/release/.tmp-*`）与 `__pycache__`；不要把临时文件入库。

## 4. 发布范围、SBOM 与 A5 许可证原文包

### 4.1 发布范围（`--scope release`，默认）

- **Dart**：在 `apps/pc` 执行 `flutter pub deps --json`；从 root 的 `directDependencies`（运行期直接依赖）出发沿每个可达包的 `dependencies` 取闭包。**不得用 root 的 `kind=dev` 列表直接筛除**：可达集合中若有包同时在锁文件标 dev（本快照 `crypto`、`sqlite3`），仍按运行期可达保留。root 本身只进入 SBOM `metadata.component`，不进入 `components` 或 A5 组件目录（其根 LICENSE 随安装包分发，自有包目录中也各有副本）。图的可达/排除名单、候选数、规范化 SHA-256 写入 SBOM metadata 与通知 §1.1。
- **Rust**：对 `apps/pc/rust/Cargo.toml`（`pm_bridge`）执行上述 `cargo metadata` 命令；从 `resolve.root` 出发仅沿 `deps[].dep_kinds[].kind == null` 的 normal 边遍历，排除 dev/build 与目标过滤掉的部分。root `pm_bridge` 与路径依赖 `pm-audio` 计入 `components`（自有 local）。**发布口径根不是 `native/rust_core` 单根**；`--cargo-manifest` 仅用于审计/对比。可达/排除数、Cargo.lock 中不在平台过滤图的条目数、图 SHA-256 均写入 SBOM metadata 与通知。
- **FFmpeg**：PC sidecar（`ffmpeg.exe`/`ffprobe.exe`）仅在合规材料状态 `ok` 时进入 SBOM；完整合规材料与源码/重链接说明见 §6。Android/App、Android Media3 FFmpeg 扩展不在任何 release 口径内。
- `components` 顺序固定（生态/来源/名称/版本）；`bom-ref` 规则保持不变；每个组件属性增加 `pm:release-scope=included`、`pm:release-selection`、`pm:license-texts-directory`，release 的 `pm:dependency-kinds` 改为 `release-runtime-reachable`/`release-normal-reachable`，锁文件原始 dependency 标记另存 `pm:lockfile-dependency-kinds`；不再写 `pm:direct-dev-only`（只含 dev 的组件已被排除）。`metadata.properties` 记录 `pm:scope-mode=release`、`pm:release-graph-dart`/`pm:release-graph-rust`、`pm:release-excluded-dart`/`pm:release-excluded-cargo`、`pm:license-texts` 等；均可机读。
- 许可证编码沿用：Rust 优先 `expression`；Dart 单/多许可证用 `license.id`（固定 1.5 SPDX 枚举外的 `Unicode-3.0` 用 `license.name`）；多许可证对象不表示 SPDX OR/AND 结论（`pm:license-multi-note`）；`UNRESOLVED` 不写 licenses。许可证识别是启发式工程辅助，不是法律意见。
- `--scope full` 保持旧行为：自动发现 `apps/pc` 等全部 8 个 `pubspec.lock` 与 2 个 `Cargo.lock`，全量 326 个锁定组件 + FFmpeg；通知/SBOM 明确标记 full 审计与非发布口径；不得作为发布声明。

### 4.2 A5 许可证原文包（`license-texts/`）

- 目录：`license-texts/<ecosystem>/<name>@<version>/`（`dart`、`rust`、`ffmpeg`；目录名经过安全字符规范化，不含路径穿越）。每个 SBOM 组件恰好一个目录；文件保留来源原文件名（Flutter SDK 组件保留包内相对路径，如 `packages/flutter/LICENSE`、`bin/cache/pkg/sky_engine/license`）。
- 收集（A5 = 顶层许可证/附属文件 + 嵌套合法声明文件）：Dart hosted 取 `pub 缓存包目录` 下的 `LICENSE*/COPYING*/UNLICENSE*` + `NOTICE*/AUTHORS*/PATENTS*/COPYRIGHT*` 顶层文件；Rust registry 同样收集（含 `Cargo.toml license-file` 指向的文件）；Flutter SDK 按 `flutter`/`sky_engine`/子包 LICENSE 规则收集并加入 SDK 根 `AUTHORS`（SDK 包不做嵌套递归；否则源码 `licenses.dart` 会被 basename 规则误命中）；自有一方包使用仓库根 `LICENSE`；FFmpeg 使用 `compliance/licenses/` 下全部文件（LICENSE.md、COPYING.LGPLv2.1、COPYING.GPLv2/GPLv3、COPYING.LGPLv3；后两者为上游源码树文件，不表示启用 GPL）。**嵌套**：对 pub-cache 与 cargo-registry 组件根递归扫描，候选仅限 basename 以 `LICENSE/COPYING/UNLICENSE/NOTICE/AUTHORS/PATENTS/COPYRIGHT` 开头或含 `licen[sc]e` 的文本文件；边界为组件根内、不跟符号链接、深度≤16、每组件≤64 候选、单文件≤8 MiB；空文件、二进制（NUL/控制字节启发式）、UTF-16 解码失败、越界路径跳过并记录警告；保留相对路径（`nested=true`）。本次 11 个嵌套文件全部为 UTF-8 文本并被收集，0 跳过。附属文件与嵌套文件仅随附，**不**进入许可证识别/风险扫描，避免把 `AUTHORS` 或源码文件当作许可证。
- 清单：`license-texts/manifest.json`（`schemaVersion=1.0`，`json.dumps(sort_keys=True, ensure_ascii=False, indent=2)` 语义的确定性 JSON）。字段：`scope`（mode=`pc-release`、Dart/Rust 根、图哈希、排除数）、`sbom`（specVersion/serialNumber/componentCount）、`components[]`（bomRef、ecosystem、sourceType、name、version、scope、directory、sourceCategory、sourceRef、licenseStatus、licenseIds、licenseExpression、licenseDisplay、fallback、files[]、缺失原因）、`totals`（components/files/bytes/fallbackComponents/fallbackFiles/nestedFiles/nestedComponents/missingComponents）、`sourceCategories`、`notes`。每个文件记录 `path`（相对 `license-texts/`）、`originalName`、`role`（license/notice/authors/patents/copyright）、`bytes`、`sha256`、`origin`、`sourceRef`；嵌套文件额外有 `nested=true`；回退文件另有 `fallbackSource`。**不写本机绝对路径、不写时间戳**。
- 一一对应/完整性：manifest 组件集合与 SBOM `components` 的 bomRef/name/version 一一对应（146 = 146），并绑定 SBOM `serialNumber`；每个组件至少一个 license 角色、非空文件；清单文件与磁盘文件双向一致（无缺失、无未列文件、无空包）；并校验字节数与 SHA-256、`nested` 标记（仅嵌套路径允许为 true）与 `totals.nestedFiles/nestedComponents`（本次 11 个文件、10 个组件）。`--strict` 将缺失/空包/无许可证原文计入门禁；`validate_license_texts.py` 与打包脚本可单独复跑。
- 回退：7 个 Rust crate 的发布包无顶层 LICENSE 文件（见 §2），使用缓存中精确识别为相同许可证的原文替代并明确标记；回退选择只基于顶层组件文件且先于嵌套扫描执行，因此嵌套文件不会替代回退（例如 `dart-sys` 同时有 2 个回退文件与 `dart-sdk/LICENSE` 嵌套文件）。禁止把 `AUTHORS`、嵌套文件或项目自有 MIT LICENSE 冒充第三方许可证。回退是已知限制，列入 A6 人工复核。
- 打包：`scripts/package-windows.ps1` 在构建前调用同等校验（目录、manifest、schema、SBOM serial、组件一一对应、文件存在/字节数/SHA-256、totals、无空包/未列文件），缺任何项则失败；staging 复制整个 `license-texts/` 到 `licenses\third-party-texts\`（含 manifest），并校验暂存的 SBOM/通知/manifest 哈希与源发布文件一致、staged 文数 = manifest files + manifest。

## 5. 固定版本 schema 校验（可复现）

- 规范 tag：`1.5`；commit：`c320fc0f0b46873864927d9d5684eea7ba439728`；来源：`https://raw.githubusercontent.com/CycloneDX/specification/<commit>/schema/`。
- 固定文件与 SHA-256（与旧证据一致）：

| 文件 | SHA-256 |
| --- | --- |
| `bom-1.5.schema.json` | `067f7824b08653839ea050ae9e09ca48375eadc2652b0e2a299476e7db90335b` |
| `spdx.schema.json`（`$comment=v1.0-3.21`） | `4f6e2b05c05d26a4f2dc5879fbc2fca94b0a28db46289d0c51345621b71cfbfc` |
| `jsf-0.82.schema.json` | `8bae002c25e723db7ee1f26afde680ae1a2b1a8f6b4b4b0fd65dc3becb090aae` |

- 依赖：`jsonschema 4.26.0` 仅在 `%TEMP%\pm-jsonschema` 临时安装（未安装到全局或仓库）；固定 schema 缓存在 `%TEMP%\pm-cdx15-schema`（本轮复用，SHA-256 已由工具核对）。复跑命令：

```powershell
$env:PYTHONPATH = Join-Path $env:TEMP 'pm-jsonschema'
& <python> -X utf8 docs/release/tools/validate_sbom_schema.py `
  --sbom docs/release/sbom.cdx.json `
  --schema-dir (Join-Path $env:TEMP 'pm-cdx15-schema')
# 若缓存缺失，加 --fetch 按固定 commit 下载（需网络）
```

- **本轮结果（2026-12-28，pc12-compliance）**：
  - release SBOM（146 组件，sha256 `17fa919e6a878736dfe7b9aa5c9ce32d1fa2198268b821900049dfa3ef4d508a`）：三个 schema 文件哈希一致；`cyclonedx_spec_tag=1.5`、`cyclonedx_spec_commit=c320fc0f0b46873864927d9d5684eea7ba439728`、`jsonschema_version=4.26.0`、`spdx_schema_comment=v1.0-3.21`、`validation_errors=0`；退出码 0；校验前后 SBOM 哈希不变。
  - full 审计 SBOM（327 组件，`D:\toolchains\cache\pm-compliance-full\sbom.cdx.json`，sha256 `5cae36c46d57b874b019c8e9010a99aea3a3625025c53aa213011e9a08e0f926`）：同样 `validation_errors=0`。
  - 历史结果（旧 325/327 组件全量版）仍见 [S3-02 合规证据](../evidence/2026-12-28-s3-02-release-compliance.md)；本轮 146 组件版结论以本条与 pc12-compliance 证据为准。

## 6. FFmpeg 合规材料（发布必须随附）

- 控制策略：只接受 LGPL 兼容构建（当前 LGPL-2.1-or-later）；`--disable-gpl --disable-nonfree --disable-version3`。上游附带的 `COPYING.GPLv2`/`COPYING.GPLv3` 是源码树文件，不代表启用了对应组件。
- 本机材料目录：`D:/toolchains/ffmpeg-sidecar`（仓库外，发布时必须打包随附）：`manifest.json`、`bin/ffmpeg.exe`、`bin/ffprobe.exe`、`compliance/source/ffmpeg-9.1`（完整构建树）、`compliance/source/ffmpeg-9.1.tar.xz`、`compliance/relink`（静态库、头文件、链接命令与重链接脚本）、`compliance/config`、`compliance/licenses`（5 个文件）、`SHA256SUMS.txt`、`compliance/README.md`。
- 生成器在本轮仍核对：manifest 版本/哈希、`config/ffmpeg-version.txt`、源码树/归档名、实际 `ffmpeg.exe`/`ffprobe.exe -version`、二进制与 `SHA256SUMS.txt` 逐项 SHA-256、.o/头文件/静态库数量。状态 `ok`；`ffmpeg.exe` sha256 `88fae6ab…52ee`（2,935,296 B）、`ffprobe.exe` `263767a3…6a1d`（2,712,064 B）、manifest sha256 `fd7ec25a…b99`、源码归档 sha256 `1a4d394a…d3e2`。
- A5 的 `license-texts/ffmpeg/ffmpeg@9.1/` 仅放 `compliance/licenses` 的 5 个许可证原文；完整的 source/relink/config 材料仍在安装包 `licenses/ffmpeg/` 下（打包脚本整目录复制并校验）。二者不互相替代。
- 人工/法务复核仍需：IJG/libjpeg 致谢与修改说明（发布物保留 `compliance/licenses/LICENSE.md`；当前构建脚本未修改 FFmpeg 源码，若未来修改须列明）；configure 日志、二进制实际功能与启用组件的最终确认。Android Media3 FFmpeg 扩展未收集、未核验、未纳入本目录。

## 7. 未完成项、阻塞与已知限制

1. **S5 发布门禁未通过 / 不可放行**：本目录完成的是 PC 发布合规范围的材料生成与自动校验，不等于法务审核、Android 合规、正式发布或 clean Win11 验收。
2. **Android P1 阻塞**：Android Gradle/Maven 依赖（Media3 1.11.2、AndroidX、Kotlin 等）与 Android Media3 FFmpeg 扩展材料未纳入通知/SBOM/许可证原文包；本轮未构建 Android。C1/B6 仍未关闭，Android 发布前必须用 Gradle 依赖报告补齐并单独处理 FFmpeg 扩展。
3. **人工/法务复核未完成**：A2（四份法律文本与实现一致性/法务复核）、A6（版权/归属、AUTHORS/NOTICE/多许可证人工判定、7 个回退 crate 的许可证原文来源）、D8（人工放行签字）均未完成。`licenses.md` 本次只同步发布口径与 A5 事实，不构成法务审核；`UNRESOLVED=0` 不等于法律审查通过。
4. **正式发布与下载材料未完成**：无 GitHub 正式 Release/tag、无 Android APK/版本说明、无法务确认、无最终双端 `SHA256SUMS.txt`；根 README 的正式下载页/版本说明仍未提供（C3/C-05 未关闭）。U-02 更新检查限流行为仍待所有者决定。
5. **Windows 打包尚未重新闭环到新发布口径**：本轮仅用已存在的 0.5.0+5 Release runner 做 staging 干跑（`-SkipBuild -SkipInstallerCompile -AllowDirty`），**未重新构建 Release、未编译/安装新安装器**。先前 @68ff4a0 候选安装器（旧 full 口径合规材料、无 `license-texts`）与当前工作区的 release 口径产物不同；提交后必须重新生成、构建、编译安装器、静默安装/升级/卸载与启动演练并归档新哈希。带 tag 正式发布（`-RequireTag`）、干净 Win11/标准用户/快捷方式、默认数据目录启动、签名/SmartScreen 仍未验证。
6. **依赖图可复现性依赖工具链或图快照**：release 生成需要本机 `flutter`/`cargo`（或预生成 JSON）；若版本/锁文件变化或 Flutter/Cargo 解析结果变化，必须重新生成并重验 schema/A5。依赖图哈希可证明两次输入一致，但不等同于独立复算构建。Rust 发布根固定 `apps/pc/rust`；`native/rust_core` 单根只可作 `--cargo-manifest` 审计。
7. **A5/A6 的已知来源限制**：7 个 Rust crate 发布包不带顶层 LICENSE 文件，使用同许可证标准原文回退（12 个文件），不是原始包自带；Flutter SDK `sky_engine` 使用大型合并 `license`（约 1.3 MB）且自动识别只用于索引；多许可证 Dart 包列出多个家族但不表示 OR/AND 结论。**A5 现已覆盖顶层许可证/附属文件 + 嵌套合法声明文件**（pub-cache/cargo-registry 组件根递归；本次 11 个、10 个组件；规则与边界见 §4.2；自动化结果 0 跳过/0 警告）；这些嵌套文件仍属上游子组件/示例/测试资产，可能采用顶层许可证未覆盖的条款（例如 `characters` 的 `third_party/Wikipedia/License CC BY-SA 3.0.txt`、`third_party/Unicode_Consortium/UNICODE_LICENSE.txt`，`crypto` 的 `third_party/wycheproof/LICENSE`，`drift` 的 `NOTICES` 等），**A6 人工复核仍未完成**，不能因原文已随附或顶层许可证已列出而视为已审。原文包只覆盖 SBOM `components`（根应用本身不在 `components`；其 LICENSE 在包根与自有包目录）。另外：Flutter SDK 包不做嵌套递归（避免把源码 `licenses.dart` 误命中）；若未来发布包结构变化，需重新评估。
8. **计数快照**：145 发布组件 / 146 SBOM / 266 原文文件 / 327 full 审计等均为 2026-12-28 快照；任何依赖、锁文件、Flutter/Cargo 解析或版本变化后必须重新运行并重新生成证据。

## 8. 结论

- **可声明（2026-12-28，PC 发布口径）**：
  - 生成器 release `--strict` 通过（退出码 0）：LICENSE、UNRESOLVED 0、GPL 表达式 0、原始文本无阻断命中、FFmpeg `ok`、依赖图/锁文件一致、A5 原文包完整（146 组件 / 266 文件 / 无缺失 / 无空包 / 7 个有标记回退）。
  - SBOM 为 146 个发布范围组件（Dart 58 + Rust 87 + FFmpeg 1）+ 根应用 metadata，CycloneDX 1.5，固定 schema `validation_errors=0`；A5 manifest 与 SBOM 一一对应并绑定 serialNumber，`validate_license_texts.py` 0 错误。
  - 默认发布口径已按真实 PC 依赖图拆分（Dart 运行期闭包 + Rust `apps/pc/rust` normal 闭包 + FFmpeg），排除数（Dart 20、Rust 图内 4、Cargo.lock 平台外 80）与图哈希已记录；full 审计口径仍可复现（326+FFmpeg=327）。
  - 打包脚本已强制校验 A5 原文包并复制到 staging `licenses\third-party-texts\`（267 文件，哈希一致）；staging 干跑通过（12,331 文件 / 286.2 MB）。
  - 离线法律资产已同步（`sync-legal-assets.py` 与 `--check` 通过）。
- **不可声明**：S5 发布门禁通过、S5-02 完成、任何法务/所有者审核通过、Android 合规完成（C1/B6）、正式发布/tag/下载页/版本说明、最终双端 `SHA256SUMS.txt`、clean Win11/标准用户/签名/SmartScreen 验证、带新 A5 材料的真实安装器已产出或安装演练通过、真实手机/LAN 等未验收事项。旧证据中的 326/327 与候选 R2 结果仅代表当时的 full 口径或候选构建。

## 9. Windows 打包与安装器（2026-12-28 更新）

- 运行说明仍见 [WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md) 与 [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) F 节。`scripts/package-windows.ps1` 保持既有参数接口与 ASCII-only / PS 5.1 兼容；本轮改动：A5 缺失不再只告警而是 preflight 直接失败；新增 `Assert-LicenseTextsBundle` 全量校验；staging 复制并校验 `licenses\third-party-texts\`（含 manifest）；安装说明补充原文包位置；`stagedRequired` 增加 manifest 与 FFmpeg 原文文件；staging 后记录 SBOM/通知/清单哈希并核验。
- 工具/许可：Inno Setup 7.1.1 位于 `D:\toolchains\inno-setup\ISCC.exe`（来源/哈希/许可见 WINDOWS_PACKAGING §2 与清单 D4）。
- 已完成（历史，旧口径）：@a9f8e61 的 0.4.0+4 真实 Release/安装器/静默安装卸载；@68ff4a0 的 0.5.0+5 候选构建、安装器（66,072,244 B，sha256 `b8f22804…5fc17`，未签名）、覆盖升级/启动/数据保留演练（[pc-install-drill](../evidence/2026-12-28-pc-install-drill.md)）。这些候选不包含本次新增的 release 口径 SBOM 与 A5 原文包，不能作为新发布产物。
- 本轮已完成：0.5.0+5 Release runner（已存在，exe `1ad4d51b…92f9`，文件/产品版本 0.5.0.5）上的 `-SkipBuild -SkipInstallerCompile -AllowDirty` staging 干跑（退出码 0；工作目录 `D:\toolchains\cache\pm-package\pm-0.5.0-b5-20261228-202052-313c1b30`，staging 12,331 文件 / 286.2 MB，`licenses\third-party-texts\` 267 文件 / 4,236,018 B；staged SBOM/通知/manifest 哈希与源一致）。工作区当时为脏（30 项，`-AllowDirty`），**不代表可发布**。
- 仍未完成：提交并审查本轮改动、按新口径重新生成/复验、真实 Release 重建、带 `-RequireTag` 的正式打包、新安装器编译/签名（默认未签名）/静默安装升级卸载/启动、默认数据目录与 clean Win11 验证、最终双端 `SHA256SUMS.txt`。**结论仍为不可放行。**
