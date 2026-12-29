// 断言、错误汇总与步骤记录器。所有 expect* 同时接受 PrototypeSession 或 Playwright Page。
import assert from "node:assert/strict";
import { accessibleName, locatorFor } from "./proto.mjs";

const toPage = (subject) => (subject && subject.page ? subject.page : subject);
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function describe(target) {
  if (typeof target === "string") return target;
  try { return JSON.stringify(target); } catch { return String(target); }
}
function firstLine(error) {
  const text = error && error.message ? error.message : String(error);
  return text.split("\n")[0];
}

/** 断言元素可见；默认等待 5s。 */
export async function expectVisible(subject, target, message, { timeout = 5000 } = {}) {
  const page = toPage(subject);
  const locator = locatorFor(page, target);
  try {
    await locator.waitFor({ state: "visible", timeout });
  } catch (error) {
    assert.fail((message || "元素应可见") + "：" + describe(target) + " 未在 " + timeout + "ms 内可见（" + firstLine(error) + "）");
  }
  return true;
}

/** 断言元素已挂载（可以是隐藏的，例如未激活端的预渲染容器）。 */
export async function expectAttached(subject, target, message, { timeout = 5000 } = {}) {
  const page = toPage(subject);
  const locator = locatorFor(page, target);
  try {
    await locator.waitFor({ state: "attached", timeout });
  } catch (error) {
    assert.fail((message || "元素应挂载") + "：" + describe(target) + " 未在 " + timeout + "ms 内挂载（" + firstLine(error) + "）");
  }
  return true;
}

/** 断言元素隐藏或已从 DOM 移除。 */
export async function expectHidden(subject, target, message, { timeout = 5000 } = {}) {
  const page = toPage(subject);
  const locator = locatorFor(page, target);
  try {
    await locator.waitFor({ state: "hidden", timeout });
  } catch (error) {
    assert.fail((message || "元素应隐藏") + "：" + describe(target) + " 在 " + timeout + "ms 内仍可见（" + firstLine(error) + "）");
  }
  return true;
}

/** 断言元素文本；空白会被折叠为单个空格。exact 默认 true。 */
export async function expectText(subject, target, expected, { exact = true, timeout = 5000, message } = {}) {
  const page = toPage(subject);
  const locator = locatorFor(page, target);
  await locator.waitFor({ state: "visible", timeout });
  const normalize = (value) => String(value).replace(/\s+/g, " ").trim();
  const actual = normalize(await locator.innerText());
  const wanted = normalize(expected);
  if (exact) {
    assert.equal(actual, wanted, message || "文本不符：" + describe(target) + " 期望「" + wanted + "」，实际「" + actual + "」");
  } else {
    assert.ok(actual.includes(wanted), message || "文本应包含「" + wanted + "」：" + describe(target) + " 实际「" + actual + "」");
  }
  return actual;
}

/** 断言属性值。 */
export async function expectAttribute(subject, target, name, expected, { timeout = 5000, message } = {}) {
  const page = toPage(subject);
  const locator = locatorFor(page, target);
  await locator.waitFor({ state: "attached", timeout });
  const actual = await locator.getAttribute(name);
  assert.equal(actual, String(expected), message || "属性 " + name + " 不符：" + describe(target) + " 期望「" + expected + "」，实际「" + actual + "」");
  return actual;
}

/** 断言匹配元素数量。 */
export async function expectCount(subject, target, expected, { message } = {}) {
  const page = toPage(subject);
  const actual = await locatorFor(page, target, { first: false }).count();
  assert.equal(actual, expected, message || "元素数量不符：" + describe(target) + " 期望 " + expected + "，实际 " + actual);
  return actual;
}

