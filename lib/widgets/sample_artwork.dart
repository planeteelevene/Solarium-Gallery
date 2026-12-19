import 'dart:math' as math;
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';
import '../services/device_media_service.dart';

class AlbumCoverArtwork extends StatelessWidget {
  const AlbumCoverArtwork({
    super.key,
    required this.album,
    this.borderRadius = 18,
  });

  final AlbumItem album;
  final double borderRadius;

  static final Map<String, ImageProvider> _cachedCoverProviders =
      <String, ImageProvider>{};

  static ImageProvider _cachedCoverProviderFor(String path) {
    final existing = _cachedCoverProviders.remove(path);
    if (existing != null) {
      return _cachedCoverProviders[path] = existing;
    }
    if (_cachedCoverProviders.length >= 250) {
      _cachedCoverProviders.remove(_cachedCoverProviders.keys.first);
    }
    return _cachedCoverProviders[path] = ResizeImage(
      FileImage(File(path)),
      width: 540,
    );
  }

  @override
  Widget build(BuildContext context) {
    const fallback = ColoredBox(color: Colors.black);
    final liveCoverAsset = album.isCustomCoverLocked
        ? (album.customCover?.assetEntity ?? album.coverAsset)
        : (album.customCover?.assetEntity ??
              album.coverAsset ??
              album.items.firstOrNull?.assetEntity);
    final cachedPath = album.isCustomCoverLocked
        ? album.coverOverridePath
        : album.cachedCoverPath;
    final hasCachedPath = cachedPath != null && cachedPath.isNotEmpty;
    final cachedImage = hasCachedPath
        ? Image(
            key: ValueKey('cached_cover_${album.id}'),
            image: _cachedCoverProviderFor(cachedPath),
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            gaplessPlayback: true,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, _, _) =>
                liveCoverAsset != null ? const SizedBox.shrink() : fallback,
          )
        : null;
    final Widget artwork;
    if (album.isGroup && !album.hasLockedCustomCover) {
      artwork = GroupedAlbumArtwork(album: album);
    } else if (liveCoverAsset != null && cachedImage != null) {
      artwork = Stack(
        fit: StackFit.expand,
        children: [
          cachedImage,
          DeviceAssetThumbnail(
            key: ValueKey('cover_${album.id}'),
            asset: liveCoverAsset,
            size: 540,
            fit: BoxFit.cover,
            pinInCache: true,
            placeholder: const SizedBox.shrink(),
          ),
        ],
      );
    } else if (liveCoverAsset != null) {
      artwork = DeviceAssetThumbnail(
        key: ValueKey('cover_${album.id}'),
        asset: liveCoverAsset,
        size: 540,
        fit: BoxFit.cover,
        pinInCache: true,
        placeholder: fallback,
      );
    } else {
      artwork = cachedImage ?? fallback;
    }
    return RepaintBoundary(
      child: AspectRatio(
        aspectRatio: 1,
        child: borderRadius > 0
            ? ClipRRect(
                borderRadius: BorderRadius.circular(borderRadius),
                child: artwork,
              )
            : artwork,
      ),
    );
  }
}

/// A grouped album is intentionally rendered as a small folder wall instead
/// of a single cover. This makes the nested albums legible at a glance while
/// retaining the same square footprint as a normal album card.
class GroupedAlbumArtwork extends StatelessWidget {
  const GroupedAlbumArtwork({super.key, required this.album});

  final AlbumItem album;

