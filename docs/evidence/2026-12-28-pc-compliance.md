# PC 发布合规材料（S5-02）验证证据（task-15 修订）

日期：2026-12-28（Asia/Shanghai）
任务：共享任务 task-15（修订 S5-02 合规材料，处理 QA P2/P3 问题）

> **结论：S5-02 未完成，S5 发布门禁未通过，本证据不构成发布放行，也不得被引用为“S5-02 已完成”。**
> 生成器 `--strict` 通过、固定 CycloneDX 1.5 schema 校验 0 错误、PC FFmpeg sidecar 版本/哈希交叉核验通过，均只覆盖本任务范围内的自动检查。仍存在 P1 阻塞：Android Gradle/Maven 依赖（Media3 1.11.2、AndroidX、Kotlin 等）与 Android Media3 FFmpeg 扩展材料未纳入通知/SBOM；另有根 README/下载说明未更新（C-05）、关于页离线法律文档未接入（S5-01）、写回未落地（S4）与更新检查限流文案待对齐（U-02）等。

本文件替代此前 task-5 的同文件内容。上一版“validation_errors=0”的方法不可复现（使用了 CycloneDX `master` schema 而非固定 1.5），且对 S5-02 状态的表述过于乐观、未充分披露 Android 等缺口；本次已改正，详见 §4、§8。

## 1. 交付物与快照哈希

仅修改/新增：`scripts/generate-release-compliance.py`、`docs/release/**`、本证据。未修改代码、apps、根 README、开发记录；未提交 git；未构建 Android；未触碰真实曲库。

| 文件 | 字节 | SHA-256 |
| --- | ---: | --- |
| [scripts/generate-release-compliance.py](../../scripts/generate-release-compliance.py) | 155,849 | `77c83a285002684d581f31f41e2944dd4a275c5b9859b1afefe428abb9f76994` |
| [docs/release/THIRD_PARTY_NOTICES.md](../release/THIRD_PARTY_NOTICES.md) | 203,669 | `715e4e559cb24709abcb8cabd279a28948155fa64a79b4e264ac77d5e599b80c` |
| [docs/release/sbom.cdx.json](../release/sbom.cdx.json) | 660,125 | `6b7a4d639fbf79418537439d0e5bdae7cd8d3c107f9c5948c4291b954cff8ef9` |
| [docs/release/README.md](../release/README.md) | 13,000 | `7549f9eb0de7b0830b91515d0669ba866d1204f239b6a6e8d4a77251dbc92196` |
| [docs/release/RELEASE_CHECKLIST.md](../release/RELEASE_CHECKLIST.md) | 8,567 | `cf70c499454f42a9b512edaafc3c5ed0e14d46aaa177c83a6da76153f3cebfb9` |
| [docs/release/tools/validate_sbom_schema.py](../release/tools/validate_sbom_schema.py) | 4,948 | `225d8776beda9dff1d55cc303840ff4da175f185adf96b3b3680569cb665e5cf` |
| [docs/release/legal/learning.md](../release/legal/learning.md) | 1,228 | `17a1df75a8fb21c41bba1e9f37892aced1c3949534540c8af2beb29b42f17149` |
| [docs/release/legal/disclaimer.md](../release/legal/disclaimer.md) | 3,989 | `3e0a3a6c076131902967c7c52979420715c663bcb1ab1504b748ffdab0c8a7d4` |
| [docs/release/legal/privacy.md](../release/legal/privacy.md) | 10,105 | `4c6e9592429e49d8176097e117660c79bc7a197c66887357096bcc094cd6f46c` |
| [docs/release/legal/licenses.md](../release/legal/licenses.md) | 8,856 | `63c94353aca7adafcaff5757d9fcbd5207d460648d2a7bd7a333d0bc75e8ec1a` |

QA 报告（只读参考）：[docs/evidence/2026-12-28-p3-prep-qa.md](2026-12-28-p3-prep-qa.md)。

## 2. 运行命令、结果与确定性

环境：内置 Python `C:\Users\84574\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe`（3.12.14，Windows）。生成器仅用标准库、不访问网络。

显式参数运行（退出码 0，`--strict` PASS）：

```powershell
& 'C:\Users\84574\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' `
  'scripts\generate-release-compliance.py' `
  --project-root 'E:\AI内容\GitHub项目\personal-music' `
  --pub-cache 'D:\toolchains\cache\pub\hosted\pub.dev' `
  --cargo-registry 'D:\toolchains\rust\cargo\registry\src' `
  --out-dir 'docs\release' `
  --ffmpeg-compliance-dir 'D:\toolchains\ffmpeg-sidecar\compliance' `
  --strict
