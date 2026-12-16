import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';
import '../services/device_media_service.dart';
import '../theme/solarium_theme.dart';
import 'sample_artwork.dart';

/// Computes the hovered item index inside a [RenderSliverGrid] from a global
/// pointer position, accounting for scroll offset and preceding slivers.
int? hitTestSliverGridIndex({
  required GlobalKey scrollViewKey,
  required GlobalKey sliverGridKey,
  required ScrollController scrollController,
  required Offset globalPosition,
  required int crossAxisCount,
  required double crossAxisSpacing,
  required double mainAxisSpacing,
  required double childAspectRatio,
  required int itemCount,
  double horizontalPadding = 0,
  bool clampOutside = false,
}) {
  if (itemCount <= 0 || crossAxisCount <= 0) return null;
  final scrollBox =
      scrollViewKey.currentContext?.findRenderObject() as RenderBox?;
  final sliver =
      sliverGridKey.currentContext?.findRenderObject() as RenderSliverGrid?;
  if (scrollBox == null || sliver == null || !scrollController.hasClients) {
    return null;
  }

  final local = scrollBox.globalToLocal(globalPosition);
  final gridWidth = sliver.constraints.crossAxisExtent - horizontalPadding * 2;
  if (gridWidth <= 0) return null;

  final cellWidth =
      (gridWidth - (crossAxisCount - 1) * crossAxisSpacing) / crossAxisCount;
  if (cellWidth <= 0) return null;
  final cellHeight = cellWidth / childAspectRatio;

  final contentY =
      local.dy +
      scrollController.offset -
      sliver.constraints.precedingScrollExtent;
  final maxRow = (itemCount - 1) ~/ crossAxisCount;
  final totalGridHeight = (maxRow + 1) * cellHeight + maxRow * mainAxisSpacing;
  if (!clampOutside && (contentY < 0 || contentY > totalGridHeight)) {
    return null;
  }

  final gridX = local.dx - horizontalPadding;
  final col = (gridX / (cellWidth + crossAxisSpacing)).floor().clamp(
    0,
    crossAxisCount - 1,
  );
  final row = (contentY / (cellHeight + mainAxisSpacing)).floor().clamp(
    0,
    maxRow,
  );

  final idx = row * crossAxisCount + col;
  if (!clampOutside && idx >= itemCount) return null;
  return idx.clamp(0, itemCount - 1);
}

/// Samsung-style continuous 7-thumbnail carousel scrubber for the media viewer.
/// Supports smooth, measured horizontal drag-scrubbing and accurate two-way
/// synchronization with the main viewer's [PageController].
class MediaCarouselStrip extends StatefulWidget {
  const MediaCarouselStrip({
    super.key,
    required this.items,
    required this.scrubPosition,
    required this.palette,
    required this.onScrubStart,
    required this.onScrubUpdate,
    required this.onScrubEnd,
    required this.onTapIndex,
  });

  final List<MediaItem> items;
  final double scrubPosition;
  final SolariumPalette palette;
  final VoidCallback onScrubStart;
  final ValueChanged<double> onScrubUpdate;
  final ValueChanged<int> onScrubEnd;
  final ValueChanged<int> onTapIndex;

  @override
  State<MediaCarouselStrip> createState() => _MediaCarouselStripState();
}

class _MediaCarouselStripState extends State<MediaCarouselStrip> {
  static const double _slotStepWidth = 40.0;
  static const double _dragPixelsPerItem = 42.0;

  double _localScrub = 0.0;
  bool _isDragging = false;
  int _warmRequest = 0;

  @override
  void initState() {
    super.initState();
    _localScrub = widget.scrubPosition;
    _warmNearby(widget.scrubPosition.round());
  }

