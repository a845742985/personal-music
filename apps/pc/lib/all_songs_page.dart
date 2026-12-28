import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/covers/cover_variants.dart';
import 'package:personal_music_pc/favorites/favorites_controller.dart';
import 'package:personal_music_pc/favorites/track_favorite_button.dart';
import 'package:personal_music_pc/library_prefs.dart';

const double _rowExtent = 64;
const double _editRowExtent = 72;

String _durationText(int? ms) {
  if (ms == null || ms < 0) return '--:--';
  final totalSeconds = ms ~/ 1000;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

String _sortFieldLabel(TrackSortField field) {
  switch (field) {
    case TrackSortField.custom:
      return '自定义顺序';
    case TrackSortField.title:
      return '标题';
    case TrackSortField.artist:
      return '艺术家';
    case TrackSortField.album:
      return '专辑';
    case TrackSortField.year:
      return '年份';
    case TrackSortField.duration:
      return '时长';
    case TrackSortField.recentlyAdded:
      return '最近添加';
  }
}

String _shortError(Object error) {
  if (error is LibraryException) return error.message;
  return error.toString();
}

bool _sameOrder(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The single canonical All Songs view shared by the sidebar entry and the
/// library's Songs tab. Handles search, sorting, keyset pagination, current
/// track locate/follow, and edit-order draft/save/cancel/conflict flows.
class AllSongsPage extends StatefulWidget {
  const AllSongsPage({
    super.key,
    required this.store,
    required this.prefs,
    required this.favorites,
    required this.currentTrack,
    required this.onPlayTrack,
    required this.onLeaveGuardChanged,
    this.dataVersion = 0,
    this.initialSearch = '',
    this.pageSize = 50,
  });

  final LibraryStore store;
  final LibraryPrefsStore prefs;
  final FavoritesController favorites;
  final ValueListenable<PcCurrentTrack?> currentTrack;
  final Future<void> Function(LibraryTrack track) onPlayTrack;
  final ValueChanged<Future<bool> Function()?> onLeaveGuardChanged;
  final int dataVersion;
  final String initialSearch;
  final int pageSize;

  @override
  State<AllSongsPage> createState() => _AllSongsPageState();
}

class _AllSongsPageState extends State<AllSongsPage> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _locateFocus = FocusNode(debugLabel: 'locate-current');
  final FocusNode _listFocus = FocusNode(debugLabel: 'all-songs-list');
  final FocusNode _editFocus = FocusNode(debugLabel: 'order-edit');
  final ScrollController _scrollController = ScrollController();

  TrackSort _sort = defaultLibrarySort;
  String _search = '';
  bool _initialLoading = true;
  bool _loadingMore = false;
  String? _loadError;
  String? _loadMoreError;
  List<LibraryTrack> _tracks = <LibraryTrack>[];
  int _total = 0;
  String? _nextCursor;
  String? _previousCursor;
  bool _loadingEarlier = false;
  int _generation = 0;

  bool _follow = true;
  bool _programmaticScroll = false;
  bool _locating = false;
  bool _locateFailed = false;
  bool _currentExcluded = false;
  bool _currentNotInLibrary = false;
  int _availabilityToken = 0;

  bool _editing = false;
  bool _enteringEdit = false;
  bool _dirty = false;
  bool _saving = false;
  bool _conflict = false;
  bool _showConflictBanner = false;
  String? _editError;
  List<LibraryTrack> _draftTracks = <LibraryTrack>[];
  List<String> _initialOrderIds = <String>[];
  int _orderRevision = 0;
  bool _guardRegistered = false;
  Timer? _searchDebounce;

  TrackQuery get _query =>
      TrackQuery(search: _search.isEmpty ? null : _search, sort: _sort);

  bool get _canEditOrder =>
      !_editing &&
      _sort.field == TrackSortField.custom &&
      _search.isEmpty &&
      _total > 0;

  String? get _editDisabledReason {
    if (_editing) return null;
    if (_sort.field != TrackSortField.custom) return '仅“自定义顺序”下可编辑顺序';
    if (_search.isNotEmpty) return '搜索时不可编辑顺序';
    if (_total == 0) return '曲库为空，没有可编辑的顺序';
    return null;
  }

  @override
  void initState() {
    super.initState();
    _search = widget.initialSearch.trim();
    _searchController.text = _search;
    widget.currentTrack.addListener(_onCurrentTrackChanged);
    _scrollController.addListener(_onScrollForLoadMore);
    unawaited(_initialize());
  }

  @override
  void didUpdateWidget(covariant AllSongsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentTrack != widget.currentTrack) {
      oldWidget.currentTrack.removeListener(_onCurrentTrackChanged);
      widget.currentTrack.addListener(_onCurrentTrackChanged);
      _onCurrentTrackChanged();
    }
    if (oldWidget.dataVersion != widget.dataVersion && !_editing) {
      unawaited(_reloadFirstPage(autoLocate: true));
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    widget.currentTrack.removeListener(_onCurrentTrackChanged);
    _scrollController.removeListener(_onScrollForLoadMore);
    if (_guardRegistered) {
      _guardRegistered = false;
      widget.onLeaveGuardChanged(null);
    }
    _searchController.dispose();
    _locateFocus.dispose();
    _listFocus.dispose();
    _editFocus.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _initialize() async {
    try {
      _sort = await widget.prefs.load();
    } catch (_) {
      _sort = defaultLibrarySort;
    }
    if (!mounted) return;
    await _reloadFirstPage(autoLocate: true);
  }

  Future<void> _reloadFirstPage({required bool autoLocate}) async {
    final gen = ++_generation;
    if (mounted) {
      setState(() {
        _initialLoading = true;
        _loadingMore = false;
        _loadError = null;
        _loadMoreError = null;
        _locateFailed = false;
      });
    }
    try {
      final page = await widget.store.queryTracks(
        query: _query,
        limit: widget.pageSize,
      );
      if (!mounted || gen != _generation) return;
      setState(() {
        _initialLoading = false;
        _tracks = page.tracks;
        _total = page.total;
        _nextCursor = page.nextCursor;
        _previousCursor = page.previousCursor;
        _loadError = null;
      });
      unawaited(_updateLocateAvailability());
      if (autoLocate && _follow && !_editing) {
        await _autoLocateForCurrent(generation: gen);
      }
      if (mounted && gen == _generation) {
        _scheduleFillViewportCheck();
      }
    } catch (_) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _initialLoading = false;
        _loadError = '加载失败，重试';
      });
    }
  }

  void _scheduleFillViewportCheck() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _editing || _initialLoading || _loadingMore) return;
      if (_nextCursor == null || !_scrollController.hasClients) return;
      if (_scrollController.position.maxScrollExtent <= 0) {
        unawaited(_loadMore());
      }
    });
  }

  void _onScrollForLoadMore() {
    if (_programmaticScroll || _editing || _loadingMore || _initialLoading) {
      return;
    }
    if (_nextCursor == null || !_scrollController.hasClients) return;
    if (_scrollController.position.extentAfter < 320) {
      unawaited(_loadMore());
    }
  }

  Future<void> _loadMore() async {
    final cursor = _nextCursor;
    if (cursor == null || _loadingMore || _initialLoading || _editing) return;
    final gen = _generation;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final page = await widget.store.queryTracks(
        query: _query,
        limit: widget.pageSize,
        cursor: cursor,
      );
      if (!mounted || gen != _generation) return;
      setState(() {
        _tracks = <LibraryTrack>[..._tracks, ...page.tracks];
        _total = page.total;
        _nextCursor = page.nextCursor;
        _loadingMore = false;
      });
      _scheduleFillViewportCheck();
    } catch (_) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _loadingMore = false;
        _loadMoreError = '加载更多失败，重试';
      });
    }
  }

  Future<void> _loadEarlier() async {
    final cursor = _previousCursor;
    if (cursor == null || _loadingEarlier || _initialLoading || _editing) {
      return;
    }
    final gen = _generation;
    setState(() {
      _loadingEarlier = true;
      _loadError = null;
    });
    try {
      final page = await widget.store.queryTracks(
        query: _query,
        limit: widget.pageSize,
        cursor: cursor,
        backward: true,
      );
      if (!mounted || gen != _generation) return;
      setState(() {
        _tracks = <LibraryTrack>[...page.tracks, ..._tracks];
        _total = page.total;
        _previousCursor = page.previousCursor;
        _loadingEarlier = false;
      });
      _suspendFollow();
      if (_scrollController.hasClients) {
        _programmaticScroll = true;
        _scrollController.jumpTo(0);
        _programmaticScroll = false;
      }
    } catch (_) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _loadingEarlier = false;
        _loadError = '加载更早失败，重试';
      });
    }
  }

  Future<void> _updateLocateAvailability() async {
    final token = ++_availabilityToken;
    if (!mounted) return;
    final current = widget.currentTrack.value;
    if (current == null) {
      setState(() {
        _currentExcluded = false;
        _currentNotInLibrary = false;
      });
      return;
    }
    final trackId = current.trackId;
    if (trackId == null) {
      setState(() {
        _currentExcluded = false;
        _currentNotInLibrary = true;
      });
      return;
    }
    final loaded = _tracks.any((track) => track.id == trackId);
    if (loaded) {
      setState(() {
        _currentExcluded = false;
        _currentNotInLibrary = false;
      });
      return;
    }
    final gen = _generation;
    try {
      final probe = await widget.store.locateTrack(
        trackId: trackId,
        query: _query,
        limit: 1,
      );
      if (!mounted ||
          token != _availabilityToken ||
          gen != _generation ||
          widget.currentTrack.value?.trackId != trackId) {
        return;
      }
      setState(() {
        _currentNotInLibrary = false;
        _currentExcluded = probe.anchorIndex == null;
      });
    } catch (_) {
      if (!mounted || token != _availabilityToken) return;
      setState(() {
        _currentNotInLibrary = false;
        _currentExcluded = false;
      });
    }
  }

  Future<void> _autoLocateForCurrent({int? generation}) async {
    final current = widget.currentTrack.value;
    final trackId = current?.trackId;
    if (trackId == null || !_follow || _editing) return;
    final loadedIndex = _tracks.indexWhere((track) => track.id == trackId);
    if (loadedIndex >= 0) {
      if (_currentExcluded || _locateFailed) {
        setState(() {
          _currentExcluded = false;
          _locateFailed = false;
        });
      }
      _scheduleScroll(loadedIndex, animate: true);
      return;
    }
    final gen = generation ?? _generation;
    try {
      final page = await widget.store.locateTrack(
        trackId: trackId,
        query: _query,
        limit: widget.pageSize,
      );
      if (!mounted ||
          gen != _generation ||
          !_follow ||
          _editing ||
          widget.currentTrack.value?.trackId != trackId) {
        return;
      }
      if (page.anchorIndex == null) {
        setState(() {
          _currentExcluded = true;
        });
        return;
      }
      setState(() {
        _tracks = page.tracks;
        _total = page.total;
        _nextCursor = page.nextCursor;
        _previousCursor = page.previousCursor;
        _currentExcluded = false;
        _locateFailed = false;
      });
      _scheduleScroll(page.anchorIndex!, animate: true);
    } catch (_) {
      if (mounted && gen == _generation) {
        setState(() => _locateFailed = true);
      }
    }
  }

  void _onCurrentTrackChanged() {
    if (!mounted) return;
    setState(() {
      if (widget.currentTrack.value == null) {
        _currentExcluded = false;
        _currentNotInLibrary = false;
        _locateFailed = false;
        _locating = false;
      }
    });
    if (widget.currentTrack.value == null) {
      _availabilityToken++;
      return;
    }
    unawaited(_updateLocateAvailability());
    if (_follow && !_editing) {
      unawaited(_autoLocateForCurrent());
    }
  }

  void _scheduleScroll(int index, {bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || index < 0 || index >= _tracks.length) return;
      if (!_scrollController.hasClients) return;
      final position = _scrollController.position;
      final target =
          (index * _rowExtent - (position.viewportDimension - _rowExtent) / 2)
              .clamp(0.0, position.maxScrollExtent)
              .toDouble();
      final reduceMotion =
          MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      unawaited(
        _performProgrammaticScroll(target, animate: animate && !reduceMotion),
      );
    });
  }

  Future<void> _performProgrammaticScroll(
    double target, {
    required bool animate,
  }) async {
    if (!_scrollController.hasClients) return;
    _programmaticScroll = true;
    try {
      if (animate) {
        await _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      } else {
        _scrollController.jumpTo(target);
      }
    } catch (_) {
      // Layout changes can detach the controller; the target is best-effort.
    } finally {
      _programmaticScroll = false;
    }
  }

  void _suspendFollow() {
    if (_editing || !_follow) return;
    setState(() => _follow = false);
  }

  Future<void> _locateUser() async {
    if (_locating || _editing) return;
    final current = widget.currentTrack.value;
    final trackId = current?.trackId;
    if (trackId == null || _currentExcluded || _currentNotInLibrary) return;
    final gen = _generation;
    setState(() {
      _locating = true;
      _locateFailed = false;
      _follow = true;
    });
    _locateFocus.requestFocus();
    try {
      final loadedIndex = _tracks.indexWhere((track) => track.id == trackId);
      if (loadedIndex >= 0) {
        _scheduleScroll(loadedIndex, animate: true);
        if (mounted) setState(() => _locating = false);
        _locateFocus.requestFocus();
        return;
      }
      final page = await widget.store.locateTrack(
        trackId: trackId,
        query: _query,
        limit: widget.pageSize,
      );
      if (!mounted || gen != _generation) return;
      if (page.anchorIndex == null) {
        setState(() {
          _locating = false;
          _currentExcluded = true;
        });
        _locateFocus.requestFocus();
        return;
      }
      setState(() {
        _tracks = page.tracks;
        _total = page.total;
        _nextCursor = page.nextCursor;
        _previousCursor = page.previousCursor;
        _currentExcluded = false;
        _locating = false;
        _locateFailed = false;
      });
      _scheduleScroll(page.anchorIndex!, animate: true);
      _locateFocus.requestFocus();
    } catch (_) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _locating = false;
        _locateFailed = true;
      });
      _locateFocus.requestFocus();
    }
  }

  void _onSearchChanged(String value) {
    if (_editing) return;
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 280), () {
      if (mounted) setState(() {});
      unawaited(_applySearch(value));
    });
    setState(() {});
  }

  bool get _searchInProgress {
    if (_editing) return false;
    if (_searchDebounce?.isActive ?? false) return true;
    if (_searchController.text.trim() != _search) return true;
    return _initialLoading && _search.isNotEmpty;
  }

  Future<void> _applySearch(String value) async {
    if (_editing) return;
    final next = value.trim();
    if (next == _search) return;
    _search = next;
    await _reloadFirstPage(autoLocate: true);
  }

  void _clearSearch() {
    if (_editing) return;
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {});
    unawaited(_applySearch(''));
  }

  Future<void> _onSortFieldChanged(TrackSortField? field) async {
    if (field == null || _editing) return;
    final sort = TrackSort(
      field: field,
      direction: defaultDirectionForField(field),
    );
    setState(() => _sort = sort);
    await widget.prefs.save(sort);
    await _reloadFirstPage(autoLocate: true);
  }

  Future<void> _toggleDirection() async {
    if (_editing || _sort.field == TrackSortField.custom) return;
    final sort = TrackSort(
      field: _sort.field,
      direction: _sort.direction == SortDirection.asc
          ? SortDirection.desc
          : SortDirection.asc,
    );
    setState(() => _sort = sort);
    await widget.prefs.save(sort);
    await _reloadFirstPage(autoLocate: true);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _enterEdit() async {
    if (_editing || _enteringEdit || !_canEditOrder) return;
    setState(() {
      _enteringEdit = true;
      _editError = null;
    });
    try {
      final snapshot = await widget.store.loadManualOrder();
      if (!mounted) return;
      setState(() {
        _draftTracks = List<LibraryTrack>.of(snapshot.tracks);
        _initialOrderIds = snapshot.tracks.map((track) => track.id).toList();
        _orderRevision = snapshot.orderRevision;
        _dirty = false;
        _conflict = false;
        _showConflictBanner = false;
        _editError = null;
        _editing = true;
        _enteringEdit = false;
        _locating = false;
        _searchDebounce?.cancel();
      });
      _syncGuard();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _editFocus.requestFocus();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _enteringEdit = false;
        _editError = '无法进入编辑顺序：${_shortError(error)}';
      });
    }
  }

  void _syncGuard() {
    final shouldGuard = _editing && _dirty;
    if (shouldGuard && !_guardRegistered) {
      _guardRegistered = true;
      widget.onLeaveGuardChanged(_guardLeave);
    } else if (!shouldGuard && _guardRegistered) {
      _guardRegistered = false;
      widget.onLeaveGuardChanged(null);
    }
  }

  Future<bool> _guardLeave() async {
    if (!_editing || !_dirty) return true;
    final confirmed = await _confirmDiscard();
    if (!confirmed) return false;
    if (mounted) {
      setState(() {
        _editing = false;
        _dirty = false;
        _draftTracks = <LibraryTrack>[];
        _conflict = false;
        _showConflictBanner = false;
        _editError = null;
      });
    }
    _syncGuard();
    return true;
  }

  Future<bool> _confirmDiscard() async {
    if (!mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('放弃未保存的顺序修改？'),
        content: const Text('已修改的歌曲顺序尚未保存，离开后这些修改不会保存。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('继续编辑'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('放弃修改'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  bool _computeDirty() {
    final current = _draftTracks.map((track) => track.id).toList();
    return !_sameOrder(current, _initialOrderIds);
  }

  void _moveDraft(int from, int to) {
    if (_saving || _conflict) return;
    if (to < 0 || to >= _draftTracks.length || from == to) return;
    setState(() {
      final list = List<LibraryTrack>.of(_draftTracks);
      final track = list.removeAt(from);
      list.insert(to, track);
      _draftTracks = list;
      _dirty = _computeDirty();
    });
    _syncGuard();
  }

  void _onReorderItem(int oldIndex, int newIndex) {
    if (_saving || _conflict) return;
    if (oldIndex < 0 || oldIndex >= _draftTracks.length) return;
    final target = newIndex.clamp(0, _draftTracks.length - 1).toInt();
    if (target == oldIndex) return;
    setState(() {
      final list = List<LibraryTrack>.of(_draftTracks);
      final track = list.removeAt(oldIndex);
      list.insert(target.clamp(0, list.length), track);
      _draftTracks = list;
      _dirty = _computeDirty();
    });
    _syncGuard();
  }

  Future<void> _requestCancelEdit() async {
    if (!_editing || _saving) return;
    if (_dirty) {
      final confirmed = await _confirmDiscard();
      if (!confirmed || !mounted) return;
    }
    await _exitEdit();
  }

  Future<void> _exitEdit() async {
    if (!mounted) return;
    setState(() {
      _editing = false;
      _dirty = false;
      _draftTracks = <LibraryTrack>[];
      _initialOrderIds = <String>[];
      _conflict = false;
      _showConflictBanner = false;
      _editError = null;
      _saving = false;
      _locating = false;
    });
    _syncGuard();
    await _reloadFirstPage(autoLocate: _follow);
  }

  Future<void> _saveOrder() async {
    if (!_editing || _saving || _conflict || !_dirty) return;
    setState(() {
      _saving = true;
      _editError = null;
    });
    try {
      final newRevision = await widget.store.saveManualOrder(
        orderedTrackIds: _draftTracks.map((track) => track.id).toList(),
        expectedOrderRevision: _orderRevision,
      );
      if (!mounted) return;
      _orderRevision = newRevision;
      setState(() {
        _saving = false;
        _editing = false;
        _dirty = false;
        _draftTracks = <LibraryTrack>[];
        _initialOrderIds = <String>[];
        _conflict = false;
        _showConflictBanner = false;
        _editError = null;
      });
      _syncGuard();
      _showSnack('顺序已保存');
      await _reloadFirstPage(autoLocate: _follow);
    } on LibraryException catch (error) {
      if (!mounted) return;
      if (error.code == LibraryErrorCode.orderConflict) {
        setState(() {
          _saving = false;
          _conflict = true;
          _showConflictBanner = true;
          _editError = null;
        });
      } else {
        setState(() {
          _saving = false;
          _editError = '保存失败：${error.message}';
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _editError = '保存失败：${_shortError(error)}';
      });
    }
  }

  Future<void> _reloadLatestOrder() async {
    if (!_editing || _saving) return;
    setState(() {
      _saving = true;
      _editError = null;
    });
    try {
      final snapshot = await widget.store.loadManualOrder();
      if (!mounted) return;
      setState(() {
        _draftTracks = List<LibraryTrack>.of(snapshot.tracks);
        _initialOrderIds = snapshot.tracks.map((track) => track.id).toList();
        _orderRevision = snapshot.orderRevision;
        _dirty = false;
        _conflict = false;
        _showConflictBanner = false;
        _editError = null;
        _saving = false;
      });
      _syncGuard();
      _showSnack('已重新载入最新顺序');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _editError = '重新载入失败：${_shortError(error)}';
      });
    }
  }

  void _handleEscape() {
    if (_editing && !_saving) {
      unawaited(_requestCancelEdit());
    }
  }

  Widget _cover(LibraryTrack track, double size) {
    final path = widget.store.coverFilePath(
      track,
      size: coverVariantSizeFor(size),
    );
    if (path != null) {
      final file = File(path);
      if (file.existsSync()) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Image.file(
            file,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) =>
                _placeholderCover(track, size),
          ),
        );
      }
    }
    return _placeholderCover(track, size);
  }

  Widget _placeholderCover(LibraryTrack track, double size) {
    final title = track.title.trim();
    final text = title.isEmpty ? '?' : title.substring(0, 1);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFDCE7E2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
    );
  }

  Widget _buildStickyBar() {
    final current = widget.currentTrack.value;
    final String headline;
    if (current == null) {
      headline = '还没有正在播放的歌曲';
    } else {
      final artist = (current.artist ?? '').trim();
      headline = '正在播放：${current.title}${artist.isEmpty ? '' : ' · $artist'}';
    }
    String? reason;
    if (current == null) {
      reason = null;
    } else if (_currentNotInLibrary) {
      reason = '当前播放的歌曲不在曲库中';
    } else if (_editing) {
      reason = '正在编辑顺序，保存或取消后可定位';
    } else if (_currentExcluded) {
      reason = '当前歌曲不在当前筛选结果中';
    }
    final enabled =
        current != null &&
        current.trackId != null &&
        !_currentNotInLibrary &&
        !_currentExcluded &&
        !_editing;
    final buttonText = _locating
        ? '正在定位…'
        : (_locateFailed ? '定位失败，重试' : '定位当前');
    return Container(
      key: const Key('current-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: const BoxDecoration(
        color: Color(0xFFF1F6F3),
        border: Border(bottom: BorderSide(color: Color(0xFFD7E2DC))),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  headline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (reason != null)
                  Text(
                    reason,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF5D6B66),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton(
            key: const Key('locate-current'),
            focusNode: _locateFocus,
            onPressed: enabled ? _locateUser : null,
            child: Text(buttonText),
          ),
        ],
      ),
    );
  }

  Widget _buildTrackRow(LibraryTrack track) {
    final isCurrent = widget.currentTrack.value?.trackId == track.id;
    final artist = (track.artist ?? '').trim();
    final album = (track.album ?? '').trim();
    final parts = <String>[
      if (artist.isNotEmpty) artist,
      if (album.isNotEmpty) album,
      if (track.isMissing) '文件缺失',
    ];
    return Material(
      color: isCurrent ? const Color(0xFFE3F0EA) : Colors.transparent,
      child: InkWell(
        key: ValueKey<String>('track-row-${track.id}'),
        onTap: () => unawaited(widget.onPlayTrack(track)),
        child: Semantics(
          selected: isCurrent,
          button: true,
          label: track.title,
          child: SizedBox(
            height: _rowExtent,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: <Widget>[
                  _cover(track, 44),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: track.isMissing
                                      ? const Color(0xFF9A6A00)
                                      : null,
                                ),
                              ),
                            ),
                            if (isCurrent) ...<Widget>[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF2F6B5F),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  '正在播放',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (parts.isNotEmpty)
                          Text(
                            parts.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF5D6B66),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _durationText(track.durationMs),
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF5D6B66),
                    ),
                  ),
                  const SizedBox(width: 2),
                  TrackFavoriteButton(
                    key: ValueKey<String>('track-fav-${track.id}'),
                    favorites: widget.favorites,
                    trackId: track.id,
                    title: track.title,
                    iconSize: 18,
                    compact: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNormalContent() {
    if (_initialLoading && _tracks.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null && _tracks.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(_loadError!),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('retry-load'),
              onPressed: () => unawaited(_reloadFirstPage(autoLocate: true)),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    if (!_initialLoading && _tracks.isEmpty) {
      if (_search.isNotEmpty) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text('没有找到歌曲'),
              const SizedBox(height: 8),
              TextButton(
                key: const Key('clear-search-empty'),
                onPressed: _clearSearch,
                child: const Text('清除搜索'),
              ),
            ],
          ),
        );
      }
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('还没有歌曲。请到“音乐库”添加音乐文件夹并扫描。'),
        ),
      );
    }
    final entries = <Widget>[];
    if (_previousCursor != null) {
      entries.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Row(
            children: <Widget>[
              TextButton(
                key: const Key('load-earlier'),
                onPressed: _loadingEarlier ? null : _loadEarlier,
                child: Text(_loadingEarlier ? '正在加载更早…' : '加载更早歌曲'),
              ),
            ],
          ),
        ),
      );
    }
    if (_loadError != null) {
      entries.add(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  _loadError!,
                  style: const TextStyle(color: Color(0xFFB3261E)),
                ),
              ),
              TextButton(
                key: const Key('retry-load'),
                onPressed: () => unawaited(_reloadFirstPage(autoLocate: true)),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    if (_initialLoading) {
      entries.add(const LinearProgressIndicator());
    }
    final list = NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 && !_programmaticScroll) {
          if (notification is ScrollStartNotification &&
              notification.dragDetails != null) {
            _suspendFollow();
          } else if (notification is ScrollUpdateNotification &&
              notification.dragDetails != null) {
            _suspendFollow();
          }
        }
        return false;
      },
      child: Listener(
        onPointerDown: (_) => _suspendFollow(),
        onPointerSignal: (_) => _suspendFollow(),
        child: Focus(
          focusNode: _listFocus,
          onFocusChange: (focused) {
            if (focused) _suspendFollow();
          },
          child: ListView.builder(
            key: const Key('all-songs-list'),
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            itemExtent: _rowExtent,
            itemCount: _tracks.length,
            itemBuilder: (context, index) => _buildTrackRow(_tracks[index]),
          ),
        ),
      ),
    );
    return Column(
      children: <Widget>[
        if (entries.isNotEmpty) ...entries,
        Expanded(child: list),
        if (_loadingMore) const LinearProgressIndicator(),
        if (_loadMoreError != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(_loadMoreError!),
                TextButton(
                  key: const Key('retry-load-more'),
                  onPressed: () {
                    setState(() => _loadMoreError = null);
                    unawaited(_loadMore());
                  },
                  child: const Text('重试'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildEditRow(int index) {
    final track = _draftTracks[index];
    final artist = (track.artist ?? '').trim();
    final album = (track.album ?? '').trim();
    final subtitle = <String>[
      if (artist.isNotEmpty) artist,
      if (album.isNotEmpty) album,
      if (track.isMissing) '文件缺失',
    ].join(' · ');
    final disabled = _saving;
    return Material(
      key: ValueKey<String>(track.id),
      color: Colors.white,
      child: Container(
        height: _editRowExtent,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xFFE3E8E5))),
        ),
        child: Row(
          children: <Widget>[
            ReorderableDragStartListener(
              index: index,
              enabled: !disabled && !_conflict,
              child: Tooltip(
                message: '拖动排序：${track.title}',
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Icon(Icons.drag_handle, size: 20),
                ),
              ),
            ),
            _cover(track, 40),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF5D6B66),
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              key: ValueKey<String>('order-up-${track.id}'),
              tooltip: '上移：${track.title}',
              icon: const Icon(Icons.arrow_upward, size: 18),
              onPressed: disabled || _conflict || index == 0
                  ? null
                  : () => _moveDraft(index, index - 1),
            ),
            IconButton(
              key: ValueKey<String>('order-down-${track.id}'),
              tooltip: '下移：${track.title}',
              icon: const Icon(Icons.arrow_downward, size: 18),
              onPressed:
                  disabled || _conflict || index == _draftTracks.length - 1
                  ? null
                  : () => _moveDraft(index, index + 1),
            ),
            IconButton(
              key: ValueKey<String>('order-top-${track.id}'),
              tooltip: '置顶：${track.title}',
              icon: const Icon(Icons.vertical_align_top, size: 18),
              onPressed: disabled || _conflict || index == 0
                  ? null
                  : () => _moveDraft(index, 0),
            ),
            IconButton(
              key: ValueKey<String>('order-bottom-${track.id}'),
              tooltip: '置底：${track.title}',
              icon: const Icon(Icons.vertical_align_bottom, size: 18),
              onPressed:
                  disabled || _conflict || index == _draftTracks.length - 1
                  ? null
                  : () => _moveDraft(index, _draftTracks.length - 1),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditContent() {
    final children = <Widget>[
      if (_conflict && _showConflictBanner)
        Container(
          key: const Key('order-conflict-banner'),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: const Color(0xFFFFF4D6),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: <Widget>[
              const Text('顺序已在其他设备上更新，请重新载入最新顺序后再保存。'),
              TextButton(
                key: const Key('reload-order'),
                onPressed: _saving ? null : _reloadLatestOrder,
                child: const Text('重新载入最新顺序'),
              ),
              TextButton(
                key: const Key('continue-edit'),
                onPressed: _saving
                    ? null
                    : () => setState(() => _showConflictBanner = false),
                child: const Text('继续编辑'),
              ),
            ],
          ),
        )
      else if (_conflict)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          color: const Color(0xFFFFF4D6),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              const Text('顺序已过期：需重新载入最新顺序后才能保存。'),
              TextButton(
                key: const Key('reload-order'),
                onPressed: _saving ? null : _reloadLatestOrder,
                child: const Text('重新载入最新顺序'),
              ),
            ],
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: <Widget>[
                FilledButton(
                  key: const Key('save-order'),
                  onPressed: _dirty && !_saving && !_conflict
                      ? _saveOrder
                      : null,
                  child: const Text('保存顺序'),
                ),
                TextButton(
                  key: const Key('cancel-order'),
                  onPressed: _saving ? null : _requestCancelEdit,
                  child: const Text('取消'),
                ),
                if (_saving)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                const Text('拖动歌曲或使用上移/下移/置顶/置底；按 Esc 取消，保存后生效。'),
              ],
            ),
            if (_editError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _editError!,
                  style: const TextStyle(color: Color(0xFFB3261E)),
                ),
              ),
          ],
        ),
      ),
      const Divider(height: 1),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            '编辑顺序 · 共 ${_draftTracks.length} 首',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ),
      Expanded(
        child: _draftTracks.isEmpty
            ? const Center(child: Text('曲库为空'))
            : ReorderableListView.builder(
                key: const Key('edit-order-list'),
                padding: EdgeInsets.zero,
                buildDefaultDragHandles: false,
                itemCount: _draftTracks.length,
                onReorderItem: _onReorderItem,
                itemBuilder: (context, index) => _buildEditRow(index),
              ),
      ),
    ];
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _handleEscape,
      },
      child: Focus(focusNode: _editFocus, child: column),
    );
  }

  Widget _buildHeader() {
    final directionLabel = _sort.direction == SortDirection.asc ? '升序' : '降序';
    final subtitle =
        '$_total 首 · 按${_sortFieldLabel(_sort.field)}'
        '${_sort.field == TrackSortField.custom ? '' : ' · $directionLabel'}';
    final editReason = _editDisabledReason;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              const Text(
                '所有歌曲',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  subtitle,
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
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              SizedBox(
                width: 300,
                child: TextField(
                  key: const Key('search-field'),
                  controller: _searchController,
                  enabled: !_editing,
                  onChanged: _onSearchChanged,
                  decoration: InputDecoration(
                    isDense: true,
                    border: const OutlineInputBorder(),
                    hintText: _editing ? '编辑顺序时不可搜索' : '搜索标题、艺术家、专辑',
                  ),
                ),
              ),
              if (_searchInProgress)
                Text(
                  '搜索中…',
                  key: const Key('search-progress'),
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF5D6B66),
                  ),
                ),
              if (_searchController.text.isNotEmpty && !_editing)
                TextButton(
                  key: const Key('clear-search'),
                  onPressed: _clearSearch,
                  child: const Text('清除搜索'),
                ),
              DropdownButton<TrackSortField>(
                key: const Key('sort-field'),
                value: _sort.field,
                onChanged: _editing ? null : _onSortFieldChanged,
                items: <DropdownMenuItem<TrackSortField>>[
                  for (final field in TrackSortField.values)
                    DropdownMenuItem<TrackSortField>(
                      value: field,
                      child: Text(_sortFieldLabel(field)),
                    ),
                ],
              ),
              if (_sort.field != TrackSortField.custom && !_editing)
                OutlinedButton(
                  key: const Key('sort-direction'),
                  onPressed: _toggleDirection,
                  child: Text(directionLabel),
                ),
              if (!_editing) ...<Widget>[
                OutlinedButton(
                  key: const Key('edit-order'),
                  onPressed: _canEditOrder && !_enteringEdit
                      ? _enterEdit
                      : null,
                  child: const Text('编辑顺序'),
                ),
                if (editReason != null)
                  Text(
                    editReason,
                    key: const Key('edit-order-hint'),
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF5D6B66),
                    ),
                  ),
              ],
            ],
          ),
          if (_editError != null && !_editing)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _editError!,
                style: const TextStyle(color: Color(0xFFB3261E)),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildHeader(),
        _buildStickyBar(),
        Expanded(child: _editing ? _buildEditContent() : _buildNormalContent()),
      ],
    );
  }
}