/** 断言浏览器计算出的可访问名称；exact 默认 true。 */
export async function expectAccessibleName(subject, target, expected, { exact = true, timeout = 5000, message } = {}) {
  const page = toPage(subject);
  const locator = locatorFor(page, target);
  await locator.waitFor({ state: "attached", timeout });
  const actual = subject && typeof subject.accessibleName === "function"
    ? await subject.accessibleName(target)
    : await accessibleName(page, target);
  if (exact) {
    assert.equal(actual, expected, message || "可访问名称不符：" + describe(target) + " 期望「" + expected + "」，实际「" + actual + "」");
  } else {
    assert.ok(actual.includes(expected), message || "可访问名称应包含「" + expected + "」：" + describe(target) + " 实际「" + actual + "」");
  }
  return actual;
}

/** 汇总 console error、pageerror 与资源加载失败。 */
export function collectErrors(diagnostics) {
  const d = diagnostics && diagnostics.diagnostics ? diagnostics.diagnostics : diagnostics;
  return [
    ...d.consoleErrors.map((item) => ({ kind: "console.error", text: item.text })),
    ...d.pageErrors.map((item) => ({ kind: "pageerror", text: item.message })),
    ...d.requestFailures.map((item) => ({ kind: "requestfailed", text: item.method + " " + item.url + " (" + item.errorText + ")" })),
    ...d.dialogs.map((item) => ({ kind: "dialog", text: item.type + ": " + item.message })),
  ];
}

/** 断言页面没有未允许的错误；allow 可传字符串（子串匹配）或 RegExp。返回收集到的全部错误。 */
export function expectNoErrors(session, { allow = [], message } = {}) {
  const diagnostics = session && session.diagnostics ? session.diagnostics : session;
  if (!diagnostics) throw new TypeError("expectNoErrors: 需要 PrototypeSession 或 diagnostics 对象");
  const all = collectErrors(diagnostics);
  const allowed = (text) => allow.some((rule) => (rule instanceof RegExp ? rule.test(text) : String(text).includes(rule)));
  const unexpected = all.filter((item) => !allowed(item.text));
  if (unexpected.length) {
    assert.fail((message || "页面产生未允许的错误") + "（" + unexpected.length + " 条）：\n" +
      unexpected.map((item, index) => (index + 1) + ". [" + item.kind + "] " + item.text).join("\n"));
  }
  return all;
}

/** 简单步骤记录器：输出 ✓/✗、记录耗时与证据，最后生成可写入 JSON 的报告。 */
export function createReporter({ title = "PRD 原型自动化", log = console.log } = {}) {
  const startedAt = new Date();
  const steps = [];
  const checks = [];
  let failure = null;
  const indent = (text, size = 4) => String(text).split("\n").map((line) => " ".repeat(size) + line).join("\n");
  function section(name) { log("\n▶ " + name); }
  function check(name, value) {
    checks.push({ name, value });
    const rendered = typeof value === "string" ? value : JSON.stringify(value);
    log("    · " + name + ": " + rendered);
    return value;
  }
  async function step(name, fn) {
    const start = performance.now();
    try {
      const value = await fn();
      const durationMs = Math.round(performance.now() - start);
      steps.push({ name, status: "passed", durationMs });
      log("  ✓ " + name + " (" + durationMs + "ms)");
      return value;
    } catch (error) {
      const durationMs = Math.round(performance.now() - start);
      steps.push({ name, status: "failed", durationMs, error: error.message });
      failure = error;
      log("  ✗ " + name + " (" + durationMs + "ms)");
      log(indent(error.message));
      throw error;
    }
  }
  function fail(error) { if (!failure) failure = error; }
  function finish(extra = {}) {
    const finishedAt = new Date();
    return {
      title,
      status: failure ? "failed" : "passed",
      startedAt: startedAt.toISOString(),
      finishedAt: finishedAt.toISOString(),
      durationMs: finishedAt.getTime() - startedAt.getTime(),
      steps,
      checks,
      ...extra,
      ...(failure ? { error: { message: failure.message, stack: failure.stack } } : {}),
    };
  }
  return { section, check, step, fail, finish, get failure() { return failure; } };
}

export { sleep };
