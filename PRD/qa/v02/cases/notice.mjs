// 首次启动更新说明、旧隐私文案清理与原型诚实性（PC2 / App1 共用）。
import assert from "node:assert/strict";
import { testCase } from "../../lib/testkit.mjs";
import { expectVisible, expectAttribute } from "../../lib/index.mjs";
import { pcSel, appSel } from "./shared.mjs";

export default [
  testCase("notice-first-run", "首次启动更新说明：可见、默认开启、完成后主界面可操作", {
    requirements: ["PC2", "App1"], keepNotice: true,
    note: "验证 #update-notice-root 首次说明层；runner 不自动关闭，由用例调用 dismissUpdateNotice。",
  }, async (session, ctx) => {
    await expectVisible(session, "#update-notice", "首次启动应出现更新说明层");
    const text = await session.text("#update-notice");
    assert.match(text, /自动检查更新/);
    assert.match(text, /GitHub/);
    assert.match(text, /24 小时|每天/);
    const state = await session.readState();
    assert.equal(state.update.noticeOpen, true);
    const result = await session.dismissUpdateNotice();
    assert.equal(result.shown, true);
    assert.equal(result.dismissed, true);
    ctx.check("首次说明关闭结果", result);
    const after = await session.readState();
    assert.equal(after.update.noticeOpen, false);
    assert.equal(after.update.autoCheckEnabled, true);
    await session.click('[data-proto-platform="app"]');
    await expectAttribute(session, "body", "data-platform", "app");
    await ctx.shot("after-notice");
  }),

  testCase("notice-esc-skips-auto", "首次启动更新说明：Esc 等同暂不开启", {
    requirements: ["PC2", "App1"], keepNotice: true,
  }, async (session, ctx) => {
    await expectVisible(session, "#update-notice");
    await session.press("Escape");
    await session.waitForFunction(() => {
      const update = window.PM_ACTIONS.state.update;
      return update.noticeOpen === false && update.autoCheckEnabled === false;
    }, undefined, { timeout: 3000 });
    const state = await session.readState();
    assert.equal(state.update.noticeOpen, false);
    assert.equal(state.update.autoCheckEnabled, false);
    ctx.check("update", state.update);
  }),

  testCase("notice-replay-on-reload", "刷新后更新说明重新出现（原型内存状态）", {
    requirements: ["PC2", "App1"], keepNotice: true,
  }, async (session, ctx) => {
    const first = await session.dismissUpdateNotice();
    assert.equal(first.dismissed, true);
    await session.open({ platform: "app", theme: "dark" });
    await expectVisible(session, "#update-notice");
    const state = await session.readState();
    assert.equal(state.update.noticeOpen, true);
  }),

  testCase("copy-privacy-honesty", "隐私/诚实性文案：旧句移除、版本标识、演示徽标常驻", {
    requirements: ["PC2", "App1"],
  }, async (session, ctx) => {
    const pcText = await session.text(pcSel(".pc-content"));
    assert.ok(!/数据不经过云端|留在你的设备|不经过云端/.test(pcText), "PC 界面不应再出现旧隐私文案");
    const protoText = await session.text(".proto-bar");
    assert.match(protoText, /v0\.2/);
    assert.match(protoText, /演示/);
    assert.equal(await session.locator(".proto-demo-badge").first().isVisible(), true);
    await session.click('[data-proto-platform="app"]');
    await expectAttribute(session, "body", "data-platform", "app");
    const appHome = await session.text(appSel(".app-scroll"));
    assert.ok(!/数据不经过云端|留在你的设备/.test(appHome), "App 界面不应再出现旧隐私文案");
    assert.equal(await session.locator(".proto-demo-badge").first().isVisible(), true);
    await session.click(appSel('[data-action="app-tab"][data-tab="settings"]'));
    const appSettings = await session.text(appSel(".app-scroll"));
    assert.ok(!/数据不经过云端|留在你的设备/.test(appSettings), "App 设置不应再出现旧隐私文案");
    ctx.check("文案检查", "旧隐私句在 PC/App 渲染文本中为 0；版本 v0.2 与演示徽标可见");
  }),
];
