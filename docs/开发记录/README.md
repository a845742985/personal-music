# personal-music 开发记录

> 本文件随开发滚动更新；本次记录覆盖 2026-12-25 首轮 S0 开发。命令/日志索引放 [S0 证据](../evidence/S0.md)，细节文档放 `docs/evidence/`，不把完整日志堆入本文件。

| 字段 | 当前值 |
| --- | --- |
| 当前切片 | **PC-first P1（S1 PC 日常核心，PC1/PC3–PC8）**；原始 S0 仍未通过 |
| 本轮开发 | 2026-12-25（Asia/Shanghai）09:34 起首轮；后续 PC-first 轮 12:17–17:45 左右（多角色） |
| 统筹/判定 | 主会话 `lead`（用户授权决定第一阶段做到什么程度） |
| 本轮状态 | **PC-first P0 通过（带限制）；S1-01 完成；S1-02、S1-03、S1-04 功能通过（带范围限制）**；S1/P1 未完成；原始 S0 未通过 |
| 下一个决策点 | 继续 S1-05..S1-07；S1 退出点再按真实 100+ 曲库使用 1 天/所有者决定是否继续 |
| 当前工作流（2026-12-25 后续） | **PC-first**：所有者指示 App 测试延后，先完成 PC 端开发；见 §9 与 [PC 优先开发计划](PC优先开发计划.md) |
| 当前待办 | **P1（S1）进行中**：S1-01、S1-02、S1-03、S1-04 完成（带限制，见 §11–§14）；下一步 **S1-05 歌单与并发/412/队列存歌单**；随后 S1-06/07 |

## 1. 本轮范围判定（主会话）

用户要求按 [v2.0 开发计划](../开发计划/README.md) 推进第一阶段（S0），并授权主会话根据上下文与进度决定做到什么程度。主会话的判定：

1. **S0 退出门不移动**：仍以 [02-V1执行清单与验收.md](../开发计划/02-V1执行清单与验收.md) 为准；三条真实链路（Windows 真实音频+Flutter/FRB、Android 真机后台、LAN 手机端流式）与可重建工具链有任何一项未达，就不能说 S0 通过。
2. **在阻塞下优先产出可复核的可行性证据**：本轮完成 Dart LAN 服务端探针、Rust 真实 WASAPI 探针（含 30 分钟长稳）、Android Flutter/Media3 骨架与 arm64 debug APK 构建、独立 QA 复核与修复；不把只验证了一半的链当作完成。
3. **外部阻塞如实记录**：本机无管理员，不能安装 Visual Studio MSVC/CMake；adb 无真机（无安装/播放/通知/后台验收）；GitHub 直连不通且不向第三方代理交出已存凭据；Android 局域网明文方案与 v2.0“只放开用户私网”的存在实现冲突，待所有者裁决。
4. **本轮交付层级**：可诚实宣称“本地基线已冻结、工具链/探针/Android 构建骨架有实测证据、已完成独立 QA 并修复 3 个 P1”；**不宣称**“S0 完成/Windows Flutter 可播/Android 真机可播/LAN 已打通/CI 已通过”。

## 2. 任务看板

状态口径：`已完成（有证据）` / `部分完成` / `阻塞（外部条件）` / `未验证` / `进行中`。

| 任务 | 内容 | 状态 | 本阶段结果 / 阻塞 |
| --- | --- | --- | --- |
| S0-01 | 基线入库与 LICENSE | 部分完成（远端未验证） | 本地 commit `9c6e172`（265 文件、docs/PRD 入库、MIT LICENSE、标签 `s0-baseline-2026-12-25`）；远端推送因认证/网络阻塞未完成，不能算通过 |
| S0-02 | 工具链与版本 | 本机 PC 工具链已解除阻塞；无真机 | Flutter 3.50.4 / Dart 3.14.4 / JDK 17.0.21.1 / Android SDK 36 / NDK 28.2 已落 D 盘；**2026-12-25 后续**经 UAC 安装 VS Build Tools 2022 17.14.47（MSVC 14.44.35207、CMake 3.31.6、Ninja 1.12.1），`flutter doctor -v` Windows 项绿色；Rust 默认切换 MSVC（40 tests 通过），旧 GNU 工具链卸载；无 Android 真机 |
| S0-03 | 仓库骨架与 CI | 部分完成（PC 探针可构建；CI 未远端执行） | Dart 契约/服务、Rust CLI、Flutter Android/PC 壳、`android_media` 插件、CI YAML 已建立；Android 构建/测试通过；**2026-12-25 后续** Windows + FRB 2.13 + 真实音频探针 UI 已本地构建/集成测试通过；Windows CI job 已更新为 Rust + FRB 构建和测试，但仍**未在远端执行** |
| S0-04 | Windows 真实音频 | **PC-first 关闭（带限制）**；原始三项链路 S0 仍未通过 | Rust CLI 历史 30 分钟（1,801 s、0 流错误等）。2026-12-25 后续：MSVC + FRB 2.13 + 线程化 `AudioEngine` + Flutter 探针 UI；e2e 集成测试通过（加载/播放/暂停/seek/下一首/停止）；4 个真实录音内容 44.1→48→96→44.1 序列 16 s，6 次重建 gap 6.54–8.88 ms，0 流错误；新引擎 30 分钟长稳 1,800.1 s、1,197 次起播、897 次重建（avg 7.583 ms，max 50.994 ms）、0 流错误、CPU≈0.995% 单核、WS 15.8–20.0 MB。**限制**：30 分钟用合成夹具+0.01 增益；真实 96k 是 48k 系统音频离线重采样；物理可闻/回环/人耳未独立确认；仅默认 USB 端点 |
| S0-05 | Android 真机音频 | 阻塞（设备） | Media3 `PlaybackService`（唯一真源、无 headless）与 MethodChannel 探针、controller allowlist、通知权限状态/清理已实现；arm64 debug APK 构建/签名/16KB 对齐验证通过；Kotlin 12 tests；**adb 为空，所有真机行为未验证** |
| S0-06 | 最小 LAN 配对与流式 | 服务端探针完成；端到端未验证 | Dart **106 tests（14+92）**通过；真实 CLI HTTP 冒烟通过（PIN 一次性/TTL/锁定、Bearer 401、Range 206/416、错路径 404、删除文件 JSON 404 且无路径/栈泄漏、日志脱敏）；HEAD 句柄泄漏修复并补 3 个测试；**无 Android 客户端/无 LAN 真机/无防火墙验证** |
| S0-07 | 实测与重估 | 部分完成（不校准周期估算） | 角色投入/墙钟/测试/阻塞已记录；缺少单人有效工时数据，S0 未关闭，不能据多人并行会话重算 S1–S5 人日/日历；见 §5 与 [技术决策](技术决策-S0.md) |
| S1-01 | PC 曲库扫描与身份 | **已完成（带素材/身份限制）** | Rust lofty 元数据/封面 + FRB（46 Rust tests）；drift 2.31.0 pc_core 曲库（`library_roots`/`tracks`/`scan_runs`，117 tests 含 S0 92 + 新增 25）；`LibraryStore` 手动添加/重扫、稳定 UUID（按 root+relative_path）、缺失保留/重现、嵌套根拒绝、封面内容寻址；Flutter `LibraryPage` 真实 UI + FRB adapter；`sqlite3_flutter_libs 0.5.42` 打包 DLL；Windows 集成 6 项通过，120 文件扫描（added=120、errors=1、80 封面；重扫 unchanged=120 ID 稳定；缺失/恢复；嵌套拒绝）。**限制**：素材为 4 段 Windows 系统音频派生 120 文件（非用户真实曲库）；身份非 FileID，改名/移动/大小写会产生新 ID；无 watcher/排序/搜索/队列/播放接入（后续 S1） |
| S1-02 | 所有歌曲/排序/定位/改序/专辑 | **功能通过（带范围限制）** | 起点 `3ede74c`；pc_core schema v2（manual_rank/sort_*/search_text/library_state；v1→v2 迁移；36 新测试，总 153 全绿）；7 种排序 + 方向、拼音/自然数字键、LIKE 搜索、HMAC 键集分页、locateTrack、手动顺序 revision/合并/冲突、listAlbums、findTrackByFilePath；Flutter `HomeShell`（侧栏+共享专辑/歌曲页，唯一选中）、`AllSongsPage`（搜索/分页/加载更早/当前吸顶条+高亮+定位+跟随暂停/编辑顺序草稿保存取消离场 Esc/冲突 412 流程）、基本专辑网格、排序偏好 JSON、真实音频行播放/当前曲解析；Flutter 集成 11 项全部通过（新增 5 项，最终运行 2m13s）；120 文件真实录音派生库查询 4 页无重复/自然顺序/搜索 60/定位 anchor 14。**限制**：UI 行为用 30 首假元数据 + 3 首真实夹具；120 真实文件仅 pc_core 查询层；当前播单是临时单曲（S1-03 队列）；专辑入口=按专辑名搜索（非精确过滤）；搜索无 FTS/拼音；游标跨 store 失效；改序全量加载；未做失败注入；侧栏未实现最近/收藏/歌单/设置；真实用户曲库与 3k 性能未验 |
| S1-03 | 队列/四模式/持久化/基础播放页 | **功能通过（带范围限制）** | 起点 `d29936c`；pm_domain 新纯 Dart 包（QueueStateMachine：顺序/列表循环/单曲循环/随机、随机历史、手动首尾、队列编辑、不可用跳过/说明；111 tests）；pc_core schema v3 `playback_state`（queue_json/current_index/position_ms/play_mode/volume；v1→v3/v2→v3 迁移；15 新测试，总 168）；Rust 运行时增益 `audioSetGain` + 快照 `gain`（4 新测试，总 50）+ FRB 生成；Flutter `PlaybackController`（200ms 轮询自然结束/不可用跳过、启动全库手动顺序队列、串行持久化、重启恢复暂停态/进度/模式/音量）、`PlayerBar`（单一模式按钮+四选一菜单/空单曲说明/Esc 回焦、上下曲/播放暂停/进度/音量/静音/队列入口）、`QueuePanel`（上移下移/拖拽/移除/清空保留当前/≤1 与空禁清空；存为歌单 S1-05 前禁用）、基础 `NowPlayingPage`（单模式按钮/transport/进度/音量；无心形＋号歌词）；Flutter 集成 22 通过（3m27s）+1 opt-in soak；QA 复核发现自动结束/手动命令竞态（已修+回归）与初始化/孤立进度/保存失败提示问题（已修）；真实静音 WAV 引擎测试（自然切歌、暂停恢复、上下曲、音量、重启暂停态恢复并按保存进度续播）；30 分钟 repeatAll soak（结果见证据）。**限制**：存为歌单为禁用占位（S1-05）；无独立加入队列/插入入口，点行按全库手动顺序重建队列；随机历史仅内存、不持久化；切歌依赖 200ms 轮询、无预取/gapless；UI 测试用合成静音 WAV/假后端，非用户曲库；静音增益未听觉验证；未做失败注入/3k 性能/拖拽自动化；侧栏仍无最近/收藏/歌单/设置 |
| S1-04 | 输出设备（PC1） | **功能通过（带范围限制）** | 起点 `a79f80e`；Rust COM `IMMDeviceEnumerator`/`IMMNotificationClient` 活动 eRender 端点（id `wasapi:<raw>`、name、adapter、container、isDefault、error）与 MTA 监听（回调只递增 revision）；`pm-audio outputs`/`output-watch`；FRB `audioOutputSnapshot`（61 Rust tests，+11）；Dart `OutputSelection`/`OutputSnapshot`/`output_device.dart`、`library_view.json` 输出偏好合并（follow 不存 ID；显式 ID+名称+容器）；`PlaybackController` follow 默认变化自动切换保留进度、无默认暂停不自动恢复、显式切换 busy/禁用/失败回滚、掉线暂停不 fallback/提示、同 ID 回插仅恢复绑定、同名不同 ID 不绑定、启动不可用不建流、改选清除不可用但不自动播放；新增设置页“播放与音效→输出设备”（弹窗选项/默认后缀/不可用首项/role=alert/焦点/Esc）；`main.dart` 注入 `FrbOutputMonitor`。测试：Flutter 单元 5；Windows 集成新增 10 假输出（含 QA P1/P2 回归）+ 1 真实显式切换 + 1 opt-in 真实默认切换；完整集成 **33 passed + 2 skipped**（最终完整集成通过）；真实 COM 6 端点、6/6 与 cpal 对齐、监听器 `listenerActive=true`、真实默认切换 revision 0→1→2 且引擎跟随/恢复、真实显式切到 HECATE GM500/回 follow；QA 复核 `qa-s104`（见证据）。**限制**：真实物理 USB/HDMI 掉线/回插、真实同名多端点、真实失败注入、启动真实不可用、EQ 共享输出（S2-02 未实现）未验证；掉线逻辑用假监控覆盖；Dart 仍 250ms 轮询（COM 回调只递增 revision）；真实默认切换为 opt-in，借助未公开 IPolicyConfig helper 并恢复默认；设置页是唯一消费方（探针未联动）；语义无 aria-busy/radio role，未做读屏全量审计；窄窗口沿用限制 |

