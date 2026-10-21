import 'package:flutter/material.dart';

/// Tijara design system — color tokens.
///
/// One brand hue (emerald-teal, evolved from the original #00695C seed) + one
/// warm amber accent used *sparingly* to draw the eye to the single most
/// important action or insight on a screen. Neutrals are a cool slate biased
/// slightly toward teal (chosen, not a default mid-grey). Semantic colors
/// (success / warning / error / info) are held distinct from the accent so
/// "this needs attention" never competes with "this is the primary action".
///
/// Values here are the source of truth; [AppTheme] maps them onto Material's
/// [ColorScheme]. Prefer referencing these tokens (or `Theme.of(context)`)
/// over hardcoded `Colors.*` shades anywhere in the app.
class AppColors {
  AppColors._();

  // ---- Brand (emerald-teal) --------------------------------------------
  static const brand50 = Color(0xFFE9F7F3);
  static const brand100 = Color(0xFFC9ECE3);
  static const brand200 = Color(0xFF9BDDCE);
  static const brand300 = Color(0xFF63C7B2);
  static const brand400 = Color(0xFF2FAD94);
  static const brand500 = Color(0xFF12907A);
  static const brand600 = Color(0xFF0C7563); // primary
  static const brand700 = Color(0xFF0A5F51);
  static const brand800 = Color(0xFF0A4D43);
  static const brand900 = Color(0xFF093F38);

  static const primary = brand600;
  static const primaryHover = brand700;
  static const onPrimary = Color(0xFFFFFFFF);
  static const primarySurface = brand50; // tinted container fills
  static const onPrimarySurface = brand800;

  // ---- Accent (warm amber / gold) — use sparingly ----------------------
  static const accent50 = Color(0xFFFDF6E9);
  static const accent100 = Color(0xFFFBEBC6);
  static const accent200 = Color(0xFFF6D689);
  static const accent300 = Color(0xFFF0BE4E);
  static const accent400 = Color(0xFFE9A825); // accent
  static const accent500 = Color(0xFFD6900F);
  static const accent600 = Color(0xFFB4740B);

  static const accent = accent400;
  static const onAccent = Color(0xFF2A1E00);
  static const accentSurface = accent50;
  static const onAccentSurface = accent600;

  // ---- Neutrals (cool slate, faint teal bias) --------------------------
  static const white = Color(0xFFFFFFFF);
  static const neutral50 = Color(0xFFF6F8F8); // app background
  static const neutral100 = Color(0xFFEEF1F2);
  static const neutral200 = Color(0xFFE1E6E8); // hairline borders
  static const neutral300 = Color(0xFFCBD3D6);
  static const neutral400 = Color(0xFF9AA6AA);
  static const neutral500 = Color(0xFF6B777C); // secondary / muted text
  static const neutral600 = Color(0xFF4B5559);
  static const neutral700 = Color(0xFF333B3E);
  static const neutral800 = Color(0xFF1E2426);
  static const neutral900 = Color(0xFF11171A); // primary text

  static const surface = white;
  static const surfaceMuted = neutral50;
  static const background = neutral50;
  static const border = neutral200;
  static const borderStrong = neutral300;
  static const divider = neutral200;

  static const textPrimary = neutral900;
  static const textSecondary = neutral500;
  static const textTertiary = neutral400;
  static const textOnBrand = white;
  static const disabled = neutral300;
  static const onDisabled = neutral400;

  // ---- Semantic --------------------------------------------------------
  static const success = Color(0xFF17936B);
  static const successSurface = Color(0xFFE6F5EF);
  static const onSuccessSurface = Color(0xFF0B5A41);

  static const warning = Color(0xFFC2621A);
  static const warningSurface = Color(0xFFFBEEDE);
  static const onWarningSurface = Color(0xFF7A3D0E);

  static const error = Color(0xFFC6362F);
  static const errorSurface = Color(0xFFFBEAE8);
  static const onErrorSurface = Color(0xFF7E1F1B);

  static const info = Color(0xFF2D6BB5);
  static const infoSurface = Color(0xFFE9F1FB);
  static const onInfoSurface = Color(0xFF1B4576);

  /// Shadow base (near-black with the neutral hue, never pure black).
  static const shadow = Color(0xFF11171A);
}
