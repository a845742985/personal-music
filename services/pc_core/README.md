# pc_core

personal-music 的 PC 端服务（Dart + shelf + drift）。当前包含：**S0-06 服务端探针**（手动 PIN 配对、Bearer token、带 Range 的字节流）、**S1-01 曲库存储/手动扫描/稳定 track ID**、**S1-02 曲库查询/排序/键集分页/定位/手动排序/专辑/路径查找**、**S1-03 离线播放状态持久化**（单行 `playback_state`），**S1-05 歌单持久层**（`playlists` / `playlist_items`，版本冲突与创建请求去重），**S1-06 PC 本地收藏**（`favorite_tracks`）与“曲目所属歌单”查询，以及 **S2-04 封面分级缓存/清理、最近播放（`recent_plays`）与 3000 首性能基线**、**PC9-C 上传状态机/HTTP 五端点/恢复清理**、**WB-A 标签写回服务（平台接口/状态机/恢复/封面暂存）**（见文末 PC9-C 与 WB-A 章；本包在 PC9-A 后为 drift/SQLite schema v7，见 PC9-A 章；此前各章记录的 v6 为当时状态）；**不含 UI、Android 客户端或音频解码**；队列/四模式/重启恢复的播放器实现在 `packages/pm_domain` 与 `apps/pc`（本包只提供 schema v6 的曲库/播放状态/歌单/本地收藏/最近播放持久化 API 与封面缓存，不含歌单 HTTP 路由、If-Match/412 映射、收藏/最近 UI、“添加到歌单”选择器或封面 HTTP 路由）。

> 状态：S0-06 服务端探针与 S1-01 的 Dart 曲库模块已实现并通过本机测试。lead 已在本目录之外接入 `apps/pc`（FRB 元数据、SQLite/LibraryPage、120 文件派生测试库）并判定 **S1-01 功能通过（带素材/身份限制）**，详见 [PC 曲库 S1-01 验证](../../docs/evidence/2026-12-25-pc-library-s1-01.md)。**不代表 S0-06、真实个人曲库 100+ 首使用或 S0/S1 全部验收通过**；Android 真机播放、局域网/防火墙仍未验证，真实用户曲库与其余 S1 功能未完成。S1-02 的 Dart 侧 schema v2 与查询/排序/键集分页/定位/手动排序/专辑/路径查找已实现并通过本机测试（36 项新测试，当前共 153 tests，见下方 S1-02 章节）。lead 已在 `apps/pc` 接入 HomeShell/AllSongsPage/LibraryHomeView、排序偏好与真实单曲播放，并完成 5 项新 Windows 集成测试（整套 11 项通过）与 120 文件真实录音派生库查询验证，判定 **S1-02 功能通过（带范围限制）**，详见 [PC 所有歌曲 S1-02 验证](../../docs/evidence/2026-12-25-pc-all-songs-s1-02.md)。不代表真实用户曲库日常使用（S1-07）或 S1 全部通过；本轮 UI/FRB 集成后的验证状态以该证据为准。S1-03 的 schema v3/`playback_state` 已在 `apps/pc` 的 `PlaybackController` 中接入（队列/当前/进度/模式/音量持久化、暂停态重启恢复），lead 判定 **S1-03 功能通过（带范围限制）**，详见 [PC 播放队列 S1-03 验证](../../docs/evidence/2026-12-25-pc-playback-s1-03.md)。本包只负责持久化 API；队列/四模式/UI 的测试与范围限制以该证据为准。S1-05 的 Dart 侧歌单持久层已实现并通过本机测试（新增 28 项：26 个歌单行为测试 + 1 个 schema + 1 个迁移；当前共 196 tests，见下方 S1-05 章节）。本包不包含歌单 HTTP 路由/412 映射与 UI 接入；歌单功能的端到端验收与范围限制以 lead 后续的集成与证据为准，不能由本包测试推断 S1-05 已验收。lead 随后已在 `apps/pc` 接入 UI 并判定 **S1-05 功能通过（带范围限制）**，详见 [PC 歌单 S1-05 验证](../../docs/evidence/2026-12-25-pc-playlists-s1-05.md)。S1-06 的 Dart 侧 PC 本地收藏（`favorite_tracks`）与 `playlistIdsContainingTrack` 已实现并通过本机测试（新增 13 项：`favorites_test.dart` 11 + schema 1 + 迁移 1；当时共 **209 tests**，见下方 S1-06 章节）；本包不包含收藏 UI（心形按钮/收藏页）或“添加到歌单”选择器，S1-06 的端到端验收以 lead 后续的集成与证据为准，不能由本包测试推断 S1-06 已验收。lead 随后已在 `apps/pc` 接入 收藏控制器/心形（Now Playing、PlayerBar、AllSongs、Playlist 行同步）、正在播放页与“添加到歌单”弹层，并判定 **S1-06 功能通过（带范围限制）**，详见 [PC 播放页心形与＋号 S1-06 验证](../../docs/evidence/2026-12-25-pc-now-playing-s1-06.md)；本包测试仍不推断 UI/端到端已验收。**S2-04（本包部分）** 已实现封面 128/256/512 分级缓存与未引用清理、schema v6 最近播放 Store API、3000 首性能基线与证据 JSON（见下方 S2-04 章节；QA 修订后当前共 **228 tests**）；本包不包含 `apps/pc` 的收藏/最近页与封面 UI 接入，不单独声称 S2-04 或 S2 验收通过。（PC9-A 后当前为 schema v7、共 **275 tests**，见文末 PC9-A 章。**PC9-C 后当前共 359 tests**（新增 UploadService/HTTP/恢复清理 84 项，`apiVersion` ... (line truncated to 2000 chars)

> **WB-D（2026-12-28）**：新增标签编辑 HTTP 三端点（`GET/PATCH /api/tracks/<trackId>/edit`、`POST /api/covers/stage`）、`PcCoreServer.tagWriteService` 可选注入与 `start()` 启动恢复、`capabilities.tagEdit`、pm_contract 标签编辑契约/错误码/DTO。当前共 **492 tests**（WB-A 465 + WB-D 27；未改既有测试）；pm_contract **25 tests**。详见文末 WB-D 章与 [WB-D 证据](../../docs/evidence/2026-12-28-wb-d-http.md)。

## 运行

要求：Dart SDK（本机实测 3.14.4，Windows x64），无需 Flutter、Rust、数据库或真实音频。从仓库根目录：

```powershell
# 可选：使用 D 盘依赖缓存
$env:PUB_CACHE = 'D:\toolchains\cache\pub'

Set-Location services/pc_core
dart pub get
dart run bin/pc_core_server.dart --media <音频目录或单个文件> --pin <PIN>
```

默认只监听 `127.0.0.1:8765`。显式允许局域网客户端（**未在真实局域网/防火墙环境验证**）：

```powershell
dart run bin/pc_core_server.dart --host 0.0.0.0 --port 8765 --media E:\fixtures\audio --pin 742913
```

查看全部参数：`dart run bin/pc_core_server.dart --help`。`--media` 请指向复制/合成的测试音频，不要指向真实曲库；示例 PIN `742913` 仅用于测试，不要复用真实密码。

### 参数

| 参数 | 默认值 | 说明 |
| --- | --- | --- |
| `--host` | `127.0.0.1` | 绑定地址；回环安全默认。只有显式传 `0.0.0.0` 才对 LAN 网卡监听 |
| `--port` | `8765` | TCP 端口（0 表示临时端口，实际端口见启动日志） |
| `--media` | 必填 | 音频文件目录，或单个音频文件 |
| `--pin` | 必填 | 配对 PIN，1–128 字符；不写入日志/响应/帮助 |
| `--pin-ttl-seconds` | `300` | PIN 从服务启动起算的有效秒数，必须大于 0 |
| `--max-pin-attempts` | `5` | 连续错误多少次后锁定，至少 1 |
| `--lock-seconds` | `60` | 锁定持续秒数，至少 1 |

`--pin` 通过本机命令行参数传入是 S0 探针的简化做法：本服务不打印/回显它，但本机进程列表可以看到参数。未实现交互式或安全通道输入。

## 行为契约

所有响应均为 HTTP/1.1 JSON 或音频字节流。JSON 响应带 `Content-Type: application/json; charset=utf-8`。未预期的服务端异常统一返回 500 `INTERNAL_ERROR`，响应体不包含异常文本、栈或路径。

### `GET /api/info`

无需鉴权，只含非敏感能力信息，不含 PIN、token、设备名、文件名、媒体路径或主机名：

```json
{
  "service": "personal-music-pc-core",
  "version": "0.0.1-s0.6",
  "apiVersion": "s2-05",
  "capabilities": {"pairing": true, "bearerAuth": true, "byteRanges": true, "etag": true, "upload": false, "tagEdit": false},
  "trackCount": 2
}
```

`trackCount` 为启动时媒体快照中可流式访问的曲目数。`apiVersion` 在 PC9-C 按 S2-05 冻结口径从 `s0-06` 升为 `s2-05`；`capabilities.upload` 仅当 `PcCoreServer` 注入了 `UploadService` 时为 `true`（CLI 探针不注入），`capabilities.tagEdit` 仅当注入了 `TagWriteService` 时为 `true`（WB-D；CLI 探针不注入，仍为 `false`）；旧客户端忽略未知键、新客户端对缺失键按 `false`。

### `POST /api/pair`

请求体（JSON，最多 4096 字节）：

```json
{"pin": "742913", "deviceName": "Pixel 8"}
```

- `pin`：非空字符串，≤128 字符，不 trim，精确比较。
- `deviceName`：必须为字符串，去首尾空白后非空且 ≤128 字符；只保存在内存的设备记录中，不记录到日志。
- 成功：`201`，响应体形如 `{"token":"<43 字符无填充 base64url>","tokenType":"Bearer"}`。token 为 32 字节密码学安全随机数（`Random.secure()`）。
- 服务端只保存 token 的 SHA-256 摘要（作为内存映射的键），不保存原文；认证时对提交的 token 计算 SHA-256 后查找。PIN 也只以 SHA-256 摘要参与常量时间比较。
- 请求体不是合法 JSON、字段缺失/类型错误/空白/超长：`400 INVALID_REQUEST`，**不消耗 PIN，也不计入错误次数**。超过 4096 字节：`413 PAYLOAD_TOO_LARGE`（会读完并丢弃剩余请求体，使 413 响应可正常送达；不保留内容）。

PIN 与锁定规则（状态全部在内存中、单 isolate 同步更新）：

- **一次性**：成功后 PIN 立即作废；后续尝试返回 `401 PIN_ALREADY_USED`。两个并发请求同时使用同一 PIN 时只有一个能得到 201。
- **有效期**：从服务启动起算，默认 300 秒；到达过期时刻（`now >= 启动时刻 + TTL`）后返回 `401 PIN_EXPIRED`，不再受理。过期不消耗错误次数。
- **错误计数**：连续错误第 1–4 次返回 `401 PIN_INVALID`，不消耗 PIN；第 5 次（触发锁定的那一次）返回 `429 PIN_LOCKED` 并带 `Retry-After: 60`。
- **锁定**：锁定期间（默认 60 秒）包括正确 PIN 在内的所有配对请求都返回 `429 PIN_LOCKED`，并带剩余秒数（向上取整，至少 1）的 `Retry-After`。达到锁定结束时刻后锁定解除，错误计数清零；若 PIN 尚未过期且未被使用，正确 PIN 可以成功。
- 配错 PIN 不会撤销已签发的 token。已签发 token 在进程存活期间一直有效，无逐 token 过期或撤销接口；重启后内存中的 PIN 与 token 全部丢失。

错误码与 HTTP 状态：

| 场景 | HTTP | `error.code` |
| --- | --- | --- |
| 配对请求格式/字段无效 | 400 | `INVALID_REQUEST` |
| 配对请求体超过 4096 字节 | 413 | `PAYLOAD_TOO_LARGE` |
| PIN 错误 | 401 | `PIN_INVALID` |
| PIN 已过期 | 401 | `PIN_EXPIRED` |
| PIN 已被使用 | 401 | `PIN_ALREADY_USED` |
| PIN 已锁定（含触发锁定的第 5 次错误） | 429 | `PIN_LOCKED` |

### `GET /api/stream/<trackId>`

- 必须带 `Authorization: Bearer <token>`。Bearer 方案名大小写不敏感；token 必须是 43 个无填充 base64url 字符且为已签发值。缺失、格式错误、未知 token 一律 `401 UNAUTHORIZED`，并带 `WWW-Authenticate: Bearer`；鉴权先于曲目查找和 Range 校验。401 与 403 不做区分。
- **trackId 就是媒体文件名本身**（basename，不含目录）。本探针没有曲库列表接口，`/api/info` 也不列出曲目；调用方需知道文件名。含空格、中文、#、? 等字符的文件名要做 URL 百分号编码（契约包 `ApiPaths.stream(trackId)` 已处理）。
- 目录模式只收录**顶层**普通文件，扩展名限定 `.mp3`、`.flac`、`.wav`、`.ogg`、`.oga`、`.opus`、`.m4a`、`.aac`；其他文件、子目录和符号链接都忽略。单文件模式接受任意普通文件，Content-Type 未知时用 `application/octet-stream`。文件名不匹配（包括 `..`、斜杠、子目录路径）一律 `404 TRACK_NOT_FOUND`，不会拼接到文件系统路径上。
- 媒体元数据在启动时做快照（大小、修改时间、ETag）。运行中新增文件不进入快照；被删除/不再可打开的文件返回 `404 TRACK_NOT_FOUND`（固定文案，不泄漏路径）；同名文件被替换不会被检测，仍可能按旧快照的 ETag/大小返回新内容，需重启服务刷新元数据。
- 无 `Range`：`200`，完整文件，带 `Content-Type`、`Content-Length`、`Accept-Ranges: bytes`、`ETag`。空文件返回 200 且 `Content-Length: 0`。
- 有 `Range`：只支持 `bytes` 单位的**单个**范围。
  - 闭区间 `bytes=0-9`、开区间 `bytes=10-`、后缀 `bytes=-8`。
  - 结束位置超出文件末尾时截断到最后一字节；后缀长度大于等于文件大小时返回整个文件。
  - 合法且可满足：`206 Partial Content`，带 `Content-Range: bytes <start>-<end>/<size>`、该片的 `Content-Length`、`Accept-Ranges: bytes`、`Content-Type`、`ETag`；正文严格为对应的原始字节片段。
  - 无效/不可满足（起点越界、start > end、语法错误、`-0`、单位不是 `bytes`、多个范围、数字溢出等）：`416 RANGE_NOT_SATISFIABLE`，JSON 错误信封，带 `Content-Range: bytes */<size>` 与 `Accept-Ranges: bytes`。416 不撤销 token。
- ETag 为启动时基于修改时间（微秒）和大小生成的强校验值，形如 `"<mtimeHex>-<sizeHex>"`，同一文件重复请求保持稳定。
- 未实现：`If-Range`、`If-None-Match`/`If-Modified-Since` 等条件请求、多段/multipart Range、`bytes` 以外的单位、转码。
- HEAD 由 shelf_router 对 GET 的自动映射支持：鉴权、Range 校验与文件可读性检查同 GET；HEAD 打开文件确认可读后**立即关闭句柄**，只返回状态与头（`Content-Length`、`Content-Range`、`ETag` 等），不构造响应体。这样避免 shelf_router 丢弃未被监听的响应流、导致 `RandomAccessFile` 从未进入 `finally` 而泄漏/锁文件。HEAD 的错误响应无正文（HTTP HEAD 语义）；已由 100 次连续 HEAD 后文件可删除、以及 206 headers-only + `Content-Range`/`Content-Length` 测试覆盖。

### 统一错误信封与路由

错误响应体固定为：

```json
{"error": {"code": "PIN_INVALID", "message": "The PIN is incorrect."}}
```

| `error.code` | HTTP | 说明 |
| --- | --- | --- |
| `INVALID_REQUEST` | 400 | 配对 JSON/字段无效 |
| `PAYLOAD_TOO_LARGE` | 413 | 配对请求体超过 4096 字节 |
| `UNAUTHORIZED` | 401 | Bearer 缺失、格式错误或 token 未知 |
| `PIN_INVALID` / `PIN_EXPIRED` / `PIN_ALREADY_USED` | 401 | 见配对规则 |
| `PIN_LOCKED` | 429 | 带 `Retry-After` |
| `NOT_FOUND` | 404 | 未知路径 |
| `TRACK_NOT_FOUND` | 404 | 曲目不存在，或启动后文件已被删除/不可打开（不返回路径） |
| `METHOD_NOT_ALLOWED` | 405 | 已知路径但方法不对，带 `Allow` |
| `RANGE_NOT_SATISFIABLE` | 416 | 无效/不可满足的 Range，带 `Content-Range: bytes */<size>` |
| `INTERNAL_ERROR` | 500 | 未预期异常，固定通用文案 |

未知路径和错误方法也返回同样的 JSON 信封。响应不回显原始路径、查询串、提交的 PIN/token 或异常信息。

### 日志脱敏

默认日志写到 stdout；测试通过注入日志 sink 捕获并断言格式与泄漏。

- 启动行仅含绑定地址、实际端口和曲目数：`pc_core listening on http://127.0.0.1:<port> (tracks: <n>)`。
- 每个请求只记录一行：`<METHOD> <路径模板> <HTTP 状态码> <耗时>ms`，例如 `GET /api/stream/<trackId> 206 3ms`。
- S0 探针路径模板只可能是 `/api/info`、`/api/pair`、`/api/stream/<trackId>`、`<unmatched>`；注入上传服务后额外出现 `/api/upload/init`、`/api/upload/<taskId>/chunk`、`/api/upload/<taskId>/status`、`/api/upload/<taskId>/complete`、`/api/upload/<taskId>/abort`；注入标签写回服务（WB-D）后额外出现 `/api/tracks/<trackId>/edit`、`/api/covers/stage`（不含真实 trackId/stageId、字段值、文件名、查询值）。
- 不记录 PIN、token、Authorization 头、deviceName、查询串、原始未知路径、trackId 的真实值/文件名、媒体目录或完整文件路径、请求头、响应体、异常文本或栈。
- 测试用错误 PIN、成功配对、Range 206、401、416、404、405 和带秘密查询串的请求验证：所有日志行严格为四段格式，且不含 PIN、token、Bearer/Authorization、设备名、临时目录路径、文件名和查询秘密。

## 测试与验证

```powershell
$env:PUB_CACHE = 'D:\toolchains\cache\pub'   # 可选
Set-Location services/pc_core
dart pub get
dart analyze
dart test -r expanded
```

2026-12-25 在 Windows x64 + Dart 3.14.4 上实测：

- `dart analyze`：0 issue。
- `dart test`：92 个测试全部通过（测试通过真实 `HttpClient` 请求绑定 `127.0.0.1` 的临时端口服务；媒体为临时目录中的合成字节文件，不是真实音频；TTL/锁定用注入时钟，无需 sleep）。新增 `missing_file_http_test.dart` 覆盖“启动后删除文件 → JSON 404、无路径/异常泄漏”，`head_http_test.dart` 覆盖 HEAD 关闭句柄/无文件锁、206 headers-only、401/416。
- 契约包 `packages/pm_contract` 另有 14 个测试全部通过、analyze 0 issue。
- CLI 子进程冒烟（`dart run bin/pc_core_server.dart --media <临时目录> --pin 742913 --port 0`）：启动行打印实际端口；`/api/info` 200、配对 201（43 字符 token）、带 token 的 `Range: bytes=0-15` 返回 206 且 16 字节与夹具逐字节一致（`Content-Range: bytes 0-15/256`）；无 token 请求 401；服务日志只有启动行与 4 条请求行，不含 PIN/token/Bearer/媒体路径/文件名，stderr 为空。该冒烟仅在本机回环接口执行。

测试文件与覆盖：

| 文件 | 覆盖 |
| --- | --- |
| `test/info_pair_http_test.dart` | 真实 HTTP：info 非敏感字段；配对 201、错误 PIN、一次性 PIN 与并发；5 次错误锁定/`Retry-After`/60 秒后解锁；计数清零；300 秒 TTL 边界；非法请求体不消耗 PIN；413；自定义参数 |
| `test/stream_http_test.dart` | 真实 HTTP：无/错/畸形 token 401；鉴权优先；完整 200；闭/开/后缀 Range 的 206 与逐字节精确比较；超尾截断；无效 Range 416；未知曲目 404；子目录/`..` 拒绝；URL 编码中文/空格文件名；空文件；单文件模式；未知路由 404；错误方法 405 与 `Allow` |
| `test/missing_file_http_test.dart` | 启动后删除已收录文件：带 token 的 GET/Range 返回 JSON 404，响应与日志不含临时目录、文件名、异常类/栈 |
| `test/head_http_test.dart` | 100 次连续 HEAD 后文件仍可删除（Windows 无残留句柄/锁）；HEAD Range 返回 206 headers-only 与正确 `Content-Range`/`Content-Length`；无 token 401、越界 Range 416、删除后 404；HEAD 错误无正文 |
| `test/logging_http_test.dart` | 日志行严格四段；启动/请求日志不含 PIN、token、Authorization、设备名、文件名、媒体路径、查询秘密；错误响应不含路径/栈 |
| `test/pairing_service_test.dart` | TokenStore 只存 SHA-256、32 字节 token 形状/唯一性；PIN 一次性、TTL 边界、错误计数、锁定/`Retry-After`/解锁、并发状态机 |
| `test/range_parser_test.dart` | 闭/开/后缀/截断/单字节/空文件/负大小；各类非法 Range |
| `test/config_test.dart` | 默认值与覆盖、帮助文本、必填项、整数/范围校验、PIN 不回显、`toString` 脱敏 |
| `test/support/harness.dart` | 临时合成字节、127.0.0.1:0 随机端口、假时钟、真实 HTTP 客户端辅助 |

## 未验证 / 未实现

- **S0-06 端到端未验收**：没有 Android/Media3 客户端（不在本任务范围），未在 Android 真机或第二台设备上经局域网配对/播放/seek/暂停/续播，未验证 ExoPlayer 对本服务 Range/ETag/Content-Type 的兼容性；不能据此声称“手机经局域网播放 PC 音频”通过。
- **未做局域网与防火墙实测**：只在本机 `127.0.0.1` 上验证；`--host 0.0.0.0` 仅通过参数解析测试与实现代码支持，未验证另一设备可达性，未触发/验证 Windows 防火墙首次放行，未添加任何防火墙规则。
- **非真实音频**：测试全部使用合成字节，不证明 MP3/FLAC/WAV 等实际解码或播放器兼容；Content-Type 仅按扩展名映射。
- **安全边界**：LAN 明文 HTTP + Bearer，无 TLS；只适用于受信局域网。`--pin` 通过命令行传入，本机进程列表可见；PIN/锁定状态仅在内存，重启后重新开始。服务没有通用速率限制/审计日志，只有配对错误锁定。
- **配对/设备管理缺口**：token 无过期、无单独撤销接口、无设备列表/解除配对/持久化；重启后全部失效。重复配对同一设备会得到多个有效 token（在各自进程生命周期内）。
- **未实现的端点/能力**：曲库、专辑、搜索、歌单、封面、SSE、mDNS、QR 码、CORS、转码、多段 Range、条件请求等均不在本探针内；上传五端点（PC9-C）与标签编辑三端点（WB-D）分别通过注入 `UploadService` / `TagWriteService` 挂载到 `PcCoreServer`，S0 CLI 探针不注入，故对应能力位为 `false`、路由 404。
- **未验证/已知限制（S0 探针可接受，V1 前处理）**：大文件、高并发、慢客户端、客户端中途断开、运行中同名替换媒体文件（需重启）、Windows 非本机网卡/防火墙；未做内存与背压压测。`_readJsonBody` 对超限请求体只丢弃不设总上限/读取超时；`close()` 默认非 force，流式连接可能拖慢退出；单一内存 PIN 的全局 60s 锁定可被未认证请求用于 DoS；多段/非 `bytes` Range 统一按本探针契约返回 416（不是完整 RFC 行为）。
- **独立 QA 复核（2026-12-25）**：首轮发现“启动后删除文件时响应流异步异常把完整路径/栈写到 stderr”的 P1，已改为先打开 `RandomAccessFile` 再发响应、流内异常只结束流并始终关闭句柄，新增 1 个 HTTP 测试并用真实 CLI 删除文件复核 JSON 404 + stderr 0 字节。聚焦复评确认 3 个 P1 关闭、无新 P0/P1，并发现 HEAD 残留文件句柄的 P2；已修复并新增 `head_http_test.dart`（3 个用例，总计 92）。其余 P2 仍记录为 S0 探针限制，V1 前处理。

## 依赖

运行时依赖（解析版本见 `pubspec.lock`）：`drift` 2.31.0、`sqlite3` 2.9.4、`path` 1.9.1、`pinyin` 3.3.0、`unorm_dart` 0.3.4、`shelf` 1.4.3、`shelf_router` 1.1.5、`crypto` 3.0.8、`args` 2.7.0、`image` 4.15.1（MIT，纯 Dart；S2-04 新增）、`pm_contract`（`path: ../../packages/pm_contract`）。`image` 的传递依赖：`archive` 4.8.3（MIT，打包/压缩格式支持，本次新增）、`posix` 6.5.4（MIT，本次新增）、`ffi` 2.2.0（BSD-3-Clause，Dart 项目作者；已在既有锁文件中，由 posix 等使用，本次未升级）；均为宽松许可，无 GPL/AGPL 依赖。开发依赖：`build_runner` 2.15.1、`drift_dev` 2.31.0、`test` 1.30.0、`lints` 6.1.0。`test` 锁在 1.30.0 是为了配合 drift_dev 2.31 / analyzer <11（原 1.34.0 依赖 analyzer 13+）；不依赖 Flutter、Rust 或真实音频。SQLite 运行库、pinyin/unorm 依赖与代码生成说明见后文 S1-01/S1-02 章节。

## 代码结构

```text
services/pc_core/
  bin/pc_core_server.dart       CLI 入口（--help、退出码、SIGINT 关闭）
  tool/performance_3000.dart    S2-04 3000 首性能基线（独立命令，不在 dart test 内）
  lib/pc_core.dart              库导出
  lib/src/config.dart           ServiceConfig、参数解析/校验、脱敏 toString
  lib/src/pairing.dart          TokenStore（仅 SHA-256 摘要）+ PIN 状态机
  lib/src/media.dart            启动时媒体快照、扩展名/Content-Type、非泄露错误
  lib/src/range.dart            单一 bytes Range 解析
  lib/src/server.dart           shelf_router 路由、JSON envelope、Range 流、脱敏日志；WB-D 标签编辑三端点/快照与封面暂存 JSON/错误映射/If-Match 与幂等头解析
  lib/src/upload/               UploadPlatform 合同、目录校验/默认目录、任务存储封装、UploadService（状态机/去重/改名/入库/恢复清理）
  lib/src/tags/                 WB-A TagWritePlatform 合同、TagWriteService（状态机/恢复/封面暂存）、模型/错误码/存储会话（HTTP 层在 server.dart）
  lib/src/library/               drift AppDatabase、LibraryStore、模型（含歌单）、封面缓存、ID、排序键
  lib/src/library/sort_keys.dart   S1-02：NFC/全半角/大小写/拼音/自然数字/搜索键归一化
  lib/src/library/app_database.g.dart   drift 生成物（勿手改）
  test/                         package:test 单元与真实 HTTP 测试
  test/library/                 S1-01/S1-02/S1-03/S1-05/S1-06/S2-04 行为测试（扫描/身份/封面及变体/DB/查询排序分页/定位专辑/手动排序/迁移/路径/播放状态/歌单/收藏/最近播放）
  test/upload/                  PC9-A 目录/设置/任务存储/入库/扫描排除 + PC9-C UploadService/HTTP 五端点/恢复清理测试
  test/tags/                    WB-A 标签写回服务 106 项 + WB-D 标签编辑 HTTP 27 项（真实临时库/文件 + 假平台 + 真实 HTTP 客户端）
  test/support/harness.dart     临时夹具与 HTTP 测试辅助
  test/support/sqlite_test_setup.dart  Windows SQLite DLL override 测试辅助
```

## S1-01 曲库存储与扫描（drift / SQLite）

> 状态：Dart 侧曲库存储、手动扫描编排与稳定 track_id 已实现并通过本机测试（25 项新测试 + 92 项 S0 回归）。lead 已在 `apps/pc` 完成 FRB 真实标签/封面读取、UI 集成与 120 文件真实录音派生库验证，并判定 S1-01 功能通过（带素材/身份限制），见 [PC 曲库 S1-01 验证](../../docs/evidence/2026-12-25-pc-library-s1-01.md)。本模块单测仍只使用合成字节与假 metadata reader；真实个人曲库 100+ 首、用户日常使用与其余 S1 功能未验证。

### 依赖与原生 SQLite

- 新增运行时依赖：`drift` 2.31.0、`sqlite3` 2.9.4、`path` 1.9.1；开发依赖：`drift_dev` 2.31.0、`build_runner` 2.15.1。`test` 锁在 1.30.0（drift_dev 2.31 要求 analyzer <11；1.34 需要 analyzer 13+）。这是为了沿用 sqlite3 2.x 的 `open.overrideFor` 路径而选的稳定组合，不是最新 drift。
- 运行时需要 SQLite 动态库。测试辅助 `test/support/sqlite_test_setup.dart` 在打开任何 DB 前调用 `open.overrideFor(OperatingSystem.windows, () => DynamicLibrary.open(...))`，解析顺序：`PM_SQLITE3_DLL` 环境变量 → `D:\toolchains\cache\sqlite3\sqlite3.dll`（本机由 lead 放置的官方 SQLite 3.55.0 DLL）→ `C:\Windows\System32\sqlite3.dll` → 回退 package:sqlite3 默认（Windows 上通常为 winsqlite3.dll）。
- **应用层（apps/pc）在调用 LibraryStore 前必须自行保证 SQLite 库可用**（调用 `open.overrideFor` 或提供同等的原生库加载）；本包不依赖 Flutter，也不会自动加载 DLL。测试只通过上面的 helper 做这件事。
- 本机拉包使用镜像 `PUB_HOSTED_URL=https://pub.flutter-io.cn`（pub.dev 直连约 30KB/s，drift 归档约 15–17MB）；`pubspec.lock` 的 URL 已归一为 `https://pub.dev` 且 D 缓存已填充，正常 `dart pub get --offline` 可复现。若在其他机器首次解析过慢，可临时使用镜像或等待 pub.dev 下载。

### 数据模型 / schema v1

- 位置：`lib/src/library/app_database.dart`（drift 表与 `AppDatabase`）+ 生成物 `app_database.g.dart`；S1-01 基线为 `schemaVersion = 1`，S1-02 升级为 `schemaVersion = 2`（新增列/表/索引与 v1→v2 迁移，见下方 S1-02 章节），S1-03 升级为 `schemaVersion = 3`（新增 `playback_state` 与 v2→v3 迁移，见下方 S1-03 章节）。`onCreate` 建表，`beforeOpen` 执行 `PRAGMA foreign_keys = ON`；后续变更 schema 必须新增 migration，不要改已发布版本列定义。
- `library_roots`：`id`（UUID PK）、`path`（规范化绝对目录）、`created_at`、`last_scan_at` nullable。
- `tracks`：`id`（UUID PK）、`root_id` FK→`library_roots(id)`、`relative_path`（`/` 分隔）、`file_name`、`file_size`、`file_mtime_ns`、`title`（非空，回退文件名 stem）、`artist`、`album`、`album_artist`、`genre`、`year`、`track_number`、`disc_number`、`duration_ms`、`sample_rate`、`channels`、`bit_depth`、`cover_rel_path`、`cover_mime`、`cover_sha256`、`is_missing`、`missing_at`、`added_at`、`updated_at`、`last_seen_at`；`UNIQUE(root_id, relative_path)`。
- `scan_runs`：`id`、`root_id` FK、`started_at`、`finished_at`、`added`、`updated`、`unchanged`、`missing`、`errors`、`error_text` nullable（最多 4000 字符）。
- 外键用表 `customConstraints` 的原始 SQL 声明：drift_dev 2.31 + analyzer 10.2 对 `.references(LibraryRoots, #id)` 会报 “This parameter should be a simple class name” 并丢弃 FK，因此改用 `FOREIGN KEY (root_id) REFERENCES library_roots(id)`；测试用 `PRAGMA foreign_key_list` 与“插入无主 scan_run 被拒绝”验证 FK 确实存在并生效。
- 时间戳以 UTC、秒精度写入（drift 默认 dateTime 存储为秒）；`file_mtime_ns` 为 dart:io 微秒 × 1000（字段名保留 ns，实际精度受 dart:io 限制）。

### 代码生成

```powershell
$env:PUB_CACHE = 'D:\toolchains\cache\pub'
Set-Location services\pc_core
dart run build_runner build --delete-conflicting-outputs --force-jit
```

