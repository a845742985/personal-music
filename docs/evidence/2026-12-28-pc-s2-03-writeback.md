# PC S2-03 写回/身份探针最终证据（2026-12-28）

> **状态**：S2-03 探针收尾完成，通过本机自验与独立只读 QA（有条件通过：0 P0/P1，3 P2/6 P3 登记为 S4-03 前置，见 [QA 报告](2026-12-28-pc-s2-03-qa.md)）；lead 审核后提交并打切片 tag（`pc-s2-03-2026-12-28`，不代表 S2 退出门）。2026-12-25 的 WIP 记录保持为历史快照，未修改。
>
> 关联文件：[final probe log](s2-03-probe-run.log) ｜ [native/rust_core README S2-03 节](../../native/rust_core/README.md) ｜ [WIP 中断记录（历史）](2026-12-25-pc-s2-03-wip.md)。探针源码：[writeback_probe.rs](../../native/rust_core/src/bin/writeback_probe.rs) / [tests/writeback_probe.rs](../../native/rust_core/tests/writeback_probe.rs)。

## 0. 结论摘要

- **任务完成，探针路线可行（带明确限制）**：同卷 `ReplaceFileW(target, temp, backup)` 替换在本机可用但目标 FileID 会变为替换文件 FileID、非原子；两个真实 abort 检查点（替换后 DB 前 / DB 后清理前）都能恢复且 DB 版本不重复递增；`std::fs::rename` 在本机会覆盖已存在目标，必须改用 `MoveFileExW(flags=0)`（已存在目标返回 183，跨卷返回 17）；`ReplaceFileW` 跨卷 backup 实测返回 1175（目标保持原内容/原 FileID，temp 仍在，backup 未创建），恢复按 journal+内容哈希落到 `failed_original_intact`。
- **门禁最终全绿**：最终代码 `cargo fmt --check` exit 0；`cargo clippy --offline --all-targets -- -D warnings` exit 0（0 warning）；`cargo test --offline` exit 0，**102 passed / 0 failed / 0 ignored**（lib 84 + main 0 + bin 4 + 集成 14 + doc 0）。修复前 WIP 的 clippy 有 1 个 `manual_range_patterns` 错误（已修复，行为不变）。
- **实际硬证据**：手动运行 `identity / run / recover / rename-tests / replace-failure-tests` 共 13 秒（含 4 次真实 abort 子进程），结果完整记录在 [s2-03-probe-run.log](s2-03-probe-run.log)（36,112 B）。
- **无性能结论**：所有耗时均为 debug 构建、小文本夹具、单机的墙钟时间，不构成生产写回性能基线（见第 5 节）。
- **1176 / 1177 未实际触发**：本次唯一实际观察到的 1175–1177 码是 1175；1176/1177 只有确定性映射 + bin 单测覆盖，不把它们宣称为实测。
 - **未做（留给后续）**：真实曲库/真实 lofty 写回/SQLite 接入、远端 CI；独立 QA 已完成（2026-12-28）；提交与 tag 由 lead 完成。

## 1. 起点提交、WIP 文件哈希与最终改动

- **起点提交（HEAD，未变）**：`7ec52b4d25b5c05e87985a9d3977ffba37b2dc6f`（短 `7ec52b4`，`docs: 记录第 9 轮 S2-03 写回探针中断（WIP 未提交，goal paused）`）。S2-02 代码提交仍为 `918a834`（tag `pc-s2-02-2026-12-25`）。
- **起点工作区**（开工时 `git status --short`）：仅 WIP 三文件——`M native/rust_core/Cargo.toml`、`?? native/rust_core/src/bin/`、`?? native/rust_core/tests/writeback_probe.rs`。WIP 哈希与 [WIP 记录](2026-12-25-pc-s2-03-wip.md) 完全一致，确认续作的是同一份未提交 WIP（先复核再改动）。
- 会话期间工作区出现其他并行任务的 `services/pc_core/**` 修改（`lib/**`、`pubspec.*`、新测试等）；**不是本任务改动，未触碰**。
- 未运行 `git add / commit / push / tag`；也未触碰真实曲库、真实数据库或任何真实音乐文件。

| 文件 | 起点（WIP / 编辑前） | 最终 | 收尾改动 |
| --- | --- | --- | --- |
| `native/rust_core/Cargo.toml` | 1,307 B；`08518F8158EE37EC93006CF486DBDDFAB85C8CA543A4CA69761DF3EE91FCEDF3` | 1,307 B；`08518F8158EE37EC93006CF486DBDDFAB85C8CA543A4CA69761DF3EE91FCEDF3` | 无新增改动（WIP 内容即最终：`[[bin]] pm-writeback-probe` + windows `Win32_Storage_FileSystem` feature，无新 crate、无 Cargo.lock 改动） |
| `native/rust_core/src/bin/writeback_probe.rs` | 93,061 B；`020DC474D6E87BF38DCE3A130FCD587AC515B1949F6810B5783E9543A1F2DFB9` | 93,054 B；`3F25912A41BD190D11DDEC63DD2CFAF08447CACB9B2BAABFECD9C91D95E9C7CE` | clippy 修复（1 行，行为不变） |
| `native/rust_core/tests/writeback_probe.rs` | 60,361 B；`724A6529680871F6038FB0E132608BDB1C496CB7C21671F7C1E003AF35B55845` | 66,612 B；`AA692E509E74DB6A413AC8816D3E9DCA5FEA02C3B55F445410502F21EBC440CD` | 删除重复注释 3 行；新增 2 个安全优先集成测试（12 → 14 个集成测试） |
| `native/rust_core/README.md` | 35,473 B；`06EEA8ACC6BDC1718FDD6F53B9BE475E0CDFFF5E3FB3A56FD5085DE5A44E5589` | 62,165 B；`5FDE829363D23ECEE11110E403EA88B860308FB2D6DCF53EC4F835660453C08C` | 文末新增 `## S2-03 写回/身份探针（Windows，2026-12-28 定稿）` 节（用途、命令、JSON 契约、journal/恢复表、实测、限制、S4 结论） |
| `docs/evidence/s2-03-probe-run.log` | （新建） | 36,112 B；`2124B7291506388AEB5F00A987B097002CABFA9AAFF8E3A594A6F3EE1342547C` | 手动探针实跑精简日志（命令、退出码、耗时、JSON 摘要） |
| `docs/evidence/2026-12-28-pc-s2-03-writeback.md` | （新建） | 本文件 | 最终证据（起点/WIP 哈希、命令/计数/耗时、结果、恢复表、限制、S4 建议） |
| `docs/evidence/2026-12-25-pc-s2-03-wip.md` | 80 行；`7AAE7A01485B73CBE1FF0026356534A2EFB6AB91FE752C35E63B64948E1B0349` | 不变 | 按“WIP 保持历史记录”要求未改；其中“12 个集成测试 / 11 passed + 1 failed”等是 2026-12-25 停止时状态，以本文件为准 |

