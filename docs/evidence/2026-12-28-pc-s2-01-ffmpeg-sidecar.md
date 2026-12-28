# PC S2-01 阶段一：LGPL-only FFmpeg sidecar 构建与 APE/Opus 解码验证

日期：2026-12-28（Asia/Shanghai，工具勘察约 10:18，构建/测试约 10:23–10:55）
任务：共享任务 `task-2`（S2-01 阶段一）；本轮**未 git commit/push**。
判定：**阶段一完成（带范围与验证限制）**——已产出可复跑的 LGPL-only Windows FFmpeg sidecar（静态 `ffmpeg.exe` + `ffprobe.exe`）、完整本地合规/可重链接材料，以及合成 APE/Opus 解码与 `-ss` seek 的 26/26 自动检查证据。**S2-01 尚未整体完成**：Rust T1/T2 路由、真实播放接入、打包/探测、S5 对外分发合规材料与法律审核未做；本轮未修改 `native/rust_core`、`apps/pc`、`pc_core` 或开发计划文档。

## 1. 范围与结论

按 [01-开发计划总纲.md](../开发计划/01-开发计划总纲.md) §3.4（Windows 音频/标签约束）与 §6.4（FFmpeg 合规）及 [02-V1执行清单与验收.md](../开发计划/02-V1执行清单与验收.md) S2-01：

- 完成：本机勘察；固定 FFmpeg 版本；`--disable-gpl --disable-nonfree --disable-version3` 最小静态构建；保留源码/对象/静态库、configure/config、精确链接与 strip 命令、relink 脚本；合成 APE/Opus 夹具；`-ss` 定位解码与错误路径实测；本证据。
- 未做（不属于阶段一或留待 S2-01 后续）：Rust 侧 T1（Symphonia）/T2（sidecar）路由、队列/播放器接入、真实用户曲库试听、安装包打包与随包探测、S5 公开发布（源码/合规材料对外提供、第三方声明、SBOM、法律审核）。
- 结论：sidecar 仅链接 LGPL 兼容组件，无 GPL/nonfree/version3、无外部库、无网络协议；PE 导入仅 Windows 系统 DLL；APE 解码逐位无损并与源 PCM 完全一致；APE 与 Ogg Opus 的输入/输出 seek 在实测点均与连续解码切片逐字节一致；错误路径与截断文件行为已实测并给出接入建议（§7）。

## 2. 本机勘察与工具链

- 机器：Windows 11 专业版，版本 10.0.26300；AMD Ryzen 5 7500F（12 逻辑核）；内存 31.6 GB；D: 构建前可用约 53.3 GiB，构建后约 52.1 GiB；工作目录 `E:\AI内容\GitHub项目\personal-music`（中文路径，仅放仓库脚本/文档；产物与测试全部在 D:）。
- 初始工具勘察（2026-12-28）：
  - `D:\toolchains\ffmpeg-dev\node_modules\@ffmpeg-installer\win32-x64\ffmpeg.exe`：npm 包 `@ffmpeg-installer/win32-x64` 4.1.0，`package.json` 标注 `GPLv3`；`ffmpeg version N-92722-gf22fcd4483`（2018，gcc 8.2.1），configure 含 `--enable-gpl --enable-version3 --enable-libopus ...`；64,458,752 B，sha256 `c8abc49e7be62dde8e12972af373959e0076a7b8dc8040eb45978e0608f8781e`。**判定：仅供开发夹具编码，绝不作为产品 sidecar/随包分发。** 其 `-encoders` 有 `opus`/`libopus`/`flac`/`pcm_s16le` 等，**没有 `ape` 编码器**；`-decoders` 有 `ape`/`opus`。
  - `D:\toolchains\mingw64` 存在但为空；初始 PATH 无 `gcc`/`make`/`nasm`/`pkg-config`；`D:\toolchains\vs2022-buildtools`（MSVC/CMake/Ninja）存在但未用于本次 FFmpeg 构建；Git 2.54.0。
  - 网络：github.com、pub.dev、ffmpeg.org、repo.msys2.org 均可达（HEAD 200）。
  - Python：只用 DSH 内置 `C:\Users\84574\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe`（3.12.14）；未安装系统 Python。
- 本轮新装工具（全部在 D:，均不入库）：
  - **MSYS2**：`msys2-base-x86_64-20261216.tar.xz`（43,212,840 B，sha256 `4fc0648206189b7a97146dcd52ab305e26f64475910d7933f2e905d3d5c2b702`，来自 msys2-installer release `2026-12-16`）→ `D:\toolchains\msys64`。pacman 安装：`mingw-w64-x86_64-gcc 16.2.0-9`、`mingw-w64-x86_64-binutils 2.47-5`、`mingw-w64-x86_64-nasm 3.02-1`、`mingw-w64-x86_64-winpthreads/crt/headers 14.0.0.r777.g38da246f8-2`、`make 4.4.1-3`、`diffutils 3.12-1`、`pkgconf 3.0.11-1`（另有 pacman 6.1.0-34、msys2-keyring 1~20261203-1）。安装期间 `mirror.msys2.org` 对 mpfr 返回过一次 429，随后成功。
  - **Monkey's Audio 13.73 x64 CLI**：`https://monkeysaudio.com/x64` → `MonkeysAudio-13.73-x64-setup.exe`（2,973,344 B，sha256 `48e550ab7cf5c0b6b693a67515e725f819bed68ff6f1d4c7e078893925b20ee0`），`/S /D=D:\toolchains\monkeysaudio` 静默安装；`MAC.exe` 498,488 B，sha256 `40db436da250819850ad9783f23b918db014418b64cbb0a9dc0b305ddf9ddd0b`，v13.73。**仅作测试夹具编码器，不入产品包。**
  - **开发 FFmpeg npm tarball（备用缓存）**：`https://registry.npmjs.org/@ffmpeg-installer/win32-x64/-/win32-x64-4.1.0.tgz`，22,202,240 B，sha256 `2aa313be3585994d710197bc4196f5fcbb6a1469be1013b24d200e45d773592f`；仅用于测试脚本 `-BootstrapTestTools` 的可选重装（本机直接用已解压的 `ffmpeg-dev`）。
  - Monkey's Audio SDK（`MAC_1373_SDK.zip`，1,755,742 B，sha256 `5d63001d69690e5f9459d319efe294ad53c8e3c51ab4352483d5e2cf3b500e65`）解压到 `D:\toolchains\monkeysaudio-sdk` 仅作参考，未参与构建。

