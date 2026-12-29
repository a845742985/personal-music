(function () {
"use strict";
const PM = window.PM;
const D = window.PM_DATA;
const state = PM.state;
const esc = PM.esc;
const icon = PM.icon;

/* ---------- 通用小工具 ---------- */
function currentQueueTrack() {
  const player = state.pc.player;
  if (!player || !player.queue || !player.queue.length) return null;
  return PM.currentTrack("pc") || null;
}
function remoteRecentCount() {
  return state.recent.filter(function (id) { const t = PM.getTrack(id); return t && !t.local; }).length;
}
function remoteFavoriteCount() {
  return PM.tracks.filter(function (t) { return state.favorites.has(t.id); }).length;
}
function artistGroups() {
  const map = new Map();
  PM.albums.forEach(function (album) {
    if (!map.has(album.artist)) map.set(album.artist, { name: album.artist, albums: [], genres: new Set() });
    const group = map.get(album.artist);
    group.albums.push(album);
    group.genres.add(album.genre);
  });
  return Array.from(map.values()).map(function (group) {
    const trackCount = group.albums.reduce(function (sum, album) { return sum + album.trackObjs.length; }, 0);
    return { name: group.name, albums: group.albums, albumCount: group.albums.length, trackCount: trackCount, genres: Array.from(group.genres).join(" / "), cover: group.albums[0] };
  });
}
function sortAlbums(list, sort) {
  const arr = list.slice();
  if (sort === "title") arr.sort(function (a, b) { return a.title.localeCompare(b.title, "zh-Hans-CN"); });
  else if (sort === "artist") arr.sort(function (a, b) { return a.artist.localeCompare(b.artist, "zh-Hans-CN") || b.year - a.year; });
  else if (sort === "year") arr.sort(function (a, b) { return b.year - a.year; });
  else arr.sort(function (a, b) { return String(b.added).localeCompare(String(a.added)); });
  return arr;
}
function lyricLinesHtml(track) {
  const lines = PM.parseLrc(track.lyrics).filter(function (line) { return line.text; });
  return lines.map(function (line) {
    return `<p class="lyric-line" data-lyric-time="${line.time}">${esc(line.text)}</p>`;
  }).join("");
}
function normalizedView() {
  return state.pc.view === "songs" ? "allTracks" : state.pc.view;
}
function isAllSongsView() {
  const view = normalizedView();
  return view === "allTracks" || (view === "library" && (state.pc.tab || "albums") === "tracks");
}
function activeNav() {
  const pc = state.pc;
  const view = normalizedView();
  if (view === "album") return "library";
  if (view === "allTracks") return "allTracks";
  if (view === "library") return (pc.tab || "albums") === "tracks" ? "allTracks" : "library";
  if (view === "recent" || view === "favorites" || view === "settings") return view;
  if (view === "playlist") return "playlist:" + (pc.playlistId || "");
  return "library";
}
function readonlyReason(track) {
  if (!track) return "";
  if (track.writable === false) return track.writableReason || "该曲目为只读，不能修改标签";
  return "";
}
function songSortLabel(sort) {
  const map = { custom: "自定义顺序", title: "标题", artist: "艺术家", album: "专辑", year: "年份", duration: "时长", added: "最近添加" };
  return map[sort] || map.custom;
}
function songSortSummary() {
  const pc = state.pc;
  const sort = pc.songSort || "custom";
  if (sort === "custom") return "自定义顺序";
  return songSortLabel(sort) + " · " + (pc.songSortDir === "desc" ? "降序" : "升序");
}
function updateStatusIcon(tone) {
  if (tone === "progress") return "scan";
  if (tone === "success") return "check";
  if (tone === "accent") return "download";
  if (tone === "info") return "info";
  if (tone === "warning" || tone === "error") return "warning";
  return "clock";
}
function uploadDirInfo(value) {
  const path = String(value == null ? "" : value);
  if (!path.trim()) return { ok: false, label: "未设置", tone: "warning", message: "尚未设置上传保存目录。" };
  const result = PM.validateUploadDir(path);
  if (!result.ok) return { ok: false, label: "目录需检查", tone: "warning", message: result.message };
  if (result.kind === "inside") return { ok: true, label: "已在媒体库内", tone: "success", message: result.message };
  return { ok: true, label: "已加入媒体库（手机上传）", tone: "success", message: result.message };
}
function outputDemoTarget() {
  const output = state.pc.output;
  const devices = output && output.devices ? output.devices : [];
  const inactive = devices.find(function (device) { return !device.active; });
  if (inactive) return inactive;
  if (output.mode === "explicit" && output.endpointId) {
    const explicit = PM.outputDevice(output.endpointId);
    if (explicit) return explicit;
  }
  const systemDefault = PM.outputDevice(output.systemDefaultId);
  if (systemDefault) return systemDefault;
  return devices[0] || null;
}
function orderDraftTracks() {
  const pc = state.pc;
  const draft = Array.isArray(pc.orderDraft) ? pc.orderDraft : [];
  const seen = new Set();
  const list = [];
  draft.forEach(function (id) {
    const track = PM.getTrack(id);
    if (track && PM.isPcTrack(track) && !seen.has(track.id)) { seen.add(track.id); list.push(track); }
  });
  PM.manualOrderTracks().forEach(function (track) {
    if (!seen.has(track.id)) { seen.add(track.id); list.push(track); }
  });
  return list;
}

/* ---------- 可复用小按钮 ---------- */
function favButton(track, className) {
  if (!track) return "";
  const fav = state.favorites.has(track.id);
  return `<button type="button" class="icon-btn${className ? " " + className : ""}${fav ? " is-active" : ""}" data-action="pc-toggle-fav" data-fav-track="${track.id}" data-track="${track.id}" aria-label="${fav ? "取消收藏" : "收藏"} ${esc(track.title)}" aria-pressed="${fav ? "true" : "false"}" title="${fav ? "取消收藏" : "收藏"}">${icon(fav ? "heart-fill" : "heart")}</button>`;
}
function editTrackButton(track, className) {
  if (!track) return "";
  const reason = readonlyReason(track);
  const base = className ? " " + className : "";
  if (reason) {
    return `<button type="button" class="icon-btn is-readonly${base}" data-action="pc-open-tag" data-track="${track.id}" aria-disabled="true" aria-label="标签只读：${esc(track.title)}" title="只读：${esc(reason)}">${icon("lock")}</button>`;
  }
  return `<button type="button" class="icon-btn${base}" data-action="pc-open-tag" data-track="${track.id}" aria-label="编辑 ${esc(track.title)} 的标签" title="编辑歌曲信息">${icon("edit")}</button>`;
}
function addToPlaylistButton(track, className) {
  if (!track) return "";
  return `<button type="button" class="icon-btn${className ? " " + className : ""}" data-action="pc-open-add-to-playlist" data-track="${track.id}" aria-label="添加 ${esc(track.title)} 到歌单" aria-haspopup="dialog" title="添加到歌单">${icon("plus")}</button>`;
}
function removeFromPlaylistButton(track) {
  if (!track) return "";
  return `<button type="button" class="icon-btn is-danger row-remove-btn" data-action="pc-playlist-remove-track" data-track="${track.id}" aria-label="从歌单移除 ${esc(track.title)}" title="从歌单移除">${icon("trash")}</button>`;
}
function playModeButton(platform, className) {
  const mode = PM.playMode(platform);
  const def = PM.playModes[mode];
  const label = PM.playModeLabel(platform);
  return `<button type="button" class="icon-btn has-label play-mode-btn${className ? " " + className : ""}" data-action="pc-open-play-mode" aria-haspopup="dialog" aria-label="播放模式：${esc(label)}" title="播放模式：${esc(label)}（点击更改）">${icon(def.icon)}<span>${esc(label)}</span></button>`;
}
function rowFlags(track, isCurrent) {
  const reason = readonlyReason(track);
  return (isCurrent ? `<span class="row-flag is-current-flag">正在播放</span>` : "") +
    (track.missing ? `<span class="row-flag is-missing-flag">${icon("warning")}文件不可用</span>` : "") +
    (reason ? `<span class="row-flag is-readonly-flag" title="${esc(reason)}">${icon("lock")}标签只读</span>` : "");
}

/* ---------- 侧栏 ---------- */
function sidebarHtml() {
  const active = activeNav();
  const deviceCounts = PM.pcConnectionCounts();
  const connectionSummary = PM.pcConnectionSummary();
  function navItem(view, label, iconName, count, countAttr) {
    const isActive = active === view;
    const countText = count == null ? "" : `<span class="pc-nav-count"${countAttr ? " " + countAttr : ""} aria-hidden="true">${count}</span>`;
    const aria = count == null ? label : label + "，" + count + " 首";
    return `<button type="button" class="pc-nav-item${isActive ? " is-active" : ""}" data-action="pc-nav" data-view="${view}"${isActive ? ` aria-current="page"` : ""} aria-label="${esc(aria)}" title="${esc(label)}">${icon(iconName)}<span>${esc(label)}</span>${countText}</button>`;
  }
  const playlistsHtml = PM.playlists.map(function (playlist) {
    const first = PM.getTrack(playlist.trackIds[0]);
    const isActive = active === "playlist:" + playlist.id;
    return `<button type="button" class="pc-playlist-item${isActive ? " is-active" : ""}" data-action="pc-playlist" data-playlist="${playlist.id}"${isActive ? ` aria-current="page"` : ""} title="${esc(playlist.name)}">
      <span class="mini-cover">${first ? PM.cover(first) : `<span class="pc-playlist-cover-empty">${icon("list-music")}</span>`}</span>
      <span class="playlist-name">${esc(playlist.name)}</span>
    </button>`;
  }).join("");
  return `<aside class="pc-sidebar" aria-label="主导航">
    <button type="button" class="icon-btn pc-sidebar-close" data-action="pc-toggle-menu" aria-label="关闭导航菜单">${icon("x")}</button>
    <div class="pc-brand"><span class="brand-mark" aria-hidden="true"><i></i><i></i><i></i></span><div class="pc-brand-copy"><div class="pc-brand-name">personal-music</div><span class="pc-brand-sub">本地音乐库 · v${esc(state.version)}</span></div></div>
    <nav class="pc-nav" aria-label="资料库">
      ${navItem("library", "音乐库", "disc", null)}
      ${navItem("allTracks", "所有歌曲", "music", PM.tracks.length)}
      ${navItem("recent", "最近播放", "clock", remoteRecentCount())}
      ${navItem("favorites", "收藏", "heart", remoteFavoriteCount(), `data-fav-count="pc"`)}
    </nav>
    <div class="pc-nav-group-label" id="pc-playlists-label">歌单</div>
    <div class="pc-playlists" role="group" aria-labelledby="pc-playlists-label">${playlistsHtml || `<p class="pc-sidebar-empty">还没有歌单。播放歌曲后可在播放队列里“存为歌单”，或在“添加到歌单”中新建。</p>`}</div>
    <div class="pc-sidebar-spacer"></div>
    ${navItem("settings", "设置", "sliders", null)}
    <button type="button" class="pc-connection-card" data-action="pc-open-pair" aria-label="手机连接，${esc(connectionSummary)}。点击配对设备">
      <span class="status-dot${deviceCounts.online ? "" : " is-off"}" aria-hidden="true"></span>
      <span class="connection-copy"><strong>手机连接</strong><span>${esc(connectionSummary)}</span></span>
      ${icon("chev-right")}
    </button>
    <p class="pc-sidebar-note">${icon("shield")}<span>无需账号 · 音频与曲库保存在本机；更新检查、在线歌词与自选组网会按隐私说明访问外部服务</span></p>
  </aside>`;
}

/* ---------- 顶栏 ---------- */
function topTitle() {
  const pc = state.pc;
  if (pc.search.trim()) return { title: "搜索", sub: "在电脑曲库中查找歌曲与专辑" };
  if (isAllSongsView()) {
    const total = PM.tracks.reduce(function (sum, track) { return sum + track.duration; }, 0);
    return { title: "所有歌曲", sub: PM.tracks.length + " 首 · " + PM.formatTotal(total) + " · " + songSortSummary() + (pc.orderEditing ? " · 正在编辑顺序" : "") };
  }
  const view = normalizedView();
  if (view === "album") {
    const album = PM.albumsById.get(pc.albumId);
    return { title: "专辑", sub: album ? album.artist + " · " + album.title : "" };
  }
  if (view === "playlist") {
    const playlist = PM.playlists.find(function (item) { return item.id === pc.playlistId; });
    return { title: "歌单", sub: playlist ? playlist.name + " · " + playlist.trackIds.length + " 首" : "歌单不存在" };
  }
  if (view === "recent") return { title: "最近播放", sub: remoteRecentCount() + " 首 · 按最近播放排序" };
  if (view === "favorites") return { title: "收藏", sub: remoteFavoriteCount() + " 首已收藏" };
  if (view === "settings") return { title: "设置", sub: "外观、音效、媒体库、手机连接与关于" };
  return { title: "音乐库", sub: D.musicRoot + " · " + PM.albums.length + " 张专辑 · " + PM.tracks.length + " 首" };
}
function topbarHtml() {
  const pc = state.pc;
  const info = topTitle();
  const searchDisabled = isAllSongsView() && !!pc.orderEditing;
  return `<header class="pc-topbar">
    <button type="button" class="icon-btn pc-menu-btn" data-action="pc-toggle-menu" aria-label="${pc.menuOpen ? "关闭导航菜单" : "打开导航菜单"}" aria-expanded="${pc.menuOpen ? "true" : "false"}">${icon("menu")}</button>
    <div class="pc-title-wrap"><h1 class="pc-title">${esc(info.title)}</h1><p class="pc-subtitle">${esc(info.sub)}</p></div>
    <div class="pc-top-actions">
      <label class="search-box">
        <span class="sr-only">搜索音乐</span>
        ${icon("search")}
        <input type="search" id="pc-search" placeholder="${searchDisabled ? "编辑顺序时搜索已禁用" : "搜索歌曲、专辑、艺术家"}" value="${esc(pc.search)}" autocomplete="off" enterkeyhint="search" aria-controls="pc-content"${searchDisabled ? ` disabled aria-disabled="true" title="编辑自定义顺序时搜索不可用，保存或取消后再搜索"` : ""}>
      </label>
      <button type="button" class="btn btn-secondary btn-sm scan-btn${pc.scanning ? " is-scanning" : ""}" data-action="pc-scan" ${pc.scanning ? `disabled aria-busy="true"` : ""} aria-label="${pc.scanning ? "正在扫描媒体库" : "扫描媒体库"}">${icon("scan")}<span>${pc.scanning ? "正在扫描…" : "扫描媒体库"}</span></button>
    </div>
  </header>`;
}

/* ---------- 列表行 ---------- */
function trackHeadHtml() {
  return `<div class="track-head" aria-hidden="true"><span>#</span><span>标题</span><span>格式</span><span>时长</span><span></span></div>`;
}
function trackRowHtml(track, options) {
  const opts = options || {};
  const variant = opts.variant || "default";
  const context = opts.context || "all";
  const current = currentQueueTrack();
  const isCurrent = !!(current && current.id === track.id);
  const missing = !!track.missing;
  const fav = state.favorites.has(track.id);
  const subtitle = opts.showAlbum ? track.artist + " · " + track.album : track.artist;
  const label = missing ? "播放（文件不可用）：" + track.title : "播放 " + track.title;
  const actions = variant === "playlist"
    ? favButton(track) + editTrackButton(track) + removeFromPlaylistButton(track)
    : addToPlaylistButton(track) + favButton(track) + editTrackButton(track);
  return `<div class="track-row${isCurrent ? " is-current" : ""}${missing ? " is-missing" : ""}" role="listitem"${isCurrent ? ` data-current-row="pc" aria-current="true"` : ""} data-track="${track.id}" data-fav-row="${fav ? "true" : "false"}">
    <button type="button" class="row-play" data-action="pc-play-track" data-track="${track.id}" data-context="${esc(context)}" aria-label="${esc(label)}"${missing ? ` title="文件不可用：播放时会跳过并提示"` : ""}>
      <span class="row-num" aria-hidden="true">${String(opts.index || track.trackNo || 1).padStart(2, "0")}</span>${icon("play", "row-play-icon")}
    </button>
    <button type="button" class="row-title" data-action="pc-play-track" data-track="${track.id}" data-context="${esc(context)}">
      <strong>${esc(track.title)}</strong>
      <span class="row-sub"><span class="row-sub-text">${esc(subtitle)}</span>${rowFlags(track, isCurrent)}</span>
    </button>
    <span class="row-format">${esc(track.format)}</span>
    <span class="row-duration">${PM.formatTime(track.duration)}</span>
    <span class="row-actions">${actions}</span>
  </div>`;
}
function trackListHtml(list, options) {
  const opts = options || {};
  if (!list.length) return "";
  return `<div class="track-list" role="list">${list.map(function (track, index) { return trackRowHtml(track, Object.assign({}, opts, { index: index + 1 })); }).join("")}</div>`;
}
function playlistSelectRowHtml(track, options) {
  const opts = options || {};
  const current = currentQueueTrack();
  const isCurrent = !!(current && current.id === track.id);
  const missing = !!track.missing;
  const selected = !!opts.selected;
  const context = opts.context || "all";
  return `<div class="track-row is-selectable${isCurrent ? " is-current" : ""}${missing ? " is-missing" : ""}" role="listitem"${isCurrent ? ` data-current-row="pc" aria-current="true"` : ""} data-track="${track.id}">
    <button type="button" class="row-check${selected ? " is-checked" : ""}" role="checkbox" aria-checked="${selected ? "true" : "false"}" data-action="pc-playlist-select-track" data-track="${track.id}" aria-label="${selected ? "取消选择" : "选择"} ${esc(track.title)}" title="${selected ? "取消选择" : "选择"}">${selected ? icon("check") : ""}</button>
    <button type="button" class="row-play" data-action="pc-play-track" data-track="${track.id}" data-context="${esc(context)}" aria-label="${missing ? "播放（文件不可用）：" : "播放 "}${esc(track.title)}">
      <span class="row-num" aria-hidden="true">${String(opts.index || track.trackNo || 1).padStart(2, "0")}</span>${icon("play", "row-play-icon")}
    </button>
    <button type="button" class="row-title" data-action="pc-play-track" data-track="${track.id}" data-context="${esc(context)}">
      <strong>${esc(track.title)}</strong>
      <span class="row-sub"><span class="row-sub-text">${esc(track.artist)} · ${esc(track.album)}</span>${rowFlags(track, isCurrent)}</span>
    </button>
    <span class="row-duration">${PM.formatTime(track.duration)}</span>
  </div>`;
}

/* ---------- 专辑卡片与音乐库 ---------- */
function albumCardHtml(album) {
  const cue = album.format.indexOf("CUE") >= 0;
  return `<div class="album-card-wrap">
    <button type="button" class="album-card" data-action="pc-album" data-album="${album.id}" aria-label="打开专辑：${esc(album.title)}">
      ${PM.cover(album)}
      <span class="album-card-title">${esc(album.title)}</span>
      <span class="album-card-meta"><span>${esc(album.artist)}</span><span class="dot">·</span><span>${album.year}</span>${cue ? `<span class="badge teal">APE · CUE</span>` : ""}</span>
    </button>
    <button type="button" class="album-play-btn" data-action="pc-play-album" data-album="${album.id}" aria-label="播放专辑 ${esc(album.title)}">${icon("play")}</button>
  </div>`;
}
function libraryHtml() {
  const pc = state.pc;
  const tabs = pc.tab || pc.lastLibraryTab || "albums";
  const showRecent = tabs === "albums";
  const albumSort = pc.albumSort || "recent";
  const recentAlbums = sortAlbums(PM.albums, "recent").slice(0, 4);
  const sortedAlbums = sortAlbums(PM.albums, albumSort);
  let body = "";
  if (tabs === "albums") {
    body = `<div class="album-grid">${sortedAlbums.map(albumCardHtml).join("")}</div>`;
  } else if (tabs === "artists") {
    const groups = artistGroups();
    body = `<div class="artist-list">${groups.map(function (group) {
      return `<button type="button" class="artist-card" data-action="pc-search-artist" data-query="${esc(group.name)}" aria-label="查看艺术家 ${esc(group.name)}">
        <span class="artist-avatar">${PM.cover(group.cover, { round: true })}</span>
        <span class="artist-info"><strong>${esc(group.name)}</strong><span>${group.albumCount} 张专辑 · ${group.trackCount} 首 · ${esc(group.genres)}</span></span>
        ${icon("chev-right")}
      </button>`;
    }).join("")}</div>`;
  } else if (tabs === "tracks") {
    body = `<p class="inline-note is-info">${icon("info")}<span>“歌曲”已并入“所有歌曲”规范页。请从侧栏“所有歌曲”进入。</span></p>`;
  } else {
    body = `<div class="folder-list">${PM.folders.map(function (folder) {
      return `<div class="folder-row"><span class="folder-icon">${icon("folder")}</span><span class="folder-copy"><strong>${esc(folder.path)}</strong><span>${folder.albums} 张专辑 · ${folder.tracks} 首</span></span><span class="folder-size">${esc(folder.size)}</span></div>`;
    }).join("")}</div>`;
  }
  const tabButtons = [["albums", "专辑"], ["artists", "歌手"], ["tracks", "歌曲"], ["folders", "文件夹"]].map(function (item) {
    const active = tabs === item[0];
    return `<button type="button" role="tab" id="pc-tab-${item[0]}" class="lib-tab${active ? " is-active" : ""}" aria-selected="${active ? "true" : "false"}" aria-controls="pc-tabpanel" data-action="pc-tab" data-tab="${item[0]}">${item[1]}</button>`;
  }).join("");
  let side = "";
  if (tabs === "albums") {
    const options = [["recent", "最近添加"], ["title", "按标题"], ["artist", "按艺术家"], ["year", "按年份"]].map(function (item) {
      return `<option value="${item[0]}"${albumSort === item[0] ? " selected" : ""}>${item[1]}</option>`;
    }).join("");
    side = `<span class="select-wrap">${icon("chev-down")}<select class="select" id="pc-sort" data-change="pc-album-sort" aria-label="专辑排序方式">${options}</select></span>`;
  } else if (tabs === "artists") {
    side = `<span class="text-muted library-toolbar-count">${artistGroups().length} 位艺术家</span>`;
  } else if (tabs === "tracks") {
    side = `<span class="text-muted library-toolbar-count">${PM.tracks.length} 首歌曲</span>`;
  } else {
    side = `<span class="text-muted library-toolbar-count">${PM.folders.length} 个文件夹</span>`;
  }
  return `${showRecent ? `
    <div class="section-head"><div><h2>最近添加</h2><span class="section-meta">最近入库的专辑</span></div></div>
    <div class="recent-grid">${recentAlbums.map(albumCardHtml).join("")}</div>
  ` : ""}
  <div class="library-toolbar">
    <div class="lib-tabs" role="tablist" aria-label="浏览方式">${tabButtons}</div>
    <div class="library-toolbar-side">${side}</div>
  </div>
  <div id="pc-tabpanel" role="tabpanel" aria-labelledby="pc-tab-${tabs}">${body}</div>`;
}
function searchHtml() {
  const result = PM.pcSearchMatches();
  const q = result.query.trim();
  const head = `<h2 class="search-heading">搜索 “${esc(q)}”</h2>`;
  if (!result.tracks.length && !result.albums.length) {
    return `${head}<p class="search-sub">没有找到匹配的音乐</p><div class="empty-state"><span class="empty-icon">${icon("search")}</span><h3>换一个关键词试试</h3><p>可以搜索歌曲名、艺术家、专辑或流派；也可以检查媒体库文件夹是否已扫描。</p><div class="search-quick"><button type="button" data-action="pc-search-suggest" data-query="夜间">夜间</button><button type="button" data-action="pc-search-suggest" data-query="雨停之前">雨停之前</button><button type="button" data-action="pc-search-suggest" data-query="爵士">爵士</button></div><button type="button" class="btn btn-secondary btn-sm empty-action" data-action="pc-clear-search">清除搜索</button></div>`;
  }
  return `${head}<p class="search-sub">找到 ${result.tracks.length} 首歌曲、${result.albums.length} 张专辑</p>
    ${result.tracks.length ? `<div class="section-head"><h2>歌曲</h2><span class="section-meta">${result.tracks.length} 首</span></div>${trackHeadHtml()}${trackListHtml(result.tracks, { context: "search", showAlbum: true })}` : ""}
    ${result.albums.length ? `<div class="section-head"><h2>专辑</h2><span class="section-meta">${result.albums.length} 张</span></div><div class="album-grid">${result.albums.map(albumCardHtml).join("")}</div>` : ""}`;
}
function albumHtml(album) {
  const tracks = album.trackObjs;
  const total = PM.albumDuration(album);
  const cue = album.format.indexOf("CUE") >= 0;
  return `<button type="button" class="page-back" data-action="pc-nav" data-view="library">${icon("chev-left")}返回音乐库</button>
    <section class="album-detail-head">
      <div class="album-detail-cover">${PM.cover(album)}</div>
      <div class="album-detail-info">
        <div class="album-detail-kicker">${esc(album.type)} <span class="meta-dot">·</span> ${album.year}</div>
        <h2>${esc(album.title)}</h2>
        <p class="album-detail-artist">${esc(album.artist)}</p>
        <div class="album-detail-meta"><span>${esc(album.genre)}</span><span class="meta-dot">·</span><span>${tracks.length} 首</span><span class="meta-dot">·</span><span>${PM.formatTime(total)}</span><span class="badge">${esc(album.format)}</span>${cue ? `<span class="badge teal">CUE 分轨</span>` : ""}</div>
        <div class="album-actions">
          <button type="button" class="btn btn-primary" data-action="pc-play-album" data-album="${album.id}">${icon("play")}播放全部</button>
          <button type="button" class="btn btn-secondary" data-action="pc-add-album-queue" data-album="${album.id}">${icon("plus")}加入队列</button>
          <button type="button" class="btn btn-ghost" data-action="pc-open-pair">${icon("smartphone")}在手机上听</button>
        </div>
      </div>
    </section>
    ${trackHeadHtml()}
    ${trackListHtml(tracks, { context: "album:" + album.id, showAlbum: false })}`;
}
function recentHtml() {
  const allowed = new Set(PM.tracks.map(function (t) { return t.id; }));
  const list = state.recent.filter(function (id) { return allowed.has(id); }).map(function (id) { return PM.getTrack(id); }).filter(Boolean);
  if (!list.length) return `<div class="empty-state"><span class="empty-icon">${icon("clock")}</span><h3>还没有播放记录</h3><p>从音乐库播放一张专辑，最近听过的歌曲会出现在这里。</p><button type="button" class="btn btn-primary btn-sm" data-action="pc-nav" data-view="library">去音乐库</button></div>`;
  return `<div class="section-head"><div><h2>最近播放</h2><span class="section-meta">最近听过的 ${list.length} 首</span></div></div>${trackHeadHtml()}${trackListHtml(list, { context: "recent", showAlbum: true })}`;
}
function favoritesHtml() {
  const list = PM.tracks.filter(function (t) { return state.favorites.has(t.id); });
  if (!list.length) return `<div class="empty-state"><span class="empty-icon">${icon("heart")}</span><h3>还没有收藏的歌曲</h3><p>在歌曲旁点击爱心，把喜欢的音乐留在这里。</p></div>`;
  return `<div class="section-head"><div><h2>收藏</h2><span class="section-meta">${list.length} 首</span></div></div>${trackHeadHtml()}${trackListHtml(list, { context: "pc-favorites", showAlbum: true })}`;
}

/* ---------- 所有歌曲（规范页） ---------- */
function currentBarHtml(current, canLocate, locateBlockedReason, followText) {
  const titleText = current ? "当前播放：" + current.title + " · " + current.artist : "队列为空，未在播放";
  const mainInner = `<span class="current-cover">${current ? PM.cover(current) : `<span class="current-cover-empty">${icon("music")}</span>`}</span><span class="current-copy"><span class="current-eyebrow">${icon(current ? "play" : "info")}${current ? "正在播放" : "未在播放"}</span><strong class="current-title">${current ? esc(current.title) + " · " + esc(current.artist) : "队列为空 · 从音乐库选择歌曲播放"}</strong></span>`;
  const main = canLocate && current
    ? `<button type="button" class="current-bar-main" data-action="pc-locate-current" aria-label="${esc(titleText)}，点击定位当前歌曲" title="定位当前歌曲">${mainInner}</button>`
    : `<div class="current-bar-main is-static">${mainInner}</div>`;
  return `<div class="pc-current-bar" role="region" aria-label="当前播放与定位">
    ${main}
    <span class="current-follow${canLocate ? "" : " is-paused"}">${icon(canLocate ? "check" : "info")}<span>${esc(followText)}</span></span>
    <button type="button" class="btn btn-secondary btn-sm current-locate-btn" data-action="pc-locate-current"${canLocate ? "" : ` disabled aria-disabled="true" title="${esc(locateBlockedReason || followText)}"`}>${icon("music")}定位当前</button>
  </div>`;
}
function orderRowsHtml(list) {
  const current = currentQueueTrack();
  return list.map(function (track, i) {
    const isCurrent = !!(current && current.id === track.id);
    const isLast = i === list.length - 1;
    return `<div class="track-row order-row${isCurrent ? " is-current" : ""}${track.missing ? " is-missing" : ""}" role="listitem" draggable="true" data-order-row data-order-index="${i}" data-track="${track.id}"${isCurrent ? ` data-current-row="pc" aria-current="true"` : ""}>
      <span class="order-handle" title="按住拖动调整顺序" aria-hidden="true">${icon("grip")}</span>
      <span class="order-index" aria-hidden="true">${String(i + 1).padStart(2, "0")}</span>
      <span class="order-copy"><strong>${esc(track.title)}</strong><span class="row-sub"><span class="row-sub-text">${esc(track.artist)} · ${esc(track.album)}</span>${rowFlags(track, isCurrent)}</span></span>
      <span class="order-duration">${PM.formatTime(track.duration)}</span>
      <span class="order-actions">
        <button type="button" class="order-btn" data-action="pc-order-up" data-index="${i}" aria-label="上移 ${esc(track.title)}" title="上移"${i === 0 ? " disabled" : ""}>${icon("chev-up")}<span>上移</span></button>
        <button type="button" class="order-btn" data-action="pc-order-down" data-index="${i}" aria-label="下移 ${esc(track.title)}" title="下移"${isLast ? " disabled" : ""}>${icon("chev-down")}<span>下移</span></button>
        <button type="button" class="order-btn" data-action="pc-order-top" data-index="${i}" aria-label="置顶 ${esc(track.title)}" title="置顶"${i === 0 ? " disabled" : ""}>${icon("chev-up")}<span>置顶</span></button>
        <button type="button" class="order-btn" data-action="pc-order-bottom" data-index="${i}" aria-label="置底 ${esc(track.title)}" title="置底"${isLast ? " disabled" : ""}>${icon("chev-down")}<span>置底</span></button>
      </span>
    </div>`;
  }).join("");
}
function allSongsHtml() {
  const pc = state.pc;
  const sort = pc.songSort || "custom";
  const dir = pc.songSortDir === "desc" ? "desc" : "asc";
  const editing = !!pc.orderEditing;
  const dirty = !!pc.orderDraftDirty;
  const searching = !!pc.search.trim();
  const current = currentQueueTrack();
  const listTracks = editing ? orderDraftTracks() : PM.sortTrackList(PM.tracks, sort, dir);
  const currentInList = !!(current && listTracks.some(function (t) { return t.id === current.id; }));
  let locateBlockedReason = "";
  if (!current) locateBlockedReason = "当前没有正在播放的歌曲";
  else if (editing) locateBlockedReason = "编辑顺序时暂停定位，保存或取消后可定位";
  else if (searching) locateBlockedReason = "搜索生效时不自动定位，请先清除搜索";
  else if (!currentInList) locateBlockedReason = "当前曲不在当前结果中";
  const canLocate = !locateBlockedReason;
  let followText = "";
  if (editing) followText = "编辑顺序中 · 已暂停跟随";
  else if (searching) followText = "搜索生效 · 不自动跟随";
  else if (!current) followText = "未在播放 · 不自动定位";
  else if (!currentInList) followText = "当前曲不在当前结果中";
  else if (pc.allSongsFollow !== false) followText = "跟随中 · 切歌时自动定位";
  else followText = "已暂停跟随 · 点击“定位当前”恢复";
  if (!PM.tracks.length) {
    return `<div class="pc-songs-page"><div class="empty-state"><span class="empty-icon">${icon("music")}</span><h3>曲库中还没有歌曲</h3><p>添加音乐文件夹或扫描媒体库后，歌曲会出现在这里；手机上传到保存目录的歌曲也会自动加入音乐库。</p><div class="empty-actions"><button type="button" class="btn btn-primary btn-sm" data-action="pc-scan">${icon("scan")}扫描媒体库</button><button type="button" class="btn btn-secondary btn-sm" data-action="pc-open-upload-dir">${icon("folder")}上传目录设置</button></div></div></div>`;
  }
  const sortOptions = [["custom", "自定义顺序"], ["title", "标题"], ["artist", "艺术家"], ["album", "专辑"], ["year", "年份"], ["duration", "时长"], ["added", "最近添加"]].map(function (item) {
    return `<option value="${item[0]}"${sort === item[0] ? " selected" : ""}>${item[1]}</option>`;
  }).join("");
  const dirNext = dir === "desc" ? "升序" : "降序";
  const dirDisabledReason = editing ? "编辑顺序时不可更改排序" : (sort === "custom" ? "自定义顺序不使用升序或降序" : "");
  const toolbarHint = editing
    ? "编辑顺序时排序与搜索已锁定；保存或取消后恢复"
    : (sort === "custom" ? "自定义顺序按手动调整的顺序显示，不使用升/降序" : "字段排序只影响显示，不修改手动顺序与播放队列；切回“自定义顺序”可编辑顺序");
  const normalRows = listTracks.map(function (track, index) { return trackRowHtml(track, { context: "all", showAlbum: true, index: index + 1 }); }).join("");
  const listHtml = editing
    ? `<div class="order-list-head" aria-hidden="true"><span></span><span>#</span><span>标题</span><span>时长</span><span>调整顺序</span></div><div class="track-list pc-all-songs-list" id="pc-all-songs-list" role="list" aria-label="自定义顺序草稿">${orderRowsHtml(listTracks)}</div>`
    : `${trackHeadHtml()}<div class="track-list pc-all-songs-list" id="pc-all-songs-list" role="list" aria-label="所有歌曲">${normalRows}</div>`;
  return `<div class="pc-songs-page">
    ${currentBarHtml(current, canLocate, locateBlockedReason, followText)}
    <div class="pc-songs-toolbar">
      <div class="songs-toolbar-left">
        <span class="songs-toolbar-label" id="pc-song-sort-label">排序方式</span>
        <span class="select-wrap">${icon("chev-down")}<select class="select" id="pc-song-sort" data-change="pc-song-sort" aria-labelledby="pc-song-sort-label"${editing ? ` disabled aria-disabled="true" title="编辑顺序时不可更改排序"` : ""}>${sortOptions}</select></span>
        <button type="button" class="btn btn-secondary btn-sm sort-dir-btn" data-action="pc-song-sort-dir" aria-label="${editing ? "编辑顺序时不可切换升序或降序" : "当前" + (dir === "desc" ? "降序" : "升序") + "，点击切换为" + dirNext}"${(editing || sort === "custom") ? ` disabled aria-disabled="true"` : ""} title="${editing ? "编辑顺序时不可更改排序" : (sort === "custom" ? "自定义顺序不使用升序或降序" : "切换为" + dirNext)}">${icon(dir === "desc" ? "chev-down" : "chev-up")}<span>${dir === "desc" ? "降序" : "升序"}</span></button>
        <span class="songs-toolbar-hint">${toolbarHint}</span>
      </div>
      <div class="songs-toolbar-right">
        ${!editing && sort === "custom" && !searching ? `<button type="button" class="btn btn-secondary btn-sm order-edit-btn" data-action="pc-order-edit">${icon("grip")}编辑顺序</button>` : ""}
      </div>
    </div>
    ${editing ? `<div class="order-edit-bar" role="region" aria-label="编辑自定义顺序">
      <div class="order-edit-copy">${icon("info")}<span><strong>正在编辑自定义顺序</strong><span>${dirty ? "有未保存的改动" : "尚未移动任何歌曲"}。拖动行或使用“上移 / 下移 / 置顶 / 置底”，按 Esc 取消；保存前不会影响播放队列与歌单。</span></span></div>
      <div class="order-edit-actions">
        <button type="button" class="btn btn-ghost btn-sm" data-action="pc-order-cancel">取消</button>
        <button type="button" class="btn btn-primary btn-sm" data-action="pc-order-save"${dirty ? "" : ` disabled aria-disabled="true" title="顺序没有改动"`}>${icon("check")}保存顺序</button>
      </div>
    </div>` : ""}
    ${listHtml}
  </div>`;
}

/* ---------- PC 设置、关于与更新 ---------- */
function switchButton(action, option, value, label) {
  return `<button type="button" class="switch" role="switch" aria-checked="${value ? "true" : "false"}" aria-label="${esc(label)}" data-action="${action}" ${option ? `data-option="${option}"` : ""}></button>`;
}
function aboutBrandHtml() {
  const formats = ["MP3", "FLAC", "WAV", "M4A / AAC", "ALAC", "AIFF", "APE", "Opus", "WMA", "WavPack", "DSF / DFF", "CUE"];
  return `<div class="about-card">
    <div class="about-brand-row">
      <span class="brand-mark" aria-hidden="true"><i></i><i></i><i></i></span>
      <div class="about-brand-copy"><strong>personal-music</strong><span>个人使用、本地优先的跨平台音乐播放器</span></div>
      <span class="badge outline">原型演示</span>
    </div>
    <p class="about-version">版本 v${esc(state.version)} · 构建 ${esc(state.build)} · 原型演示 <span class="about-platform">Windows 桌面端 · WASAPI 共享模式</span></p>
    <p class="about-desc">Windows 负责媒体库、音频引擎与内嵌服务；Android 负责远程播放、本地播放与回传电脑。</p>
    <p class="inline-note is-warning">${icon("info")}<span>当前为交互原型 v${esc(state.version)}，不是可下载的正式版本；仓库尚未附 LICENSE，也没有 Release。本页的许可与更新内容用于展示发布后的界面，不代表已开源或已发布。</span></p>
    <div class="format-list">${formats.map(function (f) { return `<span class="format-chip">${f}</span>`; }).join("")}</div>
  </div>`;
}
function releasesLinkHtml(label) {
  return `<a class="btn btn-secondary btn-sm" href="${PM.RELEASES_URL}" target="_blank" rel="noopener noreferrer">${icon("external")}${esc(label)}</a>`;
}
function updateCardHtml() {
  const u = state.update;
  const status = PM.updateStatusText();
  const checking = u.status === "checking";
  const cooling = !checking && !!(u.cooldownUntil && u.cooldownUntil > Date.now());
  const found = u.status === "found";
  const noAsset = u.status === "no_asset";
  const linkNeeded = ["found", "no_release", "no_asset", "failed", "rate_limited"].indexOf(u.status) >= 0;
  const linkLabel = found ? "前往 GitHub 下载" : (["no_release", "no_asset"].indexOf(u.status) >= 0 ? "打开 GitHub Releases" : "打开 Releases");
  const scenarios = [["found", "发现新版本"], ["latest", "已是最新版本"], ["newer", "当前版本较新"], ["no_release", "暂无正式发布"], ["no_asset", "无本平台安装包"], ["failed", "检查失败（网络或超时）"], ["rate_limited", "被 GitHub 限流"]];
  const options = scenarios.map(function (item) { return `<option value="${item[0]}"${u.demoScenario === item[0] ? " selected" : ""}>${item[1]}</option>`; }).join("");
  let extra = "";
  if (found) {
    extra = `<div class="release-notes"><strong>v${esc(u.foundVersion)} 更新说明（演示文本）</strong>
· 新增：播放模式四选一、歌单编辑与“存为歌单”、输出设备与上传目录设置。
· 改进：关于页更新提醒、隐私说明与无障碍体验。
以上内容为示例，未从网络获取。</div>`;
  } else if (noAsset) {
    extra = `<p class="inline-note is-warning">${icon("warning")}<span>发现 v${esc(u.foundVersion)}，但该 Release 没有 Windows 安装包。不会提示下载，可打开 Releases 查看详情。</span></p>`;
  }
  const autoNote = u.autoCheckEnabled ? "" : `<p class="update-last">自动检查已关闭，仍可手动检查。</p>`;
  const failNote = u.lastAutoCheckFailed ? `<p class="update-fail-note">${icon("warning")}<span>上次自动检查未成功（上次检查：${esc(PM.formatDateTime(u.lastCheckedAt))}）。自动检查失败不会弹窗或抢焦点，可在本卡手动重试。</span></p>` : "";
  const checkLabel = checking ? "正在检查…" : (cooling ? "冷却中…" : "检查更新");
  const checkTitle = cooling ? "手动检查间隔约 30 秒，稍后再试" : (checking ? "正在检查更新" : "立即检查 GitHub Releases（原型演示）");
  return `<div class="update-card" aria-live="polite">
    <div class="update-card-head">
      <div class="update-version"><span>更新</span><small>当前 v${esc(state.version)} · 构建 ${esc(state.build)}</small></div>
      <label class="update-auto pc-update-auto"><input type="checkbox" data-action="update-toggle-auto"${u.autoCheckEnabled ? " checked" : ""}><span>自动检查更新</span></label>
    </div>
    <div class="update-status is-${esc(status.tone)}" data-update-status="${esc(u.status)}" role="status">
      ${icon(updateStatusIcon(status.tone))}
      <div><strong>${esc(status.label)}</strong><span>${esc(status.detail)}</span></div>
    </div>
    ${extra}
    ${failNote}
    ${autoNote}
    <p class="update-last">上次检查：${esc(PM.formatDateTime(u.lastCheckedAt))}${u.autoCheckEnabled ? " · 自动检查约每 24 小时最多一次（启动约 15 秒后）" : ""}</p>
    <div class="update-actions">
      <button type="button" class="btn btn-primary btn-sm" data-action="update-check"${(checking || cooling) ? ` disabled aria-disabled="true" title="${esc(checkTitle)}"` : ""}${checking ? ` aria-busy="true"` : ""}>${icon(cooling ? "clock" : "scan")}${checkLabel}</button>
      ${linkNeeded ? releasesLinkHtml(linkLabel) : ""}
    </div>
    <p class="update-last">原型不实际联网、不自动下载或安装；更新卡是发布后行为的交互预览，所有结果由演示条件生成，不会发起真实请求。</p>
    <details class="demo-details">
      <summary>演示条件（仅原型）</summary>
      <div class="demo-row"><label for="pc-update-scenario">模拟检查结果</label><select id="pc-update-scenario" data-change="update-demo-scenario">${options}</select></div>
      <p class="demo-hint">“发现新版本”等状态只用于展示界面；未检查时不显示更新徽标。</p>
    </details>
  </div>`;
}
function aboutDocsHtml() {
  const meta = [["learning", "book"], ["disclaimer", "shield"], ["privacy", "lock"], ["licenses", "info"]];
  return `<div class="about-docs" role="group" aria-label="声明与许可">
    ${meta.map(function (item) {
      const doc = PM.aboutDocs[item[0]];
      if (!doc) return "";
      return `<button type="button" class="about-doc-item" data-action="about-open-doc" data-doc="${item[0]}">
        <span class="about-doc-icon">${icon(item[1])}</span>
        <span class="about-doc-copy"><strong>${esc(doc.title)}</strong><span>${esc(doc.subtitle || "")}</span></span>
        <span class="about-doc-open">${icon("chev-right")}</span>
      </button>`;
    }).join("")}
  </div>`;
}
function settingsHtml() {
  const theme = state.theme;
  const eqName = PM.eqCurrentName();
  const modeLabel = PM.eqModeLabels[state.eq.mode];
  const summary = PM.outputSummary();
  const uploadInfo = uploadDirInfo(state.pc.uploadDir);
  const deviceCounts = PM.pcConnectionCounts();
  const themeSeg = `<div class="segmented" role="group" aria-label="外观主题"><button type="button" data-action="set-theme" data-theme="dark" aria-pressed="${theme === "dark" ? "true" : "false"}">深色</button><button type="button" data-action="set-theme" data-theme="light" aria-pressed="${theme === "light" ? "true" : "false"}">浅色</button></div>`;
  const outputLabel = "输出设备：" + summary.title + "。" + summary.detail + "。点击更改";
  return `<div class="pc-settings">
    <div class="settings-grid">
      <section class="settings-group" aria-labelledby="pc-set-appearance">
        <h2 class="settings-group-title" id="pc-set-appearance">外观与体验</h2>
        <div class="settings-card">
          <div class="settings-row"><div class="row-label"><strong>外观</strong><span class="desc">深色适合夜间，浅色适合白天；桌面端与 App 共用同一偏好。</span></div><div class="row-end">${themeSeg}</div></div>
          <div class="settings-row"><div class="row-label"><strong>启动时自动扫描</strong><span class="desc">应用打开后在后台检查媒体库文件夹的变化。</span></div><div class="row-end">${switchButton("toggle-option", "autoScan", state.options.autoScan, "启动时自动扫描")}</div></div>
        </div>
      </section>
      <section class="settings-group" aria-labelledby="pc-set-playback">
        <h2 class="settings-group-title" id="pc-set-playback">播放与音效</h2>
        <div class="settings-card">
          <button type="button" class="settings-row" data-action="pc-open-eq"><div class="row-label"><strong>音效</strong><span class="desc">当前：${esc(eqName)} · ${esc(modeLabel)}。双端共用预设与参数，输出设备不随 EQ 预设保存。</span></div><span class="row-end"><span class="badge">${esc(modeLabel)}</span>${icon("chev-right")}</span></button>
          <button type="button" class="settings-row output-settings-row${summary.unavailable ? " is-unavailable" : ""}" data-action="pc-open-output" aria-haspopup="dialog" aria-label="${esc(outputLabel)}">
            <span class="row-label"><strong>输出设备</strong><span class="desc">WASAPI 共享模式 · 仅影响 Windows 输出；与 EQ 专业模式共用同一设置，不随预设保存。</span></span>
            <span class="row-end output-row-end"><span class="output-row-copy"><strong>${esc(summary.title)}</strong><span>${esc(summary.detail)}</span></span>${icon("chev-right")}</span>
          </button>
          <div class="settings-row"><div class="row-label"><strong>响度归一化</strong><span class="desc">按曲目或专辑响度补偿音量，避免忽大忽小。</span></div><div class="row-end">${switchButton("eq-loudness", "", state.eq.replayGain !== "off", "响度归一化")}</div></div>
        </div>
      </section>
      <section class="settings-group" aria-labelledby="pc-set-library">
        <h2 class="settings-group-title" id="pc-set-library">媒体库</h2>
        <div class="settings-card">
          <div class="settings-row"><div class="row-label"><strong>音乐文件夹</strong><span class="desc">${esc(D.musicRoot)} · ${PM.albums.length} 张专辑 · ${PM.tracks.length} 首歌曲</span></div><div class="row-end"><button type="button" class="btn btn-secondary btn-sm" data-action="pc-scan">${icon("scan")}扫描媒体库</button></div></div>
          <div class="settings-row upload-dir-row">
            <div class="row-label">
              <strong>上传音乐保存目录</strong>
              <span class="desc">手机上传的歌曲会保存到这里，并自动加入音乐库。更改只影响之后发起的上传，旧文件与在传任务不变。</span>
              <span class="path-line"><code class="path-code">${esc(state.pc.uploadDir)}</code><span class="badge ${uploadInfo.ok ? "success" : "warning"}">${esc(uploadInfo.label)}</span></span>
              ${uploadInfo.ok ? "" : `<span class="field-error">${esc(uploadInfo.message)}</span>`}
            </div>
            <div class="row-end upload-dir-actions">
              <button type="button" class="btn btn-secondary btn-sm" data-action="pc-open-upload-dir" aria-haspopup="dialog">${icon("folder")}更改…</button>
              <button type="button" class="btn btn-ghost btn-sm" data-action="pc-open-upload-folder">${icon("folder-open")}打开文件夹</button>
            </div>
          </div>
          <div class="settings-row"><div class="row-label"><strong>扫描时拆分 CUE 整轨</strong><span class="desc">整轨 APE / FLAC 搭配 .cue 文件时，按分轨显示并支持逐段播放；CUE 分轨共享物理文件，标签只读。</span></div><div class="row-end">${switchButton("toggle-option", "cueSplit", state.options.cueSplit, "扫描时拆分 CUE 整轨")}</div></div>
          <div class="settings-row"><div class="row-label"><strong>上次扫描</strong><span class="desc">${esc(D.lastScan)} · 所有歌曲与封面已是最新</span></div><div class="row-end"><span class="badge success">已是最新</span></div></div>
        </div>
        <p class="app-note">${icon("info")}<span>手机上传是显式操作，只有已配对设备可以发起；上传任务在创建时固定目标目录，更改设置不会改动已有任务。</span></p>
      </section>
      <section class="settings-group" aria-labelledby="pc-set-connect">
        <h2 class="settings-group-title" id="pc-set-connect">手机连接</h2>
        <div class="settings-card">
          <button type="button" class="settings-row" data-action="pc-open-pair"><div class="row-label"><strong>局域网连接</strong><span class="desc">手机与电脑优先在局域网直连；外网访问请使用 Tailscale 等组网工具或自建 HTTPS 地址。</span></div><span class="row-end"><span class="status-dot${deviceCounts.online ? "" : " is-off"}"></span>${deviceCounts.online ? "在线" : "未连接"}${icon("chev-right")}</span></button>
        </div>
        <p class="app-note">${icon("shield")}<span>音频与曲库不经过项目服务器；经 Tailscale 或自建 HTTPS 访问时，流量可能经你所选的通道。项目没有中转服务器，详见<button type="button" class="linky" data-action="about-open-doc" data-doc="privacy">隐私说明</button>。</span></p>
      </section>
      <section class="settings-group" aria-labelledby="pc-set-about">
        <h2 class="settings-group-title" id="pc-set-about">关于</h2>
        ${aboutBrandHtml()}
        ${updateCardHtml()}
        ${aboutDocsHtml()}
        <a class="about-repo-link" href="https://github.com/a845742985/personal-music" target="_blank" rel="noopener noreferrer">${icon("external")}<span>源代码仓库：github.com/a845742985/personal-music</span></a>
      </section>
    </div>
  </div>`;
}

/* ---------- 底部播放器与队列 ---------- */
function playerHtml() {
  const player = state.pc.player;
  const track = currentQueueTrack();
  const duration = track ? (track.duration || 1) : 0;
  const progress = track ? Math.max(0, Math.min(duration, player.progress)) : 0;
  const volume = player.muted ? 0 : player.volume;
  const canPrev = !!track && PM.canPrev("pc");
  const canNext = !!track && PM.canNext("pc");
  const nowBlock = track
    ? `<div class="player-now-cover">${PM.cover(track)}</div>
       <button type="button" class="player-now-main" data-action="pc-open-player" aria-label="打开正在播放：${esc(track.title)}"><strong>${esc(track.title)}</strong><span>${esc(track.artist)}</span></button>
       ${favButton(track)}`
    : `<div class="player-now-cover"><span class="cover player-now-empty-cover">${icon("music")}</span></div>
       <div class="player-now-main player-now-empty"><strong>队列为空 · 从音乐库选择歌曲播放</strong><span>播放歌曲后这里会显示当前曲目与收藏</span></div>`;
  return `<footer class="pc-player" aria-label="播放控制"${state.pc.menuOpen ? ` inert aria-hidden="true"` : ""}>
    <div class="player-now">${nowBlock}</div>
    <div class="player-center">
      <div class="player-controls">
        ${playModeButton("pc")}
        <button type="button" class="icon-btn" data-action="pc-prev" aria-label="上一首" title="上一首"${canPrev ? "" : " disabled"}>${icon("prev")}</button>
        <button type="button" class="player-play" data-action="pc-play-pause" aria-label="${track && player.playing ? "暂停" : "播放"}"${track ? "" : ` disabled title="队列为空"`}>${icon(track && player.playing ? "pause" : "play")}</button>
        <button type="button" class="icon-btn" data-action="pc-next" aria-label="下一首" title="下一首"${canNext ? "" : " disabled"}>${icon("next")}</button>
      </div>
      <div class="player-progress">
        <span class="player-time" data-time="pc-cur">${PM.formatTime(track ? progress : 0)}</span>
        <input class="range" type="range" data-range="pc-seek" min="0" max="${duration}" step="1" value="${Math.floor(progress)}" style="--val:${track ? PM.rangePct(progress, 0, duration) : 0}%" aria-label="播放进度"${track ? "" : " disabled"}>
        <span class="player-time is-duration" data-time="pc-dur">${PM.formatTime(duration)}</span>
      </div>
    </div>
    <div class="player-right">
      <button type="button" class="icon-btn has-label" data-action="pc-open-eq" aria-label="打开音效设置">${icon("sliders")}<span>音效</span></button>
      <button type="button" class="icon-btn has-label" data-action="pc-open-player" aria-label="查看歌词与正在播放"${track ? "" : " disabled"}>${icon("lyrics")}<span>歌词</span></button>
      <button type="button" class="icon-btn${state.pc.queueOpen ? " is-active" : ""}" data-action="pc-toggle-queue" aria-label="播放队列" aria-pressed="${state.pc.queueOpen ? "true" : "false"}">${icon("list-music")}</button>
      <div class="volume-wrap">
        <button type="button" class="icon-btn" data-action="pc-mute" aria-label="${player.muted || player.volume === 0 ? "取消静音" : "静音"}" data-volume-label="pc">${icon(volume === 0 ? "volume-x" : "volume")}</button>
        <input class="range" type="range" data-range="pc-volume" min="0" max="100" step="1" value="${Math.round(volume * 100)}" style="--val:${Math.round(volume * 100)}%" aria-label="音量">
      </div>
    </div>
  </footer>`;
}
function queueHtml() {
  const player = state.pc.player;
  const queueLen = player.queue.length;
  const current = currentQueueTrack();
  const items = player.queue.map(function (id, index) {
    const track = PM.getTrack(id);
    if (!track) return "";
    const isCurrent = index === player.index;
    return `<div class="queue-row${isCurrent ? " is-current" : ""}"${isCurrent ? ` data-current-row="pc"` : ""}>
      <button type="button" class="queue-item${isCurrent ? " is-current" : ""}" data-action="pc-play-queue-index" data-index="${index}" aria-label="播放 ${esc(track.title)}${track.missing ? "（文件不可用）" : ""}">
        <span class="mini-cover">${PM.cover(track)}</span>
        <span class="queue-item-copy"><strong>${esc(track.title)}</strong><span>${esc(track.artist)} · ${PM.formatTime(track.duration)}${track.missing ? " · 文件不可用" : ""}</span></span>
      </button>
      <div class="queue-tools">
        <button type="button" class="icon-btn queue-tool" data-action="pc-queue-up" data-index="${index}" data-track="${id}" aria-label="上移 ${esc(track.title)}" title="上移"${index === 0 ? " disabled" : ""}>${icon("chev-up")}</button>
        <button type="button" class="icon-btn queue-tool" data-action="pc-queue-down" data-index="${index}" data-track="${id}" aria-label="下移 ${esc(track.title)}" title="下移"${index === queueLen - 1 ? " disabled" : ""}>${icon("chev-down")}</button>
        <button type="button" class="icon-btn queue-tool" data-action="pc-queue-remove" data-index="${index}" data-track="${id}" aria-label="从队列移除 ${esc(track.title)}" title="移除">${icon("trash")}</button>
      </div>
    </div>`;
  }).join("");
  const status = !queueLen ? "队列为空" : (player.playing ? "正在播放" : "已暂停");
  const clearReason = queueLen === 0 ? "队列为空，无需清空" : (queueLen === 1 ? "队列中只有当前歌曲，无需清空" : "");
  return `<aside class="queue-panel" aria-label="播放队列">
    <div class="queue-head">
      <div class="queue-head-copy"><h2>播放队列</h2><p>${queueLen} 首 · ${status}${queueLen ? " · " + esc(PM.playModeLabel("pc")) : ""}</p></div>
      <div class="queue-head-actions">
        <button type="button" class="small-link queue-save-link" data-action="pc-queue-save-playlist"${queueLen ? "" : ` disabled aria-disabled="true" title="队列为空，无法存为歌单"`} aria-label="将播放队列存为歌单">${icon("plus")}<span>存为歌单</span></button>
        <button type="button" class="small-link queue-clear-link" data-action="pc-queue-clear"${queueLen > 1 ? "" : ` disabled aria-disabled="true" title="${clearReason}"`}>清空</button>
        <button type="button" class="icon-btn" data-action="pc-toggle-queue" aria-label="关闭播放队列">${icon("x")}</button>
      </div>
    </div>
    <div class="queue-list">${items || `<div class="empty-state"><span class="empty-icon">${icon("list-music")}</span><h3>队列是空的</h3><p>从音乐库播放专辑、歌单或歌曲，队列会出现在这里。</p></div>`}</div>
    <p class="queue-foot-note">${queueLen ? `当前：${esc(current ? current.title : "未在播放")}${queueLen === 1 ? " · 单曲队列：顺序播放播完停止，其余模式会重复当前歌曲" : ""}` : "队列为空时仍可切换播放模式，模式偏好会被保存。"}</p>
  </aside>`;
}

/* ---------- 沉浸式正在播放 ---------- */
function nowPlayingHtml() {
  const player = state.pc.player;
  const track = currentQueueTrack();
  const entering = state.pc.nowPlayingAnimate === true;
  const rootClass = "np-overlay" + (entering ? " is-entering" : "");
  if (!track) {
    return `<section class="${rootClass}" role="dialog" aria-modal="true" aria-label="正在播放" data-dialog="true">
      <div class="np-ambient" aria-hidden="true"></div>
      <div class="np-head">
        <button type="button" class="icon-btn" data-action="pc-close-player" aria-label="关闭播放页" data-autofocus>${icon("chev-down")}</button>
        <span class="np-eyebrow">正在播放 <span>·</span> 来自电脑曲库</span>
        <span class="np-head-spacer" aria-hidden="true"></span>
      </div>
      <div class="np-empty np-empty-full" role="status">${icon("music")}<strong>当前没有正在播放的歌曲</strong><span>队列为空。从音乐库选择歌曲或专辑后，这里会显示封面、歌词与播放控制。</span></div>
    </section>`;
  }
  const duration = track.duration || 1;
  const progress = Math.max(0, Math.min(duration, player.progress));
  const lines = PM.parseLrc(track.lyrics).filter(function (line) { return line.text; });
  const hasLyrics = lines.length > 0;
  const reason = readonlyReason(track);
  const writable = !reason;
  const canPrev = PM.canPrev("pc");
  const canNext = PM.canNext("pc");
  const lyrics = hasLyrics
    ? `<div class="np-lyrics" data-lyrics="pc" data-active-lyric="-1">${lyricLinesHtml(track)}</div>`
    : `<div class="np-empty">${icon("lyrics")}<strong>这首歌还没有歌词</strong><span>可以从 LRCLIB 等在线源匹配同步歌词，匹配结果会保存在本机。</span><button type="button" class="btn-glass" data-action="pc-match-lyrics" data-track="${track.id}">${icon("search")}从在线歌词源匹配</button><span class="np-privacy-hint">点击匹配时会把歌曲标题、艺人、专辑与时长发送给 LRCLIB，仅在点击时发生。</span></div>`;
  const editButton = writable
    ? `<button type="button" class="btn-glass np-edit-btn" data-action="pc-open-tag" data-track="${track.id}">${icon("edit")}编辑歌曲信息</button>`
    : `<button type="button" class="btn-glass np-edit-btn is-readonly" data-action="pc-open-tag" data-track="${track.id}" aria-disabled="true" aria-label="标签只读：${esc(reason)}" title="只读：${esc(reason)}">${icon("lock")}标签只读</button>`;
  const badges = `<div class="np-info-badges"><span class="badge">${esc(track.format)}</span>${track.missing ? `<span class="badge warning">${icon("warning")}文件不可用</span>` : ""}${!writable ? `<span class="badge outline">${icon("lock")}标签只读</span>` : ""}</div>`;
  return `<section class="${rootClass}" role="dialog" aria-modal="true" aria-label="正在播放：${esc(track.title)}" data-dialog="true" data-track-id="${track.id}" style="--p2:${track.colors[1]};--p3:${track.colors[2]}">
    <div class="np-ambient" aria-hidden="true"></div>
    <div class="np-head">
      <button type="button" class="icon-btn" data-action="pc-close-player" aria-label="关闭播放页" data-autofocus>${icon("chev-down")}</button>
      <span class="np-eyebrow">正在播放 <span>·</span> 来自电脑曲库</span>
      <span class="np-head-spacer" aria-hidden="true"></span>
    </div>
    <div class="np-content">
      <div class="np-left">
        <div class="np-cover">${PM.cover(track)}</div>
        <div class="np-info">
          <h2>${esc(track.title)}</h2>
          <p>${esc(track.artist)} · ${esc(track.album)}</p>
          ${badges}
          ${track.missing ? `<p class="np-warning">${icon("warning")}文件不可用：播放时会跳过并提示，歌单成员与自定义顺序保持不变。</p>` : ""}
        </div>
        <div class="np-left-actions">
          ${favButton(track, "np-fav-btn")}
          <button type="button" class="btn-glass np-add-playlist-btn" data-action="pc-open-add-to-playlist" data-track="${track.id}" aria-label="添加到歌单" aria-haspopup="dialog" title="添加到歌单">${icon("plus")}<span>添加到歌单</span></button>
        </div>
      </div>
      <div class="np-right">
        <div class="np-lyrics-head"><h3>歌词</h3><span class="np-lyrics-source">${icon("lyrics")}${hasLyrics ? esc(PM.lyricsSourceText(track)) : "等待匹配"}</span></div>
        ${lyrics}
        <div class="np-progress-row">
          <span class="np-time" data-time="pc-cur">${PM.formatTime(progress)}</span>
          <input class="range" type="range" data-range="pc-seek" min="0" max="${duration}" step="1" value="${Math.floor(progress)}" style="--val:${PM.rangePct(progress, 0, duration)}%" aria-label="播放进度">
          <span class="np-time right" data-time="pc-dur">${PM.formatTime(duration)}</span>
        </div>
        <div class="np-controls">
          ${playModeButton("pc", "np-mode-btn btn-glass")}
          <button type="button" class="icon-btn" data-action="pc-prev" aria-label="上一首"${canPrev ? "" : " disabled"}>${icon("prev")}</button>
          <button type="button" class="np-play" data-action="pc-play-pause" aria-label="${player.playing ? "暂停" : "播放"}">${icon(player.playing ? "pause" : "play")}</button>
          <button type="button" class="icon-btn" data-action="pc-next" aria-label="下一首"${canNext ? "" : " disabled"}>${icon("next")}</button>
        </div>
        <div class="np-footer">
          ${editButton}
          <button type="button" class="btn-glass" data-action="pc-open-eq">${icon("sliders")}音效</button>
        </div>
      </div>
    </div>
  </section>`;
}

/* ---------- 模态：音效 / 标签 / 配对 ---------- */
PM.pcPrepareTagDraft = function (trackId) {
  const track = PM.getTrack(trackId);
  if (!track) return;
  state.pc.tagDraft = {
    trackId: trackId,
    title: track.title,
    artist: track.artist,
    album: track.album,
    year: String(track.year || ""),
    genre: track.genre || "",
    trackNo: String(track.trackNo || ""),
    lyrics: track.lyrics || "",
    coverPreview: null
  };
};
function eqModalHtml() {
  return `<div class="overlay" data-backdrop="pc-close-modal" role="dialog" aria-modal="true" aria-labelledby="pc-eq-title" data-dialog="true">
    <div class="modal modal-eq">
      <div class="modal-head"><div><h2 id="pc-eq-title">音效</h2><p>同一套预设与参数，让 Windows 与 Android 听感一致；输出设备在专业模式中管理，不随 EQ 预设保存。</p></div><button type="button" class="icon-btn close-btn" data-action="pc-close-modal" aria-label="关闭音效设置" data-autofocus>${icon("x")}</button></div>
      <div class="modal-body">${PM.eqMarkup("pc")}</div>
      <div class="modal-foot"><span class="left"><button type="button" class="eq-reset-link" data-action="eq-reset">${icon("scan")}恢复默认</button></span><button type="button" class="btn btn-primary btn-sm" data-action="pc-close-modal">完成</button></div>
    </div>
  </div>`;
}
function tagModalHtml() {
  const draft = state.pc.tagDraft;
  if (!draft) return "";
  const track = PM.getTrack(draft.trackId);
  if (!track) return "";
  const reason = readonlyReason(track);
  const writable = !reason;
  const disabled = writable ? "" : " disabled";
  const preview = draft.coverPreview ? `<img class="cover" src="${esc(draft.coverPreview)}" alt="新封面预览">` : PM.cover(track);
  const coverHint = draft.coverPreview ? "新封面仅在保存成功后写入；取消不会改动当前封面。" : (track.coverImage ? "当前显示已保存的自定义封面；选择新图片后会在保存时一并写入。" : "支持 JPG / PNG，会缩放为专辑封面并随文字一次保存。");
  return `<div class="overlay" data-backdrop="pc-close-modal" role="dialog" aria-modal="true" aria-labelledby="pc-tag-title" data-dialog="true">
    <div class="modal modal-tag">
      <div class="modal-head"><div><h2 id="pc-tag-title">编辑歌曲信息</h2><p>${writable ? "修改会写入本地文件的标签；封面与文字一次保存，成功后元数据版本 +1。" : "只读曲目：可以查看，但不能保存修改。"}</p></div><button type="button" class="icon-btn close-btn" data-action="pc-close-modal" aria-label="取消并关闭">${icon("x")}</button></div>
      <div class="modal-body">
        ${writable ? "" : `<p class="inline-note is-warning tag-readonly-note">${icon("lock")}<span>只读原因：${esc(reason)}。仍可查看当前字段与歌词。</span></p>`}
        <div class="tag-layout">
          <div class="tag-cover-area">
            <div id="tag-cover-preview">${preview}</div>
            <button type="button" class="btn btn-secondary btn-sm" data-action="pc-pick-cover"${disabled}>${icon("upload")}更换封面</button>
            <input type="file" id="tag-cover-file" accept="image/*" class="sr-only" tabindex="-1"${disabled}>
            <p class="tag-cover-hint">${coverHint}</p>
          </div>
          <div>
            <div class="form-grid">
              <div class="form-field full"><label for="tag-title">标题</label><input class="input" id="tag-title" type="text" value="${esc(draft.title)}" autocomplete="off"${disabled} data-autofocus></div>
              <div class="form-field"><label for="tag-artist">艺术家</label><input class="input" id="tag-artist" type="text" value="${esc(draft.artist)}" autocomplete="off"${disabled}></div>
              <div class="form-field"><label for="tag-album">专辑</label><input class="input" id="tag-album" type="text" value="${esc(draft.album)}" autocomplete="off"${disabled}></div>
              <div class="form-field"><label for="tag-year">年份</label><input class="input" id="tag-year" type="number" min="0" max="9999" value="${esc(draft.year)}"${disabled}></div>
              <div class="form-field"><label for="tag-genre">流派</label><input class="input" id="tag-genre" type="text" value="${esc(draft.genre)}" autocomplete="off"${disabled}></div>
              <div class="form-field"><label for="tag-trackno">音轨号</label><input class="input" id="tag-trackno" type="number" min="1" max="999" value="${esc(draft.trackNo)}"${disabled}></div>
              <div class="form-field"><label for="tag-format">格式</label><input class="input" id="tag-format" type="text" value="${esc(track.format)}" disabled></div>
            </div>
            <div class="tag-lyrics-block">
              <div class="tag-lyrics-head"><label for="tag-lyrics">歌词</label><button type="button" class="linky" data-action="pc-tag-match-lyrics"${disabled}>${icon("search")}从在线歌词源匹配</button></div>
              <textarea class="textarea" id="tag-lyrics" spellcheck="false" aria-describedby="tag-lyrics-hint"${disabled}>${esc(draft.lyrics)}</textarea>
              <p class="field-hint" id="tag-lyrics-hint">使用 LRC 时间标签保存同步歌词，例如 [00:16.00] 歌词内容；不写时间也能保存为纯文本歌词。在线匹配仅在点击时把歌曲标题、艺人、专辑与时长发送给 LRCLIB。</p>
              <span class="tag-source-note">${icon("lyrics")}当前来源：${hasLyrics(track) ? esc(PM.lyricsSourceText(track)) : "暂无"} · 元数据版本 v${track.metadataVersion || 1}</span>
            </div>
          </div>
        </div>
      </div>
      <div class="modal-foot"><button type="button" class="btn btn-ghost btn-sm" data-action="pc-close-modal">取消</button><button type="button" class="btn btn-primary btn-sm" data-action="pc-tag-save"${disabled}>${writable ? "保存标签" : "只读，无法保存"}</button></div>
    </div>
  </div>`;
}
function hasLyrics(track) { return PM.hasLyrics(track); }
function pairModalHtml() {
  const devices = state.pc.devices || [];
  const deviceHtml = devices.map(function (device) {
    return `<div class="device-row"><span class="device-icon">${icon("smartphone")}</span><span class="device-copy"><strong>${esc(device.name)}</strong><span><span class="status-dot${device.online ? "" : " is-off"}"></span>${esc(device.info)}</span></span><button type="button" class="btn btn-ghost btn-sm" data-action="pc-unpair-device" data-device="${device.id}" aria-label="解除与 ${esc(device.name)} 的配对">解除</button></div>`;
  }).join("");
  return `<div class="overlay" data-backdrop="pc-close-modal" role="dialog" aria-modal="true" aria-labelledby="pc-pair-title" data-dialog="true">
    <div class="modal modal-pair">
      <div class="modal-head"><div><h2 id="pc-pair-title">连接你的手机</h2><p>在同一局域网内扫码即可，不需要注册账号；项目没有中转服务器，若使用 Tailscale 或自建 HTTPS，流量会经你选择的网络通道。</p></div><button type="button" class="icon-btn close-btn" data-action="pc-close-modal" aria-label="关闭配对窗口" data-autofocus>${icon("x")}</button></div>
      <div class="modal-body">
        <div class="pair-layout">
          <div class="qr-card">
            <div class="qr-box">${PM.fakeQr("personal-music-pair-demo")}</div>
            <p class="qr-caption">演示二维码（不可扫描）<br>真实版本用于 App 扫码配对</p>
            <div class="pair-pin"><span>PIN</span><strong class="pin-code">482 917</strong></div>
          </div>
          <div class="pair-details">
            <h3>家里的电脑</h3>
            <p class="pair-lead">打开手机上的 personal-music，选择“连接电脑”，然后扫描左侧二维码或手动输入地址与 PIN。</p>
            <div class="pair-url"><span>局域网地址</span><strong>http://192.168.3.8:52134</strong><span class="badge accent">LAN</span></div>
            <ol class="pair-steps"><li>在 App 的“连接电脑”里扫描二维码，或输入上面的地址与 PIN。</li><li>配对成功后，手机会收到一个独立的访问令牌，可以随时在本页解除。</li><li>外网访问建议使用 Tailscale，或自建 HTTPS 地址；不要在公网明文暴露服务。</li></ol>
            <div class="device-section"><div class="device-section-head"><h4>已配对设备</h4><span class="text-muted device-count">${devices.length} 台</span></div>${deviceHtml || `<p class="pair-lead">还没有配对设备。</p>`}</div>
            <p class="privacy-note">${icon("lock")}<span>配对 PIN 只在当前配对窗口有效；每个设备使用独立令牌，桌面端只保存令牌哈希，可单设备吊销。App 不展示也不控制 PC 的输出设备；局域网连接、组网中继与隐私边界详见设置中的隐私说明。</span></p>
          </div>
        </div>
      </div>
      <div class="modal-foot"><button type="button" class="btn btn-primary btn-sm" data-action="pc-close-modal">完成</button></div>
    </div>
  </div>`;
}

/* ---------- 模态：播放模式 ---------- */
function playModeModalHtml() {
  const current = PM.playMode("pc");
  const queueLen = state.pc.player.queue.length;
  const options = ["sequential", "repeatAll", "repeatOne", "shuffle"].map(function (mode) {
    const def = PM.playModes[mode];
    const active = current === mode;
    return `<label class="choice-option play-mode-option${active ? " is-selected" : ""}">
      <input type="radio" class="sr-only" name="pc-play-mode" value="${mode}" data-action="pc-set-play-mode" data-mode="${mode}"${active ? ` checked aria-checked="true" data-autofocus` : ` aria-checked="false"`}>
      <span class="choice-radio" aria-hidden="true"></span>
      <span class="choice-icon" aria-hidden="true">${icon(def.icon)}</span>
      <span class="choice-copy"><strong>${esc(def.label)}${active ? `<span class="badge accent">当前</span>` : ""}</strong><span>${esc(def.desc)}</span></span>
      <span class="choice-check" aria-hidden="true">${icon("check")}</span>
    </label>`;
  }).join("");
  let hint = "切换模式不会打断当前播放、不改变队列顺序、当前曲目或进度。";
  if (!queueLen) hint = "队列为空：仍可先选好模式，开始播放后生效；空队列不会自动播放。";
  else if (queueLen === 1) hint = "队列只有 1 首：顺序播放播完停止；列表循环、单曲循环与随机都会继续播放这首歌。";
  return `<div class="overlay" data-backdrop="pc-close-modal" role="dialog" aria-modal="true" aria-labelledby="pc-play-mode-title" data-dialog="true">
    <div class="modal modal-play-mode">
      <div class="modal-head"><div><h2 id="pc-play-mode-title">播放模式</h2><p>四种模式单选；模式按设备分别保存，不同步到手机，也不改变输出设备。</p></div><button type="button" class="icon-btn close-btn" data-action="pc-close-modal" aria-label="关闭播放模式">${icon("x")}</button></div>
      <div class="modal-body">
        <div class="choice-list play-mode-list" role="radiogroup" aria-labelledby="pc-play-mode-title">${options}</div>
        <p class="inline-note is-info">${icon("info")}<span>${esc(hint)}</span></p>
        <p class="field-hint">单曲循环下仍可手动切换上一首或下一首（按列表循环的首尾规则）；随机模式只生成播放次序，不会重排队列本身。</p>
      </div>
      <div class="modal-foot"><span class="left modal-foot-note">当前：${esc(PM.playModeLabel("pc"))}</span><button type="button" class="btn btn-secondary btn-sm" data-action="pc-close-modal">关闭</button></div>
    </div>
  </div>`;
}

/* ---------- 模态：输出设备 ---------- */
function outputModalHtml() {
  const output = state.pc.output;
  const summary = PM.outputSummary();
  const devices = output.devices || [];
  const activeDevices = devices.filter(function (device) { return device.active; });
  const explicitUnavailable = summary.mode === "explicit" && summary.unavailable;
  const systemDefault = PM.outputDevice(output.systemDefaultId);
  const systemDefaultReady = !!(systemDefault && systemDefault.active);
  const followDetail = systemDefaultReady ? "当前：" + systemDefault.name + " · " + systemDefault.detail : "未检测到可用的系统默认输出设备";
  const followChecked = summary.mode !== "explicit";
  const followOption = `<label class="choice-option output-option${followChecked ? " is-selected" : ""}">
    <input type="radio" class="sr-only" name="pc-output-device" value="follow" data-action="pc-output-choose" data-mode="follow"${followChecked ? ` checked aria-checked="true"${explicitUnavailable ? "" : " data-autofocus"}` : ` aria-checked="false"`}>
    <span class="choice-radio" aria-hidden="true"></span>
    <span class="choice-copy"><strong>跟随系统默认${!systemDefaultReady ? `<span class="badge warning">当前无设备</span>` : ""}</strong><span>${esc(followDetail)}。系统默认变化时自动跟随，不保存具体设备 ID。</span></span>
    <span class="choice-check" aria-hidden="true">${icon("check")}</span>
  </label>`;
  const deviceOptions = activeDevices.map(function (device) {
    const selected = summary.mode === "explicit" && output.endpointId === device.id;
    const isDefault = output.systemDefaultId === device.id;
    return `<label class="choice-option output-option${selected ? " is-selected" : ""}">
      <input type="radio" class="sr-only" name="pc-output-device" value="${esc(device.id)}" data-action="pc-output-choose" data-mode="explicit" data-device="${esc(device.id)}"${selected ? ` checked aria-checked="true" data-autofocus` : ` aria-checked="false"`}>
      <span class="choice-radio" aria-hidden="true"></span>
      <span class="choice-copy"><strong>${esc(device.name)}${isDefault ? `<span class="badge accent">系统默认</span>` : ""}</strong><span>${esc(device.detail)} · ${esc(device.container)}</span></span>
      <span class="choice-check" aria-hidden="true">${icon("check")}</span>
    </label>`;
  }).join("");
  const unavailableRow = explicitUnavailable ? `<div class="output-unavailable" role="group" aria-labelledby="pc-output-unavailable-title">
    <span class="output-unavailable-icon">${icon("volume-x")}</span>
    <div class="choice-copy"><strong id="pc-output-unavailable-title">当前选择（不可用）<span class="badge danger">已断开</span></strong><span>${esc(summary.detail)}</span><p>所选输出设备已断开，播放已暂停；不会自动改投扬声器。请改回跟随系统默认，或选择下方其他活动设备。同一端点重新接入后只恢复绑定，不会自动继续播放。</p></div>
    <button type="button" class="btn btn-secondary btn-sm" data-action="pc-output-choose" data-mode="follow" data-autofocus>改回跟随系统默认</button>
  </div>` : "";
  const errorHtml = state.pc.outputDialog && state.pc.outputDialog.error ? `<p class="form-error" role="alert">${icon("warning")}<span>${esc(state.pc.outputDialog.error)}</span></p>` : "";
  const target = outputDemoTarget();
  let demoHtml = `<p class="demo-hint">没有可演示的输出设备。</p>`;
  if (target) {
    const actionText = target.active ? "断开" : "重新接入";
    const actionHint = target.active ? "模拟拔出或禁用该端点。显式选择时暂停并显示“当前选择（不可用）”；跟随模式下会显示“未检测到输出设备”，都不会自动改投扬声器。" : "模拟同一端点重新接入；只恢复可用与绑定，不自动恢复播放。";
    demoHtml = `<div class="demo-action-row"><button type="button" class="btn btn-secondary btn-sm" data-action="pc-output-toggle-device" data-device="${esc(target.id)}">${icon(target.active ? "x" : "plus")}${actionText}：${esc(target.name)}</button><span class="demo-hint">${actionHint}</span></div>`;
  }
  return `<div class="overlay" data-backdrop="pc-close-modal" role="dialog" aria-modal="true" aria-labelledby="pc-output-title" data-dialog="true">
    <div class="modal modal-output">
      <div class="modal-head"><div><h2 id="pc-output-title">输出设备</h2><p>仅影响 Windows 播放；切换会立即应用并保留当前曲目、队列与进度。失败时保持原设备并显示内联错误。</p></div><button type="button" class="icon-btn close-btn" data-action="pc-close-modal" aria-label="关闭输出设备设置">${icon("x")}</button></div>
      <div class="modal-body">
        <div class="output-summary${summary.unavailable ? " is-unavailable" : ""}">
          <span class="output-summary-icon">${icon(summary.ready ? "volume" : "volume-x")}</span>
          <div class="output-summary-copy"><strong>${esc(summary.title)}</strong><span>${esc(summary.detail)}</span></div>
          <span class="badge ${summary.ready ? "success" : "warning"}">${summary.ready ? "可用" : "不可用"}</span>
        </div>
        ${errorHtml}
        ${unavailableRow}
        <h3 class="pc-group-label" id="pc-output-list-label">选择输出设备</h3>
        <div class="choice-list output-list" role="radiogroup" aria-labelledby="pc-output-list-label">
          ${followOption}
          ${deviceOptions}
        </div>
        ${activeDevices.length ? "" : `<p class="inline-note is-warning">${icon("warning")}<span>未检测到活动的输出设备。设备接入或重新启用后会自动出现在这里；显式选择不会改投到其他设备。</span></p>`}
        <p class="field-hint output-note">列表中只显示当前活动的输出端点，不列出已禁用或已拔出的设备；同名设备以适配器与端点信息区分。</p>
        <details class="demo-details">
          <summary>演示条件（仅原型）</summary>
          <label class="demo-check"><input type="checkbox" id="pc-output-fail-next" data-change="pc-output-fail-next"${state.pc.outputDialog && state.pc.outputDialog.failNext ? " checked" : ""}><span>下一次切换模拟失败（保持原设备并显示错误）</span></label>
          ${demoHtml}
          <p class="demo-hint">演示只修改内存状态，不访问真实的 WASAPI 端点；App 端不展示 PC 输出设备。</p>
        </details>
      </div>
      <div class="modal-foot"><span class="left modal-foot-note">设置页与 EQ 专业模式读写同一个输出设置。</span><button type="button" class="btn btn-primary btn-sm" data-action="pc-close-modal">完成</button></div>
    </div>
  </div>`;
}

/* ---------- 模态：上传目录 ---------- */
function uploadDirModalHtml() {
  const draft = state.pc.uploadDirDraft || { path: state.pc.uploadDir, checked: false, result: null, failWriteDemo: false };
  const currentInfo = uploadDirInfo(state.pc.uploadDir);
  const result = draft.result || null;
  const checked = !!(draft.checked && result);
  const canConfirm = !!(result && result.ok);
  const warnings = (checked && result && Array.isArray(result.warnings)) ? result.warnings : [];
  let resultHtml = "";
  if (!checked) {
    resultHtml = `<div id="pc-upload-dir-result" class="upload-result"><p class="inline-note">${icon("info")}<span>尚未检查。输入目录后先点击“检查目录”，检查通过后才能确认更改。</span></p></div>`;
  } else if (result.ok) {
    resultHtml = `<div id="pc-upload-dir-result" class="upload-result is-ok">
      <p class="inline-note is-info">${icon("check")}<span><strong>${result.kind === "inside" ? "已在媒体库内，将复用现有根" : "检查通过：将加入媒体库"}</strong>。${esc(result.message)}</span></p>
      <p class="path-preview">规范化路径：<code>${esc(result.normalized)}</code></p>
      ${warnings.map(function (warning) { return `<p class="inline-note is-warning upload-warning">${icon("warning")}<span>${esc(warning)}</span></p>`; }).join("")}
    </div>`;
  } else {
    resultHtml = `<div id="pc-upload-dir-result" class="upload-result is-error"><p class="form-error" role="alert">${icon("warning")}<span>${esc(result.message)}</span></p></div>`;
  }
  const examples = ["D:&#92;Music&#92;Uploads", "D:&#92;Music&#92;MusicUploads", "&#92;&#92;NAS&#92;Music&#92;Uploads", "C:&#92;Users&#92;Public&#92;Music&#92;personal-music&#92;Uploads", "C:&#92;Users&#92;me&#92;OneDrive&#92;Music&#92;Uploads"];
  return `<div class="overlay" data-backdrop="pc-close-modal" role="dialog" aria-modal="true" aria-labelledby="pc-upload-dir-title" data-dialog="true">
    <div class="modal modal-upload">
      <div class="modal-head"><div><h2 id="pc-upload-dir-title">上传音乐保存目录</h2><p>手机上传的歌曲会保存到这里，并自动加入音乐库。更改只影响之后发起的上传。</p></div><button type="button" class="icon-btn close-btn" data-action="pc-close-modal" aria-label="关闭上传目录设置">${icon("x")}</button></div>
      <div class="modal-body">
        <div class="current-dir-card">
          <span class="current-dir-label">当前目录</span>
          <code class="path-code">${esc(state.pc.uploadDir)}</code>
          <span class="badge ${currentInfo.ok ? "success" : "warning"}">${esc(currentInfo.label)}</span>
          <p class="field-hint">${currentInfo.ok ? "旧目录仍会作为媒体库文件夹保留；已有文件不移动、不删除，正在传输的任务继续写入原目录。" : esc(currentInfo.message)}</p>
        </div>
        <div class="form-field upload-dir-field">
          <label for="pc-upload-dir-input">新的保存目录</label>
          <div class="path-input-row">
            <input class="input" id="pc-upload-dir-input" type="text" value="${esc(draft.path)}" list="pc-upload-dir-examples" autocomplete="off" spellcheck="false" placeholder="例如 D:&#92;Music&#92;Uploads 或 &#92;&#92;NAS&#92;Music&#92;Uploads" aria-describedby="pc-upload-dir-hint" data-autofocus>
            <button type="button" class="btn btn-secondary btn-sm" data-action="pc-upload-dir-check">${icon("search")}检查目录</button>
          </div>
          <datalist id="pc-upload-dir-examples">${examples.map(function (example) { return `<option value="${example}"></option>`; }).join("")}</datalist>
          <p class="field-hint" id="pc-upload-dir-hint">必须填写完整路径：支持本地磁盘、可移动磁盘与网络路径；不能是磁盘根、系统或受保护目录；目录不存在时仅在确认后新建。输入框提供示例候选（本地磁盘、网络共享与 OneDrive 路径）。</p>
        </div>
        ${resultHtml}
        <p class="inline-note">${icon("info")}<span>此目录将加入媒体库；其中已有的音频也会被扫描，目录中未识别的文件不会移动或删除。若目录已在某个媒体库文件夹内部，只复用现有根，不重复扫描。可移动盘或网络路径断开时会导致上传失败。</span></p>
        <details class="demo-details">
          <summary>演示条件（仅原型）</summary>
          <label class="demo-check"><input type="checkbox" id="pc-upload-dir-fail-demo" data-change="pc-upload-dir-fail-demo"${draft.failWriteDemo ? " checked" : ""}><span>模拟写入探测失败（目录不可写）</span></label>
          <p class="demo-hint">切换演示条件或修改目录后需要重新检查；原型不会真的创建目录或访问文件系统。</p>
        </details>
      </div>
      <div class="modal-foot"><span class="left modal-foot-note">${canConfirm ? "确认后新上传任务会使用此目录。" : "检查通过后才能确认更改。"}</span><button type="button" class="btn btn-ghost btn-sm" data-action="pc-close-modal">取消</button><button type="button" class="btn btn-primary btn-sm" id="pc-upload-dir-confirm" data-action="pc-upload-dir-confirm"${canConfirm ? "" : ` disabled aria-disabled="true" title="请先通过目录检查"`}>确认更改</button></div>
    </div>
  </div>`;
}

/* ---------- 模态：歌单表单 ---------- */
function playlistFormModalHtml() {
  const form = state.pc.playlistForm;
  if (!form) return "";
  const editing = form.mode === "edit";
  const playlist = editing ? PM.playlists.find(function (item) { return item.id === form.playlistId; }) : null;
  if (editing && !playlist) return "";
  const name = String(form.name == null ? "" : form.name);
  const description = String(form.description == null ? "" : form.description);
  const trimmedName = name.trim();
  const trimmedDesc = description.trim();
  const nameValid = trimmedName.length >= 1 && name.length <= 60;
  const descValid = description.length <= 300 && trimmedDesc.length <= 300;
  const queueIds = Array.isArray(form.queueIds) ? form.queueIds : (form.source === "queue" ? state.pc.player.queue.slice() : []);
  const queueValid = editing ? true : queueIds.length > 0;
  const conflict = form.conflict || null;
  const conflictActive = !!conflict;
  const saving = !!form.saving;
  const canSubmit = nameValid && descValid && queueValid && !conflictActive && !saving;
  let disabledReason = "";
  if (!nameValid) disabledReason = "请填写 1–60 个字符的歌单名称";
  else if (!descValid) disabledReason = "描述不能超过 300 个字符";
  else if (!queueValid) disabledReason = "队列为空，无法存为歌单";
  else if (conflictActive) disabledReason = "请先处理版本冲突";
  else if (saving) disabledReason = "正在保存，请稍候";
  const title = editing ? "编辑歌单信息" : "将播放队列保存为歌单";
  const subtitle = editing ? "修改名称与描述；保存后版本号 +1，已连接的设备会同步更新。" : "确认后将按当前播放队列顺序创建新歌单；重复歌曲只保留首次出现，随机播放的临时次序不会写入。";
  const queueTracks = editing ? [] : Array.from(new Set(queueIds)).map(function (id) { return PM.getTrack(id); }).filter(Boolean);
  const queueCount = queueTracks.length;
  let queueHtml = "";
  if (!editing) {
    const shuffleNote = PM.playMode("pc") === "shuffle" && queueIds.length ? `<p class="inline-note is-warning">${icon("shuffle")}<span>当前为随机播放：保存的是队列顺序，而不是随机播放次序。</span></p>` : "";
    queueHtml = queueValid
      ? `<p class="inline-note is-info">${icon("list-music")}<span>将保存 <strong>${queueCount}</strong> 首歌曲（按当前队列顺序；重复曲只保留首次出现）。创建后不会改变播放队列、当前歌曲或进度。</span></p>
         <details class="queue-preview"><summary>查看将保存的歌曲（${queueCount} 首）</summary><ol class="queue-preview-list">${queueTracks.map(function (t) { return `<li>${esc(t.title)} · ${esc(t.artist)}</li>`; }).join("")}</ol></details>
         ${shuffleNote}`
      : `<p class="inline-note is-warning">${icon("warning")}<span>队列为空，无法存为歌单。请先播放或添加歌曲，再重新打开本窗口。</span></p>`;
  }
  let conflictHtml = "";
  if (conflictActive) {
    const latest = conflict.latest || {};
    const mine = conflict.mine || { name: name, description: description };
    const latestVersion = latest.version != null ? latest.version : "?";
    const baseVersion = form.baseVersion != null ? form.baseVersion : "?";
    conflictHtml = `<div class="conflict-box" role="group" aria-labelledby="pc-playlist-conflict-title" tabindex="-1" data-autofocus>
      <h4 id="pc-playlist-conflict-title">歌单已在其他设备更新</h4>
      <p>电脑上的最新版本为 v${esc(latestVersion)}，你的修改基于 v${esc(baseVersion)}。请选择重新载入最新版（放弃我的修改），或基于最新版重新提交。系统不会静默覆盖。</p>
      <div class="conflict-compare">
        <div><strong>电脑最新（v${esc(latestVersion)}）</strong><span>名称：${esc(latest.name || "（空）")}</span><span>描述：${esc(latest.description || "（无描述）")}</span></div>
        <div><strong>我的修改</strong><span>名称：${esc(mine.name != null ? mine.name : name)}</span><span>描述：${esc(mine.description != null ? mine.description : description) || "（无描述）"}</span></div>
      </div>
      <div class="conflict-actions">
        <button type="button" class="btn btn-secondary btn-sm" data-action="pc-playlist-conflict-reload">重新载入最新版（放弃我的修改）</button>
        <button type="button" class="btn btn-primary btn-sm" data-action="pc-playlist-conflict-reapply">基于最新版重新提交</button>
      </div>
    </div>`;
  }
  const errorHtml = form.error ? `<p class="form-error" role="alert">${icon("warning")}<span>${esc(form.error)}</span></p>` : "";
  const autoFocusName = !conflictActive && queueValid && !saving;
  return `<div class="overlay" data-backdrop="pc-playlist-form-cancel" role="dialog" aria-modal="true" aria-labelledby="pc-playlist-form-title" data-dialog="true">
    <div class="modal modal-playlist-form">
      <div class="modal-head"><div><h2 id="pc-playlist-form-title">${title}</h2><p>${subtitle}</p></div><button type="button" class="icon-btn close-btn" data-action="pc-playlist-form-cancel" aria-label="取消并关闭歌单表单"${saving ? " disabled" : ""}>${icon("x")}</button></div>
      <div class="modal-body">
        ${queueHtml}
        ${conflictHtml}
        ${errorHtml}
        <div class="form-field">
          <div class="form-field-head"><label for="pc-playlist-form-name">歌单名称 <span class="req">必填</span></label><span class="char-count${nameValid ? "" : " is-over"}" id="pc-playlist-form-name-count">${name.length}/60</span></div>
          <input class="input${nameValid ? "" : " is-invalid"}" id="pc-playlist-form-name" type="text" maxlength="60" value="${esc(name)}" autocomplete="off" placeholder="例如：播放队列 2026-12-24 11:20" aria-describedby="pc-playlist-name-hint"${saving ? " disabled" : ""}${autoFocusName ? " data-autofocus" : ""}>
          <p class="field-hint" id="pc-playlist-name-hint">1–60 个字符（首尾空格会被去掉）；默认名称重复时会自动加“（2）”。</p>
          ${nameValid ? "" : `<p class="field-error">名称不能为空，且不超过 60 个字符。</p>`}
        </div>
        <div class="form-field">
          <div class="form-field-head"><label for="pc-playlist-form-desc">描述 <span class="optional">可选</span></label><span class="char-count${descValid ? "" : " is-over"}" id="pc-playlist-form-desc-count">${description.length}/300</span></div>
          <textarea class="textarea" id="pc-playlist-form-desc" maxlength="300" rows="4" placeholder="写一句这张歌单的说明（可选）" aria-describedby="pc-playlist-desc-hint"${saving ? " disabled" : ""}>${esc(description)}</textarea>
          <p class="field-hint" id="pc-playlist-desc-hint">0–300 个字符，纯文本，保留换行；允许与其他歌单重名，以 ID 区分。</p>
          ${descValid ? "" : `<p class="field-error">描述最多 300 个字符。</p>`}
        </div>
        <details class="demo-details">
          <summary>演示条件（仅原型）</summary>
          <label class="demo-check"><input type="checkbox" id="pc-playlist-form-fail-demo" data-change="pc-playlist-form-demo" data-demo="fail"${form.failDemo ? " checked" : ""}><span>模拟保存失败（保留名称、描述与弹层，可重试）</span></label>
          <label class="demo-check"><input type="checkbox" id="pc-playlist-form-conflict-demo" data-change="pc-playlist-form-demo" data-demo="conflict"${form.conflictDemo ? " checked" : ""}><span>模拟版本冲突 412（展示电脑最新与我的修改对比）</span></label>
        </details>
      </div>
      <div class="modal-foot"><span class="left modal-foot-note">${editing ? (playlist ? "当前歌单：" + esc(playlist.name) + " · 版本 v" + (playlist.version || 1) : "") : (queueValid ? "将创建包含 " + queueCount + " 首歌曲的新歌单" : "空队列无法创建歌单")}</span><button type="button" class="btn btn-ghost btn-sm" data-action="pc-playlist-form-cancel"${saving ? " disabled" : ""}>取消</button><button type="button" class="btn btn-primary btn-sm" id="pc-playlist-form-submit" data-action="pc-playlist-form-submit"${canSubmit ? "" : ` disabled aria-disabled="true" title="${esc(disabledReason)}"`}${saving ? ` aria-busy="true"` : ""}>${saving ? "保存中…" : (editing ? "保存修改" : "创建歌单")}</button></div>
    </div>
  </div>`;
}

/* ---------- 模态：添加歌曲 ---------- */
function playlistAddModalHtml() {
  const add = state.pc.playlistAdd;
  if (!add) return "";
  const playlist = PM.playlists.find(function (item) { return item.id === add.playlistId; });
  if (!playlist) return "";
  const query = String(add.query == null ? "" : add.query);
  const selected = Array.isArray(add.selected) ? add.selected.filter(function (id) { return !!PM.getTrack(id); }) : [];
  const selectedIndex = new Map(selected.map(function (id, index) { return [id, index + 1]; }));
  const q = PM.normalize(query);
  const all = PM.tracks;
  const list = q ? PM.searchTracks(all, query) : all;
  const inPlaylist = new Set(playlist.trackIds);
  const saving = !!add.saving;
  const canSubmit = selected.length > 0 && !saving;
  const rows = list.map(function (track) {
    const added = inPlaylist.has(track.id);
    const order = selectedIndex.get(track.id);
    const isSelected = !!order;
    const aria = added ? track.title + "，已在歌单中" : track.title + "，" + track.artist + (isSelected ? "，已选第 " + order + " 首" : "");
    return `<button type="button" class="pick-row${added ? " is-added" : ""}${isSelected ? " is-selected" : ""}" data-action="pc-playlist-add-toggle" data-track="${track.id}" role="checkbox" aria-checked="${isSelected ? "true" : "false"}"${added ? ` disabled aria-disabled="true"` : ""} aria-label="${esc(aria)}">
      <span class="pick-check${isSelected ? " is-checked" : ""}" aria-hidden="true">${(added || isSelected) ? icon("check") : ""}</span>
      <span class="pick-order" aria-hidden="true">${isSelected ? order : ""}</span>
      <span class="mini-cover">${PM.cover(track)}</span>
      <span class="pick-copy"><strong>${esc(track.title)}</strong><span>${esc(track.artist)} · ${esc(track.album)} · ${PM.formatTime(track.duration)}</span></span>
      <span class="pick-flags">${added ? `<span class="badge success">已加入</span>` : ""}${track.missing ? `<span class="badge warning">文件不可用</span>` : ""}</span>
    </button>`;
  }).join("");
  let listHtml = "";
  if (!all.length) listHtml = `<div class="picker-empty">${icon("music")}<strong>曲库中还没有歌曲</strong><span>扫描媒体库或添加音乐文件夹后再来添加歌曲。</span></div>`;
  else if (!list.length) listHtml = `<div class="picker-empty">${icon("search")}<strong>没有找到匹配的歌曲</strong><span>换一个关键词试试；已选 ${selected.length} 首会保留。</span></div>`;
  else listHtml = `<div class="pick-list" id="pc-playlist-add-list" role="group" aria-label="可选歌曲">${rows}</div>`;
  const errorHtml = add.error ? `<p class="form-error" role="alert">${icon("warning")}<span>${esc(add.error)}</span></p>` : "";
  return `<div class="overlay" data-backdrop="pc-close-modal" role="dialog" aria-modal="true" aria-labelledby="pc-playlist-add-title" data-dialog="true">
    <div class="modal modal-playlist-add">
      <div class="modal-head"><div><h2 id="pc-playlist-add-title">添加歌曲到歌单</h2><p>从电脑曲库多选；按勾选顺序追加到《${esc(playlist.name)}》。已在歌单内的歌曲不可重复添加。</p></div><button type="button" class="icon-btn close-btn" data-action="pc-close-modal" aria-label="关闭添加歌曲"${saving ? " disabled" : ""}>${icon("x")}</button></div>
      <div class="modal-body">
        <label class="sr-only" for="pc-playlist-add-search">搜索歌曲</label>
        <div class="search-box pc-modal-search">
          ${icon("search")}
          <input type="search" id="pc-playlist-add-search" value="${esc(query)}" placeholder="搜索歌曲、艺术家、专辑" autocomplete="off" aria-controls="pc-playlist-add-list" data-autofocus>
        </div>
        <div class="picker-summary" id="pc-playlist-add-summary">
          <span class="picker-summary-count">显示 ${list.length} / ${all.length} 首 · 已在歌单 ${inPlaylist.size} 首</span>
          <strong>${selected.length ? `已选 ${selected.length} 首（按勾选顺序追加）` : "尚未选择歌曲"}</strong>
        </div>
        ${errorHtml}
        ${listHtml}
        <details class="demo-details">
          <summary>演示条件（仅原型）</summary>
          <label class="demo-check"><input type="checkbox" id="pc-playlist-add-fail-demo" data-change="pc-playlist-add-demo"${add.failDemo ? " checked" : ""}><span>模拟追加失败（不会产生部分添加）</span></label>
        </details>
      </div>
      <div class="modal-foot"><span class="left modal-foot-note">${selected.length ? `提交后按选择顺序追加 ${selected.length} 首` : "逐项勾选要添加的歌曲"}</span><button type="button" class="btn btn-ghost btn-sm" data-action="pc-close-modal"${saving ? " disabled" : ""}>取消</button><button type="button" class="btn btn-primary btn-sm" id="pc-playlist-add-submit" data-action="pc-playlist-add-submit"${canSubmit ? "" : ` disabled aria-disabled="true" title="${saving ? "正在添加，请稍候" : "请先选择至少一首歌曲"}"`}${saving ? ` aria-busy="true"` : ""}>${saving ? "添加中…" : (selected.length ? `添加 ${selected.length} 首` : "添加歌曲")}</button></div>
    </div>
  </div>`;
}

/* ---------- 模态：删除歌单 / 添加到歌单 ---------- */
function playlistDeleteModalHtml() {
  const playlist = PM.playlists.find(function (item) { return item.id === state.pc.playlistDeleteId; });
  if (!playlist) {
    return `<div class="overlay" data-backdrop="pc-close-modal" role="dialog" aria-modal="true" aria-labelledby="pc-playlist-delete-title" data-dialog="true">
      <div class="modal modal-confirm">
        <div class="modal-head"><div><h2 id="pc-playlist-delete-title">歌单不存在</h2><p>要删除的歌单可能已被其他设备移除，请关闭后刷新列表。</p></div></div>
        <div class="modal-foot"><button type="button" class="btn btn-primary btn-sm" data-action="pc-close-modal" data-autofocus>关闭</button></div>
      </div>
    </div>`;
  }
  return `<div class="overlay" data-backdrop="pc-close-modal" role="alertdialog" aria-modal="true" aria-labelledby="pc-playlist-delete-title" aria-describedby="pc-playlist-delete-desc" data-dialog="true">
    <div class="modal modal-confirm">
      <div class="modal-head"><div><h2 id="pc-playlist-delete-title">删除歌单《${esc(playlist.name)}》？</h2><p id="pc-playlist-delete-desc">只会删除歌单本身，不会删除音频文件、收藏、下载或当前播放队列。</p></div></div>
      <div class="modal-body confirm-detail"><p>这张歌单包含 ${playlist.trackIds.length} 首歌曲。删除后已连接的设备会自动移除该歌单；正在播放的队列不受影响。</p></div>
      <div class="modal-foot"><button type="button" class="btn btn-secondary btn-sm" data-action="pc-close-modal" data-autofocus>取消</button><button type="button" class="btn btn-danger btn-sm" data-action="pc-confirm-delete-playlist">${icon("trash")}删除歌单</button></div>
    </div>
  </div>`;
}
function playlistPickerModalHtml() {
  const picker = state.pc.playlistPicker;
  if (!picker) return "";
  const track = PM.getTrack(picker.trackId);
  if (!track) {
    return `<div class="overlay" data-backdrop="pc-close-modal" role="dialog" aria-modal="true" aria-labelledby="pc-playlist-pick-title" data-dialog="true">
      <div class="modal modal-playlist-pick modal-confirm">
        <div class="modal-head"><div><h2 id="pc-playlist-pick-title">歌曲不存在</h2><p>要添加的歌曲可能已被其他设备移除，请关闭后重试。</p></div></div>
        <div class="modal-foot"><button type="button" class="btn btn-primary btn-sm" data-action="pc-close-modal" data-autofocus>关闭</button></div>
      </div>
    </div>`;
  }
  const query = String(picker.query == null ? "" : picker.query);
  const name = String(picker.name == null ? "" : picker.name);
  const description = String(picker.description == null ? "" : picker.description);
  const hasPlaylists = PM.playlists.length > 0;
  const creating = !!picker.creating || !hasPlaylists;
  const q = PM.normalize(query);
  const saving = !!picker.saving;
  const nameValid = name.trim().length >= 1 && name.trim().length <= 60 && name.length <= 60;
  const descValid = description.length <= 300 && description.trim().length <= 300;
  const canCreate = nameValid && descValid && !saving;
  const filtered = !q ? PM.playlists : PM.playlists.filter(function (playlist) { return PM.normalize(playlist.name).includes(q) || PM.normalize(playlist.description).includes(q); });
  const playlistRows = filtered.map(function (playlist) {
    const added = playlist.trackIds.indexOf(track.id) >= 0;
    const first = PM.getTrack(playlist.trackIds[0]);
    return `<button type="button" class="pick-row playlist-pick-row${added ? " is-added" : ""}" data-action="pc-playlist-pick" data-playlist="${playlist.id}"${added ? ` disabled aria-disabled="true"` : ""} aria-label="${esc(playlist.name)}${added ? "，已包含这首歌" : "，加入这首歌"}">
      <span class="mini-cover">${first ? PM.cover(first) : `<span class="pc-playlist-cover-empty">${icon("list-music")}</span>`}</span>
      <span class="pick-copy"><strong>${esc(playlist.name)}</strong><span>${playlist.trackIds.length} 首${added ? " · 已包含这首歌" : ""}</span></span>
      ${added ? `<span class="badge success">已添加</span>` : `<span class="pick-add-icon" aria-hidden="true">${icon("plus")}</span>`}
    </button>`;
  }).join("");
  let listHtml = "";
  if (!hasPlaylists) listHtml = `<div class="picker-empty" id="pc-pick-list">${icon("list-music")}<strong>还没有歌单</strong><span>在下方填写名称创建第一个歌单，创建成功后这首歌会自动加入。</span></div>`;
  else if (!filtered.length) listHtml = `<div class="picker-empty" id="pc-pick-list">${icon("search")}<strong>没有匹配的歌单</strong><span>换一个关键词，或在下方新建歌单并加入当前歌曲。</span></div>`;
  else listHtml = `<div class="pick-list" id="pc-pick-list" role="group" aria-label="选择歌单">${playlistRows}</div>`;
  const searchHtml = hasPlaylists ? `<label class="sr-only" for="pc-pick-search">搜索歌单</label><div class="search-box pc-modal-search">${icon("search")}<input type="search" id="pc-pick-search" value="${esc(query)}" placeholder="搜索歌单名称或描述" autocomplete="off" aria-controls="pc-pick-list"${creating ? "" : " data-autofocus"}></div>` : "";
  const errorHtml = picker.error ? `<p class="form-error" role="alert">${icon("warning")}<span>${esc(picker.error)}</span></p>` : "";
  const inlineForm = creating ? `<div class="new-playlist-form" role="group" aria-labelledby="pc-pick-new-title">
    <div class="new-playlist-head"><h3 id="pc-pick-new-title">${hasPlaylists ? "新建歌单并加入当前歌曲" : "创建第一个歌单"}</h3>${hasPlaylists ? `<button type="button" class="linky" data-action="pc-pick-new-toggle"${saving ? " disabled" : ""}>收起</button>` : ""}</div>
    <div class="form-field">
      <div class="form-field-head"><label for="pc-pick-name">歌单名称 <span class="req">必填</span></label><span class="char-count${nameValid ? "" : " is-over"}" id="pc-pick-name-count">${name.length}/60</span></div>
      <input class="input${nameValid ? "" : " is-invalid"}" id="pc-pick-name" type="text" maxlength="60" value="${esc(name)}" autocomplete="off" placeholder="例如：通勤路上" aria-describedby="pc-pick-name-hint"${saving ? " disabled" : ""}${saving ? "" : " data-autofocus"}>
      <p class="field-hint" id="pc-pick-name-hint">1–60 个字符；与已有歌单重名时会自动加“（2）”。</p>
      ${nameValid ? "" : `<p class="field-error">请输入 1–60 个字符的歌单名称。</p>`}
    </div>
    <div class="form-field">
      <div class="form-field-head"><label for="pc-pick-desc">描述 <span class="optional">可选</span></label><span class="char-count${descValid ? "" : " is-over"}" id="pc-pick-desc-count">${description.length}/300</span></div>
      <textarea class="textarea" id="pc-pick-desc" maxlength="300" rows="2" placeholder="写一句说明（可选）"${saving ? " disabled" : ""}>${esc(description)}</textarea>
      ${descValid ? "" : `<p class="field-error">描述最多 300 个字符。</p>`}
    </div>
    <div class="new-playlist-actions">
      ${hasPlaylists ? `<button type="button" class="btn btn-ghost btn-sm" data-action="pc-pick-new-toggle"${saving ? " disabled" : ""}>取消</button>` : ""}
      <button type="button" class="btn btn-primary btn-sm" data-action="pc-pick-create"${canCreate ? "" : ` disabled aria-disabled="true" title="${saving ? "正在创建，请稍候" : "请填写 1–60 个字符的歌单名称"}"`}${saving ? ` aria-busy="true"` : ""}>${saving ? "创建中…" : "创建并添加"}</button>
    </div>
  </div>` : `<button type="button" class="btn btn-secondary btn-sm pc-new-playlist-btn" data-action="pc-pick-new-toggle">${icon("plus")}新建歌单…</button>`;
  return `<div class="overlay" data-backdrop="pc-close-modal" role="dialog" aria-modal="true" aria-labelledby="pc-playlist-pick-title" data-dialog="true">
    <div class="modal modal-playlist-pick">
      <div class="modal-head"><div><h2 id="pc-playlist-pick-title">添加到歌单</h2><p>选择要加入《${esc(track.title)}》的歌单；已包含这首歌的歌单不可重复添加，选定后立即加入。</p></div><button type="button" class="icon-btn close-btn" data-action="pc-close-modal" aria-label="关闭添加到歌单"${saving ? " disabled" : ""}>${icon("x")}</button></div>
      <div class="modal-body">
        ${searchHtml}
        ${errorHtml}
        ${listHtml}
        ${inlineForm}
      </div>
      <div class="modal-foot"><span class="left modal-foot-note">加入歌单只引用曲目，不会移动或复制音频文件。</span><button type="button" class="btn btn-secondary btn-sm" data-action="pc-close-modal"${saving ? " disabled" : ""}>关闭</button></div>
    </div>
  </div>`;
}

/* ---------- 模态：关于声明子页 ---------- */
function aboutDocModalHtml() {
  const docs = PM.aboutDocs || {};
  const key = state.pc.aboutDoc;
  const doc = key ? docs[key] : null;
  if (!doc) {
    return `<div class="overlay" data-backdrop="pc-close-modal" role="dialog" aria-modal="true" aria-labelledby="pc-about-doc-missing-title" data-dialog="true">
      <div class="modal modal-confirm">
        <div class="modal-head"><div><h2 id="pc-about-doc-missing-title">声明内容不可用</h2><p>未找到对应的声明页面，请关闭后重试。</p></div></div>
        <div class="modal-foot"><button type="button" class="btn btn-primary btn-sm" data-action="pc-close-modal" data-autofocus>关闭</button></div>
      </div>
    </div>`;
  }
  const sections = (doc.sections || []).map(function (section) {
    return `<section class="doc-section"><h3>${esc(section.heading)}</h3>${(section.paragraphs || []).map(function (paragraph) { return `<p>${esc(paragraph)}</p>`; }).join("")}</section>`;
  }).join("");
  return `<div class="overlay" data-backdrop="pc-close-modal" role="dialog" aria-modal="true" aria-labelledby="pc-about-doc-title" data-dialog="true">
    <div class="modal modal-doc">
      <div class="doc-page">
        <div class="doc-head">
          <div class="doc-head-copy">
            <span class="doc-kicker">${icon("book")}关于 · 声明</span>
            <h2 class="doc-title" id="pc-about-doc-title">${esc(doc.title)}</h2>
            <p class="doc-sub">${esc(doc.subtitle || "")}</p>
          </div>
          <button type="button" class="icon-btn close-btn" data-action="pc-close-modal" aria-label="关闭${esc(doc.title)}" data-autofocus>${icon("x")}</button>
        </div>
        <div class="doc-body" tabindex="0" aria-label="${esc(doc.title)}正文">
          ${sections}
          <p class="doc-callout">原型说明：以上内容离线内置，用于展示发布后的声明入口；仓库尚未添加 LICENSE，也没有正式 Release，因此不构成已开源或已发布的承诺。</p>
        </div>
        <div class="doc-foot">
          <p class="doc-foot-note">内容随应用版本离线更新；正式发布前以仓库最终许可证与随包第三方声明为准。原型演示不构成法律意见。</p>
          <button type="button" class="btn btn-secondary btn-sm" data-action="pc-close-modal">${icon("chev-left")}返回关于</button>
        </div>
      </div>
    </div>
  </div>`;
}

/* ---------- 确认叠层 ---------- */
function tagConfirmHtml() {
  if (!state.pc.tagConfirm) return "";
  return `<div class="overlay" data-backdrop="pc-tag-keep" role="alertdialog" aria-modal="true" aria-labelledby="pc-tag-confirm-title" aria-describedby="pc-tag-confirm-desc" data-dialog="true">
    <div class="modal modal-confirm">
      <div class="modal-head"><div><h2 id="pc-tag-confirm-title">放弃未保存的修改？</h2><p id="pc-tag-confirm-desc">你修改了歌曲信息，关闭后这些修改不会保存，原文件与标签保持不变。</p></div></div>
      <div class="modal-foot"><button type="button" class="btn btn-secondary btn-sm" data-action="pc-tag-keep" data-autofocus>继续编辑</button><button type="button" class="btn btn-danger btn-sm" data-action="pc-tag-discard">放弃修改</button></div>
    </div>
  </div>`;
}
function orderConfirmHtml() {
  if (!state.pc.orderConfirm) return "";
  return `<div class="overlay" data-backdrop="pc-order-stay" role="alertdialog" aria-modal="true" aria-labelledby="pc-order-confirm-title" aria-describedby="pc-order-confirm-desc" data-dialog="true">
    <div class="modal modal-confirm">
      <div class="modal-head"><div><h2 id="pc-order-confirm-title">放弃未保存的顺序修改？</h2><p id="pc-order-confirm-desc">你调整了歌曲的自定义顺序，但还没有保存。离开后这些改动会丢失，已保存的顺序与播放队列不受影响。</p></div></div>
      <div class="modal-foot"><button type="button" class="btn btn-secondary btn-sm" data-action="pc-order-stay" data-autofocus>继续编辑</button><button type="button" class="btn btn-danger btn-sm" data-action="pc-order-leave">放弃修改</button></div>
    </div>
  </div>`;
}
function playlistFormConfirmHtml() {
  if (!state.pc.playlistFormConfirm) return "";
  const form = state.pc.playlistForm;
  const editing = !!(form && form.mode === "edit");
  const desc = editing ? "你修改了歌单信息，关闭后这些修改不会保存，歌单保持原样。" : "你修改了歌单名称或描述，放弃后不会创建新歌单；播放队列与当前播放保持不变。";
  return `<div class="overlay" data-backdrop="pc-playlist-form-stay" role="alertdialog" aria-modal="true" aria-labelledby="pc-playlist-form-confirm-title" aria-describedby="pc-playlist-form-confirm-desc" data-dialog="true">
    <div class="modal modal-confirm">
      <div class="modal-head"><div><h2 id="pc-playlist-form-confirm-title">放弃未保存的修改？</h2><p id="pc-playlist-form-confirm-desc">${desc}</p></div></div>
      <div class="modal-foot"><button type="button" class="btn btn-secondary btn-sm" data-action="pc-playlist-form-stay" data-autofocus>继续编辑</button><button type="button" class="btn btn-danger btn-sm" data-action="pc-playlist-form-discard">放弃修改</button></div>
    </div>
  </div>`;
}
function playlistRemoveConfirmHtml() {
  const confirm = state.pc.playlistRemoveConfirm;
  if (!confirm) return "";
  const playlist = PM.playlists.find(function (item) { return item.id === confirm.playlistId; });
  const ids = Array.isArray(confirm.ids) ? confirm.ids : [];
  const tracks = ids.map(function (id) { return PM.getTrack(id); }).filter(Boolean);
  if (!tracks.length) return "";
  const names = tracks.slice(0, 5).map(function (track) { return track.title; }).join("、") + (tracks.length > 5 ? " 等" : "");
  return `<div class="overlay" data-backdrop="pc-playlist-remove-cancel" role="alertdialog" aria-modal="true" aria-labelledby="pc-playlist-remove-title" aria-describedby="pc-playlist-remove-desc" data-dialog="true">
    <div class="modal modal-confirm">
      <div class="modal-head"><div><h2 id="pc-playlist-remove-title">从歌单移除 ${tracks.length} 首歌曲？</h2><p id="pc-playlist-remove-desc">只会把所选歌曲移出《${esc(playlist ? playlist.name : "当前歌单")}》，不会删除音频文件、收藏或播放队列；移除正在播放的歌曲不会停止播放。</p></div></div>
      <div class="modal-body confirm-detail"><p class="confirm-track-names">${esc(names)}</p></div>
      <div class="modal-foot"><button type="button" class="btn btn-secondary btn-sm" data-action="pc-playlist-remove-cancel" data-autofocus>取消</button><button type="button" class="btn btn-danger btn-sm" data-action="pc-playlist-remove-confirm">${icon("trash")}移除 ${tracks.length} 首</button></div>
    </div>
  </div>`;
}

/* ---------- 模态分发 ---------- */
function modalHtml() {
  const modal = state.pc.modal;
  if (modal === "eq") return eqModalHtml();
  if (modal === "tag") return tagModalHtml();
  if (modal === "pair") return pairModalHtml();
  if (modal === "output") return outputModalHtml();
  if (modal === "upload-dir") return uploadDirModalHtml();
  if (modal === "playlist-form") return playlistFormModalHtml();
  if (modal === "playlist-add") return playlistAddModalHtml();
  if (modal === "playlist-delete") return playlistDeleteModalHtml();
  if (modal === "playlist-pick") return playlistPickerModalHtml();
  if (modal === "about-doc") return aboutDocModalHtml();
  if (modal === "play-mode") return playModeModalHtml();
  return "";
}
PM.pcModalHtml = function () {
  return modalHtml() + tagConfirmHtml() + orderConfirmHtml() + playlistFormConfirmHtml() + playlistRemoveConfirmHtml();
};

/* ---------- 歌单详情 ---------- */
function playlistHtml(playlist) {
  const pc = state.pc;
  const tracks = PM.playlistTracks(playlist.id);
  const total = tracks.reduce(function (sum, track) { return sum + track.duration; }, 0);
  const first = tracks[0];
  const empty = tracks.length === 0;
  const selecting = !!pc.playlistSelecting;
  const validIds = new Set(tracks.map(function (t) { return t.id; }));
  const selected = (Array.isArray(pc.playlistSelected) ? pc.playlistSelected : []).filter(function (id) { return validIds.has(id); });
  const selectedSet = new Set(selected);
  const missingCount = tracks.filter(function (t) { return t.missing; }).length;
  const menuOpen = !!pc.playlistMenuOpen;
  const menu = `<div class="playlist-menu-wrap">
    <button type="button" class="btn btn-ghost playlist-more-btn" data-action="pc-toggle-playlist-menu" aria-haspopup="menu" aria-expanded="${menuOpen ? "true" : "false"}" aria-label="更多歌单操作">${icon("more")}<span>更多</span></button>
    ${menuOpen ? `<div class="pc-menu" role="menu" aria-label="歌单更多操作">
      <button type="button" class="pc-menu-item" role="menuitem" data-action="pc-playlist-edit">${icon("edit")}编辑歌单信息</button>
      <button type="button" class="pc-menu-item is-danger" role="menuitem" data-action="pc-delete-playlist">${icon("trash")}删除歌单…</button>
    </div>` : ""}
  </div>`;
  const actions = `<div class="album-actions playlist-actions">
    <button type="button" class="btn btn-primary" data-action="pc-play-playlist" data-playlist="${playlist.id}"${empty ? ` disabled aria-disabled="true" title="歌单为空，先添加歌曲"` : ""}>${icon("play")}播放全部</button>
    <button type="button" class="btn btn-secondary" data-action="pc-add-playlist-queue" data-playlist="${playlist.id}"${empty ? ` disabled aria-disabled="true" title="歌单为空"` : ""}>${icon("plus")}加入队列</button>
    <button type="button" class="btn btn-secondary" data-action="pc-playlist-edit">${icon("edit")}编辑</button>
    <button type="button" class="btn btn-secondary" data-action="pc-playlist-add-open">${icon("plus")}添加歌曲</button>
    ${selecting
      ? `<button type="button" class="btn btn-secondary" data-action="pc-playlist-select-cancel">${icon("x")}取消选择</button>`
      : `<button type="button" class="btn btn-secondary" data-action="pc-playlist-select-toggle"${empty ? ` disabled aria-disabled="true" title="歌单为空"` : ""}>${icon("check")}选择</button>`}
    ${menu}
  </div>`;
  const description = playlist.description && playlist.description.trim() ? `<p class="playlist-description">${esc(playlist.description)}</p>` : `<p class="playlist-description is-empty">暂无描述 · 点击“编辑”补充名称与描述</p>`;
  const notices = [];
  if (missingCount) notices.push(`<p class="inline-note is-warning">${icon("warning")}<span>有 ${missingCount} 首文件不可用：成员会保留并标注“文件不可用”，播放时会跳过并汇总提示，不会自动移出歌单。</span></p>`);
  if (selecting) {
    notices.push(`<div class="pc-select-bar" role="region" aria-label="批量移除歌曲">
      <span class="select-count"><strong>已选 ${selected.length} 首</strong>${selected.length ? ` / 共 ${tracks.length} 首` : " · 勾选要移除的歌曲"}</span>
      <span class="select-actions">
        <button type="button" class="btn btn-ghost btn-sm" data-action="pc-playlist-select-cancel">取消</button>
        <button type="button" class="btn btn-danger btn-sm" data-action="pc-playlist-remove-selected"${selected.length ? "" : ` disabled aria-disabled="true" title="请先勾选要移除的歌曲"`}>${icon("trash")}移除已选${selected.length ? `（${selected.length}）` : ""}</button>
      </span>
    </div>`);
  }
  let body = "";
  if (empty) {
    body = `<div class="empty-state"><span class="empty-icon">${icon("list-music")}</span><h3>这张歌单还是空的</h3><p>添加歌曲到《${esc(playlist.name)}》，或从播放队列用“存为歌单”创建。空歌单无法播放，“播放全部”保持禁用。</p><button type="button" class="btn btn-primary btn-sm empty-action" data-action="pc-playlist-add-open">${icon("plus")}添加歌曲</button></div>`;
  } else if (selecting) {
    body = `<div class="track-head is-selectable" aria-hidden="true"><span></span><span>#</span><span>标题</span><span>时长</span></div><div class="track-list" role="list" aria-label="选择要移除的歌曲">${tracks.map(function (track, index) { return playlistSelectRowHtml(track, { context: "playlist:" + playlist.id, index: index + 1, selected: selectedSet.has(track.id) }); }).join("")}</div>`;
  } else {
    body = `${trackHeadHtml()}${trackListHtml(tracks, { context: "playlist:" + playlist.id, showAlbum: true, variant: "playlist" })}`;
  }
  return `<button type="button" class="page-back" data-action="pc-nav" data-view="library">${icon("chev-left")}返回音乐库</button>
    <section class="album-detail-head playlist-head">
      <div class="album-detail-cover">${first ? PM.cover(first) : `<div class="cover playlist-cover-empty">${icon("list-music")}</div>`}</div>
      <div class="album-detail-info">
        <div class="album-detail-kicker">歌单</div>
        <h2>${esc(playlist.name)}</h2>
        ${description}
        <div class="album-detail-meta"><span>${tracks.length} 首</span><span class="meta-dot">·</span><span>${PM.formatTotal(total)}</span><span class="meta-dot">·</span><span>版本 v${playlist.version || 1}</span>${missingCount ? `<span class="meta-dot">·</span><span class="text-warning">${missingCount} 首文件不可用</span>` : ""}</div>
        ${actions}
      </div>
    </section>
    ${notices.join("")}
    ${body}`;
}

/* ---------- 主内容与外壳 ---------- */
function mainHtml() {
  const pc = state.pc;
  if (pc.search.trim()) return searchHtml();
  const view = normalizedView();
  if (isAllSongsView()) return allSongsHtml();
  if (view === "album") {
    const album = PM.albumsById.get(pc.albumId);
    if (album) return albumHtml(album);
  }
  if (view === "playlist") {
    const playlist = PM.playlists.find(function (item) { return item.id === pc.playlistId; });
    if (playlist) return playlistHtml(playlist);
    return `<div class="empty-state"><span class="empty-icon">${icon("list-music")}</span><h3>歌单不存在</h3><p>这张歌单可能已被删除，或来自尚未同步的设备。</p><button type="button" class="btn btn-primary btn-sm" data-action="pc-nav" data-view="library">返回音乐库</button></div>`;
  }
  if (view === "recent") return recentHtml();
  if (view === "favorites") return favoritesHtml();
  if (view === "settings") return settingsHtml();
  return libraryHtml();
}
function shellHtml() {
  const pc = state.pc;
  const modalLayer = PM.pcModalHtml();
  return `<div class="pc-shell${pc.menuOpen ? " is-menu-open" : ""}">
    <div class="pc-body">
      ${sidebarHtml()}
      <div class="pc-main-col"${pc.menuOpen ? ` inert aria-hidden="true"` : ""}>
        ${topbarHtml()}
        <div class="pc-content" id="pc-content">${mainHtml()}</div>
      </div>
    </div>
    ${pc.menuOpen ? `<button type="button" class="pc-menu-backdrop" data-action="pc-toggle-menu" aria-label="关闭导航菜单"></button>` : ""}
    ${playerHtml()}
    ${pc.queueOpen && !pc.nowPlayingOpen ? queueHtml() : ""}
    ${pc.nowPlayingOpen ? nowPlayingHtml() : ""}
    <div id="pc-modal-root">${modalLayer}</div>
  </div>`;
}
PM.renderPC = function (keepScroll) {
  const root = document.getElementById("pc-app");
  if (!root) return;
  const previousContent = root.querySelector("#pc-content");
  const previousScroll = (keepScroll === false || !previousContent) ? 0 : previousContent.scrollTop;
  const previousNp = root.querySelector(".np-overlay");
  const previousLyrics = root.querySelector(".np-lyrics");
  const lyricsState = (previousNp && previousLyrics) ? {
    trackId: previousNp.getAttribute("data-track-id") || "",
    top: previousLyrics.scrollTop,
    active: previousLyrics.getAttribute("data-active-lyric") || ""
  } : null;
  root.innerHTML = shellHtml();
  const content = root.querySelector("#pc-content");
  if (content) content.scrollTop = keepScroll === false ? 0 : previousScroll;
  const nextNp = root.querySelector(".np-overlay");
  if (lyricsState && nextNp && nextNp.getAttribute("data-track-id") === lyricsState.trackId) {
    const lyrics = nextNp.querySelector(".np-lyrics");
    if (lyrics) {
      if (lyricsState.active !== "") lyrics.setAttribute("data-active-lyric", lyricsState.active);
      const activeIndex = Number(lyricsState.active);
      if (lyricsState.active !== "" && !isNaN(activeIndex) && activeIndex >= 0) {
        Array.from(lyrics.querySelectorAll(".lyric-line")).forEach(function (line, index) {
          line.classList.toggle("is-active", index === activeIndex);
          line.classList.toggle("is-past", index < activeIndex);
        });
      }
      lyrics.scrollTop = lyricsState.top;
    }
  }
  PM.syncProgressDom("pc");
  PM.updateVolumeDom("pc");
};
PM.pcRenderMainOnly = function () {
  const main = document.getElementById("pc-content");
  if (!main) return;
  main.innerHTML = mainHtml();
  if (state.pc.search.trim()) main.scrollTop = 0;
  const info = topTitle();
  const titleEl = document.querySelector("#pc-app .pc-title");
  const subEl = document.querySelector("#pc-app .pc-subtitle");
  if (titleEl) titleEl.textContent = info.title;
  if (subEl) subEl.textContent = info.sub;
  PM.syncProgressDom("pc");
};
})();
