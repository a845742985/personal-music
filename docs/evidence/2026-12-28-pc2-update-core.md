# PC2 共享更新检查核心（纯 Dart 包）验证证据

| 项 | 值 |
| --- | --- |
| 日期 | 2026-12-28（Asia/Shanghai） |
| 共享任务 | task-4「PC2 共享更新检查核心（纯 Dart 包 + 测试）」 |
| 执行角色 | `pc2-update-core`（DSH 子代理，parent=lead） |
| 需求/计划 | PRD 需求评估与最优方案 §3.8、§3.9；01 开发计划总纲 §2.2/§6.4；02 V1 执行清单 S5-01 与 15 项验收 PC2；PC 优先开发计划 P3（PC2） |
| 交付包 | `packages/pm_update`（package name `pm_update`，纯 Dart，无运行时第三方依赖） |
| 变更范围 | 仅新增 `packages/pm_update/**` 与本证据文件；未改 `apps/pc`、`services/pc_core` 或其他包；未提交 git；未触碰真实曲库 |
| 结论 | 共享核心实现完成，`dart format`/`dart analyze`/`dart test` 全绿（**110 tests**）；**PC2/App1 整体验收尚未完成**（UI 接入、说明弹窗、Toast、真实发布/真实 latest 验证仍属后续角色） |

## 1. 交付物

| 文件 | 说明 |
| --- | --- |
| `packages/pm_update/pubspec.yaml` | 包名 `pm_update`；无 `dependencies`；`dev_dependencies` 仅 `test ^1.26.0`、`lints ^6.0.0` |
| `packages/pm_update/README.md` | API、发布/tag/资产命名契约、状态表、调度策略、持久化、缺失处决策、限制与接入示例 |
| `lib/pm_update.dart` | 公开导出入口 |
| `lib/src/semver.dart` | SemVer 解析/比较/预发布/build 忽略/发布 tag 校验/dev 标记判定 |
| `lib/src/policy.dart` | `UpdatePolicy` 固定常量（API、Releases 页、8s/15s/24h/30s/60s、2 次尝试、截断上限） |
| `lib/src/release_asset.dart` | `UpdatePlatform { windowsX64, androidUniversal }`、资产名构造与精确匹配 |
| `lib/src/interfaces.dart` | `UpdateTransport`/`UpdateHttpResponse`/`UpdateDelayer`/`SystemUpdateDelayer`/`UpdatePrefsStore`/`UpdateClock` |
| `lib/src/models.dart` | `UpdateStatus`/`UpdateReason`/`UpdateRelease`/`UpdateNotice`/`UpdateState`/`UpdateCheckResult`/`AutoCheckResult`/`AutoCheckOutcome`/`CheckSkipReason` |
| `lib/src/release_parse.dart` | releases/latest JSON 解释、纯文本清理/截断、HTTP-date/限流头解析 |
| `lib/src/update_controller.dart` | 更新状态机：门禁/调度/重试/限流/提醒/持久化/监听器 |
| `test/**`（7 个测试文件 + `test/support/fakes.dart`） | 110 个用例（分布见 §3） |

## 2. 环境与命令

- 工作目录：`E:\AI内容\GitHub项目\personal-music`（中文路径）。
- 工具链：按任务约定 `powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; ..."`；Dart SDK **3.14.4**（stable，windows_x64）。
- 依赖解析：`dart pub get --offline`（使用 D 盘 PUB_CACHE）成功；运行时依赖为 0，dev 依赖 `test 1.34.0`、`lints 6.1.0`（含 pub 传递依赖，仅测试期使用）。
- 未安装系统 Python；未启动/依赖任何 HTTP 服务；未发起真实 GitHub 网络请求。

