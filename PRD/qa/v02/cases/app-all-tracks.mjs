// App2 电脑曲库所有曲目：分段、当前曲定位、断线空态与重连恢复。
import assert from "node:assert/strict";
import { testCase } from "../../lib/testkit.mjs";
import { expectVisible, expectAttribute } from "../../lib/index.mjs";
import { appSel, openAppLibraryAllTracks } from "./shared.mjs";

export default [
  testCase("app2-remote-view-and-list", "App2 所有曲目：默认分段为所有曲目、当前行标注正在播放、无新增页签与改序控件", {
    requirements: ["App2"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    await openAppLibraryAllTracks(session);
    const state = await session.readState();
    assert.equal(state.app.source, "remote");
    assert.equal(state.app.remoteView, "tracks", "首次进入电脑曲库应默认所有曲目");
    assert.equal(await session.count(appSel(".app-tabbar .app-tab")), 5, "不应新增第六个底部页签");
    assert.equal(await session.count(appSel('[data-action="app-remote-view"][data-view="tracks"]')), 1);
    assert.equal(await session.count(appSel('[data-action="app-remote-view"][data-view="albums"]')), 1);
    assert.equal(await session.attr(appSel('[data-action="app-remote-view"][data-view="tracks"]'), "aria-pressed"), "true");
    const currentRow = session.locator(appSel('#app-all-tracks-list [data-current-row="app"]')).first();
    await currentRow.waitFor({ state: "attached" });
    assert.match(await currentRow.innerText(), /正在播放/, "当前行应有可见的 正在播放 标注");
    assert.equal(await currentRow.getAttribute("data-track-row"), state.app.currentTrackId);
    const locatorBar = session.locator(appSel('.app-locator-bar')).first();
    await locatorBar.waitFor({ state: "visible" });
    assert.match(await locatorBar.innerText(), /正在播放/);
    assert.equal(await session.count(appSel('#app-all-tracks-list [draggable="true"]')), 0, "App 不提供拖拽改序");
    await session.click(appSel('[data-action="app-remote-view"][data-view="albums"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.remoteView === "albums");
    assert.equal(await session.count(appSel("#app-all-tracks-list")), 0, "切到专辑分段后不应保留所有曲目列表");
    await session.click(appSel('[data-action="app-remote-view"][data-view="tracks"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.remoteView === "tracks");
    await expectVisible(session, appSel("#app-all-tracks-list"));
    await ctx.shot("all-tracks");
    ctx.check("默认分段", { remoteView: state.app.remoteView, current: state.app.currentTrackId });
  }),

  testCase("app2-locate-current", "App2 所有曲目：播放任意曲目后当前行更新，定位按钮把当前行滚入可视区并保留焦点", {
    requirements: ["App2"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    await openAppLibraryAllTracks(session);
    await session.click(appSel('#app-all-tracks-list [data-action="app-play-track"][data-track="a8t2"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      const player = state.app.player;
      return state.app.connected && player.playing && player.queue[player.index] === "a8t2";
    });
    let state = await session.readState();
    assert.equal(state.app.currentTrackId, "a8t2");
    const currentRow = session.locator(appSel('#app-all-tracks-list [data-current-row="app"]')).first();
    await currentRow.waitFor({ state: "attached" });
    assert.equal(await currentRow.getAttribute("data-track-row"), "a8t2");
    const locate = session.locator(appSel('[data-action="app-locate-current"]')).first();
    await locate.waitFor({ state: "visible" });
    await locate.click();
    await session.wait(350);
    const info = await session.evaluate(() => {
      const row = document.querySelector("#app-screen #app-all-tracks-list [data-current-row='app']");
      if (!row) return null;
      const rect = row.getBoundingClientRect();
      let parent = row.parentElement;
      let scroller = null;
      while (parent) {
        const style = window.getComputedStyle(parent);
        if (/(auto|scroll)/.test(style.overflowY) && parent.scrollHeight > parent.clientHeight + 4) { scroller = parent; break; }
        parent = parent.parentElement;
      }
      const view = scroller ? scroller.getBoundingClientRect() : { top: 0, bottom: window.innerHeight };
      return {
        inView: rect.top >= view.top - 2 && rect.bottom <= view.bottom + 2,
        hasScroller: !!scroller,
        scrollTop: scroller ? scroller.scrollTop : null,
        focusAction: document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.action || null : null,
      };
    });
    assert.ok(info);
    assert.equal(info.inView, true, "定位后当前行应在可视区");
    assert.equal(info.focusAction, "app-locate-current", "定位后焦点应留在定位按钮");
    await ctx.shot("located");
    ctx.check("定位", info);
  }),

  testCase("app2-disconnected-empty", "App2 所有曲目：断线立即隐藏远程列表显示未连接空态，重连恢复原分段并重新定位", {
    requirements: ["App2"], open: { platform: "app", theme: "dark" },
  }, async (session, ctx) => {
    await openAppLibraryAllTracks(session);
    await session.click(appSel('[data-action="app-open-pair"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal === "pair");
    await session.click(appSel('[data-action="app-disconnect"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.app.connected === false && state.app.modal === null;
    }, undefined, { timeout: 5000 });
    let state = await session.readState();
    assert.equal(state.app.connected, false);
    assert.equal(state.app.remoteView, "tracks", "记忆的 remoteView 不应被断线清除");
    assert.equal(await session.count(appSel("#app-all-tracks-list")), 0, "未连接不应显示远程曲目列表");
    const emptyText = await session.text(appSel(".app-scroll"));
    assert.match(emptyText, /未连接家里的电脑/);
    assert.match(emptyText, /连接电脑/);
    await session.click(appSel('.app-scroll [data-action="app-open-pair"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.app.modal === "pair");
    await session.click(appSel('[data-action="app-connect-demo"]'));
    await session.waitForFunction(() => {
      const state = window.PM_ACTIONS.state;
      return state.app.connected === true && state.app.modal === null;
    }, undefined, { timeout: 5000 });
    await expectVisible(session, appSel("#app-all-tracks-list"));
    state = await session.readState();
    assert.equal(state.app.connected, true);
    assert.equal(state.app.remoteView, "tracks", "重连后应回到原 remoteView");
    const currentRow = session.locator(appSel('#app-all-tracks-list [data-current-row="app"]')).first();
    await currentRow.waitFor({ state: "attached" });
    ctx.check("断线重连", { connected: state.app.connected, remoteView: state.app.remoteView });
  }),
];
