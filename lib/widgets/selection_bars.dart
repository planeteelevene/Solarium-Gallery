import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'dart:async';

import '../l10n/solarium_strings.dart';
import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';

const Color _deleteCoral = Color(0xFFFF8A80);

OverlayEntry? _solariumToastEntry;
Timer? _solariumToastTimer;

/// Compact, non-stacking Material 3 pill feedback centered above the active
/// navigation/selection affordances.
void showSolariumToast(
  BuildContext context,
  String message, {
  double bottom = 112,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _solariumToastTimer?.cancel();
  _solariumToastEntry?.remove();
  final entry = OverlayEntry(
    builder: (overlayContext) => Positioned(
      left: 0,
      right: 0,
      bottom: bottom + MediaQuery.paddingOf(overlayContext).bottom + 12,
      child: IgnorePointer(
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) => Opacity(
              opacity: value,
              child: Transform.translate(
                offset: Offset(0, 8 * (1 - value)),
                child: child,
              ),
            ),
            child: Material(
              color: Colors.transparent,
              elevation: 0,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 320),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(overlayContext).colorScheme.inverseSurface,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Theme.of(overlayContext)
                        .colorScheme
                        .onInverseSurface,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  _solariumToastEntry = entry;
  overlay.insert(entry);
  _solariumToastTimer = Timer(const Duration(milliseconds: 2100), () {
    entry.remove();
    if (identical(_solariumToastEntry, entry)) _solariumToastEntry = null;
  });
}

/// PixelPlayer-inspired Material You Expressive springy scale-on-press wrapper.
class ExpressiveTapScale extends StatefulWidget {
  const ExpressiveTapScale({
    super.key,
    required this.child,
    this.pressedScale = 0.95,
    this.enabled = true,
  });

  final Widget child;
  final double pressedScale;
  final bool enabled;

  @override
  State<ExpressiveTapScale> createState() => _ExpressiveTapScaleState();
}

class _ExpressiveTapScaleState extends State<ExpressiveTapScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Listener(
      onPointerDown: (_) {
        if (!_pressed) setState(() => _pressed = true);
      },
      onPointerUp: (_) {
        HapticFeedback.lightImpact();
        if (_pressed) setState(() => _pressed = false);
      },
      onPointerCancel: (_) {
        if (_pressed) setState(() => _pressed = false);
      },
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

class _ExpressiveActionWrap extends StatelessWidget {
  const _ExpressiveActionWrap({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Wrap(
          alignment: WrapAlignment.center,
          runAlignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 3,
          runSpacing: 5,
          children: children,
        ),
      ),
    );
  }
}

class FloatingSelectionCountPill extends StatelessWidget {
  const FloatingSelectionCountPill({
    super.key,
    required this.palette,
    required this.selectedCount,
    required this.allSelected,
    required this.onClose,
    required this.onToggleSelectAll,
  });

  final SolariumPalette palette;
  final int selectedCount;
  final bool allSelected;
  final VoidCallback onClose;
  final VoidCallback onToggleSelectAll;

  @override
  Widget build(BuildContext context) {
    final pillColor = palette.isDark
        ? const Color(0xFF1B1B1E)
        : palette.elevated;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExpressiveTapScale(
          child: Material(
            color: pillColor,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(28),
              bottomLeft: Radius.circular(28),
              topRight: Radius.circular(6),
              bottomRight: Radius.circular(6),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              onTap: onClose,
              child: SizedBox(
                width: 48,
                height: 44,
                child: Icon(
                  Icons.close_rounded,
                  color: palette.textPrimary,
                  size: 20,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: palette.accentPill,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '$selectedCount selected',
            style: TextStyle(
              color: palette.accentPillText,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 4),
        ExpressiveTapScale(
          child: Material(
            color: pillColor,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(6),
              bottomLeft: Radius.circular(6),
              topRight: Radius.circular(28),
              bottomRight: Radius.circular(28),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              onTap: onToggleSelectAll,
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      allSelected
                          ? Icons.deselect_rounded
                          : Icons.select_all_rounded,
                      color: palette.textPrimary,
                      size: 17,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      allSelected ? 'Deselect' : 'All',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class AlbumSelectionActionBar extends StatelessWidget {
  const AlbumSelectionActionBar({
    super.key,
    required this.palette,
    required this.canRename,
    required this.onMove,
    required this.onCopy,
    required this.onShare,
    this.onDetails,
    required this.onFavourite,
    required this.onRename,
    required this.onDelete,
    this.onRenameBatch,
    this.onCompare,
  });

  final SolariumPalette palette;
  final bool canRename;
  final VoidCallback onMove;
  final VoidCallback onCopy;
  final VoidCallback onShare;
  final VoidCallback? onDetails;
  final VoidCallback onFavourite;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final VoidCallback? onRenameBatch;
  final VoidCallback? onCompare;

  @override
  Widget build(BuildContext context) {
    final barColor = palette.menuSurface;

    return _ExpressiveActionWrap(
      children: _segmentActionItems([
        _BarActionItem(
          backgroundColor: barColor,
          icon: Icons.drive_file_move_outlined,
          label: 'Move',
          color: palette.textPrimary,
          onTap: onMove,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(28),
            bottomLeft: Radius.circular(28),
            topRight: Radius.circular(6),
            bottomRight: Radius.circular(6),
          ),
        ),
        _BarActionItem(
          backgroundColor: barColor,
          icon: Icons.copy_outlined,
          label: 'Copy',
          color: palette.textPrimary,
          onTap: onCopy,
        ),
        _BarActionItem(
          backgroundColor: barColor,
          icon: Icons.share_outlined,
          label: 'Share',
          color: palette.textPrimary,
          onTap: onShare,
        ),
        if (canRename && onDetails != null)
          _BarActionItem(
            backgroundColor: barColor,
            icon: Icons.info_outline_rounded,
            label: 'Details',
            color: palette.textPrimary,
            onTap: onDetails,
          ),
        if (canRename || onRenameBatch != null)
          _BarActionItem(
            backgroundColor: barColor,
            icon: Icons.drive_file_rename_outline_rounded,
            label: 'Rename',
            color: palette.textPrimary,
            onTap: canRename ? onRename : onRenameBatch,
          ),
        if (onCompare != null)
          _BarActionItem(
            backgroundColor: barColor,
            icon: Icons.compare_rounded,
            label: 'Compare',
            color: palette.textPrimary,
            onTap: onCompare,
          ),
        if (canRename)
          _BarActionItem(
            backgroundColor: barColor,
            icon: Icons.image_outlined,
            label: 'Cover',
            color: palette.textPrimary,
            onTap: onFavourite,
          ),
        _BarActionItem(
          backgroundColor: const Color(0xFF4A2027),
          icon: Icons.delete_outline_rounded,
          label: 'Delete',
          color: _deleteCoral,
          onTap: onDelete,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(6),
            bottomLeft: Radius.circular(6),
            topRight: Radius.circular(28),
            bottomRight: Radius.circular(28),
          ),
        ),
      ]),
    );
  }
}

class AlbumGroupSelectionActionBar extends StatelessWidget {
  const AlbumGroupSelectionActionBar({
    super.key,
    required this.palette,
    required this.onRename,
    required this.onUngroup,
  });

  final SolariumPalette palette;
  final VoidCallback onRename;
  final VoidCallback onUngroup;

  @override
  Widget build(BuildContext context) {
    final barColor = palette.menuSurface;
    return _ExpressiveActionWrap(
      children: [
        _BarActionItem(
          backgroundColor: barColor,
          icon: Icons.drive_file_rename_outline_rounded,
          label: 'Rename',
          color: palette.textPrimary,
          onTap: onRename,
        ),
        _BarActionItem(
          backgroundColor: barColor,
          icon: Icons.folder_delete_rounded,
          label: 'Ungroup',
          color: palette.textPrimary,
          onTap: onUngroup,
        ),
      ],
    );
  }
}

class AlbumMultiSelectActionBar extends StatelessWidget {
  const AlbumMultiSelectActionBar({
    super.key,
    required this.palette,
    required this.enabled,
    required this.showCover,
    required this.hasPinned,
    required this.allPinned,
    required this.onCover,
    this.onRename,
    required this.onPin,
    required this.onUnpin,
    required this.onHide,
    required this.onExclude,
    this.onLock,
    required this.onDelete,
  });

  final SolariumPalette palette;
  final bool enabled;
  final bool showCover;
  final bool hasPinned;
  final bool allPinned;
  final VoidCallback onCover;
  final VoidCallback? onRename;
  final VoidCallback onPin;
  final VoidCallback onUnpin;
  final VoidCallback onHide;
  final VoidCallback onExclude;
  final VoidCallback? onLock;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final barColor = palette.menuSurface;
    final actionColor = enabled ? palette.textPrimary : palette.textSecondary;
    final actions = <_BarActionItem>[
      if (showCover)
        _BarActionItem(
          backgroundColor: barColor,
          icon: Icons.image_outlined,
          label: 'Cover',
          color: actionColor,
          onTap: enabled ? onCover : null,
        ),
      if (showCover && onRename != null)
        _BarActionItem(
          backgroundColor: barColor,
          icon: Icons.drive_file_rename_outline_rounded,
          label: 'Rename',
          color: actionColor,
          onTap: enabled ? onRename : null,
        ),
      if (!allPinned)
        _BarActionItem(
          backgroundColor: barColor,
          icon: Icons.push_pin_outlined,
          label: 'Pin',
          color: actionColor,
          onTap: enabled ? onPin : null,
        ),
      if (hasPinned && !allPinned)
        _BarActionItem(
          backgroundColor: barColor,
          icon: Icons.push_pin_rounded,
          label: 'Unpin',
          color: actionColor,
          onTap: enabled ? onUnpin : null,
        ),
      if (allPinned)
        _BarActionItem(
          backgroundColor: barColor,
          icon: Icons.push_pin_rounded,
          label: 'Unpin',
          color: actionColor,
          onTap: enabled ? onUnpin : null,
        ),
      _BarActionItem(
        backgroundColor: barColor,
        icon: Icons.visibility_off_outlined,
        label: 'Hide',
        color: actionColor,
        onTap: enabled ? onHide : null,
      ),
      _BarActionItem(
        backgroundColor: barColor,
        icon: Icons.folder_off_outlined,
        label: 'Exclude',
        color: actionColor,
        onTap: enabled ? onExclude : null,
      ),
      if (onLock != null)
        _BarActionItem(
          backgroundColor: barColor,
          icon: Icons.lock_outline_rounded,
          label: 'Lock',
          color: actionColor,
          onTap: enabled ? onLock : null,
        ),
      _BarActionItem(
        backgroundColor: const Color(0xFF4A2027),
        icon: Icons.delete_outline_rounded,
        label: 'Delete',
        color: _deleteCoral,
        onTap: enabled ? onDelete : null,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(6),
          bottomLeft: Radius.circular(6),
          topRight: Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
      ),
    ];

    return _ExpressiveActionWrap(children: _segmentActionItems(actions));
  }
}

List<Widget> _segmentActionItems(List<_BarActionItem> items) {
  return [
    for (var index = 0; index < items.length; index++)
      items[index].withBorderRadius(
        BorderRadius.only(
          topLeft: Radius.circular(index == 0 ? 28 : 6),
          bottomLeft: Radius.circular(index == 0 ? 28 : 6),
          topRight: Radius.circular(index == items.length - 1 ? 28 : 6),
          bottomRight: Radius.circular(index == items.length - 1 ? 28 : 6),
        ),
      ),
  ];
}

class _BarActionItem extends StatelessWidget {
  const _BarActionItem({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    required this.backgroundColor,
    this.borderRadius,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color backgroundColor;
  final VoidCallback? onTap;
  final BorderRadius? borderRadius;

  _BarActionItem withBorderRadius(BorderRadius value) => _BarActionItem(
    icon: icon,
    label: label,
    color: color,
    onTap: onTap,
    backgroundColor: backgroundColor,
    borderRadius: value,
  );

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? BorderRadius.circular(6);
    return ExpressiveTapScale(
      enabled: onTap != null,
      child: Material(
        color: backgroundColor,
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color, size: 19),
                const SizedBox(height: 4),
                Text(
                  SolariumStrings.tx(label),
                  style: TextStyle(
                    color: color,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class TrashSelectionActionBar extends StatelessWidget {
  const TrashSelectionActionBar({
    super.key,
    required this.palette,
    required this.onRestore,
    required this.onDeletePermanently,
  });

  final SolariumPalette palette;
  final VoidCallback onRestore;
  final VoidCallback onDeletePermanently;

  @override
  Widget build(BuildContext context) {
    final pillColor = palette.menuSurface;

    return _ExpressiveActionWrap(
      children: [
        ExpressiveTapScale(
          child: Material(
            color: pillColor,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(28),
              bottomLeft: Radius.circular(28),
              topRight: Radius.circular(6),
              bottomRight: Radius.circular(6),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              onTap: onRestore,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.restore_from_trash_outlined,
                      color: palette.textPrimary,
                      size: 19,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Restore',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        ExpressiveTapScale(
          child: Material(
            color: pillColor,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(6),
              bottomLeft: Radius.circular(6),
              topRight: Radius.circular(28),
              bottomRight: Radius.circular(28),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              onTap: onDeletePermanently,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.delete_outline_rounded,
                      color: _deleteCoral,
                      size: 19,
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Permanently Delete',
                      style: TextStyle(
                        color: _deleteCoral,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class SelectionTileOverlay extends StatelessWidget {
  const SelectionTileOverlay({
    super.key,
    required this.isSelected,
    required this.palette,
  });

  final bool isSelected;
  final SolariumPalette palette;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedOpacity(
          opacity: isSelected ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 120),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: palette.sliderActive.withValues(alpha: 0.16),
              border: Border.all(color: palette.sliderActive, width: 2.5),
            ),
          ),
        ),
        Positioned(
          top: 5,
          right: 5,
          child: AnimatedScale(
            scale: isSelected ? 1.05 : 1.0,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutBack,
            child: isSelected
                ? Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: palette.sliderActive,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      color: Color(0xFF1B1B1E),
                      size: 13.5,
                    ),
                  )
                : Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.28),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.72),
                        width: 1.5,
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

const solariumDialogRadius = 28.0;

Future<bool> showSolariumConfirmDialog({
  required BuildContext context,
  required SolariumPalette palette,
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  bool isDestructive = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final colorScheme = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        backgroundColor: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(solariumDialogRadius),
        ),
        title: Text(
          title,
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          message,
          style: TextStyle(
            color: colorScheme.onSurfaceVariant,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.pop(dialogContext, false);
            },
            child: Text(
              cancelLabel,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: isDestructive
                  ? colorScheme.error
                  : colorScheme.primary,
              foregroundColor: isDestructive
                  ? colorScheme.onError
                  : colorScheme.onPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.pop(dialogContext, true);
            },
            child: Text(
              confirmLabel,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}

Future<void> showSolariumInfoDialog({
  required BuildContext context,
  required SolariumPalette palette,
  required String title,
  required String message,
  String closeLabel = 'Close',
}) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final colorScheme = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        backgroundColor: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(solariumDialogRadius),
        ),
        title: Text(
          title,
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          message,
          style: TextStyle(
            color: colorScheme.onSurfaceVariant,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(
              closeLabel,
              style: TextStyle(
                color: colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      );
    },
  );
}

Future<bool> showSolariumDeleteConfirmation({
  required BuildContext context,
  required SolariumPalette palette,
  required String title,
  required String message,
  String confirmLabel = 'Delete',
}) => showSolariumConfirmDialog(
  context: context,
  palette: palette,
  title: title,
  message: message,
  confirmLabel: confirmLabel,
  isDestructive: true,
);

Future<String?> showSolariumRenameDialog({
  required BuildContext context,
  required SolariumPalette palette,
  required String title,
  required String initialValue,
  String hintText = 'Enter name',
}) async {
  return showDialog<String>(
    context: context,
    builder: (context) => _SolariumRenameDialog(
      palette: palette,
      title: title,
      initialValue: initialValue,
      hintText: hintText,
    ),
  );
}

class _SolariumRenameDialog extends StatefulWidget {
  const _SolariumRenameDialog({
    required this.palette,
    required this.title,
    required this.initialValue,
    required this.hintText,
  });

  final SolariumPalette palette;
  final String title;
  final String initialValue;
  final String hintText;

  @override
  State<_SolariumRenameDialog> createState() => _SolariumRenameDialogState();
}

class _SolariumRenameDialogState extends State<_SolariumRenameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final colorScheme = Theme.of(context).colorScheme;
    return AlertDialog(
      backgroundColor: colorScheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(solariumDialogRadius),
      ),
      title: Text(
        widget.title,
        style: TextStyle(
          color: colorScheme.onSurface,
          fontWeight: FontWeight.w800,
        ),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SizedBox(
          width: double.infinity,
          child: TextField(
            controller: _controller,
            autofocus: true,
            maxLines: 2,
            minLines: 1,
            style: TextStyle(color: palette.textPrimary),
            decoration: InputDecoration(
              hintText: widget.hintText,
              hintStyle: TextStyle(color: palette.textSecondary),
              filled: true,
              fillColor: palette.pill,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(color: palette.border),
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.primary,
            foregroundColor: colorScheme.onPrimary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
          onPressed: () {
            final text = _controller.text.trim();
            Navigator.pop(context, text.isEmpty ? null : text);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class BatchRenameDialogResult {
  const BatchRenameDialogResult({
    required this.baseName,
    required this.startIndex,
  });

  final String baseName;
  final int startIndex;
}

Future<BatchRenameDialogResult?> showSolariumBatchRenameDialog({
  required BuildContext context,
  required SolariumPalette palette,
  required List<MediaItem> selectedItems,
}) async {
  return showDialog<BatchRenameDialogResult>(
    context: context,
    builder: (context) => _SolariumBatchRenameDialog(
      palette: palette,
      selectedItems: selectedItems,
    ),
  );
}

class _SolariumBatchRenameDialog extends StatefulWidget {
  const _SolariumBatchRenameDialog({
    required this.palette,
    required this.selectedItems,
  });

  final SolariumPalette palette;
  final List<MediaItem> selectedItems;

  @override
  State<_SolariumBatchRenameDialog> createState() =>
      _SolariumBatchRenameDialogState();
}

class _SolariumBatchRenameDialogState
    extends State<_SolariumBatchRenameDialog> {
  final TextEditingController _baseController = TextEditingController(
    text: 'Media',
  );
  final TextEditingController _startController = TextEditingController(
    text: '1',
  );

  @override
  void dispose() {
    _baseController.dispose();
    _startController.dispose();
    super.dispose();
  }

  int get _startIndex {
    final parsed = int.tryParse(_startController.text.trim()) ?? 1;
    return parsed < 0 ? 0 : parsed;
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final count = widget.selectedItems.length;
    final base = _baseController.text.trim().isEmpty
        ? 'Media'
        : _baseController.text.trim();
    final start = _startIndex;
    final sampleCount = count > 3 ? 3 : count;

    return AlertDialog(
      backgroundColor: palette.menuSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      title: Text(
        'Mass Rename ($count items)',
        style: TextStyle(
          color: palette.textPrimary,
          fontWeight: FontWeight.w800,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _baseController,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              style: TextStyle(color: palette.textPrimary),
              decoration: InputDecoration(
                labelText: 'Base name pattern',
                labelStyle: TextStyle(color: palette.textSecondary),
                hintText: 'e.g. Vacation',
                hintStyle: TextStyle(color: palette.textSecondary),
                filled: true,
                fillColor: palette.pill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: palette.border),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _startController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setState(() {}),
              style: TextStyle(color: palette.textPrimary),
              decoration: InputDecoration(
                labelText: 'Start index',
                labelStyle: TextStyle(color: palette.textSecondary),
                filled: true,
                fillColor: palette.pill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: palette.border),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Preview (keeps original extensions)',
              style: TextStyle(
                color: palette.accentSoftText,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: palette.pill,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: palette.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < sampleCount; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        GalleryController.buildIndexedFilename(
                          base,
                          start + i,
                          count,
                          start,
                          GalleryController.extractMediaExtension(
                            widget.selectedItems[i],
                          ),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (count > 3)
                    Text(
                      '… ${GalleryController.buildIndexedFilename(base, start + count - 1, count, start, GalleryController.extractMediaExtension(widget.selectedItems.last))}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel', style: TextStyle(color: palette.textSecondary)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: palette.accentPill,
            foregroundColor: palette.accentPillText,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          onPressed: () {
            final cleanBase = _baseController.text.trim();
            if (cleanBase.isEmpty) return;
            Navigator.pop(
              context,
              BatchRenameDialogResult(
                baseName: cleanBase,
                startIndex: _startIndex,
              ),
            );
          },
          child: const Text('Rename All'),
        ),
      ],
    );
  }
}

Future<void> showSlideshowConfigSheet({
  required BuildContext context,
  required GalleryController controller,
  required SolariumPalette palette,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: palette.menuSurface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) =>
        _SlideshowConfigSheet(controller: controller, palette: palette),
  );
}

class _SlideshowConfigSheet extends StatefulWidget {
  const _SlideshowConfigSheet({
    required this.controller,
    required this.palette,
  });

  final GalleryController controller;
  final SolariumPalette palette;

  @override
  State<_SlideshowConfigSheet> createState() => _SlideshowConfigSheetState();
}

class _SlideshowConfigSheetState extends State<_SlideshowConfigSheet> {
  late final TextEditingController _secondsController;

  @override
  void initState() {
    super.initState();
    _secondsController = TextEditingController(
      text: '${widget.controller.settings.slideshowIntervalSeconds}',
    );
  }

  @override
  void dispose() {
    _secondsController.dispose();
    super.dispose();
  }

  void _applySeconds(int seconds) {
    final clamped = seconds.clamp(1, 120);
    widget.controller.setSlideshowIntervalSeconds(clamped);
    final str = '$clamped';
    if (_secondsController.text != str) {
      _secondsController.value = TextEditingValue(
        text: str,
        selection: TextSelection.collapsed(offset: str.length),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final settings = widget.controller.settings;
        final bottomPad = MediaQuery.viewInsetsOf(context).bottom;
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 22 + bottomPad),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Slideshow Settings',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  decoration: BoxDecoration(
                    color: palette.pill,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: palette.border),
                  ),
                  child: SwitchListTile.adaptive(
                    value: settings.slideshowShuffle,
                    onChanged: widget.controller.setSlideshowShuffle,
                    secondary: Icon(
                      Icons.shuffle_rounded,
                      color: palette.accentSoftText,
                    ),
                    title: Text(
                      'Shuffle Slides',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      settings.slideshowShuffle
                          ? 'Random order with smooth fade transitions'
                          : 'Sequential album order',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Seconds per image (1–120s)',
                  style: TextStyle(
                    color: palette.accentSoftText,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    ExpressiveTapScale(
                      child: Material(
                        color: palette.accentIconBg,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _applySeconds(
                            settings.slideshowIntervalSeconds - 1,
                          ),
                          child: SizedBox(
                            width: 40,
                            height: 40,
                            child: Icon(
                              Icons.remove_rounded,
                              color: palette.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _secondsController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        textAlign: TextAlign.center,
                        onChanged: (val) {
                          final parsed = int.tryParse(val);
                          if (parsed != null && parsed >= 1) {
                            widget.controller.setSlideshowIntervalSeconds(
                              parsed,
                            );
                          }
                        },
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                        decoration: InputDecoration(
                          suffixText: 'sec',
                          suffixStyle: TextStyle(
                            color: palette.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                          filled: true,
                          fillColor: palette.pill,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide(color: palette.border),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    ExpressiveTapScale(
                      child: Material(
                        color: palette.accentIconBg,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _applySeconds(
                            settings.slideshowIntervalSeconds + 1,
                          ),
                          child: SizedBox(
                            width: 40,
                            height: 40,
                            child: Icon(
                              Icons.add_rounded,
                              color: palette.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [2, 3, 5, 10, 15].map((sec) {
                    final selected = settings.slideshowIntervalSeconds == sec;
                    return ChoiceChip(
                      label: Text('${sec}s'),
                      selected: selected,
                      selectedColor: palette.accentPill,
                      backgroundColor: palette.pill,
                      labelStyle: TextStyle(
                        color: selected
                            ? palette.accentPillText
                            : palette.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                      side: BorderSide(color: palette.border),
                      onSelected: (_) => _applySeconds(sec),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
