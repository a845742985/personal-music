# Windows Release 构建、真实安装器打包与静默安装/卸载验证（2026-12-28）

> 性质：lead 在真实工作树上执行的验证，不是最终正式发布；未创建正式发布 tag，未做真实干净 Win11 机器演练。仅用合成/复制夹具与测试目录，不触碰用户曲库/真实用户数据。
> 基线：干净 worktree `D:\toolchains\cache\pm-release-final` @ `a9f8e61`（含 PC9-A/B/C/D、WB-A/B、WB FRB 适配器、WB-D；不含 WB-C 测试/尚未提交的文档更新）。

## 1. Release 构建

- 命令：`scripts\pc-build.ps1 -Drive Q: -Release -PmVersion 0.4.0 -PmBuild 4`（干净 worktree；`PM_CARGOKIT_TARGET_DIR=D:\pc-cargokit-release-final`）。
- 结果：exit 0；`Building Windows application... 231.6s`；`√ Built build\windows\x64\runner\Release\personal_music_pc.exe`；`Copied FFmpeg sidecar (4 files) to Q:\apps\pc\build\windows\x64\runner\Release\ffmpeg`。
- 输出：`personal_music_pc.exe` FileVersion/ProductVersion **0.4.0+4**、`pm_bridge.dll`、`flutter_windows.dll`、`sqlite3.dll`、`ffmpeg/{ffmpeg.exe,ffprobe.exe,manifest.json,SHA256SUMS.txt}`；ffmpeg/ffprobe SHA-256 与 pinned 值（`88fae6…d52ee` / `263767…26a1d`）一致。日志：`D:\toolchains\cache\logs\pc-release-final-build.log`。

## 2. 真实安装器打包

- 命令（在 pm-release-final 执行）：`scripts\package-windows.ps1 -Version 0.4.0 -Build 4 -SkipBuild -AllowDirty -RunnerDir ...\runner\Release -OutputDir D:\toolchains\cache\pm-release-final-dist`。
- 结果：exit 0，`[package-windows] DONE`；安装器 `personal-music-0.4.0-windows-x64-setup.exe`，**65,859,103 bytes**，SHA-256 **`d9df0e1433615586d27ecca8f10eb276c2772383cc23654058ef1c02962732be`**；`SHA256SUMS.txt` 仅一行 Windows 安装器（与计算值一致）；版本 0.4.0+4 / 0.4.0.4；**未签名**（SmartScreen 会提示；最终发布需披露或签名）；Inno Setup 7.1.1 商业/非商业许可边界见打包证据。
- 打包含：Flutter Release 产物、`ffmpeg/` 4 文件、`licenses/ffmpeg/{bin,compliance,manifest.json,SHA256SUMS.txt}`、`LICENSE`、`README.md`、`THIRD_PARTY_NOTICES.md`、`sbom.cdx.json`、四份法律文本；脚本提示 `SHA256SUMS.txt` 仅覆盖 Windows（正式双端需加 Android APK）。日志：`D:\toolchains\cache\logs\pc-final-package.log`。
- 说明：使用 `-AllowDirty` 因 worktree 内有构建产物；`-SkipBuild` 复用 §1 的真实 Release；这不是带 tag 的正式发布构建。

## 3. 静默安装（测试目录）

- 命令：安装器 `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /NOICONS /DIR=D:\toolchains\cache\pm-install-test`（`Start-Process -Wait`）。
- 结果：`INSTALL_EXIT=0`；安装目录 **12,066 文件 / 303,125,111 bytes**；根目录含 `personal_music_pc.exe`（FileVersion/ProductVersion 0.4.0+4）、`ffmpeg/`、`licenses/`、`data/`、`LICENSE`、`README.md`、`THIRD_PARTY_NOTICES.md`、`sbom.cdx.json`、`unins000.exe`；`ffmpeg/{ffmpeg.exe,ffprobe.exe,manifest.json,SHA256SUMS.txt}` 存在；`licenses/ffmpeg/{bin,compliance,manifest.json,SHA256SUMS.txt}` 存在。
- 安装前 `%LOCALAPPDATA%\personal-music` 不存在；安装后同样未创建（静默安装未启动应用）。

## 4. 静默卸载

- 命令：`unins000.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART`；`UNINSTALL_EXIT=0`。
- 之后安装目录 `D:\toolchains\cache\pm-install-test` **已删除**；`%LOCALAPPDATA%\personal-music` 仍不存在（未产生/未删除用户数据）。

## 5. 结论与未验证

- 已实测：真实 Release 构建（含 bundled pinned sidecar）→ 真实安装器打包 → 静默安装到独立测试目录 → 静默卸载清理；版本、关键文件、合规材料、SHA-256 一致。
- **未验证**：启动已安装 exe 后的窗口/播放/更新检查、开始菜单/桌面快捷方式与 `/NOICONS` 行为（本次用 /NOICONS）、升级覆盖安装保留数据、卸载保留**已有**用户数据的专项（本次安装前无用户数据）、真实干净 Win11 x64 机器/标准用户、签名与 SmartScreen 行为、Android 双端 Release / `SHA256SUMS.txt` 合并、正式 tag 的 `-RequireTag` 发布流程。
- **S5 发布门禁仍未通过**：Android Gradle/Media3 FFmpeg 依赖材料 P1、法务审核、release 合规 `--strict`/下载页披露与正式发布演练未完成；不得把本验证当作正式发布。