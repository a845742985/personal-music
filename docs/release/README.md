# 发布合规材料说明（docs/release）

> **状态（2026-12-28）：S5-02 未完成，S5 发布门禁未通过，不得据本目录声明 S5-02 已完成。**
> 本目录由 `scripts/generate-release-compliance.py` 生成 `THIRD_PARTY_NOTICES.md` 与 `sbom.cdx.json`，并附四份产品法律文本、发布清单与校验工具。
> 生成器的 `--strict` PASS 只代表其覆盖的 Dart/Rust 锁定依赖与 PC FFmpeg sidecar 检查通过，**不等于** S5-02 完成：Android Gradle/Maven 依赖、Android Media3 FFmpeg 扩展、正式下载页/Android 资产/法务审核等仍未完成或未覆盖（见 §7）。PC 端关于页已嵌入四份法律文本与完整第三方声明的离线副本（PC2），内容仍需法务复核。
> Windows 打包工具已准备（2026-12-28，task-21）：Inno Setup 7.1.1 安装在 `D:\toolchains\inno-setup`；`scripts/package-windows.ps1`、`scripts/installer/personal-music.iss` 与版本资源补丁已提供并完成语法解析、合成 Runner 干跑/试编译；**真实 Release 构建与真实安装器产出/静默安装卸载已验证（2026-12-28，干净 worktree `@a9f8e61`，安装器 SHA-256 `d9df0e14…27be` 未签名，见 [Windows 安装验证](../evidence/2026-12-28-windows-install-validation.md)）；正式 tag 发布、升级覆盖数据保留、最终双端 `SHA256SUMS.txt` 与版本资源补丁应用未执行**（见 §9、[WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md) 与 [Windows 打包证据](../evidence/2026-12-28-windows-packaging.md)）。
> 2026-12-28（S3-02）：`packages/pm_client` 已作为 `apps/pc` 的 dev 依赖进入 lockfile，`pm_contract` 升至 `0.1.0-s3.02`，PC 端内嵌远程访问宿主（默认关闭；默认回环、显式允许 LAN；PIN 与会话令牌仅内存）已实现；远程访问不新增第三方组件，无遥测、无项目云端/中转，更新检查仍是唯一主动外联。已按默认参数重跑生成器 `--strict` PASS（326 锁定组件 + FFmpeg = 327 个 SBOM 组件）；R1b 已将 `jsonschema 4.26.0` 临时安装到 `%TEMP%` 并按固定 GitHub raw commit 下载 schema 到临时目录，对 327 组件版 SBOM 复跑固定 1.5 schema 校验，**`validation_errors=0`**（固定 commit `c320fc0f…`，SBOM 未改动）。真机/LAN 物理网络与 Android/App 侧仍未验收，非正式发布（证据 [s3-02-release-compliance](../evidence/2026-12-28-s3-02-release-compliance.md)）。
> 2026-12-28（R2 候选 0.5.0+5）：在干净树 `@68ff4a0` 完成真实 Release 构建（exe 0.5.0+5 / 文件版本 0.5.0.5，SHA-256 `1ad4d51b…92f9`）与未签名候选安装器打包（66,072,244 B，SHA-256 `b8f22804…5fc17`，输出 `D:\toolchains\cache\pm-s3-02-candidate-dist`）；在独立测试目录完成 0.4.0+4→0.5.0+5 静默覆盖升级、旧/新已安装 exe 启动（主窗口出现并存活≥5 s）、默认数据目录哨兵+有效空库 DB 保留与静默卸载。**仍为候选，非带 tag、非正式发布**；未做 clean Win11/标准用户、快捷方式、签名/SmartScreen、UI 播放/关于页/更新检查、默认数据目录启动（演练用 `PM_PC_DATA_DIR` 隔离目录）与 Android/双端 SHA256SUMS（证据 [候选安装演练](../evidence/2026-12-28-pc-install-drill.md)）。

## 1. 目录与角色

