# 2026-12-28 WB-C 跨层标签写回测试/故障注入证据

> 任务：task-30（WB-C 跨层写回测试/故障注入与证据）
> 工作目录：`E:\AI内容\GitHub项目\personal-music`；测试运行目录 `P:\apps\pc`（subst 映射到 `apps/pc`）
> 基线：任务开始时 HEAD `135bdaa`；收尾时 HEAD `a9f8e61`（WB-D 已提交，不再有并行生产修改）。本任务未执行 git commit/push。
> 结论：新增 2 个真实 Windows 集成测试文件 + 1 个 support 文件，共 **26 项全部通过**：功能跨层 **14 项**、故障/恢复 **12 项**。真实 Rust/FRB（`FrbTagWritePlatform`）、真实临时文件/文件型 SQLite/CoverCache、真实 `LibraryStore`、真实 `TagWriteService`；未修改生产代码、fixture 或真实曲库。

## 1. 交付文件与边界

| 文件 | 状态 | 说明 |
| --- | --- | --- |
| `apps/pc/integration_test/support/wb_c_support.dart` | 新增 | 只读复制 fixture、读取 native fixture 封面（JPEG/PNG）、构造 GBK 可疑 MP3、`WbCFaultPlatform`（包装真实 `FrbTagWritePlatform`，可注入 write/read/replace/rollback/freeBytes/identity 故障）、`WbCEnv`（临时 SQLite + 封面缓存 + 曲库 + 真实服务 + reopen）、两检查点种子（真实 writeTemp/ReplaceFileW/commitFinalizing）、异常断言 helper |
| `apps/pc/integration_test/wb_c_crosslayer_test.dart` | 新增，14 个 `testWidgets` | 五格式端到端、412/幂等/冲突、同曲目并发、外部改动 409、.ogg/GBK 只读、封面 TTL、扫描/写回互斥（两个方向）、not_executed 限制 |
| `apps/pc/integration_test/wb_c_fault_recovery_test.dart` | 新增，12 个 `testWidgets` | writeTemp/回读/replaceTarget/freeBytes/fileIdentity/rollback 故障注入；检查点 A/B reopen+recover；备份缺失/路径越界；rollback 失败与重启恢复幂等 |
| `apps/pc/README.md` | 修改（小） | 测试命令、本轮实测计数与限制 |
| `docs/evidence/2026-12-28-wb-c-crosslayer.md` | 新增 | 本证据 |

未修改：`services/pc_core/**`（含 WB-A 标签写回代码/测试）、`native/rust_core/**`、`apps/pc/rust/**`、`apps/pc/lib/**`（含 FRB 生成绑定与 `FrbTagWritePlatform`）、`packages/pm_contract/**`、`scripts/**`、其他设计/计划/根 README、`fixtures/audio/**` 与 `native/rust_core/tests/fixtures/**`。未接触真实曲库/真实音乐文件；仅读取仓库夹具并复制到临时目录。并行任务对 `docs/开发记录/README.md` 的修改非本任务改动（已提交或未提交均未触碰）。

## 2. 验证命令与结果（本机 Windows 11 / Flutter 3.50.4 / Dart 3.14.4 / FRB 2.13.0）

所有命令先 `powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; ..."`。最终验证日志在 `apps/pc/build/wb-c-logs/`（PowerShell `Tee-Object` 生成的 UTF-16 本地日志；`build/` 为 gitignore 产物，不随提交分发）。

