# S4-03 标签写回服务设计（Rust/lofty 能力 + Dart 服务 + 未来 App3 HTTP 后端）

> 2026-12-28 ｜ 设计稿（只读分析产出，尚未实现）｜ 基线：`main` HEAD `1d58141` + 第 10 轮工作树未提交的 S2-04（schema v6）与 S2-01/S2-03 改动。
> 依据：`docs/开发计划/01` §2.2/§3.4、`02` S4-03/S4-04、PRD §3.7、`docs/evidence/2026-12-28-pc-s2-03-writeback.md`、`2026-12-28-pc-s2-03-qa.md`、`services/pc_core` v6 源码、`native/rust_core/src/metadata.rs`、`bin/writeback_probe.rs`、lofty 0.26 本地 crate 源码/SUPPORTED_FORMATS。

## 0. 结论摘要

- **PC 唯一写入者、一个服务出口**：Dart `TagWriteService`（pc_core）+ Rust `tag_write`（lofty 写入/回读/编码检查/文件原语，FRB 注入）。PC 标签编辑器 UI 不做（1.x），App3 是本服务的未来 HTTP 前端；本轮把服务 API 与 App3 HTTP 最小契约冻结，HTTP 可延后到 S4-04。
- **全有或全无**：文本与封面在同一个任务、同一次临时文件写入、同一次 DB 事务中提交；版本只 +1 一次；任何失败都不改原文件、不改库、不递增版本。
- **同目录临时副本 → lofty 写入 → 回读校验 → fsync → 替换前复核 → ReplaceFileW(backup) → 最终 FileID → DB 事务 → 清理备份**。继续遵守 S2-03 结论：同卷、不把 ReplaceFileW 当原子保证、不看错误码判状态、只按 journal/哈希/身份判定。
- **journal 在 SQLite `tag_write_jobs` 中**，状态 `preparing → replacing → finalizing → completed`（另有 `rolling_back / failed / rolled_back`）；终态只增不减。设计吸收 S2-03 QA 三个 P2：跨卷测试不可静默跳过、恢复中新增 `rolling_back` 中间态、journal 只存根内相对路径并强制校验。
- **v7 一次迁移**（与 PC9 共用）：`tracks` 增 `metadata_version/volume_serial_hex/file_id_hex/content_sha256` + `tag_write_jobs` + `cover_stage`。旧行 `metadata_version=1`、身份为空（路径回退）。
- **GBK/遗留编码可疑 = 只读**：Rust 在写前做整帧解码检查；任一文本帧可疑则整首只读，不做“只改能解码的字段”，V1 不做转码 UI（1.x）。
- **范围缺口需 lead 决定**：PRD/计划 V1 App3 字段含“歌词（LRC）”，但当前 schema 没有 lyrics 列、PC 1.x 才做歌词；本设计第一版契约**不含 lyrics**（见 §2、§9）。
- App3 未来契约：能力随曲目快照返回；`PATCH` 带 `If-Match: "<metadataVersion>"` 与 `Idempotency-Key`；412 返回最新快照；封面先 `POST /api/covers/stage`（TTL 2 小时）再与文本同一次 PATCH 提交。

## 1. 现状事实与已冻结结论

| 事实 | 证据/含义 |
| --- | --- |
| schema v6；tracks 无 metadata_version、无文件身份、无 content_sha256、无 lyrics | `app_database.dart:45-106, 251-273`；PC1.x 才做本地/在线歌词 |
| 读标签走 lofty 0.26（`metadata.rs`），FRB 薄层在 `apps/pc/rust/src/api/metadata.rs`；pc_core 用注入的 `AudioMetadataReader` | 写回沿用同一分层：pc_core 不直接依赖 FRB |
| S2-03 探针（只在 bin 内）：`ReplaceFileW(target,temp,backup)` 同卷可用，目标 FileID 变为替换文件 FileID；1175 仅跨卷 backup 实测；1176/1177 仅映射；恢复不依赖错误码按内容哈希 | 生产化必须重写为流式/结构化库代码，不引用 93KB 探针 bin |
| S2-03 QA P2 三项：跨卷测试在缺第二卷时静默通过（P2-1）；恢复过程崩溃未验证且 rollback 中间窗口会降级为 failed（P2-2）；`recover` 完全信任 journal 绝对路径（P2-3）；P3-1 完成判定未强制身份一致 | 本设计 §5.7 逐条给出对策 |
| lofty 0.26 实际能力（本地 crate 源码/SUPPORTED_FORMATS 核对）：FileType 含 Mpeg/Flac/Wav/Ape/Opus/Vorbis 等；primary tag：MP3→ID3v2、FLAC/Opus/Ogg Vorbis/Speex→VorbisComments、APE→APE tag、WAV→ID3v2；ID3v2 对 Ape/Flac/Mpc 只读；APE tag 支持 Mpeg/Mpc/WavPack/Ape；Vorbis comments 支持 Flac/Opus/Speex/Vorbis | 支持写回的标签类型与格式按此表；WMA/ASF lofty 不支持（不可依赖读） |
| lofty `WriteOptions` 默认 `lossy_text_encoding=true / implicit_truncation=true` | 必须显式关闭：无法无损写入时失败，不静默丢字/截断 |
| APE 图片为二进制 item（按 PictureType 区分），Vorbis/FLAC 封面为图片块；WAV 封面走 ID3v2 APIC | APE/WAV/Opus 的封面写入与回读**需真实夹具验证**；失败时只读该格式封面（capabilities.coverWritable=false），不阻塞文本写回 |
| Rust 依赖无 sha2、encoding_rs；windows 0.62.2 已有（可加 Win32_Globalization feature 用系统代码页） | 流式 SHA 用自包含实现或经许可检查引 sha2；GBK 检测/解码用 Windows `MultiByteToWideChar(936/54936)`，避免新增大映射表依赖 |
| 配对 token 仅内存；PC App 不启 HTTP；库/歌单无 HTTP 端点 | S4-03 先交付服务；HTTP 依赖 S3 服务宿主，App3 UI 属 S4-04 |
| 封面缓存内容寻址并派生 128/256/512 变体；`pruneUnreferencedCovers()` 可清孤儿；扫描只认 mp3/flac/wav（需与解码/上传统一） | 写回成功改 tracks 的 cover_rel_path/mime/sha；旧文件由 prune 回收，变体随新 sha 生成 |

## 2. 范围与不做

