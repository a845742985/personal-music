# Windows 发布打包与安装器运行说明（S5-03，准备稿）

> 状态（2026-12-28）：**打包工具、干跑与真实验证记录已准备（lead 已在干净 worktree @a9f8e61 完成 0.4.0+4 真实 Release 构建、安装器产出与静默安装/卸载验证；R2 已在干净树 @68ff4a0 完成候选 0.5.0+5 构建、未签名安装器打包、0.4.0+4→0.5.0+5 覆盖升级、旧/新已安装 exe 启动与数据保留演练，均未签名、非正式发布，详见 [安装验证](../evidence/2026-12-28-windows-install-validation.md)、[候选安装演练](../evidence/2026-12-28-pc-install-drill.md)）；带 tag 的正式发布打包尚未执行，S5 发布门禁仍未通过，不得把本文件当作放行结论。PC12（2026-12-28）已将 A5 许可证原文包与发布级依赖拆分接入打包脚本并完成 staging 干跑（未编译新安装器）；记录见 [PC12 合规证据](../evidence/2026-12-28-pc12-compliance.md)。**
> 实际发布由 lead 在 PC2 UI、PC9-A/PC9-B、S4-03 合并及 S5-02 阻塞关闭后执行；执行步骤见 §11，验证证据见 [docs/evidence/2026-12-28-windows-packaging.md](../../docs/evidence/2026-12-28-windows-packaging.md)。

## 1. 交付物与角色

| 文件 | 角色 |
| --- | --- |
| [scripts/package-windows.ps1](../../scripts/package-windows.ps1) | Windows Release 打包主入口（ASCII-only，Windows PowerShell 5.1）。校验 → 构建 → 校验 runner/FFmpeg → 组装暂存树 → ISCC 编译 → 发布 setup + SHA256SUMS。 |
| [scripts/installer/personal-music.iss](../../scripts/installer/personal-music.iss) | Inno Setup 安装器脚本；版本、构建号、安装暂存目录、ISCC 输出目录/文件名全部由打包脚本以 `--define` 注入，没有发布默认值。 |
| [scripts/pc-build.ps1](../../scripts/pc-build.ps1) | 新增 `-Release` 的 `-PmVersion`/`-PmBuild`/`-ReleaseDartDefines` 参数：传 `--build-name`/`--build-number` 与 `PM_VERSION`/`PM_BUILD`/`PM_RELEASE_BUILD=true` dart-define；不带这些参数时 Debug 行为不变。 |
| [docs/release/windows-version-resource.patch](windows-version-resource.patch) | 可选的 Runner.rc/runner CMakeLists 版本资源注入补丁（当前**未应用**，见 §7）。 |
| [docs/release/RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) | 发布门禁清单（新增 F 节 Windows 安装器项）。 |

## 2. 前置条件

1. **仓库与工具链**：仓库根目录执行；`scripts/env.ps1` 提供的 Flutter 3.50.4 / Dart 3.14.4 / Rust 1.101 MSVC / VS 2022 Build Tools / CMake / Ninja / FRB 2.13.0（见 [apps/pc/README.md](../../apps/pc/README.md)）。打包脚本不安装工具链。
2. **Inno Setup 7.1.1（已安装，D 盘）**：`D:\toolchains\inno-setup\ISCC.exe`。安装包来自官方下载页指向的 GitHub Release `is-7_1_1`：
   - URL：`https://github.com/jrsoftware/issrc/releases/download/is-7_1_1/innosetup-7.1.1-x64.exe`（官方页面 `https://jrsoftware.org/isdl.php` / `https://jrsoftware.org/inno-setup/downloads` 推荐版本，2026-10-28）。
   - 大小 14,336,568 B；SHA-256 `8a5a6711c3766a6e5fb74f280ba0e3551e719ce94538d901fdbd1f8f9920b3f0`，与 GitHub Release 资产 digest 一致；`.issig` 旁文件（380 B，SHA-256 `7d5b2443aa696254b6075311a77a6b838b3aa34f1db856a0873b2c73076bea69`）同步下载。
   - Authenticode：`Valid`，签名者 `CN=Pyrsys B.V.`（签发者 Sectigo Public Code Signing CA R36，指纹 `E0AB19C8D38CBF9C44709925122A7A02F8C70CB7`，有效期至 2028-03-10），时间戳签名者 Sectigo Public Time Stamping Signer R37；安装后的 `ISCC.exe` 同样为 Valid / Pyrsys B.V.，`ISCC.exe --version` = `7.1.1`（`ISCC.exe` SHA-256 `e0f9f1dc32032650c6629f6dee41eb6d20ba140e4e3c07c25d8a24f9ba781644`）。
   - 安装方式：`innosetup-7.1.1-x64.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /CURRENTUSER /NOICONS /DIR=D:\toolchains\inno-setup`（当前用户安装，HKCU 卸载项 `Inno Setup 7.1.1`）。原始安装包保留在 `D:\toolchains\cache\downloads\innosetup-7.1.1-x64.exe`。
   - 许可记录：`license.txt` 为 Inno Setup License（Jordan Russell / Martijn Laan，允许为任何目的使用、修改并再分发，需保留版权与许可声明，不得冒称原作者）。本机 7.1.1 编译器在未输入商业许可密钥时输出 `Non-commercial use only`；官方购买页要求商业用户（年收入超过 USD 5000 等）购买商业许可（“not strictly required”，但明确 request）。本项目为个人学习/自用、MIT 开源、无商业服务或 SLA，按非商业模式使用；若未来商业分发或达到该门槛，需由所有者购买商业许可或重新评估。只使用编译后的安装器，不再分发 Inno Setup 编译器本身；如分发编译器文件，必须随附其许可与版权声明。此记录关闭清单 D4（“记录许可”），不等于对商业使用的法律结论。
