# PC 远程访问（S3-02 PC 侧）设计冻结 — 库/歌单/流 HTTP、pm_client、内嵌宿主与配对管理

> 日期：2026-12-28。主会话（lead）裁定；基线：main @ `cabaffc`。性质：S3-02 的 PC 侧实现契约，不改变 App 暂缓决定，不代表 S3 全片通过。实现完成后才可宣称应用内已启动远程服务；真机/LAN 物理网络仍未验证。

## 1. 范围

- **做**：PC 曲库/专辑/封面/生产流/歌单 HTTP；`pm_client` 纯 Dart 客户端（库/歌单/流/封面/配对）；`PcCoreServer` 注入 `LibraryStore` 的生产模式；PairingService 本地会话列举/撤销/PIN 轮换；`apps/pc` 内嵌 HTTP 宿主（设置持久化、启动/停止、LAN 显式开关、PIN 展示/轮换、已配对会话解除）与设置页 UI；真实回环客户端验证。
- **不做**：Android/App UI、SimpleCache、QR/mDNS、HTTPS、SSE、设备 CRUD HTTP 接口、播放队列/模式跨端同步、收藏/最近跨端同步、PC 标签编辑器 UI（1.x）、歌词、批量编辑/重命名、自动端口扫描、防火墙规则自动修改、跨进程服务守护。
- App 侧（S3-02 的 App 部分、真机配对/播放缓存/后台）仍按所有者决定暂缓；本轮仅关闭“PC 端不启动 HTTP/无配对管理/无 pm_client/无库歌单流 HTTP”的缺口。

## 2. 契约版本与能力（pm_contract）

- `ApiMetadata.apiVersion = 's3-02'`；`serviceVersion = '0.1.0-s3.02'`（包版本同步 `0.1.0-s3.02`）；首次 wire 变更为库/歌单/生产流；既有 S2-05 语义不改。
- `ServerCapabilities` 增加可选布尔 `library`、`playlists`（缺省 false，JSON 始终写出；旧客户端忽略未知键；旧服务端缺失按 false）。生产模式（注入 LibraryStore）为 true；探针模式为 false。`upload`/`tagEdit` 语义不变（是否注入服务）。
- 新错误码：`INVALID_CURSOR`（HTTP 400，坏/被篡改/跨 store 游标）。其余复用：`INVALID_REQUEST`、`PRECONDITION_FAILED`(412)、`NOT_FOUND`、`TRACK_NOT_FOUND`、`REQUEST_ID_CONFLICT`(409)、`FORBIDDEN_REMOTE`(403)、`UNAUTHORIZED` 等。
- 新请求头规则：`Idempotency-Key` 必须匹配 `^[A-Za-z0-9_-]{8,64}$`（创建/PATCH/加歌/移除必填）；`If-Match` 仅接受强校验器 `"<正整数版本>"`（与 `parseTagEditIfMatch` 同形状；PATCH/DELETE/加歌/移除必填）。缺失/格式错 → 400 `INVALID_REQUEST`。
- 生产数据端点（全部库/专辑/封面/歌单/生产流，均需 Bearer）追加远程地址限制：只允许回环/私网/链路本地（同上传），否则 403 `FORBIDDEN_REMOTE`；本地绑定 127.0.0.1 且无连接信息时安全放行。探针模式流端点保持既有测试行为。
- `ServerCapabilities`、`ServerInfo` 不得含路径/曲目名/设备名/凭据。错误 `message` 固定安全文案；日志仍只记录 `method + 路由模板 + status + ms`。

## 3. 新端点（全部 Bearer）

