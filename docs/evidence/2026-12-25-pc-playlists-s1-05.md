# PC 歌单（PC7/PC8 / S1-05）验证与关闭记录

- 日期/时区：2026-12-25（Asia/Shanghai），本轮约 17:45–18:55（含实现、QA 初始复核、修复后重跑、QA 修复复核与最终构建）。
- 任务：PC-first P1 / S1-05 歌单与并发：从播放队列存为歌单（PC7）、改名/描述/多选加歌/单曲与批量移除/删除（PC8）、名称/描述校验、版本/412、请求幂等；不删文件/收藏/下载/队列，不打断播放。
- 起点：`862907e`（S1-04，tag `pc-s1-04-2026-12-25`）。本轮提交与 tag 见仓库 git log（tag `pc-s1-05-2026-12-25`；证据随该提交）。
- 判定：**S1-05 功能通过（带范围限制）**；S1/P1 未完成，下一步 S1-06（播放页/心形/＋号）；真实 HTTP/LAN 412、多端共享与真实用户曲库仍待后续（见 §5）。
- 分工：lead（UI/队列保存/侧栏/测试/Evidence/最终判定）；`playlist-core-dev`（task-18，pc_core schema v4、模型、Store API、26+2 测试与 pc_core README）；`qa-s105`（task-19/20，独立只读复核与修复复核）。

## 1. 本轮交付

