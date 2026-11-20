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

/// Module 9 — per-product demand forecast.
class ProductForecastScreen extends StatefulWidget {
  const ProductForecastScreen({
    super.key,
    required this.productId,
    this.productName,
  });

  final String productId;
  final String? productName;

  @override
  State<ProductForecastScreen> createState() => _ProductForecastScreenState();
}

class _ProductForecastScreenState extends State<ProductForecastScreen> {
  bool _loading = true; // initial GET in flight
  bool _updating = false; // a train (auto or manual) in flight
  bool _recommending = false;
  Object? _error; // only shown when there's nothing to display

  Map<String, dynamic>? _data; // the forecast payload currently displayed
  bool _insufficient = false;
  String? _insufficientReason;
  int? _dataPoints;

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<Map<String, dynamic>> _pts(dynamic list) => (list as List? ?? [])
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();

  void _apply(Map<String, dynamic> payload) {
    setState(() {
      _data = payload;
      _insufficient = false;
      _insufficientReason = null;
      _error = null;
    });
  }

  void _applyInsufficient(Map<String, dynamic> payload) {
    setState(() {
      _data = null;
      _insufficient = true;
      _insufficientReason = payload['reason']?.toString();
      _dataPoints = (payload['data_points_used'] as num?)?.toInt();
      _error = null;
    });
  }

