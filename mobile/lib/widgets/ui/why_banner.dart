import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import 'app_button.dart';

/// A consistent "why this was suggested" transparency banner used across the
/// AI recommendation screens (vendor picks, bundles, promotions). It surfaces the
/// reasoning the system ALREADY produced (vendor justification, Apriori
/// co-purchase metrics, promotion rationale) — it never invents an explanation.
///
/// Compact + always visible for trust, and tappable to open the full reason in a
/// dialog (so a long justification isn't lost to truncation). Render it only when
/// [reason] is non-empty, so a manual/retailer-authored item shows no faked "why".
class WhyBanner extends StatelessWidget {
  const WhyBanner({
    super.key,
    required this.reason,
    this.title = 'Why this suggestion?',
    this.footnote,
    this.maxLines = 3,
  });

  /// The plain-language reason (already produced by the recommendation logic).
  final String reason;

  /// Header label — e.g. "Why this vendor?".
  final String title;

  /// Optional source line shown in the expanded dialog (e.g. "Mined from your
  /// confirmed order history.").
  final String? footnote;

  /// How many lines of [reason] to show inline before truncating (full text is
  /// always available on tap).
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      onTap: () => _showWhyDialog(context),
      borderRadius: AppRadius.mdAll,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: c.infoSurface,
          borderRadius: AppRadius.mdAll,
          border: Border.all(color: c.info.withValues(alpha: 0.28)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lightbulb_outline_rounded, size: 18, color: c.info),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTypography.labelMedium.copyWith(
                      color: c.onInfoSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    reason,
                    maxLines: maxLines,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySmall.copyWith(
                      color: c.onInfoSurface,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: c.onInfoSurface.withValues(alpha: 0.55),
            ),
          ],
        ),
      ),
    );
  }

  void _showWhyDialog(BuildContext context) {
    final c = context.colors;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: c.infoSurface,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.lightbulb_outline_rounded, color: c.info, size: 26),
        ),
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              reason,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium.copyWith(
                color: c.textPrimary,
                height: 1.5,
              ),
            ),
            if (footnote != null && footnote!.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                footnote!,
                textAlign: TextAlign.center,
                style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
              ),
            ],
          ],
        ),
        actions: [
          AppButton(
            label: 'Got it',
            expand: false,
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }
}
