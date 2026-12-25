# personal-music · Windows 桌面端（PC-first）

本目录是 Windows PC 端 Flutter 应用。所有者已决定 **App 测试延后、先完成 PC 端开发**。

**当前状态（2026-12-25 后续）**：
- **P0 音频探针通过（带限制）**：FRB 2.13 + 线程化 `AudioEngine` + 探针 UI；e2e 与 30 分钟长稳有证据。
- **S1-01 曲库扫描与身份完成（带素材/身份限制）**：lofty 元数据/封面、SQLite/drift、稳定 UUID、手动重扫、缺失保留。
- **S1-02 所有歌曲/排序/搜索/分页/定位/改序/基本专辑功能通过（带范围限制）**；主界面为 `HomeShell`。下一步 **S1-03 队列/四模式/持久化**；**P1/S1 整体未完成**。

## 页面与数据

- `lib/main.dart`：`RustLib.init()` 后进入 `HomeShell`。
- `lib/home_shell.dart`：主壳。侧栏“音乐库 / 所有歌曲(N)”+ 调试入口“音频探针”；顶部共享“专辑 / 歌曲”页签；`音乐库→歌曲` 与侧栏“所有歌曲”是同一个 `AllSongsPage`（唯一选中，语义 `selected` 可测）。持有 store、prefs、当前播放状态；检测未保存改序并通过 guard 阻止/确认离页。
- `lib/all_songs_page.dart`：规范页。7 种排序（自定义顺序/标题/艺术家/专辑/年份/时长/最近添加）+ 升/降序（自定义无方向；前五项默认升，最近添加默认降）；搜索（280ms 防抖并显示“搜索中…”，标题/艺人/专辑，保留汉字，大小写/全半角折叠）；键集分页（50/页，默认；滚到底自动加载）；定位后显示“加载更早”；当前曲吸顶条（正在播放：歌名 · 歌手）；行“正在播放”徽标+高亮；定位当前（焦点留按钮；过滤排除/外部曲/无当前时禁用并解释）；用户滚动/指针/列表聚焦后暂停跟随，点定位重新启用；编辑顺序（仅自定义且无搜索时可进入，搜索框禁用并显示“编辑顺序时不可搜索”）：草稿、拖动+上移/下移/置顶/置底、保存、取消、Esc、有改动离开确认（侧栏/页签）、412 冲突（重新载入最新顺序/继续编辑）、保存失败保留现场。
- `lib/library_home_view.dart`：音乐库页。添加/重扫根与扫描摘要（S1-01 能力保留，根管理折叠在 ExpansionTile 中）+ 基本专辑网格；点击专辑会在 All Songs 以专辑名作为搜索词打开（基本入口，非精确过滤/详情）。
- `lib/library_prefs.dart`：排序偏好 JSON `library_view.json`（`sortField`/`sortDirection`）；默认路径 `%LOCALAPPDATA%\personal-music\library_view.json`，`PM_PC_DATA_DIR` 可覆盖。失败回落默认。
- 旧 `lib/library_page.dart` 是 S1-01 界面，主程序已不导航到它；仍由旧集成测试作回归（过渡技术债）。
- `lib/audio_probe_page.dart`：S0-04 音频探针（文件、设备、循环、播放/暂停/seek/下一首/停止）；侧栏“音频探针（调试）”或 `Navigator` 可进入。仍是探针。
- 曲库无变化：`services/pc_core/lib/src/library/`（schema v2、查询/排序/分页/定位/手动顺序/专辑/路径查找）；默认数据库 `%LOCALAPPDATA%\personal-music\library.sqlite`，封面 `covers/`。
- Rust：`native/rust_core/src/metadata.rs`（lofty 0.26.0）与 `engine.rs`；`rust/src/api/audio.rs`、`metadata.rs`；`lib/src/rust/**` 为生成绑定。
- **当前播放（S1-02 临时语义）**：点击 All Songs 行调用现有 `audioPlay([绝对路径], null, false)` 单曲播放；`HomeShell` 每 400ms 轮询 `audioSnapshot()`，经 `store.findTrackByFilePath` 解析当前曲，并同步吸顶条/行高亮/定位可用性。`audioStop` 会清空当前曲；非曲库文件显示“当前播放的歌曲不在曲库中”。**没有队列/四模式/重启恢复**，留 S1-03；点行会替换当前引擎队列。
- SQLite 原生库：`sqlite3_flutter_libs: 0.5.42`（0.6.0+eol 为空包）在 CMake 构建时下载 SQLite 源码并打包 `sqlite3.dll`。首次/clean 构建需网络且约 3 分钟（本机 189.1 s）；增量约 20 s。

