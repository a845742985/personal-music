# PC 发布合规实现证据：发布级依赖拆分（C2）、A5 许可证原文包与打包接线（2026-12-28）

- 日期：2026-12-28（Asia/Hong_Kong）
- 角色：compliance-dev（第 12 轮 PC 端剩余开发）
- 仓库基线：`main @ f71f383`（`docs(release): record 0.5.0+5 candidate build, installer upgrade and installed-exe launch drill`）；工作区含本任务修改与并行 kill-drill 任务的未提交修改（`packages/pm_client`、`services/pc_core`、`apps/pc/integration_test` 等由另一 agent 负责，本任务未触碰）。**未 git commit、未改版本 `0.5.0+5`、未改 `docs/开发记录/`、未改 PC 业务代码或锁文件、未改旧证据文件。**
- 范围：PC 发布级依赖图与拆分（C2）、A5 许可证原文包、打包脚本接线、相关文档与同步。**未运行 Flutter/Rust 功能测试或构建；未编译/安装真实新安装器；未做法务结论。**
- 工具：Python 3.12.14（`C:\Users\84574\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe`）；Flutter 3.50.4 / Dart 3.14.4；Cargo / rustc 1.101.0；Inno Setup 7.1.1；jsonschema 4.26.0（仅 `%TEMP%\pm-jsonschema`）。

## 1. 交付摘要

- **默认发布口径改为 PC release（Windows x64）依赖图**：
  - Dart：`apps/pc` root `personal_music_pc@0.5.0+5` 的 `directDependencies` 闭包（`flutter pub deps --json`）→ `apps/pc/pubspec.lock` 中可达 **58** 个组件（hosted 49、Flutter SDK 4、项目自有 path 5），排除 **20** 个（仅 dev/test 路径：`flutter_test`、`flutter_lints`、`integration_test`、`pm_client@0.1.0` 及独占传递依赖等）；root 只进入 SBOM `metadata.component`。`crypto`、`sqlite3` 在 lockfile 中标为 dev，但被运行期依赖可达，按图保留。
  - Rust：**根为 `apps/pc/rust/Cargo.toml`（`pm_bridge@0.1.0`，cargokit 在 Windows 实际构建的根，经 `apply_cargokit(... ../../../../../../rust pm_bridge)`）**；从 root 只沿 `dep_kinds.kind == null` 的 normal 依赖遍历 → **87** 个组件（registry 85 + 自有 local 2：`pm_bridge`、`pm-audio`）。`apps/pc/rust/Cargo.lock` 171 条；`cargo metadata --filter-platform x86_64-pc-windows-msvc` 候选 91 个（含 root），图内排除 **4** 个 dev/build-only（`autocfg@1.1.0`、`build-target@0.4.0`、`cc@1.0.83`、`version_check@0.9.4`），另有 **80** 个锁文件条目不在此 Windows 平台过滤图中。
  - FFmpeg PC sidecar 1 个（状态 `ok`）。合计发布范围组件 **145**（第三方 138 + 自有 7）；**SBOM `components` 146**；旧 full 审计口径 `--scope full` 仍可复现 8 Dart + 2 Cargo 锁文件、326 锁定组件 + FFmpeg = **327**。
  - **与任务书原建议的偏差（lead 已确认）**：不采用 `native/rust_core` 单根。实测 `native/rust_core/Cargo.toml`（`pm-audio`）候选 56 → normal 可达 **55**（registry 54 + `pm-audio`），会漏掉实际链接进 exe 的 `pm_bridge` 与 `flutter_rust_bridge` 等，且两个 `Cargo.lock` 对重叠 crate 的解析版本不同（例如 `bitflags` 2.11.0 vs 2.13.2、`cfg-if` 1.0.0 vs 1.0.5）。默认改用真实构建根；`--cargo-manifest` 保留用于审计（可复现 `native/rust_core` 单根的 58+55+1=114 组件，非发布口径）。
