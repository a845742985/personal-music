# pm_update

personal-music 的 **PC/App 共用更新检查状态核心**（PC2 / App1 的共享纯 Dart 部分，计划项 S5-01）。本包只负责：固定 GitHub `releases/latest` 的响应解释、SemVer 比较、平台资产精确匹配、检查调度/限流/冷却、每版本一次提醒以及状态持久化序列化。

- 包名：`pm_update`；位置：`packages/pm_update`（PC 与 Android App 都可作为 path 依赖接入）。
- 运行时**零第三方依赖**（仅 Dart SDK）；`dev_dependencies` 仅 `test` 与 `lints`；不依赖 Flutter、`http`、`crypto`。
- 本包**不包含**：HTTP 实现、UI/文案、版本号注入、prefs 存储实现、下载/安装/签名/哈希校验。宿主（PC/App 应用层）通过接口注入这些能力。
- 当前测试：`dart test` **126 个用例全绿**（分布见文末“测试”；2026-12-28 task-14 修订后）。
- 修订（task-14，2026-12-28）：限流暂停只约束自动检查（手动检查按自身冷却仍可发起）；`UpdateDelayer` 改为可取消的 `UpdateDelay`；`dispose()` 取消 15 秒定时且在途完成不写状态；新增 `UpdateReason.internalError` 与时钟回拨/旧持久化防护；测试 110→126。详见文末“修订记录（2026-12-28 QA 修订）”。

## 快速接入

```dart
import 'dart:async';
import 'package:pm_update/pm_update.dart';

// 1) 创建（open 会先恢复持久化状态）。版本号由宿主传入，本包不读 pubspec。
final update = await UpdateController.open(
  currentVersion: appVersion, // 例如 '1.2.3'；允许带 v 前缀；可带 dev 标记
  platform: UpdatePlatform.windowsX64, // Android 用 UpdatePlatform.androidUniversal
  transport: HostUpdateTransport(userAgent: 'personal-music/1.2.3 (windows-x64)'),
  prefs: HostUpdatePrefs(), // 把 JSON 字符串存入 SharedPreferences / 文件
  isDevBuild: kDebugMode, // 宿主可强制；版本中的 dev 标记也会被识别
);
update.addListener(() => setState(() { /* 刷新更新卡 */ }));

// 2) 首次启动：在任何自动网络请求之前显示一次性说明。
if (!update.disclosureSeen) {
  final enable = await showUpdateDisclosureDialog(); // 默认勾选开启；跳过/取消传 false
  await update.markDisclosureSeen(autoCheckEnabled: enable);
  if (enable) unawaited(update.maybeAutoCheck()); // 不足 15s 会返回 tooEarly，无副作用
}

// 3) 调度启动后约 15 秒的自动检查（幂等；受 24h/同进程一次/限流等门禁约束）。
unawaited(update.scheduleStartupAutoCheck());

// 4) 关于页“检查更新”按钮：
Future<void> onManualCheck() async {
  final result = await update.checkNow();
  // result.requestSent == false 时看 skippedReason：cooldown（含 cooldownRemaining）或 disposed。
  // 限流暂停不会跳过手动检查；403/429 响应会把状态更新为 rateLimited 并刷新 rateLimitedUntil。
  // 无论是否发送请求，result.state.status 都是本次结束后的可见状态。
}

// 5) 每版本一次提醒：检查结束后取一次；consume 后同一版本不再返回。
final notice = update.consumeNotice(); // 或 takeUpdateNotice()
if (notice != null) {
  showToast('发现新版本 ${notice.tagName}', action: '查看'); // “查看”进入关于页更新卡
}

// 6) 下载按钮只能打开固定 Releases 页面；不要打开 response 中的任何 URL。
openExternal(Uri.parse(UpdatePolicy.releasesPageUrl));
```

宿主需要实现的接口见下文。**自动检查失败不弹提示**：只有 `consumeNotice()` 返回非空才提示；更新卡从 `state.lastAutoCheckFailed`、`state.lastCheckedAt`、`state.status` 读取可见结果。

### 宿主 transport 参考实现（包内不包含）

```dart
import 'dart:convert';
import 'dart:io';

final class HostUpdateTransport implements UpdateTransport {
  const HostUpdateTransport({required this.userAgent});
  final String userAgent;

  @override
  Future<UpdateHttpResponse> fetch(String url, {required Duration timeout}) async {
    if (url != UpdatePolicy.apiUrl) {
      throw StateError('unexpected update URL'); // 永不访问其他主机
    }
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(Uri.parse(url)).timeout(timeout);
      // 硬性要求：绝不跟随 HTTP 重定向（dart:io 默认 true）。任何 3xx 都原样返回，
      // 由核心映射为 failed/unexpectedHttpStatus，不会跟随 Location 去别的地址。
      request.followRedirects = false;
      request.headers
        ..set(HttpHeaders.userAgentHeader, userAgent) // 应用名/版本/平台；不发送账号或 Token
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final response = await request.close().timeout(timeout);
      final body = await response.transform(utf8.decoder).join().timeout(timeout);
      final headers = <String, String>{};
      response.headers.forEach((name, values) {
        headers[name] = values.join(',');
      });
      return UpdateHttpResponse(
        statusCode: response.statusCode,
        body: body,
        headers: headers,
      );
    } finally {
      client.close(force: true);
    }
  }
}
```

**宿主 transport 的硬性要求**（QA U-01；不满足即违反“只访问固定 API”的契约）：

- 只请求 `UpdatePolicy.apiUrl`（精确 HTTPS 主机与路径）；不得配置镜像、代理改写主机或任何其他 URL。
- **关闭 HTTP 重定向跟随**：`dart:io` 必须在发送前设置 `request.followRedirects = false`（默认 true）。如果所用 HTTP 客户端不能关闭跟随，必须校验最终响应的 URI（scheme/host/port/path）仍等于固定 API URL，否则丢弃；核心对任何非 200（含 3xx）都按 `failed/unexpectedHttpStatus` 处理，不会替宿主跟随远程 `Location`。
- 校验 TLS（不设置 `badCertificateCallback` 放行、不绕过 TLS）、设置 `User-Agent`（应用名/版本/平台）与 `Accept: application/vnd.github+json`、不发送 `Authorization`/Cookie/设备标识/曲库数据。
- 返回全部响应头与解码后的 body；8 秒超时（或注入的 `requestTimeout`）同时传给 transport，超时后尽量中止底层请求。

隐私约束（PRD §3.9）：自动检查只在用户确认说明后或手动点击时发请求；请求只带应用名、版本、平台（由 `User-Agent` 承载）与普通 HTTPS 的 IP，不带曲库、账号、设备 ID、Token、Cookie；不内置镜像、不绕过 TLS、不跟随 API 响应里的下载地址。

### 宿主 prefs 参考实现（包内不包含）

```dart
final class HostUpdatePrefs implements UpdatePrefsStore {
  @override
  Future<String?> load() => readString('update.state.v1'); // 无记录返回 null
  @override
  Future<void> save(String data) => writeString('update.state.v1', data);
}
```

## 公共 API（`package:pm_update/pm_update.dart`）

### 常量 `UpdatePolicy`（`lib/src/policy.dart`）

| 常量 | 值 | 说明 |
| --- | --- | --- |
| `apiUrl` | `https://api.github.com/repos/a845742985/personal-music/releases/latest` | 本核心唯一会请求的 URL |
| `releasesPageUrl` | `https://github.com/a845742985/personal-music/releases` | UI 下载/“打开 Releases”唯一允许打开的页面；`UpdateNotice.downloadPageUrl` 恒等于它 |
| `requestTimeout` | 8 秒 | 每次尝试传入 transport，并在核心侧再做一次超时保护。宿主应使用默认值；测试可给 `UpdateController` 注入更短的 `requestTimeout` 以真实触发核心超时路径 |
| `startupDelay` | 15 秒 | 控制器创建后自动检查的最早时间 |
| `autoCheckInterval` | 24 小时 | 两次**自动**检查的最小间隔（持久化 `lastAutoCheckAt`） |
| `manualCooldown` | 30 秒 | 两次**手动**请求的最小间隔（从上次手动请求**开始**计时；仅内存） |
| `defaultRateLimitPause` | 60 秒 | 403/429 没有任何可用限流头时的默认暂停 |
| `maxAttempts` | 2 | 首次尝试 + 至多一次重试（仅网络/超时/5xx） |
| `maxReleaseNotesRunes` / `maxReleaseNameRunes` | 2000 / 120 | Release 说明/标题的纯文本截断上限（Unicode 码点，截断含末尾 `…`） |

