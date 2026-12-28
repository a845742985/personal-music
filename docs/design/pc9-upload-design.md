# PC9 上传保存目录与上传落盘设计（S4-01 / S4-02）

> 2026-12-28 ｜ 设计稿（只读分析产出，尚未实现）｜ 基线：`main` HEAD `1d58141` + 第 10 轮工作树中未提交的 S2-04（schema v6/favorites/recent）与 S2-01（sidecar.rs 等）改动；`sidecar.rs` 当时仍未跟踪，以其可读到的版本为准。
> 依据：`docs/开发计划/01` §2.2/§3.3/§3.4、`02` S4-01/S4-02、PRD §3.5/§3.9、`docs/evidence/2026-12-28-pc-s2-03-writeback.md` 与 `-qa.md`、`2026-12-28-pc-s2-04-performance.json` 与当前源码。

## 0. 结论摘要

- **一次 schema v7**：`upload_settings`、`upload_tasks`、`library_roots.kind`、`tracks` 的去重/身份/版本列；`tag_write_jobs`/`cover_stage` 同批建表（见 `tag-writeback-design.md`），避免 v7/v8 两次迁移和 `app_database.g.dart` 冲突。
- **服务端先行、App UI 暂缓**：本轮交付 pc_core 的校验/存储/HTTP 协议/恢复/清理与 PC 设置最小 UI；App 上传 UI、断点重传的真实手机验收留给 S4-04（PC-first，App 测试/真机暂缓）。
- **HTTP**：沿用现有 `/api/pair` 的 Bearer 鉴权与统一错误信封；只增 `init/chunk/status/complete/abort` 五个端点；4 MiB 分块、2 GiB 上限、同步写出、同步 complete；不引入 SSE、通用幂等响应表、设备 CRUD、二维码、外网。
- **不覆盖**：上传只写 `.personal-music-incoming` 内的 `.part`，校验大小+SHA-256 后同卷 `MoveFileExW(flags=0)` 改名；目标重名用有限后缀重试，绝不覆盖；改名以任务行（state=merging + 最终相对路径）先落库，崩溃后前滚或可重试。
- **目录不是普通字符串**：默认目录=首个音乐根的 `Uploads`（无根时 Music/personal-music/Uploads）；候选目录位于已有根内则复用根，不在任何根内则新建 kind=upload 的根；是已有根的祖先、磁盘根、系统/受保护目录一律拒绝。改目录只影响之后的任务，旧根保留。
- **扫描对齐**：扫描必须排除 `.personal-music-incoming` 与写回临时文件；扫描支持扩展要与解码/上传统一（当前扫描仅 mp3/flac/wav，而解码已支持 ape/opus/ogg，见 §1），否则上传入库的 APE/Opus 会在下次扫描被标 missing。

## 1. 现状事实（本设计的地基）

| 事实 | 证据/含义 |
| --- | --- |
| drift schema **v6**；表：library_roots、tracks、scan_runs、library_state、playback_state、playlists、playlist_items、favorite_tracks、recent_plays | `app_database.dart:251-273`。tracks 已有 root_id/relative_path/file_name/file_size/file_mtime_ns、标签/封面、is_missing、manual_rank、sort_*/search_text；**没有** content_sha256 / metadata_version / FileID |
| library_roots 只有 id/path/created_at/last_scan_at；`addRoot` 拒绝重复与任意方向嵌套；路径仅 `p.normalize(p.absolute())`，不解析 junction/符号链接，无写探测 | `library_store.dart:1129-1179` |
| 扫描只认 `.mp3/.flac/.wav`；递归 `followLinks:false`，**没有任何排除目录**；身份=root+relative_path，改名=旧行 missing+新行新 UUID | `library_store.dart:21, 1181-1474` |
| 解码已支持 mp3/flac/wav（Symphonia）与 ape/opus/ogg（sidecar），两者扩展集合不一致 | `native/rust_core/src/decode.rs:55-131`。`.ogg` 只按 Opus 处理，Vorbis 不可播 |
| 松耦合注入模式：pc_core 通过 `AudioMetadataReader` 等接口拿标签，**不直接依赖 FRB** | `library/models.dart:3-12`、`apps/pc/lib/pc_metadata_reader.dart`。新增 OS 能力也必须经同样注入 |
| 服务端只有 `GET /api/info`、`POST /api/pair`、`GET /api/stream/<id>`；Bearer 只保护 stream；body 上限只对 pair=4096B 生效；默认绑定 `127.0.0.1` | `server.dart:32-128, 238-264`、`config.dart:5` |
| 配对 token 只存 SHA-256 摘要但**仅在内存**，进程退出即失效；无持久设备记录、无设备 CRUD | `pairing.dart:14-53, 83` |
| PC App 目前**不启动** pc_core 的 HTTP 服务；库/歌单没有任何 HTTP 端点；app 以 `LibraryStore.open` 直接使用 SQLite | `apps/pc/lib/home_shell.dart:121-148`、`library_page.dart:63-82`；S3 才需要内嵌服务 |
| 封面缓存是内容寻址 `<sha256>.<ext>` + 128/256/512 JPEG 变体；`pruneUnreferencedCovers` 可清孤儿；无 TTL/定时器 | `cover_cache.dart:31-163`、`library_store.dart:125-166` |
| pc_core 已有依赖 crypto、path、drift、sqlite3、shelf、unorm_dart；apps/pc 已有 `file_selector ^1.1.0`，**无** path_provider/url_launcher | `services/pc_core/pubspec.yaml`、`apps/pc/pubspec.yaml` |
| Rust 依赖：symphonia、lofty 0.26、windows 0.62.2（含 Win32_Storage_FileSystem）；**无 sha2、无 encoding_rs**；S2-03 探针自带整文件 SHA-256 与 Win32 原语，但都在 bin 里（不在库中） | `native/rust_core/Cargo.toml`、`src/bin/writeback_probe.rs:365-470` |
| S2-03 已实测：`MoveFileExW(flags=0)` 同卷成功、目标已存在返回 183、跨卷 17；`std::fs::rename` 会覆盖；`ReplaceFileW` 目标 FileID 会变；跨卷 backup 报 1175；恢复不能依赖错误码 | `docs/evidence/2026-12-28-pc-s2-03-writeback.md` §3.4/§3.5 |
| S2-04 基线：3000 文件首次扫描 1620.6ms，手动顺序 load/save p50 35.4/88.6ms，v5→v6 迁移 0.46ms | `2026-12-28-pc-s2-04-performance.json` |

