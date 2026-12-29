# personal-music 原型 v0.2 独立技术 / 可访问性审查报告

- **审查角色**：独立技术/质量审查员（未参与 v0.2 实现，未修改任何产品文件）
- **审查时间**：2026-12-24 12:01–12:16（Asia/Shanghai）
- **审查对象**：`PRD/index.html` + `PRD/assets/*`。审查快照：`main.js` 12:04:14、`pc-ui.js` 11:59:07、`app-ui.js` 11:53:53、`v02-pc.css` 12:00:32、`index.html` 11:18:11（README 12:14:30 已更新为 v0.2）
- **环境**：Microsoft Edge 159.0.4402.55 + playwright-core 1.66.1 + Node v24.15.0，headless；`file://` 直接加载原型
- **覆盖面**：PC/App × 深/浅 × 6 视口（1440×900、1280×800、1024×768、900×800、760×900、390×844）+ 主流程/边界状态/弹层
- **证据**：本报告 + `PRD/qa/review-tech/` 15 张截图 + 同期 QA 全量报告（`PRD/qa/v02/report.json`，12:14:17 完成：66 用例 / 64 通过 / 0 失败 / 2 跳过，交叉佐证）
- **原始明细**：审查会话临时目录 `%TEMP%\pm-tech-review\*.json`（未入仓库）；写权限仅本报告与 `review-tech/` 截图

## 1. 最终判定

**通过**：无未关闭 P0/P1/P2，满足放行门槛。P3 共 3 项（1 项低影响真实可访问性缺口、1 项测试基座/覆盖缺口、1 项可选文案建议），均不阻塞 v0.2 冻结。

## 2. 技术边界（原型诚实性）

| 检查 | 结果 | 证据 |
| --- | --- | --- |
| 网络/存储副作用原语 | 通过 | grep `PRD/index.html` 与 `PRD/assets/*.js`：`fetch`/`XMLHttpRequest`/`WebSocket`/`EventSource`/`sendBeacon`/`window.open`/`localStorage`/`sessionStorage`/`indexedDB`/`document.cookie` 均为 0；CSS 无 `url()`/`@import`/外链字体；无 `<audio>`/`<video>` |
| 运行时请求 | 通过 | 所有 Edge 会话仅请求 `file:///.../PRD/index.html?...` + 6 个本地 CSS + 5 个本地 JS（共 12 个文件）；0 非 file 请求、0 requestFailure、0 console error、0 pageerror、0 原生 dialog |
| 用户主动外链 | 通过 | 仅静态 `<a href="https://github.com/a845742985/personal-music..." target="_blank" rel="noopener noreferrer">`（PC/App 仓库、Releases、下载说明）；无 `window.open`、无自动跳转；更新“前往 GitHub 下载/打开 Releases”同为静态链接 |
| 文件选择/写入 | 通过 | `main.js:3302/3641` 仅隐藏 `input[type=file]` 的 `.click()`，用于封面本地预览（FileReader→dataURL 存内存）；无 `showOpenFilePicker`/`showSaveFilePicker`/`showDirectoryPicker`/写文件/下载触发 API；`PM.cover` 的 dataURL 不计网络 |
| 关于/许可/更新 | 通过 | 关于页“当前为交互原型 v0.2，不是可下载的正式版本；仓库尚未附 LICENSE，也没有 Release”；许可子页“项目许可证待确定…在此之前不宣称项目已开源”；更新默认 `status=not_checked`、`lastCheckedAt=null`，结果仅由演示 select 驱动；MIT/Apache 仅作“待确定”候选出现（见 P3-03） |
| 演示标识 | 通过 | PC 顶栏“演示”+“演示数据 · 不播放真实音频”；390×844 下 `.proto-demo-badge` 可见（34×20，x=151）、`.proto-note` 隐藏但徽标常驻；预览请求 `?platform=app&theme=light` 截图可查 |

## 3. 状态机与边界验证

