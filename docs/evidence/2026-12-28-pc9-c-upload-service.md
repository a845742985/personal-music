# PC9-C 上传状态机、HTTP 五端点与恢复清理 — 证据（2026-12-28）

- 任务：共享任务 `task-24`（PC9-C）；工作目录 `E:\AI内容\GitHub项目\personal-music`；基线 HEAD `8960ce6`（PC9-A v7/store/ingest；PC9-B Rust 已在 `671c1d7`）；未提交 git。
- 范围：仅 `services/pc_core/**`、`packages/pm_contract/**`、本证据文件。未改 `apps/pc`、`native/rust_core`、`scripts`、开发记录/开发计划/根 README；未访问真实曲库；未启动 app server；临时目录由测试夹具在包内 `.dart_tool/pm_test_tmp` 创建并清理，未改系统 TEMP。
- 结果：UploadService（init/prepareChunk/appendChunk/status/complete/abort/recoverAndCleanup/cleanup）、PcCoreServer 可注入五端点（Bearer/远端私网/错误封套/日志模板/capabilities.upload）、两个最小 store 补充 API、pm_contract 上传契约/错误码/能力/限制/DTO 已落地；`dart format` 0 changed、`dart analyze` 两包均 **No issues found!**；`dart test -r compact`：pc_core **359 passed**（既有 275 + 新增 84；约 7 秒），pm_contract **18 passed**。未包含 FRB/UI。

## 1. 交付文件

- 新增：
  - `services/pc_core/lib/src/upload/upload_service.dart`（UploadService、DTO、`UploadServiceException`、`sanitizeUploadFileName`、`formatUploadTimestamp`、限制常量、键控互斥、恢复/清理、测试钩子 `UploadServiceHooks`）。
  - `services/pc_core/test/upload/upload_service_test_utils.dart`（真实临时目录 + `RealFsUploadPlatform` + fixture；平台默认按 Rust `.part` 扩展名语义拒绝并支持 hash/move/inspect/identity/space/race 注入）。
  - `services/pc_core/test/upload/upload_service_test.dart`（13）、`upload_service_flow_test.dart`（30）、`upload_recovery_test.dart`（22）、`upload_store_repair_test.dart`（2）、`upload_http_test_utils.dart`、`upload_http_test.dart`（17）。
  - 本证据文件。
- 修改：
  - `services/pc_core/lib/src/server.dart`：构造参数 `uploadService` / `uploadRemoteAddressResolver`；注入时注册 5 个上传路由与 405 fallback；`start()` 调 `recoverAndCleanup()`；远端地址分类 `isAllowedUploadRemoteAddress`；错误映射增 `UploadServiceException`；`/api/info` capabilities；`_readJsonBody` 支持自定义上限。
  - `services/pc_core/lib/src/library/library_store.dart`：新增 `repairUploadTaskOffset`、`updateUploadTaskMergingTarget`（不改 A 既有方法语义）。
  - `services/pc_core/lib/pc_core.dart`：导出 `upload_service.dart`。
  - `services/pc_core/test/info_pair_http_test.dart`：capabilities 键集与 `upload/tagEdit=false`。
  - `packages/pm_contract/lib/src/{api.dart,error_codes.dart,models.dart,upload.dart}`、`pm_contract.dart`、`README.md`、`test/pm_contract_test.dart`。
  - `services/pc_core/README.md`：顶部当前状态/info 示例/日志模板/代码结构 + 文末新增 **PC9-C 章**（2026-12-28）。
- 未改：`apps/pc`、`native/rust_core`、`scripts`、开发记录/计划/根 README。

## 2. 实现摘要（对照设计 §5/§6/§8/§9）

