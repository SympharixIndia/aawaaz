import 'package:flutter/material.dart';

/// The Aawaaz "Sunset" palette — a deep-blue → purple → rose → coral run on a
/// clean light surface. Used across the whole app for a cohesive, modern look.
class AawaazColors {
  static const navy = Color(0xFF2B3A4E); // ink — body text on light
  static const blue = Color(0xFF355C7D); // primary
  static const purple = Color(0xFF725A7A); // tertiary
  static const rose = Color(0xFFC56C86); // accent (mauve-rose)
  static const coral = Color(0xFFFF7582); // secondary — the vibrant accent
  static const fill = Color(0xFFF2F5F9); // input / chip fill
  static const line = Color(0xFFD9DFE8); // hairline borders

  /// The signature sunset sweep — for hero buttons, badges and headers.
  static const LinearGradient sunset = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [blue, purple, coral],
  );

  /// A warm coral sweep (primary worker actions / success moments).
  static const LinearGradient coralGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFF9AA2), coral, rose],
  );

  /// A cool blue sweep (secondary / data surfaces).
  static const LinearGradient blueGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF4E7CA0), blue, Color(0xFF2C4A66)],
  );
}

/// App theme tuned for the factory floor — large text, tall tap targets, strong
/// contrast — rendered in the Sunset palette with modern rounded, filled
/// components. The app is forced to light (the kiosk is a public screen), so the
/// [brightness] argument is accepted for API compatibility but always light.
ThemeData aawaazTheme(Brightness brightness) {
  final seeded = ColorScheme.fromSeed(
    seedColor: AawaazColors.blue,
    brightness: Brightness.light,
  );
  final scheme = seeded.copyWith(
    primary: AawaazColors.blue,
    onPrimary: Colors.white,
    primaryContainer: const Color(0xFFDBE6F2),
    onPrimaryContainer: const Color(0xFF12314A),
    secondary: AawaazColors.coral,
    onSecondary: Colors.white,
    secondaryContainer: const Color(0xFFFFE1E4),
    onSecondaryContainer: const Color(0xFF611620),
    tertiary: AawaazColors.purple,
    onTertiary: Colors.white,
    tertiaryContainer: const Color(0xFFEADFEE),
    onTertiaryContainer: const Color(0xFF2A1C30),
    surface: Colors.white,
    onSurface: AawaazColors.navy,
    surfaceContainerHighest: const Color(0xFFEDF0F5),
    outline: const Color(0xFF8893A2),
    outlineVariant: AawaazColors.line,
  );

  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  final rounded16 =
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  OutlineInputBorder field(Color c, double w) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: w == 0 ? BorderSide.none : BorderSide(color: c, width: w),
      );

  return base.copyWith(
    scaffoldBackgroundColor: Colors.white,
    visualDensity: VisualDensity.comfortable,
    textTheme: base.textTheme.apply(
      bodyColor: AawaazColors.navy,
      displayColor: AawaazColors.navy,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        shape: rounded16,
        textStyle: const TextStyle(
            fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: .2),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        shape: rounded16,
        foregroundColor: scheme.primary,
        side: const BorderSide(color: AawaazColors.line, width: 1.5),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: scheme.primary,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AawaazColors.fill,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      floatingLabelStyle:
          TextStyle(color: scheme.primary, fontWeight: FontWeight.w600),
      border: field(AawaazColors.line, 0),
      enabledBorder: field(AawaazColors.line, 1),
      focusedBorder: field(scheme.primary, 2),
      errorBorder: field(scheme.error, 1.5),
      focusedErrorBorder: field(scheme.error, 2),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: AawaazColors.navy,
      surfaceTintColor: Colors.transparent,
      centerTitle: true,
      elevation: 0,
      scrolledUnderElevation: 1,
      titleTextStyle: TextStyle(
          color: AawaazColors.navy, fontSize: 20, fontWeight: FontWeight.w700),
    ),
    cardTheme: CardThemeData(
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      shadowColor: AawaazColors.navy.withValues(alpha: 0.10),
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: AawaazColors.line.withValues(alpha: 0.7)),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: const BorderSide(color: AawaazColors.line),
      backgroundColor: AawaazColors.fill,
      showCheckmark: false,
      labelStyle: const TextStyle(
          color: AawaazColors.navy, fontWeight: FontWeight.w600, fontSize: 13),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        textStyle: const WidgetStatePropertyAll(
            TextStyle(fontWeight: FontWeight.w600)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AawaazColors.navy,
      contentTextStyle: const TextStyle(color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dividerTheme: DividerThemeData(
        color: AawaazColors.line.withValues(alpha: 0.7), thickness: 1),
    progressIndicatorTheme:
        ProgressIndicatorThemeData(color: scheme.primary),
    sliderTheme: SliderThemeData(
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.primary.withValues(alpha: 0.18),
      thumbColor: scheme.primary,
      overlayColor: scheme.primary.withValues(alpha: 0.12),
    ),
  );
}
