# PC9-A 数据/目录/入库底座 — 证据（2026-12-28）

- 任务：共享任务 `task-18`（PC9-A）；工作目录 `E:\AI内容\GitHub项目\personal-music`；基线 HEAD `7468dd3`（含 S2-04 schema v6 与 S2-01/04 QA 修复）；未提交 git。
- 范围：仅 `services/pc_core/**` 与 `docs/evidence/2026-12-28-pc9-a-data-base.md`。未改 `apps/pc`、`native/rust_core`、`server.dart`、`packages/pm_contract`、开发记录/计划/根 README；未访问真实曲库。
- 结果：schema v7 共用迁移、UploadPlatform 接口与假平台、目录校验/默认目录/保存、上传任务存储 API、扫描排除、`ingestUploadedFile` 幂等入库、v7 列只读/回填辅助全部落地；`dart analyze` 0 issue、`dart format` 0 changed、`dart test` **275 项全部通过**（既有 228 + 新增/更新 47）。

## 1. 交付内容

- **schema v7 一次迁移**（`lib/src/library/app_database.dart`、生成的 `app_database.g.dart`）：
  - `library_roots.kind TEXT NOT NULL DEFAULT 'music'`；`tracks` 新增 `content_sha256 TEXT NULL`、`metadata_version INTEGER NOT NULL DEFAULT 1`、`volume_serial_hex TEXT NULL`、`file_id_hex TEXT NULL`、索引 `idx_tracks_size_content(file_size, content_sha256)`。
  - 新表 `upload_settings`（单行 id=1 CHECK、FK root）、`upload_tasks`（设计全部列 + UNIQUE(request_id) + FK destination_root_id + `idx_upload_tasks_state_expires`）、`cover_stage`、`tag_write_jobs`（含 `idx_tag_jobs_state_updated`、部分唯一索引 `uq_tag_jobs_active_track` 与 request_id 唯一、FK track_id）。
  - `onUpgrade` 仅 ADD COLUMN / CREATE TABLE / CREATE INDEX；v1–v6 全链在既有迁移步骤后追加 `_migrateFromV6`；旧行数据/顺序/歌单/收藏/最近/播放状态/扫描历史保留，新列回填默认，新表为空。
- **模型/常量**（`lib/src/library/models.dart`、`lib/src/upload/upload_models.dart`）：`LibraryRoot.kind`（默认 `'music'`，`isUploadRoot`，`libraryRootKindMusic/Upload`）；上传平台数据类/错误枚举、目录校验模型/警告/错误、任务状态/模型/结果、TrackFileState/TrackContentCandidate/IngestUploadedFileResult/错误码等。
- **UploadPlatform**（`lib/src/upload/upload_platform.dart`）：7 方法抽象接口 `probeDirectory / freeBytes / fileIdentity / sha256File / moveNoReplace / inspectUpload / knownMusicDirectory`；写探测独立为 `UploadWriteProbe`（Dart 默认实现），未要求 PC9-B 增加方法。`test/upload/upload_test_utils.dart` 提供 `FakeUploadPlatform`、`TestFsUploadPlatform`、`RecordingWriteProbe`、`testUploadEnvironment`。
- **目录校验与设置**（`lib/src/upload/upload_dir_validation.dart`、`lib/src/library/library_store.dart`）：`UploadDirValidator.validateAndPlan`、`validateUploadDir`、`saveUploadDir`、`resolveDefaultUploadDir`、`resolveUploadDirPath`、`ensureDefaultUploadDir`、`getUploadSettings`、`getRoot`。
- **上传任务存储**（`library_store.dart`）：`createUploadTask`（requestId 幂等/冲突）、`getUploadTask`、`findUploadTaskByRequestId`、`listUploadTasks`、`updateUploadTaskOffset`、`setUploadTaskMerging`、`setUploadTaskError`、`completeUploadTask`、`setUploadTaskDuplicate`、`setUploadTaskFailed`、`abortUploadTask`、`markUploadTaskRecovered`、`deleteUploadTask`、`expireAndPurgeUploadTasks`；全部经 `_serialized`/事务。
- **扫描与入库**：`_listMediaFiles` 排除 `.personal-music-incoming`（任意段、大小写不敏感）与 `.pm-writeback-*`（段前缀）；扫描重读分支维护 `metadata_version + 1` 并清空 `content_sha256`/身份（详见偏离 7）；`ingestUploadedFile` 实现新歌/复用（含 Windows 大小写兜底）、封面、排序键、手动顺序追加、缺失恢复、版本规则、可选同事务任务 completed；`getTrackFileState`、`findPresentTrackByContentHash`、`listContentCandidatesBySize`、`setTrackContentSha256` 供 C/WB。
- **导出**：`pc_core.dart` 新增导出 `upload_models.dart`、`upload_platform.dart`、`upload_store.dart`、`upload_dir_validation.dart`。
- **文档**：`services/pc_core/README.md` 新增 PC9-A 章（schema v7 表/列、精确 API 签名、UploadPlatform 合同、目录校验/默认/保存语义、任务存储状态规则、ingest/扫描规则、辅助函数与常量、测试计数、PC9-B/C/D/WB 交接注意、偏离）；顶部当前 schema 说明同步为 v7。

