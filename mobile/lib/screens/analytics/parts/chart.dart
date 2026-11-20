part of '../analytics_screen.dart';

/// Sales-trend line chart (bottle-green series, ChartReveal).
extension _AnalyticsChart on _AnalyticsScreenState {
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
                    barWidth: 3,
                    isStrokeCapRound: true,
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