## 3. 角色分工与主会话判定

| 角色 | 职责与产出 | 主会话判定 |
| --- | --- | --- |
| `lead`（主会话） | 范围取舍、基线/文档、集成、独立复测、安全与文档修复、最终判定 | 最终判定人；对未验证项不背书 |
| `plan-auditor` | S0 范围/退出门/诚实性审计；结论：当前 S0 不通过，无管理员/无真机为硬阻塞，探针不得当作通过 | 采纳结论；仅将探针/骨架作为阶段交付，S0 仍不通过 |
| `env-planner` | 复核版本、工具链缺口、D 盘缓存/NDK/FRB 信息 | 采纳工具链/缓存事实；未采纳“只停在基线”的保守建议，改做可复核探针 |
| `dart-dev` | 实现 `packages/pm_contract` + `services/pc_core`（初版 102 tests、README） | 主会话独立复测通过；其 P1 异步异常泄漏由 lead 修复并补测 |
| `rust-audio-dev` | 实现 `native/rust_core` 音频探针、9 个合成夹具、15 份证据日志及 README（含限制） | 主会话复测 40 tests/fmt/clippy、跑 30 分钟长稳并追加格式化后复核日志（共 16 份）；判定仅探针通过，不是 S0-04 验收 |
| `android-dev` | 搭建 Flutter Android/PC 壳、`android_media` 插件、APK 构建与首次文档 | 主会话复核构建/APK；其 controller 无限制/通知状态等由 QA 发现后 lead 修复并重建 |
| `qa-reviewer` | 只读独立复核全部代码、证据、CI；首轮 0 P0、3 P1、14 P2，确认 S0 未通过、诚实性可接受；聚焦复评确认 3 个 P1 关闭、无新 P0/P1，新发现 HEAD 残留句柄 P2 | 3 个 P1 已修复复测；HEAD P2 已修复并补 3 个测试（Dart 106 tests）；其余 P2 分拣：关键项已修或登记为探针已知限制；复核结论已纳入本记录 |

## 4. 工作日志（2026-12-25）

