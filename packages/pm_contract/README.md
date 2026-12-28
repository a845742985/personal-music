# pm_contract

personal-music 的纯 Dart 共享 HTTP 契约（S0-06 探针基线 + S2-05/PC9 上传协议增量）。只包含 API 路径、错误码、能力位与 DTO/JSON 编解码，不含客户端、服务端或 I/O 逻辑。

## 内容

- `ApiMetadata`：`serviceName`、`serviceVersion`（0.0.1-s0.6，包构建版本）、`apiVersion`（PC9-C 起为 `s2-05`，此前 `s0-06`）、`bearerScheme`。
- `ApiPaths`：`/api/info`、`/api/pair`、`/api/stream/`；`ApiPaths.stream(trackId)` 将 trackId 百分号编码为单个路径段。上传增量：`uploadInit=/api/upload/init`、`uploadPrefix=/api/upload/`、`uploadChunk(taskId, {offset})`（offset 存在时附 `?offset=N`）、`uploadStatus/uploadComplete/uploadAbort(taskId)`、五个日志模板常量（`uploadInitTemplate` 等）。
- `ApiErrorCodes` 与 `ApiErrorEnvelope`：统一错误信封 `{"error":{"code":"...","message":"..."}}`。新增上传错误码：`UPLOAD_INVALID_FILE_NAME`、`UPLOAD_FORBIDDEN_REMOTE`、`UPLOAD_NOT_FOUND`、`UPLOAD_REQUEST_CONFLICT`、`UPLOAD_STATE_CONFLICT`、`UPLOAD_DIR_UNAVAILABLE`、`UPLOAD_INCOMPLETE`、`UPLOAD_REQUEST_IN_PROGRESS`、`UPLOAD_EXPIRED`、`LENGTH_REQUIRED`、`UPLOAD_UNSUPPORTED_MEDIA`、`UPLOAD_OFFSET_MISMATCH`、`UPLOAD_CHECKSUM_MISMATCH`、`UPLOAD_IO_ERROR`、`UPLOAD_INSUFFICIENT_SPACE`。
- `PairRequest`、`PairResponse`：配对请求/响应 DTO；pin、deviceName 上限均为 128 字符，deviceName 去首尾空白后必须非空。
- `ServerInfo`、`ServerCapabilities`：`GET /api/info` 的响应 DTO，只含非敏感能力字段。`ServerCapabilities` 新增可选布尔 `upload`、`tagEdit`（默认 false；`toJson` 始终输出；旧 JSON 缺键按 false 解析，非布尔值报 `FormatException`；既有 4 个布尔仍必填）。
- `pairingTokenRegExp`：配对 token 形状，32 字节随机数的无填充 base64url（43 个字符）。
- `UploadLimits`：S2-05 冻结限制：chunkSize=4 MiB、maxUploadBytes=2 GiB、maxInitBodyBytes=16 KiB、maxFileNameLength=120、receivingTtlSeconds=24h、terminalRetentionSeconds=7d、maxSuffixAttempts=99、spaceSafetyMarginBytes=64 MiB、maxFinalPathLength=259、incomingDirectoryName=`.personal-music-incoming`、允许扩展名 mp3/flac/wav/ape/opus、requestId/sha256/taskId 正则。
- `UploadInitRequest`：`POST /api/upload/init` body DTO（`requestId/fileName/size/sha256`）；`fromJson` 只校验 JSON 形状与类型（size 必须为 int，不接受 double/字符串），语义校验（requestId/sha/size/文件名净化/扩展名）由服务映射到 `UPLOAD_*` 错误码；未知键忽略。

## 约定

- 配对成功返回 HTTP 201 与 `PairResponse`；token 原文只在响应中返回一次，服务端只保存其 SHA-256 摘要。
- 所有非成功 JSON 响应都使用 `ApiErrorEnvelope`；错误码以 `ApiErrorCodes` 为准，HTTP 状态码由服务端决定并有测试覆盖。
- 本包无运行时依赖；dev 依赖仅 `lints` 与 `test`。
- 包版本 `0.0.1-s0.6`（本轮未改发布版本/合规材料）；`ApiMetadata.apiVersion` 在 PC9-C 按 S2-05 冻结口径升为 `s2-05`（首个 wire 可见增量：capabilities.upload/tagEdit 与上传端点）。`serviceVersion` 仍是包构建版本 `0.0.1-s0.6`。不是完整 V1 API 契约。
- 上传错误码/限制与 `services/pc_core` 的实现一一对应；HTTP 状态码映射与线字段由 pc_core 测试覆盖（见 `services/pc_core/README.md` PC9-C 章与 `docs/evidence/2026-12-28-pc9-c-upload-service.md`）。

## 本地验证

`@powershell
# 可选：使用 D 盘依赖缓存
$env:PUB_CACHE = 'D:\toolchains\cache\pub'

dart pub get
dart analyze
dart test -r expanded
`@

2026-12-25 在 Windows + Dart 3.14.4 上实测：`dart analyze` 0 issue，14 个测试全部通过。2026-12-28 PC9-C 更新后复跑：`dart format lib test` 0 changed、`dart analyze` 0 issue、`dart test -r compact` **18 个测试全部通过**（新增 ApiPaths 上传路径、错误码、capabilities 新键/旧 JSON、apiVersion s2-05、UploadLimits、UploadInitRequest）。

## 不在范围

- 无 HTTP 客户端、服务端、重试、鉴权实现或持久化。
- 本包只定义契约常量/DTO，不包含上传端点、鉴权、上传状态机、目录校验、恢复/清理实现（在 `services/pc_core`）。未覆盖 S0-06/S2-05 之外的端点（曲库、歌单、封面、标签写回等），也不代表 S0-06、PC9 或 S0/S4 整体验收通过。
