# pm_contract

personal-music 的纯 Dart 共享 HTTP 契约（S0-06 探针基线 + S2-05/PC9 上传协议 + WB-D 标签编辑契约 + S3-02 库/歌单/生产流契约）。只包含 API 路径、错误码、能力位与 DTO/JSON 编解码，不含客户端、服务端或 I/O 逻辑。

## 内容

- `ApiMetadata`：`serviceName`、`serviceVersion`（`0.1.0-s3.02`，包构建版本）、`apiVersion`（S3-02 起为 `s3-02`；此前 PC9-C/WB-D 为 `s2-05`、更早为 `s0-06`；WB-D 当时复用 `s2-05`，S3-02 因新增库/歌单/生产流 wire 变更升版）、`bearerScheme`。
- `ApiPaths`：`/api/info`、`/api/pair`、`/api/stream/`；`ApiPaths.stream(trackId)` 将 trackId 百分号编码为单个路径段。上传增量：`uploadInit=/api/upload/init`、`uploadPrefix=/api/upload/`、`uploadChunk(taskId, {offset})`（offset 存在时附 `?offset=N`）、`uploadStatus/uploadComplete/uploadAbort(taskId)`、五个日志模板常量（`uploadInitTemplate` 等）。标签编辑增量：`trackEditPrefix=/api/tracks/`、`trackEdit(trackId)=/api/tracks/<trackId>/edit`（trackId 作为单个路径段百分号编码）、`coverStage=/api/covers/stage`、日志模板 `trackEditTemplate=/api/tracks/<trackId>/edit` 与 `coverStageTemplate=/api/covers/stage`。S3-02 增量：`libraryTracks=/api/library/tracks`、`libraryTracksPrefix=/api/library/tracks/`、`libraryAlbums=/api/library/albums`、`playlists=/api/playlists`、`playlistsPrefix=/api/playlists/`，构建函数 `libraryTrack(trackId)`、`libraryTrackCover(trackId, {size})`、`playlist(playlistId)`、`playlistItems(playlistId)`、`playlistItemsRemove(playlistId)`，模板 `streamTemplate`、`libraryTracksTemplate`、`libraryTrackTemplate`、`libraryTrackCoverTemplate`、`libraryAlbumsTemplate`、`playlistsTemplate`、`playlistTemplate`、`playlistItemsTemplate`、`playlistItemsRemoveTemplate`；既有常量全部保留。
- `ApiErrorCodes` 与 `ApiErrorEnvelope`：统一错误信封 `{"error":{"code":"...","message":"..."}}`（412 例外：顶层另带 `current` 快照，见下）。S0-06 与上传错误码保持原值不变；S3-02 新增 `invalidCursor = 'INVALID_CURSOR'`（库分页坏/被篡改/跨 store 游标，HTTP 400）；新增标签编辑/写回错误码见“标签编辑契约”节。
- `PairRequest`、`PairResponse`：配对请求/响应 DTO；pin、deviceName 上限均为 128 字符，deviceName 去首尾空白后必须非空。
- `ServerInfo`、`ServerCapabilities`：`GET /api/info` 的响应 DTO，只含非敏感能力字段。`ServerCapabilities` 含可选布尔 `upload`、`tagEdit`、`library`、`playlists`（默认 false；`toJson` 始终输出；旧 JSON 缺键或 `null` 按 false 解析，非布尔值报 `FormatException`；既有 4 个布尔仍必填）。`tagEdit` 在服务端注入 `TagWriteService` 时为 true；`library`/`playlists` 在服务端注入曲库 store 时为 true（探针模式 false）。
- `pairingTokenRegExp`：配对 token 形状，32 字节随机数的无填充 base64url（43 个字符）。
- `UploadLimits`：S2-05 冻结限制：chunkSize=4 MiB、maxUploadBytes=2 GiB、maxInitBodyBytes=16 KiB、maxFileNameLength=120、receivingTtlSeconds=24h、terminalRetentionSeconds=7d、maxSuffixAttempts=99、spaceSafetyMarginBytes=64 MiB、maxFinalPathLength=259、incomingDirectoryName=`.personal-music-incoming`、允许扩展名 mp3/flac/wav/ape/opus、requestId/sha256/taskId 正则。
- `UploadInitRequest`：`POST /api/upload/init` body DTO（`requestId/fileName/size/sha256`）；`fromJson` 只校验 JSON 形状与类型（size 必须为 int，不接受 double/字符串），语义校验（requestId/sha/size/文件名净化/扩展名）由服务映射到 `UPLOAD_*` 错误码；未知键忽略。
- 标签编辑增量（`src/tag_edit.dart`）：`TagEditLimits`、`parseTagEditIfMatch`、`formatTagEditTimestamp`、`TagEditCoverMode`、`TagEditCover`、`TagEditRequestException`、`TagEditPatchRequest`、`TagEditEncoding`、`TagEditCapabilities`、`TagEditSnapshot`、`CoverStageResponse`。
- 库/歌单/生产流增量（`src/library.dart`）：`LibrarySortField`、`LibrarySortDirection`、`LibraryLimits`、`parseVersionIfMatch`、`TrackDto`、`TrackPageDto`、`AlbumDto`、`PlaylistSummaryDto`、`PlaylistItemDto`、`PlaylistDetailDto`、`PlaylistCreateRequest`、`PlaylistUpdateRequest`、`PlaylistItemsRequest`。

