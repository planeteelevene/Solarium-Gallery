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
    final liveIsGif = liveCoverAsset != null &&
        ((liveCoverAsset.mimeType ?? '').toLowerCase().contains('gif') ||
            (liveCoverAsset.title ?? '').toLowerCase().endsWith('.gif'));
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
            animated: liveIsGif,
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
        animated: liveIsGif,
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
              // Animate visible GIF previews with DeviceAssetThumbnail's
              // concurrency cap, file-size guard, and static first-frame fallback.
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

/// The polygon shapes available to [SolariumExpressiveLoader], matching
/// Google's Material 3 Expressive `LoadingIndicator` shape sequence.
enum SolariumLoaderShape {
  softBurst,
  cookie9Sided,
  roundedPentagon,
  pill,
  roundedTriangle,
  cookie4Sided,
  softCircle,
}

/// Single place to configure the Material 3 Expressive loading indicator:
/// shape order, rounding, fill/outline mode, timing, and theme colour mapping.
class SolariumLoaderConfig {
  const SolariumLoaderConfig({
    this.shapes = defaultShapes,
    this.beatDuration = const Duration(milliseconds: 650),
    this.morphFraction = 0.68,
    this.filled = true,
    this.strokeWidth = 3.0,
    this.cornerRounding = 1.0,
    this.containerScale = 1.48,
    this.rotationTurnsPerCycle = 1.0,
    this.showTrackRing = false,
  });

  /// Material 3 Expressive default 7-shape morphing sequence.
  static const List<SolariumLoaderShape> defaultShapes = <SolariumLoaderShape>[
    SolariumLoaderShape.softBurst,
    SolariumLoaderShape.cookie9Sided,
    SolariumLoaderShape.roundedPentagon,
    SolariumLoaderShape.pill,
    SolariumLoaderShape.roundedTriangle,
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

  /// 0.0 = sharper corners, 1.0 = default Material 3 Expressive rounding.
  final double cornerRounding;

  /// Circular container diameter relative to the indicator size.
  final double containerScale;

  /// Total continuous rotation turns per full shape cycle.
  final double rotationTurnsPerCycle;

  /// Draws a subtle static translucent circular track ring behind the polygon.
  final bool showTrackRing;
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

  /// Defaults to a subtle translucent neutral/theme circle when omitted.
  final Color? containerColor;
  final SolariumLoaderConfig config;

  @override
  State<SolariumExpressiveLoader> createState() =>
      _SolariumExpressiveLoaderState();
}

/// Process-wide clock so the Material You morphing logo/loader keeps running
/// continuously across navigation, rebuilds, scrolling, and scans without ever
/// resetting or pausing.
final Stopwatch _globalMorphStopwatch = Stopwatch()..start();

class _SolariumExpressiveLoaderState extends State<SolariumExpressiveLoader>
    with SingleTickerProviderStateMixin {
  late final int _cycleDurationUs =
      (widget.config.beatDuration.inMilliseconds *
              widget.config.shapes.length.clamp(1, 32)) *
          1000;
  late final AnimationController _ticker = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..repeat();

  double get _continuousProgress {
    if (_cycleDurationUs <= 0) return 0.0;
    return (_globalMorphStopwatch.elapsedMicroseconds % _cycleDurationUs) /
        _cycleDurationUs;
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final indicatorColor = widget.color ?? scheme.primary;
    final trackColor =
        widget.containerColor ??
        scheme.onSurface.withValues(alpha: 0.10);

    final indicator = IgnorePointer(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _ticker,
            builder: (_, _) => CustomPaint(
              painter: _M3ExpressiveLoadingPainter(
                progress: _continuousProgress,
                color: indicatorColor,
                trackColor: trackColor,
                config: widget.config,
              ),
            ),
          ),
        ),
      ),
    );

    if (!widget.contained) return indicator;
    final outerSize = widget.size * widget.config.containerScale;
    return Container(
      width: outerSize,
      height: outerSize,
      decoration: BoxDecoration(
        color: trackColor,
        shape: BoxShape.circle,
        border: Border.all(
          color: scheme.onSurface.withValues(alpha: 0.08),
          width: 1.0,
        ),
      ),
      alignment: Alignment.center,
      child: indicator,
    );
  }
}

/// Damped spring curve modeled after Material 3 Expressive spatial motion
/// (`dampingRatio = 0.65`, smooth overshoot & settle with zero snapping).
double _expressiveSpring(double t) {
  if (t <= 0.0) return 0.0;
  if (t >= 1.0) return 1.0;
  const zeta = 0.68;
  const omega = 10.5;
  final wd = omega * math.sqrt(1.0 - zeta * zeta);
  final env = math.exp(-zeta * omega * t);
  final v =
      1.0 - env * (math.cos(wd * t) + (zeta * omega / wd) * math.sin(wd * t));
  return v;
}

/// Precomputed arc-length-resampled closed unit contour (240 points) for
/// artifact-free, silky-smooth morphing between arbitrary rounded polygons.
class _NormalizedContour {
  _NormalizedContour(this.points);

