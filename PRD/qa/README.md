# personal-music PRD 原型自动化测试基座（PRD/qa）

> 用本机 Microsoft Edge 驱动 [`PRD/index.html`](../index.html)（静态交互原型 v0.1）：点击、输入、选择、截图、读取 DOM/ARIA、收集控制台错误。
> 只写 `PRD/qa/` 范围；不修改产品代码、不启动本地服务器，测试直接以 `file://` 打开原型。

## 快速开始

本次验证环境：Windows + **Microsoft Edge 159.0.4402.55** + **Node v24.15.0** + **pnpm 11.24.0** + **playwright-core 1.66.1**（headless）。

```powershell
cd PRD/qa
pnpm install          # 已装过可跳过；只安装 playwright-core，不下载浏览器二进制
pnpm smoke            # 运行 v0.1 冒烟（headless，约 3 秒）
pnpm smoke:headed     # 可选：有界面运行，会短暂弹出 Edge 窗口
pnpm check            # 只验证 Edge 能启动并加载 file:// 原型
```

也可以不经过 pnpm：

```powershell
node smoke/v01-smoke.mjs
node smoke/v01-smoke.mjs --headed
node smoke/v01-smoke.mjs --check-only
```

Edge 查找顺序：`options.executablePath` → 环境变量 `EDGE_PATH` → `C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe` → `C:\Program Files\Microsoft\Edge\Application\msedge.exe`。

如换机器后需要重装依赖且网络不可用，需先在有网络的环境完成 `pnpm add playwright-core`（或 `npm install playwright-core`）；本机已安装完成，可直接运行。

## 目录结构

```text
PRD/qa/
├── package.json            scripts：smoke / smoke:headed / check
├── pnpm-lock.yaml          依赖锁文件
├── README.md               本文件
├── .gitignore              仅忽略 node_modules 与日志
├── lib/
│   ├── index.mjs           统一出口（re-export proto + assertions）
│   ├── proto.mjs           Edge 启动、PrototypeSession、定位器、诊断收集、截图、CDP 可访问名称、状态读取
│   └── assertions.mjs      expect* 断言、错误汇总、步骤记录器 createReporter
└── smoke/
    ├── v01-smoke.mjs       v0.1 冒烟脚本
    ├── report.json         最近一次运行报告（自动覆盖，含步骤/证据/诊断）
    ├── aria-pc-library.yml 最近一次运行的 PC 侧栏 ARIA 快照
    └── 01–08-*.png         最近一次运行的截图（自动覆盖）
```

## v0.1 冒烟测试覆盖

脚本：`smoke/v01-smoke.mjs`。最近一次运行 **22/22 步通过，耗时约 2.9 秒**（2026-12-24，headless）。

| # | 步骤 | 关键断言 / 证据 |
| --- | --- | --- |
| 1 | 加载 `index.html?platform=pc&theme=dark`（file://） | `html[data-theme=dark]`、`body[data-platform=pc]`、两端按钮 `aria-pressed`；PC/App 两套外壳均已渲染 |
| 2 | 可访问名称与 ARIA 快照 | 「音乐库」按钮名称=音乐库、「设置」按钮名称=设置、首张专辑卡=打开专辑：远山回声；生成 `aria-pc-library.yml` |
| 3 | 截图 01 | `01-pc-library-dark.png`（PC 音乐库） |
| 4 | 点击「Android App」切端 | App 舞台、`.app-tabbar` 可见，标题「继续聆听」，PC 舞台隐藏；`state.platform=app` |
| 5 | 截图 02 | `02-app-home-dark.png`（App 首页） |
| 6 | App 搜索页输入「夜间」并回车 | `fill` + `Enter` 走通表单；`state.app.search=夜间`，结果 5 行曲目 |
| 7 | 截图 03 | `03-app-search-dark.png`（搜索结果） |
| 8 | 点击「Windows 桌面端」切回 | PC 舞台可见、标题「音乐库」、theme 仍为 dark |
| 9 | 音乐库排序 `selectOption` | `#pc-sort` 切到 title 再回 recent；`state.pc.sort` 同步 |
| 10 | 点击首张专辑卡 | 进入专辑详情：`state.pc.view=album`、`albumId=a6`、存在「播放全部」 |
| 11 | 截图 04 | `04-pc-album-dark.png`（专辑详情） |
| 12 | 点击「播放全部」 | `state.pc.playing=true`、队列 4 首、当前曲目「远山回声」、播放按钮 aria-label=暂停 |
| 13 | 截图 05 | `05-pc-album-playing-dark.png` |
| 14 | 打开正在播放页 | `.np-overlay[role=dialog]` 可见，ARIA 名称=正在播放：远山回声，关闭按钮名称=关闭播放页 |
| 15 | 截图 06 | `06-pc-now-playing-dark.png` |
| 16 | 关闭正在播放页 | 浮层消失，`state.pc.nowPlayingOpen=false` |
| 17 | 打开侧栏首个播放列表「夜车歌单」 | 标题=播放列表、副标题含歌单名与歌曲数、存在「播放全部」 |
| 18 | 截图 07 | `07-pc-playlist-dark.png` |
| 19 | 在播放列表点击「播放全部」 | `state.pc.playing=true`、当前曲目「夜间飞行指南」、队列 5 首 |
| 20 | 截图 08 | `08-pc-playlist-playing-dark.png` |
| 21 | 收尾状态核对 | `platform=pc`、`theme=dark`、`pc.view=playlist`、`pc.playing=true` |
| 22 | 错误收集 | console error=0、pageerror=0、requestfailed=0、dialog=0（全部 console 消息总数为 0） |

