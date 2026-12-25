# pc_core

personal-music 的 PC 端服务（Dart + shelf + drift）。当前包含：**S0-06 服务端探针**（手动 PIN 配对、Bearer token、带 Range 的字节流）与 **S1-01 曲库存储/手动扫描/稳定 track ID**（drift/SQLite）；**不含 UI、Android 客户端或音频解码**。

> 状态：S0-06 服务端探针与 S1-01 的 Dart 曲库模块已实现并通过本机测试。lead 已在本目录之外接入 `apps/pc`（FRB 元数据、SQLite/LibraryPage、120 文件派生测试库）并判定 **S1-01 功能通过（带素材/身份限制）**，详见 [PC 曲库 S1-01 验证](../../docs/evidence/2026-12-25-pc-library-s1-01.md)。**不代表 S0-06、真实个人曲库 100+ 首使用或 S0/S1 全部验收通过**；Android 真机播放、局域网/防火墙仍未验证，真实用户曲库与其余 S1 功能未完成。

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
  "apiVersion": "s0-06",
  "capabilities": {"pairing": true, "bearerAuth": true, "byteRanges": true, "etag": true},
  "trackCount": 2
}
```

`trackCount` 为启动时媒体快照中可流式访问的曲目数。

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
- 路径模板只可能是 `/api/info`、`/api/pair`、`/api/stream/<trackId>`、`<unmatched>`。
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
- **未实现的端点/能力**：曲库、专辑、搜索、歌单、上传、标签写回、封面、SSE、mDNS、QR 码、CORS、转码、多段 Range、条件请求、上传续传等均不在本探针内。
- **未验证/已知限制（S0 探针可接受，V1 前处理）**：大文件、高并发、慢客户端、客户端中途断开、运行中同名替换媒体文件（需重启）、Windows 非本机网卡/防火墙；未做内存与背压压测。`_readJsonBody` 对超限请求体只丢弃不设总上限/读取超时；`close()` 默认非 force，流式连接可能拖慢退出；单一内存 PIN 的全局 60s 锁定可被未认证请求用于 DoS；多段/非 `bytes` Range 统一按本探针契约返回 416（不是完整 RFC 行为）。
- **独立 QA 复核（2026-12-25）**：首轮发现“启动后删除文件时响应流异步异常把完整路径/栈写到 stderr”的 P1，已改为先打开 `RandomAccessFile` 再发响应、流内异常只结束流并始终关闭句柄，新增 1 个 HTTP 测试并用真实 CLI 删除文件复核 JSON 404 + stderr 0 字节。聚焦复评确认 3 个 P1 关闭、无新 P0/P1，并发现 HEAD 残留文件句柄的 P2；已修复并新增 `head_http_test.dart`（3 个用例，总计 92）。其余 P2 仍记录为 S0 探针限制，V1 前处理。

## 依赖

运行时依赖（解析版本见 `pubspec.lock`）：`drift` 2.31.0、`sqlite3` 2.9.4、`path` 1.9.1、`shelf` 1.4.3、`shelf_router` 1.1.5、`crypto` 3.0.8、`args` 2.7.0、`pm_contract`（`path: ../../packages/pm_contract`）。开发依赖：`build_runner` 2.15.1、`drift_dev` 2.31.0、`test` 1.30.0、`lints` 6.1.0。`test` 锁在 1.30.0 是为了配合 drift_dev 2.31 / analyzer <11（原 1.34.0 依赖 analyzer 13+）；不依赖 Flutter、Rust 或真实音频。S1-01 新增的 SQLite 运行库与代码生成说明见后文“S1-01 曲库存储与扫描”。

## 代码结构

```text
services/pc_core/
  bin/pc_core_server.dart       CLI 入口（--help、退出码、SIGINT 关闭）
  lib/pc_core.dart              库导出
  lib/src/config.dart           ServiceConfig、参数解析/校验、脱敏 toString
  lib/src/pairing.dart          TokenStore（仅 SHA-256 摘要）+ PIN 状态机
  lib/src/media.dart            启动时媒体快照、扩展名/Content-Type、非泄露错误
  lib/src/range.dart            单一 bytes Range 解析
  lib/src/server.dart           shelf_router 路由、JSON envelope、Range 流、脱敏日志
  lib/src/library/               S1-01：drift AppDatabase、LibraryStore、模型、封面缓存、ID
  lib/src/library/app_database.g.dart   drift 生成物（勿手改）
  test/                         package:test 单元与真实 HTTP 测试
  test/library/                 S1-01 扫描/身份/封面/DB 行为测试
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

