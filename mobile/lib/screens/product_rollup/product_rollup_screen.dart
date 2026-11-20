import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../locator.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../../widgets/helpers.dart';
import '../../widgets/motion.dart';
import '../../widgets/brand.dart';
import '../../widgets/ui.dart';

/// Module 4 × 6 — parent-level VARIANT ROLL-UP. An additive aggregate view over a
/// base product's variants ("T-Shirt overall demand across all sizes/colours"):
/// total units/revenue/orders, an overall demand curve, a per-variant breakdown,
/// and any live promotions. Per-variant analytics is unchanged — this only sums
/// the children. Reached from the variant parent's product detail.
part 'parts/chart.dart';
part 'parts/sections.dart';
part 'parts/widgets.dart';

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
    final name =
        _data?['product']?['product_name']?.toString() ??
        widget.productName ??
        'Product';
    return Scaffold(
      appBar: AppBar(
        title: ContextTitle(eyebrow: 'All variants', title: name),
      ),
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

  /// `setState` for the part-file extensions (setState itself is protected).
  void _set(VoidCallback fn) => setState(fn);
}
