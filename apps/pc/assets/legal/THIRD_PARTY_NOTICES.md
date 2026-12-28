# 第三方组件与开源许可证声明（THIRD_PARTY_NOTICES）

> 自动生成，请勿手工编辑。生成器：`scripts/generate-release-compliance.py` v2.1.0（仅 Python 标准库；除调用本机 `flutter`/`cargo` 生成发布依赖图外不访问网络）。
> 配套机器可读清单：[sbom.cdx.json](sbom.cdx.json)（CycloneDX 1.5）与 `license-texts/manifest.json`（A5 每组件许可证原文包清单）。本文件为确定性输出：固定排序、不写入运行时间戳。
> **范围：PC release（Windows x64）** — `apps/pc` 运行期 Dart 依赖可达集合 + `apps/pc/rust`（`pm_bridge`，cargokit 实际构建根）normal Rust 依赖可达集合 + PC FFmpeg sidecar。dev/test/build 依赖、Android/App、Android Gradle/Maven 与 Android Media3 FFmpeg 扩展不在本文件覆盖内。
> **状态**：PC 发布口径的第三方声明、SBOM 与 A5 许可证原文包已由本生成器生成并自检；所有者/法务人工复核（A2/A6/D8）、Android 合规与正式双端发布仍未完成，**S5 发布门禁未通过**。

## 1. 仓库许可证、发布范围与数量对账

- 项目自身许可证：**MIT**，版权人 `a845742985`，版权年份 `2026`；全文见 [LICENSE](../../LICENSE)。
- 仓库 LICENSE 校验：**PASS** — 自动识别为 MIT；包含版权人 `a845742985`；版权行：`Copyright (c) 2026 a845742985`。
- README 一致性辅助检查：**PASS** — README.md 提及 MIT 与版权人 a845742985，且包含根下载/隐私指引。
- 配套产品声明（离线文案）：[学习声明](legal/learning.md)、[免责声明](legal/disclaimer.md)、[隐私说明](legal/privacy.md)、[开源许可与第三方声明](legal/licenses.md)。
- 说明：学习声明是开发目的说明，不构成额外许可限制；项目自身代码仍按 MIT 许可证提供。

### 1.1 发布范围输入与依赖图（scope=release）

| 生态 | 根与锁文件 | 依赖图（生成方式，可由 --dart-deps-json/--cargo-metadata-json 提供预生成图） | 图候选 | 发布可达 | 排除 | 规则与说明 |
| --- | --- | --- | --- | --- | --- | --- |
| Dart | `apps/pc/pubspec.lock`（root `personal_music_pc@0.5.0+5`；78 条） | flutter pub deps --json（在 apps/pc 执行；读取现有 pubspec.lock/.dart_tool，不联网解析新版本） | 78 | 58（不含 root；root 位于 SBOM `metadata.component`） | 20 | 从 root 的 `directDependencies` 出发沿各包 `dependencies` 遍历；未纳入 root 的 dev 依赖及其独占传递依赖。 |
| Rust | `apps/pc/rust/Cargo.toml`（root `pm_bridge@0.1.0`；锁文件 `apps/pc/rust/Cargo.lock` 171 条） | cargo metadata --format-version 1 --offline --locked --filter-platform x86_64-pc-windows-msvc --manifest-path apps/pc/rust/Cargo.toml（只沿普通 kind=null 依赖遍历） | 91（含 root） | 87（含 root；registry 85 + 自有 2） | 图内 4（dev/build-only）；另有 80 个 Cargo.lock 条目不在该 Windows 平台过滤图内 | 从 root 仅沿 `dep_kinds.kind == null` 的 normal 依赖遍历；排除 dev/build 与目标平台过滤掉的依赖。 |
| FFmpeg | PC sidecar 合规材料（仓库外；见 §7） | 实际二进制执行 / manifest / SHA256SUMS 校验（§7） | 1 | 1 | 0 | 仅 PC sidecar（ffmpeg.exe/ffprobe.exe）；Android Media3 FFmpeg 扩展不在范围内。 |

- Dart 依赖图 SHA-256（规范化依赖图 JSON 的 SHA-256）：`6ce4421c96f26037d24d5c1036e475265bb1f681e6a8351a052791458db62fcd`。
- Rust 依赖图 SHA-256（规范化依赖图 JSON 的 SHA-256）：`be78eb3f0c08093c6628b4a360af7f5291bf48f8bd00829f9f27e6b523d6e2b8`。
- Dart 排除明细（20）：`boolean_selector@2.1.2`、`fake_async@1.3.3`、`file@7.0.1`、`flutter_driver@0.0.0`、`flutter_lints@6.0.0`、`flutter_test@0.0.0`、`fuchsia_remote_debug_protocol@0.0.0`、`integration_test@0.0.0`、`leak_tracker@11.0.2`、`leak_tracker_flutter_testing@3.0.10`、`leak_tracker_testing@3.0.2`、`lints@6.1.0`、`matcher@0.12.20`、`platform@3.2.0`、`pm_client@0.1.0`、`process@5.0.6`、`sync_http@0.3.2`、`test_api@0.7.14`、`vm_service@15.4.0`、`webdriver@3.2.0`。
- Rust 图内排除明细（4）：`autocfg@1.1.0`、`build-target@0.4.0`、`cc@1.0.83`、`version_check@0.9.4`。
- Rust 发布根为 `apps/pc/rust/Cargo.toml`（`pm_bridge`，cargokit 在 Windows 构建中实际编译的根；`native/rust_core` 的 `pm-audio` 通过路径依赖纳入）。**不使用 `native/rust_core` 单根**：单根图会遗漏 `pm_bridge`、`flutter_rust_bridge` 等实际链接进 exe 的 crate，并可能与 `apps/pc/rust/Cargo.lock` 的依赖版本不一致；可用 `--cargo-manifest` 审计其他根，但默认发布口径固定为实际构建根。
- Rust 锁文件共 171 条；`cargo metadata --filter-platform x86_64-pc-windows-msvc` 解析出 91 个候选包，其中 normal 可达 87 个、图内排除 4 个；其余 80 个锁文件条目不在此平台过滤图内（其他目标/未解析为当前平台依赖）。
- 全量审计口径（`--scope full`：8 个 Dart + 2 个 Cargo 锁文件）仅供审计、包含 dev/test/build 依赖，**不是发布口径**；`--scope full` 必须输出到 `docs/release` 之外的目录，避免覆盖发布产物。
- 依赖图可达集合中有组件在 `apps/pc/pubspec.lock` 中标记为 dev 依赖，但被运行期依赖可达，因此按图保留：`crypto`、`sqlite3`（是否随包以运行期依赖图可达性为准，而非仅看 lockfile 的 dependency 字段）。

### 1.2 数量对账

| 生态 | 来源 | 发布范围唯一组件数 | 归类 |
| --- | --- | --- | --- |
| Dart | hosted（pub.dev） | 49 | 第三方 |
| Dart | sdk（Flutter SDK） | 4 | 第三方（SDK） |
| Dart | path | 5 | 项目自有（非第三方） |
| Dart | other | 0 | 第三方（来源未知） |
| Rust | registry（crates.io） | 85 | 第三方 |
| Rust | local | 2 | 项目自有（非第三方） |
| Rust | other | 0 | 第三方（来源未知） |
| 合计（Dart+Rust） | — | 145 | 第三方 138；项目自有 7 |

- 发布范围组件合计（Dart+Rust）：**145** = 第三方 **138**（hosted 49、Flutter SDK 4、Rust registry 85、其他 0）+ 项目自有 **7**（Dart path 5、Rust local 2）。Dart 58、Rust 87。
- UNRESOLVED：**0**（清单见 §5）。
- FFmpeg sidecar 合规材料：**材料齐全并通过实际二进制/哈希交叉校验（仍需发布前人工复核）**（`ok`；见 §7）。
- 配套 SBOM：`sbom.cdx.json`（CycloneDX 1.5，`components` 共 **146** 个 = 发布范围组件 145 个 + FFmpeg sidecar 组件 1 个；根应用在 `metadata.component`，不是 `components` 条目；组件属性记录生态、来源、发布范围/可达方式、许可证、文件 SHA-256、图输入与排除信息）。
- 许可证原文包：**146** 个组件目录、**266** 个文件、**4,051,177 B**；清单 `license-texts/manifest.json`（见 §8）。

### 1.3 排除项与发布范围限制

- 排除的 Dart 包（20）仅因不在 root 运行期依赖闭包内而排除；其中包括 `apps/pc` 的 dev_dependencies（如 `flutter_test`、`flutter_lints`、`integration_test`、`pm_client`）及其独占传递依赖。`pm_client` 不在发布 SBOM 或许可证原文包中。
- 排除的 Rust 图内候选（4）为 dev/build-only 或当前平台不适用依赖；Build 工具（如 `cargokit` 的 build_tool）不随产品分发。
- 不在自动清单内：Android Gradle/Maven 依赖（Media3/ExoPlayer、AndroidX、Kotlin 等）与 Android Media3 FFmpeg 扩展材料；本轮不构建 Android。Android 发布前必须用 Gradle 依赖报告补入并单独处理 FFmpeg 扩展。
- 项目自有包（Dart path 与 Rust local）适用仓库根 MIT LICENSE，已包含在许可证原文包的各自组件目录中；根应用自身的 LICENSE 随安装包根目录分发。
- 本文件与 SBOM 只覆盖 PC（Windows x64）发布范围；不表示 S5 发布门禁通过，也不替代所有者/法务的人工复核（A2/A6/D8）。

## 2. 许可证识别方法、限制与复核

- 本文件与 SBOM 的组件集合由上述发布依赖图确定；许可证标识与原文来自本机依赖缓存（`--pub-cache`、`--cargo-registry`、`--flutter-root`）与仓库内容；生成器本身不访问网络。依赖图在工具模式下由本机 `flutter pub deps --json` / `cargo metadata --offline --locked` 生成，也可通过 `--dart-deps-json` / `--cargo-metadata-json` 复用预生成图。
- Dart（hosted）：`pubspec.lock` 不记录许可证。生成器优先读取包内 `pubspec.yaml` 的 `license` 字段；否则读取 `LICENSE*`/`COPYING*`/`UNLICENSE*` 文本并按常见许可证特征识别（表中标 †）。一个包有多个许可证文件或多个许可证家族时全部列出。
- Rust（registry）：优先采用 `Cargo.toml` 的 `license` 字段（SPDX 风格表达式；`MIT/Apache-2.0` 这类斜杠写法规范化为 `OR`）；缺失时读取 `license-file` 指向的文件（标 ‡），再回退到 `LICENSE*` 文本识别。`Cargo.lock` 中无 `source` 的本地包按项目自有包处理。
- Flutter SDK（sdk）：子包在 lockfile 中的版本为 `0.0.0`，实际 SDK 版本记入组件属性。许可证取自本地 Flutter SDK：`flutter` 用包内 LICENSE，`sky_engine` 用 `bin/cache/pkg/sky_engine/` 下的合并许可证文件，其余子包无独立 LICENSE 时回退 SDK 根 LICENSE。
- 项目自有（Dart path、Rust local）：适用仓库根 MIT LICENSE，在 SBOM 中标记 `pm:scope=first-party`，不计入第三方数量。
- 自动识别是工程辅助，不是法律意见。`UNRESOLVED` 仅表示生成器未能从本地缓存确定许可证；0 个 UNRESOLVED 不等于已经完成法律审查。发布前必须人工复核许可证、版权行与义务，尤其 Dart 多许可证文件与 Flutter SDK 合并声明。
- 每行“本地许可证文本摘要”列出文件名、字节数、内容 SHA-256 前 16 位与版权行（或“未找到版权行”提示；不把许可正文当版权行）；完整 SHA-256 与文件路径记入 `sbom.cdx.json` 的 `pm:license-files` 属性。代表性许可证全文见附录 A。
- 许可证对象：Dart 多许可证组件在 SBOM 中写为多个 `license.id`/`license.name` 对象，仅表示本地许可证文件中识别出的许可证家族，不表示 SPDX `OR`/`AND` 结论；对应属性为 `pm:license-multi-note`。
- CycloneDX 1.5 固定 SPDX 枚举（`spdx.schema.json` v1.0-3.21）不包含的标识（当前为 `Unicode-3.0`）以 `license.name` 表示，保证 1.5 schema 合法；Rust `expression` 保持原表达式。
- 版权行提取只接受形如 Copyright/© + 年份的声明，并跳过许可正文中的模板/定义行；代表性全文优先选择含版权行的文件。
- 发布包必须随附 `license-texts/` 全部组件原文与 `THIRD_PARTY_NOTICES.md`。生成器将每个发布范围组件的 LICENSE/COPYING/UNLICENSE/NOTICE/AUTHORS/PATENTS/COPYRIGHT 等顶层原文，以及 pub/cargo 包内的嵌套合法声明文件（manifest 中 `nested=true`），复制到 `license-texts/<ecosystem>/<name>@<version>/`，并生成一一对应清单；`scripts/package-windows.ps1` 强制校验后复制到安装包 `licenses/third-party-texts/`。

## 3. Dart 组件

### 3.1 pub.dev 第三方包（hosted）（49 个）

† 标记：许可证由本地 LICENSE* 文本自动识别（启发式，发布前需复核）。本表只含发布依赖图（apps/pc 运行期可达）中的包；不以 lockfile 的 dev 标记单独排除可达组件。

