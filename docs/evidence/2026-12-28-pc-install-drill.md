# PC 候选 0.5.0+5：Windows Release 构建、安装器打包、覆盖升级与已安装 exe 启动演练证据（2026-12-28）

- 日期：2026-12-28（Asia/Hong_Kong）
- 任务：task-12（R2，release-dev）
- 基线：`main @ 68ff4a08c555dd3c803e32ea83b48793bec9a3c1`（下称 `68ff4a0`）；`apps/pc/pubspec.yaml` = `0.5.0+5`；SBOM 根版本 = `0.5.0+5`（327 组件，sha256 `aa5341b1a74823c15d04e087d00c4210c860d15fda576ac1c73f6a88829f038c`）。
- 执行顺序：先在干净树完成 Release 构建与安装器打包（构建/打包结束时 `git status --porcelain` 为空、HEAD 仍为 `68ff4a0`），再做安装/覆盖升级/启动/卸载演练，最后才改文档。
- 约束：未改代码/pubspec/依赖、未 commit、未打正式 tag、未推远端、未改 docs/开发记录；未使用真实曲库/真实用户数据；未做 clean Win11、标准用户、签名/SmartScreen 或正式发布。
- 证据性质：本报告只证明候选 `0.5.0+5` 在本机（当前用户、隔离测试目录）的构建/打包/覆盖升级/启动/数据保留；**不等于正式发布，S5-02 仍未完成，法务审核仍未完成**。

## 1. 前置条件核对

- `git rev-parse HEAD` = `68ff4a08c555dd3c803e32ea83b48793bec9a3c1`；构建与打包前后 `git status --porcelain` 为空。
- 旧安装器：`D:\toolchains\cache\pm-release-final-dist\personal-music-0.4.0-windows-x64-setup.exe`，65,859,103 B，SHA-256 `d9df0e1433615586d27ecca8f10eb276c2772383cc23654058ef1c02962732be`（与既有证据一致）。
- `D:\toolchains\cache\pm-upgrade-drill`、`%LOCALAPPDATA%\personal-music`（`C:\Users\84574\AppData\Local\personal-music`）、`P:\apps\pc\build\pm-upgrade-drill-data` 在演练前均不存在（`False`）。
- 数据夹具：`P:\apps\pc\build\pm-test-tmp\default-ui\library.sqlite`（176,128 B）与 `covers\`（目录存在但 0 文件）；DB 经只读 SQLite 打开校验：13 张表，`tracks`/`playlists`/`playlist_items` 行数均为 0（空库但 schema 有效）。
- SBOM 固定 1.5 schema 复核（复用 R1b 临时目录 `%TEMP%\pm-jsonschema` 与 `%TEMP%\pm-cdx15-schema`）：`jsonschema 4.26.0`、固定 commit `c320fc0f0b46873864927d9d5684eea7ba439728`、`validation_errors=0`、退出码 0（针对 0.5.0+5 的 327 组件 SBOM，sha256 `aa5341b1…038c`）。

## 2. Release 构建（P:\apps\pc）

命令（工作目录为仓库根；`pc-build.ps1` 内部映射/使用 `P:` 并加载 `env.ps1`）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File P:\scripts\pc-build.ps1 -Release -PmVersion 0.5.0 -PmBuild 5
```

日志：`D:\toolchains\cache\logs\pc-s3-02-candidate-0.5.0-build.log`（904 B，sha256 `d1bb0da8cc3b4d3c463b3313292b03226edea8d5ab079bf504bf2f19115ab88a`；命令输出写入日志，退出码标记 `BUILD_EXIT=0`；构建日志已从 UTF-16 规范化为 UTF-8 并修正末尾退出码标记）。

