// App3 标签在线编辑：保存并同步 PC、失败/离线/冲突、只读入口、未保存确认、封面同次保存。
import assert from "node:assert/strict";
import path from "node:path";
import { testCase } from "../../lib/testkit.mjs";
import { QA_DIR } from "../../lib/index.mjs";
import { appSel, openAppLibraryAllTracks, openDemoDetails, getTrackInfo, openPcAllSongs, pcSel } from "./shared.mjs";

const COVER_FIXTURE = path.join(QA_DIR, "fixtures", "cover.png");

async function openAppTagEditor(session, trackId = "a6t4") {
  await openAppLibraryAllTracks(session);
  await session.click(appSel('#app-all-tracks-list [data-action="app-track-more"][data-track="' + trackId + '"]'));
  await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal === "track-menu");
  await session.click(appSel('[data-action="app-track-menu-edit"][data-track="' + trackId + '"]'));
  await session.waitForFunction((id) => {
    const state = window.PM_ACTIONS.state;
    return state.app.modal === "tag" && state.app.tagDraft && state.app.tagDraft.trackId === id;
  }, trackId);
  await session.waitFor(appSel('.app-overlay[role="dialog"]'), { state: "visible" });
}

async function demoCheck(session, id) {
  await openDemoDetails(session, "#app-screen");
  await session.setChecked(appSel("#" + id), true);
}

