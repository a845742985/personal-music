# PC 输出设备（PC1 / S1-04）验证与关闭记录

- 日期/时区：2026-12-25（Asia/Shanghai），本轮约 16:45–17:40（含 QA 复核、真实默认切换与重跑）。
- 任务：PC-first P1 / S1-04 — PC1 输出设备：默认跟随/显式选择、活动端点枚举与同名区分、掉线暂停并保留不可用行、同 ID 回插仅恢复绑定、启动不可用不建流、失败回滚、设置页读写同一输出设置。
- 起点：`a79f80e`（S1-03，tag `pc-s1-03-2026-12-25`）。本轮提交与 tag 见仓库 git log（tag `pc-s1-04-2026-12-25`；证据随该提交）。
- 判定：**S1-04 功能通过（带范围限制）**；S1/P1 未完成，下一步 S1-05（歌单/并发与 412/队列存歌单）。真实物理掉线/回插与真实同名多端点尚未验证（见 §7），不能把自动化通过当作 PC1 全量真机验收。
- 分工：lead（输出模型/偏好/Controller 状态机/设置页/测试/真实验证/证据）；`rust-output-dev`（task-16，Rust COM 输出端点/监听 + FRB + CLI + 生成物）；`qa-s104`（task-17，独立只读复核）。

## 1. 本轮交付

| 范围 | 结果 |
| --- | --- |
| Rust 声音输出端点（`native/rust_core/src/endpoints.rs`） | COM `IMMDeviceEnumerator` 实时枚举 `eRender` 活动端点（`DEVICE_STATE_ACTIVE`）与 `GetDefaultAudioEndpoint(eRender,eConsole)`；`id` 归一化为 `wasapi:<raw endpoint id>`（与 cpal `DeviceId` 一致，可作为 `audio_play` 选择器）；`name`=`DEVPKEY_Device_FriendlyName`（缺失回退 `DeviceDesc`）；`adapter`=`PKEY_DeviceInterface_FriendlyName`；`container`=`PKEY_Device_ContainerId`（`VT_BLOB`/`VT_CLSID` 格式化为 `{guid}`）；缺失字段空串。监听线程（MTA）注册 `IMMNotificationClient`，`OnDefaultDeviceChanged` 仅 `eRender`+`eConsole`，add/remove/state 变化都递增原子 revision；回调只做 `fetch_add`，无锁/无分配/不阻塞。枚举/监听失败写入 `error` 不 panic；无设备时为空快照；`default_id` 只接受本次枚举到的端点；COM 资源 `CoTaskMemFree`/`PropVariantClear`/`CoUninitialize` RAII 释放。非 Windows 为空快照+错误文本 stub。**Rust 61 tests**（+11：endpoints 9 + CLI 2）。 |
| CLI | 新增 `pm-audio outputs`（单行 JSON：endpoints/default_id/revision/listener_active/error；error 非空退出码 1）与 `pm-audio output-watch [--seconds N]`（默认 10s，100ms 轮询，变化时输出 JSON；start/summary）；`devices` 行为不变。 |
| FRB/绑定 | `apps/pc/rust/src/api/audio.rs` 新增 `AudioOutputEndpoint { id, name, adapter, container, is_default }`、`AudioOutputSnapshot { endpoints, default_id, revision, listener_active, error }`、`audioOutputSnapshot()`；FRB 2.13.0 重新生成 `apps/pc/rust/src/frb_generated.rs`、`apps/pc/lib/src/rust/**`；Dart 生成类型为 `revision: BigInt`、camelCase 字段。原有 `audio_play`/`audio_set_gain` 等签名不变，`audio_play` 已有 `device` 可选选择器被 Controller 使用。 |
| Dart 输出模型（`apps/pc/lib/playback/output_device.dart`） | `OutputMode`（follow/explicit）、`OutputSelection`（`follow()` 不保存设备 ID；`explicit(deviceId,name,container)` 保存 ID+名称+容器；相等/hash）、`OutputEndpoint`/`OutputSnapshot`（端点、default、revision、listenerActive、error；`defaultEndpoint`/`endpointById`）、`OutputMonitor` + `FrbOutputMonitor`（调 `rust_audio.audioOutputSnapshot()`）、`outputEndpointBaseLabel`（`name · adapter`）、`buildOutputOptionLabels`（同名时追加 container；仍冲突时追加 id，保证标签唯一）。 |
| 输出偏好持久化（`library_prefs.dart`） | 同一 `library_view.json` 新增 `output`：`{"mode":"follow"}` 或 `{"mode":"explicit","id":"...","name":"...","container":"..."}`；读取缺失/损坏/不合法回退 follow；保存采用合并写入（保留 `sortField`/`sortDirection` 与未知 key）；`load()`/`save(sort)` 与输出互不覆盖；显式选择保存 ID+名称+容器，follow 不保存 ID。 |
| 播放编排（`playback_controller.dart`） | 输出特性仅当注入 `outputMonitor`+`outputPrefs`（生产 `main.dart` 注入 `FrbOutputMonitor`；旧测试不传保持 S1-03 行为）；启动加载输出选择与首次快照，不启动引擎；每 250ms 轮询快照。状态机：follow 默认变化且正在播放→当前流按新默认重建并保留进度；无默认→暂停、保留进度/follow 与提示“未检测到输出设备”，默认恢复不自动播放；显式选择→保存 ID+名称+容器，默认变化不影响；显式掉线/禁用→立即暂停、保留进度/选择、不投默认或扬声器，播放中原提示一次“所选输出设备已断开，播放已暂停。”；同 ID 回插→恢复可用与绑定但仍 paused，不自动播放；同名不同 ID 不绑定；启动显式不可用→不建默认流、不自动播放，按播放被阻止；用户改回 follow/重选活动端点→清除不可用但仍不自动开始；正在播放选另一设备→显示 `正在切换到 <name>…`（busy、禁用重复提交）、stop→play(device)→seek 原位置，成功保持播放状态/进度；失败→回滚到旧设备/旧选择并尝试恢复原播放与进度，内联 `无法切换到 <name>，已保持 <原设备>。`（若回滚也失败则保持暂停并保留选择）。暂停态更换目标时丢弃旧 paused 会话（保留位置），下次 Play 在新目标上重建；播放中每 1s 的进度保存及其他命令持久化沿用 S1-03；输出切换期间暂停 200ms 进度 poll，避免把切换中的 0 位置写回。 |
| 设置 UI（`apps/pc/lib/settings_page.dart`、`home_shell.dart`） | 侧栏新增“设置”（`nav-settings`，位于所有歌曲之后）；设置页“播放与音效”下“输出设备”卡片：说明 `WASAPI 共享模式 · 仅影响这台电脑的播放`、当前值、不可用 warning、inline error（role=alert）、切换 busy 文本并由禁用按钮防重复提交。弹窗：不可用首项 `当前选择（不可用）：<name>`（选中、禁用）；`跟随系统默认（当前：<默认名>）`或`跟随系统默认（未检测到输出设备）`；活动端点 `name · adapter`（系统默认追加`（系统默认）`）；同名时按 helper 追加 container/id；当前选择 `Semantics(selected)`+`inMutuallyExclusiveGroup`；选项可 Tab/Enter，Esc 关闭并回焦输出设备按钮；关闭/选择/失败后回焦。不可用/无默认 warning 文本同 PRD；错误文本与 busy 文案位于设置页内联。 |
| 测试 | 纯单测 4 项新增（标签/端点解析/偏好合并与损坏回退/并发保存与空名称，共 5 含既有格式测试）；Windows 集成新增 `output_device_test.dart`（10 项，假输出监控+假后端+真实 SQLite/静音 WAV；第 9/10 项为 QA P1/P2 回归）、`output_real_audio_test.dart`（1 项，真实 COM 枚举+真实引擎显式切换/回 follow）、`output_real_default_switch_test.dart`（1 项，opt-in，真实 Windows 默认切换与 COM 监听 revision）；`s1_03_support.dart` 的 `FakeAudioBackend` 适配 `play(path,{device})` 并记录设备。 |

