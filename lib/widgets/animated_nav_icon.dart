import 'dart:math' as math;

import 'package:flutter/material.dart';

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
      duration: const Duration(milliseconds: 380),
    )..forward();
  }

  @override
  void didUpdateWidget(covariant AnimatedNavIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animationToken != widget.animationToken ||
        oldWidget.isActive != widget.isActive ||
        oldWidget.icon != widget.icon) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Matrix4 _perspective() => Matrix4.identity()..setEntry(3, 2, 0.002);

  Widget _depthIcon() {
    return SizedBox(
      width: widget.size + 10,
      height: widget.size + 10,
      child: CustomPaint(
        painter: _NavGlyphPainter(kind: widget.kind, color: widget.color),
      ),
    );
  }

  Widget _buildGlyph(double value) {
    final eased = Curves.easeOutBack.transform(value);
    final icon = _depthIcon();
    switch (widget.kind) {
      case NavIconMotionKind.trash:
        // Keep the bin upright at rest. The tap animation must not rotate or
        // translate the complete glyph, which made the bin lean permanently.
        return icon;
      case NavIconMotionKind.sparkle:
        return Transform.rotate(
          angle: math.pi * 2 * Curves.easeInOutCubic.transform(value),
          child: Transform.scale(
            scale: 1 + 0.18 * math.sin(math.pi * value),
            child: icon,
          ),
        );
      case NavIconMotionKind.planet:
        return Transform.scale(
          scale: 1 + 0.12 * math.sin(math.pi * value),
          child: Transform.rotate(
            angle: 0.43 * Curves.easeOutCubic.transform(value),
            child: icon,
          ),
        );
      case NavIconMotionKind.folder:
        return Transform(
          alignment: Alignment.bottomCenter,
          transform: _perspective()
            ..rotateX(-0.28 * math.sin(math.pi * eased))
            ..translate(0.0, -2.5 * math.sin(math.pi * eased)),
          child: icon,
        );
      case NavIconMotionKind.heart:
        final pulse = 1 + 0.22 * math.sin(math.pi * 2 * value);
        return Transform(
          alignment: Alignment.center,
          transform: _perspective()
            ..rotateY(0.24 * math.sin(math.pi * 2 * value))
            ..scale(pulse, pulse),
          child: icon,
        );
      case NavIconMotionKind.vault:
        return Transform.translate(
          offset: Offset(0, -3.5 * math.sin(math.pi * value)),
          child: Transform.rotate(
            angle: 0.08 * math.sin(math.pi * value),
            child: icon,
          ),
        );
      case NavIconMotionKind.search:
        return Transform(
          alignment: Alignment.center,
          transform: _perspective()
            ..rotateZ((-0.31 + 0.52 * value) * math.sin(math.pi * value))
            ..scale(1 + 0.15 * math.sin(math.pi * value)),
          child: icon,
        );
      case NavIconMotionKind.settings:
        return Transform(
          alignment: Alignment.center,
          transform: _perspective()..rotateZ(2.62 * eased),
          child: icon,
        );
      case NavIconMotionKind.more:
        return Transform(
          alignment: Alignment.center,
          transform: _perspective()..rotateY(0.18 * math.sin(math.pi * value)),
          child: icon,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => _buildGlyph(_controller.value),
      ),
    );
  }
}

class _NavGlyphPainter extends CustomPainter {
  const _NavGlyphPainter({required this.kind, required this.color});

  final NavIconMotionKind kind;
  final Color color;

  Paint get _stroke => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.2
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final paint = _stroke;
    switch (kind) {
      case NavIconMotionKind.trash:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: centre + const Offset(0, 3),
              width: 14,
              height: 15,
            ),
            const Radius.circular(2),
          ),
          paint,
        );
        canvas.drawLine(
          centre + const Offset(-9, -5),
          centre + const Offset(9, -5),
          paint,
        );
        canvas.drawLine(
          centre + const Offset(-4, -8),
          centre + const Offset(4, -8),
          paint,
        );
        canvas.drawLine(
          centre + const Offset(-3, 0),
          centre + const Offset(-3, 8),
          paint,
        );
        canvas.drawLine(
          centre + const Offset(3, 0),
          centre + const Offset(3, 8),
          paint,
        );
      case NavIconMotionKind.sparkle:
        _sparkle(canvas, centre, 7, paint);
        _sparkle(canvas, centre + const Offset(7, -7), 3, paint);
      case NavIconMotionKind.planet:
        canvas.drawCircle(centre, 7, paint);
        canvas.drawOval(
          Rect.fromCenter(center: centre, width: 22, height: 8),
          paint,
        );
        final needle = Path()
          ..moveTo(centre.dx, centre.dy - 9)
          ..lineTo(centre.dx + 3, centre.dy + 5)
          ..lineTo(centre.dx - 3, centre.dy + 5)
          ..close();
        canvas.drawPath(needle, paint);
      case NavIconMotionKind.folder:
        final folder = Path()
          ..moveTo(centre.dx - 9, centre.dy - 5)
          ..lineTo(centre.dx - 2, centre.dy - 5)
          ..lineTo(centre.dx + 1, centre.dy - 2)
          ..lineTo(centre.dx + 9, centre.dy - 2)
          ..lineTo(centre.dx + 8, centre.dy + 8)
          ..lineTo(centre.dx - 9, centre.dy + 8)
          ..close();
        canvas.drawPath(folder, paint);
      case NavIconMotionKind.heart:
        final heart = Path()
          ..moveTo(centre.dx, centre.dy + 8)
          ..cubicTo(
            centre.dx - 15,
            centre.dy - 1,
            centre.dx - 7,
            centre.dy - 10,
            centre.dx,
            centre.dy - 4,
          )
          ..cubicTo(
            centre.dx + 7,
            centre.dy - 10,
            centre.dx + 15,
            centre.dy - 1,
            centre.dx,
            centre.dy + 8,
          );
        canvas.drawPath(heart, paint);
      case NavIconMotionKind.vault:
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
        canvas.drawCircle(centre + const Offset(0, 2), 1.5, paint);
      case NavIconMotionKind.search:
        canvas.drawCircle(centre + const Offset(-2, -2), 6, paint);
        canvas.drawLine(
          centre + const Offset(3, 3),
          centre + const Offset(9, 9),
          paint,
        );
      case NavIconMotionKind.settings:
        canvas.drawCircle(centre, 5, paint);
        for (var index = 0; index < 8; index++) {
          final angle = index * math.pi / 4;
          canvas.drawLine(
            centre + Offset(math.cos(angle) * 7, math.sin(angle) * 7),
            centre + Offset(math.cos(angle) * 10, math.sin(angle) * 10),
            paint,
          );
        }
      case NavIconMotionKind.more:
        for (var index = -1; index <= 1; index++) {
          canvas.drawCircle(
            centre + Offset(index * 6, 0),
            1.7,
            paint..style = PaintingStyle.fill,
          );
        }
    }
  }

  void _sparkle(Canvas canvas, Offset centre, double radius, Paint paint) {
    canvas.drawLine(
      centre - Offset(0, radius),
      centre + Offset(0, radius),
      paint,
    );
    canvas.drawLine(
      centre - Offset(radius, 0),
      centre + Offset(radius, 0),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _NavGlyphPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.color != color;
}