| 场景 | 结果 | 关键实测证据 |
| --- | --- | --- |
| 首次启动说明 | 通过 | `#update-notice` 为 `role=dialog aria-modal=true aria-labelledby=update-notice-title`，初始焦点 `update-notice-allow`；`.proto-bar`/`#product-stage` 均 `inert=true`；10 次 Tab 在 [auto, manual, allow] 内循环；Esc 关闭且 `autoCheckEnabled=false`、inert 解除；确认后 `noticeOpen=false`、`autoCheckEnabled=true`、`status=not_checked` |
| PC 播放模式菜单 | 通过 | 入口 `aria-haspopup=dialog`，`#pc-modal-root [role=dialog]` 含 4 个原生 radio（`aria-checked` 与选中一致，当前项带“当前”徽标），初始焦点在选中 radio；8 次 Tab 均留在弹层；Esc 关闭回焦 `pc-open-play-mode`；在选中 radio 上按 ArrowDown → `repeatAll`、弹层关闭、回焦触发按钮；切换前后 queue/index/current/playing 不变 |
| 四选一规则 | 通过 | 顺序：首端上一首禁用、末端下一首禁用、末曲播完 `playing=false` 停在 index=3/a6t4；列表循环：首端上一首→index=3、末曲自动→index=0 且 playing=true；单曲循环：手动下一首→index=1，自动重播仍 index=1/playing=true；随机：一轮序列 `[a6t1,a6t4,a6t2,a6t3]`（4 首不重复）、queue 仍 `[a6t1..a6t4]`、history=[0,3,1,2]、第二轮首曲 a6t2 ≠ 刚结束曲 |
| 空队列 | 通过 | 逐首移除 4→3→2→1→0：`queue=[]`、`index=0`、`currentTrackId=null`、`PM.currentTrack('pc')===null`；播放/暂停、上一首、下一首 `disabled`，进度 range `disabled` 且 max=0/value=0；存为歌单/清空 `disabled+aria-disabled=true`；点当前曲区域 `nowPlayingOpen` 仍 false、无 `.np-overlay`；底栏显示“队列为空 · 从音乐库选择歌曲播放”；模式按钮仍可用（空队列下切到 repeatOne 且队列仍空） |
| PC 排序/改序 | 通过 | `#pc-song-sort=title` 只改视图，manualOrder 34 项不变、orderEditing=false；编辑中下移/置顶草稿改变、manualOrder 与队列不变；取消→确认层 `orderConfirm`，初始焦点 `pc-order-stay`（继续编辑），Esc 同样出确认；放弃后 manualOrder/DOM 恢复；保存后 manualOrder=draft、DOM=manualOrder、回焦“编辑顺序”；不含 progress 的播放器快照保存前后完全一致 |
| PC 输出设备 | 通过 | 初始 follow（“跟随系统默认/当前：扬声器 · Realtek USB Audio · 媒体播放”）；显式 bt-wh→mode=explicit/endpoint=bt-wh，播放器快照不变；拔掉 bt-wh→`unavailable=true`、标题“当前选择（不可用）”、`playing=false`、endpoint 仍 bt-wh、`role=alert` 提示“所选输出设备已断开，已暂停播放；原选择保留…”；同 ID 回插→`unavailable=false`、`playing` 仍 false；`#pc-output-fail-next`→保留 follow/null，内联 `role=alert` “切换失败：已保留原输出设备与原选择（演示）。”；弹层 Esc 回焦 `pc-open-output`，初始焦点在首个 radio |
| App 标签保存/失败/冲突/离线 | 通过 | 未改动时保存禁用；改标题（审查标题A）+选 `cover.png`，draft.coverPreview 为 dataURL；保存后 title=审查标题A、`metadataVersion` 1→2、`coverImage` 同时写入 dataURL，artist/album/year/genre/trackNo/lyrics 不变，PC 端同名/同版本/同封面；fail-demo 保存后 modal 仍 tag、error 可见、标题/版本/封面不变、草稿保留、仅 1 个 `.app-overlay`；conflict-demo 展示“电脑最新（v3）/我的修改”与封面差异，选择前不写入（标题仍审查标题A、版本 2）；点“基于最新版重试”→标题=冲突草稿标题、版本 2→4（最新 3+1）、封面保持；offline-demo 保存按钮禁用且不写入；脏退出→确认层初始焦点 `app-tag-stay`；CUE a8t1 菜单“编辑歌曲信息”禁用并显示“CUE 分轨共享物理文件，本期只读” |
| 歌单版本与移除 | 通过 | PC p2：编辑名称 version 1→2、回焦“编辑”、队列快照不变；单条移除 a2t1→version 3、播放器快照（不含进度）不变；批量移除确认层 `role=alertdialog`、初始焦点“取消”、文案含“不会停止播放/改变播放队列”，取消后成员不变；确认后 version→4、剩余 `[a6t3,a5t2]`（QA 批量用例通过，含队列不变断言）。App p2：编辑 1→2；单条移除 a2t1→3；批量移除 a4t3+a7t3（a7t3 正在播放）确认后 version→4、trackIds `[a2t1,a6t3,a5t2]`（先单删后批删的实际终态 `[a6t3,a5t2]` 见 JSON）、仍 playing/current a7t3、queue/index/playing 完全不变、全过程 `.app-overlay` 恒为 1 |
| App 队列跳过本机 | 通过 | 允许本机→搜索“城市”（电脑 5 首 + 本机 l1）→播放 l1 得混合队列 `[a1t4,a7t1,a7t2,a7t3,a7t4,l1]`、index=5、current=l1；队列弹层提示“含 1 首本机歌曲与 5 首电脑曲目…”；存为歌单表单 `skipCount=1/keepCount=5`，文案“有 1 首本机歌曲…将跳过；本次保存其余 5 首”；创建“混合队列审查”trackIds 仅 5 个电脑 ID、version=1、队列/索引/当前曲/playing 不变、PC 侧栏出现；Toast“已创建歌单「混合队列审查」 查看” |
| 播放页局部更新 | 通过 | 播放页打开后连续两次点心形：`.np-overlay` 与心形节点引用均不变、`animationstart` 计数 0、焦点留在心形、aria-pressed 回到切换前状态；＋号打开歌单选择器（3 个选项、可见 dialog 位于 `#pc-modal-root`），选 p2 后关闭、p2 含 a1t3 且 version 1→2、overlay 节点不变、`nowPlayingOpen=true`、焦点回 `pc-open-add-to-playlist`、队列不变 |
| App 播放模式 | 通过（附 P3-01） | `app-open-play-mode` 有 `aria-haspopup=dialog`；弹层 `role=dialog aria-modal=true aria-labelledby=app-play-mode-title`，`role=radiogroup` + 4 个 `button[role=radio]`（`aria-checked` 正确，当前项选中）；4 项均 336×74；初始焦点选中项；8 次 Tab 均留在弹层、可循环；Esc 关闭回焦触发按钮；点击“列表循环”→mode=repeatAll、弹层关闭、回焦、queue/index/current/playing 不变；方向键无效（见 P3-01） |