### `SemVer`（`lib/src/semver.dart`）

- `SemVer.tryParse(String)` / `SemVer.parse(String)`：解析 `[v]MAJOR.MINOR.PATCH[-prerelease][+build]`。只接受小写 `v` 前缀；首尾空白会被 trim；非法返回 `null`（`parse` 抛 `FormatException`），不崩溃。
- `major` / `minor` / `patch` / `prerelease` / `build`、`isPrerelease`、`versionCore`、`precedenceText`（数字部分 + 预发布，不含 build）。
- 比较遵循 SemVer 2.0.0：数字比较；预发布低于同号稳定版；预发布逐标识符比较（数字标识符按 BigInt 数值、数字 < 字母数字）；短预发布列表小于同前缀长列表。
- **build 元数据在比较、`==`、`hashCode` 中都被忽略**；`toString()` 保留 build 便于显示。
- 提供 `<`、`<=`、`>`、`>=`、`compareTo`。
- `MAJOR`/`MINOR`/`PATCH` 解析为 64 位有符号 `int`：超出 `int` 范围的数字串会被判为非法（SemVer 2.0.0 本身无上限；现实版本号不受影响，预发布数字标识符用 BigInt 比较）。
- `SemVer.tryParseReleaseTag(String)`：发布 tag 必须是精确的 `vMAJOR.MINOR.PATCH`（无预发布、无 build、无前导零、无空白）。
- `versionHasDevMarker(String)`：版本文本带 `dev` 标记的判定。规则：`dev`（大小写不敏感）作为 token，前后是开头/结尾、`.`、`+`、`-` 或数字。例：`0.2.0-dev`、`0.2.0-dev.1`、`0.2.0-dev1`、`0.2.0+dev` 是；`0.2.0-device`、`1.0.0-preview.1` 不是。

### 平台与资产（`lib/src/release_asset.dart`）

- `UpdatePlatform { windowsX64, androidUniversal }`，`assetSuffix` 见发布契约。
- `releaseAssetNameFor(UpdatePlatform, SemVer)` → 精确资产名（只用版本数字部分，不带 `v`）。
- `matchingReleaseAssetNames(Iterable<String> assetNames, UpdatePlatform, SemVer)` → 所有**大小写完全相等**的资产名，保留重复项；调用方以 `length == 1` 为成功。
- `releaseAssetNamePrefix` = `personal-music-`；`releaseChecksumsAssetName` = `SHA256SUMS.txt`。

### 注入接口（`lib/src/interfaces.dart`）

- `UpdateTransport.fetch(String url, {required Duration timeout}) → Future<UpdateHttpResponse>`；`UpdateHttpResponse(statusCode, body, headers: Map<String,String>)`。transport 可抛 `TimeoutException` 或其他网络异常。核心只以 `UpdatePolicy.apiUrl` 和控制器的 `requestTimeout`（默认 8 秒）调用。宿主必须关闭 HTTP 重定向（见“宿主 transport 的硬性要求”与 `interfaces.dart` 文档）。
- `UpdateDelayer.delay(Duration) → UpdateDelay`（**task-14 起可取消**）：`UpdateDelay { Future<void> done; void cancel(); }`；默认 `SystemUpdateDelayer` 使用 `dart:async` 的 `Timer`，`cancel()` 会取消定时器并完成 `done`。仅用于启动 15 秒等待；`dispose()` 会取消尚未完成的等待。自定义/测试 delayer 需实现新的返回类型（旧版返回 `Future<void>` 的 `delay` 不再兼容）。
- `UpdatePrefsStore.load() → Future<String?>` / `save(String data) → Future<void>`：整份 JSON 字符串。异常会被吞掉（尽力持久化）。
- `typedef UpdateClock = DateTime Function()`；默认系统 UTC 时间；所有存储/比较用 UTC。

### `UpdateController`（`lib/src/update_controller.dart`）

构造：

- `UpdateController({required currentVersion, required platform, required transport, prefs, isDevBuild = false, clock, delayer, requestTimeout})`：同步创建、不联网、不加载 prefs。`requestTimeout` 可省略（默认 `UpdatePolicy.requestTimeout` = 8 秒）；非正值抛 `ArgumentError`；仅建议测试注入短值。
- `static Future<UpdateController> open({...同参数})`：创建后 `await loadPersisted()`，**推荐入口**。
- 也提供 `Future<void> loadPersisted()`、`Future<void> flush()`、`void dispose()`、`addListener/removeListener`（`void Function()` 监听器；监听器抛错会被忽略）。

只读 getter（除 `requestTimeout` 外均有对应的 `state` 快照字段）：`state`、`localVersionText`、`localVersion`、`isDevBuild`、`platform`、`requestTimeout`、`disclosureSeen`、`autoCheckEnabled`、`checking`、`status`、`reason`、`lastCheckedAt`、`lastAutoCheckAt`、`lastAutoCheckFailed`、`rateLimitedUntil`、`rateLimitedActive`、`lastNotifiedVersion`、`release`。

方法：

| 方法 | 作用 |
| --- | --- |
| `Future<void> markDisclosureSeen({bool autoCheckEnabled = true})` | 记录一次性说明已确认，并按用户选择设置自动检查（默认开启；跳过/取消请传 `false`）。只在首次调用生效，后续调用忽略；不联网。 |
| `Future<void> setAutoCheckEnabled(bool)` | 开/关自动检查（持久化）。关闭后仍可手动；手动结果与自动检查状态互不覆盖。 |
| `Future<AutoCheckResult?> scheduleStartupAutoCheck()` | 安排启动后约 15 秒的**唯一一次**自动检查（用注入 delayer；幂等，返回同一 Future；`dispose()` 会取消该定时并让 Future 以 `null` 完成）。延迟器正常完成后，启动门禁即视为已过（不受墙钟回拨影响）；门禁未通过时不发请求、`AutoCheckResult.outcome` 说明原因；delayer 抛错/拒绝时跳过自动检查（失败关闭）。 |
| `Future<AutoCheckResult> maybeAutoCheck()` | 立即尝试自动检查并报告是否执行/被哪个门禁跳过。正常由 `scheduleStartupAutoCheck` 触发；宿主也可在说明确认后额外调用（不足 15s 返回 `tooEarly`，无副作用）。等待期间被 dispose 时返回 `disposed` 并附带被丢弃的 `check`。 |
| `Future<UpdateCheckResult> checkNow()` | 手动检查。任何检查进行中时直接返回/复用同一 Future；不受 24h 与说明门禁限制；**限流暂停不会阻止手动检查**；只受 30 秒冷却（跳过时 `skippedReason: cooldown`）与单请求约束。 |
| `UpdateCheckResult.state` | 结束后的不可变状态快照；`requestSent` / `skippedReason` / `cooldownRemaining`。 |
| `UpdateNotice? consumeNotice()` / `takeUpdateNotice()` | 取走一次“发现新版本”提醒；仅当结果为 `updateAvailable`、不是开发构建、且版本 ≠ `lastNotifiedVersion` 时非空。消费即持久化该版本；每次消费/每版本最多一次。 |
| `Future<void> flush()` | 等待已排队的 best-effort 保存完成。 |
| `void dispose()` | 清空监听器、取消尚未完成的启动等待、清除可见的 `checking`，并禁止后续请求/消费；之后 `maybeAutoCheck → disposed`，`checkNow → skippedReason: disposed`，`consumeNotice → null`。已在途的请求不会被核心中止，但完成后**不写状态、不通知、不持久化**；其 Future 以 dispose 时的状态快照完成。 |

结果/状态类型：

