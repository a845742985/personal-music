# pm_contract

personal-music 的纯 Dart 共享 HTTP 契约（S0-06 探针）。只包含 API 路径、错误码与 DTO/JSON 编解码，不含客户端、服务端或 I/O 逻辑。

## 内容

- `ApiMetadata`：`serviceName`、`serviceVersion`、`apiVersion`、`bearerScheme`。
- `ApiPaths`：`/api/info`、`/api/pair`、`/api/stream/`；`ApiPaths.stream(trackId)` 将 trackId 百分号编码为单个路径段。
- `ApiErrorCodes` 与 `ApiErrorEnvelope`：统一错误信封 `{"error":{"code":"...","message":"..."}}`。
- `PairRequest`、`PairResponse`：配对请求/响应 DTO；pin、deviceName 上限均为 128 字符，deviceName 去首尾空白后必须非空。
- `ServerInfo`、`ServerCapabilities`：`GET /api/info` 的响应 DTO，只含非敏感能力字段。
- `pairingTokenRegExp`：配对 token 形状，32 字节随机数的无填充 base64url（43 个字符）。

## 约定

- 配对成功返回 HTTP 201 与 `PairResponse`；token 原文只在响应中返回一次，服务端只保存其 SHA-256 摘要。
- 所有非成功 JSON 响应都使用 `ApiErrorEnvelope`；错误码以 `ApiErrorCodes` 为准，HTTP 状态码由服务端决定并有测试覆盖。
- 本包无运行时依赖；dev 依赖仅 `lints` 与 `test`。
- 版本 `0.0.1-s0.6`，对应 S0-06 探针；不是完整 V1 API 契约。

## 本地验证

`@powershell
# 可选：使用 D 盘依赖缓存
$env:PUB_CACHE = 'D:\toolchains\cache\pub'

dart pub get
dart analyze
dart test -r expanded
`@

2026-12-25 在 Windows + Dart 3.14.4 上实测：`dart analyze` 0 issue，14 个测试全部通过。

## 不在范围

- 无 HTTP 客户端、服务端、重试、鉴权实现或持久化。
- 未覆盖 S0-06 之外的端点（曲库、歌单、上传、标签等），也不代表 S0-06 或 S0 整体验收通过。