| 方法/路径 | 成功 | 说明 |
| --- | --- | --- |
| `GET /api/library/tracks` | 200 `TrackPageDto` | 查询：`search`、`sort=custom|title|artist|album|year|duration|recentlyAdded`（默认 custom）、`direction=asc|desc`（默认 asc）、`limit`（整数，夹取 1..200，默认 50）、`cursor`、`backward=true|false`、`locate=<trackId>`。非法枚举/非整数/非法 backward → 400 `INVALID_REQUEST`；坏游标 → 400 `INVALID_CURSOR`；语义同 `LibraryStore.queryTracks/locateTrack`（locate 优先，忽略 cursor/backward；total 与 cursor 无关；missing 计入）。未知 query 键忽略。 |
| `GET /api/library/tracks/<trackId>` | 200 `TrackDto` | 未知 → 404 `TRACK_NOT_FOUND`；missing 行仍返回 `isMissing=true`。 |
| `GET /api/library/tracks/<trackId>/cover?size=128|256|512` | 200 图片字节 | `size` 可选；提供时仅允许 128/256/512，否则 400。未知曲目/无封面/文件不可读 → 404 `NOT_FOUND`。沿用 `LibraryStore.coverFilePath` 变体与回退。`Content-Type` 由实际文件扩展推断（.jpg/.jpeg→image/jpeg、.png→image/png、.webp→image/webp）；强 `ETag`（封面 sha + size/原图；缺失时用 mtime+size），`Cache-Control: private, no-cache`；支持 `If-None-Match` → 304。 |
| `GET /api/library/albums` | 200 `{"albums":[AlbumDto]}` | 口径同 `LibraryStore.listAlbums`，不分页。 |
| `GET /api/stream/<trackId>` | 200/206，HEAD 同 | 生产模式用稳定 UUID 查库，**不再用文件名**；格式集合 `.mp3/.flac/.wav/.ape/.opus`（大小写不敏感，其余 404 `TRACK_NOT_FOUND`；`.ogg` 不支持）。未知/缺失/根不可用/打开失败 → 404 `TRACK_NOT_FOUND`；不支持格式同理。单 Range/HEAD/416（附 `Content-Range: bytes */<len>`、`Accept-Ranges: bytes`）/强 ETag（以实际文件 mtime+size 或等价强校验器）；Content-Type：mp3→audio/mpeg、flac→audio/flac、wav→audio/wav、ape→audio/x-ape、opus→audio/ogg。 |
| `GET /api/playlists` | 200 `{"playlists":[PlaylistSummaryDto]}` | 创建顺序（store 口径），不分页。 |
| `POST /api/playlists` | 201 `PlaylistDetailDto` + `ETag: "<version>"` | 头 `Idempotency-Key`；body `PlaylistCreateRequest{name,description?,trackIds?}` ≤16KiB；同键同载荷重放返回首次成功结果；同键不同载荷/版本头 → 409 `REQUEST_ID_CONFLICT`。 |
| `GET /api/playlists/<playlistId>` | 200 detail + ETag | 未知 → 404 `NOT_FOUND`。 |
| `PATCH /api/playlists/<playlistId>` | 200 detail + ETag | `Idempotency-Key` + `If-Match`；body `{name,description}`（均必填字符串）；412 响应体为 `{"error":...,"current":<最新 detail>}`（歌单已消失则 404）。 |
| `DELETE /api/playlists/<playlistId>` | 204 无 body | `If-Match`；412 附 `current`；未知 404；只删歌单与成员，不改曲目/文件/队列/顺序。 |
| `POST /api/playlists/<playlistId>/items` | 200 detail | `Idempotency-Key` + `If-Match`；body `{trackIds:[...]}`；去重、仅追加、仅实际新增才 version+1；未知 trackId → 400 `INVALID_REQUEST`。 |
| `POST /api/playlists/<playlistId>/items/remove` | 200 detail | `Idempotency-Key` + `If-Match`；body `{trackIds:[...]}`；未知/不在歌单的 ID 忽略，仅实际移除才 version+1。 |

