# personal-music · Windows 桌面端（PC-first）

本目录是 Windows PC 端 Flutter 应用。所有者已决定 **App 测试延后、先完成 PC 端开发**。

**当前状态（2026-12-25 后续，v0.4.0+4）**
- **P0 音频探针通过（带限制）**；**S1-01** 曲库扫描/身份/SQLite、**S1-02** 所有歌曲/排序/搜索/分页/定位/改序/基本专辑、**S1-03** 队列/四模式/持久化/重启恢复/基础播放页均已关闭（带范围限制）。
- 下一步 **S1-04 输出设备（PC1）**；**P1/S1 整体未完成**，真实用户 100+ 曲库日常使用仍留 S1-07；原始 S0 的 Android 真机/LAN 端到端仍未验收。

## 页面与数据

- `lib/main.dart`：`RustLib.init()` 后进入 `HomeShell`。
- `lib/home_shell.dart`：主壳。侧栏“音乐库 / 所有歌曲(N)”+ 调试入口“音频探针”；顶部共享“专辑 / 歌曲”页签（同一 AllSongsPage、唯一选中）；底部 `PlayerBar`；右侧可开 `QueuePanel`；离开编辑顺序仍有 guard。主页持有 store、prefs、`PlaybackController`；没有第二份播放状态。
- `lib/playback/`（S1-03）：
  - `audio_backend.dart`：`AudioBackend` 接缝 + `FrbAudioBackend`（`audioPlay` 单文件、暂停、seek、stop、`audioSetGain`、同步快照）。
  - `playback_controller.dart`：Dart 侧播放编排。`QueueStateMachine`（`packages/pm_domain`）负责队列/四模式/随机历史/首尾/不可用跳过；pc_core v3 持久化队列/当前/进度/模式/音量；200ms 轮询引擎快照驱动进度更新、自然播完与自动前进；命令串行化；显示层面通过 `ChangeNotifier` 与 `currentInfo` 投影。
  - `player_bar.dart`：当前曲信息/打开正在播放、唯一的模式按钮（四选一菜单）、上一首/播放暂停/下一首、进度条与时间、队列开关、静音与音量滑块。空队列显示“队列为空 · 未在播放”并禁用 transport/进度（模式菜单仍可用）。
  - `queue_panel.dart`：队列面板（`存为歌单` 在 S1-05 前禁用；`清空` 保留当前且 ≤1 首/空禁用以 tooltip 说明；≥1 首时显示行，支持拖拽/上移/下移/移除/点击播放；空态与单曲说明；打开时显式取焦，Esc 关闭；关闭后不自动还焦到队列开关）。
  - `playback_widgets.dart` / `now_playing_page.dart`：模式菜单（四项单选+文案+当前已选+空/单曲说明+Esc 关闭+回焦）、进度/音量滑块、封面占位、基础“正在播放”页（封面/标题/歌手、一个模式按钮、transport、进度、音量；无心形/＋号/歌词/动画，留 S1-06+）。
  - `lib/all_songs_page.dart`：S1-02 规范页（搜索/分页/排序/改序/定位/跟随）。进入时当前曲来自 `PlaybackController.currentInfo`；点行通过 `HomeShell` 调 `PlaybackController.playFromLibrary`，按**全库手动顺序**建立队列（与当前排序/搜索视图无关）并从被点曲目开始。
  - 旧 `lib/library_page.dart` 是 S1-01 旧界面，主程序已不导航到它；仍由旧集成测试作回归（过渡技术债）。
- `lib/library_home_view.dart`：音乐库页；保留 S1-01 添加/重扫/根管理与扫描摘要 + 基本专辑网格（点专辑→按专辑名搜索进入 All Songs）。
- `lib/library_prefs.dart`：排序偏好 JSON `library_view.json`（`sortField`/`sortDirection`）；默认 `%LOCALAPPDATA%\personal-music\library_view.json`，`PM_PC_DATA_DIR` 可覆盖。
- 曲库/持久化（`services/pc_core`）：schema v3；`library_roots`/`tracks`/`scan_runs`/`library_state` + `playback_state`（单行：queue_json/current_index/position_ms/play_mode/volume/updated_at）；默认 `%LOCALAPPDATA%\personal-music\library.sqlite`，封面 `covers/`。v1→v3、v2→v3 迁移保留曲库数据。
- `packages/pm_domain`：纯 Dart `QueueStateMachine`/`PlaybackMode`/`QueueMove`/`QueueEditResult`（无 Flutter/IO 依赖），111 个单测；web/Android 后续可复用语义与测试向量。
- Rust：`native/rust_core/src/engine.rs` 线程化 `AudioEngine`（每首单文件播放、暂停/seek/stop、引擎级运行时 gain 在暂停/切歌/新 session 保留）；`metadata.rs` lofty 0.26.0；FRB `audioPlay/audioSetGain/...` 与生成 Dart API。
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
dart test        # services/pc_core：168；packages/pm_domain：111；各自目录运行
flutter analyze --no-pub     # apps/pc：No issues found
flutter test --no-pub        # 1 个纯格式单测
flutter test integration_test -d windows --no-pub   # 22 passed + 1 skipped(opt-in soak)；约 3m27s；audio 项会短暂发声

