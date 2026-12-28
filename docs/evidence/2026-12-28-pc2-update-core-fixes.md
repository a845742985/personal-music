# pm_update QA 修订证据（task-14）

| 项 | 值 |
| --- | --- |
| 日期 | 2026-12-28（Asia/Shanghai） |
| 共享任务 | task-14「pm_update QA 修订：限流下手动检查、dispose/时钟/持久化边界与文档」 |
| 执行角色 | `pc2-update-core`（DSH 子代理，parent=lead） |
| QA 依据 | `docs/evidence/2026-12-28-p3-prep-qa.md` §3.1（对象 1：0 P0 / 0 P1 / 3 P2 / 10 P3） |
| 基线 | QA 报告记录 `main` @ `1d5814195fe15b9e6f1b0b91f3c31a9a0fb25033`；本任务基于当前工作区（其他任务的未提交改动未触碰） |
| 变更范围 | 仅 `packages/pm_update/**` 与本证据文件；未改 `apps/pc`、`packages/pm_update` 之外的包、`docs/release/legal/privacy.md`、`.github/workflows/ci.yml`；未提交 git；未碰真实曲库 |
| 原任务证据 | `docs/evidence/2026-12-28-pc2-update-core.md`（task-4 首版，保留作历史记录）；本文件与 `packages/pm_update/README.md` 记录修订后的最终行为，若有冲突以本文件/README 为准 |
| 结论 | QA 指定的 P2（U-01/U-02）与高价值 P3（U-04/U-05/U-06/U-10/U-11 中本任务列出的部分）均已修订并有回归测试；format/analyze/test 全绿，测试 **110 → 126**。UI 接入仍未进行，PC2/App1 整体验收未完成 |

## 1. 逐项处理结果

