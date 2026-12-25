package com.personalmusic.personal_music

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * S0 只做两件事：承载 Flutter 页面；在 Android 13+ 申请 POST_NOTIFICATIONS 并向页面报告状态。
 * 播放/通知/MediaSession 全部在 android_media 插件的 PlaybackService 内。
 */
class MainActivity : FlutterActivity() {
    private var permissionChannel: MethodChannel? = null
    private var pendingNotificationResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        permissionChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PERMISSION_CHANNEL,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "notificationStatus" -> result.success(notificationStatus())
                    "requestNotificationPermission" -> requestNotificationPermission(result)
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        permissionChannel?.setMethodCallHandler(null)
        permissionChannel = null
        pendingNotificationResult?.let { result ->
            pendingNotificationResult = null
            try {
                result.error("ACTIVITY_DESTROYED", "通知权限请求已取消", null)
            } catch (_: IllegalStateException) {
                // The engine may already have torn down the reply channel.
            }
        }
        pendingNotificationResult = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    @Deprecated("Deprecated in Java")
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_POST_NOTIFICATIONS) return
        val result = pendingNotificationResult
        pendingNotificationResult = null
        result?.success(notificationStatus())
    }

    private fun notificationStatus(): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return "notRequired"
        val granted = checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        if (granted) return "granted"
        val requested = getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
            .getBoolean(KEY_NOTIFICATION_REQUESTED, false)
        return if (requested) "denied" else "notRequested"
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success("notRequired")
            return
        }
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success("granted")
            return
        }
        if (pendingNotificationResult != null) {
            result.error("REQUEST_IN_PROGRESS", "通知权限请求正在进行中", null)
            return
        }
        pendingNotificationResult = result
        getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_NOTIFICATION_REQUESTED, true)
            .apply()
        requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQUEST_POST_NOTIFICATIONS,
        )
    }

    companion object {
        private const val PERMISSION_CHANNEL = "com.personalmusic.personal_music/permissions"
        private const val REQUEST_POST_NOTIFICATIONS = 100
        private const val PREFS_NAME = "personal_music_permissions"
        private const val KEY_NOTIFICATION_REQUESTED = "notification_requested"
    }
}