| 文件 | 角色 | 当前状态 |
| --- | --- | --- |
| [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) | 第三方组件与许可证声明、FFmpeg 合规章节、附录 | 已按 S3-02 lockfile 重新生成（2026-12-28）；`--strict` PASS；含 8 个 Dart + 2 个 Cargo lockfile 的 326 个锁定组件；不含 Android Gradle/Maven 与 Android Media3 FFmpeg 扩展 |
| [sbom.cdx.json](sbom.cdx.json) | CycloneDX 1.5 SBOM（JSON） | 已重新生成；327 个 `components`（326 个锁定组件 + 1 个 FFmpeg）；固定 1.5 schema 已复跑：`validation_errors=0`（R1b，jsonschema 4.26.0，固定 commit；旧 325 组件版 0 错误） |
| [legal/learning.md](legal/learning.md) | 学习声明 | 已提供；需所有者/法务复核 |
| [legal/disclaimer.md](legal/disclaimer.md) | 免责声明 | 已提供；需所有者/法务复核 |
| [legal/privacy.md](legal/privacy.md) | 隐私说明 | 已提供；2026-12-28 补充远程访问（默认关闭、回环/显式 LAN、PIN 与会话令牌仅内存、解除会话、`remote_access.json`、无遥测/中转）并修正写回/离线副本措辞；仍待发布前复核 |
| [legal/licenses.md](legal/licenses.md) | 开源许可与第三方声明 | 已提供；2026-12-28 补充 `pm_client` 为 `apps/pc` dev 依赖、新增包覆盖与离线副本现状；第三方声明由生成器生成未手改；仍待所有者/法务复核 |
| [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) | S5-03 发布打包与人工放行清单（含 F 节 Windows 安装器项） | 多数项目尚未完成；已记录 D1（关于页离线法律文档已接入）、D4 Inno 许可、F 节工具准备/干跑及 F5/F6 部分（0.4.0+4 安装/卸载；R2 候选 0.5.0+5 构建/打包/覆盖升级/启动/数据保留，均未正式发布） |
| [tools/validate_sbom_schema.py](tools/validate_sbom_schema.py) | 固定 1.5 schema 的可复现校验工具（需可选 `jsonschema`） | 已提供；2026-12-28 复跑 327 组件版（jsonschema 4.26.0，`validation_errors=0`）及此前 325 组件版均 0 错误；R1b 将依赖与 schema 置于临时目录，不改仓库依赖 |
| `scripts/generate-release-compliance.py` | 生成器（仓库 `scripts/`） | 仅标准库、无网络访问、原子写入 |
| [docs/evidence/2026-12-28-pc-compliance.md](../evidence/2026-12-28-pc-compliance.md) | 上次合规修改（325 组件版）的证据与验证记录 | 已存在；见该文件 |
| [docs/evidence/2026-12-28-s3-02-release-compliance.md](../evidence/2026-12-28-s3-02-release-compliance.md) | S3-02 合规材料再生成、固定 1.5 schema 校验复跑结果、法务文本与清单更新证据 | 已提供（2026-12-28） |
| [docs/evidence/2026-12-28-pc-install-drill.md](../evidence/2026-12-28-pc-install-drill.md) | 候选 0.5.0+5 Release 构建、安装器打包、覆盖升级、已安装 exe 启动与数据保留演练证据 | 已提供（2026-12-28） |
| [WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md) | Windows 发布打包/安装器运行说明（前置、版本规则、命令、产物、SHA256SUMS、未签名、LGPL 材料、数据保留、最终演练） | 已提供；真实 Release 构建/安装器产出/静默安装卸载已验证（@a9f8e61，未正式发布） |
| [scripts/package-windows.ps1](../../scripts/package-windows.ps1) + [scripts/installer/personal-music.iss](../../scripts/installer/personal-music.iss) | Windows 打包主脚本与 Inno Setup 7 安装器脚本（ASCII-only / PS 5.1） | 已提供；语法解析、负向测试、合成 Runner 干跑与 ISCC 试编译通过；真实 Release 构建/安装器产出与静默安装卸载已跑（@a9f8e61） |
| [windows-version-resource.patch](windows-version-resource.patch) | 可选 Runner.rc/runner CMakeLists 版本资源注入补丁（PM_* 环境变量） | 未应用；零补丁版本注入已由真实 Release（0.4.0+4、候选 0.5.0+5）验证；补丁本身 `git apply --check` 与临时 RC 编译通过 |
| [docs/evidence/2026-12-28-windows-packaging.md](../evidence/2026-12-28-windows-packaging.md) | Windows 打包准备（Inno 安装、脚本、干跑、补丁、合规对照）的证据 | 已提供 |

