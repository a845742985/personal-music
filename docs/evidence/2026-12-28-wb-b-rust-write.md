# 2026-12-28 WB-B Rust/lofty 标签写回模块与编码门禁 — 证据

> 任务：task-22（WB-B Rust/lofty 标签写回模块、编码门禁与能力矩阵，暂不含 FRB）
> 基线：`main` HEAD `671c1d7`（PC9-B fs_ops/hash/upload_probe 已提交）
> 工作目录：`E:\AI内容\GitHub项目\personal-music`；未 git commit/push。
> 结论：mp3/flac/wav/ape/opus 五种 allowlist 格式均实测支持文本写（中文/emoji/清除/保留未改字段）与封面 Set/Keep/Remove，并在写后通过解码回归；`.ogg`/其他格式只读；GBK 可疑、非法 UTF-8、ID3v2 不可判定标志 → 整首只读。

## 1. 交付文件与边界

| 文件 | 状态 | 说明 |
| --- | --- | --- |
| `native/rust_core/src/tag_encoding.rs` | 新增（约 1500 行含测试） | 原始标签区编码检查（ID3v2.2/2.3/2.4、ID3v1、WAV ID3 chunk、FLAC/Opus/Ogg-Vorbis 注释、APEv2 item）；CP936/CP54936 经 Win32 `MultiByteToWideChar`/`WideCharToMultiByte` |
| `native/rust_core/src/tag_write.rs` | 新增（约 1900 行含测试） | `tag_capabilities` / `tag_write_temp` / `read_written_cover`；`tag_replace` / `tag_rollback` 薄封装；lofty 写回、回读校验、fsync、SHA-256 |
| `native/rust_core/tests/tag_writeback.rs` | 新增（约 900 行） | 真实夹具集成测试（复制到 D: 临时目录） |
| `native/rust_core/src/lib.rs` | 修改 | 注册 `pub mod tag_encoding;`、`pub mod tag_write;` |
| `native/rust_core/Cargo.toml` | 修改 | `windows`（target cfg(windows)）新增 feature `Win32_Globalization`；无新 crate、`Cargo.lock` 未变 |
| `native/rust_core/src/metadata.rs` | 修改（+54/-2） | `read_track_metadata(include_cover=true)` 为 APE 补二进制封面读取（`ApeFile` + `Cover Art (Front)` 优先）；否则 APE 写回封面后扫描路径不可见 |
| `native/rust_core/README.md` | 修改（追加 WB-B 章） | API、实测矩阵、门禁、错误码、限制、FRB 适配点、测试计数 |
| `docs/evidence/2026-12-28-wb-b-rust-write.md` | 新增 | 本证据 |

未修改：`apps/pc`、`services/pc_core`、`scripts`、开发文档、真实曲库/真实音乐文件。未生成 FRB 代码，未改 `apps/pc/rust`。

`git status --short native/rust_core`（收尾）：

```
 M native/rust_core/Cargo.toml
 M native/rust_core/README.md
 M native/rust_core/src/lib.rs
 M native/rust_core/src/metadata.rs
?? native/rust_core/src/tag_encoding.rs
?? native/rust_core/src/tag_write.rs
?? native/rust_core/tests/tag_writeback.rs
```

## 2. 公共 API（精确签名）

### tag_encoding

```rust
pub const REASON_ENCODING_SUSPECTED: &str = "ENCODING_SUSPECTED";
pub const REASON_ENCODING_UNVERIFIED: &str = "ENCODING_UNVERIFIED";

pub enum EncodingStatus { Clean, SuspectedGbk, InvalidUtf8, Unknown, Unverified }
impl EncodingStatus {
    pub const fn as_str(self) -> &'static str; // clean|suspected_gbk|invalid_utf8|unknown|unverified
    pub const fn is_clean(self) -> bool;
}
pub struct EncodingReport { pub status: EncodingStatus, pub suspicious_frames: u32 }
impl EncodingReport {
    pub const fn clean() -> Self;
    pub const fn is_clean(&self) -> bool;
    pub fn reason_code(&self) -> Option<&'static str>;
}
pub fn check_file_encoding(path: &Path) -> EncodingReport;
```

