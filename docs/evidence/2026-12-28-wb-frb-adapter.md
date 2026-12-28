# 2026-12-28 WB FRB 适配器（Dart TagWritePlatform + 真实集成测试）证据

> 任务：task-28（WB FRB 适配器：Dart `TagWritePlatform` 实现、真实 Windows 集成测试、README/证据）
> 工作目录：`E:\AI内容\GitHub项目\personal-music`；未 git commit/push。
> 开始时 HEAD=`b7f736a`；期间 WB-A 提交为 `daa25fd`（pc_core 465 tests），本任务以提交后的 pc_core 接口/模型与已提交的 FRB 生成绑定（`1578937`、`329fe64`）为准，最终验证在 `daa25fd` 上执行。
> 结论：新增 `apps/pc/lib/tag_write/tag_write_platform_frb.dart` 与 `apps/pc/integration_test/tag_write_platform_frb_test.dart`。真实 Rust/FRB Windows 集成 **7 passed**（约 1 s 测试 + 17.0 s 构建），`upload_platform_frb_test` **6 passed**、`audio_bridge_smoke_test` **1 passed** 回归通过；`flutter analyze --no-pub` **0 issues**、`dart format --output=none --set-exit-if-changed lib test integration_test` **0 changed（102 files）**、`flutter test --no-pub` **61 passed**。未改 `services/pc_core`、`native/rust_core`、Rust/FRB 生成绑定、其他文档，未接触真实曲库，夹具只读。

## 1. 交付文件与边界

| 文件 | 状态 | 说明 |
| --- | --- | --- |
| `apps/pc/lib/tag_write/tag_write_platform_frb.dart` | 新增（320 行） | `const FrbTagWritePlatform implements TagWritePlatform`；9 个平台方法 + 结构化错误/安全 message + 意外 FRB 异常兜底 |
| `apps/pc/integration_test/tag_write_platform_frb_test.dart` | 新增（1338 行，7 个 `testWidgets`） | 真实 Rust/FRB + 真实临时文件；复制仓库 5 格式夹具；GBK 可疑 MP3 即时构造；真实临时 SQLite/封面目录 + `LibraryStore` + `TagWriteService` 端到端 |
| `apps/pc/README.md` | 修改（+9 行） | 新增 WB FRB 平台适配器映射/注入/限制、测试命令、本次实测计数与限制条目 |
| `docs/evidence/2026-12-28-wb-frb-adapter.md` | 新增 | 本证据 |

未修改：`services/pc_core/**`（含 WB-A 代码与测试）、`native/rust_core/**`、`apps/pc/rust/**`、`apps/pc/lib/src/rust/**`（FRB 生成绑定）、`apps/pc/pubspec.yaml`、`apps/pc/lib/main.dart`/`home_shell.dart`、其他开发/设计文档、真实曲库/音乐文件。未执行任何 git 写操作。
任务期间工作树存在并行任务（WB-D HTTP/App3 后端）对 `packages/pm_contract/**`、`services/pc_core/lib/src/server.dart`、`docs/开发记录/README.md` 的未提交修改，非本任务改动。

## 2. 适配器实现：pc_core 方法 → FRB API/DTO

`lib/tag_write/tag_write_platform_frb.dart` 导入生成的 `src/rust/api/tag_write.dart`（前缀 `frb_tag`）与 `src/rust/api/fs_ops.dart`（前缀 `frb_fs`），匿名映射到 pc_core 的 `TagCapabilities`/`TagWriteTempResult`/`TagReplaceOutcome`/`DirProbe`/`FileIdentity`。

