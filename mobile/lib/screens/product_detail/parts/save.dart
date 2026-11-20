part of '../product_detail_screen.dart';

extension _ProductSave on _ProductDetailScreenState {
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
    _set(() => _saving = true);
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
      if (mounted) _set(() => _saving = false);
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
    _set(() => _saving = true);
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
      if (mounted) _set(() => _saving = false);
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
    _set(() => _saving = true);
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
      if (mounted) _set(() => _saving = false);
    }
  }
}
