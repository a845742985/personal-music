# personal-music · Windows 桌面端（PC-first）

本目录是 Windows PC 端 Flutter 应用。所有者已决定 **App 测试延后、先完成 PC 端开发**。

**当前状态（2026-12-28，S2-04 UI 修复 + S2-01 APE/Opus 产品路径接入后）**
- **P0 音频探针通过（带限制）**；**S1-01** 曲库扫描/身份/SQLite、**S1-02** 所有歌曲/排序/搜索/分页/定位/改序/基本专辑、**S1-03** 队列/四模式/持久化/重启恢复/基础播放页、**S1-04** 输出设备（PC1）、**S1-05** 歌单（PC7/PC8）、**S1-06** 播放页/心形（本地收藏）/＋号加歌单（PC6）均已关闭（带范围限制）；**S2-02 基础 EQ（共享规格+PC）** 已完成（带范围限制）。
- **S2-04**（封面 128/256/512 分级缓存与失效、最近播放 schema v6、收藏/最近页、封面变体接入、3000 首性能基线）已实现并提交，独立 QA 结论为**有条件通过**（0 P0/P1）；本轮修复 QA P2-1 封面回收接线、P2-2 收藏页加载竞态、P2-3 收藏页取消失败提示，并补集成回归（详见 [S2-04 UI 修复证据](../../docs/evidence/2026-12-28-pc-s2-04-ui-fixes.md)）。
- **S2-01** APE/Opus：LGPL-only FFmpeg sidecar、Rust 解码路由（`ape`/`opus`）、`pc_core` 扫描 allowlist（`.ape/.opus`，`.ogg` 明确不入库）、探针文件选择器与真实扫描→播放集成测试已接入；**S2-01 的打包/启动自检、最终验收与 S2-05 由 lead 汇总，本 README 不把 S2-01/S2-05 写成已关闭**。
- **S1-07 未关闭**（外部条件：真实个人 100+ 曲库使用 1 天、远端 CI 绿；见 [S1-07 状态](../../docs/evidence/2026-12-25-pc-s1-07-status.md)）；**P1/S1、P2 整体未完成**；下一步 P2 剩余 S2-01/03/05 的收尾与 S1-07 外部门；原始 S0 的 Android 真机/LAN 端到端仍未验收。

## 页面与数据

- `lib/main.dart`：`RustLib.init()` 后进入 `HomeShell(outputMonitor: const FrbOutputMonitor())`（生产启用真实输出监控）。
- `lib/home_shell.dart`：主壳。侧栏“音乐库 / 所有歌曲(N) / 最近播放 / 收藏 / 歌单组 / 设置”+ 调试入口“音频探针”（页脚 `S2-04：收藏 / 最近播放`）；歌单行菜单（`…` 始终在 DOM/Tab 可聚焦，hover/focus-within 显示）编辑/删除；顶部共享“专辑 / 歌曲”页签（同一 AllSongsPage、唯一选中）；歌单视图旁路该页签，记录进入前视图用于删除回退；底部 `PlayerBar`；右侧可开 `QueuePanel`；离开编辑顺序仍有 guard。主页持有 store、prefs、`PlaybackController`；没有第二份播放状态；注入 `outputMonitor` 时（生产经 main、测试可注入 fake）把同一 prefs 传给 `outputPrefs`，否则保持 S1-03 旧行为；S2-02 起把同一 prefs 传给 `eqPrefs`。设置页（`settings_page.dart`）只读 Controller 的输出/EQ 投影并写回同一 prefs（EQ 弹层也读写 PC1 同一输出设置）。S1-05 增加歌单列表加载/重载、`PlaylistPage` 路由、队列“存为歌单”弹窗与 Toast“查看”、当前歌单删除回退、重选刷新 nonce、离开时关闭歌单 SnackBar。S1-06 `_open` 创建并 await `FavoritesController.load()`、dispose 释放；把同一 favorites 注入 `PlayerBar`/`AllSongsPage`/`PlaylistPage`/`NowPlayingPage`；NowPlaying 的 `onPlaylistsChanged` → `_reloadPlaylists()`（加入歌单后刷新侧栏/歌单页摘要，不改播放）。S2-04 增加：收藏/最近页路由与唯一选中（两页旁路“专辑/歌曲”页签）；`_playCollection(ids, startTrackId)` 正常路径调用 `PlaybackController.startQueueFromIds`（注入 `playTrackOverride` 的旧测试仍走单曲 override）；`_onLibraryChanged` 在每次库扫描成功回调时刷新 roots/count/`dataVersion`、`reloadLibrary()`，并 `unawaited(store.pruneUnreferencedCovers())` best-effort 回收未引用封面（异常静默；初始化 `_open` 不调用 prune，避免启动时误删）。

- **S2-04 收藏 / 最近播放 / 封面变体**（`lib/collections/`、`lib/covers/`、`lib/favorites/`、`lib/playback/`）：
  - `collections/favorites_page.dart`：首载/重试/错误/空态、已有数据时静默刷新失败 banner+重试；按 `listFavoriteTrackIds` 顺序逐个 `getTrack`（N+1），未知/失效 ID 跳过并显示 `已跳过 N 个失效收藏（曲库中已不存在）`；missing 行保留、显示 `文件缺失`，行点击与播放按钮禁用；头部 `N 首歌曲`、`播放全部` 仅在可播项非空且非 loading 时可用；`播放全部`/行播放按当前收藏顺序排除 missing 后经 `onPlayCollection` 建队。**外部新增收藏**（PlayerBar 等）经 `FavoritesController.favoriteIds` 发现并解析追加；解析串行化（进行中再收到通知只排队一个 pass）、去重，每次 pass 重读当前收藏。**P2-2 修复**：`_load` 完成后对当前 `favoriteIds` 再合并/补解析，加载期间新增的收藏不会被旧快照覆盖，期间取消的收藏不会被加回。**P2-3 修复**：收藏页接管行心形 toggle（`CollectionTrackRow.onToggleFavorite` → `TrackFavoriteButton.onToggle`），`await favorites.toggle(id)` 后用仍挂载的页面 context 显示失败 SnackBar（`取消收藏失败，请重试。`/`收藏失败，请重试。`，liveRegion），并在后续成功后收起自己的旧错误条；行显示始终按 `favorites.isFavorite` 实时过滤，乐观隐藏与失败回滚由 controller 保证。
  - `collections/recent_page.dart`：`store.listRecentTracks(limit: 100)`（新→旧，可注入 loader）；missing 行保留禁用；仅监听 `PlaybackController.recentRevision` 静默重载（`_loadGeneration` 丢弃旧结果）；已有数据刷新失败显示 banner+重试；`播放全部`/行播放按当前最近顺序经 `onPlayCollection` 建队（与 All Songs 队列无关）。
  - `collections/collection_track_row.dart`：两页共用行：44 逻辑像素封面取 128 变体（store 回退原图/占位）、标题、`艺人 · 专辑`（可带 `文件缺失`）、时长、心形（`favorite-heart-<id>`）与播放（`favorite-play-<id>`/`recent-play-<id>`）；可选 `onToggleFavorite` 供收藏页接管错误提示，未传入时（最近页等）保持 `TrackFavoriteButton` 自身错误 SnackBar。
  - `covers/cover_variants.dart`：`coverVariantSizeFor(displaySize)`（≤64→128、≤192→256、否则 512）；封面路径一律经 `LibraryStore.coverFilePath/albumCoverFilePath`（变体缺失/不支持尺寸/被封面路径校验拒绝时回退原图或 null）。当前按逻辑像素选档，未考虑 DPR（P3-4，见限制）。
  - `favorites/favorites_controller.dart`：`load` 填充收藏 ID（失败 `loadFailed`）；`toggle` 乐观更新 + 单链串行写 + 仅最新操作可回滚 + 返回错误文案；S2-04 新增只读 `favoriteIds` 快照（含未落盘乐观状态）。
  - `favorites/track_favorite_button.dart`：局部 `ListenableBuilder` 心形；S2-04 新增可选 `onToggle`，设置后由调用方接管 toggle 与错误提示（收藏页）；未设置时行为与 S1-06 完全一致（PlayerBar/AllSongs/NowPlaying/Playlist 等）。
  - `playback/playback_controller.dart`：S2-04 新增 `recentRevision`（ValueNotifier<int>）；仅在 `backend.play` 成功的**新引擎会话** `_startCurrent` 中 `unawaited(store.recordRecentPlay(track.id))`，失败静默、不打断播放、不阻塞；暂停恢复/seek/切歌/输出切换/重启恢复不记录。