  @override
  Widget build(BuildContext context) {
    final children = album.groupedAlbums.take(4).toList(growable: false);
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: 8,
          right: 8,
          top: 7,
          bottom: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
            ),
          ),
        ),
        Positioned(
          left: 4,
          right: 4,
          top: 3,
          bottom: 4,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              return GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                itemCount: children.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 4,
                  mainAxisSpacing: 4,
                ),
                itemBuilder: (context, index) {
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: AlbumCoverArtwork(album: children[index]),
                  );
                },
              );
            },
          ),
        ),
        Positioned(
          left: 12,
          top: 10,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.58),
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(
                Icons.folder_copy_rounded,
                color: Colors.white,
                size: 15,
              ),
            ),
          ),
        ),
        Positioned(
          right: 11,
          bottom: 10,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                '${album.groupedAlbums.length} folders',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ignore: unused_element
class _AlbumCoverPainter extends CustomPainter {
  const _AlbumCoverPainter({required this.style, required this.palette});

  final int style;
  final List<Color> palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final primary = palette[0];
    final secondary = palette.length > 1 ? palette[1] : Colors.black;
    final accent = palette.length > 2 ? palette[2] : Colors.white;

    // Base rich gradient
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [primary, secondary],
        ).createShader(rect),
    );

    final w = size.width;
    final h = size.height;

    switch (style % 11) {
      case 0: // SoftGrey: crimson underwater glow + floating koi shapes
        for (var i = 0; i < 4; i++) {
          final cx = w * (0.3 + i * 0.16);
          final cy = h * (0.22 + (i % 2) * 0.14);
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(cx, cy),
              width: w * 0.07,
              height: h * 0.14,
            ),
            Paint()..color = accent.withValues(alpha: 0.78),
          );
        }
        canvas.drawCircle(
          Offset(w * 0.56, h * 0.68),
          w * 0.22,
          Paint()..color = const Color(0xFFFF9885).withValues(alpha: 0.25),
        );
        break;

      case 1: // Vintage Radar: green vertical balcony slats + warm lantern
        final slatPaint = Paint()
          ..color = const Color(0xFF0C2E09).withValues(alpha: 0.7);
        for (var x = 0.08; x < 0.95; x += 0.12) {
          canvas.drawRect(
            Rect.fromLTWH(w * x, h * 0.05, w * 0.05, h * 0.65),
            slatPaint,
          );
        }
        canvas.drawCircle(
          Offset(w * 0.55, h * 0.25),
          w * 0.11,
          Paint()..color = accent,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(w * 0.5, h * 0.54),
              width: w * 0.44,
              height: h * 0.18,
            ),
            const Radius.circular(4),
          ),
          Paint()..color = const Color(0xFFD6E89E).withValues(alpha: 0.85),
        );
        break;

      case 2: // Universal Studios: blue tiled grid + centered white card
        final tilePaint = Paint()
          ..color = const Color(0xFF286ED4).withValues(alpha: 0.55);
        for (var row = 0; row < 4; row++) {
          for (var col = 0; col < 4; col++) {
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(
                  w * (0.04 + col * 0.24),
                  h * (0.04 + row * 0.24),
                  w * 0.2,
                  h * 0.2,
                ),
                const Radius.circular(3),
              ),
              tilePaint,
            );
          }
        }
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(w * 0.52, h * 0.50),
              width: w * 0.34,
              height: h * 0.44,
            ),
            const Radius.circular(5),
          ),
          Paint()..color = accent,
        );
        break;

      case 3: // Tumblr Universe: cream label with bold red header & stripes
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.08, h * 0.06, w * 0.84, h * 0.72),
            const Radius.circular(6),
          ),
          Paint()..color = const Color(0xFFF6F1E8),
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.14, h * 0.14, w * 0.72, h * 0.16),
          Paint()..color = const Color(0xFFC2302A),
        );
        for (var y = 0.36; y <= 0.62; y += 0.08) {
          canvas.drawRect(
            Rect.fromLTWH(w * 0.16, h * y, w * 0.68, h * 0.03),
            Paint()..color = const Color(0xFF3E302C).withValues(alpha: 0.5),
          );
        }
        break;

      case 4: // Screenshots: angled smartphone frame
        canvas.save();
        canvas.translate(w * 0.52, h * 0.48);
        canvas.rotate(-0.18);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: w * 0.52,
              height: h * 0.82,
            ),
            const Radius.circular(10),
          ),
          Paint()..color = const Color(0xFF1F1D22),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: w * 0.45,
              height: h * 0.74,
            ),
            const Radius.circular(7),
          ),
          Paint()..color = accent,
        );
        for (var i = -3; i <= 2; i++) {
          canvas.drawRect(
            Rect.fromCenter(
              center: Offset(0, i * h * 0.08),
              width: w * 0.32,
              height: h * 0.025,
            ),
            Paint()..color = Colors.black38,
          );
        }
        canvas.restore();
        break;

      case 5: // Random Radar: moody teal portrait silhouette
        canvas.drawCircle(
          Offset(w * 0.52, h * 0.36),
          w * 0.18,
          Paint()..color = const Color(0xFF7B5C4A).withValues(alpha: 0.75),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(w * 0.52, h * 0.74),
              width: w * 0.56,
              height: h * 0.46,
            ),
            const Radius.circular(24),
          ),
          Paint()..color = const Color(0xFF112921),
        );
        break;

      case 6: // GUEST: golden archway + silhouette
        canvas.drawRect(
          Rect.fromLTWH(w * 0.32, h * 0.14, w * 0.52, h * 0.65),
          Paint()..color = const Color(0xFFFFF6D6).withValues(alpha: 0.8),
        );
        canvas.drawCircle(
          Offset(w * 0.54, h * 0.46),
          w * 0.09,
          Paint()..color = accent,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(w * 0.54, h * 0.74),
              width: w * 0.34,
              height: h * 0.4,
            ),
            const Radius.circular(14),
          ),
          Paint()..color = const Color(0xFF423626),
        );
        break;

      case 7: // FAMILY SHOOTS: dual festive teal/gold figures
        for (final dx in [0.34, 0.68]) {
          canvas.drawCircle(
            Offset(w * dx, h * 0.25),
            w * 0.12,
            Paint()..color = const Color(0xFF2884BA),
          );
          canvas.drawCircle(
            Offset(w * dx, h * 0.38),
            w * 0.11,
            Paint()..color = const Color(0xFF8C5A3C),
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset(w * dx, h * 0.68),
                width: w * 0.30,
                height: h * 0.42,
              ),
              const Radius.circular(12),
            ),
            Paint()..color = const Color(0xFF185E94),
          );
        }
        break;

      case 8: // Documents: monochrome subtle portrait shadow
        canvas.drawCircle(
          Offset(w * 0.36, h * 0.44),
          w * 0.36,
          Paint()..color = Colors.white.withValues(alpha: 0.18),
        );
        canvas.drawCircle(
          Offset(w * 0.58, h * 0.48),
          w * 0.09,
          Paint()..color = Colors.white.withValues(alpha: 0.26),
        );
        break;

      case 9: // Canva: botanical circles + bold quote bars
        for (var i = 0; i < 6; i++) {
          final angle = i * math.pi / 3;
          canvas.drawCircle(
            Offset(
              w * 0.5 + math.cos(angle) * w * 0.26,
              h * 0.42 + math.sin(angle) * h * 0.24,
            ),
            w * 0.22,
            Paint()..color = const Color(0xFF4A782D).withValues(alpha: 0.5),
          );
        }
        for (var y = 0.24; y <= 0.58; y += 0.09) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset(w * 0.5, h * y),
                width: w * 0.72,
                height: h * 0.05,
              ),
              const Radius.circular(2),
            ),
            Paint()..color = const Color(0xFFEDF7D5).withValues(alpha: 0.9),
          );
        }
        break;

      default: // BOOK COVERS: sunset glow + editorial bands
        canvas.drawCircle(
          Offset(w * 0.5, h * 0.46),
          w * 0.32,
          Paint()..color = accent.withValues(alpha: 0.55),
        );
        for (var y = 0.22; y <= 0.52; y += 0.11) {
          canvas.drawRect(
            Rect.fromCenter(
              center: Offset(w * 0.5, h * y),
              width: w * 0.56,
              height: h * 0.045,
            ),
            Paint()..color = const Color(0xFFFFD8C2).withValues(alpha: 0.85),
          );
        }
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _AlbumCoverPainter oldDelegate) =>
      oldDelegate.style != style || oldDelegate.palette != palette;
}

