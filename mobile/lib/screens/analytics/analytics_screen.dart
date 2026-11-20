import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../locator.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../../widgets/helpers.dart';
import '../../widgets/motion.dart';
import '../../widgets/ui.dart';

/// Module 6 — analytics dashboard: KPI cards + sales-trend chart with a
/// date-range preset filter, plus a link to vendor performance.
part 'parts/chart.dart';
part 'parts/controls.dart';
part 'parts/widgets.dart';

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

  /// `setState` for the part-file extensions (setState itself is protected).
  void _set(VoidCallback fn) => setState(fn);
}
