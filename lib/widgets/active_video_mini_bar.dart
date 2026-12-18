import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import 'sample_artwork.dart';

/// Compact floating mini-player bar shown over gallery screens while a video
/// remains active in [GalleryController]. Allows reopening the full viewer,
/// explicitly pausing/resuming, or stopping playback.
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

  @override
  Widget build(BuildContext context) {
    final item = controller.activeVideoItem;
    final player = controller.activeVideoController;
    if (item == null || player == null) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: player,
      builder: (context, value, _) {
        if (!value.isInitialized || value.hasError) {
          return const SizedBox.shrink();
        }
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: horizontalInset),
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) => HapticFeedback.selectionClick(),
                child: Material(
                  color: palette.card.withValues(alpha: 0.94),
                  elevation: 6,
                  borderRadius: BorderRadius.circular(24),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onOpen,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: palette.border.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 44,
                            height: 36,
                            child: MediaArtworkTile(
                              item: item,
                              borderRadius: 14,
                              thumbnailSize: 160,
                              showBadges: false,
                            ),
                          ),
                          const SizedBox(width: 10),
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
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  value.isPlaying ? 'Playing' : 'Paused',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: value.isPlaying ? 'Pause' : 'Play',
                            onPressed: controller.toggleActiveVideoPlayPause,
                            icon: Icon(
                              value.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: palette.textPrimary,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Stop playback',
                            onPressed: controller.stopActiveVideoPlayback,
                            icon: Icon(
                              Icons.close_rounded,
                              color: palette.textSecondary,
                              size: 20,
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
      },
    );
  }
}