export default [
  testCase("app3-tag-save-sync", "App3 标签编辑：保存成功后 PC 与 App 同步、元数据版本恰好 +1、其他字段不变", {
    requirements: ["App3"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    const before = await getTrackInfo(session, "a6t4");
    await openAppTagEditor(session, "a6t4");
    const saveBtn = session.locator(appSel('[data-action="app-tag-save"]')).first();
    assert.equal(await saveBtn.isDisabled(), true, "未修改时保存按钮应禁用");
    await session.fill(appSel("#app-tag-title"), "归途（QA）");
    await session.fill(appSel("#app-tag-artist"), "白露 & QA");
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.tagDraft.dirty === true);
    await session.click(appSel('[data-action="app-tag-save"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal !== "tag" && window.PM_ACTIONS.state.app.tagDraft === null, undefined, { timeout: 7000 });
    const after = await getTrackInfo(session, "a6t4");
    assert.equal(after.title, "归途（QA）");
    assert.equal(after.artist, "白露 & QA");
    assert.equal(after.metadataVersion, before.metadataVersion + 1, "保存成功应使 metadataVersion 恰好 +1");
    assert.equal(after.album, before.album);
    assert.equal(after.year, before.year);
    assert.equal(after.genre, before.genre);
    assert.equal(after.trackNo, before.trackNo);
    assert.equal(after.lyrics, before.lyrics);
    const listText = await session.text(appSel(".app-scroll"));
    assert.ok(listText.includes("归途（QA）"), "App 列表应显示新标题");
    const toast = await session.toastText();
    assert.match(toast, /已保存并同步到电脑/);
    // PC 端共享数据同步
    await session.click('[data-proto-platform="pc"]');
    await session.waitForFunction(() => window.PM_ACTIONS.state.platform === "pc");
    const pcTrack = await getTrackInfo(session, "a6t4");
    assert.equal(pcTrack.title, "归途（QA）");
    assert.equal(pcTrack.metadataVersion, after.metadataVersion);
    await openPcAllSongs(session);
    const pcList = await session.text(pcSel("#pc-all-songs-list"));
    assert.ok(pcList.includes("归途（QA）"), "PC 所有歌曲应显示 App 修改后的标题");
    ctx.check("保存同步", { beforeVersion: before.metadataVersion, afterVersion: after.metadataVersion, toast });
  }),

  testCase("app3-tag-save-fail-offline", "App3 标签编辑：保存失败/演示离线不升版、保留草稿并禁用保存", {
    requirements: ["App3"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    const before = await getTrackInfo(session, "a6t4");
    await openAppTagEditor(session, "a6t4");
    await session.fill(appSel("#app-tag-title"), "失败草稿标题");
    await demoCheck(session, "app-tag-fail-demo");
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.tagDraft.failDemo === true);
    await session.fill(appSel("#app-tag-title"), "失败草稿标题");
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.tagDraft.dirty === true);
    await session.click(appSel('[data-action="app-tag-save"]'));
    await session.waitForFunction(() => !!(window.PM_ACTIONS.state.app.tagDraft && window.PM_ACTIONS.state.app.tagDraft.error), undefined, { timeout: 6000 });
    let state = await session.readState();
    assert.equal(state.app.modal, "tag", "保存失败不应关闭编辑页");
    assert.match(state.app.tagDraft.error, /保存失败/);
    const afterFail = await getTrackInfo(session, "a6t4");
    assert.equal(afterFail.title, before.title, "失败不应写入标题");
    assert.equal(afterFail.metadataVersion, before.metadataVersion, "失败不应递增版本");
    const failText = await session.text(appSel('.app-overlay[role="dialog"]'));
    assert.match(failText, /保存失败/);
    // 演示离线：保存与选图禁用，草稿保留
    await session.setChecked(appSel("#app-tag-fail-demo"), false);
    await openDemoDetails(session, "#app-screen");
    await session.setChecked(appSel("#app-tag-offline-demo"), true);
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.tagDraft.offlineDemo === true);
    const saveBtn = session.locator(appSel('[data-action="app-tag-save"]')).first();
    assert.equal(await saveBtn.isDisabled(), true, "演示离线时保存应禁用");
    const offlineText = await session.text(appSel('.app-overlay[role="dialog"]'));
    assert.match(offlineText, /模拟连接中断|连接已中断/);
    state = await session.readState();
    assert.equal(state.app.modal, "tag", "离线时编辑页保持打开");
    const afterOffline = await getTrackInfo(session, "a6t4");
    assert.equal(afterOffline.metadataVersion, before.metadataVersion);
    ctx.check("失败/离线", { error: state.app.tagDraft.error, offline: state.app.tagDraft.offlineDemo });
  }),

  testCase("app3-tag-conflict-reapply", "App3 标签编辑：412 冲突展示对比，基于最新版重试成功后版本 +1", {
    requirements: ["App3"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    const before = await getTrackInfo(session, "a6t4");
    await openAppTagEditor(session, "a6t4");
    await session.fill(appSel("#app-tag-title"), "冲突重试标题");
    await demoCheck(session, "app-tag-conflict-demo");
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.tagDraft.conflictDemo === true);
    await session.fill(appSel("#app-tag-title"), "冲突重试标题");
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.tagDraft.dirty === true);
    await session.click(appSel('[data-action="app-tag-save"]'));
    await session.waitForFunction(() => !!(window.PM_ACTIONS.state.app.tagDraft && window.PM_ACTIONS.state.app.tagDraft.conflict), undefined, { timeout: 6000 });
    const conflictText = await session.text(appSel('.app-overlay[role="dialog"]'));
    assert.match(conflictText, /电脑端已有更新|版本冲突/);
    assert.match(conflictText, /我的修改|我的已更换封面|电脑最新/);
    assert.equal(await session.count(appSel('[data-action="app-tag-conflict-reload"]')), 1);
    assert.equal(await session.count(appSel('[data-action="app-tag-conflict-reapply"]')), 1);
    let state = await session.readState();
    assert.equal(state.app.modal, "tag", "冲突面板应在编辑页内嵌展示");
    const during = await getTrackInfo(session, "a6t4");
    assert.equal(during.metadataVersion, before.metadataVersion, "冲突选择前不应写入");
    const latestVersion = await session.evaluate(() => {
      const draft = window.PM_ACTIONS.state.app.tagDraft;
      return draft && draft.conflict && draft.conflict.latest ? draft.conflict.latest.metadataVersion : null;
    });
    assert.ok(latestVersion, "冲突面板应包含电脑最新版本号");
    await ctx.shot("conflict");
    await session.click(appSel('[data-action="app-tag-conflict-reapply"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal !== "tag" && window.PM_ACTIONS.state.app.tagDraft === null, undefined, { timeout: 7000 });
    const after = await getTrackInfo(session, "a6t4");
    assert.equal(after.title, "冲突重试标题");
    assert.equal(after.metadataVersion, latestVersion + 1, "基于最新版重试应在最新版本上仅 +1");
    ctx.check("冲突重试", { beforeVersion: before.metadataVersion, afterVersion: after.metadataVersion });
  }),

  testCase("app3-tag-conflict-reload", "App3 标签编辑：412 冲突选择重新载入电脑版本，不写入我的草稿", {
    requirements: ["App3"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    const before = await getTrackInfo(session, "a6t4");
    await openAppTagEditor(session, "a6t4");
    await session.fill(appSel("#app-tag-title"), "载入冲突前的草稿");
    await demoCheck(session, "app-tag-conflict-demo");
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.tagDraft.conflictDemo === true);
    await session.fill(appSel("#app-tag-title"), "载入冲突前的草稿");
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.tagDraft.dirty === true);
    await session.click(appSel('[data-action="app-tag-save"]'));
    await session.waitForFunction(() => !!(window.PM_ACTIONS.state.app.tagDraft && window.PM_ACTIONS.state.app.tagDraft.conflict), undefined, { timeout: 6000 });
    const conflictLatest = await session.evaluate(() => {
      const draft = window.PM_ACTIONS.state.app.tagDraft;
      const latest = draft && draft.conflict && draft.conflict.latest;
      return latest ? { title: latest.title, metadataVersion: latest.metadataVersion } : null;
    });
    await session.click(appSel('[data-action="app-tag-conflict-reload"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.app.modal !== "tag" && state.app.tagDraft === null;
    }, undefined, { timeout: 5000 });
    const after = await getTrackInfo(session, "a6t4");
    assert.equal(after.title, conflictLatest.title, "曲库应应用电脑最新标题");
    assert.notEqual(after.title, "载入冲突前的草稿", "重新载入不得把草稿写入曲库");
    assert.equal(after.metadataVersion, conflictLatest.metadataVersion, "曲库版本应等于电脑最新版本");
    const toast = await session.toastText();
    assert.match(toast, /已载入电脑上的最新版本/);
    ctx.check("冲突重载", { trackTitle: after.title, version: after.metadataVersion, toast });
  }),

  testCase("app3-tag-readonly-and-entry", "App3 标签编辑：CUE 只读曲目不可编辑并说明原因，本机音乐无编辑入口", {
    requirements: ["App3"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    await openAppLibraryAllTracks(session);
    await session.click(appSel('#app-all-tracks-list [data-action="app-track-more"][data-track="a8t1"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal === "track-menu");
    const editBtn = session.locator(appSel('[data-action="app-track-menu-edit"]')).first();
    assert.equal(await editBtn.isDisabled(), true, "CUE 只读曲目编辑按钮应禁用");
    const menuText = await session.text(appSel('.app-overlay[role="dialog"]'));
    assert.match(menuText, /只读|CUE/);
    await session.click(appSel('.app-overlay [data-action="app-close-modal"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal === null);
    // 本机音乐无歌曲操作/编辑入口
    await session.click(appSel('[data-action="app-source"][data-source="local"]'));
    const grant = session.locator(appSel('[data-action="app-grant-local"]'));
    if (await grant.count()) {
      await grant.first().click();
      await session.waitForFunction(() => window.PM_ACTIONS.state.app.localPermission === true);
    }
    await session.wait(100);
    assert.equal(await session.count(appSel('[data-action="app-track-more"]')), 0, "本机音乐不应提供标签编辑入口");
    assert.equal(await session.count(appSel('[data-action="app-open-tag"]')), 0);
    ctx.check("只读/本机", "CUE 编辑禁用；本机音乐无更多操作入口");
  }),

  testCase("app3-tag-unsaved-confirm", "App3 标签编辑：脏关闭触发确认，继续编辑保留草稿，放弃后不写入", {
    requirements: ["App3"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    const before = await getTrackInfo(session, "a6t4");
    await openAppTagEditor(session, "a6t4");
    await session.fill(appSel("#app-tag-title"), "未保存草稿");
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.tagDraft.dirty === true);
    await session.click(appSel('.app-overlay [data-action="app-close-modal"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.tagConfirm === true);
    const confirmText = await session.text(appSel('.app-confirm-overlay[role="alertdialog"]'));
    assert.match(confirmText, /放弃未保存的修改/);
    await session.click(appSel('[data-action="app-tag-stay"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.tagConfirm === false);
    let state = await session.readState();
    assert.equal(state.app.modal, "tag");
    assert.equal(state.app.tagDraft.title, "未保存草稿", "继续编辑应保留草稿输入");
    await session.click(appSel('.app-overlay [data-action="app-close-modal"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.tagConfirm === true);
    await session.click(appSel('[data-action="app-tag-discard"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal === null && window.PM_ACTIONS.state.app.tagDraft === null);
    const after = await getTrackInfo(session, "a6t4");
    assert.equal(after.title, before.title);
    assert.equal(after.metadataVersion, before.metadataVersion);
    ctx.check("未保存确认", { stayed: true, discarded: true });
  }),

  testCase("app3-tag-cover-save", "App3 标签编辑：封面本地预览随文本同次保存，元数据版本只 +1", {
    requirements: ["App3"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    const before = await getTrackInfo(session, "a6t4");
    await openAppTagEditor(session, "a6t4");
    await session.page.setInputFiles(appSel("#app-tag-cover-file"), COVER_FIXTURE);
    await session.waitForFunction(() => {
      const draft = window.PM_ACTIONS.state.app.tagDraft;
      return !!(draft && draft.coverPreview && draft.dirty && String(draft.coverPreview).indexOf("data:image/") === 0);
    }, undefined, { timeout: 5000 });
    await session.fill(appSel("#app-tag-title"), "封面保存测试");
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.tagDraft.dirty === true);
    await session.click(appSel('[data-action="app-tag-save"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal !== "tag" && window.PM_ACTIONS.state.app.tagDraft === null, undefined, { timeout: 7000 });
    const after = await getTrackInfo(session, "a6t4");
    assert.equal(after.metadataVersion, before.metadataVersion + 1, "文本与封面同次保存只 +1");
    assert.equal(after.title, "封面保存测试");
    assert.match(after.coverImage || "", /^data:image\/(png|jpeg|webp);base64,/, "track.coverImage 应写入 dataURL");
    ctx.check("封面同次保存", { version: after.metadataVersion, coverType: String(after.coverImage).slice(0, 30) });
  }),
];