**做**：Rust 写回能力（能力探测、格式/编码门禁、临时副本写入、回读、fsync、替换原语、最终 FileID、流式 SHA）、Dart `TagWriteService`（prepare/apply/recover、journal、锁、按钮式幂等、412、版本/身份/封面缓存更新）、`cover_stage` 暂存与 TTL；v7 表/列（与 PC9 共用迁移）；HTTP 契约（能力/PATCH/封面暂存）与错误码；复制文件上的故障注入测试。
**不做**：PC 标签编辑器 UI（1.x）；批量编辑；文件重命名/移动/格式转换/转码 UI（1.x）；CUE 编辑（V1 数据模型不含 CUE 虚拟曲目，物理共享文件一律只读的规则保留）；Android 写文件（App 只发 PATCH）；在线/本地歌词与歌词写回（1.x）；GBK 显式转码与回滚副本 UI（1.x）；SSE/设备 CRUD/通用幂等表；把文本写成功但封面失败当成功。
**首版字段**：title、artist、album、genre、year、trackNumber（+封面）。albumArtist/discNumber 当前 App3 需求未列，不纳入首版（后续加列时按白名单扩展）。**lyrics 不在首版**：当前 tracks 无列、无读取/展示路径，PRD §3.7/01 §2.2 的“歌词”与 PC 1.x 歌词范围冲突，需 lead/所有者确认后再加（加时需新增 tracks.lyrics + 扫描/显示 + 写回字段，不能默默漏做）。

## 3. 数据模型（v7，与 PC9 共用一次迁移）

```sql
-- 与 pc9-upload-design.md 同一 v7；下列列/表不允许另有 v8 版本
ALTER TABLE tracks ADD COLUMN content_sha256 TEXT;          -- 小写64hex；写回后=新文件内容，改标签前用于去重
ALTER TABLE tracks ADD COLUMN metadata_version INTEGER NOT NULL DEFAULT 1;
ALTER TABLE tracks ADD COLUMN volume_serial_hex TEXT;       -- FILE_ID_INFO.VolumeSerialNumber，16 hex
ALTER TABLE tracks ADD COLUMN file_id_hex TEXT;             -- FILE_ID_INFO.FileId，32 hex

CREATE TABLE cover_stage (
  id TEXT NOT NULL PRIMARY KEY,            -- UUID v4；也是暂存文件名
  sha256 TEXT NOT NULL,                    -- 规范化后的 JPEG 内容 hash
  mime TEXT NOT NULL,                      -- 固定 image/jpeg（暂存时统一转码）
  size_bytes INTEGER NOT NULL,
  rel_path TEXT NOT NULL,                  -- 相对 app 数据目录 cover_stage/：<id>.jpg
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,             -- created_at + 2h
  claimed_by_job_id TEXT NULL              -- 原子认领；NULL=未用
);

CREATE TABLE tag_write_jobs (
  id TEXT NOT NULL PRIMARY KEY,            -- UUID v4；临时/备份文件名由它派生
  track_id TEXT NOT NULL REFERENCES tracks(id),
  request_id TEXT NOT NULL,                -- 客户端幂等键（8-64 个 [A-Za-z0-9_-]）
  request_fingerprint TEXT NOT NULL,       -- trackId + baseVersion + 规范化 changes + cover 决定的 SHA-256
  state TEXT NOT NULL,                     -- preparing|replacing|rolling_back|finalizing|completed|failed|rolled_back
  base_version INTEGER NOT NULL,
  target_version INTEGER NOT NULL,         -- base_version + 1
  fields_json TEXT NOT NULL,               -- 仅改动的文本字段（规范 JSON；空对象=只改封面）
  cover_action TEXT NOT NULL,              -- keep|set|remove
  cover_stage_id TEXT NULL,                -- cover_action=set 时必填
  cover_sha256 TEXT NULL,                  -- set 时新封面的内容 hash（封面缓存文件名前缀）
  root_id TEXT NOT NULL,                   -- 目标文件所属库根
  relative_path TEXT NOT NULL,             -- 目标曲目 root 相对路径（posix）
  temp_name TEXT NOT NULL,                 -- ".pm-writeback-<jobId>.tmp"（与目标同目录，仅基名）
  backup_name TEXT NOT NULL,               -- ".pm-writeback-<jobId>.bak"（与目标同目录，仅基名）
  original_sha256 TEXT NOT NULL,           -- prepare 时原文件整文件流式 SHA
  written_sha256 TEXT NULL,                -- 临时文件写完后回读/hash
  original_volume_serial_hex TEXT NULL, original_file_id_hex TEXT NULL,
  final_volume_serial_hex TEXT NULL, final_file_id_hex TEXT NULL,
  error_code TEXT NULL, error_message TEXT NULL,
  recovered INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, terminal_at INTEGER NULL,
  UNIQUE(request_id)
);
CREATE UNIQUE INDEX uq_tag_jobs_active_track ON tag_write_jobs(track_id)
  WHERE state IN ('preparing','replacing','rolling_back','finalizing');
CREATE INDEX idx_tag_jobs_state_updated ON tag_write_jobs(state, updated_at);
CREATE INDEX idx_cover_stage_expires ON cover_stage(expires_at);
```

- **metadata_version 语义**：首次入库=1；每次成功写回在同一 DB 事务中 +1（且只 +1）。**扫描也要维护它**：`_rescanRoot` 若更新了标签/封面字段（或文件身份/内容变化被重读）则 +1；整行无变化则不动。这样 App 的 412 才能挡住“PC 上外部改标签 + 重扫”后的旧草稿。扫描改文件时 `content_sha256` 置 NULL（懒重算），写回成功后写新值。旧行/迁移行按 1 起算。
- **文件身份**：`volume_serial_hex + file_id_hex` 来自 `FILE_ID_INFO`（S2-03 已实测 128 位）；取不到→两列 NULL，身份降级为 root+relative_path（明确标注），恢复/完成判定仍以内容哈希+DB 版本为主。ReplaceFileW 会换 FileID，所以最终身份必须在替换后重读并入库。
- **identity 与 metadata_version 不进入现有 `LibraryTrack` DTO**：避免全量测试/UI 改签名；给 App/编辑器的版本与能力走新增 `TrackEditSnapshot`/Service API。`TrackRow` 由 drift 生成时带默认值列。
- **旧数据迁移**：tracks 全部 `metadata_version=1`、身份/内容 hash 为空；不改任何既有行/顺序/歌单/收藏/最近。首次写回时若身份为空，prepare 记录当前身份；后续扫描/写回再补。迁移不重新计算 3000 首 hash（避免长迁移）；写回/上传去重时懒算。
- **tmp/backup 命名**：`.pm-writeback-<jobId>.tmp/.bak`，与目标同目录、同卷；后缀非音频扩展，扫描还必须跳过 `.pm-writeback-*` 前缀；不使用目标名+“.tmp”（防与用户文件冲突）。备份路径必须全新：S2-03 实测 ReplaceFileW 会覆盖已存在的 backup，所以创建前若 backup 已存在则拒绝（任务需 attention，不能默默覆盖别人的备份）。
- **封面暂存**：文件在 app 数据目录 `cover_stage/<id>.jpg`（不是曲库目录，扫描不可见），DB 行+文件；TTL=2h；一次只被一个任务认领（`claimed_by_job_id`）；所有清理都先校验路径在 cover_stage 目录内且基名符合 UUID.jpg。封面暂存与曲库封面缓存是两处不同目录，不混用。
- **状态不变量（恢复时依赖）**：`preparing` 目标=原文件、DB 旧；`replacing` 目标∈{原,已写}、DB 旧、temp 可存在、backup 可存在；`rolling_back` DB 旧、backup=原文件；`finalizing` 只能与“DB 已提交新版本”同时存在（同一事务写入），目标应=已写；`completed/rolled_back/failed` 不再改文件（可清理自有 tmp/backup/stage）。终态保留 7 天后清理行；非终态永不删除（下一次启动重试安全分支）。JSON 字段解析失败/未知状态→不做任何文件操作，标 RECOVERY_AMBIGUOUS（非终态）。