- 启动/基线：读 v2.0 计划；记录初始环境；建 README/LICENSE/开发记录/证据索引；`git add -A` 265 文件、密钥标记扫描、提交 `9c6e172`、打标签 `s0-baseline-2026-12-25`；远端推送因 gh-proxy 无凭据且直连 GitHub 不可达而停止，未把已存 token 交给第三方代理。
- 工具链：Flutter 3.50.4 / Dart 3.14.4、Rust 1.101 GNU+rust-lld、JDK 17、Android SDK 36、NDK 28.2、rustfmt/clippy、MSYS2 binutils 2.47-5（构建期）落 D 盘；`flutter doctor` Windows 项仍因无 MSVC 失败；Android licenses 接受。
- Dart 服务端探针：`pm_contract` + `pc_core`；PIN 一次性/TTL/5 次锁定、Bearer、Range、日志脱敏；初版 102 tests（14+88）。
- Rust 音频探针：Symphonia 解码 WAV/FLAC/MP3→f32→增益/削波→cpal 0.18.2 WASAPI shared；9 个合成夹具；44.1/48/96k 真实切歌、暂停/seek、i16、列表循环、错误文件等有日志；30 分钟长稳完成（1,801 s、exit 0、1,201 起播、900 次重建 avg gap 7.710 ms、0 流错误/0 解码失败/0 削波、CPU≈0.94% 单核、WS 16.8–17.4 MB）。
- Android 骨架：Flutter Android/PC 壳 + `android_media`（MediaSessionService+ExoPlayer 为唯一真源、MethodChannel 探针）；经 6 次构建尝试（AGP 非 ASCII 路径、Kotlin Listener 类型、慢依赖下载），最终 `flutter build apk --debug --target-platform android-arm64` 成功；无真机。
- 独立 QA：发现 3 个 P1 与 14 个 P2；确认 S0 未通过且未发现假成功。
- QA 修复与复测：① Dart 删除媒体文件时异步流异常把完整路径/栈写到 stderr → 先打开 `RandomAccessFile` 再发响应，失败 JSON 404，新增测试；103 tests、真实 CLI stderr 0 字节。② Android `PlaybackService` 无限制接受 controller → `onConnect` allowlist（本 App/trusted）+ 4 个 JVM 单测，重建 APK；③ `scripts/env.ps1` PS 5.1 编码问题 → ASCII 重写并 dot-source 复测 cargo 40 tests。另修通知状态 `notRequested`、挂起 Future 清理、CI 漏测/NDK/licenses/APK 校验、Gradle heap、16KB/文档一致性。独立 QA 聚焦复评确认 3 个 P1 关闭、无新 P0/P1，发现 HEAD 残留文件句柄 P2；已使 HEAD 立即关闭句柄、增加 `head_http_test.dart`（3 用例，106 tests），100 次 HEAD 后文件可删除。
- 最终 APK（clean 构建）：`flutter clean` + `pub get` + `flutter build apk --debug --target-platform android-arm64` → **89,887,492 B**，SHA-256 `1DA52F942BCF6664791E44CA5D356CAA8063943CA50659943686A88C341DA6B1`（Gradle 21.0 s；日志 `android-debug-build-final-clean.log`）；仅 arm64，min 26/target 36/compile 36，v2 debug 签名通过，zipalign 16KB 通过，两个 `.so` LOAD align `0x10000`；**未安装真机**。此前多次改动后的增量 APK 为 114,482,512 B，`flutter clean` 后恢复 89.9 MB，判定为脏增量产物、不采用。
- 提交与干净副本：`ccc0999`（实现/证据）→ `de80aaf`（QA P1 修复、controller allowlist、env.ps1、CI/文档）。克隆 `de80aaf` 到 `D:\toolchains\cache\clean-checkout-final-de80aaf` 后：Dart 103、Rust 40（fmt/clippy）、Flutter 三处 analyze、plugin 3/app 1、Kotlin 12 均通过；Android arm64 clean build exit 0（27.3 s），clone 产物 89,887,616 B / SHA-256 `9BA5F9DDB71C910938ADD25DF5D83882D9E077F821AB6B62779F679879F69B49`；clone 无 gradlew，由 Flutter 构建时再生（所以 CI 的 Kotlin 测试在 build 之后）；debug APK 受路径/时间影响不保证 hash 可复现。HEAD 修复后提交 `9a23bb6`，再克隆到 `D:\toolchains\cache\clean-checkout-final-9a23bb6` 复测 Dart：pm_contract 14 + pc_core 92 = 106 tests、format/analyze 通过；Android/Rust 源码在 `de80aaf` 后未改，其干净副本结果仍适用。S0 仍未通过。

### 角色投入（近似墙钟，仅记录；不是标准人日）

| 角色 | 约活跃窗口 | 约墙钟 | 主要产出 |
| --- | --- | --- | --- |
| `lead` | 09:34–11:20 | ~1h45m | 基线/统筹/独立复测/QA 修复/集成 |
| `plan-auditor` | 09:35–09:47 | ~12m | S0 审计 |
| `env-planner` | 09:35–09:55 | ~20m | 工具链/版本规划 |
| `dart-dev` | 09:46–10:17 | ~31m | Dart 服务端/契约 |
| `rust-audio-dev` | 09:46–10:21 | ~35m | Rust 音频探针/夹具 |
| `android-dev` | 09:46–10:36 | ~50m | Android/PC 壳与构建 |
| `qa-reviewer` | 10:36–10:57 | ~21m | 独立复核 |

> 多角色并行，不能把各角色墙钟相加当单人有效工时；计划要求“连续 2 周有效专注小时/周”以校准日历，本轮不满足 S0-07 的完整重估，不改变 S1–S5 估算。

## 5. 决策与未决问题

| 日期 | 决策/事项 | 理由/状态 |
| --- | --- | --- |
| 2026-12-25 | MIT 版权人暂写 `a845742985` | v2.0 默认；发布前所有者确认 |
| 2026-12-25 | 工具链/缓存落 D 盘，不占 E 盘 | 用户偏好与 E 盘约 16GB 余量 |
| 2026-12-25 | Rust 探针用 GNU+rust-lld+MSYS2 binutils，不用 MSVC | 无管理员；仅探针，正式 Windows 构建仍需 MSVC/CMake，不构成工具链通过 |
| 2026-12-25 | 旧版 FFmpeg 仅生成合成夹具，不随产品分发 | S0 音频测试素材；S2 另建固定版本 LGPL-only sidecar |
| 2026-12-25 | Android 服务保持 exported=true，但 `onConnect` 仅本 App/trusted | 保留系统发现/媒体控制，拒绝其他非可信第三方；真机行为待验 |
| 2026-12-25 | 不向 gh-proxy 发送已存 GitHub token | 第三方代理可能记录凭据；保留本地提交，远端推送待所有者 |
| 2026-12-25 | **未决**：Android 局域网明文 HTTP 方案 | `network_security_config` 不能按运行时任意私网 IP/CIDR 限制；HTTPS vs 受控网络栈 vs release 全局放行，S3 前需所有者裁决（详见 [技术决策](技术决策-S0.md)） |
| 2026-12-25 | **未决**：是否继续/缩范围/停止 S0 | 需所有者解除 MSVC/CMake 与真机、决定明文与推送认证；若不能，PC-only/缩范围属范围变更，需所有者批准 |

## 6. 证据与未验证项

- 证据总索引：[S0 证据索引](../evidence/S0.md)。细节：[环境快照](../evidence/2026-12-25-environment.md)、[Dart 复核](../evidence/2026-12-25-dart-lead-verification.md)、[Android 复核](../evidence/2026-12-25-android-verification.md)、[30 分钟音频长稳](../evidence/2026-12-25-audio-soak.md)、[Rust 证据](../../native/rust_core/evidence/README.md)。
- **已实测**：本地基线/标签；工具链版本与环境脚本；Dart 106 tests + 回环 HTTP 冒烟；Rust 40 tests、fmt/clippy、真实 WASAPI 渲染、30 分钟长稳；Android Flutter analyze/tests、Kotlin 12 tests、arm64 APK clean 构建/清单/签名/16KB 对齐；干净副本 `de80aaf` 全量本地校验通过（HEAD 修复后 Dart 单包干净副本见下一提交的证据）；独立 QA 两轮复核。
- **未验证（S0 未通过的原因）**：Windows Flutter+FRB 构建与 UI（无 MSVC/CMake）；Android 真机安装/启动/真实出声/通知/锁屏/媒体键/后台/熄屏 5 分钟/Activity 重建/权限弹窗/Android 14+ FGS/controller allowlist 运行行为；Android LAN 客户端与真机流式；Windows 防火墙提示/放行；回环录音/人耳确认；CI 远端执行；远端基线推送；release 构建/签名；默认三 ABI 构建。
- **遗留 P2（S0 探针可接受，V1 前处理）**：Dart 超限 body 丢弃无总上限/超时、close 非 force、全局 PIN 锁定可被用于 60s DoS、非 bytes/多段 Range 统一 416；Rust 解码 `IoError`/跳过包时 `probe/play` 可能 exit 0；Android `onConnect` 系统实际行为与本地文件权限；完整 30 分钟仅在格式化前二进制上跑过（格式化后已短测重建通过）。

## 7. 下一步与所有者解锁项

1. 所有者/管理员安装 Visual Studio Build Tools + Desktop C++/CMake（或授权替代方案），再把 `apps/pc` + Rust/FRB 接线并构建；Windows 真实试听/回环确认。
2. 连接并授权 Android 真机，安装 arm64 debug APK，逐项验证 S0-05（通知、锁屏/媒体键、后台/熄屏 5 分钟、Activity 重建/服务存活、权限允许/拒绝、控制器 allowlist）；之后做手机端 LAN 客户端 + Range/SimpleCache 端到端与防火墙实测。
3. 决定 Android 明文方案（HTTPS/受控网络栈/全局放行取舍），并确认是否继续全量 V1 或缩到 PC-only。
4. 处理 GitHub 推送认证（在可信直连/SSH 下推 commit 与标签），在分支实跑 CI 并记录日志；修复任何 MSVC/Android runner 问题后再称为 CI 通过。
5. 按 2 周有效专注工时再重估 S1–S5；当前估算不变。