- `UpdateStatus`：`notChecked`、`autoCheckDisabled`（派生）、`checking`（派生）、`upToDate`、`updateAvailable`、`currentNewer`、`noRelease`、`noAsset`、`failed`、`rateLimited`。
- `UpdateReason`：`none`、`notFound`、`draftRelease`、`prereleaseRelease`、`invalidTag`、`assetMissing`、`assetDuplicate`、`rateLimited`、`timeout`、`networkError`、`serverError`、`unexpectedHttpStatus`、`invalidJson`、`invalidLocalVersion`、`internalError`（核心内部/宿主时钟等非 transport 异常；仍结算为 failed 并清 checking）。
- `AutoCheckOutcome`：`checked`、`disclosurePending`、`disabled`、`devBuild`、`invalidLocalVersion`、`tooEarly`、`inFlight`、`alreadyChecked`、`intervalNotElapsed`、`rateLimited`、`disposed`。
- `CheckSkipReason`：`disposed`、`cooldown`（**task-14 起移除 `rateLimited`**：限流暂停不再跳过手动检查）。
- `UpdateState`（不可变）：除上述字段外，`autoCheckDisabled`（`isDevBuild || !autoCheckEnabled`）、`noticePending`、`hasValidLocalVersion`；`copyWith` 供宿主做本地派生视图。
- `UpdateRelease`：`version`、`tagName`、`releaseName`、`notes`、`publishedAt`、`assetName`（仅当新版且资产精确匹配时非空）；`versionText` 例如 `1.2.3`。
- `UpdateNotice`：`version`、`tagName`、`releaseName`、`notes`、`assetName`、`publishedAt`、`downloadPageUrl`（恒为 `UpdatePolicy.releasesPageUrl`）。

## 发布契约（tag / 版本 / 资产命名）

这是本包**最终采用**的规则，发布流水线（CI 与人工发布检查）必须遵守：

### 版本与 tag

- 双端共用一条稳定版本线：稳定 tag 恰好为 `vMAJOR.MINOR.PATCH`（例 `v1.2.3`）。不接受预发布后缀、build 元数据、缺少 `v`、前导零、大小写变体或空白。`/releases/latest` 返回的 `draft` 或 `prerelease` 忽略为“暂无正式发布”。
- 本地版本由宿主传入，可为 `1.2.3` 或 `v1.2.3`，也可带 `-prerelease`/`+build`（本地 build 元数据被忽略）；SemVer 预发布低于同号稳定版。App 的 `versionName` 等于 tag 数字部分，`versionCode` 单调递增；Windows 文件版本与 tag 同步（这些由发布流水线保证，核心只比较版本）。
- 不得把构建号当版本号；不按默认分支 commit 提醒；`/releases/latest` 只返回非 draft、非 prerelease 的稳定 Release。

### 资产命名（大小写敏感、精确匹配）

| 用途 | 精确文件名 | 例（tag `v1.2.3`） |
| --- | --- | --- |
| Windows x64 安装包 | `personal-music-<MAJOR>.<MINOR>.<PATCH>-windows-x64-setup.exe` | `personal-music-1.2.3-windows-x64-setup.exe` |
| Android 通用 APK | `personal-music-<MAJOR>.<MINOR>.<PATCH>-android-universal.apk` | `personal-music-1.2.3-android-universal.apk` |
| 校验清单（必需） | `SHA256SUMS.txt` | `SHA256SUMS.txt` |

- `<MAJOR>.<MINOR>.<PATCH>` 是 tag 数字部分，**不带 `v`**。
- 每个稳定 Release 必须**同时**包含 Windows 安装包、Android 通用 APK 与 `SHA256SUMS.txt`；不需要被客户端下载的额外资产（源码包、SBOM 等）可存在，会被忽略。
- 客户端只匹配当前平台的那一个精确文件名：`matchingReleaseAssetNames` 结果必须恰好 1 个；**0 个或 ≥2 个（含重复同名）都是 `noAsset`**，绝不猜后缀、版本、架构或大小写；`.msi`、portable zip、arm64/x86 分架构包、仅 `.apk` 非 universal、不同版本号的资产都不算匹配（只提供分架构 APK 时客户端按 `noAsset` 处理，因此发布必须使用 universal APK）。
- 只有远端版本**高于**当前版本时才校验资产；相等/当前更高时不会因为缺资产误报 `noAsset`。`SHA256SUMS.txt` 的存在由发布流水线/CI 强制，**本核心不下载资产、不校验哈希**（当前也不检查它是否存在）；未来做应用内下载时必须另行实现 SHA-256 校验与显式点击。
- 若某平台构建失败，不得把缺该平台资产的版本设为 latest；若仍出现这样的稳定版，客户端显示 `noAsset`（“本平台暂无安装包”）且不显示可更新徽标、不产生提醒，始终允许打开固定 Releases 页面。
- 已发布资产不得重传/覆盖；坏版本改标 prerelease 并尽快发 patch；保留最近两个版本用于回滚；每个资产由对应 tag 的 CI 构建并同时生成 `SHA256SUMS.txt`。
- 目录/平台枚举固定为 `UpdatePlatform.windowsX64` 与 `UpdatePlatform.androidUniversal`；未来新增平台需升级本包与发布契约。

### 远端 URL 与说明文本

- API 响应中的 `html_url`、`assets_url`、`upload_url`、`browser_download_url` 等**一律忽略、不存储、不访问**；下载入口只有固定 `UpdatePolicy.releasesPageUrl`（`UpdateNotice.downloadPageUrl`）。不内嵌 WebView、不自动下载、不自动安装。
- 协议：只访问固定 HTTPS API；不内置镜像、不绕过 TLS、不循环重试。
- Release 标题（`name`）与说明（`body`）按**纯文本**处理：`\r\n`/`\r` 归一为 `\n`；删除 C0/C1 控制字符与 DEL（保留换行/制表符，标题里换成空格）；trim；标题最多 120、说明最多 2000 个 Unicode 码点（超长截断并以 `…` 结尾）。**不解析 HTML/Markdown、不抽取/跟踪链接**（`<script>`、`<b>`、URL 原样保留为文本）；标题为空回退为 tag。UI 必须用普通文本控件显示，不得当 HTML、WebView 或自动链接渲染。

## 状态与响应映射

### 状态表

| 状态 | 触发/派生 | 含义与可见行为（UI 参考） | 产生提醒？ |
| --- | --- | --- | --- |
| `notChecked` | 初始且可用自动检查（已确认说明） | 尚未检查；更新卡可提示“自动检查约在启动 15 秒后发生，也可现在手动检查” | 否 |
| `autoCheckDisabled` | **派生**：`lastResult == notChecked` 且（`!autoCheckEnabled` 或开发构建） | 自动检查已关闭（仍可手动）；开发构建由 `isDevBuild` 单独显示“开发构建” | 否 |
| `checking` | **派生**：存在进行中的请求 | 正在检查更新…；不阻塞播放/启动，不抢焦点 | 否 |
| `upToDate` | 远端稳定版 == 本地（忽略 build） | 已是最新版本 | 否 |
| `updateAvailable` | 远端 > 本地，且当前平台资产**恰好一个** | 发现新版本 vX；显示版本、纯文本更新说明、“前往 GitHub 下载”（固定 Releases 页）；手动/自动都可能发现 | **是**（每版本一次，开发构建除外） |
| `currentNewer` | 远端 < 本地 | 当前版本较新；不提示降级、不产生提醒 | 否 |
| `noRelease` | HTTP 404、draft 或 prerelease | 暂无正式发布；可稍后/手动重试 | 否 |
| `noAsset` | 远端更新，但当前平台资产 0 个或多个精确匹配 | 本平台暂无安装包；不显示可更新徽标、不提示；可打开 Releases | 否 |
| `failed` | 网络/超时/5xx 重试后仍失败、其他非 200、非 JSON、非法 tag、非法本地版本、核心内部意外异常（`internalError`） | 上次检查失败；手动检查内联显示错误与“打开 Releases”；自动失败仅记录不弹提示；`checking` 一定被清除 | 否 |
| `rateLimited` | HTTP 403/429，或有未结束的限流暂停 | 被 GitHub 限流/请求受限；**只暂停自动检查**直到 `rateLimitedUntil`；手动检查在 30 秒冷却后仍可发起（新的 403/429 会刷新 `rateLimitedUntil` 与状态）；可打开 Releases | 否 |

派生规则：`status` 先取 `checking`（请求进行中）；否则若 `lastResult == notChecked` 且 `autoCheckDisabled`（`isDevBuild || !autoCheckEnabled`）则取 `autoCheckDisabled`；否则取 `lastResult`（`notChecked/upToDate/updateAvailable/currentNewer/noRelease/noAsset/failed/rateLimited` 之一）。因此：未确认说明时 `status == notChecked`，`state.autoCheckDisabled` 仅表示开关/开发构建；关闭自动检查后显示 `autoCheckDisabled`，手动检查出现结果后显示该结果（`autoCheckEnabled` 仍为 false，UI 可在详情里说明“自动检查已关闭，仍可手动”）。

