import 'package:flutter/services.dart';

/// S0 本机播放桥。
///
/// 仅封装四个方法，全部经 MediaSession / MediaController 转发到
/// `PlaybackService` 内的唯一 ExoPlayer；本类不持有任何播放状态。
class AndroidMedia {
  AndroidMedia({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.personalmusic.android_media/control';

  final MethodChannel _channel;

  /// 播放本机文件（绝对路径、file:// URI，或内容 URI）。只替换当前媒体，不追加队列。
  Future<PlaybackSnapshot> playLocal(String path) {
    return _invoke('playLocal', <String, Object?>{'path': path});
  }

  /// 播放/暂停切换；结束态会先回到 0 再播放。
  Future<PlaybackSnapshot> toggle() => _invoke('toggle');

  /// 按绝对毫秒位置 seek。
  Future<PlaybackSnapshot> seekTo(Duration position) {
    return _invoke('seekTo', <String, Object?>{
      'positionMs': position.inMilliseconds,
    });
  }

  /// 读取服务内 ExoPlayer 的当前快照（通过 MediaController）。
  Future<PlaybackSnapshot> snapshot() => _invoke('snapshot');

  Future<PlaybackSnapshot> _invoke(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    try {
      final Map<Object?, Object?>? raw =
          await _channel.invokeMethod<Map<Object?, Object?>>(method, arguments);
      if (raw == null) {
        throw const AndroidMediaException(
          'BAD_RESPONSE',
          'Native side returned no snapshot',
        );
      }
      return PlaybackSnapshot.fromMap(raw);
    } on PlatformException catch (error) {
      throw AndroidMediaException(
        error.code,
        error.message ?? error.details?.toString() ?? 'Native call failed',
      );
    }
  }
}

/// 原生错误在 Dart 侧的镜像；不吞错、不伪装成功。
class AndroidMediaException implements Exception {
  const AndroidMediaException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'AndroidMediaException($code): $message';
}

/// `PlaybackService` 内 ExoPlayer/MediaSession 的只读快照。
class PlaybackSnapshot {
  const PlaybackSnapshot({
    required this.isPlaying,
    required this.playWhenReady,
    required this.playbackState,
    required this.position,
    required this.duration,
    required this.bufferedPosition,
    required this.queueSize,
    required this.currentIndex,
    required this.uri,
    required this.title,
    required this.error,
  });

  factory PlaybackSnapshot.fromMap(Map<Object?, Object?> map) {
    final int durationMs = (map['durationMs'] as num?)?.toInt() ?? -1;
    return PlaybackSnapshot(
      isPlaying: map['isPlaying'] == true,
      playWhenReady: map['playWhenReady'] == true,
      playbackState: map['playbackState'] as String? ?? 'unknown',
      position: Duration(
        milliseconds: (map['positionMs'] as num?)?.toInt() ?? 0,
      ),
      duration: durationMs < 0 ? null : Duration(milliseconds: durationMs),
      bufferedPosition: Duration(
        milliseconds: (map['bufferedPositionMs'] as num?)?.toInt() ?? 0,
      ),
      queueSize: (map['queueSize'] as num?)?.toInt() ?? 0,
      currentIndex: (map['currentIndex'] as num?)?.toInt() ?? -1,
      uri: map['uri'] as String?,
      title: map['title'] as String?,
      error: map['error'] as String?,
    );
  }

  final bool isPlaying;
  final bool playWhenReady;

  /// idle / buffering / ready / ended / unknown
  final String playbackState;

  final Duration position;

  /// null 表示原生层尚不知道时长（C.TIME_UNSET）。
  final Duration? duration;

  final Duration bufferedPosition;
  final int queueSize;
  final int currentIndex;
  final String? uri;
  final String? title;
  final String? error;

  bool get hasMedia => uri != null || title != null;

  bool get canSeek => duration != null && duration! > Duration.zero;
}
