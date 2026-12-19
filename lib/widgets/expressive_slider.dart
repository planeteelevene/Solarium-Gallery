import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/solarium_theme.dart';

class ExpressiveColumnsSlider extends StatelessWidget {
  const ExpressiveColumnsSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.palette,
    required this.onChanged,
  });

  final int value;
  final int min;
  final int max;
  final SolariumPalette palette;
  final ValueChanged<int> onChanged;

  void _updateFromLocalX(double localX, double width) {
    if (width <= 0) return;
    final ratio = (localX / width).clamp(0.0, 1.0);
    final next = (min + (ratio * (max - min)).round()).clamp(min, max);
    if (next != value) {
      onChanged(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _updateFromLocalX(d.localPosition.dx, width),
          onHorizontalDragUpdate: (d) =>
              _updateFromLocalX(d.localPosition.dx, width),
          child: SizedBox(
            height: 36,
            width: double.infinity,
            child: CustomPaint(
              painter: _ExpressiveSliderPainter(
                value: value,
                min: min,
                max: max,
                activeTrackColor: palette.sliderActive,
                inactiveTrackColor: palette.sliderInactive,
                activeDotColor: palette.background,
                inactiveDotColor: palette.sliderActive.withValues(alpha: 0.7),
                thumbColor: palette.sliderActive,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ExpressiveSliderPainter extends CustomPainter {
  const _ExpressiveSliderPainter({
    required this.value,
    required this.min,
    required this.max,
    required this.activeTrackColor,
    required this.inactiveTrackColor,
    required this.activeDotColor,
    required this.inactiveDotColor,
    required this.thumbColor,
  });

  final int value;
  final int min;
  final int max;
  final Color activeTrackColor;
  final Color inactiveTrackColor;
  final Color activeDotColor;
  final Color inactiveDotColor;
  final Color thumbColor;

  @override
  void paint(Canvas canvas, Size size) {
    final totalSteps = max - min;
    final ratio = totalSteps == 0 ? 0.0 : (value - min) / totalSteps;

    const trackHeight = 14.0;
    const thumbWidth = 4.5;
    const thumbHeight = 30.0;
    const thumbGap = 6.0;

    final cy = size.height / 2;
    final usableWidth = size.width - thumbWidth;
    final thumbCenterX = (thumbWidth / 2) + ratio * usableWidth;

    final leftEnd = (thumbCenterX - thumbWidth / 2 - thumbGap).clamp(
      0.0,
      size.width,
    );
    final rightStart = (thumbCenterX + thumbWidth / 2 + thumbGap).clamp(
      0.0,
      size.width,
    );

    if (leftEnd > 4) {
      final activeRect = RRect.fromRectAndCorners(
        Rect.fromLTRB(0, cy - trackHeight / 2, leftEnd, cy + trackHeight / 2),
        topLeft: const Radius.circular(7),
        bottomLeft: const Radius.circular(7),
        topRight: const Radius.circular(2.5),
        bottomRight: const Radius.circular(2.5),
      );
      canvas.drawRRect(activeRect, Paint()..color = activeTrackColor);
    }

    if (size.width - rightStart > 4) {
      final inactiveRect = RRect.fromRectAndCorners(
        Rect.fromLTRB(
          rightStart,
          cy - trackHeight / 2,
          size.width,
          cy + trackHeight / 2,
        ),
        topLeft: const Radius.circular(2.5),
        bottomLeft: const Radius.circular(2.5),
        topRight: const Radius.circular(7),
        bottomRight: const Radius.circular(7),
      );
      canvas.drawRRect(inactiveRect, Paint()..color = inactiveTrackColor);
    }

    // Draw stop indicator dots (only endpoints when many steps to keep track clean)
    const dotRadius = 1.6;
    final stepIncrement = totalSteps > 12 ? totalSteps : 1;
    for (var step = 0; step <= totalSteps; step += stepIncrement) {
      final stepRatio = totalSteps == 0 ? 0.0 : step / totalSteps;
      final dotX = 8.0 + stepRatio * (size.width - 16.0);
      if ((dotX - thumbCenterX).abs() < thumbGap + 4) continue;
      final isActiveSide = dotX < thumbCenterX;
      canvas.drawCircle(
        Offset(dotX, cy),
        dotRadius,
        Paint()..color = isActiveSide ? activeDotColor : inactiveDotColor,
      );
    }

    // Draw vertical pill thumb
    final thumbRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(thumbCenterX, cy),
        width: thumbWidth,
        height: thumbHeight,
      ),
      const Radius.circular(3),
    );
    canvas.drawRRect(thumbRect, Paint()..color = thumbColor);
  }

  @override
  bool shouldRepaint(covariant _ExpressiveSliderPainter oldDelegate) {
    return oldDelegate.value != value ||
        oldDelegate.activeTrackColor != activeTrackColor ||
        oldDelegate.inactiveTrackColor != inactiveTrackColor;
  }
}

class SolariumSegmentedOption<T> {
  const SolariumSegmentedOption({required this.value, required this.label});

  final T value;
  final String label;
}

class SolariumSegmentedControl<T> extends StatelessWidget {
  const SolariumSegmentedControl({
    super.key,
    required this.options,
    required this.selected,
    required this.palette,
    required this.onSelected,
  });

  final List<SolariumSegmentedOption<T>> options;
  final T selected;
  final SolariumPalette palette;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: palette.border, width: 1.1),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(21),
        child: Row(
          children: List.generate(options.length, (index) {
            final opt = options[index];
            final isSelected = opt.value == selected;
            final showDivider = index < options.length - 1;
            return Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onSelected(opt.value);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        alignment: Alignment.center,
                        color: isSelected
                            ? palette.accentPill
                            : Colors.transparent,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isSelected) ...[
                              Icon(
                                Icons.check_rounded,
                                size: 15,
                                color: palette.accentPillText,
                              ),
                              const SizedBox(width: 5),
                            ],
                            Text(
                              opt.label,
                              style: TextStyle(
                                color: isSelected
                                    ? palette.accentPillText
                                    : palette.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (showDivider)
                    Container(
                      width: 1,
                      height: double.infinity,
                      color: palette.border,
                    ),
                ],
              ),
            );
          }),
        ),
      ),
    );
  }
}
