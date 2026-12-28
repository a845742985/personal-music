# 发布合规材料说明（docs/release）

> **状态（2026-12-28）：S5-02 未完成，S5 发布门禁未通过，不得据本目录声明 S5-02 已完成。**
> 本目录由 `scripts/generate-release-compliance.py` 生成 `THIRD_PARTY_NOTICES.md` 与 `sbom.cdx.json`，并附四份产品法律文本、发布清单与校验工具。
> 生成器的 `--strict` PASS 只代表其覆盖的 Dart/Rust 锁定依赖与 PC FFmpeg sidecar 检查通过，**不等于** S5-02 完成：Android Gradle/Maven 依赖、Android Media3 FFmpeg 扩展、正式下载页/Android 资产/法务审核、关于页离线文档嵌入（当前 PC2 已嵌入 4 条声明离线副本，需法务复核）等仍未完成或未覆盖（见 §7）。
> Windows 打包工具已准备（2026-12-28，task-21）：Inno Setup 7.1.1 安装在 `D:\toolchains\inno-setup`；`scripts/package-windows.ps1`、`scripts/installer/personal-music.iss` 与版本资源补丁已提供并完成语法解析、合成 Runner 干跑/试编译；**真实 Release 构建与真实安装器产出/静默安装卸载已验证（2026-12-28，干净 worktree `@a9f8e61`，安装器 SHA-256 `d9df0e14…27be` 未签名，见 [Windows 安装验证](../evidence/2026-12-28-windows-install-validation.md)）；正式 tag 发布、升级覆盖数据保留、最终双端 `SHA256SUMS.txt` 与版本资源补丁应用未执行**（见 §9、[WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md) 与 [Windows 打包证据](../evidence/2026-12-28-windows-packaging.md)）。

## 1. 目录与角色

| 文件 | 角色 | 当前状态 |
| --- | --- | --- |
| [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) | 第三方组件与许可证声明、FFmpeg 合规章节、附录 | 已生成（2026-12-28）；`--strict` PASS；不含 Android Gradle/Maven 与 Android Media3 FFmpeg 扩展 |
| [sbom.cdx.json](sbom.cdx.json) | CycloneDX 1.5 SBOM（JSON） | 已生成；325 个 `components`（324 个锁定组件 + 1 个 FFmpeg）；固定 1.5 schema 校验 0 错误 |
| [legal/learning.md](legal/learning.md) | 学习声明 | 已提供；需所有者/法务复核 |
| [legal/disclaimer.md](legal/disclaimer.md) | 免责声明 | 已提供；需所有者/法务复核 |
| [legal/privacy.md](legal/privacy.md) | 隐私说明 | 已提供；已按当前实现收紧日志/清理/写回/离线副本措辞；仍待 S5-01 按发布版本复核 |
| [legal/licenses.md](legal/licenses.md) | 开源许可与第三方声明 | 已提供；已加入 IJG 致谢与离线副本状态；仍待所有者/法务复核 |
| [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) | S5-03 发布打包与人工放行清单（含 F 节 Windows 安装器项） | 多数项目尚未完成；D4 Inno 许可、F 节工具准备/干跑及 F5/F6 部分（真实构建/安装器/静默安装卸载）已记录 |
| [tools/validate_sbom_schema.py](tools/validate_sbom_schema.py) | 固定 1.5 schema 的可复现校验工具（需可选 `jsonschema`） | 已提供并验证（jsonschema 4.26.0，0 错误） |
| `scripts/generate-release-compliance.py` | 生成器（仓库 `scripts/`） | 仅标准库、无网络访问、原子写入 |
| `docs/evidence/2026-12-28-pc-compliance.md` | 本次修改的证据与验证记录 | 已更新；见该文件 |
| [WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md) | Windows 发布打包/安装器运行说明（前置、版本规则、命令、产物、SHA256SUMS、未签名、LGPL 材料、数据保留、最终演练） | 已提供；真实 Release 构建/安装器产出/静默安装卸载已验证（@a9f8e61，未正式发布） |
| [scripts/package-windows.ps1](../../scripts/package-windows.ps1) + [scripts/installer/personal-music.iss](../../scripts/installer/personal-music.iss) | Windows 打包主脚本与 Inno Setup 7 安装器脚本（ASCII-only / PS 5.1） | 已提供；语法解析、负向测试、合成 Runner 干跑与 ISCC 试编译通过；真实 Release 构建/安装器产出与静默安装卸载已跑（@a9f8e61） |
| [windows-version-resource.patch](windows-version-resource.patch) | 可选 Runner.rc/runner CMakeLists 版本资源注入补丁（PM_* 环境变量） | 未应用；零补丁版本注入已由真实 Release（0.4.0+4）验证；补丁本身 `git apply --check` 与临时 RC 编译通过 |
| [docs/evidence/2026-12-28-windows-packaging.md](../evidence/2026-12-28-windows-packaging.md) | Windows 打包准备（Inno 安装、脚本、干跑、补丁、合规对照）的证据 | 已提供 |

