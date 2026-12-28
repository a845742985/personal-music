# PC 优先开发计划（2026-12-25 所有者决定：App 测试延后）

> 状态：生效。来源：用户 2026-12-25 指令“app测试延后，先完成pc端的开发”。本文件把 v2.0 的 PC 侧工作抽成当前工作流；Android 代码/证据保留，不删除、不冒充完成；App 真机测试暂缓，若之后恢复，须先复核其旧代码与计划变更。

## 1. 当前优先范围

- **目标**：按 v2.0 交付 Windows PC 端的 V1 能力（PC1–PC9 及 PC 必要底座），先形成可日常使用、可验证的本地音乐库/播放器。
- **暂缓**：Android 真机测试、Android 客户端与 S3/S4 App 侧工作；App 骨架留在仓库，暂不作为 PC 开发的阻塞门。
- **不自动变更的合同**：v2.0 的 V1 范围、数据安全/不假成功/证据门禁不变；FFmpeg LGPL、写回 journal、上传不覆盖改名、条件写 412 等关键口径仍适用。PC 端完成后是否恢复/缩减 Android 范围，由所有者再决定。
- **不含**：在线歌词、LRC、CUE、外网、离线下载、mDNS/QR、SMTC 等 1.x 项；不因为“只做 PC”就顺手扩范围。

## 2. 工作流拆分（尽量沿用 v2.0 编号）

| 节点 | 内容 | 主要来源 | 退出门/证据 |
| --- | --- | --- | --- |
| P0 工具链与 S0-04 闭环 | 安装 VS Build Tools/MSVC/CMake；Rust 切到 MSVC（探针保留）；FRB 2.13 接入；Flutter Windows 空壳可构建；Rust 真实解码→WASAPI shared + Flutter 最小播放/暂停/seek；真实设备与 30 分钟长稳复核 | S0-02/03/04 | `flutter doctor` Windows 无色；Windows Debug 构建；真实 3–5 首音频、44.1/48/96k 切歌、暂停/seek；30 分钟无 crash/断流；日志/设备/间隙/CPU/内存 |
| P1 PC 日常核心 | 扫描/SQLite/稳定 track_id；所有歌曲搜索/排序/自定义顺序/定位；队列+四模式+持久化；输出设备默认/显式/掉线；歌单+412/去重；播放页/心形/＋号 | S1-01..07（PC1、PC3–PC8） | 100+ 真实曲库使用 1 天；PC1/3–8 演示脚本；重启恢复；无 P0/P1 |
| P2 PC 完整与写回预检 | APE/Opus sidecar（FFmpeg LGPL-only 构建与材料）；10 段 EQ+8 预设；ReplaceFile/FileID/journal 两检查点写回探针；封面缓存；PC 收藏/最近；3,000 条性能基线 | S2-01..05 | 真实 APE/Opus 播放/seek；EQ 向量与实测；写回探针报告；性能记录；无 P0/P1 |
| P3 PC9、PC2 与 Windows 发布 | 上传目录/任务/分块/不覆盖改名/恢复；标签写回服务与 GBK 可疑只读；关于/声明/更新检查；许可/SBOM；Windows 安装包与发布检查表（Windows 默认不签名需披露） | S4 的 PC 部分 + S5 的 PC 部分（PC9、PC2） | PC9 故障注入；写回强杀恢复；更新各状态失败关闭；安装/卸载/升级；PC1–PC9 逐项证据（App 项暂缓） |

- 估算沿用 v2.0：S1 45–59 人日、S2 29–42 人日（PC 侧主要部分）；S0 的 PC 侧与 P3 的 PC 子集在开工时按 02 的执行清单细化并实测校准，不在这里另造承诺。
- 每节点结束时给演示、证据、实际耗时与继续/缩范围建议；安全/数据损坏问题触发停止新功能。

## 3. P0 进度（2026-12-25 12:10 +08:00）

