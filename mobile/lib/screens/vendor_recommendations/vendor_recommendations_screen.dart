import 'package:flutter/material.dart';

import '../../locator.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../../widgets/helpers.dart';
import '../../widgets/motion.dart';
import '../../widgets/ui.dart';
import '../vendors_list_screen.dart' show ScoreBadge;

part 'parts/rec_card.dart';
part 'parts/vendor_picker_sheet.dart';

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
