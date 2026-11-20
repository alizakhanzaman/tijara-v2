import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../locator.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_theme.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../../widgets/helpers.dart';
import '../../widgets/motion.dart';
import '../../widgets/ui.dart';
import '../vendors_list_screen.dart' show ScoreBadge;

part 'parts/layout.dart';
part 'parts/sheets.dart';

/// Module 3 — create / view / edit a vendor.
///
/// Create: one form + a pinned "Create vendor". Edit: a summary header
/// (score, status, Recalculate) above **Details · Products** tabs.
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
    if (_loading || _loadError != null) {
      return Scaffold(
        appBar: AppBar(title: Text(_isCreate ? 'New vendor' : 'Vendor')),
        body: _loading
            ? const _VendorSkeleton()
            : ErrorStateView(error: _loadError!, onRetry: _load),
      );
    }
    return _isCreate ? _createView() : _editView();
  }
}