## 3. 固定版本、configure 与产物

### 3.1 版本与来源

- FFmpeg **9.1**（"Gauss"，2026-11-20 发布；最新 stable 9.1 release branch）；官方 tarball `https://ffmpeg.org/releases/ffmpeg-9.1.tar.xz`，12,557,532 B，sha256 `1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433`。
- PGP：`ffmpeg-9.1.tar.xz.asc`（sha256 `8c0bf6017492434e11766c6cc841b30e4a6b31e896eaf813de0acd05757fd50e`）由 FFmpeg release signing key 签名，指纹 `FCF9 86EA 15E6 E293 A564 4F10 B432 2F04 D676 58D8`（`ffmpeg-devel.asc`，sha256 `397b3becedcd5a98769967ff1ff8501ddc89f8368b8f766e4701377d7dbaabe5`）；`gpg --verify` 返回 VALIDSIG（密钥自签名、未做 Web-of-Trust 信任，仅作为 sha256 之外的来源校验）。
- 库版本：libavutil 61.19.100、libavcodec 63.24.100、libavformat 63.16.100、libavfilter 12.8.100、libswscale 10.5.100、libswresample 7.6.100。
- 构建工具：MSYS2 `gcc 16.2.0 (Rev9, Built by MSYS2 project)`、GNU ld 2.47.20260726、NASM 3.02、GNU Make 4.4.1；目标 `--arch=x86_64 --target-os=mingw32`。

### 3.2 configure 全文

```text
./configure --prefix=/d/toolchains/ffmpeg-sidecar/build/install --arch=x86_64 --target-os=mingw32 --enable-static --disable-shared --disable-gpl --disable-nonfree --disable-version3 --disable-programs --enable-ffmpeg --enable-ffprobe --disable-doc --disable-network --disable-autodetect --disable-iconv --disable-zlib --disable-bzlib --disable-lzma --disable-avdevice --disable-everything --enable-protocol=file,pipe --enable-demuxer=ape,ogg --enable-decoder=ape,opus --enable-parser=opus --enable-muxer=pcm_s16le,pcm_f32le,wav --enable-encoder=pcm_s16le,pcm_f32le --enable-filter=aresample --extra-ldflags='-static -Wl,--no-insert-timestamp'
```

configure 摘要（`compliance/config/configure.log` 末尾）：

```text
Libraries: avcodec avformat swresample avfilter avutil swscale
Programs:  ffmpeg ffprobe
Enabled decoders: ape opus
Enabled encoders: pcm_f32le pcm_s16le
Enabled parsers:  opus
Enabled demuxers: ape ogg
Enabled muxers:   pcm_f32le pcm_s16le wav
Enabled protocols: file pipe
Enabled filters:  aformat crop transpose alphamerge format trim anull hflip vflip aresample null atrim rotate
External libraries: (none)
License: LGPL version 2.1 or later
```

- GPL/nonfree/version3：configure 显式 `--disable-gpl --disable-nonfree --disable-version3`；最终二进制 `ffmpeg -version` 的 configuration 行同样包含这三个 disable 且不含 `--enable-gpl`/`--enable-version3`（见 `compliance/config/ffmpeg-version.txt`）；`ffmpeg -L` 输出 LGPL v2.1 or later（`compliance/config/ffmpeg-license.txt`）。
- 说明：运行期输出格式名是 `s16le`/`f32le`/`wav`（`ffmpeg -muxers` 实测），configure 的组件名是 `pcm_s16le`/`pcm_f32le`/`wav`。Opus 使用 FFmpeg 原生 LGPL 解码器，**未**引入 libopus 等外部库。网络、设备、文档、zlib/bzlib/lzma/iconv 均禁用。
- 过滤器中除 `aresample` 外的条目为 configure 为 ffmpeg CLI 自动选择的必要默认项；没有任何视频编解码器/硬件加速/bitstream filter。

### 3.3 产物

