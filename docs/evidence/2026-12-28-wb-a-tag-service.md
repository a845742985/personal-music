# WB-A 标签写回服务（Dart / pc_core）证据

- 日期：2026-12-28
- 任务：WB-A（共享任务 task-26）——设计 §5 标签写回服务与封面暂存
- 模块：`services/pc_core`（新增 `lib/src/tags/`、`test/tags/`；store 仅加 `runExclusive`；导出增加 4 个文件）
- 结论：**Dart/pc_core 侧 WB-A 完成并通过本机测试**。新增 106 项测试，整套 `pc_core` **465 tests 全绿**（既有 359 项全部保留），`dart analyze` 0 issue，`dart format --set-exit-if-changed` 0 changed。**未接 FRB/真实 lofty、未做真实进程强杀、未做真实第二物理卷**，因此不代表真实曲库标签写回端到端验收通过；需 WB-B/FRB/WB-C 集成与实机验证。

## 交付文件

- `services/pc_core/lib/src/tags/tag_write_models.dart`：白名单/三态字段规范化、校验、DTO、异常与稳定错误码、指纹、字段 JSON。
- `services/pc_core/lib/src/tags/tag_write_platform.dart`：`TagWritePlatform` 抽象（capabilities/writeTemp/readWrittenCover/sha256File/fileIdentity/freeBytes/probeDirectory/replaceTarget/rollback）与 `TagWritePlatformException`。
- `services/pc_core/lib/src/tags/tag_write_storage.dart`：`TagWriteStoreSession`（tag_write_jobs/cover_stage/tracks 直接读写、原子认领、条件提交 finalizing、终态清理、封面缓存物化）。
- `services/pc_core/lib/src/tags/tag_write_service.dart`：`TagWriteService`（apply / editSnapshot / stageCover / recover / cleanupCoverStages / cleanupTerminalJobs）。
- `services/pc_core/lib/src/library/library_store.dart`：新增 `runExclusive<T>(Future<T> Function(TagWriteStoreSession))`；保留 PC9-C 的 `repairUploadTaskOffset`/`updateUploadTaskMergingTarget` 等原有方法。
- `services/pc_core/lib/pc_core.dart`：导出 tags 4 个文件。
- `services/pc_core/test/tags/tag_write_test_utils.dart` + `tag_write_models_test.dart`(10)、`tag_write_service_test.dart`(28)、`tag_write_failure_test.dart`(24)、`tag_write_recovery_test.dart`(32)、`tag_write_cover_test.dart`(12)。
- `services/pc_core/README.md`：WB-A 章（API/流程/恢复/错误码/FRB 与 WB-C/D 交接/限制）。
- 本证据文档。

未修改 `apps/pc`、`native/rust_core`、`upload_service.dart`/`server.dart`/`pm_contract`、`app_database.dart(.g.dart)`、设计/计划/根 README；未触碰真实曲库。

