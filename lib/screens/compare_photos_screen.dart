import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';
import '../services/device_media_service.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import '../widgets/sample_artwork.dart';

/// Interactive split-screen "Before / After" photo comparison viewer.
/// Supports smooth vertical wipe dragging, synchronised pinch-to-zoom/pan,
/// one-tap left/right swap, and bounded off-thread image decoding.
class ComparePhotosScreen extends StatefulWidget {
  const ComparePhotosScreen({
    super.key,
    required this.controller,
    required this.before,
    required this.after,
  });

  final GalleryController controller;
  final MediaItem before;
  final MediaItem after;

  @override
  State<ComparePhotosScreen> createState() => _ComparePhotosScreenState();
}

class _ComparePhotosScreenState extends State<ComparePhotosScreen> {
  final ValueNotifier<double> _dividerFraction = ValueNotifier<double>(0.5);
  final TransformationController _transformController =
      TransformationController();
  late MediaItem _before;
  late MediaItem _after;
  bool _isZoomed = false;

  @override
  void initState() {
    super.initState();
    _before = widget.before;
    _after = widget.after;
    _transformController.addListener(_onTransformChanged);
  }

  void _onTransformChanged() {
    final scale = _transformController.value.getMaxScaleOnAxis();
    final zoomed = scale > 1.02;
    if (zoomed != _isZoomed && mounted) {
      setState(() => _isZoomed = zoomed);
    }
  }

  void _swapSides() {
    HapticFeedback.selectionClick();
    setState(() {
      final tmp = _before;
      _before = _after;
      _after = tmp;
    });
  }

  void _resetZoom() {
    HapticFeedback.selectionClick();
    _transformController.value = Matrix4.identity();
  }

  String _shortMeta(MediaItem item) {
    final title = GalleryController.extractMediaBaseTitle(item);
    if (title.length <= 16) return title;
    return '${title.substring(0, 14)}…';
  }

  @override
  void dispose() {
    _transformController.removeListener(_onTransformChanged);
    _transformController.dispose();
    _dividerFraction.dispose();
    super.dispose();
  }