## 4. Rust 能力（lofty 0.26）与 FRB/Dart 边界

### 4.1 可写格式矩阵（按 lofty 源码；实现时必须用复制夹具逐项验证）

| 扩展/容器（V1 allowlist） | 播放路径 | 主标签（可写） | 文本写 | 封面写 | 备注 |
| --- | --- | --- | --- | --- | --- |
| .mp3（FileType::Mpeg） | Symphonia | ID3v2（另有 ID3v1/APE 次级）；新建/更新主标签 | 可 | ID3v2 APIC | 只有 ID3v1 时写回会建立 ID3v2；保留其他标签（remove_others=false） |
| .flac | Symphonia | VorbisComments（ID3v2 在 FLAC 上只读，不写） | 可 | 图片块 | 回读校验必做；测试封面替换/清除 |
| .wav | Symphonia | ID3v2（RIFF INFO 次级）；WAV 的 ID3v2 chunk 写入需验证 Symphonia 播放仍正常 | 可（需验证播放） | ID3v2 APIC | **最高风险**：写后 Symphonia 解码/seek 必须回归；不通过则该格式只读 |
| .ape | FFmpeg sidecar | APE tag（ID3v2/ID3v1 在 APE 上只读） | 可（需验证） | APE 二进制 item | 封面/标签回读验证；失败则该格式只读或 coverWritable=false |
| .opus | FFmpeg sidecar | VorbisComments | 可（需验证） | VorbisComments 图片 | 测试中文、封面、回读 |
| .ogg | sidecar（只支持 Opus 内容） | VorbisComments | 不纳入首版 | — | lofty 可写 Ogg Vorbis，但当前解码路由只支持 Opus，扫描/上传也未收 .ogg；先不开放写回 |
| 其他 lofty 格式（m4a/aiff/wavpack/mpc 等） | 不在 V1 播放支持 | — | 否 | 否 | capabilities 可报告 readable 但 writable=false（reason=FORMAT_NOT_SUPPORTED）；不承诺 |

能力判定先看 lofty 解析结果与内容嗅探，再与**应用允许的播放/扫描集合**（mp3/flac/wav/ape/opus；与 PC9 统一）取交集；不在集合中一律 `writable=false`，不因为 lofty 能写就开放。写入只针对主标签类型，不主动改写其它只读类型/其它标签。

### 4.2 Rust 模块与 FRB 边界

新增库模块（不放进 bin）：`native/rust_core/src/tag_write.rs`（能力、写临时副本、回读、写入策略）、`tag_encoding.rs`（编码检查/GBK 可疑判定）、复用/抽取 `fs_ops.rs`（身份/流式 SHA/ReplaceFileW/备份替换/同卷校验；与 PC9-B 共用）。FRB 薄层：`apps/pc/rust/src/api/tag_write.rs`（结构体 + async 函数），重新生成 FRB；Dart 适配器 `apps/pc/lib/tag_write/tag_write_platform.dart` 实现 pc_core 的抽象 `TagWritePlatform`（与 `AudioMetadataReader` 注入模式一致）。DTO 放 pc_core（不依赖 FRB）。建议签名（语义冻结，命名可微调）：
```rust
pub struct EncodingReport { pub status: String, /* clean|suspected_gbk|invalid_utf8|unknown */ pub suspicious_frames: u32 }
pub struct TagCapabilities {
  pub readable: bool, pub writable: bool, pub playable: bool, pub format: Option<String>,
  pub reason: Option<String>, pub encoding: EncodingReport,
  pub cover_writable: bool, pub cover_reason: Option<String>, pub fields: Vec<String>,
}
pub struct TagChanges { /* 外层 None=不改；内层 None=清除该标签；全是文本白名单字段 */ }
pub fn tag_capabilities(path: &Path) -> Result<TagCapabilities>;
pub fn tag_write_temp(source: &Path, temp: &Path, changes: &TagChanges, cover: CoverWrite) -> Result<WriteTempResult>;
pub fn tag_replace(target: &Path, temp: &Path, backup: &Path) -> Result<ReplaceOutcome>;
// fs_ops：file_identity / sha256_file(stream) / move_no_replace / free_bytes 等
```
- `tag_write_temp`：不覆盖地复制原文件→temp（流式 copy + flush），用 lofty 打开 temp 的主标签，按 changes 设置/清除字段（`WriteOptions::new().lossy_text_encoding(false).implicit_truncation(false)`；保留 remove_others=false、respect_read_only=true），然后重新打开 temp 做**回读校验**（每个请求字段与请求等价：清除字段在标签中不存在，设置字段完全相等；封面按动作校验字节 hash/无封面/保持原样），失败则删除 temp 返回错误；成功后 fsync(temp)、流式计算 written_sha256、返回大小。封面输入是已规范化的暂存 JPEG 路径（或 Remove/Keep）；不读取/不修改原文件。对未改动的字段/未知帧/其他封面类型保持原样。**Keep 封面**必须回读确认原封面 hash 未被 lofty 重写破坏。
- **回读校验**以“写后读出的值”为准，不信任内存中的 Tag。文本写入采用 lofty 正常编码路径（不手写 ID3 字节）；中文/emoji/空串/清除/超长都由回读和长度校验兜底。若写后无法用目标标签类型无损表达（lossy/截断）→失败。
- `tag_replace`：只做 `ReplaceFileW(target, temp, backup, flags=0)` 的薄封装并返回结构化结果（成功/失败 OS 码）；不在这里决定业务状态。1175/1176/1177 只作诊断；是否前滚/回滚由 Dart 服务按 journal + 目标哈希 + DB 判断（S2-03 结论）。另提供 `move_replace_validated(backup, target)` 供回滚（调用方已校验 backup 哈希=原始且路径边界通过），只做原语。
- **pc_core 抽象**（Dart 侧，Rust 实现注入）：`capabilities(path)`、`writeTemp({source,temp,changes,cover})`、`replaceTarget({target,temp,backup})`、`identity(path)`、`sha256File(path)`、`freeBytes(path)`。文件复制/重命名的路径边界、相对路径计算、锁、journal、DB 都在 pc_core。
- **FRB 线程**：上述函数由 FRB 在后台线程执行，不阻塞 UI；Dart 服务等待期间持有库写队列（见 §5.2）。错误返回 `CODE: 消息` 字符串（不含路径），Dart 映射为 `TagWriteErrorCode`；未知错误转 INTERNAL。Rust 日志不打印路径/标签原文/封面字节；只记格式、状态、耗时、错误码。

