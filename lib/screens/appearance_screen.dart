import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/solarium_strings.dart';
import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import '../widgets/expressive_slider.dart';

enum _PaletteGroup { wallpaper, other }

class _PaletteSwatch {
  const _PaletteSwatch({
    required this.name,
    required this.primary,
    required this.secondary,
    required this.tertiary,
    required this.surface,
  });

  final String name;
  final Color primary;
  final Color secondary;
  final Color tertiary;
  final Color surface;
}

/// Dedicated Appearance screen with a live gallery preview, solid circular
/// palette swatches (separated by a vertical divider), Wallpaper vs. Other
/// segmented switcher, and theme mode cards (keeping Pitch Black selectable).
/// Intentionally separate from any colour-gradient picker.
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
  _PaletteGroup _group = _PaletteGroup.wallpaper;

  static const List<_PaletteSwatch> _wallpaperSwatches = <_PaletteSwatch>[
    _PaletteSwatch(
      name: 'Lavender',
      primary: Color(0xFF9C8CFF),
      secondary: Color(0xFFD6CEFF),
      tertiary: Color(0xFF6B5BC7),
      surface: Color(0xFF2A263C),
    ),
    _PaletteSwatch(
      name: 'Mist Blue',
      primary: Color(0xFF7FB3FF),
      secondary: Color(0xFFCAE1FF),
      tertiary: Color(0xFF4F82CC),
      surface: Color(0xFF222B3A),
    ),
    _PaletteSwatch(
      name: 'Sage',
      primary: Color(0xFF7BC8A4),
      secondary: Color(0xFFC8EFE0),
      tertiary: Color(0xFF4A9975),
      surface: Color(0xFF21302B),
    ),
    _PaletteSwatch(
      name: 'Warm Sand',
      primary: Color(0xFFE6BE8A),
      secondary: Color(0xFFF7E4C8),
      tertiary: Color(0xFFB58A52),
      surface: Color(0xFF332B21),
    ),
  ];

  static const List<_PaletteSwatch> _otherSwatches = <_PaletteSwatch>[
    _PaletteSwatch(
      name: 'Rose',
      primary: Color(0xFFF08CAE),
      secondary: Color(0xFFFBD1DF),
      tertiary: Color(0xFFBC5A7C),
      surface: Color(0xFF35242B),
    ),
    _PaletteSwatch(
      name: 'Sky',
      primary: Color(0xFF60A5FA),
      secondary: Color(0xFFBFDBFE),
      tertiary: Color(0xFF2E74CE),
      surface: Color(0xFF202B3B),
    ),
    _PaletteSwatch(
      name: 'Mint',
      primary: Color(0xFF34D399),
      secondary: Color(0xFFA7F3D0),
      tertiary: Color(0xFF179B6C),
      surface: Color(0xFF1D312A),
    ),
    _PaletteSwatch(
      name: 'Amber',
      primary: Color(0xFFFBBF24),
      secondary: Color(0xFFFDE68A),
      tertiary: Color(0xFFC58C0A),
      surface: Color(0xFF352E1E),
    ),
    _PaletteSwatch(
      name: 'Coral',
      primary: Color(0xFFF87171),
      secondary: Color(0xFFFECACA),
      tertiary: Color(0xFFC64444),
      surface: Color(0xFF352323),
    ),
    _PaletteSwatch(
      name: 'White',
      primary: Color(0xFFFFFFFF),
      secondary: Color(0xFFD4D4D8),
      tertiary: Color(0xFFA1A1AA),
      surface: Color(0xFF27272A),
    ),
  ];

  @override
  void initState() {
    super.initState();
    final currentHex = widget.controller.settings.accentColor.toARGB32();
    if (_otherSwatches.any((s) => s.primary.toARGB32() == currentHex)) {
      _group = _PaletteGroup.other;
    }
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

        final isDark = palette.isDark;
        final tintedBg = palette.background;
        final outerCard = palette.card;
        final innerTile = palette.elevated;
        final followSystem = settings.themeOption == AppThemeOption.system;
        final useDark = settings.themeOption == AppThemeOption.dark;

        return Scaffold(
          backgroundColor: tintedBg,
          appBar: AppBar(
            backgroundColor: tintedBg,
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
              ),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              // 1. Live gallery preview frame (flat solid tinted colours only)
              _LiveGalleryPreview(
                palette: palette,
                outerCard: outerCard,
                innerTile: innerTile,
                isPitchBlack: isDark && settings.amoledPitchBlack,
              ),
              const SizedBox(height: 20),

              // 2. Horizontal pie-chart swatch row with vertical divider
              Container(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                decoration: BoxDecoration(
                  color: outerCard,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: palette.border.withValues(alpha: 0.7),
                    width: 0.8,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      SolariumStrings.tx('Colour palette'),
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final swatch in _wallpaperSwatches)
                                  _SwatchCircle(
                                    swatch: swatch,
                                    selected:
                                        settings.accentColor.toARGB32() ==
                                        swatch.primary.toARGB32(),
                                    dimmed: _group != _PaletteGroup.wallpaper,
                                    borderColor: palette.border,
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(
                                        () => _group = _PaletteGroup.wallpaper,
                                      );
                                      ctrl.setAccentColor(swatch.primary);
                                    },
                                  ),
                                Container(
                                  width: 1,
                                  height: 36,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  color: palette.border,
                                ),
                                for (final swatch in _otherSwatches)
                                  _SwatchCircle(
                                    swatch: swatch,
                                    selected:
                                        settings.accentColor.toARGB32() ==
                                        swatch.primary.toARGB32(),
                                    dimmed: _group != _PaletteGroup.other,
                                    borderColor: palette.border,
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(
                                        () => _group = _PaletteGroup.other,
                                      );
                                      ctrl.setAccentColor(swatch.primary);
                                    },
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),

                          // 3. Wallpaper colours / Other colours segmented switcher
                          Container(
                            height: 44,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: innerTile,
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Row(
                              children: [
                                _GroupSegmentButton(
                                  label: 'Wallpaper colours',
                                  selected: _group == _PaletteGroup.wallpaper,
                                  palette: palette,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(
                                      () => _group = _PaletteGroup.wallpaper,
                                    );
                                    final currentHex = settings.accentColor
                                        .toARGB32();
                                    final inWallpaper = _wallpaperSwatches.any(
                                      (s) => s.primary.toARGB32() == currentHex,
                                    );
                                    if (!inWallpaper) {
                                      ctrl.setAccentColor(
                                        _wallpaperSwatches.first.primary,
                                      );
                                    }
                                  },
                                ),
                                _GroupSegmentButton(
                                  label: 'Other colours',
                                  selected: _group == _PaletteGroup.other,
                                  palette: palette,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(
                                      () => _group = _PaletteGroup.other,
                                    );
                                    final currentHex = settings.accentColor
                                        .toARGB32();
                                    final inOther = _otherSwatches.any(
                                      (s) => s.primary.toARGB32() == currentHex,
                                    );
                                    if (!inOther) {
                                      ctrl.setAccentColor(
                                        _otherSwatches.first.primary,
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                          if (widget.onOpenGreyPicker != null) ...[
                            const SizedBox(height: 12),
                            Divider(height: 1, color: palette.divider),
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              leading: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: innerTile,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  Icons.gradient_rounded,
                                  color: palette.accentSoftText,
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                SolariumStrings.tr('grey_colour'),
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                settings.surfaceGreyColor == null
                                    ? 'Default · Classic slate grey'
                                    : '#${settings.surfaceGreyColor!.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}',
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              trailing: Icon(
                                Icons.chevron_right_rounded,
                                color: palette.textSecondary,
                              ),
                              onTap: () =>
                                  widget.onOpenGreyPicker!(ctrl, palette),
                            ),
                          ],
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // 4. Follow System Theme & Use Dark Mode cards
              _ThemeOptionCard(
                icon: Icons.brightness_auto_rounded,
                title: 'Follow System Theme',
                subtitle: 'Match your device light or dark mode automatically',
                value: followSystem,
                palette: palette,
                cardColor: outerCard,
                iconBgColor: innerTile,
                onChanged: (enabled) {
                  HapticFeedback.selectionClick();
                  ctrl.setThemeOption(
                    enabled ? AppThemeOption.system : AppThemeOption.dark,
                  );
                },
              ),
              const SizedBox(height: 12),
              _ThemeOptionCard(
                icon: Icons.dark_mode_rounded,
                title: 'Use Dark Mode',
                subtitle: followSystem
                    ? 'Turn off Follow System Theme to toggle manually'
                    : 'Use soft tinted dark surfaces across the gallery',
                value: followSystem ? isDark : useDark,
                enabled: !followSystem,
                palette: palette,
                cardColor: outerCard,
                iconBgColor: innerTile,
                onChanged: (enabled) {
                  HapticFeedback.selectionClick();
                  ctrl.setThemeOption(
                    enabled ? AppThemeOption.dark : AppThemeOption.light,
                  );
                },
              ),
              const SizedBox(height: 18),

              // Grid Columns control exposed inside Appearance
              Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                decoration: BoxDecoration(
                  color: outerCard,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: palette.border.withValues(alpha: 0.7),
                    width: 0.8,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: innerTile,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.grid_view_rounded,
                            color: palette.accentSoftText,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                SolariumStrings.tx('Media grid column'),
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${settings.gridColumns} columns · synced with pinch-to-zoom',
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
                          color: palette.accentPill,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              ctrl.setGridColumns(settings.gridColumns - 1);
                            },
                            child: SizedBox(
                              width: 32,
                              height: 32,
                              child: Icon(
                                Icons.remove_rounded,
                                size: 18,
                                color: palette.accentPillText,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 28,
                          child: Text(
                            '${settings.gridColumns}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Material(
                          color: palette.accentPill,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              ctrl.setGridColumns(settings.gridColumns + 1);
                            },
                            child: SizedBox(
                              width: 32,
                              height: 32,
                              child: Icon(
                                Icons.add_rounded,
                                size: 18,
                                color: palette.accentPillText,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ExpressiveColumnsSlider(
                      value: settings.gridColumns,
                      min: 2,
                      max: 12,
                      palette: palette,
                      onChanged: ctrl.setGridColumns,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: outerCard,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: palette.border.withValues(alpha: 0.7),
                    width: 0.8,
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: innerTile,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.photo_library_outlined,
                            color: palette.accentSoftText,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                SolariumStrings.tx('Album grid column'),
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${ctrl.albumGridColumns} columns · synced with album grid',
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
                          color: palette.accentPill,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              ctrl.setAlbumGridColumns(
                                ctrl.albumGridColumns - 1,
                              );
                            },
                            child: SizedBox(
                              width: 32,
                              height: 32,
                              child: Icon(
                                Icons.remove_rounded,
                                size: 18,
                                color: palette.accentPillText,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 28,
                          child: Text(
                            '${ctrl.albumGridColumns}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Material(
                          color: palette.accentPill,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              ctrl.setAlbumGridColumns(
                                ctrl.albumGridColumns + 1,
                              );
                            },
                            child: SizedBox(
                              width: 32,
                              height: 32,
                              child: Icon(
                                Icons.add_rounded,
                                size: 18,
                                color: palette.accentPillText,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ExpressiveColumnsSlider(
                      value: ctrl.albumGridColumns,
                      min: 1,
                      max: 10,
                      palette: palette,
                      onChanged: ctrl.setAlbumGridColumns,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LiveGalleryPreview extends StatelessWidget {
  const _LiveGalleryPreview({
    required this.palette,
    required this.outerCard,
    required this.innerTile,
    required this.isPitchBlack,
  });

  final SolariumPalette palette;
  final Color outerCard;
  final Color innerTile;
  final bool isPitchBlack;

  @override
  Widget build(BuildContext context) {
    final screenBg = isPitchBlack ? const Color(0xFF000000) : outerCard;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: outerCard,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: palette.border.withValues(alpha: 0.75),
          width: 0.8,
        ),
      ),
      child: Center(
        child: Container(
          width: 224,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: screenBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: palette.border, width: 1.1),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    SolariumStrings.tr('albums'),
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: palette.accentPill,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.search_rounded,
                      size: 13,
                      color: palette.accentPillText,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: palette.accentPill,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      SolariumStrings.tr('all'),
                      style: TextStyle(
                        color: palette.accentPillText,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: innerTile,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      SolariumStrings.tr('photos'),
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _PreviewTile(
                      color: innerTile,
                      badgeColor: palette.accentPill,
                      iconColor: palette.accentPillText,
                      icon: Icons.photo_library_rounded,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: _PreviewTile(
                      color: innerTile,
                      badgeColor: palette.accentSoftText.withValues(
                        alpha: 0.22,
                      ),
                      iconColor: palette.accentSoftText,
                      icon: Icons.video_library_rounded,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Row(
                children: [
                  Expanded(
                    child: _PreviewTile(
                      color: innerTile,
                      badgeColor: palette.accentSoftText.withValues(
                        alpha: 0.16,
                      ),
                      iconColor: palette.accentSoftText,
                      icon: Icons.favorite_rounded,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: _PreviewTile(
                      color: innerTile,
                      badgeColor: palette.accentPill,
                      iconColor: palette.accentPillText,
                      icon: Icons.public_rounded,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: innerTile,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: palette.border.withValues(alpha: 0.6),
                    width: 0.7,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Icon(
                      Icons.folder_rounded,
                      size: 13,
                      color: palette.accentSoftText,
                    ),
                    Icon(
                      Icons.public_rounded,
                      size: 13,
                      color: palette.textSecondary,
                    ),
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 13,
                      color: palette.textSecondary,
                    ),
                    Icon(
                      Icons.settings_rounded,
                      size: 13,
                      color: palette.textSecondary,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewTile extends StatelessWidget {
  const _PreviewTile({
    required this.color,
    required this.badgeColor,
    required this.iconColor,
    required this.icon,
  });

  final Color color;
  final Color badgeColor;
  final Color iconColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 54,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: badgeColor,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Icon(icon, size: 15, color: iconColor),
      ),
    );
  }
}

class _SwatchCircle extends StatelessWidget {
  const _SwatchCircle({
    required this.swatch,
    required this.selected,
    required this.dimmed,
    required this.borderColor,
    required this.onTap,
  });

  final _PaletteSwatch swatch;
  final bool selected;
  final bool dimmed;
  final Color borderColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isLight = swatch.primary.computeLuminance() > 0.7;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedOpacity(
          opacity: dimmed && !selected ? 0.65 : 1.0,
          duration: const Duration(milliseconds: 160),
          child: Container(
            width: 44,
            height: 44,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? swatch.primary : borderColor,
                width: selected ? 2.4 : 1.0,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: const Size(38, 38),
                  painter: _PieSwatchPainter(swatch: swatch),
                ),
                if (selected)
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: isLight
                          ? const Color(0xD9FFFFFF)
                          : const Color(0xB3000000),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check_rounded,
                      size: 14,
                      color: isLight ? const Color(0xFF111114) : Colors.white,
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

class _PieSwatchPainter extends CustomPainter {
  const _PieSwatchPainter({required this.swatch});

  final _PaletteSwatch swatch;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    const sweep = 1.5707963267948966; // pi / 2
    canvas.drawArc(rect, -sweep * 2, sweep, true, Paint()..color = swatch.primary);
    canvas.drawArc(rect, -sweep, sweep, true, Paint()..color = swatch.secondary);
    canvas.drawArc(rect, 0, sweep, true, Paint()..color = swatch.tertiary);
    canvas.drawArc(rect, sweep, sweep, true, Paint()..color = swatch.surface);
  }

  @override
  bool shouldRepaint(covariant _PieSwatchPainter oldDelegate) =>
      oldDelegate.swatch.primary != swatch.primary ||
      oldDelegate.swatch.secondary != swatch.secondary ||
      oldDelegate.swatch.tertiary != swatch.tertiary ||
      oldDelegate.swatch.surface != swatch.surface;
}

class _GroupSegmentButton extends StatelessWidget {
  const _GroupSegmentButton({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final SolariumPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? palette.accentPill : Colors.transparent,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: selected ? palette.accentPillText : palette.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemeOptionCard extends StatelessWidget {
  const _ThemeOptionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.palette,
    required this.cardColor,
    required this.iconBgColor,
    required this.onChanged,
    this.enabled = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final bool enabled;
  final SolariumPalette palette;
  final Color cardColor;
  final Color iconBgColor;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: enabled ? 1.0 : 0.55,
      duration: const Duration(milliseconds: 160),
      child: Material(
        color: cardColor,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled
              ? () {
                  HapticFeedback.selectionClick();
                  onChanged(!value);
                }
              : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: palette.border.withValues(alpha: 0.7),
                width: 0.8,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: iconBgColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: palette.accentSoftText, size: 20),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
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
                const SizedBox(width: 8),
                Switch(
                  value: value,
                  onChanged: enabled
                      ? (next) {
                          HapticFeedback.selectionClick();
                          onChanged(next);
                        }
                      : null,
                  activeThumbColor: Colors.white,
                  activeTrackColor: palette.switchActiveTrack,
                  inactiveThumbColor: palette.textSecondary,
                  inactiveTrackColor: iconBgColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
