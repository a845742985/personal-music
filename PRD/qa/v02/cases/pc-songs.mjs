// PC3 / PC4：所有歌曲入口、排序、当前曲定位、编辑顺序（不打断播放）。
import assert from "node:assert/strict";
import { testCase } from "../../lib/testkit.mjs";
import { expectVisible, expectText, expectAttribute, expectCount } from "../../lib/index.mjs";
import { pcSel, openPcAllSongs, startPcAlbum, rawText } from "./shared.mjs";

function domTrackIds(session) {
  return session.evaluate(() => {
    const seen = [];
    document.querySelectorAll("#pc-app #pc-all-songs-list [data-track]").forEach((el) => {
      const id = el.dataset.track;
      if (id && !seen.includes(id)) seen.push(id);
    });
    return seen;
  });
}

function playerSnapshot(state) {
  return {
    queue: state.pc.queue, index: state.pc.index, progress: state.pc.progress,
    playing: state.pc.playing, currentTrackId: state.pc.currentTrackId, queueLength: state.pc.queueLength,
  };
}

export default [
  testCase("pc4-nav-order-entries", "PC4 所有歌曲：侧栏位于音乐库与最近播放之间，点击进入规范页且唯一选中", {
    requirements: ["PC4"],
  }, async (session, ctx) => {
    const views = await session.evaluate(() => Array.from(document.querySelectorAll("#pc-app .pc-sidebar [data-action='pc-nav']")).map((el) => el.dataset.view));
    assert.deepEqual(views, ["library", "allTracks", "recent", "favorites", "settings"], "侧栏顺序应为 音乐库→所有歌曲→最近播放→收藏→设置");
    const allBtn = session.locator(pcSel('.pc-sidebar [data-action="pc-nav"][data-view="allTracks"]'));
    const label = await allBtn.innerText();
    assert.match(label, /所有歌曲/);
    assert.match(label, /34/, "所有歌曲应显示曲目计数 34");
    await allBtn.click();
    await expectText(session, pcSel(".pc-title"), "所有歌曲");
    await expectVisible(session, pcSel("#pc-all-songs-list"));
    const state = await session.readState();
    assert.equal(state.pc.view, "allTracks");
    const currentNav = await session.evaluate(() => Array.from(document.querySelectorAll("#pc-app .pc-sidebar [data-action='pc-nav'][aria-current='page']")).map((el) => el.dataset.view));
    assert.deepEqual(currentNav, ["allTracks"], "侧栏只应有所有歌曲一个 aria-current=page");
    const subtitle = await session.text(pcSel(".pc-subtitle"));
    assert.match(subtitle, /34 首/);
    ctx.check("侧栏顺序", views);
    await ctx.shot("all-songs");
  }),

  testCase("pc4-music-library-tab-routing", "PC4 所有歌曲：音乐库→歌曲页签路由到同一规范页并保持单一选中", {
    requirements: ["PC4"],
  }, async (session, ctx) => {
    await session.click(pcSel('.pc-sidebar [data-action="pc-nav"][data-view="library"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.view === "library");
    await expectText(session, pcSel(".pc-title"), "音乐库");
    const tracksTab = session.locator(pcSel('[data-action="pc-tab"][data-tab="tracks"]'));
    await tracksTab.waitFor({ state: "visible" });
    await tracksTab.click();
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.view === "allTracks");
    await expectVisible(session, pcSel("#pc-all-songs-list"));
    await expectText(session, pcSel(".pc-title"), "所有歌曲");
    const currentNav = await session.evaluate(() => Array.from(document.querySelectorAll("#pc-app .pc-sidebar [data-action='pc-nav'][aria-current='page']")).map((el) => el.dataset.view));
    assert.deepEqual(currentNav, ["allTracks"], "从音乐库歌曲页签进入后侧栏只高亮所有歌曲");
    const selectedTabs = await session.evaluate(() => Array.from(document.querySelectorAll("#pc-app [data-action='pc-tab'][aria-selected='true']")).map((el) => el.dataset.tab));
    if (selectedTabs.length) assert.deepEqual(selectedTabs, ["tracks"], "歌曲视图页签应选中歌曲");
    // 回音乐库：恢复最近非歌曲页签
    await session.click(pcSel('.pc-sidebar [data-action="pc-nav"][data-view="library"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.view === "library");
    const state = await session.readState();
    assert.equal(state.pc.tab, "albums", "首次返回音乐库应恢复专辑页签");
    ctx.check("入口路由", "侧栏与音乐库歌曲页签均进入 allTracks");
  }),

  testCase("pc3-sort-fields", "PC3 排序：自定义/标题升降序切换正确、列表顺序与排序函数一致、不改手动顺序", {
    requirements: ["PC3"],
  }, async (session, ctx) => {
    await openPcAllSongs(session);
    const state0 = await session.readState();
    assert.equal(state0.pc.songSort, "custom", "默认应为自定义顺序");
    assert.equal(state0.pc.songSortDir, "asc");
    const initialManual = state0.pc.manualOrder;
    assert.equal(initialManual.length, 34);
    assert.deepEqual(await domTrackIds(session), initialManual, "自定义顺序下列表应等于 manualOrder");
    const options = await session.locator(pcSel("#pc-song-sort")).locator("option").evaluateAll((items) => items.map((item) => item.value));
    for (const value of ["custom", "title", "artist", "album", "year", "duration", "added"]) {
      assert.ok(options.includes(value), "排序选项应包含 " + value);
    }
    await session.select(pcSel("#pc-song-sort"), "title");
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.songSort === "title");
    const expectedAsc = await session.evaluate(() => window.PM.sortTrackList(window.PM.tracks, "title", "asc").map((track) => track.id));
    assert.deepEqual(await domTrackIds(session), expectedAsc, "标题升序列表应与 PM.sortTrackList 一致");
    await session.click(pcSel('[data-action="pc-song-sort-dir"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.songSortDir === "desc");
    const expectedDesc = await session.evaluate(() => window.PM.sortTrackList(window.PM.tracks, "title", "desc").map((track) => track.id));
    assert.deepEqual(await domTrackIds(session), expectedDesc, "标题降序列表应与 PM.sortTrackList 一致");
    const after = await session.readState();
    assert.deepEqual(after.pc.manualOrder, initialManual, "字段排序不得改动 manualOrder");
    assert.equal(after.pc.queue.length, state0.pc.queue.length, "字段排序不得改动队列");
    // 排序夹具：数字感知的自然排序，“曲 2” 在 “曲 10” 前
    const fixture = await session.evaluate(() => window.PM.sortTrackList([{ id: "x10", title: "曲 10" }, { id: "x2", title: "曲 2" }], "title", "asc").map((track) => track.id));
    assert.deepEqual(fixture, ["x2", "x10"], "中文自然排序夹具：曲 2 应排在 曲 10 前");
    await session.select(pcSel("#pc-song-sort"), "custom");
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.songSort === "custom");
    assert.deepEqual(await domTrackIds(session), initialManual);
    ctx.check("排序", { fields: options, titleAsc: expectedAsc.slice(0, 3), fixture });
  }),

  testCase("pc3-custom-order-edit-save", "PC3 编辑顺序：下移/置顶/置底后保存才写入手动顺序，播放与歌单不受影响", {
    requirements: ["PC3"],
  }, async (session, ctx) => {
    await openPcAllSongs(session);
    const before = await session.readState();
    const initial = before.pc.manualOrder;
    await session.click(pcSel('[data-action="pc-order-edit"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.orderEditing === true);
    const rows = await session.count(pcSel("#pc-all-songs-list [data-order-row]"));
    assert.equal(rows, 34, "编辑态应有 34 个 data-order-row 行");
    assert.equal(await session.attr(pcSel("#pc-all-songs-list [data-order-row]"), "draggable"), "true");
    let draft = (await session.readState()).pc.orderDraft;
    assert.deepEqual(draft, initial, "进入编辑时草稿应等于当前手动顺序");
    await session.click(pcSel('#pc-all-songs-list [data-action="pc-order-down"][data-index="0"]'));
    await session.waitForFunction((first) => window.PM_ACTIONS.state.pc.orderDraft[0] !== first, initial[0]);
    let state = await session.readState();
    assert.deepEqual(state.pc.orderDraft, [initial[1], initial[0], ...initial.slice(2)], "下移第一行应与其后一行交换");
    assert.equal(state.pc.orderDraftDirty, true);
    assert.deepEqual(state.pc.manualOrder, initial, "保存前 manualOrder 不应变化");
    draft = state.pc.orderDraft;
    await session.click(pcSel('#pc-all-songs-list [data-action="pc-order-top"][data-index="3"]'));
    await session.waitForFunction((id) => window.PM_ACTIONS.state.pc.orderDraft[0] === id, draft[3]);
    state = await session.readState();
    assert.deepEqual(state.pc.orderDraft, [draft[3], ...draft.slice(0, 3), ...draft.slice(4)], "置顶应把第 4 行移动到最前");
    draft = state.pc.orderDraft;
    await session.click(pcSel('#pc-all-songs-list [data-action="pc-order-bottom"][data-index="0"]'));
    await session.waitForFunction((id) => window.PM_ACTIONS.state.pc.orderDraft[33] === id, draft[0]);
    state = await session.readState();
    assert.deepEqual(state.pc.orderDraft, [...draft.slice(1), draft[0]], "置底应把第一行移动到末尾");
    assert.deepEqual(playerSnapshot(state), playerSnapshot(before), "改序过程中播放队列/当前曲/进度/播放状态应逐项不变");
    assert.deepEqual(state.playlists, before.playlists, "改序不应改动歌单");
    draft = state.pc.orderDraft;
    await session.click(pcSel('[data-action="pc-order-save"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.orderEditing === false);
    const saved = await session.readState();
    assert.deepEqual(saved.pc.manualOrder, draft, "保存后 manualOrder 应等于草稿");
    assert.equal(saved.pc.orderDraftDirty, false);
    assert.deepEqual(playerSnapshot(saved), playerSnapshot(before), "保存顺序不应打断播放");
    assert.deepEqual(await domTrackIds(session), draft, "保存后自定义列表 DOM 顺序应更新");
    await ctx.shot("order-saved");
  }),

  testCase("pc3-order-cancel-confirm", "PC3 编辑顺序：取消前确认，继续编辑保留草稿，放弃后不改手动顺序", {
    requirements: ["PC3"],
  }, async (session, ctx) => {
    await openPcAllSongs(session);
    const before = await session.readState();
    const initial = before.pc.manualOrder;
    await session.click(pcSel('[data-action="pc-order-edit"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.orderEditing === true);
    await session.click(pcSel('#pc-all-songs-list [data-action="pc-order-down"][data-index="0"]'));
    await session.waitForFunction((first) => window.PM_ACTIONS.state.pc.orderDraft[0] !== first, initial[0]);
    const dirtyDraft = (await session.readState()).pc.orderDraft;
    await session.click(pcSel('[data-action="pc-order-cancel"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.orderConfirm === true);
    const confirmText = await rawText(session, "#pc-modal-root");
    assert.match(confirmText, /放弃未保存的顺序修改/);
    await session.click(pcSel('[data-action="pc-order-stay"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.orderConfirm === false);
    let state = await session.readState();
    assert.equal(state.pc.orderEditing, true, "继续编辑应保留编辑态");
    assert.deepEqual(state.pc.orderDraft, dirtyDraft, "继续编辑应保留草稿");
    await session.click(pcSel('[data-action="pc-order-cancel"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.orderConfirm === true);
    await session.click(pcSel('[data-action="pc-order-leave"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.orderEditing === false);
    state = await session.readState();
    assert.deepEqual(state.pc.manualOrder, initial, "放弃修改后已保存的手动顺序应保持进入前状态");
    assert.equal(state.pc.orderConfirm, false);
    assert.deepEqual(playerSnapshot(state), playerSnapshot(before));
    ctx.check("放弃修改", { manualOrderUnchanged: true });
  }),

  testCase("pc3-locate-current", "PC3 当前曲：所有歌曲页自动定位当前行，定位按钮保留焦点且当前行在可视区", {
    requirements: ["PC3"],
  }, async (session, ctx) => {
    await startPcAlbum(session, "a6");
    await openPcAllSongs(session);
    const state = await session.readState();
    assert.equal(state.pc.currentTrackId, "a6t1");
    const currentRow = session.locator(pcSel('#pc-all-songs-list [data-current-row="pc"]'));
    await currentRow.waitFor({ state: "attached" });
    assert.match(await currentRow.innerText(), /正在播放/, "当前行应有可见的 正在播放 标注");
    assert.equal(await currentRow.getAttribute("aria-current"), "true", "当前行应带 aria-current=true");
    const locate = session.locator(pcSel('[data-action="pc-locate-current"]')).first();
    await locate.waitFor({ state: "visible" });
    await locate.click();
    await session.wait(300);
    const info = await session.evaluate(() => {
      const row = document.querySelector("#pc-app #pc-all-songs-list [data-current-row='pc']");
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
    assert.ok(info, "应存在当前行");
    assert.equal(info.inView, true, "点击定位当前后当前行应在可视区");
    assert.equal(info.focusAction, "pc-locate-current", "定位后焦点应留在定位按钮");
    ctx.check("定位", info);
    await ctx.shot("located");
  }),

  testCase("pc3-edit-disabled-during-search", "PC3 排序：搜索生效时禁止进入编辑顺序", {
    requirements: ["PC3"],
  }, async (session, ctx) => {
    await openPcAllSongs(session);
    await session.fill(pcSel("#pc-search"), "夜");
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.search === "夜");
    const edit = session.locator(pcSel('[data-action="pc-order-edit"]'));
    if (await edit.count()) {
      const disabled = (await edit.first().isDisabled()) || (await edit.first().getAttribute("aria-disabled")) === "true";
      assert.equal(disabled, true, "搜索生效时应禁用 编辑顺序");
    }
    const state = await session.readState();
    assert.equal(state.pc.orderEditing, false, "搜索生效时不得处于编辑顺序态");
    ctx.check("搜索时编辑按钮", "禁用/不可进入");
  }),

  testCase("pc3-follow-suspend", "PC3 跟随：用户滚动列表后暂停跟随，切歌不抢滚动，点定位恢复并留在按钮", {
    requirements: ["PC3"],
    note: "用真实 wheel 事件暂停跟随（程序性 scrollTop 不会暂停跟随）；点击下一首切歌后断言不自动滚动。",
  }, async (session, ctx) => {
    await startPcAlbum(session, "a6");
    await openPcAllSongs(session);
    await expectVisible(session, pcSel("#pc-all-songs-list"));
    await session.wait(1200);
    const readScroller = () => session.evaluate(() => {
      const list = document.querySelector("#pc-app #pc-all-songs-list");
      if (!list) return null;
      const row = list.querySelector("[data-current-row='pc']");
      let node = list.parentElement;
      let scroller = null;
      while (node) {
        const style = window.getComputedStyle(node);
        if (/(auto|scroll)/.test(style.overflowY) && node.scrollHeight > node.clientHeight + 2) { scroller = node; break; }
        node = node.parentElement;
      }
      if (!scroller) return null;
      const rowRect = row ? row.getBoundingClientRect() : null;
      const view = scroller.getBoundingClientRect();
      return {
        scrollTop: scroller.scrollTop,
        inView: !!(rowRect && rowRect.top >= view.top - 2 && rowRect.bottom <= view.bottom + 2),
        listRect: list.getBoundingClientRect().toJSON(),
        rowRect: rowRect ? rowRect.toJSON() : null,
        activeAction: document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.action || null : null,
        activeTag: document.activeElement ? document.activeElement.tagName : null,
      };
    });
    const before = await session.readState();
    assert.equal(before.pc.allSongsFollow, true, "进入所有歌曲时默认跟随");
    assert.equal(before.pc.currentTrackId, "a6t1");
    let scroller = await readScroller();
    assert.ok(scroller, "应能找到列表滚动容器");
    assert.equal(scroller.inView, true, "进入时当前曲应已定位到可视区");
    const targetRect = scroller.rowRect || scroller.listRect;
    const viewportHeight = await session.evaluate(() => window.innerHeight);
    const hoverX = Math.max(40, Math.min(targetRect.x + targetRect.width / 2, 1400));
    const hoverY = Math.max(120, Math.min(targetRect.y + targetRect.height / 2, viewportHeight - 120));
    await session.page.mouse.move(hoverX, hoverY);
    await session.page.mouse.wheel(0, -420);
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.allSongsFollow === false, undefined, { timeout: 3000 });
    await session.wait(250);
    scroller = await readScroller();
    const scrolledTop = scroller.scrollTop;
    // 手动“下一首”切歌：保持暂停跟随，不自动滚到新当前行
    await session.click(pcSel('.pc-player [data-action="pc-next"]'));
    await session.waitForFunction(() => {
      const player = window.PM_ACTIONS.state.pc.player;
      return player.queue[player.index] === "a6t2";
    }, undefined, { timeout: 4000 });
    await session.wait(350);
    const stateAfterNext = await session.readState();
    assert.equal(stateAfterNext.pc.allSongsFollow, false, "用户滚动后切歌不应恢复自动跟随");
    const afterAdvance = await readScroller();
    assert.equal(afterAdvance.scrollTop, scrolledTop, "暂停跟随后切歌不应改变列表 scrollTop");
    const locateBtn = session.locator(pcSel(".pc-current-bar .current-locate-btn")).first();
    await locateBtn.click();
    const activeAction = await session.evaluate(() => document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.action || null : null);
    assert.equal(activeAction, "pc-locate-current", "点击定位后焦点应留在定位按钮");
    await session.wait(1200);
    const afterLocate = await readScroller();
    const state = await session.readState();
    assert.equal(state.pc.allSongsFollow, true, "点击定位后恢复跟随");
    assert.equal(afterLocate.inView, true, "定位后当前行应在可视区");
    assert.equal(afterLocate.activeAction, "pc-locate-current");
    assert.equal(state.pc.currentTrackId, "a6t2");
    ctx.check("暂停与恢复跟随", { scrolledTop, afterNextScrollTop: afterAdvance.scrollTop, locateScrollTop: afterLocate.scrollTop, followAfterNext: stateAfterNext.pc.allSongsFollow, inViewAfterLocate: afterLocate.inView });
    await ctx.shot("follow-restored");
  }),
];