## 2. 当前自动核对结果（2026-12-28）

- 锁定文件：7 个 Dart `pubspec.lock`（360 条目、131 唯一组件）+ 2 个 Cargo `Cargo.lock`（288 条目、193 唯一组件）；合计 324 个唯一锁定组件（第三方 317、项目自有 7），`UNRESOLVED` 0。
- SBOM：`components` 325 个 = 324 个锁定组件 + 1 个 `FFmpeg` 组件（`bom-ref=ffmpeg-sidecar@9.1`、`purl=pkg:generic/ffmpeg@9.1`、`licenses=[{expression: LGPL-2.1-or-later}]`、两个二进制的 SHA-256、来源 externalReferences、configure/重链接材料/源码归档等属性）。`serialNumber=urn:uuid:20a5e9cc-09a3-5dad-b0db-332ffbc29927`。
- SBOM 大小 660,125 字节，sha256 `6b7a4d639fbf79418537439d0e5bdae7cd8d3c107f9c5948c4291b954cff8ef9`；通知 203,669 字节，sha256 `715e4e559cb24709abcb8cabd279a28948155fa64a79b4e264ac77d5e599b80c`。
- FFmpeg PC sidecar：状态 `ok`（已执行实际 `ffmpeg.exe`/`ffprobe.exe -version`）。版本一致性：manifest、`config/ffmpeg-version.txt`、`source/ffmpeg-9.1`、源码归档名与实际二进制输出均为 9.1；二进制与清单/SHA256SUMS 相符。
  - `ffmpeg.exe`：2,935,296 B，sha256 `88fae6abc7d4fe1d71b7c263ccc2bfadcdc2c9ba2b0ec2cb0a6f3c26d52d52ee`
  - `ffprobe.exe`：2,712,064 B，sha256 `263767a37bed72b1706fd6f74eeae5c0919374d116342c96335ec81e8f826a1d`
  - `manifest.json` sha256：`fd7ec25ac90a9433ba288b72339c9460f751efffcb4bf425ca26ff50b4b46b99`
  - 源码归档 `ffmpeg-9.1.tar.xz` sha256：`1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433`
- 许可证扫描：Dart/Rust 表达式中未检出 GPL 类；原始许可证文本扫描无阻断命中；`sky_engine` 合并许可证中 LLVM Exception 的 `GPLv2` 提及作为非阻断提示记录（`pm:gpl-text-scan-mentions`），需人工复核。MPL-2.0 的 Symphonia 系列列入弱 copyleft 清单。
- 根 README 检查：**WARN（非门禁）** — 当前根 README 缺少 docs/release 合规材料链接、GitHub Releases API 更新检查披露、下载包 SHA-256 核对说明、Windows 安装包未签名披露。根 README/下载说明由 S5-01/S5-03 更新，本任务不改根 README（C-05 仍未关闭）。
- 生成器 `--strict`：**PASS**（退出码 0）。这只覆盖生成器可检查的门禁；S5-02 仍未完成。

## 3. 重新生成与门禁

