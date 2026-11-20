part of '../product_detail_screen.dart';

/// Edit/view layout: a summary header (photo, name, price, stock, status) that
/// scrolls away above pinned tabs.
///
/// - Simple product / variant child → **Details · Stock · Marketing**
/// - Variant parent → **Details · Variants · Marketing**
///
/// Every pre-redesign action is still here (see REDESIGN_INVENTORY.md):
/// Adjust stock / Stock history / Forecast / Recommend vendor on the Stock tab;
/// photo, fields, unit & packaging, keywords, Deactivate/Reactivate on Details;
/// Marketing on Marketing; Overall analytics + Add variant for a parent.
extension _ProductEditView on _ProductDetailScreenState {
  Widget _editView() {
    final name = _name.text.trim().isEmpty ? 'Product' : _name.text.trim();
    final eyebrow = _isParentEdit
        ? 'Variant product'
        : _isChildEdit
        ? 'Variant'
        : 'Product';
    final saveBar = StickyActionBar(
      primary: AppButton(
        label: 'Save changes',
        icon: Icons.check_rounded,
        loading: _saving,
        onPressed: _saving ? null : _save,
      ),
    );
    return TabbedDetailScaffold(
      appBar: AppBar(title: _contextTitle(eyebrow, name)),
      header: _editHeader(name, eyebrow),
      tabs: _isParentEdit
          ? [
              DetailTab(
                label: 'Details',
                icon: Icons.edit_note_rounded,
                children: _detailsTabChildren(),
                actionBar: saveBar,
              ),
              DetailTab(
                label: 'Variants',
                icon: Icons.style_rounded,
                children: _variantsTabChildren(),
                actionBar: StickyActionBar(
                  primary: AppButton(
                    label: 'Add variant',
                    icon: Icons.add_rounded,
                    onPressed: _openAddVariant,
                  ),
                ),
              ),
              DetailTab(
                label: 'Marketing',
                icon: Icons.auto_awesome_rounded,
                children: _marketingTabChildren(),
              ),
            ]
          : [
              DetailTab(
                label: 'Details',
                icon: Icons.edit_note_rounded,
                children: _detailsTabChildren(),
                actionBar: saveBar,
              ),
              DetailTab(
                label: 'Stock',
                icon: Icons.inventory_2_outlined,
                children: _stockTabChildren(),
              ),
              DetailTab(
                label: 'Marketing',
                icon: Icons.auto_awesome_rounded,
                children: _marketingTabChildren(),
              ),
            ],
    );
  }

