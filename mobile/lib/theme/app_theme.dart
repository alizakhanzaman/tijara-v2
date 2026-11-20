import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_colors.dart';
import 'app_colors_x.dart';
import 'app_dimens.dart';
import 'app_typography.dart';

/// Tijara design system — the composed [ThemeData] for light and dark.
///
/// Both are built by [_build] from a Material [ColorScheme] + the brightness's
/// [AppColorsX] semantic set, so component styling stays identical across
/// themes and only the tokens change. Screens read `Theme.of(context)` for the
/// scheme/text and `context.colors` for semantic colors.
class AppTheme {
  AppTheme._();

  static ThemeData get light => _build(
    brightness: Brightness.light,
    c: AppColorsX.light,
    scheme: _lightScheme,
  );

  static ThemeData get dark => _build(
    brightness: Brightness.dark,
    c: AppColorsX.dark,
    scheme: _darkScheme,
  );

  static const _lightScheme = ColorScheme(
    brightness: Brightness.light,
    primary: AppColors.primary,
    onPrimary: AppColors.onPrimary,
    primaryContainer: AppColors.primarySurface,
    onPrimaryContainer: AppColors.onPrimarySurface,
    secondary: AppColors.accent,
    onSecondary: AppColors.onAccent,
    secondaryContainer: AppColors.accentSurface,
    onSecondaryContainer: AppColors.onAccentSurface,
    tertiary: AppColors.info,
    onTertiary: AppColors.white,
    error: AppColors.error,
    onError: AppColors.white,
    errorContainer: AppColors.errorSurface,
    onErrorContainer: AppColors.onErrorSurface,
    surface: AppColors.surface,
    onSurface: AppColors.textPrimary,
    surfaceContainerLowest: AppColors.surface,
    surfaceContainerLow: AppColors.background,
    surfaceContainer: AppColors.background,
    surfaceContainerHigh: AppColors.neutral100,
    surfaceContainerHighest: AppColors.neutral100,
    onSurfaceVariant: AppColors.textSecondary,
    outline: AppColors.border,
    outlineVariant: AppColors.neutral100,
    shadow: AppColors.shadow,
    scrim: AppColors.shadow,
    inverseSurface: AppColors.neutral900,
    onInverseSurface: AppColors.neutral50,
    inversePrimary: AppColors.brand200,
  );

