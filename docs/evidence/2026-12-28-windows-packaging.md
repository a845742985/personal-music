# Windows 发布打包准备（S5-03，task-21）验证证据

日期：2026-12-28（Asia/Shanghai）
任务：共享任务 task-21（Windows 打包准备：Inno Setup、package-windows 脚本、版本注入方案、发布文档与干跑）
范围：仅新增/修改 `scripts/package-windows.ps1`、`scripts/installer/personal-music.iss`、`docs/release/WINDOWS_PACKAGING.md`、`docs/release/windows-version-resource.patch`、`docs/release/README.md`、`docs/release/RELEASE_CHECKLIST.md`、本证据；修改 `scripts/pc-build.ps1`（scripts/ 内，加入 Release 版本参数）。未改 `apps/pc/**`（含 windows/Runner.rc）、`services/pc_core/**`、`native/rust_core/**`、开发计划/开发记录/根 README；未运行 Flutter 构建/测试；未安装安装器到系统；未触碰真实曲库；未提交 git。

> **结论：Windows 打包工具、Inno Setup 安装与合成 Runner 干跑验证已完成；真实 Release 构建/打包、干净安装/升级/卸载、最终双端 `SHA256SUMS.txt`、版本资源补丁应用均未执行。S5-02 阻塞仍在，S5 发布门禁仍未通过，不可放行。**

## 1. 本次交付文件与哈希

| 文件 | 字节 | SHA-256 |
| --- | ---: | --- |
| [scripts/package-windows.ps1](../../scripts/package-windows.ps1) | 43,053 | `ed46188598f0ee720017a7d66de1796868c01bb2d3a4fec4d8f73fd0fee5d886` |
| [scripts/installer/personal-music.iss](../../scripts/installer/personal-music.iss) | 4,776 | `112b3a110214c7bbd04692883baecbb571d84d557eeb9030434815b5569f384e` |
| [scripts/pc-build.ps1](../../scripts/pc-build.ps1)（修改） | 5,137 | `3c15adc5745564ffd2b8c124563d51e255f04813ebc36ef2d3c6e68a17ae6eae` |
| [docs/release/WINDOWS_PACKAGING.md](../release/WINDOWS_PACKAGING.md) | 34,175 | `4e7ada9d8760709662a32a052c3807c9b19c02e765d07d99d443ec5dc1043f00` |
| [docs/release/README.md](../release/README.md) | 18,475 | `0831c812cf2c61a7b0df8af8a6ec64a4c9082a7987f3aaa57d58d933beeaf86a` |
| [docs/release/RELEASE_CHECKLIST.md](../release/RELEASE_CHECKLIST.md) | 14,416 | `24dfe1d9e3cfbe54d7fe5f99694054f1d5a85a8b2d1796e82d245630215d9b80` |
| [docs/release/windows-version-resource.patch](../release/windows-version-resource.patch) | 3,049 | `c3ac979cab125c72ccbff76d1b665916c5e09a648ff6f829208f706e8a7357f1` |
| 本文档 | — | 不计算自身哈希 |

- 两个 PowerShell 脚本均为 ASCII-only（检查非 ASCII 字符数 0），目标 Windows PowerShell 5.1。
- `.iss` 为 ASCII-only（0 个非 ASCII 字符）；安装器 UI 通过 Inno 自带 `ChineseSimplified.isl` + `Default.isl` 提供中/英文，安装前说明页为英文 ASCII。
- 未修改其他文件；工作区中 `apps/pc/**`、`services/pc_core/**`、`docs/开发记录/**` 等改动来自并行任务，不属于本任务。

## 2. Inno Setup 下载、校验、安装与许可

### 2.1 来源与下载校验

| 项 | 记录 |
| --- | --- |
| 官方下载页 | `https://jrsoftware.org/isdl.php`（2026-12-28 获取；7.1.1 为推荐版本，发布日期 2026-10-28；页面同时提供 6.7.4） |
| GitHub Release | `https://github.com/jrsoftware/issrc/releases/tag/is-7_1_1`（API 查询：tag `is-7_1_1`，published `2026-10-28T19:27:03Z`） |
| 下载 URL | `https://github.com/jrsoftware/issrc/releases/download/is-7_1_1/innosetup-7.1.1-x64.exe` |
| 下载位置 | `D:\toolchains\cache\downloads\innosetup-7.1.1-x64.exe` |
| 大小 / SHA-256 | 14,336,568 B / `8a5a6711c3766a6e5fb74f280ba0e3551e719ce94538d901fdbd1f8f9920b3f0` |
| 与官方对照 | 与 GitHub Release API 提供的资产 `digest: sha256:8a5a6711...` **完全一致** |
| 旁签名文件 | `innosetup-7.1.1-x64.exe.issig`（380 B，SHA-256 `7d5b2443aa696254b6075311a77a6b838b3aa34f1db856a0873b2c73076bea69`，与 Release digest 一致）也下载到同目录；未使用 ISSigTool/GitHub CLI attestation 进一步校验（Authenticode + 官方 SHA-256 已足够，且未安装 gh） |
| Authenticode | `Status=Valid`（"签名已通过验证"）；签名者 `CN=Pyrsys B.V., O=Pyrsys B.V., S=Noord-Holland, C=NL`；签发者 `CN=Sectigo Public Code Signing CA R36, O=Sectigo Limited, C=GB`；证书指纹 `E0AB19C8D38CBF9C44709925122A7A02F8C70CB7`；证书有效期 2025-03-10 至 2028-03-10；时间戳签名者 `CN=Sectigo Public Time Stamping Signer R37, O=Sectigo Limited, C=Greater London, C=GB`（指纹 `E97818A928DA150A9FE1BF9CCC7AABB9A00EEEAC`，有效期至 2037-06-25） |

### 2.2 安装与 ISCC 确认

