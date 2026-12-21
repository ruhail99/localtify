import 'package:flutter/material.dart';

const kBackground = Color(0xFF121212);
const kSurface = Color(0xFF121212);
const kSurfaceElevated = Color(0xFF2A2A2A);
const kSurfaceHighlight = Color(0xFF383838);
const kNavSurface = Color(0xFF000000);
const kTextPrimary = Color(0xFFFFFFFF);
const kTextSecondary = Color(0xFFB3B3B3);
const kTextMuted = Color(0xFF7A7A7A);
const kSpotifyGreen = Color(0xFF1DB954);

ThemeData buildLocaltifyTheme(Color accent) {
  final scheme = ColorScheme.dark(
    primary: accent,
    onPrimary: Colors.black,
    secondary: accent,
    onSecondary: Colors.black,
    surface: kSurface,
    onSurface: kTextPrimary,
    surfaceContainerHighest: kSurfaceElevated,
    error: const Color(0xFFFF5A5F),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: kBackground,
    canvasColor: kBackground,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      foregroundColor: kTextPrimary,
      titleTextStyle: TextStyle(
        color: kTextPrimary,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
      ),
    ),
    cardTheme: CardThemeData(
      color: kSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: EdgeInsets.zero,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Color(0xFF1E1E1E),
      modalBackgroundColor: Color(0xFF1E1E1E),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      showDragHandle: true,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xFF222222),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titleTextStyle: const TextStyle(
        color: kTextPrimary,
        fontSize: 19,
        fontWeight: FontWeight.w700,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: const Color(0xFF2A2A2A),
      contentTextStyle: const TextStyle(color: kTextPrimary),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: kSurfaceElevated,
      selectedColor: accent,
      labelStyle: const TextStyle(color: kTextPrimary, fontSize: 13),
      secondaryLabelStyle: const TextStyle(
        color: Colors.black,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      side: BorderSide.none,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: kSurfaceElevated,
      hintStyle: const TextStyle(color: kTextMuted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: kTextPrimary,
      inactiveTrackColor: Colors.white24,
      thumbColor: kTextPrimary,
      overlayColor: accent.withValues(alpha: 0.18),
      trackHeight: 3,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
    ),
    dividerTheme: const DividerThemeData(color: Colors.white12, space: 1),
    textTheme: const TextTheme(
      headlineMedium: TextStyle(
        color: kTextPrimary,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
      ),
      titleLarge: TextStyle(
        color: kTextPrimary,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
      titleMedium: TextStyle(
        color: kTextPrimary,
        fontWeight: FontWeight.w600,
      ),
      bodyMedium: TextStyle(color: kTextPrimary),
      bodySmall: TextStyle(color: kTextSecondary),
    ),
  );
}
