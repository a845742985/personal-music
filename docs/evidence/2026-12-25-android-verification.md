# 主会话复核：Android 构建与骨架探针（2026-12-25）

> 执行/复核：lead 与 `android-dev` 角色｜基线：`9c6e172` 之后的工作树（本轮提交哈希待回填）｜无 Android 真机（adb 列表为空）

## 命令与结果

- 工具链：Flutter 3.50.4 / Dart 3.14.4、JDK 17.0.21.1+2、Android SDK platform 36、build-tools 36.0.0、Gradle 9.5.0、AGP 9.3.1、Kotlin 2.4.20、Media3 1.11.2。
- `flutter analyze --no-pub`：`apps/app`、`plugins/android_media`、`apps/pc` 均 exit 0、No issues。
- `flutter test --no-pub`：`apps/app` 1 个 widget test 通过；`plugins/android_media` 3 个 Dart 测试通过。
- `gradlew :android_media:testDebugUnitTest --console=plain`（在 `apps/app/android`）：BUILD SUCCESSFUL；`LocalInputTest` 8 tests / 0 failures（XML：`apps/app/build/android_media/test-results/testDebugUnitTest/TEST-com.personalmusic.android_media.LocalInputTest.xml`）。
- 最终构建命令：`flutter build apk --debug --target-platform android-arm64`。
  - 第 5 次：exit 0，Gradle `assembleDebug` 48.4s，产出 APK。
  - 第 6 次增量复核：exit 0，5.3s，APK 大小与 SHA-256 不变。
  - 外部构建日志：`D:\toolchains\cache\logs\android-debug-build-5-arm64.log`（SHA-256 `5C421ADC81407171DF9FF86DCC3A4AB1EA9F06E4B3B4A29F43139023258B92DD`）与 `...build-6-arm64-final.log`（`296FCEC650D0BD882E69B4227F0201FB077CFDDAC93D7BF4E95FC748049E2710`）；单元测试日志 `android-media-unit-tests.log`（`A13A578325C1A730F64D9A4DFD801CFA40955DF30CBD2D1FCB92C95B353E2587`）。

## APK 事实（aapt2 / apksigner）

- 文件：`apps/app/build/app/outputs/flutter-apk/app-debug.apk`（gitignored，未入库）。
- 大小：89,887,392 字节；SHA-256：`2EA483312E6F8780EDBB05C6399673616500BE3AF891E41F9D374BE85FF12EDB`。
- `package=com.personalmusic.personal_music`，versionName 0.1.0，versionCode 1。
- `minSdkVersion=26`、`targetSdkVersion=36`、`compileSdkVersion=36`。
- 仅含 `arm64-v8a` 的 `.so`（Flutter debug 引擎 + `libVkLayer_khronos_validation.so`）。
- 权限：本项目声明的 INTERNET、POST_NOTIFICATIONS、FOREGROUND_SERVICE、FOREGROUND_SERVICE_MEDIA_PLAYBACK、READ_MEDIA_AUDIO、READ_EXTERNAL_STORAGE(maxSdk 32) 均在；合并依赖带入 ACCESS_NETWORK_STATE、WAKE_LOCK 与 AndroidX 动态接收器权限。无相机/定位/广泛文件管理权限。
- `PlaybackService`：`exported=true`、`foregroundServiceType=0x2(mediaPlayback)`、intent-filter 为 `androidx.media3.session.MediaSessionService`。
- 签名：`apksigner verify` 通过（APK Signature Scheme v2，debug 证书）；这只是本地 debug 构建，不是发布签名。
- 明文：debug 合并清单 `usesCleartextTraffic=true`，release 清单 `usesCleartextTraffic=false`；按用户私网 IP/CIDR 动态放行仍未实现、待裁决。

## 构建绕行/环境事实

- 仓库路径含中文，AGP 拒绝非 ASCII 路径；`apps/app/android/gradle.properties` 加 `android.overridePathCheck=true`（实验性检查关闭，仅路径兼容；构建有警告但成功）。
- Gradle 官方分发包 307 到不可达的 GitHub，仓库 `distributionUrl` 保持官方；仅本机 D 盘 wrapper 缓存预置腾讯镜像包。依赖下载用 D 盘 `init.d` 阿里云镜像脚本（不在仓库）、原仓库仍作回退。
- Flutter 3.50.4 构建时仍自动下载了 NDK 28.2.13676358（即使 app 已移除 `ndkVersion`）；S0 源码不使用 NDK。
- 第 1–2 次构建失败已修复：AGP 路径检查；`MediaController.Listener` 误传给 Player listener；第 3/4 次因慢下载终止（日志保留在 D 盘）。

## 未验证（不得写成通过）

- **没有真机**：adb 无设备。未验证 APK 安装/启动、真实出声、通知栏/锁屏/媒体键、蓝牙/线控/耳机拔出、后台/熄屏 5 分钟、Activity 被重建/杀死后服务存活、通知权限弹窗/拒绝、Android 14+ 前台服务行为。
- release 构建/签名未验证；`content://` 与本机存储运行时读取权限未验证；默认三 ABI debug 全量构建未做（仅 arm64 单 ABI）。
- 未接 PC LAN 客户端，未验证明文配置和流式播放。
