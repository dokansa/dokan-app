import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Colors taken from the approved design canvas.
class C {
  static const ground = Color(0xFFF6F6F6);
  static const surface = Color(0xFFFFFFFF);
  static const ink = Color(0xFF121212);
  static const muted = Color(0xFF6E6E6E);
  static const faint = Color(0xFF767676);
  static const line = Color(0xFFEFEFEF);
  /// Buttons and selected states: black, like the big marketplace apps.
  static const primary = Color(0xFF121212);
  static const primaryDeep = Color(0xFF000000);
  static const primarySoft = Color(0xFF3A3A3A);
  static const accent = Color(0xFFFF8A3D);
  static const accentStrong = Color(0xFFF2711C);
  /// Sale red: discounts and sale prices only.
  static const accentText = Color(0xFFD2381A);

  /// Dokan green: the brand and information strips (delivery, genuine products).
  static const brand = Color(0xFF0E4A43);
  static const brandWash = Color(0xFFEEF5F3);
  static const mint = Color(0xFFEEF5F3);
  static const peach = Color(0xFFFFE6D3);
  static const peachDeep = Color(0xFFFFD4B3);
  static const lilac = Color(0xFFE6E9F7);
  static const sky = Color(0xFFD9EEF5);
  static const sand = Color(0xFFF3E9D6);
  static const success = Color(0xFF1F9D6B);

  /// Photo backgrounds: one soft grey, so product photos sit on a calm, even wall.
  static const photo = Color(0xFFF6F6F6);
  static const tints = [photo, photo, photo, photo, photo];
}

class R {
  static const card = 10.0;
  static const button = 6.0;
  static const chip = 999.0;
}

TextStyle display(double size, {FontWeight weight = FontWeight.w600, Color color = C.ink}) =>
    GoogleFonts.ibmPlexSansArabic(fontSize: size, fontWeight: weight, color: color, height: 1.3);

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: C.primary,
      primary: C.primary,
      secondary: C.accent,
      surface: C.surface,
    ),
    scaffoldBackgroundColor: C.ground,
  );
  final text = GoogleFonts.ibmPlexSansArabicTextTheme(base.textTheme).apply(
    bodyColor: C.ink,
    displayColor: C.ink,
  );
  return base.copyWith(
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: C.surface,
      foregroundColor: C.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: display(16),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(R.button)),
        textStyle: GoogleFonts.ibmPlexSansArabic(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(R.button),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(R.button),
        borderSide: const BorderSide(color: C.primary, width: 1.5),
      ),
      hintStyle: const TextStyle(color: C.muted),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