| `TagWritePlatform` 方法 | FRB 调用 | DTO/语义映射 |
| --- | --- | --- |
| `capabilities(path)` | `frb_tag.tagCapabilities(path:)` | `TagCapabilitiesResult.value` (`TagCapabilitiesDto`) → `TagCapabilities(readable, writable, playable, format, reason, encodingStatus, encodingSuspiciousFrames, coverWritable, coverReason, fields)` 逐字段（编码报告在 FRB DTO 中已平铺）；`fields` 复制为不可变 List。`error` → 平台异常；`value==null && error==null` → `FS_ERROR` 平台异常。不写文件。 |
| `writeTemp(sourcePath,tempPath,changes,cover)` | `frb_tag.tagWriteTemp(source:,temp:,changes:,cover:)` | `TagChangesInput(changedFields: changes.changes.keys, title/artist/album/genre/year/trackNumber: changes.changes[key])`：列出且值非 null=设置、列出且 null=清除、未列出=不改；`CoverInput(action: cover.action.name, path: cover.coverJpegPath)`（`keep/remove` 的 path 为 null，`set` 传暂存 JPEG 路径）。`WriteTempDto` → `TagWriteTempResult(writtenSha256, sizeBytes: BigInt.toInt(), format, changedFields, coverAction)`。`error` → 平台异常；`value==null` → `FS_ERROR` 平台异常。 |
| `readWrittenCover(path)` | `frb_tag.readWrittenCover(path:)` | `bytes` 直接返回 `Uint8List?`（`bytes=null,error=null` 表示无封面）；`error` → 平台异常。 |
| `sha256File(path)` | `frb_fs.sha256File(path:)` | `FsSha256Result.sha256` 小写化并校验 `^[0-9a-f]{64}$`，不合法/缺失 → `FS_ERROR`；`error` → fs 映射（见 §3）。 |
| `fileIdentity(path)` | `frb_fs.fileIdentity(path:)` | 返回 `FsFileIdentity?`；null（缺失/拒绝/不支持文件系统）→ null；`volumeSerialHex/fileIdHex` 小写化并校验 16/32 hex（`FileIdentity.isWellFormed`），不良构 → null。 |
| `freeBytes(path)` | `frb_fs.freeBytes(path:)` | 在 `error.kind == 'notFound'` 时用 `p.dirname` 向父目录回溯到最近存在祖先（与 `FrbUploadPlatform` 相同），其他错误直接映射抛出；`freeBytes==null` → `FS_ERROR`；`BigInt.toInt()`。 |
| `probeDirectory(path)` | `frb_fs.probeDirectory(path:)` | `FsProbeResult.probe` (`FsDirProbe`) → `DirProbe(canonicalPath, driveKind, freeBytes: BigInt.toInt(), isReparsePoint)`；`driveKind` 仅 `fixed/removable/remote` 保留，`ramdisk/cdrom/unknown` → `unknown`；`probe==null` 或 canonical 空 → `FS_ERROR`；`error` → fs 映射。 |
| `replaceTarget(target,temp,backup)` | `frb_tag.tagReplace(target:,temp:,backup:)` | `error` 非空 → 平台异常（保留 code/message/osCode）；否则 `outcome` (`FsReplaceOutcome`) → `TagReplaceOutcome(succeeded, win32Code, hresult)`（失败仍返回值，不抛）；`outcome==null && error==null` → `REPLACE_FAILED` 平台异常。返回值只作诊断。 |
| `rollback(backup,target)` | `frb_tag.tagRollback(backup:,target:)` | `error` 非空 → 平台异常；`ok==true` → true；`ok==false` 且无 error → `FS_ERROR` 平台异常。 |

## 3. 错误映射与安全