- `lib/playback/`（S1-03）：
  - `audio_backend.dart`：`AudioBackend` 接缝 + `FrbAudioBackend`（`audioPlay(path,{device})` 选择器、暂停、seek、stop、`audioSetGain`、`audioSetEq`、同步快照；快照含 `deviceName`/`outputFormat`）。
  - `output_device.dart`：`OutputMode`/`OutputSelection`（follow 不保存 ID；explicit ID+名称+容器）、`OutputEndpoint`/`OutputSnapshot`、`OutputMonitor`+`FrbOutputMonitor`（`audioOutputSnapshot`）、端点标签与同名消歧（container/id）。
  - `playback_controller.dart`：Dart 侧播放编排。`QueueStateMachine`（`packages/pm_domain`）负责队列/四模式/随机历史/首尾/不可用跳过；pc_core v4 持久化队列/当前/进度/模式/音量（v3 表结构沿用）；200ms 轮询引擎快照驱动进度更新、自然播完与自动前进；命令串行化；显示层面通过 `ChangeNotifier` 与 `currentInfo` 投影。S1-04 增加输出状态机：250ms 轮询输出快照（COM revision 只观测）、启动读选择/不建流、follow 默认变化/无默认暂停与不自动续播、显式切换 busy/失败回滚、显式掉线暂停/不 fallback、同 ID 回插仅恢复绑定、同名不同 ID 不绑定、启动不可用阻止播放；输出切换期间暂停进度 poll，失败/成功清除错误。S2-02 增加共享 EQ：`initialize` 读 `eqPrefs`（`state.eq`，缺失/损坏回退 flat）并 `backend.setEq`；`eqSettings`/`eqPresetName`/`eqError`；`setEqEnabled`/`applyEqPreset`/`setEqBandGain`（滑块实时 persist=false、释放 persist=true）/`setEqPreampDb`/`setEqPreampAuto`/`resetEq`；写入串行 `_opChain`，失败保留旧状态并 inline `均衡器设置失败，请重试。`，不重开流/不改队列；初始化 `setEq` 失败仅记 `eqError`。
  - `player_bar.dart`：当前曲信息/打开正在播放、心形（当前曲本地收藏，空队列占位禁用）、唯一的模式按钮（四选一菜单）、上一首/播放暂停/下一首、进度条与时间、队列开关、静音与音量滑块。空队列显示“队列为空 · 未在播放”并禁用 transport/进度（模式菜单仍可用）。
  - `queue_panel.dart`：队列面板（`存为歌单` 空队列禁用，非空打开 PC7 表单：队列快照按首次出现去重、摘要/重复提示、取消/Esc/遮罩不创建、失败留输入重试、保存中防重复、成功 Toast“查看”；`清空` 保留当前且 ≤1 首/空禁用以 tooltip 说明；≥1 首时显示行，支持拖拽/上移/下移/移除/点击播放；空态与单曲说明；打开时显式取焦，Esc 关闭并回焦保存按钮）。
  - `playback_widgets.dart` / `now_playing_page.dart`：模式菜单（四项单选+文案+当前已选+空/单曲说明+Esc 关闭+回焦）、进度/音量滑块、封面占位、S1-06 沉浸“正在播放”页（渐变背景/顶部说明/大封面/标题/艺术家/**心形+添加到歌单**/一个模式按钮/transport/进度/音量；一次性 220ms 入场淡入位移，心形/弹层不重建页面；**无歌词**）。
- `lib/favorites/`（S1-06）：
  - `favorites_controller.dart`：`ChangeNotifier`；`load` 读取收藏 ID 到 Set（失败空集并记 `loadFailed`，限制见下）；`toggle` 乐观本地同步 + 单链串行写入 + 最后持久化值回滚（旧操作失败不覆盖新意图）；返回 `收藏失败，请重试。`/`取消收藏失败，请重试。`；S2-04 增加只读 `favoriteIds` 快照（含未落盘乐观状态）供收藏页解析外部新增。
  - `track_favorite_button.dart`：局部 `ListenableBuilder` 心形（`Icons.favorite`/`favorite_border`，语义 `button+toggled+label+onTap`，可选 FocusNode）；失败用 SnackBar `liveRegion` 内容，不抢焦点；成功重试会收起此前自己的失败条（不误收其他 SnackBar）；S2-04 增加可选 `onToggle`，收藏页用页面级上下文接管错误提示，未设置时行为不变。
