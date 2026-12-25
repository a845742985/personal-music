# personal-music · Android S0 探针（apps/app）

本目录是 personal-music 的 Android 最小 Flutter 壳，用于 S0-03/S0-05：验证本机文件经
`MediaSessionService` + ExoPlayer 播放的最小链路，并检查能否在本机构建 debug APK。

**状态：debug APK 可构建（仅 arm64-v8a，本机验证）；未在真机运行过任何播放/通知/后台场景。本轮 S0 未通过，本目录不代表 S0-05 验收完成。**

## 结构

- `lib/main.dart`、`lib/playback_probe_page.dart`：最小探针页（通知权限状态、输入本机文件路径、播放/暂停、seek、只读服务快照）。
  不展示 PC 曲库/歌单，也不假装已连接 PC。
- `android/app/src/main/AndroidManifest.xml`：权限与 `PlaybackService` 服务声明。
- `android/app/src/main/kotlin/com/personalmusic/personal_music/MainActivity.kt`：Android 13+ 请求 `POST_NOTIFICATIONS` 并向页面报告 `notRequired`/`notRequested`/`granted`/`denied`；Activity/engine 销毁时以错误结束挂起请求。
- `android/app/src/debug/AndroidManifest.xml`：仅 debug 显式 `usesCleartextTraffic="true"`。
- `android/app/src/release/AndroidManifest.xml`：release 显式 `usesCleartextTraffic="false"`（未构建验证）。
- 播放真源在本地插件 `../../plugins/android_media`（`PlaybackService` 内的 ExoPlayer + MediaSession）。

## 版本（本机实测）

| 项 | 版本 / 路径 |
| --- | --- |
| Flutter / Dart | 3.50.4（stable，rev fd84ba6db8）/ 3.14.4 |
| Gradle | 9.5.0（wrapper，官方 distributionUrl，缓存预置在 D 盘） |
| AGP / Kotlin | 9.3.1 / 2.4.20 |
| JDK | 17.0.21.1+2（Microsoft OpenJDK，`D:\toolchains\jdk17\jdk-17.0.21.1+2`） |
| Android SDK | `D:\toolchains\android-sdk`，platform android-36、build-tools 36.0.0 |
| compileSdk / minSdk / targetSdk | 36 / 26 / 36 |
| Media3 | 1.11.2（`media3-exoplayer`、`media3-session`；1.12.0 仍是 rc，未采用） |
| NDK | 28.2.13676358（见下方说明） |

## 权限与服务声明

`AndroidManifest.xml` 声明：`INTERNET`、`POST_NOTIFICATIONS`、`FOREGROUND_SERVICE`、
`FOREGROUND_SERVICE_MEDIA_PLAYBACK`、`READ_MEDIA_AUDIO`、`READ_EXTERNAL_STORAGE`（`maxSdkVersion=32`）。
不声明相机、定位、`MANAGE_EXTERNAL_STORAGE` 等无关权限。

`PlaybackService`（`com.personalmusic.android_media.PlaybackService`）：
`android:exported="true"`、`android:foregroundServiceType="mediaPlayback"`，
intent-filter 为 `androidx.media3.session.MediaSessionService`。通知、前台服务与 MediaSession 由 Media3 默认实现管理。
为保留系统媒体/通知集成同时限制第三方控制，`PlaybackService` 设置 `MediaSession.Callback.onConnect`：仅本 App 包名或 `ControllerInfo.isTrusted` 的控制器可连接，其他非可信第三方控制器被 `reject()`；判定逻辑抽到纯 Kotlin `ControllerAccess` 并有 4 个 JVM 单测。系统控制器在真机上是否全部被标记为 trusted 仍需实测。

运行时只请求 `POST_NOTIFICATIONS`（仅 API 33+，由 MainActivity 发起，页面显示 尚未请求/已允许/已拒绝/无需申请；请求过与否记录在 SharedPreferences）。
`READ_MEDIA_AUDIO`/`READ_EXTERNAL_STORAGE` 已声明但 S0 页面**未**请求；真机手工验证本机播放时请用应用可读目录
（如 `/sdcard/Android/data/com.personalmusic.personal_music/files/…`），或在系统设置中手动授权音频读取。

合并后的 debug 清单/APK 实测（`aapt2 dump badging` 与 `aapt2 dump xmltree`）：
- `minSdkVersion:'26'`、`targetSdkVersion:'36'`、`compileSdkVersion='36'`；
- 上述 6 项权限均在；依赖库另合并进 `ACCESS_NETWORK_STATE`、`WAKE_LOCK`、
  `com.personalmusic.personal_music.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`（来自 Media3/AndroidX，未请求相机/存储管理等权限）；
- `usesCleartextTraffic=true`；`PlaybackService` 的 `foregroundServiceType=0x2` 与 `MediaSessionService` intent-filter 存在；
- `native-code: 'arm64-v8a'`。

## 明文 HTTP 策略（待解决问题）

