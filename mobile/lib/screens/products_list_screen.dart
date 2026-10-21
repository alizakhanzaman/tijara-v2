import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/config.dart';
import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

class ProductsListScreen extends StatefulWidget {
  const ProductsListScreen({super.key});

  @override
  State<ProductsListScreen> createState() => _ProductsListScreenState();
}

class _ProductsListScreenState extends State<ProductsListScreen> {
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _products = [];
  final Set<String> _categories = {};
  String? _category; // null = All
  String _search = '';
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final products = await productService.listProducts(
        category: _category,
        search: _search,
      );
      // Keep the category chips populated from the unfiltered view.
      if (_category == null && _search.isEmpty) {
        _categories
          ..clear()
          ..addAll(
            products
                .map((p) => p['category']?.toString() ?? '')
                .where((c) => c.isNotEmpty),
          );
      }
      setState(() {
        _products = products;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  bool _isLow(Map<String, dynamic> p) {
    final qty = (p['stock_quantity'] as num?)?.toInt() ?? 0;
    final threshold = (p['low_stock_threshold'] as num?)?.toInt() ?? 0;
    return qty <= threshold;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Products')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await context.push('/products/new');
          _load();
        },
        icon: const Icon(Icons.add_rounded),
        label: const Text('New product'),
      ),
      body: Column(
        children: [
          _searchAndFilter(context),
          Expanded(
            child: _loading
                ? const SkeletonList(itemCount: 7)
                : _error != null
                ? ErrorStateView(error: _error!, onRetry: _load)
                : AppRefresh(
                    onRefresh: _load,
                    child: _products.isEmpty
                        ? EmptyState(
                            icon: Icons.inventory_2_outlined,
                            title: _search.isNotEmpty || _category != null
                                ? 'No matching products'
                                : 'No products yet',
                            message: _search.isNotEmpty || _category != null
                                ? 'Try a different search or category filter.'
                                : 'Add your first product to start selling '
                                      'through the AI agent.',
                            actionLabel: _search.isEmpty && _category == null
                                ? 'Add product'
                                : null,
                            onAction: _search.isEmpty && _category == null
                                ? () async {
                                    await context.push('/products/new');
                                    _load();
                                  }
                                : null,
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.lg,
                              AppSpacing.sm,
                              AppSpacing.lg,
                              100,
                            ),
                            itemCount: _products.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: AppSpacing.md),
                            itemBuilder: (context, i) => Entrance(
                              index: i,
                              child: _ProductRow(
                                product: _products[i],
                                isLow: _isLow(_products[i]),
                                onTap: () async {
                                  await context.push(
                                    '/products/${_products[i]['product_id']}',
                                  );
                                  _load();
                                },
                              ),
                            ),
                          ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _searchAndFilter(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: TextField(
            controller: _searchCtrl,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search by name',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _search.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _search = '');
                        _load();
                      },
                    ),
            ),
            onSubmitted: (v) {
              setState(() => _search = v.trim());
              _load();
            },
          ),
        ),
        if (_categories.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              children: [
                _CategoryChip(
                  label: 'All',
                  selected: _category == null,
                  onTap: () {
                    setState(() => _category = null);
                    _load();
                  },
                ),
                for (final cat in _categories)
                  _CategoryChip(
                    label: cat,
                    selected: _category == cat,
                    onTap: () {
                      setState(() => _category = cat);
                      _load();
                    },
                  ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.xs),
      ],
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          decoration: BoxDecoration(
            color: selected ? c.brand : c.surface,
            borderRadius: AppRadius.pillAll,
            border: Border.all(color: selected ? c.brand : c.border),
          ),
          child: Text(
            label,
            style: AppTypography.labelMedium.copyWith(
              color: selected ? c.onBrand : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({
    required this.product,
    required this.isLow,
    required this.onTap,
  });
  final Map<String, dynamic> product;
  final bool isLow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final p = product;
    final qty = (p['stock_quantity'] as num?)?.toInt() ?? 0;
    final isVariantParent = p['is_variant_parent'] == true;
    final variantCount = (p['variant_count'] as num?)?.toInt() ?? 0;
    final hasDiscount =
        p['discount_expires_at'] != null && p['discounted_price'] != null;
    final pct = num.tryParse('${p['discount_percent'] ?? ''}');
    final pctLabel = pct == null
        ? ''
        : (pct % 1 == 0 ? '${pct.toInt()}%' : '$pct%');
    final imageUrl = p['image_url']?.toString();

    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onTap,
      child: Row(
        children: [
          _ProductThumb(
            imageUrl: imageUrl,
            category: p['category']?.toString(),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p['product_name']?.toString() ?? '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'SKU ${p['sku']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.labelSmall.copyWith(
                          color: c.textTertiary,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    if (isVariantParent)
                      Text(
                        '$variantCount option${variantCount == 1 ? '' : 's'}',
                        style: AppTypography.titleSmall.copyWith(
                          color: c.textPrimary,
                        ),
                      )
                    else if (hasDiscount) ...[
                      Text(
                        money(p['price']),
                        style: AppTypography.bodySmall.copyWith(
                          color: c.textTertiary,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        money(p['discounted_price']),
                        style: AppTypography.titleSmall.copyWith(
                          color: c.textPrimary,
                        ),
                      ),
                    ] else
                      Text(
                        money(p['price']),
                        style: AppTypography.titleSmall.copyWith(
                          color: c.textPrimary,
                        ),
                      ),
                  ],
                ),
                if (!isVariantParent && hasDiscount) ...[
                  const SizedBox(height: 5),
                  StatusPill(
                    '🏷 $pctLabel OFF',
                    tone: PillTone.brand,
                    dot: false,
                    dense: true,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          isVariantParent
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    StatusPill(
                      '$variantCount',
                      tone: PillTone.brand,
                      dot: false,
                      dense: true,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'variants',
                      style: AppTypography.labelSmall.copyWith(
                        color: c.textTertiary,
                        fontSize: 10,
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    StatusPill(
                      '$qty',
                      tone: isLow ? PillTone.danger : PillTone.success,
                      dense: true,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isLow ? 'Low stock' : 'in stock',
                      style: AppTypography.labelSmall.copyWith(
                        color: isLow ? c.danger : c.textTertiary,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
        ],
      ),
    );
  }
}

/// Product thumbnail — the real photo when present, else a category-tinted icon.
class _ProductThumb extends StatelessWidget {
  const _ProductThumb({this.imageUrl, this.category});
  final String? imageUrl;
  final String? category;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final url = imageUrl?.trim() ?? '';
    return Container(
      width: 48,
      height: 48,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.brandSurface,
        borderRadius: AppRadius.mdAll,
      ),
      child: url.isNotEmpty
          ? Image.network(
              AppConfig.absoluteUrl(url),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  Icon(Icons.inventory_2_outlined, color: c.brand, size: 22),
            )
          : Icon(Icons.inventory_2_outlined, color: c.brand, size: 22),
    );
  }
}