class MediaArtworkTile extends StatelessWidget {
  const MediaArtworkTile({
    super.key,
    required this.item,
    this.showBadges = true,
    this.borderRadius = 0,
    this.thumbnailSize = 180,
    this.fullResolution = false,
    this.fit = BoxFit.cover,
    this.decodeWidth,
  });

  final MediaItem item;
  final bool showBadges;
  final double borderRadius;
  final int thumbnailSize;
  final bool fullResolution;
  final BoxFit fit;
  final int? decodeWidth;

  @override
  Widget build(BuildContext context) {
    const fallback = ColoredBox(color: Colors.black);

    Widget content;
    if (item.assetEntity != null) {
      content = fullResolution
          ? DeviceFullImage(
              asset: item.assetEntity!,
              fit: fit,
              cacheWidth: decodeWidth ?? 1440,
            )
          : DeviceAssetThumbnail(
              asset: item.assetEntity!,
              size: thumbnailSize,
              fit: fit,
              animated: item.isGif,
              placeholder: fallback,
            );
    } else {
      content = fallback;
    }

    final badgeLabel = item.isGif
        ? 'GIF'
        : (item.isVideo &&
                  item.durationLabel != null &&
                  item.durationLabel!.isNotEmpty &&
                  item.durationLabel != '0:00' &&
                  item.durationLabel != '00:00' &&
                  item.durationLabel != '0:00:00'
              ? item.durationLabel!
              : null);
    if (badgeLabel != null) {
      content = Stack(
        fit: StackFit.expand,
        children: [
          content,
          Positioned(
            right: 3,
            bottom: 3,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.68),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                badgeLabel,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 8,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (borderRadius > 0) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: content,
      );
    }
    return content;
  }
}

// ignore: unused_element
class _MediaArtPainter extends CustomPainter {
  const _MediaArtPainter({required this.variant, required this.palette});

