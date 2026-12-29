// PC1 输出设备：默认跟随系统、显式选择、掉线不可用与恢复、应用失败、与 EQ/App 解耦。
import assert from "node:assert/strict";
import { testCase } from "../../lib/testkit.mjs";
import { expectVisible } from "../../lib/index.mjs";
import { pcSel, appSel, openPcSettings, openDemoDetails } from "./shared.mjs";

async function openOutputDialog(session) {
  const state = await session.readState();
  if (state.pc.modal !== "output") {
    await session.click(pcSel('[data-action="pc-open-output"]'));
  }
  await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === "output");
  await expectVisible(session, pcSel('#pc-modal-root [role="dialog"]'), "输出设备弹层应可见");
}

async function choose(session, data) {
  await openOutputDialog(session);
  // 选项是 sr-only 单选 input，真实点击目标是包住它的 label；直接点 input 会被 label 拦截。
  const attrs = Object.entries(data).map(([key, value]) => '[data-' + key + '="' + value + '"]').join("");
  await session.click(pcSel('label:has([data-action="pc-output-choose"]' + attrs + ')'));
}

export default [
  testCase("pc1-output-default", "PC1 输出设备：默认跟随系统默认，弹层列出全部端点", {
    requirements: ["PC1"],
  }, async (session, ctx) => {
    await openPcSettings(session);
    const content = await session.text(pcSel(".pc-content"));
    assert.match(content, /输出设备/);
    assert.match(content, /跟随系统默认/);
    const state = await session.readState();
    assert.equal(state.pc.output.mode, "follow");
    assert.equal(state.pc.outputSummary.mode, "follow");
    assert.match(state.pc.outputSummary.title, /跟随系统默认/);
    assert.match(state.pc.outputSummary.detail, /扬声器/);
    await openOutputDialog(session);
    const dialogText = await session.text(pcSel('#pc-modal-root [role="dialog"]'));
    assert.match(dialogText, /跟随系统默认/);
    for (const id of ["spk-realtek", "hdmi-lg", "bt-wh", "usb-dac"]) {
      assert.equal(await session.count(pcSel('[data-action="pc-output-choose"][data-mode="explicit"][data-device="' + id + '"]')), 1, "弹层应提供输出端点 " + id);
    }
    await ctx.shot("output-dialog");
  }),

  testCase("pc1-output-explicit", "PC1 输出设备：显式选择并切回跟随，不改变播放/队列/进度", {
    requirements: ["PC1"],
  }, async (session, ctx) => {
    await openPcSettings(session);
    if (!(await session.readState()).pc.playing) {
      await session.click(pcSel(".pc-player .player-play"));
      await session.waitForFunction(() => window.PM_ACTIONS.state.pc.player.playing === true);
    }
    const before = await session.readState();
    await choose(session, { mode: "explicit", device: "usb-dac" });
    await session.waitForFunction(() => {
      const output = window.PM_ACTIONS.state.pc.output;
      return output.mode === "explicit" && output.endpointId === "usb-dac";
    });
    const after = await session.readState();
    assert.equal(after.pc.output.mode, "explicit");
    assert.equal(after.pc.output.endpointId, "usb-dac");
    assert.match(after.pc.outputSummary.title, /USB DAC/);
    assert.deepEqual(after.pc.queue, before.pc.queue);
    assert.equal(after.pc.currentTrackId, before.pc.currentTrackId);
    assert.equal(after.pc.playing, before.pc.playing);
    assert.ok(after.pc.progress >= before.pc.progress);
    await choose(session, { mode: "follow" });
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.output.mode === "follow");
    const follow = await session.readState();
    assert.equal(follow.pc.output.endpointId, null);
    assert.match(follow.pc.outputSummary.title, /跟随系统默认/);
    assert.equal(follow.pc.playing, after.pc.playing);
    ctx.check("显式输出", { title: after.pc.outputSummary.title, detail: after.pc.outputSummary.detail });
  }),

  testCase("pc1-output-unavailable", "PC1 输出设备：显式端点掉线即暂停并显示不可用，可恢复且不自动播放", {
    requirements: ["PC1"],
  }, async (session, ctx) => {
    await openPcSettings(session);
    if (!(await session.readState()).pc.playing) {
      await session.click(pcSel(".pc-player .player-play"));
      await session.waitForFunction(() => window.PM_ACTIONS.state.pc.player.playing === true);
    }
    await choose(session, { mode: "explicit", device: "bt-wh" });
    await session.waitForFunction(() => {
      const output = window.PM_ACTIONS.state.pc.output;
      return output.mode === "explicit" && output.endpointId === "bt-wh";
    });
    const playingBefore = await session.readState();
    await openOutputDialog(session);
    await openDemoDetails(session, "#pc-modal-root");
    await session.click(pcSel('[data-action="pc-output-toggle-device"][data-device="bt-wh"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return window.PM.outputSummary().unavailable === true && state.pc.player.playing === false;
    }, undefined, { timeout: 6000 });
    const down = await session.readState();
    assert.equal(down.pc.output.mode, "explicit");
    assert.equal(down.pc.output.endpointId, "bt-wh");
    assert.equal(down.pc.playing, false);
    assert.equal(down.pc.currentTrackId, playingBefore.pc.currentTrackId);
    assert.match(down.pc.outputSummary.title, /当前选择（不可用）/);
    const dialogText = await session.text(pcSel('#pc-modal-root [role="dialog"]'));
    assert.match(dialogText, /当前选择（不可用）/);
    await ctx.shot("unavailable");
    await choose(session, { mode: "follow" });
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.output.mode === "follow");
    const recovered = await session.readState();
    assert.equal(recovered.pc.outputSummary.unavailable, false);
    assert.equal(recovered.pc.playing, false, "不可用恢复后不应自动开始播放");
  }),

  testCase("pc1-output-fail-next", "PC1 输出设备：应用失败保留旧选择并显示内联错误", {
    requirements: ["PC1"],
  }, async (session, ctx) => {
    await openPcSettings(session);
    await openOutputDialog(session);
    await openDemoDetails(session, "#pc-modal-root");
    const before = await session.readState();
    await session.setChecked(pcSel("#pc-output-fail-next"), true);
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.outputDialog.failNext === true);
    await choose(session, { mode: "explicit", device: "hdmi-lg" });
    await session.waitForFunction(() => !!window.PM_ACTIONS.state.pc.outputDialog.error, undefined, { timeout: 6000 });
    const failed = await session.readState();
    assert.equal(failed.pc.output.mode, before.pc.output.mode, "应用失败应保持原输出选择");
    assert.equal(failed.pc.output.endpointId, before.pc.output.endpointId);
    assert.match(failed.pc.outputError, /无法切换到|失败/);
    const dialogText = await session.text(pcSel('#pc-modal-root [role="dialog"]'));
    assert.match(dialogText, /无法切换到|失败/);
    ctx.check("应用失败错误", failed.pc.outputError);
    await openOutputDialog(session);
    await openDemoDetails(session, "#pc-modal-root");
    await session.setChecked(pcSel("#pc-output-fail-next"), false);
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.outputDialog.failNext === false);
    await choose(session, { mode: "explicit", device: "hdmi-lg" });
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.output.endpointId === "hdmi-lg");
    const ok = await session.readState();
    assert.equal(ok.pc.outputError, null);
  }),

  testCase("pc1-output-independent", "PC1 输出设备与 EQ 解耦，App 不出现设备入口", {
    requirements: ["PC1"],
  }, async (session, ctx) => {
    await openPcSettings(session);
    await choose(session, { mode: "explicit", device: "hdmi-lg" });
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.output.endpointId === "hdmi-lg");
    if ((await session.readState()).pc.modal) await session.press("Escape");
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === null);
    await session.click(pcSel('[data-action="pc-open-eq"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === "eq");
    await session.click(pcSel('#pc-modal-root [data-action="eq-mode"][data-mode="pro"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.eq.mode === "pro");
    const state = await session.readState();
    assert.equal(state.pc.output.mode, "explicit");
    assert.equal(state.pc.output.endpointId, "hdmi-lg");
    await session.press("Escape");
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === null);
    await session.click('[data-proto-platform="app"]');
    assert.equal(await session.count(appSel('[data-action="pc-open-output"]')), 0, "App 不应出现输出设备选择入口");
    ctx.check("EQ 后输出保持", { mode: state.pc.output.mode, endpointId: state.pc.output.endpointId });
  }),
];
