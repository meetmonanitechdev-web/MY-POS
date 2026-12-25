import 'package:flutter/material.dart';

/// Pastel palette and Material 3 light theme for LiveRestro Admin & POS.
class AppTheme {
  static const Color background = Color(0xFFF6F7FB);
  static const Color surface = Colors.white;
  static const Color primaryOrange = Color(0xFFFF6A00);
  static const Color brandPlum = Color(0xFF724C67);
  static const Color onlineGreen = Color(0xFF16A34A);
  static const Color offlineRed = Color(0xFFDC2626);

  // Floor Status Pastel Colors
  static const Color mintBg = Color(0xFFE7F8EF);
  static const Color mintAccent = Color(0xFF10B981);

  static const Color periwinkleBg = Color(0xFFEAEEFF);
  static const Color periwinkleAccent = Color(0xFF4F6BED);

  static const Color amberBg = Color(0xFFFFF6DF);
  static const Color amberAccent = Color(0xFFD97706);

  static const Color lavenderBg = Color(0xFFF3ECFF);
  static const Color lavenderAccent = Color(0xFF8B5CF6);

  static const Color skyBg = Color(0xFFE6F4FE);
  static const Color skyAccent = Color(0xFF0284C7);

  static const Color violetBg = Color(0xFFF5EBFF);
  static const Color violetAccent = Color(0xFF9333EA);

  static const Color pinkBg = Color(0xFFFDEBF4);
  static const Color pinkAccent = Color(0xFFDB2777);

  static ThemeData lightTheme() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: primaryOrange,
      brightness: Brightness.light,
      surface: surface,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      appBarTheme: const AppBarTheme(
        backgroundColor: surface,
        foregroundColor: Color(0xFF111827),
        elevation: 0,
        scrolledUnderElevation: 1,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE5E7EB)),
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: Color(0xFFFFEDE0),
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}