- **init**：requestId/size/sha256/fileName 校验 → 读 `upload_settings`（无设置调 `ensureDefaultUploadDir`；唯一自动创建默认目录处）→ requestId 幂等（同净化文件名+size+sha 返回 200 现状；不同负载 409 UPLOAD_REQUEST_CONFLICT；不新建）→ 已知内容 `findPresentTrackByContentHash` 命中返回 200 duplicate（不建任务/临时目录）→ 逐段解析/校验目标根与目录（canonical 相等、非重解析点、写前边界；显式设置失效 409 不回退）→ 最终路径长度（≤259）→ 空间预检（`freeBytes >= size + 64 MiB` → 507）→ 确保 `.personal-music-incoming` 为普通目录（缺失 dart:io 创建；文件/重解析点/canonical 不符 409）→ `createUploadTask`（receiving/offset 0/temp_rel_path/expires now+24h）→ 201。
- **chunk**：认证→Content-Length（缺失 411）→长度（1..4 MiB；否则 413）→offset 解析（400）→`prepareChunk`（404/410/409/416 头/413）→有界读取 body→`appendChunk` 在 task 锁内复验、根/目录/incoming/临时路径安全、空间（不足 507 不推进）→`.part` append 对齐（短则回退 offset+416；长则截断到 DB offset）→writeFrom+flush→`updateUploadTaskOffset`。写后 DB 失败 500、文件超前，恢复截断。
- **complete**：task 锁+目录锁；completed/duplicate 幂等；failed/aborted 409；expired 410；receiving 未满 409 UPLOAD_INCOMPLETE；receiving 满 → 大小/SHA 校验（失败先提交 failed 再删临时→422）→内容/标签（不支持/元数据失败→failed+删文件→415；平台异常/IO→保留重试 500）→去重→选名（`stem (n).ext`，0..99，长度/路径校验）→先 `setUploadTaskMerging(target)` 落库→flush→`moveNoReplace`→stat/identity→`ingestUploadedFile(uploadTaskId)`（同事务 completed）。改名 moved 成功；alreadyExists 更新 target 重试；crossVolume→failed+清理来源；denied/failed→保持 merging+error 可重试；入库失败保持 merging+最终文件（不删）可重试/恢复；完成后再 complete 幂等。
- **去重**：`findPresentTrackByContentHash`（只未缺失）→ 同 size 未缺失候选 `listContentCandidatesBySize` 惰性 `sha256File(root/rel)` + `setTrackContentSha256` 回填（匹配/不同都回填；不可读/缺失/链接/路径不安全候选跳过，不误判）；命中→`setUploadTaskDuplicate` 提交后删除自有临时/最终文件；仅缺失行匹配时继续入库为新 track。
- **abort**：仅 receiving（校验路径→删除自有 `.part`→`abortUploadTask`）；已 aborted 幂等；其他终态 409；过期 410；路径非法不改文件、仅记录/返回 409；不存在 404。
- **status**：返回状态/offset/size/sha/fileName/finalName?/trackId?/duplicate?/error?/expiresAt/recovered；receiving 过期时先清理再 410；不因根/目录消失而失败（但 complete 会 409）。
- **恢复/清理**：`recoverAndCleanup` = 过期/终态行清理 → 逐 receiving/merging 收敛 → 终态残留自有文件与孤儿清理；`cleanup` 只做后两步中的过期+文件清理，不收敛 merging。receiving 长截断/短回退/缺失归 0（保留 expires）；invalid 路径/根缺失/reparse 不改文件、记录错误跳过；merging 全分支见 §4；终态不重新入库；孤儿严格限于已知 incoming 目录中小写 UUIDv4 + `.part` 或 UUIDv4 + 允许扩展名、且无活跃任务、mtime>24h，不递归/不跟链接/不删其他文件。
- **锁**：`_KeyedMutex` 按 taskId / (rootId+relDir) / recovery；统一 task→dir 顺序；init 不持锁；store 自身写队列独立且不反向等待；无死锁（测试并发同任务/同内容/同名）。
- **文件名净化**：NFC→basename（拒空/./..）→Windows 非法/控制字符→_→去尾点/空格→保留设备名前缀 _（含扩展名/多点形式）→扩展名小写白名单 mp3/flac/wav/ape/opus（.ogg 415）→展示名≤120→最终路径≤259；不截断。
- **store 补充**：`repairUploadTaskOffset`（仅 receiving、只降不升、保留/刷新 expires、不改 A 语义）；`updateUploadTaskMergingTarget`（仅 merging、同 setUploadTaskMerging 校验、清 error、expires now+7d）。

