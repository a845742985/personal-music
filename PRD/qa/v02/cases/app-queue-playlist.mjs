// App5 队列存为歌单：入口顺序、在线创建、全本机队列禁用并说明。
import assert from "node:assert/strict";
import { testCase } from "../../lib/testkit.mjs";
import { appSel, pcSel, openAppPlayer, openAppQueue, openDemoDetails, fillFieldByLabel, rawText } from "./shared.mjs";

const FORM_DIALOG = appSel('.app-overlay[role="dialog"]');

async function openQueueForm(session) {
  await openAppPlayer(session);
  await openAppQueue(session);
  await session.click(appSel('[data-action="app-queue-save-playlist"]'));
  await session.waitForFunction(() => {
    const state = window.PM_ACTIONS.state;
    return state.app.modal === "playlist-form" && state.app.playlistForm && state.app.playlistForm.source === "queue";
  }, undefined, { timeout: 5000 });
  await session.waitFor(FORM_DIALOG, { state: "visible" });
}

export default [
  testCase("app5-queue-save-playlist", "App5 队列存为歌单：存为歌单在清空左侧，在线创建后 PC 侧栏同步，队列与播放不变", {
    requirements: ["App5"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    await openAppPlayer(session);
    const before = await session.readState();
    assert.ok(before.app.queue.length > 0);
    await openAppQueue(session);
    const order = await session.evaluate(() => Array.from(document.querySelectorAll("#app-screen .app-overlay [data-action]")).map((el) => el.dataset.action));
    const saveIdx = order.indexOf("app-queue-save-playlist");
    const clearIdx = order.indexOf("app-queue-clear");
    assert.ok(saveIdx >= 0 && clearIdx >= 0, "队列弹层应有 存为歌单 与 清空队列");
    assert.ok(saveIdx < clearIdx, "存为歌单应位于清空队列左侧，实际：" + order.filter((a) => a.indexOf("app-queue") === 0).join(", "));
    await session.click(appSel('[data-action="app-queue-save-playlist"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.app.modal === "playlist-form" && state.app.playlistForm && state.app.playlistForm.source === "queue";
    });
    let state = await session.readState();
    assert.match(state.app.playlistForm.name, /^播放队列 \d{4}-\d{2}-\d{2} \d{2}:\d{2}$/, "默认名应为 播放队列 YYYY-MM-DD HH:mm");
    assert.deepEqual(state.app.playlistForm.queueIds, before.app.queue, "表单应持有打开时的队列快照");
    await session.fill(appSel("#app-playlist-form-name"), "QA App 队列歌单");
    await session.fill(appSel("#app-playlist-form-desc"), "由 App 队列生成");
    await session.click(appSel('[data-action="app-playlist-form-submit"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.app.playlistForm === null && state.app.modal !== "playlist-form";
    }, undefined, { timeout: 7000 });
    state = await session.readState();
    const created = state.playlists.find((item) => item.name === "QA App 队列歌单");
    assert.ok(created, "应创建歌单 QA App 队列歌单");
    assert.deepEqual(created.trackIds, before.app.queue, "按队列首次出现顺序保存全部电脑曲目");
    assert.equal(created.description, "由 App 队列生成");
    assert.equal(created.version, 1);
    assert.deepEqual(state.app.queue, before.app.queue, "存为歌单不得改变队列");
    assert.equal(state.app.index, before.app.index);
    assert.equal(state.app.currentTrackId, before.app.currentTrackId);
    assert.equal(state.app.playing, before.app.playing);
    const toast = await session.toastText();
    assert.match(toast, /已创建歌单|已保存歌单/);
    await ctx.shot("saved");
    // 切到 PC：新歌单出现在侧栏
    await session.click('[data-proto-platform="pc"]');
    await session.waitForFunction(() => window.PM_ACTIONS.state.platform === "pc");
    await session.waitFor(pcSel('.pc-sidebar .pc-playlist-item[data-playlist="' + created.id + '"]'), { state: "visible" });
    ctx.check("新建歌单", { id: created.id, name: created.name, tracks: created.trackIds.length, toast });
  }),

  testCase("app5-queue-all-local-disabled", "App5 队列存为歌单：队列全为本机曲目时不可保存并说明先上传", {
    requirements: ["App5"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    const before = await session.readState();
    await session.click(appSel('[data-action="app-tab"][data-tab="library"]'));
    await session.click(appSel('[data-action="app-source"][data-source="local"]'));
    const grant = session.locator(appSel('[data-action="app-grant-local"]'));
    if (await grant.count()) {
      await grant.first().click();
      await session.waitForFunction(() => window.PM_ACTIONS.state.app.localPermission === true);
    }
    await session.click(appSel('[data-action="app-play-track"][data-track="l1"]'));
    await session.waitForFunction(() => {
      const player = window.PM_ACTIONS.state.app.player;
      return player.playing && player.queue[player.index] === "l1";
    });
    await openAppPlayer(session);
    await openAppQueue(session);
    const saveBtn = session.locator(appSel('[data-action="app-queue-save-playlist"]')).first();
    const disabled = (await saveBtn.isDisabled()) || (await saveBtn.getAttribute("aria-disabled")) === "true";
    let formState = null;
    if (disabled) {
      const queueText = await session.text(appSel('.app-overlay[role="dialog"]'));
      assert.match(queueText, /本机|上传|电脑曲库/, "禁用时应说明原因");
    } else {
      await saveBtn.click();
      await session.waitForFunction(() => {
        const state = window.PM_ACTIONS.state;
        return state.app.modal === "playlist-form" && state.app.playlistForm && state.app.playlistForm.source === "queue";
      });
      formState = (await session.readState()).app.playlistForm;
      assert.equal(formState.keepCount, 0, "全本机队列可保存的电脑曲目数应为 0");
      assert.ok(formState.skipCount > 0, "应统计跳过的本机曲目数");
      const submit = session.locator(appSel('[data-action="app-playlist-form-submit"]')).first();
      assert.equal((await submit.isDisabled()) || (await submit.getAttribute("aria-disabled")) === "true", true, "M=0 时创建按钮应禁用");
      const formText = await session.text(FORM_DIALOG);
      assert.match(formText, /都不在电脑曲库|本机歌曲|先上传/, "应说明队列歌曲不在电脑曲库、需先上传");
    }
    const after = await session.readState();
    assert.equal(after.playlists.length, before.playlists.length, "全本机队列不应创建歌单");
    assert.equal(after.app.queue.length > 0, true);
    ctx.check("全本机队列", { buttonDisabled: disabled, form: formState });
  }),

  testCase("app5-mixed-queue-save", "App5 混源队列：搜索播放本机曲后队列含电脑曲+本机曲，存为歌单跳过 1 首本机曲只保存 6 首", {
    requirements: ["App5"], open: { platform: "app", theme: "dark" },
    note: "搜索“夜”同时返回电脑曲与本机 l1；验证 keepCount=6 / skipCount=1 与创建结果。",
  }, async (session, ctx) => {
    await session.click(appSel('.app-tabbar [data-action="app-tab"][data-tab="library"]'));
    await session.click(appSel('[data-action="app-source"][data-source="local"]'));
    const grant = session.locator(appSel('[data-action="app-grant-local"]'));
    if (await grant.count()) {
      await grant.first().click();
      await session.waitForFunction(() => window.PM_ACTIONS.state.app.localPermission === true);
    }
    await session.click(appSel('.app-tabbar [data-action="app-tab"][data-tab="search"]'));
    await session.fill(appSel("#app-search-input"), "夜", { pressEnter: true });
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.search === "夜");
    await session.wait(150);
    const localRow = session.locator(appSel('.app-scroll [data-action="app-play-track"][data-track="l1"]')).first();
    await localRow.waitFor({ state: "visible" });
    await localRow.click();
    await session.waitForFunction(() => {
      const player = window.PM_ACTIONS.state.app.player;
      return player.playing && player.queue[player.index] === "l1";
    });
    const before = await session.readState();
    assert.equal(before.app.queue.length, 7, "搜索“夜”应得到 7 首队列（6 首电脑曲 + 1 首本机曲）");
    assert.ok(before.app.queue.includes("l1"));
    const remoteCount = await session.evaluate(() => window.PM_ACTIONS.state.app.player.queue.filter((id) => window.PM.isPcTrack(window.PM.getTrack(id))).length);
    assert.equal(remoteCount, 6, "队列中应有 6 首电脑曲目");
    await openAppPlayer(session);
    await openAppQueue(session);
    await session.click(appSel('[data-action="app-queue-save-playlist"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.app.modal === "playlist-form" && state.app.playlistForm && state.app.playlistForm.source === "queue";
    });
    let state = await session.readState();
    assert.equal(state.app.playlistForm.skipCount, 1, "应跳过 1 首本机歌曲");
    assert.equal(state.app.playlistForm.keepCount, 6, "应保存 6 首电脑曲目");
    const formText = await rawText(session, "#app-screen .app-overlay[role=\"dialog\"]");
    assert.match(formText, /跳过|本机歌曲/, "表单应说明本机歌曲将被跳过");
    assert.match(formText, /1 首/);
    await session.fill(appSel("#app-playlist-form-name"), "QA 混源队列歌单");
    await session.click(appSel('[data-action="app-playlist-form-submit"]'));
    await session.waitForFunction(() => {
      const current = window.PM_ACTIONS.state;
      return current.app.playlistForm === null && current.app.modal !== "playlist-form";
    }, undefined, { timeout: 7000 });
    state = await session.readState();
    const created = state.playlists.find((item) => item.name === "QA 混源队列歌单");
    assert.ok(created, "应创建 QA 混源队列歌单");
    assert.equal(created.trackIds.length, 6, "新歌单应只含 6 首电脑曲");
    assert.ok(!created.trackIds.includes("l1"), "新歌单不应包含本机歌曲 l1");
    const allPc = await session.evaluate((ids) => ids.every((id) => window.PM.isPcTrack(window.PM.getTrack(id))), created.trackIds);
    assert.equal(allPc, true, "新歌单成员应全部为电脑曲库曲目");
    assert.deepEqual(created.trackIds, before.app.queue.filter((id) => id !== "l1"), "电脑曲目应按队列顺序保存");
    assert.deepEqual(state.app.queue, before.app.queue, "存为歌单不应改变混源队列");
    assert.equal(state.app.index, before.app.index);
    assert.equal(state.app.currentTrackId, "l1");
    assert.equal(state.app.playing, before.app.playing);
    const toast = await session.toastText();
    assert.match(toast, /已创建歌单/);
    ctx.check("混源队列存歌单", { queue: before.app.queue, keepCount: 6, skipCount: 1, playlist: created.trackIds, toast });
    await ctx.shot("mixed-queue-saved");
  }),
];