## 标签编辑契约（WB-D / S4-03，WB-D 时 `apiVersion` 为 `s2-05`；S3-02 起为 `s3-02`）

线字段与错误映射由 `services/pc_core/test/tags/tag_write_http_test.dart` 用真实 HTTP 覆盖；完整说明见 `services/pc_core/README.md` WB-D 章与 `docs/evidence/2026-12-28-wb-d-http.md`。

### 端点与头

- `GET /api/tracks/<trackId>/edit`（Bearer + 远端私网限制）→ 200 `TagEditSnapshot` JSON，响应头 `ETag: "<metadataVersion>"`。
- `PATCH /api/tracks/<trackId>/edit`：必须带 `If-Match`（`"<n>"` 或 `<n>`；正整数、1–18 位、无前导零；缺失/非法 → 400 `INVALID_REQUEST`）与 `Idempotency-Key`（8–64 个 `[A-Za-z0-9_-]`；缺失/非法 → 400 `INVALID_REQUEST`）；JSON body ≤ 64 KiB（超限 413 `PAYLOAD_TOO_LARGE`）。body：`{"fields":{...},"cover":{"mode":"keep"|"set"|"remove","stageId":"..."}}`；`fields` 只列改动字段，string 设置、null 清除；`cover` 缺省或 null 等价 keep。成功 200 返回新 `TagEditSnapshot` + 新 `ETag: "<metadataVersion>"`。412 响应体 `{"error":{"code":"PRECONDITION_FAILED","message":"..."},"current":<TagEditSnapshot>}`。
- `POST /api/covers/stage`（Bearer + 远端私网限制）：`Content-Type` 基础类型必须为 `image/jpeg`、`image/png` 或 `image/webp`（可带参数、大小写不敏感），否则 415 `UNSUPPORTED_COVER`；原始 body ≤ 10 MiB（读取时限制；超限 413 `COVER_TOO_LARGE`）；成功 201 `CoverStageResponse`。不修改曲目或版本。
- 不支持的方法返回 405 `METHOD_NOT_ALLOWED` + `Allow`（edit 路由为 `GET, PATCH`，stage 路由为 `POST`）；未注入服务时路由不注册（404 `NOT_FOUND`）。

### JSON 形状

`TagEditSnapshot`（稳定键序；`fields` 恒含 6 个可编辑字段，`year`/`trackNumber` 为整数或 null，其余为字符串或 null；`coverSha256` 为小写 64 hex 或 null；不含任何路径）：

```json
{
  "trackId": "...",
  "metadataVersion": 2,
  "fields": {"title": "...", "artist": null, "album": "...", "genre": null, "year": 2020, "trackNumber": 2},
  "coverSha256": "<64 hex 或 null>",
  "capabilities": {
    "readable": true, "writable": true, "reason": null,
    "encoding": {"status": "clean", "suspiciousFrames": 0},
    "coverWritable": true, "coverReason": null, "playable": true
  }
}
```

`encoding.status` 为 `clean`/`suspected_gbk`/`invalid_utf8`/`unknown`/`unverified`；`suspiciousFrames` 本实现始终输出（解析时可缺省为 0）。`reason`/`coverReason` 可缺省为 null。首版不输出 `format`/`fields` 能力明细。

