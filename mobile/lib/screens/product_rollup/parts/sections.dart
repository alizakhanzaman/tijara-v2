part of '../product_rollup_screen.dart';

/// Header, totals, granularity toggle, per-variant breakdown, promotions.
extension _RollupSections on _ProductRollupScreenState {
  Widget _header(BuildContext context, String name) {
    final c = context.colors;
    final count = (_data?['product']?['variant_count'] as num?)?.toInt() ?? 0;
    return AppCard(
      color: c.brandSurface,
      child: Row(
        children: [
          Icon(Icons.insights_rounded, color: c.brand, size: 22),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              'Combined across all $count variant${count == 1 ? '' : 's'} of $name.',
              style: AppTypography.bodySmall.copyWith(color: c.onBrandSurface),
            ),
          ),
        ],
      ),
    );
  }

  Widget _totals(BuildContext context) {
    final t = (_data?['totals'] as Map?)?.cast<String, dynamic>() ?? {};
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: AppSpacing.md,
      crossAxisSpacing: AppSpacing.md,
      childAspectRatio: 1.55,
      children: [
        _StatTile(
          icon: Icons.shopping_bag_outlined,
          label: 'Units sold',
          value: (t['units_sold'] as num?) ?? 0,
        ),
        _StatTile(
          icon: Icons.payments_outlined,
          label: 'Revenue',
          value: (t['revenue'] as num?) ?? 0,
          format: moneyCompact,
        ),
        _StatTile(
          icon: Icons.receipt_long_outlined,
          label: 'Orders',
          value: (t['order_count'] as num?) ?? 0,
        ),
        _StatTile(
          icon: Icons.inventory_2_outlined,
          label: 'In stock',
          value: (t['current_stock'] as num?) ?? 0,
        ),
      ],
    );
  }

  Widget _granularityToggle(BuildContext context) {
    return SegmentedButton<String>(
      showSelectedIcon: false,
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        textStyle: WidgetStatePropertyAll(AppTypography.labelSmall),
      ),
      segments: const [
        ButtonSegment(value: 'day', label: Text('Daily')),
        ButtonSegment(value: 'week', label: Text('Weekly')),
      ],
      selected: {_granularity},
      onSelectionChanged: (s) {
        _set(() => _granularity = s.first);
        _load();
      },
    );
  }

  Widget _variantBreakdown(BuildContext context) {
    final c = context.colors;
    final variants = _variants;
    if (variants.isEmpty) {
      return AppCard(
        child: Text(
          'No variants to break down.',
          style: AppTypography.bodySmall.copyWith(color: c.textTertiary),
        ),
      );
    }
    final maxUnits = variants.fold<int>(
      0,
      (m, v) => ((v['units_sold'] as num?)?.toInt() ?? 0) > m
          ? (v['units_sold'] as num).toInt()
          : m,
    );
    return AppCard(
      child: Column(
        children: [
          for (var i = 0; i < variants.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Divider(height: 1, color: c.divider),
              ),
            _variantRow(context, variants[i], maxUnits),
          ],
        ],
      ),
    );
  }

  Widget _variantRow(
    BuildContext context,
    Map<String, dynamic> v,
    int maxUnits,
  ) {
    final c = context.colors;
    final units = (v['units_sold'] as num?)?.toInt() ?? 0;
    final revenue = v['revenue'];
    final stock = (v['current_stock'] as num?)?.toInt() ?? 0;
    final low = v['low_stock'] == true;
    final pct = num.tryParse('${v['discount_percent'] ?? ''}');
    final frac = maxUnits == 0 ? 0.0 : (units / maxUnits).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                (v['label']?.toString().isNotEmpty ?? false)
                    ? v['label'].toString()
                    : (v['product_name']?.toString() ?? '—'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
              ),
            ),
            if (pct != null) ...[
              StatusPill(
                '🏷 ${pct % 1 == 0 ? pct.toInt() : pct}%',
                tone: PillTone.brand,
                dot: false,
                dense: true,
              ),
              const SizedBox(width: AppSpacing.sm),
            ],
            Text(
              '$units sold',
              style: AppTypography.labelMedium.copyWith(color: c.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: AppRadius.pillAll,
          child: LinearProgressIndicator(
            value: frac == 0 ? null : frac,
            minHeight: 9,
            backgroundColor: c.surfaceMuted,
            color: c.chartPrimary,
            // A zero-units variant shows an empty track (indeterminate off).
            valueColor: frac == 0
                ? AlwaysStoppedAnimation(c.surfaceMuted)
                : null,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${money(revenue)} · $stock in stock${low ? ' · low' : ''}',
          style: AppTypography.labelSmall.copyWith(
            color: low ? c.danger : c.textTertiary,
          ),
        ),
      ],
    );
  }

  Widget _promotionsCard(BuildContext context) {
    final c = context.colors;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final p in _promotions)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Row(
                children: [
                  Icon(Icons.local_offer_rounded, size: 16, color: c.brand),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      p['label']?.toString() ?? '—',
                      style: AppTypography.bodyMedium.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    money(p['price']),
                    style: AppTypography.bodySmall.copyWith(
                      color: c.textTertiary,
                      decoration: TextDecoration.lineThrough,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    money(p['discounted_price']),
                    style: AppTypography.titleSmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