```

无参数默认运行同样退出码 0，生成的 `THIRD_PARTY_NOTICES.md` 与 `sbom.cdx.json` 哈希、serialNumber 与显式参数运行完全一致（`715e4e55…` / `6b7a4d63…` / `urn:uuid:20a5e9cc-09a3-5dad-b0db-332ffbc29927`）。

最终 stdout 关键行：

```text
Dart lockfiles (7): ... entries=360; unique=131 (hosted=118, sdk=8, path=5, other=0)
Cargo lockfiles (2): ... entries=288; unique=193 (registry=191, local=2, other=0)
components total=324; third-party=317; first-party=7
UNRESOLVED (0): none
GPL-like license scan: none
MPL-like license scan: symphonia@0.6.1, symphonia-bundle-flac@0.6.1, symphonia-bundle-mp3@0.6.1, symphonia-codec-pcm@0.6.1, symphonia-common@0.6.1, symphonia-core@0.6.1, symphonia-format-riff@0.6.1, symphonia-metadata@0.6.1
GPL raw-text scan: none (MPL secondary-license mentions whitelisted)
GPL raw-text non-blocking mentions: sky_engine@0.0.0/bin/cache/pkg/sky_engine/license
LICENSE check: PASS
README check: WARN (non-gating): README.md 未链接 docs/release 合规材料（通知/SBOM/四份法律文本）；README.md 未说明更新检查会访问 GitHub Releases API；README.md 缺少下载包 SHA-256 核对说明；README.md 缺少 Windows 安装包未签名披露
FFmpeg: ok — 材料齐全并通过实际二进制/哈希交叉校验（仍需发布前人工复核） (metadata: manifest.json; manifest sha256=fd7ec25ac90a9433ba288b72339c9460f751efffcb4bf425ca26ff50b4b46b99)
SBOM: CycloneDX 1.5, components=325 (lockfile=324, ffmpeg=1), serialNumber=urn:uuid:20a5e9cc-09a3-5dad-b0db-332ffbc29927
STRICT GATE: PASS
```

`--strict` 现在的失败条件：LICENSE 校验失败、UNRESOLVED>0、GPL 类表达式、原始许可证文本阻断命中、FFmpeg 状态非 `ok`（版本/哈希/manifest/源码/二进制/SHA256SUMS 任一不一致或缺失）。README 检查为 WARN、非门禁。

### 2.1 负向与边界测试（均在最终脚本上重跑，使用 `%TEMP%` 输出）

| 场景 | 结果 |
| --- | --- |
| 临时 manifest 仅将 `ffmpeg_version` 改为 `6.0`（其余字段与真实材料仍为 9.1）；`--ffmpeg-metadata <fake> --strict` | 退出码 **2**；`FFmpeg: invalid`；`版本一致性` FAIL（config 版本 9.1、归档名 9.1、实际 ffmpeg/ffprobe `-version=9.1` 对 manifest 6.0；源码树 `source/ffmpeg-6.0` 缺失）；`实际二进制 -version` FAIL；SBOM `components=324 (lockfile=324, ffmpeg=0)`（不含 FFmpeg），临时 SBOM sha256 `2ed278a6dab7c07e6dc632723dbc7891ce041d0337a6f9528bd101830c16801b`；不再出现 `版本 PASS FFmpeg 6.0`。 |
| 临时 manifest 删除 `ffmpeg_exe.sha256` | 退出码 **2**；`FFmpeg: invalid`；`PC 二进制（manifest 必填 sha256/bytes…）` FAIL。 |
| `--ffmpeg-compliance-dir` 指向不存在目录 | 退出码 **2**；`FFmpeg: pending`；通知 §7 全部标注 CLEARLY-MARKED/待补，无编造版本。 |
| `--no-ffmpeg-exec` | 退出码 0（其余证据齐全），实际二进制检查 SKIP 并在状态标签/通知/提示中明确说明未执行；最终产物**未**使用该选项（默认 Windows 实际执行了 `-version`）。 |
| 非默认 `--out-dir`（如 `scripts\_compliance_tmp_new`） | 通知中的相对 Markdown 链接自动改为代码片段/仓库相对路径文本；检查结果无 Markdown 链接、无断链。 |

说明：临时测试输出与假 manifest 均在 `%TEMP%` 或仓库临时目录，收尾时删除，不进入交付物。

## 3. 依赖统计、lockfile 对账与 SBOM 结构

### 3.1 输入快照（SHA-256；本次运行前复核未变）

```text
29fb947a6f44649adb057991a10a4b8466ee1dcd4cf6b841394f354575ec2eb4  apps/app/pubspec.lock
f0ebb4b86a7aa945a01e81e028cde5c00a0f090c08606d0878cf93a95c0cefda  apps/pc/pubspec.lock
388b2cbb38047d7dd3bd78f9b1ce1d51dad20f837e30941dd255016da4cd7e53  apps/pc/rust/Cargo.lock
ad00978e094ca308828893bf71c71cc38417ca62363496d7f03e4551a2791f14  native/rust_core/Cargo.lock
09884cfa07c5a25a4c8355e2507562028c88eaaa8ae4f37d1cdf0c4d4b3effe8  packages/pm_contract/pubspec.lock
c6b6d7ab21c083e916fa81e0f9bf6edc27ac4ee117bf3608073ca40284355e3a  packages/pm_domain/pubspec.lock
09884cfa07c5a25a4c8355e2507562028c88eaaa8ae4f37d1cdf0c4d4b3effe8  packages/pm_update/pubspec.lock
1a3fc2bf12395529676019d868484b701e85ea39b5cb4b37d931724cbcfd4d6e  plugins/android_media/pubspec.lock
fc33e0b51a7d54f7ee433e469653e907b701b43832dc66fd0e0e85b7d1dcbd54  services/pc_core/pubspec.lock
```

以上纳入的 lockfile 哈希在本次运行前复核未变。

排除项：`apps/pc/rust_builder/cargokit/build_tool/pubspec.lock`（vendored 构建工具，默认排除；当前哈希 `95203ff128ae3b3596bcd311eefff3f76169ea685f403d9530c8690df9a2f815`）；`apps/pc/rust_builder/pubspec.yaml` 无 lockfile，未纳入。

### 3.2 数量与分布

- lockfile：Dart **7** 个（360 条目、131 唯一组件 = hosted 118 / sdk 8 / path 5）；Rust **2** 个（288 条目、193 唯一组件 = registry 191 / local 2）；合计 324 个唯一锁定组件（第三方 317、项目自有 7），`UNRESOLVED` **0**。
- SBOM：`components` **325** = 324 个锁定组件 + 1 个 `FFmpeg`；`metadata.component` 为根应用 `personal-music@0.4.0+4`；`serialNumber=urn:uuid:20a5e9cc-09a3-5dad-b0db-332ffbc29927`。
- purl：310 个组件有 purl（309 个锁定组件 + FFmpeg）；锁定组件中 15 个无注册表 purl（SDK 8、path 5、Rust local 2），均有 `pm:purl-status=MISSING…`。
- 哈希：309 个锁定组件带 lockfile SHA-256；FFmpeg 组件带 2 个 SHA-256（ffmpeg.exe/ffprobe.exe）。
- 许可证形式：锁定组件中 190 个 Rust 表达式、134 个 `license.id`/`license.name` 组件（其中 5 个 Dart 组件为多许可证对象）；FFmpeg 组件为 `expression=LGPL-2.1-or-later`。
- 依赖类型披露：`pm:direct-dev-only=true` 的 Dart 组件 7 个（`build_runner@2.15.1`、`drift_dev@2.31.0`、`flutter_lints@6.0.0`、`flutter_test@0.0.0`、`integration_test@0.0.0`、`test@1.30.0`、`test@1.34.0`）。这是 lockfile 全集的披露，不是发布依赖拆分。
- 多许可证组件（5 个）：`archive@4.8.3`、`image@4.15.1`、`file_selector_android@0.5.2+13`、`node_preamble@2.0.2`、Flutter `sky_engine@0.0.0`（合并许可证声明 8 个 ID）。SBOM 写入多个 license 对象并标注 `pm:license-multi-note`，需人工判定，**不是** SPDX OR/AND 结论。
- 许可证分布与识别说明与上一版一致，但 `sky_engine` 的 `Unicode-3.0` 在 SBOM 中改为 `license.name`（见 §4），Rust 的 `(MIT OR Apache-2.0) AND Unicode-3.0` 等表达式不变；`BSL-1.0`、`CC0-1.0`、`ISC` 仍只在 `sky_engine` 合并声明中出现，附录 A 标注无独立样本。

### 3.3 独立对账（临时只读脚本）

使用独立于生成器的临时脚本解析 7+2 个 lockfile 并与 `sbom.cdx.json` 比较：

```text
independent_dart_entries 360 unique 131 expected_sb_set_diff 0
independent_cargo_entries 288 unique 193 expected_sb_set_diff 0
dart_source_counts {'path': 5, 'hosted': 118, 'sdk': 8}
cargo_source_counts {'registry': 191, 'local': 2}
sbom_total 325 lockfile_total 324 ffmpeg 1
purl_present 310 purl_missing_lock 15
license_expression_lock 190 license_id_or_name_lock 134 multi_license_lock 5
hashes_lock 309 hashes_ff 1 ffmpeg_bomref ffmpeg-sidecar@9.1 license [{'expression': 'LGPL-2.1-or-later'}] ff_hashes 2
markdown_broken_links []
banned_phrase_hits []
```

结论：324 个 lockfile 组件集合与 SBOM 中的非 FFmpeg 组件集合一致（差集 0），kinds 计数一致；SBOM 额外包含 1 个 FFmpeg 组件；文档相对链接无断链；对禁用/绝对化措辞的扫描命中 0。

### 3.4 SBOM 的关键修正

- 固定 1.5 schema 校验改为本地固定文件（§4）；`Unicode-3.0` 不再写入 `license.id`（`spdx.schema.json` v1.0-3.21 枚举无此 ID），改为 `license.name`。
- 增加 FFmpeg 组件（§5），`bom-ref=ffmpeg-sidecar@9.1`、`purl=pkg:generic/ffmpeg@9.1`、`licenses=[{expression: LGPL-2.1-or-later}]`、两个二进制 SHA-256、`externalReferences`（上游源码 URL + 项目仓库）、`pm:ffmpeg-*` 属性；它只在状态 `ok` 时出现，否则 SBOM 只有 324 个锁定组件。
- 增加依赖范围属性：每组件的 `pm:dependency-kinds`、`pm:direct-dev-only`，metadata 的 `pm:dependency-scope-note`、`pm:direct-dev-only-dart`；通知 §1.3 同步披露。lockfile 全集不等于发布组件集。
- 多许可证组件加 `pm:license-multi-note`；附录 C/通知 §2 同步说明“非 OR/AND 法律结论”。
- 原始许可证文本扫描拆成阻断命中（GPL-family 许可正文、SSPL/BUSL/Commons Clause）与非阻断提及（GPL 标识符提及，记录并人工复核）；metadata 有 `pm:gpl-text-scan`、`pm:gpl-text-scan-mentions`；MPL-2.0 文本按白名单跳过 secondary-license 引用。

## 4. QA C-02 / C-14：schema 方法与结果修正

- 旧证据声称“validation_errors=0”，但使用的是 CycloneDX `master` schema（含更新后的 SPDX ID），未固定版本，QA 无法复现且在固定 1.5 上报 `components[125].licenses[6].license.id="Unicode-3.0"` 不在枚举内。该旧结论作废。
- 本次固定：CycloneDX specification tag **1.5**，commit **c320fc0f0b46873864927d9d5684eea7ba439728**；固定文件：

| 文件 | SHA-256 |
| --- | --- |
| `bom-1.5.schema.json` | `067f7824b08653839ea050ae9e09ca48375eadc2652b0e2a299476e7db90335b` |
| `spdx.schema.json`（`$comment=v1.0-3.21`，613 个 SPDX ID，无 Unicode-3.0） | `4f6e2b05c05d26a4f2dc5879fbc2fca94b0a28db46289d0c51345621b71cfbfc` |
| `jsf-0.82.schema.json` | `8bae002c25e723db7ee1f26afde680ae1a2b1a8f6b4b4b0fd65dc3becb090aae` |

- 校验工具已入库：[docs/release/tools/validate_sbom_schema.py](../release/tools/validate_sbom_schema.py)；使用临时安装的可选 `jsonschema 4.26.0`（仅校验用，不进入生成器依赖）。命令与结果：

```powershell
$env:PYTHONPATH = (Join-Path $env:TEMP 'pm-cdx15-schema\pylib')
python docs/release/tools/validate_sbom_schema.py --sbom docs/release/sbom.cdx.json --schema-dir (Join-Path $env:TEMP 'pm-cdx15-schema')
```

```text
cyclonedx_spec_tag=1.5
cyclonedx_spec_commit=c320fc0f0b46873864927d9d5684eea7ba439728
jsonschema_version=4.26.0
schema_draft=http://json-schema.org/draft-07/schema#
spdx_schema_comment=v1.0-3.21
validation_errors=0
```

- schema 文件由固定 URL 下载并逐文件校验 SHA-256；离线环境可预先缓存后不加 `--fetch`。README §5 给出完整命令；发布前应复跑。
- 本次 325 个组件（含 FFmpeg 组件）在该固定 schema 下 0 错误；`license.id` 仅使用 1.5 枚举内标识，`Unicode-3.0` 仅作为 `license.name`。
- 生成器内部的 `validate_generated_outputs` 还会校验组件数量（预期 324+FFmpeg 0/1）、bom-ref 唯一、purl/license 状态、FFmpeg 组件的 purl/licenses/两个哈希/externalReferences；schema 校验仍以固定外部 schema 为准。

## 5. QA C-03 / C-04 / C-07：FFmpeg 实际材料与 SBOM 组件

### 5.1 实际输入与观察值

| 项 | 观察值 |
| --- | --- |
| manifest 版本 / 许可证声明 | `ffmpeg_version=9.1`；`license=LGPL-2.1-or-later (GPL, nonfree, version3 disabled)`；`built_utc=2026-12-28T02:53:59Z` |
| manifest 文件 | `D:\toolchains\ffmpeg-sidecar\manifest.json`，2,285 B，sha256 `fd7ec25ac90a9433ba288b72339c9460f751efffcb4bf425ca26ff50b4b46b99` |
| `config/ffmpeg-version.txt` | 首行 `ffmpeg version 9.1 …`；configure 含 `--disable-gpl --disable-nonfree --disable-version3` |
| 源码树 | `compliance/source/ffmpeg-9.1/`（含 `configure`，377 个 `.o`，`libavcodec/libavcodec.a` 存在） |
| 源码归档 | `compliance/source/ffmpeg-9.1.tar.xz`，12,557,532 B，sha256 `1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433`；文件名与 manifest 版本一致，manifest 声明哈希一致 |
| 实际二进制 | `bin/ffmpeg.exe` 2,935,296 B，sha256 `88fae6abc7d4fe1d71b7c263ccc2bfadcdc2c9ba2b0ec2cb0a6f3c26d52d52ee`；`bin/ffprobe.exe` 2,712,064 B，sha256 `263767a37bed72b1706fd6f74eeae5c0919374d116342c96335ec81e8f826a1d` |
| 实际 `-version` | `ffmpeg -hide_banner -version` 与 `ffprobe -hide_banner -version` 均输出 9.1；configure 行含三个 disable 选项，无 enable-gpl/nonfree/version3 |
| `config.h` | `CONFIG_GPL=0`、`CONFIG_NONFREE=0`、`CONFIG_VERSION3=0` |
| 配置/日志/README | `configure.args.txt`、`config.h`、`config.mak`、`configure.log`、`build.log`、`relink.log`、`install.log`、`ffmpeg-version.txt`、`ffmpeg-decoders.txt`、`ffmpeg-license.txt`、`ffmpeg-buildconf.txt`、`README.md` 共 12 项非空 |
| 可重链接材料 | `relink/relink-ffmpeg.sh`（562 B）、`relink/ffmpeg-link-command.txt`（2,174 B）、6 个静态库（libavcodec/libavfilter/libavformat/libavutil/libswresample/libswscale）、143 个头文件、unstripped `ffmpeg_g.exe`/`ffprobe_g.exe` |
| 许可证文本 | `compliance/licenses/LICENSE.md`、`COPYING.LGPLv2.1`（26,517 B，sha256 `246041b6…`）；同目录上游自带 `COPYING.GPLv2`/`COPYING.GPLv3`/`COPYING.LGPLv3`，仅作为源码树文件声明，不代表启用 |
| `SHA256SUMS.txt` | 51 条全部匹配（含 manifest、两个二进制、源码归档、配置/许可/relink/源码材料）；文件 sha256 `b8e0a8f3a6bd0a6c50f4a69917f97eeb1833497f62486055ccf611afe8eaa5e1` |
| 启用组件（manifest） | decoders `ape, opus`；demuxers `ape, ogg`；encoders `pcm_s16le, pcm_f32le`；muxers `pcm_s16le (s16le), pcm_f32le (f32le), wav`；protocols `file, pipe` |

### 5.2 生成器自动检查（通知 §7.1；全部 PASS）

检查项：构建元数据（记入 metadata sha256）；版本一致性（manifest / config 版本记录 / 源码树 / 源码归档名 / 实际二进制）；configure 记录；许可证核验（仅 LGPL；禁止 GPL/nonfree/version3）；PC 二进制（manifest 必填 sha256/bytes 并匹配实际文件）；实际二进制 `-version`；配置/日志/README 12 项非空；LGPL 许可证文本；可重链接材料；对应源码与源码归档哈希；`SHA256SUMS.txt` 交叉校验。最终状态 `ok`。

### 5.3 已修复的 QA 点与 SBOM 组件

- C-04：manifest 版本不再单独决定 PASS；`6.0` 假 manifest 被版本一致性、实际二进制、源码树/归档检查拦截（§2.1）；manifest 缺 `sha256` 不再 PASS；`.o`/头文件/静态库/日志纳入检查；manifest 哈希纳入通知、SBOM 与发布清单。
- C-03：PC FFmpeg 作为 SBOM `components` 之一，含版本 9.1、`LGPL-2.1-or-later` 表达式、两个二进制 SHA-256、`externalReferences`（`https://ffmpeg.org/releases/ffmpeg-9.1.tar.xz` 与项目仓库）及 `pm:ffmpeg-*` 属性（configure、源码归档哈希、重链接材料、检查结果、build UTC、manifest sha256 等）。总组件数 325。
- C-07：通知 §7.2 与 `legal/licenses.md` §3.3 增加 IJG/libjpeg 致谢（`libavcodec/jfdctfst.c`、`jfdctint_template.c`、`jrevdct.c`）与“当前构建脚本不对上游源码打补丁（仅 configure/make）；若未来修改须列明”的说明；发布物须保留 `compliance/licenses/LICENSE.md` 原文。
- 仍未覆盖：Android Media3 FFmpeg 扩展（另一套静态链接材料），属 P1 发布阻塞。本机 FFmpeg 材料在仓库外，S5-03 必须打包随发布物提供并保留 `SHA256SUMS.txt`；不能只给路径或链接。

