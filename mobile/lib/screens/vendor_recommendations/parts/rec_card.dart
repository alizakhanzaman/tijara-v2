part of '../vendor_recommendations_screen.dart';

/// One recommendation card (WhyBanner, override).
class _RecCard extends StatelessWidget {
  const _RecCard({required this.rec, required this.onOverride});
  final Map<String, dynamic> rec;
  final VoidCallback onOverride;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final r = rec;
    final product = (r['product'] as Map?)?.cast<String, dynamic>();
    final vendor = (r['vendor'] as Map?)?.cast<String, dynamic>();
    final overridden = (r['overridden_vendor'] as Map?)
        ?.cast<String, dynamic>();
    final name = product?['product_name']?.toString() ?? '—';
    final aiVendor = vendor?['vendor_name']?.toString() ?? '—';
    // composite_score is a Prisma Decimal → arrives as a String; parse, don't cast.
    final score = num.tryParse(
      '${vendor?['composite_score'] ?? ''}',
    )?.toDouble();
    final justification = r['justification']?.toString() ?? '';
    final isOverridden = r['is_overridden'] == true;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: AppTypography.titleMedium.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.md),
          // AI pick.
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 16, color: c.brand),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'AI pick: $aiVendor'
                  '${score != null ? '  ·  ${score.toStringAsFixed(0)}/100' : ''}',
                  style: AppTypography.titleSmall.copyWith(
                    color: isOverridden ? c.textTertiary : c.brand,
                    decoration: isOverridden
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
              ),
            ],
          ),
          if (isOverridden && overridden != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  Icons.person_pin_circle_rounded,
                  size: 16,
                  color: c.success,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Your choice: ${overridden['vendor_name'] ?? '—'}',
                    style: AppTypography.titleSmall.copyWith(color: c.success),
                  ),
                ),
              ],
            ),
          ],
          if (justification.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            // Transparency: why the AI picked this vendor (the justification it
            // already produced), in the shared "why" banner used across the
            // vendor / bundle / promotion suggestion screens.
            WhyBanner(
              reason: justification,
              title: 'Why this vendor?',
              footnote:
                  'Based on your vendor scores — cost, quality and delivery time.',
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Text(
                shortDateTime(r['generated_at']),
                style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: onOverride,
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: Text(isOverridden ? 'Change choice' : 'Override'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
