# personal-music

Windows 桌面端 + Android App 的本地优先音乐库/播放器：PC 管理本地曲库并作为唯一数据源，Android 通过自己的局域网连接 PC，播放远程曲库、管理歌单、播放本机音乐并从 PC 写回标签。项目无账号、无云同步、无项目服务器、无遥测。

> 当前阶段：**PC-first：P2（S2 PC 完整与写回预检）进行中**——P0 音频探针通过（带限制），S1-01..S1-06 完成（带范围限制），S2-02 基础 EQ 与 S2-03 写回/身份探针通过（S2-03 有条件/带明确限制，2026-12-28，提交 e0726a8）；**S1-07 未关闭**（真实个人 100+ 曲库 1 天、远端 CI 等外部条件）；**S2-01 sidecar 已构建待 Rust 接入验收、S2-04 pc_core 完成（224 tests）待 UI/验收、S2-05 未做**；P3 预研（PC2 更新核心、合规材料）并行进行；状态与限制见 [开发记录 §19](docs/开发记录/README.md)。所有者要求 App 测试延后、先完成 PC 端开发；原始 S0 的 Android 真机/LAN 端到端仍未验收。仓库尚无正式发布物；任何未完成的能力都以[开发记录](docs/开发记录/README.md)为准，不把原型或编译通过当作真实验收。

## 当前进展（2026-12-25）