实际执行（在 `packages/pm_update` 下；env 脚本只用于把 Dart 加入 PATH）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location packages\pm_update; dart pub get --offline"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location packages\pm_update; dart format --set-exit-if-changed ."
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location packages\pm_update; dart analyze"
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location packages\pm_update; dart test --reporter compact"
```

### 结果（最终一次运行）

| 命令 | 结果 | 退出码 |
| --- | --- | --- |
| `dart pub get --offline` | `Changed 49 dependencies!`（全部为 dev/传递依赖；无 runtime 依赖） | 0 |
| `dart format --set-exit-if-changed .` | `Formatted 16 files (0 changed) in 0.05 seconds.` | 0 |
| `dart analyze` | `Analyzing pm_update... No issues found!` | 0 |
| `dart test --reporter compact` | `00:00 +110: All tests passed!` | 0 |

测试辅助位于 `test/support/fakes.dart`：`FakeTransport`（队列化响应/异常/Future，对悬挂请求用 Completer 控制）、`TestClock`、`FakeDelayer`、`MemoryPrefsStore`（可注入 load/save 失败并记录 payload）以及响应/资产/Release 夹具。

## 3. 测试计数与覆盖

| 测试文件 | 用例数 | 覆盖要点 |
| --- | --- | --- |
| `test/semver_test.dart` | 16 | 解析 v/无 v/预发布/build；非法输入不抛且 `tryParse` 返回 null；发布 tag 精确校验；SemVer 优先级链；build 忽略；dev 标记判定 |
| `test/release_asset_test.dart` | 8 | 固定 API/Releases URL 与时间常量；Windows/Android 资产名；大小写敏感精确匹配；缺失/重复/错误平台/错误后缀/错误版本；checksum 与源码资产被忽略 |
| `test/release_mapping_test.dart` | 26 | `updateAvailable`（Windows/Android）、`upToDate`、`currentNewer`、`noRelease`(404/draft/prerelease)、非法 tag 矩阵、缺资产/重复/错误平台/大小写/空/缺字段、非 JSON 与非数组 assets、说明纯文本清理与截断、远端 URL 忽略、非法本地版本、派生 `autoCheckDisabled`/`checking` |
| `test/retry_rate_limit_test.dart` | 17 | 8s 超时参数、超时/异常/5xx 单次重试（第 2 次成功与仍失败）、404/3xx/4xx 不重试、403/429 的 `Retry-After` 秒与 HTTP-date（IMF/850/asctime）、`x-ratelimit-reset`、双头取较晚、无效头默认 60s、`Retry-After: 0`、暂停/恢复、自动失败记录 |
| `test/scheduling_test.dart` | 23 | 初始 `notChecked`；说明前不请求；`markDisclosureSeen` 默认 true/一次性；关闭自动后不发自动请求；说明前手动允许；15s 门禁边界；每进程一次；跨进程 24h（持久化 `lastAutoCheckAt`）；失败自动检查只试 2 次；限流暂停自动检查后恢复；`scheduleStartupAutoCheck`（幂等/等待/跳过/不重等）；30s 冷却边界；手动不受 24h/不消耗自动次数；同一 Future 单请求（手动/自动互遇）；dispose |
| `test/notice_dev_test.dart` | 10 | 每版本一次（同版本再次发现不提醒、换新版提醒）；`takeUpdateNotice` 别名；自动发现一次；非更新结果不提醒；当前较新不提示降级；dev 标志；dev 版本标记矩阵；dev 手动可检查但不提醒 |
| `test/persistence_test.dart` | 10 | 偏好/结果/提醒标记 JSON 往返；自动失败与 `lastAutoCheckAt` 往返；限流暂停往返；本地版本变化仅丢弃结果；build 变化不重置；非法 JSON/未知 schema/字段类型错误/无效 release 容错；load 失败回退；save 失败不破坏检查/提醒/flush |
| **合计** | **110** | 覆盖任务要求的 SemVer、资产、全部状态、重试/超时、限流头、24h/30s/15s/单请求、说明门禁、关闭自动、每版本一次、开发构建、当前较新、非法 JSON、检查中再调用等 |

## 4. 公共 API 摘要

- 常量：`UpdatePolicy.apiUrl = https://api.github.com/repos/a845742985/personal-music/releases/latest`；`UpdatePolicy.releasesPageUrl = https://github.com/a845742985/personal-music/releases`；`requestTimeout=8s`、`startupDelay=15s`、`autoCheckInterval=24h`、`manualCooldown=30s`、`defaultRateLimitPause=60s`、`maxAttempts=2`、`maxReleaseNotesRunes=2000`、`maxReleaseNameRunes=120`。
- 版本：`SemVer.tryParse/parse/tryParseReleaseTag`、`compareTo` 与 `< <= > >=`、`prerelease`/`build`（比较与相等忽略 build）、`versionHasDevMarker`。
- 资产：`UpdatePlatform { windowsX64, androidUniversal }`、`releaseAssetNameFor`、`matchingReleaseAssetNames`（结果必须恰好 1 个）、`releaseAssetNamePrefix`、`releaseChecksumsAssetName`。
- 注入接口：`UpdateTransport.fetch(url, {timeout}) → UpdateHttpResponse(statusCode, body, headers)`；`UpdateDelayer.delay`；`UpdatePrefsStore.load/save(String)`；`UpdateClock = DateTime Function()`。
- 控制器：`UpdateController(...)` / `UpdateController.open(...)`；`loadPersisted`、`markDisclosureSeen({autoCheckEnabled = true})`、`setAutoCheckEnabled(bool)`、`scheduleStartupAutoCheck()`、`maybeAutoCheck()`、`checkNow()`、`consumeNotice()`/`takeUpdateNotice()`、`flush()`、`dispose()`、`addListener/removeListener`；只读 getter 与不可变 `UpdateState` 快照。
- 返回：`UpdateCheckResult { requestSent, skippedReason, cooldownRemaining, state }`；`AutoCheckResult { outcome, check }`；`UpdateNotice { version, tagName, releaseName, notes, assetName, publishedAt, downloadPageUrl(固定) }`。
- 状态：`notChecked`、`autoCheckDisabled`（派生）、`checking`（派生）、`upToDate`、`updateAvailable`、`currentNewer`、`noRelease`、`noAsset`、`failed`、`rateLimited`；`UpdateReason` 提供机器可读原因；记录 `lastCheckedAt`、`lastAutoCheckAt`、`lastAutoCheckFailed`、`rateLimitedUntil`、`lastNotifiedVersion`。

