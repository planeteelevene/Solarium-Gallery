import 'dart:math' as math;

import 'package:path_drawing/path_drawing.dart';

import 'package:material_ui/material_ui.dart';

enum NavIconMotionKind {
  trash,
  sparkle,
  planet,
  folder,
  heart,
  vault,
  search,
  settings,
  more,
}

enum _GlyphPart {
  full,
  folderBack,
  folderFront,
  vaultBody,
  vaultShackle,
  singleDot,
}

class AnimatedNavIcon extends StatefulWidget {
  const AnimatedNavIcon({
    super.key,
    required this.kind,
    required this.icon,
    this.activeIcon,
    required this.color,
    this.size = 21,
    this.isActive = false,
    this.animationToken = 0,
  });

  final NavIconMotionKind kind;
  final IconData icon;
  final IconData? activeIcon;
  final Color color;
  final double size;
  final bool isActive;
  final int animationToken;

  @override
  State<AnimatedNavIcon> createState() => _AnimatedNavIconState();
}

class _AnimatedNavIconState extends State<AnimatedNavIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(covariant AnimatedNavIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.kind == NavIconMotionKind.search) return;
    final tapped = oldWidget.animationToken != widget.animationToken;
    final newlyActivated = !oldWidget.isActive && widget.isActive;
    if (tapped || newlyActivated) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Matrix4 _perspective([double depth = 0.0052]) =>
      Matrix4.identity()..setEntry(3, 2, depth);

  Widget _paintPart(
    _GlyphPart part, {
    double progress = 1.0,
    Color? colorOverride,
  }) {
    return SizedBox(
      width: widget.size + 12,
      height: widget.size + 12,
      child: CustomPaint(
        painter: _NavGlyphPainter(
          kind: widget.kind,
          color: colorOverride ?? widget.color,
          isActive: widget.isActive,
          part: part,
          progress: progress,
        ),
      ),
    );
  }

  Widget _pngGlyph(String asset, [double k = 1.0]) {
    final d = (widget.size * 0.66 + 4) * k;
    return SizedBox(
      width: widget.size + 12,
      height: widget.size + 12,
      child: Center(
        child: Image.asset(
          asset,
          width: d,
          height: d,
          color: widget.color,
          colorBlendMode: BlendMode.srcIn,
          filterQuality: FilterQuality.high,
        ),
      ),
    );
  }

  Widget _buildGlyph(double value) {
    if (widget.kind == NavIconMotionKind.search) return _buildGlyphRaw(value);
    final shake = math.sin(value * math.pi * 10) * (1 - value);
    final g = switch (widget.kind) {
      NavIconMotionKind.folder =>
        Transform.scale(scale: 0.75, child: _buildGlyphRaw(1.0)),
      _ => _buildGlyphRaw(1.0),
    };
    return Transform.rotate(angle: 0.16 * shake, child: g);
  }

  Widget _buildGlyphRaw(double value) {
    final eased = Curves.easeOutBack.transform(value);
    final wave = math.sin(math.pi * value);

    switch (widget.kind) {
      case NavIconMotionKind.search:
        return Icon(widget.icon, color: widget.color, size: widget.size);

      case NavIconMotionKind.trash:
        final shake = math.sin(value * math.pi * 10) * (1 - value);
        return Transform.rotate(
          angle: 0.16 * shake,
          child: _paintPart(_GlyphPart.full),
        );

      case NavIconMotionKind.folder:
        final smooth = Curves.easeInOutSine.transform(value);
        final liftWave = math.sin(math.pi * smooth);
        final rock = math.sin(math.pi * 2 * smooth);
        final scale = 1.0 + 0.11 * liftWave;
        return Transform(
          alignment: Alignment.center,
          transform: _perspective(0.0052)
            ..translateByDouble(0.0, -1.0 * liftWave, -5.0 * liftWave, 1.0)
            ..rotateX(0.22 * liftWave)
            ..rotateY(0.38 * rock)
            ..rotateZ(-0.06 * rock)
            ..scaleByDouble(scale, scale, 1.0, 1.0),
          child: _paintPart(_GlyphPart.full),
        );

      case NavIconMotionKind.planet:
        final spin = Curves.easeInOutCubic.transform(value);
        return Transform(
          alignment: Alignment.center,
          transform: _perspective(0.0042)..rotateY(math.pi * 2 * spin),
          child: _pngGlyph('asset/nav_globe.png', 1.0),
        );

      case NavIconMotionKind.sparkle:
        final turn = Curves.easeInOutSine.transform(value);
        final softWave = math.sin(math.pi * turn);
        final rock = math.sin(math.pi * 2 * turn);
        final pulse = 1.0 + 0.14 * softWave;
        return Transform(
          alignment: Alignment.center,
          transform: _perspective(0.0052)
            ..translateByDouble(0.0, -0.9 * softWave, -5.0 * softWave, 1.0)
            ..rotateX(0.28 * softWave)
            ..rotateY(0.38 * rock)
            ..scaleByDouble(pulse, pulse, 1.0, 1.0),
          child: _pngGlyph('asset/nav_highlight.png', 1.25),
        );

      case NavIconMotionKind.heart:
        final beat = 1 + 0.22 * math.sin(math.pi * 2 * value);
        return Transform(
          alignment: Alignment.center,
          transform: _perspective()
            ..rotateY(0.52 * math.sin(math.pi * 2 * value))
            ..rotateX(-0.24 * wave)
            ..scaleByDouble(beat, beat, 1.0, 1.0),
          child: _paintPart(_GlyphPart.full),
        );

      case NavIconMotionKind.vault:
        return SizedBox(
          width: widget.size + 12,
          height: widget.size + 12,
          child: Center(
            child: Icon(Icons.lock_rounded, color: widget.color, size: 19),
          ),
        );

      case NavIconMotionKind.settings:
        return Transform(
          alignment: Alignment.center,
          transform: _perspective()
            ..rotateX(0.32 * wave)
            ..rotateY(0.32 * wave)
            ..rotateZ(math.pi * 2 * eased),
          child: _paintPart(_GlyphPart.full),
        );

      case NavIconMotionKind.more:
        return Stack(
          alignment: Alignment.center,
          children: [
            for (var i = -1; i <= 1; i++)
              Transform(
                alignment: Alignment.center,
                transform: _perspective()
                  ..translateByDouble(
                    i * 6.0,
                    -3.2 *
                        math.sin(
                          math.pi *
                              ((value - (i + 1) * 0.12) / 0.76).clamp(0.0, 1.0),
                        ),
                    0.0,
                    1.0,
                  )
                  ..rotateY(
                    0.6 *
                        math.sin(
                          math.pi *
                              ((value - (i + 1) * 0.12) / 0.76).clamp(0.0, 1.0),
                        ),
                  ),
                child: _paintPart(_GlyphPart.singleDot),
              ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.kind == NavIconMotionKind.search) {
      return Icon(widget.icon, color: widget.color, size: widget.size);
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => _buildGlyph(_controller.value),
      ),
    );
  }
}

final Path _binPath = parseSvgPathData(
  'M3.80337 5.59931C3.59559 3.67733 5.10137 2 7.03455 2h9.93035c1.9332 0 3.4389 1.67733 3.2311 3.59932L18.6401 19.9918C18.5166 21.1342 17.5522 22 16.4031 22H7.59629c-1.14904 0 -2.11347 -0.8658 -2.23697 -2.0082zm1.49889 -0.60188H18.6972C18.576 4.15965 17.8545 3.5 16.9649 3.5H7.03455c-0.88961 0 -1.61113 0.65965 -1.73229 1.49743m6.49034 5.41197c0.099 -0.148 0.3166 -0.148 0.4156 0l0.6689 0.9998c0.2303 0.3443 0.6961 0.4367 1.0404 0.2063 0.3442 -0.2303 0.4366 -0.6961 0.2063 -1.0404l-0.6688 -0.99973c-0.6931 -1.03592 -2.2161 -1.03592 -2.9091 0l-0.66884 0.99973c-0.23032 0.3443 -0.13794 0.8101 0.20634 1.0404 0.3443 0.2304 0.8101 0.138 1.0404 -0.2063zM9.89355 13.628c0.21315 -0.3551 0.09794 -0.8158 -0.25725 -1.0289 -0.35518 -0.2132 -0.81588 -0.098 -1.02899 0.2572l-0.36413 0.6069c-0.79983 1.333 0.1604 3.029 1.71499 3.029h0.79223c0.4142 0 0.75 -0.3358 0.75 -0.75s-0.3358 -0.75 -0.75 -0.75h-0.79223c-0.38865 0 -0.62871 -0.424 -0.42875 -0.7573zm4.47375 -1.0292c-0.3553 0.2129 -0.4708 0.6735 -0.2579 1.0288l0.364 0.6076c0.1996 0.3333 -0.0404 0.757 -0.4289 0.757h-0.7941c-0.4142 0 -0.75 0.3358 -0.75 0.75s0.3358 0.75 0.75 0.75h0.7941c1.5539 0 2.5143 -1.6948 1.7157 -3.0278l-0.364 -0.6077c-0.2129 -0.3553 -0.6735 -0.4708 -1.0289 -0.2579',
)..fillType = PathFillType.evenOdd;

class _NavGlyphPainter extends CustomPainter {
  const _NavGlyphPainter({
    required this.kind,
    required this.color,
    required this.isActive,
    this.part = _GlyphPart.full,
    this.progress = 1.0,
  });

  final NavIconMotionKind kind;
  final Color color;
  final bool isActive;
  final _GlyphPart part;
  final double progress;

  Paint get _stroke => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.0
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  Paint get _fill => Paint()
    ..color = color
    ..style = PaintingStyle.fill;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final paint = _stroke;
    switch (kind) {
      case NavIconMotionKind.trash:
        final scale = size.shortestSide / 24.0 * 0.475;
        canvas.save();
        canvas.translate(
          centre.dx - 12.0 * scale,
          centre.dy - 12.0 * scale,
        );
        canvas.scale(scale);
        canvas.drawPath(_binPath, _fill);
        canvas.restore();

      case NavIconMotionKind.sparkle:
        // Three-sparkle rounded quatrefoil cluster scaled cleanly to the dock pill
        void drawQuatrefoil(Offset c, double r) {
          final lobeThickness = r * 0.96;
          final lobeRadius = Radius.circular(lobeThickness * 0.5);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: c, width: r * 2, height: lobeThickness),
              lobeRadius,
            ),
            _fill,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: c, width: lobeThickness, height: r * 2),
              lobeRadius,
            ),
            _fill,
          );
        }

        drawQuatrefoil(centre + const Offset(3.4, -0.3), 6.0);
        drawQuatrefoil(centre + const Offset(-3.9, 4.4), 4.4);
        drawQuatrefoil(centre + const Offset(-5.0, -4.8), 3.5);

      case NavIconMotionKind.planet:
        // Solid circular planet with clean rounded continent cutouts (no wireframe)
        const radius = 9.4;
        canvas.saveLayer(Offset.zero & size, Paint());
        canvas.drawCircle(centre, radius, _fill);
        canvas.clipPath(
          Path()..addOval(Rect.fromCircle(center: centre, radius: radius)),
        );
        final cutPaint = Paint()
          ..blendMode = BlendMode.clear
          ..style = PaintingStyle.fill;

        // Smooth horizontal wrap as the globe spins softly
        final spinOffset = (progress * radius * 2.4) % (radius * 2.4);
        void drawContinentsAt(double dx) {
          // Upper-left rounded continent mass
          final c1 = Path()
            ..addRRect(
              RRect.fromRectAndRadius(
                Rect.fromCenter(
                  center: centre + Offset(dx - 3.6, -3.2),
                  width: 6.4,
                  height: 4.4,
                ),
                const Radius.circular(2.2),
              ),
            )
            ..addRRect(
              RRect.fromRectAndRadius(
                Rect.fromCenter(
                  center: centre + Offset(dx - 1.6, 0.2),
                  width: 4.6,
                  height: 4.8,
                ),
                const Radius.circular(2.3),
              ),
            );
          canvas.drawPath(c1, cutPaint);

          // Lower-right rounded continent mass
          final c2 = Path()
            ..addRRect(
              RRect.fromRectAndRadius(
                Rect.fromCenter(
                  center: centre + Offset(dx + 4.4, 2.8),
                  width: 6.2,
                  height: 4.4,
                ),
                const Radius.circular(2.2),
              ),
            )
            ..addRRect(
              RRect.fromRectAndRadius(
                Rect.fromCenter(
                  center: centre + Offset(dx + 5.2, -2.6),
                  width: 3.8,
                  height: 3.4,
                ),
                const Radius.circular(1.7),
              ),
            );
          canvas.drawPath(c2, cutPaint);
        }

        drawContinentsAt(spinOffset);
        drawContinentsAt(spinOffset - radius * 2.4);
        canvas.restore();

      case NavIconMotionKind.folder:
        // macOS / Apple-style folder
        if (part == _GlyphPart.folderBack || part == _GlyphPart.full) {
          final back = Path()
            ..moveTo(centre.dx - 9.2, centre.dy - 1.5)
            ..lineTo(centre.dx - 9.2, centre.dy - 6.0)
            ..quadraticBezierTo(
              centre.dx - 9.2,
              centre.dy - 8.2,
              centre.dx - 6.8,
              centre.dy - 8.2,
            )
            ..lineTo(centre.dx - 2.6, centre.dy - 8.2)
            ..quadraticBezierTo(
              centre.dx - 1.0,
              centre.dy - 8.2,
              centre.dx - 0.1,
              centre.dy - 6.6,
            )
            ..lineTo(centre.dx + 0.8, centre.dy - 5.2)
            ..lineTo(centre.dx + 6.8, centre.dy - 5.2)
            ..quadraticBezierTo(
              centre.dx + 9.2,
              centre.dy - 5.2,
              centre.dx + 9.2,
              centre.dy - 2.8,
            )
            ..lineTo(centre.dx + 9.2, centre.dy - 1.5)
            ..close();
          if (isActive) {
            canvas.drawPath(
              back,
              Paint()..color = color.withValues(alpha: 0.72),
            );
          } else {
            canvas.drawPath(back, paint);
          }
        }
        if (part == _GlyphPart.folderFront || part == _GlyphPart.full) {
          final frontRect = RRect.fromRectAndRadius(
            Rect.fromLTRB(
              centre.dx - 9.2,
              centre.dy - 3.6,
              centre.dx + 9.2,
              centre.dy + 8.0,
            ),
            const Radius.circular(3.0),
          );
          if (isActive) {
            canvas.drawRRect(frontRect, _fill);
          } else {
            canvas.drawRRect(frontRect, paint);
          }
        }

      case NavIconMotionKind.heart:
        final heart = Path()
          ..moveTo(centre.dx, centre.dy + 7.8)
          ..cubicTo(
            centre.dx - 14.5,
            centre.dy - 1,
            centre.dx - 6.8,
            centre.dy - 9.8,
            centre.dx,
            centre.dy - 3.8,
          )
          ..cubicTo(
            centre.dx + 6.8,
            centre.dy - 9.8,
            centre.dx + 14.5,
            centre.dy - 1,
            centre.dx,
            centre.dy + 7.8,
          );
        if (isActive) {
          canvas.drawPath(heart, _fill);
        } else {
          canvas.drawPath(heart, paint);
        }

      case NavIconMotionKind.vault:
        if (part == _GlyphPart.vaultBody || part == _GlyphPart.full) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: centre + const Offset(0, 2),
                width: 15,
                height: 13,
              ),
              const Radius.circular(2),
            ),
            paint,
          );
          canvas.drawCircle(centre + const Offset(0, 2), 1.5, paint);
        }
        if (part == _GlyphPart.vaultShackle || part == _GlyphPart.full) {
          canvas.drawArc(
            Rect.fromCenter(
              center: centre + const Offset(0, -3),
              width: 9,
              height: 10,
            ),
            math.pi,
            math.pi,
            false,
            paint,
          );
        }

      case NavIconMotionKind.search:
        break;

      case NavIconMotionKind.settings:
        // Solid cogwheel gear icon
        const teeth = 8;
        const outerR = 9.6;
        const innerR = 6.9;
        final gear = Path()..fillType = PathFillType.evenOdd;
        for (var i = 0; i < teeth; i++) {
          final baseAngle = i * (2 * math.pi / teeth);
          final a0 = baseAngle - 0.24;
          final a1 = baseAngle - 0.14;
          final a2 = baseAngle + 0.14;
          final a3 = baseAngle + 0.24;
          final p0 =
              centre + Offset(math.cos(a0) * innerR, math.sin(a0) * innerR);
          final p1 =
              centre + Offset(math.cos(a1) * outerR, math.sin(a1) * outerR);
          final p2 =
              centre + Offset(math.cos(a2) * outerR, math.sin(a2) * outerR);
          final p3 =
              centre + Offset(math.cos(a3) * innerR, math.sin(a3) * innerR);
          if (i == 0) {
            gear.moveTo(p0.dx, p0.dy);
          } else {
            gear.lineTo(p0.dx, p0.dy);
          }
          gear.lineTo(p1.dx, p1.dy);
          gear.lineTo(p2.dx, p2.dy);
          gear.lineTo(p3.dx, p3.dy);
        }
        gear.close();
        gear.addOval(Rect.fromCircle(center: centre, radius: 3.1));
        canvas.drawPath(gear, _fill);

      case NavIconMotionKind.more:
        if (part == _GlyphPart.singleDot) {
          canvas.drawCircle(centre, 1.7, _fill);
        } else {
          for (var index = -1; index <= 1; index++) {
            canvas.drawCircle(centre + Offset(index * 6, 0), 1.7, _fill);
          }
        }
    }
  }

  @override
  bool shouldRepaint(covariant _NavGlyphPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.color != color ||
      oldDelegate.isActive != isActive ||
      oldDelegate.part != part ||
      oldDelegate.progress != progress;
}
