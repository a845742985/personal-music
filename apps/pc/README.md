# personal-music · Windows 桌面端（PC-first）

本目录是 Windows PC 端 Flutter 应用。所有者已决定 **App 测试延后、先完成 PC 端开发**。

**当前状态（2026-12-25 后续，v0.4.0+4）**
- **P0 音频探针通过（带限制）**；**S1-01** 曲库扫描/身份/SQLite、**S1-02** 所有歌曲/排序/搜索/分页/定位/改序/基本专辑、**S1-03** 队列/四模式/持久化/重启恢复/基础播放页、**S1-04** 输出设备（PC1）、**S1-05** 歌单（PC7/PC8）均已关闭（带范围限制）。
- 下一步 **S1-06 播放页、心形（本地收藏）与＋号加歌单**；**P1/S1 整体未完成**，真实用户 100+ 曲库日常使用仍留 S1-07；原始 S0 的 Android 真机/LAN 端到端仍未验收。

## 页面与数据

- `lib/main.dart`：`RustLib.init()` 后进入 `HomeShell(outputMonitor: const FrbOutputMonitor())`（生产启用真实输出监控）。
- `lib/home_shell.dart`：主壳。侧栏“音乐库 / 所有歌曲(N) / 歌单组 / 设置”+ 调试入口“音频探针”；歌单行菜单（`…` 始终在 DOM/Tab 可聚焦，hover/focus-within 显示）编辑/删除；顶部共享“专辑 / 歌曲”页签（同一 AllSongsPage、唯一选中）；歌单视图旁路该页签，记录进入前视图用于删除回退；底部 `PlayerBar`；右侧可开 `QueuePanel`；离开编辑顺序仍有 guard。主页持有 store、prefs、`PlaybackController`；没有第二份播放状态；注入 `outputMonitor` 时（生产经 main、测试可注入 fake）把同一 prefs 传给 `outputPrefs`，否则保持 S1-03 旧行为。设置页（`settings_page.dart`）只读 Controller 的输出投影并写回同一 prefs。S1-05 增加歌单列表加载/重载、`PlaylistPage` 路由、队列“存为歌单”弹窗与 Toast“查看”、当前歌单删除回退、重选刷新 nonce、离开时关闭歌单 SnackBar。
- `lib/playback/`（S1-03）：
  - `audio_backend.dart`：`AudioBackend` 接缝 + `FrbAudioBackend`（`audioPlay(path,{device})` 选择器、暂停、seek、stop、`audioSetGain`、同步快照；快照含 `deviceName`/`outputFormat`）。
  - `output_device.dart`：`OutputMode`/`OutputSelection`（follow 不保存 ID；explicit ID+名称+容器）、`OutputEndpoint`/`OutputSnapshot`、`OutputMonitor`+`FrbOutputMonitor`（`audioOutputSnapshot`）、端点标签与同名消歧（container/id）。
  - `playback_controller.dart`：Dart 侧播放编排。`QueueStateMachine`（`packages/pm_domain`）负责队列/四模式/随机历史/首尾/不可用跳过；pc_core v4 持久化队列/当前/进度/模式/音量（v3 表结构沿用）；200ms 轮询引擎快照驱动进度更新、自然播完与自动前进；命令串行化；显示层面通过 `ChangeNotifier` 与 `currentInfo` 投影。S1-04 增加输出状态机：250ms 轮询输出快照（COM revision 只观测）、启动读选择/不建流、follow 默认变化/无默认暂停与不自动续播、显式切换 busy/失败回滚、显式掉线暂停/不 fallback、同 ID 回插仅恢复绑定、同名不同 ID 不绑定、启动不可用阻止播放；输出切换期间暂停进度 poll，失败/成功清除错误。
  - `player_bar.dart`：当前曲信息/打开正在播放、唯一的模式按钮（四选一菜单）、上一首/播放暂停/下一首、进度条与时间、队列开关、静音与音量滑块。空队列显示“队列为空 · 未在播放”并禁用 transport/进度（模式菜单仍可用）。
  - `queue_panel.dart`：队列面板（`存为歌单` 空队列禁用，非空打开 PC7 表单：队列快照按首次出现去重、摘要/重复提示、取消/Esc/遮罩不创建、失败留输入重试、保存中防重复、成功 Toast“查看”；`清空` 保留当前且 ≤1 首/空禁用以 tooltip 说明；≥1 首时显示行，支持拖拽/上移/下移/移除/点击播放；空态与单曲说明；打开时显式取焦，Esc 关闭并回焦保存按钮）。
  - `playback_widgets.dart` / `now_playing_page.dart`：模式菜单（四项单选+文案+当前已选+空/单曲说明+Esc 关闭+回焦）、进度/音量滑块、封面占位、基础“正在播放”页（封面/标题/歌手、一个模式按钮、transport、进度、音量；无心形/＋号/歌词/动画，留 S1-06+）。