| 范围 | 结果 |
| --- | --- |
| pc_core schema v4 | `playlists`（id PK、name、description、version、create_request_id nullable UNIQUE、created_at、updated_at）与 `playlist_items`（playlist_id、track_id、position；PK(playlist_id,position)、UNIQUE(playlist_id,track_id)、FK→playlists(id) ON DELETE CASCADE，无到 tracks 的 FK）；新库 `createAll`；v1/v2/v3→v4 迁移保留 roots/tracks/scan_runs/手动顺序/revision/playback_state 并得到空歌单表。**pc_core 196 tests**（168 + 新增 28：playlist_test 26、schema +1、migration +1）。 |
| Store API | `listPlaylists`（created_at ASC,rowid ASC）、`getPlaylist`（未知 null；items 按 position；LEFT JOIN tracks 保留 missing 与 track==null）、`createPlaylist`（requestId 幂等；校验/去重/首次出现顺序）、`updatePlaylistInfo`、`addPlaylistTracks`（存在跳过、按输入顺序追加、无新增不升版）、`removePlaylistTracks`（不存在跳过、重排、无移除不升版）、`restorePlaylistTrack`（按位置插入）、`deletePlaylist`；全部串行化 + 事务；`invalidPlaylist`/`playlistNotFound`/`playlistConflict`。 |
| 队列存歌单（PC7） | `QueuePanel` 的“存为歌单”从禁用变为可用（空队列仍禁用并 tooltip 说明）；`apps/pc/lib/playlists/playlist_dialogs.dart` 的 `showSaveQueuePlaylistDialog`：默认名 `播放队列 YYYY-MM-DD HH:mm` 避重（已占用加“（2）”…）、摘要按去重后 M 首、重复提示、名称 1–60/描述 0–300（trim 后校验，inline 聚焦）、保存中禁用/防 Esc 与遮罩、失败保留输入 inline `保存失败，请重试。`、创建成功弹 Toast `已保存为歌单“<name>”` + `查看`（不自动跳转）；requestId 在表单打开时生成一次、重试复用。 |
| 歌单详情/侧栏（PC8） | `HomeShell` 侧栏“歌单”组（空态 + 列表；行 `…` 始终在 DOM/可聚焦、hover/focus-visible 出现；菜单 `编辑歌单信息/删除歌单…`）；`PlaylistPage`（`播放全部/添加歌曲/编辑/更多`、空态、缺失标记、`选择` 多选、单曲 `…`、更多菜单、错误横幅、加载失败重试/不存在返回）；侧栏不新建歌单（S1-06 的 ＋号/新建留后续）；创建只来自播放队列。 |
| 编辑信息 | `showEditPlaylistDialog`：名称/描述校验；dirty 取消/Esc/遮罩/返回有 `放弃未保存的修改？`（继续编辑默认焦点/放弃修改）；成功 Toast `歌单信息已保存`、页面/侧栏更新并回焦 `编辑`；412 冲突区 `歌单已在电脑上更新` + 最新名称/描述 + `重新载入并放弃我的修改`/`基于最新版重试`（不自动覆盖、不循环；放弃/取消后页面与侧栏刷新最新）。 |
| 添加歌曲 | `showAddPlaylistTracksDialog`：220ms 搜索防抖、分页取全、`已添加` 置灰、勾选顺序追加、选中计数/按钮、空结果、加载失败重试；412 保留选择并重新校验/更新已添加、取消后页面/侧栏刷新最新、多次 412 可再次确认；Toast 数量为本次实际追加数（`PlaylistAddOutcome`）。 |
| 移除/Undo | 单曲 `… → 从歌单移除` 立即生效，SnackBar 6 秒 `已从歌单移除“<title>”，播放队列不受影响` + `撤销`；Undo 用移除后版本原位置恢复；冲突/被删时载入最新，提示 `无法撤销：歌单已更新` 或进入不存在态；离开歌单时关闭该 SnackBar（不留下跨页死按钮）。批量 `选择`→`已选 N 首`+`移除所选`+`取消`，确认框初始焦点取消、文案与 PRD 一致；412 保留仍有效选择并重新校验，可再次确认；成功后回焦 `选择`。 |
| 删除 | `更多/侧栏 … → 删除歌单…` 确认框 `取消`（默认焦点）/`删除歌单`；失败留框并 inline `删除失败，请重试。`；412 时载入并显示最新名称/描述/曲目数，标题改为最新名称，再次点击才删除这个最新版本（结果携带最新名称给 Toast）；外部已删除时显示 `歌单已被删除`、按钮禁用、关闭后刷新；成功后只删歌单/成员，返回进入前视图（无记录则所有歌曲），Toast `已删除歌单“<latest name>”`。 |
| 侧栏/导航 | 侧栏歌单行选中与详情；打开歌单记录进入前视图；删除当前歌单回退；`PlaylistPage` 重名摘要版本变化/外部删除时刷新；重选当前歌单触发重载（加载失败可重试）；删除/取消后刷新侧栏。 |
| 隔离/不打断 | 所有歌单写入只走 `LibraryStore` 歌单 API；保存/编辑/加歌/移除/删除不调用音频引擎、不改播放队列/当前/进度/音量/模式；文件与 tracks 行保持；移除当前播放曲不停止；收藏/离线下载尚未实现（S2/S3），本轮没有写它们的代码。 |
| 测试 | Flutter 纯单测 `test/playlist_helpers_test.dart` 4 项（共 9）；Windows 集成新增 `playlist_queue_save_test`(3)、`playlist_edit_add_test`(2)、`playlist_remove_delete_test`(5)、`playlist_edge_persistence_test`(7)，共 **17 项**；独立只读 QA `qa-s105`（初始 0 P0/P1，P2×5/P3×5，修复后复核见 §4）。`sqlite3` 仅作为 apps/pc dev_dependency 用于测试 SQLite 触发器注入（应用运行时依赖未变；pc_core 已传递依赖）。 |

## 2. 对照 PC7/PC8 与 S1-05 验收（逐项）