在仓库根目录（Python 3.10+，本机用 3.12.14；仅标准库、无网络访问）：

```powershell
& python scripts/generate-release-compliance.py `
  --pub-cache <pub 缓存 hosted/pub.dev> `
  --cargo-registry <cargo registry src> `
  --ffmpeg-compliance-dir <ffmpeg-sidecar/compliance> `
  --out-dir docs/release `
  --strict
```

- 省略参数时使用默认值（本机：`D:/toolchains/cache/pub/hosted/pub.dev`、`D:/toolchains/rust/cargo/registry/src`、`D:/toolchains/flutter/flutter`、`D:/toolchains/ffmpeg-sidecar/compliance`；输出默认 `docs/release`）。
- 其他参数：`--project-root`、`--flutter-root`、`--ffmpeg-metadata`、`--no-ffmpeg-exec`、`--include-build-tools`、`--extra-dart-lockfile`、`--extra-cargo-lockfile`、`--timestamp`、`--strict`。
- `--strict` 失败条件：仓库 LICENSE 校验失败、`UNRESOLVED` 数量大于 0、检出 GPL 类表达式、原始许可证文本出现阻断命中、FFmpeg 状态不是 `ok`（版本/哈希/manifest/源码/二进制/SHA256SUMS 任一不一致或缺失）。根 README 检查只告警、不阻断。
- 输出采用同目录临时文件 + `os.replace` 原子替换。固定排序且不写入运行时间（只有显式 `--timestamp` 才写入带时区的合法 ISO-8601 值）。默认 `out-dir` 之外生成时，通知中的相对链接会改写为代码片段的仓库相对路径，避免链接失效。
- 已验证拦截：临时 manifest 仅将 `ffmpeg_version` 改为 `6.0` 时，`--strict` 退出码 2、FFmpeg `invalid`、版本一致性/实际二进制/源码检查 FAIL、SBOM 不含 FFmpeg 组件；manifest 缺 `sha256` 时同样 FAIL；FFmpeg 材料目录为空/缺失时状态 `pending`、退出码 2；`--no-ffmpeg-exec` 时实际二进制检查为 `SKIP` 并明确记录（默认 Windows 会执行）。

## 4. SBOM 约定

- 固定为 CycloneDX 1.5。`metadata.component` 是根应用 `personal-music`；`components` 是按确定性规则排序的锁定组件，状态 `ok` 时追加 FFmpeg 组件。
- 许可证编码：Rust 优先 `expression`；Dart 单/多许可证用 `license.id`，但固定 1.5 schema 的 SPDX 枚举之外的标识（当前为 `Unicode-3.0`）改用 `license.name`，以免 schema 校验失败。多许可证组件额外写 `pm:license-multi-note`：多个对象不表示 SPDX `OR`/`AND` 结论，需人工判定。
- 依赖范围：`components` 是 lockfile 全集，包含 Dart/Rust 的 dev/test/build 依赖，不等于最终随包组件集；`pm:dependency-kinds`、`pm:direct-dev-only`、metadata 的 `pm:direct-dev-only-dart` 与通知 §1.3 已披露，S5-03 需按 release 依赖图拆分。
- lockfile 组件的 `hashes` 来自 lockfile 的 sha256/checksum；FFmpeg 组件的 `hashes` 来自实际读取两个二进制的 SHA-256。
- FFmpeg 组件的合规细节在通知 §7 与 `pm:ffmpeg-*` 属性中；Android Media3 FFmpeg 扩展不在其中。

## 5. 固定版本 schema 校验（可复现）

- 规范 tag：`1.5`；commit：`c320fc0f0b46873864927d9d5684eea7ba439728`；来源目录：`https://raw.githubusercontent.com/CycloneDX/specification/c320fc0f0b46873864927d9d5684eea7ba439728/schema/`。
- 固定文件及 SHA-256：