- `lib/playlists/`（S1-05）：
  - `playlist_helpers.dart`：名称 1–60/描述 0–300 的 trim 校验与精确文案；默认名 `播放队列 YYYY-MM-DD HH:mm`（本地时间，重名追加全角“（2）”…）；队列快照首次出现去重/重复计数；请求 ID 生成。
  - `playlist_dialogs.dart`：存为歌单（PC7）；编辑信息（dirty 取消/Esc/遮罩/返回确认，412 冲突区最新名称/描述，重新载入/基于最新版重试，不自动覆盖；保存失败内联；外部删除进入 `歌单已被删除` 不可重试态）；删除确认（`PlaylistDeleteOutcome` 最新名称；412 载入最新名称/描述/曲目数并要求再次确认；外部删除禁用；失败留框 inline；取消默认焦点）与批量移除确认；描述计数按 trim 后 UTF-16 长度。
  - `playlist_add_dialog.dart`：添加歌曲（220ms 搜索、分页取全、已添加置灰、有顺序多选、已选计数、空结果、加载失败重试、412 保持有效选择/更新已添加/提示精确、取消后刷新页面、`PlaylistAddOutcome` 返回本次实际追加数；外部删除终态）。
  - `playlist_detail_page.dart`：歌单详情（播放全部/行播放以歌单快照建队、空态、缺文件标记、`已添加`/搜索在对话框、编辑/添加/更多/删除、选择模式计数/移除所选/取消、单曲移除+SnackBar 6 秒 Undo 原位恢复及冲突/失效提示、412 保留选择重载、错误横幅、加载失败重试 vs 找不到、离开歌单由 HomeShell 关闭 Undo SnackBar、回焦约定）。
  - `lib/all_songs_page.dart`：S1-02 规范页（搜索/分页/排序/改序/定位/跟随）。进入时当前曲来自 `PlaybackController.currentInfo`；点行通过 `HomeShell` 调 `PlaybackController.playFromLibrary`，按**全库手动顺序**建立队列（与当前排序/搜索视图无关）并从被点曲目开始。
  - 旧 `lib/library_page.dart` 是 S1-01 旧界面，主程序已不导航到它；仍由旧集成测试作回归（过渡技术债）。
