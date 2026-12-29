// App6 歌单：编辑信息、添加歌曲、批量移除、删除、离线只读与冲突重试。
import assert from "node:assert/strict";
import { testCase } from "../../lib/testkit.mjs";
import { appSel, pcSel, openDemoDetails } from "./shared.mjs";

function playerSnapshot(state) {
  return { queue: state.app.queue, index: state.app.index, currentTrackId: state.app.currentTrackId, playing: state.app.playing };
}

async function openMyPlaylist(session, playlistId) {
  await session.click(appSel('[data-action="app-tab"][data-tab="mine"]'));
  await session.waitFor(appSel(".app-scroll"), { state: "visible" });
  await session.click(appSel('.app-playlist-open[data-action="app-open-playlist"][data-playlist="' + playlistId + '"]'));
  await session.waitForFunction((id) => {
    const state = window.PM_ACTIONS.state;
    return state.app.modal === "playlist" && state.app.playlistId === id;
  }, playlistId);
  await session.waitFor(appSel(".app-overlay"), { state: "visible" });
}

async function openPlaylistMenu(session, playlistId) {
  await session.click(appSel('.app-overlay [data-action="app-toggle-playlist-menu"][data-playlist="' + playlistId + '"]'));
  await session.waitForFunction(() => window.PM_ACTIONS.state.app.playlistMenuOpen === true);
}

