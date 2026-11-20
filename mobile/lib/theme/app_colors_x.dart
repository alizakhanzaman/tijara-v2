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
    accent: AppColors.accent600,
    onAccent: AppColors.onAccent,
    accentSurface: AppColors.accent50,
    onAccentSurface: AppColors.accent700,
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
    background: AppColors.background,
    surface: AppColors.surface,
    surfaceMuted: AppColors.surfaceMuted,
    border: AppColors.border,
    borderStrong: AppColors.borderStrong,
    divider: AppColors.divider,
    textPrimary: AppColors.textPrimary,
    textSecondary: AppColors.textSecondary,
    textTertiary: AppColors.textTertiary,
    textInverse: AppColors.white,
    skeletonBase: AppColors.neutral100,
    skeletonHighlight: AppColors.neutral200,
    shadow: AppColors.shadow,
  );

  // Dark palette — a deep green-black ground with bone text; brand/semantic
  // hues lightened so they stay legible and keep working on a dark surface.
  static const _dBg = Color(0xFF0E1512);
  static const _dSurface = Color(0xFF16201C);
  static const _dSurfaceMuted = Color(0xFF121B17);
  static const _dBorder = Color(0xFF26332D);
  static const _dBorderStrong = Color(0xFF33433B);
  static const _dTextPrimary = Color(0xFFEDE6D8);
  static const _dTextSecondary = Color(0xFFB9B3A6);
  static const _dTextTertiary = Color(0xFF8E9087);

  static const dark = AppColorsX(
    brand: Color(0xFF5FBF98),
    onBrand: Color(0xFF0E1512),
    brandSurface: Color(0xFF0F2E23),
    onBrandSurface: AppColors.brand200,
    accent: Color(0xFFF26B4F),
    onAccent: Color(0xFF1A0904),
    accentSurface: Color(0xFF3A1A12),
    onAccentSurface: AppColors.accent100,
    success: Color(0xFF5CC48A),
    successSurface: Color(0xFF12301F),
    onSuccessSurface: Color(0xFFA9E4C1),
    warning: Color(0xFFE0A94A),
    warningSurface: Color(0xFF33260F),
    onWarningSurface: Color(0xFFF2D49C),
    danger: Color(0xFFE8677A),
    dangerSurface: Color(0xFF36161C),
    onDangerSurface: Color(0xFFF5B8C1),
    info: Color(0xFF7FAAD0),
    infoSurface: Color(0xFF142433),
    onInfoSurface: Color(0xFFB7D1EA),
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
    skeletonBase: Color(0xFF1C2722),
    skeletonHighlight: Color(0xFF26332D),
    shadow: Color(0xFF000000),
  );

  /// A readable foreground (near-white or green-black) for ANY fill colour —
  /// semantic fills, swatches, and the retailer's own chosen brand colour.
  static Color onColor(Color bg) {
    double ratio(Color a) {
      final la = a.computeLuminance(), lb = bg.computeLuminance();
      return (la > lb ? la + 0.05 : lb + 0.05) /
          (la > lb ? lb + 0.05 : la + 0.05);
    }

    return ratio(AppColors.white) >= ratio(AppColors.neutral900)
        ? AppColors.white
        : AppColors.neutral900;
  }

  // ---- Chart palette (derived; no new tokens) ----------------------------
  // Charts (analytics, forecast, roll-up, vendor-eval weights) read these so
  // every series stays on the same palette in light and dark.

  /// Primary series (actual sales / history) — bottle green.
  Color get chartPrimary => brand;

  /// Highlight series (forecast / emphasis) — vermillion, used sparingly.
  Color get chartHighlight => accent;

  /// A third, calm series (e.g. delivery weight) — slate blue.
  Color get chartSecondary => info;

  /// Grid lines — a bone-friendly hairline.
  Color get chartGrid => border.withValues(alpha: 0.6);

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
