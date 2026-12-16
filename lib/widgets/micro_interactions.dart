import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A small, compositor-friendly press response shared by cards, thumbnails,
/// pills and icon buttons. AnimatedScale keeps the interaction independent of
/// image decoding and avoids rebuilding the surrounding list.
class MicroPress extends StatefulWidget {
  const MicroPress({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.965,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;

  @override
  State<MicroPress> createState() => _MicroPressState();
}

class _MicroPressState extends State<MicroPress> {
  bool _pressed = false;
  Offset _pointer = Offset.zero;

  void _setPressed(bool value) {
    if (mounted && _pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) {
        _pointer = event.localPosition;
        _setPressed(true);
      },
      onPointerMove: (event) {
        if (mounted) setState(() => _pointer = event.localPosition);
      },
      onPointerUp: (_) {
        HapticFeedback.lightImpact();
        _setPressed(false);
      },
      onPointerCancel: (_) => _setPressed(false),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final dx = constraints.maxWidth <= 0
              ? 0.0
              : ((_pointer.dx / constraints.maxWidth) - 0.5).clamp(-0.5, 0.5);
          final dy = constraints.maxHeight <= 0
              ? 0.0
              : ((_pointer.dy / constraints.maxHeight) - 0.5).clamp(-0.5, 0.5);
          return AnimatedScale(
            scale: _pressed ? widget.pressedScale : 1,
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOutBack,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOutCubic,
              transformAlignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateX(_pressed ? -dy * 0.12 : 0)
                ..rotateY(_pressed ? dx * 0.12 : 0),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onTap,
                child: widget.child,
              ),
            ),
          );
        },
      ),
    );
  }
}

class ViewportEntrance extends StatefulWidget {
  const ViewportEntrance({super.key, required this.child, this.delay = 0});

  final Widget child;
  final int delay;

  @override
  State<ViewportEntrance> createState() => _ViewportEntranceState();
}

class _ViewportEntranceState extends State<ViewportEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    Future<void>.delayed(Duration(milliseconds: widget.delay), () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: CurvedAnimation(parent: _controller, curve: Curves.easeOut),
      child: ScaleTransition(
        scale: Tween(begin: 0.96, end: 1.0).animate(
          CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
        ),
        child: widget.child,
      ),
    );
  }
}

/// Lightweight expressive pull indicator. The five silhouettes share the
/// same point count, allowing a cheap path interpolation during the drag.
class ExpressiveRefreshIndicator extends StatefulWidget {
  const ExpressiveRefreshIndicator({
    super.key,
    required this.child,
    required this.onRefresh,
    this.color,
  });

  final Widget child;
  final Future<void> Function() onRefresh;
  final Color? color;

  @override
  ExpressiveRefreshIndicatorState createState() =>
      ExpressiveRefreshIndicatorState();
}

class ExpressiveRefreshIndicatorState extends State<ExpressiveRefreshIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loadingController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  );
  double _pull = 0;
  bool _loading = false;

  Future<void> refresh() => _refresh();

  @override
  void dispose() {
    _loadingController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (mounted) setState(() => _loading = true);
    _loadingController.repeat();
    try {
      await widget.onRefresh();
    } finally {
      _loadingController.stop();
      if (mounted) {
        setState(() {
          _loading = false;
          _pull = 0;
        });
      }
    }
  }

  bool _onNotification(ScrollNotification notification) {
    if (!_loading && notification.metrics.pixels <= 0) {
      if (notification is OverscrollNotification &&
          notification.overscroll < 0) {
        final next = (-notification.overscroll / 120).clamp(0.0, 1.0);
        if ((next - _pull).abs() > 0.01) setState(() => _pull = next);
      } else if (notification is ScrollEndNotification) {
        setState(() => _pull = 0);
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final progress = _loading ? 1.0 : _pull;
    return NotificationListener<ScrollNotification>(
      onNotification: _onNotification,
      child: Stack(
        children: [
          RefreshIndicator(
            onRefresh: _refresh,
            color: Colors.transparent,
            backgroundColor: Colors.transparent,
            elevation: 0,
            child: widget.child,
          ),
          Positioned(
            top: 10 + progress * 34,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: AnimatedBuilder(
                  animation: _loadingController,
                  builder: (context, _) => Opacity(
                    opacity: progress.clamp(0.0, 1.0),
                    child: CustomPaint(
                      size: const Size.square(34),
                      painter: _MorphPainter(
                        progress: _loading
                            ? _loadingController.value
                            : progress,
                        color:
                            widget.color ??
                            Theme.of(context).colorScheme.primary,
                        spinning: _loading,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MorphPainter extends CustomPainter {
  const _MorphPainter({
    required this.progress,
    required this.color,
    required this.spinning,
  });

  final double progress;
  final Color color;
  final bool spinning;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * 0.39;
    final phase = spinning ? progress * math.pi * 2 : 0;
    final shape = (progress * 6).floor().clamp(0, 5);
    final local = (progress * 6) - shape;
    final points = <Offset>[];
    for (var i = 0; i < 12; i++) {
      final angle = -math.pi / 2 + i * math.pi * 2 / 12 + phase;
      final circle = radius;
      final clover = radius * (0.94 + 0.18 * (math.sin(angle * 2) + 1) / 2);
      final diamond = radius * (0.72 + 0.38 * math.cos(angle).abs());
      final starburst = radius * (i.isEven ? 1.20 : 0.48);
      final pill = radius * (i % 3 == 0 ? 1.16 : 0.68);
      final hexagon = radius * (i % 2 == 0 ? 1.05 : 0.90);
      final values = [
        circle,
        clover,
        diamond,
        starburst,
        pill,
        hexagon,
        circle,
      ];
      final from = values[shape];
      final to = values[shape + 1];
      final r = from + (to - from) * local;
      points.add(center + Offset(math.cos(angle), math.sin(angle)) * r);
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    path.close();
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _MorphPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
