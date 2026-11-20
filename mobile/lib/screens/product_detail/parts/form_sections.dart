part of '../product_detail_screen.dart';

extension _ProductFormSections on _ProductDetailScreenState {
  Widget _field(
    TextEditingController c,
    String label, {
    int maxLines = 1,
    TextInputType? keyboard,
    bool last = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : AppSpacing.md),
      child: TextField(
        controller: c,
        maxLines: maxLines,
        keyboardType: keyboard,
        decoration: InputDecoration(
          labelText: label,
          alignLabelWithHint: maxLines > 1,
        ),
      ),
    );
  }

  // ── Module 4 — product variants: field visibility + UI ──────────────────
  // A variant parent has no price/stock/unit of its own (they live on each
  // variant); a create-with-variants form defers price/stock to the matrix.
  bool get _showPrice => !(_isCreate && _hasVariants) && !_isParentEdit;
  bool get _showThreshold => !_isParentEdit;

  /// Edit mode: every base field in one card (same fields, labels and
  /// visibility rules as before the redesign).
  Widget _detailsCard() => AppCard(
    child: Column(children: [..._basicsFields(), ..._pricingFields()]),
  );

  /// Name / category / description (create step 1, top of the edit form).
  List<Widget> _basicsFields() => [
    _field(_name, 'Product name'),
    _field(_category, 'Category'),
    _field(_description, 'Description', maxLines: 3),
  ];

  /// SKU / price / low-stock threshold (create step 2, bottom of the edit form).
  List<Widget> _pricingFields() {
    const dec = TextInputType.numberWithOptions(decimal: true);
    final variantCreate = _isCreate && _hasVariants;
    return [
      _field(
        _sku,
        variantCreate ? 'Base SKU (variants get their own)' : 'SKU',
        last: !_showPrice && !_showThreshold,
      ),
      if (_showPrice)
        _field(_price, 'Price', keyboard: dec, last: !_showThreshold),
      if (_showThreshold)
        _field(
          _threshold,
          variantCreate
              ? 'Low-stock threshold (per variant)'
              : 'Low-stock threshold',
          keyboard: TextInputType.number,
          last: true,
        ),
    ];
  }

  /// Unit + pack size (Module 5 unit-aware ordering). Not shown on a parent.
  List<Widget> _unitPackFields() => [
    _field(_unit, 'Unit (kg, L, g, ml, piece, unit…)'),
    _field(
      _packSize,
      'Pack size — amount of that unit per item (e.g. 5 for a 5kg bag)',
      keyboard: const TextInputType.numberWithOptions(decimal: true),
      last: true,
    ),
  ];

  /// "5 kg bag", "1 L", … for summaries; null for the plain default (unit × 1).
  String? get _unitSummary {
    final u = _unit.text.trim().isEmpty ? 'unit' : _unit.text.trim();
    final p = _packSize.text.trim().isEmpty ? '1' : _packSize.text.trim();
    if (u == 'unit' && (p == '1' || p == '1.0')) return null;
    return '$p $u';
  }

  /// Create-mode toggle: simple product vs a base product with variants.
  Widget _productTypeCard() {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: AppCard(
        child: SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: _hasVariants,
          onChanged: (v) => _set(() => _hasVariants = v),
          title: Text(
            'This product has variants',
            style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
          ),
          subtitle: Text(
            'e.g. Color / Size — each variant gets its own SKU, price & stock.',
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
        ),
      ),
    );
  }

  /// Module 8 — banner shown when a promotion discount is live on this product.
  Widget _discountBanner() {
    final c = context.colors;
    final pct = _discountPercent;
    final pctLabel = pct == null
        ? ''
        : (pct % 1 == 0 ? '${pct.toInt()}%' : '$pct%');
    String remaining = '';
    if (_discountExpiresAt != null) {
      final end = DateTime.tryParse(_discountExpiresAt!);
      if (end != null) {
        final left = end.difference(DateTime.now());
        remaining = left.isNegative
            ? 'expired'
            : left.inDays >= 1
            ? '${left.inDays}d left'
            : '${left.inHours}h left';
      }
    }
    return AppCard(
      color: c.successSurface,
      borderColor: c.success.withValues(alpha: 0.3),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: 5,
            ),
            decoration: BoxDecoration(
              color: c.success,
              borderRadius: AppRadius.smAll,
            ),
            child: Text(
              '🏷 $pctLabel OFF',
              style: AppTypography.labelMedium.copyWith(
                color: AppColorsX.onColor(c.success),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      money(_price.text),
                      style: AppTypography.bodySmall.copyWith(
                        color: c.onSuccessSurface.withValues(alpha: 0.7),
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      money(_discountedPrice),
                      style: AppTypography.titleMedium.copyWith(
                        color: c.onSuccessSurface,
                      ),
                    ),
                  ],
                ),
                if (remaining.isNotEmpty)
                  Text(
                    'Discount active · $remaining',
                    style: AppTypography.labelSmall.copyWith(
                      color: c.onSuccessSurface,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _imageSection() {
    final c = context.colors;
    final hasPicked = _pickedImagePath != null;
    final hasUrl = (_imageUrl ?? '').trim().isNotEmpty;
    final hasImage = hasPicked || hasUrl;
    Widget broken() => Center(
      child: Icon(Icons.broken_image_outlined, color: c.textTertiary, size: 40),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pick or take a photo — it\'s used as the base for AI promotional '
          'images (Marketing).',
          style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: AppSpacing.md),
        ClipRRect(
          borderRadius: AppRadius.mdAll,
          child: Container(
            height: hasImage ? 180 : 120,
            width: double.infinity,
            color: c.surfaceMuted,
            child: hasPicked
                ? Image.file(
                    File(_pickedImagePath!),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => broken(),
                  )
                : hasUrl
                ? Image.network(
                    AppConfig.absoluteUrl(_imageUrl!),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => broken(),
                  )
                : Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.image_outlined,
                          color: c.textTertiary,
                          size: 30,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'No photo yet',
                          style: AppTypography.bodySmall.copyWith(
                            color: c.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (hasImage)
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: _uploadingImage ? 'Uploading…' : 'Replace photo',
                  icon: Icons.photo_camera_outlined,
                  kind: AppButtonKind.secondary,
                  loading: _uploadingImage,
                  onPressed: (_uploadingImage || _removingImage)
                      ? null
                      : _pickImage,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              _removingImage
                  ? const Padding(
                      padding: EdgeInsets.symmetric(horizontal: AppSpacing.md),
                      child: SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : TextButton.icon(
                      onPressed: _uploadingImage ? null : _removeImage,
                      style: TextButton.styleFrom(foregroundColor: c.danger),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('Remove'),
                    ),
            ],
          )
        else
          AppButton(
            label: 'Upload photo',
            icon: Icons.photo_camera_outlined,
            kind: AppButtonKind.secondary,
            loading: _uploadingImage,
            onPressed: _uploadingImage ? null : _pickImage,
          ),
      ],
    );
  }

  /// FE-2 — show the AI-generated keyword/synonym mapping with a Regenerate
  /// action. These power the agent's tier-1 product matching, so "anday" → Eggs.
  Widget _keywordsSection() {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Auto-generated (English, Urdu, Roman Urdu) so customers can find '
                'this product however they phrase it. Used by the messaging agent.',
                style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
              ),
            ),
            if (_keywordLanguage != null && _keywordLanguage!.isNotEmpty)
              StatusPill(_keywordLanguage!, tone: PillTone.info, dense: true),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (_keywords.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: c.surfaceMuted,
              borderRadius: AppRadius.mdAll,
              border: Border.all(color: c.border),
            ),
            child: Text(
              'No keywords yet — tap Regenerate to create them.',
              style: AppTypography.bodySmall.copyWith(color: c.textTertiary),
            ),
          )
        else
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: _keywords
                .map(
                  (k) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: c.brandSurface,
                      borderRadius: AppRadius.pillAll,
                    ),
                    child: Text(
                      k,
                      style: AppTypography.labelMedium.copyWith(
                        color: c.onBrandSurface,
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: _regenKeywords ? 'Regenerating…' : 'Regenerate keywords',
          icon: Icons.refresh_rounded,
          kind: AppButtonKind.secondary,
          loading: _regenKeywords,
          onPressed: _regenKeywords ? null : _regenerateKeywords,
        ),
      ],
    );
  }
}