补充：歌单编辑/加歌/移除成功 Toast 与焦点、App 歌单 412 重试、App 标签 412 重载等更细路径见 QA 全量用例（通过）；本轮独立复核聚焦上表。App 歌单批量移除后成员终态以 JSON 为准（单删 a2t1 后为 `[a4t3,a6t3,a5t2,a7t3]`，再批删 a4t3/a7t3 → `[a6t3,a5t2]`）。

## 4. 可访问性

- **对话框语义**：首次说明、PC 播放模式/输出设备/关于声明、App 播放模式/标签编辑/歌曲菜单/歌单移除确认/标签未保存确认均为 `role=dialog` 或 `alertdialog` + `aria-modal=true` + 可解析的 `aria-label`/`aria-labelledby`；PC 弹层全部在 `#pc-modal-root` 内。
- **初始焦点**：首次说明落在主按钮 `update-notice-allow`；播放模式落在选中 radio；输出设备落在首个 radio；破坏性确认一律落安全按钮（`pc-order-stay`、`pc-playlist-remove-cancel`、`app-playlist-remove-cancel`、`app-tag-stay`），不落删除/移除/放弃按钮。
- **焦点陷阱与回焦**：各弹层 5–9 次 Tab 均保持 `inside=true`；Esc 关闭并回焦触发按钮（`pc-open-play-mode`、`pc-open-output`、`app-open-play-mode`、关于声明入口 `about-open-doc`）；PC 播放模式遮罩点击（点击 overlay 空白 6,6）可关闭并回焦；关闭导航抽屉回焦 `pc-toggle-menu`。
- **可访问名称**：初始与关键弹层状态下无未命名可见控件（按钮/链接/tab/radio/switch/checkbox/输入）：搜索框有 label“搜索音乐”，range 有 `aria-label`“播放进度/音量”，App 标签字段经 CDP 实测为“标题”“艺术家”“歌词（LRC 或纯文本）”等；播放模式触发按钮名称含当前模式；App 歌单操作/歌曲行“…”含歌名。
- **ARIA 状态**：PC 侧栏 `aria-current=page` 唯一（library/allTracks 切换均仅 1 项）；App tabbar 唯一 `page`；收藏按钮 `aria-pressed` 随状态局部更新；播放模式项 `aria-checked` 正确；App 分段 `aria-pressed`（QA 通过）。
- **触控目标**：390×844 下首页/曲库/歌曲菜单/标签编辑/队列/存为歌单/播放模式中，所有可见按钮、分段、模式项、开关类目标均 ≥44px（模式项 336×74，tab 67×52）；`.demo-details` 内的原型演示 checkbox 为小尺寸（仅原型演示条件，不属生产控件）。
- **键盘**：PC 播放模式使用原生 radio 支持方向键；App 单选组方向键缺失见 P3-01；其余 Tab/Esc/Enter 路径正常。
- **减弱动效**：`prefers-reduced-motion: reduce` 下 `.np-overlay.is-entering` 的 animation/transition duration 为 `1e-05s`（视觉无入场动画）。
- **重复 ID/异常**：初始、所有歌曲、PC 播放模式、App 首页/曲库/歌曲菜单/标签编辑状态下 `dupIds=[]`；所有运行 0 console error / 0 pageerror / 0 requestFailure。