PRD §3.8 参考文案（**仅供 UI 层使用**；核心不产出 UI 文案）：尚未检查 / 自动检查已关闭（仍可手动）/ 正在检查更新… / 已是最新版本 / 发现新版本 vX / 当前版本较新 / 暂无正式发布 / 本平台暂无安装包 / 检查失败 / 请求受限（或“被 GitHub 限流”）。手动检查内联显示失败/限流与“打开 Releases”；自动失败不弹提示但在更新卡记录“上次自动检查未成功”和上次检查时间。

### HTTP 与响应映射（含重试）

| 输入 | 尝试次数 | `lastResult` / `reason` | 备注 |
| --- | --- | --- | --- |
| 200 + 合法 Release JSON，远端 > 本地，恰好 1 个平台资产 | 1（除非之前重试） | `updateAvailable` / `none` | 保存 release + `assetName`；可能产生提醒 |
| 200 + 合法 JSON，远端 == 本地 | 1 | `upToDate` / `none` | 忽略 build 元数据；不校验资产 |
| 200 + 合法 JSON，远端 < 本地 | 1 | `currentNewer` / `none` | 不提示降级；不校验资产 |
| 200 + 合法 JSON，远端 > 本地，0 个/多个精确资产 | 1 | `noAsset` / `assetMissing` 或 `assetDuplicate` | 保留 release 版本/说明，`assetName == null`；不提醒 |
| 200 + JSON，`draft: true` / `prerelease: true` | 1 | `noRelease` / `draftRelease` 或 `prereleaseRelease` | 在 tag 校验之前判定 |
| 200 + JSON，tag 不是 `vMAJOR.MINOR.PATCH` | 1 | `failed` / `invalidTag` | 不重试 |
| 200 + JSON，但 `assets` 非数组、JSON 非法/顶层非对象 | 1 | `failed` / `invalidJson` | 不重试；`assets` 条目缺 name/非对象会被跳过 |
| 200 + 合法 Release，但本地版本非法 | 1 | `failed` / `invalidLocalVersion` | 不崩溃、不提醒 |
| 404 | 1 | `noRelease` / `notFound` | 不重试；body 不解析 |
| 403 或 429 | 1 | `rateLimited` / `rateLimited` | 解析限流头，设置/刷新暂停；不重试；只暂停自动检查，手动检查在自身冷却后仍可请求 |
| 5xx（500–599） | 至多 2 | 重试后仍失败：`failed` / `serverError` | 仅再试一次；成功则按 200 处理 |
| 其他非 200（如 3xx/400/401/408/418/422） | 1 | `failed` / `unexpectedHttpStatus` | 不重试（408 也不算超时类） |
| transport 抛 `TimeoutException` 或核心 `.timeout` 到期 | 至多 2 | 重试后仍失败：`failed` / `timeout` | 每次默认 8 秒超时（测试可注入更短 `requestTimeout`）；真实超时路径有测试 |
| transport 抛其他异常（如 SocketException 等） | 至多 2 | 重试后仍失败：`failed` / `networkError` | 仅再试一次 |
| 核心处理中的意外非 transport 异常（如宿主时钟抛错） | — | `failed` / `internalError`（若连完成时间也无法取得则保留原 `lastCheckedAt`） | 仍然清 `checking`、完成 Future；不会把异常抛给宿主 |

- 重试之间**不额外延迟**（最多两次尝试，总最坏约 2×`requestTimeout` = 16 秒）；每次尝试都向 transport 传入 `requestTimeout`（默认 8 秒），核心再用 `.timeout` 防御一次（真实计时路径）；不循环重试、不降级到镜像。
- 404/403/429/其他 4xx、非 JSON、非法 tag、非法本地版本**均不重试**。
- 每次**实际发送过请求**的检查结束都会把 `lastCheckedAt` 设为完成时间（UTC）；被跳过的手动（冷却/dispose）或自动（门禁）调用不改 `lastCheckedAt`。若完成时宿主时钟抛错，保留原 `lastCheckedAt`。
- `UpdateTransport` 的任何异常（含同步抛出、任意 `Exception`/`Error`）都不会让 `checking` 卡住；`_executeCheck` 外层 catch-all、`_settleCheck` 的必定结算与 `_recoverUnexpected` 兜底保证不变量，测试覆盖时钟抛错与迟到 Future。

### 记录字段

- `lastCheckedAt`：最近一次实际请求完成的时间。
- `lastAutoCheckAt`：最近一次**自动**请求**开始**的时间（持久化，用于 24h 间隔；失败也算一次自动检查）。
- `lastAutoCheckFailed`：最近一次自动检查是否以 `failed` **或** `rateLimited` 结束；下次自动检查成功（含 noRelease/noAsset/upToDate/updateAvailable/currentNewer）清零。**手动检查不改变该字段**。
- `rateLimitedUntil`：本次/最近一次限流暂停的结束时间（UTC），按响应头计算；暂停结束后仍在字段中，直到下一次实际请求开始时清空（手动成功/失败也会清空并按新结果设置）；没有暂停时为 `null`。`rateLimitedActive` 用当前时钟判断 `now < rateLimitedUntil`。它只约束自动检查，不再阻止手动检查。
- `lastNotifiedVersion`：已消费提醒的版本（归一化数字文本，如 `2.0.0`）；持久化；只由 `consumeNotice` 写入。

## 调度策略

### 首次说明门禁（disclosure）

- 控制器初始 `disclosureSeen=false`、`autoCheckEnabled=true`；**任何自动请求前必须已调用 `markDisclosureSeen`**。未确认时 `maybeAutoCheck()` 返回 `AutoCheckOutcome.disclosurePending`，不发送请求、不写 `lastCheckedAt/lastAutoCheckAt`。
- `markDisclosureSeen(autoCheckEnabled: true)`（默认）表示用户确认并保持默认勾选开启；用户跳过或取消勾选时必须传 `false`（等效于自动关闭、仍可手动）。只在首次调用生效，之后用 `setAutoCheckEnabled` 切换。
- 手动检查**不受**说明门禁限制（用户主动点击；宿主应在首次启动先展示说明，PRD 要求首个自动请求前出现）。
- 若说明在启动 15 秒之后才确认：`scheduleStartupAutoCheck` 的定时回调此前已因 `disclosurePending` 结束（不会补发）；宿主应在确认后调用一次 `maybeAutoCheck()`（或直接调用，不足 15s 会返回 `tooEarly` 且无副作用；`scheduleStartupAutoCheck` 的原始 Future 已完成，不会自动重排）。

### 自动检查门禁顺序（`maybeAutoCheck`）

依次判断，命中即返回对应 `AutoCheckOutcome`，均不发请求：

1. `disposed`；
2. `disclosurePending`（`disclosureSeen == false`）；
3. `disabled`（`autoCheckEnabled == false`）；
4. `devBuild`（`isDevBuild`：显式标志或版本 dev 标记）；
5. `invalidLocalVersion`（本地版本无法解析）；
6. `tooEarly`（启动 15 秒门禁尚未满足：墙钟未到 15 秒 **且** `scheduleStartupAutoCheck` 的启动定时器尚未正常完成；二者任一满足即永久视为已过，见“时钟回拨”）；
7. `inFlight`（任何检查进行中——手动或自动；自动不会复用/等待，直接跳过）；
8. `alreadyChecked`（本进程已经执行过一次自动请求）；
9. `intervalNotElapsed`（距 `lastAutoCheckAt` 不足 24 小时，含持久化的上次自动检查；**若 `lastAutoCheckAt` 在当前时钟的未来（回拨）则视为间隔已过**，不永久静默）；
10. `rateLimited`（当前处于限流暂停；只影响自动检查）；
11. 以上都不命中 → 发送自动请求，返回 `checked`（`check` 非空；其 `status` 可能是 `failed`/`rateLimited`）。若等待期间被 dispose，则返回 `disposed` 并附带被丢弃的 `check`。