- `reason_code()` 映射：clean → None；suspected_gbk → `ENCODING_SUSPECTED`；其余非 clean → `ENCODING_UNVERIFIED`。
- `check_file_encoding` 无 `Result`：文件缺失/无法读 → status=`unknown`；扫描中途 I/O 失败 → `unverified`；永不 panic，不泄漏路径/标签文本。

### tag_write

```rust
pub const REASON_UNSUPPORTED_FORMAT: &str = "UNSUPPORTED_FORMAT";
pub const REASON_FORMAT_NOT_WRITABLE: &str = "FORMAT_NOT_WRITABLE";
pub const REASON_UNSUPPORTED_COVER: &str = "UNSUPPORTED_COVER";
pub const MAX_TITLE_CHARS: usize = 512;
pub const MAX_ARTIST_CHARS: usize = 512;
pub const MAX_ALBUM_CHARS: usize = 512;
pub const MAX_GENRE_CHARS: usize = 255;
pub const MIN_YEAR: u32 = 1000;
pub const MAX_YEAR: u32 = 9999;
pub const MIN_TRACK_NUMBER: u32 = 1;
pub const MAX_TRACK_NUMBER: u32 = 9999;
pub const MAX_COVER_BYTES: usize = 5 * 1024 * 1024;

pub enum TagWriteErrorCode {
    TrackMissing, UnsupportedFormat, FormatNotWritable, EncodingSuspected, EncodingUnverified,
    InvalidFields, CoverInvalid, CoverTooLarge, UnsupportedCover, AlreadyExists, InvalidPath,
    CopyFailed, TagWriteFailed, ReadbackMismatch, FsyncFailed, AccessDenied, FsError,
}
impl TagWriteErrorCode { pub const fn as_str(self) -> &'static str; }
pub struct TagWriteError { pub code: TagWriteErrorCode, pub message: String, pub os_code: Option<u32> }
impl TagWriteError { pub fn new(code: TagWriteErrorCode, message: impl Into<String>) -> Self; pub const fn code_str(&self) -> &'static str; }

pub struct TagCapabilities {
    pub readable: bool, pub writable: bool, pub playable: bool,
    pub format: Option<String>, pub reason: Option<String>,
    pub encoding: EncodingReport,
    pub cover_writable: bool, pub cover_reason: Option<String>,
    pub fields: Vec<String>,
}
pub struct TagChanges {
    pub title: Option<Option<String>>, pub artist: Option<Option<String>>,
    pub album: Option<Option<String>>, pub genre: Option<Option<String>>,
    pub year: Option<Option<String>>, pub track_number: Option<Option<String>>,
}
impl TagChanges { pub fn is_empty(&self) -> bool; }
pub enum CoverWrite { #[default] Keep, Remove, Set(PathBuf) }
pub struct WriteTempResult {
    pub written_sha256: String, pub size_bytes: u64, pub format: String,
    pub changed_fields: Vec<String>, pub cover_action: String,
}
pub use crate::fs_ops::ReplaceOutcome;

pub fn tag_capabilities(path: &Path) -> Result<TagCapabilities, TagWriteError>;
pub fn tag_write_temp(source: &Path, temp: &Path, changes: &TagChanges, cover: CoverWrite)
    -> Result<WriteTempResult, TagWriteError>;
pub fn tag_replace(target: &Path, temp: &Path, backup: &Path) -> Result<ReplaceOutcome, TagWriteError>;
pub fn tag_rollback(backup: &Path, target: &Path) -> Result<(), TagWriteError>;
pub fn read_written_cover(path: &Path) -> Result<Option<Vec<u8>>, TagWriteError>;
```

