# S2-05 共享契约冻结草案（PC → S3/S4）

> 性质：只读分析产出，供 lead/所有者裁定的契约冻结草案；不修改 01/02/PRD、代码、测试或既有证据，不替代实现与验收。
> 时点：**截至 2026-12-28 12:10 左右**（作者独立复跑在 12:12–12:14；落笔约 12:20 观察到 PC2 UI、PC9-A、PC9-B 的未提交改动进入工作树）。本文测试计数以当时已提交基线为准，进行中改动不计入。
> 基线：main @ `7468dd3`（ahead origin/main 28）。已提交：`1582578`（S2-01/04 核心修复）、`7468dd3`（S2-04 UI 修复与 APE/Opus 产品路径）、`b9df15e`（pm_update 126）、`e0260e0`（合规修订）、`e43cc50`（PC9/S4-03 设计）。进行中（未提交，不计入完成）：task-13 PC2 UI、task-18 PC9-A（schema v7/上传存储/目录校验）、task-20 PC9-B（Rust 文件原语）、task-19 本草案。
> 依据：[01-开发计划总纲](../开发计划/01-开发计划总纲.md) §2/§3/§4/§6、[02-V1执行清单与验收](../开发计划/02-V1执行清单与验收.md) S2-05/S3/S4/S5、[pc9-upload-design.md](pc9-upload-design.md)、[tag-writeback-design.md](tag-writeback-design.md)、[PC 优先开发计划](../开发记录/PC优先开发计划.md)、`packages/pm_contract`、`packages/pm_domain`、`packages/pm_update/README.md`、`services/pc_core`、`native/rust_core` 证据与源码；实测见 [S2-05 状态盘点](../evidence/2026-12-28-pc-s2-05-status.md)。

## 0. 结论摘要

- **已实现基线可冻结**：`pm_contract` 0.0.1-s0.6 / `apiVersion` `s0-06`（info/pair/stream 三端点、错误封套与 12 个错误码）；`pm_domain` 0.0.2-s2.02（四模式队列状态机 111 测试 + EQ 规格 v1/19 个黄金向量/170 测试）；`pc_core` schema v6；`pm_update` 0.1.0 的发布资产命名契约。上述内容与本文列明的语义在 S2-05 后作为 S3/S4 的共同基线，变更必须遵循 §2.5 的版本规则。
- **S3/S4 最小新增契约已有设计来源**：上传 5 端点（`init/chunk/status/complete/abort`）、标签写回 3 端点（编辑快照/PATCH/封面暂存）与 `capabilities.upload`/`tagEdit` 由 [pc9-upload-design.md](pc9-upload-design.md) / [tag-writeback-design.md](tag-writeback-design.md) 给出；本文整理为可冻结项并统一鉴权、错误码、字段命名、限制、格式集合与脱敏规则（§2.3/§2.4）。这些端点**尚未实现**，不得对外声称可用。
- **S3 库/歌单/生产流契约尚未实现**：当前 HTTP 只有 S0-06 探针端点，没有 `pm_client`、没有库/歌单/封面 HTTP、`apps/pc` 尚未内嵌服务；探针的 `trackId`（文件名）与媒体白名单（含 ogg/m4a/aac）不是生产契约。本文 §2.2 给出建议路径与语义，**在 S3-02 落成 `pm_contract` 与测试前不视为冻结**；因此 02 S2-05 的“S3 任务可开工”只能算部分满足（S3-05 直接可开工；S3-01 补队列向量后可开工；S3-02/03 需先补此契约）；且 PC-first 决定 App 侧暂缓。
- **需 lead/所有者决定的重点**：lyrics 是否进 V1（设计默认不进）、`.ogg`（默认拒绝）、配对 token 仅内存（默认保持）、`apiVersion` 提升时点（建议 `s2-05` 随首批 wire 变更一次提升）、S3 库/歌单 HTTP 契约归属（建议 S3-02）、队列跨端迁移向量的 JSON 化（S3-01 前补）、Android 依赖/Media3 扩展材料缺口（S5 P1，不阻塞 S2）。逐项默认建议见 §3。
- **冻结规则**：任何 wire 可见变更（新增/改名端点、字段、错误码、能力位语义、状态码）必须升 `apiVersion` 并更新 `pm_contract` 测试；新增字段对旧客户端必须可忽略，对旧服务端必须能缺省；错误封装、Bearer 语义、日志脱敏不得放宽。

## 1. 已实现且冻结的契约

### 1.1 pm_contract（S0-06 基线，包版本 0.0.1-s0.6）

来源：`packages/pm_contract/lib/src/{api.dart,error_codes.dart,models.dart}`，实测 `dart test` **14 passed**（12:12 左右，作者复跑）。

| 项 | 冻结值 |
| --- | --- |
| `ApiMetadata.serviceName` | `personal-music-pc-core` |
| `ApiMetadata.serviceVersion` | `0.0.1-s0.6`（随包实现版本变化，不承载协议兼容判断） |
| `ApiMetadata.apiVersion` | `s0-06`（协议修订；当前只覆盖探针） |
| `ApiMetadata.bearerScheme` | `Bearer` |
| `ApiPaths` | `info=/api/info`、`pair=/api/pair`、`streamPrefix=/api/stream/`；`stream(trackId)` 对 id 做单段 percent-encode |
| token 形状 | 32 随机字节 → 43 位无填充 base64url，`^[A-Za-z0-9_-]{43}$`（`pairingTokenRegExp`） |
| 长度上限 | `maxPinLength=128`、`maxDeviceNameLength=128`（PIN 精确比较不 trim；deviceName trim 后非空且 ≤128） |

**已实现端点与行为（冻结）**

| 方法/路径 | 鉴权 | 成功 | 关键约束 |
| --- | --- | --- | --- |
| `GET /api/info` | 无 | 200 `ServerInfo`：`service/version/apiVersion/capabilities/trackCount` | 不得含凭据、路径、曲目名、已配对设备；当前 `trackCount` 来自探针快照 |
| `POST /api/pair` | 无（PIN） | 201 `PairResponse`：`{token, tokenType:"Bearer"}` | JSON body ≤4096 B；PIN 一次性、TTL、错误次数锁定；错误 400 `INVALID_REQUEST`、401 `PIN_INVALID/PIN_EXPIRED/PIN_ALREADY_USED`、413 `PAYLOAD_TOO_LARGE`、429 `PIN_LOCKED` + `Retry-After`；PIN 原始值不落日志 |
| `GET/HEAD /api/stream/<trackId>` | Bearer | 200/206 音频字节 | 单 Range（闭区间/开放结尾/后缀）；越界或非法 → 416 `RANGE_NOT_SATISFIABLE` + `Content-Range: bytes */<size>`；`Accept-Ranges: bytes`；强 ETag `"<mtime微秒hex>-<sizehex>"`；HEAD 只回头；404 `TRACK_NOT_FOUND`；401 `UNAUTHORIZED` + `WWW-Authenticate: Bearer` |
| 路由兜底 | — | 404 `NOT_FOUND`；错误方法 405 `METHOD_NOT_ALLOWED` + `Allow` | — |

