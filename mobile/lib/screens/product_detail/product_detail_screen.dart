import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/config.dart';
import '../../core/haptics.dart';
import '../../locator.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../../widgets/helpers.dart';
import '../../widgets/motion.dart';
import '../../widgets/ui.dart';
import '../../theme/app_theme.dart';
import '../stock_history_screen.dart';

part 'parts/actions.dart';
part 'parts/create_view.dart';
part 'parts/edit_tabs.dart';
part 'parts/edit_view.dart';
part 'parts/form_sections.dart';
part 'parts/save.dart';
part 'parts/sheets.dart';
part 'parts/variant_sections.dart';

/// Product create / view / edit (Module 4, incl. variants).
///
/// This file holds the state, lifecycle and `_load`. Behaviour lives in parts:
/// `save.dart` (every create/update payload — unchanged), `actions.dart`
/// (photo, keywords, stock, vendor, (de)activate), and the layout in
/// `edit_view.dart` (summary header + tabs) / `create_view.dart` (stepper).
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

  // Create-mode stepper position (see create_view.dart).
  int _step = 0;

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

  /// `setState` for the part-file extensions (setState itself is protected).
  void _set(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) {
    if (_loading || _loadError != null) {
      return Scaffold(
        appBar: AppBar(title: Text(_isCreate ? 'New product' : 'Product')),
        body: _loading
            ? const _DetailSkeleton()
            : ErrorStateView(error: _loadError!, onRetry: _load),
      );
    }
    return _isCreate ? _createView() : _editView();
  }
}
