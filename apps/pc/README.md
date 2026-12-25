# personal-music · Windows 桌面端（PC-first）

本目录是 Windows PC 端 Flutter 应用。所有者已决定 **App 测试延后、先完成 PC 端开发**。

**当前状态（2026-12-25 后续）**：
- **P0 音频探针通过（带限制）**：FRB 2.13 + 线程化 `AudioEngine` + 探针 UI；e2e 与 30 分钟长稳有证据。
- **S1-01 曲库扫描与身份完成（带素材/身份限制）**：主页面已从探针切换为音乐库；可添加文件夹、手动重扫、读取标签/封面、查看根与曲目、显示缺失；下一步 **S1-02 所有歌曲/搜索/分页/排序/定位**。P1/S1 整体未完成。

## 页面与功能

- `lib/main.dart`：启动 `RustLib.init()` 后打开 `LibraryPage`（音乐库）。
- `lib/library_page.dart`（S1-01 曲库）：添加音乐文件夹（原生目录选择）、重新扫描全部/单个 root、扫描摘要与历史、曲目列表（封面缩略图/标题/艺人/专辑/时长/缺失标记）、AppBar 进入音频探针。只手动扫描，无自动监听。
- `lib/audio_probe_page.dart`（S0-04 探针）：文件选择（MP3/FLAC/WAV）、设备、循环、加载并播放、暂停/继续、下一首、停止、进度 seek、状态/错误。仍是 S0-04 探针，不是最终播放器；播放队列尚未接入曲库（S1-03）。
- `lib/pc_metadata_reader.dart`：把 FRB `audioReadMetadata` 适配为 `pc_core` 的 `AudioMetadataReader`。
- Rust：`native/rust_core/src/metadata.rs`（lofty 0.26.0 标签/封面/属性）与 `src/engine.rs`（音频引擎）；`rust/src/api/metadata.rs`、`rust/src/api/audio.rs` 为 FRB 契约，`lib/src/rust/**` 为生成绑定。
- 曲库数据：`services/pc_core/lib/src/library/`（drift 2.31.0 schema + 扫描 + 封面缓存）；默认数据库 `%LOCALAPPDATA%\personal-music\library.sqlite`，封面 `covers/`；可用 `PM_PC_DATA_DIR` 覆盖数据目录（测试用）。DB 为单一写入 store，扫描在事务内。
- SQLite 原生库：`sqlite3_flutter_libs: 0.5.42`（0.6.0+eol 是空包，不能打包 DLL）在构建时用 CMake FetchContent 从 sqlite.org 拉取源码并生成 `sqlite3.dll` 到 runner 目录。**首次/clean 构建需网络且约 3 分钟**（本机实测 189.1 s；增量 23.8 s）。

## 构建（本机中文路径的必需入口）

```powershell
# 仓库根目录；自动建立 subst P: 并加载 scripts\env.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1
# 干净构建（删除 P: 内 build 缓存；会重新下载 SQLite 源码）：
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1 -Clean
# 运行：
.\apps\pc\build\windows\x64\runner\Debug\personal_music_pc.exe
```

- 工具链：Flutter 3.50.4 / Dart 3.14.4；VS Build Tools 2022（MSVC 14.44、CMake 3.31.6、Ninja 1.12.1）；Rust 1.101.0 MSVC；FRB 2.13.0。中文路径绕行见 [PC 工具链证据](../../docs/evidence/2026-12-25-pc-toolchain.md)。
- 产物包含 `personal_music_pc.exe`、`flutter_windows.dll`、`pm_bridge.dll`、`sqlite3.dll`、`file_selector_windows_plugin.dll` 等。当前仅 Debug 构建；无 Windows release/安装包/签名。

## 测试

```powershell
# apps/pc（经 subst P:；先 . .\scripts\env.ps1）
flutter analyze --no-pub                                   # No issues found
flutter test --no-pub                                     # 1 个纯格式单测

# 集成测试（Windows，真实 FRB/窗口；会构建 Debug app；先 . .\scripts\env.ps1）
flutter test integration_test -d windows --no-pub         # 共 6 项（audio 项会短暂发声）
# 环境变量：
#   PM_PC_DATA_DIR      : library_default_store_test 使用；设置后才运行（否则 skip）
#   PM_BIG_LIBRARY_ROOT : library_big_scan_test 使用；设置后才运行（否则 skip）
# 测试临时文件写到 apps/pc/build/pm-test-tmp（某些受限 shell 中 app 不能写系统 Temp）。
```