export default [
  testCase("app6-playlist-edit-info", "App6 歌单：更多→编辑歌单信息，保存后版本 +1 且成员/队列不变", {
    requirements: ["App6"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    const before = await session.readState();
    const p2Before = before.playlists.find((item) => item.id === "p2");
    await openMyPlaylist(session, "p2");
    await openPlaylistMenu(session, "p2");
    await session.click(appSel('.app-overlay [data-action="app-playlist-edit"][data-playlist="p2"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.app.modal === "playlist-form" && state.app.playlistForm && state.app.playlistForm.mode === "edit" && state.app.playlistForm.playlistId === "p2";
    });
    await session.waitFor(appSel('.app-overlay[role="dialog"]'), { state: "visible" });
    assert.equal(await session.count(appSel(".app-overlay")), 1, "同一时刻只允许一个 .app-overlay");
    await session.fill(appSel("#app-playlist-form-name"), "周日早晨·App QA");
    await session.fill(appSel("#app-playlist-form-desc"), "App 修改描述");
    await session.click(appSel('[data-action="app-playlist-form-submit"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.app.playlistForm === null && state.app.modal !== "playlist-form";
    }, undefined, { timeout: 7000 });
    const after = await session.readState();
    const p2After = after.playlists.find((item) => item.id === "p2");
    assert.equal(p2After.name, "周日早晨·App QA");
    assert.equal(p2After.description, "App 修改描述");
    assert.equal(p2After.version, p2Before.version + 1);
    assert.deepEqual(p2After.trackIds, p2Before.trackIds);
    assert.deepEqual(playerSnapshot(after), playerSnapshot(before));
    const toast = await session.toastText();
    assert.match(toast, /已保存歌单|歌单信息已保存/);
    const screenText = await session.text("#app-screen");
    assert.ok(screenText.includes("周日早晨·App QA"), "编辑后 My/歌单详情应显示新名称");
    ctx.check("编辑歌单", { name: p2After.name, version: p2After.version });
  }),

  testCase("app6-playlist-add-tracks", "App6 歌单：更多→添加歌曲，多选按勾选顺序追加，已添加不可选", {
    requirements: ["App6"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    const before = await session.readState();
    const p2Before = before.playlists.find((item) => item.id === "p2");
    await openMyPlaylist(session, "p2");
    await openPlaylistMenu(session, "p2");
    await session.click(appSel('.app-overlay [data-action="app-playlist-add-open"][data-playlist="p2"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal === "playlist-add");
    assert.equal(await session.count(appSel(".app-overlay")), 1, "添加歌曲不应叠加第二个抽屉");
    const existing = session.locator(appSel('.app-overlay [data-action="app-playlist-add-toggle"][data-track="a2t1"]'));
    if (await existing.count()) {
      const disabled = (await existing.first().isDisabled()) || (await existing.first().getAttribute("aria-disabled")) === "true";
      assert.equal(disabled, true, "已在歌单中的曲目应不可选");
    } else {
      assert.match(await session.text(appSel(".app-overlay")), /已添加|已在/);
    }
    await session.fill(appSel("#app-playlist-add-search"), "远山");
    await session.wait(150);
    await session.click(appSel('.app-overlay [data-action="app-playlist-add-toggle"][data-track="a6t2"]'));
    await session.click(appSel('.app-overlay [data-action="app-playlist-add-toggle"][data-track="a6t1"]'));
    let state = await session.readState();
    assert.deepEqual(state.app.playlistAdd.selected, ["a6t2", "a6t1"], "选中顺序应按勾选顺序记录");
    await session.click(appSel('[data-action="app-playlist-add-submit"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.app.modal !== "playlist-add" && state.app.playlistAdd === null;
    }, undefined, { timeout: 7000 });
    state = await session.readState();
    const p2After = state.playlists.find((item) => item.id === "p2");
    assert.deepEqual(p2After.trackIds.slice(-2), ["a6t2", "a6t1"]);
    assert.deepEqual(p2After.trackIds.slice(0, p2Before.trackIds.length), p2Before.trackIds);
    assert.equal(p2After.version, p2Before.version + 1);
    assert.deepEqual(playerSnapshot(state), playerSnapshot(before), "添加歌曲不得改变 App 播放队列");
    const toast = await session.toastText();
    assert.match(toast, /已向歌单.*添加 2 首歌曲/);
    ctx.check("添加歌曲", { added: ["a6t2", "a6t1"], version: p2After.version });
  }),

  testCase("app6-playlist-batch-remove", "App6 歌单：批量移除需取消/确认两步，只移除成员且队列不变", {
    requirements: ["App6"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    const before = await session.readState();
    const p2Before = before.playlists.find((item) => item.id === "p2");
    await openMyPlaylist(session, "p2");
    await session.click(appSel('.app-overlay [data-action="app-playlist-select-toggle"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.playlistSelecting === true);
    await session.click(appSel('.app-overlay [data-action="app-playlist-select-track"][data-track="a4t3"]'));
    await session.click(appSel('.app-overlay [data-action="app-playlist-select-track"][data-track="a7t3"]'));
    let state = await session.readState();
    assert.deepEqual([...state.app.playlistSelected].sort(), ["a4t3", "a7t3"]);
    await session.click(appSel('.app-overlay [data-action="app-playlist-remove-selected"]'));
    await session.waitForFunction(() => !!window.PM_ACTIONS.state.app.playlistRemoveConfirm);
    const confirm = session.locator(appSel('.app-confirm-overlay[role="alertdialog"]')).first();
    await confirm.waitFor({ state: "visible" });
    assert.match(await confirm.innerText(), /从歌单移除 2 首歌曲/);
    const focusAction = await session.evaluate(() => document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.action || null : null);
    assert.equal(focusAction, "app-playlist-remove-cancel", "破坏性确认初始焦点应落在取消");
    await session.click(appSel('[data-action="app-playlist-remove-cancel"]'));
    await session.waitForFunction(() => !window.PM_ACTIONS.state.app.playlistRemoveConfirm);
    state = await session.readState();
    assert.deepEqual(state.playlists.find((item) => item.id === "p2").trackIds, p2Before.trackIds, "取消后成员不变");
    await session.click(appSel('.app-overlay [data-action="app-playlist-remove-selected"]'));
    await session.waitForFunction(() => !!window.PM_ACTIONS.state.app.playlistRemoveConfirm);
    await session.click(appSel('[data-action="app-playlist-remove-confirm"]'));
    await session.waitForFunction(() => !window.PM_ACTIONS.state.app.playlistRemoveConfirm, undefined, { timeout: 6000 });
    state = await session.readState();
    const p2After = state.playlists.find((item) => item.id === "p2");
    assert.ok(!p2After.trackIds.includes("a4t3") && !p2After.trackIds.includes("a7t3"));
    assert.equal(p2After.version, p2Before.version + 1);
    assert.deepEqual(playerSnapshot(state), playerSnapshot(before));
    ctx.check("批量移除", { removed: ["a4t3", "a7t3"], version: p2After.version });
  }),

  testCase("app6-playlist-delete-confirm", "App6 歌单：删除需二次确认且初始焦点在取消，只删歌单同步 PC", {
    requirements: ["App6"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    const before = await session.readState();
    await openMyPlaylist(session, "p3");
    await openPlaylistMenu(session, "p3");
    await session.click(appSel('.app-overlay [data-action="app-delete-playlist"][data-playlist="p3"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal === "playlist-delete");
    const dialog = session.locator(appSel('.app-overlay[role="dialog"]')).first();
    await dialog.waitFor({ state: "visible" });
    const text = await dialog.innerText();
    assert.match(text, /删除歌单/);
    assert.match(text, /整轨收藏/);
    const focusAction = await session.evaluate(() => document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.action || null : null);
    assert.notEqual(focusAction, "app-confirm-delete-playlist", "删除确认初始焦点不应落在删除按钮");
    await session.click(appSel('[data-action="app-confirm-delete-playlist"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal !== "playlist-delete" && window.PM_ACTIONS.state.app.modal !== "playlist" || window.PM_ACTIONS.state.app.modal === null, undefined, { timeout: 6000 });
    const after = await session.readState();
    assert.ok(!after.playlists.some((item) => item.id === "p3"), "p3 应被删除");
    assert.deepEqual(playerSnapshot(after), playerSnapshot(before), "删除歌单不得影响 App 播放队列");
    const toast = await session.toastText();
    assert.match(toast, /已删除歌单/);
    await session.click('[data-proto-platform="pc"]');
    await session.waitForFunction(() => window.PM_ACTIONS.state.platform === "pc");
    assert.equal(await session.count(pcSel('.pc-sidebar .pc-playlist-item[data-playlist="p3"]')), 0, "PC 侧栏应同步移除被删歌单");
    ctx.check("删除歌单", { remaining: after.playlists.map((item) => item.id), toast });
  }),

  testCase("app6-playlist-offline-readonly", "App6 歌单：离线时详情只读，无编辑/添加/选择/删除入口并有只读说明", {
    requirements: ["App6"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    await session.click(appSel('[data-action="app-open-pair"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal === "pair");
    await session.click(appSel('[data-action="app-disconnect"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.app.connected === false && state.app.modal === null;
    }, undefined, { timeout: 5000 });
    await session.click(appSel('[data-action="app-tab"][data-tab="mine"]'));
    await session.click(appSel('.app-playlist-open[data-action="app-open-playlist"][data-playlist="p1"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.app.modal === "playlist" && state.app.playlistId === "p1";
    });
    const overlayText = await session.text(appSel('.app-overlay[role="dialog"]'));
    assert.match(overlayText, /离线只读/);
    assert.match(overlayText, /连接电脑后可编辑歌单/);
    for (const action of ["app-playlist-edit", "app-playlist-add-open", "app-playlist-select-toggle", "app-delete-playlist", "app-playlist-remove-track", "app-toggle-playlist-menu"]) {
      assert.equal(await session.count(appSel('.app-overlay [data-action="' + action + '"]')), 0, "离线只读时不应出现可用入口：" + action);
    }
    assert.equal(await session.count(appSel(".app-overlay")), 1);
    assert.equal(await session.count(appSel('.app-overlay [data-action="app-play-playlist"]')), 1, "播放全部入口可保留（跳过未下载）");
    ctx.check("离线只读", "无编辑/添加/选择/删除入口，只读说明可见");
    await ctx.shot("offline-readonly");
  }),

  testCase("app6-playlist-conflict-reapply", "App6 歌单：编辑信息 412 冲突保留草稿，基于最新版重试成功且只 +1 版本", {
    requirements: ["App6"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    const before = await session.readState();
    const p2Before = before.playlists.find((item) => item.id === "p2");
    await openMyPlaylist(session, "p2");
    await openPlaylistMenu(session, "p2");
    await session.click(appSel('.app-overlay [data-action="app-playlist-edit"][data-playlist="p2"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.app.modal === "playlist-form" && state.app.playlistForm && state.app.playlistForm.mode === "edit";
    });
    await openDemoDetails(session, "#app-screen");
    await session.setChecked(appSel("#app-playlist-form-conflict-demo"), true);
    await session.waitForFunction(() => {
      const form = window.PM_ACTIONS.state.app.playlistForm;
      return !!(form && form.conflictDemo);
    });
    await session.fill(appSel("#app-playlist-form-name"), "冲突后保存的名字");
    await session.click(appSel('[data-action="app-playlist-form-submit"]'));
    await session.waitForFunction(() => {
      const form = window.PM_ACTIONS.state.app.playlistForm;
      return !!(form && form.conflict);
    }, undefined, { timeout: 6000 });
    const conflictText = await session.text(appSel('.app-overlay[role="dialog"]'));
    assert.match(conflictText, /歌单已在电脑上更新|版本冲突/);
    let state = await session.readState();
    assert.equal(state.playlists.find((item) => item.id === "p2").version, p2Before.version, "冲突选择前不应写入");
    assert.equal(state.app.playlistForm.name, "冲突后保存的名字", "冲突时应保留我的输入");
    const latestVersion = await session.evaluate(() => {
      const form = window.PM_ACTIONS.state.app.playlistForm;
      return form && form.conflict && form.conflict.latest ? form.conflict.latest.version : null;
    });
    assert.ok(latestVersion, "冲突应携带电脑最新版本号");
    await ctx.shot("conflict");
    await session.click(appSel('[data-action="app-playlist-conflict-reapply"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.app.playlistForm === null && state.app.modal !== "playlist-form";
    }, undefined, { timeout: 7000 });
    state = await session.readState();
    const p2After = state.playlists.find((item) => item.id === "p2");
    assert.equal(p2After.name, "冲突后保存的名字");
    assert.equal(p2After.version, latestVersion + 1, "基于最新版重试应在最新版本上仅 +1");
    ctx.check("冲突重试", { version: p2After.version });
  }),
];
