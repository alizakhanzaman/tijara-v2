part of '../promotions_screen.dart';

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

    // Form scrolls; "Start promotion" stays pinned beneath it.
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.md,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'New promotion',
                    style: AppTypography.titleLarge.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Set a discount on a product — it goes live right away.',
                    style: AppTypography.bodySmall.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // Product selector.
                  Text(
                    'Product',
                    style: AppTypography.titleSmall.copyWith(
                      color: c.textPrimary,
                    ),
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
                          Icon(
                            Icons.expand_more_rounded,
                            color: c.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // Discount %.
                  Text(
                    'Discount',
                    style: AppTypography.titleSmall.copyWith(
                      color: c.textPrimary,
                    ),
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
                    style: AppTypography.titleSmall.copyWith(
                      color: c.textPrimary,
                    ),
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
                        decoration: const InputDecoration(
                          labelText: 'Days (1–365)',
                        ),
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
                        border: Border.all(
                          color: c.success.withValues(alpha: 0.3),
                        ),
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
                                  color: c.onSuccessSurface.withValues(
                                    alpha: 0.7,
                                  ),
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
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: AppButton(
              label: 'Start promotion',
              icon: Icons.local_offer_rounded,
              loading: _submitting,
              onPressed: _submitting ? null : _submit,
            ),
          ),
        ],
      ),
    );
  }
}