### 1.1 收尾代码改动明细

1. **clippy 修复（不弱化断言、行为完全相同）**：`src/bin/writeback_probe.rs` 的 `is_replace_failure_1175_1177`：
   - 旧：`matches!(code, 1175 | 1176 | 1177)`
   - 新：`matches!(code, 1175..=1177)`
   - 触发原因：`cargo clippy --offline --all-targets -- -D warnings` 报 `error: this OR pattern can be rewritten using a range`（`clippy::manual_range_patterns`，`src\bin\writeback_probe.rs:840:20`）。先失败（exit 101，14,377 ms）→ 修复 → 复跑通过。
2. **集成测试**：
   - 删除 `cross_volume_move_fails_with_17_and_cross_volume_backup_observes_1175` 中重复的 3 行注释（无行为变化）。
   - 新增 `already_new_db_with_written_target_rolls_forward_without_incrementing`：`replacing` + 目标已写入 + DB 已是新版本 → `rolled_forward`、DB 版本 2→2 不重复递增、清理 temp/backup、终态 `completed`。
   - 新增 `already_new_db_with_original_target_is_recovery_failed_and_keeps_files`：(a) `replacing` + DB 已新 + 目标内容变回原始 → `recovery_failed`（exit 1）、状态保持 `replacing`、目标/backup/journal/DB 全部保留；(b) `finalizing` + DB 已新 + 目标原始 → `recovery_failed`、保持 `finalizing`、全部保留。
   - 未删除、未放宽任何既有断言；新增测试断言了非零退出、`action=recovery_failed`、状态不变、DB 版本不变、journal/DB 字节不变、目标与 backup 字节保留。
3. **README / 证据**：README 追加 S2-03 节；新建本文件与探针日志；未改 WIP 文件。

## 2. 门禁命令、计数、耗时

环境：`scripts/env.ps1`（Rust MSVC，`RUSTUP_TOOLCHAIN=stable-x86_64-pc-windows-msvc`，`CARGO_TARGET_DIR=D:\toolchains\cache\cargo-target-msvc`）；`rustc 1.101.0 (4fe83d837 2026-12-22)`、`cargo 1.101.0 (6b5fa4792 2026-12-16)`。除另有说明外，命令在 `native/rust_core` 下执行（`cargo ... --offline`）。

| 命令（按时间顺序） | exit | 墙钟耗时 | 结果 |
| --- | --- | --- | --- |
| `cargo fmt --check`（WIP，仅确认） | 0 | 未单独计 | 通过，无输出 |
| `cargo clippy --offline --all-targets -- -D warnings`（WIP，修复前） | 101 | 14,377 ms | 1 个 error：`clippy::manual_range_patterns`（见第 1.1 节）；非零失败 |
| `cargo fmt --check`（clippy 修复后） | 0 | 232 ms | 通过 |
| `cargo clippy --offline --all-targets -- -D warnings`（clippy 修复后、测试改动前） | 0 | 578 ms | 0 warning |
| `cargo test --offline`（clippy 修复后、新增测试前） | 0 | 9,574 ms | **100 passed**：84 lib + 4 bin + 12 集成（0 failed / 0 ignored） |
| `cargo test --offline`（删重复注释后、新增测试前） | 0 | 7,625 ms | 100 passed（同上；最终编辑前确认） |
| `cargo test --offline`（最终，新增测试后） | 0 | 8,712 ms | **102 passed**：84 lib + 0 main + 4 bin + 14 集成 + 0 doc；0 failed / 0 ignored |
| `cargo fmt --check`（最终） | 0 | 272 ms | 通过 |
| `cargo clippy --offline --all-targets -- -D warnings`（最终） | 0 | 793 ms | 0 warning，`Finished` |
| `cargo build --offline --bin pm-writeback-probe`（最终源码；确认手动运行二进制） | 0 | 2,847 ms | 二进制 SHA-256 `C460603CFDDF6918A06E9CE75BE5CA24CD51B8E62BC5E7A20CAABD4BE0DC7DF8`（与手动日志第 4 行一致） |

- 最终 `cargo test --offline` 各 target 细分：lib **84 passed**（0.11 s）；`src/main.rs` **0**；`src/bin/writeback_probe.rs` **4 passed**（0.08 s）；`tests/writeback_probe.rs` **14 passed**（6.67 s）；doc-tests **0**。合计 **102 passed, 0 failed, 0 ignored**。
- 本地原始门禁日志（未入库）：`D:\toolchains\cache\logs\s2-03-final-gates.log`；门禁脚本 `D:\toolchains\cache\logs\s2-03-final-gates.ps1`。最终门禁在 README/证据文档修改前执行（文档不参与编译/测试）。
- 本轮开始时 lead 复跑最新 WIP 的 `cargo test --offline` 为 84 lib + 4 bin + 12 集成全过（基线日志 `D:\toolchains\cache\logs\s2-03-lead-baseline.log`）；本轮在同一 WIP 上独立复跑并扩展为 84 + 4 + 14。

### 2.1 bin 单测（4 个，`src/bin/writeback_probe.rs`，均通过）

- `sha256_matches_known_vectors`：SHA-256 标准向量（"abc"、空串、448-bit 向量、100 万 'a'）。
- `replace_failure_mapping_covers_1175_1177`：1175/1176/1177 名称、类别、文档状态片段、同一 `HASH_RECOVERY_RULE`、`atomicity_guaranteed=false`；2 归为 `other`。
- `identity_hex_and_json_roundtrip`：32 hex 长度、卷序列号/十进制显示、JSON 往返、非法 hex 拒绝。
- `hash_classification_is_content_based`：`written` / `original` / `unknown` / `missing` 分类。

### 2.2 集成测试（14 个，`tests/writeback_probe.rs`，均通过；真实子进程 + 临时目录清理）

1. `normal_run_replaces_target_identity_and_commits_db_once`
2. `checkpoint_a_after_replace_before_db_rolls_forward_exactly_once`
3. `checkpoint_b_after_db_commit_cleans_up_without_double_increment`
4. `unknown_target_with_original_backup_rolls_back_from_backup`
5. `original_target_after_checkpoint_a_fails_intact_and_cleans_up`
6. `finalizing_with_old_db_redoes_the_db_commit_exactly_once`
7. `unknown_target_without_original_backup_reports_failure_and_keeps_files`
8. `finalizing_with_original_or_unknown_target_follows_the_safe_branches`
9. `already_new_db_with_written_target_rolls_forward_without_incrementing`（本轮新增）
10. `already_new_db_with_original_target_is_recovery_failed_and_keeps_files`（本轮新增）
11. `rename_tests_show_std_rename_overwrites_but_no_replace_primitive_refuses`
12. `cross_volume_move_fails_with_17_and_cross_volume_backup_observes_1175`（本轮实际执行，未跳过：`D:\toolchains\cache` 存在且与仓库所在 E: 不同卷）
13. `replace_failure_suite_records_missing_replacement_and_locked_target_intact`
14. `help_and_unknown_subcommand_emit_single_json_documents`