- 本仓库位于含中文的 E: 路径：build_runner 2.15.1 的 AOT builder 编译在本机报 `Unable to write file: ...\.dart_tool\build\entrypoint\build.dart.aot`（普通命令与经 ASCII junction 路径均失败，而在 ASCII 临时路径的独立 scratch 工程可成功），因此本机使用 `--force-jit` 完成生成；生成物 `lib/src/library/app_database.g.dart` 已落盘。`--delete-conflicting-outputs` 在该 build_runner 版本已移除并打印 warning（被忽略），命令仍可执行。
- drift_dev 2.31 / analyzer 10.2 会打印 “SDK language version 3.14.0 is newer than analyzer language version 3.12.0” 的 warning；生成与运行均成功。后续升级工具链时须同步升级 drift/sqlite3 并重跑代码生成与迁移测试。
- 修改表定义后重跑生成并检查 `app_database.g.dart`；不要手改生成物。

### 公共 API（从 package:pc_core/pc_core.dart 导出）

```dart
typedef AudioMetadataReader = Future<AudioMetadata> Function(
  String absolutePath, {
  required bool includeCover,
});

class AudioMetadata {
  const AudioMetadata({
    this.title, this.artist, this.album, this.albumArtist, this.genre,
    this.year, this.trackNumber, this.discNumber, this.durationMs,
    this.sampleRate, this.channels, this.bitDepth,
    this.coverBytes, this.coverMime,
  });
  final String? title; final String? artist; /* ... */ final Uint8List? coverBytes;
}

class LibraryStore {
  static Future<LibraryStore> open({
    required String databasePath,
    required String coverCacheDir,
  });
  static Future<LibraryStore> openInMemory({required String coverCacheDir});
  Future<void> close();
  Future<LibraryRoot> addRoot(String path);              // 不自动扫描
  Future<List<LibraryRoot>> listRoots();                  // 按 path 排序
  Future<ScanSummary> rescanRoot(String rootId, AudioMetadataReader reader);
  Future<List<ScanSummary>> rescanAll(AudioMetadataReader reader);
  Future<List<LibraryTrack>> listTracks();                // 含 isMissing；按 rootId, relativePath
  Future<LibraryTrack?> getTrack(String trackId);
  Future<List<ScanSummary>> listScanRuns();               // 最新在前
  String get coverCacheDir;
  String? coverFilePath(LibraryTrack track, {int? size});
  String? albumCoverFilePath(AlbumSummary album, {int? size});
}
```

> 上表是 S1-01 时的 API；S2-04 追加 `pruneUnreferencedCovers()`、`recordRecentPlay`、`listRecentTrackIds`、`listRecentTracks`、`clearRecentPlays` 与 `albumCoverFilePath`，详见下方 S2-04 章节。

- 模型：`LibraryRoot{id,path,createdAt,lastScanAt?}`；`ScanSummary{id,rootId,startedAt,finishedAt,added,updated,unchanged,missing,errors,errorText?}`；`LibraryTrack` 字段与 `tracks` 列一一对应（camelCase）。错误统一 `LibraryException(message, {LibraryErrorCode code})`，code：`invalidRootPath / duplicateRoot / nestedRoot / rootNotFound / rootUnavailable / scanFailed`。
- 扫描器会为新增/变更文件调用 `metadataReader(absolutePath, includeCover: true)`；未变文件不调用。应用层只需提供 metadata reader，不要在其中写库或写封面缓存。

### 扫描与身份规则（实现行为）

- `addRoot`：只接受已存在目录；路径 `normalize(absolute(...))` 后保存；不扫描，无 timer/watcher。Windows 上重复/嵌套比较大小写不敏感；新根与已有根任一方是另一方祖先都拒绝（`nestedRoot`），相同为 `duplicateRoot`。符号链接/junction 不做 realpath 归一（只归一路径字符串）。
- 递归枚举仅接受 `.mp3/.flac/.wav/.ape/.opus`（扩展名大小写不敏感），`followLinks: false`，结果按相对路径字符串排序（确定性）；非音频与符号链接跳过。没有自动监听，只有显式 `rescanRoot/rescanAll`。`.ape`/`.opus` 由产品 FFmpeg sidecar 解码（Rust `lofty` 0.26 已验证能读出 APE/Opus 夹具的采样率、声道、位深/时长并入库）；**`.ogg` 故意不纳入**：sidecar 只支持 Ogg Opus，通用 `.ogg` 可能是 Ogg Vorbis，入库后会不可播，Ogg Opus 文件应使用 `.opus` 扩展（测试保留 `ignored.ogg` / `ignored.oga` 被忽略）。
- 对每个文件先 `stat`：与库中 `(file_size, file_mtime_ns)` 相同 → 计 `unchanged`，跳过 reader，仅刷新 `last_seen_at`；若该行此前 `is_missing` 且尺寸/mtime 相同地重新出现，则清 `is_missing`/`missing_at`（仍计 unchanged）。否则调用 reader 并存储封面：新文件插入新 UUID（计 `added`）；已有行保留 `id`/`added_at` 并更新全部 metadata（计 `updated`）。
- 新文件 reader（或封面写入）失败：计 `errors` 并记录错误文本，不插入该行；已有文件失败：保留旧行全部数据（含旧 size/mtime，便于下次重试）并计 `errors`，不会把它新标为 missing；其余文件继续扫描。错误文本按“相对路径: 异常文本”逐条拼接，整体截断到 4000 字符（`maxScanErrorTextLength` 导出）。
- 磁盘上不存在但库中存在的行：`missing++`；首次缺失写 `is_missing=1, missing_at=now, updated_at=now`，保留 ID 与全部 metadata；后续仍缺失不重复写 `missing_at`，但每次扫描仍计 `missing`。文件重新出现且尺寸/mtime 改变时走更新并清 missing；同尺寸/mtime 回来走 unchanged 并清 missing。
- 每次扫描在**单个 drift 事务**内更新 tracks / scan_runs / root.last_scan_at（中途异常整体回滚）；枚举或事务异常时额外写入一条失败 `scan_runs`（`errors=1`，不更新 `last_scan_at`）并抛 `LibraryException`。`rescanAll` 按 path 顺序逐个根扫描，遇到致命错误会中止后续根（已完成的根保留记录）。
- `title`：取 trim 后非空文本，否则回退为文件名去扩展名。其他 nullable metadata 原样写入（空字符串不额外转 null）。`coverBytes` 为 null/空视为无封面；`coverMime` 归一为小写主类型；扩展名映射 jpeg→jpg、png、webp、gif、bmp、avif、tiff、svg+xml→svg，其余（含未知/null）→bin。
- 封面缓存：目录由 `open` 创建；文件名为 `<sha256>.<ext>`（内容寻址；同字节同 mime 共享一个文件，不同 mime 得不同扩展名文件）；先写同目录随机 `.part` 临时文件再 rename，已存在目标则复用并清理临时文件。S1-01 时无 GC：更新后不再引用的旧封面文件会留在缓存目录；S2-04 已追加 128/256/512 变体与显式 `pruneUnreferencedCovers()`（见下方 S2-04 章节；扫描本身仍不自动清理旧文件）。
- `listScanRuns()` 按插入顺序（rowid）倒序，最新在前；`listTracks()` 含缺失行，按 `rootId, relativePath` 排序；`listRoots()` 按 `path` 排序。时间戳均以 UTC 秒精度返回。
- 已知边界：身份只由 `(root_id, relative_path)` 决定；Windows 下仅大小写变化的改名会被视为新文件（旧行变 missing、新行新 ID）；根路径的符号链接/junction 别名可绕过 nested 检查；不做 Unicode NFC 归一、不做跨卷移动身份保持；单进程单 LibraryStore 为唯一写者，无跨进程锁/单例保护；未配置 WAL；一次扫描一个大事务覆盖全部变更，大曲库性能未测。

### 测试（test/library/）

```powershell
$env:PUB_CACHE = 'D:\toolchains\cache\pub'
Set-Location services\pc_core
dart analyze
dart test -r expanded
# 只跑 S1-01：
dart test test/library -r expanded
```

2026-12-25（Windows x64 + Dart 3.14.4，SQLite 官方 DLL 3.55.0）：
- `dart analyze`：No issues found。
- `dart test`：**117 个测试全部通过**（S0 既有 92 + 新增 25 个 S1-01 测试）。为配合 drift_dev 2.31，`test` 从 1.34.0 降到 1.30.0；现有 92 个 S0 测试在该版本下仍全部通过。
- 新增：`test/library/schema_test.dart`（schema v1 三表列集合、FK、UNIQUE、FK 实际拒绝）、`library_roots_test.dart`（addRoot/规范化/无效路径/重复/双向嵌套/Windows 大小写/未知 root/根目录不可用失败摘要/不自动扫描）、`library_scan_test.dart`（120 文件扫描与稳定 ID/未变跳过 reader/元数据更新/缺失保留与重现/reader 失败计数与重试/4000 字符错误截断/扫描历史/rescanAll/落盘 DB 重启）、`cover_cache_test.dart`（内容寻址去重与共享、MIME/扩展名、空封面、清除旧封面、无 `.part` 残留）、`test/library/library_test_utils.dart`、`test/support/sqlite_test_setup.dart`。
- 测试中的文件为临时目录里的合成字节（非真实音频）；metadata 为假 reader；无真实曲库、无 FRB、无 UI。

### 未验证 / 边界与交接

- **真实用户曲库仍未验证**：模块内只用假 reader 与合成字节；lead 的集成验证使用 4 段 Windows 系统录音派生的 120 个带合成标签/封面文件（真实 FRB+SQLite+UI，但非 120 首不同商业曲目，也非用户曲库）。真实个人 100+ 曲库的日常使用留 S1-07；本模块不单独声称 S1-01 或 S1 验收通过。
- **FRB metadata 适配器交接（lead 实现）**：在 apps/pc 内实现 `Future<AudioMetadata> Function(String absolutePath, {required bool includeCover})`（可直接把实现方法的 tear-off 传给 `rescanRoot/rescanAll`）：用 FRB/Rust metadata 桥读取标签、技术信息与嵌入封面；扫描器目前始终传 `includeCover: true`。不要在该函数里落库或写封面缓存；失败时抛异常即可被扫描器按文件计入 `errors`，不中止整次扫描。字段：`title / artist / album / albumArtist / genre / year / trackNumber / discNumber / durationMs / sampleRate / channels / bitDepth / coverBytes (Uint8List?) / coverMime`；缺失用 null；title 为空交给扫描器回退文件名。应用层打开 DB 前须自行保证 SQLite DLL 可用（见上）。
- **S1-01 交付时未实现/现已补齐或仍缺**：曲库查询/搜索/排序/定位/手动排序/专辑/路径查找的 Dart API 已由下方 S1-02 补齐（UI 仍由 lead 接入）；搜索键的 Unicode NFC 仅用于排序键，不用于搜索键。播放队列/歌单等后续已由其他模块补齐；封面尺寸变体/GC（`pruneUnreferencedCovers`）与 3000 首性能基线已由下方 S2-04 补齐，封面 HTTP/UI 接入仍未实现；仍未有标签写回、文件系统 watcher/自动扫描、同卷 FileID/跨卷移动身份保持、符号链接或 junction 根的 realpath 归一、多进程并发写保护/WAL。
- **S0 部分**：92 个既有测试在依赖降级后仍全部通过；S0 的未验证项与限制保持上文原样，本次未修复也未宣称它们通过。
- **代码生成环境限制**：见上，本机用 `--force-jit`；升级 build_runner/drift 时复核该问题是否消失并重跑生成、schema/FK 测试与迁移测试。

## S1-02 曲库查询 / 排序 / 键集分页 / 定位 / 手动排序 / 专辑（schema v2）

> 状态：Dart 侧 schema v2 迁移与查询接口已实现并通过本机测试（新增 36 项，当前共 153 个测试全绿）。lead 已接入 Flutter UI/FRB 并完成集成验证（30 首假元数据 UI 行为、3 个真实夹具行播放、120 文件派生库查询层 4 页/排序/搜索/定位），**S1-02 功能通过（带范围限制）**，见 [PC 所有歌曲 S1-02 验证](../../docs/evidence/2026-12-25-pc-all-songs-s1-02.md)。Dart 测试仍全部使用临时目录合成文件、假 metadata reader、SQLite 官方 DLL 3.55.0；没有真实用户 100+ 曲库日常使用、3,000 条性能基线或 UI 内 120 真实曲库验证。

### 依赖与键归一化

- S1-02 新增并精确锁定：`pinyin 3.3.0`（Dart 3 兼容，纯 Dart 无传递依赖）与 `unorm_dart 0.3.4`。本机拉包沿用镜像 `PUB_HOSTED_URL=https://pub.flutter-io.cn`；`pubspec.lock` 的 hosted URL 已全部归一回 `https://pub.dev`（无镜像 URL 残留），D 缓存已填充，`PUB_CACHE=D:\toolchains\cache\pub` 下 `dart pub get --offline` 可复现。
- 排序键 `sort_title / sort_artist / sort_album` 归一化顺序：NFC（unorm_dart）→ 全角转半角（U+FF01–FF5E 减 0xFEE0、U+3000→空格）→ 小写（Dart toLowerCase）→ 汉字转拼音（pinyin 3.3.0，`WITHOUT_TONE`、分隔符为空）→ 空白折叠并 trim → 连续 ASCII 数字串左侧补零到固定宽度 **12**。字段 null 或空串的键为空串。
- 多音字策略：使用 pinyin 3.3.0 自带短语词典（实测：重庆→chongqing、成都→chengdu、音乐→yinyue、银行→yinhang、北京→beijing、上海→shanghai）；未命中短语的词按该字默认读音；无自定义词典、无音调、未知汉字保留原字符。超过 12 位的连续数字串不补零、按字符串比较（边界）。
- 搜索键 `search_text` = title、artist、album、albumArtist 四个字段各自按“全半角折叠 + 小写 + 空白折叠/trim”归一化后，忽略空字段并以单空格连接；**保留汉字、不转拼音、不补零、不做 NFC**。文件名不进入搜索（缺 title 时扫描回退的文件 stem 属于 title，自然进入）；因此搜索仍按原字符子串匹配，“beijing”不会命中“北京”。
- 排序用拼音键但搜索不用拼音，二者分开存储；元数据变化时两者一起重算。

### Schema v2 与 v1→v2 迁移

- `AppDatabase.schemaVersion = 2`。`tracks` 新增列：`manual_rank`（非空 int，默认 0，新曲目取当前 max+1 追加）、`sort_title / sort_artist / sort_album`（非空 text，默认 `''`）、`search_text`（非空 text，默认 `''`）。新表 `library_state` 为单行（`id = 1`、`order_revision` int、`updated_at` datetime）；新库 `onCreate` 在 `createAll` 后种入 `(1, 0, now)`，迁移测试与 schema 测试均验证。
- 新增 7 个键集索引（drift TableIndex 注解；迁移用同名 `CREATE INDEX IF NOT EXISTS`）：`idx_tracks_manual_order`、`idx_tracks_sort_title`、`idx_tracks_sort_artist`、`idx_tracks_sort_album`、`idx_tracks_year`、`idx_tracks_duration`、`idx_tracks_added`，均为排序键 + id。
- v1→v2 迁移在 `onUpgrade` 中原地执行：`ALTER TABLE ADD COLUMN`（带默认值，不改旧列）、`createTable(library_state)`、建索引、逐行 `UPDATE` 回填。`manual_rank` 按 v1 展示顺序 `(root_id, relative_path, id)` 回填 1..N；排序/搜索键由现有 metadata 计算；`order_revision=0`。保留全部 roots、tracks、scan_runs、UUID、missing 状态与 metadata；`beforeOpen` 仍执行 `PRAGMA foreign_keys = ON`。
- 迁移测试用 package:sqlite3 手工构造 v1 DDL 与数据（2 roots、3 tracks 含 missing/封面/多项元数据、2 scan_runs），再经 `LibraryStore.open` 验证每个公开字段、根、扫描历史、手动默认顺序、回填排序/搜索、原 ID/missing 不变；并验证迁移后新扫描追加曲目且 `order_revision` 仍为 0，raw SQLite 检查 `user_version=2`、新列/新表/索引/外键和回填键值。schema_test.dart 的断言同步更新到 v2；其余 S1-01 行为测试未改逻辑并全部通过。未来 v3 必须新增迁移步骤，不要修改已发布的 v1/v2 DDL。
- 代码生成同 S1-01，需要 `--force-jit`（本机中文路径 AOT 失败；`--delete-conflicting-outputs` 在该 build_runner 版本被忽略）；生成物 `app_database.g.dart` 已更新，勿手改。

### 公共 API 增量（从 package:pc_core/pc_core.dart 导出）

- 枚举/模型：`TrackSortField { custom, title, artist, album, year, duration, recentlyAdded }`；`SortDirection { asc, desc }`；`TrackSort({required field, required direction})`；`TrackQuery({search, sort = custom/asc})`；`TrackPage({tracks, total, nextCursor, previousCursor, anchorIndex})`；`AlbumSummary({album, albumArtist, trackCount, coverRelPath, coverMime, year})`；`ManualOrderSnapshot({tracks, orderRevision})`——字段/类型/构造参数与冻结契约一致。
- `LibraryErrorCode` 保留原 6 个值并追加 `invalidCursor`、`invalidOrder`、`orderConflict`；错误统一 `LibraryException(message, {code})`。
- `Future<TrackPage> queryTracks({required TrackQuery query, int limit = 50, String? cursor, bool backward = false})`
- `Future<TrackPage> locateTrack({required String trackId, required TrackQuery query, int limit = 50})`
- `Future<int> countTracks({String? search})`
- `Future<List<AlbumSummary>> listAlbums()`
- `Future<ManualOrderSnapshot> loadManualOrder()`
- `Future<int> saveManualOrder({required List<String> orderedTrackIds, required int expectedOrderRevision})`
- `Future<LibraryTrack?> findTrackByFilePath(String absolutePath)`
- 无冻结契约偏差：未改名/改签名/改返回类型；`LibraryTrack` 不新增公开字段（排序/搜索键仅存 DB 内部）；`listTracks`、扫描、加根与 S1-01 行为不变。

### 排序、搜索与键集分页语义

- `custom`：`manual_rank ASC, id ASC`，忽略 `direction`。title/artist/album：存储的 sort 键 + id；`recentlyAdded`：`added_at`（UTC 秒）+ id；方向同时作用于主键和 id 次级键。空 artist/album 键为空串（升序在前、降序在后）。
- `year` / `durationMs` 为数值排序：缺失（NULL）在升序和降序都排最后（ORDER BY 先 `IS NULL ASC` 再值按方向、id 按方向）；NULL 组内 id 仍按方向。recentlyAdded 同秒也由 id 按方向决定。
- 搜索：`null` 或归一化后为空串 ⇒ 无过滤；否则 `search_text LIKE ? ESCAPE '\'`，对查询串的 `\`、`%`、`_` 逐个转义再包 `%…%`（防止通配符注入）。两侧先做宽/大小写/空白归一化，因此全角/大小写/多空格不敏感；保持汉字，不做拼音同义匹配。`countTracks` 与 `TrackPage.total` 使用同一过滤，计入 missing 行；`total` 与 cursor/limit 无关。
- 分页只用 `WHERE 键集谓词 + ORDER BY + LIMIT`（无 OFFSET；不把全部行读入 Dart 排序）。`limit` 被夹到 1..200（`<1→1`、`>200→200`，默认 50）。forward 返回严格在 cursor 之后的行；`backward=true` 返回严格在 cursor 之前的行，仍按视图顺序；`cursor=null` 时无论 backward 与否都从第一页开始。`nextCursor` 仅在最后一行之后还有行时非空；`previousCursor` 仅在首行之前还有行时非空；空页两者均 null。7 种排序 × 升/降（含并列键、NULL year/duration、多组 added_at）均以 4 条/页验证 4 页正向/反向无重复、无缺口、顺序与全量一致；搜索过滤后同样验证（6 条匹配、2 条/页、3 页）。
- 游标为不透明字符串：`base64url(JSON payload) + '.' + base64url(HMAC-SHA256(payload))`；payload 含 `v=1`、查询指纹 `sha256(JSON{search: 归一化搜索|null, field, direction})`、位置键（int/string/null）与 id。HMAC 密钥是每个 `LibraryStore` 实例随机生成的 32 字节；签名先于解析校验。篡改、格式错误、超长、搜索/排序字段/方向不匹配或来自其他 store 的 cursor 都抛 `LibraryException(code: invalidCursor)`，消息不回显 cursor。**限制：cursor 只在当前 store 实例有效，关闭并重新打开（或进程重启）后旧 cursor 会 invalidCursor；UI 需重新从第一页取。cursor 不含 limit/backward，可在同一查询下换 limit 继续使用。**
- `locateTrack`：目标存在且匹配搜索时返回包含目标的连续页，优先取 `(limit - 1) ~/ 2` 条之前行和其余之后行；任一侧不足时由另一侧补满（总数足够时页大小=limit，目标在边缘也能取满）；`anchorIndex` 为目标在返回页中的下标；prev/next cursor 经存在性查询得出，可直接交回 queryTracks。目标未知或被搜索排除时返回空页：`tracks=[]`、`anchorIndex=null`、两 cursor null，但 `total` 仍是匹配搜索的总数（不是 0）。已测试居中、首/次/末/次末、limit=1/50、desc、搜索内/搜索排除/未知 id/无匹配、year 为 NULL 的目标。
- `listTracks` 仍按 root_id, relative_path 旧顺序；`queryTracks/listAlbums/countTracks/loadManualOrder/findTrackByFilePath` 都不排除 missing 行。

### 专辑、手动排序、路径查找

- `listAlbums`：按原始 `(album, albumArtist)` 分组（album/albumArtist 为 null 或空串都归一为 null；其余空串、空白和大小写保留为不同组/标签），读取轻量投影后在 Dart 分组；`trackCount` 含 missing 行。cover 取组内按 `manual_rank ASC, id ASC` 首个非空 `cover_rel_path` 行的 `coverRelPath/coverMime`（可来自 missing 行）；`year` 取同顺序首个非 null 值。排序：album 的 `normalizeSortKey`（null album 最后）→ albumArtist 归一化键（null 最后）→ 原始 album、albumArtist → 组首行 manual_rank/id，完全确定。仅摘要，无 album detail API。
- `loadManualOrder`：串行队列内返回所有轨（含 missing）按 `manual_rank ASC, id ASC` 及当前 `orderRevision`；只用于编辑模式的全量读取。
- `saveManualOrder`：与扫描/加根共用串行队列入队；先校验重复/未知 ID（`invalidOrder`，早于 revision 检查），再比较 `expectedOrderRevision`（不匹配 ⇒ `orderConflict`）；两者都在写入前失败，不改顺序/revision。通过后在单事务内将入参顺序写成 `manual_rank = 1..N`（N=入参长度），把当前存在但未出现在入参中的行按它们现有 manual_rank/id 顺序追加为 N+1..；同时把 `library_state.order_revision` +1、更新其 updated_at。只改 manual_rank/library_state，不改曲目 metadata、updatedAt、addedAt 或 missing 状态；扫描/加根不改变 order_revision。空列表合法（保留原顺序并 +1）。并发/重试用例覆盖：队列中 scan 先于 save 时新曲目被追加且 revision 仍从 0 成功提交；冲突不改已保存顺序且用新 revision 重试成功；重复/未知 ID 原子无变化。
- `findTrackByFilePath`：对输入做 normalize/absolute；Windows 下根路径大小写不敏感、分隔符归一，选择匹配的最长根键（最深根；`music` 与 `music2` 共享前缀不会误配）；截取相对路径段以 `/` 连接查 `(root_id, relative_path)`。Windows 先精确大小写命中，未命中时在根内按 lowercased relative_path 兜底（处理盘符/目录/文件名大小写不同）；其他平台大小写敏感。返回行可以是 missing；空/全空白、根目录自身、根外或未扫描文件返回 null。不做符号链接/junction 的 realpath 归一。
- 性能说明：query/count/locate 都用 SQL 过滤/排序/键集/COUNT，没有 OFFSET 或全表读取排序；Windows 路径查找在大小写不精确命中时才读取该根的行（未建 lower 索引）；`listAlbums` 与 `loadManualOrder` 按设计读取轻量/全量行；未对大规模曲库做基准。

### 测试（test/library/）

```powershell
$env:PUB_CACHE = 'D:\toolchains\cache\pub'
Set-Location services\pc_core
dart run build_runner build --delete-conflicting-outputs --force-jit
dart format lib test
dart analyze
dart test -r expanded
# 只跑 S1-02 新测试：
dart test test/library/sort_keys_test.dart test/library/query_sort_test.dart test/library/query_pagination_test.dart test/library/locate_albums_test.dart test/library/manual_order_test.dart test/library/migration_test.dart test/library/path_lookup_test.dart -r expanded
```

2026-12-25（Windows x64 + Dart 3.14.4，SQLite 官方 DLL 3.55.0，PUB_CACHE=D:\toolchains\cache\pub）：
- `dart format --output=none --set-exit-if-changed lib test`：0 changed；`dart analyze`：**No issues found!**；`dart test -r expanded`：**153 个测试全部通过**（S0 既有 92 + S1-01 既有 25 + S1-02 新增 36）；codegen 退出码 0，生成物已更新。
- 新增测试文件（共 36 项）：`sort_keys_test.dart`（3；NFC/全半角/大小写/拼音短语多音字/搜索归一化/数字自然键）、`query_sort_test.dart`（7；custom/标题自然拼音/并列 id/artist+album 空键/year+duration 缺失最后/recent 时间+id/7 字段搜索含 LIKE 转义与拼音不参与）、`query_pagination_test.dart`（5；全 7 排序正反向键集页、搜索分页、limit 夹取、游标篡改/畸形/查询不匹配/跨 store、空结果）、`locate_albums_test.dart`（7；定位居中/边缘/limit=1/搜索/NULL 键/未知排除、专辑分组/自然排序/missing/封面与年份选择/空库）、`manual_order_test.dart`（8；加载、保存不改数据、部分列表追加、空列表、并发扫描合并、冲突重试、重复/未知原子拒绝、落盘重开后顺序与 revision 持久化）、`migration_test.dart`（2；手造 v1 全字段迁移、v2 schema 与迁移后扫描追加）、`path_lookup_test.dart`（4；规范化/分隔符、Windows 大小写、missing/未扫描、共享前缀根）。`query_test_utils.dart` 为新增测试夹具；`schema_test.dart` 更新到 v2。
- 测试仍为合成字节/假 reader，无真实音频解码、FRB、UI 或真实个人曲库验证。

### 限制与交接

- **Dart 侧不单独代表 S1-02 全部验收**：lead 已在本目录之外完成 UI/FRB 集成与 120 文件查询验证，并判定 S1-02 功能通过（带范围限制）；但真实用户曲库、真实日常使用与性能仍未验证，S1-02 的 UI 行为测试使用 30 首假元数据、120 真实文件只覆盖查询层。Dart 侧 schema v2、接口与上述行为测试是本任务可交付的证据，完整验收边界见 [PC 所有歌曲 S1-02 验证](../../docs/evidence/2026-12-25-pc-all-songs-s1-02.md)。
- 接口与冻结契约完全一致；若 UI 需要额外能力（专辑详情、跨 store 持久游标、分页总排序变化下的一致性、完整 Unicode 大小写/排序、超过 12 位数字自然排序等）属于后续变更，不能靠现状推断已支持。
- 游标依赖 store 实例密钥；写操作后游标仍按旧位置键指向“该位置之后/之前”的行（keyset 的预期），但已删除行的位置键仍可作为边界使用；没有快照隔离语义。
- `saveManualOrder` 校验顺序为 ID 合法性先于 revision；同一 expectedOrderRevision 的并发保存由串行队列变成一次成功、其余 orderConflict。`manual_rank` 对外不暴露（LibraryTrack 无该字段），顺序通过 query/loadManualOrder 观察。
- 搜索是 `%…%` 子串的 LIKE 扫描，未建全文/三元组索引；超大曲库搜索性能未测。`recentlyAdded` 精度为秒（存储限制），同秒按 id；排序键最长可因数字补零增长（每段+12 长度量级）。`year/duration` 缺失值在列表末尾但 `loadManualOrder` 无排序方向。
- `findTrackByFilePath` 的 Windows 大小写兜底会读根内所有行；根为符号链接/junction 或存在别名时不做 realpath，最长根键优先；输入被假定为文件绝对路径。`listAlbums` 的 year 为“首个非 null”而非最小/最大；cover 为“首个非空 cover_rel_path”，封面文件存在性由调用方按 coverFilePath/缓存规则处理（本 API 只返回相对名与 mime）。
- 本轮未改动 apps/pc、native、scripts、docs 或它们此前交付物；未 git commit；仅在 services/pc_core 内更新代码/测试/pubspec/lock/README 与生成物。

## S1-03 离线播放状态持久化（schema v3）

> 状态：Dart 侧离线播放状态持久化已实现并通过本机测试（新增 15 项，当前共 168 个测试全绿）。本包只覆盖单机持久化 API；队列/四模式/随机历史/重启恢复的播放器接入与 UI/FRB 不在本包。lead 已在 `apps/pc` 完成接入并判定 **S1-03 功能通过（带范围限制）**，见 [PC 播放队列 S1-03 验证](../../docs/evidence/2026-12-25-pc-playback-s1-03.md)。

### Schema v3 与迁移

- `AppDatabase.schemaVersion = 3`。新表 `playback_state` 为单行（`id = 1`）：`queue_json`（JSON 字符串数组，保留顺序与重复）、`current_index`、`position_ms`、`play_mode`、`volume`（REAL）、`updated_at`；无外键（队列可含未知或重复 track_id）。
- 新库 `onCreate` 与 v2→v3 迁移种入默认行：`queue_json='[]'`、`current_index=-1`、`position_ms=0`、`play_mode='sequential'`、`volume=1.0`、`updated_at=now`。v2→v3 只新增该表与默认行，不改 `tracks/manual_rank/library_state`；v1 库先按既有 v1→v2 步骤迁移，再执行 v2→v3（保留原曲库、手动顺序、revision、索引）。已发布的 v1/v2 DDL 与迁移语义未改。
- 迁移测试：既有手造 v1 夹具更新断言到 v3 并校验默认播放状态；新增手造 v2 库（含手动顺序/排序键/revision）验证 v2→v3 保留全部 v1/v2 表数据与 `user_version=3`，并验证保存播放状态不改曲库/扫描/手动顺序。

### 公共 API 与语义

- `PlaybackStateRecord({required List<String> queueTrackIds, required int currentIndex, required int positionMs, required String playMode, required double volume})`：保留冻结的 `const` 构造，另实现值相等/hashCode/toString；`queueTrackIds` 每次读取返回 `List<String>.unmodifiable` 快照，调用方无法通过读取结果修改记录。受 `const` 构造约束，传入列表按引用保存，调用方不应在构造后修改它。
- `LibraryStore.loadPlaybackState()`：在串行队列内读取，新库/迁移后返回默认单行，永不返回 null。缺失行抛 `LibraryException(code: invalidPlaybackState)`（消息 `Stored playback state is missing.`）；坏 JSON、非字符串数组、空字符串元素、非整数索引、负位置、非有限或越界音量、未知模式及类型不符等损坏行均抛 `LibraryException(code: invalidPlaybackState)`，消息固定为 `Stored playback state is invalid.`，不回显原始数据。有效保存可覆盖修复损坏行或缺失行。
- `LibraryStore.savePlaybackState(PlaybackStateRecord state)`：与扫描/加根/改序共享串行队列。校验（每个元素非空字符串、空队列 `currentIndex==-1`、非空队列 `0..len-1`、`positionMs>=0`、`volume` 有限且在 `0.0..=1.0`、`playMode` ∈ `sequential/repeatAll/repeatOne/shuffle`）在写前执行，非法抛 `invalidPlaybackState` 且不写入；合法则单事务执行单行 upsert（`id=1`）并更新 `updated_at`，不改 tracks/scans/manual_rank/library_state。连续调用按调用顺序 last-writer-wins；close/reopen 后保留最后值。
- `LibraryErrorCode` 追加 `invalidPlaybackState`（原有值不变）。

### 测试

- 新增 `test/library/playback_state_test.dart`（14 项）：新库默认值；空/非空队列往返（重复与未知 ID、四模式、位置边界、volume 0/1）；非法队列/索引/位置/音量/模式全部拒绝且不改已存值；校验与损坏加载错误不回显原始值；保存不改曲库/扫描/手动顺序/revision；连续保存按调用顺序；close/reopen 持久化；坏 JSON/损坏字段/缺失行（经原始 SQL 污染）加载失败；有效保存修复损坏/缺失行；`PlaybackStateRecord` 相等与不可变队列。
- 更新 `schema_test.dart` 到 v3、`migration_test.dart` 既有 v1 测试到 v3 并新增 v2→v3 迁移测试（共 3 项）。`dart format`、`dart analyze` 与 `dart test -r expanded` 全绿（168 tests）。

## S1-05 歌单持久层（schema v4）

> 状态：Dart 侧歌单持久层（drift/SQLite schema v4、模型、错误码、`LibraryStore` 歌单 API）已实现并通过本机测试（新增 28 项：`playlist_test.dart` 26 + schema 1 + 迁移 1；当前共 **196 tests** 全绿）。本包**不包含**歌单 HTTP 路由、`If-Match`/412 映射、队列“存为歌单”弹层或任何 UI；这些由 lead 在服务/应用层接入，S1-05 的完整验收不在本包范围内。

### Schema v4 与迁移

- `AppDatabase.schemaVersion = 4`。新表：
  - `playlists`：`id`（TEXT PK）、`name`（非空）、`description`（非空，默认 `''`）、`version`（非空 int，默认 1）、`create_request_id`（TEXT nullable，`UNIQUE`）、`created_at`、`updated_at`。多行 `create_request_id = NULL` 合法（SQLite UNIQUE 允许多个 NULL，测试覆盖）；非 NULL 重复被拒绝。
  - `playlist_items`：`playlist_id`、`track_id`、`position`（均非空）；`PRIMARY KEY (playlist_id, position)`；`UNIQUE (playlist_id, track_id)`；`FOREIGN KEY (playlist_id) REFERENCES playlists(id) ON DELETE CASCADE`（`customConstraints` 原始 SQL，drift_dev 2.31 对 `.references` 的已知问题同 S1-01）；**没有**到 `tracks` 的外键，因此缺失文件（`tracks.is_missing = 1` 仍有行）与库中不存在的 track ID 都可保留。
- 新库 `onCreate` 由 `createAll` 建表（`Playlists` / `PlaylistItems` 已加入 `@DriftDatabase`），不种入任何歌单行。`onUpgrade` 顺序为 `from < 2` → v1→v2、`from < 3` → v2→v3、`from < 4` → `createTable(playlists)` + `createTable(playlistItems)`；已发布的 v1/v2/v3 DDL 与迁移语义未改。因此 v1→v4、v2→v4、v3→v4 都会保留原有 roots / tracks / scan_runs / manual_rank / library_state / playback_state，并得到空的新表。
- 时间戳与现有表一致：UTC、秒精度，写入经 `_now()`。`version` 从 1 开始，每次成功改变歌单数据的操作恰 +1（创建为 1）；无操作不 +1。
- 代码生成仍需 `--force-jit`（本机中文路径 AOT 失败），生成物 `lib/src/library/app_database.g.dart` 已更新，勿手改。

### 公共 API 增量（从 package:pc_core/pc_core.dart 导出）

```dart
const int maxPlaylistNameLength = 60;          // trim 后按 Dart String.length
const int maxPlaylistDescriptionLength = 300;

