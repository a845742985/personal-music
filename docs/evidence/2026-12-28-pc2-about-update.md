# PC2 UI 接入证据（task-13：关于、声明、更新检查）

| 项 | 值 |
| --- | --- |
| 日期 | 2026-12-28（Asia/Shanghai；最终验证约 12:34） |
| 共享任务 | task-13「PC2 UI：关于页、更新检查、首次说明与四条法律声明」（S5-01 / PC2） |
| 执行角色 | `pc2-ui`（DSH 子代理，parent=lead） |
| 基线 | `HEAD` = `671c1d798fab1923dbddcabcf479383a658e7bf7`；工作区同时有 task-18（PC9-A pc_core）、task-20（PC9-B native/rust_core）、task-21（发布打包）等未提交改动；本任务未触碰这些目录 |
| 变更范围 | `apps/pc/**`（lib/test/integration_test/pubspec/README/assets）、新增 `scripts/sync-legal-assets.py` 与本证据；未改 `packages/pm_update`、`docs/release/**`、`pc_core`/`native`、开发计划/开发记录/根 README；未提交 git |
| 结论 | PC2 的 PC 端 UI 接入完成；`flutter analyze --no-pub` 0 issues、unit **30 passed**、新增 Windows 集成 `about_update_test` **10 passed**；受影响既有集成 `eq_settings` 4 / `output_device` 10 / `add_to_playlist` 4 / `favorites_recent` 11 全通过；全量集成（静态 86 项）留给 lead；未做真实 GitHub Release/真实网络验证与 App1 |

## 1. 实现摘要

- **A）版本/运行模式**：`apps/pc/lib/app_info.dart` 的 `AppInfo` 从 `--dart-define` 读取 `PM_VERSION`（默认 `0.4.0`）、`PM_BUILD`（默认 `dev`）、`PM_RELEASE_BUILD`（默认 `false`），`isDevBuild = !PM_RELEASE_BUILD`，固定平台标签 `Windows x64`、仓库 URL；`AppInfo.current` 供生产，测试可构造不同 version/build/releaseBuild。`UpdateController` 的版本/开发标记来自 `AppInfo.current`；`pubspec.yaml` 保持 `0.4.0+4`。README 写明发布构建必须传 `--dart-define=PM_VERSION=<tag 数字> --dart-define=PM_RELEASE_BUILD=true --dart-define=PM_BUILD=<build>`。
- **B）更新运行时**：
  - `lib/update/http_update_transport.dart`：`dart:io` 实现；只接受 `UpdatePolicy.apiUrl`（并再次核对 `https`/`api.github.com`/精确路径、无端口/查询/片段）；`followRedirects = false`（3xx 连同 Location 原样交给核心 → `failed/unexpectedHttpStatus`）；`User-Agent: personal-music/<version> (Windows x64)`、`Accept: application/vnd.github+json`；不设置 Authorization/Cookie（并防御性 `removeAll`）；`connectionTimeout` + 各阶段 `timeout` + `finally client.close(force: true)`；body 上限 1 MiB、UTF-8 严格解码；`HttpUpdateTransport.forLocalTest` 仅测试接缝（本地 loopback `HttpServer` 端点与 `HttpClient Function()`；非 loopback 端点会被拒绝），生产默认构造固定 URL。
  - `lib/update/file_update_prefs_store.dart`：`<数据目录>/update_state.json`；`defaultPcDataDirectory()` 抽到 `lib/pc_data_directory.dart`，与 `HomeShell` 共用（`PM_PC_DATA_DIR` 优先，否则 `%LOCALAPPDATA%\personal-music`）；load 缺失/空/损坏/非对象 JSON → `null`；save 先写唯一 temp（flush）再 rename 覆盖；失败清理 temp 后抛给核心（核心吞掉）。
  - `lib/main.dart`：`RustLib.init()` 后 `UpdateController.open(...)`（只恢复 prefs，不联网），再 `runApp(PersonalMusicPcApp(updateController: ...))`；controller 初始化失败 → `null`（关于卡显示未启用，播放/曲库不受影响）；`PersonalMusicPcApp` 改为 StatefulWidget 并在 `dispose()` 释放 controller；`HomeShell` 不 dispose 注入的 controller。