- 位置：`lib/src/library/app_database.dart`（drift 表与 `AppDatabase`）+ 生成物 `app_database.g.dart`；`schemaVersion = 1`，`onCreate` 建表，`beforeOpen` 执行 `PRAGMA foreign_keys = ON`。当前只有 v1 建表路径；后续变更 schema 必须新增 migration，不要改 v1 列定义。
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
  String? coverFilePath(LibraryTrack track);
}
```

- 模型：`LibraryRoot{id,path,createdAt,lastScanAt?}`；`ScanSummary{id,rootId,startedAt,finishedAt,added,updated,unchanged,missing,errors,errorText?}`；`LibraryTrack` 字段与 `tracks` 列一一对应（camelCase）。错误统一 `LibraryException(message, {LibraryErrorCode code})`，code：`invalidRootPath / duplicateRoot / nestedRoot / rootNotFound / rootUnavailable / scanFailed`。
- 扫描器会为新增/变更文件调用 `metadataReader(absolutePath, includeCover: true)`；未变文件不调用。应用层只需提供 metadata reader，不要在其中写库或写封面缓存。

### 扫描与身份规则（实现行为）

- `addRoot`：只接受已存在目录；路径 `normalize(absolute(...))` 后保存；不扫描，无 timer/watcher。Windows 上重复/嵌套比较大小写不敏感；新根与已有根任一方是另一方祖先都拒绝（`nestedRoot`），相同为 `duplicateRoot`。符号链接/junction 不做 realpath 归一（只归一路径字符串）。
- 递归枚举仅接受 `.mp3/.flac/.wav`（扩展名大小写不敏感），`followLinks: false`，结果按相对路径字符串排序（确定性）；非音频与符号链接跳过。没有自动监听，只有显式 `rescanRoot/rescanAll`。
- 对每个文件先 `stat`：与库中 `(file_size, file_mtime_ns)` 相同 → 计 `unchanged`，跳过 reader，仅刷新 `last_seen_at`；若该行此前 `is_missing` 且尺寸/mtime 相同地重新出现，则清 `is_missing`/`missing_at`（仍计 unchanged）。否则调用 reader 并存储封面：新文件插入新 UUID（计 `added`）；已有行保留 `id`/`added_at` 并更新全部 metadata（计 `updated`）。
- 新文件 reader（或封面写入）失败：计 `errors` 并记录错误文本，不插入该行；已有文件失败：保留旧行全部数据（含旧 size/mtime，便于下次重试）并计 `errors`，不会把它新标为 missing；其余文件继续扫描。错误文本按“相对路径: 异常文本”逐条拼接，整体截断到 4000 字符（`maxScanErrorTextLength` 导出）。
- 磁盘上不存在但库中存在的行：`missing++`；首次缺失写 `is_missing=1, missing_at=now, updated_at=now`，保留 ID 与全部 metadata；后续仍缺失不重复写 `missing_at`，但每次扫描仍计 `missing`。文件重新出现且尺寸/mtime 改变时走更新并清 missing；同尺寸/mtime 回来走 unchanged 并清 missing。
- 每次扫描在**单个 drift 事务**内更新 tracks / scan_runs / root.last_scan_at（中途异常整体回滚）；枚举或事务异常时额外写入一条失败 `scan_runs`（`errors=1`，不更新 `last_scan_at`）并抛 `LibraryException`。`rescanAll` 按 path 顺序逐个根扫描，遇到致命错误会中止后续根（已完成的根保留记录）。
- `title`：取 trim 后非空文本，否则回退为文件名去扩展名。其他 nullable metadata 原样写入（空字符串不额外转 null）。`coverBytes` 为 null/空视为无封面；`coverMime` 归一为小写主类型；扩展名映射 jpeg→jpg、png、webp、gif、bmp、avif、tiff、svg+xml→svg，其余（含未知/null）→bin。
- 封面缓存：目录由 `open` 创建；文件名为 `<sha256>.<ext>`（内容寻址；同字节同 mime 共享一个文件，不同 mime 得不同扩展名文件）；先写同目录随机 `.part` 临时文件再 rename，已存在目标则复用并清理临时文件。无 GC：更新后不再引用的旧封面文件会留在缓存目录。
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
- **未实现**：曲库列表/搜索/排序/定位 API 与 UI（S1-02+）、播放队列/歌单/标签写回、封面缩略图/尺寸变体/GC、文件系统 watcher/自动扫描、同卷 FileID/跨卷移动身份保持、符号链接或 junction 根的 realpath 归一、Unicode NFC、多进程并发写保护/WAL、性能基准。
- **S0 部分**：92 个既有测试在依赖降级后仍全部通过；S0 的未验证项与限制保持上文原样，本次未修复也未宣称它们通过。
- **代码生成环境限制**：见上，本机用 `--force-jit`；升级 build_runner/drift 时复核该问题是否消失并重跑生成、schema/FK 测试与迁移测试。