| 文件 | SHA-256 |
| --- | --- |
| `bom-1.5.schema.json` | `067f7824b08653839ea050ae9e09ca48375eadc2652b0e2a299476e7db90335b` |
| `spdx.schema.json`（`$comment=v1.0-3.21`） | `4f6e2b05c05d26a4f2dc5879fbc2fca94b0a28db46289d0c51345621b71cfbfc` |
| `jsf-0.82.schema.json` | `8bae002c25e723db7ee1f26afde680ae1a2b1a8f6b4b4b0fd65dc3becb090aae` |

- 校验需要可选的 `jsonschema`（本次实测 4.26.0）；生成器运行本身不需要它。示例（PowerShell）：

```powershell
$tmp = Join-Path $env:TEMP 'pm-cdx15-schema'
python -m pip install --quiet --target (Join-Path $env:TEMP 'pm-jsonschema') jsonschema
$env:PYTHONPATH = Join-Path $env:TEMP 'pm-jsonschema'
python docs/release/tools/validate_sbom_schema.py --sbom docs/release/sbom.cdx.json --schema-dir $tmp --fetch
```

- 结果（2026-12-28）：`validation_errors=0`。工具会逐文件校验固定 SHA-256，并打印 `cyclonedx_spec_commit`、`spdx_schema_comment`、`jsonschema_version` 与错误列表；离线环境可预先按固定 commit 下载并保留 schema 文件，不加 `--fetch`。
- 说明：此前仅用 CycloneDX `master` schema 校验并报告“0 错误”的方法不可复现，且不等于 1.5 校验通过；本次已改为固定 tag 1.5/commit 并修正 `Unicode-3.0` 的 `license.name` 编码。

## 6. FFmpeg 合规材料（发布必须随附）

- 控制策略：只接受 LGPL 兼容构建（当前 LGPL-2.1-or-later）；`--disable-gpl --disable-nonfree --disable-version3`。上游附带的 `COPYING.GPLv2`/`COPYING.GPLv3` 是源码树文件，不代表启用了对应组件。
- 本机材料目录：`D:/toolchains/ffmpeg-sidecar`（仓库外，发布时必须打包随附，不能只给链接或书面承诺）。至少包括：`manifest.json`、`bin/ffmpeg.exe`、`bin/ffprobe.exe`、`compliance/source/ffmpeg-9.1`（完整构建树）、`compliance/source/ffmpeg-9.1.tar.xz`、`compliance/relink`（静态库、头文件、链接命令与重链接脚本）、`compliance/config`（configure 参数、`config.h`、日志、版本/许可证输出等）、`compliance/licenses`、`SHA256SUMS.txt`、`compliance/README.md`。
- 生成器核验了：manifest 版本与 `config/ffmpeg-version.txt`、源码树/归档名及实际 `-version` 一致；二进制大小/SHA-256 与 manifest 和 `SHA256SUMS.txt` 匹配；`.o` 377 个、头文件 143 个、静态库 6 个存在；config/构建/重链接/安装日志与 README 非空。
- 人工/法务复核仍需：IJG/libjpeg 致谢与修改说明（发布物保留 `compliance/licenses/LICENSE.md`；当前构建脚本未给 FFmpeg 源码打补丁，若未来修改须列明）；configure 日志、二进制实际功能与启用组件的最终确认。
- Android Media3 FFmpeg 扩展若启用，属于另一套静态链接材料，当前**未收集、未核验、未写入本目录**。

## 7. 未完成项、阻塞与已知限制

