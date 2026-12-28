# pm_client

personal-music 的纯 Dart HTTP 客户端（S3-02 PC 远程访问 / task L1），面向 PC 核心服务的 `s3-02` 契约：配对、曲库、专辑、封面、歌单与生产流。只使用 `dart:*` 与 `pm_contract`，不依赖 Flutter、shelf 或 `pc_core`。

- 包名：`pm_client`；位置：`packages/pm_client`；版本：`0.1.0`。
- 运行时依赖只有 `pm_contract`（path `../pm_contract`）；`dev_dependencies` 为 `lints ^6.0.0` 与 `test ^1.30.0`。
- 当前测试：`dart test` **75 个用例全绿**（2026-12-28，Dart 3.14.4 / Windows）。
- 本包**不包含**：重试、缓存、持久化、token 存储、日志/打印、上传与标签编辑端点封装、UI。

## 快速接入

```dart
import 'package:pm_client/pm_client.dart';
import 'package:pm_contract/pm_contract.dart';

final client = PcClient(baseUri: Uri.parse('http://127.0.0.1:8765'));
try {
  final info = await client.fetchInfo();
  if (!info.capabilities.library || !info.capabilities.playlists) {
    // 服务端未注入曲库 store（探针模式），库/歌单端点不可用。
  }

  // 配对：PIN 一次性；pair() 不会自动改 token。
  final pairing = await client.pair(pin: '123456', deviceName: '我的手机');
  client.setToken(pairing.token); // 仅在内存保存；不要打印或写日志。

  // 曲库：只发送非 null 的查询参数；默认值/夹取由服务端处理。
  final page = await client.queryTracks(
    search: '夜曲',
    sort: LibrarySortField.title,
    direction: LibrarySortDirection.asc,
    limit: 50,
  );
  final track = await client.getTrack(page.tracks.first.trackId); // 404 TRACK_NOT_FOUND -> null
  final cover = await client.getCover(track!.trackId, size: 256); // 404 -> null
  final albums = await client.listAlbums();

  // 歌单写操作：调用方生成幂等键；版本来自上一次 detail.version。
  final created = await client.createPlaylist(
    idempotencyKey: 'create-0001', // 8..64 个 [A-Za-z0-9_-]
    name: '跑步',
    description: '晨跑歌单',
    trackIds: <String>[track.trackId],
  );
  final updated = await client.updatePlaylist(
    playlistId: created.id,
    idempotencyKey: 'update-0001',
    expectedVersion: created.version,
    name: '晨跑',
    description: '工作日',
  );
  await client.deletePlaylist(
    playlistId: updated.id,
    expectedVersion: updated.version,
  );

  // 流：返回响应头后立即返回，body 是实时流，必须由调用方消费或取消。
  final stream = await client.openStream(track.trackId, rangeStart: 0, rangeEnd: 65535);
  await for (final chunk in stream.body) {
    // 交给播放器/写盘；不要在消费前 close() 客户端。
  }
} on PcClientException catch (error) {
  // error.statusCode / error.code / error.message / error.currentPlaylist
  // message 为服务端固定安全文案或客户端固定文案，不含 token/URL。
} finally {
  client.close(); // 幂等；强制关闭底层 HttpClient 并清空内存 token
}
```

## 方法签名

