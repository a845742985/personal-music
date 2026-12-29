# v0.2 验收测试计划（PRD/qa/v02）

> 对应原型：PRD/index.html v0.2（开发构建）｜需求基线：[需求迭代 v1.0](../../需求迭代/v1.0/原始需求-v1.0.md)（PC 9 项 + App 6 项 = 15 项）
> 依据：[v0.2 实现契约](../../v0.2-实现契约.md)（状态/动作/DOM 钩子以契约为准）、[v0.2 交互设计说明](../../v0.2-交互设计说明.md)（体验/文案/状态以设计为准）
> 状态：**全量已跑通（2026-12-24，最终）** — 67 条用例，67 通过 / 0 失败 / 0 跳过，耗时 105.0 秒（`pnpm test:v02`）；逐用例结果见 `../evidence/v0.2/report.json`，截图见 `screenshots/`。原 2 条骨架用例已补成真实断言：`pc3-follow-suspend`、`pc9-upload-dir-old-tasks`；另新增 `app5-mixed-queue-save`（App 混源队列存歌单 skip=1/keep=6）。

## 1. 目标与范围

用 Edge + playwright-core 对 v0.2 原型做可重复的验收测试：

- 15 项需求每条至少一个可见入口 + 主流程用例，并覆盖契约/设计列出的关键失败、冲突、离线、只读、空态与恢复路径。
- 双端共享数据（歌单、标签、播放模式独立、所有歌曲/曲目）与 v0.1 不回归的关键流程（专辑、搜索、EQ、收藏、播放页）。
- 每条用例自动断言：无 console error、无未捕获异常（pageerror）、无资源加载失败、无原生 dialog；失败时自动截图并保存诊断。
- 产出：可重复运行的命令、逐用例报告（`v02/report.json`）、需求覆盖矩阵、关键界面截图与已知缺口。

不在本套件范围（生产验收项，原型只做状态模拟）：真实音频/设备枚举/网络更新/文件系统写入/分页与虚拟列表/断电恢复/移动端真机。

## 2. 运行方式与测试基座

```powershell
cd PRD/qa
pnpm install                 # 首次或有依赖变更时
pnpm test:v02                # 全量 v0.2 验收（headless）
pnpm test:v02 -- --headed    # 有界面调试
pnpm test:v02 -- --req=PC1   # 只跑某一需求标签
pnpm test:v02 -- --grep=output  # 按 id/标题关键字过滤
pnpm test:v02 -- --list      # 只列出用例
```

基座文件（均在 `PRD/qa/`）：

| 文件 | 作用 |
| --- | --- |
| `lib/proto.mjs` | Edge 启动、`PrototypeSession`、定位器、截图、诊断、CDP 可访问名称、`readState`（含 v0.2 状态）、`clickAction`、`setChecked`、`drag`、`dismissUpdateNotice` |
| `lib/assertions.mjs` | `expectVisible/Hidden/Attached/Text/Attribute/Count/AccessibleName/NoErrors`、`createReporter` |
| `lib/testkit.mjs` | 轻量串行 runner：每条用例重新 `open()`（内存状态归零）、自动关闭首次更新说明、失败截图、需求标签统计、JSON 报告 |
| `v02/run.mjs` | v0.2 入口：加载 `v02/cases/index.mjs`，解析 `--headed/--req/--grep/--list` |
| `v02/cases/*.mjs` | 按需求分组的用例；`testCase(id, title, options, run)` |
| `v02/screenshots/` | 用例截图（`<case-id>--<name>.png`；失败为 `<case-id>--FAILED.png`） |
| `v02/report.json` | 最近一次运行：环境、汇总、逐用例检查点/截图/诊断/错误 |
| `evidence/v0.1/` | v0.1 冒烟证据（22/22 通过、8 张截图、ARIA 快照、run.log）；不被 v0.2 运行覆盖 |