- **生成器**：`scripts/generate-release-compliance.py` 升级到 v2.1.0，仅标准库；默认 `--scope release`；release 依赖图通过本机 `flutter pub deps --json` / `cargo metadata --format-version 1 --offline --locked --filter-platform x86_64-pc-windows-msvc` 生成，支持 `--dart-deps-json`/`--cargo-metadata-json` 预生成图；图根/版本/来源与锁文件逐项校验，工具缺失/图非法明确退出 1，**不静默回退全量 lockfile 口径**。`--scope full` 必须指定 `docs/release` 之外的 out-dir，否则退出 1。release 模式生成 `license-texts/`（v2.1.0 起对 pub-cache/cargo-registry 组件根递归收集嵌套合法声明文件并标记 `nested=true`）；`--strict` 纳入 A5 缺失/空包/无许可证原文门禁。
- **A5 许可证原文包**：`docs/release/license-texts/` 146 个组件目录（`dart/` 58、`rust/` 87、`ffmpeg/` 1）、266 个文件（其中 **11 个嵌套合法声明文件，涉及 10 个组件**）、4,051,177 B；清单 `manifest.json` 184,841 B / SHA-256 `67d491ab145cb9c03021aca01d2e1a2947a16c774ea3055117cb4d26ef343a82`；无缺失、无空包、无 UNRESOLVED。A5 收集范围=顶层许可证/附属文件 + 嵌套合法声明文件：pub 缓存与 cargo registry 组件根递归收集 basename 以 LICENSE/COPYING/UNLICENSE/NOTICE/AUTHORS/PATENTS/COPYRIGHT 开头或含 `licen[sc]e` 的文本文件（深度≤16、每组件≤64 候选、单文件≤8 MiB、不跟符号链接、不越出组件根），保留相对路径并标记 `nested=true`；本次 11 个全部为 UTF-8 文本（最大 `drift` NOTICES 1,498,914 B），0 跳过/0 警告。嵌套文件如 `characters/third_party/Wikipedia/License CC BY-SA 3.0.txt`、`characters/third_party/Unicode_Consortium/UNICODE_LICENSE.txt`、`crypto/third_party/wycheproof/LICENSE`、`drift/extension/devtools/build/assets/NOTICES`、`file_selector_{android,ios,linux,macos,windows}/pigeons/copyright.txt`、`sqlite3/example/custom_extension/LICENSE`、`dart-sys/dart-sdk/LICENSE`。嵌套文件不参与许可证识别，仅供披露/索引。7 个 Rust crate 发布包无顶层 LICENSE 文件，使用缓存中同许可证标准原文回退（12 个文件，标记 `origin=canonical-license-fallback`）：`dart-sys@4.1.5`、`dasp_sample@0.11.0`、`flutter_rust_bridge@2.13.0`、`flutter_rust_bridge_macros@2.13.0`、`lofty@0.26.0`、`lofty_attr@0.14.0`、`ogg_pager@0.8.0`。这些不是该 crate 自带文件，列入 A6 人工复核；`dart-sys` 同时保留 2 个回退文件与嵌套 `dart-sdk/LICENSE`（回退基于顶层文件且先于嵌套扫描执行）。`AUTHORS`/`NOTICE`/`PATENTS`/`COPYRIGHT` 与嵌套文件仅随附，不参与识别。
- **校验工具**：新增 `docs/release/tools/validate_license_texts.py`（仅标准库），校验 manifest/SBOM 一一对应（bomRef/name/version）、serialNumber 绑定、每个文件存在/非空/字节数/SHA-256、无未列文件、无空包/UNRESOLVED/绝对路径、totals 一致，以及 `nested` 标记只在嵌套路径出现、`totals.nestedFiles/nestedComponents` 一致（本次 11/10）。
- **打包**：`scripts/package-windows.ps1` 新增 `Assert-LicenseTextsBundle`；A5 缺失不再只告警而是 preflight 失败；staging 复制到 `licenses\third-party-texts\`，并校验暂存 SBOM/通知/manifest 哈希与源一致、staging 文件数 = manifest files + manifest、totals 的 nestedFiles/nestedComponents；安装说明与 `stagedRequired` 同步覆盖。PS 语法解析 0 错误、ASCII-only；staging 干跑通过（30 项脏工作区、`-AllowDirty`）。
- **文档**：更新 `docs/release/README.md`、`RELEASE_CHECKLIST.md`（A3/A4/A5/C2/D7/B4/B5/F9 勾选，A2/A6/D8/Android/正式发布等仍未关闭）、`WINDOWS_PACKAGING.md`、`legal/licenses.md`、根 `README.md` 相关段落；`apps/pc/assets/legal` 已同步。

## 2. 实际命令与结果（2026-12-28）

### 2.1 release 生成与 --strict（最终产物）

在 `P:\`（仓库根）加载 `scripts\env.ps1` 后：

```powershell
. .\scripts\env.ps1
& 'C:\Users\84574\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' `
  -X utf8 scripts/generate-release-compliance.py --scope release --strict
```