| 需求 | 本机结果 | 证据 |
| --- | --- | --- |
| 队列头部 `存为歌单→清空→关闭`；空队列禁用 | 按钮原位置启用，空队列仍禁用（旧控件测试保留）；非空队列打开表单 | `queue_panel.dart`；`playback_queue_modes_test`；`playlist_queue_save_test` 1 |
| 名称必填 1–60、描述 0–300、默认名避重 | 空/61/301 内联错误并聚焦；60/300 边界（含 trim 后）成功；默认名格式与重名“（2）”、跨分钟候选避重 | `playlist_helpers_test`；`playlist_queue_save_test` 2；`playlist_edge_persistence_test` 1 |
| 队列原顺序去重、摘要 M、重复提示、按钮禁用 M=0 | 重复队列 `[01,02,01,03,02,02]` → 摘要 3 首、重复 3 首提示、写入 `[01,02,03]`；store 另测队列式重复/空/未知 ID；旧 UI 空队列禁用 | `playlist_queue_save_test` 1；`pc_core playlist_test`；`playback_queue_modes_test` |
| 取消/Esc/遮罩不创建；失败留输入可重试；保存中防重复 | 取消/Esc/遮罩均关闭且 0 歌单；焦点回“存为歌单”；SQLite 触发器强制 INSERT 失败→`保存失败，请重试。`、输入保留、重试只建 1 个；保存中禁用+PopScope 阻止关闭（代码+QA 静态复核，无 UI 连点自动化） | `playlist_queue_save_test` 1–3 |
| 成功不打断播放；Toast 不自动跳转，`查看` 才打开；队列/当前/进度保持 | 播放中（位置 0:01）保存后 backend 调用不变、仍 playing、标题/位置/6 首队列不变、不自动跳详情；点 `查看` 才关队列并打开详情；焦点回保存按钮 | `playlist_queue_save_test` 1 |
| 请求去重/重复提交不建两个 | Store 对同 requestId 重放返回同一歌单（含并发、非法载荷、删除后重建等 26 项覆盖）；UI 表单 requestId 打开时生成一次并在失败重试复用（失败重试测试只建 1 个）；未做 UI 双击/保存中连点自动化 | `pc_core playlist_test`；`playlist_queue_save_test` 3 |
| 新歌单出现在侧栏与详情；重启持久化 | 侧栏即时出现并可打开；关闭/重开 Store + HomeShell 后名称/成员/版本保留 | `playlist_queue_save_test` 1；`playlist_edge_persistence_test` 4、7 |
| 播放全部/行点击使用歌单快照；缺文件保留标“文件不可用”并跳过 | 播放全部以歌单顺序建队并从首曲开始（队列持久化断言）；行点击从该行建队；缺失首曲→播放第二首并提示 `已跳过 1 首不可用歌曲`，缺曲仍在歌单；空歌单播放全部禁用 | `playlist_edit_add_test` 1；`playlist_edge_persistence_test` 3 |
| 改名/描述、未保存确认、412 保留草稿/最新值/重载/重试、焦点 | dirty 取消/Esc/遮罩/返回确认（含只改名称时遮罩）；保存成功；412 面板文案/禁用编辑/焦点、重新载入/放弃、基于最新版重试、不循环；取消后页面/侧栏刷新；失败保留草稿并重试 | `playlist_edit_add_test` 1–2；`playlist_edge_persistence_test` 5、8 |
| 加歌多选顺序、已添加置灰、搜索、412 重新校验、实际添加数 Toast | 勾选顺序 `05,06,04` 追加；重复点击切换；搜索/无结果/清空；已添加不可点并有文字；412 去掉已添加项、保留剩余选择、取消后刷新、重试成功；Toast 用本次追加数而非页面旧计数差 | `playlist_edit_add_test` 1；`playlist_edge_persistence_test` 2 |
| 单曲移除立即 + 撤销原位；移除播放中曲不停播/不改队列 | 移除播放中的歌单曲：引擎调用不变、仍 playing、队列 `[t1,t2,t3]` 不变；Undo 恢复到原索引；Undo 前外部改动→`无法撤销：歌单已更新` 并载入最新；离开歌单撤销条消失 | `playlist_remove_delete_test` 1、5；`playlist_edge_persistence_test` 3、7 |
| 批量移除选择/确认取消/412 保留选择/重试；确认焦点不落删除 | 行/复选框选择、计数、按钮、确认框文案与 `取消` autofocus；取消后选择保留；外部升级→重载并保留仍有效选择+精确提示；再次确认成功并回焦 `选择` | `playlist_remove_delete_test` 2 |
| 删除确认/取消/412/失败/只删歌单/回前视图/Toast | `更多` 与侧栏菜单；`取消` 默认焦点；确认框文案；外部升级后显示最新名称/摘要并要求再次确认，Toast 用最新名；只删歌单与成员，tracks 数与文件不变、播放队列不变；成功回进入前视图；失败留框 inline（删除冲突/外部删除）；取消/外部删除后刷新 | `playlist_remove_delete_test` 3–4；`playlist_edge_persistence_test` 6 |
| 空歌单、缺失曲目、被删/加载失败恢复 | 空态文案/按钮/播放全部与选择禁用；从空歌单添加成功；缺失保留/标注/跳过；加载失败有 `重试` 且与“找不到”区分；重选侧栏可重载；成功静默重载清旧错误；编辑/加歌/删除遇已删歌单进入不可重试态 | `playlist_edge_persistence_test` 3、6、7 |
| 不删文件/收藏/下载/队列；不乐观改 UI | 所有失败路径保持原版本/原详情直到重新载入；删除只调 Store；tracks 计数/文件不变；队列/backend 不变；收藏/离线下载未实现，本轮无相关代码 | 各集成测试断言；独立 QA 阅读 |
| 真实 LAN/HTTP 412 与多端共享 | **未验证**：本轮 412 由同一 Store 的外部写入/并发版本模拟，未启 HTTP 服务或第二设备；SQLite 单进程单写者 | §5 |

