part of '../products_list_screen.dart';

/// Category chip, product row and thumbnail.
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