## 6. QA C-06 / C-05：隐私与法律文案、根 README

### 6.1 privacy.md（C-06）

已按当前实现收紧：

- 顶部增加适用范围说明：本说明描述 V1 发布版；当前开发版本可能尚未接入上传/标签写回、关于页、更新检查界面，未接入功能不会发生相应数据处理；发布前由 S5-01/S5-03 按实际实现复核。
- 日志：改为“当前 PC 端只写标准输出/标准错误，不落盘到用户目录、不上传；若由启动器/打包重定向由该环境管理”，不再声称日志保存在本机用户目录。
- 清理：删除“设置中清理日志/缓存”的承诺；明确当前开发版本没有应用内清理设置项，只能使用系统/卸载清除数据功能。
- 上传/标签写回：标为 V1 发布版功能；写回当前开发版本未落地，写回前备份/临时文件机制以发布版本实际实现为准，并提醒不要把备份视为已存在。
- 离线副本：改为 V1 发布版按 PRD 要求提供（待 S5-01 接入）；入口可用前以随发布物/仓库文档为准。
- 更新检查限流描述（U-02）不改结论，仍作为跨任务待决项记录（见 §9）。

`licenses.md` 同步更新：SBOM 含 PC FFmpeg 组件（状态 ok 时）、Android 扩展不在内；IJG 致谢；原始文本扫描与 `sky_engine` 非阻断提及；离线副本待 S5-01 接入。`learning.md`/`disclaimer.md` 未改（哈希见 §1）。

