part of '../bundle_detail_screen.dart';

class _BundleSkeleton extends StatelessWidget {
  const _BundleSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: const [
        AppCard(
          child: Column(
            children: [
              Skeleton(height: 48, radius: 12),
              SizedBox(height: AppSpacing.md),
              Skeleton(height: 48, radius: 12),
            ],
          ),
        ),
        SizedBox(height: AppSpacing.xl),
        Skeleton(height: 64, radius: 16),
        SizedBox(height: AppSpacing.sm),
        Skeleton(height: 64, radius: 16),
      ],
    );
  }
}

/// Bottom sheet: pick one of the retailer's products + a quantity to add to the
/// bundle. Only products not already in the bundle are passed in.
class _AddBundleItemSheet extends StatefulWidget {
  const _AddBundleItemSheet({required this.products});
  final List<Map<String, dynamic>> products;

  @override
  State<_AddBundleItemSheet> createState() => _AddBundleItemSheetState();
}

class _AddBundleItemSheetState extends State<_AddBundleItemSheet> {
  String? _productId;
  int _quantity = 1;

  @override
  void initState() {
    super.initState();
    if (widget.products.isNotEmpty) {
      _productId = widget.products.first['product_id'].toString();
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
            'Add a product',
            style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (widget.products.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
              child: Text(
                'All your products are already in this bundle.',
                style: AppTypography.bodyMedium.copyWith(
                  color: c.textSecondary,
                ),
              ),
            )
          else ...[
            DropdownButtonFormField<String>(
              initialValue: _productId,
              isExpanded: true,
              borderRadius: AppRadius.mdAll,
              decoration: const InputDecoration(labelText: 'Product'),
              items: widget.products
                  .map(
                    (p) => DropdownMenuItem(
                      value: p['product_id'].toString(),
                      child: Text(
                        '${p['product_name']}  (${money(p['price'])})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => _productId = v),
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Text(
                  'Quantity',
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                const Spacer(),
                QtyStepper(
                  value: _quantity,
                  onDec: _quantity > 1
                      ? () => setState(() => _quantity--)
                      : null,
                  onInc: () => setState(() => _quantity++),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'Add to bundle',
              onPressed: _productId == null
                  ? null
                  : () {
                      final p = widget.products.firstWhere(
                        (x) => x['product_id'].toString() == _productId,
                      );
                      Navigator.pop(context, {
                        'product_id': _productId,
                        'product_name': p['product_name'],
                        'price': p['price'],
                        'quantity': _quantity,
                      });
                    },
            ),
          ],
        ],
      ),
    );
  }
}