- **错误封套**：所有非成功 JSON 响应为 `{"error":{"code":"...","message":"..."}}`；`code` 必须非空、稳定；`message` 非空、面向用户，不承载程序判断。客户端必须容忍未知 `code`（按状态码/通用错误处理）。
- **现有错误码（12）**：`INVALID_REQUEST`、`PAYLOAD_TOO_LARGE`、`UNAUTHORIZED`、`PIN_INVALID`、`PIN_EXPIRED`、`PIN_ALREADY_USED`、`PIN_LOCKED`、`NOT_FOUND`、`METHOD_NOT_ALLOWED`、`TRACK_NOT_FOUND`、`RANGE_NOT_SATISFIABLE`、`INTERNAL_ERROR`。既有码不得改义或复用为新语义。
- **模型**：`PairRequest`（pin 原样、deviceName trim 后 1..128）、`PairResponse`（token 43 位、tokenType 必须 `Bearer`）、`ServerCapabilities`（当前必填 4 个布尔：`pairing/bearerAuth/byteRanges/etag`，`fromJson` 缺任一即抛错）、`ServerInfo`（5 字段均按严格类型解析）。新增能力位必须以**可选、缺省 false** 方式加，不能改变这 4 个既有字段的必填性。
- **配对/鉴权实现基线**（`services/pc_core/lib/src/pairing.dart`、`config.dart`、`server.dart`）：PIN 默认从服务启动计 300 s 有效、一次性、默认 5 次错误锁 60 s（常量时间比较摘要）；token 只保存 SHA-256 摘要、仅内存，进程退出即失效；默认绑定 `127.0.0.1:8765`，LAN 需显式放开；错误不泄露 token/路径；请求日志只有 `method + 路由模板 + status + ms`。
- **探针语义不是生产语义**：`TrackRepository` 的 id 是文件名 basename、启动时快照、只读目录、媒体扩展含 `ogg/oga/m4a/aac`，且没有 `.ape`。生产流必须改用稳定 `trackId` + 曲库查询 + 5 格式 allowlist（§2.2），不得把探针的 id 或 MIME 规则带进 S3。

### 1.2 pm_domain（包版本 0.0.2-s2.02）

纯 Dart、无 Flutter/IO/持久化运行时依赖；`dart test` 实测 **281 passed**（作者 12:12 复跑；111 队列 + 170 EQ）。

**四模式与队列状态机（S1-03 冻结，111 测试）**

- `PlaybackMode` 线名即枚举名：`sequential`（顺序）、`repeatAll`（列表循环）、`repeatOne`（单曲循环）、`shuffle`（随机）；UI 标签/说明为中文，持久化在 PC `playback_state.play_mode`，按端独立。
- `trackIds` 始终是用户队列顺序；切模式、自动前进、手动切歌都不重排队列；随机只改“播放编排”（`shuffleHistory`），不改队列。
- 不变量：空队列 `currentIndex=-1`、`currentTrackId=null`、历史为空；非空队列 `0 ≤ currentIndex < length`；非 shuffle 历史为空；shuffle 历史在本轮内不重复且末项为当前曲；恢复时不持久化历史，shuffle 从当前曲重新开始。
- `nextAuto`：顺序到末尾停止并保留当前索引；列表循环回绕并在仅当前可播时重播；单曲循环仅当前可播时重播，否则停止；随机从本轮未访问的可播项中均匀抽取，轮尽后从其余可播项重开一轮。`nextManual` 除随机外遵循列表循环表，随机取未访问项；当前曲不是手动切换目标，无其他可播项时 blocked；`previousManual` 在随机下只回退历史，无更早可播项时 blocked。不可播项由调用方 `isPlayable` 判定并可跳过（`skipped` 计数）。
- 队列编辑：`removeAt`、`move`、`clearKeepingCurrent` 返回 `QueueEditResult{applied,currentChanged,positionReset,becameEmpty}`；任何已应用编辑都重置 shuffle 历史；`QueueMove{kind:moved|replayed|stopped|blocked, fromIndex,toIndex,trackId,skipped}`。
- **共享方式**：语义与测试当前只在 Dart 包内；**没有**供 Kotlin 共用的 JSON 迁移向量文件（EQ 才有）。S3-01 若恢复，必须先补队列向量集（建议 `testdata/queue/v1/`）或用同一测试清单驱动 Dart/Kotlin 契约测试；在此之前不能声称“双端已共享向量验证”。

**EQ 规格 v1（S2-02 冻结，170 测试）**

- 单一真源：`packages/pm_domain/lib/src/dsp/eq_dsp.dart`；`eqSpecVersion=1`；规格/预设/向量位于 `packages/pm_domain/testdata/dsp/v1/{spec.json,presets.json,vectors.json,manifest.json}`；生成器 `tool/generate_eq_vectors.dart`；manifest 固定哈希：spec `cc10cc62…6177c`、presets `b543c405…bca06`、vectors `2f2be23b…3bf2b`。
- 结构：10 段 RBJ peaking，中心频率 31.25/62.5/125/250/500/1000/2000/4000/8000/16000 Hz，Q=1.414；单段增益 ±12 dB、步进 0.5 dB；preamp -24..+12 dB、步进 0.5 dB、自动规则 `preampDb=-max(0,max(bandGains))`；处理顺序 input → preamp → band0..band9 → output；DF I、各声道独立状态。
- 规则：`bypass = !enabled || (preampDb==0 && 全部 bandGains==0)`；bypass 输出为输入逐位拷贝；`f ≥ 0.49×sampleRate` 的段用恒等系数并跳过；0 dB 段处理时跳过但系数仍按 RBJ 给出；系数按当前流采样率计算；f64 参考，平台 f32 比对容差：系数相对 1e-6、输出绝对 1e-4、bypass 逐位。
- 8 个内置预设（wire id）：`flat`、`pop`、`rock`、`classical`、`jazz`、`electronic`、`vocal`、`bass`（含 `name/tagline/bandGains/preampDb`）；夜听/参数 EQ/三档/自定义预设/ReplayGain 等属 M2，不在 v1。
- 19 个黄金向量（64 帧单声道 f64 内联数组；含 1 kHz 手动增益、bypass、32 kHz/Nyquist guard、96 kHz）；Dart 参考与 Rust 生产实现已按同一向量验证；Kotlin（S3-05）未实现，S3 消费同一 JSON/容差。
- **版本规则**：任何频段/Q/增益域/公式/bypass/处理顺序/预设变更都必须升 `eqSpecVersion` 并新增向量，旧向量保留；不得就地改 v1。

### 1.3 发布与更新资产命名（与 pm_update 契约一致，冻结）

来源：[packages/pm_update/README.md](../../packages/pm_update/README.md)「发布契约」；`pm_update` 0.1.0，实测 **126 passed**。

| 用途 | 精确文件名 | 规则 |
| --- | --- | --- |
| 稳定 tag | `vMAJOR.MINOR.PATCH` | 仅稳定版；不接受预发布/build/缺 v；draft/prerelease 视为无正式发布 |
| Windows x64 安装包 | `personal-music-<MAJOR>.<MINOR>.<PATCH>-windows-x64-setup.exe` | 版本号不带 v；精确大小写；不匹配 .msi/portable/分架构包 |
| Android 通用 APK | `personal-music-<MAJOR>.<MINOR>.<PATCH>-android-universal.apk` | 仅 universal；只提供分架构 APK 时客户端按 noAsset |
| 校验清单 | `SHA256SUMS.txt` | 稳定 Release 必需；客户端本版不下载/不校验，由发布流水线强制 |

