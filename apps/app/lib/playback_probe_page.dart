import 'dart:async';

import 'package:android_media/android_media.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// S0 本机播放探针页。
///
/// 只做四件事：申请通知权限、输入本机文件路径、调用 android_media 的四个方法、
/// 展示 PlaybackService 里的播放器快照。本页不持有任何播放状态。
class PlaybackProbePage extends StatefulWidget {
  const PlaybackProbePage({super.key});

  @override
  State<PlaybackProbePage> createState() => _PlaybackProbePageState();
}

class _PlaybackProbePageState extends State<PlaybackProbePage> {
  static const MethodChannel _permissionChannel = MethodChannel(
    'com.personalmusic.personal_music/permissions',
  );

  final AndroidMedia _media = AndroidMedia();
  final TextEditingController _pathController = TextEditingController();

  Timer? _pollTimer;
  PlaybackSnapshot? _snapshot;
  String _notificationStatus = 'unknown';
  String? _notice;
  bool _pluginAvailable = true;
  bool _busy = false;
  bool _polling = false;
  double? _dragPositionMs;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _pathController.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    await _refreshNotificationStatus();
    if (!mounted) return;
    try {
      final PlaybackSnapshot snapshot = await _media.snapshot();
      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _pluginAvailable = true;
      });
      _startPolling();
    } on MissingPluginException {
      _markPluginUnavailable();
    } on AndroidMediaException catch (error) {
      if (!mounted) return;
      setState(() => _notice = '读取播放状态失败：${error.message}');
      _startPolling();
    }
  }

  void _startPolling() {
    if (!_pluginAvailable) return;
    _pollTimer ??= Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _refreshSnapshot(),
    );
  }

  void _markPluginUnavailable() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!mounted) return;
    setState(() {
      _pluginAvailable = false;
      _notice = '当前平台未注册 android_media 插件（仅 Android 可用）。';
    });
  }

  Future<void> _refreshNotificationStatus() async {
    try {
      final String? status = await _permissionChannel.invokeMethod<String>(
        'notificationStatus',
      );
      if (!mounted) return;
      setState(() => _notificationStatus = status ?? 'unknown');
    } on MissingPluginException {
      if (!mounted) return;
      setState(() => _notificationStatus = 'unsupported');
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _notificationStatus = 'unknown';
        _notice = '读取通知权限状态失败：${error.message ?? error.code}';
      });
    }
  }

  Future<void> _requestNotificationPermission() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final String? status = await _permissionChannel.invokeMethod<String>(
        'requestNotificationPermission',
      );
      if (!mounted) return;
      setState(() => _notificationStatus = status ?? 'unknown');
    } on MissingPluginException {
      if (!mounted) return;
      setState(() => _notificationStatus = 'unsupported');
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _notice = '请求通知权限失败：${error.message ?? error.code}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshSnapshot() async {
    if (_polling || !mounted || !_pluginAvailable) return;
    _polling = true;
    try {
      final PlaybackSnapshot snapshot = await _media.snapshot();
      if (!mounted) return;
      setState(() => _snapshot = snapshot);
    } on MissingPluginException {
      _markPluginUnavailable();
    } on AndroidMediaException catch (error) {
      if (!mounted) return;
      setState(() => _notice = '读取播放状态失败：${error.message}');
    } finally {
      _polling = false;
    }
  }

  Future<void> _runAction(Future<PlaybackSnapshot> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final PlaybackSnapshot snapshot = await action();
      if (!mounted) return;
      setState(() => _snapshot = snapshot);
      _startPolling();
    } on MissingPluginException {
      _markPluginUnavailable();
    } on AndroidMediaException catch (error) {
      if (!mounted) return;
      setState(() => _notice = '操作失败（${error.code}）：${error.message}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _playLocal() async {
    final String path = _pathController.text.trim();
    if (path.isEmpty) {
      setState(() => _notice = '请输入本机音频文件路径。');
      return;
    }
    await _runAction(() => _media.playLocal(path));
  }

  Future<void> _toggle() => _runAction(_media.toggle);

  Future<void> _seekTo(Duration position) {
    return _runAction(() => _media.seekTo(position));
  }

  Future<void> _seekBy(int secondsDelta) async {
    final PlaybackSnapshot? snapshot = _snapshot;
    final Duration? duration = snapshot?.duration;
    if (snapshot == null || duration == null) return;
    final int targetMs = (snapshot.position.inMilliseconds + secondsDelta * 1000)
        .clamp(0, duration.inMilliseconds)
        .toInt();
    await _seekTo(Duration(milliseconds: targetMs));
  }

  void _onSeekChanged(double value) {
    setState(() => _dragPositionMs = value);
  }

  Future<void> _onSeekEnd(double value) async {
    final Duration target = Duration(milliseconds: value.round());
    await _seekTo(target);
    if (mounted) setState(() => _dragPositionMs = null);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final PlaybackSnapshot? snapshot = _snapshot;
    return Scaffold(
      appBar: AppBar(title: const Text('personal-music · S0')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: <Widget>[
            Text('Android 本机播放探针', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              '仅验证本机文件播放：ExoPlayer 只存在于 MediaSessionService 内，界面只读服务快照。尚未连接 PC，也不包含 PC 曲库/歌单。',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            _notificationCard(theme),
            const SizedBox(height: 12),
            _fileCard(theme),
            const SizedBox(height: 12),
            _statusCard(theme, snapshot),
            const SizedBox(height: 12),
            _controlCard(theme, snapshot),
            if (_notice != null) ...<Widget>[
              const SizedBox(height: 12),
              _noticeBanner(theme, _notice!),
            ],
            const SizedBox(height: 16),
            Text(
              '未验证：通知栏/锁屏/媒体键、后台与熄屏续播、Activity 重建、权限拒绝后的系统行为（当前没有连接真机）。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _notificationCard(ThemeData theme) {
    final (String label, String detail, bool canRequest) =
        switch (_notificationStatus) {
      'granted' => ('已允许', 'Android 13+ 已允许通知，媒体通知可显示。', false),
      'notRequired' => ('无需申请', 'Android 12 及以下无需运行时通知权限。', false),
      'notRequested' => (
          '尚未请求',
          'Android 13+ 尚未请求通知权限；未允许时通知栏/锁屏媒体控制可能不可见。',
          true,
        ),
      'denied' => (
          '已拒绝',
          '未允许通知：Android 13+ 的通知栏/锁屏媒体控制可能不可见。可点下方按钮重试，或到系统设置开启。',
          true,
        ),
      'unsupported' => ('不适用', '当前平台没有 Android 通知权限通道。', false),
      _ => ('未知', '尚未读取到通知权限状态。', true),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('通知权限（POST_NOTIFICATIONS）', style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            Text('状态：$label', style: theme.textTheme.bodyMedium),
            const SizedBox(height: 2),
            Text(detail, style: theme.textTheme.bodySmall),
            if (canRequest) ...<Widget>[
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _busy ? null : _requestNotificationPermission,
                child: const Text('请求通知权限'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _fileCard(ThemeData theme) {
    final bool enabled = _pluginAvailable && !_busy;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('本机音频文件', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            TextField(
              controller: _pathController,
              enabled: enabled,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _playLocal(),
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: '路径或 file:// URI',
                hintText: '/sdcard/Music/demo.mp3',
                helperText:
                    'S0 不提供文件选择器；仅支持应用可读的本机路径、file:// 或 content:// URI。',
                helperMaxLines: 2,
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: enabled ? _playLocal : null,
              icon: const Icon(Icons.play_arrow),
              label: const Text('播放此路径'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusCard(ThemeData theme, PlaybackSnapshot? snapshot) {
    final bool available = _pluginAvailable && snapshot != null;
    final String positionText = !available
        ? '—'
        : '${_formatDuration(snapshot.position)} / ${snapshot.duration == null ? '未知' : _formatDuration(snapshot.duration!)}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('服务内播放状态（MediaController 快照）', style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            _statusRow(
              theme,
              '播放状态',
              available ? _playbackStateLabel(snapshot.playbackState) : '不可用',
            ),
            _statusRow(
              theme,
              '正在播放',
              available ? (snapshot.isPlaying ? '是' : '否') : '—',
            ),
            _statusRow(theme, '位置 / 时长', positionText),
            _statusRow(
              theme,
              '缓冲位置',
              available ? _formatDuration(snapshot.bufferedPosition) : '—',
            ),
            _statusRow(
              theme,
              '队列长度',
              available ? '${snapshot.queueSize}' : '—',
            ),
            _statusRow(
              theme,
              '当前媒体',
              available ? (snapshot.title ?? snapshot.uri ?? '（无）') : '—',
            ),
            if (available && snapshot.uri != null)
              _statusRow(theme, 'URI', snapshot.uri!),
            if (available && snapshot.error != null)
              _statusRow(theme, '播放器错误', snapshot.error!),
          ],
        ),
      ),
    );
  }

  Widget _statusRow(ThemeData theme, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 88,
            child: Text(label, style: theme.textTheme.bodySmall),
          ),
          Expanded(child: Text(value, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }

  Widget _controlCard(ThemeData theme, PlaybackSnapshot? snapshot) {
    final bool controlsEnabled = _pluginAvailable && !_busy;
    final bool hasMedia = snapshot?.hasMedia ?? false;
    final bool canSeek = snapshot?.canSeek ?? false;
    final bool isPlaying = snapshot?.isPlaying ?? false;
    final double maxMs =
        canSeek ? snapshot!.duration!.inMilliseconds.toDouble() : 1.0;
    final double currentMs = (_dragPositionMs ??
            snapshot?.position.inMilliseconds.toDouble() ??
            0.0)
        .clamp(0.0, maxMs);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('播放控制', style: theme.textTheme.titleSmall),
            Slider(
              value: currentMs,
              max: maxMs,
              onChanged: (controlsEnabled && canSeek) ? _onSeekChanged : null,
              onChangeEnd: (controlsEnabled && canSeek) ? _onSeekEnd : null,
            ),
            Text(
              canSeek
                  ? '拖动后松手即 seek；当前位置 ${_formatDuration(Duration(milliseconds: currentMs.round()))}'
                  : '未知时长或没有媒体时不能 seek。',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: (controlsEnabled && hasMedia) ? _toggle : null,
                  icon: Icon(isPlaying ? Icons.pause : Icons.play_arrow),
                  label: Text(isPlaying ? '暂停' : '播放'),
                ),
                OutlinedButton(
                  onPressed:
                      (controlsEnabled && canSeek) ? () => _seekBy(-10) : null,
                  child: const Text('后退 10 秒'),
                ),
                OutlinedButton(
                  onPressed:
                      (controlsEnabled && canSeek) ? () => _seekBy(10) : null,
                  child: const Text('前进 10 秒'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _noticeBanner(ThemeData theme, String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onErrorContainer,
        ),
      ),
    );
  }
}

String _playbackStateLabel(String state) => switch (state) {
      'idle' => '空闲（idle）',
      'buffering' => '缓冲中（buffering）',
      'ready' => '就绪（ready）',
      'ended' => '已结束（ended）',
      _ => '未知（$state）',
    };

String _formatDuration(Duration duration) {
  final int totalSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  final int hours = totalSeconds ~/ 3600;
  final int minutes = (totalSeconds % 3600) ~/ 60;
  final int seconds = totalSeconds % 60;
  final String mm = minutes.toString().padLeft(2, '0');
  final String ss = seconds.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}
