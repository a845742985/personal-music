// 轻量串行测试运行器：一个浏览器会话内逐条执行用例，每条 open() 重置原型内存状态。
// 报告 JSON 含逐条状态、耗时、要求标签、断言证据、截图与错误诊断，供验收留档。
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import process from "node:process";
import { QA_DIR, launchPrototype, expectNoErrors, dismissUpdateNotice } from "./index.mjs";

/**
 * 定义一条测试用例。
 * testCase(id, title, run) 或 testCase(id, title, options, run)
 * options:
 *   requirements: ["PC1", ...]  需求标签（用于 15 项覆盖矩阵）
 *   open: { platform, theme, query }  用例开始时的入口（默认 { platform: "pc", theme: "dark" }）
 *   keepNotice: true            不自动关闭首次更新说明（用于测试说明层本身）
 *   skip: true | "原因"          暂不执行
 *   allowErrors: [...]          传给 expectNoErrors 的允许名单
 *   note: "..."                 补充说明（写入报告）
 */
export function testCase(id, title, options, run) {
  if (typeof options === "function") { run = options; options = {}; }
  if (!id || !title || typeof run !== "function") throw new TypeError("testCase(id, title, options?, run) 参数不完整");
  return { id, title, requirements: [], ...(options || {}), run };
}

function emptyStats() { return { total: 0, passed: 0, failed: 0, skipped: 0 }; }

export async function runCases({
  suite = "personal-music 验收",
  cases,
  headless = true,
  filter = null,
  screenshotDir,
  reportPath,
  noticeTimeout = 2500,
  log = console.log,
  errorLog = console.error,
} = {}) {
  if (!Array.isArray(cases)) throw new TypeError("runCases: cases 必须为数组");
  if (!screenshotDir || !reportPath) throw new TypeError("runCases: 需要 screenshotDir 与 reportPath");
  mkdirSync(screenshotDir, { recursive: true });
  mkdirSync(path.dirname(reportPath), { recursive: true });
  const startedAt = new Date();
  const byRequirement = {};
  const results = [];
  const app = await launchPrototype({ headless, screenshotDir });
  let playwrightVersion = null;
  try { playwrightVersion = JSON.parse(readFileSync(path.join(QA_DIR, "node_modules", "playwright-core", "package.json"), "utf8")).version; } catch { /* 忽略 */ }
  const environment = {
    edgeExecutable: app.executablePath,
    edgeVersion: app.browser.version(),
    playwrightCore: playwrightVersion,
    node: process.version,
    os: process.platform,
    headless,
    viewport: "1440x900",
  };
  log("▶ " + suite);
  log("  Edge " + environment.edgeVersion + " · playwright-core " + environment.playwrightCore + " · Node " + environment.node + " · " + (headless ? "headless" : "headed"));
  for (const item of cases) {
    for (const req of item.requirements || []) {
      if (!byRequirement[req]) byRequirement[req] = emptyStats();
      byRequirement[req].total += 1;
    }
    const addReq = (field) => { for (const req of item.requirements || []) byRequirement[req][field] += 1; };
    if (filter && !filter(item)) {
      results.push({ id: item.id, title: item.title, requirements: item.requirements || [], status: "skipped", reason: "filtered" });
      addReq("skipped");
      continue;
    }
    if (item.skip) {
      results.push({ id: item.id, title: item.title, requirements: item.requirements || [], status: "skipped", reason: typeof item.skip === "string" ? item.skip : "temporarily skipped" });
      addReq("skipped");
      log("  - " + item.id + " — " + item.title + "（跳过：" + (typeof item.skip === "string" ? item.skip : "暂不执行") + "）");
      continue;
    }
    app.resetDiagnostics();
    const start = Date.now();
    const checks = [];
    const shots = [];
    const ctx = {
      shot: async (name, options = {}) => {
        const file = await app.screenshot(item.id + "--" + name, { dir: screenshotDir, ...options });
        shots.push(path.relative(QA_DIR, file).split(path.sep).join("/"));
        return file;
      },
      check: (name, value) => { checks.push({ name, value }); return value; },
      log: (message) => log("      " + message),
    };
    try {
      const openOptions = { platform: "pc", theme: "dark", ...(item.open || {}) };
      await app.open(openOptions);
      if (!item.keepNotice) {
        const noticeOpen = await app.evaluate(() => !!(window.PM_ACTIONS && window.PM_ACTIONS.state && window.PM_ACTIONS.state.update && window.PM_ACTIONS.state.update.noticeOpen));
        if (noticeOpen || (await app.isVisible("#update-notice-root"))) {
          const dismissed = await dismissUpdateNotice(app, { timeout: noticeTimeout });
          if (!dismissed.dismissed) {
            throw new Error("首次更新说明层未能自动关闭：" + JSON.stringify(dismissed));
          }
        }
      }
      await item.run(app, ctx);
      if (!item.allowErrors) expectNoErrors(app);
      const durationMs = Date.now() - start;
      results.push({
        id: item.id, title: item.title, requirements: item.requirements || [], status: "passed", durationMs,
        checks, screenshots: shots, diagnostics: app.diagnosticsSummary,
        ...(item.note ? { note: item.note } : {}),
      });
      addReq("passed");
      log("  ✓ " + item.id + " — " + item.title + " (" + durationMs + "ms)");
    } catch (error) {
      const durationMs = Date.now() - start;
      try {
        const file = await app.screenshot(item.id + "--FAILED", { dir: screenshotDir });
        shots.push(path.relative(QA_DIR, file).split(path.sep).join("/"));
      } catch { /* 页面可能已崩溃 */ }
      results.push({
        id: item.id, title: item.title, requirements: item.requirements || [], status: "failed", durationMs,
        error: { message: error.message, stack: error.stack },
        checks, screenshots: shots, diagnostics: app.diagnosticsSummary,
        consoleErrors: app.diagnostics.consoleErrors,
        pageErrors: app.diagnostics.pageErrors,
        requestFailures: app.diagnostics.requestFailures,
        dialogs: app.diagnostics.dialogs,
      });
      addReq("failed");
      errorLog("  ✗ " + item.id + " — " + item.title + " (" + durationMs + "ms)");
      errorLog(String(error.message).split("\n").map((line) => "      " + line).join("\n"));
    }
  }
  await app.close();
  const finishedAt = new Date();
  const summary = { total: results.length, passed: 0, failed: 0, skipped: 0, byRequirement };
  for (const result of results) {
    if (result.status === "passed") summary.passed += 1;
    else if (result.status === "failed") summary.failed += 1;
    else summary.skipped += 1;
  }
  const report = {
    suite,
    status: summary.failed > 0 ? "failed" : "passed",
    startedAt: startedAt.toISOString(),
    finishedAt: finishedAt.toISOString(),
    durationMs: finishedAt.getTime() - startedAt.getTime(),
    environment,
    summary,
    results,
  };
  writeFileSync(reportPath, JSON.stringify(report, null, 2) + "\n", "utf8");
  log("");
  if (summary.failed === 0) {
    log("✅ " + suite + "：" + summary.passed + " 通过 / " + summary.failed + " 失败 / " + summary.skipped + " 跳过，用时 " + report.durationMs + "ms");
  } else {
    log("❌ " + suite + "：" + summary.passed + " 通过 / " + summary.failed + " 失败 / " + summary.skipped + " 跳过，用时 " + report.durationMs + "ms");
    for (const result of results.filter((r) => r.status === "failed")) log("   - 失败：" + result.id + " — " + result.title);
  }
  log("报告：" + path.relative(process.cwd(), reportPath));
  return report;
}