- [x] VS Build Tools 2022 已由用户 UAC 授权安装到 `D:\toolchains\vs2022-buildtools`（17.14.47；MSVC 14.44.35207；Windows SDK 10.0.26100；CMake 3.31.6；Ninja 1.12.1）；`flutter doctor -v` 的 Windows 项绿色。
- [x] Rust 切到 `stable-x86_64-pc-windows-msvc`，卸载 GNU 工具链；`native/rust_core` 以 MSVC 重跑 40 tests 通过。
- [x] FRB codegen 2.13.0（官方 digest 核对）与 `flutter_rust_bridge_codegen integrate` 完成；`apps/pc/rust` 为 `pm_bridge` 桥接 crate，`apps/pc/rust_builder` 为 Cargokit 集成。
- [x] `apps/pc` `flutter analyze` 0 issue；Windows debug 构建成功。本机中文路径的绕行（`chcp 65001`、`PM_CARGOKIT_TARGET_DIR=D:\pc-cargokit`、`scripts/pc-build.ps1` 的 subst ASCII 盘）已验证；详见证据。
- [x] 真实音频引擎暴露给 FRB（`native/rust_core/src/engine.rs` 线程化 `AudioEngine`；`apps/pc/rust/src/api/audio.rs` 提供设备、播放/暂停/seek/下一首/停止/快照；多曲目队列、结束自动推进）。
- [x] 替换 quickstart demo 为最小产品 UI（`audio_probe_page.dart`：文件选择、设备、循环、播放/暂停/下一首/停止、进度 seek、状态/错误）；`flutter analyze` 0 issue、单元测试 1 通过、FRB 桥接冒烟 1 通过、完整播放/暂停/seek/切歌/停止 e2e 1 通过。
- [x] 真实音频内容 4 文件（Windows 系统音频 x3 + 由 48k 真实音频离线重采样到 96k 的 FLAC）：44.1→48→96→44.1 序列 16 s、exit 0、6 次重建、0 流错误；96k 派生文件不是原生 96k 录音（限制已记）。
- [x] 新引擎 30 分钟长稳：1,800.1 s、exit 0、1,197 次起播、897 次重建（avg gap 7.583 ms，max 50.994 ms）、299 次复用、0 流错误；CPU 17.92 s（≈0.995% 单核），Working Set 15.8–20.0 MB；使用合成夹具 + 0.01 安静增益。
- [x] P0 退出门 / 30 分钟复核 / 文档证据完成；**lead 判定 PC-first P0 通过**（带物理可闻性未独立确认、30 分钟用合成夹具、96k 真实文件为离线派生等限制）。可进入 P1；这不等于原始三项链路的 S0 通过。

证据：[PC 工具链与 FRB 接入验证](../evidence/2026-12-25-pc-toolchain.md)、[PC 音频探针验证](../evidence/2026-12-25-pc-audio-probe.md)。本机构建入口：`powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1`（可加 `-Clean`/`-Release`）；CI/ASCII 路径不需要 subst。

## 3.1 P1（S1）进度（2026-12-25 后续）