```dart
PcClient({
  required Uri baseUri,
  String? token,
  Duration timeout = const Duration(seconds: 15),
  HttpClient? httpClient,
});

void setToken(String? token);
void close();

Future<ServerInfo> fetchInfo();
Future<PairResponse> pair({required String pin, required String deviceName});
Future<TrackPageDto> queryTracks({
  String? search,
  LibrarySortField? sort,
  LibrarySortDirection? direction,
  int? limit,
  String? cursor,
  bool? backward,
  String? locate,
});
Future<TrackDto?> getTrack(String trackId);
Future<List<AlbumDto>> listAlbums();
Future<PcCover?> getCover(String trackId, {int? size});
Future<List<PlaylistSummaryDto>> listPlaylists();
Future<PlaylistDetailDto?> getPlaylist(String playlistId);
Future<PlaylistDetailDto> createPlaylist({
  required String idempotencyKey,
  required String name,
  String? description,
  List<String>? trackIds,
});
Future<PlaylistDetailDto> updatePlaylist({
  required String playlistId,
  required String idempotencyKey,
  required int expectedVersion,
  required String name,
  required String description,
});
Future<void> deletePlaylist({required String playlistId, required int expectedVersion});
Future<PlaylistDetailDto> addPlaylistTracks({
  required String playlistId,
  required String idempotencyKey,
  required int expectedVersion,
  required List<String> trackIds,
});
Future<PlaylistDetailDto> removePlaylistTracks({
  required String playlistId,
  required String idempotencyKey,
  required int expectedVersion,
  required List<String> trackIds,
});
Future<PcStreamResponse> openStream(
  String trackId, {
  int? rangeStart,
  int? rangeEnd,
  bool head = false,
});
```

| 方法 | HTTP 端点 | 成功返回 | 备注 |
| --- | --- | --- | --- |
| `fetchInfo` | `GET /api/info` | `ServerInfo` | 含 `capabilities.library/playlists`（旧服务端缺省 false） |
| `pair` | `POST /api/pair` | `PairResponse` | JSON `{pin, deviceName}`；**不**自动 `setToken` |
| `queryTracks` | `GET /api/library/tracks` | `TrackPageDto` | `sort`/`direction` 用 `wireName`；只发送非 null 参数 |
| `getTrack` | `GET /api/library/tracks/<trackId>` | `TrackDto?` | 仅 404 `TRACK_NOT_FOUND` → null |
| `listAlbums` | `GET /api/library/albums` | `List<AlbumDto>` | 解析 `{"albums":[...]}` |
| `getCover` | `GET /api/library/tracks/<trackId>/cover[?size=N]` | `PcCover?` | 任意 HTTP 404 → null；`size` 原样交给服务端校验 |
| `listPlaylists` | `GET /api/playlists` | `List<PlaylistSummaryDto>` | 解析 `{"playlists":[...]}` |
| `getPlaylist` | `GET /api/playlists/<playlistId>` | `PlaylistDetailDto?` | 任意 HTTP 404 → null |
| `createPlaylist` | `POST /api/playlists` | `PlaylistDetailDto` | 头 `Idempotency-Key`；body `PlaylistCreateRequest`（null 字段省略） |
| `updatePlaylist` | `PATCH /api/playlists/<playlistId>` | `PlaylistDetailDto` | 头 `Idempotency-Key` + `If-Match: "<expectedVersion>"`；body `{name, description}` |
| `deletePlaylist` | `DELETE /api/playlists/<playlistId>` | `void` | 仅 `If-Match: "<expectedVersion>"`（**不**发 `Idempotency-Key`）；204 无 body 正常完成 |
| `addPlaylistTracks` | `POST /api/playlists/<playlistId>/items` | `PlaylistDetailDto` | 头 `Idempotency-Key` + `If-Match`；body `{trackIds}` 保序保留重复 |
| `removePlaylistTracks` | `POST /api/playlists/<playlistId>/items/remove` | `PlaylistDetailDto` | 头 `Idempotency-Key` + `If-Match`；body `{trackIds}` |
| `openStream` | `GET`/`HEAD /api/stream/<trackId>` | `PcStreamResponse` | 200/206 成功；可选单 Range；body 不缓冲 |

所有 id 作为单个路径段百分号编码（`ApiPaths.libraryTrack/playlist/...`），响应体按 UTF-8 严格解码；JSON 请求体按 UTF-8 编码。资源 id 为 `.` 或 `..` 时在发请求前抛 `ArgumentError`（避免被 `Uri` 归一化到其它端点）。

