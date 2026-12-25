# PC 播放页心形与＋号（PC6 / S1-06）验证与关闭记录

- 日期/时区：2026-12-25（Asia/Shanghai），本轮约 18:50–19:40（含实现、QA 复核、修复后重跑与最终构建）。
- 任务：PC-first P1 / S1-06：沉浸播放页、心形（PC 本地收藏）、＋号改为“添加到歌单”、局部状态更新、Toast 不抢焦点。
- 起点：`c749824`（S1-05，tag `pc-s1-05-2026-12-25`）。本轮提交与 tag 见仓库 git log（tag `pc-s1-06-2026-12-25`；证据随该提交）。
- 判定：**S1-06 功能通过（带范围限制）**；S1/P1 未完成，下一步 S1-07（真实 100+ 曲库日常验收与估算更新）。
- 分工：lead（UI/收藏控制器/心形、播放页、添加到歌单弹层、测试、证据与判定）；`favorites-core-dev`（task-21，pc_core schema v5 本地收藏、`playlistIdsContainingTrack`、13 新测试与 README）；`qa-s106`（task-22，独立只读复核）。

## 1. 本轮交付

| 范围 | 结果 |
| --- | --- |
| pc_core schema v5 | 新表 `favorite_tracks(track_id TEXT PK, created_at TEXT NOT NULL)`（无 FK；时间戳 UTC ISO-8601 秒精度）；`schemaVersion=5`；v1/v2/v3/v4→v5 迁移保留全部旧数据并得到空收藏表；`LibraryErrorCode.invalidFavorite`。**pc_core 209 tests**（+13：favorites_test 11、schema +1、migration +1）。 |
| 收藏 API | `LibraryStore.listFavoriteTrackIds()`（unmodifiable，created_at ASC,rowid ASC）、`setTrackFavorite({trackId, favorite})`（空/true 未知抛 invalidFavorite；true 校验 tracks 存在含 missing；重复 no-op 保留原时间；false 幂等可清理；事务+串行）、`playlistIdsContainingTrack(trackId)`（返回新 Set；空/未知为空；只读）。不改 tracks/playlists/playback/manual order。 |
| FavoritesController | `apps/pc/lib/favorites/favorites_controller.dart`：ChangeNotifier，HomeShell 打开时 await load；乐观本地更新 + 单链串行写入；仅最新操作可回滚，回滚到最后持久化值；返回用户安全错误 `收藏失败，请重试。`/`取消收藏失败，请重试。`；load 失败空集合且不抛（限制见 §5）。 |
| 心形按钮 | `TrackFavoriteButton`：局部 ListenableBuilder，只重建心形自身；语义 `button+toggled+label`+onTap；`trackId`/title；支持显式 FocusNode；失败用 SnackBar 的 liveRegion 内容提示（不抢焦点）；颜色/图标填充。接入：NowPlaying（大心形）、PlayerBar、AllSongs 行、PlaylistPage 行；共享同一控制器，跨页同步。 |
| 播放页（PC6） | `NowPlayingPage` 改为 Stateful：渐变沉浸背景、顶部返回/说明、270 封面、标题/艺术家、心形+“添加到歌单”按钮、单模式按钮、transport、进度、音量；一次性 220ms 入场淡入/位移（仅打开播放一次；心形/弹层不重建页面）；保留 S1-03 全部按键 key/行为；未知当前曲时心形/＋禁用。 |
| 添加到歌单弹层 | `add_to_playlist_dialog.dart`：顶部当前曲封面/歌名/歌手；搜索框 `搜索歌单`；歌单列表（名称+`N 首`、已添加置灰+`已添加`、点可选项立即加入并关闭、`正在添加…` 与全局禁用、失败内联保留弹层、412 刷新列表/成员态与精确提示）；无歌单空态与主按钮 `新建歌单…`；无结果 `没有找到歌单`+`清除搜索`；同一弹层切换新建（标题 `新建歌单`、`歌单名称` 1–60 trim 校验、预填 `我的歌单`/重名 `我的歌单 2…`、请求 ID 打开时生成重试复用、`返回歌单列表`/`创建并添加`、取消/Esc 回列表保留搜索）；成功后关闭、Toast `已添加到“<name>”` 或 `已创建“<name>”并添加这首歌`、焦点回＋号；页面不重建。 |
| HomeShell/路由 | `_open` 创建并 await FavoritesController.load；dispose；NowPlayingPage 注入 favorites+`onPlaylistsChanged`（加入歌单后刷新侧栏/歌单页版本）；PlayerBar/AllSongsPage/PlaylistPage 传入同一 favorites。 |
| 测试 | Flutter 单元新增 `favorites_controller_test` 4 + `add_to_playlist_helpers_test` 2（总 **15**）；Windows 集成新增 `now_playing_favorites_test` 3、`add_to_playlist_test` 4（共 7）；pc_core +13；独立 QA（§4）。 |