## 8. 版本记录

| 时间 | 版本 | 变更 |
| --- | --- | --- |
| 2026-12-25 | v0.1 | 建账：范围、看板、初始环境 |
| 2026-12-25 | v0.2 | Dart/Rust 探针完成并复测；Android 构建中；角色日志 |
| 2026-12-25 | v0.3 | Android APK 成功、30 分钟长稳完成、独立 QA 启动 |
| 2026-12-25 | v0.4 | 独立 QA（3 P1/14 P2）；修复 P1 并重建 APK；103 Dart/40 Rust/12 Kotlin tests；文档一致化；S0 未通过结论封存 |
| 2026-12-25 | v0.5 | 发现并排除脏增量 114.5MB APK；clean 重建 89.9MB、重新核验；最终干净 clone `de80aaf` 全量通过；补齐证据日志/哈希；S0 仍未通过 |
| 2026-12-25 | v0.6 | 独立 QA 聚焦复评确认 3 个 P1 关闭；修复其新发现的 HEAD 句柄泄漏 P2，Dart 106 tests；干净副本复测 Dart；S0 仍未通过 |
| 2026-12-25 | v0.7 | 提交 `9a23bb6`；最终干净 clone（Dart 106 tests）通过；准备打非通过标签并封存本轮开发记录 |
| 2026-12-25 | v0.8 | 所有者决定 App 测试延后、PC 端优先；建立 PC 优先开发计划与 P0–P3 工作流；下载 VS Build Tools 引导器、备好 UAC 安装/请求脚本，等待提权 |
| 2026-12-25 | v0.9 | PC-first：用户授权 UAC；安装 VS Build Tools/MSVC/CMake/Ninja，切换 Rust MSVC，接入 FRB 2.13；Windows demo 构建成功；真实音频引擎/UI 待做 |
| 2026-12-25 | v1.0 | P0 音频探针通过（带限制）：线程化 AudioEngine + FRB 音频 API + 探针 UI；e2e 通过；真实录音 44.1→48→96→44.1；新引擎 30 分钟长稳 0 流错误；真实 3–5 文件/seek/pause 验证；证据归档；下一步 P1/S1 |
| 2026-12-25 | v1.1 | S1-01 曲库扫描/身份/SQLite 完成（带素材限制）：lofty 元数据/封面 + FRB；drift 曲库与库存储；LibraryPage；sqlite3 DLL 打包；Rust 46 / pc_core 117 / Flutter 集成 6（含 120 文件稳定 ID、缺失恢复）；下一步 S1-02 |
| 2026-12-25 | v1.2 | S1-02 功能通过（带范围限制）：pc_core schema v2/查询/排序/搜索/键集分页/定位/手动顺序/专辑/路径查找（153 tests）；HomeShell + AllSongsPage + LibraryHomeView + 排序偏好 + 真实行播放；Flutter 集成 11 项全通过；120 文件查询证据；下一步 S1-03 队列/四模式/持久化 |
| 2026-12-25 | v1.3 | S1-03 功能通过（带范围限制）：pm_domain 四模式/队列状态机（111 tests）；pc_core schema v3 `playback_state`（总 168 tests）；Rust 运行时增益/FRB（总 50 tests）；Flutter PlaybackController/PlayerBar/QueuePanel/基础正在播放页（集成 22 + 1 opt-in soak）；真实静音 WAV 自然切歌/暂停恢复/重启暂停态恢复；30 分钟 repeatAll soak；下一步 S1-04 输出设备 |
| 2026-12-25 | v1.4 | S1-04 输出设备（PC1）功能通过（带范围限制）：Rust COM 活动渲染端点/监听（61 tests）、FRB `audioOutputSnapshot`、CLI `outputs`/`output-watch`；Dart 输出偏好/状态机（follow/explicit/掉线/同 ID 回插/启动不可用/失败回滚）、设置页；Flutter 集成 33 passed + 2 skipped（4m47s）与 opt-in 真实默认切换通过；真实 COM/显式切换/默认变化证据；下一步 S1-05 歌单与并发/412 |

## 9. 第 2 次开发：PC-first 调整（2026-12-25 后续）

- **所有者指令**：“app测试延后，先完成pc端的开发”。这是优先级/切片顺序调整；本记录保留首轮 S0 未通过的历史结论，不追认 S0 通过。
- **范围**：当前优先 Windows PC 端（PC1–PC9 及 PC 必要底座）；Android 代码与证据保留但不继续真机测试/LAN 客户端，暂不作为 PC 工作流的阻塞门。PC 端完成后是否恢复/缩减 Android 由所有者再定。拆分见 [PC 优先开发计划](PC优先开发计划.md)：P0 工具链与 S0-04 闭环 → P1 S1 日常核心 → P2 S2 完整与写回预检 → P3 PC9/PC2/Windows 发布。
- **权限现状**：DSH 进程仍为普通用户令牌（UAC 中完整性）；Windows `sudo.exe` 存在但系统提示“已禁用”。安装 MSVC/CMake 需要一次管理员权限；当前不擅自弹 UAC。
- **已准备**：从微软下载 `vs_BuildTools.exe` 到 `D:\toolchains\downloads\vs_BuildTools.exe`（4,472,472 B，SHA-256 `DE480153078779146CADDA957CF99C535A54FAF6EC23BD7BD8B419DE8C55B929`，与 winget 清单一致）；创建 `scripts\install-pc-toolchain.ps1`（#Requires -RunAsAdministrator，安装 VCTools + `Microsoft.VisualStudio.Component.VC.CMake.Project` + includeRecommended 到 `D:\toolchains\vs2022-buildtools`，校验引导器哈希、写日志）与非管理员包装 `scripts\request-pc-toolchain-install.ps1`（触发 UAC 后运行安装脚本）；两脚本已通过 PS 5.1 AST 解析检查且为纯 ASCII。
- **下一步**：所有者选择“由代理触发 UAC”（用户点“是”）或“自己以管理员运行脚本”/“以管理员重启 DSH”。安装后立刻验证 `flutter doctor -v`、`cl`/`cmake`，再安装 Rust MSVC 与 FRB 2.13，完成 S0-04 的 Flutter Windows+FRB+真实音频闭环。
- **12:10 进展（UAC 已获批并验证）**：VS Build Tools 2022 17.14.47 已装到 `D:\toolchains\vs2022-buildtools`（MSVC 14.44.35207、Windows SDK 10.0.26100、CMake 3.31.6、Ninja 1.12.1；约 3.43GB），`flutter doctor -v` 的 Windows 项绿色；Rust 默认切到 `stable-x86_64-pc-windows-msvc`，卸载 GNU 探针工具链（Cargokit `rustup run stable` 会优先选 GNU），MSVC 下 `native/rust_core` 40 tests 通过；FRB 2.13.0 官方预编译 codegen 接入 `apps/pc`（`pm_bridge` 桥接 crate + Cargokit `rust_builder`）；`flutter analyze` 0 issue，Windows debug demo 构建 exit 0。详细命令/日志/哈希与本机中文路径绕行见 [PC 工具链与 FRB 接入验证](../evidence/2026-12-25-pc-toolchain.md)。（此条是 12:10 时的中间状态；13:05 的 P0 完成与验证见下。）
- **保持**：不把 App 标为完成，不把本轮 PC 计划当成新增承诺；原待决 Android 明文方案暂挂但恢复 App 时仍需裁决。

## 10. P0 音频探针完成与验证（2026-12-25 后续，12:17–13:05）

