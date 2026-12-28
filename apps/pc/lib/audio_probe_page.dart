import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:personal_music_pc/src/rust/api/audio.dart';

const _followSystemDefault = '__follow_system_default__';

String _errorText(Object error) {
  final text = error.toString();
  const marker = 'AnyhowException(';
  if (text.contains(marker)) {
    final start = text.indexOf(marker) + marker.length;
    final end = text.endsWith(')') ? text.length - 1 : text.length;
    if (end > start) return text.substring(start, end);
  }
  return text;
}

String formatPosition(double milliseconds) {
  if (!milliseconds.isFinite || milliseconds < 0) return '0:00.0';
  final totalTenths = (milliseconds / 100).round();
  final minutes = totalTenths ~/ 600;
  final seconds = (totalTenths % 600) / 10;
  return '$minutes:${seconds.toStringAsFixed(1).padLeft(4, '0')}';
}

String _fileName(String path) {
  final normalized = path.replaceAll('\\', '/');
  final slash = normalized.lastIndexOf('/');
  return slash >= 0 ? normalized.substring(slash + 1) : normalized;
}

class PcAudioProbePage extends StatefulWidget {
  const PcAudioProbePage({super.key, this.initialPaths = const <String>[]});

  /// Test/automation hook: files preselected without opening the native picker.
  final List<String> initialPaths;

  @override
  State<PcAudioProbePage> createState() => _PcAudioProbePageState();
}

class _PcAudioProbePageState extends State<PcAudioProbePage> {
  Timer? _poll;
  List<String> _paths = const <String>[];
  List<AudioDeviceInfo> _devices = const <AudioDeviceInfo>[];
  String? _selectedDeviceId;
  bool _looping = false;
  bool _busy = false;
  AudioSnapshot? _snapshot;
  String? _uiError;
  double? _dragMs;

