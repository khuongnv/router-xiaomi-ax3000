import 'package:flutter/material.dart';

import 'app_colors.dart';

ThemeData buildAppTheme() {
  const scheme = ColorScheme.dark(
    primary: AppColors.accent,
    onPrimary: Colors.white,
    secondary: AppColors.blue,
    onSecondary: Colors.white,
    error: AppColors.bad,
    onError: Colors.white,
    surface: AppColors.background,
    onSurface: AppColors.textPrimary,
    surfaceContainerLowest: Color(0xFF000000),
    surfaceContainerLow: Color(0xFF111113),
    surfaceContainer: Color(0xFF161618),
    surfaceContainerHigh: Color(0xFF1C1C1E),
    surfaceContainerHighest: Color(0xFF262629),
    secondaryContainer: Color(0xFF262629),
    onSecondaryContainer: AppColors.textPrimary,
    outline: AppColors.rim,
    outlineVariant: Color(0x18FFFFFF),
  );

  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(AppRadius.field),
    borderSide: const BorderSide(color: AppColors.rim, width: 0.75),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    dividerColor: const Color(0x18FFFFFF),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
        color: AppColors.textPrimary,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFF141416),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
        borderSide: const BorderSide(color: AppColors.accent, width: 1),
      ),
      labelStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
      hintStyle: const TextStyle(color: Color(0xFF636366), fontSize: 13.5),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.accent,
        foregroundColor: Colors.white,
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.textPrimary,
        backgroundColor: const Color(0x12FFFFFF),
        shape: const StadiumBorder(),
        side: const BorderSide(color: AppColors.rim, width: 0.75),
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.accent,
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: const Color(0xFF18181A),
      selectedColor: AppColors.accent.withValues(alpha: 0.22),
      disabledColor: const Color(0xFF141416),
      showCheckmark: false,
      side: const BorderSide(color: AppColors.rim, width: 0.75),
      shape: const StadiumBorder(),
      labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: const Color(0xFF141416),
        selectedBackgroundColor: AppColors.accent.withValues(alpha: 0.24),
        selectedForegroundColor: AppColors.textPrimary,
        foregroundColor: AppColors.textSecondary,
        side: const BorderSide(color: AppColors.rim, width: 0.75),
        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: const Color(0xFF1C1C1E),
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.rim, width: 0.75),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xEE1C1C1E),
      contentTextStyle: const TextStyle(color: AppColors.textPrimary, fontSize: 13.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.rim, width: 0.75),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xFF1C1C1E),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: const BorderSide(color: AppColors.rim, width: 0.75),
      ),
    ),
  );
}