- `lib/library_home_view.dart`：音乐库页；保留 S1-01 添加/重扫/根管理与扫描摘要 + 基本专辑网格（点专辑→按专辑名搜索进入 All Songs）。
- `lib/library_prefs.dart`：偏好 JSON `library_view.json`（`sortField`/`sortDirection` + `output`：`{"mode":"follow"}` 或 `{"mode":"explicit","id","name","container"}`）；读写同一 store 串行化、保留未知键、temp+rename；缺失/损坏回退 follow；空名称显式选择按 id 回显并保持绑定；默认 `%LOCALAPPDATA%\personal-music\library_view.json`，`PM_PC_DATA_DIR` 可覆盖。
- `lib/settings_page.dart`：侧栏“设置”→“播放与音效→输出设备”；说明 `WASAPI 共享模式 · 仅影响这台电脑的播放`，当前值/不可用 warning/inline error（role=alert）/busy（禁用+liveRegion）/snapshot error；弹窗首项不可用、跟随动态默认/无设备、活动端点 `name · adapter` + 默认后缀（同名 container/id）、选中语义、Esc/关闭/选择后回焦；busy 时弹窗选项禁用。
- 曲库/持久化（`services/pc_core`）：schema v4；`library_roots`/`tracks`/`scan_runs`/`library_state` + `playback_state`（单行：queue_json/current_index/position_ms/play_mode/volume/updated_at）+ `playlists`/`playlist_items`（名称/描述 trim 校验、version、create_request_id UNIQUE 幂等、成员 position/track_id、FK playlist→items CASCADE、无 tracks FK 以保留缺失/库外 ID）；默认 `%LOCALAPPDATA%\personal-music\library.sqlite`，封面 `covers/`。v1/v2/v3→v4 迁移保留曲库/播放状态；8 个版本化/幂等/事务 Store API（详见 pc_core README）。
- `packages/pm_domain`：纯 Dart `QueueStateMachine`/`PlaybackMode`/`QueueMove`/`QueueEditResult`（无 Flutter/IO 依赖），111 个单测；web/Android 后续可复用语义与测试向量。
- 测试专用依赖：`apps/pc` dev_dependency `sqlite3 2.9.4` 仅用于集成测试另开 SQLite 连接、以触发器注入写失败/临时改名成员表模拟加载失败（产品运行期依赖不变，pc_core 已传递依赖同一版本）。
- Rust：`native/rust_core/src/engine.rs` 线程化 `AudioEngine`（每首单文件播放、暂停/seek/stop、引擎级运行时 gain 在暂停/切歌/新 session 保留）；`metadata.rs` lofty 0.26.0；`endpoints.rs` COM 活动渲染端点/监听（`output_snapshot`；独立 MTA listener 只递增 revision；`wasapi:<raw>` 与 cpal 对齐）；CLI `outputs`/`output-watch`；FRB `audioOutputSnapshot()`/`AudioOutputEndpoint`/`AudioOutputSnapshot` 与已有 API；生成 Dart API。`audio_play` 的 `device` 选择器用于输出选择。
- SQLite：`sqlite3_flutter_libs 0.5.42` 打包 `sqlite3.dll`；首次/clean 构建需网络约 3 分钟，增量约 20 秒以内。
- 测试临时目录写 `apps/pc/build/pm-test-tmp`（受限 shell 中 app 不能写系统 Temp）。

## 构建（本机中文路径的必需入口）

```powershell
# 仓库根目录；自动建立 subst P: 并加载 scripts\env.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1 -Clean   # 重新下载 SQLite 源码（约 3 分钟）
.\apps\pc\build\windows\x64\runner\Debug\personal_music_pc.exe
```

- 工具链：Flutter 3.50.4 / Dart 3.14.4；VS Build Tools 2022（MSVC 14.44、CMake 3.31.6、Ninja 1.12.1）；Rust 1.101.0 MSVC；FRB 2.13.0；应用依赖 `pm_domain`（path）、`pc_core`（path，含 pinyin/unorm）。
- 中文路径绕行见 [PC 工具链证据](../../docs/evidence/2026-12-25-pc-toolchain.md)。当前仅 Debug 构建；无 Windows release/安装包/签名。

## 测试

```powershell
# 先 . .\scripts\env.ps1（PowerShell 5.1 加 -ExecutionPolicy Bypass）
dart test        # services/pc_core：196；packages/pm_domain：111；各自目录运行
flutter analyze --no-pub     # apps/pc：No issues found
flutter test --no-pub        # 9 passed（format 1 + output_device 4 + playlist_helpers 4）
flutter test integration_test -d windows --no-pub   # 50 passed + 2 skipped(opt-in soak + opt-in real default switch)；逐文件重编，约 7 分钟；audio 项会短暂发声

# 30 分钟队列长稳（真实引擎、静音 WAV、repeatAll；默认跳过）：
$env:PM_PLAYBACK_SOAK_SECONDS='1800'
flutter test integration_test\playback_soak_test.dart -d windows --no-pub

# 真实 Windows 默认输出切换（默认跳过；会短暂修改系统默认并在 finally/外层命令恢复）：
$env:PM_OUTPUT_REAL_DEFAULT_SWITCH='1'
flutter test integration_test\output_real_default_switch_test.dart -d windows --no-pub
```

