import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../locator.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../helpers.dart';
import 'app_card.dart';
import 'state_views.dart';

/// A reusable bottom-sheet product picker: lists the retailer's products with a
/// live name search, and returns the selected product map on tap. Shared by the
/// vendor "Link a product" sheet and the AI vendor-recommendation generator so
/// product selection looks and behaves identically everywhere.
///
/// Usage:
/// ```dart
/// final picked = await showModalBottomSheet<Map<String, dynamic>>(
///   context: context, isScrollControlled: true,
///   builder: (_) => const ProductPickerSheet(subtitle: '…'),
/// );
/// ```
class ProductPickerSheet extends StatefulWidget {
  const ProductPickerSheet({
    super.key,
    this.title = 'Choose a product',
    this.subtitle,
    this.excludeIds = const {},
    this.inStockOnly = false,
  });

  final String title;
  final String? subtitle;

  /// Product ids to omit (e.g. items already added to an order).
  final Set<String> excludeIds;

  /// When true, only products with stock > 0 are shown (can't sell what you
  /// don't have — used by the manual-order flow).
  final bool inStockOnly;

  @override
  State<ProductPickerSheet> createState() => _ProductPickerSheetState();
}

class _ProductPickerSheetState extends State<ProductPickerSheet> {
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _products = [];
  String _query = '';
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
      final list = await productService.listProducts();
      if (!mounted) return;
      setState(() {
        _products = list.where((p) {
          if (widget.excludeIds.contains(p['product_id'].toString())) {
            return false;
          }
          if (widget.inStockOnly &&
              ((p['stock_quantity'] as num?)?.toInt() ?? 0) <= 0) {
            return false;
          }
          return true;
        }).toList();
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

  List<Map<String, dynamic>> get _filtered {
    if (_query.isEmpty) return _products;
    final q = _query.toLowerCase();
    return _products.where((p) {
      final name = (p['product_name']?.toString() ?? '').toLowerCase();
      final sku = (p['sku']?.toString() ?? '').toLowerCase();
      return name.contains(q) || sku.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Cap the sheet so it never covers the whole screen; the list scrolls.
    final maxHeight = MediaQuery.of(context).size.height * 0.8;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: EdgeInsets.only(
            left: AppSpacing.lg,
            right: AppSpacing.lg,
            top: AppSpacing.xs,
            bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.sm,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.title,
                style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
              ),
              if (widget.subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  widget.subtitle!,
                  style: AppTypography.bodySmall.copyWith(
                    color: c.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _searchCtrl,
                decoration: const InputDecoration(
                  hintText: 'Search products',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
                onChanged: (v) => setState(() => _query = v.trim()),
              ),
              const SizedBox(height: AppSpacing.md),
              Flexible(child: _list(context)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list(BuildContext context) {
    final c = context.colors;
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(errorText(_error!), style: TextStyle(color: c.danger)),
      );
    }
    final items = _filtered;
    if (_products.isEmpty) {
      return const EmptyState(
        icon: Icons.inventory_2_outlined,
        title: 'No products yet',
        message: 'Add a product first, then link it here.',
        scrollable: false,
      );
    }
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(
          'No products match "$_query".',
          textAlign: TextAlign.center,
          style: AppTypography.bodyMedium.copyWith(color: c.textSecondary),
        ),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, i) {
        final p = items[i];
        final stock = (p['stock_quantity'] as num?)?.toInt() ?? 0;
        final url = p['image_url']?.toString() ?? '';
        return AppCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          onTap: () => Navigator.of(context).pop(p),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: c.brandSurface,
                  borderRadius: AppRadius.mdAll,
                ),
                child: url.isNotEmpty
                    ? Image.network(
                        AppConfig.absoluteUrl(url),
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Icon(
                          Icons.inventory_2_outlined,
                          size: 20,
                          color: c.brand,
                        ),
                      )
                    : Icon(
                        Icons.inventory_2_outlined,
                        size: 20,
                        color: c.brand,
                      ),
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
                    Text(
                      'SKU ${p['sku'] ?? '—'}  ·  In stock: $stock',
                      style: AppTypography.labelSmall.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.textTertiary),
            ],
          ),
        );
      },
    );
  }
}
