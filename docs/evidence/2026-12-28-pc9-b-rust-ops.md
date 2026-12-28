# PC9-B Rust 文件原语与上传内容探测证据（2026-12-28）

> **状态**：PC9-B（task-20）完成；Rust 侧门禁全绿，FRB / Flutter / Dart 接入**未做**（属后续任务）。未 git commit/push。工作区 HEAD `7468dd3`（任务开始时实际 HEAD；lead 口头提到的 `1582578` 不是当时工作区提交）。
>
> 关联：[native/rust_core README PC9-B 节](../../native/rust_core/README.md#pc9-b-rust-文件原语与上传内容探测2026-12-28) ｜ [PC9 上传设计 §6.6/§8](../design/pc9-upload-design.md) ｜ [写回设计 §4.2/§5.6](../design/tag-writeback-design.md) ｜ [S2-03 写回/身份探针证据](2026-12-28-pc-s2-03-writeback.md) ｜ [S2-01/S2-04 修复证据](2026-12-28-pc-s2-01-s2-04-fixes.md)。

## 0. 结论摘要

- 新增 `native/rust_core/src/fs_ops.rs`（`pub mod fs_ops`）：`FILE_ID_INFO` 128 位身份、目录探测、可用空间、已知音乐目录、`MoveFileExW(flags=0)` 不覆盖改名、`ReplaceFileW`+备份、`move_replace_validated` 回滚薄封装、`same_volume`。错误仅含 Win32 码/HRESULT 与 base name；不重写 SHA-256。
- 新增 `native/rust_core/src/upload_probe.rs`（`pub mod upload_probe`）：`inspect_upload(&Path)` 以内容嗅探 + 扩展强校验 + 轻量容器检查 + lofty 0.26 标签/属性解析判定上传可播放性；白名单与 `decode.rs` 路由同源（`.mp3/.flac/.wav/.ape/.opus`，明确拒绝 `.ogg`）。
- **门禁最终全绿**：`cargo fmt --all -- --check` exit 0；`cargo clippy --offline --all-targets -- -D warnings` exit 0（0 warning）；`cargo test --offline` exit 0，**lib 131 passed / 0 failed / 5 ignored + bin 4 + 集成 14 + doc 0 = 149 passed + 5 ignored**（基线为 128 passed + 5 ignored；新增 21 个 lib 单测：`fs_ops::tests` 11、`upload_probe::tests` 10）。
- **跨卷实际执行（非跳过）**：D: 卷 `c6a22763a2275769` → E: 卷 `06c03b6dc03b625b`，`move_no_replace` 得到 `CrossVolume`（17），源文件保留、目标未创建。缺第二卷时测试打印 `PC9B_CROSS_VOLUME=not_executed (...)` 并提前返回（不是静默假通过）。
- **ReplaceFileW 本任务 4 例实测**：成功（目标 FileID=替换文件身份、backup=原目标身份）；目标缺失 → 2 / `0x80070002`；目标只共享读锁定 → 32 / `0x80070020`；目标只读属性 → 5 / `0x80070005`。未重新触发 1175–1177（沿用 S2-03 证据，恢复语义仍由 Dart 按 journal+hash 决定）。
- **未做**：FRB 薄层与 codegen、`apps/pc` 修改、`services/pc_core` 修改、SQLite/HTTP/上传状态机、真实曲库测试、Flutter/Windows 集成构建。未提交 git。

## 1. 范围与边界

| 文件 | 类型 | 说明 |
| --- | --- | --- |
| `native/rust_core/src/fs_ops.rs` | 新增 | Win32 文件/身份原语 + 非 Windows 桩；含 11 个单测 |
| `native/rust_core/src/upload_probe.rs` | 新增 | 上传内容嗅探/结构校验/lofty 解析；含 10 个单测 |
| `native/rust_core/src/lib.rs` | 修改 | 仅新增 `pub mod fs_ops;`、`pub mod upload_probe;` |
| `native/rust_core/src/decode.rs` | 修改 | 仅 `looks_like_mp3` 私有 → `pub(crate)`；无行为变化 |
| `native/rust_core/src/sidecar.rs` | 修改 | 仅 `validate_ogg_container` 私有 → `pub(crate)`；无行为变化 |
| `native/rust_core/Cargo.toml` | 修改 | `windows` 增加 `Win32_UI_Shell` feature（`SHGetKnownFolderPath`/`FOLDERID_Music`）；无新 crate |
| `native/rust_core/README.md` | 修改 | 追加「PC9-B Rust 文件原语与上传内容探测（2026-12-28）」章节 |
| `docs/evidence/2026-12-28-pc9-b-rust-ops.md` | 新增 | 本文件 |
| `native/rust_core/Cargo.lock`、`src/hash.rs` | 未改 | `Cargo.lock` 无 diff；`hash.rs` 保持原有 3 个测试与实现 |

- 未改 `apps/pc`、`services/pc_core`、`scripts`、`docs/design`、既有证据/QA/开发文档；未触碰真实曲库、真实数据库或真实音乐文件。
- 工作区同时存在其他并行任务（PC2 UI / PC9-A 等）修改的 `apps/pc/**`、`services/pc_core/**`、`docs/开发记录/README.md` 等；**不是本任务改动**，未触碰。`git status` 中与本任务相关的新增/修改仅上表列出的 Rust 文件与本文档。
- 未运行任何 git 写操作（无 add/commit/push/tag）。
- 临时目录：测试基目录 `D:\toolchains\cache\pm9b-test-tmp`（可用 `PM_PC9B_TEST_TMP` 覆盖），每用例自建唯一子目录并在 `Drop` 删除；跨卷用例另在 E: 根下创建 `pm9b_fs_cross_<pid>_<id>` 并清理；手动/门禁日志在 `D:\toolchains\cache\pm9b-tmp`，定稿后已删除。仓库外未留临时文件（临时目录之外仅保留仓库内改动）。

## 2. 公共 API（最终精确签名）

### 2.1 `fs_ops`

```rust
pub const VOLUME_SERIAL_HEX_LEN: usize = 16;
pub const FILE_ID_HEX_LEN: usize = 32;

pub enum FsErrorKind { NotFound, PermissionDenied, SharingViolation, AlreadyExists, CrossVolume, NotDirectory, InvalidInput, UnsupportedPlatform, Other }
pub struct FsError { pub kind: FsErrorKind, pub win32_code: Option<u32>, pub hresult: Option<String>, pub message: String }

pub struct FileIdentity { pub volume_serial: u64, pub volume_serial_hex: String, pub file_id_hex: String }
pub struct DirProbe { pub canonical_path: String, pub drive_kind: String, pub free_bytes: u64, pub is_reparse_point: bool }
pub enum MoveNoReplaceOutcome { Moved, AlreadyExists, CrossVolume, Denied, Failed { win32_code: u32 } }
pub struct ReplaceOutcome { pub succeeded: bool, pub win32_code: Option<u32>, pub hresult: Option<String> }
impl ReplaceOutcome { pub fn success() -> Self; pub fn failure(win32_code: u32, hresult: String) -> Self; }

pub fn file_identity(path: &Path) -> Result<FileIdentity, FsError>;
pub fn same_volume(left: &Path, right: &Path) -> Result<bool, FsError>;
pub fn probe_directory(path: &Path) -> Result<DirProbe, FsError>;
pub fn free_bytes(path: &Path) -> Result<u64, FsError>;
pub fn known_music_directory() -> Option<String>;
pub fn move_no_replace(src: &Path, dst: &Path) -> Result<MoveNoReplaceOutcome, FsError>;
pub fn replace_file_with_backup(target: &Path, replacement: &Path, backup: &Path) -> Result<ReplaceOutcome, FsError>;
pub fn move_replace_validated(backup: &Path, target: &Path) -> Result<(), FsError>;
```

### 2.2 `upload_probe`

```rust
pub struct AudioUploadInspection { pub detected_format: Option<String>, pub extension_matches: bool, pub playable: bool, pub tag_readable: bool, pub reason: Option<String> }
pub enum UploadProbeErrorKind { NotFound, NotAFile, PermissionDenied, InvalidInput, Io }
pub struct UploadProbeError { pub kind: UploadProbeErrorKind, pub win32_code: Option<u32>, pub message: String }
pub fn inspect_upload(path: &Path) -> Result<AudioUploadInspection, UploadProbeError>;
```

### 2.3 SHA-256 复用

`hash::sha256_file(path: &Path) -> io::Result<[u8; 32]>` 与 `hash::hex_encode` 已是 `pub`，签名未变、实现未重写。`fs_ops` 生产代码只用 `hash::hex_encode` 生成 `file_id_hex`；`fs_ops::tests` 用 `hash::sha256_file` 对临时复制的 `tone_44100_stereo.flac` 核对 manifest 已知 hash `ca2def8721f9499f286813fa9732579d46dbbcdd60d53ba5ad0a1e440252aedf`。FRB 层后续直接绑定 `hash::sha256_file` 即可（本轮未新增返回 hex 的包装）。

## 3. 实现决策与语义

### 3.1 `fs_ops`

- **身份**：`GetFileInformationByHandleEx(FileIdInfo)` → `FILE_ID_INFO { VolumeSerialNumber: u64, FileId.Identifier: [u8;16] }`。用 `OpenOptions::custom_flags(FILE_FLAG_BACKUP_SEMANTICS)` 使同一原语可读目录；不使用 `BY_HANDLE_FILE_INFORMATION`。`file_id_hex` 为 32 位小写 hex（原始字节序，与 S2-03 探针一致）；`volume_serial_hex` 为 **16 位小写 hex，不带 `0x`**（S2-03 显示为 `0x`+大写，仅格式差异；比较应大小写不敏感）；`volume_serial` 原样保留 u64。不支持 `FileIdInfo` 的文件系统/缺失/权限错误返回 `FsError`；FRB 可按需把不支持映射为 Dart null。
- **错误模型**：`FsError.message` 形如 `"file_identity 'song.flac' failed (win32 5 ERROR_ACCESS_DENIED)"`；只含操作、base name（`logging::display_name`）、Win32 码/名称；不含目录。`hresult` 优先取 `windows::core::Error::code()`，否则由 Win32 码合成 `0x8007xxxx`；`Display` 直接输出 `message`。`kind` 由码分类：2/3 NotFound、5/19 PermissionDenied、32/33 SharingViolation、80/183 AlreadyExists、17 CrossVolume、267 NotDirectory，其它 Other；语义错误（NotDirectory/InvalidInput/UnsupportedPlatform）也可无码或带 267。
- **目录探测**：`GetFileAttributesW` 确认存在与目录（非目录返回 267/`NotDirectory`）；`std::fs::canonicalize` 生成 canonical；`GetDriveTypeW` 作用于 canonical 的卷根（支持 `X:\` 与 `\\server\share`；`DRIVE_*` 数值以本地常量固化，避免为 6 个 u32 新增 `Win32_System_WindowsProgramming` feature）；`GetDiskFreeSpaceExW` 返回调用者可用字节。`is_reparse_point` 取输入路径的 `FILE_ATTRIBUTE_REPARSE_POINT`，不检查祖先。canonical 输出把 `\\?\C:\...` 去前缀为 `C:\...`、把 `\\?\UNC\server\share\...` 转为 `\\server\share\...`；对 `\\?\Volume{GUID}\...` 等去掉前缀会非法的 verbatim 路径保留前缀（显示路径优先可读/可用）。长路径（>MAX_PATH）未专门加 verbatim 前缀到 Win32 调用，未测试。
- **`free_bytes`**：先 `GetFileAttributesW` 确认路径存在（任意文件/目录），再 `GetDiskFreeSpaceExW`；缺失/权限走统一安全错误。
- **`known_music_directory`**：`SHGetKnownFolderPath(&FOLDERID_Music, KF_FLAG_DEFAULT, None)`，成功时用 `CoTaskMemFree` 释放（即使 UTF-16 转换失败也释放）；空串/失败回退 `%USERPROFILE%\Music`；都不可用返回 `None`。不创建/不检查目录。本机实测返回 `C:\Users\<user>\Music` 且与 shell `FOLDERID_Music` 一致；未显式调用 `CoInitializeEx`（本机可用，作为已知限制/平台假设记录）。feature 仅新增 `Win32_UI_Shell`（`CoTaskMemFree` 已在 `Win32_System_Com`）。
- **`move_no_replace`**：`MoveFileExW(src, dst, MOVE_FILE_FLAGS(0))`（无 REPLACE、无 COPY_ALLOWED）。Win32 失败也在 `Ok` 中返回 outcome：183/80 → `AlreadyExists`；17 → `CrossVolume`；5/19/32/33 → `Denied`；其它码 → `Failed{win32_code}`。`Err` 仅用于路径含 NUL 等输入被拒/非 Windows。缺失源为 `Failed{2|3}`；不删源、不覆盖、不复制。本原语自身不做同卷预检（依赖 17 映射）；另提供 `same_volume` 供调用方用卷序列号预检。
- **`replace_file_with_backup`**：`ReplaceFileW(target, replacement, backup, REPLACE_FILE_FLAGS(0), None, None)`，始终传 backup；backup 已存在时会被原目标覆盖（S2-03 实测）。成功 → `ReplaceOutcome::success()`；失败 → `ReplaceOutcome::failure(win32_code, hresult)`；两者都是 `Ok`。`Err` 仅输入被拒/非 Windows。文档与实现强调：ReplaceFileW **不保证原子**，成功也可能目标未替换/部分异常，失败也可能已替换；必须重读目标 SHA-256 与 `file_identity` 后按 journal 决策。三路径必须同卷（跨卷 backup S2-03 实测 1175）。
- **`move_replace_validated`**：`MoveFileExW(backup, target, MOVEFILE_REPLACE_EXISTING)` 薄封装（无 COPY_ALLOWED），**不校验**任何哈希/身份/边界/卷；调用方已校验。失败返回 `FsError`（含 `win32_code`/`hresult` 与只含目标 base name 的消息）；成功时 backup 被消耗、目标回到 backup 内容与 FileID（本机测试与 S2-03 一致）。
- **非 Windows**：`#[cfg(not(windows))]` 桩返回 `FsErrorKind::UnsupportedPlatform`（`known_music_directory` 返回 `None`）；模块仍可编译。本轮只在 Windows MSVC 上构建/测试，未实际交叉编译非 Windows 目标。

### 3.2 `upload_probe`

- **白名单与路由同源**：`expected_format` 匹配 `decode::route_for_path(path)`：Symphonia(Mp3/Flac/Wav) 与 Sidecar(Ape/Opus) 接受；Sidecar(Ogg) 与 Unsupported 返回 `None`（`.ogg` 被拒绝）。扩展大小写不敏感，后续解码路由变化会在编译期提醒本模块同步。
- **内容嗅探**：`Probe::new(BufReader::new(file)).options(ParseOptions::new().read_cover_art(false)).guess_file_type()`；不传扩展名 hint，不走 `Probe::open` 的扩展名回退。lofty `FileType` 映射：Mpeg→`mp3`、Flac→`flac`、Wav→`wav`、Ape→`ape`、Opus→`opus`；其它为 `vorbis/speex/aac/aiff/mp4/mpc/wavpack/dsf/dff/custom/other`。无法识别为 `None` 且 reason `UNRECOGNIZED_CONTENT`。扩展与 detected 不一致 → `EXTENSION_MISMATCH`，不进入后续解析。
- **轻量结构校验**（在 lofty `read` 之前）：
  - `.mp3`：复用 `decode::looks_like_mp3`（首 4 字节 ID3 或结构有效 MPEG 帧头）；失败 `MP3_SIGNATURE_MISSING`。
  - `.ape`：offset 0 必须 `MAC `；用 pinned ffprobe 实测带 ID3v2 前缀的 APE 被 sidecar 拒绝（`Invalid data found when processing input`），故同样拒绝；失败 `APE_SIGNATURE_MISSING`。
  - `.wav`：RIFF/WAVE 头 + `8 + riff_size ≤ actual_len`（容忍尾部多余字节；RF64 不支持）；不足 → `WAV_RIFF_TRUNCATED`；头不合法 → `WAV_RIFF_INVALID`。
  - `.flac`：允许可选 ID3v2 前缀（Symphonia `pm-audio probe` 实测可播；lofty 实测也能读），随后逐块走元数据（首块 STREAMINFO、长度 34、块边界不越界、STREAMINFO 仅一次、类型 127 非法），元数据后至少有一个 FLAC 帧同步头 `0xFFF8/0xFFF9`（mask `0xFC`）；任一失败 `FLAC_STRUCTURE_INVALID`。
  - `.opus`：调用 `sidecar::validate_ogg_container`（完整页遍历、BOS/EOS/sequence/continuation/granule，EOF 无尾随字节），失败 `OGG_CONTAINER_INCOMPLETE`；与 `decode.rs` 的 Ogg 严格规则一致。
- **标签与音频属性**：结构通过后对同一 probe 调用 `read()`（`read_cover_art(false)`，不读封面字节）。成功 → `tag_readable=true`；解析失败 → `tag_readable=false`、`playable=false`、reason `CONTAINER_OR_TAGS_UNREADABLE`。属性需 `duration > 0`、`sample_rate > 0`、`channels > 0`；属性缺失 → `playable=false`、`tag_readable=true`、reason `AUDIO_PROPERTIES_UNREADABLE`。`playable=true` 等价于扩展匹配 + 结构通过 + lofty 读取成功 + 属性有效；reason `None` 当且仅当 `playable && tag_readable`。
- **错误**：`inspect_upload` 的 `Err` 只用于 `metadata`/`File::open`/`guess_file_type` 的 I/O 失败、目录等非普通文件；`message` 只含操作、base name、可选 Win32 码（不拼目录、不输出 OS 文本或 stderr）。检测拒绝（错配/垃圾/截断/坏标签）是 `Ok(playable=false)` + 稳定 `reason`。非 Windows 上 `win32_code` 可能是 errno（本轮未测）。
- **可播放性范围**：头部/结构探测，不完整解码。MP3/FLAC/APE 音频帧内部的尾部截断不在此发现；Ogg（整容器 EOS 校验）与 WAV（RIFF 长度）更严格。完整可播性最终仍由 `decode_file` 验证。
- **ID3 前缀行为**：ID3 前缀 FLAC 接受（永久测试）；ID3 前缀 APE 拒绝（与 sidecar ffprobe 行为一致，永久测试）。未验证边界见 `5.2`。

## 4. 测试与门禁

### 4.1 环境

- 工作区：`E:\AI内容\GitHub项目\personal-music`，HEAD `7468dd3`。
- 工具链：`scripts/env.ps1`（Rust MSVC，`CARGO_TARGET_DIR=D:\toolchains\cache\cargo-target-msvc`）；`rustc 1.101.0 (4fe83d837 2026-12-22)`、`cargo 1.101.0 (6b5fa4792 2026-12-16)`；Windows 11 x64（沿用 S2-03 记录的 10.0.26300）。命令在 `native/rust_core` 下执行，全部 `--offline`。
- 命令执行方式：`powershell -NoProfile -ExecutionPolicy Bypass` + dot-source `scripts/env.ps1`（本机 PowerShell 5.1 策略要求 bypass）。

### 4.2 命令与结果

| 命令 | exit | 结果 |
| --- | ---: | --- |
| `cargo test --offline`（改动前基线） | 0 | lib **110 passed / 5 ignored**；main 0；bin 4；集成 14；doc 0；合计 **128 passed + 5 ignored** |
| `cargo check --offline --all-targets`（修复编辑瞬时错误后复跑） | 0 | `Finished`，无 error/warning（编辑期间曾短暂 unused-import 错误；修复后确认。Flutter 集成构建阻塞时命中编辑中状态） |
| `cargo fmt --all -- --check`（最终） | 0 | 无输出（格式一致） |
| `cargo clippy --offline --all-targets -- -D warnings`（最终） | 0 | 0 warning / 0 error（曾因测试 `permissions.set_readonly(false)` 触发 `clippy::permissions_set_readonly_false`，改用 Win32 `SetFileAttributesW` 后通过） |
| `cargo test --offline`（最终） | 0 | lib **131 passed / 5 ignored**；main 0；bin 4；集成 14；doc 0；合计 **149 passed + 5 ignored**（lib 0.21 s，集成 7.42 s） |
| `PM_FFMPEG_SIDECAR=D:\toolchains\ffmpeg-sidecar\bin; cargo test --offline -- --ignored` | 0 | lib **5 passed / 0 failed / 0 ignored**（131 filtered；1.76 s）；既有 sidecar ignored 用例未回归 |
| `cargo test --offline --lib fs_ops::tests::cross_volume_move_no_replace_is_reported_and_never_copies -- --nocapture` | 0 | 1 passed；输出 `PC9B_CROSS_VOLUME=executed source_volume=c6a22763a2275769 target_volume=06c03b6dc03b625b` |

- 最终 `cargo test --offline` 细分：`src/lib.rs` 131 passed/5 ignored（136 tests）；`src/main.rs` 0；`src/bin/writeback_probe.rs` 4 passed；`tests/writeback_probe.rs` 14 passed；doc 0。
- `fs_ops::tests` 11 个（新增）：`file_identity_is_stable_128_bit_and_reports_volume`、`probe_directory_reports_canonical_path_fixed_volume_and_free_space`、`move_no_replace_moves_without_overwriting_and_preserves_identity`、`cross_volume_move_no_replace_is_reported_and_never_copies`、`replace_file_with_backup_succeeds_and_keeps_old_target_as_backup`、`replace_file_with_backup_reports_missing_target`、`replace_file_with_backup_reports_locked_target_without_modifying_files`、`replace_file_with_backup_reports_readonly_target`、`move_replace_validated_restores_backup_and_reports_safe_errors`、`known_music_directory_is_absolute_and_matches_the_shell_folder`、`probe_directory_marks_a_junction_as_reparse_point`。
- `upload_probe::tests` 10 个（新增）：`five_supported_fixtures_are_playable_with_matching_extension`、`tagged_fixtures_report_readable_tags`、`mismatched_extensions_are_rejected_even_with_valid_audio_bytes`、`ogg_extension_is_rejected_even_for_valid_opus_content`、`garbage_content_is_unrecognized_for_every_allowed_extension`、`truncated_containers_are_rejected_or_marked_not_playable`、`missing_and_directory_paths_return_safe_errors`、`chinese_and_space_paths_are_accepted`、`uppercase_extensions_are_case_insensitive`、`id3_prefixed_flac_is_accepted_but_id3_prefixed_ape_is_not`。
- 无测试被删除、禁用或放宽；既有 `hash.rs` 3 个测试、`metadata.rs`/`decode.rs`/`sidecar.rs`/`writeback_probe` 既有测试均继续通过。`fs_ops::tests` 的 `sha256_file` 夹具断言读取仓库 `fixtures/audio/tone_44100_stereo.flac` 并核对 manifest hash。
- Junction 测试用 `cmd /C mklink /J` 创建并移除 junction，目标目录由 `TempDir::drop` 清理（本轮实际执行并通过；若宿主禁止 mklink 会打印 `PC9B_REPARSE=not_executed`，不静默通过）。

### 4.3 跨卷与卷序列号实测

- 源/测试基目录在 D: 卷，`GetFileInformationByHandleEx` 报告 `volume_serial_hex=c6a22763a2275769`（u64 `0xC6A22763A2275769`，与 S2-03 证据一致）；目标目录在 E: 卷，`06c03b6dc03b625b`（u64 `0x06C03B6DC03B625B`）。`same_volume` 判定不同卷；`move_no_replace` 返回 `CrossVolume`，源文件保留、目标路径未创建（未复制）。
- 缺第二可写卷时（例如只有 C: 的 CI）该测试会打印 `PC9B_CROSS_VOLUME=not_executed (...)` 并返回；本轮实际执行。若需另选卷基目录，可设置 `PM_PC9B_OTHER_VOLUME`（测试会在其下建唯一子目录并清理）；本轮未设置，按默认 E:/F:/C:/D: 候选找到 E:。
- 跨卷目标临时目录建在 E: 根下是按 S2-03 既有方式满足“两卷”而来；不涉及真实曲库，测试结束即删。

### 4.4 最终文件尺寸与 SHA-256（诊断用）

| 文件 | 字节 | SHA-256 |
| --- | ---: | --- |
| `src/fs_ops.rs` | 49,758 | `39f7e63c4bbfbf7522be4237caded7af1f429759914a6d819cb1c82f8e7d0642` |
| `src/upload_probe.rs` | 33,221 | `3a8ff3c660324b0cf943826662ae0fe0a48806ed6e43b885fc6fa832133206ea` |
| `src/decode.rs` | 21,243 | `53498c151219c43c82f6434975c5fb5d0054b62bf6976df3c612f9ffceeae832` |
| `src/sidecar.rs` | 98,320 | `27c9da47205e541c8639e93e3a663118a75cde0201a10c637e280858db934efe` |
| `src/lib.rs` | 826 | `e06c0f81c658aaa94ef757b85eea8002041243ebdd9ab4499e8f7d724e8e4ffe` |
| `src/hash.rs`（未改） | 9,955 | `712e771ae536e34519e63e6aa449c1987cbfb223e9580464da232beb3cd21201` |
| `Cargo.toml` | 1,403 | `ae1c13bd47ee5ef424549155dfdbb76ea778ee387a37f1ba0f6fd0ce33b5c4c2` |
| `Cargo.lock`（未改） | 28,172 | `ad00978e094ca308828893bf71c71cc38417ca62363496d7f03e4551a2791f14` |
| `README.md` | 102,455 | `cd3dca59bd3270d47fb1b38772f15da186f8b94d82c41e616b0713f70e03e637` |

- 以上为本文档定稿前（代码与 README 定稿后）的工作区文件字节/hash；工作区未提交、行尾按当前 LF 计。本文档自身不列 hash（自引用无意义）。`Cargo.lock` git diff 为空。

## 5. 已验证 / 未验证项

### 5.1 已验证

- `FILE_ID_INFO`：file_id 32 hex、volume_serial_hex 16 hex；同一文件两次身份相同；同目录两文件同卷、FileID 不同；目录可读身份；D 盘内 MoveNoReplace 后 FileID 保持。
- `MoveFileExW`：同卷改名成功、源消失、目标字节与 FileID 保持；目标已存在 → `AlreadyExists` 且源/目标/目标 FileID 均不变；缺失源 → `Failed{2|3}`；D:→E: 跨卷 → `CrossVolume`，不复制、不删源。
- `ReplaceFileW`：成功替换并生成 backup（目标 FileID=replacement FileID、backup FileID=原目标）；目标缺失 → 2/`0x80070002`；目标只共享读锁定 → 32/`0x80070020`；目标只读 → 5/`0x80070005`；失败场景目标/替换/backup 状态符合预期（无 backup 创建等）。
- `move_replace_validated`：backup 回填目标成功（内容与 FileID 回到 backup）、源路径消失；缺失源 → `NotFound` + 2 + 安全消息（只含目标 base name）。
- `probe_directory`：canonical 路径去 `\\?\` 前缀；D 盘固定卷报告 `fixed`；free>0；文件路径 → `NotDirectory`(267)；缺失 → `NotFound`；junction 报告 `is_reparse_point=true` 且 canonical 指向目标；错误消息不含目录。`free_bytes` 存在目录 >0，缺失 → `NotFound`。
- `known_music_directory`：本机返回绝对路径并与 shell `SHGetKnownFolderPath(FOLDERID_Music)` 一致（多次调用稳定，无 `\\?\` 前缀）。
- `inspect_upload`：5 种真实夹具（44.1k MP3/FLAC/WAV/APE、48k Opus）全部 `playable/tag_readable/extension_matches=true`、reason None；3 个带标签夹具（MP3/FLAC/WAV，带封面或 ID3）通过；APE 改 `.mp3`、FLAC 改 `.wav`、WAV 改 `.flac`、Opus 改 `.mp3`、MP3 改 `.opus` 全部 `EXTENSION_MISMATCH`；`.ogg`/`.OGG` 即使字节是合法 Opus 也 `UNSUPPORTED_EXTENSION`；未知 `.txt` 同；5 种扩展的纯文本垃圾均为 `UNRECOGNIZED_CONTENT`；Opus 尾裁 1 字节 → `OGG_CONTAINER_INCOMPLETE`；WAV 截到 1,000 B → `WAV_RIFF_TRUNCATED`；FLAC 截到 16 B → `FLAC_STRUCTURE_INVALID`；MP3/APE 仅头部均不可播；不存在/目录 → 安全 `UploadProbeError`（只有 base name + 码，无父目录）；中文+空格目录内 FLAC/Opus 通过；大写扩展 `.OPUS/.MP3/.APE` 通过；ID3 前缀 FLAC 通过；ID3 前缀 APE 因 `MAC ` 校验拒绝（与 pinned ffprobe 拒绝行为一致）。
- 既有 `hash::sha256_file` 测试、`fs_ops::tests` 对 `tone_44100_stereo.flac` 的 hash 校验、`sidecar.rs` 5 个 ignored 真实 sidecar 用例均通过；`hash.rs` 未改，`sidecar.rs` 仅可见性变化。
- 门禁：fmt/clippy/test/check 的最终 exit 0 与上述计数。

### 5.2 未验证 / 限制

- **未做 FRB 与 Dart/Flutter 接入**：未生成 `apps/pc/rust` 薄 API、未重新生成 FRB、未在 Flutter/PC 构建中编译本模块调用方；`cargo check` 仅覆盖 `native/rust_core` 自身（含 bin/集成测试）。
- **非 Windows 未实际编译/测试**：`fs_ops` 的非 Windows 桩按 `cfg(not(windows))` 编写（返回 `UnsupportedPlatform`），`upload_probe` 主要是 std/lofty 跨平台代码；本轮只在 `stable-x86_64-pc-windows-msvc` 上编译，无 Linux/macOS 构建或测试记录。
- **文件系统/卷覆盖有限**：仅本机 NTFS 的 D:/E:（另有 F: 候选但未成为目标）与 C:（未作为测试基目录）。未测 FAT32/exFAT/ReFS/SMB/UNC、映射盘（subst）、无盘符卷、`FILE_ID_INFO` 不支持的卷（会返回错误，FRB 未实现 null 映射）、加密/压缩文件、ACL/无权限、杀毒软件干扰。长路径（>MAX_PATH）、含尾随点/空格/保留名路径未测。
- **`ReplaceFileW` 1175–1177**：本任务未重新触发（S2-03 只实际触发 1175；1176/1177 仍只有确定性映射）。`move_replace_validated` 的跨卷失败（17）未单独测试（本机测试均同卷；S2-03 已实测 `MoveFileExW` 跨卷 17）。`ReplaceFileW` 成功状态下的目标异常/部分异常分支未在单元测试构造（沿用 S2-03 结论与 journal+hash 恢复设计）。
- **上传探测不是完整解码**：MP3/FLAC/APE 音频帧内部尾部截断、帧校验/CRC/编解码损坏不被 `inspect_upload` 发现（后续真正解码才报错）；WAV 仅校验 RIFF 大小（内部 chunk 结构/损坏未深度校验）；Ogg 校验不含页 CRC（与 `sidecar.rs` 已知限制一致）；RF64 不支持；真实 Ogg Vorbis 改 `.opus` 未用真实夹具测（逻辑上 detected `vorbis` → `EXTENSION_MISMATCH`）；ID3 前缀 APE、前导垃圾 MP3/FLAC、标签编码/GBK 可疑等未在本次探测中处理（写回编码门禁属 S4-03 tag_write）。
- **未测真实上传流程/真实曲库**：没有运行 PC9-A 的 `UploadService`/DB/HTTP，也没有在真实曲库上跑 `inspect_upload`/`probe_directory`；所有夹具为合成 tone 或仓库 tagged 夹具，复制到 D: 临时目录。
- **`known_music_directory` 的 COM 假设**：直接调用 `SHGetKnownFolderPath`（未调 `CoInitializeEx`），本机成功且与 shell 一致；在无桌面会话/服务账户/COM 不同套间下未验证。fallback `USERPROFILE\Music` 分支未被真实触发（只在 shell API 失败时走，测试中未触发）。
- **`probe_directory` 卷类型**：只验证 `fixed`（D:）；`remote/removable/cdrom/ramdisk/unknown` 仅由常量映射覆盖，未接真实设备；junction 的 reparse 已验证，符号链接/挂载点未分别验证；`\\?\Volume{GUID}` 保留前缀未用真实无盘符卷验证。
- **性能/并发**：未做吞吐、延迟、并发调用、长时间压力或大文件测试；`inspect_upload` 会完整走 Ogg 页与 FLAC 元数据，但未测大文件耗时。`ReplaceFileW` 的原子性/断电语义不作新声明，沿用 S2-03 结论。
- **工作区并行改动**：本轮门禁只检查 `native/rust_core`；其他任务的 `apps/pc`/`services/pc_core` 改动未编译/未测试，不能由本证据推断其状态；Flutter 集成构建最终结果由 lead/对应任务确认。

## 6. 给后续 FRB、PC9-C 与 WB（S4-03）的接入说明

### 6.1 FRB 薄层（`apps/pc/rust/src/api/fs_ops.rs` 等，下一步）

- 直接暴露两个新模块的 Rust 函数（签名见 `2`）；`UploadProbeError`/`FsError` 的 `kind/win32_code/message` 可保留或映射为 `CODE: message` 字符串（**不要**把 `Path` 或目录拼进错误）；`ReplaceOutcome` 的 `succeeded/win32_code/hresult` 直接透传，失败码已放在 `Ok` 中而非 `Err`。
- `FileIdentity` 建议在 Dart DTO 中以 `volumeSerialHex`（16 位小写 hex）与 `fileIdHex`（32 位小写 hex）为准；Rust `volume_serial: u64` 在 Dart/JSON 存在有符号 64 位与 `>2^53` 精度问题，建议不直接映射为 `int`，或经 `to_string()` 传递。`MoveNoReplaceOutcome::Failed{win32_code}` 同理放在值里。
- `hash::sha256_file` 直接绑定为 Dart `sha256File`（Rust 返回 `[u8;32]`，FRB 层自行转 64 位小写 hex 或新增薄包装；本轮未新增）。
- 非 Windows 上 `FsError.kind == UnsupportedPlatform` 可按 PC9 设计映射为 Dart `null`（`fileIdentity` 等）；Windows 上 `FileIdInfo` 不支持的卷也返回错误，是否降级为 `null` 由薄层/服务决定（设计接口是 `FileIdentity?`）。
- FRB 生成文件与 `apps/pc/rust/src/lib.rs` 的模块导出由后续任务更新；本任务未改 `apps/pc`、未生成 FRB，不能声称已完成 FRB 集成。

### 6.2 PC9-C（UploadService / HTTP）

- `UploadPlatform` 映射：`probeDirectory → probe_directory`（`canonicalPath/driveKind/freeBytes/isReparsePoint` 一一对应）；`freeBytes → free_bytes`；`fileIdentity → file_identity`（见 `null` 映射）；`sha256File → hash::sha256_file + hex`；`moveNoReplace → move_no_replace`（五态映射）；`inspectUpload → inspect_upload`；`knownMusicDirectory → known_music_directory`。
- complete 顺序仍按 PC9 §6.1：流式 SHA/大小校验后 `inspect_upload`，再读取标签/入库；接受条件建议明确写 `playable && extension_matches && tag_readable`（当前等价于 `playable && reason.is_none()`），失败 → `UPLOAD_UNSUPPORTED_MEDIA`（`.ogg` 在扩展白名单阶段即不可播放）。`UploadProbeError`（I/O/目录/缺失）与服务自身状态机错误区分：先作为文件系统错误处理，不是“内容不支持”。
- `moveNoReplace`：`Moved` → 发布成功；`AlreadyExists` → 回到选名重试（183/80 已归一）；`CrossVolume` → 失败/配置错误（staging 必须同卷，正常不应出现）；`Denied` → 权限/占用错误（5/19/32/33 已归一，本轮五态未保留具体码）；`Failed{code}` → 记录 code 并按上传失败/可重试策略处理。可用 `same_volume` 对 temp/target 做前置同卷检查，但不能用 `same_volume` 替代 `MoveFileExW` 的不覆盖语义。
- 扫描扩展与解码路由一致性：本模块拒绝 `.ogg`、接受 APE/Opus；PC9-A 需要保证扫描集合 `.mp3/.flac/.wav/.ape/.opus` 与 `decode.rs` 路由同步，否则会出现“上传成功但重扫 missing”或反之上传拒绝。`inspect_upload` 只对存在普通文件返回 `Ok`；调用前服务仍应做任务/临时路径安全校验（不依赖 Rust 做路径边界/防重解析点）。
- 注意 TOCTOU：`inspect_upload` 在 complete 的临时文件上做头部探测，调用方持有任务/目录锁并已完成哈希/大小校验；本函数不防并发修改文件。Ogg/WAV 严格校验可能拒绝带尾随标签的旧 Ogg 文件（继承 sidecar 限制）。

### 6.3 WB（S4-03 写回）

- `tag_replace(target, temp, backup)` 直接调用 `replace_file_with_backup`；其 `ReplaceOutcome.succeeded/win32_code/hresult` 只供日志/诊断，**不要**据此决定 rolled_forward/rolled_back；按 §5.6 重新读取目标 `FILE_ID_INFO` 与流式 SHA-256 分类后再决策。成功后目标 FileID 通常变为 temp 的 FileID、backup 保留原 FileID（本轮测试与 S2-03 一致）。
- 回滚：Dart 服务先校验 `backup` 的哈希==原始（及记录的身份）、路径边界/同目录/同卷/非重解析点，再调用 `move_replace_validated(backup, target)`；它只做 `MoveFileExW(backup, target, MOVEFILE_REPLACE_EXISTING)`（无 COPY_ALLOWED），不做任何业务校验或清理。调用前若 backup 已被外部删除/篡改，函数只返回 `NotFound`/安全错误，不替你判断 ambiguous。
- 同卷预检：`temp`/`backup`/`target` 必须同卷；可用 `same_volume`（或 `FileIdentity.volume_serial`）在调用 `ReplaceFileW` 前检查；S2-03 实测跨卷 backup 时 `ReplaceFileW` 返回 1175 且目标保持原样，但设计仍要求前置校验，不能依赖 1175 作为唯一防线（本机/其它文件系统可能不同）。`replace_file_with_backup` 总传 backup 指针，backup 同目录/同卷的要求由调用方保证。
- `free_bytes` 可用于磁盘空间预检（返回调用者可用字节）；`file_identity` 用于 `tracks.file_id_hex/volume_serial_hex` 记录（注意本模块输出 16 位无 `0x` 小写 hex，和 S2-03 探针 JSON 的 `0x…` 大写显示需统一）；`known_music_directory` 可作为默认上传目录的 Music 根。
- 写回标签的编码门禁/GBK 检查/`tag_write.rs` 属 S4-03 尚未实现；本任务只下沉了 `ReplaceFileW`/`MoveFileExW`/`FileIdInfo`/`free_bytes` 原语，没有实现标签写入或回读校验。

## 7. 复跑命令

```powershell
# 仓库根；PowerShell 5.1 需 ExecutionPolicy Bypass
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location native\rust_core; cargo fmt --all -- --check; cargo clippy --offline --all-targets -- -D warnings; cargo test --offline"

# 跨卷用例（输出 executed / not_executed 标记）
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location native\rust_core; cargo test --offline --lib fs_ops::tests::cross_volume_move_no_replace_is_reported_and_never_copies -- --nocapture"

# 可选：真实 sidecar ignored 用例（需 sidecar）；外层双引号内注意用 `$env 转义
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location native\rust_core; `$env:PM_FFMPEG_SIDECAR='D:\toolchains\ffmpeg-sidecar\bin'; cargo test --offline -- --ignored"
```

- 若需指定测试临时目录，设置 `PM_PC9B_TEST_TMP`；若需指定另一卷上已存在的可写基目录用于跨卷用例，设置 `PM_PC9B_OTHER_VOLUME`（测试会在其下创建唯一子目录并清理）。本轮未依赖这两个覆盖（使用默认 D: 基目录与 E: 根）。

## 8. 结论

PC9-B 的 Rust 原语（`fs_ops`）与上传内容探测（`upload_probe`）已实现并有 21 个新单测；最终 fmt/clippy/test/check 全绿，跨卷 D:→E: 与 junction 场景实际执行，既有 ignored sidecar 用例保持通过。FRB、Dart/PC 集成、真实上传流程、FAT/UNC/长路径、1175–1177 复现与完整音频解码仍明确留给后续任务/环境验证；本任务未提交 git，临时目录已清理。
