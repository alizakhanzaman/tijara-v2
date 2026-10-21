import 'package:flutter/material.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';
import 'vendors_list_screen.dart' show ScoreBadge;

/// Module 6 — vendor performance: composite score + cost/quality/delivery
/// breakdown, sorted by score desc (the API already returns them sorted).
class VendorPerformanceScreen extends StatefulWidget {
  const VendorPerformanceScreen({super.key});

  @override
  State<VendorPerformanceScreen> createState() =>
      _VendorPerformanceScreenState();
}

class _VendorPerformanceScreenState extends State<VendorPerformanceScreen> {
  List<Map<String, dynamic>> _vendors = [];
  bool _loading = true;
  Object? _error;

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
      final vendors = await analyticsService.getVendorPerformance();
      setState(() {
        _vendors = vendors;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  String _fmt(dynamic raw, {String suffix = ''}) {
    final n = num.tryParse('${raw ?? ''}');
    return n == null ? '—' : '${n.toStringAsFixed(n % 1 == 0 ? 0 : 2)}$suffix';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Vendor performance')),
      body: _loading
          ? const SkeletonList(itemCount: 5)
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : AppRefresh(
              onRefresh: _load,
              child: _vendors.isEmpty
                  ? const EmptyState(
                      icon: Icons.leaderboard_outlined,
                      title: 'No vendor scores yet',
                      message:
                          'Add vendors and their product offers to compare '
                          'performance across cost, quality and delivery.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.sm,
                        AppSpacing.lg,
                        AppSpacing.xl,
                      ),
                      itemCount: _vendors.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.md),
                      itemBuilder: (context, i) => Entrance(
                        index: i,
                        child: _card(context, _vendors[i], i + 1),
                      ),
                    ),
            ),
    );
  }

  Widget _card(BuildContext context, Map<String, dynamic> v, int rank) {
    final c = context.colors;
    // composite_score is a Prisma Decimal → arrives as a String; parse, don't cast.
    final score = num.tryParse('${v['composite_score'] ?? ''}') ?? 0;
    final pct = (score / 100).clamp(0.0, 1.0);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ScoreBadge(score: score, size: 46),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '#$rank',
                          style: AppTypography.labelSmall.copyWith(
                            color: c.textTertiary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            v['vendor_name']?.toString() ?? '—',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.titleMedium.copyWith(
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      // Bar fills in from zero on first render.
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0, end: pct),
                        duration: AppMotion.chart,
                        curve: AppMotion.standard,
                        builder: (context, v, _) => LinearProgressIndicator(
                          value: v,
                          minHeight: 6,
                          backgroundColor: c.surfaceMuted,
                          valueColor: AlwaysStoppedAnimation(c.brand),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Divider(color: c.divider, height: 1),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              _metric(
                context,
                Icons.sell_outlined,
                'Avg cost',
                money(v['cost_avg_price']),
              ),
              _metric(
                context,
                Icons.star_outline_rounded,
                'Avg quality',
                _fmt(v['quality_avg_rating'], suffix: '/5'),
              ),
              _metric(
                context,
                Icons.local_shipping_outlined,
                'Avg delivery',
                _fmt(v['delivery_avg_days'], suffix: 'd'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            '${v['product_count'] ?? 0} linked product(s)',
            style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
          ),
        ],
      ),
    );
  }

  Widget _metric(
    BuildContext context,
    IconData icon,
    String label,
    String value,
  ) {
    final c = context.colors;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 13, color: c.textTertiary),
              const SizedBox(width: 4),
              Text(
                value,
                style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
          ),
        ],
      ),
    );
  }
}