class PlaylistSummary {
  const PlaylistSummary({required String id, required String name, required String description, required int version, required DateTime createdAt, required DateTime updatedAt, required int trackCount});
  // 不可变字段；值相等/hashCode/toString（全部字段参与）
}
class PlaylistItem {
  const PlaylistItem({required String trackId, required int position, LibraryTrack? track});
  // position 从 0 起、稠密；不可变；值相等按 trackId/position 与 track 的全部字段
}
class PlaylistDetail {
  const PlaylistDetail({required PlaylistSummary playlist, required List<PlaylistItem> items});
  // items 每次读取返回 List.unmodifiable 视图；不可变；值相等按 playlist + items 逐项
}

class LibraryStore {
  Future<List<PlaylistSummary>> listPlaylists();
  Future<PlaylistDetail?> getPlaylist(String playlistId);                         // 未知 -> null
  Future<PlaylistDetail> createPlaylist({required String requestId, required String name, String description = '', List<String> trackIds = const <String>[]});
  Future<PlaylistDetail> updatePlaylistInfo({required String playlistId, required int expectedVersion, required String name, required String description});
  Future<PlaylistDetail> addPlaylistTracks({required String playlistId, required int expectedVersion, required List<String> trackIds});
  Future<PlaylistDetail> removePlaylistTracks({required String playlistId, required int expectedVersion, required List<String> trackIds});
  Future<PlaylistDetail> restorePlaylistTrack({required String playlistId, required int expectedVersion, required String trackId, required int position});
  Future<void> deletePlaylist({required String playlistId, required int expectedVersion});
}
```

- `LibraryErrorCode` 在既有值之后追加 `invalidPlaylist`、`playlistNotFound`、`playlistConflict`；`LibraryException(message, {code})` 不变。歌单错误消息为固定英文、UI 安全，不回显原始 ID/输入/SQLite 文本，例如：`Playlist name must be 1 to 60 characters after trimming.`、`Playlist description must be at most 300 characters after trimming.`、`Playlist request ID must not be empty.`、`Playlist track IDs must not be empty.`、`Playlist references an unknown track ID.`、`Playlist position must not be negative.`、`Track is already in the playlist.`、`Playlist not found.`、`Playlist version is stale.`。
- **实现与冻结契约一致**：方法名/参数名/默认值/返回类型、模型字段与构造参数、错误码名均按冻结契约；未改名或改既有 API。额外只增加了两个长度常量（供 UI 共用 60/300 校验）与文档注释；`PlaylistItem` / `PlaylistDetail` 的值相等为新增能力（契约未禁止）。

### 语义（实现行为）

- **校验**：名称与描述先 `trim()` 再按 Dart `String.length`（UTF-16 code units，与 UI 相同）校验：名称 1..60、描述 0..300；非法抛 `invalidPlaylist`。存储的名称/描述均为 trim 后文本；空描述默认 `''`，纯空白描述存为 `''`。允许同名歌单。名称中的 emoji 按 2 个 code unit 计（30 个 😀 = 60 合法，31 个 = 62 非法）。
- **track ID 校验**：create/add 要求每个 ID 为非空字符串且存在于 `tracks`（缺失行 `is_missing = 1` 也算存在）；输入先去重（保留首次出现）再校验；未知 ID 抛 `invalidPlaylist`。`remove` 只要求非空字符串，不要求在库中/歌单中；`restore` 只要求非空字符串与 `position >= 0`，不查 `tracks`（库中无行的 ID 可恢复，读回 `track == null`）。ID 不做 trim（与 `PlaybackStateRecord` 校验一致），空白字符串按“未知/不存在”处理。
- **createPlaylist**：先 trim `requestId`，为空 -> `invalidPlaylist`。随后在事务内按 `create_request_id` 查找：**命中即返回该歌单当前详情且不做任何写入**——不校验/不应用本次的 name/description/trackIds（因此重放即使带非法新载荷也返回已有歌单；见限制）；未命中才校验名称/描述/trackIds、用 `generateUuidV4()` 生成 ID、写入 `version = 1`、`created_at = updated_at = now`，按输入首次出现顺序插入成员（位置 0..N-1）。空 `trackIds` 合法（服务层允许空歌单；UI 禁用空队列保存是 UI 规则）。数据库 `UNIQUE(create_request_id)` 是并发/意外的最后防线；同一 store 内串行队列保证按序。
- **listPlaylists**：`ORDER BY created_at ASC, rowid ASC`（rowid 仅在 `created_at` 相同时决胜；新建/删除会让 rowid 递增，不使用 AUTOINCREMENT）；`trackCount` 为 `playlist_items` 行数（含缺失文件与库中无行的成员）。`getPlaylist` 未知 -> `null`；成员按 `position ASC`，`LEFT JOIN tracks` 取 `LibraryTrack`（缺失文件为 `is_missing = true` 的正常对象；库中无行 -> `track == null`）；`trackCount == items.length`。两者都经 `_serialized`，所以读取能看到此前发起的写入。
- **updatePlaylistInfo**：校验（名称/描述）先于存在性、版本检查；未知歌单 -> `playlistNotFound`；`expectedVersion != version` -> `playlistConflict`；成功后在单事务内更新 `name` / `description`、`version + 1`、`updated_at`，`created_at`、成员与其他歌单不变；返回新详情。即使新旧文本相同也会 +1（调用方应自行避免无意义保存）。
- **addPlaylistTracks**：输入 ID 校验/去重/已知性 -> 歌单存在 -> 版本；跳过已在歌单中的 ID，其余按输入顺序追加；仅当至少追加 1 个时把成员重写为 `0..N-1` 并 `version + 1` / 刷新 `updated_at`，否则返回当前详情（无写入、不 +1）。**空列表合法**：仍做歌单存在/版本检查，然后 no-op；no-op 遇 stale version 仍 `playlistConflict`。
- **removePlaylistTracks**：输入校验（非空字符串、去重；不查库）-> 歌单存在 -> 版本；仅移除存在的成员，其余保持原相对顺序；至少移除 1 个才重写为 `0..N-1` 并 `version + 1`；没有可移除的（含空列表、全是不存在/未知 ID）为 no-op（仍检查存在/版本，stale 仍冲突）。不触碰 tracks/文件/队列/其他歌单。
- **restorePlaylistTrack**：校验 `trackId` 非空、`position >= 0` -> 歌单存在 -> 版本 -> 若 track 已在歌单则 `invalidPlaylist`（`Track is already in the playlist.`，即使 version 正确也不写）；`position` 夹取到 `0..len`；插入后重写为 `0..N-1`、`version + 1`、刷新 `updated_at`。撤销后若歌单版本已变化，调用方拿旧版本会得到 `playlistConflict`（UI 需重载最新详情）；没有自动合并。
- **deletePlaylist**：歌单存在 -> 版本 -> 单事务内先删该歌单的 `playlist_items` 再删 `playlists` 行；返回 void。只删歌单与其成员；tracks/文件/手动顺序/`library_state.order_revision`/播放状态均不变。
- **校验顺序**：payload 校验先于歌单存在/版本检查（如 update 的非法 name 在未知歌单/过期版本时仍报 `invalidPlaylist`；add 的未知 track 先于存在/版本；restore 的空 ID/负 position 先于存在/版本；remove 的空 ID 先于存在/版本）；未知歌单先于版本冲突（先 `playlistNotFound` 后 `playlistConflict`）。所有失败路径在任何写入前抛出；写操作在 `_serialized` 串行队列内并整体包在 `_db.transaction` 中（失败回滚，无部分写入）。
- **实现方式**：成员修改（add/remove/restore）在事务内用 `_replacePlaylistItems` 删除该歌单全部成员行再按新顺序 `batch.insertAll`（`playlist_items` 行 rowid 不保证稳定，未对外暴露）；`listPlaylists` 因需 `rowid` 决胜与 `COUNT` 用无参数原始查询；成员详情用参数化 `LEFT JOIN` 原始查询读取后映射到 `LibraryTrack`；其余用 drift 类型化查询。
- **隔离**：歌单操作不改 `tracks`（含 `manual_rank`、metadata、`is_missing`）、`scan_runs`、`library_state.order_revision`、`playback_state`；扫描/加根/手动排序/播放状态保存也不改歌单或歌单版本（`playlist.version` 只由歌单操作递增）。删除歌单不删文件、不删曲目、不改队列。

### 测试

```powershell
$env:PUB_CACHE = 'D:\toolchains\cache\pub'
Set-Location services\pc_core
dart run build_runner build --delete-conflicting-outputs --force-jit
dart format lib test
dart analyze
dart test -r expanded
# 只跑 S1-05：
dart test test/library/playlist_test.dart -r expanded
```

2026-12-25（Windows x64 + Dart 3.14.4，SQLite 官方 DLL 3.55.0，PUB_CACHE=D:\toolchains\cache\pub）：
- `dart format --output=none --set-exit-if-changed lib test`：0 changed；`dart analyze`：**No issues found!**；`dart test -r expanded`：**196 个测试全部通过**（既有 168 + 新增 28：`test/library/playlist_test.dart` 26、`schema_test.dart` +1（现 4）、`migration_test.dart` +1（现 4））；codegen 退出码 0，生成物已更新。
- `schema_test.dart` 更新到 v4：新表列集合、空表初始状态、`playlists` 无 FK、`playlist_items` 仅 `playlist_id -> playlists(id) ON DELETE CASCADE`（无到 tracks 的 FK）、`PRAGMA index_list/index_info` 验证 `UNIQUE(create_request_id)`、`PK(playlist_id, position)`、`UNIQUE(playlist_id, track_id)`；并验证多 NULL `create_request_id` 合法、重复非 NULL 被拒、未给默认值时 description/version 默认 `''`/1、无主歌单/重复 track/重复 position 被拒、无 tracks 外键允许任意 track ID、删除歌单级联删除其成员而不影响其他歌单。
- `migration_test.dart`：既有 v1→v4（原 v1 夹具）、v2→v4（原 v2 夹具，保留手动顺序/排序键/revision 并种默认播放状态）断言更新；新增 v3→v4 夹具（手工 v3 DDL + 非默认播放状态）验证升级后曲库/root/scan_runs/tracks（含 missing 元数据）/手动顺序/revision 7/播放状态全部保留、播放状态非默认值原样、新表为空、v4 列/约束/CASCADE/UNIQUE 存在、可创建/追加歌单（含 missing 曲目）且上述旧数据 raw 行完全不变。
- `playlist_test.dart`（26 项）：空库/未知 ID；创建 trim/边界（60/61、300/301、CJK、emoji、空白）；requestId 空/重放/不同 payload/非法重放载荷/并发同 requestId/修改后重放/重复名称/删除后重放建新歌单；队列式重复 ID 去重与首次出现顺序；未知/空 ID；`listPlaylists` 创建顺序（raw SQL 强制相同/不同 created_at 验证 rowid 决胜）与 trackCount；详情顺序/join 字段/不可修改；缺失文件保留与计数、库中无行 join 为 null 且仍计数/可移除；更新成功/校验顺序/冲突/无写入/其他歌单不变；add 顺序/跳过已在/重复/空列表/no-op/未知/冲突/无部分写入；remove 移除/压缩/首项移除/不存在 ID/空列表/no-op/stale 冲突/未知库 ID 不校验；restore 开头/中间/末尾/夹取/已存在/负位置/空 ID/未知歌单/冲突/无库行 ID；delete 冲突/notFound/只删该歌单/其他歌单保留/tracks 不变；连续不等待调用按调用顺序执行与读取可见性；与 tracks/manual order/order_revision/scan_runs/albums/playback 隔离；close/reopen 持久化（含 raw SQL 校验成员行被删、requestId 映射持久）；模型值相等/不可变视图；空歌单生命周期（空→加歌→清空→再加→恢复，版本逐次 +1）；错误消息固定英文且不回显原始 ID/输入/SQLite 文本。
- 测试仍只使用临时目录合成字节、假 metadata reader 与 SQLite 官方 DLL；无真实音频/用户曲库/UI/HTTP。

### 限制与交接

- **不在本包范围**：歌单 HTTP 路由（列表/详情/创建/更新/删除/成员）、`If-Match`/ETag/412 映射、错误码到 HTTP 状态的映射、队列“存为歌单”弹层与所有 UI（由 lead 在 `apps/pc`/服务层接入）；本包也未实现跨进程锁/WAL。Dart 侧 196 tests 只证明 schema 迁移与 Store 语义，不代表 S1-05 或 S1 验收通过。
- **创建幂等边界**：仅按 `create_request_id` 自然去重，没有通用幂等回放表；重放返回的是该歌单**当前**详情而非最初创建响应快照。命中已有 request ID 时在名称/描述/trackIds 校验之前直接返回（因此重放可带任意新载荷，包括非法载荷；只有空 requestId 先被拒绝）。删除歌单会移除映射，之后复用同一 requestId 会创建新歌单（不返回已删除歌单、不视为冲突）。`requestId` 无长度上限。
- **no-op 与版本**：add 的空列表/全部已在、remove 的空列表/全部不存在都是合法 no-op，但仍要求歌单存在且 `expectedVersion` 匹配（stale 抛 `playlistConflict`）；成功 no-op 不刷新 `updated_at`、不 +1。updatePlaylistInfo 即使文本未变也 +1。时间戳秒精度，同一秒内的多次操作 `updated_at` 可能相同；并发控制只依赖 `version`。
- **track ID 与缺失**：create/add 的“已知”以 `tracks` 当前行为准，不要求文件可播放；`restore` 不检查 `tracks`，因此可恢复一个库中已无行的 ID（`track == null`，`trackCount` 仍计入）。空白字符串 track ID 不被 trim：create/add 因查不到而 `invalidPlaylist`，remove 视为不存在（no-op），restore 按非空字符串接受（若不与现有成员重复）。
- **模型语义**：`PlaylistDetail` 与 `PlaybackStateRecord` 一样是 `const` 构造，传入的 `items` 列表按引用保存，调用方构造后不应再修改它；`detail.items` 每次返回新的 `List.unmodifiable` 视图。`PlaylistItem` / `PlaylistDetail` 的 `==` 对 `LibraryTrack` 做全字段比较（因此两次独立读取的相同详情相等），`hashCode` 与之一致；`PlaylistItem.toString()` 中 `track` 只显示其 id。
- **其他**：`playlist_items` 的变更通过删除 + 重插实现（行 rowid 不保证保留）；`listPlaylists` 的 rowid 决胜依赖普通 rowid 表（未使用 `WITHOUT ROWID`）；`listPlaylists` 用相关子查询 COUNT，歌单数量很大时未做性能测试；与现有模块一样，单进程单 `LibraryStore` 为唯一写者，多个 store 并发写同一文件没有额外保护。

## S1-06 PC 本地收藏与曲目所属歌单（schema v5）

> 状态：Dart 侧 PC 本地收藏（`favorite_tracks`）与 `playlistIdsContainingTrack` 已实现并通过本机测试（新增 13 项：`favorites_test.dart` 11 + schema 1 + 迁移 1；当前共 **209 tests** 全绿）。本包**不包含**心形 UI/收藏页/最近页或“添加到歌单”选择器；lead 已在 `apps/pc` 接入并判定 **S1-06 功能通过（带范围限制）**，见 [PC 播放页心形与＋号 S1-06 验证](../../docs/evidence/2026-12-25-pc-now-playing-s1-06.md)。本包测试只证明持久化语义，不代表 S1-06 或 S1 验收通过。

### Schema v5 与迁移

- `AppDatabase.schemaVersion = 5`。新表 `favorite_tracks`：`track_id`（TEXT，PRIMARY KEY，NOT NULL）、`created_at`（TEXT，NOT NULL，UTC ISO-8601、`_now()` 秒精度）。普通 rowid 表，**没有任何外键**：缺文件/库中不存在的 track ID 也可保留为失效收藏，取消收藏可清理。
- 新库 `onCreate` 由 `createAll` 建表（`FavoriteTracks` 已加入 `@DriftDatabase`），初始为空。`onUpgrade` 在 `<2/<3/<4` 之后追加 `from < 5` → `_migrateFromV4`（仅 `createTable(favoriteTracks)`）；v1→v5、v2→v5、v3→v5、v4→v5 均保留 roots / tracks / scan_runs / manual_rank / library_state / playback_state / playlists / playlist_items，`favorite_tracks` 为空。已发布旧 DDL/迁移语义未改。
- 生成物 `lib/src/library/app_database.g.dart` 由 `dart run build_runner build --delete-conflicting-outputs --force-jit` 重新生成（本机 build_runner 2.15.1 忽略已移除的 `--delete-conflicting-outputs` 并提示，`--force-jit` 有效）；未手改。

### 公共 API 增量（`package:pc_core/pc_core.dart` 导出）

```dart
class LibraryStore {
  Future<List<String>> listFavoriteTrackIds();
  Future<void> setTrackFavorite({required String trackId, required bool favorite});
  Future<Set<String>> playlistIdsContainingTrack(String trackId);
}

