import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';
import 'bundles_list_screen.dart' show sourceBadge;

/// Module 8 — create / view / edit a bundle.
class BundleDetailScreen extends StatefulWidget {
  const BundleDetailScreen({super.key, required this.bundleId});

  final String? bundleId;

  @override
  State<BundleDetailScreen> createState() => _BundleDetailScreenState();
}

class _BundleDetailScreenState extends State<BundleDetailScreen> {
  final _name = TextEditingController();
  final _price = TextEditingController();

  bool get _isCreate => widget.bundleId == null;

  bool _loading = true;
  bool _saving = false;
  bool _generatingPromo = false;
  Object? _loadError;

  bool _isActive = true;
  String? _source;

  List<Map<String, dynamic>> _products = [];
  final List<Map<String, dynamic>> _draftItems = [];
  List<Map<String, dynamic>> _serverItems = [];

  @override
  void initState() {
    super.initState();
    _price.addListener(() => setState(() {})); // live helper text
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final products = await productService.listProducts();
      if (!_isCreate) {
        final b = await bundleService.getBundle(widget.bundleId!);
        _name.text = b['bundle_name']?.toString() ?? '';
        _price.text = _priceText(b['bundle_price']);
        _isActive = b['is_active'] == true;
        _source = b['source']?.toString();
        _serverItems = ((b['bundle_items'] as List?) ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }
      if (!mounted) return;
      setState(() {
        _products = products;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e;
        _loading = false;
      });
    }
  }

  String _priceText(dynamic raw) {
    final n = num.tryParse('${raw ?? ''}');
    return n == null ? '' : (n % 1 == 0 ? n.toInt().toString() : n.toString());
  }

  // ---- item accessors (unify draft vs server shapes) ----
  List<Map<String, dynamic>> get _items =>
      _isCreate ? _draftItems : _serverItems;

  String _itemName(Map<String, dynamic> it) {
    if (_isCreate) return it['product_name']?.toString() ?? '—';
    final p = (it['product'] as Map?)?.cast<String, dynamic>();
    return p?['product_name']?.toString() ??
        it['product_id']?.toString() ??
        '—';
  }

  num _itemPrice(Map<String, dynamic> it) {
    if (_isCreate) return num.tryParse('${it['price']}') ?? 0;
    final p = (it['product'] as Map?)?.cast<String, dynamic>();
    return num.tryParse('${p?['price']}') ?? 0;
  }

  num get _itemsTotal => _items.fold<num>(
    0,
    (s, it) => s + _itemPrice(it) * ((it['quantity'] as num?) ?? 1),
  );

  Set<String> get _usedProductIds =>
      _items.map((it) => it['product_id'].toString()).toSet();

  Future<void> _openAddItem() async {
    final available = _products
        .where((p) => !_usedProductIds.contains(p['product_id'].toString()))
        .toList();
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddBundleItemSheet(products: available),
    );
    if (picked == null) return;

