import 'package:photo_manager/photo_manager.dart';

import '../services/device_media_service.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/solarium_strings.dart';
import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import '../utils/search_matcher.dart';
import '../widgets/active_video_mini_bar.dart';
import '../widgets/expressive_slider.dart';
import '../widgets/media_carousel_strip.dart';
import '../widgets/media_details_sheet.dart';
import '../widgets/micro_interactions.dart';
import '../widgets/more_options_sheet.dart';
import '../widgets/sample_artwork.dart';
import '../widgets/selection_bars.dart';
import '../widgets/slideshow_setup_sheet.dart';
import 'compare_photos_screen.dart';
import 'media_viewer_screen.dart';
import 'video_player_screen.dart';

enum _DetailMediaFilter {
  all,
  photos,
  videos,
  gifs,
  raw,
  screenshots,
  favorites,
}

enum _DetailOrientation { any, portrait, landscape, square }

enum _DetailSizeFilter { any, under2, twoTo10, over10 }

enum _DetailSortBy {
  dateTaken,
  dateModified,
  name,
  fileSize,
  resolution,
  duration,
  random,
}

enum _DetailSortOrder { newestFirst, oldestFirst }

enum _DetailGroupBy { none, day, month, type }

class _AlbumGroupSection {
  const _AlbumGroupSection({
    required this.title,
    required this.items,
    required this.startIndex,
  });

  final String title;
  final List<MediaItem> items;
  final int startIndex;
}

class AlbumDetailScreen extends StatefulWidget {
  const AlbumDetailScreen({
    super.key,
    required this.controller,
    required this.albumId,
    this.cachedCoverPath,
    this.ignoreGlobalFilter = false,
  });

  final GalleryController controller;
  final String albumId;
  final String? cachedCoverPath;
  final bool ignoreGlobalFilter;

  @override
  State<AlbumDetailScreen> createState() => _AlbumDetailScreenState();
}