## 2. 范围与不做清单

**做**：上传目录模型与校验、默认目录、根复用/新建/拒绝、上传任务固定目标；v7 表与迁移；`init/chunk/status/complete/abort` HTTP（pc_core 内，Bearer）；临时区、SHA/大小/容器校验、重复内容去重、断点、崩溃恢复、清理；最小 PC 设置 UI 与上传任务列表；测试与故障注入。
**不做**：App 上传 UI 与真机验收（S4-04 及以后）；PC 标签编辑器 UI（1.x）；服务器在 `apps/pc` 中的启动/生命周期与库/歌单 HTTP（S3-02 负责，本设计只保证上传路由可注入）；SSE、通用幂等回放表、墓碑、设备 CRUD、mDNS/QR、Tailscale/外网、HTTPS、离线/CUE/离线歌单；自动文件夹监听（1.x）；真实曲库上的破坏性测试（只用复制/合成文件）。

## 3. 数据模型（v7，与 S4-03 共用一次迁移）

推荐**一次 v7 迁移**：PC9 表/列 + `tag_write_jobs`/`cover_stage`（DDL 见另一份设计）同时创建，避免 S4-01 与 S4-03 各自 bump schemaVersion 引发迁移链与 `app_database.g.dart` 冲突。若 lead 决定分开，则 PC9 为 v7、写回为 v8，列/表定义不变。迁移只做 `ALTER TABLE ADD COLUMN`（带默认值）与 `CREATE TABLE/INDEX`，不重建 tracks，3000 行成本可忽略；迁移测试必须覆盖 v6→v7 后既有行数据/顺序/歌单/收藏/最近全部不变。

```sql
-- library_roots：'music'（音乐根，默认）| 'upload'（仅为上传目录新建的根）；不引入 is_primary
ALTER TABLE library_roots ADD COLUMN kind TEXT NOT NULL DEFAULT 'music';
-- tracks：为去重/写回/稳定身份加的列；现有 LibraryTrack DTO 不变（见 §6.6）
ALTER TABLE tracks ADD COLUMN content_sha256 TEXT;                 -- 小写64hex；NULL=未知/失效
ALTER TABLE tracks ADD COLUMN metadata_version INTEGER NOT NULL DEFAULT 1;
ALTER TABLE tracks ADD COLUMN volume_serial_hex TEXT;              -- FILE_ID_INFO.VolumeSerialNumber，16 hex
ALTER TABLE tracks ADD COLUMN file_id_hex TEXT;                    -- FILE_ID_INFO.FileId，32 hex
CREATE INDEX idx_tracks_size_content ON tracks(file_size, content_sha256);

CREATE TABLE upload_settings (
  id INTEGER NOT NULL PRIMARY KEY CHECK (id = 1),
  root_id TEXT NOT NULL REFERENCES library_roots(id),
  rel_dir TEXT NOT NULL,             -- 相对 root 的 posix 子目录；root 本身为 ''
  created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
);

CREATE TABLE upload_tasks (
  id TEXT NOT NULL PRIMARY KEY,                    -- UUID v4；也是 .part 文件名
  request_id TEXT NOT NULL,                        -- 客户端幂等键（8-64 个 [A-Za-z0-9_-]）
  state TEXT NOT NULL,                             -- receiving|merging|completed|duplicate|failed|aborted|expired
  file_name TEXT NOT NULL,                         -- 客户端原名的净化结果（无路径），用于展示
  size_bytes INTEGER NOT NULL,
  sha256 TEXT NOT NULL,                            -- 客户端声明的整文件 SHA-256（小写）
  offset_bytes INTEGER NOT NULL DEFAULT 0,
  destination_root_id TEXT NOT NULL REFERENCES library_roots(id),
  destination_rel_dir TEXT NOT NULL,               -- 相对 root 的 posix 目录；根为 ''
  temp_rel_path TEXT NOT NULL,                     -- root 相对：<dir>/.personal-music-incoming/<id>.part
  target_rel_path TEXT NULL,                       -- 选定的最终相对路径；必须在改名之前持久化
  result_track_id TEXT NULL, duplicate_of_track_id TEXT NULL,
  device_name TEXT NULL,                           -- 仅展示；不建设备表
  error_code TEXT NULL, error_message TEXT NULL,
  recovered INTEGER NOT NULL DEFAULT 0,            -- 启动恢复处理过=1
  created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, expires_at INTEGER NOT NULL,
  completed_at INTEGER NULL,
  UNIQUE(request_id)
);
CREATE INDEX idx_upload_tasks_state_expires ON upload_tasks(state, expires_at);
```

时间列与现有库一致用 drift `dateTime()`（SQLite 存 UTC 秒）；上表 DDL 的 INTEGER 只作示意。`kind` 只影响默认目录选择和 UI 标注，扫描行为不变；旧行自动为 `music`。**不加 `is_primary`**：当前没有“主根”语义和选择 UI，默认目录取“最早创建（created_at,id 排序）的 kind=music 根”，避免额外根编辑面。

**任务状态机**（终态：completed / duplicate / failed / aborted / expired）：
```
receiving --complete(已校验,新内容)--> merging --入库事务(置 completed)--> completed
receiving --complete(命中已有内容)--> duplicate（无最终文件；临时文件删除）
receiving --complete(大小/SHA/容器/标签校验失败)--> failed
receiving --abort--> aborted
receiving --空闲超 24h--> expired（删除临时文件；merging 永不自动过期，先由恢复处理）
```
`expires_at` 语义：receiving=最近活动+24h；merging/终态=最近转换+7d（终态到期删任务行；merging 非终态不因到期被删）；清理见 §6.7。`request_id` 的唯一约束就是上传幂等，不另建通用幂等/响应回放表：同 requestId 的 init 重放返回原任务快照（即使目录设置已变，也返回任务固定目标），不可变字段不一致返回 409 `UPLOAD_REQUEST_CONFLICT`。

**设置存放**：用专用单行表 `upload_settings`，不用 `library_state`（那里是顺序 revision）也不做通用 KV。无行=未显式设置，按 §4 default 解析；显式设置后即使目录被删除也不自动回退默认。`root_id + rel_dir` 存相对位置，绝对路径由 root.path 实时拼接；旧任务还带自己的 `destination_root_id/rel_dir`，因此改设置不会改旧任务。