## 2. 对照 S1-06 / PC6 / R10 验收

| 需求 | 本机结果 | 证据 |
| --- | --- | --- |
| 心形本地收藏/取消；同步所有可见心形；`aria-pressed` 语义 | NowPlaying 心形点击乐观填充并写库；PlayerBar/AllSongs/Playlist 行心形均监听同一控制器并同步（测试覆盖 NowPlaying→AllSongs 行/PlayerBar、AllSongs 行→PlayerBar、Playlist行→PlayerBar）；`Semantics(toggled: favorite, label: 收藏/取消收藏 <title>, button, onTap)` | `now_playing_favorites_test` 1–3；`favorites_controller_test`；`track_favorite_button.dart` |
| 心形失败回滚 + live 提示；不显示假成功 | SQLite 触发器强制 INSERT/DELETE 失败：图标先乐观变再回滚，SnackBar liveRegion 显示 `收藏失败，请重试。`/`取消收藏失败，请重试。`，store 空/仍有收藏，本地随后重试成功 | `now_playing_favorites_test` 2 |
| 心形焦点不丢；进度/播放/队列不受影响 | 显式 FocusNode 先聚焦心形，点击后仍聚焦；页面 State 保持同一实例；无音频引擎调用、仍 playing、进度 `0:01` 不变；AllSongs/Playlist 行点心中不会触发行播放 | `now_playing_favorites_test` 1、3 |
| 收藏跨页/重启一致 | 同一 FavoritesController；关闭/重开 Store+HomeShell 后 AllSongs 行与 PlayerBar 仍为已收藏（列表 `[t1]`） | `now_playing_favorites_test` 1 |
| ＋号语义：`添加到歌单`、tooltip/aria、无 `加入播放队列` | NowPlaying 心形旁 `TextButton.icon`，tooltip/语义 `添加到歌单`，key `now-playing-add-playlist`；旧代码无加入队列按钮 | `now_playing_page.dart`；`add_to_playlist_test` |
| 弹层顶部当前曲、搜索、单选列表、已添加禁用/`已添加`、立即加入关闭、Toast | 顶部封面/歌名/歌手；搜索（name/description，大小写/空白折叠）；行名+`N 首`；已添加行 onTap null 并有 `已添加`；点 p2 成功关闭并 Toast `已添加到“夜车”`，p2 版本 1→2、顺序追加；未乐观改列表 | `add_to_playlist_test` 2 |
| 无歌单：空态+主按钮；无结果+清除搜索 | `还没有歌单`/`创建一个歌单，把这首歌收进去。`；初始焦点在 `新建歌单…`（FilledButton）；`没有找到歌单`+`清除搜索` 恢复列表 | `add_to_playlist_test` 1、2 |
| 新建歌单同一弹层；默认名/重名；1–60；成功后含当前曲；Toast；取消回列表保留搜索 | 标题 `新建歌单`、`歌单名称` 预填 `我的歌单`（已有则 `我的歌单 2`）；空名校验 `请输入歌单名称`；创建含当前曲、description 空、version 1；Toast `已创建“我的歌单”并添加这首歌`；`返回歌单列表`/Esc 保留搜索并回焦搜索框；再次新建预填 `我的歌单 2` | `add_to_playlist_test` 1、2；`add_to_playlist_helpers_test` |
| 初始焦点搜索/无歌单焦点新建/名称焦点；Esc/取消关闭回＋号 | 有歌单时搜索框聚焦（pump 检查）；无歌单新建按钮聚焦；新建时名称聚焦；Esc（列表）关闭并回焦＋号；Cancel 关闭并回焦＋号；Esc（新建）回列表且保留搜索；弹层为 showDialog 默认 closedLoop Tab 陷阱 + FocusTraversalGroup | `add_to_playlist_test` 1–4 |
| Toast 不抢焦点；不重建播放页/不重播动画/不丢进度 | 心形与弹层操作后 NowPlayingPage State 同一实例、backend 调用不变、仍 playing、标题/进度不变；焦点显式回＋号；入场 TweenAnimationBuilder 仅页面 State 创建时触发一次（操作不 setState 页面）；Toast 用 SnackBar 不请求焦点 | `add_to_playlist_test` 1–4；`now_playing_favorites_test` 1 |
| 失败保留弹层/不假成功；保存中禁用并显示 `正在添加…` | 触发器强制 UPDATE playlists 失败→inline `添加失败，请重试。`、弹层不关、行仍可重试、无已添加/Toast、无部分写入；触发器强制 INSERT playlists 失败→新建表单保留名称与状态、store 仍 1 个歌单，重试后恰好 1 个新歌单（同 requestId）；`_saving` 时按钮/行/关闭/Esc/遮罩禁用并显示 `正在添加…`（代码+QA 复核） | `add_to_playlist_test` 4 |
| 412 保留弹层、载入最新名称/成员态、可重试、不循环 | 打开后外部改名 p1（v2）：点击返回 412 精确提示、p1 行名更新、未加成员、版本仍 2；再外部把当前曲加入 p2（v2）：点击后刷新为 `已添加` 且禁用；随后点最新 p1 成功（v3，Toast 用最新名 `并发改名`） | `add_to_playlist_test` 3 |
| 心形/＋号不影响播放队列/当前/进度/文件 | 全部心形/弹层测试 backend.calls 不变、playing/标题/进度保持；pc_core 收藏 API 隔离测试证明不改 tracks/playlists/playback/manual order/scan/manual；无删文件代码 | `now_playing_favorites_test`；`add_to_playlist_test`；`favorites_test` |
| 沉浸播放页 | 渐变背景、大封面、顶部返回/说明、心形+添加到歌单、单模式按钮、transport/进度/音量；**无歌词与在线歌词匹配**（S1-06 计划行未含歌词，见 §5） | `now_playing_page.dart` |