- 自动检查**每进程最多一次**（只有实际发起请求才算；被门禁跳过不消耗）。失败也计入，不自动重试循环（只有单次检查内的最多一次重试）。
- `scheduleStartupAutoCheck()` 在创建后约 15 秒触发一次 `maybeAutoCheck()`；若启动时已超过 15 秒则不再等待；幂等；用注入的 delayer（可取消）。核心不会为被跳过的门禁重新定时；需要时由宿主再次调用 `maybeAutoCheck()`（例如说明确认后）；不要高频重复调用。启动定时器正常完成后 15 秒门禁记入本控制器的粘性状态，即使墙钟被回拨也不会在触发时变成 `tooEarly`。
- 自动检查失败：不弹提示、不改变播放/焦点；记录 `lastAutoCheckFailed`、`lastCheckedAt` 与状态 `failed`/`rateLimited`；下次启动按 24h/限流门禁决定是否再自动检查，用户可手动重试。
- 自动请求（每进程一次）的“一次”在请求**开始**时消耗；即使该请求因 dispose 被丢弃或失败也不会在同进程再试。被门禁跳过不消耗该名额。

### 手动检查（`checkNow`）

- 允许在说明未确认、自动检查关闭、开发构建、本地版本非法时调用（用户主动操作；例如开发构建仍可手动查看状态，但不会提醒）。
- 不受 24 小时间隔与“每进程一次自动检查”限制；**手动请求不写入 `lastAutoCheckAt`、不消耗自动检查次数**。
- 约 30 秒冷却：从上一次手动请求**开始**计时（仅内存，不持久化；重启后不保留）。处于冷却时返回 `requestSent: false`、`skippedReason: cooldown`、`cooldownRemaining`，状态与 `lastCheckedAt` 不变。
- 单请求：任何检查（手动或自动）进行中时，`checkNow()` **直接返回正在进行的同一个 Future**（不新发请求、不改冷却）；进行中的检查结束后再调用才按冷却判断。手动检查期间 `maybeAutoCheck` 返回 `inFlight`。
- **限流暂停不阻止手动检查**：只要手动冷却已过且没有进行中的请求，`checkNow()` 仍会发送请求。若服务器再次返回 403/429，则按新响应头刷新 `rateLimitedUntil` 并显示 `rateLimited`（不重试）；若手动请求成功/得到其他结果，则按新结果更新状态，旧限流暂停在请求开始时清除。手动检查不会修改 `lastAutoCheckFailed`、不会重置自动检查的 24h/每进程一次规则。
- 手动检查**不会**因 `rateLimitedUntil` 未到而被跳过；唯一会跳过的原因是 `cooldown` 或控制器已 `disposed`。
- 时钟回拨：若上次手动请求时间在当前时钟的未来，冷却判定按“已过”处理（不永久阻止手动检查）。
- 复用进行中的检查 Future 不会重置手动冷却起点；一次冷却跳过的调用也不会重置。

### 限流（403 / 429）

- 403/429 一律映射为 `rateLimited`（即使 body 不是 JSON）；不重试。
- 解析响应头（名字大小写不敏感）：
  - `Retry-After`：非负整数秒，或 HTTP-date（支持 IMF-fixdate，如 `Mon, 28 Dec 2026 02:00:45 GMT`；以及 RFC 850、asctime 旧格式，时区 `GMT`/`UTC`）；
  - `x-ratelimit-reset`：Unix epoch 秒（UTC）。
- 两个头都有效时取**较晚**的时刻（同时尊重两者）；只有一个有效用它；都缺失/不可解析 → `now + 60 秒`（`defaultRateLimitPause`）；`Retry-After: 0` 或已过的日期则 `rateLimitedUntil` 为过去/当前，不暂停但本次仍显示 `rateLimited`。
- 暂停期间：**自动检查**返回 `rateLimited` 跳过（不发请求）；**手动检查不受暂停限制**（见“手动检查”），在 30 秒手动冷却后可继续请求，新的 403/429 会刷新 `rateLimitedUntil`/状态。任何实际请求开始时先清空旧的 `rateLimitedUntil`，随后按本次响应设置/保留或清除。暂停结束（`now >= rateLimitedUntil`）后自动检查才会恢复（仍受 24h/每进程一次门禁）。
- `rateLimitedUntil` 是绝对 UTC 时间；系统时钟回拨可能延长自动暂停（自动仍静默），但手动检查始终可用（按自身冷却）且每次新响应会重新校准暂停。
- 不内置镜像、不绕过 TLS、不循环重试；国内网络失败时由宿主/用户通过浏览器打开固定 Releases 页面属于可接受降级。

### 时钟回拨（clock rollback）

定义（task-14，针对 QA U-04）：

- **启动 15 秒门禁**：`scheduleStartupAutoCheck` 的定时器正常完成即把门禁记为粘性已满足；墙钟到达创建 + 15 秒也会记为满足。定时器等待期间或之后墙钟回拨，本次自动检查仍会执行（不会变成 `tooEarly`）。等待时长若因墙钟早于创建时间/差值超过 15 秒，按 15 秒上限计算，不会因回拨等更久。若宿主完全不用 `scheduleStartupAutoCheck`、只反复调用 `maybeAutoCheck`，启动门禁在墙钟重新达到创建 + 15 秒时自然满足（不会永久静默；推荐始终调用 `scheduleStartupAutoCheck`）。
- **24 小时自动间隔**：若持久化的 `lastAutoCheckAt` 在当前时钟的未来（检测到回拨），间隔视为已过，本次启动仍可执行每进程一次的自动检查；仍受限流暂停/单请求约束。
- **手动 30 秒冷却**：若上次手动请求时间在当前时钟的未来，冷却视为已过（允许手动检查，不因回拨被卡住）。
- **限流暂停**：`rateLimitedUntil` 仍按绝对 UTC 时间尊重（不因回拨豁免自动暂停）；手动检查不受暂停限制，且每次新的 403/429 会按新响应重新校准 `rateLimitedUntil`。若时钟长期错误导致自动暂停延长，手动路径始终可用（按冷却）。
- 测试覆盖：`scheduling_test.dart` 的 “clock rollback and robustness” 组（等待期间回拨仍执行、持久化未来时间戳视为已过、手动冷却回拨、时钟抛错、delayer 抛错、监听器抛错、核心 delay 取消）。

### dispose 与在途请求

- `dispose()` 幂等：清空监听器；取消尚未完成的启动 `UpdateDelay`（`SystemUpdateDelayer` 会 `Timer.cancel`）；若 `checking` 为 true 则立即清为 false（可见状态回到上一个结果）；之后禁止新的 `checkNow`/`maybeAutoCheck`/`consumeNotice`。
- 已发出的 HTTP 请求不会被核心中止（核心没有取消令牌，宿主 transport 自行按超时/关闭连接收尾）；但请求完成、抛错或本应触发的重试都不会再写 `state`、不会通知监听器、不会保存 prefs、不会写 `lastNotifiedVersion`。第二次重试在检测到 dispose 后也不会发出。
- `checkNow()` 返回的 Future 仍会完成，其 `result.state` 为 dispose 时的状态快照；`requestSent` 表示是否实际发出过请求；若请求尚未发出则 `skippedReason: disposed`。`maybeAutoCheck()` 若在途被 dispose，则返回 `outcome: disposed` 并附带被丢弃的 `check`。
- 自动请求开始时已写下的 `lastAutoCheckAt` 与“本进程一次”标记**不会**因 dispose 回滚（在途自动检查已经发出，24h 间隔/每进程一次仍按已发生处理）；结果字段不会落地。
- 由于核心对每次尝试有 `.timeout`（默认 8 秒），挂起的 transport 最迟会在超时后结束并被丢弃；`dispose()` 本身不等待在途请求。需要确保已排队保存落盘时，请在 dispose 前或之后 `await flush()`（已排队的保存仍会执行；dispose 之后不再新增保存）。

### 异常与不变量

- **transport 异常**：同步抛错、返回错误 Future、任意 `Exception` 或 `Error` 都会被 `_fetchOnce` 捕获。`TimeoutException`（含核心 `.timeout` 到期）→ `timeout`，其他 → `networkError`，两者各允许一次重试；两次失败后 `failed`，`checking` 必为 false。
- **非 transport 的意外异常**（如宿主 clock 在限流头计算或完成时间处抛错）：由 `_executeCheck` 外层 catch 结算为 `failed/internalError` 并清除 `checking`、清空 `_inFlight`、正常完成 Future。若只是完成时间取不到，检查结果本身仍保留，`lastCheckedAt` 维持原值。
- `_startCheck` 还有 onError 兜底 `_recoverUnexpected`（理论上不可达）：保证 `checking=false`、`failed/internalError`、不把异常抛给宿主。监听器抛错、prefs 抛错均被忽略；delayer 抛错/拒绝使 `scheduleStartupAutoCheck` 返回 `null`（本次不自动检查，手动检查仍可用）。
- 每次实际发送请求的尝试都会向 transport 传入 `requestTimeout` 并由核心 `.timeout` 再保护一次；`retry_rate_limit_test.dart` 用注入的 25ms 超时 + 永不完成的 transport 真实验证两轮超时、失败关闭与迟到 Future 不改状态。