**与现有 API 的兼容**：新列不进入现有 `LibraryTrack`、`queryTracks`、`getPlaylist` 等 DTO/构造/相等判断，避免 3000 首与全部现有测试连带修改；上传导入与写回服务用内部查询读取新列，需要给 App 的版本/能力走新增 DTO（`TrackEditSnapshot`）。`TrackRow` 由 drift 重新生成，默认值列应生成可选构造参数；若生成器要求显式传值，仅在 `_rescanRoot` 新行处补默认值。新索引 `idx_tracks_size_content` 只在去重查询使用。

## 4. 目录校验与根模型

### 4.1 默认目录

1. 有 `upload_settings`：用其 root+rel_dir（唯一真源）；目录不存在/不可写时上传失败并明确报错，**不回退默认**。
2. 无设置、有根：取最早创建的 `kind=music` 根（没有 music 根则取最早创建的任意根）下的 `Uploads`；该子目录不存在时，首次上传/首次显式使用默认时可在校验后创建。
3. 无根：`<KnownFolder Music>\personal-music\Uploads`（经 Rust `SHGetKnownFolderPath(FOLDERID_Music)`；取不到时退回 `%USERPROFILE%\Music`）。首次使用时创建目录并登记为 `kind=upload` 的根，`upload_settings.rel_dir=''`。
默认解析与创建在库写队列内完成，与用户同时改设置不会互相覆盖。

### 4.2 `validateAndPlan`

仅 PC 内部（设置 UI/首次上传）调用，**不暴露 HTTP**；服务端只使用已保存的设置/任务里的根引用。Dart 接口（pc_core）：
```dart
class UploadDirPlan {
  final UploadDirKind? kind;        // insideRoot（复用，含等于根）/ newRoot（将新建 kind=upload）
  final String? rootId;             // kind=insideRoot 时非空
  final String canonicalPath;       // 解析 junction/符号链接/映射盘后的真实路径
  final String relativeDir;         // posix；canonicalPath==root 时为 ''
  final Set<UploadDirWarning> warnings; // removable / unc / cloud
  final UploadDirError? error;      // 失败时 kind/rootId 为 null
}
Future<UploadDirPlan> validateAndPlan(String rawPath);
```
`UploadDirError` 枚举与语义：`INVALID_PATH`（空/相对/含 `..` 段/NUL 或控制字符/规范路径过长）、`NOT_EXISTS`、`NOT_DIRECTORY`、`NO_PERMISSION`（stat/解析/写探测失败）、`DISK_ROOT`（盘符根、UNC 共享根）、`SYSTEM_PROTECTED`（见下）、`ANCESTOR_OF_ROOT`（候选目录是某个已登记根的祖先）。调用顺序与规则：

1. 原始路径：trim 后必须为绝对盘符路径或 UNC（否则 INVALID_PATH）；拒绝含 `..` 段、控制字符、非法字符；不做环境变量展开。规范化/解析通过 Rust `fs_canonical_dir`（`GetFinalPathNameByHandleW`，去掉 `\\?\` 前缀；保留 UNC）。
2. 类型与存在性：不存在→NOT_EXISTS；存在但非目录→NOT_DIRECTORY；解析/打开失败→NO_PERMISSION。UI 的文件选择器只返回已存在目录；默认目录的创建见 §4.1（先创建再校验，创建失败映射 NO_PERMISSION/NOT_EXISTS）。
3. 解析后的路径与根比较（Windows 大小写不敏感；两边都解析 junction/映射盘）：等于某根或是某根的后代→复用该根（kind=insideRoot；roots 不允许嵌套，所以至多一个）；是某根的祖先→ANCESTOR_OF_ROOT；否则 kind=newRoot。比较必须用解析后路径，不能比 UI 字符串（映射盘/UNC/符号链接）。
4. 拒绝：盘符根/共享根→DISK_ROOT。系统/受保护：`%SystemRoot%\`、`Program Files`、`Program Files (x86)`、`ProgramData`、`%SystemDrive%\Users`、`%USERPROFILE%\` 本身及其 `AppData` 子树、`$Recycle.Bin`、`System Volume Information`；全部按解析后大小写不敏感比较→SYSTEM_PROTECTED。（允许 `%USERPROFILE%\Music`、Documents 等用户目录；下载目录等普通用户目录也允许，风险由确认弹层说明。）
5. 路径长度：canonicalPath ≤ 180 字符（为 `.personal-music-incoming\<36位UUID>.part` 与后缀留余量）；最终文件名校验见 §5.4；超限用 INVALID_PATH 或 `UPLOAD_INVALID_FILE_NAME`，**不截断**。
6. 写探测：在目录内创建并删除 0 字节文件 `.personal-music-probe-<uuid>`；失败→NO_PERMISSION（探测文件若删不掉同样按失败处理）。写探测会碰用户目录，只在校验/保存时做一次，不在每次读取设置时做。
7. 警告（不阻止）：`removable`（DRIVE_REMOVABLE/可移动卷）、`unc`（UNC 或 DRIVE_REMOTE/映射网络盘）、`cloud`（解析后路径在 `OneDrive`/`OneDriveConsumer`/`OneDriveCommercial` 环境变量指向目录下；仅启发式，无法覆盖所有同步盘）。警告文案固定为“断开时上传会失败”/“系统会把文件同步到云端，可能不符合本地优先预期”。

### 4.3 保存与改目录

- `saveUploadDir(path)`（在库写队列内）：重新 validateAndPlan；kind=newRoot 时以 `kind='upload'` 插入根（仍执行重复/嵌套检查）；kind=insideRoot 直接用已有根；然后 upsert `upload_settings`。**确认弹层必须在写库前**展示：完整路径、所属根、警告，以及固定文案“此目录将加入媒体库；其中已有的音频也会被扫描，目录中未识别的文件不会移动或删除。”取消则无任何写入；新建根时目录已有的音频在保存后触发一次该根的 `rescanRoot`（在后台串行队列，不阻塞关闭弹层）。
- 改目录只写 `upload_settings`：已经在传/已合并的任务仍按自己的 `destination_root_id/rel_dir` 执行（任务固定目标）；旧目录/旧根不移动、不删除、不偷偷移出媒体库；新任务用新设置。若旧根是 kind=upload 且不再被引用，保留（V1 不做根删除 UI）。
- 若用户选择的目录本身是已有根的祖先，按 §4.2 拒绝，提示改选子目录；不自动“保留父根并移除子根”。

## 5. HTTP 协议

### 5.1 兼容、鉴权与适用网络

- 复用 `/api/pair` 发放的 Bearer token 与现有校验：`Authorization: Bearer <43 字符>`，失败 401 `UNAUTHORIZED` + `WWW-Authenticate: Bearer`；所有端点先鉴权再查任务，未授权不泄露任务存在性。token 内存存储不变：**PC 进程重启后手机必须重新配对**，上传任务与临时文件仍在 PC 上，恢复/清理不依赖手机在线。
- 上传只适用于本地 LAN：不接受外网/TLS/端口转发；上传路由额外检查连接远端地址必须是回环/私网/链路本地（IPv4 10/8、172.16/12、192.168/16、169.254/16；IPv6 ::1、fc00::/7、fe80::/10），否则 403 `UPLOAD_FORBIDDEN_REMOTE`。默认 `host=127.0.0.1` 不改；S3 启用 LAN 时由应用显式切换并处理防火墙。
- 服务生命周期归 **S3-02**：在 `apps/pc` 内嵌一个服务实例（含 LibraryStore 与新 server 组装），PC9 不另起独立进程、不改默认端口；PC9 在 pc_core 的 `PcCoreServer` 里加可注入的 `UploadService` 路由，并用真实 shelf 测试宿主验证。S3 启动时注入；**不要**把上传逻辑放进现有 S0-06 探针 CLI。
- 复用错误信封 `{"error":{"code":"...","message":"..."}}`；消息不得含完整路径、token、原始标签文本。请求日志沿用 `method + 路由模板 + status + ms`（模板用 `/api/upload/<taskId>/chunk` 等），不记录文件名/任务 ID/查询值之外的输入。
- `GET /api/info` 的 `capabilities` 增加可选布尔 `upload`（本路由可用为 true）；旧客户端缺字段按 false。API 版本在 S2-05 冻结时提升。

### 5.2 端点与线格式

`POST /api/upload/init`（JSON≤16 KiB）
```json
{"requestId":"8f0c…","fileName":"晴天 (Live).flac","size":52428800,"sha256":"<64位小写hex>"}
→ 201 {"status":"upload","taskId":"…","state":"receiving","chunkSize":4194304,
       "offsetBytes":0,"sizeBytes":52428800,"sha256":"…","fileName":"晴天 (Live).flac",
       "expiresAt":"2026-12-29T10:00:00Z"}