## 2. 当前自动核对结果（2026-12-28）

- 锁定文件：8 个 Dart `pubspec.lock`（412 条目、133 唯一组件：hosted 118、sdk 8、path 7）+ 2 个 Cargo `Cargo.lock`（288 条目、193 唯一组件）；合计 326 个唯一锁定组件（第三方 317、项目自有 9），`UNRESOLVED` 0。相对上次生成：新增 `packages/pm_client/pubspec.lock`（50 条目；其中 49 个 hosted 组件均已在唯一集合中，1 个 path 组件为 `pm_contract`）；`apps/pc/pubspec.lock` 76→78 条目，新增 `pm_client@0.1.0`（`direct dev`，仅测试使用）与 `pm_update@0.1.0`（`direct main`，随 PC2 依赖进入 lockfile），`pm_contract` 由 `0.0.1-s0.6` 升至 `0.1.0-s3.02`。第三方唯一组件数未变（317），项目自有 7→9（新增 `pm_client`、`pm_update`）。
- SBOM：`components` 327 个 = 326 个锁定组件 + 1 个 `FFmpeg` 组件（`bom-ref=ffmpeg-sidecar@9.1`、`purl=pkg:generic/ffmpeg@9.1`、`licenses=[{expression: LGPL-2.1-or-later}]`、两个二进制的 SHA-256、来源 externalReferences、configure/重链接材料/源码归档等属性；本次该组件内容未变）。`serialNumber=urn:uuid:9bb74d89-3729-52e1-b541-11d8a98587ae`（候选 0.5.0+5 再生成；R1b 时的 327 组件版为 `012e1a7a-…`）。
- 候选 0.5.0+5 再生成后：SBOM 大小 667,275 字节，sha256 `aa5341b1a74823c15d04e087d00c4210c860d15fda576ac1c73f6a88829f038c`；通知 203,867 字节，sha256 `698e17b6ec2432b184a7194f023c1f8c08552dc45eb292df65c760759c5b9e82`。R1b（0.4.0+4，327 组件）：SBOM `a9fc8392…3e9a38`、serial `012e1a7a-…`。上次生成（325 组件）：SBOM 660,125 字节 / `6b7a4d63…8ef9`，通知 203,669 字节 / `715e4e55…b80c`（旧值仅作对照）。
- FFmpeg PC sidecar：状态 `ok`（已执行实际 `ffmpeg.exe`/`ffprobe.exe -version`）。版本一致性：manifest、`config/ffmpeg-version.txt`、`source/ffmpeg-9.1`、源码归档名与实际二进制输出均为 9.1；二进制与清单/SHA256SUMS 相符。
  - `ffmpeg.exe`：2,935,296 B，sha256 `88fae6abc7d4fe1d71b7c263ccc2bfadcdc2c9ba2b0ec2cb0a6f3c26d52d52ee`
  - `ffprobe.exe`：2,712,064 B，sha256 `263767a37bed72b1706fd6f74eeae5c0919374d116342c96335ec81e8f826a1d`
  - `manifest.json` sha256：`fd7ec25ac90a9433ba288b72339c9460f751efffcb4bf425ca26ff50b4b46b99`
  - 源码归档 `ffmpeg-9.1.tar.xz` sha256：`1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433`
