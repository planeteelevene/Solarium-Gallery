import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';

class SolariumColors {
  static const Color bgPrimary = Color(0xFF000000);
  static const Color bgSecondary = Color(0xFF101010);
  static const Color cardSurface = Color(0xFF161616);
  static const Color surfaceElevated = Color(0xFF242424);
  static const Color pillSurface = Color(0xFF222222);
  static const Color pillBorder = Color(0xFF2E2E2E);
  static const Color divider = Color(0xFF262626);
  static const Color accent = Color(0xFF7B61FF);
  static const Color accentSoft = Color(0xFF6E56CF);
  static const Color accentPillBg = Color(0xFF4F3C8E);
  static const Color accentIconBox = Color(0xFF271F40);
  static const Color accentLavender = Color(0xFFB5A4FF);
  static const Color sectionLabel = Color(0xFFA08DF5);
  static const Color textPrimary = Color(0xFFE4E4E4);
  static const Color textSecondary = Color(0xFF949494);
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
    this.surface,
    this.surfaceVariant,
    this.primary,
    this.onPrimary,
    this.secondary,
    this.onSecondary,
    this.outline,
    this.error = const Color(0xFFF2B8B5),
    this.onError = const Color(0xFF601410),
    this.textTertiary,
    this.contrastOption = AppContrastOption.normal,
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

  final Color? surface;
  final Color? surfaceVariant;
  final Color? primary;
  final Color? onPrimary;
  final Color? secondary;
  final Color? onSecondary;
  final Color? outline;
  final Color error;
  final Color onError;
  final Color? textTertiary;
  final AppContrastOption contrastOption;

  Color get resolvedSurface => surface ?? card;
  Color get resolvedSurfaceVariant => surfaceVariant ?? elevated;
  Color get resolvedPrimary => primary ?? accentPill;
  Color get resolvedOnPrimary => onPrimary ?? accentPillText;
  Color get resolvedSecondary => secondary ?? accentSoftText;
  Color get resolvedOnSecondary =>
      onSecondary ?? (isDark ? const Color(0xFF141418) : Colors.white);
  Color get resolvedOutline => outline ?? border;
  Color get resolvedTextTertiary =>
      textTertiary ?? textSecondary.withValues(alpha: 0.78);

