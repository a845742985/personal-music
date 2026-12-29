/* personal-music 原型 v0.2 · Android App 界面
 * 仅负责渲染；状态与事件由 main.js 处理。
 * 动作名、状态字段、DOM 钩子以 PRD/v0.2-实现契约.md 为准。
 * 原型演示：不发起真实网络请求、不写文件、不播放真实音频。
 */
(function () {
"use strict";
const PM = window.PM;
const state = PM.state;
const esc = PM.esc;
const icon = PM.icon;
const RELEASES_URL = PM.RELEASES_URL || "https://github.com/a845742985/personal-music/releases/latest";
const REPO_URL = "https://github.com/a845742985/personal-music";

/* ---------- 通用小工具 ---------- */
function currentAppTrack() { return PM.currentTrack("app") || null; }
function isAlbumDownloaded(albumId) { return state.app.downloads.indexOf(albumId) >= 0; }
function isFav(id) { return state.favorites.has(id); }
function pad2(n) { return String(n).padStart(2, "0"); }
function getPlaylist(id) { return PM.playlists.find(function (item) { return item.id === id; }) || null; }
function errorText(error) {
  if (!error) return "";
  if (typeof error === "string") return error;
  if (typeof error === "object") {
    if (error.message) return String(error.message);
    if (error.msg) return String(error.msg);
    if (error.text) return String(error.text);
  }
  return String(error);
}
function errorHtml(error, id) {
  const text = errorText(error);
  if (!text) return "";
  return `<p class="form-error" role="alert"${id ? ` id="${id}"` : ""}>${icon("warning")}<span>${esc(text)}</span></p>`;
}
/* 不可用原因：缺失文件（两端）或 App 离线且未下载该专辑 */
function unavailableReason(track) {
  if (!track) return "曲目不可用";
  if (track.missing) return "文件不可用";
  if (track.local) return "";
  if (state.app.connected) return "";
  return track.albumId && isAlbumDownloaded(track.albumId) ? "" : "未下载 · 离线不可用";
}
function updateToneIcon(tone) {
  if (tone === "progress") return "scan";
  if (tone === "success") return "check";
  if (tone === "warning" || tone === "error") return "warning";
  if (tone === "accent") return "download";
  return "info";
}

/* ---------- 通用 App 组件 ---------- */
function phoneStatusHtml(light) {
  const now = new Date();
  const time = pad2(now.getHours()) + ":" + pad2(now.getMinutes());
  return `<div class="phone-status${light ? " is-light" : ""}" aria-hidden="true">
    <span>${time}</span>
    <span class="status-icons">${icon("wifi")}<span class="status-battery"><i></i></span></span>
  </div>`;
}
function connPillHtml() {
  const connected = state.app.connected;
  return `<button type="button" class="app-conn-pill" data-action="app-open-pair" aria-label="${connected ? "已连接家里的电脑，点击管理连接" : "未连接电脑，点击连接"}">
    <span class="status-dot${connected ? "" : " is-off"}"></span>${connected ? "家里的电脑" : "未连接"}${icon("chev-down")}
  </button>`;
}
function appHeaderHtml(title, subtitle) {
  return `<header class="app-header">
    <div><div class="app-brandline"><span class="brand-mark" aria-hidden="true"><i></i><i></i><i></i></span><span>personal-music</span></div>
      <h1 class="app-page-title">${esc(title)}</h1>${subtitle ? `<p class="app-page-sub">${esc(subtitle)}</p>` : ""}</div>
    ${connPillHtml()}
  </header>`;
}
function tabbarHtml() {
  const items = [["home", "首页", "home"], ["library", "曲库", "disc"], ["search", "搜索", "search"], ["mine", "我的", "user"], ["settings", "设置", "sliders"]];
  return `<nav class="app-tabbar" aria-label="主导航">${items.map(function (item) {
    const active = state.app.tab === item[0];
    return `<button type="button" class="app-tab" data-action="app-tab" data-tab="${item[0]}" aria-current="${active ? "page" : "false"}">${icon(item[2])}<span>${item[1]}</span></button>`;
  }).join("")}</nav>`;
}
function favButtonHtml(track, extraClass) {
  if (!track) return "";
  const on = isFav(track.id);
  return `<button type="button" class="icon-btn app-fav-btn${on ? " is-active" : ""}${extraClass ? " " + extraClass : ""}" data-action="app-toggle-fav" data-track="${track.id}" data-fav-track="${track.id}" aria-label="${on ? "取消收藏" : "收藏"} ${esc(track.title)}" aria-pressed="${on ? "true" : "false"}">${icon(on ? "heart-fill" : "heart")}</button>`;
}
function trackMoreButtonHtml(track) {
  if (!track || !PM.isPcTrack(track) || !state.app.connected) return "";
  return `<button type="button" class="icon-btn app-row-more" data-action="app-track-more" data-track="${track.id}" aria-haspopup="dialog" aria-label="更多操作：${esc(track.title)}">${icon("more")}</button>`;
}
function miniPlayerHtml() {
  const player = state.app.player;
  const track = currentAppTrack();
  if (!track) {
    return `<div class="mini-player is-empty" role="status">
      <span class="mini-cover app-mini-empty" aria-hidden="true">${icon("music")}</span>
      <span class="mini-copy"><strong>尚无播放内容</strong><span>从曲库或搜索里播放一首歌</span></span>
      <button type="button" class="icon-btn mini-play" disabled aria-label="播放（当前没有歌曲）">${icon("play")}</button>
    </div>`;
  }
  return `<div class="mini-player">
    <button type="button" class="mini-open" data-action="app-open-player" aria-label="打开正在播放：${esc(track.title)}">
      <span class="mini-cover">${PM.cover(track)}</span>
      <span class="mini-copy"><strong>${esc(track.title)}</strong><span>${esc(track.artist)}${track.local ? " · 本机" : ""}</span></span>
    </button>
    <button type="button" class="icon-btn mini-play" data-action="app-play-pause" aria-label="${player.playing ? "暂停" : "播放"}">${icon(player.playing ? "pause" : "play")}</button>
    <button type="button" class="icon-btn" data-action="app-next" aria-label="下一首"${PM.canNext("app") ? "" : " disabled"}>${icon("next")}</button>
  </div>`;
}
/* 通用曲目行：所有收藏按钮带 data-fav-track；行带 data-track-row 便于局部同步 */
function appTrackRowHtml(track, options) {
  const opts = options || {};
  const current = currentAppTrack();
  const isCurrent = !!(current && current.id === track.id);
  const context = opts.context || "app-local";
  const showCover = opts.showCover !== false;
  const unavail = unavailableReason(track);
  const subtitle = opts.showAlbum ? track.artist + " · " + track.album : track.artist + (track.local ? " · 本机" : "");
  const lead = showCover
    ? `<span class="mini-cover">${PM.cover(track)}</span>`
    : `<span class="app-track-index">${pad2(opts.index || track.trackNo || 1)}</span>`;
  const more = opts.allowMore ? trackMoreButtonHtml(track) : "";
  const label = "播放 " + track.title + (isCurrent ? "（正在播放）" : "") + (unavail ? "（" + unavail + "）" : "");
  return `<div class="app-track-row${isCurrent ? " is-current" : ""}${unavail ? " is-unavailable" : ""}" data-track-row="${track.id}"${isCurrent ? ` aria-current="true"` : ""}>
    <button type="button" class="app-track-main" data-action="app-play-track" data-track="${track.id}" data-context="${esc(context)}" aria-label="${esc(label)}">
      ${lead}
      <span class="app-track-copy">
        <span class="app-track-title"><strong>${esc(track.title)}</strong>${isCurrent ? `<em class="app-now-badge">${icon("play")}正在播放</em>` : ""}</span>
        <span class="app-track-sub">${unavail ? `<span class="app-unavail-tag">${esc(unavail)}</span>` : ""}${esc(subtitle)}</span>
      </span>
    </button>
    <span class="app-track-duration">${PM.formatTime(track.duration)}</span>
    ${favButtonHtml(track)}
    ${opts.action || ""}
    ${more}
  </div>`;
}
function appTrackListHtml(list, options) {
  const opts = Object.assign({}, options || {});
  return `<div class="app-list-card">${list.map(function (track, index) { return appTrackRowHtml(track, Object.assign({}, opts, { index: index + 1 })); }).join("")}</div>`;
}
function recentAlbumsApp() {
  return PM.albums.slice().sort(function (a, b) { return String(b.added).localeCompare(String(a.added)); }).slice(0, 4);
}

/* ---------- 首页 ---------- */
function homeHtml() {
  const player = state.app.player;
  const track = currentAppTrack();
  const recent = recentAlbumsApp();
  const recentPlayed = state.recent.slice(0, 3).map(function (id) { return PM.getTrack(id); }).filter(Boolean);
  const continueCard = track ? `<div class="continue-card">
    <button type="button" class="continue-main" data-action="app-open-player" aria-label="打开正在播放：${esc(track.title)}">
      ${PM.cover(track)}
      <span class="continue-copy"><span>${track.local ? "本机音乐" : "电脑曲库"}</span><strong>${esc(track.title)}</strong><small>${esc(track.artist)} · ${esc(track.album)}</small></span>
    </button>
    <button type="button" class="continue-play" data-action="app-play-pause" aria-label="${player.playing ? "暂停" : "播放"}">${icon(player.playing ? "pause" : "play")}</button>
  </div>` : "";
  return `${appHeaderHtml("继续聆听", "从上次停下的地方继续")}` + continueCard + `
    <div class="app-section-head"><h2>最近添加</h2><button type="button" data-action="app-tab" data-tab="library" data-source="remote">全部专辑${icon("chev-right")}</button></div>
    <div class="h-scroll">${recent.map(function (album) {
      return `<button type="button" class="app-album-card" data-action="app-open-album" data-album="${album.id}" aria-label="查看专辑 ${esc(album.title)}">${PM.cover(album)}<strong>${esc(album.title)}</strong><span>${esc(album.artist)} · ${album.year}</span></button>`;
    }).join("")}</div>
    <button type="button" class="app-local-entry" data-action="app-go-local" aria-label="查看本机音乐">
      <span class="entry-icon">${icon("smartphone")}</span>
      <span class="entry-copy"><strong>本机音乐</strong><span>扫描并播放手机里的歌，也可以回传电脑</span></span>
      ${icon("chev-right")}
    </button>
    ${state.app.downloads.length ? `<p class="app-note">${icon("download")}<span>已下载 ${state.app.downloads.length} 张专辑，断网也能播放。</span><button type="button" class="linky" data-action="app-go-offline">去离线曲库</button></p>` : ""}
    ${state.app.connected ? "" : `<p class="app-note">${icon("wifi")}<span>未连接电脑：${state.app.downloads.length ? "已下载内容仍可离线播放，" : ""}你也可以听本机音乐。</span></p>`}
    ${recentPlayed.length ? `<div class="app-section-head"><h2>最近播放</h2><button type="button" data-action="app-open-collection" data-collection="recent">全部${icon("chev-right")}</button></div>${appTrackListHtml(recentPlayed, { context: "app-recent", showAlbum: true })}` : ""}`;
}

/* ---------- 曲库 ---------- */
function locateInfo() {
  const player = state.app.player;
  const current = currentAppTrack();
  if (!state.app.connected) return { can: false, current: null, heading: "未连接电脑", reason: "未连接电脑，电脑曲库列表与“定位当前”不可用。" };
  if (!player.queue.length) return { can: false, current: null, heading: "未在播放", reason: "还没有正在播放的歌曲（队列为空）；开始播放后可定位当前曲目。" };
  if (!current) return { can: false, current: null, heading: "未在播放", reason: "还没有正在播放的歌曲，无法定位。" };
  if (current.local) return { can: false, current: current, heading: current.title + " · " + current.artist, reason: "当前播放的是本机歌曲，不在电脑曲库中（《" + current.title + "》）。" };
  if (!PM.isPcTrack(current)) return { can: false, current: current, heading: current.title + " · " + current.artist, reason: "当前曲目不在电脑曲库中，无法定位。" };
  if (!PM.manualOrderTracks().some(function (t) { return t.id === current.id; })) return { can: false, current: current, heading: current.title + " · " + current.artist, reason: "当前曲目尚未出现在电脑曲库列表中，无法定位。" };
  return { can: true, current: current, heading: current.title + " · " + current.artist, reason: "按电脑端自定义顺序只读展示；点按“定位当前”滚动并高亮正在播放的行。" };
}
function locatorBarHtml() {
  const info = locateInfo();
  return `<div class="app-locator-bar" role="region" aria-label="正在播放与定位当前曲目">
    <div class="app-locator-copy">
      <span class="app-locator-kicker">${icon("play")}正在播放：</span>
      <strong>${esc(info.heading)}</strong>
      <span class="app-locator-reason" id="app-locate-reason">${esc(info.reason)}</span>
    </div>
    <button type="button" class="btn btn-secondary btn-sm app-locate-btn" data-action="app-locate-current" aria-describedby="app-locate-reason"${info.can ? "" : " disabled"}>${icon(info.can ? "scan" : "warning")}定位当前</button>
  </div>`;
}
function allTrackRowHtml(track, index) {
  const current = currentAppTrack();
  const isCurrent = !!(current && current.id === track.id);
  const unavail = unavailableReason(track);
  const label = "播放 " + track.title + (isCurrent ? "（正在播放）" : "") + (unavail ? "（" + unavail + "）" : "");
  return `<div class="app-track-row app-all-row${isCurrent ? " is-current" : ""}${unavail ? " is-unavailable" : ""}" role="listitem" data-track-row="${track.id}" data-app-track-id="${track.id}"${isCurrent ? ` data-current-row="app" aria-current="true"` : ""}>
    <button type="button" class="app-track-main" data-action="app-play-track" data-context="app-remote" data-track="${track.id}" aria-label="${esc(label)}">
      <span class="app-track-index">${pad2(index + 1)}</span>
      <span class="app-track-copy">
        <span class="app-track-title"><strong>${esc(track.title)}</strong>${isCurrent ? `<em class="app-now-badge">${icon("play")}正在播放</em>` : ""}</span>
        <span class="app-track-sub">${unavail ? `<span class="app-unavail-tag">${esc(unavail)}</span>` : ""}${esc(track.artist)} · ${esc(track.album)} · ${esc(track.format || "")}</span>
      </span>
    </button>
    <span class="app-track-duration">${PM.formatTime(track.duration)}</span>
    ${favButtonHtml(track)}
    ${trackMoreButtonHtml(track)}
  </div>`;
}
function remoteTracksHtml() {
  const ordered = PM.manualOrderTracks();
  const rows = ordered.map(function (track, index) { return allTrackRowHtml(track, index); }).join("");
  const listBody = rows || `<div class="empty-state app-empty"><span class="empty-icon">${icon("music")}</span><h3>电脑曲库还没有歌曲</h3><p>在电脑端添加音乐文件夹并扫描后，歌曲会按自定义顺序出现在这里；手机端只读展示，不能改序。</p></div>`;
  return `<div class="app-remote-tracks">
    ${locatorBarHtml()}
    <p class="app-list-hint">${icon("info")}<span>共 ${ordered.length} 首 · 与电脑端“所有歌曲”共用自定义顺序。手机端不提供拖拽改序；排序与改序在电脑端完成后同步到这里。</span></p>
    <div class="app-list-card app-all-tracks-card" id="app-all-tracks-list" role="list" aria-label="所有曲目（按电脑自定义顺序）">${listBody}</div>
  </div>`;
}
function remoteAlbumsHtml() {
  const albums = PM.albums.slice().sort(function (a, b) { return String(b.added).localeCompare(String(a.added)); });
  const downloadCount = state.app.downloads.length;
  return `<div class="app-meta-line"><span>${albums.length} 张专辑 · ${PM.tracks.length} 首</span><span>${downloadCount ? "已下载 " + downloadCount + " 张" : "可下载后离线播放"}</span></div>` +
    albums.map(function (album) {
      const downloaded = isAlbumDownloaded(album.id);
      return `<div class="app-album-row">
        <button type="button" class="app-album-open" data-action="app-open-album" data-album="${album.id}" aria-label="查看专辑 ${esc(album.title)}">
          ${PM.cover(album)}
          <span class="app-album-copy"><strong>${esc(album.title)}</strong><span>${esc(album.artist)} · ${album.year} · ${esc(album.genre)}</span></span>
        </button>
        <button type="button" class="app-row-action${downloaded ? " is-done" : ""}" data-action="app-download-album" data-album="${album.id}" aria-label="${downloaded ? "已下载，点击移除离线下载" : "下载专辑到离线"}">${icon(downloaded ? "check" : "download")}</button>
      </div>`;
    }).join("");
}
function remoteLibraryHtml() {
  const app = state.app;
  if (!app.connected) {
    const offlineCount = app.downloads.length;
    return `<div class="empty-state app-empty"><span class="empty-icon">${icon("desktop")}</span><h3>未连接家里的电脑</h3><p>请确认电脑端已打开 personal-music，并与手机处于同一局域网，或都已加入你自建的组网（如 Tailscale）。连接只在你的设备之间建立；项目不设中转服务器，自选组网可能经其中继转发。</p><div style="display:flex; gap:8px; flex-wrap:wrap; justify-content:center">${offlineCount ? `<button type="button" class="btn btn-primary btn-sm" data-action="app-source" data-source="offline">听离线内容（${offlineCount} 张）</button>` : ""}<button type="button" class="btn ${offlineCount ? "btn-secondary" : "btn-primary"} btn-sm" data-action="app-open-pair">连接电脑</button><button type="button" class="btn btn-secondary btn-sm" data-action="app-source" data-source="local">先听本机音乐</button></div>${offlineCount ? `<p class="app-note">${icon("download")}<span>已下载的内容不受连接状态影响；离线时不展示缓存的旧电脑曲库列表。</span></p>` : ""}</div>`;
  }
  const view = app.remoteView === "albums" ? "albums" : "tracks";
  const seg = `<div class="segmented app-remote-seg" role="group" aria-label="电脑曲库显示方式">
    <button type="button" data-action="app-remote-view" data-view="tracks" aria-pressed="${view === "tracks" ? "true" : "false"}">${icon("music")}所有曲目<span class="app-seg-count">${PM.tracks.length}</span></button>
    <button type="button" data-action="app-remote-view" data-view="albums" aria-pressed="${view === "albums" ? "true" : "false"}">${icon("disc")}专辑<span class="app-seg-count">${PM.albums.length}</span></button>
  </div>`;
  return seg + (view === "tracks" ? remoteTracksHtml() : `<div class="app-remote-albums">${remoteAlbumsHtml()}</div>`);
}
function offlineLibraryHtml() {
  const app = state.app;
  const downloaded = app.downloads.map(function (id) { return PM.albumsById.get(id); }).filter(Boolean);
  if (!downloaded.length) {
    return `<div class="empty-state app-empty"><span class="empty-icon">${icon("download")}</span><h3>还没有离线内容</h3><p>在“电脑曲库”下载专辑后，断网也能在这里播放。下载只保存在这台手机上。</p><div style="display:flex; gap:8px; flex-wrap:wrap; justify-content:center"><button type="button" class="btn btn-primary btn-sm" data-action="app-source" data-source="remote">去电脑曲库</button></div></div>`;
  }
  return `<div class="app-meta-line"><span>${downloaded.length} 张专辑 · ${downloaded.reduce(function (sum, album) { return sum + album.trackObjs.length; }, 0)} 首</span><span>${app.connected ? "已下载" : "断网可听"}</span></div>` +
    downloaded.map(function (album) {
      return `<div class="app-album-row">
        <button type="button" class="app-album-open" data-action="app-open-album" data-album="${album.id}" aria-label="查看离线专辑 ${esc(album.title)}">
          ${PM.cover(album)}
          <span class="app-album-copy"><strong>${esc(album.title)}</strong><span>${esc(album.artist)} · ${album.year} · 已下载</span></span>
        </button>
        <button type="button" class="app-row-action is-done" data-action="app-download-album" data-album="${album.id}" aria-label="已下载，点击移除离线下载">${icon("check")}</button>
      </div>`;
    }).join("");
}
function localLibraryHtml() {
  const app = state.app;
  if (!app.localPermission) {
    return `<div class="app-permission-card"><span class="app-permission-icon">${icon("music")}</span><h2>允许访问本机音乐？</h2><p>用于扫描并播放手机里的音频。不会自动上传；只有你主动选择上传时，音乐才会回传电脑。</p><button type="button" class="btn btn-primary" data-action="app-grant-local">允许访问</button><button type="button" class="small-link" data-action="app-source" data-source="remote">暂不，继续听电脑曲库</button></div>`;
  }
  const uploadCount = app.uploads.length;
  const list = PM.localTracks.map(function (track) {
    const action = app.connected ? `<button type="button" class="app-row-action" data-action="app-add-upload" data-track="${track.id}" aria-label="上传 ${esc(track.title)} 到电脑">${icon("upload")}</button>` : "";
    return appTrackRowHtml(track, { context: "app-local", showCover: true, action: action });
  }).join("");
  return `<div class="app-local-head"><p>${PM.localTracks.length} 首 · 已授权访问本机音频</p><button type="button" class="btn btn-secondary btn-sm" data-action="app-open-upload">${icon("upload")}上传队列${uploadCount ? `<span class="badge accent">${uploadCount}</span>` : ""}</button></div>` +
    (app.connected ? "" : `<p class="app-note">${icon("wifi")}<span>连接电脑后可把本机音乐回传；现在仍可正常播放本机歌曲。上传只发往你已配对的电脑，项目不设中转服务器。</span></p>`) +
    `<div class="app-list-card">${list}</div>`;
}
function libraryHtml() {
  const source = state.app.source;
  return appHeaderHtml("曲库", "电脑曲库、离线内容与本机音乐") +
    `<div class="app-source-switch" role="group" aria-label="曲库来源"><button type="button" data-action="app-source" data-source="remote" aria-pressed="${source === "remote" ? "true" : "false"}">电脑曲库</button><button type="button" data-action="app-source" data-source="offline" aria-pressed="${source === "offline" ? "true" : "false"}">离线可听${state.app.downloads.length ? `<span class="badge accent">${state.app.downloads.length}</span>` : ""}</button><button type="button" data-action="app-source" data-source="local" aria-pressed="${source === "local" ? "true" : "false"}">本机音乐</button></div>` +
    (source === "local" ? localLibraryHtml() : source === "offline" ? offlineLibraryHtml() : remoteLibraryHtml());
}

/* ---------- 我的（收藏 / 歌单 / 最近播放） ---------- */
function favoritesApp() {
  return Array.from(state.favorites).map(function (id) { return PM.getTrack(id); }).filter(Boolean);
}
function recentApp() {
  return state.recent.map(function (id) { return PM.getTrack(id); }).filter(Boolean);
}
function playlistMenuItemsHtml(playlist) {
  const connected = state.app.connected;
  const dis = connected ? "" : " disabled";
  return `<button type="button" role="menuitem" class="app-inline-menu-item" data-action="app-playlist-edit" data-playlist="${playlist.id}"${dis}>${icon("edit")}<span class="app-menu-copy"><strong>编辑歌单信息</strong><span>修改名称与描述</span></span></button>` +
    `<button type="button" role="menuitem" class="app-inline-menu-item" data-action="app-playlist-add-open" data-playlist="${playlist.id}"${dis}>${icon("plus")}<span class="app-menu-copy"><strong>添加歌曲</strong><span>从电脑曲库多选，按选择顺序追加</span></span></button>` +
    `<button type="button" role="menuitem" class="app-inline-menu-item is-danger" data-action="app-delete-playlist" data-playlist="${playlist.id}"${dis}>${icon("trash")}<span class="app-menu-copy"><strong>删除歌单</strong><span>只删歌单，不删除音频、收藏、下载或播放队列</span></span></button>` +
    (connected ? "" : `<p class="app-menu-note">${icon("wifi")}<span>离线只读：连接电脑后可编辑歌单。</span></p>`);
}
function mineHtml() {
  const favorites = favoritesApp();
  const recent = recentApp();
  const connected = state.app.connected;
  const favRows = favorites.length
    ? appTrackListHtml(favorites.slice(0, 3), { context: "app-favorites", showAlbum: true })
    : `<div class="app-empty-inline">${icon("heart")}<span>还没有收藏歌曲。在播放器或列表里点按红心，歌曲会出现在这里。</span></div>`;
  const recentRows = recent.length
    ? appTrackListHtml(recent.slice(0, 3), { context: "app-recent", showAlbum: true })
    : `<div class="app-empty-inline">${icon("clock")}<span>还没有最近播放；从曲库或搜索播放一首歌试试。</span></div>`;
  const playlistRows = PM.playlists.map(function (playlist) {
    const first = PM.getTrack(playlist.trackIds[0]);
    const menuOpen = !state.app.modal && !!(state.app.playlistMenuOpen && state.app.playlistId === playlist.id);
    const menuBtn = connected && !state.app.modal ? `<button type="button" class="icon-btn app-playlist-more" data-action="app-toggle-playlist-menu" data-playlist="${playlist.id}" aria-haspopup="menu" aria-expanded="${menuOpen ? "true" : "false"}" aria-label="歌单操作：${esc(playlist.name)}">${icon("more")}</button>` : "";
    return `<div class="app-playlist-row-wrap${menuOpen ? " is-menu-open" : ""}">
      <div class="app-playlist-row">
        <button type="button" class="app-playlist-open" data-action="app-open-playlist" data-playlist="${playlist.id}" aria-label="打开歌单 ${esc(playlist.name)}">
          <span class="mini-cover">${first ? PM.cover(first) : `<span class="app-cover-empty" aria-hidden="true">${icon("music")}</span>`}</span>
          <span class="app-playlist-copy"><strong>${esc(playlist.name)}</strong><span>${playlist.trackIds.length} 首 · ${playlist.description ? esc(playlist.description) : "还没有描述"}</span></span>
          ${icon("chev-right")}
        </button>
        ${menuBtn}
      </div>
      ${menuOpen ? `<div class="app-inline-menu" role="menu" aria-label="${esc(playlist.name)} 的歌单操作">${playlistMenuItemsHtml(playlist)}</div>` : ""}
    </div>`;
  }).join("");
  const playlistEmpty = `<div class="app-empty-inline">${icon("list-music")}<span>还没有歌单。在播放队列点“存为歌单”，或在电脑端创建后会同步到这里。</span></div>`;
  return `${appHeaderHtml("我的", "收藏、歌单与最近播放")}` +
    `<div class="app-section-head"><h2>收藏</h2><button type="button" data-action="app-open-collection" data-collection="favorites">全部 ${favorites.length} 首${icon("chev-right")}</button></div>${favRows}` +
    `<div class="app-section-head"><h2>歌单</h2><span class="text-muted" style="font-size:11px">${PM.playlists.length} 个</span></div>` +
    (connected ? "" : `<p class="app-offline-readonly-note" role="note">${icon("wifi")}<span>离线只读：连接电脑后可编辑歌单。当前显示缓存的歌单内容。</span></p>`) +
    `<div class="app-list-card app-playlist-card">${playlistRows || playlistEmpty}</div>` +
    `<div class="app-section-head"><h2>最近播放</h2><button type="button" data-action="app-open-collection" data-collection="recent">全部 ${recent.length} 首${icon("chev-right")}</button></div>${recentRows}`;
}

/* ---------- 搜索 ---------- */
function searchHtml() {
  const query = state.app.search;
  const q = query.trim();
  const result = PM.appSearchMatches();
  const form = `<form class="app-search-form" data-form="app-search" role="search">
    <div class="search-input-wrap">${icon("search")}<input class="input" id="app-search-input" type="search" name="q" value="${esc(query)}" placeholder="歌曲、专辑或艺术家" aria-label="搜索歌曲、专辑或艺术家" autocomplete="off" enterkeyhint="search"></div>
    <button type="submit" class="btn btn-primary" aria-label="搜索">${icon("search")}</button>
  </form>`;
  const suggestions = ["夜间", "雨停之前", "爵士"].map(function (word) { return `<button type="button" data-action="app-search-suggest" data-query="${word}">${word}</button>`; }).join("");
  let resultHtml = "";
  if (!q) {
    resultHtml = `<div class="empty-state app-empty"><span class="empty-icon">${icon("search")}</span><h3>搜点什么</h3><p>按回车搜索歌曲、专辑、艺术家或流派。搜索范围：${state.app.connected ? "电脑曲库" : "电脑未连接"}${state.app.localPermission ? " 与本机音乐" : ""}。离线时只能搜到已下载的专辑和已授权的本机音乐。</p><div class="app-search-suggestions">${suggestions}</div></div>`;
  } else if (!result.tracks.length && !result.albums.length) {
    resultHtml = `<div class="empty-state app-empty"><span class="empty-icon">${icon("search")}</span><h3>没有找到 “${esc(q)}”</h3><p>换一个关键词试试。电脑曲库只会在已连接时参与搜索；离线时只搜索已下载的专辑；本机音乐需要先允许访问。</p><button type="button" class="btn btn-secondary btn-sm" data-action="app-clear-search">清除搜索</button></div>`;
  } else {
    const pcCount = result.tracks.filter(function (t) { return !t.local; }).length;
    const trackSection = result.tracks.length ? `<div class="app-section-head"><h2>歌曲</h2><span class="text-muted" style="font-size:11px">${result.tracks.length} 首${pcCount ? " · " + pcCount + " 首来自电脑" : ""}</span></div>${appTrackListHtml(result.tracks, { context: "app-search", showAlbum: true, allowMore: true })}` : "";
    const albumSection = result.albums.length ? `<div class="app-section-head"><h2>专辑</h2><span class="text-muted" style="font-size:11px">${result.albums.length} 张</span></div><div class="h-scroll">${result.albums.map(function (album) { return `<button type="button" class="app-album-card" data-action="app-open-album" data-album="${album.id}" aria-label="查看专辑 ${esc(album.title)}">${PM.cover(album)}<strong>${esc(album.title)}</strong><span>${esc(album.artist)} · ${album.year}</span></button>`; }).join("")}</div>` : "";
    resultHtml = `<p class="app-search-hint">“${esc(q)}” 的搜索结果 · ${result.tracks.length} 首歌曲、${result.albums.length} 张专辑${pcCount ? "；电脑曲库歌曲可在行尾“…”编辑歌曲信息" : ""}</p>${trackSection}${albumSection}`;
  }
  return appHeaderHtml("搜索", state.app.connected ? "搜索电脑曲库与本机音乐" : "搜索已下载曲目与本机音乐") + form + resultHtml;
}

/* ---------- 设置 ---------- */
function switchRow(action, option, value, label) {
  return `<div class="settings-row"><div class="row-label"><strong>${label[0]}</strong><span class="desc">${label[1]}</span></div><button type="button" class="switch" role="switch" aria-checked="${value ? "true" : "false"}" aria-label="${label[0]}" data-action="${action}" ${option ? `data-option="${option}"` : ""}></button></div>`;
}
function updateCardHtml() {
  const u = state.update;
  const status = PM.updateStatusText();
  const tone = status.tone || "idle";
  const checking = u.status === "checking";
  const found = u.status === "found";
  const notes = u.releaseNotes || u.notes || ("新版本 v" + u.foundVersion + "（演示）：播放模式合并为四选一、歌单可从队列创建并编辑、App 支持在线编辑歌曲标签，以及更完整的隐私说明与更新流程。实际发布说明以 GitHub Release 为准。");
  const showReleasesLink = found || u.status === "failed" || u.status === "rate_limited" || u.status === "no_release" || u.status === "no_asset";
  const scenarios = [["found", "发现新版本（有本平台安装包）"], ["latest", "已是最新版本"], ["newer", "当前版本较新"], ["no_release", "暂无正式发布（无 Release）"], ["no_asset", "有稳定版但无本平台安装包"], ["failed", "检查失败（网络错误/超时）"], ["rate_limited", "被 GitHub 限流（403 / 429）"]];
  const options = scenarios.map(function (pair) { return `<option value="${pair[0]}"${u.demoScenario === pair[0] ? " selected" : ""}>${pair[1]}</option>`; }).join("");
  const releasesLink = found
    ? `<a class="btn btn-primary btn-sm update-link" href="${esc(RELEASES_URL)}" target="_blank" rel="noopener noreferrer">${icon("external")}前往 GitHub 下载</a>`
    : showReleasesLink ? `<a class="btn btn-secondary btn-sm update-link" href="${esc(RELEASES_URL)}" target="_blank" rel="noopener noreferrer">${icon("external")}打开 Releases 页面</a>` : "";
  const foundBlock = found ? `<div class="app-release-found">
      <strong>发现新版本 v${esc(u.foundVersion)}</strong>
      <p class="release-notes">${esc(notes)}</p>
      <p class="update-download-note">将打开系统浏览器中的 GitHub Releases 页面；应用（包括正式版）不会自动下载或安装更新。</p>
    </div>` : "";
  const lastChecked = PM.formatDateTime(u.lastCheckedAt);
  return `<section class="update-card" aria-labelledby="app-update-title">
    <div class="update-card-head">
      <div class="update-version" id="app-update-title">更新 <small>当前 v${esc(state.version)}（构建 ${esc(state.build)}）</small></div>
      <div class="app-update-auto">
        <span class="app-update-auto-label" id="app-update-auto-label">自动检查更新</span>
        <button type="button" class="switch" role="switch" aria-checked="${u.autoCheckEnabled ? "true" : "false"}" aria-labelledby="app-update-auto-label" data-action="update-toggle-auto"></button>
      </div>
    </div>
    <p class="app-update-auto-desc">${u.autoCheckEnabled ? "启动稳定运行约 15 秒后自动检查，最多每 24 小时一次；发现新版只提醒一次。" : "自动检查已关闭：不再自动发起请求，仍可随时手动检查。"}仅通过 HTTPS 访问固定的 GitHub Releases API。</p>
    <div class="update-status is-${esc(tone)}" id="app-update-status" data-update-status role="status" aria-live="polite"${checking ? ` aria-busy="true"` : ""}>
      ${icon(updateToneIcon(tone))}
      <div><strong>${esc(status.label)}</strong><span>${esc(status.detail)}</span></div>
    </div>
    ${foundBlock}
    <div class="update-actions">
      <button type="button" class="btn btn-secondary btn-sm" data-action="update-check"${checking ? " disabled" : ""}>${icon("scan")}${checking ? "检查中…" : "检查更新"}</button>
      ${releasesLink}
    </div>
    <p class="update-last">上次检查：${esc(lastChecked)}${u.lastAutoCheckFailed ? " · 上次自动检查未成功" : ""}</p>
    ${u.lastAutoCheckFailed && u.status !== "failed" ? `<p class="update-fail-note">${icon("warning")}上次自动检查未成功，但未打断播放；可手动重试或打开 Releases 页面。</p>` : ""}
    <p class="app-update-boundary">${icon("info")}<span>原型演示：更新检查、下载与安装均为界面状态模拟，不访问 GitHub API、不下载或安装更新。只有点击上方的 Releases 链接才会由系统浏览器打开外部页面。</span></p>
    <details class="demo-details">
      <summary>原型演示条件</summary>
      <label class="update-demo" for="app-update-scenario"><span>检查结果</span><select id="app-update-scenario" data-change="update-demo-scenario" aria-label="原型演示：更新检查结果">${options}</select></label>
      <p class="app-demo-hint">仅用于原型验收不同状态，不会发起真实请求；场景在下次检查时生效。</p>
    </details>
  </section>`;
}
function aboutDocEntriesHtml() {
  const docs = PM.aboutDocs || {};
  const order = [["learning", "book"], ["disclaimer", "shield"], ["privacy", "lock"], ["licenses", "info"]];
  return order.map(function (pair) {
    const doc = docs[pair[0]];
    if (!doc) return "";
    return `<button type="button" class="app-doc-entry" data-action="about-open-doc" data-doc="${pair[0]}" aria-haspopup="dialog">
      <span class="app-doc-icon" aria-hidden="true">${icon(pair[1])}</span>
      <span class="app-doc-copy"><strong>${esc(doc.title)}</strong><span>${esc(doc.subtitle || "")}</span></span>
      ${icon("chev-right")}
    </button>`;
  }).join("");
}
function aboutSectionHtml() {
  return `<div class="settings-group app-about-group">
    <h2 class="settings-group-title">关于</h2>
    <div class="settings-card app-about-card">
      <div class="app-about-head">
        <span class="app-about-logo" aria-hidden="true"><span class="brand-mark"><i></i><i></i><i></i></span></span>
        <div class="app-about-heading">
          <strong>personal-music</strong>
          <span>版本 ${esc(state.version)}（开发构建）· 构建 ${esc(state.build)} · Android</span>
          <div class="app-about-badges"><span class="badge outline">开发构建</span><span class="badge">原型演示</span><span class="badge">非正式安装包</span></div>
        </div>
      </div>
      <p class="app-about-intro">个人使用、本地优先的跨平台音乐播放器。音频与曲库保存在本机；更新检查、在线歌词与自选组网会按隐私说明访问外部服务。</p>
      <p class="app-about-gate">${icon("info")}<span>仓库当前尚无 LICENSE 与 Release：许可待确定，发布前门禁与第三方声明见下方“开源许可与第三方声明”。本原型不宣称已开源或已发布。</span></p>
    </div>
    ${updateCardHtml()}
    <div class="settings-card app-doc-list" aria-label="声明、隐私与许可">${aboutDocEntriesHtml()}</div>
    <div class="settings-card app-about-links">
      <a class="settings-row app-repo-link" href="${esc(REPO_URL)}" target="_blank" rel="noopener noreferrer">
        <span class="row-label"><strong>源代码仓库（GitHub）</strong><span class="desc">github.com/a845742985/personal-music · 打开系统浏览器；仓库当前尚无 LICENSE 与 Release</span></span>
        <span class="row-end">${icon("external")}</span>
      </a>
    </div>
    <p class="app-about-boundary">${icon("shield")}<span>原型边界：不发起真实网络请求、不写文件、不播放真实音频；标签、上传与更新流程均为内存状态演示。点击 Releases 或仓库链接会交给系统浏览器打开，原型自身不会自动下载、安装或写入标签。</span></p>
  </div>`;
}
function settingsHtml() {
  const app = state.app;
  const eq = PM.eqCurrentName() + " · " + PM.eqModeLabels[state.eq.mode];
  const uploadCount = app.uploads.length;
  const formats = ["MP3", "FLAC", "WAV", "M4A / AAC", "ALAC", "AIFF", "APE", "Opus", "WMA", "WavPack", "DSF", "CUE"];
  return appHeaderHtml("设置", "连接、播放、下载与外观") +
    `<div class="settings-group"><h2 class="settings-group-title">连接与隐私</h2><div class="settings-card">
      <button type="button" class="settings-row" data-action="app-open-pair"><div class="row-label"><strong>电脑连接</strong><span class="desc">${app.connected ? "家里的电脑 · 局域网在线（演示）" : "未连接 · 点击扫码或手动输入地址"}</span></div><span class="row-end"><span class="status-dot${app.connected ? "" : " is-off"}"></span>${app.connected ? "在线" : "离线"}${icon("chev-right")}</span></button>
      <div class="settings-row"><div class="row-label"><strong>数据与外部服务</strong><span class="desc">音频与曲库保存在本机；更新检查、在线歌词与自选组网会按隐私说明访问外部服务。项目不设中转服务器，自选组网可能经其中继转发。完整说明见下方“关于 → 隐私说明”。</span></div></div>
    </div></div>` +
    `<div class="settings-group"><h2 class="settings-group-title">播放</h2><div class="settings-card">
      <button type="button" class="settings-row" data-action="app-open-eq"><div class="row-label"><strong>音效</strong><span class="desc">与电脑共享同一套 EQ 预设。</span></div><span class="row-end">${esc(eq)}${icon("chev-right")}</span></button>
      ${switchRow("app-toggle-option", "backgroundPlay", state.options.backgroundPlay, ["后台播放", "切到后台后继续播放，通知栏与锁屏可控制"])}
      <div class="settings-row"><div class="row-label"><strong>音频输出</strong><span class="desc">由手机系统接管扬声器、有线耳机与蓝牙设备；App 不展示或更改电脑的输出设备。</span></div><div class="row-end">系统接管</div></div>
    </div></div>` +
    `<div class="settings-group"><h2 class="settings-group-title">下载与缓存</h2><div class="settings-card">
      ${switchRow("app-toggle-option", "wifiOnly", state.options.wifiOnly, ["仅 Wi-Fi 下载", "避免使用移动数据下载离线音乐"])}
      <div class="settings-row"><div class="row-label"><strong>缓存上限</strong><span class="desc">在线播放时自动缓存的临时空间</span></div><span class="row-end"><button type="button" class="btn btn-ghost btn-sm" data-action="app-cycle-cache" aria-label="切换缓存上限，当前 ${esc(state.cacheLimit)}">${esc(state.cacheLimit)}${icon("chev-right")}</button></span></div>
      <div class="settings-row"><div class="row-label"><strong>离线下载</strong><span class="desc">已下载的专辑可以在无网络时播放</span></div><div class="row-end">${app.downloads.length} 张</div></div>
    </div></div>` +
    `<div class="settings-group"><h2 class="settings-group-title">本机音乐</h2><div class="settings-card">
      <button type="button" class="settings-row" data-action="app-go-local"><div class="row-label"><strong>本机音乐访问</strong><span class="desc">${app.localPermission ? "已授权 · 可扫描并播放 " + PM.localTracks.length + " 首歌曲" : "未授权 · 在曲库中允许访问"}</span></div><span class="row-end">${app.localPermission ? "已授权" : "去授权"}${icon("chev-right")}</span></button>
      <button type="button" class="settings-row" data-action="app-open-upload"><div class="row-label"><strong>上传队列</strong><span class="desc">本机音乐回传电脑；分块传输与断点续传，只发往你已配对的电脑</span></div><span class="row-end">${uploadCount ? uploadCount + " 首" : "0 首"}${icon("chev-right")}</span></button>
      <div class="settings-row app-dir-row"><div class="row-label"><strong>上传音乐保存目录（电脑端）</strong><span class="desc">手机上传的歌曲会保存到电脑上的这个目录；可在电脑端“设置 → 媒体库”更改。目录在任务开始时固定，更改仅影响新任务。</span><code class="app-dir-path">${esc(state.pc.uploadDir || "尚未设置")}</code></div></div>
    </div></div>` +
    `<div class="settings-group"><h2 class="settings-group-title">外观</h2><div class="settings-card">
      ${switchRow("app-toggle-theme", "", state.theme === "light", ["浅色外观", "关闭则使用深色主题；桌面端与 App 共用同一偏好"])}
    </div></div>` +
    aboutSectionHtml() +
    `<p class="app-note">${icon("lock")}<span>无需账号 · 设置保存在本机。项目不设中转服务器；外网访问可自行组网（如 Tailscale）或自建 HTTPS，流量可能经所选服务或中继转发。</span></p>`;
}

/* ---------- 正在播放 ---------- */
function appPlayerEmptyHtml() {
  return `<div class="app-player app-player-empty" data-app-scroll>
    <div class="app-player-inner">
      <div class="player-top">
        <button type="button" class="icon-btn" data-action="app-close-player" aria-label="返回上一页">${icon("chev-down")}</button>
        <div class="player-top-copy"><span>正在播放</span><strong>尚无播放内容</strong></div>
        <span class="player-top-spacer" aria-hidden="true"></span>
      </div>
      <div class="empty-state app-empty app-player-empty-state">
        <span class="empty-icon">${icon("music")}</span><h3>当前没有正在播放的歌曲</h3>
        <p>队列为空或尚未选择歌曲。回到曲库或搜索，播放一首歌后会出现在这里。</p>
        <button type="button" class="btn btn-primary" data-action="app-close-player">返回曲库</button>
      </div>
    </div>
  </div>`;
}
function appPlayerHtml() {
  const player = state.app.player;
  const track = currentAppTrack();
  if (!track) return appPlayerEmptyHtml();
  const duration = track.duration || 1;
  const progress = Math.max(0, Math.min(duration, player.progress));
  const on = isFav(track.id);
  const downloaded = track.albumId ? isAlbumDownloaded(track.albumId) : false;
  const lines = PM.parseLrc(track.lyrics).filter(function (line) { return line.text; });
  const hasLyrics = lines.length > 0;
  const sourceLabel = track.local ? "本机音乐" : "电脑曲库";
  const modeKey = PM.playMode("app");
  const modeDef = PM.playModes[modeKey] || PM.playModes.sequential;
  const unavail = unavailableReason(track);
  const isPc = PM.isPcTrack(track);
  const canEdit = isPc && state.app.connected;
  const lyricsBlock = hasLyrics
    ? `<div class="player-lyrics" data-lyrics="app" data-active-lyric="-1">${lines.map(function (line) { return `<p class="lyric-line" data-lyric-time="${line.time}">${esc(line.text)}</p>`; }).join("")}</div>`
    : `<div class="player-lyrics-empty"><span>暂无歌词</span>${state.app.connected ? `<button type="button" data-action="app-match-lyrics" data-track="${track.id}">在线匹配</button>` : `<span class="app-player-nolyrics">连接电脑后可在线匹配</span>`}</div>${state.app.connected ? `<p class="player-lyrics-privacy">将把歌曲标题、艺人、专辑与时长发送给 LRCLIB，仅点击匹配时发生。</p>` : ""}`;
  const fourthAction = track.local
    ? `<button type="button" class="player-action" data-action="app-add-upload-current">${icon("upload")}<span>上传</span></button>`
    : canEdit
      ? `<button type="button" class="player-action" data-action="app-open-tag" data-track="${track.id}" aria-haspopup="dialog" aria-label="编辑歌曲信息：${esc(track.title)}">${icon("edit")}<span>编辑</span></button>`
      : `<button type="button" class="player-action" data-action="app-download-current">${icon(downloaded ? "check" : "download")}<span>${downloaded ? "已下载" : "下载"}</span></button>`;
  return `<div class="app-player" data-app-scroll style="--p1:${track.colors[0]};--p2:${track.colors[1]}">
    <div class="app-player-inner">
      <div class="player-top">
        <button type="button" class="icon-btn" data-action="app-close-player" aria-label="返回上一页">${icon("chev-down")}</button>
        <div class="player-top-copy"><span>正在播放</span><strong>来自${sourceLabel}</strong></div>
        <span class="player-top-spacer" aria-hidden="true"></span>
      </div>
      <div class="player-cover-wrap"><div class="player-cover">${PM.cover(track)}</div></div>
      <div class="player-title-row"><div><h2>${esc(track.title)}</h2><p>${esc(track.artist)} · ${esc(track.album)}</p></div><button type="button" class="icon-btn app-player-fav${on ? " is-active" : ""}" data-action="app-toggle-fav" data-track="${track.id}" data-fav-track="${track.id}" aria-label="${on ? "取消收藏" : "收藏"} ${esc(track.title)}" aria-pressed="${on ? "true" : "false"}">${icon(on ? "heart-fill" : "heart")}</button></div>
      <div class="player-format-row"><span class="badge">${esc(track.format || "")}</span>${track.local ? `<span class="badge">本机</span>` : ""}${downloaded && !track.local ? `<span class="badge">已下载 · 离线可听</span>` : ""}${track.missing ? `<span class="badge app-badge-danger">文件不可用</span>` : ""}${unavail && !track.missing ? `<span class="badge app-badge-danger">${esc(unavail)}</span>` : ""}</div>
      ${unavail ? `<p class="player-unavail-note" role="note">${icon("wifi")}<span>${esc(unavail)}：${track.local ? "该本机文件当前不可用。" : "未连接电脑且没有这张专辑的离线下载，无法播放；连接电脑后可直接播放，或在专辑页下载到离线。"}</span></p>` : ""}
      <div class="player-progress-row">
        <span class="player-time" data-time="app-cur">${PM.formatTime(progress)}</span>
        <input class="range" type="range" data-range="app-seek" min="0" max="${duration}" step="1" value="${Math.floor(progress)}" style="--val:${PM.rangePct(progress, 0, duration)}%" aria-label="播放进度">
        <span class="player-time right" data-time="app-dur">${PM.formatTime(duration)}</span>
      </div>
      <div class="player-controls player-controls-v02">
        <button type="button" class="icon-btn" data-action="app-prev" aria-label="上一首"${PM.canPrev("app") ? "" : " disabled"}>${icon("prev")}</button>
        <button type="button" class="player-play" data-action="app-play-pause" aria-label="${player.playing ? "暂停" : "播放"}"${unavail ? " disabled" : ""}>${icon(player.playing ? "pause" : "play")}</button>
        <button type="button" class="icon-btn" data-action="app-next" aria-label="下一首"${PM.canNext("app") ? "" : " disabled"}>${icon("next")}</button>
      </div>
      <div class="player-mode-row">
        <button type="button" class="app-mode-btn" data-action="app-open-play-mode" aria-haspopup="dialog" aria-label="播放模式：${esc(modeDef.label)}，点击更改">${icon(modeDef.icon)}<span>${esc(modeDef.label)}</span>${icon("chev-down")}</button>
      </div>
      <div class="player-actions">
        <button type="button" class="player-action" data-action="app-open-eq">${icon("sliders")}<span>音效</span></button>
        <button type="button" class="player-action" data-action="app-open-lyrics">${icon("lyrics")}<span>歌词</span></button>
        <button type="button" class="player-action" data-action="app-open-queue">${icon("list-music")}<span>队列</span></button>
        ${fourthAction}
      </div>
      <div class="player-lyrics-card">
        <div class="player-lyrics-head"><span>歌词 · ${hasLyrics ? esc(PM.lyricsSourceText(track)) : "暂无歌词"}</span><button type="button" data-action="app-open-lyrics">查看全部${icon("chev-right")}</button></div>
        ${lyricsBlock}
      </div>
    </div>
  </div>`;
}

/* ---------- 弹层：音效 / 专辑 / 队列 / 配对 ---------- */
function eqSheetHtml() {
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-eq-title" data-dialog="true">
    <div class="app-sheet sheet-eq">
      <div class="sheet-grabber"></div>
      <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-eq-title">音效</h2><p>与电脑共用同一套预设与参数；音效不会改变电脑的输出设备</p></div><button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭音效设置" data-autofocus>${icon("x")}</button></div>
      <div class="sheet-body">${PM.eqMarkup("app")}</div>
      <div class="sheet-actions"><button type="button" class="btn btn-secondary" data-action="eq-reset">${icon("scan")}恢复默认</button><button type="button" class="btn btn-primary" data-action="app-close-modal">完成</button></div>
    </div>
  </div>`;
}
function albumSheetHtml() {
  const album = PM.albumsById.get(state.app.albumId);
  if (!album) return "";
  const downloaded = isAlbumDownloaded(album.id);
  const playable = state.app.connected || downloaded;
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-album-title" data-dialog="true">
    <div class="app-sheet sheet-album">
      <div class="sheet-grabber"></div>
      <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-album-title">专辑</h2><p>${album.trackObjs.length} 首 · ${downloaded ? "已下载到离线" : state.app.connected ? "可在线播放或下载" : "离线未下载"}</p></div><button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭专辑详情" data-autofocus>${icon("x")}</button></div>
      <div class="sheet-body">
        <div class="album-sheet-top">
          ${PM.cover(album)}
          <div class="album-sheet-copy"><h2>${esc(album.title)}</h2><p>${esc(album.artist)} · ${album.year}</p><div class="album-sheet-meta"><span class="badge">${esc(album.format)}</span><span class="badge">${esc(album.genre)}</span><span class="badge">${album.trackObjs.length} 首</span></div></div>
        </div>
        <div class="album-sheet-actions">
          <button type="button" class="btn btn-primary" data-action="app-play-album" data-album="${album.id}" ${playable ? "" : "disabled"}>${icon("play")}播放全部</button>
          <button type="button" class="btn btn-secondary" data-action="app-download-album" data-album="${album.id}" aria-label="${downloaded ? "移除离线下载" : state.app.connected ? "下载到离线" : "连接电脑后可下载"}" ${downloaded || state.app.connected ? "" : "disabled"}>${icon(downloaded ? "check" : "download")}${downloaded ? "已下载" : state.app.connected ? "下载" : "需连接电脑"}</button>
        </div>
        ${playable ? "" : `<p class="app-note">${icon("wifi")}<span>未连接电脑，这张专辑也没有离线下载；连接后可播放或下载。</span></p>`}
        <div class="sheet-section-label">曲目</div>
        ${appTrackListHtml(album.trackObjs, { context: "app-album:" + album.id, showCover: false })}
      </div>
    </div>
  </div>`;
}
function queueSheetHtml() {
  const player = state.app.player;
  const queue = player.queue;
  const connected = state.app.connected;
  const uniqueTracks = [];
  const seen = {};
  queue.forEach(function (id) { const track = PM.getTrack(id); if (track && !seen[id]) { seen[id] = true; uniqueTracks.push(track); } });
  const localCount = uniqueTracks.filter(function (t) { return t.local; }).length;
  const pcCount = uniqueTracks.filter(function (t) { return !t.local; }).length;
  const canSave = connected && queue.length > 0;
  const canClear = queue.length > 1;
  const items = queue.map(function (id, index) {
    const track = PM.getTrack(id);
    if (!track) return "";
    const isCurrent = queue.length > 0 && index === player.index;
    const unavail = unavailableReason(track);
    return `<div class="queue-row${isCurrent ? " is-current" : ""}" data-track-row="${track.id}">
      <button type="button" class="queue-item${isCurrent ? " is-current" : ""}" data-action="app-play-queue-index" data-index="${index}" aria-label="${isCurrent ? "正在播放 " : "播放 "}${esc(track.title)}${unavail ? "（" + esc(unavail) + "）" : ""}">
        <span class="mini-cover">${PM.cover(track)}</span>
        <span class="queue-item-copy"><strong>${esc(track.title)}${isCurrent ? ` <em class="app-queue-now">正在播放</em>` : ""}</strong><span>${esc(track.artist)} · ${PM.formatTime(track.duration)}${track.local ? " · 本机" : ""}${unavail ? ` · <span class="app-unavail-inline">${esc(unavail)}</span>` : ""}</span></span>
      </button>
      <div class="queue-tools">
        <button type="button" class="icon-btn queue-tool" data-action="app-queue-up" data-index="${index}" data-track="${id}" aria-label="上移 ${esc(track.title)}"${index === 0 ? " disabled" : ""}>${icon("chev-up")}</button>
        <button type="button" class="icon-btn queue-tool" data-action="app-queue-down" data-index="${index}" data-track="${id}" aria-label="下移 ${esc(track.title)}"${index === queue.length - 1 ? " disabled" : ""}>${icon("chev-down")}</button>
        <button type="button" class="icon-btn queue-tool" data-action="app-queue-remove" data-index="${index}" data-track="${id}" aria-label="从队列移除 ${esc(track.title)}">${icon("trash")}</button>
      </div>
    </div>`;
  }).join("");
  const hints = [];
  if (!queue.length) hints.push("队列为空：存为歌单与清空队列均已禁用。从曲库、专辑或歌单开始播放后，歌曲会进入这里。");
  if (!connected) hints.push("“存为歌单”已禁用：连接电脑后可保存；连接电脑后可存为歌单（离线仍可清空队列）。");
  if (queue.length && !canClear) hints.push("队列仅剩当前歌曲：清空不会改变任何内容，因此已禁用。");
  if (connected && queue.length && localCount > 0) {
    if (pcCount === 0) hints.push("队列中的 " + localCount + " 首都是本机歌曲：存为歌单时会先展示将跳过的数量；请先把本机歌曲上传到电脑曲库。");
    else hints.push("队列含 " + localCount + " 首本机歌曲与 " + pcCount + " 首电脑曲目：存为歌单时会先展示跳过数量，仅保存电脑曲库中的 " + pcCount + " 首。");
  }
  if (connected && queue.length && localCount === 0) hints.push("存为歌单将按当前队列顺序保存 " + pcCount + " 首电脑曲目（去重）；随机播放的临时次序不会写入，也不改变当前播放。");
  const status = !queue.length ? "队列为空" : player.playing ? "正在播放" : "已暂停";
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-queue-title" data-dialog="true">
    <div class="app-sheet queue-sheet">
      <div class="sheet-grabber"></div>
      <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-queue-title">播放队列</h2><p>${queue.length} 首 · ${status}${connected ? "" : " · 离线"}</p></div><button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭播放队列" data-autofocus>${icon("x")}</button></div>
      <div class="app-queue-actions" role="group" aria-label="队列操作">
        <button type="button" class="btn btn-secondary app-queue-save" data-action="app-queue-save-playlist" aria-describedby="app-queue-hints"${canSave ? "" : " disabled"}>${icon("list-music")}存为歌单</button>
        <button type="button" class="btn btn-secondary app-queue-clear" data-action="app-queue-clear" aria-describedby="app-queue-hints"${canClear ? "" : " disabled"}>${icon("trash")}清空队列（保留当前歌曲）</button>
      </div>
      <div class="app-queue-hints" id="app-queue-hints">${hints.map(function (text) { return `<p class="app-queue-hint">${icon("info")}<span>${esc(text)}</span></p>`; }).join("")}</div>
      <div class="sheet-body">${items || `<div class="empty-state app-empty"><span class="empty-icon">${icon("list-music")}</span><h3>队列是空的</h3><p>从曲库或搜索里播放歌曲，它们会出现在这里；当前没有正在播放的曲目。</p></div>`}</div>
    </div>
  </div>`;
}
function pairSheetHtml() {
  const app = state.app;
  let body = "";
  if (app.connected) {
    body = `<div class="connected-card"><span class="entry-icon">${icon("desktop")}</span><div class="entry-copy"><strong>家里的电脑</strong><span><span class="status-dot"></span>局域网在线（演示）</span></div></div>
      <div class="pair-info-list"><div class="pair-info-row"><span>地址</span><strong>192.168.3.8:52134</strong></div><div class="pair-info-row"><span>连接方式</span><strong>局域网直连（演示）</strong></div><div class="pair-info-row"><span>配对设备</span><strong>Pixel 8</strong></div><div class="pair-info-row"><span>传输说明</span><strong>设备直连 · 项目无中转</strong></div></div>
      <p class="privacy-note">${icon("lock")}<span>连接只在这台手机与家里的电脑之间建立；项目不设中转服务器。每个设备有独立令牌，可在电脑端解除配对。若你自行启用 Tailscale、自建 HTTPS 或其他组网方式，流量可能经所选服务或中继转发。</span></p>
      <div class="sheet-actions"><button type="button" class="btn btn-secondary" data-action="app-disconnect">断开连接</button><button type="button" class="btn btn-primary" data-action="app-close-modal">完成</button></div>`;
  } else {
    body = `<p class="app-pair-lead">在电脑端打开“手机连接”窗口，让二维码出现在屏幕上，然后扫描它。或者手动输入地址与 PIN。</p>
      <div class="scan-frame" aria-hidden="true">
        <span class="corner tl"></span><span class="corner tr"></span><span class="corner bl"></span><span class="corner br"></span>
        <div class="qr-ghost">${PM.fakeQr("personal-music-app-scan-demo")}</div><div class="scan-line"></div>
      </div>
      <p class="scan-caption">将电脑屏幕上的二维码放入框内<br>演示模式：不会真的扫码或联网，点击下方按钮模拟成功</p>
      <button type="button" class="btn btn-primary" style="width:100%" data-action="app-connect-demo">${icon("scan")}使用演示二维码连接</button>
      <div class="app-pair-divider">或手动输入</div>
      <form class="app-pair-form" data-form="app-pair" novalidate>
        <label><span class="field-label">电脑地址</span><input class="input" id="app-pair-address" name="address" type="text" inputmode="url" placeholder="192.168.3.8:52134" autocomplete="off"></label>
        <label><span class="field-label">配对 PIN</span><input class="input app-pair-code" id="app-pair-pin" name="pin" type="text" inputmode="numeric" maxlength="7" placeholder="6 位数字" autocomplete="one-time-code"></label>
        <button type="submit" class="btn btn-primary">${icon("lock")}连接电脑</button>
      </form>
      <p class="privacy-note">${icon("lock")}<span>配对只在你信任的局域网或自建组网内进行；项目不设中转服务器。若使用 Tailscale 等组网，连接可能经其中继转发。请只在信任的网络中输入配对 PIN。</span></p>`;
  }
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-pair-title" data-dialog="true">
    <div class="app-sheet pair-sheet">
      <div class="sheet-grabber"></div>
      <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-pair-title">连接电脑</h2><p>${app.connected ? "已配对，连接正常（演示）" : "扫码或手动输入地址与 PIN"}</p></div><button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭连接面板" data-autofocus>${icon("x")}</button></div>
      <div class="sheet-body">${body}</div>
    </div>
  </div>`;
}

/* ---------- 弹层：上传 / 歌词 / 收藏夹 / 播放模式 / 歌曲菜单 ---------- */
function uploadSheetHtml() {
  const app = state.app;
  const uploads = app.uploads;
  const pending = uploads.filter(function (u) { return u.status === "pending"; }).length;
  const uploading = uploads.some(function (u) { return u.status === "uploading"; });
  const done = uploads.filter(function (u) { return u.status === "done"; }).length;
  const failed = uploads.filter(function (u) { return u.status === "failed"; }).length;
  function statusTextFor(upload) {
    if (upload.status === "pending") return "等待上传";
    if (upload.status === "uploading") return "正在上传到家里的电脑";
    if (upload.status === "failed") return "上传失败" + (upload.error ? "：" + upload.error : "：目标目录不可用或与电脑的连接已断开。");
    return "已上传";
  }
  let rows = "";
  if (!uploads.length) {
    rows = `<div class="empty-state app-empty"><span class="empty-icon">${icon("upload")}</span><h3>还没有待上传的歌曲</h3><p>在“本机音乐”里选择歌曲，点击右侧的上传按钮加入队列。音乐只会回传到你已配对的电脑；项目不设中转服务器，自选组网可能经其中继。</p><button type="button" class="btn btn-primary btn-sm" data-action="app-go-local">去本机音乐</button></div>`;
  } else {
    rows = `<p class="upload-note">本机音乐只会回传到你已配对的电脑；项目不设中转服务器，自选组网可能经其中继。分块传输，支持断点续传与 SHA-256 校验。</p>`;
    rows += `<p class="app-upload-dest-note">${icon("folder")}<span>目标目录在任务开始时固定，之后更改上传目录仅影响新任务；每项下方显示该任务固定的目标目录。上传中不会切换目录，也不会产生半成品入库（演示流程）。</span></p>`;
    rows += uploads.map(function (upload) {
      const track = PM.getTrack(upload.trackId);
      if (!track) return "";
      const dest = upload.destinationDir || "尚未生成目标";
      const missingDest = !upload.destinationDir;
      const destBlock = `<div class="upload-dest${missingDest ? " is-missing" : ""}" data-upload-dest="${track.id}">${icon("folder")}<span class="upload-dest-label">保存到：</span><code title="${esc(dest)}">${esc(dest)}</code></div>`;
      return `<div class="upload-row" data-upload-row="${track.id}">
        <span class="mini-cover">${PM.cover(track)}</span>
        <div class="upload-copy">
          <strong>${esc(track.title)}</strong>
          <span>${esc(track.artist)} · ${esc(track.format)} · ${esc(statusTextFor(upload))}</span>
          <div class="upload-progress"><span class="progress"><i style="--value:${upload.progress}%"></i></span><span class="upload-percent" data-upload-percent="${track.id}">${upload.progress}%</span></div>
          ${destBlock}
        </div>
        ${upload.status === "done" ? `<span class="upload-done-badge">${icon("check")}完成</span>` : ""}
      </div>`;
    }).join("");
  }
  const disabled = uploading || pending === 0 || (done === uploads.length && uploads.length > 0);
  const primaryLabel = uploading ? "正在上传…" : pending > 0 ? "开始上传" : uploads.length && done === uploads.length ? "全部完成" : "开始上传";
  const offlineNote = `<p class="app-note">${icon("wifi")}<span>未连接电脑，无法开始上传；已有任务与各自固定的目标目录会保留在队列中。</span></p>`;
  const failedNote = failed ? `<p class="inline-note is-warning">${icon("warning")}<span>有 ${failed} 个任务上传失败：失败任务保留在队列中，不会把半成品加入电脑音乐库；可重新连接或调整目录后重试（演示）。</span></p>` : "";
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-upload-title" data-dialog="true">
    <div class="app-sheet pair-sheet app-upload-sheet">
      <div class="sheet-grabber"></div>
      <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-upload-title">上传到电脑</h2><p>${app.connected ? "家里的电脑 · 局域网在线（演示）" : "未连接电脑 · 上传需先连接"}</p></div><button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭上传队列" data-autofocus>${icon("x")}</button></div>
      <div class="sheet-body">${rows}${app.connected ? "" : offlineNote}${failedNote}</div>
      ${uploads.length ? `<div class="sheet-actions"><button type="button" class="btn btn-secondary" data-action="app-close-modal">关闭</button><button type="button" class="btn btn-primary" data-action="app-start-upload" ${disabled || !app.connected ? "disabled" : ""}>${primaryLabel}</button></div>` : ""}
    </div>
  </div>`;
}
function lyricsSheetHtml() {
  const track = currentAppTrack();
  if (!track) {
    return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-lyrics-title" data-dialog="true">
      <div class="app-sheet sheet-full lyrics-sheet">
        <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-lyrics-title">歌词</h2><p>尚无播放内容</p></div><button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭歌词" data-autofocus>${icon("x")}</button></div>
        <div class="sheet-body lyrics-sheet-body"><div class="empty-state app-empty"><span class="empty-icon">${icon("lyrics")}</span><h3>当前没有正在播放的歌曲</h3><p>从曲库或搜索里播放一首歌后，可在这里查看歌词。</p></div></div>
      </div>
    </div>`;
  }
  const lines = PM.parseLrc(track.lyrics).filter(function (line) { return line.text; });
  const hasLyrics = lines.length > 0;
  const sourceLine = `<div class="lyrics-source-line">${icon("lyrics")}歌词来源 · ${esc(PM.lyricsSourceText(track))}</div>`;
  const linesHtml = `<div data-lyrics="app" data-active-lyric="-1">${lines.map(function (line) { return `<p class="lyric-line" data-lyric-time="${line.time}">${esc(line.text)}</p>`; }).join("")}</div>`;
  const onlineNote = "将把歌曲标题、艺人、专辑与时长发送给 LRCLIB，仅点击匹配时发生。也可以不使用在线源，不影响本地歌词；匹配结果会保存在本机。";
  const offlineNote = "未连接电脑：在线匹配暂不可用。连上电脑后可按需在线匹配歌词，或继续使用已保存的本地歌词。";
  const emptyHtml = `<div class="empty-state app-empty"><span class="empty-icon">${icon("lyrics")}</span><h3>这首歌还没有歌词</h3><p>${state.app.connected ? onlineNote : offlineNote}</p>${state.app.connected ? `<button type="button" class="btn btn-primary btn-sm" data-action="app-match-lyrics" data-track="${track.id}">在线匹配歌词</button>` : ""}</div>`;
  const body = hasLyrics ? sourceLine + linesHtml : emptyHtml;
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-lyrics-title" data-dialog="true">
    <div class="app-sheet sheet-full lyrics-sheet">
      <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-lyrics-title">${esc(track.title)}</h2><p>${esc(track.artist)} · ${esc(track.album)}</p></div><button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭歌词" data-autofocus>${icon("x")}</button></div>
      <div class="sheet-body lyrics-sheet-body">${body}</div>
    </div>
  </div>`;
}
function collectionSheetHtml(kind) {
  const isFavorites = kind === "favorites";
  const list = isFavorites ? favoritesApp() : recentApp();
  const title = isFavorites ? "收藏" : "最近播放";
  const subtitle = isFavorites ? list.length + " 首已收藏" : list.length + " 首 · 按最近播放排序";
  const emptyTitle = isFavorites ? "还没有收藏歌曲" : "还没有最近播放";
  const emptyText = isFavorites ? "在播放器或列表里点按红心，歌曲会出现在这里。" : "从曲库或搜索播放一首歌，之后可以在这里快速找到。";
  const body = list.length
    ? appTrackListHtml(list, { context: isFavorites ? "app-favorites" : "app-recent", showAlbum: true })
    : `<div class="empty-state app-empty"><span class="empty-icon">${icon(isFavorites ? "heart" : "clock")}</span><h3>${emptyTitle}</h3><p>${emptyText}</p></div>`;
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-collection-title" data-dialog="true">
    <div class="app-sheet sheet-tall collection-sheet">
      <div class="sheet-grabber"></div>
      <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-collection-title">${title}</h2><p>${esc(subtitle)}</p></div><button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭${title}" data-autofocus>${icon("x")}</button></div>
      <div class="sheet-body">${body}</div>
    </div>
  </div>`;
}
function playModeSheetHtml() {
  const currentMode = PM.playMode("app");
  const defs = PM.playModes || {};
  const order = ["sequential", "repeatAll", "repeatOne", "shuffle"].filter(function (key) { return !!defs[key]; });
  Object.keys(defs).forEach(function (key) { if (order.indexOf(key) < 0) order.push(key); });
  const queueLength = state.app.player.queue.length;
  const current = currentAppTrack();
  const single = queueLength <= 1;
  const options = order.map(function (key) {
    const def = defs[key];
    const checked = key === currentMode;
    return `<button type="button" class="app-mode-option${checked ? " is-selected" : ""}" role="radio" aria-checked="${checked ? "true" : "false"}" data-action="app-set-play-mode" data-mode="${key}"${checked ? " data-autofocus" : ""}>
      <span class="app-mode-icon" aria-hidden="true">${icon(def.icon)}</span>
      <span class="app-mode-copy"><strong>${esc(def.label)}</strong><span>${esc(def.desc)}</span></span>
      <span class="app-radio-dot" aria-hidden="true"><i></i></span>
    </button>`;
  }).join("");
  const singleNote = queueLength === 0 ? "队列为空：选择只保存播放模式，下次播放生效。" : "队列只有 1 首歌曲：顺序播放播完后停止；列表循环、单曲循环与随机播放会继续播放这首歌。手动上一首/下一首仍按列表循环规则首尾相接。";
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-play-mode-title" data-dialog="true">
    <div class="app-sheet app-mode-sheet">
      <div class="sheet-grabber"></div>
      <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-play-mode-title">播放模式</h2><p>当前：${esc(PM.playModeLabel("app"))} · 仅影响这台手机的播放方式，按端独立保存</p></div><button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭播放模式">${icon("x")}</button></div>
      <div class="sheet-body">
        <div class="app-mode-options" role="radiogroup" aria-labelledby="app-play-mode-title">${options}</div>
        ${single ? `<p class="inline-note is-info app-mode-note">${icon("info")}<span>${singleNote}</span></p>` : ""}
        <p class="inline-note app-mode-note">${icon("info")}<span>四种模式互斥：顺序播放到末尾停止，列表循环回首，单曲循环自动重播当前曲，随机播放按洗牌次序播放；切换不会重排队列、不打断播放、不改变输出设备。</span></p>
      </div>
      <div class="sheet-actions"><button type="button" class="btn btn-secondary" data-action="app-close-modal">取消</button></div>
    </div>
  </div>`;
}
function trackMenuSheetHtml() {
  const track = state.app.trackMenuId ? PM.getTrack(state.app.trackMenuId) : null;
  if (!track || track.local) return "";
  const connected = state.app.connected;
  const writable = !!track.writable;
  const reasons = [];
  if (!writable) reasons.push(track.writableReason || "此曲目为只读格式，不能写入标签。");
  if (!connected) reasons.push("未连接电脑，无法编辑；连接电脑后可重试。");
  const canEdit = writable && connected;
  const reasonText = reasons.join(" ");
  const noteId = "app-track-menu-reason";
  const infoNote = `<p class="inline-note is-info" role="note">${icon("info")}<span>修改会提交到电脑，由电脑写入音频文件并更新标签版本（+1）；不会在手机上直接改文件。</span></p>`;
  const warnNote = `<p class="inline-note is-warning" role="note">${icon("lock")}<span>${esc(reasonText)}</span></p>`;
  const hintText = reasonText ? "不可编辑：" + reasonText : "将打开全屏编辑表单，可修改标题、艺术家、专辑、年份、流派、音轨号、歌词与封面。";
  const meta = esc(track.format || "电脑曲库") + " · 标签版本 v" + (track.metadataVersion || 1) + (track.missing ? " · 文件暂时不可用" : "");
  const editButton = `<button type="button" class="btn btn-primary app-menu-primary" data-action="app-track-menu-edit" data-track="${track.id}" aria-describedby="${noteId}"${canEdit ? " data-autofocus" : " disabled"}>${icon("edit")}编辑歌曲信息</button>`;
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-track-menu-title" data-dialog="true">
    <div class="app-sheet app-track-menu-sheet">
      <div class="sheet-grabber"></div>
      <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-track-menu-title">歌曲操作</h2><p>${meta}</p></div><button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭歌曲操作"${canEdit ? "" : " data-autofocus"}>${icon("x")}</button></div>
      <div class="sheet-body">
        <div class="app-track-menu-info">
          <span class="app-track-menu-cover">${PM.cover(track)}</span>
          <div class="app-track-menu-copy"><strong>${esc(track.title)}</strong><span>${esc(track.artist)} · ${esc(track.album)}</span><span>${esc(track.year)} · ${esc(track.genre)} · ${track.writable ? "可写标签" : "只读"}</span></div>
        </div>
        ${reasonText ? warnNote : infoNote}
        ${editButton}
        <p class="app-field-hint" id="${noteId}">${esc(hintText)}</p>
      </div>
      <div class="sheet-actions"><button type="button" class="btn btn-secondary" data-action="app-close-modal">取消</button></div>
    </div>
  </div>`;
}

/* ---------- 歌单详情 ---------- */
function playlistEntries(playlist) {
  return playlist.trackIds.map(function (id, index) { return { id: id, track: PM.getTrack(id) || null, index: index }; });
}
function playlistTrackRowHtml(playlist, entry, index, opts) {
  const track = entry.track;
  const current = currentAppTrack();
  const isCurrent = !!(track && current && current.id === track.id);
  const selecting = !!opts.selecting;
  const selected = !!opts.selectedMap[entry.id];
  const indexLabel = pad2(index + 1);
  const context = "app-playlist:" + playlist.id;
  if (!track) {
    const check = selecting ? `<button type="button" class="app-select-check" role="checkbox" aria-checked="${selected ? "true" : "false"}" data-action="app-playlist-select-track" data-track="${esc(entry.id)}" aria-label="选择不可用曲目 ${esc(entry.id)}">${selected ? icon("check") : ""}</button>` : "";
    const remove = !selecting && opts.connected ? `<button type="button" class="icon-btn app-row-remove" data-action="app-playlist-remove-track" data-track="${esc(entry.id)}" aria-label="从歌单移除不可用曲目">${icon("trash")}</button>` : "";
    return `<div class="app-track-row app-pl-row app-pl-missing${selecting && selected ? " is-selected" : ""}" data-track-row="${esc(entry.id)}">
      ${check}
      <span class="app-pl-missing-copy"><span class="app-track-index">${indexLabel}</span><span class="app-track-copy"><span class="app-track-title"><strong>曲目信息不可用</strong><em class="app-now-badge is-muted">已不在库</em></span><span class="app-track-sub"><span class="app-unavail-tag">不可用</span>仍保留在歌单成员中（ID：${esc(entry.id)}）</span></span></span>
      ${remove}
    </div>`;
  }
  const offlineBlocked = !opts.connected && !track.local && !(track.albumId && isAlbumDownloaded(track.albumId));
  const reason = track.missing ? "文件不可用" : offlineBlocked ? "未下载 · 离线不可用" : "";
  const sub = `${reason ? `<span class="app-unavail-tag">${esc(reason)}</span>` : ""}${esc(track.artist)} · ${esc(track.album)}`;
  if (selecting) {
    return `<div class="app-track-row app-pl-row app-pl-select-row${selected ? " is-selected" : ""}${isCurrent ? " is-current" : ""}" data-track-row="${track.id}"${isCurrent ? ` aria-current="true"` : ""}>
      <button type="button" class="app-select-check" role="checkbox" aria-checked="${selected ? "true" : "false"}" data-action="app-playlist-select-track" data-track="${track.id}" aria-label="${selected ? "取消选择" : "选择"} ${esc(track.title)}">${selected ? icon("check") : ""}</button>
      <button type="button" class="app-track-main" data-action="app-playlist-select-track" data-track="${track.id}" aria-pressed="${selected ? "true" : "false"}" aria-label="${selected ? "取消选择" : "选择"} ${esc(track.title)}${reason ? "（" + esc(reason) + "）" : ""}">
        <span class="app-track-index">${indexLabel}</span>
        <span class="app-track-copy"><span class="app-track-title"><strong>${esc(track.title)}</strong>${isCurrent ? `<em class="app-now-badge">${icon("play")}正在播放</em>` : ""}</span><span class="app-track-sub">${sub}</span></span>
      </button>
    </div>`;
  }
  const remove = opts.connected ? `<button type="button" class="icon-btn app-row-remove" data-action="app-playlist-remove-track" data-track="${track.id}" aria-label="从歌单移除 ${esc(track.title)}">${icon("trash")}</button>` : "";
  return `<div class="app-track-row app-pl-row${isCurrent ? " is-current" : ""}${reason ? " is-unavailable" : ""}" data-track-row="${track.id}"${isCurrent ? ` aria-current="true"` : ""}>
    <button type="button" class="app-track-main" data-action="app-play-track" data-context="${esc(context)}" data-track="${track.id}" aria-label="播放 ${esc(track.title)}${isCurrent ? "（正在播放）" : ""}${reason ? "（" + esc(reason) + "）" : ""}">
      <span class="app-track-index">${indexLabel}</span>
      <span class="app-track-copy"><span class="app-track-title"><strong>${esc(track.title)}</strong>${isCurrent ? `<em class="app-now-badge">${icon("play")}正在播放</em>` : ""}</span><span class="app-track-sub">${sub}</span></span>
    </button>
    <span class="app-track-duration">${PM.formatTime(track.duration)}</span>
    ${favButtonHtml(track)}
    ${remove}
  </div>`;
}
function playlistMissingSheetHtml() {
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-playlist-title" data-dialog="true">
    <div class="app-sheet sheet-tall playlist-sheet">
      <div class="sheet-grabber"></div>
      <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-playlist-title">歌单</h2><p>歌单不存在</p></div><button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭歌单" data-autofocus>${icon("x")}</button></div>
      <div class="sheet-body"><div class="empty-state app-empty"><span class="empty-icon">${icon("list-music")}</span><h3>这个歌单已不存在</h3><p>它可能已在电脑端或另一台设备上被删除。关闭后可打开其他歌单，或从播放队列另存为新歌单。</p><button type="button" class="btn btn-secondary btn-sm" data-action="app-close-modal">关闭</button></div></div>
    </div>
  </div>`;
}
function playlistSheetHtml() {
  const playlist = getPlaylist(state.app.playlistId);
  if (!playlist) return playlistMissingSheetHtml();
  const connected = state.app.connected;
  const entries = playlistEntries(playlist);
  const first = entries.map(function (e) { return e.track; }).filter(Boolean)[0] || null;
  const selecting = !!state.app.playlistSelecting;
  const selectedRaw = Array.isArray(state.app.playlistSelected) ? state.app.playlistSelected : [];
  const selectedMap = {};
  selectedRaw.forEach(function (id) { if (playlist.trackIds.indexOf(id) >= 0) selectedMap[id] = true; });
  const selectedCount = Object.keys(selectedMap).length;
  const playableOffline = entries.filter(function (e) { return e.track && !e.track.missing && (e.track.local || (e.track.albumId && isAlbumDownloaded(e.track.albumId))); }).length;
  const canPlayAll = entries.length > 0 && (connected ? true : playableOffline > 0);
  const missingFileCount = entries.filter(function (e) { return !e.track || e.track.missing; }).length;
  const notDownloadedCount = connected ? 0 : entries.filter(function (e) { return e.track && !e.track.local && !(e.track.albumId && isAlbumDownloaded(e.track.albumId)); }).length;
  let playReason = "";
  if (!entries.length) playReason = "空歌单：先添加歌曲后才能播放。";
  else if (!connected && playableOffline === 0) playReason = "离线：歌单内歌曲都没有下载，连接电脑后可播放；成员与顺序仍保留。";
  let unavailableNote = "";
  if (missingFileCount > 0) unavailableNote += "有 " + missingFileCount + " 首歌曲的文件暂时不可用或已不在曲库：仍保留成员并标注不可用，播放时会跳过并提示，不会自动移除。";
  if (notDownloadedCount > 0) unavailableNote += (unavailableNote ? " " : "") + "有 " + notDownloadedCount + " 首尚未下载到本机：离线时标注不可用并跳过；连接电脑后可在线播放。";
  const menuOpen = !!(connected && state.app.playlistMenuOpen && state.app.playlistId === playlist.id);
  const menuButton = connected ? `<button type="button" class="icon-btn app-playlist-menu-btn" data-action="app-toggle-playlist-menu" data-playlist="${playlist.id}" aria-haspopup="menu" aria-expanded="${menuOpen ? "true" : "false"}" aria-label="歌单操作：${esc(playlist.name)}">${icon("more")}</button>` : "";
  const menuPanel = menuOpen ? `<div class="app-inline-menu app-inline-menu-sheet" role="menu" aria-label="${esc(playlist.name)} 的歌单操作">${playlistMenuItemsHtml(playlist)}</div>` : "";
  const coverHtml = first ? PM.cover(first) : `<span class="app-cover-empty" aria-hidden="true">${icon("music")}</span>`;
  const offlineNote = connected ? "" : `<p class="inline-note is-warning app-offline-note" role="note">${icon("wifi")}<span>离线只读：连接电脑后可编辑歌单。当前显示缓存中的歌单内容；离线时可播放已下载的歌曲，未下载或文件缺失的成员保留并标注不可用。</span></p>`;
  const playBtn = `<button type="button" class="btn btn-primary" data-action="app-play-playlist" data-playlist="${playlist.id}" aria-describedby="${playReason ? "app-playlist-play-reason" : "app-playlist-meta"}"${canPlayAll ? "" : " disabled"}>${icon("play")}播放全部${entries.length ? `（${entries.length} 首）` : ""}</button>`;
  const selectBtn = connected && entries.length > 0 && !selecting ? `<button type="button" class="btn btn-secondary app-playlist-select-btn" data-action="app-playlist-select-toggle">${icon("check")}选择</button>` : "";
  const selectBar = selecting ? `<div class="app-select-bar" role="group" aria-label="批量选择操作">
      <span class="app-select-count" role="status" aria-live="polite">已选 <strong>${selectedCount}</strong> 首</span>
      <span class="app-select-actions"><button type="button" class="btn btn-secondary btn-sm" data-action="app-playlist-select-cancel">取消</button><button type="button" class="btn btn-danger btn-sm" data-action="app-playlist-remove-selected"${selectedCount ? "" : " disabled"}>${icon("trash")}移除已选${selectedCount ? "（" + selectedCount + "）" : ""}</button></span>
    </div>
    <p class="app-select-hint">${icon("info")}<span>点按整行或左侧复选框选择；移除需再次确认，只移除所选歌单成员，不删除音频、收藏、下载或播放队列。</span></p>` : "";
  const rows = entries.map(function (entry, index) { return playlistTrackRowHtml(playlist, entry, index, { connected: connected, selecting: selecting, selectedMap: selectedMap }); }).join("");
  const emptyState = `<div class="empty-state app-empty"><span class="empty-icon">${icon("list-music")}</span><h3>这个歌单还是空的</h3><p>${connected ? "从电脑曲库添加歌曲。也可以把播放队列存为歌单。空歌单不能开始播放，也不影响其他歌单与播放队列。" : "连接电脑后可编辑歌单并从电脑曲库添加歌曲；离线时只读展示缓存内容。"}</p>${connected ? `<button type="button" class="btn btn-primary btn-sm" data-action="app-playlist-add-open" data-playlist="${playlist.id}">${icon("plus")}添加歌曲</button>` : ""}</div>`;
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-playlist-title" data-dialog="true">
    <div class="app-sheet sheet-tall playlist-sheet">
      <div class="sheet-grabber"></div>
      <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-playlist-title">歌单</h2><p>${esc(playlist.name)} · ${connected ? "已连接电脑，可编辑" : "离线只读"}</p></div><div class="app-sheet-head-actions">${menuButton}<button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭歌单" data-autofocus>${icon("x")}</button></div></div>
      ${menuPanel}
      <div class="sheet-body">
        <div class="album-sheet-top app-playlist-top">
          ${coverHtml}
          <div class="album-sheet-copy"><h2>${esc(playlist.name)}</h2><p class="${playlist.description ? "" : "is-muted"}">${playlist.description ? esc(playlist.description) : "还没有描述"}</p><div class="album-sheet-meta"><span class="badge">${entries.length} 首</span><span class="badge">v${playlist.version || 1}</span><span class="badge ${connected ? "accent" : "outline"}">${connected ? "在线可编辑" : "离线只读"}</span></div></div>
        </div>
        ${offlineNote}
        <div class="app-playlist-actions">${playBtn}${selectBtn}</div>
        ${playReason ? `<p class="app-playlist-reason" id="app-playlist-play-reason">${icon("info")}<span>${esc(playReason)}</span></p>` : `<span id="app-playlist-meta" hidden></span>`}
        ${unavailableNote ? `<p class="app-playlist-reason is-warning" id="app-playlist-meta-note">${icon("warning")}<span>${esc(unavailableNote)}</span></p>` : ""}
        ${selectBar}
        ${entries.length ? `<div class="sheet-section-label">曲目 · 共 ${entries.length} 首${selecting ? " · 选择模式" : ""}</div><div class="app-list-card app-playlist-track-list">${rows}</div>` : emptyState}
      </div>
    </div>
  </div>`;
}

/* ---------- 歌单表单 / 存为歌单 / 编辑信息 / 新建歌单 ---------- */
function shortText(value, max) {
  let text = String(value == null ? "" : value);
  text = text.split(String.fromCharCode(10)).join(" ").split(String.fromCharCode(13)).join(" ").trim();
  if (!text) return "";
  return text.length > max ? text.slice(0, max) + "…" : text;
}
function playlistFormSheetHtml() {
  const form = state.app.playlistForm;
  if (!form) return "";
  const connected = state.app.connected;
  const isQueue = form.source === "queue";
  const isEdit = form.mode === "edit";
  const playlist = form.playlistId ? getPlaylist(form.playlistId) : null;
  const title = isQueue ? "将播放队列保存为歌单" : isEdit ? "编辑歌单信息" : "新建歌单";
  const subtitle = isQueue ? "保存到电脑曲库；确认前会先说明将跳过的本机歌曲" : isEdit ? "修改名称与描述，不改变成员、顺序与正在播放的队列" : "创建一个空歌单，之后可从电脑曲库添加歌曲";
  const nameValue = form.name == null ? "" : String(form.name);
  const descValue = form.description == null ? "" : String(form.description);
  const trimmedName = nameValue.trim();
  const trimmedDesc = descValue.trim();
  const conflict = form.conflict || null;
  const saving = !!form.saving;
  const locked = saving || !!conflict;
  const hasKeep = typeof form.keepCount === "number" && isFinite(form.keepCount);
  const keepCount = hasKeep ? form.keepCount : null;
  const skipCount = (typeof form.skipCount === "number" && isFinite(form.skipCount)) ? form.skipCount : 0;
  let queueInfo = "";
  if (isQueue) {
    if (hasKeep && keepCount <= 0) {
      const qNote = skipCount > 0 ? "有 " + skipCount + " 首本机歌曲不在电脑曲库，将跳过；队列中的歌曲都不在电脑曲库，请先上传到电脑后再存为歌单。" : "队列中的歌曲都不在电脑曲库，请先上传到电脑后再存为歌单。";
      queueInfo = `<p class="inline-note is-danger" id="app-playlist-form-queue-note">${icon("warning")}<span>${esc(qNote)}</span></p>`;
    } else if (skipCount > 0) {
      const qNote = "有 " + skipCount + " 首本机歌曲不在电脑曲库，将跳过；本次保存其余 " + (hasKeep ? keepCount + " 首" : "可保存的电脑曲目") + "。不会静默上传本机歌曲，也不会创建含未知曲目的歌单；确认时保持相对顺序。";
      queueInfo = `<p class="inline-note is-warning" id="app-playlist-form-queue-note">${icon("info")}<span>${esc(qNote)}</span></p>`;
    } else {
      const qNote = "按播放队列顺序保存" + (hasKeep ? " " + keepCount + " 首歌曲。" : "全部可解析的电脑曲目（去重）。") + "不含随机播放的临时次序；成功后队列、当前播放与进度保持不变。";
      queueInfo = `<p class="inline-note is-info" id="app-playlist-form-queue-note">${icon("list-music")}<span>${esc(qNote)}</span></p>`;
    }
  }
  let blockReason = "";
  if (!connected) blockReason = "未连接电脑，无法保存歌单；请连接电脑后重试（不保留跨重启草稿）。";
  else if (saving) blockReason = "正在保存，请稍候…";
  else if (conflict) blockReason = "歌单已在电脑上更新：请先重新载入并放弃我的修改，或基于最新版重试。";
  else if (isQueue && hasKeep && keepCount <= 0) blockReason = "队列中的歌曲都不在电脑曲库，请先上传到电脑后再存为歌单。";
  else if (!trimmedName) blockReason = "请填写歌单名称（1–60 字）。";
  else if (trimmedName.length > 60) blockReason = "歌单名称不能超过 60 字。";
  else if (trimmedDesc.length > 300) blockReason = "歌单描述不能超过 300 字。";
  const canSubmit = !blockReason;
  const focusName = connected && !locked;
  const fieldsDisabled = locked || !connected;
  const errHtml = errorHtml(form.error, "app-playlist-form-error");
  const offlineNote = connected ? "" : `<p class="inline-note is-warning" role="note">${icon("wifi")}<span>未连接电脑：歌单保存在电脑曲库，离线时不能保存。请连接电脑后重新从当前队列发起，避免保存半成品。</span></p>`;
  const latest = conflict ? (conflict.latest || {}) : {};
  const mine = conflict ? (conflict.mine || {}) : {};
  const latestVersion = latest.version != null ? latest.version : latest.metadataVersion;
  const conflictHtml = conflict ? `<div class="conflict-box" id="app-playlist-form-conflict" role="alert">
      <h4>${icon("warning")}歌单已在电脑上更新</h4>
      <p>电脑上的最新内容已更新为新版本${latestVersion != null ? ` v${esc(String(latestVersion))}` : ""}。你的修改尚未保存，输入仍保留在下方；请选择“重新载入并放弃我的修改”或“基于最新版重试”。</p>
      <div class="conflict-compare app-plform-compare">
        <div><strong>电脑上的最新版本</strong><span class="app-compare-line"><em>名称</em>${esc(shortText(latest.name, 60) || "（空）")}</span><span class="app-compare-line"><em>描述</em>${esc(shortText(latest.description, 140) || "（无描述）")}</span></div>
        <div><strong>我的修改（未保存）</strong><span class="app-compare-line"><em>名称</em>${esc(shortText(mine.name, 60) || "（空）")}</span><span class="app-compare-line"><em>描述</em>${esc(shortText(mine.description, 140) || "（无描述）")}</span></div>
      </div>
      <div class="app-conflict-actions"><button type="button" class="btn btn-secondary" data-action="app-playlist-conflict-reload">${icon("scan")}重新载入并放弃我的修改</button><button type="button" class="btn btn-primary" data-action="app-playlist-conflict-reapply">${icon("check")}基于最新版重试</button></div>
    </div>` : "";
  const demoHtml = `<details class="demo-details">
      <summary>原型演示条件</summary>
      <label class="demo-check"><input type="checkbox" id="app-playlist-form-fail-demo" data-change="app-playlist-form-demo" data-demo="fail"${form.failDemo ? " checked" : ""}${saving ? " disabled" : ""}><span>模拟保存失败（保留输入，可重试）</span></label>
      <label class="demo-check"><input type="checkbox" id="app-playlist-form-conflict-demo" data-change="app-playlist-form-demo" data-demo="conflict"${form.conflictDemo ? " checked" : ""}${saving ? " disabled" : ""}><span>模拟电脑端版本冲突（412，展示对比面板）</span></label>
      <p class="app-demo-hint">仅用于原型验收；不会真的保存或发起网络请求。切换前会先同步当前草稿。</p>
    </details>`;
  const submitLabel = saving ? "正在保存…" : isQueue ? "创建歌单" : "保存";
  const footerDefault = isQueue ? "创建成功后会提示并可点“查看”；不会自动跳转或打断当前播放。" : "保存成功后同步到已连接设备；成员、顺序与播放队列不变。";
  const footerNote = blockReason || footerDefault;
  const submitBtn = `<button type="button" class="btn btn-primary" data-action="app-playlist-form-submit" data-playlist="${form.playlistId || ""}" aria-describedby="app-playlist-form-reason"${canSubmit ? "" : " disabled"}>${submitLabel}</button>`;
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-playlist-form-title" data-dialog="true">
    <div class="app-sheet sheet-tall app-playlist-form-sheet">
      <div class="sheet-grabber"></div>
      <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-playlist-form-title">${title}</h2><p>${subtitle}</p></div><button type="button" class="icon-btn" data-action="app-playlist-form-cancel" aria-label="关闭歌单表单">${icon("x")}</button></div>
      <div class="sheet-body">
        ${isEdit && playlist ? `<p class="app-form-context">${icon("list-music")}<span>正在编辑：<strong>${esc(playlist.name)}</strong> · ${playlist.trackIds.length} 首 · 当前版本 v${playlist.version || 1}</span></p>` : ""}
        ${offlineNote}
        ${queueInfo}
        ${errHtml}
        ${conflictHtml}
        <p class="app-form-helper">名称 1–60 字；描述为纯文本，最多 300 字。</p>
        <form class="app-form" data-form="app-playlist-form" novalidate>
          <div class="form-field full">
            <div class="app-field-head"><label for="app-playlist-form-name">歌单名称 <span class="app-required" aria-hidden="true">*</span></label><span class="app-field-hint" id="app-playlist-form-name-hint">必填 · 1–60 字</span></div>
            <input class="input" id="app-playlist-form-name" name="name" type="text" value="${esc(nameValue)}" maxlength="60" required aria-required="true" aria-describedby="app-playlist-form-name-hint" autocomplete="off" placeholder="例如：深夜通勤"${fieldsDisabled ? " disabled" : ""}${focusName ? " data-autofocus" : ""}>
          </div>
          <div class="form-field full">
            <div class="app-field-head"><label for="app-playlist-form-desc">描述（选填）</label><span class="app-field-hint" id="app-playlist-form-desc-hint">0–300 字 · 纯文本，可留空</span></div>
            <textarea class="textarea app-playlist-form-desc" id="app-playlist-form-desc" name="description" rows="4" maxlength="300" aria-describedby="app-playlist-form-desc-hint" placeholder="给这张歌单写一句说明"${fieldsDisabled ? " disabled" : ""}>${esc(descValue)}</textarea>
          </div>
        </form>
        ${demoHtml}
      </div>
      <div class="app-sheet-footer app-form-footer">
        <p class="app-submit-note" id="app-playlist-form-reason" role="status">${icon(blockReason ? "info" : "check")}<span>${esc(footerNote)}</span></p>
        <div class="sheet-actions">
          <button type="button" class="btn btn-secondary" data-action="app-playlist-form-cancel"${focusName ? "" : " data-autofocus"}>取消</button>
          ${submitBtn}
        </div>
      </div>
    </div>
  </div>`;
}

/* ---------- 添加歌曲（多选）与删除歌单 ---------- */
function playlistAddSheetHtml() {
  const add = state.app.playlistAdd;
  if (!add) return "";
  const playlist = getPlaylist(add.playlistId);
  if (!playlist) {
    return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-playlist-add-title" data-dialog="true">
      <div class="app-sheet sheet-tall app-playlist-add-sheet">
        <div class="sheet-grabber"></div>
        <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-playlist-add-title">添加歌曲</h2><p>歌单不存在</p></div><button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭添加歌曲" data-autofocus>${icon("x")}</button></div>
        <div class="sheet-body"><div class="empty-state app-empty"><span class="empty-icon">${icon("list-music")}</span><h3>目标歌单不存在或已被删除</h3><p>请关闭后重新打开歌单，或从播放队列另存为新歌单。</p><button type="button" class="btn btn-secondary btn-sm" data-action="app-close-modal">关闭</button></div></div>
      </div>
    </div>`;
  }
  const connected = state.app.connected;
  const saving = !!add.saving;
  const selected = Array.isArray(add.selected) ? add.selected.slice() : [];
  const inPlaylist = {};
  playlist.trackIds.forEach(function (id) { inPlaylist[id] = true; });
  const query = add.query == null ? "" : String(add.query);
  const nq = PM.normalize(query);
  const pool = PM.manualOrderTracks().filter(function (track) {
    if (!nq) return true;
    return [track.title, track.artist, track.album, track.genre, track.format].some(function (value) { return PM.normalize(value).indexOf(nq) >= 0; });
  });
  const selectedCount = selected.length;
  const hiddenCount = selected.filter(function (id) { return !pool.some(function (track) { return track.id === id; }); }).length;
  const rows = pool.map(function (track) {
    const already = !!inPlaylist[track.id];
    const order = selected.indexOf(track.id);
    const isSelected = order >= 0;
    const disabled = already || !connected || saving;
    const stateLabel = already ? "已添加" : isSelected ? "已选 #" + (order + 1) : "选择";
    const stateIcon = already ? icon("check") : isSelected ? `<span class="app-add-order">${order + 1}</span>` : icon("plus");
    const aria = track.title + " · " + (already ? "已在歌单中，不能重复添加" : isSelected ? "已选，第 " + (order + 1) + " 个，再次点按取消" : "选择加入歌单");
    return `<button type="button" class="app-add-row${already ? " is-already" : ""}${isSelected ? " is-selected" : ""}" data-action="app-playlist-add-toggle" data-track="${track.id}" aria-pressed="${isSelected ? "true" : "false"}" aria-label="${esc(aria)}"${disabled ? " disabled" : ""}>
      <span class="mini-cover">${PM.cover(track)}</span>
      <span class="app-add-copy"><strong>${esc(track.title)}</strong><span>${esc(track.artist)} · ${esc(track.album)}</span></span>
      <span class="app-add-state">${stateIcon}<span>${stateLabel}</span></span>
    </button>`;
  }).join("");
  const emptyText = nq ? `没有找到与“${esc(query)}”匹配的电脑曲库歌曲。换一个关键词，或清除搜索查看全部曲目。` : "先在电脑端添加音乐文件并扫描，再回来把歌曲加入歌单。";
  const listHtml = pool.length ? `<div class="app-add-list" id="app-playlist-add-list" role="group" aria-label="电脑曲库歌曲">${rows}</div>` : `<div class="empty-state app-empty app-add-empty"><span class="empty-icon">${icon("search")}</span><h3>${nq ? "没有找到匹配的歌曲" : "电脑曲库还没有歌曲"}</h3><p>${emptyText}</p></div>`;
  let blockReason = "";
  if (!connected) blockReason = "未连接电脑，无法添加歌曲；连接后可重试（已选顺序不会离线保存）。";
  else if (saving) blockReason = "正在添加，请稍候…";
  else if (selectedCount === 0) blockReason = "已选 0 首：请先选择要添加的歌曲；已添加的歌曲不可重复选择。";
  const canSubmit = !blockReason;
  const footerNote = blockReason || "按点选顺序追加；提交时按歌单当前版本校验，冲突或失败不会产生部分追加，已选顺序保留供重试。";
  const submitLabel = saving ? "添加中…" : "添加 " + selectedCount + " 首";
  const hiddenNote = hiddenCount > 0 ? `<p class="app-add-note">${icon("info")}<span>已选 ${selectedCount} 首中有 ${hiddenCount} 首不在当前搜索结果中，仍会按原选择顺序一并提交。</span></p>` : "";
  const focusCancel = !connected;
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-playlist-add-title" data-dialog="true">
    <div class="app-sheet sheet-tall app-playlist-add-sheet">
      <div class="sheet-grabber"></div>
      <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-playlist-add-title">添加歌曲</h2><p>添加到歌单「${esc(playlist.name)}」 · 当前 ${playlist.trackIds.length} 首${connected ? "" : " · 离线不可用"}</p></div><button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭添加歌曲"${focusCancel ? " data-autofocus" : ""}>${icon("x")}</button></div>
      <div class="sheet-body app-add-body">
        <div class="app-add-search-wrap">${icon("search")}<input class="input app-add-search" id="app-playlist-add-search" type="search" name="q" value="${esc(query)}" placeholder="搜索歌曲、艺术家或专辑" aria-label="搜索要添加到歌单的电脑曲库歌曲" autocomplete="off"${connected && !saving ? "" : " disabled"}${connected ? " data-autofocus" : ""}></div>
        <div class="app-add-toolbar"><span class="app-add-count" role="status" aria-live="polite">已选 <strong>${selectedCount}</strong> 首</span><span class="app-add-hint">${icon("info")}仅电脑曲库 · 按选择顺序追加</span></div>
        ${connected ? "" : `<p class="inline-note is-warning" role="note">${icon("wifi")}<span>离线只读：添加歌曲需要连接电脑并从电脑曲库选择；本机歌曲需先上传到电脑曲库。</span></p>`}
        ${errorHtml(add.error, "app-playlist-add-error")}
        ${hiddenNote}
        ${listHtml}
        <p class="app-field-hint">仅显示电脑曲库中的歌曲；本机歌曲需先上传到电脑。按勾选顺序追加，已添加的歌曲置灰且不可重复选择。</p>
        <details class="demo-details"><summary>原型演示条件</summary><label class="demo-check"><input type="checkbox" id="app-playlist-add-fail-demo" data-change="app-playlist-add-demo" data-demo="fail"${add.failDemo ? " checked" : ""}${saving ? " disabled" : ""}><span>模拟添加失败（不产生部分追加，保留已选顺序）</span></label><p class="app-demo-hint">仅用于原型验收；不会真的写入歌单或发起网络请求。</p></details>
      </div>
      <div class="app-sheet-footer app-form-footer">
        <p class="app-submit-note" id="app-playlist-add-reason" role="status">${icon(blockReason ? "info" : "check")}<span>${esc(footerNote)}</span></p>
        <div class="sheet-actions">
          <button type="button" class="btn btn-secondary" data-action="app-close-modal"${focusCancel ? " data-autofocus" : ""}>取消</button>
          <button type="button" class="btn btn-primary" data-action="app-playlist-add-submit" data-playlist="${playlist.id}" aria-describedby="app-playlist-add-reason"${canSubmit ? "" : " disabled"}>${submitLabel}</button>
        </div>
      </div>
    </div>
  </div>`;
}
function playlistDeleteSheetHtml() {
  const playlist = getPlaylist(state.app.playlistDeleteId);
  if (!playlist) return "";
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-playlist-delete-title" data-dialog="true">
    <div class="app-sheet app-confirm-sheet app-playlist-delete-sheet">
      <div class="sheet-grabber"></div>
      <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-playlist-delete-title">删除歌单</h2><p>需要再次确认 · 只删除歌单本身</p></div><button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭删除确认">${icon("x")}</button></div>
      <div class="sheet-body">
        <p class="app-confirm-lead">删除歌单“<strong>${esc(playlist.name)}</strong>”？（${playlist.trackIds.length} 首）</p>
        <p class="app-confirm-copy">只会删除歌单，不会删除音频文件、收藏、离线下载或当前播放队列。此操作无法撤销。</p>
        <p class="app-field-hint">正在播放的歌曲不会停止，当前队列也不改变；原型演示中删除立即生效。若只想移除部分歌曲，请改用选择模式。</p>
        <p class="inline-note is-warning">${icon("warning")}<span>删除后会从这台手机与电脑的同步列表移除；原型演示中不可撤销。若只想移除部分歌曲，请改用选择模式。</span></p>
      </div>
      <div class="sheet-actions">
        <button type="button" class="btn btn-secondary" data-action="app-close-modal" data-autofocus>取消</button>
        <button type="button" class="btn btn-danger" data-action="app-confirm-delete-playlist" data-playlist="${playlist.id}">${icon("trash")}删除歌单</button>
      </div>
    </div>
  </div>`;
}