### 6.2 根 README（C-05）

根 README 不在本任务修改范围，仍未更新。生成器的 README 检查已扩展为 4 项：docs/release 合规入口、更新检查 GitHub Releases API 披露、下载包 SHA-256 说明、Windows 未签名披露；当前输出 **WARN（非门禁）**（见 §2 摘要）。本目录新增 [README.md](../release/README.md) 与 [RELEASE_CHECKLIST.md](../release/RELEASE_CHECKLIST.md) 暂时代替入口，并在其中明确该缺口。S5-01/S5-03 更新根 README/下载说明前，C-05 未关闭。

## 7. 其余 QA 点处理状态

| QA 项 | 状态 | 处理 |
| --- | --- | --- |
| C-01（P1）Android Gradle/Maven 与 Media3 FFmpeg 扩展 | **未修复，保留阻塞** | 本轮不构建 Android；通知/SBOM 明确标注未覆盖；列表见 README §7.1 与 RELEASE_CHECKLIST B6/C1。 |
| C-02（P2）1.5 schema | 已修复 | 固定 tag/commit/文件哈希；`Unicode-3.0` 改 `license.name`；0 错误；见 §4。 |
| C-03（P2）FFmpeg 不在 SBOM components | 已修复 | 新增 `FFmpeg` 组件；325 组件；见 §5。 |
| C-04（P2）FFmpeg 仅信任 manifest | 已修复 | 版本/源码/归档/二进制/config/SHA256SUMS 交叉验证；假 manifest 被 strict 拦截；见 §5.3、§2.1。 |
| C-05（P2）根 README/下载说明 | **未关闭** | 根 README 不在修改范围；生成器 WARN 非门禁；新增 README/checklist 记录；需 S5-01/S5-03。 |
| C-06（P2）隐私过度承诺 | 已在文档范围修复（有残余） | 日志/清理/写回/离线副本按当前实现与发布计划收紧；根 README 与关于页/离线嵌入仍待 S5-01/S5-03；见 §6。 |
| C-07（P3）IJG/libjpeg 致谢 | 已补 | 通知 §7.2、licenses.md §3.3；发布物保留 LICENSE.md 原文。 |
| C-08（P3）dev/test/build 依赖混入 | 已披露（未拆分） | 通知 §1.3、SBOM `pm:dependency-kinds`/`pm:direct-dev-only`/metadata scope 说明；S5-03 按 release 依赖图拆分。 |
| C-09（P3）多许可证语义 | 已标注（需人工判定） | `pm:license-multi-note`；通知 §2 与附录 C；仍非 OR/AND 结论。 |
| C-10（P3）版权行误报 | 已修复/改进 | `copyright_line` 仅接受 Copyright/© + 年份行并跳过模板/定义行；无可信版权行时输出“未找到版权行（…不得据此推断版权人）”；代表性样本优先选有版权行者；附录 A 标签改为版权/说明。仍需人工查看 AUTHORS/NOTICE。 |
| C-11（P3）GPL 原文扫描 | 已补 | 阻断（GPL-family 正文、SSPL/BUSL/Commons Clause）与非阻断提及分开；MPL 白名单；`sky_engine` 合并许可证的 LLVM Exception `GPLv2` 提及作为非阻断记录；strict 仅阻断阻断命中；仍需人工复核。 |
| C-12（P3）生成器健壮性 | 已改 | `--timestamp` 使用 `datetime.fromisoformat` 并强制时区；同目录临时文件 + `os.replace` 原子写；非默认 out-dir 改写相对链接；附录 C 提供 PowerShell 与 POSIX 两种命令；已做负向/非默认目录测试；未新增独立夹具测试套件。 |
| C-13（P3）发布说明/清单 | 已补 | 新增 `docs/release/README.md`、`RELEASE_CHECKLIST.md`（含 Inno Setup 许可、发布 SHA256SUMS、Android 阻塞、FFmpeg 材料、README 缺口等未完成项）。 |
| C-14（P3）证据可复现性 | 已重写 | 本文件记录固定 schema/脚本/命令/结果；旧的 master schema 校验结论与乐观状态表述作废；校验工具入库。 |
| U-02（对象 1）更新检查限流行为 | 跨任务待决 | 当前核心与隐私说明/PRD 对限流期间手动检查表述存在差异；由所有者/task-14 统一后复核，本任务未改实现或隐私结论。 |

