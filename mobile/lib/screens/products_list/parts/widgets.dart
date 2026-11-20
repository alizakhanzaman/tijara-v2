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

/// Product card ("Modern Bazaar" / MOYA): a soft image well, the name, SKU,
/// the price in the display face, a stock / variants pill and a round green
/// action button. Same data and the same tap as before.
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
    final priceStyle = AppTypography.numeric(20, color: c.textPrimary);

    Widget stockPill() {
      if (isVariantParent) {
        return StatusPill(
          '$variantCount variant${variantCount == 1 ? '' : 's'}',
          tone: PillTone.brand,
          dot: false,
          dense: true,
        );
      }
      return isLow
          ? _LowStockChip(qty: qty)
          : StatusPill('$qty in stock', tone: PillTone.success, dense: true);
    }

    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.sm),
      onTap: onTap,
      child: Row(
        children: [
          _ProductThumb(
            imageUrl: imageUrl,
            category: p['category']?.toString(),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p['product_name']?.toString() ?? '—',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.titleSmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  Text(
                    'SKU ${p['sku']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.labelSmall.copyWith(
                      color: c.textTertiary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.end,
                    spacing: AppSpacing.sm,
                    children: [
                      if (isVariantParent)
                        Text(
                          '$variantCount option${variantCount == 1 ? '' : 's'}',
                          style: priceStyle,
                        )
                      else if (hasDiscount) ...[
                        Text(money(p['discounted_price']), style: priceStyle),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            money(p['price']),
                            style: AppTypography.bodySmall.copyWith(
                              color: c.textTertiary,
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                        ),
                      ] else
                        Text(money(p['price']), style: priceStyle),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      stockPill(),
                      if (!isVariantParent && hasDiscount)
                        StatusPill(
                          '🏷 $pctLabel OFF',
                          tone: PillTone.brand,
                          dot: false,
                          dense: true,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          // Round green action (MOYA's "+"): opens the product, like the card.
          ExcludeSemantics(
            child: Material(
              color: c.brand,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onTap,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    size: 20,
                    color: c.onBrand,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
    );
  }
}

/// The one vermillion highlight on a low-stock product.
class _LowStockChip extends StatelessWidget {
  const _LowStockChip({required this.qty});
  final int qty;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.accentSurface,
        borderRadius: AppRadius.pillAll,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.warning_amber_rounded, size: 13, color: c.accent),
          const SizedBox(width: 4),
          Text(
            'Low stock · $qty',
            style: AppTypography.labelSmall.copyWith(color: c.onAccentSurface),
          ),
        ],
      ),
    );
  }
}

/// Image well: the real photo on a soft bone tile, or a line-art placeholder
/// (a bag for clothing/apparel, a crate of goods otherwise) — never a grey box.
class _ProductThumb extends StatelessWidget {
  const _ProductThumb({this.imageUrl, this.category});
  final String? imageUrl;
  final String? category;

  BrandArtKind get _placeholder {
    final cat = (category ?? '').toLowerCase();
    const soft = ['cloth', 'apparel', 'fashion', 'wear', 'shoe', 'cosmetic'];
    return soft.any(cat.contains) ? BrandArtKind.bagParcel : BrandArtKind.crate;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final url = imageUrl?.trim() ?? '';
    final placeholder = Padding(
      padding: const EdgeInsets.all(16),
      child: BrandArt(_placeholder),
    );
    return Container(
      width: 84,
      height: 84,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.surfaceMuted,
        borderRadius: AppRadius.lgAll,
      ),
      child: url.isNotEmpty
          ? Image.network(
              AppConfig.absoluteUrl(url),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => placeholder,
            )
          : placeholder,
    );
  }
}
