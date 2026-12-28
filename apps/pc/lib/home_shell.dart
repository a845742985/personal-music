import 'dart:async';
import 'dart:io';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:pm_update/pm_update.dart';
import 'package:personal_music_pc/about/update_disclosure_dialog.dart';
import 'package:personal_music_pc/all_songs_page.dart';
import 'package:personal_music_pc/app_info.dart';
import 'package:personal_music_pc/audio_probe_page.dart';
import 'package:personal_music_pc/collections/favorites_page.dart';
import 'package:personal_music_pc/collections/recent_page.dart';
import 'package:personal_music_pc/favorites/favorites_controller.dart';
import 'package:personal_music_pc/library_home_view.dart';
import 'package:personal_music_pc/library_prefs.dart';
import 'package:personal_music_pc/pc_metadata_reader.dart';
import 'package:personal_music_pc/playback/audio_backend.dart';
import 'package:personal_music_pc/playback/now_playing_page.dart';
import 'package:personal_music_pc/playback/output_device.dart';
import 'package:personal_music_pc/playback/playback_controller.dart';
import 'package:personal_music_pc/playback/player_bar.dart';
import 'package:personal_music_pc/playback/queue_panel.dart';
import 'package:personal_music_pc/pc_data_directory.dart';
import 'package:personal_music_pc/playlists/playlist_detail_page.dart';
import 'package:personal_music_pc/playlists/playlist_dialogs.dart';
import 'package:personal_music_pc/remote/remote_access_host.dart';
import 'package:personal_music_pc/remote/remote_host_controller.dart';
import 'package:personal_music_pc/settings_page.dart';
import 'package:personal_music_pc/update/external_opener.dart';
import 'package:personal_music_pc/upload/upload_recovery_controller.dart';
import 'package:personal_music_pc/upload/upload_ui_helpers.dart';

enum _HomeView {
  libraryAlbums,
  allSongs,
  recent,
  favorites,
  playlist,
  settings,
}