- 许可证扫描：Dart/Rust 表达式中未检出 GPL 类；原始许可证文本扫描无阻断命中；`sky_engine` 合并许可证中 LLVM Exception 的 `GPLv2` 提及作为非阻断提示记录（`pm:gpl-text-scan-mentions`），需人工复核。MPL-2.0 的 Symphonia 系列列入弱 copyleft 清单。
- 根 README 检查：**PASS（非门禁）** — 根 README 已包含 docs/release 合规材料链接、GitHub Releases API 更新检查披露、下载包 SHA-256 核对说明与 Windows 安装包未签名披露；本次再生成时生成器检查为 PASS。正式下载页、Android 发布资产/版本说明、最终发布 SHA-256 清单与法务确认仍未完成，C-05 仍未关闭（见 §7 第 2 项）。
- 生成器 `--strict`：**PASS**（退出码 0，Python 3.12.14，2026-12-28 S3-02 再生成；`STRICT GATE: PASS`）。新增 `pm_client` 未造成 strict 失败；`UNRESOLVED` 0、GPL 类表达式 0、原始文本无阻断命中、FFmpeg `ok`、LICENSE PASS。此结果只覆盖生成器可检查的门禁；S5-02 仍未完成。
- SBOM 固定 1.5 schema：**已通过**（2026-12-28；`jsonschema 4.26.0`，`validation_errors=0`；固定 commit `c320fc0f0b46873864927d9d5684eea7ba439728`；依赖安装于临时目录、schema 下载于临时目录）。R1b 对 327 组件版（0.4.0+4，SBOM sha256 `a9fc8392…3e9a38`）复跑通过；R2 对候选 0.5.0+5 再生成的 327 组件版（SBOM sha256 `aa5341b1…038c`）再次复核通过。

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
- 本次新增的 `pm_client@0.1.0` 是 `apps/pc` 的 `direct dev` 测试依赖（`pm:direct-dev-only=true`），应用运行时代码未引用它，不随应用运行时编译打包；这不表示它出现在 lockfile/SBOM 中即随安装包运行时分发，发布级拆分（C2）仍待完成。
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

- 历史结果（2026-12-28，325 组件版）：`validation_errors=0`。工具会逐文件校验固定 SHA-256，并打印 `cyclonedx_spec_commit`、`spdx_schema_comment`、`jsonschema_version` 与错误列表；离线环境可预先按固定 commit 下载并保留 schema 文件，不加 `--fetch`。
- **R1b 复跑结果（2026-12-28，327 组件版，通过）**：R1 再生成后本机无 `jsonschema`/schema 缓存，首次未复跑；R1b（task-11）用 DSH Python 3.12.14 将 `jsonschema 4.26.0` 仅安装到 `%TEMP%\pm-jsonschema`（`--no-index` 无本地缓存后按任务授权联网安装到临时目录，未改仓库依赖/代码/版本），并按固定 commit 通过 `--fetch` 下载 schema 到 `%TEMP%\pm-cdx15-schema`。校验输出：三个固定 schema 文件 SHA-256 与上表一致；`cyclonedx_spec_tag=1.5`、`cyclonedx_spec_commit=c320fc0f0b46873864927d9d5684eea7ba439728`、`jsonschema_version=4.26.0`、`spdx_schema_comment=v1.0-3.21`、`validation_errors=0`；校验器退出码 0。校验对象 `docs/release/sbom.cdx.json` 校验前后 SHA-256 均为 `a9fc8392f9aa26dfeecbf7eb7cf6eb975c6f908bcd5e07b6ac04adf5623e9a38`。完整命令与输出见 [S3-02 合规证据](../evidence/2026-12-28-s3-02-release-compliance.md) §3。
- **候选 0.5.0+5 复核结果（2026-12-28，R2，327 组件版）**：对再生成的 `docs/release/sbom.cdx.json`（sha256 `aa5341b1a74823c15d04e087d00c4210c860d15fda576ac1c73f6a88829f038c`）复用临时目录中的 `jsonschema 4.26.0` 与固定 schema 复跑，三个 schema 文件 SHA-256 与上表一致，`cyclonedx_spec_tag=1.5`、`cyclonedx_spec_commit=c320fc0f0b46873864927d9d5684eea7ba439728`、`jsonschema_version=4.26.0`、`spdx_schema_comment=v1.0-3.21`、`validation_errors=0`，校验器退出码 0；SBOM 未改动（见 [候选安装演练](../evidence/2026-12-28-pc-install-drill.md) §1）。
- 结构抽查（2026-12-28，327 组件版）：JSON 可解析、`bomFormat=CycloneDX`、`specVersion=1.5`、`bom-ref` 327 个且唯一、全部组件有 licenses、`UNRESOLVED` 0；结构抽查仅作辅助，schema 结论以上项为准。
- 说明：此前仅用 CycloneDX `master` schema 校验并报告“0 错误”的方法不可复现，且不等于 1.5 校验通过；本次已改为固定 tag 1.5/commit 并修正 `Unicode-3.0` 的 `license.name` 编码。