- 每个稳定 Release 必须同时包含 Windows 安装包、Android universal APK、`SHA256SUMS.txt`；0 个或 ≥2 个匹配资产都按 `noAsset`，不猜后缀/大小写/版本/架构。更新核心忽略 API 响应中的下载 URL，只打开固定 Releases 页面；不自动下载/安装/校验 SHA。
- 没有真实 Release 验证；发布流水线（S5-03）尚未实现，`pm_update` 也尚未进入 CI。资产命名以 README 为唯一规范，S5-03 必须对齐（资产名不带 v）。Windows 默认不签名并如实披露；Android 发布签名必做；versionName/versionCode 与 tag 对应。
- 尚无 iOS 目标；iOS 不在 V1 发布契约内，不新增 iOS 资产名/平台枚举。

## 2. S3/S4 最小新增契约（建议冻结；除标注外均未实现）

### 2.1 通用规则（建议自 S2-05 起冻结）

- **传输**：HTTP/1.1，JSON 使用 UTF-8，`Content-Type: application/json; charset=utf-8`；二进制体用 `application/octet-stream`。只做局域网明文 HTTP + Bearer；不实现 HTTPS/TLS、WAN、Tailscale、mDNS、QR、SSE、通用幂等响应回放表、设备 CRUD。Android 只对用户配置的私网放开 cleartext；PC 仅在用户显式启用 LAN 时绑定非回环地址并处理防火墙提示。
- **鉴权**：仅 `GET /api/info` 与 `POST /api/pair` 不要求 Bearer；所有其它端点（库、歌单、流、封面、上传、标签写回）必须先验证 Bearer 再查资源，未授权不得泄露资源是否存在。token 形状与 43 位规则沿用 `pm_contract`；失败 401，body `UNAUTHORIZED`，响应头 `WWW-Authenticate: Bearer`。
- **token 生命周期**：V1 保持**仅内存、只存 SHA-256 摘要**；PC 进程重启后旧 token 全部失效，手机必须重新配对；上传任务、临时文件、曲库数据不随 token 失效而丢失，PC 端恢复/清理不依赖手机在线。PC 端“解除配对”必须能立即使已发 token 失效（清除内存记录并停止接受）；不实现设备列表/设备 CRUD。配对 PIN 由 PC 生成/展示、一次性、TTL、错误锁定；同一 `/api/pair` 线格式与错误码不变。
- **请求 ID 与条件写**：幂等键统一 8–64 位 `[A-Za-z0-9_-]`；上传在 init body 用 `requestId`，标签写回/歌单写请求用 `Idempotency-Key` 头。条件写用 `If-Match: "<version>"`（十进制版本，带引号）；版本不符返回 412，响应体在错误封套之外附 `current` 最新实体；客户端保留草稿并显式选择重新载入或基于最新版重试，不静默覆盖。
- **错误封套**：沿用 `{"error":{"code","message"}}`；错误码稳定、ASCII 大写蛇形；`message` 不承载逻辑判断。状态码只用：200/201/204、400、401、403、404、405、409、410、411、413、415、416、422、429、500、507。未知路径 404 `NOT_FOUND`；错误方法 405 + `Allow`；未捕获异常 500 `INTERNAL_ERROR`。
- **脱敏（硬约束）**：日志与错误消息不得含完整/目录路径、token、PIN、文件名中的目录部分、标签原文、封面字节；上传/写回日志只记 `method + 路由模板 + status + ms`（模板如 `/api/upload/<taskId>/chunk`、`/api/tracks/<trackId>/edit`），不记查询值、请求体、原始文件名、任务 ID 以外的输入。`error.message` 可含至多一个文件名（供用户定位），不含目录、token、标签原文；内部错误统一通用文案，不回显异常/SQLite/OS 文本。Rust 错误只返 `CODE: 安全消息`。
- **V1 不做（避免被顺手加进契约）**：收藏/最近跨端接口与同步、播放队列/模式跨端同步、在线/本地歌词与歌词写回、CUE、批量标签编辑、文件重命名/移动/格式转换、SSE/实时事件、通用幂等回放表、设备 CRUD、App 离线歌单/outbox；`pm_domain` 的队列/模式按端本地持久化，不经 HTTP 同步。
- **版本与能力**：`ServerCapabilities` 只增可选布尔 `upload`、`tagEdit`（缺省 false；旧客户端应忽略未知键，新客户端对缺失键按 false）。端点未挂载时能力位必须 false，路由 404；不得出现“能力为 true 但端点不可用”。`/api/info` 仍不得泄露路径/曲目名/设备。`apiVersion` 升版规则见 §2.5。

### 2.2 S3 库/歌单/流（建议草案；S3-02 落成前不算冻结）

> 现状：这些端点均不存在；`apps/pc` 不启动 HTTP，`pm_client` 包尚未创建。以下为最小闭包建议，字段用 camelCase，路径沿用现有 `/api/stream/` 与标签写回的 `/api/tracks/...` 风格。S3-02 应先补 `pm_contract` DTO/错误码与 shelf 测试宿主，再让 S3-03 消费。

| 方法 | 路径（建议） | 鉴权 | 成功响应 | 说明 |
| --- | --- | --- | --- | --- |
| GET | `/api/library/tracks` | Bearer | 200 `TrackPage` | `search`、`sort`（custom/title/artist/album/year/duration/recentlyAdded）、`direction`（asc/desc）、`limit`（1..200，默认 50）、`cursor`、`backward`、`locate=<trackId>` |
| GET | `/api/library/tracks/<trackId>` | Bearer | 200 `Track` | 未知 → 404 `TRACK_NOT_FOUND`；missing 行返回 `isMissing=true` |
| GET | `/api/library/tracks/<trackId>/cover` | Bearer | 200 图片字节 | `size=128/256/512`；无封面 → 404；ETag 由封面 sha/版本导出 |
| GET | `/api/library/albums` | Bearer | 200 `{albums:[AlbumSummary]}` | 按专辑名/专辑艺人分组，口径同 `LibraryStore.listAlbums` |
| GET | `/api/stream/<trackId>` | Bearer | 200/206 音频 | 复用既有路径；生产 `trackId` 必须是稳定 UUID，非文件名；单 Range/HEAD/416/ETag 同 §1.1 |
| GET | `/api/playlists` | Bearer | 200 `{playlists:[PlaylistSummary]}` | 按创建顺序；V1 不分页（建议，需复核规模） |
| POST | `/api/playlists` | Bearer | 201 `PlaylistDetail` | `Idempotency-Key`；body `{name,description?,trackIds?}`；名称 1–60、描述 0–300（Dart UTF-16 code units） |
| GET | `/api/playlists/<playlistId>` | Bearer | 200 `PlaylistDetail` | 未知 → 404 `NOT_FOUND` |
| PATCH | `/api/playlists/<playlistId>` | Bearer | 200 `PlaylistDetail` | `If-Match` + `Idempotency-Key`；body `{name,description}`；412 附 `current` |
| DELETE | `/api/playlists/<playlistId>` | Bearer | 204/200 | `If-Match`；只删歌单，不删文件/曲目/队列 |
| POST | `/api/playlists/<playlistId>/items` | Bearer | 200 `PlaylistDetail` | `If-Match` + `Idempotency-Key`；body `{trackIds}`；去重保序、仅追加、至少有新增才 version+1 |
| POST | `/api/playlists/<playlistId>/items/remove` | Bearer | 200 `PlaylistDetail` | 用 POST 承载批量 body（避免 DELETE body 兼容问题）；`If-Match` + `Idempotency-Key`；未知/不在歌单的 ID 忽略，实际移除才 version+1 |