## 2. 对照 PC1 / S1-04 验收（逐项）

| 需求 | 本机结果 | 证据 |
| --- | --- | --- |
| 默认 `follow`，不保存设备 ID | 默认/缺少/损坏偏好回退 follow；写入为 `{"mode":"follow"}`；单测检查 JSON 无 id | 单测 §3；`output_device_test` 测试 1；设置弹窗 |
| 系统默认变化且正在播放：自动切换、保留播放/进度 | 假输出监控 A→B 自动重建（位置 1200ms 保留）；真实 Windows 默认 `USBAudio2.0`→`HECATE GM500`，COM revision 1 且真实引擎 deviceName 切换/仍在播放/进度保留；恢复默认后 revision 2 并切回 | `output_device_test` 测试 2；真实默认切换测试（opt-in） |
| 系统默认无设备：暂停、保留 follow/进度，显示“未检测到输出设备”，恢复后不自动播放 | 假输出测试：无默认时引擎 idle、位置保留、显示/提示；默认恢复仍 idle，按播放才在新默认续播 | `output_device_test` 测试 6 |
| 显式选择：保存 ID+名称+容器；默认变化不影响 | 暂停态选择 B→偏好保存三字段；播放中选 B→流迁移、busy/禁用、进度保留；默认变 C 不触发重播、选择仍 B | 测试 1/3；单测 |
| 显式掉线/禁用/拔出：立即暂停、保留进度/选择、不改投默认/扬声器，提示一次同句 | 假输出移除 B（默认 A 仍活跃）→引擎 idle、不播放 A、位置 0:01 保留、设置显示不可用首项与 warning；无默认流回退 | `output_device_test` 测试 4 |
| 同一 ID 回插：恢复可用/绑定但仍 paused，等用户播放 | 同 ID 恢复后 warning 清除、仍 idle；按播放才在 B 上从保存进度续播 | 测试 4 |
| 同名不同 ID 不自动绑定 | 用同名称/同 adapter/同 container、不同 ID 的端点 B2 插入：选择仍不可用、引擎仍 idle | 测试 4 |
| 启动不可用：不建默认流、不自动播放 | 预写 explicit B、快照无 B、预置暂停队列：启动无引擎调用；按播放不启动不 fallback；改 follow 后才可按播放 | 测试 5 |
| 切换 busy：`正在切换到 <name>…`，禁止重复提交 | 慢 play（500ms）下显示 busy 文本、输出按钮 disabled；完成后恢复可用；真实显式切换也观测到设备迁移 | 测试 3；真实显式测试 |
| 成功切换不改播放/暂停与进度 | 假输出播放中选 B 位置≥1200ms、仍 playing；真实显式切换位置 1132→1472ms、playing；真实回 follow 仍 playing | 测试 3；真实输出测试 |
| 失败保持原设备、inline `无法切换到 <name>，已保持 <原设备>。`，role=alert | 假后端下一次 play 失败：回滚旧设备 A、仍播放、选择/follow 不变、错误文本精确、进度保留、按钮恢复；`SemanticsRole.alert`（无 liveRegion，二者不能同时用） | 测试 7；`settings_page.dart` |
| 改回 follow/重选活动端点清除不可用但不自动播放 | 启动不可用→选 follow→warning 消失、引擎仍空闲；按播放才启动 A | 测试 5 |
| 活动端点枚举/默认/属性与 cpal 对齐 | 本机 COM 6 个活动端点，6/6 ID 与 cpal `devices` 一致；默认一致；adapter/container 全部非空（见 §4） | Rust CLI 实测、真实输出测试 |
| 同名端点按 ID+名称+容器区分 | 模型保存/匹配按 ID，标签同名时追加 container（再冲突追加 id）；单测用两个同名不同 container 验证标签不同 | 单测；真实机无同名端点（见 §7） |
| 设置页读写同一输出设置 | 设置页读 controller 的持久化选择；选择/切换后写同一预取文件；重建 HomeShell 后显式 B 仍选中、不自动播放，按播放才用 B | 测试 8；真实测试的 prefs 断言 |
| 与 EQ 共享输出状态；EQ 不读写 output | **未验证**：EQ 页属 S2-02，尚未实现；当前唯一消费者为设置页；预取结构已为后续共享预留 | §7 |
| 至少内置+1 个可插拔端点（USB/HDMI）掉线/回插 | **真实物理掉线/回插未验证**；本机有 USB 音频（USBAudio2.0、HECATE GM500）与 HDMI（MG27Q、ARZOPA）活动端点，真实显式切换到 USB 与真实默认变化已验证；掉线/回插的应用逻辑由假输出测试覆盖 | §7 |