## 3. 契约变更（精确）

- **pm_contract**：`ApiMetadata.apiVersion` 由 `s0-06` 改为 **`s2-05`**（包版本/serviceVersion 仍 `0.0.1-s0.6`）；`ServerCapabilities` 新增 `upload`、`tagEdit`（默认 false；toJson 始终包含；fromJson 旧 JSON 缺键→false，非 bool→FormatException）；原有 4 个 bool 保持必填。`ApiPaths` 新增 `uploadInit/uploadPrefix` 及 `uploadChunk(taskId,{offset})/uploadStatus/uploadComplete/uploadAbort` 与五个 template 常量；S0 常量不变。`ApiErrorCodes` 新增 15 个上传/长度/空间码（见 README 表）。`UploadLimits`（chunk 4 MiB、max 2 GiB、init 16 KiB、name 120、TTL 24h、terminal 7d、suffix 99、margin 64 MiB、final path 259、incoming 名、扩展名集合、requestId/sha/taskId 正则）与 `UploadInitRequest`（形状/类型校验、未知键忽略）。
- **PcCoreServer**：`PcCoreServer({config, logSink, now, UploadService? uploadService, UploadRemoteAddressResolver? uploadRemoteAddressResolver})`；`start()` 启动前跑注入服务 `recoverAndCleanup()`；未注入时上传路由不注册（404 NOT_FOUND），`capabilities.upload=false`；注入时 true。
- **五个路由与线形状**：
  - `POST /api/upload/init`（JSON ≤16 KiB：`{requestId,fileName,size,sha256}`）→ 201 `{status:"upload",taskId,state:"receiving",chunkSize:4194304,offsetBytes:0,sizeBytes,sha256,fileName,expiresAt}`；requestId 重放 200 同 10 字段（当前 state/offset）；已知内容 200 `{status:"duplicate",trackId}`。
  - `PUT /api/upload/<taskId>/chunk?offset=N`（原始字节，必须 Content-Length，1..4194304，offset==当前 offsetBytes）→ 200 `{taskId,offsetBytes,state}`；416 附响应头 `Upload-Offset`、`Upload-Expires`。
  - `GET /api/upload/<taskId>/status` → 200 `{status,taskId,state,offsetBytes,sizeBytes,sha256,fileName,finalName?,trackId?,duplicate?,error?{code,message},expiresAt,recovered}`（`duplicate` 为 duplicate_of_track_id 字符串；`recovered` 为 bool；`expiresAt` 无毫秒 UTC）。
  - `POST /api/upload/<taskId>/complete`（空 body 或 `{}`）→ 200 `{status:"completed",taskId,trackId,fileName,finalName}` 或 `{status:"duplicate",taskId,trackId}`；completed/duplicate 幂等。
  - `POST /api/upload/<taskId>/abort` → 200 `{taskId,state:"aborted"}`；已 aborted 幂等。