## 构建（本机中文路径的必需入口）

```powershell
# 仓库根目录；自动建立 subst P: 并加载 scripts\env.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1
# 干净构建（会重新下载 SQLite 源码）：
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1 -Clean
# 运行：
.\apps\pc\build\windows\x64\runner\Debug\personal_music_pc.exe
```

- 工具链：Flutter 3.50.4 / Dart 3.14.4；VS Build Tools 2022（MSVC 14.44、CMake 3.31.6、Ninja 1.12.1）；Rust 1.101.0 MSVC；FRB 2.13.0；`pinyin 3.3.0`、`unorm_dart 0.3.4`（经 pc_core 间接依赖）。中文路径绕行见 [PC 工具链证据](../../docs/evidence/2026-12-25-pc-toolchain.md)。
- 产物包含 `personal_music_pc.exe`、`flutter_windows.dll`、`pm_bridge.dll`、`sqlite3.dll`、`file_selector_windows_plugin.dll` 等。当前仅 Debug 构建；无 Windows release/安装包/签名。

## 测试

```powershell
# apps/pc（经 subst P:；先 . .\scripts\env.ps1）
flutter analyze --no-pub                                   # No issues found
flutter test --no-pub                                     # 1 个纯格式单测

# 集成测试（Windows，真实 FRB/窗口；先 . .\scripts\env.ps1）
flutter test integration_test -d windows --no-pub         # 11 项（最终运行 2m13s）；audio 项会短暂发声
# 环境变量：
#   PM_PC_DATA_DIR      : library_default_store_test 使用；设置后才运行
#   PM_BIG_LIBRARY_ROOT : library_big_scan_test / all_songs_big_library_test 使用；设置后才运行
# 本机：PM_PC_DATA_DIR=P:\apps\pc\build\pm-test-tmp\default-ui
#       PM_BIG_LIBRARY_ROOT=P:\apps\pc\build\pm-big-library（120 文件派生库复制件）
```

集成测试（11 项）：
- `audio_bridge_smoke`、`audio_probe`：S0 音频桥接/播放回归。
- `library_scan`、`library_ui`、`library_default_store`、`library_big_scan`：S1-01 回归（真实 FRB 元数据+SQLite、缺失/恢复、root 规则、120 文件扫描 80 封面/稳定 ID；旧 UI 页与默认持久库）。
- `all_songs_ui_test`：30 首假元数据 UI 流程——导航/唯一选中、专辑入口、输入后“搜索中…”状态、滚动加载到最后一首、搜索/空结果/禁用改序说明、标题排序（拼音+自然数字 Track 2<Track 10）、偏好重启恢复。
- `all_songs_follow_edit_test`：当前曲自动定位、以已存在的当前曲重开 HomeShell 自动定位、吸顶条/徽标、定位按钮焦点、滚动后暂停跟随、定位重新启用、搜索排除/外部曲禁用、改序保存/取消/Esc/侧栏离开确认/冲突 412/重新载入/继续编辑。
- `all_songs_playback_test`：真实 3 个带标签夹具点击行播放 → 吸顶条/徽标/定位可用；停止清空；第二首 FLAC 播放。
- `all_songs_big_library_test`：真实 120 文件派生库（真 FRB 元数据）的查询层验证——4 页×30 无重复、拼音/自然顺序、搜索 60、年份 2019–2023、定位 `Track 60` anchor=14、排除空页、路径查找。