/* ---------- 叠在歌单/表单上的确认层（由 appModalHtml 追加，不替换底层内容） ---------- */
function playlistFormConfirmOverlayHtml() {
  const form = state.app.playlistForm || {};
  const what = form.source === "queue" ? "新歌单的名称或描述" : "歌单名称或描述";
  return `<div class="app-confirm-overlay" role="alertdialog" aria-modal="true" aria-labelledby="app-plform-confirm-title" aria-describedby="app-plform-confirm-body" data-dialog="true" data-confirm="playlist-form">
    <div class="app-confirm-card">
      <div class="app-confirm-head"><span class="app-confirm-icon">${icon("warning")}</span><h2 id="app-plform-confirm-title">放弃未保存的修改？</h2></div>
      <p class="app-confirm-body" id="app-plform-confirm-body">你修改了歌单信息，退出后这些修改不会保存。继续编辑可保留当前内容。</p>
      <div class="app-confirm-actions">
        <button type="button" class="btn btn-secondary" data-action="app-playlist-form-stay" data-autofocus>继续编辑</button>
        <button type="button" class="btn btn-danger" data-action="app-playlist-form-discard">放弃修改</button>
      </div>
    </div>
  </div>`;
}
function playlistRemoveConfirmOverlayHtml() {
  const confirm = state.app.playlistRemoveConfirm;
  if (!confirm) return "";
  const playlist = getPlaylist(confirm.playlistId);
  if (!playlist) return "";
  const ids = Array.isArray(confirm.ids) ? confirm.ids.slice() : (confirm.trackId ? [confirm.trackId] : []);
  if (!ids.length) return "";
  const names = ids.map(function (id) { const t = PM.getTrack(id); return t ? "《" + t.title + "》" : "不可用曲目（" + id + "）"; });
  const summary = ids.length === 1 ? names[0] : names.slice(0, 3).join("、") + (names.length > 3 ? " 等 " + names.length + " 首" : "");
  const heading = "从歌单移除 " + ids.length + " 首歌曲？";
  const lead = "从歌单「" + playlist.name + "」移除：" + summary + "。";
  const body = "只从歌单移除，不会停止播放、改变播放队列、删除音频文件、收藏或离线下载。此操作无法撤销。";
  const confirmLabel = "移除 " + ids.length + " 首";
  return `<div class="app-confirm-overlay" role="alertdialog" aria-modal="true" aria-labelledby="app-playlist-remove-confirm-title" aria-describedby="app-playlist-remove-confirm-body" data-dialog="true" data-confirm="playlist-remove">
    <div class="app-confirm-card">
      <div class="app-confirm-head"><span class="app-confirm-icon">${icon("warning")}</span><h2 id="app-playlist-remove-confirm-title">${heading}</h2></div>
      <p class="app-confirm-lead" id="app-playlist-remove-confirm-lead">${esc(lead)}</p>
      <p class="app-confirm-body" id="app-playlist-remove-confirm-body">${esc(body)}</p>
      <div class="app-confirm-actions">
        <button type="button" class="btn btn-secondary" data-action="app-playlist-remove-cancel" data-autofocus>取消</button>
        <button type="button" class="btn btn-danger" data-action="app-playlist-remove-confirm" data-playlist="${playlist.id}" data-count="${ids.length}">${icon("trash")}${confirmLabel}</button>
      </div>
    </div>
  </div>`;
}