### 4.3 编码门禁（GBK/遗留编码）

- **整帧检查**（写前对源文件做，能力探测与 apply 都做）：按格式读取原始标签区的全部文本帧：ID3v2 文本帧（编码字节 0=ISO-8859-1、1=UTF-16 BOM、2=UTF-16BE、3=UTF-8；按帧长度遍历；遇 unsynchronisation/压缩/加密/扩展标志或未知帧格式→无法判定→只读 `ENCODING_UNVERIFIED`）；ID3v1 固定 128 字节（仅作可疑来源）；APE tag 的 UTF-8 item；Vorbis comments 的 UTF-8 键值。任何一帧无法按声明完整解码、非法 UTF-8/UTF-16，或声明 Latin-1 但整帧字节按 **Windows 代码页 936（GBK，回退 54936）** 能严格解码且与 Latin-1 文本明显不符（产出文本含 CJK）→ `suspected_gbk`。用系统 `MultiByteToWideChar`（加 `Win32_Globalization` feature）做严格解码与回编码验证；不引入编码表依赖；宁可误判只读也不误写。
- 判定为 `suspected_gbk/invalid_utf8/unknown`：整首 `writable=false`、`coverWritable=false`；reason 明确（如 `ENCODING_SUSPECTED`）；只影响写，不影响读取/播放/扫描。**不允许只修改其它干净字段**（避免重写整标签时破坏/放大可疑帧）。UI 只显示“编码可疑，只读”；V1 不提供强制转码。GBK 显式转码/回滚副本是 1.x。
- 允许写入的中文/emoji/多语言文本必须能无损写入目标标签编码（由 lofty + lossy_text_encoding(false) 保证）；写入失败即整任务失败。
- 测试夹具：复制文件生成 MP3（ID3v2.3 Latin-1 帧内塞 GBK 中文；UTF-16 正常中文；UTF-8 正常中文）、FLAC/Opus（合法 UTF-8 vs 非法 UTF-8/GBK 字节）、APE tag 的 GBK 字节副本；小文件/脚本生成，不入库大文件。

### 4.4 错误分类（服务层可见）

能力/校验：`TRACK_MISSING / FILE_CHANGED / UNSUPPORTED_FORMAT / FORMAT_NOT_WRITABLE / ENCODING_SUSPECTED / SHARED_FILE_READONLY / INVALID_FIELDS / COVER_INVALID / COVER_TOO_LARGE`。执行：`ACCESS_DENIED / FILE_LOCKED / DISK_FULL / FS_ERROR / COPY_FAILED / TAG_WRITE_FAILED / READBACK_MISMATCH / REPLACE_FAILED / FSYNC_FAILED / CROSS_VOLUME / BACKUP_EXISTS / JOURNAL_ERROR / DB_ERROR / RECOVERY_AMBIGUOUS`。消息给用户可读中文且不含完整路径（只可含文件名）；所有错误先回滚/保持原文件再返回。

## 5. Dart 服务状态机（prepare / apply / recover）

### 5.1 公共 API（pc_core 新模块 `lib/src/tags/`，由 apps/pc 注入平台实现）

```dart
class TrackEditSnapshot { String trackId; int metadataVersion; Map<String,Object?> fields; String? coverSha256;
  TagCapabilitiesView capabilities; }                  // fields 只含可编辑字段当前值；capabilities 带 readable/writable/reason/encoding
abstract class TagWriteService {
  Future<TrackEditSnapshot> editSnapshot(String trackId);     // 读库 + 读文件 capabilities（不写）
  Future<TagWriteResult> apply(TagWriteRequest request);       // 事务性写回（同步完成后返回新版本）
  Future<CoverStageInfo> stageCover(Uint8List bytes, String contentType); // 校验/转码/存暂存
  Future<void> recover();                                      // 启动时：未决任务收敛 + 过期暂存清理
  Future<void> cleanupCoverStages();
}
```
异常：`StaleVersionException(current: TrackEditSnapshot)`（412 语义）、`TagWriteConflictException(code)`（409：REQUEST_ID_CONFLICT/TRACK_BUSY/TRACK_CHANGED_EXTERNALLY/NOT_WRITABLE）、`TagWriteValidationException`（422）、`CoverStageExpiredException`（410）、`TagWriteIoException(code)`（507/500）。服务方法不直接返回 HTTP 状态，由未来 HTTP 层映射。

### 5.2 锁与串行化

- 进程内按 trackId 的异步锁 + `LibraryStore` 的写队列（扫描/歌单/上传导入都走它）：**整个 apply 从原文件指纹到 DB 提交都持锁**，扫描不得在写回中途读旧文件并回写旧标签；查询可并行。不同曲目写回可并行（各自文件+DB 事务）；实现若图简单可先全局串行（单用户可接受），但接口与测试不得依赖“可并行”的错误假设。
- 文件占用：不强行关闭其它程序/播放器句柄；原文件打开/复制失败→`TRACK_BUSY/ACCESS_DENIED`；ReplaceFileW 失败（如 32 sharing violation）→按目标哈希归类（见 5.6），目标仍原样则 failed 并清理 temp；App 保留草稿。播放中的文件：若替换成功，当前播放句柄继续读旧内容，下一次读取用新标签；PC 不缓存旧标签；若替换失败，保留原文件并提示用户切歌后重试。只读文件属性/只读卷→ACCESS_DENIED；磁盘满（准备时 free < 文件大小 + 64 MiB 则直接 507）→失败不改原文件。
- 备份/临时文件创建失败、空间不足都在 ReplaceFileW 之前失败，原文件未触碰。