  static const _darkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFF5FBF98),
    onPrimary: Color(0xFF0E1512),
    primaryContainer: Color(0xFF0F2E23),
    onPrimaryContainer: AppColors.brand200,
    secondary: Color(0xFFF26B4F),
    onSecondary: Color(0xFF1A0904),
    secondaryContainer: Color(0xFF3A1A12),
    onSecondaryContainer: AppColors.accent100,
    tertiary: Color(0xFF7FAAD0),
    onTertiary: Color(0xFF0B1722),
    error: Color(0xFFE8677A),
    onError: Color(0xFF2A0B10),
    errorContainer: Color(0xFF36161C),
    onErrorContainer: Color(0xFFF5B8C1),
    surface: Color(0xFF16201C),
    onSurface: Color(0xFFEDE6D8),
    surfaceContainerLowest: Color(0xFF0E1512),
    surfaceContainerLow: Color(0xFF121B17),
    surfaceContainer: Color(0xFF16201C),
    surfaceContainerHigh: Color(0xFF1C2722),
    surfaceContainerHighest: Color(0xFF22302A),
    onSurfaceVariant: Color(0xFFB9B3A6),
    outline: Color(0xFF26332D),
    outlineVariant: Color(0xFF1C2722),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFFEDE6D8),
    onInverseSurface: AppColors.neutral900,
    inversePrimary: AppColors.brand600,
  );

  /// App-bar background / foreground for a palette — shared with [OnAppBar] so
  /// widgets placed in the bar (spinners, text buttons, switches) match it.
  /// "Modern Bazaar": detail screens get a clean BONE bar (the green lives in
  /// heroes, the bottom nav and primary actions instead of heavy bars).
  static Color appBarBg(AppColorsX c) => c.background;
  static Color appBarFg(AppColorsX c) => c.textPrimary;

  /// Dark bottle-green bottom navigation (MOYA's grounding dark bar).
  static Color navBg(AppColorsX c) =>
      c.isDark ? c.brandSurface : const Color(0xFF00452F);
  static const Color navInk = Color(0xFFF5F0E6);

  static ThemeData _build({
    required Brightness brightness,
    required AppColorsX c,
    required ColorScheme scheme,
  }) {
    // Base scale, recolored for the brightness. Captions/labels stay muted.
    final base = AppTypography.textTheme.apply(
      bodyColor: c.textPrimary,
      displayColor: c.textPrimary,
    );
    final text = base.copyWith(
      bodySmall: base.bodySmall?.copyWith(color: c.textSecondary),
      labelSmall: base.labelSmall?.copyWith(color: c.textSecondary),
    );

    UnderlineInputBorder pill(Color color, [double width = 1]) =>
        UnderlineInputBorder(
          borderRadius: const BorderRadius.all(Radius.circular(24)),
          borderSide: width == 0
              ? BorderSide.none
              : BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.background,
      canvasColor: c.background,
      textTheme: text,
      splashFactory: InkSparkle.splashFactory,
      dividerColor: c.divider,
      extensions: [c],

      // Clean bone app bar; the back button is a soft green circle chip
      // (see actionIconTheme) — the plant reference.
      appBarTheme: AppBarTheme(
        backgroundColor: appBarBg(c),
        surfaceTintColor: Colors.transparent,
        foregroundColor: appBarFg(c),
        elevation: 0,
        scrolledUnderElevation: 0.6,
        shadowColor: c.shadow.withValues(alpha: 0.2),
        centerTitle: false,
        systemOverlayStyle:
            (c.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
                .copyWith(statusBarColor: Colors.transparent),
        titleTextStyle: AppTypography.headlineMedium.copyWith(
          color: appBarFg(c),
        ),
        iconTheme: IconThemeData(color: c.brand),
        actionsIconTheme: IconThemeData(color: c.brand),
      ),

      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (context) => _BackChipIcon(c: c),
        closeButtonIconBuilder: (context) => _BackChipIcon(c: c, close: true),
      ),

      badgeTheme: BadgeThemeData(
        backgroundColor: c.accent,
        textColor: c.onAccent,
      ),

      cardTheme: CardThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.lgAll,
          side: BorderSide(color: c.border),
        ),
      ),

      dividerTheme: DividerThemeData(color: c.divider, thickness: 1, space: 1),

      // Soft tinted pill inputs (plant reference): a green-tinted fill with no
      // resting outline, a brand ring on focus. Radius 26 makes single-line
      // fields true pills while multi-line fields stay softly rounded.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.isDark ? c.surfaceMuted : c.brandSurface,
        isDense: false,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xl,
          vertical: AppSpacing.md,
        ),
        hintStyle: text.bodyMedium?.copyWith(color: c.textTertiary),
        labelStyle: text.bodyMedium?.copyWith(color: c.textSecondary),
        floatingLabelStyle: text.bodySmall?.copyWith(
          color: c.brand,
          fontWeight: FontWeight.w600,
        ),
        prefixIconColor: c.brand,
        suffixIconColor: c.textSecondary,
        // Filled "underline" borders keep the floating label INSIDE the
        // tinted pill; the resting line is invisible, focus/error draw a
        // brand/danger line along the rounded bottom edge.
        border: pill(Colors.transparent, 0),
        enabledBorder: pill(Colors.transparent, 0),
        disabledBorder: pill(Colors.transparent, 0),
        focusedBorder: pill(c.brand, 2),
        errorBorder: pill(c.danger, 1.4),
        focusedErrorBorder: pill(c.danger, 2),
        errorStyle: text.bodySmall?.copyWith(color: c.danger),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.brand,
          foregroundColor: c.onBrand,
          disabledBackgroundColor: c.border,
          disabledForegroundColor: c.textTertiary,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
          textStyle: AppTypography.labelLarge,
          shape: const StadiumBorder(),
          elevation: 0,
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.brand,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
          textStyle: AppTypography.labelLarge,
          side: BorderSide(color: c.borderStrong),
          shape: const StadiumBorder(),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.brand,
          textStyle: AppTypography.labelLarge,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
        ),
      ),

      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: c.brand,
        foregroundColor: c.onBrand,
        elevation: 2,
        highlightElevation: 4,
        extendedTextStyle: AppTypography.labelLarge,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.lgAll),
      ),

      chipTheme: ChipThemeData(
        backgroundColor: c.surfaceMuted,
        selectedColor: c.brandSurface,
        side: BorderSide(color: c.border),
        labelStyle: AppTypography.labelMedium.copyWith(color: c.textSecondary),
        secondaryLabelStyle: AppTypography.labelMedium,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.pillAll),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        showDragHandle: true,
        dragHandleColor: c.borderStrong,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetTop),
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.xlAll),
        titleTextStyle: AppTypography.titleLarge.copyWith(color: c.textPrimary),
        contentTextStyle: AppTypography.bodyMedium.copyWith(
          color: c.textSecondary,
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        // Inverse surface: green-black on light, bone on dark.
        backgroundColor: c.textPrimary,
        contentTextStyle: AppTypography.bodyMedium.copyWith(
          color: c.background,
        ),
        actionTextColor: c.isDark ? c.brand : AppColors.brand200,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
        insetPadding: const EdgeInsets.all(AppSpacing.lg),
      ),

      listTileTheme: ListTileThemeData(
        iconColor: c.textSecondary,
        textColor: c.textPrimary,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.xs,
        ),
      ),

      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: c.surface,
          foregroundColor: c.textSecondary,
          selectedBackgroundColor: c.brandSurface,
          selectedForegroundColor: c.onBrandSurface,
          side: BorderSide(color: c.border),
          textStyle: AppTypography.labelMedium,
        ),
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.brand,
        linearTrackColor: c.surfaceMuted,
        circularTrackColor: c.surfaceMuted,
      ),

      tabBarTheme: TabBarThemeData(
        labelColor: c.brand,
        unselectedLabelColor: c.textSecondary,
        labelStyle: AppTypography.titleSmall,
        unselectedLabelStyle: AppTypography.titleSmall,
        indicatorColor: c.brand,
        dividerColor: c.divider,
      ),

      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: navBg(c),
        surfaceTintColor: Colors.transparent,
        indicatorColor: navInk.withValues(alpha: 0.16),
        shadowColor: c.shadow,
        elevation: 0,
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            color: s.contains(WidgetState.selected)
                ? navInk
                : navInk.withValues(alpha: 0.72),
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => AppTypography.labelSmall.copyWith(
            color: s.contains(WidgetState.selected)
                ? navInk
                : navInk.withValues(alpha: 0.72),
            fontWeight: s.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w600,
          ),
        ),
      ),

      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.onBrand : c.surface,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.brand : c.borderStrong,
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),

      iconTheme: IconThemeData(color: c.textSecondary),
      splashColor: c.brand.withValues(alpha: 0.06),
      highlightColor: c.brand.withValues(alpha: 0.04),
    );
  }
}

/// The back/close button drawn as a soft green circle chip (≥ 40dp visual,
/// inside the 48dp IconButton target).
class _BackChipIcon extends StatelessWidget {
  const _BackChipIcon({required this.c, this.close = false});
  final AppColorsX c;
  final bool close;

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    decoration: BoxDecoration(color: c.brandSurface, shape: BoxShape.circle),
    child: Icon(
      close ? Icons.close_rounded : Icons.arrow_back_ios_new_rounded,
      size: 17,
      color: c.isDark ? c.onBrandSurface : c.brand,
    ),
  );
}