## 8. S5-02 验收映射（明确未完成）

| 检查项 | 本任务状态 | 说明 / 仍缺 |
| --- | --- | --- |
| 01 §6.4(1) 许可证（MIT）+ 版权人/年份 + README/关于页一致 | **未完成** | LICENSE 校验 PASS；根 README 检查 WARN（C-05）；关于页离线嵌入待 S5-01。 |
| 01 §6.4(2) FFmpeg LGPL 材料与配置（PC sidecar 与 Android 扩展） | **未完成** | PC 9.1 的版本/哈希/二进制/配置/SHA256SUMS 已 PASS；Android Media3 FFmpeg 扩展未收集（P1）。 |
| 01 §6.4(3) 第三方声明与 SBOM（含关键间接依赖） | **未完成** | Dart/Rust + PC FFmpeg 已生成并 schema 通过；Android Gradle/Maven（Media3/AndroidX/Kotlin）未纳入；关于页链接待 S5-01。 |
| 01 §6.4(4) 版本与签名 | 不在本任务 | 根 README 的 Windows 未签名披露仍缺（C-05）。 |
| 01 §6.4(5) 包与校验和由 CI 生成 | 不在本任务 | 发布资产 SHA256SUMS 未生成；FFmpeg 材料须随发布物。 |
| 01 §6.4(6) 更新检查 | 仅文案范围（待复验） | 首次说明、UI 与网络行为待 S5-01/S5-04；U-02 待决。 |
| 01 §6.4(7) 15 项验收证据 / 无 P0/P1 / 隐私与实现一致 | **未完成** | Android P1 阻塞未关闭；本任务未执行 15 项验收；隐私仅文档范围修正。 |
| S5-02 总体验收 | **未完成 / 不可放行** | 自动检查仅在生成器覆盖范围通过；根 README、关于页离线、Android 依赖/FFmpeg 扩展、发布打包等仍未完成。 |

