# personal-music 开发记录

> 本文件随开发滚动更新；覆盖 2026-12-25 首轮 S0、PC-first 各轮与 2026-12-28 第 10 轮续作。命令/日志索引放 [S0 证据](../evidence/S0.md)，细节文档放 `docs/evidence/`，不把完整日志堆入本文件。

| 字段 | 当前值 |
| --- | --- |
| 当前切片 | **PC-first P2（S2）片末收口完成（S2-05 有条件通过，PC-first 范围）；P3（PC2/PC9/WB/S5）进行中**；原始 S0 仍未通过 |
| 本轮开发 | 2026-12-25（Asia/Shanghai）09:34 起首轮；后续 PC-first 轮 12:17–20:35 左右；**第 10 轮 2026-12-28 10:15 起（多角色）** |
| 统筹/判定 | 主会话 `lead`（用户授权决定第一阶段做到什么程度） |
| 本轮状态 | **PC-first P0 通过（带限制）；S1-01..S1-06 完成/功能通过（带范围限制）；S2-01..S2-05 有条件通过（S2 片在 PC-first P2 范围收口；S2-01 带真实用户/打包与安装运行限制，S2-04 带真实用户限制；S2-05 契约/S3 范围见 §19）；P3 已落地/在进行：PC2 核心+UI、PC9-A/B、WB-B、FRB 适配、Windows 打包准备、S2-05 文档；PC9-C/UI、WB-A/WB-C/WB-D、真实发布未完成**；S1-07 未关闭（真实用户曲库 1 天/远端 CI）；原始 S0 未通过 |
| 下一个决策点 | P3 收口（PC9 上传 HTTP/UI/故障注入、WB-A 写回服务与 WB-C 故障注入、WB-D HTTP、PC1–PC9 证据、Windows 发布演练）与 S5 合规门禁（Android Gradle/Media3 FFmpeg、根 README 下载说明等）；S1-07 外部条件（真实曲库 1 天/远端 CI）仍开放 |
| 当前工作流（2026-12-25 后续） | **PC-first**：所有者指示 App 测试延后，先完成 PC 端开发；见 §9 与 [PC 优先开发计划](PC优先开发计划.md) |
| 当前待办 | **P3 进行中**：PC2 核心+UI 已提交（真实 GitHub/Release 未验证）；PC9-A/B/FRB 已提交，PC9-C（服务/HTTP）验证中，PC9 UI 待接；WB-B/WB FRB API 已提交，WB-A/WB-C/WB-D 待做；Windows 打包脚本/Inno 准备与合成干跑完成，真实发布打包/安装/升级演练未做；S5-02 合规仍被 Android 依赖/Media3 扩展与根 README/发布清单阻塞；S1-07 未关闭；App/Android 真机按所有者决定暂缓 |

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
| S1-04 | 输出设备（PC1） | **功能通过（带范围限制）** | 起点 `a79f80e`；Rust COM `IMMDeviceEnumerator`/`IMMNotificationClient` 活动 eRender 端点（id `wasapi:<raw>`、name、adapter、container、isDefault、error）与 MTA 监听（回调只递增 revision）；`pm-audio outputs`/`output-watch`；FRB `audioOutputSnapshot`（61 Rust tests，+11）；Dart `OutputSelection`/`OutputSnapshot`/`output_device.dart`、`library_view.json` 输出偏好合并（follow 不存 ID；显式 ID+名称+容器）；`PlaybackController` follow 默认变化自动切换保留进度、无默认暂停不自动恢复、显式切换 busy/禁用/失败回滚、掉线暂停不 fallback/提示、同 ID 回插仅恢复绑定、同名不同 ID 不绑定、启动不可用不建流、改选清除不可用但不自动播放；新增设置页“播放与音效→输出设备”（弹窗选项/默认后缀/不可用首项/role=alert/焦点/Esc）；`main.dart` 注入 `FrbOutputMonitor`。测试：Flutter 单元 5；Windows 集成新增 10 假输出（含 QA P1/P2 回归）+ 1 真实显式切换 + 1 opt-in 真实默认切换；完整集成 **33 passed + 2 skipped**（最终完整集成通过）；真实 COM 6 端点、6/6 与 cpal 对齐、监听器 `listenerActive=true`、真实默认切换 revision 0→1→2 且引擎跟随/恢复、真实显式切到 HECATE GM500/回 follow；QA 复核 `qa-s104`（见证据）。**限制**：真实物理 USB/HDMI 掉线/回插、真实同名多端点、真实失败注入、启动真实不可用未验证；EQ 共享输出已在 S2-02 验证（见 §17）；掉线逻辑用假监控覆盖；Dart 仍 250ms 轮询（COM 回调只递增 revision）；真实默认切换为 opt-in，借助未公开 IPolicyConfig helper 并恢复默认；设置页是唯一消费方（探针未联动）；语义无 aria-busy/radio role，未做读屏全量审计；窄窗口沿用限制 |
| S1-05 | 歌单（PC7/PC8） | **功能通过（带范围限制）** | 起点 `862907e`；pc_core schema v4 `playlists`/`playlist_items` + 8 个 Store 歌单 API（请求幂等/版本/事务/迁移；196 tests，+28）；Flutter `QueuePanel` 存为歌单启用 + `lib/playlists/`（helpers/dialogs/add dialog/detail page）+ HomeShell 侧栏歌单组/页面路由/回退；名称 1–60/描述 0–300（trim/UTF-16，计数一致）、队列顺序去重/默认名避重/保存中防重复/Toast 查看；412 编辑重载/重试、加/移保留有效选择重校验、删除展示最新摘要再确认/最新名 Toast；单曲原位 Undo（离开关闭）/冲突、批量、空/缺失/加载失败重试/notFound 终态/持久化；不打断播放/不改队列/删歌单只删歌单与成员。测试：unit 9（+4）；Windows 集成新增 17，最终 50 passed + 2 skipped；Rust 61/pm_domain 111 回归。QA `qa-s105` 初始 0 P0/P1、P2×5/P3×5；P2 与 P3-7/8/9 修复后复核成立、无新 P0/P1/P2。**限制**：真实 HTTP/LAN 412/多端与真实用户曲库未验证（外部写入模拟）；失败注入仅创建/编辑 SQLite 触发器；Undo 无悬停/聚焦暂停且离页关闭；未知队列 track ID 保存提示通用；emoji 长度按 UTF-16；UI 保存中连点/focus-visible/部分 notFound 分支无自动化；加歌 gone 终态仍可勾选、队列快照在 `listPlaylists()` 之后取等 P3 |
| S1-06 | 播放页/心形/＋号加歌单（PC6） | **功能通过（带范围限制）** | 起点 `c749824`（S1-05 tag）；pc_core schema v5 `favorite_tracks`（无 FK、UTC 秒精度）+ 3 个 Store API（收藏列表/绝对设置/所属歌单集合；`invalidFavorite`；v1–v4→v5 迁移；pc_core **209 tests**，+13）；Flutter `FavoritesController`（乐观+串行写+最新失败回滚到最后持久化值）与 `TrackFavoriteButton`（语义 toggled/button，live 失败提示，成功重试只收自己的错误条）接入 NowPlaying/PlayerBar/AllSongs/Playlist 行并跨页/重启同步；沉浸 NowPlaying（渐变/大封面/一次性 220ms 入场，无歌词）+心形/添加到歌单；`AddToPlaylist` 弹层（顶部当前曲/搜索/名称+曲数/已添加禁用/无歌单引导与新建焦点/无结果清除/同弹层新建/默认名 `我的歌单 2…`/1–60/requestId 失败重试/点选立即加入+Toast/412 重载名称与成员态并重试/失败内联不关闭/保存中禁用+`正在添加…`/Esc 创建回列表保留搜索/取消回焦＋号/Tab closedLoop/标题语义）；不改队列/当前/进度/引擎，不重建播放页；心形焦点保持。测试：unit **15**（+6）、Windows 集成 **57 passed + 2 skipped**（新增 7：now_playing_favorites 3 + add_to_playlist 4）、Rust 61/pm_domain 111 回归；QA `qa-s106` 初始 **0 P0/P1**、P2×5/P3×6，lead 修复文档/语义/412 空列表错误与 P3 SnackBar/帧级禁用/tooltip，其余登记限制（见证据 §4）。**限制**：无歌词/在线匹配；收藏/最近页按计划留 S2-04；无 App ＋号；真实 HTTP/多端 412 未验证（同 Store 外部写入模拟）；触发器失败注入仅收藏 INSERT/DELETE 与歌单 UPDATE/INSERT；收藏 load 失败静默空集无重试（不知情反复点击可能误删旧收藏）；Tab 循环/语义/保存中挂起/动画帧未自动化；合成静音 WAV/真实 SQLite |
| S2-02 | 基础 EQ（共享规格+PC） | **功能通过（带范围限制）** | 起点 `08b7e5b`（S1-06 tag）；`pm_domain` 共享 EQ 规格 v1（10 段 RBJ peaking 31.25–16k/Q1.414/±12 dB/0.5；preamp −24..+12/0.5 自动/手动；8 预设 flat/pop/rock/classical/jazz/electronic/vocal/bass；bypass/dspActive；0 dB 段处理跳过但系数保留、f≥0.49×fs 恒等；参考 f64、容差 1e-6 系数/1e-4 输出）+ `testdata/dsp/v1/{spec,presets,vectors,manifest}.json` 19 黄金向量（1k 手动 +6 RMS 0.1442→0.2317、bypass 逐位、32k guard、96k）；**pm_domain 281 tests**（+170）。Rust `dsp.rs`+RenderState（EQ 在增益/削波前；load/成功 seek/set_eq 清状态；默认 bypass 逐位）+AudioEngine `set_eq`/`eq_active`（不重开流）+FRB `audioSetEq`/快照字段；**Rust 84 tests**（+23）、fmt/clippy 0、apps/pc/rust check 0。Flutter `state.eq` prefs（保留 sort/output/unknown）、Controller EQ 状态/串行应用/失败保留旧状态、设置页“音效”+`_EqDialog`（8 预设/10 段/自动或手动 preamp/恢复默认/开关/Esc 回焦/标题语义/输出设备读写 PC1 同一 prefs/失败 inline）；unit **17**（+2）、Windows 集成 **62 passed + 2 skipped**（新增 5：eq_settings 4 + eq_real_audio 1）、`pc-build.ps1` exit 0；QA `qa-s202` 见证据。**限制**：M1 范围不含简单三音色/M2 参数 EQ/夜听/ReplayGain/三档/自定义预设；App EQ 属 S3；无回环/听感“爆音”验证；黄金向量单声道；源=流采样率（无重采样）；EQ 在音量增益前；默认 enabled+flat=bypass、reset 会重新启用；prefs best-effort；初始化 setEq 失败仅记 eqError；滑块中间值逐个串行发引擎未节流 |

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
- PC 后续证据（带范围限制）：[工具链/FRB](../evidence/2026-12-25-pc-toolchain.md)、[P0 音频探针](../evidence/2026-12-25-pc-audio-probe.md)、[S1-01 曲库](../evidence/2026-12-25-pc-library-s1-01.md)、[S1-02 所有歌曲](../evidence/2026-12-25-pc-all-songs-s1-02.md)、[S1-03 播放队列](../evidence/2026-12-25-pc-playback-s1-03.md)、[S1-04 输出设备](../evidence/2026-12-25-pc-output-device-s1-04.md)、[S1-05 歌单](../evidence/2026-12-25-pc-playlists-s1-05.md)、[S1-06 播放页/心形/＋号](../evidence/2026-12-25-pc-now-playing-s1-06.md)、[S2-02 基础 EQ](../evidence/2026-12-25-pc-eq-s2-02.md)、[S1-07 未关闭状态](../evidence/2026-12-25-pc-s1-07-status.md)。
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
| 2026-12-25 | v1.5 | S1-05 歌单（PC7/PC8）功能通过（带范围限制）：pc_core schema v4 `playlists`/`playlist_items` 与 8 个幂等/版本化 Store API（总 196 tests）；Flutter 存为歌单 + 侧栏歌单组 + `PlaylistPage`（改名描述/加歌/单曲原位 Undo/批量/删除/412/notFound/加载重试/持久化）；unit 9、Windows 集成 50 passed + 2 skipped（新增 17）；QA `qa-s105` 0 P0/P1、P2×5/P3×5 已修/登记；下一步 S1-06 播放页/心形/＋号 |
| 2026-12-25 | v1.6 | S1-06 播放页/心形/＋号加歌单（PC6）功能通过（带范围限制）：pc_core schema v5 `favorite_tracks` + `listFavoriteTrackIds`/`setTrackFavorite`/`playlistIdsContainingTrack`（总 209 tests，+13）；Flutter FavoritesController/心形跨 NowPlaying/PlayerBar/AllSongs/Playlist、沉浸 NowPlaying、添加到歌单弹层（搜索/已添加/新建/412/失败/焦点）；unit 15（+6）、Windows 集成 57 passed + 2 skipped（新增 7）；QA `qa-s106` 初始 0 P0/P1、P2×5/P3×6 已修/登记；下一步 S1-07 真实 100+ 曲库日常验收与估算更新 |
| 2026-12-25 | v1.7 | S2-02 基础 EQ（共享规格+PC）功能通过（带范围限制）：pm_domain EQ 规格 v1/8 预设/19 黄金向量/参考实现（281 tests，+170）；Rust DSP/RenderState/AudioEngine/FRB（84 tests，+23；EQ 不重开流、默认旁通逐位）；Flutter `state.eq`/Controller/设置页 EQ 弹层/共享输出（unit 17，+2；集成 62 passed + 2 skipped，新增 5）；S1-07 外部门（真实曲库 1 天/远端 CI）未关闭，P2 剩余 S2-01/03/04/05；QA `qa-s202` 见证据 |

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