`TagEditPatchRequest`（请求）：`fields` 值必须为 string 或 null（`year`/`trackNumber` 也是规范十进制字符串，如 `"2020"`/`"2"`，与快照中的数字类型不同，客户端需转换）；null 清除、缺键不改；未知字段、非 string 值 → 422 `INVALID_FIELDS`（DTO 解析抛 `TagEditRequestException`，`code` 为 `INVALID_FIELDS`/`COVER_INVALID`/`INVALID_REQUEST`）；`fields` 非对象 → 422 `INVALID_FIELDS`；cover 形态错误（缺 mode、未知 mode、set 缺非空 stageId、keep/remove 带 stageId）→ 422 `COVER_INVALID`；顶层非对象 → 400 `INVALID_REQUEST`；未知顶层键忽略。字段长度/控制字符/数字格式等语义校验由 pc_core 服务执行并返回 422 `INVALID_FIELDS`。

`CoverStageResponse`（201）：`{"stageId":"<uuidv4>","sha256":"<64 lowercase hex>","mime":"image/jpeg","sizeBytes":<1..5 MiB>,"expiresAt":"<UTC ISO-8601 无毫秒，如 2026-12-28T14:00:00Z>"}`；TTL 2 小时（`expiresAt = createdAt + 2h`）。

### 冻结限制（`TagEditLimits`）

- `maxPatchBodyBytes=65536`、`maxCoverUploadBytes=10485760`、`maxCoverOutputBytes=5242880`、`coverStageTtlSeconds=7200`、`maxCoverEdge=4096`、`coverJpegQuality=85`、`maxTextLength=512`、`maxGenreLength=255`。
- `editableFields=[title, artist, album, genre, year, trackNumber]`（无 lyrics/albumArtist/discNumber）；`coverInputMimeTypes={image/jpeg,image/png,image/webp}`、`normalizedCoverMime=image/jpeg`。
- `requestIdPattern=^[A-Za-z0-9_-]{8,64}$`；`ifMatchPattern` 严格匹配 `"<n>"` 或 `<n>`（正数、1–18 位、无前导零）；`parseTagEditIfMatch` 对缺失/空/`*`/`W/"n"`/列表/前导零等返回 null，忽略首尾空白。

### 错误码最终清单（WB-D 新增/确认；已有码不重复定义）

- 既有共享码继续使用：`INVALID_REQUEST`(400)、`PAYLOAD_TOO_LARGE`(413，PATCH JSON)、`UNAUTHORIZED`(401，+ `WWW-Authenticate: Bearer`)、`TRACK_NOT_FOUND`(404)、`NOT_FOUND`(404)、`METHOD_NOT_ALLOWED`(405)、`INTERNAL_ERROR`(500)。
- 新增：`TRACK_BUSY`、`PRECONDITION_FAILED`、`COVER_STAGE_EXPIRED`、`COVER_STAGE_IN_USE`、`COVER_INVALID`、`COVER_TOO_LARGE`、`UNSUPPORTED_COVER`、`INVALID_FIELDS`、`REQUEST_ID_CONFLICT`、`TRACK_CHANGED_EXTERNALLY`、`NOT_WRITABLE`、`UNSUPPORTED_FORMAT`、`FORMAT_NOT_WRITABLE`、`ENCODING_SUSPECTED`、`ENCODING_UNVERIFIED`、`SHARED_FILE_READONLY`、`FORBIDDEN_REMOTE`（标签路由 403；上传仍用 `UPLOAD_FORBIDDEN_REMOTE`）、`DISK_FULL`（507）。
- 新增 500 稳定码（透传 WB-A IO/DB 码，未知平台码折叠为 `INTERNAL_ERROR`）：`ACCESS_DENIED`、`FILE_LOCKED`、`FS_ERROR`、`COPY_FAILED`、`TAG_WRITE_FAILED`、`READBACK_MISMATCH`、`REPLACE_FAILED`、`FSYNC_FAILED`、`CROSS_VOLUME`、`BACKUP_EXISTS`、`ALREADY_EXISTS`、`JOURNAL_ERROR`、`DB_ERROR`、`RECOVERY_AMBIGUOUS`、`WRITE_INTERRUPTED`、`INTERNAL_ERROR`。
- 音频输入错误字段：`INVALID_FIELDS`、`COVER_INVALID`、`COVER_TOO_LARGE`、`UNSUPPORTED_COVER` 在 PATCH 上统一 422（平台写入器抛出的校验码保持原码）；在 stage 上 `COVER_TOO_LARGE` → 413、`UNSUPPORTED_COVER` → 415、`COVER_INVALID` → 422。
- 完整 HTTP 状态映射（含 409 能力原因码等）见 `services/pc_core/README.md` WB-D 章；`ApiErrorCodes` 中每个码都有契约测试固定字面值。