- **查询语义**：必须与 PC `LibraryStore` S1-02 一致——排序键为 NFC→全半角→小写→拼音→空白折叠→数字补零 12 位；搜索只做 `search_text` 子串（不转拼音、LIKE 转义）；`total` 与 cursor 无关、包含 missing；`limit` 夹取 1..200；游标是不透明的签名键集游标，含查询指纹；按 store 实例随机密钥签名，PC 重启/换 store 后旧 cursor 无效（此时 token 也已随重启失效，App 重新配对并从第一页取）。`locate` 返回包含目标的居中连续页与 `anchorIndex`，目标未知/被搜索排除时返回空页但 `total` 仍为匹配总数（同 store）。App 不得本地重排。
- **Track 字段建议**：`trackId,title,artist,album,albumArtist,genre,year,trackNumber,discNumber,durationMs,sampleRate,channels,bitDepth,coverSha256,coverMime,isMissing,addedAt,updatedAt`（`albumArtist/discNumber` 供显示；是否暴露由 S3-02 决定）。`TrackPage`：`{tracks,total,nextCursor,previousCursor,anchorIndex}`。`AlbumSummary`：`{album,albumArtist,trackCount,year,coverSha256,coverMime}`。
- **封面**：服务端按 128/256/512 变体返回（缺失/不支持尺寸回退原图）；不接受任意路径；鉴权后才查曲目；响应加缓存头/ETag，写回或扫描使封面 sha 变化后旧 ETag 失效。
- **生产格式/流**：曲库、上传、写回、流统一只认 `.mp3/.flac/.wav/.ape/.opus`（大小写不敏感）；`.ogg` 不是允许扩展（见 §3 G2）。建议流 Content-Type：mp3=`audio/mpeg`、flac=`audio/flac`、wav=`audio/wav`、ape=`audio/x-ape`、opus=`audio/ogg`（S3-02 最终冻结）。探针的 ogg/m4a/aac 映射只属 S0-06 探针，S3 要改掉。
- **歌单语义**：实现口径必须同 `LibraryStore` S1-05：名称 trim 后 1–60、描述 trim 后 0–300（UTF-16 code units）；`trackIds` 先去重保序；create/add 的未知 trackId 非法；remove 不要求曲目存在/在歌单；`version` 仅在实际改变时 +1（更新信息即使文本相同也 +1，除非实现前另行决定）；空歌单允许；历史 `create_request_id` 幂等返回既有歌单；缺失曲目仍展示且 `track` 可为 null。HTTP 的幂等/错误码映射（同键不同载荷、`If-Match` 缺失、校验顺序）需在 S3-02 写死并加测试；建议校验先于存在/版本，未知实体 404 先于 412。
- **PC 本地/HTTP 边界**：库、歌单的“唯一真源”仍是 PC SQLite；App 只保存只读缓存/草稿，不建立可编辑共享副本与 outbox；断线/401 显示未连接与重试，不显示旧数据冒充在线。歌曲播放队列/模式是各端本地状态（App 由 Media3 服务持有），不通过库端点同步。

### 2.3 S4 上传（PC9）契约

来源：[pc9-upload-design.md](pc9-upload-design.md) §5–§6。**实现状态：PC9-A/PC9-B 进行中（未提交），PC9-C/D 未开始，端点不可用。** 冻结建议如下（与设计稿一致）：

**端点**

| 方法/路径 | 语义 | 成功 |
| --- | --- | --- |
| `POST /api/upload/init` | JSON ≤16 KiB；body `{requestId,fileName,size,sha256}` | 201 `{status:"upload",taskId,state:"receiving",chunkSize:4194304,offsetBytes:0,sizeBytes,sha256,fileName,expiresAt}`；已知内容 200 `{status:"duplicate",trackId}`；同 requestId 重放 200 返回原任务快照（含当前 offset） |
| `PUT /api/upload/<taskId>/chunk?offset=N` | 原始字节，必须带 `Content-Length`；服务端先鉴权、再查任务、再校验 offset/长度；顺序追加、不支持并行/随机写 | 200 `{taskId,offsetBytes,state:"receiving"}`；416 时附 `Upload-Offset`、`Upload-Expires` 响应头 |
| `GET /api/upload/<taskId>/status` | 查询任务状态 | 200 `{status:"upload" 或 "duplicate",taskId,state,offsetBytes,sizeBytes,sha256,fileName,finalName?,trackId?,duplicate?,error?{code,message},expiresAt,recovered}` |
| `POST /api/upload/<taskId>/complete` | 空 body 或 `{}`；同步校验/去重/不覆盖改名/入库；不 fire-and-forget | 200 `{status:"completed",taskId,trackId,fileName,finalName}` 或 `{status:"duplicate",taskId,trackId}`；再次 complete 幂等返回同结果 |
| `POST /api/upload/<taskId>/abort` | 仅 receiving 可中止；删除临时文件并置 aborted；已 aborted 幂等 | 200 `{taskId,state:"aborted"}` |

**常量/约束（冻结）**：`chunkSize=4 MiB（4,194,304 B）`；`maxUploadBytes=2 GiB（2,147,483,648 B）`；`1 ≤ size ≤ max`；单块 `1..chunkSize`，`Content-Length` 必须存在；`offset` 必须等于任务当前 `offsetBytes` 且 `offset+length ≤ size`；init JSON ≤16 KiB；接收空闲 TTL 24 h、终态保留 7 d、后缀重试最多 99 次、空间安全余量 64 MiB；任务 `state` 枚举 `receiving|merging|completed|duplicate|failed|aborted|expired`；`taskId` 为 UUID v4；`sha256` 小写 64 hex（输入可大写，存储小写）。

**文件名/格式**：客户端只传原始文件名；服务端取 basename、NFC、去 Windows 非法字符/尾部点空格、保留设备名前缀 `_`、展示名 ≤120 字符；**扩展名只允许 `mp3`/`flac`/`wav`/`ape`/`opus`**（转小写）；`.ogg` 不接受（只解 Ogg Opus，lofty 可写 Vorbis 但无法靠扩展区分；Opus 请用 `.opus`）。文件内容再由 `AudioUploadInspector` 嗅探校验；失败返回 `UPLOAD_UNSUPPORTED_MEDIA`，不入库。

**状态码/错误码（附录到 `ApiErrorCodes`）**

| HTTP | 错误码 | 场景 |
| --- | --- | --- |
| 400 | `INVALID_REQUEST`、`UPLOAD_INVALID_FILE_NAME` | JSON 形状/文件名非法 |
| 401 | `UNAUTHORIZED` | 缺/错 Bearer（含 PC 重启后旧 token） |
| 403 | `UPLOAD_FORBIDDEN_REMOTE` | 连接来源非回环/私网/链路本地（上传只允许 LAN） |
| 404 | `UPLOAD_NOT_FOUND` | 任务不存在/已清理 |
| 409 | `UPLOAD_REQUEST_CONFLICT`、`UPLOAD_STATE_CONFLICT`、`UPLOAD_DIR_UNAVAILABLE`、`UPLOAD_INCOMPLETE`、`UPLOAD_REQUEST_IN_PROGRESS` | 同 requestId 不同载荷/状态不符/目录失效/未传完/并发 |
| 410 | `UPLOAD_EXPIRED` | 过期或已清理 |
| 411 | `LENGTH_REQUIRED` | chunk 缺 Content-Length |
| 413 | `PAYLOAD_TOO_LARGE` | 超块/越界/init 超限 |
| 415 | `UPLOAD_UNSUPPORTED_MEDIA` | 扩展名或内容不支持 |
| 416 | `UPLOAD_OFFSET_MISMATCH` | offset 不符，附 `Upload-Offset`/`Upload-Expires` |
| 422 | `UPLOAD_CHECKSUM_MISMATCH` | 大小/SHA 校验失败（任务置 failed） |
| 500 | `UPLOAD_IO_ERROR`、`INTERNAL_ERROR` | I/O 或未捕获异常 |
| 507 | `UPLOAD_INSUFFICIENT_SPACE` | 空间不足（不推进 offset/不建任务） |

