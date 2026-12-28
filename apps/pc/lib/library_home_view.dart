import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/covers/cover_variants.dart';

String _dateTimeText(DateTime? value) {
  if (value == null) return '尚未扫描';
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}

String _errorText(Object error) {
  if (error is LibraryException) return error.message;
  return error.toString();
}

/// Library home: manual scanning controls + basic album cards (S1-02).
class LibraryHomeView extends StatefulWidget {
  const LibraryHomeView({
    super.key,
    required this.store,
    required this.metadataReader,
    required this.dataVersion,
    required this.onLibraryChanged,
    required this.onOpenAlbum,
  });

  final LibraryStore store;
  final AudioMetadataReader metadataReader;
  final int dataVersion;
  final Future<void> Function() onLibraryChanged;
  final ValueChanged<String> onOpenAlbum;

  @override
  State<LibraryHomeView> createState() => _LibraryHomeViewState();
}

class _LibraryHomeViewState extends State<LibraryHomeView> {
  List<LibraryRoot> _roots = const <LibraryRoot>[];
  List<AlbumSummary> _albums = const <AlbumSummary>[];
  List<ScanSummary> _scanRuns = const <ScanSummary>[];
  List<ScanSummary>? _lastSummaries;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant LibraryHomeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dataVersion != widget.dataVersion) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final token = ++_loadToken;
    try {
      final roots = await widget.store.listRoots();
      final albums = await widget.store.listAlbums();
      final runs = await widget.store.listScanRuns();
      if (!mounted || token != _loadToken) return;
      setState(() {
        _roots = roots;
        _albums = albums;
        _scanRuns = runs;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _loading = false;
        _error = '曲库加载失败：${_errorText(error)}';
      });
    }
  }

  Future<void> _run(
    String action,
    Future<List<ScanSummary>?> Function() work,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final summaries = await work();
      await _load();
      await widget.onLibraryChanged();
      if (mounted) setState(() => _lastSummaries = summaries);
    } catch (error) {
      if (mounted) {
        setState(() => _error = '$action失败：${_errorText(error)}');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addRoot() async {
    if (_busy) return;
    String? directory;
    try {
      directory = await getDirectoryPath(confirmButtonText: '添加文件夹');
    } catch (error) {
      if (mounted) setState(() => _error = '选择文件夹失败：${_errorText(error)}');
      return;
    }
    if (directory == null || !mounted) return;
    await _run('添加文件夹', () async {
      final root = await widget.store.addRoot(directory!);
      return <ScanSummary>[
        await widget.store.rescanRoot(root.id, widget.metadataReader),
      ];
    });
  }

  Future<void> _rescanAll() =>
      _run('重新扫描全部', () => widget.store.rescanAll(widget.metadataReader));

  Future<void> _rescanRoot(LibraryRoot root) => _run(
    '重新扫描',
    () async => <ScanSummary>[
      await widget.store.rescanRoot(root.id, widget.metadataReader),
    ],
  );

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

  Widget _rootSection() {
    if (_roots.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Card(
        margin: EdgeInsets.zero,
        child: ExpansionTile(
          key: const Key('roots-expansion'),
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          title: Text('曲库文件夹（${_roots.length}） · 扫描历史 ${_scanRuns.length} 条'),
          children: <Widget>[
            for (final root in _roots)
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          root.path,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '上次扫描 ${_dateTimeText(root.lastScanAt)}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF5D6B66),
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    key: ValueKey<String>('root-rescan-${root.id}'),
                    onPressed: _busy ? null : () => _rescanRoot(root),
                    child: const Text('重新扫描'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _albumCover(AlbumSummary album, double size) {
    final coverPath = widget.store.albumCoverFilePath(
      album,
      size: coverVariantSizeFor(size),
    );
    if (coverPath != null) {
      final file = File(coverPath);
      if (file.existsSync()) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.file(
            file,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) =>
                _albumPlaceholder(size),
          ),
        );
      }
    }
    return _albumPlaceholder(size);
  }

  Widget _albumPlaceholder(double size) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFDCE7E2),
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Icon(Icons.album, size: 36, color: Color(0xFF5B7A6E)),
    );
  }

  Widget _buildAlbums() {
    if (_loading && _albums.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_albums.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('还没有专辑。请在上方添加音乐文件夹并等待扫描完成。'),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: GridView.builder(
        key: const Key('albums-grid'),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 220,
          mainAxisExtent: 224,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: _albums.length,
        itemBuilder: (context, index) {
          final album = _albums[index];
          final title = (album.album ?? '').trim().isEmpty
              ? '未知专辑'
              : album.album!;
          final subtitle = <String>[
            if ((album.albumArtist ?? '').trim().isNotEmpty) album.albumArtist!,
            '${album.trackCount} 首',
          ].join(' · ');
          final canOpen = (album.album ?? '').trim().isNotEmpty;
          return Card(
            key: ValueKey<String>('album-card-${album.album ?? index}'),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: canOpen ? () => widget.onOpenAlbum(album.album!) : null,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Center(child: _albumCover(album, 132)),
                    const SizedBox(height: 8),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF5D6B66),
                      ),
                    ),
                    if (canOpen) const Spacer(),
                    if (canOpen)
                      const Text(
                        '点击在“所有歌曲”中查看',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF5D6B66),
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

  @override
  Widget build(BuildContext context) {
    final summary = _summaryLine();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  const Text(
                    '音乐库',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 12),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      '专辑 ${_albums.length} · 曲库根 ${_roots.length}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF5D6B66),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  FilledButton(
                    key: const Key('library-add-root'),
                    onPressed: _busy ? null : _addRoot,
                    child: const Text('添加音乐文件夹'),
                  ),
                  OutlinedButton(
                    key: const Key('library-rescan-all'),
                    onPressed: _busy || _roots.isEmpty ? null : _rescanAll,
                    child: const Text('重新扫描全部'),
                  ),
                  const Text(
                    '手动添加/重扫，读取标签与封面；不自动监听文件变化。',
                    style: TextStyle(fontSize: 12, color: Color(0xFF5D6B66)),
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
                const SizedBox(height: 6),
                Text(
                  _error!,
                  key: const Key('library-error'),
                  style: const TextStyle(color: Color(0xFFB3261E)),
                ),
              ],
              if (summary.isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  summary,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
              _rootSection(),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(child: _buildAlbums()),
      ],
    );
  }
}