| # | 组件 | 版本 | 许可证 | 来源（purl 或本地来源） | 发布依赖图输入（锁文件） | 本地许可证文本摘要 |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | archive | 4.8.3 | BSD-3-Clause, MIT, Zlib † | pkg:pub/archive@4.8.3 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,101 B；sha256 32f97d332eae7453…；版权/说明：Copyright (c) 2013-2021 Brendan Duncan.）；LICENSE-other.md（6,176 B；sha256 b8861b258b8eedd1…；版权/说明：Copyright (c) 2012 imaya） |
| 2 | args | 2.7.0 | BSD-3-Clause † | pkg:pub/args@2.7.0 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,504 B；sha256 dfb09c74e29386cd…；版权/说明：Copyright 2013, the Dart project authors.） |
| 3 | async | 2.13.1 | BSD-3-Clause † | pkg:pub/async@2.13.1 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,504 B；sha256 ff15faa32a2e6381…；版权/说明：Copyright 2015, the Dart project authors.） |
| 4 | build_cli_annotations | 2.1.1 | MIT † | pkg:pub/build_cli_annotations@2.1.1 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,068 B；sha256 2ba6b4fdfeda3772…；版权/说明：Copyright (c) 2018 Kevin Moore） |
| 5 | characters | 1.4.1 | BSD-3-Clause † | pkg:pub/characters@1.4.1 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,504 B；sha256 0371d1da6a57fb79…；版权/说明：Copyright 2019, the Dart project authors.） |
| 6 | clock | 1.1.3 | Apache-2.0 † | pkg:pub/clock@1.1.3 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（11,357 B；sha256 58d1e17ffe5109a7…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 7 | collection | 1.19.1 | BSD-3-Clause † | pkg:pub/collection@1.19.1 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,504 B；sha256 ff15faa32a2e6381…；版权/说明：Copyright 2015, the Dart project authors.） |
| 8 | convert | 3.1.2 | BSD-3-Clause † | pkg:pub/convert@3.1.2 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,503 B；sha256 ad6a71997da90924…；版权/说明：Copyright 2015, the Dart project authors.） |
| 9 | cross_file | 0.3.5+5 | BSD-3-Clause † | pkg:pub/cross_file@0.3.5%2B5 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,497 B；sha256 420f7739f169097f…；版权/说明：Copyright 2013 The Flutter Authors） |
| 10 | crypto | 3.0.8 | BSD-3-Clause † | pkg:pub/crypto@3.0.8 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,503 B；sha256 ad6a71997da90924…；版权/说明：Copyright 2015, the Dart project authors.） |
| 11 | cupertino_ui | 1.1.8 | BSD-3-Clause † | pkg:pub/cupertino_ui@1.1.8 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,497 B；sha256 420f7739f169097f…；版权/说明：Copyright 2013 The Flutter Authors） |
| 12 | drift | 2.31.0 | MIT † | pkg:pub/drift@2.31.0 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,069 B；sha256 31f84e4edff98f02…；版权/说明：Copyright (c) 2021 Simon Binder） |
| 13 | ffi | 2.2.0 | BSD-3-Clause † | pkg:pub/ffi@2.2.0 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,504 B；sha256 0371d1da6a57fb79…；版权/说明：Copyright 2019, the Dart project authors.） |
| 14 | file_selector | 1.1.0 | BSD-3-Clause † | pkg:pub/file_selector@1.1.0 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,497 B；sha256 420f7739f169097f…；版权/说明：Copyright 2013 The Flutter Authors） |
| 15 | file_selector_android | 0.5.2+13 | Apache-2.0, BSD-3-Clause † | pkg:pub/file_selector_android@0.5.2%2B13 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（12,943 B；sha256 8e139d4c7faa5e7a…；版权/说明：Copyright 2013 The Flutter Authors） |
| 16 | file_selector_ios | 0.5.3+7 | BSD-3-Clause † | pkg:pub/file_selector_ios@0.5.3%2B7 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,497 B；sha256 420f7739f169097f…；版权/说明：Copyright 2013 The Flutter Authors） |
| 17 | file_selector_linux | 0.9.4+1 | BSD-3-Clause † | pkg:pub/file_selector_linux@0.9.4%2B1 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,497 B；sha256 420f7739f169097f…；版权/说明：Copyright 2013 The Flutter Authors） |
| 18 | file_selector_macos | 0.9.5+2 | BSD-3-Clause † | pkg:pub/file_selector_macos@0.9.5%2B2 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,497 B；sha256 420f7739f169097f…；版权/说明：Copyright 2013 The Flutter Authors） |
| 19 | file_selector_platform_interface | 2.7.0 | BSD-3-Clause † | pkg:pub/file_selector_platform_interface@2.7.0 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,497 B；sha256 420f7739f169097f…；版权/说明：Copyright 2013 The Flutter Authors） |
| 20 | file_selector_web | 0.9.5 | BSD-3-Clause † | pkg:pub/file_selector_web@0.9.5 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,497 B；sha256 420f7739f169097f…；版权/说明：Copyright 2013 The Flutter Authors） |
| 21 | file_selector_windows | 0.9.3+6 | BSD-3-Clause † | pkg:pub/file_selector_windows@0.9.3%2B6 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,497 B；sha256 420f7739f169097f…；版权/说明：Copyright 2013 The Flutter Authors） |
| 22 | flutter_rust_bridge | 2.13.0 | MIT † | pkg:pub/flutter_rust_bridge@2.13.0 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,064 B；sha256 d56622df159a9967…；版权/说明：Copyright (c) 2021 fzyzcjy） |
| 23 | http | 1.7.0 | BSD-3-Clause † | pkg:pub/http@1.7.0 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,504 B；sha256 3c32b53167c7dae9…；版权/说明：Copyright 2014, the Dart project authors.） |
| 24 | http_methods | 1.1.1 | Apache-2.0 † | pkg:pub/http_methods@1.1.1 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（11,357 B；sha256 58d1e17ffe5109a7…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 25 | http_parser | 4.1.3 | BSD-3-Clause † | pkg:pub/http_parser@4.1.3 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,504 B；sha256 3c32b53167c7dae9…；版权/说明：Copyright 2014, the Dart project authors.） |
| 26 | image | 4.15.1 | Apache-2.0, BSD-3-Clause, MIT † | pkg:pub/image@4.15.1 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,122 B；sha256 f3c17da84e0780e1…；版权/说明：Copyright (c) 2013-2022 Brendan Duncan.）；LICENSE-other.md（8,488 B；sha256 dea0e9e446e57c09…；版权/说明：Copyright (C) 2011 notmasteryet） |
| 27 | intl | 0.20.3 | BSD-3-Clause † | pkg:pub/intl@0.20.3 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,503 B；sha256 7e124af6a556f045…；版权/说明：Copyright 2013, the Dart project authors.） |
| 28 | listen | 1.0.1 | BSD-3-Clause † | pkg:pub/listen@1.0.1 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,497 B；sha256 420f7739f169097f…；版权/说明：Copyright 2013 The Flutter Authors） |
| 29 | logging | 1.3.0 | BSD-3-Clause † | pkg:pub/logging@1.3.0 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,504 B；sha256 dfb09c74e29386cd…；版权/说明：Copyright 2013, the Dart project authors.） |
| 30 | material_color_utilities | 0.13.0 | Apache-2.0 † | pkg:pub/material_color_utilities@0.13.0 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（11,317 B；sha256 d103f246ef4c18da…；版权/说明：Copyright 2021 Google LLC） |
| 31 | material_ui | 1.14.0 | BSD-3-Clause † | pkg:pub/material_ui@1.14.0 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,497 B；sha256 420f7739f169097f…；版权/说明：Copyright 2013 The Flutter Authors） |
| 32 | meta | 1.19.0 | BSD-3-Clause † | pkg:pub/meta@1.19.0 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,503 B；sha256 b71519245009a3b8…；版权/说明：Copyright 2016, the Dart project authors.） |
| 33 | path | 1.9.1 | BSD-3-Clause † | pkg:pub/path@1.9.1 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,504 B；sha256 3c32b53167c7dae9…；版权/说明：Copyright 2014, the Dart project authors.） |
| 34 | pinyin | 3.3.0 | BSD-2-Clause † | pkg:pub/pinyin@3.3.0 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,311 B；sha256 959dc353d2b2a953…；版权/说明：Copyright (c) 2018, Sky24n） |
| 35 | plugin_platform_interface | 2.1.8 | BSD-3-Clause † | pkg:pub/plugin_platform_interface@2.1.8 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,519 B；sha256 89519eca6f7b9529…；版权/说明：Copyright 2013 The Flutter Authors. All rights reserved.） |
| 36 | posix | 6.5.4 | MIT † | pkg:pub/posix@6.5.4 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,069 B；sha256 aaf6271abd048deb…；版权/说明：Copyright (c) 2020 Brett Sutton） |
| 37 | shelf | 1.4.3 | BSD-3-Clause † | pkg:pub/shelf@1.4.3 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,503 B；sha256 ff0b91d4f3c32b25…；版权/说明：Copyright 2014, the Dart project authors.） |
| 38 | shelf_router | 1.1.5 | Apache-2.0 † | pkg:pub/shelf_router@1.1.5 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（11,357 B；sha256 58d1e17ffe5109a7…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 39 | source_span | 1.10.2 | BSD-3-Clause † | pkg:pub/source_span@1.10.2 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,504 B；sha256 3c32b53167c7dae9…；版权/说明：Copyright 2014, the Dart project authors.） |
| 40 | sqlite3 | 2.9.4 | MIT † | pkg:pub/sqlite3@2.9.4 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,068 B；sha256 67e5d73a3a0c6e41…；版权/说明：Copyright (c) 2020 Simon Binder） |
| 41 | sqlite3_flutter_libs | 0.5.42 | MIT † | pkg:pub/sqlite3_flutter_libs@0.5.42 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,068 B；sha256 67e5d73a3a0c6e41…；版权/说明：Copyright (c) 2020 Simon Binder） |
| 42 | stack_trace | 1.12.2 | BSD-3-Clause † | pkg:pub/stack_trace@1.12.2 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,503 B；sha256 ff0b91d4f3c32b25…；版权/说明：Copyright 2014, the Dart project authors.） |
| 43 | stream_channel | 2.1.4 | BSD-3-Clause † | pkg:pub/stream_channel@2.1.4 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,504 B；sha256 ff15faa32a2e6381…；版权/说明：Copyright 2015, the Dart project authors.） |
| 44 | string_scanner | 1.4.1 | BSD-3-Clause † | pkg:pub/string_scanner@1.4.1 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,504 B；sha256 3c32b53167c7dae9…；版权/说明：Copyright 2014, the Dart project authors.） |
| 45 | term_glyph | 1.2.2 | BSD-3-Clause † | pkg:pub/term_glyph@1.2.2 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,504 B；sha256 ea97a7558a7bd7ce…；版权/说明：Copyright 2017, the Dart project authors.） |
| 46 | typed_data | 1.4.0 | BSD-3-Clause † | pkg:pub/typed_data@1.4.0 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,504 B；sha256 ff15faa32a2e6381…；版权/说明：Copyright 2015, the Dart project authors.） |
| 47 | unorm_dart | 0.3.4 | MIT † | pkg:pub/unorm_dart@0.3.4 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,088 B；sha256 8884fc22f0944465…；版权/说明：Copyright (c) 2018 Yasuhiro Shimizu <the.phantom.bane@gmail.com>） |
| 48 | vector_math | 2.4.3 | BSD-3-Clause † | pkg:pub/vector_math@2.4.3 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,497 B；sha256 420f7739f169097f…；版权/说明：Copyright 2013 The Flutter Authors） |
| 49 | web | 1.1.2 | BSD-3-Clause † | pkg:pub/web@1.1.2 | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,502 B；sha256 aa913ff50d7542eb…；版权/说明：Copyright 2023, the Dart project authors.） |

### 3.2 Flutter SDK 组件（sdk）（4 个）

† 标记同上。SDK 子包在 lockfile 中版本为 `0.0.0`；实际 Flutter SDK 版本见组件属性。许可证取自本地 Flutter SDK。

