import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/solarium_strings.dart';
import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import '../widgets/active_video_mini_bar.dart';
import '../widgets/expressive_slider.dart';
import '../widgets/floating_nav_bar.dart';
import '../widgets/media_carousel_strip.dart';
import '../widgets/micro_interactions.dart';
import '../widgets/more_options_sheet.dart';
import '../widgets/photo_cover_picker.dart';
import '../widgets/sample_artwork.dart';
import '../widgets/selection_bars.dart';
import '../widgets/vault_pin_dialog.dart';
import '../widgets/features_dialog.dart';
import '../widgets/solarium_logo.dart';
import 'album_detail_screen.dart';
import 'media_viewer_screen.dart';
import 'settings_screen.dart';
import '../widgets/highlights_hub.dart';
import 'video_player_screen.dart';

Route<T> _fadeAlbumRoute<T>(Widget page) => PageRouteBuilder<T>(
  opaque: true,
  transitionDuration: Duration.zero,
  reverseTransitionDuration: Duration.zero,
  pageBuilder: (_, _, _) => page,
);

enum _AlbumDropZone {
  none,
  group,
  reorderLeft,
  reorderRight,
  reorderTop,
  reorderBottom,
}

class AlbumsScreen extends StatefulWidget {
  const AlbumsScreen({super.key, required this.controller});

  final GalleryController controller;

  @override
  State<AlbumsScreen> createState() => _AlbumsScreenState();
}