## 构造、token 与生命周期

- **baseUri 校验**：必须是 `http` 或 `https`、host 非空、无 query、无 fragment；否则构造时抛 `ArgumentError`（不带 URL 值，避免回显凭据）。可带基路径前缀（如 `http://host:8765/pm`），所有请求路径都会保留该前缀；末尾斜杠会被归一化。未禁止 URI 中的 userinfo，但任何异常/消息都不会输出 baseUri。
- **token**：构造参数 `token` 或 `setToken(String?)` 设置；`null`/空串清除。只保存在内存中，绝不写入异常、日志或打印。`setToken` 拒绝空白/控制字符（`ArgumentError` 且不回显 token 值）；合法字符集为可见 token 字符（`[A-Za-z0-9._~+/=-]`）。
- **Authorization**：只要设置了 token，**所有**请求都会带 `Authorization: Bearer <token>`（包括 `fetchInfo` 与 `pair`）；未设置时不带该头。`pair` 成功不会自动改 token，调用方须自行 `setToken(response.token)`。
- **timeout**：默认 15 秒。对返回整体 DTO/字节的方法，它是整个请求的总时限（连接、发送、响应头、读完响应体）；对 `openStream`，它只覆盖连接与响应头（以及 HEAD 的空响应体），**不限制**之后消费 body 的时间。
- **httpClient**：可注入自定义 `HttpClient` 用于测试/传输设置；`PcClient` 接管其所有权，`close()` 会连同注入的实例一起强制关闭，不要复用。构造校验（baseUri 或 token 非法）失败时也会立即关闭该 `HttpClient`，避免无客户端可关闭而泄漏。
- **close()**：幂等；置为已关闭、清空内存 token、`HttpClient.close(force: true)`（中止在途请求与未消费的流）。关闭后任何请求方法立即抛 `PcClientException(code: CLIENT_CLOSED, statusCode: null)`，不会发出请求。
- **无日志/打印**：包内没有任何 `print`/日志调用；调用方不要打印 token 或异常中的服务端原始内容（本包异常本身已只含安全文案）。

## 请求头、幂等与 JSON

- JSON 请求：`Accept: application/json`；有 body 时 `Content-Type: application/json; charset=utf-8`、`Content-Length`；请求体为 UTF-8 编码的 `PlaylistCreateRequest/PlaylistUpdateRequest/PlaylistItemsRequest/PairRequest` 的 `toJson()`。无 body 的 `GET`/`DELETE`/`HEAD` 不发 `Content-Type`。
- 封面与流：`Accept: */*`、`Accept-Encoding: identity`（显式请求不压缩并原样返回字节，避免二进制/音频被传输层压缩）。
- **不跟随重定向**（`followRedirects = false`）：3xx 视为非成功响应，按错误处理，避免 Bearer token 被带到其它地址。
- **Idempotency-Key**：`createPlaylist`、`updatePlaylist`、`addPlaylistTracks`、`removePlaylistTracks` 由 `idempotencyKey` 参数自动填入同名请求头；`deletePlaylist` 按 §3 不发该头。键的生成与重试复用由调用方负责：同一逻辑操作重试必须复用同一键与相同载荷（服务端格式 `^[A-Za-z0-9_-]{8,64}$`，不合法时服务端返回 400 `INVALID_REQUEST`，本包原样抛 `PcClientException`）。
- **If-Match**：`updatePlaylist`、`deletePlaylist`、`addPlaylistTracks`、`removePlaylistTracks` 自动发送强校验器 `"<expectedVersion>"`（例如 `expectedVersion: 3` → `If-Match: "3"`）。`expectedVersion` 传 0/负数不会被客户端拦截，由服务端返回 400。
- 没有自动重试循环；收到 409 `REQUEST_ID_CONFLICT` 时由调用方决定换键或放弃。2xx 的 JSON/删除响应即视为成功（不限定 201/200/204 字面值），但期望 JSON 的端点必须能解析出合法 DTO，否则 `INVALID_RESPONSE`；`DELETE` 的成功响应体被忽略。