### 开发构建（dev build）

- 开发构建判定 = 宿主 `isDevBuild: true` **或** 版本带 `dev` 标记（判定规则见 `versionHasDevMarker`）。状态 `isDevBuild` 为二者之一。
- 自动检查：`maybeAutoCheck → devBuild`，不发请求；未检查且自动开启时 `status == autoCheckDisabled`；UI 显示“开发构建”。
- 手动检查：正常发请求并按真实结果更新状态（例如 `updateAvailable`），但**永远不产生提醒**（`noticePending == false`、`consumeNotice() == null`、不写 `lastNotifiedVersion`）。
- 非法本地版本：与开发构建分开；自动检查跳过（`invalidLocalVersion`），手动检查发请求后映射为 `failed/invalidLocalVersion`；不崩溃、不提醒。

### 提醒（每版本一次）

- 只有 `updateAvailable`（远端更新、当前平台恰好一个资产、非开发构建）才可能产生提醒。`upToDate`、`currentNewer`、`noRelease`、`noAsset`、`failed`、`rateLimited` 都不产生；当前版本较新绝不提示降级。
- `consumeNotice()`/`takeUpdateNotice()` 在 `lastNotifiedVersion != 当前发布版本` 时返回一个 `UpdateNotice`，并把该版本写入 `lastNotifiedVersion`（持久化）；之后同一版本再次检查成功也不会再返回，直到出现另一个更高版本。
- 提醒内容取自当前 `lastResult == updateAvailable` 的 `release`；如果消费前又进行了会改变状态/清空 release 的检查（例如失败、noAsset、rateLimited），待消费提醒随之消失；宿主应在每次自动/手动检查完成后立即调用 `consumeNotice()`（或根据 `state.noticePending` 触发）。
- `lastNotifiedVersion` 跨重启持久化：消费过 v2.0.0 后，重启/升级后再次发现 v2.0.0 不再提醒；发现 v2.1.0 才提醒一次。升级到 v2.0.0 后若 latest 仍为 v2.0.0，则状态 `upToDate`。
- 提醒只是数据；UI 用不抢焦点、可关闭的 Toast/Snackbar（带“查看”），“查看”进入关于页更新卡；`notice.downloadPageUrl` 永远指向固定 Releases 页。

## 持久化

- 通过 `UpdatePrefsStore.load()/save(String)` 存整份 JSON（`schema: 1`）；控制器自动排队写入（先入先出，最新状态后写）；`save` 抛错会被吞掉，检查/提醒/flush 都不失败。需要确认落盘可在关键操作后 `await controller.flush()`（例如消费提醒后）。
- 已存储字段：`schema`、`localVersionKey`、`disclosureSeen`、`autoCheckEnabled`、`lastCheckedAt`、`lastAutoCheckAt`、`lastAutoCheckFailed`、`rateLimitedUntil`、`lastNotifiedVersion`、`lastResult`、`reason`、`release{version, tagName, assetName, releaseName, notes, publishedAt}`。时间均为 UTC ISO-8601。
- 跨版本重置：若 `localVersionKey`（本地版本的有优先级文本，忽略 build 元数据）与当前控制器不同，则丢弃缓存的 `lastResult/reason/release`（回到 `notChecked`），避免升级后还显示旧“发现新版本”；但**保留** `disclosureSeen`、`autoCheckEnabled`、`lastCheckedAt`、`lastAutoCheckAt`、`lastAutoCheckFailed`、`rateLimitedUntil`、`lastNotifiedVersion`。本地仅 build 元数据变化（如 `1.0.0+1 → 1.0.0+2`）不重置结果。
- **缓存结果必须与当前本地版本一致**（task-14，防损坏/旧数据产生降级提醒）：加载时对保留结果重新校验——`updateAvailable` 要求 `release.version > local` 且有合法 `assetName`；`noAsset` 要求 `release.version > local` 且无 assetName；`currentNewer` 要求 `release.version < local`；`upToDate` 要求 `release.version == local`；本地版本非法也一样视为不一致。不一致则把结果重置为 `notChecked`/reason `none`/release `null`，不会产生提醒；偏好、时间戳与 `lastNotifiedVersion` 保留。旧数据 `updateAvailable` 版本低于/等于当前版本（QA U-11 探针）因此不再提醒。
- 容错：非法 JSON、`schema != 1`、字段类型错误、非法枚举值、非法日期、不可解析或与平台/版本不匹配的 release、`updateAvailable` 却缺有效 `assetName`、上述版本关系不一致等，均按字段忽略/降级；必要时把结果重置为 `notChecked`，绝不抛异常。`load` 抛错视为无记录。`lastResult` 不持久化 `checking`/`autoCheckDisabled`（读到时重置为 `notChecked`）。非 release 类结果（`failed`/`noRelease`/`rateLimited`）可无 release 持久化，`reason` 原样保留。
- 每版本一次语义不受影响：有效 `lastResult == updateAvailable` 的持久化结果若 `lastNotifiedVersion` 等于其版本，加载后 `consumeNotice()` 仍返回 `null`；未通知过则最多返回一次；旧标记（更小版本）不压制新版本。
- `localVersionKey` 为 SemVer 的优先级文本（例如 `1.2.3` 或 `1.2.3-rc.1`，不含 build）；非法本地版本用原始 trim 文本。

## 在 PRD 缺失处采用的决策

