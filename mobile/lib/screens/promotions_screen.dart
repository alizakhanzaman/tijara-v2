import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/haptics.dart';
import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

/// Module 8 — Promotion suggestions + applied-discount lifecycle.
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
    final opts = await showModalBottomSheet<_PromoOptions>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _PromoContentSheet(),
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

  PillTone _typeTone(String? type) {
    switch ((type ?? '').toUpperCase()) {
      case 'CLEARANCE':
        return PillTone.danger;
      case 'DISCOUNT':
        return PillTone.warning;
      case 'BUNDLE':
        return PillTone.info;
      default:
        return PillTone.neutral;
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
                    child: OnAppBar(child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : const Icon(Icons.auto_fix_high_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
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

  Widget _card(Map<String, dynamic> s) {
    final c = context.colors;
    final product = (s['product'] as Map?)?.cast<String, dynamic>();
    final name = product?['product_name']?.toString() ?? '—';
    final type = s['suggestion_type']?.toString() ?? '—';
    final discount = num.tryParse('${s['suggested_discount'] ?? ''}') ?? 0;
    final rationale = s['rationale']?.toString() ?? '';
    final status = (s['status'] ?? 'PENDING').toString().toUpperCase();
    final price = num.tryParse('${product?['price'] ?? ''}') ?? 0;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  name,
                  style: AppTypography.titleMedium.copyWith(
                    color: c.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              _statusPill(status),
            ],
          ),
          const SizedBox(height: 4),
          StatusPill(
            type.toUpperCase(),
            tone: _typeTone(type),
            dot: false,
            dense: true,
          ),
          const SizedBox(height: AppSpacing.sm),
          if (status == 'APPLIED')
            _appliedSummary(s, product, discount, price)
          else
            Row(
              children: [
                Icon(Icons.local_offer_rounded, size: 16, color: c.brand),
                const SizedBox(width: 6),
                Text(
                  '${_pct(discount)} off suggested',
                  style: AppTypography.titleSmall.copyWith(color: c.brand),
                ),
              ],
            ),
          if (rationale.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            // Transparency: why this promotion was suggested (the rationale the
            // analyzer already produced from real sales figures).
            WhyBanner(
              reason: rationale,
              footnote: 'From your sales velocity vs. the catalog median.',
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          _actions(s, status),
        ],
      ),
    );
  }

  Widget _appliedSummary(
    Map<String, dynamic> s,
    Map<String, dynamic>? product,
    num discount,
    num price,
  ) {
    final c = context.colors;
    final discounted =
        num.tryParse('${product?['discounted_price'] ?? ''}') ??
        _discounted(price, discount);
    final expiresAt = s['discount_expires_at']?.toString();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            StatusPill(
              '🏷 ${_pct(discount)} OFF',
              tone: PillTone.success,
              dot: false,
              dense: true,
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              money(price),
              style: AppTypography.bodySmall.copyWith(
                color: c.textTertiary,
                decoration: TextDecoration.lineThrough,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              money(discounted),
              style: AppTypography.titleMedium.copyWith(color: c.textPrimary),
            ),
          ],
        ),
        if (expiresAt != null) ...[
          const SizedBox(height: 4),
          Text(
            'Ends ${shortDateTime(expiresAt)} · ${_remaining(expiresAt)}',
            style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
          ),
        ],
      ],
    );
  }

  Widget _actions(Map<String, dynamic> s, String status) {
    final c = context.colors;
    if (status == 'PENDING') {
      return Row(
        children: [
          Text(
            timeAgo(s['generated_at']),
            style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
          ),
          const Spacer(),
          TextButton(
            onPressed: _busy ? null : () => _dismiss(s),
            child: const Text('Dismiss'),
          ),
          const SizedBox(width: AppSpacing.sm),
          AppButton(
            label: 'Apply',
            icon: Icons.check_rounded,
            expand: false,
            onPressed: _busy ? null : () => _apply(s),
          ),
        ],
      );
    }
    if (status == 'APPLIED') {
      return Row(
        children: [
          Expanded(
            child: AppButton(
              label: 'Marketing',
              icon: Icons.auto_awesome_rounded,
              kind: AppButtonKind.secondary,
              onPressed: _busy ? null : () => _generatePromoContent(s),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: AppButton(
              label: 'End',
              icon: Icons.stop_circle_outlined,
              kind: AppButtonKind.destructive,
              onPressed: _busy ? null : () => _end(s),
            ),
          ),
        ],
      );
    }
    // DISMISSED / EXPIRED
    return Row(
      children: [
        Text(
          timeAgo(s['generated_at']),
          style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
        ),
        const Spacer(),
        TextButton.icon(
          onPressed: _busy ? null : () => _reopen(s),
          icon: const Icon(Icons.undo_rounded, size: 18),
          label: const Text('Reopen'),
        ),
      ],
    );
  }

  Widget _statusPill(String status) {
    final (String label, PillTone tone) = switch (status) {
      'APPLIED' => ('LIVE', PillTone.success),
      'DISMISSED' => ('DISMISSED', PillTone.neutral),
      'EXPIRED' => ('ENDED', PillTone.neutral),
      _ => ('PENDING', PillTone.warning),
    };
    return StatusPill(label, tone: tone, dense: true);
  }

  String _pct(num d) => d % 1 == 0 ? '${d.toInt()}%' : '$d%';

  static num _discounted(num price, num pct) =>
      (price * (1 - pct / 100) * 100).round() / 100;

  String _remaining(String iso) {
    final end = DateTime.tryParse(iso);
    if (end == null) return '';
    final left = end.difference(DateTime.now());
    if (left.isNegative) return 'expired';
    if (left.inDays >= 1) return '${left.inDays}d left';
    if (left.inHours >= 1) return '${left.inHours}h left';
    return '${left.inMinutes}m left';
  }
}