## 6. FFmpeg 合规材料（发布必须随附）

- 控制策略：只接受 LGPL 兼容构建（当前 LGPL-2.1-or-later）；`--disable-gpl --disable-nonfree --disable-version3`。上游附带的 `COPYING.GPLv2`/`COPYING.GPLv3` 是源码树文件，不代表启用了对应组件。
- 本机材料目录：`D:/toolchains/ffmpeg-sidecar`（仓库外，发布时必须打包随附，不能只给链接或书面承诺）。至少包括：`manifest.json`、`bin/ffmpeg.exe`、`bin/ffprobe.exe`、`compliance/source/ffmpeg-9.1`（完整构建树）、`compliance/source/ffmpeg-9.1.tar.xz`、`compliance/relink`（静态库、头文件、链接命令与重链接脚本）、`compliance/config`（configure 参数、`config.h`、日志、版本/许可证输出等）、`compliance/licenses`、`SHA256SUMS.txt`、`compliance/README.md`。
- 生成器核验了：manifest 版本与 `config/ffmpeg-version.txt`、源码树/归档名及实际 `-version` 一致；二进制大小/SHA-256 与 manifest 和 `SHA256SUMS.txt` 匹配；`.o` 377 个、头文件 143 个、静态库 6 个存在；config/构建/重链接/安装日志与 README 非空。
- 人工/法务复核仍需：IJG/libjpeg 致谢与修改说明（发布物保留 `compliance/licenses/LICENSE.md`；当前构建脚本未给 FFmpeg 源码打补丁，若未来修改须列明）；configure 日志、二进制实际功能与启用组件的最终确认。
- Android Media3 FFmpeg 扩展若启用，属于另一套静态链接材料，当前**未收集、未核验、未写入本目录**。

## 7. 未完成项、阻塞与已知限制