## 库/歌单/生产流契约（S3-02，`apiVersion` = `s3-02`，包版本 `0.1.0-s3.02`）

线字段/错误映射由 `services/pc_core` HTTP、`packages/pm_client` 与真实回环测试覆盖；接口语义冻结见 `docs/design/2026-12-28-s3-02-pc-remote-host.md` §2-§4。

### 端点与头

- `GET /api/library/tracks`：查询 `search`、`sort=custom|title|artist|album|year|duration|recentlyAdded`（默认 `custom`）、`direction=asc|desc`（默认 `asc`）、`limit`（整数，夹取 1..200，默认 50）、`cursor`、`backward=true|false`、`locate=<trackId>`（优先，忽略 cursor/backward）。非法枚举/非整数/非法 backward → 400 `INVALID_REQUEST`；坏/被篡改/跨 store 游标 → 400 `INVALID_CURSOR`。响应 `TrackPageDto`。
- `GET /api/library/tracks/<trackId>`：200 `TrackDto`；未知 404 `TRACK_NOT_FOUND`；missing 行仍返回 `isMissing=true`。
- `GET /api/library/tracks/<trackId>/cover`：可选 `size=128|256|512`（其它值 400；缺省/变体不可用回退原图）；200 图片字节；未知曲目/无封面/不可读 → 404 `NOT_FOUND`。
- `GET /api/library/albums`：200 `{"albums":[AlbumDto]}`（不分页）。
- `GET /api/stream/<trackId>`：200/206/HEAD，生产模式用稳定 trackId（非文件名）与 `.mp3/.flac/.wav/.ape/.opus` 白名单；扩展名/Content-Type 映射、Range/ETag/Cache-Control 由 pc_core 实现，本包只提供路径与模板。
- `GET /api/playlists`：200 `{"playlists":[PlaylistSummaryDto]}`（创建顺序，不分页）。
- `POST /api/playlists`：`Idempotency-Key` 必填；body `PlaylistCreateRequest` ≤ 16 KiB；201 `PlaylistDetailDto` + `ETag: "<version>"`；同键同载荷回放，同键不同载荷 → 409 `REQUEST_ID_CONFLICT`。
- `GET /api/playlists/<playlistId>`：200 `PlaylistDetailDto` + ETag；未知 404 `NOT_FOUND`。
- `PATCH /api/playlists/<playlistId>`：`Idempotency-Key` + `If-Match` 必填；body `PlaylistUpdateRequest{name,description}`（均必填字符串）；200 detail + ETag；412 响应体 `{"error":...,"current":<最新 detail>}`（歌单已消失 → 404）。
- `DELETE /api/playlists/<playlistId>`：`If-Match` 必填；204 无 body；412 附 `current`；未知 404；只删歌单与成员。
- `POST /api/playlists/<playlistId>/items`：`Idempotency-Key` + `If-Match`；body `PlaylistItemsRequest{trackIds}`；仅追加，仅实际新增时 version+1；未知 trackId → 400 `INVALID_REQUEST`。
- `POST /api/playlists/<playlistId>/items/remove`：`Idempotency-Key` + `If-Match`；body `PlaylistItemsRequest{trackIds}`；未知/不在歌单的 ID 忽略，仅实际移除时 version+1。
- 所有库/专辑/封面/歌单/生产流端点需 Bearer，并追加远程地址限制（非回环/私网/链路本地 → 403 `FORBIDDEN_REMOTE`）。
- 头规则：`Idempotency-Key` 必须匹配 `^[A-Za-z0-9_-]{8,64}$`（`LibraryLimits.requestIdPattern`）；`If-Match` 仅接受强校验器 `"<正整数版本>"`（`parseVersionIfMatch`：1–18 位、无前导零、忽略首尾空白；裸数字、`W/"n"`、`*`、列表等返回 null，与 `parseTagEditIfMatch` 的裸数字兼容不同）；缺失/格式错 → 400 `INVALID_REQUEST`。

### JSON 形状与解析规则

