plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.personalmusic.personal_music"
    compileSdk = 36

    // S0 不引入自有 NDK/原生代码，已移除模板里的 ndkVersion 声明；
    // 但实测 Flutter 3.50.4 的 Gradle 插件 (FlutterPlugin.forceNdkDownload) 仍会在构建时
    // 自动安装 NDK 28.2.13676358（已落盘 D:\toolchains\android-sdk\ndk\28.2.13676358）。
    // 这是 Flutter 工具链行为，不是 S0 代码需要 NDK；后续 S3 引入 FFmpeg 软解时再正式锁定 NDK r28+。

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.personalmusic.personal_music"
        minSdk = 26
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // S0 骨架沿用 debug 签名，仅用于本地检查；正式签名在 S5 接入。
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