## 5. 发布/资产契约（最终采用）

- 稳定 tag：`vMAJOR.MINOR.PATCH`（无预发布、无 build、无前导零、无空白）；`/releases/latest` 的 draft/prerelease 忽略为 `noRelease`。
- Windows x64：`personal-music-<MAJOR>.<MINOR>.<PATCH>-windows-x64-setup.exe`；Android：`personal-music-<MAJOR>.<MINOR>.<PATCH>-android-universal.apk`；校验清单：`SHA256SUMS.txt`（资产名不带 `v`）。
- 每个稳定 Release 必须同时包含三件资产；多余/源码资产忽略。客户端对当前平台资产名做**大小写敏感精确匹配**；0 个或 ≥2 个（重复同名）→ `noAsset`（失败关闭），不猜 `.msi`/portable/架构/其他版本。
- 只有当远端版本高于本地时才匹配资产；相等/当前更高不因缺资产报 `noAsset`。`SHA256SUMS.txt` 的存在由发布流水线强制，本核心不下载/不校验哈希（因此不检查其存在）——见 §8 限制。
- 响应中的 `html_url`/`browser_download_url` 等一律忽略；下载只打开固定 Releases 页；不自动下载/安装；说明按纯文本处理（不解析 HTML/Markdown、不跟随链接）。

## 6. 状态与输入映射（摘要）

| 输入 | 状态 / reason | 重试 | 提醒 |
| --- | --- | --- | --- |
| 200 合法新版 + 恰好 1 个当前平台资产 | `updateAvailable` / `none` | 否（除非此前已重试） | 每版本一次 |
| 200 同版 / 本地更高 | `upToDate` / `currentNewer`；`none` | 否 | 否 |
| 200 新版但资产 0 个 / 多个 | `noAsset` / `assetMissing` / `assetDuplicate` | 否 | 否 |
| 200 draft 或 prerelease | `noRelease` / `draftRelease` / `prereleaseRelease` | 否 | 否 |
| 200 非法 tag | `failed` / `invalidTag` | 否 | 否 |
| 200 非 JSON、顶层非对象、assets 非数组 | `failed` / `invalidJson` | 否 | 否 |
| 200 合法版但本地版本非法 | `failed` / `invalidLocalVersion` | 否 | 否 |
| 404 | `noRelease` / `notFound` | 否 | 否 |
| 403 / 429 | `rateLimited` / `rateLimited`，写 `rateLimitedUntil` | 否 | 否 |
| 5xx | 至多 2 次尝试，仍失败 `failed` / `serverError` | 是（1 次） | 否 |
| 超时（8s）/ transport 其他异常 | 至多 2 次尝试，仍失败 `failed` / `timeout` / `networkError` | 是（1 次） | 否 |
| 其他非 200（含 3xx/400/401/408/418/422） | `failed` / `unexpectedHttpStatus` | 否 | 否 |