**语义要点**：requestId 唯一约束就是幂等（同 requestId 重放 init 返回原任务快照，目录变更不影响旧任务；不同载荷 409）；任务在创建时固定目标目录；init 只依赖已保存设置/默认解析，**默认目录允许自动创建，显式设置的目录失效不回退默认**（409 `UPLOAD_DIR_UNAVAILABLE`）；目录校验/保存不暴露 HTTP；complete 同步执行校验→去重→先落库 `merging`+最终路径→同卷不覆盖改名→入库事务；改名后入库前崩溃可恢复前滚，不重复/不孤儿；永不覆盖已有文件；只删除自己命名/校验过的临时文件；旧文件从不会被清理。上传路由挂载在 S3-02 的同一 `PcCoreServer` 上（不另起端口/不进 S0-06 探针 CLI），通过可注入 `UploadService`；未挂载 → 404 且 `capabilities.upload=false`。日志只记路由模板。

### 2.4 S4 标签写回（S4-03/App3）契约

来源：[tag-writeback-design.md](tag-writeback-design.md) §2–§6。**实现状态：未开始（设计已提交 e43cc50）。** PC 标签编辑器 UI 属 1.x；App3 是未来 HTTP 前端。

**端点**

| 方法/路径 | 语义 | 成功 |
| --- | --- | --- |
| `GET /api/tracks/<trackId>/edit` | 返回编辑快照（只读） | 200 `TrackEditSnapshot`；响应头 `ETag: "<metadataVersion>"` |
| `PATCH /api/tracks/<trackId>/edit` | 头 `If-Match: "<baseVersion>"`、`Idempotency-Key: <requestId>`；body `{"fields":{...仅改动...},"cover":{"mode":"keep"/"set"/"remove","stageId":"..."}}` | 200 新 `TrackEditSnapshot`；412 响应体 `{"error":{"code":"PRECONDITION_FAILED",...},"current":<最新快照>}` |
| `POST /api/covers/stage` | 原始图片字节；`Content-Type: image/jpeg`、`image/png`、`image/webp`；body ≤10 MiB | 201 `{stageId,sha256,mime:"image/jpeg",sizeBytes,expiresAt}`；暂存不改曲目/不升版本 |

**TrackEditSnapshot（wire 字段）**：`trackId, metadataVersion, fields{当前可编辑字段值}, coverSha256, capabilities{readable, writable, reason, encoding{status}, coverWritable, coverReason, playable}`；不含 PC 路径。`fields` 首版白名单：`title, artist, album, genre, year, trackNumber`（仅当前值；封面走 `coverSha256`/`cover`）；`albumArtist/discNumber` 不在首版；**lyrics 不在首版**——因为当前 schema 无列、无读取/显示路径，与 01 §2.4 冲突，需所有者确认后才能加（若加，须同时加 DB 列、扫描/显示/UI/写回/能力与测试并重估，见 §3 G1）。

**字段语义**：`fields` 只含改动字段；`null` 表示清除该字段；未列字段不改；空对象可（只改封面或幂等）；值与类型须通过白名单与长度校验；`title` 清除后 DB 按现有回退使用文件名；文本写入必须能无损表达（lofty `lossy_text_encoding=false`、`implicit_truncation=false`，回读不等即失败）；封面 `keep/set/remove` 与文本在**同一任务、同一次版本递增**中提交，任一失败全不变。`If-Match` 版本不符在任何修改前返回 412，附最新快照，不建任务、不认领 stage；`Idempotency-Key` 同键同载荷重放返回既有结果（completed 返回当前快照、不重复 +1；failed 返回同错）；`requestId` 长度/字符集同 §2.1。

**能力/编码**：`readable`/`writable` 分开；可写格式仅 `mp3/flac/wav/ape/opus`；先看 lofty 解析与内容嗅探，再与应用允许集合取交集；不在集合中一律只读（原因可见）；GBK/可疑/非法编码或无法判定 → 整首只读（fail-closed），**不允许只改部分干净字段**；V1 不做转码 UI。`encoding.status` 枚举建议 `clean|suspected_gbk|invalid_utf8|unknown`；`reason` 枚举（`writable=false` 时）建议 `FORMAT_NOT_SUPPORTED|ENCODING_SUSPECTED|ENCODING_UNVERIFIED|SHARED_FILE_READONLY|FILE_MISSING|FILE_UNREADABLE`，`coverReason` 同集合加 `COVER_INVALID|COVER_TOO_LARGE`；这些枚举在 WB-D 落地时冻结并写入 `pm_contract`（当前设计未给完整枚举，属缺口 G9）。

**HTTP 状态/错误码**（设计稿 §5.5/§6 给出的映射；具体码表待 WB-D 固化）：400 `INVALID_REQUEST`（JSON/头格式）、401 `UNAUTHORIZED`、404 `TRACK_NOT_FOUND`、409 `REQUEST_ID_CONFLICT`/`TRACK_BUSY`/`TRACK_CHANGED_EXTERNALLY`/`NOT_WRITABLE`/`SHARED_FILE_READONLY`、410 `COVER_STAGE_EXPIRED`、412 `PRECONDITION_FAILED`（附 `current`）、413 `PAYLOAD_TOO_LARGE`、415 不支持的封面类型（建议 `UNSUPPORTED_MEDIA`，新增码待定）、422 `INVALID_FIELDS`/`COVER_INVALID`/`COVER_TOO_LARGE`、507 空间不足（建议复用/新增 `INSUFFICIENT_STORAGE` 或 `DISK_FULL`，待定）、500 `INTERNAL_ERROR`（I/O 细节只记内部）。能力只读不报错，快照 `writable=false`；实际 PATCH 只读返回 409 `NOT_WRITABLE`。

**封面暂存**：只接受 JPEG/PNG/WebP，Dart 解码校验、最大边 4096、统一转 JPEG q85、去 EXIF、输出 ≤5 MiB、原始 body ≤10 MiB；TTL 2 h；stage 只能被一个任务认领；失败/过期自动清理；stage 不直接改曲目、不升版本，App 失败时保留草稿，暂存过期则需重传。**字段上限**：设计稿只写“白名单/长度/类型”，未给出具体数值；建议在 WB-D 前由 lead 冻结（初值建议：title/artist/album 各 ≤512 Unicode 码点，genre ≤255，year 为整数或 null，trackNumber 为整数或 null，禁止 NUL/控制字符；以 lofty 回读无损为准），见 §3 G9。

**内部状态不暴露为 wire**：`tag_write_jobs` 的 `preparing/replacing/rolling_back/finalizing/completed/failed/rolled_back` 与 journal/备份名是服务端实现细节；HTTP 只暴露同步结果、错误码与 412 快照。写回完成后必须更新 `metadata_version`、内容哈希、最终 FileID/大小/mtime 与封面缓存；轨道 ID/收藏/歌单/手动顺序/最近/队列不断。

### 2.5 capabilities 与 apiVersion