## 3. 自动化结果（2026-12-25，本机）

环境：Windows 11，PowerShell 5.1；`. .\scripts\env.ps1`；Flutter 3.50.4 / Dart 3.14.4；从 subst `P:\apps\pc` 运行。

| 项目 | 命令 | 结果 |
| --- | --- | --- |
| pc_core | `dart format --output=none --set-exit-if-changed lib test`；`dart analyze`；`dart test -r compact`（`services/pc_core`） | format 0；analyze 0；**209 passed**（+13） |
| Flutter 单元 | `flutter analyze --no-pub`；`flutter test --no-pub`（`apps/pc`） | analyze 0；unit **15 passed**（format 1 + output_device 4 + playlist_helpers 4 + favorites_controller 4 + add_to_playlist_helpers 2） |
| Windows 集成（全部） | `flutter test integration_test -d windows --no-pub`；本机 `PM_BIG_LIBRARY_ROOT`/`PM_PC_DATA_DIR`；`PM_PLAYBACK_SOAK_SECONDS=0` | **57 passed + 2 skipped（7m05s）**；新增 7：now_playing_favorites 3 + add_to_playlist 4；skipped 为 opt-in 30 分钟 soak 与 opt-in 真实默认切换；日志见 §6 |
| Windows 构建 | `. .\scripts\env.ps1` 后 `powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1` | **exit 0**（增量构建 14.4s；产物/哈希见 §6） |

### 3.1 新增/关键测试说明

