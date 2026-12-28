# PC9 FRB 桥接适配证据（fs_ops / upload_probe / sha256 → UploadPlatform，2026-12-28）

> **状态**：PC9-B 的 FRB/Dart 适配（共享任务 task-23）完成；Rust/FRB/Flutter 门禁与定向集成测试全绿（见 §5）。**未 git commit/push**；本任务改动均在未提交工作区。任务开始时工作区 HEAD 为 `35ae2e7`，执行期间并行任务提交了 PC9-A（`8960ce6`）与 WB-B（`f3d23cb`），本文档收尾时 HEAD 为 `f3d23cb`。
>
> 关联： [PC9-B Rust 文件原语与上传内容探测证据](2026-12-28-pc9-b-rust-ops.md) ｜ [PC9 上传设计 §6.6](../design/pc9-upload-design.md) ｜ [写回设计 §4.2/§5.6](../design/tag-writeback-design.md) ｜ [apps/pc README](../../apps/pc/README.md)。

## 0. 结论摘要

- 在 `apps/pc/rust/src/api/` 新增 `fs_ops.rs`、`upload.rs` 薄封装 `pm_audio::fs_ops`、`pm_audio::hash::sha256_file`、`pm_audio::upload_probe::inspect_upload`：可失败调用返回**结构化结果 DTO**（`kind` / `win32Code` / `hresult` / 安全 `message`）而不跨 FRB 抛异常；`move_no_replace` 的期望结果进 `outcome.status`；`u64` 在 Dart 生成 `BigInt`。
- 用 FRB 2.13.0 重新生成 `apps/pc/rust/src/frb_generated.rs`、`apps/pc/lib/src/rust/frb_generated*.dart` 与新增 `lib/src/rust/api/fs_ops.dart`、`api/upload.dart`。再次运行 codegen，6 个生成文件 SHA-256 全部不变（幂等）。
- 新增 `apps/pc/lib/upload/upload_platform_frb.dart`：`FrbUploadPlatform implements UploadPlatform`，实现 `probeDirectory`/`freeBytes`/`fileIdentity`/`sha256File`/`moveNoReplace`/`inspectUpload`/`knownMusicDirectory`；错误 kind → `UploadPlatformError` 映射、`osErrorCode=win32Code`，异常消息不含路径。
- 新增 `apps/pc/integration_test/upload_platform_frb_test.dart`（真实 Rust/FRB + 真实临时文件，测试后清理）：**6 passed**。既有 `audio_bridge_smoke_test` 冒烟回归 **1 passed**；`flutter test --no-pub` 既有 **30 passed** 不变；`flutter analyze --no-pub` 0；`apps/pc/rust cargo check --offline` 0；`cargo test --offline` **2 passed**（含包装层 D:→E: 跨卷 `PC9_FRB_CROSS_VOLUME=executed D:->E: status=crossVolume`）。
- **跨卷限制（环境）**：本机 DSH 启动的 Windows 测试 app 处于 **Low 完整性**（`whoami /groups` 显示 `Mandatory Label\Low Mandatory Level S-1-16-4096`），对 `D:\`、`E:\` 根/子目录、系统 `%TEMP%` 的写操作均 OS error 5（拒绝访问），只能写工作区（`P:\apps\pc\...`）。因此 Dart 集成测试的真实临时文件落在 `P:\apps\pc\build\pm-test-tmp`，并清理；**D:→E: 跨卷在 Flutter 集成测试中打印 `FRB_CROSS_VOLUME=not_executed (...)`（非静默通过）**，改由 `apps/pc/rust` 的 `cargo test`（Medium 完整性）在包装层实际执行 D:→E: 并断言 `crossVolume`；原生 Rust 层 PC9-B 亦已实测。
- 未改 `services/pc_core`、`native/rust_core`、`scripts`、其他文档与 `apps/pc` 既有 UI；未提交 git；未触碰真实曲库/真实音乐文件（只复制 `fixtures/audio` 夹具到临时目录）。

## 1. 改动范围

| 文件 | 类型 | 说明 |
| --- | --- | --- |
| `apps/pc/rust/src/api/fs_ops.rs` | 新增 | FRB DTO + `probe_directory`/`free_bytes`/`file_identity`/`sha256_file`/`move_no_replace`/`known_music_directory`，附带 `replace_file_with_backup`/`move_replace_validated`；含 2 个 `#[cfg(test)]` 单元测试 |
| `apps/pc/rust/src/api/upload.rs` | 新增 | FRB DTO + `inspect_upload` 薄封装 |
| `apps/pc/rust/src/api/mod.rs` | 修改 | 仅注册 `pub mod fs_ops;`、`pub mod upload;` |
| `apps/pc/rust/src/frb_generated.rs` | 重新生成 | FRB 2.13.0 codegen 产物 |
| `apps/pc/lib/src/rust/frb_generated.dart` / `.io.dart` / `.web.dart` | 重新生成 | FRB 2.13.0 codegen 产物 |
| `apps/pc/lib/src/rust/api/fs_ops.dart`、`api/upload.dart` | 新增（生成） | 生成 Dart API 与 DTO；未手改 |
| `apps/pc/lib/upload/upload_platform_frb.dart` | 新增 | `FrbUploadPlatform implements UploadPlatform` 适配器 |
| `apps/pc/integration_test/upload_platform_frb_test.dart` | 新增 | 6 项 Windows FRB 集成测试 |
| `apps/pc/README.md` | 修改 | 仅增补 PC9 FRB fs/upload 适配、注入说明、测试命令与实测计数（链接本文档） |
| `docs/evidence/2026-12-28-pc9-frb-adapter.md` | 新增 | 本文档 |

