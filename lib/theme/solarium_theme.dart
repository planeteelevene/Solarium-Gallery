import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';

class SolariumColors {
  static const Color bgPrimary = Color(0xFF000000);
  static const Color bgSecondary = Color(0xFF111114);
  static const Color cardSurface = Color(0xFF1E1E24);
  static const Color surfaceElevated = Color(0xFF26262E);
  static const Color pillSurface = Color(0xFF16161A);
  static const Color pillBorder = Color(0xFF303039);
  static const Color divider = Color(0xFF24242B);
  static const Color accent = Color(0xFF7B61FF);
  static const Color accentSoft = Color(0xFF6E56CF);
  static const Color accentPillBg = Color(0xFF4F3C8E);
  static const Color accentIconBox = Color(0xFF271F40);
  static const Color accentLavender = Color(0xFFB5A4FF);
  static const Color sectionLabel = Color(0xFFA08DF5);
  static const Color textPrimary = Color(0xFFF5F3FA);
  static const Color textSecondary = Color(0xFF9C96AD);
  static const Color logoRed = Color(0xFFEA3C38);
}

class SolariumPalette {
  const SolariumPalette({
    required this.isDark,
    required this.background,
    required this.card,
    required this.elevated,
    required this.pill,
    required this.divider,
    required this.border,
    required this.accent,
    required this.accentPill,
    required this.accentPillText,
    required this.accentIconBg,
    required this.accentSoftText,
    required this.textPrimary,
    required this.textSecondary,
    required this.sliderActive,
    required this.sliderInactive,
  });

  final bool isDark;
  final Color background;
  final Color card;
  final Color elevated;
  final Color pill;
  final Color divider;
  final Color border;
  final Color accent;
  final Color accentPill;
  final Color accentPillText;
  final Color accentIconBg;
  final Color accentSoftText;
  final Color textPrimary;
  final Color textSecondary;
  final Color sliderActive;
  final Color sliderInactive;