## 2. 关键决策与设计偏差（详见 README PC9-A 章）

1. 拒绝检查顺序改为 DISK_ROOT → SYSTEM_PROTECTED → 长度 → 根复用/祖先根，避免已有根绕过系统保护；盘根/系统保护优先于 `ANCESTOR_OF_ROOT`。
2. 系统保护在环境变量/默认路径之外，额外保护任意盘根直接子目录 `Windows`、`Program Files`、`Program Files (x86)`、`ProgramData`、`$Recycle.Bin`、`System Volume Information` 子树，以及 `%SystemDrive%\Users\<name>` 本身与各自 `AppData` 子树；`Music/Documents/Downloads` 允许。
3. 写探测未进入 `UploadPlatform`（保持 7 方法接口）；默认 Dart 实现创建/删除 `.personal-music-probe-<uuid>`，LibraryStore 支持 open 时或调用时注入 platform/writeProbe/environment。
4. `resolveDefaultUploadDir`/`resolveUploadDirPath` 只解析不创建；`ensureDefaultUploadDir` 才用 `dart:io` 创建默认目录（显式设置只校验、不回退、不重建）；`saveUploadDir` 要求目录已存在。
5. 扫描在本轮提前维护 v7 `metadata_version`/`content_sha256`/身份列（与 tag-writeback-design §3 对齐）；WB 成功写回仍需自行在同一事务 `+1` 并更新新哈希/身份。
6. `upload_tasks.completed_at` 表示任意终态进入时间；`expires_at <= now` 判定过期/终态到期删除；merging 永不自动过期；清理只删任务行/标记 expired，不删文件。
7. store 侧前置校验（requestId 8–64、fileName 净化形状、size 1..2GiB、sha 64hex 存小写、安全相对目录、根存在、target 必须是 destination 目录直接文件名且为支持音频扩展）；错误统一 `UploadException(message, {UploadErrorCode code})`，ingest 未知根沿用 `LibraryException(rootNotFound)`。
8. 扫描排除 `isExcludedUploadMediaPath` 对目录段同样生效（任何段以 `.pm-writeback-` 开头都跳过），大小写不敏感；`.ogg/.oga` 仍忽略。
9. `ingestUploadedFile` 大小写不敏感复用旧行时把 `relative_path/file_name` 更新为目标写法（track_id/manual_rank/added_at 保留）；只改标签/封面才 `metadata_version+1`，单改 content hash/size/mtime/identity 不增；identity 传 null 会清空两列。
10. `createUploadTask` 允许传入过去的 `expiresAt`（便于 C 测试过期；C 正常传未来）；同一 requestId 重放忽略 destination/device/expiry/now 差异（与设计“返回原任务快照”一致）。

