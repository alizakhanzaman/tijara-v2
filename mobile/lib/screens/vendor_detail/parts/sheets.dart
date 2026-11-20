part of '../vendor_detail_screen.dart';

class _LinkedProductRow extends StatelessWidget {
  const _LinkedProductRow({required this.p});
  final Map<String, dynamic> p;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final product = (p['product'] as Map?)?.cast<String, dynamic>();
    final name =
        product?['product_name']?.toString() ??
        p['product_id']?.toString() ??
        '—';
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              _stat(context, Icons.sell_outlined, money(p['unit_price'])),
              const SizedBox(width: AppSpacing.lg),
              _stat(
                context,
                Icons.star_outline_rounded,
                '${p['quality_rating']}/5',
              ),
              const SizedBox(width: AppSpacing.lg),
              _stat(
                context,
                Icons.local_shipping_outlined,
                '${p['delivery_days']}d',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(BuildContext context, IconData icon, String text) {
    final c = context.colors;
    return Row(
      children: [
        Icon(icon, size: 15, color: c.textTertiary),
        const SizedBox(width: 4),
        Text(
          text,
          style: AppTypography.labelMedium.copyWith(color: c.textSecondary),
        ),
      ],
    );
  }
}

class _VendorSkeleton extends StatelessWidget {
  const _VendorSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: [
        AppCard(
          child: Row(
            children: const [
              Skeleton.circle(size: 60),
              SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Skeleton(width: 110, height: 12),
                    SizedBox(height: 8),
                    Skeleton(width: 80, height: 16),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppCard(
          child: Column(
            children: List.generate(
              4,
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

class _AddProductSheet extends StatefulWidget {
  const _AddProductSheet({required this.vendorId});
  final String vendorId;

  @override
  State<_AddProductSheet> createState() => _AddProductSheetState();
}

class _AddProductSheetState extends State<_AddProductSheet> {
  // Product is chosen via the shared ProductPickerSheet instead of a typed ID;
  // the submission/validation below is unchanged (still sends `product_id`).
  Map<String, dynamic>? _selected;
  final _price = TextEditingController();
  final _quality = TextEditingController();
  final _delivery = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _price.dispose();
    _quality.dispose();
    _delivery.dispose();
    super.dispose();
  }

  Future<void> _pickProduct() async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const ProductPickerSheet(
        subtitle: 'Select which of your products this vendor supplies.',
      ),
    );
    if (picked != null && mounted) setState(() => _selected = picked);
  }

  Future<void> _submit() async {
    final price = num.tryParse(_price.text.trim());
    final quality = num.tryParse(_quality.text.trim());
    final delivery = int.tryParse(_delivery.text.trim());
    final productId = _selected?['product_id']?.toString();
    if (productId == null ||
        price == null ||
        quality == null ||
        delivery == null) {
      showErrorSnack(
        context,
        'Select a product and fill price, quality (0–5) and delivery days',
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await vendorService.linkProduct(widget.vendorId, {
        'product_id': productId,
        'unit_price': price,
        'quality_rating': quality,
        'delivery_days': delivery,
      });
      if (mounted) {
        showSuccessSnack(context, 'Product linked');
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e); // 404 not-owned, 409 duplicate
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _productSelector(BuildContext context) {
    final c = context.colors;
    final name = _selected?['product_name']?.toString();
    return InkWell(
      onTap: _pickProduct,
      borderRadius: AppRadius.mdAll,
      child: InputDecorator(
        isEmpty: false,
        decoration: const InputDecoration(
          labelText: 'Product',
          prefixIcon: Icon(Icons.inventory_2_outlined),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                name ?? 'Select a product',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.bodyMedium.copyWith(
                  color: name == null ? c.textTertiary : c.textPrimary,
                ),
              ),
            ),
            Icon(Icons.expand_more_rounded, color: c.textSecondary),
          ],
        ),
      ),
    );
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
            'Link a product',
            style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            'Record this vendor\'s offer for one of your products — the unit '
            'price, quality and delivery time feed the composite score.',
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.lg),
          _productSelector(context),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Unit price',
              prefixIcon: Icon(Icons.sell_outlined),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _quality,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Quality rating (0–5)',
              prefixIcon: Icon(Icons.star_outline_rounded),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _delivery,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Delivery days',
              prefixIcon: Icon(Icons.local_shipping_outlined),
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          AppButton(
            label: 'Link product',
            loading: _busy,
            onPressed: _busy ? null : _submit,
          ),
        ],
      ),
    );
  }
}