1. **先比较版本、后校验资产**：只有远端版本更高时才匹配资产；同版/当前更高不因缺资产报 `noAsset`。
2. **draft/prerelease → `noRelease`**（不是 `failed`）；在 tag 校验之前判定。
3. **非法 tag → `failed/invalidTag`**；发布 tag 严格要求 `vMAJOR.MINOR.PATCH`，本地版本才允许预发布/build。
4. **`SHA256SUMS.txt` 不在客户端匹配/校验**：它是发布契约的必需资产，但本核心只按平台资产精确匹配、不下载，因此不检查它是否存在；缺失它的稳定版在本核心看来仍可能是 `updateAvailable`，发布流水线/发布检查表必须拦住（见限制）。
5. **403/429 一律视为限流**，即使无 `Retry-After`/`x-ratelimit-reset` 或 body 非 JSON；默认暂停 60 秒；两个头同时有效取较晚者；`Retry-After: 0`/过去时间不暂停。**限流暂停只约束自动检查**；手动检查按自身 30 秒冷却仍可发起，新的 403/429 会刷新 `rateLimitedUntil`/状态（QA U-02 按 PRD 原文裁定）。
6. **5xx 仅指 500–599**；408 等其他状态归 `unexpectedHttpStatus`，不重试。transport 抛出的任何非 `TimeoutException` 异常都按 `networkError` 并允许一次重试。
7. **重试无退避**（首次失败后立即再试一次），总尝试次数 2；默认单次超时 8 秒，总耗时上限约 2×8 秒。`requestTimeout` 可被测试注入更短值以真实覆盖核心 `.timeout` 路径；生产应由宿主使用默认值。
8. **手动冷却从请求开始计时**，仅内存；手动请求不写 `lastAutoCheckAt`、不消耗自动检查的每进程一次；复用进行中的 Future 不重置冷却；**限流暂停不是跳过手动检查的理由**；时钟回拨（上次手动时间在未来）时冷却视为已过。
9. **手动检查支持在说明确认前调用**（用户主动点击），自动检查绝不在说明前调用。
10. **`markDisclosureSeen` 只在首次生效**，之后用 `setAutoCheckEnabled`；默认 `autoCheckEnabled=true`。
11. **`lastAutoCheckFailed` 包含 `rateLimited`**（PRD“上次自动检查未成功”）；由下一次自动检查是否成功重置；手动检查不改变它。
12. **`lastAutoCheckAt` 记请求开始时间**（失败也算，dispose 不回滚）；`lastCheckedAt` 记请求完成时间；被门禁/冷却/限流暂停（仅自动）跳过或 dispose 的调用不更新它们；完成时时钟抛错则保留原值。
13. **提醒只在当前结果为 `updateAvailable` 时可消费**；消费才写 `lastNotifiedVersion`；开发构建永不提醒；当前较新永不提醒。
14. **开发构建不发自动请求**；手动检查仍执行并可显示真实状态，但不提醒。
15. **`autoCheckDisabled` 状态只在尚无检查结果时派生显示**；已有结果后状态显示结果本身，`autoCheckEnabled`/`autoCheckDisabled` 字段仍可供详情文案使用。
16. **非 JSON 兼容性**：JSON 的 `assets` 缺失按空列表处理（远端更新时得到 `noAsset`）；`assets` 不是数组按 `invalidJson/failed`；`draft`/`prerelease` 非 `true` 按 false。
17. **超长说明/标题**按 Unicode 码点截断（含省略号，长度 ≤ 上限），避免截断代理对；不解析任何标记或链接。
18. **HTTP-date** 支持 IMF-fixdate、RFC 850（两位年份 70–99→19xx、00–69→20xx）和 asctime，均按 UTC；星期几不参与校验。
19. **构建后元数据/版本显示**：未提供 `UpdateStatus` 文案，文案由 UI 层按 PRD/原型实现；本核心只提供状态、原因、纯文本说明与固定下载页。
20. **（task-14）`UpdateDelayer` 改为可取消**：`delay(Duration)` 返回 `UpdateDelay { done, cancel }`；默认 `SystemUpdateDelayer` 使用 `Timer`；`dispose()` 取消尚未完成的启动等待，Future 以 `null` 完成。这是相对首版（返回 `Future<void>`）的破坏性 API 变更（当时尚无应用依赖）。
21. **（task-14）dispose 语义**：清监听器/取消启动定时/清可见 `checking`；在途 transport 不中止但其完成、错误与后续重试都不再写状态、通知或持久化；`checkNow` Future 仍完成并携带 dispose 时状态快照；`maybeAutoCheck` 给出 `disposed`。
22. **（task-14）时钟回拨策略**：启动 15 秒门禁由定时器完成或墙钟到达任一生效且粘性；未来的 `lastAutoCheckAt` 视为间隔已过；未来的手动时间视为冷却已过；`rateLimitedUntil` 仍按绝对时间尊重（手动不受限）。
23. **（task-14）异常不变量**：transport 所有异常归 `timeout`/`networkError` 并最多重试一次；处理中意外异常归 `failed/internalError`；任何路径都清除 `checking`；宿主时钟在完成时间抛错时保留结果并保留原 `lastCheckedAt`。
24. **（task-14）持久化一致性校验**：加载时按当前本地版本复核 `updateAvailable/noAsset/currentNewer/upToDate` 的版本关系与 asset 状态；不一致重置 `notChecked`，不产生降级/陈旧提醒，保留每版本一次标记。
25. **（task-14）重定向**：宿主 transport 必须关闭跟随或校验最终 URI 仍为固定 API URL；核心只把非 200（含 3xx）判为 `failed/unexpectedHttpStatus`，不跟随 `Location`。
26. **（task-14）408 与其他 4xx**：不重试，统一 `failed/unexpectedHttpStatus`；仅 5xx 与 transport 超时/异常可重试一次。

## 限制与后续接入建议

- **不含 HTTP 实现**：宿主 transport 必须使用 HTTPS、只访问 `UpdatePolicy.apiUrl`、**关闭 HTTP 重定向跟随**（或校验最终 URI 仍为固定 API URL）、设置 GitHub 可接受的 `User-Agent`（应用名/版本/平台）、不发送凭据/Cookie、按传入的超时（默认 8 秒）收尾并尽量中止底层请求（核心的 `.timeout` 只是防御，且不会中止底层 socket）；若宿主丢弃响应头，限流会退化为默认 60 秒暂停。不跟随 API 响应里的任意下载 URL；不使用镜像。两类关键要求（关闭重定向、不读取任意 URL）必须在 UI/宿主接入 code review 中检查。
- **不含 UI/文案/焦点与 Toast**：宿主负责关于页更新卡、首次说明弹窗、不抢焦点的 Toast（每版本一次，由 `consumeNotice` 驱动）、读屏/焦点返回、Esc/返回。开发构建由宿主用 `isDevBuild` 显示“开发构建”。下载按钮必须打开固定 `UpdatePolicy.releasesPageUrl`，不自动下载/安装，不申请 Android `REQUEST_INSTALL_PACKAGES`，不内嵌 WebView。
- **版本号由宿主注入**：本包不读 `pubspec.yaml`/包信息，不注入构建号或版本文件；Windows 文件版本、Android `versionName/versionCode` 由发布流水线保证。
- **不校验 SHA256SUMS / 不做应用内下载**：本期只打开浏览器 Releases 页。若未来做应用内下载，需另行设计显式点击、HTTPS、SHA-256 校验、系统安装器；Windows 还需代码签名与可信更新链，不能只凭仓库账号发布。
- **不实现 prefs**：宿主用 `UpdatePrefsStore` 接入；保存在写入时可能丢失（best-effort）。若消费提醒后未成功落盘，重启可能再次提醒同一版本（仍最多一次/每次消费）；关键操作后 `await flush()` 可降低风险。
- **不会自动重排被门禁跳过的自动检查**：没有后台定时器循环；说明在 15 秒后才确认、限流暂停结束后想补一次检查，都需要宿主在适当 UI 时机调用 `maybeAutoCheck()`。一次启动最多一次自动请求，跨进程由 24h 间隔与限流暂停约束。
- **提醒时效**：提醒绑定当前 `updateAvailable` 结果；消费前的失败/无资产/限流检查会让提醒消失（不会带病提示）。建议检查完成即调用 `consumeNotice()`。
- **未做真实网络验证**：本任务测试全部使用注入 transport（假响应/异常/限流头）；未访问 GitHub 真实 API，未验证真实 403/429 头、代理/公司网络、真实 `latest` 响应。发布前按 01 §6.4/02 S5-04 用 mock/测试仓库覆盖全部状态，并在发布后 24 小时内用真实 `latest` 记录为观察项。
- **平台范围**：只建模 Windows x64 与 Android 通用 APK；其他平台/架构（arm64 单独 APK、.msi、portable）按 `noAsset` 处理，如需支持必须扩展发布契约与 `UpdatePlatform`。
- **同步/并发**：控制器面向单 isolate；监听器在状态变更时同步调用（抛错被忽略），不要在监听器里做耗时操作；异步保存按序排队。`loadPersisted()` 应在使用前调用一次（`open` 已做）。
- **纯文本边界**：清理 C0/C1/DEL 控制字符，但不专门处理 Unicode 双向控制符/零宽字符；不解析 HTML/Markdown。UI 必须按纯文本渲染且不要把说明里的 URL 变成可点击链接（唯一可点击的下载入口是 `notice.downloadPageUrl`）。
- **时间源**：注入时钟需与注入 delayer 配合（测试中手动推进；回拨测试会故意制造不一致）；生产用系统 UTC 时钟 + `SystemUpdateDelayer`（`Timer`）。系统休眠后定时器可能延后完成，仍满足至少 15 秒。启动门禁在定时器完成后即粘性满足，防止墙钟回拨导致丢失检查。
- **dispose 不中止在途 HTTP**：宿主 transport 不会被强制取消；核心仅保证其完成后不写状态/不保存/不通知，且不再发起后续重试。已发出请求最迟在核心超时后收尾。已排队的 prefs 保存仍会执行；dispose 之后不再新增保存。
- **时钟回拨边界**：启动 15 秒门禁依赖 `scheduleStartupAutoCheck` 的定时器或墙钟到点；若宿主只用 `maybeAutoCheck` 轮询且墙钟长期停在起点之前，则要等墙钟恢复后才满足（推荐始终调用 `scheduleStartupAutoCheck`）。限流暂停 `rateLimitedUntil` 是绝对 UTC 时间，回拨会延长自动暂停（手动始终不受限）。
- **未提供独立“上次自动检查完成时间”（QA U-07 未在本次实现）**：`lastCheckedAt` 是任意实际请求（手动/自动）的完成时间，`lastAutoCheckAt` 是自动请求的开始时间；`lastAutoCheckFailed` 不会因手动成功而清除。UI 展示“上次自动检查未成功”时应避免把 `lastCheckedAt` 说成自动失败时间（可同时显示 `lastAutoCheckAt` 或由 PRD/UI 明确口径）。
- **手动 30 秒冷却不持久化（QA U-08 未在本次实现）**：重启/新 controller 会清零手动冷却；跨重启的请求频率仍受 GitHub 未认证限额与自动 24h 间隔约束。需要严格跨重启冷却时应扩展 schema 并处理时钟回拨（本次未做）。
- **提醒绑定当前结果（QA U-09 保持现状）**：提醒只在当前 `lastResult == updateAvailable` 时可消费；在 `checking` 阶段旧结果的 `noticePending` 仍可能为 true，失败/noAsset/限流/同版结果会清空待消费提醒。宿主应在每次 `await checkNow()/maybeAutoCheck()` 后立即 `consumeNotice()`，并避免把 `checking` 中的旧提醒当新发现展示。
- **SemVer 整数范围（QA U-12）**：`MAJOR/MINOR/PATCH` 限于 64 位有符号 `int`；超长数字串会被判非法，未改为 BigInt（预发布数字标识符已用 BigInt 比较）。
- **未做项（QA U-03/U-13）**：本任务只修订 `packages/pm_update` 与文档/证据，**未**新增 S5-03 发布流水线（资产命名/版本注入/SHA256SUMS 断言）也**未**把本包加入 `.github/workflows/ci.yml`；这些由发布角色/lead 在后续任务处理。README 的资产契约是唯一规范，流水线必须与之对齐（资产名不带 `v`）。

