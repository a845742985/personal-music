# S3-02 合规材料再生成与远程访问隐私/许可更新证据（2026-12-28）

- 日期：2026-12-28（Asia/Hong_Kong）
- 任务：task-7（R1，release-dev）
- 仓库基线：`main @ cabaffc` + 并行 S3-02 工作区变更（未提交）；工作目录 `E:\AI内容\GitHub项目\personal-music`
- 允许写入范围：`docs/release/**`、`docs/evidence/**`、`apps/pc/assets/legal/**`、`README.md`。
- 范围说明：本任务只做合规材料再生成、schema 校验状态核查、法律文本与发布文档更新、离线法律资源同步；**未运行 Dart/Flutter/Rust 测试或构建**，S3-02 功能与测试状态以并行开发/QA 任务及 lead 的验收为准。**未改代码、pubspec 版本、版本 tag，未 git commit，未改 docs/开发记录。**
- R1b 补充（task-11，2026-12-28）：仅更新本证据报告 §3 与 [docs/release/README.md](../release/README.md) 的 schema 状态（依赖与 schema 均在临时目录），未改其他文件、未改法务/发布结论；其余发布文档的“schema 未复跑”字样见 §7 注记。

## 1. 生成器 `--strict` 再生成

在仓库根执行：

```powershell
& 'C:\Users\84574\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' `
  scripts/generate-release-compliance.py --out-dir docs/release --strict
```

- Python：3.12.14（任务指定运行时）；其余缓存/工具链路径使用生成器默认值（pub cache `D:\toolchains\cache\pub\hosted\pub.dev`、cargo registry `D:\toolchains\rust\cargo\registry\src`、Flutter `D:\toolchains\flutter\flutter`、FFmpeg 合规目录 `D:\toolchains\ffmpeg-sidecar\compliance`）。
- 退出码：**0**；输出 **`STRICT GATE: PASS`**。新增 `pm_client` 未造成任何 strict 失败。
- 生成器输出摘要（2026-12-28；之后在完成根 README 修改后复跑一次，输出哈希完全一致）：

```text
Dart lockfiles (8): apps/app/pubspec.lock, apps/pc/pubspec.lock, packages/pm_client/pubspec.lock, packages/pm_contract/pubspec.lock, packages/pm_domain/pubspec.lock, packages/pm_update/pubspec.lock, plugins/android_media/pubspec.lock, services/pc_core/pubspec.lock
  entries=412; unique=133 (hosted=118, sdk=8, path=7, other=0)
Cargo lockfiles (2): apps/pc/rust/Cargo.lock, native/rust_core/Cargo.lock
  entries=288; unique=193 (registry=191, local=2, other=0)
