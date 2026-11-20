import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../core/config.dart';
import '../core/haptics.dart';
import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';
import 'stock_history_screen.dart';

class ProductDetailScreen extends StatefulWidget {
  const ProductDetailScreen({super.key, required this.productId});

  /// null => create mode; non-null => view/edit an existing product.
  final String? productId;

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  final _name = TextEditingController();
  final _category = TextEditingController();
  final _description = TextEditingController();
  final _sku = TextEditingController();
  final _price = TextEditingController();
  final _threshold = TextEditingController();
  // Current server-side image URL (null when none). Photos are set through the
  // upload flow (image_picker → POST /products/:id/image), not a typed URL.
  String? _imageUrl;
  // A locally-picked photo awaiting upload. In create mode the upload is deferred
  // until right after the product is created (the endpoint needs a product id).
  String? _pickedImagePath;
  final _initialStock = TextEditingController(text: '0'); // create-only
  // Unit/pack model (Module 5 unit-aware ordering): unit = measure of one stock
  // item (kg/L/piece/unit…), pack_size = how many of that unit per item.
  final _unit = TextEditingController(text: 'unit');
  final _packSize = TextEditingController(text: '1');

  bool get _isCreate => widget.productId == null;

  bool _loading = true;
  bool _saving = false;
  bool _uploadingImage = false;
  bool _removingImage = false;
  Object? _loadError;
  int _stock = 0;
  bool _isActive = true;
  // FE-2 — the product's auto-generated keyword/synonym mapping (view + regenerate).
  List<String> _keywords = [];
  String? _keywordLanguage;
  bool _regenKeywords = false;
  // Module 8 — active applied-promotion discount (null when no live discount).
  num? _discountPercent;
  num? _discountedPrice;
  String? _discountExpiresAt;

  // Module 4 — product variants.
  // Create mode: the "has variants" toggle + the attribute/variant-matrix drafts.
  bool _hasVariants = false;
  final List<_AttrDraft> _attrDrafts = [];
  final List<_VariantDraft> _variantDrafts = [];
  // View/edit mode: variant info loaded from the product.
  bool _isVariantParent = false;
  List<Map<String, dynamic>> _variants = []; // a parent's active children
  List<Map<String, dynamic>> _variantAttributes =
      []; // parent's [{name, values}]
  Map<String, dynamic>?
  _parentRef; // a child's parent {product_id, product_name, …}
  Map<String, dynamic> _variantValues = {}; // a child's {Color: Blue, Size: M}

  bool get _isParentEdit => !_isCreate && _isVariantParent;
  bool get _isChildEdit => !_isCreate && _parentRef != null;

