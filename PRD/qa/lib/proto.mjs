// personal-music PRD 原型自动化基座
// 依赖：playwright-core（不下载浏览器，直接用本机 Microsoft Edge）
// 仅驱动 PRD/ 下的静态原型；测试通过 file:// 打开 index.html，不修改产品代码。
import { existsSync, mkdirSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { chromium } from "playwright-core";

const HERE = path.dirname(fileURLToPath(import.meta.url));

/** PRD/qa 目录 */
export const QA_DIR = path.resolve(HERE, "..");
/** PRD 目录 */
export const PRD_DIR = path.resolve(QA_DIR, "..");
/** 原型入口：PRD/index.html */
export const PROTOTYPE_INDEX = path.join(PRD_DIR, "index.html");
/** 默认截图目录：PRD/qa/screenshots */
export const DEFAULT_SCREENSHOT_DIR = path.join(QA_DIR, "screenshots");
/** 与 PRD/screenshots 中既有截图一致的视口 */
export const DEFAULT_VIEWPORT = Object.freeze({ width: 1440, height: 900 });
export const DEFAULT_TIMEOUT = 5000;

const EDGE_CANDIDATES = [
  "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe",
  "C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe",
];

/** 找到本机 Edge；优先显式参数，其次 EDGE_PATH 环境变量。 */
export function resolveEdgePath(explicitPath) {
  const candidates = [explicitPath, process.env.EDGE_PATH, ...EDGE_CANDIDATES].filter(Boolean);
  for (const candidate of candidates) {
    if (existsSync(candidate)) return candidate;
  }
  throw new Error("找不到 Microsoft Edge。请安装 Edge，或通过 options.executablePath / 环境变量 EDGE_PATH 指定 msedge.exe。已尝试：" + candidates.join(" ; "));
}

/** 生成 file:// 原型入口 URL，可带原型支持的 platform / theme 查询参数。 */
export function prototypeUrl({ platform, theme, query } = {}) {
  if (!existsSync(PROTOTYPE_INDEX)) throw new Error("找不到原型入口：" + PROTOTYPE_INDEX);
  const url = pathToFileURL(PROTOTYPE_INDEX);
  if (platform) url.searchParams.set("platform", platform);
  if (theme) url.searchParams.set("theme", theme);
  if (query) {
    for (const [key, value] of Object.entries(query)) {
      if (value !== undefined && value !== null) url.searchParams.set(key, String(value));
    }
  }
  return url.href;
}

/** 给 page 挂上 console / pageerror / 请求失败 / 原生 dialog 收集器。 */
export function attachDiagnostics(page) {
  const diagnostics = {
    consoleMessages: [],
    consoleErrors: [],
    consoleWarnings: [],
    pageErrors: [],
    requestFailures: [],
    dialogs: [],
    startedAt: new Date().toISOString(),
  };
  page.on("console", (message) => {
    const location = message.location();
    const entry = {
      type: message.type(),
      text: message.text(),
      location: location.url ? location.url + ":" + location.lineNumber + ":" + location.columnNumber : undefined,
    };
    diagnostics.consoleMessages.push(entry);
    if (entry.type === "error") diagnostics.consoleErrors.push(entry);
    else if (entry.type === "warning") diagnostics.consoleWarnings.push(entry);
  });
  page.on("pageerror", (error) => {
    diagnostics.pageErrors.push({ message: error.message, stack: error.stack });
  });
  page.on("requestfailed", (request) => {
    const failure = request.failure();
    diagnostics.requestFailures.push({
      url: request.url(),
      method: request.method(),
      resourceType: request.resourceType(),
      errorText: failure && failure.errorText ? failure.errorText : "unknown",
    });
  });
  page.on("dialog", async (dialog) => {
    diagnostics.dialogs.push({ type: dialog.type(), message: dialog.message() });
    await dialog.dismiss().catch(() => {});
  });
  return diagnostics;
}

/**
 * 把定位器描述解析为 Playwright Locator。
 * 支持：CSS 字符串；{ css, nth }；{ role, name, exact }；{ text }；{ label }；
 * { placeholder }；{ alt }；{ title }；{ testId }；以及直接传入 Playwright Locator。
 * 默认取第一个匹配（first: false 可拿到全部，用于 count）。
 */
export function locatorFor(page, target, { first = true } = {}) {
  if (target && typeof target === "object" && typeof target.click === "function" && typeof target.count === "function") {
    return target;
  }
  let locator;
  if (typeof target === "string") {
    locator = page.locator(target);
  } else if (target && typeof target === "object") {
    const { css, role, name, text, label, placeholder, alt, title, testId, exact = false, nth, hasText } = target;
    if (css !== undefined) locator = page.locator(css);
    else if (role) locator = page.getByRole(role, { name, exact });
    else if (text !== undefined) locator = page.getByText(text, { exact });
    else if (label !== undefined) locator = page.getByLabel(label, { exact });
    else if (placeholder !== undefined) locator = page.getByPlaceholder(placeholder, { exact });
    else if (alt !== undefined) locator = page.getByAltText(alt, { exact });
    else if (title !== undefined) locator = page.getByTitle(title, { exact });
    else if (testId !== undefined) locator = page.getByTestId(testId);
    else throw new TypeError("locatorFor: 无法识别的定位器 " + JSON.stringify(target));
    if (hasText !== undefined) locator = locator.filter({ hasText });
    if (nth !== undefined && nth !== null) return locator.nth(nth);
  } else {
    throw new TypeError("locatorFor: 需要 CSS 选择器、定位器描述对象或 Playwright Locator");
  }
  return first ? locator.first() : locator;
}

/** 通过 Chrome DevTools Protocol 读取浏览器计算出的可访问名称（含 aria-label / 文本回退）。 */
export async function accessibleName(page, target, cdpSession) {
  const locator = locatorFor(page, target);
  await locator.waitFor({ state: "attached" });
  const marker = "qa-ax-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 8);
  const selector = await locator.evaluate((el, value) => {
    el.setAttribute("data-qa-ax", value);
    return "[data-qa-ax=\"" + value + "\"]";
  }, marker);
  const client = cdpSession || (await page.context().newCDPSession(page));
  try {
    const evaluated = await client.send("Runtime.evaluate", {
      expression: "document.querySelector(" + JSON.stringify(selector) + ")",
    });
    const objectId = evaluated.result && evaluated.result.objectId;
    if (!objectId) throw new Error("CDP 无法解析元素：" + selector);
    const tree = await client.send("Accessibility.getPartialAXTree", { objectId, fetchRelatives: false });
    const nodes = tree.nodes || [];
    const node = nodes.find((item) => !item.ignored) || nodes[0];
    return node && node.name && node.name.value ? node.name.value : "";
  } finally {
    if (!cdpSession) await client.detach().catch(() => {});
    await locator.evaluate((el) => el.removeAttribute("data-qa-ax")).catch(() => {});
  }
}

/** 读取原型内部状态（window.PM_ACTIONS.state）的快照，便于断言视图、队列、播放、弹层与 v0.2 业务状态。 */
export function readState(page) {
  return page.evaluate(() => {
    const api = window.PM_ACTIONS;
    const state = api && api.state;
    const PM = window.PM;
    if (!state) return null;
    const currentId = (player) => (player.queue.length ? player.queue[player.index] : null);
    const titleOf = (id) => { const track = PM && PM.getTrack ? PM.getTrack(id) : null; return track ? track.title : null; };
    const formSummary = (form) => {
      if (!form) return null;
      return {
        mode: form.mode || null, source: form.source || null, playlistId: form.playlistId || null,
        name: form.name || null, description: form.description || null, dirty: !!form.dirty,
        error: form.error || null,
        conflict: form.conflict ? { latest: form.conflict.latest || null, mine: form.conflict.mine || null } : null,
        failDemo: !!form.failDemo, conflictDemo: !!form.conflictDemo,
        skipCount: form.skipCount, keepCount: form.keepCount, baseVersion: form.baseVersion,
        queueIds: Array.isArray(form.queueIds) ? form.queueIds.slice() : [],
      };
    };
    const pickerSummary = (picker) => picker ? { trackId: picker.trackId || null, query: picker.query || "", creating: !!picker.creating, name: picker.name || "", error: picker.error || null } : null;
    const addSummary = (add) => add ? { playlistId: add.playlistId || null, query: add.query || "", selected: Array.isArray(add.selected) ? add.selected.slice() : [], failDemo: !!add.failDemo, error: add.error || null } : null;
    const update = state.update || {};
    const output = state.pc.output || null;
    let outputSummary = null;
    if (output && PM && typeof PM.outputSummary === "function") {
      const summary = PM.outputSummary();
      outputSummary = { mode: summary.mode, title: summary.title, detail: summary.detail, unavailable: !!summary.unavailable, ready: !!summary.ready, endpointId: summary.endpointId || null };
    }
    return {
      platform: state.platform,
      theme: state.theme,
      version: state.version || null,
      update: {
        noticeOpen: !!update.noticeOpen,
        autoCheckEnabled: !!update.autoCheckEnabled,
        status: update.status || "not_checked",
        foundVersion: update.foundVersion || null,
        lastCheckedAt: update.lastCheckedAt || null,
        lastAutoCheckFailed: !!update.lastAutoCheckFailed,
        demoScenario: update.demoScenario || null,
        notifiedVersions: Array.isArray(update.notifiedVersions) ? update.notifiedVersions.slice() : [],
        cooldownUntil: update.cooldownUntil || 0,
      },
      pc: {
        view: state.pc.view,
        tab: state.pc.tab,
        sort: state.pc.sort,
        albumSort: state.pc.albumSort ?? null,
        songSort: state.pc.songSort ?? null,
        songSortDir: state.pc.songSortDir ?? null,
        albumId: state.pc.albumId,
        playlistId: state.pc.playlistId,
        search: state.pc.search,
        nowPlayingOpen: state.pc.nowPlayingOpen,
        nowPlayingAnimate: !!state.pc.nowPlayingAnimate,
        queueOpen: state.pc.queueOpen,
        modal: state.pc.modal,
        aboutDoc: state.pc.aboutDoc || null,
        scanning: !!state.pc.scanning,
        playing: state.pc.player.playing,
        currentTrackId: currentId(state.pc.player),
        currentTrackTitle: titleOf(currentId(state.pc.player)),
        queueLength: state.pc.player.queue.length,
        queue: state.pc.player.queue.slice(),
        index: state.pc.player.index,
        progress: state.pc.player.progress,
        playMode: state.pc.player.playMode || "sequential",
        shuffleHistoryLength: Array.isArray(state.pc.player.shuffleHistory) ? state.pc.player.shuffleHistory.length : 0,
        orderEditing: !!state.pc.orderEditing,
        orderDraft: Array.isArray(state.pc.orderDraft) ? state.pc.orderDraft.slice() : [],
        orderDraftDirty: !!state.pc.orderDraftDirty,
        orderConfirm: !!state.pc.orderConfirm,
        manualOrder: Array.isArray(state.pc.manualOrder) ? state.pc.manualOrder.slice() : [],
        allSongsFollow: state.pc.allSongsFollow,
        lastLibraryTab: state.pc.lastLibraryTab || null,
        output: output ? { mode: output.mode, endpointId: output.endpointId, systemDefaultId: output.systemDefaultId, devices: output.devices.map((d) => ({ id: d.id, name: d.name, active: !!d.active })) } : null,
        outputSummary,
        outputError: state.pc.outputDialog ? state.pc.outputDialog.error || null : null,
        outputFailNext: !!(state.pc.outputDialog && state.pc.outputDialog.failNext),
        uploadDir: state.pc.uploadDir || null,
        extraLibraryRoots: Array.isArray(state.pc.extraLibraryRoots) ? state.pc.extraLibraryRoots.map((root) => root.path) : [],
        uploadDirDraft: state.pc.uploadDirDraft ? { path: state.pc.uploadDirDraft.path || "", checked: !!state.pc.uploadDirDraft.checked, result: state.pc.uploadDirDraft.result || null, failWriteDemo: !!state.pc.uploadDirDraft.failWriteDemo } : null,
        playlistForm: formSummary(state.pc.playlistForm),
        playlistFormConfirm: !!state.pc.playlistFormConfirm,
        playlistDeleteId: state.pc.playlistDeleteId || null,
        playlistSelecting: !!state.pc.playlistSelecting,
        playlistSelected: Array.isArray(state.pc.playlistSelected) ? state.pc.playlistSelected.slice() : [],
        playlistRemoveConfirm: state.pc.playlistRemoveConfirm ? true : false,
        playlistMenuOpen: !!state.pc.playlistMenuOpen,
        playlistPicker: pickerSummary(state.pc.playlistPicker),
        playlistAdd: addSummary(state.pc.playlistAdd),
        tagConfirm: !!state.pc.tagConfirm,
      },
      app: {
        tab: state.app.tab,
        source: state.app.source,
        screen: state.app.screen,
        connected: !!state.app.connected,
        search: state.app.search,
        modal: state.app.modal,
        albumId: state.app.albumId || null,
        playlistId: state.app.playlistId || null,
        remoteView: state.app.remoteView || null,
        aboutDoc: state.app.aboutDoc || null,
        playing: state.app.player.playing,
        currentTrackId: currentId(state.app.player),
        currentTrackTitle: titleOf(currentId(state.app.player)),
        queueLength: state.app.player.queue.length,
        queue: state.app.player.queue.slice(),
        index: state.app.player.index,
        progress: state.app.player.progress,
        playMode: state.app.player.playMode || "sequential",
        shuffleHistoryLength: Array.isArray(state.app.player.shuffleHistory) ? state.app.player.shuffleHistory.length : 0,
        playlistForm: formSummary(state.app.playlistForm),
        playlistFormConfirm: !!state.app.playlistFormConfirm,
        playlistPicker: pickerSummary(state.app.playlistPicker),
        playlistAdd: addSummary(state.app.playlistAdd),
        playlistSelecting: !!state.app.playlistSelecting,
        playlistSelected: Array.isArray(state.app.playlistSelected) ? state.app.playlistSelected.slice() : [],
        playlistRemoveConfirm: state.app.playlistRemoveConfirm ? true : false,
        playlistMenuOpen: !!state.app.playlistMenuOpen,
        playlistDeleteId: state.app.playlistDeleteId || null,
        tagDraft: state.app.tagDraft ? {
          trackId: state.app.tagDraft.trackId || null, baseVersion: state.app.tagDraft.baseVersion,
          title: state.app.tagDraft.title, artist: state.app.tagDraft.artist, album: state.app.tagDraft.album,
          year: state.app.tagDraft.year, genre: state.app.tagDraft.genre, trackNo: state.app.tagDraft.trackNo,
          lyrics: state.app.tagDraft.lyrics, dirty: !!state.app.tagDraft.dirty, error: state.app.tagDraft.error || null,
          conflict: state.app.tagDraft.conflict ? { latest: state.app.tagDraft.conflict.latest || null, mine: state.app.tagDraft.conflict.mine || null } : null,
          offlineDemo: !!state.app.tagDraft.offlineDemo, failDemo: !!state.app.tagDraft.failDemo, conflictDemo: !!state.app.tagDraft.conflictDemo,
          hasCoverPreview: !!state.app.tagDraft.coverPreview,
        } : null,
        tagConfirm: !!state.app.tagConfirm,
        trackMenuId: state.app.trackMenuId || null,
        localPermission: !!state.app.localPermission,
        downloads: Array.isArray(state.app.downloads) ? state.app.downloads.slice() : [],
        uploads: Array.isArray(state.app.uploads) ? state.app.uploads.map((u) => ({ trackId: u.trackId, status: u.status, progress: u.progress, destinationDir: u.destinationDir || null, targetDir: u.targetDir || null })) : [],
      },
      playlists: PM && Array.isArray(PM.playlists) ? PM.playlists.map((p) => ({ id: p.id, name: p.name, description: p.description || "", version: p.version || 1, trackIds: (p.trackIds || []).slice() })) : [],
    };
  });
}

/** 构造 [data-action] 选择器；data 为附加的 data-* 属性（不含 data- 前缀），如 { mode: "explicit", device: "usb-dac" }。 */
export function actionSelector(action, data = {}) {
  let selector = "[data-action=\"" + String(action).replace(/"/g, "\\\"") + "\"]";
  for (const [key, value] of Object.entries(data || {})) {
    if (key === "nth" || value === undefined || value === null) continue;
    selector += "[data-" + key + "=\"" + String(value).replace(/"/g, "\\\"") + "\"]";
  }
  return selector;
}

/**
 * 关闭 v0.2 首次启动的更新说明层。
 * 注意：#update-notice-root 是无样式 wrapper，自身 rect 高度为 0；可见性必须以
 * state.update.noticeOpen + 子层 #update-notice / 内部按钮的实际 rect 为准。
 * - 默认点击 #update-notice-allow（继续，采用“启动后自动检查更新”复选框当前值）；
 *   mode:"manual" 点击 #update-notice-manual（仅手动检查，autoCheckEnabled=false）。
 * - 说明层打开时 .proto-bar 与 #product-stage 为 inert，不能操作主界面。
 * - 没有通知层时返回 { shown:false }（对 v0.1 也安全）。
 * 返回 { shown, dismissed, action?, text?, noticeOpen?, stillVisible? }。
 */
export async function dismissUpdateNotice(subject, { timeout = 2500, selector, mode = "allow", settle = 80 } = {}) {
  const session = subject && subject.page ? subject : null;
  const page = session ? session.page : subject;
  const probe = () => page.evaluate(() => {
    const root = document.querySelector("#update-notice-root");
    const update = window.PM_ACTIONS && window.PM_ACTIONS.state && window.PM_ACTIONS.state.update;
    const stateOpen = !!(update && update.noticeOpen);
    const notice = document.querySelector("#update-notice");
    const isVisible = (el) => {
      if (!el) return false;
      const rect = el.getBoundingClientRect();
      const style = window.getComputedStyle(el);
      return rect.width > 0 && rect.height > 0 && style.display !== "none" && style.visibility !== "hidden";
    };
    const buttons = root ? Array.from(root.querySelectorAll("button, [role=\"button\"], a[href]")).filter(isVisible) : [];
    return { visible: isVisible(notice) || buttons.length > 0, stateOpen, buttonCount: buttons.length, hasNotice: !!notice };
  });
  const deadline = Date.now() + timeout;
  let status = await probe();
  while (!status.visible && status.stateOpen && Date.now() < deadline) {
    await page.waitForTimeout(50);
    status = await probe();
  }
  if (!status.visible) return { shown: false, dismissed: false, noticeOpen: status.stateOpen };
  let info = null;
  if (selector) {
    await page.locator(selector).first().click({ timeout: Math.max(1000, deadline - Date.now()) });
    info = { selector };
  } else {
    const handle = await page.evaluateHandle((preferredMode) => {
      const root = document.querySelector("#update-notice-root");
      if (!root) return null;
      const visible = (el) => {
        if (!el) return false;
        const r = el.getBoundingClientRect();
        const s = window.getComputedStyle(el);
        return r.width > 0 && r.height > 0 && s.display !== "none" && s.visibility !== "hidden";
      };
      const explicit = document.getElementById(preferredMode === "manual" ? "update-notice-manual" : "update-notice-allow");
      if (visible(explicit)) return explicit;
      const buttons = Array.from(root.querySelectorAll("button, [role=\"button\"], a[href]")).filter(visible);
      const preferred = buttons.find((el) => /confirm|accept|ack|agree|start|understood|got|know|continue|enable|close|dismiss/i.test(el.dataset.action || ""));
      const auto = buttons.find((el) => el.hasAttribute("data-autofocus"));
      const primary = buttons.find((el) => el.classList.contains("btn-primary") || el.classList.contains("primary"));
      return preferred || auto || primary || buttons[buttons.length - 1] || null;
    }, mode);
    const element = handle.asElement();
    if (!element) {
      await handle.dispose().catch(() => {});
      return { shown: true, dismissed: false, reason: "通知层可见，但未找到可点击按钮" };
    }
    info = await element.evaluate((el) => ({
      action: el.dataset ? el.dataset.action || null : null,
      text: (el.innerText || el.getAttribute("aria-label") || "").replace(/\s+/g, " ").trim().slice(0, 80),
      tag: el.tagName,
    }));
    await element.click({ timeout: Math.max(1000, deadline - Date.now()) });
    await handle.dispose().catch(() => {});
  }
  if (settle > 0) await page.waitForTimeout(settle);
  const afterDeadline = Date.now() + 2000;
  let after = await probe();
  while ((after.visible || after.stateOpen) && Date.now() < afterDeadline) {
    await page.waitForTimeout(50);
    after = await probe();
  }
  return { shown: true, dismissed: !after.visible && !after.stateOpen, ...info, noticeOpen: after.stateOpen, stillVisible: after.visible };
}



/** 一次浏览器会话：封装常用交互、断言、截图与诊断收集。 */
export class PrototypeSession {
  constructor({ browser, context, page, diagnostics, options = {} }) {
    this.browser = browser;
    this.context = context;
    this.page = page;
    this.diagnostics = diagnostics;
    this.options = options;
    this.executablePath = options.executablePath;
    this.defaultScreenshotDir = options.screenshotDir || DEFAULT_SCREENSHOT_DIR;
    this.defaultTimeout = options.timeout || DEFAULT_TIMEOUT;
    this._cdp = null;
    this._closed = false;
  }

  get url() { return this.page.url(); }
  get consoleErrors() { return this.diagnostics.consoleErrors; }
  get pageErrors() { return this.diagnostics.pageErrors; }
  get requestFailures() { return this.diagnostics.requestFailures; }
  get diagnosticsSummary() {
    const d = this.diagnostics;
    return {
      consoleMessages: d.consoleMessages.length,
      consoleErrors: d.consoleErrors.length,
      consoleWarnings: d.consoleWarnings.length,
      pageErrors: d.pageErrors.length,
      requestFailures: d.requestFailures.length,
      dialogs: d.dialogs.length,
    };
  }

  getCdp() {
    if (!this._cdp) this._cdp = this.context.newCDPSession(this.page);
    return this._cdp;
  }

  async open({ platform, theme, query, timeout = 15000 } = {}) {
    const url = prototypeUrl({ platform, theme, query });
    await this.page.goto(url, { waitUntil: "load", timeout });
    await this.waitForReady({ timeout });
    return { url };
  }

  async waitForReady({ timeout = 15000 } = {}) {
    await this.page.waitForFunction(() => {
      const api = window.PM_ACTIONS;
      const pc = document.querySelector("#pc-app .pc-shell");
      const app = document.querySelector("#app-screen");
      return Boolean(api && api.state && pc && app && app.children.length);
    }, undefined, { timeout });
  }

  locator(target, options) { return locatorFor(this.page, target, options); }

  /** 点击 [data-action] 按钮，可附加 data-* 属性过滤；如 clickAction("pc-output-choose", { mode: "explicit", device: "usb-dac" })。 */
  async clickAction(action, data = {}, options = {}) {
    const target = { css: actionSelector(action, data) };
    if (data && data.nth !== undefined) target.nth = data.nth;
    return this.click(target, options);
  }

  /** 按 data-action 统计匹配元素数量。 */
  async countAction(action, data = {}) {
    return this.count(actionSelector(action, data));
  }

  async click(target, { timeout = this.defaultTimeout, settle = 30, ...rest } = {}) {
    const locator = locatorFor(this.page, target);
    await locator.waitFor({ state: "visible", timeout });
    await locator.scrollIntoViewIfNeeded({ timeout }).catch(() => {});
    await locator.click({ timeout, ...rest });
    if (settle > 0) await this.page.waitForTimeout(settle);
    return locator;
  }

  async fill(target, value, { timeout = this.defaultTimeout, pressEnter = false, settle = 30 } = {}) {
    const locator = locatorFor(this.page, target);
    await locator.waitFor({ state: "visible", timeout });
    await locator.fill(String(value), { timeout });
    if (pressEnter) await locator.press("Enter", { timeout });
    if (settle > 0) await this.page.waitForTimeout(settle);
    return locator;
  }

  async select(target, value, { timeout = this.defaultTimeout, settle = 30 } = {}) {
    const locator = locatorFor(this.page, target);
    await locator.waitFor({ state: "visible", timeout });
    await locator.selectOption(value, { timeout });
    if (settle > 0) await this.page.waitForTimeout(settle);
    return locator;
  }

  /** 勾选/取消输入框（checkbox / radio）。自定义 role=switch 按钮请用 click。 */
  async setChecked(target, checked = true, { timeout = this.defaultTimeout, settle = 30 } = {}) {
    const locator = locatorFor(this.page, target);
    await locator.waitFor({ state: "visible", timeout });
    await locator.setChecked(checked, { timeout });
    if (settle > 0) await this.page.waitForTimeout(settle);
    return locator;
  }

  /** 拖拽（HTML5 drag & drop，用于“所有歌曲”改序）。 */
  async drag(from, to, { timeout = this.defaultTimeout, settle = 100 } = {}) {
    const source = locatorFor(this.page, from);
    const dest = locatorFor(this.page, to);
    await source.waitFor({ state: "visible", timeout });
    await dest.waitFor({ state: "visible", timeout });
    await source.dragTo(dest, { timeout });
    if (settle > 0) await this.page.waitForTimeout(settle);
    return this.page;
  }

  async press(key, { delay } = {}) {
    await this.page.keyboard.press(key, delay !== undefined ? { delay } : undefined);
  }

  async evaluate(fn, arg) { return this.page.evaluate(fn, arg); }

  async text(target, { timeout = this.defaultTimeout } = {}) {
    const locator = locatorFor(this.page, target, { first: false }).first();
    await locator.waitFor({ state: "visible", timeout });
    return (await locator.innerText()).trim();
  }

  async attr(target, name, { timeout = this.defaultTimeout } = {}) {
    const locator = locatorFor(this.page, target);
    await locator.waitFor({ state: "attached", timeout });
    return locator.getAttribute(name);
  }

  async count(target) {
    return locatorFor(this.page, target, { first: false }).count();
  }

  async isVisible(target) {
    return locatorFor(this.page, target).isVisible();
  }

  async waitFor(target, { state = "visible", timeout = this.defaultTimeout } = {}) {
    await locatorFor(this.page, target).waitFor({ state, timeout });
  }

  async waitForFunction(fn, arg, { timeout = this.defaultTimeout } = {}) {
    await this.page.waitForFunction(fn, arg, { timeout });
  }

  async wait(ms) { await this.page.waitForTimeout(ms); }

  /** 当前 toast 文本；没有 toast 时返回空字符串。 */
  async toastText() {
    const toast = this.page.locator("#toast-region .toast").first();
    if ((await toast.count()) === 0) return "";
    return (await toast.innerText()).replace(/\s+/g, " ").trim();
  }

  /** 关闭首次启动的更新说明层；没有通知层时安全返回。 */
  async dismissUpdateNotice(options = {}) {
    return dismissUpdateNotice(this, options);
  }

  async ariaSnapshot(target = "body", { timeout = this.defaultTimeout } = {}) {
    return locatorFor(this.page, target).ariaSnapshot({ timeout });
  }

  async accessibleName(target) {
    return accessibleName(this.page, target, await this.getCdp());
  }

  async readState() { return readState(this.page); }

  async screenshot(name, { dir = this.defaultScreenshotDir, fullPage = false, animations = "disabled", caret = "hide", ...rest } = {}) {
    const fileName = String(name).endsWith(".png") ? String(name) : String(name) + ".png";
    const targetDir = path.resolve(dir);
    mkdirSync(targetDir, { recursive: true });
    const filePath = path.join(targetDir, fileName);
    await this.page.screenshot({ path: filePath, fullPage, animations, caret, ...rest });
    return filePath;
  }

  resetDiagnostics() {
    const d = this.diagnostics;
    for (const key of ["consoleMessages", "consoleErrors", "consoleWarnings", "pageErrors", "requestFailures", "dialogs"]) {
      d[key].length = 0;
    }
    d.startedAt = new Date().toISOString();
  }

  async close() {
    if (this._closed) return;
    this._closed = true;
    if (this._cdp) {
      try { const cdp = await this._cdp; await cdp.detach(); } catch { /* 浏览器可能已关闭 */ }
    }
    await this.context.close().catch(() => {});
    await this.browser.close().catch(() => {});
  }
}

/** 启动本机 Edge（headless 默认开启），返回 PrototypeSession。 */
export async function launchPrototype(options = {}) {
  const {
    headless = true,
    executablePath,
    viewport = DEFAULT_VIEWPORT,
    locale = "zh-CN",
    colorScheme = "dark",
    deviceScaleFactor = 1,
    timeout = DEFAULT_TIMEOUT,
    screenshotDir = DEFAULT_SCREENSHOT_DIR,
    args = [],
    slowMo = 0,
  } = options;
  const edgePath = resolveEdgePath(executablePath);
  const browser = await chromium.launch({
    executablePath: edgePath,
    headless,
    slowMo,
    args: ["--no-first-run", "--no-default-browser-check", ...args],
  });
  const context = await browser.newContext({ viewport, locale, colorScheme, deviceScaleFactor });
  const page = await context.newPage();
  const diagnostics = attachDiagnostics(page);
  return new PrototypeSession({
    browser,
    context,
    page,
    diagnostics,
    options: { executablePath: edgePath, screenshotDir, timeout },
  });
}

/** 自动关闭会话的便捷包装：await withPrototype(async (app) => { ... })。 */
export async function withPrototype(options, fn) {
  let resolvedOptions = options;
  let callback = fn;
  if (typeof options === "function") { callback = options; resolvedOptions = {}; }
  const session = await launchPrototype(resolvedOptions);
  try {
    return await callback(session);
  } finally {
    await session.close();
  }
}
