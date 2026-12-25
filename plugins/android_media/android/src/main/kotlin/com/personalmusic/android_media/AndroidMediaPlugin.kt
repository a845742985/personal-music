package com.personalmusic.android_media

import android.content.ComponentName
import android.content.Context
import android.net.Uri
import androidx.core.content.ContextCompat
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * S0 播放桥：只暴露 playLocal / toggle / seekTo / snapshot 四个方法。
 *
 * 所有命令都经 MediaController 发给 [PlaybackService] 内的唯一 ExoPlayer；
 * 本类不持有 ExoPlayer，也不创建 headless FlutterEngine。
 */
class AndroidMediaPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var context: Context
    private var channel: MethodChannel? = null
    private var controllerFuture: ListenableFuture<MediaController>? = null
    private var controller: MediaController? = null
    private val pendingCallbacks = mutableListOf<(MediaController?) -> Unit>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL_NAME).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        releaseController()
    }

    /** 仅断开 UI 侧控制器；已开始的播放仍由 PlaybackService 持有。 */
    private fun releaseController() {
        val future = controllerFuture
        controllerFuture = null
        controller = null
        val callbacks = pendingCallbacks.toList()
        pendingCallbacks.clear()
        future?.let { MediaController.releaseFuture(it) }
        // Complete any waiters with a service-unavailable result instead of
        // leaving Dart MethodChannel futures unresolved forever.
        callbacks.forEach { it(null) }
    }

    private fun withController(callback: (MediaController?) -> Unit) {
        controller?.let {
            callback(it)
            return
        }
        pendingCallbacks.add(callback)
        if (controllerFuture != null) return

        val token = SessionToken(context, ComponentName(context, PlaybackService::class.java))
        val listener = object : MediaController.Listener {
            override fun onDisconnected(controller: MediaController) {
                if (this@AndroidMediaPlugin.controller === controller) {
                    this@AndroidMediaPlugin.controller = null
                    this@AndroidMediaPlugin.controllerFuture = null
                }
            }
        }
        val future = MediaController.Builder(context, token).setListener(listener).buildAsync()
        controllerFuture = future
        future.addListener(
            {
                if (controllerFuture !== future) {
                    // 已 detach/释放：丢弃迟到回调。
                    return@addListener
                }
                val connected = runCatching { future.get() }.getOrNull()
                if (connected == null) {
                    controllerFuture = null
                }
                controller = connected
                val callbacks = pendingCallbacks.toList()
                pendingCallbacks.clear()
                callbacks.forEach { it(connected) }
            },
            ContextCompat.getMainExecutor(context),
        )
    }

    private fun reply(result: MethodChannel.Result, block: (MediaController) -> Unit) {
        withController { controller ->
            if (controller == null) {
                result.error("SERVICE_UNAVAILABLE", "无法连接 MediaSessionService（PlaybackService）", null)
                return@withController
            }
            try {
                block(controller)
            } catch (error: MediaInputException) {
                result.error(error.code, error.message, null)
            } catch (error: Exception) {
                result.error("PLAYBACK_ERROR", error.message ?: error.javaClass.simpleName, null)
            }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "playLocal" -> reply(result) { controller ->
                val uri = resolveLocalUri(call.argument<String>("path"))
                val item = MediaItem.Builder()
                    .setUri(uri)
                    .setMediaMetadata(
                        MediaMetadata.Builder().setTitle(displayName(uri)).build(),
                    )
                    .build()
                controller.setMediaItem(item)
                controller.prepare()
                controller.play()
                result.success(snapshot(controller))
            }

            "toggle" -> reply(result) { controller ->
                if (controller.currentMediaItem == null) {
                    throw MediaInputException("NO_MEDIA", "请先播放一个本机文件")
                }
                if (controller.playbackState == Player.STATE_IDLE) controller.prepare()
                if (controller.playbackState == Player.STATE_ENDED) controller.seekTo(0L)
                if (controller.isPlaying) controller.pause() else controller.play()
                result.success(snapshot(controller))
            }

            "seekTo" -> reply(result) { controller ->
                val positionMs = call.argument<Number>("positionMs")?.toLong()
                    ?: throw MediaInputException("INVALID_ARGUMENT", "缺少 positionMs")
                if (positionMs < 0) {
                    throw MediaInputException("INVALID_ARGUMENT", "positionMs 不能为负")
                }
                if (controller.currentMediaItem == null) {
                    throw MediaInputException("NO_MEDIA", "没有可 seek 的媒体")
                }
                controller.seekTo(positionMs)
                result.success(snapshot(controller))
            }

            "snapshot" -> reply(result) { controller ->
                result.success(snapshot(controller))
            }

            else -> result.notImplemented()
        }
    }

    private fun resolveLocalUri(raw: String?): Uri {
        val text = raw?.trim().orEmpty()
        return when (LocalInputParser.kindOf(text)) {
            null -> throw MediaInputException("INVALID_PATH", "请输入本机音频文件路径")
            LocalInputKind.FILE_PATH -> {
                val file = File(text)
                requireReadableFile(file, text)
                Uri.fromFile(file)
            }

            LocalInputKind.FILE_URI -> {
                val parsed = Uri.parse(text)
                val path = parsed.path
                if (path.isNullOrBlank()) {
                    throw MediaInputException("INVALID_PATH", "file URI 缺少路径：$text")
                }
                val file = File(path)
                requireReadableFile(file, path)
                Uri.fromFile(file)
            }

            LocalInputKind.CONTENT_URI -> Uri.parse(text)

            LocalInputKind.UNSUPPORTED -> throw MediaInputException(
                "UNSUPPORTED_SCHEME",
                "仅支持本机文件路径、file:// 或 content:// URI",
            )
        }
    }

    private fun requireReadableFile(file: File, shownPath: String) {
        if (!file.exists() || !file.isFile) {
            throw MediaInputException("FILE_NOT_FOUND", "文件不存在：$shownPath")
        }
        if (!file.canRead()) {
            throw MediaInputException("FILE_UNREADABLE", "应用无权读取该文件：$shownPath")
        }
    }

    private fun displayName(uri: Uri): String =
        uri.lastPathSegment?.substringAfterLast('/')?.takeIf { it.isNotBlank() }
            ?: uri.toString()

    private fun snapshot(controller: MediaController): Map<String, Any?> {
        val duration = controller.duration
        return mapOf(
            "isPlaying" to controller.isPlaying,
            "playWhenReady" to controller.playWhenReady,
            "playbackState" to playbackStateName(controller.playbackState),
            "positionMs" to controller.currentPosition.coerceAtLeast(0L),
            "durationMs" to if (duration == C.TIME_UNSET || duration < 0) -1L else duration,
            "bufferedPositionMs" to controller.bufferedPosition.coerceAtLeast(0L),
            "queueSize" to controller.mediaItemCount,
            "currentIndex" to controller.currentMediaItemIndex,
            "uri" to controller.currentMediaItem?.localConfiguration?.uri?.toString(),
            "title" to controller.mediaMetadata.title?.toString(),
            "error" to controller.playerError?.let { "${it.errorCodeName}: ${it.message.orEmpty()}" },
        )
    }

    private fun playbackStateName(state: Int): String = when (state) {
        Player.STATE_IDLE -> "idle"
        Player.STATE_BUFFERING -> "buffering"
        Player.STATE_READY -> "ready"
        Player.STATE_ENDED -> "ended"
        else -> "unknown"
    }

    companion object {
        const val CHANNEL_NAME = "com.personalmusic.android_media/control"
    }
}