  factory SolariumPalette.fromSettings(
    AppSettings settings,
    Brightness platformBrightness,
  ) {
    final bool isDark = switch (settings.themeOption) {
      AppThemeOption.dark => true,
      AppThemeOption.light => false,
      AppThemeOption.system => platformBrightness == Brightness.dark,
    };

    final Color accent = settings.accentColor;

    final hsl = HSLColor.fromColor(accent);
    final bool isWhiteAccent = hsl.lightness >= 0.90 && hsl.saturation <= 0.15;
    final Color deepPill = isWhiteAccent
        ? (isDark ? const Color(0xFFE4E4E7) : const Color(0xFF27272A))
        : hsl.withLightness(isDark ? 0.36 : 0.45).toColor();
    final Color pillText = isWhiteAccent
        ? (isDark ? const Color(0xFF111114) : Colors.white)
        : (deepPill.computeLuminance() > 0.6
              ? const Color(0xFF111114)
              : Colors.white);
    final Color iconBox = isWhiteAccent
        ? (isDark ? const Color(0xFF27272A) : const Color(0xFFE4E4E7))
        : hsl.withLightness(isDark ? 0.18 : 0.90).toColor();
    final Color softText = isWhiteAccent
        ? (isDark ? const Color(0xFFD4D4D8) : const Color(0xFF27272A))
        : hsl.withLightness(isDark ? 0.77 : 0.38).toColor();
    final Color sliderActive = isWhiteAccent
        ? (isDark ? const Color(0xFFE4E4E7) : const Color(0xFF27272A))
        : hsl.withLightness(isDark ? 0.80 : 0.56).toColor();
    final Color sliderInactive = isWhiteAccent
        ? (isDark ? const Color(0xFF333338) : const Color(0xFFD9D9DE))
        : hsl.withLightness(isDark ? 0.24 : 0.86).toColor();

    final Color? customGrey = settings.surfaceGreyColor;
    if (isDark) {
      final bg = settings.amoledPitchBlack
          ? const Color(0xFF000000)
          : SolariumColors.bgPrimary;
      final baseCard =
          customGrey ??
          (isWhiteAccent
              ? const Color(0xFF18181B)
              : SolariumColors.cardSurface);
      final card = settings.amoledPitchBlack
          ? (customGrey != null
                ? Color.lerp(const Color(0xFF080809), customGrey, 0.35)!
                : const Color(0xFF080809))
          : baseCard;
      final elevated = customGrey != null
          ? Color.lerp(card, Colors.white, 0.08)!
          : (settings.amoledPitchBlack
                ? const Color(0xFF111113)
                : (isWhiteAccent
                      ? const Color(0xFF222226)
                      : SolariumColors.surfaceElevated));
      final pill = customGrey != null
          ? Color.lerp(card, Colors.black, 0.22)!
          : (settings.amoledPitchBlack
                ? const Color(0xFF0F0F11)
                : (isWhiteAccent
                      ? const Color(0xFF141416)
                      : SolariumColors.pillSurface));
      final divider = customGrey != null
          ? Color.lerp(card, Colors.white, 0.10)!
          : (isWhiteAccent
                ? const Color(0xFF26262A)
                : SolariumColors.divider);
      final border = customGrey != null
          ? Color.lerp(card, Colors.white, 0.16)!
          : (isWhiteAccent
                ? const Color(0xFF323237)
                : SolariumColors.pillBorder);
      return SolariumPalette(
        isDark: true,
        background: bg,
        card: card,
        elevated: elevated,
        pill: pill,
        divider: divider,
        border: border,
        accent: isWhiteAccent ? const Color(0xFFE4E4E7) : accent,
        accentPill: deepPill,
        accentPillText: pillText,
        accentIconBg: iconBox,
        accentSoftText: softText,
        textPrimary: isWhiteAccent
            ? const Color(0xFFFFFFFF)
            : SolariumColors.textPrimary,
        textSecondary: isWhiteAccent
            ? const Color(0xFFA1A1AA)
            : SolariumColors.textSecondary,
        sliderActive: sliderActive,
        sliderInactive: sliderInactive,
      );
    }

    final baseLightBg = isWhiteAccent
        ? const Color(0xFFF5F5F7)
        : const Color(0xFFF6F4FC);
    final baseLightElevated = isWhiteAccent
        ? const Color(0xFFECECEF)
        : const Color(0xFFECE8F6);
    final baseLightPill = isWhiteAccent
        ? const Color(0xFFEAEAEF)
        : const Color(0xFFEBE7F5);
    final lightBg = customGrey != null
        ? Color.lerp(baseLightBg, customGrey, 0.14)!
        : baseLightBg;
    final lightCard = customGrey != null
        ? Color.lerp(const Color(0xFFFFFFFF), customGrey, 0.12)!
        : const Color(0xFFFFFFFF);
    final lightElevated = customGrey != null
        ? Color.lerp(baseLightElevated, customGrey, 0.22)!
        : baseLightElevated;
    final lightPill = customGrey != null
        ? Color.lerp(baseLightPill, customGrey, 0.20)!
        : baseLightPill;
    final effectiveLightAccent = isWhiteAccent
        ? const Color(0xFF141416)
        : accent;
    return SolariumPalette(
      isDark: false,
      background: lightBg,
      card: lightCard,
      elevated: lightElevated,
      pill: lightPill,
      divider: isWhiteAccent
          ? const Color(0xFFE0E0E5)
          : const Color(0xFFE3DDF0),
      border: isWhiteAccent
          ? const Color(0xFFD1D1D8)
          : const Color(0xFFD6CEE9),
      accent: effectiveLightAccent,
      accentPill: deepPill,
      accentPillText: pillText,
      accentIconBg: iconBox,
      accentSoftText: softText,
      textPrimary: isWhiteAccent
          ? const Color(0xFF111114)
          : const Color(0xFF14111C),
      textSecondary: isWhiteAccent
          ? const Color(0xFF63636B)
          : const Color(0xFF635D74),
      sliderActive: sliderActive,
      sliderInactive: sliderInactive,
    );
  }
}

extension SolariumMenuSurface on SolariumPalette {
  Color get menuSurface => isDark ? const Color(0xFF1B1B1E) : card;

  Color get switchActiveTrack {
    final hsl = HSLColor.fromColor(sliderActive);
    if (hsl.saturation <= 0.12) {
      return isDark ? const Color(0xFF52525B) : const Color(0xFF3F3F46);
    }
    return sliderActive;
  }
}

class SolariumTheme {
  static String? fontFamilyFor(String appFont) {
    if (appFont.startsWith('Custom:')) {
      final name = appFont.substring('Custom:'.length).trim();
      return name.isEmpty ? 'SolariumUploadedFont' : 'SolariumCustom_$name';
    }
    return switch (appFont) {
      'Monospace' => 'monospace',
      'System Default' => null,
      _ => null,
    };
  }

