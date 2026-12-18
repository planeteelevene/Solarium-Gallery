import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// iOS-style "jiggle" used while rearranging buttons.
class Wiggle extends StatefulWidget {
  const Wiggle({
    super.key,
    required this.child,
    this.enabled = true,
    this.seed = 0,
  });

  final Widget child;
  final bool enabled;
  final int seed;

  @override
  State<Wiggle> createState() => _WiggleState();
}

class _WiggleState extends State<Wiggle> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 130 + (widget.seed % 3) * 17),
  );

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(Wiggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.enabled && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) => Transform.rotate(
        angle: (_controller.value - 0.5) * 2 * 0.045 * math.pi / 2,
        child: child,
      ),
    );
  }
}
