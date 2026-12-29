(function () {
"use strict";
const PM = window.PM;
const state = PM.state;
const icon = PM.icon;
const esc = PM.esc;

if (!state.pc.devices) state.pc.devices = [
  { id: "d1", name: "Pixel 8", info: "当前在线 · 局域网", online: true },
  { id: "d2", name: "红米 Note 12", info: "3 天前连接", online: false }
];
if (typeof state.update.noticeSeen !== "boolean") state.update.noticeSeen = false;

const RELEASES_URL = PM.RELEASES_URL || "https://github.com/a845742985/personal-music/releases/latest";
const UPDATE_SCENARIOS = ["found", "latest", "newer", "no_release", "no_asset", "failed", "rate_limited"];
const SCENARIO_STATUS = { found: "found", latest: "up_to_date", newer: "current_newer", no_release: "no_release", no_asset: "no_asset", failed: "failed", rate_limited: "rate_limited" };
const PC_TAG_FIELDS = { "tag-title": "title", "tag-artist": "artist", "tag-album": "album", "tag-year": "year", "tag-genre": "genre", "tag-trackno": "trackNo", "tag-lyrics": "lyrics" };
const APP_TAG_FIELDS = { "app-tag-title": "title", "app-tag-artist": "artist", "app-tag-album": "album", "app-tag-year": "year", "app-tag-genre": "genre", "app-tag-trackno": "trackNo", "app-tag-lyrics": "lyrics" };

let uploadTimer = null;
let pcModalOpener = null;
let appModalOpener = null;
let pcPlayerOpener = null;
let appPlayerOpener = null;
let tagReturnFocusId = null;
let noticeReturnFocus = null;
let pendingOrderIntent = null;
let dragSourceIndex = null;
let dragOverIndex = null;
let pcAutoScrollUntil = 0;
let appAutoScrollUntil = 0;
let updateAutoTimerId = null;
let updateCheckTimer = null;
let updateCooldownTimer = null;
let lastOrderRowFocus = null;
const locateState = { pc: { active: false, trackId: null }, app: { active: false, trackId: null } };

/* ---------- 基础工具 ---------- */
function byId(id) { return document.getElementById(id); }
function qs(sel, root) { return (root || document).querySelector(sel); }
function qsa(sel, root) { return Array.prototype.slice.call((root || document).querySelectorAll(sel)); }
function clamp(n, min, max) { return Math.max(min, Math.min(max, n)); }
function prefersReducedMotion() {
  try { return !!(window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches); } catch (e) { return false; }
}
function platformHost(platform) { return byId(platform === "app" ? "app-screen" : "pc-app") || document; }
function currentPlatform() { return state.platform === "app" ? "app" : "pc"; }
function pad2(n) { return String(n).padStart(2, "0"); }
function formatQueueStamp(ts) {
  const d = new Date(ts);
  return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate()) + " " + pad2(d.getHours()) + ":" + pad2(d.getMinutes());
}
function uniqueIds(list) {
  const seen = {};
  const out = [];
  (list || []).forEach(function (id) {
    if (typeof id !== "string" || !id) return;
    if (seen[id]) return;
    seen[id] = true;
    out.push(id);
  });
  return out;
}
function setText(el, text) { if (el) el.textContent = text; }
function focusElement(el) { if (el && !el.disabled && typeof el.focus === "function") { try { el.focus({ preventScroll: true }); return true; } catch (e) { return false; } } return false; }
function focusInputAt(id, start, end) {
  const el = byId(id);
  if (!el) return false;
  focusElement(el);
  try {
    if (typeof el.setSelectionRange === "function" && typeof start === "number") {
      const s = clamp(start, 0, String(el.value || "").length);
      const e = typeof end === "number" ? clamp(end, s, String(el.value || "").length) : s;
      el.setSelectionRange(s, e);
    }
  } catch (err) { /* type=number 等不支持选区 */ }
  return true;
}
function copyText(value) { return value == null ? "" : String(value); }

/* ---------- 焦点与对话框 ---------- */
function dialogsIn(platform) {
  const host = platform === "app" ? byId("app-screen") : byId("pc-app");
  if (!host) return [];
  return qsa('[data-dialog], [role="dialog"][aria-modal="true"], [role="alertdialog"][aria-modal="true"]', host);
}
function topDialog(platform) {
  const list = dialogsIn(platform || currentPlatform());
  return list.length ? list[list.length - 1] : null;
}
function focusDialog(platform) {
  const dialog = topDialog(platform || currentPlatform());
  if (!dialog) return false;
  const autos = qsa("[data-autofocus]", dialog).filter(function (el) { return !el.disabled; });
  let target = autos.length ? autos[0] : null;
  if (!target) {
    const cands = qsa('button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled]), a[href], [tabindex]:not([tabindex="-1"])', dialog).filter(function (el) {
      return el.offsetParent !== null || el === document.activeElement;
    });
    target = cands.length ? cands[0] : null;
  }
  return focusElement(target);
}
function captureActionFocus() {
  const el = document.activeElement;
  if (!el || !el.getAttribute) return null;
  const action = el.getAttribute("data-action");
  if (!action) return null;
  const attrs = [];
  Array.prototype.slice.call(el.attributes).forEach(function (attr) {
    if (attr.name.indexOf("data-") === 0 && attr.name !== "data-action" && attr.name !== "data-autofocus") attrs.push([attr.name, attr.value]);
  });
  if (el.id) attrs.push(["id", el.id]);
  return { action: action, attrs: attrs };
}
function restoreActionFocus(snapshot, platform) {
  if (!snapshot) return false;
  const plat = platform || currentPlatform();
  const dialog = topDialog(plat);
  const scope = dialog || platformHost(plat);
  const escapeCss = window.CSS && window.CSS.escape ? window.CSS.escape : function (value) { return String(value).replace(/["\\]/g, "\\$&"); };
  let selector = '[data-action="' + escapeCss(snapshot.action) + '"]';
  snapshot.attrs.forEach(function (pair) { selector += "[" + pair[0] + '="' + escapeCss(pair[1]) + '"]'; });
  let target = null;
  try { target = scope.querySelector(selector); } catch (e) { target = null; }
  if (target && !target.disabled) return focusElement(target);
  return false;
}

/* ---------- 轻提示（支持动作与关闭） ---------- */
let toastSeq = 0;
function removeToastNow(toast) {
  if (!toast) return;
  if (toast._timer) { window.clearTimeout(toast._timer); toast._timer = null; }
  if (toast.parentNode) toast.parentNode.removeChild(toast);
}
function dismissToast(toast) {
  if (!toast || !toast.parentNode) return;
  if (toast._timer) { window.clearTimeout(toast._timer); toast._timer = null; }
  toast.classList.add("is-leaving");
  window.setTimeout(function () { if (toast.parentNode) toast.parentNode.removeChild(toast); }, 220);
}
function dismissToastsByKey(key) {
  const region = byId("toast-region");
  if (!region) return;
  qsa(".toast", region).forEach(function (t) { if (t.dataset.toastKey === key) removeToastNow(t); });
}
function kebab(name) { return String(name).replace(/[A-Z]/g, function (m) { return "-" + m.toLowerCase(); }); }
function showToast(message, iconName, options) {
  const opts = options || {};
  const region = byId("toast-region");
  if (!region) return null;
  positionToastRegion();
  const key = opts.key || null;
  if (key) dismissToastsByKey(key);
  qsa(".toast", region).forEach(function (old) { removeToastNow(old); });
  const toast = document.createElement("div");
  const interactive = !!(opts.action || opts.dismissible);
  toast.className = "toast" + (interactive ? " has-action" : "");
  toast.dataset.toast = String(++toastSeq);
  if (key) toast.dataset.toastKey = key;
  toast.innerHTML = icon(iconName || "check");
  const span = document.createElement("span");
  span.textContent = message == null ? "" : String(message);
  toast.appendChild(span);
  if (opts.action) {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "toast-action";
    btn.textContent = opts.label || "查看";
    btn.setAttribute("data-action", opts.action);
    btn.setAttribute("data-toast-action", "true");
    if (opts.attrs) Object.keys(opts.attrs).forEach(function (name) { if (opts.attrs[name] != null) btn.setAttribute("data-" + kebab(name), String(opts.attrs[name])); });
    toast.appendChild(btn);
  }
  if (interactive) {
    const close = document.createElement("button");
    close.type = "button";
    close.className = "toast-close";
    close.setAttribute("data-toast-close", "true");
    close.setAttribute("aria-label", "关闭提示");
    close.style.cssText = "border:0;background:transparent;color:inherit;padding:2px;min-width:28px;min-height:28px;display:inline-flex;align-items:center;justify-content:center;cursor:pointer;opacity:.72;flex:none;";
    close.innerHTML = icon("x");
    toast.appendChild(close);
  }
  region.appendChild(toast);
  const duration = typeof opts.duration === "number" ? opts.duration : (opts.action ? 8000 : 3200);
  if (duration > 0) {
    toast._timer = window.setTimeout(function () { toast._timer = null; dismissToast(toast); }, duration);
  }
  return toast;
}
function positionToastRegion() {
  const region = byId("toast-region");
  if (!region) return;
  const platform = state.platform === "app" ? "app" : "pc";
  const host = platform === "app" ? byId("app-screen") : byId("pc-app");
  let dialogVisible = false;
  if (host) {
    const candidates = platform === "app"
      ? qsa('[data-dialog], .app-overlay, .app-confirm-overlay', host)
      : qsa("[data-dialog]", host);
    dialogVisible = candidates.some(function (el) {
      if (!el.getClientRects().length) return false;
      const style = window.getComputedStyle(el);
      return style.visibility !== "hidden" && style.display !== "none";
    });
  }
  if (dialogVisible && host) {
    const hostRect = host.getBoundingClientRect();
    region.style.bottom = "auto";
    region.style.top = Math.max(8, Math.round(hostRect.top + 12)) + "px";
    return;
  }
  region.style.top = "";
  let bottom = 26;
  if (platform === "pc") {
    const player = qs(".pc-shell .pc-player");
    if (player) {
      const rect = player.getBoundingClientRect();
      bottom = Math.max(26, window.innerHeight - rect.top + 14);
    }
  } else {
    let anchor = qs(".mini-player");
    if (!anchor && state.app.screen === "player") anchor = qs(".app-player .player-actions");
    if (!anchor) anchor = qs(".app-tabbar");
    if (anchor) {
      const rect = anchor.getBoundingClientRect();
      bottom = Math.max(24, window.innerHeight - rect.top + 10);
    }
  }
  region.style.bottom = Math.round(bottom) + "px";
}

/* ---------- 重绘时保留 <details class="demo-details"> 的展开状态 ---------- */
function demoDetailsKey(details, root) {
  const dialog = details.closest ? details.closest('[data-dialog], [role="dialog"], [role="alertdialog"]') : null;
  if (dialog) {
    const head = dialog.querySelector("h2, h3");
    const scope = dialog.getAttribute("aria-labelledby") || dialog.id || (head ? head.textContent : "dialog");
    return scope + "|" + qsa(".demo-details", dialog).indexOf(details);
  }
  const wrap = details.closest ? details.closest(".modal, .app-sheet, .sheet, .update-card") : null;
  const head = wrap && wrap.querySelector ? wrap.querySelector("h2, h3") : null;
  const scope = wrap ? (wrap.id || (head ? head.textContent : String(wrap.className || "wrap"))) : "root";
  return scope + "|" + qsa(".demo-details", wrap || root).indexOf(details);
}
function captureDemoDetails(root) {
  const map = {};
  if (!root) return map;
  qsa(".demo-details", root).forEach(function (details) { map[demoDetailsKey(details, root)] = !!details.open; });
  return map;
}
function restoreDemoDetails(root, map) {
  if (!root || !map) return;
  qsa(".demo-details", root).forEach(function (details) {
    const key = demoDetailsKey(details, root);
    if (Object.prototype.hasOwnProperty.call(map, key)) details.open = map[key];
  });
}
function replaceHtmlKeepDemo(root, html) {
  const map = captureDemoDetails(root);
  root.innerHTML = html;
  restoreDemoDetails(root, map);
}

/* ---------- 首次启动：更新说明 ---------- */
function noticeHtml() {
  return '<div class="notice-overlay" data-notice-backdrop="true">'
    + '<section class="notice-card" id="update-notice" role="dialog" aria-modal="true" aria-labelledby="update-notice-title" aria-describedby="update-notice-desc">'
    + '<div class="notice-head"><span class="notice-icon">' + icon("shield") + '</span><div>'
    + '<h2 id="update-notice-title">自动检查更新前，先向你说明</h2>'
    + '<p id="update-notice-desc">personal-music 的音频与曲库保存在本机；但“检查更新”会访问外部服务，所以首次启动先征得你的同意。</p></div></div>'
    + '<p class="notice-copy">开启后，应用会在启动稳定运行约 <strong>15 秒</strong>后，通过 HTTPS 访问 <strong>GitHub Releases API</strong>（固定仓库）检查一次；两次自动检查至少间隔 24 小时。发现新版本时只显示一条可关闭的提示，<strong>不会自动下载或安装</strong>。</p>'
    + '<div class="notice-points">'
    + '<p>' + icon("check") + '<span><strong>会发送：</strong>应用名、版本号、平台，以及普通 HTTPS 请求都会带上的 User-Agent 与 IP 地址。</span></p>'
    + '<p>' + icon("lock") + '<span><strong>不会发送：</strong>曲库、正在播放的内容、账号、设备标识或 Token；应用不设账号，也不接入项目自营的遥测或崩溃收集。</span></p>'
    + '<p>' + icon("info") + '<span>只有你允许后才会自动检查；可随时在“设置 → 关于”关闭自动检查，关闭后仍可手动检查。</span></p>'
    + '</div>'
    + '<label class="notice-check" for="update-notice-auto"><input type="checkbox" id="update-notice-auto" checked>'
    + '<span><strong>启动后自动检查更新</strong><span>约 15 秒后最多检查一次，之后至少间隔 24 小时；取消勾选或选择“仅手动检查”都不会自动联网。</span></span></label>'
    + '<div class="notice-actions">'
    + '<button type="button" class="btn btn-secondary btn-sm" id="update-notice-manual" data-action="update-notice-manual">仅手动检查</button>'
    + '<button type="button" class="btn btn-primary btn-sm" id="update-notice-allow" data-action="update-notice-allow">继续</button>'
    + '</div>'
    + '<p class="notice-foot">以上为正式版本的行为说明；本原型不会发起真实网络请求。隐私说明：更新检查仅访问固定仓库的 GitHub Releases API，其他外部服务见“设置 → 关于 → 隐私说明”。</p>'
    + '</section></div>';
}
function setNoticeBackgroundInert(on) {
  [".proto-bar", "#product-stage"].forEach(function (sel) {
    const el = qs(sel);
    if (!el) return;
    if (on) el.setAttribute("inert", ""); else el.removeAttribute("inert");
  });
}
function renderUpdateNotice() {
  const root = byId("update-notice-root");
  if (!root) return;
  const u = state.update;
  if (!u.noticeOpen) {
    root.innerHTML = "";
    setNoticeBackgroundInert(false);
    return;
  }
  const active = document.activeElement;
  if (!noticeReturnFocus && active && active !== document.body) noticeReturnFocus = active;
  root.innerHTML = noticeHtml();
  setNoticeBackgroundInert(true);
  focusElement(byId("update-notice-allow") || qs("#update-notice button"));
}
function closeNoticeDom() {
  const root = byId("update-notice-root");
  if (root) root.innerHTML = "";
  setNoticeBackgroundInert(false);
}
function restoreNoticeFocus() {
  const prev = noticeReturnFocus;
  noticeReturnFocus = null;
  if (prev && prev !== document.body && document.contains(prev)) focusElement(prev);
}
function finishUpdateNotice(mode) {
  const u = state.update;
  if (!u.noticeOpen) return;
  const checkbox = byId("update-notice-auto");
  const allow = mode === "allow" ? (checkbox ? !!checkbox.checked : true) : false;
  u.autoCheckEnabled = allow;
  u.noticeSeen = true;
  u.noticeOpen = false;
  closeNoticeDom();
  if (allow) scheduleAutoUpdateCheck(); else cancelAutoUpdateCheck();
  refreshUpdateUI();
  restoreNoticeFocus();
}

/* ---------- 更新检查状态机 ---------- */
function normalizeScenario(value) { return UPDATE_SCENARIOS.indexOf(value) >= 0 ? value : "found"; }
function updateAutoDelay() { const v = Number(state.update.autoDelayMs); return isFinite(v) && v >= 0 ? v : 15000; }
function updateAutoInterval() { const v = Number(state.update.autoIntervalMs); return isFinite(v) && v > 0 ? v : 24 * 60 * 60 * 1000; }
function updateCooldownMs() { const v = Number(state.update.cooldownMs); return isFinite(v) && v >= 0 ? v : 30000; }
function updateCheckDelay() { const v = Number(state.update.checkDelayMs); return isFinite(v) && v >= 0 ? v : 900; }
function cancelAutoUpdateCheck() {
  if (updateAutoTimerId) { window.clearTimeout(updateAutoTimerId); updateAutoTimerId = null; }
  if (state.update.autoTimer) { window.clearTimeout(state.update.autoTimer); state.update.autoTimer = null; }
}
function scheduleCooldownRefresh() {
  if (updateCooldownTimer) { window.clearTimeout(updateCooldownTimer); updateCooldownTimer = null; }
  const remain = (state.update.cooldownUntil || 0) - Date.now();
  if (remain <= 0) return;
  updateCooldownTimer = window.setTimeout(function () {
    updateCooldownTimer = null;
    if (state.update.status === "checking") return;
    if (!updateCardVisible(currentPlatform())) return;
    refreshUpdateUI();
  }, remain + 60);
}
function runAutoUpdateCheckNow() {
  updateAutoTimerId = null;
  state.update.autoTimer = null;
  const u = state.update;
  if (!u.noticeSeen || !u.autoCheckEnabled || u.status === "checking") return;
  if (u.lastCheckedAt && (Date.now() - u.lastCheckedAt) < updateAutoInterval()) return;
  requestUpdateCheck("auto");
}
function scheduleAutoUpdateCheck(delay) {
  cancelAutoUpdateCheck();
  const u = state.update;
  if (!u.noticeSeen || !u.autoCheckEnabled || u.status === "checking") return;
  const wait = typeof delay === "number" && delay >= 0 ? delay : updateAutoDelay();
  const timer = window.setTimeout(function () { runAutoUpdateCheckNow(); }, wait);
  updateAutoTimerId = timer;
  u.autoTimer = timer;
}
function syncUpdateStatusDom() {
  const status = state.update.status;
  qsa("[data-update-status]").forEach(function (el) {
    if (el.getAttribute("data-update-status") !== status) el.setAttribute("data-update-status", status);
  });
}
function updateCardVisible(platform) {
  const host = platform === "app" ? byId("app-screen") : byId("pc-app");
  if (!host) return false;
  return !!(qs(".update-card", host) || qs('[data-action="update-check"]', host) || qs("[data-update-status]", host));
}
function refreshUpdateUI(preferredSnapshot) {
  const platform = currentPlatform();
  if (!updateCardVisible(platform)) { syncUpdateStatusDom(); return; }
  let safe = false;
  if (platform === "pc") {
    const pc = state.pc;
    safe = !pc.modal && !pc.tagConfirm && !pc.orderEditing && !pc.nowPlayingOpen && !pc.queueOpen && !pc.menuOpen;
  } else {
    const app = state.app;
    safe = !app.modal && app.screen === "tabs" && app.tab === "settings";
  }
  if (safe) {
    const snapshot = preferredSnapshot || captureActionFocus();
    if (platform === "pc") renderPC(true); else renderApp(true);
    if (snapshot) restoreActionFocus(snapshot, platform);
    syncUpdateStatusDom();
  } else {
    syncUpdateStatusDom();
  }
}
function readScenarioSelect(platform) {
  const sel = byId((platform === "app" ? "app" : "pc") + "-update-scenario") || byId("pc-update-scenario") || byId("app-update-scenario");
  if (sel && typeof sel.value === "string") return normalizeScenario(sel.value);
  return null;
}
function showUpdateToast(version) {
  return showToast("发现新版本 v" + version + "，可在“设置 → 关于”查看更新说明。", "download", {
    action: "update-toast-view", label: "查看", dismissible: true, key: "update-found", duration: 15000
  });
}
function requestUpdateCheck(source, options) {
  const opts = options || {};
  const src = source === "auto" ? "auto" : "manual";
  const u = state.update;
  if (src === "auto" && (!u.noticeSeen || !u.autoCheckEnabled)) return Promise.resolve(null);
  if (u.status === "checking") {
    if (src === "manual" && !opts.silent) showToast("正在检查更新，请稍候…", "info");
    return Promise.resolve(null);
  }
  const now = Date.now();
  if (src === "manual" && now < (u.cooldownUntil || 0)) {
    if (!opts.silent) showToast("检查过于频繁，请于 " + Math.ceil((u.cooldownUntil - now) / 1000) + " 秒后再试", "info");
    return Promise.resolve(null);
  }
  let scenario = normalizeScenario(u.demoScenario);
  if (src === "manual") {
    const domScenario = readScenarioSelect(state.platform);
    if (domScenario) { u.demoScenario = domScenario; scenario = domScenario; }
  }
  if (opts.scenario) { scenario = normalizeScenario(opts.scenario); u.demoScenario = scenario; }
  const focusSnapshot = src === "manual" ? captureActionFocus() : null;
  u.status = "checking";
  u.lastCheckedAt = now;
  u.cooldownUntil = Math.max(u.cooldownUntil || 0, now + updateCooldownMs());
  scheduleCooldownRefresh();
  if (!opts.noRender) refreshUpdateUI();
  else syncUpdateStatusDom();
  const delay = typeof opts.delayMs === "number" && opts.delayMs >= 0 ? opts.delayMs : updateCheckDelay();
  return new Promise(function (resolve) {
    updateCheckTimer = window.setTimeout(function () {
      updateCheckTimer = null;
      state.update.checkTimer = null;
      const status = SCENARIO_STATUS[scenario] || "failed";
      const finishedAt = Date.now();
      u.status = status;
      u.lastCheckedAt = finishedAt;
      u.cooldownUntil = Math.max(u.cooldownUntil || 0, finishedAt + updateCooldownMs());
      scheduleCooldownRefresh();
      const failed = status === "failed" || status === "rate_limited";
      if (src === "auto") u.lastAutoCheckFailed = failed;
      else if (!failed) u.lastAutoCheckFailed = false;
      if (status === "found") {
        if (src === "auto") {
          const version = u.foundVersion || "0.3.0";
          const notified = Array.isArray(u.notifiedVersions) ? u.notifiedVersions : [];
          if (notified.indexOf(version) < 0) {
            u.notifiedVersions = notified.concat([version]);
            showUpdateToast(version);
          }
        }
      } else if (src === "manual" && failed) {
        showToast(status === "rate_limited" ? "检查更新失败：GitHub API 暂时限流（演示），请稍后重试或直接打开 Releases。" : "检查更新失败：未能连接 GitHub Releases（演示），可稍后重试或直接打开 Releases。", "warning");
      }
      if (!opts.noRender) refreshUpdateUI(focusSnapshot); else syncUpdateStatusDom();
      resolve(status);
    }, delay);
    state.update.checkTimer = updateCheckTimer;
  });
}
function syncScenarioFromDom(platform) {
  const sel = byId((platform === "app" ? "app" : "pc") + "-update-scenario");
  if (sel && typeof sel.value === "string") state.update.demoScenario = normalizeScenario(sel.value);
}
function viewUpdateCard(platform) {
  const plat = platform === "app" ? "app" : "pc";
  dismissToastsByKey("update-found");
  if (plat === "pc") {
    const pc = state.pc;
    if (pc.orderEditing && (pc.orderDraftDirty || pc.orderConfirm)) {
      showToast("请先保存或放弃正在编辑的歌曲顺序，再查看更新说明。", "info");
      return;
    }
    pc.orderEditing = false; pc.orderDraft = []; pc.orderDraftDirty = false; pc.orderConfirm = false;
    pc.modal = null; pc.tagConfirm = false; pc.tagDraft = null; pc.aboutDoc = null;
    pc.playlistPicker = null; pc.playlistAdd = null; pc.playlistForm = null; pc.playlistFormConfirm = false; pc.playlistRemoveConfirm = null; pc.playlistDeleteId = null;
    resetPlaylistTransient(pc);
    pc.menuOpen = false; pc.queueOpen = false; pc.nowPlayingOpen = false; pc.nowPlayingAnimate = false;
    pc.albumId = null; pc.search = ""; pc.view = "settings";
    renderPC(false);
    scrollUpdateCardIntoView("pc");
  } else {
    const app = state.app;
    app.modal = null; app.tagDraft = null; app.tagConfirm = false; app.trackMenuId = null; app.aboutDoc = null;
    app.playlistForm = null; app.playlistFormConfirm = false; app.playlistAdd = null; app.playlistRemoveConfirm = null; app.playlistDeleteId = null;
    resetPlaylistTransient(app);
    app.screen = "tabs"; app.collection = null; app.search = ""; app.tab = "settings";
    renderApp(false);
    scrollUpdateCardIntoView("app");
  }
}
function scrollUpdateCardIntoView(platform) {
  const run = function () {
    const host = platform === "app" ? byId("app-screen") : byId("pc-app");
    if (!host) return;
    const card = qs(".update-card", host);
    if (!card) return;
    try { card.scrollIntoView({ behavior: prefersReducedMotion() ? "auto" : "smooth", block: "center" }); } catch (e) { card.scrollIntoView(); }
    const target = qs('[data-action="update-check"]:not([disabled])', card) || card;
    if (target === card && !card.hasAttribute("tabindex")) card.setAttribute("tabindex", "-1");
    focusElement(target);
  };
  if (typeof window.requestAnimationFrame === "function") window.requestAnimationFrame(run); else window.setTimeout(run, 0);
}

/* ---------- 渲染包装与自动定位 ---------- */
function renderPC(keepScroll) {
  if (state.pc.menuOpen && window.innerWidth > 760) state.pc.menuOpen = false;
  const demoRoot = byId("pc-app");
  const demoMap = demoRoot ? captureDemoDetails(demoRoot) : null;
  PM.renderPC(keepScroll);
  if (demoRoot && demoMap) restoreDemoDetails(demoRoot, demoMap);
  if (state.pc.nowPlayingAnimate) state.pc.nowPlayingAnimate = false;
  positionToastRegion();
  syncUpdateStatusDom();
  maybeAutoLocate("pc");
}
function renderApp(keepScroll) {
  const demoRoot = byId("app-screen");
  const demoMap = demoRoot ? captureDemoDetails(demoRoot) : null;
  PM.renderApp(keepScroll);
  if (demoRoot && demoMap) restoreDemoDetails(demoRoot, demoMap);
  positionToastRegion();
  syncUpdateStatusDom();
  maybeAutoLocate("app");
}
function renderIfActive(platform, keepScroll) {
  if (state.platform !== platform) return;
  if (platform === "app") renderApp(keepScroll); else renderPC(keepScroll);
}
function refreshPcModalRoot() {
  const root = byId("pc-modal-root");
  if (root && typeof PM.pcModalHtml === "function") { replaceHtmlKeepDemo(root, PM.pcModalHtml()); return true; }
  return false;
}
function renderPcModalOnly() {
  if (refreshPcModalRoot()) { focusDialog("pc"); return true; }
  renderPC(true);
  focusDialog("pc");
  return false;
}
function refreshPcMain() {
  if (typeof PM.pcRenderMainOnly === "function") { PM.pcRenderMainOnly(); return true; }
  renderPC(true);
  return false;
}
function refreshAppModalLayer() {
  const layer = byId("app-modal-layer");
  if (layer && typeof PM.appModalHtml === "function") { replaceHtmlKeepDemo(layer, PM.appModalHtml()); return true; }
  return false;
}
function syncProtoBar() {
  document.body.dataset.platform = state.platform;
  document.documentElement.dataset.theme = state.theme;
  qsa("[data-proto-platform]").forEach(function (button) {
    button.setAttribute("aria-pressed", button.dataset.protoPlatform === state.platform ? "true" : "false");
  });
  const themeButton = byId("proto-theme");
  if (themeButton) {
    themeButton.innerHTML = icon(state.theme === "dark" ? "moon" : "sun") + "<span>" + (state.theme === "dark" ? "深色" : "浅色") + "</span>";
    themeButton.setAttribute("aria-label", state.theme === "dark" ? "切换为浅色外观" : "切换为深色外观");
  }
}
function switchPlatform(platform) {
  if (platform !== "pc" && platform !== "app") return;
  if (state.platform === platform) return;
  state.platform = platform;
  if (platform !== "pc") state.pc.menuOpen = false;
  syncProtoBar();
  if (platform === "app") renderApp(false); else renderPC(false);
}
function applyTheme(theme) {
  state.theme = theme;
  syncProtoBar();
  if (state.platform === "app") renderApp(true); else renderPC(true);
}
function toggleTheme() { applyTheme(state.theme === "dark" ? "light" : "dark"); }

/* ---------- 所有歌曲：自动定位与跟随 ---------- */
function allTracksActive(platform) {
  if (platform === "app") {
    const app = state.app;
    return app.tab === "library" && app.source === "remote" && app.remoteView === "tracks" && !String(app.search || "").trim();
  }
  const pc = state.pc;
  return pc.view === "allTracks" && !String(pc.search || "").trim();
}
function findCurrentRow(platform) {
  const root = byId(platform === "app" ? "app-all-tracks-list" : "pc-all-songs-list");
  if (!root) return null;
  return root.querySelector('[data-current-row="' + platform + '"]');
}
function findScrollParent(node) {
  let el = node.parentElement;
  while (el && el !== document.body && el !== document.documentElement) {
    const style = window.getComputedStyle(el);
    const oy = style.overflowY;
    if ((oy === "auto" || oy === "scroll" || oy === "overlay") && el.scrollHeight > el.clientHeight + 2) return el;
    el = el.parentElement;
  }
  return null;
}
function scrollRowToCenter(platform, row, smooth) {
  if (!row) return false;
  const behavior = smooth && !prefersReducedMotion() ? "smooth" : "auto";
  const scroller = findScrollParent(row);
  const guard = behavior === "smooth" ? 1000 : 220;
  if (platform === "app") appAutoScrollUntil = Date.now() + guard; else pcAutoScrollUntil = Date.now() + guard;
  if (scroller) {
    const rowRect = row.getBoundingClientRect();
    const scrollerRect = scroller.getBoundingClientRect();
    const raw = scroller.scrollTop + (rowRect.top + rowRect.height / 2) - (scrollerRect.top + scrollerRect.height / 2);
    const max = Math.max(0, scroller.scrollHeight - scroller.clientHeight);
    const top = clamp(raw, 0, max);
    try { scroller.scrollTo({ top: top, behavior: behavior }); } catch (e) { scroller.scrollTop = top; }
    return true;
  }
  const rowRect = row.getBoundingClientRect();
  const doc = document.documentElement;
  const max = Math.max(0, doc.scrollHeight - window.innerHeight);
  const top = clamp(window.scrollY + rowRect.top + rowRect.height / 2 - window.innerHeight / 2, 0, max);
  try { window.scrollTo({ top: top, behavior: behavior }); } catch (e2) { window.scrollTo(0, top); }
  return true;
}
function maybeAutoLocate(platform) {
  const st = platform === "app" ? state.app : state.pc;
  const loc = locateState[platform];
  if (!allTracksActive(platform)) { loc.active = false; loc.trackId = null; return; }
  const justEntered = !loc.active;
  loc.active = true;
  const player = PM.player(platform);
  const current = player.queue.length ? PM.currentTrack(platform) : null;
  const id = current ? current.id : null;
  if (!id) { loc.trackId = null; return; }
  if (!st.allSongsFollow || (platform === "pc" && state.pc.orderEditing)) { loc.trackId = id; return; }
  if (!justEntered && loc.trackId === id) return;
  const row = findCurrentRow(platform);
  if (!row) return;
  loc.trackId = id;
  scrollRowToCenter(platform, row, true);
}
function pauseFollow(platform) {
  const st = platform === "app" ? state.app : state.pc;
  if (st.allSongsFollow !== false) st.allSongsFollow = false;
}
function locateMissingReason(platform) {
  const player = PM.player(platform);
  if (!player.queue.length || !PM.currentTrack(platform)) return "播放队列为空，没有可定位的当前歌曲。";
  if (platform === "app") {
    const app = state.app;
    const cur = PM.currentTrack("app");
    if (!app.connected) return "未连接电脑，无法在电脑曲库中定位当前歌曲。";
    if (app.tab !== "library" || app.source !== "remote" || app.remoteView !== "tracks") return "请先进入“电脑曲库 → 所有曲目”再定位当前歌曲。";
    if (String(app.search || "").trim()) return "当前有搜索筛选，清除搜索后才能定位当前歌曲。";
    if (cur && cur.local) return "正在播放的是本机歌曲，不在电脑曲库的“所有曲目”列表中。";
    return "当前歌曲不在电脑曲库列表中，无法定位。";
  }
  const pc = state.pc;
  if (pc.view !== "allTracks") return "请先进入“所有歌曲”列表再定位当前歌曲。";
  if (String(pc.search || "").trim()) return "当前有搜索筛选，清除搜索后才能定位当前歌曲。";
  return "当前歌曲不在“所有歌曲”列表中，无法定位。";
}
function locateCurrent(platform) {
  const st = platform === "app" ? state.app : state.pc;
  const player = PM.player(platform);
  let reason = "";
  if (!player.queue.length || !PM.currentTrack(platform)) reason = "播放队列为空，没有可定位的当前歌曲。";
  else if (!allTracksActive(platform)) reason = locateMissingReason(platform);
  if (reason) {
    st.allSongsFollow = false;
    showToast(reason, "info");
    return false;
  }
  const row = findCurrentRow(platform);
  if (!row) {
    st.allSongsFollow = false;
    showToast(locateMissingReason(platform), "info");
    return false;
  }
  st.allSongsFollow = true;
  const current = PM.currentTrack(platform);
  locateState[platform].active = true;
  locateState[platform].trackId = current ? current.id : null;
  scrollRowToCenter(platform, row, true);
  return true;
}
function isRowInteractionTarget(target, platform) {
  if (!target || !target.closest) return false;
  return !!target.closest(platform === "app" ? "#app-all-tracks-list" : "#pc-all-songs-list");
}
function isListScrollerTarget(target, platform) {
  if (!target || target.nodeType !== 1) return false;
  const listId = platform === "app" ? "app-all-tracks-list" : "pc-all-songs-list";
  if (platform === "app" && target.closest && target.closest("#pc-app")) return false;
  if (platform === "pc" && target.closest && target.closest("#app-screen")) return false;
  if (target.id === listId) return true;
  if (target.closest && target.closest("#" + listId)) return true;
  return !!(target.querySelector && target.querySelector("#" + listId));
}
function onUserListInput(event) {
  const target = event.target;
  if (!target || !target.closest) return;
  if (isRowInteractionTarget(target, "pc")) pauseFollow("pc");
  else if (isRowInteractionTarget(target, "app")) pauseFollow("app");
}
function onAnyScroll(event) {
  const target = event.target;
  if (!target || target.nodeType !== 1) return;
  if (isListScrollerTarget(target, "pc")) { if (Date.now() >= pcAutoScrollUntil) pauseFollow("pc"); }
  else if (isListScrollerTarget(target, "app")) { if (Date.now() >= appAutoScrollUntil) pauseFollow("app"); }
}

/* ---------- 播放、队列与四选一播放模式 ---------- */
function canPlayApp(track) {
  if (!track) return false;
  if (state.app.connected) return true;
  if (track.local) return true;
  return !!(track.albumId && state.app.downloads.indexOf(track.albumId) >= 0);
}
function resetShuffleHistory(player) {
  if (player.playMode === "shuffle" && player.queue.length && player.index >= 0 && player.index < player.queue.length) player.shuffleHistory = [player.index];
  else player.shuffleHistory = [];
}
function normalizeShuffleHistory(player) {
  if (player.playMode !== "shuffle") { if (!Array.isArray(player.shuffleHistory)) player.shuffleHistory = []; return; }
  const n = player.queue.length;
  if (!n) { player.shuffleHistory = []; return; }
  if (player.index < 0 || player.index >= n) player.index = 0;
  const raw = Array.isArray(player.shuffleHistory) ? player.shuffleHistory : [];
  const clean = [];
  raw.forEach(function (idx) { if (typeof idx === "number" && idx >= 0 && idx < n && clean.indexOf(idx) < 0) clean.push(idx); });
  const at = clean.indexOf(player.index);
  if (at < 0) clean.push(player.index);
  else if (at < clean.length - 1) clean.length = at + 1;
  player.shuffleHistory = clean;
}
function setPlayMode(platform, mode) {
  if (!PM.playModes[mode]) return false;
  const player = PM.player(platform);
  if (player.playMode === mode) return false;
  player.playMode = mode;
  if (mode === "shuffle") {
    if (player.queue.length) {
      if (player.index < 0 || player.index >= player.queue.length) player.index = 0;
      player.shuffleHistory = [player.index];
    } else player.shuffleHistory = [];
  } else player.shuffleHistory = [];
  return true;
}
function startTrack(platform, trackId, context) {
  const track = PM.getTrack(trackId);
  if (!track) return false;
  if (platform === "app" && !canPlayApp(track)) { showToast("未连接电脑，且这首歌没有离线下载", "warning"); return false; }
  let queue = PM.resolveQueueIds(context, platform).filter(function (id) { return !!PM.getTrack(id); });
  let index = queue.indexOf(trackId);
  if (index < 0) { queue = [trackId]; index = 0; }
  const player = PM.player(platform);
  player.queue = queue;
  player.index = index;
  player.playing = true;
  player.progress = 0;
  resetShuffleHistory(player);
  PM.remember(trackId);
  renderIfActive(platform, true);
  return true;
}
function startAlbum(platform, albumId) {
  const tracks = PM.albumTracks(albumId);
  if (!tracks.length) return;
  let first = tracks[0];
  if (platform === "app") first = tracks.filter(canPlayApp)[0] || null;
  if (!first) { showToast("未连接电脑，这张专辑没有离线下载", "warning"); return; }
  if (startTrack(platform, first.id, (platform === "app" ? "app-album:" : "album:") + albumId)) {
    if (platform === "app" && state.app.modal === "album") closeAppModal();
  }
}
function startPlaylist(platform, playlistId) {
  const playlist = findPlaylist(playlistId);
  if (!playlist) return;
  const tracks = playlist.trackIds.map(function (id) { return PM.getTrack(id); }).filter(Boolean);
  if (!tracks.length) { showToast("这张歌单还没有歌曲", "info"); return; }
  let first = tracks[0];
  if (platform === "app") first = tracks.filter(canPlayApp)[0] || null;
  if (!first) { showToast("未连接电脑，这张歌单里没有可离线播放的歌曲", "warning"); return; }
  if (startTrack(platform, first.id, (platform === "app" ? "app-playlist:" : "playlist:") + playlistId)) {
    if (platform === "app" && state.app.modal === "playlist") closeAppModal();
  }
}
function playIndex(platform, index) {
  const player = PM.player(platform);
  const queue = player.queue;
  if (!(index >= 0 && index < queue.length)) return false;
  const track = PM.getTrack(queue[index]);
  player.index = index;
  player.progress = 0;
  player.playing = true;
  if (track) PM.remember(track.id);
  renderIfActive(platform, true);
  return true;
}
function stopAtEnd(platform) {
  const player = PM.player(platform);
  player.playing = false;
  player.progress = 0;
  renderIfActive(platform, true);
}
function playableAt(platform, index) {
  const player = PM.player(platform);
  const track = PM.getTrack(player.queue[index]);
  if (!track) return false;
  return platform === "pc" || canPlayApp(track);
}
function advance(platform, direction, auto) {
  const player = PM.player(platform);
  const queue = player.queue;
  const n = queue.length;
  if (!n) return;
  if (player.index < 0 || player.index >= n) player.index = 0;
  const mode = PM.playMode(platform);
  const dir = direction < 0 ? -1 : 1;
  const app = platform === "app";
  if (mode === "shuffle") {
    normalizeShuffleHistory(player);
    const history = player.shuffleHistory;
    if (!auto && dir < 0) {
      while (history.length > 1) {
        const target = history[history.length - 2];
        history.pop();
        if (playableAt(platform, target)) { playIndex(platform, target); return; }
      }
      return; // 无历史可回退：no-op
    }
    const visited = {};
    history.forEach(function (idx) { visited[idx] = true; });
    let candidates = [];
    for (let i = 0; i < n; i++) { if (i !== player.index && !visited[i] && playableAt(platform, i)) candidates.push(i); }
    let freshRound = false;
    if (!candidates.length) {
      for (let j = 0; j < n; j++) { if (j !== player.index && playableAt(platform, j)) candidates.push(j); }
      freshRound = candidates.length > 0;
    }
    if (!candidates.length) {
      if (!auto) return;
      if (playableAt(platform, player.index)) {
        player.progress = 0;
        player.playing = true;
        renderIfActive(platform, true);
      } else stopAtEnd(platform);
      return;
    }
    const pick = candidates[Math.floor(Math.random() * candidates.length)];
    if (freshRound) player.shuffleHistory = [player.index, pick];
    else history.push(pick);
    playIndex(platform, pick);
    return;
  }
  if (mode === "sequential") {
    if (auto) {
      for (let i = player.index + 1; i < n; i++) { if (playableAt(platform, i)) { playIndex(platform, i); return; } }
      stopAtEnd(platform);
      return;
    }
    if (dir > 0) {
      for (let i = player.index + 1; i < n; i++) { if (playableAt(platform, i)) { playIndex(platform, i); return; } }
      if (app) showToast("后面没有可离线播放的歌曲", "info");
      return;
    }
    for (let i = player.index - 1; i >= 0; i--) { if (playableAt(platform, i)) { playIndex(platform, i); return; } }
    if (app) showToast("前面没有可离线播放的歌曲", "info");
    return;
  }
  // repeatAll / repeatOne
  if (auto && mode === "repeatOne") {
    if (app && !playableAt(platform, player.index)) { stopAtEnd(platform); return; }
    player.progress = 0;
    player.playing = true;
    renderIfActive(platform, true);
    return;
  }
  if (auto) {
    // repeatAll 自动：向后找可播放曲目并回绕；整队仅当前可播时重播当前
    for (let step = 1; step < n; step++) {
      const i = (player.index + step) % n;
      if (playableAt(platform, i)) { playIndex(platform, i); return; }
    }
    if (playableAt(platform, player.index)) {
      player.progress = 0;
      player.playing = true;
      renderIfActive(platform, true);
    } else stopAtEnd(platform);
    return;
  }
  // 手动上一首/下一首：列表循环语义（单曲循环同样按列表循环切歌）
  for (let step = 1; step < n; step++) {
    const i = ((player.index + dir * step) % n + n) % n;
    if (playableAt(platform, i)) { playIndex(platform, i); return; }
  }
  if (app) showToast(dir > 0 ? "下一首没有可离线播放的歌曲" : "上一首没有可离线播放的歌曲", "info");
}
function manualSkip(platform, dir) {
  const player = PM.player(platform);
  normalizeShuffleHistory(player);
  if (!player.queue.length) return;
  if (dir < 0) { if (!PM.canPrev(platform)) return; } else if (!PM.canNext(platform)) return;
  advance(platform, dir, false);
}
function togglePlay(platform) {
  const player = PM.player(platform);
  if (!player.queue.length || !PM.currentTrack(platform)) { showToast("播放队列为空，请先从曲库播放一首歌", "info"); return; }
  const track = PM.currentTrack(platform);
  if (!player.playing && platform === "app" && !canPlayApp(track)) { showToast("未连接电脑，且这首歌没有离线下载", "warning"); return; }
  player.playing = !player.playing;
  renderIfActive(platform, true);
}
function queueRemove(platform, index) {
  const player = PM.player(platform);
  const queue = player.queue;
  if (!(index >= 0 && index < queue.length)) return;
  const currentId = queue[player.index];
  queue.splice(index, 1);
  if (!queue.length) {
    player.index = 0; player.progress = 0; player.playing = false; player.shuffleHistory = [];
    renderIfActive(platform, true);
    return;
  }
  const newCurrent = queue.indexOf(currentId);
  if (newCurrent >= 0) player.index = newCurrent;
  else {
    player.index = Math.min(index, queue.length - 1);
    player.progress = 0;
    const target = PM.getTrack(queue[player.index]);
    if (player.playing && target) PM.remember(target.id);
  }
  if (player.playMode === "shuffle") player.shuffleHistory = [player.index]; else player.shuffleHistory = [];
  renderIfActive(platform, true);
}
function queueMove(platform, index, delta) {
  const player = PM.player(platform);
  const queue = player.queue;
  const target = index + delta;
  if (!(index >= 0 && index < queue.length) || !(target >= 0 && target < queue.length)) return;
  const currentId = queue[player.index];
  const temp = queue[index];
  queue[index] = queue[target];
  queue[target] = temp;
  player.index = Math.max(0, queue.indexOf(currentId));
  if (player.playMode === "shuffle") player.shuffleHistory = [player.index]; else player.shuffleHistory = [];
  renderIfActive(platform, true);
}
function queueClear(platform) {
  const player = PM.player(platform);
  const queue = player.queue;
  if (!queue.length) { showToast("播放队列为空", "info"); return; }
  if (queue.length <= 1) { showToast("队列中只有当前歌曲", "info"); return; }
  const currentId = queue[Math.max(0, Math.min(player.index, queue.length - 1))];
  player.queue = [currentId];
  player.index = 0;
  player.shuffleHistory = player.playMode === "shuffle" ? [0] : [];
  renderIfActive(platform, true);
  showToast("已清空队列，保留当前歌曲");
}
function queueAppend(platform, ids, toastMessage) {
  const player = PM.player(platform);
  const wasEmpty = !player.queue.length;
  let added = 0;
  (ids || []).forEach(function (id) { if (PM.getTrack(id) && player.queue.indexOf(id) < 0) { player.queue.push(id); added += 1; } });
  if (!added) { showToast(platform === "app" ? "没有可加入队列的歌曲" : "歌曲已在播放队列中", "info"); return; }
  if (wasEmpty) {
    player.index = 0; player.progress = 0;
    if (player.playMode === "shuffle") player.shuffleHistory = [0]; else player.shuffleHistory = [];
  } else if (player.playMode === "shuffle") normalizeShuffleHistory(player);
  renderIfActive(platform, true);
  showToast(toastMessage || "已加入播放队列");
}
function playQueueIndex(platform, index) {
  const player = PM.player(platform);
  const queue = player.queue;
  if (!(index >= 0 && index < queue.length)) return;
  const target = PM.getTrack(queue[index]);
  if (!target) return;
  if (platform === "app" && !canPlayApp(target)) { showToast("未连接电脑，且这首歌没有离线下载", "warning"); return; }
  player.index = index;
  player.progress = 0;
  player.playing = true;
  resetShuffleHistory(player);
  PM.remember(target.id);
  renderIfActive(platform, true);
}
function queueScope(platform) {
  const host = platformHost(platform);
  if (platform === "app") return qs(".queue-sheet", host) || qs('.sheet [aria-labelledby="app-queue-title"]', host) || host;
  return qs(".queue-panel", host) || host;
}
function focusQueueClose(platform) {
  const scope = queueScope(platform);
  const target = platform === "app"
    ? qs('.sheet-head [data-action="app-close-modal"]', scope)
    : qs('[data-action="pc-toggle-queue"]', platformHost(platform));
  focusElement(target);
}
function focusQueueRow(platform, index) {
  const scope = queueScope(platform);
  const rows = qsa(".queue-item", scope);
  let target = rows.filter(function (row) { return Number(row.dataset.index) === index; })[0];
  if (!target) target = rows[Math.min(index, rows.length - 1)] || rows[0] || null;
  if (!target) target = platform === "app" ? qs('[data-action="app-close-modal"]', scope) : qs('[data-action="pc-toggle-queue"]', platformHost(platform));
  focusElement(target);
}
function focusQueueMove(platform, trackId, action) {
  const scope = queueScope(platform);
  const tools = qsa(".queue-tool, [data-action]", scope).filter(function (b) { return b.dataset.track === trackId; });
  let target = tools.filter(function (b) { return b.dataset.action === action && !b.disabled; })[0] || tools.filter(function (b) { return !b.disabled; })[0];
  if (!target) target = tools[0] || null;
  if (target) focusElement(target); else focusQueueClose(platform);
}
function openPcPlayer() {
  if (!state.pc.player.queue.length || !PM.currentTrack("pc")) { showToast("播放队列为空，先从曲库播放一首歌", "info"); return; }
  pcPlayerOpener = captureActionFocus() || pcPlayerOpener;
  state.pc.nowPlayingOpen = true;
  state.pc.queueOpen = false;
  state.pc.menuOpen = false;
  state.pc.nowPlayingAnimate = true;
  renderPC(true);
  focusDialog("pc");
}
function closePcPlayer() {
  state.pc.nowPlayingOpen = false;
  state.pc.nowPlayingAnimate = false;
  renderPC(true);
  const opener = pcPlayerOpener;
  pcPlayerOpener = null;
  if (!restoreActionFocus(opener, "pc")) {
    const fallback = qs('#pc-app [data-action="pc-open-player"]');
    focusElement(fallback);
  }
}
function openAppPlayer() {
  if (!state.app.player.queue.length || !PM.currentTrack("app")) { showToast("播放队列为空，先从曲库播放一首歌", "info"); return; }
  appPlayerOpener = captureActionFocus() || appPlayerOpener;
  state.app.screen = "player";
  renderApp(false);
  const closeButton = qs('#app-screen [data-action="app-close-player"]');
  if (!focusElement(closeButton)) focusDialog("app");
}
function closeAppPlayer() {
  state.app.screen = "tabs";
  state.app.modal = null;
  state.app.tagDraft = null;
  state.app.tagConfirm = false;
  renderApp(false);
  const opener = appPlayerOpener;
  appPlayerOpener = null;
  if (!restoreActionFocus(opener, "app")) {
    const fallback = qs('#app-screen [data-action="app-open-player"]');
    focusElement(fallback);
  }
}
function pcSetPlayMode(mode) {
  if (!PM.playModes[mode]) return;
  setPlayMode("pc", mode);
  if (state.pc.modal === "play-mode") {
    state.pc.modal = null;
    renderPC(true);
    const opener = pcModalOpener;
    pcModalOpener = null;
    restoreActionFocus(opener, "pc");
  } else renderPC(true);
}
function appSetPlayMode(mode) {
  if (!PM.playModes[mode]) return;
  setPlayMode("app", mode);
  if (state.app.modal === "play-mode") {
    state.app.modal = null;
    renderApp(true);
    const opener = appModalOpener;
    appModalOpener = null;
    restoreActionFocus(opener, "app");
  } else renderApp(true);
}

/* ---------- 收藏：局部同步，不重挂载播放页 ---------- */
function updateFavCountDom() {
  const pcCount = PM.tracks.filter(function (t) { return state.favorites.has(t.id); }).length;
  const appCount = PM.allTracks.filter(function (t) { return state.favorites.has(t.id); }).length;
  qsa("[data-fav-count]").forEach(function (el) {
    const scope = el.getAttribute("data-fav-count");
    let count = pcCount;
    if (scope === "app") count = appCount;
    else if (scope === "pc") count = pcCount;
    else if (el.closest && el.closest("#app-screen")) count = appCount;
    el.textContent = String(count);
  });
}
function patchFavoriteDom(trackId) {
  const track = PM.getTrack(trackId);
  if (!track) return;
  const fav = state.favorites.has(trackId);
  const label = (fav ? "取消收藏 " : "收藏 ") + track.title;
  qsa("[data-fav-track]").forEach(function (btn) {
    if (btn.getAttribute("data-fav-track") !== trackId) return;
    btn.classList.toggle("is-active", fav);
    btn.setAttribute("aria-pressed", fav ? "true" : "false");
    btn.setAttribute("aria-label", label);
    const use = btn.querySelector("svg.icon use, use");
    if (use) {
      use.setAttribute("href", "#i-" + (fav ? "heart-fill" : "heart"));
      if (use.getAttribute("xlink:href") !== null) use.setAttribute("xlink:href", "#i-" + (fav ? "heart-fill" : "heart"));
    } else if (btn.tagName === "BUTTON" || btn.getAttribute("role") === "button") {
      if (!String(btn.textContent || "").trim()) btn.innerHTML = icon(fav ? "heart-fill" : "heart");
    }
  });
  updateFavCountDom();
}
function handleFavorite(platform, el) {
  const trackId = el && el.dataset ? el.dataset.track : "";
  if (!trackId || !PM.getTrack(trackId)) return;
  PM.toggleFavorite(trackId);
  patchFavoriteDom(trackId);
  if (state.platform !== platform) return;
  if (platform === "pc") {
    const pc = state.pc;
    if (pc.view === "favorites" && !String(pc.search || "").trim() && !pc.nowPlayingOpen && !pc.modal && !pc.tagConfirm) {
      const activeBefore = document.activeElement;
      if (typeof PM.pcRenderMainOnly === "function") PM.pcRenderMainOnly(); else renderPC(true);
      maybeAutoLocate("pc");
      if (activeBefore && !document.contains(activeBefore)) {
        const firstFav = qs('#pc-content [data-fav-track], #pc-content [data-action="pc-toggle-fav"]');
        if (firstFav) focusElement(firstFav);
      }
    }
    return;
  }
  const app = state.app;
  if (app.screen !== "tabs") return;
  if (app.modal === "collection" && app.collection === "favorites") {
    if (!refreshAppModalLayer()) { renderApp(true); focusDialog("app"); }
    return;
  }
  if (!app.modal && app.tab === "mine") renderApp(true);
}

/* ---------- PC 弹窗基础与 PC 标签 ---------- */
function preparePcTagDraft(trackId) {
  const track = PM.getTrack(trackId);
  if (!track) return;
  state.pc.tagDraft = {
    trackId: trackId, title: track.title || "", artist: track.artist || "", album: track.album || "",
    year: String(track.year == null ? "" : track.year), genre: track.genre || "",
    trackNo: String(track.trackNo == null ? "" : track.trackNo), lyrics: track.lyrics || "",
    coverPreview: track.coverImage || null, baseVersion: track.metadataVersion || 1, coverDirty: false
  };
}
function openPcModal(modal, extra) {
  const pc = state.pc;
  pcModalOpener = captureActionFocus() || pcModalOpener;
  pc.modal = modal;
  if (modal === "pair") pc.queueOpen = false;
  if (modal === "tag") {
    if (typeof PM.pcPrepareTagDraft === "function") PM.pcPrepareTagDraft(extra);
    else preparePcTagDraft(extra);
    const track = PM.getTrack(extra);
    if (pc.tagDraft && track) {
      if (pc.tagDraft.coverPreview == null && track.coverImage) pc.tagDraft.coverPreview = track.coverImage;
      if (typeof pc.tagDraft.coverDirty === "undefined") pc.tagDraft.coverDirty = false;
      if (typeof pc.tagDraft.baseVersion === "undefined") pc.tagDraft.baseVersion = track.metadataVersion || 1;
    }
    pc.tagDirty = false;
    pc.tagConfirm = false;
    tagReturnFocusId = null;
  }
  if (modal === "about-doc" && extra) pc.aboutDoc = extra;
  if (modal === "playlist-form") pc.playlistFormConfirm = false;
  renderPC(true);
  focusDialog("pc");
}
function syncPcTagDraftFromDom() {
  const draft = state.pc.tagDraft;
  if (!draft) return;
  let found = false;
  Object.keys(PC_TAG_FIELDS).forEach(function (id) {
    const el = byId(id);
    if (el) { draft[PC_TAG_FIELDS[id]] = el.value; found = true; }
  });
  return found;
}
function focusTagReturn() {
  const field = tagReturnFocusId ? byId(tagReturnFocusId) : null;
  if (field && !field.disabled) { focusElement(field); return; }
  const fallback = qs("#tag-title") || qs('#pc-modal-root [data-autofocus]') || qs('#pc-modal-root input:not([disabled]), #pc-modal-root textarea:not([disabled])');
  if (!focusElement(fallback)) focusDialog("pc");
}
function parseTagNumber(value) {
  const text = String(value == null ? "" : value).trim();
  if (!text) return { empty: true, value: null };
  if (!/^[0-9]+$/.test(text)) return { empty: false, value: NaN };
  return { empty: false, value: parseInt(text, 10) };
}
function savePcTag() {
  const pc = state.pc;
  const draft = pc.tagDraft;
  if (!draft) return;
  syncPcTagDraftFromDom();
  const track = PM.getTrack(draft.trackId);
  if (!track) return;
  if (!track.writable) { showToast((track.writableReason || "这首歌的标签只读，无法保存") + "（未保存）", "warning"); return; }
  const title = String(draft.title || "").trim();
  if (!title) { showToast("标题不能为空，未保存", "warning"); tagReturnFocusId = "tag-title"; focusTagReturn(); return; }
  const yearParsed = parseTagNumber(draft.year);
  if (!yearParsed.empty && (isNaN(yearParsed.value) || yearParsed.value < 0 || yearParsed.value > 9999)) { showToast("年份应为 0–9999 的整数，未保存", "warning"); tagReturnFocusId = "tag-year"; focusTagReturn(); return; }
  const noParsed = parseTagNumber(draft.trackNo);
  if (!noParsed.empty && (isNaN(noParsed.value) || noParsed.value < 1 || noParsed.value > 999)) { showToast("音轨号应为 1–999 的整数，未保存", "warning"); tagReturnFocusId = "tag-trackno"; focusTagReturn(); return; }
  track.title = title;
  track.artist = String(draft.artist || "").trim();
  track.album = String(draft.album || "").trim();
  track.genre = String(draft.genre || "").trim();
  track.year = yearParsed.empty ? track.year : yearParsed.value;
  track.trackNo = noParsed.empty ? track.trackNo : noParsed.value;
  const lyricText = String(draft.lyrics || "").trim();
  track.lyrics = lyricText;
  if (lyricText) track.lyricsSource = "内嵌 LRC · 已编辑"; else track.lyricsSource = null;
  if (draft.coverDirty) track.coverImage = draft.coverPreview || null;
  track.metadataVersion = (track.metadataVersion || 1) + 1;
  track.updatedAt = Date.now();
  pc.tagDirty = false;
  pc.tagConfirm = false;
  closePcModalNow("tag");
  showToast("歌曲信息已保存（演示）");
}
function clearPcModalState(modal) {
  const pc = state.pc;
  if (modal === "tag") { pc.tagDraft = null; pc.tagDirty = false; pc.tagConfirm = false; tagReturnFocusId = null; }
  else if (modal === "playlist-form") { pc.playlistForm = null; pc.playlistFormConfirm = false; }
  else if (modal === "playlist-add") { pc.playlistAdd = null; }
  else if (modal === "playlist-delete") { pc.playlistDeleteId = null; }
  else if (modal === "playlist-pick") { pc.playlistPicker = null; }
  else if (modal === "upload-dir") { pc.uploadDirDraft = null; }
  else if (modal === "output") { pc.outputDialog.error = null; pc.outputReturnModal = null; }
  else if (modal === "about-doc") { pc.aboutDoc = null; }
}
function closePcModalNow(modal) {
  const pc = state.pc;
  if (modal === "output" && pc.outputReturnModal === "eq") {
    pc.modal = "eq";
    pc.outputReturnModal = null;
    pc.outputDialog.error = null;
    renderPC(true);
    focusDialog("pc");
    return;
  }
  clearPcModalState(modal);
  pc.modal = null;
  renderPC(true);
  const opener = pcModalOpener;
  pcModalOpener = null;
  restoreActionFocus(opener, "pc");
}
function requestClosePcModal() {
  const pc = state.pc;
  if (pc.tagConfirm) { pc.tagConfirm = false; renderPC(true); focusTagReturn(); return; }
  if (pc.playlistFormConfirm) { pc.playlistFormConfirm = false; renderPC(true); focusFormReturn("pc"); return; }
  if (pc.orderConfirm) { pc.orderConfirm = false; renderPC(true); focusOrderReturn(); return; }
  if (pc.playlistRemoveConfirm) { pc.playlistRemoveConfirm = null; renderPC(true); return; }
  const modal = pc.modal;
  if (!modal) return;
  if (modal === "tag") {
    syncPcTagDraftFromDom();
    if (pc.tagDirty) { pc.tagConfirm = true; renderPC(true); focusDialog("pc"); return; }
    closePcModalNow("tag");
    return;
  }
  if (modal === "playlist-form") {
    syncPlaylistFormFromDom("pc");
    if (pc.playlistForm && pc.playlistForm.dirty) { pc.playlistFormConfirm = true; renderPC(true); focusDialog("pc"); return; }
    closePcModalNow("playlist-form");
    return;
  }
  closePcModalNow(modal);
}

/* ---------- PC 所有歌曲：排序、编辑顺序、拖拽、离开保护 ---------- */
function isOrderLeaveAction(action, el) {
  if (action === "pc-nav") return ((el && el.dataset && el.dataset.view) || "library") !== "allTracks";
  return ["pc-tab", "pc-album", "pc-playlist", "pc-toggle-menu", "pc-search-suggest", "pc-search-artist", "pc-clear-search", "pc-open-settings"].indexOf(action) >= 0;
}
function clearOrderEditing() {
  const pc = state.pc;
  pc.orderEditing = false;
  pc.orderDraft = [];
  pc.orderDraftDirty = false;
  pc.orderConfirm = false;
}
function guardOrderLeave(action, el, event) {
  const pc = state.pc;
  if (!pc.orderEditing || !isOrderLeaveAction(action, el)) return false;
  if (!pc.orderDraftDirty) { clearOrderEditing(); return false; }
  pendingOrderIntent = function () { handleAction(el, event); };
  pc.orderConfirm = true;
  renderPC(true);
  focusDialog("pc");
  return true;
}
function orderConditionsMet() {
  const pc = state.pc;
  return pc.view === "allTracks" && pc.songSort === "custom" && !String(pc.search || "").trim();
}
function focusOrderReturn() {
  const target = qs('#pc-app [data-action="pc-order-cancel"]') || qs('#pc-app [data-action="pc-order-save"]') || qs('#pc-app [data-action="pc-order-edit"]');
  focusElement(target);
}
function startOrderEditing() {
  const pc = state.pc;
  if (!orderConditionsMet()) {
    showToast(String(pc.search || "").trim() ? "搜索或筛选生效时不能编辑顺序；请先清除搜索。" : "仅可在“自定义顺序”下编辑顺序；请先把歌曲排序切回“自定义顺序”。", "info");
    return;
  }
  if (pc.orderEditing) return;
  pc.orderDraft = pc.manualOrder.slice();
  pc.orderEditing = true;
  pc.orderDraftDirty = false;
  pc.orderConfirm = false;
  pc.allSongsFollow = false;
  pendingOrderIntent = null;
  lastOrderRowFocus = null;
  renderPC(true);
  const handle = qs('#pc-all-songs-list [data-action="pc-order-down"]:not([disabled]), #pc-all-songs-list [data-action="pc-order-up"]:not([disabled]), #pc-all-songs-list [data-order-row] button:not([disabled]), #pc-all-songs-list [data-order-row], #pc-all-songs-list .pc-order-row');
  if (handle) focusElement(handle);
}
function saveOrderEditing() {
  const pc = state.pc;
  if (!pc.orderEditing) return;
  pendingOrderIntent = null;
  if (pc.orderDraftDirty) {
    const valid = {};
    PM.tracks.forEach(function (t) { valid[t.id] = true; });
    const seen = {};
    const merged = [];
    pc.orderDraft.concat(pc.manualOrder).concat(PM.tracks.map(function (t) { return t.id; })).forEach(function (id) {
      if (valid[id] && !seen[id]) { seen[id] = true; merged.push(id); }
    });
    pc.manualOrder = merged;
    pc.libraryRevision = (pc.libraryRevision || 1) + 1;
    clearOrderEditing();
    renderPC(true);
    focusElement(qs('#pc-app [data-action="pc-order-edit"]'));
    showToast("已保存新的自定义顺序");
  } else {
    clearOrderEditing();
    renderPC(true);
    focusElement(qs('#pc-app [data-action="pc-order-edit"]'));
  }
}
function cancelOrderEditing() {
  const pc = state.pc;
  if (!pc.orderEditing) return;
  if (pc.orderDraftDirty) {
    pc.orderConfirm = true;
    renderPC(true);
    focusDialog("pc");
    return;
  }
  pendingOrderIntent = null;
  clearOrderEditing();
  renderPC(true);
  focusElement(qs('#pc-app [data-action="pc-order-edit"]'));
}
function discardOrderEditingAndLeave() {
  const pc = state.pc;
  const intent = pendingOrderIntent;
  pendingOrderIntent = null;
  clearOrderEditing();
  dragSourceIndex = null;
  dragOverIndex = null;
  if (typeof intent === "function") { intent(); return; }
  renderPC(true);
  focusElement(qs('#pc-app [data-action="pc-order-edit"]'));
}
function focusOrderRow(index, kind) {
  const host = byId("pc-app");
  if (!host) return;
  const actions = ["pc-order-up", "pc-order-down", "pc-order-top", "pc-order-bottom"];
  function findOnRow(action) {
    let btn = host.querySelector('[data-action="' + action + '"][data-index="' + index + '"]');
    if (btn && !btn.disabled) return btn;
    const rows = qsa("[data-order-row], .pc-order-row", host);
    const row = rows.filter(function (r) { return Number(r.dataset.orderIndex) === index; })[0];
    if (row) { const b = row.querySelector('[data-action="' + action + '"]'); if (b && !b.disabled) return b; }
    return null;
  }
  let target = findOnRow("pc-order-" + kind);
  if (!target) { for (let i = 0; i < actions.length; i++) { target = findOnRow(actions[i]); if (target) break; } }
  if (!target) target = qs('#pc-app [data-action="pc-order-save"]');
  focusElement(target);
}
function orderMove(index, kind) {
  const pc = state.pc;
  if (!pc.orderEditing) return false;
  const draft = pc.orderDraft;
  if (!(index >= 0 && index < draft.length)) return false;
  let target = index;
  if (kind === "up") target = index - 1;
  else if (kind === "down") target = index + 1;
  else if (kind === "top") target = 0;
  else if (kind === "bottom") target = draft.length - 1;
  if (target === index || target < 0 || target >= draft.length) return false;
  const moved = draft.splice(index, 1)[0];
  draft.splice(target, 0, moved);
  pc.orderDraftDirty = true;
  renderPC(true);
  focusOrderRow(target, kind);
  return true;
}
function orderRowFromEvent(event) {
  const target = event.target;
  if (!target || !target.closest) return null;
  return target.closest("[data-order-row], .pc-order-row");
}
function orderRowIndex(row) {
  if (!row) return NaN;
  if (row.dataset && typeof row.dataset.orderIndex !== "undefined" && row.dataset.orderIndex !== "") return Number(row.dataset.orderIndex);
  const nested = row.querySelector ? row.querySelector("[data-order-index]") : null;
  if (nested && typeof nested.dataset.orderIndex !== "undefined") return Number(nested.dataset.orderIndex);
  return NaN;
}
function clearDragState() {
  dragSourceIndex = null;
  dragOverIndex = null;
  qsa(".is-dragging, .is-drag-over, .is-drop-target").forEach(function (el) { el.classList.remove("is-dragging", "is-drag-over", "is-drop-target"); });
}
function onDragStart(event) {
  if (!state.pc.orderEditing) return;
  const row = orderRowFromEvent(event);
  if (!row) return;
  const idx = orderRowIndex(row);
  if (isNaN(idx)) return;
  dragSourceIndex = idx;
  dragOverIndex = null;
  if (event.dataTransfer) {
    try { event.dataTransfer.effectAllowed = "move"; event.dataTransfer.setData("text/plain", String(idx)); } catch (e) { /* ignore */ }
  }
  row.classList.add("is-dragging");
}
function onDragOver(event) {
  if (dragSourceIndex === null || !state.pc.orderEditing) return;
  const row = orderRowFromEvent(event);
  if (!row) return;
  const idx = orderRowIndex(row);
  if (isNaN(idx)) return;
  event.preventDefault();
  if (event.dataTransfer) { try { event.dataTransfer.dropEffect = "move"; } catch (e) { /* ignore */ } }
  if (idx !== dragOverIndex) {
    qsa(".is-drag-over, .is-drop-target").forEach(function (el) { el.classList.remove("is-drag-over", "is-drop-target"); });
    dragOverIndex = idx;
    if (idx !== dragSourceIndex) row.classList.add("is-drag-over");
  }
}
function onDrop(event) {
  if (dragSourceIndex === null || !state.pc.orderEditing) return;
  const row = orderRowFromEvent(event);
  const from = dragSourceIndex;
  clearDragState();
  if (!row) return;
  const to = orderRowIndex(row);
  if (isNaN(to) || from === to) return;
  event.preventDefault();
  const pc = state.pc;
  const draft = pc.orderDraft;
  if (!(from >= 0 && from < draft.length) || !(to >= 0 && to < draft.length)) return;
  const moved = draft.splice(from, 1)[0];
  draft.splice(to, 0, moved);
  pc.orderDraftDirty = true;
  renderPC(true);
}
function onDragEnd() { clearDragState(); }
function onAlbumSortChange(value) {
  const allowed = ["recent", "title", "artist", "year"];
  state.pc.albumSort = allowed.indexOf(value) >= 0 ? value : "recent";
  renderPC(true);
  focusElement(byId("pc-sort"));
}
function onSongSortChange(value) {
  const allowed = ["custom", "title", "artist", "album", "year", "duration", "added"];
  const pc = state.pc;
  const next = allowed.indexOf(value) >= 0 ? value : "custom";
  if (pc.orderEditing && pc.orderDraftDirty && next !== "custom") {
    pendingOrderIntent = function () { clearOrderEditing(); applySongSort(next); };
    pc.orderConfirm = true;
    renderPC(true);
    focusDialog("pc");
    return;
  }
  if (pc.orderEditing && next !== "custom") clearOrderEditing();
  applySongSort(next);
}
function applySongSort(next) {
  const pc = state.pc;
  const previous = pc.songSort;
  pc.songSort = next;
  if (next !== "custom" && (previous === "custom" || !pc.songSortDir)) {
    pc.songSortDir = (next === "year" || next === "added") ? "desc" : "asc";
  }
  renderPC(true);
  focusElement(byId("pc-song-sort"));
}
function toggleSongSortDir() {
  const pc = state.pc;
  pc.songSortDir = pc.songSortDir === "desc" ? "asc" : "desc";
  renderPC(true);
}

/* ---------- 歌单：通用数据操作 ---------- */
function findPlaylist(id) {
  if (!id) return null;
  return PM.playlists.find(function (p) { return p.id === id; }) || null;
}
function newPlaylistId() {
  let n = PM.playlists.length + 1;
  let id = "p" + n;
  while (findPlaylist(id)) { n += 1; id = "p" + n; }
  return id;
}
function uniquePlaylistName(base) {
  let name = base;
  let n = 2;
  while (PM.playlists.some(function (p) { return p.name === name; })) { name = base + "（" + n + "）"; n += 1; }
  return name;
}
function defaultQueuePlaylistName() { return uniquePlaylistName("播放队列 " + formatQueueStamp(Date.now())); }
function resetPlaylistTransient(st) {
  st.playlistSelecting = false;
  st.playlistSelected = [];
  st.playlistRemoveConfirm = null;
  st.playlistMenuOpen = false;
}
function restorePcModalOpener() {
  const opener = pcModalOpener;
  pcModalOpener = null;
  if (opener && restoreActionFocus(opener, "pc")) return;
  if (state.pc.view === "playlist") {
    const toggle = qs('#pc-app [data-action="pc-toggle-playlist-menu"]');
    if (focusElement(toggle)) return;
  }
  if (topDialog("pc")) focusDialog("pc");
}
function restoreAppModalOpener() {
  const opener = appModalOpener;
  appModalOpener = null;
  if (opener && restoreActionFocus(opener, "app")) return;
  if (!topDialog("app") && state.app.screen === "tabs" && state.app.tab === "mine" && state.app.playlistId) {
    const toggle = qs('#app-screen [data-action="app-toggle-playlist-menu"][data-playlist="' + state.app.playlistId + '"]');
    if (focusElement(toggle)) return;
  }
  if (topDialog("app")) focusDialog("app");
}
function syncPlaylistFormFromDom(platform) {
  const form = platform === "app" ? state.app.playlistForm : state.pc.playlistForm;
  if (!form) return;
  const nameEl = byId(platform + "-playlist-form-name");
  const descEl = byId(platform + "-playlist-form-desc");
  if (nameEl) { if (form.name !== nameEl.value) form.dirty = true; form.name = nameEl.value; }
  if (descEl) { if (form.description !== descEl.value) form.dirty = true; form.description = descEl.value; }
}
function focusFormReturn(platform) {
  const el = byId(platform === "app" ? "app-playlist-form-name" : "pc-playlist-form-name");
  if (!focusElement(el)) focusDialog(platform);
}
function refreshFormModal(platform, focusSelector) {
  if (platform === "pc") {
    const root = byId("pc-modal-root");
    const ok = !!(root && typeof PM.pcModalHtml === "function");
    if (ok) replaceHtmlKeepDemo(root, PM.pcModalHtml()); else renderPC(true);
    const target = focusSelector ? qs(focusSelector) : null;
    if (!focusElement(target)) focusDialog("pc");
    return ok;
  }
  if (!refreshAppModalLayer()) renderApp(true);
  const target = focusSelector ? qs(focusSelector) : null;
  if (!focusElement(target)) focusDialog("app");
  return true;
}
function refreshPlaylistUi(platform, opts) {
  const o = opts || {};
  if (platform === "pc") {
    if (!state.pc.modal) {
      if (!refreshPcMain()) renderPC(true);
    }
    const pcModalRoot = byId("pc-modal-root");
    if (pcModalRoot && typeof PM.pcModalHtml === "function") replaceHtmlKeepDemo(pcModalRoot, PM.pcModalHtml());
    else if (state.pc.modal) renderPC(true);
  } else if (!refreshAppModalLayer()) renderApp(true);
  if (o.focusSelector) {
    const target = qs(o.focusSelector);
    if (!focusElement(target) && o.focusDialog !== false) focusDialog(platform);
  } else if (o.focusDialog) focusDialog(platform);
}
function playlistVisible(platform, playlistId) {
  if (platform === "pc") return state.pc.view === "playlist" && state.pc.playlistId === playlistId;
  return state.app.modal === "playlist" && state.app.playlistId === playlistId;
}
function playlistContext(platform) {
  if (platform === "pc") return { st: state.pc, playlist: state.pc.view === "playlist" ? findPlaylist(state.pc.playlistId) : null };
  return { st: state.app, playlist: findPlaylist(state.app.playlistId) };
}

/* ---------- 歌单：从队列保存 / 编辑信息 ---------- */
function openQueuePlaylistFormPc() {
  const pc = state.pc;
  const ids = uniqueIds(pc.player.queue.filter(function (id) { return !!PM.getTrack(id); }));
  if (!ids.length) { showToast("播放队列为空，无法存为歌单", "info"); return; }
  pcModalOpener = captureActionFocus() || pcModalOpener;
  pc.playlistForm = {
    mode: "create", source: "queue", playlistId: null, queueIds: ids,
    name: defaultQueuePlaylistName(), description: "",
    dirty: false, failDemo: false, conflictDemo: false, conflict: null, error: null, baseVersion: null, saving: false
  };
  pc.playlistFormConfirm = false;
  pc.playlistMenuOpen = false;
  pc.modal = "playlist-form";
  renderPC(true);
  focusDialog("pc");
  const nameEl = byId("pc-playlist-form-name");
  if (nameEl) { focusElement(nameEl); try { nameEl.setSelectionRange(0, nameEl.value.length); } catch (e) { /* ignore */ } }
}
function openQueuePlaylistFormApp() {
  if (!state.app.connected) { showToast("连接电脑后可保存为歌单", "warning"); return; }
  const app = state.app;
  const player = app.player;
  if (!player.queue.length) { showToast("播放队列为空，无法存为歌单", "info"); return; }
  const keep = [];
  let skip = 0;
  player.queue.forEach(function (id) {
    const t = PM.getTrack(id);
    if (t && PM.isPcTrack(t)) { if (keep.indexOf(id) < 0) keep.push(id); }
    else skip += 1;
  });
  if (app.modal !== "queue") appModalOpener = captureActionFocus() || appModalOpener;
  app.playlistForm = {
    mode: "create", source: "queue", playlistId: null, queueIds: keep.slice(),
    name: defaultQueuePlaylistName(), description: "",
    dirty: false, failDemo: false, conflictDemo: false, conflict: null, error: null, baseVersion: null,
    saving: false, skipCount: skip, keepCount: keep.length
  };
  app.playlistFormConfirm = false;
  app.playlistMenuOpen = false;
  app.modal = "playlist-form";
  renderApp(true);
  focusDialog("app");
  const nameEl = byId("app-playlist-form-name");
  if (nameEl) { focusElement(nameEl); try { nameEl.setSelectionRange(0, nameEl.value.length); } catch (e) { /* ignore */ } }
}
function openPlaylistEditForm(platform, playlistId) {
  if (platform === "app" && !state.app.connected) { showToast("连接电脑后可编辑歌单", "warning"); return; }
  const pl = findPlaylist(playlistId);
  if (!pl) { showToast("歌单不存在，可能已被删除", "warning"); return; }
  const st = platform === "app" ? state.app : state.pc;
  if (platform === "pc") {
    pcModalOpener = captureActionFocus() || pcModalOpener;
  } else if (state.app.modal !== "playlist") {
    appModalOpener = captureActionFocus() || appModalOpener;
  }
  st.playlistForm = {
    mode: "edit", source: "edit", playlistId: pl.id, queueIds: [],
    name: pl.name || "", description: pl.description || "",
    dirty: false, failDemo: false, conflictDemo: false, conflict: null, error: null, baseVersion: pl.version || 1, saving: false
  };
  st.playlistFormConfirm = false;
  st.playlistMenuOpen = false;
  st.modal = "playlist-form";
  if (platform === "pc") renderPC(true); else renderApp(true);
  focusDialog(platform);
  const nameEl = byId(platform + "-playlist-form-name");
  if (nameEl) focusElement(nameEl);
}
function playlistFormFail(platform, message, focusSelector) {
  const st = platform === "app" ? state.app : state.pc;
  if (st.playlistForm) { st.playlistForm.error = message; st.playlistForm.saving = false; }
  refreshFormModal(platform, focusSelector || null);
}
function submitPlaylistForm(platform) {
  const st = platform === "app" ? state.app : state.pc;
  const form = st.playlistForm;
  if (!form) return;
  syncPlaylistFormFromDom(platform);
  if (platform === "app" && !state.app.connected) { playlistFormFail("app", "连接电脑后可保存歌单；草稿已保留。"); return; }
  if (platform === "app" && form.mode === "create" && form.source === "queue" && Number(form.keepCount || 0) <= 0) {
    playlistFormFail("app", "队列里没有可保存到电脑曲库的歌曲；请先上传本机歌曲，或改从电脑曲库播放。");
    return;
  }
  const name = String(form.name || "").trim();
  const desc = String(form.description || "").trim();
  const nameId = platform === "pc" ? "#pc-playlist-form-name" : "#app-playlist-form-name";
  const descId = platform === "pc" ? "#pc-playlist-form-desc" : "#app-playlist-form-desc";
  if (!name) { form.saving = false; playlistFormFail(platform, "歌单名称不能为空（1–60 个字符）。", nameId); return; }
  if (name.length > 60) { form.saving = false; playlistFormFail(platform, "歌单名称不能超过 60 个字符（当前 " + name.length + " 个）。", nameId); return; }
  if (desc.length > 300) { form.saving = false; playlistFormFail(platform, "歌单描述不能超过 300 个字符（当前 " + desc.length + " 个）。", descId); return; }
  form.error = null;
  if (form.failDemo) { form.saving = false; playlistFormFail(platform, "保存失败（演示）：电脑端未能写入歌单，草稿已保留，可重试。"); return; }
  let playlist = null;
  if (form.mode === "edit") {
    playlist = findPlaylist(form.playlistId);
    if (!playlist) { form.saving = false; playlistFormFail(platform, "目标歌单已不存在，可能已在其他设备被删除；草稿已保留。"); return; }
    if (form.conflictDemo || form.baseVersion !== (playlist.version || 1)) {
      const latest = form.conflictDemo
        ? { name: playlist.name + "（另一设备更新）", description: playlist.description || "", version: (playlist.version || 1) + 1 }
        : { name: playlist.name, description: playlist.description || "", version: playlist.version || 1 };
      form.conflict = { latest: latest, mine: { name: name, description: desc } };
      form.saving = false;
      refreshFormModal(platform, null);
      return;
    }
  }
  let playlistId = "";
  const wasCreate = form.mode === "create";
  if (wasCreate) {
    const ids = uniqueIds(form.queueIds || []).filter(function (id) {
      const t = PM.getTrack(id);
      if (!t) return false;
      return platform === "pc" ? true : PM.isPcTrack(t);
    });
    if (!ids.length) { form.saving = false; playlistFormFail(platform, "没有可保存到歌单的电脑曲库歌曲。"); return; }
    playlist = { id: newPlaylistId(), name: name, description: desc, trackIds: ids, version: 1, updatedAt: Date.now() };
    PM.playlists.push(playlist);
    playlistId = playlist.id;
  } else {
    playlist.name = name;
    playlist.description = desc;
    playlist.version = (playlist.version || 1) + 1;
    playlist.updatedAt = Date.now();
    playlistId = playlist.id;
  }
  form.saving = false;
  /* App 编辑歌单成功后保留/回到歌单详情（队列新建歌单仍走原回退+Toast 查看逻辑） */
  const stayInAppDetail = platform === "app" && !(wasCreate && form.source === "queue") && !!findPlaylist(playlistId);
  st.playlistForm = null;
  st.playlistFormConfirm = false;
  st.playlistMenuOpen = false;
  if (stayInAppDetail) {
    st.playlistId = playlistId;
    resetPlaylistTransient(st);
    st.modal = "playlist";
    renderApp(true);
    focusDialog("app");
  } else if (platform === "pc") {
    st.modal = null;
    renderPC(true);
    restorePcModalOpener();
  } else {
    st.modal = null;
    renderApp(true);
    restoreAppModalOpener();
  }
  showToast(wasCreate ? "已创建歌单「" + name + "」" : "已保存歌单「" + name + "」", "check", {
    action: platform === "pc" ? "pc-view-playlist" : "app-view-playlist", label: "查看",
    attrs: { playlist: playlistId }, dismissible: true, duration: 8000
  });
}
function closePlaylistFormNow(platform) {
  const st = platform === "app" ? state.app : state.pc;
  st.playlistForm = null;
  st.playlistFormConfirm = false;
  st.playlistMenuOpen = false;
  st.modal = null;
  if (platform === "pc") { renderPC(true); restorePcModalOpener(); } else { renderApp(true); restoreAppModalOpener(); }
}
function requestClosePlaylistForm(platform) {
  const st = platform === "app" ? state.app : state.pc;
  const form = st.playlistForm;
  if (!form) return;
  syncPlaylistFormFromDom(platform);
  if (form.dirty) {
    st.playlistFormConfirm = true;
    refreshFormModal(platform, null);
    focusDialog(platform);
    return;
  }
  closePlaylistFormNow(platform);
}
function stayPlaylistForm(platform) {
  const st = platform === "app" ? state.app : state.pc;
  st.playlistFormConfirm = false;
  refreshFormModal(platform, "#" + platform + "-playlist-form-name");
}
function discardPlaylistForm(platform) {
  const st = platform === "app" ? state.app : state.pc;
  st.playlistForm = null;
  st.playlistFormConfirm = false;
  st.playlistMenuOpen = false;
  st.modal = null;
  if (platform === "pc") { renderPC(true); restorePcModalOpener(); } else { renderApp(true); restoreAppModalOpener(); }
}
function onPlaylistFormDemoChange(platform, target) {
  const st = platform === "app" ? state.app : state.pc;
  const form = st.playlistForm;
  if (!form) return;
  syncPlaylistFormFromDom(platform);
  const demo = target.dataset ? target.dataset.demo : "";
  if (demo === "fail") form.failDemo = !!target.checked;
  else if (demo === "conflict") form.conflictDemo = !!target.checked;
  form.error = null;
  refreshFormModal(platform, "#" + target.id);
}
function playlistConflictReload(platform) {
  const st = platform === "app" ? state.app : state.pc;
  const form = st.playlistForm;
  if (!form || !form.conflict) return;
  if (platform === "app" && !state.app.connected) { playlistFormFail("app", "连接电脑后可载入最新版本；草稿与冲突信息已保留。"); return; }
  const pl = findPlaylist(form.playlistId);
  if (pl) {
    pl.name = form.conflict.latest.name;
    pl.description = form.conflict.latest.description || "";
    pl.version = form.conflict.latest.version || pl.version || 1;
    pl.updatedAt = Date.now();
  }
  st.playlistForm = null;
  st.playlistFormConfirm = false;
  st.playlistMenuOpen = false;
  st.modal = null;
  if (platform === "pc") { renderPC(true); restorePcModalOpener(); } else { renderApp(true); restoreAppModalOpener(); }
  showToast(pl ? "已载入电脑上的最新歌单：" + pl.name : "歌单已不存在，草稿已关闭", pl ? "check" : "warning", { dismissible: true });
}
function playlistConflictReapply(platform) {
  const st = platform === "app" ? state.app : state.pc;
  const form = st.playlistForm;
  if (!form || !form.conflict) return;
  if (platform === "app" && !state.app.connected) { playlistFormFail("app", "连接电脑后可重新提交；草稿与冲突信息已保留。"); return; }
  syncPlaylistFormFromDom(platform);
  const name = String(form.name || "").trim();
  const desc = String(form.description || "").trim();
  const nameId = platform === "pc" ? "#pc-playlist-form-name" : "#app-playlist-form-name";
  const descId = platform === "pc" ? "#pc-playlist-form-desc" : "#app-playlist-form-desc";
  if (!name || name.length > 60) {
    form.saving = false;
    form.error = !name ? "歌单名称不能为空（1–60 个字符）。" : "歌单名称不能超过 60 个字符（当前 " + name.length + " 个）。";
    refreshFormModal(platform, !name ? nameId : null);
    return;
  }
  if (desc.length > 300) {
    form.saving = false;
    form.error = "歌单描述不能超过 300 个字符（当前 " + desc.length + " 个）。";
    refreshFormModal(platform, descId);
    return;
  }
  const pl = findPlaylist(form.playlistId);
  if (!pl) { form.saving = false; playlistFormFail(platform, "目标歌单已不存在，无法重新提交；可放弃草稿。"); return; }
  pl.name = name;
  pl.description = desc;
  pl.version = (form.conflict.latest.version || pl.version || 1) + 1;
  pl.updatedAt = Date.now();
  const latestBase = form.conflict.latest.version || 0;
  st.playlistForm = null;
  st.playlistFormConfirm = false;
  st.playlistMenuOpen = false;
  st.modal = null;
  if (platform === "pc") { renderPC(true); restorePcModalOpener(); } else { renderApp(true); restoreAppModalOpener(); }
  showToast("已基于电脑最新版本（v" + latestBase + "）保存歌单：" + name, "check", { dismissible: true });
}

/* ---------- 歌单：添加歌曲 / 选择器（PC） ---------- */
function openPlaylistAdd(platform, playlistId) {
  if (platform === "app" && !state.app.connected) { showToast("连接电脑后可编辑歌单", "warning"); return; }
  const st = platform === "app" ? state.app : state.pc;
  const id = playlistId || (platform === "app" ? state.app.playlistId : state.pc.playlistId);
  const pl = findPlaylist(id);
  if (!pl) { showToast("歌单不存在，可能已被删除", "warning"); return; }
  if (platform === "pc") pcModalOpener = captureActionFocus() || pcModalOpener;
  else if (state.app.modal !== "playlist") appModalOpener = captureActionFocus() || appModalOpener;
  st.playlistAdd = { playlistId: pl.id, query: "", selected: [], failDemo: false, error: null, saving: false };
  st.playlistMenuOpen = false;
  st.playlistSelecting = false;
  st.playlistSelected = [];
  st.playlistRemoveConfirm = null;
  st.modal = "playlist-add";
  if (platform === "pc") renderPC(true); else renderApp(true);
  focusDialog(platform);
  const search = byId(platform + "-playlist-add-search");
  if (search) focusElement(search);
}
function pcPlaylistAddToggle(trackId) {
  const add = state.pc.playlistAdd;
  if (!add || !trackId) return;
  const pl = findPlaylist(add.playlistId);
  if (!pl || !PM.getTrack(trackId) || pl.trackIds.indexOf(trackId) >= 0) return;
  const i = add.selected.indexOf(trackId);
  if (i >= 0) add.selected.splice(i, 1); else add.selected.push(trackId);
  add.error = null;
  if (!refreshPcModalRoot()) renderPC(true);
  const btn = qs('#pc-modal-root [data-action="pc-playlist-add-toggle"][data-track="' + trackId + '"]');
  if (!focusElement(btn)) focusDialog("pc");
}
function appPlaylistAddToggle(trackId) {
  const add = state.app.playlistAdd;
  if (!add || !trackId) return;
  const pl = findPlaylist(add.playlistId);
  if (!pl || !PM.getTrack(trackId) || pl.trackIds.indexOf(trackId) >= 0) return;
  const i = add.selected.indexOf(trackId);
  if (i >= 0) add.selected.splice(i, 1); else add.selected.push(trackId);
  add.error = null;
  if (!refreshAppModalLayer()) renderApp(true);
  const btn = qs('#app-screen [data-action="app-playlist-add-toggle"][data-track="' + trackId + '"]');
  if (!focusElement(btn)) focusDialog("app");
}
function onPlaylistAddDemoChange(platform, target) {
  const st = platform === "app" ? state.app : state.pc;
  const add = st.playlistAdd;
  if (!add) return;
  const demo = target.dataset ? target.dataset.demo : "";
  if (demo === "fail" || (!demo && String(target.id || "").indexOf("fail") >= 0)) add.failDemo = !!target.checked;
  add.error = null;
  if (platform === "pc") {
    if (!refreshPcModalRoot()) renderPC(true);
    focusElement(qs("#" + target.id)) || focusDialog("pc");
  } else {
    if (!refreshAppModalLayer()) renderApp(true);
    focusElement(qs("#" + target.id)) || focusDialog("app");
  }
}
function submitPlaylistAdd(platform) {
  const st = platform === "app" ? state.app : state.pc;
  const add = st.playlistAdd;
  if (!add) return;
  if (platform === "app" && !state.app.connected) {
    add.error = "连接电脑后可编辑歌单；已选歌曲仍保留。";
    if (!refreshAppModalLayer()) renderApp(true);
    return;
  }
  const pl = findPlaylist(add.playlistId);
  if (!pl) {
    add.error = "歌单已不存在，可能已被删除。";
    if (platform === "pc") { if (!refreshPcModalRoot()) renderPC(true); } else if (!refreshAppModalLayer()) renderApp(true);
    return;
  }
  if (add.failDemo) {
    add.error = "添加失败（演示）：未加入任何歌曲，选择已保留，可重试。";
    if (platform === "pc") { if (!refreshPcModalRoot()) renderPC(true); } else if (!refreshAppModalLayer()) renderApp(true);
    return;
  }
  const ids = uniqueIds(add.selected).filter(function (id) {
    const t = PM.getTrack(id);
    if (!t || pl.trackIds.indexOf(id) >= 0) return false;
    return platform === "pc" ? true : PM.isPcTrack(t);
  });
  if (!ids.length) {
    add.error = "请先选择要添加的歌曲（已在歌单内的歌曲不会重复加入）。";
    if (platform === "pc") { if (!refreshPcModalRoot()) renderPC(true); } else if (!refreshAppModalLayer()) renderApp(true);
    return;
  }
  ids.forEach(function (id) { pl.trackIds.push(id); });
  pl.version = (pl.version || 1) + 1;
  pl.updatedAt = Date.now();
  st.playlistAdd = null;
  /* App 从歌单详情添加歌曲成功后回到该歌单详情（名称/成员已更新）；PC 行为不变 */
  const stayInAppDetail = platform === "app" && !!findPlaylist(st.playlistId) && !!findPlaylist(pl.id);
  if (stayInAppDetail) {
    st.playlistId = pl.id;
    resetPlaylistTransient(st);
    st.modal = "playlist";
    renderApp(true);
    focusDialog("app");
  } else if (platform === "pc") {
    st.modal = null;
    renderPC(true);
    restorePcModalOpener();
  } else {
    st.modal = null;
    renderApp(true);
    restoreAppModalOpener();
  }
  showToast("已向歌单「" + pl.name + "」添加 " + ids.length + " 首歌曲", "check", { dismissible: true });
}

/* ---------- 歌单：播放页“添加到歌单”选择器（PC） ---------- */
function openPcPlaylistPicker(trackId) {
  const pc = state.pc;
  let id = trackId || "";
  if (!id) {
    const cur = pc.player.queue.length ? PM.currentTrack("pc") : null;
    if (cur) id = cur.id;
  }
  const track = PM.getTrack(id);
  if (!track) { showToast("找不到要添加的歌曲", "warning"); return; }
  pcModalOpener = captureActionFocus() || pcModalOpener;
  pc.playlistPicker = { trackId: track.id, query: "", creating: false, name: "", description: "", error: null, dirty: false, saving: false };
  pc.modal = "playlist-pick";
  /* 仅刷新模态层：从播放页打开时不能重挂载 .np-overlay，避免重播入场动画与丢失焦点/歌词滚动 */
  if (refreshPcModalRoot()) focusDialog("pc");
  else { renderPC(true); focusDialog("pc"); }
  const search = byId("pc-pick-search");
  if (search) focusElement(search);
}
function closePcPlaylistPicker() {
  const pc = state.pc;
  pc.modal = null;
  pc.playlistPicker = null;
  if (!refreshPcModalRoot()) renderPC(true);
  restorePcModalOpener();
}
function pcPlaylistPick(playlistId) {
  const pc = state.pc;
  const picker = pc.playlistPicker;
  if (!picker) return;
  const pl = findPlaylist(playlistId);
  if (!pl) { picker.error = "歌单不存在，可能已被删除。"; if (!refreshPcModalRoot()) renderPC(true); focusDialog("pc"); return; }
  if (!PM.getTrack(picker.trackId)) { picker.error = "找不到要添加的歌曲。"; if (!refreshPcModalRoot()) renderPC(true); return; }
  if (pl.trackIds.indexOf(picker.trackId) >= 0) return;
  pl.trackIds.push(picker.trackId);
  pl.version = (pl.version || 1) + 1;
  pl.updatedAt = Date.now();
  closePcPlaylistPicker();
  showToast("已添加到歌单「" + pl.name + "」", "check", { dismissible: true });
}
function pcPickNewToggle() {
  const picker = state.pc.playlistPicker;
  if (!picker) return;
  picker.creating = !picker.creating;
  picker.error = null;
  if (!refreshPcModalRoot()) renderPC(true);
  if (picker.creating) {
    if (!focusElement(byId("pc-pick-name"))) focusDialog("pc");
  } else {
    if (!focusElement(byId("pc-pick-search"))) focusDialog("pc");
  }
}
function removeFieldErrorNear(input) {
  if (!input || !input.closest) return;
  const field = input.closest(".form-field");
  if (field) qsa(".field-error", field).forEach(function (el) { if (el.parentNode) el.parentNode.removeChild(el); });
}
function updatePcPickerLiveDom() {
  const picker = state.pc.playlistPicker;
  if (!picker) return;
  const name = String(picker.name == null ? "" : picker.name);
  const desc = String(picker.description == null ? "" : picker.description);
  const nameOk = name.trim().length >= 1 && name.length <= 60;
  const descOk = desc.length <= 300;
  const nameEl = byId("pc-pick-name");
  const descEl = byId("pc-pick-desc");
  if (nameEl) {
    nameEl.classList.toggle("is-invalid", !nameOk);
    nameEl.setAttribute("aria-invalid", nameOk ? "false" : "true");
    if (nameOk) removeFieldErrorNear(nameEl);
  }
  if (descEl) {
    descEl.classList.toggle("is-invalid", !descOk);
    descEl.setAttribute("aria-invalid", descOk ? "false" : "true");
    if (descOk) removeFieldErrorNear(descEl);
  }
  const nameCount = byId("pc-pick-name-count");
  if (nameCount) { nameCount.textContent = name.length + "/60"; nameCount.classList.toggle("is-over", !nameOk); }
  const descCount = byId("pc-pick-desc-count");
  if (descCount) { descCount.textContent = desc.length + "/300"; descCount.classList.toggle("is-over", !descOk); }
  const createBtn = qs('#pc-modal-root [data-action="pc-pick-create"]');
  if (createBtn) {
    const saving = !!picker.saving;
    const canCreate = nameOk && descOk && !saving;
    createBtn.disabled = !canCreate;
    if (canCreate) {
      createBtn.removeAttribute("aria-disabled");
      createBtn.removeAttribute("title");
    } else {
      createBtn.setAttribute("aria-disabled", "true");
      createBtn.setAttribute("title", saving ? "正在创建，请稍候" : (!nameOk ? "请填写 1–60 个字符的歌单名称" : "描述不能超过 300 个字符"));
    }
  }
}
function updatePcPlaylistFormLiveDom() {
  const form = state.pc.playlistForm;
  if (!form) return;
  const name = String(form.name == null ? "" : form.name);
  const desc = String(form.description == null ? "" : form.description);
  const nameValid = name.trim().length >= 1 && name.length <= 60;
  const descValid = desc.length <= 300;
  const nameEl = byId("pc-playlist-form-name");
  const descEl = byId("pc-playlist-form-desc");
  if (nameEl) {
    nameEl.classList.toggle("is-invalid", !nameValid);
    nameEl.setAttribute("aria-invalid", nameValid ? "false" : "true");
    if (nameValid) removeFieldErrorNear(nameEl);
  }
  if (descEl) {
    descEl.classList.toggle("is-invalid", !descValid);
    descEl.setAttribute("aria-invalid", descValid ? "false" : "true");
    if (descValid) removeFieldErrorNear(descEl);
  }
  const nameCount = byId("pc-playlist-form-name-count");
  if (nameCount) { nameCount.textContent = name.length + "/60"; nameCount.classList.toggle("is-over", !nameValid); }
  const descCount = byId("pc-playlist-form-desc-count");
  if (descCount) { descCount.textContent = desc.length + "/300"; descCount.classList.toggle("is-over", !descValid); }
  const queueIds = Array.isArray(form.queueIds) ? form.queueIds : (form.source === "queue" ? state.pc.player.queue.slice() : []);
  const queueValid = form.mode === "edit" ? true : queueIds.length > 0;
  const saving = !!form.saving;
  const conflictActive = !!form.conflict;
  let reason = "";
  if (!nameValid) reason = "请填写 1–60 个字符的歌单名称";
  else if (!descValid) reason = "描述不能超过 300 个字符";
  else if (!queueValid) reason = "队列为空，无法存为歌单";
  else if (conflictActive) reason = "请先处理版本冲突";
  else if (saving) reason = "正在保存，请稍候";
  const submit = qs('#pc-modal-root [data-action="pc-playlist-form-submit"]');
  if (submit) {
    const canSubmit = !reason;
    submit.disabled = !canSubmit;
    if (canSubmit) {
      submit.removeAttribute("aria-disabled");
      submit.removeAttribute("title");
    } else {
      submit.setAttribute("aria-disabled", "true");
      submit.setAttribute("title", reason);
    }
  }
}
function pcPickCreate() {
  const pc = state.pc;
  const picker = pc.playlistPicker;
  if (!picker) return;
  const nameEl = byId("pc-pick-name");
  const descEl = byId("pc-pick-desc");
  if (nameEl) picker.name = nameEl.value;
  if (descEl) picker.description = descEl.value;
  const name = String(picker.name || "").trim();
  const desc = String(picker.description || "").trim();
  picker.saving = false;
  if (!name) { picker.error = "歌单名称不能为空（1–60 个字符）。"; if (!refreshPcModalRoot()) renderPC(true); focusElement(byId("pc-pick-name")); return; }
  if (name.length > 60) { picker.error = "歌单名称不能超过 60 个字符（当前 " + name.length + " 个）。"; if (!refreshPcModalRoot()) renderPC(true); focusElement(byId("pc-pick-name")); return; }
  if (desc.length > 300) { picker.error = "歌单描述不能超过 300 个字符（当前 " + desc.length + " 个）。"; if (!refreshPcModalRoot()) renderPC(true); focusElement(byId("pc-pick-desc")); return; }
  const track = PM.getTrack(picker.trackId);
  if (!track) { picker.error = "找不到要添加的歌曲。"; if (!refreshPcModalRoot()) renderPC(true); return; }
  const pl = { id: newPlaylistId(), name: name, description: desc, trackIds: [track.id], version: 1, updatedAt: Date.now() };
  PM.playlists.push(pl);
  closePcPlaylistPicker();
  showToast("已新建歌单「" + name + "」并添加当前歌曲", "check", { dismissible: true });
}

/* ---------- 歌单：移除歌曲（单曲 + Undo / 选择模式 / 批量） ---------- */
function focusAfterPlaylistRemove(platform) {
  const host = platform === "pc" ? byId("pc-app") : byId("app-screen");
  if (!host) return;
  const action = platform + "-playlist-remove-track";
  const buttons = qsa('[data-action="' + action + '"]', host);
  if (buttons.length) { focusElement(buttons[0]); return; }
  const fallbacks = ['[data-action="' + platform + '-playlist-add-open"]', '[data-action="' + platform + '-playlist-select-toggle"]', '[data-action="' + platform + '-playlist-select-cancel"]'];
  for (let i = 0; i < fallbacks.length; i++) { const t = qs(fallbacks[i], host); if (focusElement(t)) return; }
  focusDialog(platform);
}
function playlistRemoveTrack(platform, trackId) {
  if (platform === "app" && !state.app.connected) { showToast("连接电脑后可编辑歌单", "warning"); return; }
  const ctx = playlistContext(platform);
  const st = ctx.st;
  const pl = ctx.playlist;
  if (!pl || !trackId) return;
  const idx = pl.trackIds.indexOf(trackId);
  if (idx < 0) return;
  const track = PM.getTrack(trackId);
  pl.trackIds.splice(idx, 1);
  pl.version = (pl.version || 1) + 1;
  pl.updatedAt = Date.now();
  const si = st.playlistSelected.indexOf(trackId);
  if (si >= 0) st.playlistSelected.splice(si, 1);
  refreshPlaylistUi(platform, { focusSelector: null });
  focusAfterPlaylistRemove(platform);
  showToast("已从歌单移除：" + (track ? track.title : "歌曲"), "trash", {
    action: platform === "pc" ? "pc-undo-playlist-remove" : "app-undo-playlist-remove",
    label: "撤销",
    attrs: { playlist: pl.id, track: trackId, index: String(idx) },
    dismissible: true, duration: 8000
  });
}
function undoPlaylistRemove(platform, playlistId, trackId, index) {
  if (platform === "app" && !state.app.connected) { showToast("连接电脑后可编辑歌单", "warning"); return; }
  const pl = findPlaylist(playlistId);
  if (!pl) { showToast("歌单已不存在，无法撤销移除", "warning"); return; }
  if (!trackId || !PM.getTrack(trackId)) { showToast("找不到要恢复的歌曲，无法撤销", "warning"); return; }
  if (pl.trackIds.indexOf(trackId) >= 0) { showToast("歌曲已在歌单中，无需撤销", "info"); return; }
  const at = isNaN(Number(index)) ? pl.trackIds.length : clamp(Number(index), 0, pl.trackIds.length);
  pl.trackIds.splice(at, 0, trackId);
  pl.version = (pl.version || 1) + 1;
  pl.updatedAt = Date.now();
  if (playlistVisible(platform, pl.id)) {
    refreshPlaylistUi(platform, { focusSelector: '[data-action="' + platform + '-playlist-remove-track"][data-track="' + trackId + '"]' });
  }
  showToast("已撤销移除，歌曲已回到原位置", "check", { dismissible: true });
}
function togglePlaylistSelection(platform) {
  const ctx = playlistContext(platform);
  const st = ctx.st;
  if (!ctx.playlist) return;
  if (st.playlistSelecting) {
    st.playlistSelecting = false;
    st.playlistSelected = [];
    st.playlistRemoveConfirm = null;
  } else {
    st.playlistSelecting = true;
    st.playlistSelected = [];
    st.playlistRemoveConfirm = null;
  }
  st.playlistMenuOpen = false;
  refreshPlaylistUi(platform, { focusSelector: '[data-action="' + platform + '-playlist-select-toggle"]' });
}
function playlistSelectTrack(platform, trackId) {
  const ctx = playlistContext(platform);
  const st = ctx.st;
  const pl = ctx.playlist;
  if (!pl || !st.playlistSelecting || !trackId) return;
  if (pl.trackIds.indexOf(trackId) < 0) return;
  const i = st.playlistSelected.indexOf(trackId);
  if (i >= 0) st.playlistSelected.splice(i, 1); else st.playlistSelected.push(trackId);
  refreshPlaylistUi(platform, { focusSelector: '[data-action="' + platform + '-playlist-select-track"][data-track="' + trackId + '"]' });
}
function playlistSelectCancel(platform) {
  const ctx = playlistContext(platform);
  const st = ctx.st;
  st.playlistSelecting = false;
  st.playlistSelected = [];
  st.playlistRemoveConfirm = null;
  refreshPlaylistUi(platform, { focusSelector: '[data-action="' + platform + '-playlist-select-toggle"]' });
}
function playlistRemoveSelectedOpen(platform) {
  if (platform === "app" && !state.app.connected) { showToast("连接电脑后可编辑歌单", "warning"); return; }
  const ctx = playlistContext(platform);
  const st = ctx.st;
  const pl = ctx.playlist;
  if (!pl) return;
  const ids = uniqueIds(st.playlistSelected).filter(function (id) { return pl.trackIds.indexOf(id) >= 0; });
  if (!ids.length) return;
  st.playlistRemoveConfirm = { playlistId: pl.id, ids: ids };
  refreshPlaylistUi(platform, { focusDialog: true });
}
function playlistRemoveConfirm(platform) {
  if (platform === "app" && !state.app.connected) { showToast("连接电脑后可编辑歌单", "warning"); return; }
  const ctx = playlistContext(platform);
  const st = ctx.st;
  const confirm = st.playlistRemoveConfirm;
  if (!confirm) return;
  const pl = findPlaylist(confirm.playlistId);
  let removed = 0;
  if (pl) {
    removed = confirm.ids.filter(function (id) { return pl.trackIds.indexOf(id) >= 0; }).length;
    if (removed) {
      pl.trackIds = pl.trackIds.filter(function (id) { return confirm.ids.indexOf(id) < 0; });
      pl.version = (pl.version || 1) + 1;
      pl.updatedAt = Date.now();
    }
  }
  st.playlistRemoveConfirm = null;
  st.playlistSelecting = false;
  st.playlistSelected = [];
  refreshPlaylistUi(platform, { focusSelector: '[data-action="' + platform + '-playlist-select-toggle"]' });
  if (removed) showToast("已从歌单移除 " + removed + " 首歌曲", "trash", { dismissible: true });
}
function playlistRemoveCancel(platform) {
  const ctx = playlistContext(platform);
  const st = ctx.st;
  st.playlistRemoveConfirm = null;
  refreshPlaylistUi(platform, { focusSelector: '[data-action="' + platform + '-playlist-remove-selected"]' });
}

/* ---------- 歌单：菜单、删除、查看 ---------- */
function pcTogglePlaylistMenu() {
  const pc = state.pc;
  if (pc.view !== "playlist" || !findPlaylist(pc.playlistId)) return;
  pc.playlistMenuOpen = !pc.playlistMenuOpen;
  if (pc.playlistMenuOpen) {
    pc.playlistSelecting = false;
    pc.playlistSelected = [];
    pc.playlistRemoveConfirm = null;
  }
  renderPC(true);
  const toggle = qs('#pc-app [data-action="pc-toggle-playlist-menu"]');
  if (pc.playlistMenuOpen) {
    const item = qs('#pc-app [data-action="pc-playlist-edit"]') || qs('#pc-app [role="menu"] [data-action]');
    if (!focusElement(item)) focusElement(toggle);
  } else focusElement(toggle);
}
function appTogglePlaylistMenu(el) {
  const app = state.app;
  const targetId = (el && el.dataset && el.dataset.playlist) || app.playlistId;
  if (!findPlaylist(targetId)) return;
  if (app.playlistId !== targetId) {
    app.playlistId = targetId;
    app.playlistMenuOpen = true;
  } else {
    app.playlistMenuOpen = !app.playlistMenuOpen;
  }
  if (app.playlistMenuOpen) {
    app.playlistSelecting = false;
    app.playlistSelected = [];
    app.playlistRemoveConfirm = null;
  }
  renderApp(true);
  const toggle = qs('#app-screen [data-action="app-toggle-playlist-menu"][data-playlist="' + targetId + '"]') || qs('#app-screen [data-action="app-toggle-playlist-menu"]');
  if (app.playlistMenuOpen) {
    const item = qs('#app-screen [role="menu"] [data-action="app-playlist-edit"]') || qs('#app-screen [role="menu"] [data-action]');
    if (!focusElement(item)) focusElement(toggle);
  } else focusElement(toggle);
}
function openPlaylistDelete(platform, playlistId) {
  if (platform === "app" && !state.app.connected) { showToast("连接电脑后可编辑歌单", "warning"); return; }
  const pl = findPlaylist(playlistId || (platform === "pc" ? state.pc.playlistId : state.app.playlistId));
  if (!pl) { showToast("歌单不存在，可能已被删除", "warning"); return; }
  const st = platform === "app" ? state.app : state.pc;
  if (platform === "pc") {
    if (state.pc.modal !== "playlist-pick") pcModalOpener = captureActionFocus() || pcModalOpener;
  } else if (state.app.modal !== "playlist") {
    appModalOpener = captureActionFocus() || appModalOpener;
  }
  if (platform === "app") state.app.playlistId = pl.id;
  st.playlistDeleteId = pl.id;
  st.playlistMenuOpen = false;
  st.playlistSelecting = false;
  st.playlistSelected = [];
  st.playlistRemoveConfirm = null;
  st.modal = "playlist-delete";
  if (platform === "pc") renderPC(true); else renderApp(true);
  focusDialog(platform);
}
function confirmDeletePlaylist(platform, el) {
  if (platform === "app" && !state.app.connected) { showToast("连接电脑后可编辑歌单", "warning"); return; }
  const st = platform === "app" ? state.app : state.pc;
  const id = st.playlistDeleteId || (el && el.dataset ? el.dataset.playlist : "") || "";
  const pl = findPlaylist(id);
  if (!pl) {
    st.playlistDeleteId = null; st.modal = null;
    if (platform === "pc") { renderPC(true); restorePcModalOpener(); } else { renderApp(true); restoreAppModalOpener(); }
    return;
  }
  const name = pl.name;
  const idx = PM.playlists.indexOf(pl);
  if (idx >= 0) PM.playlists.splice(idx, 1);
  st.playlistDeleteId = null;
  resetPlaylistTransient(st);
  st.modal = null;
  let navigated = false;
  if (platform === "pc") {
    if (st.view === "playlist" && st.playlistId === id) {
      st.playlistId = null;
      st.view = "allTracks";
      st.tab = "tracks";
      st.lastLibraryTab = "tracks";
      st.albumId = null;
      st.search = "";
      st.allSongsFollow = true;
      navigated = true;
    } else if (st.playlistId === id) st.playlistId = null;
    renderPC(true);
    if (!navigated) restorePcModalOpener();
  } else {
    if (st.playlistId === id) { st.playlistId = null; st.tab = "mine"; navigated = true; }
    renderApp(true);
    if (!navigated) restoreAppModalOpener();
  }
  showToast("已删除歌单「" + name + "」；只删除歌单，音频文件、收藏、离线下载与播放队列均未改动。", "trash", { dismissible: true, duration: 6000 });
}
function viewPlaylistFromToast(platform, playlistId) {
  const pl = findPlaylist(playlistId);
  if (!pl) { showToast("歌单不存在，可能已被删除", "warning"); return; }
  if (platform === "pc") {
    const pc = state.pc;
    if (pc.orderEditing && pc.orderDraftDirty) { showToast("请先保存或放弃正在编辑的歌曲顺序。", "info"); return; }
    clearOrderEditing();
    pc.modal = null; pc.tagConfirm = false; pc.tagDraft = null; pc.aboutDoc = null;
    pc.playlistPicker = null; pc.playlistAdd = null; pc.playlistForm = null; pc.playlistFormConfirm = false; pc.playlistRemoveConfirm = null; pc.playlistDeleteId = null;
    resetPlaylistTransient(pc);
    pc.menuOpen = false; pc.queueOpen = false; pc.nowPlayingOpen = false; pc.nowPlayingAnimate = false;
    pc.search = ""; pc.albumId = null; pc.view = "playlist"; pc.playlistId = pl.id;
    renderPC(false);
    focusElement(qs('#pc-app [data-action="pc-toggle-playlist-menu"]'));
  } else {
    const app = state.app;
    app.modal = null; app.tagDraft = null; app.tagConfirm = false; app.trackMenuId = null; app.aboutDoc = null;
    app.playlistForm = null; app.playlistFormConfirm = false; app.playlistAdd = null; app.playlistRemoveConfirm = null; app.playlistDeleteId = null;
    resetPlaylistTransient(app);
    app.screen = "tabs"; app.collection = null; app.search = ""; app.playlistId = pl.id; app.modal = "playlist";
    appModalOpener = null;
    renderApp(false);
    focusDialog("app");
  }
}

/* ---------- App 弹层基础 ---------- */
function clearAppModalState(modal) {
  const app = state.app;
  if (modal === "tag") { app.tagDraft = null; app.tagConfirm = false; }
  else if (modal === "playlist-form") { app.playlistForm = null; app.playlistFormConfirm = false; }
  else if (modal === "playlist-add") { app.playlistAdd = null; }
  else if (modal === "playlist-delete") { app.playlistDeleteId = null; }
  else if (modal === "track-menu") { app.trackMenuId = null; }
  else if (modal === "about-doc") { app.aboutDoc = null; }
  else if (modal === "playlist") { resetPlaylistTransient(app); }
  else if (modal === "collection") { app.collection = null; }
}
function openAppModal(modal, extra) {
  const app = state.app;
  appModalOpener = captureActionFocus() || appModalOpener;
  app.modal = modal;
  if (modal === "album" && extra) app.albumId = extra;
  if (modal === "playlist") {
    if (extra) app.playlistId = extra;
    resetPlaylistTransient(app);
  }
  if (modal === "playlist-form") app.playlistFormConfirm = false;
  if (modal === "about-doc" && extra) app.aboutDoc = extra;
  renderApp(true);
  focusDialog("app");
}
function refreshAppModalOrFull(focusDialogAfter) {
  if (!refreshAppModalLayer()) renderApp(true);
  if (focusDialogAfter) focusDialog("app");
}
function closeAppModalNow(modal) {
  const app = state.app;
  clearAppModalState(modal);
  app.modal = null;
  renderApp(true);
  restoreAppModalOpener();
}
function requestCloseAppModal() {
  const app = state.app;
  if (app.tagConfirm) { app.tagConfirm = false; refreshAppModalOrFull(false); focusAppTagField(); return; }
  if (app.playlistFormConfirm) { stayPlaylistForm("app"); return; }
  if (app.playlistRemoveConfirm) { playlistRemoveCancel("app"); return; }
  const modal = app.modal;
  if (!modal) return;
  if (modal === "tag") {
    syncAppTagDraftFromDom();
    if (app.tagDraft && app.tagDraft.dirty) {
      app.tagConfirm = true;
      refreshAppModalOrFull(true);
      return;
    }
    closeAppModalNow("tag");
    return;
  }
  if (modal === "playlist-form") {
    syncPlaylistFormFromDom("app");
    if (app.playlistForm && app.playlistForm.dirty) {
      app.playlistFormConfirm = true;
      refreshFormModal("app", null);
      focusDialog("app");
      return;
    }
    closeAppModalNow("playlist-form");
    return;
  }
  closeAppModalNow(modal);
}

/* ---------- App 标签编辑（在线保存、冲突、离线） ---------- */
function syncAppTagDraftFromDom() {
  const draft = state.app.tagDraft;
  if (!draft) return false;
  let found = false;
  Object.keys(APP_TAG_FIELDS).forEach(function (id) {
    const el = byId(id);
    if (el) { draft[APP_TAG_FIELDS[id]] = el.value; found = true; }
  });
  return found;
}
function focusAppTagField() {
  const target = byId("app-tag-title") || qs('#app-screen [data-action="app-tag-save"]') || qs('#app-modal-layer [data-autofocus]');
  if (!focusElement(target)) focusDialog("app");
}
function refreshAppTagModal(focusSelector) {
  if (!refreshAppModalLayer()) renderApp(true);
  if (focusSelector) {
    const target = qs(focusSelector);
    if (focusElement(target)) return;
  }
  focusDialog("app");
}
function openAppTag(trackId, options) {
  const opts = options || {};
  const track = PM.getTrack(trackId);
  if (!track) { showToast("找不到这首歌", "warning"); return false; }
  if (!state.app.connected) { showToast("连接电脑后才能编辑歌曲标签", "warning"); return false; }
  if (!PM.isPcTrack(track)) { showToast(track.local ? "本机歌曲需先回传电脑，再编辑标签" : "电脑曲库中找不到这首歌", "warning"); return false; }
  if (!track.writable) { showToast((track.writableReason || "这首歌的标签只读") + "，无法在 App 中编辑", "warning"); return false; }
  if (!opts.keepOpener) appModalOpener = captureActionFocus() || appModalOpener;
  const app = state.app;
  app.tagDraft = {
    trackId: track.id, baseVersion: track.metadataVersion || 1,
    title: track.title || "", artist: track.artist || "", album: track.album || "",
    year: track.year == null ? "" : String(track.year), genre: track.genre || "",
    trackNo: track.trackNo == null ? "" : String(track.trackNo), lyrics: track.lyrics || "",
    coverPreview: track.coverImage || null,
    dirty: false, offlineDemo: false, failDemo: false, conflictDemo: false, conflict: null, error: null, saving: false
  };
  app.tagConfirm = false;
  app.trackMenuId = null;
  app.modal = "tag";
  renderApp(true);
  focusAppTagField();
  return true;
}
function tagLatestSnapshot(track, bump, titleOverride) {
  return {
    title: titleOverride != null ? titleOverride : track.title,
    artist: track.artist, album: track.album, year: track.year, genre: track.genre, trackNo: track.trackNo,
    lyrics: track.lyrics || "", lyricsSource: track.lyricsSource || null,
    coverImage: track.coverImage || null,
    metadataVersion: (track.metadataVersion || 1) + (bump ? 1 : 0)
  };
}
function tagMineSnapshot(draft, track) {
  return {
    title: draft.title, artist: draft.artist, album: draft.album, year: draft.year, genre: draft.genre,
    trackNo: draft.trackNo, lyrics: draft.lyrics, coverPreview: draft.coverPreview || null,
    coverImage: (track && track.coverImage) || null
  };
}
function validateAppTagDraft(draft, track) {
  const title = String(draft.title == null ? "" : draft.title).trim();
  if (!title) return { ok: false, field: "app-tag-title", message: "标题不能为空（草稿已保留）。" };
  const yearText = String(draft.year == null ? "" : draft.year).trim();
  let year = track.year;
  if (yearText !== "") {
    if (!/^[0-9]+$/.test(yearText) || Number(yearText) > 9999) return { ok: false, field: "app-tag-year", message: "年份应为 0–9999 的整数（草稿已保留）。" };
    year = parseInt(yearText, 10);
  }
  const noText = String(draft.trackNo == null ? "" : draft.trackNo).trim();
  let trackNo = track.trackNo;
  if (noText !== "") {
    if (!/^[0-9]+$/.test(noText) || Number(noText) < 1 || Number(noText) > 999) return { ok: false, field: "app-tag-trackno", message: "音轨号应为 1–999 的整数（草稿已保留）。" };
    trackNo = parseInt(noText, 10);
  }
  return {
    ok: true, title: title,
    artist: String(draft.artist == null ? "" : draft.artist).trim(),
    album: String(draft.album == null ? "" : draft.album).trim(),
    genre: String(draft.genre == null ? "" : draft.genre).trim(),
    year: year, trackNo: trackNo,
    lyrics: String(draft.lyrics == null ? "" : draft.lyrics).trim(),
    cover: draft.coverPreview || null
  };
}
function appTagSetError(message, focusSelector) {
  const draft = state.app.tagDraft;
  if (draft) { draft.error = message; draft.saving = false; }
  refreshAppTagModal(focusSelector || null);
}
function closeAppTagAfterSuccess() {
  const app = state.app;
  app.tagDraft = null;
  app.tagConfirm = false;
  app.modal = null;
  renderApp(true);
  restoreAppModalOpener();
}
function applyTagValuesToTrack(track, values) {
  track.title = values.title;
  track.artist = values.artist;
  track.album = values.album;
  track.genre = values.genre;
  track.year = values.year;
  track.trackNo = values.trackNo;
  track.lyrics = values.lyrics;
  track.lyricsSource = values.lyrics ? "内嵌 LRC · 已编辑" : null;
  track.coverImage = values.cover || null;
  track.updatedAt = Date.now();
}
function updateAppTagLiveDom() {
  const draft = state.app.tagDraft;
  if (!draft) return;
  const track = PM.getTrack(draft.trackId);
  if (!track) return;
  const isPc = PM.isPcTrack(track);
  const writable = !!track.writable;
  const saving = !!draft.saving;
  const connected = !!state.app.connected;
  const conflict = !!draft.conflict;
  const dirty = !!draft.dirty;
  const titleEmpty = !String(draft.title == null ? "" : draft.title).trim();
  const saveReasons = [];
  if (!isPc) saveReasons.push("只能编辑电脑曲库中的曲目。");
  if (!writable) saveReasons.push(track.writableReason || "此曲目为只读，不能写入标签。");
  if (!connected) saveReasons.push("未连接电脑，无法保存；草稿已保留。");
  else if (draft.offlineDemo) saveReasons.push("演示条件“模拟连接中断”开启中，保存已禁用。");
  if (conflict) saveReasons.push("存在版本冲突，请先重新载入电脑版本或基于最新版重新应用我的修改。");
  if (saving) saveReasons.push("正在保存并等待电脑回读校验…");
  if (!conflict && !saving && dirty && titleEmpty && isPc && writable) saveReasons.push("标题不能为空；请填写标题后再保存。");
  if (!saveReasons.length && !dirty) saveReasons.push("尚未修改任何字段；修改后可保存。");
  const canSave = isPc && writable && connected && !draft.offlineDemo && !conflict && !saving && dirty && !titleEmpty;
  const layer = byId("app-modal-layer") || byId("app-screen");
  if (!layer) return;
  const btn = qs('[data-action="app-tag-save"]', layer);
  if (btn) {
    btn.disabled = !canSave;
    if (canSave) btn.removeAttribute("aria-disabled"); else btn.setAttribute("aria-disabled", "true");
  }
  const note = byId("app-tag-save-note");
  if (note) {
    const span = note.querySelector("span");
    if (span) span.textContent = canSave ? "保存会提交到电脑：文本与封面同一次写入，成功后标签版本 +1；失败或冲突不会写入任何字段。" : saveReasons.join(" ");
  }
  const badge = qs(".app-tag-sheet .app-form-context .badge", layer);
  if (badge) {
    badge.textContent = dirty ? "有未保存修改" : "未修改";
    badge.classList.toggle("accent", dirty);
    badge.classList.toggle("outline", !dirty);
  }
}
function updateAppPlaylistFormLiveDom() {
  const form = state.app.playlistForm;
  if (!form) return;
  const connected = !!state.app.connected;
  const isQueue = form.source === "queue";
  const saving = !!form.saving;
  const conflict = !!form.conflict;
  const name = String(form.name == null ? "" : form.name);
  const desc = String(form.description == null ? "" : form.description);
  const trimmedName = name.trim();
  const trimmedDesc = desc.trim();
  const hasKeep = typeof form.keepCount === "number" && isFinite(form.keepCount);
  const keepCount = hasKeep ? form.keepCount : null;
  let blockReason = "";
  if (!connected) blockReason = "未连接电脑，无法保存歌单；请连接电脑后重试（不保留跨重启草稿）。";
  else if (saving) blockReason = "正在保存，请稍候…";
  else if (conflict) blockReason = "电脑端已有更新：请先选择重新载入电脑版本，或基于最新版重新应用我的修改。";
  else if (isQueue && hasKeep && keepCount <= 0) blockReason = "没有可保存到电脑的歌曲；请先上传本机歌曲或调整队列。";
  else if (!trimmedName) blockReason = "请填写歌单名称（1–60 字）。";
  else if (trimmedName.length > 60) blockReason = "歌单名称不能超过 60 字。";
  else if (trimmedDesc.length > 300) blockReason = "歌单描述不能超过 300 字。";
  const layer = byId("app-modal-layer") || byId("app-screen");
  if (!layer) return;
  const btn = qs('[data-action="app-playlist-form-submit"]', layer);
  if (btn) {
    btn.disabled = !!blockReason;
    if (blockReason) btn.setAttribute("aria-disabled", "true"); else btn.removeAttribute("aria-disabled");
  }
  const note = byId("app-playlist-form-reason");
  if (note) {
    const span = note.querySelector("span");
    if (span) span.textContent = blockReason || (isQueue ? "创建成功后会提示并可点“查看”；不会自动跳转或打断当前播放。" : "保存成功后同步到已连接设备；成员、顺序与播放队列不变。");
  }
}
function saveAppTag() {
  const app = state.app;
  const draft = app.tagDraft;
  if (!draft) return;
  syncAppTagDraftFromDom();
  const track = PM.getTrack(draft.trackId);
  if (!track) { appTagSetError("找不到这首歌（草稿已保留）。"); return; }
  if (!app.connected || draft.offlineDemo) {
    appTagSetError("连接电脑后可保存；草稿已保留" + (draft.offlineDemo && app.connected ? "（离线演示）" : "") + "。");
    return;
  }
  if (!PM.isPcTrack(track)) { appTagSetError("仅电脑曲库中的歌曲可在线保存；草稿已保留。"); return; }
  if (!track.writable) { appTagSetError((track.writableReason || "这首歌的标签只读") + "，无法保存；草稿已保留。"); return; }
  if (draft.failDemo) { appTagSetError("保存失败（演示）：电脑端未能写入标签，草稿已保留，可重试。"); return; }
  const valid = validateAppTagDraft(draft, track);
  if (!valid.ok) { appTagSetError(valid.message, "#" + valid.field); return; }
  if (draft.conflictDemo || draft.baseVersion !== (track.metadataVersion || 1)) {
    const latest = draft.conflictDemo
      ? tagLatestSnapshot(track, true, track.title + "（另一设备更新）")
      : tagLatestSnapshot(track, false, track.title);
    draft.conflict = { latest: latest, mine: tagMineSnapshot(draft, track) };
    draft.error = null;
    draft.saving = false;
    refreshAppTagModal();
    return;
  }
  const newVersion = (track.metadataVersion || 1) + 1;
  applyTagValuesToTrack(track, valid);
  track.metadataVersion = newVersion;
  closeAppTagAfterSuccess();
  showToast("已保存并同步到电脑：" + valid.title, "check", { dismissible: true, duration: 6000 });
}
function appTagConflictReload() {
  const app = state.app;
  const draft = app.tagDraft;
  if (!draft || !draft.conflict) return;
  if (!app.connected || draft.offlineDemo) { appTagSetError("连接电脑后才能载入电脑上的最新版本；草稿与冲突信息已保留。"); return; }
  const track = PM.getTrack(draft.trackId);
  const latest = draft.conflict.latest;
  if (!track || !latest) { appTagSetError("找不到这首歌或最新版本信息（草稿已保留）。"); return; }
  track.title = latest.title != null ? latest.title : track.title;
  track.artist = latest.artist != null ? latest.artist : track.artist;
  track.album = latest.album != null ? latest.album : track.album;
  track.genre = latest.genre != null ? latest.genre : track.genre;
  if (latest.year != null && latest.year !== "") track.year = typeof latest.year === "number" ? latest.year : track.year;
  if (latest.trackNo != null && latest.trackNo !== "") track.trackNo = typeof latest.trackNo === "number" ? latest.trackNo : track.trackNo;
  track.lyrics = latest.lyrics || "";
  track.lyricsSource = latest.lyricsSource || (track.lyrics ? "内嵌 LRC" : null);
  track.coverImage = latest.coverImage || null;
  track.metadataVersion = latest.metadataVersion || (track.metadataVersion || 1);
  track.updatedAt = Date.now();
  closeAppTagAfterSuccess();
  showToast("已载入电脑上的最新版本；你的草稿已丢弃", "check", { dismissible: true });
}
function appTagConflictReapply() {
  const app = state.app;
  const draft = app.tagDraft;
  if (!draft || !draft.conflict) return;
  if (!app.connected || draft.offlineDemo) { appTagSetError("连接电脑后才能重新提交；草稿与冲突信息已保留。"); return; }
  syncAppTagDraftFromDom();
  const track = PM.getTrack(draft.trackId);
  if (!track) { appTagSetError("找不到这首歌（草稿已保留）。"); return; }
  if (!track.writable) { appTagSetError((track.writableReason || "这首歌的标签只读") + "，无法保存；草稿已保留。"); return; }
  const valid = validateAppTagDraft(draft, track);
  if (!valid.ok) { appTagSetError(valid.message, "#" + valid.field); return; }
  const latestVersion = draft.conflict.latest && typeof draft.conflict.latest.metadataVersion === "number" ? draft.conflict.latest.metadataVersion : (track.metadataVersion || 1);
  applyTagValuesToTrack(track, valid);
  track.metadataVersion = latestVersion + 1;
  closeAppTagAfterSuccess();
  showToast("已基于电脑最新版本保存你的修改：" + valid.title, "check", { dismissible: true });
}
function appTagStay() {
  const app = state.app;
  app.tagConfirm = false;
  refreshAppModalOrFull(false);
  focusAppTagField();
}
function appTagDiscard() {
  const app = state.app;
  app.tagDraft = null;
  app.tagConfirm = false;
  app.modal = null;
  renderApp(true);
  restoreAppModalOpener();
}
function onAppTagDemoChange(target) {
  const draft = state.app.tagDraft;
  if (!draft) return;
  syncAppTagDraftFromDom();
  const demo = target.dataset ? target.dataset.demo : "";
  if (demo === "offline") draft.offlineDemo = !!target.checked;
  else if (demo === "fail") draft.failDemo = !!target.checked;
  else if (demo === "conflict") draft.conflictDemo = !!target.checked;
  draft.error = null;
  refreshAppTagModal("#" + target.id);
}
function onAppTagCoverFile(target) {
  const draft = state.app.tagDraft;
  if (!draft) return;
  const file = target.files && target.files[0];
  if (!file) return;
  syncAppTagDraftFromDom();
  if (file.type && String(file.type).indexOf("image/") !== 0) {
    draft.error = "请选择图片文件（JPG / PNG / WebP）；草稿已保留。";
    refreshAppTagModal();
    return;
  }
  if (file.size > 5 * 1024 * 1024) {
    draft.error = "封面图片不能超过 5 MB（演示限制）；草稿已保留。";
    refreshAppTagModal();
    return;
  }
  const reader = new FileReader();
  const trackId = draft.trackId;
  reader.onload = function () {
    const current = state.app.tagDraft;
    if (!current || current.trackId !== trackId || state.app.modal !== "tag") return;
    current.coverPreview = String(reader.result || "");
    current.dirty = true;
    current.error = null;
    current.saving = false;
    refreshAppTagModal('[data-action="app-tag-pick-cover"]');
  };
  reader.onerror = function () {
    const current = state.app.tagDraft;
    if (!current) return;
    current.error = "封面读取失败，请重试；草稿已保留。";
    refreshAppTagModal();
  };
  reader.readAsDataURL(file);
}
function openAppTrackMenu(trackId) {
  const track = PM.getTrack(trackId);
  if (!track) { showToast("找不到这首歌", "warning"); return; }
  appModalOpener = captureActionFocus() || appModalOpener;
  state.app.trackMenuId = track.id;
  state.app.modal = "track-menu";
  renderApp(true);
  focusDialog("app");
}
function closeAppTrackMenu() {
  state.app.modal = null;
  state.app.trackMenuId = null;
  renderApp(true);
  restoreAppModalOpener();
}
function appTrackMenuEdit(trackId) {
  const id = trackId || state.app.trackMenuId;
  const track = PM.getTrack(id);
  if (!track) { showToast("找不到这首歌", "warning"); return; }
  if (!state.app.connected) { showToast("连接电脑后才能编辑歌曲信息", "warning"); closeAppTrackMenu(); return; }
  if (!PM.isPcTrack(track)) { showToast(track.local ? "本机歌曲需先回传电脑，再编辑标签" : "电脑曲库中找不到这首歌", "warning"); closeAppTrackMenu(); return; }
  if (!track.writable) { showToast((track.writableReason || "这首歌的标签只读") + "，无法编辑", "warning"); closeAppTrackMenu(); return; }
  if (!openAppTag(track.id, { keepOpener: true })) { closeAppTrackMenu(); }
}

/* ---------- PC 输出设备 ---------- */
function openPcOutput() {
  const pc = state.pc;
  const fromEq = pc.modal === "eq";
  if (fromEq) {
    pc.outputReturnModal = "eq";
  } else {
    pcModalOpener = captureActionFocus() || pcModalOpener;
    pc.outputReturnModal = null;
  }
  pc.outputDialog.error = null;
  pc.modal = "output";
  renderPC(true);
  focusDialog("pc");
}
function pcOutputChoose(el) {
  const pc = state.pc;
  const output = pc.output;
  if (!pc.outputDialog) pc.outputDialog = { failNext: false, error: null };
  const dialog = pc.outputDialog;
  const mode = el && el.dataset && el.dataset.mode === "follow" ? "follow" : "explicit";
  let deviceId = "";
  if (mode === "explicit") {
    deviceId = (el && el.dataset && el.dataset.device) || "";
    const device = PM.outputDevice(deviceId);
    if (!device || !device.active) {
      dialog.error = "无法选择该设备：它已不可用，请选择其他活动设备，或改为跟随系统默认。";
      renderPC(true);
      return;
    }
  }
  if (dialog.failNext) {
    dialog.failNext = false;
    dialog.error = "切换失败：已保留原输出设备与原选择（演示）。";
    renderPC(true);
    showToast("切换输出设备失败（演示），原选择已保留", "warning");
    return;
  }
  if (mode === "follow") {
    output.mode = "follow";
    output.endpointId = null;
  } else {
    output.mode = "explicit";
    output.endpointId = deviceId;
  }
  const summary = PM.outputSummary();
  if (!summary.ready) {
    if (pc.player.playing) pc.player.playing = false;
    dialog.error = "当前输出不可用，已暂停播放（进度保留）：" + summary.detail + "。请改选其他活动设备或跟随系统默认。";
  } else {
    dialog.error = null;
  }
  renderPC(true);
  if (pc.modal === "output") { const chosen = qs('#pc-modal-root [data-action="pc-output-choose"][data-mode="' + mode + '"]'); if (chosen) focusElement(chosen); }
}
function pcOutputToggleDevice(deviceId) {
  const pc = state.pc;
  const output = pc.output;
  if (!pc.outputDialog) pc.outputDialog = { failNext: false, error: null };
  const dialog = pc.outputDialog;
  const device = PM.outputDevice(deviceId);
  if (!device) return;
  const wasActive = !!device.active;
  const wasDefault = output.systemDefaultId === device.id;
  const wasSelected = output.mode === "explicit" && output.endpointId === device.id;
  const readyBefore = PM.outputSummary().ready;
  device.active = !wasActive;
  let defaultChangedTo = null;
  if (!device.active) {
    if (wasDefault) {
      const next = output.devices.filter(function (d) { return d.active; })[0] || null;
      output.systemDefaultId = next ? next.id : null;
      defaultChangedTo = next;
    }
  } else if (!output.systemDefaultId) {
    output.systemDefaultId = device.id;
    defaultChangedTo = device;
  }
  const summary = PM.outputSummary();
  if (!device.active) {
    if (!summary.ready) {
      if (pc.player.playing) pc.player.playing = false;
      if (output.mode === "explicit" && wasSelected) dialog.error = "所选输出设备已断开，已暂停播放；原选择保留，重新接入后可继续使用。";
      else if (output.mode === "follow") dialog.error = "系统默认输出设备已断开，当前没有可用输出设备，已暂停播放。";
      else dialog.error = "输出设备已断开，已暂停播放。";
    } else {
      dialog.error = null;
      if (wasDefault && output.mode === "follow" && defaultChangedTo) showToast("系统默认输出已切换为 " + defaultChangedTo.name + "（演示）", "info");
      else if (wasDefault) showToast("系统默认输出已切换，当前显式选择不受影响（演示）", "info");
    }
  } else if (summary.ready) {
    if (!readyBefore) {
      dialog.error = "设备已重新接入，播放保持暂停；点击播放后将使用当前选择。";
      showToast("输出设备已重新接入；不会自动恢复播放", "info");
    } else {
      dialog.error = null;
      showToast("输出设备已重新接入（演示）", "info");
    }
  } else {
    dialog.error = output.mode === "explicit"
      ? "该设备已重新接入，但当前显式选择的输出设备仍不可用；可改选此设备或跟随系统默认。"
      : "该设备已重新接入，但当前仍没有可用的输出设备。";
  }
  renderPC(true);
  const btn = qs('#pc-modal-root [data-action="pc-output-toggle-device"][data-device="' + deviceId + '"]');
  if (!focusElement(btn)) focusDialog("pc");
}

/* ---------- PC 上传保存目录 ---------- */
function openPcUploadDir() {
  const pc = state.pc;
  pcModalOpener = captureActionFocus() || pcModalOpener;
  pc.uploadDirDraft = { path: pc.uploadDir, checked: false, result: null, failWriteDemo: false };
  pc.modal = "upload-dir";
  renderPC(true);
  focusDialog("pc");
  const input = byId("pc-upload-dir-input");
  if (input) { focusElement(input); try { input.setSelectionRange(0, input.value.length); } catch (e) { /* ignore */ } }
}
function pcUploadDirCheck() {
  const pc = state.pc;
  const draft = pc.uploadDirDraft;
  if (!draft) return;
  const input = byId("pc-upload-dir-input");
  if (input) draft.path = input.value;
  draft.result = PM.validateUploadDir(draft.path, { failWriteDemo: draft.failWriteDemo });
  draft.checked = true;
  if (draft.result.ok) draft.path = draft.result.normalized;
  if (!refreshPcModalRoot()) renderPC(true);
  const btn = qs('#pc-modal-root [data-action="pc-upload-dir-check"]');
  if (!focusElement(btn)) focusDialog("pc");
}
function pcUploadDirConfirm() {
  const pc = state.pc;
  const draft = pc.uploadDirDraft;
  if (!draft) return;
  const input = byId("pc-upload-dir-input");
  if (input) draft.path = input.value;
  const result = PM.validateUploadDir(draft.path, { failWriteDemo: draft.failWriteDemo });
  draft.result = result;
  draft.checked = true;
  if (!result.ok) {
    if (!refreshPcModalRoot()) renderPC(true);
    const btn = qs('#pc-modal-root [data-action="pc-upload-dir-check"]');
    if (!focusElement(btn)) focusDialog("pc");
    return;
  }
  const normalized = result.normalized;
  if (result.kind === "new") {
    const lower = normalized.toLowerCase();
    const exists = (pc.extraLibraryRoots || []).some(function (root) { return String(root.path || "").toLowerCase() === lower; });
    if (!exists) pc.extraLibraryRoots = (pc.extraLibraryRoots || []).concat([{ path: normalized, kind: "uploads" }]);
  }
  pc.uploadDir = normalized;
  pc.modal = null;
  pc.uploadDirDraft = null;
  renderPC(true);
  restorePcModalOpener();
  showToast("已更新上传保存目录，仅影响之后发起的上传；已有文件与进行中的上传任务不受影响。", "check", { dismissible: true, duration: 6000 });
}

/* ---------- 扫描、上传、连接、下载、歌词 ---------- */
function startScan() {
  if (state.pc.scanning) return;
  state.pc.scanning = true;
  renderPC(true);
  window.setTimeout(function () {
    state.pc.scanning = false;
    renderIfActive("pc", true);
    showToast("扫描完成 · 媒体库已是最新");
  }, 1800);
}
function stopUploadTimer() {
  if (uploadTimer) { window.clearInterval(uploadTimer); uploadTimer = null; }
}
function startUpload() {
  const app = state.app;
  if (!app.connected) { showToast("请先连接电脑", "warning"); return; }
  const pending = app.uploads.filter(function (u) { return u.status === "pending"; });
  if (!pending.length) return;
  pending.forEach(function (u) { u.status = "uploading"; });
  if (app.modal === "upload") renderApp(true);
  stopUploadTimer();
  uploadTimer = window.setInterval(function () {
    const active = app.uploads.filter(function (u) { return u.status === "uploading"; });
    if (!active.length) { stopUploadTimer(); return; }
    active.forEach(function (u) {
      u.progress = Math.min(100, u.progress + 9 + Math.floor(Math.random() * 10));
      if (u.progress >= 100) { u.progress = 100; u.status = "done"; }
    });
    if (state.platform === "app" && app.modal === "upload") {
      active.forEach(function (u) {
        const row = document.querySelector('[data-upload-row="' + u.trackId + '"]');
        if (!row) return;
        const bar = row.querySelector(".upload-progress i");
        const percent = row.querySelector("[data-upload-percent]");
        if (bar) bar.style.setProperty("--value", u.progress + "%");
        if (percent) percent.textContent = u.progress + "%";
      });
    }
    if (!app.uploads.some(function (u) { return u.status === "uploading"; })) {
      stopUploadTimer();
      showToast("上传完成 · 曲目已加入电脑音乐库");
      if (state.platform === "app" && app.modal === "upload") renderApp(true);
    }
  }, 700);
}
function addUpload(trackId) {
  const app = state.app;
  const track = PM.getTrack(trackId);
  if (!track) return false;
  if (!app.connected) { showToast("请先连接电脑，再回传本机音乐", "warning"); return false; }
  if (app.uploads.some(function (u) { return u.trackId === trackId; })) { showToast("这首歌已在上传队列中", "warning"); return false; }
  /* 任务创建时固定目标目录：之后更改上传目录不会改变已有任务 */
  app.uploads.push({ trackId: trackId, progress: 0, status: "pending", destinationDir: state.pc.uploadDir });
  app.modal = "upload";
  renderApp(true);
  focusDialog("app");
  showToast("已加入上传队列（保存到 " + state.pc.uploadDir + "）");
  return true;
}
function connectAppDemo() {
  const app = state.app;
  const editing = app.modal === "tag" || app.modal === "playlist-form";
  app.connected = true;
  if (!editing) app.modal = null;
  PM.syncDevicesWithApp();
  if (state.platform === "app") {
    renderApp(true);
    if (!editing) restoreAppModalOpener();
  } else renderPC(true);
  showToast("已连接：家里的电脑（演示）");
}
function disconnectApp() {
  stopUploadTimer();
  const app = state.app;
  app.uploads.forEach(function (u) { if (u.status === "uploading") u.status = "pending"; });
  app.connected = false;
  const editing = app.modal === "tag" || app.modal === "playlist-form";
  if (!editing) app.modal = null;
  if (app.source === "remote" && app.downloads.length) app.source = "offline";
  PM.syncDevicesWithApp();
  const current = app.player.queue.length ? PM.currentTrack("app") : null;
  if (app.player.playing && current && !canPlayApp(current)) app.player.playing = false;
  if (state.platform === "app") {
    renderApp(true);
    if (!editing) restoreAppModalOpener();
  } else renderPC(true);
  showToast(editing ? "已断开与家里的电脑的连接；未保存的草稿仍保留，重连后可继续" : "已断开与家里的电脑的连接");
}
function toggleDownload(albumId) {
  const app = state.app;
  const album = PM.albumsById.get(albumId);
  if (!album) return;
  const index = app.downloads.indexOf(albumId);
  if (index < 0 && !app.connected) { showToast("连接电脑后才能下载专辑", "warning"); return; }
  if (index >= 0) {
    app.downloads.splice(index, 1);
    const current = app.player.queue.length ? PM.currentTrack("app") : null;
    if (app.player.playing && !canPlayApp(current)) app.player.playing = false;
    showToast("已移除离线下载：" + album.title);
  } else {
    app.downloads.push(albumId);
    showToast("已下载到离线：" + album.title);
  }
  if (state.platform === "app") renderApp(true);
}
function demoOnlineLyrics(track) {
  return [
    "[00:00.00] " + track.title,
    "[00:16.00] 晚风穿过窗台，把今天轻轻放下",
    "[00:34.00] 有些话不必说完，也能被听见",
    "[00:52.00] 让这首歌陪你，把剩下的路走完",
    "[01:10.00] （在线匹配歌词 · 演示内容）"
  ].join(String.fromCharCode(10));
}
function matchLyrics(track) {
  if (!track) return;
  track.lyrics = demoOnlineLyrics(track);
  track.lyricsSource = "在线 · LRCLIB";
  showToast("已从 LRCLIB 匹配到同步歌词（演示）");
}
function updateEqChrome(target, options) {
  const eqScope = target.closest ? target.closest(".eq") : null;
  if (!eqScope) return;
  const opts = options || {};
  if (!opts.keepPreset) {
    qsa(".eq-preset", eqScope).forEach(function (button) {
      button.classList.remove("is-active");
      button.setAttribute("aria-pressed", "false");
    });
  }
  const current = qs("[data-eq-current]", eqScope);
  if (current) current.textContent = PM.eqCurrentName();
}

/* ---------- 歌单菜单的外部点击处理 ---------- */
function isInsidePlaylistMenu(target) {
  if (!target || !target.closest) return false;
  return !!target.closest('[role="menu"], [data-playlist-menu], .pl-menu, .playlist-menu, .app-inline-menu, .inline-menu, .menu-popover, .pop-menu, [data-menu-root]');
}
function closePcPlaylistMenuOutside() {
  if (!state.pc.playlistMenuOpen) return false;
  state.pc.playlistMenuOpen = false;
  if (!refreshPcMain()) renderPC(true);
  focusElement(qs('#pc-app [data-action="pc-toggle-playlist-menu"]'));
  return true;
}
function closeAppPlaylistMenuOutside() {
  if (!state.app.playlistMenuOpen) return false;
  state.app.playlistMenuOpen = false;
  if (state.app.modal) { if (!refreshAppModalLayer()) renderApp(true); } else renderApp(true);
  focusElement(qs('#app-screen [data-action="app-toggle-playlist-menu"]'));
  return true;
}

/* ---------- 动作分发 ---------- */
function handleAction(el, event) {
  const action = el.dataset ? el.dataset.action : "";
  if (!action) return;
  if (state.update.noticeOpen && action.indexOf("update-notice") !== 0) return;
  const platform = state.platform;
  const menuWasOpen = state.pc.menuOpen;
  const data = el.dataset || {};

  // 顺序编辑未保存时拦截离开操作
  if (guardOrderLeave(action, el, event)) return;

  if (platform === "pc" && state.pc.menuOpen && action !== "pc-toggle-menu") state.pc.menuOpen = false;
  if (state.pc.playlistMenuOpen && action !== "pc-toggle-playlist-menu" && action !== "pc-playlist-edit" && action !== "pc-delete-playlist") state.pc.playlistMenuOpen = false;
  if (state.app.playlistMenuOpen && action !== "app-toggle-playlist-menu" && action !== "app-playlist-edit" && action !== "app-playlist-add-open" && action !== "app-delete-playlist") state.app.playlistMenuOpen = false;

  switch (action) {
    /* ===== 全局：更新说明 / 更新检查 / 关于 ===== */
    case "update-notice-allow": finishUpdateNotice("allow"); return;
    case "update-notice-manual": finishUpdateNotice("manual"); return;
    case "update-check": requestUpdateCheck("manual"); return;
    case "update-toggle-auto": {
      const u = state.update;
      u.autoCheckEnabled = !u.autoCheckEnabled;
      if (u.autoCheckEnabled) scheduleAutoUpdateCheck(); else cancelAutoUpdateCheck();
      refreshUpdateUI();
      return;
    }
    case "update-toast-view": viewUpdateCard(platform); return;
    case "about-open-doc": {
      const doc = data.doc || "";
      if (!PM.aboutDocs || !PM.aboutDocs[doc]) return;
      if (platform === "pc") { state.pc.aboutDoc = doc; openPcModal("about-doc", doc); }
      else { state.app.aboutDoc = doc; openAppModal("about-doc", doc); }
      return;
    }

    /* ===== PC：导航与列表 ===== */
    case "pc-toggle-menu": {
      state.pc.menuOpen = !state.pc.menuOpen;
      renderPC(true);
      if (state.pc.menuOpen) focusElement(qs('.pc-sidebar [data-action="pc-nav"]'));
      else focusElement(qs(".pc-menu-btn"));
      return;
    }
    case "pc-nav": {
      const pc = state.pc;
      const target = data.view || "library";
      pc.search = "";
      pc.queueOpen = false;
      pc.albumId = null;
      pc.orderConfirm = false;
      resetPlaylistTransient(pc);
      if (target === "library") {
        let tab = pc.lastLibraryTab;
        if (tab !== "albums" && tab !== "artists" && tab !== "folders") tab = "albums";
        pc.tab = tab;
        pc.lastLibraryTab = tab;
        pc.view = "library";
      } else if (target === "allTracks") {
        pc.view = "allTracks";
        pc.tab = "tracks";
        pc.lastLibraryTab = "tracks";
        pc.allSongsFollow = true;
      } else if (target === "recent" || target === "favorites" || target === "settings") {
        pc.view = target;
      } else {
        pc.view = "library";
      }
      renderPC(false);
      if (menuWasOpen) focusElement(qs(".pc-menu-btn"));
      return;
    }
    case "pc-open-settings": {
      const pc = state.pc;
      pc.search = "";
      pc.queueOpen = false;
      pc.albumId = null;
      pc.view = "settings";
      resetPlaylistTransient(pc);
      renderPC(false);
      return;
    }
    case "pc-tab": {
      const pc = state.pc;
      const tab = data.tab || "albums";
      pc.search = "";
      pc.albumId = null;
      pc.queueOpen = false;
      resetPlaylistTransient(pc);
      if (tab === "tracks") {
        pc.view = "allTracks";
        pc.tab = "tracks";
        pc.lastLibraryTab = "tracks";
        pc.allSongsFollow = true;
      } else if (tab === "albums" || tab === "artists" || tab === "folders") {
        pc.view = "library";
        pc.tab = tab;
        pc.lastLibraryTab = tab;
      } else {
        pc.view = "library";
        pc.tab = "albums";
        pc.lastLibraryTab = "albums";
      }
      renderPC(false);
      return;
    }
    case "pc-album": {
      const pc = state.pc;
      pc.view = "album";
      pc.albumId = data.album || null;
      pc.search = "";
      pc.queueOpen = false;
      resetPlaylistTransient(pc);
      renderPC(false);
      return;
    }
    case "pc-playlist": {
      const pc = state.pc;
      resetPlaylistTransient(pc);
      pc.view = "playlist";
      pc.playlistId = data.playlist || null;
      pc.albumId = null;
      pc.search = "";
      pc.queueOpen = false;
      renderPC(false);
      return;
    }
    case "pc-search-suggest":
    case "pc-search-artist": {
      const pc = state.pc;
      const query = data.query || "";
      pc.search = query;
      pc.queueOpen = false;
      if (query.trim()) resetPlaylistTransient(pc);
      renderPC(false);
      focusInputAt("pc-search", query.length, query.length);
      return;
    }
    case "pc-clear-search": {
      const pc = state.pc;
      pc.search = "";
      if (pc.view === "allTracks") pc.allSongsFollow = true;
      renderPC(false);
      focusInputAt("pc-search", 0, 0);
      return;
    }
    case "pc-scan": startScan(); return;
    case "pc-open-pair": openPcModal("pair"); return;
    case "pc-open-eq": openPcModal("eq"); return;
    case "pc-open-tag": {
      const track = PM.getTrack(data.track);
      if (!track) return;
      if (track.writable === false) { showToast((track.writableReason || "这首歌的标签只读") + "，无法编辑", "info"); return; }
      openPcModal("tag", track.id);
      return;
    }
    case "pc-close-modal": requestClosePcModal(); return;
    case "pc-open-player": openPcPlayer(); return;
    case "pc-close-player": closePcPlayer(); return;
    case "pc-toggle-queue": {
      state.pc.queueOpen = !state.pc.queueOpen;
      renderPC(true);
      return;
    }
    case "pc-play-track": startTrack("pc", data.track, data.context || "all"); return;
    case "pc-play-album": startAlbum("pc", data.album); return;
    case "pc-play-playlist": startPlaylist("pc", data.playlist); return;
    case "pc-play-queue-index": playQueueIndex("pc", parseInt(data.index, 10)); return;
    case "pc-queue-remove": {
      const index = parseInt(data.index, 10);
      queueRemove("pc", index);
      focusQueueRow("pc", index);
      return;
    }
    case "pc-queue-up":
    case "pc-queue-down": {
      const index = parseInt(data.index, 10);
      queueMove("pc", index, action === "pc-queue-up" ? -1 : 1);
      focusQueueMove("pc", data.track, action);
      return;
    }
    case "pc-queue-clear": queueClear("pc"); focusQueueRow("pc", 0); return;
    case "pc-add-album-queue": {
      const ids = PM.albumTracks(data.album).map(function (t) { return t.id; });
      queueAppend("pc", ids, "已加入播放队列");
      return;
    }
    case "pc-add-playlist-queue": {
      const ids = PM.resolveQueueIds("playlist:" + data.playlist, "pc");
      queueAppend("pc", ids, "已加入播放队列");
      return;
    }
    case "pc-queue-save-playlist": openQueuePlaylistFormPc(); return;
    case "pc-toggle-fav": handleFavorite("pc", el); return;
    case "pc-play-pause": togglePlay("pc"); return;
    case "pc-next": manualSkip("pc", 1); return;
    case "pc-prev": manualSkip("pc", -1); return;
    case "pc-match-lyrics": {
      const player = PM.player("pc");
      const track = PM.getTrack(data.track) || (player.queue.length ? PM.currentTrack("pc") : null);
      if (!track) return;
      matchLyrics(track);
      renderPC(true);
      return;
    }
    case "pc-tag-match-lyrics": {
      const draft = state.pc.tagDraft;
      const track = draft ? PM.getTrack(draft.trackId) : null;
      if (!track || !draft) return;
      const text = demoOnlineLyrics(track);
      const textarea = byId("tag-lyrics");
      if (textarea) textarea.value = text;
      draft.lyrics = text;
      state.pc.tagDirty = true;
      tagReturnFocusId = "tag-lyrics";
      showToast("已从 LRCLIB 匹配到歌词（演示），保存后生效");
      return;
    }
    case "pc-pick-cover": {
      const input = byId("tag-cover-file");
      if (input) input.click();
      return;
    }
    case "pc-tag-save": savePcTag(); return;
    case "pc-tag-keep": {
      state.pc.tagConfirm = false;
      if (!refreshPcModalRoot()) renderPC(true);
      focusTagReturn();
      return;
    }
    case "pc-tag-discard": {
      state.pc.tagDirty = false;
      state.pc.tagConfirm = false;
      closePcModalNow("tag");
      return;
    }
    case "pc-unpair-device": {
      const deviceId = data.device;
      const device = (state.pc.devices || []).find(function (item) { return item.id === deviceId; });
      state.pc.devices = (state.pc.devices || []).filter(function (item) { return item.id !== deviceId; });
      if (deviceId === "d1") {
        state.app.connected = false;
        const appCurrent = state.app.player.queue.length ? PM.currentTrack("app") : null;
        if (state.app.player.playing && appCurrent && !canPlayApp(appCurrent)) state.app.player.playing = false;
        if (state.app.source === "remote" && state.app.downloads.length) state.app.source = "offline";
      }
      PM.syncDevicesWithApp();
      renderPC(true);
      if (device) showToast("已解除与 " + device.name + " 的配对");
      return;
    }

    /* ===== PC：播放模式 / 定位 / 排序 / 编辑顺序 ===== */
    case "pc-open-play-mode": openPcModal("play-mode"); return;
    case "pc-set-play-mode": pcSetPlayMode(data.mode); return;
    case "pc-locate-current": locateCurrent("pc"); return;
    case "pc-song-sort-dir": toggleSongSortDir(); return;
    case "pc-order-edit": startOrderEditing(); return;
    case "pc-order-save": saveOrderEditing(); return;
    case "pc-order-cancel": cancelOrderEditing(); return;
    case "pc-order-leave": discardOrderEditingAndLeave(); return;
    case "pc-order-stay": {
      state.pc.orderConfirm = false;
      renderPC(true);
      focusOrderReturn();
      return;
    }
    case "pc-order-up":
    case "pc-order-down":
    case "pc-order-top":
    case "pc-order-bottom": {
      let index = parseInt(data.index, 10);
      if (isNaN(index)) {
        const row = el.closest ? el.closest("[data-order-row], [data-order-index]") : null;
        if (row) index = Number(row.dataset.orderIndex);
      }
      if (isNaN(index)) return;
      orderMove(index, action.replace("pc-order-", ""));
      return;
    }

    /* ===== PC：添加到歌单选择器 ===== */
    case "pc-open-add-to-playlist": openPcPlaylistPicker(data.track); return;
    case "pc-playlist-pick": pcPlaylistPick(data.playlist); return;
    case "pc-pick-new-toggle": pcPickNewToggle(); return;
    case "pc-pick-create": pcPickCreate(); return;

    /* ===== PC：歌单表单 / 添加 / 移除 / 删除 ===== */
    case "pc-playlist-edit": openPlaylistEditForm("pc", data.playlist || state.pc.playlistId); return;
    case "pc-playlist-add-open": openPlaylistAdd("pc", data.playlist || state.pc.playlistId); return;
    case "pc-toggle-playlist-menu": pcTogglePlaylistMenu(); return;
    case "pc-delete-playlist": openPlaylistDelete("pc", data.playlist || state.pc.playlistId); return;
    case "pc-confirm-delete-playlist": confirmDeletePlaylist("pc", el); return;
    case "pc-playlist-form-submit": submitPlaylistForm("pc"); return;
    case "pc-playlist-form-cancel": requestClosePlaylistForm("pc"); return;
    case "pc-playlist-form-stay": stayPlaylistForm("pc"); return;
    case "pc-playlist-form-discard": discardPlaylistForm("pc"); return;
    case "pc-playlist-conflict-reload": playlistConflictReload("pc"); return;
    case "pc-playlist-conflict-reapply": playlistConflictReapply("pc"); return;
    case "pc-playlist-add-toggle": pcPlaylistAddToggle(data.track); return;
    case "pc-playlist-add-submit": submitPlaylistAdd("pc"); return;
    case "pc-playlist-remove-track": playlistRemoveTrack("pc", data.track); return;
    case "pc-playlist-select-toggle": togglePlaylistSelection("pc"); return;
    case "pc-playlist-select-cancel": playlistSelectCancel("pc"); return;
    case "pc-playlist-select-track": playlistSelectTrack("pc", data.track); return;
    case "pc-playlist-remove-selected": playlistRemoveSelectedOpen("pc"); return;
    case "pc-playlist-remove-confirm": playlistRemoveConfirm("pc"); return;
    case "pc-playlist-remove-cancel": playlistRemoveCancel("pc"); return;
    case "pc-view-playlist": viewPlaylistFromToast("pc", data.playlist); return;
    case "pc-undo-playlist-remove": undoPlaylistRemove("pc", data.playlist, data.track, data.index); return;

    /* ===== PC：输出设备 / 上传目录 ===== */
    case "pc-open-output": openPcOutput(); return;
    case "pc-output-choose": pcOutputChoose(el); return;
    case "pc-output-toggle-device": pcOutputToggleDevice(data.device); return;
    case "pc-open-upload-dir": openPcUploadDir(); return;
    case "pc-upload-dir-check": pcUploadDirCheck(); return;
    case "pc-upload-dir-confirm": pcUploadDirConfirm(); return;
    case "pc-open-upload-folder": {
      const draft = state.pc.uploadDirDraft;
      const path = draft && draft.path ? draft.path : state.pc.uploadDir;
      showToast("演示：正式版本会在资源管理器中打开目录：" + path + "；当前原型不会访问文件系统。", "folder");
      return;
    }

    /* ===== 音效 / 主题 / 通用设置 ===== */
    case "eq-mode": {
      state.eq.mode = data.mode || "simple";
      if (platform === "app") renderApp(true); else renderPC(true);
      return;
    }
    case "eq-preset": {
      PM.eqApplyPreset(data.preset);
      if (platform === "app") renderApp(true); else renderPC(true);
      return;
    }
    case "eq-loudness": {
      state.eq.replayGain = state.eq.replayGain === "off" ? "track" : "off";
      state.eq.presetId = null;
      if (platform === "app") renderApp(true); else renderPC(true);
      return;
    }
    case "eq-reset": {
      PM.eqReset();
      if (platform === "app") renderApp(true); else renderPC(true);
      showToast("已恢复默认音效");
      return;
    }
    case "set-theme": applyTheme(data.theme === "light" ? "light" : "dark"); return;
    case "toggle-option": {
      const option = data.option;
      if (option && Object.prototype.hasOwnProperty.call(state.options, option)) state.options[option] = !state.options[option];
      renderPC(true);
      return;
    }

    /* ===== App：导航 / 弹层 ===== */
    case "app-tab": {
      const app = state.app;
      const prevTab = app.tab;
      const prevSource = app.source;
      app.tab = data.tab || "home";
      if (data.source === "remote" || data.source === "local" || data.source === "offline") app.source = data.source;
      resetPlaylistTransient(app);
      const enteringRemote = app.tab === "library" && app.source === "remote" && (prevTab !== "library" || prevSource !== "remote");
      if (enteringRemote) app.allSongsFollow = true;
      renderApp(false);
      return;
    }
    case "app-source": {
      const app = state.app;
      const src = data.source === "local" || data.source === "offline" ? data.source : "remote";
      const prev = app.source;
      app.source = src;
      resetPlaylistTransient(app);
      if (src === "remote" && prev !== "remote") app.allSongsFollow = true;
      renderApp(false);
      return;
    }
    case "app-go-local": {
      const app = state.app;
      app.tab = "library";
      app.source = "local";
      app.modal = null;
      resetPlaylistTransient(app);
      renderApp(false);
      return;
    }
    case "app-go-offline": {
      const app = state.app;
      app.tab = "library";
      app.source = "offline";
      app.modal = null;
      resetPlaylistTransient(app);
      renderApp(false);
      return;
    }
    case "app-grant-local": {
      state.app.localPermission = true;
      state.app.source = "local";
      renderApp(true);
      showToast("已允许访问本机音乐（演示）");
      return;
    }
    case "app-open-pair": openAppModal("pair"); return;
    case "app-open-eq": openAppModal("eq"); return;
    case "app-open-queue": openAppModal("queue"); return;
    case "app-open-lyrics": openAppModal("lyrics"); return;
    case "app-open-upload": openAppModal("upload"); return;
    case "app-open-album": openAppModal("album", data.album); return;
    case "app-open-collection": {
      const app = state.app;
      app.collection = data.collection === "recent" ? "recent" : "favorites";
      openAppModal("collection");
      return;
    }
    case "app-open-playlist": openAppModal("playlist", data.playlist); return;
    case "app-close-modal": requestCloseAppModal(); return;
    case "app-open-player": openAppPlayer(); return;
    case "app-close-player": closeAppPlayer(); return;

    /* ===== App：播放 / 队列 / 收藏 ===== */
    case "app-play-track": startTrack("app", data.track, data.context || "app-remote"); return;
    case "app-play-album": startAlbum("app", data.album); return;
    case "app-play-playlist": startPlaylist("app", data.playlist); return;
    case "app-play-queue-index": playQueueIndex("app", parseInt(data.index, 10)); return;
    case "app-queue-remove": {
      const index = parseInt(data.index, 10);
      queueRemove("app", index);
      focusQueueRow("app", index);
      return;
    }
    case "app-queue-up":
    case "app-queue-down": {
      const index = parseInt(data.index, 10);
      queueMove("app", index, action === "app-queue-up" ? -1 : 1);
      focusQueueMove("app", data.track, action);
      return;
    }
    case "app-queue-clear": queueClear("app"); focusQueueRow("app", 0); return;
    case "app-queue-save-playlist": openQueuePlaylistFormApp(); return;
    case "app-toggle-fav": handleFavorite("app", el); return;
    case "app-play-pause": togglePlay("app"); return;
    case "app-next": manualSkip("app", 1); return;
    case "app-prev": manualSkip("app", -1); return;
    case "app-open-play-mode": openAppModal("play-mode"); return;
    case "app-set-play-mode": appSetPlayMode(data.mode); return;
    case "app-remote-view": {
      const app = state.app;
      const next = data.view === "albums" ? "albums" : "tracks";
      app.remoteView = next;
      if (next === "tracks") app.allSongsFollow = true;
      renderApp(true);
      return;
    }
    case "app-locate-current": locateCurrent("app"); return;

    /* ===== App：上传 / 下载 / 连接 / 设置 ===== */
    case "app-download-album": toggleDownload(data.album); return;
    case "app-download-current": {
      const player = PM.player("app");
      const cur = player.queue.length ? PM.currentTrack("app") : null;
      if (!cur) return;
      if (cur.albumId) toggleDownload(cur.albumId);
      else showToast("本机歌曲无需下载，可直接播放", "info");
      return;
    }
    case "app-add-upload": addUpload(data.track); return;
    case "app-add-upload-current": {
      const player = PM.player("app");
      const cur = player.queue.length ? PM.currentTrack("app") : null;
      if (!cur) return;
      if (!cur.local) { showToast("这首歌已在电脑曲库中，无需回传", "info"); return; }
      addUpload(cur.id);
      return;
    }
    case "app-start-upload": startUpload(); return;
    case "app-connect-demo": connectAppDemo(); return;
    case "app-disconnect": disconnectApp(); return;
    case "app-toggle-option": {
      const option = data.option;
      if (option && Object.prototype.hasOwnProperty.call(state.options, option)) state.options[option] = !state.options[option];
      renderApp(true);
      return;
    }
    case "app-toggle-theme": applyTheme(state.theme === "light" ? "dark" : "light"); return;
    case "app-cycle-cache": {
      const order = ["512 MB", "1 GB", "2 GB"];
      const currentIndex = order.indexOf(state.cacheLimit);
      state.cacheLimit = order[(currentIndex + 1) % order.length];
      renderApp(true);
      showToast("缓存上限已切换为 " + state.cacheLimit);
      return;
    }
    case "app-search-suggest": {
      const app = state.app;
      const query = data.query || "";
      app.search = query;
      if (query.trim()) resetPlaylistTransient(app);
      renderApp(false);
      focusInputAt("app-search-input", query.length, query.length);
      return;
    }
    case "app-clear-search": {
      const app = state.app;
      app.search = "";
      if (app.tab === "library" && app.source === "remote" && app.remoteView === "tracks") app.allSongsFollow = true;
      renderApp(false);
      focusInputAt("app-search-input", 0, 0);
      return;
    }
    case "app-match-lyrics": {
      const player = PM.player("app");
      const track = PM.getTrack(data.track) || (player.queue.length ? PM.currentTrack("app") : null);
      if (!track) return;
      matchLyrics(track);
      renderApp(true);
      return;
    }

    /* ===== App：歌单表单 / 添加 / 移除 / 删除 ===== */
    case "app-playlist-edit": openPlaylistEditForm("app", data.playlist || state.app.playlistId); return;
    case "app-playlist-add-open": openPlaylistAdd("app", data.playlist || state.app.playlistId); return;
    case "app-toggle-playlist-menu": appTogglePlaylistMenu(el); return;
    case "app-delete-playlist": openPlaylistDelete("app", data.playlist || state.app.playlistId); return;
    case "app-confirm-delete-playlist": confirmDeletePlaylist("app", el); return;
    case "app-playlist-form-submit": submitPlaylistForm("app"); return;
    case "app-playlist-form-cancel": requestClosePlaylistForm("app"); return;
    case "app-playlist-form-stay": stayPlaylistForm("app"); return;
    case "app-playlist-form-discard": discardPlaylistForm("app"); return;
    case "app-playlist-conflict-reload": playlistConflictReload("app"); return;
    case "app-playlist-conflict-reapply": playlistConflictReapply("app"); return;
    case "app-playlist-add-toggle": appPlaylistAddToggle(data.track); return;
    case "app-playlist-add-submit": submitPlaylistAdd("app"); return;
    case "app-playlist-remove-track": playlistRemoveTrack("app", data.track); return;
    case "app-playlist-select-toggle": togglePlaylistSelection("app"); return;
    case "app-playlist-select-cancel": playlistSelectCancel("app"); return;
    case "app-playlist-select-track": playlistSelectTrack("app", data.track); return;
    case "app-playlist-remove-selected": playlistRemoveSelectedOpen("app"); return;
    case "app-playlist-remove-confirm": playlistRemoveConfirm("app"); return;
    case "app-playlist-remove-cancel": playlistRemoveCancel("app"); return;
    case "app-view-playlist": viewPlaylistFromToast("app", data.playlist); return;
    case "app-undo-playlist-remove": undoPlaylistRemove("app", data.playlist, data.track, data.index); return;

    /* ===== App：曲目菜单与标签编辑 ===== */
    case "app-track-more": openAppTrackMenu(data.track); return;
    case "app-track-menu-edit": appTrackMenuEdit(data.track || state.app.trackMenuId); return;
    case "app-open-tag": {
      let id = data.track || "";
      if (!id) {
        const player = PM.player("app");
        const cur = player.queue.length ? PM.currentTrack("app") : null;
        if (cur) id = cur.id;
      }
      openAppTag(id);
      return;
    }
    case "app-tag-pick-cover": {
      const input = byId("app-tag-cover-file");
      if (input) input.click();
      return;
    }
    case "app-tag-save": saveAppTag(); return;
    case "app-tag-stay": appTagStay(); return;
    case "app-tag-discard": appTagDiscard(); return;
    case "app-tag-conflict-reload": appTagConflictReload(); return;
    case "app-tag-conflict-reapply": appTagConflictReapply(); return;

    default: return;
  }
}

/* ---------- 遮罩与关闭顶层 ---------- */
function handleBackdropClick(el) {
  if (state.update.noticeOpen) { finishUpdateNotice("manual"); return; }
  if (state.platform === "pc") {
    const pc = state.pc;
    if (pc.orderConfirm) { pc.orderConfirm = false; renderPC(true); focusOrderReturn(); return; }
    if (pc.tagConfirm) { pc.tagConfirm = false; if (!refreshPcModalRoot()) renderPC(true); focusTagReturn(); return; }
    if (pc.playlistRemoveConfirm) { playlistRemoveCancel("pc"); return; }
    if (pc.modal) {
      if (pc.modal === "playlist-pick" || pc.modal === "playlist-add") { requestClosePcModal(); return; }
      requestClosePcModal();
      return;
    }
    if (pc.nowPlayingOpen) { closePcPlayer(); return; }
    if (pc.queueOpen) { pc.queueOpen = false; renderPC(true); focusElement(qs('#pc-app [data-action="pc-toggle-queue"]')); return; }
    if (pc.menuOpen) { pc.menuOpen = false; renderPC(true); focusElement(qs(".pc-menu-btn")); return; }
    if (pc.orderEditing) { closeAllOrderViaBackdrop(); return; }
    return;
  }
  const app = state.app;
  if (app.playlistRemoveConfirm) { playlistRemoveCancel("app"); return; }
  if (app.playlistFormConfirm) { stayPlaylistForm("app"); return; }
  if (app.tagConfirm) { app.tagConfirm = false; refreshAppModalOrFull(false); focusAppTagField(); return; }
  if (app.modal) { requestCloseAppModal(); return; }
  if (app.screen === "player") { closeAppPlayer(); return; }
}
function closeAllOrderViaBackdrop() {
  const pc = state.pc;
  if (!pc.orderEditing) return;
  if (pc.orderDraftDirty) { pc.orderConfirm = true; renderPC(true); focusDialog("pc"); return; }
  pendingOrderIntent = null;
  clearOrderEditing();
  renderPC(true);
  focusElement(qs('#pc-app [data-action="pc-order-edit"]'));
}
function pcEscape() {
  const pc = state.pc;
  if (pc.orderConfirm) { pc.orderConfirm = false; renderPC(true); focusOrderReturn(); return true; }
  if (pc.tagConfirm) { pc.tagConfirm = false; if (!refreshPcModalRoot()) renderPC(true); focusTagReturn(); return true; }
  if (pc.playlistFormConfirm) { stayPlaylistForm("pc"); return true; }
  if (pc.playlistRemoveConfirm) { playlistRemoveCancel("pc"); return true; }
  if (pc.modal) { requestClosePcModal(); return true; }
  if (pc.nowPlayingOpen) { closePcPlayer(); return true; }
  if (pc.queueOpen) { pc.queueOpen = false; renderPC(true); focusElement(qs('#pc-app [data-action="pc-toggle-queue"]')); return true; }
  if (pc.menuOpen) { pc.menuOpen = false; renderPC(true); focusElement(qs(".pc-menu-btn")); return true; }
  if (pc.playlistMenuOpen) {
    pc.playlistMenuOpen = false;
    if (!refreshPcMain()) renderPC(true);
    focusElement(qs('#pc-app [data-action="pc-toggle-playlist-menu"]'));
    return true;
  }
  if (pc.orderEditing) {
    if (pc.orderDraftDirty) { pc.orderConfirm = true; renderPC(true); focusDialog("pc"); }
    else { clearOrderEditing(); renderPC(true); focusElement(qs('#pc-app [data-action="pc-order-edit"]')); }
    return true;
  }
  return false;
}
function closeTopLayer() {
  if (state.update.noticeOpen) { finishUpdateNotice("manual"); return; }
  if (state.platform === "pc") pcEscape(); else appEscape();
}
function appEscape() {
  const app = state.app;
  if (app.playlistRemoveConfirm) { playlistRemoveCancel("app"); return true; }
  if (app.playlistFormConfirm) { stayPlaylistForm("app"); return true; }
  if (app.tagConfirm) { app.tagConfirm = false; refreshAppModalOrFull(false); focusAppTagField(); return true; }
  if (app.playlistMenuOpen) {
    app.playlistMenuOpen = false;
    if (app.modal) { if (!refreshAppModalLayer()) renderApp(true); } else renderApp(true);
    focusElement(qs('#app-screen [data-action="app-toggle-playlist-menu"]'));
    return true;
  }
  if (app.modal) { requestCloseAppModal(); return true; }
  if (app.screen === "player") { closeAppPlayer(); return true; }
  return false;
}

/* ---------- 输入、变更、提交 ---------- */
function clearErrorDomNear(target) {
  if (!target || !target.closest) return;
  const scope = target.closest("form") || target.closest('[data-dialog], .sheet, .modal');
  if (!scope) return;
  qsa(".form-error, .field-error", scope).forEach(function (errEl) { if (errEl.parentNode) errEl.parentNode.removeChild(errEl); });
}
function renderPcSearchResults(start, end) {
  if (typeof PM.pcRenderMainOnly === "function") {
    PM.pcRenderMainOnly();
    maybeAutoLocate("pc");
  } else {
    renderPC(true);
  }
  focusInputAt("pc-search", start, end);
}
function handlePcTagCoverFile(target) {
  const draft = state.pc.tagDraft;
  if (!draft) return;
  const file = target.files && target.files[0];
  if (!file) return;
  syncPcTagDraftFromDom();
  if (file.type && String(file.type).indexOf("image/") !== 0) { showToast("请选择图片文件（JPG / PNG / WebP）", "warning"); return; }
  if (file.size > 5 * 1024 * 1024) { showToast("封面图片不能超过 5 MB（演示限制）", "warning"); return; }
  const reader = new FileReader();
  const trackId = draft.trackId;
  reader.onload = function () {
    const current = state.pc.tagDraft;
    if (!current || current.trackId !== trackId) return;
    syncPcTagDraftFromDom();
    current.coverPreview = String(reader.result || "");
    current.coverDirty = true;
    state.pc.tagDirty = true;
    tagReturnFocusId = "tag-title";
    if (!refreshPcModalRoot()) renderPC(true);
    focusTagReturn();
    showToast("封面已载入预览，保存后写入（演示）");
  };
  reader.readAsDataURL(file);
}
function handleRangeInput(target) {
  const range = target.dataset.range;
  if (!range) return;
  if (range === "pc-seek") {
    state.pc.player.progress = Number(target.value) || 0;
    PM.syncProgressDom("pc");
  } else if (range === "app-seek") {
    state.app.player.progress = Number(target.value) || 0;
    PM.syncProgressDom("app");
  } else if (range === "pc-volume") {
    const player = state.pc.player;
    const value = Number(target.value) || 0;
    player.volume = value / 100;
    player.muted = value === 0;
    PM.updateVolumeDom("pc");
  }
}
function handleEqInput(target) {
  const eq = state.eq;
  const eqScope = target.closest ? target.closest(".eq") : null;
  if (!eqScope) return;
  if (target.dataset.eqSimple) {
    const key = target.dataset.eqSimple;
    PM.eqSetSimple(key, target.value);
    target.style.setProperty("--val", PM.rangePct(eq.simple[key], -12, 12) + "%");
    target.setAttribute("aria-valuetext", PM.fmtDb(eq.simple[key]) + " dB");
    const label = qs('[data-eq-value="simple-' + key + '"]', eqScope);
    if (label) label.textContent = PM.fmtDb(eq.simple[key]) + " dB";
    updateEqChrome(target);
    return;
  }
  if (target.dataset.eqBand) {
    const index = parseInt(target.dataset.eqBand, 10);
    if (isNaN(index)) return;
    PM.eqSetBand(index, target.value);
    target.style.setProperty("--val", PM.rangePct(eq.bands[index], -12, 12) + "%");
    target.setAttribute("aria-valuetext", PM.fmtDb(eq.bands[index]) + " dB");
    const label = qs('[data-eq-band-value="' + index + '"]', eqScope);
    if (label) label.textContent = PM.fmtDb(eq.bands[index]);
    updateEqChrome(target);
    return;
  }
  if (target.hasAttribute("data-eq-preamp")) {
    eq.preamp = Math.max(-12, Math.min(0, Math.round(Number(target.value) || 0)));
    target.style.setProperty("--val", PM.rangePct(eq.preamp, -12, 0) + "%");
    target.setAttribute("aria-valuetext", PM.fmtDb(eq.preamp) + " dB");
    const label = qs('[data-eq-value="preamp"]', eqScope);
    if (label) label.textContent = PM.fmtDb(eq.preamp) + " dB";
    return;
  }
  if (target.dataset.eqPro) {
    const field = target.dataset.eqPro;
    const index = parseInt(target.dataset.index, 10);
    if (isNaN(index) || !eq.parametric[index]) return;
    if (field === "type") {
      eq.parametric[index].type = target.value;
      eq.presetId = null;
      updateEqChrome(target);
      return;
    }
    const value = Number(target.value);
    if (isNaN(value)) return;
    if (field === "freq") {
      eq.parametric[index].freq = Math.max(20, Math.min(20000, value));
      eq.presetId = null;
      updateEqChrome(target);
    } else if (field === "gain") {
      PM.eqSetParametricGain(index, value);
      target.value = eq.parametric[index].gain;
      updateEqChrome(target);
    } else if (field === "q") {
      eq.parametric[index].q = Math.max(0.1, Math.min(10, value));
      eq.presetId = null;
      updateEqChrome(target);
    }
    return;
  }
  if (target.hasAttribute("data-eq-replay")) {
    eq.replayGain = target.value;
    eq.presetId = null;
    updateEqChrome(target);
    return;
  }
}
function onInput(event) {
  const target = event.target;
  if (!target) return;
  const id = target.id || "";
  /* 桌面端搜索：局部刷新结果并保留输入焦点与光标 */
  if (id === "pc-search") {
    const pc = state.pc;
    if (pc.orderEditing && pc.orderDraftDirty && String(target.value || "").trim()) {
      const pendingValue = target.value;
      pendingOrderIntent = function () {
        clearOrderEditing();
        state.pc.search = pendingValue;
        renderPC(false);
        focusInputAt("pc-search", pendingValue.length, pendingValue.length);
      };
      pc.orderConfirm = true;
      renderPC(true);
      focusDialog("pc");
      return;
    }
    const previous = pc.search;
    const start = target.selectionStart;
    const end = target.selectionEnd;
    pc.search = target.value;
    if (!String(previous || "").trim() && String(pc.search || "").trim()) resetPlaylistTransient(pc);
    if (!String(pc.search || "").trim() && pc.view === "allTracks") pc.allSongsFollow = true;
    if (typeof PM.pcRenderMainOnly === "function") { PM.pcRenderMainOnly(); maybeAutoLocate("pc"); focusInputAt("pc-search", start, end); }
    else { renderPC(true); focusInputAt("pc-search", start, end); }
    return;
  }
  if (id === "app-search-input") {
    const app = state.app;
    const previous = app.search;
    const start = target.selectionStart;
    const end = target.selectionEnd;
    app.search = target.value;
    if (!String(previous || "").trim() && String(app.search || "").trim()) resetPlaylistTransient(app);
    if (!String(app.search || "").trim() && app.tab === "library" && app.source === "remote" && app.remoteView === "tracks") app.allSongsFollow = true;
    renderApp(false);
    focusInputAt("app-search-input", start, end);
    return;
  }
  if (id === "pc-upload-dir-input") {
    const draft = state.pc.uploadDirDraft;
    if (!draft) return;
    draft.path = target.value;
    draft.checked = false;
    draft.result = null;
    const resultEl = byId("pc-upload-dir-result");
    if (resultEl) resultEl.innerHTML = "";
    const confirmBtn = byId("pc-upload-dir-confirm");
    if (confirmBtn) confirmBtn.disabled = true;
    return;
  }
  if (id === "pc-pick-search") {
    const picker = state.pc.playlistPicker;
    if (!picker) return;
    const start = target.selectionStart;
    const end = target.selectionEnd;
    picker.query = target.value;
    if (!refreshPcModalRoot()) renderPC(true);
    focusInputAt("pc-pick-search", start, end);
    return;
  }
  if (id === "pc-pick-name" || id === "pc-pick-desc") {
    const picker = state.pc.playlistPicker;
    if (!picker) return;
    if (id === "pc-pick-name") picker.name = target.value; else picker.description = target.value;
    picker.dirty = true;
    if (picker.error) { picker.error = null; clearErrorDomNear(target); }
    updatePcPickerLiveDom();
    return;
  }
  if (id === "pc-playlist-add-search") {
    const add = state.pc.playlistAdd;
    if (!add) return;
    const start = target.selectionStart;
    const end = target.selectionEnd;
    add.query = target.value;
    if (!refreshPcModalRoot()) renderPC(true);
    focusInputAt("pc-playlist-add-search", start, end);
    return;
  }
  if (id === "app-playlist-add-search") {
    const add = state.app.playlistAdd;
    if (!add) return;
    const start = target.selectionStart;
    const end = target.selectionEnd;
    add.query = target.value;
    if (!refreshAppModalLayer()) renderApp(true);
    focusInputAt("app-playlist-add-search", start, end);
    return;
  }
  if (id === "pc-playlist-form-name" || id === "pc-playlist-form-desc") {
    const form = state.pc.playlistForm;
    if (!form) return;
    if (id === "pc-playlist-form-name") form.name = target.value; else form.description = target.value;
    form.dirty = true;
    if (form.error) { form.error = null; clearErrorDomNear(target); }
    updatePcPlaylistFormLiveDom();
    return;
  }
  if (id === "app-playlist-form-name" || id === "app-playlist-form-desc") {
    const form = state.app.playlistForm;
    if (!form) return;
    if (id === "app-playlist-form-name") form.name = target.value; else form.description = target.value;
    form.dirty = true;
    if (form.error) { form.error = null; clearErrorDomNear(target); }
    updateAppPlaylistFormLiveDom();
    return;
  }
  if (Object.prototype.hasOwnProperty.call(APP_TAG_FIELDS, id)) {
    const draft = state.app.tagDraft;
    if (!draft) return;
    draft[APP_TAG_FIELDS[id]] = target.value;
    draft.dirty = true;
    if (draft.error) { draft.error = null; clearErrorDomNear(target); }
    updateAppTagLiveDom();
    return;
  }
  if (Object.prototype.hasOwnProperty.call(PC_TAG_FIELDS, id)) {
    const draft = state.pc.tagDraft;
    if (!draft) return;
    draft[PC_TAG_FIELDS[id]] = target.value;
    state.pc.tagDirty = true;
    tagReturnFocusId = id;
    return;
  }
  if (target.hasAttribute && target.hasAttribute("data-range")) { handleRangeInput(target); return; }
  if (target.closest && target.closest(".eq") && (target.dataset.eqSimple || target.dataset.eqBand || target.hasAttribute("data-eq-preamp") || target.dataset.eqPro || target.hasAttribute("data-eq-replay"))) {
    handleEqInput(target);
  }
}
function onChange(event) {
  const target = event.target;
  if (!target) return;
  const id = target.id || "";
  const dataChange = target.dataset ? (target.dataset.change || "") : "";
  if (id === "pc-sort" || dataChange === "pc-album-sort") { onAlbumSortChange(target.value); return; }
  if (id === "pc-song-sort" || dataChange === "pc-song-sort") { onSongSortChange(target.value); return; }
  if (id === "pc-update-scenario" || id === "app-update-scenario") {
    state.update.demoScenario = normalizeScenario(target.value);
    return;
  }
  if (dataChange === "update-demo-scenario") {
    state.update.demoScenario = normalizeScenario(target.value);
    return;
  }
  if (id === "pc-output-fail-next" || dataChange === "pc-output-fail-next") {
    if (!state.pc.outputDialog) state.pc.outputDialog = { failNext: false, error: null };
    state.pc.outputDialog.failNext = !!target.checked;
    return;
  }
  if (id === "pc-upload-dir-fail-demo" || dataChange === "pc-upload-dir-fail-demo") {
    const draft = state.pc.uploadDirDraft;
    if (!draft) return;
    draft.failWriteDemo = !!target.checked;
    if (draft.checked) {
      const input = byId("pc-upload-dir-input");
      if (input) draft.path = input.value;
      draft.result = PM.validateUploadDir(draft.path, { failWriteDemo: draft.failWriteDemo });
      draft.checked = true;
      if (!refreshPcModalRoot()) renderPC(true);
      focusElement(byId("pc-upload-dir-fail-demo")) || focusDialog("pc");
    }
    return;
  }
  if (dataChange === "app-tag-demo") { onAppTagDemoChange(target); return; }
  if (id === "app-tag-cover-file") { onAppTagCoverFile(target); return; }
  if (id === "tag-cover-file") { handlePcTagCoverFile(target); return; }
  if (dataChange === "pc-playlist-form-demo") { onPlaylistFormDemoChange("pc", target); return; }
  if (dataChange === "app-playlist-form-demo") { onPlaylistFormDemoChange("app", target); return; }
  if (dataChange === "pc-playlist-add-demo") { onPlaylistAddDemoChange("pc", target); return; }
  if (dataChange === "app-playlist-add-demo") { onPlaylistAddDemoChange("app", target); return; }
  if (target.closest && target.closest(".eq") && (target.dataset.eqPro || target.hasAttribute("data-eq-replay"))) {
    handleEqInput(target);
  }
}
function onSubmit(event) {
  const form = event.target;
  if (!form || !form.dataset) return;
  const formKind = form.dataset.form || "";
  if (formKind === "app-search") {
    event.preventDefault();
    const input = form.querySelector('input[name="q"]') || byId("app-search-input");
    const value = input ? input.value : "";
    const prev = state.app.search;
    state.app.search = value;
    if (!String(prev || "").trim() && String(value || "").trim()) resetPlaylistTransient(state.app);
    renderApp(false);
    focusInputAt("app-search-input", value.length, value.length);
    return;
  }
  if (formKind === "app-pair") {
    event.preventDefault();
    const address = byId("app-pair-address");
    const pin = byId("app-pair-pin");
    const addressValue = address ? address.value.trim() : "";
    const pinValue = pin ? pin.value.split(" ").join("").trim() : "";
    if (!addressValue) { showToast("请输入电脑地址", "warning"); if (address) focusElement(address); return; }
    if (pinValue.length !== 6 || isNaN(Number(pinValue))) { showToast("配对 PIN 应为 6 位数字", "warning"); if (pin) focusElement(pin); return; }
    connectAppDemo();
    return;
  }
  if (form.querySelector("#pc-playlist-form-name") || form.querySelector("#pc-playlist-form-desc")) {
    event.preventDefault();
    submitPlaylistForm("pc");
    return;
  }
  if (form.querySelector("#app-playlist-form-name") || form.querySelector("#app-playlist-form-desc")) {
    event.preventDefault();
    submitPlaylistForm("app");
    return;
  }
  if (form.querySelector("#app-search-input")) {
    event.preventDefault();
    const input = byId("app-search-input");
    state.app.search = input ? input.value : "";
    renderApp(false);
    focusInputAt("app-search-input");
  }
}
function onSearchEscape() { /* reserved */ }

/* ---------- 点击、键盘与启动 ---------- */
function onClick(event) {
  const target = event.target;
  if (!target || !target.closest) return;
  /* 首次说明弹层：遮罩 = 仅手动检查；内部按钮走 data-action */
  if (state.update.noticeOpen) {
    const root = byId("update-notice-root");
    const noticeOverlay = target.closest(".notice-overlay");
    if (noticeOverlay && target === noticeOverlay) { finishUpdateNotice("manual"); return; }
    if (root && root.contains(target)) {
      const actionEl = target.closest("[data-action]");
      if (!actionEl) return;
      handleAction(actionEl, event);
      return;
    }
    return;
  }
  const protoButton = target.closest("[data-proto-platform]");
  if (protoButton) { switchPlatform(protoButton.dataset.protoPlatform); return; }
  if (target.closest("#proto-theme")) { toggleTheme(); return; }
  if (target.closest("#proto-reset")) { window.location.reload(); return; }
  const toastClose = target.closest("[data-toast-close]");
  if (toastClose) {
    const t = toastClose.closest(".toast");
    if (t) dismissToast(t);
    return;
  }
  /* 歌单“更多”菜单：点击外部关闭并回焦按钮 */
  if (state.platform === "pc" && state.pc.playlistMenuOpen
    && !target.closest('[data-action="pc-toggle-playlist-menu"]')
    && !target.closest('[data-action="pc-playlist-edit"]')
    && !target.closest('[data-action="pc-delete-playlist"]')
    && !isInsidePlaylistMenu(target)) {
    if (closePcPlaylistMenuOutside()) return;
  }
  if (state.platform === "app" && state.app.playlistMenuOpen
    && !target.closest('[data-action="app-toggle-playlist-menu"]')
    && !target.closest('[data-action="app-playlist-edit"]')
    && !target.closest('[data-action="app-playlist-add-open"]')
    && !target.closest('[data-action="app-delete-playlist"]')
    && !isInsidePlaylistMenu(target)) {
    if (closeAppPlaylistMenuOutside()) return;
  }
  const actionEl = target.closest("[data-action]");
  if (actionEl) {
    const snapshot = captureActionFocus();
    const toastEl = actionEl.closest ? actionEl.closest(".toast") : null;
    handleAction(actionEl, event);
    if (toastEl && toastEl.parentNode) removeToastNow(toastEl);
    if (document.activeElement === document.body) {
      restoreActionFocus(snapshot, state.platform);
      if (document.activeElement === document.body) {
        const dialog = topDialog(state.platform);
        if (dialog) focusDialog(state.platform);
      }
    }
    return;
  }
  const backdrop = target.closest("[data-backdrop]");
  if (backdrop && target === backdrop) { handleBackdropClick(backdrop); return; }
}
function onKeydown(event) {
  if (state.update.noticeOpen) {
    if (event.key === "Escape") { event.preventDefault(); finishUpdateNotice("manual"); return; }
    if (event.key === "Tab") {
      const card = byId("update-notice");
      if (!card) return;
      const focusables = qsa('button:not([disabled]), input:not([disabled]), a[href], [tabindex]:not([tabindex="-1"])', card).filter(function (node) { return node.offsetParent !== null; });
      if (!focusables.length) { event.preventDefault(); return; }
      const first = focusables[0];
      const last = focusables[focusables.length - 1];
      if (event.shiftKey && (document.activeElement === first || !card.contains(document.activeElement))) { event.preventDefault(); last.focus(); }
      else if (!event.shiftKey && (document.activeElement === last || !card.contains(document.activeElement))) { event.preventDefault(); first.focus(); }
    }
    return;
  }
  if (event.key === "Escape") {
    const handled = state.platform === "pc" ? pcEscape() : appEscape();
    if (handled) event.preventDefault();
    return;
  }
  /* App 播放模式单选组：方向键 / Home / End 与原生 radio 一致，选中即应用并回焦触发按钮 */
  if (state.platform === "app" && state.app.modal === "play-mode" && /^(ArrowDown|ArrowUp|ArrowLeft|ArrowRight|Home|End)$/.test(event.key)) {
    const group = qs("#app-modal-layer .app-mode-options");
    const radios = group ? qsa('[role="radio"]', group) : [];
    if (radios.length) {
      const current = radios.indexOf(document.activeElement);
      const selected = radios.findIndex(function (radio) { return radio.getAttribute("aria-checked") === "true"; });
      const from = current >= 0 ? current : (selected >= 0 ? selected : 0);
      let next = from;
      if (event.key === "ArrowDown" || event.key === "ArrowRight") next = (from + 1) % radios.length;
      else if (event.key === "ArrowUp" || event.key === "ArrowLeft") next = (from - 1 + radios.length) % radios.length;
      else if (event.key === "Home") next = 0;
      else if (event.key === "End") next = radios.length - 1;
      event.preventDefault();
      radios[next].click();
      return;
    }
  }
  if (event.key === "Tab") {
    let scope = null;
    if (state.platform === "pc" && state.pc.menuOpen) scope = qs(".pc-sidebar");
    if (!scope) scope = topDialog(state.platform);
    if (!scope) return;
    const focusables = qsa('a[href], button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])', scope).filter(function (node) { return node.offsetParent !== null; });
    if (!focusables.length) return;
    const first = focusables[0];
    const last = focusables[focusables.length - 1];
    if (event.shiftKey && (document.activeElement === first || !scope.contains(document.activeElement))) {
      event.preventDefault();
      last.focus();
    } else if (!event.shiftKey && (document.activeElement === last || !scope.contains(document.activeElement))) {
      event.preventDefault();
      first.focus();
    }
  }
}
function tick() {
  ["pc", "app"].forEach(function (platform) {
    const player = PM.player(platform);
    if (!player.playing) return;
    if (!player.queue.length) { player.playing = false; player.progress = 0; return; }
    const track = PM.currentTrack(platform);
    if (!track) { player.playing = false; player.progress = 0; return; }
    player.progress += 1;
    if (player.progress >= track.duration) {
      if (platform === "app" && !canPlayApp(track)) { player.playing = false; player.progress = 0; return; }
      /* 自动切歌只改变高亮/吸顶条；保留用户当前焦点（列表、导航、搜索框等），不抢滚动位置 */
      const focusId = document.activeElement && document.activeElement.id ? document.activeElement.id : null;
      const focusSnapshot = captureActionFocus();
      advance(platform, 1, true);
      if (state.platform === platform && (!document.activeElement || document.activeElement === document.body)) {
        let restored = false;
        if (focusId) {
          const byIdEl = byId(focusId);
          if (byIdEl && !byIdEl.disabled && !byIdEl.closest("[inert]")) { byIdEl.focus({ preventScroll: true }); restored = true; }
        }
        if (!restored && focusSnapshot) restoreActionFocus(focusSnapshot, platform);
      }
    }
  });
  if (state.platform === "pc") PM.syncProgressDom("pc"); else PM.syncProgressDom("app");
}
function publicCheckUpdate(sourceOrOptions) {
  if (sourceOrOptions && typeof sourceOrOptions === "object") return requestUpdateCheck(sourceOrOptions.source, sourceOrOptions);
  return requestUpdateCheck(sourceOrOptions === "auto" ? "auto" : "manual");
}
function boot() {
  const params = new URLSearchParams(window.location.search);
  if (params.get("theme") === "light" || params.get("theme") === "dark") state.theme = params.get("theme");
  if (params.get("platform") === "app" || params.get("platform") === "pc") state.platform = params.get("platform");
  if (typeof state.update.noticeSeen !== "boolean") state.update.noticeSeen = false;
  syncProtoBar();
  renderPC(false);
  renderApp(false);
  if (state.update.noticeOpen) renderUpdateNotice();
  else if (state.update.noticeSeen && state.update.autoCheckEnabled) scheduleAutoUpdateCheck();
  document.addEventListener("click", onClick);
  document.addEventListener("input", onInput);
  document.addEventListener("change", onChange);
  document.addEventListener("submit", onSubmit);
  document.addEventListener("keydown", onKeydown);
  document.addEventListener("pointerdown", onUserListInput, true);
  document.addEventListener("touchstart", onUserListInput, true);
  document.addEventListener("wheel", onUserListInput, true);
  document.addEventListener("focusin", onUserListInput, true);
  document.addEventListener("scroll", onAnyScroll, true);
  document.addEventListener("dragstart", onDragStart);
  document.addEventListener("dragover", onDragOver);
  document.addEventListener("drop", onDrop);
  document.addEventListener("dragend", onDragEnd);
  window.addEventListener("resize", function () {
    if (state.platform === "pc" && state.pc.menuOpen && window.innerWidth > 760) {
      state.pc.menuOpen = false;
      renderPC(true);
    }
    positionToastRegion();
  });
  window.setInterval(tick, 1000);
  positionToastRegion();
  syncUpdateStatusDom();
  window.PM_ACTIONS = {
    renderPC: renderPC,
    renderApp: renderApp,
    showToast: showToast,
    state: state,
    checkUpdate: publicCheckUpdate,
    requestUpdateCheck: requestUpdateCheck,
    scheduleAutoUpdateCheck: scheduleAutoUpdateCheck,
    cancelAutoUpdateCheck: cancelAutoUpdateCheck,
    locateCurrent: locateCurrent,
    advance: advance,
    manualSkip: manualSkip,
    setPlayMode: setPlayMode,
    viewUpdateCard: viewUpdateCard,
    closeTopLayer: closeTopLayer,
    handleAction: handleAction
  };
}
if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot);
else boot();
})();