### 5.3 正常 apply 顺序（全部步骤可重入）

1. **校验**：请求字段白名单/长度/类型；requestId、baseVersion（须等于快照）；封面 stage 存在且未过期（now<expires_at）且未被认领；track 存在、可写能力。命中幂等则先处理（下一步）。
2. **幂等**：同 requestId 已存在任务（按 requestId 查，无需先占锁）：
   - fingerprint 不同→409 REQUEST_ID_CONFLICT（不新建）；
   - 终态 completed→返回当前 TrackEditSnapshot（不重复递增版本）；
   - 终态 failed/rolled_back→按存留 error_code 返回对应失败（同 requestId 不重做）；
   - 非终态（进行中/上次崩溃未收敛）→先恢复该任务（恢复后若完成则返回结果；否则 409 TRACK_BUSY / 对应错误）。
3. **412**：读 tracks 当前 `metadata_version`，!= baseVersion → 412 返回当前快照（不建任务、不碰文件、不消耗 stage）。此时未取锁；取锁后还要再校验一次。
4. 取持久锁/库写队列；再次校验 version（!=→412）、文件指纹：DB 身份（若已记录）与当前 `FILE_ID_INFO` 不符，或 size/mtime 与库中记录不符（无身份时的降级判定）→409 TRACK_CHANGED_EXTERNALLY（提示重扫；不写）；再次能力校验（文件可能在预检后被外部改动）。
5. 计算 `original_sha256`（流式）与 original identity；检查同卷、backup 名不存在、可用空间 ≥ 文件大小 + 64 MiB；认领 cover_stage（`claimed_by_job_id` 原子 UPDATE；已被别的任务认领→409）。**先插 job 行**：state=`preparing`，fields_json（规范化）、cover_action、original_sha256/identity、base/target_version、temp/backup 名、root/relative_path，提交。
6. 复制原文件→同目录 temp（不覆盖；若已存在且不是本 job 的残留→拒绝），用 lofty 写文本+封面（§4）、回读校验、fsync、算 written_sha256、读 temp 身份。封面若 set：写封面缓存（`CoverCache.store`，内容寻址；得到 cover_rel_path/mime/sha；失败产生的孤儿由 prune 清理）。任何失败：删除 temp、释放 stage、DB 置 failed（目标原样、DB 版本不变）并返回错误。
7. **替换前复核**：重查 tracks version 仍=baseVersion、原文件身份/大小/mtime 仍与原始一致（外部变了→删 temp、置 failed + TRACK_CHANGED_EXTERNALLY；同时提醒重扫）；更新 job → state=`replacing`，写 written_sha256、cover_sha256，提交 DB。**这是检查点 A 的写前状态。**
8. 调用 `ReplaceFileW(target, temp, backup)`（同卷、全路径校验、backup 必须不存在）。**无论返回什么，都不按错误码决定状态**：读目标当前身份+哈希（先 FILE_ID_INFO，再流式 SHA）与 DB/original/written 比对，按 §5.6 分类：
   - 目标 == written：进入前滚（9）；
   - 目标 == original：置 failed（清理 temp/backup 规则见 §5.4；返回错误）；
   - 目标未知/缺失：保持 replacing 并返回错误，等待恢复按备份回滚或标 ambiguous。
9. **前滚**：读最终目标身份；校验 target 内容哈希 == written_sha256（重新流式读）；确认 cover 缓存文件存在（set 时），否则从 stage 重新物化（stage 须仍在）；在一个 SQLite 事务中：按 `id + metadata_version=baseVersion` 条件更新 tracks：fields、sort_*/search_text、title 回退（清除 title 时按文件名）、cover_rel_path/mime/sha（keep 不动，remove 置空）、`metadata_version=target_version`、file_size/file_mtime_ns、volume_serial_hex/file_id_hex、content_sha256=written、updated_at/last_seen_at；任意行 0（版本变了）→ **不改 DB**，抛错保持 replacing + RECOVERY_AMBIGUOUS（fail-closed，不覆盖新版本）；同一事务把 job 置 `finalizing`、final_*、terminal 前时间、recovered 标记。**这是检查点 B（DB 提交）。**
10. **清理**：再次校验 backup 是原始（哈希）；删除 backup；删除 cover_stage 行/文件；删 temp（已被 ReplaceFileW 消耗，通常不存在）；job → `completed`（terminal_at）；可 best-effort prune 无引用封面（不阻塞成功响应）。
11. 返回新快照（不用再调用 capabilities；封面/能力可直接回填）。任何 DB/清理异常只影响“成功响应”，不得回滚已完成替换（前滚重试见 §5.4）。

### 5.4 崩溃/恢复决策表（启动 `recover()` 先于扫描与 HTTP；每步可重复；边界校验先于任何文件操作）

先做边界校验（P2-3）：只用 job 的 root_id + relative_path + temp_name/backup_name；解析为绝对路径后要求：root 存在且可解析；target 在 root 内；temp/backup 与 target 同父目录；基名严格符合 `.pm-writeback-<jobId>.tmp/.bak`；路径各段非重解析点（或解析后仍等于预期）；不满足→不改任何文件，标 RECOVERY_AMBIGUOUS 并跳过。

| job 状态/现场 | DB | 判定与动作 |
| --- | --- | --- |
| 任意 + 字段/路径非法、未知状态 | 任意 | 不动文件；非终态加 error=RECOVERY_AMBIGUOUS，跳过 |
| preparing | 旧 | 目标哈希==original→删 temp、置 failed（写回未启动/失败）；目标已==written 且 backup 有效→按 replacing 前滚（幂等防御）；目标未知→若 backup 为 original 且 target 异常则按 rolling_back 流程；否则 ambiguous |
| replacing | 旧 | target==written→前滚（校验完整，DB 事务条件更新 + job 置 finalizing 同事务）；target==original→清理 temp、置 failed（原文件完好，DB 不变）；target 缺失/未知：若 backup 存在且哈希==original→**先提交 job=rolling_back**，再把 backup 移回 target（校验后），成功后清理→rolled_back；backup 不可用/哈希不符→ambiguous（保留文件） |
| replacing | 新（不在模型内；仅 DB 异常） | target==written 且版本/身份/内容匹配→按 finalizing 只清理；否则 ambiguous |
| rolling_back | 旧 | target==original→清理 temp/backup，置 rolled_back；target==written/未知且 backup==original→重新执行“backup→target”；target 不存在且 backup==original→恢复；其余→ambiguous |
| rolling_back | 新 | 异常→ambiguous（不清理） |
| finalizing | 新（与 tracks 同事务写入，保证） | target==written 且身份/哈希匹配→清理 temp/backup/stage，置 completed；target==original/未知→ambiguous（DB 已新但文件不对，绝不删东西） |
| finalizing | 旧 | 不变量被破坏→ambiguous（不猜测、不清理） |
| completed / rolled_back / failed | 任意 | 不动目标；只清理本 job 的残留 temp/（completed 的 backup 残留）；terminal 行保留 7 天；failed/rolled_back 保留原文件/库 |
| completed 后 backup 还在 | 新 | 只删 backup（校验基名与哈希）；置 completed |