**校验顺序（必须测试）**：鉴权 401 → 远程 403 → 请求头 400 → body 大小(413)/形状(400) → 幂等重放/冲突(409 或回放) → store 校验（invalidPlaylist→400）→ 不存在(404) → 版本(412+current)。`NOT_FOUND` 先于 `412`（store 自身顺序优先）。所有歌单写请求按服务内单队列串行（与 store 串行合并），避免同键并发双执行。

**幂等实现**：服务进程内 LRU/有界映射（≤512 条）记录 `method+path+Idempotency-Key` → `{fingerprint, status, headers, body}`；fingerprint 含方法、路径、规范化 JSON body、If-Match。仅缓存 2xx；同键并发经串行队列后第二次命中回放。重启后：create 仍由 store 的 `create_request_id` 兜底（返回既有歌单，无法校验载荷差异，须记录限制）；PATCH/加歌/移除不跨重启重放（旧 If-Match 会 412，客户端重新载入）。

## 4. DTO（pm_contract 新文件 `src/library.dart`）

- `TrackDto {trackId,title,artist?,album?,albumArtist?,genre?,year?,trackNumber?,discNumber?,durationMs?,sampleRate?,channels?,bitDepth?,coverSha256?,coverMime?,isMissing,addedAt,updatedAt}`；时间线格式 ISO-8601 UTC 字符串（解析用 `DateTime.parse`，要求带时区或以 Z 结尾）。
- `TrackPageDto {tracks,total,nextCursor?,previousCursor?,anchorIndex?}`；`AlbumDto {album?,albumArtist?,trackCount,year?,coverSha256?,coverMime?}`。
- `PlaylistSummaryDto {id,name,description,version,createdAt,updatedAt,trackCount}`；`PlaylistItemDto {trackId,position,track?}`；`PlaylistDetailDto {…summary 平铺字段, items}`。
- `PlaylistCreateRequest {name,description?,trackIds?}`、`PlaylistUpdateRequest {name,description}`、`PlaylistItemsRequest {trackIds}`；DTO 只校验 JSON 形状/类型，语义由 store 校验。
- `LibrarySortField`（enum wire 名 custom/title/artist/album/year/duration/recentlyAdded）与 `LibrarySortDirection`（asc/desc）；`LibraryLimits {defaultPageSize=50,maxPageSize=200}`；`parseVersionIfMatch(String?)`。
- 新路径与模板常量在 `ApiPaths`，构建函数 `libraryTrack/libraryTrackCover/playlist/playlistItems/playlistItemsRemove`；模板日志不得含真实 id。
- `ServerCapabilities` 增加 `library`/`playlists` 可选布尔。

## 5. 配对本地管理（不新增 HTTP 端点）

- `PairedSession {id, deviceName, issuedAt}`（id 为进程内不透明序号如 `s1`；不得是 token 或 token 摘要；仅本地 UI/宿主使用）。
- `TokenStore`/`PairingService`：`List<PairedSession> sessions`（按签发顺序）、`bool revokeSession(String id)`、`int revokeAllSessions()`（立即移除摘要，旧 token 下一次请求 401；无 token 明文）；`rotatePin(String newPin)`（重置 PIN 摘要/TTL/已用/错误计数/锁定，保留已配对 token）；只读 `pinExpiresAt`、`pinConsumed`、`lockedUntil`。
- `PairingSnapshot {pinExpiresAt,pinConsumed,lockedUntil,sessions}`；`PcCoreServer.pairingSnapshot`、`rotatePairingPin(String pin)`、`revokePairedSession(String id)`、`revokeAllPairedSessions()`（未 start 时抛 StateError；PIN 仅由宿主持有并展示，快照不含 PIN/token）。
- 新增 HTTP device 列表/撤销接口不在本轮；设备管理仅 PC 本地 UI。

## 6. 生产模式服务（pc_core）

