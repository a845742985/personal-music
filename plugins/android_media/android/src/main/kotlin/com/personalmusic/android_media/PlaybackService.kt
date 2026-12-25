package com.personalmusic.android_media

import android.app.PendingIntent
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService

/**
 * S0 播放真源。
 *
 * ExoPlayer 只在服务内创建和释放；播放队列（playlist）与状态也只存在于这里。
 * 通知、锁屏/蓝牙媒体键与前台服务由 Media3 的 MediaSessionService 默认实现管理；
 * 不覆盖 onUpdateNotification，也不启动任何 headless FlutterEngine。
 */
class PlaybackService : MediaSessionService() {
    private var player: ExoPlayer? = null
    private var mediaSession: MediaSession? = null

    override fun onCreate() {
        super.onCreate()
        val audioAttributes = AudioAttributes.Builder()
            .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
            .setUsage(C.USAGE_MEDIA)
            .build()
        val exoPlayer = ExoPlayer.Builder(this)
            .setAudioAttributes(audioAttributes, /* handleAudioFocus = */ true)
            .setHandleAudioBecomingNoisy(true)
            .build()
        player = exoPlayer

        val sessionBuilder = MediaSession.Builder(this, exoPlayer)
            // Only the app's own controller and platform-trusted controllers
            // (system notification/lock-screen/media-button integration) may
            // connect. Third-party controllers are rejected even though the
            // service stays exported for Media3/system discovery.
            .setCallback(ControllerPolicy())
        packageManager.getLaunchIntentForPackage(packageName)?.let { launchIntent ->
            // 点通知回到现有任务里的 MainActivity（singleTop，不新建引擎）。
            val sessionActivity = PendingIntent.getActivity(
                this,
                0,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            sessionBuilder.setSessionActivity(sessionActivity)
        }
        mediaSession = sessionBuilder.build()
    }

    private inner class ControllerPolicy : MediaSession.Callback {
        override fun onConnect(
            session: MediaSession,
            controller: MediaSession.ControllerInfo,
        ): MediaSession.ConnectionResult {
            if (!ControllerAccess.isAllowed(controller.packageName, controller.isTrusted, packageName)) {
                return MediaSession.ConnectionResult.reject()
            }
            return MediaSession.ConnectionResult.AcceptedResultBuilder(session).build()
        }
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? =
        mediaSession

    override fun onDestroy() {
        mediaSession?.let { session ->
            session.player.release()
            session.release()
        }
        mediaSession = null
        player = null
        super.onDestroy()
    }
}
