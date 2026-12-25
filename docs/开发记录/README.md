# personal-music 开发记录

> 本文件是随开发滚动更新的总台账；每次开发开始、关键节点与结束时更新。详细命令输出和日志索引放 [S0 证据索引](../evidence/S0.md)，不把日志原文堆进本文件。

| 字段 | 当前值 |
| --- | --- |
| 当前切片 | **S0 骨架与声音**（29.5–45 人日；按 45 人日上界管理） |
| 本轮开始 | 2026-12-25（Asia/Shanghai） |
| 统筹 | 主会话 `lead`（负责范围取舍、集成与最终判定） |
| 阶段状态 | **进行中；S0 未通过**（已有探针/骨架和可复核证据，未满足三条真实链路退出门） |
| 下一个决策点 | S0 退出门评审：三条真实链路 + 工具链可重建 |

## 1. 本轮范围判定（主会话）

用户要求按 v2.0 开发计划推进第一阶段（S0），并授权主会话根据上下文与进度决定完成程度。本轮的判定原则：

1. **不把未实测项写成通过**：S0 退出门仍以 [02-V1执行清单与验收.md](../开发计划/02-V1执行清单与验收.md) 的 S0 条款为准。
2. **优先打通真实链路**：先做可复现的 Windows 音频最小链路与 LAN 配对/Range 服务，再补 Android 工程与构建；不堆完整 UI。
3. **外部阻塞如实记录**：当前无管理员权限（无法安装 Visual Studio C++ 工具链）；adb 无连接设备（无法完成 Android 真机音频/后台验收）。这些是待解除条件，不是通过项。
4. **本轮交付边界**由实际结果回填；若 S0 不能整体关闭，则记录为部分完成并给出继续/缩范围/停止建议，不移动退出门。

## 2. 任务看板

状态口径：`待开始` / `进行中` / `已完成（有证据）` / `阻塞（外部条件）` / `未验证`。

| 任务 | 内容 | 状态 | 本阶段证据 / 阻塞 |
| --- | --- | --- | --- |
| S0-01 | 基线入库与 LICENSE | 部分完成（远端未验证） | 本地 commit `9c6e172`、tag `s0-baseline-2026-12-25`；265 文件、MIT LICENSE、docs/PRD 已 tracked；远端推送被认证/网络阻塞，不能算通过 |
| S0-02 | 工具链与版本 | 部分完成（关键缺口） | Flutter 3.50.4/Dart 3.14.4、Rust 1.101 GNU+rust-lld、JDK 17、Android SDK 36、adb 已落地 D 盘；无 MSVC/CMake，Windows 构建阻塞；无真机 |
| S0-03 | 仓库骨架与 CI | 部分完成（CI/Windows 未闭合） | Flutter Android 壳、`android_media` 插件、PC Windows 壳、共享契约已建立；app/pc/plugin analyze 0 issue；Android arm64 debug APK 构建成功（89.9MB，定稿 SHA-256 `2EA483…2EDB`，v2 debug 签名验证通过）；`.github/workflows/ci.yml` 已写，**未在远端执行**；Windows Flutter/FRB 仍未构建 |
| S0-04 | Windows 真实音频 | 探针通过；验收未通过 | Rust CLI：40 tests、fmt/clippy 通过；默认 WASAPI 端点混采播出；**30 分钟长稳完成**（1801s，exit 0，1,201 曲目起播，900 次重建 avg gap 7.71ms，0 流错误/0 解码失败/0 削波，CPU 约 0.94% 单核，WS 16.8–17.4MB）；无 Flutter UI/FRB/MSVC、无回环/人耳确认 |
| S0-05 | Android 真实音频 | 阻塞（设备） | Media3 `PlaybackService`（唯一播放真源、无 headless）与 MethodChannel 探针已构建进仅 arm64 debug APK；minSdk 26/target 36/compile 36；通知权限请求代码/权限声明/服务声明已核对；**adb 为空，真机安装/出声/通知/锁屏/后台/权限/重建全部未验证**，不通过 |
| S0-06 | 最小 LAN 流式与配对 | 服务端探针完成；端到端未验证 | `pc_core` + `pm_contract`：102 tests 全过（14+88），analyze 0 issue；真实 HTTP 回环验证 PIN 一次性/过期/锁定、Bearer 401、Range 206/416、日志脱敏；**无 Android 客户端、无 LAN 真机、无防火墙验证**，不通过 |
| S0-07 | 实测与重估 | 进行中（不校准周期估算） | 30 分钟长稳和 Android 构建已出结果；本轮为多角色并行，墙钟/角色投入不等同单人有效人日，不能据 1 次会话重算 S1–S5；待独立 QA 与所有者解锁条件后做正式 S0 评审 |