## 404 的 null 约定

只有以下三个方法返回 `null` 而不抛异常：

| 方法 | 返回 null 的条件 | 其它情况 |
| --- | --- | --- |
| `getTrack` | HTTP 404 且错误封套 `error.code == TRACK_NOT_FOUND` | 404 但其它错误码 → 抛该 `PcClientException`；404 但错误体不是合法封套 → `INVALID_RESPONSE`（statusCode 404） |
| `getCover` | **任意** HTTP 404（不要求错误体能解析；响应体仍被读完清理） | 非 404 的非 2xx 解析错误封套后抛出；2xx 缺非空 `Content-Type` 或 `ETag` → `INVALID_RESPONSE`（statusCode 为该 2xx 状态码） |
| `getPlaylist` | **任意** HTTP 404（响应体被读完清理） | 非 404 的非 2xx 抛异常；2xx 畸形 DTO → `INVALID_RESPONSE` |

其它所有非成功响应都抛 `PcClientException`：包括 `openStream` 的 404 `TRACK_NOT_FOUND`/416 `RANGE_NOT_SATISFIABLE`、`fetchInfo` 的任意错误、所有歌单写操作的 404/409/412。`getTrack` 的 404 若没有合法错误封套无法确认 `TRACK_NOT_FOUND`，因此抛 `INVALID_RESPONSE`。

## 错误模型

```dart
class PcClientException implements Exception {
  final int? statusCode;          // 无响应（网络/超时/已关闭）时为 null
  final String code;              // 客户端码或服务端错误封套 error.code
  final String message;           // 服务端安全文案或客户端固定文案
  final PlaylistDetailDto? currentPlaylist; // 412 时的最新歌单（若有）
}
```

客户端自有的 `code`（`PcClientErrorCodes`）：

| code | 场景 | statusCode | message |
| --- | --- | --- | --- |
| `NETWORK_ERROR` | 连接失败、连接被重置/中止、超时（含响应体超时、错误响应体超时）、请求在途时 `close()` 等；也包括外部关闭了注入的 `HttpClient`（`StateError`） | `null` | `The request timed out.` 或 `The request failed due to a network error.` |
| `INVALID_RESPONSE` | 2xx 但 UTF-8 非法/非 JSON/不符合 DTO 形状；或非 2xx 但错误体不是合法 `ApiErrorEnvelope`；或 2xx 封面缺 `Content-Type`/`ETag`；或 412 的 `current` 存在但形状非法 | 收到 HTTP 响应时为该状态码，否则 `null` | 固定安全文案（不回显响应体） |
| `CLIENT_CLOSED` | `close()` 之后调用任何请求方法 | `null` | `The client is closed.` |

服务端错误：非 2xx 响应解析 `{"error":{"code","message"}}`，`statusCode`/`code`/`message` 原样取自响应；`412` 额外解析顶层 `current` 为 `PlaylistDetailDto` 放入 `currentPlaylist`。`412` 无 `current`（或为 `null`）时 `currentPlaylist` 为 `null` 但保留 `PRECONDITION_FAILED`；`current` 存在但畸形时按 `INVALID_RESPONSE`（statusCode 412）处理。

**绝不包含 token / URL 凭据 / 原始响应体**：客户端固定文案不含 token、baseUri、host:port、userinfo；服务端封套文案来自服务端固定安全文案。`PcClientException.toString()` 只包含状态码、错误码与 message，不包含请求 URI 或响应体。

`ArgumentError`（不是 `PcClientException`，属调用方编程错误，且在发请求前抛出）：非法 `baseUri`、非法 token 字符、非法 Range 参数（`rangeEnd` 缺 `rangeStart`、负数、`rangeEnd < rangeStart`）、资源 id 为 `.`/`..`。