运行产物：`smoke/report.json` 记录环境（Edge / playwright-core / Node 版本）、逐步耗时、全部断言证据、截图列表与诊断计数；任何步骤失败会额外保存 `smoke/99-failure.png` 并在控制台打印 console error / pageerror / requestfailed 详情，退出码为 1。

## 库用法（`lib/index.mjs`）

### 启动、打开与关闭

```js
import { launchPrototype, withPrototype } from "./lib/index.mjs";

const app = await launchPrototype(); // headless Edge，视口 1440x900，zh-CN
try {
  const { url } = await app.open({ platform: "pc", theme: "dark" });
  // file:///.../PRD/index.html?platform=pc&theme=dark
  // ...交互与断言
} finally {
  await app.close();
}

// 或者自动关闭：
await withPrototype({ headless: false }, async (app) => {
  await app.open({ platform: "app", theme: "light" });
});
```

`launchPrototype(options)` 可选项：

| 选项 | 默认 | 说明 |
| --- | --- | --- |
| `headless` | `true` | 是否无头运行；`--headed` 调试时传 `false` |
| `executablePath` | 自动查找 | 指定 `msedge.exe` |
| `viewport` | `{ width: 1440, height: 900 }` | 与 `PRD/screenshots` 既有截图一致 |
| `locale` | `zh-CN` | 浏览器上下文语言 |
| `colorScheme` | `dark` | 浏览器上下文配色偏好（原型主题由 `theme` 参数/状态控制） |
| `timeout` | `5000` | 默认操作/断言超时（毫秒） |
| `screenshotDir` | `PRD/qa/screenshots` | 默认截图目录 |
| `args` / `slowMo` | `[]` / `0` | 追加浏览器参数 / 放慢操作（调试） |

`PrototypeSession` 字段：`page`、`context`、`browser`、`diagnostics`、`diagnosticsSummary`、`executablePath`、`url`。

### 点击 / 输入 / 选择 / 键盘 / evaluate

```js
await app.click('[data-proto-platform="app"]');
await app.click({ css: '.pc-content [data-action="pc-album"]', nth: 0 });
await app.click({ role: "button", name: "音乐库" });
await app.click({ text: "播放全部" });
await app.fill("#app-search-input", "夜间", { pressEnter: true });
await app.select("#pc-sort", "title");
await app.press("Escape");
await app.waitFor(".np-overlay");
await app.waitForFunction(() => window.PM_ACTIONS.state.app.search === "夜间");
await app.wait(200);
const view = await app.evaluate(() => window.PM_ACTIONS.state.pc.view);
```

