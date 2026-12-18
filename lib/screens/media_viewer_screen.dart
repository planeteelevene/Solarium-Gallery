import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../models/gallery_models.dart';
import '../services/device_media_service.dart';
import '../state/gallery_controller.dart';
import '../widgets/wiggle.dart';
import '../theme/solarium_theme.dart';
import '../widgets/media_carousel_strip.dart';
import '../widgets/media_details_sheet.dart';
import '../widgets/more_options_sheet.dart';
import '../widgets/sample_artwork.dart';
import '../widgets/selection_bars.dart';
import '../widgets/slideshow_setup_sheet.dart';
import 'crop_editor_screen.dart';

class MediaViewerScreen extends StatefulWidget {
  const MediaViewerScreen({
    super.key,
    required this.controller,
    required this.albumId,
    required this.albumTitle,
    required this.items,
    required this.initialIndex,
    this.autoPlaySlideshow = false,
  });

  final GalleryController controller;
  final String albumId;
  final String albumTitle;
  final List<MediaItem> items;
  final int initialIndex;
  final bool autoPlaySlideshow;

  @override
  State<MediaViewerScreen> createState() => _MediaViewerScreenState();
}

enum _ViewerDragMode { none, freeExit, details }

class _MediaViewerScreenState extends State<MediaViewerScreen>
    with TickerProviderStateMixin {
  late final PageController _pageController;
  late List<MediaItem> _items;
  late int _currentIndex;
  late final ValueNotifier<int> _activeIndexNotifier;
  late final ValueNotifier<double> _scrubPositionNotifier;
  late double _scrubPosition;
  bool _isScrubbingCarousel = false;
  final ValueNotifier<bool> _chromeVisibleNotifier = ValueNotifier(true);
  bool get _showChrome => _chromeVisibleNotifier.value;
  set _showChrome(bool value) {
    if (_chromeVisibleNotifier.value != value) {
      _chromeVisibleNotifier.value = value;
    }
  }

  Offset _dismissOffset = Offset.zero;
  final ValueNotifier<Offset> _dismissOffsetNotifier = ValueNotifier(
    Offset.zero,
  );
  final ValueNotifier<double> _detailsProgressNotifier = ValueNotifier(0.0);
  final ValueNotifier<bool> _pagerLockedNotifier = ValueNotifier(false);
  final ScrollController _detailsScrollController = ScrollController();
  _ViewerDragMode _dragMode = _ViewerDragMode.none;
  int? _activePointerId;
  int _pointerCount = 0;
  bool _didDragInGesture = false;
  VelocityTracker? _velocityTracker;
  bool _viewerZoomed = false;
  late final AnimationController _dismissController;
  late final AnimationController _detailsController;
  late final AnimationController _zoomController;
  double _detailsStartProgress = 0.0;
  double _detailsDragDeltaY = 0.0;
  double _detailsAnimStart = 0.0;
  double _detailsAnimEnd = 0.0;
  int? _sheetDragPointerId;
  bool _sheetHandedOffToClose = false;
  double _sheetDragDeltaY = 0.0;
  VelocityTracker? _sheetVelocityTracker;
  final TransformationController _transformationController =
      TransformationController();
  bool _playing = false;
  bool _shuffle = false;
  SlideshowTransition _slideshowTransition = SlideshowTransition.none;
  int _slideGeneration = 0;
  final Map<String, Uint8List> _slideshowImageBytes = <String, Uint8List>{};
  bool _slideAdvanceInFlight = false;
  bool _isSyncingFromScrubber = false;
  bool _popAfterDismissAnimation = false;
  Timer? _timer;
  Timer? _scrubJumpTimer;
  int? _pendingScrubPage;

  // Lightweight non-destructive preview edit state per item id
  final Map<String, int> _quarterTurns = {};
  final Map<String, bool> _flipped = {};

  @override
  void initState() {
    super.initState();
    // Start in the normal interactive preview state. Chrome fades without
    // changing the layout reserved by the viewer.
    _showChrome = true;
    _dismissController =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 240),
          )
          ..addListener(() {
            _dismissOffsetNotifier.value = _renderDismissOffset;
          })
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed &&
                _popAfterDismissAnimation &&
                mounted) {
              _popAfterDismissAnimation = false;
              Navigator.of(context).pop();
            }
          });
    _detailsController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 260),
        )..addListener(() {
          final t = Curves.easeOutCubic.transform(_detailsController.value);
          _detailsProgressNotifier.value =
              ui.lerpDouble(_detailsAnimStart, _detailsAnimEnd, t) ?? 0.0;
        });
    _zoomController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(_applyZoomAnimation);
    _transformationController.addListener(_handleTransformationChanged);
    _items = widget.items
        .where((item) => item.assetEntity != null)
        .toList(growable: true);
    _shuffle = widget.controller.settings.slideshowShuffle;
    _slideshowTransition = widget.controller.settings.slideshowTransition;
    _currentIndex = widget.initialIndex.clamp(
      0,
      (_items.length - 1).clamp(0, 999999),
    );
    _activeIndexNotifier = ValueNotifier<int>(_currentIndex);
    _scrubPosition = _currentIndex.toDouble();
    _scrubPositionNotifier = ValueNotifier<double>(_scrubPosition);
    _pageController = PageController(initialPage: _currentIndex);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _precacheViewerNeighbors(context, _currentIndex);
        if (_items.isNotEmpty) {
          unawaited(
            _prepareSlideshowAsset(context, _items[_currentIndex].assetEntity!),
          );
        }
        _precacheSlideshowNext(context, _currentIndex);
      }
    });
    if (widget.autoPlaySlideshow) {
      unawaited(_toggleSlideshow());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scrubJumpTimer?.cancel();
    _chromeVisibleNotifier.dispose();
    _editingShortcutsNotifier.dispose();
    _dismissOffsetNotifier.dispose();
    _detailsProgressNotifier.dispose();
    _pagerLockedNotifier.dispose();
    _detailsScrollController.dispose();
    _activeIndexNotifier.dispose();
    _scrubPositionNotifier.dispose();
    _dismissController.dispose();
    _detailsController.dispose();
    _zoomController.dispose();
    _transformationController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  Offset get _renderDismissOffset => _dismissController.isAnimating
      ? Offset.lerp(
          _dismissAnimationStart,
          _dismissAnimationEnd,
          Curves.easeOutCubic.transform(_dismissController.value),
        )!
      : _dismissOffset;

  void _handleTransformationChanged() {
    final scale = _transformationController.value.getMaxScaleOnAxis();
    final zoomed = scale > 1.02;
    if (zoomed != _viewerZoomed && mounted) {
      setState(() => _viewerZoomed = zoomed);
    }
  }

  void _applyZoomAnimation() {
    // The controller's value is read once per frame; Matrix4Tween keeps the
    // gesture focal point stable while the animation runs.
    if (_zoomAnimation != null) {
      _transformationController.value = _zoomAnimation!.lerp(
        Curves.easeOutCubic.transform(_zoomController.value),
      );
    }
  }

  Matrix4Tween? _zoomAnimation;

  void _animateZoom(Offset focalPoint) {
    final current = _transformationController.value.clone();
    final currentScale = current.getMaxScaleOnAxis();
    final targetScale = currentScale > 1.02 ? 1.0 : 2.5;
    final target = targetScale == 1.0
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translate(focalPoint.dx, focalPoint.dy)
            ..scale(targetScale)
            ..translate(-focalPoint.dx, -focalPoint.dy));
    _zoomAnimation = Matrix4Tween(begin: current, end: target);
    _zoomController.forward(from: 0);
  }

  Widget _interactivePhoto({required Widget child}) {
    return GestureDetector(
      onDoubleTapDown: (details) =>
          _doubleTapFocalPoint = details.localPosition,
      onDoubleTap: () => _animateZoom(_doubleTapFocalPoint),
      child: InteractiveViewer(
        transformationController: _transformationController,
        minScale: 1.0,
        maxScale: 4.5,
        panEnabled: _viewerZoomed,
        scaleEnabled: true,
        boundaryMargin: EdgeInsets.zero,
        child: child,
      ),
    );
  }

  Offset _doubleTapFocalPoint = Offset.zero;

  Offset _dismissAnimationStart = Offset.zero;
  Offset _dismissAnimationEnd = Offset.zero;
  Offset _dismissCandidateDelta = Offset.zero;

  double _detailsSheetHeight(BuildContext context) {
    final screenH = MediaQuery.sizeOf(context).height;
    final topBand = MediaQuery.paddingOf(context).top + 56.0;
    return (screenH - topBand).clamp(440.0, screenH * 0.92);
  }

  Future<void> _animateDetailsTo(double target) async {
    if (!mounted) return;
    _detailsAnimStart = _detailsProgressNotifier.value;
    _detailsAnimEnd = target.clamp(0.0, 1.0);
    if ((_detailsAnimStart - _detailsAnimEnd).abs() < 0.001) {
      _detailsProgressNotifier.value = _detailsAnimEnd;
      if (_detailsAnimEnd == 0.0) {
        _showChrome = true;
        if (_detailsScrollController.hasClients) {
          _detailsScrollController.jumpTo(0);
        }
      }
      return;
    }
    _detailsController.duration = Duration(
      milliseconds: target > _detailsAnimStart ? 260 : 230,
    );
    await _detailsController.forward(from: 0);
    if (mounted && _detailsAnimEnd == 0.0) {
      _showChrome = true;
      if (_detailsScrollController.hasClients) {
        _detailsScrollController.jumpTo(0);
      }
    }
  }

  void _onViewerPointerDown(PointerDownEvent event) {
    _pointerCount++;
    if (_pointerCount > 1) {
      // Multi-touch (pinch-to-zoom): cancel any single-finger drag
      _activePointerId = null;
      _velocityTracker = null;
      if (_dragMode == _ViewerDragMode.freeExit) {
        _dragMode = _ViewerDragMode.none;
        _pagerLockedNotifier.value = false;
        _animateFreeExitBack();
      } else if (_dragMode == _ViewerDragMode.details) {
        _dragMode = _ViewerDragMode.none;
        _pagerLockedNotifier.value = false;
      }
      return;
    }
    if (_viewerZoomed ||
        _isScrubbingCarousel ||
        _dismissController.isAnimating ||
        _detailsController.isAnimating) {
      return;
    }
    _activePointerId = event.pointer;
    _dragMode = _ViewerDragMode.none;
    _didDragInGesture = false;
    _dismissCandidateDelta = Offset.zero;
    _detailsStartProgress = _detailsProgressNotifier.value;
    _detailsDragDeltaY = 0.0;
    _velocityTracker = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
  }

  void _onViewerPointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointerId || _pointerCount != 1) return;
    if (_viewerZoomed ||
        _isScrubbingCarousel ||
        _dismissController.isAnimating ||
        _detailsController.isAnimating) {
      return;
    }
    _velocityTracker?.addPosition(event.timeStamp, event.position);

    if (_dragMode == _ViewerDragMode.none) {
      _dismissCandidateDelta += event.delta;
      final absDx = _dismissCandidateDelta.dx.abs();
      final absDy = _dismissCandidateDelta.dy.abs();
      if (absDx > 16 && absDx > absDy * 1.35 && _detailsStartProgress == 0.0) {
        // Horizontal page swipe owned by PageView
        _activePointerId = null;
        return;
      }
      if (absDy > 8 &&
          (_dismissCandidateDelta.dy > 0
              ? absDy > absDx * 0.75
              : absDy > absDx * 1.15)) {
        _didDragInGesture = true;
        _pagerLockedNotifier.value = true;
        _showChrome = false;
        if (_detailsStartProgress > 0.0 || _dismissCandidateDelta.dy < 0) {
          _dragMode = _ViewerDragMode.details;
          _detailsDragDeltaY = _dismissCandidateDelta.dy;
          final sheetHeight = _detailsSheetHeight(context);
          _detailsProgressNotifier.value =
              (_detailsStartProgress - (_detailsDragDeltaY / sheetHeight))
                  .clamp(0.0, 1.0);
        } else {
          _dragMode = _ViewerDragMode.freeExit;
          _dismissOffset = _dismissCandidateDelta;
          _dismissOffsetNotifier.value = _dismissOffset;
        }
      }
      return;
    }

    if (_dragMode == _ViewerDragMode.details) {
      _detailsDragDeltaY += event.delta.dy;
      final sheetHeight = _detailsSheetHeight(context);
      _detailsProgressNotifier.value =
          (_detailsStartProgress - (_detailsDragDeltaY / sheetHeight)).clamp(
            0.0,
            1.0,
          );
      return;
    }

    if (_dragMode == _ViewerDragMode.freeExit) {
      // Free 360-degree omnidirectional drag: track dx and dy freely
      _dismissOffset += event.delta;
      _dismissOffsetNotifier.value = _dismissOffset;
    }
  }

  Future<void> _animateFreeExitBack() async {
    _dismissAnimationStart = _dismissOffset;
    _dismissAnimationEnd = Offset.zero;
    _dismissController.duration = const Duration(milliseconds: 220);
    await _dismissController.forward(from: 0);
    if (mounted) {
      _dismissOffset = Offset.zero;
      _dismissOffsetNotifier.value = Offset.zero;
      _showChrome = true;
    }
  }

  Future<void> _onViewerPointerUp(PointerEvent event) async {
    _pointerCount = math.max(0, _pointerCount - 1);
    if (event.pointer != _activePointerId) return;
    _activePointerId = null;
    final mode = _dragMode;
    _dragMode = _ViewerDragMode.none;
    _pagerLockedNotifier.value = false;
    final velocity =
        _velocityTracker?.getVelocity().pixelsPerSecond ?? Offset.zero;
    _velocityTracker = null;

    if (mode == _ViewerDragMode.none) return;

    if (mode == _ViewerDragMode.details) {
      final p = _detailsProgressNotifier.value;
      final shouldOpen = velocity.dy < -380 || (velocity.dy <= 340 && p > 0.22);
      if (shouldOpen) {
        HapticFeedback.lightImpact();
        await _animateDetailsTo(1.0);
      } else {
        await _animateDetailsTo(0.0);
      }
      return;
    }

    // Free 360-degree exit release
    final distance = _dismissOffset.distance;
    final shouldDismiss = distance > 105 || velocity.distance > 750;
    if (shouldDismiss) {
      HapticFeedback.lightImpact();
      final screenH = MediaQuery.sizeOf(context).height;
      final unit = distance > 0
          ? _dismissOffset / distance
          : (velocity.distance > 0
                ? velocity / velocity.distance
                : const Offset(0, 1));
      _dismissAnimationStart = _dismissOffset;
      _dismissAnimationEnd =
          _dismissOffset +
          (velocity.distance > 200 ? velocity * 0.16 : unit * (screenH * 0.45));
      _dismissController.duration = const Duration(milliseconds: 200);
      _popAfterDismissAnimation = true;
      _dismissController.forward(from: 0);
      return;
    }
    await _animateFreeExitBack();
  }

  void _onSheetPointerDown(PointerDownEvent event) {
    if (_detailsProgressNotifier.value < 0.95) return;
    _sheetDragPointerId = event.pointer;
    _sheetHandedOffToClose = false;
    _sheetDragDeltaY = 0.0;
    _sheetVelocityTracker = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
  }

  void _onSheetPointerMove(PointerMoveEvent event) {
    if (event.pointer != _sheetDragPointerId) return;
    _sheetVelocityTracker?.addPosition(event.timeStamp, event.position);
    final atTop =
        !_detailsScrollController.hasClients ||
        _detailsScrollController.offset <= 0.5;
    if (!_sheetHandedOffToClose) {
      if (atTop && event.delta.dy > 0) {
        _sheetHandedOffToClose = true;
        _sheetDragDeltaY = event.delta.dy;
      } else {
        return;
      }
    } else {
      _sheetDragDeltaY += event.delta.dy;
    }
    final sheetHeight = _detailsSheetHeight(context);
    _detailsProgressNotifier.value = (1.0 - (_sheetDragDeltaY / sheetHeight))
        .clamp(0.0, 1.0);
  }

  Future<void> _onSheetPointerUp(PointerEvent event) async {
    if (event.pointer != _sheetDragPointerId) return;
    _sheetDragPointerId = null;
    final velocity =
        _sheetVelocityTracker?.getVelocity().pixelsPerSecond ?? Offset.zero;
    _sheetVelocityTracker = null;
    if (!_sheetHandedOffToClose) return;
    _sheetHandedOffToClose = false;
    final p = _detailsProgressNotifier.value;
    if (p < 0.78 || velocity.dy > 380) {
      await _animateDetailsTo(0.0);
    } else {
      await _animateDetailsTo(1.0);
    }
  }

  void _publishActiveIndex(int index) {
    final safeIndex = index.clamp(0, _items.length - 1);
    _currentIndex = safeIndex;
    if (_activeIndexNotifier.value != safeIndex) {
      _activeIndexNotifier.value = safeIndex;
    }
  }

  void _setScrubPosition(double position) {
    _scrubPosition = position;
    _scrubPositionNotifier.value = position;
  }

  int _viewerDecodeWidth(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return (size.width * dpr).round().clamp(1080, 1440);
  }

  void _precacheViewerNeighbors(BuildContext context, int center) {
    final decodeWidth = _viewerDecodeWidth(context);
    final batchAssets = <AssetEntity>[];
    for (final offset in const [-2, -1, 1, 2]) {
      final index = center + offset;
      if (index < 0 || index >= _items.length) continue;
      final asset = _items[index].assetEntity;
      if (asset != null) batchAssets.add(asset);
    }
    if (batchAssets.isNotEmpty) {
      DeviceFullImage.warmPaths(batchAssets);
    }
    for (final offset in const [-1, 1, 2]) {
      final index = center + offset;
      if (index < 0 || index >= _items.length) continue;
      final asset = _items[index].assetEntity;
      if (asset == null) continue;
      unawaited(_precacheViewerItem(context, asset, decodeWidth, index));
    }
  }

  Future<void> _precacheViewerItem(
    BuildContext context,
    AssetEntity asset,
    int cacheWidth,
    int targetIndex,
  ) async {
    try {
      if (!context.mounted) return;
      if ((targetIndex - _currentIndex).abs() > 2) return;
      await DeviceFullImage.preload(context, asset, cacheWidth: cacheWidth);
    } catch (_) {
      // A missing asset should not interrupt adjacent-page prewarming.
    }
  }

  Future<void> _toggleSlideshow() async {
    if (_items.isEmpty) return;
    if (!_playing) {
      final asset = _items[_currentIndex].assetEntity;
      if (asset != null) {
        final ready = await _prepareSlideshowAsset(context, asset);
        if (!ready) return;
      }
      if (!mounted) return;
    }
    setState(() {
      _playing = !_playing;
    });
    _timer?.cancel();
    if (_playing) {
      _timer = Timer.periodic(
        Duration(seconds: widget.controller.settings.slideshowIntervalSeconds),
        (_) {
          if (!mounted || _items.isEmpty) return;
          if (!_shuffle &&
              !_loopEnabled &&
              _currentIndex >= _items.length - 1) {
            setState(() => _playing = false);
            _timer?.cancel();
            return;
          }
          unawaited(
            _advanceSlideshowIndex(
              _shuffle
                  ? math.Random().nextInt(_items.length) - _currentIndex
                  : 1,
            ),
          );
        },
      );
    }
  }

  Future<void> _advanceSlideshowIndex(int delta) async {
    if (_items.isEmpty) return;
    if (_slideAdvanceInFlight) return;
    var next = _currentIndex + delta;
    if (_shuffle && delta.abs() == 1) {
      next = math.Random().nextInt(_items.length);
    }
    if (_loopEnabled) {
      next %= _items.length;
      if (next < 0) next += _items.length;
    } else if (next < 0 || next >= _items.length) {
      return;
    }
    if (next == _currentIndex) return;
    final nextAsset = _items[next].assetEntity;
    if (nextAsset == null) return;
    _slideAdvanceInFlight = true;
    final ready = await _prepareSlideshowAsset(context, nextAsset);
    _slideAdvanceInFlight = false;
    if (!ready) return;
    if (!mounted) return;
    setState(() {
      _currentIndex = next;
      _slideGeneration++;
    });
    _publishActiveIndex(next);
    _setScrubPosition(next.toDouble());
    _precacheSlideshowNext(context, next);
  }

  bool get _loopEnabled => widget.controller.settings.slideshowLoop;

  Future<bool> _prepareSlideshowAsset(
    BuildContext context,
    AssetEntity asset,
  ) async {
    if (_slideshowImageBytes.containsKey(asset.id)) return true;
    final bytes = await _loadSlideshowBytes(asset);
    if (bytes == null || !context.mounted) return false;
    _slideshowImageBytes[asset.id] = bytes;
    await precacheImage(MemoryImage(bytes), context);
    return true;
  }

  void _precacheSlideshowNext(BuildContext context, int index) {
    if (_items.isEmpty) return;
    final next = index + 1 < _items.length
        ? index + 1
        : (_loopEnabled ? 0 : -1);
    if (next < 0) return;
    final asset = _items[next].assetEntity;
    if (asset == null) return;
    unawaited(_prepareSlideshowAsset(context, asset));
  }

  Future<void> _showSlideshowOptions(SolariumPalette palette) async {
    final start = await showSlideshowSetupSheet(
      context: context,
      controller: widget.controller,
      palette: palette,
    );
    if (!mounted || !start) return;
    _shuffle = widget.controller.settings.slideshowShuffle;
    _slideshowTransition = widget.controller.settings.slideshowTransition;
    if (_playing) {
      _timer?.cancel();
      _timer = null;
      await _toggleSlideshow();
    } else {
      await _toggleSlideshow();
    }
  }

  MediaItem _resolveLiveItem(GalleryController ctrl) =>
      _resolveLiveItemAt(ctrl, _currentIndex);

  MediaItem _findLiveMediaItem(GalleryController ctrl, MediaItem base) {
    final targetAlbumId = base.sourceAlbumId ?? widget.albumId;
    MediaItem? found;
    final directAlbum = ctrl.findAlbumById(targetAlbumId);
    if (directAlbum != null) {
      found = directAlbum.items.where((m) => m.id == base.id).firstOrNull;
    }
    if (found == null) {
      for (final album in ctrl.allAlbums) {
        found = album.items.where((m) => m.id == base.id).firstOrNull;
        if (found != null) break;
        for (final child in album.groupedAlbums) {
          found = child.items.where((m) => m.id == base.id).firstOrNull;
          if (found != null) break;
        }
        if (found != null) break;
      }
    }
    found ??= ctrl.exploreMediaItems.where((m) => m.id == base.id).firstOrNull;
    final resolved = found ?? base;
    final customTitle = ctrl.customMediaTitleFor(base.id);
    if (customTitle != null &&
        customTitle.isNotEmpty &&
        customTitle != resolved.title) {
      return resolved.copyWith(title: customTitle);
    }
    return resolved;
  }

  MediaItem _resolveLiveItemAt(GalleryController ctrl, int index) {
    final safeIndex = index.clamp(0, _items.length - 1);
    return _findLiveMediaItem(ctrl, _items[safeIndex]);
  }

  void _syncItemFromController(GalleryController ctrl, String mediaId) {
    final idx = _items.indexWhere((m) => m.id == mediaId);
    if (idx == -1) return;
    final live = _findLiveMediaItem(ctrl, _items[idx]);
    if (live.title != _items[idx].title && mounted) {
      setState(() => _items[idx] = live);
    }
  }

  String _effectiveAlbumId(MediaItem item) =>
      item.sourceAlbumId ?? widget.albumId;

  bool _editingShortcuts = false;
  final ValueNotifier<bool> _editingShortcutsNotifier = ValueNotifier(false);

  static const _shortcutMeta = <String, (IconData, String)>{
    'share': (Icons.ios_share_rounded, 'Share'),
    'favorite': (Icons.favorite_border_rounded, 'Favorite'),
    'details': (Icons.info_outline_rounded, 'Details'),
    'edit': (Icons.tune_rounded, 'Edit'),
    'slideshow': (Icons.slideshow_rounded, 'Slideshow'),
  };

  void _setEditingShortcuts(bool value) {
    HapticFeedback.mediumImpact();
    setState(() => _editingShortcuts = value);
    _editingShortcutsNotifier.value = value;
  }

  void _runShortcut(
    String id,
    GalleryController ctrl,
    SolariumPalette palette,
  ) {
    final item = _resolveLiveItem(ctrl);
    switch (id) {
      case 'share':
        ctrl.shareItems([item]);
      case 'favorite':
        ctrl.toggleMediaFavorite(_effectiveAlbumId(item), item.id);
      case 'details':
        _showDetailsDialog(palette, item);
      case 'edit':
        _showEditSheet(palette, item);
      case 'slideshow':
        _toggleSlideshow();
    }
  }

  Widget _buildShortcutTray(GalleryController ctrl, SolariumPalette palette) {
    final active = ctrl.viewerShortcuts;
    return Material(
      color: const Color(0xFF1E1E24),
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Tap to add or remove shortcuts (max 2)',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: ctrl.resetViewerShortcuts,
                  child: const Text('Reset'),
                ),
                FilledButton(
                  onPressed: () => _setEditingShortcuts(false),
                  child: const Text('Done'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in _shortcutMeta.entries)
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      ctrl.toggleViewerShortcut(entry.key);
                    },
                    child: Wiggle(
                      seed: entry.key.length,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: active.contains(entry.key)
                              ? Colors.white.withValues(alpha: 0.3)
                              : Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(18),
                          border: active.contains(entry.key)
                              ? Border.all(color: Colors.white, width: 1.5)
                              : null,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(entry.value.$1, color: Colors.white, size: 18),
                            const SizedBox(width: 6),
                            Text(
                              entry.value.$2,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openOverflowMenu(
    GalleryController ctrl,
    SolariumPalette palette,
  ) async {
    final item = _resolveLiveItem(ctrl);
    if (_isInTrash(ctrl, item)) {
      _openTrashActions(ctrl, palette, item);
      return;
    }
    final albumId = _effectiveAlbumId(item);
    await showMediaViewerOverflowMenu(
      context: context,
      controller: ctrl,
      palette: palette,
      item: item,
      isSlideshowPlaying: _playing,
      onShare: () => ctrl.shareItems([item]),
      onToggleFavorite: () {
        HapticFeedback.lightImpact();
        ctrl.toggleMediaFavorite(albumId, item.id);
      },
      onCopy: () async {
        final target = await showTargetAlbumPickerSheet(
          context: context,
          controller: ctrl,
          palette: palette,
          title: 'Copy to album',
        );
        if (target == null) return;
        await ctrl.copyItemsToAlbum(albumId, {item.id}, target.id);
        if (mounted) {
          showSolariumToast(context, 'Copied to ${target.title}', bottom: 110);
        }
      },
      onMove: () async {
        final target = await showTargetAlbumPickerSheet(
          context: context,
          controller: ctrl,
          palette: palette,
          title: 'Move to album',
          excludeAlbumId: albumId,
        );
        if (target == null) return;
        await ctrl.moveItemsToAlbum(albumId, {item.id}, target.id);
        if (!mounted) return;
        showSolariumToast(context, 'Moved to ${target.title}', bottom: 110);
        _removeItemAtCurrentIndex();
      },
      onRename: () async {
        final nextName = await showSolariumRenameDialog(
          context: context,
          palette: palette,
          title: 'Rename media',
          initialValue: GalleryController.extractMediaBaseTitle(item),
        );
        if (nextName == null) return;
        ctrl.renameMediaItem(albumId, item.id, nextName);
        _syncItemFromController(ctrl, item.id);
      },
      onEdit: () => _showEditSheet(palette, item),
      onToggleSlideshow: _toggleSlideshow,
      onConfigureSlideshow: () => _showSlideshowOptions(palette),
      onShowDetails: () => _showDetailsDialog(palette, item),
      onDelete: () async {
        final inTrash =
            widget.albumTitle == 'Trash' ||
            ctrl.trashItems.any((m) => m.id == item.id);
        if (!ctrl.settings.deleteInstantly) {
          final confirmed = await showSolariumDeleteConfirmation(
            context: context,
            palette: palette,
            title: inTrash
                ? 'Delete "${item.title}" permanently?'
                : 'Delete "${item.title}"?',
            message: inTrash
                ? 'This item will be permanently deleted and cannot be recovered.'
                : 'This item will be moved to Trash.',
            confirmLabel: inTrash ? 'Delete permanently' : 'Delete',
          );
          if (!confirmed || !mounted) return;
        }
        final ok = inTrash
            ? await ctrl.permanentlyDeleteTrashItems({item.id})
            : await ctrl.moveItemsToTrash(albumId, {item.id});
        if (!mounted) return;
        if (!ok) {
          showSolariumToast(
            context,
            'Could not delete ${item.title}',
            bottom: 110,
          );
          return;
        }
        showSolariumToast(
          context,
          inTrash
              ? 'Deleted ${item.title} permanently'
              : 'Moved ${item.title} to Trash',
          bottom: 110,
        );
        _removeItemAtCurrentIndex();
      },
      onDeleteInstantly: !ctrl.settings.deleteInstantly
          ? null
          : () async {
        final ok = await ctrl.permanentlyDeleteMediaItem(albumId, item);
        if (!mounted) return;
        if (!ok) {
          showSolariumToast(
            context,
            'Could not delete ${item.title}',
            bottom: 110,
          );
          return;
        }
        showSolariumToast(
          context,
          'Deleted ${item.title} permanently',
          bottom: 110,
        );
        _removeItemAtCurrentIndex();
      },
      onRestore: !_isInTrash(ctrl, item)
          ? null
          : () async {
              await ctrl.restoreTrashItems({item.id});
              if (!mounted) return;
              showSolariumToast(context, 'Restored ${item.title}', bottom: 110);
              _removeItemAtCurrentIndex();
            },
    );
  }

  void _openTrashActions(
    GalleryController ctrl,
    SolariumPalette palette,
    MediaItem item,
  ) {
    showSolariumTrashActionsSheet(
      context: context,
      palette: palette,
      onRestore: () async {
        await ctrl.restoreTrashItems({item.id});
        if (!mounted) return;
        showSolariumToast(context, 'Restored ${item.title}', bottom: 110);
        _removeItemAtCurrentIndex();
      },
      onDeletePermanently: () async {
        final ok = await ctrl.permanentlyDeleteTrashItems({item.id});
        if (!mounted) return;
        if (!ok) {
          showSolariumToast(
            context,
            'Could not delete ${item.title}',
            bottom: 110,
          );
          return;
        }
        showSolariumToast(
          context,
          'Deleted ${item.title} permanently',
          bottom: 110,
        );
        _removeItemAtCurrentIndex();
      },
    );
  }

  bool _isInTrash(GalleryController ctrl, MediaItem item) =>
      widget.albumTitle == 'Trash' ||
      ctrl.trashItems.any((m) => m.id == item.id);

  void _removeItemAtCurrentIndex() {
    if (_items.length <= 1) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _items.removeAt(_currentIndex);
      if (_currentIndex >= _items.length) {
        _currentIndex = _items.length - 1;
      }
      _publishActiveIndex(_currentIndex);
      _setScrubPosition(_currentIndex.toDouble());
    });
    _pageController.jumpToPage(_currentIndex);
  }

  Future<void> _showEditSheet(SolariumPalette palette, MediaItem item) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            CropEditorScreen(controller: widget.controller, item: item),
      ),
    );
  }

  Future<void> _showDetailsDialog(
    SolariumPalette palette,
    MediaItem item,
  ) async {
    final ctrl = widget.controller;
    final albumId = _effectiveAlbumId(item);
    await showMediaDetailsSheet(
      context: context,
      palette: palette,
      item: item,
      albumTitle: widget.albumTitle,
      description: ctrl.mediaDescription(item.id),
      onDescriptionChanged: (value) => ctrl.setMediaDescription(item.id, value),
      onShare: () async {
        await ctrl.shareItems([item]);
        if (mounted)
          showSolariumToast(context, 'Shared ${item.title}', bottom: 110);
      },
      onCopyClipboard: () async {
        final file = await item.assetEntity?.file;
        await Clipboard.setData(ClipboardData(text: file?.path ?? item.id));
        if (mounted)
          showSolariumToast(context, 'Copied media reference', bottom: 110);
      },
      onHide: () async {
        ctrl.hideMediaItems(albumId, {item.id});
        if (mounted) {
          showSolariumToast(context, 'Hidden ${item.title}', bottom: 110);
          _removeItemAtCurrentIndex();
        }
      },
      onUseAs: () async {
        await ctrl.useMediaAs(item);
        if (mounted) showSolariumToast(context, 'Opened Use as', bottom: 110);
      },
      onCopy: () async {
        final target = await showTargetAlbumPickerSheet(
          context: context,
          controller: ctrl,
          palette: palette,
          title: 'Copy to album',
        );
        if (target == null) return;
        await ctrl.copyItemsToAlbum(albumId, {item.id}, target.id);
        if (mounted)
          showSolariumToast(context, 'Copied to ${target.title}', bottom: 110);
      },
      onMove: () async {
        final target = await showTargetAlbumPickerSheet(
          context: context,
          controller: ctrl,
          palette: palette,
          title: 'Move to album',
          excludeAlbumId: albumId,
        );
        if (target == null) return;
        await ctrl.moveItemsToAlbum(albumId, {item.id}, target.id);
        if (mounted) {
          showSolariumToast(context, 'Moved to ${target.title}', bottom: 110);
          _removeItemAtCurrentIndex();
        }
      },
      onEdit: () async => _showEditSheet(palette, item),
      onAddToFolder: () async {
        final target = await showTargetAlbumPickerSheet(
          context: context,
          controller: ctrl,
          palette: palette,
          title: 'Add to folder',
        );
        if (target == null) return;
        await ctrl.copyItemsToAlbum(albumId, {item.id}, target.id);
        if (mounted) {
          showSolariumToast(context, 'Added to ${target.title}', bottom: 110);
        }
      },
      onRename: (value) async {
        ctrl.renameMediaItem(albumId, item.id, value);
        _syncItemFromController(ctrl, item.id);
        final updatedIdx = _items.indexWhere((m) => m.id == item.id);
        final updatedTitle = updatedIdx != -1
            ? _resolveLiveItemAt(ctrl, updatedIdx).title
            : null;
        if (mounted) showSolariumToast(context, 'Renamed media', bottom: 110);
        return updatedTitle;
      },
      onDateChanged: (value) async {
        final file = await item.assetEntity?.file;
        await ctrl.setMediaDateOverride(item.id, value, path: file?.path);
        if (mounted)
          showSolariumToast(context, 'Date and time updated', bottom: 110);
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

  Widget _buildSlideshowCanvas(
    BuildContext context,
    double topClearance,
    double bottomClearance,
  ) {
    final media = _items[_currentIndex];
    final asset = media.assetEntity;
    if (asset == null) return const SizedBox.shrink();
    Widget slide = _interactivePhoto(
      child: _SlideshowAssetImage(
        asset: asset,
        cachedBytes: _slideshowImageBytes[asset.id],
      ),
    );
    final turns = _quarterTurns[media.id] ?? 0;
    if (turns != 0) {
      slide = RotatedBox(quarterTurns: turns, child: slide);
    }
    if (_flipped[media.id] ?? false) {
      slide = Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(-1, 1, 1),
        child: slide,
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(0, topClearance, 0, bottomClearance),
      child: AnimatedSwitcher(
        duration: switch (_slideshowTransition) {
          SlideshowTransition.none => Duration.zero,
          SlideshowTransition.fade => const Duration(milliseconds: 600),
          SlideshowTransition.slide => const Duration(milliseconds: 500),
          SlideshowTransition.zoom => const Duration(milliseconds: 600),
        },
        switchInCurve: Curves.easeInOut,
        switchOutCurve: Curves.easeInOut,
        transitionBuilder: (child, animation) {
          switch (_slideshowTransition) {
            case SlideshowTransition.fade:
              return FadeTransition(opacity: animation, child: child);
            case SlideshowTransition.slide:
              return SlideTransition(
                position: animation.drive(
                  Tween(begin: const Offset(1, 0), end: Offset.zero),
                ),
                child: child,
              );
            case SlideshowTransition.zoom:
              return FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  scale: animation.drive(Tween(begin: 1.0, end: 1.08)),
                  child: child,
                ),
              );
            case SlideshowTransition.none:
              return child;
          }
        },
        child: KeyedSubtree(
          key: ValueKey('${media.id}_$_slideGeneration'),
          child: slide,
        ),
      ),
    );
  }

  Widget _buildEmbeddedDetailsSheet(
    GalleryController ctrl,
    SolariumPalette palette,
    MediaItem item,
    bool scrollEnabled,
  ) {
    final albumId = _effectiveAlbumId(item);
    return Listener(
      onPointerDown: _onSheetPointerDown,
      onPointerMove: _onSheetPointerMove,
      onPointerUp: _onSheetPointerUp,
      onPointerCancel: _onSheetPointerUp,
      child: MediaDetailsSheet(
        key: ValueKey('details_${item.id}'),
        palette: palette,
        item: item,
        albumTitle: widget.albumTitle,
        description: ctrl.mediaDescription(item.id),
        onDescriptionChanged: (value) =>
            ctrl.setMediaDescription(item.id, value),
        onClose: () => _animateDetailsTo(0.0),
        scrollController: _detailsScrollController,
        scrollEnabled: scrollEnabled,
        onShare: () async {
          await ctrl.shareItems([item]);
          if (mounted) {
            showSolariumToast(context, 'Shared ${item.title}', bottom: 110);
          }
        },
        onCopyClipboard: () async {
          final file = await item.assetEntity?.file;
          await Clipboard.setData(ClipboardData(text: file?.path ?? item.id));
          if (mounted) {
            showSolariumToast(context, 'Copied media reference', bottom: 110);
          }
        },
        onHide: () async {
          ctrl.hideMediaItems(albumId, {item.id});
          if (mounted) {
            unawaited(_animateDetailsTo(0.0));
            showSolariumToast(context, 'Hidden ${item.title}', bottom: 110);
            _removeItemAtCurrentIndex();
          }
        },
        onUseAs: () async {
          await ctrl.useMediaAs(item);
          if (mounted) showSolariumToast(context, 'Opened Use as', bottom: 110);
        },
        onCopy: () async {
          final target = await showTargetAlbumPickerSheet(
            context: context,
            controller: ctrl,
            palette: palette,
            title: 'Copy to album',
          );
          if (target == null) return;
          await ctrl.copyItemsToAlbum(albumId, {item.id}, target.id);
          if (mounted) {
            showSolariumToast(
              context,
              'Copied to ${target.title}',
              bottom: 110,
            );
          }
        },
        onMove: () async {
          final target = await showTargetAlbumPickerSheet(
            context: context,
            controller: ctrl,
            palette: palette,
            title: 'Move to album',
            excludeAlbumId: albumId,
          );
          if (target == null) return;
          await ctrl.moveItemsToAlbum(albumId, {item.id}, target.id);
          if (mounted) {
            unawaited(_animateDetailsTo(0.0));
            showSolariumToast(context, 'Moved to ${target.title}', bottom: 110);
            _removeItemAtCurrentIndex();
          }
        },
        onEdit: () async => _showEditSheet(palette, item),
        onAddToFolder: () async {
          final target = await showTargetAlbumPickerSheet(
            context: context,
            controller: ctrl,
            palette: palette,
            title: 'Add to folder',
          );
          if (target == null) return;
          await ctrl.copyItemsToAlbum(albumId, {item.id}, target.id);
          if (mounted) {
            showSolariumToast(context, 'Added to ${target.title}', bottom: 110);
          }
        },
        onRename: (value) async {
          ctrl.renameMediaItem(albumId, item.id, value);
          _syncItemFromController(ctrl, item.id);
          final updatedIdx = _items.indexWhere((m) => m.id == item.id);
          final updatedTitle = updatedIdx != -1
              ? _resolveLiveItemAt(ctrl, updatedIdx).title
              : null;
          if (mounted) showSolariumToast(context, 'Renamed media', bottom: 110);
          return updatedTitle;
        },
        onDateChanged: (value) async {
          final file = await item.assetEntity?.file;
          await ctrl.setMediaDateOverride(item.id, value, path: file?.path);
          if (mounted) {
            showSolariumToast(context, 'Date and time updated', bottom: 110);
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final palette = SolariumPalette.fromSettings(
          ctrl.settings,
          MediaQuery.platformBrightnessOf(context),
        );
        final bottomInset = MediaQuery.paddingOf(context).bottom;
        final showCarousel = ctrl.settings.carouselEnabled && _items.length > 1;
        // Reserve fixed chrome clearance even while the overlays are faded
        // out. This keeps the media viewport stationary when chrome toggles.
        final mediaTopClearance = MediaQuery.paddingOf(context).top + 76;
        final mediaBottomClearance = bottomInset + (showCarousel ? 78 : 24);
        final sheetHeight = _detailsSheetHeight(context);

        final mediaViewerChild = Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onViewerPointerDown,
          onPointerMove: _onViewerPointerMove,
          onPointerUp: _onViewerPointerUp,
          onPointerCancel: _onViewerPointerUp,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () {
              if (_didDragInGesture) {
                _didDragInGesture = false;
                return;
              }
              HapticFeedback.selectionClick();
              if (_detailsProgressNotifier.value > 0.1) {
                unawaited(_animateDetailsTo(0.0));
              } else {
                _showChrome = !_showChrome;
              }
            },
            onLongPress: () {
              if (_detailsProgressNotifier.value > 0.1 ||
                  _dragMode != _ViewerDragMode.none) {
                return;
              }
              HapticFeedback.lightImpact();
              final liveItem = _resolveLiveItem(ctrl);
              if (_isInTrash(ctrl, liveItem)) {
                _openTrashActions(ctrl, palette, liveItem);
              } else {
                _openOverflowMenu(ctrl, palette);
              }
            },
            child: _playing
                ? _buildSlideshowCanvas(
                    context,
                    mediaTopClearance,
                    mediaBottomClearance,
                  )
                : ValueListenableBuilder<bool>(
                    valueListenable: _pagerLockedNotifier,
                    builder: (context, pagerLocked, _) => PageView.builder(
                      physics: (_viewerZoomed || pagerLocked)
                          ? const NeverScrollableScrollPhysics()
                          : const PageScrollPhysics(),
                      controller: _pageController,
                      allowImplicitScrolling: true,
                      itemCount: _items.length,
                      onPageChanged: (index) {
                        _transformationController.value = Matrix4.identity();
                        _zoomAnimation = null;
                        _publishActiveIndex(index);
                        _slideGeneration++;
                        if (!_isScrubbingCarousel && !_isSyncingFromScrubber) {
                          _setScrubPosition(index.toDouble());
                          _precacheViewerNeighbors(context, index);
                          _precacheSlideshowNext(context, index);
                        }
                      },
                      itemBuilder: (context, index) {
                        final media = _items[index];
                        final turns = _quarterTurns[media.id] ?? 0;
                        final isFlipped = _flipped[media.id] ?? false;

                        Widget content =
                            (_playing || widget.autoPlaySlideshow) &&
                                media.assetEntity != null
                            ? _SlideshowAssetImage(asset: media.assetEntity!)
                            : MediaArtworkTile(
                                item: media,
                                borderRadius: 0,
                                showBadges: false,
                                thumbnailSize: 720,
                                fullResolution: true,
                                decodeWidth: _viewerDecodeWidth(context),
                                fit: BoxFit.contain,
                              );

                        if (turns != 0) {
                          content = RotatedBox(
                            quarterTurns: turns,
                            child: content,
                          );
                        }
                        if (isFlipped) {
                          content = Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.diagonal3Values(-1.0, 1.0, 1.0),
                            child: content,
                          );
                        }

                        final viewerContent = _interactivePhoto(child: content);
                        return RepaintBoundary(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              0,
                              mediaTopClearance,
                              0,
                              mediaBottomClearance,
                            ),
                            child: viewerContent,
                          ),
                        );
                      },
                    ),
                  ),
          ),
        );

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_detailsProgressNotifier.value > 0.1) {
              unawaited(_animateDetailsTo(0.0));
              return;
            }
            Navigator.of(context).pop();
          },
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: ValueListenableBuilder<double>(
              valueListenable: _detailsProgressNotifier,
              child: mediaViewerChild,
              builder: (context, detailsProgress, photoChild) {
                return ValueListenableBuilder<Offset>(
                  valueListenable: _dismissOffsetNotifier,
                  child: photoChild,
                  builder: (context, _, cachedPhotoChild) {
                    final renderedOffset = _renderDismissOffset;
                    final dragDistance = renderedOffset.distance;
                    final dismissScale = (1.0 - (dragDistance / 850.0) * 0.45)
                        .clamp(0.52, 1.0);
                    final detailsScale = 1.0 - (0.64 * detailsProgress);
                    final mediaScale = dismissScale * detailsScale;
                    final detailsLiftOffset = Offset(
                      0,
                      -(sheetHeight * 0.50) * detailsProgress,
                    );
                    final backgroundOpacity = detailsProgress > 0
                        ? 1.0
                        : (1.0 - (dragDistance / 280.0)).clamp(0.0, 1.0);

                    return Stack(
                      children: [
                        Positioned.fill(
                          child: ColoredBox(
                            color: Colors.black.withValues(
                              alpha: backgroundOpacity,
                            ),
                          ),
                        ),
                        RepaintBoundary(
                          child: Transform.translate(
                            offset: renderedOffset + detailsLiftOffset,
                            child: Transform.scale(
                              scale: mediaScale,
                              child: cachedPhotoChild,
                            ),
                          ),
                        ),
                        if (detailsProgress > 0.001)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxHeight: sheetHeight,
                              ),
                              child: Transform.translate(
                                offset: Offset(
                                  0,
                                  (1.0 - detailsProgress) * sheetHeight,
                                ),
                                child: RepaintBoundary(
                                  child: ValueListenableBuilder<int>(
                                    valueListenable: _activeIndexNotifier,
                                    builder: (context, activeIndex, _) {
                                      final item = _resolveLiveItemAt(
                                        ctrl,
                                        activeIndex,
                                      );
                                      return _buildEmbeddedDetailsSheet(
                                        ctrl,
                                        palette,
                                        item,
                                        detailsProgress >= 0.99,
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: ValueListenableBuilder<bool>(
                            valueListenable: _chromeVisibleNotifier,
                            builder: (context, chromeVisible, _) {
                              final visible =
                                  chromeVisible &&
                                  detailsProgress < 0.05 &&
                                  dragDistance < 8;
                              return IgnorePointer(
                                ignoring: !visible,
                                child: AnimatedOpacity(
                                  opacity: visible ? 1 : 0,
                                  duration: const Duration(milliseconds: 160),
                                  child: SafeArea(
                                    bottom: false,
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        14,
                                        18,
                                        14,
                                        8,
                                      ),
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: ValueListenableBuilder<int>(
                                          valueListenable: _activeIndexNotifier,
                                          builder: (context, activeIndex, _) {
                                            final activeItem =
                                                _resolveLiveItemAt(
                                                  ctrl,
                                                  activeIndex,
                                                );
                                            final titleFontSize =
                                                activeItem.title.length > 48
                                                ? 12.0
                                                : 13.0;
                                            return Column(
                                              mainAxisSize: MainAxisSize.min,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  activeItem.title,
                                                  maxLines: 3,
                                                  softWrap: true,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: Colors.white,
                                                    fontSize: titleFontSize,
                                                    height: 1.2,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                                Text(
                                                  '${activeItem.dateLabel} · ${activeIndex + 1}/${_items.length}',
                                                  style: const TextStyle(
                                                    color: Colors.white70,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ],
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        Positioned(
                          left: 12,
                          right: 12,
                          bottom: bottomInset + 76,
                          child: ValueListenableBuilder<bool>(
                            valueListenable: _editingShortcutsNotifier,
                            builder: (context, editing, _) => editing
                                ? _buildShortcutTray(ctrl, palette)
                                : const SizedBox.shrink(),
                          ),
                        ),
                        Positioned(
                          left: 12,
                          right: 12,
                          bottom: bottomInset + 12,
                          child: ValueListenableBuilder<bool>(
                            valueListenable: _chromeVisibleNotifier,
                            builder: (context, chromeVisible, _) {
                              final visible =
                                  chromeVisible &&
                                  detailsProgress < 0.05 &&
                                  dragDistance < 8;
                              final inTrash = _isInTrash(
                                ctrl,
                                _resolveLiveItem(ctrl),
                              );
                              return IgnorePointer(
                                ignoring: !visible,
                                child: AnimatedOpacity(
                                  opacity: visible ? 1 : 0,
                                  duration: const Duration(milliseconds: 160),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      _ViewerCircleButton(
                                        icon: Icons.arrow_back_rounded,
                                        onTap: () =>
                                            Navigator.of(context).pop(),
                                        onLongPress: inTrash
                                            ? null
                                            : () => _setEditingShortcuts(true),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: showCarousel
                                            ? ValueListenableBuilder<double>(
                                                valueListenable:
                                                    _scrubPositionNotifier,
                                                builder:
                                                    (
                                                      context,
                                                      scrubPosition,
                                                      _,
                                                    ) => MediaCarouselStrip(
                                                      items: _items,
                                                      scrubPosition:
                                                          scrubPosition,
                                                      palette: palette,
                                                      onScrubStart: () {
                                                        _isScrubbingCarousel =
                                                            true;
                                                        DeviceFullImage
                                                                .isScrubbing =
                                                            true;
                                                      },
                                                      onScrubUpdate: (pos) {
                                                        final target = pos
                                                            .round()
                                                            .clamp(
                                                              0,
                                                              _items.length - 1,
                                                            );
                                                        _isSyncingFromScrubber =
                                                            true;
                                                        _setScrubPosition(pos);
                                                        if (target !=
                                                            _currentIndex) {
                                                          _publishActiveIndex(
                                                            target,
                                                          );
                                                          _queueScrubPage(
                                                            target,
                                                          );
                                                        }
                                                        _isSyncingFromScrubber =
                                                            false;
                                                      },
                                                      onScrubEnd: (snapped) {
                                                        _scrubJumpTimer
                                                            ?.cancel();
                                                        _pendingScrubPage =
                                                            null;
                                                        _isSyncingFromScrubber =
                                                            true;
                                                        _setScrubPosition(
                                                          snapped.toDouble(),
                                                        );
                                                        _isScrubbingCarousel =
                                                            false;
                                                        DeviceFullImage
                                                                .isScrubbing =
                                                            false;
                                                        _publishActiveIndex(
                                                          snapped,
                                                        );
                                                        if (_pageController
                                                                .hasClients &&
                                                            (_pageController
                                                                        .page
                                                                        ?.round() ??
                                                                    _currentIndex) !=
                                                                snapped) {
                                                          _pageController
                                                              .jumpToPage(
                                                                snapped,
                                                              );
                                                        }
                                                        _isSyncingFromScrubber =
                                                            false;
                                                        _precacheViewerNeighbors(
                                                          context,
                                                          snapped,
                                                        );
                                                      },
                                                      onTapIndex: (idx) {
                                                        HapticFeedback.selectionClick();
                                                        _publishActiveIndex(
                                                          idx,
                                                        );
                                                        _setScrubPosition(
                                                          idx.toDouble(),
                                                        );
                                                        _pageController
                                                            .animateToPage(
                                                              idx,
                                                              duration:
                                                                  const Duration(
                                                                    milliseconds:
                                                                        240,
                                                                  ),
                                                              curve: Curves
                                                                  .easeOutCubic,
                                                            );
                                                      },
                                                    ),
                                              )
                                            : const SizedBox(height: 68),
                                      ),
                                      const SizedBox(width: 8),
                                      if (!inTrash)
                                        for (final id in ctrl.viewerShortcuts)
                                          if (_shortcutMeta.containsKey(id))
                                            _ViewerCircleButton(
                                              icon: _shortcutMeta[id]!.$1,
                                              wiggle: _editingShortcuts,
                                              onTap: () => _editingShortcuts
                                                  ? ctrl.toggleViewerShortcut(
                                                      id,
                                                    )
                                                  : _runShortcut(
                                                      id,
                                                      ctrl,
                                                      palette,
                                                    ),
                                              onLongPress: () =>
                                                  _setEditingShortcuts(true),
                                            ),
                                      _ViewerCircleButton(
                                        icon: Icons.more_vert_rounded,
                                        onTap: () =>
                                            _openOverflowMenu(ctrl, palette),
                                        onLongPress: () => inTrash
                                            ? _openOverflowMenu(ctrl, palette)
                                            : _setEditingShortcuts(true),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        );
      },
    );
  }

  void _queueScrubPage(int target) {
    _pendingScrubPage = target;
    if (_scrubJumpTimer?.isActive ?? false) return;
    _scrubJumpTimer = Timer(const Duration(milliseconds: 16), () {
      final page = _pendingScrubPage;
      _pendingScrubPage = null;
      if (page != null && mounted && _pageController.hasClients) {
        _pageController.jumpToPage(page);
      }
    });
  }
}

class _SlideshowAssetImage extends StatelessWidget {
  const _SlideshowAssetImage({required this.asset, this.cachedBytes});

  final AssetEntity asset;
  final Uint8List? cachedBytes;

  @override
  Widget build(BuildContext context) {
    if (cachedBytes != null) {
      return Image(
        image: MemoryImage(cachedBytes!),
        fit: BoxFit.contain,
        gaplessPlayback: true,
        filterQuality: FilterQuality.high,
        width: double.infinity,
        height: double.infinity,
      );
    }
    return _AssetThumbnailImage(asset: asset);
  }
}

class _AssetThumbnailImage extends StatelessWidget {
  const _AssetThumbnailImage({required this.asset});

  final AssetEntity asset;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _loadSlideshowBytes(asset),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) return const SizedBox.expand();
        return Image(
          image: MemoryImage(bytes),
          fit: BoxFit.contain,
          gaplessPlayback: true,
          filterQuality: FilterQuality.high,
          width: double.infinity,
          height: double.infinity,
        );
      },
    );
  }
}

Future<Uint8List?> _loadSlideshowBytes(AssetEntity asset) async {
  try {
    return await asset.thumbnailDataWithSize(
      const ThumbnailSize.square(1440),
      quality: 92,
    );
  } catch (_) {
    return null;
  }
}

class _ViewerCircleButton extends StatelessWidget {
  const _ViewerCircleButton({
    required this.icon,
    required this.onTap,
    this.onLongPress,
    this.wiggle = false,
    this.highlighted = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool wiggle;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 52,
      height: 52,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        onLongPress: onLongPress,
        child: Center(
          child: Wiggle(
            enabled: wiggle,
            child: Material(
              color: highlighted
                  ? Colors.white.withValues(alpha: 0.32)
                  : Colors.white.withValues(alpha: 0.14),
              shape: const CircleBorder(),
              child: SizedBox(
                width: 44,
                height: 44,
                child: Icon(icon, color: Colors.white, size: 21),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
