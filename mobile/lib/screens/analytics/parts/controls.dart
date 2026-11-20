part of '../analytics_screen.dart';

/// Date-range presets and the KPI grid.
extension _AnalyticsControls on _AnalyticsScreenState {
  Widget _rangeSelector(BuildContext context) {
    final c = context.colors;
    return Row(
      children: [
        for (final r in const [
          ('week', 'This week'),
          ('month', 'This month'),
          ('all', 'All time'),
        ])
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: GestureDetector(
              onTap: () {
                _set(() => _range = r.$1);
                _load();
              },
              child: AnimatedContainer(
                duration: AppMotion.fast,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: _range == r.$1 ? c.brand : c.surface,
                  borderRadius: AppRadius.pillAll,
                  border: Border.all(
                    color: _range == r.$1 ? c.brand : c.border,
                  ),
                ),
                child: Text(
                  r.$2,
                  style: AppTypography.labelMedium.copyWith(
                    color: _range == r.$1 ? c.onBrand : c.textSecondary,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _kpiGrid() {
    final k = _kpis ?? const {};
    num n(String key) => (k[key] as num?) ?? 0;
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: AppSpacing.md,
      crossAxisSpacing: AppSpacing.md,
      childAspectRatio: 1.65,
      children: [
        _Kpi(
          index: 0,
          icon: Icons.payments_outlined,
          label: 'Revenue',
          value: n('total_revenue'),
          format: money,
        ),
        _Kpi(
          index: 1,
          icon: Icons.receipt_long_outlined,
          label: 'Orders',
          value: n('order_count'),
          format: (v) => '${v.round()}',
        ),
        _Kpi(
          index: 2,
          icon: Icons.trending_up_rounded,
          label: 'Avg order',
          value: n('average_order_value'),
          format: money,
        ),
        _Kpi(
          index: 3,
          icon: Icons.inventory_2_outlined,
          label: 'Items sold',
          value: n('total_items_sold'),
          format: (v) => '${v.round()}',
        ),
      ],
    );
  }
}