- `integration_test/now_playing_favorites_test.dart`（3）：NowPlaying 心形乐观收藏/取消/再收藏（显式焦点保持、页面 State 同一实例、无引擎调用、进度/标题保持），AllSongs 行/PlayerBar 同步与点心中不播放，Store+HomeShell 重开持久化；SQLite 触发器 INSERT/DELETE 失败回滚与 live 提示、重试成功；Playlist 行心形同步 PlayerBar、不触发播放。
- `integration_test/add_to_playlist_test.dart`（4）：无歌单空态+新建按钮焦点；新建表单名称校验/默认名/请求 ID/成功 Toast/回焦＋号/页面不变；再次打开已添加禁用+新建预填 `我的歌单 2`+Esc（新建回列表、列表关闭）；有 3 个歌单时搜索/无结果/清除搜索/已有项禁用/新建返回保留搜索/点选 p2 加入并 Toast/再次打开已添加/取消回焦；412 外部改名与外部加入当前曲的成员态刷新/重试/Toast 最新名；通用 UPDATE/INSERT 触发器失败保留弹层与表单、无部分写入、重试后仅建一个（requestId 由代码保持；预提交失败不落库，UI 结果无法区分新旧 ID，幂等重放由 pc_core playlist_test 覆盖）。
- `test/favorites_controller_test.dart`（4）：load 成功/失败；乐观更新与写串行；收藏/取消失败回滚及文案；两次排队写中旧失败被新操作覆盖、最新也失败时回滚到最后持久化值。
- `test/add_to_playlist_helpers_test.dart`（2）：新建默认名 `我的歌单`/`我的歌单 2`/`我的歌单 3`（含空白、跳号规则）；name/description 搜索与大小写/空白折叠、空查询与无结果。

## 4. 独立只读复核与修复

- **qa-s106**（task-22，独立只读静态复核：只读 git/grep/reading 与 Flutter SDK 源码，未改文件、未运行 flutter/dart/构建/integration）：**初始 0 P0/P1**；P2×5、P3×6。确认核心链路（心形乐观+串行+最新失败回滚到最后持久化值、412 重载名称/成员态并重试、失败不假成功、焦点回＋号、页面 State 同一实例、不误触发播放、pc_core 迁移/隔离/测试）成立，无假绿测试。
- **P2 处理**：
  - ① `services/pc_core/README.md` 曾被并发误覆盖删掉 S1-03/S1-05 两节且无 S1-06 正文（QA 首见即已如此）——lead 从 HEAD 恢复两节并补 S1-06 章节；**首次合并后 QA 快速确认时发现两节仍缺失（lead 的第二次写覆盖了恢复）**，lead 随后按 HEAD 396–510 行重新合并并核对标题存在（§运行、S1-01/02/03/05/06，现 558 行（另修复 lead 第一次合并时漏回的 S1-02 一条限制行））；**此最终 README 修复由 lead 自查，未再交 QA 复核**。
  - ② `apps/pc/README.md` 仍写“下一步 S1-06”“基础页无心形/＋号”（19/103/120/124 行）——已更新状态、favorites/加歌单/播放页、测试与限制、下一步 S1-07。
  - ③ 收藏 load 失败静默空集、无提示/重试——**保留为限制**（QA 同意可作为已记录限制；不删除库中旧收藏，但用户看到空集；见 §5）。
  - ④ raw `Dialog` 只有 dialog role、无标题关联——lead 在 Dialog 内加 `Semantics(namesRoute: true, label: 新建歌单/添加到歌单)`（未读屏实测）。
  - ⑤ 412 后外部删除全部歌单时，错误文本被空态提前 return 吞掉——lead 在空态分支也渲染 `_errorText`（412 提交仍保留弹层/错误；未新增该场景自动化）。
- **P3 处理/登记**：失败 SnackBar 在成功重试后仍停留——lead 将心形改 Stateful，仅记录自己的失败条并在成功时只收自己的（集成测试补“成功后旧失败文案消失”断言）；requestId 复用测试不能区分复用/新 ID（失败 INSERT 未落库）——措辞已弱化，幂等重放由 pc_core playlist 测试覆盖，见 §3/§5；`_finish` pop 前恢复 `_saving=false` 的帧级窗口——改为直接 postFrame pop；412 两次读取（列表/成员）非原子——单写者下不可达，登记限制；新建视图 X tooltip“关闭”实为返回列表——tooltip 改 `返回歌单列表`；搜索同时匹配名称与描述（超出 PRD“搜索歌单”最小字段）——已在 §1/§5 披露。
- 修复后 `qa-s106` 做过一次快速只读确认（不运行命令/不改文件）：**未发现新 P0/P1/P2**；确认 apps/pc README、Dialog Semantics/错误空态/tooltip、心形失败条清理+新断言、`_finish`、证据 §4/§5 与 requestId 措辞均成立；P2#3 load 失败仍按已记录限制接受。它同时发现当时 pc_core README 的 S1-03/S1-05 仍缺失（见上，lead 随后最终合并）与一个非阻塞 P3：失败 SnackBar 归属按心形按钮实例记录，同一曲由 A 按钮报失败、B 按钮随后成功时，A 的旧文案仍留到 3 秒超时（已登记）。
- Lead 最终验证：`dart format`/`flutter analyze --no-pub`、Flutter unit、S1-06 定向集成、最终全量集成与 `scripts\pc-build.ps1`（§3/§6）；除 README 最终合并外，其余代码修复均在 QA 快速确认前完成并由 QA 复核。