- `ServerCapabilities` 增加可选布尔 `upload`、`tagEdit`：缺省 false；旧客户端忽略未知键；新客户端兼容旧服务端缺字段；仅当对应路由已挂载且服务可用时为 true。`GET /api/info` 的既有 4 个布尔继续必填。`trackCount` 的生产语义建议为库内全部行（含 missing，与 PC `countTracks()` 一致，需 S3-02 定稿）。
- `apiVersion`：当前 `s0-06` 只描述探针。建议约定下一个协议修订为 `s2-05`，**在首批新增 wire 可见字段/端点合入的同一次变更中提升**（例如新增 `capabilities.upload/tagEdit` 或首个库端点时），并在 `pm_contract` 测试与本文更新；在未改变实际响应前保持 `s0-06`，避免宣称未实现能力。若 lead 选择在 S2-05 文档冻结时立即提升，则必须同时把新增字段做成可选、默认 false，并确认旧测试/客户端兼容。无论哪种，禁止“wire 已变但 apiVersion 不变”。

### 2.6 日志与错误消息（跨 S3/S4 的统一要求）

- 请求日志：`method + 路由模板 + status + ms`；模板用占位符（`/api/upload/<taskId>/chunk`、`/api/tracks/<trackId>/edit`、`/api/playlists/<playlistId>`）；不记录查询串、原始文件名、请求体、标签文本、token、PIN。
- 错误 body：`message` 不出现完整路径/目录/token/PIN/标签原文；可含至多一个文件名（仅写回错误按设计允许）；内部错误使用通用文案，不返回堆栈/SQLite/OS 原始错误/Sidecar stderr；Rust→Dart 错误只传 `CODE: 安全消息`。
- 上传任务 `error.code` 用稳定码、`error.message` 用户安全；写回失败不得假成功，不得返回部分成功；日志不得成为绕过脱敏的通道。

## 3. 契约缺口/未决清单（逐项默认执行建议）

| # | 事项 | 现状/影响 | 建议默认（需 lead/所有者确认） | 决定人 |
| --- | --- | --- | --- | --- |
| G1 | **lyrics 是否进 V1** | PRD §3.7 与 01 §2.2 的 App3 字段含“歌词（LRC）”；设计稿首版明确不含（tracks 无列、无读取/显示路径），且 01 §2.4 把歌词列为 1.x，存在范围冲突 | **默认 V1 不含 lyrics**：字段白名单保持 6 项 + 封面；在 01 §2.2/02 App3 中把“歌词”标为例外或删除（需所有者确认）。若坚持进 V1，必须加列/扫描/显示/写回/能力/测试并重估工期、换出等量工作；不得在 App 里放“歌词”编辑框却无写回 | 所有者/lead |
| G2 | **`.ogg` 是否接受** | sidecar 只解 Ogg Opus；lofty 能写 Ogg Vorbis，无法只按扩展名区分；扫描/上传/写回若收 `.ogg` 可能入库不可播/误写 | **默认拒绝 `.ogg/.oga`**（扫描、上传、写回、流一致），Opus 用 `.opus` 扩展；后续若要收 `.ogg`，先做内容嗅探（Opus/Vorbis 区分）并同时改扫描/上传/解码/写回与测试。S0-06 探针的 ogg 映射保留仅作探针 | lead（技术默认） |
| G3 | **Android 依赖与 Media3 FFmpeg 扩展材料** | 合规 P1：Android Gradle/Maven（Media3 1.11.2、AndroidX、Kotlin 等）与 FFmpeg 扩展可重链接材料未进通知/SBOM；S3-04/S5-02 阻塞；当前 PC-first 暂缓 Android | **保持为 S5 发布门禁阻塞项**，不因 S2 通过而稀释；所有者决定 Android 恢复时排期。S2-05 不要求关闭；恢复 Android 的顺序为：S3-04 工具链/扩展/材料 → 重新生成 SBOM/声明 → S5 发布 | 所有者/lead |
| G4 | **HTTP 宿主、库/歌单接口、`pm_client`、解除配对/PIN 重发未实现** | 当前只有探针 3 端点；`apps/pc` 不启 HTTP；无 `pm_client`；`PairingService` 固定 PIN 且只消费一次，无解除/重发 API。S3-02/03 的真实远程功能无法开始 | **默认由 S3-02 负责**：在 `apps/pc` 内嵌同一 `PcCoreServer`（含库/歌单/流/封面路由、可注入上传/写回服务），先加 §2.2 DTO 与 shelf 测试；补 PC 端“重新生成 PIN/解除配对”本地动作（清空 token、停止接受旧 token）；新建 `pm_client`（仅依赖 `pm_contract`）。在 S3-02 完成前 S3-03 不得开工；PC-first 下 S3 App 暂缓时，此项为恢复 Android 的前置 | lead/S3-02 |
| G5 | **配对 token 仅内存** | 01 §3.4/设计明确 V1 子集；PC 重启后手机必须重新配对；影响 App 首次连接/401 流程与用户体验 | **默认保持仅内存**（不上持久化 token/设备表）；在 App 端把 401/连接失败映射为“重新配对”明确状态，不展示“已配对”假象；PC 重启后上传任务/临时文件仍在，恢复不依赖手机；若所有者要求跨重启免配对，需新增安全存储/设备标识/撤销设计并评估范围 | 所有者/lead |
| G6 | **apiVersion 是否/何时提升** | 设计稿要求“在 S2-05 冻结时提升”；当前代码仍 `s0-06`；新增 capabilities/路由后必须变更 | **默认**：冻结下一个修订名 `s2-05`，在首批 wire 可见新增（capabilities.upload/tagEdit 或库端点）合入时与 `pm_contract` 测试同步提升；在未改变实际响应前保持 `s0-06`。若 lead 要求 S2-05 立即提升，则同一提交须把新字段做成可选、默认 false，并更新全部测试/客户端兼容说明 | lead |
| G7 | **上传/写回实现后的端到端契约测试** | 设计稿 §8/§7 已列大量测试，但尚无实现；契约层跨 `pm_contract` ↔ server ↔ App/客户端未验证 | 实现后必须补：① `pm_contract` 序列化/反序列化 + 未知字段忽略 + 可选能力缺省；② shelf 真实 HTTP 宿主测试（Bearer/localhost/远端 403、全部状态码/错误码、requestId 幂等、If-Match/412 带 current、chunk 4 MiB 边界、2 GiB 校验、并发、崩溃恢复、日志脱敏）；③ App/客户端契约测试（`pm_client`+模型，服务端 mock/真实宿主）；④ 写回/上传的失败注入与重启跨 token 生命周期测试；不得只用单元 mock 代替 | lead/实现者 |
| G8 | **iOS 不存在** | 01 §2.4 明确不承诺；当前无 iOS 工程/目标 | **默认不纳入 V1**：不新增 iOS 平台枚举/资产名/端点分支；文档继续写“以后（不承诺）”。若未来支持，需另立范围与发布契约 | 所有者（如要改变） |
| G9 | **标签写回未定细项**：字段长度上限、能力 `reason`/`encoding` 枚举、封面暂存错误码与 412 之外的码表、`title` 是否允许清空、`trackNumber/year` 范围 | 设计稿给出白名单/失败码/上限原则，但未给完整数值/枚举；WB-D 无法直接落 `pm_contract` | 建议按 §2.4 初值冻结（title/artist/album ≤512 码点、genre ≤255、year/trackNumber 整数或 null，允许 null 清除、禁止 NUL/控制字符；`encoding.status`/reason 枚举如 §2.4）；WB-D 前由 lead 确认并加进 `ApiErrorCodes`；若实现前仍无决定，先按“只读不写”提供快照并暂缓 PATCH，避免假能力 | lead/WB-D |
| G10 | **队列跨端共享向量缺失** | 01 §3.2 要求 Dart 与 Kotlin 通过共享迁移向量/契约测试保持一致；当前队列只有 Dart 代码与 111 测试，无 JSON 向量；EQ 有向量 | **默认在 S3-01 前补** `testdata/queue/v1/`（至少覆盖四模式自动/手动首尾、随机轮次/历史、不可播跳过、切换不改队列、编辑/清空、恢复语义），Dart 测试读取同一文件；Kotlin 以同一文件做契约测试。S3-01/05 需等向量或至少在合并前补；不阻塞 PC S2 | lead/S3-01 |
| G11 | **生产流/缓存/ETag 契约尚未定义** | 探针 id=basename、ETag=size+mtime；标签写回改变文件大小/内容；Media3 SimpleCache 在写回后可能命中旧音频；S3 没有生产流端点；APE MIME 未定义；`TrackRepository` 白名单含 ogg/m4a/aac | S3-02 冻结：生产 `trackId`=稳定 UUID、5 格式白名单/Content-Type、ETag 由最终 size+mtime（写回后改变）、Range/HEAD 语义；S3/S4-03 联调写回后缓存失效（ETag/缓存键/重新拉取）；探针代码不直接复用为生产流。写入 `pm_contract` 并测试 | S3-02/S4-03 |
| G12 | **S2 “S3 任务可开工”与 PC-first 边界** | 02 S2-05 验收含“S3 任务可开工”；但 2026-12-25 所有者决定 App 测试/客户端暂缓；且 S3-02/03 缺契约（G4） | 建议把 S2-05 的可开工判据写成“S3-01/05（Kotlin 服务/EQ）可开工；S3-02/03 以 G4 完成为前置，PC-first 下不阻塞 S2 PC 关闭”；若不接受此解释，则 S2-05 需补 G4 的库/歌单 HTTP 契约后才能关闭。**不要**把 PC9/PC2/S4-03（P3）当 S2 必交 | lead/所有者 |
| G13 | **发布资产/版本注入流水线未实现** | `pm_update` 只匹配资产，不产资产；CI 只有 debug 构建、不含 pm_update/integration/sidecar 复制；真实 Release 未验证；根 README 状态滞后 | S5-03 用 tag 触发，产出精确命名的 Windows setup/Android universal APK/SHA256SUMS，并把 pm_update 纳入 CI；S5-04 用 mock/已发布 beta 验证更新状态，真实 latest 作发布后 24h 观察项；S2 不要求关闭；根 README 由 lead 同步（S2-01/04/05 已推进，README 仍写 209/S2-01 待接入） | lead/S5-03 |

