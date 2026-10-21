import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_dimens.dart';

/// Brightness-aware semantic color set, delivered as a [ThemeExtension] so every
/// screen resolves the *right* color for light or dark automatically.
///
/// Screens should read `context.colors.success` (etc.) rather than the raw
/// light-only [AppColors] constants — that's what makes dark mode correct
/// without per-screen branching. [AppColors] remains the source palette that
/// these instances are built from.
@immutable
class AppColorsX extends ThemeExtension<AppColorsX> {
  const AppColorsX({
    required this.brand,
    required this.onBrand,
    required this.brandSurface,
    required this.onBrandSurface,
    required this.accent,
    required this.onAccent,
    required this.accentSurface,
    required this.onAccentSurface,
    required this.success,
    required this.successSurface,
    required this.onSuccessSurface,
    required this.warning,
    required this.warningSurface,
    required this.onWarningSurface,
    required this.danger,
    required this.dangerSurface,
    required this.onDangerSurface,
    required this.info,
    required this.infoSurface,
    required this.onInfoSurface,
    required this.background,
    required this.surface,
    required this.surfaceMuted,
    required this.border,
    required this.borderStrong,
    required this.divider,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.textInverse,
    required this.skeletonBase,
    required this.skeletonHighlight,
    required this.shadow,
  });

  final Color brand, onBrand, brandSurface, onBrandSurface;
  final Color accent, onAccent, accentSurface, onAccentSurface;
  final Color success, successSurface, onSuccessSurface;
  final Color warning, warningSurface, onWarningSurface;
  final Color danger, dangerSurface, onDangerSurface;
  final Color info, infoSurface, onInfoSurface;
  final Color background, surface, surfaceMuted, border, borderStrong, divider;
  final Color textPrimary, textSecondary, textTertiary, textInverse;
  final Color skeletonBase, skeletonHighlight, shadow;

  static const light = AppColorsX(
    brand: AppColors.brand600,
    onBrand: AppColors.white,
    brandSurface: AppColors.brand50,
    onBrandSurface: AppColors.brand800,
    accent: AppColors.accent400,
    onAccent: AppColors.onAccent,
    accentSurface: AppColors.accent50,
    onAccentSurface: AppColors.accent600,
    success: AppColors.success,
    successSurface: AppColors.successSurface,
    onSuccessSurface: AppColors.onSuccessSurface,
    warning: AppColors.warning,
    warningSurface: AppColors.warningSurface,
    onWarningSurface: AppColors.onWarningSurface,
    danger: AppColors.error,
    dangerSurface: AppColors.errorSurface,
    onDangerSurface: AppColors.onErrorSurface,
    info: AppColors.info,
    infoSurface: AppColors.infoSurface,
    onInfoSurface: AppColors.onInfoSurface,
    background: AppColors.neutral50,
    surface: AppColors.white,
    surfaceMuted: AppColors.neutral50,
    border: AppColors.neutral200,
    borderStrong: AppColors.neutral300,
    divider: AppColors.neutral200,
    textPrimary: AppColors.neutral900,
    textSecondary: AppColors.neutral500,
    textTertiary: AppColors.neutral400,
    textInverse: AppColors.white,
    skeletonBase: AppColors.neutral100,
    skeletonHighlight: AppColors.neutral200,
    shadow: AppColors.shadow,
  );

  // Dark palette — a cool near-black ground; brand/semantic hues brightened so
  // they stay legible and keep working as accents on a dark surface.
  static const _dBg = Color(0xFF0C1113);
  static const _dSurface = Color(0xFF141B1E);
  static const _dSurfaceMuted = Color(0xFF101618);
  static const _dBorder = Color(0xFF263033);
  static const _dBorderStrong = Color(0xFF34413F);
  static const _dTextPrimary = Color(0xFFEAF0F1);
  static const _dTextSecondary = Color(0xFFAEBABE);
  static const _dTextTertiary = Color(0xFF859599);