- **实现**：`native/rust_core/src/engine.rs` 线程化 `AudioEngine`（复用原 `Player`；队列/自动推进/暂停/seek/下一首/停止/快照；`engine_soak` 使用安静增益 0.01）；`apps/pc/rust/src/api/audio.rs` FRB API（设备枚举、播放、切换暂停、seek、下一首、停止、同步快照）；`apps/pc/lib/audio_probe_page.dart` 探针 UI（文件选择、设备、循环、播放控制、进度条 seek、状态/计数/错误）。`apps/pc/lib/main.dart` 已从 demo 切到该 UI。
- **构建/静态**：`scripts\pc-build.ps1` Windows debug 构建 exit 0（12.2 s，`personal_music_pc.exe` 1,029,120 B、`pm_bridge.dll` 4,307,456 B）；`flutter analyze --no-pub` 0 issue；Rust `fmt --check`/`clippy -D warnings` 0、`cargo test --lib` 40 passed；Flutter 纯单元测试 1 passed。
- **集成测试**：`flutter test integration_test/... -d windows`（从 subst P:）通过：① 无音频桥接冒烟（设备枚举 + 空闲 UI，1 test）；② 完整播放 e2e（加载 4 首→播放→暂停位置保持→暂停中 seek 900 ms→继续→下一首 48k→停止→空闲，1 test）。耗时约 2 s（不计构建）。
- **新引擎 30 分钟长稳**：`engine_soak.exe 1800` 4 个混采率 fixture，循环，安静增益 0.01；1,800.1 s 成功结束，1,197 次起播、897 次重建（gap min 5.509 / avg 7.583 / max 50.994 ms）、299 次复用、0 流错误/0 事件错误；CPU 17.92 s（≈0.995% 单核）；Working Set 15.8–20.0 MB、Private 5.4–5.5 MB。
- **真实录音内容**：Windows 系统音频 `chimes.wav`(44.1k)、`Windows Foreground.wav`(48k)、`Windows Print complete.wav`(44.1k) + 由 Foreground 离线重采样到 96k 的 FLAC（本地缓存、不入库）；16 s 序列 44.1→48→96→44.1，首轮 gap 6.540/8.014/8.884 ms，6 次重建、2 次复用、0 流错误。
- **判定与限制**：lead 判定 **PC-first P0 通过**，进入 P1。限制：30 分钟用合成夹具；真实 96k 是离线派生，不是原生 96k 录音；物理扬声器可闻性没有回环/人耳独立确认（WASAPI 流成功、位置/曲目推进、无错误、UI/FRB e2e 为证）；未做热插拔/多端点/独占模式；探针 UI 非完整曲库。原始 S0 的 Android 真机与 LAN 端到端仍按所有者决定延后，因此原始三项链路全通过的 S0 仍未成立。
- **证据**：[PC 音频探针验证](../evidence/2026-12-25-pc-audio-probe.md)、[PC 工具链与 FRB 接入验证](../evidence/2026-12-25-pc-toolchain.md)。代码提交 `8ef01d1`（引擎/API/UI）及本轮测试/文档收尾提交。
- **下一片 P1（S1）**：先做 S1-01 曲库扫描与 SQLite schema/稳定 track_id（100+ 真实曲目、重扫不换 ID、手动重扫、无自动监听），再 S1-02 所有歌曲/排序/定位，S1-03 队列/四模式/持久化，S1-04 输出设备，S1-05 歌单并发，S1-06 播放页/心形/加号。

## 11. P1 / S1-01 曲库扫描与身份（2026-12-25 后续，约 13:05–14:00）

- **分工**：`rust-audio-dev` 实现 lofty 元数据/封面 + FRB 契约与单测（`native/rust_core/src/metadata.rs`、`apps/pc/rust/src/api/metadata.rs`、生成 Dart）；`dart-dev` 实现 `services/pc_core` drift 曲库/扫描/封面缓存与 25 项新测试；lead 实现 Flutter 曲库页、FRB→pc_core 适配、SQLite 打包验证、集成测试/大库素材/CI/文档与最终判定。
- **Rust/FRB**：lofty 0.26.0；`TrackMetadata`/`AudioFileMetadata` 字段 title/artist/album/albumArtist/genre/year/trackNumber/discNumber/durationMs/sampleRate/channels/bitDepth/coverBytes/coverMime；错误仅含文件名；`include_cover` 控制封面解码；`cargo test` 46 passed（新增 6）。
- **Dart 曲库**：drift 2.31.0 + sqlite3 2.9.4；`library_roots`/`tracks`/`scan_runs` schema v1（FK 以 raw customConstraints 保留，测试用 `PRAGMA foreign_key_list` 验证）；`LibraryStore` 接口：open/openInMemory/close/addRoot/listRoots/rescanRoot/rescanAll/listTracks/getTrack/listScanRuns/coverFilePath；`AudioMetadataReader` 由应用层注入；错误码 invalidRootPath/duplicateRoot/nestedRoot/rootNotFound/rootUnavailable/scanFailed。语义：手动扫描、递归 mp3/flac/wav（大小写不敏感、不跟链接）、未变跳过 reader、新/变更读元数据、封面 sha256 内容寻址、UUID 稳定 ID（按 root_id+relative_path）、缺失保留/重现、嵌套双向拒绝、错误不中止但计入 errors、扫描在事务内、无自动监听。`dart test` **117 passed**（S0 既有 92 + 新增 25）。
- **Flutter 应用**：`main.dart` 主页面改为 `LibraryPage`（S1-01 曲库探针）；添加文件夹（原生目录选择器）、重新扫描全部/单根、扫描摘要与历史、曲目列表（封面缩略图/标题/艺人/专辑/时长/缺失标记）、AppBar 进入音频探针。`pc_metadata_reader.dart` 用 FRB `audioReadMetadata` → `AudioMetadata`。DB 默认 `%LOCALAPPDATA%\personal-music\library.sqlite`，封面 `covers/`；`PM_PC_DATA_DIR` 可测试覆盖。`flutter analyze` 0 issue；Flutter 单元 1 passed；Windows 集成 **6 tests passed**（`audio_bridge_smoke`、`audio_probe` 回归、`library_scan`、`library_ui`、`library_default_store`、`library_big_scan`）。
- **SQLite 原生库**：`sqlite3_flutter_libs 0.6.0+eol` 是空包（不打包任何东西），改用 **0.5.42**（从 pub 解析）实际构建并打包 `sqlite3.dll` 到 `runner/Debug`；清空 PATH 中的 D 缓存 SQLite 后默认持久库测试仍通过。首次插件构建 189.1 s（下载/编译 SQLite），后续 23.8 s。纯 Dart 测试经 `test/support/sqlite_test_setup.dart` 使用官方 sqlite3.dll（`PM_SQLITE3_DLL` 优先；D 缓存默认；CI 需下载）。
- **测试素材**：`scripts/gen-pc-test-library.ps1`（UTF-8 BOM；自动用 dev FFmpeg 造封面；Windows PS 5.1 会按 ANSI 读取无 BOM 脚本，BOM 必须保留）生成 120 个有效文件（40 MP3/40 FLAC/40 WAV，来自 4 段 Windows Media 系统录音，合成标签/80 个嵌入封面）+ corrupt/ogg/txt/jpg，共 124 文件 16,550,730 B，缓存 D（不入库、不分发）。**这是真实录音派生文件，不是 120 首不同商业曲目，也不是用户真实曲库**；S1-07 仍需真实曲库日常使用。
- **120 文件结果**：首扫 `added=120, errors=1, tracks=120, covers=80, uniqueIds=120`；重扫 `unchanged=120` 且 120 个 ID 全部不变；隐藏 1 个文件 → `missing=1, unchanged=119`，行/元数据/ID 保留；恢复 → `missing=0, unchanged=120` 且 ID 不变；嵌套 root 被拒；4 条扫描历史；中文标签正确（如“曲目 1/测试艺人/中文专辑”）。WAV 批量素材 track 号未读出（FFmpeg 写入限制；专用夹具已验证 track=5）。
- **局限**：身份仅 root+relative_path（非 FileID；改名/移动/大小写变更待 S2/S4）；符号链接/junction 根未 realpath；无 NFC、无封面 GC、无 WAL/跨进程锁；无进度回调；`rescanAll` 遇 fatal root 错误中止后续根；目录选择器未做 UI 自动化；无搜索/分页/排序/队列/播放接入（S1-02/03）；仅本地验证，CI 未远端执行。
- **判定**：**S1-01 通过（带素材与身份限制）**；S1/P1 未完成。证据：[PC 曲库 S1-01 验证](../evidence/2026-12-25-pc-library-s1-01.md)、[pc_core README](../../services/pc_core/README.md)、[夹具说明](../../native/rust_core/tests/fixtures/README.md)。
- **下一步 S1-02**：为所有歌曲补查询层（分页/搜索/排序/索引/排序键），并做“所有歌曲”规范页（搜索、分页、排序、编辑顺序草稿/取消/离开确认、当前曲高亮/定位、基本专辑入口）；保持 S1-01 语义与 117 tests 回归。

## 12. P1 / S1-02 所有歌曲、排序/搜索/分页、定位与改序（2026-12-25 后续，约 14:05–15:05）