/// Duration picker for applying a discount, with a LIVE preview of the resulting
/// discounted price and end date. Returns the chosen number of days (or null).
class _ApplyPromoSheet extends StatefulWidget {
  const _ApplyPromoSheet({
    required this.productName,
    required this.price,
    required this.percent,
  });
  final String productName;
  final num price;
  final num percent;

  @override
  State<_ApplyPromoSheet> createState() => _ApplyPromoSheetState();
}

class _ApplyPromoSheetState extends State<_ApplyPromoSheet> {
  static const _presets = [3, 7, 14, 30];
  int _preset = 7; // one of _presets, or -1 for custom
  final _custom = TextEditingController();

  bool get _isCustom => _preset == -1;
  int? get _days {
    if (_isCustom) {
      final d = int.tryParse(_custom.text.trim());
      return (d != null && d >= 1 && d <= 365) ? d : null;
    }
    return _preset;
  }

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  String _fmtDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final days = _days;
    final discounted =
        (widget.price * (1 - widget.percent / 100) * 100).round() / 100;
    final endDate = days != null
        ? DateTime.now().add(Duration(days: days))
        : null;
    final pctLabel = widget.percent % 1 == 0
        ? widget.percent.toInt()
        : widget.percent;

    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.sm,
        bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Apply $pctLabel% discount',
            style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            widget.productName,
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Duration',
            style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final p in _presets)
                SelectPill(
                  label: '$p days',
                  selected: _preset == p,
                  onTap: () => setState(() => _preset = p),
                ),
              SelectPill(
                label: 'Custom…',
                selected: _isCustom,
                onTap: () => setState(() => _preset = -1),
              ),
            ],
          ),
          if (_isCustom)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: TextField(
                controller: _custom,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Days (1–365)'),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          // Live preview.
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: c.successSurface,
              borderRadius: AppRadius.mdAll,
              border: Border.all(color: c.success.withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'New price  ',
                      style: AppTypography.bodySmall.copyWith(
                        color: c.onSuccessSurface,
                      ),
                    ),
                    Text(
                      money(widget.price),
                      style: AppTypography.bodySmall.copyWith(
                        color: c.onSuccessSurface.withValues(alpha: 0.7),
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      money(discounted),
                      style: AppTypography.titleMedium.copyWith(
                        color: c.onSuccessSurface,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  endDate != null
                      ? 'Live until ${_fmtDate(endDate)} (${days!} day${days == 1 ? '' : 's'})'
                      : 'Enter a valid duration (1–365 days)',
                  style: AppTypography.bodySmall.copyWith(
                    color: c.onSuccessSurface,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: days == null ? 'Pick a duration' : 'Apply discount',
            onPressed: days == null ? null : () => Navigator.pop(context, days),
          ),
        ],
      ),
    );
  }
}