| QA 编号 | 级别 | 问题 | 本次处理 | 回归测试/证据 |
| --- | --- | --- | --- | --- |
| U-02 | P2 | 限流暂停期间 `checkNow()` 也被跳过，超出 PRD“暂停自动检查”的原文 | **改为只暂停自动检查**：移除 `checkNow()` 的 rate-limit 跳过分支与 `CheckSkipReason.rateLimited`；手动只受 30 秒冷却/单请求/dispose 约束。403/429（无论自动还是手动触发）仍按响应头设置/刷新 `rateLimitedUntil` 与 `rateLimited` 状态；手动成功会按新结果清除旧暂停；`lastAutoCheckFailed` 仍只由自动检查改变。README 手动检查/限流/状态表/决策和快速接入注释同步更新 | `retry_rate_limit_test.dart`：“403 pauses automatic checks; manual checks only respect their own cooldown”“a manual 403 during an active pause refreshes rateLimitedUntil and status”“automatic 403 records …”；`persistence_test.dart`：“rate-limit pause and until survive a restart”（重启后自动仍暂停、手动冷却后可请求） |
| U-01 | P2 | README 宿主 transport 示例默认跟随 HTTP 重定向，与固定 API URL 契约冲突 | README 参考实现加入 `request.followRedirects = false`；新增“宿主 transport 的硬性要求”小节：只允许 `UpdatePolicy.apiUrl`（精确 HTTPS 主机/路径）、关闭重定向（或校验最终 URI 若客户端不能关闭）、不放行 TLS、无凭据/Cookie、返回全部响应头/body；`interfaces.dart` 的 `UpdateTransport` 文档同步。核心仍只把非 200（含 3xx）判 `failed/unexpectedHttpStatus`，不跟随 `Location`。`privacy.md` 中“暂停自动检查”的原文与修订后行为一致（未改该文件） | README（transport 示例/硬性要求/限制）；`interfaces.dart` 文档；`retry_rate_limit_test.dart` 的 3xx 不重试矩阵（301 等）保持通过 |
| U-04 | P3 | 时钟回拨/延迟器提前完成会让启动自动检查静默丢失；delayer 异常被吞 | **定义并实现回拨策略**：`scheduleStartupAutoCheck` 的定时器正常完成即把 15 秒启动门禁记为粘性已满足（墙钟到 15 秒也记为满足）；启动等待在回拨/未来 createdAt 情况下上限 15 秒；未来的持久化 `lastAutoCheckAt` 视为 24h 间隔已过；未来的手动请求时间视为冷却已过；`rateLimitedUntil` 仍按绝对时间尊重（但手动不受限）。delayer 同步抛错或 `done` 异常/取消异常 → `scheduleStartupAutoCheck` 返回 `null`（本次自动检查失败关闭，手动仍可用）。README 新增“时钟回拨”小节与限制 | `scheduling_test.dart`：“a clock rollback during the startup wait does not lose the scheduled check”“a future-dated persisted lastAutoCheckAt is treated as elapsed after rollback”“a clock rollback does not extend the manual cooldown forever”“a failing injected delayer skips the auto check but leaves manual checks usable” |
| U-05 | P3 | `dispose()` 不取消 15 秒启动等待；在途请求完成后仍写状态/prefs | `UpdateDelayer.delay` 改为返回可取消的 `UpdateDelay { done, cancel }`；`SystemUpdateDelayer` 改用 `Timer`（取消即释放定时器）。`dispose()` 幂等：清监听器、取消在途启动定时（Future 以 `null` 完成）、清可见 `checking`、禁止后续请求/消费。**在途检查的完成/异常/后续重试在检测到 dispose 后不写 state、不通知、不保存 prefs、不写 `lastNotifiedVersion`**；`checkNow` Future 仍以 dispose 时状态快照完成（`requestSent` 反映是否发过请求；未发出则 `skippedReason: disposed`）；`maybeAutoCheck` 返回 `disposed` 并附带被丢弃的 `check`。自动请求开始时已写入的 `lastAutoCheckAt`/每进程一次标记不回滚（README 明确）。已在途 HTTP 不被核心中止（如实记录限制） | `scheduling_test.dart`：“dispose cancels the pending startup timer and sends nothing”“dispose during an in-flight check discards completion, state, prefs and notifications”“dispose during an automatic check reports disposed and discards the result”“SystemUpdateDelayer cancel completes the wait without waiting”；原 dispose 测试更新 |
| U-06 | P3 | `_executeCheck` 无 try/finally，意外异常/clock 抛错可能让 `checking` 永久为 true 并把异常抛给宿主 | 新增 `UpdateReason.internalError`；`_executeCheck` 外层 catch 把非 transport 意外异常结算为 `failed/internalError`；`_settleCheck` 内对完成时间取时钟再加 try/catch（取不到则保留原 `lastCheckedAt`），并保证 `checking=false`、清 `_inFlight`、完成 Future、持久化；`_recoverUnexpected` 作为 onError 兜底。transport 同步抛错/错误 Future/任意 `Exception`/`Error` 已在 `_fetchOnce` 捕获并可重试一次；transport 抛出的 `TimeoutException` 与核心 `.timeout` 到期都走 timeout 并允许一次重试。测试用 25ms 注入 `requestTimeout` 真实触发核心超时 | `scheduling_test.dart`：“a throwing completion clock still clears checking and completes the check”“an unexpected exception while processing a check settles as failed/internalError”“a throwing listener does not break checks or other listeners”；`retry_rate_limit_test.dart`：“the core timeout cuts off a hanging transport and retries once” |
| U-10 | P3 | 测试盲点：真实 8s `.timeout` 未触发、408 未入矩阵、dispose 中途/监听器/delayer/回拨/持久化版本测试缺失 | 增加可选 `UpdateController(requestTimeout:)`（默认仍 8 秒；仅测试建议注入短值）并在 25ms 下用永不完成的 transport 真实验证两轮超时、失败关闭、迟到 Future 不改状态；408 加入非重试矩阵；补 dispose-in-flight（手动/自动）、dispose 定时取消、监听器抛错、delayer 抛错、时钟回拨三项、完成时钟抛错、internalError、持久化损坏/版本关系、`SystemUpdateDelayer` 取消等；非正 `requestTimeout` 抛 `ArgumentError` | 见 §2 测试分布；全部通过（126） |
| U-11 | P3 | `loadPersisted` 只比较 `localVersionKey`，损坏/旧 `updateAvailable` 版本低于/等于当前仍可提醒（QA 探针：0.9.0 对 1.0.0 返回 notice） | 加载时对 release 类缓存结果按当前本地版本复核：`updateAvailable` 需 `release.version > local` 且有合法 `assetName`；`noAsset` 需 `release.version > local` 且无 assetName；`currentNewer` 需 `release.version < local`；`upToDate` 需相等；本地版本非法也算不一致。不一致重置 `lastResult=notChecked/reason=none/release=null`，不产生降级/陈旧提醒；保留 `disclosureSeen/autoCheckEnabled/lastCheckedAt/lastAutoCheckAt/lastAutoCheckFailed/rateLimitedUntil/lastNotifiedVersion`。每版本一次语义：有效 `updateAvailable` 加载后若 `lastNotifiedVersion == 版本` 仍不提醒；未通知过最多一次；旧标记不压制新版本。非 release 结果（failed/noRelease/rateLimited）不因无 release 被重置 | `persistence_test.dart`：“a corrupted persisted updateAvailable with a release not newer than local never notifies”（QA 探针 0.9.0/1.0.0）、“a valid persisted updateAvailable keeps the once-per-version notice semantics”“persisted cached results must agree with the local version comparison”、原损坏数据/round-trip 测试回归 |

