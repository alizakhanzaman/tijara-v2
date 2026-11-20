import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

class VendorsListScreen extends StatefulWidget {
  const VendorsListScreen({super.key});

  @override
  State<VendorsListScreen> createState() => _VendorsListScreenState();
}

class _VendorsListScreenState extends State<VendorsListScreen> {
  List<Map<String, dynamic>> _vendors = [];
  bool _loading = true;
  bool _recalculating = false;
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
      final vendors = await vendorService.listVendors();
      setState(() {
        _vendors = vendors;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _recalculateAll() async {
    setState(() => _recalculating = true);
    try {
      final n = await vendorService.recalculateAll();
      if (mounted) showSuccessSnack(context, 'Recalculated $n vendor score(s)');
      await _load();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _recalculating = false);
    }
  }

  Future<void> _reactivate(String id) async {
    try {
      await vendorService.reactivateVendor(id);
      if (mounted) showSuccessSnack(context, 'Vendor reactivated');
      await _load();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Vendors'),
        actions: [
          IconButton(
            tooltip: 'Recalculate all scores',
            onPressed: _recalculating ? null : _recalculateAll,
            icon: _recalculating
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: OnAppBar(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : const Icon(Icons.calculate_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await context.push('/vendors/new');
          _load();
        },
        icon: const Icon(Icons.add_rounded),
        label: const Text('New vendor'),
      ),
      body: _loading
          ? const SkeletonList(itemCount: 6)
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : AppRefresh(
              onRefresh: _load,
              child: _vendors.isEmpty
                  ? EmptyState(
                      icon: Icons.local_shipping_outlined,
                      title: 'No vendors yet',
                      message:
                          'Add your suppliers to track cost, quality and '
                          'delivery, and get AI supplier picks.',
                      actionLabel: 'Add vendor',
                      onAction: () async {
                        await context.push('/vendors/new');
                        _load();
                      },
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.sm,
                        AppSpacing.lg,
                        100,
                      ),
                      itemCount: _vendors.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.md),
                      itemBuilder: (context, i) => Entrance(
                        index: i,
                        child: _VendorRow(
                          vendor: _vendors[i],
                          onTap: () async {
                            await context.push(
                              '/vendors/${_vendors[i]['vendor_id']}',
                            );
                            _load();
                          },
                          onReactivate: () =>
                              _reactivate(_vendors[i]['vendor_id'].toString()),
                        ),
                      ),
                    ),
            ),
    );
  }
}

/// A circular composite-score badge (0–100). Held in the brand hue — the score
/// is a *relative* ranking, so we don't color it good/bad.
class ScoreBadge extends StatelessWidget {
  const ScoreBadge({super.key, required this.score, this.size = 46});
  final num? score;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = score == null ? '—' : score!.toStringAsFixed(0);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.brandSurface,
        shape: BoxShape.circle,
        border: Border.all(color: c.brand.withValues(alpha: 0.25)),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: AppTypography.numeric(size * 0.36, color: c.onBrandSurface),
          ),
          Text(
            'score',
            style: TextStyle(
              fontSize: 7,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: c.brand,
            ),
          ),
        ],
      ),
    );
  }
}

class _VendorRow extends StatelessWidget {
  const _VendorRow({
    required this.vendor,
    required this.onTap,
    required this.onReactivate,
  });
  final Map<String, dynamic> vendor;
  final VoidCallback onTap;
  final VoidCallback onReactivate;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final v = vendor;
    final active = v['is_active'] == true;
    final categories = v['product_categories']?.toString() ?? '';
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onTap,
      child: Row(
        children: [
          ScoreBadge(score: num.tryParse('${v['composite_score'] ?? ''}')),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  v['vendor_name']?.toString() ?? '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                if (categories.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    categories,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySmall.copyWith(
                      color: c.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          active
              ? const StatusPill('Active', tone: PillTone.success, dense: true)
              : TextButton(
                  onPressed: onReactivate,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                    ),
                    minimumSize: const Size(0, 0),
                  ),
                  child: const Text('Reactivate'),
                ),
        ],
      ),
    );
  }
}
