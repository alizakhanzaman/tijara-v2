import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  Map<String, dynamic>? _profile;
  bool _loading = true;
  Object? _error;

  int _totalProducts = 0;
  int _lowStock = 0;
  int _unread = 0;
  num _revenue = 0;
  int _orderCount = 0;
  bool _analyticsLoaded = false;
  // Onboarding nudge — shown while the shop or first product is missing.
  bool _hasShop = true;
  bool _setupDismissed = false;
  bool get _setupIncomplete =>
      !_setupDismissed && (!_hasShop || _totalProducts == 0);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Profile is required (drives the greeting); the rest is best-effort so a
      // single failing stat never blocks the whole dashboard.
      final p = await retailerService.getProfile();
      int total = 0, low = 0, unread = 0;
      try {
        final products = await productService.listProducts();
        total = products.length;
        low = products.where((pr) {
          final qty = (pr['stock_quantity'] as num?)?.toInt() ?? 0;
          final th = (pr['low_stock_threshold'] as num?)?.toInt() ?? 0;
          return qty <= th;
        }).length;
      } catch (_) {}
      try {
        unread = await notificationService.unreadCount();
      } catch (_) {}
      bool hasShop = true;
      try {
        await shopService.getShop(); // 404 (no shop yet) → onboarding nudge
      } catch (_) {
        hasShop = false;
      }
      num revenue = 0;
      int orders = 0;
      bool analyticsOk = false;
      try {
        final kpis = await analyticsService.getKpis();
        revenue = (kpis['total_revenue'] as num?) ?? 0;
        orders = ((kpis['order_count'] as num?) ?? 0).toInt();
        analyticsOk = true;
      } catch (_) {}
      setState(() {
        _profile = p;
        _totalProducts = total;
        _lowStock = low;
        _unread = unread;
        _revenue = revenue;
        _orderCount = orders;
        _analyticsLoaded = analyticsOk;
        _hasShop = hasShop;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  String get _businessName {
    final profile = _profile?['profile'] as Map?;
    return (profile?['business_name'] as String?) ?? 'Your shop';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Home'),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            icon: Badge(
              isLabelVisible: _unread > 0,
              label: Text('$_unread'),
              child: const Icon(Icons.notifications_outlined),
            ),
            onPressed: () async {
              await context.push('/notifications');
              _load();
            },
          ),
        ],
      ),
      body: AppRefresh(
        onRefresh: _load,
        child: _loading
            ? const _DashboardSkeleton()
            : _error != null
            ? ErrorStateView(error: _error!, onRetry: _load)
            : ListView(
                padding: AppSpacing.screen,
                children: [
                  Text(
                    'Welcome back',
                    style: AppTypography.bodyMedium.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  Text(
                    _businessName,
                    style: AppTypography.headlineLarge.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  if (authController.fullName.isNotEmpty)
                    Text(
                      authController.fullName,
                      style: AppTypography.bodySmall.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                  const SizedBox(height: AppSpacing.lg),
                  if (_setupIncomplete) ...[
                    _setupCard(context),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  _kpiGrid(context),
                  if (_lowStock > 0) ...[
                    const SizedBox(height: AppSpacing.md),
                    InfoBanner(
                      tone: PillTone.warning,
                      message:
                          '$_lowStock product${_lowStock == 1 ? '' : 's'} at or below '
                          'the low-stock threshold — review your catalog.',
                      trailing: TextButton(
                        onPressed: () => context.go('/products'),
                        child: const Text('View'),
                      ),
                    ),
                  ],
                  const SectionHeader('Quick actions'),
                  _quickActions(context),
                  const SizedBox(height: AppSpacing.lg),
                ],
              ),
      ),
    );
  }

  /// Guided-onboarding nudge — appears while the shop or first product is
  /// missing. Opens the wizard; dismissible for the session.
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
            child: const Icon(
              Icons.rocket_launch_rounded,
              color: Colors.white,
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
            onPressed: () => setState(() => _setupDismissed = true),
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

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.index,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.format,
    this.placeholder,
    this.warn = false,
  });
  final int index;
  final IconData icon;
  final String label;

  /// Numeric value to roll up to; null renders [placeholder] (e.g. '—').
  final num? value;
  final String Function(num)? format;
  final String? placeholder;
  final VoidCallback onTap;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tint = warn ? c.warning : c.brand;
    final tintSurface = warn ? c.warningSurface : c.brandSurface;
    final numericStyle = AppTypography.numeric(
      24,
      color: warn ? c.warning : c.textPrimary,
    );
    // KPI reveal — reference integration for flutter_animate. Same fade+rise as
    // the legacy `Entrance` (which the Quick-actions grid below still uses), so
    // the two grids can be A/B-compared in profile mode. See widgets/motion/
    // entrance_fx.dart.
    return EntranceFx(
      index: index,
      child: AppCard(
        padding: const EdgeInsets.all(AppSpacing.md),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: tintSurface,
                borderRadius: AppRadius.smAll,
              ),
              child: Icon(icon, color: tint, size: 17),
            ),
            const Spacer(),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: value == null
                  ? Text(placeholder ?? '—', style: numericStyle)
                  : AnimatedCounter(
                      value: value!,
                      format: format ?? (n) => '${n.round()}',
                      style: numericStyle,
                    ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.labelMedium.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.index,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final int index;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Entrance(
      index: index,
      child: AppCard(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        onTap: onTap,
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: c.brandSurface,
                borderRadius: AppRadius.mdAll,
              ),
              child: Icon(icon, size: 18, color: c.brand),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashboardSkeleton extends StatelessWidget {
  const _DashboardSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: [
        const Skeleton(width: 100, height: 12),
        const SizedBox(height: 10),
        const Skeleton(width: 200, height: 26),
        const SizedBox(height: AppSpacing.xl),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: AppSpacing.md,
          crossAxisSpacing: AppSpacing.md,
          childAspectRatio: 1.65,
          children: List.generate(
            4,
            (_) => const AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Skeleton(width: 30, height: 30, radius: 8),
                  Spacer(),
                  Skeleton(width: 60, height: 22),
                  SizedBox(height: 6),
                  Skeleton(width: 50, height: 11),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
