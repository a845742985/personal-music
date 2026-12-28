# 2026-12-28 PC12 真实 OS 进程强杀恢复（标签写回检查点 A/B + 上传改名/分段）证据

- 日期／时区：2026-12-28（Asia/Hong_Kong）
- 环境：Windows 11（host `JIU`，用户 `84574`，非管理员、Low/普通完整性）；Flutter 3.50.4 stable／Dart 3.14.4；FRB 2.13.0；工作目录 `E:\AI内容\GitHub项目\personal-music`，Flutter 在 subst `P:\apps\pc` 运行以避开中文路径。
- 基线：任务开始时 HEAD `f71f383`（0.5.0+5 候选发布记录）。工作树同时含其他并行任务的未提交改动（`README.md`、`packages/pm_client/**`、`docs/release/**`、`scripts/generate-release-compliance.py`、`scripts/package-windows.ps1`、`services/pc_core/test/library_http_test.dart`、`services/pc_core/tool/seed_smoke_library.dart`、`docs/evidence/2026-12-28-pc12-compliance.md` 等），**均非本任务改动**。本任务未执行 `git commit`／`git push`。
- 结论：**6 个场景全部通过（共 543 条断言）**，每个强杀场景都是真实 OS 进程终止（`Process.killPid(Process.pid, ProcessSignal.sigterm)` → Windows `TerminateProcess`），恢复在**全新进程**中用生产恢复路径完成；`lock` 场景用真实外部进程独占句柄与 `attrib +R` 验证结构化失败。**未发现需要修改生产恢复逻辑的缺陷**；生产代码仅新增测试专用 `TagWriteServiceHooks`（未设置时行为不变）。

## 1. 交付文件（本任务改动）

| 文件 | 变化 | 说明 |
| --- | --- | --- |
| `services/pc_core/lib/src/tags/tag_write_models.dart` | M | 新增 `TagWriteServiceHooks`、`TagWriteHookContext`、`TagWriteCheckpoints`（检查点名 `beforeCommit`／`afterCommit`）。 |
| `services/pc_core/lib/src/tags/tag_write_service.dart` | M | 构造参数新增可选 `hooks`（默认空实例）；`_forwardRollLocked` 新增 `emitHooks`，仅在 apply 路径（`emitHooks: true`）于 `commitFinalizing` 前调用 `beforeCommit`、在提交成功且取到 `committedJob` 后调用 `afterCommit`；`recover()`／收敛／重放路径默认不触发。 |
| `services/pc_core/test/tags/tag_write_hooks_test.dart` | 新增 | 2 项单测：两检查点顺序与上下文（含第二连接读 SQLite 原始值：A 版本 1／job `replacing`／备份仍在；B 版本 2／job `finalizing`／备份仍在）；`recover()` 与 completed 重放不触发、后续新 apply 触发一次。 |
| `services/pc_core/test/tags/tag_write_test_utils.dart` | M | 仅测试夹具：`TagWriteTestEnv.create` 增加可选 `hooks` 并透传。 |
| `apps/pc/integration_test/kill_recovery_drill_test.dart` | 新增 | 门控集成测试（`PM_KILL_DRILL=1` 才执行；未设置时唯一用例 skip，不调用 `RustLib.init()`、不写任何文件）。 |
| `apps/pc/integration_test/support/kill_recovery_drill_support.dart` | 新增 | drill 夹具/场景实现：真实 `LibraryStore`（SQLite 文件）+ 真实夹具复制 + 真实 `FrbTagWritePlatform`/`FrbUploadPlatform` + 真实 `TagWriteService`/`UploadService` + 真实 FRB metadata reader；真实目录/文件；原始 SQLite/文件 SHA/身份快照与断言。 |
| `scripts/pc-kill-recovery-drill.ps1` | 新增 | 编排脚本：加载 `scripts/env.ps1`，逐场景启动 child → 校验 ready/退出码/落盘哈希 → 启动 recover 进程 → 校验 `result.json` 与 `ok`，产出 `D:\toolchains\cache\logs\pc12-kill-*.log` 与 summary JSON；失败退出非 0，成功清理工作根。 |
| `apps/pc/README.md`、`services/pc_core/README.md` | M（小） | 补 drill 运行方式与 `TagWriteServiceHooks` 语义／限制。 |
| `docs/evidence/2026-12-28-pc12-kill-recovery.md` | 新增 | 本证据。 |