- 退出码 **0**；`STRICT GATE: PASS`；`scope: release (PC release (Windows x64))`。
- 输出摘要：
  - `Dart release graph: root=personal_music_pc@0.5.0+5; candidates=78; reachable=58; excluded=20; graphSha256=6ce4421c96f26037d24d5c1036e475265bb1f681e6a8351a052791458db62fcd`
  - `Rust release graph: root=pm_bridge@0.1.0; candidates=91; reachable=87; excluded=4; lockEntries=171; lockEntriesNotInPlatformGraph=80; graphSha256=be78eb3f0c08093c6628b4a360af7f5291bf48f8bd00829f9f27e6b523d6e2b8`
  - `entries=78; selected=58 (hosted=49, sdk=4, path=5, other=0)`；`entries=171; selected=87 (registry=85, local=2, other=0)`
  - `components total=145; third-party=138; first-party=7; ffmpeg=1; sbom components=146`
  - `UNRESOLVED (0): none`；GPL-like 0；MPL-like 8（Symphonia 系列）；GPL raw-text 阻断 0；非阻断提示 `sky_engine@0.0.0/bin/cache/pkg/sky_engine/license`；LICENSE PASS；README check PASS（非门禁）；FFmpeg `ok`（manifest sha256 `fd7ec25a…b99`）。
  - `wrote docs/release/THIRD_PARTY_NOTICES.md (149647 bytes, sha256 dcc88e44ddbfdf31e012c5817d4f06dbf86a8bb7a1794b0148a45d753c8dc2c1)`
  - `wrote docs/release/sbom.cdx.json (360599 bytes, sha256 17fa919e6a878736dfe7b9aa5c9ce32d1fa2198268b821900049dfa3ef4d508a)`
  - `license-texts: components=146; files=266; bytes=4051177; nestedFiles=11; nestedComponents=10; fallbackComponents=7; missingComponents=0`
  - `wrote docs/release/license-texts/manifest.json (184841 bytes, sha256 67d491ab145cb9c03021aca01d2e1a2947a16c774ea3055117cb4d26ef343a82)`
  - `SBOM: CycloneDX 1.5, components=146 (release=145, ffmpeg=1), serialNumber=urn:uuid:c6e80faa-a980-52fc-a8ad-4995c1f54fda`
- **确定性**：同一代码/输入再运行一次，上述三个产物哈希逐字节相同（`17fa919e…508a` / `dcc88e44…c2c1` / `67d491ab…3a82`，v2.1.0 嵌套扩充后再验证）；校验前后 SBOM 哈希不变。`sbom.cdx.json` 不写入生成时当前运行时间戳（未传 `--timestamp`），但保留 FFmpeg compliance 输入中的 `pm:ffmpeg-build-utc=2026-12-28T02:53:59Z`（FFmpeg 组件属性）与 configure 构建前缀 `/d/toolchains/ffmpeg-sidecar/build/install`；它们属于 FFmpeg 合规证据，不是生成器运行时间或本机工作路径。A5 `manifest.json`、license-texts 与依赖图/清单 sourceRef 不含本机绝对路径（先前“生成物内未出现本机绝对路径”的笼统表述已按 QA P3-2 修正）。
- git 工作区锁文件未被工具修改（`apps/pc/pubspec.lock`、`apps/pc/rust/Cargo.lock` 无 diff）；`cargo metadata` 使用 `--offline --locked`。

### 2.2 依赖图命令（生成器内部实际执行；等价手工复核）

- Dart：`flutter.bat pub deps --json`，工作目录 `apps/pc`（Flutter 3.50.4；root `kind=root` 的 `directDependencies` 10 项；不把 root 的 `devDependencies` 作为起点；沿各包 `dependencies` 求闭包）。
- Rust：`cargo metadata --format-version 1 --offline --locked --filter-platform x86_64-pc-windows-msvc --manifest-path apps/pc/rust/Cargo.toml`（generator 额外做的规范化哈希：root、可达集合、排除集合、normal 边与 target 条件，按固定 JSON 键排序后取 SHA-256）。
- 版本/来源核对：每个可达 Dart 包的版本与 `source` 必须与 `apps/pc/pubspec.lock` 一致（SDK 版本 0.0.0、path 版本均匹配）；每个可达 Cargo 包的 name/version/source（local vs crates.io）必须能在 `apps/pc/rust/Cargo.lock` 找到匹配条目；图 root 必须与给定 manifest 为同一文件（`samefile`，兼容 P:/E: subst 路径）。
- 预生成图模式：使用 `--dart-deps-json` + `--cargo-metadata-json` 实际运行通过（退出 0；58+87+1=146；图哈希与工具模式相同）。由于 SBOM/清单会记录“图由预生成参数提供/工具调用”的方法描述，字节哈希与工具模式不同；组件集合、A5 文件内容与图哈希一致。

### 2.3 full 审计口径与负向测试

- `--scope full --out-dir D:\toolchains\cache\pm-compliance-full --strict`：退出码 0；8 个 Dart 锁文件（412 条目、133 唯一）+ 2 个 Cargo 锁文件（288 条目、193 唯一）= 326 锁定组件 + FFmpeg = **327** SBOM 组件；输出 `sbom.cdx.json` 667,626 B / sha256 `5cae36c46d57b874b019c8e9010a99aea3a3625025c53aa213011e9a08e0f926`、`THIRD_PARTY_NOTICES.md` 204,087 B / sha256 `6866f304d92c594a45ead81a95493554d7534278bc78834c0b4208c797a974ff`；不生成 `license-texts`；与旧证据的 326/327 计数一致（哈希因生成器范围标识/版本更新而不同）。
- 负向：`--scope full` 不传 `--out-dir` → 退出 1 并明确拒绝写入 `docs/release`；`--flutter-exe C:\no-such-flutter.bat` → 退出 1 明确报错（不回退）；`--dart-deps-json C:\no-such-deps.json` → 退出 1。
- 审计替代根：`--cargo-manifest native/rust_core/Cargo.toml --out-dir D:\toolchains\cache\pm-compliance-rustcore --strict` 退出 0；Rust root `pm-audio@0.1.0`，候选 56 / 可达 55 / 排除 1（`autocfg@1.1.0`），锁文件 117 条 / 平台外 61；合计 58+55+1=114 组件，license-texts 114 组件/208 文件/3,744,891 B（含 10 个嵌套文件/9 个组件），回退 4 个。该结果只用于说明 `native/rust_core` 单根与真实构建根的差异，非发布口径。