## 3. 角色分工与主会话判定

| 角色 | 职责 | 产出 | 主会话判定 |
| --- | --- | --- | --- |
| lead（主会话） | 统筹、范围取舍、集成、最终验收 | 本记录、基线决策、最终证据汇总 | 最终判定人 |
| plan-auditor | 复核 S0 范围、验收与诚实性风险 | 审计结论：当前 S0 不通过；本机无管理员、无连接真机，完整 S0 无法在本轮按原验收标准关闭；建议先基线+环境记录，探针必须标未验证 | 采纳。主会话判定 S0 未通过、不移动退出门；本轮继续做可复核的探针与骨架，但不得把探针写成 S0 通过 |
| env-planner | 规划无管理员/D 盘工具链方案 | 核实 Flutter 3.50.4/Dart 3.14.4、AGP 9.3.1/Gradle 9.5.0/Kotlin 2.4.20、JDK 17 足够；FRB 2.13.0 可用但本轮不接；MSVC 只阻塞 Windows/FRB；建议缓存落 D 盘 | 采纳版本/缓存/不安装 NDK 的结论；未采纳“停在基线”的保守建议，改为可复核探针（仍不改变 S0 不通过） |
| dart-dev | 实现 LAN 配对与 Range 服务 | `pm_contract` + `pc_core`，102 tests 通过、2 份 README；未接真机 | 主会话独立复测 analyze 0 issue、102 tests 通过，验收服务端探针 |
| rust-audio-dev | 实现 Rust 音频探针与夹具 | `pm-audio`、9 个合成夹具、40 tests、16 份证据日志；明确 GNU/MSVC 与未验证边界 | 主会话独立复测 40 tests、fmt/clippy；真实出声日志可复核，仅按探针验收 |
| android-dev | 搭建 Android Media3 骨架并尝试构建 | app/plugin/PC 壳、Media3 服务、权限/通知探针、arm64 debug APK（89,887,392B；SHA-256 `2EA483312E6F8780EDBB05C6399673616500BE3AF891E41F9D374BE85FF12EDB`）；6 次构建尝试、最终 exit 0；未在真机运行 | 主会话独立复核 aapt2/apksigner（min 26/target 36/compile 36、仅 arm64、服务声明、debug 签名通过）与 Flutter analyze/test 后，判定**构建骨架可接受；真机验收未通过** |

## 4. 工作日志

### 2026-12-25 · 第 1 次开发