## 14. P1 / S1-04 输出设备（PC1）（2026-12-25 后续第六轮，约 16:15–17:40）

- **范围**：PC1 输出设备（WASAPI 共享模式）；不做 EQ 共享（S2-02 补）、真实物理热插拔、同名多端点真实设备。
- **Rust**：IMMDeviceEnumerator/IMMNotificationClient 活动渲染端点枚举、默认变化监听（`wasapi:<raw id>` 与 cpal 对齐，字段 name/adapter/container/isDefault，revision/listenerActive/error）；FRB `audioOutputSnapshot`；CLI `outputs`/`output-watch`；**Rust 61 tests**（+11）。
- **Dart**：`OutputSelection`（follow 不保存 ID/explicit ID+name+container）、`OutputSnapshot`、`OutputMonitor`+`FrbOutputMonitor`；`library_view.json` 输出偏好合并（保留未知键、串行写、temp+rename、损坏回退 follow、空名称显式保持绑定）；`PlaybackController` follow 默认自动切流、显式切换 busy/失败回滚、掉线暂停不 fallback、同 ID 回插仅恢复绑定、同名不同 ID 不绑定、启动不可用不建流、改选清不可用但不自动播放；设置页“输出设备”弹层（首项不可用、跟随动态默认/无设备、`name · adapter`+默认后缀、同名 container/id 消歧、Esc/回焦、busy 禁用）。
- **验证/QA**：Flutter unit 5、Windows 集成 33 passed + 2 skipped；真实 COM 枚举 6 个活动端点、真实显式切换 HECATE GM500、opt-in 真实 Windows 默认变化 revision 0→1→2 且引擎跟随/恢复并保留进度；QA `qa-s104` 发现 P1（follow 回滚后卡旧默认）+ P2×2 + P3，lead 已修（follow 不变式/连续两次无默认才暂停/busy try-finally/成功清错误/dispose guard/串行 prefs/空名称绑定）并加回归，QA 复核无新 P0/P1。**限制**：真实物理掉线/回插、真实同名多端点、真实失败注入/启动不可用未验证；掉线由假 monitor 覆盖；COM 回调只增 revision，Dart 250ms 轮询；真实默认切换 helper 用未公开 IPolicyConfig（opt-in、恢复默认）。证据：[S1-04 输出设备验证](../evidence/2026-12-25-pc-output-device-s1-04.md)。