### 2.4 固定 CycloneDX 1.5 schema 校验

```powershell
$env:PYTHONPATH = Join-Path $env:TEMP 'pm-jsonschema'
& 'C:\Users\84574\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' `
  -X utf8 docs/release/tools/validate_sbom_schema.py `
  --sbom docs/release/sbom.cdx.json `
  --schema-dir (Join-Path $env:TEMP 'pm-cdx15-schema')
```

- release SBOM（146 组件，sha256 `17fa919e…508a`）：三个 schema 文件 SHA-256 `067f7824…335b` / `4f6e2b05…bfc` / `8bae002c…aae`；`cyclonedx_spec_tag=1.5`、`cyclonedx_spec_commit=c320fc0f0b46873864927d9d5684eea7ba439728`、`jsonschema_version=4.26.0`、`schema_draft=http://json-schema.org/draft-07/schema#`、`spdx_schema_comment=v1.0-3.21`、`validation_errors=0`；退出码 0；SBOM 校验前后哈希不变。
- full 审计 SBOM（327 组件，`D:\toolchains\cache\pm-compliance-full\sbom.cdx.json`，sha256 `5cae36c4…f926`）：同样 `validation_errors=0`、退出码 0。
- 依赖与固定 schema 均只在 `%TEMP%`（未全局安装、未改仓库依赖）；`jsonschema` 版本 4.26.0。

### 2.5 A5 原文包校验

```powershell
& 'C:\Users\84574\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' -X utf8 `
  docs/release/tools/validate_license_texts.py `
  --sbom docs/release/sbom.cdx.json --license-texts docs/release/license-texts
```

输出：`sbom_components=146`、`manifest_components=146`、`files=266`、`bytes=4051177`、`nested_files=11`、`nested_components=10`、`fallback_components=7`、`missing_components=0`、`validation_errors=0`；退出码 0。目录顶层为 `dart/`（58 组件）、`rust/`（87）、`ffmpeg/`（1）；`license-texts/` 下含 `manifest.json` 共 267 个文件。

### 2.6 离线法律资产同步

- `python scripts/sync-legal-assets.py`：嵌套扩充后重新生成时复制 `THIRD_PARTY_NOTICES.md`，同步 `legal/licenses.md` 嵌套说明时再复制 `licenses.md`（其余 3 个法律文本 unchanged；`pubspec.yaml assets already list every legal asset`）。
- `python scripts/sync-legal-assets.py --check`：`legal assets in sync: 5 files + pubspec entries`，退出 0。
- 哈希一致：`licenses.md` docs/assets 均 `ce08e91a8452c688cfd17f7b419319f5b924b1c564f0e164939ceee8e19e355b`；`THIRD_PARTY_NOTICES.md` docs/assets 均 `dcc88e44ddbfdf31e012c5817d4f06dbf86a8bb7a1794b0148a45d753c8dc2c1`。

### 2.7 打包脚本验证

- PS 5.1 语法解析：`[System.Management.Automation.Language.Parser]::ParseFile('scripts\package-windows.ps1')` → `parse_errors=0`；非 ASCII 行 0。`validate_license_texts.py` / 生成器 `py_compile` 均 0。
- staging 干跑（使用已存在的 0.5.0+5 Release runner：`personal_music_pc.exe` File/Product 版本 0.5.0.5、字符串 0.5.0+5、SHA-256 `1ad4d51bc53b2135fce9ceb4dd7987f8f57ad76d5c0e27cb4700017347d292f9`）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File P:\scripts\package-windows.ps1 `
  -Version 0.5.0 -Build 5 -SkipBuild -SkipInstallerCompile -AllowDirty `
  -OutputDir D:\toolchains\cache\pm-pc12-staging-dryrun