**用例默认规则**：每条用例以 `file://.../PRD/index.html?platform=<pc|app>&theme=dark` 全新加载（必要时 `keepNotice:true` 测试首次说明层）；runner 自动关闭 `#update-notice-root`，随后执行用例；结束自动 `expectNoErrors`。原型状态只在内存，重新加载即复位；不使用 localStorage 持久化。

**测试数据夹具**：34 首电脑曲目（a1–a8）、3 首手机本机曲目（l1–l3）、3 个歌单（p1 夜车歌单 / p2 周日早晨 / p3 整轨收藏，version=1）、默认队列 a1t1–a1t5、CUE 只读曲目 a8t*、缺文件曲目 a7t2、带歌词 a1t3/a5t1、音乐库根 `D:\Music`、默认上传目录 `D:\Music\Uploads`、4 个输出设备（spk-realtek/默认、hdmi-lg、bt-wh、usb-dac）。

## 3. 15 项需求覆盖矩阵（用例骨架）

> 状态：`骨架` = 用例已登记，等待 v0.2 实现落地后校准；`可运行` = 已按契约/实现校准并通过。运行报告中的 `summary.byRequirement` 为最终证据。

### PC 端

| 需求 | 用例 ID（计划） | 主流程 | 状态/边界/失败/恢复 |
| --- | --- | --- | --- |
| **PC1 输出设备** | `pc1-output-default`、`pc1-output-explicit`、`pc1-output-unavailable`、`pc1-output-fail-next`、`pc1-output-independent` | 设置/关于页输出控件显示“跟随系统默认”；打开 `pc-open-output` 弹层，选显式设备后 `state.pc.output.mode=explicit`、`PM.outputSummary()` 更新；“跟随系统默认”切回 | 显式设备掉线（`pc-output-toggle-device`）→ `unavailable` + “当前选择（不可用）” + 播放暂停；同端点回插只恢复绑定不自动播放；`#pc-output-fail-next` → 保留旧选择 + 内联错误；切 EQ 预设/模式不改变输出；App DOM 无设备入口 |
| **PC2 关于/更新** | `pc2-about-docs`、`pc2-about-version`、`pc2-update-scenarios`、`pc2-update-auto`、`notice-first-run` | 设置→关于；四条声明 `about-open-doc`（learning/disclaimer/privacy/licenses）打开全屏子页并可返回；版本“0.2（开发构建）”；`update-check` 手动检查，`#pc-update-scenario` 切换结果；自动检查开关 `update-toggle-auto` | 首次说明层可见（`#update-notice-root`），确认后 `noticeOpen=false` 且 autoCheck=true，Esc/暂不开启 → autoCheck=false；9 种更新状态（尚未检查/检查中/已是最新/发现新版 v0.3.0/当前较新/暂无发布/无资产/失败/限流）文案、`lastCheckedAt`、演示模拟徽标；外链不真实跳转；无“已开源/已发布/MIT/Apache”承诺 |
| **PC3 排序与当前曲** | `pc3-sort-fields`、`pc3-custom-order-edit`、`pc3-order-cancel-leave`、`pc3-locate-current`、`pc3-fixture-collator` | 所有歌曲工具条：`#pc-song-sort` + `pc-song-sort-dir` 切换字段/升降序；自定义默认；`编辑顺序` 进入 draft，上移/下移/置顶/置底；保存后才写 `manualOrder`；当前曲高亮 + 定位按钮 | 字段排序不改 `manualOrder`/队列；改序期间 `queue/index/progress/playing` 不变；取消/Esc 不改已保存顺序；有未保存草稿离开触发确认（`pc-order-leave/stay`）；搜索/筛选时禁改序；34 首列表 + 当前行 `data-current-row="pc"`；无当前曲/定位失败提示；“曲 2 在曲 10 前”排序夹具 |
| **PC4 所有歌曲** | `pc4-nav-order-entries`、`pc4-music-library-tab-routing`、`pc3-*` 共用 | 侧栏顺序 音乐库→所有歌曲（计数）→最近播放→收藏→歌单→设置；点击所有歌曲进入规范页，`#pc-all-songs-list`；音乐库→歌曲页签路由到同一规范页/状态；唯一 `aria-current=page` | 两入口标题/顺序/DOM/状态一致；不出现两个选中项；搜索、排序、当前曲、定位与 PC3 一致；不出现第二份歌曲列表 |
| **PC5 播放模式** | `pc5-play-mode-menu`、`pc5-play-mode-boundaries`、`pc5-repeat-one-auto`、`pc5-shuffle-no-repeat`、`pc5-play-mode-empty` | `pc-open-play-mode` 菜单四项（顺序/列表循环/单曲循环/随机），`pc-set-play-mode` 写入 `state.pc.player.playMode`，按钮 aria-haspopup 与名称含当前模式 | 切换不改变 queue/index/progress/playing；顺序：首端禁上一首/末端禁下一首且自动停；列表循环：首尾相接；单曲循环：自动重播、手动切歌按列表；随机：不改队列顺序、一轮不重复、退出后按队列顺序继续；无独立随机/循环按钮；空队列仍可切换；PC/App playMode 独立 |
| **PC6 歌词页心形/＋号** | `pc6-now-playing-fav-stable`、`pc6-now-playing-add-to-playlist`、`pc6-picker-create-playlist` | 打开沉浸播放页（有歌词曲目 a1t3）；点击心形：节点不替换、不重播入场动画、`aria-pressed` 与所有可见心形同步、焦点保留、歌词 scrollTop 不变；＋号 `pc-open-add-to-playlist` 打开单曲选择器，选歌单加入并关闭；新建歌单后自动含当前曲 | 无歌单时引导；搜索无结果；已包含歌单不可选；失败/重复添加不显示成功；不改变播放队列；无旧 `pc-add-queue-track` 语义；关闭回焦＋号；Toast aria-live |
| **PC7 队列存歌单** | `pc7-queue-save-order-disabled`、`pc7-queue-save-flow`、`pc7-queue-save-dedupe`、`pc7-queue-save-cancel-confirm` | 队列头部顺序：存为歌单→清空→关闭；`pc-queue-save-playlist` 打开 `playlist-form`（mode=create, source=queue），默认名“播放队列 YYYY-MM-DD HH:mm”，提交后新歌单按队列顺序、version=1，Toast 带“查看” | 空队列禁用存为歌单/清空；队列 1 首清空禁用；名称 1–60/描述 0–300 校验；取消/Esc/遮罩不创建；脏取消需确认（`playlist-form-stay/discard`）；重名默认名加（2）；连点只创建一次；随机模式仍按队列原顺序；失败保留输入；新歌单出现在 PC 侧栏与 App 我的 |
| **PC8 歌单编辑** | `pc8-edit-info`、`pc8-add-tracks`、`pc8-remove-single-undo`、`pc8-batch-remove-confirm`、`pc8-delete-confirm`、`pc8-conflict-failure` | 打开歌单 p2；编辑名称/描述（`pc-playlist-edit` → `playlist-form` mode=edit）；添加歌曲（`pc-playlist-add-open`，多选按勾选顺序，已添加置灰）；行内移除 + Undo；批量移除二次确认；菜单删除歌单二次确认；version 递增 | 只动歌单成员，不影响队列/播放/收藏/下载/曲目；移除当前播放曲目不停止播放；空歌单引导；缺文件保留并标注；取消确认不生效；412 冲突展示最新值并选择 reload/reapply；失败保留草稿；删除后侧栏消失且当前视图恢复；确认框初始焦点不落破坏按钮 |
| **PC9 上传目录** | `pc9-upload-dir-open`、`pc9-upload-dir-validation`、`pc9-upload-dir-confirm`、`pc9-upload-dir-warnings`、`pc9-upload-dir-old-tasks` | 设置→`pc-open-upload-dir` 弹层，输入 `#pc-upload-dir-input`，`pc-upload-dir-check` 校验，合法路径 `pc-upload-dir-confirm` 写 `state.pc.uploadDir`；媒体库根内复用不新增根；新目录加入 `extraLibraryRoots` | 空/非法/盘根/系统目录/`..`/非法字符 → 原因可见、不可确认；`#pc-upload-dir-fail-demo` → 不可写错误；OneDrive/UNC 警告与“仍要使用”；取消不改；在传任务保留旧 `destinationDir`，新任务用新目录；“打开文件夹”只弹演示提示；不出现真实文件系统调用 |