- **C）首次说明与自动检查（HomeShell）**：`HomeShell` 新增可选 `updateController`（默认 null）、`appInfo`、`openExternalUrl`、`updateClock`。首启（controller!=null、非开发构建、`disclosureSeen==false`）在任何自动请求前弹出一次性 `UpdateDisclosureDialog`：默认勾选“启动后自动检查更新”；确认按勾选 `markDisclosureSeen(autoCheckEnabled: …)`；取消勾选/“仅手动检查”/关闭/Esc 传 `false`；说明确认前不调用 `scheduleStartupAutoCheck`/`maybeAutoCheck`。确认开启后 `scheduleStartupAutoCheck()` 并按 README 补 `maybeAutoCheck()`（<15 s 时为 `tooEarly` 无副作用，已过 15 s 时由核心门禁立即检查一次）。已确认且 `autoCheckEnabled && !isDevBuild` 时启动只调度一次；关闭自动后不调度；开发构建不弹说明、不调度、不提醒。文本覆盖约 15 秒后一次、至少 24 小时、HTTPS 访问 GitHub Releases API、发送应用名/版本/平台/User-Agent/IP、不发送曲库/账号/设备 ID/Token/Cookie。
- **D）提醒**：`HomeShell` 监听 controller；只有在观察到 `checking` 从 true→false（检查完成）后才调用 `consumeNotice()`（避免 checking 期间消费旧 notice）；返回非空时：若当前在设置页则静默消费（更新卡内联显示，不重复提示），否则显示每版本一次、可关闭（`showCloseIcon`）、不 requestFocus、8 秒的 SnackBar“发现新版本 vX”+“查看”。点击“查看”进入设置并传 `scrollToAbout`，`SettingsPage` 用 `GlobalKey`+`Scrollable.ensureVisible` 立即滚动到关于区。自动失败不弹提示，卡片读取 `lastAutoCheckFailed/lastCheckedAt` 显示“上次自动检查未成功”和上次检查时间。`lastNotifiedVersion` 由核心持久化，重复检查/重启同版本不重复提示。
- **E）关于页（设置 → 关于分组，不新建一级导航）**：
  - 应用卡：名称 `personal-music`、版本 `vX`（开发构建时标“开发构建”）、构建/平台、固定仓库链接按钮（仅点击时经注入 opener 打开固定仓库 URL）。
  - 更新卡（`ListenableBuilder` 局部刷新；因 `UpdateController` 仅提供 add/removeListener，用私有 `_UpdateControllerListenable` 桥接 `Listenable`）：自动检查 Switch（`MergeSemantics`+Semantics，Switch 提供 toggled；调用 `setAutoCheckEnabled` 持久化；开发构建禁用）、上次检查时间、状态/说明、手动“检查更新”按钮（检查中禁用并显示“检查中…”，30 s 冷却内禁用并显示“请稍候 N 秒”；冷却被核心跳过时显示“请稍候 N 秒”）、自动失败“上次自动检查未成功”、限流暂停时间（Retry-After/x-ratelimit-reset 计算出的 `rateLimitedUntil` 本地时间，并注明手动冷却后仍可重试）。状态覆盖：尚未检查、自动检查已关闭（仍可手动）、检查中、已是最新版本、发现新版本 vX（版本号+纯文本 Release 说明+“前往 GitHub 下载”）、当前版本较新、暂无正式发布、本平台暂无安装包、上次检查失败（按 reason 的中文说明+“打开 Releases”）、被 GitHub 限流（+“打开 Releases”）；开发构建显示“开发构建”；未注入 controller 显示“更新检查未启用”。不渲染远程 HTML/Markdown、不跟随说明中的链接、不自动下载/安装；下载/打开 Releases 只打开 `UpdatePolicy.releasesPageUrl`。
  - 声明入口：设置→关于内的“声明与许可”四条（学习声明/免责声明/隐私说明/开源许可与第三方声明），全部离线。
  - `lib/update/external_opener.dart`：`ExternalUrlOpener` typedef；固定白名单仅 `AppInfo.repositoryUrl` 与 `UpdatePolicy.releasesPageUrl`（scheme=https、无端口/userinfo/query/fragment、精确字符串）；默认 Windows `Process.start('rundll32.exe', ['url.dll,FileProtocolHandler', url])`；测试注入记录器；只有点击时调用；失败时在界面提示“无法打开系统浏览器”。