components total=326; third-party=317; first-party=9
UNRESOLVED (0): none
GPL-like license scan: none
GPL raw-text scan: none (MPL secondary-license mentions whitelisted)
GPL raw-text non-blocking mentions: sky_engine@0.0.0/bin/cache/pkg/sky_engine/license
LICENSE check: PASS
README check: PASS
FFmpeg: ok — 材料齐全并通过实际二进制/哈希交叉校验（仍需发布前人工复核） (metadata: manifest.json; manifest sha256=fd7ec25ac90a9433ba288b72339c9460f751efffcb4bf425ca26ff50b4b46b99)
wrote docs/release/THIRD_PARTY_NOTICES.md (203867 bytes, sha256 698e17b6ec2432b184a7194f023c1f8c08552dc45eb292df65c760759c5b9e82)
wrote docs/release/sbom.cdx.json (667275 bytes, sha256 a9fc8392f9aa26dfeecbf7eb7cf6eb975c6f908bcd5e07b6ac04adf5623e9a38)
SBOM: CycloneDX 1.5, components=327 (lockfile=326, ffmpeg=1), serialNumber=urn:uuid:012e1a7a-0081-5285-b7b5-2073b3283591
STRICT GATE: PASS
```

- 生成器输出显示 `README check: PASS`（上次生成时为 WARN），原因是根 README 已包含合规入口、更新检查联网披露、SHA-256 核对与未签名披露；该检查为非门禁，不代表 C-05 关闭。
- 其余 strict 结果：`UNRESOLVED` 0；Dart/Rust 依赖表达式中 GPL 类为 0；原始许可证文本扫描无白名单外阻断命中（`sky_engine` 的 `GPLv2` 提及仍为非阻断提示，需人工复核）；MPL-2.0 的 8 个 Symphonia crate 仍列为弱 copyleft；LICENSE PASS；FFmpeg 状态 `ok`（manifest sha256 未变）。

### 1.1 生成物旧新 hash/大小

| 文件 | 旧大小（B） | 旧 SHA-256 | 新大小（B） | 新 SHA-256 |
| --- | ---: | --- | ---: | --- |
| `docs/release/sbom.cdx.json` | 660,125 | `6b7a4d639fbf79418537439d0e5bdae7cd8d3c107f9c5948c4291b954cff8ef9` | 667,275 | `a9fc8392f9aa26dfeecbf7eb7cf6eb975c6f908bcd5e07b6ac04adf5623e9a38` |
| `docs/release/THIRD_PARTY_NOTICES.md` | 203,669 | `715e4e559cb24709abcb8cabd279a28948155fa64a79b4e264ac77d5e599b80c` | 203,867 | `698e17b6ec2432b184a7194f023c1f8c08552dc45eb292df65c760759c5b9e82` |

- SBOM `serialNumber`：旧 `urn:uuid:20a5e9cc-09a3-5dad-b0db-332ffbc29927` → 新 `urn:uuid:012e1a7a-0081-5285-b7b5-2073b3283591`。
- SBOM `components`：旧 325（324 锁定 + 1 FFmpeg）→ 新 327（326 锁定 + 1 FFmpeg）。
- FFmpeg 组件（`name=FFmpeg`、`bom-ref=ffmpeg-sidecar@9.1`）内容未变；FFmpeg `ffmpeg.exe`/`ffprobe.exe` 哈希与 manifest 校验同上次（仍为 `ok`）。

## 2. `git diff` 核对生成物变化

- `git diff --stat`：`sbom.cdx.json` +246/-108、`THIRD_PARTY_NOTICES.md` +65/-62。
- 用旧（HEAD）与新 SBOM 逐组件对比（临时脚本，已删除）：
  - **新增 component**：`pm_client@0.1.0`、`pm_update@0.1.0`、`pm_contract@0.1.0-s3.02`。
  - **移除 component**：`pm_contract@0.0.1-s0.6`（版本升级替换）。
  - **第三方 component**：无新增、无移除、无版本/许可证/哈希变化；第三方唯一组件数保持 **317**。49 个已有第三方组件仅因新增 `packages/pm_client/pubspec.lock` 而更新 `pm:lockfiles` / `pm:lockfile-dependencies` 属性。
  - FFmpeg component 未变化。
- lockfile 来源核对：
  - 新增 `packages/pm_client/pubspec.lock`（50 条目：49 hosted + 1 path `pm_contract`）；其 hosted 组件均已在第三方唯一集合中。
  - `apps/pc/pubspec.lock` 76→78 条目：新增 `pm_client`（`direct dev`，path `0.1.0`）与 `pm_update`（`direct main`，path `0.1.0`；随 PC2 依赖进入 lockfile）；`pm_contract` 由 `0.0.1-s0.6` 升至 `0.1.0-s3.02`。
  - `pm_client` 是 `apps/pc/pubspec.yaml` 的 **dev_dependencies**（仅真实回环集成测试使用）；`apps/pc/lib` 中未引用它，不进入应用运行时代码；生成器仍在 lockfile/SBOM 中收录并标记 `pm:dependency-kinds=direct dev`、`pm:direct-dev-only=true`。
- 通知/SBOM 的其余差异均为本次 lockfile/版本或辅助元数据：组件计数（326/327）、lockfile 列表、`pm:direct-dev-only-dart` 新增 `pm_client@0.1.0`（7→8）、`pm:readme-check` WARN→PASS、通知 §1.2 计数、§3.3 项目自有包 5→7（新增 `pm_client`、`pm_update`）、附录 MIT 适用组件数 201→203。未发现第三方组件或法务结论变化。

## 3. SBOM 固定 1.5 schema 校验

**R1b（task-11，2026-12-28）复跑结果：通过，`validation_errors=0`（退出码 0）。** R1 首次再生成时本机缺 `jsonschema` 与固定 schema 缓存，未复跑；R1b 按任务授权把 `jsonschema` 仅安装到临时目录、按固定 GitHub raw commit 下载 schema 到临时目录后完成校验。**SBOM 文件在校验前后未改动**（sha256 仍为 `a9fc8392f9aa26dfeecbf7eb7cf6eb975c6f908bcd5e07b6ac04adf5623e9a38`，327 组件），未改仓库依赖/代码/版本。

### 3.1 R1b 复跑命令

- 指定运行时 Python 3.12.14；`--no-index` 本地缓存尝试失败（退出码 1，无本地 jsonschema wheel），随后按任务授权联网安装到**临时目录**（不改仓库依赖）：

```powershell
& 'C:\Users\84574\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' `
  -m pip install --disable-pip-version-check --quiet `
  --target (Join-Path $env:TEMP 'pm-jsonschema') jsonschema