class _AlbumsScreenState extends State<AlbumsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _searchDebounce;
  final GlobalKey<ExpressiveRefreshIndicatorState> _refreshKey =
      GlobalKey<ExpressiveRefreshIndicatorState>();
  final ScrollController _albumsScrollController = ScrollController();
  final ScrollController _exploreScrollController = ScrollController();
  DateTime? _lastBackPress;

  // Drag-and-drop state for album cards
  bool _isDraggingAlbum = false;
  bool _albumSelectionMode = false;
  final Set<String> _selectedAlbumIds = <String>{};
  final GlobalKey _albumsScrollViewKey = GlobalKey();
  final GlobalKey _albumsGridKey = GlobalKey();
  List<AlbumItem> _latestAlbums = const <AlbumItem>[];
  bool _isAlbumDragSelecting = false;
  bool _albumDragSelectValue = true;
  int? _albumDragAnchorIndex;
  int? _albumLastHoveredIndex;
  Set<String> _albumPreDragSelected = <String>{};
  final Set<String> _albumDragTouchedIds = <String>{};
  Offset? _pendingAlbumDragPos;
  int? _pendingAlbumDragIdx;
  bool _suppressNextAlbumTap = false;
  double _albumPinchBase = 4;
  double _explorePinchBase = 4;
  int _lastAlbumPinchColumn = 4;
  final Map<int, Offset> _albumPointers = <int, Offset>{};
  double? _albumPinchStartDist;
  Offset? _albumPinchLastFocalPoint;
  bool _isAlbumPinching = false;
  bool _exploreOffsetRestored = false;

  // Trash multi-select + drag-to-select state
  final ScrollController _trashScrollController = ScrollController();
  final GlobalKey _trashScrollViewKey = GlobalKey();
  final GlobalKey _trashGridKey = GlobalKey();
  final Set<String> _trashSelectedIds = <String>{};
  bool _trashSelectionMode = false;
  bool _isTrashDragSelecting = false;
  bool _trashDragSelectValue = true;
  int? _trashDragAnchorIndex;
  int? _trashLastHoveredIndex;
  Set<String> _trashPreDragSelected = <String>{};
  final Set<String> _trashDragTouchedIds = <String>{};
  Timer? _trashAutoScrollTimer;
  Offset? _trashDragGlobalPos;
  int _trashGridColumns = 5;
  final Map<int, Offset> _trashPinchPointers = <int, Offset>{};
  double? _trashPinchStartDistance;
  Offset? _trashPinchLastFocalPoint;
  int _trashPinchBaseColumns = 5;
  bool _isTrashPinching = false;
  List<MediaItem> _latestTrashItems = const <MediaItem>[];
  Offset? _pendingTrashOmnidirPos;
  int? _pendingTrashOmnidirIdx;
  bool _suppressNextTrashTap = false;

  // Favourites & Explore multi-select + omnidirectional drag-select state
  final ScrollController _favScrollController = ScrollController();
  final GlobalKey _favScrollViewKey = GlobalKey();
  final GlobalKey _favGridKey = GlobalKey();
  final Set<String> _favSelectedIds = <String>{};
  bool _favSelectionMode = false;
  bool _isFavDragSelecting = false;
  bool _favDragSelectValue = true;
  int? _favDragAnchorIndex;
  int? _favLastHoveredIndex;
  Set<String> _favPreDragSelected = <String>{};
  final Set<String> _favDragTouchedIds = <String>{};
  final Map<int, Offset> _favPointers = <int, Offset>{};
  int _favGridColumns = 4;
  double? _favPinchStartDist;
  Offset? _favPinchLastFocalPoint;
  int _favPinchBaseColumns = 4;
  bool _isFavPinching = false;
  List<MediaItem> _latestFavItems = const <MediaItem>[];
  Offset? _pendingFavOmnidirPos;
  int? _pendingFavOmnidirIdx;
  bool _suppressNextFavTap = false;

  final GlobalKey _exploreScrollViewKey = GlobalKey();
  final GlobalKey _exploreGridKey = GlobalKey();
  final Set<String> _exploreSelectedIds = <String>{};
  bool _exploreSelectionMode = false;
  bool _isExploreDragSelecting = false;
  bool _exploreDragSelectValue = true;
  int? _exploreDragAnchorIndex;
  int? _exploreLastHoveredIndex;
  Set<String> _explorePreDragSelected = <String>{};
  final Set<String> _exploreDragTouchedIds = <String>{};
  final Map<int, Offset> _explorePointers = <int, Offset>{};
  double? _explorePinchStartDist;
  Offset? _explorePinchLastFocalPoint;
  bool _isExplorePinching = false;
  Offset? _pendingExploreOmnidirPos;
  int? _pendingExploreOmnidirIdx;
  bool _suppressNextExploreTap = false;

  @override
  void initState() {
    super.initState();
    widget.controller.activeViewerOpener = _openActiveVideoViewer;
    _albumsScrollController.addListener(_saveAlbumsPosition);
    _exploreScrollController.addListener(_handleExploreScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final offset = widget.controller.getTabScrollOffset(MainNavTab.albums);
      if (widget.controller.settings.rememberScrollPosition &&
          offset > 0 &&
          _albumsScrollController.hasClients) {
        _albumsScrollController.jumpTo(offset);
      }
    });
  }

  void _saveAlbumsPosition() {
    if (_albumsScrollController.hasClients &&
        widget.controller.settings.rememberScrollPosition) {
      widget.controller.saveTabScrollOffset(
        MainNavTab.albums,
        _albumsScrollController.offset,
      );
    }
  }

  void _handleExploreScroll() {
    if (!_exploreScrollController.hasClients) return;
    if (widget.controller.settings.rememberScrollPosition) {
      widget.controller.saveTabScrollOffset(
        MainNavTab.explore,
        _exploreScrollController.offset,
      );
    }
    if (_exploreScrollController.position.extentAfter < 900) {
      widget.controller.loadMoreExploreItems();
    }
  }

  @override
  void dispose() {
    widget.controller.activeViewerOpener = null;
    _trashAutoScrollTimer?.cancel();
    _trashScrollController.dispose();
    _favScrollController.dispose();
    _albumsScrollController.removeListener(_saveAlbumsPosition);
    _albumsScrollController.dispose();
    _exploreScrollController.removeListener(_handleExploreScroll);
    _exploreScrollController.dispose();
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onAlbumsSearchChanged(GalleryController ctrl, String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(
      Duration(milliseconds: value.isEmpty ? 150 : 350),
      () {
        if (!mounted) return;
        ctrl.updateSearchQuery(value);
      },
    );
  }

  void _openActiveVideoViewer() {
    final item = widget.controller.activeVideoItem;
    if (item == null) return;
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (_, _, _) => VideoPlayerScreen(
          controller: widget.controller,
          albumTitle: widget.controller.activeVideoAlbumTitle,
          item: item,
          playlist: widget.controller.activeVideoItems,
          initialIndex: widget.controller.activeVideoIndex,
        ),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
      ),
    );
  }

  void _openSettings({String? initialFocusSection}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          controller: widget.controller,
          initialSearchQuery: initialFocusSection,
        ),
      ),
    );
  }

  Future<void> _showAlbumGridColumnsSheet(
    GalleryController ctrl,
    SolariumPalette palette,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.card,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetCtx) => ListenableBuilder(
        listenable: ctrl,
        builder: (sheetCtx, _) {
          final cols = ctrl.albumGridColumns.clamp(1, 10);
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
                    SolariumStrings.tx('Album Grid Columns'),
                    style: TextStyle(
                      fontFamily:
                          Theme.of(sheetCtx).textTheme.titleLarge?.fontFamily,
                      color: palette.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: palette.elevated,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: palette.accentPill,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.grid_view_rounded,
                                color: palette.accentPillText,
                                size: 18,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                '$cols column${cols == 1 ? '' : 's'} per row',
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Material(
                              color: palette.pill,
                              borderRadius: BorderRadius.circular(99),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => _showExactAlbumColsDialog(
                                  sheetCtx,
                                  palette,
                                  cols,
                                  ctrl.setAlbumGridColumns,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 5,
                                  ),
                                  child: Text(
                                    '$cols',
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            for (final n in const [1, 2, 3, 4, 5, 6]) ...[
                              if (n > 1) const SizedBox(width: 6),
                              Expanded(
                                child: Material(
                                  color: cols == n
                                      ? palette.accentPill
                                      : palette.pill,
                                  borderRadius: BorderRadius.circular(12),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      ctrl.setAlbumGridColumns(n);
                                    },
                                    child: SizedBox(
                                      height: 36,
                                      child: Center(
                                        child: Text(
                                          '$n',
                                          style: TextStyle(
                                            color: cols == n
                                                ? palette.accentPillText
                                                : palette.textSecondary,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 12),
                        ExpressiveColumnsSlider(
                          value: cols,
                          min: 1,
                          max: 10,
                          palette: palette,
                          onChanged: ctrl.setAlbumGridColumns,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showExactAlbumColsDialog(
    BuildContext context,
    SolariumPalette palette,
    int initial,
    ValueChanged<int> onApply,
  ) async {
    final textCtrl = TextEditingController(text: '$initial');
    String? error;
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          backgroundColor: palette.card,
          title: Text(
            SolariumStrings.tx('Album Grid Columns'),
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: palette.pill,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: TextField(
                  controller: textCtrl,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  textAlignVertical: TextAlignVertical.center,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: InputDecoration(
                    hintText: '1–10',
                    hintStyle: TextStyle(color: palette.textSecondary),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    isDense: true,
                  ),
                  onChanged: (_) {
                    if (error != null) setDialogState(() => error = null);
                  },
                ),
              ),
              const SizedBox(height: 6),
              Text(
                error ?? 'Enter a value between 1 and 10',
                style: TextStyle(
                  color: error != null ? palette.error : palette.textSecondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: Text(
                SolariumStrings.tr('cancel'),
                style: TextStyle(color: palette.textSecondary),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: palette.accentPill,
                foregroundColor: palette.accentPillText,
              ),
              onPressed: () {
                final parsed = int.tryParse(textCtrl.text.trim());
                if (parsed == null || parsed < 1 || parsed > 10) {
                  setDialogState(() => error = 'Must be between 1 and 10');
                  return;
                }
                HapticFeedback.selectionClick();
                onApply(parsed);
                Navigator.pop(dialogCtx);
              },
              child: Text(SolariumStrings.tx('Apply')),
            ),
          ],
        ),
      ),
    );
    textCtrl.dispose();
  }

  void _openAlbum(AlbumItem album) {
    if (_suppressNextAlbumTap) {
      _suppressNextAlbumTap = false;
      return;
    }
    HapticFeedback.selectionClick();
    if (_albumSelectionMode) {
      _toggleAlbumSelection(album);
      return;
    }
    if (album.isGroup) {
      final palette = SolariumPalette.fromSettings(
        widget.controller.settings,
        MediaQuery.platformBrightnessOf(context),
      );
      Navigator.of(context).push(
        _fadeAlbumRoute(
          _NestedAlbumScreen(
            controller: widget.controller,
            group: album,
            palette: palette,
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      _fadeAlbumRoute(
        AlbumDetailScreen(
          controller: widget.controller,
          albumId: album.id,
          cachedCoverPath: album.coverOverridePath ?? album.cachedCoverPath,
        ),
      ),
    );
  }

  void _toggleAlbumSelection(AlbumItem album) {
    final key = _albumSelectionKey(album);
    final selecting = !_selectedAlbumIds.contains(key);
    setState(() {
      _albumSelectionMode = true;
      if (!_selectedAlbumIds.add(key)) _selectedAlbumIds.remove(key);
    });
    _showAlbumToast(
      selecting ? 'Selected ${album.title}' : 'Deselected ${album.title}',
    );
  }

  String _albumSelectionKey(AlbumItem album) => album.id;

  double get _albumToastBottom {
    if (!_albumSelectionMode) return 112;
    final hasGroups = _selectedAlbumGroups().isNotEmpty;
    final stackHeight = 44 + 8 + 43 + 8 + (hasGroups ? 43 + 8 : 0) + 44;
    return 14 + stackHeight + 14;
  }

  void _showAlbumToast(String message) {
    showSolariumToast(context, message, bottom: _albumToastBottom);
  }

  void _clearAlbumSelection() {
    setState(() => _selectedAlbumIds.clear());
  }

  void _closeAlbumSelection() {
    setState(() {
      _albumSelectionMode = false;
      _selectedAlbumIds.clear();
      _isAlbumDragSelecting = false;
      _albumDragAnchorIndex = null;
      _albumLastHoveredIndex = null;
      _albumDragTouchedIds.clear();
    });
  }

  void _updateAlbumDragSelection(
    List<AlbumItem> albums,
    int crossAxisCount,
    Offset globalPosition, {
    required bool omnidirectionalTrail,
  }) {
    final idx = hitTestSliverGridIndex(
      scrollViewKey: _albumsScrollViewKey,
      sliverGridKey: _albumsGridKey,
      scrollController: _albumsScrollController,
      globalPosition: globalPosition,
      crossAxisCount: crossAxisCount,
      crossAxisSpacing: 8,
      mainAxisSpacing: 8,
      childAspectRatio: 1.0,
      itemCount: albums.length,
      horizontalPadding: 16,
      clampOutside: !omnidirectionalTrail,
    );
    if (idx == null ||
        idx < 0 ||
        idx >= albums.length ||
        idx == _albumLastHoveredIndex) {
      return;
    }
    _albumLastHoveredIndex = idx;

    if (omnidirectionalTrail) {
      final key = _albumSelectionKey(albums[idx]);
      if (!_albumDragTouchedIds.add(key)) return;
      HapticFeedback.lightImpact();
      setState(() {
        if (_albumDragSelectValue) {
          _selectedAlbumIds.add(key);
        } else {
          _selectedAlbumIds.remove(key);
        }
      });
      return;
    }

    final anchor = _albumDragAnchorIndex;
    if (anchor == null) return;
    final start = idx < anchor ? idx : anchor;
    final end = idx > anchor ? idx : anchor;
    final next = Set<String>.from(_albumPreDragSelected);
    for (var i = start; i <= end; i++) {
      final key = _albumSelectionKey(albums[i]);
      if (_albumDragSelectValue) {
        next.add(key);
      } else {
        next.remove(key);
      }
    }
    HapticFeedback.lightImpact();
    setState(() {
      _selectedAlbumIds
        ..clear()
        ..addAll(next);
    });
  }

  List<AlbumItem> _selectedAlbums() {
    return widget.controller.visibleAlbums
        .where((album) => _selectedAlbumIds.contains(_albumSelectionKey(album)))
        .toList();
  }

  void _toggleSelectAllAlbums(List<AlbumItem> albums) {
    HapticFeedback.lightImpact();
    _suppressNextAlbumTap = false;
    setState(() {
      _albumSelectionMode = true;
      final allCurrentlySelected =
          albums.isNotEmpty &&
          albums.every(
            (a) => _selectedAlbumIds.contains(_albumSelectionKey(a)),
          );
      if (allCurrentlySelected) {
        _selectedAlbumIds.clear();
      } else {
        _selectedAlbumIds
          ..clear()
          ..addAll(albums.map(_albumSelectionKey));
      }
    });
  }

  void _onAlbumLongPressStart(
    List<AlbumItem> albums,
    int crossAxisCount,
    Offset globalPosition,
  ) {
    if (_isAlbumDragSelecting || _isDraggingAlbum) return;
    final idx = hitTestSliverGridIndex(
      scrollViewKey: _albumsScrollViewKey,
      sliverGridKey: _albumsGridKey,
      scrollController: _albumsScrollController,
      globalPosition: globalPosition,
      crossAxisCount: crossAxisCount,
      crossAxisSpacing: 8,
      mainAxisSpacing: 8,
      childAspectRatio: 1.0,
      itemCount: albums.length,
      horizontalPadding: 16,
    );
    if (idx == null) return;
    HapticFeedback.lightImpact();
    final key = _albumSelectionKey(albums[idx]);
    final shouldSelect = !_selectedAlbumIds.contains(key);
    setState(() {
      _albumSelectionMode = true;
      _isAlbumDragSelecting = true;
      _albumDragSelectValue = shouldSelect;
      _albumDragAnchorIndex = idx;
      _albumLastHoveredIndex = idx;
      _albumPreDragSelected = Set<String>.from(_selectedAlbumIds);
      _albumDragTouchedIds
        ..clear()
        ..add(key);
      if (shouldSelect) {
        _selectedAlbumIds.add(key);
      } else {
        _selectedAlbumIds.remove(key);
      }
    });
  }

  void _onAlbumLongPressMove(
    List<AlbumItem> albums,
    int crossAxisCount,
    Offset globalPosition,
  ) {
    if (!_isAlbumDragSelecting) return;
    _updateAlbumDragSelection(
      albums,
      crossAxisCount,
      globalPosition,
      omnidirectionalTrail: widget.controller.settings.omnidirectionalSelection,
    );
  }

  void _onAlbumLongPressEnd() {
    if (_isAlbumDragSelecting) {
      setState(() {
        _isAlbumDragSelecting = false;
        _albumDragAnchorIndex = null;
        _albumLastHoveredIndex = null;
        _albumDragTouchedIds.clear();
      });
    }
  }

  void _applyAlbumAction(
    String message,
    void Function(AlbumItem album) action,
  ) {
    final selected = _selectedAlbums();
    if (selected.isEmpty) return;
    for (final album in selected) {
      action(album);
    }
    _clearAlbumSelection();
    _showAlbumToast(message);
  }

  void _setSelectedAlbumsPinned(bool pinned) {
    final selected = _selectedAlbums();
    if (selected.isEmpty) return;
    for (final album in selected.where((album) => album.isPinned != pinned)) {
      widget.controller.togglePinAlbum(album.id);
    }
    _clearAlbumSelection();
    _showAlbumToast(
      pinned ? 'Pinned selected albums' : 'Unpinned selected albums',
    );
  }

  Future<void> _setSelectedAlbumCover() async {
    final selected = _selectedAlbums();
    if (selected.length != 1) return;
    final album = selected.single;
    final palette = SolariumPalette.fromSettings(
      widget.controller.settings,
      MediaQuery.platformBrightnessOf(context),
    );
    HapticFeedback.lightImpact();
    final result = await showPhotoCoverPicker(
      context: context,
      controller: widget.controller,
      palette: palette,
      selectedAlbum: album,
    );
    if (!mounted || result == null) return;
    if (result.reset) {
      widget.controller.resetAlbumCover(album.id);
    } else if (result.cover != null) {
      widget.controller.changeAlbumCover(album.id, result.cover!);
    } else {
      return;
    }
    _clearAlbumSelection();
    _showAlbumToast(result.reset ? 'Album cover reset' : 'Album cover updated');
  }

  Future<bool> _confirmPermanentTrashDelete(
    SolariumPalette palette, {
    required String title,
    required String message,
    String confirmLabel = 'Delete',
  }) => showSolariumDeleteConfirmation(
    context: context,
    palette: palette,
    title: title,
    message: message,
    confirmLabel: confirmLabel,
  );

  Future<bool> _authenticateForVaultLock(
    GalleryController ctrl,
    SolariumPalette palette, {
    String title = 'Unlock Vault',
    String subtitle = 'Use your fingerprint or device credential to unlock',
  }) async {
    final pin = ctrl.settings.vaultPin;
    final hasPin = pin != null && pin.isNotEmpty;
    final wantsBio = ctrl.settings.vaultUseBiometric;
    if (!ctrl.settings.vaultProtectionEnabled && !wantsBio) {
      return true;
    }

    Future<String> tryBiometric({bool showFeedback = true}) async {
      try {
        final raw = await const MethodChannel(
          'solarium/device_storage',
        ).invokeMethod<dynamic>('authenticateBiometric', {
          'title': title,
          'subtitle': subtitle,
        });
        if (raw is bool) return raw ? 'success' : 'cancelled';
        if (raw is Map) {
          if (raw['authenticated'] == true) return 'success';
          final status = raw['status']?.toString() ?? 'error';
          final msg = raw['message']?.toString();
          if (showFeedback &&
              mounted &&
              (status == 'unavailable' || status == 'error') &&
              msg != null &&
              msg.isNotEmpty) {
            showSolariumToast(context, msg);
          }
          return status;
        }
        return 'unavailable';
      } catch (_) {
        if (showFeedback && mounted) {
          showSolariumToast(
            context,
            'Biometric authentication unavailable. Use PIN instead.',
          );
        }
        return 'unavailable';
      }
    }

    if (wantsBio) {
      final status = await tryBiometric();
      if (status == 'success') return true;
      // Only open PIN automatically when user explicitly tapped "Use PIN"
      // or biometrics are unavailable/unenrolled.
      if (status == 'cancelled') return false;
      if (status != 'use_pin' && status != 'unavailable') return false;
    }
    if (!mounted) return false;
    if (!hasPin) {
      if (wantsBio) {
        showSolariumToast(
          context,
          'Set a Vault PIN in Privacy & Vault to use PIN fallback.',
        );
      }
      return false;
    }
    return showMorphingVaultPinDialog(
      context: context,
      palette: palette,
      expectedPin: pin,
      allowBiometricFallback: wantsBio,
      onBiometricTap: () async => (await tryBiometric()) == 'success',
    );
  }

  Future<void> _deleteSelectedAlbums() async {
    if (_selectedAlbumIds.isEmpty) return;
    final selected = widget.controller.visibleAlbums
        .where((album) => _selectedAlbumIds.contains(_albumSelectionKey(album)))
        .toList();
    if (selected.isEmpty) return;
    if (!widget.controller.settings.deleteInstantly) {
      final palette = SolariumPalette.fromSettings(
        widget.controller.settings,
        MediaQuery.platformBrightnessOf(context),
      );
      final single = selected.length == 1 ? selected.single : null;
      final confirmed = await _confirmPermanentTrashDelete(
        palette,
        title: single != null
            ? 'Delete "${single.title}"?'
            : 'Delete ${selected.length} folders?',
        message: single != null
            ? '${single.displayItemCount} ${single.displayItemCount == 1 ? 'item' : 'items'} · ${single.displaySize}\n\nThis album will be moved to Trash.'
            : 'Selected folders and their items will be moved to Trash.',
        confirmLabel: single != null ? 'Delete album' : 'Delete folders',
      );
      if (!confirmed || !mounted) return;
    }
    var deletedFolders = 0;
    for (final album in selected) {
      if (await widget.controller.deleteAlbum(album.id)) {
        deletedFolders++;
      }
    }
    if (!mounted) return;
    _clearAlbumSelection();
    _showAlbumToast(
      deletedFolders == 0
          ? 'Could not delete selected folders'
          : 'Deleted $deletedFolders folder${deletedFolders == 1 ? '' : 's'}',
    );
  }

  List<AlbumItem> _selectedAlbumGroups() {
    return _selectedAlbums().where((album) => album.isGroup).toList();
  }

  Future<void> _renameSelectedAlbum() async {
    final selected = _selectedAlbums();
    if (selected.length != 1) {
      _showAlbumToast('Select one album to rename');
      return;
    }
    final target = selected.single;
    final palette = SolariumPalette.fromSettings(
      widget.controller.settings,
      MediaQuery.platformBrightnessOf(context),
    );
    final renamed = await showSolariumRenameDialog(
      context: context,
      palette: palette,
      title: 'Rename album',
      initialValue: target.title,
    );
    if (renamed == null || !mounted) return;
    widget.controller.renameAlbum(target.id, renamed);
    _clearAlbumSelection();
    _showAlbumToast('Renamed to $renamed');
  }

  Future<void> _renameSelectedAlbumGroup() async {
    final groups = _selectedAlbumGroups();
    if (groups.length != 1) {
      _showAlbumToast(
        groups.isEmpty
            ? 'Select a grouped album first'
            : 'Select one grouped album to rename',
      );
      return;
    }
    final palette = SolariumPalette.fromSettings(
      widget.controller.settings,
      MediaQuery.platformBrightnessOf(context),
    );
    final renamed = await showSolariumRenameDialog(
      context: context,
      palette: palette,
      title: 'Rename album group',
      initialValue: groups.single.title,
    );
    if (renamed == null || !mounted) return;
    widget.controller.renameAlbum(groups.single.id, renamed);
    _clearAlbumSelection();
    _showAlbumToast('Renamed group to $renamed');
  }

  void _ungroupSelectedAlbums() {
    final groups = _selectedAlbumGroups();
    if (groups.isEmpty) return;
    final count = groups.length;
    widget.controller.ungroupAlbums(groups.map((group) => group.id));
    _clearAlbumSelection();
    _showAlbumToast('Ungrouped $count album group${count == 1 ? '' : 's'}');
  }

  void _openMediaViewer(List<MediaItem> items, int index, String title) {
    if (items.isEmpty || index < 0 || index >= items.length) return;
    final tappedMediaId = items[index].id;
    final resolvedIndex = items.indexWhere((item) => item.id == tappedMediaId);
    if (resolvedIndex < 0) return;
    HapticFeedback.selectionClick();
    final item = items[index];
    if (item.isVideo) {
      Navigator.of(context).push(
        PageRouteBuilder<void>(
          opaque: false,
          barrierColor: Colors.transparent,
          transitionDuration: const Duration(milliseconds: 200),
          reverseTransitionDuration: const Duration(milliseconds: 160),
          pageBuilder: (_, _, _) => VideoPlayerScreen(
            controller: widget.controller,
            albumTitle: title,
            item: item,
            playlist: items,
            initialIndex: index,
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
          albumId: item.sourceAlbumId ?? 'search',
          albumTitle: title,
          items: items,
          initialIndex: resolvedIndex,
        ),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  void _openMoreOptions(GalleryController ctrl, SolariumPalette palette) {
    ctrl.dismissNavigationHint();
    showMoreOptionsSheet(
      context: context,
      controller: ctrl,
      palette: palette,
      onOpenSettings: () => _openSettings(),
      onOpenStorageInsights: () => showStorageInsightsDialog(
        context: context,
        controller: ctrl,
        palette: palette,
      ),
      onOpenBackupRestore: () => showBackupRestoreSheet(
        context: context,
        controller: ctrl,
        palette: palette,
      ),
    );
  }

  // Retained for compatibility with older callers; group cards now use the
  // dedicated nested album route below.
  // ignore: unused_element
  Future<void> _showGroupFolderSheet(
    AlbumItem group,
    SolariumPalette palette,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.menuSurface,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final liveGroup = widget.controller.allAlbums.firstWhere(
              (a) => a.id == group.id,
              orElse: () => group,
            );
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            liveGroup.title,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Rename group',
                          onPressed: () async {
                            final renamed = await showSolariumRenameDialog(
                              context: context,
                              palette: palette,
                              title: 'Rename folder group',
                              initialValue: liveGroup.title,
                            );
                            if (renamed != null) {
                              widget.controller.renameAlbum(
                                liveGroup.id,
                                renamed,
                              );
                            }
                          },
                          icon: Icon(
                            Icons.edit_outlined,
                            color: palette.textSecondary,
                            size: 20,
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            widget.controller.ungroupAlbum(liveGroup.id);
                            showSolariumToast(this.context, 'Folder ungrouped');
                          },
                          child: Text(
                            'Ungroup',
                            style: TextStyle(
                              color: palette.accentSoftText,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.48,
                      ),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: liveGroup.groupedAlbums.length,
                        itemBuilder: (context, idx) {
                          final member = liveGroup.groupedAlbums[idx];
                          return ListTile(
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              if (member.isGroup) {
                                _showGroupFolderSheet(member, palette);
                              } else {
                                Navigator.of(this.context).push(
                                  _fadeAlbumRoute(
                                    AlbumDetailScreen(
                                      controller: widget.controller,
                                      albumId: member.id,
                                      cachedCoverPath:
                                          member.coverOverridePath ??
                                          member.cachedCoverPath,
                                    ),
                                  ),
                                );
                              }
                            },
                            leading: SizedBox(
                              width: 44,
                              height: 44,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: AlbumCoverArtwork(album: member),
                              ),
                            ),
                            title: Text(
                              member.title,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              member.isGroup
                                  ? '${member.groupedAlbums.length} subfolders · ${member.formattedCount} items'
                                  : member.tileSubtitle,
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                            trailing: Icon(
                              Icons.chevron_right_rounded,
                              color: palette.textSecondary,
                            ),
                          );
                        },
                      ),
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

  Future<void> _showCreateAlbumDialog(SolariumPalette palette) async {
    final nameController = TextEditingController();
    bool isVideo = widget.controller.albumFilter == AlbumFilter.videoAlbums;
    bool isGroup = false;

    final created = await showDialog<bool>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              title: Text(
                'New Album',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameController,
                    autofocus: true,
                    style: TextStyle(color: palette.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Album name',
                      hintStyle: TextStyle(color: palette.textSecondary),
                      filled: true,
                      fillColor: palette.pill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: palette.border),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Video album',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    value: isVideo,
                    onChanged: (v) => setModalState(() => isVideo = v),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Create custom album group',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    value: isGroup,
                    onChanged: (value) =>
                        setModalState(() => isGroup = value ?? false),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(
                    'Cancel',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(SolariumStrings.tx('Create')),
                ),
              ],
            );
          },
        );
      },
    );

    if (created == true && nameController.text.trim().isNotEmpty) {
      if (!isGroup) {
        widget.controller.createAlbum(nameController.text, isVideo: isVideo);
        showSolariumToast(
          context,
          'Created album ${nameController.text.trim()}',
        );
      } else {
        final selected = <String>{};
        final albums = widget.controller.visibleAlbums.toList()
          ..sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          );
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (dialogContext, setDialogState) => AlertDialog(
              title: Text(
                'Choose folders',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: SizedBox(
                width: double.maxFinite,
                height: 320,
                child: ListView(
                  children: albums
                      .map(
                        (album) => CheckboxListTile(
                          title: Text(
                            album.title,
                            style: TextStyle(color: palette.textPrimary),
                          ),
                          subtitle: Text(
                            '${album.formattedCount} items',
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                          value: selected.contains(album.id),
                          onChanged: (value) => setDialogState(() {
                            if (value == true) {
                              selected.add(album.id);
                            } else {
                              selected.remove(album.id);
                            }
                          }),
                        ),
                      )
                      .toList(),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(
                    'Cancel',
                    style: TextStyle(
                      color: Theme.of(dialogContext)
                          .colorScheme
                          .onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(dialogContext)
                        .colorScheme
                        .primary,
                    foregroundColor: Theme.of(dialogContext)
                        .colorScheme
                        .onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  onPressed: () {
                    widget.controller.createAlbumGroup(
                      nameController.text,
                      selected.toList(),
                    );
                    Navigator.pop(dialogContext);
                  },
                  child: Text(SolariumStrings.tx('Create group')),
                ),
              ],
            ),
          ),
        );
        if (selected.length >= 2) {
          showSolariumToast(
            context,
            'Created group ${nameController.text.trim()}',
          );
        }
      }
    }
    nameController.dispose();
  }

  void _handleCornerBack(GalleryController ctrl) {
    if (ctrl.isSearching) {
      _searchDebounce?.cancel();
      ctrl.toggleSearch(false);
      _searchController.clear();
      return;
    }
    if (ctrl.activeTab == MainNavTab.trash && _trashSelectionMode) {
      _exitTrashSelection();
      return;
    }
    if (ctrl.activeTab == MainNavTab.albums &&
        ctrl.albumFilter != AlbumFilter.photoAlbums) {
      ctrl.setAlbumFilter(AlbumFilter.photoAlbums);
      return;
    }
    if (ctrl.activeTab != MainNavTab.albums) {
      ctrl.setActiveTab(MainNavTab.albums);
      return;
    }
    Navigator.of(context).maybePop();
  }

  // Trash drag-to-select helpers
  void _exitTrashSelection() {
    setState(() {
      _trashSelectionMode = false;
      _trashSelectedIds.clear();
      _isTrashDragSelecting = false;
      _trashDragAnchorIndex = null;
      _trashDragTouchedIds.clear();
      _trashLastHoveredIndex = null;
      _suppressNextTrashTap = false;
    });
    _trashAutoScrollTimer?.cancel();
  }

  void _toggleTrashSelectAll(List<MediaItem> items) {
    HapticFeedback.lightImpact();
    _suppressNextTrashTap = false;
    setState(() {
      _trashSelectionMode = true;
      final allCurrentlySelected =
          items.isNotEmpty &&
          items.every((m) => _trashSelectedIds.contains(m.id));
      if (allCurrentlySelected) {
        _trashSelectedIds.clear();
      } else {
        _trashSelectedIds
          ..clear()
          ..addAll(items.map((m) => m.id));
      }
    });
  }

  void _onTrashLongPressStart(List<MediaItem> items, Offset globalPosition) {
    if (_isTrashDragSelecting) return;
    final idx = hitTestSliverGridIndex(
      scrollViewKey: _trashScrollViewKey,
      sliverGridKey: _trashGridKey,
      scrollController: _trashScrollController,
      globalPosition: globalPosition,
      crossAxisCount: _trashGridColumns,
      crossAxisSpacing: 4,
      mainAxisSpacing: 4,
      childAspectRatio: 1.0,
      itemCount: items.length,
      horizontalPadding: 14,
    );
    if (idx == null) return;
    HapticFeedback.lightImpact();
    final item = items[idx];
    final shouldSelect = !_trashSelectedIds.contains(item.id);
    setState(() {
      _trashSelectionMode = true;
      _isTrashDragSelecting = true;
      _trashDragSelectValue = shouldSelect;
      _trashDragAnchorIndex = idx;
      _trashLastHoveredIndex = idx;
      _trashPreDragSelected = Set<String>.from(_trashSelectedIds);
      _trashDragTouchedIds
        ..clear()
        ..add(item.id);
      if (shouldSelect) {
        _trashSelectedIds.add(item.id);
      } else {
        _trashSelectedIds.remove(item.id);
      }
    });
  }

  void _onTrashLongPressMove(List<MediaItem> items, Offset globalPosition) {
    if (!_isTrashDragSelecting) return;
    _trashDragGlobalPos = globalPosition;
    _updateTrashDragSelection(
      items,
      globalPosition,
      omnidirectionalTrail: widget.controller.settings.omnidirectionalSelection,
    );
    _updateTrashAutoScroll(items, globalPosition);
  }

  void _updateTrashDragSelection(
    List<MediaItem> items,
    Offset globalPosition, {
    required bool omnidirectionalTrail,
  }) {
    final idx = hitTestSliverGridIndex(
      scrollViewKey: _trashScrollViewKey,
      sliverGridKey: _trashGridKey,
      scrollController: _trashScrollController,
      globalPosition: globalPosition,
      crossAxisCount: _trashGridColumns,
      crossAxisSpacing: 4,
      mainAxisSpacing: 4,
      childAspectRatio: 1.0,
      itemCount: items.length,
      horizontalPadding: 14,
      clampOutside: !omnidirectionalTrail,
    );
    if (idx == null ||
        idx < 0 ||
        idx >= items.length ||
        idx == _trashLastHoveredIndex) {
      return;
    }
    _trashLastHoveredIndex = idx;
    if (omnidirectionalTrail) {
      final item = items[idx];
      if (!_trashDragTouchedIds.add(item.id)) return;
      HapticFeedback.lightImpact();
      setState(() {
        if (_trashDragSelectValue) {
          _trashSelectedIds.add(item.id);
        } else {
          _trashSelectedIds.remove(item.id);
        }
      });
      return;
    }
    final anchor = _trashDragAnchorIndex;
    if (anchor == null) return;
    final start = idx < anchor ? idx : anchor;
    final end = idx > anchor ? idx : anchor;
    final next = Set<String>.from(_trashPreDragSelected);
    for (var i = start; i <= end; i++) {
      if (_trashDragSelectValue) {
        next.add(items[i].id);
      } else {
        next.remove(items[i].id);
      }
    }
    HapticFeedback.lightImpact();
    setState(() {
      _trashSelectedIds
        ..clear()
        ..addAll(next);
    });
  }

  void _updateTrashAutoScroll(List<MediaItem> items, Offset globalPosition) {
    final box =
        _trashScrollViewKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !_trashScrollController.hasClients) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;

    double delta = 0;
    if (globalPosition.dy < top + 56) {
      delta = -10;
    } else if (globalPosition.dy > bottom - 84) {
      delta = 10;
    }

    if (delta == 0) {
      _trashAutoScrollTimer?.cancel();
      _trashAutoScrollTimer = null;
      return;
    }

    _trashAutoScrollTimer ??= Timer.periodic(const Duration(milliseconds: 24), (
      _,
    ) {
      if (!_isTrashDragSelecting || !_trashScrollController.hasClients) {
        _trashAutoScrollTimer?.cancel();
        _trashAutoScrollTimer = null;
        return;
      }
      final pos = _trashScrollController.position;
      final nextOffset = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
      if (nextOffset != pos.pixels) {
        _trashScrollController.jumpTo(nextOffset);
        if (_trashDragGlobalPos != null) {
          _updateTrashDragSelection(
            items,
            _trashDragGlobalPos!,
            omnidirectionalTrail:
                widget.controller.settings.omnidirectionalSelection,
          );
        }
      }
    });
  }

  void _exitFavSelection() {
    setState(() {
      _favSelectionMode = false;
      _isFavDragSelecting = false;
      _favSelectedIds.clear();
      _favDragAnchorIndex = null;
      _favDragTouchedIds.clear();
      _favLastHoveredIndex = null;
      _suppressNextFavTap = false;
    });
  }

  void _onFavLongPressStart(List<MediaItem> items, Offset globalPosition) {
    if (_isFavDragSelecting) return;
    final idx = hitTestSliverGridIndex(
      scrollViewKey: _favScrollViewKey,
      sliverGridKey: _favGridKey,
      scrollController: _favScrollController,
      globalPosition: globalPosition,
      crossAxisCount: _favGridColumns,
      crossAxisSpacing: 4,
      mainAxisSpacing: 4,
      childAspectRatio: 1.0,
      itemCount: items.length,
    );
    if (idx == null) return;
    HapticFeedback.lightImpact();
    final item = items[idx];
    final shouldSelect = !_favSelectedIds.contains(item.id);
    setState(() {
      _favSelectionMode = true;
      _isFavDragSelecting = true;
      _favDragSelectValue = shouldSelect;
      _favDragAnchorIndex = idx;
      _favLastHoveredIndex = idx;
      _favPreDragSelected = Set<String>.from(_favSelectedIds);
      _favDragTouchedIds
        ..clear()
        ..add(item.id);
      if (shouldSelect) {
        _favSelectedIds.add(item.id);
      } else {
        _favSelectedIds.remove(item.id);
      }
    });
  }

  void _onFavLongPressMove(List<MediaItem> items, Offset globalPosition) {
    if (!_isFavDragSelecting) return;
    _updateFavDragSelection(
      items,
      globalPosition,
      omnidirectionalTrail: widget.controller.settings.omnidirectionalSelection,
    );
  }

  void _updateFavDragSelection(
    List<MediaItem> items,
    Offset globalPosition, {
    required bool omnidirectionalTrail,
  }) {
    final idx = hitTestSliverGridIndex(
      scrollViewKey: _favScrollViewKey,
      sliverGridKey: _favGridKey,
      scrollController: _favScrollController,
      globalPosition: globalPosition,
      crossAxisCount: _favGridColumns,
      crossAxisSpacing: 4,
      mainAxisSpacing: 4,
      childAspectRatio: 1.0,
      itemCount: items.length,
      clampOutside: !omnidirectionalTrail,
    );
    if (idx == null ||
        idx < 0 ||
        idx >= items.length ||
        idx == _favLastHoveredIndex) {
      return;
    }
    _favLastHoveredIndex = idx;
    if (omnidirectionalTrail) {
      final item = items[idx];
      if (!_favDragTouchedIds.add(item.id)) return;
      HapticFeedback.lightImpact();
      setState(() {
        if (_favDragSelectValue) {
          _favSelectedIds.add(item.id);
        } else {
          _favSelectedIds.remove(item.id);
        }
      });
      return;
    }
    final anchor = _favDragAnchorIndex;
    if (anchor == null) return;
    final start = idx < anchor ? idx : anchor;
    final end = idx > anchor ? idx : anchor;
    final next = Set<String>.from(_favPreDragSelected);
    for (var i = start; i <= end; i++) {
      if (_favDragSelectValue) {
        next.add(items[i].id);
      } else {
        next.remove(items[i].id);
      }
    }
    HapticFeedback.lightImpact();
    setState(() {
      _favSelectedIds
        ..clear()
        ..addAll(next);
    });
  }

  void _onFavLongPressEnd() {
    if (_isFavDragSelecting) {
      setState(() {
        _isFavDragSelecting = false;
        _favDragAnchorIndex = null;
        _favDragTouchedIds.clear();
        _favLastHoveredIndex = null;
      });
    }
  }

  void _exitExploreSelection() {
    setState(() {
      _exploreSelectionMode = false;
      _isExploreDragSelecting = false;
      _exploreSelectedIds.clear();
      _exploreDragAnchorIndex = null;
      _exploreDragTouchedIds.clear();
      _exploreLastHoveredIndex = null;
      _pendingExploreOmnidirPos = null;
      _pendingExploreOmnidirIdx = null;
      _suppressNextExploreTap = false;
    });
  }

  void _toggleExploreSelectAll(List<MediaItem> items) {
    HapticFeedback.lightImpact();
    _suppressNextExploreTap = false;
    setState(() {
      _exploreSelectionMode = true;
      final allCurrentlySelected =
          items.isNotEmpty &&
          items.every((m) => _exploreSelectedIds.contains(m.id));
      if (allCurrentlySelected) {
        _exploreSelectedIds.clear();
      } else {
        _exploreSelectedIds
          ..clear()
          ..addAll(items.map((m) => m.id));
      }
    });
  }

  Map<String, Set<String>> _groupExploreIdsByAlbum(List<MediaItem> items) {
    final grouped = <String, Set<String>>{};
    for (final item in items) {
      if (!_exploreSelectedIds.contains(item.id)) continue;
      final albumId = item.sourceAlbumId ?? '';
      if (albumId.isEmpty) continue;
      grouped.putIfAbsent(albumId, () => <String>{}).add(item.id);
    }
    return grouped;
  }

  int? _hitTestExploreGrid(
    int itemCount,
    int crossAxisCount,
    Offset globalPosition, {
    bool clampOutside = false,
  }) {
    return hitTestSliverGridIndex(
      scrollViewKey: _exploreScrollViewKey,
      sliverGridKey: _exploreGridKey,
      scrollController: _exploreScrollController,
      globalPosition: globalPosition,
      crossAxisCount: crossAxisCount,
      crossAxisSpacing: 1.5,
      mainAxisSpacing: 1.5,
      childAspectRatio: 1.0,
      itemCount: itemCount,
      horizontalPadding: 0,
      clampOutside: clampOutside,
    );
  }

  void _updateExploreDragSelection(
    List<MediaItem> items,
    int crossAxisCount,
    Offset globalPosition, {
    required bool omnidirectionalTrail,
  }) {
    final idx = _hitTestExploreGrid(
      items.length,
      crossAxisCount,
      globalPosition,
      clampOutside: !omnidirectionalTrail,
    );
    if (idx == null ||
        idx < 0 ||
        idx >= items.length ||
        idx == _exploreLastHoveredIndex) {
      return;
    }
    _exploreLastHoveredIndex = idx;
    if (omnidirectionalTrail) {
      final item = items[idx];
      if (!_exploreDragTouchedIds.add(item.id)) return;
      HapticFeedback.lightImpact();
      setState(() {
        if (_exploreDragSelectValue) {
          _exploreSelectedIds.add(item.id);
        } else {
          _exploreSelectedIds.remove(item.id);
        }
      });
      return;
    }
    final anchor = _exploreDragAnchorIndex;
    if (anchor == null) return;
    final start = idx < anchor ? idx : anchor;
    final end = idx > anchor ? idx : anchor;
    final next = Set<String>.from(_explorePreDragSelected);
    for (var i = start; i <= end; i++) {
      if (_exploreDragSelectValue) {
        next.add(items[i].id);
      } else {
        next.remove(items[i].id);
      }
    }
    HapticFeedback.lightImpact();
    setState(() {
      _exploreSelectedIds
        ..clear()
        ..addAll(next);
    });
  }

  void _onExploreLongPressStart(
    List<MediaItem> items,
    int crossAxisCount,
    Offset globalPosition,
  ) {
    if (_isExploreDragSelecting) return;
    final idx = _hitTestExploreGrid(
      items.length,
      crossAxisCount,
      globalPosition,
    );
    if (idx == null) return;
    HapticFeedback.lightImpact();
    final item = items[idx];
    final shouldSelect = !_exploreSelectedIds.contains(item.id);
    setState(() {
      _exploreSelectionMode = true;
      _isExploreDragSelecting = true;
      _exploreDragSelectValue = shouldSelect;
      _exploreDragAnchorIndex = idx;
      _exploreLastHoveredIndex = idx;
      _explorePreDragSelected = Set<String>.from(_exploreSelectedIds);
      _exploreDragTouchedIds
        ..clear()
        ..add(item.id);
      if (shouldSelect) {
        _exploreSelectedIds.add(item.id);
      } else {
        _exploreSelectedIds.remove(item.id);
      }
    });
  }

  void _onExploreLongPressMove(
    List<MediaItem> items,
    int crossAxisCount,
    Offset globalPosition,
  ) {
    if (!_isExploreDragSelecting) return;
    _updateExploreDragSelection(
      items,
      crossAxisCount,
      globalPosition,
      omnidirectionalTrail: widget.controller.settings.omnidirectionalSelection,
    );
  }

  void _onExploreLongPressEnd() {
    if (_isExploreDragSelecting) {
      setState(() {
        _isExploreDragSelecting = false;
        _exploreDragAnchorIndex = null;
        _exploreDragTouchedIds.clear();
        _exploreLastHoveredIndex = null;
      });
    }
  }

  void _onTrashLongPressEnd() {
    _trashAutoScrollTimer?.cancel();
    _trashAutoScrollTimer = null;
    if (_isTrashDragSelecting) {
      setState(() {
        _isTrashDragSelecting = false;
        _trashDragAnchorIndex = null;
        _trashDragTouchedIds.clear();
        _trashLastHoveredIndex = null;
      });
    }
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
        final albums = ctrl.filteredAlbums;
        final selectedGroups = _selectedAlbumGroups();
        final selectedAlbums = _selectedAlbums();
        final hasPinnedSelection = selectedAlbums.any(
          (album) => album.isPinned,
        );
        final allSelectedPinned =
            selectedAlbums.isNotEmpty &&
            selectedAlbums.every((album) => album.isPinned);
        final showTrashSelectionBar =
            ctrl.activeTab == MainNavTab.trash && _trashSelectionMode;
        final trashItems = ctrl.trashItems;

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            if (ctrl.isSearching) {
              _handleCornerBack(ctrl);
              return;
            }
            if (showTrashSelectionBar) {
              _exitTrashSelection();
              return;
            }
            if (ctrl.activeTab == MainNavTab.favourites && _favSelectionMode) {
              _exitFavSelection();
              return;
            }
            if (ctrl.activeTab == MainNavTab.explore && _exploreSelectionMode) {
              _exitExploreSelection();
              return;
            }
            if (_albumSelectionMode) {
              _closeAlbumSelection();
              return;
            }
            if (ctrl.activeTab == MainNavTab.albums &&
                ctrl.albumFilter != AlbumFilter.photoAlbums) {
              ctrl.setAlbumFilter(AlbumFilter.photoAlbums);
              showSolariumToast(context, 'Photo Albums', bottom: 112);
              return;
            }
            if (ctrl.activeTab != MainNavTab.albums) {
              ctrl.setActiveTab(MainNavTab.albums);
              showSolariumToast(context, 'Albums', bottom: 112);
              return;
            }
            final now = DateTime.now();
            if (_lastBackPress != null &&
                now.difference(_lastBackPress!) <= const Duration(seconds: 2)) {
              await SystemNavigator.pop();
              return;
            }
            _lastBackPress = now;
            showSolariumToast(context, 'Tap back again to exit', bottom: 112);
          },
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            backgroundColor: palette.background,
            body: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onLongPress: () {
                if (_isDraggingAlbum ||
                    _isAlbumDragSelecting ||
                    _isTrashDragSelecting ||
                    _isFavDragSelecting ||
                    _isExploreDragSelecting) {
                  return;
                }
                HapticFeedback.lightImpact();
                _openMoreOptions(ctrl, palette);
              },
              child: Stack(
                children: [
                  SafeArea(
                    bottom: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (ctrl.activeTab != MainNavTab.trash)
                          _buildTopBar(ctrl, palette),
                        Expanded(
                          child: switch (ctrl.activeTab) {
                            MainNavTab.albums => _buildAlbumsBody(
                              ctrl,
                              palette,
                              albums,
                            ),
                            MainNavTab.trash => _buildTrashBody(ctrl, palette),
                            MainNavTab.highlights => _buildHighlightsBody(
                              ctrl,
                              palette,
                            ),
                            MainNavTab.explore => _buildExploreBody(
                              ctrl,
                              palette,
                            ),
                            MainNavTab.favourites => _buildFavouritesBody(
                              ctrl,
                              palette,
                            ),
                            MainNavTab.vault => _buildVaultBody(ctrl, palette),
                          },
                        ),
                      ],
                    ),
                  ),
                  if (showTrashSelectionBar)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: MediaQuery.paddingOf(context).bottom + 14,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FloatingSelectionCountPill(
                            palette: palette,
                            selectedCount: _trashSelectedIds.length,
                            allSelected:
                                trashItems.isNotEmpty &&
                                _trashSelectedIds.length == trashItems.length,
                            onClose: _exitTrashSelection,
                            onToggleSelectAll: () =>
                                _toggleTrashSelectAll(trashItems),
                          ),
                          const SizedBox(height: 8),
                          TrashSelectionActionBar(
                            palette: palette,
                            onRestore: () async {
                              if (_trashSelectedIds.isEmpty) return;
                              final count = _trashSelectedIds.length;
                              await ctrl.restoreTrashItems(
                                Set<String>.from(_trashSelectedIds),
                              );
                              if (!mounted) return;
                              _exitTrashSelection();
                              showSolariumToast(
                                this.context,
                                'Restored $count item${count == 1 ? '' : 's'}',
                              );
                            },
                            onDeletePermanently: () async {
                              if (_trashSelectedIds.isEmpty) return;
                              final count = _trashSelectedIds.length;
                              final confirmed = await _confirmPermanentTrashDelete(
                                palette,
                                title:
                                    'Delete $count item${count == 1 ? '' : 's'} permanently?',
                                message: 'These items will be permanently removed and cannot be recovered.',
                              );
                              if (!confirmed || !mounted) return;
                              final ok = await ctrl.permanentlyDeleteTrashItems(
                                Set<String>.from(_trashSelectedIds),
                              );
                              if (!mounted) return;
                              if (!ok) {
                                showSolariumToast(
                                  this.context,
                                  'Could not delete selected items',
                                );
                                return;
                              }
                              _exitTrashSelection();
                              showSolariumToast(
                                this.context,
                                'Deleted $count item${count == 1 ? '' : 's'} permanently',
                              );
                            },
                          ),
                        ],
                      ),
                    )
                  else if (_albumSelectionMode)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: MediaQuery.paddingOf(context).bottom + 14,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FloatingSelectionCountPill(
                            palette: palette,
                            selectedCount: _selectedAlbumIds.length,
                            allSelected:
                                albums.isNotEmpty &&
                                _selectedAlbumIds.length == albums.length,
                            onClose: _closeAlbumSelection,
                            onToggleSelectAll: () =>
                                _toggleSelectAllAlbums(albums),
                          ),
                          const SizedBox(height: 8),
                          AlbumMultiSelectActionBar(
                            palette: palette,
                            enabled: _selectedAlbumIds.isNotEmpty,
                            showCover: _selectedAlbumIds.length == 1,
                            hasPinned: hasPinnedSelection,
                            allPinned: allSelectedPinned,
                            onCover: _setSelectedAlbumCover,
                            onRename: _renameSelectedAlbum,
                            onPin: () => _setSelectedAlbumsPinned(true),
                            onUnpin: () => _setSelectedAlbumsPinned(false),
                            onHide: () => _applyAlbumAction(
                              'Hidden selected album${_selectedAlbumIds.length == 1 ? '' : 's'}',
                              (album) => ctrl.hideAlbum(album.id),
                            ),
                            onExclude: () => _applyAlbumAction(
                              'Excluded selected album${_selectedAlbumIds.length == 1 ? '' : 's'}',
                              (album) => ctrl.excludeAlbum(album.id),
                            ),
                            onLock: () async {
                              final selected = _selectedAlbums();
                              if (selected.isEmpty) return;
                              final ok = await _authenticateForVaultLock(
                                ctrl,
                                palette,
                                title: 'Lock in Vault',
                                subtitle:
                                    'Verify your identity to move selected albums into Vault',
                              );
                              if (!ok || !mounted) return;
                              var lockedCount = 0;
                              for (final album in selected) {
                                if (await ctrl.lockAlbumInVault(album.id)) {
                                  lockedCount++;
                                }
                              }
                              _clearAlbumSelection();
                              _showAlbumToast(
                                lockedCount > 0
                                    ? 'Locked $lockedCount album${lockedCount == 1 ? '' : 's'} in Vault'
                                    : 'Could not lock selected albums in Vault',
                              );
                            },
                            onDelete: _deleteSelectedAlbums,
                          ),
                          const SizedBox(height: 8),
                          if (selectedGroups.isNotEmpty)
                            AlbumGroupSelectionActionBar(
                              palette: palette,
                              onRename: _renameSelectedAlbumGroup,
                              onUngroup: _ungroupSelectedAlbums,
                            ),
                          if (selectedGroups.isNotEmpty)
                            const SizedBox(height: 8),
                        ],
                      ),
                    )
                  else if (_exploreSelectionMode &&
                      ctrl.activeTab == MainNavTab.explore)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: MediaQuery.paddingOf(context).bottom + 14,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FloatingSelectionCountPill(
                            palette: palette,
                            selectedCount: _exploreSelectedIds.length,
                            allSelected:
                                ctrl.exploreMediaItems.isNotEmpty &&
                                _exploreSelectedIds.length ==
                                    ctrl.exploreMediaItems.length,
                            onClose: _exitExploreSelection,
                            onToggleSelectAll: () =>
                                _toggleExploreSelectAll(ctrl.exploreMediaItems),
                          ),
                          const SizedBox(height: 8),
                          AlbumSelectionActionBar(
                            palette: palette,
                            canRename: _exploreSelectedIds.length == 1,
                            onMove: () async {
                              if (_exploreSelectedIds.isEmpty) return;
                              final target = await showTargetAlbumPickerSheet(
                                context: this.context,
                                controller: ctrl,
                                palette: palette,
                                title:
                                    'Move ${_exploreSelectedIds.length} items to',
                              );
                              if (target == null || !mounted) return;
                              final grouped = _groupExploreIdsByAlbum(
                                ctrl.exploreMediaItems,
                              );
                              final count = _exploreSelectedIds.length;
                              for (final entry in grouped.entries) {
                                await ctrl.moveItemsToAlbum(
                                  entry.key,
                                  entry.value,
                                  target.id,
                                );
                              }
                              if (!mounted) return;
                              _exitExploreSelection();
                              _showAlbumToast(
                                'Moved $count item${count == 1 ? '' : 's'} to "${target.title}"',
                              );
                            },
                            onCopy: () async {
                              if (_exploreSelectedIds.isEmpty) return;
                              final target = await showTargetAlbumPickerSheet(
                                context: this.context,
                                controller: ctrl,
                                palette: palette,
                                title:
                                    'Copy ${_exploreSelectedIds.length} items to',
                              );
                              if (target == null || !mounted) return;
                              final grouped = _groupExploreIdsByAlbum(
                                ctrl.exploreMediaItems,
                              );
                              final count = _exploreSelectedIds.length;
                              for (final entry in grouped.entries) {
                                await ctrl.copyItemsToAlbum(
                                  entry.key,
                                  entry.value,
                                  target.id,
                                );
                              }
                              if (!mounted) return;
                              _exitExploreSelection();
                              _showAlbumToast(
                                'Copied $count item${count == 1 ? '' : 's'} to "${target.title}"',
                              );
                            },
                            onShare: () async {
                              final selected = ctrl.exploreMediaItems
                                  .where(
                                    (m) => _exploreSelectedIds.contains(m.id),
                                  )
                                  .toList();
                              if (selected.isEmpty) return;
                              await ctrl.shareItems(selected);
                              if (!mounted) return;
                              _exitExploreSelection();
                            },
                            onFavourite: () {
                              final selected = ctrl.exploreMediaItems
                                  .where(
                                    (m) => _exploreSelectedIds.contains(m.id),
                                  )
                                  .toList();
                              if (selected.isEmpty) return;
                              for (final item in selected) {
                                ctrl.toggleMediaFavorite(
                                  item.sourceAlbumId ?? '',
                                  item.id,
                                );
                              }
                              _exitExploreSelection();
                              _showAlbumToast(
                                'Updated favourites for ${selected.length} item${selected.length == 1 ? '' : 's'}',
                              );
                            },
                            onRename: () async {
                              if (_exploreSelectedIds.length != 1) return;
                              final id = _exploreSelectedIds.first;
                              final current = ctrl.exploreMediaItems.firstWhere(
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
                              ctrl.renameMediaItem(
                                current.sourceAlbumId ?? '',
                                id,
                                nextName,
                              );
                              if (!mounted) return;
                              _exitExploreSelection();
                              _showAlbumToast('Renamed to $nextName');
                            },
                            onRenameBatch: () async {
                              if (_exploreSelectedIds.length < 2) return;
                              final selected = ctrl.exploreMediaItems
                                  .where(
                                    (m) => _exploreSelectedIds.contains(m.id),
                                  )
                                  .toList();
                              final base = await showSolariumBatchRenameDialog(
                                context: this.context,
                                palette: palette,
                                selectedItems: selected,
                              );
                              if (base == null ||
                                  base.baseName.trim().isEmpty) {
                                return;
                              }
                              var renamedCount = 0;
                              var idx = base.startIndex;
                              for (final item in selected) {
                                final res = await ctrl.renameMediaItemsBatch(
                                  item.sourceAlbumId ?? '',
                                  [item.id],
                                  base.baseName,
                                  startIndex: idx,
                                );
                                renamedCount += res.renamedCount;
                                idx += 1;
                              }
                              if (!mounted) return;
                              _exitExploreSelection();
                              _showAlbumToast(
                                'Renamed $renamedCount item${renamedCount == 1 ? '' : 's'}',
                              );
                            },
                            onDelete: () async {
                              if (_exploreSelectedIds.isEmpty) return;
                              final count = _exploreSelectedIds.length;
                              if (!ctrl.settings.deleteInstantly) {
                                final confirmed = await _confirmPermanentTrashDelete(
                                  palette,
                                  title:
                                      'Delete $count item${count == 1 ? '' : 's'}?',
                                  message:
                                      'Selected items will be moved to Trash.',
                                );
                                if (!confirmed || !mounted) return;
                              }
                              final grouped = _groupExploreIdsByAlbum(
                                ctrl.exploreMediaItems,
                              );
                              var deletedAny = false;
                              for (final entry in grouped.entries) {
                                if (await ctrl.moveItemsToTrash(
                                  entry.key,
                                  entry.value,
                                )) {
                                  deletedAny = true;
                                }
                              }
                              if (!mounted) return;
                              _exitExploreSelection();
                              _showAlbumToast(
                                deletedAny
                                    ? 'Moved $count item${count == 1 ? '' : 's'} to Trash'
                                    : 'Could not delete selected items',
                              );
                            },
                          ),
                        ],
                      ),
                    )
                  else
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: MediaQuery.paddingOf(context).bottom + 12,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (ctrl.activeVideoItem != null &&
                              ctrl.activeVideoController != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: ActiveVideoMiniBar(
                                controller: ctrl,
                                palette: palette,
                                onOpen: _openActiveVideoViewer,
                              ),
                            ),
                          SolariumFloatingNavBar(
                            palette: palette,
                            activeTab: ctrl.activeTab,
                            visibleTabs: ctrl.settings.visibleNavTabs,
                            navigationOrder: ctrl.settings.navigationOrder,
                            onReorder: ctrl.setNavigationOrder,
                            isSearching: ctrl.isSearching,
                            onSelectTab: (tab) {
                              if (tab != MainNavTab.trash &&
                                  _trashSelectionMode) {
                                _exitTrashSelection();
                              }
                              ctrl.setActiveTab(tab);
                            },
                            onToggleSearch: () {
                              ctrl.toggleSearch();
                              if (!ctrl.isSearching) {
                                _searchDebounce?.cancel();
                                _searchController.clear();
                              } else if (ctrl.activeTab != MainNavTab.albums) {
                                ctrl.setActiveTab(MainNavTab.albums);
                              }
                              if (ctrl.isSearching) {
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  if (mounted) {
                                    _searchController.selection =
                                        TextSelection.collapsed(
                                          offset: _searchController.text.length,
                                        );
                                    _searchFocusNode.requestFocus();
                                  }
                                });
                              }
                            },
                            onOpenSettings: _openSettings,
                            onOpenSidebar: () =>
                                _openMoreOptions(ctrl, palette),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar(GalleryController ctrl, SolariumPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => ctrl.setActiveTab(MainNavTab.albums),
            child: const SolariumLogo(size: 38),
          ),
          const Spacer(),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => showSolariumFeaturesDialog(context, palette),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Image.asset(
                'asset/features_star.png',
                width: 34,
                height: 34,
                color: palette.textPrimary,
                filterQuality: FilterQuality.high,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlbumsBody(
    GalleryController ctrl,
    SolariumPalette palette,
    List<AlbumItem> albums,
  ) {
    final searchResults = ctrl.isSearching
        ? ctrl.performUniversalSearch()
        : null;
    final showUniversalMedia = ctrl.isSearching;

    return ExpressiveRefreshIndicator(
      key: _refreshKey,
      color: palette.accentSoftText,
      onRefresh: ctrl.loadDeviceMedia,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          _albumPointers[e.pointer] = e.position;
          _latestAlbums = albums;
          if (_albumPointers.length == 1 &&
              _albumSelectionMode &&
              ctrl.settings.omnidirectionalSelection &&
              !_isAlbumDragSelecting &&
              !_isDraggingAlbum) {
            final idx = hitTestSliverGridIndex(
              scrollViewKey: _albumsScrollViewKey,
              sliverGridKey: _albumsGridKey,
              scrollController: _albumsScrollController,
              globalPosition: e.position,
              crossAxisCount: ctrl.albumGridColumns,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 1.0,
              itemCount: _latestAlbums.length,
              horizontalPadding: 16,
            );
            if (idx != null) {
              _pendingAlbumDragPos = e.position;
              _pendingAlbumDragIdx = idx;
            }
          } else if (_albumPointers.length >= 2) {
            _pendingAlbumDragPos = null;
            _pendingAlbumDragIdx = null;
          }
          if (_albumPointers.length == 2) {
            final pts = _albumPointers.values.toList();
            _albumPinchStartDist = (pts[0] - pts[1]).distance;
            _albumPinchLastFocalPoint = Offset(
              (pts[0].dx + pts[1].dx) / 2,
              (pts[0].dy + pts[1].dy) / 2,
            );
            _albumPinchBase = ctrl.albumGridColumns.toDouble();
            _lastAlbumPinchColumn = ctrl.albumGridColumns;
            if (!_isAlbumPinching) setState(() => _isAlbumPinching = true);
          }
        },
        onPointerMove: (e) {
          if (!_albumPointers.containsKey(e.pointer)) return;
          _albumPointers[e.pointer] = e.position;
          if (_albumPointers.length == 1 &&
              !_isAlbumDragSelecting &&
              !_isDraggingAlbum &&
              _pendingAlbumDragPos != null &&
              _pendingAlbumDragIdx != null &&
              _albumSelectionMode) {
            if ((e.position - _pendingAlbumDragPos!).distance > 8) {
              final anchorIdx = _pendingAlbumDragIdx!;
              _pendingAlbumDragPos = null;
              _pendingAlbumDragIdx = null;
              if (anchorIdx >= 0 && anchorIdx < _latestAlbums.length) {
                final key = _albumSelectionKey(_latestAlbums[anchorIdx]);
                final shouldSelect = !_selectedAlbumIds.contains(key);
                HapticFeedback.lightImpact();
                setState(() {
                  _suppressNextAlbumTap = true;
                  _isAlbumDragSelecting = true;
                  _albumDragSelectValue = shouldSelect;
                  _albumDragAnchorIndex = anchorIdx;
                  _albumLastHoveredIndex = anchorIdx;
                  _albumPreDragSelected = Set<String>.from(_selectedAlbumIds);
                  _albumDragTouchedIds
                    ..clear()
                    ..add(key);
                  if (shouldSelect) {
                    _selectedAlbumIds.add(key);
                  } else {
                    _selectedAlbumIds.remove(key);
                  }
                });
                _updateAlbumDragSelection(
                  _latestAlbums,
                  ctrl.albumGridColumns,
                  e.position,
                  omnidirectionalTrail: ctrl.settings.omnidirectionalSelection,
                );
              }
              return;
            }
          }
          if (_albumPointers.length == 1 &&
              _isAlbumDragSelecting &&
              _albumSelectionMode) {
            _updateAlbumDragSelection(
              _latestAlbums,
              ctrl.albumGridColumns,
              e.position,
              omnidirectionalTrail: ctrl.settings.omnidirectionalSelection,
            );
            return;
          }
          if (_albumPointers.length == 2 &&
              _albumPinchStartDist != null &&
              _albumPinchStartDist! > 0) {
            final pts = _albumPointers.values.toList();
            final distance = (pts[0] - pts[1]).distance;
            if (distance <= 0) return;
            final focal = Offset(
              (pts[0].dx + pts[1].dx) / 2,
              (pts[0].dy + pts[1].dy) / 2,
            );
            final lastFocal = _albumPinchLastFocalPoint;
            if (lastFocal != null && _albumsScrollController.hasClients) {
              final nextOffset =
                  (_albumsScrollController.offset - (focal.dy - lastFocal.dy))
                      .clamp(
                        0.0,
                        _albumsScrollController.position.maxScrollExtent,
                      );
              if (nextOffset != _albumsScrollController.offset) {
                _albumsScrollController.jumpTo(nextOffset);
              }
            }
            _albumPinchLastFocalPoint = focal;
            final scale = distance / _albumPinchStartDist!;
            final next = (_albumPinchBase / scale).round().clamp(1, 10);
            if (next != _lastAlbumPinchColumn) {
              _lastAlbumPinchColumn = next;
              HapticFeedback.selectionClick();
            }
            ctrl.setAlbumGridColumns(next);
          }
        },
        onPointerUp: (e) {
          _albumPointers.remove(e.pointer);
          _pendingAlbumDragPos = null;
          _pendingAlbumDragIdx = null;
          if (_albumPointers.isEmpty && _isAlbumDragSelecting) {
            setState(() {
              _isAlbumDragSelecting = false;
              _albumDragAnchorIndex = null;
              _albumLastHoveredIndex = null;
              _albumDragTouchedIds.clear();
            });
          }
          if (_albumPointers.isEmpty && _suppressNextAlbumTap) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _suppressNextAlbumTap = false;
            });
          }
          if (_albumPointers.length == 2) {
            final pts = _albumPointers.values.toList();
            _albumPinchStartDist = (pts[0] - pts[1]).distance;
            _albumPinchLastFocalPoint = Offset(
              (pts[0].dx + pts[1].dx) / 2,
              (pts[0].dy + pts[1].dy) / 2,
            );
            _albumPinchBase = ctrl.albumGridColumns.toDouble();
          } else if (_albumPointers.length < 2) {
            _albumPinchStartDist = null;
            _albumPinchLastFocalPoint = null;
            if (_isAlbumPinching) setState(() => _isAlbumPinching = false);
          }
        },
        onPointerCancel: (e) {
          _albumPointers.remove(e.pointer);
          _pendingAlbumDragPos = null;
          _pendingAlbumDragIdx = null;
          if (_albumPointers.isEmpty && _isAlbumDragSelecting) {
            setState(() {
              _isAlbumDragSelecting = false;
              _albumDragAnchorIndex = null;
              _albumLastHoveredIndex = null;
              _albumDragTouchedIds.clear();
            });
          }
          if (_albumPointers.isEmpty && _suppressNextAlbumTap) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _suppressNextAlbumTap = false;
            });
          }
          if (_albumPointers.length < 2) {
            _albumPinchStartDist = null;
            _albumPinchLastFocalPoint = null;
            if (_isAlbumPinching) setState(() => _isAlbumPinching = false);
          }
        },
        child: GestureDetector(
          onLongPressStart: (d) => _onAlbumLongPressStart(
            albums,
            ctrl.albumGridColumns,
            d.globalPosition,
          ),
          onLongPressMoveUpdate: (d) => _onAlbumLongPressMove(
            albums,
            ctrl.albumGridColumns,
            d.globalPosition,
          ),
          onLongPressEnd: (_) => _onAlbumLongPressEnd(),
          onLongPressCancel: _onAlbumLongPressEnd,
          child: CustomScrollView(
            key: _albumsScrollViewKey,
            physics:
                (_isAlbumPinching ||
                    _isAlbumDragSelecting ||
                    (_albumSelectionMode &&
                        ctrl.settings.omnidirectionalSelection))
                ? const NeverScrollableScrollPhysics()
                : const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
            controller: _albumsScrollController,
            cacheExtent: 600,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    SolariumStrings.tr('albums'),
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontSize: 21,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${albums.length}',
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          _HeaderActionChip(
                            palette: palette,
                            label: ctrl.sortModeLabel,
                            borderRadius: const BorderRadius.horizontal(
                              left: Radius.circular(18),
                              right: Radius.circular(6),
                            ),
                            onTap: ctrl.cycleSortMode,
                          ),
                          const SizedBox(width: 3),
                          _HeaderIconChip(
                            palette: palette,
                            icon: ctrl.sortAscending
                                ? Icons.arrow_upward_rounded
                                : Icons.arrow_downward_rounded,
                            borderRadius: BorderRadius.circular(6),
                            onTap: ctrl.toggleSortDirection,
                          ),
                          const SizedBox(width: 3),
                          _HeaderIconChip(
                            palette: palette,
                            icon: Icons.grid_view_rounded,
                            borderRadius: BorderRadius.circular(6),
                            onTap: () =>
                                _showAlbumGridColumnsSheet(ctrl, palette),
                          ),
                          const SizedBox(width: 3),
                          _HeaderIconChip(
                            palette: palette,
                            icon: Icons.add_rounded,
                            isAccent: true,
                            borderRadius: const BorderRadius.horizontal(
                              left: Radius.circular(6),
                              right: Radius.circular(18),
                            ),
                            onTap: () => _showCreateAlbumDialog(palette),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: _FilterPill(
                              label: SolariumStrings.tr('all'),
                              selected: ctrl.albumFilter == AlbumFilter.all,
                              palette: palette,
                              onTap: () => ctrl.setAlbumFilter(AlbumFilter.all),
                            ),
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            child: _FilterPill(
                              label: SolariumStrings.tr('photo_albums'),
                              selected:
                                  ctrl.albumFilter == AlbumFilter.photoAlbums,
                              palette: palette,
                              onTap: () =>
                                  ctrl.setAlbumFilter(AlbumFilter.photoAlbums),
                            ),
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            child: _FilterPill(
                              label: SolariumStrings.tr('video_albums'),
                              selected:
                                  ctrl.albumFilter == AlbumFilter.videoAlbums,
                              palette: palette,
                              onTap: () =>
                                  ctrl.setAlbumFilter(AlbumFilter.videoAlbums),
                            ),
                          ),
                        ],
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutCubic,
                        child: ctrl.isSearching
                            ? Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Container(
                                  key: const ValueKey('album-search'),
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: palette.pill,
                                    borderRadius: BorderRadius.circular(22),
                                  ),
                                  child: _NoRevealOnScroll(
                                    child: TextField(
                                      key: const ValueKey(
                                        'albums-search-field',
                                      ),
                                      controller: _searchController,
                                      focusNode: _searchFocusNode,
                                      textAlign: TextAlign.start,
                                      textAlignVertical:
                                          TextAlignVertical.center,
                                      textInputAction: TextInputAction.search,
                                      autocorrect: false,
                                      enableSuggestions: false,
                                      onChanged: (value) =>
                                          _onAlbumsSearchChanged(ctrl, value),
                                      onSubmitted: (value) {
                                        _searchDebounce?.cancel();
                                        ctrl.updateSearchQuery(value);
                                      },
                                      style: TextStyle(
                                        color: palette.textPrimary,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                      decoration: InputDecoration(
                                        hintText: SolariumStrings.tr(
                                          'search_albums_hint',
                                        ),
                                        hintStyle: TextStyle(
                                          color: palette.textSecondary,
                                          fontWeight: FontWeight.w500,
                                        ),
                                        prefixIcon: Icon(
                                          Icons.search_rounded,
                                          color: palette.textSecondary,
                                          size: 20,
                                        ),
                                        prefixIconConstraints:
                                            const BoxConstraints(
                                              minWidth: 44,
                                              minHeight: 44,
                                            ),
                                        suffixIcon:
                                            ValueListenableBuilder<
                                              TextEditingValue
                                            >(
                                              valueListenable:
                                                  _searchController,
                                              builder: (context, value, _) =>
                                                  value.text.isNotEmpty
                                                  ? IconButton(
                                                      icon: Icon(
                                                        Icons.clear_rounded,
                                                        color: palette
                                                            .textSecondary,
                                                        size: 18,
                                                      ),
                                                      onPressed: () {
                                                        _searchDebounce
                                                            ?.cancel();
                                                        _searchController
                                                            .clear();
                                                        ctrl.updateSearchQuery(
                                                          '',
                                                        );
                                                      },
                                                    )
                                                  : const SizedBox.shrink(),
                                            ),
                                        suffixIconConstraints:
                                            const BoxConstraints(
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
                              )
                            : const SizedBox.shrink(),
                      ),
                      if (ctrl.isSearching) ...[
                        const SizedBox(height: 10),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final entry in [
                                (
                                  UniversalSearchType.all,
                                  SolariumStrings.tr('all'),
                                ),
                                (UniversalSearchType.folders, SolariumStrings.tx('Folders')),
                                (UniversalSearchType.images, SolariumStrings.tx('Images')),
                                (
                                  UniversalSearchType.videos,
                                  SolariumStrings.tr('videos'),
                                ),
                                (UniversalSearchType.gifs, SolariumStrings.tx('GIFs')),
                                (
                                  UniversalSearchType.screenshots,
                                  SolariumStrings.tr('screenshots'),
                                ),
                              ]) ...[
                                _FilterPill(
                                  label: entry.$2,
                                  selected: ctrl.searchType == entry.$1,
                                  palette: palette,
                                  onTap: () => ctrl.setSearchType(entry.$1),
                                ),
                                const SizedBox(width: 6),
                              ],
                            ],
                          ),
                        ),
                      ],
                      if (_isDraggingAlbum) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: palette.accentIconBg,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: palette.accent),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.folder_copy_outlined,
                                size: 15,
                                color: palette.accentSoftText,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Drop on center to group · Drop on edge to reorder',
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (ctrl.isLimitedAccess) ...[
                        const SizedBox(height: 10),
                        GestureDetector(
                          onTap: ctrl.requestMoreLimitedPhotos,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: palette.accentIconBg,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: palette.border),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.photo_library_outlined,
                                  size: 16,
                                  color: palette.accentSoftText,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Limited media access · Tap to select more',
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: palette.textSecondary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
              if (showUniversalMedia && searchResults != null) ...[
                if (searchResults.albums.isEmpty &&
                    searchResults.mediaItems.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 90),
                        child: Text(
                          SolariumStrings.tx('No matching folders or media found'),
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  )
                else ...[
                  if (searchResults.albums.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Text(
                          'Folders (${searchResults.albums.length})',
                          style: TextStyle(
                            color: palette.accentSoftText,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      sliver: SliverGrid(
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final album = searchResults.albums[index];
                          return _AlbumGridTile(
                            key: ValueKey('album_search_${album.id}'),
                            album: album,
                            columns: ctrl.albumGridColumns,
                            onTap: () => _openAlbum(album),
                          );
                        }, childCount: searchResults.albums.length),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: ctrl.albumGridColumns,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio: 1.0,
                        ),
                      ),
                    ),
                  ],
                  if (searchResults.mediaItems.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Text(
                          'Media (${searchResults.mediaItems.length}${searchResults.mediaTruncated ? '+' : ''})',
                          style: TextStyle(
                            color: palette.accentSoftText,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(0, 0, 0, 110),
                      sliver: SliverGrid(
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final item = searchResults.mediaItems[index];
                          final searchCols =
                              ctrl.settings.gridColumns.clamp(1, 32);
                          final thumbSize = searchCols >= 6
                              ? 240
                              : (searchCols >= 4 ? 360 : 540);
                          return GestureDetector(
                            onTap: () => _openMediaViewer(
                              searchResults.mediaItems,
                              index,
                              'Search Results',
                            ),
                            child: MediaArtworkTile(
                              item: item,
                              borderRadius: 0,
                              showBadges: true,
                              thumbnailSize: thumbSize,
                            ),
                          );
                        }, childCount: searchResults.mediaItems.length),
                        gridDelegate:
                            SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount:
                                  ctrl.settings.gridColumns.clamp(1, 32),
                              crossAxisSpacing: 1.5,
                              mainAxisSpacing: 1.5,
                              childAspectRatio: 1.0,
                            ),
                      ),
                    ),
                  ] else
                    const SliverToBoxAdapter(child: SizedBox(height: 100)),
                ],
              ] else if (ctrl.loadStatus == MediaLoadStatus.loading &&
                  albums.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IgnorePointer(
                            child: SolariumExpressiveLoader(
                              color: palette.textPrimary,
                              containerColor: palette.textSecondary.withValues(
                                alpha: 0.10,
                              ),
                              contained: true,
                              size: 64,
                              config: const SolariumLoaderConfig(
                                showTrackRing: true,
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),
                          Text(
                            'Analysing my files...',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Scanning folders & media library',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (ctrl.loadStatus == MediaLoadStatus.permissionDenied)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(28, 0, 28, 96),
                      child: Container(
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          color: palette.card,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: palette.border),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: palette.accentIconBg,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Icon(
                                Icons.photo_library_outlined,
                                color: palette.accentSoftText,
                                size: 26,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              SolariumStrings.tx('Media access required'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Allow Solarium Gallery to access your device photos, videos, and albums.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 18),
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: palette.accentPill,
                                    foregroundColor: palette.accentPillText,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                  ),
                                  onPressed: () => ctrl.loadDeviceMedia(
                                    forcePermissionPrompt: true,
                                  ),
                                  child: Text(
                                    SolariumStrings.tx('Grant access'),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: palette.textPrimary,
                                    side: BorderSide(color: palette.border),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                  ),
                                  onPressed: ctrl.openPermissionSettings,
                                  child: const Text(
                                    'Settings',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              else if (albums.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 90),
                      child: Text(
                        ctrl.loadError != null
                            ? 'Unable to load device media'
                            : SolariumStrings.tr('no_albums'),
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
                  sliver: SliverGrid(
                    key: _albumsGridKey,
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final album = albums[index];
                        return KeyedSubtree(
                          key: ValueKey(album.id),
                          child: _DraggableAlbumGridTile(
                            album: album,
                            columns: ctrl.albumGridColumns,
                            palette: palette,
                            selected: _selectedAlbumIds.contains(
                              _albumSelectionKey(album),
                            ),
                            onTap: () => _openAlbum(album),
                            onLongPress: () => _toggleAlbumSelection(album),
                            onDragStarted: () {
                              HapticFeedback.lightImpact();
                              setState(() => _isDraggingAlbum = true);
                            },
                            onDragEnded: () {
                              if (mounted) {
                                setState(() => _isDraggingAlbum = false);
                              }
                            },
                            onReorderOnto: (draggedId, zone) {
                              HapticFeedback.lightImpact();
                              final edge = switch (zone) {
                                _AlbumDropZone.reorderLeft => 'left',
                                _AlbumDropZone.reorderRight => 'right',
                                _AlbumDropZone.reorderTop => 'top',
                                _AlbumDropZone.reorderBottom => 'bottom',
                                _ => 'left',
                              };
                              ctrl.reorderAlbumById(
                                draggedId,
                                album.id,
                                edge: edge,
                                insertAfter:
                                    zone == _AlbumDropZone.reorderRight ||
                                    zone == _AlbumDropZone.reorderBottom,
                                gridColumns: ctrl.albumGridColumns,
                              );
                            },
                            onGroupOnto: (draggedId) {
                              HapticFeedback.mediumImpact();
                              ctrl.groupAlbums(draggedId, album.id);
                              showSolariumToast(
                                context,
                                album.isGroup
                                    ? 'Added to ${album.title}'
                                    : 'Created "${album.title} Group"',
                              );
                            },
                          ),
                        );
                      },
                      childCount: albums.length,
                      addAutomaticKeepAlives: true,
                    ),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: ctrl.albumGridColumns,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                      childAspectRatio: 1.0,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _onTrashPointerDown(PointerDownEvent event) {
    _trashPinchPointers[event.pointer] = event.position;
    if (_trashPinchPointers.length == 1 &&
        _trashSelectionMode &&
        widget.controller.settings.omnidirectionalSelection &&
        !_isTrashDragSelecting) {
      final idx = hitTestSliverGridIndex(
        scrollViewKey: _trashScrollViewKey,
        sliverGridKey: _trashGridKey,
        scrollController: _trashScrollController,
        globalPosition: event.position,
        crossAxisCount: _trashGridColumns,
        crossAxisSpacing: 4,
        mainAxisSpacing: 4,
        childAspectRatio: 1.0,
        itemCount: _latestTrashItems.length,
        horizontalPadding: 14,
      );
      if (idx != null) {
        _pendingTrashOmnidirPos = event.position;
        _pendingTrashOmnidirIdx = idx;
      }
    } else if (_trashPinchPointers.length >= 2) {
      _pendingTrashOmnidirPos = null;
      _pendingTrashOmnidirIdx = null;
    }
    if (_trashPinchPointers.length == 2) {
      final pts = _trashPinchPointers.values.toList();
      _trashPinchStartDistance = (pts[0] - pts[1]).distance;
      _trashPinchLastFocalPoint = Offset(
        (pts[0].dx + pts[1].dx) / 2,
        (pts[0].dy + pts[1].dy) / 2,
      );
      _trashPinchBaseColumns = _trashGridColumns;
      if (!_isTrashPinching) setState(() => _isTrashPinching = true);
    }
  }

  void _onTrashPointerMove(PointerMoveEvent event) {
    if (!_trashPinchPointers.containsKey(event.pointer)) return;
    _trashPinchPointers[event.pointer] = event.position;
    if (_trashPinchPointers.length == 1 &&
        !_isTrashDragSelecting &&
        _pendingTrashOmnidirPos != null &&
        _pendingTrashOmnidirIdx != null &&
        _trashSelectionMode &&
        widget.controller.settings.omnidirectionalSelection) {
      if ((event.position - _pendingTrashOmnidirPos!).distance > 8) {
        final anchorIdx = _pendingTrashOmnidirIdx!;
        _pendingTrashOmnidirPos = null;
        _pendingTrashOmnidirIdx = null;
        if (anchorIdx >= 0 && anchorIdx < _latestTrashItems.length) {
          final item = _latestTrashItems[anchorIdx];
          final shouldSelect = !_trashSelectedIds.contains(item.id);
          HapticFeedback.lightImpact();
          setState(() {
            _suppressNextTrashTap = true;
            _isTrashDragSelecting = true;
            _trashDragSelectValue = shouldSelect;
            _trashDragAnchorIndex = anchorIdx;
            _trashLastHoveredIndex = anchorIdx;
            _trashPreDragSelected = Set<String>.from(_trashSelectedIds);
            _trashDragTouchedIds
              ..clear()
              ..add(item.id);
            if (shouldSelect) {
              _trashSelectedIds.add(item.id);
            } else {
              _trashSelectedIds.remove(item.id);
            }
          });
          _trashDragGlobalPos = event.position;
          _updateTrashDragSelection(
            _latestTrashItems,
            event.position,
            omnidirectionalTrail: true,
          );
          _updateTrashAutoScroll(_latestTrashItems, event.position);
        }
        return;
      }
    }
    if (_trashPinchPointers.length == 1 && _isTrashDragSelecting) {
      _trashDragGlobalPos = event.position;
      _updateTrashDragSelection(
        _latestTrashItems,
        event.position,
        omnidirectionalTrail:
            widget.controller.settings.omnidirectionalSelection,
      );
      _updateTrashAutoScroll(_latestTrashItems, event.position);
      return;
    }
    if (_trashPinchPointers.length < 2 || _trashPinchStartDistance == null) {
      return;
    }
    final pts = _trashPinchPointers.values.toList();
    final distance = (pts[0] - pts[1]).distance;
    if (distance <= 0 || _trashPinchStartDistance! <= 0) return;
    final focal = Offset(
      (pts[0].dx + pts[1].dx) / 2,
      (pts[0].dy + pts[1].dy) / 2,
    );
    final lastFocal = _trashPinchLastFocalPoint;
    if (lastFocal != null && _trashScrollController.hasClients) {
      final nextOffset =
          (_trashScrollController.offset - (focal.dy - lastFocal.dy)).clamp(
            0.0,
            _trashScrollController.position.maxScrollExtent,
          );
      if (nextOffset != _trashScrollController.offset) {
        _trashScrollController.jumpTo(nextOffset);
      }
    }
    _trashPinchLastFocalPoint = focal;
    final scale = distance / _trashPinchStartDistance!;
    final next = (_trashPinchBaseColumns / scale).round().clamp(2, 10);
    if (next != _trashGridColumns) {
      HapticFeedback.selectionClick();
      setState(() => _trashGridColumns = next);
      widget.controller.setGridColumns(next);
    }
  }

  void _onTrashPointerUp(PointerEvent event) {
    _trashPinchPointers.remove(event.pointer);
    _pendingTrashOmnidirPos = null;
    _pendingTrashOmnidirIdx = null;
    if (_trashPinchPointers.isEmpty && _isTrashDragSelecting) {
      _onTrashLongPressEnd();
    }
    if (_trashPinchPointers.isEmpty && _suppressNextTrashTap) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _suppressNextTrashTap = false;
      });
    }
    if (_trashPinchPointers.length == 2) {
      final pts = _trashPinchPointers.values.toList();
      _trashPinchStartDistance = (pts[0] - pts[1]).distance;
      _trashPinchLastFocalPoint = Offset(
        (pts[0].dx + pts[1].dx) / 2,
        (pts[0].dy + pts[1].dy) / 2,
      );
      _trashPinchBaseColumns = _trashGridColumns;
    } else if (_trashPinchPointers.length < 2) {
      _trashPinchStartDistance = null;
      _trashPinchLastFocalPoint = null;
      if (_isTrashPinching) setState(() => _isTrashPinching = false);
    }
  }

  Widget _buildTrashBody(GalleryController ctrl, SolariumPalette palette) {
    final allItems = ctrl.trashItems;
    final groups = ctrl.trashAlbumGroups;
    final items = ctrl.looseTrashItems;
    _latestTrashItems = items;
    final allSelected =
        items.isNotEmpty && _trashSelectedIds.length == items.length;
    final isEmpty = allItems.isEmpty && groups.isEmpty;

    return Listener(
      onPointerDown: _onTrashPointerDown,
      onPointerMove: _onTrashPointerMove,
      onPointerUp: _onTrashPointerUp,
      onPointerCancel: _onTrashPointerUp,
      child: GestureDetector(
        onLongPressStart: (d) =>
            _onTrashLongPressStart(items, d.globalPosition),
        onLongPressMoveUpdate: (d) =>
            _onTrashLongPressMove(items, d.globalPosition),
        onLongPressEnd: (_) => _onTrashLongPressEnd(),
        onLongPressCancel: _onTrashLongPressEnd,
        child: CustomScrollView(
          key: _trashScrollViewKey,
          controller: _trashScrollController,
          physics:
              (_isTrashPinching ||
                  _isTrashDragSelecting ||
                  (_trashSelectionMode &&
                      ctrl.settings.omnidirectionalSelection))
              ? const NeverScrollableScrollPhysics()
              : const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
          cacheExtent: 1200,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                child: Row(
                  children: [
                    Material(
                      color: palette.elevated,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () {
                          if (_trashSelectionMode) {
                            _exitTrashSelection();
                          } else {
                            ctrl.setActiveTab(MainNavTab.albums);
                          }
                        },
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: Icon(
                            Icons.arrow_back_rounded,
                            color: palette.textPrimary,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Trash',
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            isEmpty
                                ? (ctrl.settings.trashAutoDelete ==
                                          TrashAutoDeleteOption.off
                                      ? 'Auto-deletes manually'
                                      : 'Auto-deletes after ${ctrl.settings.trashAutoDelete.name.replaceAll('days', '')} days')
                                : groups.isNotEmpty
                                ? '${groups.length} deleted ${groups.length == 1 ? 'album' : 'albums'} · ${allItems.length} ${allItems.length == 1 ? 'item' : 'items'}'
                                : '${allItems.length} items · Hold & drag to select',
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!isEmpty)
                      PopupMenuButton<String>(
                        color: palette.elevated,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                          side: BorderSide(color: palette.border),
                        ),
                        onSelected: (value) async {
                          if (value == 'select_all') {
                            setState(() {
                              _trashSelectionMode = true;
                              _trashSelectedIds
                                ..clear()
                                ..addAll(items.map((m) => m.id));
                            });
                          } else if (value == 'deselect') {
                            _exitTrashSelection();
                          } else if (value == 'restore_all') {
                            await ctrl.restoreTrashItems(
                              items.map((m) => m.id).toSet(),
                            );
                            _exitTrashSelection();
                            if (mounted) {
                              showSolariumToast(context, 'Restored all items');
                            }
                          } else if (value == 'empty') {
                            final confirmed = await _confirmPermanentTrashDelete(
                              palette,
                              title: 'Empty Trash permanently?',
                              message:
                                  'All ${items.length} items in Trash will be permanently deleted and cannot be recovered.',
                            );
                            if (!confirmed || !mounted) return;
                            final ok = await ctrl.emptyTrash();
                            _exitTrashSelection();
                            if (mounted) {
                              showSolariumToast(
                                context,
                                ok
                                    ? 'Trash emptied permanently'
                                    : 'Could not empty Trash',
                              );
                            }
                          }
                        },
                        itemBuilder: (_) => [
                          if (!allSelected)
                            PopupMenuItem(
                              value: 'select_all',
                              child: Text(
                                'Select all',
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          if (_trashSelectedIds.isNotEmpty)
                            PopupMenuItem(
                              value: 'deselect',
                              child: Text(
                                'Deselect',
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          PopupMenuItem(
                            value: 'restore_all',
                            child: Text(
                              'Restore all',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'empty',
                            child: Text(
                              'Delete all permanently',
                              style: TextStyle(
                                color: Color(0xFFFF8A80),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: palette.elevated,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.more_vert_rounded,
                            color: palette.textPrimary,
                            size: 20,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 100),
                    child: Text(
                      'Trash is empty',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              )
            else ...[
              if (groups.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Text(
                      'DELETED ALBUMS',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    14,
                    0,
                    14,
                    items.isEmpty ? 150 : 18,
                  ),
                  sliver: SliverList.separated(
                    itemCount: groups.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final group = groups[index];
                      final groupItems = ctrl.trashItemsForGroup(
                        group.trashBatchId,
                      );
                      final displayCount = groupItems.isNotEmpty
                          ? groupItems.length
                          : group.itemCount;
                      final coverItem =
                          groupItems.isNotEmpty ? groupItems.first : null;
                      return Material(
                        color: palette.elevated,
                        borderRadius: BorderRadius.circular(18),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => _TrashedAlbumDetailScreen(
                                  controller: ctrl,
                                  palette: palette,
                                  group: group,
                                ),
                              ),
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: SizedBox(
                                    width: 58,
                                    height: 58,
                                    child: coverItem != null
                                        ? MediaArtworkTile(
                                            item: coverItem,
                                            showBadges: false,
                                            thumbnailSize: 220,
                                          )
                                        : Container(
                                            color: palette.background,
                                            child: Icon(
                                              Icons.folder_delete_outlined,
                                              color: palette.textSecondary,
                                              size: 26,
                                            ),
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        group.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: palette.textPrimary,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '$displayCount ${displayCount == 1 ? 'item' : 'items'} · ${group.displaySize}',
                                        style: TextStyle(
                                          color: palette.textSecondary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Restore album',
                                  onPressed: () async {
                                    final ok = await ctrl
                                        .restoreTrashAlbumGroup(
                                          group.trashBatchId,
                                        );
                                    if (!context.mounted) return;
                                    showSolariumToast(
                                      context,
                                      ok
                                          ? 'Restored "${group.title}"'
                                          : 'Could not restore "${group.title}"',
                                    );
                                  },
                                  icon: Icon(
                                    Icons.restore_rounded,
                                    color: palette.accentSoftText,
                                    size: 22,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Delete permanently',
                                  onPressed: () async {
                                    final confirmed =
                                        await _confirmPermanentTrashDelete(
                                          palette,
                                          title:
                                              'Delete "${group.title}" permanently?',
                                          message:
                                              '$displayCount ${displayCount == 1 ? 'item' : 'items'} · ${group.displaySize}\n\nThis cannot be undone.',
                                          confirmLabel: 'Delete permanently',
                                        );
                                    if (!confirmed || !mounted) return;
                                    final ok = await ctrl
                                        .permanentlyDeleteTrashAlbumGroup(
                                          group.trashBatchId,
                                        );
                                    if (!context.mounted) return;
                                    showSolariumToast(
                                      context,
                                      ok
                                          ? 'Deleted "${group.title}" permanently'
                                          : 'Could not delete "${group.title}"',
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.delete_forever_outlined,
                                    color: Color(0xFFFF8A80),
                                    size: 22,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
              if (items.isNotEmpty) ...[
                if (groups.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: Text(
                        'DELETED ITEMS',
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(0, 0, 0, 150),
                  sliver: SliverGrid(
                    key: _trashGridKey,
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final item = items[index];
                      final isSelected = _trashSelectedIds.contains(item.id);
                      final trashCols = ctrl.settings.gridColumns.clamp(1, 32);
                      return GestureDetector(
                        onTap: () {
                          if (_suppressNextTrashTap) {
                            _suppressNextTrashTap = false;
                            return;
                          }
                          if (_trashSelectionMode) {
                            HapticFeedback.lightImpact();
                            setState(() {
                              if (isSelected) {
                                _trashSelectedIds.remove(item.id);
                              } else {
                                _trashSelectedIds.add(item.id);
                              }
                            });
                          } else {
                            _openMediaViewer(items, index, 'Trash');
                          }
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            MediaArtworkTile(
                              item: item,
                              showBadges: true,
                              thumbnailSize: trashCols >= 6
                                  ? 240
                                  : (trashCols >= 4 ? 360 : 540),
                            ),
                            if (_trashSelectionMode)
                              IgnorePointer(
                                child: SelectionTileOverlay(
                                  isSelected: isSelected,
                                  palette: palette,
                                ),
                              ),
                          ],
                        ),
                      );
                    }, childCount: items.length),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: ctrl.settings.gridColumns.clamp(1, 32),
                      crossAxisSpacing: 1.5,
                      mainAxisSpacing: 1.5,
                      childAspectRatio: 1.0,
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFavouritesBody(GalleryController ctrl, SolariumPalette palette) {
    final favs = ctrl.favoriteMediaItems;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                SolariumStrings.tr('favourites'),
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${favs.length}',
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: favs.isEmpty
                ? Center(
                    child: Text(
                      SolariumStrings.tx('No favourite media yet'),
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : Listener(
                    onPointerDown: (e) {
                      _favPointers[e.pointer] = e.position;
                      _latestFavItems = favs;
                      if (_favPointers.length == 1 &&
                          _favSelectionMode &&
                          ctrl.settings.omnidirectionalSelection &&
                          !_isFavDragSelecting) {
                        final idx = hitTestSliverGridIndex(
                          scrollViewKey: _favScrollViewKey,
                          sliverGridKey: _favGridKey,
                          scrollController: _favScrollController,
                          globalPosition: e.position,
                          crossAxisCount: _favGridColumns,
                          crossAxisSpacing: 4,
                          mainAxisSpacing: 4,
                          childAspectRatio: 1.0,
                          itemCount: _latestFavItems.length,
                        );
                        if (idx != null) {
                          _pendingFavOmnidirPos = e.position;
                          _pendingFavOmnidirIdx = idx;
                        }
                      } else if (_favPointers.length >= 2) {
                        _pendingFavOmnidirPos = null;
                        _pendingFavOmnidirIdx = null;
                      }
                      if (_favPointers.length == 2) {
                        final pts = _favPointers.values.toList();
                        _favPinchStartDist = (pts[0] - pts[1]).distance;
                        _favPinchLastFocalPoint = Offset(
                          (pts[0].dx + pts[1].dx) / 2,
                          (pts[0].dy + pts[1].dy) / 2,
                        );
                        _favPinchBaseColumns = _favGridColumns;
                        if (!_isFavPinching) {
                          setState(() => _isFavPinching = true);
                        }
                      }
                    },
                    onPointerMove: (e) {
                      if (!_favPointers.containsKey(e.pointer)) return;
                      _favPointers[e.pointer] = e.position;
                      if (_favPointers.length == 1 &&
                          !_isFavDragSelecting &&
                          _pendingFavOmnidirPos != null &&
                          _pendingFavOmnidirIdx != null &&
                          _favSelectionMode &&
                          ctrl.settings.omnidirectionalSelection) {
                        if ((e.position - _pendingFavOmnidirPos!).distance >
                            8) {
                          final anchorIdx = _pendingFavOmnidirIdx!;
                          _pendingFavOmnidirPos = null;
                          _pendingFavOmnidirIdx = null;
                          if (anchorIdx >= 0 &&
                              anchorIdx < _latestFavItems.length) {
                            final item = _latestFavItems[anchorIdx];
                            final shouldSelect = !_favSelectedIds.contains(
                              item.id,
                            );
                            HapticFeedback.lightImpact();
                            setState(() {
                              _suppressNextFavTap = true;
                              _isFavDragSelecting = true;
                              _favDragSelectValue = shouldSelect;
                              _favDragAnchorIndex = anchorIdx;
                              _favLastHoveredIndex = anchorIdx;
                              _favPreDragSelected = Set<String>.from(
                                _favSelectedIds,
                              );
                              _favDragTouchedIds
                                ..clear()
                                ..add(item.id);
                              if (shouldSelect) {
                                _favSelectedIds.add(item.id);
                              } else {
                                _favSelectedIds.remove(item.id);
                              }
                            });
                            _updateFavDragSelection(
                              _latestFavItems,
                              e.position,
                              omnidirectionalTrail: true,
                            );
                          }
                          return;
                        }
                      }
                      if (_favPointers.length == 1 && _isFavDragSelecting) {
                        _updateFavDragSelection(
                          _latestFavItems,
                          e.position,
                          omnidirectionalTrail:
                              ctrl.settings.omnidirectionalSelection,
                        );
                        return;
                      }
                      if (_favPointers.length == 2 &&
                          _favPinchStartDist != null &&
                          _favPinchStartDist! > 0) {
                        final pts = _favPointers.values.toList();
                        final distance = (pts[0] - pts[1]).distance;
                        if (distance <= 0) return;
                        final focal = Offset(
                          (pts[0].dx + pts[1].dx) / 2,
                          (pts[0].dy + pts[1].dy) / 2,
                        );
                        final lastFocal = _favPinchLastFocalPoint;
                        if (lastFocal != null &&
                            _favScrollController.hasClients) {
                          final nextOffset =
                              (_favScrollController.offset -
                                      (focal.dy - lastFocal.dy))
                                  .clamp(
                                    0.0,
                                    _favScrollController
                                        .position
                                        .maxScrollExtent,
                                  );
                          if (nextOffset != _favScrollController.offset) {
                            _favScrollController.jumpTo(nextOffset);
                          }
                        }
                        _favPinchLastFocalPoint = focal;
                        final scale = distance / _favPinchStartDist!;
                        final next = (_favPinchBaseColumns / scale)
                            .round()
                            .clamp(2, 10);
                        if (next != _favGridColumns) {
                          HapticFeedback.selectionClick();
                          setState(() => _favGridColumns = next);
                        }
                      }
                    },
                    onPointerUp: (e) {
                      _favPointers.remove(e.pointer);
                      _pendingFavOmnidirPos = null;
                      _pendingFavOmnidirIdx = null;
                      if (_favPointers.isEmpty && _isFavDragSelecting) {
                        _onFavLongPressEnd();
                      }
                      if (_favPointers.isEmpty && _suppressNextFavTap) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          _suppressNextFavTap = false;
                        });
                      }
                      if (_favPointers.length == 2) {
                        final pts = _favPointers.values.toList();
                        _favPinchStartDist = (pts[0] - pts[1]).distance;
                        _favPinchLastFocalPoint = Offset(
                          (pts[0].dx + pts[1].dx) / 2,
                          (pts[0].dy + pts[1].dy) / 2,
                        );
                        _favPinchBaseColumns = _favGridColumns;
                      } else if (_favPointers.length < 2) {
                        _favPinchStartDist = null;
                        _favPinchLastFocalPoint = null;
                        if (_isFavPinching) {
                          setState(() => _isFavPinching = false);
                        }
                      }
                    },
                    onPointerCancel: (e) {
                      _favPointers.remove(e.pointer);
                      _pendingFavOmnidirPos = null;
                      _pendingFavOmnidirIdx = null;
                      if (_favPointers.isEmpty && _isFavDragSelecting) {
                        _onFavLongPressEnd();
                      }
                      if (_favPointers.isEmpty && _suppressNextFavTap) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          _suppressNextFavTap = false;
                        });
                      }
                      if (_favPointers.length < 2) {
                        _favPinchStartDist = null;
                        _favPinchLastFocalPoint = null;
                        if (_isFavPinching) {
                          setState(() => _isFavPinching = false);
                        }
                      }
                    },
                    child: GestureDetector(
                      onLongPressStart: (d) =>
                          _onFavLongPressStart(favs, d.globalPosition),
                      onLongPressMoveUpdate: (d) =>
                          _onFavLongPressMove(favs, d.globalPosition),
                      onLongPressEnd: (_) => _onFavLongPressEnd(),
                      onLongPressCancel: _onFavLongPressEnd,
                      child: CustomScrollView(
                        key: _favScrollViewKey,
                        controller: _favScrollController,
                        physics:
                            (_isFavPinching ||
                                _isFavDragSelecting ||
                                (_favSelectionMode &&
                                    ctrl.settings.omnidirectionalSelection))
                            ? const NeverScrollableScrollPhysics()
                            : const BouncingScrollPhysics(
                                parent: AlwaysScrollableScrollPhysics(),
                              ),
                        cacheExtent: 600,
                        slivers: [
                          SliverGrid(
                            key: _favGridKey,
                            delegate: SliverChildBuilderDelegate(
                              (context, index) {
                                final item = favs[index];
                                final isSelected = _favSelectedIds.contains(
                                  item.id,
                                );
                                return GestureDetector(
                                  onTap: () {
                                    if (_suppressNextFavTap) {
                                      _suppressNextFavTap = false;
                                      return;
                                    }
                                    if (_favSelectionMode) {
                                      HapticFeedback.lightImpact();
                                      setState(() {
                                        if (isSelected) {
                                          _favSelectedIds.remove(item.id);
                                        } else {
                                          _favSelectedIds.add(item.id);
                                        }
                                      });
                                    } else {
                                      _openMediaViewer(
                                        favs,
                                        index,
                                        'Favourites',
                                      );
                                    }
                                  },
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      MediaArtworkTile(
                                        item: item,
                                        borderRadius: 10,
                                        showBadges: true,
                                      ),
                                      if (_favSelectionMode)
                                        IgnorePointer(
                                          child: SelectionTileOverlay(
                                            isSelected: isSelected,
                                            palette: palette,
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                              childCount: favs.length,
                              addAutomaticKeepAlives: true,
                            ),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: _favGridColumns,
                                  crossAxisSpacing: 4,
                                  mainAxisSpacing: 4,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildVaultBody(GalleryController ctrl, SolariumPalette palette) {
    final groups = ctrl.vaultAlbumGroups;
    final looseItems = ctrl.looseVaultItems;
    final totalCount = ctrl.vaultItems.length;
    final isEmpty = groups.isEmpty && looseItems.isEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Vault',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                groups.isNotEmpty
                    ? '${groups.length} ${groups.length == 1 ? 'album' : 'albums'} · $totalCount'
                    : '$totalCount',
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (!isEmpty)
                _HeaderActionChip(
                  palette: palette,
                  label: 'Restore all',
                  onTap: () {
                    for (final g in List<VaultAlbumGroup>.from(groups)) {
                      ctrl.restoreVaultAlbumGroup(g.vaultBatchId);
                    }
                    if (looseItems.isNotEmpty) {
                      ctrl.restoreFromVault(
                        looseItems.map((m) => m.id).toSet(),
                      );
                    }
                    showSolariumToast(context, 'Restored all from Vault');
                  },
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            groups.isNotEmpty
                ? 'Tap a locked album to unlock and browse'
                : 'Private protected items · Tap an item to restore to its album',
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: isEmpty
                ? Center(
                    child: Text(
                      SolariumStrings.tx('Vault is empty'),
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : CustomScrollView(
                    slivers: [
                      if (groups.isNotEmpty) ...[
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              'LOCKED ALBUMS',
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.0,
                              ),
                            ),
                          ),
                        ),
                        SliverList.separated(
                          itemCount: groups.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final group = groups[index];
                            final groupItems = ctrl.vaultItemsForGroup(
                              group.vaultBatchId,
                            );
                            final displayCount = groupItems.isNotEmpty
                                ? groupItems.length
                                : group.itemCount;
                            final coverItem =
                                groupItems.isNotEmpty ? groupItems.first : null;
                            return Material(
                              color: palette.elevated,
                              borderRadius: BorderRadius.circular(18),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () async {
                                  final ok = await _authenticateForVaultLock(
                                    ctrl,
                                    palette,
                                    title: 'Unlock "${group.title}"',
                                    subtitle:
                                        'Use fingerprint or PIN to view this locked album',
                                  );
                                  if (!ok || !context.mounted) return;
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => _VaultAlbumDetailScreen(
                                        controller: ctrl,
                                        palette: palette,
                                        group: group,
                                      ),
                                    ),
                                  );
                                },
                                child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Row(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: SizedBox(
                                          width: 58,
                                          height: 58,
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              if (coverItem != null)
                                                MediaArtworkTile(
                                                  item: coverItem,
                                                  showBadges: false,
                                                  thumbnailSize: 220,
                                                )
                                              else
                                                Container(
                                                  color: palette.background,
                                                  child: Icon(
                                                    Icons.folder_outlined,
                                                    color:
                                                        palette.textSecondary,
                                                    size: 26,
                                                  ),
                                                ),
                                              Container(
                                                color: Colors.black.withValues(
                                                  alpha: 0.42,
                                                ),
                                                alignment: Alignment.center,
                                                child: const Icon(
                                                  Icons.lock_rounded,
                                                  color: Colors.white,
                                                  size: 20,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              group.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: palette.textPrimary,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              '$displayCount ${displayCount == 1 ? 'item' : 'items'} · ${group.displaySize}',
                                              style: TextStyle(
                                                color: palette.textSecondary,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Restore album',
                                        onPressed: () async {
                                          final confirmed =
                                              await showSolariumConfirmDialog(
                                                context: context,
                                                palette: palette,
                                                title:
                                                    'Restore "${group.title}"?',
                                                message:
                                                    '$displayCount ${displayCount == 1 ? 'item' : 'items'} · ${group.displaySize}\n\nThis folder and all its items will be restored to your gallery.',
                                                confirmLabel: 'Restore folder',
                                              );
                                          if (!confirmed || !context.mounted) {
                                            return;
                                          }
                                          ctrl.restoreVaultAlbumGroup(
                                            group.vaultBatchId,
                                          );
                                          showSolariumToast(
                                            context,
                                            'Restored "${group.title}" from Vault',
                                          );
                                        },
                                        icon: Icon(
                                          Icons.lock_open_rounded,
                                          color: palette.accentSoftText,
                                          size: 21,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        if (looseItems.isNotEmpty)
                          const SliverToBoxAdapter(child: SizedBox(height: 18)),
                      ],
                      if (looseItems.isNotEmpty) ...[
                        if (groups.isNotEmpty)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                'LEGACY / UNGROUPED',
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.0,
                                ),
                              ),
                            ),
                          ),
                        SliverGrid(
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 4,
                                crossAxisSpacing: 4,
                                mainAxisSpacing: 4,
                              ),
                          delegate: SliverChildBuilderDelegate(
                            (context, index) {
                              final item = looseItems[index];
                              return GestureDetector(
                                onTap: () {
                                  ctrl.restoreFromVault({item.id});
                                  showSolariumToast(
                                    context,
                                    'Restored ${item.title} from Vault',
                                  );
                                },
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    MediaArtworkTile(
                                      item: item,
                                      borderRadius: 10,
                                      showBadges: true,
                                    ),
                                    Positioned(
                                      top: 4,
                                      right: 4,
                                      child: Container(
                                        padding: const EdgeInsets.all(4),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(
                                            alpha: 0.65,
                                          ),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(
                                          Icons.lock_open_rounded,
                                          color: Colors.white,
                                          size: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                            childCount: looseItems.length,
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildHighlightsBody(GalleryController ctrl, SolariumPalette palette) {
    return HighlightsHubView(controller: ctrl, palette: palette);
  }

  Widget _buildExploreBody(GalleryController ctrl, SolariumPalette palette) {
    ctrl.ensureExploreIndex();
    final albums = ctrl.visibleAlbums;
    final media = ctrl.exploreMediaItems;
    if (!_exploreOffsetRestored) {
      _exploreOffsetRestored = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_exploreScrollController.hasClients) return;
        final offset = ctrl.getTabScrollOffset(MainNavTab.explore);
        if (ctrl.settings.rememberScrollPosition && offset > 0) {
          _exploreScrollController.jumpTo(
            offset.clamp(
              0.0,
              _exploreScrollController.position.maxScrollExtent,
            ),
          );
        }
      });
    }
    return Listener(
      onPointerDown: (e) {
        _explorePointers[e.pointer] = e.position;
        if (_explorePointers.length == 1 &&
            _exploreSelectionMode &&
            ctrl.settings.omnidirectionalSelection &&
            !_isExploreDragSelecting) {
          final idx = _hitTestExploreGrid(
            media.length,
            ctrl.exploreGridColumns,
            e.position,
          );
          if (idx != null) {
            _pendingExploreOmnidirPos = e.position;
            _pendingExploreOmnidirIdx = idx;
          }
        } else if (_explorePointers.length >= 2) {
          _pendingExploreOmnidirPos = null;
          _pendingExploreOmnidirIdx = null;
        }
        if (_explorePointers.length == 2) {
          final pts = _explorePointers.values.toList();
          _explorePinchStartDist = (pts[0] - pts[1]).distance;
          _explorePinchLastFocalPoint = Offset(
            (pts[0].dx + pts[1].dx) / 2,
            (pts[0].dy + pts[1].dy) / 2,
          );
          _explorePinchBase = ctrl.exploreGridColumns.toDouble();
          if (!_isExplorePinching) setState(() => _isExplorePinching = true);
        }
      },
      onPointerMove: (e) {
        if (!_explorePointers.containsKey(e.pointer)) return;
        _explorePointers[e.pointer] = e.position;
        if (_explorePointers.length == 1 &&
            !_isExploreDragSelecting &&
            _pendingExploreOmnidirPos != null &&
            _pendingExploreOmnidirIdx != null &&
            _exploreSelectionMode &&
            ctrl.settings.omnidirectionalSelection) {
          if ((e.position - _pendingExploreOmnidirPos!).distance > 8) {
            final anchorIdx = _pendingExploreOmnidirIdx!;
            _pendingExploreOmnidirPos = null;
            _pendingExploreOmnidirIdx = null;
            if (anchorIdx >= 0 && anchorIdx < media.length) {
              final item = media[anchorIdx];
              final shouldSelect = !_exploreSelectedIds.contains(item.id);
              HapticFeedback.lightImpact();
              setState(() {
                _suppressNextExploreTap = true;
                _isExploreDragSelecting = true;
                _exploreDragSelectValue = shouldSelect;
                _exploreDragAnchorIndex = anchorIdx;
                _exploreLastHoveredIndex = anchorIdx;
                _explorePreDragSelected = Set<String>.from(_exploreSelectedIds);
                _exploreDragTouchedIds
                  ..clear()
                  ..add(item.id);
                if (shouldSelect) {
                  _exploreSelectedIds.add(item.id);
                } else {
                  _exploreSelectedIds.remove(item.id);
                }
              });
              _updateExploreDragSelection(
                media,
                ctrl.exploreGridColumns,
                e.position,
                omnidirectionalTrail: true,
              );
            }
            return;
          }
        }
        if (_explorePointers.length == 1 && _isExploreDragSelecting) {
          _updateExploreDragSelection(
            media,
            ctrl.exploreGridColumns,
            e.position,
            omnidirectionalTrail: ctrl.settings.omnidirectionalSelection,
          );
          return;
        }
        if (_explorePointers.length == 2 &&
            _explorePinchStartDist != null &&
            _explorePinchStartDist! > 0) {
          final pts = _explorePointers.values.toList();
          final distance = (pts[0] - pts[1]).distance;
          if (distance <= 0) return;
          final focal = Offset(
            (pts[0].dx + pts[1].dx) / 2,
            (pts[0].dy + pts[1].dy) / 2,
          );
          final lastFocal = _explorePinchLastFocalPoint;
          if (lastFocal != null && _exploreScrollController.hasClients) {
            final nextOffset =
                (_exploreScrollController.offset - (focal.dy - lastFocal.dy))
                    .clamp(
                      0.0,
                      _exploreScrollController.position.maxScrollExtent,
                    );
            if (nextOffset != _exploreScrollController.offset) {
              _exploreScrollController.jumpTo(nextOffset);
            }
          }
          _explorePinchLastFocalPoint = focal;
          final scale = distance / _explorePinchStartDist!;
          ctrl.setExploreGridColumns(
            (_explorePinchBase / scale).round().clamp(1, 10),
          );
        }
      },
      onPointerUp: (e) {
        _explorePointers.remove(e.pointer);
        _pendingExploreOmnidirPos = null;
        _pendingExploreOmnidirIdx = null;
        if (_explorePointers.isEmpty && _isExploreDragSelecting) {
          _onExploreLongPressEnd();
        }
        if (_explorePointers.isEmpty && _suppressNextExploreTap) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _suppressNextExploreTap = false;
          });
        }
        if (_explorePointers.length == 2) {
          final pts = _explorePointers.values.toList();
          _explorePinchStartDist = (pts[0] - pts[1]).distance;
          _explorePinchLastFocalPoint = Offset(
            (pts[0].dx + pts[1].dx) / 2,
            (pts[0].dy + pts[1].dy) / 2,
          );
          _explorePinchBase = ctrl.exploreGridColumns.toDouble();
        } else if (_explorePointers.length < 2) {
          _explorePinchStartDist = null;
          _explorePinchLastFocalPoint = null;
          if (_isExplorePinching) setState(() => _isExplorePinching = false);
        }
      },
      onPointerCancel: (e) {
        _explorePointers.remove(e.pointer);
        _pendingExploreOmnidirPos = null;
        _pendingExploreOmnidirIdx = null;
        if (_explorePointers.isEmpty && _isExploreDragSelecting) {
          _onExploreLongPressEnd();
        }
        if (_explorePointers.isEmpty && _suppressNextExploreTap) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _suppressNextExploreTap = false;
          });
        }
        if (_explorePointers.length < 2) {
          _explorePinchStartDist = null;
          _explorePinchLastFocalPoint = null;
          if (_isExplorePinching) setState(() => _isExplorePinching = false);
        }
      },
      child: CustomScrollView(
        key: _exploreScrollViewKey,
        controller: _exploreScrollController,
        physics:
            (_isExplorePinching ||
                _isExploreDragSelecting ||
                (_exploreSelectionMode &&
                    ctrl.settings.omnidirectionalSelection))
            ? const NeverScrollableScrollPhysics()
            : const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
        cacheExtent: 1200,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    SolariumStrings.tr('explore'),
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    SolariumStrings.tr('collections'),
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 48,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      itemCount: albums.length,
                      itemBuilder: (context, i) {
                        final album = albums[i];
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: GestureDetector(
                            onTap: () => _openAlbum(album),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: palette.card,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: palette.border),
                              ),
                              child: Text(
                                '${album.title} · ${album.shortBadgeCount}',
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    SolariumStrings.tr('all_media'),
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (media.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Text(
                    ctrl.isExploreConsolidating
                        ? 'Preparing your media...'
                        : 'No media discovered',
                    style: TextStyle(color: palette.textSecondary),
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(0, 0, 0, 16),
              sliver: SliverGrid.builder(
                key: _exploreGridKey,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: ctrl.exploreGridColumns,
                  crossAxisSpacing: 1.5,
                  mainAxisSpacing: 1.5,
                  childAspectRatio: 1.0,
                ),
                itemCount: media.length,
                itemBuilder: (context, index) {
                  final item = media[index];
                  final isSelected = _exploreSelectedIds.contains(item.id);
                  return RepaintBoundary(
                    child: GestureDetector(
                      onLongPressStart: (d) => _onExploreLongPressStart(
                        media,
                        ctrl.exploreGridColumns,
                        d.globalPosition,
                      ),
                      onLongPressMoveUpdate: (d) => _onExploreLongPressMove(
                        media,
                        ctrl.exploreGridColumns,
                        d.globalPosition,
                      ),
                      onLongPressEnd: (_) => _onExploreLongPressEnd(),
                      onLongPressCancel: _onExploreLongPressEnd,
                      onTap: () {
                        if (_suppressNextExploreTap) {
                          _suppressNextExploreTap = false;
                          return;
                        }
                        if (_exploreSelectionMode) {
                          HapticFeedback.lightImpact();
                          setState(() {
                            if (isSelected) {
                              _exploreSelectedIds.remove(item.id);
                            } else {
                              _exploreSelectedIds.add(item.id);
                            }
                          });
                        } else {
                          _openMediaViewer(media, index, 'All media');
                        }
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          MediaArtworkTile(
                            item: item,
                            showBadges: true,
                            thumbnailSize: 260,
                          ),
                          if (_exploreSelectionMode)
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
              ),
            ),
          if (ctrl.isExploreConsolidating || ctrl.hasMoreExploreItems)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Center(
                  child: Text(
                    ctrl.isExploreConsolidating
                        ? 'Indexing more media…'
                        : 'Scroll for more',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 96)),
        ],
      ),
    );
  }
}

class _NestedAlbumScreen extends StatefulWidget {
  const _NestedAlbumScreen({
    required this.controller,
    required this.group,
    required this.palette,
  });

  final GalleryController controller;
  final AlbumItem group;
  final SolariumPalette palette;

  @override
  State<_NestedAlbumScreen> createState() => _NestedAlbumScreenState();
}

class _NestedAlbumScreenState extends State<_NestedAlbumScreen> {
  final Set<String> _selectedIds = <String>{};
  bool _selectionMode = false;
  late int _cols;
  int _pinchBaseCols = 2;
  double? _pinchStart;
  final Map<int, Offset> _pinchPointers = <int, Offset>{};

  @override
  void initState() {
    super.initState();
    _cols = widget.controller.albumGridColumns.clamp(1, 10);
    _pinchBaseCols = _cols;
  }

  void _pinchChanged() {
    if (_pinchPointers.length == 2) {
      final pts = _pinchPointers.values.toList();
      final dist = (pts[0] - pts[1]).distance;
      if (_pinchStart == null || _pinchStart! <= 0) {
        _pinchStart = dist;
        _pinchBaseCols = _cols;
        setState(() {});
        return;
      }
      final next = (_pinchBaseCols / (dist / _pinchStart!)).round().clamp(
        1,
        10,
      );
      if (next != _cols) {
        HapticFeedback.selectionClick();
        setState(() => _cols = next);
      }
    } else if (_pinchStart != null) {
      setState(() => _pinchStart = null);
    }
  }

  AlbumItem _resolveLiveGroup() {
    final filteredMatch = widget.controller.filteredAlbums
        .where((a) => a.id == widget.group.id)
        .firstOrNull;
    if (filteredMatch != null) return filteredMatch;
    final found = widget.controller.findAlbumById(widget.group.id);
    if (found != null) return found;
    return widget.group.copyWith(groupedAlbums: const []);
  }

  void _toggleSelect(AlbumItem child) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectionMode = true;
      if (!_selectedIds.add(child.id)) {
        _selectedIds.remove(child.id);
      }
    });
  }

  void _exitSelection() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final ctrl = widget.controller;

    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        final liveGroup = _resolveLiveGroup();
        final children = liveGroup.groupedAlbums;
        final childIds = children.map((c) => c.id).toSet();
        _selectedIds.removeWhere((id) => !childIds.contains(id));
        final selectedChildren = children
            .where((c) => _selectedIds.contains(c.id))
            .toList();
        final hasPinned = selectedChildren.any((c) => c.isPinned);
        final allPinned =
            selectedChildren.isNotEmpty &&
            selectedChildren.every((c) => c.isPinned);

        return PopScope(
          canPop: !_selectionMode,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _selectionMode) _exitSelection();
          },
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            backgroundColor: palette.background,
            body: Stack(
              children: [
                SafeArea(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: 'Back',
                              onPressed: () {
                                if (_selectionMode) {
                                  _exitSelection();
                                } else {
                                  Navigator.of(context).pop();
                                }
                              },
                              icon: Icon(
                                Icons.arrow_back_rounded,
                                color: palette.textPrimary,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                liveGroup.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Text(
                              '${children.length} folders',
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            PopupMenuButton<String>(
                              icon: Icon(
                                Icons.more_vert_rounded,
                                color: palette.textPrimary,
                              ),
                              color: palette.card,
                              onSelected: (value) async {
                                if (value == 'select') {
                                  setState(() => _selectionMode = true);
                                } else if (value == 'select_all') {
                                  setState(() {
                                    _selectionMode = true;
                                    _selectedIds
                                      ..clear()
                                      ..addAll(children.map((c) => c.id));
                                  });
                                } else if (value == 'exclude_group') {
                                  await ctrl.excludeAlbum(liveGroup.id);
                                  if (!context.mounted) return;
                                  showSolariumToast(
                                    context,
                                    'Excluded ${liveGroup.title}',
                                  );
                                  Navigator.of(context).pop();
                                }
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: 'select',
                                  child: Text(
                                    'Select subfolders',
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                    ),
                                  ),
                                ),
                                if (children.isNotEmpty)
                                  PopupMenuItem(
                                    value: 'select_all',
                                    child: Text(
                                      'Select all (${children.length})',
                                      style: TextStyle(
                                        color: palette.textPrimary,
                                      ),
                                    ),
                                  ),
                                PopupMenuItem(
                                  value: 'exclude_group',
                                  child: Text(
                                    'Exclude "${liveGroup.title}"',
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          liveGroup.relativePath != null &&
                                  liveGroup.relativePath!.isNotEmpty
                              ? liveGroup.relativePath!
                              : 'Albums / ${liveGroup.title}',
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: children.isEmpty
                            ? Center(
                                child: Text(
                                  SolariumStrings.tx('No nested albums'),
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                  ),
                                ),
                              )
                            : Listener(
                                behavior: HitTestBehavior.translucent,
                                onPointerDown: (e) {
                                  _pinchPointers[e.pointer] = e.position;
                                  _pinchStart = null;
                                  _pinchChanged();
                                },
                                onPointerMove: (e) {
                                  if (!_pinchPointers.containsKey(e.pointer)) {
                                    return;
                                  }
                                  _pinchPointers[e.pointer] = e.position;
                                  _pinchChanged();
                                },
                                onPointerUp: (e) {
                                  _pinchPointers.remove(e.pointer);
                                  _pinchChanged();
                                },
                                onPointerCancel: (e) {
                                  _pinchPointers.remove(e.pointer);
                                  _pinchChanged();
                                },
                                child: GridView.builder(
                                cacheExtent: 600,
                                addAutomaticKeepAlives: true,
                                padding: EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  _selectionMode ? 150 : 24,
                                ),
                                physics: _pinchStart != null
                                    ? const NeverScrollableScrollPhysics()
                                    : const BouncingScrollPhysics(),
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: _cols,
                                      crossAxisSpacing: 10,
                                      mainAxisSpacing: 10,
                                      childAspectRatio: 1,
                                    ),
                                itemCount: children.length,
                                itemBuilder: (context, index) {
                                  final child = children[index];
                                  final isSelected = _selectedIds.contains(
                                    child.id,
                                  );
                                  return GestureDetector(
                                    key: ValueKey('album_nested_${child.id}'),
                                    onLongPress: () => _toggleSelect(child),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        _AlbumGridTile(
                                          album: child,
                                          columns: _cols,
                                          onTap: () {
                                            if (_selectionMode) {
                                              _toggleSelect(child);
                                              return;
                                            }
                                            HapticFeedback.selectionClick();
                                            if (child.isGroup) {
                                              Navigator.of(context).push(
                                                _fadeAlbumRoute(
                                                  _NestedAlbumScreen(
                                                    controller: ctrl,
                                                    group: child,
                                                    palette: palette,
                                                  ),
                                                ),
                                              );
                                            } else {
                                              Navigator.of(context).push(
                                                _fadeAlbumRoute(
                                                  AlbumDetailScreen(
                                                    controller: ctrl,
                                                    albumId: child.id,
                                                    cachedCoverPath:
                                                        child
                                                            .coverOverridePath ??
                                                        child.cachedCoverPath,
                                                  ),
                                                ),
                                              );
                                            }
                                          },
                                        ),
                                        if (isSelected)
                                          Positioned.fill(
                                            child: IgnorePointer(
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  borderRadius:
                                                      BorderRadius.circular(14),
                                                  border: Border.all(
                                                    color: palette.sliderActive,
                                                    width: 3,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                              ),
                      ),
                    ],
                  ),
                ),
                if (_selectionMode)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: MediaQuery.paddingOf(context).bottom + 14,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FloatingSelectionCountPill(
                          palette: palette,
                          selectedCount: selectedChildren.length,
                          allSelected:
                              children.isNotEmpty &&
                              selectedChildren.length == children.length,
                          onClose: _exitSelection,
                          onToggleSelectAll: () {
                            HapticFeedback.lightImpact();
                            setState(() {
                              if (selectedChildren.length == children.length &&
                                  children.isNotEmpty) {
                                _selectedIds.clear();
                              } else {
                                _selectedIds
                                  ..clear()
                                  ..addAll(children.map((c) => c.id));
                              }
                            });
                          },
                        ),
                        const SizedBox(height: 8),
                        AlbumMultiSelectActionBar(
                          palette: palette,
                          enabled: selectedChildren.isNotEmpty,
                          showCover: selectedChildren.length == 1,
                          hasPinned: hasPinned,
                          allPinned: allPinned,
                          onCover: () async {
                            if (selectedChildren.length != 1) return;
                            final target = selectedChildren.first;
                            final result = await showPhotoCoverPicker(
                              context: context,
                              controller: ctrl,
                              palette: palette,
                              selectedAlbum: target,
                            );
                            if (!mounted || result == null) return;
                            if (result.reset) {
                              ctrl.resetAlbumCover(target.id);
                            } else if (result.cover != null) {
                              ctrl.changeAlbumCover(target.id, result.cover!);
                            }
                            _exitSelection();
                          },
                          onRename: () async {
                            if (selectedChildren.length != 1) return;
                            final target = selectedChildren.first;
                            final nextTitle = await showSolariumRenameDialog(
                              context: context,
                              palette: palette,
                              title: 'Rename folder',
                              initialValue: target.title,
                              hintText: 'Folder name',
                            );
                            if (nextTitle == null || !mounted) return;
                            ctrl.renameAlbum(target.id, nextTitle);
                            _exitSelection();
                          },
                          onPin: () {
                            for (final c in selectedChildren.where(
                              (c) => !c.isPinned,
                            )) {
                              ctrl.togglePinAlbum(c.id);
                            }
                            _exitSelection();
                          },
                          onUnpin: () {
                            for (final c in selectedChildren.where(
                              (c) => c.isPinned,
                            )) {
                              ctrl.togglePinAlbum(c.id);
                            }
                            _exitSelection();
                          },
                          onHide: () async {
                            final count = selectedChildren.length;
                            for (final c in selectedChildren) {
                              await ctrl.hideAlbum(c.id);
                            }
                            if (!context.mounted) return;
                            _exitSelection();
                            showSolariumToast(
                              context,
                              'Hidden $count subfolder${count == 1 ? '' : 's'}',
                            );
                          },
                          onExclude: () async {
                            final count = selectedChildren.length;
                            for (final c in selectedChildren) {
                              await ctrl.excludeAlbum(c.id);
                            }
                            if (!context.mounted) return;
                            _exitSelection();
                            showSolariumToast(
                              context,
                              'Excluded $count subfolder${count == 1 ? '' : 's'}',
                            );
                          },
                          onDelete: () async {
                            final count = selectedChildren.length;
                            for (final c in selectedChildren) {
                              await ctrl.deleteAlbum(c.id);
                            }
                            if (!context.mounted) return;
                            _exitSelection();
                            showSolariumToast(
                              context,
                              'Deleted $count subfolder${count == 1 ? '' : 's'}',
                            );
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
}

class _DraggableAlbumGridTile extends StatefulWidget {
  const _DraggableAlbumGridTile({
    required this.album,
    required this.columns,
    required this.palette,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onDragStarted,
    required this.onDragEnded,
    required this.onReorderOnto,
    required this.onGroupOnto,
  });

  final AlbumItem album;
  final int columns;
  final SolariumPalette palette;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onDragStarted;
  final VoidCallback onDragEnded;
  final void Function(String draggedId, _AlbumDropZone zone) onReorderOnto;
  final ValueChanged<String> onGroupOnto;

  @override
  State<_DraggableAlbumGridTile> createState() =>
      _DraggableAlbumGridTileState();
}

class _DraggableAlbumGridTileState extends State<_DraggableAlbumGridTile> {
  _AlbumDropZone _dropZone = _AlbumDropZone.none;

  _AlbumDropZone _resolveZone(Offset globalOffset) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return _AlbumDropZone.group;
    // details.offset is the top-left corner of the dragged feedback tile, so
    // shift to its visual centre for accurate omnidirectional hit testing.
    final feedbackCentre =
        globalOffset + Offset(box.size.width * 0.5, box.size.height * 0.5);
    final local = box.globalToLocal(feedbackCentre);
    final ratioX = (local.dx / box.size.width).clamp(0.0, 1.0);
    final ratioY = (local.dy / box.size.height).clamp(0.0, 1.0);
    const edgeThreshold = 0.25;
    final distLeft = ratioX;
    final distRight = 1.0 - ratioX;
    final distTop = ratioY;
    final distBottom = 1.0 - ratioY;
    final minX = distLeft <= distRight ? distLeft : distRight;
    final minY = distTop <= distBottom ? distTop : distBottom;
    final minEdgeDist = minX <= minY ? minX : minY;
    if (minEdgeDist > edgeThreshold) return _AlbumDropZone.group;
    if (minY < minX) {
      return distTop <= distBottom
          ? _AlbumDropZone.reorderTop
          : _AlbumDropZone.reorderBottom;
    }
    return distLeft <= distRight
        ? _AlbumDropZone.reorderLeft
        : _AlbumDropZone.reorderRight;
  }

  @override
  Widget build(BuildContext context) {
    return DragTarget<String>(
      hitTestBehavior: HitTestBehavior.opaque,
      onWillAcceptWithDetails: (details) => details.data != widget.album.id,
      onMove: (details) {
        if (details.data == widget.album.id) return;
        final next = _resolveZone(details.offset);
        if (next != _dropZone) {
          setState(() => _dropZone = next);
        }
      },
      onLeave: (_) {
        if (_dropZone != _AlbumDropZone.none) {
          setState(() => _dropZone = _AlbumDropZone.none);
        }
      },
      onAcceptWithDetails: (details) {
        final zone = _dropZone == _AlbumDropZone.none
            ? _resolveZone(details.offset)
            : _dropZone;
        setState(() => _dropZone = _AlbumDropZone.none);
        if (zone == _AlbumDropZone.reorderLeft ||
            zone == _AlbumDropZone.reorderRight ||
            zone == _AlbumDropZone.reorderTop ||
            zone == _AlbumDropZone.reorderBottom) {
          widget.onReorderOnto(details.data, zone);
        } else {
          widget.onGroupOnto(details.data);
        }
      },
      builder: (context, candidateData, _) {
        final isTargeted = candidateData.isNotEmpty;
        final tile = RepaintBoundary(
          child: _AlbumGridTile(
            album: widget.album,
            columns: widget.columns,
            onTap: null,
          ),
        );

        Widget wrapped = tile;
        if (isTargeted && _dropZone == _AlbumDropZone.group) {
          wrapped = IgnorePointer(
            child: AnimatedScale(
              scale: 1.04,
              duration: const Duration(milliseconds: 120),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  tile,
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: widget.palette.sliderActive,
                        width: 2.5,
                      ),
                      color: widget.palette.accent.withValues(alpha: 0.24),
                    ),
                    alignment: Alignment.center,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: widget.palette.accentPill,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Group into ${widget.album.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: widget.palette.accentPillText,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        } else if (isTargeted &&
            (_dropZone == _AlbumDropZone.reorderLeft ||
                _dropZone == _AlbumDropZone.reorderRight ||
                _dropZone == _AlbumDropZone.reorderTop ||
                _dropZone == _AlbumDropZone.reorderBottom)) {
          final isHorizontalEdge =
              _dropZone == _AlbumDropZone.reorderTop ||
              _dropZone == _AlbumDropZone.reorderBottom;
          final shiftOffset = switch (_dropZone) {
            _AlbumDropZone.reorderLeft => const Offset(0.05, 0),
            _AlbumDropZone.reorderRight => const Offset(-0.05, 0),
            _AlbumDropZone.reorderTop => const Offset(0, 0.05),
            _AlbumDropZone.reorderBottom => const Offset(0, -0.05),
            _ => Offset.zero,
          };
          wrapped = IgnorePointer(
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedSlide(
                  offset: shiftOffset,
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOutBack,
                  child: AnimatedScale(
                    scale: 0.96,
                    duration: const Duration(milliseconds: 120),
                    curve: Curves.easeOutCubic,
                    child: tile,
                  ),
                ),
                Align(
                  alignment: switch (_dropZone) {
                    _AlbumDropZone.reorderLeft => Alignment.centerLeft,
                    _AlbumDropZone.reorderRight => Alignment.centerRight,
                    _AlbumDropZone.reorderTop => Alignment.topCenter,
                    _AlbumDropZone.reorderBottom => Alignment.bottomCenter,
                    _ => Alignment.centerLeft,
                  },
                  child: Container(
                    width: isHorizontalEdge ? null : 5,
                    height: isHorizontalEdge ? 5 : null,
                    margin: isHorizontalEdge
                        ? const EdgeInsets.symmetric(horizontal: 6)
                        : const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: widget.palette.sliderActive,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        final selectionChild = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              wrapped,
              if (widget.selected)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: widget.palette.sliderActive,
                          width: 3,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
        if (!widget.selected) return selectionChild;

        return LongPressDraggable<String>(
          data: widget.album.id,
          delay: const Duration(milliseconds: 260),
          maxSimultaneousDrags: widget.selected ? 1 : 0,
          hapticFeedbackOnStart: true,
          onDragStarted: widget.onDragStarted,
          onDragEnd: (_) => widget.onDragEnded(),
          onDraggableCanceled: (_, _) => widget.onDragEnded(),
          feedback: Material(
            color: Colors.transparent,
            child: Transform.scale(
              scale: 1.08,
              child: Opacity(
                opacity: 0.92,
                child: SizedBox(width: 92, height: 96, child: tile),
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.3, child: tile),
          child: selectionChild,
        );
      },
    );
  }
}

class _HeaderActionChip extends StatelessWidget {
  const _HeaderActionChip({
    required this.palette,
    required this.label,
    required this.onTap,
    this.borderRadius,
  });

  final SolariumPalette palette;
  final String label;
  final VoidCallback onTap;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    return MicroPress(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        decoration: BoxDecoration(
          color: palette.pill,
          borderRadius: borderRadius ?? BorderRadius.circular(18),
        ),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderIconChip extends StatelessWidget {
  const _HeaderIconChip({
    required this.palette,
    required this.icon,
    required this.onTap,
    this.isAccent = false,
    this.borderRadius,
  });

  final SolariumPalette palette;
  final IconData icon;
  final VoidCallback onTap;
  final bool isAccent;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    return MicroPress(
      onTap: onTap,
      pressedScale: 0.9,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        decoration: BoxDecoration(
          color: isAccent ? palette.accentPill : palette.pill,
          borderRadius:
              borderRadius ?? BorderRadius.circular(isAccent ? 18 : 6),
        ),
        child: SizedBox(
          width: 36,
          height: 36,
          child: Icon(
            icon,
            size: 18,
            color: isAccent ? palette.accentPillText : palette.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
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
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final dur = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 280);
    return MicroPress(
      onTap: onTap,
      pressedScale: reduceMotion ? 1.0 : 0.92,
      child: AnimatedContainer(
        duration: dur,
        curve: Curves.easeOutBack,
        height: 42,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: selected ? palette.accentPill : palette.pill,
          borderRadius: BorderRadius.circular(selected ? 28 : 8),
        ),
        child: AnimatedDefaultTextStyle(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          style: DefaultTextStyle.of(context).style.copyWith(
            color: selected ? palette.accentPillText : palette.textPrimary,
            fontSize: selected ? 13.5 : 13,
            fontWeight: FontWeight.w700,
          ),
          child: Text(label),
        ),
      ),
    );
  }
}

class _AlbumGridTile extends StatelessWidget {
  const _AlbumGridTile({
    super.key,
    required this.album,
    required this.columns,
    required this.onTap,
  });

  final AlbumItem album;
  final int columns;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final titleSize = columns >= 4 ? 10.5 : (columns == 3 ? 12.0 : 14.0);
    final metaSize = columns >= 4 ? 8.8 : (columns == 3 ? 10.0 : 11.5);

    return MicroPress(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AlbumCoverArtwork(album: album, borderRadius: 0),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.35, 0.72, 1.0],
                    colors: [
                      Colors.transparent,
                      Color(0x73000000),
                      Color(0xE0000000),
                    ],
                  ),
                ),
              ),
            ),
            if (album.isPinned)
              Positioned(
                top: 6,
                left: 6,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: const BoxDecoration(
                    color: Color(0xFF1A1A1F),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.push_pin_rounded,
                    color: Colors.white,
                    size: 11,
                  ),
                ),
              ),
            if (album.isGroup)
              Positioned(
                top: 6,
                right: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A1A1F),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.folder_copy_rounded,
                        color: Colors.white,
                        size: 12,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '${album.groupedAlbums.length}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Positioned(
              left: 7,
              right: 7,
              bottom: 6,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    album.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: Theme.of(context).textTheme.titleLarge?.fontFamily,
                      color: Colors.white,
                      fontSize: titleSize,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    album.tileSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.82),
                      fontSize: metaSize,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                    ),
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

/// Stops a focused child from scrolling its ancestor list to reveal the caret,
/// which fights with result-list size changes while typing or deleting.
class _NoRevealOnScroll extends SingleChildRenderObjectWidget {
  const _NoRevealOnScroll({required Widget child}) : super(child: child);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderNoReveal();
}

class _RenderNoReveal extends RenderProxyBox {
  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {}
}

class _VaultAlbumDetailScreen extends StatelessWidget {
  const _VaultAlbumDetailScreen({
    required this.controller,
    required this.palette,
    required this.group,
  });

  final GalleryController controller;
  final SolariumPalette palette;
  final VaultAlbumGroup group;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final items = controller.vaultItemsForGroup(group.vaultBatchId);
        final cols = controller.settings.gridColumns.clamp(1, 32);
        final displayCount = items.isNotEmpty ? items.length : group.itemCount;

        return Scaffold(
          backgroundColor: palette.background,
          appBar: AppBar(
            backgroundColor: palette.background,
            surfaceTintColor: Colors.transparent,
            foregroundColor: palette.textPrimary,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  group.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '$displayCount ${displayCount == 1 ? 'item' : 'items'} · ${group.displaySize}',
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Restore album',
                onPressed: () async {
                  final confirmed = await showSolariumConfirmDialog(
                    context: context,
                    palette: palette,
                    title: 'Restore "${group.title}"?',
                    message:
                        '$displayCount ${displayCount == 1 ? 'item' : 'items'} · ${group.displaySize}\n\nThis folder and all its items will be restored to your gallery.',
                    confirmLabel: 'Restore folder',
                  );
                  if (!confirmed || !context.mounted) return;
                  controller.restoreVaultAlbumGroup(group.vaultBatchId);
                  showSolariumToast(
                    context,
                    'Restored "${group.title}" from Vault',
                  );
                  Navigator.of(context).pop();
                },
                icon: Icon(
                  Icons.lock_open_rounded,
                  color: palette.accentSoftText,
                ),
              ),
              IconButton(
                tooltip: 'Delete permanently',
                onPressed: () async {
                  final confirmed = await showSolariumDeleteConfirmation(
                    context: context,
                    palette: palette,
                    title: 'Delete "${group.title}" permanently?',
                    message:
                        '$displayCount ${displayCount == 1 ? 'item' : 'items'} · ${group.displaySize}\n\nThis cannot be undone.',
                    confirmLabel: 'Delete permanently',
                  );
                  if (!confirmed || !context.mounted) return;
                  final ok = await controller.permanentlyDeleteVaultAlbumGroup(
                    group.vaultBatchId,
                  );
                  if (!context.mounted) return;
                  showSolariumToast(
                    context,
                    ok
                        ? 'Deleted "${group.title}" permanently'
                        : 'Could not delete "${group.title}"',
                  );
                  if (ok) Navigator.of(context).pop();
                },
                icon: const Icon(
                  Icons.delete_forever_outlined,
                  color: Color(0xFFFF8A80),
                ),
              ),
            ],
          ),
          body: items.isEmpty
              ? Center(
                  child: Text(
                    'No remaining items in this locked album.',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.only(bottom: 32),
                  itemCount: items.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    crossAxisSpacing: 1.5,
                    mainAxisSpacing: 1.5,
                    childAspectRatio: 1.0,
                  ),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return GestureDetector(
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => MediaViewerScreen(
                              controller: controller,
                              albumTitle: group.title,
                              albumId: group.originalAlbumId,
                              items: items,
                              initialIndex: index,
                            ),
                          ),
                        );
                      },
                      child: MediaArtworkTile(
                        item: item,
                        showBadges: true,
                        thumbnailSize: cols >= 6
                            ? 240
                            : (cols >= 4 ? 360 : 540),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}

class _TrashedAlbumDetailScreen extends StatelessWidget {
  const _TrashedAlbumDetailScreen({
    required this.controller,
    required this.palette,
    required this.group,
  });

  final GalleryController controller;
  final SolariumPalette palette;
  final TrashAlbumGroup group;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final items = controller.trashItemsForGroup(group.trashBatchId);
        final cols = controller.settings.gridColumns.clamp(1, 32);
        final displayCount = items.isNotEmpty ? items.length : group.itemCount;

        return Scaffold(
          backgroundColor: palette.background,
          appBar: AppBar(
            backgroundColor: palette.background,
            surfaceTintColor: Colors.transparent,
            foregroundColor: palette.textPrimary,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  group.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '$displayCount ${displayCount == 1 ? 'item' : 'items'} · ${group.displaySize}',
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Restore album',
                onPressed: () async {
                  final ok = await controller.restoreTrashAlbumGroup(
                    group.trashBatchId,
                  );
                  if (!context.mounted) return;
                  showSolariumToast(
                    context,
                    ok
                        ? 'Restored "${group.title}"'
                        : 'Could not restore "${group.title}"',
                  );
                  if (ok) Navigator.of(context).pop();
                },
                icon: Icon(
                  Icons.restore_rounded,
                  color: palette.accentSoftText,
                ),
              ),
              IconButton(
                tooltip: 'Delete permanently',
                onPressed: () async {
                  final confirmed = await showSolariumDeleteConfirmation(
                    context: context,
                    palette: palette,
                    title: 'Delete "${group.title}" permanently?',
                    message:
                        '$displayCount ${displayCount == 1 ? 'item' : 'items'} · ${group.displaySize}\n\nThis cannot be undone.',
                    confirmLabel: 'Delete permanently',
                  );
                  if (!confirmed || !context.mounted) return;
                  final ok = await controller.permanentlyDeleteTrashAlbumGroup(
                    group.trashBatchId,
                  );
                  if (!context.mounted) return;
                  showSolariumToast(
                    context,
                    ok
                        ? 'Deleted "${group.title}" permanently'
                        : 'Could not delete "${group.title}"',
                  );
                  if (ok) Navigator.of(context).pop();
                },
                icon: const Icon(
                  Icons.delete_forever_outlined,
                  color: Color(0xFFFF8A80),
                ),
              ),
            ],
          ),
          body: items.isEmpty
              ? Center(
                  child: Text(
                    'No remaining items in this trashed album.',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.only(bottom: 32),
                  itemCount: items.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    crossAxisSpacing: 1.5,
                    mainAxisSpacing: 1.5,
                    childAspectRatio: 1.0,
                  ),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return GestureDetector(
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => MediaViewerScreen(
                              controller: controller,
                              albumTitle: group.title,
                              albumId: group.originalAlbumId,
                              items: items,
                              initialIndex: index,
                            ),
                          ),
                        );
                      },
                      child: MediaArtworkTile(
                        item: item,
                        showBadges: true,
                        thumbnailSize: cols >= 6
                            ? 240
                            : (cols >= 4 ? 360 : 540),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}