- **E2）离线声明子页**：
  - `apps/pc/assets/legal/` 新增 `learning.md`、`disclaimer.md`、`privacy.md`、`licenses.md`、`THIRD_PARTY_NOTICES.md`，由新脚本 `scripts/sync-legal-assets.py` 从 `docs/release/` 逐字节复制（stdlib Python；`--check` 校验文件漂移与 pubspec assets 条目；本机用 DSH 内置 Python 运行）；`pubspec.yaml` 的 `flutter.assets` 增加五项。
  - `lib/about/legal_documents.dart`：全屏 `LegalDocumentPage`，`rootBundle.loadString` 读取内置副本；`SelectionArea`+`SingleChildScrollView` 长文可滚动；顶部关闭按钮、Esc（`CallbackShortcuts`）与系统返回均可关闭；打开时聚焦关闭按钮，关闭后由调用方（`AboutSection._openLegal`）把焦点还给触发按钮（`FocusNode` 逐条）；加载失败显示离线错误文案。许可页额外提供“查看完整第三方组件声明（THIRD_PARTY_NOTICES.md）”按钮进入完整声明页，关闭后焦点回到该按钮。
- **F）测试**：新增 `apps/pc/test/{app_info_test.dart,update_transport_test.dart,update_prefs_store_test.dart}`、`apps/pc/integration_test/about_update_test.dart` 与 `integration_test/support/update_support.dart`（FakeUpdateClock/FakeUpdateDelayer/FakeUpdatePrefsStore/FakeUpdateTransport）。所有测试不访问外网、不打开浏览器、不触碰真实曲库（真实 SQLite + 既有静音 WAV 夹具）。
- **G）文档**：更新 `apps/pc/README.md`（关于/更新/法律资源同步/版本注入/测试计数/限制）与本证据。

## 2. 验证命令与真实结果

环境：Windows；按约定 `powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; ..."`；Flutter 3.50.4 / Dart 3.14.4；集成测试从 `P:\apps\pc`（subst）运行，`PM_CARGOKIT_TARGET_DIR=D:\pc-cargokit` 由 env.ps1 设置。

```powershell
# 单元测试 / 静态检查（仓库根）
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location apps\pc; dart format --output=none --set-exit-if-changed lib test integration_test; flutter analyze --no-pub; flutter test --no-pub"

# 新增集成（需从 P: 运行）
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter test integration_test\about_update_test.dart -d windows --no-pub"

# 受影响既有集成
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter test integration_test\eq_settings_test.dart -d windows --no-pub"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter test integration_test\output_device_test.dart -d windows --no-pub"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter test integration_test\add_to_playlist_test.dart -d windows --no-pub"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter test integration_test\favorites_recent_test.dart -d windows --no-pub"

# 法律资产漂移门禁（DSH 内置 Python；系统未安装 Python）
& 'C:\Users\84574\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' scripts\sync-legal-assets.py --check
```

| 命令 | 实际结果 | 退出码 |
| --- | --- | ---: |
| `dart format --output=none --set-exit-if-changed lib test integration_test` | `Formatted 83 files (0 changed) in 0.64 seconds.`（另一次 0.63 s） | 0 |
| `flutter analyze --no-pub` | `Analyzing pc... No issues found! (ran in 2.8s)` | 0 |
| `flutter test --no-pub` | `00:05 +30: All tests passed!`（format 1 + output_device 4 + playlist_helpers 4 + favorites_controller 4 + add_to_playlist_helpers 2 + eq_prefs 2 + 新增 app_info 2 + update_transport 6 + update_prefs_store 5） | 0 |
| `flutter test integration_test\about_update_test.dart -d windows --no-pub` | 构建 17.1 s（首次通过时 20.0 s；最终 UI 增加更新卡当前版本行后复跑）；`00:15 +10: All tests passed!` | 0 |
| `flutter test integration_test\eq_settings_test.dart -d windows --no-pub` | 单独运行：构建 16.7 s、8 s、+4；最终与 output_device 同一命令复跑：构建 16.8 s、+4（4 passed） | 0 |
| `flutter test integration_test\output_device_test.dart -d windows --no-pub` | 单独运行：构建 16.5 s、15 s、+10；最终复跑（与 eq_settings 同一命令）：构建 20.6 s、约 16 s、+10（10 passed） | 0 |
| `flutter test integration_test\add_to_playlist_test.dart -d windows --no-pub` | 构建 16.7 s；`00:09 +4: All tests passed!` | 0 |
| `flutter test integration_test\favorites_recent_test.dart -d windows --no-pub` | 构建 16.2 s；`00:10 +11: All tests passed!` | 0 |
| `python.exe scripts\sync-legal-assets.py --check` | `legal assets in sync: 5 files + pubspec entries`（同步运行输出：`legal assets synced: 5 file(s) copied`） | 0 |

