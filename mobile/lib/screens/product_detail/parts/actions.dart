part of '../product_detail_screen.dart';

extension _ProductActions on _ProductDetailScreenState {
  Future<void> _deactivate() async {
    try {
      await productService.deactivateProduct(widget.productId!);
      _set(() => _isActive = false);
      if (mounted) showSuccessSnack(context, 'Product deactivated');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _reactivate() async {
    try {
      final p = await productService.reactivateProduct(widget.productId!);
      _set(() => _isActive = p['is_active'] == true);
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
      _set(() => _pickedImagePath = file.path);
      return;
    }
    _set(() => _uploadingImage = true);
    try {
      final p = await productService.uploadImage(widget.productId!, file.path);
      _set(() => _imageUrl = p['image_url']?.toString());
      if (mounted) showSuccessSnack(context, 'Photo uploaded');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) _set(() => _uploadingImage = false);
    }
  }

  /// Remove the product photo. Create mode just drops the un-uploaded pick;
  /// edit mode clears it server-side via PATCH image_url: null (the same clear
  /// the old URL field performed when emptied).
  Future<void> _removeImage() async {
    if (_isCreate) {
      _set(() => _pickedImagePath = null);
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
    _set(() => _removingImage = true);
    try {
      await productService.updateProduct(widget.productId!, {
        'image_url': null,
      });
      _set(() => _imageUrl = null);
      if (mounted) showSuccessSnack(context, 'Photo removed');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) _set(() => _removingImage = false);
    }
  }

  Future<void> _regenerateKeywords() async {
    _set(() => _regenKeywords = true);
    try {
      final m = await productService.regenerateKeywords(widget.productId!);
      _set(() {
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
      if (mounted) _set(() => _regenKeywords = false);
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

  void _addValue(_AttrDraft a) {
    final v = a.valueInput.text.trim();
    if (v.isEmpty) return;
    if (!a.values.contains(v)) _set(() => a.values.add(v));
    a.valueInput.clear();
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
    _set(() {});
  }
}
