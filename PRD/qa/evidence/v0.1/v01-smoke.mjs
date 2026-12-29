#!/usr/bin/env node
// v0.1 原型冒烟测试：PC 音乐库 → 切到 App（搜索）→ 切回 PC → 专辑 / 播放 / 正在播放 / 播放列表。
// 运行：pnpm smoke（在 PRD/qa 下）或 node smoke/v01-smoke.mjs [--headed] [--check-only]
import assert from "node:assert/strict";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import process from "node:process";
import {
  QA_DIR,
  launchPrototype,
  createReporter,
  expectVisible,
  expectAttached,
  expectHidden,
  expectAttribute,
  expectText,
  expectAccessibleName,
  expectNoErrors,
} from "../lib/index.mjs";

const args = new Set(process.argv.slice(2));
const headed = args.has("--headed");
const checkOnly = args.has("--check-only");
const SMOKE_DIR = path.join(QA_DIR, "smoke");
mkdirSync(SMOKE_DIR, { recursive: true });

const reporter = createReporter({ title: "personal-music PRD v0.1 冒烟测试" });
const screenshots = [];
let session = null;
let environment = {};
let lastUrl = null;
let finalDiagnostics = null;

async function shot(name, options = {}) {
  const filePath = await session.screenshot(name, { dir: SMOKE_DIR, ...options });
  const relative = path.relative(QA_DIR, filePath).split(path.sep).join("/");
  screenshots.push(relative);
  reporter.check("截图", relative);
  return filePath;
}