测试计数口径：
- 单元（`apps/pc/test`）**30** = 既有 17 + 新增 13（`app_info_test` 2、`update_transport_test` 6、`update_prefs_store_test` 5）。
- 新增集成 `about_update_test` **10** 项全部可运行、全部通过。
- 既有集成静态总数（README 口径）76 → 加 PC2 10 后 **86**（84 可运行 + 2 opt-in 默认跳过；未设置 `PM_FFMPEG_SIDECAR` 口径 83 passed + 3 skipped；设置后 84 passed + 2 skipped）。**全量 86 项未由本任务重跑**，由 lead 统一执行。
- 本任务实跑受影响的既有集成：`eq_settings_test` 4、`output_device_test` 10、`add_to_playlist_test` 4、`favorites_recent_test` 11，均全通过；未把任何 skip 计为通过。

### 构建/时序过程中的插曲（如实记录）

- 最初几次尝试构建集成测试时，因并行任务正在写入 `services/pc_core/lib/src/upload/*`、`library/app_database.dart`、`library/library_store.dart` 与 `native/rust_core/src/{upload_probe,fs_ops}.rs`，`flutter assemble` 报 pc_core 编译错误（如 `LibraryTrack` 未定义、`UploadTaskRow` 未定义、`uploadSettings` getter 未定义）及一次 `file not found for module upload_probe`；这些不是本任务改动，等待 lead 确认 pc_core/native 恢复编译后复跑。最终所有上述结果均为恢复后的成功运行。
- `about_update_test` 首次成功构建后 10 项中 8 项通过、2 项失败，均为**新测试自身**问题并已修正后复跑：1) 说明文本实际为“不会发送曲库…”，测试断言写成“不发送曲库”，已对齐；2) 更新 SnackBar 的“查看”在入场动画期间点击会命中其下方 PlayerBar 音量滑块（浮动 SnackBar 的时序/命中问题），已改为应用内一致的默认 SnackBar 行为（仍 `showCloseIcon`、不 requestFocus、每版本一次）并在测试中等待入场动画后点击，复跑 10 项全过。

## 3. 首次说明、自动检查与提醒的实测行为

