import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

/// Module 6 — analytics dashboard: KPI cards + sales-trend chart with a
/// date-range preset filter, plus a link to vendor performance.
class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  // Presets → from/to (all-time = no bounds). 'to' is left open (up to now).
  String _range = 'all'; // 'week' | 'month' | 'all'
  String _granularity = 'day'; // 'day' | 'week'

  Map<String, dynamic>? _kpis;
  List<Map<String, dynamic>> _points = [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _two(int v) => v.toString().padLeft(2, '0');
  String _d(DateTime dt) => '${dt.year}-${_two(dt.month)}-${_two(dt.day)}';

  String? _fromForRange() {
    final now = DateTime.now();
    switch (_range) {
      case 'week':
        return _d(now.subtract(Duration(days: now.weekday - 1))); // Monday
      case 'month':
        return _d(DateTime(now.year, now.month, 1));
      default:
        return null; // all time
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final from = _fromForRange();
      final results = await Future.wait([
        analyticsService.getKpis(from: from),
        analyticsService.getSalesTrend(granularity: _granularity, from: from),
      ]);
      setState(() {
        _kpis = results[0] as Map<String, dynamic>;
        _points = results[1] as List<Map<String, dynamic>>;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Analytics')),
      body: AppRefresh(
        onRefresh: _load,
        child: ListView(
          padding: AppSpacing.screen,
          children: [
            // Date-range presets (apply to KPIs + trend).
            _rangeSelector(context),
            const SizedBox(height: AppSpacing.lg),
            if (_loading)
              const _AnalyticsSkeleton()
            else if (_error != null)
              AppCard(
                color: context.colors.dangerSurface,
                borderColor: context.colors.danger.withValues(alpha: 0.3),
                child: Row(
                  children: [
                    Icon(Icons.error_rounded, color: context.colors.danger),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Text(
                        errorText(_error!),
                        style: AppTypography.bodySmall.copyWith(
                          color: context.colors.onDangerSurface,
                        ),
                      ),
                    ),
                    TextButton(onPressed: _load, child: const Text('Retry')),
                  ],
                ),
              )
            else ...[
              _kpiGrid(),
              const SizedBox(height: AppSpacing.xl),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Sales trend',
                      style: AppTypography.titleMedium.copyWith(
                        color: context.colors.textPrimary,
                      ),
                    ),
                  ),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'day', label: Text('Day')),
                      ButtonSegment(value: 'week', label: Text('Week')),
                    ],
                    selected: {_granularity},
                    onSelectionChanged: (s) {
                      setState(() => _granularity = s.first);
                      _load();
                    },
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              _trendChart(),
              const SizedBox(height: AppSpacing.xl),
              AppCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                onTap: () => context.push('/analytics/vendors'),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: context.colors.brandSurface,
                        borderRadius: AppRadius.mdAll,
                      ),
                      child: Icon(
                        Icons.local_shipping_outlined,
                        color: context.colors.brand,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Vendor performance',
                            style: AppTypography.titleSmall.copyWith(
                              color: context.colors.textPrimary,
                            ),
                          ),
                          Text(
                            'Scores + cost/quality/delivery breakdown',
                            style: AppTypography.labelSmall.copyWith(
                              color: context.colors.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: context.colors.textTertiary,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
            ],
          ],
        ),
      ),
    );
  }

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
                setState(() => _range = r.$1);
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

  Widget _trendChart() {
    final c = context.colors;
    if (_points.isEmpty) {
      return AppCard(
        child: SizedBox(
          height: 180,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.show_chart_rounded, color: c.textTertiary, size: 32),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'No confirmed sales in this range.',
                  style: AppTypography.bodySmall.copyWith(
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final spots = <FlSpot>[];
    for (var i = 0; i < _points.length; i++) {
      spots.add(
        FlSpot(i.toDouble(), (_points[i]['revenue'] as num?)?.toDouble() ?? 0),
      );
    }
    final maxY = spots.map((s) => s.y).fold<double>(0, (m, y) => y > m ? y : m);

    return AppCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      child: SizedBox(
        height: 220,
        child: ChartReveal(
          builder: (context, t) {
            final revSpots = spots.length < 2
                ? spots
                : revealLineSpots(
                    spots,
                    t,
                    minX: spots.first.x,
                    maxX: spots.last.x,
                  );
            return LineChart(
              duration: t < 1.0 ? Duration.zero : AppMotion.chart,
              curve: AppMotion.standard,
              LineChartData(
                minY: 0,
                maxY: maxY == 0 ? 1 : maxY * 1.2,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) =>
                      FlLine(color: c.chartGrid, strokeWidth: 1),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 40,
                      getTitlesWidget: (v, _) => Text(
                        v >= 1000
                            ? '${(v / 1000).toStringAsFixed(0)}k'
                            : v.toStringAsFixed(0),
                        style: AppTypography.labelSmall.copyWith(
                          color: c.textTertiary,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 26,
                      interval: 1,
                      getTitlesWidget: (v, _) {
                        final i = v.toInt();
                        final step = (_points.length / 4).ceil().clamp(1, 9999);
                        if (i < 0 || i >= _points.length || i % step != 0) {
                          return const SizedBox.shrink();
                        }
                        final date = '${_points[i]['date'] ?? ''}';
                        final label = date.length >= 10
                            ? date.substring(5)
                            : date; // MM-DD
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            label,
                            style: AppTypography.labelSmall.copyWith(
                              color: c.textTertiary,
                              fontSize: 9,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => c.textPrimary,
                    tooltipBorderRadius: AppRadius.smAll,
                    getTooltipItems: (spots) => spots.map((s) {
                      final p = _points[s.x.toInt()];
                      return LineTooltipItem(
                        '${p['date']}\n${money(p['revenue'])} · ${p['order_count']} order(s)',
                        AppTypography.labelSmall.copyWith(
                          color: c.surface,
                          fontSize: 11,
                        ),
                      );
                    }).toList(),
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: revSpots,
                    isCurved: true,
                    curveSmoothness: 0.25,
                    preventCurveOverShooting: true,
                    color: c.chartPrimary,
                    barWidth: 2.5,
                    dotData: FlDotData(
                      show: true,
                      getDotPainter: (spot, percent, bar, index) {
                        final isLast = index == spots.length - 1;
                        if (isLast) {
                          return FlDotCirclePainter(
                            radius: 4.5,
                            color: c.chartPrimary,
                            strokeColor: c.surface,
                            strokeWidth: 2,
                          );
                        }
                        if (spots.length <= 20) {
                          return FlDotCirclePainter(
                            radius: 2.5,
                            color: c.chartPrimary,
                            strokeWidth: 0,
                          );
                        }
                        return FlDotCirclePainter(
                          radius: 0,
                          color: Colors.transparent,
                          strokeWidth: 0,
                        );
                      },
                    ),
                    belowBarData: BarAreaData(
                      show: true,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          c.brand.withValues(alpha: 0.22),
                          c.brand.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.index,
    required this.icon,
    required this.label,
    required this.value,
    required this.format,
  });
  final int index;
  final IconData icon;
  final String label;
  final num value;
  final String Function(num) format;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Entrance(
      index: index,
      child: AppCard(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: c.brandSurface,
                borderRadius: AppRadius.smAll,
              ),
              child: Icon(icon, color: c.brand, size: 17),
            ),
            const Spacer(),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: AnimatedCounter(
                value: value,
                format: format,
                style: AppTypography.numeric(24, color: c.textPrimary),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: AppTypography.labelMedium.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _AnalyticsSkeleton extends StatelessWidget {
  const _AnalyticsSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: AppSpacing.md,
          crossAxisSpacing: AppSpacing.md,
          childAspectRatio: 1.65,
          children: List.generate(
            4,
            (_) => AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Skeleton(width: 30, height: 30, radius: 8),
                  Spacer(),
                  Skeleton(width: 70, height: 22),
                  SizedBox(height: 6),
                  Skeleton(width: 50, height: 11),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        const AppCard(
          child: SizedBox(height: 220, child: Skeleton(radius: 12)),
        ),
      ],
    );
  }
}
