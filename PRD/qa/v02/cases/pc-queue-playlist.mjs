// PC7 队列→存为歌单：入口顺序与禁用、默认表单、默认名避重、取消确认与名称校验。
import assert from "node:assert/strict";
import { testCase } from "../../lib/testkit.mjs";
import { pcSel, appSel, startPcAlbum, openPcQueue, fillFieldByLabel, rawText } from "./shared.mjs";

const FORM_DIALOG = pcSel('#pc-modal-root [role="dialog"]');

async function openQueueSaveForm(session) {
  const state = await session.readState();
  if (!state.pc.queueOpen) await openPcQueue(session);
  await session.click(pcSel('.queue-panel [data-action="pc-queue-save-playlist"]'));
  await session.waitForFunction(() => {
    const state = window.PM_ACTIONS.state;
    return state.pc.modal === "playlist-form" && state.pc.playlistForm && state.pc.playlistForm.mode === "create";
  });
  await session.waitFor(FORM_DIALOG, { state: "visible" });
}

export default [
  testCase("pc7-queue-save-order-disabled", "PC7 队列：存为歌单位于清空左侧；队列≤1 清空禁用、空队列存为歌单禁用", {
    requirements: ["PC7"],
  }, async (session, ctx) => {
    await startPcAlbum(session, "a6");
    await openPcQueue(session);
    const order = await session.evaluate(() => Array.from(document.querySelectorAll("#pc-app .queue-panel button[data-action]")).map((el) => el.dataset.action));
    const saveIdx = order.indexOf("pc-queue-save-playlist");
    const clearIdx = order.indexOf("pc-queue-clear");
    assert.ok(saveIdx >= 0, "队列头部应有 存为歌单");
    assert.ok(clearIdx >= 0, "队列头部应有 清空");
    assert.ok(saveIdx < clearIdx, "存为歌单应在清空左侧，实际顺序：" + order.join(", "));
    assert.equal(await session.count(pcSel('.queue-panel [data-action="pc-queue-clear"]')), 1, "清空按钮应在队列≤1 时仍保留在 DOM（禁用）");
    // 移除到只剩 1 首：清空禁用
    for (let i = 0; i < 3; i += 1) {
      await session.click(pcSel('.queue-panel [data-action="pc-queue-remove"]'));
      await session.wait(60);
    }
    let state = await session.readState();
    assert.equal(state.pc.queueLength, 1);
    let clear = session.locator(pcSel('.queue-panel [data-action="pc-queue-clear"]'));
    assert.equal((await clear.isDisabled()) || (await clear.getAttribute("aria-disabled")) === "true", true, "队列只剩 1 首时清空应禁用");
    let save = session.locator(pcSel('.queue-panel [data-action="pc-queue-save-playlist"]'));
    assert.equal((await save.isDisabled()) || (await save.getAttribute("aria-disabled")) === "true", false, "队列 1 首时仍可存为歌单");
    // 移除最后一首：空队列，存为歌单禁用
    await session.click(pcSel('.queue-panel [data-action="pc-queue-remove"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.player.queue.length === 0);
    state = await session.readState();
    assert.equal(state.pc.queueLength, 0);
    save = session.locator(pcSel('.queue-panel [data-action="pc-queue-save-playlist"]'));
    assert.equal((await save.isDisabled()) || (await save.getAttribute("aria-disabled")) === "true", true, "空队列时存为歌单应禁用");
    clear = session.locator(pcSel('.queue-panel [data-action="pc-queue-clear"]'));
    assert.equal((await clear.isDisabled()) || (await clear.getAttribute("aria-disabled")) === "true", true);
    ctx.check("顺序", order.filter((action) => ["pc-queue-save-playlist", "pc-queue-clear"].includes(action)));
    await ctx.shot("queue-empty");
  }),

  testCase("pc7-queue-save-flow", "PC7 队列存为歌单：默认名/描述、按队列顺序创建、队列与播放不变、双端可见", {
    requirements: ["PC7"],
  }, async (session, ctx) => {
    await startPcAlbum(session, "a6");
    const before = await session.readState();
    assert.deepEqual(before.pc.queue, ["a6t1", "a6t2", "a6t3", "a6t4"]);
    await openQueueSaveForm(session);
    let state = await session.readState();
    assert.equal(state.pc.playlistForm.source, "queue");
    assert.deepEqual(state.pc.playlistForm.queueIds || [], before.pc.queue, "表单应持有打开时的队列快照");
    assert.match(state.pc.playlistForm.name, /^播放队列 \d{4}-\d{2}-\d{2} \d{2}:\d{2}$/, "默认名应为 播放队列 YYYY-MM-DD HH:mm");
    await fillFieldByLabel(session, FORM_DIALOG, "歌单名称", "QA 队列歌单");
    await fillFieldByLabel(session, FORM_DIALOG, "描述", "由播放队列生成");
    await session.waitForFunction(() => {
      const form = window.PM_ACTIONS.state.pc.playlistForm;
      return form && form.name === "QA 队列歌单" && form.description === "由播放队列生成";
    });
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-form-submit"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.pc.modal === null && state.pc.playlistForm === null;
    }, undefined, { timeout: 6000 });
    state = await session.readState();
    const created = state.playlists.find((item) => item.name === "QA 队列歌单");
    assert.ok(created, "应创建歌单 QA 队列歌单");
    assert.deepEqual(created.trackIds, before.pc.queue, "歌单曲目应按队列首次出现顺序");
    assert.equal(created.description, "由播放队列生成");
    assert.equal(created.version, 1);
    assert.equal(state.playlists.length, before.playlists.length + 1);
    assert.deepEqual(state.pc.queue, before.pc.queue, "保存歌单不得改变队列");
    assert.equal(state.pc.index, before.pc.index);
    assert.equal(state.pc.currentTrackId, before.pc.currentTrackId);
    assert.equal(state.pc.playing, before.pc.playing);
    assert.equal(await session.count(pcSel('.pc-sidebar .pc-playlist-item[data-playlist="' + created.id + '"]')), 1, "新歌单应出现在 PC 侧栏");
    const toast = await session.toastText();
    assert.match(toast, /已创建歌单|已保存歌单/, "成功 Toast 应提示已创建/保存歌单");
    // 切到 App 的“我的”，确认同一歌单可见（数据共享）
    await session.click('[data-proto-platform="app"]');
    await session.click(appSel('[data-action="app-tab"][data-tab="mine"]'));
    const mineText = await session.text(appSel(".app-scroll"));
    assert.ok(mineText.includes("QA 队列歌单"), "App 我的页应能看到新歌单");
    ctx.check("新建歌单", { id: created.id, name: created.name, version: created.version, toast });
    await ctx.shot("playlist-created");
  }),

  testCase("pc7-queue-save-dedupe", "PC7 队列存为歌单：连续两次默认名避重（追加 (2)）", {
    requirements: ["PC7"],
  }, async (session, ctx) => {
    await startPcAlbum(session, "a6");
    await openQueueSaveForm(session);
    const firstName = (await session.readState()).pc.playlistForm.name;
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-form-submit"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === null && window.PM_ACTIONS.state.pc.playlistForm === null);
    await openQueueSaveForm(session);
    const secondName = (await session.readState()).pc.playlistForm.name;
    assert.notEqual(secondName, firstName, "第二次打开表单的默认名应避开已有歌单");
    if (secondName.replace(/\s*[（(]\d+[)）]$/, "") === firstName) {
      assert.match(secondName, /2[)）]$/, "重复默认名应按 (2) 递增");
    }
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-form-submit"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === null && window.PM_ACTIONS.state.pc.playlistForm === null);
    const state = await session.readState();
    assert.ok(state.playlists.some((item) => item.name === firstName));
    assert.ok(state.playlists.some((item) => item.name === secondName));
    ctx.check("默认名避重", { firstName, secondName });
  }),

  testCase("pc7-queue-save-cancel-confirm", "PC7 队列存为歌单：脏取消需确认；名称空校验不创建；放弃后不变", {
    requirements: ["PC7"],
  }, async (session, ctx) => {
    await startPcAlbum(session, "a6");
    const before = await session.readState();
    await openQueueSaveForm(session);
    await fillFieldByLabel(session, FORM_DIALOG, "歌单名称", "QA 取消歌单");
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-form-cancel"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.playlistFormConfirm === true);
    const confirmText = await rawText(session, "#pc-modal-root");
    assert.match(confirmText, /放弃未保存的修改/);
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-form-stay"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.playlistFormConfirm === false);
    let state = await session.readState();
    assert.equal(state.pc.modal, "playlist-form");
    assert.equal(state.pc.playlistForm.name, "QA 取消歌单", "继续编辑应保留输入");
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-form-cancel"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.playlistFormConfirm === true);
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-form-discard"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.pc.modal === null && state.pc.playlistForm === null;
    });
    state = await session.readState();
    assert.equal(state.playlists.length, before.playlists.length, "放弃后不应创建歌单");
    assert.deepEqual(state.pc.queue, before.pc.queue);
    // 名称必填校验
    await openQueueSaveForm(session);
    await fillFieldByLabel(session, FORM_DIALOG, "歌单名称", "");
    await session.waitForFunction(() => {
      const button = document.querySelector('#pc-modal-root [data-action="pc-playlist-form-submit"]');
      return !!(button && button.disabled);
    }, undefined, { timeout: 3000 });
    state = await session.readState();
    assert.equal(state.pc.modal, "playlist-form", "名称为空时不应关闭创建弹层");
    assert.equal(state.playlists.length, before.playlists.length, "名称为空时不应创建歌单");
    const text = await rawText(session, "#pc-modal-root");
    assert.match(text, /歌单名称/, "表单应保持名称字段可见");
    const submitState = await session.evaluate(() => {
      const button = document.querySelector('#pc-modal-root [data-action="pc-playlist-form-submit"]');
      return { disabled: !!(button && button.disabled), title: button ? button.title : "" };
    });
    assert.equal(submitState.disabled, true);
    assert.match(submitState.title, /请填写/, "禁用的创建按钮应通过 title 给出原因");
    ctx.check("取消确认与校验", { lists: state.playlists.length });
  }),
];
