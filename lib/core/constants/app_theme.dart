import 'package:flutter/material.dart';

/// A dark, camera-first theme: a scanner spends most of its life over a live
/// viewfinder, so a dark chrome keeps attention on the document and the
/// detected-edge accent pops against any background.
class AppTheme {
  AppTheme._();

  /// The accent used for the live document outline, capture ring, and CTAs.
  static const Color scanAccent = Color(0xFF35E0A1);
  static const Color scanAccentDim = Color(0x6635E0A1);
  static const Color surface = Color(0xFF121417);
  static const Color surfaceElevated = Color(0xFF1C2026);

  static ThemeData get dark {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: surface,
      colorScheme: base.colorScheme.copyWith(
        primary: scanAccent,
        secondary: scanAccent,
        surface: surface,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scanAccent,
          foregroundColor: Colors.black,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }
}