定位器（`locatorFor(page, target)`）支持：
- CSS 字符串：`'.np-overlay[role="dialog"]'`
- `{ css, nth, hasText }`：第 n 个匹配（`nth` 从 0 开始）或按文本过滤
- `{ role, name, exact }`：Playwright `getByRole`，`exact` 默认 false
- `{ text }` / `{ label }` / `{ placeholder }` / `{ alt }` / `{ title }` / `{ testId }`
- 直接传入已有的 Playwright `Locator`

`click` / `fill` / `select` 默认等待目标可见、自动滚动；点击后默认等待 30ms 让原型同步重渲染。`click` 默认取第一个匹配元素（与 `nth` 配合可精确指定）。

### 读取 DOM / 状态

```js
const title = await app.text(".pc-title");          // innerText，已 trim
const label = await app.attr('.pc-player .player-play', "aria-label");
const count = await app.count(".pc-sidebar .pc-playlist-item");
const visible = await app.isVisible(".np-overlay");
const state = await app.readState();
// { platform, theme, pc: { view, tab, sort, albumId, playlistId, search, nowPlayingOpen,
//   queueOpen, modal, playing, currentTrackId, queueLength, progress },
//   app: { tab, source, screen, connected, search, modal, playing, currentTrackId, queueLength } }
```

`readState()` 读取 `window.PM_ACTIONS.state`（原型 `main.js` 暴露的受控状态入口），比依赖文案或进度时间更稳定。

### 可访问性：ARIA 快照与可访问名称

```js
const snapshot = await app.ariaSnapshot(".pc-sidebar"); // Playwright ARIA YAML 字符串
const name = await app.accessibleName(".np-overlay");   // CDP 计算的浏览器可访问名称
await expectAccessibleName(app, '.pc-sidebar [data-action="pc-nav"][data-view="library"]', "音乐库");
await expectAccessibleName(app, ".np-overlay", "正在播放：远山回声", { exact: false });
```

- `ariaSnapshot(target = "body")`：Playwright 的 ARIA 快照（YAML），包含角色、名称、层级；适合做结构/可访问性快照留档（本次写入 `smoke/aria-pc-library.yml`）。角色名在快照中为英文（如 `complementary`、`navigation`），名称为界面文案。
- `accessibleName(target)`：通过 CDP `Accessibility.getPartialAXTree` 读取浏览器计算出的名称（覆盖 `aria-label`、`aria-labelledby`、原生 label、文本内容）；`accessibleName(page, target)` 也可用于任意 Playwright Page。
- `expectAccessibleName` 默认精确匹配，`{ exact: false }` 为包含匹配。

### 截图

```js
const file = await app.screenshot("pc-library.png"); // 默认存到 PRD/qa/screenshots/
const file2 = await app.screenshot("smoke/custom.png", { dir: "PRD/qa/smoke" });
await app.screenshot("page.png", { fullPage: true });
```

自动创建目录、自动补 `.png`；默认 `animations: "disabled"`（取消 CSS 动画/过渡）、`caret: "hide"`、视口截图（1440x900，与原型既有截图一致）。注意：`animations: "disabled"` 不会停止 JS `setInterval`，原型播放器每秒推进进度，因此进度时间文案在截图间可能相差约 1 秒。

### 断言（`lib/assertions.mjs`，已由 `lib/index.mjs` re-export）

```js
import {
  expectVisible, expectAttached, expectHidden, expectText, expectAttribute,
  expectCount, expectAccessibleName, expectNoErrors,
} from "./lib/index.mjs";

await expectVisible(app, ".pc-shell", "PC 外壳应渲染");
await expectAttached(app, "#app-screen .app-shell"); // 隐藏端预渲染容器也可以断言已挂载
await expectHidden(app, ".np-overlay");
await expectText(app, ".pc-title", "专辑");
await expectAttribute(app, "body", "data-platform", "pc");
await expectCount(app, '.pc-sidebar [data-action="pc-nav"]', 4);
await expectAccessibleName(app, '.np-overlay [data-action="pc-close-player"]', "关闭播放页");
expectNoErrors(app); // 允许名单：expectNoErrors(app, { allow: [/pattern/] })
```

所有 `expect*` 同时接受 `PrototypeSession` 或 Playwright `Page`；`expectNoErrors` 接受 session 或 diagnostics 对象。`expectText` 会把连续空白折叠成单个空格。

### 控制台 / 异常 / 资源失败收集