## 3. 自动化测试结果（2026-12-25，本机）

环境：Windows 11，PowerShell 5.1；`. .\scripts\env.ps1`；Flutter 3.50.4 / Dart 3.14.4；Rust 1.101.0 MSVC；FRB 2.13.0；从 subst `P:\apps\pc` 运行。

| 项目 | 命令（工作目录） | 结果 |
| --- | --- | --- |
| Rust | `cargo fmt --check`；`cargo test --offline`；`cargo clippy --offline --all-targets -- -D warnings`（`native/rust_core`）；`cargo check --offline`（`apps/pc/rust`） | fmt exit 0；**61 passed**；clippy exit 0；check exit 0 |
| pm_domain / pc_core 回归 | `dart format --output=none --set-exit-if-changed .`；`dart analyze`；`dart test`（各包） | pm_domain **111 passed**，pc_core **168 passed**；format/analyze 均 0 |
| Flutter 静态/单元 | `flutter analyze --no-pub`；`flutter test --no-pub`（`apps/pc`） | analyze 0 issue；unit **5 passed**（`format_test` 1 + `output_device_test` 4，含并发保存/空名称回归） |
| Windows 集成（全部） | `flutter test integration_test -d windows --no-pub`；`PM_BIG_LIBRARY_ROOT`/`PM_PC_DATA_DIR` 本机值，`PM_PLAYBACK_SOAK_SECONDS=0` | **33 passed + 2 skipped**（skipped = opt-in 30 分钟 soak、opt-in 真实默认切换）；最终完整集成通过（见 §6） |
| 真实默认切换（opt-in） | `$env:PM_OUTPUT_REAL_DEFAULT_SWITCH='1'; flutter test integration_test\output_real_default_switch_test.dart -d windows --no-pub` | **1 passed**；COM revision 0→1→2；引擎在默认 `USBAudio2.0`→目标→默认之间切换；最终 default/playing 已恢复 |
| Windows 构建 | `powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pc-build.ps1`（经 `. .\scripts\env.ps1`） | **exit 0**；15.6 s；最终产物/哈希见 §6 |