| 检查 | 命令（P:\apps\pc 下） | 结果 | 耗时 | 日志 |
| --- | --- | --- | --- | --- |
| 格式（仅新文件） | `dart format --output=none --set-exit-if-changed integration_test\wb_c_crosslayer_test.dart integration_test\wb_c_fault_recovery_test.dart integration_test\support\wb_c_support.dart` | Formatted 3 files (**0 changed**)，exit 0 | 0.06 s | `build/wb-c-logs/format-wb-c.log` |
| 静态分析 | `flutter analyze --no-pub` | **No issues found!**，exit 0 | 2.4 s | `build/wb-c-logs/analyze-final.log` |
| 单元测试 | `flutter test --no-pub` | **61 passed**，exit 0 | 约 2 s | `build/wb-c-logs/unit-final.log` |
| 既有 FRB 回归 | `flutter test integration_test\tag_write_platform_frb_test.dart -d windows --no-pub` | **7 passed**，exit 0 | 测试 1 s + Windows 构建 14.2 s | `build/wb-c-logs/frb-regression-final.log` |
| WB-C 功能跨层 | `flutter test integration_test\wb_c_crosslayer_test.dart -d windows --no-pub` | **14 passed**，exit 0 | 测试 5 s + Windows 构建 13.7 s | `build/wb-c-logs/wb_c_crosslayer_test.log` |
| WB-C 故障/恢复 | `flutter test integration_test\wb_c_fault_recovery_test.dart -d windows --no-pub` | **12 passed**，exit 0 | 测试 3 s + Windows 构建 13.7 s | `build/wb-c-logs/wb_c_fault_recovery_test.log` |

- 本机 Windows 测试 app 为 Low 完整性：`WB_C_TEST_DRIVES=D:true E:true`，但实际探测 `D:\pm-wb-c-probe` / `E:\pm-wb-c-probe` 写入失败（`D_writable=false E_writable=false`），与 WB FRB 适配器证据一致；所有真实临时目录实际落在 `P:\apps\pc\build\pm-test-tmp\pm-wb-c-*`，由 `addTearDown(env.dispose)` 递归删除；收尾检查无 `pm-wb-c-*` 残留。
- 测试只跑新建 26 项 + 既有 FRB 7 项 + unit 61 项；**未重跑全量集成测试**（交 lead）。新建测试的 0 skip/0 静默跳过；限制项显式打印 `WB_C_NOT_EXECUTED ...=not_executed`（见 §5）。
- 任务过程中一次测试自身死锁（在门控 scan 事务内用同一 store 读 DB）被终止并修复测试写法，残留临时目录已删除；不是产品代码失败。最终两文件均在上表命令中通过。

## 3. 功能跨层覆盖矩阵（`wb_c_crosslayer_test.dart`，14 项）

