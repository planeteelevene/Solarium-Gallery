import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/solarium_strings.dart';
import '../models/gallery_models.dart';
import '../theme/solarium_theme.dart';
import 'selection_bars.dart';
import 'animated_nav_icon.dart';

class SolariumFloatingNavBar extends StatefulWidget {
  const SolariumFloatingNavBar({
    super.key,
    required this.palette,
    required this.activeTab,
    required this.visibleTabs,
    required this.navigationOrder,
    required this.isSearching,
    required this.onSelectTab,
    required this.onReorder,
    required this.onToggleSearch,
    required this.onOpenSettings,
    this.onOpenSidebar,
  });

  final SolariumPalette palette;
  final MainNavTab activeTab;
  final Set<MainNavTab> visibleTabs;
  final List<MainNavTab> navigationOrder;
  final bool isSearching;
  final ValueChanged<MainNavTab> onSelectTab;
  final ValueChanged<List<MainNavTab>> onReorder;
  final VoidCallback onToggleSearch;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenSidebar;

  @override
  State<SolariumFloatingNavBar> createState() => _SolariumFloatingNavBarState();
}

class _SolariumFloatingNavBarState extends State<SolariumFloatingNavBar> {
  @override
  Widget build(BuildContext context) {
    final orderedTabs = widget.navigationOrder
        .where(widget.visibleTabs.contains)
        .toList();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Container(
                    height: 60,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: widget.palette.elevated.withValues(alpha: 0.96),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        color: widget.palette.border.withValues(alpha: 0.65),
                        width: 0.8,
                      ),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < orderedTabs.length; i++) ...[
                            if (i > 0) const SizedBox(width: 4),
                            _buildNavIcon(orderedTabs[i], orderedTabs),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _FloatingActionButton(
                  palette: widget.palette,
                  icon: widget.isSearching
                      ? Icons.close_rounded
                      : Icons.search_rounded,
                  tooltip: widget.isSearching ? 'Close search' : 'Search',
                  selected: widget.isSearching,
                  kind: NavIconMotionKind.search,
                  onTap: widget.onToggleSearch,
                ),
                const SizedBox(width: 8),
                _FloatingActionButton(
                  palette: widget.palette,
                  icon: Icons.settings_rounded,
                  tooltip: SolariumStrings.tx('Settings'),
                  kind: NavIconMotionKind.settings,
                  onTap: widget.onOpenSettings,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (widget.onOpenSidebar != null)
            _FloatingActionButton(
              palette: widget.palette,
              icon: Icons.menu_open_rounded,
              tooltip: SolariumStrings.tx('More options'),
              kind: NavIconMotionKind.more,
              onTap: widget.onOpenSidebar!,
            )
          else
            const SizedBox(width: 60),
        ],
      ),
    );
  }

  Widget _buildNavIcon(MainNavTab tab, List<MainNavTab> orderedTabs) {
    final (icon, activeIcon, label, kind) = switch (tab) {
      MainNavTab.trash => (
        Icons.delete_outline_rounded,
        Icons.delete_rounded,
        SolariumStrings.tr('trash'),
        NavIconMotionKind.trash,
      ),
      MainNavTab.highlights => (
        Icons.auto_awesome_outlined,
        Icons.auto_awesome_rounded,
        SolariumStrings.tr('highlights'),
        NavIconMotionKind.sparkle,
      ),
      MainNavTab.explore => (
        Icons.public_rounded,
        Icons.public_rounded,
        SolariumStrings.tr('explore'),
        NavIconMotionKind.planet,
      ),
      MainNavTab.favourites => (
        Icons.favorite_border_rounded,
        Icons.favorite_rounded,
        SolariumStrings.tr('favourites'),
        NavIconMotionKind.heart,
      ),
      MainNavTab.vault => (
        Icons.lock_outline_rounded,
        Icons.lock_rounded,
        'Vault',
        NavIconMotionKind.vault,
      ),
      MainNavTab.albums => (
        Icons.folder_outlined,
        Icons.folder_copy_outlined,
        'Albums',
        NavIconMotionKind.folder,
      ),
    };

    return DragTarget<MainNavTab>(
      onWillAccept: (dragged) {
        final accepted = dragged != null && dragged != tab;
        if (accepted) HapticFeedback.selectionClick();
        return accepted;
      },
      onAccept: (dragged) {
        final next = [...orderedTabs];
        final from = next.indexOf(dragged);
        final to = next.indexOf(tab);
        if (from < 0 || to < 0 || from == to) return;
        next.removeAt(from);
        next.insert(to, dragged);
        widget.onReorder(next);
      },
      builder: (context, candidateData, rejectedData) =>
          LongPressDraggable<MainNavTab>(
            data: tab,
            onDragStarted: HapticFeedback.mediumImpact,
            onDragEnd: (_) => HapticFeedback.lightImpact(),
            feedback: Material(
              color: Colors.transparent,
              child: _TactileNavPillItem(
                icon: activeIcon,
                isActive: true,
                palette: widget.palette,
                tooltip: label,
                motionKind: kind,
                onTap: () {},
              ),
            ),
            child: _TactileNavPillItem(
              key: ValueKey(tab),
              icon: icon,
              activeIcon: activeIcon,
              isActive: widget.activeTab == tab,
              palette: widget.palette,
              tooltip: label,
              motionKind: kind,
              onTap: () {
                widget.onSelectTab(tab);
              },
            ),
          ),
    );
  }
}