## 15. P1 / S1-05 歌单（PC7/PC8）（2026-12-25 后续第七轮，约 17:40–18:45）

- **范围**：PC7/PC8；不做 S1-06 心形/＋号/正在播放改造、侧栏新建、最近/收藏页、App 歌单/离线只读、真实 HTTP/LAN/多端 412、歌单拖拽排序。
- **pc_core schema v4**：`playlists`/`playlist_items`（名称/描述 trim 校验、version、create_request_id UNIQUE 幂等、成员 position/track_id、FK playlist→items CASCADE、无 tracks FK 保留缺失/库外 ID）；8 个 Store 歌单 API；`PlaylistConflict`/`notFound`；**pc_core 196 tests**（+28）。
- **UI**：队列“存为歌单”（默认名避重、队列去重、重复提示、名称 1–60/描述 0–300、失败留输入重试、保存中防重复、成功 Toast+查看、不打断播放）；侧栏歌单组与 `PlaylistPage`（播放全部/行播放、添加歌曲搜索多选/已添加置灰/勾选顺序追加、编辑 412 重载/重试/未保存确认、单曲移除+原位 Undo/冲突、批量选择移除、删除二次确认+412 最新名称摘要、空/缺失/加载失败重试/外部删除、持久化）；Undo SnackBar 6 秒、离开歌单即关闭。
- **验证/QA**：Flutter unit 9、Windows 集成 50 passed + 2 skipped（新增 17）；QA `qa-s105` 初始 0 P0/P1、P2×5/P3×5，lead 修复 P2（Undo 离开关闭、加歌 412 取消刷新、删除 412 最新版再确认/最新名 Toast、notFound 终止重试、加载失败重试/重置）与可落地 P3，QA 复核无新 P0/P1/P2。**限制**：真实 HTTP/LAN/多端 412 未验证（同 Store 外部写入模拟）；SQLite 触发器失败注入仅创建/编辑；Undo 无悬停/聚焦暂停；未知队列 track ID 存歌单给通用失败；长度按 UTF-16 code units；收藏/离线下载尚不存在。证据：[S1-05 歌单验证](../evidence/2026-12-25-pc-playlists-s1-05.md)。