- **业务错误**：`TagWriteErrorInfo{code,message,osCode?}` → `TagWritePlatformException(code, message: safeMessage, osCode)`；空 `code` 回退 `FS_ERROR`。原生码（`TRACK_MISSING/UNSUPPORTED_FORMAT/FORMAT_NOT_WRITABLE/ENCODING_SUSPECTED/ENCODING_UNVERIFIED/INVALID_FIELDS/COVER_INVALID/COVER_TOO_LARGE/UNSUPPORTED_COVER/ALREADY_EXISTS/INVALID_PATH/COPY_FAILED/TAG_WRITE_FAILED/READBACK_MISMATCH/FSYNC_FAILED/ACCESS_DENIED/FS_ERROR`）原样保留，不吞码、不改写为别的码。
- **fs_ops 错误**：`FsErrorInfo.kind` → `notFound→TRACK_MISSING`、`permissionDenied→ACCESS_DENIED`、`sharingViolation→FILE_LOCKED`、`alreadyExists→ALREADY_EXISTS`、`crossVolume→CROSS_VOLUME`、`notDirectory|invalidInput→INVALID_PATH`、`unsupportedPlatform|other→FS_ERROR`；`osCode=win32Code`（`hresult` 不在 `TagWritePlatformException` 字段中，仅用于 replace 诊断 outcome）。
- **FS 映射命名空间说明**：与 `FrbUploadPlatform` 的 `UploadPlatformError` 不同，这里映射到 TagWrite 稳定码（例如 `notFound→TRACK_MISSING`、`notDirectory→INVALID_PATH`），供 `TagWriteService` 的 `TagWriteIoException(code)`/capability 码语义使用；两者共享同一 `frb_fs` 结果，测试对成功结果（SHA/身份/空闲字节/目录探测）做相等/一致断言。
- **message 安全**：`_safeMessage` 先 trim；空 → 错误码；若含 `/`、`\`、NUL 或盘符前缀（如 `D:\`，正则 `(^|[\s"'\[(\[])[A-Za-z]:`）则回退为稳定错误码（不回显原生 message）。适配器从不拼接路径/标签值/封面字节。
- **不抛裸 FRB 异常**：每个方法包在 `_guard` 中——`TagWritePlatformException` 原样 rethrow；其他 FRB/运行时异常（序列化、初始化、原生 panic 等）统一转为 `TagWritePlatformException(FS_ERROR, message: 'native tag operation failed')`。因此已覆盖的预期失败与未预期传输失败都不会以裸 FRB 异常进入 pc_core。

## 4. 集成测试（`integration_test/tag_write_platform_frb_test.dart`，7 项）

环境：Windows（Flutter 3.50.4 / Dart 3.14.4 / FRB 2.13.0 / Rust 1.101.0 MSVC）；`setUpAll` 调 `RustLib.init()`。临时目录优先 `PM_WB_FRB_TEST_TMP`，其次 `D:\toolchains\cache\pm9-frb-test-tmp`、`D:\pc9-frb-test-tmp`，不可写时回退 `<cwd>/build/pm-test-tmp`；每个测试 `addTearDown` 递归删除自己的临时目录，服务级用例在 `finally` 先关闭 `LibraryStore` 再清理。仓库夹具仅只读复制，5 个夹具复制件的 SHA-256 与 `fixtures/audio/manifest.json` 一致。

| # | 用例 | 覆盖点 |
| --- | --- | --- |
| 1 | `FRB capabilities: five writable formats and unsupported .ogg` | 复制 mp3/flac/wav/ape/opus 五种夹具到临时目录：`capabilities` 的 readable/writable/playable、format、reason=null、encodingStatus=`clean`、encodingSuspiciousFrames=0、coverWritable=true、coverReason=null、fields=六白名单；与原始 `frb_tag.tagCapabilities` DTO 逐字段对照；`sha256File` 等于 manifest 摘要。Opus 字节复制为 `.ogg`：readable=true、writable=false、playable=false、format=`opus`、reason/coverReason=`UNSUPPORTED_FORMAT`、fields=[]。 |
| 2 | `FRB capabilities: missing path mapping and GBK-suspected MP3 read-only gate` | 缺失路径 → `TagWritePlatformException(TRACK_MISSING)`，message 对照原始 FRB 且不含临时目录/路径/分隔符/盘符，osCode 与原始一致；目录路径同样 `TRACK_MISSING`。由 `tone_44100_stereo.mp3` 剥 ID3v2 + 拼 ID3v2.3 `TIT2`（编码 0 + GBK `D6 D0 CE C4`）即时构造 GBK 可疑 MP3：readable/playable=true、writable=false、format=`mp3`、reason=`ENCODING_SUSPECTED`、encodingStatus=`suspected_gbk`、suspiciousFrames≥1、coverWritable=false、coverReason=`ENCODING_SUSPECTED`、fields=[]；原始 FRB 对照；空 changes+keep 与 `set` 封面的 `writeTemp` 都返回 `ENCODING_SUSPECTED`，不产生 temp、源哈希不变，message 安全。 |
| 3 | `FRB writeTemp: Chinese text, clear and preserved fields across five formats` | 五格式逐个：乱序输入六字段 → `TagWriteTempResult.changedFields` 为 canonical 顺序、format、coverAction=`keep`、`sizeBytes`=实际长度、`writtenSha256` 为 64 位小写 hex 且等于 `sha256File(temp)`、源哈希不变；`audioReadMetadata` 读回中文/emoji 六字段、无封面。以第一次写出的 temp 为源再次 `writeTemp`（title 设置、artist=null 清除，album/genre/year/trackNumber 不改）：`changedFields=[title,artist]`，源 temp 哈希不变，读回 title=新值、artist=null、其余保留。 |
| 4 | `FRB writeTemp: cover keep/set/remove, readWrittenCover and error mapping` | 从只读 `native/rust_core/tests/fixtures/tagged_cover.flac` 取嵌入 JPEG 作封面输入（另取 `tagged_cover.mp3` 的 PNG 验证 `UNSUPPORTED_COVER`）。mp3 副本：`set` → `readWrittenCover` 与 `audioReadMetadata.coverBytes` 均等于输入 JPEG 字节/SHA，coverMime=`image/jpeg`，原始 FRB 字节一致；`keep` 再次文本写入后封面保持；`remove`（空 changes）→ `readWrittenCover=null`（原始 FRB bytes=null,error=null）、metadata 无封面、文本保留。错误映射：未知字段（原始 FRB 同 code/message 对照）、空白 title → `INVALID_FIELDS`；已存在 temp → `ALREADY_EXISTS` 且哨兵内容不变；缺失源 → `TRACK_MISSING`；缺失封面路径 → `COVER_INVALID`；PNG 封面 → `UNSUPPORTED_COVER`；均不产生 temp、源哈希不变、message 安全。 |
| 5 | `FRB replaceTarget and rollback: diagnostics, backup hashes, failure mapping` | 写 temp 后 `replaceTarget(target,temp,backup)`：`succeeded=true`、`win32Code/hresult=null`；temp 被消耗、backup=原始哈希、target=written 哈希、backup 身份=原身份、读回 title=新值；`rollback(backup,target)` → true，backup 消失、target 字节/哈希/身份恢复为原始、读回无 title。缺失 target 的 replace 返回失败 outcome（succeeded=false、win32Code∈{2,3}、hresult 以 `0x` 开头），源 temp 保留、backup 不产生，原始 FRB outcome 对照一致。缺失 backup 的 rollback 抛平台异常（code/osCode/message 与原始 `tagRollback` error 一致），target 不变、无 backup 产生。 |
| 6 | `FRB fs helpers: sha256File, fileIdentity, freeBytes and probeDirectory parity` | `sha256File('abc')`=已知摘要并与 `FrbUploadPlatform` 一致；复制 flac 哈希=manifest；缺失路径：身份 null、哈希抛 `TRACK_MISSING`（osCode 2/3，message 安全）、`FrbUploadPlatform` 抛 `notFound`。`fileIdentity` 对文件/目录均非空、16/32 小写 hex、与 `FrbUploadPlatform` 相等。`freeBytes` 对存在目录和未创建后代均可、与 `FrbUploadPlatform` 差值 <64 MiB；NUL 路径 → `INVALID_PATH`（osCode=null，两适配器一致）。`probeDirectory`：canonical 与上传适配器相等、`p.isAbsolute`、driveKind=`fixed`、freeBytes>0、isReparsePoint=false、原始 `probeDirectory` 对照；缺失目录 → `TRACK_MISSING`（2/3）；普通文件 → `INVALID_PATH`（267）；NUL → `INVALID_PATH`（null）；message 安全。 |
| 7 | `TagWriteService end-to-end with FrbTagWritePlatform: snapshot, apply, replay, 412, recover` | 真实 `LibraryStore.open`（临时 SQLite + 封面缓存目录 + `FrbUploadPlatform`）；复制 `tone_44100_stereo.mp3` 为 `album/song.mp3` 与 `tone_44100_stereo.flac` 为 `aaa.flac`，`addRoot`+`rescanRoot(readAudioMetadataWithFrb)`（2 首、0 error、标题回退 `song`/`aaa`、version=1）。`TagWriteService(store, platform: const FrbTagWritePlatform(), coverStageDir)` + `recover()`；`editSnapshot` 校验 version/fields/capabilities(mp3 可写六字段)。`stageCover` 用 `tagged_cover.mp3` 的 PNG 作为输入 → 规范化 JPEG（mime=`image/jpeg`、暂存文件以 FF D8 FF 开头/FF D9 结尾、SHA=stage.sha256）。`apply`（set 六字段+封面）→ replayed=false、version=2、snapshot 字段与 coverSha256=stage.sha256；独立 `readAudioMetadataWithFrb` 读回六字段与封面 SHA；DB：`metadataVersion=2`、`contentSha256`=实时文件 SHA、`volumeSerialHex/fileIdHex`=实时 `fileIdentity`、字段/title/coverRelPath=`<sha>.jpg`/coverMime/coverSha256/fileSize/isMissing=false；封面缓存原图存在且 SHA 一致；按 title 排序为 [`aaa`,`中文标题 🎵`]，search 命中中文标题/中文艺术家/端到端专辑。同一 requestId 重放 → replayed=true、version=2、文件哈希/DB 不变。旧 baseVersion=1 新 requestId → `StaleVersionException`（current.version=2、字段/封面为最新），文件/DB 不变。第二次 `apply`（title/artist/genre=null，cover keep，version 2→3）：文件读回 title/artist/genre=null、album/year/track 保留、封面保持；DB title 回退 `song`、artist/genre=null、search 不再命中中文艺术家、排序回到 [`aaa`,`song`]、cover 缓存仍在；contentSha/identity 更新。再 `recover()` 幂等（version=3、文件哈希不变），所有 job 为终态、`cover_stages` 为空。 |

计数：**7 passed / 0 failed / 0 skipped**（无 opt-in skip）。首轮调试后最终两次全通过（一次在 WB-A 提交前的工作树，一次在 `daa25fd` 上重跑）。注意：测试中第二次写以第一次写出的 temp 为源，因此测试 temp 文件保留允许的音频扩展名；原生按**源文件扩展名**判定格式，而 `TagWriteService` 总是以原目标（带正确扩展名）为 source、temp 名为 `.pm-writeback-<jobId>.tmp`，不受影响。

## 5. 验证命令、计数与耗时（本机 2026-12-28）

环境加载：`powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; ..."`；集成测试从 `P:\apps\pc`（subst 指向仓库根）运行。

| 命令（工作目录） | 退出码 | 结果 |
| --- | --- | --- |
| `dart format --output=none --set-exit-if-changed lib test integration_test`（`P:\apps\pc`） | 0 | `Formatted 102 files (0 changed) in 0.82 seconds`；未重排任何既有文件（本任务新文件已先行格式化） |
| `flutter analyze --no-pub`（`P:\apps\pc`） | 0 | `No issues found! (ran in 2.5s)` |
| `flutter test --no-pub`（`P:\apps\pc`） | 0 | **61 passed**（约 9 s；既有 unit 全部保留，无新增单测） |
| `flutter test integration_test\tag_write_platform_frb_test.dart -d windows --no-pub`（`P:\apps\pc`） | 0 | **7 passed**；最终重跑：构建 17.0 s + 测试约 1 s；首轮通过时构建 17.1 s；共两次通过 |
| `flutter test integration_test\upload_platform_frb_test.dart -d windows --no-pub`（`P:\apps\pc`） | 0 | **6 passed**（构建 15.5 s + 测试约 1 s）；打印 `FRB_CROSS_VOLUME=not_executed (unwritable: ... os error 5)`（既有跨卷子用例因沙箱不可写 D:/E: 跳过并显式记录；非本任务新增） |
| `flutter test integration_test\audio_bridge_smoke_test.dart -d windows --no-pub`（`P:\apps\pc`） | 0 | **1 passed**（构建 19.9 s + 测试约 1 s） |
| `dart test test\tags -r compact`（`services\pc_core`，只读复核 WB-A） | 0 | **106 passed**（约 3 s；`daa25fd` 提交后重跑通过；本任务未改 pc_core） |

临时目录/跨卷/skip 说明：
- `setUpAll` 打印 `WB_FRB_TEST_DRIVES=D:true E:true`；但 Windows 测试 app 在沙箱中为 Low 完整性，写 `D:\toolchains\cache\pm9-frb-test-tmp`/`D:\pc9-frb-test-tmp` 报 os error 5，因此本机实际落在 **`P:\apps\pc\build\pm-test-tmp\pm-wb-frb-*`**（`WB_FRB_TEST_TMP_ROOT=...` 打印可核对）。新测试无 skip；每个临时目录由 `addTearDown`（服务级用例另加 `finally` 关闭 store）递归删除，结束后检查 `pm-test-tmp` 下无 `pm-wb-frb-*` 残留，`D:\toolchains\cache\pm9-frb-test-tmp` 无测试残留。任务说明的 "D:/项目 build 临时目录" 两处均支持，本机因沙箱采用后者；可用 `PM_WB_FRB_TEST_TMP` 指定其他可写基目录。
- 未使用/未修改真实曲库与真实音乐文件；`fixtures/audio` 5 个夹具及 `native/rust_core/tests/fixtures/tagged_cover.{mp3,flac}` 仅只读（复制或读取封面字节），任务后复核 5 个夹具 SHA-256 仍与 manifest 一致。
- 并行干扰记录：首次跑 `upload_platform_frb_test.dart` 回归时，Windows 构建失败（`packages/pm_contract/lib/src/tag_edit.dart` 缺失，原因来自并行 WB-D 对 `packages/pm_contract.dart` 的中间状态），未改任何代码；等待其 `src/tag_edit.dart` 出现后重试，`upload_platform_frb_test`、`audio_bridge_smoke_test` 与新测试最终重跑均通过。WB-A 在任务开始时为未提交工作树（task-26 已完成），期间提交为 `daa25fd`；本任务未遇 pc_core 侧编译错误。

## 6. 已验证 / 未验证与限制

已验证：
- 五格式 capabilities 全字段（含 `coverWritable/coverReason/fields/encoding*`）与 `.ogg` 只读；缺失路径/目录的错误映射与安全 message。
- GBK 可疑 MP3（即时构造）→ `ENCODING_SUSPECTED` 只读、`coverWritable=false`、`fields=[]`；空写/封面写都被拒且不产生 temp、源不变。
- `TagFieldChanges` 三态→`TagChangesInput` 的乱序输入、canonical `changedFields`、中文/emoji 设置、null 清除、未改字段保留；五格式写后读回。
- 封面 Keep/Set/Remove 与 `readWrittenCover`（字节/null）及独立 metadata 读回；PNG/缺失封面/非法字段/空白字段/已存在 temp/缺失源等错误码映射、原始 FRB 一致性、无 temp/源不变/无路径泄漏。
- `replaceTarget` 成功/失败诊断（不抛）、备份哈希/身份、`rollback` 字节/身份恢复、缺失 backup 错误映射与原始 FRB 一致。
- `sha256File/fileIdentity/freeBytes/probeDirectory` 与 `FrbUploadPlatform` 的成功结果一致性、缺失/NUL/文件系统错误映射、64 hex 校验、身份小写 16/32 hex、空闲字节回溯。
- 真实 `LibraryStore`（文件 SQLite+封面缓存）+ `FrbTagWritePlatform` + `TagWriteService` 的 editSnapshot→stageCover(PNG→JPEG)→apply(set 文本+封面)→独立读回→DB metadata_version/content hash/身份/排序/search_text/封面缓存→幂等重放→412→再次 apply(清除+Keep 封面)→recover 端到端。

未验证 / 限制：
- **环境/夹具**：只在本机 Windows/NTFS + 1.5 s 合成夹具 + 临时目录验证；D:/E: 临时目录在测试 app 沙箱不可写（os error 5），未在 D: 路径实际运行；未用真实曲库/真实长音频/真实第三方标签文件；GBK 夹具为测试内构造，不代表所有遗留编码（其余编码由 WB-B Rust 单测/集成交付，本次未重新构造）。
- **未测边界**：大于 5 MiB 封面经 FRB 传输、真实 ACL/只读属性/共享占用/磁盘满/跨卷 replace、长路径/扩展长度前缀、网络卷/可移动盘、并发写/多窗口/多进程；未做进程强杀恢复（服务级只测 recover 幂等与已提交任务，崩溃点恢复由 WB-A 假平台测试覆盖，真实进程 kill 未验证）。
- **服务级端到端仅 mp3**：Set/Keep/clear、重放、412、recover 已测；未把五格式逐一经 `TagWriteService.apply` 跑一遍（五格式原生写回由 WB-B 与本文件平台级测试覆盖）；未测服务级 507/磁盘满、文件被外部改写、跨卷、失败回滚（WB-A 假平台测试覆盖，真实实现仅平台级 replace/rollback 成功/失败分支已验证）。
- **未触发分支**：`value/outcome` 与 `error` 同时缺失、带路径/盘符/NUL 的恶意原生 message、FRB 传输中断/序列化失败、sha 摘要畸形、identity 畸形 hex 等防御分支无法用当前 Rust 行为直接触发（代码存在，走 `_guard`/固定文案/返回 null）；message 安全测试断言的是真实错误场景下 message 不含路径/分隔符/盘符/NUL，未对 `_safeMessage` 回退分支做白盒单测。
- **未接线**：`main.dart`/`home_shell.dart`、HTTP 路由、设置/编辑 UI 均未注入或调用 `FrbTagWritePlatform`/`TagWriteService`；WB-C（HTTP）与 WB-D（编辑 UI）接入后才能真正使用；本任务未改 Rust/FRB 绑定或生成 API，未新增 codegen/依赖。
- `replaceTarget/rollback` 的 Win32 返回值只作诊断，服务继续独立重读目标/备份哈希与身份；适配器不做路径边界/同卷/备份存在性等业务校验（由 `TagWriteService` 负责）。适配器不做字段/封面内容校验（除透传 FRB 输入），全部交给 native 与服务的白名单/归一化。

## 7. 给 WB-C / WB-D / 后续 UI 的接入说明

1. **构造与注入（WB-C/主壳）**：`await RustLib.init()` 后，在 `LibraryStore.open(...)` 完成之后创建一个 `TagWriteService`：
   ```dart
   final tagWriteService = TagWriteService(
     store: store,
     platform: const FrbTagWritePlatform(),
     coverStageDir: p.join(dataDir, 'cover_stage'), // 应用数据目录，不属于曲库
   );
   await tagWriteService.recover(); // 启动时先恢复未决 job/过期 stage，再扫描/接 HTTP
   ```
   `FrbTagWritePlatform` 无状态、const 可共享；它只实现 `TagWritePlatform`，**不要**把它当作 `UploadPlatform` 传给 `LibraryStore.open` 的 `uploadPlatform` 参数（两套接口独立）。
2. **唯一写入口**：HTTP/UI 不得直接调用生成 FRB API 写标签或绕过服务改 `tracks` 列；所有标签/封面写入走 `TagWriteService.editSnapshot/stageCover/apply/recover/cleanupCoverStages`，由服务持 `LibraryStore` 写队列、journal 与文件哈希/身份复核。`recover()` 放在服务启动（打开 store 后）且避免与应用 `apply` 并发（它自身走 store 写队列；启动恢复完成后即可）。
3. **HTTP（WB-C）**：用服务异常映射 HTTP（`StaleVersionException`→412 带 `current`；`TagWriteValidationException`→422/413/415；`CoverStageExpiredException`→410；`TagWriteConflictException`→409；`TagWriteNotFoundException`→404；`TagWriteIoException`→507/500，详见 `services/pc_core/README.md` WB-A 章节）。适配器保留的稳定码（`ENCODING_SUSPECTED/ACCESS_DENIED/FILE_LOCKED/...`）会出现在服务异常 `code`/`reason` 中，不要按 message 文本分支。请求体中的 `requestId`/`If-Match`/`baseVersion` 语义由服务/HTTP 层负责；重放同 requestId 由服务指纹校验，适配器无状态。
4. **编辑 UI（WB-D）**：先 `editSnapshot` 获取 capability/元数据版本；封面 Set 先 `stageCover(bytes, contentType)` 拿 `stageId/sha256`，再 `apply(TagWriteRequest(coverAction: set, coverStageId: stageId, ...))`；Keep/Remove 不带 stageId。成功后用返回 snapshot 或重拉列表/专辑/搜索刷新；412 更新快照提示重载；409 `TRACK_CHANGED_EXTERNALLY` 提示重扫；`NOT_WRITABLE` 按 `reason` 显示只读/编码可疑；失败保留草稿，不要复用失败 requestId 自动重试。UI 不直接展示异常 message 中的路径（本适配器已保证不含路径，message 可作技术日志；用户文案建议按 code 映射）。
5. **后续 UI/启动接线**：在 `HomeShell`（或新的标签编辑控制器）持有唯一 `TagWriteService` 并注入设置/编辑页；启动时在 store 就绪后调用 `recover()`，失败要可重试且不阻塞播放/扫描（参考现有 `UploadRecoveryController` 模式）；`main.dart` 传入平台可通过 widget 参数默认构造，测试注入 fake `TagWritePlatform` 保持可测。
6. **限制备忘**：当前标签编辑仅支持六白名单字段（title/artist/album/genre/year/trackNumber）+ 封面 Keep/Set/Remove；GBK/不可验证编码整首只读；无显式转码、无 lyrics/albumArtist/discNumber 写回；`TagWriteService` 全局串行且每次写回多次流式 SHA，大库/大文件性能未测；`editSnapshot` 不持锁；恢复只由启动/显式 `recover()` 触发，无后台定时器。

## 8. 复现命令

```powershell
# 仓库根目录
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter analyze --no-pub"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; dart format --output=none --set-exit-if-changed lib test integration_test"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter test --no-pub"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter test integration_test\tag_write_platform_frb_test.dart -d windows --no-pub"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter test integration_test\upload_platform_frb_test.dart -d windows --no-pub"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter test integration_test\audio_bridge_smoke_test.dart -d windows --no-pub"
# 只读复核 WB-A（不修改 pc_core）
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location services\pc_core; dart test test\tags -r compact"
```

- 可选：`$env:PM_WB_FRB_TEST_TMP='D:\some-writable-dir'` 覆盖新集成测试临时基目录；未设置时按 `D:\toolchains\cache\pm9-frb-test-tmp`→`D:\pc9-frb-test-tmp`→`<P:\apps\pc>\build\pm-test-tmp` 依次尝试。
- 未运行：全量 `flutter test integration_test -d windows`（约 9–10 分钟）、Rust `cargo test`、真实曲库；由 lead 合并后统一复跑。
