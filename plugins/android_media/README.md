# android_media（S0 本地插件）

personal-music 的 Android 本机播放桥：Kotlin `MediaSessionService` + ExoPlayer 是唯一播放真源，
Flutter 仅通过一个 MethodChannel 发命令/读快照，不持有播放器、不启动 headless FlutterEngine。

## 结构

- `android/src/main/kotlin/com/personalmusic/android_media/PlaybackService.kt`：`MediaSessionService`，
  在 `onCreate` 创建 ExoPlayer 与 MediaSession；通知/前台服务/媒体键由 Media3 默认实现管理。
- `android/src/main/kotlin/com/personalmusic/android_media/AndroidMediaPlugin.kt`：插件入口，
  用 `MediaController` 连接同进程的 `PlaybackService`。
- `android/src/main/kotlin/com/personalmusic/android_media/LocalInput.kt`：本机路径/URI 的纯字符串判定（有 JVM 单测）。
- `android/src/main/kotlin/com/personalmusic/android_media/ControllerAccess.kt`：控制器连接策略纯逻辑（本 App 或 trusted 控制器允许；其他第三方拒绝，有 4 个 JVM 单测）。
- `PlaybackService` 在 `MediaSession.Builder` 上设置 callback，`onConnect` 拒绝非本 App 且非 trusted 的控制器；服务仍 `exported=true` 供系统发现，具体系统控制器兼容性未在真机验证。
- `android/src/main/AndroidManifest.xml`：只保留占位注释；服务、权限由 app 清单声明。

## MethodChannel

通道：`com.personalmusic.android_media/control`

| 方法 | 参数 | 返回 |
| --- | --- | --- |
| `playLocal` | `{path}`：绝对路径、`file://` 或 `content://` URI | 快照 Map |
| `toggle` | 无 | 快照 Map |
| `seekTo` | `{positionMs}`：非负整数 | 快照 Map |
| `snapshot` | 无 | 快照 Map |

快照字段：`isPlaying`、`playWhenReady`、`playbackState`（idle/buffering/ready/ended）、
`positionMs`、`durationMs`（未知为 -1）、`bufferedPositionMs`、`queueSize`、`currentIndex`、
`uri`、`title`、`error`。

## 版本

- Flutter 3.50.4 / Dart 3.14.4；Android Gradle Plugin 9.3.1；Gradle 9.5.0；Kotlin 2.4.20；JDK 17。
- Media3 1.11.2（`media3-exoplayer`、`media3-session`）；compileSdk 36、minSdk 26。

## 验证记录（2026-12-25）

- `flutter analyze --no-pub plugins/android_media`：exit 0，No issues found。
- `flutter test --no-pub`（本目录）：3 个 `PlaybackSnapshot.fromMap` 单测通过。
- `gradlew :android_media:testDebugUnitTest`（在 `apps/app/android` 执行）：BUILD SUCCESSFUL，
  `LocalInputTest` 8 tests + `ControllerAccessTest` 4 tests = **12 tests / 0 failures / 0 errors**；结果 XML 位于
  `apps/app/build/android_media/test-results/testDebugUnitTest/`；日志 `D:\toolchains\cache\logs\android-media-unit-tests-final-clean.log`（SHA-256 `980A36BF19B38A6DA1665A34C045D853B530F173E0B020513E8B53C22B2626A8`）。
- 作为 `apps/app` 的依赖参与 `flutter build apk --debug --target-platform android-arm64`（修复后最终构建）：exit 0，
  Kotlin 编译与打包通过；clean 重建产物 `apps/app/build/app/outputs/flutter-apk/app-debug.apk`（89,887,492 bytes，
  SHA-256 `1DA52F942BCF6664791E44CA5D356CAA8063943CA50659943686A88C341DA6B1`，仅 arm64-v8a）。
  干净 clone（`de80aaf`）独立构建也成功（89,887,616 bytes，SHA-256 `9BA5F9DDB71C910938ADD25DF5D83882D9E077F821AB6B62779F679879F69B49`）；debug APK 不保证逐字节可复现。
- `PlaybackService` 连接策略（P1 修复）：仅本 App 或 `isTrusted` 控制器允许，第三方拒绝；逻辑纯函数单测覆盖，真机系统控制/第三方拒绝未验证。
- 构建期间唯一 Kotlin 编译错误是 `AndroidMediaPlugin` 曾把 `MediaController.Listener` 当 `Player.Listener`
  传给 `addListener`；已改为 `MediaController.Builder(...).setListener(...)` 并复验通过。
- NDK 说明：本插件不含原生 C/C++；构建仍由 Flutter 3.50.4 的 Gradle 插件自动安装 NDK 28.2.13676358（与本插件源码无关）。

## 未验证 / 边界（S0）

- 当前环境无连接真机：通知显示、锁屏/线控、后台/熄屏续播、权限弹窗、Activity 重建后服务存活均**未在真机验证**。
- 仅支持 `playLocal` 替换单曲；没有队列增删、远程流、缓存、模式切换（S3 再做）。
- `content://` 仅透传，未申请/未验证运行时 `READ_MEDIA_AUDIO` 读取。
- `releaseController` 在释放控制器时把等待中的命令以 `SERVICE_UNAVAILABLE` 结束，避免 Dart Future 永久挂起；该路径尚无真机/集成测试。