- **分工**：`dart-dev` 完成 `services/pc_core` schema v2、排序/搜索键、查询/键集分页、locateTrack、手动顺序、专辑、路径查找与 36 项新测试（当前 153 tests）；lead 完成 Flutter 主界面（HomeShell/AllSongsPage/LibraryHomeView）、偏好持久化、真实当前曲桥接、最小行播放接入、5 项新集成测试/证据/文档与最终判定；Rust 本轮无改动。
- **pc_core**：`tracks` 新增 `manual_rank`/`sort_title`/`sort_artist`/`sort_album`/`search_text`，新表 `library_state(order_revision)`，7 个索引；v1→v2 迁移保留全部数据/ID/missing 并回填；排序键 NFC→全半角→小写→拼音（`pinyin 3.3.0`）→空白折叠→数字补零 12 位；搜索键保留汉字+宽度/大小写折叠，title/artist/album/albumArtist 的 `%LIKE%`；键集分页（HMAC 游标，forward/backward，无 OFFSET/全量排序）；`locateTrack` 返回目标所在页与 anchorIndex；`saveManualOrder` 串行事务、revision 冲突、omit 项追加（并发扫描新增不丢）；`listAlbums`；`findTrackByFilePath`（Windows 大小写不敏感，可返回 missing 行）；错误码新增 invalidCursor/invalidOrder/orderConflict。新增依赖 `pinyin 3.3.0`、`unorm_dart 0.3.4`；代码生成仍用 `--force-jit`。
- **Flutter**：`main.dart` 进入 `HomeShell`；侧栏“音乐库 / 所有歌曲(N) + 音频探针（调试）”；共享“专辑/歌曲”页签，同一 AllSongs 规范页与唯一选中；AllSongs 支持 7 种排序+升降序、搜索（280ms 防抖，等待/加载期间显示“搜索中…”）、无限向前加载与“加载更早”（定位后）、搜索空态/无结果态、清空搜索、改序入口按条件禁用并显示说明；当前曲吸顶条+行徽标+“定位当前”（焦点留在按钮、失败“定位失败，重试”文案已实现但未做失败注入）+跟随（滚动/指针/滚轮/列表聚焦后暂停，定位重新启用）；编辑顺序全量草稿、ReorderableListView 拖拽（未自动化）+上移/下移/置顶/置底、保存/取消/Esc/离开(侧栏/页签)确认、412 冲突条（重新载入最新顺序/继续编辑）、保存失败保留现场。排序偏好保存到 `library_view.json`（PM_PC_DATA_DIR 可覆盖），重开 HomeShell 验证恢复。
- **最小播放**：点 All Songs 行调用现有 `audioPlay([absPath], null, false)`（单曲，未接队列）；HomeShell 400ms 轮询 `audioSnapshot()` 并经 `findTrackByFilePath` 解析当前库曲；定位/高亮/吸顶条基于真实引擎状态；`audioStop` 清空；外部/探针文件标记“不在曲库中”。
- **验证**：`services/pc_core`：`dart format` 0、`dart analyze` 0、`dart test -r expanded` **153 passed**（92+25+36）；`apps/pc`：`flutter analyze --no-pub` 0、`flutter test` +1、`flutter test integration_test -d windows --no-pub` **+11 All tests passed**（2m13s；新增 4 文件/5 测试，其余为 S0/S1-01 回归）；`scripts/pc-build.ps1` exit 0（增量构建 12.8 s）。
- **新集成测试结果**：
  - 30 首假元数据 UI 测试：导航/页签唯一选中；专辑网格+专辑名搜索；输入后显示“搜索中…”；滚动至最后一首 `填充曲 22`；搜索“爱”1 首/空结果；改序禁用+说明；标题排序首项 `爱曲`（拼音）与 `Track 2 < Track 10`（自然数字）；方向切换与偏好重启恢复。
  - 当前曲/改序测试：当前曲不在首页时按排序键取页并定位屏内；以已存在的当前曲重开 HomeShell 也定位一次并可用；吸顶条/行徽标/定位按钮焦点；滚动后暂停跟随（当前变更 offset 不变）；定位恢复；搜索排除禁用+说明；外部曲禁用；改序/保存/取消/离开确认/Esc（脏与干净）/冲突(412)保留草稿与重新载入。
  - 真实播放测试：3 个带标签夹具经 FRB 扫描；点击行真实出声，吸顶条 `正在播放：Tagged Probe Song · Probe Artist`、徽标、定位可用；停止清空；第二行 FLAC 可播。
  - 120 文件真实元数据查询测试：`BIGQUERY scan_added=120 total=120 titlePages=4 uniqueTitles=120 searchMatched=60 yearRange=2019-2023 locatedTitle=Track 60 anchor=14`；4 页标题排序无重复/缺口、降序反转、自然顺序断言、搜索 60 条、定位页、搜索排除空页、路径查找命中/未知返回 null。
- **局限**：当前播单为临时单曲，队列/四模式/重启恢复留 S1-03；侧栏未实现最近播放/收藏/歌单/设置；专辑卡片入口只是以专辑名搜索（非精确 album filter/详情）；搜索为 LIKE 子串、无拼音搜索/FTS/NFC；排序键多音字按 pinyin 3.3.0 短语词典；数字自然排序只保证 <12 位；游标 HMAC 密钥按 store 实例随机，close/reopen 后旧游标 invalidCursor（UI 会重新从第一页取）；改序全量读取全部曲目（3k 未验证）；拖拽手势与失败注入未自动化；旧 S1-01 `LibraryPage` 保留作回归但不再是主界面；未推送/CI 未远端执行；新增依赖 license 归集留发布前。
- **判定**：**S1-02 功能通过（带素材与范围限制）**；S1/P1 未完成。证据：[PC 所有歌曲 S1-02 验证](../evidence/2026-12-25-pc-all-songs-s1-02.md)、[pc_core README](../../services/pc_core/README.md)。
- **下一步 S1-03**：队列/四模式/按端持久化/重启恢复/自然播放/基础播放页/底栏；把 All Songs 行点击从单曲 `audioPlay` 改为真实队列上下文；保留定位/跟随/改序并补切换模式不重排/不打断、30 分钟稳定、重启恢复与不可用曲跳过等验收；必要时 schema v3（队列/播放状态）需新增迁移。
## 13. P1 / S1-03 队列、四模式、持久化与基础播放页（2026-12-25 后续第五轮，约 15:05–16:15）

