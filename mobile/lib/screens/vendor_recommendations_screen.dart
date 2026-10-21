import 'package:flutter/material.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';
import 'vendors_list_screen.dart' show ScoreBadge;

/// Module 3 (FE-6 / FE-7) — AI vendor recommendations.
///
/// Lists each product's current AI-recommended supplier (with the justification),
/// the FAB generates one for any product via a picker, and each card lets the
/// retailer OVERRIDE the AI's pick with a vendor of their choice (FE-7).
class VendorRecommendationsScreen extends StatefulWidget {
  const VendorRecommendationsScreen({super.key});

  @override
  State<VendorRecommendationsScreen> createState() =>
      _VendorRecommendationsScreenState();
}

class _VendorRecommendationsScreenState
    extends State<VendorRecommendationsScreen> {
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
      final recs = await vendorService.listRecommendations();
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
        subtitle:
            'We\'ll pick the best supplier from your vendors that stock it.',
      ),
    );
    if (picked == null || !mounted) return;
    final productId = picked['product_id'].toString();
    final name = picked['product_name']?.toString() ?? 'product';

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final res = await vendorService.generateRecommendation(productId);
      if (!mounted) return;
      Navigator.of(context).pop(); // close progress dialog
      if (res['generated'] == true) {
        showSuccessSnack(context, 'Recommendation generated for $name');
        await _load();
      } else {
        // no active vendor stocks it — honest reason, not an error.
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

  Future<void> _override(Map<String, dynamic> rec) async {
    final aiVendorId = rec['vendor_id']?.toString();
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _VendorPickerSheet(
        aiVendorId: aiVendorId,
        currentOverrideId: rec['overridden_vendor_id']?.toString(),
      ),
    );
    if (picked == null || !mounted) return;
    final recId = rec['recommendation_id'].toString();
    final vendorId = picked['vendor_id'].toString();
    try {
      await vendorService.overrideRecommendation(recId, vendorId);
      if (!mounted) return;
      showSuccessSnack(
        context,
        'Supplier set to ${picked['vendor_name'] ?? 'vendor'}',
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Vendor recommendations')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _generateForProduct,
        icon: const Icon(Icons.auto_awesome_rounded),
        label: const Text('Generate'),
      ),
      body: _loading
          ? const SkeletonList(itemCount: 4)
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : AppRefresh(
              onRefresh: _load,
              child: _recs.isEmpty
                  ? const EmptyState(
                      icon: Icons.recommend_rounded,
                      title: 'No recommendations yet',
                      message:
                          'Tap Generate to have the AI pick the best supplier '
                          'for a product — with a reason you can act on.',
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
                      itemBuilder: (context, i) => Entrance(
                        index: i,
                        child: _RecCard(
                          rec: _recs[i],
                          onOverride: () => _override(_recs[i]),
                        ),
                      ),
                    ),
            ),
    );
  }
}

class _RecCard extends StatelessWidget {
  const _RecCard({required this.rec, required this.onOverride});
  final Map<String, dynamic> rec;
  final VoidCallback onOverride;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final r = rec;
    final product = (r['product'] as Map?)?.cast<String, dynamic>();
    final vendor = (r['vendor'] as Map?)?.cast<String, dynamic>();
    final overridden = (r['overridden_vendor'] as Map?)
        ?.cast<String, dynamic>();
    final name = product?['product_name']?.toString() ?? '—';
    final aiVendor = vendor?['vendor_name']?.toString() ?? '—';
    // composite_score is a Prisma Decimal → arrives as a String; parse, don't cast.
    final score = num.tryParse(
      '${vendor?['composite_score'] ?? ''}',
    )?.toDouble();
    final justification = r['justification']?.toString() ?? '';
    final isOverridden = r['is_overridden'] == true;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: AppTypography.titleMedium.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.md),
          // AI pick.
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 16, color: c.brand),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'AI pick: $aiVendor'
                  '${score != null ? '  ·  ${score.toStringAsFixed(0)}/100' : ''}',
                  style: AppTypography.titleSmall.copyWith(
                    color: isOverridden ? c.textTertiary : c.brand,
                    decoration: isOverridden
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
              ),
            ],
          ),
          if (isOverridden && overridden != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  Icons.person_pin_circle_rounded,
                  size: 16,
                  color: c.success,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Your choice: ${overridden['vendor_name'] ?? '—'}',
                    style: AppTypography.titleSmall.copyWith(color: c.success),
                  ),
                ),
              ],
            ),
          ],
          if (justification.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            // Transparency: why the AI picked this vendor (the justification it
            // already produced), in the shared "why" banner used across the
            // vendor / bundle / promotion suggestion screens.
            WhyBanner(
              reason: justification,
              title: 'Why this vendor?',
              footnote:
                  'Based on your vendor scores — cost, quality and delivery time.',
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Text(
                shortDateTime(r['generated_at']),
                style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: onOverride,
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: Text(isOverridden ? 'Change choice' : 'Override'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Bottom-sheet vendor picker for overriding the AI's pick (FE-7). Lists the
/// retailer's active vendors; tags the AI's pick and the current override.
class _VendorPickerSheet extends StatefulWidget {
  const _VendorPickerSheet({this.aiVendorId, this.currentOverrideId});
  final String? aiVendorId;
  final String? currentOverrideId;

  @override
  State<_VendorPickerSheet> createState() => _VendorPickerSheetState();
}

class _VendorPickerSheetState extends State<_VendorPickerSheet> {
  List<Map<String, dynamic>> _vendors = [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await vendorService.listVendors();
      if (!mounted) return;
      setState(() {
        _vendors = list;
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

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.sm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Choose a supplier',
              style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
            ),
            const SizedBox(height: 2),
            Text(
              'Your choice overrides the AI recommendation for this product.',
              style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: AppSpacing.md),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  errorText(_error!),
                  style: TextStyle(color: c.danger),
                ),
              )
            else if (_vendors.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'No active vendors to choose from.',
                  style: AppTypography.bodyMedium.copyWith(
                    color: c.textSecondary,
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _vendors.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (context, i) {
                    final v = _vendors[i];
                    final id = v['vendor_id']?.toString();
                    final score = num.tryParse(
                      '${v['composite_score'] ?? ''}',
                    )?.toDouble();
                    final isAi = id == widget.aiVendorId;
                    final isCurrent = id == widget.currentOverrideId;
                    return _PickerRow(
                      leading: ScoreBadge(score: score, size: 38),
                      title: v['vendor_name']?.toString() ?? '—',
                      subtitle:
                          'Score ${score != null ? score.toStringAsFixed(0) : '—'}/100',
                      trailing: isAi
                          ? const StatusPill(
                              'AI pick',
                              tone: PillTone.brand,
                              dense: true,
                              dot: false,
                            )
                          : isCurrent
                          ? Icon(Icons.check_circle_rounded, color: c.success)
                          : null,
                      onTap: () => Navigator.of(context).pop(v),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Picker row used by the vendor override sheet.
class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.leading,
    this.trailing,
  });
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onTap,
      child: Row(
        children: [
          leading,
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: AppTypography.labelSmall.copyWith(
                    color: c.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.sm),
            trailing!,
          ],
        ],
      ),
    );
  }
}