## 5. 响应式与主题

- 24 个组合（PC/App × 深/浅 × 6 视口）页面级横向溢出均为 false：`document.documentElement.scrollWidth === clientWidth`（390/760/900/1024/1280/1440）。
- PC 760×900：关闭的侧栏层为 `visibility:hidden`（元素仍在 DOM 但不可见、Tab 序列跳过，非焦点可达）；打开抽屉后侧栏 x=9–297、焦点在 `pc-nav`、关闭后回焦 `pc-toggle-menu`；无页面横向溢出。
- 浅色/深色截图抽查（`layout-pc-light-1440x900.png`、`layout-pc-dark-1440x900.png`、`layout-pc-light-900x800.png`、`layout-app-light-390x844.png`、`layout-app-dark-390x844.png`、`layout-app-light-760x900.png`）：文字与控件对比清晰，背景/前景搭配一致，无白底透出；390 下演示徽标可见。
- 关键控件可达：PC 760 可通过菜单打开导航；App 390 保留 5 个页签（各 67×52）且滚动区域可用；无资源 404。

## 6. 发现（P0–P3）

| 编号 | 等级 | 现象与复现 | 证据 | 期望 | 类别 |
| --- | --- | --- | --- | --- | --- |
| P3-01 | P3 | App 播放模式单选组不支持方向键：App→播放任意曲→全屏播放器→点“顺序播放”弹层→焦点在选中项时按 ArrowDown；弹层不关闭、模式仍 sequential、焦点不变，只能 Tab 逐项 + Enter/Space | DOM 为 `role=radiogroup` + 4×`button[role=radio]`；实测 ArrowDown 后 `{modal:'play-mode', mode:'sequential', focus:'顺序播放'}`；对比 PC 原生 radio 同操作→repeatAll 并关闭回焦 | 实现 WAI-ARIA radio group 的 roving tabindex + 方向键，或改原生 radio；不影响现阶段触控 | 真实缺陷（低影响可访问性） |
| P3-02 | P3 | QA 全量仍跳过 2 条骨架用例；`qa/v02/screenshots` 中历史 `*--FAILED.png` 为 11:59 中间态残留（12:14 全量已通过） | `report.json`：66 total / 64 passed / 0 failed / 2 skipped，skip=`pc3-follow-suspend`（滚动后跟随暂停/定位恢复）、`pc9-upload-dir-old-tasks`（在传任务保留旧目录）；目录内仍有 `pc5-play-mode-menu--FAILED.png` 等旧图 | 交付前补齐或明确标注为已知覆盖缺口；清理/归档旧 FAILED 截图，避免与 12:14 新报告混淆 | 测试基座（非产品缺陷） |
| P3-03 | P3 | 许可子页出现“正式发布前需由项目所有者确定 MIT 或 Apache-2.0…”；上下文已写“项目许可证待确定…不宣称已开源”，无承诺语义，但与设计说明 §1.4“许可页只显示待发布说明，不出现 MIT/Apache 等承诺”的最严口径有细微差异 | `#pc-modal-root` 许可声明子页与 App 同名子页文本；`pc-ui.js:514/1325`、`app-ui.js:441`、`core.js:576/602` 均为否定/待定语境 | 产品确认是否去掉具体许可名，或注明“候选示例”；不建议为此阻塞放行 | 设计建议 |