3. **FFmpeg sidecar 包（仓库外，D 盘）**：默认 `D:\toolchains\ffmpeg-sidecar`，包含 `manifest.json`、`SHA256SUMS.txt`、`bin\{ffmpeg.exe,ffprobe.exe}`、`compliance\**`（完整源码/构建树、源码归档、relink 静态库/头文件/命令/脚本、config、licenses、README）。固定二进制：
   - `ffmpeg.exe` SHA-256 `88fae6abc7d4fe1d71b7c263ccc2bfadcdc2c9ba2b0ec2cb0a6f3c26d52d52ee`（2,935,296 B）
   - `ffprobe.exe` SHA-256 `263767a37bed72b1706fd6f74eeae5c0919374d116342c96335ec81e8f826a1d`（2,712,064 B）
   - 打包脚本会重新核验 pinned 哈希、manifest、LGPL-only configure（`--disable-gpl --disable-nonfree --disable-version3`）、版本记录、relink/source/config 材料以及 `SHA256SUMS.txt` 中列出的全部文件（含全部大文件与源码归档；官方归档 51 条，全新重建通常 50 条，少的 `compliance/config/relink-helper-test.log` 是后续测试产物，不影响打包）。材料不在仓库内，必须随安装器分发。
   - 没有现成 sidecar 包时，可在仓库根运行 `powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-ffmpeg-sidecar.ps1 -BootstrapMsys`（已有 MSYS2 时可去掉 `-BootstrapMsys`），从固定哈希的 FFmpeg 9.1 源码按 LGPL-only 配置重建到默认的 `D:\toolchains\ffmpeg-sidecar`，并生成完整合规材料；**必须保持默认 `-Root`**：FFmpeg 会把构建路径嵌入二进制，换根重建得到的 SHA-256 与 pinned 不同，打包/运行校验会失败。重建后两个 exe 必须仍匹配上述 pinned SHA-256；全新重建的 `SHA256SUMS.txt` 通常为 50 条（少于归档包的 51 条，不含后续测试生成的 `compliance/config/relink-helper-test.log`）。更换或重建 sidecar 后须重新构建 Release runner（勿用 `-SkipBuild` 复用旧 runner），否则 runner 内嵌的 `ffmpeg\manifest.json` 会与打包输入不一致。该步骤需要联网（GitHub、MSYS2 镜像、ffmpeg.org）；网络使用代理时，请同时为 PowerShell 与 MSYS2/pacman 配置代理。
4. **发布合规材料**：`LICENSE`、`README.md`、`docs/release/THIRD_PARTY_NOTICES.md`、`docs/release/sbom.cdx.json`、`docs/release/legal/{learning,disclaimer,privacy,licenses}.md` 必须存在且非空；脚本检查 SBOM 为 CycloneDX 1.5、根组件为 `personal-music`、根版本等于 `X.Y.Z+N`，并检查 LICENSE 为 MIT、通知含 FFmpeg。`docs/release/license-texts/`（A5 每组件许可证原文包）与 `license-texts/manifest.json` **必须存在**；preflight 校验 manifest 与 SBOM 的 serialNumber/组件一一对应、全部文件的字节数/SHA-256、totals、无缺失/空包/未列文件；缺失或不一致直接失败（不再只告警）。staging 时复制整个目录到 `licenses\third-party-texts\` 并复核暂存 manifest 哈希与文件数。
5. **临时目录与磁盘**：默认工作根 `D:\toolchains\cache\pm-package`（可在 D 盘用 `-WorkRoot` 改），每次运行创建唯一子目录，默认退出时清理；输出默认 `<repo>\dist`（可 `-OutputDir` 指定）。构建/暂存/编译过程不写 E 盘工作副本（除仓库自身构建输出 `apps/pc/build` 由 Flutter 写入，与既有构建一致）。
6. **PowerShell**：Windows PowerShell 5.1（`powershell.exe`）；脚本为 ASCII-only。
7. **换机构建（下载仓库后）**：`scripts/env.ps1` 里的 `D:\toolchains\...` 是作者本机工具链布局，换机时请先按实际安装位置修改；该文件受版本控制，修改后工作区不再干净，本机构建可传 `-AllowDirty`（正式发布必须在仓库中提交固定配置）。FFmpeg sidecar 可用仓库内 `scripts\build-ffmpeg-sidecar.ps1` 从固定源码重建（见第 3 项）；完整步骤见根 [README.md 的“从源码构建 Windows 安装包”](../../README.md#从源码构建-windows-安装包)。

## 3. 版本规则（不允许默认开发版）

- **发布 tag**：稳定版 `vX.Y.Z`（例如 `v1.0.0`），无预发布/构建元数据；资产名与 `pm_update` 契约一致，使用不带 `v` 的 `X.Y.Z`。
- **`-Version`**：必填，严格 `X.Y.Z`（禁止 `v` 前缀、`-dev`、预发布、`+build`；不允许前导零；每段 ≤ 65535）。脚本没有默认开发版本；不传 `-Version` 直接非零退出。
- **`-Build`**：可选整数 0–65535；不传时从 `apps/pc/pubspec.yaml` 的 `version: X.Y.Z+N` 自动取 N；传了必须与 pubspec 一致。当前版本为候选演练版 `0.5.0+5`（2026-12-28；非正式发布/tag）。
- **单一版本来源**：打包要求 `apps/pc/pubspec.yaml` 的 version、`docs/release/sbom.cdx.json` 的 `metadata.component.version` 都等于 `X.Y.Z+N`。因此发布版本前必须：
  1. 将 `apps/pc/pubspec.yaml` 的 `version` 改为目标 `X.Y.Z+N`（由 lead/所有者执行，不在本任务范围）；
  2. 加载 `scripts\env.ps1` 后重新运行 `scripts/generate-release-compliance.py --scope release --strict` 生成发布口径通知/SBOM/`license-texts/`（并按 README §5 复跑固定 1.5 schema 校验、A5 manifest 校验）；
  3. 提交后再打 tag/打包。pubspec 与 SBOM 任一不匹配时脚本在构建前失败并给出明确原因。
- **向构建注入**：`scripts\pc-build.ps1 -Release -PmVersion X.Y.Z -PmBuild N` 执行 `flutter build windows --release --build-name X.Y.Z --build-number N --dart-define=PM_VERSION=X.Y.Z --dart-define=PM_BUILD=N --dart-define=PM_RELEASE_BUILD=true [--dart-define=...]`。`AppInfo` 读取三个 `PM_*` define；Windows 版本资源由 Flutter 的 `--build-name/--build-number` 生成的 `FLUTTER_VERSION=X.Y.Z+N` 驱动（见 §7）。开发构建（无 `-Release`）保持原行为：默认 `PM_VERSION=0.4.0`、`PM_BUILD=dev`、`PM_RELEASE_BUILD=false`，不参与更新提示；打包脚本不会接受这种 dev 版本。
- **文件版本**：`personal_music_pc.exe` 的二进制版本为 `X,Y,Z,N`，字符串版本为 `X.Y.Z+N`；安装器 PE 版本同为 `X,Y,Z,N`（`VersionInfoVersion`/`VersionInfoProductVersion`），文本版本 `X.Y.Z+N`，Add/Remove Programs 的 `DisplayVersion` 为 `X.Y.Z`（`AppVersion`）。打包脚本在构建后检查 exe 的 File/Product 四段版本，编译后检查安装器的四段版本，不一致即失败。
- **工作区**：默认要求 `git status --porcelain` 干净（`OutputDir` 下的生成物除外）；`-RequireTag` 额外要求 `HEAD` 正好是 `vX.Y.Z` tag 指向的提交。tag 构建/最终发布使用 `-RequireTag`。`-AllowDirty` 仅用于本机构建（例如工具路径与本机不同而修改了 `scripts/env.ps1`）、干跑/冒烟，会打印警告；正式发布不可用。

## 4. 命令与参数

### 4.1 正式打包（lead 最终执行；当前未执行）

```powershell
# 前置：pubspec 已改为 1.0.0+N，docs/release 已重新生成并提交，工作区干净，已创建 tag v1.0.0
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\package-windows.ps1 `
  -Version 1.0.0 -Build N -RequireTag
```