### 3.1 新增/关键测试说明

- `integration_test/output_device_test.dart`（假 `OutputMonitor` + 假 `AudioBackend` + 真实 SQLite/静音 WAV；10 项）：
  1. 设置页显示说明/跟随默认标签/活动端点及默认后缀；弹窗 follow/selected；选 B（暂停态）→输出值 B、偏好保存 id/name/container、无引擎调用；焦点回按钮；Esc 关闭回焦；默认变 C 不影响显式选择，follow 选项动态变 C；改回 follow 保存无设备 ID；全程 backend.calls 为空。
  2. follow 默认 A→B 播放中切换：`playDevices=[A,B]`、位置 ≥1200ms、仍 playing/同曲；暂停后默认变 C：旧 paused 会话被停止（idle）、仍暂停、进度保留、无自动播放；按播放才在新默认 C 继续。
  3. 播放中从 follow 切显式 B（500ms 慢 play）：busy 文案与按钮 disabled；完成后 playing、位置≥1200、偏好显式、无 fallback；默认变 C 后无新 play、仍 playing。
  4. 预置 explicit B 播放中移除 B（默认 A 仍活动）：立即 idle/暂停、位置 0:01 保留、不播 A、同句提示；按播放被阻止；设置显示 `当前选择（不可用）：B` 与 warning；弹窗首项不可用、无 B 活动选项；插入同名不同 ID 的 B2 后仍不可用且不自动绑定；原 ID B 恢复后 warning 消失仍暂停，按播放才在 B 从保存进度续播。
  5. 预置 explicit B 但启动快照无 B（预置队列暂停态）：启动无引擎调用；按播放被阻止；设置显示不可用；改 follow 后清除不可用、无自动播放/无引擎调用；按播放才在默认 A 上启动。
  6. follow 播放中默认消失：暂停、位置保留、提示“未检测到输出设备”；按播放被阻止；默认 B 恢复后仍 paused、不自动播放；按播放才在 B 从保存进度继续。
  7. 播放中显式切换失败（下一次 play 延迟 400ms 并抛错）：busy 显示；失败后回滚到旧设备 A、仍 playing、`playDevices=[A,B,A]`、位置≥1200、选择/follow 偏好不变、inline 错误精确、输出按钮恢复。
  8. 暂停态选 explicit B 后销毁/重建 HomeShell：新实例无引擎调用、设置仍显示 B、无自动播放；返回所有歌曲点首曲才在 B 上播放。
  9. **QA P1 回归**：长轮询（1h）+ 手动刷新接口；播放 follow A 后系统默认变 B 但未 poll；选显式 C 且下一次 play 失败→回滚 A、选择仍 follow、错误“无法切换到 C，已保持 A。”；随后刷新得到 B 快照，即使上次快照已是 B，流仍从 A 自动切到 B（`playDevices=[A,C,A,B]`）、保持 playing、错误清除、follow 值显示 B。
  10. **QA P2 回归**：长轮询（1h）+ 手动刷新；播放 follow A 时单次快照无默认（枚举竞态）不暂停、仍在 A 播放；下一快照默认 B 时 follow 自动切 A→B、仍 playing 且显示 B。