## 16. P1 / S1-06 播放页、心形（本地收藏）与＋号加歌单（PC6）（2026-12-25 后续第八轮，约 18:45–19:40）

- **范围**：PC6/本地收藏/＋号加歌单；不做收藏/最近页（S2-04）、歌词/在线匹配、App ＋号/在线歌单、真实 HTTP/LAN/多端 412。
- **pc_core schema v5**：`favorite_tracks(track_id PK, created_at)` 无 tracks FK；`listFavoriteTrackIds`/`setTrackFavorite`/`playlistIdsContainingTrack`；v1–v4→v5 迁移；**pc_core 209 tests**（+13）。
- **UI/控制器**：`FavoritesController` 乐观更新+单链串行+最新失败回滚；`TrackFavoriteButton`（语义 button+toggled、liveRegion 失败、不抢焦点）接入 NowPlaying/PlayerBar/AllSongs/Playlist 并跨页/重启同步；沉浸 NowPlaying（渐变/封面/一次性 220ms 入场、无歌词）+心形/添加到歌单、单模式按钮/transport/进度/音量；添加到歌单弹层（搜索、名称+曲数、已添加禁用、空态引导、无结果清除、同弹层新建/默认名避重/1–60/请求 ID 重试、点选立即加入+Toast、412 刷新/重试、失败 inline 不关闭、保存中禁用+正在添加、Esc/取消/回焦＋号、Tab closedLoop）；不打断播放/队列/引擎调用，心形/弹层不重建 NowPlaying State。
- **验证/QA**：Flutter unit 15（+6）、Windows 集成 57 passed + 2 skipped（新增 7：now_playing_favorites 3 + add_to_playlist 4）；QA `qa-s106` 初始 0 P0/P1、P2×5/P3×6，lead 修复 P2 文档/语义/空态错误/SnackBar 等，QA 快速确认无新 P0/P1/P2（pc_core README 最终合并 lead 自查）；**限制**：无歌词/在线匹配；收藏/最近页留 S2-04；无 App ＋号；真实 HTTP/多端 412 未验证；失败注入仅收藏 INSERT/DELETE 与歌单 UPDATE/INSERT；收藏 load 失败静默空集无重试；Tab 循环/保存中挂起/动画帧/读屏全量未自动化；素材为合成静音 WAV+真实 SQLite。证据：[S1-06 播放页/心形/＋号验证](../evidence/2026-12-25-pc-now-playing-s1-06.md)。

## 17. P2 / S2-02 基础 EQ（共享规格+PC）（2026-12-25 后续第九轮，约 19:40–20:35）

- **起点与范围**：`08b7e5b`（S1-06 tag `pc-s1-06-2026-12-25`）；M1 基础 EQ（10 段 RBJ peaking、preamp/headroom、8 预设、bypass）；**S1-07 未关闭**（真实个人 100+ 曲库 1 天、真实曲库演示走查、远端 CI 属所有者/外部条件，见 [S1-07 状态](../evidence/2026-12-25-pc-s1-07-status.md)）；不含简单三音色（archive v1.3 草案）/M2 参数 EQ/夜听/ReplayGain/三档 UI/自定义预设/App EQ（S3）。
- **共享规格（`pm_domain`）**：`lib/src/dsp/eq_dsp.dart` 单一真源；31.25–16k/Q1.414/±12 dB/0.5 步进；preamp −24..+12/0.5、自动 = −max(0, 各段最大增益)、手动覆盖；bypass = !enabled || (preamp=0 且全 0)、`dspActive=!bypass`；处理 input→preamp→band0..9；f≥0.49×fs 段恒等/跳过；0 dB 段处理跳过但系数仍按 RBJ；参考 f64、系数 1e-6 相对/输出 1e-4 绝对、bypass 逐位；`testdata/dsp/v1/{spec,presets,vectors,manifest}.json`（19 个 JSON 内联 64 帧单声道 case；含 1k 手动 +6 RMS 0.1442→0.2317、32k guard、96k、extremes；manifest SHA-256）；**与 archive §4.9.1 的 WAV/立体声/多采样率向量格式不同**（S2-02 冻结时的有意简化，已登记限制）。**pm_domain 281 tests**（+170；fixtures 23/settings 81/dsp 45/vectors 21）、format/analyze 0。
- **Rust/FRB**：`native/rust_core/src/dsp.rs`（EqSettings 校验、RBJ 系数、EqProcessor 直接 I 型每声道 10 段+preamp、0 dB/Nyquist 处理、状态重置、prepare/process 安全直通）；`RenderState` 在声道映射后/增益与削波统计前应用 EQ，load_track/成功 seek/set_eq 清状态（失败 seek 不清），默认 flat bypass 逐位；`AudioEngine::set_eq` 经 `EngineCommand::SetEq` 更新 worker+活跃 RenderState，不重开流/不动位置/增益/计数，跨会话保留；快照 `eq_active`；FRB `audioSetEq`。**Rust 84 tests**（+23：dsp 13/playback 7/engine 3）、fmt/clippy 0、apps/pc/rust check 0。
- **Flutter/UI**：`state.eq` prefs（保留 sort/output/unknown；损坏回退 flat；默认不写盘）；`PlaybackController` 初始化读并 `backend.setEq`（失败仅记 `eqError`）、串行 EQ 操作先引擎成功再改状态/落盘、失败保留旧状态+inline `均衡器设置失败，请重试。`、滑块实时 persist=false/释放 true、不重开流/不改队列；设置页“音效”区+`_EqDialog`（8 预设 chips、开关、10 段 Slider、preamp Slider+自动 chip、恢复默认/完成/关闭、Esc/回焦、初焦开关、标题语义、inline 错误、输出设备读写 PC1 同一 prefs）；`FakeAudioBackend.eqCalls` 独立不污染旧 transport `calls`。**unit 17**（+2）、Windows 集成 **62 passed + 2 skipped**（新增 5：eq_settings 4 + eq_real_audio 1）、`pc-build.ps1` exit 0。
- **QA/限制**：独立只读 `qa-s202` 最终 0 P0/P1；P2 为向量格式偏离/1k 与无爆音证据口径、P3 为 Rust 步长 1e-9 容差/`prepare(channels=0)`/初始化失败后同值不重推与 Dart 边界差异；均已登记证据 §4/§7。两次全量失败（S1-03 tooltip 时序、EQ prefs 轮询竞态）均为测试加固，产品代码未改；最终全量 62 passed + 2 skipped。**限制**：App EQ 属 S3；无回环/人耳频响与“爆音”听感验证（仅黄金向量/样本级/引擎不重开流/无 NaN）；向量单声道/无 WAV/无静音/无立体声；源=流采样率（无重采样）；EQ 在音量增益前；默认 enabled+flat=bypass、reset 重新启用；prefs best-effort；初始化 setEq 失败仅记 eqError；滑块中间值逐个串行发引擎未节流；测试素材合成静音 WAV/假后端/假 monitor/真实 SQLite，不是用户真实曲库。证据：[S2-02 基础 EQ 验证](../evidence/2026-12-25-pc-eq-s2-02.md)。
- **下一步**：S1-07 外部门由所有者补真实曲库 1 天/远端 CI；P2 继续 S2-01（APE/Opus sidecar）、S2-03（写回/身份探针）、S2-04（PC 补齐/性能/收藏最近页）、S2-05（片末验收/S3 契约）；App EQ 在 S3 按本共享规格/向量实现。

