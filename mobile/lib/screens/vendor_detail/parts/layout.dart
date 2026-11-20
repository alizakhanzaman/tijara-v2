part of '../vendor_detail_screen.dart';

/// Vendor layouts: create form, and edit = header + Details · Products tabs.
extension _VendorLayout on _VendorDetailScreenState {
  Widget _formCard() => AppCard(
    child: Column(
      children: [
        _field(_name, 'Vendor name', icon: Icons.local_shipping_outlined),
        _field(
          _email,
          'Contact email',
          icon: Icons.mail_outline_rounded,
          keyboard: TextInputType.emailAddress,
        ),
        _field(
          _phone,
          'Contact phone',
          icon: Icons.phone_outlined,
          keyboard: TextInputType.phone,
        ),
        _field(
          _categories,
          'Product categories (comma-separated)',
          icon: Icons.category_outlined,
          last: true,
        ),
      ],
    ),
  );

  StickyActionBar _saveBar() => StickyActionBar(
    primary: AppButton(
      label: _isCreate ? 'Create vendor' : 'Save changes',
      icon: _isCreate ? Icons.add_rounded : Icons.check_rounded,
      loading: _saving,
      onPressed: _saving ? null : _save,
    ),
  );

  Widget _createView() => Scaffold(
    appBar: AppBar(title: const Text('New vendor')),
    bottomNavigationBar: _saveBar(),
    body: ListView(
      padding: AppSpacing.screen,
      children: [const SectionHeader('Vendor details'), _formCard()],
    ),
  );

  Widget _editView() {
    final fg = AppTheme.appBarFg(context.colors);
    final name = _name.text.trim().isEmpty ? 'Vendor' : _name.text.trim();
    return TabbedDetailScaffold(
      appBar: AppBar(
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'VENDOR',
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
        ),
      ),
      header: _header(name),
      tabs: [
        DetailTab(
          label: 'Details',
          icon: Icons.edit_note_rounded,
          children: [
            const SectionHeader('Vendor details'),
            _formCard(),
            const SizedBox(height: AppSpacing.xl),
            _statusCard(),
          ],
          actionBar: _saveBar(),
        ),
        DetailTab(
          label: 'Products',
          icon: Icons.inventory_2_outlined,
          children: [
            const SectionHeader('Linked products'),
            _linkedProductsList(),
          ],
          actionBar: StickyActionBar(
            primary: AppButton(
              label: 'Link product',
              icon: Icons.add_link_rounded,
              onPressed: _openAddProduct,
            ),
          ),
        ),
      ],
    );
  }

  Widget _header(String name) => SummaryHeaderCard(
    eyebrow: 'Vendor',
    title: name,
    leading: ScoreBadge(score: _score, size: 56),
    status: _isActive
        ? const StatusPill('Active', tone: PillTone.success, dense: true)
        : const StatusPill('Deactivated', tone: PillTone.warning, dense: true),
    facts: [
      SummaryFact(
        'Composite score',
        _score == null ? '—' : '${_score!.toStringAsFixed(1)} / 100',
      ),
      SummaryFact('Products', '${_products.length}'),
    ],
    footer: AppButton(
      label: 'Recalculate',
      icon: Icons.calculate_outlined,
      kind: AppButtonKind.secondary,
      onPressed: _recalculate,
    ),
  );

  /// Deactivate / Reactivate (was beside Recalculate on the score card).
  Widget _statusCard() {
    final c = context.colors;
    return AppCard(
      borderColor: _isActive ? c.danger.withValues(alpha: 0.35) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isActive ? 'Stop using this vendor' : 'Vendor is deactivated',
            style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _isActive
                ? 'Removes them from scoring and recommendations. History is kept.'
                : 'Reactivate to include them in scoring again.',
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

  Widget _field(
    TextEditingController c,
    String label, {
    IconData? icon,
    TextInputType? keyboard,
    bool last = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : AppSpacing.md),
      child: TextField(
        controller: c,
        keyboardType: keyboard,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: icon != null ? Icon(icon) : null,
        ),
      ),
    );
  }

  Widget _linkedProductsList() {
    final c = context.colors;
    if (_products.isEmpty) {
      return AppCard(
        child: Row(
          children: [
            Icon(Icons.link_off_rounded, size: 18, color: c.textTertiary),
            const SizedBox(width: AppSpacing.sm),
            Text(
              'No products linked yet.',
              style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      );
    }
    return Column(
      children: [
        for (final p in _products) ...[
          _LinkedProductRow(p: p),
          const SizedBox(height: AppSpacing.sm),
        ],
      ],
    );
  }
}
