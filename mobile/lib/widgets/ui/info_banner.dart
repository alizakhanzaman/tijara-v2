import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import 'status_pill.dart';

/// An inline semantic banner (info / success / warning / danger / brand) for
/// contextual messages within a screen — e.g. a stock-out risk warning, a
/// "pending approval" notice, an AI insight callout.
class InfoBanner extends StatelessWidget {
  const InfoBanner({
    super.key,
    required this.message,
    this.title,
    this.tone = PillTone.info,
    this.icon,
    this.trailing,
  });

  final String message;
  final String? title;
  final PillTone tone;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (bg, fg, iconColor) = switch (tone) {
      PillTone.success => (c.successSurface, c.onSuccessSurface, c.success),
      PillTone.warning => (c.warningSurface, c.onWarningSurface, c.warning),
      PillTone.danger => (c.dangerSurface, c.onDangerSurface, c.danger),
      PillTone.brand => (c.brandSurface, c.onBrandSurface, c.brand),
      PillTone.info ||
      PillTone.neutral => (c.infoSurface, c.onInfoSurface, c.info),
    };
    final resolvedIcon =
        icon ??
        switch (tone) {
          PillTone.success => Icons.check_circle_rounded,
          PillTone.warning => Icons.warning_amber_rounded,
          PillTone.danger => Icons.error_rounded,
          PillTone.brand => Icons.auto_awesome_rounded,
          _ => Icons.info_rounded,
        };

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppRadius.mdAll,
        border: Border.all(color: iconColor.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(resolvedIcon, size: 20, color: iconColor),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: AppTypography.titleSmall.copyWith(color: fg),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  message,
                  style: AppTypography.bodySmall.copyWith(
                    color: fg,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.sm),
            trailing!,
          ],
        ],
      ),
    );
  }
}