- 集成测试使用的环境变量：`PM_PC_DATA_DIR`（`library_default_store_test`）、`PM_BIG_LIBRARY_ROOT`（`library_big_scan_test`、`all_songs_big_library_test`）、`PM_OUTPUT_REAL_DEFAULT_SWITCH=1`（仅 `output_real_default_switch_test`，默认跳过）；本机：`P:\apps\pc\build\pm-test-tmp\default-ui`、`P:\apps\pc\build\pm-big-library`（120 文件派生库复制件）。
- 集成测试（S1-05 最终 **50 passed + 2 skipped**）：S0 `audio_bridge_smoke`/`audio_probe`；S1-01 `library_scan`/`library_ui`/`library_default_store`/`library_big_scan`；S1-02 `all_songs_ui`/`all_songs_follow_edit`(2)/`all_songs_big_library`/`all_songs_playback`；S1-03 `playback_queue_modes_test`(9)/`playback_real_audio_test`(2)；S1-04 `output_device_test`(10)/`output_real_audio_test`(1)；S1-05 `playlist_queue_save_test`(3)/`playlist_edit_add_test`(2)/`playlist_remove_delete_test`(5)/`playlist_edge_persistence_test`(7)。opt-in 跳过 2：`playback_soak_test`、`output_real_default_switch_test`（后者以 `PM_OUTPUT_REAL_DEFAULT_SWITCH=1` 单独运行 1 passed，S1-04 证据）。
- S1-03 测试覆盖：
  - `playback_queue_modes_test`（假 audio backend + 静音 WAV 库）：空队列/单曲队列与模式菜单空/单曲说明/已选状态/回焦；repeatOne 自动重播；sequential 播完停住保留当前、再按播放从 0 重播；全库手动顺序队列、队列上移/下移/移除/清空保留当前/清空禁用；暂停/恢复/seek/音量/静音；多曲模式切换不调用引擎、不改队列/当前/进度；自然结束后 keep queue 前进；shuffle 不改队列；重启（store 关闭重开）恢复队列/当前/进度/模式/音量且保持暂停；基础正在播放页单模式按钮/transport/Esc 回焦；缺失曲目跳过 Toast；无可播放队列停止提示；pending 自动结束不跳过多余曲目（慢命令+手动下一首竞态回归）；恢复时过滤未知 ID 且孤儿进度归零。
  - `playback_real_audio_test`（真实 FRB 引擎 + 静音 WAV，fake metadata + 真实 SQLite）：自然播完自动切到下一首；暂停/恢复；手动下一首/上一首；运行时音量 `audioSetGain`；重启后保持暂停（不自动出声）、按保存进度续播、模式/队列/进度恢复。
  - `playback_soak_test`：30 分钟连续 repeatAll 队列播放；最终 1800 s / checks=1778 / transitions=461 / maxNonPlayingStreak=1 / streamErrors=0 / 结束时 playing、队列仍 6 首；日志含约 elapsed 730–851s 的 2 组外部桌面 pointer-down 诊断（非测试脚本；无错误），详见 [S1-03 证据](../../docs/evidence/2026-12-25-pc-playback-s1-03.md)。
- S1-04 测试覆盖：
  - `output_device_test`（假 `OutputMonitor` + 假 `AudioBackend` + 真实 SQLite/静音 WAV，10 项；含 QA P1 回滚后 follow 恢复、QA P2 单次无默认不暂停两个回归）：设置/说明/默认后缀/selected/焦点/Esc；显式选择（暂停态）持久化 id+name+container、无引擎调用、重建后仍选中且按播放才用 B；follow 默认切换播放中自动重建保留位置、暂停态更换丢弃旧会话并按新默认续播；显式播放中切换 busy/禁用/进度保留、默认变化不影响；显式掉线暂停/位置保留/不 fallback/提示；同 ID 回插仅恢复绑定不自动播放、同名不同 ID 不绑定；启动显式不可用不建流并阻止 Play、改 follow 清除但保持暂停；follow 无默认暂停、恢复默认不自动；失败回滚旧流/错误/进度；QA P1 回归（默认变化与手动切换失败回滚竞态后 follow 恢复新默认）；QA P2 回归（单次无默认快照不暂停、下一快照默认 B 时自动切 A→B）。
  - `output_real_audio_test`（1 项，真实 COM+真实引擎）：6 个活动端点、默认 USBAudio2.0、listener true/error 空；默认起播；显式到 HECATE GM500 并回 follow，engine deviceName 与进度（1132→1472ms）保持，偏好 explicit→follow。
  - `output_real_default_switch_test`（1 项，opt-in `PM_OUTPUT_REAL_DEFAULT_SWITCH=1`）：真实改 Windows 默认 USBAudio2.0→HECATE GM500→恢复；revision 0→1→2；follow 引擎跟随/恢复、保留进度 1232ms、最终 playing/default；helper 见 `integration_test/support/set_default_output.ps1`（仅测试，eConsole，finally+外层恢复）。