  Widget _buildPhotoLayer(MediaItem item) {
    final entity = item.assetEntity;
    if (entity != null) {
      return DeviceFullImage(
        key: ValueKey('compare_img_${item.id}'),
        asset: entity,
        fit: BoxFit.contain,
        cacheWidth: 1440,
      );
    }
    return MediaArtworkTile(
      key: ValueKey('compare_art_${item.id}'),
      item: item,
      borderRadius: 0,
      thumbnailSize: 540,
      showBadges: false,
      fit: BoxFit.contain,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = SolariumPalette.fromSettings(
      widget.controller.settings,
      MediaQuery.platformBrightnessOf(context),
    );
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: palette.isDark ? Colors.black : palette.background,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;

            return Stack(
              fit: StackFit.expand,
              children: [
                // Synchronised zoom & pan container driving both images identically.
                InteractiveViewer(
                  transformationController: _transformController,
                  minScale: 1.0,
                  maxScale: 6.0,
                  panEnabled: true,
                  scaleEnabled: true,
                  child: SizedBox(
                    width: width,
                    height: height,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Right / "After" photo underneath
                        RepaintBoundary(child: _buildPhotoLayer(_after)),
                        // Left / "Before" photo clipped along the divider
                        ValueListenableBuilder<double>(
                          valueListenable: _dividerFraction,
                          builder: (context, frac, child) => ClipRect(
                            clipper: _LeftSplitClipper(frac),
                            child: child,
                          ),
                          child: RepaintBoundary(
                            child: _buildPhotoLayer(_before),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Vertical divider line + matte draggable circular handle
                ValueListenableBuilder<double>(
                  valueListenable: _dividerFraction,
                  builder: (context, frac, _) {
                    final clamped = frac.clamp(0.02, 0.98);
                    final x = (width * clamped).clamp(12.0, width - 12.0);
                    return Positioned(
                      left: x - 24,
                      top: 64,
                      bottom: bottomInset + 56,
                      width: 48,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragUpdate: (details) {
                          final next =
                              ((x + details.delta.dx) / width).clamp(0.02, 0.98);
                          _dividerFraction.value = next;
                        },
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            // Outer subtle matte dark rim for contrast on bright photos
                            Container(width: 4, color: Colors.black54),
                            // Crisp inner divider line
                            Container(width: 2, color: Colors.white),
                            // Matte circular grab handle
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: palette.accentPill,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.compare_arrows_rounded,
                                color: palette.accentPillText,
                                size: 22,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),

                // Top header bar
                Positioned(
                  top: 10,
                  left: 14,
                  right: 14,
                  child: Row(
                    children: [
                      _CompareCircleButton(
                        palette: palette,
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Close',
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: palette.card,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          'Before / After',
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (_isZoomed) ...[
                        _CompareCircleButton(
                          palette: palette,
                          icon: Icons.fit_screen_rounded,
                          tooltip: 'Reset zoom',
                          onTap: _resetZoom,
                        ),
                        const SizedBox(width: 8),
                      ],
                      _CompareCircleButton(
                        palette: palette,
                        icon: Icons.swap_horiz_rounded,
                        tooltip: 'Swap Before and After',
                        onTap: _swapSides,
                      ),
                    ],
                  ),
                ),

                // Subtle corner labels (Before / After + short title)
                Positioned(
                  left: 14,
                  bottom: bottomInset + 14,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: palette.card,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        'Before · ${_shortMeta(_before)}',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 14,
                  bottom: bottomInset + 14,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: palette.card,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        'After · ${_shortMeta(_after)}',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _LeftSplitClipper extends CustomClipper<Rect> {
  const _LeftSplitClipper(this.fraction);

  final double fraction;

  @override
  Rect getClip(Size size) {
    final w = (size.width * fraction.clamp(0.0, 1.0));
    return Rect.fromLTWH(0, 0, w, size.height);
  }

  @override
  bool shouldReclip(covariant _LeftSplitClipper oldClipper) =>
      oldClipper.fraction != fraction;
}

class _CompareCircleButton extends StatelessWidget {
  const _CompareCircleButton({
    required this.palette,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final SolariumPalette palette;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: palette.card,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, color: palette.textPrimary, size: 20),
          ),
        ),
      ),
    );
  }
}

/// Matte bottom sheet picker to choose a second photo for Before / After
/// comparison from the current album or across all loaded albums.
Future<MediaItem?> showComparePhotoPickerSheet({
  required BuildContext context,
  required GalleryController controller,
  required SolariumPalette palette,
  required MediaItem currentItem,
  String? currentAlbumId,
}) async {
  var showAllAlbums = false;
  return showModalBottomSheet<MediaItem>(
    context: context,
    backgroundColor: palette.background,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetCtx) => StatefulBuilder(
      builder: (sheetCtx, setSheetState) {
        final candidates = <MediaItem>[];
        final seen = <String>{currentItem.id};
        void addFrom(Iterable<MediaItem> list) {
          for (final item in list) {
            if (item.isVideo) continue;
            if (seen.add(item.id)) candidates.add(item);
          }
        }

        if (!showAllAlbums && currentAlbumId != null) {
          final album = controller.findAlbumById(currentAlbumId);
          if (album != null) addFrom(album.items);
        } else {
          for (final album in controller.visibleAlbums) {
            if (!album.isGroup) addFrom(album.items);
          }
        }

        return SafeArea(
          top: false,
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetCtx).height * 0.72,
            child: Column(
              children: [
                const SizedBox(height: 12),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.textSecondary.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Compare with...',
                          style: TextStyle(
                            fontFamily: Theme.of(
                              sheetCtx,
                            ).textTheme.titleLarge?.fontFamily,
                            color: palette.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('This album'),
                        selected: !showAllAlbums,
                        onSelected: (_) =>
                            setSheetState(() => showAllAlbums = false),
                        selectedColor: palette.accentPill,
                        backgroundColor: palette.card,
                        side: BorderSide.none,
                        labelStyle: TextStyle(
                          color: !showAllAlbums
                              ? palette.accentPillText
                              : palette.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('All'),
                        selected: showAllAlbums,
                        onSelected: (_) =>
                            setSheetState(() => showAllAlbums = true),
                        selectedColor: palette.accentPill,
                        backgroundColor: palette.card,
                        side: BorderSide.none,
                        labelStyle: TextStyle(
                          color: showAllAlbums
                              ? palette.accentPillText
                              : palette.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: candidates.isEmpty
                      ? Center(
                          child: Text(
                            'No other photos available here',
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.only(bottom: 16),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 4,
                                crossAxisSpacing: 1.5,
                                mainAxisSpacing: 1.5,
                              ),
                          itemCount: candidates.length,
                          itemBuilder: (context, index) {
                            final item = candidates[index];
                            return GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                Navigator.of(sheetCtx).pop(item);
                              },
                              child: MediaArtworkTile(
                                item: item,
                                borderRadius: 0,
                                thumbnailSize: 280,
                                showBadges: false,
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
    ),
  );
}