- 退出码：**0**；`Building Windows application... 91.8s`；`√ Built build\windows\x64\runner\Release\personal_music_pc.exe`；`Copied FFmpeg sidecar (4 files) to P:\apps\pc\build\windows\x64\runner\Release\ffmpeg`。
- 产物：`P:\apps\pc\build\windows\x64\runner\Release\{personal_music_pc.exe, flutter_windows.dll, pm_bridge.dll, sqlite3.dll, sqlite3_flutter_libs_plugin.dll, file_selector_windows_plugin.dll, data\, ffmpeg\}`；无 `data\flutter_assets\kernel_blob.bin`（Release 标记）。
- `personal_music_pc.exe`：92,160 B，FileVersion/ProductVersion **0.5.0+5**，四段版本 **0.5.0.5**，SHA-256 `1ad4d51bc53b2135fce9ceb4dd7987f8f57ad76d5c0e27cb4700017347d292f9`。
- 随包 ffmpeg（构建输出 `ffmpeg\`）：`ffmpeg.exe` 2,935,296 B / `88fae6abc7d4fe1d71b7c263ccc2bfadcdc2c9ba2b0ec2cb0a6f3c26d52d52ee`；`ffprobe.exe` 2,712,064 B / `263767a37bed72b1706fd6f74eeae5c0919374d116342c96335ec81e8f826a1d`；`manifest.json` 2,285 B / `fd7ec25ac90a9433ba288b72339c9460f751efffcb4bf425ca26ff50b4b46b99`；`SHA256SUMS.txt` 5,126 B / `b8e0a8f3a6bd0a6c50f4a69917f97eeb1833497f62486055ccf611afe8eaa5e1`。
- 构建完成后 `git status --porcelain` 为空、HEAD 仍为 `68ff4a0`。

## 3. 真实安装器打包

命令（未用 `-AllowDirty`、未用 `-RequireTag`）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File P:\scripts\package-windows.ps1 `
  -Version 0.5.0 -Build 5 -SkipBuild `
  -RunnerDir P:\apps\pc\build\windows\x64\runner\Release `
  -OutputDir D:\toolchains\cache\pm-s3-02-candidate-dist