### App 端

| 需求 | 用例 ID（计划） | 主流程 | 状态/边界/失败/恢复 |
| --- | --- | --- | --- |
| **App1 关于/更新** | `app1-about-docs`、`app1-about-version`、`app1-update-scenarios`、`app1-update-auto` | 设置→关于；版本 `0.2（开发构建）` + Android；四条声明子页；更新卡 `update-check`、`#app-update-scenario`；返回关于/Esc 回触发行 | 与 PC 共享同一文案/状态模型；各端独立记录自动检查开关与提醒；离线可读；按钮/开关 ≥44px；无真实联网/跳转/假 APK；全部更新状态与 PC 一致 |
| **App2 所有曲目** | `app2-remote-view-and-list`、`app2-locate-current`、`app2-disconnected-empty`、`app2-follow-behavior` | 曲库→电脑曲库；分段“所有曲目 / 专辑”（`app-remote-view`，默认 tracks）；`#app-all-tracks-list`，当前行 `data-current-row="app"`；进入自动定位一次，`app-locate-current` 手动恢复；不新增第六页签 | 用户滚动/触控后暂停跟随；当前为本机/不在曲库时给出原因；未连接→不显示远程列表，显示未连接空态（连接/离线内容）；重连回原 `remoteView` 并重新定位；只读 PC 自定义顺序；不提供改序/拖拽 |
| **App3 标签在线编辑** | `app3-tag-edit-save-sync`、`app3-tag-save-fail-offline`、`app3-tag-conflict-reload-reapply`、`app3-tag-readonly-and-entry`、`app3-tag-unsaved-confirm` | 电脑曲库行“…”→`app-track-menu-edit`（`track-menu`）；编辑 `app-tag-title` 等字段；`app-tag-save` 保存：PC/App 同步、`metadataVersion` 恰好 +1、封面同次生效；成功后 Toast 与列表刷新 | 无改动禁保存；失败/离线/断线不升版且草稿保留；`app-tag-conflict-demo` → 412 面板列出最新值/我的改动，`app-tag-conflict-reload/reapply` 选择前不写入；CUE/CUE 分轨只读、无编辑入口或禁用并写明原因；本机曲/离线来源无入口；封面类型/超限错误；脏关闭 `app-tag-stay/discard`；保存后 id/歌单/收藏/队列/下载关系不变 |
| **App4 播放模式** | `app4-play-mode-menu`、`app4-play-mode-independent` | 全屏播放器底部“播放模式：<当前>”按钮 `app-open-play-mode` → 底部弹层四项 `app-set-play-mode`；`state.app.player.playMode` 更新；无独立随机/循环按钮 | 切换不改 queue/index/progress/playing；空/单曲队列说明；形状与 PC 一致但独立保存；弹层焦点陷阱、Esc/遮罩关闭回按钮、选项 ≥44px |
| **App5 队列存歌单** | `app5-queue-save-playlist`、`app5-queue-local-skip`、`app5-queue-all-local-offline` | 全屏播放器→队列弹层，顶部“存为歌单”在“清空队列”左侧；`app-queue-save-playlist` → 表单（source=queue，在线）；创建后 PC 侧栏与 App 我的同步；Toast 查看 | 离线禁用并说明；空队列禁用；含本机曲时显示“跳过 N 首，保存 M 首”，只存电脑曲；全本机 M=0 禁用；取消不建；失败保留；不静默上传本机曲；成功后队列/播放不变；同一时刻只有一个 `.app-overlay` |
| **App6 歌单编辑** | `app6-playlist-edit-add-remove`、`app6-playlist-delete-confirm`、`app6-playlist-offline-readonly`、`app6-playlist-conflict-failure` | 我的→歌单→详情；`app-playlist-edit` 改名称/描述；`app-playlist-add-open` 加歌（按勾选顺序、已添加置灰）；行尾 `…` 移除；`app-playlist-select-toggle` 批量移除并确认；`app-toggle-playlist-menu` → 删除并确认；版本递增 | 离线详情只读（无编辑/添加/选择/删除控件 + 只读说明）；不叠第二个弹层；删除只影响歌单；移除当前曲不停播；412 冲突用最新值/重试，不整表覆盖；失败保留草稿；校验同 PC；缺文件/未下载标注 |