  static const dark = AppColorsX(
    brand: AppColors.brand400, // #2FAD94 — brighter on dark
    onBrand: Color(0xFF03110D),
    brandSurface: Color(0xFF10312B),
    onBrandSurface: AppColors.brand200,
    accent: AppColors.accent300, // #F0BE4E
    onAccent: AppColors.onAccent,
    accentSurface: Color(0xFF3A2E10),
    onAccentSurface: AppColors.accent200,
    success: Color(0xFF3FBE90),
    successSurface: Color(0xFF123028),
    onSuccessSurface: Color(0xFF9FE7CB),
    warning: Color(0xFFE0913F),
    warningSurface: Color(0xFF33220F),
    onWarningSurface: Color(0xFFF3C593),
    danger: Color(0xFFE5695F),
    dangerSurface: Color(0xFF341A18),
    onDangerSurface: Color(0xFFF3B4B0),
    info: Color(0xFF5B9BE0),
    infoSurface: Color(0xFF14263B),
    onInfoSurface: Color(0xFFA9CBEF),
    background: _dBg,
    surface: _dSurface,
    surfaceMuted: _dSurfaceMuted,
    border: _dBorder,
    borderStrong: _dBorderStrong,
    divider: _dBorder,
    textPrimary: _dTextPrimary,
    textSecondary: _dTextSecondary,
    textTertiary: _dTextTertiary,
    textInverse: AppColors.neutral900,
    skeletonBase: Color(0xFF1B2427),
    skeletonHighlight: Color(0xFF273234),
    shadow: Color(0xFF000000),
  );

  // ---- Dark-mode depth (derived; no new tokens) --------------------------
  // These are computed purely from the existing color fields above, so every
  // current token and binding is untouched. They layer subtle gradients + a
  // deeper card shadow that make dark mode feel elevated instead of flat, and
  // intentionally collapse to the existing flat look in light mode.

  /// True for the dark palette — derived from the background's luminance, so it
  /// needs no extra constructor field.
  bool get isDark => background.computeLuminance() < 0.5;

  /// A slightly raised card surface: a touch lighter than [surface] with a
  /// faint brand tint. Equals [surface] in light mode (no visible change).
  Color get surfaceElevated {
    if (!isDark) return surface;
    final lifted = Color.lerp(surface, const Color(0xFFFFFFFF), 0.05)!;
    return Color.lerp(lifted, brand, 0.03)!;
  }