  final int variant;
  final List<Color> palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final c0 = palette[0];
    final c1 = palette.length > 1 ? palette[1] : Colors.black;
    final c2 = palette.length > 2 ? palette[2] : Colors.white;

    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c0, c1],
        ).createShader(rect),
    );

    final w = size.width;
    final h = size.height;

    switch (variant % 9) {
      case 0: // Poster split + bold center emblem
        canvas.drawCircle(
          Offset(w * 0.5, h * 0.45),
          w * 0.28,
          Paint()..color = c2.withValues(alpha: 0.85),
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.14, h * 0.76, w * 0.72, h * 0.10),
          Paint()..color = Colors.white.withValues(alpha: 0.75),
        );
        break;
      case 1: // Diagonal color-block graphic
        final p = Path()
          ..moveTo(0, h * 0.7)
          ..lineTo(w, h * 0.25)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(p, Paint()..color = c2.withValues(alpha: 0.78));
        canvas.drawCircle(
          Offset(w * 0.28, h * 0.30),
          w * 0.14,
          Paint()..color = Colors.white.withValues(alpha: 0.85),
        );
        break;
      case 2: // Framed gallery illustration
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.14, h * 0.12, w * 0.72, h * 0.76),
            const Radius.circular(4),
          ),
          Paint()..color = c2.withValues(alpha: 0.35),
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(w * 0.5, h * 0.44),
            width: w * 0.34,
            height: h * 0.44,
          ),
          Paint()..color = c2,
        );
        break;
      case 3: // Horizon landscape / sunset
        canvas.drawRect(
          Rect.fromLTWH(0, h * 0.58, w, h * 0.42),
          Paint()..color = c1.withValues(alpha: 0.85),
        );
        canvas.drawCircle(
          Offset(w * 0.52, h * 0.44),
          w * 0.20,
          Paint()..color = c2,
        );
        break;
      case 4: // Architectural grid windows
        final winPaint = Paint()..color = c2.withValues(alpha: 0.85);
        for (var r = 0; r < 3; r++) {
          for (var c = 0; c < 3; c++) {
            canvas.drawRect(
              Rect.fromLTWH(
                w * (0.15 + c * 0.26),
                h * (0.15 + r * 0.26),
                w * 0.16,
                h * 0.18,
              ),
              winPaint,
            );
          }
        }
        break;
      case 5: // Character / portrait bust
        canvas.drawCircle(
          Offset(w * 0.5, h * 0.38),
          w * 0.18,
          Paint()..color = c2,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(w * 0.5, h * 0.78),
              width: w * 0.54,
              height: h * 0.42,
            ),
            const Radius.circular(14),
          ),
          Paint()..color = c2.withValues(alpha: 0.72),
        );
        break;
      case 6: // Comic panel stripes
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w * 0.48, h * 0.48),
          Paint()..color = c2.withValues(alpha: 0.65),
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.52, h * 0.52, w * 0.48, h * 0.48),
          Paint()..color = c2.withValues(alpha: 0.9),
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.18, h * 0.38, w * 0.64, h * 0.24),
          Paint()..color = Colors.white.withValues(alpha: 0.85),
        );
        break;
      case 7: // Radial burst / pop art
        canvas.drawCircle(
          Offset(w * 0.5, h * 0.5),
          w * 0.38,
          Paint()..color = c2.withValues(alpha: 0.35),
        );
        canvas.drawCircle(
          Offset(w * 0.5, h * 0.5),
          w * 0.22,
          Paint()..color = c2,
        );
        break;
      default: // Editorial card with accent bars
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.12, h * 0.12, w * 0.76, h * 0.76),
            const Radius.circular(4),
          ),
          Paint()..color = Colors.white.withValues(alpha: 0.18),
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.20, h * 0.24, w * 0.60, h * 0.14),
          Paint()..color = c2,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.20, h * 0.48, w * 0.44, h * 0.08),
          Paint()..color = Colors.white.withValues(alpha: 0.7),
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _MediaArtPainter oldDelegate) =>
      oldDelegate.variant != variant || oldDelegate.palette != palette;
}