## 7. 测试基座误报复核

- 审查开始时读到的 `PRD/qa/v02/report.json` 为 11:59 中间态（11 用例 / 5 通过 / 4 失败 / 2 跳过，部分为旧实现），已在 12:12–12:14 被 QA 全量（64/0/2）取代，旧结论作废、勿引用。
- 本轮自写自动化首次失败的 4 处均为脚本假设错误，不是产品缺陷：① App 模式选项实际为 `button[role=radio]`（不是 `label>input`）；② App 歌单移除确认层在 `.app-confirm-overlay`（不是 `.app-overlay` 内）；③ PC“保存顺序”按钮在工具条（不在 `#pc-all-songs-list` 内）；④ 输出设备选择后弹层保持打开，再次点设置入口触发按钮会被遮罩拦截（应复用已开弹层）。修正后全部通过并已复测。
- 输出设备“切换不改播放器”的 `playerUnchanged` 初次为 false 是误把自然递增的 `progress` 纳入比较；剔除 progress 后 queue/index/playing/current 完全一致。
- 因此，除 QA 自身仍 skip 的 2 条与旧截图残留外，未发现因测试基座导致的真实产品失败；QA 12:14 全量通过可作为辅证。

## 8. 未覆盖项与边界

- 未用真实屏幕阅读器（NVDA/VoiceOver）走查；未测 400% zoom、高对比/强制颜色模式；仅做 DOM/ARIA、CDP 可访问名称与键盘自动化。
- PC 手动拖拽改序、长列表滚动后“跟随暂停/定位恢复”未独立覆盖（`pc3-follow-suspend` 被 QA skip）。
- PC9 上传目录全流程（含在传任务保留旧目录）未独立重测，仅采信 QA 用例通过；其中 `pc9-upload-dir-old-tasks` 为 skip。
- App 离线歌单只读、标签编辑在本机/离线来源不可用、App 标签“放弃修改”完整路径、App 歌单离线提示等由 QA 用例间接覆盖，本轮仅抽查其中部分。
- 按原型边界不验证：真实音频解码/输出与设备枚举、真实网络/更新下载、标签写回文件、上传落盘、重启持久化、多设备并发 412、3000 首分页性能；非 Chromium 内核浏览器与真机触控未测。

## 9. 结论与放行建议

**通过**。在 12:04 实现快照上，技术边界（无真实网络/文件副作用）、状态机边界（四选一播放模式与首尾/随机规则、空队列、改序、输出设备、App 离线/冲突/失败、歌单版本与移除、App 混合队列跳过本机、播放页局部更新）、可访问性（dialog 语义/焦点陷阱/Esc/回焦/ARIA 名称与状态/触控/减弱动效）、响应式（6 视口×双端×深浅无页面横向溢出、760 抽屉可达）与诚实性（无已开源/已发布宣称、默认未检查、演示标识常驻）均达到 v0.2 验收要求；未发现未关闭 P0/P1/P2。