  /// Generates a complete, balanced set of semantic tokens from any seed
  /// colour across Light, Dark, AMOLED, and Contrast levels.
  factory SolariumPalette.fromSeed(
    Color seedColor, {
    required bool isDark,
    bool amoled = false,
    AppContrastOption contrast = AppContrastOption.normal,
    Color? surfaceGreyColor,
  }) {
    final hsl = HSLColor.fromColor(seedColor);
    final bool isWhiteAccent = hsl.lightness >= 0.90 && hsl.saturation <= 0.15;
    final double contrastBoost = switch (contrast) {
      AppContrastOption.normal => 0.0,
      AppContrastOption.medium => 0.08,
      AppContrastOption.high => 0.18,
    };

    final Color effectiveSeed = isWhiteAccent
        ? (isDark ? const Color(0xFFE4E4E7) : const Color(0xFF27272A))
        : seedColor;
    final double primaryLightness = isDark
        ? (0.38 + contrastBoost * 0.45).clamp(0.32, 0.56)
        : (0.44 - contrastBoost * 0.55).clamp(0.24, 0.48);
    final Color deepPill = isWhiteAccent
        ? (isDark ? const Color(0xFFE4E4E7) : const Color(0xFF18181B))
        : hsl.withLightness(primaryLightness).toColor();
    final Color pillText = deepPill.computeLuminance() > 0.55
        ? const Color(0xFF0E0E11)
        : Colors.white;
    // Strict hue isolation: keep secondary strictly in the same hue family
    // as the seed so Blue stays Blue and Purple stays Purple (zero cross-bleed).
    final Color secondaryColor = isWhiteAccent
        ? (isDark ? const Color(0xFFD4D4D8) : const Color(0xFF3F3F46))
        : HSLColor.fromAHSL(
            1.0,
            hsl.hue,
            (hsl.saturation * 0.62).clamp(0.10, 0.68),
            isDark ? (0.76 + contrastBoost * 0.3).clamp(0.72, 0.90) : 0.38,
          ).toColor();
    final Color onSecondaryColor = secondaryColor.computeLuminance() > 0.55
        ? const Color(0xFF111114)
        : Colors.white;
    final Color iconBox = isWhiteAccent
        ? (isDark ? const Color(0xFF27272A) : const Color(0xFFE4E4E7))
        : hsl.withLightness(isDark ? 0.18 : 0.90).toColor();
    final Color softText = isWhiteAccent
        ? (isDark ? const Color(0xFFE4E4E7) : const Color(0xFF27272A))
        : hsl
              .withLightness(
                isDark
                    ? (0.78 + contrastBoost * 0.4).clamp(0.76, 0.92)
                    : (0.38 - contrastBoost * 0.5).clamp(0.22, 0.40),
              )
              .toColor();
    final Color sliderActive = isWhiteAccent
        ? (isDark ? const Color(0xFFE4E4E7) : const Color(0xFF27272A))
        : hsl.withLightness(isDark ? 0.78 : 0.48).toColor();
    final Color sliderInactive = isWhiteAccent
        ? (isDark ? const Color(0xFF333338) : const Color(0xFFD9D9DE))
        : hsl.withLightness(isDark ? 0.24 : 0.86).toColor();

    final Color? customGrey = surfaceGreyColor;
    if (isDark) {
      // Layer B: compute neutral/tinted gray container steps first (preserving
      // Material You grayness regardless of AMOLED mode).
      final tintStrength = isWhiteAccent ? 0.0 : 0.08;
      final baseBg = customGrey != null
          ? Color.lerp(const Color(0xFF0E0E11), customGrey, 0.22)!
          : Color.lerp(
              const Color(0xFF101014),
              effectiveSeed,
              isWhiteAccent ? 0.0 : 0.06,
            )!;
      final card = customGrey != null
          ? Color.lerp(const Color(0xFF1A1A1F), customGrey, 0.30)!
          : Color.lerp(
              const Color(0xFF1A1A20),
              effectiveSeed,
              isWhiteAccent ? 0.0 : 0.08,
            )!;
      final elevated = customGrey != null
          ? Color.lerp(card, Colors.white, 0.08 + contrastBoost * 0.22)!
          : Color.lerp(
              const Color(0xFF25252D),
              effectiveSeed,
              isWhiteAccent ? 0.0 : 0.09,
            )!;
      final pill = customGrey != null
          ? Color.lerp(card, Colors.white, 0.06 + contrastBoost * 0.18)!
          : Color.lerp(
              const Color(0xFF222229),
              effectiveSeed,
              isWhiteAccent ? 0.0 : tintStrength,
            )!;
      // Layer C: AMOLED overrides ONLY the outer canvas/background to #000000
      // while keeping the tinted neutral/gray card & container steps intact.
      final bg = amoled ? const Color(0xFF000000) : baseBg;
      final outlineAlphaBoost = contrastBoost * 0.7;
      final divider = Color.lerp(
        Color.lerp(SolariumColors.divider, effectiveSeed, isWhiteAccent ? 0.0 : 0.09)!,
        Colors.white,
        outlineAlphaBoost * 0.65,
      )!;
      final border = Color.lerp(
        Color.lerp(SolariumColors.pillBorder, effectiveSeed, isWhiteAccent ? 0.0 : 0.14)!,
        Colors.white,
        outlineAlphaBoost,
      )!;
      final textPrimary = contrast == AppContrastOption.high
          ? const Color(0xFFFFFFFF)
          : SolariumColors.textPrimary;
      final textSecondary = switch (contrast) {
        AppContrastOption.normal => SolariumColors.textSecondary,
        AppContrastOption.medium => const Color(0xFFB4B4BC),
        AppContrastOption.high => const Color(0xFFD9D9E0),
      };
      return SolariumPalette(
        isDark: true,
        background: bg,
        card: card,
        elevated: elevated,
        pill: pill,
        divider: divider,
        border: border,
        accent: effectiveSeed,
        accentPill: deepPill,
        accentPillText: pillText,
        accentIconBg: iconBox,
        accentSoftText: softText,
        textPrimary: textPrimary,
        textSecondary: textSecondary,
        sliderActive: sliderActive,
        sliderInactive: sliderInactive,
        surface: card,
        surfaceVariant: elevated,
        primary: deepPill,
        onPrimary: pillText,
        secondary: secondaryColor,
        onSecondary: onSecondaryColor,
        outline: border,
        error: const Color(0xFFFF8A80),
        onError: const Color(0xFF4E0E0A),
        textTertiary: textSecondary.withValues(alpha: 0.72),
        contrastOption: contrast,
      );
    }

    // Pure white canvas with soft, neutral light-grey cards and crisp contrast.
    const baseLightBg = Color(0xFFFFFFFF);
    const baseLightCard = Color(0xFFF4F4F6);
    const baseLightElevated = Color(0xFFECECEF);
    const baseLightPill = Color(0xFFF0F0F3);
    final lightBg = baseLightBg;
    final lightCard = customGrey != null
        ? Color.lerp(baseLightCard, customGrey, 0.08)!
        : baseLightCard;
    final lightElevated = customGrey != null
        ? Color.lerp(baseLightElevated, customGrey, 0.08)!
        : baseLightElevated;
    final lightPill = customGrey != null
        ? Color.lerp(baseLightPill, customGrey, 0.08)!
        : baseLightPill;
    const lightBorderBase = Color(0xFFDDDDE2);
    final lightBorder = Color.lerp(
      lightBorderBase,
      const Color(0xFF111113),
      contrastBoost * 0.85,
    )!;
    final lightDivider = Color.lerp(
      const Color(0xFFE4E4E8),
      const Color(0xFF111113),
      contrastBoost * 0.5,
    )!;
    final lightTextPrimary = contrast == AppContrastOption.high
        ? const Color(0xFF000000)
        : const Color(0xFF111113);
    final lightTextSecondary = switch (contrast) {
      AppContrastOption.normal => const Color(0xFF55555E),
      AppContrastOption.medium => const Color(0xFF3A3A42),
      AppContrastOption.high => const Color(0xFF202026),
    };
    return SolariumPalette(
      isDark: false,
      background: lightBg,
      card: lightCard,
      elevated: lightElevated,
      pill: lightPill,
      divider: lightDivider,
      border: lightBorder,
      accent: effectiveSeed,
      accentPill: deepPill,
      accentPillText: pillText,
      accentIconBg: iconBox,
      accentSoftText: softText,
      textPrimary: lightTextPrimary,
      textSecondary: lightTextSecondary,
      sliderActive: sliderActive,
      sliderInactive: sliderInactive,
      surface: lightCard,
      surfaceVariant: lightElevated,
      primary: deepPill,
      onPrimary: pillText,
      secondary: secondaryColor,
      onSecondary: onSecondaryColor,
      outline: lightBorder,
      error: const Color(0xFFB3261E),
      onError: Colors.white,
      textTertiary: lightTextSecondary.withValues(alpha: 0.74),
      contrastOption: contrast,
    );
  }