| # | 用例 | 覆盖点与实测断言 |
| --- | --- | --- |
| 1-5 | `WB-C five formats: <mp3/flac/wav/ape/opus> ...` | 每个格式独立环境：复制 fixture（复制件与仓库原件 SHA-256 = manifest）→ `addRoot/rescanRoot(readAudioMetadataWithFrb)` → `editSnapshot` v1、`readable/writable/playable/format/encodingStatus=clean/encodingSuspiciousFrames=0/coverWritable/fields=六白名单` → `stageCover`（mp3/wav/ape 用 fixture PNG、flac/opus 用 fixture JPEG，输出 JPEG q85，TTL=2h）→ apply 六字段（英文 title/artist/album + 中文 genre）+ cover set：`replayed=false`、版本 2、一次成功；独立 `readAudioMetadataWithFrb(includeCover:true)` 与 adapter `readWrittenCover` 读回；DB raw 校验 `metadata_version/content_sha256/file_size/file_mtime_ns/volume_serial_hex/file_id_hex/sort_*/search_text/cover_rel_path/cover_mime/cover_sha256`；封面缓存原图字节 = staged 字节、128/256/512 变体存在；stage 行/文件已删；`queryTracks(search:)` 命中。随后 apply 中文标题（含 emoji）+ 清空 artist/genre + cover keep（v3，保留 album/year/trackNumber，封面不变）；再 apply 清空 title（回退 `wb_<format>`）/trackNumber + cover remove（v4，封面字段与文件封面均空、旧封面及变体被 prune）；再 apply keep（此时无封面）改 album（v5）；`replaceTarget` 恰好 4 次、无 `.pm-writeback-*` 残留；最后 `rescanRoot` `added=0 updated=0 unchanged=1 errors=0`、版本仍 5、track 数 1；仓库 fixture 哈希不变。 |
| 6 | `WB-C 412 stale version has no side effects; completed replay and requestId conflict` | 首次 apply（含 cover set）v2；completed 同 requestId 重放 `replayed=true`、版本仍 2、文件 SHA 不变、job 仍 1 条；同 requestId 不同 fields → 409 `REQUEST_ID_CONFLICT`；带新 stage 的过期 baseVersion=1 → `StaleVersionException.current` v2/最新字段/封面与能力，无新 job、文件/DB 不变、stage 仍 unclaimed 且文件存在；该 stage 随后以 baseVersion=2 成功使用（v3）；job 总数 2、无残留。 |
| 7 | `WB-C same-track concurrent applies: one succeeds, the other gets 412, single write` | 同曲目两个不同 requestId 并发（调用顺序入 `LibraryStore` 串行队列）：**恰好一个成功 v2、一个 `StaleVersionException`(current v2)**；仅 1 次 `writeTemp`/1 次 `replaceTarget`/1 个 completed job（先入队请求）；DB 与文件标题一致，无双写/无双 +1/无残留。 |
| 8 | `WB-C external file change -> 409 TRACK_CHANGED_EXTERNALLY (size/mtime and FILE_ID_INFO), rescan heals version` | (a) 初始扫描无 DB 身份：外部写入另一合法 MP3 fixture → apply 409 `TRACK_CHANGED_EXTERNALLY`，文件保持外部字节、版本 1、无 job/临时文件；(b) rescan 接受外部改动：`updated=1`、版本 2、`content_sha256/identity` 清空；旧 baseVersion=1 → 412；baseVersion=2 成功 v3 并记录真实 SHA+FileID；(c) DB 有身份后外部删除并用新文件替换（FileID 改变）→ 409 `TRACK_CHANGED_EXTERNALLY`，版本/内容不被覆盖。注：WB-A 已记录的“原地改写保留 FileID 不触发身份比较”限制仍在，本测试用替换文件触发身份路径。 |
| 9 | `WB-C .ogg is read-only: NOT_WRITABLE/UNSUPPORTED_FORMAT, file and DB untouched` | 复制 opus fixture 并以 `.opus` 扫描成 track；改名为 `.ogg` 并 raw SQL 更新 `relative_path/file_name`；`editSnapshot` 能力：readable=true、writable=false、playable=false、format=opus、reason=`UNSUPPORTED_FORMAT`、coverWritable=false/coverReason=`UNSUPPORTED_FORMAT`、fields=[]；apply 文本与 apply cover set 均 409 `NOT_WRITABLE`（**reason=`INVALID_PATH`**，服务在能力检查前用 `isSafeUploadTargetRelPath` 拒绝不在五格式 allowlist 的扩展；见 §4 观察 1）；文件 SHA、版本 1、job 为空不变，stage 未被认领/删除。 |
| 10 | `WB-C GBK-suspicious MP3 is read-only: ENCODING_SUSPECTED gate blocks text and cover writes` | 测试内即时构造可疑 MP3：向 44100 MP3 fixture 的音频帧前添加 ID3v2.3 TIT2（ISO-8859-1 声明内塞 GBK 字节 D6 D0 CE C4，同 native/rust_core/tests/tag_writeback.rs 与既有 FRB 测试）；扫描成功 1 首；`editSnapshot`：readable/playable=true、writable=false、format=mp3、reason=`ENCODING_SUSPECTED`、encodingStatus=`suspected_gbk`、suspiciousFrames≥1、coverWritable=false/coverReason=`ENCODING_SUSPECTED`、fields=[]；apply 文本与 apply cover set 均 409 `NOT_WRITABLE`（reason=`ENCODING_SUSPECTED`）；文件 SHA/版本/无 job 不变，stage 未被认领/删除。 |
| 11 | `WB-C cover stage TTL with injected clock ...` | 注入 clock：stage1 `expiresAt=now+2h`；推进到过期前 1s 仍可用并成功 apply（v2，cover=stage1.sha）；stage2 在 `now==expiresAt` 边界 → `CoverStageExpiredException`（410），文件/DB/版本/job 不变、无新 job；stage2 行/文件在清理前仍在；`recover()` 清理过期未认领 stage（行+文件消失、版本不变）；新 stage3 可成功 apply（v3）并读回封面。 |
| 12 | `WB-C scan/writeback mutex: rescan queued during apply runs after it and sees the new file (unchanged=5)` | 五格式库（5 首）；用 wrapper 的 replaceTarget gate 让 apply 停在 ReplaceFileW 中（持 store 写队列）；期间发起 `rescanRoot`，等 250ms：scan 未完成、scan_runs 仍 1、DB v1、目标文件仍是原 fixture SHA；放行后 apply 成功 v2，随后 scan 执行：`added=0 updated=0 unchanged=5 errors=0`，scan_runs=2；最终 DB 字段/文件读回一致、版本 2（扫描未回写旧标签/未再 +1），其余 4 首仍 v1；再 scan 仍 `unchanged=5`。 |
| 13 | `WB-C scan/writeback mutex: gated scan holds the queue, queued apply with old version gets 412, no stale write` | 外部改目标文件后，用 gate 让 `rescanRoot` 的 metadata reader 停在事务中（持写队列）；期间发起 baseVersion=1 的 apply，200ms 后 apply 仍未完成、目标文件仍外部字节；放行 scan：`updated=1`、版本 2；排队 apply 随后得到 `StaleVersionException`(current v2)，无写/无 job/无临时文件；最终文件仍是外部改动 fixture、`content_sha256=null`、版本 2；再次 scan `unchanged=1`。 |
| 14 | `WB-C limits: cross-volume, real process kill, real ACL and real disk-full are not_executed` | 仅打印 4 条 `WB_C_NOT_EXECUTED ...` 限制行（并探测/打印 D:/E: 可写性）；不把未验证行为当通过。 |