## openStream 规则

- 成功状态仅接受 `200` 与 `206`；其它状态（含 `404 TRACK_NOT_FOUND`、`416 RANGE_NOT_SATISFIABLE`、3xx、5xx、204 等）都会先**读完错误响应体**（清理连接）再抛 `PcClientException`。错误体不是合法封套时为 `INVALID_RESPONSE`。
- `GET` 返回的 `body` 是 `HttpClientResponse` 的实时包装流，**不会整段缓冲**：`openStream` 在响应头到达后即完成；调用方必须消费 `body` 至结束或取消订阅。未消费会占用连接；`close()` 会强制中止。
- `body` 消费期间若底层连接中断/出错，会以 `PcClientException(code: NETWORK_ERROR, message: 'The response stream was interrupted.', statusCode: null)` 呈现；消费不受构造时 `timeout` 限制。
- `HEAD`（`head: true`）：读取并释放空的 HEAD 响应后返回 `body: Stream<List<int>>.empty()`；`contentLength/contentType/etag/contentRange` 取自响应头。HEAD 响应在返回前已清理，可立即复用连接。
- Range：`rangeStart` 与 `rangeEnd` 为 0 起始的**闭区间**字节位置；只给 `rangeStart` 发送 `Range: bytes=<start>-`，两者都给发送 `Range: bytes=<start>-<end>`，都不给不发 `Range`。`HEAD` 也可带 Range。
- `PcStreamResponse.contentLength`：`Content-Length` 存在且为合法非负整数时非 null，否则 null；`contentType`/`etag`/`contentRange` 在缺失或空值时 null。
- `timeout` 不作用于 body 消费；`openStream` 另含“等待响应头”的超时（`NETWORK_ERROR`，message `The request timed out.`）。

## 相对设计 §7 的补充与实现决策

接口、语义、错误码与 404/412/幂等/Range 约定均按设计 §7（及 §3/§4）实现；以下是冻结文本未逐字规定、由本包明确并测试的决策，供 H1/QA 对照：

1. `addPlaylistTracks`/`removePlaylistTracks` 采用命名参数 `{playlistId, idempotencyKey, expectedVersion, trackIds}`（与 `updatePlaylist` 同风格）；`deletePlaylist` 按 §3 仅要求 `If-Match`，因此没有 `idempotencyKey` 参数、也不发该头。幂等键不是自动随机生成的：调用方必须显式提供以支持安全重试。
2. 额外客户端错误码 `CLIENT_CLOSED`；`NETWORK_ERROR`/`INVALID_RESPONSE` 与设计一致。错误封套解析失败时 statusCode 取 HTTP 状态码（设计未规定时可预期）。
3. `getCover`/`getPlaylist` 的 `404 → null` 只按状态码判断（不要求错误封套可解析）；`getTrack` 必须确认 `TRACK_NOT_FOUND`，否则 404 畸形体报 `INVALID_RESPONSE`。
4. 2xx 封面缺 `Content-Type` 或 `ETag` 视为畸形响应（`INVALID_RESPONSE`）。`PcCover.mimeType`/`etag` 为非空字符串，`bytes` 为 `Uint8List`；`PcCover` 不暴露状态码。
5. 412 的 `current` 缺失/为 null → `currentPlaylist == null` 且保留原错误码；存在但畸形 → `INVALID_RESPONSE`。412 解析逻辑对所有方法生效。
6. `httpClient` 注入即转移所有权（`close()` 强制关闭它）。`close()` 之后 token 被清空；`setToken` 之后仍可调用但请求始终抛 `CLIENT_CLOSED`。
7. 不跟随重定向；二进制/流请求发送 `Accept-Encoding: identity`；`openStream` 仅接受 200/206。`openStream` 成功体为原始流（不缓冲），body 流内错误映射为 `NETWORK_ERROR`（设计只规定了请求级错误统一 `PcClientException`，此处对消费期错误同样统一）。
8. 总超时语义：普通方法为“调用开始到响应体读完”的单一总时限；`openStream` 为“到响应头到达（HEAD 含空体读完）”。`getCover`、`deletePlaylist` 等同样受该总时限约束。
9. baseUri 支持可选的路径前缀；`getCover` 的 `size` 不在客户端校验（原样作为 `size` 查询参数；服务端 400 时抛 `PcClientException`）。token 字符集校验（可见 token 字符）为客户端附加保护，非设计强制。
10. 未实现 §7 之外的上传/标签编辑端点封装、设备列表/撤销 HTTP（设计明确不在本轮）；`pair` 不做 `deviceName` trim 或 PIN 本地校验（服务端负责并返回封套错误）。