## 修订记录（2026-12-28 QA 修订，task-14）

依据独立 QA `docs/evidence/2026-12-28-p3-prep-qa.md`（对象 1：0 P0 / 0 P1 / 3 P2 / 10 P3）中与 `pm_update` 相关的 P2 与高价值 P3 修订；证据见 `docs/evidence/2026-12-28-pc2-update-core-fixes.md`。

### 行为/API 变更（相对 2026-12-28 首版）

1. **U-02（P2）限流只暂停自动检查**：`checkNow()` 不再因 `rateLimitedUntil` 未到而跳过；手动检查只受 30 秒冷却/单请求/dispose 约束。若手动请求再次收到 403/429，仍按响应头刷新 `rateLimitedUntil` 并显示 `rateLimited`。`CheckSkipReason.rateLimited` 已移除。
2. **U-01（P2）宿主 transport 必须关闭重定向**：README 参考实现设置 `request.followRedirects = false`，接口文档与“硬性要求”写明只允许固定 HTTPS API URL、最终 URI 必须校验（若客户端不能关闭跟随）。核心对 3xx 只判 `failed/unexpectedHttpStatus`。
3. **U-05（P3）dispose 真正取消启动定时**：`UpdateDelayer.delay` 改为返回可取消的 `UpdateDelay`（**破坏性 API 变更**：旧版 `Future<void> delay(Duration)` 不再兼容）；`SystemUpdateDelayer` 使用 `Timer`；`dispose()` 取消等待并让 `scheduleStartupAutoCheck` 的 Future 以 `null` 完成。dispose 清可见 `checking`、清监听器；**在途请求的完成/错误/后续重试不写状态、不通知、不持久化**；`checkNow` Future 仍以 dispose 时状态快照完成，`maybeAutoCheck` 返回 `disposed`。
4. **U-06（P3）异常不变量**：新增 `UpdateReason.internalError`；`_executeCheck` 外层 catch + `_settleCheck`/`_recoverUnexpected` 保证任意异常都清 `checking`、完成 Future；另有注入的 `requestTimeout`（默认仍 8 秒，仅测试建议缩短）让真实 `.timeout` 路径可测。
5. **U-04（P3）时钟回拨**：启动门禁在 `scheduleStartupAutoCheck` 定时器完成后粘性满足（回拨不丢失）；未来的 `lastAutoCheckAt` 视为 24h 间隔已过；未来的手动时间视为冷却已过；`rateLimitedUntil` 仍按绝对时间暂停自动检查（手动可用）。
6. **U-11（P3）持久化一致性**：加载时按当前本地版本重新校验 `updateAvailable/noAsset/currentNewer/upToDate` 的版本关系/asset；不一致重置 `notChecked`，不产生降级/陈旧提醒；`lastNotifiedVersion` 保留，每版本一次语义不变。
7. **U-10（P3）测试补强**：真实核心超时（挂起 transport + 25ms 注入）、408 不重试、dispose 取消定时与在途丢弃、dispose 监听器清空、监听器抛错、delayer 抛错、时钟回拨、完成时钟抛错、internalError、持久化版本关系/损坏 updateAvailable、`SystemUpdateDelayer` 取消等。测试 **110→126**；README/证据同步更新。

### 未在本次修订中改变/实现（明确保留为限制或待后续任务）

- **U-03** 发布流水线/资产命名校验：未新增 release workflow；README 资产契约仍是唯一规范，S5-03 必须对齐（资产名不带 `v`）。
- **U-07** 未新增 `lastAutoCheckFinishedAt`；`lastCheckedAt` 仍是任意检查完成时间，`lastAutoCheckFailed` 手动不改变。
- **U-08** 手动 30 秒冷却仍仅内存，不跨重启持久化。
- **U-09** 提醒仍绑定当前 `updateAvailable` 结果；`checking` 期间旧结果的 `noticePending` 仍可能为 true，宿主应在检查完成后立刻 `consumeNotice()`。
- **U-12** SemVer `MAJOR/MINOR/PATCH` 仍为 64 位 `int`（超范围非法），未改 BigInt。
- **U-13** 未修改 `.github/workflows/ci.yml`；把 `packages/pm_update`（format/analyze/test）纳入 CI 由 lead/后续任务处理。
- 仍不包含：HTTP 实现、UI/文案、prefs 实现、版本注入、SHA256SUMS 校验、下载/安装；未做真实 GitHub 网络验证（全部假 transport）。

## 测试

在 `packages/pm_update` 下（中文路径工作目录可先加载 `scripts/env.ps1`）：

```powershell
dart format --set-exit-if-changed .
dart analyze
dart test
```

当前结果（task-14 修订后）：format 0 改动、analyze 0 issue、**126 tests passed**。分布：

| 文件 | 用例数 | 覆盖 |
| --- | --- | --- |
| `test/semver_test.dart` | 16 | 解析/拒绝非法版本/预发布与 build 比较/发布 tag/dev 标记 |
| `test/release_asset_test.dart` | 8 | 固定 URL 与策略常量、Windows/Android 资产名、缺失/重复/大小写/版本错配 |
| `test/release_mapping_test.dart` | 26 | 成功/相等/当前较新、404/draft/prerelease、全部非法 tag、缺资产/重复资产/错误平台、非法 JSON、说明清理/截断、远端 URL 忽略、非法本地版本、派生状态与 checking |
| `test/retry_rate_limit_test.dart` | 20 | 真实核心 `.timeout`（注入 25ms 超时 + 挂起 transport，两轮失败、迟到 Future 不改状态）、非正值 `requestTimeout` 拒绝、单次重试（超时/异常/5xx）、404/4xx（含 408）不重试、Retry-After 秒与 HTTP-date（3 种格式）、x-ratelimit-reset、双头取较晚、默认 60s、Retry-After 0、限流只暂停自动检查（手动冷却后仍可请求、再次 403 刷新暂停与状态）、自动失败记录 |
| `test/scheduling_test.dart` | 33 | 初始状态、说明门禁、自动关闭、15s 门禁、每进程一次、跨进程 24h、失败自动检查、限流暂停自动检查、`scheduleStartupAutoCheck`、30s 冷却、单请求/复用 Future、dispose（取消启动定时、在途手动/自动完成不写状态/不保存/不通知、disposed 结果）、时钟回拨（启动定时、未来 `lastAutoCheckAt`、手动冷却）、监听器/Delayer 抛错、完成时钟抛错、处理异常 internalError、默认 delayer 取消 |
| `test/notice_dev_test.dart` | 10 | 每版本一次提醒、`takeUpdateNotice`、自动发现提醒、非更新结果不提醒、不提示降级、开发构建（标志/dev 标记/手动检查不提醒） |
| `test/persistence_test.dart` | 13 | JSON 往返、自动失败/限流暂停持久化、本地版本变化重置、build 变化不重置、损坏数据容错、load/save 失败不破坏检查、损坏/旧 `updateAvailable` 版本低于/等于当前不提醒、有效 `updateAvailable` 保持每版本一次、缓存结果与本地版本一致性校验 |
| **合计** | **126** | |

测试辅助实现位于 `test/support/fakes.dart`（假 transport/时钟/延迟器/prefs 与响应夹具）。