/* ---------- 标签编辑（App 在线编辑电脑曲库标签） ---------- */
function tagConfirmOverlayHtml() {
  return `<div class="app-confirm-overlay" role="alertdialog" aria-modal="true" aria-labelledby="app-tag-confirm-title" aria-describedby="app-tag-confirm-body" data-dialog="true" data-confirm="tag">
    <div class="app-confirm-card">
      <div class="app-confirm-head"><span class="app-confirm-icon">${icon("warning")}</span><h2 id="app-tag-confirm-title">放弃未保存的修改？</h2></div>
      <p class="app-confirm-body" id="app-tag-confirm-body">你修改了歌曲信息，退出后这些修改不会保存（包括新选择的封面）。继续编辑可保留当前草稿。</p>
      <div class="app-confirm-actions">
        <button type="button" class="btn btn-secondary" data-action="app-tag-stay" data-autofocus>继续编辑</button>
        <button type="button" class="btn btn-danger" data-action="app-tag-discard">放弃修改</button>
      </div>
    </div>
  </div>`;
}
function tagSheetHtml() {
  const draft = state.app.tagDraft;
  if (!draft) return "";
  const track = PM.getTrack(draft.trackId);
  if (!track) return "";
  const connected = state.app.connected;
  const isPc = PM.isPcTrack(track);
  const writable = !!track.writable;
  const saving = !!draft.saving;
  const conflict = draft.conflict || null;
  const offline = !connected || !!draft.offlineDemo;
  const dirty = !!draft.dirty;
  const fieldsLocked = !isPc || !writable || saving || !!conflict;
  const fieldsDisabled = fieldsLocked;
  const coverDisabled = fieldsLocked || offline;
  const currentTitle = draft.title == null ? "" : String(draft.title);
  const titleEmpty = !currentTitle.trim();
  const fieldVal = function (key) { return draft[key] == null ? "" : String(draft[key]); };
  const coverEntity = Object.assign({}, track, { coverImage: draft.coverPreview || track.coverImage || null });
  const coverIsNew = !!(draft.coverPreview && draft.coverPreview !== (track.coverImage || null));
  let offlineBanner = "";
  if (!connected) {
    offlineBanner = `<p class="inline-note is-warning" id="app-tag-offline-banner" role="status">${icon("wifi")}<span>已断开与电脑的连接。草稿已保留，重新连接后可继续保存。选择封面与保存已禁用；可以继续查看或编辑文本，重连后先获取电脑最新版本再决定提交，不会自动重试或写入手机文件。</span></p>`;
  } else if (draft.offlineDemo) {
    offlineBanner = `<p class="inline-note is-warning" id="app-tag-offline-banner" role="status">${icon("wifi")}<span>演示条件“模拟连接中断”已开启：草稿仍保留，选择封面与保存已禁用；关闭该演示条件后可继续提交。不会自动重试或写入手机文件。</span></p>`;
  }
  let readonlyNote = "";
  if (!isPc) readonlyNote = `<p class="inline-note is-warning" id="app-tag-readonly-note" role="note">${icon("lock")}<span>只能编辑电脑曲库中的曲目；本机歌曲请先按现有流程上传到电脑，再编辑标签。</span></p>`;
  else if (!writable) readonlyNote = `<p class="inline-note is-warning" id="app-tag-readonly-note" role="note">${icon("lock")}<span>只读曲目：${esc(track.writableReason || "该格式不支持写入标签。")} 仍可查看字段，但不能保存。</span></p>`;
  const missingNote = track.missing ? `<p class="inline-note" role="note">${icon("warning")}<span>电脑上的音频文件当前不可用。保存时电脑会重新校验；若文件仍不可用，保存会失败且不会写入任何字段或封面。</span></p>` : "";
  let coverDisabledReason = "";
  if (!isPc) coverDisabledReason = "仅支持编辑电脑曲库曲目，不能更换封面。";
  else if (!writable) coverDisabledReason = "只读曲目不能更换封面。";
  else if (!connected) coverDisabledReason = "未连接电脑，暂时不能选择封面；草稿已保留。";
  else if (draft.offlineDemo) coverDisabledReason = "演示离线条件开启中，关闭后可选图。";
  else if (saving) coverDisabledReason = "正在保存，暂不能更换封面。";
  else if (conflict) coverDisabledReason = "请先处理版本冲突，再选择封面。";
  const coverHint = coverDisabled ? coverDisabledReason : coverIsNew ? "封面已更换：保存前不会写入电脑；保存时与文本字段一起提交并只递增一次版本。" : track.coverImage ? "当前使用电脑曲库中的自定义封面；可重新选择替换。" : "当前使用自动生成的演示封面；可选择 JPG / PNG / WebP 替换。";
  const saveReasons = [];
  if (!isPc) saveReasons.push("只能编辑电脑曲库中的曲目。");
  if (!writable) saveReasons.push(track.writableReason || "此曲目为只读，不能写入标签。");
  if (!connected) saveReasons.push("未连接电脑，无法保存；草稿已保留。");
  else if (draft.offlineDemo) saveReasons.push("演示条件“模拟连接中断”开启中，保存已禁用。");
  if (conflict) saveReasons.push("存在版本冲突：请先选择重新载入并放弃我的修改，或基于最新版重试。");
  if (saving) saveReasons.push("正在保存并等待电脑回读校验…");
  if (!conflict && !saving && dirty && titleEmpty && isPc && writable) saveReasons.push("标题不能为空；请填写标题后再保存。");
  if (!saveReasons.length && !dirty) saveReasons.push("尚未修改任何字段；修改后可保存。");
  const saveReasonText = saveReasons.join(" ");
  const canSave = isPc && writable && connected && !draft.offlineDemo && !conflict && !saving && dirty && !titleEmpty;
  const latest = conflict ? (conflict.latest || {}) : {};
  const mine = conflict ? (conflict.mine || {}) : {};
  const compareRow = function (label, a, b, max) {
    const av = shortText(a, max) || "（空）";
    const bv = shortText(b, max) || "（空）";
    return `<div class="app-compare-row${av !== bv ? " is-changed" : ""}"><span class="app-compare-label">${label}</span><span class="app-compare-latest">${esc(av)}</span><span class="app-compare-mine">${esc(bv)}</span></div>`;
  };
  const latestCover = latest.coverImage ? "已设置封面" : "无封面";
  const mineCover = mine.coverPreview ? "新选择的封面" : (mine.coverImage ? "沿用原封面" : "无封面");
  const compareRows = [
    compareRow("标题", latest.title, mine.title, 30),
    compareRow("艺术家", latest.artist, mine.artist, 24),
    compareRow("专辑", latest.album, mine.album, 24),
    compareRow("年份", latest.year, mine.year, 6),
    compareRow("流派", latest.genre, mine.genre, 16),
    compareRow("音轨号", latest.trackNo, mine.trackNo, 4),
    compareRow("歌词", latest.lyrics, mine.lyrics, 28),
    compareRow("封面", latestCover, mineCover, 12)
  ].join("");
  const latestVersion = latest.metadataVersion != null ? latest.metadataVersion : (latest.version != null ? latest.version : "?");
  const conflictHtml = conflict ? `<div class="conflict-box app-tag-conflict" id="app-tag-conflict" role="alert">
      <h4>${icon("warning")}电脑上的歌曲信息已更新</h4>
      <p>这首歌在你编辑期间被修改过。你的草稿仍保留，请选择如何继续；不会静默覆盖电脑文件。</p>
      <div class="app-tag-compare-head" aria-hidden="true"><span>字段</span><span>电脑最新（v${esc(String(latestVersion))}）</span><span>我的修改</span></div>
      <div class="app-tag-compare">${compareRows}</div>
      <div class="app-conflict-actions"><button type="button" class="btn btn-secondary" data-action="app-tag-conflict-reload">${icon("scan")}重新载入并放弃我的修改</button><button type="button" class="btn btn-primary" data-action="app-tag-conflict-reapply">${icon("check")}基于最新版重试</button></div>
    </div>` : "";
  const fieldsDis = fieldsDisabled ? " disabled" : "";
  const focusTitle = isPc && writable && !saving && !conflict;
  const titleAutofocus = focusTitle ? " data-autofocus" : "";
  const headerAutofocus = focusTitle ? "" : " data-autofocus";
  const pickLabel = track.coverImage || draft.coverPreview ? "更换封面图片" : "选择封面图片";
  const demoHtml = `<details class="demo-details app-tag-demo">
      <summary>原型演示条件</summary>
      <label class="demo-check"><input type="checkbox" id="app-tag-offline-demo" data-change="app-tag-demo" data-demo="offline"${draft.offlineDemo ? " checked" : ""}${saving ? " disabled" : ""}><span>模拟离线 / 连接中断（保留草稿、禁用保存与选图）</span></label>
      <label class="demo-check"><input type="checkbox" id="app-tag-fail-demo" data-change="app-tag-demo" data-demo="fail"${draft.failDemo ? " checked" : ""}${saving ? " disabled" : ""}><span>模拟保存失败（不写入、版本不变、保留草稿）</span></label>
      <label class="demo-check"><input type="checkbox" id="app-tag-conflict-demo" data-change="app-tag-demo" data-demo="conflict"${draft.conflictDemo ? " checked" : ""}${saving ? " disabled" : ""}><span>模拟电脑端版本冲突 412（展示对比面板）</span></label>
      <p class="app-demo-hint">仅用于原型验收；切换前会同步当前草稿，不会真实断网或写文件。</p>
    </details>`;
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-tag-sheet-title" data-dialog="true">
    <div class="app-sheet sheet-full app-tag-sheet">
      <div class="sheet-head"><div class="sheet-head-copy"><h2 id="app-tag-sheet-title">编辑歌曲信息</h2><p>保存后会写回电脑上的音乐文件，并同步到你的设备。</p></div><button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭标签编辑，返回播放页或列表"${headerAutofocus}>${icon("x")}</button></div>
      <div class="sheet-body app-tag-body">
        <p class="app-form-context">${icon("edit")}<span>编辑电脑曲库曲目「${esc(track.title)}」的标签与封面；修改由电脑统一写回音频文件，App 不直接写手机文件。基础版本 v${draft.baseVersion || track.metadataVersion || 1}。<span class="badge ${dirty ? "accent" : "outline"}">${dirty ? "有未保存修改" : "未修改"}</span></span></p>
        ${offlineBanner}
        ${readonlyNote}
        ${missingNote}
        ${errorHtml(draft.error, "app-tag-error")}
        ${conflictHtml}
        <div class="app-tag-cover-row">
          <div class="app-tag-cover-preview" id="app-tag-cover-preview">${PM.cover(coverEntity)}</div>
          <div class="app-tag-cover-copy">
            <strong>封面</strong>
            <p>支持 JPG / PNG / WebP。选图后先暂存在电脑的封面暂存区，保存时与文本字段一起写入，只递增一次标签版本；取消或失败不会写入电脑曲库。</p>
            <button type="button" class="btn btn-secondary btn-sm app-tag-pick" data-action="app-tag-pick-cover" aria-describedby="app-tag-cover-hint"${coverDisabled ? " disabled" : ""}>${icon("edit")}${pickLabel}</button>
            <input type="file" id="app-tag-cover-file" class="app-file-input" accept="image/jpeg,image/png,image/webp" aria-label="选择新的封面图片（JPG、PNG 或 WebP）"${coverDisabled ? " disabled" : ""}>
            <p class="field-hint" id="app-tag-cover-hint">${esc(coverHint)}</p>
          </div>
        </div>
        <form class="app-form app-tag-form" data-form="app-tag-form" novalidate>
          <div class="form-grid app-tag-grid">
            <div class="form-field full">
              <label for="app-tag-title">标题 <span class="app-required" aria-hidden="true">*</span></label>
              <input class="input" id="app-tag-title" name="title" data-tag-field="title" type="text" value="${esc(fieldVal("title"))}" maxlength="120" required aria-required="true" aria-describedby="app-tag-title-hint" autocomplete="off"${fieldsDis}${titleAutofocus}>
              <span class="field-hint" id="app-tag-title-hint">必填；保存后会更新电脑曲库与已连接设备的显示。</span>
            </div>
            <div class="form-field full">
              <label for="app-tag-artist">艺术家</label>
              <input class="input" id="app-tag-artist" name="artist" data-tag-field="artist" type="text" value="${esc(fieldVal("artist"))}" maxlength="120" autocomplete="off"${fieldsDis}>
            </div>
            <div class="form-field full">
              <label for="app-tag-album">专辑</label>
              <input class="input" id="app-tag-album" name="album" data-tag-field="album" type="text" value="${esc(fieldVal("album"))}" maxlength="120" autocomplete="off"${fieldsDis}>
            </div>
            <div class="form-field">
              <label for="app-tag-year">年份</label>
              <input class="input" id="app-tag-year" name="year" data-tag-field="year" type="text" inputmode="numeric" value="${esc(fieldVal("year"))}" maxlength="4" autocomplete="off"${fieldsDis}>
            </div>
            <div class="form-field">
              <label for="app-tag-trackno">音轨号</label>
              <input class="input" id="app-tag-trackno" name="trackNo" data-tag-field="trackNo" type="text" inputmode="numeric" value="${esc(fieldVal("trackNo"))}" maxlength="3" autocomplete="off"${fieldsDis}>
            </div>
            <div class="form-field full">
              <label for="app-tag-genre">流派</label>
              <input class="input" id="app-tag-genre" name="genre" data-tag-field="genre" type="text" value="${esc(fieldVal("genre"))}" maxlength="60" autocomplete="off"${fieldsDis}>
            </div>
            <div class="form-field full">
              <label for="app-tag-lyrics">歌词（LRC 或纯文本）</label>
              <textarea class="textarea app-tag-lyrics" id="app-tag-lyrics" name="lyrics" data-tag-field="lyrics" rows="6" aria-describedby="app-tag-lyrics-hint" placeholder="[00:00.00] 歌词第一行…"${fieldsDis}>${esc(fieldVal("lyrics"))}</textarea>
              <span class="field-hint" id="app-tag-lyrics-hint">可保留 LRC 时间标签或纯文本；留空表示无歌词。保存后立即更新 App 与电脑端显示，不会重新下载已下载的音频文件。</span>
            </div>
          </div>
        </form>
        <p class="app-tag-write-note">${icon("shield")}<span>保存由电脑校验格式能力、GBK 等编码风险与文件锁，并在同一任务中原子写入文本与封面；失败、冲突、断线或只读都不会递增版本，也不会把半成品显示为成功。</span></p>
        ${demoHtml}
      </div>
      <div class="app-sheet-footer app-tag-footer">
        <p class="app-submit-note" id="app-tag-save-note" role="status">${icon(canSave ? "check" : "info")}<span>${esc(canSave ? "保存会提交到电脑：文本与封面同一次写入，成功后标签版本 +1；失败或冲突不会写入任何字段。" : saveReasonText)}</span></p>
        <div class="sheet-actions">
          <button type="button" class="btn btn-secondary" data-action="app-close-modal">取消</button>
          <button type="button" class="btn btn-primary" data-action="app-tag-save" aria-describedby="app-tag-save-note"${canSave ? "" : " disabled"}>${saving ? "正在保存…" : "保存修改"}</button>
        </div>
      </div>
    </div>
  </div>`;
}

/* ---------- 关于：声明/隐私/许可全屏子页 ---------- */
function aboutDocSheetHtml() {
  const key = state.app.aboutDoc;
  const doc = key && PM.aboutDocs ? PM.aboutDocs[key] : null;
  if (!doc) return "";
  const sections = (doc.sections || []).map(function (section) { return `<section class="doc-section"><h3>${esc(section.heading)}</h3>${(section.paragraphs || []).map(function (paragraph) { return `<p>${esc(paragraph)}</p>`; }).join("")}</section>`; }).join("");
  return `<div class="app-overlay" data-backdrop="app-close-modal" role="dialog" aria-modal="true" aria-labelledby="app-doc-title" data-dialog="true">
    <div class="app-sheet sheet-full app-doc-sheet">
      <div class="doc-page">
        <div class="doc-head">
          <div class="doc-head-copy"><span class="doc-kicker">关于 · 离线声明</span><h2 class="doc-title" id="app-doc-title">${esc(doc.title)}</h2><p class="doc-sub">${esc(doc.subtitle || "")}</p></div>
          <button type="button" class="icon-btn" data-action="app-close-modal" aria-label="关闭${esc(doc.title)}" data-autofocus>${icon("x")}</button>
        </div>
        <div class="doc-body" tabindex="0" role="region" aria-label="${esc(doc.title)}正文">${sections}</div>
        <div class="doc-foot"><p class="doc-foot-note">内容离线内置 · 原型演示，不构成法律意见</p><button type="button" class="btn btn-secondary btn-sm" data-action="app-close-modal">关闭并返回关于</button></div>
      </div>
    </div>
  </div>`;
}

/* ---------- 模态汇总与组装 ---------- */
function appModalHtml() {
  const modal = state.app.modal;
  let html = "";
  if (modal === "eq") html = eqSheetHtml();
  else if (modal === "album") html = albumSheetHtml();
  else if (modal === "queue") html = queueSheetHtml();
  else if (modal === "pair") html = pairSheetHtml();
  else if (modal === "upload") html = uploadSheetHtml();
  else if (modal === "lyrics") html = lyricsSheetHtml();
  else if (modal === "collection") html = collectionSheetHtml(state.app.collection);
  else if (modal === "playlist") html = playlistSheetHtml();
  else if (modal === "tag") html = tagSheetHtml();
  else if (modal === "playlist-form") html = playlistFormSheetHtml();
  else if (modal === "playlist-add") html = playlistAddSheetHtml();
  else if (modal === "playlist-delete") html = playlistDeleteSheetHtml();
  else if (modal === "about-doc") html = aboutDocSheetHtml();
  else if (modal === "play-mode") html = playModeSheetHtml();
  else if (modal === "track-menu") html = trackMenuSheetHtml();
  let overlays = "";
  if (modal === "tag" && state.app.tagConfirm) overlays += tagConfirmOverlayHtml();
  if (modal === "playlist-form" && state.app.playlistFormConfirm) overlays += playlistFormConfirmOverlayHtml();
  if (state.app.playlistRemoveConfirm) overlays += playlistRemoveConfirmOverlayHtml();
  return html + overlays;
}
function tabContentHtml() {
  if (state.app.tab === "library") return libraryHtml();
  if (state.app.tab === "search") return searchHtml();
  if (state.app.tab === "mine") return mineHtml();
  if (state.app.tab === "settings") return settingsHtml();
  return homeHtml();
}
function shellHtml() {
  const isPlayer = state.app.screen === "player";
  const modalLayer = `<div id="app-modal-layer">${appModalHtml()}</div>`;
  if (isPlayer) {
    return `<div class="app-player-shell">${phoneStatusHtml(true)}${appPlayerHtml()}${modalLayer}</div>`;
  }
  return `<div class="app-shell">
    ${phoneStatusHtml(false)}
    <div class="app-scroll" data-app-scroll>${tabContentHtml()}</div>
    ${miniPlayerHtml()}
    ${tabbarHtml()}
    ${modalLayer}
  </div>`;
}
PM.appModalHtml = appModalHtml;
PM.renderApp = function (keepScroll) {
  const root = document.getElementById("app-screen");
  if (!root) return;
  const prevHolder = root.querySelector(".app-shell > .app-scroll") || root.querySelector(".app-player[data-app-scroll]");
  const previous = keepScroll === false ? 0 : (prevHolder ? prevHolder.scrollTop : 0);
  root.innerHTML = shellHtml();
  const scroller = root.querySelector(".app-shell > .app-scroll") || root.querySelector(".app-player[data-app-scroll]");
  if (scroller && keepScroll !== false) scroller.scrollTop = previous;
  if (typeof PM.syncProgressDom === "function") PM.syncProgressDom("app");
  if (typeof PM.updateVolumeDom === "function") PM.updateVolumeDom("app");
};
})();