→ 200 {"status":"duplicate","trackId":"…"}            // 已知内容（size+content_sha256 命中未缺失曲目）
→ 200 同 201 形状                                       // 同 requestId 重放；目录设置变了也返回旧任务
```
`PUT /api/upload/<taskId>/chunk?offset=<N>`：请求体是原始字节（application/octet-stream），必须带 Content-Length，`1 ≤ length ≤ 4194304`，`offset == offsetBytes` 且 `offset+length ≤ size`。响应 `200 {"taskId":"…","offsetBytes":<新偏移>,"state":"receiving"}`；状态不符 409 `UPLOAD_STATE_CONFLICT`；offset 不符 416 `UPLOAD_OFFSET_MISMATCH` + 响应头 `Upload-Offset: <当前>`、`Upload-Expires: <ISO8601>`；缺 Content-Length 411 `LENGTH_REQUIRED`；超块/越界 413 `PAYLOAD_TOO_LARGE`。只支持顺序追加，不支持并行分块/随机写。
`GET /api/upload/<taskId>/status` → 200 `{"status":"upload","taskId","state","offsetBytes","sizeBytes","sha256","fileName","finalName"?,"trackId"?,"duplicate"?,"error"?{"code","message"},"expiresAt","recovered"}`；duplicate 任务返回 `status:"duplicate", trackId`；过期/已清理 410 `UPLOAD_EXPIRED`/404 `UPLOAD_NOT_FOUND`。
`POST /api/upload/<taskId>/complete`（空 body 或 `{}`）→ 200 `{"status":"completed","taskId","trackId","fileName","finalName"}` 或 `{"status":"duplicate","taskId","trackId"}`；`offsetBytes != sizeBytes` 时 409 `UPLOAD_INCOMPLETE`；complete 同步执行校验/去重/改名/入库（见 §6），幂等：已完成任务再次 complete 返回同一结果；merging 任务会先按恢复流程收敛。**不做 fire-and-forget/后台入队**：块在响应前已写入并 flush，complete 在响应前已完成校验与入库或已确定失败/可重试状态，避免“返回成功但没落盘”；大文件 complete 可能耗时数秒，客户端需长超时，超时后先 status 再决定重试。
`POST /api/upload/<taskId>/abort`：仅 receiving 可中止，删除临时文件并置 aborted（200 `{"taskId","state":"aborted"}`）；已 aborted 幂等 200；merging/终态 409 `UPLOAD_STATE_CONFLICT`。

统一错误表：400 `INVALID_REQUEST`/`UPLOAD_INVALID_FILE_NAME`；401 `UNAUTHORIZED`；403 `UPLOAD_FORBIDDEN_REMOTE`；404 `UPLOAD_NOT_FOUND`；409 `UPLOAD_REQUEST_CONFLICT`（requestId 不同负载）/`UPLOAD_STATE_CONFLICT`/`UPLOAD_DIR_UNAVAILABLE`/`UPLOAD_INCOMPLETE`/`UPLOAD_REQUEST_IN_PROGRESS`；410 `UPLOAD_EXPIRED`；411 `LENGTH_REQUIRED`；413 `PAYLOAD_TOO_LARGE`；415 `UPLOAD_UNSUPPORTED_MEDIA`；416 `UPLOAD_OFFSET_MISMATCH`；422 `UPLOAD_CHECKSUM_MISMATCH`；500 `UPLOAD_IO_ERROR`/`INTERNAL_ERROR`；507 `UPLOAD_INSUFFICIENT_SPACE`。均需加入 `pm_contract` 的 `ApiErrorCodes`（§9 任务 C）。

常量：`chunkSize=4 MiB`、`maxUploadBytes=2 GiB`、接收空闲 TTL 24h、终态保留 7d、后缀重试最多 99 次、安全余量 64 MiB。

### 5.3 init 校验与幂等顺序

1. 鉴权、JSON 形状、requestId 形状；读 `upload_settings`（无则按 §4.1 解析/创建默认目标，**只有默认目录允许自动创建**；显式设置失效→409 UPLOAD_DIR_UNAVAILABLE）。
2. 校验 fileName（§5.4）、扩展名→415、size（1..2 GiB）→400/413、sha256 形状（`^[0-9a-fA-F]{64}$`，存小写）→400。
3. 已有同 requestId 任务：三字段（fileName 净化前后一致即可、size、sha256）相同→返回快照（offset 为当前值，可能已收部分块）；不同→409 UPLOAD_REQUEST_CONFLICT。**不能新建第二个任务**。
4. 已知内容快查（仅 `is_missing=0 AND content_sha256=sha AND file_size=size`）：命中→200 duplicate，不建任务、不建临时目录。
5. 空间预检（目标卷可用 ≥ size + 64 MiB）；不足→507，不建任务（不消耗 requestId 永久记录，客户端可稍后用同 requestId 重试）。以任务档目标目录为准（新任务固定此刻目标）。
6. 建 `.personal-music-incoming`（若存在但不是普通目录/是重解析点→409 UPLOAD_DIR_UNAVAILABLE）、插入任务（state=receiving，offset=0，temp_rel_path，expires）、返回 201。块请求会再检查一次可用空间（写入前），不足 507 且不推进 offset。

### 5.4 文件名校验与防穿越

服务端只接受客户端传“原始文件名”：NFC 规范化；在 `/\` 上取最后一段作为 basename（拒绝空、`.`、`..`）；把 Windows 非法字符 `<>:"/\|?*` 与控制字符替换为 `_`；去掉末尾点/空格；stem 为保留设备名（CON、PRN、AUX、NUL、COM1–9、LPT1–9，大小写不敏感及带扩展名形式）时前缀 `_`；扩展名转小写后只允许（mp3 / flac / wav / ape / opus）；`.ogg` 暂不接受（解码只支持 Ogg Opus 而 lofty 也接受 Ogg Vorbis，扫描无法区分，待后续内容嗅探再开放）；净化后为空→400 UPLOAD_INVALID_FILE_NAME；展示名 ≤120 字符；最终路径长度超限→400/409，不截断。`.part` 名只由任务 UUID 生成；最终路径 = root 解析路径 + `destination_rel_dir` + `target_rel_path` 的 basename，写前再次规范化并确认父目录仍是任务目标目录、路径在根内、各段均非重解析点；任何不一致按 `UPLOAD_DIR_UNAVAILABLE` 失败。NFC/NFD 与大小写碰撞由“NFC 目标名 + 同卷 no-overwrite 改名”兜底，不先查再改名。