| # | 组件 | 版本 | 许可证 | 来源（purl 或本地来源） | 发布依赖图输入（锁文件） | 本地许可证文本摘要 |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | flutter | 0.0.0 | BSD-3-Clause † | 缺 purl；Flutter SDK 3.50.4 (https://github.com/flutter/flutter) | apps/pc/pubspec.lock（运行期依赖图可达） | packages/flutter/LICENSE（1,544 B；sha256 a3a9fd82f800a473…；版权/说明：Copyright 2014 The Flutter Authors. All rights reserved.） |
| 2 | flutter_localizations | 0.0.0 | BSD-3-Clause † | 缺 purl；Flutter SDK 3.50.4 (https://github.com/flutter/flutter) | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,544 B；sha256 a3a9fd82f800a473…；版权/说明：Copyright 2014 The Flutter Authors. All rights reserved.） |
| 3 | flutter_web_plugins | 0.0.0 | BSD-3-Clause † | 缺 purl；Flutter SDK 3.50.4 (https://github.com/flutter/flutter) | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,544 B；sha256 a3a9fd82f800a473…；版权/说明：Copyright 2014 The Flutter Authors. All rights reserved.） |
| 4 | sky_engine | 0.0.0 | Apache-2.0, BSD-3-Clause, BSL-1.0, CC0-1.0, ISC, MIT, Unicode-3.0, Zlib † | 缺 purl；Flutter SDK 3.50.4 (https://github.com/flutter/flutter) | apps/pc/pubspec.lock（运行期依赖图可达） | bin/cache/pkg/sky_engine/license（1,331,982 B；sha256 0d5050142d6b4605…；版权/说明：Copyright (c) 2017-2022 Advanced Micro Devices, Inc. All rights reserved.） |

### 3.3 项目自有 Dart 包（path，非第三方）（5 个）

适用仓库根 MIT LICENSE，不计入第三方数量。

| # | 组件 | 版本 | 许可证 | 来源（purl 或本地来源） | 发布依赖图输入（锁文件） | 本地许可证文本摘要 |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | pc_core | 0.0.1-s0.6 | MIT | 缺 purl；path: services/pc_core | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,067 B；sha256 acc682031ccb454e…；版权/说明：Copyright (c) 2026 a845742985） |
| 2 | pm_bridge | 0.0.1 | MIT | 缺 purl；path: apps/pc/rust_builder | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,067 B；sha256 acc682031ccb454e…；版权/说明：Copyright (c) 2026 a845742985） |
| 3 | pm_contract | 0.1.0-s3.02 | MIT | 缺 purl；path: packages/pm_contract | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,067 B；sha256 acc682031ccb454e…；版权/说明：Copyright (c) 2026 a845742985） |
| 4 | pm_domain | 0.0.2-s2.02 | MIT | 缺 purl；path: packages/pm_domain | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,067 B；sha256 acc682031ccb454e…；版权/说明：Copyright (c) 2026 a845742985） |
| 5 | pm_update | 0.1.0 | MIT | 缺 purl；path: packages/pm_update | apps/pc/pubspec.lock（运行期依赖图可达） | LICENSE（1,067 B；sha256 acc682031ccb454e…；版权/说明：Copyright (c) 2026 a845742985） |

## 4. Rust 组件

### 4.1 crates.io 第三方 crates（registry）（85 个）

许可证为 Cargo.toml 的 `license` 字段（SPDX 风格；斜杠写法在 SBOM 中规范化为 `OR`）；‡ 表示由 `license-file` 指定文件的文本自动识别（启发式）。

| # | 组件 | 版本 | 许可证 | 来源（purl 或本地来源） | 发布依赖图输入（锁文件） | 本地许可证文本摘要 |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | adler2 | 2.0.1 | 0BSD OR MIT OR Apache-2.0 | pkg:cargo/adler2@2.0.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-0BSD（665 B；sha256 861399f8c21c042b…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-APACHE（10,860 B；sha256 8ada45cd9f843acf…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,023 B；sha256 23f18e03dc49df91…；版权/说明：未找到版权行（需查看源码头/AUTHORS… |
| 2 | allo-isolate | 0.1.27 | Apache-2.0 ‡ | pkg:cargo/allo-isolate@0.1.27 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（11,357 B；sha256 c71d239df91726fc…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 3 | anyhow | 1.0.105 | MIT OR Apache-2.0 | pkg:cargo/anyhow@1.0.105 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（9,723 B；sha256 62c7a1e35f564068…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,023 B；sha256 23f18e03dc49df91…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 4 | atomic | 0.5.3 | Apache-2.0 OR MIT | pkg:cargo/atomic@0.5.3 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,847 B；sha256 a60eea8175145316…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,071 B；sha256 c9a75f18b9ab2927…；版权/说明：Copyright (c) 2016 The Rust Project Developers） |
| 5 | backtrace | 0.3.69 | MIT OR Apache-2.0 | pkg:cargo/backtrace@0.3.69 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,847 B；sha256 a60eea8175145316…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,057 B；sha256 378f5840b258e277…；版权/说明：Copyright (c) 2014 Alex Crichton） |
| 6 | bitflags | 2.11.0 | MIT OR Apache-2.0 | pkg:cargo/bitflags@2.11.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,847 B；sha256 a60eea8175145316…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,071 B；sha256 6485b8ed310d3f03…；版权/说明：Copyright (c) 2014 The Rust Project Developers） |
| 7 | block-buffer | 0.10.4 | MIT OR Apache-2.0 | pkg:cargo/block-buffer@0.10.4 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,849 B；sha256 a9040321c3712d8f…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,082 B；sha256 d5c22aa3118d240e…；版权/说明：Copyright (c) 2018-2019 The RustCrypto Project Developers） |
| 8 | bytemuck | 1.14.0 | Zlib OR Apache-2.0 OR MIT | pkg:cargo/bytemuck@1.14.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,459 B；sha256 870e20c217d15bcf…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,119 B；sha256 0b2d108c9c686a74…；版权/说明：Copyright (c) 2019 Daniel "Lokathor" Gee.）；LICENSE-ZLIB（862 B；sha256 682b4c81b85e83ce…；版权/说明：Copyright (c) 2019… |
| 9 | byteorder | 1.5.1 | Unlicense OR MIT | pkg:cargo/byteorder@1.5.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | COPYING（126 B；sha256 01c266bced4a434d…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,081 B；sha256 0f96a83840e146e4…；版权/说明：Copyright (c) 2015 Andrew Gallant）；UNLICENSE（1,211 B；sha256 7e12e5df4bae12cb…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人… |
| 10 | cfg-if | 1.0.0 | MIT OR Apache-2.0 | pkg:cargo/cfg-if@1.0.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,847 B；sha256 a60eea8175145316…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,057 B；sha256 378f5840b258e277…；版权/说明：Copyright (c) 2014 Alex Crichton） |
| 11 | cpal | 0.18.2 | Apache-2.0 | pkg:cargo/cpal@0.18.2 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（11,357 B；sha256 c71d239df91726fc…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 12 | crc32fast | 1.5.6 | MIT OR Apache-2.0 | pkg:cargo/crc32fast@1.5.6 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（11,358 B；sha256 c6596eb7be8581c1…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,097 B；sha256 61d383b05b87d78f…；版权/说明：Copyright (c) 2018 Sam Rijs, Alex Crichton and contributors） |
| 13 | crypto-common | 0.1.6 | MIT OR Apache-2.0 | pkg:cargo/crypto-common@0.1.6 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,849 B；sha256 a9040321c3712d8f…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,065 B；sha256 3521672491a34794…；版权/说明：Copyright (c) 2021 RustCrypto Developers） |
| 14 | dart-sys | 4.1.5 | MIT OR Apache-2.0 | pkg:cargo/dart-sys@4.1.5 | apps/pc/rust/Cargo.lock（normal 依赖可达） | Cargo.toml 声明许可证；本地无独立 LICENSE 文件 |
| 15 | dasp_sample | 0.11.0 | MIT OR Apache-2.0 | pkg:cargo/dasp_sample@0.11.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | Cargo.toml 声明许可证；本地无独立 LICENSE 文件 |
| 16 | data-encoding | 2.11.1 | MIT | pkg:cargo/data-encoding@2.11.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（1,121 B；sha256 b68ad1a3367b8254…；版权/说明：Copyright (c) 2015-2020 Julien Cretin） |
| 17 | delegate-attr | 0.3.0 | MIT | pkg:cargo/delegate-attr@0.3.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（1,055 B；sha256 2188e6ceaf8d2214…；版权/说明：Copyright (c) 2020 Xidorn Quan） |
| 18 | digest | 0.10.7 | MIT OR Apache-2.0 | pkg:cargo/digest@0.10.7 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,849 B；sha256 a9040321c3712d8f…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,057 B；sha256 9e0dfd2dd4173a53…；版权/说明：Copyright (c) 2017 Artyom Pavlov） |
| 19 | extended | 0.1.0 | MIT | pkg:cargo/extended@0.1.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE.txt（1,052 B；sha256 25a0874d15e7c834…；版权/说明：Copyright 2022 Dietrich Epp） |
| 20 | flate2 | 1.1.11 | MIT OR Apache-2.0 | pkg:cargo/flate2@1.1.11 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,847 B；sha256 a60eea8175145316…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,062 B；sha256 025436edff4cfcdd…；版权/说明：Copyright (c) 2014-2026 Alex Crichton） |
| 21 | flutter_rust_bridge | 2.13.0 | MIT | pkg:cargo/flutter_rust_bridge@2.13.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | Cargo.toml 声明许可证；本地无独立 LICENSE 文件 |
| 22 | flutter_rust_bridge_macros | 2.13.0 | MIT | pkg:cargo/flutter_rust_bridge_macros@2.13.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | Cargo.toml 声明许可证；本地无独立 LICENSE 文件 |
| 23 | futures | 0.3.29 | MIT OR Apache-2.0 | pkg:cargo/futures@0.3.29 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,874 B；sha256 275c491d6d116055…；版权/说明：Copyright (c) 2016 Alex Crichton）；LICENSE-MIT（1,094 B；sha256 6652c868f35dfe5e…；版权/说明：Copyright (c) 2016 Alex Crichton） |
| 24 | futures-channel | 0.3.29 | MIT OR Apache-2.0 | pkg:cargo/futures-channel@0.3.29 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,874 B；sha256 275c491d6d116055…；版权/说明：Copyright (c) 2016 Alex Crichton）；LICENSE-MIT（1,094 B；sha256 6652c868f35dfe5e…；版权/说明：Copyright (c) 2016 Alex Crichton） |
| 25 | futures-core | 0.3.29 | MIT OR Apache-2.0 | pkg:cargo/futures-core@0.3.29 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,874 B；sha256 275c491d6d116055…；版权/说明：Copyright (c) 2016 Alex Crichton）；LICENSE-MIT（1,094 B；sha256 6652c868f35dfe5e…；版权/说明：Copyright (c) 2016 Alex Crichton） |
| 26 | futures-executor | 0.3.29 | MIT OR Apache-2.0 | pkg:cargo/futures-executor@0.3.29 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,874 B；sha256 275c491d6d116055…；版权/说明：Copyright (c) 2016 Alex Crichton）；LICENSE-MIT（1,094 B；sha256 6652c868f35dfe5e…；版权/说明：Copyright (c) 2016 Alex Crichton） |
| 27 | futures-io | 0.3.29 | MIT OR Apache-2.0 | pkg:cargo/futures-io@0.3.29 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,874 B；sha256 275c491d6d116055…；版权/说明：Copyright (c) 2016 Alex Crichton）；LICENSE-MIT（1,094 B；sha256 6652c868f35dfe5e…；版权/说明：Copyright (c) 2016 Alex Crichton） |
| 28 | futures-macro | 0.3.29 | MIT OR Apache-2.0 | pkg:cargo/futures-macro@0.3.29 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,874 B；sha256 275c491d6d116055…；版权/说明：Copyright (c) 2016 Alex Crichton）；LICENSE-MIT（1,094 B；sha256 6652c868f35dfe5e…；版权/说明：Copyright (c) 2016 Alex Crichton） |
| 29 | futures-sink | 0.3.29 | MIT OR Apache-2.0 | pkg:cargo/futures-sink@0.3.29 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,874 B；sha256 275c491d6d116055…；版权/说明：Copyright (c) 2016 Alex Crichton）；LICENSE-MIT（1,094 B；sha256 6652c868f35dfe5e…；版权/说明：Copyright (c) 2016 Alex Crichton） |
| 30 | futures-task | 0.3.29 | MIT OR Apache-2.0 | pkg:cargo/futures-task@0.3.29 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,874 B；sha256 275c491d6d116055…；版权/说明：Copyright (c) 2016 Alex Crichton）；LICENSE-MIT（1,094 B；sha256 6652c868f35dfe5e…；版权/说明：Copyright (c) 2016 Alex Crichton） |
| 31 | futures-util | 0.3.29 | MIT OR Apache-2.0 | pkg:cargo/futures-util@0.3.29 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,874 B；sha256 275c491d6d116055…；版权/说明：Copyright (c) 2016 Alex Crichton）；LICENSE-MIT（1,094 B；sha256 6652c868f35dfe5e…；版权/说明：Copyright (c) 2016 Alex Crichton） |
| 32 | generic-array | 0.14.7 | MIT | pkg:cargo/generic-array@0.14.7 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（1,107 B；sha256 c09aae9d3c77b531…；版权/说明：Copyright (c) 2015 Bartłomiej Kamiński） |
| 33 | hex | 0.4.3 | MIT OR Apache-2.0 | pkg:cargo/hex@0.4.3 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（11,358 B；sha256 c6596eb7be8581c1…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,125 B；sha256 f7bdb3426d045cd5…；版权/说明：Copyright (c) 2013-2014 The Rust Project Developers.） |
| 34 | itoa | 1.0.19 | MIT OR Apache-2.0 | pkg:cargo/itoa@1.0.19 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（9,723 B；sha256 62c7a1e35f564068…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,023 B；sha256 23f18e03dc49df91…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 35 | lazy_static | 1.4.0 | MIT OR Apache-2.0 | pkg:cargo/lazy_static@1.4.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,847 B；sha256 a60eea8175145316…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,071 B；sha256 0621878e61f0d0fd…；版权/说明：Copyright (c) 2010 The Rust Project Developers） |
| 36 | lofty | 0.26.0 | MIT OR Apache-2.0 | pkg:cargo/lofty@0.26.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | Cargo.toml 声明许可证；本地无独立 LICENSE 文件 |
| 37 | lofty_attr | 0.14.0 | MIT OR Apache-2.0 | pkg:cargo/lofty_attr@0.14.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | Cargo.toml 声明许可证；本地无独立 LICENSE 文件 |
| 38 | log | 0.4.35 | MIT OR Apache-2.0 | pkg:cargo/log@0.4.35 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,847 B；sha256 a60eea8175145316…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,071 B；sha256 6485b8ed310d3f03…；版权/说明：Copyright (c) 2014 The Rust Project Developers） |
| 39 | md-5 | 0.10.6 | MIT OR Apache-2.0 | pkg:cargo/md-5@0.10.6 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,849 B；sha256 a9040321c3712d8f…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,138 B；sha256 b4eb00df6e2a4d22…；版权/说明：Copyright (c) 2006-2009 Graydon Hoare） |
| 40 | memchr | 2.6.4 | Unlicense OR MIT | pkg:cargo/memchr@2.6.4 | apps/pc/rust/Cargo.lock（normal 依赖可达） | COPYING（126 B；sha256 01c266bced4a434d…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,081 B；sha256 0f96a83840e146e4…；版权/说明：Copyright (c) 2015 Andrew Gallant）；UNLICENSE（1,211 B；sha256 7e12e5df4bae12cb…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人… |
| 41 | miniz_oxide | 0.9.1 | MIT OR Zlib OR Apache-2.0 | pkg:cargo/miniz_oxide@0.9.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（1,213 B；sha256 4108245a1f2df9d4…；版权/说明：Copyright 2013-2014 RAD Game Tools and Valve Software）；LICENSE-APACHE.md（10,174 B；sha256 0d542e0c8804e39a…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT.md（1,212 B；sha256 799e9ca9d179295e…；版权/说明：Copy… |
| 42 | num-complex | 0.4.6 | MIT OR Apache-2.0 | pkg:cargo/num-complex@0.4.6 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,847 B；sha256 a60eea8175145316…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,071 B；sha256 6485b8ed310d3f03…；版权/说明：Copyright (c) 2014 The Rust Project Developers） |
| 43 | num-traits | 0.2.19 | MIT OR Apache-2.0 | pkg:cargo/num-traits@0.2.19 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,847 B；sha256 a60eea8175145316…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,071 B；sha256 6485b8ed310d3f03…；版权/说明：Copyright (c) 2014 The Rust Project Developers） |
| 44 | num_cpus | 1.16.0 | MIT OR Apache-2.0 | pkg:cargo/num_cpus@1.16.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,847 B；sha256 a60eea8175145316…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,044 B；sha256 0593d22d122d4bfe…；版权/说明：Copyright (c) 2015） |
| 45 | ogg_pager | 0.8.0 | MIT OR Apache-2.0 | pkg:cargo/ogg_pager@0.8.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | Cargo.toml 声明许可证；本地无独立 LICENSE 文件 |
| 46 | paste | 1.0.15 | MIT OR Apache-2.0 | pkg:cargo/paste@1.0.15 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（9,723 B；sha256 62c7a1e35f564068…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,023 B；sha256 23f18e03dc49df91…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 47 | pin-project-lite | 0.2.13 | Apache-2.0 OR MIT | pkg:cargo/pin-project-lite@0.2.13 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,174 B；sha256 0d542e0c8804e39a…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,023 B；sha256 23f18e03dc49df91…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 48 | pin-utils | 0.1.0 | MIT OR Apache-2.0 | pkg:cargo/pin-utils@0.1.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,841 B；sha256 a4db788775cb25f2…；版权/说明：Copyright 2018 The pin-utils authors）；LICENSE-MIT（1,065 B；sha256 28802412d2bfbafe…；版权/说明：Copyright (c) 2018 The pin-utils authors） |
| 49 | portable-atomic | 1.13.1 | Apache-2.0 OR MIT | pkg:cargo/portable-atomic@1.13.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,174 B；sha256 0d542e0c8804e39a…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,023 B；sha256 23f18e03dc49df91…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 50 | proc-macro2 | 1.0.107 | MIT OR Apache-2.0 | pkg:cargo/proc-macro2@1.0.107 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（9,723 B；sha256 62c7a1e35f564068…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,023 B；sha256 23f18e03dc49df91…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 51 | quote | 1.0.47 | MIT OR Apache-2.0 | pkg:cargo/quote@1.0.47 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（9,723 B；sha256 62c7a1e35f564068…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,023 B；sha256 23f18e03dc49df91…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 52 | regex-lite | 0.1.9 | MIT OR Apache-2.0 | pkg:cargo/regex-lite@0.1.9 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,847 B；sha256 a60eea8175145316…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,071 B；sha256 6485b8ed310d3f03…；版权/说明：Copyright (c) 2014 The Rust Project Developers） |
| 53 | rustc-demangle | 0.1.23 | MIT OR Apache-2.0 | pkg:cargo/rustc-demangle@0.1.23 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,847 B；sha256 a60eea8175145316…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,057 B；sha256 378f5840b258e277…；版权/说明：Copyright (c) 2014 Alex Crichton） |
| 54 | serde_core | 1.0.230 | MIT OR Apache-2.0 | pkg:cargo/serde_core@1.0.230 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（9,723 B；sha256 62c7a1e35f564068…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,023 B；sha256 23f18e03dc49df91…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 55 | serde_json | 1.0.157 | MIT OR Apache-2.0 | pkg:cargo/serde_json@1.0.157 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（9,723 B；sha256 62c7a1e35f564068…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,023 B；sha256 23f18e03dc49df91…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 56 | simd-adler32 | 0.3.10 | MIT | pkg:cargo/simd-adler32@0.3.10 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE.md（1,078 B；sha256 42a35170233e83e1…；版权/说明：Copyright (c) [2021] [Marvin Countryman]） |
| 57 | slab | 0.4.9 | MIT | pkg:cargo/slab@0.4.9 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（1,055 B；sha256 8ce0830173fdac60…；版权/说明：Copyright (c) 2019 Carl Lerche） |
| 58 | smallvec | 1.15.1 | MIT OR Apache-2.0 | pkg:cargo/smallvec@1.15.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,847 B；sha256 a60eea8175145316…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,072 B；sha256 0b28172679e0009b…；版权/说明：Copyright (c) 2018 The Servo Project Developers） |
| 59 | symphonia | 0.6.1 | MPL-2.0 | pkg:cargo/symphonia@0.6.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（16,725 B；sha256 c76f740d1521b9be…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 60 | symphonia-bundle-flac | 0.6.1 | MPL-2.0 | pkg:cargo/symphonia-bundle-flac@0.6.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（16,725 B；sha256 c76f740d1521b9be…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 61 | symphonia-bundle-mp3 | 0.6.1 | MPL-2.0 | pkg:cargo/symphonia-bundle-mp3@0.6.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（16,725 B；sha256 c76f740d1521b9be…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 62 | symphonia-codec-pcm | 0.6.1 | MPL-2.0 | pkg:cargo/symphonia-codec-pcm@0.6.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（16,725 B；sha256 c76f740d1521b9be…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 63 | symphonia-common | 0.6.1 | MPL-2.0 | pkg:cargo/symphonia-common@0.6.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（16,725 B；sha256 c76f740d1521b9be…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 64 | symphonia-core | 0.6.1 | MPL-2.0 | pkg:cargo/symphonia-core@0.6.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（16,725 B；sha256 c76f740d1521b9be…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 65 | symphonia-format-riff | 0.6.1 | MPL-2.0 | pkg:cargo/symphonia-format-riff@0.6.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（16,725 B；sha256 c76f740d1521b9be…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 66 | symphonia-metadata | 0.6.1 | MPL-2.0 | pkg:cargo/symphonia-metadata@0.6.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（16,725 B；sha256 c76f740d1521b9be…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 67 | syn | 2.0.119 | MIT OR Apache-2.0 | pkg:cargo/syn@2.0.119 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（9,723 B；sha256 62c7a1e35f564068…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,023 B；sha256 23f18e03dc49df91…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 68 | syn | 3.0.10 | MIT OR Apache-2.0 | pkg:cargo/syn@3.0.10 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（9,723 B；sha256 62c7a1e35f564068…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,023 B；sha256 23f18e03dc49df91…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 69 | threadpool | 1.8.1 | MIT OR Apache-2.0 | pkg:cargo/threadpool@1.8.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（10,847 B；sha256 a60eea8175145316…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,071 B；sha256 6485b8ed310d3f03…；版权/说明：Copyright (c) 2014 The Rust Project Developers） |
| 70 | tokio | 1.34.0 | MIT | pkg:cargo/tokio@1.34.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（1,062 B；sha256 1a594f153f129c2d…；版权/说明：Copyright (c) 2023 Tokio Contributors） |
| 71 | typenum | 1.17.0 | MIT OR Apache-2.0 | pkg:cargo/typenum@1.17.0 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（17 B；sha256 db11fec9946737df…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-APACHE（10,835 B；sha256 516b24e051bf5630…；版权/说明：Copyright 2014 Paho Lurie-Gregg）；LICENSE-MIT（1,083 B；sha256 a825bd853ab71619…；版权/说明：Copyright (c) 2014 Paho Lurie-Gregg） |
| 72 | unicode-ident | 1.0.12 | (MIT OR Apache-2.0) AND Unicode-DFS-2016 | pkg:cargo/unicode-ident@1.0.12 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-APACHE（9,723 B；sha256 62c7a1e35f564068…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-MIT（1,023 B；sha256 23f18e03dc49df91…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；LICENSE-UNICODE（2,315 B；sha256 68f5b9f5ea36881a…；版权/说明：Copyright © 1991-… |
| 73 | windows | 0.62.2 | MIT OR Apache-2.0 | pkg:cargo/windows@0.62.2 | apps/pc/rust/Cargo.lock（normal 依赖可达） | license-apache-2.0（11,351 B；sha256 c16f8dcf1a368b83…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；license-mit（1,141 B；sha256 c2cfccb812fe4821…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 74 | windows-collections | 0.3.2 | MIT OR Apache-2.0 | pkg:cargo/windows-collections@0.3.2 | apps/pc/rust/Cargo.lock（normal 依赖可达） | license-apache-2.0（11,351 B；sha256 c16f8dcf1a368b83…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；license-mit（1,141 B；sha256 c2cfccb812fe4821…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 75 | windows-core | 0.62.2 | MIT OR Apache-2.0 | pkg:cargo/windows-core@0.62.2 | apps/pc/rust/Cargo.lock（normal 依赖可达） | license-apache-2.0（11,351 B；sha256 c16f8dcf1a368b83…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；license-mit（1,141 B；sha256 c2cfccb812fe4821…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 76 | windows-future | 0.3.2 | MIT OR Apache-2.0 | pkg:cargo/windows-future@0.3.2 | apps/pc/rust/Cargo.lock（normal 依赖可达） | license-apache-2.0（11,351 B；sha256 c16f8dcf1a368b83…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；license-mit（1,141 B；sha256 c2cfccb812fe4821…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 77 | windows-implement | 0.60.2 | MIT OR Apache-2.0 | pkg:cargo/windows-implement@0.60.2 | apps/pc/rust/Cargo.lock（normal 依赖可达） | license-apache-2.0（11,351 B；sha256 c16f8dcf1a368b83…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；license-mit（1,141 B；sha256 c2cfccb812fe4821…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 78 | windows-interface | 0.59.3 | MIT OR Apache-2.0 | pkg:cargo/windows-interface@0.59.3 | apps/pc/rust/Cargo.lock（normal 依赖可达） | license-apache-2.0（11,351 B；sha256 c16f8dcf1a368b83…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；license-mit（1,141 B；sha256 c2cfccb812fe4821…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 79 | windows-link | 0.2.1 | MIT OR Apache-2.0 | pkg:cargo/windows-link@0.2.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | license-apache-2.0（11,351 B；sha256 c16f8dcf1a368b83…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；license-mit（1,141 B；sha256 c2cfccb812fe4821…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 80 | windows-numerics | 0.3.1 | MIT OR Apache-2.0 | pkg:cargo/windows-numerics@0.3.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | license-apache-2.0（11,351 B；sha256 c16f8dcf1a368b83…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；license-mit（1,141 B；sha256 c2cfccb812fe4821…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 81 | windows-result | 0.4.1 | MIT OR Apache-2.0 | pkg:cargo/windows-result@0.4.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | license-apache-2.0（11,351 B；sha256 c16f8dcf1a368b83…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；license-mit（1,141 B；sha256 c2cfccb812fe4821…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 82 | windows-strings | 0.5.1 | MIT OR Apache-2.0 | pkg:cargo/windows-strings@0.5.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | license-apache-2.0（11,351 B；sha256 c16f8dcf1a368b83…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；license-mit（1,141 B；sha256 c2cfccb812fe4821…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 83 | windows-threading | 0.2.1 | MIT OR Apache-2.0 | pkg:cargo/windows-threading@0.2.1 | apps/pc/rust/Cargo.lock（normal 依赖可达） | license-apache-2.0（11,351 B；sha256 c16f8dcf1a368b83…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人））；license-mit（1,141 B；sha256 c2cfccb812fe4821…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |
| 84 | zlib-rs | 0.6.10 | Zlib | pkg:cargo/zlib-rs@0.6.10 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（856 B；sha256 e72111c52b7d96eb…；版权/说明：(C) 2024 Trifecta Tech Foundation） |
| 85 | zmij | 1.0.23 | MIT | pkg:cargo/zmij@1.0.23 | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE-MIT（1,023 B；sha256 23f18e03dc49df91…；版权/说明：未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）） |

### 4.2 项目自有 Rust crate（local）（2 个）

发布依赖图中无 `source` 的本地 crate（root 与路径依赖成员），适用仓库根 MIT LICENSE，不计入第三方数量。

| # | 组件 | 版本 | 许可证 | 来源（purl 或本地来源） | 发布依赖图输入（锁文件） | 本地许可证文本摘要 |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | pm-audio | 0.1.0 | MIT | 缺 purl；Cargo workspace package (local path) | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（1,067 B；sha256 acc682031ccb454e…；版权/说明：Copyright (c) 2026 a845742985） |
| 2 | pm_bridge | 0.1.0 | MIT | 缺 purl；Cargo workspace package (local path) | apps/pc/rust/Cargo.lock（normal 依赖可达） | LICENSE（1,067 B；sha256 acc682031ccb454e…；版权/说明：Copyright (c) 2026 a845742985） |

## 5. UNRESOLVED 清单

**UNRESOLVED 数量：0**

未发现 UNRESOLVED 组件：所有纳入的组件都能从本地缓存确定许可证标识或表达式。

> 仍需人工复核 Dart 文本识别结果与 Flutter SDK 合并声明的覆盖范围；`--strict` 会在 UNRESOLVED 数量大于 0 时阻断发布。0 个 UNRESOLVED 不等于法律审查完成。

## 6. 许可证风险扫描（GPL / copyleft）

- GPL/AGPL/LGPL/SSPL/nonfree 表达式扫描（仅针对已解析的 Dart/Rust 组件）：**未检出**。
- 文件级/弱 copyleft（MPL 等）：**8 个组件** — symphonia 0.6.1、symphonia-bundle-flac 0.6.1、symphonia-bundle-mp3 0.6.1、symphonia-codec-pcm 0.6.1、symphonia-common 0.6.1、symphonia-core 0.6.1、symphonia-format-riff 0.6.1、symphonia-metadata 0.6.1。MPL-2.0 不是 GPL；分发二进制时需按相应许可证提供被覆盖文件的源码、许可证文本与修改说明（如适用），并保留版权声明。
- 原始许可证文本 GPL 原文扫描（GPL-family 许可正文、SSPL、Business Source License、Commons Clause）：**未发现白名单外命中**。MPL-2.0 文本中的 GPL/LGPL 引用（secondary licenses）按白名单跳过。
- 非阻断提示（仅标识符提及，需人工复核，不单独构成 GPL 组件）：`sky_engine@0.0.0` / `bin/cache/pkg/sky_engine/license` [GPL-family identifier mention]。例如 LLVM Exception、MPL 兼容条款等文本可能提到 GPLv2/GPL 字样；本次由 `--strict` 允许通过但记录在案。
- 本扫描只针对 Dart/Rust 组件清单，不覆盖 FFmpeg sidecar（见 §7）与 Android Gradle/Maven 依赖；自动识别结果仍需人工复核，不能替代法律意见。

## 7. FFmpeg（LGPL）合规声明

**当前状态：材料齐全并通过实际二进制/哈希交叉校验（仍需发布前人工复核）（`ok`）**

> 本节由脚本读取 FFmpeg 合规材料元数据并核对本地文件后生成；状态是工程检查结果，不是法律意见。发布前仍需所有者复核。

- FFmpeg 许可证构成：上游多数文件为 LGPL-2.1+，部分可选文件为 GPL；本项目**只接受 LGPL 兼容构建**，不启用 GPL/nonfree；`version3`/LGPLv3 需所有者单独确认。
- 材料目录：由 `--ffmpeg-compliance-dir` 指定（默认指向本机工具链的 `ffmpeg-sidecar/compliance`）；本节所有相对路径以该材料目录或其父目录为基准。
- 已读取元数据文件：`manifest.json`（sha256 `fd7ec25ac90a9433ba288b72339c9460f751efffcb4bf425ca26ff50b4b46b99`）。

| 项目 | 内容 |
| --- | --- |
| 构建元数据标识 | personal-music FFmpeg sidecar / S2-01 phase 1 |
| 版本 | 9.1 |
| 版本一致性核验 | PASS — manifest=9.1；config/ffmpeg-version.txt=9.1；source tree=ffmpeg-9.1；source archive=ffmpeg-9.1.tar.xz；live -version=ffmpeg:9.1, ffprobe:9.1 |
| 实际二进制 -version | PASS — ffmpeg -version=9.1（bin/ffmpeg.exe）；ffprobe -version=9.1（bin/ffprobe.exe） |
| 许可证（元数据声明） | LGPL-2.1-or-later (GPL, nonfree, version3 disabled) |
| 构建时间（UTC） | 2026-12-28T02:53:59Z |
| 启用解码器 | ape, opus |
| 启用解复用器 | ape, ogg |
| 启用编码器 | pcm_s16le, pcm_f32le |
| 启用复用器 | pcm_s16le (format s16le), pcm_f32le (format f32le), wav |
| 启用协议 | file, pipe |
| 二进制 | bin/ffmpeg.exe（2,935,296 B；sha256 88fae6abc7d4fe1d71b7c263ccc2bfadcdc2c9ba2b0ec2cb0a6f3c26d52d52ee）；bin/ffprobe.exe（2,712,064 B；sha256 263767a37bed72b1706fd6f74eeae5c0919374d116342c96335ec81e8f826a1d） |
| 可重链接材料（元数据声明） | compliance/source/ffmpeg-9.1 (full build tree), compliance/relink (libs, headers, link commands, relink script) |
| 源码归档（元数据声明） | compliance/source/ffmpeg-9.1.tar.xz (sha256 1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433) |
| 合规说明文件（元数据声明） | compliance/README.md |
| 源码归档实际哈希 | compliance/source/ffmpeg-9.1.tar.xz；sha256 1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433 |
| 构建树/重链接材料统计 | objects=377；headers=143；static_libs=6 |
| 纳入 SBOM components | 是 — `ffmpeg-sidecar@9.1`（组件含 ffmpeg.exe/ffprobe.exe 的 SHA-256、LGPL-2.1-or-later 表达式、来源与材料属性） |
| 本地源码候选（仅目录线索） | `compliance/source/ffmpeg-9.1/`（RELEASE=9.1；configure=有；COPYING.LGPLv2.1=有） |

构建 configure 记录：

```text
./configure --prefix=/d/toolchains/ffmpeg-sidecar/build/install --arch=x86_64 --target-os=mingw32 --enable-static --disable-shared --disable-gpl --disable-nonfree --disable-version3 --disable-programs --enable-ffmpeg --enable-ffprobe --disable-doc --disable-network --disable-autodetect --disable-iconv --disable-zlib --disable-bzlib --disable-lzma --disable-avdevice --disable-everything --enable-protocol=file,pipe --enable-demuxer=ape,ogg --enable-decoder=ape,opus --enable-parser=opus --enable-muxer=pcm_s16le,pcm_f32le,wav --enable-encoder=pcm_s16le,pcm_f32le --enable-filter=aresample --extra-ldflags='-static -Wl,--no-insert-timestamp'
```

### 7.1 自动检查（本地元数据与文件）

| 检查项 | 结果 | 说明 |
| --- | --- | --- |
| 构建元数据（manifest / ffmpeg-compliance） | PASS | 已读取 manifest.json；sha256 fd7ec25ac90a9433ba288b72339c9460f751efffcb4bf425ca26ff50b4b46b99 |
| 版本一致性（manifest / 构建版本记录 / 源码树 / 源码归档 / 实际二进制） | PASS | manifest=9.1；config/ffmpeg-version.txt=9.1；source tree=ffmpeg-9.1；source archive=ffmpeg-9.1.tar.xz；live -version=ffmpeg:9.1, ffprobe:9.1 |
| configure 记录 | PASS | ./configure --prefix=/d/toolchains/ffmpeg-sidecar/build/install --arch=x86_64 --target-os=mingw32 --enable-static --disable-shared --disable-gpl --disable-nonfree --disable-version3 --disable-programs --enable-ffmpeg --enable-ffprobe --disable-doc --disable-network --disable-autodetect --disable-iconv --disable-zlib --disable-bzlib --disable-lzma --disable-avdevice --disable-everything --enable-protocol=file,pipe --enable-demuxer=ape,ogg --enable-decoder=ape,opus --enable-parser=opus --enable-muxer=pcm_s16le,pcm_f32le,wav --enable-encoder=pcm_s16le,pcm_f32le --enable-filter=aresample --extra-ldflags='-static -Wl,--no-insert-timestamp' |
| 许可证核验（仅 LGPL；禁止 GPL/nonfree/version3） | PASS | config.h: CONFIG_GPL=0；config.h: CONFIG_NONFREE=0；config.h: CONFIG_VERSION3=0；ffmpeg -version 含 --disable-gpl/--disable-nonfree/--disable-version3 |
| PC 二进制（manifest 必填 sha256/bytes 并匹配实际文件） | PASS | bin/ffmpeg.exe（2,935,296 B；sha256 88fae6abc7d4fe1d71b7c263ccc2bfadcdc2c9ba2b0ec2cb0a6f3c26d52d52ee）；bin/ffprobe.exe（2,712,064 B；sha256 263767a37bed72b1706fd6f74eeae5c0919374d116342c96335ec81e8f826a1d） |
| 实际二进制 -version（ffmpeg.exe / ffprobe.exe） | PASS | ffmpeg -version=9.1（bin/ffmpeg.exe）；ffprobe -version=9.1（bin/ffprobe.exe） |
| 构建配置、日志与 README（非空） | PASS | 12 项配置/日志/README 存在且非空 |
| LGPL 许可证文本 | PASS | compliance/licenses/LICENSE.md、COPYING.LGPLv2.1 已提供 |
| 可重链接材料（静态 exe 也需） | PASS | 可重链接脚本 compliance/relink/relink-ffmpeg.sh（562 B）；精确链接命令 compliance/relink/ffmpeg-link-command.txt（2,174 B）；静态库 6 个（libavcodec.a, libavfilter.a, libavformat.a, libavutil.a, libswresample.a, libswscale.a）；头文件 143 个（compliance/relink/include）；unstripped 二进制 2 个：ffmpeg_g.exe, ffprobe_g.exe；manifest 声明：compliance/source/ffmpeg-9.1 (full build tree), compliance/relink (libs, headers, link commands, relink script) |
| 对应源码与源码归档哈希 | PASS | 源码树 source/ffmpeg-9.1（含 configure；.o 377 个；libavcodec.a 存在）；源码归档 compliance/source/ffmpeg-9.1.tar.xz（12,557,532 B；sha256 1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433） |
| SHA256SUMS.txt 交叉校验（manifest/二进制/源码/材料） | PASS | SHA256SUMS.txt 校验 51 条 全部匹配（含 manifest、二进制、源码归档与材料文件） |

检查结论：manifest 声明 FFmpeg 9.1 为 LGPL-2.1-or-later；`config/ffmpeg-version.txt`、源码树/归档名与实际 `ffmpeg.exe`/`ffprobe.exe -version` 输出的版本一致；`configure`、`config.h` 与版本输出证据显示 `--disable-gpl --disable-nonfree --disable-version3`；二进制大小/SHA-256 与 manifest 及 `SHA256SUMS.txt` 逐项匹配；未启用 GPL/nonfree/version3。

### 7.2 许可证政策与发布要求

- FFmpeg 只接受 **LGPL 兼容构建**（当前目标为 LGPL-2.1-or-later）；不得启用 GPL/nonfree；`version3`/LGPLv3 需所有者单独确认并重新生成声明。
- PC sidecar 虽是独立进程，但本构建声明为静态链接（`--enable-static --disable-shared`）；静态链接的 `ffmpeg.exe`/`ffprobe.exe` 同样必须随附可重链接材料和对应源码，不接受仅“书面要约”。
- 可重链接材料应包含：完整源码与构建树（`compliance/source/ffmpeg-<版本>/`）、静态库与头文件（`compliance/relink/libs/`、`compliance/relink/include/`）、精确链接命令（`compliance/relink/ffmpeg-link-command.txt`）、重链接脚本（`compliance/relink/relink-ffmpeg.sh`）、configure 参数与构建日志（`compliance/config/`）、许可证文本（`compliance/licenses/`）。
- 发布包与发布说明必须标明 FFmpeg 版本、configure、启用的解码器/解复用器等组件、源码获取方式，并随附 LGPL 全文（附录 B）与本声明 §7；材料不足时不得发布。
- Android Media3 FFmpeg 扩展若启用，为静态链接，须另行收集并提供可重链接材料，并并入本声明与 SBOM；本节的 `--ffmpeg-compliance-dir` 只覆盖 PC sidecar。
- 上游材料包可能附带 `COPYING.GPLv2`/`COPYING.GPLv3` 文件；它们是 FFmpeg 源码树的组成部分，不代表本项目启用了 GPL 组件。是否启用 GPL/nonfree/version3 以 configure 与构建日志为准（见 7.1）。
- IJG/libjpeg 致谢：FFmpeg 上游 `LICENSE.md` 要求对取自 libjpeg 的文件（如 `libavcodec/jfdctfst.c`、`jfdctint_template.c`、`jrevdct.c`）致谢 IJG；随附 `compliance/licenses/LICENSE.md` 原文并保留此致谢。当前构建脚本不对上游源码打补丁（仅 configure/make）；若后续修改 FFmpeg 源码，需提供修改说明并保留此致谢。
- 本检查在 Windows 上会实际执行 `ffmpeg.exe`/`ffprobe.exe -version`（非 Windows 或 `--no-ffmpeg-exec` 时跳过并标注 SKIP），并核对 manifest、`SHA256SUMS.txt`、版本记录与源码/归档哈希；仍不代替构建审计和法律意见。发布前由所有者复核并保留构建日志、清单与 SHA-256。
- 当状态为 `ok` 时，PC sidecar 已作为 `FFmpeg` 组件写入 `sbom.cdx.json`（含两个二进制 SHA-256、LGPL-2.1-or-later 表达式、来源与合规材料属性）；Android Media3 FFmpeg 扩展仍不在该组件内。

### 7.3 待补 / 未通过项

- 无待补或未通过的自动检查项。发布前仍需人工复核，并将本材料随发布包分发。
- 提示：状态由 manifest、config/ffmpeg-version.txt、源码树与归档哈希、SHA256SUMS.txt 及实际二进制 -version 交叉校验得出；发布前仍须人工复核。

## 8. 许可证原文包（A5）

- 目录：`license-texts/<ecosystem>/<name>@<version>/`（本文件同目录下）；每个 SBOM 组件恰有一个目录，文件名保留来源原名，组件目录不含空包。
- 清单：`license-texts/manifest.json`（schemaVersion `1.0`），按确定性规则排序，记录组件 bomRef、生态、来源类别、许可证、每个文件的相对路径、原文件名、role、字节数、SHA-256、origin 与 nested 标记；清单绑定本次 SBOM 的 `serialNumber` 与组件集合，不记录本机绝对路径或时间戳。
- 覆盖统计：组件 **146**，文件 **266**（其中嵌套合法声明文件 **11** 个，涉及 **10** 个组件），合计 **4,051,177 B**；覆盖 SBOM `components` 的全部 145 个发布组件及 1 个 FFmpeg 组件（如适用）。
- 来源与收集范围（A5 = 顶层许可证/附属文件 + 嵌套合法声明文件）：Dart hosted 来自 pub 缓存；Rust registry 来自 cargo registry；Flutter SDK 来自本地 Flutter SDK（`sky_engine` 的合并 `license` 较大，~1.3 MB，使用包内/LICENSE 与 SDK 根 `AUTHORS` 布局）；项目自有包使用仓库根 `LICENSE`；FFmpeg 使用 `compliance/licenses/` 下原文。pub 缓存与 cargo registry 的组件根会递归收集 basename 以 LICENSE/COPYING/UNLICENSE/NOTICE/AUTHORS/PATENTS/COPYRIGHT 开头或含 `licen[sc]e` 的文本文件（深度≤16、每组件≤64 个候选、单文件≤8 MiB；越界符号链接、二进制、空文件/超限文件跳过并记录警告），保留相对路径并标记 `nested=true`。`AUTHORS`/`NOTICE`/`PATENTS`/`COPYRIGHT` 等附属文件与嵌套文件保留原名随附，但**不**参与许可证自动识别，避免把 AUTHORS 或源码文件误当许可证。
- 机检命令：`python docs/release/tools/validate_license_texts.py --sbom docs/release/sbom.cdx.json --license-texts docs/release/license-texts`（校验组件一一对应、文件存在与哈希/字节数、无空包/无缺失/无 UNRESOLVED）。生成器 `--strict` 与打包脚本执行同类检查；发布前必须运行。
- **回退声明（需 A6 人工复核）**：7 个 Rust crate 的发布包未包含 LICENSE 文件，仅声明了 SPDX 许可证；`license-texts` 中对应目录使用缓存中内容经精确识别为同一许可证的标准原文替代（`origin=canonical-license-fallback`，`fallbackSource` 记录来源缓存相对路径），**不是该 crate 自带文件**：`dart-sys@4.1.5`、`dasp_sample@0.11.0`、`flutter_rust_bridge@2.13.0`、`flutter_rust_bridge_macros@2.13.0`、`lofty@0.26.0`、`lofty_attr@0.14.0`、`ogg_pager@0.8.0`。
- 缺失/空包：无。
- **嵌套合法声明文件（已随附，仍须 A6 人工复核）**：`dart/characters@1.4.1/third_party/Unicode_Consortium/UNICODE_LICENSE.txt`、`dart/characters@1.4.1/third_party/Wikipedia/License CC BY-SA 3.0.txt`、`dart/crypto@3.0.8/third_party/wycheproof/LICENSE`、`dart/drift@2.31.0/extension/devtools/build/assets/NOTICES`、`dart/file_selector_android@0.5.2+13/pigeons/copyright.txt`、`dart/file_selector_ios@0.5.3+7/pigeons/copyright.txt`、`dart/file_selector_linux@0.9.4+1/pigeons/copyright.txt`、`dart/file_selector_macos@0.9.5+2/pigeons/copyright.txt`、`dart/file_selector_windows@0.9.3+6/pigeons/copyright.txt`、`dart/sqlite3@2.9.4/example/custom_extension/LICENSE`、`rust/dart-sys@4.1.5/dart-sdk/LICENSE`。这些文件属于上游子组件/示例或 SDK 子目录，可能包含顶层许可证未覆盖的条款（如 CC BY-SA 3.0、Unicode 许可、NOTICES）；A5 仅保证其原文随附，不表示已作出法律判断。
- **A6 仍未关闭**：顶层许可证与嵌套合法声明文件均已随附，但版权/归属、嵌套第三方条款（尤其 CC BY-SA 3.0 与 Unicode 许可）、多许可证判定与标准原文回退仍需所有者/法务人工复核；A5 清单完整不等于法律审查通过。
- FFmpeg：PC sidecar 组件在 `license-texts/ffmpeg/ffmpeg@<version>/` 下单独成目录；完整可重链接/源码材料另见安装包 `licenses/ffmpeg/`，二者不互相替代。
- Android/App 组件的许可证原文包不在本轮范围内（Android 合规未完成）。

## 附录 A：许可证全文（按 SPDX 标识去重）

> 以下为代表性全文，取自本机依赖缓存；版权行属于所选代表性文件（代表性文件优先选择含版权行者；若文件内无版权行会明确标注，需查看源码头/AUTHORS/NOTICE）。各组件实际 LICENSE 文件、版权说明与 SHA-256 见 §3–§4 与 SBOM 属性。适用组件数按已解析许可证标识统计。

### 0BSD

- 代表性文本：`cargo/index.crates.io-1949cf8c6b5b557f/adler2-2.0.1/LICENSE-0BSD`（665 B；sha256 `861399f8c21c042b110517e76dc6b63a2b334276c8cf17412fc3c8908ca8dc17`；版权/说明：`未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）`）
- 适用组件数：1

````text
Copyright (C) Jonas Schievink <jonasschievink@gmail.com>

Permission to use, copy, modify, and/or distribute this software for
any purpose with or without fee is hereby granted.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN
AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT
OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
````

### Apache-2.0

- 代表性文本：`pub.dev/material_color_utilities-0.13.0/LICENSE`（11,317 B；sha256 `d103f246ef4c18dab8af0c1dcf6a8af884e5cff554da7261a48ac43c17d98f2e`；版权/说明：`Copyright 2021 Google LLC`）
- 适用组件数：71

````text

                                 Apache License
                           Version 2.0, January 2004
                        http://www.apache.org/licenses/

   TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION

   1. Definitions.

      "License" shall mean the terms and conditions for use, reproduction,
      and distribution as defined by Sections 1 through 9 of this document.

      "Licensor" shall mean the copyright owner or entity authorized by
      the copyright owner that is granting the License.

      "Legal Entity" shall mean the union of the acting entity and all
      other entities that control, are controlled by, or are under common
      control with that entity. For the purposes of this definition,
      "control" means (i) the power, direct or indirect, to cause the
      direction or management of such entity, whether by contract or
      otherwise, or (ii) ownership of fifty percent (50%) or more of the
      outstanding shares, or (iii) beneficial ownership of such entity.

      "You" (or "Your") shall mean an individual or Legal Entity
      exercising permissions granted by this License.

      "Source" form shall mean the preferred form for making modifications,
      including but not limited to software source code, documentation
      source, and configuration files.

      "Object" form shall mean any form resulting from mechanical
      transformation or translation of a Source form, including but
      not limited to compiled object code, generated documentation,
      and conversions to other media types.

      "Work" shall mean the work of authorship, whether in Source or
      Object form, made available under the License, as indicated by a
      copyright notice that is included in or attached to the work
      (an example is provided in the Appendix below).

      "Derivative Works" shall mean any work, whether in Source or Object
      form, that is based on (or derived from) the Work and for which the
      editorial revisions, annotations, elaborations, or other modifications
      represent, as a whole, an original work of authorship. For the purposes
      of this License, Derivative Works shall not include works that remain
      separable from, or merely link (or bind by name) to the interfaces of,
      the Work and Derivative Works thereof.

      "Contribution" shall mean any work of authorship, including
      the original version of the Work and any modifications or additions
      to that Work or Derivative Works thereof, that is intentionally
      submitted to Licensor for inclusion in the Work by the copyright owner
      or by an individual or Legal Entity authorized to submit on behalf of
      the copyright owner. For the purposes of this definition, "submitted"
      means any form of electronic, verbal, or written communication sent
      to the Licensor or its representatives, including but not limited to
      communication on electronic mailing lists, source code control systems,
      and issue tracking systems that are managed by, or on behalf of, the
      Licensor for the purpose of discussing and improving the Work, but
      excluding communication that is conspicuously marked or otherwise
      designated in writing by the copyright owner as "Not a Contribution."

      "Contributor" shall mean Licensor and any individual or Legal Entity
      on behalf of whom a Contribution has been received by Licensor and
      subsequently incorporated within the Work.

   2. Grant of Copyright License. Subject to the terms and conditions of
      this License, each Contributor hereby grants to You a perpetual,
      worldwide, non-exclusive, no-charge, royalty-free, irrevocable
      copyright license to reproduce, prepare Derivative Works of,
      publicly display, publicly perform, sublicense, and distribute the
      Work and such Derivative Works in Source or Object form.

   3. Grant of Patent License. Subject to the terms and conditions of
      this License, each Contributor hereby grants to You a perpetual,
      worldwide, non-exclusive, no-charge, royalty-free, irrevocable
      (except as stated in this section) patent license to make, have made,
      use, offer to sell, sell, import, and otherwise transfer the Work,
      where such license applies only to those patent claims licensable
      by such Contributor that are necessarily infringed by their
      Contribution(s) alone or by combination of their Contribution(s)
      with the Work to which such Contribution(s) was submitted. If You
      institute patent litigation against any entity (including a
      cross-claim or counterclaim in a lawsuit) alleging that the Work
      or a Contribution incorporated within the Work constitutes direct
      or contributory patent infringement, then any patent licenses
      granted to You under this License for that Work shall terminate
      as of the date such litigation is filed.

   4. Redistribution. You may reproduce and distribute copies of the
      Work or Derivative Works thereof in any medium, with or without
      modifications, and in Source or Object form, provided that You
      meet the following conditions:

      (a) You must give any other recipients of the Work or
          Derivative Works a copy of this License; and

      (b) You must cause any modified files to carry prominent notices
          stating that You changed the files; and

      (c) You must retain, in the Source form of any Derivative Works
          that You distribute, all copyright, patent, trademark, and
          attribution notices from the Source form of the Work,
          excluding those notices that do not pertain to any part of
          the Derivative Works; and

      (d) If the Work includes a "NOTICE" text file as part of its
          distribution, then any Derivative Works that You distribute must
          include a readable copy of the attribution notices contained
          within such NOTICE file, excluding those notices that do not
          pertain to any part of the Derivative Works, in at least one
          of the following places: within a NOTICE text file distributed
          as part of the Derivative Works; within the Source form or
          documentation, if provided along with the Derivative Works; or,
          within a display generated by the Derivative Works, if and
          wherever such third-party notices normally appear. The contents
          of the NOTICE file are for informational purposes only and
          do not modify the License. You may add Your own attribution
          notices within Derivative Works that You distribute, alongside
          or as an addendum to the NOTICE text from the Work, provided
          that such additional attribution notices cannot be construed
          as modifying the License.

      You may add Your own copyright statement to Your modifications and
      may provide additional or different license terms and conditions
      for use, reproduction, or distribution of Your modifications, or
      for any such Derivative Works as a whole, provided Your use,
      reproduction, and distribution of the Work otherwise complies with
      the conditions stated in this License.

   5. Submission of Contributions. Unless You explicitly state otherwise,
      any Contribution intentionally submitted for inclusion in the Work
      by You to the Licensor shall be under the terms and conditions of
      this License, without any additional terms or conditions.
      Notwithstanding the above, nothing herein shall supersede or modify
      the terms of any separate license agreement you may have executed
      with Licensor regarding such Contributions.

   6. Trademarks. This License does not grant permission to use the trade
      names, trademarks, service marks, or product names of the Licensor,
      except as required for reasonable and customary use in describing the
      origin of the Work and reproducing the content of the NOTICE file.

   7. Disclaimer of Warranty. Unless required by applicable law or
      agreed to in writing, Licensor provides the Work (and each
      Contributor provides its Contributions) on an "AS IS" BASIS,
      WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or
      implied, including, without limitation, any warranties or conditions
      of TITLE, NON-INFRINGEMENT, MERCHANTABILITY, or FITNESS FOR A
      PARTICULAR PURPOSE. You are solely responsible for determining the
      appropriateness of using or redistributing the Work and assume any
      risks associated with Your exercise of permissions under this License.

   8. Limitation of Liability. In no event and under no legal theory,
      whether in tort (including negligence), contract, or otherwise,
      unless required by applicable law (such as deliberate and grossly
      negligent acts) or agreed to in writing, shall any Contributor be
      liable to You for damages, including any direct, indirect, special,
      incidental, or consequential damages of any character arising as a
      result of this License or out of the use or inability to use the
      Work (including but not limited to damages for loss of goodwill,
      work stoppage, computer failure or malfunction, or any and all
      other commercial damages or losses), even if such Contributor
      has been advised of the possibility of such damages.

   9. Accepting Warranty or Additional Liability. While redistributing
      the Work or Derivative Works thereof, You may choose to offer,
      and charge a fee for, acceptance of support, warranty, indemnity,
      or other liability obligations and/or rights consistent with this
      License. However, in accepting such obligations, You may act only
      on Your own behalf and on Your sole responsibility, not on behalf
      of any other Contributor, and only if You agree to indemnify,
      defend, and hold each Contributor harmless for any liability
      incurred by, or claims asserted against, such Contributor by reason
      of your accepting any such warranty or additional liability.

   END OF TERMS AND CONDITIONS

   APPENDIX: How to apply the Apache License to your work.

   To apply the Apache License to your work, attach the following
   boilerplate notice, with the fields enclosed by brackets "[]"
   replaced with your own identifying information. (Don't include
   the brackets!)  The text should be enclosed in the appropriate
   comment syntax for the file format. We also recommend that a
   file or class name and description of purpose be included on the
   same "printed page" as the copyright notice for easier
   identification within third-party archives.

   Copyright 2021 Google LLC

   Licensed under the Apache License, Version 2.0 (the "License");
   you may not use this file except in compliance with the License.
   You may obtain a copy of the License at

       http://www.apache.org/licenses/LICENSE-2.0

   Unless required by applicable law or agreed to in writing, software
   distributed under the License is distributed on an "AS IS" BASIS,
   WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
   See the License for the specific language governing permissions and
   limitations under the License.
````

### BSD-2-Clause

- 代表性文本：`pub.dev/pinyin-3.3.0/LICENSE`（1,311 B；sha256 `959dc353d2b2a9532bb54a0c8a53e9f6a1ec6bbe5e9502d7a9b438e8d407005a`；版权/说明：`Copyright (c) 2018, Sky24n`）
- 适用组件数：1

````text
BSD 2-Clause License

Copyright (c) 2018, Sky24n
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

* Redistributions of source code must retain the above copyright notice, this
  list of conditions and the following disclaimer.

* Redistributions in binary form must reproduce the above copyright notice,
  this list of conditions and the following disclaimer in the documentation
  and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
````

### BSD-3-Clause

- 代表性文本：`pub.dev/cross_file-0.3.5+5/LICENSE`（1,497 B；sha256 `420f7739f169097f0aad1242045169cd643c8f1d94e62866fad265ae4c369b7d`；版权/说明：`Copyright 2013 The Flutter Authors`）
- 适用组件数：41

````text
Copyright 2013 The Flutter Authors

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.
    * Neither the name of Google Inc. nor the names of its
      contributors may be used to endorse or promote products derived
      from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
````

### BSL-1.0

- 本地未找到独立的全文样本（该标识可能只出现在合并声明等大文件中，或识别结果需人工复核）；请参考对应组件的 LICENSE 文件。

### CC0-1.0

- 本地未找到独立的全文样本（该标识可能只出现在合并声明等大文件中，或识别结果需人工复核）；请参考对应组件的 LICENSE 文件。

### ISC

- 本地未找到独立的全文样本（该标识可能只出现在合并声明等大文件中，或识别结果需人工复核）；请参考对应组件的 LICENSE 文件。

### MIT

- 代表性文本：`cargo/index.crates.io-1949cf8c6b5b557f/num_cpus-1.16.0/LICENSE-MIT`（1,044 B；sha256 `0593d22d122d4bfec6407115e3907546312976f75473417aaa4c57ecd2095ae6`；版权/说明：`Copyright (c) 2015`）
- 适用组件数：91

````text
Copyright (c) 2015

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
````

### MPL-2.0

- 代表性文本：`cargo/index.crates.io-1949cf8c6b5b557f/symphonia-0.6.1/LICENSE`（16,725 B；sha256 `c76f740d1521b9bed9ca7a04ad526c310493c62621b1341d623b431736533b30`；版权/说明：`未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）`）
- 适用组件数：8

````text
Mozilla Public License Version 2.0
==================================

1. Definitions
--------------

1.1. "Contributor"
    means each individual or legal entity that creates, contributes to
    the creation of, or owns Covered Software.

1.2. "Contributor Version"
    means the combination of the Contributions of others (if any) used
    by a Contributor and that particular Contributor's Contribution.

1.3. "Contribution"
    means Covered Software of a particular Contributor.

1.4. "Covered Software"
    means Source Code Form to which the initial Contributor has attached
    the notice in Exhibit A, the Executable Form of such Source Code
    Form, and Modifications of such Source Code Form, in each case
    including portions thereof.

1.5. "Incompatible With Secondary Licenses"
    means

    (a) that the initial Contributor has attached the notice described
        in Exhibit B to the Covered Software; or

    (b) that the Covered Software was made available under the terms of
        version 1.1 or earlier of the License, but not also under the
        terms of a Secondary License.

1.6. "Executable Form"
    means any form of the work other than Source Code Form.

1.7. "Larger Work"
    means a work that combines Covered Software with other material, in 
    a separate file or files, that is not Covered Software.

1.8. "License"
    means this document.

1.9. "Licensable"
    means having the right to grant, to the maximum extent possible,
    whether at the time of the initial grant or subsequently, any and
    all of the rights conveyed by this License.

1.10. "Modifications"
    means any of the following:

    (a) any file in Source Code Form that results from an addition to,
        deletion from, or modification of the contents of Covered
        Software; or

    (b) any new file in Source Code Form that contains any Covered
        Software.

1.11. "Patent Claims" of a Contributor
    means any patent claim(s), including without limitation, method,
    process, and apparatus claims, in any patent Licensable by such
    Contributor that would be infringed, but for the grant of the
    License, by the making, using, selling, offering for sale, having
    made, import, or transfer of either its Contributions or its
    Contributor Version.

1.12. "Secondary License"
    means either the GNU General Public License, Version 2.0, the GNU
    Lesser General Public License, Version 2.1, the GNU Affero General
    Public License, Version 3.0, or any later versions of those
    licenses.

1.13. "Source Code Form"
    means the form of the work preferred for making modifications.

1.14. "You" (or "Your")
    means an individual or a legal entity exercising rights under this
    License. For legal entities, "You" includes any entity that
    controls, is controlled by, or is under common control with You. For
    purposes of this definition, "control" means (a) the power, direct
    or indirect, to cause the direction or management of such entity,
    whether by contract or otherwise, or (b) ownership of more than
    fifty percent (50%) of the outstanding shares or beneficial
    ownership of such entity.

2. License Grants and Conditions
--------------------------------

2.1. Grants

Each Contributor hereby grants You a world-wide, royalty-free,
non-exclusive license:

(a) under intellectual property rights (other than patent or trademark)
    Licensable by such Contributor to use, reproduce, make available,
    modify, display, perform, distribute, and otherwise exploit its
    Contributions, either on an unmodified basis, with Modifications, or
    as part of a Larger Work; and

(b) under Patent Claims of such Contributor to make, use, sell, offer
    for sale, have made, import, and otherwise transfer either its
    Contributions or its Contributor Version.

2.2. Effective Date

The licenses granted in Section 2.1 with respect to any Contribution
become effective for each Contribution on the date the Contributor first
distributes such Contribution.

2.3. Limitations on Grant Scope

The licenses granted in this Section 2 are the only rights granted under
this License. No additional rights or licenses will be implied from the
distribution or licensing of Covered Software under this License.
Notwithstanding Section 2.1(b) above, no patent license is granted by a
Contributor:

(a) for any code that a Contributor has removed from Covered Software;
    or

(b) for infringements caused by: (i) Your and any other third party's
    modifications of Covered Software, or (ii) the combination of its
    Contributions with other software (except as part of its Contributor
    Version); or

(c) under Patent Claims infringed by Covered Software in the absence of
    its Contributions.

This License does not grant any rights in the trademarks, service marks,
or logos of any Contributor (except as may be necessary to comply with
the notice requirements in Section 3.4).

2.4. Subsequent Licenses

No Contributor makes additional grants as a result of Your choice to
distribute the Covered Software under a subsequent version of this
License (see Section 10.2) or under the terms of a Secondary License (if
permitted under the terms of Section 3.3).

2.5. Representation

Each Contributor represents that the Contributor believes its
Contributions are its original creation(s) or it has sufficient rights
to grant the rights to its Contributions conveyed by this License.

2.6. Fair Use

This License is not intended to limit any rights You have under
applicable copyright doctrines of fair use, fair dealing, or other
equivalents.

2.7. Conditions

Sections 3.1, 3.2, 3.3, and 3.4 are conditions of the licenses granted
in Section 2.1.

3. Responsibilities
-------------------

3.1. Distribution of Source Form

All distribution of Covered Software in Source Code Form, including any
Modifications that You create or to which You contribute, must be under
the terms of this License. You must inform recipients that the Source
Code Form of the Covered Software is governed by the terms of this
License, and how they can obtain a copy of this License. You may not
attempt to alter or restrict the recipients' rights in the Source Code
Form.

3.2. Distribution of Executable Form

If You distribute Covered Software in Executable Form then:

(a) such Covered Software must also be made available in Source Code
    Form, as described in Section 3.1, and You must inform recipients of
    the Executable Form how they can obtain a copy of such Source Code
    Form by reasonable means in a timely manner, at a charge no more
    than the cost of distribution to the recipient; and

(b) You may distribute such Executable Form under the terms of this
    License, or sublicense it under different terms, provided that the
    license for the Executable Form does not attempt to limit or alter
    the recipients' rights in the Source Code Form under this License.

3.3. Distribution of a Larger Work

You may create and distribute a Larger Work under terms of Your choice,
provided that You also comply with the requirements of this License for
the Covered Software. If the Larger Work is a combination of Covered
Software with a work governed by one or more Secondary Licenses, and the
Covered Software is not Incompatible With Secondary Licenses, this
License permits You to additionally distribute such Covered Software
under the terms of such Secondary License(s), so that the recipient of
the Larger Work may, at their option, further distribute the Covered
Software under the terms of either this License or such Secondary
License(s).

3.4. Notices

You may not remove or alter the substance of any license notices
(including copyright notices, patent notices, disclaimers of warranty,
or limitations of liability) contained within the Source Code Form of
the Covered Software, except that You may alter any license notices to
the extent required to remedy known factual inaccuracies.

3.5. Application of Additional Terms

You may choose to offer, and to charge a fee for, warranty, support,
indemnity or liability obligations to one or more recipients of Covered
Software. However, You may do so only on Your own behalf, and not on
behalf of any Contributor. You must make it absolutely clear that any
such warranty, support, indemnity, or liability obligation is offered by
You alone, and You hereby agree to indemnify every Contributor for any
liability incurred by such Contributor as a result of warranty, support,
indemnity or liability terms You offer. You may include additional
disclaimers of warranty and limitations of liability specific to any
jurisdiction.

4. Inability to Comply Due to Statute or Regulation
---------------------------------------------------

If it is impossible for You to comply with any of the terms of this
License with respect to some or all of the Covered Software due to
statute, judicial order, or regulation then You must: (a) comply with
the terms of this License to the maximum extent possible; and (b)
describe the limitations and the code they affect. Such description must
be placed in a text file included with all distributions of the Covered
Software under this License. Except to the extent prohibited by statute
or regulation, such description must be sufficiently detailed for a
recipient of ordinary skill to be able to understand it.

5. Termination
--------------

5.1. The rights granted under this License will terminate automatically
if You fail to comply with any of its terms. However, if You become
compliant, then the rights granted under this License from a particular
Contributor are reinstated (a) provisionally, unless and until such
Contributor explicitly and finally terminates Your grants, and (b) on an
ongoing basis, if such Contributor fails to notify You of the
non-compliance by some reasonable means prior to 60 days after You have
come back into compliance. Moreover, Your grants from a particular
Contributor are reinstated on an ongoing basis if such Contributor
notifies You of the non-compliance by some reasonable means, this is the
first time You have received notice of non-compliance with this License
from such Contributor, and You become compliant prior to 30 days after
Your receipt of the notice.

5.2. If You initiate litigation against any entity by asserting a patent
infringement claim (excluding declaratory judgment actions,
counter-claims, and cross-claims) alleging that a Contributor Version
directly or indirectly infringes any patent, then the rights granted to
You by any and all Contributors for the Covered Software under Section
2.1 of this License shall terminate.

5.3. In the event of termination under Sections 5.1 or 5.2 above, all
end user license agreements (excluding distributors and resellers) which
have been validly granted by You or Your distributors under this License
prior to termination shall survive termination.

************************************************************************
*                                                                      *
*  6. Disclaimer of Warranty                                           *
*  -------------------------                                           *
*                                                                      *
*  Covered Software is provided under this License on an "as is"       *
*  basis, without warranty of any kind, either expressed, implied, or  *
*  statutory, including, without limitation, warranties that the       *
*  Covered Software is free of defects, merchantable, fit for a        *
*  particular purpose or non-infringing. The entire risk as to the     *
*  quality and performance of the Covered Software is with You.        *
*  Should any Covered Software prove defective in any respect, You     *
*  (not any Contributor) assume the cost of any necessary servicing,   *
*  repair, or correction. This disclaimer of warranty constitutes an   *
*  essential part of this License. No use of any Covered Software is   *
*  authorized under this License except under this disclaimer.         *
*                                                                      *
************************************************************************

************************************************************************
*                                                                      *
*  7. Limitation of Liability                                          *
*  --------------------------                                          *
*                                                                      *
*  Under no circumstances and under no legal theory, whether tort      *
*  (including negligence), contract, or otherwise, shall any           *
*  Contributor, or anyone who distributes Covered Software as          *
*  permitted above, be liable to You for any direct, indirect,         *
*  special, incidental, or consequential damages of any character      *
*  including, without limitation, damages for lost profits, loss of    *
*  goodwill, work stoppage, computer failure or malfunction, or any    *
*  and all other commercial damages or losses, even if such party      *
*  shall have been informed of the possibility of such damages. This   *
*  limitation of liability shall not apply to liability for death or   *
*  personal injury resulting from such party's negligence to the       *
*  extent applicable law prohibits such limitation. Some               *
*  jurisdictions do not allow the exclusion or limitation of           *
*  incidental or consequential damages, so this exclusion and          *
*  limitation may not apply to You.                                    *
*                                                                      *
************************************************************************

8. Litigation
-------------

Any litigation relating to this License may be brought only in the
courts of a jurisdiction where the defendant maintains its principal
place of business and such litigation shall be governed by laws of that
jurisdiction, without reference to its conflict-of-law provisions.
Nothing in this Section shall prevent a party's ability to bring
cross-claims or counter-claims.

9. Miscellaneous
----------------

This License represents the complete agreement concerning the subject
matter hereof. If any provision of this License is held to be
unenforceable, such provision shall be reformed only to the extent
necessary to make it enforceable. Any law or regulation which provides
that the language of a contract shall be construed against the drafter
shall not be used to construe this License against a Contributor.

10. Versions of the License
---------------------------

10.1. New Versions

Mozilla Foundation is the license steward. Except as provided in Section
10.3, no one other than the license steward has the right to modify or
publish new versions of this License. Each version will be given a
distinguishing version number.

10.2. Effect of New Versions

You may distribute the Covered Software under the terms of the version
of the License under which You originally received the Covered Software,
or under the terms of any subsequent version published by the license
steward.

10.3. Modified Versions

If you create software not governed by this License, and you want to
create a new license for such software, you may create and use a
modified version of this License if you rename the license and remove
any references to the name of the license steward (except to note that
such modified license differs from this License).

10.4. Distributing Source Code Form that is Incompatible With Secondary
Licenses

If You choose to distribute Source Code Form that is Incompatible With
Secondary Licenses under the terms of this version of the License, the
notice described in Exhibit B of this License must be attached.

Exhibit A - Source Code Form License Notice
-------------------------------------------

  This Source Code Form is subject to the terms of the Mozilla Public
  License, v. 2.0. If a copy of the MPL was not distributed with this
  file, You can obtain one at http://mozilla.org/MPL/2.0/.

If it is not possible or desirable to put the notice in a particular
file, then You may include the notice in a location (such as a LICENSE
file in a relevant directory) where a recipient would be likely to look
for such a notice.

You may add additional accurate notices of copyright ownership.

Exhibit B - "Incompatible With Secondary Licenses" Notice
---------------------------------------------------------

  This Source Code Form is "Incompatible With Secondary Licenses", as
  defined by the Mozilla Public License, v. 2.0.
````

### Unicode-3.0

- 本地未找到独立的全文样本（该标识可能只出现在合并声明等大文件中，或识别结果需人工复核）；请参考对应组件的 LICENSE 文件。

### Unicode-DFS-2016

- 代表性文本：`cargo/index.crates.io-1949cf8c6b5b557f/unicode-ident-1.0.12/LICENSE-UNICODE`（2,315 B；sha256 `68f5b9f5ea36881a0942ba02f558e9e1faf76cc09cb165ad801744c61b738844`；版权/说明：`Copyright © 1991-2022 Unicode, Inc. All rights reserved.`）
- 适用组件数：1

````text
UNICODE, INC. LICENSE AGREEMENT - DATA FILES AND SOFTWARE

See Terms of Use <https://www.unicode.org/copyright.html>
for definitions of Unicode Inc.’s Data Files and Software.

NOTICE TO USER: Carefully read the following legal agreement.
BY DOWNLOADING, INSTALLING, COPYING OR OTHERWISE USING UNICODE INC.'S
DATA FILES ("DATA FILES"), AND/OR SOFTWARE ("SOFTWARE"),
YOU UNEQUIVOCALLY ACCEPT, AND AGREE TO BE BOUND BY, ALL OF THE
TERMS AND CONDITIONS OF THIS AGREEMENT.
IF YOU DO NOT AGREE, DO NOT DOWNLOAD, INSTALL, COPY, DISTRIBUTE OR USE
THE DATA FILES OR SOFTWARE.

COPYRIGHT AND PERMISSION NOTICE

Copyright © 1991-2022 Unicode, Inc. All rights reserved.
Distributed under the Terms of Use in https://www.unicode.org/copyright.html.

Permission is hereby granted, free of charge, to any person obtaining
a copy of the Unicode data files and any associated documentation
(the "Data Files") or Unicode software and any associated documentation
(the "Software") to deal in the Data Files or Software
without restriction, including without limitation the rights to use,
copy, modify, merge, publish, distribute, and/or sell copies of
the Data Files or Software, and to permit persons to whom the Data Files
or Software are furnished to do so, provided that either
(a) this copyright and permission notice appear with all copies
of the Data Files or Software, or
(b) this copyright and permission notice appear in associated
Documentation.

THE DATA FILES AND SOFTWARE ARE PROVIDED "AS IS", WITHOUT WARRANTY OF
ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE
WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT OF THIRD PARTY RIGHTS.
IN NO EVENT SHALL THE COPYRIGHT HOLDER OR HOLDERS INCLUDED IN THIS
NOTICE BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL INDIRECT OR CONSEQUENTIAL
DAMAGES, OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE,
DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER
TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR
PERFORMANCE OF THE DATA FILES OR SOFTWARE.

Except as contained in this notice, the name of a copyright holder
shall not be used in advertising or otherwise to promote the sale,
use or other dealings in these Data Files or Software without prior
written authorization of the copyright holder.
````

### Unlicense

- 代表性文本：`cargo/index.crates.io-1949cf8c6b5b557f/byteorder-1.5.1/UNLICENSE`（1,211 B；sha256 `7e12e5df4bae12cb21581ba157ced20e1986a0508dd10d0e8a4ab9a4cf94e85c`；版权/说明：`未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）`）
- 适用组件数：2

````text
This is free and unencumbered software released into the public domain.

Anyone is free to copy, modify, publish, use, compile, sell, or
distribute this software, either in source code form or as a compiled
binary, for any purpose, commercial or non-commercial, and by any
means.

In jurisdictions that recognize copyright laws, the author or authors
of this software dedicate any and all copyright interest in the
software to the public domain. We make this dedication for the benefit
of the public at large and to the detriment of our heirs and
successors. We intend this dedication to be an overt act of
relinquishment in perpetuity of all present and future rights to this
software under copyright law.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
IN NO EVENT SHALL THE AUTHORS BE LIABLE FOR ANY CLAIM, DAMAGES OR
OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE,
ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
OTHER DEALINGS IN THE SOFTWARE.

For more information, please refer to <http://unlicense.org/>
````

### Zlib

- 代表性文本：`cargo/index.crates.io-1949cf8c6b5b557f/bytemuck-1.14.0/LICENSE-ZLIB`（862 B；sha256 `682b4c81b85e83ce6cc6e1ace38fdd97aeb4de0e972bd2b44aa0916c54af8c96`；版权/说明：`Copyright (c) 2019 Daniel "Lokathor" Gee.`）
- 适用组件数：5

````text
Copyright (c) 2019 Daniel "Lokathor" Gee.

This software is provided 'as-is', without any express or implied warranty. In no event will the authors be held liable for any damages arising from the use of this software.

Permission is granted to anyone to use this software for any purpose, including commercial applications, and to alter it and redistribute it freely, subject to the following restrictions:

1. The origin of this software must not be misrepresented; you must not claim that you wrote the original software. If you use this software in a product, an acknowledgment in the product documentation would be appreciated but is not required.

2. Altered source versions must be plainly marked as such, and must not be misrepresented as being the original software.

3. This notice may not be removed or altered from any source distribution.
````

## 附录 B：FFmpeg LGPL-2.1 许可证全文

> 来源：FFmpeg 合规材料 `licenses/COPYING.LGPLv2.1`（26,517 B；sha256 `246041b6ecf9bc32d718a62c57877c78b5eb397b6467e74ed7ae2626ab189c30`）。以下全文仅说明 FFmpeg 的 LGPL 许可；是否已按 LGPL 构建以 §7 的实际构建配置与材料为准。

````text
                  GNU LESSER GENERAL PUBLIC LICENSE
                       Version 2.1, February 1999

 Copyright (C) 1991, 1999 Free Software Foundation, Inc.
 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
 Everyone is permitted to copy and distribute verbatim copies
 of this license document, but changing it is not allowed.

[This is the first released version of the Lesser GPL.  It also counts
 as the successor of the GNU Library Public License, version 2, hence
 the version number 2.1.]

                            Preamble

  The licenses for most software are designed to take away your
freedom to share and change it.  By contrast, the GNU General Public
Licenses are intended to guarantee your freedom to share and change
free software--to make sure the software is free for all its users.

  This license, the Lesser General Public License, applies to some
specially designated software packages--typically libraries--of the
Free Software Foundation and other authors who decide to use it.  You
can use it too, but we suggest you first think carefully about whether
this license or the ordinary General Public License is the better
strategy to use in any particular case, based on the explanations below.

  When we speak of free software, we are referring to freedom of use,
not price.  Our General Public Licenses are designed to make sure that
you have the freedom to distribute copies of free software (and charge
for this service if you wish); that you receive source code or can get
it if you want it; that you can change the software and use pieces of
it in new free programs; and that you are informed that you can do
these things.

  To protect your rights, we need to make restrictions that forbid
distributors to deny you these rights or to ask you to surrender these
rights.  These restrictions translate to certain responsibilities for
you if you distribute copies of the library or if you modify it.

  For example, if you distribute copies of the library, whether gratis
or for a fee, you must give the recipients all the rights that we gave
you.  You must make sure that they, too, receive or can get the source
code.  If you link other code with the library, you must provide
complete object files to the recipients, so that they can relink them
with the library after making changes to the library and recompiling
it.  And you must show them these terms so they know their rights.

  We protect your rights with a two-step method: (1) we copyright the
library, and (2) we offer you this license, which gives you legal
permission to copy, distribute and/or modify the library.

  To protect each distributor, we want to make it very clear that
there is no warranty for the free library.  Also, if the library is
modified by someone else and passed on, the recipients should know
that what they have is not the original version, so that the original
author's reputation will not be affected by problems that might be
introduced by others.

  Finally, software patents pose a constant threat to the existence of
any free program.  We wish to make sure that a company cannot
effectively restrict the users of a free program by obtaining a
restrictive license from a patent holder.  Therefore, we insist that
any patent license obtained for a version of the library must be
consistent with the full freedom of use specified in this license.

  Most GNU software, including some libraries, is covered by the
ordinary GNU General Public License.  This license, the GNU Lesser
General Public License, applies to certain designated libraries, and
is quite different from the ordinary General Public License.  We use
this license for certain libraries in order to permit linking those
libraries into non-free programs.

  When a program is linked with a library, whether statically or using
a shared library, the combination of the two is legally speaking a
combined work, a derivative of the original library.  The ordinary
General Public License therefore permits such linking only if the
entire combination fits its criteria of freedom.  The Lesser General
Public License permits more lax criteria for linking other code with
the library.

  We call this license the "Lesser" General Public License because it
does Less to protect the user's freedom than the ordinary General
Public License.  It also provides other free software developers Less
of an advantage over competing non-free programs.  These disadvantages
are the reason we use the ordinary General Public License for many
libraries.  However, the Lesser license provides advantages in certain
special circumstances.

  For example, on rare occasions, there may be a special need to
encourage the widest possible use of a certain library, so that it becomes
a de-facto standard.  To achieve this, non-free programs must be
allowed to use the library.  A more frequent case is that a free
library does the same job as widely used non-free libraries.  In this
case, there is little to gain by limiting the free library to free
software only, so we use the Lesser General Public License.

  In other cases, permission to use a particular library in non-free
programs enables a greater number of people to use a large body of
free software.  For example, permission to use the GNU C Library in
non-free programs enables many more people to use the whole GNU
operating system, as well as its variant, the GNU/Linux operating
system.

  Although the Lesser General Public License is Less protective of the
users' freedom, it does ensure that the user of a program that is
linked with the Library has the freedom and the wherewithal to run
that program using a modified version of the Library.

  The precise terms and conditions for copying, distribution and
modification follow.  Pay close attention to the difference between a
"work based on the library" and a "work that uses the library".  The
former contains code derived from the library, whereas the latter must
be combined with the library in order to run.

                  GNU LESSER GENERAL PUBLIC LICENSE
   TERMS AND CONDITIONS FOR COPYING, DISTRIBUTION AND MODIFICATION

  0. This License Agreement applies to any software library or other
program which contains a notice placed by the copyright holder or
other authorized party saying it may be distributed under the terms of
this Lesser General Public License (also called "this License").
Each licensee is addressed as "you".

  A "library" means a collection of software functions and/or data
prepared so as to be conveniently linked with application programs
(which use some of those functions and data) to form executables.

  The "Library", below, refers to any such software library or work
which has been distributed under these terms.  A "work based on the
Library" means either the Library or any derivative work under
copyright law: that is to say, a work containing the Library or a
portion of it, either verbatim or with modifications and/or translated
straightforwardly into another language.  (Hereinafter, translation is
included without limitation in the term "modification".)

  "Source code" for a work means the preferred form of the work for
making modifications to it.  For a library, complete source code means
all the source code for all modules it contains, plus any associated
interface definition files, plus the scripts used to control compilation
and installation of the library.

  Activities other than copying, distribution and modification are not
covered by this License; they are outside its scope.  The act of
running a program using the Library is not restricted, and output from
such a program is covered only if its contents constitute a work based
on the Library (independent of the use of the Library in a tool for
writing it).  Whether that is true depends on what the Library does
and what the program that uses the Library does.

  1. You may copy and distribute verbatim copies of the Library's
complete source code as you receive it, in any medium, provided that
you conspicuously and appropriately publish on each copy an
appropriate copyright notice and disclaimer of warranty; keep intact
all the notices that refer to this License and to the absence of any
warranty; and distribute a copy of this License along with the
Library.

  You may charge a fee for the physical act of transferring a copy,
and you may at your option offer warranty protection in exchange for a
fee.

  2. You may modify your copy or copies of the Library or any portion
of it, thus forming a work based on the Library, and copy and
distribute such modifications or work under the terms of Section 1
above, provided that you also meet all of these conditions:

    a) The modified work must itself be a software library.

    b) You must cause the files modified to carry prominent notices
    stating that you changed the files and the date of any change.

    c) You must cause the whole of the work to be licensed at no
    charge to all third parties under the terms of this License.

    d) If a facility in the modified Library refers to a function or a
    table of data to be supplied by an application program that uses
    the facility, other than as an argument passed when the facility
    is invoked, then you must make a good faith effort to ensure that,
    in the event an application does not supply such function or
    table, the facility still operates, and performs whatever part of
    its purpose remains meaningful.

    (For example, a function in a library to compute square roots has
    a purpose that is entirely well-defined independent of the
    application.  Therefore, Subsection 2d requires that any
    application-supplied function or table used by this function must
    be optional: if the application does not supply it, the square
    root function must still compute square roots.)