1. **P1 阻塞（Android）**：Android Gradle/Maven 依赖（Media3 1.11.2、AndroidX、Kotlin stdlib 等）与 Android Media3 FFmpeg 扩展的可重链接/源码材料未纳入通知与 SBOM；本轮不构建 Android，未修复。Android 发布前必须用 Gradle 依赖报告补齐并单独处理 FFmpeg 扩展。
2. **C-05（根 README/下载说明）**：根 README 已于 2026-12-28 增补合规材料入口、更新检查联网披露、下载/校验步骤、SHA-256 核对与 Windows 安装包未签名披露（“下载、校验与更新检查”节）；S3-02 再生成时生成器 README 检查为 **PASS（非门禁）**。但正式下载页、Android 发布资产/版本说明、正式发布哈希清单尚不存在，法务必查未完成，C-05/C3/D6 仍不关闭。
3. **关于页离线文档**：PC 端关于页已接入四份法律文本与完整 `THIRD_PARTY_NOTICES.md` 的离线副本（PC2；`apps/pc/assets/legal` 随安装包）；2026-12-28 本次已将更新后的 `privacy.md`、`licenses.md`、`THIRD_PARTY_NOTICES.md` 同步到 assets（`scripts/sync-legal-assets.py --check` 通过）。Android 端应用内入口未接入；发布前仍需由所有者/法务按最终版本复核文本内容。
4. **写回 S4 的合规状态需复核**：WB-A/B/C/D 服务、真实写回、FRB 适配器与 HTTP 后端已于 2026-12-28 实现并测试（见 [WB-C](../evidence/2026-12-28-wb-c-crosslayer.md) 等）；PC 端已接入上传界面与内嵌远程访问宿主（默认关闭，由设置页显式启用），但尚未接入标签编辑 UI（属 1.x），手机端远程流程未验收。`privacy.md`/`licenses.md` 已于 2026-12-28 修正“写回尚未落地/备份不存在”的措辞，改为说明后端已实现、临时副本/写回前备份机制及 PC 标签编辑 UI 未接入；发布前仍需 S5-01/S5-03 与法务按最终实现复核。
5. **U-02 更新检查限流行为**：当前核心在限流暂停期间可能同时拒绝手动检查，与隐私说明/PRD 的“仅暂停自动检查”表述存在待决差异；由所有者/相关任务统一后再复核 privacy，本任务未擅自改该行为或文案结论。
6. **发布级拆分**：lockfile 组件含 dev/test/build 依赖，S5-03 需按 release 依赖图拆分随包组件与许可证原文包；本生成器只披露不拆分。本次新增的 `pm_client@0.1.0` 是 `apps/pc` 的 `direct dev` 测试依赖（`pm:direct-dev-only=true`），不应因出现在 lockfile/SBOM 中而当作随包运行组件；`pm_update` 为 `direct main`。
7. **其他**：多许可证对象非法律结论；版权行提取已限制为真实版权行，但未做 AUTHORS/NOTICE 全量核验；原始文本扫描有 MPL 白名单/非阻断提及，需人工复核；FFmpeg 材料与 schema 文件不在仓库内；Inno Setup 7.1.1 的许可、来源、哈希与安装已记录（§9、[WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md) §2）；Windows 单平台打包脚本可生成本地安装器级 `SHA256SUMS.txt` 并在干跑验证，但**最终双端发布资产 `SHA256SUMS.txt` 尚未生成**（需真实 Release 构建与 Android APK 合并）；未新增独立夹具测试（已做伪 manifest、缺哈希、空材料目录、非默认 out-dir、`--no-ffmpeg-exec` 等手工验证）。
8. **Windows 打包（S5-03）尚未闭环**：lead 已在干净 worktree `@a9f8e61` 完成 0.4.0+4 真实 Release 构建、安装器产出（65,859,103 B，SHA-256 `d9df0e14…27be`，未签名）与静默安装/卸载验证（12,066 文件/303,125,111 B；卸载删除安装目录、未创建/删除用户数据；证据 [Windows 安装验证](../evidence/2026-12-28-windows-install-validation.md)）。**R2 候选 0.5.0+5（2026-12-28）**：在干净树 `@68ff4a0` 完成真实 Release 构建（exit 0，91.8 s；exe `0.5.0+5`/`0.5.0.5`，SHA-256 `1ad4d51b…92f9`）与未签名安装器打包（`personal-music-0.5.0-windows-x64-setup.exe`，66,072,244 B，SHA-256 `b8f22804…5fc17`，`-SkipBuild`，未用 `-AllowDirty`/`-RequireTag`，输出 `D:\toolchains\cache\pm-s3-02-candidate-dist`）；在独立测试目录完成 0.4.0+4→0.5.0+5 同目录静默覆盖升级（exit 0；旧/新 exe 版本 0.4.0.4→0.5.0.5）、旧/新已安装 exe 启动（主窗口出现并存活≥5 s；PID 28132/24388）、默认 `%LOCALAPPDATA%\personal-music` 哨兵+有效空库 DB+covers 哨兵在升级、启动、卸载后哈希不变、静默卸载 exit 0 且测试安装目录删除、演练创建的数据目录已清理（证据 [候选安装演练](../evidence/2026-12-28-pc-install-drill.md)）。**仍**未完成：带 tag 的正式发布与 `-RequireTag`、干净 Win11/标准用户/快捷方式、签名/SmartScreen、界面内播放/关于/更新检查/远程访问 UI、无 env 下 APE/Opus 随包 ffmpeg、默认数据目录启动（启动使用 `PM_PC_DATA_DIR` 隔离目录）、最终 Windows+Android `SHA256SUMS.txt`、A5 每组件许可证原文包（`docs/release/license-texts/`；本次打包已警告缺失）；`apps/pc/pubspec.yaml` 与 SBOM 现为候选 0.5.0+5（327 组件，SBOM sha256 `aa5341b1…038c`；固定 1.5 schema 复核 `validation_errors=0`），正式发布前必须打 tag、重新生成/校验合规材料并完成正式发布演练；版本资源补丁未应用（零补丁注入已由 0.4.0+4 与候选 0.5.0+5 验证）。详见 [WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md) §9–§11。
9. **S3-02 范围与未验收项**：PC 端库/专辑/封面/生产流/歌单 HTTP、`pm_client`、内嵌远程访问宿主与控制 API/设置页已实现并有真实回环端到端证据（设计 [s3-02-pc-remote-host](../design/2026-12-28-s3-02-pc-remote-host.md)、证据 [s3-02-release-compliance](../evidence/2026-12-28-s3-02-release-compliance.md)）；默认关闭，持久化 `remote_access.json` 仅 `enabled`/`port`/`allowLan`，PIN 与会话 token 仅内存，无遥测/云端/中转。Android/App 侧远程访问、真实手机/LAN 物理网络、SimpleCache/后台、S3 全片通过均未验收；不得据此声明正式发布或 S3-02 全片完成。