- `integration_test/output_real_audio_test.dart`（1 项，真实 COM + 真实引擎）：枚举 6 个活动端点（含 Steam、USB、HDMI）；默认 `USBAudio2.0`、`listener_active=true`、error 空；真实起播在默认；显式选 `HECATE GM500`（USB 音频）迁移真实流且保持 playing/进度（1132→1472ms）；切回 follow 迁移回默认并保持 playing；偏好 explicit→follow；结束后 stop/清理。
- `integration_test/output_real_default_switch_test.dart`（1 项，**opt-in**，`PM_OUTPUT_REAL_DEFAULT_SWITCH=1`）：真实 Windows 默认从 `USBAudio2.0` 改为 `HECATE GM500`（见 §7 的 helper），COM listener revision 0→1；follow 自动切换真实引擎到目标并保留进度（positionBefore=1232ms）；设置显示 follow 当前目标；恢复默认真实 `USBAudio2.0`，revision→2、引擎切回、最终 playing；`finally` 及外壳命令均尝试恢复默认。
- `test/output_device_test.dart`（4 项）：标签含 adapter、同名按 container 区分、仍冲突时 id；快照 default/endpointById；`LibraryPrefsStore` 排序与输出合并保留、follow 不存 id、损坏 explicit 回退 follow；并发保存排序+输出不丢键、空名称显式选择读取后按 id 保持绑定。
- 回归：原 S1-03 22 项（queue/modes 9、真实引擎 2、soak 1 跳过等）、S1-02/S1-01/S0 全在 33 passed 中通过；`all_songs_*`、`library_*`、旧 `LibraryPage` 未回归失败。
- **跳过项**：`playback_soak_test`（`PM_PLAYBACK_SOAK_SECONDS=0`，S1-03 已做过 30 分钟，不因 S1-04 重跑）；`output_real_default_switch_test`（默认跳过以免普通测试改变系统音频默认；本轮显式 opt-in 运行 1 次通过）。

## 4. 本机真实端点快照（CLI/真实测试一致）

`cargo run --offline --quiet --bin pm-audio -- outputs`（exit 0；`endpoints=6`、`listener_active=true`、`error=""`、`revision=0`）与真实输出测试打印的端点（顺序/字段一致）：

| 顺序 | name | adapter | container | is_default | id（`wasapi:` 后） |
| ---: | --- | --- | --- | --- | --- |
| 1 | 扬声器 (Steam Streaming Speakers) | Steam Streaming Speakers | `{00000000-0000-0000-ffff-ffffffffffff}` | false | `{0.0.0.00000000}.{145adcf4-01f9-44be-b412-4a9b6be0de72}` |
| 2 | MG27Q (NVIDIA High Definition Audio) | NVIDIA High Definition Audio | `{be055cd6-6e44-5805-a6a9-d7a25c0613c7}` | false | `{0.0.0.00000000}.{3d6d0a53-df59-4b24-aa95-45a711ae43f3}` |
| 3 | 扬声器 (Steam Streaming Microphone) | Steam Streaming Microphone | `{00000000-0000-0000-ffff-ffffffffffff}` | false | `{0.0.0.00000000}.{5c9b74ab-f87c-461b-80c1-16c61c225c6e}` |
| 4 | 扬声器 (USBAudio2.0) | USBAudio2.0 | `{bed92059-b3ba-5a3f-8c60-dd7d0685361e}` | **true** | `{0.0.0.00000000}.{9149c9d6-f26b-4785-868e-33b331303b2b}` |
| 5 | ARZOPA (NVIDIA High Definition Audio) | NVIDIA High Definition Audio | `{c56c2e1f-f0a7-57d2-94fc-5043b13528bc}` | false | `{0.0.0.00000000}.{9f81433f-06b1-4036-8742-19147d9eb02e}` |
| 6 | 扬声器 (HECATE GM500) | HECATE GM500 | `{ee2d93d7-c19a-5fb5-b0db-84f759be4a8e}` | false | `{0.0.0.00000000}.{c1a1d098-7e04-4d13-b74b-b8f5123273e3}` |

- 与 cpal `devices` 对比：6/6 ID 与顺序一致，默认 ID 一致（agent 实测；本机 CLI 实测）；container 与 Windows PnP 查询值一致（大小写差异）。
- `output-watch --seconds 1`：`changes=0`、`revision=0`、`listener_active=true`、`error=""`、exit 0（默认切换尚未发生时的起点）。
- 真实默认切换后及恢复后：`revision=1`/`2`；`default_id` 分别指向 HECATE GM500 / USBAudio2.0。
- 本机有 USB 与 HDMI 活动端点，但**没有通过物理拔插或禁用/启用端点**触发掉线/回插；见 §7。

## 5. 交互/性能/已知行为说明

