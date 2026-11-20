import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';

/// Tijara design system — typography.
///
/// "Modern Bazaar" pairing:
///  - **Fraunces** (a warm, soft-serifed display face) for BRAND MOMENTS only:
///    the wordmark, splash/auth headlines, screen hero titles and big figures
///    (KPIs, prices ≥ 20px). Never for body text.
///  - **Inter** (excellent tabular figures, legible at 13px) for everything
///    people read: titles, body, labels, captions and small numbers.
///  - **[eyebrow]** — small-caps, letter-spaced Inter labels ("TODAY'S SALES",
///    "VIEW ALL") that structure sections without heavy headers.
///
/// Fonts are provided via the `google_fonts` package (cached on device after
/// first load). The scale below is tuned for small mobile sizes with generous
/// line-heights. Use `Theme.of(context).textTheme.*` at call sites.
class AppTypography {
  AppTypography._();

  static TextStyle _fraunces({
    required double size,
    required FontWeight weight,
    required double height,
    double spacing = 0,
    Color? color,
  }) => GoogleFonts.fraunces(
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

  // Display / headlines — Fraunces (brand moments, large sizes only).
  static TextStyle get displayLarge =>
      _fraunces(size: 34, weight: FontWeight.w600, height: 40, spacing: -0.4);
  static TextStyle get displayMedium =>
      _fraunces(size: 30, weight: FontWeight.w600, height: 36, spacing: -0.3);
  static TextStyle get headlineLarge =>
      _fraunces(size: 26, weight: FontWeight.w600, height: 32, spacing: -0.2);
  static TextStyle get headlineMedium =>
      _fraunces(size: 21, weight: FontWeight.w600, height: 28, spacing: -0.1);
  static TextStyle get titleLarge =>
      _fraunces(size: 20, weight: FontWeight.w600, height: 26, spacing: -0.1);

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

  /// Numeric figure (KPIs, prices, stock counts). From 20px up it uses the
  /// Fraunces display face (big brand figures); below that, Inter with tabular
  /// figures so small numbers stay crisp and column-aligned.
  static TextStyle numeric(double size, {Color? color}) => size >= 20
      ? GoogleFonts.fraunces(
          fontSize: size,
          fontWeight: FontWeight.w600,
          height: 1.1,
          letterSpacing: -0.3,
          color: color ?? AppColors.textPrimary,
          fontFeatures: const [FontFeature.liningFigures()],
        )
      : GoogleFonts.inter(
          fontSize: size,
          fontWeight: FontWeight.w700,
          height: 1.15,
          color: color ?? AppColors.textPrimary,
          fontFeatures: const [FontFeature.tabularFigures()],
        );

  /// Display face at an arbitrary size for one-off brand moments (wordmark,
  /// splash, welcome headline). Keep to ≥ 22px.
  static TextStyle display(double size, {Color? color, FontWeight? weight}) =>
      GoogleFonts.fraunces(
        fontSize: size,
        fontWeight: weight ?? FontWeight.w600,
        height: 1.08,
        letterSpacing: size >= 30 ? -0.4 : -0.2,
        color: color ?? AppColors.textPrimary,
      );

  /// Small-caps, letter-spaced section label: "TODAY'S SALES", "VIEW ALL".
  /// Pass the text already upper-cased.
  static TextStyle eyebrow({Color? color, double size = 11}) =>
      GoogleFonts.inter(
        fontSize: size,
        fontWeight: FontWeight.w700,
        height: 1.3,
        letterSpacing: size * 0.15,
        color: color ?? AppColors.textSecondary,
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
