// PC5 播放模式：四选一菜单、首尾边界、单曲循环自动重播、随机一轮不重复。
import assert from "node:assert/strict";
import { testCase } from "../../lib/testkit.mjs";
import { expectVisible } from "../../lib/index.mjs";
import { pcSel, startPcAlbum, setPcPlayMode, seekPcNearEnd } from "./shared.mjs";

async function isDisabled(locator) {
  return (await locator.isDisabled()) || (await locator.getAttribute("aria-disabled")) === "true";
}

export default [
  testCase("pc5-play-mode-menu", "PC5 播放模式：底栏单一入口打开四选一菜单，切换不打断播放", {
    requirements: ["PC5"],
  }, async (session, ctx) => {
    await startPcAlbum(session, "a6");
    assert.equal(await session.count(pcSel('[data-action="pc-shuffle"]')), 0, "PC 端不应再有独立随机按钮");
    assert.equal(await session.count(pcSel('[data-action="pc-repeat"]')), 0, "PC 端不应再有独立循环按钮");
    const modeButton = session.locator(pcSel('.pc-player [data-action="pc-open-play-mode"]')).first();
    await modeButton.waitFor({ state: "visible" });
    assert.equal(await modeButton.getAttribute("aria-haspopup"), "dialog");
    assert.match((await modeButton.getAttribute("aria-label")) || (await modeButton.innerText()), /播放模式/);
    const before = await session.readState();
    assert.equal(before.pc.playMode, "sequential");
    await modeButton.click();
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === "play-mode");
    const dialog = session.locator(pcSel('#pc-modal-root [role="dialog"]')).first();
    await dialog.waitFor({ state: "visible" });
    const dialogText = await dialog.innerText();
    for (const label of ["顺序播放", "列表循环", "单曲循环", "随机播放"]) {
      assert.ok(dialogText.includes(label), "播放模式菜单应包含「" + label + "」");
    }
    assert.equal(await session.count(pcSel('[data-action="pc-set-play-mode"][data-mode]')), 4, "播放模式菜单应恰有四项");
    await ctx.shot("play-mode-menu");
    await session.click(pcSel('label:has([data-action="pc-set-play-mode"][data-mode="repeatAll"])'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.player.playMode === "repeatAll");
    if ((await session.readState()).pc.modal === "play-mode") await session.press("Escape");
    const after = await session.readState();
    assert.equal(after.pc.playMode, "repeatAll");
    assert.deepEqual(after.pc.queue, before.pc.queue, "切换播放模式不得改变队列");
    assert.equal(after.pc.index, before.pc.index);
    assert.equal(after.pc.currentTrackId, before.pc.currentTrackId);
    assert.equal(after.pc.playing, before.pc.playing);
    assert.ok(after.pc.progress >= before.pc.progress);
    const label = await modeButton.innerText();
    assert.match(label, /列表循环/, "模式按钮应显示当前模式名称");
    const aria = (await modeButton.getAttribute("aria-label")) || "";
    if (aria) assert.match(aria, /列表循环/);
    ctx.check("菜单与切换", { modes: 4, selected: "列表循环" });
  }),

  testCase("pc5-play-mode-boundaries", "PC5 播放模式：顺序首尾禁用与自动停止、列表循环首尾相接、单曲循环手动按列表/自动重播", {
    requirements: ["PC5"],
  }, async (session, ctx) => {
    // 顺序播放
    await setPcPlayMode(session, "sequential");
    await startPcAlbum(session, "a6");
    let state = await session.readState();
    assert.deepEqual(state.pc.queue, ["a6t1", "a6t2", "a6t3", "a6t4"], "专辑 a6 应生成 4 首队列");
    assert.equal(state.pc.index, 0);
    const prev = session.locator(pcSel('.pc-player [data-action="pc-prev"]')).first();
    const next = session.locator(pcSel('.pc-player [data-action="pc-next"]')).first();
    assert.equal(await isDisabled(prev), true, "顺序播放开头应禁用上一首");
    for (let step = 0; step < 3; step += 1) { await next.click(); await session.wait(40); }
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.player.index === 3);
    assert.equal(await isDisabled(next), true, "顺序播放末尾应禁用下一首");
    await seekPcNearEnd(session, 1);
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.player.playing === false, undefined, { timeout: 4000 });
    state = await session.readState();
    assert.equal(state.pc.index, 3, "顺序播完应停在最后一首");
    assert.equal(state.pc.currentTrackId, "a6t4");
    await session.click(pcSel('.pc-player [data-action="pc-play-pause"]'));
    await session.waitForFunction(() => {
      const p = window.PM_ACTIONS.state.pc.player;
      return p.playing === true && p.index === 3 && p.progress <= 3;
    }, undefined, { timeout: 2500 });
    // 列表循环
    await setPcPlayMode(session, "repeatAll");
    await startPcAlbum(session, "a6");
    assert.equal(await isDisabled(prev), false, "列表循环开头上一首可用（回到末尾）");
    await prev.click();
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.player.index === 3, undefined, { timeout: 2500 });
    state = await session.readState();
    assert.equal(state.pc.currentTrackId, "a6t4");
    await next.click();
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.player.index === 0, undefined, { timeout: 2500 });
    // 单曲循环：手动下一首按列表，自动播完重播当前曲
    await setPcPlayMode(session, "repeatOne");
    await startPcAlbum(session, "a6");
    await next.click();
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.player.index === 1, undefined, { timeout: 2500 });
    await seekPcNearEnd(session, 1);
    await session.waitForFunction(() => {
      const p = window.PM_ACTIONS.state.pc.player;
      return p.playing === true && p.index === 1 && p.progress <= 2;
    }, undefined, { timeout: 4000 });
    state = await session.readState();
    assert.equal(state.pc.index, 1, "单曲循环自动播完应重播当前曲");
    assert.equal(state.pc.currentTrackId, "a6t2");
    assert.equal(state.pc.playing, true);
    ctx.check("边界", { sequentialStopsAtEnd: true, repeatAllWraps: true, repeatOneReplays: true });
  }),

  testCase("pc5-shuffle-no-repeat", "PC5 随机播放：不改队列顺序、一轮内不重复、可切换到顺序模式", {
    requirements: ["PC5"],
  }, async (session, ctx) => {
    await setPcPlayMode(session, "shuffle");
    await startPcAlbum(session, "a6");
    const initial = await session.readState();
    const queueOrder = initial.pc.queue.slice();
    assert.deepEqual(queueOrder, ["a6t1", "a6t2", "a6t3", "a6t4"]);
    const next = session.locator(pcSel('.pc-player [data-action="pc-next"]')).first();
    const sequence = [initial.pc.currentTrackId];
    for (let step = 0; step < 3; step += 1) {
      const last = sequence[sequence.length - 1];
      await next.click();
      await session.waitForFunction((prev) => {
        const p = window.PM_ACTIONS.state.pc.player;
        return p.queue[p.index] !== prev;
      }, last, { timeout: 2500 });
      const current = await session.readState();
      sequence.push(current.pc.currentTrackId);
    }
    assert.equal(new Set(sequence).size, 4, "随机一轮内不应重复曲目，实际：" + sequence.join(","));
    assert.deepEqual([...new Set(sequence)].sort(), [...queueOrder].sort(), "随机排列应覆盖队列全部曲目");
    const afterRound = await session.readState();
    assert.deepEqual(afterRound.pc.queue, queueOrder, "随机播放不得改变队列顺序");
    assert.ok(afterRound.pc.shuffleHistoryLength >= 4, "应记录随机历史");
    const lastOfRound = sequence[sequence.length - 1];
    await next.click();
    await session.waitForFunction((prev) => {
      const p = window.PM_ACTIONS.state.pc.player;
      return p.queue[p.index] !== prev;
    }, lastOfRound, { timeout: 2500 });
    const roundTwo = await session.readState();
    assert.notEqual(roundTwo.pc.currentTrackId, lastOfRound, "新一轮首曲不应与刚播完的曲相同");
    assert.deepEqual(roundTwo.pc.queue, queueOrder);
    await setPcPlayMode(session, "sequential");
    const exited = await session.readState();
    assert.equal(exited.pc.playMode, "sequential");
    assert.equal(exited.pc.currentTrackId, roundTwo.pc.currentTrackId, "退出随机后当前曲保持");
    assert.deepEqual(exited.pc.queue, queueOrder);
    ctx.check("随机一轮", { sequence, nextRoundFirst: roundTwo.pc.currentTrackId, history: afterRound.pc.shuffleHistoryLength });
  }),
];