## 本地验证

```powershell
$env:PUB_CACHE = 'D:\toolchains\cache\pub'
$dart = 'D:\toolchains\dart-sdk\dart-sdk\bin\dart.exe'
& $dart pub get --offline
& $dart format --output=none --set-exit-if-changed lib test
& $dart analyze
& $dart test -r compact
```

2026-12-28 实测（Dart 3.14.4，Windows）：`dart pub get --offline` 成功；`dart format --output=none --set-exit-if-changed lib test` → 0 changed；`dart analyze` → `No issues found!`；`dart test -r compact` → **75 个测试全部通过**（连续 3 次重复运行均 75/75，exit 0）。

测试分布（本地回环 `HttpServer` fake，逐请求记录 method/path/pathSegments/query/headers/body/remotePort）：

- `test/pc_client_core_test.dart`（23）：构造校验（scheme/host/query/fragment、不泄漏凭据）、默认/自定义 timeout、`fetchInfo`、Authorization 与 `setToken`、base 路径前缀、401/403 封套、非 JSON/畸形/非法 UTF-8 响应、错误封套缺字段、不跟随重定向、`pair`（不自动改 token、PIN 错误、畸形 201）、连接拒绝与响应头/响应体超时、`close()` 幂等与全部方法 `CLIENT_CLOSED`、注入 `HttpClient` 的使用与关闭、在途请求被 `close()` 中止。
- `test/pc_client_library_test.dart`（19）：`queryTracks` 默认无查询参数、全部查询参数与 wire 名、`backward=false`、全部排序枚举、400 `INVALID_CURSOR`/`INVALID_REQUEST`、畸形页；`getTrack` 编码 id/200 解析/404 `TRACK_NOT_FOUND`→null/404 其它码/404 畸形体/畸形 200；`listAlbums` 解析/畸形/403 封套；`getCover` 200 原始字节 + `Content-Type`/`ETag`、`size` 查询与编码 id、任意 404→null、缺 `ETag`/`Content-Type` → `INVALID_RESPONSE`、500 封套。
- `test/pc_client_playlists_test.dart`（21）：`listPlaylists`/`getPlaylist`（含编码 id、404→null、畸形体、500）；`createPlaylist`（`Idempotency-Key`、JSON/UTF-8、缺省字段省略、201 解析、409/400/畸形 201）；`updatePlaylist`（`PATCH`、`If-Match`、body、200；412 解析 `current`、412 无 `current`、412 畸形 `current`、404/409）；`deletePlaylist`（`DELETE`、仅 `If-Match`、204 空 body、412 `current`、404）；`addPlaylistTracks`/`removePlaylistTracks`（路径、`Idempotency-Key` + `If-Match`、`{trackIds}` 保序/重复、200、400/404/412 `current`）。
- `test/pc_client_stream_test.dart`（12）：GET 200 头与字节流、编码 id；206 闭区间 Range；`bytes=<start>-` 与 `bytes=0-0`；Range 参数校验（不发请求）；HEAD 头 + 空流 + 连接复用；404 错误体先读完再抛且连接可复用；416 `RANGE_NOT_SATISFIABLE` 清理与复用；畸形非 JSON 错误体清理与复用；不缓冲（响应头到达即返回、首块在响应结束前到达）；body 消费不受请求超时限制；响应头超时；body 中途断开映射为 `NETWORK_ERROR`。
- `test/support/fake_pc_server.dart`、`test/support/fixtures.dart`：可配置 handler 的回环 `HttpServer`、请求记录与 JSON/错误封套/文本发送辅助、DTO 夹具。

