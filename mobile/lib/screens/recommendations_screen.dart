import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

/// Module 9 — restocking recommendations across the catalog.
class RecommendationsScreen extends StatefulWidget {
  const RecommendationsScreen({super.key});

  @override
  State<RecommendationsScreen> createState() => _RecommendationsScreenState();
}

class _RecommendationsScreenState extends State<RecommendationsScreen> {
  List<Map<String, dynamic>> _recs = [];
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
      final recs = await forecastingService.listRecommendations();
      if (!mounted) return;
      setState(() {
        _recs = recs;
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

  Future<void> _generateForProduct() async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const ProductPickerSheet(
        subtitle: 'We\'ll forecast its demand and suggest a reorder.',
      ),
    );
    if (picked == null || !mounted) return;
    final productId = picked['product_id'].toString();
    final name = picked['product_name']?.toString() ?? 'product';

    // A blocking progress dialog while the backend trains (if needed) + writes.
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final res = await forecastingService.recommend(productId);
      if (!mounted) return;
      Navigator.of(context).pop(); // close the progress dialog
      if (res['generated'] == true) {
        showSuccessSnack(context, 'Recommendation generated for $name');
        await _load();
      } else {
        showErrorSnack(
          context,
          res['reason']?.toString() ??
              'Could not generate a recommendation for $name.',
        );
      }
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Restocking')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _generateForProduct,
        icon: const Icon(Icons.add_chart_rounded),
        label: const Text('Generate'),
      ),
      body: _loading
          ? const SkeletonList(itemCount: 5)
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : AppRefresh(
              onRefresh: _load,
              child: _recs.isEmpty
                  ? EmptyState(
                      icon: Icons.inventory_2_outlined,
                      title: 'No recommendations yet',
                      message:
                          'Tap Generate to forecast demand for a product and '
                          'get a suggested reorder quantity, timing, and vendor.',
                      actionLabel: 'Generate',
                      onAction: _generateForProduct,
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.sm,
                        AppSpacing.lg,
                        96,
                      ),
                      itemCount: _recs.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.md),
                      itemBuilder: (context, i) =>
                          Entrance(index: i, child: _card(_recs[i])),
                    ),
            ),
    );
  }

  Widget _card(Map<String, dynamic> r) {
    final c = context.colors;
    final product = (r['product'] as Map?)?.cast<String, dynamic>();
    final vendor = (r['vendor'] as Map?)?.cast<String, dynamic>();
    final name = product?['product_name']?.toString() ?? '—';
    final productId = r['product_id']?.toString();
    final qty = (r['suggested_quantity'] as num?)?.toInt() ?? 0;
    final timing = r['suggested_timing']?.toString() ?? '';
    final justification = r['justification']?.toString() ?? '';
    final vendorName = vendor?['vendor_name']?.toString();
    final orderNow = timing.toLowerCase().startsWith('order now');
    final noRestock = qty <= 0;

    final timingColor = noRestock
        ? c.textSecondary
        : (orderNow ? c.danger : c.warning);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  style: AppTypography.titleMedium.copyWith(
                    color: c.textPrimary,
                  ),
                ),
              ),
              StatusPill(
                noRestock ? 'No reorder' : 'Reorder $qty',
                tone: noRestock ? PillTone.neutral : PillTone.brand,
                dot: false,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Icon(
                orderNow ? Icons.priority_high_rounded : Icons.schedule_rounded,
                size: 16,
                color: timingColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  timing,
                  style: AppTypography.titleSmall.copyWith(color: timingColor),
                ),
              ),
            ],
          ),
          if (vendorName != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  Icons.local_shipping_outlined,
                  size: 16,
                  color: c.textTertiary,
                ),
                const SizedBox(width: 6),
                Text(
                  'Preferred vendor: $vendorName',
                  style: AppTypography.bodySmall.copyWith(
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ],
          if (justification.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            // AI-written justification — render verbatim.
            Text(
              justification,
              style: AppTypography.bodySmall.copyWith(
                color: c.textSecondary,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Text(
                timeAgo(r['generated_at']),
                style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
              ),
              const Spacer(),
              if (productId != null)
                TextButton.icon(
                  onPressed: () => context.push(
                    '/forecasting/product/$productId?name=$name',
                  ),
                  icon: const Icon(Icons.show_chart_rounded, size: 18),
                  label: const Text('View forecast'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