- 错误码字符串：`TRACK_MISSING`、`UNSUPPORTED_FORMAT`、`FORMAT_NOT_WRITABLE`、`ENCODING_SUSPECTED`、`ENCODING_UNVERIFIED`、`INVALID_FIELDS`、`COVER_INVALID`、`COVER_TOO_LARGE`、`UNSUPPORTED_COVER`、`ALREADY_EXISTS`、`INVALID_PATH`、`COPY_FAILED`、`TAG_WRITE_FAILED`、`READBACK_MISMATCH`、`FSYNC_FAILED`、`ACCESS_DENIED`、`FS_ERROR`。
- `TagChanges`：外层 None 不改；内层 None 清除；Some 设置。`year`/`track_number` 为规范十进制字符串（`"2024"`/`"7"`），写入为原生 date/track，回读数值比较。`changed_fields` 用 wire 名 `trackNumber`。
- 校验：title/artist/album ≤512 Unicode 标量值，genre ≤255；拒绝空串/纯空白/控制字符；year 1000..=9999；trackNumber 1..=9999；非规范数字拒绝。
- 封面：`Set(PathBuf)` 只接受规范化 JPEG（`FF D8 FF` 开头、`FF D9` 结尾、≤5 MiB）；PNG/GIF/BMP/WebP/TIFF → `UNSUPPORTED_COVER`；缺失/损坏/截断 → `COVER_INVALID`；超限 → `COVER_TOO_LARGE`。`Keep` 保留全部图片；`Remove` 清空全部图片；`Set` 替换 `CoverFront`，其他 picture 类型保留。
- 安全：所有 `message` 为固定英文安全文本（`INVALID_FIELDS` 仅附字段名；`READBACK_MISMATCH` 仅附字段/`cover`/`tags`/`format`），I/O 失败附 `os_code`；`tag_replace`/`tag_rollback` 透传 `fs_ops` 的“操作+base name+win32 码”。无完整路径、目录、标签值/封面字节。

## 3. 实测能力矩阵（真实夹具，D: 临时目录往返）

能力探测原始日志（`cargo test --offline --test tag_writeback -- --test-threads=1 --nocapture`）：

```
CAPABILITY format=mp3 readable=true writable=true playable=true detected=Some("mp3") reason=None encoding=clean suspicious_frames=0 fields=["title", "artist", "album", "genre", "year", "trackNumber"] cover_writable=true cover_reason=None
CAPABILITY format=flac readable=true writable=true playable=true detected=Some("flac") reason=None encoding=clean suspicious_frames=0 fields=["title", "artist", "album", "genre", "year", "trackNumber"] cover_writable=true cover_reason=None
CAPABILITY format=wav readable=true writable=true playable=true detected=Some("wav") reason=None encoding=clean suspicious_frames=0 fields=["title", "artist", "album", "genre", "year", "trackNumber"] cover_writable=true cover_reason=None
CAPABILITY format=ape readable=true writable=true playable=true detected=Some("ape") reason=None encoding=clean suspicious_frames=0 fields=["title", "artist", "album", "genre", "year", "trackNumber"] cover_writable=true cover_reason=None
CAPABILITY format=opus readable=true writable=true playable=true detected=Some("opus") reason=None encoding=clean suspicious_frames=0 fields=["title", "artist", "album", "genre", "year", "trackNumber"] cover_writable=true cover_reason=None
CAPABILITY format=ogg-extension readable=true writable=false playable=false detected=Some("opus") reason=Some("UNSUPPORTED_FORMAT") encoding=clean cover_writable=false
```

| 格式 | 文本写 | 封面 Set/Keep/Remove | 写后解码回归（实际执行） |
| --- | --- | --- | --- |
| .mp3（Mpeg/ID3v2；现有 v2.3 保留 v2.3，新标签 v2.4） | 通过（中文/emoji/清除/保留） | 通过（APIC） | Symphonia `decode_file`：66150 帧、0 skipped、44100 Hz |
| .flac（Vorbis comments + picture block） | 通过 | 通过 | Symphonia：66150 帧、0 skipped、44100 Hz |
| .wav（RIFF + ID3v2 chunk） | 通过 | 通过（APIC） | Symphonia：66150 帧、0 skipped、44100 Hz（每个阶段后） |
| .ape（APE tag；封面为二进制 `Cover Art (Front)` item） | 通过 | 通过 | sidecar：66150 帧、0 skipped、44100 Hz |
| .opus（OpusTags/METADATA_BLOCK_PICTURE） | 通过 | 通过 | sidecar：72000 帧、0 skipped、48000 Hz |