- `lib/playlists/`（S1-05/S1-06）：
  - `playlist_helpers.dart`：名称 1–60/描述 0–300 的 trim 校验与精确文案；默认名 `播放队列 YYYY-MM-DD HH:mm`（本地时间，重名追加全角“（2）”…）；队列快照首次出现去重/重复计数；请求 ID 生成。
  - `playlist_dialogs.dart`：存为歌单（PC7）；编辑信息（dirty 取消/Esc/遮罩/返回确认，412 冲突区最新名称/描述，重新载入/基于最新版重试，不自动覆盖；保存失败内联；外部删除进入 `歌单已被删除` 不可重试态）；删除确认（`PlaylistDeleteOutcome` 最新名称；412 载入最新名称/描述/曲目数并要求再次确认；外部删除禁用；失败留框 inline；取消默认焦点）与批量移除确认；描述计数按 trim 后 UTF-16 长度。
  - `playlist_add_dialog.dart`：添加歌曲（220ms 搜索、分页取全、已添加置灰、有顺序多选、已选计数、空结果、加载失败重试、412 保持有效选择/更新已添加/提示精确、取消后刷新页面、`PlaylistAddOutcome` 返回本次实际追加数；外部删除终态）。
  - `add_to_playlist_dialog.dart`（S1-06）：NowPlaying “添加到歌单”弹层；顶部当前曲；搜索/名称+`N 首`/已添加禁用+`已添加`；无歌单空态+主按钮；无结果+`清除搜索`；同一弹层新建（`新建歌单`/`歌单名称`/默认名避重/1–60/requestId 失败重试/返回列表保留搜索）；点选立即加入关闭；412 重载最新名称与成员态+精确提示；失败 inline 不关闭不假成功；保存中禁用+`正在添加…`；Esc/取消/遮罩/关闭，回焦由 NowPlaying 负责；`Semantics(namesRoute,label)` 标题关联。
  - `add_to_playlist_helpers.dart`（S1-06）：`nextCreatePlaylistName`（我的歌单/我的歌单 N）与 name/description 搜索折叠过滤，纯函数可单测。
  - `playlist_detail_page.dart`：歌单详情（播放全部/行播放以歌单快照建队、空态、缺文件标记、`已添加`/搜索在对话框、编辑/添加/更多/删除、选择模式计数/移除所选/取消、单曲移除+SnackBar 6 秒 Undo 原位恢复及冲突/失效提示、412 保留选择重载、错误横幅、加载失败重试 vs 找不到、离开歌单由 HomeShell 关闭 Undo SnackBar、回焦约定）；S1-06 非选择行增加心形（未知曲目占位禁用，点击不触发行播放）。
  - `lib/all_songs_page.dart`：S1-02 规范页（搜索/分页/排序/改序/定位/跟随）。进入时当前曲来自 `PlaybackController.currentInfo`；点行通过 `HomeShell` 调 `PlaybackController.playFromLibrary`，按**全库手动顺序**建立队列（与当前排序/搜索视图无关）并从被点曲目开始；S1-06 行尾心形，点击不触发行播放。
  - 旧 `lib/library_page.dart` 是 S1-01 旧界面，主程序已不导航到它；仍由旧集成测试作回归（过渡技术债）。
- `lib/library_home_view.dart`：音乐库页；保留 S1-01 添加/重扫/根管理与扫描摘要 + 基本专辑网格（点专辑→按专辑名搜索进入 All Songs）；S2-04 专辑卡封面改用 `albumCoverFilePath(size: 256)`（存在性检查/占位）；扫描成功后 `_run` 调 `onLibraryChanged` → HomeShell 刷新并触发封面 prune。
- `lib/audio_probe_page.dart`：S0-04 调试探针页（非曲库产品主路径）；文件选择器与提示文本自 2026-12-28 起接受 MP3 / FLAC / WAV / APE / Opus（仅扩展名过滤；真实解码由 Rust 引擎/FFmpeg sidecar 负责），探针仍与主播放器互斥（打开前暂停并释放主播放器引擎会话）。
- `lib/library_prefs.dart`：偏好 JSON `library_view.json`（`sortField`/`sortDirection` + `output`：`{"mode":"follow"}` 或 `{"mode":"explicit","id","name","container"}` + S2-02 `eq`：`specVersion:1,enabled,bandGains[10],preampDb,preampAuto,presetId`）；读写同一 store 串行化、保留未知键、temp+rename；缺失/损坏回退 follow；空名称显式选择按 id 回显并保持绑定；默认 `%LOCALAPPDATA%\personal-music\library_view.json`，`PM_PC_DATA_DIR` 可覆盖。
- `lib/settings_page.dart`：侧栏“设置”→“播放与音效→输出设备”；说明 `WASAPI 共享模式 · 仅影响这台电脑的播放`，当前值/不可用 warning/inline error（role=alert）/busy（禁用+liveRegion）/snapshot error；弹窗首项不可用、跟随动态默认/无设备、活动端点 `name · adapter` + 默认后缀（同名 container/id）、选中语义、Esc/关闭/选择后回焦；busy 时弹窗选项禁用。S2-02 增加“音效”区（当前预设名 + `调整音效`）与 `_EqDialog`（`eq-dialog`：8 个 `ChoiceChip` 预设、EQ 开关、10 段 ±12 dB/0.5 步进 Slider、preamp −24..+12/0.5 + 自动 chip、恢复默认/完成/关闭、Esc 关闭并回焦、初始焦点开关、标题 `Semantics(namesRoute,label)`、inline `eq-error`、输出设备行打开与设置页相同的 PC1 弹窗并写同一 prefs；滑块拖动实时送引擎、释放落盘；`EqSettings` 纯逻辑来自 `pm_domain`）。
- 曲库/持久化（`services/pc_core`）：schema **v6**；`library_roots`/`tracks`/`scan_runs`/`library_state` + `playback_state`（单行：queue_json/current_index/position_ms/play_mode/volume/updated_at）+ `playlists`/`playlist_items`（名称/描述 trim 校验、version、create_request_id UNIQUE 幂等、成员 position/track_id、FK playlist→items CASCADE、无 tracks FK 以保留缺失/库外 ID）+ `favorite_tracks`（track_id PK、created_at UTC 秒精度，无 FK，可保留失效 ID）+ S2-04 `recent_plays`（track_id PK、played_at UTC 文本、无 FK；`INSERT OR REPLACE` 置顶；读取跳过已不存在的 track 行，missing 行可记录/返回；limit 夹取 1..200；仅整表清空）；默认 `%LOCALAPPDATA%\personal-music\library.sqlite`，封面 `covers/`。v1–v5→v6 迁移保留所有旧表与数据；Store API：8 个歌单 API + `listFavoriteTrackIds`/`setTrackFavorite`/`playlistIdsContainingTrack` + `recordRecentPlay`/`listRecentTrackIds`/`listRecentTracks`/`clearRecentPlays` + 封面 `coverFilePath`/`albumCoverFilePath`（128/256/512 变体与回退；非法 `coverRelPath` 返回 null）与 `pruneUnreferencedCovers`（仅删缓存顶层未引用文件，保护所有 tracks（含 missing）引用及变体）。扫描 allowlist：`.mp3/.flac/.wav/.ape/.opus`（大小写不敏感；`.ogg` 明确不入库，sidecar 只解 Ogg Opus）。详见 pc_core README。
- `packages/pm_domain`：纯 Dart `QueueStateMachine`/`PlaybackMode`/`QueueMove`/`QueueEditResult`（无 Flutter/IO 依赖）；S2-02 增加共享 EQ DSP 规格 v1（10 段 RBJ peaking、preamp、8 预设、bypass、参考实现/系数/处理函数；`testdata/dsp/v1/{spec,presets,vectors,manifest}.json`，19 个黄金向量）；共 **281 个单测**（原 111 + EQ 170）；web/Android 后续可复用语义与测试向量；无 Flutter/IO 运行时依赖（`crypto` 仅 dev 用于 manifest 校验）。
- 测试专用依赖：`apps/pc` dev_dependency `sqlite3 2.9.4` 仅用于集成测试另开 SQLite 连接、以触发器注入写失败（收藏 `favorite_tracks` INSERT/DELETE；歌单 `playlists` UPDATE/INSERT）与临时改名成员表模拟加载失败（产品运行期依赖不变，pc_core 已传递依赖同一版本）。
- Rust：`native/rust_core/src/engine.rs` 线程化 `AudioEngine`（每首单文件播放、暂停/seek/stop、引擎级运行时 gain 在暂停/切歌/新 session 保留）；`metadata.rs` lofty 0.26.0；`endpoints.rs` COM 活动渲染端点/监听（`output_snapshot`；独立 MTA listener 只递增 revision；`wasapi:<raw>` 与 cpal 对齐）；CLI `outputs`/`output-watch`；FRB `audioOutputSnapshot()`/`AudioOutputEndpoint`/`AudioOutputSnapshot` 与已有 API；生成 Dart API。`audio_play` 的 `device` 选择器用于输出选择。S2-01 起支持 APE/Opus：`decode.rs` 按扩展名路由（`.mp3/.flac/.wav/.ape/.opus`，`.ogg` 不作为曲库格式），APE/Ogg Opus 由 `sidecar.rs` 调用 LGPL-only FFmpeg sidecar（ffprobe + ffmpeg 解码为 f32le，再按容差校验时长）整曲解码后播放；sidecar 定位顺序为 `PM_FFMPEG_SIDECAR`（目录或 ffmpeg.exe 路径）→ exe 同目录 → exe 同目录下 `ffmpeg/`；找不到/无效时明确报错，不回退系统 PATH 的 ffmpeg。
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
- **APE/Opus sidecar（S2-01）**：产品解码 APE/Opus 依赖独立构建的 LGPL-only FFmpeg 9.1 sidecar（`ffmpeg.exe` + `ffprobe.exe`），不在仓库内，也不使用系统 PATH 的 ffmpeg。开发时设置 `PM_FFMPEG_SIDECAR` 指向 sidecar 目录（本机 `D:\toolchains\ffmpeg-sidecar\bin`，或直接指向 `ffmpeg.exe`），例如：`$env:PM_FFMPEG_SIDECAR='D:\toolchains\ffmpeg-sidecar\bin'`；把两个 exe 放到应用 exe 同目录或其 `ffmpeg\` 子目录也可被自动发现。**`scripts\env.ps1` 现在会在该变量为空时默认填入 `D:\toolchains\ffmpeg-sidecar\bin`（已有值不覆盖）**，所以加载 env.ps1 后集成测试默认会真实运行 APE/Opus 用例；要验证“缺少 sidecar”的错误/跳过分支，先 `Remove-Item Env:PM_FFMPEG_SIDECAR`（或临时指向无效路径）。未配置时普通 MP3/FLAC/WAV 播放不受影响，APE/Opus 播放返回明确错误。`scripts\pc-build.ps1` 在 Windows 构建成功后调用 `scripts\copy-pc-sidecar.ps1`，把校验过的 `ffmpeg.exe`/`ffprobe.exe` 复制到 `build\windows\x64\runner\Debug\ffmpeg\`（该步骤要求 `PM_FFMPEG_SIDECAR` 指向 sidecar 包根目录如 `D:\toolchains\ffmpeg-sidecar` 或其 `bin` 目录；未设置、缺失或不匹配会使构建明确失败，不静默跳过）。运行时引擎按 `PM_FFMPEG_SIDECAR` → exe 同目录 → exe 同目录 `ffmpeg\` 的顺序查找，因此构建产物无需再设环境变量即可播放 APE/Opus。集成测试 `ape_opus_playback_test` 未设置该变量时会显式 skip 并打印原因，不得计为通过。

## 测试

```powershell
# 先 . .\scripts\env.ps1（PowerShell 5.1 加 -ExecutionPolicy Bypass）
dart test        # services/pc_core：228（S2-04 基线 224 + S2-01 同步的扫描 allowlist/封面路径边界 4）；packages/pm_domain：281；各自目录运行
flutter analyze --no-pub     # apps/pc：No issues found
flutter test --no-pub        # 17 passed（format 1 + output_device 4 + playlist_helpers 4 + favorites_controller 4 + add_to_playlist_helpers 2 + eq_prefs 2）
flutter test integration_test -d windows --no-pub   # 全量约 9–10 分钟；逐文件重编；audio 项会短暂发声；计数见下

