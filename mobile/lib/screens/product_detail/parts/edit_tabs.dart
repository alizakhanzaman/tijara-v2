part of '../product_detail_screen.dart';

/// Stock, Variants and Marketing tab bodies for the edit layout.
extension _ProductEditTabs on _ProductDetailScreenState {
  // ── Stock tab (simple product / variant child) ──────────────────────────

  List<Widget> _stockTabChildren() {
    final c = context.colors;
    return [
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'IN STOCK',
              style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
            ),
            const SizedBox(height: 2),
            Text(
              '$_stock',
              style: AppTypography.numeric(
                34,
                color: _isLow ? c.danger : c.textPrimary,
              ),
            ),
            if (_isLow)
              Row(
                children: [
                  Icon(Icons.warning_amber_rounded, size: 16, color: c.danger),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      'At/below low-stock threshold',
                      style: AppTypography.bodySmall.copyWith(color: c.danger),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'Adjust stock',
              icon: Icons.tune_rounded,
              onPressed: _openAdjustStock,
            ),
          ],
        ),
      ),
      const SectionHeader('More about this stock'),
      AppCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            _linkRow(
              icon: Icons.history_rounded,
              title: 'Stock history',
              subtitle: 'Every restock, sale and adjustment',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => StockHistoryScreen(
                    productId: widget.productId!,
                    productName: _name.text,
                  ),
                ),
              ),
            ),
            Divider(height: 1, color: c.divider),
            _linkRow(
              icon: Icons.insights_rounded,
              title: 'Forecast',
              subtitle: 'Expected demand and stock-out risk',
              onTap: () => context.push(
                '/forecasting/product/${widget.productId}?name=${Uri.encodeComponent(_name.text)}',
              ),
            ),
            Divider(height: 1, color: c.divider),
            _linkRow(
              icon: Icons.recommend_rounded,
              title: 'Recommend vendor',
              subtitle: 'AI picks the best supplier to restock from',
              onTap: _recommendVendor,
            ),
          ],
        ),
      ),
    ];
  }

  Widget _linkRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final c = context.colors;
    return ListTile(
      minTileHeight: 64,
      onTap: onTap,
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: c.brandSurface,
          borderRadius: AppRadius.mdAll,
        ),
        child: Icon(icon, color: c.onBrandSurface, size: 20),
      ),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
      ),
      trailing: Icon(Icons.chevron_right_rounded, color: c.textTertiary),
    );
  }

  // ── Variants tab (parent) ───────────────────────────────────────────────

  List<Widget> _variantsTabChildren() {
    final c = context.colors;
    return [
      const SectionHeader('Variants'),
      if (_variants.isEmpty)
        AppCard(
          child: Text(
            'No variants yet. Tap "Add variant" below.',
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
        )
      else
        for (final v in _variants) _variantRow(v),
    ];
  }

  // ── Marketing tab ───────────────────────────────────────────────────────

  List<Widget> _marketingTabChildren() {
    final c = context.colors;
    final hasPhoto = (_imageUrl ?? '').trim().isNotEmpty;
    return [
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, color: c.brand),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    _isParentEdit
                        ? 'Promote the whole collection'
                        : 'Promote this product',
                    style: AppTypography.titleSmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Get ready-to-post captions and promo images for WhatsApp and '
              'Instagram, made from your product photo.',
              style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'Marketing',
              icon: Icons.auto_awesome_rounded,
              onPressed: () =>
                  context.push('/marketing/new?productId=${widget.productId}'),
            ),
          ],
        ),
      ),
      if (!hasPhoto) ...[
        const SizedBox(height: AppSpacing.md),
        const InfoBanner(
          tone: PillTone.info,
          message:
              'Tip: add a photo on the Details tab — promo images are built from it.',
        ),
      ],
      if (_discountedPrice != null) ...[
        const SectionHeader('Live discount'),
        _discountBanner(),
        const SizedBox(height: AppSpacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => context.push('/promotions'),
            icon: const Icon(Icons.local_offer_outlined, size: 18),
            label: const Text('Manage in Promotions'),
          ),
        ),
      ],
    ];
  }
}
