import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';
import 'vendors_list_screen.dart' show ScoreBadge;

class VendorDetailScreen extends StatefulWidget {
  const VendorDetailScreen({super.key, required this.vendorId});

  /// null => create mode; non-null => view/edit an existing vendor.
  final String? vendorId;

  @override
  State<VendorDetailScreen> createState() => _VendorDetailScreenState();
}

class _VendorDetailScreenState extends State<VendorDetailScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _categories = TextEditingController();

  bool get _isCreate => widget.vendorId == null;

  bool _loading = true;
  bool _saving = false;
  Object? _loadError;

  num? _score;
  bool _isActive = true;
  List<Map<String, dynamic>> _products = [];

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
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _categories.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final v = await vendorService.getVendor(widget.vendorId!);
      final products = await vendorService.listVendorProducts(widget.vendorId!);
      _name.text = v['vendor_name']?.toString() ?? '';
      _email.text = v['contact_email']?.toString() ?? '';
      _phone.text = v['contact_phone']?.toString() ?? '';
      _categories.text = v['product_categories']?.toString() ?? '';
      setState(() {
        _score = num.tryParse('${v['composite_score']}');
        _isActive = v['is_active'] == true;
        _products = products;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _loadError = e;
        _loading = false;
      });
    }
  }

  Map<String, dynamic> _formBody() => {
    'vendor_name': _name.text.trim(),
    'contact_email': _email.text.trim(),
    'contact_phone': _phone.text.trim(),
    'product_categories': _categories.text.trim(),
  };

  Future<void> _save() async {
    if (_name.text.trim().isEmpty ||
        _email.text.trim().isEmpty ||
        _phone.text.trim().isEmpty ||
        _categories.text.trim().isEmpty) {
      showErrorSnack(context, 'All vendor fields are required');
      return;
    }
    setState(() => _saving = true);
    try {
      if (_isCreate) {
        await vendorService.createVendor(_formBody());
        if (mounted) {
          showSuccessCheck(context, message: 'Vendor created');
          context.pop();
        }
      } else {
        await vendorService.updateVendor(widget.vendorId!, _formBody());
        if (mounted) showSuccessCheck(context, message: 'Vendor saved');
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _recalculate() async {
    try {
      final score = await vendorService.recalculateScore(widget.vendorId!);
      setState(() => _score = score);
      if (mounted) {
        showSuccessSnack(
          context,
          'Score recalculated: ${score.toStringAsFixed(2)}',
        );
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _deactivate() async {
    try {
      await vendorService.deactivateVendor(widget.vendorId!);
      // GET would 404 now, so just flip local state.
      setState(() => _isActive = false);
      if (mounted) showSuccessSnack(context, 'Vendor deactivated');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _reactivate() async {
    try {
      final v = await vendorService.reactivateVendor(widget.vendorId!);
      setState(() => _isActive = v['is_active'] == true);
      if (mounted) showSuccessSnack(context, 'Vendor reactivated');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _openAddProduct() async {
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddProductSheet(vendorId: widget.vendorId!),
    );
    if (added == true) _load(); // refresh products + auto-recalculated score
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isCreate
              ? 'New vendor'
              : (_name.text.trim().isEmpty ? 'Vendor' : _name.text.trim()),
        ),
      ),
      body: _loading
          ? const _VendorSkeleton()
          : _loadError != null
          ? ErrorStateView(error: _loadError!, onRetry: _load)
          : ListView(
              padding: AppSpacing.screen,
              children: [
                if (!_isCreate) _scoreCard(),
                const SectionHeader('Vendor details'),
                AppCard(
                  child: Column(
                    children: [
                      _field(
                        _name,
                        'Vendor name',
                        icon: Icons.local_shipping_outlined,
                      ),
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
                      const SizedBox(height: AppSpacing.lg),
                      AppButton(
                        label: _isCreate ? 'Create vendor' : 'Save changes',
                        icon: _isCreate
                            ? Icons.add_rounded
                            : Icons.check_rounded,
                        loading: _saving,
                        onPressed: _saving ? null : _save,
                      ),
                    ],
                  ),
                ),
                if (!_isCreate) ...[
                  _linkedProductsHeader(),
                  _linkedProductsList(),
                ],
                const SizedBox(height: AppSpacing.lg),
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

  Widget _scoreCard() {
    final c = context.colors;
    return AppCard(
      child: Column(
        children: [
          Row(
            children: [
              ScoreBadge(score: _score, size: 60),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Composite score',
                      style: AppTypography.bodySmall.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _score == null
                          ? '—'
                          : '${_score!.toStringAsFixed(1)} / 100',
                      style: AppTypography.titleMedium.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _isActive
                        ? const StatusPill(
                            'Active',
                            tone: PillTone.success,
                            dense: true,
                          )
                        : const StatusPill(
                            'Deactivated',
                            tone: PillTone.warning,
                            dense: true,
                          ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Divider(color: c.divider, height: 1),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'Recalculate',
                  icon: Icons.calculate_outlined,
                  kind: AppButtonKind.secondary,
                  onPressed: _recalculate,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _isActive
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
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _linkedProductsHeader() {
    final c = context.colors;
    return Padding(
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
              'LINKED PRODUCTS',
              style: AppTypography.labelMedium.copyWith(
                color: c.textTertiary,
                letterSpacing: 0.8,
              ),
            ),
          ),
          GestureDetector(
            onTap: _openAddProduct,
            child: Row(
              children: [
                Icon(Icons.add_rounded, size: 16, color: c.brand),
                const SizedBox(width: 2),
                Text(
                  'Add',
                  style: AppTypography.labelMedium.copyWith(color: c.brand),
                ),
              ],
            ),
          ),
        ],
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

class _LinkedProductRow extends StatelessWidget {
  const _LinkedProductRow({required this.p});
  final Map<String, dynamic> p;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final product = (p['product'] as Map?)?.cast<String, dynamic>();
    final name =
        product?['product_name']?.toString() ??
        p['product_id']?.toString() ??
        '—';
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              _stat(context, Icons.sell_outlined, money(p['unit_price'])),
              const SizedBox(width: AppSpacing.lg),
              _stat(
                context,
                Icons.star_outline_rounded,
                '${p['quality_rating']}/5',
              ),
              const SizedBox(width: AppSpacing.lg),
              _stat(
                context,
                Icons.local_shipping_outlined,
                '${p['delivery_days']}d',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(BuildContext context, IconData icon, String text) {
    final c = context.colors;
    return Row(
      children: [
        Icon(icon, size: 15, color: c.textTertiary),
        const SizedBox(width: 4),
        Text(
          text,
          style: AppTypography.labelMedium.copyWith(color: c.textSecondary),
        ),
      ],
    );
  }
}

class _VendorSkeleton extends StatelessWidget {
  const _VendorSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: [
        AppCard(
          child: Row(
            children: const [
              Skeleton.circle(size: 60),
              SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Skeleton(width: 110, height: 12),
                    SizedBox(height: 8),
                    Skeleton(width: 80, height: 16),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppCard(
          child: Column(
            children: List.generate(
              4,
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

class _AddProductSheet extends StatefulWidget {
  const _AddProductSheet({required this.vendorId});
  final String vendorId;

  @override
  State<_AddProductSheet> createState() => _AddProductSheetState();
}

class _AddProductSheetState extends State<_AddProductSheet> {
  // Product is chosen via the shared ProductPickerSheet instead of a typed ID;
  // the submission/validation below is unchanged (still sends `product_id`).
  Map<String, dynamic>? _selected;
  final _price = TextEditingController();
  final _quality = TextEditingController();
  final _delivery = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _price.dispose();
    _quality.dispose();
    _delivery.dispose();
    super.dispose();
  }

  Future<void> _pickProduct() async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const ProductPickerSheet(
        subtitle: 'Select which of your products this vendor supplies.',
      ),
    );
    if (picked != null && mounted) setState(() => _selected = picked);
  }

  Future<void> _submit() async {
    final price = num.tryParse(_price.text.trim());
    final quality = num.tryParse(_quality.text.trim());
    final delivery = int.tryParse(_delivery.text.trim());
    final productId = _selected?['product_id']?.toString();
    if (productId == null ||
        price == null ||
        quality == null ||
        delivery == null) {
      showErrorSnack(
        context,
        'Select a product and fill price, quality (0–5) and delivery days',
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await vendorService.linkProduct(widget.vendorId, {
        'product_id': productId,
        'unit_price': price,
        'quality_rating': quality,
        'delivery_days': delivery,
      });
      if (mounted) {
        showSuccessSnack(context, 'Product linked');
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e); // 404 not-owned, 409 duplicate
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _productSelector(BuildContext context) {
    final c = context.colors;
    final name = _selected?['product_name']?.toString();
    return InkWell(
      onTap: _pickProduct,
      borderRadius: AppRadius.mdAll,
      child: InputDecorator(
        isEmpty: false,
        decoration: const InputDecoration(
          labelText: 'Product',
          prefixIcon: Icon(Icons.inventory_2_outlined),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                name ?? 'Select a product',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.bodyMedium.copyWith(
                  color: name == null ? c.textTertiary : c.textPrimary,
                ),
              ),
            ),
            Icon(Icons.expand_more_rounded, color: c.textSecondary),
          ],
        ),
      ),
    );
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
            'Link a product',
            style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            'Record this vendor\'s offer for one of your products — the unit '
            'price, quality and delivery time feed the composite score.',
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.lg),
          _productSelector(context),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Unit price',
              prefixIcon: Icon(Icons.sell_outlined),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _quality,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Quality rating (0–5)',
              prefixIcon: Icon(Icons.star_outline_rounded),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _delivery,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Delivery days',
              prefixIcon: Icon(Icons.local_shipping_outlined),
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          AppButton(
            label: 'Link product',
            loading: _busy,
            onPressed: _busy ? null : _submit,
          ),
        ],
      ),
    );
  }
}
