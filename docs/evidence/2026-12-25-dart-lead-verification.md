# 主会话独立复核：Dart 契约与 LAN 服务探针（2026-12-25）

> 执行人：lead（未使用实现 agent 的测试结果代替）｜环境：Windows 11 x64，Dart 3.14.4，`PUB_CACHE=D:\toolchains\cache\pub`｜基线：`9c6e172` + 本轮工作树（待提交）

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
| `pc_core` | No issues found | +88: All tests passed! | 0 |

合计 102 通过 / 0 失败。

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

## 边界

- 只验证了服务端探针：127.0.0.1 回环、合成字节文件；**未验证** Android 客户端、真实 LAN、Windows 防火墙、ExoPlayer 对 Range/ETag 的兼容、后台/熄屏续播。
- 未验证 PIN 的真实 TTL/锁定 wall-clock 路径（由注入假时钟的 HTTP 测试覆盖）。
- 现存实现是内存态、无 token 持久化/撤销/设备管理，符合本轮探针边界，不是 V1 生产实现。