enum LibraryErrorCode { ..., invalidFavorite } // 追加在既有值之后，原值顺序不变
```

- `listFavoriteTrackIds()`：经 `_serialized` 读取；`ORDER BY created_at ASC, rowid ASC`；返回 `List<String>.unmodifiable` 快照；空库/无收藏返回空列表；不 join `tracks`，失效收藏 ID 原样返回。
- `setTrackFavorite({required String trackId, required bool favorite})`：经 `_serialized`，整体在 `_db.transaction` 内。`trackId` 为空（不 trim）→ `invalidFavorite`，消息 `Favorite track ID must not be empty.`。`favorite=true` 时必须能在 `tracks` 中找到（`is_missing=1` 的行算存在）；未知 ID → `invalidFavorite`，消息 `Favorite references an unknown track ID.`，不写入（即使已有同 ID 的失效收藏行，也保持原行）。已收藏再次 true 为 no-op：不刷新 `created_at`、rowid 不变。新收藏写入 `created_at = _now().toIso8601String()`（UTC 秒精度），无其他表改动。`favorite=false` 直接删该行；不存在/未知/失效收藏都成功 no-op；不校验 track 存在。错误消息固定英文，不回显输入/SQLite 文本。
- `playlistIdsContainingTrack(String trackId)`：经 `_serialized` 只读；返回包含该 `track_id` 的 playlist id 集合（每次新 Set，调用方可改）；空/未知/无歌单返回空 Set；不改任何表/版本/时间戳。查询基于 `playlist_items.track_id`，不限成员顺序/歌单是否存在（`playlist_items` 有 playlist FK）。

### 语义与隔离

- 收藏写只改 `favorite_tracks`：不改 `tracks`（含 `manual_rank`/metadata/`is_missing`）、`scan_runs`、`library_state.order_revision`、`playback_state`、`playlists`/`playlist_items`；重扫不会清掉有效或失效收藏；歌单操作不改收藏。
- 同一 `LibraryStore` 内所有调用按 `_serialized` 顺序执行；先发起但未 await 的写序列化，读取可见此前写；单个写失败不阻塞后续队列。
- `setTrackFavorite` 的校验顺序：空 ID → 已知性（true 时）→ 写；`favorite=false` 的空/未知 ID 都成功 no-op。

### 测试

- `test/library/favorites_test.dart`（11 项）：空库/不可修改列表；增加/取消/重复 true 幂等（raw SQL 校验 rowid 与 created_at 不变）；缺失文件曲目可收藏并跨重扫保留；空 ID（true/false）/未知 ID/空白 ID 的固定错误且不写；失效收藏清理（true 对不存在 ID 报错并保留原行，false 可删）；`created_at + rowid` 排序（raw 写入乱序时间戳验证）；未 await 的并发调用按顺序、读可见性与错误不阻塞；close/reopen 持久化；与 tracks/scan_runs/library_state/manual order/playback/playlists/playlist_items 隔离；`playlistIdsContainingTrack` 多歌单/移除后/空/未知/不改数据/新 Set/排队读写与删除歌单。
- `schema_test.dart` 更新到 v5（新表列、初始为空、无 FK 等；新增 1 项，现 5 项）；`migration_test.dart` 既有 v1/v2/v3 夹具更新到 v5 并补收藏操作，新增 v4→v5 手造夹具（含非默认 v3 歌单/缺文件/未知 track/空歌单），校验旧表 raw 行全部不变、新表空、可收藏/查询歌单归属/继续改歌单且收藏不变（新增 1 项，现 5 项；`dart format` 规范化了旧长行，断言未削弱）。
- 验证（2026-12-25，Windows x64 + Dart 3.14.4）：`dart format --output=none --set-exit-if-changed lib test` 0；`dart analyze` No issues found；`dart test -r compact` **+209: All tests passed!**（S0 92 + S1-01 25 + S1-02 36 + S1-03 15 + S1-05 28 + S1-06 13）。
- 测试仅用临时目录合成字节、假 metadata reader 与 SQLite 官方 DLL；无真实音频/UI/HTTP/用户曲库。

### 限制与交接

- **不在本包范围**：心形按钮/收藏页/最近页（收藏/最近页按计划留 S2-04）与“添加到歌单”弹层/播放页在 `apps/pc`；无收藏 HTTP 路由、无跨进程锁/WAL。本包 209 tests 不能推断 S1-06 端到端通过。
- `created_at` 为 UTC 秒精度文本；同秒先后靠 rowid，取消后重收藏可能保留同一时间戳并排到该时间戳组末尾；无 API 暴露收藏时间；外部直接写库必须使用同格式 UTC ISO-8601 文本，否则字典序不等于时间序。
- `listFavoriteTrackIds` 不 join tracks，失效收藏 ID 原样返回；`favorite=true` 对库中不存在 ID 总是报错并保留旧失效行，只能用 `favorite=false` 清理；ID 不 trim、大小写敏感、无长度/UUID 校验（空白 true 报错、false no-op）。
- `playlistIdsContainingTrack` 使用 `playlist_items` 的 `(playlist_id, track_id)` 唯一索引中 `track_id` 非前导列，未另加单列索引；大库/大歌单性能未测。
- 并发/隔离假设与既有一致：单进程单 `LibraryStore` 写者；收藏 UI 的乐观更新/回滚/焦点由 lead 的 Flutter 集成测试覆盖（合成静音 WAV + 真实 SQLite，不是用户真实曲库）。
- 本轮 pc_core 任务仅改 `services/pc_core/**`、未 commit；lead 后续的 UI/文档/测试改动见仓库提交与 [S1-06 证据](../../docs/evidence/2026-12-25-pc-now-playing-s1-06.md)。

## S2-04 PC 补齐：封面分级缓存、最近播放（schema v6）与 3000 首性能基线

> 状态：本包实现 Dart/pc_core 侧 S2-04 核心：封面 128/256/512 分级缓存与未引用清理、schema v6 `recent_plays` 与本机最近播放 Store API、3000 首性能基线与证据 JSON。**不包含** `apps/pc` 的收藏/最近页、封面 UI 接入、封面 HTTP 路由或封面暂存；本轮未改 `apps/pc`、`native/rust_core`、计划文档，也未 commit。本包测试不能单独代表 S2-04/S2 验收通过。

### 依赖、许可与锁版本

- 新增运行时依赖 `image: 4.15.1`（精确锁定，纯 Dart，MIT，上游 https://github.com/brendan-duncan/image）；已确认 pub.dev 可用并执行 `dart pub get` 更新 `pubspec.lock`。解析出的传递依赖：`archive 4.8.3`（MIT，本次新增）、`posix 6.5.4`（MIT，本次新增）；`ffi 2.2.0`（BSD-3-Clause，Dart 项目作者）已在既有 lock 中（由 posix 等使用），本次未升级。均为宽松许可，无 GPL/AGPL 新依赖。
- 许可证原文在 pub 缓存各包的 LICENSE 文件（`image-4.15.1`、`archive-4.8.3`、`posix-6.5.4`、`ffi-2.2.0`）；锁文件 hosted URL 仍为 `https://pub.dev`。`package:image` 只用于解码封面的纯 Dart 图像处理，不解码音频、不访问网络。
- 本机（2026-12-28）`dart pub get` 成功，`dart analyze` 无 issue；生成物 `app_database.g.dart` 由 `dart run build_runner build --delete-conflicting-outputs --force-jit` 重新生成（`--delete-conflicting-outputs` 在该版本仍只打印已移除 warning，`--force-jit` 生效），未手改。

### 封面缓存 API 与语义

```dart
const List<int> coverVariantSizes = <int>[128, 256, 512];
const int coverVariantJpegQuality = 85;

class LibraryStore {
  String? coverFilePath(LibraryTrack track, {int? size});       // 旧调用 coverFilePath(track) 仍合法
  String? albumCoverFilePath(AlbumSummary album, {int? size});
  Future<int> pruneUnreferencedCovers();
}

class AlbumSummary {
  // 既有字段不变；新增可选字段，由 listAlbums 填充：
  final String? coverSha256;
}
```

- `pc_core.dart` 新增导出 `src/library/cover_cache.dart`（`coverVariantSizes`、`coverVariantJpegQuality`、`CoverCache`、`StoredCover`）；`LibraryErrorCode` 末尾追加 `invalidRecent`。`AlbumSummary` 的新可选命名参数 `coverSha256` 不改变既有构造调用（不传仍可用）；`listAlbums` 取组内按 `manual_rank ASC, id ASC` 首个非空 `cover_rel_path` 行的 `cover_mime` 与 `cover_sha256`（与既有 cover 选择规则一致）。
- **原始封面不变**：仍内容寻址为 `<sha256>.<ext>`（`ext` 由 MIME 映射；同字节同 MIME 共享文件），同步写 `.part` 临时文件再 rename，已有目标复用并清理临时文件；并发/已存在目标不视为错误。
- **分级变体**：原图落盘后，对能由 `package:image` 4.15.1 解码的栅格图，额外生成 `128`、`256`、`512` 三档 `<sha256>_<size>.jpg`（JPEG，quality 85）。每档把最长边缩到不超过档位尺寸并保持宽高比；**不放大**（源图最长边小于档位时仍生成该档文件，但尺寸保持源尺寸）；`copyResize` 在缩小生成变体时应用 EXIF 方向（尺寸 5–8 交换轴），因此**实际缩小**的变体已烘焙方向；**未缩小**的小图变体保留原 EXIF orientation 标签（尺寸不变，主流查看器仍按方向正立显示）。变体同样 `.part` → rename 原子写入、已存在目标复用；已有全部三档时不重复解码。
- **解码/编码失败不阻塞扫描**：损坏、截断、SVG、随机字节、未知/不支持的格式或其他失败都不会抛到扫描流程；原图已在先落盘并照常入库，最多缺少部分/全部变体，扫描 `errors` 不因此增加。变体生成是逐档 best-effort；本包不记录失败原因、不重试、不向调用方报告。
- **查询回退与路径边界**：`coverFilePath(track, size)`/`albumCoverFilePath(album, size)` 均为同步纯路径查询：无封面或 `coverRelPath` 非法 → `null`；`size == null` → 原图路径；`size` 为 128/256/512 且对应变体文件存在 → 变体路径；否则（未支持的 size、变体未生成、不可解码、旧式非内容寻址封面名）→ 原图路径。`AlbumSummary.coverSha256` 缺失或不合法时，从内容寻址的 `coverRelPath`（`<64位hex>.<ext>`）推导源 SHA；两者都给不出或 `coverRelPath` 为旧式名字时回退原图。查询不访问数据库，只做同步 `existsSync`。安全边界：`coverRelPath` 必须是**单个安全文件名**——不得含路径分隔符 `/` 或 `\`、冒号（盘符/ADS）、NUL/控制字符，不是 `.`/`..`，不以点或空格结尾（Win32 会剥离，可能变成上级引用），且不能是绝对路径；不合法时上述两个查询直接返回 `null`，不读取缓存目录外文件。`CoverCache.isSafeCoverFileName(name)` 可单独校验；`CoverCache.pathFor(name)` 对非法名抛 `ArgumentError`，对合法名返回 `p.normalize(p.join(cacheDir, name))`。legacy 顶层文件名（如 `legacy.png`）继续支持，嵌套 legacy 路径（如 `legacy/custom.png`）不再支持。
- **缓存失效与清理**：封面变更或清空重扫后，`tracks` 行更新，`coverFilePath`/`albumCoverFilePath` 立即指向新封面或返回 `null`，旧变体不再被查询到；旧文件保留到显式调用 `pruneUnreferencedCovers()`。该调用经 `_serialized`、只读数据库并返回删除的文件数：保护集合来自**所有 tracks 行（含 `is_missing=1`）**的每个非空 `cover_rel_path` 及其内容寻址源的三档变体名（按小写文件名比较，适配 Windows 大小写不敏感）；保护集合之外的缓存目录顶层普通文件（含遗留 `.part`）逐个 best-effort 删除。因此共享封面只要还被任一其他曲目（包括缺失文件行）引用就保留；最后一个引用切走/清空后才删除。扫描本身不自动清理（既有 S1-01 测试仍验证重扫后旧文件留在缓存目录）。
- **局限**：只对 package:image 能解码的栅格图生成变体；SVG、未知/损坏内容或未支持的编码没有变体。变体统一为 JPEG（q85），不保留透明度/原始格式元数据（原图始终原样保留）。生成发生在扫描事务内、懒于首次入库该封面时，一次性解码 128/256/512 三档，CPU 成本取决于原图大小且无像素上限/超时保护。缓存目录顶层除受保护文件外的普通文件（包括非本模块放入的文件）都会被 prune 删除；默认单写者，不支持多进程并发 prune/扫描。封面 HTTP 路由、暂存封面 TTL 与 UI 接入不在本包。

### Schema v6 与迁移

- `AppDatabase.schemaVersion = 6`。新表 `recent_plays`：`track_id`（TEXT，PRIMARY KEY，NOT NULL）、`played_at`（TEXT，NOT NULL，UTC ISO-8601 固定宽度文本）；普通 rowid 表，**没有任何外键**到 tracks（参考 `favorite_tracks`），不新增二级索引。新库 `onCreate` 由 `createAll` 建表，初始为空。
- `onUpgrade` 保留既有 `<2/<3/<4/<5` 步骤并追加 `from < 6` → `_migrateFromV5`（仅 `createTable(recentPlays)`）；v1→v6、v2→v6、v3→v6、v4→v6、v5→v6 全部保留 roots / tracks（含 manual_rank、排序/搜索键、missing 元数据、封面字段）/ scan_runs / library_state / playback_state / playlists / playlist_items / favorite_tracks，且不修改已发布的 v1–v5 DDL/迁移语义。
- 时间戳统一格式 `yyyy-MM-ddTHH:mm:ss.mmmuuuZ`（UTC，毫秒 3 位 + 微秒 3 位，始终 27 字符）；`played_at` 为 TEXT，`ORDER BY played_at DESC, rowid DESC` 的字典序即时间序。外部直接写库必须使用同格式（否则字典序不等于时间序）；年份超出 0–9999 时宽度会变化，不在正常使用范围。

### 最近播放 Store API

```dart
Future<void> recordRecentPlay(String trackId, {DateTime? playedAt});
Future<List<String>> listRecentTrackIds({int limit = 50});
Future<List<LibraryTrack>> listRecentTracks({int limit = 50});
Future<void> clearRecentPlays();

enum LibraryErrorCode { ..., invalidFavorite, invalidRecent } // invalidRecent 追加在末尾
```

- 四个方法全部经 `_serialized` 串行队列；`recordRecentPlay` 整体在一个 `_db.transaction` 内。
- `recordRecentPlay`：`trackId` 为空（不 trim）→ `LibraryException(code: invalidRecent)`，消息 `Recent play track ID must not be empty.`；`trackId` 在 `tracks` 中无行（包括空白字符串按未知处理）→ `invalidRecent`，消息 `Recent play references an unknown track ID.`；错误消息固定英文、不回显原始 ID/输入/SQLite 文本，写入前失败。`is_missing=1` 的行算已知并可记录。`playedAt` 省略时取 `DateTime.now()`，显式传入的本地/UTC `DateTime` 一律转为 UTC 并按固定宽度格式存储。写入用 `INSERT OR REPLACE`：已有行会更新 `played_at` 并刷新 rowid（同一曲目保持单行）；因此同一时间戳下重复播放也会排到最前。
- `listRecentTrackIds`：`ORDER BY played_at DESC, rowid DESC`；`limit` 夹到 **1..200**（`<1` → 1、`>200` → 200，默认 50）；返回 `List<String>.unmodifiable` 快照。不 join tracks，缺失文件与库中已无行的失效 ID 都原样返回；空库返回空列表。
- `listRecentTracks`：`recent_plays INNER JOIN tracks` 按相同顺序取 `LibraryTrack`，`limit` 同样夹到 1..200 且**在跳过无 tracks 行的失效 ID 之后再限制**（失效 ID 不占名额）；`is_missing=1` 的曲目正常返回且 `isMissing == true`；库中无行的 ID 被跳过；返回 `List<LibraryTrack>.unmodifiable` 快照。
- `clearRecentPlays`：删除全部 `recent_plays` 行，其他表不变；没有行时成功 no-op。
- 隔离：最近播放写/清只改 `recent_plays`，不改 tracks（含 manual_rank）、scan_runs、library_state.order_revision、playback_state、playlists/playlist_items、favorite_tracks；收藏、歌单、播放状态、手动排序、扫描、缺失标记也不改 `recent_plays`。无收藏/最近跨端同步 API，无 `played_at` 读取 API，行数无上限（只有显式清空）。

### 测试与验证（S2-04）

```powershell
$env:PUB_CACHE = 'D:/toolchains/cache/pub'   # 可选
Set-Location services/pc_core
dart format --output=none --set-exit-if-changed lib test tool
dart analyze
dart test -r expanded
# 只跑 S2-04：
dart test test/library/cover_variants_test.dart test/library/recent_plays_test.dart test/library/schema_test.dart test/library/migration_test.dart -r expanded
```

2026-12-28（Windows x64 + Dart 3.14.4 + SQLite 官方 DLL 3.55.0，PUB_CACHE=D:/toolchains/cache/pub）：
- `dart format --output=none --set-exit-if-changed lib test tool`：0 changed（本轮 44 文件）；`dart analyze`：**No issues found!**；`dart test -r compact`：**228 个测试全部通过**（既有 224：S0 92 + S1-01 25 + S1-02 36 + S1-03 15 + S1-05 28 + S1-06 13 + S2-04 新增 15；本轮新增 4：扫描 allowlist 1 + 封面路径边界 3）。
- **2026-12-28 S2-01/S2-04 QA 修订**：`library_scan_test.dart` 将 `.ape`/`.opus` 纳入主扫描统计（含 `d.APE`、`nested/e.opus`）并新增“`.ape/.opus` 大小写均可、`.ogg/.oga` 仍忽略”用例；新增 `cover_path_safety_test.dart`（3 项：非法 `coverRelPath` 对 track/album 查询均返回 `null` 且不读取缓存外真实文件；合法 legacy/内容寻址路径归一且位于缓存目录内；`CoverCache.isSafeCoverFileName`/`pathFor` 边界、`pathFor` normalize 与非法名 `ArgumentError`）。
- S2-04 新增/更新测试：`cover_variants_test.dart`（5 项：真实 PNG 的 128/256/512 变体尺寸与落地、原图保留与回退 size、小图不放大、无 `.part` 残留；损坏/截断/SVG 封面保留原图且扫描 errors=0；改封面/清空后新路径生效、旧 4 个文件经 prune 清理且幂等；共享封面与缺失曲目保护、旧共享封面在最后一个引用切换后清理、残留 `.part` 清理、无效/过期缓存不被误删；`albumCoverFilePath` 对 listAlbums 的 AlbumSummary、手建无 sha 的 AlbumSummary、legacy 非内容寻址名、不可解码封面与无封面回退）。
- `recent_plays_test.dart`（8 项：空库与清空 no-op；空/空白/未知 ID 的 `invalidRecent` 固定消息且不写入、缺失文件行可记录并返回 `isMissing=true`；重复播放更新 `played_at`、同时间戳刷新 rowid 置顶、单曲单行、显式/本地/默认时间格式与默认微秒宽度；`played_at + rowid` 排序、失效 ID 跳过且 limit 在跳过之后、列表不可变；limit 0/负数/1/2/50/1000 夹到 1..200（含 250 条 raw 失效行）；close/reopen 持久化与清空持久化；未 await 的串行读写顺序、错误不阻塞队列；与 tracks/scan_runs/library_state/playback/playlists/favorites/manual order 隔离）。
- `schema_test.dart` 更新到 v6（6 项）：新增 `recent_plays` 表存在、列 `track_id`/`played_at` 的 PK/NOT NULL、初始为空、无外键、PK 唯一、重复 ID 拒绝、缺时间戳拒绝、任意 ID 可存；`migration_test.dart` 更新既有 v1/v2/v3/v4→v6 断言并新增手造 v5→v6 夹具（6 项）：保留库/排序与缺失元数据/手动顺序与 revision 7/播放状态/歌单/收藏（含失效 ID），新表空，迁移后可立即记录/重放/物化最近播放，旧表 raw 行不变，`user_version=6`。
- 测试仍只使用临时目录合成字节、假 metadata reader 与 SQLite 官方 DLL；封面测试用 package:image 现场生成的纯色 PNG，不读真实音频/真实封面/用户曲库。`cover_cache_test.dart` 原有 3 项未改，随机不可解码字节仍不产生变体。

### 3000 首性能基线

工具：`tool/performance_3000.dart`（独立命令，不在 `dart test` 中，不会拖慢常规测试；只写系统临时目录并在结束时递归删除）。证据：`docs/evidence/2026-12-28-pc-s2-04-performance.json`。

```powershell
Set-Location services/pc_core
dart run tool/performance_3000.dart --output ../../docs/evidence/2026-12-28-pc-s2-04-performance.json
# 省略 --output 时默认写 ../../docs/evidence/2026-12-28-pc-s2-04-performance.json（相对 cwd）
```

- **夹具**（真实扫描路径）：3000 个临时小文件（1500 mp3 / 900 flac / 600 wav，合计 95,955 字节，按 `<artist>/album_NNN/<00001..03000> <title>.<ext>` 嵌套；40 位艺人含中文/英文，250 张专辑，标题含中文、拼音排序相关字符、全角字母、数字 `Track 1/10/...` 与 `%`），通过真实 `LibraryStore.addRoot` + `rescanRoot` 扫描；元数据由内存假 `AudioMetadataReader` 按相对路径返回（无 FRB、无音频解码）；**无内嵌封面、无缺失文件**。
- **机器/环境**（证据 `environment`）：Windows 11 专业版 Build 26300（`osCaption` Microsoft Windows 11 专业版），AMD Ryzen 5 7500F 6-Core Processor，32,407 MB 内存，12 个逻辑处理器；Dart 3.14.4（stable，windows_x64），SQLite 3.55.0；git HEAD `7ec52b4`，包工作区 dirty（本任务未 commit）。生成时间 2026-12-28T02:37:57Z。
- **方法**：Stopwatch 微秒计时，毫秒四舍五入到 3 位；查询/读取/`listAlbums` 先 1 次预热，再取 7 个样本；`saveManualOrder` 先 1 次未计入预热写再取 5 个样本；首扫与迁移各单次。p50 为下中位数；逐项 14 组排序（7 字段 × 升/降，custom 忽略方向）、9 个搜索词（`queryTracks` title asc + `countTracks`）、5 个 locate 用例（custom asc 的首/中/末/未知 + title asc 中位）均记录样本、p50、min、max、mean。完整样本在证据 JSON。

| 指标 | 采样次数 | p50 (ms) | max (ms) |
| --- | --- | --- | --- |
| 首扫 3000 文件（枚举 + 3000 stat + 3000 假读取 + 3000 插入 + 提交） | 1 | — | 1620.606 |
| 7 种排序 × 升/降 首页（limit 50；每组） | 7 | 0.654–2.143 | 11.190（custom/asc 单次抖动；其余 ≤3.062） |
| 7 种排序 × 升/降 末页（每组） | 7 | 0.964–1.767 | 12.068（custom/asc 单次抖动；其余 ≤2.200） |
| 搜索 queryTracks（9 词，title asc，limit 50） | 7/词 | 1.033–2.481 | 4.003 |
| 搜索 countTracks（9 词） | 7/词 | 0.499–0.662 | 1.004 |
| locateTrack（5 用例，limit 50） | 7/用例 | 0.174–2.214 | 6.298 |
| listAlbums（250 专辑/3000 曲目） | 7 | 28.510 | 29.581 |
| loadManualOrder（3000 行） | 7 | 35.392 | 39.141 |
| saveManualOrder（3000 行，整表重写 + revision +1） | 5（+1 预热写） | 88.623 | 126.023 |
| v5→v6 迁移 reopen（open + 首次 getTrack 触发迁移） | 1 | — | 6.445（open 0.463 + 首次查询 5.982） |

- 搜索命中数（`totalMatches`）：夜 1977、love 2017、周杰伦 84、夜曲专辑 1500、第10首 243、全角 ＬＯＶＥ 2017、100% 57、track 1 353、不存在词 0；全角/大小写归一与 LIKE 转义在 3000 规模下仍工作。locate 结果：首页 anchor 0、中位 anchor 24（返回 50 行）、末位 anchor 49、未知 ID 空页但 total=3000、title asc 中位 anchor 24。
- 手动顺序：初始 revision 0；预热写后 revision 1；5 次实测写后 revision 6，实测返回 revision 与最终 `loadManualOrder().orderRevision` 一致；保存交替使用正序/倒序完整 3000 ID 列表。排序末页游标在计时前通过逐页走完 60 页得到，所有排序 `total=3000`、每页 50 行、末页 `nextCursor=null`。
- **局限**：合成文件很小、系统临时目录、无封面（不含 package:image 解码/三档生成成本）、无缺失文件、无 FRB、无冷缓存/慢盘/网络盘/SMB、无并发写者；`firstScan` 与迁移为单次、含 OS 文件缓存波动；排序/搜索 p50 基于 7 样本，受 JIT/GC 影响个别 max 抖动大（如 custom/asc）。迁移性能只代表 v5→v6（3000 行）；v1–v5→v6 正确性由小夹具单元测试覆盖，未测 v1→v6 在 3000 行上的回填耗时。不能据此推断真实用户曲库日常性能或作为性能门禁。

### 限制与交接（S2-04）

- **不在本包范围**：`apps/pc` 的收藏/最近页 UI、封面缩略图显示改造、封面 HTTP 路由、封面暂存 TTL、写回后的自动封面失效流程；本轮未改 `apps/pc`、`native/rust_core` 或开发计划文档。`LibraryStore.pruneUnreferencedCovers()` 需要调用方在合适时机（扫描完成/封面维护）显式触发，扫描不会自动调用。
- **封面**：变体仅在 `CoverCache.store` 写入新原图时生成（含同字节新 MIME 路径的 store 调用）；已有旧原图不会在打开库时补生成变体，需重新扫描/重新入库才会生成。`package:image` 不支持的格式（如 SVG）或无解码能力时静默回退原图；不记录失败日志。变体为 JPEG，透明通道不保留；缩小生成变体时 EXIF 方向由 copyResize 烘焙，未缩小的小图保留原 EXIF orientation 标签，其他 EXIF/ICC 不保留。没有缓存容量上限、LRU、过期策略或多进程锁。`albumCoverFilePath` 依赖 `AlbumSummary.coverSha256` 或内容寻址 `coverRelPath`；旧数据若只有非内容寻址的顶层文件名，会回退原图；非法 `coverRelPath`（含分隔符/`..`/盘符/绝对路径）返回 `null`，不读缓存外文件。
- **最近播放**：只有 PC 本地持久化，没有跨端同步、SSE、上限/分页游标或时间读取 API；`playedAt` 可被调用方任意指定（含未来时间），排序按存储文本；外部 raw SQL 必须使用固定宽度 UTC 格式。`limit` 夹到 1..200，超过 200 的 `listRecent...` 需分批或清空（无 offset/cursor）。失效 ID 只能通过 `clearRecentPlays()` 或直接删除单行清理，当前没有“移除单个最近项”的 API。无 `listRecentTracks` 的 `missing` 过滤选项：默认包含 `is_missing=1` 的行（`isMissing=true`），由 UI 决定显示/禁用。
- **性能**：见上节局限；证据为单机单次测量，不是跨机 SLA；常规 `dart test` 不覆盖性能断言。
- 文件清单见本轮变更：`services/pc_core/pubspec.yaml`、`pubspec.lock`、`lib/pc_core.dart`、`lib/src/library/{app_database.dart,app_database.g.dart,cover_cache.dart,errors.dart,library_store.dart,models.dart}`、`test/library/{cover_variants_test.dart,recent_plays_test.dart,schema_test.dart,migration_test.dart}`、`tool/performance_3000.dart`、`README.md`；证据 JSON `docs/evidence/2026-12-28-pc-s2-04-performance.json`。未 commit。

## PC9-A 上传数据底座：schema v7、上传目录校验、任务存储与入库（2026-12-28）

> 状态：Dart/pc_core 侧 PC9-A 已实现并通过本机测试（新增 47 项，当前共 **275 tests** 全绿，`dart analyze` 无 issue）。本包交付 schema v7 共用迁移、UploadPlatform 注入接口与数据类、上传目录校验/默认解析/保存、上传任务存储 API、扫描排除与 `ingestUploadedFile` 幂等入库、v7 新列只读辅助；**不包含** Rust/FRB 适配（PC9-B）、上传状态机/HTTP 端点与 `pm_contract` 错误码（PC9-C）、PC 设置/任务列表 UI（PC9-D）、标签写回业务（S4-03，本轮只按设计建好 `cover_stage`/`tag_write_jobs` 表）、server.dart、apps/pc 或 native/rust_core。本包测试不能单独代表 PC9/S4 验收通过。完整交付/验证/偏差见 [PC9-A 证据](../../docs/evidence/2026-12-28-pc9-a-data-base.md)。

### 设计偏离与实现决策（请 B/C/D/WB 注意）

1. **拒绝检查优先于根复用**：设计 §4.2 的编号把根比较放在第 3 步、盘根/系统保护放在第 4 步；实现改为 `原始路径形状 → probe（存在/类型/canonical）→ DISK_ROOT → SYSTEM_PROTECTED → canonical 长度 → 根复用/祖先根 → 写探测 → 警告`，确保系统保护目录/盘根不会因命中已有根而被复用。
2. **系统保护范围**（按解析后、大小写不敏感比较）：环境变量/默认的 `%SystemRoot%`、`ProgramFiles`、`ProgramFiles(x86)`、`ProgramData` 整棵子树；`%USERPROFILE%` 本身与其 `AppData` 子树；任意盘根直接子目录 `Windows`、`Program Files`、`Program Files (x86)`、`ProgramData`、`$Recycle.Bin`、`System Volume Information` 整棵子树；`%SystemDrive%\Users` 本身、其下任意一级用户目录本身及各自 `AppData` 子树。`<用户目录>\Music`、`Documents`、`Downloads`、`C:\MusicData`、`C:\WindowsMusic` 等**允许**。
3. **写探测不进 UploadPlatform**：为保持 B 的 7 方法接口不变，写探测是独立注入的 `UploadWriteProbe`（默认 `defaultUploadWriteProbe` 用 `dart:io` 在 canonical 目录创建并删除 `.personal-music-probe-<uuid>`，任何异常→`NO_PERMISSION`）；测试注入 fake 或使用临时目录。`LibraryStore.open/openInMemory` 可注入 `uploadPlatform`/`uploadWriteProbe`/`uploadEnvironment`，目录方法也接受同名可选覆盖参数。默认环境为 `Platform.environment`；注入 map 时需给出需要的 `SystemDrive/SystemRoot/ProgramFiles/ProgramFiles(x86)/ProgramData/USERPROFILE`。
4. **`kind` 枚举名**：`UploadDirKind.insideRoot` / `UploadDirKind.newRoot`；`UploadDirPlan` 字段为 `kind, rootId, canonicalPath, relativeDir, warnings, error`。`UploadDirError` 枚举：`invalidPath, notExists, notDirectory, noPermission, diskRoot, systemProtected, ancestorOfRoot`。
5. **长度限制**：`canonicalPath.length <= 180`，按 Dart/UTF-16 code unit 计数（不是 Unicode 字素），不做截断；超限返回 `invalidPath` 并保留 `canonicalPath`。
6. **默认目录创建**：`resolveDefaultUploadDir`/`resolveUploadDirPath` **只解析、不创建目录、不写库**；`ensureDefaultUploadDir` 才在缺少默认目录时用 `dart:io Directory.create(recursive: true)` 创建（这是 C 首次上传/显式默认入口），对**已保存设置**只校验、不创建、不回退默认。`saveUploadDir` 要求目录已存在（校验失败不写库）。
7. **扫描维护 v7 列（跨设计衔接）**：尽管 PC9-A 清单只要求排除临时区，本轮同时让 `_rescanRoot` 在“文件被重新读取”（size/mtime 变化）分支执行 `metadata_version + 1`、`content_sha256 = NULL`、`volume_serial_hex/file_id_hex = NULL`；未变文件、缺失标记、导入后的 unchanged 扫描均不动版本。WB 任务可直接依赖；成功写回时仍需由 WB 在写回事务内 `+1` 并写入新内容哈希/身份。扫描不计算 SHA-256/FileID。
8. **临时路径排除**：任何相对路径段（含目录段）大小写不敏感等于 `.personal-music-incoming`，或任何段以 `.pm-writeback-` 开头，扫描一律跳过；`.mp3/.flac/.wav/.ape/.opus` 仍扫描，`.ogg/.oga` 仍忽略（上传也拒绝 `.ogg`）。
9. **`upload_tasks.completed_at` 语义**：任意终态（completed/duplicate/failed/aborted/expired）的进入时间；receiving/merging 为 null。终态保留期由 `expires_at` 控制。
10. **清理边界**：`expireAndPurgeUploadTasks` 用 `expires_at <= now`（含等于）判定过期/到期；receiving 过期后 `expires_at = now + 7d`，merging 永不因到期被删；本方法不删文件，C 负责删除返回的 `expiredReceiving` 的 `.part`。
11. **store 校验比 HTTP 更靠前**：`createUploadTask` 强制 requestId 正则 8–64、fileName 已净化形状（≤120、无路径/非法字符、不以点/空格结尾）、size 1..2GiB、sha256 64hex（输入可大写、存小写）、`destinationRelDir` 安全、目标根存在；同 requestId 重放只比较 fileName/size/sha256（完全相同才幂等；destination/device/expires/now 不同忽略），不同→`uploadRequestConflict`。`fileName` 按净化后的精确字符串比较，C 需先做 NFC/basename/替换/保留名处理。
12. **任务状态错误码**（C 映射到 HTTP）：`UploadErrorCode.invalidUploadTask`（参数/形状/状态字符串异常）、`uploadTaskNotFound`（404/410）、`uploadRequestConflict`（409 UPLOAD_REQUEST_CONFLICT）、`uploadStateConflict`（409 UPLOAD_STATE_CONFLICT）、`uploadOffsetMismatch`（416 UPLOAD_OFFSET_MISMATCH，C 重新 `getUploadTask` 取当前 offset）、`uploadRootNotFound`（409 UPLOAD_DIR_UNAVAILABLE）。以 `UploadException(message, {code})` 抛出；`ingestUploadedFile` 的未知根仍抛既有 `LibraryException(rootNotFound)`。
13. **不自动做的事**：`saveUploadDir` 不触发扫描（新根/新目录已有音频由 C/D 用返回的 `rootId` 调 `rescanRoot`）、不移动/删除旧目录或旧根；`createUploadTask` 不创建 `.personal-music-incoming` 与 `.part`；store 不计算文件 SHA、不探测标签、不执行改名/去重/恢复；`completeUploadTask` 只供已完成态幂等/边缘使用，正常完成请用 `ingestUploadedFile(uploadTaskId: ...)` 保证入库与置 completed 同事务；`deleteUploadTask` 只允许终态行。
14. **未验证/后续**：真实 FRB/SQLite 集成、真实手机上传与断点、大文件/磁盘满/并发 HTTP、恢复文件清理、`pm_contract` DTO/错误码、PC 设置/任务 UI、标签写回业务/封面暂存业务 API、3000 首性能复跑（未跑，迁移属小改动）。测试只用内存/临时 SQLite、真实临时目录（`test/library/library_test_utils.dart` 的 `safeTestTempBase`：默认包内 `.dart_tool/pm_test_tmp`，可用 `PM_TEST_TMP` 覆盖；不依赖 `TEMP`，避免默认 `C:\Users\<name>\AppData\Local\Temp` 被生产保护规则拒绝）与假 reader/假平台，不访问真实用户曲库。

### Schema v7（一次迁移，与 tag-writeback-design §3 共用）

- `AppDatabase.schemaVersion = 7`；`onCreate` 建全部表/索引，`onUpgrade` 在既有 `<2..<6` 步骤后追加 `_migrateFromV6`：只 `ADD COLUMN`（带默认）、`CREATE TABLE`、`CREATE INDEX`，不重建/不改写任何既有行。v1–v5 夹具经完整链升至 v7，v6→v7 单独夹具；新增测试验证旧列数据/顺序/歌单/收藏/最近/播放状态/扫描历史完全保留、新列默认与表/索引/FK/CHECK。
- `library_roots` + `kind TEXT NOT NULL DEFAULT 'music'`（`'music'`/`'upload'`）；`LibraryRoot` 新增可选字段 `kind`（默认 `'music'`）、`isUploadRoot`，常量 `libraryRootKindMusic`/`libraryRootKindUpload`。`addRoot` 仍创建 music 根；只有 `saveUploadDir`/`ensureDefaultUploadDir` 新建 upload 根。
- `tracks` + `content_sha256 TEXT NULL`、`metadata_version INTEGER NOT NULL DEFAULT 1`、`volume_serial_hex TEXT NULL`、`file_id_hex TEXT NULL`；新索引 `idx_tracks_size_content (file_size, content_sha256)`。现有 `LibraryTrack`/`LibraryTrack` 相等判断/查询/歌单 DTO 不变。
- `upload_settings`：`id INTEGER PK CHECK(id = 1)`、`root_id TEXT NOT NULL FK→library_roots(id)`、`rel_dir TEXT NOT NULL`（posix，根为 `''`）、`created_at`、`updated_at`。单行表；无行=未显式设置。
- `upload_tasks`：`id`（PK，UUID v4，也是 `.part` 基名）、`request_id`（唯一）、`state`、`file_name`、`size_bytes`、`sha256`、`offset_bytes DEFAULT 0`、`destination_root_id`（FK→library_roots）、`destination_rel_dir`、`temp_rel_path`、`target_rel_path NULL`、`result_track_id NULL`、`duplicate_of_track_id NULL`、`device_name NULL`、`error_code NULL`、`error_message NULL`、`recovered INTEGER DEFAULT 0`、`created_at`、`updated_at`、`expires_at`、`completed_at NULL`；`UNIQUE(request_id)`、`idx_upload_tasks_state_expires(state, expires_at)`。
- `cover_stage`（id PK、sha256、mime、size_bytes、rel_path、created_at、expires_at、claimed_by_job_id NULL；`idx_cover_stage_expires`）与 `tag_write_jobs`（id PK、track_id FK→tracks、request_id UNIQUE、request_fingerprint、state、base_version、target_version、fields_json、cover_action、cover_stage_id、cover_sha256、root_id、relative_path、temp_name、backup_name、original_sha256、written_sha256、original/final 身份列、error_code/error_message、recovered、created_at、updated_at、terminal_at；`idx_tag_jobs_state_updated(state, updated_at)`；部分唯一索引 `uq_tag_jobs_active_track` 在 `state IN ('preparing','replacing','rolling_back','finalizing')` 上唯一 `track_id`）。**仅建表，业务 API 留给 S4-03。**
- 生成物 `app_database.g.dart` 已重新生成；普通 `dart run build_runner build --delete-conflicting-outputs` 在本机中文路径仍报 AOT 写文件失败，实际使用 `dart run build_runner build --delete-conflicting-outputs --force-jit`（同既有 README 说明）。

### UploadPlatform 合同（B 实现、C 注入）

`lib/src/upload/upload_platform.dart`：

```dart
abstract class UploadPlatform {
  Future<DirProbe> probeDirectory(String path);
  Future<int> freeBytes(String path);
  Future<FileIdentity?> fileIdentity(String path);
  Future<String> sha256File(String path);
  Future<MoveNoReplaceResult> moveNoReplace(String srcPath, String dstPath);
  Future<AudioUploadInspection> inspectUpload(String path);
  Future<String?> knownMusicDirectory();
}
```

- `DirProbe{canonicalPath, driveKind, freeBytes, isReparsePoint?}`；`UploadDriveKind{fixed, removable, remote, unknown}`。`probeDirectory` 需解析 junction/符号链接/映射盘、去掉 `\\?\` 前缀、统一反斜杠；不存在/非目录/无权限分别抛 `UploadPlatformException(notFound/notDirectory/noPermission)`；不得写盘。
- `FileIdentity{volumeSerialHex(16hex), fileIdHex(32hex)}`，`isWellFormed` 校验；返回小写。`sha256File` 必须流式、返回 64 位小写 hex。
- `MoveNoReplaceResult{status, osErrorCode?}`，`MoveNoReplaceStatus{moved, alreadyExists, crossVolume, denied, failed}`（183/80→alreadyExists，17→crossVolume），预期结果不抛异常。
- `AudioUploadInspection{detectedFormat?, extensionMatches, playable, tagsReadable}` + `accepted`；`detectedFormat` 为 `mp3/flac/wav/ape/opus` 小写或 null；`.ogg` 不接受。
- `UploadPlatformException(UploadPlatformError error, {osErrorCode, message})`，消息不得含完整路径/token/标签原文；错误枚举 `notFound, notDirectory, noPermission, invalidPath, ioError, unsupported`。
- 写探测另行注入：`typedef UploadWriteProbe = Future<void> Function(String canonicalPath)`，默认 `defaultUploadWriteProbe`；无需 B 改动。
- 纯 Dart 测试 fake：`test/upload/upload_test_utils.dart` 的 `FakeUploadPlatform`（内存目录/文件/身份/hash/inspection、大小写不敏感键）与 `TestFsUploadPlatform`（真实临时目录 probe，用于默认目录创建测试）、`RecordingWriteProbe`、`testUploadEnvironment()`。C/D 测试可直接复用。

### 目录校验与设置 API（精确签名）

```dart
// 独立校验器（纯只读，可单独单测）
class UploadDirValidator {
  UploadDirValidator({
    required UploadPlatform platform,
    required List<LibraryRoot> roots,
    Map<String, String>? environment,
    UploadWriteProbe? writeProbe,
    int maxCanonicalPathLength = maxUploadCanonicalDirLength, // 180
  });
  Future<UploadDirPlan> validateAndPlan(String rawPath);
}

// LibraryStore（全部走 _serialized，写库操作在事务内）
Future<LibraryRoot?> getRoot(String rootId);
Future<UploadSettingsRecord?> getUploadSettings();
Future<String?> resolveUploadDirPath({
  UploadSettingsRecord? settings,
  UploadPlatform? platform,
  Map<String, String>? environment,
});
Future<UploadDefaultDir?> resolveDefaultUploadDir({
  UploadPlatform? platform,
  Map<String, String>? environment,
});
Future<UploadDirPlan> validateUploadDir(
  String rawPath, {
  UploadPlatform? platform,
  UploadWriteProbe? writeProbe,
  Map<String, String>? environment,
});
Future<UploadDirPlan> saveUploadDir(
  String rawPath, {
  UploadPlatform? platform,
  UploadWriteProbe? writeProbe,
  Map<String, String>? environment,
  DateTime? now,
});
Future<UploadDirPlan> ensureDefaultUploadDir({
  UploadPlatform? platform,
  UploadWriteProbe? writeProbe,
  Map<String, String>? environment,
  DateTime? now,
});
```

- `UploadSettingsRecord{rootId, relDir, createdAt, updatedAt}`；`UploadDefaultDir{path, rootId?, rootPath?, relDir, needsNewRoot}`；`UploadDirPlan{kind?, rootId?, canonicalPath, relativeDir, warnings, error?}`。
- 默认目录：有 `upload_settings` → 用它；无设置 → 最早创建（`created_at, id` 升序）的 `kind='music'` 根下 `Uploads`，没有 music 根则取最早创建的任意根下 `Uploads`；无根 → `knownMusicDirectory()/personal-music/Uploads`，取不到 → `%USERPROFILE%/Music/personal-music/Uploads`，再取不到 → `null`。`resolveUploadDirPath` 有显式设置时只看设置（根不存在→`null`），`resolveDefaultUploadDir` 忽略设置。
- `ensureDefaultUploadDir`：已有设置 → 校验保存路径，绝不创建/回退（失败返回 error plan）；无设置且有根 → 先 probe 根、缺少 `Uploads` 时 Dart 创建、再校验并 upsert 设置；无根 → 创建 `personal-music/Uploads`、校验、插入 kind=upload 根（UUID v4）、写 `root_id + rel_dir=''`。可显式传 `now` 供测试。
- `saveUploadDir`：队列内重新校验；`insideRoot` upsert 设置；`newRoot` 复核重复/嵌套后插入 kind=upload 根与设置（同事务），`created_at` 保留（更新时）。返回 `newRoot` 时 `rootId` 为新建根；`validateUploadDir` 的 `newRoot` plan 的 `rootId` 为 null。嵌套冲突（校验器已拦截，仅防御）抛 `LibraryException(nestedRoot)`。旧根/旧目录不动。
- 警告：`removable`（driveKind removable）、`unc`（driveKind remote 或 canonical 为 UNC）、`cloud`（canonical 等于或在 `OneDrive/OneDriveConsumer/OneDriveCommercial` 环境变量目录下）。

### 上传任务存储 API（精确签名）

```dart
Future<UploadTaskCreateResult> createUploadTask({
  required String requestId,
  required String fileName,
  required int sizeBytes,
  required String sha256,
  required String destinationRootId,
  required String destinationRelDir,
  DateTime? expiresAt,
  String? deviceName,
  DateTime? now,
});
Future<UploadTask?> getUploadTask(String taskId);
Future<UploadTask?> findUploadTaskByRequestId(String requestId);
Future<List<UploadTask>> listUploadTasks({UploadTaskState? state, int? limit});
Future<UploadTask> updateUploadTaskOffset(
  String taskId, {
  required int expectedOffset,
  required int newOffset,
  DateTime? now,
  DateTime? expiresAt,
});
Future<UploadTask> setUploadTaskMerging(
  String taskId, {
  required String targetRelPath,
  DateTime? now,
});
Future<UploadTask> setUploadTaskError(
  String taskId, {
  String? errorCode,
  String? errorMessage,
  DateTime? now,
});
Future<UploadTask> completeUploadTask(
  String taskId, {
  required String resultTrackId,
  DateTime? now,
});
Future<UploadTask> setUploadTaskDuplicate(
  String taskId, {
  required String duplicateOfTrackId,
  DateTime? now,
});
Future<UploadTask> setUploadTaskFailed(
  String taskId, {
  required String errorCode,
  String? errorMessage,
  DateTime? now,
});
Future<UploadTask> abortUploadTask(String taskId, {DateTime? now});
Future<UploadTask> markUploadTaskRecovered(
  String taskId, {
  bool recovered = true,
  DateTime? now,
});
Future<bool> deleteUploadTask(String taskId);
Future<UploadTaskCleanupResult> expireAndPurgeUploadTasks({required DateTime now});
```

- 模型：`UploadSettingsRecord`、`UploadTask`（全部列 + `isTerminal`）、`UploadTaskState{receiving, merging, completed, duplicate, failed, aborted, expired}`（`isTerminal` = 非 receiving/merging）、`UploadTaskCreateResult{task, created}`、`UploadTaskCleanupResult{expiredReceiving, deletedTerminal}`。
- `createUploadTask`：新任务 state=receiving、offset=0、id=UUID v4、`temp_rel_path = <destination_rel_dir>/.personal-music-incoming/<id>.part`（根目录时为 `.personal-music-incoming/<id>.part`）、`expires_at = now+24h`（可显式传，过去时间也允许）。同 requestId 且 fileName/size/sha256 相同返回原任务（`created=false`，不改任何字段）；不同抛 `uploadRequestConflict`。队列+事务+UNIQUE(request_id) 保证并发只建一行。
- `updateUploadTaskOffset`：仅 receiving 且 `offsetBytes == expectedOffset`；要求 `expectedOffset < newOffset <= sizeBytes`；成功后刷新 `updated_at` 与 `expires_at = now+24h`（或显式值）。错误顺序：任务不存在→stateConflict→offsetMismatch→invalidUploadTask。C 应在块已落盘/flush 后调用；DB 失败时文件可能更长，恢复按 DB offset 截断（C 实现）。
- `setUploadTaskMerging`：仅 receiving 且 `offsetBytes == sizeBytes`；`targetRelPath` 必须为安全音频相对路径、位于任务 `destinationRelDir` 下且是该目录的直接文件名（不允许子目录/`.ogg`/临时区/写回前缀）；同一事务写入 state=merging 与 target_rel_path，`expires_at = now+7d`，清空错误字段。
- `setUploadTaskError`：非终态可记录/清空可重试错误，不改 state；receiving 刷新 24h、merging 刷新 7d；终态调用→stateConflict。`setUploadTaskFailed`：receiving/merging→failed，errorCode 非空，过期 7d，清 target 保留；其余→stateConflict。
- `setUploadTaskDuplicate`：receiving/merging→duplicate，需 `duplicateOfTrackId` 在 tracks 中存在；过期 7d。`completeUploadTask`：merging→completed，需 resultTrackId 在 tracks 中存在；已 completed 且同一 track 幂等返回；否则 stateConflict。正常上传请用 `ingestUploadedFile(uploadTaskId: ...)` 在同一事务完成入库+置 completed。
- `abortUploadTask`：仅 receiving→aborted；已 aborted 原样返回（幂等，不改时间）；merging/终态→stateConflict。
- `markUploadTaskRecovered`：任意状态可设/清 recovered 标志，只改 recovered 与 updated_at，不改 state/expires_at/completed_at。
- `deleteUploadTask`：仅终态可删；未知返回 false；receiving/merging→stateConflict。
- `expireAndPurgeUploadTasks`：单事务；按 `created_at, id` 升序扫描，receiving 且 `expires_at <= now` → expired（completed_at=now，updated_at=now，expires_at=now+7d，记入 `expiredReceiving`）；终态且 `expires_at <= now` → 删除（记入 `deletedTerminal`）；merging 永不处理。C 对 `expiredReceiving` 清理 `.part` 文件。
- `listUploadTasks`：`ORDER BY created_at DESC, rowid DESC`；state 过滤可选；limit=null 返回全部（恢复/清理用），非 null 夹到 1..200。D 显示目标目录：`listRoots()/getRoot(task.destinationRootId)` 取 `root.path`，用 `joinUploadDirPath(root.path, task.destinationRelDir)` 拼完整路径（旧任务固定自己的 destination，改设置不影响）。
- 所有 task 方法共用 `_serialized` 与事务；读也串行，能观察到之前入队的写。`_taskState` 遇到未知 state 文本抛 `UploadException(invalidUploadTask)`（未做损坏任务恢复）。时间统一 UTC 秒精度（`now` 入参截断到秒）。

### 入库、去重辅助与扫描（PC9-A）

```dart
Future<IngestUploadedFileResult> ingestUploadedFile({
  required String rootId,
  required String relativePath,
  required AudioMetadata metadata,
  required String contentSha256,
  required int fileSize,
  required int fileMtimeNs,
  FileIdentity? identity,
  String? uploadTaskId,
  DateTime? now,
});
Future<TrackFileState?> getTrackFileState(String trackId);
Future<LibraryTrack?> findPresentTrackByContentHash({required int sizeBytes, required String sha256});
Future<List<TrackContentCandidate>> listContentCandidatesBySize(int sizeBytes);
Future<bool> setTrackContentSha256(String trackId, String sha256);
```

- `IngestUploadedFileResult{track, inserted, metadataChanged, metadataVersion}`；`TrackFileState{track, contentSha256, metadataVersion, volumeSerialHex, fileIdHex}`；`TrackContentCandidate{trackId, rootId, relativePath, fileSize, contentSha256?}`。`LibraryTrack` 不新增字段。
- `ingestUploadedFile`（`_serialized` + 单事务）：校验参数（安全音频相对路径、目标不能是 `.personal-music-incoming`/`.pm-writeback-*` 或 `.ogg`；sha256 64hex 存小写；size/mtime ≥ 0；identity 需 16/32hex，存小写，null 清空两列）；根不存在→`LibraryException(rootNotFound)`。调用 `CoverCache.store(metadata.coverBytes, metadata.coverMime)` 写封面；`title` trim 非空否则文件名去扩展名；sort/search 键按 `sort_keys.dart` 重建。
- 查找现有行：`(root_id, relative_path)` 精确优先，Windows 下大小写不敏感兜底（按 manual_rank,id 取首个）；复用 `id`/`added_at`/`manual_rank`，把 `relative_path/file_name` 更新为目标（大小写变体时保留 track_id），更新全部标签/封面/size/mtime/`is_missing=false`/`missing_at=null`/`updated_at`/`last_seen_at`/`content_sha256`/身份/排序搜索键；**仅当标签（title/artist/album/albumArtist/genre/year/trackNumber/discNumber/durationMs/sampleRate/channels/bitDepth）或封面（relPath/mime/sha256）改变时 `metadata_version + 1`**，否则保持（新行=1）。单独 content hash/size/mtime/identity 变化不增版本。
- 新行：新 UUID、`manual_rank = MAX(manual_rank)+1`、`metadata_version=1`、`added_at=updated_at=last_seen_at=now`；不修改 `library_state.order_revision`、收藏、歌单、队列、最近播放。`now` 可注入（UTC 秒截断）。
- 带 `uploadTaskId`：任务须为 merging 且 `destination_root_id == rootId`、`target_rel_path == relativePath`，或已 completed 且 resultTrackId 相同（幂等）；merging 时同一事务置 completed/result_track_id/completed_at/expires_at=now+7d/updated_at=now 并清错误字段；任何异常整体回滚（包括新写入的 track 行，封面缓存文件可能留作孤儿等待 prune）。
- `getTrackFileState` 只读新列；`findPresentTrackByContentHash` 只查 `is_missing=0 AND content_sha256=? AND file_size=?`，sha 大小写不敏感、非法抛 `invalidUploadTask`；`listContentCandidatesBySize` 返回未缺失同尺寸行（按 manual_rank,id），C 用于流式懒哈希后去重；`setTrackContentSha256(trackId, sha256)` 经队列只回填/更新 `content_sha256`（不改 metadata_version/updated_at，不增版本），未知 id 返回 false，非法 sha 抛 `invalidUploadTask`。
- 扫描新增排除（见偏离 8）与 v7 维护（见偏离 7）；扫描仍只识别 `.mp3/.flac/.wav/.ape/.opus`。

### 导出的辅助函数与常量

- 路径：`normalizeUploadDirPath(String)`、`uploadDirPathKey(String)`、`joinUploadDirPath(rootPath, relDir)`、`isUploadDirPathWithinOrEqual(parent, child)`、`defaultUploadWriteProbe(String)`。
- 任务/路径校验：`isValidUploadRequestId`、`isValidUploadTaskId`、`isValidUploadSha256`、`normalizeUploadSha256`、`isWindowsAbsolutePath`、`isSafeUploadRelativeDir(value, {allowEmpty})`、`isSafeUploadTargetRelPath`、`isSafeUploadDisplayFileName`、`uploadIncomingRelDir(relDir)`、`buildUploadTempRelPath(relDir, taskId)`、`isExcludedUploadMediaPath(relativePath)`、`supportedUploadAudioExtensions`。
- 常量：`uploadIncomingDirName`、`writebackTempFilePrefix`、`maxUploadBytes`（2 GiB）、`maxUploadFileNameLength`（120）、`minUploadRequestIdLength`（8）、`maxUploadRequestIdLength`（64）、`uploadRequestIdPattern`、`maxUploadCanonicalDirLength`（180）、`uploadReceivingTtl`（24h）、`uploadTerminalRetention`（7d）。C 若在 `pm_contract` 另定常量请保持数值一致。
- `pc_core.dart` 新增导出：`src/upload/upload_dir_validation.dart`、`upload_models.dart`、`upload_platform.dart`、`upload_store.dart`。

### 测试与命令（PC9-A）

```powershell
$env:PUB_CACHE = 'D:/toolchains/cache/pub'
Set-Location services/pc_core
dart format lib test
dart analyze
dart run build_runner build --delete-conflicting-outputs --force-jit
dart test -r compact
```

2026-12-28（Windows x64 + Dart 3.14.4 + SQLite 官方 DLL 3.55.0；最终复跑未改 `TEMP`，默认 `TEMP=C:\Users\84574\AppData\Local\Temp`；上传目录相关夹具使用包内 `.dart_tool/pm_test_tmp`）：

- `dart format lib test`：53 文件，0 changed；`dart analyze`：**No issues found!**；`dart test -r compact`：**275 个测试全部通过**（既有 228 项全部保持通过 + 新增/更新 47 项：上传新测试 44 项 + schema 1 项 + migration 2 项）。
- 新测试：`test/upload/upload_dir_validation_test.dart`（12 项：根复用/根自身/子目录/嵌套、junction+映射盘 canonical 比较、newRoot、非法原始路径不 probe、probe 错误映射、写探测失败、盘根/UNC 共享根、系统保护（Windows/Program Files/ProgramData/AppData/用户主目录/Users/回收站/任意盘根级系统目录、自定义 profile）与允许的 Music/Documents/Downloads、祖先根与最深根、180/181 长度、removable/unc/cloud 警告、路径归一化/比较/拼接、全部辅助校验规则）。
- `test/upload/upload_settings_test.dart`（10 项：无平台 StateError；validate 不写库；save insideRoot、设置替换、created_at 保留/updated_at 推进；newRoot 插入 kind=upload 根/UUID/设置、同路径再次保存复用根、旧根保留/不移动不扫描；祖先/非法路径不写库；resolve 默认无根 knownMusicDirectory 与 USERPROFILE 回退、不创建根/目录；music 根优先于更早 upload 根、仅 upload 根取最早；显式设置 vs 默认；ensure 在最早根创建 Uploads 并保存；无根创建 personal-music/Uploads 并登记 upload 根、再次调用不变；USERPROFILE 回退创建；显式设置目录删除后只报 notExists 不回退不重建；无 knownMusicDirectory/USERPROFILE 与创建失败映射）。
- `test/upload/upload_task_store_test.dart`（12 项：create 全字段/temp 路径/24h 过期/时间截断/根目录目标/显式 expiresAt；参数校验与缺根；requestId 幂等（含大写 sha、忽略目录/设备/过期变化）与载荷冲突、并发同 requestId 只建一行；offset 条件推进/越界/错误顺序/非 receiving/并发输家/队列内未 await 顺序与错误不阻塞；merging 目标校验（目录外/子目录/不支持扩展/临时名/反斜杠/绝对/根目录）与原子落库；abort（幂等）/duplicate（receiving、merging、需存在 track）/failed/setError（可重试错误、清空、过期刷新）；completeUploadTask 幂等与 track 校验；仅终态可删；recovered；列表排序/过滤/limit；过期清理（receiving 过期、边界、merging 永不删、终态到期删除、再次调用幂等、7 天后清理）；关闭重开持久化）。
- `test/upload/ingest_upload_test.dart`（8 项：新歌全字段/封面写入/搜索排序/副作用隔离与重复摄入；标题回退与自然数字标题排序；metadata_version 仅在标签/封面变化时 +1、content/size/mtime/identity 变化不增、旧封面 prune 与清除；Windows 大小写路径复用 track_id 稳定 + 缺失行恢复；manual_rank 追加、saveManualOrder 后新歌仍追加、收藏/歌单保留、摄入后扫描不新增不重复且版本/身份不变；非法根/路径/sha/size/identity 不写入；uploadTaskId 同事务完成、completed 幂等、错根/错目标/未 merging 拒绝且不插行、completed 指向其他 track 时整体回滚；dedup 辅助/候选/回填不增版本/缺失排除）。
- `test/upload/upload_scan_test.dart`（2 项：扫描排除 `.personal-music-incoming`（含大小写/嵌套）与 `.pm-writeback-*` 文件/目录，APE/Opus 各大小写仍扫描、`.ogg/.oga` 忽略、稳定 ID 重扫；扫描维护 metadata_version（新行=1、未变不动、重读+1、失败保持）、重读清空 content_sha256/身份、封面单独变化+1、新文件读取失败不插行、缺失标记不改版本/ID）。
- 更新测试：`test/library/schema_test.dart` 升级 v7 断言并新增 1 项新表列/默认/约束/索引/部分唯一索引行为；`test/library/migration_test.dart` 全部夹具改为验证升至 v7（旧列逐行保留），新增 2 项：v1–v6 各自迁移后新列默认/新表空/索引/CHECK/FK，以及 v6→v7 完整保留根/曲目/扫描历史/顺序 revision/播放状态/歌单/收藏/最近并可在迁移库上使用 v7 任务 API。`test/library/library_test_utils.dart` 的 `createLibraryFixture` 增加可选 `uploadPlatform/uploadWriteProbe/uploadEnvironment` 透传。
- 所有新测试使用内存/临时 SQLite、真实临时目录与纯 Dart 假平台/假 reader；真实目录由 `safeTestTempBase()`/`createSafeTestTempDirectory()` 创建在包内 `.dart_tool/pm_test_tmp`（可设 `PM_TEST_TMP` 指定安全可写目录），不依赖系统 `TEMP`，测试结束删除；不访问真实用户曲库、不依赖 Rust/FRB/Flutter。
- **QA 修订（lead 独立复跑，2026-12-28）**：lead 在默认 `TEMP=C:\Users\...\AppData\Local\Temp` 下复跑时，`upload_settings_test.dart` 有 8 项失败（夹具根目录落入生产规则保护的 `AppData` 子树 → `systemProtected`，默认路径 kind 为 null）。**生产保护逻辑未放宽**；修复仅在测试夹具：`createLibraryFixture` 与上传任务持久化用例改用 `createSafeTestTempDirectory()`（默认包内 `.dart_tool/pm_test_tmp`，可用 `PM_TEST_TMP` 覆盖），不再使用 `Directory.systemTemp` 创建会走上传目录校验的目录；保护规则的单测（`upload_dir_validation_test.dart`）保持原样。修订后未改系统 `TEMP` 复跑：format 0 changed、analyze 0 issue、`dart test` 275 项全绿。

### 交接注意（PC9-B / C / D / WB）

- **PC9-B**：实现 7 方法接口即可（写探测不需要 Rust 改动）；`probeDirectory` 必须返回解析后的 canonical（实际盘符大小写、去 `\\?\`，UNC 保留 `\\server\share`）；identity/sha 小写 hex；`moveNoReplace` 返回结构化结果而不是抛 183/17；`inspectUpload` 对不可读文件抛 ioError、内容不符返回 flags；`knownMusicDirectory` 不创建目录。上述数据类/错误枚举都在 `upload_models.dart`。
- **PC9-C**：init 读取 `getUploadSettings()`；无设置时调用 `ensureDefaultUploadDir()`（唯一允许自动创建默认目录的位置；返回 error plan → 409 UPLOAD_DIR_UNAVAILABLE/507 按设计），之后用返回 plan 的 `rootId/relativeDir/canonicalPath` 建任务；已知内容快查 `findPresentTrackByContentHash`；懒查重 `listContentCandidatesBySize(size)` + 平台 `sha256File(root/rel)` + `setTrackContentSha256`；`createUploadTask` 的同 requestId 幂等与冲突已原子处理；chunk 落盘 flush 后 `updateUploadTaskOffset`；complete 校验/选名后 `setUploadTaskMerging(targetRelPath)` 先落库再改名，入库用 `ingestUploadedFile(uploadTaskId: taskId)`（同事务置 completed；失败回滚仍需保留 merging + 最终文件，由恢复重试）；duplicate 用 `setUploadTaskDuplicate`，校验失败 `setUploadTaskFailed`，改名 IO 等可重试错误 `setUploadTaskError`（保持 merging）；启动恢复用 `listUploadTasks()`（limit null 全量）读取状态机，再用 `markUploadTaskRecovered`；过期/终态清理用 `expireAndPurgeUploadTasks(now)` 并按返回删除 `.part`。任务表的临时/目标路径已由 store 校验形状，但根解析、重解析点、边界检查、重名后缀与真实文件操作仍由 C 完成。
- **PC9-D**：设置页显示优先 `resolveUploadDirPath()`（不 probe/不创建；null 时按“未创建/不可用”处理；默认目录未创建时可用返回路径判断/直接显示“首次上传时自动创建”）；更改流程 `validateUploadDir(path)` → 弹层展示 `canonicalPath`、`kind`/`rootId`、`warnings`（removable/unc/cloud）与固定文案 → 确认后 `saveUploadDir(path)`；若返回 `kind == newRoot` 可用 `rootId` 后台 `rescanRoot`；错误按 `plan.error` 映射中文（不落库）。任务列表用 `listUploadTasks(limit: 100)` + `listRoots()/getRoot` 拼目标路径，`UploadTaskState` 映射状态中文，`offsetBytes/sizeBytes` 仅 receiving 有进度含义，`errorCode` 映射失败原因，`completedAt` 作终态时间；动作走 `abortUploadTask`（receiving）、`ingestUploadedFile`/恢复（merging 重新入库由 C 的恢复方法提供）、`deleteUploadTask`（终态清理）；store 没有根删除/重命名 API。
- **WB（S4-03）**：`cover_stage`/`tag_write_jobs` 已按设计建表（含部分唯一索引），无业务 API；`getTrackFileState(trackId)` 提供 `metadata_version`、`content_sha256`、`volume_serial_hex/file_id_hex`；`getTrack/getRoot` 可读普通字段/根路径；扫描已按偏离 7 维护版本/清空哈希与身份；写回成功时需在写回事务中 `metadata_version = base_version + 1`（设计只允许 +1）、更新 `content_sha256` 与 after 身份、必要时更新 `updated_at`，并自行新增 store 方法（`library_store.dart` 在 PC9-A 后仅 WB 任务再改）。


## PC9-C 上传状态机、HTTP 五端点与恢复清理（2026-12-28）

> 状态：Dart/pc_core 侧 PC9-C 已实现并通过本机测试（新增 84 项，当前共 **359 tests** 全绿；pm_contract 18 tests；dart format 0 changed、dart analyze 无 issue）。本包交付 **UploadService**（init/appendChunk/prepareChunk/status/complete/abort/recoverAndCleanup/cleanup）、**PcCoreServer 可注入的上传五端点**（Bearer + 远端私网限制 + 统一错误封套 + 模板日志 + capabilities.upload）、**LibraryStore 两个最小补充方法**、**pm_contract 上传契约/错误码/能力位/限制常量/DTO**。**不包含** Rust/FRB 适配（PC9-B/FRB 任务）、PC 设置与任务列表 UI（PC9-D）、标签写回 HTTP（WB/S4-03）、S3 库/歌单 HTTP 或 App 上传 UI。完整交付/验证/故障结果/偏离见 [PC9-C 证据](../../docs/evidence/2026-12-28-pc9-c-upload-service.md)。

### 交付文件

- 新增：`lib/src/upload/upload_service.dart`（`UploadService`、DTO、文件名净化、异常、锁、恢复/清理）、`test/upload/upload_service_test_utils.dart`（真实临时目录 + 真实文件平台 `RealFsUploadPlatform`）、`test/upload/upload_service_test.dart`、`upload_service_flow_test.dart`、`upload_recovery_test.dart`、`upload_store_repair_test.dart`、`upload_http_test_utils.dart`、`upload_http_test.dart`；本证据文件。
- 修改：`lib/src/server.dart`（注入 UploadService、上传路由、远端地址、错误映射、`/api/info` capabilities）、`lib/src/library/library_store.dart`（`repairUploadTaskOffset`、`updateUploadTaskMergingTarget`，不改 A 方法语义）、`lib/pc_core.dart`（导出 `upload_service.dart`）、`test/info_pair_http_test.dart`（能力位/键集）、`packages/pm_contract/lib/src/{api.dart,error_codes.dart,models.dart,upload.dart}` 与 `pm_contract.dart`、`packages/pm_contract/test/pm_contract_test.dart`、`packages/pm_contract/README.md`、本 README。
- 未改：`apps/pc/**`、`native/rust_core/**`、`scripts/**`、开发记录/开发计划/根 README；未提交 git；未访问真实曲库。

### 核心决定与设计偏离（务必先读）

1. **API 版本与能力位**：按 S2-05 冻结口径（G6）把 `ApiMetadata.apiVersion` 从 `s0-06` 升为 `s2-05`（本次是首个 wire 可见变更）；`ServerCapabilities` 新增可选 `upload`、`tagEdit`（默认 false，`toJson` 始终输出，旧 JSON 缺键按 false 解析）。`PcCoreServer` 仅在注入 `UploadService` 时挂载上传路由并把 `capabilities.upload` 设为 true；未注入时路由 404 NOT_FOUND、upload=false；`tagEdit` 当前恒 false。包版本/serviceVersion 仍为 `0.0.1-s0.6`（发布合规材料未改）。
2. **内容探测与 `.part` 的兼容（重要偏离，lead 已同意）**：PC9-B Rust `inspect_upload(path)` 先按**路径扩展名**做白名单/匹配（`expected_format`），而 FRB `AudioUploadInspection` 不暴露 `reason`；任务临时文件是 `<taskId>.part`，真实适配器下对 temp 调用 `inspectUpload` 会一律返回“扩展名不支持”，服务无法区分扩展名伪影与真实不支持内容。兼容方案（不改 B/FRB）：
   - 仍然先对 `.part` 调用 `inspectUpload(temp)` 并读取 metadata；**只有大小与流式 SHA 已核对通过**且 temp 探测返回结构化的未接受结果（不是抛异常/IO）时才允许继续到 merging；temp 探测抛 IO/notFound 时保持 receiving（500/422）可重试。
   - 若 temp 探测被拒，服务在**目标目录锁**内先选名并 `setUploadTaskMerging(targetRelPath)` 落库、flush 源文件，然后把 `.part` 改名到 **扫描排除的上传临时区** `<incoming>/<taskId>.<最终扩展名>`（不再直接进入音乐目录），对该路径再次 `inspectUpload`；通过后再去重、再 `moveNoReplace` 到最终路径并入库。失败则 `failed` + 删除这个自有检查文件 + 415，**不会产生最终目录里的半成品**。
   - 崩溃窗口（已改名为 `<taskId>.<ext>`、未复检）由 `recoverAndCleanup` 识别同一路径并复检；最终路径已存在但未入库时按最终路径复检，拒绝则不 ingest 并清理自有最终文件（见恢复章）。
   - 因此最终文件只在内容复检通过后才可见；与 LibraryStore 扫描的互斥不依赖 store 队列（扫描跳过 `.personal-music-incoming` 任意段；`.part` 与自检文件均在临时区）。**残留风险**：最终路径复检与入库之间仍有短暂窗口（与设计原顺序相同：先改名后 ingest），并发手动扫描理论上可看到已通过 SHA/大小与内容复检的合法文件；不宣称与扫描事务级互斥。后续若 Rust/FRB 支持扩展名 override/内容 override，可去掉该 fallback，直接按原设计在 temp 上完成探测。
   - 若平台的内容探测本来就接受 `.part`（例如返回内容匹配结果），走**原设计顺序**：temp 探测+metadata → 去重 → 选名/merging → 改名 → 入库；测试覆盖两条路径。
3. **状态/错误语义**：`expired` 任务在 status/chunk/complete/abort 统一返回 **410 UPLOAD_EXPIRED**；`failed` / `aborted` 的 complete、chunk 返回 409 UPLOAD_STATE_CONFLICT（abort 对已 aborted 幂等 200，其他终态 409）；completed/duplicate 的 complete 幂等 200。`UPLOAD_REQUEST_IN_PROGRESS` 已进契约但当前实现用串行锁等待而非返回该码，未发出。
4. **metadata 读取失败**：在 inspect 通过后（或 temp 探测被扩展名伪影拒绝但 metadata 可读）读取 `AudioMetadataReader(temp/target, includeCover:true)` 失败 → `failed`(`UPLOAD_UNSUPPORTED_MEDIA`)+删除临时/自有最终文件+415（不进入媒体库）。`inspectUpload` 抛异常/IO 则保持 receiving（或 merging）并返回 500 UPLOAD_IO_ERROR，可重试。`inspection` 结构化未接受 → 走上面的兼容/失败路径。
5. **外部占用**：目标路径已存在且内容匹配但**我们的 temp/检查文件仍存在**时，视为外部文件，不删除/不占用，改为重选后缀（`stem (1).ext`…`stem (99).ext`）并入库；只有“目标存在、内容匹配且我们的源文件已不存在”才视为此前改名成功，直接 completed/duplicate/ingest（已有 track 行→completed；命中其他未缺失 track 内容→删除该自有最终文件后 duplicate；否则 ingest）。目标存在但内容不符/为链接或目录时从不覆盖/删除外部文件。
6. **目标路径长度**：展示名 ≤120（UTF-16 码元）；最终绝对路径（canonical 目标目录 + 1 + 文件名）上限 **259** 字符（Windows MAX_PATH 去掉终止 NUL，不截断；`UploadLimits.maxFinalPathLength`）。超限 init 返回 400 UPLOAD_INVALID_FILE_NAME，后缀追加时超限视为无可用目标名（failed）。
7. **锁/并发**：UploadService 内按 taskId 与目标目录（rootId + 小写 relDir）使用异步键控互斥（`_KeyedMutex`）。所有路径先取 task 锁再取目录锁（complete/merging 恢复/合并写）；chunk/status/abort 仅 task 锁；init 不取锁（store 的 requestId 唯一事务兜底）；recoverAndCleanup/cleanup 串行使用 recovery 锁，再逐任务取锁。目录锁覆盖选名、去重（惰性哈希/回填）、改名、入库；不同任务同目录串行，不同目录可并行。锁只在进程内有效；store 自身另有串行写队列，服务不在持锁时反向等待别的 service 锁。`beforeIngest` 等测试钩子只由测试注入，不在生产使用。
8. **去重顺序**：在 temp 探测通过的原设计路径中按 §6.1：已知 hash 查询 → 同 size 未缺失候选惰性流式 SHA + 回填 → 再选名/改名；temp 被扩展名伪影拒绝的兼容路径中，在检查文件内容复检通过后、最终改名之前做同样去重，因此不会产生重复最终文件。
9. **`status` 线字段**：`status`（upload/duplicate）、`taskId/state/offsetBytes/sizeBytes/sha256/fileName/expiresAt/recovered` 必有；`finalName` 有 `targetRelPath` 时给出；`trackId` = `resultTrackId ?? duplicateOfTrackId`；`duplicate` 为 `duplicateOfTrackId` 字符串（与 `trackId` 对 duplicate 任务相同，兼容“duplicate 任务返回 trackId”）；`error` 为 `{code,message}`（message 为安全固定文案）。`expiresAt` 输出无毫秒 UTC ISO8601；`recovered` 为布尔。init 201/重放 200 固定 10 字段形状（status/taskId/state/chunkSize/offsetBytes/sizeBytes/sha256/fileName/expiresAt）。
10. **init 顺序**：校验 requestId/size/sha/fileName → 读 upload_settings（无设置调用 `ensureDefaultUploadDir`；唯一自动创建默认目录处；root 缺失/relDir 不安全 → 409）→ requestId 幂等（同 fileName 净化值/size/sha 返回现状 200；不同负载 409 UPLOAD_REQUEST_CONFLICT；不新建）→ 已知内容快查（200 duplicate，不建任务/临时目录）→ 解析并校验目标根/目录（逐段 probe、canonical 相等、非重解析点；显式设置目录被删/被替换 → 409 UPLOAD_DIR_UNAVAILABLE，不回退默认）→ 最终路径长度 → 空间预检（`freeBytes >= size + 64 MiB` → 否则 507，不消耗 requestId）→ 确保 `.personal-music-incoming` 为普通目录（缺失用 dart:io 创建；文件/重解析点/canonical 不符 → 409）→ `createUploadTask`（state receiving/offset 0/temp_rel_path/expires=now+24h）→ 201。重放/已知重复时不做目标目录探测；显式设置 root 缺失会在幂等检查前失败（按 lead 指定顺序）。
11. **chunk 顺序与修复**：认证 → Content-Length 缺失 411 → 长度 0/>4 MiB 413 → offset 解析失败 400 → `prepareChunk`（任务 404、过期 410、非 receiving 409、offset 不符 416 带 `Upload-Offset`/`Upload-Expires`、越界 413）→ 读取有界 body（实际字节必须等于 Content-Length，否则 400）→ `appendChunk` 在 task 锁内重验、检查根/目录/incoming/临时路径安全、空间（`freeBytes >= size-offset + 64 MiB`，否则 507 不推进）→ 打开 `.part`（append；长度 < DB offset 时先 `repairUploadTaskOffset` 回退并返回 416；长度 > DB offset 时先截断到 DB offset）→ 写入、flush、关闭 → `updateUploadTaskOffset(expectedOffset, newOffset)`。写后 DB 失败返回 500，文件可能超前，恢复按 DB offset 截断。
12. **恢复/清理补充**：`recoverAndCleanup` 先 `expireAndPurgeUploadTasks`（删除过期 receiving 与到期终态行的自有 `.part`/自检文件）→ 逐 receiving/merging 任务收敛（见下）→ 清理终态残留自有文件与孤儿文件。`cleanup` 只做过期/终态文件与孤儿清理，不收敛 merging。孤儿识别仅限已知任务/设置/根目录下的 incoming 目录中，名字严格匹配小写 UUIDv4 + `.part` 或 UUIDv4 + 允许音频扩展名的自检文件，且无对应非终态任务、mtime 超过 24h；不递归、不跟随链接/重解析点、不删除其他文件。已知 incoming 目录由所有任务目标、当前 upload_settings 与每个根目录的 root 级 incoming 推导（旧任务行/设置都被清理后，无法再发现未知子目录中的遗留文件，属已知限制）。
13. **恢复 receiving**：文件长于 DB offset → 截断（不再推进 offset）；短于 → `repairUploadTaskOffset(offsetBytes:file长度, expiresAt: 保留原值)`；文件不存在 → offset 归 0；临时路径无效/根缺失/重解析点 → 不改文件、记录 error（UPLOAD_DIR_UNAVAILABLE 或 UPLOAD_IO_ERROR）并跳过，下次恢复可重试。文件截断/读取失败记录错误并保留任务（非终态）。
14. **恢复 merging**：源可以是 `.part` 或兼容检查文件 `<taskId>.<ext>`（二者同时存在视为不一致、保留并报错）。目标不存在 + 源有效 → 校验大小/SHA/内容/标签后选名/改名/入库；目标存在且内容匹配 + 源不存在 → 已有 track 行则 completed，命中其他未缺失内容则删除自有最终文件并 duplicate，否则复检/读标签后 ingest（已有 row 时不重复插入）；目标存在（内容不符或源仍存在）→ 校验源、重选后缀、更新 merging 目标、改名/入库；目标存在不符且来源不存在 → failed（保留外部文件）；目标与来源都不存在 → failed；内容/SHA/探测/标签失败 → failed + 清理自有来源文件；IO/改名拒绝 → 保持 merging + error 可重试；跨卷 → failed + 清理来源。终态任务不被恢复改写（仅清理其残留自有文件）；merging 永不自动过期/删除。
15. **新 store API**：
    - `Future<UploadTask> LibraryStore.repairUploadTaskOffset(String taskId, {required int offsetBytes, DateTime? now, DateTime? expiresAt})`：仅 receiving；0 ≤ offsetBytes ≤ 当前 offset 且 ≤ size（只降不升）；刷新 updated_at/expires_at（默认 now+24h；恢复传原 expiresAt 保持 TTL）。
    - `Future<UploadTask> LibraryStore.updateUploadTaskMergingTarget(String taskId, {required String targetRelPath, DateTime? now})`：仅 merging；目标必须是 destination 目录直接子文件名、安全音频路径；更新 target_rel_path、清 error、expires=now+7d。
    - A 既有方法语义不变；恢复/重试所需的 merging 目标更新与 offset 回退由以上最小补充承担。

### UploadService 公共 API（`package:pc_core/pc_core.dart`）

````dart
class UploadService {
  UploadService({
    required LibraryStore store,
    required UploadPlatform platform,
    required AudioMetadataReader metadataReader,
    UploadWriteProbe? writeProbe,        // 默认 defaultUploadWriteProbe
    DateTime Function()? clock,          // 可注入时钟
    UploadServiceHooks? hooks,           // 仅测试故障注入
    void Function(String message)? logSink,
  });
  Future<UploadInitResult> init(UploadInitRequest request);
  Future<UploadChunkTicket> prepareChunk(String taskId, {required int offset, required int length});
  Future<UploadChunkResult> appendChunk(String taskId, int offset, List<int> bytes);
  Future<UploadStatusResult> status(String taskId);
  Future<UploadCompleteResult> complete(String taskId);
  Future<UploadAbortResult> abort(String taskId);
  Future<UploadCleanupSummary> recoverAndCleanup();
  Future<UploadCleanupSummary> cleanup();
}
````

- `UploadInitResult`：`status` upload/duplicate、`task?`、`trackId?`、`created`（201/200）。
- `UploadChunkTicket`：taskId/offset/length；`UploadChunkResult` 暴露 task/offsetBytes/state/expiresAt。
- `UploadCompleteResult`：`status` completed/duplicate、`taskId`、`trackId`、`fileName`、`finalName?`。
- `UploadAbortResult`：taskId/state。
- `UploadCleanupSummary`：`expiredReceiving`、`deletedTerminalTasks`、`recoveredReceiving`、`recoveredMerging`、`failedTasks`、`skippedTasks`、`deletedTempFiles`、`deletedOrphanParts`、`issues`（`UploadCleanupIssue{operation, code, message, taskId?}`，无路径）。重复调用不改文件/终态行；receiving/merging 仍会被再次核对（计数为处理数）。
- 异常：`UploadServiceException(statusCode, code, message, {headers})`（`statusCode` 直接映射 HTTP；`headers` 用于 416 的 `upload-offset/upload-expires`）；服务内部把 store 的 `UploadException` 映射为 404/409/416/400 等；消息不含完整路径、token、原始标签；未知异常统一 500。
- 导出辅助：`sanitizeUploadFileName(String)` → `SanitizedUploadFileName{name?, stem?, extension?, error?}`（`invalidName` / `unsupportedMedia`）、`formatUploadTimestamp(DateTime)`、`uploadChunkSize`、`uploadMaxInitBodyBytes`、`uploadSpaceSafetyMarginBytes`、`uploadMaxSuffixAttempts`、`uploadMaxFinalPathLength`；`UploadServiceHooks{beforeChunkOffsetUpdate, beforeIngest}`（测试故障注入）、`UploadCleanupSummary/Issue`。

### 文件名校验（§5.4）

NFC → 在 `/` 与 `\` 上取最后一段（basename；空/`.`/`..` 拒绝）→ Windows 非法字符 `<>:"|?*`（以及路径分隔符）与控制字符替换 `_` → 反复去掉末尾点/空格 → 对（首个点前的）保留设备名 CON/PRN/AUX/NUL/COM1–9/LPT1–9（大小写不敏感、带扩展名/多点形式）前缀 `_` → 扩展名转小写且必须在 mp3/flac/wav/ape/opus（`.ogg` 及其他 415）→ 展示名长度 ≤120（否则 400）→ 最终绝对路径 ≤259（否则 400）。不截断。路径穿越原材料取 basename 后合法化；最终路径由 root canonical + destination_rel_dir + NFC 文件名构成，写前再次验证父目录仍是任务目标目录、路径在根内、临时区非重解析点。

### HTTP 契约（PcCoreServer 集成）

构造：`PcCoreServer({required config, logSink, now, UploadService? uploadService, UploadRemoteAddressResolver? uploadRemoteAddressResolver})`。`start()` 在监听前调用注入服务的 `recoverAndCleanup()`。未注入时上传路由不注册（404 NOT_FOUND，模板 `<unmatched>`）。

| 方法/路径 | 鉴权 | 成功响应 |
| --- | --- | --- |
| `POST /api/upload/init` | Bearer + 远端允许表 | 201 `{status:"upload",taskId,state:"receiving",chunkSize:4194304,offsetBytes:0,sizeBytes,sha256,fileName,expiresAt}`；请求重放 200 同形（当前 offset/state）；已知内容 200 `{status:"duplicate",trackId}` |
| `PUT /api/upload/<taskId>/chunk?offset=N` | Bearer + 远端允许表 | 原始字节，必须 Content-Length，长度 1..4194304，offset 必须等于当前 offsetBytes；200 `{taskId,offsetBytes,state:"receiving"}` |
| `GET /api/upload/<taskId>/status` | Bearer + 远端允许表 | 200 `{status,taskId,state,offsetBytes,sizeBytes,sha256,fileName,finalName?,trackId?,duplicate?,error?{code,message},expiresAt,recovered}` |
| `POST /api/upload/<taskId>/complete` | Bearer + 远端允许表 | 空 body 或 `{}`；200 `{status:"completed",taskId,trackId,fileName,finalName}` 或 `{status:"duplicate",taskId,trackId}`；同步完成校验/去重/改名/入库；completed/duplicate 幂等 |
| `POST /api/upload/<taskId>/abort` | Bearer + 远端允许表 | 仅 receiving 可中止；200 `{taskId,state:"aborted"}`；已 aborted 幂等 |

- **鉴权**：先验证 Bearer（缺失/非法/未知 → 401 UNAUTHORIZED + `WWW-Authenticate: Bearer`，不泄露任务存在）；POST `/api/pair` 与 GET `/api/info` 仍免鉴权。
- **远端限制**：默认取 shelf_io 的 `connection_info.remoteAddress`；仅回环/私网/链路本地 IPv4（127/8、10/8、172.16/12、192.168/16、169.254/16）与 IPv6（::1、fc00::/7、fe80::/10、IPv4-mapped 按内嵌 IPv4）允许，否则 403 UPLOAD_FORBIDDEN_REMOTE。context 无地址时若 bind host 是 loopback（默认 127.0.0.1/localhost/::1/127.*）允许，否则拒绝；可用构造参数 `UploadRemoteAddressResolver` 在测试/自定义宿主注入地址（`isAllowedUploadRemoteAddress(InternetAddress)` 公开可测）。
- **请求体限制**：init JSON ≤16 KiB（超限 413，读完丢弃有界内容）；chunk 必须 Content-Length（缺失 411；长度 0 或 >4 MiB 413，响应前只丢弃有界内容，不缓冲无界 body）；complete body ≤16 KiB 且须为空或 JSON 对象（否则 400）；abort 丢弃少量 body。
- **错误封套/状态码**：400 INVALID_REQUEST / UPLOAD_INVALID_FILE_NAME；401 UNAUTHORIZED；403 UPLOAD_FORBIDDEN_REMOTE；404 UPLOAD_NOT_FOUND；409 UPLOAD_REQUEST_CONFLICT / UPLOAD_STATE_CONFLICT / UPLOAD_DIR_UNAVAILABLE / UPLOAD_INCOMPLETE（/ UPLOAD_REQUEST_IN_PROGRESS 未发出）；410 UPLOAD_EXPIRED；411 LENGTH_REQUIRED；413 PAYLOAD_TOO_LARGE；415 UPLOAD_UNSUPPORTED_MEDIA；416 UPLOAD_OFFSET_MISMATCH（+ `Upload-Offset`、`Upload-Expires` 响应头）；422 UPLOAD_CHECKSUM_MISMATCH；500 UPLOAD_IO_ERROR / INTERNAL_ERROR；507 UPLOAD_INSUFFICIENT_SPACE；错误方法 405 METHOD_NOT_ALLOWED + `Allow`。
- **日志**：仅 `method + 路由模板 + status + ms`；模板为 `/api/upload/init`、`/api/upload/<taskId>/chunk`、`/api/upload/<taskId>/status`、`/api/upload/<taskId>/complete`、`/api/upload/<taskId>/abort`；不记录真实 taskId、文件名、offset 查询值、请求体、token、路径或异常文本。上传错误响应不含路径/token/原始标签；`error.message` 为固定安全文案。
- **`GET /api/info`**：`capabilities` 增加 `upload`（注入上传服务才 true）与 `tagEdit`（false）；`apiVersion=s2-05`；`trackCount` 仍为启动时探针媒体快照数（库/歌单 HTTP 由 S3-02 负责）。未注入时响应键集也含 `upload:false,tagEdit:false`（旧客户端忽略未知键）。

### 测试与命令（PC9-C）

````powershell
$env:PUB_CACHE = 'D:\toolchains\cache\pub'
Set-Location services\pc_core
dart format lib test
dart analyze
dart test -r compact
Set-Location ..\..\packages\pm_contract
dart format lib test; dart analyze; dart test -r compact
````

2026-12-28（Windows x64 + Dart 3.14.4；最终复跑默认 TEMP，夹具使用包内 `.dart_tool/pm_test_tmp`）：

- `dart format lib test`：0 changed；`dart analyze`：**No issues found!**；`dart test -r compact`：**+359: All tests passed!**（既有 275 项全部通过 + 新增 84 项；本机约 7 秒测试执行）。
- 新增：`test/upload/upload_service_test.dart`（13 项：init/默认目录/文件名净化与拒绝/requestId 大小写与冲突/主流程入库字段/封面/身份/manual_rank/重复幂等/不完整/校验和不符与大小缺失/不支持内容与 metadata 失败/inspect IO 可重试/内容探测接受 temp 的设计顺序去重）；`upload_service_flow_test.dart`（30 项：chunk 416 头/413/404/409/410/507/写后 DB 失败截断/文件短修复/并发同任务与不同任务/incoming 或 root 被文件替换；去重（已知内容、两个任务同内容、惰性候选匹配/不同内容/不可读/仅缺失行）；目标命名（base+(1)→(2)、大小写与 NFC/NFD、99 耗尽、外部抢占 183 重试、denied 保持 merging 并恢复、跨卷 failed、改名后入库失败恢复、并发同内容/同名）；abort/status（幂等、合并态与完成态冲突、过期 410+清理、字段、root 消失 status 仍返回）；`upload_recovery_test.dart`（22 项：receiving 长短/缺失/过期/root 不可用/reparse 跳过与恢复；merging 目标缺失+temp、目标已匹配、已有 track、外部占用+temp 或 temp 缺失、目标/临时都缺、duplicate 内容、崩溃在自检文件阶段、自检拒绝、merging 不过期；清理终态自有文件、7d 行清理、孤儿 .part/自检文件 24h、活跃/非 UUID/大写/目录保留、reparse 跳过）；`upload_store_repair_test.dart`（2 项：两个新增 store API 的成功/边界/状态与错误）；`upload_http_test.dart`（17 项：五端点 401 与 WWW-Authenticate、远端 403/私网允许/地址分类、不同 server token 隔离、info capabilities（注入/未注入、404）、真实 HTTP init→chunk→status→complete→stream/info、重放与冲突、已知重复、init 校验/413/507、411/413/416 头/400/404、409/410、abort 幂等与冲突、422/415/failed 态、400 JSON/目录失效、405 Allow 与日志模板脱敏、start() 启动恢复）。
- 更新：`test/info_pair_http_test.dart`（新增 capabilities `upload:false/tagEdit:false` 与键集）；`packages/pm_contract/test/pm_contract_test.dart`（18 项：原有 14 项更新 + ApiPaths 上传路径/编码、上传错误码、capabilities 新键/旧 JSON 缺省/非法类型、apiVersion s2-05、UploadLimits 数值、UploadInitRequest 解析/拒绝，新增 4 项）。
- 测试使用真实临时 SQLite（内存或临时文件）、真实临时目录与真实文件 `RealFsUploadPlatform`（真实 probe/sha256/move/inspect 但 .part 扩展名语义仿 Rust；`moveOverride`、`inspectOverride`、故障钩子注入异常/抢占/跨卷）；测试夹具在 `test/upload/upload_service_test_utils.dart`、`upload_http_test_utils.dart`；不依赖 Rust/FRB/Flutter，不访问真实曲库，目录校验/测试临时目录沿用 PC9-A 的 `safeTestTempBase()`（默认 `.dart_tool/pm_test_tmp`；可设 `PM_TEST_TMP`）。

### 未验证 / 限制

- **无真实 Rust/FRB**：测试平台仿制 `.part` 扩展名拒绝与真实文件操作；未用 PC9-B 的 `FrbUploadPlatform` 跑真实完整上传/探测；`AudioUploadInspection` 的 reason 丢弃是兼容方案存在的原因，若后续 FRB 适配器变更，需要复核本 fallback 是否触发/是否可移除。真实 Rust `inspect_upload` 对真实音频的内容/容器/标签判断由 PC9-B 单测覆盖，本任务未集成复跑。
- **无真实手机/网络**：未验证 App 上传 UI、断点重传、真机 LAN、防火墙、慢客户端/大文件 2 GiB；chunk 4 MiB 上界以实际 HTTP 大块（4 MiB+1）测试，未做长时间/多 GB 压测；未验证超大 JSON/请求体连接复用。
- **未真实杀进程**：崩溃恢复用小段/完整文件、构造 DB+磁盘现场与测试钩子模拟；未在 Windows 进程被强杀后重启复跑；数据库磁盘满/损坏、并发多进程访问未注入（仅单进程 store 队列 + 内存/临时 SQLite）；真实 ACL/只读/共享冲突未实测（平台故障用注入/异常模拟）。
- **并发扫描互斥**：如偏离 2 所述，最终文件可见后到 ingest 之间没有与手动 rescan 的事务级互斥（设计原顺序同样存在）；利用扫描排除临时区保证复核前不可见。`recoverAndCleanup` 在服务 start 与手动调用时执行，未新增常驻定时器；清理触发仅在 start、显式 cleanup、终态时由服务自身执行（没有“任务列表打开”通知，PC9-D 可在打开列表时调用 `cleanup()`）。
- **HTTP 宿主**：上传仅通过 `PcCoreServer` 可注入方式集成；`apps/pc` 尚未启动 HTTP（S3-02）；`trackCount` 未切到曲库行数；未新增库/歌单/封面端点；目标根/目录由设置决定，未提供 HTTP 目录修改接口。
- **已知边界**：`UploadPlatform.moveNoReplace` 无法避免 TOCTOU；写入/读取临时文件用 dart:io 路径操作，不是 OpenReparsePoint 级防重解析（用 probe/canonical/逐段校验 + 不跟随链接的清理）；目标根若本身是 junction，PC9-B probe 会报 `isReparsePoint` 并被拒（fail-closed）；`upload_settings` 显式目录失效不回退默认；`cleanup` 只发现由任务/设置/根推导的 incoming 目录，无法清理完全失去引用且无任务行的旧子目录孤儿；自检文件名 `<uuid>.<ext>` 是本任务新增的自有临时命名（仍在扫描排除区），与设计 `.part` 命名并列；`uploadMaxFinalPathLength=259` 为本实现冻结值（`UploadLimits` 同步），未在超长路径真机验证。
- **未跑**：S2-04 3000 首性能基线工具未复跑（上传新增路径未量化）；真实 Windows ACL/共享冲突/跨卷/云同步目录上传未验证。

### 交接（PC9-D / FRB / S3-02 / WB）

- **PC9-D**：任务/设置读取仍用 PC9-A store API；状态显示建议映射 `listUploadTasks` 的 `UploadTask`（错误码用本 README/契约表）；仅 receiving 可 `abort`；merging 任务“重新入库”可调用注入的 `UploadService.complete(taskId)`（会按恢复流程收敛，或调用 `recoverAndCleanup()` 收敛全部后重读）；终态清理可调用 `cleanup()` 后刷新列表（`deleteUploadTask` 只允许终态）；能力位显示以 `/api/info` 的 `capabilities.upload` 为准；设置页不需要知道自检文件。
- **FRB**：`inspectUpload` 目前按路径扩展名；本兼容方案不需要改 FRB 即可工作。若未来给 Rust `inspect_upload` 增加显式期望扩展名/忽略扩展名参数或让适配器支持 `.part` 内容探测，请同步通知 pc_core 收紧 fallback（例如仅在 temp 探测接受时走原设计，或直接比较 `detectedFormat` 与 task 扩展名）；`FileIdentity` 必须 16/32 小写 hex 或 null；`sha256File` 必须流式。
- **S3-02**：在 `apps/pc` 内嵌 `PcCoreServer` 时注入已组装好的 `UploadService`（`LibraryStore.open(..., uploadPlatform: FrbUploadPlatform(), ...)` + `AudioMetadataReader` + `UploadWriteProbe`）；`start()` 会自动 `recoverAndCleanup()`（重复调用幂等）；上传路由与现有 info/pair/stream 共用同一 server/端口；远端地址策略用默认 shelf_io `connection_info`（绑定 0.0.0.0 时仅私网/链路本地可上传）；恢复顺序建议 `LibraryStore.open` → `UploadService.recoverAndCleanup` → 允许 HTTP/扫描；token 仍仅内存，PC 重启后需重新配对，任务/临时文件保留。
- **WB（S4-03）**：写回成功后更新 `content_sha256`/身份/版本，与上传懒查重/回填共享同一列；`cleanup` 不删除任何 tracks/媒体文件。

## WB-A 标签写回服务：平台接口、状态机、恢复与封面暂存（2026-12-28）

本章实现设计 §5（tag write-back design）的 Dart 侧全部服务逻辑：`lib/src/tags/`（模型/异常、平台抽象、存储会话、`TagWriteService`）。不使用真实曲库/真实音频文件；文件原语和 lofty 由注入的 `TagWritePlatform` 提供，测试用真实临时文件 + 假平台。`apps/pc`、`native/rust_core`、`upload/*` 业务文件、HTTP 与 UI 未改。

### 交付文件

- `lib/src/tags/tag_write_models.dart`：字段白名单/三态规范化、请求/快照/能力/结果 DTO、异常、稳定错误码、指纹/字段 JSON。
- `lib/src/tags/tag_write_platform.dart`：`TagWritePlatform` 抽象 + `TagWritePlatformException`。
- `lib/src/tags/tag_write_storage.dart`：`TagWriteStoreSession`（直接读写 tag 表/tracks/cover_stage、原子认领 stage、条件提交 finalizing、终态清理、封面缓存物化）。
- `lib/src/tags/tag_write_service.dart`：`TagWriteService`（apply 状态机、recover、封面暂存、清理、路径/指纹/身份校验）。
- `lib/src/library/library_store.dart`：只新增 `runExclusive<T>(Future<T> Function(TagWriteStoreSession))`（11 行方法 + 1 行 import，保留 PC9-C 的 `repairUploadTaskOffset`/`updateUploadTaskMergingTarget` 等方法）。
- `lib/pc_core.dart`：导出 4 个 tags 文件。
- `test/tags/`：`tag_write_test_utils.dart` + 5 个测试文件（106 项）。
- 文档：本章 + `docs/evidence/2026-12-28-wb-a-tag-service.md`。

### 实现决策与设计偏离（集成前必读）

1. **全局串行而非按 track 并行**：`apply` 从读版本/原文件指纹到 DB 提交和清理全程持有 `LibraryStore` 写队列（`runExclusive` → `_serialized`）。扫描/入库/上传写入因此不能与写回交错；不同曲目也先串行（设计允许“图简单先全局串行”）。`editSnapshot` 不持写队列：一次 `getTrackFileState` 读字段+版本，再单独读 capabilities。
2. **校验顺序**：请求形状/字段 → requestId 查重（幂等先于当前状态校验，故已完成任务的 stage 已删也能重放）→ 同曲目未决任务恢复/TRACK_BUSY → 新请求的 stage 校验（存在/未过期/未认领/文件哈希）→ 412（附最新快照）→ 路径边界 → 能力 → 文件指纹 → 空间/同卷 → 原文件哈希 → 原子插入 job + 认领 stage。设计 §5.3 第 1 步的“track 可写能力”实际在 412 之后才查，以便 412 总能返回带真实能力的快照。
3. **新增异常/API**：增加了 `TagWriteNotFoundException`（`TRACK_NOT_FOUND`，HTTP 应为 404）、`cleanupTerminalJobs({DateTime? now})`、`TagWriteResult { snapshot, replayed }`、`TagWriteService.jobIdGenerator`（测试固定 jobId 用）、新的 409 冲突码 `COVER_STAGE_IN_USE`（stage 已被其他 job 认领）。设计给出的 5 类异常均保留；`TagWriteConflictException` 另有可选 `reason`（例如 `ENCODING_SUSPECTED`/`FIELD_NOT_WRITABLE:artist`）。
4. **stage 生命周期**：预替换失败（写 temp/回读/替换前复核失败）**释放** stage（`claimed_by_job_id=NULL`，可在 TTL 内复用）；进入 ReplaceFileW 后的终态失败/rolled_back/completed **删除**本 job 认领的 stage 行与文件。stage 与 job 在同一 SQLite 事务里“插入 job + 条件认领 stage”，claim 失败整事务回滚；不会出现 job 未建却 stage 已被认领。
5. **preparing 且目标已==written**：正常 apply 在 ReplaceFileW 之前必然已持久化 `replacing` + `written_sha256`，因此该状态只会来自异常/旧 journal。恢复时仅当 journal 里已有 `written_sha256` 且目标哈希匹配、backup 匹配原始时才先把 job 置 `replacing` 再前滚；否则按“未知目标 + 原 backup”回滚，无有效 backup 标 ambiguous。**不会把任意新目标内容当成 written 接受**。
6. **replacing 且目标==written**：backup 不存在也允许前滚（target 已完整验证）；若 backup 存在但不等同原始哈希/身份，则在前滚 DB 提交前标 ambiguous，不删任何文件。目标未知/缺失 + 有效原 backup → 立即置 `rolling_back` 并回滚；无有效 backup → 保留 target/backup/temp 全部文件、回 `replacing` + ambiguous。
7. **清理前验证**：completed 前重新流式校验 target hash（+ 若记录则最终身份）、先验证 backup 是否原始，再删 temp/backup/stage。backup 只有哈希（+记录的身份）证明等于原始才删；未知/篡改 backup 永远保留。completed 前 stage 清理失败也会保持 `finalizing` + ambiguous（strict），不把未清理干净的任务报成功。
8. **终态自动清理**：`completed/rolled_back/failed` 行只清理 own temp、经原始证明的 backup、本 job 认领的 stage；不动 target/tracks。对 `failed/rolled_back` 也清理“已验证为原始”的 backup（比 §5.4 表的字面稍宽，但满足“不可证明不删”的安全前提）。终端行保留 7 天（按 `terminal_at`，缺失时 `updated_at`），由 `recover`/`cleanupTerminalJobs` 删除；非终态行绝不按时间删除。
9. **路径安全（P2-3）**：journal 只存 root_id + root 相对 posix target + 由 jobId 派生的 `.pm-writeback-<jobId>.tmp/.bak`；恢复/apply 都重新查 root，`probeDirectory` 取 canonical root/parent，要求 `canonicalParent == canonicalRoot/相对目录` 且在 canonical root 内；root 或 parent 的 `isReparsePoint` 为真即拒绝（比“解析后仍等于预期”更严格，junction 根也只能 fail-closed）；target/temp/backup 若本身是链接拒绝操作。任一校验失败：非终态只写 `error_code=RECOVERY_AMBIGUOUS`，不移动/删除任何文件；终态跳过文件操作。
10. **同卷（P2-1）**：apply 前用 parent 目录与 target 的 `fileIdentity` 卷序列号比较；不同卷抛 `CROSS_VOLUME`（在创建 job/temp 之前）。若平台暂时取不到身份，则依赖“temp/backup 必与 target 同目录”的结构保证；不依赖 ReplaceFileW 返回 17/1175。
11. **身份（P3-1）**：按设计 §5.3 第 4 步，DB 已记录身份时比较实时 `FILE_ID_INFO`，无身份时用 size/mtime 降级；§5.3 第 7 步（替换前）始终再比 preflight 记录的原身份/大小/mtime。前滚 completed 前用 journal 的 `final_*` 身份比对；回滚完成前用 `original_*` 身份比对；无身份文件系统退化为内容哈希。身份不符保持 finalizing/replacing 或 rolling_back + ambiguous，不清理 backup。
12. **字段值不做隐式裁剪**：title/artist/album/genre 精确写入请求值（仅拒绝空/纯空白/控制字符/超长），因此 title 前后空格会保留在文件与 DB；现有扫描 `_resolveTitle` 会 trim title，带前后空格的 title 在下一次真实扫描后可能触发 metadata_version+1。HTTP/UI 应在提交前 trim title（本任务不改扫描/契约）。

### 公共 API（精确签名）

```dart
class TagWriteService {
  TagWriteService({
    required LibraryStore store,
    required TagWritePlatform platform,
    required String coverStageDir,
    DateTime Function()? clock,
    String Function()? jobIdGenerator, // 测试/注入用，默认 UUIDv4
  });
  final String coverStageDir; // 规范化绝对路径
  Future<TrackEditSnapshot> editSnapshot(String trackId);
  Future<TagWriteResult> apply(TagWriteRequest request);
  Future<CoverStageInfo> stageCover(Uint8List bytes, String contentType);
  Future<void> recover();
  Future<void> cleanupCoverStages();
  Future<int> cleanupTerminalJobs({DateTime? now});
}
```

- `TagWriteRequest { requestId, trackId, baseVersion, Map<String,String?> fields, TagCoverAction coverAction = keep, String? coverStageId }`。fields 三态：缺 key=不改、null=清空、值为规范文本（year 1000..9999、trackNumber 1..9999，均无前导零）。
- `TagWriteResult { TrackEditSnapshot snapshot; bool replayed }`；`replayed` 仅在命中已完成 job 的重放时为 true。
- `TrackEditSnapshot { trackId, metadataVersion, fields{title/artist/album/genre/year/trackNumber}, coverSha256, capabilities }`。
- `TagCapabilities`（别名 `TagCapabilitiesView`）：`readable/writable/playable/format/reason/encodingStatus/encodingSuspiciousFrames/coverWritable/coverReason/fields`；编码状态字符串按 WB-B 传递（如 `clean`/`suspected_gbk`/`invalid_utf8`/`unknown`/`unverified`），服务不二次解释。
- `CoverStageInfo { stageId, sha256, mime='image/jpeg', sizeBytes, expiresAt }`。
- 平台：`TagWritePlatform` 方法 `capabilities(path)`、`writeTemp(sourcePath, tempPath, TagFieldChanges changes, TagCoverWrite cover)`、`readWrittenCover(path)`、`sha256File(path)`、`fileIdentity(path)`、`freeBytes(path)`、`probeDirectory(path)`、`replaceTarget(targetPath, tempPath, backupPath)`、`rollback(backupPath, targetPath)`。`TagCoverWrite.keep()/remove()/set(path)`；`TagWriteTempResult { writtenSha256, sizeBytes, format, changedFields, coverAction }`；`TagReplaceOutcome { succeeded, win32Code, hresult }`。`TagWritePlatformException { code, message?, osCode? }`；`message` 不得含完整路径/标签原文/封面字节。

### 字段、封面与临时文件校验

- 白名单只有 `title/artist/album/genre/year/trackNumber`；title/artist/album ≤512 Unicode scalar，genre ≤255；禁止空/纯空白、C0/C1 控制字符；year 规范十进制 1000..9999；trackNumber 1..9999。清空用 `null`；title 清空后 DB 回退为相对路径去扩展名（与扫描一致）。
- `changeFields`/`coverAction` 全程校验：`set` 必须有合法 UUIDv4 stageId；keep/remove 不允许 stageId；fields 为空且 keep 视为无改动。请求 fingerprint 是 trackId + baseVersion + 规范化 fields + cover action + stageId(set) 的 SHA-256。
- `stageCover`：Content-Type 仅 `image/jpeg`/`image/png`/`image/webp`（允许参数）；原始 ≤10 MiB；`package:image` 解码、`bakeOrientation`、清空 EXIF、最长边 ≤4096（单边 copyResize 保持比例）、JPEG q85、输出 ≤5 MiB。生成自己的 UUIDv4 stageId、`<stageId>.jpg`、sha256、TTL 2 小时；写文件用临时同名 + rename，DB 插入失败删文件。失败（类型/空/解码/尺寸上限）在落盘前抛出。
- `writeTemp` 返回后独立校验：written sha 合法、size>0、changedFields 集合等于请求 keys、coverAction 等于请求动作、temp 为常规文件且大小/独立流式 sha 等于结果、set 时回读封面 hash==stage hash、remove 时回读封面为 null（keep 依赖 native 回读，不重复校验以防多图片选图差异）。随后 set 把 stage JPEG 写入 `CoverCache`（内容寻址 + 128/256/512 派生）。
- 临时/备份名必须是 `.pm-writeback-<jobId>.tmp/.bak`；apply 新建 job 前要求这两个路径都不存在；恢复时允许本 job 的残留 temp。

### apply 状态机

1. 形状校验（requestId 8–64 `[A-Za-z0-9_-]`、trackId/baseVersion、fields、cover/stage 组合）。
2. 幂等：`findJobByRequestId`；指纹不同 → 409 `REQUEST_ID_CONFLICT`；completed → 返回当前 snapshot（`replayed=true`，不再 +1/不写）；failed/rolled_back → 按存储的 `error_code` 抛对应类型；非终态 → 先恢复该 job 再决定。
3. 同曲目其他未决 job → 先恢复；仍非终态 → 409 `TRACK_BUSY`。
4. 新请求 stage 校验；track 存在；版本比对 → 412 `StaleVersionException(current)`（不建 job、不认领/删 stage）。
5. 生成 jobId，校验路径边界、target 是常规文件、temp/backup 不存在、能力（409 `NOT_WRITABLE` + reason）、DB 指纹（身份/大小 mtime）、同卷、空间（`freeBytes < size + 64 MiB` → 507 `DISK_FULL`）、原文件流式 sha/身份。
6. 单事务插入 `preparing` job + 原子认领 stage（`claimed_by_job_id` 为空且未过期）。
7. `writeTemp` → 独立校验 → 封面缓存物化 → 替换前复核版本/原文件身份大小 mtime → 更新 job `replacing`（written_sha/cover_sha）；失败在此前则删 temp、释放 stage、job `failed`，原文件/DB 不变。
8. `replaceTarget` 返回码仅用作诊断；重读 target hash+身份（有身份则必取）与 original/written 比对：
   - ==written → 前滚；
   - ==original → 清 temp、按证明删 backup、清 stage、job `failed`（错误码由返回码映射/`REPLACE_FAILED`）；原文件/DB 不变；
   - 缺失/未知 + backup==original → 先持久化 `rolling_back` 再回滚；回滚失败保持 `rolling_back`；
   - 缺失/未知 + 无有效 backup → 保留全部文件，job `replacing` + `RECOVERY_AMBIGUOUS`。
9. 前滚：重读 target hash；backup 若在必须证明 original；确保封面缓存（set 缺失时从仍存在的 stage 重新物化）；在同一 SQLite 事务条件更新 tracks（`id + metadata_version = baseVersion`）→ 字段/排序键/search_text/title 回退/封面字段/metadata_version+1/size/mtime/身份/content_sha256/updated_at/last_seen_at，并把 job 置 `finalizing` + final 身份 + recovered 标记；条件更新 0 行 → 回滚事务，job `replacing`/`finalizing` + ambiguous，不覆盖 DB、不清 backup。
10. 清理：验证 target hash+最终身份 → 验证 backup 原始 → 删 temp → 删 backup → 删 stage（strict）→ job `completed`。任一步失败保持 `finalizing` + `RECOVERY_AMBIGUOUS`，不报成功。
11. 返回新快照（沿用本次已读 capabilities）；`apply` 结束后在写队列外 best-effort 调 `pruneUnreferencedCovers`（失败不影响结果）。

### recover 与清理矩阵

`recover()` 一次持写队列，按 `created_at,id` 依次处理所有行，再清理 stage 与 7 天前终态行；单行异常被捕获并标 ambiguous，不阻断其他行。核心判定：

| 当前 state | 目标/备份事实 | 动作 |
| --- | --- | --- |
| malformed（未知 state、坏 JSON、字段/名称/哈希非法、路径越界/重解析/缺根） | 任意 | 非终态只写 `RECOVERY_AMBIGUOUS`，不移动/删除；终态跳过文件操作 |
| preparing | target==original | 有未知 backup 则 ambiguous 保留全部；否则删 temp、按证明删 backup/stage、`failed WRITE_INTERRUPTED` |
| preparing | target==written（journal 有 written_sha）且 backup==original | 先置 `replacing` 再前滚（无 written_sha 或 backup 无效则按未知处理/ambiguous） |
| preparing | target 未知/缺失 + backup==original | 先置 `rolling_back` 再回滚，成功后 `rolled_back REPLACE_FAILED` |
| replacing | target==written，backup 缺失或==original | 前滚；backup 在但不==original → ambiguous（不提交、不删） |
| replacing | target==written，DB 已是 targetVersion 且 content_sha256==written | 异常 normalize：置 `finalizing`，只做清理并 completed（不再改 tracks） |
| replacing | target==original | 按证明清理后 `failed REPLACE_FAILED`（未知 backup → ambiguous） |
| replacing | target 缺失/未知 + backup==original | `rolling_back` → 回滚 → `rolled_back REPLACE_FAILED` |
| replacing | target 缺失/未知 + 无有效 backup | 保留全部文件，`replacing` + ambiguous |
| rolling_back | DB 版本不是 baseVersion | ambiguous，不动文件 |
| rolling_back | target==original | 清理 temp/按证明删 backup/stage → `rolled_back`（即使 backup 已消失） |
| rolling_back | backup==original | 调 `rollback(backup, target)`；成功后验证 target==original+身份；失败保持 `rolling_back`；成功后清理并 `rolled_back` |
| rolling_back | backup 缺失/未证明 original 且 target 非原始 | ambiguous 保留文件 |
| finalizing | DB 已是 targetVersion 且 content_sha==written；target==written + 最终身份匹配；backup 缺失/==original | 清理 temp/backup/stage → `completed`；任一不符/备份未知 → ambiguous 保留全部 |
| completed/rolled_back/failed | 路径验证通过 | 不动 target/DB；删 own temp、仅经原始证明的 backup、本 job 认领的 stage；状态不变 |
| 终态行 | `terminal_at`（缺失用 `updated_at`）< now-7d | 删除 job 行（不动文件）；非终态永不按时间删 |

- `rolling_back` 在每次移动前先持久化；移动后即使进程被杀，重跑会走“target==original”分支完成，不会被降级为 failed（P2-2）。
- `error_code` 中的 `STALE_VERSION` 重放时重新取当前快照抛 412；`WRITE_INTERRUPTED`/`RECOVERY_AMBIGUOUS`/平台错误码重放抛 `TagWriteIoException` 或相应 validation/conflict；同一 requestId 失败任务不重做。
- `cleanupCoverStages` 清理：未认领且 `now >= expires_at`、owner 已终态/不存在的已认领 stage、stage 目录内无 DB 行的 `<uuid>.jpg` 与超过 2 小时的 `<uuid>.jpg.tmp`；不跟随链接、不进入子目录、非 UUID 文件不动；`relPath` 不是 `<id>.jpg`/含分隔符/在目录外/非 JPEG mime 的行不删文件也不删行。`recover` 内也会跑同一清理。
- `cleanupTerminalJobs` 只删终端行；`recover` 默认也会做 7 天清理。

### 错误码 / HTTP 映射建议（WB-C/D）

服务不返回 HTTP 状态；建议映射：

| 异常 / 条件 | 建议 HTTP |
| --- | --- |
| `StaleVersionException` | 412，body 含 `current` 快照 |
| `TagWriteNotFoundException` / `TRACK_NOT_FOUND` | 404 |
| `TagWriteConflictException`：`REQUEST_ID_CONFLICT`/`TRACK_BUSY`/`TRACK_CHANGED_EXTERNALLY`/`NOT_WRITABLE`/`COVER_STAGE_IN_USE` | 409，body code + 可选 reason |
| `TagWriteValidationException`：`INVALID_FIELDS`/`COVER_INVALID` | 422；`COVER_TOO_LARGE` → 413；`UNSUPPORTED_COVER` → 415（stage 上传） |
| `CoverStageExpiredException` | 410 `COVER_STAGE_EXPIRED` |
| `TagWriteIoException`：`DISK_FULL` | 507 |
| `TagWriteIoException` 其他（`ACCESS_DENIED`/`FS_ERROR`/`COPY_FAILED`/`TAG_WRITE_FAILED`/`READBACK_MISMATCH`/`REPLACE_FAILED`/`CROSS_VOLUME`/`RECOVERY_AMBIGUOUS`…） | 500（可按 UI 需要区分 code） |

平台 capability 错误码 `TRACK_MISSING/UNSUPPORTED_FORMAT/FORMAT_NOT_WRITABLE/ENCODING_SUSPECTED/ENCODING_UNVERIFIED/SHARED_FILE_READONLY` 在 apply 能力检查统一成 `NOT_WRITABLE` + `reason=平台码`；在 `writeTemp` 返回同样的 capability 码也走 `NOT_WRITABLE`。其余平台码 / `TagWritePlatformException` 转为 `TagWriteIoException(code)`。`editSnapshot` 不抛 capability 异常，而是返回不可用能力视图（reason=平台码/`FS_ERROR`）。

### 平台适配（FRB）与 WB-C/D 接入点

- **FRB 适配器（另任务）** 实现 `TagWritePlatform`：`capabilities` ← `tagCapabilities(path)`（`TagCapabilitiesDto` + `TagEncodingReportDto`，注意 `capabilities` 可能返回 `value=null,error`，转 `TagWritePlatformException`）；`writeTemp` ← `tagWriteTemp(source,temp,changes,cover)`，把 `TagFieldChanges` 映射为 WB FRB 的 `TagChangesInput`（title..track_number 与 changedFields 标志；set 时 cover path 传 stage 绝对路径）；`readWrittenCover` ← `readCover`/`readWrittenCover`（返回字节或 null）；`replaceTarget` ← `tagReplace` 的 `TagReplaceResult`（outcome 的 `FsReplaceOutcome` → `TagReplaceOutcome`；`error` → 平台异常）；`rollback` ← `tagRollback`；`sha256File/fileIdentity/freeBytes/probeDirectory` 用 fs_ops/FRB 对应流式 SHA、`FILE_ID_INFO`（16/32 小写 hex 或 null）、卷空闲字节和目录探针（`isReparsePoint`/`canonicalPath` 要真实）。**不要**在 adapter 里吞掉 ACCESS_DENIED/SHARED 等码。
- **WB-C（HTTP 集成）**：启动时在打开 LibraryStore 后注入 `TagWriteService` 并调用 `recover()`（幂等；随后再启动扫描）；封面暂存目录放在应用数据目录（非曲库）；`POST /api/covers/stage` 做 Content-Type/大小前置检查后调用 `stageCover`（`415/413/422` 映射）；`PATCH /api/tracks/<id>/edit` 用 `If-Match` 作 baseVersion、`Idempotency-Key` 作 requestId（8–64 安全字符；否则 422）；412 写回 `current`；`GET edit` 用 `editSnapshot` 的 capabilities 序列化为约定 shape（encoding 状态从平铺字段重组）；编辑成功后用返回快照/重查刷新 UI；失败保留 App 草稿。不额外写 tracks/标签；所有标签写回必须走本服务。
- **WB-D（PC 编辑 UI）**：依赖 `editSnapshot` 的 capabilities/fields/version 和 `apply` 错误类型；保存成功后重新拉列表/专辑/搜索（或至少用返回快照更新行）；封面 set 先 stage 再 PATCH，keep/remove 不带 stage；412 更新本地快照并提示重载，409 `TRACK_CHANGED_EXTERNALLY` 提示重扫，`NOT_WRITABLE` 按 reason 展示只读/编码可疑/字段不可写；507 显示空间不足；不要自行生成 requestId 冲突或重试 failed 同 requestId。
- **扫描/上传**：继续通过 LibraryStore 写队列；`recover`/`apply` 均不调用会重入队列的 store 方法（除队列外 `pruneUnreferencedCovers`）。外部直接改文件后请先用扫描更新 DB（version+1/content_sha=null/身份清空），再允许写回。

### store / DB 增量

- `LibraryStore.runExclusive<T>(Future<T> Function(TagWriteStoreSession))`：在 `_serialized` 内构造 session；回调必须把它当“短事务 DSL”，不要在回调内调用 `getTrack/listTracks/rescanRoot/pruneUnreferencedCovers` 等序列化方法（会死锁）。
- `TagWriteStoreSession` 公共方法：`readTrackRow/readRootRow/findJobByRequestId/findJobById/listAllJobs/findActiveJobForTrack`、`readCoverStage/listCoverStages/listCoverStagesClaimedByJob/insertCoverStage/deleteCoverStage/releaseCoverStage`、`insertJobClaimingStage`、`setJobReplacing`（可选 `markRecovered`）、`setJobRollingBack`、`setJobError`（非终态任意 state，含未知 state）、`setJobFailed`、`setJobRolledBack`、`markJobFinalizing`、`commitFinalizing`、`setJobCompleted`、`deleteTerminalJobsBefore`、`hasCachedCover`、`storeCover`（返回 `StoredCover?`）、`coverCacheDir`。
- `commitFinalizing` 是唯一更新 tracks 的入口：条件 `id+metadata_version=baseVersion` 更新 + job `replacing→finalizing` 同一 SQLite 事务；任何一行失败整事务回滚。没有修改 `app_database.dart/.g.dart` schema（使用 PC9-A 的 v7 `tag_write_jobs/cover_stage`）。

### 测试与命令

新增 **106** 项（`test/tags/`，全部使用真实临时 DB/文件 + 假平台，无真实曲库）：

| 文件 | 项数 | 内容 |
| --- | --- | --- |
| `tag_write_models_test.dart` | 10 | 字段三态/边界/控制字符/数字规范、requestId/UUID/sha、指纹、字段 JSON、cover wire |
| `tag_write_service_test.dart` | 28 | editSnapshot、正常文本/清空/title 回退、sort/search、rescan unchanged、content_sha、扫描排队、封面 set/keep/remove/共享不 prune、412、能力门禁、外部改/文件缺失/跨卷/空间/备份或 temp 存在、替换前外部改、幂等重放/冲突/失败重放、并发同 baseVersion（一成功一 412）、并发同 requestId、未决 job TRACK_BUSY、收藏/歌单/手动顺序/最近/播放队列不变 |
| `tag_write_failure_test.dart` | 24 | writeTemp 各码/验证码/能力码/写后失败/通用异常、结果错配（hash/fields/cover/size/缺 temp）、回读封面错、独立 temp sha 失败、原文件 sha 失败、ReplaceFileW 失败码 5/32/17/1175/1176/1177/183/0、成功返回但未替换、抛异常但目标已写、rollback 各分支、替换后 target sha 读失败回滚、清理失败 finalizing 恢复、P3-1 final 身份不符、SQLite 触发器提交失败恢复、版本竞争 |
| `tag_write_recovery_test.dart` | 32 | preparing/replacing/rolling_back/finalizing 全状态分支、缺 backup/未知目标/篡改 backup/temp/stage 残留、DB 已新异常、封面缓存从 stage 物化/缺 stage、终态清理与 7 天保留、坏 JSON/未知 state/坏名称/坏路径/绝对路径/../反斜杠/重解析 root+parent/缺根/canonical 越界不删文件、重复 recover 幂等与 updated_at 稳定 |
| `tag_write_cover_test.dart` | 12 | JPEG/PNG/WebP 归一化、Content-Type 参数、EXIF 方向/去元数据、4096 缩放不放大、类型/空/原始>10MiB/坏图/输出>5MiB 不落盘、2h 边界 410、缺行/缺文件/篡改 422、stage 被占 409、过期/终态/孤儿/tmp 清理、路径畸形行与目录外诱饵不删 |

命令（仓库根）与本次结果：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location services\pc_core; dart format --output=none --set-exit-if-changed lib test; dart analyze; dart test -r compact"
```

- `dart format`：Formatted 71 files (0 changed)。
- `dart analyze`：No issues found。
- `dart test -r compact`：**+465 All tests passed**（既有 359 项全部保留 + 新增 106；约 9 秒；本任务新增测试 0 skip）。
- 仅跑 WB-A：`dart test test\tags -r compact`（106 项，约 3 秒）。测试临时目录经 `createLibraryFixture` 使用安全 helper（`PM_TEST_TMP` 或 `<package>/.dart_tool/pm_test_tmp`），不依赖受保护的系统 TEMP；DB 故障/版本竞争用文件型临时 SQLite + 第二连接触发器/UPDATE；P3-1 用身份调用注入；checkpoint 状态用测试种子/故障注入构造，不接触真实曲库。

### 未验证 / 限制 / 交接

- **未接 FRB/真实 lofty**：本任务只交付 pc_core 服务 + 假平台测试；真实 `tagCapabilities/tagWriteTemp/tagReplace`、GBK 编码门禁、各格式写回与 ReplaceFileW/FileID 行为仍由 WB-B/FRB 集成验证。本任务不声称真实标签文件端到端通过。
- **未做 OS 进程强杀**：恢复测试用“种子在检查点 + 外部故障注入（写后 hook、target sha 调用失败、SQLite 触发器、第二连接改版本/身份、rollback 返回 false）”构造状态并验证两次 recover 幂等；不是实际 `TerminateProcess` 测试。设计 §7.3 的真实子进程每个转换后强杀仍建议在 WB-C/集成测试补充。
- **未做真实第二卷**：`CROSS_VOLUME` 用假平台卷序列号显式失败用例；没有第二物理卷，也未在 SMB/非 NTFS 上验证 `FILE_ID_INFO` 缺失路径（假平台覆盖 null 身份）。P2-1 的 CI 第二卷门禁仍需集成环境提供（不可用时应 fail/阻断）。
- **身份降级边界**：按设计仅“有身份比 FILE_ID_INFO、无身份比 size/mtime”；若外部程序原地改写并保留 FileID（且 DB 已有身份），第 4 步不会被身份门禁识别（第 7 步也只比本次 preflight 记录值）。此类场景应先重扫；不在本任务暗中加内容哈希比较以免偏离设计/增加每次写回成本。
- **路径严格拒绝 reparse 根**：root 或 parent 的 `isReparsePoint=true` 一律 fail-closed（即使 canonical 路径与预期一致）；使用 junction 指向音乐目录的用户会看到写回 ambiguous/不可写，尚未提供“解析后仍等于预期时放行”的开关。
- **文件权限/共享占用**：服务只信平台能力；假平台不模拟真实 Windows ACL/共享读写句柄。真实 `ACCESS_DENIED`/共享冲突行为由 FRB/WB-C 验证；`SHARED_FILE_READONLY` 码尚未由本服务主动产生（留给未来 CUE/共享文件场景）。
- **标题 trim**：见上文第 12 条；HTTP/UI 提交前 trim title，或用普通无首尾空白值。
- **stage 图片资源**：`package:image` 先完整解码再缩边；10 MiB 高压缩图片可能占用较大内存，未增加像素总量预检/超时；真实恶意图片拒绝服务风险未评估。
- **性能**：写回是全局串行 + 每步流式哈希 2–3 次；未在大文件/3000 首库上做性能测量；`_pruneCoverCacheBestEffort` 在每次 apply/recover 后等待 prune（失败忽略），极端大库可能增加尾延迟。
- **未改**：`apps/pc`、`native/rust_core`、HTTP 路由/`upload_service.dart`/`server.dart`/`pm_contract`、设计/计划/根 README、真实曲库。WB-C/D 不得绕过本服务直接写标签/内容列；扫描仍负责外部改动的 version+1 与懒哈希。


## WB-D 标签编辑 HTTP 三端点、If-Match/幂等与 pm_contract 契约（2026-12-28）

> 状态：Dart/pc_core 侧 WB-D 已实现并通过本机测试（新增 27 项 HTTP 测试，当前共 **492 tests** 全绿；既有 465 项全部保留；pm_contract 25 tests；`dart format --output=none --set-exit-if-changed` 0 changed、`dart analyze` 无 issue）。本包交付 `PcCoreServer` 可选的 `TagWriteService` 注入与启动恢复、三个标签编辑 HTTP 端点（Bearer + 远端私网限制 + ETag/If-Match/Idempotency-Key/412 current/统一错误封套 + 模板日志）、`capabilities.tagEdit`、pm_contract 标签编辑路径/错误码/DTO/解析。**不包含** `apps/pc` App3 标签编辑 UI、真实 FRB 平台、真实曲库/音频写回端到端验证；测试全部使用真实临时库 + WB-A `TagWriteService` + 文件级假平台 + 真实 HTTP。完整结果/偏离见 [WB-D 证据](../../docs/evidence/2026-12-28-wb-d-http.md)。

### 交付文件

- 修改：`lib/src/server.dart`（`PcCoreServer({..., TagWriteService? tagWriteService})`；`start()` 先 `uploadService.recoverAndCleanup()`（如有）再 `tagWriteService.recover()`（如有）后监听；`/api/info` 的 `capabilities.tagEdit`；三路由与 `405 Allow`；快照/封面序列化；错误映射；复用 `_authenticate`、远端地址 helper、`_logged` 日志与错误封套）。
- 新增：`test/tags/tag_write_http_test_utils.dart`（真实 `PcCoreServer` + `HttpClient` 夹具）、`test/tags/tag_write_http_test.dart`（27 项）。
- 修改契约包：`packages/pm_contract/lib/src/{api.dart,error_codes.dart,models.dart}`、`packages/pm_contract/lib/pm_contract.dart`、新增 `packages/pm_contract/lib/src/tag_edit.dart`、`packages/pm_contract/test/pm_contract_test.dart`（18 → 25 项）、`packages/pm_contract/README.md`。
- 文档：本章 + `docs/evidence/2026-12-28-wb-d-http.md`。
- 未改：`apps/pc/**`、`native/rust_core/**`、`lib/src/tags/**` 业务逻辑（TagWriteService/TagWritePlatform/模型/存储会话保持 WB-A 原样）、`lib/src/upload/**`、`lib/src/library/**`、schema/`app_database(.g).dart`、既有测试文件（info/pair/stream/upload 等 465 项全量回归通过）；未提交 git；未访问真实曲库。

### 构造、注入与启动恢复

```dart
final server = PcCoreServer(
  config: config,
  logSink: logs.add,
  now: () => clock.now,
  uploadService: uploadService,            // PC9-C，可选
  uploadRemoteAddressResolver: resolver,   // 上传与标签编辑共用，可选
  tagWriteService: tagWriteService,        // WB-D，可选
);
await server.start(); // 先 upload recoverAndCleanup（如有），再 tagWriteService.recover()（如有），然后监听
```

- 未注入 `tagWriteService` 时：不注册任何标签编辑路由（三个端点均 404 `NOT_FOUND`，日志模板 `<unmatched>`），`/api/info` 的 `capabilities.tagEdit=false`；已注入时 `tagEdit=true`。`capabilities.upload` 仍只由 `uploadService` 决定，两者互不影响（可同时注入）。
- `start()` 在监听前 `await tagWriteService.recover()`（幂等）：收敛未决 journal、清理过期/孤儿封面暂存、删除 7 天前终态任务行；恢复失败（如 DB 不可用）会让 `start()` 抛错而不开始服务，避免带未收敛 journal 提供 HTTP 写回。恢复顺序：上传恢复 → 标签恢复 → 监听（上传恢复失败同样终止启动）。
- 复用上传的 Bearer 校验（缺失/格式错误/未知 token → 401 `UNAUTHORIZED` + `WWW-Authenticate: Bearer`，先于路由逻辑）与远端允许表（回环/私网/链路本地允许；公网 → 403）。标签路由的 403 码为新增的 `FORBIDDEN_REMOTE`；上传路由保持 `UPLOAD_FORBIDDEN_REMOTE` 不变。构造参数名 `uploadRemoteAddressResolver` 不变（兼容 C 测试），标签路由同样使用它；默认读取 shelf_io `connection_info`，无连接信息时回环绑定放行、非回环拒绝（与上传一致）。

### 端点契约（仅注入 `TagWriteService` 后存在）

| 方法与路径 | 鉴权 | 成功响应 |
| --- | --- | --- |
| `GET /api/tracks/<trackId>/edit` | Bearer + 远端允许表 | 200 快照 JSON；`ETag: "<metadataVersion>"` |
| `PATCH /api/tracks/<trackId>/edit` | Bearer + 远端允许表 | 200 新快照 JSON；`ETag: "<metadataVersion>"`（仅成功提交/幂等重放；412 不带 ETag） |
| `POST /api/covers/stage` | Bearer + 远端允许表 | 201 封面暂存 JSON（无 ETag）；不修改轨道/版本 |

其他方法返回 405 `METHOD_NOT_ALLOWED` + `Allow`（edit 路由 `GET, PATCH`；stage 路由 `POST`）；405 在鉴权包装之前判定（与上传路由一致）。未知路径/多段路径/服务未注入 → 404 `NOT_FOUND`。`trackId` 按单个路径段 URL 解码（同 stream 路由）；不存在的 id → 404 `TRACK_NOT_FOUND`。

#### `GET /api/tracks/<trackId>/edit`

- 调 `tagWriteService.editSnapshot(trackId)`；不写文件/DB、不建 job、不持写锁。
- 响应体为稳定快照 JSON（字段顺序固定）：

```json
{
  "trackId": "<id>",
  "metadataVersion": 1,
  "fields": {"title": "...", "artist": null, "album": "...", "genre": null, "year": 2001, "trackNumber": 2},
  "coverSha256": "<64 lowercase hex 或 null>",
  "capabilities": {
    "readable": true,
    "writable": true,
    "reason": null,
    "encoding": {"status": "clean", "suspiciousFrames": 0},
    "coverWritable": true,
    "coverReason": null,
    "playable": true
  }
}
```

- `fields` 恒含 6 个可编辑键（按 `title, artist, album, genre, year, trackNumber` 顺序）：title/artist/album/genre 为 string 或 null；**year/trackNumber 为整数或 null**（WB-A `TrackEditSnapshot.fields` 的 DB 表示，原样序列化）。
- `capabilities` 由 WB-A `TagCapabilities` 重组：`encodingStatus`/`encodingSuspiciousFrames` → `encoding{status, suspiciousFrames}`；`suspiciousFrames` 本实现始终输出（契约解析允许缺省按 0）。`reason`/`coverReason` 保留平台码（`TRACK_MISSING`/`UNSUPPORTED_FORMAT`/`FORMAT_NOT_WRITABLE`/`ENCODING_SUSPECTED`/`ENCODING_UNVERIFIED`/`SHARED_FILE_READONLY`/`FS_ERROR`/`INVALID_PATH`/`NOT_WRITABLE`/`FIELD_NOT_WRITABLE:<field>` 等，或 null）。`format`/`fields` 能力明细**不在**本版快照 JSON 中（设计列出的 7 项之外不输出；白名单固定为 6 字段）。
- 能力探测失败时 `editSnapshot` 仍 200，返回不可用能力视图（如 `readable=false`、`reason=TRACK_MISSING`、`encoding.status=unknown`），不泄漏路径。
- 响应体不含绝对路径/相对曲库路径/文件名/目录/stage 路径；`tagId` 之外没有内部标识。`coverSha256` 是内容哈希（可为 null）。

#### `PATCH /api/tracks/<trackId>/edit`

必须头（先校验头，再读/解析 body）：

- `If-Match`：严格解析 `"<n>"` 或 `<n>`（正十进制、1–18 位、无前导零；允许首尾 OWS）。缺失/非法（`*`、`W/"n"`、`0`、`01`、负数、列表、非数字等）→ 400 `INVALID_REQUEST`。解析值作为 `TagWriteRequest.baseVersion`。
- `Idempotency-Key`：8–64 个 `[A-Za-z0-9_-]`（与上传 requestId 相同形状）。缺失/非法 → 400 `INVALID_REQUEST`（WB-A 服务自身对非法 requestId 抛 422 的路径在 HTTP 层被前置 400 取代，按 WB-D lead 指示）。作为 `requestId`。
- 没有 `Content-Type` 强制要求（按 JSON 解析）。

Body：`application/json`，UTF-8，**≤ 64 KiB**（`TagEditLimits.maxPatchBodyBytes`；超出 `_readJsonBody` 读完丢弃并返回 413 `PAYLOAD_TOO_LARGE`；空 body/非法 JSON/非对象/非 UTF-8 → 400 `INVALID_REQUEST`）：

```json
{
  "fields": {"title": "New", "artist": null, "year": "2020", "trackNumber": "3"},
  "cover": {"mode": "set", "stageId": "<uuidv4>"}
}
```

- `fields` 三态：缺键=不改、`null`=清除、string=设置。**year/trackNumber 在请求里必须是规范十进制字符串**（`"2020"`、`"3"`；WB-A `TagWriteRequest.fields` 为 `Map<String,String?>`），与快照数字类型不同，客户端需转换；非 string/null 值 → 422 `INVALID_FIELDS`。未知字段 → 422 `INVALID_FIELDS`；`fields` 非对象/为 null → 422 `INVALID_FIELDS`；省略 `fields` 等价 `{}`。空串/纯空白/过长/控制字符/非规范数字/空改动（fields 空且 cover=keep）由服务校验 → 422 `INVALID_FIELDS`。HTTP 层不做 trim。
- `cover`：省略或 `null` → keep；`{"mode":"keep"}`、`{"mode":"remove"}`、`{"mode":"set","stageId":"..."}`；`keep`/`remove` 带非 null `stageId`、未知/缺失 mode、`set` 缺非空字符串 stageId → 422 `COVER_INVALID`；`set` 的 stageId 须为 UUIDv4、存在、未过期（now < expiresAt）、未被认领、文件哈希一致，否则分别由服务映射 422 `COVER_INVALID` / 410 `COVER_STAGE_EXPIRED` / 409 `COVER_STAGE_IN_USE`。`cover` 非对象/字符串 → 422 `COVER_INVALID`。
- 顶层未知键忽略（向前兼容）。
- 请求体 → `TagWriteRequest(trackId, baseVersion=If-Match, requestId=Idempotency-Key, fields, coverAction/coverStageId)` → `tagWriteService.apply`。文本、封面在同一请求/同一事务提交，版本最多 +1。
- 成功（含 completed 幂等重放）→ 200 新快照 JSON + `ETag: "<metadataVersion>"`；`TagWriteResult.snapshot` 原样序列化。失败不推进版本。
- **412**：`StaleVersionException` → `{"error":{"code":"PRECONDITION_FAILED","message":"The track changed since it was loaded; reload the current snapshot."},"current":<快照 JSON>}`；`current` 与 GET 快照同形（含 6 字段、coverSha256、完整 capabilities），**不含路径/文件名**；不建 job、不碰文件、不认领/删除 stage。412 不设 ETag。
- **幂等重放**：同一 `Idempotency-Key` + 相同 `If-Match`/`fields`/`cover` → completed 重放 200 当前快照（版本不 +1、不写文件）；同 key 不同指纹（含用新 `If-Match` 重发、改字段/封面）→ 409 `REQUEST_ID_CONFLICT`；失败任务同 key 重放返回记录的错误（同错不重试）；新请求请用新 key。
- **可重试失败**：412/400/413/409/410/422/507/500 均不推进版本；因校验/能力/空间失败而**未建 job** 的请求（400/409/410/422/507）可用同一 `Idempotency-Key` 修正条件后重试；已建 job 的失败（如 500 IO）保留 failed 记录，同 key 重放同错，修改后须换新 key。

#### `POST /api/covers/stage`

- `Content-Type`：取 `;` 前基础类型（trim、小写），必须为 `image/jpeg`、`image/png` 或 `image/webp`；允许参数（如 `IMAGE/PNG; charset=binary`）。缺失/其他类型 → 415 `UNSUPPORTED_COVER`（在读取 body 前判定）。
- 原始 body **≤ 10 MiB**（`TagEditLimits.maxCoverUploadBytes`）；`_readBoundedBody` 只缓冲至上限，超出部分继续丢弃（不缓冲）后返回 413 `COVER_TOO_LARGE`；读取错误 → 400 `INVALID_REQUEST`。不要求 Content-Length。
- 调 `tagWriteService.stageCover(bytes, baseMime)`：仅接受 JPEG/PNG/WebP 字节；`package:image` 解码、`bakeOrientation`、去 EXIF、最长边 ≤4096（不放大）、JPEG q85、输出 ≤5 MiB；生成 UUIDv4 `stageId`、`<stageId>.jpg`（在服务配置的 coverStageDir，非曲库目录）、sha256、TTL 2h；失败不落盘/不写行。
- 201：`{"stageId":"<uuidv4>","sha256":"<64 lowercase hex>","mime":"image/jpeg","sizeBytes":<int>,"expiresAt":"<UTC ISO-8601 无毫秒>"}`（键集固定）；`expiresAt` 用与上传相同的时间格式（`formatUploadTimestamp`：UTC、无小数秒、以 `Z` 结尾，例如 `2026-01-01T14:00:00Z`；`expiresAt = createdAt + 2h`，秒精度）。不设 ETag/Location。
- 错误：空字节/损坏图片/非图片/无法归一化 → 422 `COVER_INVALID`；归一化后 >5 MiB → 413 `COVER_TOO_LARGE`（服务抛 `COVER_TOO_LARGE`）；内容类型服务校验 → 415 `UNSUPPORTED_COVER`；IO/DB/未知 → 500（`FS_ERROR`/`DB_ERROR`/`INTERNAL_ERROR`）。本路由不修改轨道/版本，不创建 job。
- 暂存后由 PATCH 的 `cover.set` 认领；过期（`now >= expiresAt`，即恰好 2h）/缺失/文件消失 → 410 `COVER_STAGE_EXPIRED`；被其他 job 认领 → 409 `COVER_STAGE_IN_USE`；过期/终态/孤儿清理由 `recover()`/`cleanupCoverStages()` 负责（`start()` 已调用 recover）。

### 错误映射（`TagWriteException` → HTTP）

| WB-A 服务异常/条件 | HTTP | `error.code` | 备注 |
| --- | --- | --- | --- |
| `StaleVersionException` | 412 | `PRECONDITION_FAILED` | 顶层另含 `current` 快照；无 ETag |
| `TagWriteNotFoundException` | 404 | `TRACK_NOT_FOUND` | 固定消息 |
| `TagWriteConflictException` `REQUEST_ID_CONFLICT` | 409 | `REQUEST_ID_CONFLICT` | 幂等键指纹冲突 |
| `TagWriteConflictException` `TRACK_BUSY` | 409 | `TRACK_BUSY` | 同曲目有未决/待恢复 job |
| `TagWriteConflictException` `TRACK_CHANGED_EXTERNALLY` | 409 | `TRACK_CHANGED_EXTERNALLY` | 外部改文件/身份或大小 mtime 不符 |
| `TagWriteConflictException` `COVER_STAGE_IN_USE` | 409 | `COVER_STAGE_IN_USE` | stage 已被其他 job 认领 |
| `TagWriteConflictException` 能力 `reason` ∈ {`UNSUPPORTED_FORMAT`,`FORMAT_NOT_WRITABLE`,`ENCODING_SUSPECTED`,`ENCODING_UNVERIFIED`,`SHARED_FILE_READONLY`} | 409 | 该 `reason` 码本身 | 仍为 409；便于 App 区分只读原因 |
| `TagWriteConflictException` 其余（`NOT_WRITABLE`，含 reason `NOT_WRITABLE`/`TRACK_MISSING`/`INVALID_PATH`/`FIELD_NOT_WRITABLE:<field>`/null 等） | 409 | `NOT_WRITABLE` | 不输出 reason 字段 |
| `CoverStageExpiredException` | 410 | `COVER_STAGE_EXPIRED` | 缺失/过期/文件缺失 |
| `TagWriteValidationException`（PATCH） | 422 | 异常原码：`INVALID_FIELDS`/`COVER_INVALID`/`COVER_TOO_LARGE`/`UNSUPPORTED_COVER` | 含平台 writeTemp 抛出的校验码 |
| `TagWriteValidationException`（stage） | 413/415/422 | `COVER_TOO_LARGE`(413)、`UNSUPPORTED_COVER`(415)、其余 `COVER_INVALID`(422) | 与设计 stage 的 415/413/422 一致 |
| `TagWriteIoException` `DISK_FULL` | 507 | `DISK_FULL` | 空间预检失败，未建 job/未改文件 |
| `TagWriteIoException` 其他稳定码（`ACCESS_DENIED`/`FILE_LOCKED`/`FS_ERROR`/`COPY_FAILED`/`TAG_WRITE_FAILED`/`READBACK_MISMATCH`/`REPLACE_FAILED`/`FSYNC_FAILED`/`CROSS_VOLUME`/`BACKUP_EXISTS`/`ALREADY_EXISTS`/`JOURNAL_ERROR`/`DB_ERROR`/`RECOVERY_AMBIGUOUS`/`WRITE_INTERRUPTED`/`INTERNAL_ERROR`） | 500 | 该稳定码 | 消息固定 `Tag write failed.`；未知平台码折叠为 `INTERNAL_ERROR` |
| 其他 `TagWriteException`/未知异常 | 500 | `INTERNAL_ERROR` | 不记录/不返回异常文本、路径、栈 |
| 非 `TagWriteException`（如 store 意外错误） | 500 | `INTERNAL_ERROR` | `_logged` 通用 catch |

所有错误为统一信封 `{"error":{"code","message"}}`（412 额外带 `current`）；消息全部为**固定安全英文短句**，不回显字段值、原始标签、封面字节、文件路径、异常消息或堆栈。

### 与 WB-A / 设计 / lead 指示的差异与实现决定（集成前必读）

1. **`FORBIDDEN_REMOTE` 新码**：标签路由复用上传的远端允许表与鉴权顺序，但 403 使用契约新增的 `FORBIDDEN_REMOTE`（不是 `UPLOAD_FORBIDDEN_REMOTE`）；上传路由/错误码/错误码测试不变。
2. **能力原因码直接作为 409 `error.code`**：按 lead 指示，`NOT_WRITABLE` 冲突若 `reason` 为 `UNSUPPORTED_FORMAT`/`FORMAT_NOT_WRITABLE`/`ENCODING_*`/`SHARED_FILE_READONLY` 之一，响应码用该原因码（HTTP 仍 409）；设计 §5.5 只写 409 `NOT_WRITABLE`，这是对 lead 指示的落实，客户端如需“统一只读”可同时判断 409 码集合。其余只读原因（含字段不可写、`TRACK_MISSING`、`INVALID_PATH`）保持 `NOT_WRITABLE`。`COVER_STAGE_IN_USE` 为 WB-A 新增冲突码，一并透传。
3. **`If-Match` / `Idempotency-Key` 失败为 400**（lead 指定）：WB-A README 曾建议非法 requestId → 422；HTTP 层现在在调用服务前返回 400 `INVALID_REQUEST`（服务自身 8–64 校验仍保留，直接调用服务时仍抛 422 `INVALID_FIELDS`）。`If-Match` 接受带引号与裸数字两种形式，严格拒绝通配/弱校验/前导零/列表/非正数。
4. **PATCH 校验全部 422**：`INVALID_FIELDS`/`COVER_INVALID`/`COVER_TOO_LARGE`/`UNSUPPORTED_COVER` 在 PATCH 上均为 422（按 lead 指示）；这些 `COVER_TOO_LARGE`/`UNSUPPORTED_COVER` 只会在平台写入器抛校验码时出现（stage 预检已过滤）。stage 上按设计使用 413/415/422。
5. **stage 超限码**：原始 body >10 MiB 与归一化 JPEG >5 MiB 均返回 413 `COVER_TOO_LARGE`（不是通用 `PAYLOAD_TOO_LARGE`）；PATCH JSON >64 KiB 返回 413 `PAYLOAD_TOO_LARGE`。原始 body 超限在读取阶段拦截并丢弃剩余（内存有界；丢弃过程会读完连接上的剩余字节，不保证时间上界）。
6. **Content-Type 规则**：按 `;` 前基础类型、trim、小写；允许参数（与 WB-A `stageCover` 的既有实现一致）；缺失/其他 → 415 `UNSUPPORTED_COVER`（未引入 `UNSUPPORTED_MEDIA_TYPE` 契约码）。
7. **500 码透传白名单**：WB-A IO/DB 稳定码原样返回（便于 App 显示/诊断），白名单外平台码折叠 `INTERNAL_ERROR`；所有 500 消息固定。507 仅 `DISK_FULL`。
8. **序列化放在 HTTP 层**：WB-A 模型无 `toJson`；`server.dart` 通过 pm_contract 的 `TagEditSnapshot`/`TagEditCapabilities`/`TagEditEncoding`/`CoverStageResponse` DTO 构造线 JSON（同时由契约测试固定形状），未改 WB-A 模型/服务。`fields` 恒 6 键；`capabilities` 仅 7 项（不含 `format`/`fields`）；`encoding.suspiciousFrames` 始终输出。`expiresAt` 使用与上传相同的 `formatUploadTimestamp`（UTC 无毫秒）。
9. **请求 body 类型边界**：顶层非对象/空/非法 JSON → 400；`fields` 非对象/未知字段/非 string|null 值 → 422 `INVALID_FIELDS`；`cover` 形态错误 → 422 `COVER_INVALID`；语义值校验（空白、长度、控制字符、数字规范、空改动）留给 WB-A 服务 → 422（原码）。DTO 校验字段白名单与 number 字段的“请求必须 string”规则（快照输出 number）。`cover: null` 视为 keep；`fields: null` 视为非法（422）。
10. **原样透传字段值**：HTTP 层不 trim `title` 等值（WB-A 说明 title 首尾空白可能被下一次真实扫描 trim 并 +1 版本）。**App 客户端提交前应 trim title**（见下交接）。
11. **405 与鉴权顺序**：与上传一致，错误方法在路由匹配阶段直接 405 + `Allow`，不要求 Bearer；405/404 不暴露真实 trackId。标签路由仅在注入服务时注册（未注入 → 404 `NOT_FOUND`）。
12. **启动恢复顺序**：`start()` 先上传恢复再标签恢复再监听；标签恢复在 `start()` 内 `await`，无新增后台定时器；`recover()` 幂等（重复启动/调用安全）。`recover()` 抛错会阻止服务启动（fail-closed）。
13. **共享 helper**：`_loggedTag` 复用 `_authenticate`、`_logged`（`_RequestFailure`→错误封套）、`_ensureRemoteAllowed`（由 `_ensureUploadRemoteAllowed` 抽出）与 `_decodeTrackId`；`_readJsonBody` 用于 PATCH（64 KiB）；stage 使用新增 `_readBoundedBody`（10 MiB，丢弃超出部分）。未改上传行为。

### 日志与安全

- 每个请求一行：`<METHOD> <模板> <状态码> <耗时>ms`；标签模板只有 `/api/tracks/<trackId>/edit` 与 `/api/covers/stage`（其余既有模板不变）。不记录真实 trackId/stageId、token、`Authorization`、`If-Match`/`Idempotency-Key` 头、请求体、字段值、sha256、文件名、媒体路径、临时目录、异常文本或栈。`405` 与未知路径分别使用上述模板与 `<unmatched>`。
- 鉴权/远端检查在 handler 与 body 读取之前；PATCH 先校验头再读 body；stage 先校验 Content-Type 再读 body，避免为非法请求缓冲大 body。
- 响应：错误消息固定；412 的 `current` 是快照（含可编辑字段当前值/coverSha256/能力，按设计），不含任何路径/文件名；GET/PATCH 成功体同形；stage 响应只含 stageId/sha256/mime/sizeBytes/expiresAt。
- 请求体读取有界：PATCH 64 KiB、stage 10 MiB；超出部分丢弃不缓冲（连接仍可复用，测试覆盖 10 MiB+1 后继续成功）。`package:image` 解码内存/像素上限仍继承 WB-A 限制（未新增像素总量预检）。

### 测试与命令（WB-D）

新增 **27** 项 HTTP 测试（`test/tags/tag_write_http_test.dart`；真实 `PcCoreServer`/shelf_io/`HttpClient` + 真实临时 SQLite/文件库 + WB-A `TagWriteService` + 假平台 `TagWriteTestPlatform`（真实文件复制/替换/哈希，无真实音频）；测试临时目录沿用安全 helper `safeTestTempBase()`（`PM_TEST_TMP` 或 `<package>/.dart_tool/pm_test_tmp`），不依赖系统 TEMP、不碰真实曲库；新增夹具 `test/tags/tag_write_http_test_utils.dart`）：

| 分组 | 项数 | 覆盖 |
| --- | --- | --- |
| 鉴权/远端/能力位 | 3 | 三端点 401（无/错/未知 token、`WWW-Authenticate`、先于 body 处理）；403 公网地址（GET/PATCH/stage，先 401 后 403；私网与回环允许）；`/api/info` tagEdit 注入 true/未注入 false + 三端点 404 + 日志 `<unmatched>` |
| GET 快照 | 3 | 200 键集/字段值/类型/顺序、ETag `"1"`、coverSha256、capabilities/encoding、响应不含路径/文件名、不产生 job；只读/编码可疑能力与平台能力异常（200 不可用视图）；未知/畸形 trackId → 404 `TRACK_NOT_FOUND` |
| PATCH 成功/混合/412/幂等 | 5 | 文本修改（中文、null 清除、year/trackNumber 字符串→数字）、版本+1、ETag、DB/假平台参数、未加引号 If-Match、清 title 回退 stem；stage→set+文本混合一次 +1、stage 消耗、keep（省略/显式）、remove、GET 复核；412（旧/超前版本）含 current 快照、无 ETag、无新 job/无写入/无路径；completed 幂等重放不 +1/不再写、同 key 改 body 或改 If-Match → 409 `REQUEST_ID_CONFLICT` |
| PATCH 冲突/校验/空间/IO | 9 | `TRACK_BUSY`（未决 replacing job）；`TRACK_CHANGED_EXTERNALLY`（文件外部改+身份轮换）；能力原因码 409（5 种 reason、plain `NOT_WRITABLE`、字段不可写、封面只读）；`COVER_STAGE_IN_USE`；422 字段/封面/结构（12 种非法字段、空改动、6 种非法 cover、3 种 fields 结构、平台 writeTemp 4 种校验码、无副作用）；400 头/JSON（缺/12 种非法 If-Match、缺/4 种非法 key、8 种非法 body、无副作用）、64 KiB 边界（恰好成功/65537 → 413）；507 边界（0、恰好少 1 字节、恰好够）与同 key 重试成功；500 `ACCESS_DENIED` 固定消息/失败 job/重放不重试/未知平台码折叠 `INTERNAL_ERROR`；stage 目录为文件 → 500 `FS_ERROR` |
| POST stage | 5 | JPEG/PNG/WebP/带参数 Content-Type → 201 固定 5 字段、规范化 JPEG 落盘/DB 行/claimed null/sha/大小/TTL/expiresAt 字符串、不改版本/不建 job；415（5 种不支持类型+缺失）；10 MiB+1 → 413 无落盘、恰好 10 MiB → 422（大小门禁通过后解码失败）、连接复用；损坏/空字节 → 422、噪声 JPEG 归一化 >5 MiB → 413；TTL 1h59m 可 set、恰好 2h → 410（stage 未消费、版本不变）、未知 UUID → 410；启动 recover（3h 后）清理过期 stage + preparing job → failed `WRITE_INTERRUPTED` |
| 方法/日志/卫生 | 2 | 405 + `Allow`（edit `GET, PATCH`、stage `POST`、无 Bearer 也 405）、未知/多段路径 404 `<unmatched>`、405/404 模板正确；混合请求后所有日志严格 4 段、模板白名单、不含 token/trackId/stageId/sha/requestId/标题/非法值/路径/文件名/头名/`Bearer`；错误信封不含原始值/路径/栈；412 含当前标题但不含路径；410/415 固定文案 |

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location services\pc_core; dart format --output=none --set-exit-if-changed lib test; dart analyze; dart test -r compact"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location packages\pm_contract; dart format --output=none --set-exit-if-changed lib test; dart analyze; dart test -r compact"
```

2026-12-28（Windows x64 + Dart 3.14.4；SQLite 3.55.0）：

- `services/pc_core`：`dart format --output=none --set-exit-if-changed lib test` → 73 files 0 changed；`dart analyze` → No issues found；`dart test -r compact` → **+492: All tests passed!**（既有 465 项全部通过 + 新增 27；约 10 秒；无 skip）。仅跑标签 HTTP：`dart test test\tags\tag_write_http_test.dart -r compact` → 27 项（约 4 秒）。
- `packages/pm_contract`：format 0 changed、analyze 0 issue、`dart test -r compact` → **+25: All tests passed!**（既有 18 + 新增 7）。
- 新增测试文件均使用真实临时 DB/文件与临时端口 HTTP；未接真实 FRB/音频。

### 未验证 / 限制 / 交接

- **未接 App/UI/FRB/真实音频**：不验证 App3 草案/UI 流程、真实 Rust `tagWriteTemp` 写回、GBK 门禁、真实封面归一化质量；HTTP 层行为由假平台驱动的真实服务覆盖。真实 FRB/格式写回仍由 WB-B/集成验证。
- **未做真实网络/防火墙/多客户端压测**：全部请求经 `127.0.0.1` 临时端口；远端允许表用注入 resolver 验证；未验证真实 LAN/公网/防火墙、并发多客户端、慢客户端、10 MiB 上限外的超长流耗时。
- **未验证 `apps/pc` 启动 HTTP**：`PcCoreServer` 集成仍由 S3-02 宿主完成（PC 当前不启 HTTP）。
- **能力快照不含 `format`/`fields` 明细**（设计 7 项之外）；若 App 需要按字段可写性提示，须后续扩契约（当前只读/编码原因通过 `reason`/`writable`/`fields` 错误 409 体现）。
- **不支持 `OPTIONS`/CORS**；不支持批量编辑、歌词、albumArtist/discNumber、重命名/格式转换、回滚下载（设计范围外）。
- **错误消息固定英文**（与现有 pc_core 上传/探针一致）；客户端逻辑应以 `code` 为准，不要解析 `message`。
- **500 透传白名单外平台码折叠**为 `INTERNAL_ERROR`，可能丢失低层诊断；平台码清单变化需同步 `ApiErrorCodes`/白名单。
- **writeTemp 阶段才抛出的能力码在 failed 重放时降为 `NOT_WRITABLE`**：若平台在预检之后才报告能力原因（例如预检后文件被外部改动导致 `ENCODING_SUSPECTED`），首次响应为 409 原因码，但 WB-A job 只记录 `error_code=NOT_WRITABLE`（不保存 reason），同 key 重放返回 409 `NOT_WRITABLE`；两种情况都不写文件。重试应换新 key，并在重扫/重新 GET 后提交。
- **412 不带 ETag**（版本在 `current.metadataVersion`）；如客户端依赖 412 的 ETag 需后续扩展（当前测试固定为 null）。
- **`title` 不自动 trim**（见差异 10）；`fields` 请求为字符串、快照为数字的类型不对称（见差异 9）。
- **stage 归一化资源上限**：继承 WB-A `package:image` 先解码再 resize，无像素总量/内存/超时预检；恶意大压缩图风险未评估。
- **未做 OS 强杀/第二卷/真实 ACL**：继承 WB-A 覆盖范围；HTTP 层 start recover 仅验证过期 stage 清理与 preparing job 收敛两例。
- **既有回归**：info/pair/stream/upload、schema/迁移、tags 106 项全部复跑通过（未改既有测试断言）。

### 给 S3 App3 客户端与宿主的交接

- **能力发现**：先看 `GET /api/info` 的 `capabilities.tagEdit`；false（旧服务/未注入）时不要调用三个端点。
- **读取/草稿**：`GET /api/tracks/<trackId>/edit` 保存 `ETag` 或 `metadataVersion` 作为草稿 baseVersion；`fields` 的 year/trackNumber 为数字（可能 null），PATCH 时转为规范十进制字符串；提交前可 trim title。
- **保存**：`PATCH` 头 `If-Match: "<baseVersion>"`、`Idempotency-Key: <每次新请求的唯一 8–64 位安全字符>`；body 只放改动字段（清空用 null）与可选 cover；成功用返回快照 + 新 ETag 更新草稿；**网络重试必须原样重发相同头与 body**（同 key + 同 baseVersion/内容才是幂等重放；同 key 换 baseVersion/内容 → 409 `REQUEST_ID_CONFLICT`）。
- **412**：从 `current` 替换本地快照/草稿 baseVersion，提示用户重新核对后**用新 key** 再提交；不要复用旧 key。
- **409**：`REQUEST_ID_CONFLICT` → 换新 key/检查重试逻辑；`TRACK_BUSY` → 稍后重试或先恢复；`TRACK_CHANGED_EXTERNALLY` → 提示重扫曲库后重新 GET；`NOT_WRITABLE`/`UNSUPPORTED_FORMAT`/`FORMAT_NOT_WRITABLE`/`ENCODING_*`/`SHARED_FILE_READONLY` → 只读展示（按原因文案）；`COVER_STAGE_IN_USE` → 重新暂存封面。
- **封面**：先 `POST /api/covers/stage`（JPEG/PNG/WebP ≤10 MiB）拿 `stageId` 与 `expiresAt`（2h）；同一次 PATCH 里 `cover:{mode:'set',stageId}` 与文本一起提交（一次版本 +1）；只换封面时 `fields:{}`；清除 `cover:{mode:'remove'}`；不改 `cover` 省略或 keep。取消/失败草稿可丢弃 stage（TTL 自动清理）；410 重新上传。
- **错误**：`error.code` 为准；400 修正请求（头/JSON）；413 缩小 body；415 换 JPEG/PNG/WebP；422 修正字段/封面；507 提示释放空间；500 可重试读请求但失败任务同 key 不重做（换 key）。
- **S3-02 宿主**：在 `apps/pc` 组装 `TagWriteService`（`LibraryStore` + FRB `TagWritePlatform` + 应用数据目录下的 `coverStageDir`，**不要**放在曲库根内），构造 `PcCoreServer(tagWriteService: ...)`；`start()` 会自动 `recover()`（幂等）；token/配对/stream/上传共用同一服务与端口；远端允许表沿用 `uploadRemoteAddressResolver`；恢复顺序建议 store → tag recover（server.start 内）→ 扫描/HTTP。

## S3-02 生产模式：库 / 专辑 / 封面 / 生产流 / 歌单 HTTP 与配对会话管理

> 状态：pc_core 侧已按 `docs/design/2026-12-28-s3-02-pc-remote-host.md` §2–§6 实现并通过本机测试（真实回环 HTTP + 真实 `LibraryStore.openInMemory` + 临时合成文件 + 假 metadata reader）。`apps/pc` 宿主接线、`pm_client` 与 App 侧由其他任务完成；本模块不单独宣称真实音频、真实手机/LAN 或 S3 全片通过。

### 模式与配置

- `PcCoreServer(..., LibraryStore? libraryStore)`：注入 `libraryStore` 即**生产模式**——不加载 `TrackRepository`、`/api/info` 的 `trackCount = store.countTracks()`、`capabilities.library/playlists = true`；未注入即既有**探针模式**（既有路由与行为不变、两新能力位 `false`、新路由 404）。`upload`/`tagEdit` 仍只由是否注入对应服务决定。
- `ServiceConfig.embedded({host, port, pin, pinTtlSeconds, maxPinAttempts, lockSeconds})`：无 `mediaPath`（`mediaPath == null`，`toString` 显示 `<none>`）；校验规则与普通构造一致。`start()` 在既无 `libraryStore` 又无 `mediaPath` 时抛 `StateError`。CLI 仍用 `ServiceConfig(...)`，`--media` 必填行为不变。
- `start()` 顺序：解析曲库/探测媒体 → 初始化配对状态 → 注入的 upload 恢复清理 → tag 恢复 → 监听。监听失败或启动失败不残留 `_pairing`/监听，可用同一实例重试；`close()` 可重复调用、幂等。

### 新路由（均需 `Authorization: Bearer`）

| 方法/路径 | 成功 | 说明 |
| --- | --- | --- |
| `GET /api/library/tracks` | 200 `TrackPageDto` | `search`、`sort`（默认 `custom`）、`direction`（默认 `asc`）、`limit`（整数，夹取 1..200，默认 50）、`cursor`、`backward=true|false`、`locate`。非法枚举/非整数/非法 `backward` → 400 `INVALID_REQUEST`；坏/篡改/跨 store/查询不匹配游标 → 400 `INVALID_CURSOR`；`locate` 优先并忽略 `cursor`/`backward`（连 `backward` 合法性与 `cursor` 都不校验）；未知 query 键忽略；分页/搜索/排序/定位语义完全复用 `LibraryStore.queryTracks/locateTrack`。 |
| `GET /api/library/tracks/<trackId>` | 200 `TrackDto` | 未知 → 404 `TRACK_NOT_FOUND`；missing 行仍 200 且 `isMissing=true`。 |
| `GET /api/library/tracks/<trackId>/cover?size=128|256|512` | 200 图片字节 | `size` 可选，提供时只接受 128/256/512，否则 400 `INVALID_REQUEST`；未知曲目/无封面/文件不可读 → 404 `NOT_FOUND`；沿用 `LibraryStore.coverFilePath` 变体与回退。`Content-Type` 由实际文件扩展推断（jpg/jpeg、png、webp，其余安全回落 `application/octet-stream`）；强 `ETag`：有 `coverSha256` 时为 `"<sha>-<size|original>"`，缺失时用实际文件 `mtime`+`size`；`Cache-Control: private, no-cache`；`If-None-Match`（精确/弱/列表/`*`）→ 304（空 body + ETag + Cache-Control）。不泄露路径。 |
| `GET /api/library/albums` | 200 `{"albums":[AlbumDto]}` | 语义同 `LibraryStore.listAlbums`，不分页。 |
| `GET /api/stream/<trackId>` | 200/206，HEAD 同 | 生产模式按稳定 UUID 查库并解析：仅 `.mp3/.flac/.wav/.ape/.opus`（大小写不敏感，`.ogg` 不支持）→ 映射 `audio/mpeg`、`audio/flac`、`audio/wav`、`audio/x-ape`、`audio/ogg`；未知/缺根/缺文件/不可打开/不支持格式 → 404 `TRACK_NOT_FOUND`；相对路径经 `getRoot(rootId)` 拼根并校验段（拒绝空段、`.`、`..`、`:` 与越界）。单 Range/HEAD/416（`Content-Range: bytes */<len>`、`Accept-Ranges: bytes`）/强 ETag（实际文件 mtime+size，带引号）/Content-Length；先打开文件再提交响应，HEAD 与流结束始终关句柄。探针模式 stream 行为不变。 |
| `GET /api/playlists` | 200 `{"playlists":[PlaylistSummaryDto]}` | 创建顺序（store 口径），不分页。 |
| `POST /api/playlists` | 201 detail + `ETag: "<version>"` | 需 `Idempotency-Key`；body ≤16 KiB；支持重放与 409。 |
| `GET /api/playlists/<playlistId>` | 200 detail + `ETag` | 未知 → 404 `NOT_FOUND`。 |
| `PATCH /api/playlists/<playlistId>` | 200 detail + `ETag` | 需 `Idempotency-Key` + `If-Match`；body `{name,description}` 均必填字符串；412 响应 `{"error":...,"current":<最新 detail>}`（歌单已消失 → 404），并带当前 `current` 的 ETag。 |
| `DELETE /api/playlists/<playlistId>` | 204 无 body | 需 `If-Match`；412 附 `current`；未知 404；只删歌单与成员行，不动曲目/文件/队列/顺序；204 带 `Cache-Control: no-store`。 |
| `POST /api/playlists/<playlistId>/items` | 200 detail + `ETag` | 需 `Idempotency-Key` + `If-Match`；body `{trackIds:[...]}`；去重、仅追加、仅实际新增才 `version+1`；未知 trackId → 400 `INVALID_REQUEST`。 |
| `POST /api/playlists/<playlistId>/items/remove` | 200 detail + `ETag` | 需 `Idempotency-Key` + `If-Match`；body `{trackIds:[...]}`；未知/不在歌单的 ID 忽略，仅实际移除才 `version+1`。 |

生产数据端点（全部库/专辑/封面/歌单/生产流）在鉴权后追加远程地址限制：仅回环/私网/链路本地，否则 403 `FORBIDDEN_REMOTE`；`127.0.0.1` 绑定且无连接信息时安全放行（与上传复用同一 resolver）。探针模式不施加该限制。

### 歌单写入：校验顺序、幂等与并发（实现细节）

1. 顺序：鉴权 401 → 远程 403 → 请求头 400（`Idempotency-Key` 形状、`If-Match` 强校验器 `"<正整数>"`）→ body 大小 413 / 形状 400（DTO 仅校验 JSON 形状；未知键忽略）→ 幂等重放/冲突（409 `REQUEST_ID_CONFLICT`）→ store 校验（`invalidPlaylist`→400 `INVALID_REQUEST`）→ 不存在（`playlistNotFound`→404 `NOT_FOUND`）→ 版本（`playlistConflict`→412 `PRECONDITION_FAILED` + `current`；取不到当前 → 404）。`NOT_FOUND` 先于 412 由 store 自身顺序保证。
2. 幂等缓存：进程内 `LinkedHashMap` LRU，最多 512 条；键为 `method + path + Idempotency-Key`；条目记录指向 `{fingerprint, status, headers, body}`。fingerprint = 方法 + 请求路径 + `If-Match`（PATCH/items/remove 用解析后的版本号；create 用原始头值）+ DTO `toJson()` 的键排序规范化 JSON。仅缓存 2xx；命中同键同指纹原样回放状态行/头/体，同键不同指纹 → 409；未命中执行后写入，超 512 逐出最旧。
3. 写串行：所有歌单写请求（create/PATCH/DELETE/items/items-remove）经服务内单 `Future` 队列依次执行，与 store 自身串行队列叠加；同键并发时第二个请求在队列后命中缓存回放，避免双执行。
4. 跨重启限制（设计允许）：create 在同键重放时仍由 store 的 `create_request_id` 兜底（返回当前既有歌单，无法再校验载荷差异）；PATCH/加歌/移除不跨重启重放——旧 `If-Match` 会得到 412，客户端需重新读取后换新 `Idempotency-Key`。`create` 缓存被 LRU 逐出后同键再请求会落到 store 兜底并返回歌单当前状态（测试已覆盖）。
5. 实现新增的请求体上限：create 严格 16 KiB（契约 `LibraryLimits.maxCreateBodyBytes`）；PATCH/items/remove 采用 256 KiB 上限（契约未规定，纯防御性，超出 413）。客户端不应依赖大 body。
6. `Idempotency-Key` 只对 create/PATCH/items/items-remove 必填；DELETE 不要求也不读取该头。

### 配对本地管理（不新增 HTTP 端点）

- `PairedSession {id, deviceName, issuedAt}`：`id` 为进程内不透明序号 `s1`、`s2`…（单调不复用；撤销后仍递增），不是 token 或 token 摘要。
- `TokenStore` 新增：`List<PairedSession> sessions`（按签发顺序、移除已撤销）、`bool revokeSession(String id)`、`int revokeAllSessions()`；内部仅保存 token 的 SHA-256 摘要和本地序号映射，不保留明文。撤销立即移除摘要，旧 token 下一次请求即 401。既有 `storedRecords/authenticate/length/issue` 不变。
- `PairingService` 新增：`sessions`、`revokeSession`、`revokeAllSessions`、`rotatePin(String newPin)`（重置 PIN 摘要/TTL/已用/失败计数/锁定，保留已配对 token）、只读 `pinExpiresAt`、`pinConsumed`、`lockedUntil`（到期后返回 null，即使内部计数尚未清零）、`snapshot`。`rotatePin` 校验非空且 ≤`maxPinLength`（构造器同样校验上限）。
- `PairingSnapshot {pinExpiresAt, pinConsumed, lockedUntil, sessions}`：`sessions` 为不可变副本，`toJson()` 不含 PIN/token/摘要。
- `PcCoreServer`：`PairingSnapshot get pairingSnapshot`、`void rotatePairingPin(String pin)`、`bool revokePairedSession(String id)`、`int revokeAllPairedSessions()`；未 `start()`（或 `close()` 之后、启动失败后）调用抛 `StateError`。PIN 只由宿主持有与展示。

### 安全与日志

- 所有新路由错误消息为固定安全英文文案（`code` 为准）；不包含路径、文件名、SQLite/异常文本、token、PIN、标签/歌单原文或真实 ID；库/歌单 500 统一 `INTERNAL_ERROR`；歌单 store 错误按 code 映射，不回显 `LibraryException.message`。
- 新路由对错误方法返回 405 + `Allow`（非 stream 的 GET 路由对 HEAD 也返回 405 `Allow: GET`；`/api/playlists` 为 `GET, POST`；`/api/playlists/<id>` 为 `GET, PATCH, DELETE`；items/remove 为 `POST`；生产 stream 为 `GET, HEAD`，探针 stream 保持 `GET`）；未知路径 404 `NOT_FOUND`。
- 请求日志仍只含 `<METHOD> <路由模板> <状态码> <耗时>ms`，新模板取自 `ApiPaths` 常量（如 `/api/library/tracks/<trackId>/cover`、`/api/playlists/<playlistId>/items/remove`），不含真实 trackId/playlistId、查询串、头、body 或路径。

### 测试与验证（2026-12-28）

- `services/pc_core`：`dart format .` → 0 changed；`dart analyze` → No issues found；`dart test -r compact` → **532 passed / 0 failed**（既有 492 + 新增 40，无 skip；约 11 秒；Windows x64 + Dart 3.14.4 + SQLite 3.55.0）。
- 新增/扩展测试：`test/library_http_test.dart`（27 项：生产 info/能力键/embedded 配置与启动失败清理；全部生产端点 401 一致且不泄露存在性；公网 403 与回环/私网/链路本地放行；track 分页/反向/夹取/搜索/全部排序字段/locate 优先/非法 query/坏游标/篡改/跨 store 游标；详情与 missing；专辑口径与封面元数据；封面原图与 128/256/512 变体、强 ETag、304、JPEG 回退、缺失与删文件 404；生产流 5 格式 + 大写扩展、Range 闭/开/后缀/截断、416、HEAD、HEAD 后文件可删、缺失文件/根、未支持 `.ogg`（真实文件 + 原始 SQLite 改行，文件存在仍 404）；请求日志卫生；配对快照/撤销即 401/重建 ID/PIN 轮换保持 token/锁定与 TTL 重置/`StateError`）、`test/playlist_http_test.dart`（9 项：创建/读取/列表/ETag/DTO 键；头/大小/形状/store 校验与 400/409/413 顺序；幂等重放（JSON 重排）与同键异载荷/异版本 409；PATCH 重放、409、412 current、缓存跨后续写入、store 校验先于 404/412；DELETE 204/412/404 与曲目保留；items 追加去重、无变化不升版、移除忽略未知、unknown trackId 400、未知歌单先 400/404 顺序；同键并发幂等、异键同版本一成一 412、PATCH/create 并发；512 条 LRU 逐出后 create 落 store 兜底；全部错误方法 405+Allow 与未知子路径 404）、`test/pairing_service_test.dart`（新增 4 项：会话不透明 ID/撤销/全撤销、PairingService 会话管理、rotatePin 重置 TTL/消耗/失败/锁定且保留 token、rotatePin 入参校验）。
- 既有断言同步更新：`info_pair`/`upload`/`tag_write` HTTP 测试的 `apiVersion` 改为 `s3-02`（`ApiMetadata.apiVersion`），info capabilities 键集合增加 `library`/`playlists` 并断言探针/仅上传/仅标签注入时为 false。探针/stream/head/logging/上传/标签既有行为断言未改且全部通过。

```powershell
$env:PUB_CACHE = 'D:\toolchains\cache\pub'
Set-Location services/pc_core
D:\toolchains\dart-sdk\dart-sdk\bin\dart.exe format .
D:\toolchains\dart-sdk\dart-sdk\bin\dart.exe analyze
D:\toolchains\dart-sdk\dart-sdk\bin\dart.exe test -r compact
```

### 未验证 / 限制 / 交接

- **未真机/真实网络**：全部经 `127.0.0.1` 回环临时端口；远程地址限制用注入 resolver 验证，未验证真实 LAN/公网/防火墙/多客户端/慢客户端/连接中断。
- **未真实音频**：库文件与封面除封面变体用 `package:image` 生成的真实 PNG/JPEG 字节外，音频均为合成字节；不证明真实解码/播放器兼容。
- **`apps/pc` 宿主未在本包验证**：`main.dart`/`RemoteHostController` 的接线（设置持久化、启动/停止、PIN 展示/轮换、设置页 UI、断连）由 host-dev 完成；本包只提供上述 API 与真实回环测试。
- **幂等/配对状态进程内**：配对会话、PIN、锁定与歌单幂等缓存都在内存；重启后 token 全部失效需重新配对，歌单 create 依赖 store 的 `create_request_id` 兜底（不校验载荷差异），PATCH/items 不跨重启重放。
- **`PairingSnapshot`/`lockedUntil`**：`lockedUntil` 在锁定期已过后返回 null（内部失败计数在下次配对时才清零）；`pinConsumed` 为已消耗标志、不因 TTL 过期变回 false（TTL 过期由 `pinExpiresAt` 判断）。
- **新 GET 路由的 HEAD**：除生产 stream 支持 HEAD 外，其余新路由 HEAD 返回 405（按“错误方法 405”处理），`Allow` 只列 GET/POST 等契约方法；若宿主/反向代理需要 HEAD 语义，需要后续放宽。
- **PATCH/items body 上限 256 KiB 为实现选择**（契约仅规定 create 16 KiB）；超出返回 413；`_readJsonBody` 无读取超时，慢 body 仍可能占用连接。
- **歌单幂等缓存只按服务实例**：同一 `PcCoreServer` 对象 stop/start 不重置内存缓存（store 仍保留数据）；换新服务实例即清空。
- **生产 stream 无 If-None-Match/If-Range**：设计只要求强 ETag/Range/HEAD；ETag 由实际文件 mtime+size 生成，文件在 stat 与读取之间变化时可能返回不匹配的长度（与既有探针同样的竞态窗口）。
- **cover `ETag` 的 `coverSha256` 来自 DB**：若历史/手工行含非法 sha 字符串，仍会拼进 ETag（store 正常扫描只写 64 位小写 hex）；不提供跨变体 ETag 复用保证（原图与 128/256/512 各不同）。

## PC12：TagWriteService 测试钩子（2026-12-28）

- `TagWriteServiceHooks`（`tag_write_models.dart`）仅用于故障注入/真实强杀 drill：`beforeCommit` 在目标文件经哈希确认等于写入内容之后、`commitFinalizing` 事务之前（DB 仍是旧版本、job=`replacing`、备份仍在）；`afterCommit` 在提交成功（track 版本 +1、job=`finalizing`）之后、`_cleanupAfterCommit` 之前。回调异步 await；`TagWriteHookContext` 带 `checkpoint/jobId/trackId/requestId/targetPath/tempPath/backupPath/baseVersion/targetVersion/writtenSha256/jobState`。
- 只在 fresh `apply` 路径触发（`_forwardRollLocked(emitHooks: true)`）；`recover()`、未完成 job 收敛与 completed 重放都不触发，恢复进程不会误入检查点。生产不传 `hooks` 时行为不变（默认空实例）；hook 运行时持有 store 单写队列，回调内不得调用 store/service（会死锁），只做文件/输出等副作用。
- 单测 `test/tags/tag_write_hooks_test.dart`（2 项：检查点顺序与上下文、SQLite 原始值（A 版本 1/job replacing，B 版本 2/job finalizing、备份仍在）；`recover()` 与 completed 重放不触发、后续新 apply 触发一次）。真实进程强杀 drill 见 [PC12 证据](../../docs/evidence/2026-12-28-pc12-kill-recovery.md)。
