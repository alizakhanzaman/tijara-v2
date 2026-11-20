import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import 'app_card.dart';
import 'status_pill.dart';

/// One fact shown in a [SummaryHeaderCard] (e.g. "Price · Rs. 450").
class SummaryFact {
  const SummaryFact(this.label, this.value, {this.tone, this.icon});

  final String label;
  final String value;

  /// Optional emphasis — e.g. [PillTone.danger] for a low-stock count.
  final PillTone? tone;
  final IconData? icon;
}

/// "Summary first" header for a detail screen: the 3–4 facts a shopkeeper
/// needs most, at a glance, above everything else.
///
/// Leading photo/icon, an eyebrow ("Product", "Vendor"), a title (≤2 lines),
/// an optional trailing status pill, a wrap of [facts] and optional [footer]
/// content (banners, a button).
class SummaryHeaderCard extends StatelessWidget {
  const SummaryHeaderCard({
    super.key,
    required this.title,
    this.eyebrow,
    this.leading,
    this.status,
    this.facts = const [],
    this.footer,
  });

  final String title;
  final String? eyebrow;
  final Widget? leading;
  final Widget? status;
  final List<SummaryFact> facts;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (leading != null) ...[
                leading!,
                const SizedBox(width: AppSpacing.md),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (eyebrow != null)
                      Text(
                        eyebrow!.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.labelSmall.copyWith(
                          color: c.brand,
                        ),
                      ),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.titleLarge.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              if (status != null) ...[
                const SizedBox(width: AppSpacing.sm),
                status!,
              ],
            ],
          ),
          if (facts.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [for (final f in facts) _FactChip(f)],
            ),
          ],
          if (footer != null) ...[
            const SizedBox(height: AppSpacing.md),
            footer!,
          ],
        ],
      ),
    );
  }
}

class _FactChip extends StatelessWidget {
  const _FactChip(this.fact);
  final SummaryFact fact;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (bg, fg) = switch (fact.tone) {
      PillTone.danger => (c.accentSurface, c.onAccentSurface),
      PillTone.warning => (c.warningSurface, c.onWarningSurface),
      PillTone.success => (c.successSurface, c.onSuccessSurface),
      PillTone.info => (c.infoSurface, c.onInfoSurface),
      PillTone.brand => (c.brandSurface, c.onBrandSurface),
      _ => (c.surfaceMuted, c.textPrimary),
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(color: bg, borderRadius: AppRadius.mdAll),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              fact.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.labelSmall.copyWith(
                color: fact.tone == null ? c.textSecondary : fg,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (fact.icon != null) ...[
                  Icon(fact.icon, size: 14, color: fg),
                  const SizedBox(width: AppSpacing.xs),
                ],
                Flexible(
                  child: Text(
                    fact.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.numeric(16, color: fg),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