- 解码日志统计：`SYMPHONIA_DECODE executed`（mp3×6、flac×6、wav×6、含既有夹具）、`SIDECAR_DECODE executed format=ape frames=66150`（×6）、`SIDECAR_DECODE executed format=opus frames=72000`（×6）；见“解码回归”测试。`PM_FFMPEG_SIDECAR` 未设置时 sidecar 分支打印 `SIDECAR_DECODE not_executed format=...`，不静默通过（本机运行由 `scripts/env.ps1` 设置，实际执行）。
- 既有夹具 Keep：`tagged_cover.mp3`（内嵌 PNG）、`tagged_cover.flac`（内嵌 JPEG）、`tagged_nocover.wav` 写文本后封面哈希不变，artist/album/genre/year/track 保持；全部解码通过。
- `.ogg`（内容为 Opus）：readable=true、playable=false、writable=false、reason=`UNSUPPORTED_FORMAT`、cover_writable=false、fields=[]。`tag_write_temp` 返回 `UNSUPPORTED_FORMAT` 且不产生 temp。
- temp 已存在 → `ALREADY_EXISTS`，原 temp 内容不变；temp==source → `INVALID_PATH`；缺失/目录 → `TRACK_MISSING`；垃圾/错配/不支持 → `UNSUPPORTED_FORMAT`；封面 4 类错误；字段 6 类错误均不产生 temp 且 source 哈希不变。

### 写回/回读内部行为

- 复制：`std::io::copy` 流式 source→temp，temp 用 `OpenOptions::create_new(true)` 创建（不覆盖），复制后 `flush`，写标签后 `sync_all`。
- 写标签：lofty `WriteOptions::new().lossy_text_encoding(false).implicit_truncation(false).remove_others(false).respect_read_only(true)`；只写主标签。MP3/WAV → ID3v2；FLAC/Opus → Vorbis comments；APE → `ApeFile`/`ApeTag` 直读直写（避免通用 `Tag` 丢封面二进制 item）。
- 回读：重新打开 temp，验证请求字段相等/清除字段不存在/未请求六字段不变；Keep 比对所有图片 (type, mime, SHA-256) 多重集；Remove 断言无图片；Set 断言非 front 图片保留 + 恰有一个 front 且 SHA-256 等于输入 JPEG。
- 新主标签构建：当主标签缺失或为空但存在次级标签（如仅 ID3v1）时，先把旧标签的六个字段和图片 seed 进新主标签再应用变更，防止“建立主标签后读不到旧字段/封面”。
- 失败清理：复制之后任何失败都 `remove_file(temp)`；返回 `READBACK_MISMATCH`/`TAG_WRITE_FAILED`/`FSYNC_FAILED`/`FS_ERROR` 等。
- 写后哈希：`hash::sha256_file(temp)` 的 64 位小写 hex + 文件大小，与 `WriteTempResult` 一致（测试断言）。

## 4. 编码门禁实现与证据

实现要点（详见 `tag_encoding.rs` 模块文档与 README）：

- 容器：MP3（开头 ID3v2 + 尾部 APEv2 + ID3v1）、WAV（RIFF `id3 ` chunk）、FLAC（metadata block type 4，跳过可选前导 ID3v2）、Ogg（先 `sidecar::validate_ogg_container`，再重组第一个逻辑流的前两个 packet；支持 `OpusHead`/`OpusTags` 与 Vorbis）、APE（尾部 APEv2 footer/header + item）。
- ID3v2.2/2.3/2.4：遍历全部帧，严格校验帧头/帧长/边界/flags；文本帧 = `T*`、`COMM`、`USLT`（v2.2 `COM`/`ULT`、`TXX`），逐帧按声明编码（0 Latin-1、1 UTF-16 BOM、2 UTF-16BE、3 UTF-8）严格解码并回编码比对；v2.2/v2.3 只允许 0/1，v2.4 允许 0..3；`COMM`/`USLT` 的 3 字节语言与 UTF-16 描述/文本分段处理。
- Latin-1 帧非 ASCII → CP936（失败回退 CP54936）严格解码 + 回编码，解出 CJK/全角/中文标点 → `suspected_gbk`；否则 clean。
- ID3v2 标签级 flags：unsync（0x80）、扩展头（0x40）、v2.2 压缩、experimental（0x20）、保留位 → `unverified` 并停止帧遍历；v2.4 footer 允许。帧级格式 flags 非 0（压缩/加密/分组/帧 unsync/DLI）或未知状态位 → `unverified`；未知非文本帧 ID → `unverified`。
- ID3v1：固定 128 字节只作可疑来源（支持 ID3v1.1 28 字节 comment）；非 ASCII 严格 GBK 解出 CJK → `suspected_gbk`；纯 ASCII 不影响；非 Windows 非 ASCII → `unverified`。
- APE item：flags bit0=read-only，bits1-2=type（0 text、1 binary、2 locator、3 reserved）；text/locator 严格 UTF-8，非法 → `invalid_utf8`；binary 跳过；reserved/结构错 → `unverified`。
- Vorbis comment：vendor 与每条 comment 严格 UTF-8；结构/长度/键校验；非法 → `invalid_utf8`，结构错误 → `unverified`；接受 OpusTags/FLAC 块尾部 0 padding；Ogg Vorbis 接受 `0x01` framing 字节。
- 上限：ID3v2 ≤32 MiB、≤4096 帧；APE/FLAC 注释块 ≤16 MiB；Ogg ≤256 页、重组包 ≤2 MiB；超限 fail-closed。
- 非 Windows：无 Win32 代码页 API；Latin-1 非 ASCII 帧/ID3v1 非 ASCII 字段 → `unverified`（只读）；UTF-8/UTF-16 检查仍可移植运行。