## 6. 落盘、入库、恢复与清理

### 6.1 正常流程（complete 内同步）

1. 取“任务锁（同一任务串行）+ 目标目录锁（最终命名/去重/改名/入库串行）”；重查任务状态；要求 state=receiving 且 offsetBytes==sizeBytes。
2. 流式校验临时文件：大小==size；流式 SHA-256==声明值；不一致→state=failed + `UPLOAD_CHECKSUM_MISMATCH`（或 size 不符），先提交 failed 再删临时文件；返回 422。**必须流式**，不得照搬探针“整文件读入 Vec”的实现。
3. 内容校验：用注入的 `AudioUploadInspector`（Rust：lofty 内容嗅探 + 与扩展名匹配 + 可播路由判定）检查临时文件；失败→failed + `UPLOAD_UNSUPPORTED_MEDIA`，不进入媒体库。
4. 读取标签（现有 `AudioMetadataReader`，includeCover=true）并写封面缓存（内容寻址；此时写只会产生可被 prune 的孤儿，不会引用半成品）。
5. 去重：在目录锁内先按已知 hash 查；未知则对“未缺失且 file_size==size”的候选做懒查重：流式计算候选 SHA-256 并回填 `content_sha256`；命中→在 DB 事务把任务置 duplicate + duplicate_of_track_id，提交后删除临时文件并返回 duplicate。**只与未缺失曲目去重**；仅命中缺失行时继续入库（避免把新上传吞掉）。查重会短暂持有目录锁；候选数异常多时也只在 complete 路径发生。
6. 选最终名：基名合法且不冲突则用原名；否则在目录锁内依次尝试 `stem (1).ext`…`stem (99).ext`（长度超限就失败）；选好后与 state=merging、target_rel_path 在同一 DB 事务写入（**先落库再改名**）。改名本身仍可能遇到外部进程抢占：`MoveFileExW(flags=0)` 返回 183/80 时回到选名重试；返回 17 代表跨卷→failed（正常不可能）；其他错误保留 merging + 错误码，complete 可重试。
7. 进入 merging 前对临时文件 `flush/fsync`（写入每块后也 flush，再更新 offset 再响应）。
8. 改名成功后用最终句柄读 `FILE_ID_INFO`（拿不到则身份列留空、走路径回退）、读取最终文件大小/mtime；单条 SQLite 事务完成入库与任务置 completed（见 6.2）。改名后任何失败都保留 merging + 最终文件，不得删除已改名的文件；启动恢复/下一次 complete 会重试入库。
9. 返回成功。若 DB 事务失败（磁盘满等）：回滚事务，任务仍 merging、临时文件已变成最终文件；错误上报，后续恢复重试；此时文件存在但未入库，不被报告为成功。

### 6.2 入库与身份/顺序（单事务）

- 目标 (`destination_root_id`, `target_rel_path`)：先按精确路径再按 Windows 大小写不敏感查 `tracks` 现有行（规则同 `findTrackByFilePath`）。存在行则复用其 `id`、保留 `manual_rank`，更新标签/封面/size/mtime/is_missing=false/content_sha256/identity，并在标签或封面有变化时 `metadata_version+1`；不存在则插入新 UUID、`manual_rank = MAX(manual_rank)+1`、`metadata_version=1`、sort_*/search_text 用现有 `sort_keys.dart` 规则重建（title 为空时按现有 `_resolveTitle` 退到文件名）。`content_sha256` 写声明的期望值（已校验）。`library_state.order_revision` 不变（与现有扫描一致，新歌只追加）。与收藏/歌单/队列/最近无关联改动。
- 新曲目必须在同一事务内同时把任务置 completed + result_track_id；任务重复入库时以“路径已有行”判为已经入库，幂等返回。
- 扫描/入库串行：导入走 `LibraryStore` 的写队列（新增 `ingestUploadedFile` 内部入口），与 `_rescanRoot`、`saveManualOrder` 等互斥；查询可并行。上传导入前先读取标签（6.1-4），失败不插入行。
- 目录重名/大小写：最终抢占判断交给文件系统；DB 中 `(root_id, relative_path)` 唯一约束仍可能因大小写不同绕过，但导入前的大小写不敏感查找可复用旧行；正常不会新建大小写变体重复行（若出现残留，S4-05 用一次性核对处理，不自动删）。