- 未改：`services/pc_core/**`（含 `upload_platform.dart` / `upload_models.dart` / `upload_dir_validation.dart`）、`native/rust_core/**`、`apps/pc/lib/main.dart`、`apps/pc/lib/home_shell.dart`、其他既有测试与文档。
- `native/rust_core` 在会话期间由并行任务 `wb-b-rust` 修改并提交（`f3d23cb`）；本任务未改该目录。中途一次 `cargo check` 曾见该目录 `tag_encoding.rs` 的 `Unavailable` dead_code 告警；最终 `cargo check --offline` 无告警。
- 工作区还有并行任务遗留的未提交改动（`docs/release/**`、`scripts/**`、`services/pc_core/README.md` 等），不是本任务改动，未触碰。
- 未做任何 git 写操作（无 add/commit/push）。

## 2. 新增 FRB API 与 DTO

### 2.1 `api::fs_ops`（`apps/pc/rust/src/api/fs_ops.rs` → `lib/src/rust/api/fs_ops.dart`）

| Rust 函数（FRB 生成 Dart） | Rust 返回 DTO | Dart 生成字段要点 |
| --- | --- | --- |
| `probe_directory(path: String)` → `probeDirectory({required String path})` | `FsProbeResult { probe: Option<FsDirProbe>, error: Option<FsErrorInfo> }` | `FsDirProbe { canonicalPath, driveKind, freeBytes: BigInt, isReparsePoint }` |
| `free_bytes(path: String)` → `freeBytes({required String path})` | `FsFreeBytesResult { free_bytes: Option<u64>, error: Option<FsErrorInfo> }` | `freeBytes: BigInt?` |
| `file_identity(path: String)` → `fileIdentity({required String path})` | `Option<FsFileIdentity>` | `FsFileIdentity? { volumeSerialHex, fileIdHex }`（缺失/拒绝/不支持均 `None`） |
| `sha256_file(path: String)` → `sha256File({required String path})` | `FsSha256Result { sha256: Option<String>, error: Option<FsErrorInfo> }` | 成功为 64 位小写 hex |
| `move_no_replace(src: String, dst: String)` → `moveNoReplace({required String src, required String dst})` | `FsMoveResult { outcome: Option<FsMoveOutcome>, error: Option<FsErrorInfo> }` | `FsMoveOutcome { status: String, osErrorCode: int? }` |
| `known_music_directory()` → `knownMusicDirectory()` | `Option<String>` | 不创建/不检查目录 |
| `replace_file_with_backup(target, replacement, backup: String)` → `replaceFileWithBackup({required target, required replacement, required backup})` | `FsReplaceResult { outcome: Option<FsReplaceOutcome>, error: Option<FsErrorInfo> }` | `FsReplaceOutcome { succeeded, win32Code: int?, hresult: String? }` |
| `move_replace_validated(backup: String, target: String)` → `moveReplaceValidated({required backup, required target})` | `FsBoolResult { ok: bool, error: Option<FsErrorInfo> }` | 回滚薄封装（调用方自行先校验） |

公共 DTO：

