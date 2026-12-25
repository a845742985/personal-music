import 'dart:async';
import 'dart:io';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/all_songs_page.dart';
import 'package:personal_music_pc/audio_probe_page.dart';
import 'package:personal_music_pc/library_home_view.dart';
import 'package:personal_music_pc/library_prefs.dart';
import 'package:personal_music_pc/pc_metadata_reader.dart';
import 'package:personal_music_pc/playback/audio_backend.dart';
import 'package:personal_music_pc/playback/now_playing_page.dart';
import 'package:personal_music_pc/playback/output_device.dart';
import 'package:personal_music_pc/playback/playback_controller.dart';
import 'package:personal_music_pc/playback/player_bar.dart';
import 'package:personal_music_pc/playback/queue_panel.dart';
import 'package:personal_music_pc/settings_page.dart';

enum _HomeView { libraryAlbums, allSongs, settings }

String _errorMessage(Object error) {
  if (error is LibraryException) return error.message;
  return error.toString();
}

/// PC S1-02 shell: sidebar (音乐库 / 所有歌曲) + shared library tabs + pages.
/// Also owns the persistent database, sort prefs, and the current-playback bridge.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    this.storeFactory,
    this.metadataReader,
    this.prefsStore,
    this.currentTrack,
    this.playTrackOverride,
    this.audioBackend,
    this.playbackRandom,
    this.outputMonitor,
    this.pageSize = 50,
  });

  /// Test seams; production uses LOCALAPPDATA/PM_PC_DATA_DIR and FRB.
  final Future<LibraryStore> Function()? storeFactory;
  final AudioMetadataReader? metadataReader;
  final LibraryPrefsStore? prefsStore;
  final ValueListenable<PcCurrentTrack?>? currentTrack;
  final Future<void> Function(LibraryTrack track)? playTrackOverride;
  final AudioBackend? audioBackend;
  final Random? playbackRandom;
  final OutputMonitor? outputMonitor;
  final int pageSize;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  LibraryStore? _store;
  LibraryPrefsStore? _prefs;
  bool _opening = true;
  String? _openError;
  _HomeView _view = _HomeView.allSongs;
  int _trackCount = 0;
  Map<String, LibraryRoot> _rootsById = <String, LibraryRoot>{};
  int _dataVersion = 0;
  String _initialAllSongsSearch = '';
  Future<bool> Function()? _leaveGuard;
  PlaybackController? _playback;
  bool _queueOpen = false;

  AudioMetadataReader get _reader =>
      widget.metadataReader ?? readAudioMetadataWithFrb;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    _playback?.dispose();
    super.dispose();
  }

  String _dataBaseDirectory() {
    final override = Platform.environment['PM_PC_DATA_DIR'];
    if (override != null && override.trim().isNotEmpty) {
      return override.trim();
    }
    final local = Platform.environment['LOCALAPPDATA'];
    if (local == null || local.trim().isEmpty) {
      throw StateError('无法定位 LOCALAPPDATA 应用数据目录');
    }
    return p.join(local, 'personal-music');
  }

  Future<void> _open() async {
    if (mounted) {
      setState(() {
        _opening = true;
        _openError = null;
      });
    }
    try {
      String? base;
      if (widget.storeFactory == null || widget.prefsStore == null) {
        base = _dataBaseDirectory();
      }
      final LibraryStore store;
      if (widget.storeFactory != null) {
        store = await widget.storeFactory!();
      } else {
        final dir = Directory(base!);
        await dir.create(recursive: true);
        final covers = Directory(p.join(dir.path, 'covers'));
        await covers.create(recursive: true);
        store = await LibraryStore.open(
          databasePath: p.join(dir.path, 'library.sqlite'),
          coverCacheDir: covers.path,
        );
      }
      final prefs =
          widget.prefsStore ??
          LibraryPrefsStore(File(p.join(base!, 'library_view.json')));
      final roots = await store.listRoots();
      final count = await store.countTracks();
      final rootsById = <String, LibraryRoot>{
        for (final root in roots) root.id: root,
      };
      final controller = PlaybackController(
        store: store,
        backend: widget.audioBackend ?? const FrbAudioBackend(),
        pathResolver: (track) {
          final root = _rootsById[track.rootId] ?? rootsById[track.rootId];
          if (root == null) {
            throw StateError('找不到曲目对应曲库根目录');
          }
          return libraryTrackFilePath(root, track);
        },
        random: widget.playbackRandom,
        outputMonitor: widget.outputMonitor,
        outputPrefs: widget.outputMonitor == null ? null : prefs,
        onNotice: _showNotice,
      );
      await controller.initialize();
      if (!mounted) {
        controller.dispose();
        return;
      }
      final previous = _playback;
      setState(() {
        _store = store;
        _prefs = prefs;
        _playback = controller;
        _queueOpen = false;
        _rootsById = rootsById;
        _trackCount = count;
        _opening = false;
        _openError = null;
      });
      previous?.dispose();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _opening = false;
        _openError = '打开曲库失败：${_errorMessage(error)}';
      });
    }
  }

  Future<void> _onLibraryChanged() async {
    final store = _store;
    if (store == null) return;
    try {
      final roots = await store.listRoots();
      final count = await store.countTracks();
      if (!mounted) return;
      setState(() {
        _rootsById = <String, LibraryRoot>{
          for (final root in roots) root.id: root,
        };
        _trackCount = count;
        _dataVersion++;
      });
      await _playback?.reloadLibrary();
    } catch (_) {
      // Keep the current view usable; a later refresh/retry can recover.
    }
  }

  Future<bool> _canLeaveCurrent() async {
    final guard = _leaveGuard;
    if (guard == null) return true;
    return guard();
  }

  Future<void> _navigate(_HomeView target, {String initialSearch = ''}) async {
    if (_view == target) return;
    final allowed = await _canLeaveCurrent();
    if (!allowed || !mounted) return;
    setState(() {
      _view = target;
      _initialAllSongsSearch = initialSearch;
    });
  }

  Future<void> _openAlbum(String album) async {
    if (album.trim().isEmpty) return;
    final allowed = await _canLeaveCurrent();
    if (!allowed || !mounted) return;
    setState(() {
      _view = _HomeView.allSongs;
      _initialAllSongsSearch = album;
    });
  }

  Future<void> _openProbe() async {
    final allowed = await _canLeaveCurrent();
    if (!allowed || !mounted) return;
    await _playback?.suspendForExternalAudio();
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const PcAudioProbePage()));
  }

  Future<void> _playTrack(LibraryTrack track) async {
    if (widget.playTrackOverride != null) {
      await widget.playTrackOverride!(track);
      return;
    }
    await _playback?.playFromLibrary(track);
  }

  void _showNotice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openNowPlaying() async {
    final playback = _playback;
    final store = _store;
    if (playback == null || store == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NowPlayingPage(controller: playback, store: store),
      ),
    );
  }

  void _toggleQueue() {
    if (_playback == null) return;
    setState(() => _queueOpen = !_queueOpen);
  }

  Widget _navItem({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? const Color(0xFFDCEBE4) : Colors.transparent,
        child: InkWell(
          key: key,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSidebar() {
    return Container(
      width: 216,
      color: const Color(0xFFF4F6F5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 18, 16, 14),
            child: Text(
              'personal-music',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          _navItem(
            key: const Key('nav-library'),
            label: '音乐库',
            selected: _view == _HomeView.libraryAlbums,
            onTap: () => unawaited(_navigate(_HomeView.libraryAlbums)),
          ),
          _navItem(
            key: const Key('nav-all-songs'),
            label: '所有歌曲 ($_trackCount)',
            selected: _view == _HomeView.allSongs,
            onTap: () => unawaited(_navigate(_HomeView.allSongs)),
          ),
          _navItem(
            key: const Key('nav-settings'),
            label: '设置',
            selected: _view == _HomeView.settings,
            onTap: () => unawaited(_navigate(_HomeView.settings)),
          ),
          const Spacer(),
          const Divider(height: 1),
          _navItem(
            key: const Key('nav-audio-probe'),
            label: '音频探针（调试）',
            selected: false,
            onTap: () => unawaited(_openProbe()),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Text(
              'S1-04：输出设备（PC1）',
              style: TextStyle(fontSize: 11, color: Color(0xFF71807A)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _topTab({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        key: key,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? const Color(0xFF2F6B5F) : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? const Color(0xFF2F6B5F) : null,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabBar() {
    final songs = _view == _HomeView.allSongs;
    return Container(
      alignment: Alignment.centerLeft,
      decoration: const BoxDecoration(
        color: Color(0xFFF4F6F5),
        border: Border(bottom: BorderSide(color: Color(0xFFD7E2DC))),
      ),
      child: Row(
        children: <Widget>[
          _topTab(
            key: const Key('tab-albums'),
            label: '专辑',
            selected: !songs,
            onTap: () => unawaited(_navigate(_HomeView.libraryAlbums)),
          ),
          _topTab(
            key: const Key('tab-songs'),
            label: '歌曲',
            selected: songs,
            onTap: () => unawaited(_navigate(_HomeView.allSongs)),
          ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    final store = _store;
    final prefs = _prefs;
    final playback = _playback;
    if (store == null || prefs == null || playback == null) {
      return const SizedBox.shrink();
    }
    if (_view == _HomeView.settings) {
      return SettingsPage(controller: playback);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildTabBar(),
        Expanded(
          child: _view == _HomeView.allSongs
              ? AllSongsPage(
                  store: store,
                  prefs: prefs,
                  currentTrack: widget.currentTrack ?? playback.currentInfo,
                  onPlayTrack: _playTrack,
                  onLeaveGuardChanged: (guard) => _leaveGuard = guard,
                  dataVersion: _dataVersion,
                  initialSearch: _initialAllSongsSearch,
                  pageSize: widget.pageSize,
                )
              : LibraryHomeView(
                  store: store,
                  metadataReader: _reader,
                  dataVersion: _dataVersion,
                  onLibraryChanged: _onLibraryChanged,
                  onOpenAlbum: (album) => unawaited(_openAlbum(album)),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_opening) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_openError != null || _store == null || _playback == null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(_openError ?? '曲库未能初始化'),
              const SizedBox(height: 8),
              FilledButton(
                key: const Key('retry-open-library'),
                onPressed: () => unawaited(_open()),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    final playback = _playback!;
    final store = _store!;
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: <Widget>[
            Column(
              children: <Widget>[
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _buildSidebar(),
                      const VerticalDivider(width: 1),
                      Expanded(child: _buildContent()),
                    ],
                  ),
                ),
                PlayerBar(
                  controller: playback,
                  store: store,
                  queueOpen: _queueOpen,
                  onToggleQueue: _toggleQueue,
                  onOpenNowPlaying: () => unawaited(_openNowPlaying()),
                ),
              ],
            ),
            if (_queueOpen)
              Positioned(
                top: 16,
                right: 16,
                bottom: 112,
                child: SizedBox(
                  width: 400,
                  child: QueuePanel(
                    controller: playback,
                    store: store,
                    onClose: () => setState(() => _queueOpen = false),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