当前 6 个集成测试：`audio_bridge_smoke`（无音频）、`audio_probe`（播放/暂停/seek/下一首/停止）、`library_scan`（FRB 元数据+SQLite：标签/封面/稳定 ID/缺失恢复/root 规则/扫描历史）、`library_ui`（库页面 + 手动重扫 + 缺失显示）、`library_default_store`（默认持久 DB，需 `PM_PC_DATA_DIR`）、`library_big_scan`（120 文件真实录音派生库，需 `PM_BIG_LIBRARY_ROOT`）。

大库测试素材由开发期脚本生成（不提交、不分发，依赖本机 Windows Media + dev FFmpeg）：
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\gen-pc-test-library.ps1
# 输出 D:\toolchains\cache\pc-test-library\library（120 有效 + 1 损坏 + 无关文件）与 expected.csv
# 然后复制到工作区（app 测试进程只能写项目内）并运行：
# Copy-Item D:\toolchains\cache\pc-test-library\library apps\pc\build\pm-big-library -Recurse
# $env:PM_BIG_LIBRARY_ROOT='P:\apps\pc\build\pm-big-library'
```

## 已验证（2026-12-25 后续摘要）

- Rust：`cargo fmt --check`、`clippy -D warnings` 通过；`cargo test` **46 passed**（40 既有 + 6 metadata）。
- `services/pc_core`：`dart analyze` 0；`dart test` **117 passed**（S0 92 + S1-01 新增 25）。纯 Dart 测试需要 sqlite3 原生库：`PM_SQLITE3_DLL` 环境变量 / `D:\toolchains\cache\sqlite3\sqlite3.dll` / 系统路径；未配置时 package:sqlite3 走默认查找。
- Flutter：`analyze` 0；单元 1 passed；Windows 集成 **6 passed**（2m01s，不计先期冷构建）；最终 `scripts/pc-build.ps1` exit 0（23.8 s）。
- 120 文件大库：首扫 `added=120, errors=1, tracks=120, covers=80, uniqueIds=120`；重扫 `unchanged=120` 且 ID 全部不变；隐藏 1 个文件 → `missing=1, unchanged=119`，保留 ID/元数据；恢复 → `missing=0`，ID 不变。
- 原生 SQLite 打包：移除 PATH 中 D 缓存 SQLite 后，默认持久库 UI 冒烟仍通过（使用 runner 旁 `sqlite3.dll`，2,265,088 B）。
- 详细命令、日志/哈希和边界：[S1-01 曲库验证](../../docs/evidence/2026-12-25-pc-library-s1-01.md)；P0：[PC 音频探针验证](../../docs/evidence/2026-12-25-pc-audio-probe.md)。

## 限制 / 未验证

- 身份仅 `(root_id, relative_path)`，不是 Windows FileID；改名/移动/大小写改名会产生缺失+新曲（S2/S4 再增强）。
- 符号链接/junction 根未 realpath；无 NFC/封面 GC/WAL/跨进程锁；无进度回调；`rescanAll` 遇 fatal root 错误会中止后续 root。
- 无自动 watcher（按计划）；目录选择器/文件选择器对话框未做 UI 自动化（测试使用注入 store/测试路径）。
- 120 文件素材是 4 段 Windows 系统录音的派生文件（合成标签），**不是**用户真实商业曲库；真实 100+ 曲库日常使用未验收（S1-07）。WAV 批量素材 track 号未读出（专用夹具已覆盖）。
- 曲库尚未接入播放队列（S1-03）；无搜索/分页/排序/专辑页（S1-02）、歌单（S1-05）、播放页/收藏（S1-06）、输出设备产品化（S1-04）。
- drift 2.31/sqlite3 2.9.4/sqlite3_flutter_libs 0.5.42 为当前锁定版本；升级到 drift 2.36/sqlite3 3.x 需重新 codegen 与全量回归（本机 build_runner 需 `--force-jit`）。
- 未做 Windows release 构建、安装包、签名；未推送 GitHub，CI 未远端执行（工作流已更新 Linux/Windows SQLite 与 pc_core tests、打包 DLL 校验，但未验证运行）。

## 下一步

1. **S1-02**：`LibraryStore` 查询层（分页/搜索/排序/索引/自定义顺序/当前曲定位）与“所有歌曲”规范页 + 基本专辑入口。
2. S1-03：队列/四模式/按端持久化/重启恢复，并替换 P0 探针的临时队列与播放接入。
3. S1-04..S1-06：输出设备、歌单+412、播放页/心形/＋号。
4. S1-07：用真实 100+ 曲库日常使用 1 天、补证与更新估算。