## 8. 结论

- 可声明：生成器在其覆盖范围内通过 `--strict`（2026-12-28 S3-02 再生成，退出码 0；326 锁定组件 + FFmpeg = 327 个 SBOM 组件，新增 `pm_client` 未造成 strict 失败）；PC FFmpeg 9.1 材料完成版本/哈希/二进制/配置/SHA256SUMS 交叉验证（本次再生成仍为 `ok`）；原 QA 5 个 P2 中 C-02/C-03/C-04/C-06 及 C-14 的证据不实部分已修复或在范围内披露。
- 可声明（schema 校验）：325 组件版与 327 组件版 SBOM 均已通过固定 CycloneDX 1.5 schema 校验（jsonschema 4.26.0，`validation_errors=0`）；327 组件版结果见 §5 与 [S3-02 合规证据](../evidence/2026-12-28-s3-02-release-compliance.md) §3（固定 commit `c320fc0f…`，R1b，依赖/schema 仅在临时目录）。
- 可声明（S3-02 PC 侧）：PC 端已实现库/专辑/封面/生产流/歌单 HTTP、`pm_client`、内嵌远程访问宿主（默认关闭；默认回环/显式 LAN；PIN 与会话令牌仅内存；设置页可解除会话）与配对管理，并有真实回环端到端证据；本次再生成未新增第三方组件或许可证变化，无遥测/无云端/无中转；`privacy.md`/`licenses.md` 已按实现更新并同步到 `apps/pc/assets/legal`。不可据此声明 Android/App 侧完成、真实手机/LAN 物理网络验收、S3-02 全片通过或正式发布。
- 可声明（工具准备与安装验证，2026-12-28）：Inno Setup 7.1.1 官方安装包已验证并安装到 D 盘；`package-windows.ps1`/`personal-music.iss` 语法解析、负向测试、合成 Runner 干跑与 ISCC 试编译通过；真实 Release 构建（0.4.0+4）与真实安装器产出成功，并在独立测试目录完成静默安装/卸载验证（未签名，非正式发布）；详见 [Windows 打包证据](../evidence/2026-12-28-windows-packaging.md)、[Windows 安装验证](../evidence/2026-12-28-windows-install-validation.md)。
- 可声明（R2 候选 0.5.0+5，2026-12-28）：干净树 `@68ff4a0` 的 Release 构建、未签名安装器打包、0.4.0+4→0.5.0+5 覆盖升级、旧/新已安装 exe 启动（存活≥5 s）、默认数据目录哨兵/DB 保留与静默卸载均在独立测试目录通过；证据 [候选安装演练](../evidence/2026-12-28-pc-install-drill.md)。这不代表 clean Win11/标准用户/签名/SmartScreen/正式发布或 Android 合规已通过。
- **不可声明**：S5-02 已完成、S5 发布门禁通过、Android 合规已完成、正式发布下载页/正式版本说明已提供、应用内法律文本已完成法务确认、S3-02 App 侧/真实手机/LAN 物理网络已验收、带 tag 的正式发布/真实更新网络/干净 Win11/标准用户/签名/SmartScreen 已验证、最终双端 SHA256SUMS 已生成。R2 候选 0.5.0+5 的升级/启动/数据保留仅为独立测试目录演练，不代表正式发布验收。详见 [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md)。

