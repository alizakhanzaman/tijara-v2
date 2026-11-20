import 'package:flutter/material.dart';

/// Tijara design system — color tokens (bottle green · bone · vermillion).
///
/// Built on a 60-30-10 split:
///  - **60% bone** — warm, calm backgrounds and surfaces (the `neutral*` scale).
///  - **30% bottle green** — the brand: app chrome, primary buttons, the selected
///    nav item, active tabs, key figures, links (the `brand*` scale).
///  - **10% vermillion** — *hints only*: the single most important call to
///    action or highlight on a screen (the `accent*` scale). If more than one or
///    two things on a screen are vermillion, that's too many.
///
/// Semantic colors (success / warning / error / info) are deliberately held
/// apart from both brand and accent: error is a *cool crimson* (not vermillion)
/// and must always ship with an icon + text, warning is ochre, success a fresher
/// leaf green than the brand. Text-bearing values were tuned so body text clears
/// WCAG 4.5:1 on bone (see `test/theme_contrast_test.dart`).
///
/// Values here are the source of truth; [AppTheme] maps them onto Material's
/// [ColorScheme] and `AppColorsX` onto light/dark semantic sets. Screens read
/// `context.colors.*` / `Theme.of(context)` — never these constants directly,
/// and never hardcoded `Colors.*` shades.
class AppColors {
  AppColors._();

  // ---- Brand (bottle green) --------------------------------------------
  static const brand50 = Color(0xFFE8F3EE);
  static const brand100 = Color(0xFFC6E2D5);
  static const brand200 = Color(0xFF97CAB3);
  static const brand300 = Color(0xFF5FAE8C);
  static const brand400 = Color(0xFF2F8F6A);
  static const brand500 = Color(0xFF0F7A57);
  static const brand600 = Color(0xFF006A4E); // primary
  static const brand700 = Color(0xFF00573F);
  static const brand800 = Color(0xFF004532);
  static const brand900 = Color(0xFF063A2B);

  static const primary = brand600;
  static const primaryHover = brand700;
  static const onPrimary = Color(0xFFFFFFFF);
  static const primarySurface = brand50; // tinted container fills
  static const onPrimarySurface = brand800;

  // ---- Accent (vermillion) — hints only --------------------------------
  static const accent50 = Color(0xFFFDECE8);
  static const accent100 = Color(0xFFFAD0C6);
  static const accent200 = Color(0xFFF5AE9C);
  static const accent300 = Color(0xFFF08A72);
  static const accent400 = Color(0xFFE85A3C);
  static const accent500 = Color(0xFFE34234);
  static const accent600 = Color(0xFFC2371F); // accent (white text passes)
  static const accent700 = Color(0xFF9E2C18);

  static const accent = accent600;
  static const onAccent = Color(0xFFFFFFFF);
  static const accentSurface = accent50;
  static const onAccentSurface = accent700;

  // ---- Neutrals (warm bone) --------------------------------------------
  static const white = Color(0xFFFFFFFF);
  static const neutral50 = Color(0xFFF5F0E6); // app background (bone)
  static const neutral100 = Color(0xFFEFE8DA); // muted surface
  static const neutral200 = Color(0xFFE2D9C8); // hairline borders
  static const neutral300 = Color(0xFFCFC3AC); // strong borders
  static const neutral400 = Color(0xFFC9C0AE); // disabled
  static const neutral500 = Color(0xFF686B61); // tertiary text
  static const neutral600 = Color(0xFF5C625B); // secondary text
  static const neutral700 = Color(0xFF3A403B);
  static const neutral800 = Color(0xFF283029);
  static const neutral900 = Color(0xFF1C2420); // primary text (green-black)

  static const surface = Color(0xFFFBF8F2); // cards lift off the bone ground
  static const surfaceMuted = neutral100;
  static const background = neutral50;
  static const border = neutral200;
  static const borderStrong = neutral300;
  static const divider = neutral200;

  static const textPrimary = neutral900;
  static const textSecondary = neutral600;
  static const textTertiary = neutral500;
  static const textOnBrand = white;
  static const disabled = neutral400;
  static const onDisabled = neutral500;

  // ---- Semantic --------------------------------------------------------
  static const success = Color(0xFF24774C); // leaf green, ≠ bottle-green brand
  static const successSurface = Color(0xFFE5F2EA);
  static const onSuccessSurface = Color(0xFF15522F);

  static const warning = Color(0xFF946112); // ochre / mustard, not orange-red
  static const warningSurface = Color(0xFFF8EDD6);
  static const onWarningSurface = Color(0xFF5E3D08);

  static const error = Color(0xFFA51D2D); // cool crimson, ≠ vermillion accent
  static const errorSurface = Color(0xFFF9E4E6);
  static const onErrorSurface = Color(0xFF6E1019);

  static const info = Color(0xFF3A6A8C); // muted slate blue
  static const infoSurface = Color(0xFFE6EEF4);
  static const onInfoSurface = Color(0xFF214560);

  /// Shadow base (green-tinted near-black, never pure black).
  static const shadow = Color(0xFF1C2420);
}