补充：raw DB 校验用只读 `package:sqlite3` 连接直接 SELECT `tracks`（`sort_title/search_text` 等不在 `LibraryTrack` DTO 中）；`normalizeSortKey` 对数字段补零（`mp3` → `mp000000000003`）、`search_text` 会大小写/全半角折叠（`检查点A标题` → `检查点a标题`），测试按实际规范化断言。封面缓存校验为原图字节等于 staged JPEG 字节、SHA 等于 stage.sha256，并检查 128/256/512 变体文件。

## 4. 故障注入与恢复覆盖矩阵（`wb_c_fault_recovery_test.dart`，12 项）

| # | 用例 | 故障/构造 | 实测结果 |
| --- | --- | --- | --- |
| 1 | `WB-C fault writeTemp: before/after real write ...` | (a) writeTemp 抛 `ACCESS_DENIED`；(b) 真实 writeTemp 已写 temp 后抛 `COPY_FAILED` | (a) `TagWriteIoException(ACCESS_DENIED)`；版本 1、目标字节/SHA 不变、job failed、temp 不存在、stage 释放且仍可用、无新封面缓存；同 requestId 失败重放同错且不重跑（writeTemp 计数不变）；(b) 同样失败但真实 temp 被服务删除、无残留；清除故障后用同一 stage+新 requestId 成功 v2，stage 行/文件删除、封面缓存生成、读回正确。 |
| 2 | `WB-C fault writeTemp result/readback tampering -> READBACK_MISMATCH ...` | (a) 篡改返回 writtenSha；(b) 篡改 changedFields；(c) `readWrittenCover` 返回不同字节 | 三者均 `TagWriteIoException(READBACK_MISMATCH)`、`replaceTarget` 0 次、目标字节/SHA 与版本 1 不变、job failed=READBACK_MISMATCH、temp 清理、stage 释放、无封面缓存；3 次失败后清空 hook 用同 stage 成功 v2（replace 仅 1 次）。 |
| 3 | `WB-C fault replaceTarget: throw, no-op success, wrong content -> rollback ...` | (a) replaceTarget 抛 `ACCESS_DENIED`(osCode=5)；(b) 返回 succeeded=true 但不动作；(c) 真实 ReplaceFileW 后向目标追加字节（错误内容） | (a) 409 类 IO `ACCESS_DENIED`(osCode=5)，目标/版本不变，job failed，temp 清理、stage 清理；(b) 不误报成功：`REPLACE_FAILED`、目标/版本不变、job failed、stage 清理；(c) 目标哈希未知 + backup=原始 → 服务真实回滚（rollback 1 次）：目标字节/SHA/FileID 恢复原始、版本 1、job `rolled_back` errorCode=REPLACE_FAILED、stage 清理、无残留。最后正常 apply 成功 v2（replace 共 4 次、job 4 条）。 |
| 4 | `WB-C fault replaceTarget perform-then-throw ...` | 真实 ReplaceFileW 成功后 replaceTarget 抛 `ACCESS_DENIED` | 服务仍按目标哈希分类为 written 并前滚成功：v2、文件/封面读回正确、job `completed`/errorCode null、backup/temp/stage 清理、无第二次版本递增。 |
| 5 | `WB-C fault freeBytes small ...` | wrapper `freeBytes=1 MiB`（< 文件大小+64 MiB） | 建 job/temp 前失败：`DISK_FULL`；writeTemp/replace/rollback 均 0 次；无 job（`tag_write_jobs` 0）、目标字节/版本 1 不变、stage 仍 unclaimed/文件存在、无残留；清空注入后**同一 requestId+stage** 成功 v2。 |
| 6 | `WB-C fault fileIdentity null ...` | wrapper `fileIdentity` 全部返回 null | 降级哈希/size+mtime 路径成功：v2、`content_sha256` 记录、DB identity 两列 null、job final identity null、独立读回与 rescan unchanged=1；关闭注入后以 size/mtime 路径再写成功 v3 并回填真实 FileID 两列与 job final 两列。 |
| 7 | `WB-C fault rollback fails ...` | 真实替换后篡改目标使未知；wrapper `rollback` 返回 false | apply 抛 `RECOVERY_AMBIGUOUS`；job 保持 `rolling_back` + errorCode=REPLACE_FAILED；backup 存在且 SHA=原始、目标未知字节保留、temp 已清、版本 1、stage 仍被 job 认领/文件存在；关闭故障并 reopen store 后 `recover()`：job `rolled_back`(recovered=1)、目标恢复原始字节/SHA/FileID、版本 1、backup/temp/stage 清理；第二次 recover 幂等；随后 apply v2 成功。 |
| 8 | `WB-C recovery checkpoint A (ReplaceFileW done, DB old) ...` | 真实 `writeTemp`（六字段+cover set 真实 Rust 写）→ `insertJobClaimingStage` + `setJobReplacing` + 物化封面缓存 → 真实 ReplaceFileW（target=written，backup=original）→ **关闭 store 模拟重启** | 检查点 A 断言：版本 1、job replacing、backup=原始 SHA、target=written SHA、temp 不存在、stage 被认领；新 store+新 `TagWriteService.recover()` 前滚：v2、目标 SHA=written、DB 字段/封面/identity/content_sha/sort/search 正确（中文/emoji 读回、SQL 搜索命中且旧标题不再命中）、封面缓存存在、job completed(recovered=1, errorCode null)、backup/temp/stage 清理；第二次 recover 不变；completed 原 requestId 重放 `replayed=true`/v2/不再写/不重建 stage；重扫 `unchanged=1`。 |
| 9 | `WB-C recovery checkpoint B (DB committed, cleanup pending) ...` | 在检查点 A 基础上用真实 `TagWriteStoreSession.commitFinalizing` 原子提交 tracks v2 + job finalizing（target=written，backup/stage 仍在）→ **关闭 store 模拟重启** | 检查点 B 断言：版本 2、content_sha=written、job finalizing、backup/stage 在；新 store+新服务 `recover()` 只清理不重复 +1：版本仍 2、job completed(recovered=1)、backup/temp/stage 清理、目标 SHA 不变、封面读回正确；第二次 recover 幂等；之后以 baseVersion=2 apply 成功 v3 且 keep 封面仍在。 |
| 10 | `WB-C recovery: unknown target + missing backup ...` | 种子 replacing job（original/written SHA 有效）→ 目标覆盖为未知合法 MP3，无 backup/temp | `recover()` 后 job 保持 replacing + `RECOVERY_AMBIGUOUS`；目标未知字节、版本 1、backup/temp 不存在均保持不变；第二次 recover 不翻转、updated_at 不变、job 仍 1 条。 |
| 11 | `WB-C recovery: path-escaping journal row ...` | 种子 replacing job 的 `relative_path='../victim.mp3'`；root 外 victim 音频 + 对应派生名 temp/backup 诱饵文件 | `recover()` 标 `RECOVERY_AMBIGUOUS`；victim 字节/SHA 与两个诱饵文件字节均不变；库内目标 unchanged、版本 1、无删除/新增；job 保持 replacing。 |
| 12 | `WB-C recovery: unknown target + original backup -> rollback after reopen ...` | 真实替换后向目标追加字节；reopen 后 recover | 先置 rolling_back 再真实 rollback：目标恢复原始字节/SHA/FileID、版本 1、job `rolled_back`(recovered=1, errorCode=REPLACE_FAILED)、backup/temp/stage 清理；第二次 recover 幂等；随后 apply v2 成功、读回正确、reopen 前库状态一致、重扫 unchanged=1。 |