`launchPrototype()` 在创建页面时即挂载收集器（`attachDiagnostics(page)`）：

| 事件 | 字段 | 说明 |
| --- | --- | --- |
| `console`（全部消息） | `diagnostics.consoleMessages` | `{ type, text, location }` |
| `console` type=error | `diagnostics.consoleErrors` | 计入错误断言 |
| `console` type=warning | `diagnostics.consoleWarnings` | 仅记录，不判失败 |
| `pageerror` | `diagnostics.pageErrors` | 未捕获 JS 异常，计入错误断言 |
| `requestfailed` | `diagnostics.requestFailures` | 含 `file://` 资源缺失，计入错误断言 |
| 原生 `dialog` | `diagnostics.dialogs` | 自动 dismiss 并计入错误断言，避免阻塞 |

`expectNoErrors(session, { allow })`：上述所有错误均不匹配 `allow` 时判失败；`allow` 可传字符串（子串）或 RegExp。诊断计数字段见 `app.diagnosticsSummary`。冒烟失败时会在控制台打印四类错误的 JSON，并保存 `smoke/99-failure.png`。

独立使用 Playwright Page 时：`attachDiagnostics(page)`、`createReporter({ title })`、`expectNoErrors(diagnostics)` 也可单独复用。

### 步骤记录器

```js
import { createReporter } from "./lib/index.mjs";
const reporter = createReporter({ title: "某个测试" });
reporter.section("分组");
await reporter.step("步骤名", async () => { /* 断言 */ });
reporter.check("证据名", { any: "json" });
const report = reporter.finish({ extra: "可附加上下文" });
```

失败时 `step` 会记录错误并抛出，`report.status` 自动为 failed。

## 原型选择器速查（v0.1）

| 目标 | 选择器 / 入口 |
| --- | --- |
| 页面参数 | `index.html?platform=pc|app&theme=dark|light` |
| 根状态 | `html[data-theme]`、`body[data-platform]`、`#pc-app`、`#app-screen` |
| 工具条 | `[data-proto-platform="pc"]`、`[data-proto-platform="app"]`、`#proto-theme`、`#proto-reset`、`#toast-region` |
| PC 外壳 | `.pc-shell`、`.pc-sidebar`、`.pc-title`、`.pc-subtitle`、`.pc-content` |
| PC 排序 | `#pc-sort`（`select`，值 recent/title/artist/year） |
| PC 专辑卡 / 播放全部 | `.pc-content [data-action="pc-album"]`、`.pc-content [data-action="pc-play-album"]` |
| PC 底部播放器 | `.pc-player`、`.pc-player .player-now-main strong`（曲名）、`.pc-player .player-play`（播放/暂停按钮，aria-label 为 播放/暂停） |
| PC 正在播放页 | `.np-overlay[role="dialog"]`、`.np-info h2`、`.np-overlay [data-action="pc-close-player"]` |
| PC 播放列表 | `.pc-sidebar .pc-playlist-item`、`.pc-sidebar .playlist-name`、`.pc-content [data-action="pc-play-playlist"]` |
| App 外壳 | `.app-stage .phone-shell`、`.app-tabbar`、`.app-tab[data-tab="home|library|search|mine|settings"]` |
| App 页面内容 | `.app-page-title`、`.app-scroll`、`.app-scroll .app-track-row`、`.app-album-card` |
| App 搜索输入 | `#app-search-input`（位于 `form[data-form="app-search"]`，回车提交） |
| 内部状态 | `window.PM_ACTIONS.state`；数据与工具函数 `window.PM`、`window.PM_DATA` |
| 通用动作 | 交互元素均带 `data-action="..."`（由 `PRD/assets/main.js` 的 `handleAction` 分发） |

## v0.2 验收测试（新增）

v0.2 全量验收已接入同一基座，命令与产物：

```powershell
cd PRD/qa
pnpm test:v02                 # 全量 v0.2 验收（headless，约 100 秒）
pnpm test:v02 -- --req=PC1    # 只跑某需求标签（PC1–PC9、App1–App6）
pnpm test:v02 -- --grep=notice # 按用例 id/标题过滤
node v02/run.mjs --list       # 列出 67 条用例
node v02/run.mjs --headed     # 有界面调试
```