# 收藏/最近/封面变体回归（11 项，含本轮新增 4 项 P2 回归）：
flutter test integration_test\favorites_recent_test.dart -d windows --no-pub

# 真实 APE/Opus 扫描（真实 FRB 元数据）+ 真实引擎播放（env.ps1 默认已设 PM_FFMPEG_SIDECAR；未设置时 skip 并打印原因）：
$env:PM_FFMPEG_SIDECAR='D:\toolchains\ffmpeg-sidecar\bin'   # 如已由 env.ps1 设置可省略
flutter test integration_test\ape_opus_playback_test.dart -d windows --no-pub

# 30 分钟队列长稳（真实引擎、静音 WAV、repeatAll；默认跳过）：
$env:PM_PLAYBACK_SOAK_SECONDS='1800'
flutter test integration_test\playback_soak_test.dart -d windows --no-pub

# 真实 Windows 默认输出切换（默认跳过；会短暂修改系统默认并在 finally/外层命令恢复）：
$env:PM_OUTPUT_REAL_DEFAULT_SWITCH='1'
flutter test integration_test\output_real_default_switch_test.dart -d windows --no-pub
```

- 集成测试使用的环境变量：`PM_PC_DATA_DIR`（`library_default_store_test`）、`PM_BIG_LIBRARY_ROOT`（`library_big_scan_test`、`all_songs_big_library_test`）、`PM_OUTPUT_REAL_DEFAULT_SWITCH=1`（仅 `output_real_default_switch_test`，默认跳过）、`PM_FFMPEG_SIDECAR`（`ape_opus_playback_test` 必需；`scripts\env.ps1` 默认设为 `D:\toolchains\ffmpeg-sidecar\bin`，需验证 skip 时先 `Remove-Item Env:PM_FFMPEG_SIDECAR`；真正未设置时显式 skip 并打印原因，不计为通过）；本机：`P:\apps\pc\build\pm-test-tmp\default-ui`、`P:\apps\pc\build\pm-big-library`（120 文件派生库复制件）。
- 集成测试计数：S2-02 最终为 **62 passed + 2 skipped**；S2-04 UI 增加 `favorites_recent_test` 7 项后为 **69 passed + 2 skipped**（2026-12-28 UI 证据，开发者自测；独立 QA 抽跑 39/71 例）。本轮再增加 4 项收藏/封面回归与 `ape_opus_playback_test` 1 项 → 静态 **76 个用例**（74 个可运行 + 2 个 opt-in 默认跳过；未设置 `PM_FFMPEG_SIDECAR` 时为 73 passed + 3 skipped）。本轮实测（Windows，`PM_FFMPEG_SIDECAR=D:\toolchains\ffmpeg-sidecar\bin`）：`favorites_recent_test` **11 passed**、`ape_opus_playback_test` **1 passed**、`now_playing_favorites_test` **3 passed**、`audio_probe_test` **1 passed**；未设置 `PM_FFMPEG_SIDECAR` 时 `ape_opus_playback_test` 为 `0 passed + 1 skipped` 且打印原因。**全量 76 项未由本任务重跑**，由 lead 在合并后统一复跑（见 [S2-04 UI 修复证据](../../docs/evidence/2026-12-28-pc-s2-04-ui-fixes.md)）。
- 集成测试文件清单（S1 到 S2-04；S2-02 时点计数为 **62 passed + 2 skipped**）：S0 `audio_bridge_smoke`/`audio_probe`；S1-01 `library_scan`/`library_ui`/`library_default_store`/`library_big_scan`；S1-02 `all_songs_ui`/`all_songs_follow_edit`(2)/`all_songs_big_library`/`all_songs_playback`；S1-03 `playback_queue_modes_test`(9)/`playback_real_audio_test`(2)；S1-04 `output_device_test`(10)/`output_real_audio_test`(1)；S1-05 `playlist_queue_save_test`(3)/`playlist_edit_add_test`(2)/`playlist_remove_delete_test`(5)/`playlist_edge_persistence_test`(7)；S1-06 `now_playing_favorites_test`(3)/`add_to_playlist_test`(4)；S2-02 `eq_settings_test`(4)/`eq_real_audio_test`(1)；S2-04 UI `favorites_recent_test`（本轮后 **11** 项）；S2-01 产品路径 `ape_opus_playback_test`（**1** 项，需 `PM_FFMPEG_SIDECAR`，否则 skip 并打印原因）。opt-in 跳过 2：`playback_soak_test`、`output_real_default_switch_test`（后者以 `PM_OUTPUT_REAL_DEFAULT_SWITCH=1` 单独运行 1 passed，S1-04 证据）。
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
- S1-06 测试覆盖（7 项；真实 SQLite + 合成静音 WAV/假后端；部分用测试专用 SQLite 触发器）：
  - `now_playing_favorites_test`（3）：NowPlaying 心形乐观收藏→取消→再收藏，显式 FocusNode 保持、页面 State 同一实例、backend.calls 不变、仍 playing、进度/标题保持；AllSongs 行与 PlayerBar 心形双向同步、行心形点击不触发行播放；Playlist 行心形同步 PlayerBar 且不触发行播放；关闭/重开 Store+HomeShell 后收藏持久化；`favorite_tracks` INSERT/DELETE 触发器失败→图标回滚、live 文案 `收藏失败，请重试。`/`取消收藏失败，请重试。`、成功后旧失败条收起、重试成功。
  - `add_to_playlist_test`（4）：无歌单空态/主按钮初始焦点/无搜索框；新建表单标题/预填 `我的歌单`/名称焦点/空名校验/创建含当前曲/Toast `已创建“我的歌单”并添加这首歌`/回焦＋号/页面 State 与引擎不变；重开已添加禁用+`已添加`、新建预填 `我的歌单 2`、Esc 新建回列表、Esc 列表关闭回焦；已有歌单搜索/无结果/清除搜索/已添加禁用/新建返回保留搜索/点选 p2 加入并 Toast/版本与顺序/重开 p2 已添加/取消回焦；412 外部改名与外部加入当前曲→错误文案/inline/弹层保留/最新名称与 `已添加` 刷新/重试成功 Toast 最新名；`playlists` UPDATE/INSERT 触发器失败→inline `添加失败，请重试。`、保留列表/表单与输入、无部分/假成功、重试成功且只建一个。
  - 未自动化：Tab 循环陷阱、`toggled`/liveRegion 读屏语义、保存中“正在添加…”挂起窗口、动画帧计数；requestId 复用由代码+pc_core 幂等测试覆盖，UI 预提交 INSERT 失败不能从结果区分新旧 ID。

- S2-02 测试覆盖（5 项 + 规格/引擎测试；真实 SQLite + 假后端/假输出 monitor；真实引擎见 opt-in 项）：
  - `eq_settings_test`（4）：默认平直/开关/预设 chip/当前标签/初焦与 Esc 关闭回焦 `eq-open`/默认打开不重写 prefs；播放中切 pop/rock 与开关不改 `backend.calls`、仍 playing、位置不变，prefs 落盘且 UI 当前名更新；10 段 band 5 手动 +6 自动 preamp −6、手动 preamp −3 覆盖、自动恢复、恢复默认 flat、引擎失败保留旧状态并 inline `均衡器设置失败，请重试。`、重试成功清错；EQ 与 PC1 输出共用 prefs：从 EQ 弹层切换输出→设置页同一值、重启后 prefs 的 EQ(pop) 与输出(显式 B) 都恢复且引擎初始化收到 pop。
  - `eq_real_audio_test`（1）：真实 Rust 引擎/FrbAudioBackend + 静音 WAV；播放中切 pop/rock/关闭/开启，`eqActive` 按预期、仍 playing/位置前进，`rebuildCount`/`streamOpenCount` 不变（不重开流）；结束时重置 EQ。
  - `eq_prefs_test`（2，unit）：EQ 与 sort/output/unknown 键互不覆盖、roundtrip、自定义 preamp/预设 null；损坏 EQ（非 map/版本错/长度/越界/非 0.5 步长）回退 flat 且其余 prefs 可读。
  - pm_domain（170 新）：spec/presets/manifest 哈希与常量一致；19 个黄金向量系数/输出容差、bypass 逐位、1k 手动提升 RMS；`EqSettings` 校验/自动 preamp/bypass/预设/JSON roundtrip/损坏/未知 preset；`eqBandCoefficients`/`eqProcessSamples` 参考；多声道独立状态；Nyquist guard。
  - Rust（23 新）：`dsp.rs` 13（校验/系数/处理/bypass/极端/通道独立/状态重置/32k guard/1k RMS/黄金向量）；`playback.rs` 7（EQ 在增益前/默认旁通逐位/seek 重置/失败 seek 不清/声道/状态）；`engine.rs` 3（`set_eq` 快照/非法不改/后续会话保留/不重开流）。
  - 未自动化：真实回环/人耳频响与“爆音”听感；立体声黄金向量；App 侧 EQ（S3）；M2 参数/夜听/三档。

- S2-04 测试覆盖（收藏/最近/封面变体 + 本轮 P2 回归 + APE/Opus 产品路径；真实 SQLite + 合成静音 WAV/假后端；封面用内联 1×1 与 2×2 PNG；真实引擎仅 `ape_opus_playback_test`）：
  - `favorites_recent_test`（**11** 项 = 原 7 项 + 本轮新增 4 项，单文件实测 11 passed）：
    1. 侧栏顺序（音乐库→所有歌曲→最近→收藏→歌单→设置）、唯一选中、收藏/最近无页签、改序离开 guard、空态与“去所有歌曲”；
    2. 收藏页按 DB 顺序、失效 ID 跳过计数、missing 行禁用与不播放、内容/时长、播放全部/Next 走收藏队列、PlayerBar/行心形同步与持久化；
    3. 最近页首播→切歌自动刷新（新→旧）→暂停恢复不重复记录（`AFTER INSERT` 触发器计数）→最近队列上下文→missing 行；
    4. `PlaybackController` 记录语义：仅新引擎会话成功起播才记录；暂停/恢复不记；起播失败不记；recent 触发器失败不打断播放不置顶；重启后首次 Play 才记；
    5. 封面 128/256/512 变体生成与坏封面/不支持尺寸回退；All Songs 行、PlayerBar、NowPlaying、专辑卡、歌单行分别用 128/512/256/128；
    6. 页面级首载 loading、注入加载失败→错误/重试/空态/回调、`recentRevision` 刷新顺序与行点击回调参数；
    7. 从收藏打开歌单→侧栏删除→回收藏且唯一选中；
    8. **P2-2 回归（加载竞态）**：注入 `loadFavoriteIds` 挂起首载；挂起期间经 `FavoritesController.toggle` 新收藏写入真实 SQLite，再做一首临时收藏并取消；旧首载返回空快照后页面合并当前收藏（新收藏行与 `1 首歌曲` 保留），已取消的收藏不被加回、无失效计数；
    9. **P2-3 回归（注入写失败）**：`FavoritesController` 的 `writeFavorite` 在门控后抛错；点击行心形后一帧内乐观隐藏（行消失、`0 首歌曲`、无错误条），放行后失败回滚、行与计数恢复、页面 SnackBar 显示 `取消收藏失败，请重试。`（Semantics liveRegion）；随后真实 store 写入成功的重试隐藏行、清空收藏并收起旧错误条；
    10. **P2-3 回归（真实 SQLite 触发器）**：`favorite_tracks` 的 `BEFORE DELETE` 触发器 `RAISE(ABORT)`；行心形取消失败后行恢复、`1 首歌曲`、页面错误条可见、DB 收藏行未删；删除触发器后重试成功；
    11. **P2-1 回归（HomeShell → LibraryHomeView 真实 UI 重扫）**：两首共享封面 A；`音乐库`页点击 `重新扫描全部`：t1 换封面 B（A 因 t2 仍引用保留；B 原图+3 变体出现）→ t1 清空（B 的 4 个文件被删、A 保留）→ t2 清空（A 被删、封面缓存目录为空）；每次扫描前放入未引用 `prune-probe-*.tmp` 并以其被删除作为 prune 确实执行的信号；扫描通过修改音频文件触发元数据重读（大小+时间戳变化），并走 `_onLibraryChanged` → `unawaited(store.pruneUnreferencedCovers())`；
  - `ape_opus_playback_test`（**1** 项，需 `PM_FFMPEG_SIDECAR`；未设置时显式 skip 并打印 `SKIP ape_opus_playback_test: ...`）：把 `fixtures/audio/tone_44100_stereo.ape`、`tone_48000_stereo.opus` 和一份 `.ogg` 字节副本复制到 `build/pm-test-tmp` 临时目录；`LibraryStore.open` + `addRoot` + `rescanRoot(readAudioMetadataWithFrb)`（真实 loft/FRB 元数据）→ 只入库 2 首（`.ogg` 被忽略）、标题为文件名回退 `tone_44100_stereo`/`tone_48000_stereo`、采样率 44100/48000、2 声道、时长约 1.5 s（APE 1400–1600 ms，Opus 1400–1700 ms）、errors=0；`PlaybackController + FrbAudioBackend`（真实引擎）设音量 0.05，队列 [APE, Opus] 从 APE 起播：断言引擎 `playing`、进度 > 0、`sourceRate=44100`、`streamErrors=0`、gain≈0.05 且 recent 记录 APE；`next()` 后断言 Opus `playing`、进度 > 0、`sourceRate=48000`、recent 顺序 [Opus, APE]；最后 `audioStop` 回到 `idle`/position 0 并清理临时目录。
  - 未自动化/未验证：真实用户曲库与商业音频（本轮只用 1.5 s 合成正弦夹具）、真实听感/回环、3000 首收藏/最近页 UI 帧率与 N+1 延迟、封面大图缩放视觉质量、DPR 变体选择（P3-4）、真实磁盘满/只读/Locked 失败（收藏页失败用注入写与 SQLite 触发器）、`prune` 与外部非 store 写入者并发、Windows 读屏/键盘完整走查。

## 已验证（2026-12-28 S2-04 UI 修复摘要；2026-12-25 S2-02 及 S1-06/S1-05/S1-04/S1-03 历史保留）

- S2-04 UI 修复 + APE/Opus 产品路径（2026-12-28，`s2-04-fix-ui`）：`apps/pc` `flutter analyze --no-pub` 0 issues；`flutter test --no-pub` **17 passed**；Windows 集成 `favorites_recent_test` **11 passed**（本轮新增 4 项全过）、`now_playing_favorites_test` **3 passed**、`audio_probe_test` **1 passed**；设置 `PM_FFMPEG_SIDECAR=D:\toolchains\ffmpeg-sidecar\bin` 后 `ape_opus_playback_test` **1 passed**（未设置时 `+0 ~1: All tests skipped` 并打印原因，不是通过）；`services/pc_core` 在并行核心修复后 `dart test` **228 passed**（本轮参考，未改 pc_core）。**未重跑全量 76 项**（由 lead 合并后统一复跑）；真实曲库/真实听感未验证；详见 [S2-04 UI 修复证据](../../docs/evidence/2026-12-28-pc-s2-04-ui-fixes.md)。
- S2-02：`packages/pm_domain` format/analyze 0 / **281 passed**（+170，EQ 规格/预设/19 黄金向量/参考实现）；Rust `fmt`/`clippy` 0 / **84 passed**（+23：dsp 13、playback 7、engine 3；黄金向量系数 1e-6 相对/输出 1e-4 绝对、bypass 逐位、1k RMS 0.1442→0.2317）；`apps/pc/rust cargo check` 0（FRB codegen 后）；Flutter analyze 0 / unit **17 passed**（+2：eq_prefs）；Windows 集成 **62 passed + 2 skipped**（新增 5：eq_settings 4 + eq_real_audio 1；真实引擎预设/开关不重开流；skipped 为 opt-in soak/真实默认切换）；`scripts\pc-build.ps1` 构建 exit 0（产物/日志哈希见证据 §6）；S1-07 未关闭（真实用户曲库 1 天 + 远端 CI，见 [S1-07 状态](../../docs/evidence/2026-12-25-pc-s1-07-status.md)）。QA `qa-s202` 结果与限制见证据 §4/§5。测试素材：合成静音 WAV/真实 SQLite；无回环/听感验证；App EQ 未实现。
- S1-06：`services/pc_core` format/analyze 0 / **209 passed**（+13，schema v5 本地收藏/成员查询/v1–v4→v5 迁移/隔离/并发串行）；Flutter analyze 0 / unit **15 passed**（+6：favorites_controller 4 + add_to_playlist_helpers 2）；Windows 集成 **57 passed + 2 skipped**（新增 7：now_playing_favorites 3 + add_to_playlist 4；skipped 为 opt-in soak 与真实默认切换）；`packages/pm_domain` 111、Rust 61 回归通过；`scripts\pc-build.ps1` 构建 exit 0（产物/日志哈希见证据 §6）。独立 QA `qa-s106` 初始 0 P0/P1、P2×5/P3×6；lead 修复 P2 文档/语义/412 空列表错误与 P3 SnackBar/帧级禁用/tooltip，并登记 load 失败/非原子读/并发同名/requestId UI 证据等限制（见证据 §4/§5）；修复后 QA 快速确认无新 P0/P1/P2（pc_core README 最终合并由 lead 自查）。测试用合成静音 WAV/假元数据/假后端/真实 SQLite；收藏/加歌单失败用触发器；412 为同 Store 外部写入模拟；未验证真实 HTTP/LAN/多端与用户真实曲库。
- S1-05：`services/pc_core` format/analyze 0 / **196 passed**（+28，schema v4/迁移/请求幂等/version/事务/隔离）；Flutter analyze 0 / unit **9 passed**（+4）；Windows 集成 **50 passed + 2 skipped**（新增 17；skipped 为 opt-in 30 分钟 soak 与 opt-in 真实默认切换）；Rust 61 / pm_domain 111 回归通过。`qa-s105` 初始 0 P0/P1、P2×5/P3×5；lead 已修 P2-1..5（Undo 离开关闭、加歌 412 取消刷新、删除 412 展示最新版再确认/最新名 Toast、notFound 终止重试、加载失败重试与重置）与 P3-7/8/9（trim 计数、侧栏 hover/focus 菜单、成功重载清错误），修复后只读复核确认修复成立、无新 P0/P1/P2（剩余 P3 见限制与 S1-05 证据 §4）。
- 真实输出：`output_real_audio_test`（真实 COM + 真实引擎）6 端点；显式选 HECATE GM500 并回 follow，engine deviceName 与进度（1132→1472ms）保持；`output_real_default_switch_test`（opt-in）真实 Windows 默认 USBAudio2.0→HECATE GM500→还原，COM revision 0→1→2，follow 引擎跟随/恢复且保持 1232ms 进度；helper `integration_test/support/set_default_output.ps1` 临时改系统默认（eConsole）并恢复（finally+外层），普通测试默认跳过。（S1-04 证据）
- Rust：`cargo fmt --check` 0、`cargo test --offline` **61 passed**（+11 endpoints/CLI）、`cargo clippy --offline --all-targets -- -D warnings` 0、`cargo check`（apps/pc/rust）0；FRB codegen 2.13.0 重新生成 `lib/src/rust/` 与 `rust/src/frb_generated.rs`。本机 `outputs`：6 个活动端点、默认 USBAudio2.0、listener true、error 空；6/6 ID 顺序与 cpal 一致。
- `packages/pm_domain`：format 0 / analyze 0 / **111 passed**；`services/pc_core`：format 0 / analyze 0 / **196 passed**（S1-05 schema v4/歌单；S1-04 时为 168）。
- Flutter：`flutter analyze --no-pub` 0；`flutter test --no-pub` **9 passed**（format 1 + output_device 4 + playlist_helpers 4）；Windows 集成 **50 passed + 2 skipped**（S1-04 时为 33 passed + 2 skipped）。
- 真实输出：`output_real_audio_test`（真实 COM + 真实引擎）6 端点；显式选 HECATE GM500 并回 follow，engine deviceName 与进度（1132→1472ms）保持；`output_real_default_switch_test`（opt-in）真实 Windows 默认 USBAudio2.0→HECATE GM500→还原，COM revision 0→1→2，follow 引擎跟随/恢复且保持 1232ms 进度；helper `integration_test/support/set_default_output.ps1` 临时改系统默认（eConsole）并恢复（finally+外层），普通测试默认跳过。
- 独立只读 QA `qa-s104` 发现：0 P0；1 P1（follow 模式下手动切换失败回滚后可能永久停在旧默认：默认已变但快照已更新，旧逻辑不再触发切换）；2 P2（COM 默认/枚举竞态误判无默认；切换异常时 busy 标志可能永久卡住）；若干 P3（aria-busy/读取前 busy、失败错误残留、dispose 竞态、prefs 并发读改写/固定 tmp、COM 错误未上屏、空名称显式选择重启丢绑定）。lead 已修 P1/P2 与可落地 P3：follow 不变式（播放流必须跟随当前默认，不依赖 oldDefault 变化）+ QA P1 回归测试；Rust 先枚举后取默认；Controller 连续两次无默认快照才暂停；`_attemptOutputSwitch` try/finally 释放 busy；成功 Play/切换清 `_outputError`；重启 dispose guard；prefs 写入串行化+唯一临时名；空名称按 id 保持/显示；设置页显示 snapshot.error；busy 时弹窗选项禁用。未实现/保留：真正 aria-busy 属性、读取快照前 busy（按钮在 dialog 关闭后到 controller 进入 busy 间有毫秒窗口）、listenerActive=false 上屏、真实设备失败注入。QA 修复后快速只读确认：修复成立、无新 P0/P1（其提醒的 `_outputNoDefaultPolls` 重置已补并加测试 10）。
- 日志/哈希、完整命令与边界：[S1-05 验证](../../docs/evidence/2026-12-25-pc-playlists-s1-05.md)、[S1-04 验证](../../docs/evidence/2026-12-25-pc-output-device-s1-04.md)、[S1-03 验证](../../docs/evidence/2026-12-25-pc-playback-s1-03.md)、[S1-02 验证](../../docs/evidence/2026-12-25-pc-all-songs-s1-02.md)、[S1-01 验证](../../docs/evidence/2026-12-25-pc-library-s1-01.md)、[P0 验证](../../docs/evidence/2026-12-25-pc-audio-probe.md)。

- S1-03 归档：Rust 50 / pm_domain 111 / pc_core 168 / Flutter 集成 22 passed + 1 skipped（3m27s）；30 分钟 soak 1800 s、461 次自然切歌、0 streamErrors、最终 playing/队列 6 首（`maxNonPlayingStreak=1`；2 次外部 pointer-down 诊断已披露）；QA `qa-s103` P1/P2 已修或登记为限制。

## 限制 / 未验证（S2-04、S2-02、S1-05、S1-04 新增 + S1-03 历史）

- **S2-04 范围/未验证**：收藏页全量加载 + 逐个 `getTrack`（N+1），无分页；最近播放读取上限 100 条（存储表无自动裁剪/分页，只能整表清空）；外部新增收藏追加到当前列表末尾（重进页面恢复 DB 顺序），失效 ID 计数只在 `_load` 重新计算；收藏/最近页不是库扫描的实时观察者（无 watcher；停留页面期间扫描导致的 missing/内容变化要到重进、重试或相关刷新才反映）；封面回收只在 `HomeShell._onLibraryChanged`（扫描成功回调）best-effort 触发，初始化不触发，非扫描路径（直接 store 写入/未来写回）需调用方自行触发，`prune` 与外部非 store 写入者并发未测；`coverVariantSizeFor` 按逻辑像素选档，未考虑 DPR（P3-4）；封面 `coverRelPath` 现须为单个安全文件名（pc_core 已收紧，非法/嵌套 legacy 路径显示为无封面）；最近记录失败静默（无 UI 提示）；收藏页失败路径用注入 loader/写失败与 SQLite 触发器构造，不覆盖真实磁盘满/只读/Locked；真实大图缩放视觉/透明边缘/高 DPI/3000 首收藏页性能/读屏未验证；`ape_opus_playback_test` 只用 1.5 s 合成夹具（真实 FRB 元数据 + 真实引擎），无真实长曲/真实听感验证；APE/Opus sidecar 的整曲内存、300 s 超时、Opus 尾截断与打包自检限制以 S2-01 证据与 `native/rust_core/README.md` 为准。

- **S2-02 范围/未验证**：M1 仅 10 段 RBJ peaking + preamp + 8 预设 + bypass；不含 archive v1.3 的简单三音色、M2 参数 EQ/夜听/ReplayGain/三档 UI/立体声宽度/淡入淡出/自定义预设（spec.json scope.excludes 已记录）；App EQ 实现属 S3。无回环/人耳频响与“爆音”听感验证（仅黄金向量/样本级/Rust 状态与真实引擎不重开流/无 NaN）；黄金向量为 JSON 内联 64 帧单声道 f64 数组（无 WAV 文件输入输出、无立体声/静音向量；非 pop 预设仅 48k，pop 另覆盖 44.1/96k；与 archive v1.3 §4.9.1 草案格式不同，S2-02 冻结时的有意简化）；多声道独立状态由单测覆盖；系数按源/流采样率（当前引擎无重采样，source==stream）；f≥0.49×fs 段旁路、0 dB 段处理时跳过但系数仍按 RBJ；f64 参考与 f32 平台容差；EQ 在音量增益之前；默认 enabled=true+flat=bypass，`reset()` 会重新启用；prefs 写入为 best-effort（LibraryPrefsStore 吞写失败）；初始化 `backend.setEq` 失败只记 `eqError`（在 EQ 弹层显示，需用户再次操作触发重试；若磁盘设置与当前状态相同，点已选中的预设不会重推，需改值/开关，P3）；Rust 步长校验用 1e-9 容差而 Dart 精确整数判定、Rust `prepare(rate,0)` 接受直通而 Dart 拒绝 channels<=0（内部边界差异，P3；UI 已四舍五入/不传 0）；滑块拖动每个中间值都发引擎（串行），未做节流；无自定义预设/导入导出；真实引擎“不重开流”只测计数与状态，未做听感/回环；预设 tagline 沿用原型；未做 100+ 歌单/3k 性能。

- **S1-06 范围/未验证**：无歌词/在线歌词匹配（R10 的歌词 scrollTop 不适用）；PC 收藏/最近页在 S2-04 已实现（见上）；无 App ＋号/在线歌单；无真实 HTTP/LAN/多端 412（同 Store 外部写入模拟）；触发器失败注入仅 `favorite_tracks` INSERT/DELETE 与 `playlists` UPDATE/INSERT；收藏 load 失败静默空集、无提示/重试（库中旧收藏仍保留，加载失败本身不删；但用户误以为未收藏而反复点头形可能真实取消旧收藏；需重启/后续切片恢复）；新建默认名并发仍可能同名；收藏表允许失效 ID；`created_at` 秒精度+rowid 次序；`playlistIdsContainingTrack` 非前导列无单独索引、大库性能未测；412 重载先列表后成员两次读取非原子（单写者限制）；搜索同时匹配描述超出 PRD 最小字段；`requestId` 复用仅代码+pc_core 幂等重放覆盖，UI 预提交失败不能从结果区分；对话标题仅 `Semantics(namesRoute,label)` 无读屏实测；Tab 循环/心形 toggled+liveRegion/保存中挂起窗口/动画帧计数未自动化。
- **S1-05 真实网络/多端 412 未验证**：所有 412/冲突/notFound 由同一 SQLite Store 的外部写入构造；无 HTTP 服务、If-Match/ETag 代理或第二设备，单进程单 `LibraryStore` 写者；真实用户 100+ 曲库、100+ 歌单/3k 曲目性能未测。
- **S1-05 失败注入范围**：SQLite 触发器只覆盖创建（INSERT）与编辑（UPDATE）的通用写失败；加歌/移除/批量/撤销/删除的通用 DB 写失败未逐一注入（412/notFound、删除失败与加载失败已有覆盖）；`sqlite3` 仅为测试 dev_dependency，连同一 DB 文件注入；加载失败以临时重命名 `playlist_items` 模拟。
- **S1-05 Undo/未知 ID/长度**：原生 SnackBar 6 秒，未实现悬停/聚焦暂停；离开歌单/切换歌单即关闭撤销条（不提供跨页 Undo）；队列含未知 track ID（正常 UI/启动不会出现；缺文件可正常保存）时存歌单会得到不可成功的通用 `保存失败，请重试。`；名称/描述按 trim 后 UTF-16 code units 计数（emoji 记 2，与 Store 一致）。
- **S1-05 UI 覆盖与 P3**：未做 UI 级保存中连点/Esc/遮罩重入自动化（`_saving` 同步置位 + 禁用 + PopScope + requestId 复用由 QA 代码复核）；侧栏 `…` hover 有测试，focus-visible 仅代码核对；单曲移除/撤销/批量移除的 notFound（`_markDeleted`）分支无 UI 回归；加歌对话框在“歌单已被删除”终态仍可勾选（提交按钮已禁用，P3 视觉）；静默重载失败只有横幅，重试靠再次点侧栏当前歌单（nonce）；外部删除后页面停留“找不到这个歌单”+返回（不自动回退/不弹删除 Toast，侧栏已同步）；`_SidebarPlaylistItem` 无 Key（pure 视觉）；`_saveQueueAsPlaylist` 的队列快照在 `await listPlaylists()` 之后取（窗口极小）。
- **S1-05 范围**：无侧栏新建歌单入口（S1-06 后创建来自 NowPlaying ＋号新建；“保存队列为歌单”仍在队列）；（S1-05 时）无收藏/最近页，S2-04 已补齐；无 App 在线歌单/离线只读/墓碑（S3）；无歌单拖拽排序（PRD 不要求）；离线下载尚不存在。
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
- 侧栏现有“音乐库/所有歌曲/最近播放/收藏/歌单/设置/音频探针”；最近播放/收藏页 S2-04 已实现（限制见 S2-04 条）；歌单已实现且可从 NowPlaying ＋号新建，无侧栏新建入口。S1-06 播放页已升级为沉浸版（心形/添加到歌单/一次性入场动画；无歌词/在线匹配），S1-03 基础页被替换并保留旧 keys/模式/transport/进度/音量行为。
- 未做：真实引擎/输出设备失败注入、3k 性能、用户真实 100+ 曲库日常、音频探针与主播放器的并发所有权（打开探针会先暂停并释放主播放器引擎会话；探针未联动输出设置）。
- 旧 `LibraryPage` 仍保留（仅测试）；未推送远端，CI 未远端执行（已加 pm_domain 测试步骤）；Rust 生成绑定需提交；未做 release/安装包/签名/许可证归集。

## 下一步（S2-05 片末收口 + S1-07 外部验收）

- **S2-04**：P2-1/P2-2/P2-3 已在本轮修复并补回归（`favorites_recent_test` 11 项）；P3-4 DPR 选档与高 DPI 视觉仍为登记项；S2-04 结论由 lead 结合证据与全量集成更新。
- **S2-01**：app 侧 allowlist/文件选择器与 `ape_opus_playback_test` 已接入；打包/启动自检（sidecar 随包与版本/SHA 校验）、Opus 尾截断/内存上限等修复与 QA 复核由并行核心任务和 lead 汇总；在完成前不把 S2-01/S2-05 记为关闭。
- **S1-07 保持未关闭**：真实 100+ 曲库日常使用 1 天、PC1/3–8 演示走查与问题清单、远端 CI 绿仍需所有者/外部条件；见 [S1-07 状态](../../docs/evidence/2026-12-25-pc-s1-07-status.md)，不把合成库/自动化当真实验收。
- **仍待完成**：S2-03 写回/身份探针收尾、S2-05 片末自测/全量集成复跑与 S3 共享契约冻结；S1-06 歌词/在线匹配、真实 HTTP/LAN 多端 412；S1-05 真实网络/多端、Undo 暂停/未知 ID；S1-04 真实物理热插拔/同名多端点；S2-02 无回环听感/立体声向量/App EQ。