  factory SolariumPalette.fromSettings(
    AppSettings settings,
    Brightness platformBrightness,
  ) {
    // Layer A: Resolve palette source independently (Material You -> Custom HEX -> Preset).
    final bool isAmoled = settings.themeOption == AppThemeOption.amoled;
    final bool isDark = switch (settings.themeOption) {
      AppThemeOption.dark => true,
      AppThemeOption.amoled => true,
      AppThemeOption.light => false,
      AppThemeOption.system => platformBrightness == Brightness.dark,
    };
    final bool applyMuted = settings.colorFidelity == AppColorFidelity.muted;
    final Color rawSeed;
    final useMaterialYou =
        settings.paletteSource == AppPaletteSource.materialYou ||
        settings.materialYouDynamic;
    if (useMaterialYou) {
      final Color variantSeed = switch (settings.materialYouVariant) {
        'neutral_slate' => const Color(0xFF848D99),
        'muted_sage' => const Color(0xFF7D9186),
        'sand_stone' => const Color(0xFF968B7D),
        'cool_steel' => const Color(0xFF788B9B),
        'custom_hex' =>
          settings.materialYouCustomSeed ??
              settings.customSpectrumColor ??
              const Color(0xFF8A8499),
        'wallpaper' => settings.dynamicSeedColor ?? const Color(0xFF8A8499),
        _ => const Color(0xFF8A8499), // Gray-Purple Tonal (default)
      };
      rawSeed = variantSeed;
    } else if (settings.paletteSource == AppPaletteSource.customHex &&
        settings.customSpectrumColor != null) {
      rawSeed = settings.customSpectrumColor!;
    } else {
      rawSeed = settings.customSpectrumColor ?? settings.accentColor;
    }
    // Preserve exact chosen hue & saturation in Exact / Vivid mode; only apply
    // low-saturation tonal muting when the user explicitly chooses Muted / Tonal.
    final Color seed;
    if (applyMuted) {
      final sHsl = HSLColor.fromColor(rawSeed);
      seed = sHsl
          .withSaturation((sHsl.saturation * 0.52).clamp(0.10, 0.36))
          .toColor();
    } else {
      seed = rawSeed;
    }
    // Layer B & C: luminance, contrast, and AMOLED outer-canvas override.
    return SolariumPalette.fromSeed(
      seed,
      isDark: isDark,
      amoled: isAmoled,
      contrast: settings.contrastOption,
      surfaceGreyColor: settings.surfaceGreyColor,
    );
  }
}

