import 'package:flutter/material.dart';

import 'appearance_preferences.dart';

class VentioTheme {
  VentioTheme._();

  static const primary = Color(0xFF2563EB);
  static const cyan = Color(0xFF00B8FF);
  static const violet = Color(0xFF7B3FF2);
  static const dark = Color(0xFF0D1117);

  static const _accents = <String, ({Color light, Color dark})>{
    'blue': (light: Color(0xFF2563EB), dark: Color(0xFF93C5FD)),
    'teal': (light: Color(0xFF0F766E), dark: Color(0xFF5EEAD4)),
    'violet': (light: Color(0xFF6D28D9), dark: Color(0xFFC4B5FD)),
    'orange': (light: Color(0xFFC2410C), dark: Color(0xFFFDBA74)),
  };

  static ThemeData light() => fromPreferences(AppearancePreferences.defaults);

  static ThemeData darkMode() => fromPreferences(
    AppearancePreferences.defaults,
    brightness: Brightness.dark,
  );

  static ThemeData fromPreferences(
    AppearancePreferences preferences, {
    Brightness brightness = Brightness.light,
  }) {
    preferences.validate();
    if (!hasAccessibleAccentContrast(preferences.accent)) {
      throw ArgumentError.value(preferences.accent, 'accent');
    }
    return _build(brightness, preferences);
  }

  static bool hasAccessibleAccentContrast(String token) {
    final accent = _accents[token];
    if (accent == null) return false;
    return contrastRatio(accent.light, Colors.white) >= 4.5 &&
        contrastRatio(accent.dark, dark) >= 4.5;
  }

  static double contrastRatio(Color first, Color second) {
    final firstLuminance = first.computeLuminance();
    final secondLuminance = second.computeLuminance();
    final lighter = firstLuminance > secondLuminance
        ? firstLuminance
        : secondLuminance;
    final darker = firstLuminance > secondLuminance
        ? secondLuminance
        : firstLuminance;
    return (lighter + 0.05) / (darker + 0.05);
  }

  static ThemeData _build(
    Brightness brightness,
    AppearancePreferences preferences,
  ) {
    final isDark = brightness == Brightness.dark;
    final accent = _accents[preferences.accent]!;
    final selectedPrimary = isDark ? accent.dark : accent.light;
    final foreground = isDark ? dark : Colors.white;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: selectedPrimary,
          brightness: brightness,
          primary: selectedPrimary,
          onPrimary: foreground,
          surface: isDark ? dark : Colors.white,
        ).copyWith(
          primaryContainer: isDark
              ? const Color(0xFF17345D)
              : const Color(0xFFE8F1FF),
          onPrimaryContainer: isDark
              ? const Color(0xFFBFD9FF)
              : const Color(0xFF1847A7),
          tertiaryContainer: isDark
              ? const Color(0xFF123E32)
              : const Color(0xFFE5F5EB),
          onTertiaryContainer: isDark
              ? const Color(0xFF9EE6C7)
              : const Color(0xFF17613F),
          outlineVariant: isDark
              ? const Color(0xFF303D4B)
              : const Color(0xFFDEE5EE),
        );
    final border = BorderSide(color: scheme.outlineVariant);
    final radius = preferences.componentStyle == 'soft' ? 16.0 : 10.0;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
    );
    final theme = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: isDark ? dark : const Color(0xFFF4F7FB),
      dividerColor: scheme.outlineVariant,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 18 * preferences.textScale,
          fontWeight: FontWeight.w600,
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius + 2),
          side: border,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          // Compact density removes eight logical pixels from the button
          // constraints. Compensate so the control remains usable at 48px.
          minimumSize: Size(64, preferences.density == 'compact' ? 56 : 48),
          shape: shape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: Size(64, preferences.density == 'compact' ? 56 : 48),
          shape: shape,
          side: border,
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(radius)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: scheme.outline),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: border,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
    );
    return theme.copyWith(
      textTheme: _scaleTextTheme(theme.textTheme, preferences.textScale),
      visualDensity: preferences.visualDensity,
    );
  }

  static TextTheme _scaleTextTheme(TextTheme theme, double scale) {
    TextStyle? scaled(TextStyle? style, double baseSize) =>
        style?.copyWith(fontSize: (style.fontSize ?? baseSize) * scale);

    return TextTheme(
      displayLarge: scaled(theme.displayLarge, 57),
      displayMedium: scaled(theme.displayMedium, 45),
      displaySmall: scaled(theme.displaySmall, 36),
      headlineLarge: scaled(theme.headlineLarge, 32),
      headlineMedium: scaled(theme.headlineMedium, 28),
      headlineSmall: scaled(theme.headlineSmall, 24),
      titleLarge: scaled(theme.titleLarge, 22),
      titleMedium: scaled(theme.titleMedium, 16),
      titleSmall: scaled(theme.titleSmall, 14),
      bodyLarge: scaled(theme.bodyLarge, 16),
      bodyMedium: scaled(theme.bodyMedium, 14),
      bodySmall: scaled(theme.bodySmall, 12),
      labelLarge: scaled(theme.labelLarge, 14),
      labelMedium: scaled(theme.labelMedium, 12),
      labelSmall: scaled(theme.labelSmall, 11),
    );
  }
}