编码测试日志（真实/构造夹具）：

```
ENCODING gbk status=suspected_gbk suspicious_frames=1
CAPABILITY format=mp3-gbk writable=false playable=true reason=Some("ENCODING_SUSPECTED") encoding=suspected_gbk cover_writable=false fields=[]
CAPABILITY format=mp3-unsync readable=true playable=true writable=false reason=Some("ENCODING_UNVERIFIED") encoding=unverified
ENCODING flac-invalid-utf8 status=invalid_utf8 suspicious_frames=1
CAPABILITY format=flac-invalid-utf8 readable=true playable=true writable=false reason=Some("ENCODING_UNVERIFIED") encoding=invalid_utf8
ENCODING opus-invalid-utf8 status=invalid_utf8 suspicious_frames=1
CAPABILITY format=opus-invalid-utf8 readable=true playable=true writable=false reason=Some("ENCODING_UNVERIFIED") encoding=invalid_utf8
ENCODING ape-gbk status=invalid_utf8 suspicious_frames=1
CAPABILITY format=ape-invalid-utf8 readable=false playable=false writable=false reason=Some("ENCODING_UNVERIFIED") encoding=invalid_utf8
```

- GBK 夹具：从 `fixtures/audio/tone_44100_stereo.mp3` 剥离原 ID3v2，拼上构造的 ID3v2.3 标签（TIT2 编码 0 + CP936 字节 `D6 D0 CE C4` = “中文”）；`tag_write_temp` 即使请求为空/仅封面也返回 `ENCODING_SUSPECTED`，不产生 temp，源文件哈希不变。
- UTF-16 干净夹具（TIT2 编码 1 + BOM “中文标题”）与 UTF-8 干净夹具（ID3v2.4 编码 3）→ clean；UTF-16 夹具实际写回标题成功。
- flags 夹具：ID3v2.3 头 flags=0x80（unsync）→ `unverified`，capabilities readable=true/playable=true/writable=false，reason=`ENCODING_UNVERIFIED`，write 拒绝。
- 非法 UTF-8 FLAC：修改夹具 VORBIS_COMMENT 首个 comment 最后一个字节为 0xFF；`check_file_encoding`=invalid_utf8（suspicious_frames=1）；lofty/upload_probe 仍能读取（readable/playable=true），capabilities 只读 reason=`ENCODING_UNVERIFIED`，write 拒绝。
- 非法 UTF-8 Opus：把夹具 OpusTags 的 `encoder=`/`ENCODER=` 值首字节改为 0xFF；结果同上（readable/playable=true、只读、write 拒绝）。
- APE GBK：在真实 APE 夹具尾部追加 APEv2 tag（text item Title = `D6 D0 CE C4`）；`check_file_encoding`=invalid_utf8；lofty 读失败 → readable=false/playable=false，capabilities 只读 reason=`ENCODING_UNVERIFIED`，write 拒绝。
- 单元测试还覆盖：v2.2/v2.3 编码限制、UTF-16 缺 BOM/奇数/孤立代理、ID3v2.3 UTF-8 非标准编码 → unverified、帧级压缩位、未知帧 ID、已知非文本帧跳过、Vorbis comment 结构/键/非法 UTF-8、APE binary/text 类型、ID3v1 GBK、>4096 帧与大标签上限。