### 需求外但必须覆盖的结构性场景

| 场景 | 用例 ID（计划） | 断言 |
| --- | --- | --- |
| 首次启动更新说明 | `notice-first-run`、`notice-esc-skips-auto` | 首次加载 `#update-notice-root` 可见，含原型阶段说明与“演示模拟”；确认后 `noticeOpen=false`；Esc 等同暂不开启（`autoCheckEnabled=false`）；用更新卡检查按钮可再次手动检查；重载后说明重新出现（内存状态） |
| 空队列基线 | `empty-queue-baseline` | 清空/移除到 0 首：`PM.currentTrack("pc")===null`、界面“未在播放”、播放/上一首/下一首禁用，存为歌单与清空禁用，模式菜单仍可切换并保存偏好，tick 不报错；App 同样 |
| 文案与诚实性 | `copy-privacy-honesty`、`source-static-checks` | 界面无“数据不经过云端/留在你的设备”旧句；v0.2 版本标签；演示徽标在两端常驻；关于页无“已开源/已发布/MIT/Apache”承诺；源码无 fetch/XHR/WebSocket/EventSource/sendBeacon/window.open/外部资源（静态 grep，脚本或人工记录） |
| 更新说明首屏不被遮挡 | 由 `notice-first-run` 覆盖 | 通知层的确认/暂不按钮可访问、焦点陷阱、不阻断关闭后的主界面操作 |
| 可访问性基线 | 各用例内断言 | 新按钮均有可访问名称；“正在播放”对话框 role=dialog；播放模式菜单方向键/Esc/回焦；歌单确认框初始焦点不落删除；App 触控目标≥44px；详见各用例 |