### 6.3 目录与命名

`<上传目录>\.personal-music-incoming\<taskId>.part`，同卷、同目标目录；不加隐藏属性；不产生任何临时“待扫描”文件在媒体目录外。扫描排除：任何相对路径段等于 `.personal-music-incoming` 的文件跳过（以及写回用的 `.pm-writeback-*` 前缀，见 S4-03）。清理/恢复操作只触碰任务记录中校验过的、位于已知根内的 `.personal-music-incoming/<UUID>.part`（命名与 UUID 形状校验、防重解析点）。

### 6.4 崩溃恢复表（启动时 `recoverAndCleanup`，先于扫描与任何上传请求）

| 现场 | 动作 |
| --- | --- |
| receiving，临时文件存在 | offset := min(DB.offset, 文件长度)（文件更长则截断到 DB.offset；文件更短则回写 offset）；不自动完成，等客户端 status/complete。截断/读取失败→failed（IO）或保留并报错 |
| receiving，临时文件不存在 | offset 归 0；保持 receiving（客户端可从 0 重传）；过期后 expired |
| merging，目标不存在，临时文件有效 | 校验临时文件大小/SHA（失败→failed+清临时）；重选目标名（若 target_rel_path 被占或长度/边界异常）→写库→改名→入库 |
| merging，目标存在且内容/大小==期望 | 目标已改名成功：直接入库（不再改名）；若已有对应 track 行→completed；若命中其他未缺失曲目的 content_sha256→删本文件→duplicate |
| merging，目标存在但内容不符 | 目标被其他文件占据：重新选后缀，临时文件有效则改名到新目标；临时文件不存在→failed（保持外部文件，不删） |
| merging，目标不存在且临时文件不存在 | failed（无 orphan 入库） |
| completed/duplicate/failed/aborted/expired | 不碰文件；只删除仍残留的自有临时文件（仅接收中的过期任务）与到期任务行 |
| 入库事务崩溃 | 事务回滚→仍 merging，下轮恢复重试；提交后崩溃→行已是 completed，恢复不再插入（幂等） |
| 恢复过程中被再次 kill | 每个分支只做“可重复执行”的事（校验→截断→重命名→事务）；数据库是唯一任务事实；不得依赖上一次恢复的内存状态 |
| 任务字段/路径不可信（根不存在、rel 路径越界、UUID 命名不符、重解析点） | 不改文件，标 error（`UPLOAD_DIR_UNAVAILABLE`）并跳过；等用户处理，不删除任何未验证路径 |

恢复只由库代码在启动/任务列表打开时触发（不新增常驻定时器）。启动顺序建议：`LibraryStore.open` → `UploadService.recoverAndCleanup` → `TagWriteService.recover`（S4-03）→ 允许扫描/HTTP。

### 6.5 去重与 content_sha256

需要 `tracks.content_sha256`：init 可提前命中（省掉整段上传），complete 可懒计算候选后稳定判定，写回后也需要更新该值以保持准确。旧行该列为 NULL；去重时按 `file_size` 过滤后惰性计算并回填（大文件流式、限并发）。若不建列，每次都只能扫候选文件算 hash，且无法在 init 阶段早拒“同内容不同名”；因此采用列+索引，而不是仅靠文件大小或文件名。完整 SHA-256 只用于内容去重/校验，**不能**作为曲目身份（写回会改内容）。

### 6.6 Rust / Dart 边界（pc_core 不依赖 FRB）

继续现有注入模式：pc_core 定义接口与数据类，`apps/pc` 用 FRB 适配器实现，测试用 Dart fake/真实临时目录。建议接口（名称可在实现时微调，但语义冻结）：
```dart
abstract class UploadPlatform {
  Future<DirProbe> probeDirectory(String path);      // canonicalPath, drive kind, freeBytes, isReparsePoint
  Future<int> freeBytes(String path);
  Future<FileIdentity?> fileIdentity(String path);   // volumeSerialHex + fileIdHex；不支持→null
  Future<String> sha256File(String path);            // 流式，64 hex
  Future<MoveNoReplace> moveNoReplace(String src, String dst); // moved|alreadyExists|crossVolume|denied|failed(code)
  Future<AudioUploadInspection> inspectUpload(String path);    // detected type/extension match/playable/tag readable
  Future<String?> knownMusicDirectory();
}
```
Rust 侧建议新增库模块 `native/rust_core/src/fs_ops.rs`（从 S2-03 探针抽取：FILE_ID_INFO 身份、`MoveFileExW(flags=0)` 不覆盖、`ReplaceFileW`+备份原语给 S4-03 共用；跨卷校验用卷序列号；错误只带 OS 码与 base name，不带完整路径）、`native/rust_core/src/hash.rs`（流式 SHA-256；当前离线依赖无 sha2，先用自包含实现并补 NIST 向量测试，或经许可检查后引入 sha2）、`native/rust_core/src/upload_probe.rs`（lofty 容器嗅探，与解码路由的支持集合一致），以及 `apps/pc/rust/src/api/fs_ops.rs` 薄封装 + 重新生成 FRB。不要从探针 bin 复制/引用其 93KB 文件；把可复用原语下沉到库是 S4 任务的一部分。`AudioMetadataReader` 复用现有实现；文件名校验、状态机、DB、HTTP 全在 Dart(pc_core)，Rust 不写 SQLite/不发 HTTP。

### 6.7 清理

- 清理触发：启动恢复后、任务列表打开时、任务到终态时；不加定时器。
- 删除：过期 receiving 任务→state=expired + 删除其 `.part`；终态且 `expires_at<now` 的任务行→删除；`.personal-music-incoming` 下符合 UUID.part 且没有对应非终态任务的孤儿文件且 mtime 超过 24h→删除；只扫描已知根的该子目录，不递归跟随重解析点，不删其他文件。终态任务的临时文件按状态机已删除，清理是兜底。
- 旧文件（音乐）从不删除；清理不做“空间不足自动删歌”。DB 行清理不影响任何 tracks 行。

### 6.8 现有 API / 3000 首回归