extension SolariumMenuSurface on SolariumPalette {
  Color get menuSurface => card;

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

    final displayFontFamily = fontFamilyFor(
      settings.displayFont ?? settings.appFont,
    );
    final bodyFontFamily = fontFamilyFor(
      settings.bodyFont ?? settings.appFont,
    );
    final appFontFamily = bodyFontFamily ?? displayFontFamily;
    final baseBodyTheme = base.textTheme.apply(
      fontFamily: bodyFontFamily,
      bodyColor: palette.textPrimary,
      displayColor: palette.textPrimary,
    );
    final appTextTheme = baseBodyTheme.copyWith(
      displayLarge: baseBodyTheme.displayLarge?.copyWith(
        fontFamily: displayFontFamily,
      ),
      displayMedium: baseBodyTheme.displayMedium?.copyWith(
        fontFamily: displayFontFamily,
      ),
      displaySmall: baseBodyTheme.displaySmall?.copyWith(
        fontFamily: displayFontFamily,
      ),
      headlineLarge: baseBodyTheme.headlineLarge?.copyWith(
        fontFamily: displayFontFamily,
      ),
      headlineMedium: baseBodyTheme.headlineMedium?.copyWith(
        fontFamily: displayFontFamily,
      ),
      headlineSmall: baseBodyTheme.headlineSmall?.copyWith(
        fontFamily: displayFontFamily,
      ),
      titleLarge: baseBodyTheme.titleLarge?.copyWith(
        fontFamily: displayFontFamily,
      ),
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
    final scheme = (palette.isDark && settings.themeOption == AppThemeOption.amoled)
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
    final menuScheme = scheme.copyWith(
      surfaceContainerLow: palette.card,
      surfaceContainer: palette.elevated,
      surfaceContainerHigh: menuColor,
      surfaceContainerHighest: palette.elevated,
    );

    return base.copyWith(
      popupMenuTheme: PopupMenuThemeData(
        color: menuColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: palette.border, width: 0.7),
        ),
      ),
      scaffoldBackgroundColor: palette.background,
      canvasColor: palette.background,
      cardColor: palette.card,
      colorScheme: menuScheme,
      cardTheme: CardThemeData(
        color: palette.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      ),
      appBarTheme: const AppBarTheme(
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      textTheme: appTextTheme,
      primaryTextTheme: appTextTheme,
      snackBarTheme: SnackBarThemeData(
        backgroundColor: palette.elevated,
        elevation: 0,
        contentTextStyle: TextStyle(
          color: palette.textPrimary,
          fontFamily: appFontFamily,
          fontWeight: FontWeight.w600,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: menuColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: menuColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.background,
        surfaceTintColor: Colors.transparent,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _MatteSlideFadeTransitionsBuilder(),
          TargetPlatform.iOS: _MatteSlideFadeTransitionsBuilder(),
          TargetPlatform.macOS: _MatteSlideFadeTransitionsBuilder(),
          TargetPlatform.linux: _MatteSlideFadeTransitionsBuilder(),
          TargetPlatform.windows: _MatteSlideFadeTransitionsBuilder(),
          TargetPlatform.fuchsia: _MatteSlideFadeTransitionsBuilder(),
        },
      ),
    );
  }
}

/// Matte, tear-free route transition replacing Android's raster-zoom snapshot
/// builder so pages slide and fade cleanly without flashes or mid-transition
/// cracks on custom shapes, gears, or fonts.
class _MatteSlideFadeTransitionsBuilder extends PageTransitionsBuilder {
  const _MatteSlideFadeTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0.035, 0.0),
        end: Offset.zero,
      ).animate(curved),
      child: FadeTransition(opacity: curved, child: child),
    );
  }
}