## 不在范围与限制

- 不封装 `/api/upload/*`、`/api/tracks/<id>/edit`、`/api/covers/stage` 等上传/标签编辑端点（不属 §7 客户端范围；需要时另行扩展，仍只依赖 `pm_contract` 与 `dart:*`）。
- 不做重试、退避、重定向跟随、代理/证书配置、token 刷新、缓存或持久化；`HttpClient` 的代理/TLS 等设置可通过注入 `httpClient` 在构造前配置（注意 `close()` 会关闭它）。
- 客户端不校验歌单名称/描述长度、trackId 是否存在、幂等键格式、版本范围或游标完整性；这些由服务端校验并返回封套错误，客户端原样映射为 `PcClientException`（`INVALID_REQUEST`、`INVALID_CURSOR`、`PRECONDITION_FAILED` 等）。
- 本 README 的“全部通过”仅指本包离线 `dart format`/`analyze`/`test`；不代表任何真机/LAN 物理网络、App 侧或 S3 全片验收，也不代表应用内已启动远程服务。

## 给 H1（apps/pc 宿主/集成）的使用要点

1. 服务已在回环/指定端口监听后，用实际端口构造 `PcClient(baseUri: Uri.parse('http://127.0.0.1:<port>'))`；停止/重建宿主时务必 `close()` 旧客户端，再丢弃其 token。
2. 配对流程：`final r = await client.pair(pin: pin, deviceName: name); client.setToken(r.token);`。`pair` 不自动设置 token；token 只留内存，不打印、不写 prefs；收到 401 时按需重新配对。PIN 一次性/锁定/过期由服务端返回 `PIN_*` 错误码，可按 `code` 提示用户。
3. 真实回环集成测试可用“后续请求与前一请求 `remotePort` 相同”验证流/错误响应已被读完并复用连接；`openStream` 拿到 `PcStreamResponse` 后必须消费完 `body` 或取消订阅（例如用 `await for` 写入文件/交给播放器），不要只取头部就丢弃。`Range` 是 0 起始闭区间；`HEAD` 返回空 `body`。
4. 歌单写操作遇到 412：捕获 `PcClientException`，若 `code == 'PRECONDITION_FAILED'`（或 `statusCode == 412`），优先用 `currentPlaylist` 更新界面/版本并提示冲突，否则调用 `getPlaylist` 重新加载；重试需使用新的 `idempotencyKey`（同一逻辑重试则复用旧键与相同载荷）。
5. 幂等键由宿主生成（例如 UUID 去掉连字符，或时间戳+随机数，长度 8–64、仅 `[A-Za-z0-9_-]`），同一用户动作在重试时复用；不同动作不要复用。`deletePlaylist` 不需要幂等键。
6. 仅当 `fetchInfo().capabilities.library/playlists` 为 true 时调用库/歌单方法；探针模式会返回 `NOT_FOUND` 等封套错误。
7. 所有错误统一按 `PcClientException` 处理：`code` 用于逻辑分支（`NETWORK_ERROR` 可提示网络/超时，`INVALID_RESPONSE` 提示服务异常），`message` 可直接用于安全日志/提示（不含 token/URL）；不要把原始响应体或 token 写入 UI/日志。
8. 需要自定义超时（集成测试防挂起）时构造时传更短 `timeout`；注意它只限制到响应头/整体 DTO 读完，不限制流 body 消费时长。
