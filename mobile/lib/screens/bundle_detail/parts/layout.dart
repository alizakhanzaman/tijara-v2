part of '../bundle_detail_screen.dart';

/// Bundle layout: summary header → products → name & price → status.
extension _BundleLayout on _BundleDetailScreenState {
  Widget _appBarTitle() {
    if (_isCreate) return const Text('New bundle');
    final fg = AppTheme.appBarFg(context.colors);
    final name = _name.text.trim().isEmpty ? 'Bundle' : _name.text.trim();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'BUNDLE',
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

  /// Save / Create pinned at the bottom; Marketing beside it on a saved bundle.
  Widget _actionBar() => StickyActionBar(
    secondary: _isCreate
        ? null
        : AppButton(
            label: 'Marketing',
            icon: Icons.auto_awesome_rounded,
            kind: AppButtonKind.secondary,
            onPressed: _generatingPromo ? null : _generatePromo,
          ),
    primary: AppButton(
      label: _isCreate ? 'Create bundle' : 'Save changes',
      icon: _isCreate ? Icons.add_rounded : Icons.check_rounded,
      loading: _saving,
      onPressed: _saving ? null : _save,
    ),
  );

  Widget _content(BuildContext context) {
    final c = context.colors;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.xxl,
      ),
      children: [
        if (!_isCreate) _summary(),
        if (_isCreate && _products.isEmpty) ...[
          const InfoBanner(
            tone: PillTone.warning,
            message:
                'You have no products yet. Add products first — a bundle groups '
                'existing products.',
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        _itemsSection(context),
        const SectionHeader('Name & price'),
        AppCard(
          child: Column(
            children: [
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Bundle name'),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Bundle price',
                  prefixText: 'Rs ',
                  helperText: _items.isEmpty
                      ? 'The combined price customers pay for the bundle'
                      : 'Items add up to ${money(_itemsTotal)} individually',
                  helperMaxLines: 2,
                  helperStyle: AppTypography.bodySmall.copyWith(
                    color: c.textTertiary,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (!_isCreate) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            'Marketing creates an AI caption + a collage of the bundle\'s product photos.',
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.xl),
          _statusCard(),
        ],
      ],
    );
  }

  Widget _summary() {
    final c = context.colors;
    final price = num.tryParse(_price.text.trim());
    final total = _itemsTotal;
    final saving = (price != null && total > 0 && price < total)
        ? ((1 - price / total) * 100).round()
        : null;
    return SummaryHeaderCard(
      eyebrow: 'Bundle',
      title: _name.text.trim().isEmpty ? 'Bundle' : _name.text.trim(),
      leading: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: c.brandSurface,
          borderRadius: AppRadius.mdAll,
        ),
        child: Icon(Icons.widgets_rounded, color: c.onBrandSurface),
      ),
      status: _isActive
          ? const StatusPill('Active', tone: PillTone.success, dense: true)
          : const StatusPill(
              'Deactivated',
              tone: PillTone.warning,
              dense: true,
            ),
      facts: [
        SummaryFact('Bundle price', price == null ? '—' : money(price)),
        SummaryFact('Products', '${_items.length}'),
        if (saving != null && saving > 0)
          SummaryFact('Customer saves', '$saving%', tone: PillTone.success),
      ],
      footer: Align(
        alignment: Alignment.centerLeft,
        child: sourceBadge(_source),
      ),
    );
  }

  Widget _itemsSection(BuildContext context) {
    final c = context.colors;
    // Remove is hidden at the last item (backend rejects emptying a bundle).
    final canRemove = _items.length > 1;
    final canAdd = _products.length > _items.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Products in bundle',
          actionLabel: canAdd ? 'Add' : null,
          onAction: canAdd ? _openAddItem : null,
        ),
        if (_items.isEmpty)
          AppCard(
            child: Text(
              'No products added yet.',
              style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
            ),
          )
        else
          for (final it in _items) ...[
            _itemCard(context, it, canRemove),
            const SizedBox(height: AppSpacing.sm),
          ],
        if (canAdd) ...[
          const SizedBox(height: AppSpacing.xs),
          AppButton(
            label: 'Add product',
            icon: Icons.add_rounded,
            kind: AppButtonKind.secondary,
            onPressed: _openAddItem,
          ),
        ],
      ],
    );
  }

  /// Deactivate / Reactivate (was the status row at the top).
  Widget _statusCard() {
    final c = context.colors;
    return AppCard(
      borderColor: _isActive ? c.danger.withValues(alpha: 0.35) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isActive ? 'Stop offering this bundle' : 'Bundle is deactivated',
            style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _isActive
                ? 'Customers and the messaging agent will no longer see it.'
                : 'Reactivate to offer it to customers again.',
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
