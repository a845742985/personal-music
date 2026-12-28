# 2026-12-28 PC12 候选安装版端到端走查（0.5.0+5 重建，非正式发布）

- 日期／时区：2026-12-28（Asia/Hong_Kong）。执行：lead。
- 环境：Windows 11 x64；非提权（普通用户 84574）；默认每用户安装目录 `%LOCALAPPDATA%\Programs\personal-music`，默认数据目录 `%LOCALAPPDATA%\personal-music`。未设任何 `PM_PC_DATA_DIR` / `PM_FFMPEG_SIDECAR` 环境变量启动已安装 exe。
- 构建源：干净工作树 `8683daa`（Release 构建与安装器打包时工作树 clean；之后提交仅涉及 `.gitattributes`/`.gitignore`、许可证原文入库字节修复、`plugins/android_media/pubspec.lock` 追踪、生成器校验与文档，未改变 app 运行时代码、assets 或发布合规产物字节；最终 HEAD 的重新打包复验见 §6）。版本保持 **0.5.0+5**，未打正式 tag、未发布。
- 结论：**PC12 本地候选安装/默认数据目录启动/随包 FFmpeg APE·Opus 播放/关于·法律·更新/内嵌远程访问/卸载与用户数据保留均实测通过**；仍非 clean Win11/标准用户/签名/SmartScreen/正式发布，未做真实手机/LAN。

## 1. 构建、打包产物

```powershell
. P:\scripts\env.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File P:\scripts\pc-build.ps1 -Release -PmVersion 0.5.0 -PmBuild 5
# -> exit 0；Flutter build 41.4s；copied FFmpeg sidecar (4 files)
powershell -NoProfile -ExecutionPolicy Bypass -File P:\scripts\package-windows.ps1 `
  -Version 0.5.0 -Build 5 -SkipBuild -OutputDir D:\toolchains\cache\pm12-dist