  final List<Offset> points;

  static const int sampleCount = 240;

  static _NormalizedContour fromPolygonVertices(
    List<Offset> vertices, {
    required double cornerFraction,
  }) {
    final n = vertices.length;
    final dense = <Offset>[];
    final cf = cornerFraction.clamp(0.05, 0.48);

    // Quadratic Bézier fillet at every vertex for true geometric rounding.
    const stepsPerCorner = 12;
    const stepsPerEdge = 4;
    for (var i = 0; i < n; i++) {
      final prev = vertices[(i - 1 + n) % n];
      final curr = vertices[i];
      final next = vertices[(i + 1) % n];

      final start = Offset(
        curr.dx + (prev.dx - curr.dx) * cf,
        curr.dy + (prev.dy - curr.dy) * cf,
      );
      final end = Offset(
        curr.dx + (next.dx - curr.dx) * cf,
        curr.dy + (next.dy - curr.dy) * cf,
      );

      for (var s = 0; s <= stepsPerCorner; s++) {
        final t = s / stepsPerCorner;
        final inv = 1.0 - t;
        final x = inv * inv * start.dx + 2 * inv * t * curr.dx + t * t * end.dx;
        final y = inv * inv * start.dy + 2 * inv * t * curr.dy + t * t * end.dy;
        dense.add(Offset(x, y));
      }

      final nextPrev = curr;
      final nextNext = vertices[(i + 2) % n];
      final nextStart = Offset(
        next.dx + (nextPrev.dx - next.dx) * cf,
        next.dy + (nextPrev.dy - next.dy) * cf,
      );
      for (var s = 1; s < stepsPerEdge; s++) {
        final t = s / stepsPerEdge;
        dense.add(Offset.lerp(end, nextStart, t)!);
      }
      // Avoid unused warning on nextNext when computing edge midpoint.
      if (nextNext.dx.isNaN) break;
    }

    return _resampleByArcLength(dense);
  }

  static _NormalizedContour _resampleByArcLength(List<Offset> dense) {
    final len = dense.length;
    final cum = List<double>.filled(len + 1, 0.0);
    for (var i = 1; i <= len; i++) {
      final a = dense[i - 1];
      final b = dense[i % len];
      cum[i] = cum[i - 1] + (b - a).distance;
    }
    final total = cum[len];
    if (total <= 1e-6) {
      return _NormalizedContour(List.filled(sampleCount, Offset.zero));
    }

    final resampled = <Offset>[];
    var seg = 0;
    for (var i = 0; i < sampleCount; i++) {
      final targetDist = (i / sampleCount) * total;
      while (seg < len - 1 && cum[seg + 1] < targetDist) {
        seg++;
      }
      final segLen = cum[seg + 1] - cum[seg];
      final localT = segLen > 1e-6 ? (targetDist - cum[seg]) / segLen : 0.0;
      resampled.add(Offset.lerp(dense[seg], dense[(seg + 1) % len], localT)!);
    }

    // Center & normalize max radius to 1.0 for balanced visual scale.
    var cx = 0.0;
    var cy = 0.0;
    for (final p in resampled) {
      cx += p.dx;
      cy += p.dy;
    }
    cx /= sampleCount;
    cy /= sampleCount;
    var maxR = 0.0;
    final centered = <Offset>[];
    for (final p in resampled) {
      final d = Offset(p.dx - cx, p.dy - cy);
      if (d.distance > maxR) maxR = d.distance;
      centered.add(d);
    }
    final invR = maxR > 1e-6 ? 1.0 / maxR : 1.0;
    return _NormalizedContour([
      for (final p in centered) Offset(p.dx * invR, p.dy * invR),
    ]);
  }
}

final Map<SolariumLoaderShape, _NormalizedContour> _cachedContours = {
  SolariumLoaderShape.softBurst: _buildStarContour(
    points: 10,
    innerRadius: 0.72,
    rounding: 0.42,
  ),
  SolariumLoaderShape.cookie9Sided: _buildStarContour(
    points: 9,
    innerRadius: 0.80,
    rounding: 0.46,
  ),
  SolariumLoaderShape.roundedPentagon: _buildRegularPolygonContour(
    sides: 5,
    rounding: 0.34,
  ),
  SolariumLoaderShape.pill: _buildPillContour(aspect: 1.48),
  SolariumLoaderShape.roundedTriangle: _buildRegularPolygonContour(
    sides: 3,
    rounding: 0.36,
  ),
  SolariumLoaderShape.cookie4Sided: _buildStarContour(
    points: 4,
    innerRadius: 0.70,
    rounding: 0.48,
  ),
  SolariumLoaderShape.softCircle: _buildOvalContour(rx: 1.0, ry: 0.86),
};