- 安装命令（当前用户安装，不请求管理员；目标 D 盘）：
  `innosetup-7.1.1-x64.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /CURRENTUSER /NOICONS /DIR=D:\toolchains\inno-setup`；退出码 0。
- 安装结果：`D:\toolchains\inno-setup\ISCC.exe`（2,136,992 B，SHA-256 `e0f9f1dc32032650c6629f6dee41eb6d20ba140e4e3c07c25d8a24f9ba781644`，Authenticode `Valid` / `CN=Pyrsys B.V.`）；`ISCC.exe --version` 输出 `7.1.1`；HKCU 卸载项 `DisplayName=Inno Setup 7.1.1`、`InstallLocation=D:\toolchains\inno-setup\`。安装含 Languages（含 `ChineseSimplified.isl`）、Examples、ISPPBuiltins.iss 等。
- 未安装 Inno Setup IDE 的签名/许可密钥；ISCC 以非商业模式运行。

### 2.3 许可记录（关闭清单 D4 的“记录”项）

- 安装目录 `license.txt`（1,521 B）：Inno Setup License，Copyright (C) 1997-2026 Jordan Russell / Portions 2000-2026 Martijn Laan；允许为**任何目的**使用、修改与再分发（包括商业应用），条件是：源码再分发保留版权声明和条件清单；二进制再分发保留版权声明与网址（例如 About 框）；不得冒称原作者；修改版本须明确标注。产品文档中的致谢“appreciated but not required”。项目不随安装器分发 Inno Setup 编译器本体（只分发用它编译出的安装器）。
- **重要事实（如实记录）**：本机 7.1.1 编译器输出 `Non-commercial use only`（无商业许可密钥时）；官方购买页（`https://jrsoftware.org/inno-setup/purchase`）说明会**请求**所有商业用户购买许可，并定义“商业用户”包括年收入超过 USD 5000 的营利组织/个人（含开源/免费软件收到的捐赠）；同时问答明确“**not strictly required**”，但要求实际发布商用安装器前购买许可。本项目为个人学习/自用、MIT 开源、无商业服务或 SLA（PRD §3.8），本次按非商业用途使用免费模式；若未来商业分发/达到门槛，由所有者购买商业许可或重新评估，不把“免费”写成无条件商用授权。
- 来源页面还提供源码与校验说明（Authenticode / GitHub Release Attestations / ISSigTool）；本次记录版本/URL/哈希/签名/安装路径/许可，相关值见 §2.1–2.3。

## 3. 打包工具设计与行为（已实现）

### 3.1 版本与资产契约

- 必填 `-Version X.Y.Z`：严格数字 SemVer，无 `v` 前缀/预发布/`dev`/前导零，每段 ≤ 65535；**没有默认版本**，不传即非零退出。`-Build` 可选 0–65535，省略时取 `apps/pc/pubspec.yaml` 的 `version: X.Y.Z+N` 的 N，传入时必须与 pubspec 一致；因此发布前必须 bump pubspec 并在不匹配时得到明确错误（不默认开发版）。
- 脚本强制 pubspec、SBOM 根版本、exe 四段版本与安装器四段版本均为 `X.Y.Z+N` / `X.Y.Z.N`；版本源不是环境变量，也不读默认开发版。`-SkipBuild` 不跳过任何版本/侧车校验。
- 产物：`<OutputDir>\personal-music-<X.Y.Z>-windows-x64-setup.exe`，与 `packages/pm_update/lib/src/release_asset.dart` 的 `releaseAssetNameFor(UpdatePlatform.windowsX64, SemVer)`（`personal-music-<maj>.<min>.<pat>-windows-x64-setup.exe`）一致；`<OutputDir>\SHA256SUMS.txt` 为 `<64hex>  <asset>\n`（ASCII，LF，无 BOM）。
- 最终双端 Release 的 `SHA256SUMS.txt` 需含 Android APK（`personal-music-X.Y.Z-android-universal.apk`）等全部发布资产；脚本只写 Windows 行并在输出/文档中警告，不把它冒充完整发布清单。

### 3.2 `scripts/package-windows.ps1` 参数与流程