输出（默认 `dist\`）：

- `dist\personal-music-<Version>-windows-x64-setup.exe`
- `dist\SHA256SUMS.txt`（当前仅含 Windows 安装器一行；最终 Release 需合并 Android APK 等全部资产，见 §5）

### 4.2 参数表

| 参数 | 默认 | 说明 |
| --- | --- | --- |
| `-Version` | 无（必填） | `X.Y.Z` 稳定 SemVer 数字部分；不能带 `v`、预发布或 `dev`。 |
| `-Build` | 省略时取 pubspec 的 `+N` | 0–65535；传入时必须与 pubspec 相同。 |
| `-OutputDir` | `<repo>\dist` | setup 与 `SHA256SUMS.txt` 输出目录；相对路径相对仓库根。 |
| `-SkipBuild` | 关 | 跳过 `pc-build.ps1 -Release`，使用已有 Runner；仍执行全部校验。仅用于“已由同一源码树构建出 Release runner”或干跑，正式发布不建议。 |
| `-SkipInstallerCompile` | 关 | 只完成校验和暂存，不编译安装器、不写 SHA256SUMS；保留暂存工作目录（供检查），不产生发布物。 |
| `-RunnerDir` | `apps\pc\build\windows\x64\runner\Release` | 覆盖 Runner 输入目录；干跑用合成目录时与 `-SkipBuild` 配合。 |
| `-Compression` | `lzma2/max`（Inno 默认） | 传给 .iss；合法值 `none`、`zip/[1-9]`、`bzip/[1-9]`、`lzma/(fast|normal|max|ultra|ultra64)`、`lzma2/(fast|normal|max|ultra|ultra64)`。干跑可用 `lzma2/fast`，正式发布用默认 `lzma2/max`。 |
| `-IsccPath` | `D:\toolchains\inno-setup\ISCC.exe` | Inno Setup 编译器路径。 |
| `-FfmpegSidecarDir` | `D:\toolchains\ffmpeg-sidecar` | sidecar 根目录（含 manifest/SHA256SUMS/bin/compliance）或 `bin` 目录/`bin\ffmpeg.exe`；脚本会规范化为根目录。 |
| `-WorkRoot` | `D:\toolchains\cache\pm-package` | 临时工作根；每次创建唯一子目录，成功/失败默认清理（`-KeepWorkDir` 或 `-SkipInstallerCompile` 成功时保留）。 |
| `-Force` | 关 | 允许覆盖 OutputDir 中已存在的同名 setup；不传时拒绝覆盖发布资产。 |
| `-AllowDirty` | 关 | 允许脏工作区（仅本机构建/干跑/冒烟；正式发布不可用；为本机适配 `scripts/env.ps1` 后可用）。 |
| `-RequireTag` | 关 | 要求 `v<Version>` tag 存在并指向 HEAD；tag 构建/正式发布使用。 |
| `-KeepWorkDir` | 关 | 保留暂存树与 ISCC 日志（`<work>\iscc.log`）。 |
| `-Sign` | 关（**默认不签名**） | 启用 Inno Setup SignTool 签 Setup 与卸载器；必须同时提供 `-SignToolName` 与 `-SignToolCommand`。见 §8。 |
| `-SignToolName`/`-SignToolCommand` | 空 | 仅可与 `-Sign` 一起用；命令必须含 Inno 的 `$f` 占位符。 |

```powershell
# 只做校验+暂存（不编译），保留暂存树供检查：
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\package-windows.ps1 `
  -Version 0.4.0 -Build 4 -SkipBuild -SkipInstallerCompile -AllowDirty

# 复用已有 Release runner（正式发布仍要求工作区干净/可配 -RequireTag）：
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\package-windows.ps1 `
  -Version 1.0.0 -Build N -SkipBuild
