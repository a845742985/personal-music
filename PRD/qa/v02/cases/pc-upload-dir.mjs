// PC9 上传音乐保存目录：弹层、校验、确认、警告与演示失败。
import assert from "node:assert/strict";
import { testCase } from "../../lib/testkit.mjs";
import { expectVisible } from "../../lib/index.mjs";
import { pcSel, appSel, openPcSettings, openDemoDetails, rawText } from "./shared.mjs";

const DIALOG = pcSel('#pc-modal-root [role="dialog"]');

async function openUploadDialog(session) {
  await openPcSettings(session);
  await session.click(pcSel('[data-action="pc-open-upload-dir"]'));
  await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === "upload-dir");
  await expectVisible(session, DIALOG, "更改上传保存目录弹层应可见");
}

async function checkPath(session, value) {
  await session.fill(pcSel("#pc-upload-dir-input"), value);
  await session.click(pcSel('#pc-modal-root [data-action="pc-upload-dir-check"]'));
  await session.waitForFunction(() => {
    const draft = window.PM_ACTIONS.state.pc.uploadDirDraft;
    return !!(draft && draft.checked === true && draft.result);
  }, undefined, { timeout: 5000 });
  await session.wait(80);
  const state = await session.readState();
  return state.pc.uploadDirDraft;
}

async function confirmDisabled(session) {
  const button = session.locator(pcSel('#pc-modal-root [data-action="pc-upload-dir-confirm"]')).first();
  return (await button.isDisabled()) || (await button.getAttribute("aria-disabled")) === "true";
}