## 2. 代码/API 变更摘要

- **行为变更**：`checkNow()` 不再因限流暂停跳过；`CheckSkipReason` 移除 `rateLimited`（剩 `disposed`、`cooldown`）；`rateLimited` 仅暂停 `maybeAutoCheck`（`AutoCheckOutcome.rateLimited` 保留）。
- **破坏性 API 变更（尚无 app 依赖，QA 已确认 apps 未依赖本包）**：`UpdateDelayer.delay(Duration)` 现在返回 `UpdateDelay`（`Future<void> done` + `void cancel()`）；`SystemUpdateDelayer` 使用 `Timer`。自定义 delayer 需按新接口实现。
- **新增**：`UpdateReason.internalError`；`UpdateController`/`UpdateController.open` 的可选 `requestTimeout`（默认 `UpdatePolicy.requestTimeout` 8 秒，`<=0` 抛 `ArgumentError`）；`UpdateController.requestTimeout` getter；`UpdateDelay` 接口；`SystemUpdateDelayer` 取消能力。
- **dispose 语义**：取消启动定时、清可见 `checking`；在途完成不再写状态/prefs/通知；`maybeAutoCheck` 在途被 dispose 返回 `AutoCheckOutcome.disposed` 且带 `check`；`checkNow` Future 仍完成并带 dispose 时快照。
- **时钟回拨策略**：见 §1 U-04 与 README“时钟回拨”小节（启动门禁粘性、未来 `lastAutoCheckAt`/手动时间视为已过、限流暂停仍按绝对时间）。
- **持久化**：schema 仍为 `1`（未新增字段）；读取时增加与当前本地版本的 release 关系一致性校验（见 U-11）；写入字段不变。
- **文档**：README 更新了快速接入注释、transport 示例与硬性要求（关闭重定向/固定 URL/TLS/凭据/超时）、`UpdateDelayer` 新接口、`UpdateReason`/`CheckSkipReason`、状态表、HTTP 映射、revision/决策、时钟回拨/dispose/异常不变量小节、持久化一致性、限制与修订记录；新增“修订记录（2026-12-28 QA 修订）”明确未做项。`interfaces.dart` 更新 transport/delayer 文档。

## 3. 验证命令与结果（task-14 最终一次运行）