- `FsErrorInfo { kind: String, win32Code: Option<u32>, hresult: Option<String>, message: String }`。`kind` 取值：`notFound` / `permissionDenied` / `sharingViolation` / `alreadyExists` / `crossVolume` / `notDirectory` / `invalidInput` / `unsupportedPlatform` / `other`。
- `FsMoveOutcome.status` 取值：`moved` / `alreadyExists` / `crossVolume` / `denied` / `failed`；仅 `failed` 时 `osErrorCode = Some(win32_code)`（见 §6 限制）。
- `path` 参数均用 `String` 传入，内部 `Path::new`；未修改 `native/rust_core` 的任何类型或函数。

### 2.2 `api::upload`（`apps/pc/rust/src/api/upload.rs` → `lib/src/rust/api/upload.dart`）

| Rust 函数（Dart 生成） | 返回 DTO |
| --- | --- |
| `inspect_upload(path: String)` → `inspectUpload({required String path})` | `InspectUploadResult { inspection: Option<UploadInspection>, error: Option<UploadProbeErrorInfo> }` |

- `UploadInspection { detectedFormat: String?, extensionMatches: bool, playable: bool, tagReadable: bool, reason: String? }`（镜像 `pm_audio::upload_probe::AudioUploadInspection`；`reason` 仅在此 DTO 上，`AudioUploadInspection` 模型没有该字段）。
- `UploadProbeErrorInfo { kind: String, win32Code: Option<u32>, message: String }`；`kind`：`notFound` / `notAFile` / `permissionDenied` / `invalidInput` / `io`。
- 已存在文件总是返回 `inspection`（不可用为 `playable=false` + 稳定 `reason`）；`error` 仅用于 unreadable 路径/非普通文件。

### 2.3 设计决策

- **结果 DTO 而非抛 FRB 异常**：原生 `FsError`/`UploadProbeError` 带结构化 kind/Win32 code/hresult；`anyhow::Result` 会丢失这些字段。所有可失败函数返回 `{ value, error }` 结果 DTO，正常与错误互斥，Dart 侧据 `kind` 映射 `UploadPlatformException`。
- **路径安全**：`FsErrorInfo.message` 直接沿用 `rust_core` 的安全消息（仅操作 + base name + Win32 码/名称，绝不含目录/完整路径）；`sha256_file` 的 `io::Error` 在桥接层用 `pm_audio::logging::display_name(path)` 与 `raw_os_error()` 合成同样安全的消息（无 `hresult`）。不输出 OS 原始错误文本。
- `file_identity` 按 `UploadPlatform` 约定把任何 `FsError` 折叠为 `None`（缺失/拒绝/不支持文件系统 → Dart `null`）。
- `probe_directory`/`free_bytes` 的 `FsError` 保留 `win32_code` 与 `hresult`；`sha256_file` 无 `hresult`。
- 额外暴露 `replace_file_with_backup` / `move_replace_validated` 供后续 WB Dart 服务使用；`ReplaceFileW` 非原子、回滚不校验的语义与 PC9-B 文档一致，本次只做薄透传。
- FRB 2.13.0 生成映射：`u64` → `BigInt`（Dart）；适配器 `BigInt.toInt()`；`i32`/`u32`/`Option<u32>` → `int?`；结构体名/字段按 FRB 规则转 camelCase。

## 3. FRB codegen

