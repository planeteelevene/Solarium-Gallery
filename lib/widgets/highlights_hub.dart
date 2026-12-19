import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';
import '../screens/media_viewer_screen.dart';
import '../screens/solarium_wrapped_screen.dart';
import '../screens/video_player_screen.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import 'micro_interactions.dart';
import 'sample_artwork.dart';

class HighlightsHubView extends StatelessWidget {
  const HighlightsHubView({
    super.key,
    required this.controller,
    required this.palette,
  });

  final GalleryController controller;
  final SolariumPalette palette;

  void _openWrapped(BuildContext context, {int initialSlide = 0}) {
    HapticFeedback.mediumImpact();
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 280),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        transitionsBuilder: (_, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
        pageBuilder: (_, _, _) => SolariumWrappedScreen(
          controller: controller,
          initialSlide: initialSlide,
        ),
      ),
    );
  }

  void _openMemory(BuildContext context, MediaItem item, List<MediaItem> pool) {
    HapticFeedback.selectionClick();
    final idx = pool.indexWhere((m) => m.id == item.id);
    final safeIdx = idx >= 0 ? idx : 0;
    if (item.isVideo) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VideoPlayerScreen(
            controller: controller,
            albumTitle: 'Highlights',
            item: item,
            playlist: pool,
            initialIndex: safeIdx,
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MediaViewerScreen(
          controller: controller,
          albumId: item.sourceAlbumId ?? '',
          albumTitle: 'Highlights',
          items: pool,
          initialIndex: safeIdx,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final albums = controller.visibleAlbums;
    final flatAlbums = <AlbumItem>[
      for (final a in albums)
        if (a.isGroup) ...a.groupedAlbums else a,
    ]..sort((a, b) => b.displayItemCount.compareTo(a.displayItemCount));

    final topAlbum = flatAlbums.isNotEmpty ? flatAlbums.first : null;
    final favs = controller.favoriteMediaItems;
    final explore = controller.exploreMediaItems;
    final memoryPool = favs.isNotEmpty
        ? favs
        : (explore.isNotEmpty
              ? explore
              : (topAlbum?.items ?? const <MediaItem>[]));
    final memoryItem = memoryPool.isNotEmpty ? memoryPool.first : null;

    final totalCount = controller.formattedTotalMediaCount;
    final totalSize = controller.totalSizeLabel;
    final favCount = favs.length;

    return ListView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 120),
      children: [
        // 1. Top Hero Block
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: palette.border),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _HeroGeometricPainter(
                    lineColor: palette.accentSoftText.withValues(alpha: 0.16),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SOLARIUM GALLERY / 2026 RECAP',
                      style: TextStyle(
                        color: palette.accentSoftText,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.0,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Solarium Wrapped',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 34,
                        height: 1.02,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.9,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Are you ready? Your photos, videos and moments - the year in review.',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 14.5,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 20),
                    MicroPress(
                      onTap: () => _openWrapped(context, initialSlide: 0),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 13,
                        ),
                        decoration: BoxDecoration(
                          color: palette.textPrimary,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Get your Recap',
                              style: TextStyle(
                                color: palette.background,
                                fontSize: 14,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Icons.arrow_forward_rounded,
                              color: palette.background,
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 22),

        // 2. "Your year, at a glance" horizontal bold cards
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'Your year, at a glance',
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.3,
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 158,
          child: ListView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            children: [
              _GlanceBoldCard(
                backgroundColor: const Color(0xFFC8F558),
                foregroundColor: const Color(0xFF10140A),
                kicker: 'THE BIG PICTURE',
                headline: totalCount,
                subtitle: 'memories · $totalSize',
                onTap: () => _openWrapped(context, initialSlide: 1),
              ),
              const SizedBox(width: 12),
              _GlanceBoldCard(
                backgroundColor: const Color(0xFFFF7A6B),
                foregroundColor: const Color(0xFF1A0A08),
                kicker: 'YOUR TOP ALBUM',
                headline: topAlbum?.title ?? 'Camera Roll',
                subtitle: '${topAlbum?.formattedCount ?? '0'} items',
                onTap: () => _openWrapped(context, initialSlide: 7),
              ),
              const SizedBox(width: 12),
              _GlanceBoldCard(
                backgroundColor: const Color(0xFF2D5BFF),
                foregroundColor: Colors.white,
                kicker: 'FAVOURITES',
                headline: '$favCount',
                subtitle: 'hearted keepers',
                onTap: () => _openWrapped(context, initialSlide: 9),
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),

        // 3. "2026 - YOUR GALLERY / Your year, replayed." banner card
        MicroPress(
          onTap: () => _openWrapped(context, initialSlide: 0),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: palette.elevated,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: palette.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '2026 - YOUR GALLERY',
                        style: TextStyle(
                          color: palette.accentSoftText,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.9,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Your year, replayed.',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 21,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text(
                            'Open the recap',
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Icon(
                            Icons.arrow_forward_rounded,
                            color: palette.textPrimary,
                            size: 16,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: palette.accentPill,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '12 stories',
                    style: TextStyle(
                      color: palette.accentPillText,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        // 4. "A MEMORY TO REVISIT" card
        MicroPress(
          onTap: () {
            if (memoryItem != null) {
              _openMemory(context, memoryItem, memoryPool);
            } else {
              _openWrapped(context, initialSlide: 5);
            }
          },
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: palette.card,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: palette.border),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    width: 72,
                    height: 72,
                    child: memoryItem != null
                        ? MediaArtworkTile(
                            item: memoryItem,
                            showBadges: false,
                            thumbnailSize: 180,
                          )
                        : ColoredBox(
                            color: palette.elevated,
                            child: Icon(
                              Icons.photo_library_outlined,
                              color: palette.textSecondary,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'A MEMORY TO REVISIT',
                        style: TextStyle(
                          color: palette.accentSoftText,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.9,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        memoryItem?.dateLabel.isNotEmpty == true
                            ? memoryItem!.dateLabel
                            : 'Saved in 2026',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Text(
                            'Open memory',
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.arrow_forward_rounded,
                            color: palette.textSecondary,
                            size: 15,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _GlanceBoldCard extends StatelessWidget {
  const _GlanceBoldCard({
    required this.backgroundColor,
    required this.foregroundColor,
    required this.kicker,
    required this.headline,
    required this.subtitle,
    required this.onTap,
  });

  final Color backgroundColor;
  final Color foregroundColor;
  final String kicker;
  final String headline;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MicroPress(
      onTap: onTap,
      child: Container(
        width: 174,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              kicker,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: foregroundColor.withValues(alpha: 0.72),
                fontSize: 10,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.8,
              ),
            ),
            const Spacer(),
            Text(
              headline,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: foregroundColor,
                fontSize: 24,
                height: 1.05,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.6,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: foregroundColor.withValues(alpha: 0.82),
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

class _HeroGeometricPainter extends CustomPainter {
  const _HeroGeometricPainter({required this.lineColor});

  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final center = Offset(size.width * 0.90, size.height * 0.16);
    for (var i = 1; i <= 4; i++) {
      canvas.drawCircle(center, 22.0 * i, paint);
    }
    for (var i = -1; i < 4; i++) {
      final x = size.width * (0.55 + i * 0.14);
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + math.min(60, size.height * 0.4), size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HeroGeometricPainter oldDelegate) =>
      oldDelegate.lineColor != lineColor;
}
