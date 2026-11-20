part of '../product_rollup_screen.dart';

/// Overall demand line chart (units across all variants).
extension _RollupChart on _ProductRollupScreenState {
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
                color: c.chartPrimary,
                barWidth: 3,
                isStrokeCapRound: true,
                dotData: FlDotData(
                  show: true,
                  getDotPainter: (spot, percent, bar, index) {
                    final isLast = index == spots.length - 1;
                    return FlDotCirclePainter(
                      radius: isLast ? 4.5 : (spots.length <= 20 ? 2.5 : 0),
                      color: c.chartPrimary,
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
}
