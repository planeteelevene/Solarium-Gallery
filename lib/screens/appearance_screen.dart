import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/solarium_strings.dart';
import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import '../widgets/animated_nav_icon.dart';
import '../widgets/expressive_slider.dart';
import '../widgets/micro_interactions.dart';
import '../widgets/solarium_logo.dart';

class _ColorschemeSwatch {
  const _ColorschemeSwatch({
    required this.name,
    required this.seed,
  });

  final String name;
  final Color seed;
}

class AppearanceScreen extends StatefulWidget {
  const AppearanceScreen({
    super.key,
    required this.controller,
    this.onOpenAccentPicker,
    this.onOpenGreyPicker,
  });

  final GalleryController controller;
  final Future<void> Function(GalleryController, SolariumPalette)?
  onOpenAccentPicker;
  final Future<void> Function(GalleryController, SolariumPalette)?
  onOpenGreyPicker;

  @override
  State<AppearanceScreen> createState() => _AppearanceScreenState();
}

class _AppearanceScreenState extends State<AppearanceScreen> {
  static const List<_ColorschemeSwatch> _presetSwatches = <_ColorschemeSwatch>[
    _ColorschemeSwatch(name: 'White', seed: Color(0xFFFFFFFF)),
    _ColorschemeSwatch(name: 'Lavender', seed: Color(0xFF9C8CFF)),
    _ColorschemeSwatch(name: 'Sky', seed: Color(0xFF60A5FA)),
    _ColorschemeSwatch(name: 'Mist Blue', seed: Color(0xFF7FB3FF)),
    _ColorschemeSwatch(name: 'Sage', seed: Color(0xFF7BC8A4)),
    _ColorschemeSwatch(name: 'Mint', seed: Color(0xFF34D399)),
    _ColorschemeSwatch(name: 'Warm Sand', seed: Color(0xFFE6BE8A)),
    _ColorschemeSwatch(name: 'Amber', seed: Color(0xFFFBBF24)),
    _ColorschemeSwatch(name: 'Coral', seed: Color(0xFFF87171)),
    _ColorschemeSwatch(name: 'Rose', seed: Color(0xFFF08CAE)),
  ];