- 每次恢复写状态前先持久化到 DB（例如进入 rolling_back 先提交再移 backup），任何一步中断后重跑会落到同一终态；**rolled_back 不会被降级为 failed**（P2-2 对策）。
- 恢复幂等/故障注入：在恢复每个动作后（DB 状态写后、备份移回后、清理前）注入崩溃点，连续两次恢复终态一致；恢复遇未预期异常保持非终态 + error，后续可重试。
- **身份 fail-closed（P3-1）**：completed/rolled_back 前强制校验目标实时 FILE_ID_INFO 与 journal 最终/原始身份一致（有身份时）；无身份文件系统仅用内容哈希+大小；任何不一致→ambiguous，不返回成功、不清理 backup。
- 若 DB 不可读/迁移失败：不做任何文件操作（看不到 journal）。
- SQLite 约束：finalizing 与 tracks 更新必须同一事务；job 状态更新与字段更新绑定；事务回滚后仍是 replacing；进程 kill（不模拟 OS 掉电）下 SQLite 持久性以当前数据库配置为准（不宣称断电级保证；如需更高保证需单独评估 synchronous/WAL，不在 S4-03 静默改全局配置）。

### 5.5 412 / 409 与幂等语义（服务 + 未来 HTTP）

- 412 = `baseVersion != tracks.metadata_version`：在任何修改前返回，附最新 `TrackEditSnapshot`；不建 job；不认领/删除 stage；App 保留草稿。
- 409：`REQUEST_ID_CONFLICT`（同 requestId 不同指纹）、`TRACK_BUSY`（同曲目写回/恢复中）、`TRACK_CHANGED_EXTERNALLY`（文件与库不一致，需重扫）、`NOT_WRITABLE`（能力只读）、`SHARED_FILE_READONLY`（未来 CUE/共享物理文件）；410 `COVER_STAGE_EXPIRED`；422 字段/封面校验；507 空间不足；500 其他。
- 幂等不建通用回放表：`tag_write_jobs.request_id` 唯一 + request_fingerprint 就是去重记录；completed 重放返回当前快照（版本已是 base+1；不要求保存原响应体）；失败重放返回记录的失败（同 requestId 不重试，用户修改后用新 requestId）。同曲目同一时间最多一个非终态 job 由部分唯一索引 + 进程内锁保证。
- 所有写回只走此服务（未来 PC 编辑器也必须调用它），不允许 UI/扫描/App 直接写标签或绕过版本。扫描的 `metadata_version` 维护（§3）是 412 的另一半。

### 5.6 ReplaceFileW 失败与回读的精细规则

- 成功返回也可能目标未被替换/部分异常（文档不保证原子性）；失败返回也可能目标已被替换（1175–1177 的历史语义）。因此**永远重新读目标**（FILE_ID_INFO + 流式 SHA）分类后再决策；ReplaceFileW 的返回码只记日志/error_code。
- target==written 但 DB 版本被他人推进（条件更新 0 行）：不覆盖、不清 backup、标 ambiguous（正常单写入者不会发生）。
- 备份恢复：验证 backup 哈希==original_sha256（以及身份若记录）后用 MoveFileExW(REPLACE_EXISTING) 把 backup 换回 target；成功后 target 的 FileID 回到原文件（S2-03 实测）；若移动失败保持 rolling_back，下一步重试；备份被外部删除/篡改→ambiguous。
- 恢复完成后：`pruneUnreferencedCovers` 清理旧封面引用（仅在 completed 后，异步 best-effort）。

### 5.7 S2-03 QA 三项 P2 的对策清单

| QA 问题 | 本设计对策 |
| --- | --- |
| P2-1 跨卷测试缺第二卷时 skip 仍显示全绿 | 生产写回前置校验 temp/backup 与 target 同卷（用卷序列号），不依赖 ReplaceFileW 报 17/1175；集成/CI 测试必须提供第二卷（env 指出另一卷）且跨卷用例不可用则 **fail**（或 CI 显式标注并禁止发布），测试输出记录 skipped 数并入证据 |
| P2-2 恢复流程自身崩溃未验证；rolled_back 被降级 failed | 新增 `rolling_back` 中间态先写后移；每个恢复动作可重复、终态单调；增加“恢复过程中强杀”的注入测试（每个状态转换后 kill 再恢复），两次恢复结果一致；不把内容哈希分类当作唯一依据时保留全部文件并标 ambiguous，不降级 |
| P2-3 recover 完全信任 journal 绝对路径 | job 不存绝对路径，只存 root_id + root 相对 target + 派生的 tmp/bak 基名；恢复前验证路径边界、同目录、基名模式、同卷、非重解析点；校验失败 fail-closed、不做任何移动/删除（§5.4） |
| P3-1 身份一致性未强制 | 前滚/回滚完成前强制运行时 FILE_ID_INFO 与 DB 记录比对（有身份时）；不一致→ambiguous，不报完成 |

## 6. 与现有系统集成

