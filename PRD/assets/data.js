/* personal-music 原型演示数据
 * 所有专辑、歌曲、艺人、歌词均为原创虚构，仅用于界面原型演示。
 */
(function () {
  'use strict';

  const lyrics = {
    a1t3: [
      '[00:00.00] 夜色把城市轻轻折叠',
      '[00:16.00] 我在云层之上 数着灯火',
      '[00:32.00] 风从舷窗外经过',
      '[00:48.00] 把没说完的话 带到很远',
      '[01:04.00] 如果明天 依然匆忙',
      '[01:20.00] 就让这首歌 替我导航',
      '[01:36.00] 沿着星光 穿过夜航',
      '[01:52.00] 在落地以前 再听一遍'
    ].join('\n'),
    a5t1: [
      '[00:00.00] 屋檐还在滴水',
      '[00:15.00] 街角的路灯 忽明忽暗',
      '[00:30.00] 我站在雨停之前',
      '[00:46.00] 等一句没说出口的再见',
      '[01:02.00] 伞下的风 绕过指尖',
      '[01:18.00] 你留下的伞 还靠在门边',
      '[01:34.00] 如果雨停之后 你还没有走远',
      '[01:50.00] 就把这条街 再走一遍'
    ].join('\n')
  };

  const albums = [
    {
      id: 'a1', title: '夜间飞行指南', artist: '北纬三十度', year: 2024, genre: '电子', type: '专辑',
      format: 'FLAC 24/96', added: '2026-12-15', art: 'moon', colors: ['#0b1a2f', '#315c8c', '#f0c36a'],
      tracks: [
        { id: 'a1t1', title: '起飞前', duration: 228 },
        { id: 'a1t2', title: '云层之上', duration: 252 },
        { id: 'a1t3', title: '夜间飞行指南', duration: 276, lyrics: lyrics.a1t3 },
        { id: 'a1t4', title: '城市灯火', duration: 238 },
        { id: 'a1t5', title: '落地', duration: 302 }
      ]
    },
    {
      id: 'a2', title: '把风留在车站', artist: '林间电台', year: 2023, genre: '民谣', type: '专辑',
      format: 'FLAC', added: '2026-12-03', art: 'sun', colors: ['#6c3524', '#d78a55', '#ffe2a8'],
      tracks: [
        { id: 'a2t1', title: '站台', duration: 202 },
        { id: 'a2t2', title: '六月的风', duration: 245 },
        { id: 'a2t3', title: '旧票根', duration: 227 },
        { id: 'a2t4', title: '慢车', duration: 271 },
        { id: 'a2t5', title: '把风留在车站', duration: 258 }
      ]
    },
    {
      id: 'a3', title: '潮汐来信', artist: '潮汐研究所', year: 2024, genre: '后摇', type: '专辑',
      format: 'FLAC 24/48', added: '2026-12-12', art: 'waves', colors: ['#08252b', '#1f6b73', '#a6dfd2'],
      tracks: [
        { id: 'a3t1', title: '潮汐来信', duration: 312 },
        { id: 'a3t2', title: '暗流', duration: 288 },
        { id: 'a3t3', title: '远岸', duration: 365 },
        { id: 'a3t4', title: '无线电静默', duration: 262 }
      ]
    },
    {
      id: 'a4', title: 'Blue Hour Sessions', artist: '回声三重奏', year: 2022, genre: '爵士', type: '专辑',
      format: 'FLAC', added: '2026-11-20', art: 'arch', colors: ['#15243c', '#415f7d', '#e3d3b4'],
      tracks: [
        { id: 'a4t1', title: 'Blue Hour', duration: 330 },
        { id: 'a4t2', title: 'Late Set', duration: 296 },
        { id: 'a4t3', title: 'Window Seat', duration: 250 },
        { id: 'a4t4', title: 'After Rain', duration: 302 }
      ]
    },
    {
      id: 'a5', title: '雨停之前', artist: '周野', year: 2023, genre: '华语', type: '专辑',
      format: 'MP3 320', added: '2026-11-12', art: 'rain', colors: ['#233530', '#506e66', '#e2d4b8'],
      tracks: [
        { id: 'a5t1', title: '雨停之前', duration: 242, lyrics: lyrics.a5t1 },
        { id: 'a5t2', title: '屋檐', duration: 216 },
        { id: 'a5t3', title: '潮湿的街', duration: 235 },
        { id: 'a5t4', title: '未寄出的信', duration: 260 }
      ]
    },
    {
      id: 'a6', title: '远山回声', artist: '白露', year: 2025, genre: '民谣', type: '专辑',
      format: 'FLAC 24/96', added: '2026-12-21', art: 'mountain', colors: ['#2c4639', '#7e9a7d', '#e8dcc3'],
      tracks: [
        { id: 'a6t1', title: '远山回声', duration: 280 },
        { id: 'a6t2', title: '雾', duration: 232 },
        { id: 'a6t3', title: '山泉', duration: 213 },
        { id: 'a6t4', title: '归途', duration: 295 }
      ]
    },
    {
      id: 'a7', title: '城市漫游', artist: '慢速快门', year: 2021, genre: 'City Pop', type: '专辑',
      format: 'FLAC', added: '2026-12-10', art: 'grid', colors: ['#42243f', '#b85c86', '#f2c4c7'],
      tracks: [
        { id: 'a7t1', title: '城市漫游', duration: 248 },
        { id: 'a7t2', title: '霓虹', duration: 225, missing: true },
        { id: 'a7t3', title: '海风与电车', duration: 264 },
        { id: 'a7t4', title: '夜班车', duration: 238 }
      ]
    },
    {
      id: 'a8', title: '月台 · 整轨', artist: '群星', year: 2020, genre: '原声', type: '专辑',
      format: 'APE · CUE', added: '2026-10-28', art: 'platform', colors: ['#151515', '#3c3830', '#e0a84e'],
      tracks: [
        { id: 'a8t1', title: '月台（第一乐章）', duration: 312, cue: true },
        { id: 'a8t2', title: '月台（第二乐章）', duration: 363, cue: true },
        { id: 'a8t3', title: '月台（第三乐章）', duration: 287, cue: true },
        { id: 'a8t4', title: '月台（终章）', duration: 338, cue: true }
      ]
    }
  ];

  const localTracks = [
    {
      id: 'l1', title: '城市夜行', artist: '本机录音', album: '本机录音', year: 2026, genre: '随手录',
      duration: 214, format: 'FLAC', local: true, art: 'grid', colors: ['#2c3d5e', '#7d6aa8', '#f1c4a8']
    },
    {
      id: 'l2', title: '海边（手机录音）', artist: '本机录音', album: '本机录音', year: 2026, genre: '随手录',
      duration: 138, format: 'M4A AAC', local: true, art: 'waves', colors: ['#14343b', '#3f7e7f', '#d2efe1']
    },
    {
      id: 'l3', title: '周日早晨（未整理）', artist: '未知艺术家', album: '下载', year: 2026, genre: '未分类',
      duration: 185, format: 'MP3 320', local: true, art: 'sun', colors: ['#5c3a2b', '#bc7c4c', '#f6d8a2']
    }
  ];

  const playlists = [
    { id: 'p1', name: '夜车歌单', description: '给夜路和加班后的耳朵', trackIds: ['a1t3', 'a3t1', 'a7t4', 'a6t2', 'a2t5'] },
    { id: 'p2', name: '周日早晨', description: '慢一点，再慢一点', trackIds: ['a2t1', 'a4t3', 'a6t3', 'a5t2', 'a7t3'] },
    { id: 'p3', name: '整轨收藏', description: 'APE / CUE 与长段落', trackIds: ['a8t1', 'a8t2', 'a3t3', 'a1t5'] }
  ];

  const folders = [
    { path: 'D:\\Music\\华语', albums: 2, tracks: 9, size: '0.45 GB' },
    { path: 'D:\\Music\\Jazz & Soul', albums: 1, tracks: 4, size: '0.31 GB' },
    { path: 'D:\\Music\\原声与配乐', albums: 1, tracks: 4, size: '0.38 GB' },
    { path: 'D:\\Music\\无损整轨', albums: 1, tracks: 4, size: '0.42 GB' },
    { path: 'D:\\Music\\下载', albums: 3, tracks: 13, size: '0.84 GB' }
  ];

  const eqPresets = [
    { id: 'pop', name: '流行', tagline: '人声明亮，节奏有弹性', simple: { low: 2, mid: 1, high: 2 }, bands: [2, 2, 1, 1, 0, 1, 1, 2, 2, 2], loudness: false },
    { id: 'rock', name: '摇滚', tagline: '更有冲击的鼓与吉他', simple: { low: 3, mid: 0, high: 2 }, bands: [3, 2, 1, 0, -1, 0, 1, 2, 3, 3], loudness: false },
    { id: 'classical', name: '古典', tagline: '保持厅堂的层次与空气感', simple: { low: 1, mid: 0, high: 1 }, bands: [1, 1, 0, 0, 0, 0, 1, 1, 2, 2], loudness: false },
    { id: 'jazz', name: '爵士', tagline: '低音松弛，铜管不刺耳', simple: { low: 2, mid: 0, high: 1 }, bands: [2, 1, 1, 0, 0, 0, 1, 1, 1, 2], loudness: false },
    { id: 'electronic', name: '电子', tagline: '两端打开，低频有力', simple: { low: 3, mid: 0, high: 2 }, bands: [3, 3, 2, 1, 0, 0, 1, 2, 3, 3], loudness: false },
    { id: 'vocal', name: '人声', tagline: '中频靠前，听清每个字', simple: { low: -1, mid: 2, high: 1 }, bands: [-1, 0, 1, 2, 2, 2, 1, 0, -1, -1], loudness: false },
    { id: 'bass', name: '低音增强', tagline: '给耳机一点下潜', simple: { low: 4, mid: 0, high: 0 }, bands: [4, 4, 3, 2, 1, 0, 0, 0, 0, 0], loudness: false },
    { id: 'night', name: '夜听', tagline: '压缩动态，低音补偿，不吵', simple: { low: 2, mid: -1, high: -2 }, bands: [2, 2, 1, 0, -1, -1, -2, -2, -2, -2], loudness: true }
  ];

  window.PM_DATA = {
    appName: 'personal-music',
    stats: { albums: 8, tracks: 34, artists: 8, size: '2.4 GB' },
    musicRoot: 'D:\\Music',
    lastScan: '今天 14:32',
    albums: albums,
    localTracks: localTracks,
    playlists: playlists,
    folders: folders,
    eqPresets: eqPresets,
    favorites: ['a1t3', 'a5t1', 'a4t1', 'a6t1', 'a2t5', 'a8t1'],
    recent: ['a1t3', 'a5t1', 'a6t2', 'a3t3', 'a4t3', 'a2t4'],
    defaultPcQueue: ['a1t1', 'a1t2', 'a1t3', 'a1t4', 'a1t5'],
    defaultAppQueue: ['a1t1', 'a1t2', 'a1t3', 'a1t4', 'a1t5']
  };
})();
