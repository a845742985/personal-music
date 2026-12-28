import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/covers/cover_variants.dart';
import 'package:personal_music_pc/audio_probe_page.dart';
import 'package:personal_music_pc/pc_metadata_reader.dart';

String _formatMs(int? ms) {
  if (ms == null || ms < 0) return '--:--';
  final totalSeconds = ms ~/ 1000;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

String _formatDateTime(DateTime? value) {
  if (value == null) return '尚未扫描';
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}

String _errorMessage(Object error) {
  if (error is LibraryException) return error.message;
  return error.toString();
}

/// S1-01 library view: manual roots, manual rescan and a track list with metadata/cover.
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, this.storeFactory, this.metadataReader});

  /// Tests can inject an already configured store; production opens LOCALAPPDATA.
  final Future<LibraryStore> Function()? storeFactory;
  final AudioMetadataReader? metadataReader;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  LibraryStore? _store;
  List<LibraryRoot> _roots = const <LibraryRoot>[];
  List<LibraryTrack> _tracks = const <LibraryTrack>[];
  List<ScanSummary> _scanRuns = const <ScanSummary>[];
  List<ScanSummary>? _lastSummaries;
  bool _opening = true;
  bool _busy = false;
  String? _error;

  AudioMetadataReader get _reader =>
      widget.metadataReader ?? readAudioMetadataWithFrb;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<LibraryStore> _openDefaultStore() async {
    final override = Platform.environment['PM_PC_DATA_DIR'];
    final String base;
    if (override != null && override.trim().isNotEmpty) {
      base = override;
    } else {
      final local = Platform.environment['LOCALAPPDATA'];
      if (local == null || local.trim().isEmpty) {
        throw StateError('无法定位 LOCALAPPDATA 应用数据目录');
      }
      base = p.join(local, 'personal-music');
    }
    await Directory(base).create(recursive: true);
    final covers = Directory(p.join(base, 'covers'));
    await covers.create(recursive: true);
    return LibraryStore.open(
      databasePath: p.join(base, 'library.sqlite'),
      coverCacheDir: covers.path,
    );
  }

  Future<void> _open() async {
    try {
      final store = widget.storeFactory != null
          ? await widget.storeFactory!()
          : await _openDefaultStore();
      _store = store;
      await _reload(store);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = '打开音乐库失败：${_errorMessage(error)}';
          _opening = false;
        });
      }
      return;
    }
    if (mounted) setState(() => _opening = false);
  }

  Future<void> _reload(LibraryStore store) async {
    final roots = await store.listRoots();
    final tracks = await store.listTracks();
    final scans = await store.listScanRuns();
    if (!mounted) return;
    setState(() {
      _roots = roots;
      _tracks = tracks;
      _scanRuns = scans;
    });
  }

  Future<void> _run(
    String action,
    Future<List<ScanSummary>?> Function(LibraryStore store) work,
  ) async {
    final store = _store;
    if (store == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final summaries = await work(store);
      await _reload(store);
      if (mounted) setState(() => _lastSummaries = summaries);
    } catch (error) {
      if (mounted) {
        setState(() => _error = '$action失败：${_errorMessage(error)}');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addRoot() async {
    final store = _store;
    if (store == null || _busy) return;
    String? directory;
    try {
      directory = await getDirectoryPath(confirmButtonText: '添加文件夹');
    } catch (error) {
      if (mounted) setState(() => _error = '选择文件夹失败：${_errorMessage(error)}');
      return;
    }
    if (directory == null || !mounted) return;
    await _run('添加文件夹', (store) async {
      final root = await store.addRoot(directory!);
      return <ScanSummary>[await store.rescanRoot(root.id, _reader)];
    });
  }

  Future<void> _rescanAll() =>
      _run('重新扫描全部', (store) => store.rescanAll(_reader));

  Future<void> _rescanRoot(LibraryRoot root) => _run(
    '重新扫描',
    (store) async => <ScanSummary>[await store.rescanRoot(root.id, _reader)],
  );

  Future<void> _openProbe() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const PcAudioProbePage()));
  }

  String _summaryLine() {
    final summaries = _lastSummaries;
    if (summaries == null || summaries.isEmpty) return '';
    int added = 0, updated = 0, unchanged = 0, missing = 0, errors = 0;
    for (final summary in summaries) {
      added += summary.added;
      updated += summary.updated;
      unchanged += summary.unchanged;
      missing += summary.missing;
      errors += summary.errors;
    }
    return '本次扫描：新增 $added / 更新 $updated / 未变 $unchanged / 缺失 $missing / 错误 $errors';
  }

  Widget _trackLeading(LibraryStore store, LibraryTrack track) {
    final coverPath = store.coverFilePath(track, size: coverVariantSizeFor(44));
    if (coverPath != null) {
      final file = File(coverPath);
      if (file.existsSync()) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Image.file(
            file,
            width: 44,
            height: 44,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) =>
                _placeholderCover(track),
          ),
        );
      }
    }
    return _placeholderCover(track);
  }

  Widget _placeholderCover(LibraryTrack track) {
    final title = track.title.trim();
    final text = title.isEmpty ? '?' : title.substring(0, 1);
    return Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFDCE7E2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
    );
  }

  Widget _buildRoots() {
    if (_roots.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text('尚未添加音乐文件夹。请点击“添加音乐文件夹”手动选择；本轮不自动监听文件变化。'),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 170),
      child: SingleChildScrollView(
        child: Column(
          children: <Widget>[
            for (final root in _roots)
              Builder(
                builder: (context) {
                  final trackCount = _tracks
                      .where((t) => t.rootId == root.id)
                      .length;
                  final missingCount = _tracks
                      .where((t) => t.rootId == root.id && t.isMissing)
                      .length;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                root.path,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13),
                              ),
                              Text(
                                '曲目 $trackCount（缺失 $missingCount） · 上次扫描 ${_formatDateTime(root.lastScanAt)}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF5D6B66),
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: _busy ? null : () => _rescanRoot(root),
                          child: const Text('重新扫描'),
                        ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTracks() {
    final store = _store!;
    if (_tracks.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('曲库为空。添加文件夹并完成扫描后，曲目会显示在这里。'),
        ),
      );
    }
    return ListView.separated(
      itemCount: _tracks.length,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final track = _tracks[index];
        final subtitleParts = <String>[
          if ((track.artist ?? '').isNotEmpty) track.artist!,
          if ((track.album ?? '').isNotEmpty) track.album!,
          _formatMs(track.durationMs),
          if (track.isMissing) '文件缺失',
        ];
        return ListTile(
          dense: true,
          leading: _trackLeading(store, track),
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: track.isMissing ? const Color(0xFF9A6A00) : null,
            ),
          ),
          subtitle: Text(
            subtitleParts.join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Text(
            _formatMs(track.durationMs),
            style: const TextStyle(fontSize: 12, color: Color(0xFF5D6B66)),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final missingCount = _tracks.where((t) => t.isMissing).length;
    final summary = _summaryLine();
    return Scaffold(
      appBar: AppBar(
        title: const Text('personal-music · 音乐库（S1-01）'),
        actions: <Widget>[
          TextButton(onPressed: _openProbe, child: const Text('音频探针')),
        ],
      ),
      body: _opening
          ? const Center(child: CircularProgressIndicator())
          : _store == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SelectableText(_error ?? '音乐库未能初始化'),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const Text(
                        'S1-01 曲库探针：手动添加文件夹与重扫；读取标签/封面；不自动监听。文件缺失会保留曲目与 ID。',
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          FilledButton(
                            onPressed: _busy ? null : _addRoot,
                            child: const Text('添加音乐文件夹'),
                          ),
                          OutlinedButton(
                            onPressed: _busy || _roots.isEmpty
                                ? null
                                : _rescanAll,
                            child: const Text('重新扫描全部'),
                          ),
                        ],
                      ),
                      if (_busy) ...<Widget>[
                        const SizedBox(height: 8),
                        const LinearProgressIndicator(),
                        const SizedBox(height: 4),
                        const Text('正在扫描，请稍候…'),
                      ],
                      if (_error != null) ...<Widget>[
                        const SizedBox(height: 8),
                        SelectableText(
                          _error!,
                          style: const TextStyle(color: Color(0xFFB3261E)),
                        ),
                      ],
                      if (summary.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          summary,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                      if (_scanRuns.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '扫描历史 ${_scanRuns.length} 条',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF5D6B66),
                            ),
                          ),
                        ),
                      const SizedBox(height: 8),
                      _buildRoots(),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Text(
                    '曲目 ${_tracks.length}（缺失 $missingCount）',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(child: _buildTracks()),
              ],
            ),
    );
  }
}