## 4. S3/S4 开工前置与依赖顺序

### 4.1 已具备（可直接作为前置）

- **协议/服务底座**：统一错误封套、12 个错误码、Bearer、pair/PIN 规则、Range/206/HEAD/ETag/416、请求日志格式与脱敏（`pc_core` + `pm_contract`）；`PcCoreServer`/`PairingService` 可注入、可测试；默认回环绑定。
- **Dart 纯包**：`pm_contract`（14 tests）、`pm_domain`（281：队列 111 + EQ 170）、`pm_update`（126）；EQ spec v1/预设/19 向量/manifest、`eqSpecVersion=1`；队列语义与不变量测试（缺 JSON 向量，见 G10）。
- **PC 底座**：schema v6 的曲库/扫描/查询/排序/分页/locate/专辑/手动顺序/播放状态/歌单/收藏/最近 API 与测试（228）；稳定 `track_id` 规则；3,000 首性能基线；pc_core 写队列；封面缓存 128/256/512 与安全路径检查；应用内 prefs 共用。
- **文件/解码前置**：S2-03 写回/身份探针最终证据与 QA（ReplaceFileW/FileID/不覆盖改名/journal 两检查点；3 个 P2 已转设计前置并在 [tag-writeback-design.md](tag-writeback-design.md) §5.7 给出对策）；S2-01 FFmpeg LGPL-only sidecar、固定版本/pinned 哈希/内存上限/Ogg EOS 校验与真实解码/播放/seek 证据；Rust 自包含流式 SHA、`fs_ops`（PC9-B 进行中）。
- **设计**：[pc9-upload-design.md](pc9-upload-design.md)（PC9-A/B/C/D 拆分、v7 共用迁移、端点与恢复表）、[tag-writeback-design.md](tag-writeback-design.md)（WB-B/A/C/D 拆分、状态机与失败矩阵）；两文均建议 PC9-A 做唯一 v7 迁移 owner、`library_store.dart` 单 owner。
- **PC 日常功能**：PC1/3–8 的本地功能与证据（带限制）；S2-02 EQ 已完成；S2-04 收藏/最近/封面已修复并提交（待全量复测）。

### 4.2 仍缺（S3/S4 开工前必须处理或明确豁免）

- S3：库/歌单/封面/生产流 HTTP 端点与 DTO/错误码（G4、G11）；`apps/pc` 内嵌服务生命周期与 PIN/解除配对；`pm_client`；队列 JSON 向量；Kotlin 播放服务/EQ 尚无实现；Android/Media3 FFmpeg/16KB 依赖与材料（G3）；真机环境（当前无设备/测试暂缓）。
- S4：v7 迁移与 PC9-A（进行中）、PC9-B/C/D、WB-B/A/C/D 均未完成；写回/上传的真实故障注入与证据未做；App3/App5 与本机音乐未做（App 暂缓）；字段上限/枚举/错误码表（G9）；`If-Match`/412/幂等语义需在 HTTP 层补测试；上传/写回测试矩阵（G7）全部是前置。
- 发布：Android 合规 P1、发布流水线、真实 Release 验证（G13）；S1-07 外部验收（真实 100+ 曲库 1 天、远端 CI）仍开放，不因 S2 关闭而关闭。

### 4.3 建议依赖顺序

1. **PC9-A（唯一 v7 迁移 + library_store 改动）先行**；`build_runner build --delete-conflicting-outputs --force-jit` 重新生成 `app_database.g.dart`（本机 AOT builder 失败，必须 `--force-jit`）；迁移测试 v6→v7 与 3000 回归绿后，WB-A 才能再动 `library_store.dart`。PC9-A 与 WB 的 v7 合并迁移由 lead 定（设计推荐合并建 `tag_write_jobs/cover_stage`）。
2. **PC9-B 与 WB-B 可并行**（先冻结 `fs_ops`/SHA/ReplaceFileW 等接口；两者共用 `fs_ops.rs` 的部分需协调并避免双实现）；WB-B 必须先在复制夹具上验证 WAV/APE/Opus 的文本/封面写后回读与播放回归，失败格式降为只读/coverWritable=false，不得夸大。
3. **S3-02（PC 内嵌服务 + 库/歌单/流 HTTP + PIN/解除配对）**：其 PC 侧宿主/库与歌单 HTTP 在 PC-first 下可先做（Android 配对客户端待恢复），且它是 App 与 WB-D/App3 的宿主。与 PC9-C 可协调：上传/写回路由挂在同一 server；未完成时可先在测试宿主验证。
4. **PC9-C 上传服务/HTTP** 依赖 PC9-A+B；**PC9-D UI** 依赖 A+C；**WB-A 写回服务** 依赖 PC9-A 的 v7 迁移与 WB-B 签名；**WB-C 故障注入** 在服务接口冻结后并行；**WB-D HTTP** 依赖 WB-A + S3 Bearer 宿主。
5. **Android 恢复时**：S3-01（含 G10 队列向量）与 S3-05（消费已冻结 EQ 向量）可并行；S3-02 依赖 G4 的服务/契约；S3-03 依赖 S3-02；S3-04/16KB/FFmpeg 扩展在 S3-02/03 间并行（依赖 G3/S3 工具链）；S3-06 真机。S4-04（App3/App5 本机音乐）依赖 WB-D、S3 客户端与 S4-01/02；App5 混源队列依赖本机音乐。
6. **S5**：S5-01（PC2/App1 UI）依赖 `pm_update` 与已接入的关于/法律文本；S5-02 依赖 G3 关闭；S5-03 用 tag 流水线产出 G13 命名资产；S5-04 用 mock/已发布 beta 验证；真实 latest 观察项不阻塞按检查表发布的版本。