- **活动端点选择**：弹窗仅列实时快照中活动的渲染端点；不可用选择若存在则置顶且不可点击；默认端点仅追加“（系统默认）”，不改成“默认选择”。跟随项始终存在，默认名称/无设备文案动态；列表过长时弹窗内部滚动（max height）。
- **状态机串行化**：输出轮询与用户选择/播放命令都经 Controller 命令链；轮询读快照带 mutation epoch 比对，用户选择前的旧快照不会覆盖新选择。输出切换期间 200ms 进度 poll 跳过（避免把切换中的 0 位置写回）；切换完成后按真实引擎快照更新。
- **重启**：输出选择通过 `library_view.json` 与播放队列/状态独立恢复；启动不自动创建引擎流；显式不可用恢复成 paused 且按播放被阻止，直到改选/回插。
- **暂停态更换输出**：丢弃旧 paused 引擎会话（保留位置）；下次 Play 在目标设备上 play+seek 到保存位置；不会自动开始播放。
- **切换失败**：显式切换回滚旧选择/旧流（旧引擎重建到原位置），错误内联且耗时可观察；真实设备失败注入未做（见 §7）。
- **检测时延**：COM 监听线程只递增 revision，Dart 侧每 250ms 读快照；默认变化/设备变化的应用层响应为轮询周期量级（另加停止/重启流时间）。真实默认切换测试未测时延阈值；PRD “立即/≤2s”的范围没有在本轮做严格计时。
- **设置页范围**：仅新增“播放与音效→输出设备”；其他 EQ 页/预设不在本轮（S2）。设置页沿用原 HomeShell 侧栏和底栏；音频探针仍独立（不读写该输出设置；打开探针会先暂停主播放器）。
- **语义**：error 用 `SemanticsRole.alert`（不能同时 liveRegion）；busy 用 `Semantics(liveRegion: true)` 包裹禁用按钮显示“正在切换到…”；选项用 selected + button + inMutuallyExclusiveGroup（Flutter 3.50 无 radio role）；无 aria-busy 属性映射；未做屏幕阅读器全量审计。

## 6. 日志、构建产物与哈希

