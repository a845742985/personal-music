# 主会话独立复核：Dart 契约与 LAN 服务探针（2026-12-25）

> 执行人：lead（未使用实现 agent 的测试结果代替）｜环境：Windows 11 x64，Dart 3.14.4，`PUB_CACHE=D:\toolchains\cache\pub`｜基线：`9c6e172` + 本轮实现 `ccc0999`/`de80aaf` + 收尾改动

## 单元/HTTP 测试

```powershell
cd packages\pm_contract
dart pub get; dart analyze; dart test
cd ..\..\services\pc_core
dart pub get; dart analyze; dart test
```

| 包 | analyze | test | 退出码 |
| --- | --- | --- | --- |
| `pm_contract` | No issues found | +14: All tests passed! | 0 |
| `pc_core` | No issues found | +92: All tests passed!（final） | 0 |

测试演进：首轮 14+88 = 102 通过。独立 QA 发现“启动后文件被删除时，响应流异步异常向 stderr 泄漏完整路径/栈”的 P1 后，主会话修改 `server.dart`（鉴权/Range 校验后先打开 `RandomAccessFile`，文件不可用返回 JSON 404；流式读取异常只结束流并始终关闭句柄），新增 `missing_file_http_test.dart` → 89。聚焦复评确认 P1 关闭，并发现 HEAD 残留句柄的 P2；主会话修复（HEAD 验证可读后立即关闭，不再把懒加载流交给会被 shelf_router 丢弃的 body），新增 `head_http_test.dart` 3 个用例 → **92**。最终 `pm_contract` 14 + `pc_core` 92 = **106 通过 / 0 失败**，analyze 0 issue；另用真实 CLI 复现删除场景得到 JSON 404、stderr **0 字节**、日志无完整路径/文件名/异常类。

## 真实进程 HTTP 冒烟（127.0.0.1:63765，临时端口）

服务由 `dart run bin/pc_core_server.dart --host 127.0.0.1 --port 0 --media <合成 256 字节文件> --pin <临时 PIN>` 启动，使用 `curl.exe` 请求；测试 PIN 与 token 不写入本文。结果：

| 步骤 | 请求 | 实际结果 |
| --- | --- | --- |
| 服务信息 | `GET /api/info` | 200，JSON 含 service/version/apiVersion/capabilities/trackCount，无 PIN/token/路径 |
| 错误 PIN | `POST /api/pair`（错误 6 位 PIN） | 401 `PIN_INVALID` |
| 正确 PIN | `POST /api/pair` | 201，返回 token 长度 43（32 字节 base64url 无填充） |
| PIN 重用 | 同一 PIN 再次 `POST /api/pair` | 401 `PIN_ALREADY_USED` |
| 无 token 播放 | `GET /api/stream/sample.bin` | 401 `UNAUTHORIZED` |
| Range | `GET /api/stream/sample.bin` + Bearer + `Range: bytes=0-15` | **206**；`Content-Range: bytes 0-15/256`、`Content-Length: 16`、`Accept-Ranges: bytes`；返回 16 字节与源文件前 16 字节逐字节一致 |
| 越界 Range | `Range: bytes=999-1000` | 416 `RANGE_NOT_SATISFIABLE` |
| 全量流 | 带 token 无 Range | 200 |
| 日志检查 | 读取服务 stdout | 9 行（启动 + 8 请求）；检索不到临时 PIN、token、`Bearer` 或媒体完整路径 |

服务日志示例（不含敏感信息）：

```text
pc_core listening on http://127.0.0.1:63765 (tracks: 1)
GET /api/info 200 4ms
POST /api/pair 401 5ms
POST /api/pair 201 2ms
POST /api/pair 401 0ms
GET /api/stream/<trackId> 401 0ms
GET /api/stream/<trackId> 206 1ms
GET /api/stream/<trackId> 416 0ms
GET /api/stream/<trackId> 200 0ms
```

## QA 修复复核（删除文件）

```text
DELETE <临时媒体文件>
GET /api/stream/deleted-sample.mp3  (Bearer)
→ HTTP 404 JSON: {"error":{"code":"TRACK_NOT_FOUND","message":"Track file is no longer available."}}
stderr 0 bytes；stdout 仅启动行 + POST /api/pair 201 + GET /api/stream/<trackId> 404；
日志不含临时目录、媒体文件名、FileSystemException 或 token。
```

新增测试 `services/pc_core/test/missing_file_http_test.dart` 覆盖普通 GET 与带 Range 的 404、响应和日志不含路径/文件名/异常类。

## QA 聚焦复评 + HEAD 修复（P2）

- 聚焦复评：Dart P1、Android controller P1、env.ps1 P1 全部确认关闭；无新 P0/P1；指出 HEAD 请求打开 `RandomAccessFile` 后响应体被 shelf_router 丢弃，懒加载流不进入 `finally`，实测 100 次 HEAD 句柄 176→277 且文件被锁。
- 修复：`_handleStream` 在 HEAD 时验证文件可读后立即 `reader.close()`，只返回状态和响应头（`Content-Length`/`Content-Range`/`ETag`），不构造响应体；GET 的流式路径不变。
- 验证：`head_http_test.dart` 3 用例通过——100 次 HEAD 后 `deleteSync()` 成功（Windows 无残留句柄）、Range HEAD 返回 206 headers-only（`Content-Range: bytes 0-3/257`、`Content-Length: 4`）、无 token 401、越界 Range 416、删除后 HEAD 404。合计 pc_core 92 tests / 0 失败。

## 边界

- 只验证了服务端探针：127.0.0.1 回环、合成字节文件；**未验证** Android 客户端、真实 LAN、Windows 防火墙、ExoPlayer 对 Range/ETag 的兼容、后台/熄屏续播。
- 已知 S0 探针限制（由 QA 列为 P2，交付记录登记）：超限 body 读取无总上限/超时、`close()` 非 force、全局 PIN 锁定可被未认证请求用于 60s DoS、非 bytes/多段 Range 统一 416（非完整 RFC 行为）、同名替换后元数据快照不刷新。
- 未验证 PIN 的真实 TTL/锁定 wall-clock 路径（由注入假时钟的 HTTP 测试覆盖）。
- 现存实现是内存态、无 token 持久化/撤销/设备管理，符合本轮探针边界，不是 V1 生产实现。