- 配置文件 `apps/pc/flutter_rust_bridge.yaml` **未改**：`rust_input: crate::api`、`rust_root: rust/`、`dart_output: lib/src/rust`。
- 命令（加载 env.ps1 后，在 `apps/pc` 执行；本任务从 `P:\apps\pc` 与仓库相对路径均跑过）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location P:\apps\pc; flutter_rust_bridge_codegen generate"
```

- 版本：`flutter_rust_bridge_codegen 2.13.0`。结果：exit 0；日志有 `.fvmrc` 无 fvm 的跳过提示与 `enable_lifetime: true` hint（与既有生成一致，非错误），末尾 `Done!`。
- 生成/更新文件：`apps/pc/rust/src/frb_generated.rs`（重生成）；`apps/pc/lib/src/rust/frb_generated.dart`、`frb_generated.io.dart`、`frb_generated.web.dart`（重生成）；`apps/pc/lib/src/rust/api/fs_ops.dart`、`api/upload.dart`（新增）。既有 `api/audio.dart`、`api/metadata.dart` 未改。
- 幂等性：在 `rustfmt` 与新增 Rust 单元测试后**再次运行** codegen，6 个生成文件 SHA-256 全部一致：

| 生成文件 | SHA-256 |
| --- | --- |
| `apps/pc/rust/src/frb_generated.rs` | `F906A7180026CFD21A8298C4EA6790E4CFF19DDE96FA051BCD8B2208B2329107` |
| `apps/pc/lib/src/rust/frb_generated.dart` | `267976BB42E80394A2BB84F737255760C8E236B2ABEED16A9E5657A86659442C` |
| `apps/pc/lib/src/rust/frb_generated.io.dart` | `5136D1E75531D88758DBF3BA1E7277D44DE0CA362CB96056BA3E114CDB50CFD8` |
| `apps/pc/lib/src/rust/frb_generated.web.dart` | `47AE6C9E8850E9DE93323CFEF4EAE0FE183590F1018ED8EB9C80BAD821C1093A` |
| `apps/pc/lib/src/rust/api/fs_ops.dart` | `DE87C51FA024F38122A3B08E6B9C6EF54555E3471FC2D86321F99DAEB64BC16E` |
| `apps/pc/lib/src/rust/api/upload.dart` | `4EBE1770A389ABA0F7B859F48D1C15D5122C376F9B7DE919FA070BD3103DCFE0` |

## 4. Dart 适配器 `FrbUploadPlatform`（`apps/pc/lib/upload/upload_platform_frb.dart`）

`class FrbUploadPlatform implements UploadPlatform`（`const` 可构造，无状态；`UploadPlatform` 来自 `package:pc_core/pc_core.dart`，未改 pc_core）。生成 API 以 `frb_fs` / `frb_upload` 前缀导入，避免与 pc_core 类型重名。

### 4.1 方法映射

| `UploadPlatform` 方法 | 使用的 FRB 调用 | 适配行为 |
| --- | --- | --- |
| `Future<DirProbe> probeDirectory(String path)` | `frb_fs.probeDirectory(path: path)` | `error` → 抛 `UploadPlatformException`；返回 `DirProbe(canonicalPath, driveKind, freeBytes: BigInt.toInt(), isReparsePoint)`；`driveKind`：`fixed`→`fixed`、`removable`→`removable`、`remote`→`remote`、`ramdisk`/`cdrom`/`unknown`/其它→`unknown`；`probe` 为空或 canonical 为空 → `ioError` |
| `Future<int> freeBytes(String path)` | `frb_fs.freeBytes(path: path)` | 成功 `BigInt.toInt()`；若 `error.kind == notFound` 则沿 `p.dirname` 回溯到最近存在祖先重试，到根仍失败抛原始 `notFound`；其它错误直接抛；`freeBytes` 缺失 → `ioError` |
| `Future<FileIdentity?> fileIdentity(String path)` | `frb_fs.fileIdentity(path: path)` | Rust `None` → `null`；否则转小写并 `isWellFormed`（16/32 hex）校验，不合法也返回 `null`（不抛） |
| `Future<String> sha256File(String path)` | `frb_fs.sha256File(path: path)` | `error` → 抛异常；结果小写化并要求 `^[0-9a-f]{64}$`，否则 `ioError`；失败抛 `UploadPlatformException` |
| `Future<MoveNoReplaceResult> moveNoReplace(String srcPath, String dstPath)` | `frb_fs.moveNoReplace(src: srcPath, dst: dstPath)` | `error`（仅输入被拒/非 Windows）→ 抛异常；`outcome` 为空 → `ioError`；`status`：`moved`→`MoveNoReplaceResult.moved()`、`alreadyExists`→`.alreadyExists()`、`crossVolume`→`.crossVolume()`、`denied`→`MoveNoReplaceStatus.denied`（附带可能为 null 的 `osErrorCode`）、`failed`→`MoveNoReplaceResult.failed(osErrorCode ?? 0)`；未知 status→`failed(code ?? 0)` |
| `Future<AudioUploadInspection> inspectUpload(String path)` | `frb_upload.inspectUpload(path: path)` | `error` → 抛异常（映射见 4.2）；返回 `AudioUploadInspection(detectedFormat, extensionMatches, playable, tagsReadable: tagReadable)`；**丢弃 `reason`**（模型无字段；生成 DTO 仍可读） |
| `Future<String?> knownMusicDirectory()` | `frb_fs.knownMusicDirectory()` | `null` → `null`；trim 后空串 → `null` |

- 期望的 Win32 改名结果不抛出（`moved`/`alreadyExists`/`crossVolume`/`denied`/`failed` 全部从 `Future<MoveNoReplaceResult>` 返回）。
- 所有方法保持 `Future` 接口；FRB 调用本身在 Rust 侧异步执行（非 `#[frb(sync)]`）。