两检查点种子不是通过强杀进程得到，而是通过公开的 `TagWriteStoreSession` 方法 + 真实 `writeTemp`/`ReplaceFileW`/`commitFinalizing` 构造真实文件与 DB 状态后 **close+reopen**（模拟进程重启）；未验证真实 OS 进程在每个转换点被终止。

## 5. 未验证 / not_executed / 限制（诚实声明）

1. **跨卷**：`not_executed`。本机测试 app 不能写 D:/E:（探针打印 `D_writable=false E_writable=false`），也没有被服务使用的第二曲库卷；服务层“parent 与 target 卷序列号不同 → `CROSS_VOLUME`”只有 WB-A 假平台单测，真实 `ReplaceFileW` 跨卷（1175）行为与 CI 第二卷门禁未由本任务执行。测试显式打印 `WB_C_NOT_EXECUTED cross_volume=not_executed ...`。
2. **真实进程强杀**：`not_executed`。两检查点（替换后 DB 前、DB 提交后清理前）和 rollback 恢复用真实文件/DB 构造 + close/reopen + `recover()` 验证；未做 `TerminateProcess` 在每个状态转换后/恢复每个动作后强杀。测试显式打印 not_executed。`rolled_back` 不被降级为 `failed`、重复 recover 幂等由测试覆盖。
3. **真实 ACL/只读属性/共享占用**：`not_executed`。未构造只读文件 ACL、只读卷或共享读写句柄；只读语义由 .ogg/GBK 能力门禁与 wrapper 抛 `ACCESS_DENIED` 替代验证；真实权限错误码映射未在真实 Windows ACL 上跑。
4. **真实磁盘满**：`not_executed`。仅注入 `freeBytes` 小值验证建 job/temp 前失败；未真实填满卷或写入中途满盘。
5. **写后真实播放/seek 回归**：本任务未执行（不启动播放引擎）；五格式写后独立元数据/封面读回已实测，播放兼容性仍以 WB-B Rust/解码证据为准。
6. **其他**：真实用户曲库/大文件/3000 首扫描性能/断点掉电级 SQLite 持久性、SMB/非 NTFS/无 `FILE_ID_INFO` 的真实文件系统、真实 HTTP/UI 端到端、全量集成套件均未由 WB-C 执行。GBK 可疑文件是测试内由 MP3 fixture + ID3v2.3 GBK 帧构造（非第三方真实文件）。`.ogg` 用例由 opus fixture 改名 + raw SQL 更新 track 路径构造（扫描器本身不收录 .ogg）。
7. **查询与扫描并行性**：本机 drift 使用单一 SQLite 连接；`rescanRoot` 在整个扫描（含等待 metadata reader）期间持有事务/写队列，测试中若在门控 scan 事务内用同一 store 调 `getTrackFileState` 会被 drift 排队并等待该事务，形成等待（本任务测试初版因此挂起，改为不在门控期间读同一 store DB）。这不影响扫描/写回串行正确性，但说明“查询可并行”在扫描进行中会被同一连接阻塞；属于既有 LibraryStore/drift 行为，非本任务生产改动，交 lead 评估是否登记为限制。
8. **既有 WB-A 限制仍在**：有 DB 身份时预检仅比较 `FILE_ID_INFO`；外部原地改写保留 FileID 的情况不会被第 4 步拦截（本任务外部改动测试用替换文件触发身份路径，未重新验证原地改写）。标题首尾空白、`package:image` 内存、重解析根 fail-closed 等以 WB-A README 为准。