These requirements apply to the modified work as a whole.  If
identifiable sections of that work are not derived from the Library,
and can be reasonably considered independent and separate works in
themselves, then this License, and its terms, do not apply to those
sections when you distribute them as separate works.  But when you
distribute the same sections as part of a whole which is a work based
on the Library, the distribution of the whole must be on the terms of
this License, whose permissions for other licensees extend to the
entire whole, and thus to each and every part regardless of who wrote
it.

Thus, it is not the intent of this section to claim rights or contest
your rights to work written entirely by you; rather, the intent is to
exercise the right to control the distribution of derivative or
collective works based on the Library.

In addition, mere aggregation of another work not based on the Library
with the Library (or with a work based on the Library) on a volume of
a storage or distribution medium does not bring the other work under
the scope of this License.

  3. You may opt to apply the terms of the ordinary GNU General Public
License instead of this License to a given copy of the Library.  To do
this, you must alter all the notices that refer to this License, so
that they refer to the ordinary GNU General Public License, version 2,
instead of to this License.  (If a newer version than version 2 of the
ordinary GNU General Public License has appeared, then you can specify
that version instead if you wish.)  Do not make any other change in
these notices.

  Once this change is made in a given copy, it is irreversible for
that copy, so the ordinary GNU General Public License applies to all
subsequent copies and derivative works made from that copy.

  This option is useful when you wish to copy part of the code of