class _PromoOptions {
  _PromoOptions(this.campaignType, this.contentType, this.instructions);
  final String campaignType;
  final String contentType;
  final String? instructions;
}

/// Manually create a promotion: pick a product, a discount %, and a duration.
/// It's created already APPLIED (goes live immediately), with a live preview of
/// the resulting price + end date. Pops `true` on success.
class _ManualPromoSheet extends StatefulWidget {
  const _ManualPromoSheet();

  @override
  State<_ManualPromoSheet> createState() => _ManualPromoSheetState();
}

class _ManualPromoSheetState extends State<_ManualPromoSheet> {
  static const _discountPresets = [10, 15, 20, 25, 30, 40];
  static const _durationPresets = [3, 7, 14, 30];

  Map<String, dynamic>? _product;
  int _discountSel = 20; // a preset, or -1 for custom
  int _durationSel = 7; // a preset, or -1 for custom
  final _customDiscount = TextEditingController();
  final _customDuration = TextEditingController();
  bool _submitting = false;

  bool get _isCustomDiscount => _discountSel == -1;
  bool get _isCustomDuration => _durationSel == -1;

  int? get _discount {
    if (_isCustomDiscount) {
      final d = int.tryParse(_customDiscount.text.trim());
      return (d != null && d >= 1 && d <= 99) ? d : null;
    }
    return _discountSel;
  }

  int? get _days {
    if (_isCustomDuration) {
      final d = int.tryParse(_customDuration.text.trim());
      return (d != null && d >= 1 && d <= 365) ? d : null;
    }
    return _durationSel;
  }

  @override
  void dispose() {
    _customDiscount.dispose();
    _customDuration.dispose();
    super.dispose();
  }

  Future<void> _pickProduct() async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          const ProductPickerSheet(subtitle: 'Choose the product to discount.'),
    );
    if (picked != null && mounted) setState(() => _product = picked);
  }

  Future<void> _submit() async {
    final product = _product;
    final d = _discount;
    final days = _days;
    if (product == null) {
      showErrorSnack(context, 'Select a product');
      return;
    }
    if (d == null) {
      showErrorSnack(context, 'Enter a discount between 1 and 99%');
      return;
    }
    if (days == null) {
      showErrorSnack(context, 'Enter a duration between 1 and 365 days');
      return;
    }
    setState(() => _submitting = true);
    try {
      await promotionService.createManual(
        productId: product['product_id'].toString(),
        discountPercent: d,
        durationDays: days,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      // 409 if the product already has a live discount, etc.
      if (mounted) {
        setState(() => _submitting = false);
        showErrorSnack(context, e);
      }
    }
  }

  String _fmtDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final price = num.tryParse('${_product?['price'] ?? ''}') ?? 0;
    final d = _discount;
    final days = _days;
    final discounted = d == null
        ? null
        : (price * (1 - d / 100) * 100).round() / 100;
    final endDate = days == null
        ? null
        : DateTime.now().add(Duration(days: days));

    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.sm,
        bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'New promotion',
            style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            'Set a discount on a product — it goes live right away.',
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.lg),

          // Product selector.
          Text(
            'Product',
            style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.sm),
          InkWell(
            onTap: _pickProduct,
            borderRadius: AppRadius.mdAll,
            child: InputDecorator(
              isEmpty: false,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.inventory_2_outlined),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _product?['product_name']?.toString() ??
                          'Select a product',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyMedium.copyWith(
                        color: _product == null
                            ? c.textTertiary
                            : c.textPrimary,
                      ),
                    ),
                  ),
                  if (_product != null)
                    Text(
                      money(_product!['price']),
                      style: AppTypography.labelMedium.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  Icon(Icons.expand_more_rounded, color: c.textSecondary),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),

          // Discount %.
          Text(
            'Discount',
            style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final p in _discountPresets)
                SelectPill(
                  label: '$p%',
                  selected: _discountSel == p,
                  onTap: () => setState(() => _discountSel = p),
                ),
              SelectPill(
                label: 'Custom…',
                selected: _isCustomDiscount,
                onTap: () => setState(() => _discountSel = -1),
              ),
            ],
          ),
          if (_isCustomDiscount)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: TextField(
                controller: _customDiscount,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Discount % (1–99)',
                  suffixText: '%',
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),

          // Duration.
          Text(
            'Duration',
            style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final p in _durationPresets)
                SelectPill(
                  label: '$p days',
                  selected: _durationSel == p,
                  onTap: () => setState(() => _durationSel = p),
                ),
              SelectPill(
                label: 'Custom…',
                selected: _isCustomDuration,
                onTap: () => setState(() => _durationSel = -1),
              ),
            ],
          ),
          if (_isCustomDuration)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: TextField(
                controller: _customDuration,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Days (1–365)'),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),

          // Live preview.
          if (_product != null)
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: c.successSurface,
                borderRadius: AppRadius.mdAll,
                border: Border.all(color: c.success.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'New price  ',
                        style: AppTypography.bodySmall.copyWith(
                          color: c.onSuccessSurface,
                        ),
                      ),
                      Text(
                        money(price),
                        style: AppTypography.bodySmall.copyWith(
                          color: c.onSuccessSurface.withValues(alpha: 0.7),
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        discounted == null ? '—' : money(discounted),
                        style: AppTypography.titleMedium.copyWith(
                          color: c.onSuccessSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    (d != null && endDate != null)
                        ? 'Live until ${_fmtDate(endDate)} ($days day${days == 1 ? '' : 's'})'
                        : 'Pick a valid discount and duration',
                    style: AppTypography.bodySmall.copyWith(
                      color: c.onSuccessSurface,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: 'Start promotion',
            icon: Icons.local_offer_rounded,
            loading: _submitting,
            onPressed: _submitting ? null : _submit,
          ),
        ],
      ),
    );
  }
}

