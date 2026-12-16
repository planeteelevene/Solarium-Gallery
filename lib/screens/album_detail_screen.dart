import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import '../widgets/media_carousel_strip.dart';
import '../widgets/micro_interactions.dart';
import '../widgets/more_options_sheet.dart';
import '../widgets/sample_artwork.dart';
import '../widgets/selection_bars.dart';
import '../widgets/slideshow_setup_sheet.dart';
import 'media_viewer_screen.dart';
import 'settings_screen.dart';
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

class AlbumDetailScreen extends StatefulWidget {
  const AlbumDetailScreen({
    super.key,
    required this.controller,
    required this.albumId,
    this.cachedCoverPath,
  });

  final GalleryController controller;
  final String albumId;
  final String? cachedCoverPath;

  @override
  State<AlbumDetailScreen> createState() => _AlbumDetailScreenState();
}

class _AlbumDetailScreenState extends State<AlbumDetailScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ValueNotifier<bool> _showScrollToTopNotifier = ValueNotifier(false);
  final GlobalKey _scrollViewKey = GlobalKey();
  final GlobalKey _sliverGridKey = GlobalKey();

  bool _isSearching = false;
  String _searchQuery = '';
  bool _isMosaicMode = true;
  _DetailMediaFilter _mediaFilter = _DetailMediaFilter.all;
  _DetailOrientation _orientation = _DetailOrientation.any;
  _DetailSizeFilter _sizeFilter = _DetailSizeFilter.any;
  _DetailSortBy _sortBy = _DetailSortBy.dateTaken;
  _DetailSortOrder _sortOrder = _DetailSortOrder.newestFirst;

  double _scrollFraction = 0.0;
  String? _activeDatePill;
  int _pinchBaseColumns = 9;
  final Map<int, Offset> _activePointers = <int, Offset>{};
  double? _pinchStartDistance;
  Offset? _pinchLastFocalPoint;

  // Grid multi-selection + drag-to-select state
  final Set<String> _selectedIds = <String>{};
  bool _selectionMode = false;
  bool _deletePromptOpen = false;
  bool _isDragSelecting = false;
  bool _dragSelectValue = true;
  int? _dragAnchorIndex;
  int? _lastHoveredIndex;
  Set<String> _preDragSelected = <String>{};
  Timer? _autoScrollTimer;
  Offset? _lastDragGlobalPos;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final memory = widget.controller.getAlbumViewMemory(widget.albumId);
      if (mounted) {
        setState(() => _isMosaicMode = memory.isMosaicMode);
      }
      if (widget.controller.settings.rememberScrollPosition &&
          memory.scrollOffset > 0 &&
          _scrollController.hasClients) {
        _scrollController.jumpTo(memory.scrollOffset);
      }
      widget.controller.ensureAlbumItemsLoaded(
        widget.albumId,
        loadAllPages: false,
      );
    });
  }

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _showScrollToTopNotifier.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final showScrollToTop = _scrollController.offset > 280;
    if (_showScrollToTopNotifier.value != showScrollToTop) {
      _showScrollToTopNotifier.value = showScrollToTop;
    }
    final maxExtent = pos.maxScrollExtent;
    if (maxExtent <= 0) return;
    final fraction = (_scrollController.offset / maxExtent).clamp(0.0, 1.0);
    if ((fraction - _scrollFraction).abs() > 0.02) {
      setState(() {
        _scrollFraction = fraction;
      });
    }
    if (widget.controller.settings.rememberScrollPosition) {
      final memory = widget.controller.getAlbumViewMemory(widget.albumId);
      widget.controller.saveAlbumViewMemory(
        widget.albumId,
        memory.copyWith(scrollOffset: _scrollController.offset),
      );
    }
  }

  void _seekFastScroll(Offset globalPosition) {
    final box = _scrollViewKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !_scrollController.hasClients) return;
    final localY = box.globalToLocal(globalPosition).dy;
    final fraction = (localY / box.size.height).clamp(0.0, 1.0);
    final target = _scrollController.position.maxScrollExtent * fraction;
    _scrollController.jumpTo(target);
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
    if (_activePointers.length == 2) {
      final points = _activePointers.values.toList();
      _pinchStartDistance = (points[0] - points[1]).distance;
      _pinchLastFocalPoint = Offset(
        (points[0].dx + points[1].dx) / 2,
        (points[0].dy + points[1].dy) / 2,
      );
      _pinchBaseColumns = math.max(1, widget.controller.settings.gridColumns);
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_activePointers.containsKey(event.pointer)) return;
    _activePointers[event.pointer] = event.position;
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
    final next = math.max(1, (_pinchBaseColumns / scale).round());
    final current = math.max(1, widget.controller.settings.gridColumns);
    if (next != current) {
      HapticFeedback.selectionClick();
      widget.controller.setGridColumns(next);
    }
  }

  void _onPointerUp(PointerEvent event) {
    _activePointers.remove(event.pointer);
    if (_activePointers.length < 2) {
      if (_pinchStartDistance != null) HapticFeedback.selectionClick();
      _pinchStartDistance = null;
      _pinchLastFocalPoint = null;
    }
  }

  AlbumItem? _findAlbum(GalleryController ctrl) {
    return ctrl.allAlbums.where((a) => a.id == widget.albumId).firstOrNull;
  }

  List<MediaItem> _filteredItems(AlbumItem album) {
    Iterable<MediaItem> items = widget.controller.settings.showHiddenItems
        ? album.items
        : album.items.where((item) => !item.isHidden);
    switch (_mediaFilter) {
      case _DetailMediaFilter.all:
        break;
      case _DetailMediaFilter.photos:
        items = items.where((m) => !m.isVideo);
        break;
      case _DetailMediaFilter.videos:
        items = items.where((m) => m.isVideo);
        break;
      case _DetailMediaFilter.gifs:
        items = items.where((m) => m.isGif);
        break;
      case _DetailMediaFilter.raw:
        items = items.where((m) => m.title.toLowerCase().endsWith('.raw'));
        break;
      case _DetailMediaFilter.screenshots:
        items = items.where(
          (m) => m.title.toLowerCase().contains('screenshot'),
        );
        break;
      case _DetailMediaFilter.favorites:
        items = items.where((m) => m.isFavorite);
        break;
    }

    if (_orientation != _DetailOrientation.any) {
      items = items.where(
        (m) => switch (_orientation) {
          _DetailOrientation.portrait => m.aspectRatio < 0.95,
          _DetailOrientation.landscape => m.aspectRatio > 1.05,
          _DetailOrientation.square =>
            m.aspectRatio >= 0.95 && m.aspectRatio <= 1.05,
          _DetailOrientation.any => true,
        },
      );
    }
    if (_sizeFilter != _DetailSizeFilter.any) {
      items = items.where((m) {
        final match = RegExp(
          r'([0-9]+(?:\.[0-9]+)?)\s*MB',
          caseSensitive: false,
        ).firstMatch(m.sizeLabel);
        final mb = double.tryParse(match?.group(1) ?? '') ?? 0;
        return switch (_sizeFilter) {
          _DetailSizeFilter.under2 => mb < 2,
          _DetailSizeFilter.twoTo10 => mb >= 2 && mb <= 10,
          _DetailSizeFilter.over10 => mb > 10,
          _DetailSizeFilter.any => true,
        };
      });
    }

    if (_searchQuery.trim().isNotEmpty) {
      final q = _searchQuery.trim().toLowerCase();
      items = items.where(
        (m) =>
            m.title.toLowerCase().contains(q) ||
            m.dateLabel.toLowerCase().contains(q),
      );
    }

    final list = items.toList();
    if (_sortBy == _DetailSortBy.random) list.shuffle();
    if (_sortOrder == _DetailSortOrder.oldestFirst) {
      return list.reversed.toList();
    }
    return list;
  }

  String _currentDateBadge(AlbumItem album, List<MediaItem> items) {
    if (items.isEmpty) return album.latestDate;
    final idx = (_scrollFraction * (items.length - 1)).round().clamp(
      0,
      items.length - 1,
    );
    return _activeDatePill ?? items[idx].monthYear;
  }

  void _openViewer(
    AlbumItem album,
    List<MediaItem> items,
    int initialIndex, {
    bool startSlideshow = false,
  }) {
    if (items.isEmpty) return;
    final safeRequestedIndex = initialIndex.clamp(0, items.length - 1);
    final tappedMediaId = items[safeRequestedIndex].id;
    final resolvedIndex = items.indexWhere((item) => item.id == tappedMediaId);
    if (resolvedIndex < 0) return;
    HapticFeedback.selectionClick();
    if (items[resolvedIndex].isVideo) {
      Navigator.of(context).push(
        PageRouteBuilder<void>(
          opaque: true,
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
    Navigator.of(context).push(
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
        ),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  void _exitSelectionMode() {
    _autoScrollTimer?.cancel();
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
      _isDragSelecting = false;
      _dragAnchorIndex = null;
      _lastHoveredIndex = null;
    });
  }

  void _toggleSelectAll(List<MediaItem> items) {
    HapticFeedback.lightImpact();
    setState(() {
      _selectionMode = true;
      if (_selectedIds.length == items.length && items.isNotEmpty) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(items.map((m) => m.id));
      }
    });
  }

  void _handleLongPressStart(
    GalleryController ctrl,
    SolariumPalette palette,
    AlbumItem album,
    List<MediaItem> items,
    int gridCols,
    Offset globalPosition,
  ) {
    final idx = hitTestSliverGridIndex(
      scrollViewKey: _scrollViewKey,
      sliverGridKey: _sliverGridKey,
      scrollController: _scrollController,
      globalPosition: globalPosition,
      crossAxisCount: gridCols,
      crossAxisSpacing: 1.5,
      mainAxisSpacing: 1.5,
      childAspectRatio: _isMosaicMode ? 0.98 : 1.0,
      itemCount: items.length,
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
      // Standard range drag-selection is always available after a long press;
      // the setting only controls whether the gesture may travel freely in
      // every direction instead of following the normal grid axis.
      _isDragSelecting = true;
      _dragSelectValue = shouldSelect;
      _dragAnchorIndex = idx;
      _lastHoveredIndex = idx;
      _preDragSelected = Set<String>.from(_selectedIds);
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
    if (!_isDragSelecting || _dragAnchorIndex == null) return;
    _lastDragGlobalPos = globalPosition;
    _updateDragRange(items, gridCols, globalPosition);
    _updateDragAutoScroll(items, gridCols, globalPosition);
  }

  void _updateDragRange(
    List<MediaItem> items,
    int gridCols,
    Offset globalPosition,
  ) {
    final idx = hitTestSliverGridIndex(
      scrollViewKey: _scrollViewKey,
      sliverGridKey: _sliverGridKey,
      scrollController: _scrollController,
      globalPosition: globalPosition,
      crossAxisCount: gridCols,
      crossAxisSpacing: 1.5,
      mainAxisSpacing: 1.5,
      childAspectRatio: _isMosaicMode ? 0.98 : 1.0,
      itemCount: items.length,
      clampOutside: true,
    );
    if (idx == null || idx == _lastHoveredIndex) return;
    _lastHoveredIndex = idx;

    final start = idx < _dragAnchorIndex! ? idx : _dragAnchorIndex!;
    final end = idx > _dragAnchorIndex! ? idx : _dragAnchorIndex!;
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
          _updateDragRange(items, gridCols, _lastDragGlobalPos!);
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
      onHideAlbum: () {
        ctrl.hideAlbum(album.id);
        Navigator.of(context).pop();
        showSolariumToast(context, 'Hidden "${album.title}"', bottom: 110);
      },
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

  Future<void> _deleteAlbumFromMenu(
    GalleryController ctrl,
    SolariumPalette palette,
    AlbumItem album,
  ) async {
    await ctrl.ensureAlbumItemsLoaded(album.id, loadAllPages: true);
    final currentAlbum = ctrl.allAlbums.firstWhere(
      (candidate) => candidate.id == album.id,
      orElse: () => album,
    );
    final confirmed = await showSolariumDeleteConfirmation(
      context: context,
      palette: palette,
      title: 'Move album to Trash?',
      message: 'Move "${currentAlbum.title}" and its media to Trash?',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;
    final ok = await ctrl.moveItemsToTrash(
      currentAlbum.id,
      currentAlbum.items.map((item) => item.id).toSet(),
    );
    if (!mounted) return;
    if (ok) {
      showSolariumToast(
        context,
        'Moved "${currentAlbum.title}" to Trash',
        bottom: 110,
      );
      Navigator.of(context).pop();
    } else {
      showSolariumToast(
        context,
        'Storage permission is required to delete',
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
      backgroundColor: palette.card,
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
    final ctrl = widget.controller;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.card,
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
                      'Sort & Filter',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Media Type',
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
                          _DetailMediaFilter.screenshots: 'Screenshots',
                          _DetailMediaFilter.favorites: 'Favourites',
                        }.entries)
                          ChoiceChip(
                            label: Text(entry.value),
                            selected: _mediaFilter == entry.key,
                            selectedColor: palette.accentPill,
                            backgroundColor: palette.pill,
                            labelStyle: TextStyle(
                              color: _mediaFilter == entry.key
                                  ? Colors.white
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
                      'Orientation',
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
                      'File Size',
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
                      'Sort By',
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
                                  setState(() => _sortBy = entry.key);
                                  setModalState(() {});
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Sort Order',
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
                          label: const Text('Newest first'),
                          selected: _sortOrder == _DetailSortOrder.newestFirst,
                          selectedColor: palette.accentPill,
                          backgroundColor: palette.pill,
                          labelStyle: TextStyle(
                            color: _sortOrder == _DetailSortOrder.newestFirst
                                ? Colors.white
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
                          label: const Text('Oldest first'),
                          selected: _sortOrder == _DetailSortOrder.oldestFirst,
                          selectedColor: palette.accentPill,
                          backgroundColor: palette.pill,
                          labelStyle: TextStyle(
                            color: _sortOrder == _DetailSortOrder.oldestFirst
                                ? Colors.white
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
                    const SizedBox(height: 18),
                    Text(
                      'Album Grid Density',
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
                        ChoiceChip(
                          label: const Text('Mosaic'),
                          selected: _isMosaicMode,
                          selectedColor: palette.accentPill,
                          backgroundColor: palette.pill,
                          labelStyle: TextStyle(
                            color: _isMosaicMode
                                ? Colors.white
                                : palette.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                          onSelected: (_) {
                            setState(() => _isMosaicMode = true);
                            _saveLayoutMemory();
                            setModalState(() {});
                          },
                        ),
                        ChoiceChip(
                          label: const Text('Uniform'),
                          selected: !_isMosaicMode,
                          selectedColor: palette.accentPill,
                          backgroundColor: palette.pill,
                          labelStyle: TextStyle(
                            color: !_isMosaicMode
                                ? Colors.white
                                : palette.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                          onSelected: (_) {
                            setState(() => _isMosaicMode = false);
                            _saveLayoutMemory();
                            setModalState(() {});
                          },
                        ),
                        for (final columns in [
                          1,
                          2,
                          3,
                          4,
                          5,
                          6,
                          8,
                          10,
                          12,
                          16,
                          20,
                          24,
                          32,
                        ])
                          ChoiceChip(
                            label: Text('$columns'),
                            selected:
                                math.max(1, ctrl.settings.gridColumns) ==
                                columns,
                            selectedColor: palette.accentPill,
                            backgroundColor: palette.pill,
                            labelStyle: TextStyle(
                              color:
                                  math.max(1, ctrl.settings.gridColumns) ==
                                      columns
                                  ? Colors.white
                                  : palette.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                            onSelected: (_) {
                              ctrl.setGridColumns(columns);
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
        final headerAlbum = widget.cachedCoverPath == null
            ? album
            : album.copyWith(cachedCoverPath: widget.cachedCoverPath);
        final items = _filteredItems(album);
        final gridCols = math.max(1, ctrl.settings.gridColumns);
        final mosaicActive = _isMosaicMode && gridCols <= 5;
        final dateBadge = _currentDateBadge(album, items);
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
                                notification.metrics.extentAfter < 600) {
                              widget.controller.ensureAlbumItemsLoaded(
                                widget.albumId,
                                loadMore: true,
                              );
                            }
                            return false;
                          },
                          child: CustomScrollView(
                            key: _scrollViewKey,
                            controller: _scrollController,
                            cacheExtent: 800,
                            physics: const BouncingScrollPhysics(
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
                                  ctrl.isAlbumLoading(album.id))
                                SliverFillRemaining(
                                  hasScrollBody: false,
                                  child: Center(
                                    child: CircularProgressIndicator(
                                      color: palette.accentSoftText,
                                      strokeWidth: 2.8,
                                    ),
                                  ),
                                )
                              else if (items.isEmpty)
                                SliverFillRemaining(
                                  hasScrollBody: false,
                                  child: Center(
                                    child: Text(
                                      'No media items match this filter',
                                      style: TextStyle(
                                        color: palette.textSecondary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                )
                              else
                                SliverGrid(
                                  key: _sliverGridKey,
                                  delegate: SliverChildBuilderDelegate(
                                    (context, index) {
                                      final item = items[index];
                                      final isSelected = _selectedIds.contains(
                                        item.id,
                                      );
                                      return RepaintBoundary(
                                        child: ViewportEntrance(
                                          delay: (index % 8) * 16,
                                          child: MicroPress(
                                            onTap: () {
                                              if (_selectionMode) {
                                                HapticFeedback.lightImpact();
                                                setState(() {
                                                  if (isSelected) {
                                                    _selectedIds.remove(
                                                      item.id,
                                                    );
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
                                                _openViewer(
                                                  album,
                                                  items,
                                                  index,
                                                );
                                              }
                                            },
                                            child: Stack(
                                              fit: StackFit.expand,
                                              children: [
                                                MediaArtworkTile(
                                                  item: item,
                                                  showBadges: ctrl
                                                      .settings
                                                      .showMediaBadges,
                                                  thumbnailSize: 240,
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
                                        ),
                                      );
                                    },
                                    childCount: items.length,
                                    addAutomaticKeepAlives: false,
                                    addRepaintBoundaries: true,
                                  ),
                                  gridDelegate: mosaicActive
                                      ? _MosaicGridDelegate(
                                          crossAxisCount: gridCols,
                                          spacing: 1.5,
                                        )
                                      : SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: gridCols,
                                          crossAxisSpacing: 1.5,
                                          mainAxisSpacing: 1.5,
                                          childAspectRatio: 1.0,
                                        ),
                                ),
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
                          _CircleIconButton(
                            icon: Icons.arrow_back_rounded,
                            backgroundColor: palette.elevated.withValues(
                              alpha: 0.92,
                            ),
                            iconColor: palette.textPrimary,
                            onTap: () {
                              if (_selectionMode) {
                                _exitSelectionMode();
                              } else {
                                Navigator.of(context).pop();
                              }
                            },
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
                                    backgroundColor: palette.elevated
                                        .withValues(alpha: 0.92),
                                    iconColor: palette.textPrimary,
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
                                : palette.elevated.withValues(alpha: 0.92),
                            iconColor: _isSearching
                                ? Colors.white
                                : palette.textPrimary,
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
                            backgroundColor: palette.elevated.withValues(
                              alpha: 0.92,
                            ),
                            iconColor: palette.textPrimary,
                            onTap: () => _openFolderMenu(ctrl, palette, album),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      top: 62,
                      left: 16,
                      right: 16,
                      child: IgnorePointer(
                        ignoring: !_isSearching,
                        child: AnimatedOpacity(
                          opacity: _isSearching ? 1 : 0,
                          duration: const Duration(milliseconds: 160),
                          child: Container(
                            height: 42,
                            decoration: BoxDecoration(
                              color: palette.pill,
                              borderRadius: BorderRadius.circular(21),
                              border: Border.all(color: palette.border),
                            ),
                            child: TextField(
                              controller: _searchController,
                              focusNode: _searchFocusNode,
                              onChanged: (value) =>
                                  setState(() => _searchQuery = value),
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                              decoration: InputDecoration(
                                hintText: 'Search in ${album.title}...',
                                hintStyle: TextStyle(
                                  color: palette.textSecondary,
                                ),
                                prefixIcon: Icon(
                                  Icons.search_rounded,
                                  color: palette.textSecondary,
                                  size: 18,
                                ),
                                border: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Right-aligned date pill + slim scroll thumb indicator
                    if (!_selectionMode)
                      Positioned(
                        right: 2,
                        top: 64 + (_scrollFraction * 180),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onVerticalDragStart: (details) =>
                              _seekFastScroll(details.globalPosition),
                          onVerticalDragUpdate: (details) =>
                              _seekFastScroll(details.globalPosition),
                          child: Padding(
                            padding: const EdgeInsets.only(left: 36),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.accentPill.withValues(
                                      alpha: 0.94,
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Text(
                                    dateBadge,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  width: 11,
                                  height: 54,
                                  decoration: BoxDecoration(
                                    color: palette.sliderActive,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                              ],
                            ),
                          ),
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
                              onVault: () {
                                if (_selectedIds.isEmpty) return;
                                final count = _selectedIds.length;
                                ctrl.moveItemsToVault(
                                  album.id,
                                  Set<String>.from(_selectedIds),
                                );
                                _exitSelectionMode();
                                showSolariumToast(
                                  context,
                                  'Moved $count item${count == 1 ? '' : 's'} to Vault',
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
                                if (_selectedIds.isEmpty) return;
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
                                final confirmed =
                                    await showSolariumDeleteConfirmation(
                                      context: this.context,
                                      palette: palette,
                                      title: 'Move to Trash?',
                                      message:
                                          'Move $count selected item${count == 1 ? '' : 's'} to Trash?',
                                      confirmLabel: 'Delete',
                                    );
                                if (!confirmed) {
                                  _deletePromptOpen = false;
                                  return;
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
                                    'Storage permission is required to delete',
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
                              onHide: () {
                                if (_selectedIds.isEmpty) return;
                                ctrl.hideMediaItems(
                                  album.id,
                                  Set<String>.from(_selectedIds),
                                );
                                _exitSelectionMode();
                                showSolariumToast(
                                  context,
                                  'Hidden selected media',
                                  bottom: 150,
                                );
                              },
                              onExclude: () {
                                ctrl.excludeAlbum(album.id);
                                _exitSelectionMode();
                                showSolariumToast(
                                  context,
                                  'Excluded ${album.title}',
                                  bottom: 150,
                                );
                              },
                              onPin: () {
                                ctrl.togglePinAlbum(album.id);
                                _exitSelectionMode();
                                showSolariumToast(
                                  context,
                                  'Updated pin state',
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
                              iconColor: palette.textPrimary,
                              onTap: () => Navigator.of(context).pop(),
                            ),
                            _CircleIconButton(
                              icon: Icons.menu_open_rounded,
                              backgroundColor: palette.elevated.withValues(
                                alpha: 0.92,
                              ),
                              iconColor: palette.textPrimary,
                              onTap: () => showMoreOptionsSheet(
                                context: context,
                                controller: ctrl,
                                palette: palette,
                                onOpenSettings: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          SettingsScreen(controller: ctrl),
                                    ),
                                  );
                                },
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
                  color: palette.isDark
                      ? const Color(0xFF23212D)
                      : palette.elevated,
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(
                    color: palette.border.withValues(alpha: 0.5),
                    width: 0.8,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(29),
                  child: Opacity(
                    opacity:
                        album.coverAsset != null ||
                            album.cachedCoverPath != null
                        ? 0.92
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
                    style: const TextStyle(
                      color: Colors.white,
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
              fontFamily: SolariumTheme.fontFamilyFor(ctrl.settings.appFont),
              letterSpacing: SolariumTheme.letterSpacingAdjustment(
                ctrl.settings.appFont,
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
                  icon: _isMosaicMode
                      ? Icons.grid_view_rounded
                      : Icons.grid_on_rounded,
                  label:
                      '${gridCols}x · ${_isMosaicMode && gridCols <= 5 ? 'Mosaic' : 'Square'}',
                  isActive: true,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    setState(() => _isMosaicMode = !_isMosaicMode);
                    _saveLayoutMemory();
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

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final safeColumns = crossAxisCount.clamp(1, 5);
    final unit =
        (constraints.crossAxisExtent - spacing * (safeColumns - 1)) /
        safeColumns;
    final cellsPerBlock = safeColumns == 1
        ? 1
        : safeColumns == 2
        ? 3
        : 1 + 2 * (safeColumns - 2);
    final blockExtent = safeColumns == 1 ? unit : unit * 2 + spacing;
    return _MosaicGridLayout(
      crossAxisCount: safeColumns,
      spacing: spacing,
      unitExtent: unit,
      blockExtent: blockExtent,
      cellsPerBlock: cellsPerBlock,
    );
  }

  @override
  bool shouldRelayout(covariant _MosaicGridDelegate oldDelegate) =>
      oldDelegate.crossAxisCount != crossAxisCount ||
      oldDelegate.spacing != spacing;
}

class _MosaicGridLayout extends SliverGridLayout {
  const _MosaicGridLayout({
    required this.crossAxisCount,
    required this.spacing,
    required this.unitExtent,
    required this.blockExtent,
    required this.cellsPerBlock,
  });

  final int crossAxisCount;
  final double spacing;
  final double unitExtent;
  final double blockExtent;
  final int cellsPerBlock;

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
    final block = index ~/ cellsPerBlock;
    final position = index % cellsPerBlock;
    final blockTop = block * blockExtent;
    if (position == 0) {
      final heroSpan = crossAxisCount == 2 ? 1 : 2;
      return SliverGridGeometry(
        scrollOffset: blockTop,
        crossAxisOffset: 0,
        mainAxisExtent: unitExtent * 2 + spacing,
        crossAxisExtent: unitExtent * heroSpan + spacing * (heroSpan - 1),
      );
    }
    if (crossAxisCount == 2) {
      final row = position - 1;
      return SliverGridGeometry(
        scrollOffset: blockTop + row * (unitExtent + spacing),
        crossAxisOffset: unitExtent + spacing,
        mainAxisExtent: unitExtent,
        crossAxisExtent: unitExtent,
      );
    }
    final smallColumns = crossAxisCount - 2;
    final slot = position - 1;
    final row = slot ~/ smallColumns;
    final column = slot % smallColumns;
    return SliverGridGeometry(
      scrollOffset: blockTop + row * (unitExtent + spacing),
      crossAxisOffset: (2 + column) * (unitExtent + spacing),
      mainAxisExtent: unitExtent,
      crossAxisExtent: unitExtent,
    );
  }

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) {
    if (crossAxisCount == 1) {
      return (scrollOffset / (unitExtent + spacing)).floor();
    }
    return (scrollOffset / blockExtent).floor() * cellsPerBlock;
  }

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) {
    if (crossAxisCount == 1) {
      return (scrollOffset / (unitExtent + spacing)).ceil();
    }
    return ((scrollOffset / blockExtent).ceil() + 1) * cellsPerBlock - 1;
  }

  @override
  double computeMaxScrollOffset(int childCount) {
    final blocks = (childCount / cellsPerBlock).ceil();
    return blocks * blockExtent - spacing;
  }
}

class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({
    required this.icon,
    required this.backgroundColor,
    required this.iconColor,
    required this.onTap,
  });

  final IconData icon;
  final Color backgroundColor;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      shape: const CircleBorder(),
      child: MicroPress(
        onTap: onTap,
        child: SizedBox(
          width: 54,
          height: 54,
          child: Icon(icon, color: iconColor, size: 22),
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
                color: isActive ? Colors.white : palette.textPrimary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: isActive ? Colors.white : palette.textPrimary,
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