_NormalizedContour _buildRegularPolygonContour({
  required int sides,
  required double rounding,
}) {
  final verts = <Offset>[
    for (var i = 0; i < sides; i++)
      Offset(
        math.cos((i / sides) * 2 * math.pi - math.pi / 2),
        math.sin((i / sides) * 2 * math.pi - math.pi / 2),
      ),
  ];
  return _NormalizedContour.fromPolygonVertices(
    verts,
    cornerFraction: rounding,
  );
}

_NormalizedContour _buildStarContour({
  required int points,
  required double innerRadius,
  required double rounding,
}) {
  final total = points * 2;
  final verts = <Offset>[
    for (var i = 0; i < total; i++)
      Offset(
        (i.isEven ? 1.0 : innerRadius) *
            math.cos((i / total) * 2 * math.pi - math.pi / 2),
        (i.isEven ? 1.0 : innerRadius) *
            math.sin((i / total) * 2 * math.pi - math.pi / 2),
      ),
  ];
  return _NormalizedContour.fromPolygonVertices(
    verts,
    cornerFraction: rounding,
  );
}

_NormalizedContour _buildPillContour({required double aspect}) {
  final r = 0.62;
  final halfStraight = r * (aspect - 1.0);
  final dense = <Offset>[];
  const arcSteps = 40;
  // Right semicircle (-pi/2 to pi/2)
  for (var i = 0; i <= arcSteps; i++) {
    final a = -math.pi / 2 + (i / arcSteps) * math.pi;
    dense.add(Offset(halfStraight + r * math.cos(a), r * math.sin(a)));
  }
  // Left semicircle (pi/2 to 3*pi/2)
  for (var i = 0; i <= arcSteps; i++) {
    final a = math.pi / 2 + (i / arcSteps) * math.pi;
    dense.add(Offset(-halfStraight + r * math.cos(a), r * math.sin(a)));
  }
  // Tilt 30 degrees for Material 3 Expressive silhouette dynamism.
  final cosT = math.cos(-math.pi / 6);
  final sinT = math.sin(-math.pi / 6);
  final tilted = [
    for (final p in dense)
      Offset(p.dx * cosT - p.dy * sinT, p.dx * sinT + p.dy * cosT),
  ];
  return _NormalizedContour._resampleByArcLength(tilted);
}

_NormalizedContour _buildOvalContour({
  required double rx,
  required double ry,
}) {
  final dense = <Offset>[
    for (var i = 0; i < 160; i++)
      Offset(
        rx * math.cos((i / 160) * 2 * math.pi),
        ry * math.sin((i / 160) * 2 * math.pi),
      ),
  ];
  return _NormalizedContour._resampleByArcLength(dense);
}

class _M3ExpressiveLoadingPainter extends CustomPainter {
  const _M3ExpressiveLoadingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.config,
  });

  final double progress;
  final Color color;
  final Color trackColor;
  final SolariumLoaderConfig config;

  @override
  void paint(Canvas canvas, Size size) {
    final shapes = config.shapes.isEmpty
        ? SolariumLoaderConfig.defaultShapes
        : config.shapes;
    final count = shapes.length;
    final scaled = progress * count;
    final step = scaled.floor() % count;
    final localT = scaled - scaled.floor();

    final morphRaw = (localT / config.morphFraction.clamp(0.15, 1.0)).clamp(
      0.0,
      1.0,
    );
    final morph = _expressiveSpring(morphRaw);
    final rotImpulse = Curves.easeInOutCubic.transform(morphRaw);
    // Subtle breathing scale pulse that peaks mid-morph and settles cleanly to 1.0.
    final settleScale = 1.0 + 0.035 * math.sin(morphRaw * math.pi);

    // Seamless full-turn global rotation + cycle-aligned impulse so wrapping
    // from progress = 1.0 back to 0.0 is always exact mod 2π (zero snap/clip).
    final wholeTurns = config.rotationTurnsPerCycle.roundToDouble().clamp(
      0.0,
      4.0,
    );
    final angle =
        (progress * 2 * math.pi * wholeTurns) +
        (((step + rotImpulse) / count) * 2 * math.pi);

    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.40 * settleScale;

    if (config.showTrackRing) {
      canvas.drawCircle(
        center,
        math.min(size.width, size.height) * 0.48,
        Paint()
          ..color = trackColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.5, size.width * 0.03)
          ..isAntiAlias = true,
      );
    }

    final contourA = _cachedContours[shapes[step]]!;
    final contourB = _cachedContours[shapes[(step + 1) % count]]!;
    final ptsA = contourA.points;
    final ptsB = contourB.points;
    final n = _NormalizedContour.sampleCount;

    final path = Path();
    for (var i = 0; i < n; i++) {
      final px = ptsA[i].dx + (ptsB[i].dx - ptsA[i].dx) * morph;
      final py = ptsA[i].dy + (ptsB[i].dy - ptsA[i].dy) * morph;
      if (i == 0) {
        path.moveTo(px * radius, py * radius);
      } else {
        path.lineTo(px * radius, py * radius);
      }
    }
    path.close();

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);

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
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _M3ExpressiveLoadingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.config != config;
}