/// The polygon shapes available to [SolariumExpressiveLoader].
enum SolariumLoaderShape {
  softBurst,
  roundedTriangle,
  cookie9Sided,
  roundedPentagon,
  pill,
  cookie4Sided,
  softCircle,
}

/// Single place to configure the Material 3 Expressive loading indicator:
/// shape order, rounding, fill/outline mode, timing, and theme colour mapping.
class SolariumLoaderConfig {
  const SolariumLoaderConfig({
    this.shapes = defaultShapes,
    this.beatDuration = const Duration(milliseconds: 650),
    this.morphFraction = 0.62,
    this.filled = true,
    this.strokeWidth = 3.0,
    this.cornerRounding = 1.0,
    this.containerScale = 1.45,
    this.rotationTurnsPerCycle = 1.0,
  });

  /// Exact 7-shape transition sequence (swap or reorder here without touching the painter).
  static const List<SolariumLoaderShape> defaultShapes = <SolariumLoaderShape>[
    SolariumLoaderShape.softBurst,
    SolariumLoaderShape.roundedTriangle,
    SolariumLoaderShape.cookie9Sided,
    SolariumLoaderShape.roundedPentagon,
    SolariumLoaderShape.pill,
    SolariumLoaderShape.cookie4Sided,
    SolariumLoaderShape.softCircle,
  ];

  final List<SolariumLoaderShape> shapes;
  final Duration beatDuration;

  /// Portion of each beat spent morphing (spring curve); the remainder holds.
  final double morphFraction;

  /// Filled solid silhouette when `true`; outlined stroke when `false`.
  final bool filled;
  final double strokeWidth;

  /// 0.0 = sharper corners, 1.0 = default soft rounding.
  final double cornerRounding;

  /// Circular container diameter relative to the indicator size.
  final double containerScale;

  /// Total continuous rotation turns per full shape cycle.
  final double rotationTurnsPerCycle;
}

class SolariumExpressiveLoader extends StatefulWidget {
  const SolariumExpressiveLoader({
    super.key,
    this.color,
    this.size = 48,
    this.contained = false,
    this.containerColor,
    this.config = const SolariumLoaderConfig(),
  });

  /// Defaults to `Theme.of(context).colorScheme.primary` when omitted.
  final Color? color;
  final double size;
  final bool contained;

  /// Defaults to `Theme.of(context).colorScheme.secondaryContainer` when omitted.
  final Color? containerColor;
  final SolariumLoaderConfig config;

  @override
  State<SolariumExpressiveLoader> createState() =>
      _SolariumExpressiveLoaderState();
}

class _SolariumExpressiveLoaderState extends State<SolariumExpressiveLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(
      milliseconds:
          widget.config.beatDuration.inMilliseconds *
          widget.config.shapes.length.clamp(1, 32),
    ),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final indicatorColor = widget.color ?? scheme.primary;
    final indicator = SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (_, _) => CustomPaint(
          painter: _M3ExpressiveLoadingPainter(
            progress: _controller.value,
            color: indicatorColor,
            config: widget.config,
          ),
        ),
      ),
    );

    if (!widget.contained) return indicator;
    return Container(
      width: widget.size * widget.config.containerScale,
      height: widget.size * widget.config.containerScale,
      decoration: BoxDecoration(
        color: widget.containerColor ?? scheme.secondaryContainer,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: indicator,
    );
  }
}

