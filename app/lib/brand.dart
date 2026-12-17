import 'package:flutter/material.dart';

/// Which store this build is for: `--dart-define=BRAND=dokan|tanin|pets` (default: dokan).
/// Everything a customer sees that differs between the stores lives here; the rest of the
/// app is shared, so a fix or a new feature reaches all three apps at once.
const String kBrand = String.fromEnvironment('BRAND', defaultValue: 'dokan');
const bool kTanin = kBrand == 'tanin';
const bool kPets = kBrand == 'pets';
const bool kDokan = !kTanin && !kPets;

/// Pick a per-store value at compile time (usable in const expressions).
T byBrand<T>({required T dokan, required T tanin, required T pets}) =>
    kTanin ? tanin : (kPets ? pets : dokan);

class Brand {
  Brand._();

  // ---- Identity ----
  static const nameAr = kTanin ? 'متجر التنين' : (kPets ? 'بيتس' : 'دكان السعودية');
  static const nameEn = kTanin ? 'Alttanin' : (kPets ? 'Pets.sa' : 'Dokan Saudi');
  /// Short name in sentences ("مساعد …", "أهلاً في …").
  static const shortAr = kTanin ? 'التنين' : (kPets ? 'بيتس' : 'دكان');
  static const shortEn = kTanin ? 'Alttanin' : (kPets ? 'Pets' : 'Dokan');

  static const url = kTanin ? 'https://alttanin.sa' : (kPets ? 'https://pets.sa' : 'https://dokansa.com');
  static const host = kTanin ? 'alttanin.sa' : (kPets ? 'pets.sa' : 'dokansa.com');

  /// The app plugin's REST namespace on that store (the other stores use a neutral one).
  static const apiNamespace = kDokan ? 'dokan-app/v1' : 'shop-app/v1';

  /// WhatsApp customer service (international format, no +).
  static const whatsapp = kTanin ? '966532210710' : (kPets ? '966581350091' : '966564986755');

  // ---- Store listings ----
  static const playId = kTanin ? 'sa.alttanin.app' : (kPets ? 'sa.pets.app' : 'sa.dokansa.shop');
  static const iosBundle = kTanin ? 'sa.alttanin.app' : (kPets ? 'sa.pets.app' : 'sa.dokansa.shop');

  // ---- Look ----
  // Logos and icons keep the shared asset paths (assets/brand/…); tool/brand.py copies each
  // store's own files there before its build.

  /// Headline font family name for google_fonts (body text font is in theme.dart).
  static const fontBody = kTanin ? 'Almarai' : 'IBM Plex Sans Arabic';
  static const fontDisplay = kTanin ? 'Almarai' : (kPets ? 'Alexandria' : 'IBM Plex Sans Arabic');

  static const welcomeAr = kTanin
      ? 'كل اللي يحتاجه حيوانك الأليف في مكان واحد: أكل، رمل، ألعاب وعناية — توصلك لين بابك.'
      : (kPets
          ? 'أكل ورمل وعناية لقطتك وكلبك وطيورك — بأسعار واضحة وتوصيل سريع لكل المملكة.'
          : 'كل اللي يحتاجه حيوانك الأليف في مكان واحد: أكل، رمل، ألعاب وعناية — بأسعار دكان وتوصيل لين بابك.');
  static const welcomeEn = kTanin
      ? 'Everything your pet needs in one place: food, litter, toys and care — delivered to your door.'
      : (kPets
          ? 'Food, litter and care for your cat, dog and birds — clear prices and fast delivery across Saudi Arabia.'
          : 'Everything your pet needs in one place: food, litter, toys and care — Dokan prices, delivered to your door.');
}

/// Per-store colour tokens (read by theme.dart's C).
class BrandColors {
  BrandColors._();
  static const ink = Color(kTanin ? 0xFF1D2A26 : (kPets ? 0xFF1B1D3A : 0xFF121212));
  static const ground = Color(kTanin ? 0xFFF7F5EF : (kPets ? 0xFFF5F6FA : 0xFFF6F6F6));
  static const photo = Color(kTanin ? 0xFFF4F1E9 : (kPets ? 0xFFF3F4F8 : 0xFFF6F6F6));
  static const line = Color(kTanin ? 0xFFEAE5D9 : (kPets ? 0xFFE8EAF2 : 0xFFEFEFEF));
  /// Main buttons and selected states.
  static const primary = Color(kTanin ? 0xFF0B3D30 : (kPets ? 0xFF1134ED : 0xFF121212));
  static const primaryDeep = Color(kTanin ? 0xFF072A21 : (kPets ? 0xFF0B25B8 : 0xFF000000));
  static const primarySoft = Color(kTanin ? 0xFF2E5C4F : (kPets ? 0xFF4A64F2 : 0xFF3A3A3A));
  static const brand = Color(kTanin ? 0xFF0B3D30 : (kPets ? 0xFF1134ED : 0xFF0E4A43));
  static const brandWash = Color(kTanin ? 0xFFEAF2EE : (kPets ? 0xFFEEF1FE : 0xFFEEF5F3));
  static const accent = Color(kTanin ? 0xFFE8834A : (kPets ? 0xFFFD835A : 0xFFFF8A3D));
  static const accentStrong = Color(kTanin ? 0xFFD96A2C : (kPets ? 0xFFF26A3D : 0xFFF2711C));

  static const cardRadius = kTanin ? 14.0 : (kPets ? 16.0 : 10.0);
  static const buttonRadius = kTanin ? 12.0 : (kPets ? 14.0 : 6.0);
}