- `TrackDto`：`{trackId,title,artist?,album?,albumArtist?,genre?,year?,trackNumber?,discNumber?,durationMs?,sampleRate?,channels?,bitDepth?,coverSha256?,coverMime?,isMissing,addedAt,updatedAt}`；无路径/根/文件名。`TrackPageDto`：`{tracks,total,nextCursor?,previousCursor?,anchorIndex?}`；`AlbumDto`：`{album?,albumArtist?,trackCount,year?,coverSha256?,coverMime?}`。
- `PlaylistSummaryDto`：`{id,name,description,version,createdAt,updatedAt,trackCount}`；`PlaylistItemDto`：`{trackId,position,track?}`（`track` 为 `null` 或 `TrackDto`）；`PlaylistDetailDto`：summary 7 字段平铺 + `items`（按 position）。
- `PlaylistCreateRequest`：`{name,description?,trackIds?}`；`PlaylistUpdateRequest`：`{name,description}`（均必填字符串）；`PlaylistItemsRequest`：`{trackIds}`（必填字符串数组，保序/保留重复由 store 去重）。
- 所有 `fromJson`：缺失必填字段或类型不符抛 `FormatException`；未知键忽略；可选字段缺省或 `null` 解析为 `null`；可选布尔缺省 `false`（`ServerCapabilities.library/playlists`）。`toJson` 始终输出全部键（可选值为 `null`），请求 DTO 的缺省可选字段省略；`PlaylistCreateRequest.fromJson` 中 `description`/`trackIds` 缺省或 `null` 均为 `null`。
- 严格校验：`trackId`/`title`/`id`/`name`（summary/detail）非空字符串；`isMissing` 必须布尔；`version ≥ 1`、`trackCount`/`total`/`position`/`anchorIndex` ≥ 0；`coverSha256` 为 64 位小写 hex 或 `null`；`nextCursor`/`previousCursor` 非空字符串或 `null`；所有数值字段必须为 JSON 整数（不接受 double/字符串/布尔）。语义（歌单名称 trim 后 1–60、描述 trim 后 0–300、未知 trackId、游标完整性、版本）由 store/服务校验；请求 DTO 只校验形状/类型（如 `name` 可为空字符串，由 store 映射 `INVALID_REQUEST`）。`PlaylistUpdateRequest` 的 `description` 必填（不可省略/为 null），`PlaylistItemsRequest.trackIds` 必填。
- 时间：线格式为 UTC ISO-8601 字符串；`toJson` 使用 `toUtc().toIso8601String()`（如 `2026-12-29T10:00:00.000Z`，有微秒时保留）；`fromJson` 用 `DateTime.parse` 解析并要求带 `Z` 或时区偏移（无时区/仅日期/非法字符串 → `FormatException`），结果归一为 UTC。注意与 `formatTagEditTimestamp`（无毫秒）格式不同，客户端统一用 `DateTime.parse` 即可。
- `LibrarySortField`/`LibrarySortDirection`：`wireName == name`，`tryFromWireName` 返回 `null`，`fromWireName` 抛 `ArgumentError`；查询参数默认值与夹取由服务实现（常量见 `LibraryLimits`）。

### 路径、模板与限制

- `ApiPaths`：`libraryTracks=/api/library/tracks`、`libraryTracksPrefix=/api/library/tracks/`、`libraryAlbums=/api/library/albums`、`playlists=/api/playlists`、`playlistsPrefix=/api/playlists/`；构建函数 `libraryTrack(trackId)`、`libraryTrackCover(trackId, {size})`（size 存在附 `?size=N`）、`playlist(playlistId)`、`playlistItems(playlistId)`、`playlistItemsRemove(playlistId)`（id 单段百分号编码）；日志模板 `streamTemplate=/api/stream/<trackId>`、`libraryTracksTemplate=/api/library/tracks`、`libraryTrackTemplate=/api/library/tracks/<trackId>`、`libraryTrackCoverTemplate=/api/library/tracks/<trackId>/cover`、`libraryAlbumsTemplate=/api/library/albums`、`playlistsTemplate=/api/playlists`、`playlistTemplate=/api/playlists/<playlistId>`、`playlistItemsTemplate=/api/playlists/<playlistId>/items`、`playlistItemsRemoveTemplate=/api/playlists/<playlistId>/items/remove`（不含真实 id/查询值）。
- `LibraryLimits`：`minPageSize=1`、`defaultPageSize=50`、`maxPageSize=200`、`maxCreateBodyBytes=16384`、`allowedCoverSizes={128,256,512}`、`maxPlaylistNameLength=60`、`maxPlaylistDescriptionLength=300`、`requestIdPattern=^[A-Za-z0-9_-]{8,64}$`、`coverSha256Pattern=^[0-9a-f]{64}$`。
- `ApiErrorCodes.invalidCursor = 'INVALID_CURSOR'`（HTTP 400）；其余复用 `INVALID_REQUEST`、`PRECONDITION_FAILED`(412)、`NOT_FOUND`、`TRACK_NOT_FOUND`、`REQUEST_ID_CONFLICT`(409)、`FORBIDDEN_REMOTE`(403)、`UNAUTHORIZED` 等既有码。
- `ServerCapabilities` 新增可选布尔 `library`、`playlists`（默认 false；`toJson` 始终输出；缺键/`null` 按 false；非布尔报 `FormatException`）；`ServerCapabilities`/`ServerInfo` 不含路径、曲目名、设备名或凭据。