class _M3ExpressiveLoadingPainter extends CustomPainter {
  const _M3ExpressiveLoadingPainter({
    required this.progress,
    required this.color,
    required this.config,
  });

  final double progress;
  final Color color;
  final SolariumLoaderConfig config;

  static const int _samples = 180;

  static double _shapeRadius(
    SolariumLoaderShape shape,
    double theta,
    double base,
    double rounding,
  ) {
    final rFactor = rounding.clamp(0.0, 1.5);
    switch (shape) {
      case SolariumLoaderShape.softBurst:
        return base * (0.90 + (0.14 * rFactor) * math.cos(10 * theta));
      case SolariumLoaderShape.roundedTriangle:
        final sector = (theta % (2 * math.pi / 3)) - (math.pi / 3);
        final sharpness = 0.78 + (1.0 - rFactor.clamp(0.0, 1.0)) * 0.18;
        final tri = 0.72 / math.cos(sector * sharpness);
        return base * tri;
      case SolariumLoaderShape.cookie9Sided:
        return base * (0.93 + (0.10 * rFactor) * math.cos(9 * theta));
      case SolariumLoaderShape.roundedPentagon:
        final sector = (theta % (2 * math.pi / 5)) - (math.pi / 5);
        final sharpness = 0.72 + (1.0 - rFactor.clamp(0.0, 1.0)) * 0.22;
        final poly = 0.84 / math.cos(sector * sharpness);
        return base * poly;
      case SolariumLoaderShape.pill:
        final c = math.cos(theta);
        final s = math.sin(theta);
        final rx = base * 1.12;
        final ry = base * 0.68;
        return (rx * ry) / math.sqrt(ry * ry * c * c + rx * rx * s * s);
      case SolariumLoaderShape.cookie4Sided:
        return base * (0.92 + (0.15 * rFactor) * math.cos(4 * theta));
      case SolariumLoaderShape.softCircle:
        return base * (0.96 + 0.04 * math.cos(2 * theta));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final shapes = config.shapes.isEmpty
        ? SolariumLoaderConfig.defaultShapes
        : config.shapes;
    final count = shapes.length;
    final scaled = progress * count;
    final step = scaled.floor() % count;
    final localT = scaled - scaled.floor();

    // Spring-damped morph during morphFraction of each beat, then settle hold
    final morphRaw = (localT / config.morphFraction.clamp(0.1, 1.0)).clamp(
      0.0,
      1.0,
    );
    final morph = Curves.easeOutBack.transform(morphRaw);
    final rotTween = Curves.easeOutCubic.transform(morphRaw);

    // Continuous drift + equal angular impulse per morph beat
    final baseAngle =
        (progress * 2 * math.pi * config.rotationTurnsPerCycle) +
        ((step + rotTween) * (2 * math.pi / count));

    final center = Offset(size.width / 2, size.height / 2);
    final baseRadius = size.width * 0.37;
    final path = Path();

    final shapeA = shapes[step];
    final shapeB = shapes[(step + 1) % count];
    for (int i = 0; i <= _samples; i++) {
      final theta = (i / _samples) * 2 * math.pi;
      final rA = _shapeRadius(shapeA, theta, baseRadius, config.cornerRounding);
      final rB = _shapeRadius(shapeB, theta, baseRadius, config.cornerRounding);
      final r = rA + (rB - rA) * morph;
      final worldAngle = theta + baseAngle;
      final x = center.dx + r * math.cos(worldAngle);
      final y = center.dy + r * math.sin(worldAngle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();

    final paint = Paint()
      ..color = color
      ..isAntiAlias = true;
    if (config.filled) {
      paint.style = PaintingStyle.fill;
    } else {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = config.strokeWidth
        ..strokeJoin = StrokeJoin.round;
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _M3ExpressiveLoadingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.config != config;
}