- **起点与范围**：`d29936c`（S1-02 tag `pc-s1-02-2026-12-25`）；目标为 PC5 + S1-03 验收行：队列、四模式、首尾/随机历史、按端持久化、重启恢复（暂停态）、自然播放、基础播放页/底栏、30 分钟稳定；替换 S1-02 的临时单曲播放；不要求跨格式 gapless。多角色：`domain-dev`（task-11）、`persist-dev`（task-12）、`rust-volume-dev`（task-13）、lead（task-14）、独立只读 QA `qa-s103`（task-15）。
- **pm_domain**：新建纯 Dart 包 `packages/pm_domain`（无 Flutter/IO）：`PlaybackMode` 四模式及 PRD 精确 `wireName`/`label`/`description`；`QueueStateMachine`（startQueue/restored/playAt/setMode/removeAt/move/clearKeepingCurrent、nextAuto/nextManual/previousManual、canNext/canPrevious、shuffleHistory）；编辑结果类型；不可用跳过/停止/重播/blocked 返回与跳过计数。语义：顺序不绕回；列表循环首尾相连；单曲循环自动重播当前；随机不重排队列，只维护当前队列内历史；一轮耗尽重洗，新历史以“刚播完曲位置+新首”开始（当前首仍≠刚播完曲，队列>1）；手动首尾按模式；`canNext/canPrevious` 不耗随机数；同模式下重复 `setMode` 不重置历史；`move(from==to)` 合法 no-op；越界编辑返回未应用不抛异常；仅 start/playAt/restored 参数校验抛 `ArgumentError`。**111 个测试**（6 个测试文件 + helper，含四模式×首尾/手动、空/单曲、随机多种子多轮/历史回退、编辑边界、不可播跳过、restore 校验、模式×种子×400 步不变量）。
- **pc_core（schema v3）**：`AppDatabase.schemaVersion=3`；新表 `playback_state` 单行 id=1（queue_json JSON 字符串数组、current_index、position_ms、play_mode、volume REAL、updated_at），无外键；新库/迁移种子默认行 `[]/-1/0/sequential/1.0`；v1→v2→v3、v2→v3 保留原曲库/扫描/手动顺序/revision；加载/保存校验与固定错误消息 `invalidPlaybackState`（不写入非法值、不回显原始数据；合法保存可修复损坏/缺失行）；`loadPlaybackState` 在串行队列内读取，`savePlaybackState` 单事务 upsert，不改 tracks/扫描/手动顺序/revision；`PlaybackStateRecord` 值相等/不可变队列视图。**新增 15 测试，共 168 全绿**（S0 92 + S1-01 25 + S1-02 36 + S1-03 15；schema/migration 测试更新到 v3）。
- **Rust/FRB 运行时增益**：`AudioEngine::set_gain` 校验有限 0..=1 并保存引擎级 gain（暂停/恢复/重建新流/切歌沿用；不重建当前流），快照 `gain`；FRB `audioSetGain({required double gain})` + `AudioSnapshot.gain`；FRB 2.13.0 codegen 重新生成 `apps/pc/lib/src/rust/**` 与 `apps/pc/rust/src/frb_generated.rs`。**Rust 50 tests**（+4 gain）。`audioPlay` 仍无起始 offset 参数。
- **Flutter 播放编排**：`PlaybackController`（ChangeNotifier）组合 `QueueStateMachine` + `LibraryStore` + `AudioBackend`（默认 `FrbAudioBackend`）；`initialize()` 读取并校验队列/当前/进度/模式/音量、过滤当前曲库不存在的 trackId、恢复为 paused 且不启动引擎；`startQueueFromIds`/`playFromLibrary`（全库手动顺序、从点击曲开始）/`playQueueIndex`/`play`/`pause`/`togglePlay`/`next`/`previous`/`setMode`/`seek`/`setVolume`/`removeQueueIndex`/`moveQueueItem`/`clearQueueKeepingCurrent`/`suspendForExternalAudio`/`reloadLibrary`/`flush`/`dispose`；命令串行链；持久化写合并串行并随命令 await，播放中每 1 秒保存位置；200ms 轮询快照更新进度、检测 `ended` 后自动 `nextAuto`、跳过不可用并 SnackBar 提示（无歌可播/跳过计数/清空保留当前）；队列变化保留当前曲；模式切换不调引擎；兼容 S1-02 的 `currentTrack`/`playTrackOverride` 测试 seam。
- **UI**：`PlayerBar`（100px 底栏：当前曲/歌手、打开正在播放、唯一模式按钮、上一首/播放暂停/下一首、进度+时间、队列开关、静音+音量；空队列禁用 transport/进度但模式/队列/音量可用）；`QueuePanel`（右侧覆盖面板：摘要、当前行标记、点击播放、上移/下移/移除、ReorderableListView 拖拽接 move、拖拽/移除/清空/关闭；空态；`存为歌单` S1-05 前禁用、清空 ≤1/空禁用、Esc 关闭并显式 Focus）；`PlaybackModeButton`+dialog（四选一、描述、已选 Semantics、空队列/单曲队列/多曲说明、关闭/Esc 回焦）；`PlaybackProgressSlider`/`PlaybackVolumeSlider`（拖拽本地值，changeEnd 提交）；`NowPlayingPage` 基础版（封面/标题/歌手、页面唯一模式按钮、transport、进度、音量、返回；无心形/＋/歌词/动画）；HomeShell 接入 PlayerBar/QueuePanel/NowPlayingPage 路由，All Songs 当前来自 `currentInfo` 且行点击改为 `playFromLibrary`；打开音频探针前调用 `suspendForExternalAudio`。
- **验证**：`native/rust_core`：`cargo fmt --check` 0、`cargo test` **50 passed**、`apps/pc/rust cargo check` 0；`packages/pm_domain`：format 0/analyze 0/**111 passed**；`services/pc_core`：format 0/analyze 0/**168 passed**；`apps/pc`：`flutter analyze --no-pub` 0、`flutter test --no-pub` 1 passed、Windows 集成 **22 passed + 1 skipped（opt-in soak）**（3m27s，含 13 个测试文件：S0 2、S1-01 4、S1-02 5、S1-03 新增 11）；`scripts\pc-build.ps1` 见证据（构建/哈希）。新增/更新集成：`playback_queue_modes_test`（9，假 backend + 真实静音 WAV/SQLite，覆盖空/单曲、模式说明/回焦/repeatOne/循环结束、全库队列/编辑/暂停恢复/seek/音量/静音、模式不打断、shuffle 不重排、缺失跳过、无可播提示、重启恢复暂停态与按保存进度续播、pending auto-end 与手动 Next 竞态、过滤未知当前后的孤儿进度归零）；`playback_real_audio_test`（2，真实 FRB 引擎自然切歌/暂停恢复/上下曲/运行时增益/重启暂停态恢复）；`all_songs_playback_test` 改为队列语义并等待持久化；旧 S1-02 follow/edit、所有歌曲 UI、big library 回归通过。
- **30 分钟 soak**：`playback_soak_test`（opt-in `PM_PLAYBACK_SOAK_SECONDS=1800`）：6 首 48k 静音 WAV（2.5–5s）、真实 Rust 引擎 + HomeShell + repeatAll；先 20 秒冒烟（20 checks/5 transitions/0 streamErrors），再跑 **1,800 秒**：`SOAK_RESULT seconds=1800 checks=1778 transitions=461 maxNonPlayingStreak=1 totalStreamErrors=0 finalState=playing finalTitle=静音曲 06 queueLength=6 currentIndex=5 mode=repeatAll`，30:02 +1 All tests passed；期间 live-binding 记录 2 次外部桌面 pointer-down 诊断（约 elapsed 730–851s，测试脚本启动后未再注入输入；无异常/流错误，最终队列/模式/当前索引断言通过；作为环境噪声在证据 §6/§7 披露，不称完全无人值守）。说明：日志中的 `Some possible finders...` 是 flutter_test live binding 的 pointer 诊断，不是异常；soak 采样失败条件、maxNonPlayingStreak 与最终队列/索引断言见证据。
- **独立复核**：`qa-s103`（task-15）只读复核（修复前）未发现 P0、给出 **有条件通过**：发现 1 个 P1（自动结束 pending 与手动命令竞态可多跳一首；曲尾瞬间暂停对 ended 引擎误报“暂停失败”），以及 P2（读失败写回空状态、孤儿当前仍套旧进度、持久化失败静默、模式菜单键盘/radio 语义缺失、窄窗口底栏溢出、证据计数/占位）、P3（pathResolver 抛错后自动前进、面板关闭不还焦/行重建 Esc、无 controller 单测/失败注入）。lead 已修 P1（auto-end 捕获并校验 engine epoch/ended path/当前 trackId/快照状态；ended 时暂停不调用 togglePause；回归测试“pending auto-end 不跳过手动 Next”）、P2 #1/#2/#3（仅 invalidPlaybackState 自愈写回、孤儿进度归零+回归、保存失败提示+后续写入重试）、P3 pathResolver 保护；其余（键盘/radio/窄窗口/还焦/无独立 controller 单测与失败注入/无拖拽自动化）明确列为限制。`qa-s103` 修复后快速只读确认：P1 与 P2 #1/#2/#3 修复正确、无新 P0/P1、可提交（带已记录限制）。测试计数已更新为集成 22+1、queue/modes 9。
- **局限（与通过同时阅读）**：`存为歌单` S1-05 前禁用；无独立加入队列/插入/下一首播放入口，当前只从 All Songs 全库手动顺序建队；随机历史仅内存不持久化；切歌依赖 200ms 轮询、每首重建流、无预取/gapless（有短暂 gap）；测试素材为合成静音 WAV+假元数据/假后端（非用户曲库）；运行时增益未听觉验证；无输出设备/掉线/系统睡眠测试；无失败注入（保存/引擎错误/磁盘满）/3k 性能/拖拽手势自动化/模式菜单方向键；无进度强杀准确度测试（播放中最多约 1s 回退；重启 paused；恢复先 play 后 seek 的极短先导未听感验证）；NowPlaying 基础版无心形/＋/歌词/动画；侧栏无最近/收藏/歌单/设置；旧 `LibraryPage` 与测试 seam 保留；CI 未远端执行；未做 release/签名/许可归集。
- **判定**：**S1-03 功能通过（带范围限制）**；S1/P1 未完成。证据：[PC 播放队列 S1-03 验证](../evidence/2026-12-25-pc-playback-s1-03.md)、[pm_domain README](../../packages/pm_domain/README.md)、[pc_core README](../../services/pc_core/README.md)。
- **下一步 S1-04（输出设备 PC1）**：默认跟随/显式选择；活动端点枚举与同名区分；掉线暂停 + 不可用行；同 ID 回插仅恢复绑定；启动不可用不建流；失败回滚（含首次 COM/热插拔学习）；设置页读写同一输出设置；与 EQ 页共享状态（S2-02 复验）。随后 S1-05 歌单/并发与队列“存为歌单”。

## 14. P1 / S1-04 输出设备（PC1）（2026-12-25 后续第六轮，约 16:45–17:45）

- **起点与范围**：`a79f80e`（S1-03 tag `pc-s1-03-2026-12-25`）；目标为 PC1：默认跟随/显式选择、活动端点枚举/同名区分、掉线暂停与不可用行、同 ID 回插仅恢复绑定、启动不可用不建流、失败回滚、设置页读写同一输出设置；与 EQ 页共享状态在 S2-02 复验。多角色：`rust-output-dev`（task-16）、lead（Dart/UI/测试/证据）、independent read-only QA `qa-s104`（task-17）。
- **Rust/COM**：`native/rust_core/src/endpoints.rs` 用 COM `IMMDeviceEnumerator` 枚举活动 eRender 端点（`wasapi:<raw endpoint id>`、name、adapter=`PKEY_DeviceInterface_FriendlyName`、container=`PKEY_Device_ContainerId`、isDefault、default_id、error）；独立 MTA 线程注册 `IMMNotificationClient`，默认变化（仅 eRender+eConsole）、add/remove/state 回调只递增原子 revision（无锁/无分配/不阻塞）；枚举/监听失败写 `error` 不 panic；COM 资源 RAII 释放；非 Windows stub。新增 `pm-audio outputs`/`output-watch`；FRB `audioOutputSnapshot()` 与 `AudioOutputEndpoint`/`AudioOutputSnapshot` + FRB 2.13.0 codegen 重新生成；`cargo test` **61 passed**（+11）。本机 CLI 与真实测试：6 个活动端点，6/6 ID 与 cpal `devices` 一致、默认一致；adapter/container 全非空；`listener_active=true`、error 空。
- **Dart 模型/偏好**：`lib/playback/output_device.dart`（OutputMode/OutputSelection/OutputEndpoint/OutputSnapshot/OutputMonitor/FrbOutputMonitor；follow 不存 ID，explicit 存 ID+名称+容器；端点标签 `name · adapter`，同名追加 container，仍冲突追加 id）；`library_prefs.dart` 合并排序与输出（`output`：follow 或 explicit id/name/container；缺失/损坏回退 follow；写排序不丢输出、写输出不丢排序；整文件 temp+rename 沿用）。
- **Controller 状态机**：仅在生产 `main.dart` 注入 `FrbOutputMonitor` 时启用（旧测试无监控不变）；启动读选择+快照、不建流；250ms 轮询快照（COM 回调只递增 revision，Dart 轮询读取）；follow 默认变化且播放中→按新默认重建流保留进度（真实默认切换验证）；无默认→暂停/保留进度/follow、显示并提示“未检测到输出设备”，默认恢复不自动播放；explicit 默认变化不影响；显式掉线→播放中暂停、保留进度/选择、不 fallback、提示一次“所选输出设备已断开，播放已暂停。”；同 ID 回插恢复可用/绑定但保持 paused；同名不同 ID 不绑定；启动 explicit 不可用不建默认流，按播放被阻止；改选 follow/活动端点清除不可用但不自动开始；播放中切换显示 `正在切换到 <name>…` 并禁用重复提交，停止旧流→新设备 play+seek 保留进度，成功保持播放态；失败回滚旧设备/旧选择并恢复原播放与进度，内联 `无法切换到 <name>，已保持 <原设备>。`（role=alert），回滚也失败则 paused 且保留旧选择；切换期间跳过 200ms 进度 poll，防止把 0 位置写回。暂停态更换目标丢弃旧 paused 会话（下次 Play 在新目标 play+seek）。
- **设置 UI**：侧栏新增“设置”（`nav-settings`，所有歌曲后）+ 设置页“播放与音效→输出设备”：说明 `WASAPI 共享模式 · 仅影响这台电脑的播放`；当前值；不可用 warning；inline error；busy 文案+按钮禁用；弹窗含“当前选择（不可用）：<name>”（选中、不可用、首项）、跟随（动态当前默认名/未检测到输出设备）、活动端点（默认追加“（系统默认）”，同名按 container/id）；当前 selected + `inMutuallyExclusiveGroup`；Esc/关闭回焦输出按钮，选择后回焦；选项可 Tab/Enter；error 用 `SemanticsRole.alert`；busy 用 liveRegion（Flutter 3.50 无 aria-busy 字段，作为语义限制记录）。
- **验证**：`native/rust_core` fmt 0 / **61 passed** / clippy -D warnings 0；`apps/pc/rust` cargo check 0；pm_domain 111、pc_core 168（format/analyze 0）；Flutter analyze 0、unit **5 passed**（+4）；Windows 集成完整 **33 passed + 2 skipped**（最终完整集成通过；skipped：opt-in 30 分钟 soak、opt-in 真实默认切换）；另以 `PM_OUTPUT_REAL_DEFAULT_SWITCH=1` 跑真实默认切换 **1 passed**。新增：`output_device_test`（10，假监控/假后端/真实 SQLite/静音 WAV：设置/显式持久化、follow 默认切换保留进度、busy/显式切换、掉线与同 ID 回插/同名不同 ID、启动不可用、无默认、失败回滚、重建持久化）、`output_real_audio_test`（1，真实 COM 6 端点 + 真实引擎显式切到 HECATE GM500/回 follow，位置 1132→1472ms、仍 playing）、`output_real_default_switch_test`（1，opt-in：真实 Windows 默认 USBAudio2.0→HECATE GM500→还原，COM revision 0→1→2，引擎跟随/恢复、位置 1262ms 保留、最终 playing/default）。
- **真实默认切换的实现与安全**：测试用 `integration_test/support/set_default_output.ps1`（未公开 IPolicyConfig::SetDefaultEndpoint，仅 eConsole）改默认并在 finally/外层恢复；普通测试默认跳过（`PM_OUTPUT_REAL_DEFAULT_SWITCH=1` 才运行）；脚本仅为测试工具，非产品功能；运行会短暂改变系统默认音频输出。真实默认切换证明 COM 监听注册/真实通知投递/revision 与 follow 自动切换有效；未进行真实物理拔插。
- **独立复核**：`qa-s104`（task-17）修复前只读复核：0 P0、1 P1、2 P2、若干 P3。P1：follow 模式默认已变但未 poll 时手选显式设备失败回滚可致流永久停在旧默认（快照已更新 B，后续 oldDefault==newDefault 不再切换）；已改为 follow 不变式（播放中 `_activeOutputSelector != newDefault` 即切）并加 QA P1 回归（测试 9）。P2：COM 默认/枚举竞态误判无默认→Rust 先枚举后取默认 + Controller 连续两次无默认才暂停（测试 10 单次缺失不暂停）；切换流程异常致 busy 永久卡住→`_attemptOutputSwitch` try/finally；另补错误清除、dispose guard、prefs 串行化/唯一 tmp、空名称回退 id、snapshot.error 上屏、busy 时弹窗选项禁用。修复后 QA 快速只读确认：修复成立、无新 P0/P1；`_outputNoDefaultPolls` 重置已补。保留 aria-busy/读取前 busy/listenerActive/真实失败注入等限制（见证据 §8）。
- **限制（与通过同时阅读）**：真实物理 USB/HDMI 掉线/回插（本机有 6 个活动端点含 USB/HDMI，但未物理拔插或禁用端点）与真实同名多端点、真实失败注入、真实启动不可用未验证；掉线/回插/失败注入/启动不可用由假输出监控覆盖；COM 回调只递增 revision、UI 仍 250ms 轮询（非推送）；真实默认切换 helper 的副作用与 opt-in gating；EQ 页 S2-02 未实现，与 EQ 共享输出/S2 复验未验证；设置页是当前唯一输出消费方，探针页仍独立、安全；语义无 aria-busy/radio role、无全屏读屏审计；窄窗口沿用 S1-03 限制；无 3k 性能/真实用户曲库日常/Release/远端 CI。
- **判定**：**S1-04 功能通过（带范围限制）**；S1/P1 未完成。证据：[PC 输出设备 S1-04 验证](../evidence/2026-12-25-pc-output-device-s1-04.md)、[apps/pc README](../../apps/pc/README.md)、[native/rust_core README](../../native/rust_core/README.md)。
- **下一步 S1-05**：歌单与并发/412/请求去重、队列“存为歌单”从禁用变为可用；随后 S1-06 播放页/心形/＋号、S1-07 真实曲库日常验收与估算更新。