the Library into a program that is not a library.

  4. You may copy and distribute the Library (or a portion or
derivative of it, under Section 2) in object code or executable form
under the terms of Sections 1 and 2 above provided that you accompany
it with the complete corresponding machine-readable source code, which
must be distributed under the terms of Sections 1 and 2 above on a
medium customarily used for software interchange.

  If distribution of object code is made by offering access to copy
from a designated place, then offering equivalent access to copy the
source code from the same place satisfies the requirement to
distribute the source code, even though third parties are not
compelled to copy the source along with the object code.

  5. A program that contains no derivative of any portion of the
Library, but is designed to work with the Library by being compiled or
linked with it, is called a "work that uses the Library".  Such a
work, in isolation, is not a derivative work of the Library, and
therefore falls outside the scope of this License.

  However, linking a "work that uses the Library" with the Library
creates an executable that is a derivative of the Library (because it
contains portions of the Library), rather than a "work that uses the
library".  The executable is therefore covered by this License.
Section 6 states terms for distribution of such executables.

  When a "work that uses the Library" uses material from a header file
that is part of the Library, the object code for the work may be a
derivative work of the Library even though the source code is not.
Whether this is true is especially significant if the work can be
linked without the Library, or if the work is itself a library.  The
threshold for this to be true is not precisely defined by law.

  If such an object file uses only numerical parameters, data
