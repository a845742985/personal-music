// PC8 歌单：编辑信息、添加歌曲、批量移除确认、删除确认、撤销移除（待校准）。
import assert from "node:assert/strict";
import { testCase } from "../../lib/testkit.mjs";
import { expectVisible, expectText } from "../../lib/index.mjs";
import { pcSel, openPcPlaylist, fillFieldByLabel, rawText, openDemoDetails } from "./shared.mjs";

const FORM_DIALOG = pcSel('#pc-modal-root [role="dialog"]');

function playerSnapshot(state) {
  return {
    queue: state.pc.queue, index: state.pc.index, progress: state.pc.progress,
    playing: state.pc.playing, currentTrackId: state.pc.currentTrackId, queueLength: state.pc.queueLength,
  };
}

export default [
  testCase("pc8-edit-info", "PC8 歌单：编辑名称与描述，版本 +1，歌单成员/队列不变", {
    requirements: ["PC8"],
  }, async (session, ctx) => {
    await openPcPlaylist(session, "p2");
    const before = await session.readState();
    const p2Before = before.playlists.find((item) => item.id === "p2");
    await session.click(pcSel('.pc-content [data-action="pc-playlist-edit"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.pc.modal === "playlist-form" && state.pc.playlistForm && state.pc.playlistForm.mode === "edit" && state.pc.playlistForm.playlistId === "p2";
    });
    await expectVisible(session, FORM_DIALOG);
    await fillFieldByLabel(session, FORM_DIALOG, "歌单名称", "周日早晨·QA");
    await fillFieldByLabel(session, FORM_DIALOG, "描述", "QA 修改后的描述");
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-form-submit"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.pc.modal === null && state.pc.playlistForm === null;
    }, undefined, { timeout: 6000 });
    const after = await session.readState();
    const p2After = after.playlists.find((item) => item.id === "p2");
    assert.equal(p2After.name, "周日早晨·QA");
    assert.equal(p2After.description, "QA 修改后的描述");
    assert.equal(p2After.version, p2Before.version + 1, "编辑歌单信息应使 version +1");
    assert.deepEqual(p2After.trackIds, p2Before.trackIds, "编辑信息不应改变歌单成员");
    assert.deepEqual(after.pc.queue, before.pc.queue);
    assert.equal(after.pc.currentTrackId, before.pc.currentTrackId);
    await expectText(session, pcSel('.pc-sidebar .pc-playlist-item[data-playlist="p2"] .playlist-name'), "周日早晨·QA");
    const toast = await session.toastText();
    assert.match(toast, /已保存歌单|歌单信息已保存/);
    ctx.check("编辑结果", { name: p2After.name, version: p2After.version, toast });
  }),

  testCase("pc8-add-tracks", "PC8 歌单：添加歌曲按勾选顺序追加，已添加不可选，版本 +1", {
    requirements: ["PC8"],
  }, async (session, ctx) => {
    await openPcPlaylist(session, "p2");
    const before = await session.readState();
    const p2Before = before.playlists.find((item) => item.id === "p2");
    await session.click(pcSel('.pc-content [data-action="pc-playlist-add-open"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === "playlist-add");
    await expectVisible(session, FORM_DIALOG);
    const initialText = await rawText(session, "#pc-modal-root");
    assert.ok(initialText.includes("添加歌曲"));
    // 已添加的曲目应不可选（或显示已添加）
    const existing = session.locator(pcSel('#pc-modal-root [data-action="pc-playlist-add-toggle"][data-track="a2t1"]'));
    if (await existing.count()) {
      const disabled = (await existing.first().isDisabled()) || (await existing.first().getAttribute("aria-disabled")) === "true";
      assert.equal(disabled, true, "已在歌单中的曲目应不可选");
    }
    const search = session.locator(pcSel("#pc-playlist-add-search"));
    await search.fill("远山");
    await session.wait(120);
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-add-toggle"][data-track="a6t2"]'));
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-add-toggle"][data-track="a6t1"]'));
    const selecting = await session.readState();
    assert.deepEqual(selecting.pc.playlistAdd.selected, ["a6t2", "a6t1"], "选中顺序应按勾选顺序记录");
    const selectingText = await rawText(session, "#pc-modal-root");
    assert.match(selectingText, /已选 2 首/);
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-add-submit"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === null, undefined, { timeout: 6000 });
    const after = await session.readState();
    const p2After = after.playlists.find((item) => item.id === "p2");
    assert.deepEqual(p2After.trackIds.slice(-2), ["a6t2", "a6t1"], "新加歌曲应按勾选顺序追加到末尾");
    assert.deepEqual(p2After.trackIds.slice(0, p2Before.trackIds.length), p2Before.trackIds, "原有成员顺序不应改变");
    assert.equal(p2After.version, p2Before.version + 1);
    assert.deepEqual(after.pc.queue, before.pc.queue, "添加歌曲不应改变播放队列");
    const toast = await session.toastText();
    assert.match(toast, /已向歌单.*添加 2 首歌曲/);
    ctx.check("添加歌曲", { added: ["a6t2", "a6t1"], version: p2After.version });
  }),

  testCase("pc8-batch-remove-confirm", "PC8 歌单：选择模式批量移除必须二次确认，取消不生效，确认仅移除成员", {
    requirements: ["PC8"],
  }, async (session, ctx) => {
    await openPcPlaylist(session, "p2");
    const before = await session.readState();
    const p2Before = before.playlists.find((item) => item.id === "p2");
    await session.click(pcSel('.pc-content [data-action="pc-playlist-select-toggle"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.playlistSelecting === true);
    await session.click(pcSel('.pc-content [data-action="pc-playlist-select-track"][data-track="a4t3"]'));
    await session.click(pcSel('.pc-content [data-action="pc-playlist-select-track"][data-track="a7t3"]'));
    let state = await session.readState();
    assert.deepEqual([...state.pc.playlistSelected].sort(), ["a4t3", "a7t3"]);
    await session.click(pcSel('.pc-content [data-action="pc-playlist-remove-selected"]'));
    await session.waitForFunction(() => !!window.PM_ACTIONS.state.pc.playlistRemoveConfirm);
    const confirmText = await rawText(session, "#pc-modal-root");
    assert.match(confirmText, /从歌单移除 2 首歌曲/);
    const focusAction = await session.evaluate(() => document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.action || null : null);
    assert.notEqual(focusAction, "pc-playlist-remove-confirm", "破坏性确认初始焦点不应落在移除按钮");
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-remove-cancel"]'));
    await session.waitForFunction(() => !window.PM_ACTIONS.state.pc.playlistRemoveConfirm);
    state = await session.readState();
    assert.deepEqual(state.playlists.find((item) => item.id === "p2").trackIds, p2Before.trackIds, "取消后不应移除任何歌曲");
    await session.click(pcSel('.pc-content [data-action="pc-playlist-remove-selected"]'));
    await session.waitForFunction(() => !!window.PM_ACTIONS.state.pc.playlistRemoveConfirm);
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-remove-confirm"]'));
    await session.waitForFunction(() => !window.PM_ACTIONS.state.pc.playlistRemoveConfirm, undefined, { timeout: 5000 });
    state = await session.readState();
    const p2After = state.playlists.find((item) => item.id === "p2");
    assert.ok(!p2After.trackIds.includes("a4t3") && !p2After.trackIds.includes("a7t3"), "确认后应移除所选两首");
    assert.deepEqual(p2After.trackIds, p2Before.trackIds.filter((id) => !["a4t3", "a7t3"].includes(id)), "剩余成员顺序不变");
    assert.equal(p2After.version, p2Before.version + 1);
    assert.deepEqual(playerSnapshot(state), playerSnapshot(before), "批量移除不得影响播放队列/当前曲/进度");
    ctx.check("批量移除", { removed: ["a4t3", "a7t3"], version: p2After.version });
  }),

  testCase("pc8-delete-confirm", "PC8 歌单：删除需二次确认，只删歌单不改队列/收藏，侧栏移除并离开详情", {
    requirements: ["PC8"],
  }, async (session, ctx) => {
    await openPcPlaylist(session, "p3");
    const before = await session.readState();
    await session.click(pcSel('.pc-content [data-action="pc-toggle-playlist-menu"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.playlistMenuOpen === true);
    await session.click(pcSel('.pc-content [data-action="pc-delete-playlist"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === "playlist-delete");
    const dialogText = await rawText(session, "#pc-modal-root");
    assert.match(dialogText, /删除歌单/);
    assert.match(dialogText, /整轨收藏/);
    const focusAction = await session.evaluate(() => document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.action || null : null);
    assert.notEqual(focusAction, "pc-confirm-delete-playlist", "删除确认初始焦点不应落在删除按钮");
    await session.click(pcSel('#pc-modal-root [data-action="pc-confirm-delete-playlist"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === null, undefined, { timeout: 6000 });
    const after = await session.readState();
    assert.ok(!after.playlists.some((item) => item.id === "p3"), "p3 应从歌单列表移除");
    assert.equal(after.playlists.length, before.playlists.length - 1);
    assert.ok(after.pc.view !== "playlist" || after.pc.playlistId !== "p3", "删除后应离开被删歌单详情");
    assert.equal(await session.count(pcSel('.pc-sidebar .pc-playlist-item[data-playlist="p3"]')), 0, "侧栏应移除被删歌单");
    assert.deepEqual(playerSnapshot(after), playerSnapshot(before), "删除歌单不得影响播放队列/当前曲/进度");
    assert.deepEqual([...after.playlists.map((item) => item.id)], [...before.playlists.filter((item) => item.id !== "p3").map((item) => item.id)]);
    const toast = await session.toastText();
    assert.match(toast, /已删除歌单/);
    ctx.check("删除歌单", { remaining: after.playlists.map((item) => item.id), toast });
  }),

  testCase("pc8-remove-single-undo", "PC8 歌单：行内移除立即生效并可撤销，撤销恢复原位置", {
    requirements: ["PC8"],
  }, async (session, ctx) => {
    await openPcPlaylist(session, "p2");
    const before = await session.readState();
    const p2Before = before.playlists.find((item) => item.id === "p2");
    const removedIndex = p2Before.trackIds.indexOf("a4t3");
    assert.ok(removedIndex >= 0);
    await session.click(pcSel('.pc-content [data-action="pc-playlist-remove-track"][data-track="a4t3"]'));
    await session.waitForFunction(() => {
      const playlist = window.PM.playlists.find((item) => item.id === "p2");
      return playlist && !playlist.trackIds.includes("a4t3");
    });
    let state = await session.readState();
    const p2Mid = state.playlists.find((item) => item.id === "p2");
    assert.equal(p2Mid.version, p2Before.version + 1, "行内移除应使版本 +1");
    assert.equal(p2Mid.trackIds.length, p2Before.trackIds.length - 1);
    const removeToast = await session.toastText();
    assert.match(removeToast, /已从歌单移除/);
    const undo = session.locator('#toast-region [data-action="pc-undo-playlist-remove"][data-track="a4t3"]').first();
    await undo.waitFor({ state: "visible" });
    await undo.click();
    await session.waitForFunction(() => {
      const playlist = window.PM.playlists.find((item) => item.id === "p2");
      return playlist && playlist.trackIds.includes("a4t3");
    });
    state = await session.readState();
    const p2After = state.playlists.find((item) => item.id === "p2");
    assert.deepEqual(p2After.trackIds, p2Before.trackIds, "撤销应恢复原位置与原顺序");
    assert.equal(p2After.version, p2Before.version + 2, "移除 + 撤销各使版本 +1");
    assert.deepEqual(playerSnapshot(state), playerSnapshot(before), "移除与撤销不得影响播放队列");
    const undoToast = await session.toastText();
    assert.match(undoToast, /已撤销移除/);
    ctx.check("移除并撤销", { removedIndex, version: p2After.version, removeToast, undoToast });
  }),

  testCase("pc8-conflict-failure", "PC8 歌单：保存失败保留草稿；412 冲突基于最新版重提后仅 +1 版本", {
    requirements: ["PC8"],
  }, async (session, ctx) => {
    await openPcPlaylist(session, "p2");
    const before = await session.readState();
    const p2Before = before.playlists.find((item) => item.id === "p2");
    await session.click(pcSel('.pc-content [data-action="pc-playlist-edit"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.pc.modal === "playlist-form" && state.pc.playlistForm && state.pc.playlistForm.mode === "edit";
    });
    await openDemoDetails(session, "#pc-app");
    await session.setChecked(pcSel("#pc-playlist-form-fail-demo"), true);
    await session.waitForFunction(() => !!(window.PM_ACTIONS.state.pc.playlistForm && window.PM_ACTIONS.state.pc.playlistForm.failDemo));
    await fillFieldByLabel(session, FORM_DIALOG, "歌单名称", "失败后保留的名字");
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-form-submit"]'));
    await session.waitForFunction(() => !!(window.PM_ACTIONS.state.pc.playlistForm && window.PM_ACTIONS.state.pc.playlistForm.error), undefined, { timeout: 5000 });
    let state = await session.readState();
    assert.equal(state.pc.modal, "playlist-form", "保存失败不应关闭弹层");
    assert.match(state.pc.playlistForm.error, /保存失败/);
    assert.equal(state.pc.playlistForm.name, "失败后保留的名字", "失败应保留输入");
    assert.equal(state.playlists.find((item) => item.id === "p2").version, p2Before.version, "失败不得写入或升版");
    await openDemoDetails(session, "#pc-app");
    await session.setChecked(pcSel("#pc-playlist-form-fail-demo"), false);
    await openDemoDetails(session, "#pc-app");
    await session.setChecked(pcSel("#pc-playlist-form-conflict-demo"), true);
    await session.waitForFunction(() => {
      const form = window.PM_ACTIONS.state.pc.playlistForm;
      return !!(form && form.conflictDemo && !form.failDemo);
    });
    await fillFieldByLabel(session, FORM_DIALOG, "歌单名称", "冲突后提交的名字");
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-form-submit"]'));
    await session.waitForFunction(() => !!(window.PM_ACTIONS.state.pc.playlistForm && window.PM_ACTIONS.state.pc.playlistForm.conflict), undefined, { timeout: 5000 });
    const conflictText = await rawText(session, "#pc-modal-root");
    assert.match(conflictText, /歌单已在其他设备更新|412/);
    const latestVersion = await session.evaluate(() => {
      const form = window.PM_ACTIONS.state.pc.playlistForm;
      return form && form.conflict && form.conflict.latest ? form.conflict.latest.version : null;
    });
    assert.ok(latestVersion, "冲突应携带最新版本号");
    state = await session.readState();
    assert.equal(state.playlists.find((item) => item.id === "p2").version, p2Before.version, "选择前不得写入");
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-conflict-reapply"]'));
    await session.waitForFunction(() => {
      const current = window.PM_ACTIONS.state;
      return current.pc.playlistForm === null && current.pc.modal !== "playlist-form";
    }, undefined, { timeout: 6000 });
    state = await session.readState();
    const p2After = state.playlists.find((item) => item.id === "p2");
    assert.equal(p2After.name, "冲突后提交的名字");
    assert.equal(p2After.version, latestVersion + 1, "基于最新版重提应在最新版本上仅 +1");
    assert.deepEqual(playerSnapshot(state), playerSnapshot(before));
    ctx.check("失败与冲突", { latestVersion, finalVersion: p2After.version });
  }),
];