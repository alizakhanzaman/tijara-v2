import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';

/// The Tijara brandmark: a rounded gradient tile with the Arabic tāʼ (ت, the
/// initial of "tijāra" / تجارة, meaning trade). Used on auth screens and as a
/// header lockup.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 56, this.showWordmark = false});

  final double size;
  final bool showWordmark;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tile = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            c.brand,
            Color.lerp(c.brand, AppColors.brand900, c.isDark ? 0.6 : 0.5)!,
          ],
        ),
        borderRadius: BorderRadius.circular(size * 0.28),
        boxShadow: AppElevation.level2,
      ),
      alignment: Alignment.center,
      child: Text(
        'ت',
        style: TextStyle(
          color: c.onBrand,
          fontSize: size * 0.5,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );

    if (!showWordmark) return tile;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        tile,
        const SizedBox(width: AppSpacing.md),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tijara',
              style: AppTypography.headlineMedium.copyWith(
                color: c.textPrimary,
              ),
            ),
            Text(
              'Retailer',
              style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
            ),
          ],
        ),
      ],
    );
  }
}