  @override
  void initState() {
    super.initState();
    if (_isCreate) {
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _category,
      _description,
      _sku,
      _price,
      _threshold,
      _initialStock,
      _unit,
      _packSize,
    ]) {
      c.dispose();
    }
    for (final a in _attrDrafts) {
      a.dispose();
    }
    for (final v in _variantDrafts) {
      v.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final p = await productService.getProduct(widget.productId!);
      _name.text = p['product_name']?.toString() ?? '';
      _category.text = p['category']?.toString() ?? '';
      _description.text = p['description']?.toString() ?? '';
      _sku.text = p['sku']?.toString() ?? '';
      _price.text = p['price']?.toString() ?? '';
      _threshold.text = (p['low_stock_threshold'] ?? '').toString();
      _unit.text = (p['unit'] ?? 'unit').toString();
      _packSize.text = (p['pack_size'] ?? '1').toString();
      _imageUrl = p['image_url']?.toString();
      final km = p['keyword_mapping'];
      _keywords = (km is Map && km['keywords'] is List)
          ? (km['keywords'] as List).map((e) => e.toString()).toList()
          : [];
      _keywordLanguage = km is Map ? km['language']?.toString() : null;
      // Active discount (the backend lazily reverts expired ones, so a present
      // discounted_price means it's genuinely live).
      _discountExpiresAt = p['discount_expires_at']?.toString();
      _discountedPrice = _discountExpiresAt != null
          ? num.tryParse('${p['discounted_price'] ?? ''}')
          : null;
      _discountPercent = _discountedPrice != null
          ? num.tryParse('${p['discount_percent'] ?? ''}')
          : null;
      // Module 4 variant info.
      _isVariantParent = p['is_variant_parent'] == true;
      _variants = (p['variants'] is List)
          ? (p['variants'] as List)
                .map((v) => Map<String, dynamic>.from(v as Map))
                .toList()
          : [];
      _variantAttributes = (p['variant_attributes'] is List)
          ? (p['variant_attributes'] as List)
                .map((a) => Map<String, dynamic>.from(a as Map))
                .toList()
          : [];
      _parentRef = p['parent'] is Map
          ? Map<String, dynamic>.from(p['parent'] as Map)
          : null;
      _variantValues = p['variant_values'] is Map
          ? Map<String, dynamic>.from(p['variant_values'] as Map)
          : {};
      setState(() {
        _stock = (p['stock_quantity'] as num?)?.toInt() ?? 0;
        _isActive = p['is_active'] == true;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _loadError = e;
        _loading = false;
      });
    }
  }

  bool get _isLow => _stock <= (int.tryParse(_threshold.text.trim()) ?? 0);

  Future<void> _save() async {
    // Variant PARENT create — a different payload (attributes + a variant matrix).
    if (_isCreate && _hasVariants) {
      await _saveVariantParent();
      return;
    }
    // Variant PARENT edit — no price/stock/unit of its own; save the base fields
    // only (renaming recomposes the children's names server-side).
    if (_isParentEdit) {
      await _saveParentEdit();
      return;
    }
    final price = num.tryParse(_price.text.trim());
    final threshold = int.tryParse(_threshold.text.trim());
    if (_name.text.trim().isEmpty ||
        _category.text.trim().isEmpty ||
        _description.text.trim().isEmpty ||
        _sku.text.trim().isEmpty ||
        price == null ||
        threshold == null) {
      showErrorSnack(
        context,
        'Name, category, description, SKU, price and threshold are required',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      if (_isCreate) {
        final stock = int.tryParse(_initialStock.text.trim()) ?? 0;
        final created = await productService.createProduct({
          'product_name': _name.text.trim(),
          'category': _category.text.trim(),
          'description': _description.text.trim(),
          'sku': _sku.text.trim(),
          'price': price,
          'stock_quantity': stock,
          'low_stock_threshold': threshold,
          'unit': _unit.text.trim().isEmpty ? 'unit' : _unit.text.trim(),
          'pack_size': num.tryParse(_packSize.text.trim()) ?? 1,
        });
        // If a photo was picked during creation, upload it now that the product
        // exists — the SAME flow as edit mode (POST /products/:id/image).
        bool photoFailed = false;
        if (_pickedImagePath != null) {
          try {
            await productService.uploadImage(
              created['product_id'].toString(),
              _pickedImagePath!,
            );
          } catch (_) {
            photoFailed = true;
          }
        }
        if (mounted) {
          if (photoFailed) {
            showSuccessSnack(
              context,
              'Product created — the photo didn\'t upload; add it from the product page.',
            );
          } else {
            showSuccessCheck(context, message: 'Product created');
          }
          context.pop();
        }
      } else {
        // Note: stock_quantity and image_url are NOT sent here — stock changes go
        // through adjust-stock, and the photo goes through the upload flow.
        await productService.updateProduct(widget.productId!, {
          'product_name': _name.text.trim(),
          'category': _category.text.trim(),
          'description': _description.text.trim(),
          'sku': _sku.text.trim(),
          'price': price,
          'low_stock_threshold': threshold,
          'unit': _unit.text.trim().isEmpty ? 'unit' : _unit.text.trim(),
          'pack_size': num.tryParse(_packSize.text.trim()) ?? 1,
        });
        if (mounted) showSuccessCheck(context, message: 'Product saved');
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e); // 409 duplicate SKU, etc.
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Create a variant PARENT + its children in one POST /products call.
  Future<void> _saveVariantParent() async {
    final threshold = int.tryParse(_threshold.text.trim()) ?? 0;
    if (_name.text.trim().isEmpty ||
        _category.text.trim().isEmpty ||
        _description.text.trim().isEmpty ||
        _sku.text.trim().isEmpty) {
      showErrorSnack(
        context,
        'Name, category, description and base SKU are required',
      );
      return;
    }
    // Build the declared attributes from the drafts.
    final attributes = <Map<String, dynamic>>[];
    for (final a in _attrDrafts) {
      final name = a.name.text.trim();
      if (name.isEmpty || a.values.isEmpty) continue;
      attributes.add({'name': name, 'values': List<String>.from(a.values)});
    }
    if (attributes.isEmpty) {
      showErrorSnack(context, 'Add at least one attribute with values.');
      return;
    }
    if (_variantDrafts.isEmpty) {
      showErrorSnack(
        context,
        'Tap "Generate variants", then set each price & stock.',
      );
      return;
    }
    // Build + validate each variant.
    final unit = _unit.text.trim().isEmpty ? 'unit' : _unit.text.trim();
    final packSize = num.tryParse(_packSize.text.trim()) ?? 1;
    final variants = <Map<String, dynamic>>[];
    for (final v in _variantDrafts) {
      final price = num.tryParse(v.price.text.trim());
      final stock = int.tryParse(v.stock.text.trim());
      if (v.sku.text.trim().isEmpty || price == null || stock == null) {
        showErrorSnack(
          context,
          'Every variant needs a SKU, price and stock (check ${v.values.values.join(' / ')}).',
        );
        return;
      }
      variants.add({
        'sku': v.sku.text.trim(),
        'price': price,
        'stock_quantity': stock,
        'low_stock_threshold': threshold,
        'unit': unit,
        'pack_size': packSize,
        'variant_values': v.values,
      });
    }
    setState(() => _saving = true);
    try {
      await productService.createProduct({
        'product_name': _name.text.trim(),
        'category': _category.text.trim(),
        'description': _description.text.trim(),
        'sku': _sku.text.trim(),
        'price': 0,
        'stock_quantity': 0,
        'low_stock_threshold': 0,
        'variant_attributes': attributes,
        'variants': variants,
      });
      if (mounted) {
        showSuccessCheck(context, message: 'Product + variants created');
        context.pop();
      }
    } catch (e) {
      // 409 duplicate SKU / 400 validation
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Save a variant parent's base fields (renaming recomposes child names server-side).
  Future<void> _saveParentEdit() async {
    if (_name.text.trim().isEmpty ||
        _category.text.trim().isEmpty ||
        _description.text.trim().isEmpty ||
        _sku.text.trim().isEmpty) {
      showErrorSnack(
        context,
        'Name, category, description and SKU are required',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await productService.updateProduct(widget.productId!, {
        'product_name': _name.text.trim(),
        'category': _category.text.trim(),
        'description': _description.text.trim(),
        'sku': _sku.text.trim(),
      });
      if (mounted) {
        showSuccessCheck(context, message: 'Product saved');
        _load(); // reflect recomposed child names
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deactivate() async {
    try {
      await productService.deactivateProduct(widget.productId!);
      setState(() => _isActive = false);
      if (mounted) showSuccessSnack(context, 'Product deactivated');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _reactivate() async {
    try {
      final p = await productService.reactivateProduct(widget.productId!);
      setState(() => _isActive = p['is_active'] == true);
      if (mounted) showSuccessSnack(context, 'Product reactivated');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  /// Pick a product photo. Edit mode uploads it immediately (the existing
  /// POST /products/:id/image flow); create mode holds it locally and uploads it
  /// right after the product is created (same flow, deferred). No typed URLs.
  Future<void> _pickImage() async {
    final XFile? file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (file == null) return;
    if (_isCreate) {
      setState(() => _pickedImagePath = file.path);
      return;
    }
    setState(() => _uploadingImage = true);
    try {
      final p = await productService.uploadImage(widget.productId!, file.path);
      setState(() => _imageUrl = p['image_url']?.toString());
      if (mounted) showSuccessSnack(context, 'Photo uploaded');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  /// Remove the product photo. Create mode just drops the un-uploaded pick;
  /// edit mode clears it server-side via PATCH image_url: null (the same clear
  /// the old URL field performed when emptied).
  Future<void> _removeImage() async {
    if (_isCreate) {
      setState(() => _pickedImagePath = null);
      return;
    }
    final c = context.colors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: c.dangerSurface,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.delete_outline_rounded, color: c.danger, size: 26),
        ),
        title: const Text('Remove photo?'),
        content: const Text(
          'The product photo will be cleared. You can upload a new one anytime.',
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          AppButton(
            label: 'Remove',
            kind: AppButtonKind.destructive,
            expand: false,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _removingImage = true);
    try {
      await productService.updateProduct(widget.productId!, {
        'image_url': null,
      });
      setState(() => _imageUrl = null);
      if (mounted) showSuccessSnack(context, 'Photo removed');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _removingImage = false);
    }
  }

  Future<void> _regenerateKeywords() async {
    setState(() => _regenKeywords = true);
    try {
      final m = await productService.regenerateKeywords(widget.productId!);
      setState(() {
        _keywords = (m['keywords'] is List)
            ? (m['keywords'] as List).map((e) => e.toString()).toList()
            : _keywords;
        _keywordLanguage = m['language']?.toString() ?? _keywordLanguage;
      });
      if (mounted) showSuccessSnack(context, 'Keywords regenerated');
    } catch (e) {
      // Gemini quota/AI-service down → surface the reason (mapping unchanged).
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _regenKeywords = false);
    }
  }

  Future<void> _openAdjustStock() async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AdjustStockSheet(productId: widget.productId!),
    );
    if (changed == true) _load(); // refresh stock + low-stock state
  }

  /// Module 3 (FE-6) — a contextual entry point to the vendor recommendation for
  /// THIS product: generates it then opens the recommendations list.
  Future<void> _recommendVendor() async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final res = await vendorService.generateRecommendation(widget.productId!);
      if (!mounted) return;
      Navigator.of(context).pop(); // close the progress dialog
      if (res['generated'] == true) {
        showSuccessSnack(context, 'Vendor recommendation generated');
        context.push('/vendors/recommendations');
      } else {
        // no active vendor stocks it — honest reason, not an error.
        showErrorSnack(
          context,
          res['reason']?.toString() ??
              'Could not recommend a vendor for this product.',
        );
      }
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isCreate
              ? 'New product'
              : (_name.text.trim().isEmpty ? 'Product' : _name.text.trim()),
        ),
      ),
      body: _loading
          ? const _DetailSkeleton()
          : _loadError != null
          ? ErrorStateView(error: _loadError!, onRetry: _load)
          : ListView(
              padding: AppSpacing.screen,
              children: [
                if (_isParentEdit)
                  _parentSummaryCard()
                else if (!_isCreate)
                  _stockCard(),
                if (_isChildEdit) ...[
                  const SizedBox(height: AppSpacing.md),
                  _childVariantBanner(),
                ],
                if (!_isCreate && _discountedPrice != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  _discountBanner(),
                ],
                if (_isCreate) _productTypeCard(),
                const SectionHeader('Product details'),
                _detailsCard(),
                if (!_isParentEdit) ...[
                  const SectionHeader('Unit & packaging'),
                  AppCard(
                    child: Column(
                      children: [
                        _field(_unit, 'Unit (kg, L, g, ml, piece, unit…)'),
                        _field(
                          _packSize,
                          'Pack size — amount of that unit per item (e.g. 5 for a 5kg bag)',
                          keyboard: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          last: true,
                        ),
                      ],
                    ),
                  ),
                ],
                if (_isCreate && !_hasVariants) ...[
                  const SectionHeader('Opening stock'),
                  AppCard(
                    child: _field(
                      _initialStock,
                      'Initial stock quantity',
                      keyboard: TextInputType.number,
                      last: true,
                    ),
                  ),
                ],
                if (_isCreate && _hasVariants) _variantBuilderSection(),
                if (_isParentEdit) _parentVariantsSection(),
                const SectionHeader('Photo'),
                AppCard(child: _imageSection()),
                if (!_isCreate) ...[
                  const SectionHeader('Search keywords & synonyms'),
                  AppCard(child: _keywordsSection()),
                ],
                const SizedBox(height: AppSpacing.lg),
                AppButton(
                  label: _isCreate
                      ? (_hasVariants
                            ? 'Create product + variants'
                            : 'Create product')
                      : 'Save changes',
                  icon: _isCreate ? Icons.add_rounded : Icons.check_rounded,
                  loading: _saving,
                  onPressed: _saving ? null : _save,
                ),
                const SizedBox(height: AppSpacing.lg),
              ],
            ),
    );
  }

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

  Widget _detailsCard() {
    const dec = TextInputType.numberWithOptions(decimal: true);
    final variantCreate = _isCreate && _hasVariants;
    return AppCard(
      child: Column(
        children: [
          _field(_name, 'Product name'),
          _field(_category, 'Category'),
          _field(_description, 'Description', maxLines: 3),
          _field(
            _sku,
            variantCreate ? 'Base SKU (variants get their own)' : 'SKU',
          ),
          if (_showPrice) _field(_price, 'Price', keyboard: dec),
          if (_showThreshold)
            _field(
              _threshold,
              variantCreate
                  ? 'Low-stock threshold (per variant)'
                  : 'Low-stock threshold',
              keyboard: TextInputType.number,
              last: true,
            ),
        ],
      ),
    );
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
          onChanged: (v) => setState(() => _hasVariants = v),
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

  /// Edit-mode header for a variant PARENT (non-sellable grouping product).
  Widget _parentSummaryCard() {
    final c = context.colors;
    final n = _variants.length;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.category_rounded, color: c.brand, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Variant product',
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
              ),
              _isActive
                  ? const StatusPill('Active', tone: PillTone.success)
                  : const StatusPill('Deactivated', tone: PillTone.warning),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '$n variant${n == 1 ? '' : 's'} · stock & price live on each variant',
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          Divider(color: c.divider, height: 1),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              // Parent-level aggregate analytics across all variants (Module 4×6).
              _ActionChip(
                icon: Icons.insights_rounded,
                label: 'Overall analytics',
                onTap: () => context.push(
                  '/analytics/product/${widget.productId}?name=${Uri.encodeComponent(_name.text)}',
                ),
              ),
              // Parent-level "market the whole collection" shortcut. Uses the
              // parent's name/photo; per-variant marketing lives on each variant.
              _ActionChip(
                icon: Icons.auto_awesome_rounded,
                label: 'Marketing',
                onTap: () => context.push(
                  '/marketing/new?productId=${widget.productId}',
                ),
              ),
              _isActive
                  ? _ActionChip(
                      icon: Icons.block_rounded,
                      label: 'Deactivate',
                      danger: true,
                      onTap: _deactivate,
                    )
                  : _ActionChip(
                      icon: Icons.restore_rounded,
                      label: 'Reactivate',
                      onTap: _reactivate,
                    ),
            ],
          ),
        ],
      ),
    );
  }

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
                onPressed: () => setState(() => _attrDrafts.add(_AttrDraft())),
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
                onPressed: () =>
                    setState(() => _attrDrafts.removeAt(i).dispose()),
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
                  _valueChip(v, () => setState(() => a.values.remove(v))),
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

  void _addValue(_AttrDraft a) {
    final v = a.valueInput.text.trim();
    if (v.isEmpty) return;
    if (!a.values.contains(v)) setState(() => a.values.add(v));
    a.valueInput.clear();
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

  void _generateVariants() {
    final axes = <MapEntry<String, List<String>>>[];
    for (final a in _attrDrafts) {
      final name = a.name.text.trim();
      if (name.isEmpty || a.values.isEmpty) continue;
      axes.add(MapEntry(name, List<String>.from(a.values)));
    }
    if (axes.isEmpty) {
      showErrorSnack(context, 'Add at least one attribute with a value first.');
      return;
    }
    // Cartesian product of every axis's values.
    var combos = <Map<String, String>>[{}];
    for (final axis in axes) {
      final next = <Map<String, String>>[];
      for (final base in combos) {
        for (final v in axis.value) {
          next.add({...base, axis.key: v});
        }
      }
      combos = next;
    }
    final baseSku = _sku.text.trim();
    final basePrice = _price.text.trim();
    for (final v in _variantDrafts) {
      v.dispose();
    }
    _variantDrafts
      ..clear()
      ..addAll(
        combos.map((combo) {
          final suffix = combo.values
              .map((v) => v.toUpperCase().replaceAll(RegExp(r'\s+'), ''))
              .join('-');
          return _VariantDraft(
            combo,
            sku: baseSku.isEmpty ? '' : '$baseSku-$suffix',
            price: basePrice,
          );
        }),
      );
    setState(() {});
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
                      setState(() => _variantDrafts.removeAt(i).dispose()),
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

  /// Edit-mode: a variant parent's existing children + an "Add variant" action.
  Widget _parentVariantsSection() {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Variants'),
        if (_variants.isEmpty)
          AppCard(
            child: Text(
              'No variants yet. Add one below.',
              style: AppTypography.bodySmall.copyWith(color: c.textTertiary),
            ),
          )
        else
          for (final v in _variants) _variantRow(v),
        const SizedBox(height: AppSpacing.sm),
        AppButton(
          label: 'Add variant',
          icon: Icons.add_rounded,
          kind: AppButtonKind.secondary,
          onPressed: _openAddVariant,
        ),
      ],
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

  Future<void> _openAddVariant() async {
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddVariantSheet(
        parentId: widget.productId!,
        attributes: _variantAttributes,
      ),
    );
    if (added == true) _load();
  }

  Widget _stockCard() {
    final c = context.colors;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'IN STOCK',
                    style: AppTypography.labelSmall.copyWith(
                      color: c.textTertiary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$_stock',
                    style: AppTypography.numeric(
                      30,
                      color: _isLow ? c.danger : c.textPrimary,
                    ),
                  ),
                  if (_isLow)
                    Text(
                      'At/below low-stock threshold',
                      style: AppTypography.bodySmall.copyWith(color: c.danger),
                    ),
                ],
              ),
              const Spacer(),
              _isActive
                  ? const StatusPill('Active', tone: PillTone.success)
                  : const StatusPill('Deactivated', tone: PillTone.warning),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Divider(color: c.divider, height: 1),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              _ActionChip(
                icon: Icons.tune_rounded,
                label: 'Adjust stock',
                onTap: _openAdjustStock,
              ),
              _ActionChip(
                icon: Icons.history_rounded,
                label: 'History',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => StockHistoryScreen(
                      productId: widget.productId!,
                      productName: _name.text,
                    ),
                  ),
                ),
              ),
              _ActionChip(
                icon: Icons.auto_awesome_rounded,
                label: 'Marketing',
                onTap: () => context.push(
                  '/marketing/new?productId=${widget.productId}',
                ),
              ),
              _ActionChip(
                icon: Icons.insights_rounded,
                label: 'Forecast',
                onTap: () => context.push(
                  '/forecasting/product/${widget.productId}?name=${Uri.encodeComponent(_name.text)}',
                ),
              ),
              _ActionChip(
                icon: Icons.recommend_rounded,
                label: 'Recommend vendor',
                onTap: _recommendVendor,
              ),
              _isActive
                  ? _ActionChip(
                      icon: Icons.block_rounded,
                      label: 'Deactivate',
                      danger: true,
                      onTap: _deactivate,
                    )
                  : _ActionChip(
                      icon: Icons.restore_rounded,
                      label: 'Reactivate',
                      onTap: _reactivate,
                    ),
            ],
          ),
        ],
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