# 30 分钟队列长稳（真实引擎、静音 WAV、repeatAll；默认跳过）：
$env:PM_PLAYBACK_SOAK_SECONDS='1800'
flutter test integration_test\playback_soak_test.dart -d windows --no-pub
```

- 集成测试使用的环境变量：`PM_PC_DATA_DIR`（`library_default_store_test`）、`PM_BIG_LIBRARY_ROOT`（`library_big_scan_test`、`all_songs_big_library_test`）；本机：`P:\apps\pc\build\pm-test-tmp\default-ui`、`P:\apps\pc\build\pm-big-library`（120 文件派生库复制件）。
- 集成测试（22 passed）：S0 `audio_bridge_smoke`/`audio_probe`；S1-01 `library_scan`/`library_ui`/`library_default_store`/`library_big_scan`；S1-02 `all_songs_ui`/`all_songs_follow_edit`(2)/`all_songs_big_library`/`all_songs_playback`；S1-03 `playback_queue_modes_test`(9)/`playback_real_audio_test`(2)。opt-in 跳过 1：`playback_soak_test`。
- S1-03 测试覆盖：
  - `playback_queue_modes_test`（假 audio backend + 静音 WAV 库）：空队列/单曲队列与模式菜单空/单曲说明/已选状态/回焦；repeatOne 自动重播；sequential 播完停住保留当前、再按播放从 0 重播；全库手动顺序队列、队列上移/下移/移除/清空保留当前/清空禁用；暂停/恢复/seek/音量/静音；多曲模式切换不调用引擎、不改队列/当前/进度；自然结束后 keep queue 前进；shuffle 不改队列；重启（store 关闭重开）恢复队列/当前/进度/模式/音量且保持暂停；基础正在播放页单模式按钮/transport/Esc 回焦；缺失曲目跳过 Toast；无可播放队列停止提示；pending 自动结束不跳过多余曲目（慢命令+手动下一首竞态回归）；恢复时过滤未知 ID 且孤儿进度归零。
  - `playback_real_audio_test`（真实 FRB 引擎 + 静音 WAV，fake metadata + 真实 SQLite）：自然播完自动切到下一首；暂停/恢复；手动下一首/上一首；运行时音量 `audioSetGain`；重启后保持暂停（不自动出声）、按保存进度续播、模式/队列/进度恢复。
  - `playback_soak_test`：30 分钟连续 repeatAll 队列播放；最终 1800 s / checks=1778 / transitions=461 / maxNonPlayingStreak=1 / streamErrors=0 / 结束时 playing、队列仍 6 首；日志含约 elapsed 730–851s 的 2 组外部桌面 pointer-down 诊断（非测试脚本；无错误），详见 [S1-03 证据](../../docs/evidence/2026-12-25-pc-playback-s1-03.md)。
- 旧 `library_page.dart` 测试（`library_ui_test`/`library_default_store_test`）在实现迁移后仍通过。

## 已验证（2026-12-25 S1-03 摘要）

- Rust：`cargo fmt --check`、`cargo test` **50 passed**（+4 gain 测试）、`cargo check`（apps/pc/rust）通过；FRB codegen 2.13.0 重新生成 `lib/src/rust/`。
- `packages/pm_domain`：format 0 / analyze 0 / **111 passed**。
- `services/pc_core`：format 0 / analyze 0 / **168 passed**（153+15；schema v3、迁移、校验）。
- Flutter：`flutter analyze --no-pub` 0；`flutter test --no-pub` 1 passed；Windows 集成 **22 passed + 1 skipped(opt-in soak)**（3m27s）；最终构建产物哈希与 soak 数据见证据。
- 30 分钟 soak：1800 s、461 次自然切歌、0 streamErrors、最终 playing/队列 6 首（`maxNonPlayingStreak=1`）；有 2 次外部 pointer-down 诊断已披露，见证据。
- 独立只读 QA（`qa-s103`）发现自动结束 pending 与手动命令竞态（P1）、初始化读失败写回/孤儿进度/保存失败静默（P2）等；lead 已修并加两条回归（当前 queue/modes 9 项），修复后 QA 快速只读确认无新 P0/P1；未修的键盘 radio/窄窗口/面板还焦等已列为本 README 与证据的限制。
- 日志/哈希、完整命令与边界：[S1-03 验证](../../docs/evidence/2026-12-25-pc-playback-s1-03.md)、[S1-02 验证](../../docs/evidence/2026-12-25-pc-all-songs-s1-02.md)、[S1-01 验证](../../docs/evidence/2026-12-25-pc-library-s1-01.md)、[P0 验证](../../docs/evidence/2026-12-25-pc-audio-probe.md)。

## 限制 / 未验证（S1-03）

- **存为歌单**：队列面板中的按钮在 S1-05 前禁用（tooltip 说明）；**没有独立“加入队列/插入/下一首播放”入口**；点 All Songs 行按全库手动顺序重建队列；专辑仍只是按名搜索。
- **随机历史不持久化**（按契约）：重启后 shuffle 以当前曲为起点重建历史；一轮不重复/不立刻重复由 pm_domain 单测覆盖，UI 只做模式切换/自动前进冒烟。
- **切歌依赖 200ms 轮询**：自然播完到下一首之间有短暂 gap；引擎逐首重建 stream，无预取/gapless；不要求跨格式 gapless。30 分钟 soak 每秒采样的最大非 playing 观测见证据。
- **进度持久化**：暂停/seek/切歌/模式/队列编辑/音量立即保存；播放中每秒保存位置。崩溃/强杀最多回退约 1s 进度；重启始终暂停、不自动播放。
- 音量：0..1 线性引擎增益，无独立“已静音”持久状态；静音按钮在 0 与 1 间切换（不恢复之前音量）；滑动停止时才提交，未做听感/响度验证（本轮素材为静音 WAV）。
- **素材**：S1-03 使用测试内生成的 48kHz 单声道静音 WAV（2.5–5s）；`playback_queue_modes_test` 另用假 backend；S1-02 的 `all_songs_playback_test` 仍用 3 个真实带标签短夹具。不是用户真实曲库，也没有商业曲目。
- 不可用曲：依赖 S1-01 `isMissing` 标记；跳过/无歌提示已测试；文件在播放中被删除/读取失败的运行中行为未做失败注入；播放失败只给 SnackBar、不自动跳过。
- 缺失行保留、清空只保留当前、移除当前切到下一可播放；移除当前后的具体新索引由 pm_domain 规则决定并由测试覆盖。
- 无队列插入/去重管理（当前队列由全库顺序；重复 trackId 允许但未在 UI 中产生）；拖拽排序未做自动化；模式菜单键盘方向键/循环导航、radio role、aria-haspopup/expanded 未做（当前只做 selected Semantics + Esc 关闭/回焦）；队列面板关闭后不自动还焦、行内移除重建后 Esc 可能失效；默认窗口 1280 与测试 1400×900 已验证，更窄窗口底栏可能溢出（未做响应式）；无 PlaybackController 独立单测/失败注入，pathResolver 抛错只做代码修复。
- 侧栏仍只有“音乐库/所有歌曲/音频探针”；最近播放/收藏/歌单/设置未实现（S1-05/06、S2）。基础正在播放页无心形/＋号/歌词/动画（S1-06/S2）。
- 未做：失败注入（保存失败/引擎错误）、3k 性能、用户真实 100+ 曲库日常、输出设备、音频探针与主播放器的并发所有权（打开探针会先暂停并释放主播放器引擎会话）。
- 旧 `LibraryPage` 仍保留（仅测试）；未推送远端，CI 未远端执行（已加 pm_domain 测试步骤）；Rust 生成绑定需提交；未做 release/安装包/签名/许可证归集。

## 下一步（S1-04）

输出设备（PC1）：默认跟随/显式选择；活动端点枚举与同名区分；掉线暂停 + 不可用行；同 ID 回插仅恢复绑定、保持暂停；启动不可用时不自建流；失败回滚（含首次 COM/热插拔学习）；设置页读写同一输出设置；完成后 S1-05 歌单/并发与队列存歌单。
