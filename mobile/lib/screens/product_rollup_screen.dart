import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

/// Module 4 × 6 — parent-level VARIANT ROLL-UP. An additive aggregate view over a
/// base product's variants ("T-Shirt overall demand across all sizes/colours"):
/// total units/revenue/orders, an overall demand curve, a per-variant breakdown,
/// and any live promotions. Per-variant analytics is unchanged — this only sums
/// the children. Reached from the variant parent's product detail.
class ProductRollupScreen extends StatefulWidget {
  const ProductRollupScreen({
    super.key,
    required this.productId,
    this.productName,
  });

  final String productId;
  final String? productName;

  @override
  State<ProductRollupScreen> createState() => _ProductRollupScreenState();
}

class _ProductRollupScreenState extends State<ProductRollupScreen> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  Object? _error;
  String _granularity = 'week';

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
      final data = await analyticsService.getProductRollup(
        widget.productId,
        granularity: _granularity,
      );
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  List<Map<String, dynamic>> get _variants =>
      ((_data?['variants'] as List?) ?? const [])
          .map((v) => Map<String, dynamic>.from(v as Map))
          .toList();

  List<Map<String, dynamic>> get _points =>
      ((_data?['trend'] as Map?)?['points'] as List? ?? const [])
          .map((p) => Map<String, dynamic>.from(p as Map))
          .toList();

  List<Map<String, dynamic>> get _promotions =>
      ((_data?['promotions'] as List?) ?? const [])
          .map((p) => Map<String, dynamic>.from(p as Map))
          .toList();

  @override
  Widget build(BuildContext context) {
    final name = _data?['product']?['product_name']?.toString() ??
        widget.productName ??
        'Product';
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: _loading
          ? const _RollupSkeleton()
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : AppRefresh(
              onRefresh: _load,
              child: ListView(
                padding: AppSpacing.screen,
                children: [
                  _header(context, name),
                  const SizedBox(height: AppSpacing.md),
                  _totals(context),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      const Expanded(child: SectionHeader('Overall demand')),
                      _granularityToggle(context),
                    ],
                  ),
                  _trendChart(context),
                  const SectionHeader('By variant'),
                  _variantBreakdown(context),
                  if (_promotions.isNotEmpty) ...[
                    const SectionHeader('Live promotions'),
                    _promotionsCard(context),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                ],
              ),
            ),
    );
  }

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
        setState(() => _granularity = s.first);
        _load();
      },
    );
  }

  Widget _trendChart(BuildContext context) {
    final c = context.colors;
    if (_points.isEmpty) {
      return AppCard(
        child: SizedBox(
          height: 160,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.show_chart_rounded, color: c.textTertiary, size: 32),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'No confirmed sales yet across these variants.',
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
    final spots = <FlSpot>[
      for (var i = 0; i < _points.length; i++)
        FlSpot(i.toDouble(), (_points[i]['units'] as num?)?.toDouble() ?? 0),
    ];
    final maxY = spots.map((s) => s.y).fold<double>(0, (m, y) => y > m ? y : m);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      child: SizedBox(
        height: 200,
        child: LineChart(
          duration: AppMotion.chart,
          curve: AppMotion.standard,
          LineChartData(
            minY: 0,
            maxY: maxY == 0 ? 1 : maxY * 1.2,
            gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              getDrawingHorizontalLine: (_) =>
                  FlLine(color: c.divider, strokeWidth: 1),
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
                  reservedSize: 32,
                  getTitlesWidget: (v, _) => Text(
                    v.toStringAsFixed(0),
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
                    final label = date.length >= 10 ? date.substring(5) : date;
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
                    '${p['date']}\n${p['units']} unit(s) · ${money(p['revenue'])}',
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
                spots: spots,
                isCurved: true,
                curveSmoothness: 0.25,
                preventCurveOverShooting: true,
                color: c.brand,
                barWidth: 2.5,
                dotData: FlDotData(
                  show: true,
                  getDotPainter: (spot, percent, bar, index) {
                    final isLast = index == spots.length - 1;
                    return FlDotCirclePainter(
                      radius: isLast ? 4.5 : (spots.length <= 20 ? 2.5 : 0),
                      color: isLast ? c.brand : c.brand,
                      strokeColor: c.surface,
                      strokeWidth: isLast ? 2 : 0,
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
        ),
      ),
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
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: frac == 0 ? null : frac,
            minHeight: 6,
            backgroundColor: c.surfaceMuted,
            color: c.brand,
            // A zero-units variant shows an empty track (indeterminate off).
            valueColor: frac == 0 ? AlwaysStoppedAnimation(c.surfaceMuted) : null,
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

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
    this.format,
  });
  final IconData icon;
  final String label;
  final num value;
  final String Function(num)? format;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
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
              format: format ?? (n) => '${n.round()}',
              style: AppTypography.numeric(22, color: c.textPrimary),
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
    );
  }
}

class _RollupSkeleton extends StatelessWidget {
  const _RollupSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: [
        const Skeleton(height: 56, radius: 16),
        const SizedBox(height: AppSpacing.md),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: AppSpacing.md,
          crossAxisSpacing: AppSpacing.md,
          childAspectRatio: 1.55,
          children: List.generate(
            4,
            (_) => const AppCard(child: Skeleton(height: 44, radius: 8)),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        const Skeleton(height: 200, radius: 16),
      ],
    );
  }
}