## 5. 已知限制与未验证（必须与“通过”同时阅读）

- **无歌词/在线歌词匹配**：本轮播放页仍不解析 LRC、不提供同步歌词/滚动位置；验收 R10 中“歌词 scrollTop 不变”无法在本轮自动化（无歌词实现）。S1-06 计划行未含歌词；在线匹配/歌词显示留后续。
- **PC 收藏/最近页未实现（S2-04，范围允许）**：仅实现心形状态、持久化与跨页同步；侧栏无“最近/收藏”入口与页面；App 本期不加＋号/收藏页未做；App 在线歌单沿用 S1-05 范围。
- **真实网络/多端 412 未验证**：添加到歌单 412 由同一 SQLite Store 的外部写入模拟（更新歌单/加入歌曲），无 HTTP/If-Match/第二设备；单机单写者假设仍适用。
- **失败注入范围**：`sqlite3` 仅测试 dev_dependency；收藏失败用 `favorite_tracks` INSERT/DELETE 触发器；添加到歌单通用失败用 `playlists` UPDATE/INSERT 触发器；未注入磁盘满/权限/真实引擎/输出等失败；未做 UI 保存中正在添加的挂起窗口自动化（操作极快，仅代码与 QA 读码；`_saving` 同步置位）。
- **收藏加载失败**：`FavoritesController.load` 失败不抛、不弹提示，心形初始为未收藏（库中旧收藏仍在，只是未显示）；没有显式重试入口（需重启应用或后续切片）。**风险（QA 指出）**：用户看到心形为空，可能误以为未收藏而点击一次（写 true，通常为 no-op）再点击一次取消（写 false），从而真实删除库中原有收藏；加载失败本身不删旧收藏。
- **命名并发与创建竞态**：新建表单默认名基于打开时列表计算；若另一写者同时创建同名歌单，Store 允许重名导致两个同名歌单（无唯一约束）；未与第二写者验证。
- **身份/规模**：收藏表允许库外/失效 ID 保留（`setTrackFavorite(false)` 可清理；`listFavoriteTrackIds` 原样返回）；`playlistIdsContainingTrack` 使用 `playlist_items` 的 `(playlist_id,track_id)` 唯一索引的非前导列，大库性能未测；未做 100+ 歌单/3k 曲目性能；时间戳秒精度。
- **焦点/键盘**：Enter/Esc/Cancel/返回列表与回焦＋号有测试；Tab 陷阱依赖 showDialog 默认 closedLoop + FocusTraversalGroup，未做 Tab 循环自动化；无全量读屏审计（心形 toggled 语义、liveRegion 文本已实现但未读屏实测）。
- **动画**：入场动画仅页面 State 首次构建触发一次（TweenAnimationBuilder 目标值不变不重启）；测试用页面 State 同一实例与无重建/无引擎调用验证；未做帧级动画计数自动化；心形/弹层不调用页面 setState。
- **QA 登记的其余限制**：失败 SnackBar 归属按按钮实例（同曲 A 失败后 B 成功，A 的旧失败文案可能留到 3 秒超时）；412 刷新先 `listPlaylists` 再成员查询、非原子（单机单写者下不可达）；新建默认名并发同名可能；搜索同时匹配描述（> PRD 最小“搜索歌单”字段）；`_finish` 等待 postFrame pop 期间 `_saving` 保持 true（已禁用，不会重复提交）；`requestId` 复用仅由代码与 pc_core 幂等重放覆盖，UI 注入的预提交 INSERT 失败无法从结果区分新旧 ID；心形语义 `toggled`/liveRegion、Tab 循环、保存中挂起窗口、动画帧计数未自动化。
- **测试素材**：合成静音 WAV、假元数据/假后端、真实 SQLite；非用户真实曲库；无真实音频听感验证；opt-in 30 分钟 soak/真实默认切换沿用 S1-04 证据（本轮未重跑）。
- **未做**：收藏/最近页、心形在 LibraryHome/旧 LibraryPage、播放页歌词、App ＋号、离线/下载、S1-07 日常验收、3k 性能、无障碍全量审计。