- **鉴权/远端/限制**：五路由先 Bearer（401 UNAUTHORIZED + `WWW-Authenticate: Bearer`，不泄露任务）；仅 loopback/私网/链路本地 IPv4 与 IPv6（::1、fc00::/7、fe80::/10、IPv4-mapped）允许，否则 403 UPLOAD_FORBIDDEN_REMOTE；默认取 shelf_io `connection_info.remoteAddress`，context 无地址时仅 loopback bind host 兜底允许，可注入 `UploadRemoteAddressResolver`；init JSON ≤16 KiB；chunk 缺 Content-Length→411、0 或>4 MiB→413（有界丢弃 body）；complete 非空且非 JSON 对象→400；错误方法 405 + Allow；未知异常 500 INTERNAL_ERROR 通用文案。
- **错误码→HTTP**（服务层异常映射；HTTP 层用同一状态码）：400 INVALID_REQUEST / UPLOAD_INVALID_FILE_NAME；401 UNAUTHORIZED；403 UPLOAD_FORBIDDEN_REMOTE；404 UPLOAD_NOT_FOUND；409 UPLOAD_REQUEST_CONFLICT / UPLOAD_STATE_CONFLICT / UPLOAD_DIR_UNAVAILABLE / UPLOAD_INCOMPLETE；410 UPLOAD_EXPIRED；411 LENGTH_REQUIRED；413 PAYLOAD_TOO_LARGE；415 UPLOAD_UNSUPPORTED_MEDIA；416 UPLOAD_OFFSET_MISMATCH（+头）；422 UPLOAD_CHECKSUM_MISMATCH；500 UPLOAD_IO_ERROR / INTERNAL_ERROR；507 UPLOAD_INSUFFICIENT_SPACE。`UPLOAD_REQUEST_IN_PROGRESS` 仅在契约中，未发出（用串行锁等待）。
- **日志**：仅 method + 模板 + status + ms；模板 `/api/upload/init`、`/api/upload/<taskId>/chunk|status|complete|abort`；HTTP 测试断言日志不含真实 taskId/文件名/token/offset 查询值/临时路径。

## 4. 故障与恢复用例结果（全部有测试）

- 写后 DB 失败（`beforeChunkOffsetUpdate` 抛）：append 返回 500，offset 不变、文件超前；recoverAndCleanup 截断文件到 DB offset；随后续传成功。
- 临时文件短于 DB offset：chunk 先 repair 回退并抛 416（`Upload-Offset` 新值，`Upload-Expires`）；续传成功。恢复：offset=min(DB,file) 且 expires 保持原值；缺失→offset 0；过期→expired+part 删除+可重试；根不可用/reparse→跳过不改文件，修复后可恢复。
- 改名结果：moved→入库；alreadyExists（外部抢占）→更新 merging 目标重试至 `song (1).mp3`；denied→merging+error、恢复/重试成功；crossVolume→failed+清理来源；99 后缀耗尽→failed+清理来源+无 track；改名后入库失败（`beforeIngest` 抛）→merging+最终文件保留、无 track，重试/恢复入库成功；最终文件外部占用下不覆盖/不删除。
- 内容：SHA 不符/大小不符/临时缺失→failed(UPLOAD_CHECKSUM_MISMATCH)+自有文件清理+422；inspect 结构化拒绝→（兼容路径）检查文件复检拒绝→failed(UPLOAD_UNSUPPORTED_MEDIA)+删除自有检查文件+415、无最终文件/无 track；metadata 失败→failed+删文件+415；inspect 抛 IO→保持 receiving/merging+error、可重试。
- 去重：已知内容 init 200 duplicate 不建任务；两个任务同内容（含并发 complete）→一个 completed 一个 duplicate、仅一个最终文件/一个 track；惰性候选（匹配→回填+duplicate；不同内容→回填+completed；候选缺失/不可读→忽略并 completed；仅缺失行→新 track）。
- merging 恢复：目标缺失+temp→改名入库；目标匹配+无源→ingest/completed（已有 track 行→复用 track id；已有其他内容→删自有最终文件+duplicate）；目标不匹配+temp 有效→重选后缀、外部文件保留；目标不匹配+无源→failed 保留外部；两者都缺→failed；目标匹配但外部+temp 仍在→保留外部并取后缀；崩溃已改名为检查文件 `<taskId>.<ext>` →恢复入库；检查文件探测拒绝→failed、删除自检文件、无最终/无 track；merging 9 天后仍不自动过期/删除。
- 清理：终态任务残留 `.part`/自检文件删除、最终文件不动；7 天后终态行删除（aborted/failed 等）；过期 receiving 先 expired 再删 part、7 天后行删除；孤儿 UUID `.part`/`<uuid>.<ext>` mtime>24h 且无活跃任务→删除，活跃任务/新文件/非 UUID/大写 UUID/其他扩展名/目录保留；reparse incoming→跳过并报告 issue；重复 recover/cleanup 不改文件/行，计数为处理数。
- HTTP：五端点 401（含错误 shape/token）、403 远端、201/200/200 duplicate 形状、PUT/GET/POST 正常与错误路径、416 头、411、413（含 4 MiB+1 实际 body、init 17KB body、size>2GiB）、415、422、409、410、507、405 Allow、complete 幂等、abort 幂等、status 字段、日志脱敏、`/api/info` 注入/未注入 capabilities 与 404、start() 启动恢复（预置 merging→completed、recovered=true）。
- 并发：同任务并发 chunk 仅一个成功另一个 416；不同任务并发成功；同内容并发 complete 一个 completed 一个 duplicate（目录锁+去重+入库）；同名并发 complete 得 `same.mp3` 与 `same (1).mp3` 且无覆盖。