```

日志：`D:\toolchains\cache\logs\pc-s3-02-candidate-0.5.0-package.log`（2,900 B，sha256 `3fac4550fbba7a0204864698fc968f3f9e61aaeacf82937876b0a34946d62483`，退出码标记 `PACKAGE_EXIT=0`；日志规范化为 UTF-8）。

- 打包前检查：`Working tree is clean.`、`Git HEAD: 68ff4a08c555dd3c803e32ea83b48793bec9a3c1`、`Release identity: v0.5.0 build 5 (quad 0.5.0.5, asset personal-music-0.5.0-windows-x64-setup.exe)`、`SBOM root version matches: 0.5.0+5`。
- 退出码：**0**；`[package-windows] DONE`；Inno Setup 7.1.1，压缩 `lzma2/max`，签名 `NONE`；暂存 **12,064 文件 / 282.5 MB**；工作目录 `D:\toolchains\cache\pm-package\pm-0.5.0-b5-20261228-182646-8060df36` 在退出时清理。
- 产物：`D:\toolchains\cache\pm-s3-02-candidate-dist\personal-music-0.5.0-windows-x64-setup.exe`，**66,072,244 B**，SHA-256 **`b8f228043bcf296fa51dd48c2c744e92ef4382dac4898328b99d44df78a5fc17`**；**未签名**（SmartScreen 会警告；必须披露）。
- `SHA256SUMS.txt`（`D:\toolchains\cache\pm-s3-02-candidate-dist\SHA256SUMS.txt`，109 B，sha256 `62a3f1c7aa95521cb4ee4e5a1be85b0998a7eecca5accc283245aa293ddc636f`）内容：

```text
b8f228043bcf296fa51dd48c2c744e92ef4382dac4898328b99d44df78a5fc17  personal-music-0.5.0-windows-x64-setup.exe
```

- 打包警告（如实保留）：`docs/release/license-texts/`（A5 每组件许可证原文包）不存在，未打包；通知/SBOM 未覆盖 Android Gradle/Maven 依赖与 Android Media3 FFmpeg 扩展；`SHA256SUMS.txt` 只列出 Windows 安装器，正式双端发布需合并 Android APK 等资产。
- 打包完成后 `git status --porcelain` 为空、HEAD 仍为 `68ff4a0`。

## 4. 安装、覆盖升级、启动与卸载演练

全程使用独立测试目录与夹具数据，不触碰真实曲库；日志 `D:\toolchains\cache\logs\pc-s3-02-candidate-0.5.0-drill.log`（9,493 B，sha256 `de60b5fb954985bc9ef9b8752fa622f4d637fd1031d15e8f20c18130545a7ddf`）。安装器自身日志：`pc-s3-02-candidate-0.5.0-install-old-inno.log`（4,678,140 B）与 `pc-s3-02-candidate-0.5.0-install-new-inno.log`（6,175,706 B），均以 `Installation process succeeded.` 结束。

### 4.1 静默安装旧版 0.4.0+4

- 旧安装器参数：`/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /NOICONS /DIR=D:\toolchains\cache\pm-upgrade-drill /LOG=<old-inno-log>`（`Start-Process -Wait`）。
- `OLD_INSTALL_EXIT=0`，耗时 **19.19 s**；安装前/后默认数据目录均未创建（`defaultData_exists=False`）。
- 安装目录：**12,066 文件 / 303,149,629 B**（注：旧证据 [Windows 安装验证](2026-12-28-windows-install-validation.md) 记录为 12,066 文件 / 303,125,111 B，本次实测字节数相差 24,518 B，文件数一致，未进一步调查；旧 exe/ffmpeg/法务文件哈希与旧安装器一致）。
- 已安装旧 exe：FileVersion/ProductVersion **0.4.0+4**，四段 **0.4.0.4**，SHA-256 `d928104ef62934719e7d7bebeb371fe1084d130e0570370391d2cf18b9cfbba9`。
- 安装目录关键文件（旧版）：`ffmpeg\ffmpeg.exe`=`88fae6ab…d52ee`、`ffmpeg\ffprobe.exe`=`263767a3…26a1d`、`ffmpeg\manifest.json`=`fd7ec25a…6b99`、`ffmpeg\SHA256SUMS.txt`=`b8e0a8f3…a5e1`、`sbom.cdx.json` 683,645 B/`bc306bd9…8c26`、`THIRD_PARTY_NOTICES.md` 205,618 B/`c73a2ded…a71b`、`licenses\{learning,disclaimer,privacy,licenses}.md`、`unins000.exe` 4,415,990 B/`82b8cf3d…9627`。

### 4.2 准备默认用户数据哨兵与有效 DB

- 在 `%LOCALAPPDATA%\personal-music`（原不存在）创建数据目录：
  - `library.sqlite`：从夹具 `P:\apps\pc\build\pm-test-tmp\default-ui\library.sqlite` 复制（176,128 B，SHA-256 `083f830eff620a09a22a7f2e41213d3b879edfb176b0c0e28e424a434500fdaa`；SQLite 有效，13 张表，空库 0 行）。
  - `covers\`：夹具 covers 为空（0 文件），复制目录后放入哨兵 `covers\upgrade-drill-cover-sentinel.txt`（SHA-256 `bee5e129f4ae1d8419cb5bab2c83fb82b1ef11104d578e0992c345d4a59f1e2d`）。
  - `upgrade-drill-sentinel.txt`：数据哨兵（SHA-256 `608de6f49e60d6485a29a9427ad176cc98681e3d823aa16a2a2b14b97869b93b`）。
- 默认数据目录基线清单（3 文件）：`D:\toolchains\cache\logs\pc-s3-02-candidate-0.5.0-data-before-upgrade.txt`。
- 另建隔离数据目录 `P:\apps\pc\build\pm-upgrade-drill-data`（复制同一夹具 `library.sqlite` + 空 `covers\`），仅供已安装 exe 以 `PM_PC_DATA_DIR` 环境变量启动使用；**默认数据目录与隔离目录分开记录**。

### 4.3 启动已安装旧 exe（0.4.0+4）

- 启动方式：.NET `ProcessStartInfo`（`UseShellExecute=false`），`WorkingDirectory` = 安装目录，`EnvironmentVariables["PM_PC_DATA_DIR"] = P:\apps\pc\build\pm-upgrade-drill-data`；未使用默认 `%LOCALAPPDATA%\personal-music` 作为运行数据目录（本机 DSH 子进程写盘位置限制与隔离可变状态考虑；两种路径如实记录）。
- 进程 PID **28132**；主窗口出现耗时 **0.8456 s**，主窗口标题 `personal_music_pc`（Hwnd 19533234）；**存活超过 5 s**（检查点 elapsed=5.35 s，`hasExited=False`）；随后 `Stop-Process -Force`，`OLD_LAUNCH_STOPPED=True`。
- 启动后默认数据目录 3 个文件哈希与基线一致（未被启动/环境变量写入改动）；隔离数据目录保持 `library.sqlite` + 空 `covers\`。

### 4.4 静默覆盖安装候选 0.5.0+5（同一目录）

- 新安装器参数：`/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /NOICONS /DIR=D:\toolchains\cache\pm-upgrade-drill /LOG=<new-inno-log>`。
- `NEW_INSTALL_EXIT=0`，耗时 **22.46 s**。
- 覆盖后安装目录：**12,066 文件 / 307,091,730 B**。
- 已安装 exe 被替换：FileVersion/ProductVersion **0.5.0+5**，四段 **0.5.0.5**；SHA-256 **`1ad4d51bc53b2135fce9ceb4dd7987f8f57ad76d5c0e27cb4700017347d292f9`**（与构建产物一致；`EXE_REPLACED=True`）。
- 安装目录关键文件（新版）校验：
  - `ffmpeg\ffmpeg.exe` = `88fae6ab…d52ee`、`ffmpeg\ffprobe.exe` = `263767a3…26a1d`、`ffmpeg\manifest.json` = `fd7ec25a…6b99`、`ffmpeg\SHA256SUMS.txt` = `b8e0a8f3…a5e1`（与 pinned/旧版一致）。
  - `sbom.cdx.json` 667,275 B / `aa5341b1a74823c15d04e087d00c4210c860d15fda576ac1c73f6a88829f038c`（与仓库 `docs/release/sbom.cdx.json` 一致）；`THIRD_PARTY_NOTICES.md` 203,867 B / `698e17b6…b9e82`；`LICENSE` 1,067 B / `acc68203…a0ca`；`README.md` 18,715 B / `d5ed0bc3…b794`。
  - `licenses\learning.md` = `17a1df75…7149`、`disclaimer.md` = `3e0a3a6c…a7d4`、`privacy.md` = `702343cb…af43`、`licenses.md` = `53e5fbf6…097f`、`install-notes.txt` 2,094 B / `9af92c6b…dcd`（与仓库 `docs/release/legal/*.md` 源一致）。
  - `licenses\ffmpeg\`：`manifest.json`、`bin\ffmpeg.exe`、`bin\ffprobe.exe`、`compliance\README.md`（3,438 B）、`compliance\source\ffmpeg-9.1\configure`、`source\ffmpeg-9.1.tar.xz`（12,557,532 B / `1a4d394a…433`）、`compliance\relink\relink-ffmpeg.sh`、`config\configure.args.txt` 均存在且哈希非空。
- **数据保留**：覆盖升级前后默认数据目录 3 个文件哈希一致，`DATA_UNCHANGED_AFTER_UPGRADE=True`（`diffCount=0`）；`%LOCALAPPDATA%\personal-music` 仍存在；基线/升级后清单都保存于 `D:\toolchains\cache\logs\pc-s3-02-candidate-0.5.0-data-{before-upgrade,after-upgrade}.txt`。

### 4.5 启动已安装新 exe（0.5.0+5）

- 启动方式同旧版：`ProcessStartInfo` + `WorkingDirectory`=安装目录 + `PM_PC_DATA_DIR=P:\apps\pc\build\pm-upgrade-drill-data`。
- 进程 PID **24388**；主窗口出现耗时 **0.5816 s**，主窗口标题 `personal_music_pc`（Hwnd 47514078）；**存活超过 5 s**（检查点 elapsed=5.3 s，`hasExited=False`）；随后 `Stop-Process -Force`，`NEW_LAUNCH_STOPPED=True`。
- 启动后默认数据目录哈希仍与基线一致；隔离数据目录未被写入改动（仅 `library.sqlite` + `covers\`）。

### 4.6 静默卸载与清理

- `unins000.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART`：`UNINSTALL_EXIT=0`，耗时 4.13 s；安装目录 `D:\toolchains\cache\pm-upgrade-drill` 已删除（`install_dir_exists_after_uninstall=False`）。
- 卸载后默认数据目录 3 个文件哈希仍与基线一致：`DATA_UNCHANGED_AFTER_UNINSTALL=True`（`diffCount=0`）；清单 `...-data-after-uninstall.txt` 与 `...-data-before-upgrade.txt` 完全一致。
- 本演练创建的 `%LOCALAPPDATA%\personal-music`（原不存在）与隔离数据目录 `P:\apps\pc\build\pm-upgrade-drill-data` 已清理（`CLEANED_DEFAULT_DATA_DIR=1`、`CLEANED_ISOLATED_DATA_DIR=1`），清理后均不存在；临时 DB 校验脚本已删除。
- 未残留 `personal_music_pc` 进程。

## 5. 日志与清单文件

均在 `D:\toolchains\cache\logs\`：

| 文件 | 说明 |
| --- | --- |
| `pc-s3-02-candidate-0.5.0-build.log` | Release 构建日志（退出码 0；sha256 `d1bb0da8…ab88a`） |
| `pc-s3-02-candidate-0.5.0-package.log` | 安装器打包日志（退出码 0；sha256 `3fac4550…62483`） |
| `pc-s3-02-candidate-0.5.0-install-old-inno.log` | 旧版 Inno 安装日志（4,678,140 B） |
| `pc-s3-02-candidate-0.5.0-install-new-inno.log` | 候选 Inno 覆盖安装日志（6,175,706 B） |
| `pc-s3-02-candidate-0.5.0-drill.log` | 安装/升级/启动/卸载演练总日志（9,493 B；sha256 `de60b5fb…7ddf`） |
| `pc-s3-02-candidate-0.5.0-data-before-upgrade.txt` | 默认数据目录升级前哨兵/DB 哈希清单（3 文件） |
| `pc-s3-02-candidate-0.5.0-data-after-upgrade.txt` | 覆盖升级后清单（与基线一致） |
| `pc-s3-02-candidate-0.5.0-data-after-uninstall.txt` | 卸载后清单（与基线一致） |

## 6. 未做 / 限制

- 未打正式 tag `v0.5.0`，未用 `-RequireTag`，不是带 tag 正式发布；未 commit、未推远端。
- 未在 clean Win11 x64 机器/标准用户账户/VM 上演练；未验证管理员/UAC 行为（当前为每用户测试目录安装）；未验证开始菜单/桌面快捷方式（本次沿用 `/NOICONS`）。
- 未做签名/SmartScreen 实际交互验证（安装器未签名，已知披露）；未验证正式 `package-windows.ps1 -RequireTag` 发布流程与最终双端 `SHA256SUMS.txt`（当前只含 Windows 安装器行）。
- 两个 exe 的运行演练均通过 `PM_PC_DATA_DIR` 指向隔离目录；未验证不设该环境变量、直接以默认 `%LOCALAPPDATA%\personal-music` 启动；默认目录用于安装器升级/卸载的数据保留哨兵验证（DB 为空库夹具，非真实用户曲库）。
- 未做界面内导航/播放/关于页/法律页/更新检查真实网络/远程访问设置等 UI 功能验收；未验证不设 `PM_FFMPEG_SIDECAR` 时 APE/Opus 实际播放走随包 ffmpeg；未验证真实手机/LAN/Android App。
- 打包警告：`docs/release/license-texts/`（A5 每组件许可证原文包）未提供；Android Gradle/Maven 与 Android Media3 FFmpeg 扩展未纳入（P1 阻塞）；这些未关闭。
- 法务/所有者复核、C-05 正式下载页/Android 资产、正式发布演练、S5-02 收口均未完成；**结论仍为不可正式发布**。

## 7. 结论

- 候选 `0.5.0+5` 在干净树 `68ff4a0` 下完成真实 Release 构建（exe 0.5.0.5/0.5.0+5）与真实未签名安装器打包（66,072,244 B，SHA-256 `b8f228043bcf296fa51dd48c2c744e92ef4382dac4898328b99d44df78a5fc17`），日志与产物已记录。
- 在独立测试目录完成了 0.4.0+4 → 0.5.0+5 静默覆盖升级：安装目录 exe 版本由 0.4.0.4 变为 0.5.0.5；旧/新 exe 均验证主窗口出现并存活 ≥5 s；默认数据目录哨兵与有效空库 DB/封面临时哨兵在升级、启动、卸载后哈希均未变化；静默卸载成功删除测试安装目录。
- 本演练不改变 S5-02 未完成、法务审核未完成、未正式发布的结论；也未替代 clean Win11/标准用户/签名/正式 tag 发布和 Android 合规门禁。