## 6. 日志、构建产物与哈希

### 6.1 产物（`apps/pc/build/windows/x64/runner/Debug`）

| 产物 | 字节 | SHA-256 |
| --- | ---: | --- |
| `personal_music_pc.exe` | 1,029,632 | `97BDA31452806D242751CF7FEDBB2CF39FA77E4546FC7D03771DF0664059E816` |
| `pm_bridge.dll` | 6,815,744 | `818FE181377C97A20FEB1D95224E2E9F7866B5700FE970DD379B2E6DD47CE837` |
| `sqlite3.dll` | 2,265,088 | `0A0D36C8409E2758A8C5319DC53101F8B01CEA3FCCDB5603E91B657DFC0073A8` |

说明：本轮未改 Rust/FRB/原生产物，exe/两个 DLL 与 S1-05 最终产物哈希相同；Dart 代码变更在 Flutter 资源/内核包中，构建 exit 0 且集成测试使用新二进制通过。

### 6.2 日志（`D:\toolchains\cache\logs`）

| 日志 | 字节 | SHA-256 | 内容 |
| --- | ---: | --- | --- |
| `s1-06-all-integration-final.log` | 37,342 | `E7DE09565B85F7686BDBD54E53B3F0CF9D80B90FB09593ACD31B1A4B73387428` | Windows 全量集成 57 passed + 2 skipped，7m05s（最终） |
| `s1-06-pc-core-regression.log` | 563 | `1DED268C3A2C61602E8122CE996DE912183267B3B03489509A3110C8A8488D37` | pc_core format/analyze 0 + 209 passed |
| `s1-06-domain-rust-regression.log` | 2,198 | `8FE995DC1F157DCD9F734E1D86E623DB879EE9514BAAB3E655F7BE93629816A0` | pm_domain format/analyze 0 + 111 passed；Rust fmt/clippy 0 + 61 passed |
| `s1-06-unit-test-final.log` | 3,940 | `0159CB7FDC0E876D6005EBF2B1DCA144BD288E74C64E80BAE0A2CDB51F03D299` | Flutter unit 15 passed（最终） |
| `s1-06-app-analyze-final.log` | 198 | `7CF5D22D11973FE64A62FE39704BB6FEBE601046793B136441CC5305E72849BE` | Flutter analyze 0 issue（最终） |
| `s1-06-build-final.log` | 2,396 | `DA5FBB5096FCF85225650695EAF15916A1EC1974B5F28FCD381895E9B1D63825` | `pc-build.ps1` exit 0（14.4s） |

其他过程日志（非最终）：`s1-06-all-integration-1.log`（首轮全量 57+2，10m17s，编码修复前）、`s1-06-targeted-after-fixes.log`、`s1-06-favorites-after-fixes.log`、`s1-06-unit-test-*.log`；最终以上表为准。


## 7. 复现入口

- 代码：`services/pc_core/lib/src/library/{app_database.dart,errors.dart,library_store.dart}`；`apps/pc/lib/favorites/{favorites_controller,track_favorite_button}.dart`；`apps/pc/lib/playlists/{add_to_playlist_dialog,add_to_playlist_helpers}.dart`；`apps/pc/lib/playback/{now_playing_page,player_bar}.dart`；`apps/pc/lib/all_songs_page.dart`；`apps/pc/lib/playlists/playlist_detail_page.dart`；`apps/pc/lib/home_shell.dart`。
- 测试：`services/pc_core/test/library/favorites_test.dart`；`apps/pc/test/{favorites_controller,add_to_playlist_helpers}_test.dart`；`apps/pc/integration_test/{now_playing_favorites,add_to_playlist}_test.dart`；support `s1_06_support.dart`。
- 常用命令（加载 `. .\scripts\env.ps1` 后，从 subst `P:\apps\pc`）：

```powershell
flutter analyze --no-pub
flutter test --no-pub
flutter test integration_test -d windows --no-pub
```

- 构建：`powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1`；环境/路径限制见 [apps/pc README](../../apps/pc/README.md)。
- 相关记录：开发记录 §16、[PC 优先开发计划](../开发记录/PC优先开发计划.md)、[技术决策 §12](../开发记录/技术决策-S0.md)、[服务 README](../../services/pc_core/README.md)、[apps/pc README](../../apps/pc/README.md)。