- 本地基线、MIT License、计划/PRD/开发记录已入库；远端推送因认证与网络阻塞，未完成。
- 工具链：Flutter 3.50.4 / Dart 3.14.4、JDK 17、Android SDK 36、Rust 1.101 MSVC 已落 D 盘；**VS Build Tools 2022（MSVC 14.44 / Windows SDK 10.0.26100 / CMake 3.31.6 / Ninja 1.12.1）已通过 UAC 安装，`flutter doctor` Windows 项绿色**；无 Android 真机。
- 可复核探针：Dart LAN 配对/Range 服务与 PC 曲库（pc_core 209 项测试：S0 92 + S1-01 25 + S1-02 36 + S1-03 15 + S1-05 28 + S1-06 13；pm_domain 281 项队列/四模式/EQ 规格测试；真实 CLI HTTP 冒烟，含 HEAD 句柄修复）、Rust 解码/WASAPI 输出与元数据/输出端点/EQ DSP（84 项测试：61 既有 + 23 S2-02 EQ；默认端点真实输出、混合采样率切歌、30 分钟长稳）；Android 骨架产出 arm64 debug APK（Kotlin 12 项测试、签名/16KB 对齐核验），但未在真机运行。
- PC 端 P0：FRB 2.13.0 + `AudioEngine` + 探针 UI 已接通；Windows debug 构建成功；集成测试通过（设备枚举、加载/播放/暂停/seek/下一首/停止）；真实系统音频 44.1→48→96→44.1 序列通过；新引擎 30 分钟长稳 1,800.1 s、0 流错误。限制：30 分钟用合成夹具、真实 96k 为离线派生、未做物理可闻/回环/人耳独立确认。证据见 [PC 音频探针验证](docs/evidence/2026-12-25-pc-audio-probe.md)。
- PC 端 S1-01：曲库扫描/身份/SQLite 完成（带限制）——lofty 元数据/封面 + FRB；drift 曲库（roots/tracks/scan_runs）与稳定 UUID；Flutter 音乐库主页面（添加文件夹、手动重扫、曲目列表/封面/缺失标记）；`sqlite3_flutter_libs 0.5.42` 打包 SQLite DLL；Rust 46 / pc_core 117 / Flutter 集成 6 项通过；120 文件真实录音派生库扫描 + 重扫 ID 稳定 + 缺失/恢复 + 嵌套根拒绝。限制：120 文件为 4 段 Windows 系统音频派生（非用户真实曲库）；身份按 root+相对路径 (非 FileID)；无搜索/排序/队列接入。证据见 [S1-01 曲库验证](docs/evidence/2026-12-25-pc-library-s1-01.md)。
- PC 端 S1-02：所有歌曲规范页/排序/搜索/分页/当前曲定位/改序/基本专辑功能通过（带范围限制）——pc_core schema v2 与 7 排序/拼音自然数字键/键集分页/手动顺序 revision/专辑/路径查找（153 tests）；Flutter HomeShell（侧栏 音乐库/所有歌曲 + 共享专辑/歌曲页唯一选中）+ AllSongsPage（搜索/分页/加载更早/吸顶条高亮定位跟随暂停/改序草稿保存取消离场 Esc/冲突 412）+ 专辑网格 + 排序偏好 + 点行真实单曲播放与当前曲解析；Flutter 集成 11 项全绿（新增 5 项）；120 文件查询 4 页无重复/自然顺序/搜索 60/定位 anchor 14。限制：当前是临时单曲播放（队列留 S1-03）；专辑入口按专辑名搜索；搜索无拼音/FTS；测试库非用户真实曲库（UI 行为用 30 首假元数据 + 3 真实夹具）；改序全量加载；侧栏尚无最近/收藏/歌单/设置。证据见 [S1-02 验证](docs/evidence/2026-12-25-pc-all-songs-s1-02.md)。
- PC 端 S1-03：队列/四模式/按端持久化/重启恢复/基础播放页与底栏功能通过（带范围限制）——pm_domain 独占四模式状态机（顺序/列表循环/单曲循环/随机 + 随机历史，不改队列）；pc_core schema v3 `playback_state` 保存队列/当前/进度/模式/音量并支持暂停态重启恢复；Rust 引擎运行时增益与 FRB `audioSetGain`；Flutter `PlaybackController` 200ms 轮询驱动自然播完、不可用跳过、暂停/恢复/seek/切歌、队列拖拽/移除/清空保留当前、模式菜单与空/单曲说明、基础正在播放页；点 All Songs 行以全库手动顺序建立真实队列，替换 S1-02 临时单曲。测试：pm_domain 111 / pc_core 168 / Rust 50 / Flutter 集成 22（另有 opt-in 30 分钟队列 soak）；真实引擎验证含自然切歌、暂停恢复、手动上下曲、重启暂停态恢复与音量；30 分钟 soak 跑满 1800 s、461 次自然切歌、0 streamErrors、最终仍 playing（期间 live-binding 记录 2 次外部桌面 pointer 诊断，已披露）；独立 QA 复核发现的自动结束/手动命令竞态、读失败写回空状态、孤儿进度沿用等问题已修并加回归。限制：存为歌单在 S1-05 前为禁用占位；无独立加入队列/插入入口；随机历史不持久化；曲目结束靠轮询（有间隙，非 gapless/预取）；测试素材为合成静音 WAV/假元数据，不是用户曲库；未做 3k 性能/失败注入；侧栏仍只有音乐库/所有歌曲/音频探针。证据见 [S1-03 验证](docs/evidence/2026-12-25-pc-playback-s1-03.md)。
- PC 端 S1-04：输出设备（PC1）功能通过（带范围限制）——Rust/IMMDeviceEnumerator+IMMNotificationClient 活动渲染端点枚举/默认变化监听（`wasapi:<raw id>` 与 cpal 对齐，字段 name/adapter/container/isDefault，revision/listenerActive/error），FRB `audioOutputSnapshot`；Dart `OutputSelection`（follow/explicit）与 `library_view.json` 输出偏好合并；`PlaybackController` 默认跟随自动切流、显式切换 busy/失败回滚、掉线暂停不 fallback、同 ID 回插仅恢复绑定、同名不同 ID 不绑定、启动不可用不建流、改选清除不可用但不自动播放；新增“设置→播放与音效→输出设备”页。测试：Rust 61 / pm_domain 111 / pc_core 168 / Flutter 单元 5 / Windows 集成 **33 passed + 2 skipped**（最终完整集成通过；skipped 为 opt-in 30 分钟 soak 与 opt-in 真实默认切换）；真实 COM 枚举 6 个活动端点、真实显式切换到 HECATE GM500、opt-in 真实 Windows 默认变化触发 listener revision 0→1→2 且引擎跟随切换/恢复并保留进度均通过。**限制**：真实物理 USB/HDMI 掉线/回插、真实同名多端点、真实失败回滚与 EQ 共享输出（S2-02 未实现）未验证；掉线逻辑由假输出监控覆盖；COM 回调只递增 revision，Dart 仍 250ms 轮询；真实默认切换 helper 使用未公开 IPolicyConfig（opt-in、恢复默认）；详见[证据](docs/evidence/2026-12-25-pc-output-device-s1-04.md)。
- PC 端 S1-05：歌单（PC7/PC8）功能通过（带范围限制）——pc_core schema v4 `playlists`/`playlist_items`、版本冲突/请求幂等/事务与 8 个 Store 歌单 API（pc_core **196 tests**，+28）；队列面板“存为歌单”启用（默认名避重、队列顺序去重、重复提示、名称 1–60/描述 0–300、失败留输入重试、保存中防重复、成功 Toast + `查看`，不打断播放/不改队列）；新增侧栏歌单组与 `PlaylistPage`（播放全部/行播放、添加歌曲搜索多选/已添加置灰/勾选顺序追加、编辑信息含 412 重载/重试与未保存确认、单曲移除+原位 Undo/撤销冲突、批量选择移除、删除二次确认与 412 最新名称摘要、空歌单/缺失文件/加载失败重试/外部删除、持久化）；Flutter 单元 **9**、Windows 集成 **50 passed + 2 skipped**（新增 17 项，skipped 为 opt-in soak 与真实默认切换）；独立 QA `qa-s105` 初始 0 P0/P1、P2×5/P3×5，lead 已修 P2 与可落地 P3（细节见证据）。**限制**：真实 HTTP/LAN 412、多端共享与真实用户曲库未验证（412 由同 Store 外部写入模拟）；SQLite 触发器失败注入仅覆盖创建/编辑；Undo 条无悬停/聚焦暂停，离开歌单即关闭；未知队列 track ID 存歌单给通用失败提示；名称/描述长度按 UTF-16 code units；收藏/离线下载尚不存在；S1-06 心形/＋号/正在播放改造未做；详见[证据](docs/evidence/2026-12-25-pc-playlists-s1-05.md)。
- PC 端 S1-06：播放页（PC6）、心形（PC 本地收藏）与＋号添加到歌单功能通过（带范围限制）——pc_core schema v5 `favorite_tracks`（无 FK；收藏/取消/失效清理/隔离；`playlistIdsContainingTrack`）、`invalidFavorite` 与 v1–v4→v5 迁移（pc_core **209 tests**，+13）；Flutter `FavoritesController` 乐观更新+串行写+最新失败回滚、`TrackFavoriteButton`（语义 toggled/button，live 失败提示）接入 Now Playing/PlayerBar/AllSongs/Playlist 行并跨页/重启同步；沉浸 Now Playing（渐变/封面/一次性入场，无歌词）+心形/添加到歌单、单模式按钮/transport/进度/音量；添加到歌单弹层（搜索、名称+曲数、已添加禁用、无歌单引导、无结果清除、同弹层新建/默认名避重/1–60/请求 ID 重试、点选立即加入+Toast、412 刷新名称/成员态并重试、失败内联不关闭、保存中禁用+正在添加、Esc/取消/回焦＋号、Tab closedLoop）；加入歌单不改队列/当前/进度/引擎调用，播放页 State 保持、心形焦点保持、Toast 不抢焦点。测试：unit **15**（+6）、Windows 集成新增 7（3 心形 + 4 加歌单）；QA `qa-s106` 初始 0 P0/P1、P2×5/P3×6，lead 修复文档/语义/空态错误显示/SnackBar 等，修复后快速确认无新 P0/P1/P2（收藏 load 失败静默按已记录限制保留）；最终 pc_core README 合并由 lead 自查。**限制**：无歌词/在线歌词匹配；PC 收藏/最近页按计划留 S2-04；无 App ＋号；真实 HTTP/多端 412 未验证（同 Store 外部写入模拟）；触发器失败注入仅收藏 INSERT/DELETE 与歌单 UPDATE/INSERT；收藏 load 失败静默空集无重试；未自动化 Tab 循环/保存中挂起窗口/动画帧计数/读屏全量；素材为合成静音 WAV + 真实 SQLite；详见[证据](docs/evidence/2026-12-25-pc-now-playing-s1-06.md)。
- PC 端 S2-02：基础 EQ（共享规格+PC）功能通过（带范围限制）——`pm_domain` 冻结 EQ 规格 v1（10 段 RBJ peaking 31.25–16k/Q1.414/±12 dB/0.5；preamp −24..+12/0.5 自动或手动；8 预设 flat/pop/rock/classical/jazz/electronic/vocal/bass；bypass；0 dB 段处理跳过但系数保留、f≥0.49×fs 恒等；f64 参考、系数 1e-6/输出 1e-4 容差）与 `testdata/dsp/v1/{spec,presets,vectors,manifest}.json` 19 个黄金向量（1k 手动 +6 RMS 0.1442→0.2317、bypass 逐位、32k guard、96k），**pm_domain 281 tests**（+170）；Rust `dsp.rs` + RenderState（EQ 在增益/削波前、load/成功 seek/set_eq 清状态、默认 bypass 逐位）、AudioEngine `set_eq`/`eq_active`（不重开流）、FRB `audioSetEq`/快照字段，**Rust 84 tests**（+23）、fmt/clippy 0；Flutter `state.eq` prefs（保留 sort/output/unknown）、Controller EQ 串行应用/失败保留旧状态、设置页“音效”与 EQ 弹层（8 预设/10 段/自动或手动 preamp/恢复默认/开关/Esc 回焦/输出设备读写 PC1 同一 prefs/失败 inline），unit **17**（+2）、Windows 集成 **62 passed + 2 skipped**（新增 5：eq_settings 4 + eq_real_audio 1），`pc-build.ps1` exit 0。**限制**：M1 范围不含简单三音色/M2 参数 EQ/夜听/ReplayGain/三档/自定义预设；App EQ 属 S3；无回环/人耳频响与“爆音”听感验证；黄金向量单声道；源=流采样率（无重采样）；EQ 在音量增益前；默认 enabled+flat=bypass、reset 会重新启用；prefs best-effort；初始化 setEq 失败仅记 eqError；滑块中间值逐个串行发引擎未节流；详见[证据](docs/evidence/2026-12-25-pc-eq-s2-02.md)。
- **2026-12-28 第 10 轮（进行中）**：S2-03 写回/身份探针收尾并经独立 QA 有条件通过（0 P0/P1，3 P2/6 P3 转 S4-03 前置，102 tests，提交 `e0726a8`，[最终证据](docs/evidence/2026-12-28-pc-s2-03-writeback.md)、[QA 报告](docs/evidence/2026-12-28-pc-s2-03-qa.md)）；S2-04 pc_core 补齐（封面 128/256/512 变体与失效、最近播放 schema v6、3,000 首性能基线，224 tests）与 S2-01 LGPL-only FFmpeg 9.1 sidecar 构建（仅 APE/Opus 解码，含 relink/源码/配置/许可证材料）完成，UI 接入/Rust 路由与验收仍在进行；P3 预研 `packages/pm_update` 与合规材料并行。详细状态、限制见 [开发记录 §19](docs/开发记录/README.md)。
- 未关闭：PC 端 S1-07（真实 100+ 曲库日常验收与估算更新，外部条件见[状态](docs/evidence/2026-12-25-pc-s1-07-status.md)）、P2 剩余 S2-01/04/05（S2-01 sidecar 已构建待 Rust 接入、S2-04 pc_core 完成待 UI、S2-05 未做）、P3（PC1–PC9 余项）、Android 真机全部链路、手机端 LAN 流式、防火墙、远端 CI。完整边界见[开发记录](docs/开发记录/README.md)。
- **2026-12-25 后续范围调整**：所有者要求 **App 测试延后，先完成 PC 端开发**；当前按 [PC 优先开发计划](docs/开发记录/PC优先开发计划.md) 推进。工具链缺口已解除，P0 已关闭，S1-06 播放页/心形/＋号已完成；S1-07 外部验收（真实用户曲库 1 天/远端 CI）未关闭；P2 已完成 S2-02/S2-03 并推进剩余 S2-01/04/05；2026-12-28 第 10 轮状态见上条与 [开发记录 §19](docs/开发记录/README.md)。Android 代码保留为阶段性资产，不删除也不冒充完成。详见 [PC 工具链与 FRB 接入验证](docs/evidence/2026-12-25-pc-toolchain.md)。