## 3. 验证命令与结果

```powershell
# 上传目录校验相关夹具使用包内 services/pc_core/.dart_tool/pm_test_tmp（可用 PM_TEST_TMP 覆盖），不改系统 TEMP
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location services\pc_core; dart test -r compact"
dart format lib test
dart analyze
dart test -r compact
dart run build_runner build --delete-conflicting-outputs --force-jit
```

- 环境：Windows x64、Dart 3.14.4、SQLite 3.55.0 DLL、`PUB_CACHE=D:/toolchains/cache/pub`（`dart pub get --offline` 成功）。
- 代码生成：普通 `dart run build_runner build --delete-conflicting-outputs` 在本机中文路径仍报 `Unable to write ... build.dart.aot`（既有已知限制）；按 README 既有做法加 `--force-jit` 成功（drift_dev 生成 `app_database.g.dart`，同时打印 analyzer 语言版本 warning 与 `--delete-conflicting-outputs` 已移除 warning，均不影响生成）。
- `dart format lib test`：Formatted 53 files（最终一轮 0 changed）。
- `dart analyze`：**No issues found!**
- `dart test -r compact`：**+275: All tests passed!**（既有 228 项全部通过；本轮新增/更新 47 项）。

### 新增/更新测试计数

| 文件 | 项数 | 覆盖 |
| --- | --- | --- |
| `test/upload/upload_dir_validation_test.dart` | 12 | 根复用/自身/子目录、junction/映射盘 canonical、newRoot、非法原始路径不 probe、probe 失败映射、写探测失败、盘根/UNC 根、系统保护 vs 允许目录（含自定义 profile）、祖先根/最深根、180 字符边界、removable/unc/cloud 警告、路径 helper、所有辅助校验规则 |
| `test/upload/upload_settings_test.dart` | 10 | 无平台 StateError、validate 不写库、save insideRoot/替换设置/时间戳、newRoot kind=upload/UUID/设置/再次保存复用/旧根保留不移动不扫描、祖先/非法不写库、默认解析（有根/无根 knownMusicDirectory 与 USERPROFILE 回退/不创建）、music 根优先/仅 upload 根取最早、显式设置 vs 默认、ensure 创建 Uploads/无根创建 upload 根/回退、显式设置失效不回退不重建、无可用位置与创建失败 |
| `test/upload/upload_task_store_test.dart` | 12 | create 全字段/temp 路径/过期/时间截断、参数与缺根、requestId 幂等与冲突/并发唯一、offset 条件推进/越界/错误顺序/并发/队列顺序、merging 目标校验与原子落库、abort/duplicate/failed/setError 状态机、completeUploadTask 幂等与 track 校验、仅终态删除、recovered、列表排序/过滤/limit、过期清理（receiving 过期、边界、merging 不删、终态到期、幂等）、关闭重开持久化 |
| `test/upload/ingest_upload_test.dart` | 8 | 新歌 v7 字段/封面/搜索排序/副作用隔离/重复摄入、标题回退与标题排序、metadata_version 规则（标签/封面变化 +1，其余不增）、新旧封面 prune、大小写路径复用与缺失恢复、manual order 追加与 saveManualOrder、收藏/歌单保留、摄入后扫描不重复且版本不变、非法参数、uploadTaskId 原子完成/幂等/错配拒绝/回滚、去重辅助与回填不增版本/缺失排除 |
| `test/upload/upload_scan_test.dart` | 2 | 扫描排除临时区与写回前缀（含大小写/目录段/嵌套）、APE/Opus 大小写仍扫描、`.ogg/.oga` 忽略、稳定 ID；扫描 metadata_version 维护、重读清空 content_sha256/身份、封面变化 +1、读取失败保持、新文件失败不插行、缺失不改版本/ID |
| `test/library/schema_test.dart` | +1（共 7） | 原有断言升至 v7；新增 v7 表列/默认/CHECK/FK/唯一/部分唯一索引行为/索引列顺序 |
| `test/library/migration_test.dart` | +2（共 8） | 既有 v1–v5 夹具升至 v7 且旧列逐行保留；新增 v1–v6 各自迁移后默认/表/索引/CHECK/FK 检查与 v6→v7 全量数据保留 + v7 任务 API 可用 |
| `test/library/library_test_utils.dart` | 辅助 | `createLibraryFixture` 支持注入 uploadPlatform/uploadWriteProbe/uploadEnvironment |