structure layouts and accessors, and small macros and small inline
functions (ten lines or less in length), then the use of the object
file is unrestricted, regardless of whether it is legally a derivative
work.  (Executables containing this object code plus portions of the
Library will still fall under Section 6.)

  Otherwise, if the work is a derivative of the Library, you may
distribute the object code for the work under the terms of Section 6.
Any executables containing that work also fall under Section 6,
whether or not they are linked directly with the Library itself.

  6. As an exception to the Sections above, you may also combine or
link a "work that uses the Library" with the Library to produce a
work containing portions of the Library, and distribute that work
under terms of your choice, provided that the terms permit
modification of the work for the customer's own use and reverse
engineering for debugging such modifications.

  You must give prominent notice with each copy of the work that the
Library is used in it and that the Library and its use are covered by
this License.  You must supply a copy of this License.  If the work
during execution displays copyright notices, you must include the
copyright notice for the Library among them, as well as a reference
directing the user to the copy of this License.  Also, you must do one
of these things:

    a) Accompany the work with the complete corresponding
    machine-readable source code for the Library including whatever
    changes were used in the work (which must be distributed under
    Sections 1 and 2 above); and, if the work is an executable linked
    with the Library, with the complete machine-readable "work that
    uses the Library", as object code and/or source code, so that the
    user can modify the Library and then relink to produce a modified
    executable containing the modified Library.  (It is understood
    that the user who changes the contents of definitions files in the
    Library will not necessarily be able to recompile the application
    to use the modified definitions.)

    b) Use a suitable shared library mechanism for linking with the
    Library.  A suitable mechanism is one that (1) uses at run time a
    copy of the library already present on the user's computer system,
    rather than copying library functions into the executable, and (2)
    will operate properly with a modified version of the library, if
    the user installs one, as long as the modified version is
    interface-compatible with the version that the work was made with.

    c) Accompany the work with a written offer, valid for at
    least three years, to give the same user the materials
    specified in Subsection 6a, above, for a charge no more
    than the cost of performing this distribution.

    d) If distribution of the work is made by offering access to copy
    from a designated place, offer equivalent access to copy the above
    specified materials from the same place.

    e) Verify that the user has already received a copy of these
    materials or that you have already sent this user a copy.

  For an executable, the required form of the "work that uses the