- 日志目录：`D:\toolchains\cache\logs\`。
- 关键最终日志（均 `D:\toolchains\cache\logs\`）：
  - `s1-04-all-integration-final.log`（最终完整 Windows 集成 **33 passed + 2 skipped**，4m47s）
  - `s1-04-output-real-default-switch-final2.log`（opt-in 真实默认切换 1 passed；revision 0→1→2、positionBefore=1232ms、最终 default/playing）
  - `s1-04-unit-test-final.log`（flutter test 5 passed）
  - `s1-04-rust-final.log`（fmt --check 0、61 passed、clippy -D warnings 0、apps/pc/rust cargo check 0）
  - `s1-04-dart-regression.log`（pm_domain 111 / pc_core 168）
  - `s1-04-build-final.log`（最终构建 exit 0，15.6 s）
  - 开发期日志（不作为最终依据，供排查）：`s1-04-output-fake-test-2.log`、`s1-04-output-fake-test-final.log`、`s1-04-output-real-test-1.log`、`s1-04-output-real-default-switch-3.log`、`s1-04-all-integration-1.log` 等；最终结果均以上述最终日志为准。
- 构建产物（`apps/pc/build/windows/x64/runner/Debug/`，Debug；`scripts\pc-build.ps1` exit 0，15.6 s）：
  - `personal_music_pc.exe` 1,029,632 B，SHA-256 `4AA67839257E4265C1ECB1A234ABD4505C5757A6EDBA857B8AC9842DAF689DE6`
  - `pm_bridge.dll` 6,815,744 B，SHA-256 `818FE181377C97A20FEB1D95224E2E9F7866B5700FE970DD379B2E6DD47CE837`
  - `sqlite3.dll` 2,265,088 B，SHA-256 `A837D4F7F4F4431EB06267832BB90AAC56FA670543FA46CED13E5965B482B079`
- 最终日志文件与 SHA-256：

| 日志 | 字节 | SHA-256 |
| --- | ---: | --- |
| `s1-04-all-integration-final.log` | 26,220 | `3BE012C0E63AA89AC0ADADBFCA5EE5B26E0BBF40348A5F2B382586D93020C350` |
| `s1-04-output-real-default-switch-final2.log` | 1,452 | `749C9E2C94D7E2A72F09419975D11224BC859CED581101F23DD7AE336C1B79D2` |
| `s1-04-unit-test-final.log` | 1,322 | `C917FE5107F86996508F2C9A9D79BCFD415068075EFF687496064A19A3F7B75C` |
| `s1-04-rust-final.log` | 691 | `B0CFC2A5B5B64A5500A2C3DA61A09ED7074DC91202B78FEE4D3A1AD9EDEF2EA0` |
| `s1-04-dart-regression.log` | 66,348 | `2082D3871D6B30A07E1381CA6636A6AA03BAACB6EE42093DCB4D110C5A68E561` |
| `s1-04-build-final.log` | 1,418 | `3B8E843C134D07B7A7F6823E87FC37A863BE169A14FB68D10FE4965732CD2C8D` |
| `s1-04-app-analyze-final.log` | 198 | `56BE5A80C6CDFB4F76CFD3918B783626B6A9AD59D0349326F4F054FE0E89D464` |

- 最终代码状态：本轮提交与 tag 见仓库 `git log` / `git tag`（tag `pc-s1-04-2026-12-25`）；本证据随该提交入库。

## 7. 已知限制与未验证（必须与“通过”同时阅读）

- **真实物理掉线/回插未验证**：本机测试以中等完整性运行，未通过物理拔插或安全禁用端点触发真实设备移除/恢复；真实 USB/HDMI 端点存在但“至少内置+1 个可插拔端点的掉线/回插”验收条款记为**未验证**。掉线暂停/不 fallback/不可用行/同 ID 回插仅恢复绑定/同名不同 ID/启动不可用/失败回滚均由假 `OutputMonitor` 与假后端覆盖；真实 COM 默认变化/监听 revision、真实显式切换与回切已实测。
- **真实同名多端点**：本机 6 个活动端点无同名冲突；同名标签区分与按容器/id 消歧仅单测（合成端点）覆盖。真实设备无同名容器/ID 组合未验证。
- **失败回滚真实路径**：真实引擎的 `audioPlay` 失败注入未做（仅假后端）；因此真实设备的“打开目标失败→回滚旧流”未观测。真实选择器合法性由“选择活动端点”前置校验保证。
- **输出变化通知的实现方式**：COM `IMMNotificationClient` 回调只递增 revision，Dart Controller 仍以 250ms 轮询快照响应（不是 FRB 事件流推送）；监听回调单元测试与真实默认切换 revision 0→1→2 已验证，但真实热插拔回调投递路径（add/remove/state）未由真实端点触发。
- **真实默认切换 helper 的系统副作用**：`apps/pc/integration_test/support/set_default_output.ps1` 使用未公开的 `IPolicyConfig::SetDefaultEndpoint`（仅 eConsole）临时改 Windows 默认，测试 `finally` 与外层命令恢复；默认测试套件**跳过**该测试（`PM_OUTPUT_REAL_DEFAULT_SWITCH=1` 才运行）。手动运行会短暂改变系统默认音频输出；不要与音频播放/会议并发运行。helper 仅为测试工具，不是产品功能/不参与应用运行时。
- **EQ 共享**：S2-02 的 EQ 页尚未实现，“设置页与 EQ 专业模式共享输出设置/EQ 不改输出”无法在本轮验证；`library_view.json` 输出结构已与排序偏好共存、后续 EQ 可复用；本轮不宣称 EQ 行为。
- **设置页是唯一消费方**：音频探针页仍保留旧 cpal 设备下拉，不读取/写入 PC1 输出选择；探针与主播放器切换、输出设置在探针中的联动未测试。
- **启动真实不可用**：真实缺失端点下的启动不可用未做（未移除真实端点）；由预置偏好 + 假快照测试覆盖。
- **检测时延/性能**：未计时 250ms 轮询/COM 枚举开销、切换耗时上限；真实默认切换需数秒等待上下文而非实时性测试。无 CPU/内存基准。
- **语义/无障碍**：busy 不是 aria-busy；选项无 radio role；无全量读屏审计；错误使用 role=alert 但未做读屏播报验证；窄窗口布局沿用 S1-03 限制（测试 1400×900，默认 1280），设置页长名称未做最窄布局测试。
- **现有范围限制继续适用**：侧栏没有最近/收藏/歌单；保存/失败注入/3k 性能/真实用户曲库日常（S1-07）未做；无输出 EQ/独占/位完美/采样率锁定；音频输出均为 WASAPI 共享模式。
- **S1/P1 结论**：S1-04 通过（带上述范围限制）不等于 S1/P1 或 PC1 真实热插拔验收完成；S1-05..07 仍待做，原始 S0 Android/LAN 链路未通过。

## 8. 独立复核与最终结论

- `qa-s104`（task-17）对**修复前**工作树只读复核（遵守限制：未运行 integration/真实音频、未改变系统默认；运行了 `flutter analyze --no-pub` 0、`flutter test --no-pub` 4 passed）：**0 P0、1 P1、2 P2、若干 P3**。
  - **P1（跟随手动切换失败回滚竞态）**：默认已从 A 变为 B 但控制器尚未 poll（或切换期间默认变化）时，用户选择显式 C；`_readFreshOutputSnapshot()` 见 B，C 播放失败后回滚据旧快照回 A 并成功；代码随后把 `_outputSnapshot` 写成 B，但 `_outputSelection` 仍为 follow。修复前 `_applyOutputSnapshot` 只在 `oldDefault != newDefault` 时切换，下轮 oldDefault==newDefault（均 B）不再纠正，流永久留在 A 而设置显示跟随 B。**lead 已修**：follow 分支改为不看 oldDefault 变化，只要播放中 `_activeOutputSelector != newDefault` 即切（含手动切换回滚后的纠正），切换期间 busy 仍由 `_attemptOutputSwitch` 持有；新增 QA P1 回归（§3.1 测试 9，长轮询 + `refreshOutputSnapshotForTest`；断言回滚 A 后在默认 B 的下一快照自动切到 B、playing、错误清除，`playDevices=[A,C,A,B]`）。
  - **P2-1（COM 默认/枚举竞态误判无默认）**：`GetDefaultAudioEndpoint` 先于 `EnumAudioEndpoints(ACTIVE)`，若两次间默认端点被拔出，默认 id 不在活动列表中→快照 default 为空→follow 播放中立即暂停（之后默认出现也不自动续播）。**lead 已修**：Rust 先枚举活动端点再查默认（`endpoints.rs`）；Controller follow 播放中对无默认要求连续两次快照确认才暂停（计数在显式分支/选择输出时清零）；新增 QA P2 回归（测试 10：单次默认缺失不暂停，下一快照默认 B 时 A→B 自动切换、保持 playing）。
  - **P2-2（切换异常导致 busy 永久卡住）**：`_beginOutputSwitch` 后若 `_capturePositionForSwitch`/`backend.snapshot` 等抛错，`_endOutputSwitch` 不会执行，设置行永久禁用且 200ms 进度/auto-end poll 因 `_outputSwitching` 直接 return 而停摆。**lead 已修**：新增 `_attemptOutputSwitch`，`try/finally` 保证释放 busy；`selectOutputFollow`/`selectOutputDevice`/自动 follow 切换共用；`_restartEngineOnDevice` 增加 dispose guard（入口/await 后检查，避免 dispose 后重新 `backend.play`）。QA 复核确认。
  - **P3 已处理**：①成功 Play（含恢复）/自动切换成功后清 `_outputError`（避免错误残留）；②`LibraryPrefsStore` 读-改-写串行化（同实例），`save`/`saveOutputSelection` 不再并发丢键，临时文件唯一化（pid/counter/microseconds）；③空名称显式选择读取后按 id 显示并保持绑定（不再静默回退 follow），保存/选择也以 id 补名称；④设置页显示 `snapshot.error`（`output-device-snapshot-error`）；⑤busy 时弹窗选项禁用（防重复选择）；⑥保存/空名称/并发单测补 1 项（unit 5）。
  - **保留的 P3/限制**：Flutter 3.50 无真正 `aria-busy` 字段（仍用 liveRegion+禁用）；设置页从 dialog 关闭到 controller 进入 busy 之间有毫秒级读取窗口（未增加本地 pending）；`listenerActive=false` 未上屏（只显示 error）；真实设备失败注入未做；`LibraryPrefsStore` 串行化仅同一 store 实例（HomeShell 内同一实例；跨实例并发未串行化）；真实物理拔插/真实同名端点/真实启动不可用/真实 COM add/remove/state 回调仍未验证；`set_default_output.ps1` 强杀不恢复（外层命令兜底）。
  - **`qa-s104` 修复后快速只读复核**（未运行集成/真实音频）：**P1 与 P2 修复成立，无新 P0/P1**；`flutter analyze --no-pub` 0。提醒 `_outputNoDefaultPolls` 在 explicit/选择时未重置；lead 已补复位并新增测试 10；其余列作非阻塞限制。
- 最终由 lead 在最终代码上运行：Flutter analyze 0、unit 5、完整 Windows 集成 33 passed + 2 skipped、opt-in 真实默认切换 1 passed、Rust 61 passed/fmt/clippy/check、pm_domain 111/pc_core 168 回归、最终构建（§3/§6）。据此 lead 判定 **S1-04 功能通过（带范围限制）**；不宣称真实物理掉线/回插、真实同名端点或 EQ 共享通过，S1/P1 未完成。

## 9. 复现入口

- 代码/测试：`native/rust_core/src/endpoints.rs`、`apps/pc/rust/src/api/audio.rs`、`apps/pc/lib/playback/output_device.dart`、`playback_controller.dart`、`library_prefs.dart`、`apps/pc/lib/settings_page.dart`、`apps/pc/integration_test/output_*`、`apps/pc/test/output_device_test.dart`。
- 常用命令（`apps/pc` 经 env 后）：

```powershell
. .\scripts\env.ps1
Set-Location P:\apps\pc
flutter analyze --no-pub
flutter test --no-pub
flutter test integration_test -d windows --no-pub
# 可选：真实默认切换（会短暂改系统默认并恢复；默认跳过）
$env:PM_OUTPUT_REAL_DEFAULT_SWITCH='1'
flutter test integration_test\output_real_default_switch_test.dart -d windows --no-pub
```

- 构建：`scripts\pc-build.ps1`；环境/路径限制见 [apps/pc README](../../apps/pc/README.md)。
- 相关记录：待开发记录 §14、[PC 优先开发计划](../开发记录/PC优先开发计划.md)、[技术决策 §10](../开发记录/技术决策-S0.md)、[apps/pc README](../../apps/pc/README.md)、[native/rust_core README](../../native/rust_core/README.md)。
