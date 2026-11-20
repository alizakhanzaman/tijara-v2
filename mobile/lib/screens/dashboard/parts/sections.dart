part of '../dashboard_screen.dart';

/// Setup nudge, KPI grid and quick actions.
extension _DashboardSections on _DashboardScreenState {
  Widget _setupCard(BuildContext context) {
    final c = context.colors;
    return AppCard(
      color: c.brandSurface,
      borderColor: c.brand.withValues(alpha: 0.3),
      onTap: () async {
        await context.push('/onboarding');
        _load();
      },
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: c.brand,
              borderRadius: AppRadius.mdAll,
            ),
            child: Icon(
              Icons.rocket_launch_rounded,
              color: c.onBrand,
              size: 20,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Finish setting up your shop',
                  style: AppTypography.titleSmall.copyWith(
                    color: c.onBrandSurface,
                  ),
                ),
                Text(
                  'Logo, brand colour, channels & your first product.',
                  style: AppTypography.bodySmall.copyWith(
                    color: c.onBrandSurface.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Dismiss',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close_rounded, size: 18, color: c.onBrandSurface),
            onPressed: () => _set(() => _setupDismissed = true),
          ),
        ],
      ),
    );
  }

  Widget _kpiGrid(BuildContext context) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: AppSpacing.md,
      crossAxisSpacing: AppSpacing.md,
      childAspectRatio: 1.65,
      children: [
        _StatCard(
          index: 0,
          icon: Icons.inventory_2_outlined,
          label: 'Products',
          value: _totalProducts,
          onTap: () => context.go('/products'),
        ),
        _StatCard(
          index: 1,
          icon: Icons.warning_amber_rounded,
          label: 'Low stock',
          value: _lowStock,
          warn: _lowStock > 0,
          onTap: () => context.go('/products'),
        ),
        _StatCard(
          index: 2,
          icon: Icons.notifications_active_outlined,
          label: 'Unread alerts',
          value: _unread,
          warn: _unread > 0,
          onTap: () async {
            await context.push('/notifications');
            _load();
          },
        ),
        _StatCard(
          index: 3,
          icon: Icons.payments_outlined,
          label: _analyticsLoaded
              ? 'Revenue · $_orderCount order(s)'
              : 'Revenue',
          value: _analyticsLoaded ? _revenue : null,
          format: moneyCompact,
          placeholder: '—',
          onTap: () async {
            await context.push('/analytics');
            _load();
          },
        ),
      ],
    );
  }

  Widget _quickActions(BuildContext context) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: AppSpacing.md,
      crossAxisSpacing: AppSpacing.md,
      childAspectRatio: 2.6,
      children: [
        _ActionTile(
          index: 0,
          icon: Icons.bar_chart_rounded,
          label: 'Analytics',
          onTap: () => context.push('/analytics'),
        ),
        _ActionTile(
          index: 1,
          icon: Icons.auto_awesome_rounded,
          label: 'AI Marketing',
          onTap: () => context.push('/marketing'),
        ),
        _ActionTile(
          index: 2,
          icon: Icons.local_offer_rounded,
          label: 'Promotions',
          onTap: () => context.push('/promotions'),
        ),
        _ActionTile(
          index: 3,
          icon: Icons.insights_rounded,
          label: 'Forecasting',
          onTap: () => context.push('/forecasting/recommendations'),
        ),
      ],
    );
  }
}