## 18. 第 9 轮 S2-03 写回/身份探针中断记录（2026-12-25 20:59，用户要求停止；未完成）

- **停止与状态**：用户于 2026-12-25 约 20:59（Asia/Shanghai）要求停止任务并进行记录。S2-03 **未完成、未验收、未提交、未打 tag**；S2-02 代码提交仍为 `918a834`（tag `pc-s2-02-2026-12-25`），本次仅追加文档记录提交（不含 WIP）；持久 goal 已 pause（revision 5，roundsStarted 9/20，phase paused/disarmed，未标 complete）。S1-07 仍未关闭；S2-01/S2-04/S2-05 未开始。
- **WIP 文件（未提交）**：`native/rust_core/Cargo.toml`（+[[bin]] `pm-writeback-probe`、windows `Win32_Storage_FileSystem` feature，无新 crate）；`native/rust_core/src/bin/writeback_probe.rs`（93,061 B；自实现 SHA-256、`FILE_ID_INFO`、`ReplaceFileW`、`MoveFileExW`、journal/fake DB、`run`/`recover`/`rename-tests`/`replace-failure-tests`/`identity`、1175–1177 映射与 4 个 bin 单测；已 fmt/编译）；`native/rust_core/tests/writeback_probe.rs`（60,361 B；12 个集成测试，真实子进程 abort/超时/临时目录清理）。未改生产 lib/playback/engine/app、apps/pc、pm_domain；子代理未写 README/最终证据日志、未提交。
- **门禁截至停止**：改动前 `cargo test --offline` **84 passed**；probe 构建成功、fmt 曾成功；最后一次 `cargo test --offline --test writeback_probe` **11 passed、1 failed**（`cross_volume_move_fails_with_17_and_cross_volume_backup_observes_1175`：测试在 recovery/清理后读取 temp 报 NotFound；随后仅改测试为核对 JSON 快照，**修正后未重跑/未 fmt/未验证**）；未跑完整 cargo test（预计 84+4+12=100 未确认，bin 4 单测未实际执行）、未跑 clippy、未独立 QA、未提交。
- **停止前观察（WIP 初步，非验收）**：ReplaceFileW 成功时目标 FileID 变为替换文件 FileID（`f28d05…`→`f48d05…`）、backup 保留原内容/原 FileID、temp 消耗；检查点 A（替换后 DB 前真实 abort）recover→`rolled_forward`（DB 1→2、再次 recover `already_terminal`）；检查点 B（DB 提交后清理前 abort）recover→`completed_after_db_commit`（DB 2→2 不重复 +1）；unknown target+原 backup→`rolled_back_from_backup`、`failed_original_intact`、`redid_db_commit`、`recovery_failed` 分支在 11 通过那轮通过；`std::fs::rename` 会覆盖已存在目标，`MoveFileExW(flags=0)` 拒绝（183 ERROR_ALREADY_EXISTS），同卷改名成功、跨卷失败 17 ERROR_NOT_SAME_DEVICE；失败场景实际观察 2/32/32/5/0/1175（1176/1177 未实际触发，仅映射+未运行单测）。详见 [S2-03 WIP 记录](../evidence/2026-12-25-pc-s2-03-wip.md)。
- **已知偏差/待复核**：安全优先（DB 新但目标原/未知、finalizing 未知目标→recovery_failed 保留文件）；人工 `failed_original_intact` 场景 FileID 可能仍为替换文件 ID（正常崩溃点不可达）；`run` 拒绝覆盖非终态 journal；跨卷 backup 返回 1175 为本机观察、测试硬编码需复核；`.personal-music-incoming` 扫描排除属 S4 未实现；fake DB 为 JSON 非 SQLite/WAL，未做 lofty 写回、SMB/UNC、断电级故障；WIP 代码较大未 QA。
- **恢复步骤**：重跑 fmt/完整 cargo test/clippy；确认/修复 `cross_volume...` 与 1175 断言；补 README/JSON 契约/恢复表/最终 probe 日志；独立只读 QA；证据定稿（替换或追加 WIP 记录）；更新计划/技术决策/根 README；通过后再提交/tag `pc-s2-03-2026-12-25`。本次只记录文档，WIP 三文件原样未提交。

## 19. 第 10 轮：S2-03 收尾与 S2 并行推进（2026-12-28 10:15 起，进行中）