**当前最快且符合 PC-first 的路径**：PC2 UI（task-13，进行中）→ PC9-A/B（task-18/20，进行中）→ PC9-C/D → WB-B/A/C/D → 发布；S3/S4 App 侧在所有者恢复 Android 后按上面顺序；S3-02 库/歌单 HTTP 契约应尽早补，以免恢复 Android 时被阻塞。

## 5. 变更记录建议（不改实际计划；可抄入 01 §10 与契约变更记录）

**建议追加到 01 §10 变更记录（待 lead 确认后才写）**

| 版本 | 日期 | 变更 |
| --- | --- | --- |
| v2.1（草案） | 2026-12-28 | S2-05 共享契约冻结：冻结 S0-06 `pm_contract` 基线、`pm_domain` 四模式/EQ 规格 v1；新增 S3/S4 最小契约（上传/标签写回/能力位/鉴权/脱敏/格式集合）；明确 S2 自测按 PC-first P2 范围，不含 PC9/PC2/S4-03（P3）；记录 lyrics/.ogg/token/apiVersion/S3 库歌单契约等待决项 |

**建议登记到契约变更日志（每项一行：日期、决定、理由、可逆性）**

- `2026-12-28` S2-05 冻结 `pm_contract` 现有端点/错误码/模型；任何 wire 变更须升 `apiVersion`（建议下一修订 `s2-05`）并加测试。可逆：否（兼容性约束）。
- `2026-12-28` `.ogg` 不进入曲库/上传/写回允许集合（只接受 mp3/flac/wav/ape/opus）；Opus 使用 `.opus`。理由：Ogg 容器可能是 Vorbis，当前仅解 Ogg Opus。可逆：是（需内容嗅探后统一修改）。
- `2026-12-28` 配对 token 保持仅内存（PC 重启需重新配对）；V1 不实现设备 CRUD/持久 token。可逆：是（需新安全/设备设计，范围重估）。
- `2026-12-28` 标签写回首版字段白名单 = title/artist/album/genre/year/trackNumber + 封面；`albumArtist/discNumber` 不进首版；**lyrics 默认排除，待所有者确认**（PRD/01 需同步例外）。可逆：是（需加列/显示/写回/测试与重估）。
- `2026-12-28` S3 库/歌单/生产流 HTTP 与 `pm_client` 由 S3-02 负责；S3-02 完成前 S3-03 不开工；`apps/pc` 内嵌服务与上传/写回共用同一 server/端口。可逆：否（S3 前置）。
- `2026-12-28` 上传常量冻结：chunk 4 MiB、最大 2 GiB、init JSON ≤16 KiB、接收 TTL 24 h、终态 7 d、后缀重试 99、空间余量 64 MiB；不覆盖改名、同步 complete。可逆：否（数据安全/协议兼容）。
- `2026-12-28` 发布资产命名按 `pm_update` 契约：`personal-music-<x.y.z>-windows-x64-setup.exe`、`personal-music-<x.y.z>-android-universal.apk`、`SHA256SUMS.txt`；tag `vX.Y.Z`，资产名不带 v。可逆：否（客户端精确匹配）。

**建议同步到 02/其他文档（本草案不直接改）**

- 02 S3-02：在验收中增加库/歌单/封面/生产流端点、401/403/412、PIN 重发/解除配对、`pm_client` 契约测试；S3-01 增加队列 JSON 向量契约测试。
- 02 S4-03/S4-04：确认字段白名单/长度/枚举/错误码表与 G7 测试矩阵；若 lyrics 被排除，在 App3 验收表加括号说明“V1 不含歌词，见 01 §2.4/决策记录”。
- 02 S5-03/S5-04：发布流水线必须使用 G13 精确资产名，先产出 `SHA256SUMS.txt`，把 `pm_update` 纳入 CI；真实 latest 只作发布后观察。
- 01 §2.2/02 §7 的 App3 “歌词”与 01 §2.4（歌词 1.x）需所有者二选一后统一；不要在一处写“含 lyrics”另一处写“1.x”。
- 根 README 与证据索引（S2 证据尚无独立索引）：S2 收尾时同步当前状态（S2-01/04 已修复提交、PC9/PC2 属 P3、S1-07 未关闭），并建立 `docs/evidence/S2.md` 或等价索引。

---

**本草案不构成通过判定**：最终由 lead/所有者按证据裁定；S2-05 状态与建议见 [2026-12-28-pc-s2-05-status.md](../evidence/2026-12-28-pc-s2-05-status.md)。

## lead 决定（2026-12-28，作为 PC-first V1 执行口径；所有者可复核推翻）

- **lyrics 不进 V1**：与 01 §2.4（歌词属 1.x）及当前无 lyrics 列/展示/写入路径一致；PRD 中 App3 的歌词字段在 V1 不交付，后续若纳入须单独加列/扫描/展示/写回/测试并换出等量范围。
- **格式集合**：扫描/上传/写回/播放路由只接受 mp3、flac、wav、ape、opus；.ogg 拒绝（Opus 使用 .opus），.ogg 文件扫描忽略、上传拒绝，理由写入 README。
- **配对 token 仅内存**：PC 重启后需重新配对；不引入设备 CRUD/持久 token；future App 需呈现明确重新配对状态。
- **apiVersion**：当前保持 s0-06；在首个 wire 可见变更（S4 上传/写回端点/能力位）实现时统一升至 s2-05 并同步 pm_contract 测试。
- **S3 边界**：库/歌单/封面 HTTP、pm_client、嵌入式服务宿主与配对管理由 S3-02 负责（当前未实现）；PC9 上传与写回路由先在 pc_core 的服务层/测试宿主实现并验证，不另起端口。S3-03 等待 S3-02 契约。
- **标签写回**：首版字段白名单 title/artist/album/genre/year/trackNumber + 封面（albumArtist/discNumber/lyrics 后续扩展）；长度/校验/错误码按 docs/design/tag-writeback-design.md 的初值实现并在实现中补契约测试；共享物理文件（未来 CUE）只读。
- **S2 判定口径**：按 PC 优先计划，S2 只含 S2-01..05；PC9、PC2、S4-03 服务、Windows 发布与 Android 合规属 P3/S5，不因未做而否定 S2，但 S2 的“PC 侧 V1 自测”不等于 PC V1 全量完成；S1-07 外部条件继续开放。
- **S2 关闭前置**：修复后 Windows 全量集成结果、scripts/pc-build.ps1 真跑与 bundled sidecar 验证、对 1582578/7468dd3 的 lead 复验或独立 QA —— 由 lead 在 P3 并行推进时补齐后判定。
