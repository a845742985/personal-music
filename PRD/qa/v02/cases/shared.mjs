// v0.2 验收用例共享辅助（选择器以 v0.2 契约为准；PC 与 App 的舞台同时在 DOM 中，必须加 #pc-app / #app-screen 作用域）。
import assert from "node:assert/strict";
import { expectVisible, expectText, dismissUpdateNotice } from "../../lib/index.mjs";

export const pcSel = (selector) => "#pc-app " + selector;
export const appSel = (selector) => "#app-screen " + selector;

export async function openPcSettings(session) {
  await session.click(pcSel('.pc-sidebar [data-action="pc-nav"][data-view="settings"]'));
  await expectText(session, pcSel(".pc-title"), "设置");
}

export async function openAppSettings(session) {
  await session.click(appSel('[data-action="app-tab"][data-tab="settings"]'));
  await session.waitFor(appSel(".app-scroll"), { state: "visible" });
}

/** PC 关于区（设置内的关于卡；若实现为独立页面会先点入口按钮）。 */
export async function openPcAbout(session) {
  await openPcSettings(session);
  if ((await session.count(pcSel('[data-action="about-open-doc"]'))) === 0) {
    const aboutEntry = session.locator(pcSel("button, [role=\"button\"]")).filter({ hasText: /^关于$/ });
    if (await aboutEntry.count()) await aboutEntry.first().click();
  }
  await session.waitFor(pcSel('[data-action="about-open-doc"]'), { state: "attached", timeout: 8000 });
}

/** App 关于区（设置→关于；兼容 关于 作为设置内区块或二级页两种实现）。 */
export async function openAppAbout(session) {
  await openAppSettings(session);
  if ((await session.count(appSel('[data-action="about-open-doc"]'))) === 0) {
    const candidates = ["app-open-about", "app-about-open"];
    for (const action of candidates) {
      const loc = session.locator(appSel('[data-action="' + action + '"]'));
      if (await loc.count()) { await loc.first().click(); break; }
    }
    if ((await session.count(appSel('[data-action="about-open-doc"]'))) === 0) {
      const entry = session.locator(appSel("button, [role=\"button\"]")).filter({ hasText: /^关于$/ });
      if (await entry.count()) await entry.first().click();
    }
  }
  await session.waitFor(appSel('[data-action="about-open-doc"]'), { state: "attached", timeout: 8000 });
}

export async function openPcAllSongs(session) {
  await session.click(pcSel('.pc-sidebar [data-action="pc-nav"][data-view="allTracks"]'));
  await expectVisible(session, pcSel("#pc-all-songs-list"));
}

export async function openPcPlaylist(session, playlistId) {
  await session.click(pcSel('.pc-sidebar .pc-playlist-item[data-playlist="' + playlistId + '"]'));
  await session.waitForFunction((id) => {
    const state = window.PM_ACTIONS.state;
    return state.pc.view === "playlist" && state.pc.playlistId === id;
  }, playlistId);
  await session.waitFor(pcSel(".pc-content"), { state: "visible" });
}

export async function openPcQueue(session) {
  await session.click(pcSel('.pc-player [data-action="pc-toggle-queue"]'));
  await session.waitForFunction(() => window.PM_ACTIONS.state.pc.queueOpen === true);
  await session.waitFor(pcSel(".queue-panel"), { state: "visible" });
}

/** 从音乐库播放指定专辑（生成确定的队列）。 */
export async function startPcAlbum(session, albumId = "a6") {
  await session.click(pcSel('.pc-sidebar [data-action="pc-nav"][data-view="library"]'));
  const firstId = await session.evaluate((id) => { const tracks = window.PM.albumTracks(id); return tracks.length ? tracks[0].id : null; }, albumId);
  assert.ok(firstId, "演示数据中应存在专辑 " + albumId);
  // 专辑卡播放按钮只在卡片 hover/focus-within 时启用 pointer-events，需先 hover 卡片（与真实鼠标一致）。
  const wrapper = session.locator(pcSel(".album-card-wrap")).filter({ has: session.page.locator('[data-action="pc-play-album"][data-album="' + albumId + '"]') }).first();
  await wrapper.scrollIntoViewIfNeeded();
  await wrapper.hover();
  await session.wait(180);
  await session.click({ css: pcSel('[data-action="pc-play-album"][data-album="' + albumId + '"]'), nth: 0 });
  await session.waitForFunction((id) => {
    const p = window.PM_ACTIONS.state.pc.player;
    return p.playing && p.queue.length > 0 && p.queue[p.index] === id;
  }, firstId);
  return firstId;
}

