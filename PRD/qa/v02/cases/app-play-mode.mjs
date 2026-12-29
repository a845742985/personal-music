// App4 播放模式：四选一底部弹层，按端独立保存。
import assert from "node:assert/strict";
import { testCase } from "../../lib/testkit.mjs";
import { appSel } from "./shared.mjs";

async function openAppPlayerFromHome(session) {
  const mini = session.locator(appSel('.mini-open[data-action="app-open-player"]')).first();
  await mini.waitFor({ state: "visible" });
  await mini.click();
  await session.waitForFunction(() => window.PM_ACTIONS.state.app.screen === "player");
  await session.waitForFunction(() => window.PM_ACTIONS.state.app.player.queue.length > 0);
}

export default [
  testCase("app4-play-mode-menu", "App4 播放模式：全屏播放器打开四项底部弹层，切换不改队列/进度且与 PC 独立", {
    requirements: ["App4"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    await openAppPlayerFromHome(session);
    assert.equal(await session.count(appSel('[data-action="app-shuffle"]')), 0, "App 不应再有独立随机按钮");
    assert.equal(await session.count(appSel('[data-action="app-repeat"]')), 0, "App 不应再有独立循环按钮");
    const before = await session.readState();
    assert.equal(before.app.playMode, "sequential");
    const modeButton = session.locator(appSel('[data-action="app-open-play-mode"]')).first();
    await modeButton.waitFor({ state: "visible" });
    assert.equal(await modeButton.getAttribute("aria-haspopup"), "dialog");
    assert.match((await modeButton.getAttribute("aria-label")) || "", /播放模式/);
    await modeButton.click();
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal === "play-mode");
    const overlay = session.locator(appSel('.app-overlay[role="dialog"]')).first();
    await overlay.waitFor({ state: "visible" });
    const text = await overlay.innerText();
    for (const label of ["顺序播放", "列表循环", "单曲循环", "随机播放"]) {
      assert.ok(text.includes(label), "App 播放模式弹层应包含「" + label + "」");
    }
    assert.equal(await session.count(appSel('[data-action="app-set-play-mode"][data-mode]')), 4, "应恰有四项模式");
    await ctx.shot("app-play-mode");
    await session.click(appSel('[data-action="app-set-play-mode"][data-mode="repeatOne"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.player.playMode === "repeatOne");
    const after = await session.readState();
    assert.equal(after.app.playMode, "repeatOne");
    assert.deepEqual(after.app.queue, before.app.queue, "切换播放模式不得改变队列");
    assert.equal(after.app.index, before.app.index);
    assert.equal(after.app.currentTrackId, before.app.currentTrackId);
    assert.equal(after.app.playing, before.app.playing);
    assert.ok(after.app.progress >= before.app.progress);
    const playerText = await session.text(appSel(".app-player-shell"));
    assert.match(playerText, /单曲循环/, "播放器应显示当前模式名称");
    const independent = await session.evaluate(() => ({
      app: window.PM.playMode("app"),
      pc: window.PM.playMode("pc"),
    }));
    assert.equal(independent.app, "repeatOne");
    assert.equal(independent.pc, "sequential", "PC 与 App 的 playMode 应各自独立");
    ctx.check("模式切换", { mode: after.app.playMode, pcMode: independent.pc });
  }),
];