## 5. 关键设计偏离与安全说明（lead 同意）

1. **`.part` 内容探测兼容**（前文 §2/README 偏离 2）：Rust `inspect_upload(path)` 先按扩展名；FRB `AudioUploadInspection` 无 reason；temp 是 `.part` → 一律 UNSUPPORTED_EXTENSION。服务先按设计在 temp 上探测；结构化未接受且 size/SHA 已核对通过时，持久化 merging、在目标目录锁下将 temp 改名为临时区内的 `<taskId>.<finalExt>`，对带正确扩展名的路径复检；通过才去重/改名/入库；拒绝→failed+删除该自有文件+415；此时最终路径从未被创建。若平台探测接受 temp，则走原设计顺序（测试覆盖两条路径）。
   - 条件 ①：只有 size+流式 SHA 已通过且 temp 探测为**结构化**未接受（非异常/IO）才继续 merging；异常/IO 保留可重试。
   - 条件 ②：整个 complete 在目标目录锁内串行；最终文件在复检通过前不可见（自检文件位于扫描排除的 `.personal-music-incoming`）；与 LibraryStore 写队列未做事务级互斥，残留风险（最终可见到 ingest 的短暂窗口）在 README/本证据明确；不宣称与手动扫描强互斥。
   - 条件 ③：检查文件复检拒绝→failed+删除刚改名的自有文件（不删未知/外部文件）。
   - 条件 ④：崩溃在“已改名为自检文件、未复检”→recover 识别并复检；拒绝→failed+清理、不 ingest；测试覆盖（`upload_recovery_test.dart` 两项）。
   - 条件 ⑤：`AudioUploadInspection` 不暴露 reason 是临时兼容原因；后续若 Rust 增加期望扩展名/忽略扩展名或 FRB 支持 `.part` 内容探测，应收紧/移除 fallback。
2. **目标匹配但源仍存在**：判为外部占用，重选后缀（不删除外部文件）；只有目标匹配且我们的源不存在才视为改名完成并直接 completed/duplicate/ingest（比设计表更保守）。
3. **状态码**：expired 在四端点统一 410（设计错误表 410 优先；lead 任务文字曾写 complete expired→409，本实现按全局错误表取 410 并记录）；failed/aborted complete→409；failed state 再 complete 不再 422。
4. **metadata 失败**：按“内容不支持/损坏”处理为 failed+删自有文件+415；不循环重试。inspect 抛异常则保留任务重试（500）。
5. **最终路径长度 259** 与自检文件名 `<uuid>.<ext>` 为本实现新增冻结（`UploadLimits` 同步）；`cleanup` 的孤儿识别包含该命名。
6. **锁**：仅进程内互斥；多进程/真实扫描与最终 ingest 的强事务互斥未做（见限制）。
7. **README 事故与修复**：执行中曾因工具读取 137KB README 内容截断后整文件写回导致原 931 行被截断；已立即 `git checkout -- services/pc_core/README.md` 恢复基线并重新应用顶部 7 处修订 + 追加 PC9-C 章（最终 diff 137 insertions / 7 deletions，原有章节与 PC9-A/WB 内容保留）。未影响代码/测试。