- [x] **S1-01 曲库扫描与身份——功能通过（带素材/身份限制）**：lofty 0.26.0 元数据/封面 + FRB；drift 2.31.0 `pc_core` 曲库（`library_roots`/`tracks`/`scan_runs`、稳定 UUID、手动重扫、缺失保留/恢复、嵌套根拒绝、封面内容寻址）；Flutter 音乐库页（添加文件夹/重扫/根与曲目列表/封面/缺失标记）；`sqlite3_flutter_libs 0.5.42` 打包 SQLite DLL。测试：Rust 46、pc_core 117（S0 92+新增 25）、Flutter 单元 1、Windows 集成 6；120 文件扫描（来自 4 段 Windows 系统音频的派生文件）added=120 / errors=1 / covers=80，重扫 unchanged=120 且 ID 不变，缺失/恢复保留 ID，嵌套 root 拒绝，默认持久库（含不依赖 D 缓存 DLL）通过。**限制**：素材非用户真实曲库；身份仅 `(root_id, relative_path)`（FileID/移动/大小写改名待 S2/S4）；无 watcher；WAV 批量素材 track 号缺失；目录选择器未自动化；未接搜索/排序/队列/播放。证据：[PC 曲库 S1-01 验证](../evidence/2026-12-25-pc-library-s1-01.md)。
- [x] **S1-02 所有歌曲/排序/搜索/分页/定位/改序/基本专辑——功能通过（带范围限制）**：pc_core schema v2（36 新测试，总 153）；7 排序+方向、拼音/自然数字键、LIKE 搜索、HMAC 键集分页、locateTrack、手动顺序 revision/合并/冲突、listAlbums、findTrackByFilePath；Flutter HomeShell（侧栏+共享专辑/歌曲页，唯一选中）、AllSongsPage（搜索/分页/加载更早/吸顶条+高亮+定位+跟随暂停/改序草稿保存取消离场 Esc/冲突 412/继续编辑/重载）、基本专辑网格、排序偏好 JSON、点行真实单曲播放与当前曲解析；Flutter 集成 11 项全绿（新增 5 项，最终运行 2m13s）；120 真实录音派生库查询 4 页无重复/自然顺序/搜索 60/定位 anchor 14。**限制**：当前为临时单曲播放（队列属 S1-03）；UI 行为测试用 30 首假元数据 + 3 真实夹具；120 真实文件仅查询层；专辑入口=按专辑名搜索；搜索无拼音/FTS；游标跨 store 失效；改序全量加载；未做失败注入；侧栏暂只有音乐库/所有歌曲；真实用户曲库与 3k 性能未验。证据：[PC 所有歌曲 S1-02 验证](../evidence/2026-12-25-pc-all-songs-s1-02.md)。
- [x] **S1-03 队列/四模式/持久化/基础播放页——功能通过（带范围限制）**：pm_domain 纯 Dart 状态机（四模式/随机历史/手动首尾/编辑/不可用跳过，111 tests）；pc_core schema v3 `playback_state` 保存队列/当前/进度/模式/音量（v1→v3/v2→v3，15 新测试，总 168）；Rust 引擎运行时增益 `audioSetGain`/快照 gain（4 新测试，总 50）；Flutter `PlaybackController`（200ms 轮询自然播完/不可用跳过、全库手动顺序队列、重启恢复暂停态）、`PlayerBar`（单一模式按钮四选一/空单曲说明/Esc 回焦、上下曲/播放暂停/进度/音量/静音/队列）、`QueuePanel`（上移下移/拖拽/移除/清空保留当前；存为歌单 S1-05 前禁用）、基础 `NowPlayingPage`；Flutter 集成 22 通过（3m27s）+1 opt-in 30 分钟 soak；QA 复核后修复自动结束/手动命令竞态并加回归；真实静音 WAV 引擎测试（自然切歌/暂停恢复/上下曲/音量/重启暂停态恢复并按保存进度续播）。**限制**：存为歌单为禁用占位（S1-05）；无独立加入队列/插入入口；随机历史不持久化；200ms 轮询切歌有间隙、无预取/gapless；测试库为合成静音 WAV+假元数据（非用户曲库）；静音增益未听觉验证；未做失败注入/3k 性能/拖拽自动化；侧栏仍未加最近/收藏/歌单/设置。证据：[PC 播放队列 S1-03 验证](../evidence/2026-12-25-pc-playback-s1-03.md)。
- [x] **S1-04 输出设备（PC1）——功能通过（带范围限制）**：Rust COM 活动渲染端点/监听（`wasapi:<raw>` 与 cpal 一致、name/adapter/container/isDefault、MTA `IMMNotificationClient` 只递增 revision、error 不 panic；61 Rust tests）、CLI `outputs`/`output-watch`、FRB `audioOutputSnapshot`；Dart `OutputSelection`（follow 无 ID / explicit ID+名称+容器）与 `library_view.json` 输出偏好合并；`PlaybackController` follow 默认变化/无默认、显式切换 busy/失败回滚、掉线暂停不 fallback、同 ID 回插仅恢复绑定、同名不同 ID 不绑定、启动不可用不建流、改选清除不可用但不自动播放；设置页（输出设备弹窗/默认后缀/不可用首项/role=alert/焦点/Esc/快照错误）；Flutter 集成 **33 passed + 2 skipped**（含 10 假输出测试、1 真实 COM/显式切换、opt-in 真实默认切换 1）、单元 5。**限制**：真实物理 USB/HDMI 掉线/回插、真实同名多端点、真实失败回滚、启动真实不可用、EQ 共享输出（S2-02）未验证；掉线逻辑为假 monitor；250ms 轮询（非推送）；默认切换 helper 为 opt-in 且用未公开 IPolicyConfig；设置页是唯一消费方（探针未联动）；语义无 aria-busy/radio role。证据：[PC 输出设备 S1-04 验证](../evidence/2026-12-25-pc-output-device-s1-04.md)。
- [x] **S1-05 歌单与并发/412/请求去重——功能通过（带范围限制）**：pc_core schema v4 `playlists`/`playlist_items`（请求幂等、版本、事务、CASCADE、v1/v2/v3→v4，196 tests）；8 个 Store API（列表/详情/创建/改名描述/加歌/移除/原位恢复/删除）；队列“存为歌单”启用（默认名避重、去重顺序、重复提示、名称 1–60/描述 0–300、失败重试、保存中防重复、Toast 查看、不打断播放）；侧栏歌单组 + `PlaylistPage`（播放全部/行播放、添加歌曲搜索多选/已添加置灰/勾选顺序、编辑信息 412 面板/重新载入/重试/未保存确认、单曲原位 Undo/冲突、批量移除、删除二次确认/412 最新摘要/外部删除、空歌单/缺失文件/加载失败重试/持久化）；Flutter 单元 9、Windows 集成 **50 passed + 2 skipped**（新增 17）；`qa-s105` 初始 0 P0/P1、P2×5/P3×5，P2 与可落地 P3 已修（Undo 跨页、加歌 412 取消 stale、删除 412 显式最新版、notFound 终止重试、加载失败重试、计数口径、侧栏 hover 菜单、旧错误清除）。**限制**：真实 HTTP/LAN 412 与多端共享未验证（同 Store 外部写入模拟）；SQLite 触发器失败注入仅创建/编辑；Undo 无悬停/聚焦暂停且离开歌单关闭；未知队列 track ID 存歌单给通用失败；长度按 UTF-16；S1-06 心形/＋号未做。证据：[PC 歌单 S1-05 验证](../evidence/2026-12-25-pc-playlists-s1-05.md)。
- [x] **S1-06 播放页、心形（本地收藏）与＋号加歌单——功能通过（带范围限制）**：pc_core schema v5 `favorite_tracks`（无 FK；`listFavoriteTrackIds`/`setTrackFavorite`/`playlistIdsContainingTrack`；`invalidFavorite`；v1–v4→v5 保留旧数据；pc_core **209 tests**，+13）；Flutter `FavoritesController`（乐观本地同步+串行写+最新失败回滚到最后持久化值）与 `TrackFavoriteButton`（Semantics toggled/button、局部重建、失败 live SnackBar）接入 NowPlaying/PlayerBar/AllSongs/Playlist 行并跨页/重启同步；沉浸 NowPlaying（渐变/大封面/220ms 一次性入场，无歌词）+心形/添加到歌单、单模式按钮/transport/进度/音量；`add_to_playlist_dialog`（顶部当前曲、搜索、名称+曲数、已添加禁用、无歌单引导+新建焦点、无结果/清除、同弹层新建与默认名 `我的歌单`/`我的歌单 N`、1–60 校验、requestId 重试、点选立即加入+Toast、412 重载名称/成员态并重试、失败内联不关闭、保存中禁用+正在添加、Esc 新建回列表保留搜索、取消回焦＋号、Tab closedLoop）；不改队列/当前/进度/引擎、不重建播放页（State 同一实例）；心形焦点保持。测试：unit **15**（+6）、Windows 集成新增 7（3 心形 + 4 加歌单）、独立 QA `qa-s106` 见证据 §4。**限制**：无歌词/在线歌词匹配；PC 收藏/最近页按计划留 S2-04；无 App ＋号；真实 HTTP/多端 412 未验证（同 Store 外部写入模拟）；触发器失败注入仅收藏 INSERT/DELETE 与歌单 UPDATE/INSERT；收藏 load 失败静默空集无重试；Tab 循环/保存中挂起/动画帧计数/读屏全量未自动化；素材为合成静音 WAV + 真实 SQLite。证据：[PC 播放页心形与＋号 S1-06 验证](../evidence/2026-12-25-pc-now-playing-s1-06.md)。
- [ ] **S1-07 真实曲库日常使用验收、补测试、更新估算；S1 退出门评审（真实 100+ 首曲库使用 1 天、PC1/3–8 证据、CI 绿）——未关闭（外部条件）**：真实个人 100+ 曲库使用 1 天、真实曲库演示走查与问题清单、远端 CI 绿需所有者/外部环境；当前自动化/本地证据与缺口见 [S1-07 状态](../evidence/2026-12-25-pc-s1-07-status.md)。不把合成库/自动化当真实验收，不标记通过。

