(function () {
"use strict";
const PM = window.PM = window.PM || {};
const D = window.PM_DATA;

/* ---------- 基础工具 ---------- */
const esc = PM.esc = function (value) {
  return String(value == null ? "" : value)
    .split("&").join("&amp;")
    .split("<").join("&lt;")
    .split(">").join("&gt;")
    .split(String.fromCharCode(34)).join("&quot;")
    .split(String.fromCharCode(39)).join("&#39;");
};
PM.icon = function (name, extra) {
  return `<svg class="icon ${extra || ""}" aria-hidden="true" focusable="false"><use href="#i-${name}"></use></svg>`;
};
PM.formatTime = function (seconds) {
  const total = Math.max(0, Math.round(Number(seconds) || 0));
  const minutes = Math.floor(total / 60);
  const secs = total % 60;
  return minutes + ":" + String(secs).padStart(2, "0");
};
PM.formatTotal = function (seconds) {
  const total = Math.max(0, Math.round(Number(seconds) || 0));
  const minutes = Math.round(total / 60);
  if (minutes < 60) return minutes + " 分钟";
  return Math.floor(minutes / 60) + " 小时 " + (minutes % 60) + " 分钟";
};
PM.fmtDb = function (value) {
  const n = Math.round(Number(value) || 0);
  return n > 0 ? "+" + n : String(n);
};
PM.rangePct = function (value, min, max) {
  if (max === min) return 0;
  return Math.max(0, Math.min(100, ((Number(value) - min) / (max - min)) * 100));
};
PM.normalize = function (value) {
  return String(value == null ? "" : value).trim().toLowerCase();
};

/* ---------- 数据整理 ---------- */
const albums = D.albums;
const tracks = [];
albums.forEach(function (album) {
  album.trackObjs = [];
  album.tracks.forEach(function (raw, index) {
    const track = Object.assign({}, raw, {
      trackNo: index + 1,
      albumId: album.id,
      album: album.title,
      artist: album.artist,
      year: album.year,
      genre: album.genre,
      format: album.format,
      art: album.art,
      colors: album.colors,
      local: false,
      addedAt: album.added,
      metadataVersion: 1,
      coverImage: null,
      missing: !!raw.missing,
      writable: !raw.cue,
      writableReason: raw.cue ? "CUE 分轨共享物理文件，本期只读" : "",
      lyricsSource: raw.lyrics ? "内嵌 LRC" : null
    });
    if (!track.lyrics) track.lyrics = "";
    album.trackObjs.push(track);
    tracks.push(track);
  });
});
const localTracks = D.localTracks.map(function (raw) {
  const track = Object.assign({}, raw, { local: true, albumId: null, metadataVersion: 1, coverImage: null, writable: false, writableReason: "手机本机歌曲需先回传电脑再编辑", lyrics: raw.lyrics || "", lyricsSource: raw.lyrics ? "内嵌 LRC" : null });
  return track;
});
const allTracks = tracks.concat(localTracks);
const albumsById = new Map(albums.map(function (album) { return [album.id, album]; }));
const trackById = new Map(allTracks.map(function (track) { return [track.id, track]; }));
const playlists = D.playlists.map(function (playlist) { return Object.assign({ version: 1, updatedAt: D.lastScan }, playlist); });
const folders = D.folders;
const eqPresets = D.eqPresets;
const presetById = new Map(eqPresets.map(function (preset) { return [preset.id, preset]; }));

PM.albums = albums;
PM.tracks = tracks;
PM.localTracks = localTracks;
PM.allTracks = allTracks;
PM.albumsById = albumsById;
PM.trackById = trackById;
PM.playlists = playlists;
PM.folders = folders;
PM.eqPresets = eqPresets;
PM.getTrack = function (id) { return trackById.get(id) || null; };
PM.albumTracks = function (albumId) { const album = albumsById.get(albumId); return album ? album.trackObjs : []; };
PM.playlistTracks = function (playlistId) {
  const playlist = playlists.find(function (item) { return item.id === playlistId; });
  if (!playlist) return [];
  return playlist.trackIds.map(function (id) { return trackById.get(id); }).filter(Boolean);
};
PM.albumDuration = function (album) { return album.trackObjs.reduce(function (sum, track) { return sum + track.duration; }, 0); };
PM.manualOrderTracks = function () {
  const known = new Set(tracks.map(function (track) { return track.id; }));
  const seen = new Set();
  const ordered = [];
  (state.pc.manualOrder || []).forEach(function (id) {
    if (!known.has(id) || seen.has(id)) return;
    seen.add(id);
    ordered.push(trackById.get(id));
  });
  tracks.forEach(function (track) { if (!seen.has(track.id)) { seen.add(track.id); ordered.push(track); } });
  return ordered;
};
PM.isPcTrack = function (track) { return !!(track && trackById.has(track.id) && !track.local); };
PM.collator = new Intl.Collator("zh-Hans-CN", { numeric: true, sensitivity: "base" });
PM.sortTrackList = function (list, sort, dir) {
  const arr = (list || []).slice();
  const direction = dir === "desc" ? -1 : 1;
  if (sort === "custom" || !sort) {
    const rank = new Map(PM.manualOrderTracks().map(function (track, index) { return [track.id, index]; }));
    return arr.sort(function (a, b) { return (rank.has(a.id) ? rank.get(a.id) : 999999) - (rank.has(b.id) ? rank.get(b.id) : 999999); });
  }
  const byText = function (key) { return function (a, b) { return PM.collator.compare(String(a[key] || ""), String(b[key] || "")) * direction; }; };
  if (sort === "title" || sort === "artist" || sort === "album") return arr.sort(byText(sort));
  if (sort === "year") return arr.sort(function (a, b) { return ((Number(a.year) || 0) - (Number(b.year) || 0)) * direction; });
  if (sort === "duration") return arr.sort(function (a, b) { return ((Number(a.duration) || 0) - (Number(b.duration) || 0)) * direction; });
  if (sort === "added") return arr.sort(function (a, b) { return String(a.addedAt || "").localeCompare(String(b.addedAt || "")) * direction; });
  return arr;
};

/* ---------- 歌词解析（LRC 或纯文本） ---------- */
PM.parseLrc = function (text) {
  if (!text) return [];
  const rawLines = String(text).split("\n").map(function (line) { return line.split(String.fromCharCode(13)).join("").trim(); });
  const timed = [];
  const plain = [];
  rawLines.forEach(function (line) {
    if (!line) return;
    if (line.charAt(0) === "[") {
      const end = line.indexOf("]");
      if (end > 1) {
        const stamp = line.slice(1, end);
        const parts = stamp.split(/[.:]/);
        if (parts.length >= 2 && !isNaN(parseInt(parts[0], 10)) && !isNaN(parseInt(parts[1], 10))) {
          const fraction = parts[2] ? parseInt(parts[2], 10) / Math.pow(10, parts[2].length) : 0;
          timed.push({ time: parseInt(parts[0], 10) * 60 + parseInt(parts[1], 10) + fraction, text: line.slice(end + 1).trim() });
          return;
        }
      }
    }
    plain.push(line);
  });
  if (timed.length) {
    if (plain.length) {
      plain.forEach(function (line, index) { timed.push({ time: index * 8, text: line }); });
    }
    return timed.sort(function (a, b) { return a.time - b.time; });
  }
  return plain.map(function (line, index) { return { time: index * 8, text: line }; });
};
PM.hasLyrics = function (track) { return PM.parseLrc(track && track.lyrics).length > 0; };
PM.lyricsSourceText = function (track) {
  if (!PM.hasLyrics(track)) return "暂无歌词";
  return track.lyricsSource || "内嵌 LRC";
};

/* ---------- 封面艺术（抽象几何，演示封面均为生成图形） ---------- */
const ART = {
  moon: function (c1, c2, c3) {
    return `<svg viewBox="0 0 300 300" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
      <circle cx="214" cy="96" r="44" fill="${c3}" opacity=".94"/>
      <circle cx="214" cy="96" r="63" fill="none" stroke="${c3}" stroke-opacity=".22" stroke-width="1.5"/>
      <g fill="${c3}" opacity=".6"><circle cx="52" cy="62" r="2"/><circle cx="98" cy="96" r="1.4"/><circle cx="158" cy="46" r="1.6"/><circle cx="248" cy="46" r="1.2"/><circle cx="74" cy="134" r="1.1"/></g>
      <path d="M0 236 C66 204 130 238 210 214 C252 202 280 204 300 196 V300 H0Z" fill="#050a14" opacity=".5"/>
      <path d="M0 254 C86 228 178 258 300 228" fill="none" stroke="${c3}" stroke-opacity=".28" stroke-width="1.5"/>
      <path d="M24 272 C90 256 170 274 280 252" fill="none" stroke="${c3}" stroke-opacity=".16" stroke-width="1"/>
    </svg>`;
  },
  sun: function (c1, c2, c3) {
    return `<svg viewBox="0 0 300 300" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
      <circle cx="150" cy="212" r="126" fill="none" stroke="${c3}" stroke-opacity=".18" stroke-width="1.5"/>
      <circle cx="150" cy="212" r="92" fill="${c3}" opacity=".9"/>
      <rect y="216" width="300" height="84" fill="${c1}" opacity=".48"/>
      <path d="M0 236 H300 M0 256 H300 M0 276 H300" stroke="${c1}" stroke-opacity=".36" stroke-width="2"/>
      <path d="M0 218 H300" stroke="${c3}" stroke-opacity=".5" stroke-width="1.5"/>
    </svg>`;
  },
  waves: function (c1, c2, c3) {
    return `<svg viewBox="0 0 300 300" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
      <circle cx="224" cy="82" r="30" fill="${c3}" opacity=".86"/>
      <path d="M0 176 C60 144 120 208 180 176 C240 144 270 182 300 164 V300 H0Z" fill="#042126" opacity=".34"/>
      <path d="M0 208 C70 176 130 236 200 204 C248 182 278 216 300 200" fill="none" stroke="${c3}" stroke-opacity=".7" stroke-width="2.2"/>
      <path d="M0 238 C74 208 136 262 208 232 C252 214 278 240 300 226" fill="none" stroke="${c3}" stroke-opacity=".38" stroke-width="1.6"/>
      <path d="M0 266 C70 244 140 286 214 260 C252 248 280 258 300 250" fill="none" stroke="${c3}" stroke-opacity=".22" stroke-width="1.2"/>
    </svg>`;
  },
  arch: function (c1, c2, c3) {
    return `<svg viewBox="0 0 300 300" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
      <rect x="62" y="70" width="176" height="196" rx="88" fill="none" stroke="${c3}" stroke-opacity=".8" stroke-width="2"/>
      <rect x="95" y="108" width="110" height="158" rx="55" fill="none" stroke="${c3}" stroke-opacity=".45" stroke-width="1.5"/>
      <rect x="126" y="154" width="48" height="112" rx="24" fill="${c3}" opacity=".5"/>
      <circle cx="150" cy="96" r="5" fill="${c3}" opacity=".9"/>
      <path d="M0 272 H300" stroke="${c3}" stroke-opacity=".3" stroke-width="1.5"/>
    </svg>`;
  },
  rain: function (c1, c2, c3) {
    return `<svg viewBox="0 0 300 300" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
      <g stroke="${c3}" stroke-opacity=".36" stroke-width="1.6" stroke-linecap="round">
        <path d="M54 34 L36 76"/><path d="M108 54 L86 104"/><path d="M166 28 L148 68"/><path d="M220 42 L202 80"/><path d="M270 32 L250 76"/>
        <path d="M78 120 L58 164"/><path d="M136 108 L116 152"/><path d="M190 118 L172 156"/><path d="M242 104 L222 146"/>
      </g>
      <circle cx="206" cy="122" r="66" fill="none" stroke="${c3}" stroke-opacity=".2" stroke-width="2"/>
      <circle cx="206" cy="122" r="34" fill="none" stroke="${c3}" stroke-opacity=".14" stroke-width="1.5"/>
      <path d="M0 244 C80 224 160 256 300 226 V300 H0Z" fill="#07120f" opacity=".36"/>
    </svg>`;
  },
  mountain: function (c1, c2, c3) {
    return `<svg viewBox="0 0 300 300" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
      <circle cx="218" cy="86" r="36" fill="${c3}" opacity=".82"/>
      <path d="M-10 300 L112 138 L170 208 L208 168 L320 300Z" fill="#10251e" opacity=".48"/>
      <path d="M52 300 L156 176 L214 240 L252 200 L330 300Z" fill="#0a1a15" opacity=".62"/>
      <path d="M112 138 L132 166 L118 174 L100 162 Z" fill="${c3}" opacity=".5"/>
      <path d="M0 268 C80 252 204 270 300 248" fill="none" stroke="${c3}" stroke-opacity=".28" stroke-width="1.5"/>
    </svg>`;
  },
  grid: function (c1, c2, c3) {
    return `<svg viewBox="0 0 300 300" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
      <g stroke="${c3}" stroke-opacity=".35" stroke-width="1.2">
        <path d="M0 214 H300"/><path d="M0 240 H300"/><path d="M0 270 H300"/><path d="M0 296 H300"/>
        <path d="M36 214 L-30 300"/><path d="M98 214 L50 300"/><path d="M160 214 L140 300"/><path d="M222 214 L236 300"/><path d="M284 214 L332 300"/>
      </g>
      <circle cx="150" cy="122" r="64" fill="${c3}" opacity=".84"/>
      <circle cx="150" cy="122" r="80" fill="none" stroke="${c3}" stroke-opacity=".24" stroke-width="1.5"/>
      <path d="M0 132 H300" stroke="${c3}" stroke-opacity=".2" stroke-width="1"/>
    </svg>`;
  },
  platform: function (c1, c2, c3) {
    return `<svg viewBox="0 0 300 300" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
      <g stroke="${c3}" stroke-opacity=".34" stroke-width="2">
        <path d="M0 66 L300 28"/><path d="M0 96 L300 58"/><path d="M0 126 L300 88"/>
      </g>
      <circle cx="210" cy="174" r="68" fill="none" stroke="${c3}" stroke-opacity=".5" stroke-width="2"/>
      <rect x="56" y="160" width="110" height="64" rx="7" fill="${c3}" opacity=".86"/>
      <path d="M80 190 H142" stroke="${c1}" stroke-width="3" stroke-linecap="round"/>
      <path d="M0 264 H300" stroke="${c3}" stroke-opacity=".25" stroke-width="1.5"/>
    </svg>`;
  }
};
PM.cover = function (entity, options) {
  const opts = options || {};
  const colors = entity && entity.colors ? entity.colors : ["#22262d", "#3f4652", "#d4d8de"];
  const fn = ART[entity && entity.art] || ART.sun;
  const label = opts.label ? ` role="img" aria-label="${esc(opts.label)}"` : ` aria-hidden="true"`;
  const rounded = opts.round ? " is-round" : "";
  const extra = opts.className ? " " + opts.className : "";
  const style = opts.style ? ";" + opts.style : "";
  const image = entity && entity.coverImage ? `<img class="cover-image" src="${esc(entity.coverImage)}" alt="">` : fn(colors[0], colors[1], colors[2]);
  return `<div class="cover${rounded}${extra}" style="--c1:${colors[0]};--c2:${colors[1]};--c3:${colors[2]}${style}"${label}>${image}</div>`;
};

/* ---------- 状态 ---------- */
function makePlayer(queue) {
  const ids = (queue || []).slice();
  const idx = Math.max(0, ids.indexOf("a1t3"));
  return { queue: ids, index: idx, playing: false, progress: 38, volume: 0.72, muted: false, playMode: "sequential", shuffleHistory: [] };
}
function makeParametric(simple) {
  return [
    { type: "low-shelf", freq: 120, gain: simple.low, q: 0.7 },
    { type: "peaking", freq: 1000, gain: simple.mid, q: 1 },
    { type: "high-shelf", freq: 8000, gain: simple.high, q: 0.7 }
  ];
}
const initialPreset = eqPresets[0];
const state = {
  platform: "pc",
  theme: "dark",
  version: "0.2.0",
  build: "20261224",
  favorites: new Set(D.favorites),
  recent: D.recent.slice(),
  options: { autoScan: true, cueSplit: true, wifiOnly: true, backgroundPlay: true },
  cacheLimit: "1 GB",
  update: {
    noticeOpen: true,
    autoCheckEnabled: true,
    status: "not_checked",
    lastCheckedAt: null,
    lastAutoCheckFailed: false,
    demoScenario: "found",
    notifiedVersions: [],
    foundVersion: "0.3.0",
    cooldownUntil: 0
  },
  eq: {
    mode: "simple",
    presetId: initialPreset.id,
    simple: Object.assign({}, initialPreset.simple),
    bands: initialPreset.bands.slice(),
    preamp: 0,
    parametric: makeParametric(initialPreset.simple),
    replayGain: initialPreset.loudness ? "track" : "off"
  },
  pc: {
    view: "library",
    lastLibraryTab: "albums",
    tab: "albums",
    albumSort: "recent",
    songSort: "custom",
    songSortDir: "asc",
    manualOrder: tracks.map(function (track) { return track.id; }),
    libraryRevision: 1,
    albumId: null,
    playlistId: "p1",
    search: "",
    queueOpen: false,
    nowPlayingOpen: false,
    nowPlayingAnimate: false,
    scanning: false,
    modal: null,
    tagConfirm: false,
    tagDirty: false,
    tagDraft: null,
    menuOpen: false,
    allSongsFollow: true,
    orderEditing: false,
    orderDraft: [],
    orderDraftDirty: false,
    orderConfirm: false,
    playlistForm: null,
    playlistFormConfirm: false,
    playlistPicker: null,
    playlistAdd: null,
    playlistSelecting: false,
    playlistSelected: [],
    playlistRemoveConfirm: null,
    playlistMenuOpen: false,
    playlistDeleteId: null,
    uploadDir: "D:\\Music\\Uploads",
    extraLibraryRoots: [],
    uploadDirDraft: null,
    output: {
      mode: "follow",
      endpointId: null,
      systemDefaultId: "spk-realtek",
      devices: [
        { id: "spk-realtek", name: "扬声器", detail: "Realtek USB Audio · 媒体播放", container: "主板音频", active: true },
        { id: "hdmi-lg", name: "LG HDR 4K", detail: "HDMI · NVIDIA High Definition Audio", container: "显示器音频", active: true },
        { id: "bt-wh", name: "WH-1000XM5", detail: "蓝牙立体声 · 媒体播放", container: "蓝牙音频", active: true },
        { id: "usb-dac", name: "USB DAC", detail: "USB Audio · 耳机输出", container: "外置声卡", active: true }
      ]
    },
    outputDialog: { failNext: false, error: null },
    aboutDoc: null,
    devices: [
      { id: "d1", name: "Pixel 8", info: "当前在线 · 局域网", online: true },
      { id: "d2", name: "红米 Note 12", info: "3 天前连接", online: false }
    ],
    player: makePlayer(D.defaultPcQueue)
  },
  app: {
    tab: "home",
    source: "remote",
    remoteView: "tracks",
    connected: true,
    screen: "tabs",
    search: "",
    modal: null,
    albumId: null,
    playlistId: null,
    collection: null,
    lyricsTrackId: null,
    localPermission: false,
    uploads: [],
    downloads: [],
    allTracksFollow: true,
    playlistForm: null,
    playlistFormConfirm: false,
    playlistAdd: null,
    playlistSelecting: false,
    playlistSelected: [],
    playlistRemoveConfirm: null,
    playlistMenuOpen: false,
    playlistDeleteId: null,
    tagDraft: null,
    tagConfirm: false,
    trackMenuId: null,
    aboutDoc: null,
    player: makePlayer(D.defaultAppQueue)
  }
};
PM.state = state;
PM.makePlayer = makePlayer;

/* ---------- 队列与曲目上下文 ---------- */
PM.player = function (platform) { return platform === "app" ? state.app.player : state.pc.player; };
PM.queueTracks = function (platform) {
  const player = PM.player(platform);
  return player.queue.map(function (id) { return trackById.get(id); }).filter(Boolean);
};
PM.currentTrack = function (platform) {
  const player = PM.player(platform);
  if (!player.queue.length) return null;
  if (player.index < 0 || player.index >= player.queue.length) player.index = 0;
  return trackById.get(player.queue[player.index]) || null;
};
PM.remember = function (id) {
  if (!trackById.has(id)) return;
  state.recent = [id].concat(state.recent.filter(function (item) { return item !== id; })).slice(0, 24);
};
PM.toggleFavorite = function (id) {
  if (state.favorites.has(id)) state.favorites.delete(id); else state.favorites.add(id);
};
PM.pcConnectionCounts = function () {
  const total = state.pc.devices.length;
  const online = state.pc.devices.filter(function (device) { return device.online; }).length;
  return { total: total, online: online };
};
PM.pcConnectionSummary = function () {
  const counts = PM.pcConnectionCounts();
  if (!counts.total) return "暂无已配对设备";
  if (!counts.online) return counts.total + " 台已配对 · 无设备在线";
  return "局域网在线 · " + counts.online + "/" + counts.total + " 台设备";
};
PM.syncDevicesWithApp = function () {
  const connected = !!state.app.connected;
  const existing = state.pc.devices.find(function (device) { return device.id === "d1"; });
  if (existing) {
    existing.online = connected;
    existing.info = connected ? "当前在线 · 局域网" : "已断开 · 等待重新连接";
  } else if (connected) {
    state.pc.devices.unshift({ id: "d1", name: "Pixel 8", info: "当前在线 · 局域网", online: true });
  }
};
PM.searchTracks = function (list, query) {
  const q = PM.normalize(query);
  if (!q) return [];
  return list.filter(function (track) {
    return [track.title, track.artist, track.album, track.genre, track.format].some(function (field) { return PM.normalize(field).includes(q); });
  });
};
PM.searchAlbums = function (list, query) {
  const q = PM.normalize(query);
  if (!q) return [];
  return list.filter(function (album) {
    return [album.title, album.artist, album.genre, album.format, album.year].some(function (field) { return PM.normalize(field).includes(q); });
  });
};
PM.pcSearchMatches = function () {
  const q = state.pc.search;
  return { query: q, albums: PM.searchAlbums(albums, q), tracks: PM.searchTracks(tracks, q) };
};
PM.appSearchMatches = function () {
  const q = state.app.search;
  if (!q.trim()) return { query: q, tracks: [], albums: [], remoteTracks: [], localTracks: [] };
  const offlineIds = state.app.downloads;
  const remotePool = state.app.connected ? tracks : tracks.filter(function (track) { return offlineIds.indexOf(track.albumId) >= 0; });
  const albumPool = state.app.connected ? albums : albums.filter(function (album) { return offlineIds.indexOf(album.id) >= 0; });
  const remoteTracks = PM.searchTracks(remotePool, q);
  const localTracksFound = state.app.localPermission ? PM.searchTracks(localTracks, q) : [];
  const albumMatches = PM.searchAlbums(albumPool, q);
  return { query: q, tracks: remoteTracks.concat(localTracksFound), albums: albumMatches, remoteTracks: remoteTracks, localTracks: localTracksFound };
};
PM.resolveQueueIds = function (context, platform) {
  const parts = String(context || "").split(":");
  const kind = parts[0];
  const arg = parts.slice(1).join(":");
  const isApp = platform === "app";
  if (kind === "album") return PM.albumTracks(arg).map(function (t) { return t.id; });
  if (kind === "app-album") return PM.albumTracks(arg).map(function (t) { return t.id; });
  if (kind === "playlist") return PM.playlistTracks(arg).map(function (t) { return t.id; });
  if (kind === "app-playlist") return PM.playlistTracks(arg).map(function (t) { return t.id; });
  if (kind === "all" || kind === "remote" || kind === "app-remote") return PM.manualOrderTracks().map(function (t) { return t.id; });
  if (kind === "app-local") return localTracks.map(function (t) { return t.id; });
  if (kind === "recent" || kind === "app-recent") {
    const allowed = new Set((isApp ? allTracks : tracks).map(function (t) { return t.id; }));
    return state.recent.filter(function (id) { return allowed.has(id); });
  }
  if (kind === "favorites" || kind === "app-favorites") {
    return (isApp ? allTracks : tracks).filter(function (t) { return state.favorites.has(t.id); }).map(function (t) { return t.id; });
  }
  if (kind === "pc-favorites") return tracks.filter(function (t) { return state.favorites.has(t.id); }).map(function (t) { return t.id; });
  if (kind === "search") return PM.pcSearchMatches().tracks.map(function (t) { return t.id; });
  if (kind === "app-search") return PM.appSearchMatches().tracks.map(function (t) { return t.id; });
  if (kind === "queue") return PM.player(platform).queue.slice();
  return [];
};

/* ---------- 播放模式（v0.2 四选一） ---------- */
PM.playModes = {
  sequential: { label: "顺序播放", desc: "按队列顺序播放，播到末尾自动停止；手动首尾不可越界。", icon: "order" },
  repeatAll: { label: "列表循环", desc: "播到队列末尾后回到开头；手动切歌同样首尾相接。", icon: "repeat" },
  repeatOne: { label: "单曲循环", desc: "自动重播当前歌曲；手动上一首/下一首仍按列表循环切歌。", icon: "repeat-one" },
  shuffle: { label: "随机播放", desc: "随机生成播放次序，不改变队列顺序；播完一轮后重新洗牌。", icon: "shuffle" }
};
PM.playMode = function (platform) {
  const player = PM.player(platform);
  return PM.playModes[player.playMode] ? player.playMode : "sequential";
};
PM.playModeLabel = function (platform) { return PM.playModes[PM.playMode(platform)].label; };
PM.canPrev = function (platform) {
  const player = PM.player(platform);
  const len = player.queue.length;
  if (len <= 1) return false;
  const mode = PM.playMode(platform);
  if (mode === "sequential") return player.index > 0;
  if (mode === "shuffle") return (player.shuffleHistory || []).length > 1;
  return true;
};
PM.canNext = function (platform) {
  const player = PM.player(platform);
  const len = player.queue.length;
  if (len <= 1) return false;
  const mode = PM.playMode(platform);
  if (mode === "sequential") return player.index < len - 1;
  return true;
};

/* ---------- 输出设备（v0.2） ---------- */
PM.outputDevice = function (id) {
  if (!id) return null;
  return state.pc.output.devices.find(function (device) { return device.id === id; }) || null;
};
PM.outputSummary = function () {
  const output = state.pc.output;
  const systemDefault = PM.outputDevice(output.systemDefaultId);
  const selected = PM.outputDevice(output.endpointId);
  if (output.mode !== "explicit") {
    const ready = !!(systemDefault && systemDefault.active);
    return {
      mode: "follow", endpointId: null, device: null, systemDefault: systemDefault,
      unavailable: !ready, ready: ready,
      title: "跟随系统默认",
      detail: ready ? "当前：" + systemDefault.name + " · " + systemDefault.detail : "未检测到输出设备"
    };
  }
  const available = !!(selected && selected.active);
  return {
    mode: "explicit", endpointId: output.endpointId, device: selected, systemDefault: systemDefault,
    unavailable: !available, ready: available,
    title: available ? "当前选择：" + selected.name : "当前选择（不可用）",
    detail: available
      ? selected.detail + " · " + selected.container
      : (selected ? selected.name + " · " + selected.detail + " · 已断开" : "所选输出设备已不可用")
  };
};

/* ---------- 关于、更新与隐私文案 ---------- */
PM.RELEASES_URL = "https://github.com/a845742985/personal-music/releases/latest";
PM.formatDateTime = function (ts) {
  if (!ts) return "尚未检查";
  const date = new Date(ts);
  if (isNaN(date.getTime())) return "尚未检查";
  const pad = function (n) { return String(n).padStart(2, "0"); };
  return date.getFullYear() + "-" + pad(date.getMonth() + 1) + "-" + pad(date.getDate()) + " " + pad(date.getHours()) + ":" + pad(date.getMinutes());
};
PM.updateStatusText = function () {
  const u = state.update;
  if (u.status === "checking") return { label: "正在检查更新…", tone: "progress", detail: "正在访问 GitHub Releases（原型演示，不发起真实请求）。" };
  if (u.status === "up_to_date") return { label: "已是最新版本", tone: "success", detail: "当前稳定版 v" + state.version + " 没有可用更新。" };
  if (u.status === "found") return { label: "发现新版本 v" + u.foundVersion, tone: "accent", detail: "可前往 GitHub Releases 查看更新说明与下载。" };
  if (u.status === "current_newer") return { label: "当前版本较新", tone: "info", detail: "发布通道没有比 v" + state.version + " 更高的稳定版。" };
  if (u.status === "no_release") return { label: "暂无正式发布", tone: "info", detail: "GitHub 上还没有正式 Release；可稍后再检查。" };
  if (u.status === "no_asset") return { label: "本平台暂无安装包", tone: "warning", detail: "该稳定版未提供当前平台的安装包，不会提示下载。" };
  if (u.status === "failed") return { label: "检查失败", tone: "error", detail: "未能连接 GitHub Releases；可稍后重试，或直接打开 Releases 查看。" };
  if (u.status === "rate_limited") return { label: "请求受限", tone: "warning", detail: "GitHub API 暂时限流；请稍后再试或直接打开 Releases。" };
  return {
    label: "尚未检查", tone: "idle",
    detail: u.autoCheckEnabled ? "自动检查约在启动 15 秒后发生；也可以现在手动检查。" : "自动检查已关闭，仍可手动检查。"
  };
};
PM.aboutDocs = {
  learning: {
    title: "学习声明", subtitle: "为什么做这个项目",
    sections: [
      { heading: "个人学习与技术实践", paragraphs: ["personal-music 是个人以学习、自用和技术实践为目的开发的跨平台音乐播放器。当前不提供商业服务、账号体系或服务等级承诺（SLA）。"] },
      { heading: "与许可证的关系", paragraphs: ["学习用途是项目目的说明，不构成额外的使用限制。正式发布后的源码使用、修改与再分发，以仓库最终确定的 LICENSE 为准。", "截至原型 v0.2 核对时，仓库尚未添加 LICENSE，也没有发布 Release；在此之前不将项目描述为已开源，也不写入“仅供学习、禁止商用”。"] }
    ]
  },
  disclaimer: {
    title: "免责声明", subtitle: "使用前请了解",
    sections: [
      { heading: "软件按现状提供", paragraphs: ["本软件按仓库最终许可证提供，不附带适销性、特定用途适用性等保证；请自行备份音乐文件、标签与元数据。"] },
      { heading: "音乐与内容授权", paragraphs: ["本项目不提供音源、音乐下载或 DRM 绕过能力。导入的曲库、上传的音频、写入的标签与在线匹配的歌词，均需由你确认拥有合法授权；第三方歌词与数据的版权归原权利人，准确性不作保证。"] },
      { heading: "写入与收听风险", paragraphs: ["标签与封面写回会修改原文件；长时间高音量、强力均衡或响度提升可能损伤听力。请自行控制音量并保留备份。"] },
      { heading: "责任限制", paragraphs: ["责任限制与保证排除以仓库许可证条款为准；本条不排除依法不能排除的责任。"] }
    ]
  },
  privacy: {
    title: "隐私说明", subtitle: "本地优先 ≠ 从不联网",
    sections: [
      { heading: "本地保存", paragraphs: ["音频、曲库索引、歌单、播放队列、收藏与设置默认保存在你的设备。项目不设账号，也不接入项目自营的遥测或崩溃收集服务。"] },
      { heading: "检查更新", paragraphs: ["仅在你允许自动检查或主动点击时，通过 HTTPS 访问 GitHub 的固定 Releases API。请求会发送应用名、版本、平台，以及普通 HTTPS 请求的 User-Agent 与 IP；不会发送曲库、账号、设备 ID 或 Token。关闭自动检查后不再发起自动请求。"] },
      { heading: "在线歌词与元数据匹配", paragraphs: ["只有在你主动请求匹配或获取歌词时，才会向内置 LRCLIB 源或你自行配置的第三方源发送歌曲标题、艺人、专辑、时长及搜索词，并暴露请求 IP。不使用在线源时，不会因播放而发送。"] },
      { heading: "手机访问电脑", paragraphs: ["手机与电脑优先在局域网直连。若你自行启用 Tailscale、自建 HTTPS 或其他组网方式，音频、封面、曲库元数据与写操作可能经所选服务或中继转发；项目不提供中转服务器。"] },
      { heading: "上传与标签修改", paragraphs: ["仅在你主动上传或提交修改时，文件与修改会从手机发往你已配对的电脑；可取消尚未开始的待传任务。App 的标签修改最终由电脑统一写入文件。"] },
      { heading: "第三方服务与系统", paragraphs: ["第三方歌词/服务按各自条款与隐私政策处理数据；系统代理、浏览器、路由器与组网工具也可能记录流量。以上仅说明应用自身发起的请求。"] }
    ]
  },
  licenses: {
    title: "开源许可与第三方声明", subtitle: "发布前门禁（原型演示）",
    sections: [
      { heading: "项目许可证待确定", paragraphs: ["截至原型 v0.2 核对时，仓库没有 LICENSE，也没有 Release。正式发布前需由项目所有者确定最终许可证、版权人与年份；在此之前不宣称项目已开源，也不在界面中展示候选许可证简称。"] },
      { heading: "FFmpeg 与 LGPL", paragraphs: ["只使用 LGPL 兼容的 FFmpeg 构建。发布前须确定动态链接或随附库方案，提供构建配置、对应源码或有效书面要约、可重链接材料、第三方版权声明与 SBOM，并确认没有打入 GPL 组件。本原型未打包 FFmpeg。"] },
      { heading: "其他第三方组件", paragraphs: ["正式安装包将随附 Flutter、Media3、cpal、lofty、SQLite/drift 等组件的版本与许可证文本；发布资产须同时包含 Windows 安装包、Android APK 与 SHA256SUMS.txt。原型界面中的名称仅用于说明，不代表合作或背书。"] },
      { heading: "商标", paragraphs: ["Windows、Android、GitHub、FFmpeg、LRCLIB、Flutter 等名称与商标归各自权利人所有；本项目与上述主体无隶属、合作或背书关系。"] }
    ]
  }
};
PM.validateUploadDir = function (value, options) {
  const opts = options || {};
  function fail(message) { return { ok: false, normalized: "", kind: "error", message: message, warnings: [] }; }
  let path = String(value == null ? "" : value).trim();
  if (!path) return fail("请输入保存目录。");
  path = path.split("/").join("\\");
  while (path.length > 3 && path.charAt(path.length - 1) === "\\") path = path.slice(0, -1);
  const unc = path.slice(0, 2) === "\\\\";
  const drive = !unc && path.length >= 3 && /[A-Za-z]/.test(path.charAt(0)) && path.charAt(1) === ":" && path.charAt(2) === "\\";
  if (!unc && !drive) return fail("请输入完整路径，例如 D:\\Music\\Uploads 或 \\\\NAS\\Music\\Uploads。");
  if (drive && path.length <= 3) return fail("不能直接使用磁盘根目录，请选择其下的文件夹。");
  if (unc) {
    const segs = path.slice(2).split("\\").filter(Boolean);
    if (segs.length < 2) return fail("请输入网络共享下的具体文件夹路径。");
  }
  const rest = drive ? path.slice(3) : path.slice(2);
  const segments = rest.split("\\");
  if (segments.some(function (seg) { return seg === "." || seg === ".."; })) return fail("路径不能包含 . 或 .. 片段。");
  if (/[<>"|?*]/.test(path)) return fail("路径包含 Windows 不允许的字符（< > \" | ? *）。");
  if (rest.indexOf(":") >= 0) return fail("路径包含非法冒号。");
  if (/[\u0000-\u001f]/.test(path)) return fail("路径包含控制字符。");
  const lower = path.toLowerCase();
  const protectedRoots = ["c:\\windows", "c:\\program files", "c:\\program files (x86)", "c:\\programdata", "c:\\$recycle.bin", "c:\\system volume information"];
  if (protectedRoots.some(function (root) { return lower === root || lower.indexOf(root + "\\") === 0; })) return fail("不能使用系统或受保护目录，请选择普通文件夹。");
  if (opts.failWriteDemo) return fail("目录不可写：演示条件为“写入探测失败”，请选择其他目录。");
  const musicRoot = String(D.musicRoot || "").toLowerCase();
  const roots = [musicRoot].concat(state.pc.extraLibraryRoots.map(function (root) { return String(root.path || "").toLowerCase(); }));
  const inside = roots.some(function (root) { return !!root && (lower === root || lower.indexOf(root + "\\") === 0); });
  const warnings = [];
  if (lower.indexOf("onedrive") >= 0) warnings.push("该目录位于 OneDrive 等云同步路径，系统可能把文件同步到云端，请确认是否符合本地优先预期。");
  if (unc) warnings.push("网络位置断开时会导致上传失败。");
  if (musicRoot && lower === musicRoot) warnings.push("将直接保存在媒体库根目录，建议使用独立子目录。");
  if (inside) return { ok: true, normalized: path, kind: "inside", message: "该目录已在媒体库内，将复用现有媒体库根，不重复扫描。", warnings: warnings };
  return { ok: true, normalized: path, kind: "new", message: "此目录将加入媒体库；其中已有的音频也会被扫描，未识别的文件不会移动或删除。", warnings: warnings };
};

/* ---------- 音效状态辅助 ---------- */
PM.eqModeLabels = { simple: "小白模式", advanced: "进阶模式", pro: "专业模式" };
PM.eqBandLabels = ["31.25", "62.5", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"];
PM.eqTypeLabels = { peaking: "峰值", "low-shelf": "低架", "high-shelf": "高架" };
PM.eqCurrentName = function () {
  if (!state.eq.presetId) return "自定义";
  const preset = presetById.get(state.eq.presetId);
  return preset ? preset.name : "自定义";
};
PM.eqSimpleGroups = { low: [0, 1, 2], mid: [3, 4, 5, 6], high: [7, 8, 9] };
PM.eqParametricGroups = ["low", "mid", "high"];
PM.eqSyncParametricGains = function () {
  PM.eqParametricGroups.forEach(function (key, index) {
    if (state.eq.parametric[index]) state.eq.parametric[index].gain = state.eq.simple[key];
  });
};
PM.eqApplyPreset = function (id) {
  const preset = presetById.get(id);
  if (!preset) return;
  state.eq.presetId = id;
  state.eq.simple = Object.assign({}, preset.simple);
  state.eq.bands = preset.bands.slice();
  state.eq.replayGain = preset.loudness ? "track" : "off";
  state.eq.parametric = makeParametric(preset.simple);
};
PM.eqSetSimple = function (key, value) {
  const next = Math.max(-12, Math.min(12, Math.round(Number(value) || 0)));
  const prev = state.eq.simple[key];
  const delta = next - prev;
  state.eq.simple[key] = next;
  (PM.eqSimpleGroups[key] || []).forEach(function (index) {
    state.eq.bands[index] = Math.max(-12, Math.min(12, state.eq.bands[index] + delta));
  });
  state.eq.presetId = null;
  PM.eqSyncParametricGains();
};
PM.eqSetBand = function (index, value) {
  state.eq.bands[index] = Math.max(-12, Math.min(12, Math.round(Number(value) || 0)));
  state.eq.simple.low = Math.round((state.eq.bands[0] + state.eq.bands[1] + state.eq.bands[2]) / 3);
  state.eq.simple.mid = Math.round((state.eq.bands[3] + state.eq.bands[4] + state.eq.bands[5] + state.eq.bands[6]) / 4);
  state.eq.simple.high = Math.round((state.eq.bands[7] + state.eq.bands[8] + state.eq.bands[9]) / 3);
  state.eq.presetId = null;
  PM.eqSyncParametricGains();
};
PM.eqSetParametricGain = function (index, value) {
  const row = state.eq.parametric[index];
  if (!row) return;
  const next = Math.max(-12, Math.min(12, Math.round(Number(value) || 0)));
  row.gain = next;
  const key = PM.eqParametricGroups[index];
  if (key) {
    state.eq.simple[key] = next;
    (PM.eqSimpleGroups[key] || []).forEach(function (bandIndex) { state.eq.bands[bandIndex] = next; });
  }
  state.eq.presetId = null;
};
PM.eqReset = function () {
  state.eq.mode = "simple";
  state.eq.preamp = 0;
  PM.eqApplyPreset("pop");
};
PM.eqMarkup = function (context) {
  const eq = state.eq;
  const ctx = esc(context);
  const currentName = esc(PM.eqCurrentName());
  const modeLabel = PM.eqModeLabels[eq.mode] || "";
  let modeContent = "";
  if (eq.mode === "simple") {
    const simple = eq.simple;
    modeContent = `
      <div class="eq-panel" id="eq-panel-simple" role="tabpanel" aria-label="小白模式">
        <div class="eq-slider-row">
          <label for="eq-low-${ctx}">低音</label>
          <input id="eq-low-${ctx}" class="range" type="range" min="-12" max="12" step="1" value="${simple.low}" style="--val:${PM.rangePct(simple.low, -12, 12)}%" data-eq-simple="low" aria-valuetext="${PM.fmtDb(simple.low)} dB">
          <span class="eq-db" data-eq-value="simple-low">${PM.fmtDb(simple.low)} dB</span>
        </div>
        <div class="eq-slider-row">
          <label for="eq-mid-${ctx}">人声</label>
          <input id="eq-mid-${ctx}" class="range" type="range" min="-12" max="12" step="1" value="${simple.mid}" style="--val:${PM.rangePct(simple.mid, -12, 12)}%" data-eq-simple="mid" aria-valuetext="${PM.fmtDb(simple.mid)} dB">
          <span class="eq-db" data-eq-value="simple-mid">${PM.fmtDb(simple.mid)} dB</span>
        </div>
        <div class="eq-slider-row">
          <label for="eq-high-${ctx}">高音</label>
          <input id="eq-high-${ctx}" class="range" type="range" min="-12" max="12" step="1" value="${simple.high}" style="--val:${PM.rangePct(simple.high, -12, 12)}%" data-eq-simple="high" aria-valuetext="${PM.fmtDb(simple.high)} dB">
          <span class="eq-db" data-eq-value="simple-high">${PM.fmtDb(simple.high)} dB</span>
        </div>
        <div class="eq-toggle-row">
          <div class="setting-label"><strong>响度归一化</strong><span>按曲目响度自动补偿音量，避免忽大忽小</span></div>
          <button type="button" class="switch" role="switch" aria-checked="${eq.replayGain !== "off" ? "true" : "false"}" aria-label="响度归一化" data-action="eq-loudness"></button>
        </div>
        <p class="eq-helper">${PM.icon("sliders")}<span>先用预设和三个滑杆听出差别；需要更细的控制，切到“进阶模式”。</span></p>
      </div>`;
  } else if (eq.mode === "advanced") {
    const bands = eq.bands;
    let bandHtml = "";
    if (context === "app") {
      bands.forEach(function (value, index) {
        bandHtml += `
          <div class="eq-band-row">
            <label for="eq-band-${ctx}-${index}">${PM.eqBandLabels[index]} Hz</label>
            <input id="eq-band-${ctx}-${index}" class="range" type="range" min="-12" max="12" step="1" value="${value}" style="--val:${PM.rangePct(value, -12, 12)}%" data-eq-band="${index}" aria-valuetext="${PM.fmtDb(value)} dB">
            <span class="eq-db" data-eq-band-value="${index}">${PM.fmtDb(value)} dB</span>
          </div>`;
      });
      bandHtml = `<div class="eq-band-list">${bandHtml}</div>`;
    } else {
      bands.forEach(function (value, index) {
        bandHtml += `
          <div class="eq-band">
            <span class="eq-band-value" data-eq-band-value="${index}">${PM.fmtDb(value)}</span>
            <div class="eq-band-slider">
              <input class="range" type="range" min="-12" max="12" step="1" value="${value}" style="--val:${PM.rangePct(value, -12, 12)}%" data-eq-band="${index}" aria-label="${PM.eqBandLabels[index]} 赫兹" aria-valuetext="${PM.fmtDb(value)} dB">
            </div>
            <span class="eq-band-label">${PM.eqBandLabels[index]}</span>
          </div>`;
      });
      bandHtml = `<div class="eq-band-chart">${bandHtml}</div>`;
    }
    modeContent = `
      <div class="eq-panel" id="eq-panel-advanced" role="tabpanel" aria-label="进阶模式">
        ${bandHtml}
        <div class="eq-preamp-row">
          <label for="eq-preamp-${ctx}">前置增益</label>
          <input id="eq-preamp-${ctx}" class="range" type="range" min="-12" max="0" step="1" value="${eq.preamp}" style="--val:${PM.rangePct(eq.preamp, -12, 0)}%" data-eq-preamp aria-valuetext="${PM.fmtDb(eq.preamp)} dB">
          <span class="eq-db" data-eq-value="preamp">${PM.fmtDb(eq.preamp)} dB</span>
        </div>
        <p class="eq-helper">${PM.icon("sliders")}<span>10 段图形均衡器。拖动滑块会实时生效，并将当前预设切换为“自定义”；降低前置增益可给提升留出余量，避免削波。</span></p>
      </div>`;
  } else {
    let rows = "";
    eq.parametric.forEach(function (row, index) {
      const typeOptions = ["peaking", "low-shelf", "high-shelf"].map(function (type) {
        return `<option value="${type}"${row.type === type ? " selected" : ""}>${PM.eqTypeLabels[type]}</option>`;
      }).join("");
      rows += `
        <div class="eq-pro-row">
          <span class="select-wrap">${PM.icon("chev-down")}<select class="select" data-eq-pro="type" data-index="${index}" aria-label="第 ${index + 1} 个频段的类型">${typeOptions}</select></span>
          <input class="input" type="number" min="20" max="20000" step="1" value="${row.freq}" data-eq-pro="freq" data-index="${index}" aria-label="第 ${index + 1} 个频段的频率（赫兹）">
          <input class="input" type="number" min="-12" max="12" step="1" value="${row.gain}" data-eq-pro="gain" data-index="${index}" aria-label="第 ${index + 1} 个频段的增益（分贝）">
          <input class="input" type="number" min="0.1" max="10" step="0.1" value="${row.q}" data-eq-pro="q" data-index="${index}" aria-label="第 ${index + 1} 个频段的 Q 值">
        </div>`;
    });
    const output = PM.outputSummary();
    const outputControl = context === "app"
      ? `<div class="eq-extra-item eq-extra-row eq-extra-output"><span class="setting-label"><strong>输出设备</strong><span>由系统接管；设备路由不随 EQ 预设共享</span></span></div>`
      : `<div class="eq-extra-item eq-extra-row eq-extra-output"><span class="setting-label"><strong>输出设备 · ${esc(output.title)}</strong><span>${esc(output.detail)}</span></span><button type="button" class="btn btn-secondary btn-sm output-pick-btn" data-action="pc-open-output" aria-haspopup="dialog" aria-label="更改输出设备，当前：${esc(output.title)}">${PM.icon("volume")}更改</button></div>`;
    const replayOptions = [
      ["off", "关闭"],
      ["track", "按曲目（Track）"],
      ["album", "按专辑（Album）"]
    ].map(function (item) { return `<option value="${item[0]}"${eq.replayGain === item[0] ? " selected" : ""}>${item[1]}</option>`; }).join("");
    modeContent = `
      <div class="eq-panel" id="eq-panel-pro" role="tabpanel" aria-label="专业模式">
        <div class="eq-pro-table" role="group" aria-label="参数均衡器">
          <div class="eq-pro-head"><span>类型</span><span>频率 (Hz)</span><span>增益 (dB)</span><span>Q</span></div>
          ${rows}
        </div>
        <div class="eq-extra-grid">
          ${outputControl}
          <div class="eq-extra-item eq-extra-row eq-extra-replay">
            <span class="setting-label"><label for="eq-replay-${ctx}">响度归一化</label><span>按曲目或专辑响度补偿音量，避免忽大忽小。</span></span>
            <span class="select-wrap">${PM.icon("chev-down")}<select id="eq-replay-${ctx}" class="select" data-eq-replay>${replayOptions}</select></span>
          </div>
        </div>
        <p class="eq-helper">${PM.icon("lock")}<span>三种模式共用同一组 EQ 参数：选择预设或调整任一模式，会同步到其他模式并标记“自定义”。输出设备由当前设备独立管理。</span></p>
      </div>`;
  }
  const presetsHtml = eqPresets.map(function (preset) {
    const active = eq.presetId === preset.id;
    return `<button type="button" class="eq-preset${active ? " is-active" : ""}" data-action="eq-preset" data-preset="${preset.id}" aria-pressed="${active ? "true" : "false"}">
      <strong>${esc(preset.name)}</strong><span>${esc(preset.tagline)}</span>
    </button>`;
  }).join("");
  return `
    <div class="eq" data-eq-context="${ctx}">
      <div class="eq-topline">
        <div class="segmented" role="tablist" aria-label="音效模式">
          ${["simple", "advanced", "pro"].map(function (mode) { return `<button type="button" role="tab" aria-selected="${eq.mode === mode ? "true" : "false"}" data-action="eq-mode" data-mode="${mode}">${PM.eqModeLabels[mode]}</button>`; }).join("")}
        </div>
        <div class="eq-current">当前：<strong data-eq-current>${currentName}</strong><span>·</span><span>${modeLabel}</span></div>
      </div>
      <div class="eq-presets" role="group" aria-label="音效预设">${presetsHtml}</div>
      ${modeContent}
      <div class="eq-note">${PM.icon("check")}<span>预设与参数使用同一套滤波器规格，双端共享；小白、进阶、专业会同步到同一组 EQ 参数，任一处修改都会标记为“自定义”。</span></div>
    </div>`;
};

/* ---------- 演示二维码（不可扫描） ---------- */
PM.fakeQr = function (seed) {
  const n = 25;
  const quiet = 4;
  const total = n + quiet * 2;
  const text = seed || "personal-music";
  let h = 2166136261;
  for (let i = 0; i < text.length; i++) { h ^= text.charCodeAt(i); h = Math.imul(h, 16777619); }
  function random() { h ^= h << 13; h ^= h >>> 17; h ^= h << 5; return (h >>> 0) / 4294967296; }
  const grid = [];
  const used = [];
  for (let y = 0; y < n; y++) { grid.push(new Array(n).fill(0)); used.push(new Array(n).fill(false)); }
  function finder(x, y) {
    for (let dy = -1; dy <= 7; dy++) {
      for (let dx = -1; dx <= 7; dx++) {
        const xx = x + dx; const yy = y + dy;
        if (xx < 0 || xx >= n || yy < 0 || yy >= n) continue;
        used[yy][xx] = true;
        let black = false;
        if (dx >= 0 && dx <= 6 && dy >= 0 && dy <= 6) {
          const ring = Math.max(Math.abs(dx - 3), Math.abs(dy - 3));
          black = ring === 3 || ring <= 1;
        }
        grid[yy][xx] = black ? 1 : 0;
      }
    }
  }
  finder(0, 0); finder(n - 7, 0); finder(0, n - 7);
  const ax = n - 9; const ay = n - 9;
  for (let dy = -2; dy <= 2; dy++) {
    for (let dx = -2; dx <= 2; dx++) {
      const ring = Math.max(Math.abs(dx), Math.abs(dy));
      used[ay + dy][ax + dx] = true;
      grid[ay + dy][ax + dx] = (ring === 2 || ring === 0) ? 1 : 0;
    }
  }
  for (let i = 8; i < n - 8; i++) {
    if (!used[6][i]) { grid[6][i] = i % 2 === 0 ? 1 : 0; used[6][i] = true; }
    if (!used[i][6]) { grid[i][6] = i % 2 === 0 ? 1 : 0; used[i][6] = true; }
  }
  for (let y = 0; y < n; y++) {
    for (let x = 0; x < n; x++) {
      if (used[y][x]) continue;
      grid[y][x] = random() > 0.52 ? 1 : 0;
    }
  }
  let modules = "";
  for (let y = 0; y < n; y++) {
    for (let x = 0; x < n; x++) {
      if (grid[y][x]) modules += `<rect x="${x + quiet}" y="${y + quiet}" width="1" height="1"/>`;
    }
  }
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${total} ${total}" shape-rendering="crispEdges" role="img" aria-label="演示配对二维码，仅用于界面示意">
    <rect width="${total}" height="${total}" fill="#ffffff"/>
    <g fill="#101216">${modules}</g>
  </svg>`;
};

/* ---------- 时间与进度界面同步 ---------- */
PM.activateLyrics = function (track, progress) {
  const containers = Array.from(document.querySelectorAll("[data-lyrics]"));
  containers.forEach(function (container) {
    const lines = Array.from(container.querySelectorAll("[data-lyric-time]"));
    let active = -1;
    lines.forEach(function (line, index) {
      if (Number(line.dataset.lyricTime) <= progress + 0.15) active = index;
    });
    if (active < 0) active = 0;
    lines.forEach(function (line, index) {
      line.classList.toggle("is-active", index === active);
      line.classList.toggle("is-past", index < active);
    });
    if (container.dataset.activeLyric !== String(active)) {
      container.dataset.activeLyric = String(active);
      const target = lines[active];
      if (target && container.scrollHeight > container.clientHeight + 4) {
        const reduce = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
        const containerRect = container.getBoundingClientRect();
        const targetRect = target.getBoundingClientRect();
        const delta = (targetRect.top + targetRect.height / 2) - (containerRect.top + containerRect.height / 2);
        container.scrollTo({ top: Math.max(0, container.scrollTop + delta), behavior: reduce ? "auto" : "smooth" });
      }
    }
  });
};
PM.syncProgressDom = function (platform) {
  const player = PM.player(platform);
  const track = PM.currentTrack(platform);
  if (!track) return;
  const duration = track.duration || 1;
  const progress = Math.max(0, Math.min(duration, player.progress));
  const inputs = Array.from(document.querySelectorAll(`[data-range="${platform}-seek"]`));
  inputs.forEach(function (input) {
    if (document.activeElement !== input) input.value = String(Math.floor(progress));
    input.max = String(duration);
    input.style.setProperty("--val", PM.rangePct(progress, 0, duration) + "%");
  });
  Array.from(document.querySelectorAll(`[data-time="${platform}-cur"]`)).forEach(function (node) { node.textContent = PM.formatTime(progress); });
  Array.from(document.querySelectorAll(`[data-time="${platform}-dur"]`)).forEach(function (node) { node.textContent = PM.formatTime(duration); });
  PM.activateLyrics(track, progress);
};
PM.updateVolumeDom = function (platform) {
  const player = PM.player(platform);
  const volume = player.muted ? 0 : player.volume;
  Array.from(document.querySelectorAll(`[data-range="${platform}-volume"]`)).forEach(function (input) {
    if (document.activeElement !== input) input.value = String(Math.round(volume * 100));
    input.style.setProperty("--val", Math.round(volume * 100) + "%");
  });
  Array.from(document.querySelectorAll(`[data-volume-label="${platform}"]`)).forEach(function (node) {
    node.classList.toggle("is-muted", volume === 0);
    node.innerHTML = PM.icon(volume === 0 ? "volume-x" : "volume");
  });
};
})();