- **首启说明先于任何自动请求**（`about_update_test` 1–3）：controller 使用固定假时钟 + 可控 `FakeUpdateDelayer`；说明出现时 `transport.calls == 0`、`delayer.requested.isEmpty`；默认 checkbox 为 true；Esc 关闭后 `disclosureSeen=true`、`autoCheckEnabled=false`、无调度（`delayer.requested.isEmpty`，因此 15 s 延迟永远不会触发）、等待 350 ms 后仍 0 请求；取消勾选后主按钮文案变为“确认（仅手动检查）”，确认后同样不调度；保持默认勾选并确认后 `delayer.pendingCount==1`、请求时长等于 `startupDelay`(15 s)，`delayer.completeNext()` 后恰一次请求（URL 为固定 `UpdatePolicy.apiUrl`、timeout 为 `requestTimeout` 8 s），继续等待仍 calls==1。说明中出现约 15 秒、24 小时、GitHub Releases API、User-Agent、IP、不会发送曲库/账号/设备 ID/Token/Cookie 等文本。
- **已确认持久化后启动调度**（`about_update_test` 4、7、8）：`markDisclosureSeen(autoCheckEnabled: true)` + flush 后重建/启动，HomeShell 在首帧后 `scheduleStartupAutoCheck()`；自动检查失败（500，核心最多重试一次）时无 SnackBar；自动开关在设置页关闭后 `setAutoCheckEnabled(false)` 持久化，pending 的 15 s 延迟放行也只返回 disabled、0 请求；重建 controller 后 `disclosureSeen=true`、`autoCheckEnabled=false`，启动不调度。
- **开发构建**（`about_update_test` 9）：`isDevBuild=true`、`AppInfo` 为开发构建时挂载 HomeShell，不出现说明弹窗；等待后 `delayer.requested` 为空、`transport.calls==0`；关于卡显示“开发构建”徽标与状态“开发构建”，自动开关禁用；点击手动检查仍会发请求并内联显示“发现新版本 v1.2.3”+下载按钮，但 `lastNotifiedVersion==null`、`noticePending==false`、无 SnackBar、`lastAutoCheckAt==null`。
- **每版本一次提醒**（`about_update_test` 4）：自动检查返回 `v1.2.3`（Windows 精确资产名）后，在非设置页出现带关闭图标的 SnackBar“发现新版本 v1.2.3”+“查看”；自动检查期间不请求焦点（UI 未调用 requestFocus；SnackBar 本身无焦点请求逻辑）；点“查看”进入设置并滚动到关于区，更新卡内联显示“发现新版本 v1.2.3”、Release 标题/说明纯文本（`<b>纯文本</b>` 与 `https://example.invalid/x` 按文本显示）、下载按钮。点击下载只调用 opener 固定 `UpdatePolicy.releasesPageUrl`；点击仓库只调用固定 `AppInfo.repositoryUrl`；Release JSON 中的 example.invalid URL 从未打开。重复手动检查同一版本、离开设置后在后台再次检查、flush 后重建 controller 并推进 25 小时重启自动检查，均不再出现 SnackBar 且 `noticePending==false`。
- **自动失败**（`about_update_test` 7）：delayer 放行后 transport 返回两次 500（一次重试），无 SnackBar；关于卡显示“上次自动检查未成功”、`上次检查：…`（非“尚未检查”）、“上次检查失败”、原因含 5xx、以及“打开 Releases”。

## 4. 手动检查状态矩阵（`about_update_test` 5–6）

设置页关闭自动检查后逐项注入响应并点击“检查更新”（每次推进假时钟 31 s 并重进设置以重置本地冷却显示；核心冷却仍按假时钟推进）：

| 场景 | 注入响应 | 更新卡可见结果（测试断言） | 额外按钮/提示 |
| --- | --- | --- | --- |
| 已是最新 | 200，tag v1.0.0（本地 1.0.0） | “已是最新版本” | 无下载/无打开 Releases |
| 发现新版 | 200，tag v1.2.3，Windows 资产，说明含 HTML/URL 文本 | “发现新版本 v1.2.3”、纯文本说明、`update-notice-*` 不出现（设置页内静默消费） | “前往 GitHub 下载”（测试 4 验证只开固定 Releases URL）；`lastNotifiedVersion=1.2.3`、`noticePending=false` |
| 当前较新 | 200，tag v0.9.0 | “当前版本较新” | 无下载 |
| 无 Release | 404 | “暂无正式发布” | “打开 Releases” |
| 无本平台资产 | 200，tag v1.2.3，资产名却是 1.2.4 | “本平台暂无安装包”、详情含 v1.2.3 | “打开 Releases” |
| 上次检查失败 | 500（核心重试一次，calls +2） | “上次检查失败”、详情含 5xx、无 SnackBar、`lastAutoCheckFailed` 仍 false | “打开 Releases” |
| 被限流 429 | 429 + `Retry-After: 90` | “被 GitHub 限流”、详情含“Retry-After”“自动检查已暂停”、无 SnackBar、`rateLimitedActive=true` | “打开 Releases”；推进 31 s 后限流暂停仍生效，手动按钮可用，点击发送请求并成功恢复“已是最新版本” |
| 被限流 403 | 403 + `Retry-After: 120` | “被 GitHub 限流”；推进 31 s 后手动再次请求成功恢复“已是最新版本” | “打开 Releases”；验证限流只暂停自动、手动按 30 s 冷却仍可用 |