try {
  reporter.section("环境");
  session = await launchPrototype({ headless: !headed, screenshotDir: SMOKE_DIR });
  const playwrightPkg = JSON.parse(readFileSync(path.join(QA_DIR, "node_modules", "playwright-core", "package.json"), "utf8"));
  environment = {
    edgeExecutable: session.executablePath,
    edgeVersion: session.browser.version(),
    playwrightCore: playwrightPkg.version,
    node: process.version,
    os: process.platform,
    headless: !headed,
    viewport: "1440x900",
  };
  reporter.check("Edge 可执行文件", environment.edgeExecutable);
  reporter.check("Edge 版本", environment.edgeVersion);
  reporter.check("playwright-core", environment.playwrightCore);
  reporter.check("Node / headless", environment.node + " / " + environment.headless);

  if (checkOnly) {
    reporter.section("冒烟检查（--check-only）");
    await reporter.step("启动 Edge 并打开 file:// 原型", async () => {
      const { url } = await session.open({ platform: "pc", theme: "dark" });
      reporter.check("入口 URL", url);
      await expectVisible(session, "#pc-app .pc-shell", "PC 外壳应渲染");
      await expectAttached(session, "#app-screen .app-shell", "App 容器应预渲染（隐藏端也挂在 DOM 中）");
      const state = await session.readState();
      assert.equal(state.platform, "pc");
      assert.equal(state.theme, "dark");
      reporter.check("初始状态", { platform: state.platform, theme: state.theme, view: state.pc.view });
    });
  } else {
    reporter.section("1. 加载原型（file://，URL 参数 platform=pc&theme=dark）");
    await reporter.step("加载 index.html?platform=pc&theme=dark", async () => {
      const { url } = await session.open({ platform: "pc", theme: "dark" });
      reporter.check("入口 URL", url);
      await expectVisible(session, "#pc-app .pc-shell", "PC 外壳应渲染");
      await expectAttached(session, "#app-screen .app-shell", "App 容器应预渲染（隐藏端也挂在 DOM 中）");
      await expectAttribute(session, "html", "data-theme", "dark", { message: "URL 参数 theme=dark 应生效" });
      await expectAttribute(session, "body", "data-platform", "pc", { message: "URL 参数 platform=pc 应生效" });
      await expectAttribute(session, '[data-proto-platform="pc"]', "aria-pressed", "true");
      await expectAttribute(session, '[data-proto-platform="app"]', "aria-pressed", "false");
      const state = await session.readState();
      assert.equal(state.platform, "pc");
      assert.equal(state.theme, "dark");
      assert.equal(state.pc.view, "library");
      reporter.check("初始状态", { platform: state.platform, theme: state.theme, view: state.pc.view });
    });

    await reporter.step("可访问名称查询与 ARIA 快照", async () => {
      await expectAccessibleName(session, '.pc-sidebar [data-action="pc-nav"][data-view="library"]', "音乐库");
      await expectAccessibleName(session, '.pc-sidebar [data-action="pc-nav"][data-view="settings"]', "设置");
      const albumLabel = await session.accessibleName({ css: '.pc-content [data-action="pc-album"]', nth: 0 });
      assert.match(albumLabel, /^打开专辑：.+/, "首张专辑卡应有「打开专辑：<标题>」的可访问名称");
      reporter.check("首张专辑卡可访问名称", albumLabel);
      const snapshot = await session.ariaSnapshot(".pc-sidebar");
      assert.match(snapshot, /音乐库/);
      assert.match(snapshot, /播放列表/);
      assert.match(snapshot, /设置/);
      writeFileSync(path.join(SMOKE_DIR, "aria-pc-library.yml"), snapshot + "\n", "utf8");
      reporter.check("侧栏 ARIA 快照", "smoke/aria-pc-library.yml");
    });

    await reporter.step("截图：PC 音乐库（深色）", async () => { await shot("01-pc-library-dark.png"); });

    reporter.section("2. 切到 App 端并验证输入");
    await reporter.step("切换到 App 端", async () => {
      await session.click('[data-proto-platform="app"]');
      await expectAttribute(session, "body", "data-platform", "app");
      await expectAttribute(session, '[data-proto-platform="app"]', "aria-pressed", "true");
      await expectAttribute(session, '[data-proto-platform="pc"]', "aria-pressed", "false");
      await expectVisible(session, ".app-stage .phone-shell", "App 舞台应可见");
      await expectVisible(session, ".app-tabbar", "App 底部导航应可见");
      await expectText(session, ".app-stage .app-page-title", "继续聆听");
      assert.equal(await session.locator(".pc-stage").isVisible(), false, "PC 舞台应隐藏");
      const state = await session.readState();
      assert.equal(state.platform, "app");
      assert.equal(state.theme, "dark");
      reporter.check("App 首屏", { title: "继续聆听", source: state.app.source, connected: state.app.connected });
    });

    await reporter.step("截图：App 首页（深色）", async () => { await shot("02-app-home-dark.png"); });

    await reporter.step("App 搜索页输入关键词并回车（fill + Enter）", async () => {
      await session.click('[data-action="app-tab"][data-tab="search"]');
      await expectVisible(session, "#app-search-input");
      await session.fill("#app-search-input", "夜间", { pressEnter: true });
      await session.waitForFunction(() => window.PM_ACTIONS.state.app.search === "夜间");
      const state = await session.readState();
      assert.equal(state.app.tab, "search");
      assert.equal(state.app.search, "夜间");
      const resultRows = await session.count(".app-scroll .app-track-row");
      assert.ok(resultRows > 0, "搜索「夜间」应返回演示曲目");
      const scrollText = await session.text(".app-scroll");
      assert.ok(scrollText.includes("夜间"), "搜索结果区域应包含关键词");
      reporter.check("App 搜索结果", { query: state.app.search, trackRows: resultRows });
    });

    await reporter.step("截图：App 搜索结果（深色）", async () => { await shot("03-app-search-dark.png"); });

    reporter.section("3. 切回 PC 端并操作专辑 / 播放 / 播放页 / 播放列表");
    await reporter.step("切回 PC 端", async () => {
      await session.click('[data-proto-platform="pc"]');
      await expectAttribute(session, "body", "data-platform", "pc");
      await expectAttribute(session, '[data-proto-platform="pc"]', "aria-pressed", "true");
      await expectVisible(session, ".pc-stage .pc-shell", "PC 舞台应可见");
      await expectText(session, ".pc-title", "音乐库");
      assert.equal(await session.locator(".app-stage").isVisible(), false, "App 舞台应隐藏");
      const state = await session.readState();
      assert.equal(state.platform, "pc");
      assert.equal(state.theme, "dark");
      reporter.check("PC 恢复视图", { title: "音乐库", theme: state.theme });
    });

    await reporter.step("PC 音乐库切换排序（selectOption）", async () => {
      await expectAttribute(session, "#pc-sort", "aria-label", "专辑排序方式");
      await session.select("#pc-sort", "title");
      const state = await session.readState();
      assert.equal(state.pc.sort, "title");
      reporter.check("排序方式", state.pc.sort);
      await session.select("#pc-sort", "recent");
    });

    await reporter.step("点击专辑卡片打开专辑详情", async () => {
      const card = { css: '.pc-content [data-action="pc-album"]', nth: 0 };
      const label = await session.accessibleName(card);
      await session.click(card);
      await expectText(session, ".pc-title", "专辑");
      await expectVisible(session, '.pc-content [data-action="pc-play-album"]', "专辑详情应提供「播放全部」");
      const state = await session.readState();
      assert.equal(state.pc.view, "album");
      assert.ok(state.pc.albumId, "应记录当前专辑 ID");
      reporter.check("专辑卡片可访问名称", label);
      reporter.check("专辑视图", { view: state.pc.view, albumId: state.pc.albumId });
    });

    await reporter.step("截图：PC 专辑详情（深色）", async () => { await shot("04-pc-album-dark.png"); });

    await reporter.step("点击专辑「播放全部」开始播放", async () => {
      await session.click('.pc-content [data-action="pc-play-album"]');
      await expectAttribute(session, ".pc-player .player-play", "aria-label", "暂停", { message: "播放后底部播放按钮应变为「暂停」" });
      const state = await session.readState();
      assert.equal(state.pc.playing, true);
      assert.ok(state.pc.queueLength > 0, "播放队列不应为空");
      assert.ok(state.pc.currentTrackId, "应存在当前曲目");
      const trackTitle = await session.text(".pc-player .player-now-main strong");
      assert.ok(trackTitle.length > 0, "底部播放器应显示当前曲目");
      reporter.check("正在播放", { track: trackTitle, playing: state.pc.playing, queueLength: state.pc.queueLength });
    });

    await reporter.step("截图：PC 专辑详情播放中（深色）", async () => { await shot("05-pc-album-playing-dark.png"); });

    await reporter.step("打开正在播放页（播放器浮层）", async () => {
      const trackTitle = await session.text(".pc-player .player-now-main strong");
      await session.click('.pc-player [data-action="pc-open-player"]');
      await expectVisible(session, '.np-overlay[role="dialog"]', "正在播放浮层应可见");
      await expectAttribute(session, ".np-overlay", "aria-label", "正在播放：" + trackTitle);
      await expectText(session, ".np-info h2", trackTitle);
      await expectAccessibleName(session, '.np-overlay [data-action="pc-close-player"]', "关闭播放页");
      const state = await session.readState();
      assert.equal(state.pc.nowPlayingOpen, true);
      reporter.check("正在播放对话框", { role: "dialog", label: "正在播放：" + trackTitle });
    });

    await reporter.step("截图：PC 正在播放页（深色）", async () => { await shot("06-pc-now-playing-dark.png"); });

    await reporter.step("关闭正在播放页", async () => {
      await session.click('.np-overlay [data-action="pc-close-player"]');
      await expectHidden(session, ".np-overlay", "关闭后正在播放浮层应消失");
      const state = await session.readState();
      assert.equal(state.pc.nowPlayingOpen, false);
      reporter.check("关闭后状态", { nowPlayingOpen: state.pc.nowPlayingOpen });
    });

    await reporter.step("打开侧栏播放列表", async () => {
      const playlistName = await session.text({ css: ".pc-sidebar .pc-playlist-item .playlist-name", nth: 0 });
      await session.click({ css: ".pc-sidebar .pc-playlist-item", nth: 0 });
      await expectText(session, ".pc-title", "播放列表");
      const subtitle = await session.text(".pc-subtitle");
      assert.ok(subtitle.includes(playlistName), "播放列表副标题应包含歌单名「" + playlistName + "」");
      await expectVisible(session, '.pc-content [data-action="pc-play-playlist"]', "播放列表详情应提供「播放全部」");
      const state = await session.readState();
      assert.equal(state.pc.view, "playlist");
      reporter.check("播放列表", { name: playlistName, subtitle });
    });

    await reporter.step("截图：PC 播放列表（深色）", async () => { await shot("07-pc-playlist-dark.png"); });

    await reporter.step("在播放列表点击「播放全部」", async () => {
      await session.click('.pc-content [data-action="pc-play-playlist"]');
      await expectAttribute(session, ".pc-player .player-play", "aria-label", "暂停", { message: "播放后底部播放按钮应变为「暂停」" });
      const state = await session.readState();
      assert.equal(state.pc.playing, true);
      const trackTitle = await session.text(".pc-player .player-now-main strong");
      reporter.check("播放列表正在播放", { track: trackTitle, queueLength: state.pc.queueLength });
    });

    await reporter.step("截图：PC 播放列表播放中（深色）", async () => { await shot("08-pc-playlist-playing-dark.png"); });

    await reporter.step("收尾状态核对", async () => {
      const state = await session.readState();
      assert.equal(state.platform, "pc");
      assert.equal(state.theme, "dark");
      assert.equal(state.pc.view, "playlist");
      assert.equal(state.pc.playing, true);
      reporter.check("最终状态", { platform: state.platform, theme: state.theme, view: state.pc.view, playing: state.pc.playing });
    });
  }

  reporter.section("4. 错误收集");
  await reporter.step("无控制台 error / pageerror / 资源加载失败", async () => {
    expectNoErrors(session);
    reporter.check("诊断计数", session.diagnosticsSummary);
  });
} catch (error) {
  reporter.fail(error);
  reporter.section("失败诊断");
  console.error(error && error.stack ? error.stack : error);
  if (session) {
    console.error("diagnostics:", JSON.stringify({
      consoleErrors: session.diagnostics.consoleErrors,
      pageErrors: session.diagnostics.pageErrors,
      requestFailures: session.diagnostics.requestFailures,
      dialogs: session.diagnostics.dialogs,
    }, null, 2));
    try {
      const failureShot = await session.screenshot("99-failure.png", { dir: SMOKE_DIR });
      screenshots.push(path.relative(QA_DIR, failureShot).split(path.sep).join("/"));
    } catch { /* 浏览器可能已关闭，忽略 */ }
  }
} finally {
  if (session) {
    lastUrl = session.url;
    finalDiagnostics = session.diagnosticsSummary;
    await session.close();
  }
}

const report = reporter.finish({
  prototype: "PRD/index.html（v0.1）",
  entryUrl: lastUrl,
  environment,
  screenshots,
  diagnostics: finalDiagnostics,
  consoleErrors: session ? session.diagnostics.consoleErrors : [],
  pageErrors: session ? session.diagnostics.pageErrors : [],
  requestFailures: session ? session.diagnostics.requestFailures : [],
});
writeFileSync(path.join(SMOKE_DIR, "report.json"), JSON.stringify(report, null, 2) + "\n", "utf8");

const passed = report.status === "passed";
console.log("\n" + (passed ? "✅ 冒烟测试通过" : "❌ 冒烟测试失败") + "：" + report.steps.filter((step) => step.status === "passed").length + "/" + report.steps.length + " 步，耗时 " + report.durationMs + "ms");
console.log("报告：" + path.relative(process.cwd(), path.join(SMOKE_DIR, "report.json")));
console.log("截图：" + screenshots.map((item) => path.relative(path.dirname(SMOKE_DIR), path.join(QA_DIR, item)).split(path.sep).join("/")).join(", "));
process.exitCode = passed ? 0 : 1;