- S1-05 测试覆盖（17 项；均真实 SQLite + 合成静音 WAV/假后端；部分用测试专用 SQLite 触发器/改名表注入失败）：
  - `playlist_queue_save_test`（3）：重复队列去重/摘要/重复提示、取消/Esc/遮罩、保存后不自动跳转/Toast 查看、焦点回按钮、播放/队列/位置不变、默认名避重（2）、触发器 INSERT 失败留输入重试只建一个。
  - `playlist_edit_add_test`（2）：播放全部/行播放歌单快照、缺失行占位；添加歌曲搜索/无结果/已添加禁用/勾选顺序/多选切换/追加/成功数量/回焦/播放不变；编辑信息 60/300 校验 helper、dirty 取消（仅改名称的遮罩与取消路径）、继续编辑/放弃、保存与回焦、412 冲突面板/字段禁用/焦点/重新载入/重试且不循环。
  - `playlist_remove_delete_test`（5）：单曲移除立即/Undo 原位/队列与播放不变/Undo 冲突提示与最新重载；批量选择（复选框/行）/确认取消/412 保留选择/重试/回焦；删除 more 菜单（默认焦点、取消、412 最新名称与摘要、显式再次确认、只删歌单、回前视图、Toast 最新名、队列不变）；侧栏 `…` hover/focus 显示与编辑/删除当前歌单；离开歌单撤销条关闭。
  - `playlist_edge_persistence_test`（7）：队列保存 trim 60/300 边界与计数 301/300→300/300；加歌 412 重新校验/重试实际 Toast/取消后刷新/二次冲突取消刷新；空歌单/缺失曲目跳过/列表保留；Store+HomeShell 重开持久化；触发器 UPDATE 失败留草稿重试；编辑/删除/加歌外部删除进入不可重试态并刷新；临时改名 `playlist_items` 模拟加载失败→重试按钮/侧栏重选重载/成功清 banner。
- 旧 `library_page.dart` 测试（`library_ui_test`/`library_default_store_test`）在实现迁移后仍通过。

## 已验证（2026-12-25 S1-05 摘要；S1-04/S1-03 历史保留）