  static double letterSpacingAdjustment(String appFont) {
    return switch (appFont) {
      'Qilka Bold' => -0.2,
      'Plus Jakarta Sans' => -0.1,
      'Inter' => 0.0,
      'Monospace' => -0.4,
      _ => 0.0,
    };
  }

  static ThemeData buildTheme(
    AppSettings settings,
    Brightness platformBrightness,
  ) {
    final palette = SolariumPalette.fromSettings(settings, platformBrightness);
    final base = palette.isDark ? ThemeData.dark() : ThemeData.light();

    final appFontFamily = fontFamilyFor(settings.appFont);
    final appTextTheme = base.textTheme.apply(
      fontFamily: appFontFamily,
      bodyColor: palette.textPrimary,
      displayColor: palette.textPrimary,
    );

    final accentHsl = HSLColor.fromColor(settings.accentColor);
    final isWhiteAccent =
        accentHsl.lightness >= 0.90 && accentHsl.saturation <= 0.15;
    final generatedScheme = ColorScheme.fromSeed(
      seedColor: palette.accent,
      brightness: palette.isDark ? Brightness.dark : Brightness.light,
      dynamicSchemeVariant: isWhiteAccent
          ? DynamicSchemeVariant.monochrome
          : DynamicSchemeVariant.tonalSpot,
      surface: palette.background,
      primary: palette.accent,
    );
    final schemeBase = isWhiteAccent
        ? generatedScheme.copyWith(
            primary: palette.isDark ? Colors.white : const Color(0xFF141416),
            onPrimary: palette.isDark ? const Color(0xFF111114) : Colors.white,
            primaryContainer: palette.isDark
                ? const Color(0xFF2C2C31)
                : const Color(0xFFE4E4E9),
            onPrimaryContainer: palette.isDark
                ? Colors.white
                : const Color(0xFF111114),
            secondary: palette.isDark
                ? const Color(0xFFD4D4D8)
                : const Color(0xFF3F3F46),
            onSecondary:
                palette.isDark ? const Color(0xFF111114) : Colors.white,
            secondaryContainer: palette.isDark
                ? const Color(0xFF26262A)
                : const Color(0xFFEAEAEF),
            onSecondaryContainer: palette.isDark
                ? Colors.white
                : const Color(0xFF111114),
          )
        : generatedScheme.copyWith(
            primary: palette.accentPill,
            onPrimary: palette.accentPillText,
          );
    final scheme = (palette.isDark && settings.amoledPitchBlack)
        ? schemeBase.copyWith(
            surface: palette.background,
            surfaceDim: Colors.black,
            surfaceBright: const Color(0xFF16161A),
            surfaceContainerLowest: Colors.black,
            surfaceContainerLow: const Color(0xFF050506),
            surfaceContainer: const Color(0xFF080809),
            surfaceContainerHigh: const Color(0xFF0F0F11),
            surfaceContainerHighest: const Color(0xFF151518),
            surfaceTint: Colors.transparent,
          )
        : schemeBase.copyWith(
            surface: palette.isDark
                ? palette.background
                : schemeBase.surface,
            surfaceTint: Colors.transparent,
          );

    final menuColor = palette.menuSurface;
    final menuScheme = palette.isDark
        ? scheme.copyWith(surfaceContainerHigh: menuColor)
        : scheme;

    return base.copyWith(
      popupMenuTheme: PopupMenuThemeData(
        color: menuColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      scaffoldBackgroundColor: palette.background,
      canvasColor: palette.background,
      cardColor: palette.card,
      colorScheme: menuScheme,
      cardTheme: CardThemeData(surfaceTintColor: Colors.transparent),
      appBarTheme: const AppBarTheme(surfaceTintColor: Colors.transparent),
      textTheme: appTextTheme,
      primaryTextTheme: appTextTheme,
      snackBarTheme: SnackBarThemeData(
        backgroundColor: palette.elevated,
        contentTextStyle: TextStyle(
          color: palette.textPrimary,
          fontFamily: appFontFamily,
          fontWeight: FontWeight.w600,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: palette.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: menuColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: menuColor,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.background,
        surfaceTintColor: Colors.transparent,
      ),
    );
  }
}