```

- 安装结果：`jsonschema 4.26.0`（`%TEMP%\pm-jsonschema`；临时目录同时带入 attrs 26.1.0、jsonschema-specifications 2025.9.1、referencing 0.37.0、rpds-py 2026.12.2、typing_extensions 4.16.0 等依赖；**未写入仓库或全局 site-packages**）。
- 按固定 commit 下载 schema 到 `%TEMP%\pm-cdx15-schema` 并校验 SBOM（工具会逐文件校验固定 SHA-256）：

```powershell
$env:PYTHONPATH = Join-Path $env:TEMP 'pm-jsonschema'
& 'C:\Users\84574\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' `
  -X utf8 docs/release/tools/validate_sbom_schema.py `
  --sbom docs/release/sbom.cdx.json `
  --schema-dir (Join-Path $env:TEMP 'pm-cdx15-schema') --fetch
```

### 3.2 校验输出（2026-12-28）

```text
schema bom-1.5.schema.json sha256=067f7824b08653839ea050ae9e09ca48375eadc2652b0e2a299476e7db90335b
schema jsf-0.82.schema.json sha256=8bae002c25e723db7ee1f26afde680ae1a2b1a8f6b4b4b0fd65dc3becb090aae
schema spdx.schema.json sha256=4f6e2b05c05d26a4f2dc5879fbc2fca94b0a28db46289d0c51345621b71cfbfc
cyclonedx_spec_tag=1.5
cyclonedx_spec_commit=c320fc0f0b46873864927d9d5684eea7ba439728
jsonschema_version=4.26.0
schema_draft=http://json-schema.org/draft-07/schema#
spdx_schema_comment=v1.0-3.21
validation_errors=0
```