- **用户指令与统筹**：用户要求查看开发计划、开发记录后按计划完成剩余开发；主会话统筹，以多角色 agent 完成，每环节由主会话集合信息后判定；第一阶段做到什么程度由主会话按进度决定；及时更新开发记录。主会话（lead）继续 PC-first 工作流：先收口 S2，再推进 P3；S1-07 外部条件保持未关闭，原始 S0 不追认通过。
- **S2-03 收尾（提交 `e0726a8`，切片 tag `pc-s2-03-2026-12-28`）**：`s2-03-finisher` 完成 WIP 收尾：修复 clippy `manual_range_patterns`、新增 2 个安全优先分支集成测试（集成 14，总 **102 tests**：lib 84 + bin 4 + 集成 14 + doc 0）、实际运行 identity/run/检查点 A/B/recover/rollback/recovery_failed/rename-tests/replace-failure-tests 并保存 [s2-03-probe-run.log](../evidence/s2-03-probe-run.log)；补 native/rust_core/README.md 的 S2-03 节与 [最终证据](../evidence/2026-12-28-pc-s2-03-writeback.md)。独立只读 QA `qa-s203` 复跑 fmt/clippy/102 tests 并在全新 D:/E: 目录重跑探针，结论 **有条件通过：0 P0 / 0 P1 / 3 P2 / 6 P3**，不阻塞提交（报告：[S2-03 QA](../evidence/2026-12-28-pc-s2-03-qa.md)）；P2 为缺第二卷时跨卷测试静默 return、恢复过程崩溃幂等未验证、journal 绝对路径无边界校验，均转 S4-03 设计前置。lead 修正文档措辞（MoveFileExW 的 183/17 不归入 ReplaceFileW 失败码、覆盖声明、.gitignore 说明），`.gitignore` 增加 `!docs/evidence/*.log` 后提交。限制：探针 fake JSON DB 非 SQLite/WAL、无 lofty/真实音频、非原子/仅进程 abort 检查点、1176/1177 未实际触发、跨卷 1175 与 `std::fs::rename` 覆盖为本机观察、无 `.personal-music-incoming` 扫描排除、无远端 CI。
- **S2-04 pc_core（已完成，待 UI 与组合验收）**：`s2-04-core` 交付封面 128/256/512 变体缓存与回退/`pruneUnreferencedCovers`/`albumCoverFilePath`、schema v6 `recent_plays` 与 `recordRecentPlay`/`listRecentTrackIds`/`listRecentTracks`/`clearRecentPlays`（`invalidRecent`）；新增 `image 4.15.1`（MIT，连带 archive/posix MIT、ffi BSD-3，无 GPL）；**pc_core 224 tests**（+15）、format/analyze 通过，lead 独立复跑 224 passed；3000 首性能基线 [JSON](../evidence/2026-12-28-pc-s2-04-performance.json)（合成小文件/假 reader）：首扫 1.62 s、排序首页 p50 0.65–2.14 ms/末页 0.96–1.77 ms、搜索查询 p50 1.03–2.48 ms、locate 0.17–2.21 ms、listAlbums p50 28.5 ms、loadManualOrder 35.4 ms、saveManualOrder p50 88.6 ms、v5→v6 迁移 6.4 ms。待办：`s2-04-ui`（收藏/最近页、播放记录、封面变体、测试）与组合 QA/提交。
- **S2-01 阶段一（sidecar 构建，待定稿验收）**：`s2-01-builder` 用 MSYS2 从固定源码构建 FFmpeg 9.1 LGPL-only sidecar（`--disable-gpl --disable-nonfree --disable-version3`，仅 ape/opus 解码、ape/ogg demux、f32le/s16le/wav 输出、file/pipe 协议）；静态 `ffmpeg.exe` 2,935,296 B + `ffprobe.exe` 2,712,064 B 位于 `D:\toolchains\ffmpeg-sidecar`，含静态库/头文件/链接脚本/源码/configure/许可证/可复跑脚本。最终版本/哈希/测试/许可证标识以 builder 证据定稿为准；阶段二 `s2-01-integrator` 正在接入 native/rust_core 路由与真实 APE/Opus 播放/seek。
- **P3 并行预研（未验收）**：`pc2-update-core` 实现纯 Dart `packages/pm_update`（SemVer、固定 GitHub Releases、平台资产匹配、状态/冷却/重试/限流、每版本一次提醒）；`compliance-dev` 编写可复跑 SBOM/第三方声明生成器与学习/免责/隐私/许可法律文本。两者均在进行中，未纳入任何完成判断。
- **结论与下一步**：本轮至今 **S2-03 通过（有条件/带限制）**；S2-04 pc_core 通过 lead 独立回归但 UI/组合验收未完成；S2-01/S2-04/S2-05 未完成，S2/P2 退出门未关闭；S1-07 外部条件仍未关闭。下一步依次收口 S2-04 UI、S2-01 接入、S2-05 片末评审，再推进 P3（PC2 更新 UI、PC9 上传目录/协议、S4-03 写回、发布合规）；新增切片在完成证据与 QA 前不宣称通过。
- **11:30 进展（仍在进行中）**：S2-01 阶段一/二完成待 QA 与提交——sidecar 26/26 验证通过，Rust 路由接入后 `cargo test --offline` **115 passed + 4 ignored**（设置 `PM_FFMPEG_SIDECAR` 后 4 个真实 sidecar 测试通过），真实 APE/Opus 解码与 CLI WASAPI 播放/seek 通过（证据：[sidecar 构建](../evidence/2026-12-28-pc-s2-01-ffmpeg-sidecar.md)、[Rust 解码/播放](../evidence/2026-12-28-pc-s2-01-ape-opus.md)）；独立 QA `qa-s201` 进行中。S2-04 pc_core+UI 完成待 QA 与提交——pc_core **224 tests**、3000 首性能基线；UI 新增收藏/最近页与播放记录，Flutter analyze 0、单元 17、Windows 全量集成 **69 passed + 2 skipped**（新增 7；开发自报，QA `qa-s204` 正在复核/复跑）；两份证据：[pc_core 性能](../evidence/2026-12-28-pc-s2-04-performance.json)、[UI 证据](../evidence/2026-12-28-pc-s2-04-ui.md)。P3 预研：`pm_update` **110 tests** 与首版合规材料（324 组件、Dart/Rust 依赖、FFmpeg 9.1 LGPL 材料）完成；独立 QA `qa-p3prep` 结果：pm_update **0 P0/0 P1/3 P2/10 P3**（限流下手动检查语义、README 重定向指引、dispose/定时/时钟/旧持久化边界）不阻塞 UI 接入；合规材料 **0 P0/1 P1/5 P2/8 P3**（P1=Android Gradle/Media3 FFmpeg 扩展未覆盖，保留为 S5 阻塞；P2=SBOM CycloneDX 1.5 schema 的 Unicode-3.0 错误、FFmpeg 未入 SBOM components、FFmpeg 校验仅信 manifest、privacy 过度承诺、README/证据不完整），已开 task-14/15 修订。P3 设计：`docs/design/pc9-upload-design.md` 与 `docs/design/tag-writeback-design.md` 完成，建议 PC9 与写回共用一次 schema v7 迁移、`library_store.dart` 单一 owner、扫描格式集合需与解码（ape/opus）对齐；尚未实现。
- **下一步（更新）**：等待 qa-s201/qa-s204 结论并处理 P0/P1；提交 S2-01 与 S2-04 切片；执行 S2-05 片末评审（含契约冻结/扫描扩展缺口）；然后启动 P3：PC2 UI（task-13）、PC9-A（v7 数据/目录/入库）与 PC9-B（Rust 文件原语/FRF 薄层）、WB-B（lofty 写回验证）等；Android Gradle/Media3 FFmpeg 与 S1-07 外部条件保持未关闭。
- **11:42 进展（独立 QA 结论与提交）**：S2-01 阶段一/二已提交 `41f6b6b`；独立 QA `qa-s201` 结论：阶段一/二**有条件通过**，S2-01 整体**未完成/不通过**（P0×0、P1×1、P2×3、P3×10）：P1-1 为 PC 曲库扫描 allowlist/文件选择器仍只认 mp3/flac/wav，产品主路径无法收录 APE/Opus（阶段二未改 apps/pc/pc_core）；P2-1 Ogg Opus 尾截断（丢 EOS）可静默成功（1–5000 B 尾裁→47,688 帧、exit 0），P2-2 sidecar 输出/内存无上限，P2-3 打包/启动版本+哈希探测未做；QA 另独立复核 stage1 26/26、relink 哈希一致、Rust 115 passed + 4 ignored（--ignored 4/4）、真实解码/seek 与证据一致。[QA 报告](../evidence/2026-12-28-pc-s2-01-qa.md)。S2-04 已提交 `d8af3d4`；独立 QA `qa-s204` 结论：**有条件通过**（P0×0、P1×0、P2×3、P3×5），pc_core 224 / apps unit 17 / 新集成 7 由其亲跑，另抽跑 10 个既有集成文件 32 passed（合计 39/71；全量 69+2 仍为开发者自报）；P2-1 生产未调用 prune（封面只增不减）、P2-2 收藏页首载/重试与外部新增收藏竞态（旧 load 覆盖新行）、P2-3 取消收藏失败恢复后无错误提示；性能 JSON 可复现（首扫 1.502s 等）。[QA 报告](../evidence/2026-12-28-pc-s2-04-qa.md)。已开 task-16（s2-01-fix-core：扫描扩展 APE/Opus、Ogg EOS、内存上限、sidecar 打包/pinned 哈希、封面路径校验）与 task-17（s2-04-fix-ui：收藏竞态/错误提示/prune 接线/文件选择器/APE·Opus 集成测试）并行修复；修订完成前 S2-01/S2-04 均不记为最终通过。
- **下一步（更新 11:42）**：等待 task-14/15/16/17 修订完成；合并后复审并提交修复，再执行 S2-05 片末评审（含契约冻结与扫描扩展确认）；随后启动 PC2 UI（task-13）、PC9-A/PC9-B 与 WB-B 等。S1-07、Android Gradle/Media3 FFmpeg 与 S5 合规缺口中已确认不可本轮关闭的项保持未关闭。
- **12:13 进展**：task-14（pm_update 126 tests，lead 独立复跑 126 passed）、task-15（合规修订：SBOM 325 组件/FFmpeg 校验/隐私收紧；S5-02 仍未完成：Android Gradle+Media3 FFmpeg 扩展缺口 P1、根 README/下载说明未做等如实保留）、task-16/17（S2-01/04 QA 修复）均已完成并提交：`b9df15e`（pm_update）、`e0260e0`（releases 合规材料）、`e43cc50`（PC9/S4-03 设计）、`1582578`（核心修复：扫描 .ape/.opus、Ogg EOS、内存上限 1 GiB、sidecar pinned SHA-256/占位打包脚本、封面路径边界）、`7468dd3`（UI 修复：收藏竞态/失败提示/扫描后 prune、文件选择器 APE/Opus、产品路径集成测试）。lead 独立复跑：Rust fmt/clippy 0、`cargo test --offline` **128 passed + 5 ignored**、`--ignored` **5 passed**、pc_core 228 passed/analyze 0；实现者报告 UI analyze 0/unit 17/favorites_recent 11/ape_opus_playback 1（真实 sidecar；未设 env 时显式 skip）/部分既有集成通过。**尚未做**：修复后 Windows 全量集成（等待 PC2 UI 完成后由 lead 统一跑）、`pc-build.ps1` 真跑与 bundled sidecar 验证、S2-01/S2-04 修复的独立复审（可由 lead 抽查/或 QA 快速复核）。
- **12:13 并行进行中**：task-13 pc2-ui（关于/更新/法律页接入与首次说明）；task-18 PC9-A（pc_core schema v7 共用迁移/上传存储与目录校验/扫描排除/ingest）；task-19 S2-05 契约冻结与状态盘点（只读草案）；task-20 PC9-B Rust 原语（fs_ops/upload_probe，暂不含 FRB）。下一步：等它们与全量集成结果；完成 S2-05 文档/README/记录与切片 tag，再接入 PC2 提交、PC9-C（上传 HTTP/服务）及 S4-03（WB）实现。
- **12:51 进展**：`35ae2e7` PC2 UI（关于/更新/首次说明/4 条离线法律文档；unit 30、about_update 10、受影响既有集成通过；全量 86 待 lead）；`8960ce6` PC9-A（schema v7 共用迁移含 upload/tag 表、上传目录/任务/ingest/扫描排除；pc_core **275 tests**，lead 复跑 275 passed；修正了测试对系统 TEMP 位于 AppData 的隐式依赖）；`671c1d7` PC9-B（Rust fs_ops/upload_probe，**149 passed + 5 ignored**，跨卷/ReplaceFileW/junction 实测）；`daaf0d8` Windows 打包准备（Inno Setup 7.1.1 安装 D 盘并经官方 digest/签名核对；package-windows.ps1/personal-music.iss/版本注入方案/随包合规材料；合成干跑，真实 Release 构建与安装未做）；`2bb0294` S2-05 共享契约冻结草案/状态盘点 + lead 执行口径（lyrics 不入 V1、.ogg 拒绝、token 仅内存、apiVersion 首变更时升 s2-05、S3 服务边界等）。`docs/design/pc9-upload-design.md` 与 `tag-writeback-design.md` 已提交。进行中：PC9-C（UploadService + 5 个 HTTP 端点 + pm_contract；task-24）、PC9 FRB 桥接（fs_ops/upload_probe API + UploadPlatform 适配器；task-23）、WB-B（lofty tag_write/tag_encoding/能力矩阵；task-22）。**S2-05 关闭前置**：修复后全量 Windows 集成（现静态 86 项）、`scripts/pc-build.ps1 -Release` 真实构建与 bundled sidecar 验证、修复提交复验（lead 已复跑 Rust 128+5/ignored 5 与 pc_core 228/275，尚需全量与构建）。
- **下一步（12:51）**：等待 PC9-C/FRB/WB-B 完成并验收；合并后跑全量集成 + pc-build → 更新 S2-05 判定/记录/tag；随后 PC9-D 设置/任务 UI、PC9 FRB 注入与真实上传故障注入验收；WB-A Dart 写回服务（依赖 v7 与 WB-B 能力矩阵）；最终 Windows Release 打包/安装演练与 S5 合规缺口（Android 依赖、根 README/下载说明、发布资产 SHA256SUMS 等）另行记录。
- **13:35 S2 收口与 P3 进展**：
  - **S2-05 lead 判定：有条件通过（PC-first P2 范围），S2 片在 PC-first 范围收口**。依据：① 独立干净 worktree `D:\toolchains\cache\pm-s2-final` @`35ae2e7`（含 S2 修复+PC2 UI）从 `P:\apps\pc` 数据/夹具环境运行全量 Windows 集成：**84 passed + 2 skipped（opt-in）全部通过、exit 0**，日志 `D:\toolchains\cache\logs\s2-final-full-integration.log`（环境 `PM_FFMPEG_SIDECAR=D:\toolchains\ffmpeg-sidecar\bin`、`PM_BIG_LIBRARY_ROOT=P:\apps\pc\build\pm-big-library`、`PM_PC_DATA_DIR=D:\toolchains\cache\pm-s2-final-data`）；② 真实 Release 构建 `D:\toolchains\cache\pm-s2-build2` @`a913f39`（含 PC9-A/B、PC2、packaging；`scripts\pc-build.ps1 -Drive Q: -Release -PmVersion 0.4.0 -PmBuild 4`）**exit 0**：`personal_music_pc.exe` FileVersion/ProductVersion **0.4.0+4**，`ffmpeg/` 含 ffmpeg.exe/ffprobe.exe/manifest.json/SHA256SUMS.txt，sidecar 哈希与 pinned 一致（ffmpeg 88fae6…d52ee、ffprobe 263767…26a1d）；③ 修复复验：lead 独立跑 Rust 128+5/ignored 5、pc_core 275、WB-B 173+5/ignored 5；全量集成覆盖 S2-01/S2-04 修复与 APE/Opus sidecar 集成（实现者自测 + 全量+lead 复跑替代独立 QA 复审）；④ S2-05 契约冻结草案与状态盘点已提交 `2bb0294`，lead 口径见文档。**未关闭项**：S3-02 库/歌单/生产流 HTTP 与 `pm_client`/内嵌服务未实现（S3 只有 S3-05 EQ 可直接开工，S3-01 需队列 JSON 向量，S3-02/03 需先补契约）；PC V1 全量自测待 P3；S1-07 外部条件仍开放；S2-01 真实用户/真实设备未验证，S2-04 真实用户验收未验证；Android/App 暂缓。
  - **已提交（按序）**：`2bb0294` S2-05 文档；`671c1d7` PC9-B（Rust 149+5）；`35ae2e7` PC2 UI（unit 30/about_update 10）；`daaf0d8` Windows 打包准备（Inno 7.1.1、package-windows.ps1/.iss/版本注入方案/合规随包；合成干跑）；`8960ce6` PC9-A（v7/上传底座；pc_core 275）；`f3d23cb` WB-B（Rust tag_write/tag_encoding，173+5）；`329fe64` PC9 FRB 适配（集成 6 项）；`1578937` WB FRB API（Rust 19 tests）；`a913f39` pc-build subst 盘修复（真实 Release 构建验证）。工作区进行中：PC9-C（UploadService/HTTP/pm_contract；86KB+ 服务+测试）、WB-A/WB-C/WB-D 未开始、PC9 UI 未开始。
  - **人日估算更新**：本轮以多角色代理在同日并行完成 S2 余项与多项 P3 准备，无法把 AI 墙钟时间折算为计划的人日估算；不伪造人日数字。剩余 P3 工作清单与门禁见 PC 优先计划 §3.3 与 `docs/evidence/2026-12-28-pc-s2-05-status.md`，S3 完整（含 App）仍受所有者“App 延迟”决定影响。
- **下一步（13:35）**：PC9-C 完成后提交并跑干净全量集成（验证 v7/接口回归）；启动 PC9-D 设置上传目录/任务列表 UI 与 WB-A Dart 写回服务（pc9-a-core 继续）→ WB FRB 适配器 → WB-C 故障注入 → WB-D HTTP；PC9 UI 与 WB 完成后跑更新后的全量集成 + 发布打包/安装/升级演练；S5 合规（Android Gradle/Media3 FFmpeg、根 README/下载说明、release 重新生成/--strict）继续；S1-07/Android 保持未关闭。