- S1-05：`services/pc_core` format/analyze 0 / **196 passed**（+28，schema v4/迁移/请求幂等/version/事务/隔离）；Flutter analyze 0 / unit **9 passed**（+4）；Windows 集成 **50 passed + 2 skipped**（新增 17；skipped 为 opt-in 30 分钟 soak 与 opt-in 真实默认切换）；Rust 61 / pm_domain 111 回归通过。`qa-s105` 初始 0 P0/P1、P2×5/P3×5；lead 已修 P2-1..5（Undo 离开关闭、加歌 412 取消刷新、删除 412 展示最新版再确认/最新名 Toast、notFound 终止重试、加载失败重试与重置）与 P3-7/8/9（trim 计数、侧栏 hover/focus 菜单、成功重载清错误），修复后只读复核确认修复成立、无新 P0/P1/P2（剩余 P3 见限制与 S1-05 证据 §4）。
- 真实输出：`output_real_audio_test`（真实 COM + 真实引擎）6 端点；显式选 HECATE GM500 并回 follow，engine deviceName 与进度（1132→1472ms）保持；`output_real_default_switch_test`（opt-in）真实 Windows 默认 USBAudio2.0→HECATE GM500→还原，COM revision 0→1→2，follow 引擎跟随/恢复且保持 1232ms 进度；helper `integration_test/support/set_default_output.ps1` 临时改系统默认（eConsole）并恢复（finally+外层），普通测试默认跳过。（S1-04 证据）
- Rust：`cargo fmt --check` 0、`cargo test --offline` **61 passed**（+11 endpoints/CLI）、`cargo clippy --offline --all-targets -- -D warnings` 0、`cargo check`（apps/pc/rust）0；FRB codegen 2.13.0 重新生成 `lib/src/rust/` 与 `rust/src/frb_generated.rs`。本机 `outputs`：6 个活动端点、默认 USBAudio2.0、listener true、error 空；6/6 ID 顺序与 cpal 一致。
- `packages/pm_domain`：format 0 / analyze 0 / **111 passed**；`services/pc_core`：format 0 / analyze 0 / **196 passed**（S1-05 schema v4/歌单；S1-04 时为 168）。
- Flutter：`flutter analyze --no-pub` 0；`flutter test --no-pub` **9 passed**（format 1 + output_device 4 + playlist_helpers 4）；Windows 集成 **50 passed + 2 skipped**（S1-04 时为 33 passed + 2 skipped）。
- 真实输出：`output_real_audio_test`（真实 COM + 真实引擎）6 端点；显式选 HECATE GM500 并回 follow，engine deviceName 与进度（1132→1472ms）保持；`output_real_default_switch_test`（opt-in）真实 Windows 默认 USBAudio2.0→HECATE GM500→还原，COM revision 0→1→2，follow 引擎跟随/恢复且保持 1232ms 进度；helper `integration_test/support/set_default_output.ps1` 临时改系统默认（eConsole）并恢复（finally+外层），普通测试默认跳过。
- 独立只读 QA `qa-s104` 发现：0 P0；1 P1（follow 模式下手动切换失败回滚后可能永久停在旧默认：默认已变但快照已更新，旧逻辑不再触发切换）；2 P2（COM 默认/枚举竞态误判无默认；切换异常时 busy 标志可能永久卡住）；若干 P3（aria-busy/读取前 busy、失败错误残留、dispose 竞态、prefs 并发读改写/固定 tmp、COM 错误未上屏、空名称显式选择重启丢绑定）。lead 已修 P1/P2 与可落地 P3：follow 不变式（播放流必须跟随当前默认，不依赖 oldDefault 变化）+ QA P1 回归测试；Rust 先枚举后取默认；Controller 连续两次无默认快照才暂停；`_attemptOutputSwitch` try/finally 释放 busy；成功 Play/切换清 `_outputError`；重启 dispose guard；prefs 写入串行化+唯一临时名；空名称按 id 保持/显示；设置页显示 snapshot.error；busy 时弹窗选项禁用。未实现/保留：真正 aria-busy 属性、读取快照前 busy（按钮在 dialog 关闭后到 controller 进入 busy 间有毫秒窗口）、listenerActive=false 上屏、真实设备失败注入。QA 修复后快速只读确认：修复成立、无新 P0/P1（其提醒的 `_outputNoDefaultPolls` 重置已补并加测试 10）。
- 日志/哈希、完整命令与边界：[S1-05 验证](../../docs/evidence/2026-12-25-pc-playlists-s1-05.md)、[S1-04 验证](../../docs/evidence/2026-12-25-pc-output-device-s1-04.md)、[S1-03 验证](../../docs/evidence/2026-12-25-pc-playback-s1-03.md)、[S1-02 验证](../../docs/evidence/2026-12-25-pc-all-songs-s1-02.md)、[S1-01 验证](../../docs/evidence/2026-12-25-pc-library-s1-01.md)、[P0 验证](../../docs/evidence/2026-12-25-pc-audio-probe.md)。

- S1-03 归档：Rust 50 / pm_domain 111 / pc_core 168 / Flutter 集成 22 passed + 1 skipped（3m27s）；30 分钟 soak 1800 s、461 次自然切歌、0 streamErrors、最终 playing/队列 6 首（`maxNonPlayingStreak=1`；2 次外部 pointer-down 诊断已披露）；QA `qa-s103` P1/P2 已修或登记为限制。

## 限制 / 未验证（S1-05、S1-04 新增 + S1-03 历史）

