// v0.2 验收用例汇总。新增用例文件后在此登记。
import notice from "./notice.mjs";
import pcOutput from "./pc-output.mjs";
import pcAboutUpdate from "./pc-about-update.mjs";
import pcSongs from "./pc-songs.mjs";
import pcPlayMode from "./pc-play-mode.mjs";
import pcNowPlaying from "./pc-now-playing.mjs";
import pcQueuePlaylist from "./pc-queue-playlist.mjs";
import pcPlaylists from "./pc-playlists.mjs";
import pcUploadDir from "./pc-upload-dir.mjs";
import appAboutUpdate from "./app-about-update.mjs";
import appAllTracks from "./app-all-tracks.mjs";
import appTags from "./app-tags.mjs";
import appPlayMode from "./app-play-mode.mjs";
import appQueuePlaylist from "./app-queue-playlist.mjs";
import appPlaylists from "./app-playlists.mjs";
import structural from "./structural.mjs";

export const cases = [
  ...notice,
  ...pcOutput,
  ...pcAboutUpdate,
  ...pcSongs,
  ...pcPlayMode,
  ...pcNowPlaying,
  ...pcQueuePlaylist,
  ...pcPlaylists,
  ...pcUploadDir,
  ...appAboutUpdate,
  ...appAllTracks,
  ...appTags,
  ...appPlayMode,
  ...appQueuePlaylist,
  ...appPlaylists,
  ...structural,
];

const ids = new Set();
for (const item of cases) {
  if (!item.id) throw new Error("用例缺少 id：" + item.title);
  if (ids.has(item.id)) throw new Error("用例 id 重复：" + item.id);
  ids.add(item.id);
}

export function requirementSummary() {
  const summary = {};
  for (const item of cases) {
    for (const req of item.requirements || []) {
      if (!summary[req]) summary[req] = { total: 0, pending: 0 };
      summary[req].total += 1;
      if (item.skip) summary[req].pending += 1;
    }
  }
  return summary;
}

export default cases;