- **track_id/收藏/歌单/手动顺序/最近/队列**：写回只更新 tracks 的元数据/封面/版本/身份/大小/mtime，不删行、不改 id/manual_rank；PlaylistItems/FavoriteTracks/RecentPlays/PlaybackState 以 track_id 引用，全部自然保持；不修改 library_state.order_revision；正在播放/队列不中断（播放句柄行为见 §5.2）。
- **列表/专辑/搜索/排序**：字段变更后必须重建 sort_title/sort_artist/sort_album/search_text（复用 sort_keys.dart）；title 为空按现有回退（文件名）。listAlbums 随 album 字段变化自然变化；现有 UI 查询不需要改 SQL。当前 PC 无 SSE，不推送；未来 App 重连后按版本/快照刷新。
- **封面缓存失效**：set→新 cover sha，CoverCache 写内容寻址原图并派生 128/256/512；旧 cover 不再被引用，由 `pruneUnreferencedCovers` 回收；remove→cover_rel_path/mime/sha 置 NULL；keep→不变且回读确认原封面未变。封面文件不在同一 DB 事务中删除（先写新、后 prune 旧）。
- **扫描**：扫描排除 `.pm-writeback-*`（前缀）与上传临时区（.personal-music-incoming）；扫描在写回期间被库写队列挡住；写回成功后更新 file_size/mtime/identity，所以下一次普通重扫判 unchanged；若外部改文件后重扫，扫描更新字段、metadata_version+1、content_sha256=NULL（懒重算）；扫描不删备份/临时文件。
- **播放**：写回不停止播放；替换失败时不强关其它程序；成功后新读取用新 tags；已加载音频数据不重载（S4 范围外）；App 端下载/缓存不属于本任务，但音频内容改变可能导致未来 App 基于 etag 的重新缓存（PC 当前流 etag 按 size+mtime，media.dart；S3 设计时需复核，不在本设计改）。
- **未来 App3 HTTP 最小契约（本轮冻结、可延后实现）**：
  - `GET /api/tracks/<trackId>/edit`（Bearer）→ TrackEditSnapshot（可编辑字段当前值、coverSha256、metadataVersion、capabilities{readable,writable,reason,encoding{status},coverWritable,coverReason,playable}）；响应头 `ETag: "<metadataVersion>"`；不含 PC 路径。
  - `PATCH /api/tracks/<trackId>/edit`：头 `If-Match: "<baseVersion>"`、`Idempotency-Key: <requestId>`；body `{"fields":{...仅改动...},"cover":{"mode":"keep"|"set"|"remove","stageId":"..."}}`；200 返回新快照；412 响应体 `{"error":{"code":"PRECONDITION_FAILED",...},"current":<snapshot>}`；409/410/422/507 用 §5.5 映射；文本+封面一次请求、一次版本递增。字段清除用 null；空对象/未列字段不改。
  - `POST /api/covers/stage`（Bearer；Content-Type image/jpeg|image/png|image/webp；原始 body ≤10 MiB）→201 `{"stageId","sha256","mime":"image/jpeg","sizeBytes","expiresAt"}`；415/413/422；暂存后由 PATCH 的 cover(set) 认领；TTL 2 小时；不直接改曲目/不递增版本；取消/过期自动清理；App 草稿失败时保留 stage 至 TTL 或换新。
  - 不提供批量/重命名/格式转换/歌词/转码/回滚下载接口；能力查询随快照；路径名称待 S2-05 与 S3 库端点一起冻结（当前没有任何库 HTTP 端点）。
  - 暂存封面规范化在 Dart（pc_core 已有 package:image）：仅接受 JPEG/PNG/WebP，解码校验、最大边 4096、转 JPEG q85、去 EXIF、输出 ≤5 MiB；字节不受信任，解码失败即 422，不落盘。原始上传 ≤10 MiB。
- **HTTP 实现位置与阶段**：契约与错误码在 S4-03 冻结；路由可以放在 S4-03 的 server 注入服务上实现（推荐，便于无手机先用测试客户端跑通），也可延后到 S4-04 App3 时加薄层；PC 标签编辑器 UI（1.x）不在本轮。服务 API 先于 HTTP 冻结，App3 只依赖 HTTP 契约。
- **S2-05 需冻结**：字段白名单与上限、If-Match/Idempotency-Key 格式、412 响应体（含 current）、能力 reason/encoding 枚举、封面暂存限制/TTL、错误码到 HTTP 的映射、封面 sha 与 ETag 语义、ServerCapabilities 的 tagEdit 标志。

## 7. 测试与故障注入矩阵

1. **Rust 单元/夹具**：能力矩阵（mp3/flac/wav/ape/opus 有标签/无标签/只有 ID3v1/只读属性/非音频/错误扩展）；文本写+回读逐字段；清空字段；中文/emoji/超长→失败（lossy/truncation 关闭）；封面 set/keep/remove 回读（sha、mime、前封面）；WAV 写后 Symphonia 播放/seek 回归（失败则该格式只读）；APE/Opus 封面回读；.ogg Vorbis 拒绝；ReplaceFileW 失败场景（以哈希状态归类，不依赖错误码）；身份读/流式 SHA 向量；GBK 夹具（Latin-1 声明内 GBK 字节→suspected；正常 UTF-16/UTF-8→clean；非法 UTF-8/UTF-16→只读；unsynchronised/压缩帧→unknown 只读）。
2. **Dart 服务（全部复制/合成文件，绝不碰用户曲库/真实 DB）**：正常文本写回（版本+1、文件标签/回读、DB、sort/search keys、大小/mtime、封面缓存、track_id/收藏/歌单/手动顺序/最近/队列不变）；仅封面写回；文本+封面混合（一次版本/一次失败全不变）；remove/keep；412（baseVersion 过期）无副作用且返回最新快照；外部改文件→409（库版本不变）；只读格式/编码可疑→409 不写；同 requestId 重放（completed 返回不 +1；failed 同错；不同请求 409）；同曲目并发两个请求（一个成功一个 409/412，不交错写）；扫描在写回期间并发（写队列）；扫描后重扫 unchanged、不重复曲目、无新 track_id；内容 SHA 更新；封面共享/去重引用；暂存 TTL/认领/过期/清理。
3. **崩溃注入（子进程强杀/钩子；每步 kill 再 recover）**：apply 每个步骤（job 插入后、复制中、lofty 写入中、回读后、准备 replacing 前、replacing 后 ReplaceFileW 前、ReplaceFileW 成功后、前滚 DB 事务后、清理 backup 前、清理后终态前）；恢复过程每个动作后再次 kill；断言：原文件未被半改、DB 版本最多 +1、不成功不报成功、终态稳定、重复 recover 幂等、无半提交文本+封面、backup 可恢复原文件、最终 FileID 与 DB 一致；每个断点都跑两次 recover。
4. **故障注入**：锁文件（只共享读的句柄，模拟其它程序占用）→失败原文件不变；只读属性/ACL 拒绝→ACCESS_DENIED；磁盘满/空间不足（注入 freeBytes 或小卷/包装写入）→507 且原文件/库不变，temp 清理；ReplaceFileW 自身失败（1175–1177 模拟/跨卷备份路径）→按哈希状态正确路由；DB 事务失败/版本竞争（注入条件更新 0 行）→ambiguous、不覆盖、不清理；跨卷 temp/backup 前置遥测拒绝；离开第二卷的跨卷测试 **显式 fail/仅标注 skip 并阻断发布门禁**；恢复中备份被删/篡改/目标被替换为未知字节→ambiguous 且保留文件；journal 路径被篡改（加 ../、绝对路径、换目录/文件名）→拒绝文件操作；目标目录有重解析点→拒绝。
5. **集成/回归**：3000 首扫描/排序/搜索/歌单/收藏/最近测试全绿；v6→v7 迁移（metadata_version=1、身份 null）；扫描给变更的曲目 +1（现有场景）；旧曲库无身份时写回后身份写入且重扫/移动保持 track_id；无新依赖/许可证更新；Rust fmt/clippy/test 与 Flutter/Dart 全测试；真机/真实曲库不做破坏性测试（只用复制/合成）。