## 文档入口

- [开发计划 v2.0](docs/开发计划/README.md)：范围、架构、切片与验收。
- [开发记录](docs/开发记录/README.md)：逐次开发进度、角色分工、判定与证据索引。
- [S0 证据索引](docs/evidence/S0.md)：命令、环境、日志与未验证项；PC 后续证据：[PC 音频探针验证](docs/evidence/2026-12-25-pc-audio-probe.md)、[S1-01 曲库验证](docs/evidence/2026-12-25-pc-library-s1-01.md)、[S1-02 验证](docs/evidence/2026-12-25-pc-all-songs-s1-02.md)、[S1-03 验证](docs/evidence/2026-12-25-pc-playback-s1-03.md)、[S1-04 输出设备验证](docs/evidence/2026-12-25-pc-output-device-s1-04.md)、[S1-05 歌单验证](docs/evidence/2026-12-25-pc-playlists-s1-05.md)、[S1-06 播放页心形/＋号验证](docs/evidence/2026-12-25-pc-now-playing-s1-06.md)、[S2-02 基础 EQ 验证](docs/evidence/2026-12-25-pc-eq-s2-02.md)、[S1-07 未关闭状态](docs/evidence/2026-12-25-pc-s1-07-status.md)、[S2-03 写回探针 WIP 中断记录](docs/evidence/2026-12-25-pc-s2-03-wip.md)、[S2-03 最终证据](docs/evidence/2026-12-28-pc-s2-03-writeback.md)、[S2-03 QA](docs/evidence/2026-12-28-pc-s2-03-qa.md)、[S2-03 实跑日志](docs/evidence/s2-03-probe-run.log)、[S2-04 性能基线](docs/evidence/2026-12-28-pc-s2-04-performance.json)。
- [PRD 交互原型 v0.2](PRD/README.md)：静态原型，不是生产实现。