# -> exit 0；Inno Setup 7.1.1 lzma2/max；工作树 clean；未签名
```

| 产物／检查 | 值（大小 / SHA-256 前缀或全量） |
| --- | --- |
| Release runner exe | `P:\apps\pc\build\windows\x64\runner\Release\personal_music_pc.exe`，92,160 B，SHA-256 `1ad4d51bc53b2135fce9ceb4dd7987f8f57ad76d5c0e27cb4700017347d292f9`，File/ProductVersion `0.5.0+5`、四段 `0.5.0.5` |
| Dart AOT 载荷 | `data\app.so` 14,566,360 B，SHA-256 `830d708ea772aaab44b937e2d88d11e9d3bd76a79be36be64c50934b93010b78` |
| 内置法律资产 | `data\flutter_assets\assets\legal\THIRD_PARTY_NOTICES.md` 149,647 B `dcc88e44…c2c1`；`licenses.md` 11,142 B `ce08e91a…e355b`；`privacy.md` `702343cb…5af43`；`learning.md` `17a1df75…17149`；`disclaimer.md` `3e0a3a6c…a7d4` |
| 随包 FFmpeg sidecar（runner/安装后 `ffmpeg\`） | `ffmpeg.exe` 2,935,296 B `88fae6abc7d4fe1d71b7c263ccc2bfadcdc2c9ba2b0ec2cb0a6f3c26d52d52ee`；`ffprobe.exe` 2,712,064 B `263767a37bed72b1706fd6f74eeae5c0919374d116342c96335ec81e8f826a1d`；manifest.json/SHA256SUMS.txt 各 2,285/5,126 B |
| **候选安装器** | `D:\toolchains\cache\pm12-dist\personal-music-0.5.0-windows-x64-setup.exe`，**66,164,101 B**，SHA-256 **`5e3b32d0489a5e3d902f413ec3e8b65945ac38a62fc4013bb80adb3c825365c6`**；**未签名**；`SHA256SUMS.txt` 仅 Windows 行且哈希一致 |
| 打包前合规校验 | SBOM root `0.5.0+5`；license-texts `146 components / 266 files / 4,051,177 B`、manifest sha256 `67d491ab145cb9c03021aca01d2e1a2947a16c774ea3055117cb4d26ef343a82`；FFmpeg pinned 二进制/51 条 SHA256SUMS/relink/source/config 材料通过 |
| 暂存 | **12,331 files / 286.1 MB**；`licenses\third-party-texts\` 含 manifest 共 267 文件；staged SBOM/通知/manifest 哈希与 `docs/release` 源一致（打包脚本断言） |

日志：`D:\toolchains\cache\logs\pc12-release-build.log`（1,772 B，sha256 `98ec5f25…d69c`）、`pc12-package.log`（7,006 B，`2e4e8df6…e2f2`）。构建/打包时工作树 clean（打包脚本未用 `-AllowDirty`）。

## 2. 安装、卸载与数据保留

- 安装前：安装目录与默认数据目录均不存在。
- 安装：`personal-music-0.5.0-windows-x64-setup.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG=...`（未传 `/NOICONS`、未传 `/DIR`）→ **exit 0，16.43 s**。
- 安装后：默认目录文件 **12,333 个 / 308,213,811 B**；安装目录 exe 版本 `0.5.0+5` / `0.5.0.5`、哈希同上；`ffmpeg\` 侧车哈希同上；`sbom.cdx.json` 360,599 B `17fa919e6a878736dfe7b9aa5c9ce32d1fa2198268b821900049dfa3ef4d508a`；`THIRD_PARTY_NOTICES.md` 149,647 B `dcc88e44…c2c1`；`licenses\third-party-texts\` **267 文件 / 4,236,018 B**，manifest sha256 `67d491ab…3a82`；`licenses\ffmpeg\compliance\` 完整（含 `source\ffmpeg-9.1\configure`、`licenses\LICENSE.md`、`COPYING.LGPLv2.1` 等）。
- 快捷方式：开始菜单 `personal-music.lnk` → 已安装 exe（工作目录为安装目录）、`Uninstall personal-music.lnk` → `unins000.exe`，均存在；桌面快捷方式不存在（安装器可选任务默认不勾选，未启用）。未以快捷方式启动（直接启动已安装 exe；目标/工作目录已验证）。
- 默认数据目录：安装器/应用启动前不存在；**未设 `PM_PC_DATA_DIR`**。走查前用 `services\pc_core\tool\seed_smoke_library.dart` 生成真实 SQLite 库（4 首夹具：APE/FLAC/MP3/Opus，标题 `Smoke APE 44100` 等；库根 `P:\apps\pc\build\pm-test-tmp\installed-smoke-v2\library`），复制到默认数据目录（`library.sqlite` 180,224 B + 空 `covers\`）。
- 卸载：`unins000.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG=...` → **exit 0，4.15 s**；安装目录删除、开始菜单目录删除；**默认数据目录保留**：`library.sqlite`（`5bd9d8de…d624`）、`remote_access.json`（`926f182f…8d56`）、`update_state.json`（`1221fbd2…f446`）在卸载前后哈希逐一相同。
- 清理：走查结束后删除本次创建的默认数据目录（确认不存在）与临时种子；无残留 `personal_music_pc` 进程；安装器/日志/截图保留于 `D:\toolchains\cache`。

## 3. 已安装版 UI 走查（无环境变量覆盖）

启动：直接运行 `%LOCALAPPDATA%\Programs\personal-music\personal_music_pc.exe`（cwd=安装目录；本 shell 中 `PM_PC_DATA_DIR`/`PM_FFMPEG_SIDECAR` 均为空），主窗口 `personal_music_pc` 5 s 内出现且响应（PID 6536）。日志 `pc12-installed-app-out.log` / `-err.log`（仅 Impeller 渲染提示）。

| 步骤 | 观察（截图见 §4） |
| --- | --- |
| 首次启动更新说明 | 显示一次性「更新检查说明」；选择「仅手动检查」后关闭；`update_state.json` 记录 `disclosureSeen=true, autoCheckEnabled=false`。**说明先于任何自动检查**；未点自动检查。 |
| 主界面 | 所有歌曲显示 4 首（`Smoke APE 44100`、`Smoke FLAC 44100`、`Smoke MP3 44100`、`Smoke Opus 48000`），来自默认数据目录的真实 SQLite 库；状态「4 首 · 按自定义顺序」。 |
| **APE 播放** | 点击 `Smoke APE 44100` 行 → 吸顶「正在播放：Smoke APE 44100 · Smoke Artist」、行「正在播放」徽标、底栏标题与进度；随后暂停在 0:01。**未设 `PM_FFMPEG_SIDECAR`**，仅可能使用安装目录 `ffmpeg\ffmpeg.exe`（pinned 哈希已核对）。 |
| **Opus 播放** | 点击 `Smoke Opus 48000` 行 → 「正在播放：Smoke Opus 48000 · Smoke Artist」、底栏与进度；暂停在 0:01。同样无环境变量覆盖，使用随包 sidecar。 |
| 设置 → 播放与音效 | 输出设备显示「跟随系统默认（当前：扬声器 (USBAudio2.0)）」；音效区可见。 |
| 设置 → 关于 | 版本 `v0.5.0`、构建 `5 · Windows x64`；源码仓库固定链接；自动检查显示已关闭；「检查更新」按钮可用。 |
| 真实更新检查 | 点击「检查更新」→「上次检查：2026-12-28 20:57」「暂无正式发布」「GitHub 上还没有已发布的正式版本…」；按钮冷却（25 秒）。`update_state.json`：`lastResult=noRelease, reason=notFound, lastCheckedAt=2026-12-28T12:57:32.280908Z`。说明固定 GitHub Releases API 真实可达，仓库当前无正式 Release；**未验证发现新版本/下载不自动安装的真实场景**（无发布物）。 |
| 离线法律文档 | 「隐私说明」与「开源许可与第三方声明」均在应用内离线打开（截图 10、16）；以 Markdown 原文显示。未点进完整 `THIRD_PARTY_NOTICES.md`（同文件已随安装包并哈希核对，集成测试 about_update 10 项覆盖离线读取与 Esc 返回）。 |
| 内嵌远程访问 | 设置 → 远程访问「启用远程访问」→ 状态运行中、地址 `http://127.0.0.1:8765`、6 位 PIN 与 5 分钟有效期、使用/锁定状态；`GET /api/info` 返回 200 `apiVersion=s3-02, version=0.1.0-s3.02, trackCount=4, capabilities{library,playlists,upload,tagEdit,pairing,...}=true`；无 token 访问 `/api/library/tracks` → **401**；`remote_access.json` 写 `enabled=true, port=8765, allowLan=false`。点「停止远程访问」后 `enabled=false`，8765 不可连（超时）。未做真实手机/LAN/PIN 配对（S3-02 已用真实回环测试）。 |
| 关闭应用 | 点击窗口关闭按钮 → 进程退出（alive=false），无崩溃日志。 |