## 8. 实现任务拆分（建议，依赖与互斥）

**统一前提**：v7 迁移由 PC9-A 做（含 `tag_write_jobs/cover_stage` 表）；若 PC9-A 不先做，WB-A 必须先独占 `app_database.dart`/`app_database.g.dart`，不允许两个任务并行改迁移。`library_store.dart` 同样有互斥（PC9-A 的扫描/入库改动先落地，WB-A 再改 metadata_version/身份维护）。

| 任务 | 范围 | 依赖 | 写入文件（互斥） | 验收 |
| --- | --- | --- | --- | --- |
| **WB-B Rust/lofty 写回模块** | `tag_write.rs` + `tag_encoding.rs`（GBK 门禁）+ 共享 `fs_ops.rs` 的 ReplaceFileW/身份/流式 SHA/路径原语；能力与回读；FRB 薄 API + Dart 适配契约；Rust 夹具/测试；不碰 Dart 服务与 DB | 与 PC9-B 共用 fs_ops 需协调；可先做（不依赖 Dart 存储）；先冻结 §4.2 签名 | `native/rust_core/src/{tag_write.rs,tag_encoding.rs,fs_ops.rs,hash.rs,lib.rs,Cargo.toml}`、`apps/pc/rust/src/api/tag_write.rs`、FRB 生成文件、fixtures/NIST 向量；不改 pc_core | §7.1 全绿；错误不含路径；WriteOptions 关闭 lossy；GBK 只读；回读；WAV/APE/Opus 实测记录（失败则降级能力的结论） |
| **WB-A Dart 存储/服务/迁移** | v7 的 tracks 列与 jobs/stage 表的读取接口（迁移本身由 PC9-A 落地时校验）；`TagWriteService` 状态机/锁/journal/恢复（§5）/412/幂等；封面暂存与清理；扫描侧 metadata_version/content_sha256/身份维护；封面缓存更新；注入 `TagWritePlatform`；Dart 单测（fake 平台 + 真实临时 DB/文件） | PC9-A 的 v7 迁移与 library_store 改动先合入；WB-B 签名冻结（可用 fake 实现先开发） | `services/pc_core/lib/src/tags/*`（新）、`library_store.dart`、`app_database.dart`/`.g.dart`（若迁移未完成）、`models.dart`/`errors.dart`、`pc_core.dart`、`test/tags/*` | §7.2/7.4 的服务/恢复/故障用例；现有测试全绿 |
| **WB-C 测试/故障注入与证据** | 独立编写/审阅跨层故障注入（真实复制夹具：两检查点、恢复中 kill、锁/只读/空间/DB 失败、扫描并发、412/幂等、GBK；跨卷二卷门禁）；产出证据 markdown/json（不写业务代码）；覆盖 QA P2 三项 | WB-A + WB-B；可在 WB-A 后半用冻结接口开始 | 仅测试与 `docs/evidence`（不含本设计文件）；不与业务文件重叠 | 注入矩阵全跑；两次 recover 幂等；无半提交；证据记录命令/结果/耗时；发现的问题有复现 |
| **WB-D HTTP/App3 最小接口** | `pm_contract` DTO/错误码/能力标志；`PcCoreServer` 挂载 edit/capabilities/cover stage 路由与 If-Match/Idempotency-Key/412/状态码映射/日志脱敏；shelf 测试客户端；不写 App UI；可与 WB-A 后半并行 | WB-A 服务 API 冻结；S3 的 Bearer 路由与 server 宿主（若 S3 已合并）；S2-05 契约冻结 | `packages/pm_contract/lib/src/*`、`services/pc_core/lib/src/server.dart`（或独立 router 文件）、`services/pc_core/lib/src/tags/http*.dart`（如分文件）、HTTP 测试；不碰 App 业务 | §6 HTTP 契约全用测试客户端验证；401/412/409/410/422/507 映射；日志无路径/无标签原文；不实现 SSE/通用幂等表 |

并行性：WB-B 与 PC9-A 可并行（先冻结接口/迁移归属）；WB-C 在服务接口冻结后并行；WB-D 依赖 WB-A 服务。**跨卷/恢复/编码测试是发布门禁，不得因为环境缺失静默通过。**

## 9. 风险与未决（交 lead）

- **最高风险**：lofty 写后回读/播放兼容性（尤其 WAV 的 ID3v2 chunk、APE 封面、Opus/FLAC 封面替换、ID3v2.3/2.4 编码），以及写后 Symphonia/sidecar 播放回归；必须先用真实复制夹具验证再定能力矩阵；不行就把对应格式/封面降为只读，不能夸大。
- **GBK 判定**：依赖 Windows 代码页与自写 ID3v2 帧扫描；误判会误拒（可接受）或误写（不可接受）。默认 fail-closed（无法判定=只读）；需要 GBK/UTF-16/UTF-8/unsynchronisation 夹具与能力上限说明；V1 不转码。
- **崩溃/幂等与 SQLite**：两个检查点、恢复中强杀、版本竞争、DB 失败、备份/临时清理必须由故障注入覆盖；SQLite 事务与 ReplaceFileW 的非原子边界靠“journal 先写 + 哈希/身份后验 + fail-closed”；不宣称断电级原子性。
- **范围缺口**：lyrics 字段未落地（schema/读取/显示均无），与 PRD/01 的 V1 App3 字段存在冲突；本设计不含 lyrics，需所有者/lead 决定“V1 排除歌词”或“另加列与读取/写回（增加范围与工期）”。albumArtist/discNumber 也不在首版字段，需要时按同样白名单方式扩展。
- **身份可用性**：SMB/非 NTFS 等 FileID 不可得时降级路径身份，重命名/移动认亲不承诺；ReplaceFileW 的失败码行为依 Windows/文件系统而异，只做诊断；CI 需第二卷跑跨卷用例（否则 fail/显式阻断）。
- **扫描/HTTP 依赖**：扫描的 metadata_version 维护与支持的扩展（mp3/flac/wav/ape/opus）要在 PC9-A 一起落地；库/歌单 HTTP 与 Bearer 宿主服务尚未实现（S3），App3 合同冻结不等于 App 可用；HTTP 实现可延后到 S4-04，但服务 API 必须先完成并由复制夹具验证。