## 6. 测试计数/耗时/命令

- `cd services/pc_core; dart format lib test` → 0 changed；`dart analyze` → No issues found!；`dart test -r compact` → **00:07 +359: All tests passed!**（既有 275 全过；新增 `13+30+22+2+17 = 84`；命令总耗时约 9.7s 含启动）。
- `cd packages/pm_contract; dart format lib test` → 0 changed；`dart analyze` → No issues found!；`dart test -r compact` → **+18: All tests passed!**（原 14 + 更新/新增 4 组）。
- 测试环境：Windows x64、Dart 3.14.4（`scripts/env.ps1` 加载；PUB_CACHE=D:\toolchains\cache\pub）；未改真实 TEMP；测试夹具默认 `services/pc_core/.dart_tool/pm_test_tmp` 并 teardown 删除。

## 7. 未验证与限制

- 未接真实 PC9-B FRB 适配器/真实 Rust 上传完整链路（测试平台仿制 `.part` 扩展名拒绝与真实文件操作）；未真实强杀进程/断电；未测真实 2 GiB 文件、慢客户端、多 GB 压测、真实 LAN/手机/防火墙/TLS；未测真实磁盘满（用 `freeBytesValue` 注入 507）、只读 ACL/共享冲突（用异常/move 结果注入）、junction 真实 probe（用 `isReparsePointOverride` 模拟）；未多进程并发访问同一 SQLite；未在真实曲库上验证（严格未触碰）。
- 并发扫描与 ingest 无事务级互斥（同设计原顺序）；`recoverAndCleanup` 仅 start/显式调用触发，无常驻定时器；`cleanup` 无法发现完全失去任务/设置/根引用的未知子目录遗留；`init` 在显式设置 root 缺失时会先于 requestId 重放返回 409（按 lead 指定顺序）；`UPLOAD_REQUEST_IN_PROGRESS` 未发出。
- `apps/pc` 未接入/未启动 HTTP（S3-02），未验证 `FrbUploadPlatform` 注入 `PcCoreServer`；`trackCount` 仍为探针媒体快照；未做 PC9-D UI 联调；未改 release 版本/SBOM/合规材料（package/serviceVersion 仍 0.0.1-s0.6，apiVersion s2-05）。
- `docs/release` 的 SBOM/第三方声明仍记 s0.6 包版本（包版本未变，故无需更新，但 apiVersion 变化未反映到发布材料；由 S3/发布任务处理）。

## 8. 交接/后续

- **PC9-D**：读 `listUploadTasks` / store 设置；merging 重试可调注入的 `UploadService.complete(taskId)` 或 `recoverAndCleanup()`；列表打开时可调 `cleanup()`；显示 `capabilities.upload`；错误码按 README 表。
- **FRB/PC9-B**：`inspectUpload` 的 `.part` 扩展名语义是临时 fallback 根因；若未来加扩展名 override/内容探测，请同步收紧 pc_core 兼容分支；`FileIdentity` 必须 16/32 小写 hex 或 null。
- **S3-02**：注入 `UploadService(store, FrbUploadPlatform, AudioMetadataReader, UploadWriteProbe)`；`start()` 自动恢复；同一 server/端口；默认远端策略用 shelf_io connection_info；token 仍仅内存，任务/临时文件不随 token 失效；恢复应在允许扫描/HTTP 前完成。
- **WB**：共享 `content_sha256`/身份/版本列；上传懒查重回填与写回更新需一致；`cleanup` 不删 tracks/媒体文件。
