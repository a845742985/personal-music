// App1 关于、更新与声明（与 PC 共享文案与状态；入口在设置内）。
import assert from "node:assert/strict";
import { testCase } from "../../lib/testkit.mjs";
import { dismissUpdateNotice } from "../../lib/index.mjs";
import { appSel, openAppSettings, openAppAbout, openDemoDetails } from "./shared.mjs";

const DOCS = ["learning", "disclaimer", "privacy", "licenses"];
const UPDATE_SCENARIOS = [
  ["found", "found"],
  ["latest", "up_to_date"],
  ["newer", "current_newer"],
  ["no_release", "no_release"],
  ["no_asset", "no_asset"],
  ["failed", "failed"],
  ["rate_limited", "rate_limited"],
];

export default [
  testCase("app1-about-docs", "App1 关于：四条声明全屏子页可打开与返回，关闭后回焦", {
    requirements: ["App1"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    await openAppAbout(session);
    for (const doc of DOCS) {
      await session.click(appSel('[data-action="about-open-doc"][data-doc="' + doc + '"]'));
      await session.waitForFunction((value) => {
        const state = window.PM_ACTIONS.state;
        return state.app.modal === "about-doc" && state.app.aboutDoc === value;
      }, doc);
      const expected = await session.evaluate((value) => window.PM.aboutDocs[value], doc);
      const overlay = session.locator(appSel('.app-overlay[role="dialog"]')).first();
      await overlay.waitFor({ state: "visible" });
      const text = await overlay.innerText();
      assert.ok(text.includes(expected.title), "声明子页应显示标题「" + expected.title + "」");
      assert.ok(expected.sections.some((section) => text.includes(section.heading)), "声明子页应显示小节内容");
      assert.equal(await session.count(appSel(".app-overlay")), 1, "同一时刻只应有一个 .app-overlay");
      await session.click(appSel('.app-overlay [data-action="app-close-modal"]'));
      await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal === null);
      const activeDoc = await session.evaluate(() => document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.doc || null : null);
      assert.equal(activeDoc, doc, "关闭声明子页后焦点应回到触发行");
    }
    ctx.check("声明子页", DOCS.join(", "));
  }),

  testCase("app1-about-version", "App1 关于：版本 0.2（构建…·Android）、原型阶段说明、无虚假开源/发布承诺", {
    requirements: ["App1"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    await openAppAbout(session);
    const text = await session.text(appSel(".app-scroll"));
    assert.match(text, /0\.2/, "关于卡应显示版本 0.2");
    assert.match(text, /构建/, "关于卡应显示构建号");
    assert.match(text, /Android/, "App 关于卡应显示平台 Android");
    assert.match(text, /开发构建/);
    assert.match(text, /原型演示/);
    assert.match(text, /非正式安装包/);
    assert.match(text, /尚无 LICENSE|没有 Release|不宣称已开源或已发布/, "应显示许可/发布门禁说明");
    for (const title of ["学习声明", "免责声明", "隐私说明", "许可"]) {
      assert.ok(text.includes(title), "关于页应有声明入口：" + title);
    }
    const repo = session.locator(appSel("a.app-repo-link")).first();
    await repo.waitFor({ state: "attached" });
    assert.equal(await repo.getAttribute("target"), "_blank");
    assert.match((await repo.getAttribute("rel")) || "", /noopener/);
    ctx.check("App 关于", "版本/构建/Android/开发构建/原型演示/非正式安装包");
  }),

  testCase("app1-update-scenarios", "App1 检查更新：7 个演示场景逐一切换并显示对应状态", {
    requirements: ["App1"], open: { platform: "app", theme: "dark" },
    note: "每个场景重新加载原型，避免手动检查冷却影响下一次检查。",
  }, async (session, ctx) => {
    const seen = [];
    for (const [scenario, expected] of UPDATE_SCENARIOS) {
      await session.open({ platform: "app", theme: "dark" });
      const dismissed = await dismissUpdateNotice(session);
      assert.equal(dismissed.dismissed, true);
      await session.click(appSel('[data-action="app-tab"][data-tab="settings"]'));
      await openDemoDetails(session, "#app-screen");
      await session.select(appSel("#app-update-scenario"), scenario);
      await session.waitForFunction((value) => window.PM_ACTIONS.state.update.demoScenario === value, scenario);
      const before = await session.readState();
      assert.equal(before.update.status, "not_checked");
      await session.click(appSel('[data-action="update-check"]'));
      await session.waitForFunction((value) => window.PM_ACTIONS.state.update.status === value, expected, { timeout: 9000 });
      const state = await session.readState();
      assert.equal(state.update.status, expected, "场景 " + scenario + " 应得到状态 " + expected);
      assert.ok(state.update.lastCheckedAt, "检查后应记录 lastCheckedAt");
      const info = await session.evaluate(() => window.PM.updateStatusText());
      const cardText = await session.text(appSel("#app-update-status"));
      assert.ok(cardText.includes(info.label), "App 更新卡状态区应显示「" + info.label + "」");
      seen.push({ scenario, expected, status: state.update.status, label: info.label });
    }
    ctx.check("App 更新状态机", seen);
  }),

  testCase("app1-update-auto", "App1 检查更新：自动检查开关 role=switch 可切换", {
    requirements: ["App1"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    await openAppSettings(session);
    await openAppAbout(session);
    const toggle = session.locator(appSel('[data-action="update-toggle-auto"]')).first();
    await toggle.waitFor({ state: "visible" });
    assert.equal(await toggle.getAttribute("role"), "switch");
    assert.equal(await toggle.getAttribute("aria-checked"), "true");
    assert.equal((await session.readState()).update.autoCheckEnabled, true);
    await toggle.click();
    await session.waitForFunction(() => window.PM_ACTIONS.state.update.autoCheckEnabled === false);
    assert.equal(await toggle.getAttribute("aria-checked"), "false");
    await toggle.click();
    await session.waitForFunction(() => window.PM_ACTIONS.state.update.autoCheckEnabled === true);
    assert.equal(await toggle.getAttribute("aria-checked"), "true");
    ctx.check("自动检查开关", { initial: true, afterFirstClick: false, afterSecondClick: true });
  }),
];