## 3. 自动化结果（2026-12-25，本机）

环境：Windows 11，PowerShell 5.1；`. .\scripts\env.ps1`；Flutter 3.50.4 / Dart 3.14.4；Rust 1.101.0 MSVC；从 subst `P:\apps\pc` 运行。

| 项目 | 命令 | 结果 |
| --- | --- | --- |
| pc_core | `dart format --output=none --set-exit-if-changed lib test`；`dart analyze`；`dart test -r compact`（`services/pc_core`） | format 0；analyze 0；**196 passed**（+28） |
| pm_domain / Rust 回归 | pm_domain format/analyze/test；`cargo fmt --check`/`cargo test --offline`/`clippy --offline --all-targets -- -D warnings`/`cargo check --offline` | pm_domain **111 passed**；Rust **61 passed**，fmt/clippy/check exit 0（本轮未改） |
| Flutter 单元 | `flutter analyze --no-pub`；`flutter test --no-pub`（`apps/pc`） | analyze 0；unit **9 passed**（format 1 + output_device 4 + playlist_helpers 4） |
| Windows 集成（全部） | `flutter test integration_test -d windows --no-pub`；`PM_BIG_LIBRARY_ROOT`/`PM_PC_DATA_DIR` 本机值；`PM_PLAYBACK_SOAK_SECONDS=0` | **50 passed + 2 skipped**，7m09s（skipped = opt-in 30 分钟 soak、opt-in 真实默认切换；最终完整集成，见 §6） |
| Windows 构建 | `. .\scripts\env.ps1` 后 `powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1` | **exit 0**（最终产物/哈希见 §6） |

### 3.1 新增/关键测试说明

- `integration_test/playlist_queue_save_test.dart`（3）：重复队列保存（摘要/重复提示/去重顺序、取消/Esc、无自动跳转、Toast 查看、焦点回按钮、播放/队列/进度不变）；默认名重名“（2）”与遮罩取消；SQLite 触发器强制 INSERT 失败→inline 留输入→重试只建一个。
- `integration_test/playlist_edit_add_test.dart`（2）：播放全部/行播放队列快照、添加歌曲搜索/无结果/已添加禁用/勾选顺序/多选切换/追加顺序/Toast/队列与播放不变/回焦；编辑信息（校验 helper、只改名称的遮罩 dirty 确认、继续编辑/放弃、保存 Toast/回焦、412 最新面板/禁用/焦点/重新载入后取消刷新、基于最新版重试且不循环）。
- `integration_test/playlist_remove_delete_test.dart`（5）：单曲移除立即/Undo 原位/队列与播放不变/Undo 冲突/最新重载；批量选择（含直接点复选框）/确认取消/412 保留选择/重试/回焦；删除 more 菜单（取消默认焦点、412 最新名称摘要、显式再次确认、只删歌单、回前视图、Toast 最新名、播放队列不变）；侧栏 `…` hover/focus 显示（隐藏时仍可点击）与侧栏编辑/删除当前歌单；离开歌单撤销条关闭。
- `integration_test/playlist_edge_persistence_test.dart`（7）：保存表单 60/300 边界与 trim（内联聚焦、计数 301/300→300/300）；加歌 412 重新校验/重试/实际 Toast 数量、取消后刷新、冲突后取消再刷新；空歌单 + 缺失曲目播放跳过；关闭 Store/HomeShell 后重开持久化；SQLite 触发器 UPDATE 失败留输入/重试；编辑/删除/加歌期间外部删除歌单进入不可重试态并刷新；`ALTER TABLE` 临时隐藏成员表模拟加载失败→重试按钮与侧栏重选重载→成功清旧错误。
- 回归：S1-04 输出/真实默认切换（opt-in 跳过）/S1-03 队列与真实引擎/S1-02/S1-01/S0 全部在 50 passed 中；`playback_queue_modes_test` 只改“非空队列存为歌单”由禁用改为可用，空队列禁用保留。
- `test/playlist_helpers_test.dart`（4）：名称/描述边界与精确文案；默认名格式与全角序号避重；队列去重/重复计数；requestId 前缀与差异。