  void _warmNearby(int centerIndex) {
    final request = ++_warmRequest;
    final start = math.max(0, centerIndex - 3);
    final end = math.min(widget.items.length - 1, centerIndex + 3);
    for (var index = start; index <= end; index++) {
      final asset = widget.items[index].assetEntity;
      if (asset == null) continue;
      unawaited(() async {
        final bytes = await DeviceThumbnailCache.warm(asset, size: 96);
        if (!mounted || request != _warmRequest || bytes == null) return;
        await precacheImage(MemoryImage(bytes), context);
      }());
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant MediaCarouselStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging) {
      _localScrub = widget.scrubPosition;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final stripWidth = math.min(constraints.maxWidth, 344.0);
        final activePos = _isDragging ? _localScrub : widget.scrubPosition;
        final centerIndex = activePos.round().clamp(0, widget.items.length - 1);
        final startIdx = math.max(0, centerIndex - 4);
        final endIdx = math.min(widget.items.length - 1, centerIndex + 4);

        // Sort indices from outer edges to center so active thumbnail renders on top.
        final visibleIndices = <int>[for (var i = startIdx; i <= endIdx; i++) i]
          ..sort((a, b) {
            final distA = (a - activePos).abs();
            final distB = (b - activePos).abs();
            return distB.compareTo(distA);
          });

        return Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) {
              setState(() {
                _isDragging = true;
                _localScrub = widget.scrubPosition;
              });
              _warmNearby(_localScrub.round());
              widget.onScrubStart();
            },
            onHorizontalDragUpdate: (details) {
              final maxIdx = (widget.items.length - 1).toDouble();
              final next =
                  (_localScrub - (details.delta.dx / _dragPixelsPerItem)).clamp(
                    0.0,
                    maxIdx,
                  );
              setState(() {
                _localScrub = next;
              });
              _warmNearby(next.round());
              widget.onScrubUpdate(next);
            },
            onHorizontalDragEnd: (_) {
              final snapped = _localScrub.round().clamp(
                0,
                widget.items.length - 1,
              );
              setState(() {
                _isDragging = false;
                _localScrub = snapped.toDouble();
              });
              widget.onScrubEnd(snapped);
            },
            onHorizontalDragCancel: () {
              final snapped = _localScrub.round().clamp(
                0,
                widget.items.length - 1,
              );
              setState(() {
                _isDragging = false;
                _localScrub = snapped.toDouble();
              });
              widget.onScrubEnd(snapped);
            },
            child: SizedBox(
              width: stripWidth,
              height: 68,
              child: ClipRect(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    for (final index in visibleIndices)
                      _buildCarouselThumb(
                        index: index,
                        activePos: activePos,
                        stripWidth: stripWidth,
                      ),
                    // Center slot frame indicator
                    IgnorePointer(
                      child: Container(
                        width: 50,
                        height: 58,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: Colors.white, width: 2.2),
                        ),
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

  Widget _buildCarouselThumb({
    required int index,
    required double activePos,
    required double stripWidth,
  }) {
    final offsetSlots = index - activePos;
    final dist = offsetSlots.abs();
    final centerHighlightFactor = (1.0 - dist).clamp(0.0, 1.0);

    final thumbWidth = 32.0 + (12.0 * centerHighlightFactor);
    final thumbHeight = 42.0 + (12.0 * centerHighlightFactor);
    final opacity = (1.0 - ((dist - 2.6).clamp(0.0, 1.2) / 1.2)).clamp(
      0.0,
      1.0,
    );

    // Extra spread around the center active slot for clean visual breathing room
    final spreadPush = offsetSlots == 0
        ? 0.0
        : offsetSlots.sign * (6.0 * (1.0 - centerHighlightFactor));
    final dx =
        (stripWidth / 2) +
        (offsetSlots * _slotStepWidth) +
        spreadPush -
        (thumbWidth / 2);

    return Positioned(
      left: dx,
      child: KeyedSubtree(
        key: ValueKey(widget.items[index].id),
        child: Opacity(
          opacity: opacity,
          child: GestureDetector(
            onTap: () => widget.onTapIndex(index),
            child: RepaintBoundary(
              child: Container(
                width: thumbWidth,
                height: thumbHeight,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(
                    centerHighlightFactor > 0.5 ? 8 : 7,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(
                    centerHighlightFactor > 0.5 ? 8 : 7,
                  ),
                  child: MediaArtworkTile(
                    item: widget.items[index],
                    showBadges: false,
                    thumbnailSize: 96,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