建议：P3-01 在正式实现阶段修复（App 单选组改原生 radio 或 roving tabindex），P3-02 由 QA/主会话在冻结前补齐或标注，P3-03 由产品从最严口径决定是否保留“MIT 或 Apache-2.0”字样。上述均不影响 v0.2 原型冻结与放行。

## 10. 复核方法与判定口径

本次审查以“可直接复现、证据可核对”为原则。每个场景重新加载 `file://` 原型，先处理首次更新说明，再按真实用户路径点击、输入与键盘操作；关键状态读取 `window.PM_ACTIONS.state` 与 `window.PM`，同时对照 DOM、ARIA 属性、焦点位置与可见文本，避免只看内部状态而漏掉界面未同步的问题。凡涉及播放进度推进的场景，比较播放器快照时剔除自然增长的进度值，只比较队列、索引、当前曲、播放态与模式，防止把正常计时误判为状态被改写。涉及确认层的场景分别检查初始焦点、取消后的不生效、确认后的实际效果与回焦路径；涉及弹层的场景同时检查可见性与是否存在第二个弹层。响应式检查以页面根滚动宽度与视口宽度比较为主，并对左侧越界元素判断是否属于关闭态抽屉（`visibility:hidden` 且不可通过 Tab 到达），避免把正常离屏抽屉当作横向溢出。控制台错误、未捕获异常、失败请求与原生对话框在每个场景全程收集，出现任一即视为该场景不通过。审查过程中每次只读产品代码、不保存产品改动，自动化脚本与原始结果均放在审查会话临时目录。

## 11. 对审查要点的逐条回应（附录）

1. **技术边界**：用源码检索与实际请求记录双重核对。源码未发现任何真实联网、存储写入、窗口打开或文件系统 API；运行期仅加载本目录静态资源，更新与输出设备等能力全部由内存状态与演示条件驱动，结论为通过。需要说明的是，封面选择的文件输入框会调用隐藏输入元素的点击，以便浏览器打开文件选择器，这是读取本地图片生成预览所必需，不产生写入，也不发网络请求。
2. **状态机边界**：覆盖了空队列、四选一播放模式的首尾与随机规则、所有歌曲改序的保存/取消/离开确认、输出设备的跟随/显式/掉线/回插/失败、App 标签的成功/失败/冲突/离线、歌单版本递进与单条/批量移除，以及 App 队列只保存电脑曲目。上述路径全部通过，未出现崩溃、状态错写或界面与内部状态不一致；空队列时当前曲返回空值且所有相关按钮与进度禁用，播放页不会打开，符合验收要求。
3. **可访问性**：弹层语义、初始焦点、焦点陷阱、Esc 与遮罩关闭、关闭后回焦、破坏性确认的初始焦点、ARIA 状态与可访问名称均逐项核对通过；播放页心形与加号采用局部更新，节点稳定、不重播入场动画、焦点与歌词区域不受影响。唯一缺口是 App 播放模式单选组未实现方向键操作，已在发现中按低影响记录。
4. **响应式**：六个视口与双端、深浅色共二十四种组合均无页面级横向溢出；窄屏导航抽屉关闭时不可见且不进入 Tab 顺序，打开后可达并可回焦；App 触控目标实测均不小于四十四像素（原型演示条件内的小复选框不属生产控件）；深浅色截图抽查可读，未发现遮挡关键操作或文字看不清的问题。
5. **原型诚实性**：关于、许可、更新、隐私与下载说明均明确标注原型阶段与演示性质，没有宣称已经开源、已经发布或可以下载安装；默认未检查更新，检查结果由演示场景驱动；首次说明明确“本原型不会发起真实网络请求”；顶部演示徽标在窄屏仍可见。许可子页出现候选许可证名称，虽处在“待确定”语境，仍建议产品按最严口径确认。