- 校验工具退出码：**0**；下载到临时目录的 schema 文件为 `bom-1.5.schema.json`（164,769 B）、`jsf-0.82.schema.json`（8,058 B）、`spdx.schema.json`（12,322 B），三个 SHA-256 均与 [docs/release/README.md](../release/README.md) §5 固定值一致。
- 校验对象为 327 组件版 `docs/release/sbom.cdx.json`；校验前后 SHA-256 均为 `a9fc8392f9aa26dfeecbf7eb7cf6eb975c6f908bcd5e07b6ac04adf5623e9a38`。**327 组件版固定 CycloneDX 1.5 schema 校验缺口已关闭。**
- 历史结果（旧 325 组件版）：jsonschema 4.26.0，`validation_errors=0`，仍成立。R1 阶段没有 jsonschema/schema 缓存时的失败记录（`ModuleNotFoundError`、校验器退出码 2）仅作为过程记录，不再代表当前状态。
- 先前非 schema 结构抽查仍成立：JSON 可解析；`bomFormat=CycloneDX`；`specVersion=1.5`；`components=327`；`bom-ref` 327 个且唯一；FFmpeg component 存在且含 licenses；全部 component 均有 licenses；`pm:unresolved-count=0`。结构抽查不是校验通过的依据，固定 schema 校验以本节输出为准。

## 4. 法务资源同步（`apps/pc/assets/legal`）

- 已读 [scripts/sync-legal-assets.py](../../scripts/sync-legal-assets.py)：无参数执行会从 `docs/release/legal/{learning,disclaimer,privacy,licenses}.md` 与 `docs/release/THIRD_PARTY_NOTICES.md` 复制 5 个文件到 `apps/pc/assets/legal/`，并检查/补充 `apps/pc/pubspec.yaml` 的 `flutter.assets` 条目；`--check` 只检查不改写，漂移时退出码 1。
- 修改前 `--check`：`legal assets in sync: 5 files + pubspec entries`，退出码 0。
- 修改 legal 文本并再生成通知后执行：`copied docs\release\legal\privacy.md -> apps\pc\assets\legal\privacy.md`、`copied docs\release\legal\licenses.md -> ...`、`copied docs\release\THIRD_PARTY_NOTICES.md -> ...`；learning/disclaimer unchanged；`pubspec.yaml assets already list every legal asset`；共复制 3 个文件，退出码 0。
- 同步脚本**未修改** `apps/pc/pubspec.yaml`；工作区中该文件的 3 行新增来自 host-dev 的 `pm_client` dev 依赖，不是本任务引入。
- 最终 `--check`：`legal assets in sync: 5 files + pubspec entries`，退出码 0。源/目标 SHA-256 一致：
  - `privacy.md`：`702343cb0d9a9e19e343e597b63edef1d4e2f47d76881a9d770b263868e5af43`（docs 与 assets 相同）
  - `licenses.md`：`53e5fbf6e50e78690da461919515a2a6d13271d12d9310d672455cc8f200097f`（docs 与 assets 相同）
  - `THIRD_PARTY_NOTICES.md`：`698e17b6ec2432b184a7194f023c1f8c08552dc45eb292df65c760759c5b9e82`（docs 与 assets 相同）

## 5. 法律文本审阅与更新

### 5.1 `docs/release/legal/privacy.md`

原文已有局域网/配对章节但缺少 S3-02 PC 内嵌宿主的实现细节，且仍有“开发版本可能尚未接入上传/标签写回/关于页”“写回尚未落地”“离线副本待 S5-01 接入”等过时措辞。本次修改：

- 摘要、对照表、§3 更新为 **本机/局域网访问（远程访问）**：
  - PC 内嵌服务**默认关闭**（`enabled=false`、端口 8765、`allowLan=false`）；启用后默认仅绑定回环 `127.0.0.1`，只在用户显式允许局域网时绑定 `0.0.0.0`；停止后不再监听；Windows 防火墙提示仅在可信/专用网络允许。
  - 明确“远程访问”仅指本机/局域网，不含公网外网远程；V1 不提供项目服务器、外网远程、Tailscale、自建公网 HTTPS、内网穿透或中转。
  - 配对 PIN 由 PC 设置页生成显示（6 位数字，一次性）：默认 5 分钟有效、成功一次失效；默认连续输错 5 次后锁定（默认 60 秒），可重新生成；不含 QR/mDNS。
  - **PIN、Bearer 会话令牌及令牌摘要仅内存**：PC 只保存令牌 SHA-256 摘要用于校验，不写磁盘；应用/服务重启或停止后重新启用，PIN 与会话均失效，需重新配对。
  - 已配对设备可在 PC 设置页查看（设备名、签发时间；不显示令牌），逐个或全部解除，解除立即失效；V1 无设备管理 HTTP 接口。
  - 曲库/专辑/封面/生产流（含 Range）/歌单/上传/标签写回等数据端点要求 Bearer 鉴权，且只允许回环/私网/链路本地来源，其他来源 403；服务为 HTTP（未启用 HTTPS/TLS），明确提示局域网明文观察风险与可信网络使用要求。
  - 注明无遥测、无项目云端/中转；主动外联网行为仍仅限更新检查与用户主动打开的 GitHub 下载页。
  - 增加 `remote_access.json` 说明：位于 PC 数据目录，仅 `enabled`、`port`、`allowLan` 三字段，不含 PIN/令牌/凭据；缺失/损坏/读取失败回退默认关闭。