/// A compact outlined action button used in the stock card action row.
class _ActionChip extends StatelessWidget {
  const _ActionChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = danger ? c.danger : c.brand;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.pillAll,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            borderRadius: AppRadius.pillAll,
            border: Border.all(
              color: danger ? c.danger.withValues(alpha: 0.4) : c.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(label, style: AppTypography.labelMedium.copyWith(color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Skeleton(width: 80, height: 12),
              SizedBox(height: 10),
              Skeleton(width: 60, height: 30),
              SizedBox(height: 18),
              Skeleton(height: 36, radius: 999),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppCard(
          child: Column(
            children: List.generate(
              5,
              (_) => const Padding(
                padding: EdgeInsets.only(bottom: AppSpacing.md),
                child: Skeleton(height: 48, radius: 12),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AdjustStockSheet extends StatefulWidget {
  const _AdjustStockSheet({required this.productId});
  final String productId;

  @override
  State<_AdjustStockSheet> createState() => _AdjustStockSheetState();
}

class _AdjustStockSheetState extends State<_AdjustStockSheet> {
  final _qty = TextEditingController();
  String _changeType = 'RESTOCK';
  bool _busy = false;

  static const _types = ['RESTOCK', 'SALE', 'ADJUSTMENT', 'RETURN'];

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final delta = int.tryParse(_qty.text.trim());
    if (delta == null || delta == 0) {
      showErrorSnack(
        context,
        'Enter a non-zero quantity (use a minus sign to remove stock)',
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await productService.adjustStock(widget.productId, {
        'change_type': _changeType,
        'quantity_changed': delta,
      });
      if (mounted) {
        AppHaptics.confirm();
        final low = result['low_stock_notification'] != null;
        showSuccessSnack(
          context,
          low ? 'Stock adjusted — low-stock alert created' : 'Stock adjusted',
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e); // 400 if it would go negative
    } finally {
      if (mounted) setState(() => _busy = false);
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
            'Adjust stock',
            style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            'Positive adds stock, negative removes it.',
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _qty,
            keyboardType: const TextInputType.numberWithOptions(signed: true),
            autofocus: true,
            style: AppTypography.headlineMedium.copyWith(color: c.textPrimary),
            textAlign: TextAlign.center,
            decoration: const InputDecoration(hintText: 'e.g. 20  or  -3'),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'REASON',
            style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final t in _types)
                GestureDetector(
                  onTap: () => setState(() => _changeType = t),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: _changeType == t ? c.brandSurface : c.surface,
                      borderRadius: AppRadius.pillAll,
                      border: Border.all(
                        color: _changeType == t ? c.brand : c.border,
                      ),
                    ),
                    child: Text(
                      t,
                      style: AppTypography.labelMedium.copyWith(
                        color: _changeType == t
                            ? c.onBrandSurface
                            : c.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          AppButton(
            label: 'Apply adjustment',
            loading: _busy,
            onPressed: _busy ? null : _submit,
          ),
        ],
      ),
    );
  }
}

/// Create-mode draft for one variant attribute (Color, Size, …) + its values.
class _AttrDraft {
  final TextEditingController name = TextEditingController();
  final TextEditingController valueInput = TextEditingController();
  final List<String> values = [];
  void dispose() {
    name.dispose();
    valueInput.dispose();
  }
}

/// Create-mode draft for one concrete variant (a value combination + its own
/// SKU / price / stock).
class _VariantDraft {
  _VariantDraft(this.values, {String sku = '', String price = ''})
    : sku = TextEditingController(text: sku),
      price = TextEditingController(text: price),
      stock = TextEditingController(text: '0');
  final Map<String, String> values;
  final TextEditingController sku;
  final TextEditingController price;
  final TextEditingController stock;
  void dispose() {
    sku.dispose();
    price.dispose();
    stock.dispose();
  }
}

/// Add one variant to an existing parent — pick a value on each axis + set its
/// SKU / price / stock (Module 4).
class _AddVariantSheet extends StatefulWidget {
  const _AddVariantSheet({required this.parentId, required this.attributes});
  final String parentId;
  final List<Map<String, dynamic>> attributes;

  @override
  State<_AddVariantSheet> createState() => _AddVariantSheetState();
}

class _AddVariantSheetState extends State<_AddVariantSheet> {
  final Map<String, String> _selected = {};
  final _sku = TextEditingController();
  final _price = TextEditingController();
  final _stock = TextEditingController(text: '0');
  final _threshold = TextEditingController(text: '0');
  bool _busy = false;

  @override
  void dispose() {
    _sku.dispose();
    _price.dispose();
    _stock.dispose();
    _threshold.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final values = <String, String>{};
    for (final a in widget.attributes) {
      final name = a['name']?.toString() ?? '';
      if (name.isEmpty) continue;
      final sel = _selected[name];
      if (sel == null) {
        showErrorSnack(context, 'Choose a value for $name');
        return;
      }
      values[name] = sel;
    }
    final price = num.tryParse(_price.text.trim());
    final stock = int.tryParse(_stock.text.trim());
    if (_sku.text.trim().isEmpty || price == null || stock == null) {
      showErrorSnack(context, 'SKU, price and stock are required');
      return;
    }
    setState(() => _busy = true);
    try {
      await productService.addVariant(widget.parentId, {
        'sku': _sku.text.trim(),
        'price': price,
        'stock_quantity': stock,
        'low_stock_threshold': int.tryParse(_threshold.text.trim()) ?? 0,
        'variant_values': values,
      });
      if (mounted) {
        showSuccessSnack(context, 'Variant added');
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      // 409 duplicate combination / 400 undeclared value.
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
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
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Add variant',
              style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
            ),
            const SizedBox(height: AppSpacing.lg),
            for (final a in widget.attributes) ...[
              Text(
                (a['name'] ?? '').toString().toUpperCase(),
                style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final v
                      in (a['values'] is List ? a['values'] as List : []))
                    _choice(a['name']?.toString() ?? '', v.toString()),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            TextField(
              controller: _sku,
              decoration: const InputDecoration(labelText: 'SKU'),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _price,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Price'),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: TextField(
                    controller: _stock,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Stock'),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: TextField(
                    controller: _threshold,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Low-stock'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),
            AppButton(
              label: 'Add variant',
              loading: _busy,
              onPressed: _busy ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }

  Widget _choice(String axis, String value) {
    final c = context.colors;
    final selected = _selected[axis] == value;
    return GestureDetector(
      onTap: () => setState(() => _selected[axis] = value),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: selected ? c.brandSurface : c.surface,
          borderRadius: AppRadius.pillAll,
          border: Border.all(color: selected ? c.brand : c.border),
        ),
        child: Text(
          value,
          style: AppTypography.labelMedium.copyWith(
            color: selected ? c.onBrandSurface : c.textSecondary,
          ),
        ),
      ),
    );
  }
}