既有 228 项测试（S0 92 + S1-01 25 + S1-02 36 + S1-03 15 + S1-05 28 + S1-06 13 + S2-04 15 + S2-01/04 QA 4）全部保持通过；本轮只更新 schema/migration 断言与夹具 helper。

## 3.1 QA 修订：默认 TEMP 下的 8 项失败（lead 独立复跑）

- **现象**：lead 加载 `env.ps1`、未设置 `TEMP/PM_TEST_TMP` 独立复跑，`test/upload/upload_settings_test.dart` 8 项失败：`validateUploadDir/saveUploadDir/ensureDefaultUploadDir` 对 `f.rootDir.path` 返回 `UploadDirError.systemProtected`（`Directory.systemTemp` 实际为 `C:\Users\84574\AppData\Local\Temp`，根目录落在生产规则保护的 `AppData` 子树）；默认目录解析因夹具根目录被拒导致 `kind` 为 null。
- **根因**：测试夹具使用系统临时目录创建真实目录，而生产上传目录保护规则（本轮实现）按设计拒绝 AppData 子树；实现时通过 `TEMP/TMP=D:\pc9a-tmp` 运行掩盖了该测试路径依赖。
- **修复（仅测试，不放宽生产保护）**：
  - `test/library/library_test_utils.dart` 新增 `safeTestTempBase()` 与 `createSafeTestTempDirectory(prefix)`：优先 `PM_TEST_TMP`（绝对化并创建）；否则通过 `Isolate.resolvePackageUri('package:pc_core/pc_core.dart')` 定位包根，使用 `<package>/.dart_tool/pm_test_tmp`（当前仓库 `E:\AI内容\GitHub项目\personal-music\services\pc_core\.dart_tool\pm_test_tmp`，不在任何受保护 Windows 位置）；解析失败退回 `Directory.current/.dart_tool/pm_test_tmp`。
  - `createLibraryFixture` 改用 `createSafeTestTempDirectory('pc_core_library_test_')`（影响所有使用 fixture 的测试，含 upload_settings/ingest/scan/既有库测试；路径语义仍为普通真实临时目录）。
  - `test/upload/upload_task_store_test.dart` 的“关闭重开持久化”用例原直接 `Directory.systemTemp.createTempSync('pc_core_upload_task_')`，虽未走上传目录校验（当时不失败），但同样改为 `createSafeTestTempDirectory('pc_core_upload_task_')`，消除同类隐患。
  - 生产 `UploadDirValidator`/系统保护规则与 `test/upload/upload_dir_validation_test.dart` 的系统保护断言**均未改动**；未修改任何默认 `uploadEnvironment` 或保护路径判定。
  - `tool/performance_3000.dart`、`test/support/harness.dart` 与既有迁移/收藏/歌单/播放等用 `Directory.systemTemp` 的测试不调用上传目录校验，未改动（不依赖默认 TEMP 是否为 AppData）。