- §4/§5 修正写回与上传状态：PC 端上传后端与上传任务界面已实现、写回后端/HTTP 已实现并测试、PC 标签编辑 UI 尚未接入、Android/App 侧未验收；写回临时副本与写回前备份（`.pm-writeback-<jobId>.tmp/.bak`）在成功/回滚后清理，异常/待恢复时可能暂时保留；提示自行备份。
- §9/§10 修正离线副本与设置入口状态：PC 关于页已提供离线法律副本与自动检查开关/手动检查入口、远程访问设置节；Android 端入口待接入。
- 保留“本说明不是法律意见”及需发布前法务复核声明；未作任何法律结论。

### 5.2 `docs/release/legal/licenses.md`

- §2 覆盖范围补充 S3-02 事实：`packages/pm_client`（0.1.0）在 `apps/pc/pubspec.lock` 为 `direct dev`，仅用于测试、不被 PC 运行时代码引用；其自身 50 个 lockfile 条目与 path 组件已纳入通知/SBOM，SBOM 标 `pm:direct-dev-only=true`；`pm_contract` 升至 `0.1.0-s3.02`；`pm_update@0.1.0` 随当前 apps/pc lockfile 纳入；本次再生成未新增第三方组件或许可证变化。
- §5 更新离线副本状态：PC 关于页提供四份法律文本与完整 `THIRD_PARTY_NOTICES.md` 离线副本；Android 端待接入。
- 远程访问不引入新的第三方运行时组件，故未新增针对远程访问的许可声明；**生成的 `THIRD_PARTY_NOTICES.md` 与 `sbom.cdx.json` 未被手工修改**，均由生成器产出。

## 6. 发布文档与根 README 更新

- [docs/release/README.md](../release/README.md)：
  - 头部状态加入 S3-02 再生成结果、327 组件、schema 状态（R1b 复跑通过，见 §3）与未验收边界；
  - §1 表格更新生成物/法律文档/校验工具/新证据行；
  - §2 数字改为 8 Dart lockfile（412 条目、133 唯一）+ 2 Cargo lockfile（193 唯一）= 326 锁定组件（第三方 317、项目自有 9）；更新 SBOM/通知大小与哈希、新 serial、schema 状态、根 README check PASS、strict 退出码 0；
  - §4 增加 `pm_client` direct-dev 说明；
  - §5 保留 325 组件版 0 错误结果，并按 R1b 复跑更新 327 组件版结果（见 §3）与固定 schema 说明；
  - §7 更新 C-05、离线文档、S4 写回、发布级拆分、Windows 打包、新增 S3-02 范围与未验收项；
  - §8 结论区分可声明（strict/FFmpeg/新旧两个组件版本 schema 均已通过/PC 侧实现）与不可声明（S5-02 完成、Android 合规、正式发布、法务确认、App/真机 LAN 验收等）；
  - §9 当前限制同步 S3-02 与未验收边界（schema 复跑缺口已关闭）。