- `PcCoreServer` 新可选参数 `LibraryStore? libraryStore`；新增 `ServiceConfig.embedded({host,port,pin,pinTtlSeconds,maxPinAttempts,lockSeconds})`（无 mediaPath；start 时若 libraryStore==null 且无 mediaPath 抛 StateError/ConfigException；CLI 行为不变）。
- libraryStore 注入：不加载 `TrackRepository`；info.trackCount=`store.countTracks()`；挂载 §3 全部路由 + 生产 stream；capabilities.library/playlists=true。未注入：沿用探针模式与既有路由/测试，capabilities.library/playlists=false。
- `start()` 仍先调用注入的 upload/tag 服务的恢复/清理（已有互斥保护），再监听；失败关闭（不留下部分监听）。`close()` 幂等。
- 错误映射：`LibraryErrorCode.invalidCursor`→400 INVALID_CURSOR；`invalidPlaylist`→400 INVALID_REQUEST；`playlistNotFound`→404 NOT_FOUND；`playlistConflict`→412 PRECONDITION_FAILED（附最新 current；若已消失→404）；未知→500 INTERNAL_ERROR。绝不回显异常/SQLite/路径。
- 所有新路由对错误方法返回 405 + 合适 `Allow`；未知路径 404 `NOT_FOUND`。

## 7. `pm_client`（新包 packages/pm_client）

- 纯 Dart（dart:io HttpClient；不依赖 Flutter/shelf/pc_core），依赖 pm_contract。包版本 0.1.0，README 说明。
- `PcClient({required Uri baseUri, String? token, Duration timeout=15s, HttpClient? httpClient})`：校验 http/https、host 非空、无 query/fragment；`setToken(String?)`；`close()`。
- 方法：`fetchInfo()`；`pair({pin,deviceName})→PairResponse`（不自动改 token）；`queryTracks({search,sort,direction,limit,cursor,backward,locate})→TrackPageDto`；`getTrack(id)→TrackDto?`（404 TRACK_NOT_FOUND→null）；`listAlbums()`；`getCover(id,{size})→PcCover? {bytes,mimeType,etag}`（404→null）；`listPlaylists()`；`getPlaylist(id)→PlaylistDetailDto?`（404→null）；`createPlaylist({idempotencyKey,name,description,trackIds})`；`updatePlaylist({playlistId,idempotencyKey,expectedVersion,name,description})`；`deletePlaylist({playlistId,expectedVersion})`；`addPlaylistTracks(...)`；`removePlaylistTracks(...)`；`openStream(trackId,{rangeStart,rangeEnd,head})→PcStreamResponse{statusCode,contentLength,contentType,etag,contentRange,body:Stream<List<int>>}`（不整段缓冲；必须由调用方消费/关闭；非 2xx 抛异常前完成响应清理）。
- 请求：`Authorization: Bearer`、JSON `Content-Type`、`Accept`；`Idempotency-Key`/`If-Match` 由方法生成（`"<expectedVersion>"`）；错误统一 `PcClientException {statusCode?, code, message, currentPlaylist?}`（解析错误封套；412 时解析 `current`；网络错误 code=`NETWORK_ERROR`；响应畸形=`INVALID_RESPONSE`；绝不包含 token）。404 的 null 约定仅限文档列出的方法；其它错误抛异常。
- 测试：`dart test`（本地 HttpServer fake 覆盖各方法路径/头/解析/412/401/畸形响应/流式 range/网络失败）；`dart analyze` 0。

## 8. 内嵌宿主与 PC UI（apps/pc）

