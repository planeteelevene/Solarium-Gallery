import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/solarium_strings.dart';
import '../theme/solarium_theme.dart';

/// Shows a Pixel / Material 3 Expressive-style Vault PIN unlock dialog with
/// animated shape-morphing digit indicators and an optional fingerprint shortcut.
Future<bool> showMorphingVaultPinDialog({
  required BuildContext context,
  required SolariumPalette palette,
  required String expectedPin,
  bool allowBiometricFallback = false,
  Future<bool> Function()? onBiometricTap,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (dialogCtx) => _VaultPinUnlockDialog(
      palette: palette,
      expectedPin: expectedPin,
      allowBiometricFallback: allowBiometricFallback,
      onBiometricTap: onBiometricTap,
    ),
  );
  return result == true;
}

class _VaultPinUnlockDialog extends StatefulWidget {
  const _VaultPinUnlockDialog({
    required this.palette,
    required this.expectedPin,
    required this.allowBiometricFallback,
    this.onBiometricTap,
  });

  final SolariumPalette palette;
  final String expectedPin;
  final bool allowBiometricFallback;
  final Future<bool> Function()? onBiometricTap;

  @override
  State<_VaultPinUnlockDialog> createState() => _VaultPinUnlockDialogState();
}

class _VaultPinUnlockDialogState extends State<_VaultPinUnlockDialog>
    with SingleTickerProviderStateMixin {
  String _entered = '';
  bool _hasError = false;
  late final AnimationController _shakeController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );

  int get _pinLen => math.max(4, widget.expectedPin.length);

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  void _onDigit(String digit) {
    if (_entered.length >= _pinLen) return;
    HapticFeedback.lightImpact();
    setState(() {
      _hasError = false;
      _entered += digit;
    });
    if (_entered.length == widget.expectedPin.length) {
      if (_entered == widget.expectedPin) {
        HapticFeedback.mediumImpact();
        Navigator.pop(context, true);
      } else {
        HapticFeedback.heavyImpact();
        setState(() => _hasError = true);
        _shakeController.forward(from: 0).then((_) {
          if (mounted) {
            setState(() {
              _entered = '';
              _hasError = false;
            });
          }
        });
      }
    }
  }

  void _onBackspace() {
    if (_entered.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _hasError = false;
      _entered = _entered.substring(0, _entered.length - 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    return Dialog(
      backgroundColor: palette.menuSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lock_rounded,
              color: palette.accentSoftText,
              size: 26,
            ),
            const SizedBox(height: 10),
            Text(
              SolariumStrings.tx('Unlock Vault'),
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _hasError
                  ? SolariumStrings.tx('Incorrect Vault PIN')
                  : SolariumStrings.tx('Enter Vault PIN'),
              style: TextStyle(
                color: _hasError
                    ? const Color(0xFFFF8A80)
                    : palette.textSecondary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 20),

            // Google / Pixel-style morphing shape PIN indicators
            AnimatedBuilder(
              animation: _shakeController,
              builder: (context, child) {
                final dx =
                    math.sin(_shakeController.value * math.pi * 4) *
                    (1.0 - _shakeController.value) *
                    10;
                return Transform.translate(offset: Offset(dx, 0), child: child);
              },
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _pinLen; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: _MorphingPinShape(
                        index: i,
                        filled: i < _entered.length,
                        isError: _hasError,
                        palette: palette,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 22),

            // Compact numeric keypad
            for (final row in const [
              ['1', '2', '3'],
              ['4', '5', '6'],
              ['7', '8', '9'],
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final d in row)
                      _PinKeyButton(
                        label: d,
                        palette: palette,
                        onTap: () => _onDigit(d),
                      ),
                  ],
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                if (widget.allowBiometricFallback &&
                    widget.onBiometricTap != null)
                  _PinIconButton(
                    icon: Icons.fingerprint_rounded,
                    color: palette.accentSoftText,
                    palette: palette,
                    onTap: () async {
                      final ok = await widget.onBiometricTap!();
                      if (ok && context.mounted) {
                        Navigator.pop(context, true);
                      }
                    },
                  )
                else
                  const SizedBox(width: 60, height: 60),
                _PinKeyButton(
                  label: '0',
                  palette: palette,
                  onTap: () => _onDigit('0'),
                ),
                _PinIconButton(
                  icon: Icons.backspace_outlined,
                  color: palette.textPrimary,
                  palette: palette,
                  onTap: _onBackspace,
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(
                SolariumStrings.tx('Cancel'),
                style: TextStyle(color: palette.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MorphingPinShape extends StatelessWidget {
  const _MorphingPinShape({
    required this.index,
    required this.filled,
    required this.isError,
    required this.palette,
  });

  final int index;
  final bool filled;
  final bool isError;
  final SolariumPalette palette;

  @override
  Widget build(BuildContext context) {
    final activeColor = isError
        ? const Color(0xFFFF8A80)
        : palette.accentSoftText;
    final restingColor = palette.textSecondary.withValues(alpha: 0.35);

    // Distinct shape per digit position (circle -> squircle -> pill -> diamond -> rotated squircle)
    final double targetSize = filled ? 22 : 10;
    final double radius = switch (index % 5) {
      0 => filled ? 6 : 99,
      1 => 99,
      2 => filled ? 4 : 99,
      3 => filled ? 8 : 99,
      _ => filled ? 5 : 99,
    };
    final double width = (index % 5 == 1 && filled) ? 26 : targetSize;
    final double angle = (index % 5 == 2 && filled) ? math.pi / 4 : 0.0;

    return SizedBox(
      width: 28,
      height: 28,
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: filled ? 1.0 : 0.0),
          duration: const Duration(milliseconds: 220),
          curve: filled ? Curves.easeOutBack : Curves.easeOutCubic,
          builder: (context, t, _) {
            final clamped = t.clamp(0.0, 1.35);
            final w = 10 + (width - 10) * clamped;
            final h = 10 + (targetSize - 10) * clamped;
            final r = 99 + (radius - 99) * clamped.clamp(0.0, 1.0);
            final rot = angle * clamped.clamp(0.0, 1.0);
            return Transform.rotate(
              angle: rot,
              child: Container(
                width: math.max(6, w),
                height: math.max(6, h),
                decoration: BoxDecoration(
                  color: Color.lerp(
                    restingColor,
                    activeColor,
                    clamped.clamp(0.0, 1.0),
                  ),
                  borderRadius: BorderRadius.circular(math.max(2, r)),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PinKeyButton extends StatelessWidget {
  const _PinKeyButton({
    required this.label,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final SolariumPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: palette.elevated,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 60,
          height: 60,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PinIconButton extends StatelessWidget {
  const _PinIconButton({
    required this.icon,
    required this.color,
    required this.palette,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final SolariumPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 60,
          height: 60,
          child: Icon(icon, color: color, size: 24),
        ),
      ),
    );
  }
}