## 9. Windows 打包与安装器（工具准备，2026-12-28）

- 运行说明：[WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md)（前置条件、版本规则、命令/参数、产物命名、SHA256SUMS、未签名披露、LGPL 材料、升级/卸载数据保留、版本资源注入、最终演练步骤）。
- 工具：Inno Setup 7.1.1 x64（官方 GitHub Release `is-7_1_1`，SHA-256 `8a5a6711...`，Authenticode Valid / Pyrsys B.V.）；安装于 `D:\toolchains\inno-setup\ISCC.exe`；许可记录见 WINDOWS_PACKAGING §2 与清单 D4。
- 产物契约：`personal-music-<X.Y.Z>-windows-x64-setup.exe`（与 `packages/pm_update` 的 `releaseAssetNameFor(windowsX64, SemVer)` 一致）；脚本写 `<OutputDir>\SHA256SUMS.txt`（仅 Windows 行，最终 Release 需合并 Android APK 等资产）。
- 版本注入：现状 Runner.rc 通过 `FLUTTER_VERSION_*`/`FLUTTER_VERSION` 生成版本资源（当前生成值 `0.4.0+4`，现 Debug exe 为 `0.4.0.4`）。推荐**零补丁**：`pc-build.ps1 -Release` 传 `--build-name X.Y.Z --build-number N`（Flutter 生成 `FLUTTER_VERSION=X.Y.Z+N`）与 `PM_*` dart-define；可选补丁 [windows-version-resource.patch](windows-version-resource.patch)（改 `apps/pc/windows/runner/CMakeLists.txt`+`Runner.rc`，优先 `PM_FILE_VERSION_NUMBER`/`PM_VERSION_STRING`、未设置时回退 `FLUTTER_VERSION`）**未应用**；风险：改 apps/pc/windows 干扰并行 UI、需干净重建、长期导出 PM_* 环境变量会影响后续构建、上游模板升级可能冲突；不推荐打包脚本临时替换 Runner.rc。打包脚本强制校验 pubspec、SBOM、exe 与安装器版本一致。详见 [WINDOWS_PACKAGING.md](WINDOWS_PACKAGING.md) §7。
- 安全/合规：默认不签名并在安装器说明页与文档披露；随包 `LICENSE`/`README.md`/`THIRD_PARTY_NOTICES.md`/`sbom.cdx.json`/四份法律文本/`licenses\ffmpeg\**`（完整源码、构建树、归档、relink/配置/许可材料）；安装器不删除 `%LOCALAPPDATA%\personal-music`、用户媒体库、下载/上传文件或写回备份/临时文件；升级复用同一 AppId/目录。
- **当前限制**：lead 已执行 0.4.0+4 真实 Release 构建/安装器打包/静默安装与卸载（@a9f8e61，独立测试目录，未签名，非正式发布）；R2 已在干净树 `@68ff4a0` 完成候选 0.5.0+5 构建/打包/覆盖升级/已安装 exe 启动（存活≥5 s）/数据哨兵保留/静默卸载演练（独立测试目录，未签名，非正式发布；证据 [候选安装演练](../evidence/2026-12-28-pc-install-drill.md)）。仍未做带 tag 的正式发布、真实更新网络/UI 功能巡检、干净 Win11/标准用户/快捷方式、签名/SmartScreen、双端 SHA256SUMS、默认数据目录启动（演练用 `PM_PC_DATA_DIR` 隔离数据启动）、A5 许可证原文包、Android Gradle/Maven 与 Media3 FFmpeg 扩展、法务审核、C-05 正式发布页/Android 资产等；最终放行须按 WINDOWS_PACKAGING §11 与 [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) 执行并留证。**结论仍为不可放行。**
