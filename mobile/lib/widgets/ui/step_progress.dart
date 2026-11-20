import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';

/// "Step 2 of 5 · Price & unit" with a segmented progress bar.
///
/// Done steps are bottle green, the current step is vermillion (the one accent
/// on a stepper screen) and upcoming steps are a bone hairline. Used by the
/// product-create stepper and the onboarding wizard.
class StepProgress extends StatelessWidget {
  const StepProgress({
    super.key,
    required this.current,
    required this.total,
    this.title,
    this.showLabel = true,
  });

  /// Zero-based index of the current step.
  final int current;
  final int total;
  final String? title;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Semantics(
      label: 'Step ${current + 1} of $total${title == null ? '' : ', $title'}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (var i = 0; i < total; i++) ...[
                if (i > 0) const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: AnimatedContainer(
                    duration: reduce ? Duration.zero : AppMotion.base,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i < current
                          ? c.brand
                          : i == current
                          ? c.accent
                          : c.border,
                      borderRadius: AppRadius.pillAll,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (showLabel) ...[
            const SizedBox(height: AppSpacing.sm),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'Step ${current + 1} of $total',
                    style: AppTypography.labelMedium.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  if (title != null)
                    TextSpan(
                      text: '  ·  $title',
                      style: AppTypography.labelMedium.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}