检查中/冷却（`about_update_test` 6）：用 Completer 挂起 transport，tap 后 `checking==true`，按钮 `onPressed==null` 且文案“检查中…”；响应完成后按钮因本地 30 s 冷却禁用并显示“请稍候 N 秒”；离开并重进设置（本地冷却显示重置）后点击，核心返回 `cooldown` 跳过：不发请求、显示“请稍候 N 秒”、按钮禁用、状态仍为“已是最新版本”；将假时钟推进 31 s 并让 1 s UI 定时器 tick 后按钮恢复，再点击请求成功（calls 2）。

## 5. 声明/许可离线与焦点（`about_update_test` 10）

- 不传 controller 挂载 HomeShell：无首启说明弹窗、无网络/opener 调用；设置→关于显示 `personal-music`、`v1.0.0`、`Windows x64`，更新卡显示“更新检查未启用”，不显示自动开关/检查按钮/下载按钮。
- 依次打开四条文档并校验标题与关键段：学习声明（学习、自用和技术实践、MIT）、免责声明（按“现状”提供、听力）、隐私说明（GitHub Releases API、不发送）、开源许可与第三方声明（MIT License、FFmpeg）；每页内容来自 `assets/legal/*.md`，加载后 `legal-content-*` 文本非空。
- 许可页内点击“查看完整第三方组件声明（THIRD_PARTY_NOTICES.md）”打开完整离线副本（内容含 `THIRD_PARTY_NOTICES`、`Dart 组件`、`Rust`），Esc 关闭后焦点回到该按钮；返回许可页后再用关闭按钮返回，焦点回到“开源许可与第三方声明”触发行。学习声明/隐私说明用 Esc 关闭、免责声明/许可用关闭按钮关闭，`focusNode.hasFocus` 均验证回到对应触发行。
- 打开文档全程 `opened` 记录器为空（不触发浏览器）；最后点击“源代码仓库（GitHub）”仅记录 `https://github.com/a845742985/personal-music`。

## 6. 单元测试覆盖（13 项新增）

`update_transport_test.dart`（6，本地 `HttpServer` on loopback，不访问外网）：
- 302 原样返回（body、Location 保留），随后 80 ms 内 `/redirected` 请求计数为 0；
- GET 请求路径为固定 `/repos/a845742985/personal-music/releases/latest`，`user-agent` 为 `personal-music/9.9.9 (Windows x64)`、`accept` 为 `application/vnd.github+json`，无 `authorization`/`cookie`；UTF-8 body 与 `retry-after`/`x-ratelimit-reset` 响应头保留；
- 非 `UpdatePolicy.apiUrl`（http、其他 host、其他 path；生产构造传 http/其他仓库）→ `StateError` 且本地服务器请求计数 0；
- 响应头挂起时按传入 250 ms 超时抛 `TimeoutException`（实际 200–3000 ms）；响应体发送一半后挂起同样超时；
- body 超过 `maxBodyBytes`（测试 64）抛 `FormatException`。

`update_prefs_store_test.dart`（5）：缺失→null；save/load 字符串 roundtrip；损坏 JSON/空/空白/数组→null，合法对象→原样；连续覆盖保存后只剩目标文件（无 tmp 残留）且内容为最新；目标父路径是文件时 save 抛 `FileSystemException`（核心会吞）且 load 返回 null。

`app_info_test.dart`（2）：dev/release `isDevBuild`、`versionLabel`、`build`、`userAgent`；opener 白名单仅接受仓库与 Releases 两个固定 HTTPS URL，拒绝 API URL、releases tag 子路径、带 query、http、其他 host。

## 7. live 网络探测与核心缺陷

- **未做 live 网络探测**：按任务约束不访问真实 GitHub/发布资产，全部更新响应用假 transport；仓库当前没有可用于 `releases/latest` 的真实正式 Release，S5-04 再以发布后 24 小时观察验证真实 latest 与真实 120 s 限流/代理/超时。本报告不把本地 HttpServer 验证说成真实网络验证。
- **`packages/pm_update` 未修改，无新增核心缺陷发现**。接入中按 README task-14 行为使用：`UpdateDelayer` 返回可取消 `UpdateDelay`（测试 fake 实现新接口）；限流只暂停自动、手动仅 30 s 冷却并在冷却后可请求；`dispose()` 取消 15 s 定时并丢弃在途结果（由 controller 持有者调用）；`consumeNotice()` 只在 checking→false 后调用；transport 关闭重定向并只请求固定 HTTPS URL；开发构建不自动/不提醒但可手动；首次说明门禁在任何自动请求前。U-07（`lastCheckedAt` 是最近任意检查完成时间、`lastAutoCheckFailed` 不被手动检查清除）与 U-09（检查完成立即 consumeNotice）在 UI 层按文档语义处理并在测试中验证。