## 4. 实现契约与设计说明的已知差异（校准清单）

以下点在设计说明与冻结契约（及已落地的 core.js）之间口径不同，测试以**实现契约 + 实际实现**为准，并在验收报告中标注：

1. **命名**：设计建议 `state.pc.view="songs"`、`state.pc.audio`、`state.pc.libraryTab`、`state.pc.orderEdit`；冻结契约与 core.js 使用 `view="allTracks"`、`state.pc.output`、`state.pc.lastLibraryTab`/`tab`、`orderEditing/orderDraft`。用例按后者。
2. **演示控制入口**：设计描述顶栏“演示控制”工具条；契约把演示条件放进各弹层的 `.demo-details`（如 `#pc-output-fail-next`、`#app-tag-conflict-demo`、`#pc-upload-dir-fail-demo`）。用例按契约钩子。
3. **外部链接**：契约 §6 写 GitHub Releases 用 `<a href target=_blank rel=noopener>`；设计 §1.4 要求全部为 `<button>` 且只弹演示提示、不跳转。用例只断言“点击后页面不跳转/原型不发起真实请求 + 有演示提示或正确链接”，待实现落地确认口径。
4. **更新检查与自动检查时延**：设计/文案提到启动约 15 秒后自动检查；测试用演示场景切换与手动检查验证状态机，不等待真实 15s 计时，自动检查计时另作轻量断言（若实现提供可注入的时钟/状态钩子则补测）。
5. **PC 创建歌单入口**：契约未给侧栏“新建歌单”动作名；用户可见的创建路径至少有“队列→存为歌单”和“添加到歌单→新建歌单…”。若实现额外提供侧栏新建入口，再补用例；PC8 的“创建”由 PC7/PC6 覆盖。
6. **App 关于入口**：契约未列 App“关于”动作名；实现落地后按实际选择器校准 `app1-*` 用例（不假设 `app-open-about`）。