- 阅读 v2.0 计划（README、01 总纲、02 执行清单与验收）和 PRD 索引。
- 确认 S0 退出门要求 Windows 真实出声、Android 本地播放/后台、最小 LAN 流式三条链路均有可复现记录。
- 环境快照：Windows 11 x64，当前非管理员；git 2.54.0、Node 24.15.0 可用；Flutter/Dart/Rust/MSVC/JDK/CMake/Android SDK/FFmpeg 未装；adb 37.0.1 可用但无连接设备；C/D/E/F 可用约 23.2/77.8/16.3/72.9 GB。
- 启动 `plan-auditor` 与 `env-planner` 两个角色；选择 Flutter 3.50.4（Dart 3.14.4）与便携工具链落在 D 盘，避免占用紧张的 E 盘。
- 创建开发记录、证据索引、README 与 LICENSE；开始 S0-01/S0-02。
- S0-01 本地基线完成：`git add -A` 后 265 个文件，排除 `PRD/qa/node_modules`，未发现 >5MB 文件或密钥标记；提交 `9c6e172`，打附注标签 `s0-baseline-2026-12-25`。
- 远端推送未完成：git 经 gh-proxy.com 镜像可读，但该主机无保存凭据；直连 github.com:443 不通；已保存的 github.com 凭据不能在不可信代理上复用。为避免把凭据交给第三方，停止推送，记为远端未验证。
- 工具链落地 D 盘：Flutter 3.50.4、Dart 3.14.4、Rust 1.101 GNU（rust-lld 链接实测可用）、JDK 17.0.21.1、Android SDK 36；接受全部 SDK licenses。`flutter doctor` 仅 Flutter ✓；Visual Studio/CMake 缺失，Android licenses 已消除该项告警；网络检查 maven.google.com/github 超时。详见[环境快照](../evidence/2026-12-25-environment.md)。
- `plan-auditor` 审计回收：硬门槛为 3 条真实链路（PC 真实出声、Android 真机后台、LAN 真机流式）和可重建工具链；无管理员/无真机是外部阻塞；要求不把单测、环回、编译通过或原型 QA 当作 S0 通过。主会话采纳，S0 结论暂定**未通过**。
- `env-planner` 回收：核实 Flutter 3.50.4 当前 stable、模板 AGP 9.3.1/Gradle 9.5.0/Kotlin 2.4.20、JDK 17 足够、FRB 2.13.0 可用；建议 Gradle/Pub/Rust 缓存放 D 盘；NDK/Android Rust targets 未装且 S0 不要求。
- `dart-dev` 完成：`pm_contract` 14 tests、`pc_core` 88 tests；包括 PIN 一次性/过期/5 次锁定 429、Bearer 401、Range 200/206/416、413 限读、日志脱敏、并发配对；主会话独立复测 analyze 0 issue、102/102 通过。仅服务端回环，未验证手机/LAN。
- `rust-audio-dev` 完成：`pm-audio` 解码 9 个合成夹具（WAV/FLAC/MP3，44.1/48/96k）；真实默认端点 `扬声器 (USBAudio2.0)` 2ch/f32/WASAPI shared；`--scripted` 4 首混采样率 exit 0、3 次重建 gap 5.969/6.955/5.704ms；pause/seek/resume、i16、削波、列表循环、坏文件退出码均有日志；40 tests + fmt/clippy 通过。主会话随后启动 30 分钟 `--loop --seconds 1800` 长稳。
- `android-dev` 完成：app/plugin/PC 壳、Media3 `PlaybackService` 与探针、权限/通知请求代码；最终 `flutter build apk --debug --target-platform android-arm64` 在 6 次尝试后 exit 0（Gradle 48.4s，增量 5.3s 复核）。中间修复：AGP 非 ASCII 路径开关、MediaController listener 类型错误；后几次慢下载经 D 盘缓存/镜像与 arm64-only 绕过后成功。无 NDK 源码依赖但 Flutter 自动安装 NDK 28.2.13676358；无真机。
- 主会话独立复核 Android：aapt2 确认包名/版本/minSdk 26/targetSdk 36/compileSdk 36、权限集合、PlaybackService `exported=true`+foregroundServiceType 0x2+MediaSessionService filter、仅 arm64；apksigner 验证 debug v2 签名；Flutter analyze/test（app/plugin/PC）通过；Kotlin 8 tests 由已有 XML 证实（主会话重跑命令超时，未当作独立重跑）。
- 30 分钟音频长稳完成：`pm-audio` 以 `--loop --seconds 1800 --gain 0.01` 播放 4 首混采样率合成夹具 1801s，summary `exit_code=0`/`seconds_limit`，1,201 曲目起播、900 次重建（avg gap 7.710ms，max 114.342ms）、300 次同格式复用、`stream_errors=0`/`decode_failures=0`/`clipped=0`；CPU 16.75s/1786.9s，Working Set 16.8–17.4MB。见证据文档。
- 主会话独立运行 Dart 服务真实 HTTP 冒烟：401 错 PIN/无 token、201 配对（43 字符 token）、PIN 重用 401、Range 206 字节精确、越界 Range 416、全量 200、日志 9 行且无 PIN/token/Bearer/临时路径；写 [Dart 复核证据](../evidence/2026-12-25-dart-lead-verification.md)。
- 主会话独立运行 Flutter：`plugins/android_media` analyze 0 issue + 3 tests、`apps/app` analyze 0 issue + 1 widget test、`apps/pc` analyze 0 issue；`adb devices -l` 仍为空。
- 启动独立 `qa-reviewer` 复核全文/代码/证据/CI（只读）；其结论待回填后由主会话最终判定。

