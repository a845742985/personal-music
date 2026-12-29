// PC6 歌词/播放页：心形与＋号局部更新、不重播入场动画、＋号改为添加到歌单。
import assert from "node:assert/strict";
import { testCase } from "../../lib/testkit.mjs";
import { expectVisible } from "../../lib/index.mjs";
import { pcSel } from "./shared.mjs";

async function openNowPlaying(session, playlistId = "p1", expectedTrackId = "a1t3") {
  await session.click(pcSel('.pc-sidebar .pc-playlist-item[data-playlist="' + playlistId + '"]'));
  await session.waitForFunction((id) => {
    const state = window.PM_ACTIONS.state;
    return state.pc.view === "playlist" && state.pc.playlistId === id;
  }, playlistId);
  await session.click(pcSel('.pc-content [data-action="pc-play-playlist"]'));
  await session.waitForFunction((id) => {
    const player = window.PM_ACTIONS.state.pc.player;
    return player.playing && player.queue[player.index] === id;
  }, expectedTrackId);
  await session.click(pcSel('.pc-player .player-now-main'));
  await session.waitForFunction(() => window.PM_ACTIONS.state.pc.nowPlayingOpen === true);
  await expectVisible(session, ".np-overlay");
}

export default [
  testCase("pc6-now-playing-fav-stable", "PC6 播放页心形：节点不重建、不重播动画、焦点与歌词滚动保留、所有可见心形同步", {
    requirements: ["PC6"],
    note: "通过 DOM 节点身份 + animationstart 计数 + activeElement 验证局部更新。",
  }, async (session, ctx) => {
    await openNowPlaying(session, "p1", "a1t3");
    await session.wait(400);
    const before = await session.evaluate(() => {
      const overlay = document.querySelector(".np-overlay");
      const heart = overlay.querySelector('[data-fav-track="a1t3"]');
      window.__qa = { overlay, heart, animations: 0 };
      overlay.addEventListener("animationstart", () => { window.__qa.animations += 1; }, true);
      const lyrics = overlay.querySelector("[data-lyrics]");
      let lyric = { exists: false };
      if (lyrics) {
        const scrollable = lyrics.scrollHeight > lyrics.clientHeight + 4;
        if (scrollable) lyrics.scrollTop = Math.min(120, lyrics.scrollHeight - lyrics.clientHeight);
        lyric = { exists: true, scrollable, scrollTop: lyrics.scrollTop };
      }
      return {
        heart: { pressed: heart.getAttribute("aria-pressed"), label: heart.getAttribute("aria-label") },
        favorite: window.PM_ACTIONS.state.favorites.has("a1t3"),
        lyric,
      };
    });
    await session.click('.np-overlay [data-fav-track="a1t3"]');
    await session.waitForFunction((wasFavorite) => window.PM_ACTIONS.state.favorites.has("a1t3") !== wasFavorite, before.favorite);
    await session.wait(120);
    const after = await session.evaluate(() => {
      const overlay = document.querySelector(".np-overlay");
      const lyrics = overlay.querySelector("[data-lyrics]");
      const hearts = Array.from(document.querySelectorAll('[data-fav-track="a1t3"]'))
        .filter((el) => el.getClientRects().length > 0)
        .map((el) => ({ pressed: el.getAttribute("aria-pressed"), label: el.getAttribute("aria-label") }));
      return {
        sameOverlay: overlay === window.__qa.overlay,
        sameHeart: overlay.querySelector('[data-fav-track="a1t3"]') === window.__qa.heart,
        heartConnected: window.__qa.heart.isConnected,
        animations: window.__qa.animations,
        focusIsHeart: document.activeElement === window.__qa.heart,
        pressed: window.__qa.heart.getAttribute("aria-pressed"),
        label: window.__qa.heart.getAttribute("aria-label"),
        favorite: window.PM_ACTIONS.state.favorites.has("a1t3"),
        lyricExists: !!lyrics,
        lyricScrollTop: lyrics ? lyrics.scrollTop : null,
        hearts,
      };
    });
    assert.equal(after.sameOverlay, true, "点击心形不应替换 .np-overlay 节点");
    assert.equal(after.sameHeart, true, "点击心形不应替换心形按钮节点");
    assert.equal(after.heartConnected, true);
    assert.equal(after.animations, 0, "点击心形不应触发新的入场动画");
    assert.equal(after.focusIsHeart, true, "点击后焦点应留在心形按钮");
    assert.equal(after.favorite, !before.favorite, "收藏状态应切换");
    assert.notEqual(after.pressed, before.heart.pressed, "aria-pressed 应切换");
    assert.notEqual(after.label, before.heart.label, "aria-label 应在 收藏/取消收藏 间切换");
    const pressedValues = [...new Set(after.hearts.map((item) => item.pressed))];
    assert.deepEqual(pressedValues, [after.pressed], "所有可见的同曲目心形 aria-pressed 应同步");
    if (before.lyric.exists && before.lyric.scrollable) {
      assert.equal(after.lyricScrollTop, before.lyric.scrollTop, "点击心形不应改变歌词滚动位置");
    }
    // 再点一次恢复收藏状态
    await session.click('.np-overlay [data-fav-track="a1t3"]');
    await session.waitForFunction((wasFavorite) => window.PM_ACTIONS.state.favorites.has("a1t3") === wasFavorite, before.favorite);
    await session.wait(120);
    const restored = await session.evaluate(() => ({
      sameOverlay: document.querySelector(".np-overlay") === window.__qa.overlay,
      animations: window.__qa.animations,
      pressed: window.__qa.heart.getAttribute("aria-pressed"),
    }));
    assert.equal(restored.sameOverlay, true);
    assert.equal(restored.animations, 0);
    assert.equal(restored.pressed, before.heart.pressed);
    ctx.check("心形局部更新", { nodeStable: true, animations: 0, heartsChecked: after.hearts.length, lyric: before.lyric });
    await ctx.shot("now-playing");
  }),

  testCase("pc6-now-playing-add-to-playlist", "PC6 ＋号：打开添加到歌单选择器，加入歌单后关闭并回焦，不重建播放页、不改队列", {
    requirements: ["PC6"],
  }, async (session, ctx) => {
    await openNowPlaying(session, "p1", "a1t3");
    await session.wait(300);
    const plus = session.locator('.np-overlay [data-action="pc-open-add-to-playlist"]').first();
    await plus.waitFor({ state: "visible" });
    assert.equal(await plus.getAttribute("aria-label"), "添加到歌单");
    assert.equal(await plus.getAttribute("title"), "添加到歌单");
    assert.equal(await session.count('.np-overlay [data-action="pc-add-queue-track"]'), 0, "播放页不应再有 加入队列 语义的 ＋号");
    const before = await session.readState();
    const p2Before = before.playlists.find((item) => item.id === "p2");
    assert.ok(!p2Before.trackIds.includes("a1t3"), "夹具：p2 初始不包含 a1t3");
    await session.evaluate(() => { window.__qaOverlay = document.querySelector(".np-overlay"); });
    await session.click('.np-overlay [data-action="pc-open-add-to-playlist"]');
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === "playlist-pick");
    const dialog = session.locator(pcSel('#pc-modal-root [role="dialog"]')).first();
    await dialog.waitFor({ state: "visible" });
    const dialogText = await dialog.innerText();
    assert.match(dialogText, /添加到歌单/);
    assert.match(dialogText, /夜间飞行指南/, "选择器应显示当前曲信息");
    assert.equal(await session.count(pcSel('#pc-modal-root [data-action="pc-playlist-pick"]')), 3, "应列出 3 个歌单");
    const p1Pick = session.locator(pcSel('#pc-modal-root [data-action="pc-playlist-pick"][data-playlist="p1"]'));
    const p1Disabled = (await p1Pick.count()) && ((await p1Pick.isDisabled()) || (await p1Pick.getAttribute("aria-disabled")) === "true");
    assert.equal(!!p1Disabled, true, "已包含当前曲的歌单应禁用（已添加）");
    await ctx.shot("add-to-playlist-picker");
    await session.click(pcSel('#pc-modal-root [data-action="pc-playlist-pick"][data-playlist="p2"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === null);
    const after = await session.readState();
    const p2After = after.playlists.find((item) => item.id === "p2");
    assert.ok(p2After.trackIds.includes("a1t3"), "选中歌单后应包含当前曲");
    assert.equal(p2After.version, p2Before.version + 1, "歌单版本应 +1");
    assert.deepEqual(after.pc.queue, before.pc.queue, "添加到歌单不得改变播放队列");
    assert.equal(after.pc.index, before.pc.index);
    assert.equal(after.pc.playing, before.pc.playing);
    const still = await session.evaluate(() => ({
      sameOverlay: !!document.querySelector(".np-overlay") && document.querySelector(".np-overlay") === window.__qaOverlay,
      nowPlayingOpen: window.PM_ACTIONS.state.pc.nowPlayingOpen,
    }));
    assert.equal(still.nowPlayingOpen, true, "添加到歌单后播放页应保持打开");
    assert.equal(still.sameOverlay, true, "打开/关闭添加到歌单弹层不应重建播放页节点");
    const focusAction = await session.evaluate(() => document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.action || null : null);
    assert.equal(focusAction, "pc-open-add-to-playlist", "关闭选择器后焦点应回到＋号");
    const toast = await session.toastText();
    assert.match(toast, /已添加到.*周日早晨/, "应提示已添加到歌单");
    ctx.check("添加到歌单", { playlist: "p2", version: p2After.version, toast });
  }),

  testCase("pc6-picker-create-playlist", "PC6 ＋号：选择器内新建歌单并自动加入当前曲", {
    requirements: ["PC6"],
  }, async (session, ctx) => {
    await openNowPlaying(session, "p1", "a1t3");
    await session.wait(300);
    await session.click('.np-overlay [data-action="pc-open-add-to-playlist"]');
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === "playlist-pick");
    await session.click(pcSel('#pc-modal-root [data-action="pc-pick-new-toggle"]'));
    await session.waitForFunction(() => {
      const picker = window.PM_ACTIONS.state.pc.playlistPicker;
      return picker && picker.creating === true;
    });
    const input = session.locator(pcSel('#pc-modal-root [role="dialog"]')).getByLabel("歌单名称");
    await input.fill("QA 播放页新歌单");
    await session.click(pcSel('#pc-modal-root [data-action="pc-pick-create"]'));
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.modal === null);
    const state = await session.readState();
    const created = state.playlists.find((item) => item.name === "QA 播放页新歌单");
    assert.ok(created, "应新建歌单");
    assert.deepEqual(created.trackIds, ["a1t3"], "新歌单应包含当前曲");
    assert.equal(created.version, 1);
    await session.click('.np-overlay [data-action="pc-close-player"]');
    await session.waitForFunction(() => window.PM_ACTIONS.state.pc.nowPlayingOpen === false);
    assert.equal(await session.count(pcSel('.pc-sidebar .pc-playlist-item[data-playlist="' + created.id + '"]')), 1, "关闭播放页后侧栏应显示新歌单");
    ctx.check("新建歌单", { id: created.id, name: created.name });
  }),
];