## 5. 夹具方法与写入范围

- 测试源夹具只读：`fixtures/audio/tone_{44100,48000}_stereo.{mp3,flac,wav,ape,opus}`、`fixtures/audio/tone_44100_mono.wav` 仅用于复制；`native/rust_core/tests/fixtures/tagged_cover.{mp3,flac}`、`tagged_nocover.wav` 仅用于 Keep 既有封面/标签；JPEG 封面输入取自 `tagged_cover.flac` 的嵌入 JPEG（646 字节，SHA-256 `3592dac0e5e319251a54bda6b6c1c6e698da8782dee93344b5eb300618b40e42`）。
- 临时根：`D:\pm-wb-b-test-root\<pid>-<seq>-<label>`（可由 `PM_WB_TEST_TMP` 覆盖；D: 不存在时回退系统临时目录）；每个测试 `Drop` 删除自己的目录；不写仓库夹具、不写真实曲库、不提交大夹具。
- 合成的 GBK/UTF-16/UTF-8/unsync MP3、非法 UTF-8 FLAC/Opus、GBK APE 均由测试即时在 D: 临时目录构造/改写字节；不改动仓库内夹具。
- 写后替换使用 `tag_replace`（`ReplaceFileW`）验证：target 哈希=written_sha256、backup 哈希=原文件；测试结束删除 backup；另用 `tag_rollback` 恢复并验证字节回到原始。
- 收尾检查 `D:\pm-wb-b-test-root` 下无残留（测试进程结束）；手工探针目录 `D:\pm-wb-b-probe*` 已删除。

## 6. 命令与计数（本机 2026-12-28）

环境：`powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; ..."`（MSVC stable 1.101.0；`CARGO_TARGET_DIR=D:\toolchains\cache\cargo-target-msvc`；`PM_FFMPEG_SIDECAR=D:\toolchains\ffmpeg-sidecar\bin`）。

```powershell
cd native\rust_core
cargo fmt --all -- --check
cargo clippy --offline --all-targets -- -D warnings
cargo test --offline
cargo test --offline -- --ignored
cargo test --offline --test tag_writeback -- --test-threads=1 --nocapture
```

结果：

- `cargo fmt --all -- --check`：exit 0。
- `cargo clippy --offline --all-targets -- -D warnings`：exit 0（`Finished` 无 warning；期间出现另一任务占用 cargo build 锁的等待，不影响结果）。
- `cargo test --offline`：**173 passed + 5 ignored**。分项：lib **148 passed/5 ignored**；main 0；bin `writeback_probe` 4；集成 `tests/tag_writeback.rs` 7；集成 `tests/writeback_probe.rs` 14；doc 0。
- 基线（HEAD `671c1d7`，PC9-B）：**149 passed + 5 ignored**（lib 131+5 ignored、bin 4、集成 14）。净增 24 个测试：tag_encoding 12、tag_write 5、tag_writeback 集成 7。
- `cargo test --offline -- --ignored`（env.ps1 已设 `PM_FFMPEG_SIDECAR`）：**5 passed/0 failed**（既有的真实 sidecar 解码/校验用例，未回归）。注：用 PowerShell `Select-Object -First 1` 截取该输出时上游会提前停止，`$LASTEXITCODE` 显示 -1；测试本身结果为 5 passed/0 failed（此前完整输出运行已确认 exit 0）。
- `tag_writeback` 集成运行（`--test-threads=1 --nocapture`）：**7 passed/0 failed**；日志确认 Symphonia/FFmpeg sidecar 解码实际执行（见 §3）。

测试改动统计：lib 新增 17 个（12+5），集成新增 7 个；原有 131+5/lib、4/bin、14/集成、5 ignored 全部保持通过。

## 7. 已验证 / 未验证与限制

已验证：