1. **P1 阻塞（Android）**：Android Gradle/Maven 依赖（Media3 1.11.2、AndroidX、Kotlin stdlib 等）与 Android Media3 FFmpeg 扩展的可重链接/源码材料未纳入通知与 SBOM；本轮不构建 Android，未修复。Android 发布前必须用 Gradle 依赖报告补齐并单独处理 FFmpeg 扩展。
2. **C-05（根 README/下载说明）**：根 README 已于 2026-12-28 增补合规材料入口、更新检查联网披露、下载/校验步骤、SHA-256 核对与 Windows 安装包未签名披露（“下载、校验与更新检查”节）；但正式下载页、Android 发布资产/版本说明、正式发布哈希清单尚不存在，法务必查未完成，C-05/C3/D6 仍不关闭；生成器 README 检查仍为 WARN。
3. **S5-01 关于页/离线文档嵌入未接入**：`privacy.md` 与 `licenses.md` 已写明离线副本待 S5-01 接入；隐私说明已按当前实现收紧日志落盘/清理入口、S4 写回备份与上传/写回功能的现在时措辞。发布版前需按最终实现复核。
4. **写回 S4 的合规状态需复核**：WB-A/B/C/D 服务、真实写回与 HTTP 后端已于 2026-12-28 实现并测试（见 [WB-C](../evidence/2026-12-28-wb-c-crosslayer.md) 等），PC 应用尚未接入标签编辑 UI、未启动 HTTP 宿主；`privacy.md`/`licenses.md` 中“写回尚未落地/备份不存在”的措辞由合规模块较早生成，尚未按新实现重写，发布前必须由 S5-01/S5-03 与法务必查复核更新（本次不改 legal 文本与 PC2 内嵌副本）。
5. **U-02 更新检查限流行为**：当前核心在限流暂停期间可能同时拒绝手动检查，与隐私说明/PRD 的“仅暂停自动检查”表述存在待决差异；由所有者/相关任务统一后再复核 privacy，本任务未擅自改该行为或文案结论。
6. **发布级拆分**：lockfile 组件含 dev/test/build 依赖，S5-03 需按 release 依赖图拆分随包组件与许可证原文包；本生成器只披露不拆分。
7. **其他**：多许可证对象非法律结论；版权行提取已限制为真实版权行，但未做 AUTHORS/NOTICE 全量核验；原始文本扫描有 MPL 白名单/非阻断提及，需人工复核；FFmpeg 材料与 schema 文件不在仓库内；Inno Setup 7.1.1 的许可、来源、哈希与安装已记录（§9、[WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md) §2）；Windows 单平台打包脚本可生成本地安装器级 `SHA256SUMS.txt` 并在干跑验证，但**最终双端发布资产 `SHA256SUMS.txt` 尚未生成**（需真实 Release 构建与 Android APK 合并）；未新增独立夹具测试（已做伪 manifest、缺哈希、空材料目录、非默认 out-dir、`--no-ffmpeg-exec` 等手工验证）。
8. **Windows 打包（S5-03）尚未闭环**：lead 已在干净 worktree `@a9f8e61` 完成真实 Release 构建（0.4.0+4）与真实安装器产出（`personal-music-0.4.0-windows-x64-setup.exe`，65,859,103 B，SHA-256 `d9df0e14…27be`，未签名），并完成静默安装/卸载到独立测试目录验证（12,066 文件/303,125,111 B；卸载删除安装目录、未创建/删除用户数据；证据 [Windows 安装验证](../evidence/2026-12-28-windows-install-validation.md)）。仍**未**完成：带 tag 的正式发布与 `-RequireTag`、升级覆盖安装数据保留、启动已安装 exe/真实更新网络、干净 Win11/标准用户/快捷方式、签名/SmartScreen、最终 Windows+Android `SHA256SUMS.txt`、A5 每组件许可证原文包（`docs/release/license-texts/`）；`apps/pc/pubspec.yaml` 与 SBOM 仍为 0.4.0+4，正式发布前必须更新版本并重新生成合规材料（脚本强制校验）；版本资源补丁未应用（零补丁注入已由真实构建验证）。详见 [WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md) §9–§11。

## 8. 结论