未修改：`services/pc_core/lib/src/upload/**`、`LibraryStore`、schema/drift、`native/rust_core/**`、`apps/pc/lib/**`、`apps/pc/rust/**`、`packages/pm_client/**`、`fixtures/audio/**`、`docs/release/**`、`docs/开发记录/**`、根 README、`PC优先开发计划.md`。

## 2. 命令与实际结果

所有命令先 `. .\scripts\env.ps1`（PowerShell 5.1 用 `powershell -NoProfile -ExecutionPolicy Bypass`）。本任务最终验证日志在 `D:\toolchains\cache\logs\`（见 §5）。

| 检查 | 命令（工作目录） | 结果 | 日志 |
| --- | --- | --- | --- |
| 格式／静态 | `dart format --output=none --set-exit-if-changed lib test`；`dart analyze`（`services/pc_core`） | format exit 0；analyze **No issues found!** | `pc12-check-20261228-final-pc-core.log` |
| pc_core 全量单测 | `dart test -r compact`（`services/pc_core`） | **535 passed**（含本次新增 2 项 hook 单测；工作树另含并行任务新增的 `library_http_test` 1 项） | 同上 |
| apps/pc 静态 | `flutter analyze --no-pub`（`P:\apps\pc`） | **No issues found!**，exit 0 | `pc12-check-20261228-final-analyze.log` |
| apps/pc 单元 | `flutter test --no-pub` | **91 passed**，exit 0 | `pc12-check-20261228-final-unit.log` |
| 门控 skip | 不设置 `PM_KILL_DRILL`：`flutter test integration_test\kill_recovery_drill_test.dart -d windows --no-pub` | `00:00 +0 ~1: All tests skipped.`，exit 0（0 passed、1 skipped，未执行任何 drill 代码） | `pc12-check-20261228-final-skip-kill-drill.log` |
| 既有上传 FRB 回归 | `flutter test integration_test\upload_platform_frb_test.dart -d windows --no-pub` | **6 passed** | `pc12-check-20261228-final-upload-platform-frb.log` |
| 既有写回 FRB 回归 | `flutter test integration_test\tag_write_platform_frb_test.dart -d windows --no-pub` | **7 passed** | `pc12-check-20261228-final-tag-write-platform-frb.log` |
| 既有 WB-C 跨层回归 | `flutter test integration_test\wb_c_crosslayer_test.dart -d windows --no-pub` | **14 passed** | `pc12-check-20261228-final-wb-c-crosslayer.log` |
| 既有 WB-C 故障恢复回归 | `flutter test integration_test\wb_c_fault_recovery_test.dart -d windows --no-pub` | **12 passed** | `pc12-check-20261228-final-wb-c-fault-recovery.log` |
| **真实强杀 drill 全量** | `powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-kill-recovery-drill.ps1`（仓库根，脚本内部切到 `P:\apps\pc`） | **PASS，exit 0**；6 场景 543 断言全过（见 §3） | `pc12-kill-20261228-202017.log`、`pc12-kill-20261228-202017-summary.json` 及同前缀 32 个分场景日志/JSON |

- `flutter test integration_test` **全量目录未重跑**：工作树有并行任务在跑 GUI/集成测试，本任务只定向跑上面的新文件与既有相关文件。门控未设置时新文件只新增 **1 个 skipped** 用例，**不新增 passed、不产生失败**；全量目录的 passed 计数应保持不变、skipped 计数 +1（由 lead 最终全量复跑确认）。
- 强杀子进程的 `flutter test` 退出码为 **79**（测试未完成，Dart test runner 的“no tests found/未完成”退出码），`recover` 进程退出码 **0**；编排脚本要求 child 非 0、非 124（超时看门狗），recover 必须 0。

## 3. 场景、检查点证据与恢复结果（最终运行 stamp `20261228-202017`）

编排脚本逐场景校验：child `ready.json`（flush 后写）存在、`done.json`／`still-alive.json`／child `result.json` 均不存在、child 退出码非 0、脚本独立计算的目标/备份/分片哈希与 `ready.json`/`seed.json` 一致；随后 recover 进程写 `result.json`（`ok=true`、`checks.failed=0`），脚本复制所有 JSON 到日志目录。

| 场景 | 检查点 | child／recover 退出码 | 断言 | 关键结果 |
| --- | --- | --- | --- | --- |
| `wb-a` | `beforeCommit`（目标已是写入内容、DB commit 前） | 79／0 | 126/126 | 恢复前 DB 版本仍 **1**、job=`replacing`；recover 后 job=`completed`、版本 **2**、文件=写入内容；二次 recover 版本仍 2；重放 `replayed=true` 版本 2；新 requestId（基于 v2）版本 **3**。 |
| `wb-b` | `afterCommit`（DB 已提交、清理前） | 79／0 | 128/128 | 恢复前 DB 版本已 **2**、job=`finalizing`、`terminal_at=null`、备份/暂存仍在；recover 后 job=`completed`、版本仍 **2**（不重复 +1）、备份/stage 清理；二次 recover 仍 2；重放版本 2；新 requestId 版本 3。 |
| `upload-final` | `beforeIngest`（改名后、`ingestUploadedFile` 前） | 79／0 | 86/86 | 恢复前 task=`merging`、offset=37485、target=`Uploads/kill-upload.mp3`、`result_track_id=null`、tracks=0、最终文件 SHA=声明 SHA、incoming 为空；`recoverAndCleanup` 后 task=`completed`、`result_track_id` 非空、tracks=1、版本 1、文件/DB/身份一致；二次 recover、再 `complete()`、再次 recover 均不改 DB；手动 rescan `unchanged=1`、版本仍 1。 |
| `upload-chunk` | `beforeChunkOffsetUpdate`（chunk 写入后、offset 持久化前） | 79／0 | 79/79 | 恢复前 DB offset **0**、`.part` 长度 **8000**（未持久化字节）、tracks=0；recover 后仍 `receiving`、offset=0、`.part` 截断为 **0**、无半成品入库；第二遍 recover 再次检查 open receiving（`recoveredReceiving=1`）但 DB/文件不变；从 offset 0 续传完整文件（37485）→ `complete` 成功、task=`completed`、tracks=1、文件 SHA 一致、无 `.part`/incoming 残留。 |
| `baseline` | 无强杀：正常 apply + 正常上传 + 两次 recover | —（单进程 exit 0） | 77/77 | apply 后版本 2、job completed；两次 `recover()` 后 DB/文件快照不变、版本仍 2；completed 重放 `replayed=true`；正常上传 task completed、tracks=4、上传 track 版本 1；两次 `recoverAndCleanup()` 无变化。 |
| `lock` | 真实外部进程独占句柄（`FileShare.None`）→ 写尝试；`attrib +R` → 写尝试 | —（单进程 exit 0） | 47/47 | 两次均抛结构化 `TagWriteException`（`ACCESS_DENIED`）；原文件 SHA 始终 `c36297…`、DB 版本 1／标题 `wb_mp3`／`content_sha256=null`、无 active journal、无 `.pm-writeback-*`；只读解除后新请求成功（版本 2、文件 sha `4429c3…`）；`attrib -R` 清理；recover 两次 DB 不变。 |

### 3.1 标签写回：恢复前原始 DB/文件（真实强杀后的进程重新打开时读取）

- **WB-A**（job `7bb04c01-434a-4ae0-b946-67171fdae801`，track `87ef48b2-9ebc-4251-b618-938ca39da95d`）
  - `tracks`：`metadata_version=1`、`title='wb_mp3'`、`content_sha256=NULL`、`cover_sha256=NULL`、`file_size` 仍为原始 37660。
  - `tag_write_jobs`：`state='replacing'`、`base_version=1`、`target_version=2`、`written_sha256='1b1897c728a85add0c5bd47e4d31198b42d26fc01ac7e9246cf81901d3459d3d'`、`cover_sha256='c189e3ad77b4cb6f049a7ede24633967399ff98aa3c3ee9a370ddc7f2af1027f'`、`original_sha256='c362978e788e9bd621115a2e20d1807d41309c13adba12008a0e160e18cca2ab'`、`error_code=NULL`、`recovered=0`、`terminal_at=NULL`。
  - 磁盘：目标 `library/wb_mp3.mp3` 的 SHA-256 = `1b1897…9d3d`（= 写入内容）；备份 `.pm-writeback-7bb04c01-434a-4ae0-b946-67171fdae801.bak` 存在，SHA-256 = `c36297…a2ab`（= 原 MP3 夹具）；临时 `.tmp` 已被替换移走；cover stage 文件 `e77baa45-…jpg` 仍在；cover 缓存原图/128/256/512 存在。
  - 强杀后（recover 之前）child 的 `done.json`／`still-alive.json`／`result.json` 均不存在（recover 进程完成后才会写 recover 自己的 `done.json`，见 §5）；处理该次强杀的 `flutter test` 进程退出码 79。
- **WB-B**（job `4b0bddab-1b2a-431b-9e88-475f9eb6a1b2`，track `069eae06-543d-425f-8a14-187d5e37c858`）
  - `tracks`：`metadata_version=2`、`title='killdrill wb-b v2 标题'`、`content_sha256='3a8af7cbd8f89058e08550af0ccce7a48caf6573765cc3aa9e6988b36a59e69c'`、`cover_sha256='c189e3…027f'`、`cover_mime='image/jpeg'`（已提交）。
  - `tag_write_jobs`：`state='finalizing'`、`base_version=1`、`target_version=2`、`written_sha256='3a8af7…9e69c'`、`cover_sha256='c189e3…027f'`、`error_code=NULL`、`recovered=0`、`terminal_at=NULL`。
  - 磁盘：目标 SHA-256 = `3a8af7…9e69c`；备份 `4b0b…b2.bak` 存在且 SHA-256 = `c36297…a2ab`（原文件）；临时 `.tmp` 不存在；stage 文件 `43c6c6a8-…jpg` 仍在（清理尚未发生）。

### 3.2 标签写回：恢复后（新进程 `recover()`）

| 断言 | WB-A | WB-B |
| --- | --- | --- |
| job 最终状态／`recovered`／`terminal_at` | `completed`／1／非空 | `completed`／1／非空 |
| `tracks.metadata_version` | **2**（恰好 +1） | **2**（保持 2，不重复 +1） |
| 标题／艺人／专辑／流派／年／轨号 | `killdrill wb-a v2 标题`／`Drill Artist`／`Drill Album`／`电子`／2026／7 | `killdrill wb-b v2 标题`／`Drill Artist`／`Drill Album`／`电子`／2026／7 |
| `content_sha256` = 目标文件 SHA | `1b1897…9d3d` | `3a8af7…9e69c` |
| `file_size`／`volume_serial_hex`／`file_id_hex` | 39464／`06c03b6dc03b625b`／`1231…0000`（与真实文件 `fileIdentity` 一致） | 39464／`06c03b6dc03b625b`／`2531…0000`（一致） |
| 封面 | `cover_rel_path='c189e3…027f.jpg'`、`cover_mime='image/jpeg'`、`cover_sha256='c189e3…027f'`；缓存原图+128/256/512 四文件存在 | 同左 |
| 备份／暂存／残留 | 备份删除、stage 文件与 `cover_stage` 行清空、无 `.pm-writeback-*`、无 incoming 文件 | 同左 |
| 其他 2 首曲目 | 行记录与文件 SHA 均未变（`wb_flac.flac`=`ca2def…aedf`、`wb_wav.wav`=`656bfc…814c`） | 同左 |
| 收藏／歌单／手动顺序 | `favorite_tracks`、`playlists`、`playlist_items`、`library_state` 与 pre-apply 快照逐字节相同；`listFavoriteTrackIds()`、`getPlaylist()`（版本 1、成员顺序 flac/mp3/wav）、`loadManualOrder()`（wav/flac/mp3、order_revision=1）一致 | 同左 |
| 搜索/排序键 | `queryTracks(search:'killdrill wb-a v2')` 命中目标且仅 1 首；按 title 排序同样命中 | 同左（`wb-b`） |
| 二次 `recover()` | 完整 DB 快照与库文件快照逐项相同；版本仍 2、job 仍 1 个 completed | 同左 |
| 同 requestId 重放 | `replayed=true`、版本 2、标题不变、track 行与文件哈希不变、job 仍 1 个 | 同左 |
| 新 requestId（baseVersion=2） | 版本 **3**、标题 `killdrill wb-a v3 标题`、流派 `古典`、文件 SHA `7b1350…9387`、2 个 completed job；其他曲目/收藏/歌单/顺序不变；旧 v2 搜索不再命中，v3 命中 | 版本 **3**、标题 `killdrill wb-b v3 标题`、文件 SHA `920d0e…f325`、2 个 completed job；其余同左 |

### 3.3 上传：恢复前后

- **UPLOAD-FINAL**（task `ad51a314-7251-4d50-a0c4-14f8c2723f5e`；`file_name='kill-upload.mp3'`，size 37485，SHA-256 `edb14f52af7dd3fdb43caa998cc169c779f86e179192beb68619d4512d9db7b4`，夹具 `tone_48000_stereo.mp3`）
  - 恢复前：`upload_tasks.state='merging'`、`offset_bytes=37485`、`target_rel_path='Uploads/kill-upload.mp3'`、`result_track_id=NULL`、`recovered=0`；`tracks` 空；`library/Uploads/kill-upload.mp3` 存在，SHA-256=`edb14f…b7b4`、大小 37485；`library` 中只有该文件；`Uploads/.personal-music-incoming` 下无文件（`.part` 已改名为最终文件）。
  - `recoverAndCleanup()`：`recoveredMerging=1`、`recoveredReceiving=0`、`failedTasks=0`、`skippedTasks=0`、issues 空。
  - 恢复后：task `state='completed'`、`recovered=1`、`result_track_id='161cc7bd-1062-466d-b665-8fa892c31932'`、`completed_at` 非空；`tracks` 1 行：`relative_path='Uploads/kill-upload.mp3'`、`metadata_version=1`、`content_sha256='edb14f…b7b4'`、`file_size=37485`、`title='kill-upload'`（夹具无标题时的文件名回退，与实时 FRB metadata 读回一致）、`volume_serial_hex='06c03b6dc03b625b'`、`file_id_hex='3531…0000'`（与文件真实身份一致）；库内文件仅该文件；无 `.part`、无 incoming 文件、无 `.pm-writeback-*`。
  - 幂等：第二次 `recoverAndCleanup()` 各项计数 0、issues 空、DB 快照与库文件快照与第一次相同；再次 `complete(taskId)` 返回 `completed` 与同一 track，DB 不变；第三次 recover issues 空；手动 `rescanRoot`：`added=0 updated=0 unchanged=1 errors=0`，track 仍 1 行、版本 1、`content_sha256` 保留。
- **UPLOAD-CHUNK**（task `f997959c-d2cd-41a8-86ae-4b9a8ee197cb`；chunk 8000 字节 SHA-256 `1bb5fa1e52baaa599c6d800d9ae7a8ede2d4057e8b3eabd7a5f2366ef6bbb27e`）
  - 强杀前（hook 刚写完并 flush 8000 字节）：DB `offset_bytes=0`、`state='receiving'`、`target_rel_path=NULL`、tracks 空；`.part` 文件长 8000、SHA-256=`1bb5fa…b27e`；最终目标文件不存在。
  - 第一次 `recoverAndCleanup()`：`recoveredReceiving=1`、others 0、issues 空；task 仍 `receiving`、`recovered=1`、DB offset 仍 0；`.part` 存在且长度 **0**（截断到持久化 offset）；tracks 仍空、目标文件仍不存在。
  - 第二次 `recoverAndCleanup()`：open receiving 再次被检查（`recoveredReceiving=1`），DB 快照不变、`.part` 仍 0、issues 空。
  - 续传：`status()` 给出 offset 0；`appendChunk(taskId, 0, 完整字节)` 后 offset=37485；`complete(taskId)` → `completed`，`result_track_id='aa933dad-fa6b-40db-8dc7-dea9d5d7f810'`；tracks 1 行（`Uploads/kill-upload.mp3`、版本 1、`content_sha256='edb14f…b7b4'`、`file_size=37485`、身份 `06c03b…`/`4131…0000` 与文件一致）；库内仅最终文件；无 `.part`/incoming/`.pm-writeback-*`；最终 `recoverAndCleanup()`：计数 0、issues 空、DB/文件不变。

### 3.4 真实文件占用／只读（`lock` 场景）

- 外部 PowerShell 进程以 `[System.IO.File]::Open(path, Open, ReadWrite, FileShare.None)` 打开 `wb_mp3.mp3` 并保持 120 秒；drill 通过 ready 文件确认句柄建立后发起 `apply`（title 改为 `killdrill exclusive-lock 标题`，cover keep）。
  - 结果：抛出结构化 `TagWriteException`，`code='ACCESS_DENIED'`、message `'access denied'`；锁定期间从 Dart 读目标文件也被 OS 拒绝（PathAccessException errno 32），证明是真实独占占用；释放后目标文件 SHA 仍 `c362978e788e9bd621115a2e20d1807d41309c13adba12008a0e160e18cca2ab`；DB 版本 1、标题 `wb_mp3`、`content_sha256=null`；无 active journal、无 `.pm-writeback-*`。
- `attrib +R wb_mp3.mp3` 后再次 `apply`（title 改为 `killdrill read-only 标题`）：抛出结构化 `TagWriteException`，`code='ACCESS_DENIED'`、message `'ReplaceFileW access denied (win32=5)'`；原文件 SHA 仍 `c36297…a2ab`；DB 版本 1、标题 `wb_mp3`、`content_sha256=null`；无 active journal、无 `.pm-writeback-*`（只读尝试留下 1 条终态 `failed` job，允许的终态）；`attrib -R` 已恢复。
- 解除只读后新请求（`kill-lock-after-0001`）成功：`replayed=false`、版本 **2**、标题 `killdrill lock v2 标题`、文件 SHA-256 `4429c3e510a6f5650041e19f7a0e1683c470eebf7224c31eba9fbb7c82e0d552` = DB `content_sha256`；job 终态为 1 个 completed + 1 个 failed；其余 2 首、收藏/歌单/手动顺序不变；随后两次 `recover()` DB 快照均不变。
- 限制：本场景**没有修改系统 ACL、没有提权**；只验证了“独占句柄”和“只读属性”。`icacls` deny／共享 ACL／SMB 网络卷未做。

## 4. 实现要点与观察

1. **钩子时序**（`tag_write_service.dart`）：`_forwardRollLocked` 在 `commitFinalizing` 前（此时已完成目标哈希/身份/备份/封面物化/版本前置检查）调用 `beforeCommit`；提交成功并读回 `committedJob` 后、`_cleanupAfterCommit` 前调用 `afterCommit`。`emitHooks` 默认 `false`，仅 `apply` 的目标已写入分支传 `true`；`_recoverPreparing`/`_recoverReplacing` 的收敛调用不传；`_recoverFinalizing` 不调用；`_handleExistingJobForApply` 的重放不调用。单写队列在 hook 期间被持有，因此 hook 只做文件写入/自毁，不回调 store。
2. **生产默认无影响**：不传 `hooks` 时使用 `const TagWriteServiceHooks()`，两回调为 null，仅多一次 null 判断；pc_core 全量 535 项与既有集成回归全部通过。
3. **自毁方式**：hook 内先 `await File(readyPath).writeAsString(json, flush: true)`，`await Future.delayed(200ms)`（确保标记落盘并避免提前返回）后 `Process.killPid(pid, ProcessSignal.sigterm)`；Windows 上即 `TerminateProcess`。探针实测：Flutter 测试进程在写入 marker 后立即死亡，`flutter test` 退出码 79，标记存在、`still-alive` 文件未生成。drill 中 `still-alive.json`/`done.json` 均不存在，child `result.json` 也不存在（没有走到任何 `finally`/tearDown 清理），恢复读取的是真实强杀后的 SQLite/文件状态。
4. **观察（非缺陷、未改生产代码）**：`UploadServiceHooks.beforeIngest(task)` 收到的 `task` 是 `complete()` 入口时加载的 receiving 快照（`state='receiving'`、`targetRelPath=null`、`offsetBytes` 已为 size），而此刻 DB 行已是 `merging` 且 `target_rel_path` 已持久化。本 drill 在无重名场景按 `Uploads/<fileName>` 计算最终路径并在恢复进程以 DB 行为准验证（pre 断言 `state='merging'`、`target_rel_path='Uploads/kill-upload.mp3'` 通过）。这是测试钩子入参快照的语义细节，不影响生产恢复；如后续希望 hook 拿到最新 task，可在非空 hook 时额外 `getUploadTask` 刷新（本次为控制变更范围未做）。
5. **未发现生产恢复缺陷**：所有场景首次实现即通过生产恢复代码（仅修正过测试夹具/断言：原始 SQLite 查询漏选 `cover_mime`、手动顺序种子引用、`beforeIngest` hook 快照假设、第二次恢复对 open receiving 任务的计数预期）。没有弱化断言或绕过恢复逻辑；`failures` 为空，全部检查条目记录在 summary JSON。

## 5. 日志与可复核证据位置

- 主日志：`D:\toolchains\cache\logs\pc12-kill-20261228-202017.log`（4615 B，SHA-256 `d7651f6db2feb227c006429b1b1e221a64cf05ef4f88d1bc9ce2319d7b2b169d`）。
- 汇总 JSON：`D:\toolchains\cache\logs\pc12-kill-20261228-202017-summary.json`（1,241,735 B，SHA-256 `5ed72bfa6ff21dc4b4f6826a24fc1c4d4168211bb31d7928577de3772406d0e5`），含每场景 `ok`、全部断言（543 条，逐条 actual/expected）、`proof.preRecovery`/`firstRecovery`/`secondRecover`/`replay`/`v3Apply`/`resumeCompletion`。
- 同前缀分场景文件（共 34 个）：`pc12-kill-20261228-202017-<scenario>-child.log`、`-recover.log`、`-kill-ready.json`、`-kill-seed.json`、`-kill-result.json`、`-kill-done.json`（来自 recover 阶段完成后写入的 `state/done.json`，内容 `phase=recover, ok=true`；**child 阶段的 done.json 在强杀场景中确实不存在**），以及 `baseline-run.*`、`lock-run.*`。
- 工作根：`P:\apps\pc\build\pm-test-tmp\kill-drill-20261228-202017`（脚本成功校验后已删除；`summary.cleanup.removed=true`）。开发期临时工作根/探测脚本（`kill-drill-dev`、`_kill_probe_test.dart`、`_empty_probe_test.dart`、各 run-*.ps1 等）均已删除，`P:\apps\pc\build\pm-test-tmp` 无残留 kill/drill 目录。
- 静态/回归检查日志：`D:\toolchains\cache\logs\pc12-check-20261228-final-*.log`（pc-core、analyze、unit、skip-kill-drill、upload-platform-frb、tag-write-platform-frb、wb-c-crosslayer、wb-c-fault-recovery）。

## 6. 未验证／未执行（not_executed，不得据此宣称）

- **真实第二卷/跨卷**：本机测试进程（Low 完整性）此前实测 `D:\`/`E:\` 自定义探测目录不可写，真实跨卷 `ReplaceFileW`/`MoveFileExW` 失败路径未在本轮重做；S2-03 的 1175/1176/1177 探针结论仍是唯一参考。
- **真实磁盘满**：未填满卷；`DISK_FULL` 只在既有单测/包装注入中覆盖，本轮未做。
- **断电/内核崩溃/磁盘缓存丢失**：本轮只做 `TerminateProcess` 进程强杀；未验证突然断电后 SQLite WAL/文件系统缓存语义。
- **真实 ACL deny（icacls）、SMB/网络共享、标准用户/提权差异**：本轮仅验证外部进程独占句柄与 `attrib +R`；未修改 ACL，未在 SMB 或其它文件系统上运行。
- **系统重启后的应用启动恢复路径**：恢复由新测试进程显式调用 `recover()`/`recoverAndCleanup()`，未验证 `main.dart`/`HomeShell`/服务宿主启动时自动恢复与真实用户数据目录（`PM_PC_DATA_DIR`）组合。
- **上传改名重名后缀（`file (1).mp3`）场景的强杀**：drill 用无重名的 `Uploads/kill-upload.mp3`；重名/`alreadyExists`/跨卷分支由既有单测覆盖，未做真实强杀。
- **大文件/慢磁盘/杀软占用/真实用户曲库/并发客户端**：夹具为 1.5 s 合成音频（MP3 37–38 KB、FLAC 30 KB、WAV 264 KB），单进程单客户端；未做真实网络上传或多请求并发。
- **封面 keep/remove 在强杀路径**：drill 的 A/B 检查点用 `cover=set`（真实 JPEG 夹具经 `stageCover`）；keep/remove 由 WB-C 既有测试覆盖，未在强杀 drill 中重复。
- **全量 `flutter test integration_test`**：未重跑（理由见 §2）；由 lead 最终无并行 GUI 时复跑确认计数（passed 不变、skipped +1）。

## 7. 建议 commit 拆分（未提交，供 lead 审查）

1. `feat(pc_core): add test-only TagWriteService write-back hooks`：`tag_write_models.dart`、`tag_write_service.dart`、`tag_write_test_utils.dart`、`tag_write_hooks_test.dart`、`services/pc_core/README.md`。
2. `test(pc): add gated real-process kill recovery drill and orchestrator`：`apps/pc/integration_test/kill_recovery_drill_test.dart`、`apps/pc/integration_test/support/kill_recovery_drill_support.dart`、`scripts/pc-kill-recovery-drill.ps1`、`apps/pc/README.md`。
3. `docs(evidence): record PC12 kill-recovery drill results`：`docs/evidence/2026-12-28-pc12-kill-recovery.md`。

（第 1 步与第 2 步有测试依赖关系；工作树中其他文件的未提交改动不属于本任务，不应混入上述 commit。）