v7 迁移只加列/表/一个索引；不改现有查询的 SQL 形状。`ingestUploadedFile` 走现有写队列；扫描新增跳过临时区判断（仅路径段比较，3000 首基线预计 <1% 影响，需复跑 S2-04 performance 工具记录）。现有性能数字（首扫 1620.6ms、顺序 load/save 35.4/88.6ms、v6 迁移）作为回归对照；v6→v7 迁移实测记录但不设“必须小于某值”的未验证门禁。全量现有测试（迁移/排序/搜索/定位/歌单/收藏/最近/封面）必须保持绿。

## 7. PC UI 最小实现（本轮）

- **设置 → 媒体库**：当前设置页只有“播放与音效”（`settings_page.dart`），在顶部新增“媒体库”分组。行内容：标题“上传音乐保存目录”、完整路径（可读/可复制，超长可省略中部但需有完整路径的可见方式）、说明“手机上传的歌曲会保存到这里，并自动加入音乐库。”、按钮“更改…”与“打开文件夹”。
- **打开文件夹**：`Process.start('explorer.exe', [dir])`（Windows-only app，不加依赖）；目录不存在时禁用并提示。
- **更改流程**：用现有 `file_selector.getDirectoryPath(confirmButtonText:'选择上传目录')` 选目录（只返回已存在目录）→ 调 `validateAndPlan` → 显示确认弹层（路径、是复用已有根还是新建根、警告、固定确认文案）→ 确认后 `saveUploadDir`；失败在弹层内联显示错误码对应中文（DISK_ROOT/系统保护/无权限/不存在/非目录/祖先根/非法路径）并且不改任何数据；成功后焦点回“更改…”按钮。目录位于已有根内时提示“将复用已有媒体库文件夹”，不新建根。首次无根时的默认路径显示为“未创建（首次上传时自动创建）”，“打开文件夹”置灰。**没有**“主根”选择 UI。
- **上传任务列表**：本轮做一个最小列表（设置同上页面的“上传任务”分组或“查看上传任务 (N)”弹层，复用 store 查询）：显示每行 文件名、目标目录（root+rel_dir 的显示路径）、状态中文、进度 `offsetBytes/sizeBytes`（仅 receiving 有意义）、失败原因（error_code 的中文映射）、终态时间；动作：receiving→“取消上传”（abort，只删 PC 侧任务与临时文件）；merging→“重新入库”（调用恢复/finalize，不重传）；failed/aborted/expired→“清理”（删除任务行/临时）；完成/重复→“打开文件夹”。不提供“从 PC 重试上传”（PC 没有源文件）。该列表对本轮验收必要：失败/恢复/清理没有可见出口就无法验收，也便于发现恢复问题。若工期超，只能把整页延后到 S4-02，但错误/恢复状态必须在设置页有至少一处可见（不得只在日志）。
- 依赖：`file_selector` 已有；不引入新 Flutter 包。所有文案/按钮使用现有 Material/Key 约定以便 widget 测试；设置页额外接收注入的 `UploadSettingsController`/`storeFactory`，避免让 `SettingsPage` 直接依赖 FRB（保持现有 Controller 注入风格）。App 上传 UI（选文件、进度、断线重连、断点）明确不在本轮。
- 验收：默认路径正确（无根/有根/新根）；选目录本地/可移动/UNC/OneDrive 警告与确认文案完整；拒绝类错误不落库；改目录后旧任务目标不变；列表能完成/取消/重新入库/清理并刷新；无新依赖；widget 测试 + 人工在复制目录上走通。

## 8. 测试矩阵与故障注入

1. **目录校验（单测+真实临时目录）**：合法本地目录；等于根/根内子目录→复用且 relativeDir 正确；根外→newRoot；是已有根祖先→ANCESTOR_OF_ROOT；盘符根/UNC 共享根→DISK_ROOT；Windows/Program Files/ProgramData/AppData/用户主目录→SYSTEM_PROTECTED；文件→NOT_DIRECTORY；不存在→NOT_EXISTS；只读/无写权限（注入 probe 失败；真实 ACL 用例可选）→NO_PERMISSION；相对路径/.. 段/控制字符/超长→INVALID_PATH；junction/映射盘解析后比较；OneDrive 环境变量/DRIVE_REMOVABLE 注入→警告；保存后 kind/根/设置正确、旧设置被替换、旧根保留。
2. **默认目录**：无根→KnownFolder(Music)/personal-music/Uploads（Rust helper 缺失时回退 USERPROFILE/Music）；有 music 根（多个取最早）→<root>/Uploads；只有 upload 根时的退化；显式设置目录被删→init/chunk/complete 报 UPLOAD_DIR_UNAVAILABLE，不回退默认。
3. **init/幂等**：201 正常；同 requestId 重放（含目录设置变更后返回旧目标）；requestId 同但 fileName/size/sha 不同→409；非法文件名（..、绝对路径、保留名、尾部点空格、非法字符、NFC/NFD、超长）→净化或 400；非法扩展→415；sha 形状/大小写→400 或接受小写化；size 0/>2GiB→400/413；已知内容→duplicate 不建任务；空间不足（注入 freeBytes）→507；401/403 远端地址；服务未配置 UploadService 时路由行为在任务 C 固定（建议未注册=404）。
4. **chunk**：顺序多块成功并推进 offset；offset 不符 416 带 Upload-Offset；缺 Content-Length 411；空/超 4MiB 413；offset+len>size 413；state 非 receiving 409；磁盘不足（注入）→507 且 offset 不变、临时文件截断到旧 offset；同任务并发两块只有一个成功；不同任务并行正常；写入中途 kill → 重启后按 6.4 截断。
5. **complete**：成功入库（新 UUID、manual_rank=max+1、标签/封面/sha/身份/大小/mtime、metadata_version=1）；再次 complete 幂等；SHA 不符→failed + 清理临时文件（422）；size 不符；内容嗅探失败（APE 内容 .mp3 等）→failed；metadata 读取失败→failed 且无最终文件；重复内容（新上传同 sha、与扫描行懒查重）→duplicate，无额外文件，候选行的 content_sha256 被回填；仅缺失行匹配→继续入库；目标已存在同名/同名不同大小写/“a (1).mp3”也存在→取后续后缀；外部竞争（选名后目标被创建）→MoveFileExW 183→重试；99 次用尽→failed；并发同名两任务→两个文件且无覆盖；并发同内容两任务→一个 completed 一个 duplicate（目录锁+去重+导入需在同一临界区）；complete 时目录消失→UPLOAD_DIR_UNAVAILABLE；DB 事务失败注入→任务留 merging，重试恢复成功。
6. **abort/过期/清理**：receiving abort→临时删除+aborted；重复 abort 幂等；merging abort→409；过期 receiving→410/expired+清理；终态保留期后任务行清理；孤儿 .part 超 24h 清理、活跃/非终态保留、非 UUID 名不删、重解析点不跟随；过期 merging 不被自动删。
7. **崩溃恢复（故障注入：子进程/重启或直接构造磁盘+DB 状态）**：覆盖 §6.4 每一行，尤其是“改名后入库前”与“入库事务中/后”；两次恢复幂等；恢复被再次 kill 可继续；边界/篡改的 target/temp 路径不产生越界删除；不存在 tasks 时扫描不重复入库；改名后手工扫描与新导入互不重复；恢复前旧 offset 比文件长/短。
8. **扫描排除/对齐**：上传临时区中的 .part 不被扫描；入库后 rescan 不新增重复行、track_id 不变；删除文件再 rescan→missing 后重新上传同路径同内容→复用原 track_id（若行存在）并恢复；APE/Opus 扫描支持用复制夹具验证（若扩展统一）；`.ogg` 仍被拒绝。任务 A 需要补扫描扩展统一，否则上传 APE/Opus 后重扫会 missing（当前代码缺口）。
9. **性能/回归**：v6→v7 迁移耗时与 3000 首数据保持；首扫与排序/搜索/定位/顺序/歌单/收藏/最近全部现有测试绿；S2-04 performance 工具复跑并记录；上传导入耗时（由 fake reader）记录，不设未验证的硬阈值。
10. **UI widget 测试**：设置-媒体库初始/更换/警告/拒绝/焦点返回；任务列表的 receiving/merging/failed/completed 展示与动作回调（用 fake store/controller；不启动真实 FRB）；打开文件夹调用注入的 opener。人工验收只用复制/合成目录，不碰真实曲库。