enum _SidebarPlaylistAction { edit, delete }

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
    this.updateController,
    this.appInfo = AppInfo.current,
    this.openExternalUrl,
    this.updateClock,
    this.uploadPlatform,
    this.uploadService,
    this.uploadWriteProbe,
    this.pickUploadDirectory,
    this.openUploadFolder,
    this.uploadFolderExists,
    this.rescanUploadRoot,
    this.uploadClock,
    this.remoteAccessFactory,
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

  /// Optional update core controller created by the app owner (main / tests).
  /// HomeShell attaches its listener, drives the first-run disclosure and
  /// notices, but never owns or disposes it. Null (the default for existing
  /// tests and embedded use) keeps update checking disabled: no disclosure,
  /// no automatic request and an About card that says updates are unavailable.
  final UpdateController? updateController;

  /// Build-time app identity shown in About (injectable for tests).
  final AppInfo appInfo;

  /// Injectable external opener for repository/Releases buttons (tests).
  final ExternalUrlOpener? openExternalUrl;

  /// Injectable clock shared with the About card's manual cooldown display.
  final UpdateClock? updateClock;

  /// Optional upload platform (production: main passes
  /// `const FrbUploadPlatform()`). When set, HomeShell creates exactly one
  /// UploadService per opened store and runs startup recovery after the store
  /// is open; null plus no [uploadService] keeps upload UI disabled.
  final UploadPlatform? uploadPlatform;

  /// Optional pre-built upload service (tests/other callers own it). HomeShell
  /// still runs startup recovery for it and never creates a second instance.
  final UploadService? uploadService;

  /// Optional write probe for validation/save (tests); null uses the default.
  final UploadWriteProbe? uploadWriteProbe;

  /// Injectable upload directory picker/opener/existence check for tests.
  final UploadDirectoryPicker? pickUploadDirectory;
  final UploadFolderOpener? openUploadFolder;
  final UploadFolderExists? uploadFolderExists;

  /// Injectable rescan for a newly created upload root (tests); production
  /// rescans with the shared metadata reader and refreshes the shell.
  final UploadRootRescanner? rescanUploadRoot;

  /// Clock injected into UploadService and the upload task list (tests).
  final DateTime Function()? uploadClock;

  /// Optional factory for the embedded remote-access host (design §8). Null
  /// (existing tests and embedded uses) hides the 远程访问 settings section
  /// and never starts a server. Production (main) wires [RemoteHostController];
  /// HomeShell creates one host per successful library open, calls
  /// `initialize()` without blocking the UI, and disposes the previous host
  /// when the library is reopened or the shell unmounts.
  final RemoteAccessHostFactory? remoteAccessFactory;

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
  FavoritesController? _favorites;
  UploadService? _uploadService;
  UploadRecoveryController? _uploadRecovery;
  RemoteAccessHost? _remoteAccess;
  bool _queueOpen = false;
  List<PlaylistSummary> _playlists = const <PlaylistSummary>[];
  String? _selectedPlaylistId;
  int _playlistOpenNonce = 0;
  _HomeView _viewBeforePlaylist = _HomeView.allSongs;

  // Update-check UI coordination. The controller itself is owned elsewhere.
  bool _updateFlowStarted = false;
  bool _updateWasChecking = false;
  bool _scrollToAbout = false;

  AudioMetadataReader get _reader =>
      widget.metadataReader ?? readAudioMetadataWithFrb;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
    final update = widget.updateController;
    if (update != null) {
      update.addListener(_onUpdateChanged);
      // If a check was already in flight when the shell mounted, make sure
      // its completion still consumes the notice.
      _updateWasChecking = update.checking;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_startUpdateFlow());
      });
    }
  }

  @override
  void dispose() {
    widget.updateController?.removeListener(_onUpdateChanged);
    _uploadRecovery?.dispose();
    _uploadRecovery = null;
    _remoteAccess?.dispose();
    _remoteAccess = null;
    _favorites?.dispose();
    _playback?.dispose();
    super.dispose();
  }

  /// Starts preference loading/auto-start in the background. The host reports
  /// failures through its own view (shown in the 远程访问 settings section),
  /// so initialization must never block or break the library UI.
  Future<void> _initializeRemoteAccess(RemoteAccessHost host) async {
    try {
      await host.initialize();
    } catch (_) {
      // Fail closed in the UI; the section stays at its last view state.
    }
  }

  String _dataBaseDirectory() {
    return defaultPcDataDirectory();
  }

  Future<void> _open() async {
    if (mounted) {
      setState(() {
        _opening = true;
        _openError = null;
      });
    }
    UploadRecoveryController? pendingRecovery;
    try {
      String? base;
      if (widget.storeFactory == null ||
          widget.prefsStore == null ||
          widget.remoteAccessFactory != null) {
        base = _dataBaseDirectory();
      }
      final uploadPlatform = widget.uploadPlatform;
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
          uploadPlatform: uploadPlatform,
          uploadWriteProbe: widget.uploadWriteProbe,
        );
      }
      // Upload service + startup recovery: created once per opened store,
      // after LibraryStore.open and before the settings page can list tasks.
      // Recovery runs in the background; failures are surfaced (and retryable)
      // in the settings 媒体库 section and never block playback/library UI.
      final uploadService =
          widget.uploadService ??
          (uploadPlatform == null
              ? null
              : UploadService(
                  store: store,
                  platform: uploadPlatform,
                  metadataReader: _reader,
                  writeProbe: widget.uploadWriteProbe,
                  clock: widget.uploadClock,
                ));
      if (uploadService != null) {
        pendingRecovery = UploadRecoveryController(
          run: uploadService.recoverAndCleanup,
        );
        unawaited(pendingRecovery.start());
      }
      final prefs =
          widget.prefsStore ??
          LibraryPrefsStore(File(p.join(base!, 'library_view.json')));
      final roots = await store.listRoots();
      final count = await store.countTracks();
      List<PlaylistSummary> playlists = const <PlaylistSummary>[];
      try {
        playlists = await store.listPlaylists();
      } catch (_) {
        // Keep the rest of the shell usable; playlists can recover on reload.
      }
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
        eqPrefs: prefs,
        onNotice: _showNotice,
      );
      await controller.initialize();
      final favorites = FavoritesController.fromStore(store);
      await favorites.load();
      if (!mounted) {
        pendingRecovery?.dispose();
        pendingRecovery = null;
        favorites.dispose();
        controller.dispose();
        return;
      }
      final previous = _playback;
      final previousFavorites = _favorites;
      final previousUploadRecovery = _uploadRecovery;
      final previousRemoteAccess = _remoteAccess;
      final uploadRecovery = pendingRecovery;
      RemoteAccessHost? remoteAccess;
      final remoteAccessFactory = widget.remoteAccessFactory;
      if (remoteAccessFactory != null) {
        try {
          remoteAccess = remoteAccessFactory(
            store: store,
            uploadService: uploadService,
            dataDir: base ?? _dataBaseDirectory(),
          );
        } catch (_) {
          // Remote access is optional; never fail the library open over it.
          remoteAccess = null;
        }
      }
      setState(() {
        _store = store;
        _prefs = prefs;
        _playback = controller;
        _favorites = favorites;
        _uploadService = uploadService;
        _uploadRecovery = uploadRecovery;
        _remoteAccess = remoteAccess;
        _queueOpen = false;
        _rootsById = rootsById;
        _trackCount = count;
        _playlists = playlists;
        _opening = false;
        _openError = null;
      });
      pendingRecovery = null;
      previous?.dispose();
      previousFavorites?.dispose();
      previousUploadRecovery?.dispose();
      previousRemoteAccess?.dispose();
      if (remoteAccess != null) {
        unawaited(_initializeRemoteAccess(remoteAccess));
      }
      if (uploadRecovery != null) {
        final recovery = uploadRecovery;
        unawaited(
          recovery.settled.then((_) {
            if (!mounted || !identical(_uploadRecovery, recovery)) return;
            if (recovery.succeeded) unawaited(_onLibraryChanged());
          }),
        );
      }
    } catch (error) {
      pendingRecovery?.dispose();
      if (!mounted) return;
      setState(() {
        _opening = false;
        _openError = '打开曲库失败：${_errorMessage(error)}';
      });
    }
  }

  /// Rescans a newly created upload root with the shared metadata reader and
  /// refreshes the shell (roots/track count/playback library view).
  Future<ScanSummary> _rescanUploadRoot(String rootId) async {
    final store = _store;
    if (store == null) {
      throw StateError('曲库尚未就绪');
    }
    final summary = await store.rescanRoot(rootId, _reader);
    if (mounted) await _onLibraryChanged();
    return summary;
  }

  Future<void> _onLibraryChanged() async {
    final store = _store;
    if (store == null) return;
    // A rescan may have replaced or cleared covers. Reclaim now-unreferenced
    // cover files best-effort: the store serializes pruning with scans/writes,
    // never deletes a file still referenced by any track (including missing
    // rows), and this is not awaited so a slow or failing cleanup can neither
    // block the library UI nor change the scan result. Never called from
    // _open(), so startup cannot prune before the library has been scanned.
    unawaited(store.pruneUnreferencedCovers().catchError((Object _) => 0));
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

  void _dismissPlaylistSnackbarOnLeave() {
    if (_view == _HomeView.playlist) {
      ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    }
  }

  Future<void> _navigate(_HomeView target, {String initialSearch = ''}) async {
    if (_view == target) return;
    final allowed = await _canLeaveCurrent();
    if (!allowed || !mounted) return;
    _dismissPlaylistSnackbarOnLeave();
    setState(() {
      _view = target;
      _selectedPlaylistId = null;
      _initialAllSongsSearch = initialSearch;
      _scrollToAbout = false;
    });
  }

  Future<void> _reloadPlaylists() async {
    final store = _store;
    if (store == null) return;
    try {
      final playlists = await store.listPlaylists();
      if (!mounted) return;
      final selectedGone =
          _view == _HomeView.playlist &&
          _selectedPlaylistId != null &&
          !playlists.any((playlist) => playlist.id == _selectedPlaylistId);
      setState(() {
        _playlists = playlists;
        // If the open playlist vanished externally, make the page reload so
        // it leaves any stale detail instead of hiding the deletion.
        if (selectedGone) _playlistOpenNonce++;
      });
    } catch (_) {
      // Keep the last known sidebar list; a later mutation can retry.
    }
  }

  Future<void> _openPlaylist(String playlistId) async {
    if (_view == _HomeView.playlist && _selectedPlaylistId == playlistId) {
      // Re-selecting the open playlist retries loading (e.g. after a transient
      // list failure) without rebuilding the page or losing focus.
      setState(() => _playlistOpenNonce++);
      return;
    }
    final allowed = await _canLeaveCurrent();
    if (!allowed || !mounted) return;
    _dismissPlaylistSnackbarOnLeave();
    setState(() {
      if (_view != _HomeView.playlist) _viewBeforePlaylist = _view;
      _view = _HomeView.playlist;
      _selectedPlaylistId = playlistId;
    });
  }

  Future<void> _onPlaylistDeleted(String playlistId, String name) async {
    final wasSelected =
        _view == _HomeView.playlist && _selectedPlaylistId == playlistId;
    await _reloadPlaylists();
    if (!mounted) return;
    if (wasSelected) {
      _dismissPlaylistSnackbarOnLeave();
      setState(() {
        _selectedPlaylistId = null;
        _view = _viewBeforePlaylist;
      });
    }
    _showNotice('已删除歌单“$name”');
  }

  Future<void> _editPlaylistFromSidebar(PlaylistSummary playlist) async {
    final store = _store;
    if (store == null) return;
    final updated = await showEditPlaylistDialog(
      context,
      store: store,
      playlist: playlist,
    );
    if (!mounted) return;
    await _reloadPlaylists();
    if (updated == null) return;
    if (mounted) _showNotice('歌单信息已保存');
  }

  Future<void> _deletePlaylistFromSidebar(PlaylistSummary playlist) async {
    final store = _store;
    if (store == null) return;
    final outcome = await showDeletePlaylistDialog(
      context,
      store: store,
      playlist: playlist,
    );
    if (!mounted) return;
    if (outcome == null) {
      await _reloadPlaylists();
      return;
    }
    await _onPlaylistDeleted(playlist.id, outcome.name);
  }

  Future<void> _saveQueueAsPlaylist() async {
    final store = _store;
    final playback = _playback;
    if (store == null || playback == null) return;
    var existingNames = _playlists.map((playlist) => playlist.name).toList();
    try {
      final playlists = await store.listPlaylists();
      existingNames = playlists.map((playlist) => playlist.name).toList();
      if (mounted) setState(() => _playlists = playlists);
    } catch (_) {
      // Fall back to the last known names; the form still reports its own errors.
    }
    if (!mounted) return;
    final queueIds = List<String>.of(playback.queueIds);
    final detail = await showSaveQueuePlaylistDialog(
      context,
      store: store,
      queueTrackIds: queueIds,
      existingNames: existingNames,
    );
    if (detail == null || !mounted) return;
    await _reloadPlaylists();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('已保存为歌单“${detail.playlist.name}”'),
        action: SnackBarAction(
          label: '查看',
          onPressed: () {
            if (!mounted) return;
            setState(() => _queueOpen = false);
            unawaited(_openPlaylist(detail.playlist.id));
          },
        ),
      ),
    );
  }

  Future<void> _openAlbum(String album) async {
    if (album.trim().isEmpty) return;
    final allowed = await _canLeaveCurrent();
    if (!allowed || !mounted) return;
    setState(() {
      _view = _HomeView.allSongs;
      _selectedPlaylistId = null;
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

  /// Plays one collection (favorites/recent playable rows) as the queue
  /// context. Tests may keep using the single-track override seam; real
  /// playback always keeps the collection order in the queue.
  Future<void> _playCollection(List<String> ids, String startTrackId) async {
    final override = widget.playTrackOverride;
    if (override != null) {
      final store = _store;
      if (store == null) return;
      final track = await store.getTrack(startTrackId);
      if (track != null) await override(track);
      return;
    }
    await _playback?.startQueueFromIds(ids, startTrackId: startTrackId);
  }

  void _showNotice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  /// First-run update disclosure and startup scheduling.
  ///
  /// No automatic request is scheduled before the disclosure is confirmed.
  /// Development builds never show the disclosure and never schedule an
  /// automatic check; manual checks remain available from About. Any failure
  /// here is swallowed so startup/playback are never blocked.
  Future<void> _startUpdateFlow() async {
    final update = widget.updateController;
    if (!mounted || update == null || _updateFlowStarted) return;
    _updateFlowStarted = true;
    try {
      if (!update.disclosureSeen && !update.isDevBuild) {
        final enable = await showUpdateDisclosureDialog(context);
        if (!mounted) return;
        await update.markDisclosureSeen(autoCheckEnabled: enable);
        if (!mounted) return;
        if (enable) {
          unawaited(update.scheduleStartupAutoCheck());
          // README: when the disclosure is confirmed after the ~15 s startup
          // delay, make up the skipped automatic check. Before 15 s this is
          // `tooEarly` with no side effects; the scheduled delay still fires
          // later. Core gates (single request, once per process, 24 h, rate
          // limit) make the extra call harmless.
          unawaited(update.maybeAutoCheck());
        }
        return;
      }
      if (!update.isDevBuild &&
          update.disclosureSeen &&
          update.autoCheckEnabled) {
        unawaited(update.scheduleStartupAutoCheck());
      }
    } catch (_) {
      // Update checks are best-effort; never break startup or playback.
    }
  }

  /// Consumes a pending per-version notice only after a check has actually
  /// finished (never while `checking` still carries the previous release).
  /// When the About page is open the card shows the version inline, so the
  /// notice is consumed silently to avoid a duplicate reminder.
  void _onUpdateChanged() {
    final update = widget.updateController;
    if (!mounted || update == null) return;
    if (update.checking) {
      _updateWasChecking = true;
      return;
    }
    if (!_updateWasChecking) return;
    _updateWasChecking = false;
    final notice = update.consumeNotice();
    if (notice == null) return;
    if (_view == _HomeView.settings) return;
    _showUpdateNotice(notice);
  }

  /// Non-focus-stealing, dismissible, once-per-version SnackBar.
  ///
  /// The button opens the fixed Releases page only after the user clicks it;
  /// the notice's remote URL data is never followed or rendered.
  void _showUpdateNotice(UpdateNotice notice) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showSnackBar(
      SnackBar(
        key: const Key('update-notice-snackbar'),
        content: Text(
          '发现新版本 v${notice.version}',
          key: const Key('update-notice-text'),
        ),
        showCloseIcon: true,
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: '查看',
          onPressed: () => unawaited(_openUpdateSettingsFromNotice()),
        ),
      ),
    );
  }

  Future<void> _openUpdateSettingsFromNotice() async {
    if (!mounted) return;
    final allowed = await _canLeaveCurrent();
    if (!allowed || !mounted) return;
    _dismissPlaylistSnackbarOnLeave();
    setState(() {
      _view = _HomeView.settings;
      _selectedPlaylistId = null;
      _initialAllSongsSearch = '';
      _scrollToAbout = true;
    });
  }

  Future<void> _openNowPlaying() async {
    final playback = _playback;
    final store = _store;
    final favorites = _favorites;
    if (playback == null || store == null || favorites == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NowPlayingPage(
          controller: playback,
          store: store,
          favorites: favorites,
          onPlaylistsChanged: () => unawaited(_reloadPlaylists()),
        ),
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

  Widget _playlistNavItem(PlaylistSummary playlist) {
    final selected =
        _view == _HomeView.playlist && _selectedPlaylistId == playlist.id;
    return _SidebarPlaylistItem(
      playlist: playlist,
      selected: selected,
      onOpen: () => unawaited(_openPlaylist(playlist.id)),
      onEdit: () => unawaited(_editPlaylistFromSidebar(playlist)),
      onDelete: () => unawaited(_deletePlaylistFromSidebar(playlist)),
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
            key: const Key('nav-recent'),
            label: '最近播放',
            selected: _view == _HomeView.recent,
            onTap: () => unawaited(_navigate(_HomeView.recent)),
          ),
          _navItem(
            key: const Key('nav-favorites'),
            label: '收藏',
            selected: _view == _HomeView.favorites,
            onTap: () => unawaited(_navigate(_HomeView.favorites)),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text(
              '歌单',
              key: Key('sidebar-playlists-title'),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Color(0xFF71807A),
              ),
            ),
          ),
          if (_playlists.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 16, 8),
              child: Text(
                '还没有歌单',
                key: Key('sidebar-playlists-empty'),
                style: TextStyle(fontSize: 12, color: Color(0xFF8A9691)),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                key: const Key('sidebar-playlists'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (final playlist in _playlists)
                      _playlistNavItem(playlist),
                  ],
                ),
              ),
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
              'S2-04：收藏 / 最近播放',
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
    final albums = _view == _HomeView.libraryAlbums;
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
            selected: albums,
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
    final favorites = _favorites;
    if (store == null ||
        prefs == null ||
        playback == null ||
        favorites == null) {
      return const SizedBox.shrink();
    }
    if (_view == _HomeView.settings) {
      return SettingsPage(
        controller: playback,
        updateController: widget.updateController,
        appInfo: widget.appInfo,
        openUrl: widget.openExternalUrl,
        clock: widget.updateClock,
        scrollToAbout: _scrollToAbout,
        onAboutRevealed: () {
          _scrollToAbout = false;
        },
        store: store,
        uploadPlatform: widget.uploadPlatform,
        uploadService: _uploadService,
        uploadRecovery: _uploadRecovery,
        uploadWriteProbe: widget.uploadWriteProbe,
        pickUploadDirectory: widget.pickUploadDirectory,
        openUploadFolder: widget.openUploadFolder,
        uploadFolderExists: widget.uploadFolderExists,
        rescanUploadRoot: widget.rescanUploadRoot ?? _rescanUploadRoot,
        uploadClock: widget.uploadClock,
        remoteAccess: _remoteAccess,
        onLibraryChanged: () => unawaited(_onLibraryChanged()),
      );
    }
    if (_view == _HomeView.recent) {
      return RecentPage(
        store: store,
        favorites: favorites,
        recentRevision: playback.recentRevision,
        onPlayCollection: _playCollection,
        onOpenAllSongs: () => unawaited(_navigate(_HomeView.allSongs)),
      );
    }
    if (_view == _HomeView.favorites) {
      return FavoritesPage(
        store: store,
        favorites: favorites,
        onPlayCollection: _playCollection,
        onOpenAllSongs: () => unawaited(_navigate(_HomeView.allSongs)),
      );
    }
    if (_view == _HomeView.playlist && _selectedPlaylistId != null) {
      final playlistId = _selectedPlaylistId!;
      PlaylistSummary? summary;
      for (final playlist in _playlists) {
        if (playlist.id == playlistId) {
          summary = playlist;
          break;
        }
      }
      return PlaylistPage(
        key: ValueKey<String>('playlist-page-$playlistId'),
        playlistId: playlistId,
        summary: summary,
        reloadNonce: _playlistOpenNonce,
        store: store,
        controller: playback,
        favorites: favorites,
        onPlaylistsChanged: () => unawaited(_reloadPlaylists()),
        onPlaylistDeleted: (id, name) =>
            unawaited(_onPlaylistDeleted(id, name)),
        onBack: () => unawaited(_navigate(_viewBeforePlaylist)),
      );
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
                  favorites: favorites,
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
    if (_openError != null ||
        _store == null ||
        _playback == null ||
        _favorites == null) {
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
    final favorites = _favorites!;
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
                  favorites: favorites,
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
                    onSaveAsPlaylist: _saveQueueAsPlaylist,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SidebarPlaylistItem extends StatefulWidget {
  const _SidebarPlaylistItem({
    required this.playlist,
    required this.selected,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
  });

  final PlaylistSummary playlist;
  final bool selected;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  State<_SidebarPlaylistItem> createState() => _SidebarPlaylistItemState();
}

class _SidebarPlaylistItemState extends State<_SidebarPlaylistItem> {
  bool _hovered = false;
  bool _focusWithin = false;

  @override
  Widget build(BuildContext context) {
    final playlist = widget.playlist;
    final selected = widget.selected;
    final showMenu = _hovered || _focusWithin;
    return Focus(
      canRequestFocus: false,
      onFocusChange: (hasFocus) {
        if (mounted) setState(() => _focusWithin = hasFocus);
      },
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Semantics(
                selected: selected,
                button: true,
                child: Material(
                  color: selected
                      ? const Color(0xFFDCEBE4)
                      : Colors.transparent,
                  child: InkWell(
                    key: Key('nav-playlist-${playlist.id}'),
                    onTap: widget.onOpen,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 10, 4, 10),
                      child: Text(
                        playlist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Always in the DOM and keyboard focusable; the visual appears on
            // row hover/focus-visible per PRD PC8.
            AnimatedOpacity(
              key: Key('playlist-menu-visibility-${playlist.id}'),
              opacity: showMenu ? 1 : 0,
              duration: const Duration(milliseconds: 120),
              child: PopupMenuButton<_SidebarPlaylistAction>(
                key: Key('playlist-menu-${playlist.id}'),
                tooltip: '更多歌单操作：${playlist.name}',
                padding: EdgeInsets.zero,
                iconSize: 18,
                icon: const Icon(Icons.more_horiz, size: 18),
                onSelected: (action) {
                  switch (action) {
                    case _SidebarPlaylistAction.edit:
                      widget.onEdit();
                    case _SidebarPlaylistAction.delete:
                      widget.onDelete();
                  }
                },
                itemBuilder: (_) => <PopupMenuEntry<_SidebarPlaylistAction>>[
                  PopupMenuItem<_SidebarPlaylistAction>(
                    key: Key('playlist-menu-edit-${playlist.id}'),
                    value: _SidebarPlaylistAction.edit,
                    child: const Text('编辑歌单信息'),
                  ),
                  PopupMenuItem<_SidebarPlaylistAction>(
                    key: Key('playlist-menu-delete-${playlist.id}'),
                    value: _SidebarPlaylistAction.delete,
                    child: const Text('删除歌单…'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