测试临时目录写 `apps/pc/build/pm-test-tmp`（受限 shell 中 app 不能写系统 Temp）。大库素材由开发脚本生成（不提交、不分发，依赖 Windows Media + dev FFmpeg）：
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\gen-pc-test-library.ps1
# 输出 D:\toolchains\cache\pc-test-library\library（120 有效 + corrupt + 无关文件）与 expected.csv
# 复制到工作区：Copy-Item D:\toolchains\cache\pc-test-library\library apps\pc\build\pm-big-library -Recurse
```

## 已验证（2026-12-25 后续摘要）

- Rust（本轮未改）：46 tests / fmt / clippy；见 S1-01 证据。
- `services/pc_core`：`dart format` 0；`dart analyze` 0；`dart test -r expanded` **153 passed**（S0 92 + S1-01 25 + S1-02 36）。纯 Dart 测试需要 sqlite3 原生库：`PM_SQLITE3_DLL` / `D:\toolchains\cache\sqlite3\sqlite3.dll` / 系统路径（测试 setup 有 override）。
- Flutter：`analyze` 0；单元 1 passed；Windows 集成 **11 passed**（2m13s）；`scripts/pc-build.ps1` exit 0（增量构建 12.8 s）。
- 120 真实文件查询：`scan_added=120 total=120 titlePages=4 uniqueTitles=120 searchMatched=60 yearRange=2019-2023 locatedTitle=Track 60 anchor=14`。
- 最终 Debug 产物：`personal_music_pc.exe` 1,029,632 B（SHA-256 `48F93012D00A8142AE928FFA382F66E36B4669B6EC12FA95A9EA9B97CDC34AD6`）；`pm_bridge.dll` 6,670,848 B（`53BDF3E1581483BF7869F029B90442B79288B3323495F154C0AA9DFA991F11B5`）；`sqlite3.dll` 2,265,088 B（`A837D4F7F4F4431EB06267832BB90AAC56FA670543FA46CED13E5965B482B079`）。
- 详细命令/日志哈希/边界：[S1-02 验证](../../docs/evidence/2026-12-25-pc-all-songs-s1-02.md)、[S1-01 验证](../../docs/evidence/2026-12-25-pc-library-s1-01.md)、[P0 音频验证](../../docs/evidence/2026-12-25-pc-audio-probe.md)。

## 限制 / 未验证（S1-02）

- **未接队列**：点行播放是单曲临时语义，替换当前引擎队列；无四模式/队列面板/重启恢复（S1-03）。
- 侧栏目前只有“音乐库/所有歌曲/音频探针（调试）”；最近播放/收藏/歌单/设置未实现（S1-05/06、S2）。
- 专辑入口=以专辑名作为搜索词，不是精确 album filter，也无专辑详情；完整专辑留 S2-04。
- 搜索为 LIKE 子串，无 FTS/拼音/NFC；3,000 首性能基线未测（S2-04）。
- 排序：拼音来自 pinyin 3.3.0 短语词典，多音字未人工校对；自然数字只保证 <12 位；年份/时长缺失排最后；recentlyAdded 精度为秒。
- 游标 HMAC 密钥每个 store 实例随机；close/reopen 后旧游标失效（UI 会从第一页重新查）；无快照隔离。
- 编辑顺序会 `loadManualOrder` 全量取曲（3k 性能未验证）；拖拽手势与边界滚动未做自动化；Esc 依赖焦点在编辑子树（进入时自动聚焦）；失败注入（加载失败/定位失败/保存通用失败）UI 分支已实现但未自动验证。
- 播放/定位不绑定“当前队列上下文”；当前曲解析 400ms 轮询，可能短暂延迟；`ended` 保留当前曲。
- 当前测试库：S1-01 的 120 文件（4 段 Windows 系统录音派生）与 30 首假元数据库；**不是用户真实曲库**，UI 行为测试未使用 120 文件；真实 100+ 曲库日常使用留 S1-07。
- 旧 `library_page.dart` 保留仅作回归；未推送 GitHub，CI 未远端执行；新增 pinyin/unorm 许可归集留发布前。
- 仍未做：Windows release/安装包/签名、S1-04 输出设备、S1-05 歌单/412、S1-06 播放页/心形/＋号、S1-07 真实曲库验收。

## 下一步（S1-03）

1. 队列模型：手动/上下文队列、当前项、四模式（顺序/列表循环/单曲循环/随机 + 随机历史）、自然播放结束/手动切歌/首尾规则、不可用曲跳过与提示。
2. 按端持久化与重启恢复（必要时 schema v3 迁移）；将 All Songs 行点击改为真实队列上下文，替换当前单曲 `audioPlay`。
3. 基础播放页/底栏；保留 S1-02 的定位/跟随/改序测试并新增切模式不重排/不打断、30 分钟稳定、重启恢复测试。