  @override
  void initState() {
    super.initState();
    _paths = widget.initialPaths;
    _snapshot = audioSnapshot();
    _poll = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      final next = audioSnapshot();
      if (next != _snapshot) setState(() => _snapshot = next);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refreshDevices());
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _run(String action, Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _uiError = null;
    });
    try {
      await work();
    } catch (error) {
      if (mounted) {
        setState(
          () => _uiError = '${_busyLabel(action)}失败：${_errorText(error)}',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _snapshot = audioSnapshot();
          _dragMs = null;
        });
      }
    }
  }

  String _busyLabel(String action) => switch (action) {
    'refresh' => '读取输出设备',
    'play' => '加载播放',
    'pause' => '切换暂停',
    'seek' => '跳转',
    'next' => '下一首',
    'stop' => '停止',
    _ => '操作',
  };

  Future<void> _refreshDevices() async {
    await _run('refresh', () async {
      final devices = await audioListDevices();
      if (!mounted) return;
      setState(() {
        _devices = devices;
        if (_selectedDeviceId != null &&
            !devices.any(
              (device) => _deviceSelector(device) == _selectedDeviceId,
            )) {
          _selectedDeviceId = null;
        }
      });
    });
  }

  String _deviceSelector(AudioDeviceInfo device) =>
      device.id.isNotEmpty ? device.id : '${device.index}';

  Future<void> _pickFiles() async {
    try {
      final files = await openFiles(
        acceptedTypeGroups: const <XTypeGroup>[
          XTypeGroup(
            label: '音频',
            extensions: <String>['mp3', 'flac', 'wav', 'ape', 'opus'],
          ),
        ],
        confirmButtonText: '选择',
      );
      if (!mounted) return;
      if (files.isEmpty) return;
      const limit = 32;
      final chosen = files.take(limit).map((file) => file.path).toList();
      setState(() {
        _paths = chosen;
        _uiError = files.length > limit
            ? '一次最多选择 $limit 个文件，已取前 $limit 个。'
            : null;
      });
    } catch (error) {
      if (mounted) setState(() => _uiError = '选择文件失败：${_errorText(error)}');
    }
  }

  Future<void> _play() async {
    if (_paths.isEmpty) {
      setState(() => _uiError = '请先选择至少一个 MP3 / FLAC / WAV / APE / Opus 文件。');
      return;
    }
    final selected = _selectedDeviceId;
    await _run('play', () async {
      await audioPlay(paths: _paths, device: selected, looping: _looping);
    });
  }

  Future<void> _togglePause() => _run('pause', audioTogglePause);
  Future<void> _next() => _run('next', audioNext);
  Future<void> _stop() => _run('stop', audioStop);

  Future<void> _seek(double ms) async {
    await _run('seek', () => audioSeekMs(ms: ms));
  }

  String _stateLabel(AudioSnapshot snap) => switch (snap.state) {
    'idle' => '空闲',
    'loading' => '加载中',
    'playing' => '播放中',
    'paused' => '已暂停',
    'ended' => '队列结束',
    'error' => '错误',
    _ => snap.state,
  };

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 150,
            child: Text(
              label,
              style: const TextStyle(color: Color(0xFF5D6B66)),
            ),
          ),
          Expanded(child: SelectableText(value)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final snap = _snapshot;
    final idle = snap == null || snap.state == 'idle' || snap.state == 'error';
    final duration = (snap?.durationMs ?? 0)
        .clamp(1.0, double.infinity)
        .toDouble();
    final sliderValue = (_dragMs ?? snap?.positionMs ?? 0)
        .clamp(0.0, duration)
        .toDouble();
    final canPause =
        snap != null &&
        (snap.state == 'playing' ||
            snap.state == 'paused' ||
            snap.state == 'loading');
    final busy = _busy;

    return Scaffold(
      appBar: AppBar(title: const Text('personal-music · PC 音频探针（S0-04）')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1040),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const Text(
                      'S0-04 探针界面：用于验证真实解码、WASAPI 输出、切歌与 seek；还不是完整曲库/播放列表产品页。音频文件不放入仓库，仅在本机选择。',
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            const Text(
                              '1. 选择音频文件（MP3 / FLAC / WAV / APE / Opus）',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: <Widget>[
                                FilledButton(
                                  onPressed: busy ? null : _pickFiles,
                                  child: const Text('选择音频…'),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    _paths.isEmpty
                                        ? '尚未选择文件'
                                        : '已选择 ${_paths.length} 个文件',
                                  ),
                                ),
                              ],
                            ),
                            if (_paths.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 8),
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxHeight: 120,
                                ),
                                child: SingleChildScrollView(
                                  child: SelectableText(
                                    _paths
                                        .map((path) => _fileName(path))
                                        .join('\n'),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF4A5551),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            const Text(
                              '2. 输出与播放控制',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: DropdownButtonFormField<String>(
                                    initialValue:
                                        _selectedDeviceId ??
                                        _followSystemDefault,
                                    decoration: const InputDecoration(
                                      labelText: '输出设备',
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                    items: <DropdownMenuItem<String>>[
                                      const DropdownMenuItem<String>(
                                        value: _followSystemDefault,
                                        child: Text('跟随系统默认输出'),
                                      ),
                                      for (final device in _devices)
                                        DropdownMenuItem<String>(
                                          value: _deviceSelector(device),
                                          child: Text(
                                            '#${device.index} ${device.name}${device.isDefault ? '（当前默认）' : ''}',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                    ],
                                    onChanged: busy
                                        ? null
                                        : (value) => setState(() {
                                            _selectedDeviceId =
                                                value == _followSystemDefault
                                                ? null
                                                : value;
                                          }),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton(
                                  onPressed: busy ? null : _refreshDevices,
                                  child: const Text('刷新设备'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('列表循环（长稳测试用；对所选文件反复播放）'),
                              value: _looping,
                              onChanged: busy
                                  ? null
                                  : (value) => setState(() => _looping = value),
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: <Widget>[
                                FilledButton(
                                  onPressed: busy || _paths.isEmpty
                                      ? null
                                      : _play,
                                  child: const Text('加载并播放'),
                                ),
                                OutlinedButton(
                                  onPressed: busy || !canPause
                                      ? null
                                      : _togglePause,
                                  child: Text(
                                    snap?.paused == true ? '继续' : '暂停',
                                  ),
                                ),
                                OutlinedButton(
                                  onPressed:
                                      busy ||
                                          snap == null ||
                                          snap.state == 'ended' ||
                                          snap.state == 'error'
                                      ? null
                                      : _next,
                                  child: const Text('下一首'),
                                ),
                                OutlinedButton(
                                  onPressed: busy || idle ? null : _stop,
                                  child: const Text('停止'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Text(
                              '3. 播放状态  ·  ${snap == null ? '未初始化' : _stateLabel(snap)}',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            if ((_uiError ?? snap?.error ?? '').isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: SelectableText(
                                  _uiError ?? snap?.error ?? '',
                                  style: const TextStyle(
                                    color: Color(0xFFB3261E),
                                  ),
                                ),
                              ),
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    snap == null || snap.trackName.isEmpty
                                        ? '未在播放'
                                        : (snap.trackCount > 0
                                                  ? '${snap.trackIndex}/${snap.trackCount}  '
                                                  : '') +
                                              snap.trackName,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Text(
                                  '${formatPosition(_dragMs ?? snap?.positionMs ?? 0)} / ${formatPosition(snap?.durationMs ?? 0)}',
                                ),
                              ],
                            ),
                            Slider(
                              value: sliderValue,
                              max: duration,
                              onChanged: (busy || idle)
                                  ? null
                                  : (value) => setState(() => _dragMs = value),
                              onChangeEnd: (busy || idle)
                                  ? null
                                  : (value) {
                                      setState(() => _dragMs = value);
                                      unawaited(_seek(value));
                                    },
                            ),
                            if (snap != null) ...<Widget>[
                              _infoRow(
                                '当前文件',
                                snap.trackPath.isEmpty ? '—' : snap.trackPath,
                              ),
                              _infoRow(
                                '输出设备',
                                snap.deviceName.isEmpty ? '—' : snap.deviceName,
                              ),
                              _infoRow(
                                '源采样率 / 声道',
                                '${snap.sourceRate} Hz / ${snap.sourceChannels} ch',
                              ),
                              _infoRow(
                                '输出流',
                                snap.streamRate == 0
                                    ? '—'
                                    : '${snap.streamRate} Hz / ${snap.streamChannels} ch / ${snap.outputFormat}',
                              ),
                              _infoRow(
                                '流打开 / 重建 / 复用',
                                '${snap.streamOpenCount} / ${snap.rebuildCount} / ${snap.streamReuseCount}',
                              ),
                              _infoRow(
                                '流错误 / 结束',
                                '${snap.streamErrors} / ${snap.finished ? '是' : '否'}',
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