- **S1-05 真实网络/多端 412 未验证**：所有 412/冲突/notFound 由同一 SQLite Store 的外部写入构造；无 HTTP 服务、If-Match/ETag 代理或第二设备，单进程单 `LibraryStore` 写者；真实用户 100+ 曲库、100+ 歌单/3k 曲目性能未测。
- **S1-05 失败注入范围**：SQLite 触发器只覆盖创建（INSERT）与编辑（UPDATE）的通用写失败；加歌/移除/批量/撤销/删除的通用 DB 写失败未逐一注入（412/notFound、删除失败与加载失败已有覆盖）；`sqlite3` 仅为测试 dev_dependency，连同一 DB 文件注入；加载失败以临时重命名 `playlist_items` 模拟。
- **S1-05 Undo/未知 ID/长度**：原生 SnackBar 6 秒，未实现悬停/聚焦暂停；离开歌单/切换歌单即关闭撤销条（不提供跨页 Undo）；队列含未知 track ID（正常 UI/启动不会出现；缺文件可正常保存）时存歌单会得到不可成功的通用 `保存失败，请重试。`；名称/描述按 trim 后 UTF-16 code units 计数（emoji 记 2，与 Store 一致）。
- **S1-05 UI 覆盖与 P3**：未做 UI 级保存中连点/Esc/遮罩重入自动化（`_saving` 同步置位 + 禁用 + PopScope + requestId 复用由 QA 代码复核）；侧栏 `…` hover 有测试，focus-visible 仅代码核对；单曲移除/撤销/批量移除的 notFound（`_markDeleted`）分支无 UI 回归；加歌对话框在“歌单已被删除”终态仍可勾选（提交按钮已禁用，P3 视觉）；静默重载失败只有横幅，重试靠再次点侧栏当前歌单（nonce）；外部删除后页面停留“找不到这个歌单”+返回（不自动回退/不弹删除 Toast，侧栏已同步）；`_SidebarPlaylistItem` 无 Key（pure 视觉）；`_saveQueueAsPlaylist` 的队列快照在 `await listPlaylists()` 之后取（窗口极小）。
- **S1-05 范围**：无侧栏新建歌单入口（创建来自队列，S1-06 的 ＋号/新建后续）；无收藏/最近页；无 S1-06 心形/＋号/正在播放改造；无 App 在线歌单/离线只读/墓碑（S3）；无歌单拖拽排序（PRD 不要求）；收藏/离线下载尚不存在。
- **S1-04 真实物理掉线/回插未验证**：本机有 6 个活动端点（USB 音频 USBAudio2.0/HECATE GM500、HDMI MG27Q/ARZOPA、Steam 虚拟端点），但未做物理拔插或安全禁用，故“至少内置+1 可插拔端点掉线/回插”验收条款记为未验证；掉线暂停/不 fallback/不可用行/同 ID 回插/同名不同 ID/启动不可用/失败回滚由 `output_device_test`（假 monitor/backend）覆盖。真实 COM 枚举、真实显式切换、真实默认变化（opt-in）已测。
- **真实同名多端点/失败注入/启动真实不可用**：本机无同名端点（标签消歧仅单测合成数据）；真实引擎播放失败→回滚仅 fake；真实缺失端点启动未移除端点测试。
- **S1-04 COM 行为**：回调只递增 revision；Controller 250ms 轮询，非事件推送；“立即暂停”是轮询周期量级（真实默认切换测试未测时延上限）；真实热插拔 add/remove/state 回调未由物理事件验证（默认变化 revision 已验证）；COM 每 250ms 实时枚举开销未基准；`listener_active=false` 未上屏（`error` 已在设置页显示）。
- **S1-04 默认切换 helper**：`set_default_output.ps1` 用未公开 IPolicyConfig::SetDefaultEndpoint(eConsole) 临时改默认；`finally`/外层恢复；异常强杀可能不恢复；默认运行跳过（`PM_OUTPUT_REAL_DEFAULT_SWITCH=1`）；不参与产品运行。真实测试缺少第二活动端点时会提前返回跳过（本机有第二端点并实跑）。
- **S1-04 设置/语义/EQ**：S1-04 时侧栏为音乐库/所有歌曲/设置/音频探针（S1-05 后加歌单组）；设置页是输出选择唯一消费方，探针页仍独立 cpal 设备下拉、未联动（打开探针会暂停主播放器）；EQ 页 S2-02 未实现，与 EQ 共享输出/EQ 不改输出未验证；busy 非 aria-busy 而是 liveRegion+禁用；弹窗选项 selected+button+inMutuallyExclusiveGroup（无 radio role）；无读屏全量审计；窄窗口/响应式沿用 S1-03 限制；`LibraryPrefsStore` 串行化限于同一 store 实例（HomeShell 内同一 prefs 实例；跨 store 实例并发写未串行化）。
- **S1-04 过期错误/失败限制**：错误在成功 Play/切换、回插、重选时清除；自动 follow 默认切换失败时直接暂停并报告“无法切换到 X，播放已暂停。”，不尝试回滚到旧流；真实失败路径未注入。P1 回归通过 `refreshOutputSnapshotForTest` 手动触发快照（生产为 250ms 定时器）。
- **S1-04 保留的 QA P3**：按钮在设置页读取快照进入 controller busy 前存在毫秒级可重复提交窗口；真正 ARIA busy 字段无（Flutter 3.50 无此语义）；COM listenerActive=false 未上屏；真实设备回滚失败路径未做。
- **队列入口（S1-03 历史限制）**：S1-05 已启用“存为歌单”；**没有独立“加入队列/插入/下一首播放”入口**；点 All Songs 行按全库手动顺序重建队列，歌单页面按歌单快照建队；专辑仍只是按名搜索。
- **随机历史不持久化**（按契约）：重启后 shuffle 以当前曲为起点重建历史；一轮不重复/不立刻重复由 pm_domain 单测覆盖，UI 只做模式切换/自动前进冒烟。
- **切歌依赖 200ms 轮询**：自然播完到下一首之间有短暂 gap；引擎逐首重建 stream，无预取/gapless；不要求跨格式 gapless。30 分钟 soak 每秒采样的最大非 playing 观测见证据。
- **进度持久化**：暂停/seek/切歌/模式/队列编辑/音量立即保存；播放中每秒保存位置。崩溃/强杀最多回退约 1s 进度；重启始终暂停、不自动播放。
- 音量：0..1 线性引擎增益，无独立“已静音”持久状态；静音按钮在 0 与 1 间切换（不恢复之前音量）；滑动停止时才提交，未做听感/响度验证（本轮素材为静音 WAV）。
- **素材**：S1-03 使用测试内生成的 48kHz 单声道静音 WAV（2.5–5s）；`playback_queue_modes_test` 另用假 backend；S1-02 的 `all_songs_playback_test` 仍用 3 个真实带标签短夹具。不是用户真实曲库，也没有商业曲目。
- 不可用曲：依赖 S1-01 `isMissing` 标记；跳过/无歌提示已测试；文件在播放中被删除/读取失败的运行中行为未做失败注入；播放失败只给 SnackBar、不自动跳过。
- 缺失行保留、清空只保留当前、移除当前切到下一可播放；移除当前后的具体新索引由 pm_domain 规则决定并由测试覆盖。
- 无队列插入/去重管理（当前队列由全库顺序；重复 trackId 允许但未在 UI 中产生）；拖拽排序未做自动化；模式菜单键盘方向键/循环导航、radio role、aria-haspopup/expanded 未做（当前只做 selected Semantics + Esc 关闭/回焦）；队列面板关闭后不自动还焦、行内移除重建后 Esc 可能失效；默认窗口 1280 与测试 1400×900 已验证，更窄窗口底栏可能溢出（未做响应式）；无 PlaybackController 独立单测/失败注入，pathResolver 抛错只做代码修复。
- 侧栏现有“音乐库/所有歌曲/歌单/设置/音频探针”；最近播放/收藏未实现（S1-06/S2）；歌单已实现但无侧栏新建入口。基础正在播放页无心形/＋号/歌词/动画（S1-06/S2）。
- 未做：真实引擎/输出设备失败注入、3k 性能、用户真实 100+ 曲库日常、音频探针与主播放器的并发所有权（打开探针会先暂停并释放主播放器引擎会话；探针未联动输出设置）。
- 旧 `LibraryPage` 仍保留（仅测试）；未推送远端，CI 未远端执行（已加 pm_domain 测试步骤）；Rust 生成绑定需提交；未做 release/安装包/签名/许可证归集。

## 下一步（S1-06）

S1-06 播放页（PC6）、心形（PC 本地收藏）与＋号加歌单：局部状态更新，点击心形/＋号不重建播放页、不重播动画、不丢焦点/进度；＋号菜单/已加入/新建；失败不显示假成功（PC 收藏/最近页可后置）。随后 S1-07 真实 100+ 曲库日常验收与估算更新；S1-05 的真实网络/多端 412、Undo 暂停/未知 ID、失败注入范围与 S1-04 的真实物理热插拔/同名多端点/S2-02 EQ 共享输出等限制在相应后续切片或验收中处理。