```

### 4.3 流程（失败均非零退出；清理临时目录；不发布半成品）

1. 参数/版本/压缩/签名参数校验 → 仓库与 git HEAD/干净度/tag 检查 → pubspec、SBOM 版本一致性检查 → 合规文件存在性检查。
2. FFmpeg sidecar 全量校验（pinned 二进制、manifest、LGPL 配置、51 条 SHA256SUMS、relink/source/config 材料）；任一不符立即失败。
3. 除非 `-SkipBuild`：调用 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1 -Release -PmVersion ... -PmBuild ...`（子进程隔离环境；设置 `PM_FFMPEG_SIDECAR=<sidecar>\bin` 使构建复制同一已校验包）。
4. 检查 Release Runner：`personal_music_pc.exe`、`flutter_windows.dll`、`data\icudtl.dat`、`data\app.so`、`data\flutter_assets` 非空；**拒绝**含 `data\flutter_assets\kernel_blob.bin` 的 Debug/JIT 输出；exe 的四段 File/Product 版本必须等于 `X.Y.Z.N`；`ffmpeg\` 四个文件必须与已校验 sidecar 包字节一致且为 pinned 哈希。
5. 组装暂存树（见 §6）。复制用 robocopy 排除 `*.pdb,*.lib,*.exp,*.ilk,*.iobj,*.ipdb`；暂存后再清理 `.dart_tool/pm-test-tmp/__pycache__` 并断言无 PDB/构建中间产物。生成 `licenses\install-notes.txt`（未签名披露、安装/升级/卸载数据保留、LGPL 材料位置、更新策略）。强制校验并复制全部 FFmpeg compliance 与每组件许可证原文包（`docs/release/license-texts/` → `licenses\third-party-texts\`，含 manifest）。逐项断言 stagedRequired、暂存 SBOM/通知/manifest 与源发布文件哈希一致、第三方法律原文文件数匹配后统计文件数/大小。
6. 编译：`ISCC.exe --quiet --define=... --define=StagingDir=... --define=OutputDir=<work>\setup-out --define=OutputBaseName=personal-music-<Version>-windows-x64-setup --define=Compression=... scripts\installer\personal-music.iss`（`-Sign` 时附 `--define=SignToolName=... --signtool=Name=Command`）。完整输出写 `<work>\iscc.log`；失败打印尾部 30 行并非零退出。
7. 检查编译产物存在、四段版本正确；`-Sign` 时要求 Authenticode `Valid`。计算 SHA-256 与大小。复制到 OutputDir 并复核哈希；写 `SHA256SUMS.txt`（ASCII，LF，无 BOM：`<sha256>  <assetName>\n`）。
8. 打印摘要（路径、大小、SHA-256、版本、签名状态、工作目录清理/保留）；默认删除工作目录。失败时清理本次创建的目标 setup，不留下半成品；已存在输出未传 `-Force` 时在构建前即拒绝。

## 5. 产物命名与 SHA256SUMS

- 资产名：`personal-music-<X.Y.Z>-windows-x64-setup.exe`（与 `packages/pm_update/lib/src/release_asset.dart` 的 `releaseAssetNameFor(windowsX64, SemVer)` 完全一致：前缀 `personal-music-` + 数字版本 + `-windows-x64-setup.exe`，不含 `v`）。
- 目录：默认 `dist\`；安装器编译临时输出在 D 盘工作目录，成功后才复制到 OutputDir。失败不会留下 OutputDir 文件；`dist/` 是未入库构建产物，**不要提交**（当前 `.gitignore` 未列 `dist/`，由发布者自行保持工作区干净；本任务未改根 `.gitignore`）。
- `SHA256SUMS.txt`：脚本写入 `<OutputDir>\SHA256SUMS.txt`，当前仅一行 Windows 安装器。**最终稳定 Release 的 `SHA256SUMS.txt` 必须包含 Windows 安装包与 Android 通用 APK（及实际发布的其它资产）**——按 PRD §3.8 与 01 §6.4，由 tag CI/发布汇总步骤生成或合并，不能把任一单平台脚本的输出直接当作完整发布清单。Android 资产命名按同一契约 `personal-music-<X.Y.Z>-android-universal.apk`。
- 校验示例：

```powershell
$asset = 'personal-music-1.0.0-windows-x64-setup.exe'
$expected = ((Get-Content .\SHA256SUMS.txt | Where-Object { $_ -match [regex]::Escape($asset) + '$' }) -split '\s+')[0]
$actual = (Get-FileHash .\$asset -Algorithm SHA256).Hash.ToLowerInvariant()
if ($expected -ne $actual) { throw 'SHA-256 mismatch' } else { 'SHA-256 OK' }
```

- 发布约束：不重传/不覆盖已发布资产；修包升 patch；tag 只在干净提交上创建；脚本不做签名时（默认）如实披露未签名，不伪造签名状态。

## 6. 安装器行为与随包文件

### 6.1 安装范围、权限、路径

- Inno Setup 7.1.1；`PrivilegesRequired=lowest`，**默认每用户安装**到 `{localappdata}\Programs\personal-music`（即 `%LOCALAPPDATA%\Programs\personal-music`），**不请求管理员/UAC**。可改安装目录（目录页保留），但仍为非管理员模式。
- 依据：PRD/需求方案与 01 §6.4 只固定“Windows 安装包默认用 Inno Setup、默认不签名并披露、Windows 11 x64”；未要求 Program Files/全机安装。应用数据本就按用户隔离在 `%LOCALAPPDATA%\personal-music`，V1 是本地优先单人桌面应用；选择每用户安装避免无签名安装包的 UAC 摩擦、允许同一台机器不同 Windows 用户各自安装/升级，且不会把无签名二进制写入全机目录。**如果所有者要求 Program Files/全机安装**，需改 `PrivilegesRequired=admin`、`DefaultDirName={autopf}\personal-music` 并重新做 UAC/多用户/升级/卸载测试（当前未做）。
- 限制：`MinVersion=10.0.22000`（Windows 11）、`ArchitecturesAllowed=x64compatible and not arm64`（仅 x64；拒绝 Arm64、32 位）；Windows 10 和 Arm64 模拟运行未验证且安装器会明确拒绝。
- 语言：中文（简体）+ 英文 Inno 语言；安装前的说明页（`InfoBeforeFile`）为英文 ASCII 的 `licenses\install-notes.txt`（未签名披露、数据保留、许可与更新策略）。
- 快捷方式：开始菜单 `personal-music`（应用）与卸载快捷方式；桌面快捷方式为可选任务（默认不勾选）。`Run` 在交互安装完成后提供启动应用（静默安装不自动启动）。不注册文件关联、不装服务/驱动/开机启动、不写系统级注册表（仅 Inno 自身 HKCU 卸载项）。
- 安装/卸载时 `CloseApplications=yes`、`RestartApplications=no`：由 Restart Manager 请求关闭正在运行的应用，不自动重启；升级前建议用户先关闭应用。

### 6.2 升级与卸载的数据保留

- 同一 `AppId`（固定 GUID）与 `UsePreviousAppDir/UsePreviousGroup/UsePreviousTasks=yes`：新版本覆盖安装到原目录并复用开始菜单/任务选择；`CloseApplications` 处理占用。
- **不删除用户数据**：安装器没有 `[UninstallDelete]` / `[InstallDelete]`，不写用户数据目录。卸载只删除其安装的文件、快捷方式与卸载器自身（Inno 标准行为）。以下均保留：
  - `%LOCALAPPDATA%\personal-music`（`library.sqlite`、`covers`、`library_view.json`、更新检查状态等）；
  - 用户媒体库根下的音乐文件（含标签写回后的文件）；
  - 用户下载目录中的文件（例如用户导出/下载的音频或安装包）；
  - 上传保存目录中的文件；
  - 标签写回的同目录备份/临时文件（`*.pm-writeback-*` 等，具体名以 S4-03 落地实现为准）。
- 安装目录（`%LOCALAPPDATA%\Programs\personal-music`）与数据目录（`%LOCALAPPDATA%\personal-music`）是不同目录，卸载/覆盖不会递归删除数据目录。若用户把媒体文件手动放在安装目录内，Inno 只移除其安装清单中的文件，不删除用户自建文件；但仍不建议把个人文件放入安装目录。
- 已知限制：升级覆盖后，旧版本独有、且不在新版本清单中的文件可能残留在安装目录（Inno 追加卸载日志的常见行为）；如需完全干净可用新目录重装。本机测试目录的候选 0.5.0+5 覆盖升级/数据保留/卸载演练已记录在 [候选安装演练](../evidence/2026-12-28-pc-install-drill.md)；干净 Windows 11 x64 账户/VM 上的安装/升级/卸载仍必须在正式发布前实测（尚未执行，见 §12）。
- 隐私/日志：安装器不收集遥测；`install-notes.txt` 说明更新只查询固定 GitHub Releases API、不自动下载/安装。

### 6.3 随包文件清单（安装到 `{app}`）

- Release Runner 产物（`personal_music_pc.exe`、`flutter_windows.dll`、`data\**`、插件 DLL、`native_assets.json` 等），排除 `*.pdb`、`*.lib`、`*.exp`、`*.ilk`、`*.iobj`、`*.ipdb` 与测试缓存（`.dart_tool`、`pm-test-tmp`、`__pycache__`）。
- `ffmpeg\{ffmpeg.exe,ffprobe.exe,manifest.json,SHA256SUMS.txt}`：运行时 sidecar（`PM_FFMPEG_SIDECAR` 无需设置，按 exe 同目录下 `ffmpeg\` 发现）。
- 根目录：`LICENSE`（MIT）、`README.md`（仓库根 README 原样；下载说明的 C-05 缺口仍需在根 README 关闭）、`THIRD_PARTY_NOTICES.md`、`sbom.cdx.json`。
- `licenses\`：`learning.md`、`disclaimer.md`、`privacy.md`、`licenses.md`、`install-notes.txt`；`licenses\third-party-texts\` 为 A5 每组件许可证原文包（`docs/release/license-texts/` 的完整副本，含 `manifest.json`；preflight/staging 均强制校验，缺失即失败）。
- `licenses\ffmpeg\`：`manifest.json`、`SHA256SUMS.txt`、`bin\{ffmpeg.exe,ffprobe.exe}` 与 `compliance\` 完整副本（`README.md`、`config\`、`licenses\`、`relink\`、`source\` 含完整构建树与源码归档）。保留与源包一致的相对路径，使 `SHA256SUMS.txt`/`compliance\README.md` 中路径仍可核对/复现。

### 6.4 FFmpeg LGPL 材料与义务（发布必须随包）

- FFmpeg 9.1 仅 LGPL-2.1-or-later：`--disable-gpl --disable-nonfree --disable-version3`；PC sidecar 为独立进程（`ffmpeg.exe`/`ffprobe.exe` 静态链接 FFmpeg 库），**静态链接仍按 LGPL 提供可重链接材料**，不能只给链接或书面要约。
- 随包提供：完整源码与构建树（含 377 个 `.o`、静态库、未 strip 的 `ffmpeg_g.exe`/`ffprobe_g.exe` 等）、源码归档 `ffmpeg-9.1.tar.xz` 及签名文件、安装后的 6 个静态库与 143 个头文件、`ffmpeg-link-command.txt`/`ffmpeg-strip-command.txt`、`relink-ffmpeg.sh`、configure/config/log/版本/许可证输出、上游 `LICENSE.md`、`COPYING.LGPLv2.1`（及源码树自带的 GPL/LGPLv3 文件，仅作上游源码树文件，不代表启用 GPL）。`compliance\README.md` 给出用保留的 MSYS2 MINGW64 工具链重链接步骤（`make -j4 ffmpeg.exe ffprobe.exe` 或 `relink-ffmpeg.sh`）。
- 上游源码未打补丁（当前构建脚本仅 configure/make）；IJG/libjpeg 致谢与“未修改源码”说明已在通知/许可页；若未来修改 FFmpeg 源码，必须列明修改与对应源码。所有者/法务仍需复核材料与通知。
- 已知缺口：Android Media3 FFmpeg 扩展是另一套静态链接材料，当前**未收集、未纳入通知/SBOM/安装包**（P1 阻塞，S5-02 checklist B6/C1）。Windows 打包不会修复它；双端发布前必须补齐，或经所有者决定不启用该扩展并在 Android 侧使用其他合规方案。

## 7. 版本资源注入（Runner.rc）与推荐方案

- 现状（只读检查，2026-12-28）：`apps/pc/windows/runner/Runner.rc` 使用 `FLUTTER_VERSION_MAJOR/MINOR/PATCH/BUILD` 生成 `FILEVERSION`/`PRODUCTVERSION`，使用 `FLUTTER_VERSION` 作为 `FileVersion`/`ProductVersion` 字符串；这些宏由 `apps/pc/windows/runner/CMakeLists.txt` 从 Flutter 生成的 `generated_config.cmake` 传入。当前 Flutter 生成值为 `0.4.0+4`，现有 Debug exe 的四段版本为 `0.4.0.4`。Runner.rc 目前**不读取** `PM_VERSION`/`PM_BUILD`。
- **推荐（零补丁，当前已实现）**：由 `scripts/pc-build.ps1 -Release` 传 `--build-name X.Y.Z --build-number N`。Flutter (`_determineVersionString` / `writeGeneratedCmakeConfig`) 会生成 `FLUTTER_VERSION="X.Y.Z+N"` 与四段 `FLUTTER_VERSION_*`，现有 Runner.rc 即嵌入 `X,Y,Z,N` 与 `X.Y.Z+N`；同时三个 `PM_*` dart-define 驱动 AppInfo。无需修改 `apps/pc/windows`，避免与并行 PC2 UI/Flutter 构建冲突。打包脚本在编译前检查 exe 四段版本，若 Flutter 未来改变行为/漏传参数会直接失败而不是产出错误版本。
- **可选补丁（仅在需要以 `PM_*` 环境变量为唯一来源时）**：[docs/release/windows-version-resource.patch](windows-version-resource.patch)，修改 `apps/pc/windows/runner/CMakeLists.txt` 与 `Runner.rc`：
  - CMake 在 `PM_RELEASE_BUILD=true` 时校验并解析 `PM_VERSION`/`PM_BUILD`，定义 `PM_FILE_VERSION_NUMBER=X,Y,Z,N` 与 `PM_VERSION_STRING="X.Y.Z+N"`；未设置时保持 `FLUTTER_VERSION` 回退。
  - Runner.rc 优先使用 `PM_FILE_VERSION_NUMBER`/`PM_VERSION_STRING`，否则回退原 `FLUTTER_VERSION` 逻辑。
  - 已用 `git apply --check` 验证可干净应用；在 D 盘临时副本用 RC 编译器以 `PM_FILE_VERSION_NUMBER=0,4,0,4` / `PM_VERSION_STRING="0.4.0+4"` 编译通过。**本任务未应用**（遵守“不要改 apps/pc/windows”），由 lead 在 PC2 合并后决定；`pc-build.ps1` 已在 Release 构建期间临时设置并在 `finally` 恢复 `PM_RELEASE_BUILD/PM_VERSION/PM_BUILD`，与补丁配套。
  - 风险/注意：改 `apps/pc/windows` 可能干扰并行 UI 工作；首次应用后建议做一次干净 Release 构建（避免增量缓存/生成配置陈旧）；RC 宏值若来自环境但未设 `PM_RELEASE_BUILD=true` 不会生效；不要在 shell 中长期导出这些变量影响 Debug 构建；上游 Flutter 模板升级可能让补丁冲突。未验证与真实 Flutter Release 构建的组合（本任务禁止运行构建）。
- 不推荐：打包脚本临时替换 Runner.rc 再还原（易留脏工作区/异常退出不还原/与并行构建竞态）；只改 pubspec 但不重生成 SBOM/通知（会被打包脚本版本检查拦截）。即使采用零补丁路径，pubspec 与 SBOM 的版本仍必须先同步（§3）。

## 8. 未签名披露与签名接口

- **默认不签名**：`-Sign` 关闭时，安装器与安装后的 exe 均无 Authenticode 签名；下载说明/根 README 必须如实披露（当前根 README C-05 未关闭）。安装器内 `install-notes.txt` 与 `InfoBefore` 页也会提示：Windows SmartScreen 可能显示 “Windows protected your PC/unknown publisher”；运行前用发布页 `SHA256SUMS.txt` 核对 SHA-256；不要绕过其它来源文件的警告。
- 发布成功后也不应把未签名产物描述为“已签名/可信发布”。代码签名属于可选动作，需要所有者的代码签名证书与密钥保管流程（不在仓库内，不入库、不进日志）。
- 接口（**未用真实证书验证**）：`-Sign -SignToolName <name> -SignToolCommand '<inno signtool command with $f>'`。脚本把命令以 `ISCC --signtool=<name>=<command>` 传入并定义 `SignToolName`，.iss 添加 `SignTool=<name>` 与 `SignedUninstaller=yes`，由 Inno 在编译时签 Setup 与卸载器；编译后脚本用 `Get-AuthenticodeSignature` 要求 `Valid`，否则失败。示例（证书在 Windows 证书存储中，避免在命令行写 PFX 密码）：
  ```powershell
  -Sign -SignToolName signtool -SignToolCommand 'signtool.exe sign /n "Your Certificate CN" /fd sha256 /tr http://timestamp.digicert.com /td sha256 $f'
  ```
  - 未覆盖：安装后的 `personal_music_pc.exe`、DLL 与 `ffmpeg*.exe` 本体未加 Inno `sign` 标志（当前只在 .iss 中签 Setup/卸载器；如需全量签名，应对 Runner 产物/FFmpeg 另行签名后打包或扩展 .iss，并重新做签名验证/升级测试）。签名流程因无证书未测试；不要把该接口记作已验证。
  - 若未来启用签名，Inno 文档建议大数据安装器启用 DiskSpanning 并设 DiskSliceSize=max 以避免启动验签延迟；当前未启用（未签名路径不需要）。

## 9. 限制与未验证（准备阶段记录；后续真实验证见 [安装验证](../evidence/2026-12-28-windows-install-validation.md)）

> 说明：以下第 1–5 条为打包脚本准备阶段（合成 Runner 干跑）的限制记录；lead 后续已另行完成 0.4.0+4 真实 Release 构建、安装器产出与静默安装/卸载验证，R2 又在测试目录完成候选 0.5.0+5 构建、打包、覆盖升级、已安装 exe 启动与数据保留/卸载演练（仍非正式发布、未签名；见 [候选安装演练](../evidence/2026-12-28-pc-install-drill.md)）。仍适用的缺口以 [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) 与 [README.md](README.md) §7 为准。

- 未运行真实 Release 构建、真实打包或安装/升级/卸载；证据中的 dry-run 使用**合成 Runner**（复制现有 Debug exe 以满足 0.4.0.4 版本资源检查，其余文件为占位符，仅用于验证打包/编译/文件结构），**不是可发布应用**。
- 未应用 Runner.rc 补丁；未验证补丁与真实 `flutter build windows --release` 的组合（零补丁路径同样未在真实 Release 构建中验证，但依据 Flutter 工具源码与现有 FLUTTER_VERSION 行为）。
- 干跑用 `-Compression lzma2/fast` 控制耗时（合成包约 77 MB）；默认 `lzma2/max` 的真实 Release 包体积与编译耗时未测（预计明显更大、更久，需 lead 最终预留时间）。
- 未安装到系统（按要求只验证编译与结构）；所以快捷方式、卸载器实际行为、CloseApplications、升级覆盖、数据保留均为设计/脚本文本层面的约定，必须由 lead 在干净 Windows 11 x64 环境实测。
- 签名接口未测试（无证书）；未签名路径已验证输出 `AuthenticodeStatus=NotSigned`。
- S5-02 剩余阻塞（Android 依赖/Media3 FFmpeg 扩展、C-05 正式下载页/Android 发布资产、Android 端离线文档入口、人工/法务复核等）未由本任务关闭；PC 端关于页离线法律文档已接入（内容仍需法务复核）。A5 许可证原文包与发布级依赖拆分已于 2026-12-28（PC12）关闭 PC 侧自动项：发布口径 146 组件 SBOM 与全量审计 327 组件 SBOM 均通过固定 1.5 schema（`validation_errors=0`），A5 manifest/文件校验 0 错误，打包脚本强制校验并复制 `licenses\third-party-texts\`，staging 干跑通过（未编译新安装器）。R2 候选 0.5.0+5 的覆盖升级/已安装 exe 启动/数据保留结果仍成立，但该候选早于 PC12 发布口径与 A5 原文包，仍非正式发布；发布前必须重新构建并逐项关闭剩余门禁。

## 10. 关键风险

| 风险 | 当前处置 / 待办 |
| --- | --- |
| 未签名 SmartScreen/UAC 警告 | 默认每用户安装无 UAC；下载说明与安装器说明页披露；SHA-256 核对指引；最终由所有者决定是否签名。 |
| 升级破坏数据 | 不写/不删 %LOCALAPPDATA% 数据、媒体库、上传目录、写回备份；升级只覆盖安装文件；必须在干净 VM 用上一版实测发现新版→下载→覆盖安装→数据/设置/队列保留。 |
| 权限/多用户 | 当前每用户安装；Program Files/全机安装未实现也未测试；若要求需改 .iss 并重测。 |
| LGPL 材料随包 | 安装器包含完整 source/relink/config/licenses；仍有 Android 扩展缺口与法务人工复核；保持材料与 FFmpeg 版本/二进制一致，不以链接代替。 |
| 版本漂移 | pubspec + SBOM + tag + exe/安装器版本四重检查；任何不一致在构建前/编译后失败；发布前复跑 compliance 生成器和 schema 校验。 |
| SHA256SUMS 不完整 | 脚本只写 Windows 行；最终 Release 必须合并 Android APK 等资产后再发布；清单 D5 仍未关闭。 |
| 卸载行为 | 无 [UninstallDelete]/[InstallDelete]；卸载器仅移除安装清单；仍需真机实测并记录。 |
| 构建耗时/磁盘 | D 盘工作根默认；源材料约 240MB 暂存；默认 lzma2/max 压缩较慢；清理由 finally 保证（失败/成功）；`-KeepWorkDir` 时手动清理。 |
| 并行修改冲突 | 本任务不运行 Flutter 构建/测试、不改 apps/pc；最终打包需等 PC2/PC9/S4-03 合并并提交后再执行，且需重新生成 SBOM/通知。 |

## 11. 最终发布执行步骤（lead，待 PC2/PC9/S4-03 合并后）

1. **关闭发布前缺口**：S5-02 P1（Android Gradle/Maven 依赖、Android Media3 FFmpeg 扩展或所有者裁定的替代方案）、C-05 正式下载页/Android 发布资产、Android 端离线文档入口、U-02 等；提交本轮 PC12 合规改动后加载 `scripts\env.ps1` 重新运行 `scripts/generate-release-compliance.py --scope release --strict`（生成发布口径 SBOM/通知/`license-texts/`）、执行 `docs/release/tools/validate_license_texts.py`、固定 1.5 schema 校验（146 组件与 327 组件版均已通过，发布版本变更后仍须复跑）与 `sync-legal-assets.py --check`；取得所有者/法务对许可证、FFmpeg、隐私和通知的复核（A2/A6/D8）。PC 端关于页离线法律文档已接入（内容仍需法务复核）。
2. **版本与构建号**：选定稳定版本 `X.Y.Z` 与单调递增的 `N`；把 `apps/pc/pubspec.yaml` 的 `version` 改为 `X.Y.Z+N`；重新生成 `docs/release` 并确认 SBOM 根版本为 `X.Y.Z+N`；提交（不要提交 dist/、密钥、构建产物）。
3. **可选补丁**：如决定采用 `windows-version-resource.patch`，在 PC2 合并后应用、提交，并做一次 clean Release 构建验证版本资源；否则保持零补丁（pc-build 已传 `--build-name/--build-number`）。
4. **打 tag**：在干净提交上创建稳定 tag `vX.Y.Z`；确认 `git status` 干净、tag 指向 HEAD；确认 `D:\toolchains\ffmpeg-sidecar` 材料完整且与 pinned 哈希一致；确认 Inno 7.1.1 在 `D:\toolchains\inno-setup\ISCC.exe`。
5. **打包**：在仓库根运行 §4.1 命令（带 `-RequireTag`），保存控制台输出/哈希；确认退出码 0、输出 `dist\personal-music-<X.Y.Z>-windows-x64-setup.exe` 与 `SHA256SUMS.txt`，并记录产物大小/SHA-256/ISCC 版本。
6. **构建 Android 同版 APK**（由 Android 发布任务）：确认 versionName/versionCode、签名验证；汇总最终 Release 资产与完整 `SHA256SUMS.txt`（Windows setup + Android APK + 发布的其他资产）。
7. **安装演练（必须）**：在干净 Windows 11 x64 账户/VM 上：核对 SHA-256 → 运行未签名安装器（SmartScreen 披露）→ 确认安装路径/无管理员→ 开始菜单/可选桌面快捷方式→ 启动应用→ 用真实/夹具曲库验证 MP3/FLAC/WAV/APE/Opus（不设 `PM_FFMPEG_SIDECAR`，确认使用随包 ffmpeg）→ 关于页显示发布版本/构建/非“开发构建”→ 更新检查各状态（测试仓库/受控 beta）→ 离线阅读四条声明/许可 → 查看 `licenses\ffmpeg\` 材料完整。卸载并确认 `%LOCALAPPDATA%\personal-music`（DB/封面/prefs/更新状态）与媒体/上传/写回临时备份保留。用上一发布版覆盖安装到新版，验证数据保留后卸载/重装。
8. **更新检查与发布**：按 PRD §3.8 用 mock/测试仓库覆盖全部状态；用受控测试/已发布 beta 验证“发现新版→打开固定 Releases 页面→覆盖安装”；draft Release 人工冒烟后发布（不重传/不覆盖资产）。发布后 24 小时内记录真实 `latest` 检查结果（观察项）；保留最近两个版本回滚；坏版本改 prerelease 并升 patch。
9. **关闭清单**：在 [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) 逐项附证据（产物哈希、安装/卸载/升级记录、15 项验收、无 P0/P1、人工复核签字）；只有全部证据归档后才可勾选。

## 12. 本次验证摘要

详见 [docs/evidence/2026-12-28-windows-packaging.md](../../docs/evidence/2026-12-28-windows-packaging.md)：Inno 7.1.1 下载/签名/安装路径；脚本语法解析；9 项负向参数测试 + 5 项负向打包测试；合成 Runner 完整干跑（暂存 12,050 文件/242.6 MB，编译 77,400,658 B 安装器，SHA-256 `31e81831...`，版本 0.4.0+4/0.4.0.4，未签名，`SHA256SUMS.txt` 校验一致）；`-SkipInstallerCompile` 保留暂存路径；ISCC 预处理验证签名段与缺 define 报错；补丁 `git apply --check` 与 RC 编译验证；临时文件均在 D 盘并在收尾清理。

> 本文件是运行说明；不构成“S5-03 已完成”或“可发布”的声明。当前结论仍为 **不可放行**，见 [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md)。