- 五格式能力探测（readable/writable/playable/format/reason/encoding/cover_writable/cover_reason/fields）与真实日志；
- 五格式文本写中文/emoji、清空字段、保留未请求字段的写后回读与 `metadata::read_track_metadata` 外部读取；
- 五格式封面 Set/Keep/Remove 的回读哈希/MIME/字节与 metadata 读取；既有夹具 Keep 封面哈希不变；
- 源文件在 write_temp 前后哈希不变；temp 已存在拒绝；temp==source 拒绝；所有失败路径不残留 temp；
- 写后 mp3/flac/wav 全量 Symphonia 解码 + ape/opus sidecar 解码（本机 `PM_FFMPEG_SIDECAR` 已设置，实际执行；未设置时显式 not_executed）；
- tag_replace/replace_file_with_backup 与 tag_rollback/move_replace_validated 的包装行为（成功替换、备份哈希、回滚恢复原始字节）；
- GBK 可疑、UTF-16/UTF-8 clean、unsync 不可判定、FLAC/Opus Vorbis comment 非法 UTF-8、APE text item GBK、ID3v1 GBK；
- ID3v2 帧级 flags、未知帧、压缩、v2.2/v2.3/v2.4 编码规则、大标签/多帧边界（单元测试）；
- 错误码/消息安全（不含路径/标签值；单测断言无效值不出现在消息中）。

未验证 / 限制：

- 非 Windows 目标未实际编译/运行（仅 cfg 桩；GBK 相关帧 fail-closed 为 `unverified`）。
- 未测 FAT32/exFAT/ReFS/SMB/UNC、只读属性/ACL 拒绝、磁盘满（`COPY_FAILED`/`FSYNC_FAILED` 路径未用真实故障注入触发）、文件被占用/共享冲突、并发写同一文件、超长路径、>2 GiB 文件；空间预检留给调用方，Rust 内未做。
- 未在真实曲库/真实音乐文件上运行；夹具都是 1.5 s 合成 440 Hz 正弦；未测真实专辑封面（大 JPEG/PNG/多图片）、多值字段、未知帧的实际第三方文件；未做性能/内存基准。
- 播放回归只测 `decode::decode_file` 全量解码（WAV/MP3/FLAC）+ sidecar（APE/Opus），未单独测播放中 seek、WASAPI 播放或播放器占用句柄；编码门禁只扫主标签原始字节（不校验音频帧完整性、不覆盖 FLAC 前导 ID3v2、WAV INFO/LIST）；未做 ID3v2.4 footer 实文件、v2.2 实文件（仅构造单测）。
- 未实现 GBK 显式转码（V1 设计不做）；`INVALID_FIELDS` 的 512/255/年份/track 上限为 S2-05 初值，lead/WB-D 可冻结调整；未做 locale 级 CJK 判定（CP936/CP54936 + CJK/全角/中文标点范围），存在可接受的误判只读。
- `metadata.rs` 的 APE 封面读取为本次小改，仅验证了本模块写出的 APE 封面与合成夹具，未对真实 APE+封面曲库做扫描回归；lofty 0.26 对 APE 的二进制封面读取仍依赖 `Picture::from_ape_bytes`（已实测可还原本模块写入的 JPEG）。
- 未改 FRB/Dart；`TagChanges` 三态、`CoverWrite` 枚举、`EncodingStatus` 枚举到 Dart 的映射由后续 FRB 任务实现（建议见 §8）。

## 8. 给 WB-A / FRB 的契约说明