## 验证命令与结果（本机 Windows，Dart 3.14.4，SQLite 3.55.0）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location services\pc_core; dart format --output=none --set-exit-if-changed lib test; dart analyze; dart test -r compact"
```

结果（最终一次运行）：

- format：`Formatted 71 files (0 changed)`。
- analyze：`No issues found!`（0 error / 0 warning / 0 info）。
- test：`00:09 +465: All tests passed!`；新增 tags 106 项无 skip；既有 359 项（含上传、schema、v6→v7 迁移、封面/最近、查询/歌单/收藏）全部保留通过。
- 仅跑 WB-A：`dart test test\tags -r compact` → 106 项通过（约 3 秒）。

测试临时目录：`createLibraryFixture` → `createSafeTestTempDirectory`（`PM_TEST_TMP` 或 `<package>/.dart_tool/pm_test_tmp`），不依赖系统 `TEMP`；真实临时文件/DB（内存 DB + 少数文件型 DB 注入 SQLite 故障），假平台不访问真实用户目录。

## 需求覆盖对照

| 需求/设计条目 | 实现与测试证据 |
| --- | --- |
| 字段白名单/三态/长度/控制字符/规范数字；title 清空回退文件名 | `tag_write_models_test` 10 项；`tag_write_service_test` 正常文本/清空/title 回退/sort/search；fingerprint 规范化 |
| TagWritePlatform + 能力视图 + 写 temp/回读/身份/SHA/空间/探针/Replace/Rollback | `tag_write_platform.dart`；假平台真实文件复制/替换；能力/错误码测试在 service/failure/cover 三组 |
| apply 正常链路、DB version+1、content_sha/身份/size/mtime、sort/search | `tag_write_service_test` 文本/混合/封面/清空/扫描排队；`contentSha256==target sha` 断言；`rescanRoot unchanged` |
| requestId 幂等（completed 不 +1 / failed 同错 / 不同指纹 409） | completed 重放含 stage 已删；failed 重放 writeTemp 错误；不同 fields/baseVersion 冲突 |
| 412 无副作用 + 最新快照（含能力） | 带 stage 的 412 测试：stage 未认领、文件未写、无 job；快照 version/fields/capabilities |
| 同曲目并发 | 同 baseVersion 并发：一成功一 `StaleVersionException`(412)；同 requestId 并发：一次写 + 一次 `replayed`；互不交错 |
| 只读/编码可疑/cover 只读/字段不可写 → 409 | capability 门禁：writable=false、encoding suspected 异常、fields 子集、coverWritable=false；无 job/无 temp |
| 外部改文件/文件缺失/身份不符 → 409 | 无身份 size/mtime 改 → 409；有身份 rotate identity → 409；identity 不可得 + DB 有身份 → 409；target 缺失 → 409 |
| 临时/备份已存在、磁盘空间、跨卷、同卷前置 | 固定 jobId 预置 temp/backup → `ALREADY_EXISTS`/`BACKUP_EXISTS`；空间 64MiB 边界失败/刚好通过；不同卷序列号 → `CROSS_VOLUME`（均无 job） |
| writeTemp/回读各失败路径不触碰原文件/DB；清 temp/释放 stage；失败重放同错 | failure 组：ACCESS_DENIED/DISK_FULL/COPY_FAILED/TAG_WRITE_FAILED/READBACK_MISMATCH/FS_ERROR/未知码、验证/能力码、写后失败、通用异常、结果错配 5 种、封面回读错、独立 sha 错、原文件 sha 预检错；预替换失败 stage 释放后可复用 |
| ReplaceFileW 返回码不可信，按目标哈希/身份分类 | 失败码 5/32/17/1175/1176/1177/183/0 均以目标状态定结果；成功返回但未替换仍 failed；抛异常但 target 已写仍前滚；target 未知/缺失+有效 backup 回滚；无有效 backup ambiguous；回滚失败保持 rolling_back |
| 前滚/回滚身份校验 P3-1 | final 身份不匹配 → finalizing ambiguous 不清理；恢复身份后 complete；回滚时原始身份不符在完成前 ambiguous；原身份/最终身份在各分支比对 |
| 备份只在证明原始时删除；未知/篡改全部保留 | replacing/rolling_back/finalizing 篡改 backup；target 未知 + tampered backup；completed 行 tampered backup；全部断言文件字节保留 |
| 恢复崩溃点/状态机与反复 recover 幂等 | recovery 组覆盖 preparing/replacing/rolling_back/finalizing/终态；重复 recover 后 state/updated_at 稳定；rolling_back 先持久化再移动；target 已恢复(original)+backup 缺失/残留 temp 均收敛 rolled_back |
| 恢复不信任 journal 路径（P2-3） | 绝对路径/../反斜杠/空路径、非法 temp/backup 基名、缺失 root、root/parent reparse、canonical 逃逸、缺 root 行：均 ambiguous 且诱饵文件/目标未被移动/删除 |
| 坏 journal（未知 state/坏 JSON/坏字段/坏名称/坏 hash/targetVersion/requestId） | malformed 组 8 种；终态坏行跳过文件操作；非终态只写 `RECOVERY_AMBIGUOUS`；第二次 recover 不重写 |
| DB 失败/版本竞争 | SQLite `BEFORE UPDATE ON tracks` 触发器使提交失败 → replacing ambiguous、DB 未变、backup 保留；修复后 recover 完成；第二连接改版本 → 不覆盖/保留 backup，恢复版本后 recover 完成 |
| 封面暂存规范化/限制 | JPEG/PNG/WebP 接受；Content-Type 参数；EXIF/方向(JPEG 自动转正+bake)/去元数据；最长边 4096 不放大；类型/空/原始>10MiB/坏图/输出>5MiB（2048 噪声 JPEG）均不落盘；2h 边界 410、1h59m 成功 |
| 封面 stage 认领/冲突/清理/路径安全 | 已被其他 job 认领 → 409 `COVER_STAGE_IN_USE`；缺行/缺文件 410、篡改/错路径 422；过期/终态/孤儿/旧 tmp 清理；非 UUID/目录外/畸形 relPath 行与诱饵不动 |
| 封面缓存 | 仅封面 set→version+1、新缓存+旧图 prune；混合一次版本+1；keep 不变；remove 清空+prune；共享旧封面因第二 track 引用而被保留；set 恢复时从 stage 重新物化、缺 stage 且无缓存 → ambiguous 不提交 |
| 扫描互斥/重扫 unchanged/无新 track/SHA | 扫描在 writeback 持锁时排队，结束后 added=0/updated=0/unchanged=1、track 数/id 不变；DB content_sha256=写入文件 sha |
| 无关状态不变 | track_id、收藏、歌单、手动顺序及 order revision、最近播放、PlaybackState 队列/位置/模式/音量、无新依赖；apply 不动 manual_rank/order_revision |
| 终态 7 天清理 | `cleanupTerminalJobs` 删除 8 天前 completed，保留 1 天前 failed 和 8 天前非终态；recover 不再重复+1 版本；终态清理只删 own temp/证明 backup/stage |
| 测试与文档 | 上述 106 项 + README WB-A 章 + 本证据；format/analyze/test 结果见上 |

## S2-03 QA P2 / P3-1 对应

- **P2-1 跨卷**：服务在创建 job 前用 parent 与 target 的卷序列号比较，不同卷直接 `CROSS_VOLUME`（failure 组有显式失败用例，不 skip）。限制：本机未接真实第二物理卷，测试用假平台卷 ID 模拟；真实 ReplaceFileW 跨卷/1175–1177 行为与 CI 第二卷门禁仍需 WB-C/集成环境完成，本证据不将其声称为真实跨卷已验。
- **P2-2 恢复崩溃/rolling_back**：新增 `rolling_back` 先持久化后移动；target 已被换回但状态未更新、backup 缺失/残留 temp、回滚移动返回 false/抛异常、备份被删/被篡改、第二次 recover 等均测试；rolled_back 不会被降级为 failed（回滚失败保持 rolling_back 重试）。限制：使用种子/故障注入构造检查点，不是实际 `TerminateProcess` 强杀；真实每个转换点强杀测试建议 WB-C/集成补充。
- **P2-3 journal 路径**：job 不存绝对路径，恢复重新推导 canonical root/parent；要求 temp/backup 严格派生基名、同目录、非重解析、canonical 在根内；所有攻击用例均无移动/删除。限制：fake probe 模拟 reparse/canonical；真实 junction/symlink 由平台 probe 负责，测试未在真实重解析目录上跑（避免 ACL/权限依赖）。
- **P3-1 身份**：前滚 completed 前用 job `final_*` 与实时 `FILE_ID_INFO` 比对；恢复过程中 target 身份改变但内容 hash 不变仍保持 finalizing + ambiguous（新增测试）；恢复身份后 complete；回滚校验 `original_*`；无身份系统退化为哈希。限制：按设计 §5.3 第 4 步，有 DB 身份时预检只比 `FILE_ID_INFO`，外部原地改写保留 FileID 的情况不在该步拦截（见下文限制）。

## 实现期间发现并修正的问题

1. writeTemp 成功后独立流式 SHA 校验若抛平台异常，原来会绕过 fail 清理路径；已改为捕获为验证失败，统一删 temp/释放 stage/置 failed。
2. 恢复 preparing 且 target==written 时，仅前滚但 job 仍 preparing，导致 commitFinalizing 条件（state=replacing）0 行；已补“先写 replacing 检查点再前滚”，并在前滚前要求 journal 持有 `written_sha256`。
3. completed/rolled_back 的 stage 清理失败曾用宽松模式仍置 completed；已改为 strict（失败保持 finalizing + ambiguous），满足“全部验证/清理后才 completed”。
4. 测试中假 DB 的 FK/唯一索引要求：tag_write_jobs.track_id 必须引用真实 tracks、每 track 同时最多一个非终态 job；测试用真实额外扫描 track 构造多 job 场景，未放宽生产约束。
5. constructor 空 coverStageDir 校验曾在规范化后判断而失效；改为先校验原始参数再规范化。

## 未验证 / 限制（诚实声明）

- **没有实现/接入真实 FRB 平台**：本任务交付服务接口和测试假平台；真实 `tagCapabilities/tagWriteTemp/readCover/tagReplace/tagRollback`、fs_ops 流式 SHA/身份、各格式写返回读、GBK 门禁均未在真实音频上运行。`apps/pc` 无标签编辑 UI/HTTP 路由。
- **没有真实 OS 强杀**：见 P2-2 限制；恢复幂等结论基于检查点种子与注入故障（写后 hook、sha 调用失败、SQLite 触发器、第二连接改版本/身份、rollback false）。
- **没有真实第二卷/真实 SMB/非 NTFS**：`CROSS_VOLUME` 为平台层失败用例，身份可为 null 的降级分支由假平台覆盖，但真实 `FILE_ID_INFO` 不可得环境未验。
- **身份语义边界**：DB 有身份时预检依赖 `FILE_ID_INFO`（设计 §5.3）；外部程序原地写入保留 FileID 时可能不被第 4 步拦截（替换前复核只比本次 preflight 记录，不等同 DB 旧 hash）。该类变更应由扫描先更新 DB/version 后再写回；本任务未额外加“每次写回再比 DB content_sha”以避免偏离设计与额外 I/O。
- **重解析根 fail-closed**：root 或 parent 的 `isReparsePoint=true` 即使 canonical 等于预期也拒绝；使用 junction 根的用户写回会失败/ambiguous，未提供放行开关。
- **title 前后空白**：服务精确存请求值；扫描 `_resolveTitle` 会 trim title，若 title 带首尾空白，下一次真实扫描可能 +1 版本。HTTP/UI 应提交前 trim。
- **资源/性能**：`package:image` 完整解码后再缩放，未限制解压后像素总量/内存/超时；10MiB 高压缩恶意图片风险未评估；写回全局串行 + 多次流式 hash，未在大文件/3000 首库上测量；每 apply/recover 末尾 await best-effort prune。
- **测试未覆盖的极端**：磁盘写中途真实满盘（仅 freeBytes 前置模拟）、真实共享冲突/ACL 拒绝、真实 `ReplaceFileW` 半完成语义（以假平台 action/结果组合模拟）、跨轨道并发性能、stage 持久化到非本地文件系统。
- **在既有测试上的保留**：仅新增 tags 文件、`runExclusive` 与导出；未改 schema 与既有 store 方法；既有 359 项全绿。

## 交接

- WB-C：按 README WB-A 章的“平台适配/WB-C 接入点”注入服务、启动 recover、实现 stage/PATCH/GET HTTP 与错误映射；真实平台 adapter 由 FRB 任务提供。`recover` 应在打开 store 后、启动扫描前调用（幂等）。
- WB-D：用 `editSnapshot`/`apply` 的字段/能力/异常；封面先 stage 再 set；412 用 `current` 更新；409 `NOT_WRITABLE` 按 `reason` 展示；失败保留草稿。
- 任何标签写回必须走 `TagWriteService`，不要绕过版本/锁直接写 tracks/content 列；外部改文件先扫描。