## 4. 截图与日志（外部证据，不入库）

- 截图目录：`D:\toolchains\cache\pm12-smoke\screenshots\`（19 张；含探索性中间画面对，关键如下）：
  - `01-after-manual-only.png` 49,979 B `f7d27b7f…cca2`（选择仅手动检查后主界面，4 首）
  - `02-ape-paused.png` 50,031 B `ab1ea7d2…349d`（正在播放 Smoke APE 44100，暂停 0:01）
  - `03-opus-paused.png` 50,133 B `72dcf7cf…8690`（正在播放 Smoke Opus 48000，暂停 0:01）
  - `06-settings-scroll2.png` 59,045 B `62052c70…4f99`（远程访问/端口/LAN 开关/输出设备）
  - `07-settings-scroll3.png` 55,953 B `d1e8fcd0…43f9`（关于 v0.5.0 · 构建 5 · Windows x64）
  - `09-update-check-result.png` 68,442 B `fc6a10a2…164d`（真实检查 → 暂无正式发布，冷却 25 秒）
  - `10-legal-licenses.png` 73,856 B `e926d4a6…dba6`（隐私说明离线文档）
  - `16-legal-third-party-opened2.png` 49,699 B `10433909…3881`（开源许可与第三方声明离线文档）
  - `18-remote-access-enabled.png` 53,319 B `c8fd87e6…1107`（远程访问运行中、http://127.0.0.1:8765、PIN 状态；PIN 原值不写入证据）
  - `19-remote-access-stopped.png` 54,252 B `a3ece026…b40c99`（停止后状态）
- 应用日志：`pc12-installed-app-out.log` 1,150 B `ecaf0799…80f`；`-err.log` 134 B `9ca3abfe…fd59`。
- 安装/卸载日志：`pc12-install-inno.log` 5,004,648 B `bebf8b9b…e81f`；`pc12-uninstall-inno.log` 2,192,724 B `1cf9c149…3d5c`。

## 5. 未验证 / 限制（不得据此宣称正式发布）

- 非正式发布：未打 tag、未签名；未验证 SmartScreen 交互、干净 Win11、标准用户/UAC 交互（本次为普通用户 84574 的每用户安装，但非全新系统）、中文用户路径/非 ASCII 用户名、默认目录被占用/无权限、旧版本覆盖升级（0.4.0→0.5.0 R2 的覆盖/数据保留证据见 `2026-12-28-pc-install-drill.md`；本次针对新 PC12 安装器未重做覆盖升级）。
- 未做界面内所有功能：仅走查了核心播放、APE/Opus 随包 sidecar、设置/关于/离线法律、真实更新检查、远程访问启停与只读 info/401。未在已安装版中做上传、标签编辑（无 UI）、歌单/队列持久化/主题/焦点/读屏全量巡检；这些由既有集成测试覆盖，不等同于安装版手工全量验收。
- 更新检查只验证了真实网络下「无正式发布（notFound）」；未验证有 Release 时的版本发现、平台资产匹配、限流/超时真实场景；未验证默认浏览器打开 Release 页面（未点击「打开 Releases」）。
- 未验证实际可闻音频输出（仅引擎播放状态/进度、输出设备枚举与随包 sidecar 哈希）；未验证拔插输出设备/真实物理掉线；未验证 APE/Opus 长文件。
- 远程访问：未做真实手机/物理 LAN、防火墙弹窗、PIN 配对成功/锁定/撤销在安装版中的走查（S3-02 真实回环集成已覆盖）；未启用 allowLan。
- 未验证第二卷/磁盘满/断电/真实 ACL/SMB 等（见 `2026-12-28-pc12-kill-recovery.md` 的 not_executed）；正式发布门禁/S5-02 仍不通过。

## 6. 最终 HEAD 复验与产物差异

- 最终文档提交后 HEAD `05271a1`（工作树 clean）重新执行 `package-windows.ps1 -Version 0.5.0 -Build 5 -SkipBuild -OutputDir D:\toolchains\cache\pm12-dist-final` → exit 0；产物 **66,164,845 B / SHA-256 `0426843395d9ac7314075a7f59fcfe3791767494ab5fa3f45f4e8bb421f16bb2`**，未签名；`SHA256SUMS.txt` 哈希一致；log `pc12-final-package.log`（7,030 B `1d7bbc6c…1271`）。未重新构建 Release（runner 仍为 `@8683daa` 构建的同一文件）。
- **载荷差异核对**：把 §1 已走查安装器（`5e3b32d0…65c6`）与最终 HEAD 安装器（`04268433…16bb2`）分别静默安装到独立测试目录（`/DIR=D:\toolchains\cache\pm12-compare-old|final`、`/NOICONS`；均 exit 0、各 12,333 文件），逐文件 SHA-256 比较：**仅 2 处不同**——`README.md`（21,397→24,655 B；本轮文档更新）与 `unins000.dat`（3,343,511→3,394,319 B；安装器安装时按安装路径/日志生成，非应用载荷）。其余 `personal_music_pc.exe`、`data\app.so`、`data\flutter_assets\assets\legal\*`、`ffmpeg\*`、`pm_bridge.dll`、`sqlite3*.dll`、`licenses\third-party-texts\*`、`licenses\ffmpeg\compliance\*`、`sbom.cdx.json`、`THIRD_PARTY_NOTICES.md` 等**全部逐字节一致**（12,331 个共同文件）。因此 §3 的已安装版 UI 走查适用于最终安装器的同一运行载荷；最终安装器本身也已在测试目录完成静默安装/卸载（exit 0，目录删除）。
- **最终 HEAD 干净克隆复验**（`pm12-clone-final-lf/crlf`，`git clone --no-local`，HEAD 05271a1）：core.autocrlf=false/true 下均 `git status` 干净；validator 均 146 组件/266 文件/4,051,177 B、`validation_errors=0`；SBOM `17fa919e…508a`、通知 `dcc88e44…c2c1`、manifest `67d491ab…3a82` 均与仓库一致；`LICENSE-other.md` 保持 6,176 B/124 CRLF；log `pc12-final-clone-validate.log`（1,260 B `6cc5d49c…e67d`）。crlf 克隆 `package-windows.ps1 -SkipBuild -SkipInstallerCompile` preflight exit 0（staging 12,331 文件/286.1 MB；log `pc12-final-clone-preflight.log` 4,884 B `51036d3c…01f9`）；lf 克隆 `flutter pub get --offline` + 生成器 `--scope release --strict` exit 0，产物无 diff（log `pc12-final-clone-generator.log` 5,832 B `934ae464…4702`）。
- **QA 复核**：见 [QA 报告](2026-12-28-pc12-qa.md) 的修复复核/最终 HEAD 节；仍未验证项与 S5 不可放行结论保持不变。