## 4. 独立只读复核与修复

- `qa-s105`（task-19）修复前只读复核（未改文件、未运行 integration/真实音频；pc_core 196、Flutter analyze 0、unit 9 实测）：**0 P0/P1**；P2×5、P3×5。核心链路（请求 ID 幂等、version/412、草稿/选择保留、不乐观 UI、队列/播放/文件隔离、回焦/保存中防关）按代码与测试阅读成立；未发现 `await` 后缺 `mounted`、`setState` after dispose 或假绿断言。
- **P2 修复（lead）**：
  - P2-1 撤销条跨页后成死按钮：离开歌单/切换歌单/删除当前歌单时在 HomeShell 关闭当前 SnackBar；离开后不保留无效 Undo；回归（`playlist_remove_delete_test` 5）。
  - P2-2 加歌 412 取消后页面/侧栏 stale：`outcome == null` 时同样 `_load(silent)` + `onPlaylistsChanged` + 回焦添加；回归（`playlist_edge_persistence_test` 2 第二段）。
  - P2-3 删除 412 静默升版/旧名：删除确认现在冲突后读取最新详情，标题改最新名，展示最新名称/描述/曲目数摘要，按钮需再次点击才删除最新版本；`PlaylistDeleteOutcome` 把最新名传给 Toast；取消后刷新页面/侧栏；回归（`playlist_remove_delete_test` 3 更新）。
  - P2-4 notFound 走进无效重试：编辑/加歌/删除对话框捕获 `playlistNotFound` 或冲突后读取为空→关闭重试路径（错误 `歌单已被删除`、保存/提交/删除按钮禁用；编辑取消可直接关闭）；页面移除/撤销/批量遇 notFound→进入“找不到这个歌单”状态并刷新侧栏；回归（`playlist_edge_persistence_test` 6）。
  - P2-5 加载失败无重试：区分 `_loadFailed` 与 not-found；失败页提供 `重试`（`playlist-load-retry`）；侧栏重选当前歌单通过 `reloadNonce` 触发重载；`_reloadPlaylists` 发现当前歌单消失时也触发重载；回归（`playlist_edge_persistence_test` 7）。
- **P3 处理**：
  - P3-6 撤销条未实现悬停/聚焦暂停：原生 `SnackBar` 无暂停 API（核对 Flutter 3.50 `snack_bar.dart`），保留为限制（§5）。
  - P3-7 描述计数与校验口径不一致：两个表单改用 trim 后 `String.length` 的自定义计数；与 Store/helper 的 UTF-16 长度一致；回归（`playlist_edge_persistence_test` 1：301/300 与 300+尾随空格/300）。
  - P3-8 侧栏 `…` 常显：改为始终在 DOM/可键盘聚焦的 `AnimatedOpacity`，hover/focus-within 显示（PRD）；回归（`playlist_remove_delete_test` 4）。
  - P3-9 成功静默重载后旧错误残留：`_load` 成功清 `_bannerError`；由加载失败/恢复回归覆盖（`playlist_edge_persistence_test` 7）。
  - P3-10 队列含未知 track ID 存歌单永久失败且提示通用：保留为已知限制（§5）；启动时控制器已过滤未知 ID，正常队列难触发，需外部改 DB。
