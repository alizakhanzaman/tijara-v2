import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';

/// Tijara design system — typography.
///
/// A deliberate two-face pairing:
///  - **Sora** (geometric, confident) for display / headlines / titles and for
///    numerals (KPIs, prices, stock counts) — it makes figures feel premium.
///  - **Inter** (excellent tabular figures, legible at 13px) for body, labels
///    and captions.
///
/// Fonts are provided via the `google_fonts` package (cached on device after
/// first load). The scale below is tuned for small mobile sizes with generous
/// line-heights. Use `Theme.of(context).textTheme.*` at call sites.
class AppTypography {
  AppTypography._();

  static TextStyle _sora({
    required double size,
    required FontWeight weight,
    required double height,
    double spacing = 0,
    Color? color,
  }) => GoogleFonts.sora(
    fontSize: size,
    fontWeight: weight,
    height: height / size,
    letterSpacing: spacing,
    color: color ?? AppColors.textPrimary,
  );

  static TextStyle _inter({
    required double size,
    required FontWeight weight,
    required double height,
    double spacing = 0,
    Color? color,
  }) => GoogleFonts.inter(
    fontSize: size,
    fontWeight: weight,
    height: height / size,
    letterSpacing: spacing,
    color: color ?? AppColors.textPrimary,
  );

  // Display / headings / titles — Sora.
  static TextStyle get displayLarge =>
      _sora(size: 32, weight: FontWeight.w700, height: 40, spacing: -0.5);
  static TextStyle get displayMedium =>
      _sora(size: 28, weight: FontWeight.w700, height: 36, spacing: -0.4);
  static TextStyle get headlineLarge =>
      _sora(size: 24, weight: FontWeight.w600, height: 32, spacing: -0.3);
  static TextStyle get headlineMedium =>
      _sora(size: 20, weight: FontWeight.w600, height: 28, spacing: -0.2);
  static TextStyle get titleLarge =>
      _sora(size: 18, weight: FontWeight.w600, height: 26);

  // Titles / body / labels — Inter.
  static TextStyle get titleMedium =>
      _inter(size: 16, weight: FontWeight.w600, height: 24);
  static TextStyle get titleSmall =>
      _inter(size: 14, weight: FontWeight.w600, height: 20);
  static TextStyle get bodyLarge =>
      _inter(size: 16, weight: FontWeight.w400, height: 24);
  static TextStyle get bodyMedium =>
      _inter(size: 14, weight: FontWeight.w400, height: 22);
  static TextStyle get bodySmall => _inter(
    size: 13,
    weight: FontWeight.w400,
    height: 20,
    color: AppColors.textSecondary,
  );
  static TextStyle get labelLarge =>
      _inter(size: 14, weight: FontWeight.w600, height: 20, spacing: 0.1);
  static TextStyle get labelMedium =>
      _inter(size: 12, weight: FontWeight.w600, height: 16, spacing: 0.3);
  static TextStyle get labelSmall => _inter(
    size: 11,
    weight: FontWeight.w600,
    height: 16,
    spacing: 0.5,
    color: AppColors.textSecondary,
  );

  /// Large numeric figure (KPIs, prices) — Sora with tabular figures for clean
  /// column alignment.
  static TextStyle numeric(double size, {Color? color}) => GoogleFonts.sora(
    fontSize: size,
    fontWeight: FontWeight.w700,
    height: 1.1,
    letterSpacing: -0.5,
    color: color ?? AppColors.textPrimary,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// The Material [TextTheme] built from the scale above.
  static TextTheme get textTheme => TextTheme(
    displayLarge: displayLarge,
    displayMedium: displayMedium,
    displaySmall: headlineLarge,
    headlineLarge: headlineLarge,
    headlineMedium: headlineMedium,
    headlineSmall: titleLarge,
    titleLarge: titleLarge,
    titleMedium: titleMedium,
    titleSmall: titleSmall,
    bodyLarge: bodyLarge,
    bodyMedium: bodyMedium,
    bodySmall: bodySmall,
    labelLarge: labelLarge,
    labelMedium: labelMedium,
    labelSmall: labelSmall,
  );
}
