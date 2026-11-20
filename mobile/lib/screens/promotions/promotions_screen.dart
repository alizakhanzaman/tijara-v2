import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/haptics.dart';
import '../../locator.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../../widgets/helpers.dart';
import '../../widgets/motion.dart';
import '../../widgets/ui.dart';

part 'parts/apply_promo_sheet.dart';
part 'parts/manual_promo_sheet.dart';
part 'parts/promotion_card.dart';

/// Module 8 — Promotion suggestions + applied-discount lifecycle.
///
/// Pending / Active / Handled list (unchanged). Cards + their actions live in
/// `parts/promotion_card.dart`; the Apply and New-promotion sheets in their own
/// parts; the promo-content options sheet is the shared [MarketingOptionsSheet].
class PromotionsScreen extends StatefulWidget {
  const PromotionsScreen({super.key});

  @override
  State<PromotionsScreen> createState() => _PromotionsScreenState();
}

enum _Tab { pending, active, handled }

class _PromotionsScreenState extends State<PromotionsScreen> {
  List<Map<String, dynamic>> _suggestions = [];
  bool _loading = true;
  bool _generating = false;
  bool _busy = false; // an apply/end/dismiss in flight
  Object? _error;
  String? _insufficientReason;

  _Tab _tab = _Tab.pending;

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
      List<Map<String, dynamic>> s;
      if (_tab == _Tab.pending) {
        s = await promotionService.listSuggestions(status: 'PENDING');
      } else if (_tab == _Tab.active) {
        s = await promotionService.listSuggestions(status: 'APPLIED');
      } else {
        final all = await promotionService.listSuggestions();
        s = all
            .where(
              (x) => {
                'DISMISSED',
                'EXPIRED',
              }.contains((x['status'] ?? '').toString().toUpperCase()),
            )
            .toList();
      }
      if (!mounted) return;
      setState(() {
        _suggestions = s;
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

  Future<void> _generate() async {
    setState(() {
      _generating = true;
      _insufficientReason = null;
    });
    try {
      final result = await promotionService.generate();
      final sufficient = result['sufficient_data'] == true;
      if (!sufficient) {
        final reason =
            result['reason']?.toString() ??
            'Not enough confirmed sales yet to analyze.';
        if (mounted) {
          setState(() {
            _insufficientReason = reason;
            _tab = _Tab.pending;
          });
          showErrorSnack(context, reason);
        }
      } else {
        final created = (result['created'] as num?)?.toInt() ?? 0;
        if (mounted) {
          setState(() => _tab = _Tab.pending);
          showSuccessSnack(
            context,
            created == 0
                ? 'No underperformers found — nothing to promote 🎉'
                : 'Generated $created suggestion(s)',
          );
        }
      }
      await _load();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  // --- lifecycle actions ---------------------------------------------------

  Future<void> _apply(Map<String, dynamic> s) async {
    final product = (s['product'] as Map?)?.cast<String, dynamic>();
    final price = num.tryParse('${product?['price'] ?? ''}') ?? 0;
    final pct = num.tryParse('${s['suggested_discount'] ?? ''}') ?? 0;
    final days = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ApplyPromoSheet(
        productName: product?['product_name']?.toString() ?? 'this product',
        price: price,
        percent: pct,
      ),
    );
    if (days == null) return;
    await _run(() async {
      await promotionService.apply(s['suggestion_id'].toString(), days);
      if (mounted) {
        AppHaptics.confirm();
        showSuccessCheck(context, message: 'Discount applied');
      }
    });
  }

  Future<void> _end(Map<String, dynamic> s) async {
    final c = context.colors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: c.dangerSurface,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.stop_circle_outlined, color: c.danger, size: 26),
        ),
        title: const Text('End discount?'),
        content: const Text(
          'This restores the original price immediately.',
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          AppButton(
            label: 'End discount',
            kind: AppButtonKind.destructive,
            expand: false,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      await promotionService.end(s['suggestion_id'].toString());
      if (mounted) {
        AppHaptics.revert();
        showSuccessSnack(context, 'Discount ended');
      }
    });
  }

  Future<void> _dismiss(Map<String, dynamic> s) async {
    await _run(() async {
      await promotionService.dismiss(s['suggestion_id'].toString());
      if (mounted) showSuccessSnack(context, 'Dismissed');
    });
  }

  Future<void> _reopen(Map<String, dynamic> s) async {
    await _run(() async {
      await promotionService.reopen(s['suggestion_id'].toString());
      if (mounted) showSuccessSnack(context, 'Reopened');
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Create a promotion manually — it goes live immediately, so land on Active.
  Future<void> _openManualPromo() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _ManualPromoSheet(),
    );
    if (created == true && mounted) {
      setState(() => _tab = _Tab.active);
      await _load();
      if (mounted) showSuccessCheck(context, message: 'Promotion started');
    }
  }

  /// Generate discount-aware promo content for a LIVE promotion.
  Future<void> _generatePromoContent(Map<String, dynamic> s) async {
    final opts = await showModalBottomSheet<MarketingOptions>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const MarketingOptionsSheet(
        title: 'Generate promo content',
        campaigns: MarketingOptionsSheet.promotionCampaigns,
      ),
    );
    if (opts == null || !mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final result = await marketingService.createPromotionRequest(
        promotionId: s['suggestion_id'].toString(),
        campaignType: opts.campaignType,
        contentType: opts.contentType,
        additionalInstructions: opts.instructions,
      );
      final contentId = (result['content'] as Map?)?['content_id']?.toString();
      if (!mounted) return;
      Navigator.of(context).pop(); // progress dialog
      if (contentId != null) {
        context.push('/marketing/content/$contentId');
      } else {
        showSuccessSnack(context, 'Promo generated');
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
      appBar: AppBar(
        title: const Text('Promotions'),
        actions: [
          IconButton(
            tooltip: 'Generate suggestions',
            onPressed: _generating ? null : _generate,
            icon: _generating
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: OnAppBar(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : const Icon(Icons.auto_fix_high_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: context.colors.accent,
        foregroundColor: context.colors.onAccent,
        onPressed: _openManualPromo,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New promotion'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<_Tab>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: _Tab.pending, label: Text('Pending')),
                  ButtonSegment(value: _Tab.active, label: Text('Active')),
                  ButtonSegment(value: _Tab.handled, label: Text('Handled')),
                ],
                selected: {_tab},
                onSelectionChanged: (s) {
                  setState(() => _tab = s.first);
                  _load();
                },
              ),
            ),
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) return const SkeletonList(itemCount: 4, showLeading: false);
    if (_error != null) return ErrorStateView(error: _error!, onRetry: _load);
    if (_suggestions.isEmpty) {
      return AppRefresh(
        onRefresh: _load,
        child: EmptyState(
          icon: Icons.local_offer_outlined,
          title: _tab == _Tab.active
              ? 'No live discounts'
              : _tab == _Tab.handled
              ? 'Nothing handled yet'
              : 'No suggestions yet',
          message: _tab == _Tab.active
              ? 'Apply a pending suggestion to run a live discount.'
              : _tab == _Tab.handled
              ? 'Dismissed and ended promotions will appear here.'
              : (_insufficientReason ??
                    'Tap the wand to analyze your sales and surface slow movers '
                        '& dead stock.'),
          actionLabel: _tab == _Tab.pending && _insufficientReason == null
              ? 'Find slow movers'
              : null,
          onAction: _tab == _Tab.pending && _insufficientReason == null
              ? (_generating ? null : _generate)
              : null,
        ),
      );
    }
    return AppRefresh(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xs,
          AppSpacing.lg,
          96,
        ),
        itemCount: _suggestions.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
        itemBuilder: (context, i) =>
            Entrance(index: i, child: _card(_suggestions[i])),
      ),
    );
  }

}