- **修复后复核（task-20）**：`qa-s105` 静态阅读 diff（未运行 integration/构建/测试；仅 `dart format --output=none` 10 文件 0 changed）：**P2#1–#5、P3#7–#9 修复均成立；未发现新 P0/P1/P2**。复核新增 P3（非阻塞、已登记限制）：①加歌对话框在 `_gone` 终态仍可勾选（提交已禁用）；②已有旧详情时静默重载失败只有横幅，无内联重试按钮（重选侧栏可重试）；③`_SidebarPlaylistItem` 无 Key（仅视觉状态可能短暂随相邻行）；④侧栏 `…` focus-visible 仅代码核对、单曲移除/撤销/批量 notFound 分支无 UI 回归；⑤外部删除后页面停留“找不到这个歌单”+返回，不自动回退/不弹删除 Toast；⑥`_saveQueueAsPlaylist` 的 queue 快照在 `await listPlaylists()` 之后取（窗口极小）。此外 QA 再次确认 Undo 不暂停/离页关闭、未知队列表 ID 提示、单机单写者/无真实 HTTP 412 必须写入限制。lead 未再改应用代码（保持最终套件与已复核代码一致），以上作为已记录限制（§5）。

## 5. 已知限制与未验证（必须与“通过”同时阅读）

- **真实网络/多端 412 未验证**：没有启动 HTTP 服务，也没有第二设备；412 全部通过同一 SQLite Store 的外部写入构造（与多端共享版本同语义，但未经过传输层/If-Match/ETag）；单进程单 `LibraryStore` 写者，无跨进程锁/WAL。
- **失败注入范围**：SQLite 触发器只覆盖队列创建（INSERT）与编辑（UPDATE）的通用写失败；加歌/单曲移除/批量移除/撤销/删除的通用 DB 失败路径未逐一注入（冲突、notFound、删除失败与加载失败另有覆盖）。触发器测试由 `apps/pc` 的 dev_dependency `sqlite3 2.9.4` 直接连同一 DB 文件实现；不参与产品运行（运行期依赖不变）。
- **UI 防重复/保存中交互**：`_saving` 同步置位 + 按钮禁用 + `PopScope`/Esc 守卫与 `requestId` 复用由代码和 QA 静态复核；未做 UI 级保存中连点、Esc、遮罩重入自动化。
- **撤销条**：使用原生 SnackBar 6 秒；**未实现悬停/聚焦暂停**；离开歌单时 Snackbar 被关闭（不再显示跨页失效的 Undo）；不抢焦点（原生行为）。
- **未知队列 track ID**：若队列中存在库中已不存在的 ID（正常 UI/启动恢复不会产生），保存歌单会被 Store 拒绝并显示通用 `保存失败，请重试。`，重试不成功；未在 UI 层过滤并说明跳过数。
- **长度口径**：名称/描述按 trim 后 `String.length`（UTF-16 code units）计数，与 Store 验收一致；emoji/补充平面字符按 2 计，不等同于字素字形数（PRD “字”的字面限制）。
- **范围**：仅 PC 本地单用户；S1-06 的心形、＋号/新建歌单、正在播放页改造未做；侧栏无最近播放/收藏；App 侧在线歌单、离线只读、墓碑与 412 留 S3；收藏/离线下载尚不存在；队列不能从歌单以外插入/混源；无歌单拖拽排序（按 PRD 不要求）。
- **性能/规模**：未做 100+ 歌单或 3k 曲目性能；侧栏歌单列表最大高度 220 可滚动；添加歌曲选择器逐页 200、最多 100 页；无大数据量基准。
- **测试素材**：合成静音 WAV、假元数据/假后端 + 真实 SQLite；非用户真实 100+ 曲库；没有真实音频听感验证。
- **未重跑**：opt-in 30 分钟 soak 与 opt-in 真实默认切换沿用 S1-04 证据（本轮 default switch 环境依赖未重跑、soak 非 S1-05 必需）；无真实物理设备变化。
- **可访问性**：未逐项检查读屏/焦点循环；侧栏隐藏 `…` 仍可 Tab 聚焦并显示；Undo 条暂停未做。

## 6. 日志、构建产物与哈希