## 5. 决策日志

| 日期 | 决策 | 理由 | 可逆性 |
| --- | --- | --- | --- |
| 2026-12-25 | 采用 v2.0 默认 MIT，版权人暂写 `a845742985` | 计划 S0-01 默认值；发布前可由所有者改一次 | 可逆 |
| 2026-12-25 | 工具链安装到 `D:\toolchains`，不占 E 盘 | E 盘仅约 16 GB；用户偏好安装到 D 盘 | 可逆 |
| 2026-12-25 | 本轮在 S0 未通过结论下，继续产出**可复核探针**（Rust 音频 CLI、Dart LAN 服务、Android 服务骨架）；不改变 V1 范围、不宣称 S0 通过 | 用户明确授权主会话决定第一阶段完成程度，且探针能产出真实可行性证据；MSVC/真机条件仍待解除 | 可逆 |
| 2026-12-25 | Rust 探针使用 GNU 目标 + 自带 rust-lld，不等待 MSVC | 当前无管理员，S0 需要真实链路证据；仅限探针，正式 Windows 构建仍需 MSVC/CMake | 可逆 |
| 2026-12-25 | 开发用旧版 FFmpeg 仅用于合成夹具 | S0 需要 MP3/FLAC 解码样本；不把它作为产品 sidecar 或打包依赖（sidecar 在 S2 重新构建） | 可逆 |
| 2026-12-25 | 不通过第三方代理推送 GitHub 凭据 | 直连 GitHub 不通；向 gh-proxy 转发已存 token 会泄露凭据；保留本地基线并记录阻塞 | 待所有者处理认证后推送 |

## 6. 证据与未验证项

- 证据索引：[docs/evidence/S0.md](../evidence/S0.md)。
- 当前未验证：端到端 Windows 真实音频（MSVC/Flutter）、Android 真机播放/后台、LAN 手机端流式、Windows 防火墙、CI 远端运行、远端基线推送。
- 已复现的证据：本地基线提交/标签；工具链版本与 Rust rust-lld 链接；Flutter doctor；Dart 102 tests + 主会话 HTTP 冒烟；Rust 40 tests、fmt/clippy、真实 WASAPI 输出与 30 分钟长稳；Android app/plugin/PC analyze/test、Kotlin 8 tests XML、arm64 APK 元数据与 debug 签名；见 docs/evidence。
- 未验证：MSVC Windows Flutter+FRB 集成、回环/人耳听音、Android 真机所有项、LAN 手机端/流式、防火墙、远端 CI、远端基线推送。
- 未决风险：Android 局域网明文与“只放开用户私网”之间的实现冲突已记入[技术决策-S0.md](技术决策-S0.md)，S3 前需所有者裁决。

## 7. 下一步

1. 收回并处理独立 QA 的 P0/P1/P2，更新开发记录与证据；由主会话完成最终判定（仍为 S0 未通过）。
2. 提交并本地校验干净副本构建（验证 gradle wrapper 在无 ignored 文件时可再生）；远端推送待所有者处理认证/网络。
3. 由所有者解除：MSVC/CMake 安装、GitHub 推送认证、Android 真机 USB 调试、防火墙放行；并裁决 Android 局域网明文方案。
4. 下一次开发：Windows Flutter+FRB 最小接线与真实试听、Android LAN 客户端 + 真机全链路、CI 远端实跑，然后重评审 S0 退出门。

## 8. 版本记录

| 时间 | 版本 | 变更 |
| --- | --- | --- |
| 2026-12-25 | v0.1 | 建账；记录本轮范围、任务看板、角色与初始环境 |
| 2026-12-25 | v0.2 | 基线提交/标签；Dart/Rust 探针完成并复测；Android 骨架与构建中；补角色日志、未决风险与下一步 |
| 2026-12-25 | v0.3 | Android arm64 APK 构建成功并经主会话复核；30 分钟音频长稳完成；独立 QA 启动 |
