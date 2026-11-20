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
import '../bundles_list/bundles_list_screen.dart' show sourceBadge;

part 'parts/layout.dart';
part 'parts/sections.dart';
part 'parts/sheets.dart';

/// Module 8 — create / view / edit a bundle.
///
/// Summary header (price, items, saving, status) → products → name & price,
/// with Save (and Marketing, for a saved bundle) pinned at the bottom.
/// Logic is here; layout in `parts/`.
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
    final opts = await showModalBottomSheet<MarketingOptions>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const MarketingOptionsSheet(
        title: 'Generate bundle promo',
        campaigns: MarketingOptionsSheet.bundleCampaigns,
        instructionsHint: 'e.g. highlight the savings, festive tone',
      ),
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
    final ready = !_loading && _loadError == null;
    return Scaffold(
      appBar: AppBar(title: _appBarTitle()),
      bottomNavigationBar: ready ? _actionBar() : null,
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
}