class _FloatingActionButton extends StatefulWidget {
  static const double size = 60;
  static const double iconSize = 24;

  const _FloatingActionButton({
    required this.palette,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.kind,
    this.selected = false,
  });

  final SolariumPalette palette;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final NavIconMotionKind kind;
  final bool selected;

  @override
  State<_FloatingActionButton> createState() => _FloatingActionButtonState();
}

class _FloatingActionButtonState extends State<_FloatingActionButton> {
  int _animationToken = 0;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: ExpressiveTapScale(
        child: Material(
          color: widget.selected
              ? widget.palette.accentPill
              : widget.palette.elevated.withValues(alpha: 0.96),
          shape: CircleBorder(
            side: BorderSide(
              color: widget.selected
                  ? widget.palette.accent
                  : widget.palette.border.withValues(alpha: 0.65),
              width: 0.8,
            ),
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _animationToken++);
              widget.onTap();
            },
            child: SizedBox(
              width: _FloatingActionButton.size,
              height: _FloatingActionButton.size,
              child: AnimatedNavIcon(
                kind: widget.kind,
                icon: widget.icon,
                color: widget.selected
                    ? widget.palette.accentPillText
                    : widget.palette.textSecondary,
                size: _FloatingActionButton.iconSize,
                isActive: widget.selected,
                animationToken: _animationToken,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TactileNavPillItem extends StatefulWidget {
  const _TactileNavPillItem({
    super.key,
    required this.icon,
    this.activeIcon,
    required this.isActive,
    required this.palette,
    required this.tooltip,
    required this.motionKind,
    required this.onTap,
  });

  final IconData icon;
  final IconData? activeIcon;
  final bool isActive;
  final SolariumPalette palette;
  final String tooltip;
  final NavIconMotionKind motionKind;
  final VoidCallback onTap;

  @override
  State<_TactileNavPillItem> createState() => _TactileNavPillItemState();
}

class _TactileNavPillItemState extends State<_TactileNavPillItem> {
  int _animationToken = 0;

  @override
  Widget build(BuildContext context) {
    final activeColor = widget.palette.accentPillText;
    final idleColor = widget.palette.textSecondary;
    return Tooltip(
      message: widget.tooltip,
      child: ExpressiveTapScale(
        child: SizedBox(
          width: 46,
          height: 46,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedOpacity(
                opacity: widget.isActive ? 1.0 : 0.0,
                duration: Duration(milliseconds: widget.isActive ? 140 : 260),
                curve: Curves.easeOutCubic,
                child: AnimatedScale(
                  scale: widget.isActive ? 1.0 : 0.35,
                  duration: Duration(milliseconds: widget.isActive ? 620 : 280),
                  curve: widget.isActive
                      ? Curves.elasticOut
                      : Curves.easeInCubic,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.palette.accentPill,
                    ),
                  ),
                ),
              ),
              Material(
                color: Colors.transparent,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _animationToken++);
                    widget.onTap();
                  },
                  child: TweenAnimationBuilder<Color?>(
                    tween: ColorTween(
                      end: widget.isActive ? activeColor : idleColor,
                    ),
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    builder: (context, color, _) => AnimatedNavIcon(
                      kind: widget.motionKind,
                      icon: widget.icon,
                      activeIcon: widget.activeIcon,
                      color: color ?? idleColor,
                      size: 21,
                      isActive: widget.isActive,
                      animationToken: _animationToken,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