## 8. 限制 / 未验证（如实记录）

- 未做真实 GitHub API/真实 Release/真实网络、真实 403/429 响应头、系统代理、TLS、系统时钟回拨的真实环境验证；transport 的 302/headers/timeout/body cap 只由本地 HttpServer 单测覆盖。
- 未做真实点击默认浏览器验证（`rundll32.exe url.dll,FileProtocolHandler` 默认 opener 仅代码审阅；测试全部注入记录器，不打开浏览器）。
- `THIRD_PARTY_NOTICES.md`（约 200 KB）在声明页以整文件纯文本一次加载显示，未做 Markdown 排版、目录、搜索或分段懒加载；法律/隐私/许可文本仍由 S5-02 生成，待所有者审核并与最终发布物对齐；`docs/release/**` 源文档中的阶段性措辞（如“待 S5-01 接入”）未改（不在本任务范围）。
- 未实现应用内下载/安装/哈希校验/签名；不渲染远程 HTML；不请求焦点；App1（Android）未做，PC2 验收中的 App 对应项未验证。
- 手动 30 s 冷却只在核心内存（重启清零，符合 `pm_update` 决策）；UI 本地冷却显示在离开/重进设置后重置，由核心冷却兜底（测试已覆盖 skip 提示）。U-07 的“上次自动检查未成功”与“上次检查时间”沿用核心字段：手动成功不清 `lastAutoCheckFailed`，`lastCheckedAt` 为最近任意检查完成时间。
- 自动失败在设置页外不弹 Toast；关闭自动检查的开关在开发构建中禁用；开发构建不写 `disclosureSeen`（之后切换到发布构建仍会首启说明）。未做读屏全量审计、窄窗口响应式走查（沿用既有 1400×900 测试视口）。
- 全量集成（静态 86 项，含 soak/真实默认切换等 opt-in 用例）未由本任务运行，由 lead 统一执行；本报告只列实际运行的 30 unit + 10 about_update + 29 项受影响既有集成（4+10+4+11）。

## 9. 变更文件清单

- 修改：`apps/pc/lib/main.dart`、`apps/pc/lib/home_shell.dart`、`apps/pc/lib/settings_page.dart`、`apps/pc/pubspec.yaml`、`apps/pc/pubspec.lock`、`apps/pc/README.md`。
- 新增：`apps/pc/lib/app_info.dart`、`apps/pc/lib/pc_data_directory.dart`、`apps/pc/lib/update/{http_update_transport,file_update_prefs_store,external_opener}.dart`、`apps/pc/lib/about/{about_section,legal_documents,update_disclosure_dialog}.dart`、`apps/pc/assets/legal/{learning,disclaimer,privacy,licenses}.md`、`apps/pc/assets/legal/THIRD_PARTY_NOTICES.md`、`apps/pc/test/{app_info_test,update_transport_test,update_prefs_store_test}.dart`、`apps/pc/integration_test/about_update_test.dart`、`apps/pc/integration_test/support/update_support.dart`、`scripts/sync-legal-assets.py`、`docs/evidence/2026-12-28-pc2-about-update.md`。
- 未修改：`packages/pm_update/**`、`docs/release/**`、`services/pc_core/**`、`native/**`、`.github/**`、开发计划/开发记录/根 README；未提交 git；未触碰真实曲库/真实发布资产；测试临时目录仅使用 `P:\apps\pc\build\pm-test-tmp` 既有夹具与单元测试的 `apps/pc/build/pm-test-tmp`。

## 10. 复现

```powershell
cd E:\AI内容\GitHub项目\personal-music
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location apps\pc; flutter analyze --no-pub; flutter test --no-pub"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter test integration_test\about_update_test.dart -d windows --no-pub"
& 'C:\Users\84574\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' scripts\sync-legal-assets.py --check
```

期望：`No issues found!`、`+30: All tests passed!`、`+10: All tests passed!`、`legal assets in sync: 5 files + pubspec entries`（均退出码 0）。