- 集成测试夹具基目录：`CARGO_MANIFEST_DIR/../../build/pm-test-tmp`（位于含中文的仓库路径 `E:\AI内容\GitHub项目\personal-music\...` 下），跨卷另一目录 `D:\toolchains\cache\pm-test-tmp`，每个测试结束时清理（`PM_S2_03_KEEP_TMP` 未设置）。因此中文路径实际经过了 Rust `Path`/Win32 wide 参数；手动日志则使用纯 ASCII 临时根路径。测试运行后仓库 `build/pm-test-tmp` 仅剩此前已有的 `s2-03-dev`、`volcheck`（非本轮创建，未动）。
- 探针集成测试只在 Windows 编译（bin 直接依赖 `windows` crate 与 Windows API）；本轮未跑远端 CI。

## 3. 手动探针实跑（命令、结果、耗时）

- 二进制：`D:\toolchains\cache\cargo-target-msvc\debug\pm-writeback-probe.exe`，SHA-256 `C460603CFDDF6918A06E9CE75BE5CA24CD51B8E62BC5E7A20CAABD4BE0DC7DF8`（最终源码 `cargo build --offline --bin pm-writeback-probe` 后哈希不变）。
- 运行环境：Windows 11 10.0.26300 / AMD64；时间 2026-12-28T02:23:09Z–02:23:22Z（UTC；本机 +08:00 的 10:23）。
- 夹具根：`D:\toolchains\cache\pm-s2-03-manual`（D: 卷）与 `E:\pm-s2-03-other-volume`（E: 卷，跨卷对照）；全部由探针/运行脚本新建，结束时已删除（日志末行 `removed generated fixture dirs`）。卷序列号：D: `0xC6A22763A2275769`（十进制 14313045874612590441），E: `0x06C03B6DC03B625B`（十进制 486454102318604891）。
- 固定夹具内容：原始 `pm-s2-03 original audio payload | track=track-s2-03-probe | metadata_version=1`（sha256 `698c41c210715cab77e7008394fef9a016323421f08842900407ef21d1b15496`，79 B），替换 `pm-s2-03 replacement audio payload | track=track-s2-03-probe | metadata_version=2 | title=S2-03 New Title`（sha256 `e5c7fb3845eb16586652a0710b71f345fa67ebc3472456b3d91fafe072bac659`，106 B）。
- 完整命令行、退出码、逐命令耗时与 JSON 摘要（含 8 个章节）见 [s2-03-probe-run.log](s2-03-probe-run.log)；运行脚本仅在本机 `D:\toolchains\cache\logs\run_s2_03_manual.py`（未入库），原始完整 JSON 仅在本机 `D:\toolchains\cache\logs\s2-03-manual-raw\`（未入库）。下表为摘要：

| # | 命令（省略公共 `--dir D:\toolchains\cache\pm-s2-03-manual\...` 前缀） | exit | 耗时 ms | 关键结果 |
| --- | --- | --- | --- | --- |
| 1 | `identity --path ...\identity-fixture.bin`（"abc"） | 0 | 14.2 | file_id `04920500000002000000000000000000`，vol `0xC6A22763A2275769`，sha256("abc") 正确 |
| 2 | `identity` 再次 | 0 | 11.3 | file_id / volume 与第 1 次相同（stable=true） |
| 3 | `run --dir ...\normal --crash none` | 0 | 62.8 | `phase=completed`、journal `completed`、8 项 checks 全 true、FileID 原 `08920500000002000000000000000000` → 最终 `0b920500000004000000000000000000`、DB v2、temp/backup 清理 |
| 4 | `identity --path ...\normal\probe-track.flac` | 0 | 14.4 | 最终目标内容/FileID 与 run 报告一致（见日志第 3 节） |
| 5 | `recover --dir ...\normal` | 0 | 15.0 | `already_terminal`（completed→completed），DB 2→2，不改文件 |
| 6 | `run --dir ...\checkpoint-a --crash after-replace-before-db` | **3221226505**（`0xC0000409`） | 2,944.1 | 真实 abort；journal `replacing`、DB v1、目标新字节/FileID `12920500000002000000000000000000`、backup 原内容 |
| 7 | `run --dir ...\checkpoint-a --crash none`（非终态重跑） | 1 | 16.2 | `ok=false`：journal 非终态 `replacing`，拒绝启动 |
| 8 | `recover --dir ...\checkpoint-a` | 0 | 33.2 | `rolled_forward`（replacing→completed），DB 1→2，checks 全 true，backup/temp 清理 |
| 9 | `recover --dir ...\checkpoint-a` 再次 | 0 | 12.1 | `already_terminal`（completed），DB 2→2 |
| 10 | `run --dir ...\checkpoint-b --crash after-db-before-cleanup` | **3221226505** | 2,921.0 | 真实 abort；journal `finalizing`、DB v2、目标新字节/FileID `1b920500000002000000000000000000`、backup 仍在 |
| 11 | `recover --dir ...\checkpoint-b` | 0 | 23.0 | `completed_after_db_commit`（finalizing→completed），DB 2→2（`db_changed=false`），只清理 backup/temp |
| 12 | `recover --dir ...\checkpoint-b` 再次 | 0 | 14.7 | `already_terminal`，DB 2→2 |
| 13 | `run --dir ...\rollback --crash after-replace-before-db` | **3221226505** | 3,416.7 | 真实 abort；journal `replacing`、DB v1 |
| 14 | `identity --path ...\rollback\probe-track.flac`（篡改后） | 0 | 16.7 | 用 56 B 未知字节原地覆盖后，FileID 仍为替换 FileID（`equals_replacement=True`）；sha `3df7abaa8b092f26d819ff59a5a048a3434c97f7bd3bda3027188d9ade1ab5da` |
| 15 | `recover --dir ...\rollback` | 0 | 23.9 | `rolled_back_from_backup`（replacing→rolled_back）；目标恢复原始 sha/原始 FileID `20920500000002000000000000000000`；DB v1 不变；backup/temp 清理 |
| 16 | `identity --path ...\rollback\probe-track.flac`（恢复后） | 0 | 8.9 | FileID 等于原 FileID、sha=原 sha（`restored_target_file_id_equals_original=True`） |
| 17 | `recover --dir ...\rollback` 再次 | 0 | 11.1 | `already_terminal`（rolled_back→rolled_back），DB 1→1 |
| 18 | `run --dir ...\recovery-failed --crash after-replace-before-db` | **3221226505** | 2,850.5 | 真实 abort；journal `replacing`、DB v1；随后写未知字节并删除 backup |
| 19 | `recover --dir ...\recovery-failed` | 1 | 13.7 | `action=recovery_failed`（replacing→replacing），DB 1→1，journal 保持非终态，文件保留 |
| 20 | `rename-tests --dir ...\rename --other-volume E:\pm-s2-03-other-volume` | 0 | 27.0 | 见第 3.4 节 |
| 21 | `replace-failure-tests --dir ...\replace --other-volume E:\pm-s2-03-other-volume` | 0 | 176.9 | `observed_1175_1177_codes=[1175]`；6 个场景见第 3.5 节 |

### 3.1 identity / FILE_ID_INFO

- 对 `identity-fixture.bin`（内容 `abc`）：`file_id_hex=04920500000002000000000000000000`（32 个十六进制字符 = 128 位 `FileId.Identifier`，按原始字节顺序转 hex），`volume_serial_hex=0xC6A22763A2275769`，`content_sha256=ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad`；`api=GetFileInformationByHandleEx(FileIdInfo) -> FILE_ID_INFO { VolumeSerialNumber: u64, FileId.Identifier: [u8; 16] }`；两次 `identity` 的 FileID 与卷序列号完全一致。
- 实现只使用 `FILE_ID_INFO`（`src/bin/writeback_probe.rs` 的 `file_identity`），未使用 `BY_HANDLE_FILE_INFORMATION` 的 64 位索引。

### 3.2 正常 run、检查点 A/B、回滚与 recovery_failed

- **正常 run（#3–#5）**：`original_identity=08920500000002000000000000000000`；`replacement_identity=final_identity=0b920500000004000000000000000000`；`target_after_replace` 为最终内容/最终 FileID；`backup_after_replace` 为原始 sha 与原 FileID（`0892...`）；`temp_after_replace.exists=false`；8 项 `checks` 全 true（含 `backup_identity_equals_original_identity=true`、`target_identity_equals_replacement_pre_replace_identity=true`、`target_identity_differs_from_original=true`）。DB 为 `metadata_version=2`、`title="S2-03 New Title"`、`file_id_hex=0b92...`、`content_sha256=新 sha`；清理后 temp/backup 不存在；随后 `recover` 返回 `already_terminal`、DB 2→2。
- **检查点 A（#6–#9）**：子进程真实 `abort`（exit `3221226505` = `0xC0000409`）；磁盘 journal `replacing`、DB v1（旧 title/旧 FileID）、目标新内容/新 FileID（`12920500000002000000000000000000`）、backup 原内容原 FileID、temp 不存在。`recover` 动作 `rolled_forward`：state_before `replacing` → state_after `completed`；`db_version_before=1` → `db_version_after=2`；`target_matches_db_content=true`、`target_matches_db_identity=true`、`journal_final_identity_matches_target=true`、`target_matches_written_sha256=true`；backup/temp 清理；再次 `recover` `already_terminal`、DB 2→2。非终态时再次 `run` 被拒绝，未覆盖任何文件（#7）。
- **检查点 B（#10–#12）**：实例同上但 journal `finalizing`、DB 已 v2、backup 仍为原始内容、目标为最终 FileID（`1b920500000002000000000000000000`）。`recover` 动作 `completed_after_db_commit`：state_before `finalizing` → state_after `completed`；DB 2→2（`db_changed=false`，不重复 +1）；备份/temp 清理；checks 全 true；再次 `recover` `already_terminal`、DB 2→2。
- **回滚分支（#13–#17）**：检查点 A 后用未知字节原地覆盖目标（`tampered_sha256=3df7abaa8b092f26d819ff59a5a048a3434c97f7bd3bda3027188d9ade1ab5da`，目标 FileID 仍是替换 FileID），backup 仍为原始哈希。`recover` 动作 `rolled_back_from_backup`：replacing→rolled_back；把 backup 移回目标后 `target.sha256=698c...` 且 `file_id_hex=20920500000002000000000000000000`（**恢复为原 FileID**）；`db_version_before=1` → after `1`、`db_changed=false`；checks：`target_matches_db_content=true`、`target_matches_db_identity=true`、`target_matches_original_sha256=true`、`target_matches_written_sha256=false`、`journal_final_identity_matches_target=false`（此时目标已是原文件、journal 的 final_identity 是替换值，属预期）；backup/temp 清理；再次 `recover` `already_terminal`。
- **recovery_failed 分支（#18–#19）**：检查点 A 后目标写未知字节、删除 backup；`recover` exit 1，`ok=false`，`action=recovery_failed`，`state_before=replacing`、`state_after=replacing`；`db_version_before=1`、`db_version_after=1`、`db_changed=false`；`error.message="target hash is neither original nor written, and no backup with the original hash exists; keeping all files"`；磁盘 journal 仍 `replacing`、DB v1、目标字节保留（不清理）。

### 3.3 恢复决策表（journal 状态 + 内容哈希；附覆盖情况）

规则来源 `src/bin/writeback_probe.rs` 的 `apply_recovery`：不根据 `ReplaceFileW` 错误码决定；分类 `target_hash_class` ∈ `written | original | unknown | missing`；DB“已新”指 `db_matches_new`（版本 = new、内容哈希 = written、title = new、track_id 一致、file_id 若 journal 有 final_identity 则相等）。`recovery_failed` 的 `recover` 退出码为 1，journal 保持非终态、不清理任何文件；其余动作为 exit 0。

| # | journal | 目标哈希 | DB | backup | 动作 | 新状态 | 覆盖 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 终态（`completed`/`rolled_back`/`failed`） | 任意 | 任意 | 任意 | `already_terminal` | 不变 | 手动日志 #5/#9/#12/#17；集成测试 1/2/3/4/5/6/8 等 |
| 2 | `replacing` | `written` | 非新 | 任意 | `rolled_forward`（提交 DB 用目标实时 FileID；清理） | `completed` | 手动 #8、`existing_backup`；集成 2、13 |
| 3 | `replacing` | `written` | 已新 | 任意 | `rolled_forward`（不重复递增；清理） | `completed` | **新增集成 9**（`already_new_db_with_written_target_rolls_forward_without_incrementing`） |
| 4 | `replacing` | `original` | 非新 | 任意 | `failed_original_intact`（DB 不变；清理） | `failed` | 手动 #21 的 4 个失败场景；集成 5、13 |
| 5 | `replacing` | `original` | 已新 | 任意 | `recovery_failed`（保留） | 保持 `replacing` | **新增集成 10(a)** |
| 6 | `replacing` | `unknown`/`missing` | 非新 | 原始哈希 | `rolled_back_from_backup`（移回 backup；DB 不变；清理） | `rolled_back` | 手动 #15；集成 4 |
| 7 | `replacing` | `unknown`/`missing` | 非新 | 无有效原始备份 | `recovery_failed`（保留） | 保持 `replacing` | 手动 #19；集成 7 |
| 8 | `replacing` | `unknown`/`missing` | 已新 | 任意 | `recovery_failed`（保留） | 保持 `replacing` | 代码分支，未单独测试（与 #5 共用 `db_committed` 检查） |
| 9 | `finalizing` | `written` | 已新 | 任意 | `completed_after_db_commit`（只清理；DB 不变） | `completed` | 手动 #11；集成 3、6 前置/10(b) 等 |
| 10 | `finalizing` | `written` | 非新 | 任意 | `redid_db_commit`（补提交 DB；清理） | `completed` | 集成 6（人工把 DB 改回 v1） |
| 11 | `finalizing` | `original` | 非新 | 任意 | `failed_original_intact`（清理） | `failed` | 集成 8(a)（人工改回 DB v1 + 目标原字节） |
| 12 | `finalizing` | `original` | 已新 | 任意 | `recovery_failed`（保留） | 保持 `finalizing` | **新增集成 10(b)** |
| 13 | `finalizing` | `unknown`/`missing` | 任意 | 任意 | `recovery_failed`（保留） | 保持 `finalizing` | 集成 8(b)（旧 DB）；DB 已新 + unknown 为同一安全分支，未单独测试 |
| 14 | 未知状态 | 任意 | 任意 | 任意 | `recovery_failed`（保留；`unknown journal state`） | 不写 journal | 代码分支，未测试 |

- 说明：`replace-failure-tests` 的预置 journal 没有 `final_identity`（未成功替换成功前不会记录），所以这些场景的 `recover` 报告 `journal_final_identity_matches_target=false` 属预期；`rolled_forward` 提交 DB 的 `file_id` 来自恢复时从目标实时读取的 FILE_ID_INFO。正常 `run` 路径在 `ReplaceFileW` 后立即写入 `final_identity`，所以检查点 A 的 `journal_final_identity_matches_target=true`。
 - 除表中显式标注“未测试/未单独测试”的项（`missing` 目标子情形、未知 journal 状态、DB 已新 + unknown 的部分组合）外，其余分支在手动日志和/或集成测试中有直接断言。独立 QA 的边界复核见 [2026-12-28-pc-s2-03-qa.md](2026-12-28-pc-s2-03-qa.md)。

### 3.4 rename-tests 实际观测

- `std_fs_rename_overwrite`：`std::fs::rename(src, 已存在 dst)` 返回 `ok=true`、`destination_was_overwritten=true`、`source_exists_after=false`；目标 sha 从 `2da1d6...` 变成源 sha `c35e9c...`，源消失。结论：本机 Windows 上 `std::fs::rename` 会覆盖已存在目标，上传发布不可用它做“不覆盖”保证。
- `move_no_replace_existing_destination`：`MoveFileExW(flags=0)`（`MOVEFILE_REPLACE_EXISTING=false`、`MOVEFILE_COPY_ALLOWED=false`）对已存在目标返回 `ok=false`、`win32_code=183`（`ERROR_ALREADY_EXISTS`）、`hresult=0x800700B7`；`source_intact=true`、`destination_unchanged=true`、`failed_with_expected_code_and_state=true`（期望码 [183, 80]）；源/目标内容均未变。
- `same_volume_part_to_final`：同卷（源与目标均 D:，`same_volume_serial=true`）`incoming/upload_0001.part → library/final_track.flac` 使用 `MoveFileExW(flags=0)` 成功（`moved_ok=true`、源消失、目标字节一致，目标 file_id `38920500000003000000000000000000`、vol `0xC6A22763A2275769`）。
- `cross_volume_without_copy_allowed`：`--other-volume E:\pm-s2-03-other-volume` 时实际执行（`skipped=false`、`distinct_volumes=true`，源卷 D: `0xC6A22763A2275769`，目标卷 E: `0x06C03B6DC03B625B`）；`MoveFileExW(flags=0)` 失败 `win32_code=17`（`ERROR_NOT_SAME_DEVICE`）、`hresult=0x80070011`；`source_intact=true`、`destination_exists_after=false`、`failed_with_error_not_same_device_17=true`。
- `scanner_exclusion_note`：temp/backup 为 `<target>.tmp` / `<target>.bak`（非音频扩展名）；真实 staging 目录 `.personal-music-incoming` 的扫描排除属 S4，本探针未实现，测试用普通 `incoming/`。

### 3.5 replace-failure-tests 实际观测（本次 observed_1175_1177_codes = [1175]）

| 场景 | ReplaceFileW 结果（ok / win32_code / hresult） | ReplaceFileW 后、恢复前磁盘状态 | recover 动作；DB；终态 |
| --- | --- | --- | --- |
| `missing_replacement`（替换文件不存在） | false / 2 `ERROR_FILE_NOT_FOUND` / `0x80070002` | 目标原始 sha、原 FileID `3e920500000002000000000000000000`；temp 不存在；backup 不存在 | `failed_original_intact`；DB 1→1；终态 `failed` |
| `locked_target`（目标只共享读，持锁） | false / 32 `ERROR_SHARING_VIOLATION` / `0x80070020` | 目标原始 sha、原 FileID `42920500000002000000000000000000`；temp 新字节仍在；backup 不存在 | `failed_original_intact`（清理 temp）；DB 1→1；`failed` |
| `locked_replacement`（替换文件只共享读） | false / 32 `ERROR_SHARING_VIOLATION` / `0x80070020` | 目标原始 sha、原 FileID `46920500000003000000000000000000`；temp 新字节仍在；backup 不存在 | `failed_original_intact`（清理 temp）；DB 1→1；`failed` |
| `readonly_target`（目标只读属性） | false / 5 `ERROR_ACCESS_DENIED` / `0x80070005` | 目标原始 sha、原 FileID `4a920500000003000000000000000000`；temp 新字节仍在；backup 不存在 | `failed_original_intact`（清理 temp）；DB 1→1；`failed` |
| `existing_backup`（备份路径已有文件） | **true**（无错误码；已存在的 backup 被替换为原目标内容） | 目标新 sha/新 FileID `51920500000003000000000000000000`；backup 为原始 sha；temp 被消耗 | `rolled_forward`；DB 1→2；终态 `completed` |
| `backup_on_other_volume`（backup 在 E:，目标/temp 在 D:） | **false / 1175 `ERROR_UNABLE_TO_REMOVE_REPLACED` / `0x80070497`** | 目标原始 sha、原 FileID `53920500000002000000000000000000`；temp 新字节仍在；E: 上 backup 未创建（`exists=false`） | `failed_original_intact`（清理 temp）；DB 1→1；终态 `failed` |

- 本次 `observed_1175_1177_codes=[1175]`（由实际观察码派生）；**1176 / 1177 没有在本次运行触发**。`documented_failure_codes` 对 1175/1176/1177 给出 `name`、`class`、`documented_state`、`recovery_rule`、`atomicity_guaranteed=false`；其中 1175 = `unable_to_remove_replaced`、1176 = `unable_to_move_replacement`、1177 = `unable_to_move_replacement_2`；三者的恢复规则均为同一 `HASH_RECOVERY_RULE`（不信任错误码、按 journal+哈希）。1176/1177 仅由确定性映射与 bin 单测 `replace_failure_mapping_covers_1175_1177` 覆盖。
- 失败场景都先把 journal 留在 `replacing`（未写 `final_identity`），随后调用与 `recover` 相同的 `recover_at`；`planned` 的“原目标失败保持原内容/DB 不变、清理 temp”在 4 个失败场景 + 跨卷 backup 的 1175 上都实测（`target_matches_db_content=true`、`target_matches_db_identity=true`）。

## 4. 性能无关的结果与耗时口径

- 本任务验证的是**文件系统语义与恢复正确性**，不是性能。所有 `pm-writeback-probe` 耗时都是 debug 二进制在小文本夹具（79/106 B）、单机、单次运行的墙钟毫秒；没有统计重复次数、预热、吞吐或延迟分布，也没有操作真实音频/标签/SQLite，因此**不能**用作 S4 的写回性能证据或回归阈值。
- 手动耗时观察（仅用于复现成本与说明“两检查点确实经过真实 abort”）：
  - 非 abort 的 `run` 62.8 ms；`recover` 11.1–33.2 ms；`identity` 8.9–16.7 ms；`rename-tests` 27.0 ms；`replace-failure-tests` 176.9 ms（6 个场景含 1 次成功替换）。
  - `--crash` 子进程 `abort` 每次约 2.85–3.42 s（总计 4 次：A、B、回滚、recovery_failed 各一次）；退出码 `3221226505`（`0xC0000409`）。这是 abort/进程终止路径在本机的开销，**不是**写回事务耗时；测试套件 6.67 s 也主要花在这些子进程与真实子进程启动上。
  - 手动日志全程 13 s（含 ≥21 次探针子进程、文件哈希、其中 4 次 abort），夹具目录最后清理。
- 编译/检查耗时（第 2 节）只反映本机缓存状态下的开发工具链时间；例如冷启动 clippy 14.4 s、增量 clippy 0.58–0.79 s，没有性能含义。

## 5. 已知偏差与未验证项

1. **安全优先偏差（真实崩溃点不可达）**：若 DB 已记录新版本而目标内容却是 `original` 或 `unknown`，或 `finalizing` 遇 `unknown`/`missing` 目标，恢复不按字面清理 backup，而是返回 `recovery_failed` 并保留全部文件、保持非终态（exit 1）；`replacing`/`finalizing` + DB 已新 + 目标原始由新增集成测试覆盖（`already_new_db_with_original_target_is_recovery_failed_and_keeps_files`），其余同族组合（`unknown` + DB 已新、未知 journal 状态）是代码分支、未单独测试。正常两个真实 abort 检查点不会产生这些组合。
2. **人工“原字节原地写回”不校验 FileID**：真实 `ReplaceFileW` 失败时目标未被替换，目标内容与原 FileID 都保持原样，与 DB 一致；但若人为把原始字节原地写回已被替换的目标路径，内容哈希会分类为 `original` 并触发 `failed_original_intact`，此时目标 FileID 可能仍是替换文件的 FileID，而 DB 仍是原 FileID（`target_matches_db_identity=false`）。集成测试 `original_target_after_checkpoint_a_fails_intact_and_cleans_up` 只断言内容/DB/清理，未断言这种人工场景的 FileID 一致。恢复判定按内容哈希，不把 FileID 作为恢复条件。
3. **`replace-failure-tests` 的 `journal_final_identity_matches_target=false`**：这些场景的预置 journal 在失败替换时没有 `final_identity`（`run` 只在替换成功后才写），因此该检查为 false 属预期；不能误读为 FileID 不一致的数据丢失。`rolled_forward` 的 DB `file_id` 来自恢复时从目标重新读取的 FILE_ID_INFO。
4. **1176/1177 未实际触发；1175 为本机观察**：跨卷 backup 在本机（Windows 11 26300 / NTFS，D:→E:）返回 1175，集成测试硬编码断言 1175 与 `std::fs::rename` 覆盖行为，均为本机实测记录，不代表所有 Windows 版本/文件系统；恢复逻辑不依赖错误码。1176/1177 只有确定性映射 + 单测，与真实磁盘状态的关系以 Microsoft 文档（映射中的 `documented_state`）为准，未经本机触发验证。其它失败码（如 SMB 下的行为）未覆盖。
5. **fake JSON DB 非 SQLite/WAL**：`probe-library.db.json` 为单 JSON 文件；无真实 schema、事务、WAL、并发读写/锁/迁移、连接/权限/磁盘满处理；“DB 提交”只是 `tmp → sync_all → MoveFileExW(REPLACE_EXISTING) → sync_all` 替换该 JSON。未验证 SQLite 事务与文件替换/ journal 的一致性（S4 必做）。
6. **无 lofty 写回、无真实音频**：夹具内容是短文本，目标名为 `.flac` 但不是音频；不验证标签/封面/编码/解码/大文件/长音频、lofty 保存失败/回读、真实写后播放、真实文件哈希。`ReplaceFileW` 只替换字节，未验证真实音频元数据写回。
7. **人工失败分支**：锁定（只共享读）、只读属性、已有 backup、跨卷 backup、删除 backup、未知字节篡改目标、手工改 DB 为旧版/新版均为测试或手动夹具构造（测试中也用 `write_old_db`/`write_new_db` 改 DB 模拟 out-of-model 状态）；真实世界的杀毒/索引器占用、磁盘满、权限/ACL、加密/压缩、SMB/UNC、网络盘、断电/蓝屏、写缓存丢失、并发扫描均未验证。
8. **非原子、非电源故障级**：`ReplaceFileW` + journal + fake DB 提交不是跨文件事务，仅有两个检查点的进程 `abort` 测试与哈希/mtime 级恢复；未做断电/掉电或 NTFS 事务测试；`atomic_write_bytes` 只对文件 `sync_all`，没有目录/卷级 fsync；`MoveFileExW(MOVEFILE_REPLACE_EXISTING)` 替换 journal/DB 的元数据持久性未在掉电条件下验证。`ReplaceFileW` 本身按其文档/实测并非原子操作。
9. **跨卷与文件系统**：`MoveFileExW(flags=0)` 跨卷返回 17、`ReplaceFileW` 的 backup 跨卷返回 1175（本机观察）→ staging/backup 必须与目标同卷。跨卷集成测试依赖存在与仓库不同卷的 `D:\toolchains\cache`（或 `PM_S2_03_OTHER_VOLUME`），缺失时测试直接 `return`（以通过计，跳过跨卷断言；`rename-tests` 输出 `skipped=true`）；本机实际执行未跳过。exFAT/FAT32/ReFS/网络盘、SMB、加密文件系统、长路径（>MAX_PATH）、UNC 路径未测；探针使用 `std::path::absolute` 与 wide API，但只覆盖本机 NTFS 与含中文的普通长度路径（集成测试路径含 `E:\AI内容\...`）。
10. **测试的可复现性限制**：集成测试硬编码本机观察（1175、`std::fs::rename` 覆盖、替换 FileID ≠ 原 FileID 的关系等）；没有远端 CI 运行记录；探针仅 Windows。`Cargo.toml` 新增的只是 `Win32_Storage_FileSystem` feature 与 `[[bin]]`，无新 crate，但全 crate 的 Windows-only 依赖结构未变。
11. **探针非生产语义**：`run` 是固定常量的单文件、单版本 1→2；没有多曲目、并发扫描/写回、取消/重试、部分失败回滚多文件、真实 UI；`run --dir` 遇终态 journal 会重置探针自有文件，遇非终态拒绝，无 journal 但已有探针文件也拒绝。恢复报告含绝对路径（探针报告；生产日志/UI 不应照搬）。
12. **范围与流程**：未提交、未打 tag；未改开发记录第 18 节/计划 S2-03 行/根 README/技术决策（不在本任务允许修改的文件内）；未另派独立 QA（同一开发者收尾自验）；S1-07（真实曲库 1 天/远端 CI）仍未关闭，S2-01/S2-04/S2-05 不在本轮范围；本任务只交付 S2-03 探针结论与证据。
13. **WIP 文档数字与最终不同**：WIP 记录写“12 个集成测试、11 passed + 1 failed（修正后未重跑）”，是 2026-12-25 的历史状态；本轮实测为 14 个集成测试全部通过（最终 102 total）。WIP 文件保持未改，以本文件为准。

## 6. 对 S4-03（真实写回）的建议

1. **写回事务顺序（建议）**：① 在目标库同卷的 staging（如 `.personal-music-incoming`）写 `<target>.tmp`，用 lofty 写入元数据并复核（读回标签/内容哈希、必要时 fsync）；② 先写 `replacing` journal（track_id、原/新内容哈希、原 FileID + 卷序列号、目标/temp/backup 路径、原/新 metadata_version、旧 title/新 title）；③ 同卷 `ReplaceFileW(target, temp, backup)`；④ 立即用 `GetFileInformationByHandleEx(FileIdInfo)` 读取最终 `FILE_ID_INFO` 并写 `final_identity` 到 journal；⑤ 写 `finalizing` journal；⑥ 在 SQLite 事务中提交新元数据/新 FileID/哈希与 `metadata_version + 1`（带旧版本条件/幂等键，保证只 +1 一次）；⑦ 删除 temp/backup；⑧ 写 `completed` journal。
2. **恢复（启动/重试时）**：扫描未终态的 journal，按“journal 状态 + 目标/备份内容哈希”执行：written→前滚提交 DB（使用目标实时 FileID；若 DB 已新则不重复递增）；original→`failed_original_intact`（DB 不变、清理）；unknown/missing 且有原始哈希 backup→把 backup 移回目标（恢复原字节与原 FileID）并标记 `rolled_back`；其余→保留全部文件、`recovery_failed`、明确告警供人工处理。**绝不能用 `ReplaceFileW` 错误码代替磁盘状态检查**，也不能在不确定时删除 backup。
3. **发布/重命名**：不要用 `std::fs::rename` 发布上传（本机会覆盖已存在目标）；用 `MoveFileExW(flags=0)`（不带 `MOVEFILE_REPLACE_EXISTING`、`MOVEFILE_COPY_ALLOWED`），已存在目标 183/80 映射为明确的“目标已存在/冲突”错误并走打磨后的 UX，不覆盖。staging 和 backup 必须同卷（跨卷分别会 17 / 1175）；如目标库在可移动/网络盘，需要单独验证或退路（先在真实目标卷上 staging）。
4. **FileID 写入 DB 与模型**：把 `FILE_ID_INFO` 的卷序列号（u64）与 128 位 FileId 存为二进制/两个 u64/32 hex，替换后更新索引/DB；不要使用 `BY_HANDLE_FILE_INFORMATION` 的 32 位索引。`ReplaceFileW` 后目标 FileID 变为替换文件 ID（本机观察），因此“写回前读的 FileID 直接保留”是错的；回滚恢复 backup 后 FileID 回到原 FileID（本机观察），DB 若引用 FileID 需按恢复结果同步。
5. **扫描排除与目录布局**：`.personal-music-incoming`（以及 temp/backup 名、journal/fake DB 等 S4 真实副产物）必须从库扫描中排除；探针未实现该排除，夹具的 `incoming/` 只是普通目录。S4 需在真实扫描器里实现并测试“staging/backup/temp 不被当作曲目、不重复入库、重启后可恢复”。
6. **错误处理与用户反馈**：ReplaceFileW 失败时原文件仍可用（`failed_original_intact` 实测原内容/原 FileID/DB 不变），不要向用户显示“写回成功”；`recovery_failed` 必须有显式状态/日志与人工修复路径，不能静默清理；内部日志记录 `win32_code`/`hresult` 与实际哈希，用户可见信息不含完整本地绝对路径。1175–1177 仅作为诊断映射；若实际遇到 1176/1177（本探针未触发），先记录实际文件状态再按第 2 条规则处理。
7. **S4 必补验证**：真实媒体文件副本（不是真实曲库直接测试）上的 lofty 标签/封面写回与读回复核；SQLite 事务与 journal/版本幂等的交互；并发扫描/播放期间写回；文件被占用、只读、磁盘满、权限/ACL、杀毒软件、断电/蓝屏、SMB/UNC/其它文件系统、长路径；`.personal-music-incoming` 排除与清理；失败/恢复场景的 UI/日志；真实环境行为可能与探针夹具不同，需要单独证据。
8. **性能另测**：本证据不提供写回性能结论；S4 应另行设计真实的写回吞吐/延迟/崩溃恢复耗时基准（含真实音频与 SQLite），不要复用本文件的 debug 毫秒数。

## 7. 验收要求对照

| 要求 | 结果与证据 |
| --- | --- |
| 不碰真实曲库/真实音乐文件（仅临时/复制/合成夹具） | 满足：手动与集成夹具全部为生成文件；手动路径仅 `D:\toolchains\cache\pm-s2-03-manual`、`E:\pm-s2-03-other-volume`（运行后已删）与仓库 `build\pm-test-tmp`（临时测试目录自动清理）；未读取真实曲库/DB/音乐（见 `3、`1 和日志） |
| 验证 ReplaceFile/FileID 变化、`FILE_ID_INFO` 128 位 | 满足：`identity`/`run`/`recover` 实测 FileID 32 hex、卷序列号；ReplaceFileW 后目标 FileID = 替换文件 FileID、≠原 FileID；backup 保留原 FileID（第 3.1–3.2 节） |
| 两种强杀点能恢复（检查点 A、B） | 满足：真实 `abort`（exit `3221226505`）；A→`rolled_forward`（DB 1→2，不重复），B→`completed_after_db_commit`（DB 2→2，只清理）；再次 `recover` `already_terminal`；集成测试 2/3 + 手动日志 #6–#12 |
| 回滚 | 满足：未知目标 + 原始哈希 backup → `rolled_back_from_backup`，原字节与原 FileID 恢复、DB 不变（#13–#17）；`recovery_failed` 保留全部文件（#18–#19） |
| 目标已存在时验证 `std::fs::rename` 覆盖并改用不覆盖原语 | 满足：`std::fs::rename` 实测覆盖（`destination_was_overwritten=true`）；`MoveFileExW(flags=0)` 返回 183、源/目标不变；同卷改名成功；跨卷 17（第 3.4 节） |
| 记录 ReplaceFile 1175–1177 失败状态与处理 | 1175 实际触发（跨卷 backup：失败 1175、目标原内容/原 FileID、temp 仍在、backup 未创建、恢复 `failed_original_intact`）；1176/1177 未实际触发，仅有确定性映射 + bin 单测，已在 README/本文件明确标注；失败处理为 journal+哈希规则而非错误码（第 3.5、3.3 节） |
| 更新 README S2-03 节与最终证据 | 满足：[README](../../native/rust_core/README.md) 新增 S2-03 节；本文件；[手动日志](s2-03-probe-run.log)；WIP 文件保持未改 |
| fmt / test / clippy 全绿 | 满足：fmt --check 0；clippy -D warnings 0 warning；test 102 passed（84+4+14+0）；修复了一个 clippy 错误并新增 2 个安全测试（第 2 节） |
| 限制如实列出（fake JSON DB、无 lofty、人工失败分支、非原子、跨卷 backup 等） | 满足：见第 5 节与本文件第 3 节；README 限制节 |

## 8. 改动文件清单、未做事项与交付边界

**本任务允许且实际改动的文件（相对起点 7ec52b4）**：

| 文件 | 状态 | 最终大小 / SHA-256 |
| --- | --- | --- |
| `native/rust_core/Cargo.toml` | WIP 修改，本收尾未再改 | 1,307 B / `08518F8158EE37EC93006CF486DBDDFAB85C8CA543A4CA69761DF3EE91FCEDF3` |
| `native/rust_core/src/bin/writeback_probe.rs` | 新建（WIP）+ clippy 修复 | 93,054 B / `3F25912A41BD190D11DDEC63DD2CFAF08447CACB9B2BAABFECD9C91D95E9C7CE` |
| `native/rust_core/tests/writeback_probe.rs` | 新建（WIP）+ 删重复注释 + 2 个新测试 | 66,612 B / `AA692E509E74DB6A413AC8816D3E9DCA5FEA02C3B55F445410502F21EBC440CD` |
| `native/rust_core/README.md` | 追加 S2-03 节 | 62,165 B / `5FDE829363D23ECEE11110E403EA88B860308FB2D6DCF53EC4F835660453C08C` |
| `docs/evidence/s2-03-probe-run.log` | 新建 | 36,112 B / `2124B7291506388AEB5F00A987B097002CABFA9AAFF8E3A594A6F3EE1342547C` |
| `docs/evidence/2026-12-28-pc-s2-03-writeback.md` | 新建（本文件） | 最终哈希见交付报告（文件自身无法内嵌） |

**明确未改**：`docs/evidence/2026-12-25-pc-s2-03-wip.md`（保持历史）；`native/rust_core/src/lib.rs`、`playback.rs`、`engine.rs`、`app.rs`、`main.rs`、`src/*` 其它生产模块；`apps/pc/**`；`packages/pm_domain/**`；`docs/开发记录/README.md`、`docs/开发计划/**`、根 `README.md`（不在本任务允许修改范围）；未新增 crate、未修改 `Cargo.lock`。警告/说明：工作区另有并行任务对 `services/pc_core/**` 的修改，不是本任务所为，未触碰；本轮也未暂存/提交任何文件。

**未做/留给 lead 或后续**：
- 未 `git add/commit/push/tag`；建议 lead 审核本变更后自行提交并打 S2-03 tag；工作区其他并行改动不在本任务提交范围内。
 - **提交说明（lead 已更新）**：根 `.gitignore` 原先的 `*.log` 会忽略 `docs/evidence/s2-03-probe-run.log`；lead 已追加 `!docs/evidence/*.log` 例外并确认 `git check-ignore -v` 命中该例外，日志可正常 `git add`（无需 `-f`）。本证据 `.md` 不受影响。
- 未更新开发记录第 18 节之后的完成状态、计划 S2-03 行、根 README、技术决策文档（超出允许改动范围）。
- 未另派独立 QA；未跑远端 CI；未在真实曲库/真实音乐文件上测试；未实现 `.personal-music-incoming` 扫描排除；未做真实 lofty/SQLite 写回（S4 范围）。
- 任务板：`task-1` 已领取（claim）并在完成后标记 complete（revision 见任务板）；未自行创建/完成其它任务。

**S2-03 一句话结论**：在 Windows 11 / NTFS / 本机两卷上，同卷 `ReplaceFileW` 替换、`FILE_ID_INFO` 128 位身份、journal 两检查点强杀恢复、`MoveFileExW(flags=0)` 不覆盖改名与“journal+内容哈希”恢复规则均实测可行；`ReplaceFileW` 非原子、跨卷 backup 会 1175 失败、`std::fs::rename` 会覆盖目标，因此 S4-03 必须采用同卷 staging/backup + `ReplaceFileW` + `MoveFileExW` 发布 + journal/DB 幂等恢复，并在真实 lofty/SQLite/真实文件上补完整验证。1176/1177 仍需在真实条件出现时记录验证。
