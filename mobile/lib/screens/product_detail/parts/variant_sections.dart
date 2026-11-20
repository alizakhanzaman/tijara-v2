part of '../product_detail_screen.dart';

extension _ProductVariantSections on _ProductDetailScreenState {
  /// Edit-mode banner on a variant CHILD, linking back to its parent.
  Widget _childVariantBanner() {
    final c = context.colors;
    final parentName = _parentRef?['product_name']?.toString() ?? 'product';
    final parentId = _parentRef?['product_id']?.toString();
    final vals = _variantValues.entries
        .map((e) => '${e.key}: ${e.value}')
        .toList();
    return AppCard(
      color: c.brandSurface,
      child: Row(
        children: [
          Icon(Icons.style_rounded, color: c.onBrandSurface, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Variant of $parentName',
                  style: AppTypography.labelMedium.copyWith(
                    color: c.onBrandSurface,
                  ),
                ),
                if (vals.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    vals.join(' · '),
                    style: AppTypography.bodySmall.copyWith(
                      color: c.onBrandSurface,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (parentId != null)
            TextButton(
              onPressed: () async {
                await context.push('/products/$parentId');
                if (mounted) _load();
              },
              child: const Text('Open'),
            ),
        ],
      ),
    );
  }

  /// Create-mode: define attributes, then generate + edit the variant matrix.
  Widget _variantBuilderSection() {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Variant attributes'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Add the axes (e.g. Color, Size) and their values, then generate '
                'the variants.',
                style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: AppSpacing.md),
              for (int i = 0; i < _attrDrafts.length; i++) _attrEditor(i),
              AppButton(
                label: 'Add attribute',
                icon: Icons.add_rounded,
                kind: AppButtonKind.secondary,
                expand: false,
                onPressed: () => _set(() => _attrDrafts.add(_AttrDraft())),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Generate variants',
          icon: Icons.grid_view_rounded,
          kind: AppButtonKind.secondary,
          onPressed: _generateVariants,
        ),
        if (_variantDrafts.isNotEmpty) ...[
          const SectionHeader('Variants'),
          Text(
            '${_variantDrafts.length} variants — set a SKU, price and stock for each.',
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.sm),
          for (int i = 0; i < _variantDrafts.length; i++) _variantEditor(i),
        ],
      ],
    );
  }

  Widget _attrEditor(int i) {
    final c = context.colors;
    final a = _attrDrafts[i];
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: c.surfaceMuted,
        borderRadius: AppRadius.mdAll,
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: a.name,
                  decoration: const InputDecoration(
                    labelText: 'Attribute name (e.g. Color)',
                    isDense: true,
                  ),
                ),
              ),
              IconButton(
                icon: Icon(Icons.close_rounded, color: c.textTertiary),
                onPressed: () => _set(() => _attrDrafts.removeAt(i).dispose()),
              ),
            ],
          ),
          if (a.values.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final v in a.values)
                  _valueChip(v, () => _set(() => a.values.remove(v))),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: a.valueInput,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Add a value (e.g. Blue)',
                    isDense: true,
                  ),
                  onSubmitted: (_) => _addValue(a),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              IconButton(
                icon: Icon(Icons.add_circle_outline_rounded, color: c.brand),
                onPressed: () => _addValue(a),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _valueChip(String label, VoidCallback onRemove) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.only(
        left: AppSpacing.md,
        right: 6,
        top: 5,
        bottom: 5,
      ),
      decoration: BoxDecoration(
        color: c.brandSurface,
        borderRadius: AppRadius.pillAll,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: AppTypography.labelMedium.copyWith(color: c.onBrandSurface),
          ),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: onRemove,
            child: Icon(Icons.close_rounded, size: 15, color: c.onBrandSurface),
          ),
        ],
      ),
    );
  }

  Widget _variantEditor(int i) {
    final c = context.colors;
    final v = _variantDrafts[i];
    final label = v.values.values.join(' / ');
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: AppTypography.titleSmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    color: c.danger,
                    size: 20,
                  ),
                  onPressed: () =>
                      _set(() => _variantDrafts.removeAt(i).dispose()),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: v.sku,
              decoration: const InputDecoration(
                labelText: 'SKU',
                isDense: true,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: v.price,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Price',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: TextField(
                    controller: v.stock,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Stock',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _variantRow(Map<String, dynamic> v) {
    final c = context.colors;
    final vals = v['variant_values'] is Map
        ? Map<String, dynamic>.from(v['variant_values'] as Map)
        : <String, dynamic>{};
    final label = vals.values.map((e) => e.toString()).join(' / ');
    final qty = (v['stock_quantity'] as num?)?.toInt() ?? 0;
    final low = qty <= ((v['low_stock_threshold'] as num?)?.toInt() ?? 0);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppCard(
        padding: const EdgeInsets.all(AppSpacing.md),
        onTap: () async {
          await context.push('/products/${v['product_id']}');
          if (mounted) _load();
        },
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label.isEmpty
                        ? (v['product_name']?.toString() ?? '—')
                        : label,
                    style: AppTypography.titleSmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'SKU ${v['sku']} · ${money(v['price'])}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.labelSmall.copyWith(
                      color: c.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            StatusPill(
              '$qty',
              tone: low ? PillTone.danger : PillTone.success,
              dense: true,
            ),
            const SizedBox(width: AppSpacing.xs),
            Icon(Icons.chevron_right_rounded, color: c.textTertiary),
          ],
        ),
      ),
    );
  }
}