- [docs/release/RELEASE_CHECKLIST.md](../release/RELEASE_CHECKLIST.md)：
  - 头部加入 S3-02 更新说明与仍不可放行结论；
  - A2/A3/A4/C3/D2/D7/F4 更新为当前事实（新组件数、schema 未复跑、README check PASS、写回后端已实现但 PC 未接标签编辑 UI、离线文档已接入等）；
  - **D1 勾选 `[x]`**（仅限 PC2 已接入四份法律文本与完整第三方声明的离线副本，本次已同步刷新；内容法务复核仍留在 A2/D8 未勾选）；
  - E 节加入 2026-12-28 实际命令/退出码/schema 未复跑记录；
  - 未勾选任何需要法务复核、Android 合规、真机、正式发布或干净 Win11 的项；仍未关闭项：A2–A6、B4–B6、C1–C3、D2、D3、D5–D8、F3–F9（其中 F5/F6 保持部分完成未勾选，F8 默认路径待所有者确认）。
- [docs/release/WINDOWS_PACKAGING.md](../release/WINDOWS_PACKAGING.md)：仅同步离线文档现状、S3-02 schema 未复跑与真实构建/安装验证已有记录的说明（header/§9 注记）；未改变其发布步骤、未勾选任何清单项。
- 根 [README.md](../../README.md)：
  - 当前阶段加入 S3-02 PC 侧已实现（库/歌单/生产流 HTTP、`pm_client`、内嵌远程访问宿主默认关闭/回环或显式 LAN/PIN 与会话仅内存、真实回环验证通过）与未真机/Android 暂缓/非正式发布的边界；
  - S5 合规进展更新为 327 组件、`--strict` PASS、schema 状态（R1b 已更新为复跑通过），并链接 S3-02 合规证据；
  - 测试快照标注为 P3 阶段、未含 S3-02 新增测试；修正“PC 未启动 PcCoreServer/配对管理、`pm_client` 未实现”等过时表述；
  - 文档入口与本地验证入口加入 S3-02 设计/合规证据与 `pm_client` 链接（注明 PC 应用仅作 dev/测试依赖）。
  - 未改下载页/版本说明等正式发布声明；仍声明当前无正式发布物、未签名安装器不是发布物。

## 7. 文件变动清单（本任务）

| 文件 | 变动 |
| --- | --- |
| `docs/release/sbom.cdx.json` | 重新生成（327 组件；新 serial/hash） |
| `docs/release/THIRD_PARTY_NOTICES.md` | 重新生成（326 锁定组件；新 hash） |
| `docs/release/README.md` | 更新计数/哈希/状态与缺口说明；R1b 更新 schema 状态为已复跑通过 |
| `docs/release/RELEASE_CHECKLIST.md` | 更新事实性状态；D1 勾选；schema 未复跑记录 |
| `docs/release/WINDOWS_PACKAGING.md` | 少量同步离线文档/验证阶段说明 |
| `docs/release/legal/privacy.md` | 增补远程访问细节；修正写回/离线副本状态 |
| `docs/release/legal/licenses.md` | 补充 `pm_client`/覆盖范围/离线副本状态 |
| `apps/pc/assets/legal/privacy.md` | 由同步脚本复制（与源一致） |
| `apps/pc/assets/legal/licenses.md` | 由同步脚本复制（与源一致） |
| `apps/pc/assets/legal/THIRD_PARTY_NOTICES.md` | 由同步脚本复制（与生成物一致） |
| `README.md` | 当前阶段/合规/测试快照与入口的小范围事实更新 |
| `docs/evidence/2026-12-28-s3-02-release-compliance.md` | 本证据报告（新增） |

未修改：代码、`pubspec.yaml`（版本或依赖）、`pubspec.lock`、版本 tag、`docs/开发记录/**`、`docs/release/legal/learning.md`、`disclaimer.md`、生成的第三方声明内容（只经生成器重写）。工作区 `apps/pc/pubspec.yaml` 中的 3 行 `pm_client` dev 依赖来自 host-dev 的并行修改，不是本任务写入。