  /// "PRODUCT" eyebrow over the name, so a detail screen always shows context.
  Widget _contextTitle(String eyebrow, String name) {
    final fg = AppTheme.appBarFg(context.colors);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          eyebrow.toUpperCase(),
          style: AppTypography.labelSmall.copyWith(
            color: fg.withValues(alpha: 0.8),
          ),
        ),
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.titleMedium.copyWith(color: fg),
        ),
      ],
    );
  }

  // ── Header ──────────────────────────────────────────────────────────────

  Widget _editHeader(String name, String eyebrow) {
    final status = _isActive
        ? const StatusPill('Active', tone: PillTone.success)
        : const StatusPill('Deactivated', tone: PillTone.warning);
    if (_isParentEdit) {
      final n = _variants.length;
      final totalStock = _variants.fold<int>(
        0,
        (sum, v) => sum + ((v['stock_quantity'] as num?)?.toInt() ?? 0),
      );
      return SummaryHeaderCard(
        eyebrow: eyebrow,
        title: name,
        leading: _thumb(),
        status: status,
        facts: [
          SummaryFact('Variants', '$n'),
          SummaryFact('Total stock', '$totalStock'),
        ],
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Stock & price live on each variant.',
              style: AppTypography.bodySmall.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            // Parent-level aggregate analytics across all variants (Module 4×6).
            AppButton(
              label: 'Overall analytics',
              icon: Icons.insights_rounded,
              kind: AppButtonKind.secondary,
              onPressed: () => context.push(
                '/analytics/product/${widget.productId}?name=${Uri.encodeComponent(_name.text)}',
              ),
            ),
          ],
        ),
      );
    }

    final hasDiscount = _discountedPrice != null;
    final unit = _unitSummary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SummaryHeaderCard(
          eyebrow: _category.text.trim().isEmpty || _isChildEdit
              ? eyebrow
              : _category.text.trim(),
          title: name,
          leading: _thumb(),
          status: status,
          facts: [
            SummaryFact(
              hasDiscount ? 'Sale price' : 'Price',
              money(hasDiscount ? _discountedPrice : _price.text),
              tone: hasDiscount ? PillTone.success : null,
            ),
            SummaryFact(
              _isLow ? 'Low stock' : 'In stock',
              '$_stock',
              tone: _isLow ? PillTone.danger : null,
              icon: _isLow ? Icons.warning_amber_rounded : null,
            ),
            if (unit != null) SummaryFact('Pack', unit),
          ],
        ),
        if (_isChildEdit) ...[
          const SizedBox(height: AppSpacing.md),
          _childVariantBanner(),
        ],
        if (hasDiscount) ...[
          const SizedBox(height: AppSpacing.md),
          _discountBanner(),
        ],
      ],
    );
  }

  /// 56dp product photo (or a placeholder icon) for the header.
  Widget _thumb() {
    final c = context.colors;
    final url = (_imageUrl ?? '').trim();
    return ClipRRect(
      borderRadius: AppRadius.mdAll,
      child: Container(
        width: 56,
        height: 56,
        color: c.brandSurface,
        child: url.isEmpty
            ? Icon(
                _isParentEdit ? Icons.style_rounded : Icons.inventory_2_rounded,
                color: c.onBrandSurface,
              )
            : Image.network(
                AppConfig.absoluteUrl(url),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    Icon(Icons.broken_image_outlined, color: c.textTertiary),
              ),
      ),
    );
  }

  // ── Details tab ─────────────────────────────────────────────────────────

  List<Widget> _detailsTabChildren() {
    final unit = _unitSummary;
    return [
      const SectionHeader('Photo'),
      AppCard(child: _imageSection()),
      const SectionHeader('Product details'),
      _detailsCard(),
      if (!_isParentEdit) ...[
        const SizedBox(height: AppSpacing.md),
        CollapsibleSection(
          icon: Icons.straighten_rounded,
          title: 'Unit & packaging',
          hint: unit == null
              ? 'Sold as single items'
              : 'Each stock item is $unit',
          initiallyExpanded: unit != null,
          child: Column(children: _unitPackFields()),
        ),
      ],
      const SizedBox(height: AppSpacing.md),
      CollapsibleSection(
        icon: Icons.search_rounded,
        title: 'Search keywords & synonyms',
        hint: 'How customers can ask for this product',
        child: _keywordsSection(),
      ),
      const SizedBox(height: AppSpacing.xl),
      _dangerZone(),
    ];
  }

  /// Deactivate / Reactivate — kept at the bottom of Details, clearly labelled.
  Widget _dangerZone() {
    final c = context.colors;
    return AppCard(
      borderColor: _isActive ? c.danger.withValues(alpha: 0.35) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isActive ? 'Stop selling this product' : 'Product is deactivated',
            style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _isActive
                ? 'Hides it from your catalogue and the messaging agent. Past orders are kept.'
                : 'Reactivate to show it in your catalogue again.',
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          _isActive
              ? AppButton(
                  label: 'Deactivate',
                  icon: Icons.block_rounded,
                  kind: AppButtonKind.destructive,
                  onPressed: _deactivate,
                )
              : AppButton(
                  label: 'Reactivate',
                  icon: Icons.restore_rounded,
                  kind: AppButtonKind.secondary,
                  onPressed: _reactivate,
                ),
        ],
      ),
    );
  }
}