  Future<void> _train() async {
    setState(() {
      _updating = true;
      _error = null;
    });
    try {
      final t = await forecastingService.train(widget.productId);
      if (!mounted) return;
      if (t['sufficient_data'] == true && t['trained'] == true) {
        _apply(t);
      } else {
        _applyInsufficient(t);
      }
    } catch (e) {
      if (!mounted) return;
      if (_data == null && !_insufficient) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await forecastingService.getForecast(widget.productId);
      if (!mounted) return;
      setState(() => _loading = false);
      final trained = data['trained'] == true;
      final stale = data['is_stale'] == true;
      if (!trained || stale) {
        await _train();
      } else {
        _apply(data);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  /// Manual refresh: force a retrain regardless of staleness.
  Future<void> _refresh() async {
    if (_updating) return;
    await _train();
  }

  Future<void> _generateRecommendation() async {
    setState(() => _recommending = true);
    try {
      final res = await forecastingService.recommend(widget.productId);
      if (!mounted) return;
      if (res['generated'] == true) {
        showSuccessSnack(context, 'Restocking recommendation ready');
        context.push('/forecasting/recommendations');
      } else {
        showErrorSnack(
          context,
          res['reason']?.toString() ??
              'Could not generate a recommendation right now.',
        );
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _recommending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.productName == null
              ? 'Forecast'
              : 'Forecast · ${widget.productName}',
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh (retrain now)',
            onPressed: (_loading || _updating) ? null : _refresh,
            icon: (_updating)
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: OnAppBar(child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading || (_updating && _data == null)) {
      return _ForecastSkeleton(label: _updating ? 'Updating forecast…' : null);
    }
    if (_error != null && _data == null) {
      return ErrorStateView(error: _error!, onRetry: _load);
    }
    if (_insufficient) {
      return _insufficientState();
    }
    if (_data == null) {
      return const EmptyState(
        icon: Icons.insights_outlined,
        title: 'No forecast available',
        message: 'Refresh to try training a model for this product.',
      );
    }
    return _forecastView(_data!);
  }

  Widget _insufficientState() {
    final c = context.colors;
    final points = _dataPoints;
    return AppRefresh(
      onRefresh: _refresh,
      child: LayoutBuilder(
        builder: (context, cons) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: cons.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: c.brandSurface,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Icon(
                        Icons.insights_outlined,
                        size: 34,
                        color: c.brand,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'Not enough sales history yet',
                      textAlign: TextAlign.center,
                      style: AppTypography.titleLarge.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      _insufficientReason ??
                          'Demand forecasting needs at least 10 confirmed sales '
                              'for this product. It switches on automatically once '
                              'enough sales are recorded.',
                      textAlign: TextAlign.center,
                      style: AppTypography.bodyMedium.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                    if (points != null) ...[
                      const SizedBox(height: AppSpacing.lg),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceMuted,
                          borderRadius: AppRadius.pillAll,
                          border: Border.all(color: c.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.timeline_rounded,
                              size: 16,
                              color: c.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '$points / 10 sale records so far',
                              style: AppTypography.labelMedium.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _forecastView(Map<String, dynamic> data) {
    final c = context.colors;
    final forecast = _pts(data['forecast']);
    final history = _pts(data['history']);
    final trainedAt = data['trained_at'];
    final model = (data['model'] as Map?)?.cast<String, dynamic>();
    final params = (model?['model_parameters'] as Map?)
        ?.cast<String, dynamic>();
    final granularity = params?['granularity']?.toString() ?? 'weekly';
    final modelInfo = (params?['model'] as Map?)?.cast<String, dynamic>();
    final perLabel = granularity == 'daily' ? 'day' : 'week';

    num total = 0;
    for (final f in forecast) {
      total += num.tryParse('${f['predicted_demand'] ?? ''}') ?? 0;
    }

    final risk = (data['stockout_risk'] as Map?)?.cast<String, dynamic>();

    return AppRefresh(
      onRefresh: _refresh,
      child: ListView(
        padding: AppSpacing.screen,
        children: [
          // FE-4 stock-out risk alert — above everything, visually distinct.
          if (risk != null && risk['at_risk'] == true) ...[
            _stockoutBanner(risk),
            const SizedBox(height: AppSpacing.md),
          ],
          // Freshness line.
          Row(
            children: [
              Icon(Icons.schedule_rounded, size: 15, color: c.textTertiary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Last updated ${timeAgo(trainedAt)}',
                  style: AppTypography.labelSmall.copyWith(
                    color: c.textTertiary,
                  ),
                ),
              ),
              if (data['is_stale'] == true)
                const StatusPill('stale', tone: PillTone.warning, dense: true),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          // Headline: total predicted demand.
          AppCard(
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: c.brandSurface,
                    borderRadius: AppRadius.mdAll,
                  ),
                  child: Icon(Icons.trending_up_rounded, color: c.brand),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedCounter(
                        value: total,
                        format: (v) => '${_fmt(v)} units',
                        style: AppTypography.numeric(26, color: c.textPrimary),
                      ),
                      Text(
                        'predicted demand over the next ${forecast.length} $perLabel(s)',
                        style: AppTypography.bodySmall.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SectionHeader('Demand · recent vs forecast'),
          _chart(history, forecast),
          _ChartLegend(perLabel: perLabel),
          const SectionHeader('Upcoming periods'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < forecast.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: c.divider),
                  _forecastRow(forecast[i], perLabel),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: _recommending
                ? 'Generating…'
                : 'Get restocking recommendation',
            icon: Icons.inventory_2_outlined,
            loading: _recommending,
            onPressed: _recommending ? null : _generateRecommendation,
          ),
          if (modelInfo != null) ...[
            const SizedBox(height: AppSpacing.md),
            _modelFootnote(modelInfo, data['data_points_used']),
          ],
          const SizedBox(height: AppSpacing.lg),
        ],
      ),
    );
  }

  /// FE-4 — a prominent warning when current stock won't cover demand over lead.
  Widget _stockoutBanner(Map<String, dynamic> risk) {
    final c = context.colors;
    final stock = risk['current_stock'];
    final demand = num.tryParse(
      '${risk['predicted_demand_during_lead'] ?? ''}',
    );
    final lead = risk['lead_time_days'];
    final shortfall = risk['projected_shortfall'];
    final vendor = risk['vendor_name']?.toString();
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: c.dangerSurface,
        borderRadius: AppRadius.lgAll,
        border: Border.all(color: c.danger.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: c.danger, size: 24),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Risk of stock-out before next restock',
                  style: AppTypography.titleSmall.copyWith(
                    color: c.onDangerSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$stock in stock vs ~${demand ?? '—'} unit(s) of predicted '
                  'demand over the ${lead ?? '—'}-day supplier lead time'
                  '${vendor != null ? ' ($vendor)' : ''}.'
                  '${(shortfall is num && shortfall > 0) ? ' About $shortfall unit(s) short — reorder now.' : ' Reorder now to avoid running out.'}',
                  style: AppTypography.bodySmall.copyWith(
                    color: c.onDangerSurface,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _forecastRow(Map<String, dynamic> f, String perLabel) {
    final c = context.colors;
    final period = f['forecast_period']?.toString() ?? f['period']?.toString();
    final demand = num.tryParse('${f['predicted_demand'] ?? ''}') ?? 0;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.md,
      ),
      child: Row(
        children: [
          Icon(Icons.event_rounded, size: 18, color: c.textTertiary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              _periodLabel(period, perLabel),
              style: AppTypography.bodyMedium.copyWith(color: c.textPrimary),
            ),
          ),
          Text(
            '${_fmt(demand)} units',
            style: AppTypography.titleSmall.copyWith(color: c.brand),
          ),
        ],
      ),
    );
  }

  Widget _modelFootnote(Map<String, dynamic> modelInfo, dynamic dataPoints) {
    final c = context.colors;
    final type = modelInfo['type']?.toString() ?? '';
    final order = modelInfo['order'];
    final method = modelInfo['method']?.toString() ?? '';
    final isArima = type == 'ARIMA';
    final desc = isArima
        ? 'ARIMA${order is List ? '(${order.join(',')})' : ''} · fit on '
              '${dataPoints ?? '—'} sale records'
        : 'Estimated from recent average (not enough signal for ARIMA) · '
              '${dataPoints ?? '—'} sale records';
    return Row(
      children: [
        Icon(Icons.functions_rounded, size: 14, color: c.textTertiary),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            desc,
            style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
          ),
        ),
        if (method.isNotEmpty)
          Text(
            method,
            style: AppTypography.labelSmall.copyWith(
              color: c.textTertiary,
              fontSize: 10,
            ),
          ),
      ],
    );
  }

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
                      barWidth: 2.5,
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
                      barWidth: 2.5,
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

class _ForecastSkeleton extends StatelessWidget {
  const _ForecastSkeleton({this.label});
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListView(
      padding: AppSpacing.screen,
      children: [
        if (label != null) ...[
          Row(
            children: [
              const SizedBox(
                height: 16,
                width: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                label!,
                style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        const AppCard(
          child: Row(
            children: [
              Skeleton(width: 44, height: 44, radius: 12),
              SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Skeleton(width: 90, height: 24),
                    SizedBox(height: 6),
                    Skeleton(width: 160, height: 12),
                  ],
                ),
              ),
            ],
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