## 6. 发现/观察（未改生产代码）

- **未发现需要 WB-C 修改生产代码的缺陷**；未发现数据损坏、双写、版本重复 +1、成功后残留 temp/backup/stage、故障时误报成功或回滚丢失原始文件。所有写入失败路径均保持原文件/DB 不变，或按设计停留在 ambiguous/rolling_back 并在之后可收敛。
- **观察 1（.ogg reason 语义）**：`.ogg` track 的 `editSnapshot` 能力 reason 为平台 `UNSUPPORTED_FORMAT`（FRB 真实能力），但 `apply` 返回 409 `NOT_WRITABLE` 且 `reason=INVALID_PATH`——因为服务先经过 `isSafeUploadTargetRelPath` 的扩展 allowlist 路径校验再查能力。安全结果一致（不写、无 job/temp），但 HTTP/UI 若按 reason 展示期望看到 `UNSUPPORTED_FORMAT` 会收到 `INVALID_PATH`。本任务测试按实测断言并在 §3 #9 记录；如需统一建议由后续任务在服务/HTTP 层决定（WB-C 不改生产代码）。
- **观察 2**：见 §5.7 的扫描期间同连接查询阻塞；测试工具/测试写法已规避，未改生产。
- **观察 3（测试口径）**：`normalizeSortKey` 数字补零、`search_text` 小写/全半角折叠是既有 normalize 行为，不是写回错误；raw SQL 断言已按实际值固定，防止回归。

## 7. 复现

```powershell
# 仓库根
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter analyze --no-pub; flutter test --no-pub"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter test integration_test\wb_c_crosslayer_test.dart -d windows --no-pub"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter test integration_test\wb_c_fault_recovery_test.dart -d windows --no-pub"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter test integration_test\tag_write_platform_frb_test.dart -d windows --no-pub"
```

## 8. 修改文件与 git 状态

```
?? apps/pc/integration_test/support/wb_c_support.dart
?? apps/pc/integration_test/wb_c_crosslayer_test.dart
?? apps/pc/integration_test/wb_c_fault_recovery_test.dart
 M apps/pc/README.md
?? docs/evidence/2026-12-28-wb-c-crosslayer.md
```

未执行任何 git add/commit/push。日志/验证脚本仅位于被 gitignore 的 `apps/pc/build/wb-c-logs/`，不属于交付提交。