## 9. 实现任务拆分（由 lead 决定并行度）

所有任务互斥文件写清：**schema 迁移只允许一个任务改 `app_database.dart` 并重新生成 `app_database.g.dart`**；`library_store.dart` 在 A 阶段改动后，S4-03 的 Dart 任务再改（顺序依赖）。

| 任务 | 范围与验收 | 依赖 | 预计写入文件 |
| --- | --- | --- | --- |
| **PC9-A 数据/目录/入库底座** | v7 迁移（含共用表，或至少 upload 部分）、`upload_tasks/upload_settings`、`tracks` 新列/索引、`library_roots.kind`；`validateAndPlan`（注入 `UploadPlatform` 的假实现可测）；`saveUploadDir`/默认解析；扫描排除 + 支持扩展与解码对齐（先 mp3/flac/wav/ape/opus，.ogg 仍拒绝并记录）；`ingestUploadedFile` 幂等入库；`UploadService` 的存储层/恢复用 store 方法；迁移/回归测试 | 无（先做；需与 WB 的任务协调 v7 共用迁移） | `services/pc_core/lib/src/library/app_database.dart`、`app_database.g.dart`、`library_store.dart`、`errors.dart`、`models.dart`（必要时）、`pc_core/lib/pc_core.dart`；新增 `lib/src/upload/{upload_models.dart,upload_store.dart,upload_dir_validation.dart}`；`test/library/*migration*`、`test/upload/*` |
| **PC9-B Rust 文件与探测原语** | `fs_ops`（canonical dir/drive kind/free space/identity/流式 SHA/MoveFileExW(0)/ReplaceFileW+备份/known music dir）；上传容器嗅探（lofty guess + 与解码路由一致）；FRB 薄 API 与适配契约（供 A/C 注入）；Rust 单测（基于 S2-03 已验证的 183/17/身份/1175 结论扩展，而不是重复实现两套） | 可与 A 并行（先冻结接口） | `native/rust_core/src/{fs_ops.rs,hash.rs,upload_probe.rs,lib.rs,Cargo.toml(如需 Win32_Globalization feature)}`、`apps/pc/rust/src/api/fs_ops.rs`、`apps/pc/rust/src/lib.rs`、FRB 生成文件、Rust 单测 |
| **PC9-C 上传状态机 + HTTP** | `UploadService`（complete 校验/去重/改名/入库/恢复/清理/锁与幂等）、`pm_contract` 新 DTO/错误码/能力位、`PcCoreServer` 注册 5 个路由（Bearer、远端地址、错误映射、日志）、shelf 测试宿主 + 集成测试（真实临时目录 + 注入平台/内存或临时 SQLite） | A + B（B 的接口） | `services/pc_core/lib/src/upload/upload_service.dart`、`server.dart`、`config.dart`（如需上限常量）；`packages/pm_contract/lib/src/{api.dart,error_codes.dart,models.dart}`；`services/pc_core/test/upload_http_test.dart` 等 |
| **PC9-D PC 设置与任务 UI** | 设置→媒体库区块、更改弹层/警告/拒绝/焦点、打开文件夹、最小上传任务列表与动作、HomeShell 注入、widget 测试；不引入新包 | A（读 store）+ C（动作；可与 C 后半并行，接口先冻结） | `apps/pc/lib/settings_page.dart`、新增 `apps/pc/lib/upload/*`（controller/adapter/section/task list）、`apps/pc/lib/home_shell.dart`、`apps/pc/lib/main.dart`（如需注入）、`apps/pc/test/**` |

## 10. 未决项（交 lead）

1. v7 合并迁移由哪一个任务唯一拥有、是否在 S4-01 就把写回表建齐（推荐是）；S2-05 需同步冻结错误码/上限与 `capabilities.upload`。
2. 扫描扩展对齐：把 `.ape/.opus` 加入扫描并与解码路由一致属于 S2-01/S4-01 的交接；若暂不扩扫描，则上传也必须拒绝 APE/Opus（两者必须同进同退）。
3. Server 内嵌 `apps/pc` 的生命周期与库流端点归 S3-02；S4-01 只验证 pc_core 的可注入桩/测试宿主。S3 若先完成，上传路由直接挂在同一 server 上，不另起端口。
4. 真实手机上传/断点 UI 验收不在本轮；PC 端任务列表的“重试”只覆盖入库/改名恢复，不覆盖重新选文件上传。