环境：Windows；工作目录 `E:\AI内容\GitHub项目\personal-music`；Dart SDK 3.14.4（stable，windows_x64）；按约定 `powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; ..."`。未安装系统 Python；未访问真实 GitHub 网络。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location packages\pm_update; dart format --set-exit-if-changed ."
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location packages\pm_update; dart analyze"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location packages\pm_update; dart test --reporter compact"
```

| 命令 | 实际结果 | 退出码 |
| --- | --- | ---: |
| `dart format --set-exit-if-changed .` | `Formatted 16 files (0 changed) in 0.08 seconds.` | 0 |
| `dart analyze` | `Analyzing pm_update... No issues found!` | 0 |
| `dart test --reporter compact` | `00:00 +126: All tests passed!` | 0 |

### 测试分布（逐文件运行，合计 126；首版 110，+16）

| 测试文件 | 首版 | 修订后 | 修订新增/调整要点 |
| --- | ---: | ---: | --- |
| `test/semver_test.dart` | 16 | 16 | 未改 |
| `test/release_asset_test.dart` | 8 | 8 | 未改 |
| `test/release_mapping_test.dart` | 26 | 26 | 未改 |
| `test/retry_rate_limit_test.dart` | 17 | 20 | 真实核心超时（挂起 transport+25ms）、非正 timeout 拒绝、408 入非重试矩阵、限流只暂停自动检查（手动冷却/再次 403 刷新） |
| `test/scheduling_test.dart` | 23 | 33 | dispose 取消启动定时与在途丢弃（手动/自动）、监听器抛错、delayer 抛错、时钟回拨 3 项、完成时钟抛错、internalError、`SystemUpdateDelayer` 取消 |
| `test/notice_dev_test.dart` | 10 | 10 | 未改 |
| `test/persistence_test.dart` | 10 | 13 | 损坏/旧 updateAvailable 不提醒、有效 updateAvailable 每版本一次、缓存结果与本地版本一致性矩阵；限流重启测试改为自动暂停+手动可用 |
| **合计** | **110** | **126** | **+16** |

测试命令输出（逐文件摘要）：semver +16、release_asset +8、release_mapping +26、retry_rate_limit +20、scheduling +33、notice_dev +10、persistence +13，合计 +126 全部 `All tests passed!`。

### 针对 QA 探针的回归证据（测试名）

- 时钟回拨（QA 探针）：`scheduling_test.dart` / “a clock rollback during the startup wait does not lose the scheduled check” → 回拨 1 小时后 `delayer.completeNext()`，结果 `AutoCheckOutcome.checked`、transport 调用 1 次、状态 `updateAvailable`；不再出现 `tooEarly` 丢失。
- 损坏持久化（QA 探针）：`persistence_test.dart` / “a corrupted persisted updateAvailable with a release not newer than local never notifies” → `localVersionKey=1.0.0`、`lastResult=updateAvailable`、`release.version=0.9.0` 且带合法 Windows assetName，加载后 `state.lastResult == notChecked`、`release == null`、`consumeNotice() == null`、`lastNotifiedVersion == null`，偏好仍保留。
- 限流下手动检查：`retry_rate_limit_test.dart` / “403 pauses automatic checks; manual checks only respect their own cooldown” → 手动的冷却仍生效（skipped cooldown），30 秒后即使 `rateLimitedActive == true` 也会发起请求并清除暂停；自动仍由 `maybeAutoCheck → rateLimited` 暂停（`scheduling_test` / “an active rate-limit pause suspends automatic checks, then resumes”）。
- 真实超时：`retry_rate_limit_test.dart` / “the core timeout cuts off a hanging transport and retries once” → 25ms 注入，两次尝试均超时、`failed/timeout`、`checking == false`、迟到 Future 完成不改状态。

## 4. 未改/遗留（如实记录）

- **U-03** 发布流水线（tag 构建、资产命名断言、版本注入、SHA256SUMS、draft/覆盖安装演练）未在本任务实现；`.github/workflows/ci.yml` 未改。README 资产契约仍是不带 `v` 的 `personal-music-<M.A.P>-windows-x64-setup.exe` / `-android-universal.apk`，S5-03 必须对齐；QA 仍可据此继续跟踪。
- **U-07** 未新增 `lastAutoCheckFinishedAt`；`lastCheckedAt` 仍是任意检查完成时间，手动成功不清 `lastAutoCheckFailed`（文档明确）。
- **U-08** 手动 30 秒冷却仍仅内存，不跨重启；未改 schema。
- **U-09** 提醒仍绑定当前 `updateAvailable` 结果；`checking` 期间旧结果的 `noticePending` 仍可能为 true；消费前被失败/无资产/限流覆盖会丢失待提醒（README 建议检查完成立即消费）。
- **U-12** SemVer 主/次/修订仍为 64 位 `int` 范围，未改 BigInt；README 注明。
- **U-13** 未把 `pm_update` 加入 CI。
- 仍不含 HTTP 实现、UI/文案、prefs 实现、版本注入、SHA256SUMS 校验、应用内下载/安装；**未做真实 GitHub 网络验证**（全部注入假 transport），真实 403/429 头/代理/真实 latest 的 S5-04 演练仍待发布角色。
- `docs/release/legal/privacy.md` 中“限流暂停自动检查”的原文现在与实现一致（本任务未改法律文本）；README 已明确手动不受暂停限制，UI/隐私文案接入时如需强调手动可用可在 S5 文案评审中同步（由 lead/合规角色决定）。
- **对 UI 接入（task-13）的提醒**：若宿主传自定义 delayer，需要实现新的 `UpdateDelay` 返回类型（默认 `SystemUpdateDelayer` 无需改动）；transport 必须关闭重定向且只请求固定 HTTPS API；限流时手动按钮在 30 秒冷却后仍可点，403/429 刷新暂停状态；dispose（页面/进程销毁）会取消 15 秒定时并丢弃在途结果；`requestTimeout` 保持默认 8 秒；检查完成立即 `consumeNotice()` 并按 `state.noticePending` 之前先看 `checking` 避免旧提醒误用。

## 5. 范围与约束核对

- 只修改：`packages/pm_update/**`（`lib/src/interfaces.dart`、`lib/src/models.dart`、`lib/src/update_controller.dart`、`README.md`、`test/**` 等）与本证据文件 `docs/evidence/2026-12-28-pc2-update-core-fixes.md`。
- 未修改：`apps/pc/**`、`services/pc_core/**`、其他 `packages/**`、`docs/release/**`、`.github/**`、原证据 `docs/evidence/2026-12-28-pc2-update-core.md`。
- 未提交 git；未触碰真实曲库；未安装系统 Python/新依赖；未进行真实 GitHub 网络请求。
- 工作区中其他任务的未提交改动与本任务无关（`git status` 仅显示本任务范围与既有其他角色改动）。

## 6. 复现

```powershell
cd E:\AI内容\GitHub项目\personal-music
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location packages\pm_update; dart format --set-exit-if-changed .; dart analyze; dart test --reporter compact"
```

期望：`Formatted 16 files (0 changed)`、`No issues found!`、`+126: All tests passed!`（退出码 0）。