export async function setPcPlayMode(session, mode) {
  await session.click(pcSel('.pc-player [data-action="pc-open-play-mode"]'));
  await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === "play-mode");
  // 模式项是 sr-only 单选 input，真实点击目标是 label。
  await session.click(pcSel('label:has([data-action="pc-set-play-mode"][data-mode="' + mode + '"])'));
  await session.waitForFunction((value) => window.PM_ACTIONS.state.pc.player.playMode === value, mode);
  if ((await session.readState()).pc.modal === "play-mode") await session.press("Escape");
}

export async function getPlaylist(session, id) {
  const state = await session.readState();
  return state.playlists.find((item) => item.id === id) || null;
}

export async function getTrackInfo(session, id) {
  return session.evaluate((trackId) => {
    const track = window.PM.getTrack(trackId);
    if (!track) return null;
    return {
      id: track.id, title: track.title, artist: track.artist, album: track.album, year: track.year,
      genre: track.genre, trackNo: track.trackNo, lyrics: track.lyrics || "",
      coverImage: track.coverImage || null, metadataVersion: track.metadataVersion,
      writable: track.writable, writableReason: track.writableReason || "",
      missing: !!track.missing, local: !!track.local,
    };
  }, id);
}

/** 把 PC 播放进度拨到曲尾前 N 秒（仅用于缩短自动播完/单曲循环/顺序停止的等待）。 */
export async function seekPcNearEnd(session, secondsBeforeEnd = 1) {
  return session.evaluate((seconds) => {
    const state = window.PM_ACTIONS.state;
    const track = window.PM.currentTrack("pc");
    if (!track) return null;
    state.pc.player.progress = Math.max(0, track.duration - seconds);
    return { id: track.id, progress: state.pc.player.progress, duration: track.duration };
  }, secondsBeforeEnd);
}

/** 进入 App 电脑曲库→所有曲目（来源选 remote）。 */
export async function openAppLibraryAllTracks(session) {
  await session.click(appSel('[data-action="app-tab"][data-tab="library"]'));
  const remote = session.locator(appSel('[data-action="app-source"][data-source="remote"]'));
  if (await remote.count()) await remote.first().click();
  const tracksView = session.locator(appSel('[data-action="app-remote-view"][data-view="tracks"]'));
  if (await tracksView.count()) {
    const pressed = await tracksView.first().getAttribute("aria-pressed");
    if (pressed !== "true") await tracksView.first().click();
  }
  await session.waitForFunction(() => window.PM_ACTIONS.state.app.source === "remote" && window.PM_ACTIONS.state.app.remoteView === "tracks");
  await expectVisible(session, appSel("#app-all-tracks-list"));
}

/** 打开 App 全屏播放器（需已有迷你播放器可见）。 */
export async function openAppPlayer(session) {
  const openers = session.locator(appSel('[data-action="app-open-player"].mini-open'));
  if (await openers.count()) await openers.first().click();
  else await session.click(appSel('[data-action="app-open-player"]'));
  await session.waitForFunction(() => window.PM_ACTIONS.state.app.screen === "player");
  await session.wait(80);
}

export async function openAppQueue(session) {
  await session.click(appSel('[data-action="app-open-queue"]'));
  await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal === "queue");
}

/** 展开演示条件折叠区（details.demo-details），便于勾选演示开关。 */
export async function openDemoDetails(session, scopeSelector) {
  await session.evaluate((scope) => {
    document.querySelectorAll(scope + " details.demo-details").forEach((detail) => { detail.open = true; });
  }, scopeSelector);
}

/** 在给定弹层作用域内按可访问标签填写输入框。 */
export async function fillFieldByLabel(session, scopeSelector, label, value) {
  const input = session.locator(scopeSelector).getByLabel(label, { exact: false }).first();
  await input.waitFor({ state: "visible" });
  await input.fill(String(value));
  return input;
}

/** 等待 PC 弹层/模态到达指定值（modal 可为具体值或 "none"）。 */
export async function waitPcModal(session, modal, timeout = 6000) {
  await session.waitForFunction((expected) => {
    const current = window.PM_ACTIONS.state.pc.modal;
    return expected === "none" ? !current : current === expected;
  }, modal, { timeout });
}

export { dismissUpdateNotice };

/** 不要求元素可见，直接读取容器 innerText（用于 #pc-modal-root 这类零高度 wrapper）。 */
export async function rawText(session, selector) {
  return session.evaluate((sel) => {
    const el = document.querySelector(sel);
    return el ? String(el.innerText || el.textContent || "").replace(/\s+/g, " ").trim() : "";
  }, selector);
}