### 4.2 错误映射

`FsErrorInfo.kind` → `UploadPlatformError`（`osErrorCode = win32Code`；`message` 透传安全消息后经 `_safeMessage` 兜底）：

| Rust `FsErrorKind`/`kind` | Dart `UploadPlatformError` |
| --- | --- |
| `notFound` | `notFound` |
| `notDirectory` | `notDirectory` |
| `permissionDenied` / `sharingViolation` | `noPermission` |
| `invalidInput` | `invalidPath` |
| `unsupportedPlatform` | `unsupported` |
| `alreadyExists` / `crossVolume` / `other` / 未知 | `ioError` |

`UploadProbeErrorInfo.kind` → `UploadPlatformError`（`osErrorCode = win32Code`）：

| `UploadProbeErrorKind`/`kind` | Dart `UploadPlatformError` |
| --- | --- |
| `notFound` | `notFound` |
| `notAFile` | `ioError`（路径存在但不是普通文件，如目录） |
| `permissionDenied` | `noPermission` |
| `invalidInput` | `invalidPath` |
| `io` / 未知 | `ioError` |

`FsMoveOutcome.status` → `MoveNoReplaceStatus`：`moved`→`moved`，`alreadyExists`→`alreadyExists`，`crossVolume`→`crossVolume`，`denied`→`denied`，`failed`→`failed`（带 `osErrorCode`），未知→`failed`（带 `osErrorCode` 或 0）。

