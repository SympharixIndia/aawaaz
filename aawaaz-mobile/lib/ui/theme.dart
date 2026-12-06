import 'package:flutter/material.dart';

/// The Aawaaz brand palette, taken from the logo.
class AawaazColors {
  static const teal = Color(0xFF0F6E6A); // primary — the icon background
  static const tealDark = Color(0xFF0A4B48); // deep teal — the wordmark
  static const tealLight = Color(0xFF5FD4CD); // light teal — for dark mode
  static const amber = Color(0xFFE6961F); // accent — the wave
  static const cream = Color(0xFFFDFBF6); // on-teal / light surface
  static const slate = Color(0xFF5A6B6A); // muted text
  static const onAmber = Color(0xFF3A2600); // dark text on amber
}

/// App theme tuned for the factory floor: larger text, tall tap targets, strong
/// contrast, consistent outlined inputs — in the Aawaaz brand colours.
ThemeData aawaazTheme(Brightness brightness) {
  final isLight = brightness == Brightness.light;
  final seeded = ColorScheme.fromSeed(
    seedColor: AawaazColors.teal,
    brightness: brightness,
  );
  final scheme = seeded.copyWith(
    primary: isLight ? AawaazColors.teal : AawaazColors.tealLight,
    onPrimary: isLight ? AawaazColors.cream : AawaazColors.tealDark,
    secondary: AawaazColors.amber,
    onSecondary: AawaazColors.onAmber,
    tertiary: AawaazColors.amber,
    onTertiary: AawaazColors.onAmber,
  );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true);

  return base.copyWith(
    scaffoldBackgroundColor: isLight ? AawaazColors.cream : scheme.surface,
    visualDensity: VisualDensity.comfortable,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 18),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      centerTitle: true,
      titleTextStyle: TextStyle(
        color: scheme.onPrimary,
        fontSize: 20,
        fontWeight: FontWeight.w600,
      ),
    ),
    cardTheme: const CardThemeData(
      clipBehavior: Clip.antiAlias,
      elevation: 1,
    ),
  );
}
