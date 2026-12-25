import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import 'sample_artwork.dart';

/// Compact floating mini-player bar shown over gallery screens while a video
/// remains active in [GalleryController]. Allows reopening the full viewer,
/// skipping previous/next in the active queue, pausing/resuming, or stopping.
class ActiveVideoMiniBar extends StatelessWidget {
  const ActiveVideoMiniBar({
    super.key,
    required this.controller,
    required this.palette,
    required this.onOpen,
    this.horizontalInset = 16,
  });

  final GalleryController controller;
  final SolariumPalette palette;
  final VoidCallback onOpen;
  final double horizontalInset;

  Widget _buildBar(
    BuildContext context, {
    required MediaItem item,
    required bool isPlaying,
    required bool isSwitching,
  }) {
    final hasPrev = controller.hasPreviousActiveVideo;
    final hasNext = controller.hasNextActiveVideo;
    final disabledColor = palette.textSecondary.withValues(alpha: 0.35);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalInset),
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => HapticFeedback.selectionClick(),
            child: Material(
              color: palette.card,
              elevation: 0,
              borderRadius: BorderRadius.circular(24),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onOpen,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 40,
                        height: 34,
                        child: MediaArtworkTile(
                          item: item,
                          borderRadius: 12,
                          thumbnailSize: 160,
                          showBadges: false,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              isSwitching
                                  ? 'Loading...'
                                  : (isPlaying ? 'Playing' : 'Paused'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        tooltip: 'Previous video',
                        onPressed: hasPrev
                            ? () {
                                HapticFeedback.selectionClick();
                                controller.switchActiveVideo(-1);
                              }
                            : null,
                        icon: Icon(
                          Icons.skip_previous_rounded,
                          size: 20,
                          color: hasPrev ? palette.textPrimary : disabledColor,
                        ),
                      ),
                      isSwitching
                          ? SizedBox(
                              width: 34,
                              height: 34,
                              child: Center(
                                child: SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: palette.textPrimary,
                                  ),
                                ),
                              ),
                            )
                          : IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 34,
                                minHeight: 34,
                              ),
                              tooltip: isPlaying ? 'Pause' : 'Play',
                              onPressed: controller.toggleActiveVideoPlayPause,
                              icon: Icon(
                                isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 22,
                                color: palette.textPrimary,
                              ),
                            ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        tooltip: 'Next video',
                        onPressed: hasNext
                            ? () {
                                HapticFeedback.selectionClick();
                                controller.switchActiveVideo(1);
                              }
                            : null,
                        icon: Icon(
                          Icons.skip_next_rounded,
                          size: 20,
                          color: hasNext ? palette.textPrimary : disabledColor,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        tooltip: 'Stop playback',
                        onPressed: controller.stopActiveVideoPlayback,
                        icon: Icon(
                          Icons.close_rounded,
                          color: palette.textSecondary,
                          size: 18,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = controller.activeVideoItem;
    if (item == null) {
      return const SizedBox.shrink();
    }
    final player = controller.activeVideoController;
    if (controller.isSwitchingVideo || player == null) {
      if (!controller.isSwitchingVideo) return const SizedBox.shrink();
      return _buildBar(
        context,
        item: item,
        isPlaying: false,
        isSwitching: true,
      );
    }
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: player,
      builder: (context, value, _) {
        if (!value.isInitialized || value.hasError) {
          return const SizedBox.shrink();
        }
        return _buildBar(
          context,
          item: item,
          isPlaying: value.isPlaying,
          isSwitching: false,
        );
      },
    );
  }
}
