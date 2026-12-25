# 主会话复核：Android 构建与骨架探针（2026-12-25）

> 执行/复核：`lead` 与 `android-dev`、`qa-reviewer`｜基线 `9c6e172`｜本轮非通过封存 tag `s0-partial-2026-12-25`｜**无 Android 真机（adb 列表为空）**

## 最终状态

- debug APK 构建成功（仅 arm64-v8a），Flutter/Kotlin 静态分析、Dart 单测与 Kotlin JVM 单测通过；APK 清单、签名、16KB zip/ELF 对齐经复核。
- **S0-05 不通过**：无设备安装、无真机出声/通知/锁屏/媒体键/后台/权限弹窗验证；release 清单/签名未构建验证。

## 测试与构建结果

- `flutter analyze --no-pub`：`plugins/android_media`、`apps/app`、`apps/pc` 均 exit 0、No issues found（主会话独立复跑）。
- `flutter test --no-pub`：plugin 3 个 Dart 测试（快照解析）通过；app 1 个 widget test 通过（无插件环境不崩溃、不声称已连接 PC）。
- `gradlew :android_media:testDebugUnitTest --console=plain`（在 `apps/app/android`；clean 后复测）：BUILD SUCCESSFUL；**12 tests / 0 failures / 0 errors**：`LocalInputTest` 8 + `ControllerAccessTest` 4。XML 位于 `apps/app/build/android_media/test-results/testDebugUnitTest/`；最终日志 `D:\toolchains\cache\logs\android-media-unit-tests-final-clean.log`（12,268 B，SHA-256 `980A36BF19B38A6DA1665A34C045D853B530F173E0B020513E8B53C22B2626A8`）。
- 最终构建：`flutter clean` → `flutter pub get` → `flutter build apk --debug --target-platform android-arm64` → **exit 0**，Gradle `assembleDebug` 21.0 s。外部日志 `D:\toolchains\cache\logs\android-debug-build-final-clean.log`（256 B，SHA-256 `6E1E00BD6199B53EB8DE8388DF4D1FAA6557C93707CD2B294112E385E588397D`）。
- 构建历史：前 4 次因 AGP 非 ASCII 路径检查、Kotlin `MediaController.Listener` 类型误用及慢依赖下载失败/中止；最终改为 `--target-platform android-arm64`、D 盘缓存/镜像重试后成功。多次代码改动后的增量构建产物达 114,482,512 B；`flutter clean` 后降为 89.9 MB，干净 clone 独立构建同为 89.9 MB。判定 **114.5 MB 是脏增量产物，采用 clean 构建**（详见下节）。

## 最终 APK 事实（aapt2 / apksigner / zipalign / llvm-readelf）

- 文件：`apps/app/build/app/outputs/flutter-apk/app-debug.apk`（gitignored，未入库）。
- 大小 **89,887,492 B**；SHA-256 **`1DA52F942BCF6664791E44CA5D356CAA8063943CA50659943686A88C341DA6B1`**；产出时间 2026-12-25 11:13:43 +08:00。
- 包名 `com.personalmusic.personal_music`，versionCode 1，versionName 0.1.0；`minSdkVersion=26`、`targetSdkVersion=36`、`compileSdkVersion=36`。
- `native-code: 'arm64-v8a'`；仅 `lib/arm64-v8a/libflutter.so` 与 `lib/arm64-v8a/libVkLayer_khronos_validation.so` 两个 `.so`。
- 权限：项目声明 INTERNET、POST_NOTIFICATIONS、FOREGROUND_SERVICE、FOREGROUND_SERVICE_MEDIA_PLAYBACK、READ_MEDIA_AUDIO、READ_EXTERNAL_STORAGE(maxSdk 32) 均在；依赖库合并 ACCESS_NETWORK_STATE、WAKE_LOCK 与 AndroidX 动态接收器权限；无相机/定位/MANAGE_EXTERNAL_STORAGE。
- `PlaybackService`：`exported=true`、`foregroundServiceType=0x2(mediaPlayback)`、intent-filter `androidx.media3.session.MediaSessionService`。新增 `MediaSession.Callback.onConnect`：只允许本 App 控制器或 `ControllerInfo.isTrusted` 的控制器，其它非可信第三方 `reject()`；纯判定 `ControllerAccess` 有 4 个 JVM 单测。**真机上系统控制器/第三方绑定行为未验证**。
- 签名：v2 scheme 通过（`CN=Android Debug` debug 证书；非发布签名）；`zipalign -c -P 16 4` exit 0；两个 `.so` 的 LOAD 段 align 均为 `0x10000`（16KB）。**当前 debug APK 的 16KB 对齐已核验；未来 NDK/FFmpeg 扩展后的包仍须重验**。
- 明文：debug 合并清单 `usesCleartextTraffic=true`；release 清单 `false`（未构建）。按用户私网 IP/CIDR 动态放行仍未实现、待所有者裁决。