```

- 结果：退出码 **0**；工作区当时 **30 项脏**（本任务 + 并行 kill-drill），使用 `-AllowDirty` 并打印不发布警告；未重新构建 Release；`-SkipInstallerCompile` 未生成安装器或 `SHA256SUMS.txt`。
- 预检：`SBOM root version matches: 0.5.0+5`；`license-texts verified: 146 components, 266 files, 4051177 bytes, nestedFiles 11, fallbackComponents 7, manifest sha256 67d491ab…3a82`；FFmpeg 9.1 sidecar 校验通过（pinned 二进制、51 条 SHA256SUMS、source/relink/config 材料）。
- 暂存：`Staging verified: 12331 files, 286.2 MB`，目录 `D:\toolchains\cache\pm-package\pm-0.5.0-b5-20261228-202052-313c1b30\staging`（干跑保留）；暂存哈希记录：
  - `sbom.cdx.json` `17fa919e…508a`、`THIRD_PARTY_NOTICES.md` `dcc88e44…c2c1`、`licenses\third-party-texts\manifest.json` `67d491ab…3a82`（与源一致，脚本逐项断言）。
  - `licenses\third-party-texts\` 267 个文件（266 个原始文件 + manifest）、4,236,018 B；其中含 11 个嵌套合法声明文件（保留相对路径，如 `dart/characters@1.4.1/third_party/Wikipedia/License CC BY-SA 3.0.txt`、`rust/dart-sys@4.1.5/dart-sdk/LICENSE`）与 `ffmpeg/ffmpeg@9.1/COPYING.LGPLv2.1` 等；脚本校验 totals 的 nestedFiles/nestedComponents 与 staging 文件数。
  - `licenses\install-notes.txt` 已更新说明原文包位于 `licenses\third-party-texts\` 并含 manifest。
- **未做**：本修改后的真实安装器编译、静默安装/升级/卸载、启动/UI 验证（上一候选安装器是旧 full 口径、无 license-texts，不能代表新产物）。

## 3. 关键设计决定

1. **Rust 发布根**：采用 `apps/pc/rust/Cargo.toml`（pm_bridge）为默认 `--cargo-manifest`；理由与实测见 §1。`native/rust_core` 单根仅能作为审计参数（114 组件），不得作为发布 SBOM。SBOM metadata 写入 `pm:release-rust-root-note`，通知 §1.1 也说明。
2. **共享依赖的 dev 标记不是排除依据**：`crypto`/`sqlite3` 既在 root dev 列表、又被运行期依赖可达；按 `directDependencies` 起点闭包保留。生成器会在通知列出“lockfile 标 dev 但按图保留”的包。
3. **锁定版本与依赖图完整性核对**：图里的每个可达包必须与对应锁文件的 name/version/source 匹配；Cargo 用 `--locked --offline` 防写锁文件；Dart 不改 lockfile。QA P2-1 起，Dart 另与 `pubspec.yaml` 运行期 `dependencies` 对齐（缺失/多余均拒绝）并校验 `pubspec.lock` direct main 可达；Cargo 另校验根包非可选、非 target 过滤 normal 依赖在 `resolve.nodes[root].deps` 与可达集合中，且 `Cargo.lock` 根依赖声明不超出 metadata 根包 dependencies；工具图与预生成图共用。完整性失败在生成前退出 1、不写输出；其他工具/图不可用错误也退出 1，不静默退回 full。
4. **A5 来源回退**：对发布包无 LICENSE 但 Cargo 已声明 MIT / MIT OR Apache-2.0 的 7 个 crate，从发布组件缓存中找“文本经识别恰好为单一目标许可证”的文件复制（按 crate 名/文件名确定性取第一个；MIT 与 Apache-2.0 分开），明确 `origin=canonical-license-fallback` + `fallbackSource`，并在组件 notes、通知 §8、SBOM `pm:license-text-fallback=true` 中披露。未用项目 MIT LICENSE 或 AUTHORS 冒充第三方许可证。
5. **A5 目录与清单**：`<ecosystem>/<name>@<version>/`；SDK 保留包内相对路径（如 `packages/flutter/LICENSE`、`bin/cache/pkg/sky_engine/license`）以保留原文件名；FFmpeg 使用 `ffmpeg/ffmpeg@9.1/` 下 5 个许可证原文件（不把 source/relink 放入 A5 目录，安装包另在 `licenses\ffmpeg\` 携带完整合规材料）。清单 `sort_keys` 输出，不含时间戳/绝对路径；与 SBOM serialNumber 绑定；嵌套文件在 `files[]` 中带 `nested=true`，`totals` 含 `nestedFiles/nestedComponents`。
6. **full 口径保护**：`--scope full` 按 `resolve()` 后的 `is_relative_to` 拒绝写入默认 `docs/release` 及其任何子目录（含 `..`/大小写变体；QA P3-1 修复），不生成/校验 license-texts；发布目录始终由 release 口径生成。
7. **打包说明**：`license-texts` 缺失或与 SBOM 不一致在 preflight 直接失败；沿用既有参数接口与 ASCII-only/PS 5.1；不修改 `personal-music.iss`（staging 目录被其递归引用，已有逻辑覆盖 `licenses\third-party-texts\`）。PC12 追加后，`Assert-LicenseTextsBundle` 还校验 `totals.nestedFiles/nestedComponents` 与 staging 文件数。
8. **嵌套合法声明收集（2026-12-28 追加）**：`populate_bundle_files` 对 Dart hosted 与 Rust registry 组件根递归扫描，候选为 basename 以 LICENSE/COPYING/UNLICENSE/NOTICE/AUTHORS/PATENTS/COPYRIGHT 开头或含 `licen[sc]e` 的文本文件；边界为组件根内（`resolve()` 后必须仍在根下）、不跟符号链接、深度≤16、每组件≤64 候选、单文件≤8 MiB；空文件、超限文件、含 NUL/控制字节的二进制、UTF-16 解码失败者跳过并记录警告（空文件先行跳过；UTF-16 BOM 可解码时接受；非 UTF-8 旧编码在控制字节比例低时按原始字节接受，因为只复制字节、不解码入库）；保留相对路径并标记 `nested=true`，不参与许可证识别。回退选择仍只在顶层组件文件上进行且先于嵌套扫描。Flutter SDK 包保留专用 LICENSE/AUTHORS 布局，不做递归（避免源码 `licenses.dart`/`licenses_test.dart` 被 basename 规则误命中）；FFmpeg 仅收 `compliance/licenses` 顶层。本次 11 个候选全部为 UTF-8 文本（最大 `drift` NOTICES 1,498,914 B），0 跳过、0 警告。

## 4. 修改文件清单

| 文件 | 变动 |
| --- | --- |
| `scripts/generate-release-compliance.py` | v2.1.0：release/full 口径、依赖图加载与校验、SBOM/通知 scope 字段、A5 原文包生成/清单/校验门禁、**顶层+嵌套合法声明文件递归收集（边界/大小/文本检测）**、CLI、原子写入；预生成图参数 |
| `scripts/package-windows.ps1` | 新增 A5 强制校验、staging 复制与哈希/文件数核对、stagedRequired/安装说明更新 |
| `docs/release/sbom.cdx.json` | 重新生成（release 口径，146 组件） |
| `docs/release/THIRD_PARTY_NOTICES.md` | 重新生成（release 口径） |
| `docs/release/license-texts/**`（新增） | A5 原文包 146 组件/266 文件（11 个嵌套合法声明文件、10 个组件）+ `manifest.json` |
| `docs/release/tools/validate_license_texts.py`（新增） | A5 独立校验工具 |
| `docs/release/README.md` | 按 release 口径重写（命令、范围、A5、schema、打包、限制） |
| `docs/release/RELEASE_CHECKLIST.md` | A3/A4/A5/C2/D7/B4/B5/F9 勾选；A2/A6/D8/Android/正式发布等仍未勾选；E 节实际命令/证据更新 |
| `docs/release/WINDOWS_PACKAGING.md` | A5 强制校验、staging、§9/§11 更新 |
| `docs/release/legal/licenses.md` | §2 覆盖范围、发布口径、A5 原文包与生成方式事实同步 |
| `README.md` | 仅相关段落：S5 合规计数/PC12 说明、候选安装器早于 PC12 的提示、证据入口 |
| `apps/pc/assets/legal/licenses.md`、`apps/pc/assets/legal/THIRD_PARTY_NOTICES.md` | 由 `sync-legal-assets.py` 复制 |
| `docs/evidence/2026-12-28-pc12-compliance.md`（新增） | 本证据 |

**未修改**：`docs/evidence/2026-12-28-*` 旧证据、`docs/开发记录/**`、`PC优先开发计划.md`、PC 业务代码、`apps/pc/pubspec.yaml`（版本仍 0.5.0+5）、`apps/pc/pubspec.lock`、`apps/pc/rust/Cargo.lock`、`native/rust_core/Cargo.lock`、`services/pc_core`、`packages/pm_client`、`apps/pc/integration_test`（另一 agent 的修改保持原样）。未提交 git。

**临时文件清理**：删除 `docs/release/.tmp-cargo-meta.{err,json}`、`docs/release/.tmp-dart-deps.{err,json}`（本任务探针临时文件）、`docs/release/tools/__pycache__`、`scripts/__pycache__`。测试输出位于 `D:\toolchains\cache\pm-compliance-*` / staging 工作目录，未入库。

**建议 commit message（lead 审查后按切片提交）**：
- `feat(release): split PC release dependency scope and generate A5 license texts`（生成器 + SBOM/通知/license-texts + validate_license_texts.py）
- `feat(packaging): require and verify license-texts when staging Windows installer`（package-windows.ps1）
- `docs(release): record PC12 compliance scope, A5 bundle and checklist evidence`（README/清单/法律文本/证据/根 README；含同步的 apps/pc/assets/legal）

## 5. 未覆盖 / 风险 / 待 QA

- **仍是候选、不可放行**：S5 发布门禁未通过；A2/A6/D8 人工/法务复核未完成；A6 的 7 个标准原文回退、多许可证 Dart 组件、AUTHORS/NOTICE 归属、FFmpeg IJG/configure 复核仍未人工确认；**嵌套合法声明文件已随附，但其中 CC BY-SA 3.0（`characters`）、Unicode 许可、wycheproof、NOTICES 等第三方条款及适用义务仍须 A6/法务人工判断**，A5 完整不等于法律审查通过。
- **Android 缺口**：C1（Gradle/Maven）与 B6（Media3 FFmpeg 扩展）未覆盖；本轮不构建 Android；旧 full 审计也不含 Android。
- **正式发布流程**：未提交、未打 tag、未改版本（仍 0.5.0+5）、未重新构建 Release；新版真实安装器未编译/安装/升级/卸载；R2 候选安装器（旧 full 327 组件、无 A5）不可当发布物；最终双端 `SHA256SUMS.txt`、下载页/版本说明（C3/C-05）、clean Win11/标准用户/快捷方式/签名/SmartScreen、真实更新网络、默认数据目录启动等仍未验证。
- **打包干跑边界**：staging 干跑在脏工作区（30 项，含另一 agent 修改）用 `-SkipBuild -SkipInstallerCompile -AllowDirty`，只证明脚本 preflight/暂存/校验路径；不代表新 A5 材料已被真实安装器包含（安装器编译会把整个 staging 递归打包，但需 lead 重新构建验证）。
- **可复现性边界**：SBOM/清单确定性依赖本机 Flutter/Cargo 图解析结果与缓存；工具/缓存变化后须重跑并留新证据；预生成图模式要求提供者保证 `--filter-platform x86_64-pc-windows-msvc` 与同 manifest/锁文件，该约束写在 README/通知中。`--scope full` 哈希与旧版不同（生成器 v2.1.0/范围标识变化），但计数与组件集合一致。
- **无法离线复算的缺口**：A5 未为 7 个无 LICENSE 的 crate 取得上游原始文件（需网络/上游），当前为标准原文回退；是否接受由所有者/法务决定。
- **A5/A6 嵌套声明处理（2026-12-28 追加；已收集，A6 仍开放）**：先前只读探针发现嵌套 legal-like 文件后，lead 决定扩展 A5；现已对 release 组件的 pub-cache/cargo-registry 根递归收集到 **11 个嵌套文件（10 个组件）**：`characters/third_party/Unicode_Consortium/UNICODE_LICENSE.txt`、`characters/third_party/Wikipedia/License CC BY-SA 3.0.txt`、`crypto/third_party/wycheproof/LICENSE`、`drift/extension/devtools/build/assets/NOTICES`、`file_selector_{android,ios,linux,macos,windows}/pigeons/copyright.txt`、`sqlite3/example/custom_extension/LICENSE`、`dart-sys/dart-sdk/LICENSE`；均已复制进 `license-texts`、清单 `nested=true`，staging 同步包含（267 文件）。这些属上游子组件/示例/测试资产，可能采用顶层许可证未覆盖的条款（CC BY-SA 3.0、Unicode、wycheproof 等）；A5 只保证原文随附与可检索，**不表示许可证识别/义务判断已完成**，仍须 A6/法务人工复核；嵌套文件未用于 SBOM licenses 字段或风险扫描（保持 SBOM 口径不变），是否影响发布范围/声明措辞由所有者/lead 决定。
- **并行工作区**：本任务未提交，仓库中还有另一 agent 对 `packages/pm_client`、`services/pc_core`、`apps/pc/integration_test` 的未提交修改；lead 提交时请按文件切片，避免把两任务混为一个提交。

## 6. 结论

- 2026-12-28 在 PC release 口径下完成 C2 发布依赖拆分（Dart 58 + Rust 87 + FFmpeg 1 = 146 SBOM 组件；排除 Dart 20、Rust 图内 4、Cargo.lock 平台外 80）、A5 许可证原文包（146 组件/266 文件/4,051,177 B，其中 11 个嵌套合法声明文件/10 个组件；manifest 184,841 B sha256 `67d491ab…3a82`）与打包强制校验；生成器升为 v2.1.0；生成器 `--strict`、A5 校验、固定 CycloneDX 1.5 schema（release 146 组件与 full 327 组件）、legal 资源同步与 staging 干跑均通过。
- 仍**不可声明** S5 发布门禁通过、法务/人工复核完成、Android 合规完成、正式发布/带 tag/真实新安装器/双端 SHA256SUMS 完成。旧 326/327 计数与候选安装器结果仅作为旧 full 口径/历史候选保留。

## 7. QA P2-1 / P3-1 / P3-2 修复复验（2026-12-28 追加）

- **修改文件**：本任务仅修改 `scripts/generate-release-compliance.py`（仅生成前校验与 CLI help；不改输出内容/不改 `GENERATOR_VERSION=2.1.0`）、`docs/release/README.md`、`docs/evidence/2026-12-28-pc12-compliance.md`。未改 SBOM/通知/license-texts/打包脚本/QA 报告/`.gitattributes`/`.gitignore`/构建产物；工作区另有其他任务/agent 的未提交改动，不属本任务；未提交。
- **P2-1 Dart 完整性校验**：`load_dart_release_graph` 现在要求 `apps/pc/pubspec.yaml` 存在、name/version 非空且与图 root 及顶层 root 一致；解析 `dependencies` 键集合，与 root `directDependencies` 双向核对（缺任一运行期直接依赖或出现未声明条目即失败）；遍历后要求运行期 `dependencies` 与 `pubspec.lock` 中 `dependency: direct main` 的包都在可达集合。`--dart-deps-json` 与工具图共用该路径。
- **P2-1 Rust 完整性校验**：`load_cargo_release_graph` 从 `resolve.root` 的根 package `dependencies` 提取 `kind=null` 且非 optional、非 target 过滤的 normal 依赖，要求出现在 `resolve.nodes[root].deps` 与 root 可达集合；解析 `Cargo.lock` 根包（无 source 的本地 name/version 条目）的 dependencies，要求锁内根依赖都在 metadata 根包 dependencies 中声明。`--cargo-metadata-json` 与工具图共用。
- **失败语义**：上述完整性失败抛出 `ComplianceError`，在写任何输出前退出 1，不回退 full、不创建输出目录。
- **P2-1 正/负向实测**（真实图与篡改图均位于 `D:\toolchains\cache\pm-qa-p2p3-test\`，验证后清理）：
  - 正向：真实 dart/cargo 预生成图 + `--scope release --strict` exit 0（146 组件/266 文件）；真实工具模式 `--scope release --strict` 两次均 exit 0，哈希与 §2.1 完全一致。
  - Dart 负向：仅从 root.directDependencies 删除 `pm_update`，预生成图与 fake-flutter 工具图测试均 exit 1、out-dir 未创建；报错 `Dart 发布依赖图完整性校验失败：apps/pc/pubspec.yaml 的运行期 dependencies 未出现在 root.directDependencies：pm_update…`。
  - Rust 负向：从 `resolve.nodes[root].deps` 删除 `anyhow`（预生成图与 fake-cargo 工具图）、仅从 `packages[root].dependencies` 删除 `anyhow`、两处同时删除，均 exit 1 且 out-dir 未创建；分别报 `…非可选普通 normal 依赖未出现在 resolve.nodes[root].deps：anyhow…`、`Cargo.lock 中根包依赖未出现在 metadata packages[root].dependencies：anyhow…`。
  - 回归：`--scope full --strict` 仍 exit 0、327 组件，SBOM `5cae36c4…f926` / 通知 `6866f304…74ff` 不变；`--cargo-manifest native/rust_core/Cargo.toml` 审计仍 exit 0、114 组件/208 文件/3,744,891 B、manifest `e5dbca3e…7995` 不变（其根含 target 过滤 normal 依赖，验证不误报）。
- **P3-1 full 输出保护**：`out_dir` 与默认发布目录均 `resolve()` 后用 `is_relative_to` 判定；拒绝 `docs/release` 及其任何子目录（含 `..`、大小写变体）。假项目实测 exact/sub/`sub\..\sub2`/`Docs\Release\Sub` 均 exit 1、报 `不得写入 docs/release 或其任何子目录`，未创建 `docs/release`。真实 full 审计输出到 `D:\toolchains\cache\pm-compliance-full` 仍 exit 0。
- **P3-2 绝对路径/时间戳口径**：`docs/release/README.md` §3 与证据改为：A5 `manifest.json`、license-texts 文件与依赖图/清单 `sourceRef` 不含本机绝对路径；SBOM/通知保留的 FFmpeg compliance 证据包含 configure 前缀 `/d/toolchains/ffmpeg-sidecar/build/install` 与 `pm:ffmpeg-build-utc=2026-12-28T02:53:59Z`（以及通知中的对应展示），它们是上游 FFmpeg 元数据，不是生成器运行时间/生成器本机工作路径，未删改。生成器 manifest note 与 `docs/release/tools/validate_license_texts.py` 的说明仅针对 manifest，经核对仍准确（validator 未改）；`GENERATOR_VERSION` 未变，SBOM/通知正文未改。
- **输出不变**：release 两次运行后 `sbom.cdx.json`（360,599 B / `17fa919e…508a`）、`THIRD_PARTY_NOTICES.md`（149,647 B / `dcc88e44…c2c1`）、`manifest.json`（184,841 B / `67d491ab…3a82`）均未变；`git diff` 不含上述产物。
- **未做/边界**：可选 P3-6 加固未实施（避免引入当前产物失败风险）；QA 报告 P2-2/F9 等勾选口径不在本轮范围。临时测试目录 `D:\toolchains\cache\pm-qa-p2p3-test` 及日志已清理。