export default [
  testCase("pc9-upload-dir-open", "PC9 上传目录：设置行与弹层展示默认目录，取消不改设置", {
    requirements: ["PC9"],
  }, async (session, ctx) => {
    await openPcSettings(session);
    const settingsText = await session.text(pcSel(".pc-content"));
    assert.match(settingsText, /上传音乐保存目录/);
    assert.ok(settingsText.includes("D:\\Music\\Uploads"), "设置行应显示默认目录 D:\\Music\\Uploads");
    await openUploadDialog(session);
    assert.equal(await session.locator(pcSel("#pc-upload-dir-input")).inputValue(), "D:\\Music\\Uploads");
    const text = await rawText(session, "#pc-modal-root");
    assert.match(text, /上传|保存目录/);
    await session.press("Escape");
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === null);
    const state = await session.readState();
    assert.equal(state.pc.uploadDir, "D:\\Music\\Uploads", "取消不应改变上传目录");
    assert.deepEqual(state.pc.extraLibraryRoots, []);
    await ctx.shot("upload-dir-dialog");
  }),

  testCase("pc9-upload-dir-validation", "PC9 上传目录：非法/盘根/受保护路径拒绝，合法新目录与库内目录通过，演示失败与警告可见", {
    requirements: ["PC9"],
  }, async (session, ctx) => {
    await openUploadDialog(session);
    const invalid = [
      ["", /请输入保存目录/],
      ["D:\\", /磁盘根|根目录/],
      ["C:\\Windows\\System32", /系统|受保护/],
      ["D:\\Music\\..\\Windows", /不能包含|\.\./],
      ["relative\\dir", /完整路径/],
      ["D:\\Music\\bad<name", /不允许的字符|非法/],
    ];
    for (const [value, pattern] of invalid) {
      const draft = await checkPath(session, value);
      assert.equal(draft.result.ok, false, "路径应为非法：" + JSON.stringify(value));
      assert.match(draft.result.message, pattern, "非法路径原因：" + value + " → " + draft.result.message);
      assert.equal(await confirmDisabled(session), true, "校验失败时 使用此目录 应禁用（" + value + "）");
    }
    // 媒体库根为 D:\\Music；使用其外的新目录才是 kind=new，根内目录复用现有根。
    const fresh = await checkPath(session, "D:\\QA Music\\Uploads");
    assert.equal(fresh.result.ok, true);
    assert.equal(fresh.result.kind, "new");
    assert.match(fresh.result.message, /加入媒体库/);
    assert.equal(await confirmDisabled(session), false, "合法新目录应允许确认");
    const inside = await checkPath(session, "D:\\Music\\Live");
    assert.equal(inside.result.ok, true);
    assert.equal(inside.result.kind, "inside");
    assert.match(inside.result.message, /复用|不重复扫描/);
    const cloud = await checkPath(session, "C:\\Users\\qa\\OneDrive\\Music\\Uploads");
    assert.equal(cloud.result.ok, true);
    assert.ok(cloud.result.warnings.some((warning) => /云同步|OneDrive/.test(warning)), "云同步目录应给出警告");
    const unc = await checkPath(session, "\\\\NAS\\Music\\Uploads");
    assert.equal(unc.result.ok, true);
    assert.ok(unc.result.warnings.some((warning) => /网络|UNC|可移动/.test(warning)), "UNC 应给出警告");
    // 演示“写入探测失败”
    await openDemoDetails(session, "#pc-modal-root");
    await session.setChecked(pcSel("#pc-upload-dir-fail-demo"), true);
    await session.waitForFunction(() => {
      const draft = window.PM_ACTIONS.state.pc.uploadDirDraft;
      return !!(draft && draft.failWriteDemo === true);
    });
    const failed = await checkPath(session, "D:\\QA Music\\Uploads Two");
    assert.equal(failed.result.ok, false, "演示写入失败时校验应失败");
    assert.match(failed.result.message, /不可写|写入/);
    assert.equal(await confirmDisabled(session), true);
    await session.setChecked(pcSel("#pc-upload-dir-fail-demo"), false);
    await checkPath(session, "D:\\QA Music\\Uploads");
    await ctx.shot("upload-dir-checked");
    ctx.check("校验", { invalid: invalid.length, fresh: fresh.result.kind, inside: inside.result.kind, warnings: cloud.result.warnings.length + unc.result.warnings.length });
  }),

  testCase("pc9-upload-dir-confirm", "PC9 上传目录：确认写回设置并加入媒体库根；库内目录复用根；打开文件夹仅演示提示", {
    requirements: ["PC9"],
  }, async (session, ctx) => {
    await openUploadDialog(session);
    const before = await session.readState();
    const freshPath = "D:\\QA Music\\Uploads";
    const fresh = await checkPath(session, freshPath);
    assert.equal(fresh.result.ok, true);
    const confirm = session.locator(pcSel('#pc-modal-root [data-action="pc-upload-dir-confirm"]')).first();
    assert.equal(await confirmDisabled(session), false);
    await confirm.click();
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === null, undefined, { timeout: 5000 });
    let state = await session.readState();
    assert.equal(state.pc.uploadDir, freshPath, "确认后 state.pc.uploadDir 应更新");
    assert.ok(state.pc.extraLibraryRoots.includes(freshPath), "新目录应加入 extraLibraryRoots（媒体库根）");
    const settingsText = await session.text(pcSel(".pc-content"));
    assert.ok(settingsText.includes(freshPath), "设置行应显示新目录");
    const toast = await session.toastText();
    assert.match(toast, /已更新上传.*保存目录/);
    // 库内目录：复用现有媒体库根，不新增根
    const rootsBefore = state.pc.extraLibraryRoots.length;
    await openUploadDialog(session);
    assert.equal(await session.locator(pcSel("#pc-upload-dir-input")).inputValue(), freshPath, "重新打开应回显已保存目录");
    const insidePath = "D:\\Music\\Live";
    const inside = await checkPath(session, insidePath);
    assert.equal(inside.result.ok, true);
    assert.equal(inside.result.kind, "inside");
    await session.click(pcSel('#pc-modal-root [data-action="pc-upload-dir-confirm"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === null, undefined, { timeout: 5000 });
    state = await session.readState();
    assert.equal(state.pc.uploadDir, insidePath);
    assert.equal(state.pc.extraLibraryRoots.length, rootsBefore, "库内目录应复用现有根，不新增重复根");
    assert.deepEqual(state.pc.extraLibraryRoots, before.pc.extraLibraryRoots.concat([freshPath]));
    // 打开文件夹：仅演示提示，不跳转
    const urlBefore = session.url;
    const folderBtn = session.locator(pcSel('[data-action="pc-open-upload-folder"]')).first();
    await folderBtn.waitFor({ state: "visible" });
    await folderBtn.click();
    await session.wait(150);
    assert.equal(session.url, urlBefore, "打开文件夹按钮不得发生页面跳转");
    const folderToast = await session.toastText();
    assert.match(folderToast, /演示/);
    ctx.check("确认目录", { uploadDir: state.pc.uploadDir, roots: state.pc.extraLibraryRoots });
    await ctx.shot("upload-dir-saved");
  }),

  testCase("pc9-upload-dir-old-tasks", "PC9 上传目录：在传任务保留旧目标目录，新任务使用新目录", {
    requirements: ["PC9"], open: { platform: "app", theme: "dark" },
    note: "通过 App 本机音乐上传队列创建任务；任务字段为 destinationDir；新目录用 E:\\MusicUploads\\QA。",
  }, async (session, ctx) => {
    const oldDir = "D:\\Music\\Uploads";
    const newDir = "E:\\MusicUploads\\QA";
    // 1. App 本机音乐授权，给 l1 创建上传任务（目标固定为旧目录）
    await session.click(appSel('.app-tabbar [data-action="app-tab"][data-tab="library"]'));
    await session.click(appSel('[data-action="app-source"][data-source="local"]'));
    const grant = session.locator(appSel('[data-action="app-grant-local"]'));
    if (await grant.count()) {
      await grant.first().click();
      await session.waitForFunction(() => window.PM_ACTIONS.state.app.localPermission === true);
    }
    const addL1 = session.locator(appSel('[data-action="app-add-upload"][data-track="l1"]')).first();
    await addL1.waitFor({ state: "visible" });
    await addL1.click();
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.uploads.length === 1);
    let state = await session.readState();
    assert.equal(state.app.uploads[0].destinationDir, oldDir, "首个上传任务应固定为旧上传目录");
    // 2. 切回 PC，把上传目录改成合法新目录
    await session.click('[data-proto-platform="pc"]');
    await session.waitForFunction(() => window.PM_ACTIONS.state.platform === "pc");
    await openUploadDialog(session);
    await session.fill(pcSel("#pc-upload-dir-input"), newDir);
    await session.click(pcSel('#pc-modal-root [data-action="pc-upload-dir-check"]'));
    await session.waitForFunction(() => {
      const draft = window.PM_ACTIONS.state.pc.uploadDirDraft;
      return !!(draft && draft.checked === true && draft.result);
    });
    state = await session.readState();
    assert.equal(state.pc.uploadDirDraft.result.ok, true, "新目录应通过校验");
    assert.equal(state.pc.uploadDirDraft.result.kind, "new");
    await session.click(pcSel('#pc-modal-root [data-action="pc-upload-dir-confirm"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === null);
    state = await session.readState();
    assert.equal(state.pc.uploadDir, newDir, "PC 上传目录应更新为新目录");
    assert.equal(state.app.uploads[0].destinationDir, oldDir, "更改目录不得改动在传任务的目标目录");
    // 3. 切回 App：旧任务仍指向旧目录；给 l2 新建任务使用新目录
    await session.click('[data-proto-platform="app"]');
    await session.waitForFunction(() => window.PM_ACTIONS.state.platform === "app");
    state = await session.readState();
    assert.equal(state.app.uploads.length, 1);
    assert.equal(state.app.uploads[0].destinationDir, oldDir, "切回 App 后旧任务目标目录应为旧目录");
    if (state.app.modal === "upload") {
      await session.click(appSel('.app-overlay [data-action="app-close-modal"]'));
      await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal === null);
      state = await session.readState();
    }
    assert.equal(state.app.tab, "library", "切回 App 后应仍在本机音乐列表");
    assert.equal(state.app.source, "local");
    const addL2 = session.locator(appSel('[data-action="app-add-upload"][data-track="l2"]')).first();
    await addL2.waitFor({ state: "visible" });
    await addL2.click();
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.uploads.length === 2);
    state = await session.readState();
    assert.equal(state.app.uploads[0].destinationDir, oldDir, "旧任务仍固定旧目录");
    assert.equal(state.app.uploads[1].destinationDir, newDir, "新任务应使用新上传目录");
    assert.notEqual(state.app.uploads[0].destinationDir, state.app.uploads[1].destinationDir);
    await session.waitFor(appSel('.app-overlay[role="dialog"]'), { state: "visible" });
    const queueText = await rawText(session, "#app-screen .app-overlay[role=\"dialog\"]");
    assert.ok(queueText.includes(oldDir), "上传队列应展示旧任务的目标目录");
    assert.ok(queueText.includes(newDir), "上传队列应展示新任务的目标目录");
    ctx.check("任务目标目录", state.app.uploads.map((item) => ({ track: item.trackId, dir: item.destinationDir, status: item.status })));
    await ctx.shot("upload-old-new-targets");
  }),
];