Library" must include any data and utility programs needed for
reproducing the executable from it.  However, as a special exception,
the materials to be distributed need not include anything that is
normally distributed (in either source or binary form) with the major
components (compiler, kernel, and so on) of the operating system on
which the executable runs, unless that component itself accompanies
the executable.

  It may happen that this requirement contradicts the license
restrictions of other proprietary libraries that do not normally
accompany the operating system.  Such a contradiction means you cannot
use both them and the Library together in an executable that you
distribute.

  7. You may place library facilities that are a work based on the
Library side-by-side in a single library together with other library
facilities not covered by this License, and distribute such a combined
library, provided that the separate distribution of the work based on
the Library and of the other library facilities is otherwise
permitted, and provided that you do these two things:

    a) Accompany the combined library with a copy of the same work
    based on the Library, uncombined with any other library
    facilities.  This must be distributed under the terms of the
    Sections above.

    b) Give prominent notice with the combined library of the fact
    that part of it is a work based on the Library, and explaining
    where to find the accompanying uncombined form of the same work.

  8. You may not copy, modify, sublicense, link with, or distribute
the Library except as expressly provided under this License.  Any
attempt otherwise to copy, modify, sublicense, link with, or
distribute the Library is void, and will automatically terminate your
rights under this License.  However, parties who have received copies,
or rights, from you under this License will not have their licenses
terminated so long as such parties remain in full compliance.

  9. You are not required to accept this License, since you have not
