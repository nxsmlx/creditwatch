import 'package:flutter/material.dart';

import '../config/usage_thresholds.dart';

/// CREDITWATCH — terminal / ops-console palette from the approved design.
class AppTheme {
  AppTheme._();

  static const background = Color(0xFF060A08);
  static const surface = Color(0xFF0A100D);
  static const raised = Color(0xFF0E1613);
  static const elevated = Color(0xFF0E1613);
  static const border = Color(0xFF1B2A23);
  static const borderHot = Color(0xFF274235);
  static const accent = Color(0xFF2EF08D);
  static const accentDeep = Color(0xFF17C974);
  static const secondary = Color(0xFF6F8A7C);
  static const text = Color(0xFFE4F2EA);
  static const muted = Color(0xFF6F8A7C);
  static const dim = Color(0xFF6B8677);
  static const warning = Color(0xFFFFB020);
  static const danger = Color(0xFFFF5470);

  static const mono = 'JetBrainsMono';
  static const display = 'SpaceGrotesk';

  /// Remaining-credit colouring: green > 40% left, amber 15–40%, red < 15%.
  static Color remainingColor(double? remaining, {bool error = false}) {
    if (error) return danger;
    if (remaining == null) return secondary;
    if (remaining <= UsageThresholds.remainingDanger) return danger;
    if (remaining <= UsageThresholds.remainingWarning) return warning;
    return accent;
  }

  static Color statusColor(double? usedRatio, {bool error = false}) =>
      remainingColor(usedRatio == null ? null : 1 - usedRatio, error: error);

  /// Applies the bundled JetBrains Mono to every style without
  /// TextTheme.apply/merge (which recurses through ThemeData.localize).
  static TextTheme _textTheme(TextTheme base) {
    TextStyle style(TextStyle? s) =>
        (s ?? const TextStyle()).copyWith(fontFamily: mono, color: text);
    return TextTheme(
      displayLarge: style(base.displayLarge),
      displayMedium: style(base.displayMedium),
      displaySmall: style(base.displaySmall),
      headlineLarge: style(base.headlineLarge),
      headlineMedium: style(base.headlineMedium),
      headlineSmall: style(base.headlineSmall),
      titleLarge: style(base.titleLarge),
      titleMedium: style(base.titleMedium),
      titleSmall: style(base.titleSmall),
      bodyLarge: style(base.bodyLarge),
      bodyMedium: style(base.bodyMedium),
      bodySmall: style(base.bodySmall),
      labelLarge: style(base.labelLarge),
      labelMedium: style(base.labelMedium),
      labelSmall: style(base.labelSmall),
    );
  }

  static ThemeData get dark {
    final base = ThemeData.dark(useMaterial3: true);
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.dark,
      surface: surface,
      error: danger,
    );
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      textTheme: _textTheme(base.textTheme),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: raised,
        labelStyle: const TextStyle(color: muted, fontSize: 12),
        helperStyle: const TextStyle(color: dim, fontSize: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: accent),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: const Color(0xFF04120B),
          minimumSize: const Size(64, 44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(
            fontFamily: mono,
            fontWeight: FontWeight.w700,
            fontSize: 12,
            letterSpacing: .06,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: borderHot),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: surface,
        side: const BorderSide(color: border),
        labelStyle: const TextStyle(fontSize: 10, color: muted),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: accent),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: raised,
        behavior: SnackBarBehavior.floating,
      ),
      dividerColor: border,
    );
  }
}