**消息安全**：Rust 消息本来就只含操作 + base name + OS 码；适配器不拼任何路径。`_safeMessage(raw, fallback)` 额外做防御：若消息含 `/`、`\` 或匹配 `[A-Za-z]:[\\/]`，则回退为稳定错误 kind（如 `notFound`），避免任何目录信息跨到 Dart 异常。测试断言异常消息不含临时目录/base 路径。

### 4.3 注入说明

- 不修改 `services/pc_core`；`LibraryStore.open` / `openInMemory` 已接受 `UploadPlatform? uploadPlatform`（上传 API 也有 `platform:` 参数）。在应用组合根注入：

```dart
final store = await LibraryStore.open(
  databasePath: p.join(dir.path, 'library.sqlite'),
  coverCacheDir: covers.path,
  uploadPlatform: const FrbUploadPlatform(),
);
```

- **本任务未修改 `apps/pc/lib/main.dart` / `home_shell.dart`**：当前主壳的 `LibraryStore.open(...)` 尚未传 `uploadPlatform`；PC9 集成接线（上传服务/界面）时按上面方式注入。`pc_core` 在未注入时上传相关方法按自身约定失败/不可用，不影响既有曲库/播放功能。

## 5. 测试与证据

### 5.1 环境与临时目录

- 仓库：`E:\AI内容\GitHub项目\personal-music`（`P:` 为其 subst，`P:\apps\pc` 运行集成测试）；`D:`、`E:` 盘均存在，`PM_CARGOKIT_TARGET_DIR=D:\pc-cargokit`。
- 命令均以 `powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; ..."` 加载工具链。
- **沙箱实测**：`flutter test integration_test ... -d windows` 启动的 Windows 测试 app 处于 Low 完整性（测试内 `whoami /groups` 显示 `Mandatory Label\Low Mandatory Level S-1-16-4096`）；对 `D:\`、`D:\toolchains\cache\...`、`E:\`、系统 `C:\Users\<user>\AppData\Local\Temp` 的 `createTemp`/`create`/写文件均报 `PathAccessException ... OS Error 拒绝访问。 errno = 5`；`P:\apps\pc` 与 `P:\apps\pc\build\pm-test-tmp` 可写。该诊断用的临时测试文件已删除。
- 因此集成测试 `_createTempDir` 的顺序为：`PM_PC9_FRB_TEST_TMP`（可选覆盖）→ `D:\toolchains\cache\pm9-frb-test-tmp` → `D:\pc9-frb-test-tmp` → `Directory.current/build/pm-test-tmp`；每个用例用唯一 `createTemp` 目录，`addTearDown`/`finally` 递归删除。本次所有用例最终落在 `P:\apps\pc\build\pm-test-tmp\pm9-frb-*`，运行后无残留（`FRB_TEST_TMP_ROOT=P:\`）。
- 跨卷测试先尝试在 `D:\toolchains\cache\pm9-frb-test-tmp`、`D:\pc9-frb-test-tmp` 建源目录，在 `E:\pc9-frb-test-tmp` 建目标目录；本机 app 全部被拒绝（os error 5），故打印 `FRB_CROSS_VOLUME=not_executed (...)` 并返回；不会静默 pass。
- 测试后已清理：D:/E: 上的临时基目录（测试/`cargo test` 结束后不存在）、`apps/pc/build/pm-test-tmp` 下本次创建的 `pm9-frb-*`、诊断用临时测试/脚本（`_probe_tmp_test.dart`、`build/_tmp_probe.dart`）均已删除。未触碰真实曲库。

### 5.2 命令与结果

| 命令（目录） | exit | 结果 |
| --- | ---: | --- |
| `flutter_rust_bridge_codegen --version` | 0 | `flutter_rust_bridge_codegen 2.13.0` |
| `flutter_rust_bridge_codegen generate`（`apps/pc`） | 0 | `Done!`；生成 6 个文件（见 §3）；重跑 SHA-256 不变 |
| `rustfmt --check --edition 2021 src\api\fs_ops.rs src\api\upload.rs`（`apps/pc/rust`） | 0 | 无输出（新文件格式一致） |
| `cargo check --offline`（`apps/pc/rust`） | 0 | `Finished dev profile`，最终无 warning（未改 native） |
| `cargo test --offline -- --nocapture`（`apps/pc/rust`） | 0 | **2 passed; 0 failed**；`PC9_FRB_CROSS_VOLUME=executed D:->E: status=crossVolume` |
| `flutter analyze --no-pub`（`P:\apps\pc`） | 0 | `No issues found!` |
| `flutter test integration_test\upload_platform_frb_test.dart -d windows --no-pub`（`P:\apps\pc`） | 0 | **6 passed**（见 5.3） |
| `flutter test integration_test\audio_bridge_smoke_test.dart -d windows --no-pub`（`P:\apps\pc`） | 0 | **1 passed**（既有 FRB/设备枚举/空闲探针 UI 冒烟） |
| `flutter test --no-pub`（`P:\apps\pc`） | 0 | **30 passed**（既有单测全部保持） |

- **未运行**：全量集成套件（86 项，未由本任务复跑；仅新增 6 项 + `audio_bridge_smoke` 1 项）；`services/pc_core` 的 `dart test`（本任务未改 pc_core）；`native/rust_core` 的 Rust 测试（未改 native，PC9-B/WB-B 已各自运行）；`scripts\pc-build.ps1` 构建（仅代码生成/测试构建，未做发布包构建）。
- 未对整个 `apps/pc/rust` 运行 `cargo fmt`：既有 `src/api/audio.rs` 存在与本任务无关的既有 rustfmt 差异（未触碰）；只对新文件 `fs_ops.rs`/`upload.rs` 做 `rustfmt`/`--check`。

### 5.3 新增集成测试（6 项，全部通过）

`apps/pc/integration_test/upload_platform_frb_test.dart`，`IntegrationTestWidgetsFlutterBinding.ensureInitialized()` + `setUpAll(() => RustLib.init())`，通过 `const UploadPlatform platform = FrbUploadPlatform();` 验证接口类型与实现，并直接调用生成的 `frb_fs`/`frb_upload` 核对 `reason` 等原始 DTO 字段。

1. **`FRB probeDirectory: fixed/canonical/free space and error mapping`**：真实临时目录（含中文名）→ `canonicalPath` 指向同一目录（用 128 位目录身份核对，且非 `\\?\`；在非 subst 的固定盘基目录下断言字符串相等）、`driveKind=fixed`、`freeBytes>0`、`isReparsePoint=false`；`freeBytes(未创建的子路径)` 通过父目录回溯成功；缺失路径 → `notFound`、`osErrorCode ∈ {2,3}`；普通文件 → `notDirectory`、`osErrorCode=267`；内部 NUL → `invalidPath` 且无 OS 码；所有错误消息不含 base/临时目录路径。
2. **`FRB fileIdentity + sha256File over real temporary files`**：写入 `abc` 的 SHA-256 等于标准值 `ba7816bf...f20015ad`；复制 `fixtures/audio/tone_44100_stereo.flac` 后流式哈希等于 manifest 的 `ca2def87...052aedf`；复制文件 A/B 的 `FileIdentity` 均非空、`volumeSerialHex` 为 16 位小写 hex、`fileIdHex` 为 32 位小写 hex、同一路径重复查询稳定、目录也有身份、同卷两份复制文件 volumeSerial 相同而 fileId 不同；缺失文件 identity 为 null、sha256 抛 `notFound`（2/3）且消息不含路径。
3. **`FRB moveNoReplace: move, existing target, failed, cross volume`**：同卷改名成功（`moved`、`osErrorCode=null`、源消失、目标内容一致、改名后 FileID 保持）；目标已存在（`alreadyExists`、`osErrorCode=null`、源仍在且内容不变、目标内容不变）；缺失源 → `failed` 且 `osErrorCode ∈ {2,3}`、目标未创建；NUL 输入 → `invalidPath` 异常；D:→E: 跨卷在可写时断言 `crossVolume`（本次打印 `FRB_CROSS_VOLUME=not_executed (...)`，见 §5.4/§6）。
4. **`FRB write-back primitives: replaceFileWithBackup and rollback`**：`replaceFileWithBackup` 成功（`succeeded=true`、`win32Code=null`；目标=新内容、backup=旧内容、replacement 被消耗）；`moveReplaceValidated(backup,target)` 成功（目标恢复旧内容、backup 消失）；目标缺失时 `ReplaceFileW` 以结构化 `outcome.succeeded=false` + 非空 `win32Code`/`hresult` 返回而非抛出。
5. **`FRB inspectUpload: five fixtures accepted, mismatch/garbage/.ogg rejected`**：复制 `fixtures/audio` 的 mp3（`tone_44100_stereo.mp3`）、flac、wav、ape、opus（`tone_48000_stereo.opus`）到临时目录 → `detectedFormat` 分别 `mp3/flac/wav/ape/opus`、`extensionMatches=true`、`playable=true`、`tagsReadable=true`、`accepted=true`，生成 DTO `reason=null`；FLAC 字节改 `.mp3` → `detectedFormat=flac`、`extensionMatches=false`、`playable=false`、`tagsReadable=false`、`accepted=false`、`reason=EXTENSION_MISMATCH`；文本垃圾 `.mp3` → `detectedFormat=null`、`extensionMatches=false`、不可用、`reason=UNRECOGNIZED_CONTENT`；Opus 字节改 `.ogg` → `detectedFormat=null`、`extensionMatches=false`、不可用、`reason=UNSUPPORTED_EXTENSION`；缺失路径 → `notFound`；目录 → `ioError`（Rust `notAFile`）；消息不含完整路径。
6. **`FRB knownMusicDirectory returns a safe absolute path or null`**：返回非空、已 trim、不以 `\\?\` 开头、无 NUL、匹配 `^[A-Za-z]:\\` 或 UNC 前缀的绝对路径（本次 `FRB_KNOWN_MUSIC_DIRECTORY=set length=20`，未创建/检查目录）；为 null 时打印 `FRB_KNOWN_MUSIC_DIRECTORY=null` 并通过（记录而非失败）。

实测日志（节选）：

```text
00:00 +0: (setUpAll)
FRB_TEST_DRIVES=D:true E:true
00:00 +0: FRB probeDirectory: fixed/canonical/free space and error mapping
FRB_TEST_TMP_ROOT=P:\
00:00 +1: FRB fileIdentity + sha256File over real temporary files
00:00 +2: FRB moveNoReplace: move, existing target, failed, cross volume
FRB_CROSS_VOLUME=not_executed (unwritable: D:\toolchains\cache\pm9-frb-test-tmp (os error 5); D:\pc9-frb-test-tmp (os error 5); E:\pc9-frb-test-tmp (os error 5))
00:00 +3: FRB write-back primitives: replaceFileWithBackup and rollback
00:00 +4: FRB inspectUpload: five fixtures accepted, mismatch/garbage/.ogg rejected
00:00 +5: FRB knownMusicDirectory returns a safe absolute path or null
FRB_KNOWN_MUSIC_DIRECTORY=set length=20
00:00 +6: (tearDownAll)
00:00 +6: All tests passed!
```

### 5.4 Rust 包装层单元测试（`apps/pc/rust cargo test`，2 passed）

- `api::fs_ops::tests::fs_error_kind_names_are_stable_for_dart_mapping`：锁定 9 个 `FsErrorKind` → Dart 字符串映射。
- `api::fs_ops::tests::move_no_replace_maps_d_to_e_cross_volume`：`cargo test` 进程可写 D:/E:，在 `D:\toolchains\cache\pm9-frb-test-tmp` 与 `E:\pc9-frb-test-tmp` 的真实临时子目录间调用包装层 `move_no_replace` → `outcome.status == "crossVolume"`、`os_error_code == None`、源仍在、目标未创建并清理；实测输出 `PC9_FRB_CROSS_VOLUME=executed D:->E: status=crossVolume`。这验证了 **Rust 包装层**的跨卷映射；FRB/Dart 端到端跨卷在本机沙箱中未执行（见 §6）。

```text
running 2 tests
test api::fs_ops::tests::fs_error_kind_names_are_stable_for_dart_mapping ... ok
PC9_FRB_CROSS_VOLUME=executed D:->E: status=crossVolume
test api::fs_ops::tests::move_no_replace_maps_d_to_e_cross_volume ... ok
test result: ok. 2 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out
```

## 6. 限制与未验证项

1. **Dart/FRB 端到端跨卷未在本机执行**：Windows 测试 app 为 Low 完整性且只能写工作区，D:/E: 根及子目录创建均 os error 5；集成测试明确打印 `FRB_CROSS_VOLUME=not_executed (...)`。包装层（`cargo test`，§5.4）与原生层（PC9-B 证据）已实际执行 D:→E: 并验证 `crossVolume`；在有 D:/E: 写权限的非沙箱环境重跑该集成测试应打印 `FRB_CROSS_VOLUME=executed D:->E: status=crossVolume`。
2. **错误映射未全部由真实 OS 条件触发**：`notFound`、`notDirectory`、`invalidPath`、`ioError`（inspect 目录 → `notAFile`）已真实覆盖；`noPermission`（Win32 5/19）、`sharingViolation`（32/33）、`unsupportedPlatform`、未知 kind，以及 `moveNoReplace` 的 `denied` 分支未在本次测试中构造真实条件；映射由代码与 `fs_error_kind` 纯函数单测覆盖部分。`alreadyExists`、`crossVolume`、`failed` 状态已真实覆盖（`crossVolume` 在 Rust 包装层）。
3. **`moveNoReplace` 的 `osErrorCode`**：只有 `failed` 携带 Win32 码；`alreadyExists`/`crossVolume`/`denied` 在原生 `MoveNoReplaceOutcome` 中不保留原始码，故适配器返回 `osErrorCode=null`（与接口“可空、仅失败时携带”一致）。`denied` 无法区分 5/19/32/33。
4. **`reason` 不经 `AudioUploadInspection` 暴露**：pc_core 模型只有四字段；适配器丢弃 `reason`，稳定原因码仍由生成的 `frb_upload.inspectUpload` DTO 提供（测试如此核对）。不修改 pc_core。
5. **`freeBytes` 祖先回溯**：在适配器层实现（Rust 原语要求路径已存在）；接口允许路径在卷存在时尚未创建。已测“已存在目录下的未创建后代”；卷根不存在时仍抛 `notFound`；未测权限拒绝/网络卷。
6. **`fileIdentity`**：不支持 `FileIdInfo` 的文件系统、UNC/网络卷、权限拒绝由 Rust 折叠为 null，未在非 NTFS/UNC 上实测；复制文件为不同 FileID、改名保持 FileID 在本机 D:/E: 临时目录已测。
7. **WB 原语**：`replace_file_with_backup`/`move_replace_validated` 仅验证成功/回滚/目标缺失的结构化结果；未重测 1175–1177、断电/崩溃恢复、journal/hash 校验逻辑（这些属于后续 WB Dart 服务；原生 PC9-B/S2-03 有更完整证据）。未接入任何 Dart 写回服务。
8. **`knownMusicDirectory`**：只读调用，未创建/检查目录存在或可写；本次返回非空绝对路径（长度 20），无 `\\?\` 前缀；不同用户的 KnownFolder 行为以原生实现为准。
9. **未接线**：`main.dart`/`home_shell.dart` 未注入 `FrbUploadPlatform`，上传 UI/HTTP/任务服务未做端到端测试；`services/pc_core` 的既有测试/新上传测试未由本任务运行（未改 pc_core）。
10. **测试范围**：仅跑新增集成 6 项、`audio_bridge_smoke` 1 项与既有单测 30 项；既有全量集成（86 项）未复跑。未做 Windows 发布包/安装器构建。临时文件均在 `build/pm-test-tmp`（D:/E: 由 Rust 测试创建后清理），未触碰真实曲库。
11. **环境说明**：D: 盘测试基目录由集成测试按顺序尝试；当前沙箱下 D:/E: 不可写，因此 README/证据记录的是 `build/pm-test-tmp` 回退行为。`PM_PC9_FRB_TEST_TMP` 可覆盖集成测试的首选临时基目录。