- 参数：`-Version`（必填）、`-Build`、`-OutputDir`（默认 `<repo>\dist`）、`-SkipBuild`、`-SkipInstallerCompile`、`-RunnerDir`、`-Compression`（默认 `lzma2/max`，可选合法 Inno 压缩值）、`-IsccPath`（默认 `D:\toolchains\inno-setup\ISCC.exe`）、`-FfmpegSidecarDir`（默认 `D:\toolchains\ffmpeg-sidecar`）、`-WorkRoot`（默认 `D:\toolchains\cache\pm-package`）、`-RequireTag`、`-AllowDirty`、`-Force`、`-KeepWorkDir`、`-Sign`、`-SignToolName`、`-SignToolCommand`。
- 校验顺序：参数/签名参数 → 仓库/脚本/iss → 输出文件是否已存在（拒绝无 `-Force` 覆盖）→ git 工作区干净检查（忽略 OutputDir；`-AllowDirty` 仅干跑）/HEAD/`-RequireTag` 的 `vX.Y.Z` tag 指向 HEAD → pubspec 版本 `X.Y.Z+N` → LICENSE/README/THIRD_PARTY_NOTICES/4 份法律文本/SBOM（CycloneDX 1.5、根组件、版本）→ FFmpeg sidecar（pinned 二进制、manifest 字节数与哈希、LGPL 配置、版本文件、compliance 必需材料、6 个静态库/头文件/.o、51 条 `SHA256SUMS.txt`）→（非 SkipBuild）调用 `pc-build.ps1 -Release -PmVersion -PmBuild` → Runner 校验（exe、flutter_windows.dll、data/icudtl.dat、data/app.so、flutter_assets、拒绝 `kernel_blob.bin`、File/Product 四段版本、runner `ffmpeg\` 4 文件与 sidecar 字节一致+pinned）→ 组装暂存 → ISCC 编译 → 校验安装器版本/签名 → 发布 + `SHA256SUMS.txt`。
- 暂存：robocopy 复制 Release runner 并排除 `*.pdb,*.lib,*.exp,*.ilk,*.iobj,*.ipdb`；清理 `.dart_tool/pm-test-tmp/__pycache__`；复制根 `LICENSE/README.md/THIRD_PARTY_NOTICES.md/sbom.cdx.json`、`licenses\{learning,disclaimer,privacy,licenses}.md`、`licenses\install-notes.txt`（自动生成，含未签名/SmartScreen、安装位置、数据保留、升级/卸载、许可/FFmpeg、更新策略）、`licenses\ffmpeg\**`（manifest、SHA256SUMS、bin、compliance 完整副本）、可选 `licenses\third-party-texts`；逐项断言存在、无 PDB。
- 失败处理：任何校验/构建/编译/复制失败均非零退出（exit 1；ISCC 编译失败附尾部 30 行并保留日志路径说明）；清理唯一工作目录（默认成功/失败都清理；`-KeepWorkDir` 或 `-SkipInstallerCompile` 成功时保留暂存）；发布在编译成功并进行哈希复核后才发生，发布阶段失败会移除本次创建的 setup。`-SkipInstallerCompile` 不产生安装器/SHA256SUMS，保留暂存并退出 0。
- 签名：默认关闭；`-Sign` + `-SignToolName` + `-SignToolCommand`（命令须含 `$f`）才启用；通过 ISCC `--signtool=Name=Command` 与 .iss `SignTool={#SignToolName}`/`SignedUninstaller=yes` 编译期签 Setup 和卸载器；编译后要求 Authenticode Valid，否则失败。未用真实证书测试；安装后的 exe/DLL/ffmpeg 本体未加签名（见 §8 限制）。

### 3.3 `scripts/installer/personal-music.iss` 安装器行为

- 无发布默认值：缺 `AppVersion/BuildNumber/VersionQuad/StagingDir/OutputDir/OutputBaseName` 任一 define 即编译错误（`#error`；实测缺 AppVersion 退出码 2 并报 `AppVersion define is required`）。
- `AppId={{6F1C7B5E-3D2A-4E9B-9C7D-2A4E8F1B6C3D}` 固定，升级复用卸载日志与安装目录；`UsePreviousAppDir/UsePreviousGroup/UsePreviousTasks=yes`。
- 安装模式：`PrivilegesRequired=lowest`，默认 `{localappdata}\Programs\personal-music`（每用户，不需管理员/UAC；PRD/计划只固定 Inno Setup/Windows 11 x64/默认不签名，未要求 Program Files；选择理由见 WINDOWS_PACKAGING §6.1）。用户可改目录但仍非管理员模式。
- 兼容性限制：`MinVersion=10.0.22000`（Windows 11）；`ArchitecturesAllowed=x64compatible and not arm64`（x64，拒绝 Arm64/32 位）；`ArchitecturesInstallIn64BitMode=x64compatible`。
- 快捷方式：`{group}\personal-music` 与 `{group}\Uninstall personal-music`；`{userdesktop}\personal-music` 为未勾选的可选任务 `desktopicon`。`[Run]` 安装后可选启动（静默不启动）。无文件关联、无服务/后台任务、无系统级注册表写入（仅 Inno 卸载项）。
- 升级/卸载：`CloseApplications=yes`、`RestartApplications=no`；**无 `[UninstallDelete]`、无 `[InstallDelete]`**；不触碰 `%LOCALAPPDATA%\personal-music`（`library.sqlite`、`covers`、`library_view.json`、更新状态）、用户媒体库、下载目录、上传目录、标签写回备份/临时文件（`*.pm-writeback-*`）；卸载仅移除安装清单内文件、快捷方式与卸载器。安装目录与数据目录为不同目录（`%LOCALAPPDATA%\Programs\personal-music` vs `%LOCALAPPDATA%\personal-music`）。
- 未签名披露：`InfoBeforeFile=...\licenses\install-notes.txt` 在安装前展示未签名/SmartScreen 提示、SHA256SUMS 核对、安装/升级/卸载数据保留、许可证与 FFmpeg 材料位置、更新策略；`InfoBeforeFile` 内容由打包脚本写入。安装器 PE 版本：`VersionInfoVersion={VersionQuad}`、`VersionInfoProductVersion` 同、`VersionInfoTextVersion={AppVersion}+{BuildNumber}`、`VersionInfoProductTextVersion` 同、`AppVersion={X.Y.Z}`（DisplayVersion）、`OriginalFileName={OutputBaseName}.exe`、`CompanyName=a845742985`、`ProductName/FileDescription` 含 personal-music。
- 压缩：`Compression={#Compression}`（默认 `lzma2/max`）、`SolidCompression=yes`；`[Files]` 再以 `Excludes: "*.pdb,*.lib,*.exp,*.ilk,*.iobj,*.ipdb"` 加一层排除。
- 相对路径 `SetupIconFile=..\..\apps\pc\windows\runner\resources\app_icon.ico` 只读引用现有图标；未改 `apps/pc/windows`。

## 4. 验证记录（全部在 D 盘临时目录；产物为合成干跑，非发布物）

### 4.1 PowerShell 语法解析

`[System.Management.Automation.Language.Parser]::ParseFile` 对最终文件：

```text
PARSE OK scripts\package-windows.ps1 tokens=5475
PARSE OK scripts\pc-build.ps1 tokens=636
```

Python 链接检查：`docs/release/{README.md,WINDOWS_PACKAGING.md,RELEASE_CHECKLIST.md}` 的相对 Markdown 链接仅指向本次新增的本证据文件时暂缺（写本文档后满足），其余无断链。

### 4.2 参数/版本负向测试（命令 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\package-windows.ps1 ...`）

| 用例 | 退出码 | 关键输出（节选） |
| --- | ---: | --- |
| 缺 `-Version`，`-SkipBuild` | 1 | `Version is required ... This script has no default development version.` |
| `-Version 1.2` | 1 | `Invalid -Version '1.2': expected X.Y.Z ...` |
| `-Version v1.2.3` | 1 | `Invalid -Version 'v1.2.3' ...` |
| `-Version 1.2.3-dev` | 1 | `Invalid -Version '1.2.3-dev' ...` |
| `-Version 1.2.3`（与 pubspec 0.4.0+4 不符） | 1 | `apps/pc/pubspec.yaml version '0.4.0+4' does not match -Version 1.2.3` |
| `-Version 0.4.0 -Build 5` | 1 | `-Build 5 does not match apps/pc/pubspec.yaml build number 4` |
| `-Compression bogus` | 1 | `Unsupported -Compression value: bogus` |
| `-Sign`（无证书参数） | 1 | `-Sign requires -SignToolName and -SignToolCommand ... No certificate is configured by default.` |
| 仅 `-SignToolName/-SignToolCommand` | 1 | `-SignToolName/-SignToolCommand require -Sign (unsigned builds are the default).` |

`scripts/pc-build.ps1` 元数据校验（在触发 subst/env/flutter 前抛出，均退出 1）：`-Release` 缺 `-PmVersion`；`-PmVersion 1.2`；`-PmBuild dev`；`-PmBuild 70000`；非 Release 传 `-PmVersion`；`-ReleaseDartDefines 'PM_VERSION=9.9.9'`；`-ReleaseDartDefines 'BAD'`。未因此触发构建或改变 P: 映射（P: 原已由历史构建映射到仓库）。

### 4.3 打包负向测试（合成/篡改 Runner）

| 用例 | 退出码 | 关键输出（节选） |
| --- | ---: | --- |
| Runner `ffmpeg\ffmpeg.exe` 被篡改（文本占位） | 1 | `Bundled runner ffmpeg\ffmpeg.exe does not match the verified FFmpeg sidecar package. Rebuild with scripts\pc-build.ps1.` |
| Runner 含 `data\flutter_assets\kernel_blob.bin` | 1 | `Runner output contains data\flutter_assets\kernel_blob.bin (a debug/JIT build marker). Refusing to package a non-Release build.` |
| Runner exe 版本不符（用 ISCC.exe 冒充，quad 0.0.0.0） | 1 | `Windows file version mismatch: personal_music_pc.exe reports 0.0.0.0, expected 0.4.0.4...` |
| 目标 setup 已存在且未传 `-Force` | 1 | `Output already exists: ... Refusing to overwrite a release asset without -Force.` |
| `-RequireTag` 但 `v0.4.0` tag 不存在 | 1 | `-RequireTag: tag v0.4.0 does not exist. Create the stable vX.Y.Z tag first.` |

### 4.4 合成 Runner 完整干跑（已清理）

**合成 Runner**（`D:\toolchains\cache\pm-package-test\runner`）：`personal_music_pc.exe` 复制自当时现有 Debug 构建（quad 0.4.0.4，文件版本字符串 0.4.0+4，仅用于满足版本资源检查），`flutter_windows.dll`/`sqlite3.dll`/`pm_bridge.dll`/`data\icudtl.dat`/`data\app.so`/`data\flutter_assets\placeholder.txt` 为 ASCII 占位文件（非真实 DLL/快照），`ffmpeg\` 为真实 sidecar 的 4 个文件。**此 Runner 不是可运行发布应用。**

**命令**（当时 HEAD `671c1d798fab1923dbddcabcf479383a658e7bf7`，工作区有并行任务改动 31 项，故用 `-AllowDirty`；干跑用 `lzma2/fast`）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\package-windows.ps1 `
  -Version 0.4.0 -Build 4 -SkipBuild `
  -RunnerDir 'D:\toolchains\cache\pm-package-test\runner' `
  -OutputDir 'D:\toolchains\cache\pm-package-test\out' `
  -WorkRoot 'D:\toolchains\cache\pm-package-test\work' `
  -AllowDirty -Compression lzma2/fast -KeepWorkDir
```

**结果**：退出码 0。

```text
[package-windows] Release identity: v0.4.0 build 4 (quad 0.4.0.4, asset personal-music-0.4.0-windows-x64-setup.exe)
[package-windows] SBOM root version matches: 0.4.0+4
[package-windows] FFmpeg 9.1 sidecar verified: pinned binaries, LGPL-only configure, 51 SHA256SUMS entries, relink/source/config materials present.
[package-windows] Runner exe product/file version: 0.4.0.4 (string: 0.4.0+4)
[package-windows] Runner output verified: D:\toolchains\cache\pm-package-test\runner
[package-windows] Staging verified: 12050 files, 242.6 MB -> ...\staging
[package-windows] Inno Setup compiler version: 7.1.1
[package-windows] Installer compiled: ...\setup-out\personal-music-0.4.0-windows-x64-setup.exe (77400658 bytes, SHA-256 31e81831fcfd46a83eed7dcfc75392b7f21ee074e00ee217801e95869b3425a0)
[package-windows] DONE
  Installer : D:\toolchains\cache\pm-package-test\out\personal-music-0.4.0-windows-x64-setup.exe
  Size      : 77400658 bytes
  SHA-256   : 31e81831fcfd46a83eed7dcfc75392b7f21ee074e00ee217801e95869b3425a0
  Checksums : D:\toolchains\cache\pm-package-test\out\SHA256SUMS.txt
  Version   : 0.4.0 build 4 (file/product version 0.4.0.4)
  Signature : NONE (unsigned; Windows SmartScreen will warn; disclose in download notes)
```

**产物核对**：

- `SHA256SUMS.txt` 内容（109 B，单行）：`31e81831fcfd46a83eed7dcfc75392b7f21ee074e00ee217801e95869b3425a0  personal-music-0.4.0-windows-x64-setup.exe`；独立计算 setup 的 SHA-256 与之一致（`match=True`）。
- Setup PE 版本：`FileVersion=0.4.0+4`、`ProductVersion=0.4.0+4`、`FileMajorPart/MinorPart/BuildPart/PrivatePart=0/4/0/4`、`ProductName=personal-music`、`CompanyName=a845742985`、`OriginalFilename=personal-music-0.4.0-windows-x64-setup.exe`、`FileDescription=personal-music 0.4.0 Windows x64 installer`。
- `Get-AuthenticodeSignature` 状态：`NotSigned`（符合默认不签名设计）。
- 暂存树实测：`files=12050`、`bytes=254,393,258`（按 1024² 为 242.6 MB）；`*.pdb=0`；`*.lib/*.exp/*.ilk/*.iobj/*.ipdb=0`；`.dart_tool/pm-test-tmp/__pycache__` 目录均为 0；顶层含 `data/`、`ffmpeg/`、`licenses/`、`personal_music_pc.exe`、`flutter_windows.dll`、`sqlite3.dll`、`pm_bridge.dll`、`LICENSE`、`README.md`、`THIRD_PARTY_NOTICES.md`、`sbom.cdx.json`；`licenses/` 含 4 份法律文本、`install-notes.txt`、`ffmpeg/`；`licenses/ffmpeg/` 含 `manifest.json`、`SHA256SUMS.txt`、`bin/{"ffmpeg.exe","ffprobe.exe"}`、`compliance/{README.md,config,licenses,relink,source}`；运行时 `ffmpeg/` 含 4 个文件（与 sidecar 一致）。暂存树大小/文件数包含 FFmpeg 源码/构建树/relink 材料（约 230 MB）与安装设备副本。
- 干跑用 `lzma2/fast` 是为了控制耗时；正式发布默认 `lzma2/max` 的完整体积/耗时长未实测（默认值已通过最小暂存试编译验证语法，见 §4.6）。

### 4.5 `-SkipInstallerCompile` 路径

以相同合成 Runner 运行 `-SkipInstallerCompile`（输出目录 `...\out-skip`、工作根 `...\work-skip`，`-Compression lzma2/fast`）：退出码 0；输出 `Skipping Inno Setup compile ... Staged tree retained for inspection; no installer or SHA256SUMS was produced.`；`work-skip\pm-...\staging\licenses\ffmpeg\compliance\source\ffmpeg-9.1\configure` 存在；未生成安装器；未生成 `out-skip`。验证了跳过编译时仍完整校验与暂存、保留目录的语义。

### 4.6 ISCC / .iss 预处理与试编译

- 最小暂存（`stage/hello.txt`、`stage/licenses/install-notes.txt`）用合法 `--define` 直接试编译 `personal-music.iss`（`lzma2/fast`）：退出码 0，产物 2,081,790 B，PE 四段版本 0.4.0.4，`ProductName=personal-music`、`CompanyName=a845742985`、`FileVersion=0.4.0+4`。
- 不传 `--define=Compression` 的同一最小暂存试编译（使用 .iss 默认 `lzma2/max`）：退出码 0，产物 2,081,790 B；确认默认压缩分支可编译。
- `--preprocess`（传入全部 define + `--define=SignToolName=fakesign --signtool=fakesign=fake.exe $f`）：退出码 0，预处理输出含 `SignTool=fakesign` 与 `SignedUninstaller=yes`（验证签名分支指令生效，不实际签名）。
- 缺必填 define 的 `--preprocess`（不传任何 define）：退出码 2，输出 `Error on line 8 ... AppVersion define is required (numeric X.Y.Z; no leading v).`。
- `--quiet` 下强制 ISCC 错误（缺 StagingDir 文件）：退出码 2，错误仍输出到 stderr/`2>&1`（打包脚本捕获并附尾部输出）。
- 未运行带真实证书的 `-Sign` 编译；未运行完整 `lzma2/max` 大包编译。

### 4.7 版本资源补丁验证

- 现状（只读）：`apps/pc/windows/runner/Runner.rc` 由 `FLUTTER_VERSION_*` 宏生成 `FILEVERSION/PRODUCTVERSION` 与字符串；`runner/CMakeLists.txt` 从 Flutter 生成配置取这些宏；当前 `apps/pc/windows/flutter/ephemeral/generated_config.cmake` 的 `FLUTTER_VERSION=0.4.0+4`、`FLUTTER_VERSION_BUILD=4`；现有 Debug exe 四段版本 0.4.0.4。
- 可选补丁在 `D:\toolchains\cache\pm-patchgen` 临时 git 仓库生成（基线复制实际文件）；`git apply --check --verbose docs\release\windows-version-resource.patch` 在实际仓库退出码 0（未改动任何文件）。
- 在临时副本上使用 MSVC RC（SDK 10.0.26100.0 `rc.exe`）以 `/d PM_FILE_VERSION_NUMBER=0,4,0,4 /d PM_VERSION_STRING="0.4.0+4"` 编译补丁后的 `Runner.rc`：退出码 0，生成 `runner-test.res`（34,988 B，临时目录）。未做 CMake/Flutter 端到端构建（见 §8）。

### 4.8 其他

- 未执行任何 `flutter` 构建/测试命令（Flutter 工具源码仅只读参考，用于确认 `--build-name/--build-number` 与 `FLUTTER_VERSION` 行为）。
- 未运行 `scripts/generate-release-compliance.py` 重新生成合规材料（输入未变；SBOM 仍为 0.4.0+4 版本，与当前开发版相符）。

## 5. 与 PRD/计划/合规要求的对照

依据：`docs/开发计划/01-开发计划总纲.md` §6.4、§9 默认值；`docs/开发计划/02-V1执行清单与验收.md` S5-03/S5-04；`PRD/需求迭代/v1.0/需求评估与最优方案-v1.0.md` §3.8；`docs/release/README.md` 与 `RELEASE_CHECKLIST.md`；`packages/pm_update` 资产契约；`docs/design/{pc9-upload-design,tag-writeback-design}.md`（未新增发布资产命名/随包约定；安装器不触碰媒体库、上传目录、写回备份/临时文件，与设计中的用户文件位置相容）。

| 要求 | 状态 | 说明 / 证据 |
| --- | --- | --- |
| 01 §6.4(1) LICENSE + 版权人/年份 + README/关于页一致；学习声明不作商用限制 | **部分** | 安装器随包 `LICENSE`（MIT，校验含 “MIT License”）、根 README、四份法律文本；安装器/README 未改根 README 的 C-05 缺口；关于页离线文档由 S5-01/PC2 负责（并行中）；法务复核未做。 |
| 01 §6.4(2) FFmpeg PC sidecar 静态 exe 需可重链接材料；不用 GPL/nonfree；记录版本/configure/启用组件；Android 扩展同 | **PC 已实现打包，Android 未完成** | PC：脚本逐项校验并随安装器打入 `licenses\ffmpeg`（源码树/归档/relink 库与头文件/链接命令/脚本/config/licenses/README，manifest/SHA256SUMS）；LGPL-only configure 校验；51 条 SHA-256 全部通过；安装器只装材料，不改上游源码；IJG 致谢在通知/许可页。Android Media3 FFmpeg 扩展未收集（P1 阻塞，B6/C1）。 |
| 01 §6.4(3) 第三方声明/许可 + 基本 SBOM；与关于页一致 | **部分** | 通知（203,669 B）与 SBOM（CycloneDX 1.5，325 组件，660,125 B）随包复制；SBOM Android 依赖/扩展未覆盖、release 依赖拆分未做（C2）、A5 每组件许可证原文包缺失（`license-texts` 不存在，脚本告警）；关于页离线嵌入待 S5-01。 |
| 01 §6.4(4) 版本与签名：Android 签名/versionCode；Windows 默认不签名并如实披露；Windows 文件版本与 tag 一致 | **Windows 部分** | 版本规则/四段 PE/安装器版本/asset 名称已实现并强制校验；默认不签名且安装前说明/文档披露；根 README 未披露（C-05/D6 未关闭）；Android 不在本任务；版本资源零补丁路径依赖真实 Release 构建验证（尚未跑）；可选补丁未应用。 |
| 01 §6.4(5) 包/SHA256SUMS 由 tag CI 生成；Windows 干净安装+卸载；升级；数据保留 | **部分/未完成** | 脚本支持干净工作区+`-RequireTag` 与本地/CI 调用，可复跑；**无 Git tag/CI 流水线改动**（范围内仅 scripts/docs），最终“由 tag CI 生成”需 lead/CI 接入；Windows 单平台 SHA256SUMS 已干跑生成；最终双端 `SHA256SUMS.txt` 未生成；干净安装/卸载/升级/数据保留未实机执行。 |
| 01 §6.4(6) 更新检查全部状态/失败关闭/不自动下载安装/固定 Releases 页面 | **不在本任务** | 安装器/文档不自动下载/安装，说明固定 GitHub Releases；更新检查 UI/测试由 S5-01/PC2、S5-04 验证；本任务未运行/验证。 |
| 01 §6.4(7) 15 项验收有证据、无 P0/P1、隐私与实现一致 | **不在/未完成** | 未有 15 项全量验收与 Android P1 关闭；本任务未宣称；隐私文案 S5-01/S4 落地后复核。 |
| 01 §6.4(8) 16KB 验证 | **不在本任务** | Android 范围。 |
| PRD §3.8 统一 tag `vX.Y.Z`；稳定 Release 必须同时含 Windows setup、Android APK、`SHA256SUMS.txt`；精确命名；失败关闭；不自动下载安装；打开固定 Releases 页面 | **遵守，最终双端资产未产出** | 脚本只接受稳定数值 `X.Y.Z`（拒绝 v/dev/预发布）；资产名与 `pm_update` `releaseAssetNameFor` 精确一致；安装器 AppUpdatesURL 为固定仓库 Releases；说明页明确不自动更新；脚本警告最终 SHA256SUMS 必须合并 Android；APK 由 Android 任务产出。 |
| PRD §3.8 版本元数据：versionName=tag 数字、versionCode 单调、Windows 文件版本同步；draft 冒烟/保留最近两版/坏版本改 prerelease 等发布纪律 | **工具支持部分** | Windows exe/安装器版本检查、pubspec/SBOM 同步检查、`-RequireTag`、`-Force` 覆盖保护、输出前哈希复核、失败清理已实现；Android versionCode/Release 操作流程由发布人执行；文档 §11 列出冒烟、回滚、保留两版等步骤。 |
| 01 §9 默认：Windows 安装包用 Inno Setup（记录许可）；Windows 默认不签名并披露 | **已执行/部分** | Inno Setup 7.1.1 安装并记录许可（D4 [x]）；默认不签名；披露在安装器说明页与文档，根 README/下载说明未完成（C-05）。 |
| S5-03 “tag 才产发布物；版本/资产命名一致；无密钥入库/日志；资产可由 CI 复现；不手改产物” | **工具已准备，执行待 lead** | 脚本支持 tag/干净树校验；无密钥读取/写入；输出物由脚本构建/编译生成；日志有 ISCC 输出（无密钥）；未手改安装器/产物；实际 tag CI 发布未执行。 |
| 清单 A5 每组件许可证原文包 | **未完成** | 未生成 `docs/release/license-texts/`；脚本可选复制并告警（F9）。 |
| 清单 B4 PC 材料随发布物 | **干跑已随包，真实发布未执行** | 暂存/安装器干跑含完整 `licenses\ffmpeg`；真实 Release 包与安装验证待 lead；B4 仍 [ ]。 |
| 清单 D4 Inno 许可记录 | **已完成** | 见 §2.3、README §9、清单 D4 [x]。 |
| 清单 D5/D6/D7/D8 | **未完成/部分** | 最终 SHA256SUMS 未生成；未签名披露未进根 README；schema 复核发布前需复跑；人工/法务放行未做。 |

## 6. 未验证项、限制与缺口

1. **未运行真实 Release 构建/真实打包**：本任务按要求不运行 Flutter 构建/测试，也未改动 PC2/PC9 文件；干跑 Runner 为合成（复制 Debug exe + 占位文件 + 真实 FFmpeg 4 文件），不可运行/不可发布。`pc-build.ps1 -Release` 的 `--build-name/--build-number` 与 dart-define 传参只做了源码级依据（Flutter 3.50.4 `build_windows.dart`/`cmake.dart`/`common_options.dart`）与参数负向测试，未做真实构建验证。
2. **未在系统上安装/卸载/升级**：未运行 setup.exe（未写 HKCU 卸载项/未创建快捷方式/未实际卸载）；快捷方式、卸载保留数据、CloseApplications、升级覆盖等均为 .iss/脚本设计，需干净 Windows 11 x64 实测。
3. **签名未验证**：无代码签名证书；默认路径只验证了输出 `NotSigned`；`-Sign` + Inno SignTool 仅通过 .iss 预处理确认指令生效；安装后的 exe/DLL/ffmpeg 未纳入签名；未验证 `--signtool` 在真实命令行含空格/$f 的传递。
4. **压缩耗时/体积未验证**：干跑用 `lzma2/fast`（合成 Runner 生成 77,400,658 B setup）；默认 `lzma2/max` 只做了最小暂存试编译（2,081,790 B），真实仓库/合规材料规模下的编译时间与最终体积未测。
5. **版本资源补丁端到端未验证**：补丁未应用；只在临时副本用 rc.exe 编译 Runner.rc 并 `git apply --check`；CMake 在真实 Flutter Release 构建中传递宏的行为未实测。零补丁路径（Flutter `--build-name/--build-number`）也未在真实构建中验证。
6. **发布门禁缺口仍在**：S5-02 的 Android Gradle/Maven 依赖与 Android Media3 FFmpeg 扩展（P1）；A5 每组件许可证原文包；C2 release 依赖拆分；C3/根 README 未签名/SHA-256/更新披露（C-05）；S5-01 关于页离线文档与 S4 写回落地；U-02；D7 schema 复跑、D8 人工/法务复核。脚本的警告不能代替关闭。
7. **CI 未接入**：本任务范围只允许 scripts/ 与 docs/，未修改 `.github/workflows`；tag CI 需要 lead 把 `package-windows.ps1 -RequireTag` 接入并在 Windows runner 准备 Inno Setup/FFmpeg 材料/工具链；当前只在本地 D 盘环境验证。
8. **Windows 平台限制**：`MinVersion=10.0.22000` 与 `ArchitecturesAllowed=x64compatible and not arm64` 是依据 01 §9 “Windows 11 x64” 设定；Windows 10/Arm64 未支持也未测试；每用户安装而非 Program Files；若需要全机安装或 Win10 支持需修改 .iss 并重测。
9. **安装器 UI 语言**：InfoBefore 说明页为英文 ASCII；Inno 界面中/英；未做中文安装说明页（避免脚本非 ASCII）；未自定义 wizard 图片/许可点击页；无文件关联（PRD 非必须）。
10. **工作区卫生**：`dist/` 未被根 `.gitignore` 忽略（未改根文件）；最终发布后不要提交构建产物；仓库仍有并行任务未提交改动，真实发布必须在全部合并并提交后进行。

## 7. 最终打包待办清单（lead）

**时点**：PC2 UI、PC9-A、PC9-B、S4-03 合并并提交后；S5-02 阻塞关闭/所有者决定后；版本与构建号确定后。

1. 关闭 S5-02/S5-03 缺口：Android Gradle/Maven 依赖与 Android Media3 FFmpeg 扩展（B6/C1）；release 依赖拆分（C2）；每组件许可证原文包（A5，建议落 `docs/release/license-texts/`）；根 README/下载说明 C-05（更新检查、未签名、SHA-256、Android）；S5-01 关于页/离线文档；U-02 对齐；重新运行 `generate-release-compliance.py --strict` 与固定 1.5 schema 校验并保存输出。
2. 选择版本 `X.Y.Z` 与单调 build `N`；将 `apps/pc/pubspec.yaml` 的 `version` 更新为 `X.Y.Z+N`（Android versionCode 同步，由对应任务执行）；重新生成 docs/release（SBOM 根版本将变为 `X.Y.Z+N`）；提交；确保没有未提交/未跟踪的发布相关文件。
3. （可选）应用 `docs/release/windows-version-resource.patch`（`git apply`）并提交；做一次干净 Release 构建验证版本资源；如不应用，确认零补丁路径（pc-build 传参）在真实构建中生效。无论哪种，exe 必须为 `X,Y,Z,N`。
4. 确认前置：`D:\toolchains\inno-setup\ISCC.exe` = 7.1.1（或更新版本，记录许可/哈希/签名）；`D:\toolchains\ffmpeg-sidecar` 材料完整并与 pinned 哈希/51 条 SHA256SUMS 一致；工具链按 `scripts/env.ps1` 可用；D 盘足够空间（暂存约 240+ MB、安装器约 80+ MB，默认 lzma2/max 需更多临时/时间）；工作区干净。
5. 创建稳定 tag `vX.Y.Z` 指向该提交；运行：
   `powershell -NoProfile -ExecutionPolicy Bypass -File scripts\package-windows.ps1 -Version X.Y.Z -Build N -RequireTag`（默认 `lzma2/max`，默认输出 `dist\`）。保存控制台、退出码、产物大小与 SHA-256；确认 `dist\personal-music-X.Y.Z-windows-x64-setup.exe` 与 `SHA256SUMS.txt`；将产物移到发布 staging（不提交 git）。
6. 构建同版本 Android 通用 APK；生成覆盖 Windows setup + APK（+其它实际发布资产）的完整 `SHA256SUMS.txt`；核对 `pm_update` 的资产匹配（精确文件名、唯一匹配）。
7. 在干净 Windows 11 x64 账户/VM 做完整演练：SHA-256 核对；运行未签名安装器（确认 SmartScreen 披露）；检查安装路径/无管理员、开始菜单/桌面可选快捷方式、启动、随包 FFmpeg（不设 `PM_FFMPEG_SIDECAR` 播放 APE/Opus）、关于页版本/构建/更新检查各状态、离线四条法律声明、`licenses\ffmpeg` 材料完整；卸载后确认 `%LOCALAPPDATA%\personal-music`/媒体/上传/写回备份保留；用上一发布版覆盖安装验证升级保留数据；保存日志/截图/哈希到证据。
8. 按 PRD §3.8 完成更新检查 mock/受控 beta 演练（发现新版→固定 Releases 页面→下载→覆盖安装→数据保留），走 draft Release 冒烟后发布；不重传/不覆盖资产；保留最近两个版本；坏版本改 prerelease 并升 patch；发布后 24h 记录真实 latest 检查。
9. 更新 RELEASE_CHECKLIST（逐项附证据、勾选；F1/F2 已可勾），取得所有者/法务人工复核（D8）；所有 S5 门禁全绿、无 P0/P1 后才可发布。

## 8. 风险登记（本次相关）

| 风险 | 说明 / 缓解 |
| --- | --- |
| 未签名 SmartScreen 警告 | 默认不签名，Windows 可能显示 “Windows protected your PC”；安装器说明页/文档/下载说明披露并用 SHA-256 指引核对；每用户安装避免 UAC；是否签名由所有者决定。不得把未签名说成已签名/可信发布。 |
| 安装/升级破坏数据（P0 风险） | 安装器无 `[UninstallDelete]/[InstallDelete]`，用户数据在 `%LOCALAPPDATA%\personal-music` 与媒体目录，不在安装目录；升级同 AppId 覆盖安装；仍必须用复制/夹具环境实测安装→登录/播放→升级→卸载→数据/媒体完整，且 bad 版本可回滚。 |
| 权限/多用户 | 当前每用户安装；Program Files/全机安装、多用户共享、UAC 未支持/未测；若后续改 admin 模式需重新评估数据目录与权限。 |
| FFmpeg LGPL 合规材料/体积 | 安装器包含完整 source/build tree/relink/config/licenses（约 230MB 合规材料）；需确保每次 FFmpeg 升级都同步材料、SHA256SUMS、SBOM/通知、版本字符串；当前 Android 扩展缺失；法务复核未做。 |
| FFmpeg 侧车运行可用性 | 运行时 `ffmpeg\` 只复制 4 个文件并由脚本校验 pinned 哈希/与源包一致；真实 Release 需验证无需环境变量即可 APE/Opus 播放；运行中若文件缺失/被替换，应用需明确报错（agent 既有行为）。 |
| 版本漂移/SBOM 过期 | 脚本强制 pubspec=SBOM=exe/安装器=`X.Y.Z+N`，不匹配即失败；发布前必须 bump+重生成；避免只改 pubspec 或只改 dart-define；版本资源补丁/零补丁路径仍需真实构建验证。 |
| SHA256SUMS 不完整/发布纪律 | 脚本只写 Windows 行；必须发布包含 APK 的完整 SHA256SUMS；不重传/覆盖资产；`-Force` 仅本地覆盖用；发布从 tag 干净树构建。 |
| 卸载残留/旧文件 | 升级后旧版本独有文件可能残留（Inno 追加卸载日志）；如遇问题在新目录干净安装；卸载只删安装清单文件，不删用户数据；需实测确认卸载器不误删数据目录。 |
| 构建/打包耗时与 D 盘空间 | 默认 `lzma2/max` + 12k 文件 + 230MB 材料耗时较长；预留时间/磁盘；工作目录默认 D 盘并在结束清理；`-KeepWorkDir` 会占约 500MB+。 |
| 商业许可 | 当前以 Inno Setup 非商业免费模式使用；若项目商业化/超收入门槛，需购买 Inno Setup 商业许可或更换打包工具；已记录 D4。 |
| 未验证补丁与并行 UI 冲突 | 本次不改 apps/pc/windows；补丁留待 lead 合并后应用；若应用需重新 clean build 并复跑版本检查。 |

## 9. 清理与范围确认

- 测试临时目录均在 D 盘并已清理（`D:\toolchains\cache\pm-package-test`、`pm-isscc-scratch`、`pm-iss-smoke`、`pm-patchgen`；默认工作根 `D:\toolchains\cache\pm-package` 未被本次使用）。保留的只有 Inno 安装目录 `D:\toolchains\inno-setup` 与下载缓存 `D:\toolchains\cache\downloads\innosetup-7.1.1-x64.exe(.issig)`（交付要求，D 盘）。
- 未触碰真实曲库、未运行 Flutter 构建/测试、未安装安装器到系统、未提交 git、未修改禁止修改的目录/文件。
- 本次只完成工具准备与合成干跑；最终真实打包与发布由 lead 按 WINDOWS_PACKAGING §11 执行。