signed it.  However, nothing else grants you permission to modify or
distribute the Library or its derivative works.  These actions are
prohibited by law if you do not accept this License.  Therefore, by
modifying or distributing the Library (or any work based on the
Library), you indicate your acceptance of this License to do so, and
all its terms and conditions for copying, distributing or modifying
the Library or works based on it.

  10. Each time you redistribute the Library (or any work based on the
Library), the recipient automatically receives a license from the
original licensor to copy, distribute, link with or modify the Library
subject to these terms and conditions.  You may not impose any further
restrictions on the recipients' exercise of the rights granted herein.
You are not responsible for enforcing compliance by third parties with
this License.

  11. If, as a consequence of a court judgment or allegation of patent
infringement or for any other reason (not limited to patent issues),
conditions are imposed on you (whether by court order, agreement or
otherwise) that contradict the conditions of this License, they do not
excuse you from the conditions of this License.  If you cannot
distribute so as to satisfy simultaneously your obligations under this
License and any other pertinent obligations, then as a consequence you
may not distribute the Library at all.  For example, if a patent
license would not permit royalty-free redistribution of the Library by
all those who receive copies directly or indirectly through you, then
the only way you could satisfy both it and this License would be to
refrain entirely from distribution of the Library.

If any portion of this section is held invalid or unenforceable under any
particular circumstance, the balance of the section is intended to apply,
and the section as a whole is intended to apply in other circumstances.

It is not the purpose of this section to induce you to infringe any
patents or other property right claims or to contest validity of any
such claims; this section has the sole purpose of protecting the
integrity of the free software distribution system which is
implemented by public license practices.  Many people have made
generous contributions to the wide range of software distributed
through that system in reliance on consistent application of that
system; it is up to the author/donor to decide if he or she is willing
to distribute software through any other system and a licensee cannot
impose that choice.

This section is intended to make thoroughly clear what is believed to
be a consequence of the rest of this License.

  12. If the distribution and/or use of the Library is restricted in
certain countries either by patents or by copyrighted interfaces, the
original copyright holder who places the Library under this License may add
an explicit geographical distribution limitation excluding those countries,
so that distribution is permitted only in or among countries not thus
excluded.  In such case, this License incorporates the limitation as if
written in the body of this License.

  13. The Free Software Foundation may publish revised and/or new
versions of the Lesser General Public License from time to time.
Such new versions will be similar in spirit to the present version,
but may differ in detail to address new problems or concerns.

Each version is given a distinguishing version number.  If the Library
specifies a version number of this License which applies to it and
"any later version", you have the option of following the terms and
conditions either of that version or of any later version published by
the Free Software Foundation.  If the Library does not specify a
license version number, you may choose any version ever published by
the Free Software Foundation.

  14. If you wish to incorporate parts of the Library into other free
programs whose distribution conditions are incompatible with these,
write to the author to ask for permission.  For software which is
copyrighted by the Free Software Foundation, write to the Free
Software Foundation; we sometimes make exceptions for this.  Our
decision will be guided by the two goals of preserving the free status
of all derivatives of our free software and of promoting the sharing
and reuse of software generally.

                            NO WARRANTY

  15. BECAUSE THE LIBRARY IS LICENSED FREE OF CHARGE, THERE IS NO
WARRANTY FOR THE LIBRARY, TO THE EXTENT PERMITTED BY APPLICABLE LAW.
EXCEPT WHEN OTHERWISE STATED IN WRITING THE COPYRIGHT HOLDERS AND/OR
OTHER PARTIES PROVIDE THE LIBRARY "AS IS" WITHOUT WARRANTY OF ANY
KIND, EITHER EXPRESSED OR IMPLIED, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR
PURPOSE.  THE ENTIRE RISK AS TO THE QUALITY AND PERFORMANCE OF THE
LIBRARY IS WITH YOU.  SHOULD THE LIBRARY PROVE DEFECTIVE, YOU ASSUME
THE COST OF ALL NECESSARY SERVICING, REPAIR OR CORRECTION.

  16. IN NO EVENT UNLESS REQUIRED BY APPLICABLE LAW OR AGREED TO IN
WRITING WILL ANY COPYRIGHT HOLDER, OR ANY OTHER PARTY WHO MAY MODIFY
AND/OR REDISTRIBUTE THE LIBRARY AS PERMITTED ABOVE, BE LIABLE TO YOU
FOR DAMAGES, INCLUDING ANY GENERAL, SPECIAL, INCIDENTAL OR
CONSEQUENTIAL DAMAGES ARISING OUT OF THE USE OR INABILITY TO USE THE
LIBRARY (INCLUDING BUT NOT LIMITED TO LOSS OF DATA OR DATA BEING
RENDERED INACCURATE OR LOSSES SUSTAINED BY YOU OR THIRD PARTIES OR A
FAILURE OF THE LIBRARY TO OPERATE WITH ANY OTHER SOFTWARE), EVEN IF
SUCH HOLDER OR OTHER PARTY HAS BEEN ADVISED OF THE POSSIBILITY OF SUCH
DAMAGES.

                     END OF TERMS AND CONDITIONS

           How to Apply These Terms to Your New Libraries

  If you develop a new library, and you want it to be of the greatest
possible use to the public, we recommend making it free software that
everyone can redistribute and change.  You can do so by permitting
redistribution under these terms (or, alternatively, under the terms of the
ordinary General Public License).

  To apply these terms, attach the following notices to the library.  It is
safest to attach them to the start of each source file to most effectively
convey the exclusion of warranty; and each file should have at least the
"copyright" line and a pointer to where the full notice is found.

    <one line to give the library's name and a brief idea of what it does.>
    Copyright (C) <year>  <name of author>

    This library is free software; you can redistribute it and/or
    modify it under the terms of the GNU Lesser General Public
    License as published by the Free Software Foundation; either
    version 2.1 of the License, or (at your option) any later version.

    This library is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
    Lesser General Public License for more details.

    You should have received a copy of the GNU Lesser General Public
    License along with this library; if not, write to the Free Software
    Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA

Also add information on how to contact you by electronic and paper mail.

You should also get your employer (if you work as a programmer) or your
school, if any, to sign a "copyright disclaimer" for the library, if
necessary.  Here is a sample; alter the names:

  Yoyodyne, Inc., hereby disclaims all copyright interest in the
  library `Frob' (a library for tweaking knobs) written by James Random Hacker.

  <signature of Ty Coon>, 1 April 1990
  Ty Coon, President of Vice

That's all there is to it!
````

## 附录 C：复现方式、SBOM 说明与已知范围限制

### C.1 复现命令（默认发布口径 = PC release）

在仓库根目录使用 Python 3.10+（仅标准库；依赖图由本机 flutter/cargo 生成，或复用预生成 JSON；生成器不访问网络）。PowerShell 示例：

```powershell
. .\scripts\env.ps1
& python scripts/generate-release-compliance.py --scope release --strict
```

- 默认参数等价于 `--scope release --cargo-manifest apps/pc/rust/Cargo.toml --out-dir docs/release`；本机缓存/工具链路径默认见 `docs/release/README.md` §3。
- 工具图可替换为预生成图（离线复现）：`--dart-deps-json <flutter pub deps --json 输出>` 与 `--cargo-metadata-json <cargo metadata --format-version 1 --offline --locked --filter-platform x86_64-pc-windows-msvc --manifest-path apps/pc/rust/Cargo.toml 输出>`；生成器校验图根/版本与锁文件一致，不静默退回全量 lockfile 口径。
- 全量审计口径（包含 dev/test/build 依赖，非发布口径）：

```powershell
& python scripts/generate-release-compliance.py --scope full --out-dir docs/release-full-audit --strict
```

- 全量审计不得写入 docs/release（生成器会拒绝）；其输出不产生/不校验 license-texts。
- 其他参数：`--pub-cache`、`--cargo-registry`、`--flutter-root`、`--flutter-exe`、`--cargo-exe`、`--scope`、`--cargo-manifest`、`--dart-deps-json`、`--cargo-metadata-json`、`--ffmpeg-compliance-dir`、`--ffmpeg-metadata`、`--no-ffmpeg-exec`、`--timestamp`、`--strict`、`--extra-dart-lockfile`/`--extra-cargo-lockfile`/`--include-build-tools`（仅 full）。
- `--strict` 在任一发布门禁不满足时退出码 2（先写出供审阅的文件）：LICENSE 校验失败、UNRESOLVED > 0、检出 GPL 类表达式、原始许可证文本白名单外阻断命中、FFmpeg 不 `ok`、发布依赖图/锁文件版本不一致或图缺失、许可证原文包组件缺失/空包/无许可证原文。README 一致性检查仅告警。
- 输出采用同目录临时文件 + `os.replace` 原子替换；license-texts 先写入临时目录再原子替换。固定排序、不写运行时间戳；仅在显式 `--timestamp` 时写 `metadata.timestamp`；`serialNumber` 由根应用、组件与 metadata 属性规范化 JSON 的 SHA-256 经 UUIDv5 派生。

### C.2 SBOM（`sbom.cdx.json`）与许可证原文包（`license-texts/`）说明

- 格式：CycloneDX 1.5 JSON（固定 specification tag 1.5 / commit `c320fc0f0b46873864927d9d5684eea7ba439728` 的 schema，校验步骤与固定 SHA-256 见 `docs/release/README.md` §5）；`metadata.component` 为根应用 `personal-music`（版本取自 `apps/pc/pubspec.yaml`）；`components` 共 146 个 = 发布范围组件 145 个 + FFmpeg sidecar 组件 1 个，与 §1.2 对账。
- Scope 元数据：`metadata.properties` 记录 `pm:scope-mode=release`、发布范围与输入、Dart/Rust 依赖图规范化 SHA-256、候选/可达/排除数量与排除明细、许可证原文包路径与计数；组件属性 `pm:release-scope=included`、`pm:release-selection` 标明 Dart 运行期闭包或 Rust normal 闭包。
- `bom-ref` 规则：`{source-kind}/{name}@{version}`（例如 `hosted/args@2.7.0`、`registry/...`；重复时追加路径）；purl 规则与全量口径相同（hosted `pkg:pub`、crates.io `pkg:cargo`；SDK/path/local 无 purl 并在属性中明确说明缺失）。
- `licenses`：Rust 优先 `Cargo.toml` 的 SPDX 表达式；Dart 识别出的单/多许可证家族分别写入 `license.id`（`Unicode-3.0` 用 `license.name`）并附 `pm:license-multi-note`（多许可证不表示 SPDX OR/AND 结论）；项目自有包为 MIT；UNRESOLVED 不写 licenses。
- 组件属性记录：生态、来源类型、第三方/自有/sdk、许可证识别方式、发布图可达性、锁文件及原始 dependency 标记、缓存相对路径、许可证文件与 SHA-256、Flutter SDK 版本、A5 回退标记（如有）等。
- FFmpeg：状态 `ok` 时作为 `FFmpeg` 组件（`bom-ref=ffmpeg-sidecar@<version>`、`purl=pkg:generic/ffmpeg@<version>`、`licenses=[{"expression":"LGPL-2.1-or-later"}]`、两个二进制 SHA-256、externalReferences、configure/重链接/源码归档等属性）进入 `components`；否则不纳入且 `--strict` 失败。Android Media3 FFmpeg 扩展不在此 SBOM。
- 许可证原文包：`license-texts/<ecosystem>/<name>@<version>/...` 与 `license-texts/manifest.json`；manifest 的 `components` 与 SBOM `components` 一一对应（bomRef/name/version），并绑定 SBOM `serialNumber`；manifest 记录每个文件相对路径、原文件名、role、bytes、sha256、origin、来源相对路径，不含本机绝对路径/时间戳。
- 依赖范围：`components` 仅是发布依赖图可达组件（Dart 运行期闭包 + Rust normal 闭包 + FFmpeg），不包含 dev/test/build-only 组件；全量 lockfile 审计请用 `--scope full` 输出到独立目录，不能作为发布 SBOM。

### C.3 当前已知限制

- Dart 许可证依赖 `LICENSE*` 文本启发式识别（多许可证仅列家族，不代表 OR/AND 结论）；Rust 依赖 `Cargo.toml` 声明与本地缓存文件；两者均需发布前人工复核。`UNRESOLVED` 为 0 个。
- A5 许可证原文包中有 7 个 Rust crate 的发布包不带 LICENSE 文件，使用缓存中同一许可证的标准原文替代（`origin=canonical-license-fallback`）；不是该 crate 自带文件，需 A6 人工复核：dart-sys@4.1.5、dasp_sample@0.11.0、flutter_rust_bridge@2.13.0、flutter_rust_bridge_macros@2.13.0、lofty@0.26.0、lofty_attr@0.14.0、ogg_pager@0.8.0。
- Rust 发布图根为 `apps/pc/rust/Cargo.toml`（pm_bridge，cargokit 实际构建根），不是 `native/rust_core` 单根；后者会漏掉 pm_bridge/flutter_rust_bridge 等并可能出现版本错配。
- 未解析 Android Gradle/Maven 依赖，也未纳入 Android Media3 FFmpeg 扩展（P1，Android 发布阻塞）；未做完整二进制扫描或源码级许可证审计。
- schema 校验依赖外部临时安装的 `jsonschema` 与固定版本 schema 文件；离线环境可按 README 的固定 SHA-256 缓存 schema 后校验。
- 计数依据本次运行时的依赖图与锁定文件快照；依赖升级、flutter/cargo 重新解析或新增包后必须重新运行并重新生成证据。
