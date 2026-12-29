// PC2 关于、检查更新与四条声明子页。
import assert from "node:assert/strict";
import { testCase } from "../../lib/testkit.mjs";
import { dismissUpdateNotice } from "../../lib/index.mjs";
import { pcSel, openPcAbout, openDemoDetails } from "./shared.mjs";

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
  testCase("pc2-about-docs", "PC2 关于：四条声明子页可打开、内容内置、Esc 返回并回焦", {
    requirements: ["PC2"],
  }, async (session, ctx) => {
    await openPcAbout(session);
    for (const doc of DOCS) {
      await session.click(pcSel('[data-action="about-open-doc"][data-doc="' + doc + '"]'));
      await session.waitForFunction((value) => {
        const state = window.PM_ACTIONS.state;
        return state.pc.modal === "about-doc" && state.pc.aboutDoc === value;
      }, doc);
      const expected = await session.evaluate((value) => window.PM.aboutDocs[value], doc);
      const dialog = session.locator(pcSel('#pc-modal-root [role="dialog"]')).first();
      await dialog.waitFor({ state: "visible" });
      const text = await dialog.innerText();
      assert.ok(text.includes(expected.title), "声明子页应显示标题「" + expected.title + "」，实际未包含");
      assert.ok(expected.sections.some((section) => text.includes(section.heading)), "声明子页应显示小节「" + expected.sections[0].heading + "」");
      await session.press("Escape");
      await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === null);
      const activeDoc = await session.evaluate(() => document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.doc || null : null);
      assert.equal(activeDoc, doc, "关闭声明子页后焦点应回到触发行");
    }
    ctx.check("声明子页", DOCS.join(", "));
    await ctx.shot("about-pc");
  }),

  testCase("pc2-about-version", "PC2 关于：版本 0.2（开发构建）、原型阶段说明、无虚假开源/许可承诺", {
    requirements: ["PC2"],
  }, async (session, ctx) => {
    await openPcAbout(session);
    const text = await session.text(pcSel(".pc-content"));
    assert.match(text, /版本 v0\.2/, "应用卡应显示版本 v0.2");
    assert.match(text, /构建 \d{8}/, "应用卡应显示构建号");
    assert.match(text, /不是可下载的正式版本/, "应常驻原型阶段说明（不是可下载的正式版本）");
    assert.match(text, /不代表已开源或已发布/, "应明确声明原型不代表已开源或已发布");
    assert.ok(!/已正式发布|最新正式版|采用 MIT|Apache-2\.0/.test(text), "关于页不得作出正式发布/许可承诺");
    for (const title of ["学习声明", "免责声明", "隐私说明", "许可"]) {
      assert.ok(text.includes(title), "关于页应有声明入口：" + title);
    }
    const repo = session.locator(pcSel('a[href*="github.com"]')).first();
    if (await repo.count()) {
      assert.equal(await repo.getAttribute("target"), "_blank");
      assert.match((await repo.getAttribute("rel")) || "", /noopener/);
    }
    ctx.check("版本与声明入口", "版本 0.2（开发构建） / 四类声明");
  }),

  testCase("pc2-update-scenarios", "PC2 检查更新：7 个演示场景逐一切换并显示对应状态", {
    requirements: ["PC2"],
    note: "每个场景重新加载原型，避免手动检查冷却影响下一次检查；自动检查计时不等待。",
  }, async (session, ctx) => {
    const seen = [];
    for (const [scenario, expected] of UPDATE_SCENARIOS) {
      await session.open({ platform: "pc", theme: "dark" });
      const dismissed = await dismissUpdateNotice(session);
      assert.equal(dismissed.dismissed, true, "首次更新说明应自动关闭");
      await openPcAbout(session);
      await openDemoDetails(session, "#pc-app");
      await session.select(pcSel("#pc-update-scenario"), scenario);
      await session.waitForFunction((value) => window.PM_ACTIONS.state.update.demoScenario === value, scenario);
      const before = await session.readState();
      assert.equal(before.update.status, "not_checked", "全新加载后更新状态应为尚未检查");
      await session.click(pcSel('[data-action="update-check"]'));
      await session.waitForFunction((value) => window.PM_ACTIONS.state.update.status === value, expected, { timeout: 9000 });
      const state = await session.readState();
      assert.equal(state.update.status, expected, "场景 " + scenario + " 应得到状态 " + expected);
      assert.ok(state.update.lastCheckedAt, "检查后应记录 lastCheckedAt");
      const info = await session.evaluate(() => window.PM.updateStatusText());
      const aboutText = await session.text(pcSel(".pc-content"));
      assert.ok(aboutText.includes(info.label), "更新卡应显示「" + info.label + "」（场景 " + scenario + "）");
      seen.push({ scenario, expected, status: state.update.status, label: info.label });
    }
    ctx.check("更新状态机", seen);
  }),

  testCase("pc2-update-auto", "PC2 检查更新：自动检查开关 role=switch 并可切换", {
    requirements: ["PC2"],
  }, async (session, ctx) => {
    await openPcAbout(session);
    await openDemoDetails(session, "#pc-app");
    const toggle = session.locator(pcSel('[data-action="update-toggle-auto"]')).first();
    await toggle.waitFor({ state: "visible" });
    const before = await session.readState();
    assert.equal(before.update.autoCheckEnabled, true);
    assert.equal(await toggle.isChecked(), true, "自动检查复选框默认勾选");
    await toggle.click();
    await session.waitForFunction(() => window.PM_ACTIONS.state.update.autoCheckEnabled === false);
    assert.equal(await toggle.isChecked(), false);
    await toggle.click();
    await session.waitForFunction(() => window.PM_ACTIONS.state.update.autoCheckEnabled === true);
    assert.equal(await toggle.isChecked(), true);
    ctx.check("自动检查开关", { initial: true, afterFirstClick: false, afterSecondClick: true });
  }),
];