## 约定

- 配对成功返回 HTTP 201 与 `PairResponse`；token 原文只在响应中返回一次，服务端只保存其 SHA-256 摘要。
- 所有非成功 JSON 响应都使用 `ApiErrorEnvelope`（412 为 `{"error":...,"current":...}`）；错误码以 `ApiErrorCodes` 为准，HTTP 状态码由服务端决定并有测试覆盖。
- 本包无运行时依赖；dev 依赖仅 `lints` 与 `test`。
- 包版本 `0.1.0-s3.02`（S3-02 同步提升，仍未改发布版本/合规材料）；`ApiMetadata.serviceVersion` 为包构建版本 `0.1.0-s3.02`。`ApiMetadata.apiVersion` 历史：`s0-06`（探针）→ `s2-05`（PC9-C 上传；WB-D 标签编辑作为同一修订增量，不另升）→ `s3-02`（S3-02 库/歌单/生产流，首次 wire 变更后升版）。不是完整 V1 API 契约。
- 上传错误码/限制与 `services/pc_core` 的实现一一对应；标签编辑错误码/限制同样与 `services/pc_core/lib/src/tags/*` 及 `server.dart` 对应；库/歌单 DTO/路径/限制与 `services/pc_core` 的 S3-02 HTTP 路由和 `packages/pm_client` 对应，由两侧测试覆盖。

## 本地验证

```powershell
# 可选：使用 D 盘依赖缓存
$env:PUB_CACHE = 'D:\toolchains\cache\pub'

dart pub get
dart analyze
dart test -r expanded
```

2026-12-25 在 Windows + Dart 3.14.4 上实测：`dart analyze` 0 issue，14 个测试全部通过。2026-12-28 PC9-C 更新后：`dart format` 0 changed、`dart analyze` 0 issue、`dart test` 18 个通过。2026-12-28 WB-D 更新后：`dart format --output=none --set-exit-if-changed lib test` 0 changed、`dart analyze` 0 issue、`dart test -r compact` **25 个测试全部通过**（新增 7 项：ApiPaths 标签编辑路径/模板、错误码清单、TagEditLimits 与 If-Match 严格解析、TagEditPatchRequest 三态/cover 解析、非法请求码、TagEditSnapshot 与 CoverStageResponse 往返/拒绝）。

2026-12-28 S3-02 更新后：`dart format --output=none --set-exit-if-changed lib test` 0 changed、`dart analyze` 0 issue、`dart test -r compact` **45 个测试全部通过**（在既有 25 项基础上新增 20 项：S3-02 路径/模板/编码 id 构建、INVALID_CURSOR 与能力位 library/playlists 严格解析、LibraryLimits/排序枚举/强 If-Match 严格解析、TrackDto/TrackPageDto/AlbumDto/歌单三 DTO/请求三 DTO 的往返与类型拒绝、时间 ISO-8601 时区规则、412 错误信封 + current）。

## 不在范围

- 无 HTTP 客户端、服务端、重试、鉴权实现或持久化。
- 本包只定义契约常量/DTO，不包含上传端点、鉴权、上传状态机、目录校验、恢复/清理实现（在 `services/pc_core`）；也不包含标签写回状态机、封面暂存/规范化、HTTP 路由、If-Match/412 映射实现（在 `services/pc_core`）；也不包含曲库查询/歌单事务/封面缓存/生产流 Range/媒体类型映射与 HTTP 实现（在 `services/pc_core`），以及客户端实现（`packages/pm_client`）。歌词/收藏/最近/队列同步等端点不在本契约范围；不代表 S0-06、PC9、WB、S3-02 或 S0/S2/S3/S4 整体验收通过。