- debug：`src/debug/AndroidManifest.xml` 显式 `usesCleartextTraffic="true"`（实测已合并进 debug APK）。
- release：`src/release/AndroidManifest.xml` 显式 `usesCleartextTraffic="false"`；**未构建 release 验证**。
- 待解决：S0-06/S3 需要 release 访问局域网 PC 的明文 HTTP，但 Android networkSecurityConfig 不能按私网 CIDR 动态限定。
  在给出按 IP/配置动态放行的方案前，release 不应全局放开明文。

## 实际执行的命令与结果（2026-12-25）

环境变量（命令前设置）：`ANDROID_HOME=D:\toolchains\android-sdk`、`JAVA_HOME=D:\toolchains\jdk17\jdk-17.0.21.1+2`、
`GRADLE_USER_HOME=D:\toolchains\cache\gradle`、`PUB_CACHE=D:\toolchains\cache\pub`、`ANDROID_USER_HOME=D:\toolchains\android-user`。

| 命令 | 结果 | 日志/证据 |
| --- | --- | --- |
| `flutter pub get` | exit 0；`.flutter-plugins-dependencies` 含本地插件 `android_media` | — |
| `flutter analyze --no-pub`（apps/app） | exit 0，No issues found | — |
| `flutter analyze --no-pub plugins/android_media` | exit 0，No issues found | — |
| `flutter analyze --no-pub apps/pc` | exit 0，No issues found | — |
| `flutter test --no-pub`（apps/app） | exit 0，1 个 widget test 通过（无插件环境不崩溃、不声称已连接 PC） | — |
| `flutter test --no-pub`（plugins/android_media） | exit 0，3 个快照解析单测通过 | — |
| `gradlew :android_media:testDebugUnitTest`（在 `apps/app/android`；clean 后复测） | BUILD SUCCESSFUL；**12 tests / 0 failures / 0 errors**（`LocalInputTest` 8 + `ControllerAccessTest` 4） | `apps/app/build/android_media/test-results/testDebugUnitTest/`；日志 `D:\toolchains\cache\logs\android-media-unit-tests-final-clean.log`（SHA-256 `980A36BF19B38A6DA1665A34C045D853B530F173E0B020513E8B53C22B2626A8`） |
| `flutter build apk --debug`（第 1 次） | **exit 1**：AGP 拒绝非 ASCII 项目路径 `E:\AI内容\…` | `D:\toolchains\cache\logs\android-debug-build-1.log` |
| 同上（第 2 次，加 `android.overridePathCheck=true`） | **exit 1**：`android_media` Kotlin 编译错误（误把 `MediaController.Listener` 传给 `Player.Listener` 的 `addListener`）；期间 Flutter 自动下载 NDK 28.2.13676358 | `D:\toolchains\cache\logs\android-debug-build-2.log` |
| 同上（第 3 次，修复 listener 后） | 运行约 10 分钟被终止：Gradle 卡在依赖下载（Maven Central/Cloudflare 线路），无新缓存写入 | 未得到日志文件（当时 Tee 未落盘）；daemon 日志 `D:\toolchains\cache\gradle\daemon\9.5.0\` |
| 同上（第 4 次，加 D 盘镜像 init 脚本） | 已下载 `arm64_v8a_debug` 182MB、`x86_64_debug` 116MB 等；为避免继续下载多余 ABI，运行约 8 分钟后终止 | `D:\toolchains\cache\logs\android-debug-build-4.log` |
| **`flutter build apk --debug --target-platform android-arm64`（第 5 次）** | **exit 0**，Gradle 48.4s，产出 `build/app/outputs/flutter-apk/app-debug.apk` | `D:\toolchains\cache\logs\android-debug-build-5-arm64.log` |
| 同上（第 6 次，首次构建的增量复核） | **exit 0**，Gradle 5.3s，当时 APK 大小与 SHA-256 不变 | `D:\toolchains\cache\logs\android-debug-build-6-arm64-final.log` |
| 多次改动后的增量构建（非规范产物） | exit 0，但 APK 达 114,482,512 B；`flutter clean` 后为 89.9 MB，判定为脏增量产物，不采用 | 不入证据 |
| **最终 clean 重建（QA 修复 + clean + pub get）** | **exit 0**，Gradle 21.0s，APK **89,887,492 B**，SHA-256 `1DA52F942BCF6664791E44CA5D356CAA8063943CA50659943686A88C341DA6B1`；Kotlin 12 tests 同轮复测通过 | `D:\toolchains\cache\logs\android-debug-build-final-clean.log`（SHA-256 `6E1E00BD6199B53EB8DE8388DF4D1FAA6557C93707CD2B294112E385E588397D`） |
| `adb devices` | 仅 `List of devices attached`，**无连接设备** | — |

最终 APK：`apps/app/build/app/outputs/flutter-apk/app-debug.apk`（不入库）
- 大小：89,887,492 bytes（约 85.7 MiB），产出时间 2026-12-25 11:13:43 +08:00（`flutter clean` 后重建）
- SHA-256：`1DA52F942BCF6664791E44CA5D356CAA8063943CA50659943686A88C341DA6B1`
- 干净 clone（commit `de80aaf`）独立重建：89,887,616 B，SHA-256 `9BA5F9DDB71C910938ADD25DF5D83882D9E077F821AB6B62779F679879F69B49`；debug APK 受构建路径/时间等影响不保证二进制逐字节可复现（大小/清单/测试一致），**不宣称 APK 可复现构建**。
- 仅含 `arm64-v8a` 原生库（`libflutter.so`、`libVkLayer_khronos_validation.so`）；Flutter 默认三 ABI 的完整 debug 构建**未完成**。
- 当前 APK 的 `zipalign -c -P 16 4` 通过，两个 `.so` 的 LOAD 段对齐为 `0x10000`（16KB）；这不是 S3 含 FFmpeg 扩展后的 16KB 验收。
- 签名与清单复核：v2 scheme 通过（debug 证书）、min 26 / target 36 / compile 36、服务导出与类型、权限集合符合；见开发记录链接。

## 本机环境绕行（均不在仓库内改依赖源）

1. **仓库路径含中文**：`apps/app/android/gradle.properties` 新增 `android.overridePathCheck=true`（AGP 报错本身给出的开关；构建时提示该选项为 experimental）。
2. **D 盘缓存**（按 lead 要求）：`GRADLE_USER_HOME=D:\toolchains\cache\gradle`、`PUB_CACHE=D:\toolchains\cache\pub`、`ANDROID_USER_HOME=D:\toolchains\android-user`。
3. **Gradle wrapper**：官方 `services.gradle.org` 会 307 到不可达的 GitHub；`gradle-wrapper.properties` 未改（仍是官方 URL），
   仅把腾讯镜像下载的 `gradle-9.5.0-all.zip` 按官方 URL 的 wrapper 缓存哈希预置到 `D:\toolchains\cache\gradle\wrapper\dists\gradle-9.5.0-all\…`。
4. **依赖镜像**：本机到 Maven Central/Gradle Plugin Portal 的 Cloudflare 线路会挂起；
   D 盘 init 脚本 `D:\toolchains\cache\gradle\init.d\00-aliyun-mirrors.gradle` 在项目仓库列表最前插入阿里云
   google/central/gradle-plugin 镜像，原仓库保留作回退；仓库内 `settings.gradle.kts`/`build.gradle.kts` 未改仓库地址。
5. **只构建 arm64**：Flutter 默认 debug APK 会拉取全部 ABI 的引擎（每个 100MB+）。为减少下载，最终命令带 `--target-platform android-arm64`；
   产物只适用于 arm64-v8a 设备。正式真机/发布需改回默认或 `--split-per-abi` 并重新验证。
6. **NDK**：已从 `app/build.gradle.kts` 移除模板的 `ndkVersion = flutter.ndkVersion`；但 Flutter 3.50.4 的
   `FlutterPlugin.forceNdkDownload` 在构建时仍自动安装了 NDK 28.2.13676358（约 2GB+，落盘 D 盘 SDK 目录）。S0 的 Kotlin/Java 代码不使用 NDK。
7. **Android licenses**：已执行 `flutter doctor --android-licenses`，全部接受（exit 0）。

## 未验证 / 已知限制

- **真机全部未验证**：本机播放出声、通知栏/锁屏媒体控制、蓝牙/线控/耳机拔出、后台与熄屏续播、Activity 重建后服务存活、
  Android 13+ 通知权限弹窗与拒绝后的系统行为、Android 14+ 前台服务媒体播放权限、服务进程被杀后的表现。
- release 构建未执行；release 明文禁止与正式签名（模板沿用 debug 签名）未验证。
- 播放器只替换单曲，不提供队列管理/远程流/LAN 缓存；页面每 500ms 轮询快照（未用事件通道）。
- `PlaybackService` 仍按系统发现需要保持 `exported=true`，但 `onConnect` 只接受本 App 与平台 trusted 控制器，其他第三方拒绝。allowlist 的纯逻辑有 4 个 JVM 单测；**真机上第三方拒绝与系统控制器的实际连接结果未验证**。
- 权限状态：未请求显示 `notRequested`，请求后显示 `granted` 或 `denied`；如果 Activity/引擎在请求期间销毁，挂起结果以 `ACTIVITY_DESTROYED` 错误结束。
- 运行时只申请通知权限；`READ_MEDIA_AUDIO`/`READ_EXTERNAL_STORAGE` 的运行时申请与文件选择器未实现（后续 S4）。
- 无 PC 连接/配对/曲库/歌单功能；页面明确标注“尚未连接 PC”。

## 复现命令（PowerShell，环境变量如上）

```powershell
Set-Location apps/app
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --target-platform android-arm64
# Kotlin 单测：
Set-Location android; ./gradlew.bat :android_media:testDebugUnitTest --console=plain
```

更完整的插件说明见 `../../plugins/android_media/README.md`。
