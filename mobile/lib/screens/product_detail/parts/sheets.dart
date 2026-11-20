part of '../product_detail_screen.dart';

class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Skeleton(width: 80, height: 12),
              SizedBox(height: 10),
              Skeleton(width: 60, height: 30),
              SizedBox(height: 18),
              Skeleton(height: 36, radius: 999),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppCard(
          child: Column(
            children: List.generate(
              5,
              (_) => const Padding(
                padding: EdgeInsets.only(bottom: AppSpacing.md),
                child: Skeleton(height: 48, radius: 12),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AdjustStockSheet extends StatefulWidget {
  const _AdjustStockSheet({required this.productId});
  final String productId;

  @override
  State<_AdjustStockSheet> createState() => _AdjustStockSheetState();
}

class _AdjustStockSheetState extends State<_AdjustStockSheet> {
  final _qty = TextEditingController();
  String _changeType = 'RESTOCK';
  bool _busy = false;

  static const _types = ['RESTOCK', 'SALE', 'ADJUSTMENT', 'RETURN'];

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final delta = int.tryParse(_qty.text.trim());
    if (delta == null || delta == 0) {
      showErrorSnack(
        context,
        'Enter a non-zero quantity (use a minus sign to remove stock)',
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await productService.adjustStock(widget.productId, {
        'change_type': _changeType,
        'quantity_changed': delta,
      });
      if (mounted) {
        AppHaptics.confirm();
        final low = result['low_stock_notification'] != null;
        showSuccessSnack(
          context,
          low ? 'Stock adjusted — low-stock alert created' : 'Stock adjusted',
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e); // 400 if it would go negative
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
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
            'Adjust stock',
            style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            'Positive adds stock, negative removes it.',
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _qty,
            keyboardType: const TextInputType.numberWithOptions(signed: true),
            autofocus: true,
            style: AppTypography.headlineMedium.copyWith(color: c.textPrimary),
            textAlign: TextAlign.center,
            decoration: const InputDecoration(hintText: 'e.g. 20  or  -3'),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'REASON',
            style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final t in _types)
                GestureDetector(
                  onTap: () => setState(() => _changeType = t),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: _changeType == t ? c.brandSurface : c.surface,
                      borderRadius: AppRadius.pillAll,
                      border: Border.all(
                        color: _changeType == t ? c.brand : c.border,
                      ),
                    ),
                    child: Text(
                      t,
                      style: AppTypography.labelMedium.copyWith(
                        color: _changeType == t
                            ? c.onBrandSurface
                            : c.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          AppButton(
            label: 'Apply adjustment',
            loading: _busy,
            onPressed: _busy ? null : _submit,
          ),
        ],
      ),
    );
  }
}

/// Create-mode draft for one variant attribute (Color, Size, …) + its values.
class _AttrDraft {
  final TextEditingController name = TextEditingController();
  final TextEditingController valueInput = TextEditingController();
  final List<String> values = [];
  void dispose() {
    name.dispose();
    valueInput.dispose();
  }
}

/// Create-mode draft for one concrete variant (a value combination + its own
/// SKU / price / stock).
class _VariantDraft {
  _VariantDraft(this.values, {String sku = '', String price = ''})
    : sku = TextEditingController(text: sku),
      price = TextEditingController(text: price),
      stock = TextEditingController(text: '0');
  final Map<String, String> values;
  final TextEditingController sku;
  final TextEditingController price;
  final TextEditingController stock;
  void dispose() {
    sku.dispose();
    price.dispose();
    stock.dispose();
  }
}

/// Add one variant to an existing parent — pick a value on each axis + set its
/// SKU / price / stock (Module 4).
class _AddVariantSheet extends StatefulWidget {
  const _AddVariantSheet({required this.parentId, required this.attributes});
  final String parentId;
  final List<Map<String, dynamic>> attributes;

  @override
  State<_AddVariantSheet> createState() => _AddVariantSheetState();
}

class _AddVariantSheetState extends State<_AddVariantSheet> {
  final Map<String, String> _selected = {};
  final _sku = TextEditingController();
  final _price = TextEditingController();
  final _stock = TextEditingController(text: '0');
  final _threshold = TextEditingController(text: '0');
  bool _busy = false;

  @override
  void dispose() {
    _sku.dispose();
    _price.dispose();
    _stock.dispose();
    _threshold.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final values = <String, String>{};
    for (final a in widget.attributes) {
      final name = a['name']?.toString() ?? '';
      if (name.isEmpty) continue;
      final sel = _selected[name];
      if (sel == null) {
        showErrorSnack(context, 'Choose a value for $name');
        return;
      }
      values[name] = sel;
    }
    final price = num.tryParse(_price.text.trim());
    final stock = int.tryParse(_stock.text.trim());
    if (_sku.text.trim().isEmpty || price == null || stock == null) {
      showErrorSnack(context, 'SKU, price and stock are required');
      return;
    }
    setState(() => _busy = true);
    try {
      await productService.addVariant(widget.parentId, {
        'sku': _sku.text.trim(),
        'price': price,
        'stock_quantity': stock,
        'low_stock_threshold': int.tryParse(_threshold.text.trim()) ?? 0,
        'variant_values': values,
      });
      if (mounted) {
        showSuccessSnack(context, 'Variant added');
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      // 409 duplicate combination / 400 undeclared value.
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.sm,
        bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.lg,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Add variant',
              style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
            ),
            const SizedBox(height: AppSpacing.lg),
            for (final a in widget.attributes) ...[
              Text(
                (a['name'] ?? '').toString().toUpperCase(),
                style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final v
                      in (a['values'] is List ? a['values'] as List : []))
                    _choice(a['name']?.toString() ?? '', v.toString()),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            TextField(
              controller: _sku,
              decoration: const InputDecoration(labelText: 'SKU'),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _price,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Price'),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: TextField(
                    controller: _stock,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Stock'),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: TextField(
                    controller: _threshold,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Low-stock'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),
            AppButton(
              label: 'Add variant',
              loading: _busy,
              onPressed: _busy ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }

  Widget _choice(String axis, String value) {
    final c = context.colors;
    final selected = _selected[axis] == value;
    return GestureDetector(
      onTap: () => setState(() => _selected[axis] = value),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: selected ? c.brandSurface : c.surface,
          borderRadius: AppRadius.pillAll,
          border: Border.all(color: selected ? c.brand : c.border),
        ),
        child: Text(
          value,
          style: AppTypography.labelMedium.copyWith(
            color: selected ? c.onBrandSurface : c.textSecondary,
          ),
        ),
      ),
    );
  }
}
