import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import '../widgets/media_carousel_strip.dart';
import '../widgets/media_details_sheet.dart';
import '../widgets/more_options_sheet.dart';
import '../widgets/sample_artwork.dart';
import '../widgets/selection_bars.dart';
import '../widgets/slideshow_setup_sheet.dart';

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

class _MediaViewerScreenState extends State<MediaViewerScreen>
    with SingleTickerProviderStateMixin {
  late final PageController _pageController;
  late List<MediaItem> _items;
  late int _currentIndex;
  late final ValueNotifier<int> _activeIndexNotifier;
  late final ValueNotifier<double> _scrubPositionNotifier;
  late double _scrubPosition;
  bool _isScrubbingCarousel = false;
  bool _showChrome = true;
  Offset _dismissOffset = Offset.zero;
  final ValueNotifier<Offset> _dismissOffsetNotifier = ValueNotifier(
    Offset.zero,
  );
  bool _isDismissing = false;
  bool _dismissCandidate = false;
  bool _viewerZoomed = false;
  late final AnimationController _dismissController;
  late final AnimationController _zoomController;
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
            duration: const Duration(milliseconds: 320),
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
    _dismissOffsetNotifier.dispose();
    _activeIndexNotifier.dispose();
    _scrubPositionNotifier.dispose();
    _dismissController.dispose();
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
        panEnabled: true,
        scaleEnabled: true,
        boundaryMargin: const EdgeInsets.all(48),
        child: child,
      ),
    );
  }

  Offset _doubleTapFocalPoint = Offset.zero;

  Offset _dismissAnimationStart = Offset.zero;
  Offset _dismissAnimationEnd = Offset.zero;

  void _beginDismissDrag(DragStartDetails details) {
    if (_viewerZoomed || _dismissController.isAnimating) return;
    _dismissCandidate = true;
    _isDismissing = false;
    _dismissOffset = Offset.zero;
    _dismissOffsetNotifier.value = Offset.zero;
  }

  void _updateDismissDrag(DragUpdateDetails details) {
    if (_viewerZoomed || _dismissController.isAnimating) return;
    if (_dismissCandidate && !_isDismissing) {
      // The vertical recognizer already wins only for a mostly-vertical
      // gesture; require a deliberate downward pull before activating.
      _dismissCandidate = false;
      _isDismissing = true;
      _showChrome = false;
    }
    if (!_isDismissing) return;
    _dismissOffset += details.delta;
    _dismissOffsetNotifier.value = _dismissOffset;
  }

  Future<void> _endDismissDrag(
    DragEndDetails details,
    SolariumPalette palette,
  ) async {
    _dismissCandidate = false;
    if (!_isDismissing) return;
    _isDismissing = false;
    final distance = _dismissOffset.distance;
    final velocity = details.velocity.pixelsPerSecond;
    if (_dismissOffset.dy < -80 || velocity.dy < -600) {
      HapticFeedback.lightImpact();
      _dismissAnimationStart = _dismissOffset;
      _dismissAnimationEnd = Offset.zero;
      _dismissController.duration = const Duration(milliseconds: 220);
      await _dismissController.forward(from: 0);
      if (mounted) {
        await _showDetailsDialog(palette, _resolveLiveItem(widget.controller));
        if (mounted) {
          setState(() => _showChrome = true);
          _dismissOffset = Offset.zero;
          _dismissOffsetNotifier.value = Offset.zero;
        }
      }
      return;
    }
    final shouldDismiss = _dismissOffset.dy > 110 || velocity.dy > 700;
    if (shouldDismiss) {
      HapticFeedback.lightImpact();
      final direction = distance > 0
          ? _dismissOffset / distance
          : const Offset(0, 1);
      _dismissAnimationStart = _dismissOffset;
      _dismissAnimationEnd =
          direction * (MediaQuery.sizeOf(context).longestSide * 1.2);
      _dismissController.duration = const Duration(milliseconds: 240);
      _popAfterDismissAnimation = true;
      _dismissController.forward(from: 0);
      return;
    }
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
    for (final offset in const [-1, 1, 2]) {
      final index = center + offset;
      if (index < 0 || index >= _items.length) continue;
      final asset = _items[index].assetEntity;
      if (asset == null) continue;
      unawaited(
        _precacheViewerItem(context, asset, _viewerDecodeWidth(context)),
      );
    }
  }

  Future<void> _precacheViewerItem(
    BuildContext context,
    AssetEntity asset,
    int cacheWidth,
  ) async {
    try {
      if (!context.mounted) return;
      final bytes = await asset.thumbnailDataWithSize(
        ThumbnailSize.square(cacheWidth),
        quality: 92,
      );
      if (bytes != null && context.mounted) {
        await precacheImage(MemoryImage(bytes), context);
      }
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

  MediaItem _resolveLiveItem(GalleryController ctrl) {
    final base = _items[_currentIndex];
    final targetAlbumId = base.sourceAlbumId ?? widget.albumId;
    final albumIdx = ctrl.allAlbums.indexWhere((a) => a.id == targetAlbumId);
    if (albumIdx != -1) {
      final found = ctrl.allAlbums[albumIdx].items
          .where((m) => m.id == base.id)
          .firstOrNull;
      if (found != null) return found;
    }
    return base;
  }

  String _effectiveAlbumId(MediaItem item) =>
      item.sourceAlbumId ?? widget.albumId;

  Future<void> _openOverflowMenu(
    GalleryController ctrl,
    SolariumPalette palette,
    MediaItem item,
  ) async {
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
        setState(() {
          _items[_currentIndex] = item.copyWith(title: nextName);
        });
      },
      onEdit: () => _showEditSheet(palette, item),
      onToggleSlideshow: _toggleSlideshow,
      onConfigureSlideshow: () => _showSlideshowOptions(palette),
      onShowDetails: () => _showDetailsDialog(palette, item),
      onDelete: () async {
        final confirmed = await showSolariumDeleteConfirmation(
          context: context,
          palette: palette,
          title: 'Move to Trash?',
          message: 'Move "${item.title}" to Trash?',
          confirmLabel: 'Delete',
        );
        if (!confirmed) return;
        final ok = await ctrl.moveItemsToTrash(albumId, {item.id});
        if (!mounted) return;
        if (!ok) {
          showSolariumToast(
            context,
            'Storage permission is required to delete',
            bottom: 110,
          );
          return;
        }
        showSolariumToast(context, 'Moved ${item.title} to Trash', bottom: 110);
        _removeItemAtCurrentIndex();
      },
    );
  }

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
      _setScrubPosition(_currentIndex.toDouble());
    });
    _pageController.jumpToPage(_currentIndex);
  }

  Future<void> _showEditSheet(SolariumPalette palette, MediaItem item) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.card,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Quick Edit',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _EditActionChip(
                    palette: palette,
                    icon: Icons.rotate_right_rounded,
                    label: 'Rotate 90°',
                    onTap: () {
                      setState(() {
                        _quarterTurns[item.id] =
                            ((_quarterTurns[item.id] ?? 0) + 1) % 4;
                      });
                      Navigator.pop(sheetCtx);
                    },
                  ),
                  _EditActionChip(
                    palette: palette,
                    icon: Icons.flip_rounded,
                    label: 'Flip',
                    onTap: () {
                      setState(() {
                        _flipped[item.id] = !(_flipped[item.id] ?? false);
                      });
                      Navigator.pop(sheetCtx);
                    },
                  ),
                  _EditActionChip(
                    palette: palette,
                    icon: Icons.restart_alt_rounded,
                    label: 'Reset',
                    onTap: () {
                      setState(() {
                        _quarterTurns.remove(item.id);
                        _flipped.remove(item.id);
                      });
                      Navigator.pop(sheetCtx);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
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
      onAddToCollection: () async {
        final target = await showTargetAlbumPickerSheet(
          context: context,
          controller: ctrl,
          palette: palette,
          title: 'Add to collection',
        );
        if (target == null) return;
        await ctrl.copyItemsToAlbum(albumId, {item.id}, target.id);
        if (mounted)
          showSolariumToast(context, 'Added to ${target.title}', bottom: 110);
      },
      onRename: (value) async {
        ctrl.renameMediaItem(albumId, item.id, value);
        if (mounted) showSolariumToast(context, 'Renamed media', bottom: 110);
      },
      onDateChanged: (value) async {
        final file = await item.assetEntity?.file;
        await ctrl.setMediaDateOverride(item.id, value, path: file?.path);
        if (mounted)
          showSolariumToast(context, 'Date and time updated', bottom: 110);
      },
      onLocation: () async {
        HapticFeedback.selectionClick();
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Location'),
            content: const Text(
              'No GPS coordinates are embedded in this media file.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      },
      onExif: () async {
        HapticFeedback.selectionClick();
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('EXIF information'),
            content: Text(
              '${item.assetEntity?.mimeType ?? 'media/*'}\n\n'
              'No embedded camera EXIF tags were found.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
          ),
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
        final item = _resolveLiveItem(ctrl);
        final bottomInset = MediaQuery.paddingOf(context).bottom;
        final showCarousel = ctrl.settings.carouselEnabled && _items.length > 1;
        // Reserve fixed chrome clearance even while the overlays are faded
        // out. This keeps the media viewport stationary when chrome toggles.
        final mediaTopClearance = MediaQuery.paddingOf(context).top + 70;
        final mediaBottomClearance = bottomInset + (showCarousel ? 78 : 24);

        return Scaffold(
          backgroundColor: Colors.transparent,
          body: ValueListenableBuilder<Offset>(
            valueListenable: _dismissOffsetNotifier,
            builder: (context, _, child) {
              final renderedOffset = _renderDismissOffset;
              final dragDistance = renderedOffset.distance;
              final mediaScale = (1.0 - (dragDistance / 1100.0) * 0.35).clamp(
                0.65,
                1.0,
              );
              final backgroundOpacity = (1.0 - (dragDistance / 320.0)).clamp(
                0.0,
                1.0,
              );
              return Stack(
                children: [
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: backgroundOpacity),
                    ),
                  ),
                  RepaintBoundary(
                    child: Transform.translate(
                      offset: renderedOffset,
                      child: Transform.scale(
                        scale: mediaScale,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            dragDistance > 0 ? 18 : 0,
                          ),
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _showChrome = !_showChrome);
                            },
                            onVerticalDragStart: _beginDismissDrag,
                            onVerticalDragUpdate: _updateDismissDrag,
                            onVerticalDragEnd: (details) =>
                                _endDismissDrag(details, palette),
                            onVerticalDragCancel: () {
                              _dismissCandidate = false;
                              _isDismissing = false;
                            },
                            onLongPress: () {
                              HapticFeedback.lightImpact();
                              _openOverflowMenu(ctrl, palette, item);
                            },
                            child: _playing
                                ? _buildSlideshowCanvas(
                                    context,
                                    mediaTopClearance,
                                    mediaBottomClearance,
                                  )
                                : PageView.builder(
                                    // PageView owns horizontal swipes. Dismissal is handled
                                    // only by the parent vertical recognizer.
                                    physics: _viewerZoomed
                                        ? const NeverScrollableScrollPhysics()
                                        : const PageScrollPhysics(),
                                    controller: _pageController,
                                    allowImplicitScrolling: true,
                                    itemCount: _items.length,
                                    onPageChanged: (index) {
                                      _transformationController.value =
                                          Matrix4.identity();
                                      _zoomAnimation = null;
                                      _publishActiveIndex(index);
                                      _slideGeneration++;
                                      if (!_isScrubbingCarousel &&
                                          !_isSyncingFromScrubber) {
                                        _setScrubPosition(index.toDouble());
                                      }
                                      _precacheViewerNeighbors(context, index);
                                      _precacheSlideshowNext(context, index);
                                    },
                                    itemBuilder: (context, index) {
                                      final media = _items[index];
                                      final turns =
                                          _quarterTurns[media.id] ?? 0;
                                      final isFlipped =
                                          _flipped[media.id] ?? false;

                                      Widget content =
                                          (_playing ||
                                                  widget.autoPlaySlideshow) &&
                                              media.assetEntity != null
                                          ? _SlideshowAssetImage(
                                              asset: media.assetEntity!,
                                            )
                                          : MediaArtworkTile(
                                              item: media,
                                              borderRadius: 0,
                                              showBadges: false,
                                              thumbnailSize: 720,
                                              fullResolution: true,
                                              decodeWidth: _viewerDecodeWidth(
                                                context,
                                              ),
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
                                          transform: Matrix4.diagonal3Values(
                                            -1.0,
                                            1.0,
                                            1.0,
                                          ),
                                          child: content,
                                        );
                                      }

                                      final viewerContent = _interactivePhoto(
                                        child: content,
                                      );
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
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      ignoring: !_showChrome,
                      child: AnimatedOpacity(
                        opacity: _showChrome ? 1 : 0,
                        duration: const Duration(milliseconds: 180),
                        child: SafeArea(
                          bottom: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 36, 14, 8),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: ValueListenableBuilder<int>(
                                valueListenable: _activeIndexNotifier,
                                builder: (context, activeIndex, _) {
                                  final activeItem = _items[activeIndex];
                                  return Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        activeItem.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 15,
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
                    ),
                  ),
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: bottomInset + 12,
                    child: IgnorePointer(
                      ignoring: !_showChrome,
                      child: AnimatedOpacity(
                        opacity: _showChrome ? 1 : 0,
                        duration: const Duration(milliseconds: 180),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            _ViewerCircleButton(
                              icon: Icons.arrow_back_rounded,
                              onTap: () => Navigator.of(context).pop(),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: showCarousel
                                  ? ValueListenableBuilder<double>(
                                      valueListenable: _scrubPositionNotifier,
                                      builder: (context, scrubPosition, _) =>
                                          MediaCarouselStrip(
                                            items: _items,
                                            scrubPosition: scrubPosition,
                                            palette: palette,
                                            onScrubStart: () {
                                              setState(
                                                () =>
                                                    _isScrubbingCarousel = true,
                                              );
                                            },
                                            onScrubUpdate: (pos) {
                                              final target = pos.round().clamp(
                                                0,
                                                _items.length - 1,
                                              );
                                              _isSyncingFromScrubber = true;
                                              _setScrubPosition(pos);
                                              if (target != _currentIndex) {
                                                _publishActiveIndex(target);
                                                _queueScrubPage(target);
                                              }
                                              _isSyncingFromScrubber = false;
                                            },
                                            onScrubEnd: (snapped) {
                                              _setScrubPosition(
                                                snapped.toDouble(),
                                              );
                                              setState(() {
                                                _isScrubbingCarousel = false;
                                                _publishActiveIndex(snapped);
                                              });
                                              _pageController.jumpToPage(
                                                snapped,
                                              );
                                            },
                                            onTapIndex: (idx) {
                                              HapticFeedback.selectionClick();
                                              _publishActiveIndex(idx);
                                              _setScrubPosition(idx.toDouble());
                                              _pageController.animateToPage(
                                                idx,
                                                duration: const Duration(
                                                  milliseconds: 240,
                                                ),
                                                curve: Curves.easeOutCubic,
                                              );
                                            },
                                          ),
                                    )
                                  : const SizedBox(height: 68),
                            ),
                            const SizedBox(width: 8),
                            _ViewerCircleButton(
                              icon: Icons.more_vert_rounded,
                              onTap: () =>
                                  _openOverflowMenu(ctrl, palette, item),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  void _queueScrubPage(int target) {
    _pendingScrubPage = target;
    if (_scrubJumpTimer?.isActive ?? false) return;
    _scrubJumpTimer = Timer(const Duration(milliseconds: 8), () {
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
  const _ViewerCircleButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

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
        child: Center(
          child: Material(
            color: Colors.white.withValues(alpha: 0.14),
            shape: const CircleBorder(),
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(icon, color: Colors.white, size: 21),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditActionChip extends StatelessWidget {
  const _EditActionChip({
    required this.palette,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final SolariumPalette palette;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: palette.pill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: palette.accentSoftText, size: 22),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