**最近一次结果（2026-12-24，headless，Edge 159.0.4402.55 + playwright-core 1.66.1 + Node v24.15.0）**：**67 条用例，67 通过 / 0 失败 / 0 跳过，用时 105.0 秒**。按需求覆盖（用例数）：PC1(5/5)、PC2(8/8)、PC3(6/6)、PC4(2/2)、PC5(4/4)、PC6(3/3)、PC7(5/5)、PC8(6/6)、PC9(4/4)、App1(8/8)、App2(4/4)、App3(7/7)、App4(2/2)、App5(4/4)、App6(6/6)；15 项需求（PC1–PC9、App1–App6）均有通过用例。

**v0.2 新增文件**：

- `lib/testkit.mjs`：轻量串行 runner（每条用例重新 open 重置内存状态、自动关闭首次更新说明、失败截图、需求标签统计、JSON 报告）。
- `lib/proto.mjs` 新增：`dismissUpdateNotice`（按 `#update-notice` 子层可见性判断并点击 `#update-notice-allow` / 顶部“仅手动检查” `#update-notice-manual`；空 wrapper `#update-notice-root` 高度为 0，不能用它判断可见）、`clickAction`、`setChecked`、`drag`、`toastText`、`actionSelector`、扩展的 `readState`（v0.2 更新/歌单/标签/上传/输出/顺序/空队列状态）。
- `v02/PLAN.md`：15 项需求覆盖矩阵、用例清单与契约/设计差异清单。
- `v02/cases/*.mjs`：67 条用例，按需求分文件；`v02/run.mjs` 入口；`v02/screenshots/` 27 张测试截图；`v02/report.json` 逐用例报告（每轮覆盖）。
- `evidence/v0.1/` 与 `evidence/v0.2/`：两轮验收证据留档（report.json、run.log、截图说明）；v0.2 报告保留 `evidence/v0.2/report.json`。

**原 2 条骨架用例已补成真实断言（0 跳过）**：

- `pc3-follow-suspend`：真实 `wheel` 滚动列表 → `allSongsFollow=false`；点击下一首切歌 → 仍为 false 且列表滚动容器 `scrollTop` 不变；点 `pc-locate-current` → 恢复跟随、当前行进入可视区、焦点留在按钮。
- `pc9-upload-dir-old-tasks`：App 本机音乐授权后给 l1 创建上传任务（`destinationDir=D:\Music\Uploads`）；PC 把目录改为 `E:\MusicUploads\QA`；旧任务仍为旧目录，新任务 l2 使用新目录；上传队列弹层同时展示两个目标目录。
- 新增 `app5-mixed-queue-save`：搜索“夜”后播放本机 l1，队列为 7 首（6 电脑曲 + 1 本机曲）；队列存歌单表单 `keepCount=6 / skipCount=1`，创建的新歌单仅含 6 首电脑曲且队列/当前曲/播放状态不变。

**真实产品 bug 记录与遗留观察**：

- 已修复：`pc6-now-playing-add-to-playlist` 初次运行时，打开“添加到歌单”选择器会触发整页 `renderPC(true)` 替换 `.np-overlay` 节点（违反“不得重建播放页”）；已由交互工程师修复，当前用例通过。
- 遗留观察（已在最终构建关闭）：曲目自动播完切歌曾因整页重建 PC DOM 导致原焦点落回 `body`（与“切歌只更新高亮/吸顶条、不动焦点”不符）。主会话随后在 `tick()` 自动切歌路径保存并恢复当前焦点（按 id / 动作快照），实测在搜索框聚焦时自动切歌仍保持 `#pc-search` 焦点与滚动位置；App 播放模式单选组也补了方向键（Arrow/Home/End）。最终全量 67/67 通过。

**v0.2 校准中确认的实现口径（文案/选择器按实际实现，不强制设计逐字）**：