| 文件（`D:\toolchains\ffmpeg-sidecar\`） | 大小（字节） | SHA-256 |
| --- | ---: | --- |
| `bin\ffmpeg.exe` | 2,935,296 | `88fae6abc7d4fe1d71b7c263ccc2bfadcdc2c9ba2b0ec2cb0a6f3c26d52d52ee` |
| `bin\ffprobe.exe` | 2,712,064 | `263767a37bed72b1706fd6f74eeae5c0919374d116342c96335ec81e8f826a1d` |

- PE 导入（`objdump -p`）：`ffmpeg.exe` 与 `ffprobe.exe` 均仅 `bcrypt.dll`、`KERNEL32.dll`、`msvcrt.dll`、`SHELL32.dll`；无 `libwinpthread`/`libgcc`/`libstdc++`/`avcodec` 等 DLL 依赖，单文件自包含。
- 确定性：链接加 `-Wl,--no-insert-timestamp`，并设 `SOURCE_DATE_EPOCH=0`（GNU strip 未设该变量时会把当前时间写入 PE 头，已实测；`-p` 可保留输入时间戳）；反复 relink 与 relink helper 重建均得到相同 SHA-256（见 §4/§5）。
- `ffprobe.exe` 用于后续 T2 探测（codec/sample_rate/channels/duration/format）；是否随产品分发由 S2-01 打包阶段决定（见 §7）。

## 4. 构建步骤、可复现性与耗时

仓库新增脚本：[scripts/build-ffmpeg-sidecar.ps1](../../scripts/build-ffmpeg-sidecar.ps1)（ASCII-only，PS 5.1 语法校验 0 错误）。

```powershell
# 干净机器首次（下载并安装固定 MSYS2 base 与 pacman 包；再构建）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-ffmpeg-sidecar.ps1 -BootstrapMsys
# 已有 MSYS2（本机实际使用的常规执行方式）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-ffmpeg-sidecar.ps1
# 从零重建（删除并重新解压源码树后 configure/make）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-ffmpeg-sidecar.ps1 -Force
```

脚本流程：读取/校验 `D:\toolchains\downloads` 中的 FFmpeg tarball（sha256 固定；不符则重下一次再失败）→ 下载/导入 GPG 密钥并校验签名 → 解压到 `compliance\source\ffmpeg-9.1` → configure（记录 configure.args.txt/configure.log）→ `make -j12` → 删除 `ffmpeg.exe/ffprobe.exe/ffmpeg_g.exe/ffprobe_g.exe` 后 `make V=1 ffmpeg.exe ffprobe.exe` 以捕获精确 gcc 链接与 strip 命令 → `make install` 到 `build\install` → 复制二进制到 `bin\`（并保留 `ffmpeg_g.exe/ffprobe_g.exe`）→ 复制许可证/静态库/头文件/配置/源码包、生成 `compliance\README.md`、`manifest.json`、`SHA256SUMS.txt` → 内省二进制（version/decoders/muxers/protocols/PE 导入/工具版本）并作断言（禁用 GPL 等三项、APE/Opus 解码器、格式、无第三方 DLL）。

本轮实际执行记录与耗时：

- MSYS2 引导：本轮先以等价命令手动完成（下载固定 tar → 解压 → `pacman-key --init/populate` → `pacman -Sy` → 安装上述包）。脚本内 `-BootstrapMsys` 分支实现了同一流程，但**本轮未从零重跑该分支**（见 §8 限制）。
- 最终干净全量构建（`-Force`，`gcc 16.2`/`-j12`）：脚本退出 0，**墙钟 182.6 s**；其中 configure 约 111 s（日志 10:47:38→10:49:29）、make 约 53 s（→10:50:22），其余为解压/校验/relink/install/合规写入。之前一次同参数全量重建为 217 s（波动属正常）。
- 无 `-Force` 复跑（跳过 configure/make，仅校验、relink、install、合规刷新）：**11.1–11.3 s**，退出 0。
- relink helper 验证：删除源码树中 `ffmpeg.exe/ffprobe.exe/ffmpeg_g.exe/ffprobe_g.exe` 后执行 `bash compliance/relink/relink-ffmpeg.sh`，退出 0（日志 `compliance/config/relink-helper-test.log`），重新生成的源码树二进制 SHA-256 与 `bin\` 完全一致（`88fae6ab…` / `263767a3…`）。
- 构建中遇到的问题/处理（供复跑参考）：
  - `--disable-postproc` 与 libpostproc 在 FFmpeg 9.1 已不存在（源码无该目录/选项），删除该参数。
  - configure 的 muxer 组件名是 `pcm_s16le,pcm_f32le`（不是运行期 `-f` 名 `s16le,f32le`）；最初写错时 configure 未报错但只启用了 `wav`，已修正并验证 `-muxers` 列出 `f32le`/`s16le`/`wav`。
  - 调用 MSYS2 bash 执行 configure 时**不能**全局设 `MSYS2_ARG_CONV_EXCL=*`，否则 configure 传给原生 gcc 的 `/tmp/...` 不转换路径而编译测试失败（`gcc is unable to create an executable file`）；脚本未设置该变量。
  - `make V=1` 的链接目标是 `ffmpeg_g.exe`/`ffprobe_g.exe`，随后 `strip -o ffmpeg.exe ffmpeg_g.exe`；链接命令记录在 `compliance/relink/ffmpeg-link-command.txt`（2 行，2,174 B = 1,274 + 898 B + 两个换行；2026-12-28 修订：原文误写 2,122 B），strip 命令在 `ffmpeg-strip-command.txt`。
  - GNU strip 会写入当前时间戳，起初导致每次 relink 哈希变化；`-Wl,--no-insert-timestamp` 只保证 `_g.exe` 时间戳为 0，strip 输出还需 `SOURCE_DATE_EPOCH=0`（已在脚本与 relink helper 中设置）。修复后连续两次运行与 relink helper 重建哈希一致。
- 已知复现性边界：FFmpeg tarball、MSYS2 base 与下载的测试工具已固定哈希；**MSYS2 pacman 包为滚动仓库**，未来重建可能拿到更新的补丁版本（当前精确版本记录在 `compliance/config/toolchain-versions.txt`）；要严格 bit-for-bit 复现需归档这些包或固定 package 版本（未做）。`manifest.json`/`SHA256SUMS.txt` 含构建时间/日志，每次运行哈希会变；二进制本身稳定。**2026-12-28 修订（P3-2）**：测试夹具 Opus 编码脚本原先未加 `-fflags +bitexact`，Ogg muxer 的随机 stream serial 使夹具哈希每次重跑都变；现已在 `scripts/ffmpeg_sidecar_probe.py` 的输入前与输出前都加 `-fflags +bitexact`，两次 `-Force` 重跑（临时 TestDir `D:\s201-fix-tmp\probe-run`、`probe-run-2`，均 26/26）生成的 `synth_libopus_128k_48000.opus` 均为 **207,870 B / SHA-256 `aee0f758525e3bc48d554dcf009b2a4115bbbcc461fb186a72ba06e544f98a07`**（旧值 207,886 B / `7a4e2eba…` 是未加 `+bitexact` 的一次性结果）；`results.json` 仍含耗时/路径/生成的夹具哈希，因此其自身哈希不固定。

## 5. LGPL 合规材料（本地归档）

产物与全部合规材料位于 `D:\toolchains\ffmpeg-sidecar\`，**均未入库**；清单与说明见 `compliance\README.md`，校验清单见根 `SHA256SUMS.txt`（51 行，`sha256sum -c` 全部成功）。

| 路径 | 内容/大小 |
| --- | --- |
| `compliance\README.md` | 生成的合规说明：版本、configure、许可证、二进制哈希、链接方式、重链接步骤、材料清单 |
| `compliance\licenses\` | `LICENSE.md` 4,352 B；`COPYING.LGPLv2.1` 26,517 B；`COPYING.LGPLv3` 7,651 B；`COPYING.GPLv2` 18,092 B；`COPYING.GPLv3` 35,147 B（GPL 未启用，保留仅为源码树完整性） |
| `compliance\source\` | `ffmpeg-9.1.tar.xz`（官方源码包）、`.asc`、`ffmpeg-devel.asc`、`SOURCE.txt`（URL/哈希/指纹/许可证），以及 `ffmpeg-9.1\` 完整构建树：11,835 文件、168.4 MiB，含全部源码、`.o`、`.a`、`ffmpeg_g.exe`/`ffprobe_g.exe`、生成的 config；该目录合计约 180.4 MiB |
| `compliance\config\` | configure.args.txt / configure.log / build.log / relink.log / install.log / gpg-verify.log / relink-helper-test.log；config.h / config.asm / config_components.h / config_components.asm / config.mak / config.log；toolchain-versions.txt；ffmpeg-version/buildconf/license/decoders/encoders/demuxers/muxers/protocols/filters/formats/pe-imports、ffprobe-version/pe-imports（约 0.77 MiB） |
| `compliance\relink\libs\` | 安装的 6 个静态库：libavcodec.a 4,063,984 B、libavfilter.a 1,515,330 B、libavformat.a 3,204,228 B、libavutil.a 4,395,886 B、libswresample.a 620,692 B、libswscale.a 9,398,706 B（共 23,198,826 B；2026-12-28 修订：原数字各少 32 B，实测见 QA P3-1） |
| `compliance\relink\include\` | 安装的 FFmpeg 头文件（143 文件，约 1.28 MiB） |
| `compliance\relink\ffmpeg-link-command.txt` | `make V=1` 捕获的精确 gcc 链接命令 2 行（分别生成 ffmpeg_g.exe / ffprobe_g.exe；1,274 B 与 898 B） |
| `compliance\relink\ffmpeg-strip-command.txt` | `strip -o ffmpeg.exe ffmpeg_g.exe` 与 `strip -o ffprobe.exe ffprobe_g.exe` |
| `compliance\relink\relink-ffmpeg.sh` | 重链接脚本（在保留的构建树中 `make -j JOBS V=1 ffmpeg.exe ffprobe.exe`，默认 `SOURCE_DATE_EPOCH=0`；可传构建树路径/目标） |
| `compliance\relink\unstripped\` | `ffmpeg_g.exe` 13,935,875 B sha256 `c43505b1b1874a842be03706c2a238b84f95b59052156edb317f2044f29fa583`；`ffprobe_g.exe` 12,628,618 B sha256 `4b31664cef8cd86d72835ffb3b8e866f194683967da806f80c106fc1da8ad63e`；PE 时间戳为 0 |
| `manifest.json` / `SHA256SUMS.txt` | 机器可读清单（版本/configure/解码器/二进制哈希）与 51 项 SHA-256 |

- **静态链接与可重链接材料（01 §6.4）**：`ffmpeg.exe`/`ffprobe.exe` 静态链接 libavcodec/libavformat/libavutil/libavfilter/libswresample/libswscale 与 GCC 运行库。上述材料同时提供：完整源码+构建树（含对象文件与未 strip 的程序）、静态库、头文件、精确链接/strip 命令、relink 脚本、configure 参数与生成的配置；不是“仅书面要约”。重链接方式：修改 `compliance\source\ffmpeg-9.1` 源码后 `make`（或直接替换静态库）再运行 `bash compliance/relink/relink-ffmpeg.sh`；默认构建树内重新生成 `ffmpeg.exe`/`ffprobe.exe`（已实测）。`build\install` 为 `make install` 的 staging 前缀（bin/include/lib/share），也可作为重链接材料的一部分。
- **许可证文本与声明**：LGPLv2.1 文本、`LICENSE.md`、`ffmpeg -L` 输出均在材料中；configure 与二进制自报均为 LGPL v2.1+，无 GPL/nonfree/version3。未修改 FFmpeg 源码。无任何外部库需要额外声明（3rd-party 仅 FFmpeg 本身）。
- **与 S5 的关系**：本阶段只完成本地归档与可复跑生成；S5 发布前仍需把这些材料随发布物/固定页面实际对外提供（源码与可重链接材料、许可证与第三方声明、SBOM 条目、构建脚本与 config 的版本/hash），并做法律审核；当前**没有**对外发布动作，S5 门禁仍未关闭。
- 说明：以上是工程合规材料包，不构成法律意见；最终 LGPL 合规判断由项目所有者/法律顾问确认。

## 6. 合成样本、测试命令与结果

### 6.1 测试脚本与样本（全部在 D:，不入库；未触碰用户真实曲库/音乐文件）

- 脚本：[scripts/test-ffmpeg-sidecar.ps1](../../scripts/test-ffmpeg-sidecar.ps1)（PS 5.1，ASCII-only）+ [scripts/ffmpeg_sidecar_probe.py](../../scripts/ffmpeg_sidecar_probe.py)（Python 3.12 标准库，ASCII-only）。
- 命令：`powershell -NoProfile -ExecutionPolicy Bypass -File scripts\test-ffmpeg-sidecar.ps1 -Force`（本机直接使用已有 `D:\toolchains\monkeysaudio\MAC.exe` 与 `D:\toolchains\ffmpeg-dev\...\ffmpeg.exe`；`-BootstrapTestTools` 可从固定 URL/哈希安装这两个测试工具，本轮未从零重跑该分支）。结果 JSON：`D:\toolchains\ffmpeg-sidecar\tests\results.json`（47,202 B，sha256 `2844321a04fed994a38e468200b9bf06e02f5714bf78d67807739f5667261f27`；generated 2026-12-28T02:52:19Z）。**26/26 通过，wrapper exit 0。**
- 样本生成：两个 8.0 s 立体声 16-bit WAV 由 Python 确定性合成（左：180→1800 Hz 线性 chirp + 440/1320 Hz；右：330 Hz AM + 990/2200 Hz；每秒开头 4 ms 2500 Hz 窗函数脉冲标记；幅度 < 0.6，无削波）。Opus 用开发 FFmpeg 的 libopus 128k 编码；APE 用 Monkey's Audio 13.73 CLI 以 `-c2000`/`-c5000` 编码（均退出 0）。

| 样本（`tests\fixtures\`） | 生成方式/说明 | 字节数 | SHA-256 |
| --- | --- | ---: | --- |
| `synth_44100_stereo_8s.wav` | Python 合成；44.1 kHz/2ch/16-bit，352,800 帧；PCM data sha256 `797caf04dcaf286a3d1e9e1cb315e96edab93d6ba1e60242dae8561338bb6423` | 1,411,244 | `78dd7952bf3b770fbc644ec8675fc18f96fba29cad577012f0a980c188200756` |
| `synth_48000_stereo_8s.wav` | Python 合成；48 kHz/2ch/16-bit，384,000 帧；PCM data sha256 `5d13e0e6a7c2799253a11fe4f35bc01de72b882c2a1fc8819d11fd900b69f3e3` | 1,536,044 | `1ee28f2827fa10bbe8d5fc3b23deb50a7fc9f9ee9148537fec6cad3c7233a008` |
| `synth_libopus_128k_48000.opus` | 开发 FFmpeg：`-fflags +bitexact -i … -c:a libopus -b:a 128k -fflags +bitexact -f opus`（2026-12-28 修订后；两次 `-Force` 重跑一致） | 207,870 | `aee0f758525e3bc48d554dcf009b2a4115bbbcc461fb186a72ba06e544f98a07`（修订前未加 `+bitexact` 的旧值：207,886 B / `7a4e2eba…`） |
| `synth_monkey_c2000_44100.ape` | `MAC.exe <wav> <ape> -c2000`（exit 0，37.5 ms） | 361,336 | `30ab8ecd2370c2d9a73835b24b4a1f334e5add8bd689d79f23beeaeeabf902e4` |
| `synth_monkey_c5000_44100.ape` | `MAC.exe <wav> <ape> -c5000`（exit 0，94.2 ms） | 337,328 | `a9cfd8dd972f0f6bdbd56e253a5a9119f1e017033ebec5070013296f1ccca502` |
| `truncated_50pct.ape` | c2000 APE 的前 50% 字节 | 180,668 | `e6e6dfade5acfed23d642ee55cf7b067a60fb90c3d080f66b1db8453e6e58afd` |
| `garbage_not_audio.bin` | 非音频文本 | 3,648 | `e011c932433ef5de7e51bc772541379e457974d3da9c9b1b98cd6d3f5c609776` |
| `测试 path 路径\合成 sample.ape` | c2000 APE 副本，用于中文+空格路径测试 | 361,336 | 同 c2000 |

- 测试用 sidecar 命令模板（`<rate>` 由夹具决定）：
  `ffmpeg.exe -hide_banner -nostdin -v error -i <file> -map 0:a:0 -vn -sn -dn -f s16le -acodec pcm_s16le -ac 2 -ar <rate> pipe:1`
  输入 seek 为在 `-i` 前加 `-ss <sec>`；输出 seek 为在 `-i` 后加 `-ss`；f32 用 `-f f32le -acodec pcm_f32le`；WAV 用 `-f wav -acodec pcm_s16le -y <out>`；错误/截断对照另加 `-xerror`。

### 6.2 结果汇总（26/26）

| # | 测试 id | 退出码 | 关键实测 | 结果 |
| ---: | --- | ---: | --- | --- |
| 1 | `sidecar_version_policy` | 0 | `-version` 含 `--disable-gpl/--disable-nonfree/--disable-version3`，不含 `--enable-gpl/--enable-version3` | 通过 |
| 2 | `ape_c2000_full_s16le` | 0 | 352,800 帧/8.000 s，1,411,200 B，stderr 空，PCM sha256 `797caf04…` = 源 PCM，逐位一致；40.9 ms | 通过 |
| 3 | `ape_c5000_full_s16le` | 0 | 352,800 帧/8.000 s，逐位一致（同源 PCM 哈希）；111.5 ms | 通过 |
| 4 | `ape_c2000_full_f32le` | 0 | 352,800 帧，2,822,400 B；全有限；RMS 0.19990134 与 s16 一致；sha256 `63284d67…`；39.6 ms | 通过 |
| 5 | `ape_c2000_to_wav` | 0 | WAV 1,411,278 B（sha256 `1ada939c…`）：44,100 Hz、2ch、352,800 帧/8.000 s；data sha256 = 源 PCM；峰值 0.588745、RMS 0.199901、非零比例 0.99971 | 通过 |
| 6 | `ape_c2000_seek_input_ss_0.5` | 0 | `-ss 0.5` 位于 `-i` 前：330,750 帧/7.500 s；与源 PCM 切片逐位一致；sha256 `69167d23…` | 通过 |
| 7 | `ape_c2000_seek_input_ss_3.5` | 0 | 198,450 帧/4.500 s；逐位一致；sha256 `2d13b759…` | 通过 |
| 8 | `ape_c2000_seek_input_ss_7.5` | 0 | 22,050 帧/0.500 s；逐位一致；sha256 `66d4676e…` | 通过 |
| 9 | `ape_c2000_seek_output_ss_3.5` | 0 | `-ss` 位于 `-i` 后：198,450 帧/4.500 s，逐位一致（sha256 = `2d13b759…`） | 通过 |
| 10 | `ape_unicode_space_path_seek_3.5` | 0 | 中文+空格目录/文件名 + `-ss 3.5`：198,450 帧，逐位一致（sha256 = `2d13b759…`） | 通过 |
| 11 | `ape_c2000_seek_beyond_eof_9.0` | 0 | 8.0 s 文件 `-ss 9.0`：0 帧、0 字节、stderr 空（不是错误退出） | 通过 |
| 12 | `opus_full_s16le` | 0 | 384,000 帧/8.000 s，1,536,000 B，48 kHz/2ch；与源 PCM 相关系数 0.99994888；峰值 0.587067、RMS 0.199975、非零比例 0.999952；sha256 `12fdbc7f…`；34.4 ms | 通过 |
| 13 | `opus_to_wav` | 0 | WAV 1,536,078 B（sha256 `16993acc…`）：48,000 Hz、2ch、384,000 帧/8.000 s；data sha256 = 原始 s16le 解码（`12fdbc7f…`） | 通过 |
| 14 | `opus_seek_input_ss_0.5` | 0 | 360,000 帧/7.500 s；与连续解码切片**逐字节一致**（mean/max diff = 0）；sha256 `8e0543c5…` | 通过 |
| 15 | `opus_seek_input_ss_3.5` | 0 | 216,000 帧/4.500 s；逐字节一致；sha256 `1c26909b…` | 通过 |
| 16 | `opus_seek_input_ss_7.5` | 0 | 24,000 帧/0.500 s；逐字节一致；sha256 `7e45973f…` | 通过 |
| 17 | `opus_seek_output_ss_3.5` | 0 | 216,000 帧/4.500 s；逐字节一致（sha256 = `1c26909b…`） | 通过 |
| 18 | `opus_seek_beyond_eof_9.0` | 0 | 0 帧、0 字节、stderr 空 | 通过 |
| 19 | `ffprobe_ape` | 0 | format `ape`，duration 8.000000，size 361336，bit_rate 361336；stream codec `ape`，44100 Hz，2ch，stereo | 通过 |
| 20 | `ffprobe_opus` | 0 | format `ogg`，duration 8.006500（含 pre-skip/尾部 padding 的容器时长），size 207886，bit_rate 207717；stream codec `opus`，48000 Hz，2ch，stereo | 通过 |
| 21 | `error_missing_file` | 4294967294 | 不存在的输入：stderr `Error opening input: No such file or directory`；0 字节 stdout | 通过 |
| 22 | `error_garbage_input` | 3199971767 | 非音频文件：stderr `Invalid data found when processing input`；0 字节 | 通过 |
| 23 | `error_unsupported_format_wav` | 3199971767 | WAV 不在本 sidecar 格式范围：明确报错；0 字节 | 通过 |
| 24 | `error_truncated_ape_50pct` | **0** | stderr 有 `Error decoding frame`/`Decoding error`，但退出码为 0；仅输出 737,280 B = 184,320 帧（4.18 s），比完整 352,800 帧少 168,480 帧 | 通过（按“报错或短输出”判据） |
| 25 | `ape_c2000_full_s16le_xerror` | 0 | 加 `-xerror` 解码有效 APE：352,800 帧、逐位一致、stderr 空 | 通过 |
| 26 | `error_truncated_ape_50pct_xerror` | 3199971767 | 加 `-xerror` 的截断 APE：非零退出（仍先输出 184,320 帧），stderr 报解码错误 | 通过 |

- 耗时说明：`elapsed_ms` 为子进程启动到结束的墙钟时间（含 8 s 音频全解码）；仅作量级参考，不是性能基准，受机器负载影响。
- 退出码说明：错误场景的退出码按 32 位无符号显示；`4294967294` = `0xFFFFFFFE`（-2，ENOENT），`3199971767` = `0xBEBBB1B7`（`AVERROR_INVALIDDATA` = -1094995529）。**FFmpeg 不以固定 1 返回错误，Rust 侧不要按特定数值硬编码，只能按“非零”判失败并结合 stderr/帧数分类**（见 §7）。
- 关键发现：**截断/损坏流在默认参数下可能以退出码 0 结束并输出短 PCM**（stderr 有错误）；生产协议应加 `-xerror`，并同时校验输出帧数/期望时长，不把短输出当成功。

### 6.3 验收对照（阶段一）

| 要求 | 结果 | 证据 |
| --- | --- | --- |
| 固定版本并记录 | 完成 | FFmpeg 9.1 tarball sha256 `1a4d394a…`、GPG VALIDSIG；§3 |
| 禁用 GPL/nonfree/version3 | 完成 | configure 参数、`ffmpeg -version`、`ffmpeg -L`、configure.log 的 `License: LGPL version 2.1 or later`；测试 1 |
| 至少启用 APE 与 Opus 解码 | 完成 | `-decoders` 仅 ape/opus（另有 encoders pcm_s16le/pcm_f32le）；测试 2–18 |
| 独立进程、静态 sidecar | 完成 | 单文件静态 ffmpeg.exe；PE 导入仅系统 DLL；§3.3 |
| 静态 sidecar 同时收集可重链接材料 | 完成（本地） | 源码+对象+静态库+头文件+链接/strip 命令+relink 脚本+configure/config；relink helper 实测重建出相同哈希；§5 |
| 合成 APE/Opus 测试 | 完成 | 测试 2–20（26/26 通过） |
| `-ss` seek 验证 | 完成 | APE 3 个点、Opus 3 个点 + 输出 seek + 超出 EOF；均通过；测试 6–11、14–18 |
| 格式失败明确错误 | 完成（带注意） | 缺失/垃圾/WAV 均非零+stderr；截断 APE 需 `-xerror`/帧数校验；测试 21–26 |
| Symphonia T1 + sidecar T2 路由、真实播放、打包探测 | **未做（后续）** | 本轮不改 native/rust_core、apps/pc；见 §7/§8 |

## 7. S2-01 生产接入建议（供后续 Rust/打包实现）

以下为基于本轮实测的建议，不是已实现代码；**本轮未修改 `native/rust_core` 生产代码**。

1. **路由**：保持 T1 = Symphonia（现有 mp3/flac/wav 等）与 T2 = sidecar。T2 接受 APE 与 Ogg Opus；不要只按扩展名判定——先用 `ffprobe` 看 `codec_name`（`ape` / `opus`）与 `format_name`（`ape` / `ogg`）。当前最小构建只有 demuxer `ape,ogg` 与 decoder `ape,opus`：Ogg Vorbis、WAV、MP3、FLAC、Opus-in-MKA/WebM/MP4 等都不支持，会得到明确的 `Invalid data found` 或解码器缺失错误；保持错误明确，不要静默回退到系统 ffmpeg。
2. **探测**：`ffprobe.exe -v error -select_streams a:0 -show_entries stream=codec_name,sample_rate,channels,channel_layout,bit_rate,duration:format=duration,format_name -of json <path>`。校验退出码 0、只接受 codec `ape`/`opus`、sample_rate/channels 为正整数。注意 Opus 容器 `format.duration` 含 pre-skip/padding（实测 8.0065 s 而解码 PCM 恰为 8.000 s = 384,000 帧）；时长以解码帧数为准或按 codec 处理后使用。
3. **播放命令（推荐 f32 原生率输出）**：
   `ffmpeg.exe -hide_banner -nostdin -v error -xerror -i <path> -map 0:a:0 -vn -sn -dn -f f32le -acodec pcm_f32le -ac <channels> -ar <sample_rate> pipe:1`
   - 传探测到的源 `sample_rate`/`channels`，避免隐式重采样；与 01 §3.4 的“cpal 流按当前源采样率打开”一致。每帧字节 = 4 × channels；处置尾部不足一帧的字节为错误。
   - 需要 s16 时已验证 `-f s16le -acodec pcm_s16le` 同样可用；WAV 输出用于调试/离线验证。f32le 实测 8 s/44.1k/2ch = 2,822,400 B。
   - 加 `-xerror`：有效 APE 解码逐位不变（测试 25）；截断 APE 由退出码 0 变为非零（测试 26）。即使非零退出，管道中可能已有部分 PCM；错误时不要当作完整曲目播放，建议丢弃该次输出并向控制器上报可重试/损坏状态。
   - 另以“解码帧数 vs 期望帧数”做完整性检查（尤其是流式播放时进程仍存活但 stderr 已报错的情况）。
4. **seek**：推荐每次 seek/换曲重启 sidecar 进程并在 `-i` 前传 `-ss <秒>`（输入 seek）：实测 APE 在 0.5/3.5/7.5 s 与源 PCM 切片逐位一致；Opus 在同点与连续解码切片逐字节一致（FFmpeg Ogg Opus seek 的 pre-roll 已正确回退）。不要用 `-ss` 放在 `-i` 后做随机 seek（虽结果一致，但需从 0 解码丢弃，耗时长）。`-ss` 可传小数（如 `3.500`）。
   - 超出 EOF 的 seek（9.0 s 于 8.0 s 文件）：退出 0、0 字节、stderr 空；上层应把它归类为“到达结尾/空输出”，结合时长限制输入范围，不当作损坏。
5. **错误映射（建议稳定错误码；实测退出码不可硬编码）**：
   - 启动失败/找不到 sidecar → `SidecarUnavailable`（不要回退到 PATH 上的系统 ffmpeg）。
   - 非零退出且 stderr 含 `No such file or directory` → `FileNotFound`（实测退出码按 u32 为 4294967294）。
   - 非零退出且 stderr 含 `Invalid data found when processing input` → `UnsupportedOrCorruptFormat`（实测 3199971767；WAV/垃圾/不支持的容器同此）。
   - 非零退出且 stderr 含 `Error decoding frame`/`Decoding error`（尤其 `-xerror` 下）→ `DecodeFailed`/`TruncatedFile`。
   - 退出 0 但 stderr 非空或帧数少于期望 → `DecodeIncomplete`（别静默吞掉）。
   - 其他非零 → 通用 `SidecarFailed`，保留截断/脱敏后的 stderr 末尾（限制长度）。FFmpeg 的 stderr 含输入文件的完整路径与随机上下文地址；写日志/UI 前只保留文件名或项目内相对路径，避免泄漏目录。
6. **进程管理**：每曲/每次 seek 启一个子进程（`Command` 用 UTF-16 宽字符参数，Python 实测中文+空格路径可正常解码）；同时读取 stdout 与 stderr（stderr 另起线程/异步任务，避免长错误输出塞住管道）；`-nostdin` 已加；切歌/取消时 kill 并等待回收；避免并发多个 sidecar 读同一文件造成额外开销。Windows 上 Rust 读阻塞管道可考虑 `std::io::Read` 专用线程或异步运行时；本轮未做 Rust 实测。
7. **分发与路径**：产品包中把 `ffmpeg.exe`（2.9 MB）与可选的 `ffprobe.exe`（2.7 MB）放在应用安装目录固定子目录（如 `<install>\sidecar\`），从可执行文件相对路径解析，不走 PATH；启动/自检时核对版本与 SHA-256（可使用 `manifest.json` 中的值）。**绝不打包 `D:\toolchains\ffmpeg-dev` 的开发 FFmpeg（GPL）或 Monkey's Audio 工具**；它们只存在于开发机/测试脚本。CI/发布构建应复用 `scripts/build-ffmpeg-sidecar.ps1` 并归档合规材料。
8. **S5 合规随包**：由于 sidecar 为静态链接，发布时需随发布物/固定页面提供：FFmpeg 版本与 LGPL 许可证文本、本证据所列源码包与完整可重链接材料（静态库/对象、链接命令、relink 脚本、configure/config）、第三方声明与 SBOM 条目；不是仅“可联系获取”。实现打包/安装器时同步把这些材料（或其归档压缩包）纳入发布资产，并在安装包/关于页展示声明与获取入口。法律审核与最终对外发布不在本轮范围，S5 门禁仍开放。

## 8. 未验证、限制与剩余工作

- **未验证**：
  - Rust 侧 T1/T2 路由、播放/队列/EQ/cpal 输出接入、真实播放与 seek 听感；本轮只验证 sidecar 进程本身。
  - 真实音乐 APE/Opus 文件；用户真实曲库；>8 s 或大文件（含 2 GB/4 GB 边界）。
  - 旧版 APE 编码/容器（如 3.99 等旧版本）、其他压缩级别（仅 c2000/c5000）、APE 多声道/24-bit/高采样率；带 APEv2/ID3 标签或封面的 APE。
  - Opus 的 .mka/.webm/.mp4 容器、多声道/非 48 kHz 内容、其他编码器/码率；Ogg Vorbis（预期明确失败但未单列测试）。
  - Windows 10 及其他 Windows 版本、ARM64、非 x64；长稳/并发/取消/父进程提前关闭管道的处理；内存占用与实时流播放（本轮为一次性读到内存）。
  - CI 环境从零运行脚本（本证据为本机手动/脚本实跑）。
  - `build-ffmpeg-sidecar.ps1 -BootstrapMsys` 与 `test-ffmpeg-sidecar.ps1 -BootstrapTestTools` 的从零分支：代码已实现但本轮未从干净状态重跑（本机 MSYS2/测试工具用等价手动步骤准备好）。正式发布前建议在一台干净 Windows 环境实跑一次。
  - S5 对外发布（源码/合规材料托管、第三方声明、SBOM、法律审核）；本轮仅本地归档。
- **构建侧限制**：MSYS2 包为滚动版本（仅记录准确版本，未锁定 package 版本/归档）；二进制确定性仅在本机同一工具链下验证；`manifest.json`/`SHA256SUMS.txt` 含时间戳，重建后这两个文件哈希会变化；`ffmpeg -version` 的 configuration 对逗号列表加引号（与 configure.args.txt 等价但文本不同）。
- **格式/协议边界**：sidecar 是 T2 最小构建，不含 Symphonia 的常见格式（T1 继续负责）；不含网络协议、字幕/视频、滤镜（除 aresample 与自动选择默认项）、硬件加速；无 `-af` 高级处理（生产如需自行在 PCM 上处理）。
- **错误语义限制**：默认未加 `-xerror` 时截断 APE 退出码为 0（仅 stderr 与短输出）；建议生产必须加 `-xerror` 并校验帧数；FFmpeg stderr 文本非稳定 API，错误映射应保留“未知错误”兜底并在 FFmpeg 升级时回归（版本固定后风险可控）。
- **性能**：仅记录 8 s 夹具的子进程墙钟（APE c2000 全解码 40.9 ms、c5000 111.5 ms、Opus 34.4 ms；seek 18.9–42.2 ms；含进程启动），不是吞吐/延迟基准，也未测与 Rust 播控联动的起播延迟。
- **合规**：法律意见未出具；FFmpeg 9.1 的许可证文本/条款以官方发布为准；S5 必须完成公开分发与第三方声明。本材料包不包含 Android Media3 FFmpeg 扩展（S3-04 另做）。

## 9. 仓库改动清单与复跑命令

本轮仓库新增/修改（仅这些；未 commit/push；未改 `native/rust_core` 生产代码、`apps/pc`、`pc_core`、开发计划文档）：

- 新增 [scripts/build-ffmpeg-sidecar.ps1](../../scripts/build-ffmpeg-sidecar.ps1)（28,274 B，ASCII-only，PS 5.1）
- 新增 [scripts/test-ffmpeg-sidecar.ps1](../../scripts/test-ffmpeg-sidecar.ps1)（7,738 B，ASCII-only，PS 5.1）
- 新增 [scripts/ffmpeg_sidecar_probe.py](../../scripts/ffmpeg_sidecar_probe.py)（36,422 B，ASCII-only，仅标准库）
- 新增 `docs/evidence/2026-12-28-pc-s2-01-ffmpeg-sidecar.md`（本文件）
- 未入库的 D: 产物：`D:\toolchains\ffmpeg-sidecar\`（bin/compliance/build/tests/manifest.json/SHA256SUMS.txt）；`D:\toolchains\msys64`、`D:\toolchains\monkeysaudio`、`D:\toolchains\downloads` 中的相关缓存与测试工具仅供构建/测试。
- 工作树中其它并行任务（S2-03/S2-04/S2-05 等）的未提交改动不属于本轮，本文件不将其计入。

复跑：

```powershell
# 构建（已有 MSYS2；干净机器加 -BootstrapMsys；全量重建加 -Force）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-ffmpeg-sidecar.ps1
# 测试（-Force 重新生成夹具与结果；-BootstrapTestTools 可在缺失时重装测试工具）
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\test-ffmpeg-sidecar.ps1 -Force
```

产物校验：`D:\toolchains\ffmpeg-sidecar\SHA256SUMS.txt`（51 行；`sha256sum -c` 通过）；结果 JSON：`D:\toolchains\ffmpeg-sidecar\tests\results.json`；合规说明：`D:\toolchains\ffmpeg-sidecar\compliance\README.md`。

## 6. 2026-12-28 QA 修订勘误

> QA 报告 `docs/evidence/2026-12-28-pc-s2-01-qa.md` 未改；完整修复/证据见 `docs/evidence/2026-12-28-pc-s2-01-s2-04-fixes.md`。

- **P3-1**：`compliance/relink/ffmpeg-link-command.txt` 实测 **2,174 B**（两行 1,274 + 898 B 加两个换行；原文 2,122 B 有误，已在上文修正）；6 个静态库实测各比原文多 32 B（`libavcodec.a` 4,063,984、`libavfilter.a` 1,515,330、`libavformat.a` 3,204,228、`libavutil.a` 4,395,886、`libswresample.a` 620,692、`libswscale.a` 9,398,706），合计 **23,198,826 B**（原文 23,198,634 B）；已在上文修正。
- **P3-2**：`scripts/ffmpeg_sidecar_probe.py` 的 Opus 编码命令已加 `-fflags +bitexact`（输入前与输出前各一次）；用 `test-ffmpeg-sidecar.ps1 -TestDir D:\s201-fix-tmp\probe-run -Force` 与 `probe-run-2` 两次重跑均 **26/26 passed**，两次 `synth_libopus_128k_48000.opus` 均为 207,870 B / SHA-256 `aee0f758525e3bc48d554dcf009b2a4115bbbcc461fb186a72ba06e544f98a07`（旧值 207,886 B / `7a4e2eba…` 未加 `+bitexact`）。已在上文更新。
- **未重跑/未改**：本轮未重跑 `build-ffmpeg-sidecar.ps1`（D: 的 bin 哈希、manifest、SHA256SUMS、compliance 与 `tests/results.json` 均未改写；`tests/results.json` 仍是 2026-12-28 旧构建的 26/26 结果；新重跑结果只在 D: 临时目录，已清理注意事项见 fixes 证据）；`SHA256SUMS.txt` 51 行及二进制哈希不变。