- 可声明：生成器在其覆盖范围内通过 `--strict`；SBOM 通过固定 CycloneDX 1.5 schema 校验；PC FFmpeg 9.1 材料完成版本/哈希/二进制/配置/SHA256SUMS 交叉验证；原 QA 5 个 P2 中 C-02/C-03/C-04/C-06 及 C-14 的证据不实部分已修复或在范围内披露。
- 可声明（工具准备与安装验证，2026-12-28）：Inno Setup 7.1.1 官方安装包已验证并安装到 D 盘；`package-windows.ps1`/`personal-music.iss` 语法解析、负向测试、合成 Runner 干跑与 ISCC 试编译通过；真实 Release 构建（0.4.0+4）与真实安装器产出成功，并在独立测试目录完成静默安装/卸载验证（未签名，非正式发布）；详见 [Windows 打包证据](../evidence/2026-12-28-windows-packaging.md)、[Windows 安装验证](../evidence/2026-12-28-windows-install-validation.md)。
- **不可声明**：S5-02 已完成、S5 发布门禁通过、Android 合规已完成、正式发布下载页/正式版本说明已提供、应用内法律文本已完成法务确认、带 tag 的正式发布与升级覆盖数据保留/启动已安装 exe/真实更新网络已验证、最终双端 SHA256SUMS 已生成。详见 [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md)。

## 9. Windows 打包与安装器（工具准备，2026-12-28）

- 运行说明：[WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md)（前置条件、版本规则、命令/参数、产物命名、SHA256SUMS、未签名披露、LGPL 材料、升级/卸载数据保留、版本资源注入、最终演练步骤）。
- 工具：Inno Setup 7.1.1 x64（官方 GitHub Release `is-7_1_1`，SHA-256 `8a5a6711...`，Authenticode Valid / Pyrsys B.V.）；安装于 `D:\toolchains\inno-setup\ISCC.exe`；许可记录见 WINDOWS_PACKAGING §2 与清单 D4。
- 产物契约：`personal-music-<X.Y.Z>-windows-x64-setup.exe`（与 `packages/pm_update` 的 `releaseAssetNameFor(windowsX64, SemVer)` 一致）；脚本写 `<OutputDir>\SHA256SUMS.txt`（仅 Windows 行，最终 Release 需合并 Android APK 等资产）。
- 版本注入：现状 Runner.rc 通过 `FLUTTER_VERSION_*`/`FLUTTER_VERSION` 生成版本资源（当前生成值 `0.4.0+4`，现 Debug exe 为 `0.4.0.4`）。推荐**零补丁**：`pc-build.ps1 -Release` 传 `--build-name X.Y.Z --build-number N`（Flutter 生成 `FLUTTER_VERSION=X.Y.Z+N`）与 `PM_*` dart-define；可选补丁 [windows-version-resource.patch](windows-version-resource.patch)（改 `apps/pc/windows/runner/CMakeLists.txt`+`Runner.rc`，优先 `PM_FILE_VERSION_NUMBER`/`PM_VERSION_STRING`、未设置时回退 `FLUTTER_VERSION`）**未应用**；风险：改 apps/pc/windows 干扰并行 UI、需干净重建、长期导出 PM_* 环境变量会影响后续构建、上游模板升级可能冲突；不推荐打包脚本临时替换 Runner.rc。打包脚本强制校验 pubspec、SBOM、exe 与安装器版本一致。详见 [WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md) §7。
- 安全/合规：默认不签名并在安装器说明页与文档披露；随包 `LICENSE`/`README.md`/`THIRD_PARTY_NOTICES.md`/`sbom.cdx.json`/四份法律文本/`licenses\ffmpeg\**`（完整源码、构建树、归档、relink/配置/许可材料）；安装器不删除 `%LOCALAPPDATA%\personal-music`、用户媒体库、下载/上传文件或写回备份/临时文件；升级复用同一 AppId/目录。
- **当前限制**：lead 已执行真实 Release 构建/安装器打包/静默安装与卸载（@a9f8e61，独立测试目录，未签名，非正式发布）；仍未做带 tag 的正式发布、升级覆盖数据保留、启动已安装 exe/更新联网、干净 Win11/标准用户、签名/SmartScreen、双端 SHA256SUMS，且 S5-02 P1（Android Gradle/Maven 与 Media3 FFmpeg 扩展）、A5 许可证原文包、法务审核、privacy/licenses 按写回新实现的复核与 C-05 正式发布页等仍未关闭；最终放行须按 WINDOWS_PACKAGING §11 与 [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) 执行并留证。**结论仍为不可放行。**