  /// Card surface gradient — a soft top-down sheen from [surfaceElevated] to
  /// [surface] that makes dark cards read as elevated. Flat [surface] in light
  /// mode. A gradient fill is a cheap shader (no saveLayer).
  LinearGradient get surfaceGradient {
    if (!isDark) return LinearGradient(colors: [surface, surface]);
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [surfaceElevated, surface],
    );
  }

  /// Card shadow. Light keeps the existing soft level-1 stack; dark uses a
  /// single soft shadow so cards lift off the background — kept to a modest
  /// blur so many cards on screen stay cheap to render.
  List<BoxShadow> get cardShadowElevated {
    if (!isDark) return AppElevation.level1;
    return [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.30),
        blurRadius: 10,
        offset: const Offset(0, 4),
      ),
    ];
  }

  @override
  AppColorsX copyWith({
    Color? brand,
    Color? onBrand,
    Color? brandSurface,
    Color? onBrandSurface,
    Color? accent,
    Color? onAccent,
    Color? accentSurface,
    Color? onAccentSurface,
    Color? success,
    Color? successSurface,
    Color? onSuccessSurface,
    Color? warning,
    Color? warningSurface,
    Color? onWarningSurface,
    Color? danger,
    Color? dangerSurface,
    Color? onDangerSurface,
    Color? info,
    Color? infoSurface,
    Color? onInfoSurface,
    Color? background,
    Color? surface,
    Color? surfaceMuted,
    Color? border,
    Color? borderStrong,
    Color? divider,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? textInverse,
    Color? skeletonBase,
    Color? skeletonHighlight,
    Color? shadow,
  }) {
    return AppColorsX(
      brand: brand ?? this.brand,
      onBrand: onBrand ?? this.onBrand,
      brandSurface: brandSurface ?? this.brandSurface,
      onBrandSurface: onBrandSurface ?? this.onBrandSurface,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      accentSurface: accentSurface ?? this.accentSurface,
      onAccentSurface: onAccentSurface ?? this.onAccentSurface,
      success: success ?? this.success,
      successSurface: successSurface ?? this.successSurface,
      onSuccessSurface: onSuccessSurface ?? this.onSuccessSurface,
      warning: warning ?? this.warning,
      warningSurface: warningSurface ?? this.warningSurface,
      onWarningSurface: onWarningSurface ?? this.onWarningSurface,
      danger: danger ?? this.danger,
      dangerSurface: dangerSurface ?? this.dangerSurface,
      onDangerSurface: onDangerSurface ?? this.onDangerSurface,
      info: info ?? this.info,
      infoSurface: infoSurface ?? this.infoSurface,
      onInfoSurface: onInfoSurface ?? this.onInfoSurface,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceMuted: surfaceMuted ?? this.surfaceMuted,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      divider: divider ?? this.divider,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      textInverse: textInverse ?? this.textInverse,
      skeletonBase: skeletonBase ?? this.skeletonBase,
      skeletonHighlight: skeletonHighlight ?? this.skeletonHighlight,
      shadow: shadow ?? this.shadow,
    );
  }

  @override
  AppColorsX lerp(ThemeExtension<AppColorsX>? other, double t) {
    if (other is! AppColorsX) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColorsX(
      brand: c(brand, other.brand),
      onBrand: c(onBrand, other.onBrand),
      brandSurface: c(brandSurface, other.brandSurface),
      onBrandSurface: c(onBrandSurface, other.onBrandSurface),
      accent: c(accent, other.accent),
      onAccent: c(onAccent, other.onAccent),
      accentSurface: c(accentSurface, other.accentSurface),
      onAccentSurface: c(onAccentSurface, other.onAccentSurface),
      success: c(success, other.success),
      successSurface: c(successSurface, other.successSurface),
      onSuccessSurface: c(onSuccessSurface, other.onSuccessSurface),
      warning: c(warning, other.warning),
      warningSurface: c(warningSurface, other.warningSurface),
      onWarningSurface: c(onWarningSurface, other.onWarningSurface),
      danger: c(danger, other.danger),
      dangerSurface: c(dangerSurface, other.dangerSurface),
      onDangerSurface: c(onDangerSurface, other.onDangerSurface),
      info: c(info, other.info),
      infoSurface: c(infoSurface, other.infoSurface),
      onInfoSurface: c(onInfoSurface, other.onInfoSurface),
      background: c(background, other.background),
      surface: c(surface, other.surface),
      surfaceMuted: c(surfaceMuted, other.surfaceMuted),
      border: c(border, other.border),
      borderStrong: c(borderStrong, other.borderStrong),
      divider: c(divider, other.divider),
      textPrimary: c(textPrimary, other.textPrimary),
      textSecondary: c(textSecondary, other.textSecondary),
      textTertiary: c(textTertiary, other.textTertiary),
      textInverse: c(textInverse, other.textInverse),
      skeletonBase: c(skeletonBase, other.skeletonBase),
      skeletonHighlight: c(skeletonHighlight, other.skeletonHighlight),
      shadow: c(shadow, other.shadow),
    );
  }
}

/// `context.colors.success` — the ergonomic accessor screens use.
extension AppColorsContext on BuildContext {
  AppColorsX get colors =>
      Theme.of(this).extension<AppColorsX>() ?? AppColorsX.light;
}
