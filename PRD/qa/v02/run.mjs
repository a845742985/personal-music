#!/usr/bin/env node
// v0.2 验收测试入口。用法：
//   node v02/run.mjs [--headed] [--req=PC1,App3] [--grep=关键字] [--list]
import path from "node:path";
import process from "node:process";
import { QA_DIR } from "../lib/index.mjs";
import { runCases } from "../lib/testkit.mjs";
import cases from "./cases/index.mjs";

const args = process.argv.slice(2);
function argValue(name) {
  const prefix = "--" + name + "=";
  const hit = args.find((arg) => arg.startsWith(prefix));
  return hit ? hit.slice(prefix.length) : null;
}
const headed = args.includes("--headed");
const listOnly = args.includes("--list");
const grep = argValue("grep");
const reqArg = argValue("req");
const reqs = reqArg ? reqArg.split(",").map((item) => item.trim().toUpperCase()).filter(Boolean) : null;

function matches(item) {
  if (reqs && !(item.requirements || []).some((req) => reqs.includes(String(req).toUpperCase()))) return false;
  if (grep && !(item.id + " " + item.title).toLowerCase().includes(grep.toLowerCase())) return false;
  return true;
}

if (listOnly) {
  for (const item of cases) {
    console.log(item.id + "\t[" + (item.requirements || []).join(",") + "]\t" + (item.skip ? "[skip] " : "") + item.title);
  }
  console.log("\n共 " + cases.length + " 条用例；已跳过 " + cases.filter((item) => item.skip).length + " 条");
  process.exit(0);
}

const selected = cases.filter(matches);
if (!selected.length) {
  console.error("没有匹配的用例：" + JSON.stringify({ req: reqs, grep }));
  process.exit(2);
}
const report = await runCases({
  suite: "personal-music 原型 v0.2 验收",
  cases: selected,
  headless: !headed,
  screenshotDir: path.join(QA_DIR, "v02", "screenshots"),
  reportPath: path.join(QA_DIR, "v02", "report.json"),
});
process.exitCode = report.status === "passed" ? 0 : 1;