- 日志目录：`D:\toolchains\cache\logs\`。
- 最终日志（均 `D:\toolchains\cache\logs\`）：
  - `s1-05-all-integration-final.log`（最终完整 Windows 集成，50 passed + 2 skipped）
  - `s1-05-unit-test-final.log`（Flutter 纯单测 9 passed）
  - `s1-05-pc-core-regression.log` / `s1-05-dart-rust-regression.log`（pc_core 196、pm_domain 111、Rust 61）
  - `s1-05-build-final.log`（最终构建 exit 0）与产物 SHA-256（下）
  - 开发期/修复日志（不作为最终依据）：`s1-05-queue-save-test-1..3.log`、`s1-05-detail-edit-add-test-1..2.log`、`s1-05-remove-delete-test-1..2.log`、`s1-05-edge-persistence-test-1..2.log`、`s1-05-failure-injection-test-1.log`、`s1-05-playlist-tests-after-qa-fixes-2..3.log`、`s1-05-all-integration-1.log`（已中止的预跑）等。
- 最终构建产物（`apps/pc/build/windows/x64/runner/Debug/`，Debug；`scripts\pc-build.ps1` exit 0，Flutter 构建 13.9 s）：
  - `personal_music_pc.exe` 1,029,632 B，SHA-256 `97BDA31452806D242751CF7FEDBB2CF39FA77E4546FC7D03771DF0664059E816`
  - `pm_bridge.dll` 6,815,744 B，SHA-256 `818FE181377C97A20FEB1D95224E2E9F7866B5700FE970DD379B2E6DD47CE837`（与 S1-04 相同）
  - `sqlite3.dll` 2,265,088 B，SHA-256 `0A0D36C8409E2758A8C5319DC53101F8B01CEA3FCCDB5603E91B657DFC0073A8`
- 最终日志/回归日志 SHA-256（`D:\toolchains\cache\logs\`）：

| 日志 | 字节 | SHA-256 |
| --- | ---: | --- |
| `s1-05-all-integration-final.log` | 33,786 | `20C61189B6635F600ED6A391314AA485C770BA66DBC62767E5A51218BC794229` |
| `s1-05-unit-test-final.log` | 1,117 | `79825C9BD1FC4082BB90087C034FFD0E0F8667349565EA76569584A901636388` |
| `s1-05-app-analyze-final.log` | 101 | `F46BC788C704DE2F9E139001B60F3DBA8CF705F5BC30AB15F4E364D7450DA4D8` |
| `s1-05-build-final.log` | 1,418 | `9DA3302B85574AA452D0E6263EE07C81B67042A2EEFFC52C25E6E95BF8987780` |
| `s1-05-pc-core-regression.log` | 786 | `0D77F903D20191EA7012571293E1318790D991F9DC04D2C6480D1A8CF3FE865E` |
| `s1-05-dart-rust-regression.log` | 3,250 | `C31264ED91A733DB7DA7EE319F8BAC78DB09B89F2E3AF3A328962839C70C1FF8` |

- 注：`s1-05-pc-core-regression.log` 为 lead 独立复跑（pc_core 196、format/analyze 0）；`s1-05-dart-rust-regression.log` 为 pm_domain 111 / pc_core 196 / Rust 61 fmt/clippy/check 回归（输出中 PowerShell 把 cargo 的 stderr `Finished` 当作错误显示，但各段捕获退出码均为 0；见该日志）。
- 最终代码状态：本证据随 S1-05 提交入库；tag `pc-s1-05-2026-12-25`（见 git log/tag）。

## 7. 复现入口

- 代码：`services/pc_core/lib/src/library/{app_database.dart,models.dart,errors.dart,library_store.dart}`；`apps/pc/lib/playlists/{playlist_helpers,playlist_dialogs,playlist_add_dialog,playlist_detail_page}.dart`；`apps/pc/lib/playback/queue_panel.dart`；`apps/pc/lib/home_shell.dart`。
- 测试：`services/pc_core/test/library/{playlist_test,schema_test,migration_test}.dart`；`apps/pc/test/playlist_helpers_test.dart`；`apps/pc/integration_test/playlist_*_test.dart`；support `s1_05_support.dart`。
- 常用命令（加载 `. .\scripts\env.ps1` 后，从 subst `P:\apps\pc`）：

```powershell
flutter analyze --no-pub
flutter test --no-pub
flutter test integration_test -d windows --no-pub   # ~10 分钟，逐文件重编；audio 项会短暂发声
```

- 构建：`powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1`；环境/路径限制见 [apps/pc README](../../apps/pc/README.md)。
- 相关记录：开发记录 §15、[PC 优先开发计划](../开发记录/PC优先开发计划.md)、[技术决策 §11](../开发记录/技术决策-S0.md)、[服务 README](../../services/pc_core/README.md)、[apps/pc README](../../apps/pc/README.md)。qa-s105 的初始与修复后只读复核结论已并入 §4。