当前主线（2026-12-28 13:35 更新）：**S2（P2）在 PC-first 范围收口**——S2-01..S2-05 均带明确限制完成（S2-05 有条件通过，详见 §3.2）；**S1-07 外部门（真实用户曲库 1 天 + 远端 CI）未关闭**；**P3 进行中**：PC2 核心+UI、PC9-A/B、PC9 FRB、WB-B、WB FRB API、Windows 打包准备与 S2-05 文档已提交，PC9-C/UI、WB-A/WB-C/WB-D、真实发布演练与 S5 合规门禁未完成（§3.3）。

## 3.2 P2（S2）进度（2026-12-25 后续）

- [x] **S2-02 基础 EQ（共享规格+PC）——功能通过（带范围限制）**：`pm_domain` 冻结 EQ 规格 v1（10 段 RBJ peaking 31.25–16k/Q1.414/±12 dB/0.5 步进；preamp −24..+12/0.5 自动或手动；8 预设 flat/pop/rock/classical/jazz/electronic/vocal/bass；bypass/dspActive；0 dB 段处理跳过但系数保留、f≥0.49×fs 段恒等；参考 f64/容差 1e-6 系数/1e-4 输出），`testdata/dsp/v1/{spec,presets,vectors,manifest}.json` 19 个黄金向量（含 1k 手动 +6 RMS 可测、bypass 逐位、32k guard、96k）；**pm_domain 281 tests**（+170）。Rust `dsp.rs` + RenderState（EQ 在增益/削波前、load/成功 seek/set_eq 清状态、默认 bypass 逐位）、AudioEngine `set_eq`/`eq_active`（不重开流）、FRB `audioSetEq`/快照字段；**Rust 84 tests**（+23）、fmt/clippy 0、apps/pc/rust check 0。Flutter：`state.eq` prefs（保留 sort/output/unknown）、`PlaybackController` EQ 状态/串行应用/失败保留旧状态、设置页“音效”区与 `_EqDialog`（8 预设/10 段/自动或手动 preamp/恢复默认/开关/Esc 回焦/标题语义/输出设备读写 PC1 同一 prefs/失败 inline）；**unit 17**（+2）、Windows 集成 **62 passed + 2 skipped**（新增 5：eq_settings 4 + eq_real_audio 1）、`pc-build.ps1` exit 0；独立 QA `qa-s202` 见证据。**限制**：M1 范围不含简单三音色/M2 参数 EQ/夜听/ReplayGain/三档/自定义预设；App EQ 属 S3；无回环/听感“爆音”验证；黄金向量单声道；源=流采样率（无重采样）；EQ 在音量增益前；默认 enabled+flat=bypass、reset 会重新启用；prefs best-effort；初始化 setEq 失败只记 eqError 需再次操作；滑块每个中间值串行发引擎未节流。证据：[PC 基础 EQ S2-02 验证](../evidence/2026-12-25-pc-eq-s2-02.md)。
- [x] **S2-01 APE/Opus（PC）——有条件通过（2026-12-28，提交 41f6b6b；修复 1582578/7468dd3）**：FFmpeg 9.1 LGPL-only sidecar 已构建（`D:\toolchains\ffmpeg-sidecar`，ffmpeg sha256 `88fae6…d52ee`、ffprobe `263767…26a1d`，含 relink/源码/配置/许可证材料）；Rust 路由/解码/CLI 播放与 APE/Opus 夹具接入，扫描 `.ape/.opus`、Ogg EOS、1 GiB 内存上限、pinned sidecar 校验、打包复制与产品路径 APE/Opus 集成测试已补。联合验证：全量集成（@35ae2e7）84+2 passed/skipped、真实 Release 构建（@a913f39）成功并复制 `ffmpeg/` 4 文件。QA 初轮 P1/P2 已修，以修复后全量+lead 复跑替代复审。**限制**：真实用户库、真实物理设备/真实安装运行、跨卷/非 NTFS 未验证；sidecar LGPL 合规材料仍待 S5 整体门禁。证据：[sidecar](../evidence/2026-12-28-pc-s2-01-ffmpeg-sidecar.md)、[Rust 解码/播放](../evidence/2026-12-28-pc-s2-01-ape-opus.md)、[修复](../evidence/2026-12-28-pc-s2-01-s2-04-fixes.md)。
- [x] **S2-03 写回/身份探针（ReplaceFile/FileID/journal 两检查点/不覆盖改名）——有条件通过（2026-12-28，提交 e0726a8，tag pc-s2-03-2026-12-28）**：`pm-writeback-probe` 实测 `ReplaceFileW` 后目标 FileID 变为替换文件 ID、backup 保留原内容/原 FileID；真实 abort 检查点 A（替换后 DB 前）→ `rolled_forward`（DB 1→2 不重复）、B（DB 后清理前）→ `completed_after_db_commit`（DB 2→2）、回滚从 backup 恢复原字节与原 FileID、`recovery_failed` 保留文件；`std::fs::rename` 本机覆盖目标，改用 `MoveFileExW(flags=0)`（已存在 183、跨卷 17）；跨卷 backup 实测 `ReplaceFileW` 1175，1176/1177 仅映射+单测未触发；`cargo fmt --check`/`clippy -D warnings`/`cargo test --offline` **102 passed**（lib 84 + bin 4 + 集成 14）、手动日志 [s2-03-probe-run.log](../evidence/s2-03-probe-run.log)；独立只读 QA `qa-s203` **有条件通过（0 P0/0 P1/3 P2/6 P3）**，P2 转入 S4-03 前置（缺第二卷测试静默跳过、恢复过程崩溃幂等、journal 绝对路径边界）。限制：fake JSON DB 非 SQLite/WAL、无 lofty/真实音频、非原子/仅进程 abort、无 `.personal-music-incoming` 扫描排除、无远端 CI。证据：[最终证据](../evidence/2026-12-28-pc-s2-03-writeback.md)、[QA 报告](../evidence/2026-12-28-pc-s2-03-qa.md)、[WIP 历史](../evidence/2026-12-25-pc-s2-03-wip.md)。
- [x] **S2-04 PC 补齐与性能——有条件通过（2026-12-28，提交 d8af3d4；UI 修复 7468dd3）**：pc_core 封面 128/256/512 变体/失效/prune、schema v6 `recent_plays` 与 API、`image 4.15.1`（MIT）；3,000 首性能基线 [JSON](../evidence/2026-12-28-pc-s2-04-performance.json)（首扫 1.62 s、排序页面 p50 ≤2.14 ms、搜索 p50 ≤2.48 ms、保存手动顺序 p50 88.6 ms；合成夹具）；UI 收藏/最近页与封面变体接入；独立 QA P2（prune 未接线、收藏加载竞态、取消失败无提示）已修并加回归；修复后全量集成 84+2 passed/skipped 覆盖。**限制**：真实用户库、recent/封面 UI 性能与 DPR 选档、真实 HTTP 多端未验证。证据：[UI](../evidence/2026-12-28-pc-s2-04-ui.md)、[性能](../evidence/2026-12-28-pc-s2-04-performance.json)、[QA](../evidence/2026-12-28-pc-s2-04-qa.md)、[修复](../evidence/2026-12-28-pc-s2-04-ui-fixes.md)。
- [x] **S2-05 片末验收与共享契约冻结——有条件通过（2026-12-28，提交 2bb0294）**：共享契约冻结草案/PC V1 状态盘点与 lead 口径已提交；冻结格式集合（mp3/flac/wav/ape/opus，`.ogg` 拒绝）、配对 token 仅内存、`apiVersion` 首个 wire 变更升 `s2-05`、lyrics 不进 V1、S3 库/歌单 HTTP 归 S3-02 等。**关闭依据**：干净 worktree @35ae2e7 全量 Windows 集成 **84 passed + 2 skipped**（exit 0，日志 `D:\toolchains\cache\logs\s2-final-full-integration.log`）；真实 Release 构建 @a913f39（`-Drive Q: -Release -PmVersion 0.4.0 -PmBuild 4`）exit 0，exe 版本 **0.4.0+4**、bundled sidecar 4 文件哈希与 pinned 一致；lead 复跑 Rust 128+5、pc_core 228/275、WB-B 173+5；修复后验证采用全量+lead 复跑替代独立 QA 复审。**未满足/限制**：S3-02 库/歌单/生产流 HTTP、`pm_client`、内嵌服务/配对管理未实现；S3-05 可直接开工，S3-01 需队列 JSON 向量，S3-02/03 需先补契约（S3 共享契约只部分可开工）；PC V1 全量自测待 P3；S1-07 外部条件仍开放。证据：[契约冻结](../design/2026-12-28-s2-05-shared-contract-freeze.md)、[状态盘点](../evidence/2026-12-28-pc-s2-05-status.md)。