  Future<void> _confirmDeleteCustomColor(
    GalleryController ctrl,
    SolariumPalette palette,
    int argb,
  ) async {
    HapticFeedback.mediumImpact();
    final color = Color(argb);
    final hex =
        '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: palette.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: palette.border, width: 0.8),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Delete custom colour?',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Remove $hex from your saved custom swatches?',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(
              'Cancel',
              style: TextStyle(
                color: palette.textSecondary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: palette.error,
              foregroundColor: palette.error.computeLuminance() > 0.55
                  ? const Color(0xFF111114)
                  : Colors.white,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text(
              'Delete',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      HapticFeedback.selectionClick();
      ctrl.deleteCustomSpectrumColor(argb);
    }
  }

  Future<void> _openCustomSpectrumPicker(
    GalleryController ctrl,
    SolariumPalette palette,
  ) async {
    final initial =
        ctrl.settings.customSpectrumColor ?? ctrl.settings.accentColor;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetCtx) => _CustomSpectrumSheet(
        initialColor: initial,
        contrast: ctrl.settings.contrastOption,
        palette: palette,
        onApply: (picked) {
          ctrl.setCustomSpectrumColor(picked);
          Navigator.of(sheetCtx).pop();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final settings = ctrl.settings;
        final brightness = MediaQuery.platformBrightnessOf(context);
        final palette = SolariumPalette.fromSettings(settings, brightness);
        final activeSeed = settings.customSpectrumColor ?? settings.accentColor;
        final savedCustom = settings.savedCustomPalettes;

        return Scaffold(
          backgroundColor: palette.background,
          appBar: AppBar(
            backgroundColor: palette.background,
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: IconButton(
              tooltip: SolariumStrings.tr('back'),
              icon: Icon(Icons.arrow_back_rounded, color: palette.textPrimary),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Text(
              SolariumStrings.tx('Appearance'),
              style: TextStyle(
                color: palette.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 20,
                letterSpacing: -0.1,
              ),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 36),
            children: [
              // 1. Live multi-token preview card
              _LivePreviewCard(
                palette: palette,
                isAmoled: settings.themeOption == AppThemeOption.amoled,
                themeOption: settings.themeOption,
                contrastOption: settings.contrastOption,
                visibleTabs: settings.visibleNavTabs,
                navigationOrder: settings.navigationOrder,
                activeTab: ctrl.activeTab,
              ),
              const SizedBox(height: 18),

              // 2. Theme (System, Light, Dark, AMOLED)
              _SectionTitle(label: 'Theme', palette: palette),
              const SizedBox(height: 8),
              _SegmentedCard<AppThemeOption>(
                palette: palette,
                value: settings.themeOption,
                options: const [
                  (AppThemeOption.system, 'System', Icons.brightness_auto_rounded),
                  (AppThemeOption.light, 'Light', Icons.light_mode_rounded),
                  (AppThemeOption.dark, 'Dark', Icons.dark_mode_rounded),
                  (AppThemeOption.amoled, 'AMOLED', Icons.contrast_rounded),
                ],
                onChanged: (next) {
                  HapticFeedback.selectionClick();
                  ctrl.setThemeOption(next);
                },
              ),
              const SizedBox(height: 16),

              // 3. Colour fidelity (Exact / Vivid vs Muted / Tonal)
              _SectionTitle(label: 'Colour fidelity', palette: palette),
              const SizedBox(height: 8),
              _SegmentedCard<AppColorFidelity>(
                palette: palette,
                value: settings.colorFidelity,
                options: const [
                  (AppColorFidelity.exact, 'Exact / Vivid', Icons.auto_fix_high_rounded),
                  (AppColorFidelity.muted, 'Muted / Tonal', Icons.tonality_rounded),
                ],
                onChanged: (next) {
                  HapticFeedback.selectionClick();
                  ctrl.setColorFidelity(next);
                },
              ),
              const SizedBox(height: 16),

              // 4. Colour scheme swatches + Custom spectrum picker
              _SectionTitle(label: 'Colour scheme', palette: palette),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: palette.card,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          // Custom spectrum entry button beside preset swatches
                          _CustomSpectrumChip(
                            selected: settings.customSpectrumColor != null,
                            activeColor: activeSeed,
                            palette: palette,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              _openCustomSpectrumPicker(ctrl, palette);
                            },
                          ),
                          const SizedBox(width: 8),
                          Container(
                            width: 1,
                            height: 36,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            color: palette.divider,
                          ),
                          const SizedBox(width: 4),
                          for (final swatch in _presetSwatches)
                            _SwatchDot(
                              color: swatch.seed,
                              label: swatch.name,
                              selected:
                                  settings.customSpectrumColor == null &&
                                  settings.accentColor.toARGB32() ==
                                      swatch.seed.toARGB32(),
                              palette: palette,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                ctrl.setAccentColor(swatch.seed);
                              },
                            ),
                          if (savedCustom.isNotEmpty) ...[
                            Container(
                              width: 1,
                              height: 36,
                              margin: const EdgeInsets.symmetric(horizontal: 6),
                              color: palette.divider,
                            ),
                            for (final argb in savedCustom)
                              _SwatchDot(
                                color: Color(argb),
                                label: 'Custom',
                                selected:
                                    settings.customSpectrumColor?.toARGB32() ==
                                    argb,
                                palette: palette,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  ctrl.setCustomSpectrumColor(Color(argb));
                                },
                                onLongPress: () => _confirmDeleteCustomColor(
                                  ctrl,
                                  palette,
                                  argb,
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _TokenStrip(palette: palette),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 5. Grid column controls (preserved)
              _SectionTitle(label: 'Grid density', palette: palette),
              const SizedBox(height: 8),
              _GridSliderCard(
                icon: Icons.grid_view_rounded,
                title: 'Media grid column',
                subtitle: '${settings.gridColumns} columns · synced with pinch-to-zoom',
                value: settings.gridColumns,
                min: 2,
                max: 12,
                palette: palette,
                onChanged: ctrl.setGridColumns,
              ),
              const SizedBox(height: 10),
              _GridSliderCard(
                icon: Icons.photo_library_outlined,
                title: 'Album grid column',
                subtitle: '${ctrl.albumGridColumns} columns · synced with album grid',
                value: ctrl.albumGridColumns,
                min: 1,
                max: 10,
                palette: palette,
                onChanged: ctrl.setAlbumGridColumns,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.label, required this.palette});

  final String label;
  final SolariumPalette palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        SolariumStrings.tx(label).toUpperCase(),
        style: TextStyle(
          color: palette.resolvedSecondary,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.9,
        ),
      ),
    );
  }
}

class _SegmentedCard<T> extends StatelessWidget {
  const _SegmentedCard({
    required this.palette,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final SolariumPalette palette;
  final T value;
  final List<(T, String, IconData?)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final dur = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 260);
    return AnimatedContainer(
      duration: dur,
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          for (final opt in options)
            Expanded(
              child: MicroPress(
                onTap: () => onChanged(opt.$1),
                pressedScale: reduceMotion ? 1.0 : 0.94,
                child: AnimatedContainer(
                  duration: dur,
                  curve: Curves.easeOutBack,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  decoration: BoxDecoration(
                    color: opt.$1 == value
                        ? palette.resolvedPrimary
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(
                      opt.$1 == value ? 18 : 10,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (opt.$3 != null) ...[
                        Icon(
                          opt.$3,
                          size: options.length >= 4 ? 14 : 16,
                          color: opt.$1 == value
                              ? palette.resolvedOnPrimary
                              : palette.textSecondary,
                        ),
                        SizedBox(width: options.length >= 4 ? 4 : 6),
                      ],
                      Flexible(
                        child: AnimatedDefaultTextStyle(
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                          style: DefaultTextStyle.of(context).style.copyWith(
                            color: opt.$1 == value
                                ? palette.resolvedOnPrimary
                                : palette.textSecondary,
                            fontSize: options.length >= 4 ? 11.5 : 13,
                            fontWeight: FontWeight.w700,
                          ),
                          child: Text(
                            SolariumStrings.tx(opt.$2),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LivePreviewCard extends StatelessWidget {
  const _LivePreviewCard({
    required this.palette,
    required this.isAmoled,
    required this.themeOption,
    required this.contrastOption,
    required this.visibleTabs,
    required this.navigationOrder,
    required this.activeTab,
  });

  final SolariumPalette palette;
  final bool isAmoled;
  final AppThemeOption themeOption;
  final AppContrastOption contrastOption;
  final Set<MainNavTab> visibleTabs;
  final List<MainNavTab> navigationOrder;
  final MainNavTab activeTab;

  (IconData, IconData, NavIconMotionKind) _navMeta(MainNavTab tab) =>
      switch (tab) {
        MainNavTab.trash => (
          Icons.delete_outline_rounded,
          Icons.delete_rounded,
          NavIconMotionKind.trash,
        ),
        MainNavTab.highlights => (
          Icons.auto_awesome_outlined,
          Icons.auto_awesome_rounded,
          NavIconMotionKind.sparkle,
        ),
        MainNavTab.explore => (
          Icons.public_rounded,
          Icons.public_rounded,
          NavIconMotionKind.planet,
        ),
        MainNavTab.favourites => (
          Icons.favorite_border_rounded,
          Icons.favorite_rounded,
          NavIconMotionKind.heart,
        ),
        MainNavTab.vault => (
          Icons.lock_outline_rounded,
          Icons.lock_rounded,
          NavIconMotionKind.vault,
        ),
        MainNavTab.albums => (
          Icons.folder_outlined,
          Icons.folder_copy_outlined,
          NavIconMotionKind.folder,
        ),
      };

  @override
  Widget build(BuildContext context) {
    final screenBg = isAmoled ? const Color(0xFF000000) : palette.background;
    final bezelColor = palette.isDark
        ? const Color(0xFF282830)
        : const Color(0xFFDADAE0);
    final frameEdgeColor = palette.isDark
        ? const Color(0xFF3A3A44)
        : const Color(0xFFC6C6CE);
    final orderedTabs = navigationOrder.where(visibleTabs.contains).toList();
    final previewTabs = orderedTabs.isEmpty
        ? const [MainNavTab.albums]
        : orderedTabs;
    final tabCount = previewTabs.length;
    final navIconSize = tabCount >= 6 ? 12.5 : (tabCount == 5 ? 13.5 : 15.0);
    final navGap = tabCount >= 6 ? 6.0 : (tabCount == 5 ? 9.0 : 12.0);
    final navHPad = tabCount >= 6 ? 8.0 : (tabCount == 5 ? 10.0 : 12.0);

    return Center(
      child: Container(
        width: 248,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: bezelColor,
          borderRadius: BorderRadius.circular(38),
          border: Border.all(color: frameEdgeColor, width: 1.0),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(32),
          child: Container(
            color: screenBg,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Phone status bar: clock left (1:23), centered punch-hole, status icons right
                SizedBox(
                  height: 16,
                  child: Row(
                    children: [
                      Text(
                        '1:23',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: palette.isDark
                              ? const Color(0xFF141418)
                              : const Color(0xFF1D1D22),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const Spacer(),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.signal_cellular_alt_rounded,
                            size: 10,
                            color: palette.textPrimary,
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.wifi_rounded,
                            size: 10,
                            color: palette.textPrimary,
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.battery_full_rounded,
                            size: 11,
                            color: palette.textPrimary,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                // Real app header
                Row(
                  children: [
                    const SolariumLogo(size: 17),
                    const SizedBox(width: 5),
                    Text(
                      'Solarium',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        letterSpacing: -0.1,
                      ),
                    ),
                    const Spacer(),
                    Image.asset(
                      'asset/features_star.png',
                      width: 13,
                      height: 13,
                      color: palette.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: palette.card,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '${themeOption.name.toUpperCase()} · ${contrastOption.name.toUpperCase()}',
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 7.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Filter pills & switch
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: palette.resolvedPrimary,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        'Albums',
                        style: TextStyle(
                          color: palette.resolvedOnPrimary,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: palette.card,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        'Photos',
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 30,
                      height: 17,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: palette.resolvedPrimary,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      alignment: Alignment.centerRight,
                      child: Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(
                          color: palette.resolvedOnPrimary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Real-style album folder cards
                Row(
                  children: [
                    for (final folder in [
                      ('Camera', '142', palette.accentPill, palette.accentPillText),
                      ('Travel', '84', palette.resolvedSurfaceVariant, palette.resolvedSecondary),
                      ('Videos', '29', palette.resolvedSurfaceVariant, palette.textSecondary),
                    ])
                      Expanded(
                        child: Container(
                          height: 68,
                          margin: EdgeInsets.only(
                            right: folder.$1 == 'Videos' ? 0 : 6,
                          ),
                          decoration: BoxDecoration(
                            color: palette.card,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: Container(
                                  color: folder.$3,
                                  alignment: Alignment.center,
                                  child: Icon(
                                    Icons.folder_rounded,
                                    size: 20,
                                    color: folder.$4,
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(6, 4, 6, 5),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      folder.$1,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.textPrimary,
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w800,
                                        height: 1.05,
                                      ),
                                    ),
                                    Text(
                                      folder.$2,
                                      maxLines: 1,
                                      style: TextStyle(
                                        color: palette.textSecondary,
                                        fontSize: 7.5,
                                        fontWeight: FontWeight.w600,
                                        height: 1.1,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                // Matte sample settings row inside preview phone
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: palette.card,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: palette.accentPill,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.palette_rounded,
                          size: 13,
                          color: palette.accentPillText,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Gallery Theme',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Matte solid surfaces',
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 8,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 13,
                        color: palette.textSecondary,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                // Adaptive floating pill nav bar mirroring real configured tabs
                Center(
                  child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    height: 30,
                    padding: EdgeInsets.symmetric(horizontal: navHPad),
                    decoration: BoxDecoration(
                      color: palette.resolvedSurfaceVariant,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < previewTabs.length; i++) ...[
                          if (i > 0) SizedBox(width: navGap),
                          () {
                            final tab = previewTabs[i];
                            final meta = _navMeta(tab);
                            final isSelected = tab == activeTab;
                            return Container(
                              width: isSelected ? navIconSize + 10 : navIconSize + 4,
                              height: 22,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? palette.accentPill
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: AnimatedNavIcon(
                                kind: meta.$3,
                                icon: meta.$1,
                                activeIcon: meta.$2,
                                size: navIconSize,
                                isActive: isSelected,
                                color: isSelected
                                    ? palette.accentPillText
                                    : palette.textSecondary,
                              ),
                            );
                          }(),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                // Home gesture indicator pill
                Center(
                  child: Container(
                    width: 68,
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: palette.textSecondary,
                      borderRadius: BorderRadius.circular(99),
                    ),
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

class _TokenStrip extends StatelessWidget {
  const _TokenStrip({required this.palette});

  final SolariumPalette palette;

  @override
  Widget build(BuildContext context) {
    final tokens = <(String, Color)>[
      ('BG', palette.background),
      ('Card', palette.card),
      ('Surface', palette.resolvedSurfaceVariant),
      ('Primary', palette.resolvedPrimary),
      ('Secondary', palette.resolvedSecondary),
      ('Outline', palette.resolvedOutline),
    ];
    return Row(
      children: [
        for (final t in tokens)
          Expanded(
            child: Column(
              children: [
                Container(
                  height: 18,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: t.$2,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: palette.resolvedOutline,
                      width: 0.6,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  t.$1,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _CustomSpectrumChip extends StatelessWidget {
  const _CustomSpectrumChip({
    required this.selected,
    required this.activeColor,
    required this.palette,
    required this.onTap,
  });

  final bool selected;
  final Color activeColor;
  final SolariumPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 44,
            height: 44,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? palette.resolvedPrimary : palette.border,
                width: selected ? 2.4 : 1.0,
              ),
            ),
            child: Container(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: SweepGradient(
                  colors: [
                    Color(0xFFFF5252),
                    Color(0xFFFFD740),
                    Color(0xFF69F0AE),
                    Color(0xFF40C4FF),
                    Color(0xFF7C4DFF),
                    Color(0xFFFF4081),
                    Color(0xFFFF5252),
                  ],
                ),
              ),
              child: const Icon(
                Icons.colorize_rounded,
                size: 18,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Spectrum',
            style: TextStyle(
              color: selected ? palette.textPrimary : palette.textSecondary,
              fontSize: 10,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _SwatchDot extends StatelessWidget {
  const _SwatchDot({
    required this.color,
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
    this.onLongPress,
  });

  final Color color;
  final String label;
  final bool selected;
  final SolariumPalette palette;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          children: [
            Container(
              width: 44,
              height: 44,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? palette.textPrimary : Colors.transparent,
                  width: 2.2,
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: palette.border,
                    width: 0.6,
                  ),
                ),
                child: selected
                    ? Icon(
                        Icons.check_rounded,
                        size: 18,
                        color: color.computeLuminance() > 0.55
                            ? const Color(0xFF111114)
                            : Colors.white,
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: selected ? palette.textPrimary : palette.textSecondary,
                fontSize: 10,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToggleCard extends StatelessWidget {
  const _ToggleCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.palette,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final SolariumPalette palette;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final dur = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 260);
    return MicroPress(
      onTap: () => onChanged(!value),
      pressedScale: reduceMotion ? 1.0 : 0.97,
      child: AnimatedContainer(
        duration: dur,
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: value ? palette.elevated : palette.card,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: [
            AnimatedContainer(
              duration: dur,
              curve: Curves.easeOutBack,
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: value
                    ? palette.resolvedPrimary
                    : palette.resolvedSurfaceVariant,
                borderRadius: BorderRadius.circular(value ? 14 : 12),
              ),
              child: Icon(
                icon,
                color: value
                    ? palette.resolvedOnPrimary
                    : palette.resolvedSecondary,
                size: 20,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    SolariumStrings.tx(title),
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    SolariumStrings.tx(subtitle),
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: palette.resolvedOnPrimary,
              activeTrackColor: palette.resolvedPrimary,
            ),
          ],
        ),
      ),
    );
  }
}

class _GridSliderCard extends StatelessWidget {
  const _GridSliderCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.min,
    required this.max,
    required this.palette,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final int value;
  final int min;
  final int max;
  final SolariumPalette palette;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: palette.resolvedSurfaceVariant,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: palette.resolvedSecondary, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      SolariumStrings.tx(title),
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Material(
                color: palette.pill,
                borderRadius: BorderRadius.circular(99),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _showExactIntDialog(
                    context: context,
                    palette: palette,
                    title: title,
                    initial: value,
                    min: min,
                    max: max,
                    onApply: onChanged,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    child: Text(
                      '$value',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ExpressiveColumnsSlider(
            value: value,
            min: min,
            max: max,
            palette: palette,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

Future<void> _showExactIntDialog({
  required BuildContext context,
  required SolariumPalette palette,
  required String title,
  required int initial,
  required int min,
  required int max,
  required ValueChanged<int> onApply,
}) async {
  final controller = TextEditingController(text: '$initial');
  String? error;
  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (dialogCtx, setDialogState) => AlertDialog(
        backgroundColor: palette.card,
        title: Text(
          SolariumStrings.tx(title),
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: palette.pill,
                borderRadius: BorderRadius.circular(14),
              ),
              alignment: Alignment.center,
              child: TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.number,
                textAlignVertical: TextAlignVertical.center,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
                decoration: InputDecoration(
                  hintText: '$min–$max',
                  hintStyle: TextStyle(color: palette.textSecondary),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  isDense: true,
                ),
                onChanged: (_) {
                  if (error != null) setDialogState(() => error = null);
                },
              ),
            ),
            const SizedBox(height: 6),
            Text(
              error ?? 'Enter a value between $min and $max',
              style: TextStyle(
                color: error != null ? palette.error : palette.textSecondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text(
              SolariumStrings.tr('cancel'),
              style: TextStyle(color: palette.textSecondary),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: palette.accentPill,
              foregroundColor: palette.accentPillText,
            ),
            onPressed: () {
              final parsed = int.tryParse(controller.text.trim());
              if (parsed == null || parsed < min || parsed > max) {
                setDialogState(() => error = 'Must be between $min and $max');
                return;
              }
              HapticFeedback.selectionClick();
              onApply(parsed);
              Navigator.pop(dialogCtx);
            },
            child: Text(SolariumStrings.tx('Apply')),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
}

class _CustomSpectrumSheet extends StatefulWidget {
  const _CustomSpectrumSheet({
    required this.initialColor,
    required this.contrast,
    required this.palette,
    required this.onApply,
  });

  final Color initialColor;
  final AppContrastOption contrast;
  final SolariumPalette palette;
  final ValueChanged<Color> onApply;

  @override
  State<_CustomSpectrumSheet> createState() => _CustomSpectrumSheetState();
}

class _CustomSpectrumSheetState extends State<_CustomSpectrumSheet> {
  late HSVColor _hsv;
  late final TextEditingController _hexCtrl;
  String? _hexError;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initialColor);
    _hexCtrl = TextEditingController(text: _toHex(widget.initialColor));
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  String _toHex(Color c) {
    final v = c.toARGB32() & 0xFFFFFF;
    return '#${v.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  void _syncHexFromHsv() {
    _hexError = null;
    _hexCtrl.text = _toHex(_hsv.toColor());
  }

  void _applyHexInput(String raw) {
    final cleaned = raw.trim().replaceFirst('#', '');
    if (cleaned.length != 6) {
      setState(() => _hexError = 'Enter 6 hex digits (e.g. 7B61FF)');
      return;
    }
    final parsed = int.tryParse(cleaned, radix: 16);
    if (parsed == null) {
      setState(() => _hexError = 'Invalid HEX colour');
      return;
    }
    setState(() {
      _hexError = null;
      _hsv = HSVColor.fromColor(Color(0xFF000000 | parsed));
    });
  }

  @override
  Widget build(BuildContext context) {
    final seed = _hsv.toColor();
    final lightP = SolariumPalette.fromSeed(
      seed,
      isDark: false,
      contrast: widget.contrast,
    );
    final darkP = SolariumPalette.fromSeed(
      seed,
      isDark: true,
      contrast: widget.contrast,
    );
    final amoledP = SolariumPalette.fromSeed(
      seed,
      isDark: true,
      amoled: true,
      contrast: widget.contrast,
    );
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: widget.palette.border,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: seed,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: widget.palette.resolvedOutline,
                    width: 1.4,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Custom spectrum',
                      style: TextStyle(
                        color: widget.palette.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Auto-generates Light, Dark & AMOLED tokens',
                      style: TextStyle(
                        color: widget.palette.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'Hue',
            style: TextStyle(
              color: widget.palette.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          Slider(
            value: _hsv.hue,
            min: 0,
            max: 360,
            activeColor: seed,
            onChanged: (h) {
              setState(() {
                _hsv = _hsv.withHue(h);
                _syncHexFromHsv();
              });
            },
          ),
          Text(
            'Saturation',
            style: TextStyle(
              color: widget.palette.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          Slider(
            value: _hsv.saturation,
            min: 0,
            max: 1,
            activeColor: seed,
            onChanged: (s) {
              setState(() {
                _hsv = _hsv.withSaturation(s);
                _syncHexFromHsv();
              });
            },
          ),
          Text(
            'Brightness',
            style: TextStyle(
              color: widget.palette.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          Slider(
            value: _hsv.value,
            min: 0.15,
            max: 1,
            activeColor: seed,
            onChanged: (v) {
              setState(() {
                _hsv = _hsv.withValue(v);
                _syncHexFromHsv();
              });
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _hexCtrl,
            style: TextStyle(
              color: widget.palette.textPrimary,
              fontWeight: FontWeight.w700,
            ),
            decoration: InputDecoration(
              labelText: 'HEX colour',
              hintText: '#7B61FF',
              errorText: _hexError,
              filled: true,
              fillColor: widget.palette.elevated,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: widget.palette.border),
              ),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Copy HEX',
                    icon: Icon(
                      Icons.copy_rounded,
                      size: 18,
                      color: widget.palette.textSecondary,
                    ),
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: _toHex(_hsv.toColor())),
                      );
                    },
                  ),
                  IconButton(
                    tooltip: 'Paste HEX',
                    icon: Icon(
                      Icons.paste_rounded,
                      size: 18,
                      color: widget.palette.textSecondary,
                    ),
                    onPressed: () async {
                      final data = await Clipboard.getData(
                        Clipboard.kTextPlain,
                      );
                      final text = data?.text?.trim();
                      if (text != null && text.isNotEmpty && mounted) {
                        _hexCtrl.text = text;
                        _applyHexInput(text);
                      }
                    },
                  ),
                ],
              ),
            ),
            onSubmitted: _applyHexInput,
            onChanged: (val) {
              final cleaned = val.trim().replaceFirst('#', '');
              if (cleaned.length == 6) _applyHexInput(val);
            },
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _MiniModePreview(label: 'Light', palette: lightP),
              const SizedBox(width: 8),
              _MiniModePreview(label: 'Dark', palette: darkP),
              const SizedBox(width: 8),
              _MiniModePreview(label: 'AMOLED', palette: amoledP),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: darkP.resolvedPrimary,
                foregroundColor: darkP.resolvedOnPrimary,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: const StadiumBorder(),
              ),
              onPressed: () => widget.onApply(seed),
              child: const Text(
                'Apply palette',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniModePreview extends StatelessWidget {
  const _MiniModePreview({required this.label, required this.palette});

  final String label;
  final SolariumPalette palette;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: palette.background,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.resolvedOutline, width: 0.8),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Container(
                    height: 10,
                    decoration: BoxDecoration(
                      color: palette.resolvedPrimary,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: palette.resolvedSecondary,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