> R1b 注记：按 task-11 约束，R1b 只修改本报告与 `docs/release/README.md`；`docs/release/RELEASE_CHECKLIST.md`、`docs/release/WINDOWS_PACKAGING.md`、根 `README.md` 仍保留 R1 阶段“327 组件版 schema 未复跑”的旧表述（本报告 §6 对它们的记录仍属实），需由 lead 决定是否同步；本报告 §8/§9 已按 R1b 通过结果更新。

## 8. 仍未完成 / 不得声称

> R1b 说明：R1 阶段曾列出的“327 组件版 SBOM 固定 schema 校验未复跑”已于 2026-12-28 关闭（见 §3）；以下剩余项不再包含该缺口。

- **S5-02 未完成、S5 发布门禁未通过**：生成器 `--strict` PASS 仅覆盖其检查范围。
- **Android 合规缺口**：Gradle/Maven 依赖（Media3 1.11.2、AndroidX、Kotlin 等）与 Android Media3 FFmpeg 扩展材料未纳入通知/SBOM（P1 阻塞）。
- **人工/法务复核未完成**：A2（四份法律文本与实现一致性/法务复核）、A5（每组件许可证原文包，`docs/release/license-texts/` 仍未提供）、A6（版权/归属与多许可证人工判定）、D8（人工放行签字）均未完成；`privacy.md`/`licenses.md` 本次仅为工程侧同步，不构成法务审核。
- **发布级依赖拆分（C2）未完成**：当前通知/SBOM 仍为 lockfile 全集（含 dev/test/build 依赖及 `pm_client` direct dev），S5-03 需按 release 依赖图拆分。
- **正式发布与下载材料未完成**：无正式 GitHub Release/下载页、无 Android APK/版本说明、无法务确认、无最终双端 `SHA256SUMS.txt`（C-05/C3/D5/D6/F7 未关闭）。
- **Windows 打包未闭环**：未做带 tag 的正式发布（`-RequireTag`）、升级覆盖数据保留、启动已安装 exe/真实更新网络、干净 Win11/标准用户/快捷方式、签名/SmartScreen；F6 仍为部分完成，F8 需所有者确认默认不签名披露；正式发布版本的版本元数据/compliance 再生成与 schema 复验未做（当前 0.4.0+4 的 327 组件版已在 R1b 复验通过）。
- **S3-02 边界**：Android/App 侧远程访问、真实手机/LAN 物理网络、SimpleCache/后台、S3 全片通过未验收；PC 标签编辑 UI（属 1.x）未接入；手机端上传/写回流程未验收。
- **U-02**：更新检查限流暂停期间手动检查行为与隐私说明/PRD 的差异仍待所有者/相关任务决定（未改代码或结论）。
- **D1 勾选范围**：`[x]` 仅表示 PC2 已接入离线法律文档且本次同步一致；内容法务复核仍为 A2/D8 未勾选事项。

## 9. 结论

- 2026-12-28 生成器 `--strict` 在 S3-02 lockfile 下通过（退出码 0），新增 `pm_client` 未造成 strict 失败；生成物变化仅来自 lockfile/版本与辅助元数据，无第三方组件/许可证变化。
- 新 327 组件版 SBOM 已通过固定 CycloneDX 1.5 schema 校验（jsonschema 4.26.0，`validation_errors=0`，固定 commit `c320fc0f0b46873864927d9d5684eea7ba439728`；见 §3）；SBOM 未改动。
- `privacy.md`/`licenses.md` 已完成远程访问与 S3-02 事实更新并同步至 `apps/pc/assets/legal`；发布文档与根 README 的当前计数/状态已更新；所有法务、真机、正式发布与 clean Win11 相关项保持未完成/不勾选。
- 本任务未提交、未打 tag、未改代码或版本；结论仍为**不可正式发布**。