## 5. 关键用例执行细节（实现落地后校准）

### 5.1 通用流程

1. runner 启动 Edge（headless，1440x900），每个用例先 `open({platform, theme:"dark"})`。
2. 若 `state.update.noticeOpen` 或 `#update-notice-root` 可见且 `keepNotice` 不为 true：调用 `dismissUpdateNotice(app)`，记录其返回的按钮/动作/文案作为首次说明的顺带证据；失败即用例失败。
3. 用例内优先 `clickAction(action, data)`、`select`、`fill`、`setChecked`、`press` 驱动；避免直接改状态（进度快进等计时类例外，需在用例 note 中注明）。
4. 以 `readState()` 断言业务状态；以 `expectVisible/expectText/expectAttribute` 断言可见文案与可访问性；关键界面用 `ctx.shot(name)` 留档。
5. 结束时自动 `expectNoErrors`；失败自动截图 `<id>--FAILED.png` 并记录 console/pageerror/requestfailed 详情。

### 5.2 用例骨架文件规划

```text
v02/cases/
├── index.mjs            汇总导出 + 覆盖矩阵辅助
├── shared.mjs           跨用例辅助（openAbout、playFirstTrack、currentRow、seekNearEnd 等）
├── notice.mjs           notice-first-run / notice-esc-skips-auto / copy-privacy-honesty
├── pc-output.mjs        PC1
├── pc-about-update.mjs  PC2
├── pc-songs.mjs         PC3 + PC4（排序/改序/定位/双入口）
├── pc-play-mode.mjs     PC5
├── pc-now-playing.mjs   PC6
├── pc-queue-playlist.mjs PC7
├── pc-playlists.mjs     PC8
├── pc-upload-dir.mjs    PC9
├── app-about-update.mjs App1
├── app-all-tracks.mjs   App2
├── app-tags.mjs         App3
├── app-play-mode.mjs    App4
├── app-queue-playlist.mjs App5
├── app-playlists.mjs    App6
└── structural.mjs       空队列基线、文案与静态检查辅助
```

## 6. 通过标准与证据

- `pnpm test:v02` 退出码 0：`summary.failed === 0`；通过/跳过数量在报告中列明。全量验收时不应有“骨架”跳过项（注明为生产边界或经主会话同意的除外）。
- `v02/report.json` 含：环境（Edge/playwright-core/Node）、每条用例状态/耗时/检查点/截图、错误诊断；`summary.byRequirement` 可逐项核对 15 条需求。
- 每条需求至少留有 1 张关键界面截图；失败恢复类用例附状态证据（`checks` 中记录 JSON）。
- 主会话可运行同一命令复核；失败时按报告中的用例 ID、错误、`--FAILED.png` 与 console 详情定位，并回报主会话（不直接改产品文件）。
- v0.1 证据保留在 `evidence/v0.1/`，v0.2 全量通过前 task-2 不标记完成。

## 7. 风险与依赖

- **并行实现**：`main.js`/`pc-ui.js`/`app-ui.js` 仍在重写；用例中的选择器按契约编写，落地后需逐条校准（尤其 App 关于入口、表单/确认层内部文案、外部链接实现口径）。
- **计时相关**：播放器 tick 1s；单曲循环/顺序结束等自动行为用“把进度设到曲尾附近 + 等待 1–2s”的方式缩短用例，不等待整首时长。
- **动画/滚动**：截图默认禁用 CSS 动画；歌词滚动与定位断言用 `scrollTop` 与 `boundingBox` 客观值，不用像素截图比较。
- **原型诚实性静态检查**：源码 grep 由测试脚本或人工记录，结果写入验收报告；不通过自动化修改产品代码。
- **环境依赖**：Windows + 本机 Edge；playwright-core 1.66.1；报告中的 Edge 版本需与运行环境一致。
