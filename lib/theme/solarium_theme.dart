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

    final Color accent = settings.materialYouDynamic
        ? Color.lerp(settings.accentColor, const Color(0xFF9E86FF), 0.35)!
        : settings.accentColor;

    final hsl = HSLColor.fromColor(accent);
    final Color deepPill = hsl
        .withLightness(isDark ? 0.36 : 0.45)
        .withSaturation(0.48)
        .toColor();
    final Color iconBox = hsl
        .withLightness(isDark ? 0.18 : 0.90)
        .withSaturation(0.45)
        .toColor();
    final Color softText = hsl
        .withLightness(isDark ? 0.77 : 0.38)
        .withSaturation(0.85)
        .toColor();
    final Color sliderActive = hsl
        .withLightness(isDark ? 0.80 : 0.56)
        .withSaturation(0.85)
        .toColor();
    final Color sliderInactive = hsl
        .withLightness(isDark ? 0.24 : 0.86)
        .withSaturation(0.35)
        .toColor();

    if (isDark) {
      final bg = settings.amoledPitchBlack
          ? const Color(0xFF000000)
          : SolariumColors.bgPrimary;
      final card = settings.amoledPitchBlack
          ? const Color(0xFF080809)
          : SolariumColors.cardSurface;
      return SolariumPalette(
        isDark: true,
        background: bg,
        card: card,
        elevated: settings.amoledPitchBlack
            ? const Color(0xFF111113)
            : SolariumColors.surfaceElevated,
        pill: settings.amoledPitchBlack
            ? const Color(0xFF0F0F11)
            : SolariumColors.pillSurface,
        divider: SolariumColors.divider,
        border: SolariumColors.pillBorder,
        accent: accent,
        accentPill: deepPill,
        accentPillText: Colors.white,
        accentIconBg: iconBox,
        accentSoftText: softText,
        textPrimary: SolariumColors.textPrimary,
        textSecondary: SolariumColors.textSecondary,
        sliderActive: sliderActive,
        sliderInactive: sliderInactive,
      );
    }

    return SolariumPalette(
      isDark: false,
      background: const Color(0xFFF6F4FC),
      card: const Color(0xFFFFFFFF),
      elevated: const Color(0xFFECE8F6),
      pill: const Color(0xFFEBE7F5),
      divider: const Color(0xFFE3DDF0),
      border: const Color(0xFFD6CEE9),
      accent: accent,
      accentPill: accent,
      accentPillText: Colors.white,
      accentIconBg: iconBox,
      accentSoftText: softText,
      textPrimary: const Color(0xFF14111C),
      textSecondary: const Color(0xFF635D74),
      sliderActive: sliderActive,
      sliderInactive: sliderInactive,
    );
  }
}

class SolariumTheme {
  static String? fontFamilyFor(String appFont) {
    return switch (appFont) {
      final value when value.startsWith('Custom:') => 'SolariumUploadedFont',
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

    final generatedScheme = ColorScheme.fromSeed(
      seedColor: palette.accent,
      brightness: palette.isDark ? Brightness.dark : Brightness.light,
      surface: palette.background,
      primary: palette.accent,
    );
    final scheme = palette.isDark
        ? generatedScheme.copyWith(
            surface: palette.background,
            surfaceDim: settings.amoledPitchBlack
                ? Colors.black
                : const Color(0xFF0B0B0D),
            surfaceBright: settings.amoledPitchBlack
                ? const Color(0xFF16161A)
                : const Color(0xFF26262E),
            surfaceContainerLowest: settings.amoledPitchBlack
                ? Colors.black
                : const Color(0xFF070709),
            surfaceContainerLow: settings.amoledPitchBlack
                ? const Color(0xFF050506)
                : const Color(0xFF111114),
            surfaceContainer: settings.amoledPitchBlack
                ? const Color(0xFF080809)
                : const Color(0xFF16161A),
            surfaceContainerHigh: settings.amoledPitchBlack
                ? const Color(0xFF0F0F11)
                : const Color(0xFF1E1E24),
            surfaceContainerHighest: settings.amoledPitchBlack
                ? const Color(0xFF151518)
                : const Color(0xFF26262E),
            surfaceTint: Colors.transparent,
          )
        : generatedScheme;

    return base.copyWith(
      scaffoldBackgroundColor: palette.background,
      canvasColor: palette.background,
      cardColor: palette.card,
      colorScheme: scheme,
      cardTheme: CardThemeData(surfaceTintColor: Colors.transparent),
      appBarTheme: const AppBarTheme(surfaceTintColor: Colors.transparent),
      textTheme: appTextTheme,
      primaryTextTheme: appTextTheme,
      snackBarTheme: SnackBarThemeData(
        backgroundColor: palette.elevated,
        contentTextStyle: TextStyle(
          color: palette.textPrimary,
          fontWeight: FontWeight.w600,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: palette.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.card,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.background,
        surfaceTintColor: Colors.transparent,
      ),
    );
  }
}
