import 'package:flutter/material.dart';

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
    onTertiary: Colors.white,
    error: AppColors.error,
    onError: Colors.white,
    errorContainer: AppColors.errorSurface,
    onErrorContainer: AppColors.onErrorSurface,
    surface: AppColors.white,
    onSurface: AppColors.neutral900,
    surfaceContainerLowest: AppColors.white,
    surfaceContainerLow: AppColors.neutral50,
    surfaceContainer: AppColors.neutral50,
    surfaceContainerHigh: AppColors.neutral100,
    surfaceContainerHighest: AppColors.neutral100,
    onSurfaceVariant: AppColors.neutral500,
    outline: AppColors.neutral200,
    outlineVariant: AppColors.neutral100,
    shadow: AppColors.shadow,
    scrim: AppColors.shadow,
    inverseSurface: AppColors.neutral900,
    onInverseSurface: AppColors.white,
    inversePrimary: AppColors.brand200,
  );

  static const _darkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: AppColors.brand400,
    onPrimary: Color(0xFF03110D),
    primaryContainer: Color(0xFF10312B),
    onPrimaryContainer: AppColors.brand200,
    secondary: AppColors.accent300,
    onSecondary: AppColors.onAccent,
    secondaryContainer: Color(0xFF3A2E10),
    onSecondaryContainer: AppColors.accent200,
    tertiary: Color(0xFF5B9BE0),
    onTertiary: Color(0xFF06121F),
    error: Color(0xFFE5695F),
    onError: Color(0xFF2A0B09),
    errorContainer: Color(0xFF341A18),
    onErrorContainer: Color(0xFFF3B4B0),
    surface: Color(0xFF141B1E),
    onSurface: Color(0xFFEAF0F1),
    surfaceContainerLowest: Color(0xFF0C1113),
    surfaceContainerLow: Color(0xFF101618),
    surfaceContainer: Color(0xFF141B1E),
    surfaceContainerHigh: Color(0xFF1B2427),
    surfaceContainerHighest: Color(0xFF212B2E),
    onSurfaceVariant: Color(0xFFAEBABE),
    outline: Color(0xFF263033),
    outlineVariant: Color(0xFF1C2427),
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: Color(0xFFEAF0F1),
    onInverseSurface: AppColors.neutral900,
    inversePrimary: AppColors.brand600,
  );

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

    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide(color: color, width: width),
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

      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        surfaceTintColor: Colors.transparent,
        foregroundColor: c.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: AppTypography.headlineMedium.copyWith(
          color: c.textPrimary,
        ),
        iconTheme: IconThemeData(color: c.textPrimary),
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

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
        hintStyle: text.bodyMedium?.copyWith(color: c.textTertiary),
        labelStyle: text.bodyMedium?.copyWith(color: c.textSecondary),
        floatingLabelStyle: text.bodySmall?.copyWith(color: c.brand),
        prefixIconColor: c.textSecondary,
        suffixIconColor: c.textSecondary,
        border: border(c.border),
        enabledBorder: border(c.border),
        focusedBorder: border(c.brand, 1.6),
        errorBorder: border(c.danger),
        focusedErrorBorder: border(c.danger, 1.6),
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
          shape: RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
          elevation: 0,
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.brand,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
          textStyle: AppTypography.labelLarge,
          side: BorderSide(color: c.border),
          shape: RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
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
        backgroundColor: brightness == Brightness.light
            ? AppColors.neutral800
            : AppColors.neutral100,
        contentTextStyle: AppTypography.bodyMedium.copyWith(
          color: brightness == Brightness.light
              ? Colors.white
              : AppColors.neutral900,
        ),
        actionTextColor: brightness == Brightness.light
            ? AppColors.accent300
            : AppColors.brand600,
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
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: c.brandSurface,
        elevation: 0,
        height: 66,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            color: s.contains(WidgetState.selected)
                ? c.onBrandSurface
                : c.textTertiary,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => AppTypography.labelSmall.copyWith(
            color: s.contains(WidgetState.selected) ? c.brand : c.textTertiary,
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