- **修订后验证（未改系统 TEMP；实测 `TEMP=TMP=C:\Users\84574\AppData\Local\Temp`）**：`dart format --output=none --set-exit-if-changed lib test` 0 changed；`dart analyze` No issues found；`dart test -r compact` **+275: All tests passed!**（`upload_settings_test.dart` 10 项、`upload_task_store_test.dart` 12 项在默认 TEMP 下均通过）。测试结束 `.dart_tool/pm_test_tmp` 为空目录（无残留子目录）。
- **说明**：测试运行期会短暂创建 `.dart_tool/pm_test_tmp`（已被 `.dart_tool` 忽略）；产物、覆盖方式（`PM_TEST_TMP`）与本次修订已写入 `services/pc_core/README.md` PC9-A 测试章。

## 4. 未验证 / 后续 / 交接

- **未做**：PC9-B Rust fs_ops/upload_probe（有并行任务）、FRB 适配、PC9-C 上传状态机/锁/去重/改名/恢复/清理/HTTP 端点与 `pm_contract`、PC9-D PC 设置与任务列表 UI、S4-03 标签写回业务（仅建 `cover_stage`/`tag_write_jobs` 表及索引）、`library_store.dart` 写回相关新方法。
- **未跑**：S2-04 3000 首性能基线工具本轮未复跑（v7 迁移/扫描排除对性能影响未量化）；真实 3000 行 v6→v7 迁移耗时未测（迁移只加列/建表/索引，测试夹具为小库）。
- **平台未实测**：无真实 Rust/FRB `UploadPlatform` 实现，canonical/盘类型/FileID/写探测/默认 KnownFolder 的真实 Windows 行为由 PC9-B/C 集成验证；本轮全部使用假平台与真实临时目录。
- **已知边界**：`UploadPlatform` 的默认 Dart 写探测会真实写所选目录（设计如此，仅 validate/save/ensure 时一次）；`_rescanRoot` 在文件重读时无条件 `+1` 而不是逐字段判断（受 size/mtime 触发）；扫描不计算 hash/identity；未知 `upload_tasks.state` 文本读取即抛 `invalidUploadTask`，未实现损坏任务恢复；`saveUploadDir` 不自动扫描；任务 API 无设备表/无跨端同步；`upload_tasks` 无 `result_track_id`/`duplicate_of_track_id` FK（按设计）；`upload_settings` 只有单行无删除 API（显式设置失效由 C 报 UPLOAD_DIR_UNAVAILABLE）。
- **给后续任务**：精确签名、状态机错误码、UploadPlatform 合同、测试 fake 用法与 B/C/D/WB 交接见 `services/pc_core/README.md` PC9-A 章；C 正常完成路径必须用 `ingestUploadedFile(uploadTaskId: ...)` 以保证入库与置 completed 同事务；WB 需接续扫描版本维护并在写回事务内 `+1`。

## 5. 本轮文件清单

- 修改：`services/pc_core/lib/src/library/app_database.dart`、`app_database.g.dart`、`library_store.dart`、`models.dart`、`lib/pc_core.dart`、`test/library/{schema_test.dart,migration_test.dart,library_test_utils.dart}`、`services/pc_core/README.md`。
- 新增：`services/pc_core/lib/src/upload/{upload_models.dart,upload_platform.dart,upload_store.dart,upload_dir_validation.dart}`；`services/pc_core/test/upload/{upload_test_utils.dart,upload_dir_validation_test.dart,upload_settings_test.dart,upload_task_store_test.dart,ingest_upload_test.dart,upload_scan_test.dart}`；本证据文件。
- 未改：`apps/pc/**`、`native/rust_core/**`、`services/pc_core/lib/src/server.dart`（及 config/media/pairing/range）、`packages/pm_contract/**`、开发记录/计划/根 README。
- 临时目录：初次实现期间曾用 `D:/pc9a-tmp`（经 TEMP/TMP，已清理）；QA 修订后上传目录校验相关夹具改用包内 `.dart_tool/pm_test_tmp`（`safeTestTempBase()`/`createSafeTestTempDirectory()`，可设 `PM_TEST_TMP` 覆盖）并在测试结束删除，系统 TEMP 保持默认 `C:\Users\84574\AppData\Local\Temp` 未修改；不涉及真实曲库。
