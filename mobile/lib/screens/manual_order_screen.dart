import 'package:flutter/material.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

/// Module 4 (FE-6) — manually log a walk-in / phone sale.
///
/// The retailer adds catalog products with quantities (live stock + price shown),
/// sees a running total, and confirms → POST /orders/manual, which validates
/// stock, creates a CONFIRMED order, and deducts inventory (same ledgered path as
/// an agent order). Prices come from the catalog; the screen only sends
/// product_id + quantity.
class ManualOrderScreen extends StatefulWidget {
  const ManualOrderScreen({super.key});

  @override
  State<ManualOrderScreen> createState() => _ManualOrderScreenState();
}

class _ManualOrderScreenState extends State<ManualOrderScreen> {
  // product_id -> { product, quantity }
  final Map<String, _Line> _lines = {};
  bool _submitting = false;

  num get _total => _lines.values.fold<num>(
    0,
    (sum, l) => sum + (num.tryParse('${l.product['price']}') ?? 0) * l.quantity,
  );

  Future<void> _addProduct() async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ProductPickerSheet(
        title: 'Add a product',
        subtitle: 'Only in-stock products can be added to a sale.',
        excludeIds: _lines.keys.toSet(),
        inStockOnly: true,
      ),
    );
    if (picked == null) return;
    final id = picked['product_id'].toString();
    setState(() => _lines[id] = _Line(product: picked, quantity: 1));
  }

  void _setQty(String id, int qty) {
    final line = _lines[id];
    if (line == null) return;
    final stock = (line.product['stock_quantity'] as num?)?.toInt() ?? 0;
    final clamped = qty.clamp(1, stock == 0 ? 1 : stock);
    setState(() => line.quantity = clamped);
  }

  Future<void> _submit() async {
    if (_lines.isEmpty) return;
    setState(() => _submitting = true);
    try {
      final items = _lines.values
          .map(
            (l) => {
              'product_id': l.product['product_id'],
              'quantity': l.quantity,
            },
          )
          .toList();
      await orderService.createManualOrder(items);
      if (!mounted) return;
      // The one high-impact "order confirmed" beat — a Lottie celebration
      // (reference integration; falls back to the drawn check + honours
      // reduce-motion). Inserted on the root overlay so it survives the pop.
      showOrderCelebration(context, message: 'Order confirmed');
      Navigator.of(context).pop(true); // signal the list to refresh
    } catch (e) {
      if (!mounted) return;
      // 400 insufficient stock / 409 race are surfaced verbatim.
      showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lines = _lines.values.toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('New manual order'),
        actions: [
          // "Add product" lives in the app bar so it never overlaps the bottom
          // "Create order" bar.
          if (lines.isNotEmpty)
            OnAppBar(
              child: TextButton.icon(
                onPressed: _addProduct,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add'),
              ),
            ),
        ],
      ),
      bottomNavigationBar: lines.isEmpty ? null : _bottomBar(context),
      body: lines.isEmpty
          ? EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'Build a walk-in sale',
              message:
                  'Add products to log a walk-in or phone order. Stock is '
                  'deducted when you confirm.',
              actionLabel: 'Add product',
              onAction: _addProduct,
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    0,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: c.textTertiary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Stock is deducted when you confirm this sale.',
                          style: AppTypography.bodySmall.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.md,
                    ),
                    itemCount: lines.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.md),
                    // Keyed so an added line animates in once and existing lines
                    // don't replay when one is removed.
                    itemBuilder: (context, i) => Entrance(
                      key: ValueKey(lines[i].product['product_id']),
                      index: i,
                      child: _lineCard(lines[i]),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _lineCard(_Line l) {
    final c = context.colors;
    final id = l.product['product_id'].toString();
    final name = l.product['product_name']?.toString() ?? '—';
    final price = l.product['price'];
    final stock = (l.product['stock_quantity'] as num?)?.toInt() ?? 0;
    final lineTotal = (num.tryParse('$price') ?? 0) * l.quantity;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: AppTypography.titleSmall.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${money(price)}  ·  $stock in stock',
                      style: AppTypography.labelSmall.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _lines.remove(id)),
                icon: Icon(
                  Icons.close_rounded,
                  color: c.textTertiary,
                  size: 20,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              QtyStepper(
                value: l.quantity,
                onDec: l.quantity > 1
                    ? () => _setQty(id, l.quantity - 1)
                    : null,
                onInc: l.quantity < stock
                    ? () => _setQty(id, l.quantity + 1)
                    : null,
              ),
              const Spacer(),
              Text(
                money(lineTotal),
                style: AppTypography.titleMedium.copyWith(color: c.brand),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bottomBar(BuildContext context) {
    final c = context.colors;
    final count = _lines.length;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.lg,
          AppSpacing.md,
        ),
        decoration: BoxDecoration(
          color: c.surface,
          border: Border(top: BorderSide(color: c.border)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Total',
                  style: AppTypography.bodyMedium.copyWith(
                    color: c.textSecondary,
                  ),
                ),
                AnimatedCounter(
                  value: _total,
                  format: money,
                  duration: AppMotion.base,
                  style: AppTypography.numeric(24, color: c.textPrimary),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            AppButton(
              label: 'Create order · $count item${count == 1 ? '' : 's'}',
              icon: Icons.check_rounded,
              loading: _submitting,
              onPressed: _submitting ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}

class _Line {
  _Line({required this.product, required this.quantity});
  final Map<String, dynamic> product;
  int quantity;
}