调度/门禁摘要：说明未确认 → 绝不自动请求；自动门禁顺序 `disposed → disclosurePending → disabled → devBuild → invalidLocalVersion → tooEarly(15s) → inFlight → alreadyChecked(每进程一次) → intervalNotElapsed(24h) → rateLimited → 请求`；手动：进行中复用同一 Future，限流暂停时返回 `rateLimited`，30 秒冷却（从请求开始计时，仅内存），不受 24h/说明门禁限制；自动失败只记录不弹提示；403/429 解析 `Retry-After`（秒/HTTP-date）与 `x-ratelimit-reset`（epoch 秒），两者同时有效取较晚，缺失/无效默认 60 秒；开发构建不发自动请求、手动可查但永不提醒；当前较新不提示降级。

## 7. 本地版本变化与持久化（决策摘要）

- 持久化为 `schema: 1` 的 JSON 字符串；保存排队且 best-effort（prefs 失败不影响检查，`flush()` 可等待落盘）。
- 读取容错：非法 JSON、未知 schema、类型错误、非法枚举/日期、无效 release、updateAvailable 缺有效 assetName 等都不会抛异常；必要时回到 `notChecked`。
- 本地版本（有优先级文本，忽略 build）变化时丢弃缓存结果/原因/release，保留 `disclosureSeen`、`autoCheckEnabled`、`lastCheckedAt`、`lastAutoCheckAt`、`lastAutoCheckFailed`、`rateLimitedUntil`、`lastNotifiedVersion`；仅 build 变化不重置。
- 提醒由当前 `lastResult == updateAvailable` 派生，`consumeNotice()` 消费时写 `lastNotifiedVersion`（持久化）；消费前若被后续失败/无资产/限流检查覆盖，待提醒消失（建议检查完成即消费）。

## 8. 偏离、限制与风险（需 lead/后续角色知悉）