## 9. 剩余风险与后续必须动作

1. **P1 Android 阻塞**：用 Gradle 依赖报告把 Media3/AndroidX/Kotlin 等补入通知与 SBOM；Android 若启用 Media3 FFmpeg 扩展，收集可重链接材料并作为独立组件/声明；这是 V1 双端发布的前置。未完成前不得声明 Android 合规或 S5-02 完成。
2. **C-05 根 README/下载说明**：S5-01/S5-03 更新根 README（合规入口、更新检查联网披露、未签名/SHA-256、Android APK/版本）；更新后复跑生成器并确认 README 检查从 WARN 变 PASS。
3. **S5-01 关于页/离线嵌入**：privacy/licenses 中的离线副本表述仍待实际接入后复核；应用内法律文档与对外文本的一致性需在发布版验证。
4. **S4 写回与上传**：当前开发版本未落地；隐私文案已用发布版/未落地限定。功能落地后需对照备份/临时文件、清理入口重新核对。
5. **U-02**：更新检查限流期间手动/自动行为与隐私说明/PRD 的差异待所有者/相关任务统一；本任务未改核心，也未把差异写成已解决。
6. **发布范围拆分**：通知/SBOM 的 lockfile 全集含 dev/test/build 依赖；S5-03 需按 release 依赖图拆分随包组件并复制每组件 LICENSE/AUTHORS/NOTICE 原文（不能只给代表性全文/哈希）。
7. **FFmpeg 材料与许可复核**：材料在仓库外，S5-03 必须打包 `manifest.json`、源码/构建树、归档、relink、config、licenses、`SHA256SUMS.txt`、`compliance/README.md`；所有者确认 IJG 致谢/源码未修改说明及启用组件；manifest 哈希 `fd7e…` 纳入发布记录。
8. **schema 与版权复核**：发布前复跑固定 1.5 schema 校验（工具 + 固定文件哈希）；版权行/多许可证/MPL 文件级义务/原始文本提及仍需人工；0 个 UNRESOLVED 不等于法律通过。
9. **P3 残余**：未新增独立夹具测试套件；多许可证未作法律结论；原始文本扫描依赖白名单/提及分流；FFmpeg 材料与 schema 文件不在仓库；Inno Setup 许可记录、发布资产 SHA256SUMS、关于页嵌入、Android 扩展等见清单。
10. **快照漂移**：本证据锁定本次输入（§3.1 与 §5.1 的哈希）。依赖、FFmpeg 材料或根 README 变化后必须重新生成并更新证据；`--strict` 与固定 schema 校验均需重跑。

## 10. 范围与清理

- 仅修改/新增：`scripts/generate-release-compliance.py`、`docs/release/**`（含新增 README/CHECKLIST/tools）、本证据；未触碰代码/apps/根 README/开发记录，未提交 git，未构建 Android，未使用真实曲库。
- 验证使用临时目录/脚本（schema 缓存、jsonschema 安装、假 manifest、`scripts/_compliance_tmp_new` 等）；收尾时删除仓库内临时输出与仓库外测试临时文件（schema/jsonschema 缓存可按 README 重新下载）。
- 本文件是工程验证证据，不替代所有者/法务复核与 S5-03/S5-04 发布验收。