- 设置持久化 `remote_access.json`：`{enabled,port,allowLan}`（默认 false/8765/false；坏文件回退默认；原子写；与 library_view.json 独立）。
- `RemoteAccessHost` 抽象（ChangeNotifier，供 UI/测试注入）与生产 `RemoteHostController`：持有 store/uploadService/tagWriteService/prefs；生成 6 位数字 PIN（`Random.secure`，左补零）；`ServiceConfig.embedded(host: allowLan?'0.0.0.0':'127.0.0.1', port, pin)` 构造 `PcCoreServer(libraryStore: store, uploadService: uploadService, tagWriteService: tagWriteService, …)`；`start/stop/initialize`；`setEnabled`；`saveConnectionSettings(port,allowLan)`（仅停止时，保存后下次启动生效或前端提示；运行中 UI 禁用字段）；`rotatePin()`（服务运行中调用 server.rotatePairingPin，新 PIN 替换显示）；`revokeSession/revokeAllSessions`；错误安全文案（如端口被占用/无权限，不含路径）；地址列表（停止可空；运行中回环=127.0.0.1，LAN=枚举的非回环 IPv4，附端口）；1 秒 timer 刷新快照倒计时（dispose 取消）；dispose 异步关闭服务。
- HomeShell：新参数 `RemoteAccessHostFactory? remoteAccessFactory`（参数 `{store, uploadService, dataDir}`）；`_open()` 成功后创建宿主并 `initialize()`（不阻塞主 UI；失败显示在设置节）；页面重建/卸载时 dispose 旧宿主；设置页传 `remoteAccess`。未传工厂的既有测试/嵌入方完全不显示该节、不启动服务。main.dart 生产传入工厂：`FileRemoteAccessPrefsStore` + `TagWriteService(store, FrbTagWritePlatform, coverStageDir=dataDir/cover-stages)`；默认不启用，仅当持久化 `enabled=true` 才自动启动。
- 设置页新节“远程访问”（位于媒体库之后、播放与音效之前）：状态（已关闭/启动中/运行中 URL/失败提示 role=alert）；启用/停止按钮；地址与 PIN 展示（大号等宽）；PIN 有效期/已用/锁定状态；重新生成 PIN；已配对设备列表（设备名/签发时间、单个“断开”）；“断开全部”；LAN 开关、端口输入（停止时可改，校验 1..65535，保存）；仅本机时说明；防火墙提示“首次启用可能弹出 Windows 防火墙提示，请仅允许专用网络/信任网络；仅在可信局域网使用”；说明不显示 token/路径。Esc/焦点回退与既有设置页一致；不因后台刷新抢焦点。
- 测试：UI 用 fake `RemoteAccessHost`（unit/widget，覆盖关闭/运行/失败、PIN、设备解除、设置禁用与校验）；prefs roundtrip/坏文件；`integration_test/remote_access_test.dart` 用真实 LibraryStore+真实宿主+真实 HTTP+pm_client 回环验证配对一次性/库/专辑/封面/歌单/流 Range/解除后 401/重启旧 token 失效；若环境允许再验证上传/标签路由能力与真实宿主接线。不依赖真机。
- 文档：README 增远程访问说明（默认关闭、如何启用、PIN/token 仅内存、重启需重新配对、LAN 风险、防火墙、端口）；发布隐私文本若列网络行为需同步。

## 9. 验收与诚实边界

必过：pm_contract tests；pc_core 全量 tests（旧探针回归 + 新 HTTP + 配对）；pm_client tests；apps/pc analyze/unit/widget/新集成；既有全量集成不回归（无并行 GUI 冲突时）；格式/静态 0。
可宣称：PC 端已具备生产库/歌单/流 HTTP、配对会话管理与内嵌服务宿主（默认关闭），并有真实回环端到端证据。
不可宣称：Android/App 端 S3 完成、真实手机/LAN 物理网络、Android 缓存/后台、S3 全片通过、正式发布；真实 GitHub Release、真实进程强杀/第二卷/ACL/磁盘满、升级覆盖保留、法务审核仍未验证。

## 10. 文件所有权（并行开发）

- contract-dev：`packages/pm_contract/**`。
- server-dev：`services/pc_core/**`。
- client-dev：`packages/pm_client/**`。
- host-dev：`apps/pc/**`（pubspec、main、home_shell、settings、remote/*、test、integration_test）。
- lead：`docs/**`、最终集成/复测/判定/发布门禁。