## 当前技术路线

- Windows：Flutter UI + Dart/shelf 本地服务与 drift/SQLite 曲库 + Rust 音频/元数据核心（Symphonia、cpal、lofty、FRB）。
- Android：Flutter UI + Kotlin `MediaSessionService` + Media3 ExoPlayer；播放状态以原生服务为唯一真源。
- 共享：纯 Dart 契约/领域规则、DSP 规格与测试向量；不共享 PC 数据库 schema。

## 本地验证入口

- Dart 契约/领域/服务：见 [pm_contract](packages/pm_contract/README.md)、[pm_domain](packages/pm_domain/README.md)（队列/四模式纯 Dart 状态机）与 [pc_core](services/pc_core/README.md)（`dart pub get && dart analyze && dart test`）。
- Rust 音频探针：见 [native/rust_core/README.md](native/rust_core/README.md)（当前默认 MSVC 工具链；旧 GNU 探针证据在 `evidence/`）。
- PC Windows 构建：`scripts\pc-build.ps1`（本机中文路径通过 subst P: 构建；详见 [apps/pc/README.md](apps/pc/README.md)）。
- Android 构建/插件：见 [apps/app/README.md](apps/app/README.md) 与 [plugins/android_media/README.md](plugins/android_media/README.md)。
- CI：`.github/workflows/ci.yml` 已建立但**未在远端执行**；Windows 构建 job 未在本机验证。

## 开发约束（摘要）

- 先有能听的 PC，再做手机远程、写入与发布；每个切片必须有真实证据。
- 不提交密钥、Token、证书、个人曲库或大体积构建产物。
- 测试只用复制/合成音频，不修改真实曲库。
- 未实测的设备、平台或版本缺口必须在开发记录中写明，不得写成通过。

## 许可证

MIT，版权人暂记为 `a845742985`。详见 [LICENSE](LICENSE)。