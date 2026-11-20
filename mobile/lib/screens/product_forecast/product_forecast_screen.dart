import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../locator.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../../widgets/helpers.dart';
import '../../widgets/motion.dart';
import '../../widgets/brand.dart';
import '../../widgets/ui.dart';

part 'parts/chart.dart';
part 'parts/forecast_view.dart';
part 'parts/skeleton.dart';
part 'parts/states.dart';

/// Module 9 — per-product demand forecast.
///
/// Summary first (predicted total + freshness, then the stock-out warning),
/// the chart, then collapsible "Upcoming periods" / "How this forecast works".
/// "Get restocking recommendation" is pinned at the bottom.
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
        title: ContextTitle(
          eyebrow: 'Forecast',
          title: widget.productName ?? 'Demand forecast',
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh (retrain now)',
            onPressed: (_loading || _updating) ? null : _refresh,
            icon: (_updating)
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: OnAppBar(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      bottomNavigationBar: (_data != null && !_insufficient && !_loading)
          ? StickyActionBar(
              primary: AppButton(
                label: _recommending
                    ? 'Generating…'
                    : 'Get restocking recommendation',
                icon: Icons.inventory_2_outlined,
                loading: _recommending,
                onPressed: _recommending ? null : _generateRecommendation,
              ),
            )
          : null,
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
}