## QA 触发的修复（2026-12-25）

- 控制器连接：`PlaybackService` 不再无条件接受所有 controller；新增 `ControllerAccess.kt` 与 4 个单测，服务保持 exported=true 供系统发现。
- 通知权限状态：`MainActivity` 区分 `notRequested`/`denied`/`granted`/`notRequired`（请求过与否写入 SharedPreferences）；页面显示“尚未请求”。
- 生命周期：Activity/引擎销毁时挂起的权限请求以错误结束；`AndroidMediaPlugin.releaseController` 清空 pending callbacks 时逐一以 null 结束，避免 Dart Future 永久悬挂（真机路径未验证）。
- 构建内存/CI：`gradle.properties` 从 `-Xmx8G` 调到 `-Xmx4G -XX:MaxMetaspaceSize=1G`；CI 增补 app widget test、Kotlin 12 tests、licenses、NDK 28.2 显式安装及 APK 清单/对齐/签名校验。**CI 仍未在远端执行**。

## 干净 clone 复核（commit `de80aaf`）

- 在 `D:\toolchains\cache\clean-checkout-final-de80aaf` 克隆提交 `de80aaf`（不含 ignored 的 gradlew/local.properties/build 等），使用 `scripts/env.ps1` 和新缓存目录。
- `dart` 两包：pm_contract 14 + pc_core 89 = 103 tests 通过、analyze 0 issue；Rust：fmt/clippy/40 tests 通过；Flutter：plugin 3 + app 1 tests、三处 analyze 通过，Kotlin 12 tests 通过。
- `gradlew` 在 clone 中初始不存在，`flutter build apk --debug --target-platform android-arm64` 由 Flutter 工具再生 wrapper 并成功（27.3 s）；这验证了仓库不追踪 wrapper 也能构建，也说明 CI 的 Kotlin 测试步骤必须位于构建之后（当前 CI 已如此）。
- clone 产物：89,887,616 B，SHA-256 `9BA5F9DDB71C910938ADD25DF5D83882D9E077F821AB6B62779F679879F69B49`。与 workspace clean 构建字节不同（debug APK 受路径/时间等影响），大小与清单/测试一致；**不宣称 debug APK 哈希可复现**。

## 环境绕行/资产版本

- 工具链：Flutter 3.50.4 / Dart 3.14.4、JDK 17.0.21.1+2、Android SDK platform 36 / build-tools 36.0.0 / platform-tools 37.0.3、Gradle 9.5.0、AGP 9.3.1、Kotlin 2.4.20、Media3 1.11.2、NDK 28.2.13676358（Flutter 构建自动安装，源码不使用）。
- 仓库路径含中文，`apps/app/android/gradle.properties` 设 `android.overridePathCheck=true`（AGP 实验性路径兼容开关，不改变产物逻辑）；最终用 `-Xmx4G` 重建成功。
- Gradle 官方 distributionUrl 保持官方；本机仅在 D 盘 wrapper 缓存预置腾讯镜像分发包，并在 D 盘 init.d 用阿里云 Maven 镜像重试。CI 使用官方源。
- 早期 NDK 安装/镜像脚本/构建日志均在 D 盘缓存，不入库、不属于产品依赖。

## 未验证（不得写成通过）

- **无真机**：APK 未安装；真实出声、通知栏/锁屏/媒体键、蓝牙/线控/耳机拔出、后台/熄屏 5 分钟、Activity 重建/服务存活、通知权限允许/拒绝弹窗、Android 14+ 前台服务媒体播放、控制器 allowlist 的实际系统行为均未验证。
- release 构建、release 签名/S5 发布签名、明文 release 策略未验证；默认三 ABI 全量构建未做（仅 arm64 单 ABI debug）。
- `content://` 与本机存储运行时权限未验证（S0 页面不申请 READ_MEDIA_AUDIO；真机本地文件测试需应用可读目录或手动授权）。
- 未接 LAN 客户端；Android 端到端配对/流式/后台不受本轮构建证据覆盖。
