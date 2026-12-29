// 需求外结构性场景：空队列基线（不再回退到第一首歌）。
import assert from "node:assert/strict";
import { testCase } from "../../lib/testkit.mjs";
import { expectVisible } from "../../lib/index.mjs";
import { pcSel, appSel, openPcQueue, openAppPlayer, openAppQueue } from "./shared.mjs";

export default [
  testCase("empty-queue-pc", "空队列基线（PC）：无幽灵曲目、界面显示未在播放、存为歌单/清空/播放禁用、模式仍可切换", {
    requirements: ["PC5", "PC7"],
  }, async (session, ctx) => {
    await openPcQueue(session);
    for (let guard = 0; guard < 10; guard += 1) {
      const length = (await session.readState()).pc.queueLength;
      if (!length) break;
      await session.click(pcSel('.queue-panel [data-action="pc-queue-remove"]'));
      await session.waitForFunction((value) => window.PM_ACTIONS.state.pc.player.queue.length === value, length - 1);
    }
    const state = await session.readState();
    assert.equal(state.pc.queueLength, 0, "队列应被真正清空");
    const current = await session.evaluate(() => window.PM.currentTrack("pc"));
    assert.equal(current, null, "空队列时 PM.currentTrack 应返回 null，而不是回退到第一首歌");
    const queueText = await session.text(pcSel(".queue-panel"));
    assert.match(queueText, /队列是空的|队列为空/);
    const save = session.locator(pcSel('.queue-panel [data-action="pc-queue-save-playlist"]')).first();
    assert.equal((await save.isDisabled()) || (await save.getAttribute("aria-disabled")) === "true", true, "空队列时存为歌单应禁用");
    const clear = session.locator(pcSel('.queue-panel [data-action="pc-queue-clear"]')).first();
    assert.equal((await clear.isDisabled()) || (await clear.getAttribute("aria-disabled")) === "true", true, "空队列时清空应禁用");
    const play = session.locator(pcSel('.pc-player .player-play')).first();
    assert.equal(await play.isDisabled(), true, "空队列时播放按钮应禁用");
    // 模式菜单仍可打开并保存偏好
    await session.click(pcSel('.pc-player [data-action="pc-open-play-mode"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === "play-mode");
    const dialogText = await session.text(pcSel('#pc-modal-root [role="dialog"]'));
    assert.match(dialogText, /队列为空|空队列/);
    await session.click(pcSel('label:has([data-action="pc-set-play-mode"][data-mode="repeatAll"])'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.player.playMode === "repeatAll");
    const after = await session.readState();
    assert.equal(after.pc.queueLength, 0, "空队列切换模式不应凭空生成曲目");
    assert.equal(await session.evaluate(() => window.PM.currentTrack("pc")), null);
    ctx.check("空队列", { current: null, playMode: after.pc.playMode });
    await ctx.shot("empty-queue");
  }),

  testCase("empty-queue-app", "空队列基线（App）：移除全部队列后当前曲为 null、不崩溃且不出现幽灵曲目", {
    requirements: ["App2", "App4", "App5"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    await openAppPlayer(session);
    await openAppQueue(session);
    for (let guard = 0; guard < 12; guard += 1) {
      const length = (await session.readState()).app.queueLength;
      if (!length) break;
      const remove = session.locator(appSel('.app-overlay [data-action="app-queue-remove"]'));
      if (!(await remove.count())) break;
      await remove.first().click();
      await session.waitForFunction((value) => window.PM_ACTIONS.state.app.player.queue.length === value, length - 1);
    }
    const state = await session.readState();
    assert.equal(state.app.queueLength, 0, "App 队列应被清空");
    const current = await session.evaluate(() => window.PM.currentTrack("app"));
    assert.equal(current, null, "App 空队列时 currentTrack 应为 null");
    assert.equal(state.app.playing, false, "空队列不应仍在播放");
    assert.equal(state.app.currentTrackId, null);
    // 回到曲库/首页不应报错
    for (let attempt = 0; attempt < 4; attempt += 1) {
      const currentState = await session.readState();
      if (currentState.app.screen === "tabs" && !currentState.app.modal) break;
      await session.press("Escape");
      await session.wait(120);
    }
    await session.click(appSel('[data-action="app-tab"][data-tab="home"]'));
    const homeText = await session.text(appSel(".app-scroll"));
    assert.match(homeText, /尚无播放内容|队列为空|未在播放|继续聆听/);
    ctx.check("App 空队列", { queueLength: 0, current: null, playing: false });
    await ctx.shot("empty-queue");
  }),
];