1. **编码门禁**：`TagCapabilities.encoding.status` 取 `EncodingStatus::as_str()`；`reason` 是字符串（`ENCODING_SUSPECTED`/`ENCODING_UNVERIFIED`/`UNSUPPORTED_FORMAT`/`FORMAT_NOT_WRITABLE`）。任一非 clean → `writable=false`、`cover_writable=false`、`fields=[]`；不允许只改干净字段。
2. **能力字段**：`readable`/`playable` 分开；`playable` 复用上传探针语义（内容嗅探+结构+lofty 属性）；`format` 为内容嗅探名（`.ogg` 内容为 Opus 时实测 `Some("opus")`，但 `writable=false`/`reason=UNSUPPORTED_FORMAT`/`playable=false`）。`TagCapabilities` 不带当前字段值；UI/快照仍需既有 metadata 读取或 DB。
3. **`TagWritePlatform` 建议接口映射**：`capabilities(path)` → `tag_capabilities`；`writeTemp({source,temp,changes,cover})` → `tag_write_temp`（三态字段需保留：未改/清除/设置；`CoverWrite::{Keep,Remove,Set(path)}`）；`replaceTarget` → `tag_replace`（outcome.succeeded 仅诊断，必须重读目标/备份哈希+身份再决策）；`identity`/`sha256File`/`freeBytes`/`sameVolume` 用已有 `fs_ops`/`hash`。
4. **错误**：建议 FRB 返回 `CODE: message` 或结构体 `{code,message,osCode?}`；`FsError` 的 message 只含 base name 与 Win32 码，可直接透传；日志不写路径/标签值/封面字节。`READBACK_MISMATCH`/`TAG_WRITE_FAILED` 不应带出 lofty 原始错误（可能含标签内容）。
5. **备份/回滚**：Rust 不决定前滚/回滚，不删 backup；`tag_replace` 透传 `ReplaceOutcome`；`tag_rollback` 只调用 `MoveFileExW(REPLACE_EXISTING)` 薄封装，调用方必须先验证 backup 哈希=原始、路径边界、同卷（S2-03 结论不由 Rust 改变）。
6. **封面缓存/验证**：`read_written_cover(path)` 按 front 优先、否则首个非空图片返回字节（APE 走二进制 item 读取）；WB-A 可用它核对写入后封面 SHA-256。`WriteTempResult.written_sha256`/`size_bytes` 对应新文件内容与大小，`changed_fields` 用 `trackNumber`。
7. **未提供的字段**：无 lyrics/albumArtist/discNumber 写回；无显式转码；无批处理；`tag_write_temp` 不检查同卷/空间/锁（由调用方按设计前置校验）；`temp` 必须由调用方按 `.pm-writeback-<jobId>.tmp` 约定传入且不存在。
8. **FRB 类型注意**：`Path`/`PathBuf` 用 `String`；`EncodingReport.suspicious_frames` u32；`size_bytes` u64 在 Dart/JSON 需注意 53 位安全（当前文件规模安全）；`os_code` Option<u32>。本任务未生成 FRB 绑定。

## 9. 实现期间发现并修正的问题（避免后续复踩）

- lofty 0.26 写 APE 二进制 item 的 flags：type 位在 bits1-2（binary = 2<<1 = 4，实测写出的 cover item flags=2 表示 `(flags>>1)&3 == 1` binary），不是 APEv2 文档常见的 bits0-1；首版按 bits0-1 解析会把封面二进制当 UTF-8 文本误判 `invalid_utf8`。已修正并有单测/集成覆盖。
- lofty 写 Opus 封面时 OpusTags 包尾部用 NUL 填充到页边界（实测包长 8160，注释结束于 1076）；编码门禁必须允许尾部全 0 padding，否则写后能力探测会把自己写出的文件判 `unverified`。已修正。
- lofty 0.26 的通用 `Tag` 读 APE 时 `pictures()` 为空（封面是 `Cover Art (...)` 二进制 item，转通用 Tag 后只留在 companion）；写回 APE 必须用 `ApeFile`/`ApeTag` 直读直写；读取路径 `metadata.rs` 已补 APE 封面提取。
- `Probe::new` 与 `Probe::open` 的文件类型嗅探在 `.ogg` 扩展名上会按内容识别 Opus；能力探测对不允许扩展不调用 upload_probe，直接探针报告 readable/format 但 writable/playable=false。
- ID3v2.3 的编码 2/3 非标准：按 `unverified` 处理；ID3v2.4 才允许 2/3。

## 10. 备注

- 本任务只做 native/rust_core 库模块与文档；未触碰 `apps/pc`、`services/pc_core`、`scripts`、开发文档；未改真实曲库。
- 另一并行任务 pc9-frb-bridge 会编译 `native/rust_core`；本次改动期间保持可编译（tag_encoding/tag_write 在每次编辑后立即 `cargo check`/`cargo test` 通过）。
- 复现本证据：`powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location native\rust_core; cargo test --offline --test tag_writeback -- --test-threads=1 --nocapture"`。
