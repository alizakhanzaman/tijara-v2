part of '../product_detail_screen.dart';

/// "Add product" as a 5-step guided flow instead of one long form:
///
///   1 Basics → 2 Price & unit → 3 Stock (or Variants) → 4 Photo → 5 Review
///
/// Each Next checks only that step's fields (same rules as the old single
/// form). The final Create button still calls `_save()`, which re-runs the
/// full original validation and sends exactly the same payload. Android back
/// steps backwards instead of leaving the screen.
extension _ProductCreateView on _ProductDetailScreenState {
  static const _titles = [
    'Basics',
    'Price & unit',
    'Stock',
    'Photo',
    'Review & create',
  ];

  String _stepTitle(int i) => i == 2 && _hasVariants ? 'Variants' : _titles[i];

  int get _lastStep => _titles.length - 1;

  Widget _createView() {
    final isLast = _step == _lastStep;
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step > 0) _set(() => _step--);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('New product')),
        bottomNavigationBar: StickyActionBar(
          secondary: _step == 0
              ? null
              : AppButton(
                  label: 'Back',
                  icon: Icons.arrow_back_rounded,
                  kind: AppButtonKind.secondary,
                  onPressed: _saving ? null : () => _set(() => _step--),
                ),
          primary: isLast
              ? AppButton(
                  label: _hasVariants
                      ? 'Create product + variants'
                      : 'Create product',
                  icon: Icons.add_rounded,
                  loading: _saving,
                  onPressed: _saving ? null : _save,
                )
              : AppButton(
                  label: 'Next',
                  icon: Icons.arrow_forward_rounded,
                  onPressed: _next,
                ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: StepProgress(
                current: _step,
                total: _titles.length,
                title: _stepTitle(_step),
              ),
            ),
            Expanded(
              child: ListView(
                key: ValueKey('create-step-$_step'),
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.xxl,
                ),
                children: switch (_step) {
                  0 => _basicsStep(),
                  1 => _priceUnitStep(),
                  2 => _stockStep(),
                  3 => _photoStep(),
                  _ => _reviewStep(),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _next() {
    FocusScope.of(context).unfocus();
    final problem = _stepProblem(_step);
    if (problem != null) {
      showErrorSnack(context, problem);
      return;
    }
    _set(() => _step++);
  }

  /// The same required-field rules `_save()` enforces, checked per step so
  /// the shopkeeper hears about a missing field where they can fix it.
  String? _stepProblem(int step) {
    switch (step) {
      case 0:
        if (_name.text.trim().isEmpty ||
            _category.text.trim().isEmpty ||
            _description.text.trim().isEmpty) {
          return 'Name, category and description are required';
        }
      case 1:
        if (_hasVariants) {
          if (_sku.text.trim().isEmpty) return 'Base SKU is required';
        } else if (_sku.text.trim().isEmpty ||
            num.tryParse(_price.text.trim()) == null ||
            int.tryParse(_threshold.text.trim()) == null) {
          return 'SKU, price and low-stock threshold are required';
        }
      case 2:
        if (_hasVariants) {
          final hasAttr = _attrDrafts.any(
            (a) => a.name.text.trim().isNotEmpty && a.values.isNotEmpty,
          );
          if (!hasAttr) return 'Add at least one attribute with values.';
          if (_variantDrafts.isEmpty) {
            return 'Tap "Generate variants", then set each price & stock.';
          }
          for (final v in _variantDrafts) {
            if (v.sku.text.trim().isEmpty ||
                num.tryParse(v.price.text.trim()) == null ||
                int.tryParse(v.stock.text.trim()) == null) {
              return 'Every variant needs a SKU, price and stock (check ${v.values.values.join(' / ')}).';
            }
          }
        }
    }
    return null;
  }

  // ── Steps ───────────────────────────────────────────────────────────────

  List<Widget> _basicsStep() => [
    _productTypeCard(),
    const SizedBox(height: AppSpacing.md),
    AppCard(child: Column(children: _basicsFields())),
  ];

  List<Widget> _priceUnitStep() => [
    AppCard(child: Column(children: _pricingFields())),
    const SectionHeader('Unit & packaging'),
    AppCard(child: Column(children: _unitPackFields())),
    if (_hasVariants) ...[
      const SizedBox(height: AppSpacing.md),
      const InfoBanner(
        tone: PillTone.info,
        message:
            'Each variant gets its own price and stock in the next step. Unit, pack size and threshold apply to all variants.',
      ),
    ],
  ];

  List<Widget> _stockStep() => _hasVariants
      ? [_variantBuilderSection()]
      : [
          AppCard(
            child: _field(
              _initialStock,
              'Initial stock quantity',
              keyboard: TextInputType.number,
              last: true,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          const InfoBanner(
            tone: PillTone.info,
            message:
                'Later stock changes go through "Adjust stock" on the product, so every change is recorded.',
          ),
        ];

  List<Widget> _photoStep() => [
    AppCard(child: _imageSection()),
    const SizedBox(height: AppSpacing.md),
    const InfoBanner(
      tone: PillTone.info,
      message: 'Optional — you can add or change the photo later.',
    ),
  ];

  List<Widget> _reviewStep() {
    final c = context.colors;
    final unit = _unitSummary ?? 'Single items';
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              style: AppTypography.bodyMedium.copyWith(color: c.textPrimary),
            ),
          ),
        ],
      ),
    );
    final hasPhoto = _pickedImagePath != null;
    return [
      SectionHeader(
        'Basics',
        actionLabel: 'Edit',
        onAction: () => _set(() => _step = 0),
      ),
      AppCard(
        child: Column(
          children: [
            row('Name', _name.text.trim()),
            row('Category', _category.text.trim()),
            row('Description', _description.text.trim()),
            row('Type', _hasVariants ? 'Has variants' : 'Single product'),
          ],
        ),
      ),
      SectionHeader(
        'Price & unit',
        actionLabel: 'Edit',
        onAction: () => _set(() => _step = 1),
      ),
      AppCard(
        child: Column(
          children: [
            row(_hasVariants ? 'Base SKU' : 'SKU', _sku.text.trim()),
            if (!_hasVariants) row('Price', money(_price.text.trim())),
            row('Low-stock alert at', _threshold.text.trim()),
            row('Pack', unit),
          ],
        ),
      ),
      SectionHeader(
        _hasVariants ? 'Variants' : 'Stock',
        actionLabel: 'Edit',
        onAction: () => _set(() => _step = 2),
      ),
      AppCard(
        child: _hasVariants
            ? Column(
                children: [
                  for (final v in _variantDrafts)
                    row(
                      v.values.values.join(' / '),
                      '${money(v.price.text.trim())} · ${v.stock.text.trim()} in stock',
                    ),
                ],
              )
            : row('Opening stock', _initialStock.text.trim()),
      ),
      SectionHeader(
        'Photo',
        actionLabel: 'Edit',
        onAction: () => _set(() => _step = 3),
      ),
      AppCard(
        child: Row(
          children: [
            if (hasPhoto)
              ClipRRect(
                borderRadius: AppRadius.mdAll,
                child: Image.file(
                  File(_pickedImagePath!),
                  width: 56,
                  height: 56,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      Icon(Icons.broken_image_outlined, color: c.textTertiary),
                ),
              )
            else
              Icon(Icons.image_outlined, color: c.textTertiary),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                hasPhoto ? 'Photo will upload after saving' : 'No photo',
                style: AppTypography.bodyMedium.copyWith(color: c.textPrimary),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      const InfoBanner(
        tone: PillTone.brand,
        message:
            'Search keywords (English, Urdu, Roman Urdu) are generated automatically after you create the product.',
      ),
    ];
  }
}