class _AlbumDetailScreenState extends State<AlbumDetailScreen>
    with WidgetsBindingObserver {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ValueNotifier<bool> _showScrollToTopNotifier = ValueNotifier(false);
  final GlobalKey _scrollViewKey = GlobalKey();
  final GlobalKey _sliverGridKey = GlobalKey();
  int? _lastViewedIndex;
  String? _lastViewedMediaId;
  bool _didRestoreSavedScroll = false;
  bool _hasAttemptedInitialLoad = false;
  bool _didTriggerLoadWithPath = false;

  bool _isSearching = false;
  String _searchQuery = '';
  bool get _isMosaicMode => widget.controller.settings.albumMosaicMode;
  set _isMosaicMode(bool value) {
    widget.controller.setAlbumMosaicMode(value);
  }

  _DetailMediaFilter _mediaFilter = _DetailMediaFilter.all;
  _DetailOrientation _orientation = _DetailOrientation.any;
  _DetailSizeFilter _sizeFilter = _DetailSizeFilter.any;
  _DetailSortBy _sortBy = _DetailSortBy.dateTaken;
  _DetailSortOrder _sortOrder = _DetailSortOrder.newestFirst;
  _DetailGroupBy _groupBy = _DetailGroupBy.none;
  int _randomSeed = 42;
  final List<GlobalKey> _groupGridKeys = <GlobalKey>[];

  // Memoized filtered/sorted items cache to avoid re-sorting on every build
  Object? _cachedItemsKey;
  List<MediaItem> _cachedFilteredItems = const [];
  List<_AlbumGroupSection> _cachedGroupSections = const [];

  final ValueNotifier<double> _scrollNotifier = ValueNotifier<double>(0);
  static const double _scrollGrabberHeight = 54;
  double _grabberTravel(BuildContext context) =>
      (MediaQuery.sizeOf(context).height * 0.42).clamp(180.0, 340.0);
  double _grabberTop(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    final travel = _grabberTravel(context);
    return ((h - travel - _scrollGrabberHeight) / 2).clamp(140.0, 360.0);
  }

  double get _scrollFraction => _scrollNotifier.value;
  String? _activeDatePill;
  final ValueNotifier<bool> _scrubberVisible = ValueNotifier<bool>(false);
  Timer? _scrubberHideTimer;
  final ValueNotifier<bool> _monthPillVisible = ValueNotifier<bool>(false);
  Timer? _monthPillTimer;
  String? _lastMonthBadge;

  void _noteMonthBadge(String badge) {
    final previous = _lastMonthBadge;
    _lastMonthBadge = badge;
    if (!_scrubberHeld) return;
    if (previous == badge && _monthPillVisible.value) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrubberHeld) return;
      _monthPillVisible.value = true;
      _monthPillTimer?.cancel();
    });
  }
  bool _scrubberHeld = false;

  void _pingScrubber() {
    if (!_scrubberVisible.value) _scrubberVisible.value = true;
    _scrubberHideTimer?.cancel();
    if (_scrubberHeld) {
      _monthPillTimer?.cancel();
      if (!_monthPillVisible.value) _monthPillVisible.value = true;
      return;
    }
    _scrubberHideTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      _scrubberVisible.value = false;
      _monthPillVisible.value = false;
    });
  }

  int _pinchBaseColumns = 9;
  final Map<int, Offset> _activePointers = <int, Offset>{};
  double? _pinchStartDistance;
  Offset? _pinchLastFocalPoint;
  bool _isPinching = false;

  // Grid multi-selection + drag-to-select state
  final Set<String> _selectedIds = <String>{};
  bool _selectionMode = false;
  bool _deletePromptOpen = false;
  bool _isDragSelecting = false;
  bool _dragSelectValue = true;
  int? _dragAnchorIndex;
  int? _lastHoveredIndex;
  Set<String> _preDragSelected = <String>{};
  final Set<String> _dragTouchedIds = <String>{};
  Timer? _autoScrollTimer;
  Offset? _lastDragGlobalPos;
  List<MediaItem> _latestVisibleItems = const [];
  int _latestGridCols = 4;
  Offset? _pendingOmnidirStartPos;
  int? _pendingOmnidirIdx;
  bool _suppressNextTileTap = false;

  (String, int)? _visibleAnchorItem(List<MediaItem> items) {
    if (items.isEmpty || !_scrollController.hasClients) return null;
    final cols = widget.controller.settings.gridColumns.clamp(1, 32);
    final viewportWidth = MediaQuery.sizeOf(context).width;
    const spacing = 1.5;
    final tileSize = (viewportWidth - spacing * (cols - 1)) / cols;
    final rowExtent = tileSize + spacing;
    // Account for approximate header height before the grid starts.
    const headerEstimate = 260.0;
    final gridOffset = (_scrollController.offset - headerEstimate).clamp(
      0.0,
      double.infinity,
    );
    final row = (gridOffset / rowExtent).floor();
    final idx = (row * cols).clamp(0, items.length - 1);
    return (items[idx].id, idx);
  }

  void _tryRestoreSavedScroll(AlbumItem album, [List<MediaItem>? knownItems]) {
    if (_didRestoreSavedScroll ||
        !mounted ||
        !widget.controller.settings.rememberScrollPosition ||
        !_scrollController.hasClients) {
      return;
    }
    final items = knownItems ?? _filteredItems(album);
    if (items.isEmpty) {
      if (album.hasLoadedAllItems) {
        _didRestoreSavedScroll = true;
      }
      return;
    }
    final memory = widget.controller.getAlbumViewMemory(widget.albumId);
    final savedOffset = memory.scrollOffset;
    final anchorId = memory.viewerUri;
    if (savedOffset <= 0 && (anchorId == null || anchorId.isEmpty)) {
      _didRestoreSavedScroll = true;
      return;
    }

    final maxScroll = _scrollController.position.maxScrollExtent;
    // Prefer restoring by stable MediaStore item ID so newly added, filtered,
    // or re-sorted items never scatter the saved position.
    if (anchorId != null && anchorId.isNotEmpty) {
      final targetIdx = items.indexWhere((m) => m.id == anchorId);
      if (targetIdx >= 0) {
        final cols = widget.controller.settings.gridColumns.clamp(1, 32);
        final viewportWidth = MediaQuery.sizeOf(context).width;
        const spacing = 1.5;
        final tileSize = (viewportWidth - spacing * (cols - 1)) / cols;
        final row = targetIdx ~/ cols;
        final rowExtent = tileSize + spacing;
        const headerEstimate = 260.0;
        final rawOffset = (headerEstimate + row * rowExtent).clamp(
          0.0,
          maxScroll,
        );
        if (maxScroll > 0 && rawOffset >= 0) {
          _scrollController.jumpTo(rawOffset);
          _didRestoreSavedScroll = true;
          return;
        }
      }
      // If the saved item isn't in page 0 yet, wait for background pages
      // instead of snapping prematurely to the top or clamping to page 0.
      if (!album.hasLoadedAllItems) {
        return;
      }
    }

    // Legacy / deleted-item fallback using saved scrollOffset.
    if (savedOffset > 0 && maxScroll >= savedOffset) {
      _scrollController.jumpTo(savedOffset);
      _didRestoreSavedScroll = true;
    } else if (album.hasLoadedAllItems) {
      if (savedOffset > 0 && maxScroll > 0) {
        _scrollController.jumpTo(savedOffset.clamp(0.0, maxScroll));
      }
      _didRestoreSavedScroll = true;
    }
  }

  void _flushAlbumScrollMemory() {
    // Never overwrite a saved position with 0.0 before restoration has run.
    if (!_didRestoreSavedScroll ||
        !widget.controller.settings.rememberScrollPosition) {
      return;
    }
    final current = widget.controller.getAlbumViewMemory(widget.albumId);
    final offset = _scrollController.hasClients
        ? _scrollController.offset.clamp(0.0, double.infinity)
        : current.scrollOffset;
    final anchor = _visibleAnchorItem(_latestVisibleItems);
    widget.controller.saveAlbumViewMemory(
      widget.albumId,
      current.copyWith(
        scrollOffset: offset,
        viewerIndex: _lastViewedIndex ?? anchor?.$2 ?? current.viewerIndex,
        viewerUri: _lastViewedMediaId ?? anchor?.$1 ?? current.viewerUri,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _flushAlbumScrollMemory();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Keep inner filter at 'all'; global Photo/Video separation is enforced
    // strictly inside _filteredItems so GIFs stay visible in Photo albums.
    _mediaFilter = _DetailMediaFilter.all;
    _scrollController.addListener(_onScroll);
    final initial = widget.controller.findAlbumById(widget.albumId);
    widget.controller.setFocusedAlbum(widget.albumId);
    if (initial != null &&
        initial.pathEntity != null &&
        (initial.hasLoadedAllItems || initial.items.isNotEmpty)) {
      _hasAttemptedInitialLoad = true;
    }
    if (initial?.pathEntity != null) {
      _didTriggerLoadWithPath = true;
    }
    Future.microtask(() async {
      if (!mounted) return;
      final current = widget.controller.findAlbumById(widget.albumId);
      if (current == null || current.pathEntity == null) {
        // Wait for cold-start MediaStore hydration to attach pathEntity
        // rather than marking initial load complete on a silent no-op.
        return;
      }
      try {
        await widget.controller.ensureAlbumItemsLoaded(
          widget.albumId,
          loadAllPages: true,
        );
      } finally {
        if (mounted && !_hasAttemptedInitialLoad) {
          setState(() => _hasAttemptedInitialLoad = true);
        }
      }
      if (!mounted) return;
      final loaded = widget.controller.findAlbumById(widget.albumId);
      if (loaded != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _tryRestoreSavedScroll(loaded);
        });
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final initialAlbum = widget.controller.findAlbumById(widget.albumId);
      if (initialAlbum != null) _tryRestoreSavedScroll(initialAlbum);
    });
  }

  @override
  void dispose() {
    widget.controller.setFocusedAlbum(null);
    WidgetsBinding.instance.removeObserver(this);
    _flushAlbumScrollMemory();
    _autoScrollTimer?.cancel();
    _scrubberHideTimer?.cancel();
    _monthPillTimer?.cancel();
    _monthPillVisible.dispose();
    _scrubberVisible.dispose();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _showScrollToTopNotifier.dispose();
    _scrollNotifier.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.maxScrollExtent > 0) _pingScrubber();
    final showScrollToTop = _scrollController.offset > 280;
    if (_showScrollToTopNotifier.value != showScrollToTop) {
      _showScrollToTopNotifier.value = showScrollToTop;
    }
    final maxExtent = pos.maxScrollExtent;
    if (maxExtent <= 0) return;
    final fraction = (_scrollController.offset / maxExtent).clamp(0.0, 1.0);
    _scrollNotifier.value = fraction;
  }

  void _seekFastScroll(Offset globalPosition) {
    final box = _scrollViewKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !_scrollController.hasClients) return;
    final localY = box.globalToLocal(globalPosition).dy;
    // Map against the grabber track rather than the whole screen. This keeps
    // the first drag update at the current position instead of jumping to 0.
    final grabberTop = _grabberTop(context);
    final grabberTravel = _grabberTravel(context);
    final fraction =
        ((localY - grabberTop - (_scrollGrabberHeight / 2)) / grabberTravel)
            .clamp(0.0, 1.0);
    final target = _scrollController.position.maxScrollExtent * fraction;
    if ((target - _scrollController.offset).abs() > 0.5) {
      _scrollController.jumpTo(target);
    }
  }

  void _saveLayoutMemory() {
    final memory = widget.controller.getAlbumViewMemory(widget.albumId);
    widget.controller.saveAlbumViewMemory(
      widget.albumId,
      memory.copyWith(isMosaicMode: _isMosaicMode),
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    _activePointers[event.pointer] = event.position;
    if (_activePointers.length == 1 &&
        _selectionMode &&
        widget.controller.settings.omnidirectionalSelection &&
        !_isDragSelecting) {
      final idx = _hitTestGrid(
        gridCols: _latestGridCols,
        items: _latestVisibleItems,
        globalPosition: event.position,
        clampOutside: false,
      );
      if (idx != null) {
        _pendingOmnidirStartPos = event.position;
        _pendingOmnidirIdx = idx;
      }
    } else if (_activePointers.length >= 2) {
      _pendingOmnidirStartPos = null;
      _pendingOmnidirIdx = null;
    }
    if (_activePointers.length == 2) {
      final points = _activePointers.values.toList();
      _pinchStartDistance = (points[0] - points[1]).distance;
      _pinchLastFocalPoint = Offset(
        (points[0].dx + points[1].dx) / 2,
        (points[0].dy + points[1].dy) / 2,
      );
      _pinchBaseColumns = math.max(1, widget.controller.settings.gridColumns);
      if (!_isPinching) setState(() => _isPinching = true);
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_activePointers.containsKey(event.pointer)) return;
    _activePointers[event.pointer] = event.position;
    if (_activePointers.length == 1 &&
        !_isDragSelecting &&
        _pendingOmnidirStartPos != null &&
        _pendingOmnidirIdx != null &&
        _selectionMode &&
        widget.controller.settings.omnidirectionalSelection) {
      if ((event.position - _pendingOmnidirStartPos!).distance > 8) {
        final anchorIdx = _pendingOmnidirIdx!;
        _pendingOmnidirStartPos = null;
        _pendingOmnidirIdx = null;
        if (anchorIdx >= 0 && anchorIdx < _latestVisibleItems.length) {
          final item = _latestVisibleItems[anchorIdx];
          final shouldSelect = !_selectedIds.contains(item.id);
          HapticFeedback.lightImpact();
          setState(() {
            _suppressNextTileTap = true;
            _isDragSelecting = true;
            _dragSelectValue = shouldSelect;
            _dragAnchorIndex = anchorIdx;
            _lastHoveredIndex = anchorIdx;
            _preDragSelected = Set<String>.from(_selectedIds);
            _dragTouchedIds
              ..clear()
              ..add(item.id);
            if (shouldSelect) {
              _selectedIds.add(item.id);
            } else {
              _selectedIds.remove(item.id);
            }
          });
          _lastDragGlobalPos = event.position;
          _updateDragSelection(
            _latestVisibleItems,
            _latestGridCols,
            event.position,
            omnidirectionalTrail: true,
          );
          _updateDragAutoScroll(
            _latestVisibleItems,
            _latestGridCols,
            event.position,
          );
        }
        return;
      }
    }
    if (_activePointers.length == 1 && _isDragSelecting) {
      _lastDragGlobalPos = event.position;
      _updateDragSelection(
        _latestVisibleItems,
        _latestGridCols,
        event.position,
        omnidirectionalTrail:
            widget.controller.settings.omnidirectionalSelection,
      );
      _updateDragAutoScroll(
        _latestVisibleItems,
        _latestGridCols,
        event.position,
      );
      return;
    }
    if (_activePointers.length < 2 || _pinchStartDistance == null) return;
    final points = _activePointers.values.toList();
    final distance = (points[0] - points[1]).distance;
    if (distance <= 0) return;
    final focal = Offset(
      (points[0].dx + points[1].dx) / 2,
      (points[0].dy + points[1].dy) / 2,
    );
    final lastFocal = _pinchLastFocalPoint;
    if (lastFocal != null && _scrollController.hasClients) {
      final focalDelta = focal - lastFocal;
      final nextOffset = (_scrollController.offset - focalDelta.dy).clamp(
        0.0,
        _scrollController.position.maxScrollExtent,
      );
      if (nextOffset != _scrollController.offset) {
        _scrollController.jumpTo(nextOffset);
      }
    }
    _pinchLastFocalPoint = focal;
    final start = _pinchStartDistance!;
    final scale = distance / start;
    final next = (_pinchBaseColumns / scale).round().clamp(1, 32);
    final current = math.max(1, widget.controller.settings.gridColumns);
    if (next != current) {
      HapticFeedback.selectionClick();
      widget.controller.setGridColumns(next);
    }
  }

  void _onPointerUp(PointerEvent event) {
    _activePointers.remove(event.pointer);
    _pendingOmnidirStartPos = null;
    _pendingOmnidirIdx = null;
    if (_activePointers.isEmpty && _isDragSelecting) {
      _handleLongPressEnd();
    }
    if (_activePointers.isEmpty && _suppressNextTileTap) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _suppressNextTileTap = false;
      });
    }
    if (_activePointers.length == 2) {
      final points = _activePointers.values.toList();
      _pinchStartDistance = (points[0] - points[1]).distance;
      _pinchLastFocalPoint = Offset(
        (points[0].dx + points[1].dx) / 2,
        (points[0].dy + points[1].dy) / 2,
      );
      _pinchBaseColumns = math.max(1, widget.controller.settings.gridColumns);
    } else if (_activePointers.length < 2) {
      if (_pinchStartDistance != null) HapticFeedback.selectionClick();
      _pinchStartDistance = null;
      _pinchLastFocalPoint = null;
      if (_isPinching) setState(() => _isPinching = false);
    }
  }

  AlbumItem? _findAlbum(GalleryController ctrl) {
    return ctrl.findAlbumById(widget.albumId);
  }

  static const Set<String> _rawExtensions = {
    '.raw',
    '.dng',
    '.arw',
    '.cr2',
    '.cr3',
    '.nef',
    '.raf',
    '.orf',
    '.rw2',
    '.pef',
    '.srw',
  };

  static double _parseSizeMb(String label) {
    final match = RegExp(
      r'([0-9]+(?:\.[0-9]+)?)\s*(KB|MB|GB)',
      caseSensitive: false,
    ).firstMatch(label);
    if (match == null) return 0;
    final value = double.tryParse(match.group(1) ?? '') ?? 0;
    final unit = (match.group(2) ?? 'MB').toUpperCase();
    return switch (unit) {
      'KB' => value / 1024.0,
      'GB' => value * 1024.0,
      _ => value,
    };
  }

  static int _parseDurationSeconds(MediaItem item) {
    final entityDur = item.assetEntity?.duration ?? 0;
    if (entityDur > 0) return entityDur;
    final label = item.durationLabel;
    if (label == null || label.isEmpty) return 0;
    final parts = label.split(':').map((p) => int.tryParse(p) ?? 0).toList();
    if (parts.length == 2) return parts[0] * 60 + parts[1];
    if (parts.length == 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
    return 0;
  }

  static double _effectiveAspectRatio(MediaItem item) {
    final entity = item.assetEntity;
    if (entity != null && entity.width > 0 && entity.height > 0) {
      return entity.width / entity.height;
    }
    return item.aspectRatio;
  }

  static int _pixelArea(MediaItem item) {
    final entity = item.assetEntity;
    if (entity != null && entity.width > 0 && entity.height > 0) {
      return entity.width * entity.height;
    }
    return (item.aspectRatio * 1000).round();
  }

  List<MediaItem> _filteredItems(AlbumItem album) {
    final showHidden = widget.controller.settings.showHiddenItems;
    final globalFilter = widget.ignoreGlobalFilter
        ? AlbumFilter.all
        : widget.controller.albumFilter;
    final cacheKey = Object.hash(
      album.id,
      album.items.length,
      identical(album.items, _cachedItemsSource)
          ? _cachedItemsSourceToken
          : album.items.hashCode,
      showHidden,
      globalFilter,
      _mediaFilter,
      _orientation,
      _sizeFilter,
      _searchQuery,
      _sortBy,
      _sortOrder,
      _groupBy,
      _randomSeed,
    );
    if (_cachedItemsKey == cacheKey &&
        identical(album.items, _cachedItemsSource)) {
      return _cachedFilteredItems;
    }
    if (_cachedItemsSource != null &&
        globalFilter == AlbumFilter.all &&
        _cachedItemsSource!.length == album.items.length &&
        _cachedFilteredItems.length == album.items.length &&
        _sortBy != _DetailSortBy.name &&
        _searchQuery.isEmpty &&
        _groupBy == _DetailGroupBy.none) {
      final byId = {for (final item in album.items) item.id: item};
      if (_cachedFilteredItems.every((item) => byId.containsKey(item.id))) {
        _cachedFilteredItems = [
          for (final item in _cachedFilteredItems) byId[item.id]!,
        ];
        _cachedItemsSource = album.items;
        _cachedItemsSourceToken++;
        _cachedItemsKey = Object.hash(
          album.id,
          album.items.length,
          _cachedItemsSourceToken,
          showHidden,
          globalFilter,
          _mediaFilter,
          _orientation,
          _sizeFilter,
          _searchQuery,
          _sortBy,
          _sortOrder,
          _groupBy,
          _randomSeed,
        );
        return _cachedFilteredItems;
      }
    }
    _cachedItemsSource = album.items;
    _cachedItemsSourceToken++;
    final nextKey = Object.hash(
      album.id,
      album.items.length,
      _cachedItemsSourceToken,
      showHidden,
      globalFilter,
      _mediaFilter,
      _orientation,
      _sizeFilter,
      _searchQuery,
      _sortBy,
      _sortOrder,
      _groupBy,
      _randomSeed,
    );

    final baseItems = showHidden
        ? album.items
        : album.items.where((item) => !item.isHidden);
    Iterable<MediaItem> items = baseItems;
    // Strict media-type separation for shared folders (e.g. Instagram):
    // Photo albums keep photos + GIFs/animated images; Video albums keep videos only.
    if (globalFilter == AlbumFilter.photoAlbums) {
      items = items.where((m) => !m.isVideo);
    } else if (globalFilter == AlbumFilter.videoAlbums) {
      items = items.where((m) => m.isVideo);
    }
    // Reconcile stale global filter: if a leftover Photo/Video filter hides
    // every single item in an album when no inner filter/search is active,
    // show the album's actual items instead of a false empty state.
    if (items.isEmpty &&
        baseItems.isNotEmpty &&
        globalFilter != AlbumFilter.all &&
        _mediaFilter == _DetailMediaFilter.all &&
        _orientation == _DetailOrientation.any &&
        _sizeFilter == _DetailSizeFilter.any &&
        _searchQuery.trim().isEmpty) {
      items = baseItems;
    }
    final albumIsScreenshots = album.title.toLowerCase().contains('screenshot');
    switch (_mediaFilter) {
      case _DetailMediaFilter.all:
        break;
      case _DetailMediaFilter.photos:
        items = items.where((m) => !m.isVideo && !m.isGif);
        break;
      case _DetailMediaFilter.videos:
        items = items.where((m) => m.isVideo);
        break;
      case _DetailMediaFilter.gifs:
        items = items.where((m) {
          final lower = m.title.toLowerCase();
          final mime = (m.assetEntity?.mimeType ?? '').toLowerCase();
          return m.isGif ||
              mime.contains('gif') ||
              mime.contains('apng') ||
              lower.endsWith('.gif') ||
              lower.endsWith('.apng');
        });
        break;
      case _DetailMediaFilter.raw:
        items = items.where((m) {
          final lower = m.title.toLowerCase();
          final mime = (m.assetEntity?.mimeType ?? '').toLowerCase();
          return _rawExtensions.any(lower.endsWith) ||
              lower.endsWith('.cr3') ||
              lower.endsWith('.jxl') ||
              mime.contains('dng') ||
              mime.contains('raw');
        });
        break;
      case _DetailMediaFilter.screenshots:
        items = items.where((m) {
          final titleMatch = m.title.toLowerCase().contains('screenshot');
          final pathMatch = (m.assetEntity?.relativePath ?? '')
              .toLowerCase()
              .contains('screenshot');
          return titleMatch || pathMatch || albumIsScreenshots;
        });
        break;
      case _DetailMediaFilter.favorites:
        items = items.where(
          (m) => m.isFavorite || (m.assetEntity?.isFavorite ?? false),
        );
        break;
    }

    if (_orientation != _DetailOrientation.any) {
      items = items.where((m) {
        final ratio = _effectiveAspectRatio(m);
        return switch (_orientation) {
          _DetailOrientation.portrait => ratio < 0.95,
          _DetailOrientation.landscape => ratio > 1.05,
          _DetailOrientation.square => ratio >= 0.95 && ratio <= 1.05,
          _DetailOrientation.any => true,
        };
      });
    }
    if (_sizeFilter != _DetailSizeFilter.any) {
      items = items.where((m) {
        final mb = _parseSizeMb(m.sizeLabel);
        return switch (_sizeFilter) {
          _DetailSizeFilter.under2 => mb < 2,
          _DetailSizeFilter.twoTo10 => mb >= 2 && mb <= 10,
          _DetailSizeFilter.over10 => mb > 10,
          _DetailSizeFilter.any => true,
        };
      });
    }

    if (_searchQuery.trim().isNotEmpty) {
      items = items.where(
        (m) => SolariumSearchMatcher.matches(_searchQuery, [
          m.title,
          GalleryController.extractMediaBaseTitle(m),
          ...widget.controller.mediaSearchAliasesFor(m.id),
          m.assetEntity?.title,
          m.dateLabel,
          m.monthYear,
        ]),
      );
    }

    final list = items.toList();
    if (_sortBy == _DetailSortBy.random) {
      list.shuffle(math.Random(_randomSeed));
      return _sortOrder == _DetailSortOrder.oldestFirst
          ? list.reversed.toList()
          : list;
    }

    final originalIndex = <String, int>{
      for (var i = 0; i < list.length; i++) list[i].id: i,
    };
    final nameKey = _sortBy == _DetailSortBy.name
        ? <String, String>{for (final m in list) m.id: m.title.toLowerCase()}
        : const <String, String>{};
    final sizeKey = _sortBy == _DetailSortBy.fileSize
        ? <String, double>{for (final m in list) m.id: _parseSizeMb(m.sizeLabel)}
        : const <String, double>{};
    final areaKey = _sortBy == _DetailSortBy.resolution
        ? <String, int>{for (final m in list) m.id: _pixelArea(m)}
        : const <String, int>{};
    final durKey = _sortBy == _DetailSortBy.duration
        ? <String, int>{for (final m in list) m.id: _parseDurationSeconds(m)}
        : const <String, int>{};

    int compareDesc(MediaItem a, MediaItem b) {
      int cmp;
      switch (_sortBy) {
        case _DetailSortBy.dateTaken:
          final ad = a.assetEntity?.createDateTime;
          final bd = b.assetEntity?.createDateTime;
          if (ad != null && bd != null) {
            cmp = bd.compareTo(ad);
          } else {
            cmp = (originalIndex[a.id] ?? 0).compareTo(
              originalIndex[b.id] ?? 0,
            );
          }
        case _DetailSortBy.dateModified:
          final ad =
              a.assetEntity?.modifiedDateTime ?? a.assetEntity?.createDateTime;
          final bd =
              b.assetEntity?.modifiedDateTime ?? b.assetEntity?.createDateTime;
          if (ad != null && bd != null) {
            cmp = bd.compareTo(ad);
          } else {
            cmp = (originalIndex[a.id] ?? 0).compareTo(
              originalIndex[b.id] ?? 0,
            );
          }
        case _DetailSortBy.name:
          cmp = (nameKey[a.id] ?? '').compareTo(nameKey[b.id] ?? '');
        case _DetailSortBy.fileSize:
          cmp = (sizeKey[b.id] ?? 0).compareTo(sizeKey[a.id] ?? 0);
        case _DetailSortBy.resolution:
          cmp = (areaKey[b.id] ?? 0).compareTo(areaKey[a.id] ?? 0);
        case _DetailSortBy.duration:
          cmp = (durKey[b.id] ?? 0).compareTo(durKey[a.id] ?? 0);
        case _DetailSortBy.random:
          cmp = 0;
      }
      if (cmp != 0) return cmp;
      return (originalIndex[a.id] ?? 0).compareTo(originalIndex[b.id] ?? 0);
    }

    list.sort((a, b) {
      final res = compareDesc(a, b);
      return _sortOrder == _DetailSortOrder.oldestFirst ? -res : res;
    });

    if (_groupBy == _DetailGroupBy.none) {
      _cachedItemsKey = nextKey;
      _cachedFilteredItems = list;
      _cachedGroupSections = const [];
      return list;
    }

    final grouped = <String, List<MediaItem>>{};
    for (final item in list) {
      final key = switch (_groupBy) {
        _DetailGroupBy.day =>
          item.dateLabel.isNotEmpty ? item.dateLabel : 'Unknown date',
        _DetailGroupBy.month =>
          item.monthYear.isNotEmpty ? item.monthYear : 'Unknown month',
        _DetailGroupBy.type =>
          item.isVideo
              ? 'Videos'
              : (item.isGif || item.title.toLowerCase().endsWith('.gif')
                    ? 'GIFs'
                    : 'Photos'),
        _DetailGroupBy.none => '',
      };
      grouped.putIfAbsent(key, () => []).add(item);
    }
    final result = grouped.values.expand((g) => g).toList();
    _cachedItemsKey = nextKey;
    _cachedFilteredItems = result;
    _cachedGroupSections = const [];
    return result;
  }

  List<MediaItem>? _cachedItemsSource;
  int _cachedItemsSourceToken = 0;

  List<_AlbumGroupSection> _buildGroupSections(List<MediaItem> items) {
    if (_groupBy == _DetailGroupBy.none || items.isEmpty) {
      return const [];
    }
    if (_cachedGroupSections.isNotEmpty &&
        identical(items, _cachedFilteredItems)) {
      return _cachedGroupSections;
    }
    final sections = <_AlbumGroupSection>[];
    String? currentKey;
    var bucket = <MediaItem>[];
    var startIndex = 0;

    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final key = switch (_groupBy) {
        _DetailGroupBy.day =>
          item.dateLabel.isNotEmpty ? item.dateLabel : 'Unknown date',
        _DetailGroupBy.month =>
          item.monthYear.isNotEmpty ? item.monthYear : 'Unknown month',
        _DetailGroupBy.type =>
          item.isVideo
              ? 'Videos'
              : (item.isGif || item.title.toLowerCase().endsWith('.gif')
                    ? 'GIFs'
                    : 'Photos'),
        _DetailGroupBy.none => '',
      };
      if (currentKey != null && key != currentKey) {
        sections.add(
          _AlbumGroupSection(
            title: currentKey,
            items: bucket,
            startIndex: startIndex,
          ),
        );
        bucket = <MediaItem>[];
        startIndex = i;
      }
      currentKey = key;
      bucket.add(item);
    }
    if (currentKey != null && bucket.isNotEmpty) {
      sections.add(
        _AlbumGroupSection(
          title: currentKey,
          items: bucket,
          startIndex: startIndex,
        ),
      );
    }
    if (identical(items, _cachedFilteredItems)) {
      _cachedGroupSections = sections;
    }
    return sections;
  }

  String _currentDateBadge(AlbumItem album, List<MediaItem> items) {
    if (items.isEmpty) return album.latestDate;
    final idx = (_scrollFraction * (items.length - 1)).round().clamp(
      0,
      items.length - 1,
    );
    return _activeDatePill ?? items[idx].monthYear;
  }

  void _scrollToViewedItem(
    List<MediaItem> items, {
    int? index,
    String? mediaId,
  }) {
    if (!mounted || items.isEmpty || !_scrollController.hasClients) return;
    int targetIdx = -1;
    if (mediaId != null && mediaId.isNotEmpty) {
      targetIdx = items.indexWhere((m) => m.id == mediaId);
    }
    if (targetIdx < 0 && index != null) {
      targetIdx = index.clamp(0, items.length - 1);
    }
    if (targetIdx < 0) return;

    final cols = widget.controller.settings.gridColumns.clamp(1, 32);
    final viewportWidth = MediaQuery.sizeOf(context).width;
    const spacing = 1.5;
    final tileSize = (viewportWidth - spacing * (cols - 1)) / cols;
    final row = targetIdx ~/ cols;
    final rowExtent = tileSize + spacing;
    final viewportHeight = _scrollController.position.viewportDimension;
    final rawOffset = (row * rowExtent) - (viewportHeight * 0.35);
    final maxScroll = _scrollController.position.maxScrollExtent;
    final targetOffset = rawOffset.clamp(0.0, maxScroll);
    if ((_scrollController.offset - targetOffset).abs() < 4.0) return;
    _scrollController.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _openViewer(
    AlbumItem album,
    List<MediaItem> items,
    int initialIndex, {
    bool startSlideshow = false,
  }) async {
    if (items.isEmpty) return;
    final safeRequestedIndex = initialIndex.clamp(0, items.length - 1);
    final tappedMediaId = items[safeRequestedIndex].id;
    final resolvedIndex = items.indexWhere((item) => item.id == tappedMediaId);
    if (resolvedIndex < 0) return;
    final tappedAsset = items[resolvedIndex].assetEntity;
    if (tappedAsset != null && !items[resolvedIndex].isVideo) {
      final neighbors = <AssetEntity>[];
      for (int offset = -3; offset <= 3; offset++) {
        final idx = resolvedIndex + offset;
        if (idx >= 0 && idx < items.length && items[idx].assetEntity != null) {
          neighbors.add(items[idx].assetEntity!);
        }
      }
      DeviceFullImage.warmPaths(neighbors);
      final decodeW =
          (MediaQuery.sizeOf(context).width *
                  MediaQuery.devicePixelRatioOf(context))
              .round()
              .clamp(1080, 1440);
      await DeviceFullImage.prepareForOpen(
        context,
        tappedAsset,
        cacheWidth: decodeW,
      );
      if (!mounted) return;
    }
    HapticFeedback.selectionClick();
    if (items[resolvedIndex].isVideo) {
      Navigator.of(context).push(
        PageRouteBuilder<void>(
          opaque: false,
          barrierColor: Colors.transparent,
          transitionDuration: const Duration(milliseconds: 120),
          reverseTransitionDuration: const Duration(milliseconds: 100),
          pageBuilder: (_, _, _) => VideoPlayerScreen(
            controller: widget.controller,
            albumTitle: album.title,
            item: items[resolvedIndex],
            playlist: items,
            initialIndex: resolvedIndex,
          ),
          transitionsBuilder: (_, animation, _, child) => FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
            child: child,
          ),
        ),
      );
      return;
    }
    _lastViewedIndex = resolvedIndex;
    _lastViewedMediaId = tappedMediaId;
    await Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => MediaViewerScreen(
          controller: widget.controller,
          albumId: album.id,
          albumTitle: album.title,
          items: items,
          initialIndex: resolvedIndex,
          autoPlaySlideshow: startSlideshow,
          onActiveItemChanged: (idx, id) {
            _lastViewedIndex = idx;
            _lastViewedMediaId = id;
          },
        ),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToViewedItem(
        items,
        index: _lastViewedIndex,
        mediaId: _lastViewedMediaId,
      );
      _flushAlbumScrollMemory();
    });
  }

  void _exitSelectionMode() {
    _autoScrollTimer?.cancel();
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
      _isDragSelecting = false;
      _dragAnchorIndex = null;
      _dragTouchedIds.clear();
      _lastHoveredIndex = null;
      _suppressNextTileTap = false;
    });
  }

  void _toggleSelectAll(List<MediaItem> items) {
    HapticFeedback.lightImpact();
    _suppressNextTileTap = false;
    setState(() {
      _selectionMode = true;
      final allCurrentlySelected =
          items.isNotEmpty && items.every((m) => _selectedIds.contains(m.id));
      if (allCurrentlySelected) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(items.map((m) => m.id));
      }
    });
  }

  int? _hitTestGrid({
    required int gridCols,
    required List<MediaItem> items,
    required Offset globalPosition,
    required bool clampOutside,
  }) {
    if (_groupBy != _DetailGroupBy.none) {
      final sections = _buildGroupSections(items);
      final scrollBox =
          _scrollViewKey.currentContext?.findRenderObject() as RenderBox?;
      if (scrollBox == null || !_scrollController.hasClients) return null;
      final local = scrollBox.globalToLocal(globalPosition);
      for (var i = 0; i < sections.length && i < _groupGridKeys.length; i++) {
        final section = sections[i];
        final key = _groupGridKeys[i];
        final sliver =
            key.currentContext?.findRenderObject() as RenderSliverGrid?;
        if (sliver == null) continue;
        final contentY =
            local.dy +
            _scrollController.offset -
            sliver.constraints.precedingScrollExtent;
        int? localIdx;
        if (_isMosaicMode) {
          final layout = _MosaicGridDelegate(
            crossAxisCount: gridCols,
            spacing: 1.5,
          ).buildMosaicLayout(sliver.constraints);
          localIdx = layout.hitTestIndex(
            localX: local.dx,
            contentY: contentY,
            itemCount: section.items.length,
            clampOutside: false,
          );
        } else {
          localIdx = hitTestSliverGridIndex(
            scrollViewKey: _scrollViewKey,
            sliverGridKey: key,
            scrollController: _scrollController,
            globalPosition: globalPosition,
            crossAxisCount: gridCols,
            crossAxisSpacing: 1.5,
            mainAxisSpacing: 1.5,
            childAspectRatio: 1.0,
            itemCount: section.items.length,
            clampOutside: false,
          );
        }
        if (localIdx != null) {
          return section.startIndex + localIdx;
        }
      }
      if (!clampOutside || items.isEmpty) return null;
      return local.dy < scrollBox.size.height / 2 ? 0 : items.length - 1;
    }

    if (_isMosaicMode) {
      final scrollBox =
          _scrollViewKey.currentContext?.findRenderObject() as RenderBox?;
      final sliver =
          _sliverGridKey.currentContext?.findRenderObject()
              as RenderSliverGrid?;
      if (scrollBox == null ||
          sliver == null ||
          !_scrollController.hasClients) {
        return null;
      }
      final local = scrollBox.globalToLocal(globalPosition);
      final contentY =
          local.dy +
          _scrollController.offset -
          sliver.constraints.precedingScrollExtent;
      final layout = _MosaicGridDelegate(
        crossAxisCount: gridCols,
        spacing: 1.5,
      ).buildMosaicLayout(sliver.constraints);
      return layout.hitTestIndex(
        localX: local.dx,
        contentY: contentY,
        itemCount: items.length,
        clampOutside: clampOutside,
      );
    }
    return hitTestSliverGridIndex(
      scrollViewKey: _scrollViewKey,
      sliverGridKey: _sliverGridKey,
      scrollController: _scrollController,
      globalPosition: globalPosition,
      crossAxisCount: gridCols,
      crossAxisSpacing: 1.5,
      mainAxisSpacing: 1.5,
      childAspectRatio: 1.0,
      itemCount: items.length,
      clampOutside: clampOutside,
    );
  }

  void _handleLongPressStart(
    GalleryController ctrl,
    SolariumPalette palette,
    AlbumItem album,
    List<MediaItem> items,
    int gridCols,
    Offset globalPosition,
  ) {
    if (_isDragSelecting) return;
    final idx = _hitTestGrid(
      gridCols: gridCols,
      items: items,
      globalPosition: globalPosition,
      clampOutside: false,
    );

    if (idx == null) {
      // Background press-and-hold opens folder context options
      HapticFeedback.lightImpact();
      _openFolderMenu(ctrl, palette, album, alignTopRight: false);
      return;
    }

    HapticFeedback.lightImpact();
    final item = items[idx];
    final shouldSelect = !_selectedIds.contains(item.id);
    setState(() {
      _selectionMode = true;
      _isDragSelecting = true;
      _dragSelectValue = shouldSelect;
      _dragAnchorIndex = idx;
      _lastHoveredIndex = idx;
      _preDragSelected = Set<String>.from(_selectedIds);
      _dragTouchedIds
        ..clear()
        ..add(item.id);
      if (shouldSelect) {
        _selectedIds.add(item.id);
      } else {
        _selectedIds.remove(item.id);
      }
    });
  }

  void _handleLongPressMove(
    List<MediaItem> items,
    int gridCols,
    Offset globalPosition,
  ) {
    if (!_isDragSelecting) return;
    _lastDragGlobalPos = globalPosition;
    _updateDragSelection(
      items,
      gridCols,
      globalPosition,
      omnidirectionalTrail: widget.controller.settings.omnidirectionalSelection,
    );
    _updateDragAutoScroll(items, gridCols, globalPosition);
  }

  void _updateDragSelection(
    List<MediaItem> items,
    int gridCols,
    Offset globalPosition, {
    required bool omnidirectionalTrail,
  }) {
    final idx = _hitTestGrid(
      gridCols: gridCols,
      items: items,
      globalPosition: globalPosition,
      clampOutside: !omnidirectionalTrail,
    );
    if (idx == null ||
        idx < 0 ||
        idx >= items.length ||
        idx == _lastHoveredIndex) {
      return;
    }
    _lastHoveredIndex = idx;

    if (omnidirectionalTrail) {
      final item = items[idx];
      if (!_dragTouchedIds.add(item.id)) return;
      HapticFeedback.lightImpact();
      setState(() {
        if (_dragSelectValue) {
          _selectedIds.add(item.id);
        } else {
          _selectedIds.remove(item.id);
        }
      });
      return;
    }

    final anchor = _dragAnchorIndex;
    if (anchor == null) return;
    final start = idx < anchor ? idx : anchor;
    final end = idx > anchor ? idx : anchor;
    final next = Set<String>.from(_preDragSelected);
    for (var i = start; i <= end; i++) {
      if (_dragSelectValue) {
        next.add(items[i].id);
      } else {
        next.remove(items[i].id);
      }
    }
    HapticFeedback.lightImpact();
    setState(() {
      _selectedIds
        ..clear()
        ..addAll(next);
    });
  }

  void _updateDragAutoScroll(
    List<MediaItem> items,
    int gridCols,
    Offset globalPosition,
  ) {
    final box = _scrollViewKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !_scrollController.hasClients) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;

    double delta = 0;
    if (globalPosition.dy < top + 64) {
      delta = -11;
    } else if (globalPosition.dy > bottom - 110) {
      delta = 11;
    }

    if (delta == 0) {
      _autoScrollTimer?.cancel();
      _autoScrollTimer = null;
      return;
    }

    _autoScrollTimer ??= Timer.periodic(const Duration(milliseconds: 22), (_) {
      if (!_isDragSelecting || !_scrollController.hasClients) {
        _autoScrollTimer?.cancel();
        _autoScrollTimer = null;
        return;
      }
      final pos = _scrollController.position;
      final nextOffset = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
      if (nextOffset != pos.pixels) {
        _scrollController.jumpTo(nextOffset);
        if (_lastDragGlobalPos != null) {
          _updateDragSelection(
            items,
            gridCols,
            _lastDragGlobalPos!,
            omnidirectionalTrail:
                widget.controller.settings.omnidirectionalSelection,
          );
        }
      }
    });
  }

  void _handleLongPressEnd() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    if (_isDragSelecting) {
      setState(() {
        _isDragSelecting = false;
        _dragAnchorIndex = null;
        _dragTouchedIds.clear();
        _lastHoveredIndex = null;
      });
    }
  }

  Future<void> _openFolderMenu(
    GalleryController ctrl,
    SolariumPalette palette,
    AlbumItem album, {
    bool alignTopRight = true,
  }) async {
    await showFolderContextMenu(
      context: context,
      controller: ctrl,
      palette: palette,
      album: album,
      alignTopRight: alignTopRight,
      onChangeCover: () => _showCoverPickerSheet(ctrl, palette, album),
      onExcludeAlbum: () {
        ctrl.excludeAlbum(album.id);
        Navigator.of(context).pop();
        showSolariumToast(
          context,
          'Excluded "${album.title}" from gallery',
          bottom: 110,
        );
      },
      onDeleteAlbum: () => _deleteAlbumFromMenu(ctrl, palette, album),
    );
  }

  Future<bool> _confirmDeleteDialog(
    SolariumPalette palette,
    String title,
    String message, {
    String confirmLabel = 'Delete',
  }) => showSolariumDeleteConfirmation(
    context: context,
    palette: palette,
    title: title,
    message: message,
    confirmLabel: confirmLabel,
  );

  Future<void> _showSelectedMediaDetailsSheet({
    required GalleryController ctrl,
    required SolariumPalette palette,
    required AlbumItem album,
    required MediaItem item,
    required List<MediaItem> allItems,
  }) async {
    await showMediaDetailsSheet(
      context: context,
      palette: palette,
      item: item,
      albumTitle: album.title,
      description: ctrl.mediaDescription(item.id),
      onDescriptionChanged: (value) => ctrl.setMediaDescription(item.id, value),
      onShare: () async {
        await ctrl.shareItems([item]);
        if (mounted) {
          showSolariumToast(context, 'Shared ${item.title}', bottom: 150);
        }
      },
      onCopyClipboard: () async {
        final file = await item.assetEntity?.file;
        await Clipboard.setData(ClipboardData(text: file?.path ?? item.id));
        if (mounted) {
          showSolariumToast(context, 'Copied media reference', bottom: 150);
        }
      },
      onHide: () async {
        ctrl.hideMediaItems(album.id, {item.id});
        if (mounted) {
          _exitSelectionMode();
          showSolariumToast(context, 'Hidden ${item.title}', bottom: 150);
        }
      },
      onUseAs: () async {
        await ctrl.useMediaAs(item);
        if (mounted) {
          showSolariumToast(context, 'Opened Use as', bottom: 150);
        }
      },
      onCopy: () async {
        final target = await showTargetAlbumPickerSheet(
          context: context,
          controller: ctrl,
          palette: palette,
          title: 'Copy to album',
        );
        if (target == null) return;
        await ctrl.copyItemsToAlbum(album.id, {item.id}, target.id);
        if (mounted) {
          showSolariumToast(context, 'Copied to ${target.title}', bottom: 150);
        }
      },
      onMove: () async {
        final target = await showTargetAlbumPickerSheet(
          context: context,
          controller: ctrl,
          palette: palette,
          title: 'Move to album',
          excludeAlbumId: album.id,
        );
        if (target == null) return;
        await ctrl.moveItemsToAlbum(album.id, {item.id}, target.id);
        if (mounted) {
          _exitSelectionMode();
          showSolariumToast(context, 'Moved to ${target.title}', bottom: 150);
        }
      },
      onEdit: () async {
        final idx = allItems.indexWhere((m) => m.id == item.id);
        if (idx >= 0) {
          await _openViewer(album, allItems, idx);
        }
      },
      onAddToFolder: () async {
        final target = await showTargetAlbumPickerSheet(
          context: context,
          controller: ctrl,
          palette: palette,
          title: 'Add to folder',
        );
        if (target == null) return;
        await ctrl.copyItemsToAlbum(album.id, {item.id}, target.id);
        if (mounted) {
          showSolariumToast(context, 'Added to ${target.title}', bottom: 150);
        }
      },
      onRename: (value) async {
        await ctrl.renameMediaItem(album.id, item.id, value);
        final updated = ctrl
            .findAlbumById(album.id)
            ?.items
            .where((m) => m.id == item.id)
            .firstOrNull;
        if (mounted) {
          showSolariumToast(context, 'Renamed media', bottom: 150);
        }
        return updated?.title ?? value;
      },
      onDateChanged: (value) async {
        final file = await item.assetEntity?.file;
        await ctrl.setMediaDateOverride(item.id, value, path: file?.path);
        if (mounted) {
          showSolariumToast(context, 'Date and time updated', bottom: 150);
        }
      },
      onLocation: () async {
        HapticFeedback.selectionClick();
        await showSolariumInfoDialog(
          context: context,
          palette: palette,
          title: 'Location',
          message: 'No GPS coordinates are embedded in this media file.',
        );
      },
      onExif: () async {
        HapticFeedback.selectionClick();
        await showSolariumInfoDialog(
          context: context,
          palette: palette,
          title: 'EXIF information',
          message:
              '${item.assetEntity?.mimeType ?? 'media/*'}\n\n'
              'No embedded camera EXIF tags were found.',
        );
      },
    );
  }

  Future<void> _deleteAlbumFromMenu(
    GalleryController ctrl,
    SolariumPalette palette,
    AlbumItem album,
  ) async {
    final activeAlbum = ctrl.findAlbumById(album.id) ?? album;
    if (!ctrl.settings.deleteInstantly) {
      final count = activeAlbum.displayItemCount;
      final itemWord = count == 1 ? 'item' : 'items';
      final confirmed = await _confirmDeleteDialog(
        palette,
        'Delete "${activeAlbum.title}"?',
        '$count $itemWord · ${activeAlbum.displaySize}\n\nThis album will be moved to Trash.',
        confirmLabel: 'Delete album',
      );
      if (!confirmed || !mounted) return;
    }
    await ctrl.ensureAlbumItemsLoaded(activeAlbum.id, loadAllPages: true);
    if (!mounted) return;
    final currentAlbum = ctrl.findAlbumById(activeAlbum.id) ?? activeAlbum;
    final ok = await ctrl.deleteAlbum(currentAlbum.id);
    if (!mounted) return;
    if (ok) {
      showSolariumToast(
        context,
        'Deleted "${currentAlbum.title}"',
        bottom: 110,
      );
      Navigator.of(context).pop();
    } else {
      showSolariumToast(
        context,
        'Could not delete "${currentAlbum.title}"',
        bottom: 110,
      );
    }
  }

  Future<void> _showCoverPickerSheet(
    GalleryController ctrl,
    SolariumPalette palette,
    AlbumItem album,
  ) async {
    AlbumItem? selectedFolder;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.menuSurface,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final folders = ctrl.visibleAlbums.toList()
            ..sort(
              (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
            );
          final current = selectedFolder;
          final candidates =
              current?.items.take(80).toList() ?? const <MediaItem>[];
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.88,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (current != null)
                          IconButton(
                            onPressed: () =>
                                setSheetState(() => selectedFolder = null),
                            icon: Icon(
                              Icons.arrow_back_rounded,
                              color: palette.textPrimary,
                            ),
                          ),
                        Expanded(
                          child: Text(
                            current == null
                                ? 'Choose album cover'
                                : current.title,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (current == null)
                          Text(
                            '${folders.length} folders',
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: current == null
                          ? ListView.builder(
                              physics: const BouncingScrollPhysics(),
                              itemCount: folders.length,
                              itemBuilder: (context, index) {
                                final folder = folders[index];
                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  leading: SizedBox(
                                    width: 52,
                                    height: 52,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: AlbumCoverArtwork(album: folder),
                                    ),
                                  ),
                                  title: Text(
                                    folder.title,
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${folder.formattedCount} items',
                                    style: TextStyle(
                                      color: palette.textSecondary,
                                      fontSize: 12,
                                    ),
                                  ),
                                  trailing: Icon(
                                    Icons.chevron_right_rounded,
                                    color: palette.textSecondary,
                                  ),
                                  onTap: () async {
                                    await ctrl.ensureAlbumItemsLoaded(
                                      folder.id,
                                      loadAllPages: true,
                                    );
                                    if (sheetCtx.mounted) {
                                      setSheetState(
                                        () => selectedFolder = ctrl.allAlbums
                                            .firstWhere(
                                              (a) => a.id == folder.id,
                                              orElse: () => folder,
                                            ),
                                      );
                                    }
                                  },
                                );
                              },
                            )
                          : candidates.isEmpty
                          ? Center(
                              child: Text(
                                'No items available for cover',
                                style: TextStyle(color: palette.textSecondary),
                              ),
                            )
                          : GridView.builder(
                              cacheExtent: 1200,
                              addAutomaticKeepAlives: true,
                              physics: const BouncingScrollPhysics(),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 4,
                                    crossAxisSpacing: 6,
                                    mainAxisSpacing: 6,
                                  ),
                              itemCount: candidates.length,
                              itemBuilder: (context, idx) {
                                final media = candidates[idx];
                                return GestureDetector(
                                  onTap: () {
                                    ctrl.changeAlbumCover(album.id, media);
                                    Navigator.pop(sheetCtx);
                                    showSolariumToast(
                                      this.context,
                                      'Album cover updated',
                                    );
                                  },
                                  child: MediaArtworkTile(
                                    item: media,
                                    borderRadius: 10,
                                    thumbnailSize: 360,
                                    showBadges: false,
                                  ),
                                );
                              },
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

  Future<void> _showSortFilterSheet(SolariumPalette palette) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.menuSurface,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: palette.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      SolariumStrings.tx('Sort & Filter'),
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      SolariumStrings.tx('Media Type'),
                      style: TextStyle(
                        color: palette.accentSoftText,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in {
                          _DetailMediaFilter.all: 'All',
                          _DetailMediaFilter.photos: 'Photos',
                          _DetailMediaFilter.videos: 'Videos',
                          _DetailMediaFilter.gifs: 'GIFs',
                          _DetailMediaFilter.raw: 'RAW',
                          _DetailMediaFilter.screenshots: SolariumStrings.tr(
                            'screenshots',
                          ),
                          _DetailMediaFilter.favorites: SolariumStrings.tr(
                            'favourites',
                          ),
                        }.entries)
                          ChoiceChip(
                            label: Text(entry.value),
                            selected: _mediaFilter == entry.key,
                            selectedColor: palette.accentPill,
                            backgroundColor: palette.pill,
                            labelStyle: TextStyle(
                              color: _mediaFilter == entry.key
                                  ? palette.accentPillText
                                  : palette.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                            side: BorderSide(color: palette.border),
                            onSelected: (_) {
                              setState(() => _mediaFilter = entry.key);
                              setModalState(() {});
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      SolariumStrings.tx('Orientation'),
                      style: TextStyle(
                        color: palette.accentSoftText,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final entry in {
                            _DetailOrientation.any: 'Any',
                            _DetailOrientation.portrait: 'Portrait',
                            _DetailOrientation.landscape: 'Landscape',
                            _DetailOrientation.square: 'Square',
                          }.entries)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(entry.value),
                                selected: _orientation == entry.key,
                                onSelected: (_) {
                                  setState(() => _orientation = entry.key);
                                  setModalState(() {});
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      SolariumStrings.tx('File Size'),
                      style: TextStyle(
                        color: palette.accentSoftText,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final entry in {
                            _DetailSizeFilter.any: 'Any size',
                            _DetailSizeFilter.under2: '< 2 MB',
                            _DetailSizeFilter.twoTo10: '2–10 MB',
                            _DetailSizeFilter.over10: '> 10 MB',
                          }.entries)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(entry.value),
                                selected: _sizeFilter == entry.key,
                                onSelected: (_) {
                                  setState(() => _sizeFilter = entry.key);
                                  setModalState(() {});
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      SolariumStrings.tx('Sort By'),
                      style: TextStyle(
                        color: palette.accentSoftText,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final entry in {
                            _DetailSortBy.dateTaken: 'Date taken',
                            _DetailSortBy.dateModified: 'Date modified',
                            _DetailSortBy.name: 'Name',
                            _DetailSortBy.fileSize: 'File size',
                            _DetailSortBy.resolution: 'Resolution',
                            _DetailSortBy.duration: 'Duration',
                            _DetailSortBy.random: 'Random / Shuffle',
                          }.entries)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(entry.value),
                                selected: _sortBy == entry.key,
                                onSelected: (_) {
                                  setState(() {
                                    _sortBy = entry.key;
                                    if (entry.key == _DetailSortBy.random) {
                                      _randomSeed =
                                          DateTime.now().microsecondsSinceEpoch;
                                    }
                                  });
                                  setModalState(() {});
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      SolariumStrings.tx('Group By'),
                      style: TextStyle(
                        color: palette.accentSoftText,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final entry in {
                            _DetailGroupBy.none: 'None',
                            _DetailGroupBy.day: 'By day',
                            _DetailGroupBy.month: 'By month',
                            _DetailGroupBy.type: 'By type',
                          }.entries)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(entry.value),
                                selected: _groupBy == entry.key,
                                onSelected: (_) {
                                  setState(() => _groupBy = entry.key);
                                  setModalState(() {});
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      SolariumStrings.tx('Sort Order'),
                      style: TextStyle(
                        color: palette.accentSoftText,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: Text(SolariumStrings.tr('newest_first')),
                          selected: _sortOrder == _DetailSortOrder.newestFirst,
                          selectedColor: palette.accentPill,
                          backgroundColor: palette.pill,
                          labelStyle: TextStyle(
                            color: _sortOrder == _DetailSortOrder.newestFirst
                                ? palette.accentPillText
                                : palette.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                          side: BorderSide(color: palette.border),
                          onSelected: (_) {
                            setState(
                              () => _sortOrder = _DetailSortOrder.newestFirst,
                            );
                            setModalState(() {});
                          },
                        ),
                        ChoiceChip(
                          label: Text(SolariumStrings.tr('oldest_first')),
                          selected: _sortOrder == _DetailSortOrder.oldestFirst,
                          selectedColor: palette.accentPill,
                          backgroundColor: palette.pill,
                          labelStyle: TextStyle(
                            color: _sortOrder == _DetailSortOrder.oldestFirst
                                ? palette.accentPillText
                                : palette.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                          side: BorderSide(color: palette.border),
                          onSelected: (_) {
                            setState(
                              () => _sortOrder = _DetailSortOrder.oldestFirst,
                            );
                            setModalState(() {});
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showGridDensitySheet(SolariumPalette palette) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.menuSurface,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final cols = widget.controller.settings.gridColumns.clamp(1, 32);
            return SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: palette.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Album Grid Density',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        _DensityModePill(
                          label: 'Mosaic',
                          selected: _isMosaicMode,
                          palette: palette,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _isMosaicMode = true);
                            _saveLayoutMemory();
                          },
                        ),
                        const SizedBox(width: 10),
                        _DensityModePill(
                          label: 'Uniform',
                          selected: !_isMosaicMode,
                          palette: palette,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _isMosaicMode = false);
                            _saveLayoutMemory();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Columns: $cols (pinch anywhere for continuous zoom)',
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        _DensityStepperButton(
                          icon: Icons.remove_rounded,
                          palette: palette,
                          enabled: cols > 1,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            widget.controller.setGridColumns(cols - 1);
                          },
                        ),
                        const SizedBox(width: 8),
                        _DensityStepperButton(
                          icon: Icons.add_rounded,
                          palette: palette,
                          enabled: cols < 32,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            widget.controller.setGridColumns(cols + 1);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ExpressiveColumnsSlider(
                      value: cols,
                      min: 1,
                      max: 32,
                      palette: palette,
                      onChanged: (next) {
                        HapticFeedback.selectionClick();
                        widget.controller.setGridColumns(next);
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final palette = SolariumPalette.fromSettings(
          ctrl.settings,
          MediaQuery.platformBrightnessOf(context),
        );
        final album = _findAlbum(ctrl);
        if (album == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) Navigator.of(context).maybePop();
          });
          return const SizedBox.shrink();
        }
        final resolvedCachedPath =
            album.coverOverridePath ?? album.cachedCoverPath;
        final headerAlbum =
            (resolvedCachedPath != null ||
                album.customCoverAssetId != null ||
                album.coverAsset != null ||
                widget.cachedCoverPath == null)
            ? album
            : album.copyWith(cachedCoverPath: widget.cachedCoverPath);
        final items = _filteredItems(album);
        // Cold-start recovery: if the album opened while pathEntity was null
        // (from persisted snapshot), wake MediaStore loading automatically the
        // instant pathEntity arrives — no manual scrolling required!
        if (album.pathEntity != null &&
            !album.hasLoadedAllItems &&
            album.items.isEmpty &&
            !ctrl.isAlbumLoading(album.id) &&
            !_didTriggerLoadWithPath) {
          _didTriggerLoadWithPath = true;
          Future.microtask(() async {
            if (!mounted) return;
            try {
              await ctrl.ensureAlbumItemsLoaded(
                widget.albumId,
                loadAllPages: true,
              );
            } finally {
              if (mounted && !_hasAttemptedInitialLoad) {
                setState(() => _hasAttemptedInitialLoad = true);
              }
            }
          });
        }
        if (!_didRestoreSavedScroll && items.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _tryRestoreSavedScroll(album, items);
          });
        }
        final gridCols = ctrl.settings.gridColumns.clamp(1, 32);
        _latestVisibleItems = items;
        _latestGridCols = gridCols;
        final mosaicActive = _isMosaicMode;
        final bottomInset = MediaQuery.paddingOf(context).bottom;

        return RepaintBoundary(
          child: WillPopScope(
            onWillPop: () async {
              if (_selectionMode) {
                _exitSelectionMode();
                return false;
              }
              return true;
            },
            child: Scaffold(
              backgroundColor: palette.background,
              body: SafeArea(
                top: true,
                bottom: false,
                left: false,
                right: false,
                child: Stack(
                  children: [
                    Listener(
                      onPointerDown: _onPointerDown,
                      onPointerMove: _onPointerMove,
                      onPointerUp: _onPointerUp,
                      onPointerCancel: _onPointerUp,
                      child: GestureDetector(
                        onLongPressStart: (d) => _handleLongPressStart(
                          ctrl,
                          palette,
                          album,
                          items,
                          gridCols,
                          d.globalPosition,
                        ),
                        onLongPressMoveUpdate: (d) => _handleLongPressMove(
                          items,
                          gridCols,
                          d.globalPosition,
                        ),
                        onLongPressEnd: (_) => _handleLongPressEnd(),
                        onLongPressCancel: _handleLongPressEnd,
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (notification) {
                            if (notification is ScrollEndNotification &&
                                notification.metrics.axis == Axis.vertical &&
                                _didRestoreSavedScroll &&
                                widget
                                    .controller
                                    .settings
                                    .rememberScrollPosition &&
                                _scrollController.hasClients) {
                              final memory = widget.controller
                                  .getAlbumViewMemory(widget.albumId);
                              final anchor = _visibleAnchorItem(items);
                              // User scrolled manually: prefer current top-visible
                              // anchor ID so returning after restart lands here.
                              _lastViewedMediaId = null;
                              _lastViewedIndex = null;
                              widget.controller.saveAlbumViewMemory(
                                widget.albumId,
                                memory.copyWith(
                                  scrollOffset: _scrollController.offset,
                                  viewerIndex: anchor?.$2 ?? memory.viewerIndex,
                                  viewerUri: anchor?.$1 ?? memory.viewerUri,
                                ),
                              );
                            }
                            if (_didRestoreSavedScroll &&
                                (notification is ScrollUpdateNotification ||
                                    notification is ScrollEndNotification) &&
                                notification.metrics.extentAfter < 1200) {
                              widget.controller.ensureAlbumItemsLoaded(
                                widget.albumId,
                                loadMore: true,
                              );
                            }
                            return false;
                          },
                          child: CustomScrollView(
                            key: _scrollViewKey,
                            cacheExtent: 450,
                            controller: _scrollController,
                            physics:
                                (_isPinching ||
                                    _isDragSelecting ||
                                    (_selectionMode &&
                                        ctrl.settings.omnidirectionalSelection))
                                ? const NeverScrollableScrollPhysics()
                                : const BouncingScrollPhysics(
                                    parent: AlwaysScrollableScrollPhysics(),
                                  ),
                            slivers: [
                              SliverToBoxAdapter(
                                child: _buildHeader(
                                  ctrl: ctrl,
                                  palette: palette,
                                  album: headerAlbum,
                                  items: items,
                                  gridCols: gridCols,
                                ),
                              ),
                              if (items.isEmpty &&
                                  (ctrl.isAlbumLoading(album.id) ||
                                      (!_hasAttemptedInitialLoad &&
                                          !album.hasLoadedAllItems &&
                                          album.displayItemCount > 0)))
                                SliverFillRemaining(
                                  hasScrollBody: false,
                                  child: Center(
                                    child: SolariumExpressiveLoader(
                                      color: palette.accentSoftText,
                                      size: 46,
                                    ),
                                  ),
                                )
                              else if (items.isEmpty)
                                SliverFillRemaining(
                                  hasScrollBody: false,
                                  child: Center(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 24,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          Text(
                                            SolariumStrings.tx(
                                              'No media items match this filter',
                                            ),
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: palette.textSecondary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          if (_mediaFilter !=
                                                  _DetailMediaFilter.all ||
                                              _orientation !=
                                                  _DetailOrientation.any ||
                                              _sizeFilter !=
                                                  _DetailSizeFilter.any ||
                                              _searchQuery.isNotEmpty) ...[
                                            const SizedBox(height: 12),
                                            FilledButton.tonal(
                                              onPressed: () {
                                                setState(() {
                                                  _mediaFilter =
                                                      _DetailMediaFilter.all;
                                                  _orientation =
                                                      _DetailOrientation.any;
                                                  _sizeFilter =
                                                      _DetailSizeFilter.any;
                                                  _searchQuery = '';
                                                  _searchController.clear();
                                                });
                                              },
                                              child: Text(
                                                SolariumStrings.tx(
                                                  'Clear filters',
                                                ),
                                                textAlign: TextAlign.center,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                )
                              else if (_groupBy == _DetailGroupBy.none)
                                _buildMediaSliverGrid(
                                  sliverKey: _sliverGridKey,
                                  ctrl: ctrl,
                                  palette: palette,
                                  album: album,
                                  allItems: items,
                                  sectionItems: items,
                                  startIndex: 0,
                                  gridCols: gridCols,
                                  mosaicActive: mosaicActive,
                                )
                              else
                                ...() {
                                  final sections = _buildGroupSections(items);
                                  while (_groupGridKeys.length <
                                      sections.length) {
                                    _groupGridKeys.add(GlobalKey());
                                  }
                                  final slivers = <Widget>[];
                                  for (var i = 0; i < sections.length; i++) {
                                    final section = sections[i];
                                    slivers.add(
                                      SliverToBoxAdapter(
                                        child: Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            16,
                                            14,
                                            16,
                                            8,
                                          ),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  section.title,
                                                  style: TextStyle(
                                                    color: palette.textPrimary,
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                              Text(
                                                '${section.items.length}',
                                                style: TextStyle(
                                                  color: palette.textSecondary,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                    slivers.add(
                                      _buildMediaSliverGrid(
                                        sliverKey: _groupGridKeys[i],
                                        ctrl: ctrl,
                                        palette: palette,
                                        album: album,
                                        allItems: items,
                                        sectionItems: section.items,
                                        startIndex: section.startIndex,
                                        gridCols: gridCols,
                                        mosaicActive: mosaicActive,
                                      ),
                                    );
                                  }
                                  return slivers;
                                }(),
                              SliverToBoxAdapter(
                                child: SizedBox(
                                  height:
                                      bottomInset + (_selectionMode ? 150 : 78),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // Floating top bar (stays accessible while scrolling, matching Screenshot 5 & 3)
                    Positioned(
                      top: 8,
                      left: 14,
                      right: 14,
                      child: Row(
                        children: [
                          if (_selectionMode)
                            _CircleIconButton(
                              icon: Icons.close_rounded,
                              backgroundColor: palette.elevated.withValues(
                                alpha: 0.92,
                              ),
                              iconColor: palette.textSecondary,
                              onTap: _exitSelectionMode,
                            ),
                          const Spacer(),
                          ValueListenableBuilder<bool>(
                            valueListenable: _showScrollToTopNotifier,
                            builder: (context, visible, child) => AnimatedScale(
                              scale: visible ? 1 : 0.7,
                              duration: const Duration(milliseconds: 180),
                              child: AnimatedOpacity(
                                opacity: visible ? 1 : 0,
                                duration: const Duration(milliseconds: 180),
                                child: IgnorePointer(
                                  ignoring: !visible,
                                  child: _CircleIconButton(
                                    icon: Icons.arrow_upward_rounded,
                                    backgroundColor: palette.elevated,
                                    iconColor: palette.textSecondary,
                                    onTap: () {
                                      HapticFeedback.lightImpact();
                                      _scrollController.animateTo(
                                        0,
                                        duration: const Duration(
                                          milliseconds: 360,
                                        ),
                                        curve: Curves.easeOutCubic,
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _CircleIconButton(
                            icon: _isSearching
                                ? Icons.close_rounded
                                : Icons.search_rounded,
                            backgroundColor: _isSearching
                                ? palette.accentPill
                                : palette.elevated,
                            iconColor: _isSearching
                                ? palette.accentPillText
                                : palette.textSecondary,
                            onTap: () {
                              setState(() {
                                _isSearching = !_isSearching;
                                if (!_isSearching) {
                                  _searchQuery = '';
                                  _searchController.clear();
                                  _searchFocusNode.unfocus();
                                }
                              });
                              if (_isSearching) {
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  if (mounted) _searchFocusNode.requestFocus();
                                });
                              }
                            },
                          ),
                          const SizedBox(width: 8),
                          _CircleIconButton(
                            icon: Icons.more_vert_rounded,
                            backgroundColor: palette.elevated,
                            iconColor: palette.textSecondary,
                            onTap: () => _openFolderMenu(ctrl, palette, album),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      top: 72,
                      left: 16,
                      right: 16,
                      child: IgnorePointer(
                        ignoring: !_isSearching,
                        child: AnimatedOpacity(
                          opacity: _isSearching ? 1 : 0,
                          duration: const Duration(milliseconds: 160),
                          child: Container(
                            height: 44,
                            decoration: BoxDecoration(
                              color: palette.pill,
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: TextField(
                              controller: _searchController,
                              focusNode: _searchFocusNode,
                              textAlign: TextAlign.start,
                              textAlignVertical: TextAlignVertical.center,
                              onChanged: (value) =>
                                  setState(() => _searchQuery = value),
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                              decoration: InputDecoration(
                                hintText: 'Search in ${album.title}...',
                                hintStyle: TextStyle(
                                  color: palette.textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                                prefixIcon: Icon(
                                  Icons.search_rounded,
                                  color: palette.textSecondary,
                                  size: 20,
                                ),
                                prefixIconConstraints: const BoxConstraints(
                                  minWidth: 44,
                                  minHeight: 44,
                                ),
                                suffixIcon: _searchQuery.isNotEmpty
                                    ? IconButton(
                                        padding: EdgeInsets.zero,
                                        icon: Icon(
                                          Icons.close_rounded,
                                          color: palette.textSecondary,
                                          size: 18,
                                        ),
                                        onPressed: () {
                                          _searchController.clear();
                                          setState(() => _searchQuery = '');
                                        },
                                      )
                                    : null,
                                suffixIconConstraints: const BoxConstraints(
                                  minWidth: 44,
                                  minHeight: 44,
                                ),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                disabledBorder: InputBorder.none,
                                isDense: true,
                                contentPadding: const EdgeInsets.only(
                                  right: 16,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Right-aligned date pill + thumb-only draggable scrollbar handle.
                    // Empty track/rail/gutter taps are ignored completely.
                    if (!_selectionMode)
                      ListenableBuilder(
                        listenable: _scrollNotifier,
                        builder: (context, _) => Positioned(
                          key: const ValueKey('album-scroll-grabber'),
                          right: 2,
                          top:
                              _grabberTop(context) +
                              (_scrollFraction * _grabberTravel(context)),
                          child: ValueListenableBuilder<bool>(
                            valueListenable: _scrubberVisible,
                            builder: (context, visible, _) => AnimatedOpacity(
                              opacity: visible ? 1 : 0,
                              duration: Duration(
                                milliseconds: visible ? 120 : 350,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Transform.translate(
                                    offset: const Offset(4, 0),
                                    child: ExcludeSemantics(
                                    child: SelectionContainer.disabled(
                                      child: Builder(
                                        builder: (context) {
                                          final badge = _currentDateBadge(
                                            album,
                                            items,
                                          );
                                          _noteMonthBadge(badge);
                                          return ValueListenableBuilder<bool>(
                                            valueListenable: _monthPillVisible,
                                            builder: (context, show, _) =>
                                                IgnorePointer(
                                                  ignoring: !(visible && show),
                                                  child: AbsorbPointer(
                                                    absorbing: visible && show,
                                                    child: AnimatedOpacity(
                                                      opacity: show ? 1 : 0,
                                                      duration: const Duration(
                                                        milliseconds: 180,
                                                      ),
                                                      child: Container(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 12,
                                                              vertical: 5,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          color: palette
                                                              .accentPill,
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                16,
                                                              ),
                                                        ),
                                                        child: Text(
                                                          badge,
                                                          style: TextStyle(
                                                            color: palette
                                                                .accentPillText,
                                                            fontSize: 11.5,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                  ),
                                  const SizedBox(width: 2),
                                  IgnorePointer(
                                    ignoring: !visible,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      // Restrict fast-scroll drag capture strictly
                                      // to the narrow thumb bounds itself.
                                      onVerticalDragDown: (_) {
                                        _scrubberHeld = true;
                                        _pingScrubber();
                                      },
                                      onVerticalDragStart: (_) {
                                        _scrubberHeld = true;
                                        _pingScrubber();
                                      },
                                      onVerticalDragUpdate: (details) {
                                        _pingScrubber();
                                        _seekFastScroll(details.globalPosition);
                                      },
                                      onVerticalDragEnd: (_) {
                                        _scrubberHeld = false;
                                        _pingScrubber();
                                      },
                                      onVerticalDragCancel: () {
                                        _scrubberHeld = false;
                                        _pingScrubber();
                                      },
                                      child: SizedBox(
                                        width: 14,
                                        height: _scrollGrabberHeight,
                                        child: Align(
                                          alignment: Alignment.centerRight,
                                          child: Container(
                                            width: 11,
                                            height: _scrollGrabberHeight,
                                            decoration: BoxDecoration(
                                              color: palette.sliderActive,
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (!_selectionMode &&
                        ctrl.activeVideoItem != null &&
                        ctrl.activeVideoController != null)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: bottomInset + 12,
                        child: ActiveVideoMiniBar(
                          controller: ctrl,
                          palette: palette,
                          // Fit between the back and menu buttons.
                          horizontalInset: 66,
                          onOpen: () {
                            final activeItem = ctrl.activeVideoItem;
                            if (activeItem == null) return;
                            Navigator.of(context).push(
                              PageRouteBuilder<void>(
                                opaque: false,
                                barrierColor: Colors.transparent,
                                transitionDuration: const Duration(
                                  milliseconds: 160,
                                ),
                                reverseTransitionDuration: const Duration(
                                  milliseconds: 140,
                                ),
                                pageBuilder: (_, _, _) => VideoPlayerScreen(
                                  controller: ctrl,
                                  albumTitle: ctrl.activeVideoAlbumTitle,
                                  item: activeItem,
                                  playlist: ctrl.activeVideoItems,
                                  initialIndex: ctrl.activeVideoIndex,
                                ),
                                transitionsBuilder: (_, animation, _, child) =>
                                    FadeTransition(
                                      opacity: CurvedAnimation(
                                        parent: animation,
                                        curve: Curves.easeOut,
                                      ),
                                      child: child,
                                    ),
                              ),
                            );
                          },
                        ),
                      ),
                    if (_selectionMode)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: bottomInset + 12,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FloatingSelectionCountPill(
                              palette: palette,
                              selectedCount: _selectedIds.length,
                              allSelected:
                                  items.isNotEmpty &&
                                  _selectedIds.length == items.length,
                              onClose: _exitSelectionMode,
                              onToggleSelectAll: () => _toggleSelectAll(items),
                            ),
                            const SizedBox(height: 8),
                            AlbumSelectionActionBar(
                              palette: palette,
                              canRename: _selectedIds.length == 1,
                              onCompare: () {
                                if (_selectedIds.length != 2) return null;
                                final two = items
                                    .where((m) => _selectedIds.contains(m.id))
                                    .toList();
                                if (two.length != 2 ||
                                    two.any((m) => m.isVideo)) {
                                  return null;
                                }
                                return () {
                                  final first = two[0];
                                  final second = two[1];
                                  _exitSelectionMode();
                                  Navigator.of(this.context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => ComparePhotosScreen(
                                        controller: ctrl,
                                        before: first,
                                        after: second,
                                      ),
                                    ),
                                  );
                                };
                              }(),
                              onMove: () async {
                                if (_selectedIds.isEmpty) return;
                                final target = await showTargetAlbumPickerSheet(
                                  context: this.context,
                                  controller: ctrl,
                                  palette: palette,
                                  title: 'Move ${_selectedIds.length} items to',
                                  excludeAlbumId: album.id,
                                );
                                if (target == null) return;
                                final count = _selectedIds.length;
                                await ctrl.moveItemsToAlbum(
                                  album.id,
                                  Set<String>.from(_selectedIds),
                                  target.id,
                                );
                                if (!mounted) return;
                                _exitSelectionMode();
                                showSolariumToast(
                                  this.context,
                                  'Moved $count item${count == 1 ? '' : 's'} to ${target.title}',
                                  bottom: 150,
                                );
                              },
                              onCopy: () async {
                                if (_selectedIds.isEmpty) return;
                                final target = await showTargetAlbumPickerSheet(
                                  context: this.context,
                                  controller: ctrl,
                                  palette: palette,
                                  title: 'Copy ${_selectedIds.length} items to',
                                );
                                if (target == null) return;
                                final count = _selectedIds.length;
                                await ctrl.copyItemsToAlbum(
                                  album.id,
                                  Set<String>.from(_selectedIds),
                                  target.id,
                                );
                                if (!mounted) return;
                                _exitSelectionMode();
                                showSolariumToast(
                                  this.context,
                                  'Copied $count item${count == 1 ? '' : 's'} to ${target.title}',
                                  bottom: 150,
                                );
                              },
                              onShare: () async {
                                if (_selectedIds.isEmpty) return;
                                final selected = items
                                    .where((m) => _selectedIds.contains(m.id))
                                    .toList();
                                await ctrl.shareItems(selected);
                              },
                              onDetails: () async {
                                if (_selectedIds.length != 1) return;
                                final item = items.firstWhere(
                                  (m) => _selectedIds.contains(m.id),
                                );
                                await _showSelectedMediaDetailsSheet(
                                  ctrl: ctrl,
                                  palette: palette,
                                  album: album,
                                  item: item,
                                  allItems: items,
                                );
                              },
                              onFavourite: () {
                                if (_selectedIds.length != 1) return;
                                final selected = items.firstWhere(
                                  (m) => _selectedIds.contains(m.id),
                                );
                                ctrl.changeAlbumCover(album.id, selected);
                                _exitSelectionMode();
                                showSolariumToast(
                                  context,
                                  'Album cover updated',
                                  bottom: 150,
                                );
                              },
                              onRename: () async {
                                if (_selectedIds.length != 1) return;
                                final id = _selectedIds.first;
                                final current = items.firstWhere(
                                  (m) => m.id == id,
                                );
                                final nextName = await showSolariumRenameDialog(
                                  context: this.context,
                                  palette: palette,
                                  title: 'Rename media',
                                  initialValue:
                                      GalleryController.extractMediaBaseTitle(
                                        current,
                                      ),
                                );
                                if (nextName == null) return;
                                ctrl.renameMediaItem(album.id, id, nextName);
                                if (!mounted) return;
                                _exitSelectionMode();
                                showSolariumToast(
                                  this.context,
                                  'Renamed to $nextName',
                                  bottom: 150,
                                );
                              },
                              onRenameBatch: () async {
                                if (_selectedIds.length < 2) return;
                                final selected = items
                                    .where(
                                      (item) => _selectedIds.contains(item.id),
                                    )
                                    .toList();
                                final base =
                                    await showSolariumBatchRenameDialog(
                                      context: this.context,
                                      palette: palette,
                                      selectedItems: selected,
                                    );
                                if (base == null ||
                                    base.baseName.trim().isEmpty) {
                                  return;
                                }
                                final result = await ctrl.renameMediaItemsBatch(
                                  album.id,
                                  selected.map((item) => item.id).toList(),
                                  base.baseName,
                                  startIndex: base.startIndex,
                                );
                                if (!mounted) return;
                                _exitSelectionMode();
                                showSolariumToast(
                                  context,
                                  'Renamed ${result.renamedCount} item${result.renamedCount == 1 ? '' : 's'}',
                                  bottom: 150,
                                );
                              },
                              onDelete: () async {
                                if (_selectedIds.isEmpty || _deletePromptOpen) {
                                  return;
                                }
                                _deletePromptOpen = true;
                                final count = _selectedIds.length;
                                if (!ctrl.settings.deleteInstantly) {
                                  final confirmed = await _confirmDeleteDialog(
                                    palette,
                                    'Delete $count item${count == 1 ? '' : 's'}?',
                                    'Selected items will be moved to Trash.',
                                  );
                                  if (!confirmed || !mounted) {
                                    _deletePromptOpen = false;
                                    return;
                                  }
                                }
                                final ok = await ctrl.moveItemsToTrash(
                                  album.id,
                                  Set<String>.from(_selectedIds),
                                );
                                if (!mounted) return;
                                _deletePromptOpen = false;
                                if (!ok) {
                                  showSolariumToast(
                                    this.context,
                                    'Could not delete selected items',
                                    bottom: 150,
                                  );
                                  return;
                                }
                                _exitSelectionMode();
                                showSolariumToast(
                                  this.context,
                                  'Moved $count item${count == 1 ? '' : 's'} to Trash',
                                  bottom: 150,
                                );
                              },
                            ),
                          ],
                        ),
                      )
                    else
                      Positioned(
                        left: 14,
                        right: 14,
                        bottom: bottomInset + 14,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _CircleIconButton(
                              icon: Icons.arrow_back_rounded,
                              backgroundColor: palette.elevated.withValues(
                                alpha: 0.92,
                              ),
                              iconColor: palette.textSecondary,
                              onTap: () => Navigator.of(context).pop(),
                            ),
                            _CircleIconButton(
                              iconWidget: Center(
                                child: Image.asset(
                                  'asset/album_options_icon.png',
                                  width: 22,
                                  height: 22,
                                  color: palette.textSecondary,
                                  colorBlendMode: BlendMode.srcIn,
                                  filterQuality: FilterQuality.medium,
                                ),
                              ),
                              backgroundColor: palette.elevated.withValues(
                                alpha: 0.92,
                              ),
                              iconColor: palette.textSecondary,
                              onTap: () => _showAlbumActionMenu(
                                ctrl: ctrl,
                                palette: palette,
                                album: album,
                                items: items,
                                gridCols: gridCols,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  SliverGrid _buildMediaSliverGrid({
    required GlobalKey sliverKey,
    required GalleryController ctrl,
    required SolariumPalette palette,
    required AlbumItem album,
    required List<MediaItem> allItems,
    required List<MediaItem> sectionItems,
    required int startIndex,
    required int gridCols,
    required bool mosaicActive,
  }) {
    return SliverGrid(
      key: sliverKey,
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final item = sectionItems[index];
          final globalIndex = startIndex + index;
          final isSelected = _selectedIds.contains(item.id);
          return KeyedSubtree(
            key: ValueKey(item.id),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (_suppressNextTileTap) {
                  _suppressNextTileTap = false;
                  return;
                }
                if (_selectionMode) {
                  HapticFeedback.lightImpact();
                  setState(() {
                    if (isSelected) {
                      _selectedIds.remove(item.id);
                    } else {
                      _selectedIds.add(item.id);
                    }
                  });
                  showSolariumToast(
                    context,
                    isSelected
                        ? 'Deselected ${item.title}'
                        : 'Selected ${item.title}',
                    bottom: 150,
                  );
                } else {
                  _openViewer(album, allItems, globalIndex);
                }
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MediaArtworkTile(
                    item: item,
                    showBadges: true,
                    thumbnailSize:
                        mosaicActive &&
                            _MosaicGridDelegate.isFeatureIndex(index, gridCols)
                        ? 640
                        : (gridCols >= 6 ? 240 : (gridCols >= 4 ? 360 : 540)),
                  ),
                  if (_selectionMode)
                    IgnorePointer(
                      child: SelectionTileOverlay(
                        isSelected: isSelected,
                        palette: palette,
                      ),
                    ),
                ],
              ),
            ),
          );
        },
        childCount: sectionItems.length,
        addAutomaticKeepAlives: false,
        addRepaintBoundaries: true,
      ),
      gridDelegate: mosaicActive
          ? _MosaicGridDelegate(crossAxisCount: gridCols, spacing: 1.5)
          : SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: gridCols,
              crossAxisSpacing: 1.5,
              mainAxisSpacing: 1.5,
              childAspectRatio: 1.0,
            ),
    );
  }

  Future<void> _showAlbumActionMenu({
    required GalleryController ctrl,
    required SolariumPalette palette,
    required AlbumItem album,
    required List<MediaItem> items,
    required int gridCols,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.background,
      clipBehavior: Clip.antiAlias,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetCtx) {
        final groupColor = palette.card;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.textSecondary.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  album.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 17.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 16),
                Material(
                  color: groupColor,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _AlbumActionMenuRow(
                        palette: palette,
                        icon: Icons.checklist_rounded,
                        title: 'Select items',
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          setState(() => _selectionMode = true);
                        },
                      ),
                      SizedBox(
                        height: 3,
                        width: double.infinity,
                        child: ColoredBox(color: palette.background),
                      ),
                      _AlbumActionMenuRow(
                        palette: palette,
                        icon: Icons.smart_display_outlined,
                        title: 'Slideshow',
                        onTap: () async {
                          Navigator.pop(sheetCtx);
                          final start = await showSlideshowSetupSheet(
                            context: context,
                            controller: ctrl,
                            palette: palette,
                          );
                          if (start && mounted) {
                            _openViewer(album, items, 0, startSlideshow: true);
                          }
                        },
                      ),
                      SizedBox(
                        height: 3,
                        width: double.infinity,
                        child: ColoredBox(color: palette.background),
                      ),
                      _AlbumActionMenuRow(
                        palette: palette,
                        icon: Icons.filter_list_rounded,
                        title: 'Sort & categorise',
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          _showSortFilterSheet(palette);
                        },
                      ),
                      SizedBox(
                        height: 3,
                        width: double.infinity,
                        child: ColoredBox(color: palette.background),
                      ),
                      _AlbumActionMenuRow(
                        palette: palette,
                        icon: Icons.grid_view_rounded,
                        title:
                            'Grid density (${gridCols}x • ${_isMosaicMode ? 'Mosaic' : 'Uniform'})',
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          _showGridDensitySheet(palette);
                        },
                      ),
                      SizedBox(
                        height: 3,
                        width: double.infinity,
                        child: ColoredBox(color: palette.background),
                      ),
                      _AlbumActionMenuRow(
                        palette: palette,
                        icon: Icons.search_rounded,
                        title: 'Search in album',
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          setState(() => _isSearching = true);
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) _searchFocusNode.requestFocus();
                          });
                        },
                      ),
                      SizedBox(
                        height: 3,
                        width: double.infinity,
                        child: ColoredBox(color: palette.background),
                      ),
                      _AlbumActionMenuRow(
                        palette: palette,
                        icon: Icons.tune_rounded,
                        title: 'Album options',
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          _openFolderMenu(ctrl, palette, album);
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader({
    required GalleryController ctrl,
    required SolariumPalette palette,
    required AlbumItem album,
    required List<MediaItem> items,
    required int gridCols,
  }) {
    return Column(
      children: [
        const SizedBox(height: 66),
        const SizedBox(height: 6),
        // Centered rounded squircle preview card with count badge
        SizedBox(
          width: 112,
          height: 112,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 108,
                height: 108,
                decoration: BoxDecoration(
                  color: palette.elevated,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(29),
                  child: Opacity(
                    opacity:
                        album.coverAsset != null ||
                            album.coverOverridePath != null ||
                            album.cachedCoverPath != null
                        ? 1.0
                        : 0.14,
                    child: AlbumCoverArtwork(album: album),
                  ),
                ),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: palette.accentPill,
                    shape: BoxShape.circle,
                    border: Border.all(color: palette.background, width: 2),
                  ),
                  child: Text(
                    album.shortBadgeCount,
                    style: TextStyle(
                      color: palette.accentPillText,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            album.title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              fontFamily: SolariumTheme.fontFamilyFor(
                ctrl.settings.displayFont ?? ctrl.settings.appFont,
              ),
              letterSpacing: SolariumTheme.letterSpacingAdjustment(
                ctrl.settings.displayFont ?? ctrl.settings.appFont,
              ),
            ),
          ),
        ),
        if (album.detailSubtitle.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            decoration: BoxDecoration(
              color: palette.pill,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              album.detailSubtitle,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _DetailActionPill(
                  palette: palette,
                  icon: Icons.smart_display_outlined,
                  label: 'Slideshow',
                  onTap: () async {
                    final start = await showSlideshowSetupSheet(
                      context: context,
                      controller: ctrl,
                      palette: palette,
                    );
                    if (start && mounted) {
                      _openViewer(album, items, 0, startSlideshow: true);
                    }
                  },
                ),
                const SizedBox(width: 8),
                _DetailActionPill(
                  palette: palette,
                  icon: Icons.filter_list_rounded,
                  label: 'Sort & filter',
                  onTap: () => _showSortFilterSheet(palette),
                ),
                const SizedBox(width: 8),
                _DetailActionPill(
                  palette: palette,
                  icon: Icons.grid_view_rounded,
                  label:
                      '${gridCols}x • ${_isMosaicMode ? 'Mosaic' : 'Uniform'}',
                  isActive: _isMosaicMode,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    _showGridDensitySheet(palette);
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
      ],
    );
  }
}

class _MosaicGridDelegate extends SliverGridDelegate {
  const _MosaicGridDelegate({required this.crossAxisCount, this.spacing = 1.5});

  final int crossAxisCount;
  final double spacing;

  static bool isFeatureIndex(int index, int crossAxisCount) {
    final safeColumns = crossAxisCount.clamp(1, 32);
    if (safeColumns == 1) return false;
    final unitCols = safeColumns * 2;
    final featureCols = safeColumns == 2 ? 2 : 4;
    final companionCols = unitCols - featureCols;
    final companionCount = companionCols * 2;
    final bandACount = 1 + companionCount;
    final cellsPerCycle = bandACount + unitCols;
    final cycle = index ~/ cellsPerCycle;
    final pos = index % cellsPerCycle;
    return cycle.isEven ? pos == 0 : pos == companionCount;
  }

  _MosaicGridLayout buildMosaicLayout(SliverConstraints constraints) {
    final safeColumns = crossAxisCount.clamp(1, 32);
    if (safeColumns == 1) {
      final unit = constraints.crossAxisExtent;
      return _MosaicGridLayout(
        crossAxisCount: 1,
        unitCols: 1,
        featureCols: 1,
        companionCols: 0,
        cellsPerCycle: 1,
        spacing: spacing,
        unitExtent: unit,
        cycleExtent: unit + spacing,
      );
    }
    final unitCols = safeColumns * 2;
    final unit =
        (constraints.crossAxisExtent - spacing * (unitCols - 1)) / unitCols;
    final featureCols = safeColumns == 2 ? 2 : 4;
    final companionCols = unitCols - featureCols;
    final cellsPerCycle = 1 + companionCols * 2 + unitCols;
    final cycleExtent = 3 * (unit + spacing);
    return _MosaicGridLayout(
      crossAxisCount: safeColumns,
      unitCols: unitCols,
      featureCols: featureCols,
      companionCols: companionCols,
      cellsPerCycle: cellsPerCycle,
      spacing: spacing,
      unitExtent: unit,
      cycleExtent: cycleExtent,
    );
  }

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) =>
      buildMosaicLayout(constraints);

  @override
  bool shouldRelayout(covariant _MosaicGridDelegate oldDelegate) =>
      oldDelegate.crossAxisCount != crossAxisCount ||
      oldDelegate.spacing != spacing;
}

class _MosaicGridLayout extends SliverGridLayout {
  const _MosaicGridLayout({
    required this.crossAxisCount,
    required this.unitCols,
    required this.featureCols,
    required this.companionCols,
    required this.cellsPerCycle,
    required this.spacing,
    required this.unitExtent,
    required this.cycleExtent,
  });

  final int crossAxisCount;
  final int unitCols;
  final int featureCols;
  final int companionCols;
  final int cellsPerCycle;
  final double spacing;
  final double unitExtent;
  final double cycleExtent;

  int get _companionCount => companionCols * 2;
  int get _bandACount => 1 + _companionCount;

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    if (crossAxisCount == 1) {
      return SliverGridGeometry(
        scrollOffset: index * (unitExtent + spacing),
        crossAxisOffset: 0,
        mainAxisExtent: unitExtent,
        crossAxisExtent: unitExtent,
      );
    }
    final cycle = index ~/ cellsPerCycle;
    final pos = index % cellsPerCycle;
    final cycleTop = cycle * cycleExtent;
    final step = unitExtent + spacing;

    if (pos < _bandACount) {
      final isFeatureLeft = cycle.isEven;
      final featureWidth =
          featureCols * unitExtent + (featureCols - 1) * spacing;
      final featureHeight = unitExtent * 2 + spacing;

      if (isFeatureLeft) {
        if (pos == 0) {
          return SliverGridGeometry(
            scrollOffset: cycleTop,
            crossAxisOffset: 0,
            mainAxisExtent: featureHeight,
            crossAxisExtent: featureWidth,
          );
        }
        final slot = pos - 1;
        final row = slot ~/ companionCols;
        final col = slot % companionCols;
        return SliverGridGeometry(
          scrollOffset: cycleTop + row * step,
          crossAxisOffset: (featureCols + col) * step,
          mainAxisExtent: unitExtent,
          crossAxisExtent: unitExtent,
        );
      } else {
        if (pos < _companionCount) {
          final slot = pos;
          final row = slot ~/ companionCols;
          final col = slot % companionCols;
          return SliverGridGeometry(
            scrollOffset: cycleTop + row * step,
            crossAxisOffset: col * step,
            mainAxisExtent: unitExtent,
            crossAxisExtent: unitExtent,
          );
        }
        return SliverGridGeometry(
          scrollOffset: cycleTop,
          crossAxisOffset: companionCols * step,
          mainAxisExtent: featureHeight,
          crossAxisExtent: featureWidth,
        );
      }
    }

    final col = pos - _bandACount;
    return SliverGridGeometry(
      scrollOffset: cycleTop + 2 * step,
      crossAxisOffset: col * step,
      mainAxisExtent: unitExtent,
      crossAxisExtent: unitExtent,
    );
  }

  int? hitTestIndex({
    required double localX,
    required double contentY,
    required int itemCount,
    bool clampOutside = false,
  }) {
    if (itemCount <= 0) return null;
    final maxScroll = computeMaxScrollOffset(itemCount);
    if (!clampOutside && (contentY < 0 || contentY > maxScroll)) {
      return null;
    }
    final y = contentY.clamp(0.0, maxScroll);
    if (crossAxisCount == 1) {
      final idx = (y / (unitExtent + spacing)).floor();
      if (!clampOutside && idx >= itemCount) return null;
      return idx.clamp(0, itemCount - 1);
    }

    final step = unitExtent + spacing;
    final cycle = (y / cycleExtent).floor().clamp(
      0,
      (itemCount - 1) ~/ cellsPerCycle,
    );
    final cycleY = y - cycle * cycleExtent;
    final unitRow = (cycleY / step).floor().clamp(0, 2);
    final unitCol = (localX / step).floor().clamp(0, unitCols - 1);

    int pos;
    if (unitRow == 2) {
      pos = _bandACount + unitCol;
    } else if (cycle.isEven) {
      if (unitCol < featureCols) {
        pos = 0;
      } else {
        pos = 1 + unitRow * companionCols + (unitCol - featureCols);
      }
    } else {
      if (unitCol < companionCols) {
        pos = unitRow * companionCols + unitCol;
      } else {
        pos = _companionCount;
      }
    }

    final idx = cycle * cellsPerCycle + pos;
    if (!clampOutside && idx >= itemCount) return null;
    return idx.clamp(0, itemCount - 1);
  }

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) {
    if (crossAxisCount == 1) {
      return math.max(0, (scrollOffset / (unitExtent + spacing)).floor());
    }
    return math.max(0, (scrollOffset / cycleExtent).floor()) * cellsPerCycle;
  }

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) {
    if (crossAxisCount == 1) {
      return math.max(0, (scrollOffset / (unitExtent + spacing)).ceil());
    }
    return (math.max(0, (scrollOffset / cycleExtent).floor()) + 1) *
            cellsPerCycle -
        1;
  }

  @override
  double computeMaxScrollOffset(int childCount) {
    if (childCount <= 0) return 0;
    if (crossAxisCount == 1) {
      return childCount * unitExtent + (childCount - 1) * spacing;
    }
    final lastCycleStart = ((childCount - 1) ~/ cellsPerCycle) * cellsPerCycle;
    var maxBottom = 0.0;
    for (var i = lastCycleStart; i < childCount; i++) {
      final geometry = getGeometryForChildIndex(i);
      maxBottom = math.max(
        maxBottom,
        geometry.scrollOffset + geometry.mainAxisExtent,
      );
    }
    return maxBottom;
  }
}

class _DensityModePill extends StatelessWidget {
  const _DensityModePill({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final SolariumPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? palette.accentPill : palette.pill,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? palette.accentPill : palette.border,
          width: 1,
        ),
      ),
      child: MicroPress(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Text(
            SolariumStrings.tx(label),
            style: TextStyle(
              color: selected ? palette.accentPillText : palette.textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _DensityStepperButton extends StatelessWidget {
  const _DensityStepperButton({
    required this.icon,
    required this.palette,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final SolariumPalette palette;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Material(
        color: palette.pill,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: MicroPress(
          onTap: enabled ? onTap : () {},
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(icon, color: palette.textPrimary, size: 19),
          ),
        ),
      ),
    );
  }
}

class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({
    this.icon,
    this.iconWidget,
    required this.backgroundColor,
    required this.iconColor,
    required this.onTap,
  }) : assert(icon != null || iconWidget != null);

  final IconData? icon;
  final Widget? iconWidget;
  final Color backgroundColor;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: MicroPress(
        onTap: onTap,
        child: SizedBox(
          width: 54,
          height: 54,
          child: iconWidget ?? Icon(icon, color: iconColor, size: 22),
        ),
      ),
    );
  }
}

class _AlbumActionMenuRow extends StatelessWidget {
  const _AlbumActionMenuRow({
    required this.palette,
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final SolariumPalette palette;
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      clipBehavior: Clip.hardEdge,
      child: InkWell(
        onTap: onTap,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: palette.accentPill,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 18, color: palette.accentPillText),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 19,
                color: palette.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailActionPill extends StatelessWidget {
  const _DetailActionPill({
    required this.palette,
    required this.icon,
    required this.label,
    required this.onTap,
    this.isActive = false,
  });

  final SolariumPalette palette;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isActive ? palette.accentPill : palette.pill,
      borderRadius: BorderRadius.circular(22),
      child: MicroPress(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: isActive ? palette.accentPillText : palette.textPrimary,
              ),
              const SizedBox(width: 6),
              Text(
                SolariumStrings.tx(label),
                style: TextStyle(
                  color: isActive ? palette.accentPillText : palette.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