1. **只交付共享核心**：无 HTTP 实现、无 UI/文案、无版本号注入、无 prefs 实现、无下载/安装/哈希校验；PC2/App1 验收需后续 UI 接入与发布演练。
2. **未做真实网络验证**：全部测试使用注入 transport（假响应/异常/限流头），未请求真实 GitHub API；真实 403/429 头、代理/公司网络、真实 `latest` 行为待 S5-04 用 mock/测试仓库与发布后 24h 观察记录。
3. **`SHA256SUMS.txt` 未在客户端强制**：按 §3.8 它是每个稳定 Release 的必需资产，但核心只做平台资产精确匹配且不下载，故不会因缺 `SHA256SUMS.txt` 报 `noAsset`；必须由 CI/发布检查表拦截（若 lead 要求客户端也强制，可另立规则并补测试，会改变 `noAsset` 触发条件）。
4. **403/429 一律限流**：即使没有限流头、body 非 JSON；无有效头默认暂停 60 秒（409 之外的 4xx 不重试；**408 不重试**，按 `unexpectedHttpStatus` 处理）。
5. **比较先于资产**：只有远端更高才匹配资产；若希望“任何稳定版缺资产都显示 noAsset”，需调整顺序（当前实现避免“当前版本较新却提示无安装包”）。
6. **开发构建手动检查**：会真实请求并显示结果（含 `updateAvailable` 状态），但不产生提醒、不写 `lastNotifiedVersion`；自动检查完全跳过（`devBuild`）。
7. **`lastAutoCheckFailed` 含 `rateLimited`**；手动检查不改变它；下一次自动检查成功清零。`lastAutoCheckAt` 记请求开始、`lastCheckedAt` 记请求完成；被跳过的调用不更新。
8. **提醒时效**：只绑定当前 `updateAvailable` 结果；消费前被失败/无资产/限流/同版检查覆盖则提醒消失（未写入 `lastNotifiedVersion`，之后若再次发现同一版本仍可能提醒一次）。
9. **无自动重排**：被门禁（说明未确认/限流暂停等）跳过的自动检查不会自动重试；说明在 15 秒后才确认、或限流结束后想补检查，需宿主在合适时机再调 `maybeAutoCheck()`（每进程仍最多一次自动请求）。
10. **prefs 可靠性**：保存是 best-effort；若消费提醒后落盘失败，重启可能再次提醒同一版本（每次消费仍最多一次/版本）；可 `await flush()` 降低风险。
11. **传输层责任**：宿主必须使用 HTTPS、仅请求固定 API、设置合理 `User-Agent`、不发送凭据/Cookie，并尽量在超时后取消底层请求；核心的 `.timeout(8s)` 只是防御（底层 Future 可能仍在跑）。响应头丢失时 403/429 会退化为 60 秒暂停。
12. **平台范围**：仅 Windows x64 安装包与 Android universal APK；其他架构/`.msi`/portable 均按 `noAsset`。
13. **纯文本边界**：清理 C0/C1/DEL，不专门处理 Unicode 双向/零宽控制符；不解析 HTML/Markdown；UI 必须纯文本渲染且不得把说明里的 URL 变成可点击/自动打开链接。
14. **README 中的 UI 文案仅为 PRD/原型参考**：核心不产出文案，`PRD/assets/core.js` 的演示逻辑未照搬（仅参考状态与文案；未复制原型脚本/演示状态机）。
15. **工作区其他改动**：`git status` 同时显示其他角色在 `apps/pc`、`services/pc_core` 等处的未提交修改（非本任务所为）；本任务只新增 `packages/pm_update/**` 与本证据文件。

## 9. 后续接入建议（UI / 发布角色）

- 入口用 `UpdateController.open(...)` 恢复状态；首次启动在自动请求前展示一次性说明（默认勾选开启；跳过/取消传 `markDisclosureSeen(autoCheckEnabled: false)`）；确认后调用 `scheduleStartupAutoCheck()`，若确认发生在 15 秒之后再调用一次 `maybeAutoCheck()`。
- 关于页更新卡：显示自动开关（`setAutoCheckEnabled`）、`lastCheckedAt`、状态（含 `lastAutoCheckFailed`/`autoCheckDisabled`/`rateLimitedUntil` 细节）、手动检查按钮（进行中禁用或共享同一 `checkNow()` Future）、失败/限流时的“打开 Releases”；开发构建显示“开发构建”。
- 提醒：每次自动/手动检查完成后调用 `consumeNotice()`；非空才显示不抢焦点的 Toast/Snackbar（带“查看”）；不额外用持久徽标；不自动弹错误。
- 下载按钮只打开 `UpdatePolicy.releasesPageUrl`（或 `notice.downloadPageUrl`），不打开 API 中的 URL；不自动安装；Android 不申请 `REQUEST_INSTALL_PACKAGES`、不内嵌 WebView。
- 发布流水线：按 §5 命名生成 Windows 安装包、Android universal APK 与 `SHA256SUMS.txt`；在 CI 中校验三件资产齐全/版本一致/不覆盖已发布资产；版本名/versionCode/Windows 文件版本与 tag 同步；保留最近两个版本；坏版本改 prerelease 并发 patch。
- 发布演练（S5-04）：用 mock/受控发布覆盖 `updateAvailable`/`upToDate`/`currentNewer`/`noRelease`/`noAsset`/`failed`/`rateLimited`、说明门禁与关闭自动后无自动请求；真实 `latest` 在发布后 24 小时内单列为观察项，不阻塞按检查表发布的版本。

## 10. 复现

```powershell
cd E:\AI内容\GitHub项目\personal-music
powershell -NoProfile -ExecutionPolicy Bypass -Command ". .\scripts\env.ps1; Set-Location packages\pm_update; dart pub get --offline; dart format --set-exit-if-changed .; dart analyze; dart test --reporter compact"
```

期望：`Formatted 16 files (0 changed)`、`No issues found!`、`+110: All tests passed!`（退出码均为 0）。
