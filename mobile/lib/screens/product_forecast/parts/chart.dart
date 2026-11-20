part of '../product_forecast_screen.dart';

/// History (solid green) → forecast (dashed vermillion) line chart + legend.
extension _ForecastChart on _ProductForecastScreenState {
  /// Line chart: historical demand (solid brand) leading into the forecast
  /// (dashed accent), connected at the last historical point.
  Widget _chart(
    List<Map<String, dynamic>> history,
    List<Map<String, dynamic>> forecast,
  ) {
    final c = context.colors;
    double hy(Map<String, dynamic> h) =>
        (num.tryParse('${h['units'] ?? ''}') ?? 0).toDouble();
    double fy(Map<String, dynamic> f) =>
        (num.tryParse('${f['predicted_demand'] ?? ''}') ?? 0).toDouble();

    final hist = history.length > 16
        ? history.sublist(history.length - 16)
        : history;

    final histSpots = <FlSpot>[];
    for (var i = 0; i < hist.length; i++) {
      histSpots.add(FlSpot(i.toDouble(), hy(hist[i])));
    }
    final base = hist.length;
    final foreSpots = <FlSpot>[];
    if (histSpots.isNotEmpty) {
      foreSpots.add(FlSpot((base - 1).toDouble(), histSpots.last.y));
    }
    for (var i = 0; i < forecast.length; i++) {
      foreSpots.add(FlSpot((base + i).toDouble(), fy(forecast[i])));
    }

    final allY = [...histSpots.map((s) => s.y), ...foreSpots.map((s) => s.y)];
    final maxY = allY.fold<double>(0, (m, y) => y > m ? y : m);
    final totalLen = base + forecast.length;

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
            final firstX = histSpots.isNotEmpty
                ? histSpots.first.x
                : (foreSpots.isNotEmpty ? foreSpots.first.x : 0.0);
            final lastX = foreSpots.isNotEmpty
                ? foreSpots.last.x
                : (histSpots.isNotEmpty ? histSpots.last.x : 0.0);
            final revHist = revealLineSpots(
              histSpots,
              t,
              minX: firstX,
              maxX: lastX,
            );
            final revFore = revealLineSpots(
              foreSpots,
              t,
              minX: firstX,
              maxX: lastX,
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
                        final step = (totalLen / 5).ceil().clamp(1, 9999);
                        if (i < 0 || i >= totalLen || i % step != 0) {
                          return const SizedBox.shrink();
                        }
                        String? period;
                        if (i < hist.length) {
                          period = hist[i]['period']?.toString();
                        } else {
                          final fi = i - base;
                          if (fi >= 0 && fi < forecast.length) {
                            period =
                                forecast[fi]['forecast_period']?.toString() ??
                                forecast[fi]['period']?.toString();
                          }
                        }
                        final label = (period != null && period.length >= 10)
                            ? period.substring(5)
                            : (period ?? '');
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
                lineBarsData: [
                  if (revHist.isNotEmpty)
                    LineChartBarData(
                      spots: revHist,
                      isCurved: true,
                      curveSmoothness: 0.2,
                      preventCurveOverShooting: true,
                      color: c.chartPrimary,
                      barWidth: 3,
                      isStrokeCapRound: true,
                      dotData: FlDotData(
                        show: hist.length <= 16,
                        getDotPainter: (s, p, b, i) => FlDotCirclePainter(
                          radius: 2.5,
                          color: c.chartPrimary,
                          strokeWidth: 0,
                        ),
                      ),
                      belowBarData: BarAreaData(
                        show: true,
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            c.brand.withValues(alpha: 0.20),
                            c.brand.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  if (revFore.isNotEmpty)
                    LineChartBarData(
                      spots: revFore,
                      isCurved: true,
                      curveSmoothness: 0.2,
                      preventCurveOverShooting: true,
                      color: c.chartHighlight,
                      barWidth: 3,
                      isStrokeCapRound: true,
                      dashArray: const [6, 4],
                      dotData: FlDotData(
                        show: true,
                        getDotPainter: (s, p, b, i) => FlDotCirclePainter(
                          radius: i == foreSpots.length - 1 ? 4.5 : 2.5,
                          color: c.chartHighlight,
                          strokeColor: c.surface,
                          strokeWidth: i == foreSpots.length - 1 ? 2 : 0,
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

  String _fmt(num v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);

  String _periodLabel(String? period, String perLabel) {
    if (period == null) return '—';
    return perLabel == 'week' ? 'Week ending $period' : period;
  }
}

class _ChartLegend extends StatelessWidget {
  const _ChartLegend({required this.perLabel});
  final String perLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget item(Color color, String label, {bool dashed = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 3,
          decoration: BoxDecoration(
            color: dashed ? null : color,
            borderRadius: BorderRadius.circular(2),
            border: dashed ? Border.all(color: color) : null,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTypography.labelSmall.copyWith(color: c.textSecondary),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm, left: AppSpacing.xs),
      child: Row(
        children: [
          item(c.chartPrimary, 'History'),
          const SizedBox(width: AppSpacing.lg),
          item(c.chartHighlight, 'Forecast', dashed: true),
        ],
      ),
    );
  }
}