/// Options for generating promo content for a live promotion.
class _PromoContentSheet extends StatefulWidget {
  const _PromoContentSheet();
  @override
  State<_PromoContentSheet> createState() => _PromoContentSheetState();
}

class _PromoContentSheetState extends State<_PromoContentSheet> {
  static const _campaigns = [
    ('Sale / Discount', 'sale'),
    ('Clearance', 'clearance'),
    ('Festive / Eid', 'festive'),
    ('General', 'general'),
    ('Custom…', ''),
  ];
  int _campaignIndex = 0;
  String _contentType = 'BOTH';
  final _custom = TextEditingController();
  final _instructions = TextEditingController();

  bool get _isCustom => _campaigns[_campaignIndex].$2.isEmpty;

  @override
  void dispose() {
    _custom.dispose();
    _instructions.dispose();
    super.dispose();
  }

  void _submit() {
    final campaign = _isCustom
        ? _custom.text.trim()
        : _campaigns[_campaignIndex].$2;
    if (campaign.isEmpty) {
      showErrorSnack(context, 'Enter a campaign type');
      return;
    }
    Navigator.pop(
      context,
      _PromoOptions(campaign, _contentType, _instructions.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.sm,
        bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Generate promo content',
            style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Campaign type',
            style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (var i = 0; i < _campaigns.length; i++)
                SelectPill(
                  label: _campaigns[i].$1,
                  selected: _campaignIndex == i,
                  onTap: () => setState(() => _campaignIndex = i),
                ),
            ],
          ),
          if (_isCustom)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: TextField(
                controller: _custom,
                decoration: const InputDecoration(
                  labelText: 'Custom campaign type',
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Generate',
            style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.sm),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'CAPTION', label: Text('Caption')),
              ButtonSegment(value: 'IMAGE', label: Text('Image')),
              ButtonSegment(value: 'BOTH', label: Text('Both')),
            ],
            selected: {_contentType},
            onSelectionChanged: (s) => setState(() => _contentType = s.first),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _instructions,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Creative direction (optional)',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: 'Generate',
            icon: Icons.auto_awesome_rounded,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}