    if (_isCreate) {
      setState(() => _draftItems.add(picked));
    } else {
      try {
        final updated = await bundleService.addItem(
          widget.bundleId!,
          productId: picked['product_id'].toString(),
          quantity: (picked['quantity'] as num).toInt(),
        );
        if (!mounted) return;
        setState(
          () => _serverItems = ((updated['bundle_items'] as List?) ?? const [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList(),
        );
      } catch (e) {
        if (mounted) showErrorSnack(context, e);
      }
    }
  }

  Future<void> _removeItem(Map<String, dynamic> it) async {
    if (_isCreate) {
      setState(() => _draftItems.remove(it));
      return;
    }
    try {
      final updated = await bundleService.removeItem(
        widget.bundleId!,
        it['bundle_item_id'].toString(),
      );
      if (!mounted) return;
      setState(
        () => _serverItems = ((updated['bundle_items'] as List?) ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
      );
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final price = num.tryParse(_price.text.trim());
    if (name.isEmpty) {
      showErrorSnack(context, 'Enter a bundle name');
      return;
    }
    if (price == null || price <= 0) {
      showErrorSnack(context, 'Enter a valid bundle price');
      return;
    }
    if (_isCreate && _draftItems.isEmpty) {
      showErrorSnack(context, 'Add at least one product to the bundle');
      return;
    }
    setState(() => _saving = true);
    try {
      if (_isCreate) {
        await bundleService.createBundle(
          name: name,
          price: price,
          items: _draftItems
              .map(
                (it) => {
                  'product_id': it['product_id'],
                  'quantity': (it['quantity'] as num).toInt(),
                },
              )
              .toList(),
        );
        if (mounted) {
          showSuccessCheck(context, message: 'Bundle created');
          context.pop();
        }
      } else {
        await bundleService.updateBundle(widget.bundleId!, {
          'bundle_name': name,
          'bundle_price': price,
        });
        if (mounted) showSuccessCheck(context, message: 'Bundle saved');
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deactivate() async {
    try {
      await bundleService.deactivateBundle(widget.bundleId!);
      if (!mounted) return;
      setState(() => _isActive = false);
      showSuccessSnack(context, 'Bundle deactivated');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _reactivate() async {
    try {
      final b = await bundleService.reactivateBundle(widget.bundleId!);
      if (!mounted) return;
      setState(() => _isActive = b['is_active'] == true);
      showSuccessSnack(context, 'Bundle reactivated');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  /// Generate promotional content for THIS saved bundle (Module 8, on-demand).
  Future<void> _generatePromo() async {
    final opts = await showModalBottomSheet<_PromoOptions>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _BundlePromoSheet(),
    );
    if (opts == null) return;

    setState(() => _generatingPromo = true);
    try {
      final result = await marketingService.createBundleRequest(
        bundleId: widget.bundleId!,
        campaignType: opts.campaignType,
        contentType: opts.contentType,
        additionalInstructions: opts.instructions,
      );
      final content = result['content'] as Map?;
      final contentId = content?['content_id']?.toString();
      if (!mounted) return;
      setState(() => _generatingPromo = false);
      if (contentId != null) {
        context.push('/marketing/content/$contentId');
      } else {
        showSuccessSnack(context, 'Promo generated');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _generatingPromo = false);
        showErrorSnack(context, e); // request marked FAILED server-side
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isCreate ? 'New bundle' : 'Bundle')),
      body: Stack(
        children: [
          _loading
              ? const _BundleSkeleton()
              : _loadError != null
              ? ErrorStateView(error: _loadError!, onRetry: _load)
              : _content(context),
          if (_generatingPromo) _promoOverlay(context),
        ],
      ),
    );
  }

  Widget _content(BuildContext context) {
    final c = context.colors;
    return ListView(
      padding: AppSpacing.screen,
      children: [
        if (!_isCreate) _statusRow(context),
        if (_isCreate && _products.isEmpty) ...[
          const InfoBanner(
            tone: PillTone.warning,
            message:
                'You have no products yet. Add products first — a bundle groups '
                'existing products.',
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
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
                  helperStyle: AppTypography.bodySmall.copyWith(
                    color: c.textTertiary,
                  ),
                ),
              ),
            ],
          ),
        ),
        _itemsSection(context),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: _isCreate ? 'Create bundle' : 'Save changes',
          icon: _isCreate ? Icons.add_rounded : Icons.check_rounded,
          loading: _saving,
          onPressed: _saving ? null : _save,
        ),
        if (!_isCreate) ...[
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: 'Marketing',
            icon: Icons.auto_awesome_rounded,
            kind: AppButtonKind.secondary,
            onPressed: _generatingPromo ? null : _generatePromo,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Creates an AI caption + a collage of the bundle\'s product photos.',
            style: AppTypography.bodySmall.copyWith(color: c.textTertiary),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
      ],
    );
  }

  Widget _statusRow(BuildContext context) {
    return AppCard(
      child: Row(
        children: [
          sourceBadge(_source),
          const SizedBox(width: AppSpacing.sm),
          _isActive
              ? const StatusPill('Active', tone: PillTone.success, dense: true)
              : const StatusPill(
                  'Deactivated',
                  tone: PillTone.warning,
                  dense: true,
                ),
          const Spacer(),
          _isActive
              ? AppButton(
                  label: 'Deactivate',
                  icon: Icons.block_rounded,
                  kind: AppButtonKind.destructive,
                  expand: false,
                  onPressed: _deactivate,
                )
              : AppButton(
                  label: 'Reactivate',
                  icon: Icons.restore_rounded,
                  kind: AppButtonKind.secondary,
                  expand: false,
                  onPressed: _reactivate,
                ),
        ],
      ),
    );
  }

  Widget _itemsSection(BuildContext context) {
    final c = context.colors;
    // Remove is hidden at the last item (backend rejects emptying a bundle).
    final canRemove = _items.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xs,
            AppSpacing.lg,
            AppSpacing.xs,
            AppSpacing.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'PRODUCTS IN BUNDLE',
                  style: AppTypography.labelMedium.copyWith(
                    color: c.textTertiary,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              if (_products.length > _items.length)
                GestureDetector(
                  onTap: _openAddItem,
                  child: Row(
                    children: [
                      Icon(Icons.add_rounded, size: 16, color: c.brand),
                      const SizedBox(width: 2),
                      Text(
                        'Add',
                        style: AppTypography.labelMedium.copyWith(
                          color: c.brand,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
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
      ],
    );
  }

  Widget _itemCard(
    BuildContext context,
    Map<String, dynamic> it,
    bool canRemove,
  ) {
    final c = context.colors;
    final qty = (it['quantity'] as num?)?.toInt() ?? 1;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _itemName(it),
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Qty $qty  ·  ${money(_itemPrice(it))} each',
                  style: AppTypography.labelSmall.copyWith(
                    color: c.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          canRemove
              ? IconButton(
                  tooltip: 'Remove',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.remove_circle_outline_rounded,
                    color: c.danger,
                  ),
                  onPressed: () => _removeItem(it),
                )
              : Tooltip(
                  message: 'A bundle must keep at least one product',
                  child: Icon(
                    Icons.remove_circle_outline_rounded,
                    color: c.textTertiary,
                  ),
                ),
        ],
      ),
    );
  }

  Widget _promoOverlay(BuildContext context) {
    final c = context.colors;
    return Positioned.fill(
      child: ColoredBox(
        color: c.shadow.withValues(alpha: 0.45),
        child: Center(
          child: Container(
            margin: const EdgeInsets.all(AppSpacing.xl),
            padding: const EdgeInsets.all(AppSpacing.xl),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: AppRadius.xlAll,
              boxShadow: AppElevation.level3,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Generating bundle promo…',
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Writing a combo caption and building the collage.',
                  textAlign: TextAlign.center,
                  style: AppTypography.bodySmall.copyWith(
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BundleSkeleton extends StatelessWidget {
  const _BundleSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: const [
        AppCard(
          child: Column(
            children: [
              Skeleton(height: 48, radius: 12),
              SizedBox(height: AppSpacing.md),
              Skeleton(height: 48, radius: 12),
            ],
          ),
        ),
        SizedBox(height: AppSpacing.xl),
        Skeleton(height: 64, radius: 16),
        SizedBox(height: AppSpacing.sm),
        Skeleton(height: 64, radius: 16),
      ],
    );
  }
}

/// Bottom sheet: pick one of the retailer's products + a quantity to add to the
/// bundle. Only products not already in the bundle are passed in.
class _AddBundleItemSheet extends StatefulWidget {
  const _AddBundleItemSheet({required this.products});
  final List<Map<String, dynamic>> products;

  @override
  State<_AddBundleItemSheet> createState() => _AddBundleItemSheetState();
}

class _AddBundleItemSheetState extends State<_AddBundleItemSheet> {
  String? _productId;
  int _quantity = 1;

  @override
  void initState() {
    super.initState();
    if (widget.products.isNotEmpty) {
      _productId = widget.products.first['product_id'].toString();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.sm,
        bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Add a product',
            style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (widget.products.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
              child: Text(
                'All your products are already in this bundle.',
                style: AppTypography.bodyMedium.copyWith(
                  color: c.textSecondary,
                ),
              ),
            )
          else ...[
            DropdownButtonFormField<String>(
              initialValue: _productId,
              isExpanded: true,
              borderRadius: AppRadius.mdAll,
              decoration: const InputDecoration(labelText: 'Product'),
              items: widget.products
                  .map(
                    (p) => DropdownMenuItem(
                      value: p['product_id'].toString(),
                      child: Text(
                        '${p['product_name']}  (${money(p['price'])})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => _productId = v),
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Text(
                  'Quantity',
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                const Spacer(),
                QtyStepper(
                  value: _quantity,
                  onDec: _quantity > 1
                      ? () => setState(() => _quantity--)
                      : null,
                  onInc: () => setState(() => _quantity++),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'Add to bundle',
              onPressed: _productId == null
                  ? null
                  : () {
                      final p = widget.products.firstWhere(
                        (x) => x['product_id'].toString() == _productId,
                      );
                      Navigator.pop(context, {
                        'product_id': _productId,
                        'product_name': p['product_name'],
                        'price': p['price'],
                        'quantity': _quantity,
                      });
                    },
            ),
          ],
        ],
      ),
    );
  }
}

/// Options chosen for a bundle promo generation.
class _PromoOptions {
  const _PromoOptions(this.campaignType, this.contentType, this.instructions);
  final String campaignType;
  final String contentType;
  final String? instructions;
}

/// Bottom sheet: pick a campaign type + what to generate for a bundle promo.
class _BundlePromoSheet extends StatefulWidget {
  const _BundlePromoSheet();

  @override
  State<_BundlePromoSheet> createState() => _BundlePromoSheetState();
}

class _BundlePromoSheetState extends State<_BundlePromoSheet> {
  static const _campaigns = [
    ('Combo deal', 'bundle offer'),
    ('Sale / Discount', 'sale'),
    ('Festive / Eid', 'festive'),
    ('General', 'general'),
    ('Custom…', ''),
  ];
  int _campaignIndex = 0;
  String _contentType = 'BOTH';
  final _custom = TextEditingController();
  final _instructions = TextEditingController();

  bool get _isCustom => _campaigns[_campaignIndex].$2.isEmpty;

  @override
  void dispose() {
    _custom.dispose();
    _instructions.dispose();
    super.dispose();
  }

  void _submit() {
    final campaign = _isCustom
        ? _custom.text.trim()
        : _campaigns[_campaignIndex].$2;
    if (campaign.isEmpty) {
      showErrorSnack(context, 'Enter a campaign type');
      return;
    }
    Navigator.pop(
      context,
      _PromoOptions(campaign, _contentType, _instructions.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.sm,
        bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Generate bundle promo',
            style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Campaign type',
            style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (var i = 0; i < _campaigns.length; i++)
                SelectPill(
                  label: _campaigns[i].$1,
                  selected: _campaignIndex == i,
                  onTap: () => setState(() => _campaignIndex = i),
                ),
            ],
          ),
          if (_isCustom)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: TextField(
                controller: _custom,
                decoration: const InputDecoration(
                  labelText: 'Custom campaign type',
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Generate',
            style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.sm),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'CAPTION', label: Text('Caption')),
              ButtonSegment(value: 'IMAGE', label: Text('Image')),
              ButtonSegment(value: 'BOTH', label: Text('Both')),
            ],
            selected: {_contentType},
            onSelectionChanged: (s) => setState(() => _contentType = s.first),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _instructions,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Creative direction (optional)',
              hintText: 'e.g. highlight the savings, festive tone',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: 'Generate',
            icon: Icons.auto_awesome_rounded,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}