- 回归基线（2026-12-28 13:35）：Rust（WB-B 后）`cargo test --offline` **173 passed + 5 ignored**（lib 148 + bin 4 + 集成 tag_writeback 7 + writeback_probe 14），`--ignored`（sidecar）**5 passed**；`pm_contract` 14 / `pm_domain` 281 / `pm_update` 126（各自最后验证时点）；pc_core PC9-A 后 **275 passed**（PC9-C 后待复跑）；Flutter 单元 **30**、S2 全量 Windows 集成 **84 passed + 2 skipped**（@35ae2e7；2 个 opt-in 跳过）。120 文件查询/30 分钟队列 soak/真实输出证据保留。

## 3.3 P3 进度（2026-12-28 开工，进行中）

- [x] **PC2 更新核心与 UI（带限制）**：`packages/pm_update` 126 tests；PC 版本/构建 define、固定 GitHub HTTPS transport、首次说明/自动检查门禁、关于/更新状态、4 条离线法律文档、Esc/焦点回退接入；unit 30、`about_update_test` 10、受影响集成通过；提交 `b9df15e`/`35ae2e7`。未验证真实 GitHub/Release/默认浏览器。
- [x] **PC9-A 数据底座**：schema v7 一次迁移（tracks 身份/版本/哈希、upload_settings/tasks、cover_stage、tag_write_jobs）、目录校验/任务存储/扫描排除/ingest；pc_core 275 tests；提交 `8960ce6`。
- [x] **PC9-B Rust 文件原语与上传探测**：FILE_ID_INFO、目录探测、MoveFileExW 不覆盖、ReplaceFileW+备份、inspect_upload 五格式；Rust 149+5（当时）；提交 `671c1d7`；FRB 适配与集成 6 项提交 `329fe64`。
- [x] **PC9-C 上传服务/HTTP**：UploadService（init/chunk/status/complete/abort、恢复/清理、任务/目录锁、`.part` 自检文件兼容）、5 个 HTTP 端点（Bearer/私网/错误封套/416 头/日志脱敏）、pm_contract `apiVersion s2-05` + `capabilities.upload/tagEdit` + 15 个 UPLOAD_* 错误码；提交 `b3afc5d`；lead 复跑 pc_core **359**、pm_contract **18**；干净 app 全量集成 **90 passed + 2 skipped**。限制：真实手机/LAN/真实 FRB 上传链路/宿主内嵌 HTTP 未验收；`.part` 兼容方案记录偏离。
- [x] **PC9-D 设置上传目录/任务列表 UI**：设置页“媒体库”上传目录/确认弹层/7 类错误/警告/后台重扫/打开文件夹/恢复状态 + 任务弹层（等待启动恢复→cleanup→列表；取消/重新入库/清理/打开文件夹/刷新/忙碌禁用）；`main.dart` 注入 `FrbUploadPlatform`、HomeShell 唯一 `UploadService`+启动 `recoverAndCleanup`；提交 `b7f736a`；实现者 unit **61**、`upload_ui_test` **17**、6 项既有回归；lead 干净 worktree analyze/unit/upload_ui 通过；**干净全量** 106+2 中 1 项 `output_device_test` 超时（并行 GUI 争抢焦点），隔离 10/10，待无并行时复跑。限制：真实手机上传/LAN/真实 explorer/picker 未验证；用测试平台而非真实 FrbUploadPlatform 跑 UI 全流程。
- [x] **WB-B Rust 标签写回**：tag_encoding/tag_write，五格式文本+封面往返，GBK 可疑只读，173+5；提交 `f3d23cb`；WB FRB API 提交 `1578937`（Rust 19 tests）。
- [x] **WB-A Dart 写回服务/journal/恢复**：TagWriteService（editSnapshot/apply/stageCover/recover/cleanupCoverStages、全局串行写队列、两检查点/journal 状态机、412/幂等/文件指纹/ReplaceFileW 后哈希身份分类/身份 fail-closed/路径边界/封面 stage 归一化+TTL+claim/版本+1+排序搜索/封面缓存/扫描互斥）；提交 `daa25fd`；lead 复跑 **pc_core 465 passed**（+106）。限制：fake 平台（真实 FRB/lofty 由 WB-C 补）；真实 OS 强杀/真实第二卷未做；标题空白/原地改文件保留 FileID 边界记录。
- [x] **WB FRB 平台适配器**：`FrbTagWritePlatform` 实现 TagWritePlatform（tag_capabilities/writeTemp/readWrittenCover/sha256File/fileIdentity/freeBytes/probeDirectory/replaceTarget/rollback）；真实 Windows 集成 7 项（五格式写回/GBK/封面/replace/rollback/mp3 服务端到端）；提交 `135bdaa`；lead 干净 worktree analyze/unit/7 项 exit 0。限制见证据。
- [ ] **WB-D HTTP/App3**（task-29）与 **WB-C 跨层故障注入**（task-30）进行中；PC 标签编辑器 UI 属 1.x，不做；真实进程强杀/真实第二卷待补或如实保留未验证。
- [x] **S5 部分**：SBOM/第三方声明/法律文本/FFmpeg 校验（`e0260e0`，325 组件）、Inno 7.1.1 与打包脚本/安装器定义/合成干跑（`daaf0d8`）；**S5-02 未完成**（Android Gradle+Media3 FFmpeg P1、根 README 下载说明已完成本轮但法律审核/发布清单/实际安装升级演练未做；release `--strict` 未重跑）。
- [ ] **发布演练/PC1–PC9 证据与验收**：真实安装/卸载/升级、更新检查真实网络、PC9 上传故障注入、WB 恢复强杀、最终全量集成与复跑均未完成；P3 不通过。