- 播放模式选项为 `sr-only` 单选 input，测试点击包裹它的 `label`；PC 自动检查开关为 checkbox（App 为 role=switch）。
- 冲突重试（标签 `metadataVersion`、歌单 `version`）以 `conflict.latest` 的版本为基线，成功后 `latest + 1`。
- 删除/放弃确认层为 `role=alertdialog`（PC 在 `#pc-modal-root` 内，App 为 `.app-confirm-overlay`）；`#pc-modal-root` 本身也是零高度 wrapper，读取文本用 `rawText()`，不要 `session.text()`。
- 专辑卡播放按钮只在卡片 hover/focus-within 时启用 pointer-events，测试先 hover `.album-card-wrap`。
- 关于页版本实际显示「版本 v0.2 · 构建 20261224 · 原型演示」（设计稿写“版本 0.2（开发构建）”，为文案差异，非功能缺陷）；成功 Toast 使用实现文案（如“已创建歌单「…」”“已保存并同步到电脑：…”）。

**v0.2 关键截图**：主会话整理的 30 张在 `PRD/screenshots/v0.2/`；QA 测试运行生成的 27 张在 `PRD/qa/v02/screenshots/`（`case-id--name.png`，含首次说明、输出设备不可用、所有歌曲/改序/定位、播放模式菜单、播放页/＋号选择器、队列/存为歌单、上传目录校验、App 全曲目/标签冲突/歌单只读、空队列等）。

## 已知限制与注意事项

1. **只覆盖静态原型**：PRD 是纯前端演示（无真实音频、网络、标签写回、文件读写），测试验证的是 UI/状态/交互与可访问性基础，不代表生产应用 E2E。
2. **依赖本机 Edge**：`playwright-core` 不自带浏览器二进制。换机器需有 Edge（或通过 `executablePath`/`EDGE_PATH` 指向可用 Chromium 系浏览器；非 Edge 未在本项目验证）。本次固定为 Edge 159.0.4402.55。
3. **版本化**：仓库根 `.gitignore` 忽略了整个 `PRD/`，因此 `PRD/qa` 的文件与截图默认不会进入 git；如需要纳入版本管理，需由项目负责人调整忽略规则。
4. **不是完整测试框架**：单页签、串行执行、无重试/并发/CI 配置；下一步可在 `node:test` 或 `@playwright/test` 中复用本库。
5. **没有像素级基线对比**：截图用于人工查看/留档；字体、Edge 版本、GPU 渲染都会影响像素。若要做视觉回归，可增加 `toHaveScreenshot`/pixelmatch 基线。
6. **原型计时器**：播放器每秒推进进度；不要断言精确进度文本，优先用 `readState()` 或 aria-label。截图默认禁用 CSS 动画，但不会冻结 JS 计时器。
7. **无持久化**：原型不使用 localStorage，刷新即回到初始状态（`#proto-reset` 会 reload）。同一页面多次打开不同场景时建议重新 `open()`，或每个用例新建会话。
8. **可访问性范围**：`ariaSnapshot`/`accessibleName` 不是 axe 审计，不检查对比度、焦点顺序、触控目标等；当前原型有焦点管理实现，但本冒烟只验证名称/结构可读与 ARIA 对话框，未做 axe 规则扫描。
9. **App 端在桌面视口渲染**：手机外壳为桌面页面的一部分，不测试真实触屏、软键盘、系统返回键或设备性能。
10. **`requestfailed` 判定较严**：`file://` 下任何资源缺失都会导致失败；若临时需要放行，使用 `expectNoErrors(app, { allow: [/对应模式/] })`，但建议修复资源而非长期放行。
11. **不修改产品代码**：本目录所有文件均在 `PRD/qa/` 内；测试通过 URL 参数与 `data-action` 驱动原型。

## 后续扩展建议

- 复用本库补充 v0.1 回归：主题切换、暂停/下一首、队列增删与清空、空搜索、设置页、音效弹层焦点圈闭、标签编辑确认、App 配对与离线下载等。
- 用 `node:test` 为每个需求编写独立测试文件，共用 `launchPrototype()`/`withPrototype()`；截图统一输出到 `PRD/qa/screenshots/` 或各测试自己的目录。
- 增加 `axe-core`（可访问性自动审计）与像素基线（视觉回归），并把 `pnpm smoke` 接入 CI（需 Windows + Edge）。
- 原型升级到 v0.2 后更新本文件的选择器速查与冒烟步骤；优先保留 `data-proto-platform`、`data-action` 等稳定钩子，必要时新增 `data-testid`。