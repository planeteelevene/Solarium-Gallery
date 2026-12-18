import 'sample_artwork.dart';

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

class ExpressiveRefreshIndicatorState
    extends State<ExpressiveRefreshIndicator> {
  double _pull = 0;
  double _accumulatedOverscroll = 0;
  bool _loading = false;

  Future<void> refresh() => _refresh();

  Future<void> _refresh() async {
    if (_loading) return;
    if (mounted) setState(() => _loading = true);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _pull = 0;
          _accumulatedOverscroll = 0;
        });
      }
    }
  }

  bool _onNotification(ScrollNotification notification) {
    if (_loading) return false;
    if (notification is ScrollUpdateNotification &&
        notification.metrics.pixels < 0) {
      final next = (-notification.metrics.pixels / 72).clamp(0.0, 1.0);
      if ((next - _pull).abs() > 0.01) {
        setState(() => _pull = next);
      }
    } else if (notification is OverscrollNotification &&
        notification.overscroll < 0 &&
        notification.metrics.pixels <= 0) {
      _accumulatedOverscroll += -notification.overscroll;
      final next = (_accumulatedOverscroll / 72).clamp(0.0, 1.0);
      if ((next - _pull).abs() > 0.01) {
        setState(() => _pull = next);
      }
    } else if (notification is ScrollEndNotification) {
      if (_pull >= 0.72) {
        _refresh();
      } else if (_pull > 0) {
        setState(() {
          _pull = 0;
          _accumulatedOverscroll = 0;
        });
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final progress = _loading ? 1.0 : _pull;
    final loaderColor = widget.color ?? Theme.of(context).colorScheme.primary;
    return NotificationListener<ScrollNotification>(
      onNotification: _onNotification,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          RefreshIndicator(
            onRefresh: _refresh,
            displacement: 10,
            color: Colors.transparent,
            backgroundColor: Colors.transparent,
            elevation: 0,
            child: widget.child,
          ),
          if (progress > 0.01)
            Positioned(
              top: -38 + progress * 6,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: Opacity(
                    opacity: progress.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: 0.72 + 0.28 * progress.clamp(0.0, 1.0),
                      child: SolariumExpressiveLoader(
                        color: loaderColor,
                        size: 38,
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