## 4. 立即要做的 P0 动作（原始清单）

1. **提权安装 VS Build Tools 2022**（Desktop development with C++ / VCTools + CMake 组件），统一装到 `D:\toolchains\vs2022-buildtools`；安装脚本 `scripts/install-pc-toolchain.ps1`，非管理员启动器 `scripts/request-pc-toolchain-install.ps1`。
2. 安装后运行 `flutter doctor -v`，确认 Visual Studio 项变绿；补齐缺失的 CMake/Ninja（若 VS 未带）。
3. Rust 安装/切到 `stable-x86_64-pc-windows-msvc`（保留 GNU 探针证据但不再作为正式构建工具链），验证 `cargo build`；安装 FRB 2.13.0 codegen（预编译 CLI）。
4. Flutter Windows 壳构建成功；接 Rust 引擎 → FRB → Flutter 最小播放/暂停/seek UI。
5. 用 3–5 首无版权/合成/本地复制音频在真实输出端点跑通，并复跑 30 分钟长稳。

## 5. 当前不做/未验证（截至本计划建立时）

- ~~尚未安装 MSVC/CMake~~（已解除）；~~真实音频引擎/UI/30 分钟~~已按 P0 证据完成（带限制）。
- PC-first 状态（2026-12-28）：P1 S1-01..S1-06 完成（带限制）；S1-07 未关闭（真实个人 100+ 曲库日常使用/远端 CI 等外部条件）；P2 S2-01..S2-05 有条件通过（PC-first 范围，见 §3.2）；P3 进行中（见 §3.3）；S1-04 真实物理掉线/回插与真实同名多端点未验证。
- Android 真机、LAN 手机端、防火墙与 CI 远端仍按之前记录未验证；APK/骨架只作为已保留的阶段性资产。
- GitHub 远端推送仍阻塞；PC 开发可继续在本地提交，推送与远端 CI 属所有者解锁项。
