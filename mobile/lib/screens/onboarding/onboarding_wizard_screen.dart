import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api_exception.dart';
import '../../core/config.dart';
import '../../locator.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../../widgets/helpers.dart';
import '../../widgets/ui.dart';

/// Guided onboarding for a new retailer. Walks step-by-step through: shop
/// profile + logo → brand accent colour → connecting WhatsApp/Instagram → adding
/// a first product. Purely a UI convenience layer — every step calls the SAME
/// existing endpoints the standalone screens use (shop, retailer/brand, channels,
/// products). Every step is skippable so it never traps the user.
part 'parts/chrome.dart';
part 'parts/steps.dart';
part 'parts/steps_more.dart';
part 'parts/swatch.dart';

class OnboardingWizardScreen extends StatefulWidget {
  const OnboardingWizardScreen({super.key});

  @override
  State<OnboardingWizardScreen> createState() => _OnboardingWizardScreenState();
}

class _OnboardingWizardScreenState extends State<OnboardingWizardScreen> {
  // Pages: 0 welcome · 1 shop · 2 brand · 3 channels · 4 product · 5 done.
  static const _lastPage = 5;
  final _pageCtrl = PageController();
  int _index = 0;

  // Step 1 — shop.
  final _shopName = TextEditingController();
  final _shopDesc = TextEditingController();
  String? _shopLogoPath; // local pick awaiting upload
  String? _shopLogoUrl; // server-side logo (if the shop already has one)
  bool _shopExists = false;
  bool _savingShop = false;

  // Step 2 — brand accent (null = default / no override).
  static const _swatches = <String>[
    '#0C7563',
    '#E9A825',
    '#D32F2F',
    '#1976D2',
    '#7B1FA2',
    '#00897B',
    '#F4511E',
    '#43A047',
    '#5D4037',
    '#0F172A',
    '#C2185B',
    '#FBC02D',
  ];
  String? _accent;
  bool _savingBrand = false;

  // Step 3 — channels.
  List<Map<String, dynamic>> _channels = [];

  // Step 4 — first product.
  final _prodName = TextEditingController();
  final _prodCategory = TextEditingController();
  final _prodSku = TextEditingController();
  final _prodPrice = TextEditingController();
  final _prodStock = TextEditingController(text: '0');
  bool _savingProduct = false;
  bool _productCreated = false;

  @override
  void initState() {
    super.initState();
    _prefill();
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    for (final c in [
      _shopName,
      _shopDesc,
      _prodName,
      _prodCategory,
      _prodSku,
      _prodPrice,
      _prodStock,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Pre-fill from anything already set up (so re-running the guide is safe).
  Future<void> _prefill() async {
    try {
      final s = await shopService.getShop();
      _shopExists = true;
      _shopName.text = (s['shop_name'] as String?) ?? '';
      _shopDesc.text = (s['description'] as String?) ?? '';
      _shopLogoUrl = (s['logo_url'] as String?)?.trim().isNotEmpty == true
          ? s['logo_url'] as String
          : null;
    } on ApiException catch (e) {
      if (e.statusCode != 404) {
        // Non-404 is unexpected but must never block onboarding.
      }
    } catch (_) {}
    try {
      final b = await retailerService.getBranding();
      final hex = (b['brand_accent_color'] as String?)?.trim();
      if (hex != null && hex.isNotEmpty) _accent = hex;
    } catch (_) {}
    await _refreshChannels();
    if (mounted) setState(() {});
  }

  Future<void> _refreshChannels() async {
    try {
      final list = await channelService.list();
      if (mounted) setState(() => _channels = list);
    } catch (_) {}
  }

  // --- navigation ----------------------------------------------------------

  void _goto(int i) {
    final next = i.clamp(0, _lastPage);
    setState(() => _index = next);
    _pageCtrl.animateToPage(
      next,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeInOut,
    );
  }

  void _next() => _goto(_index + 1);
  void _back() => _goto(_index - 1);

  void _finish() => context.go('/dashboard');

  // --- step actions --------------------------------------------------------

  Future<void> _pickShopLogo() async {
    final XFile? file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1200,
      imageQuality: 85,
    );
    if (file == null) return;
    // Edit mode uploads immediately; create mode holds it until the shop exists.
    if (_shopExists) {
      setState(() => _savingShop = true);
      try {
        final s = await shopService.uploadLogo(file.path);
        setState(() => _shopLogoUrl = s['logo_url'] as String?);
      } catch (e) {
        if (mounted) showErrorSnack(context, e);
      } finally {
        if (mounted) setState(() => _savingShop = false);
      }
    } else {
      setState(() => _shopLogoPath = file.path);
    }
  }

  Future<void> _saveShopAndNext() async {
    if (_shopName.text.trim().isEmpty || _shopDesc.text.trim().isEmpty) {
      showErrorSnack(context, 'Add a shop name and a short description first.');
      return;
    }
    setState(() => _savingShop = true);
    try {
      final body = {
        'shop_name': _shopName.text.trim(),
        'description': _shopDesc.text.trim(),
      };
      if (_shopExists) {
        await shopService.updateShop(body);
      } else {
        await shopService.createShop(body);
        _shopExists = true;
        // Upload the logo picked during setup, now that the shop exists.
        if (_shopLogoPath != null) {
          try {
            final s = await shopService.uploadLogo(_shopLogoPath!);
            _shopLogoUrl = s['logo_url'] as String?;
            _shopLogoPath = null;
          } catch (_) {
            if (mounted) {
              showErrorSnack(
                context,
                'Shop saved — the logo didn\'t upload; add it later from Shop setup.',
              );
            }
          }
        }
      }
      _next();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _savingShop = false);
    }
  }

  Future<void> _saveBrandAndNext() async {
    setState(() => _savingBrand = true);
    try {
      await retailerService.updateBranding(
        _accent,
      ); // null clears → default look
      _next();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _savingBrand = false);
    }
  }

  Future<void> _openChannelSetup() async {
    await context.push('/channels');
    await _refreshChannels(); // reflect anything connected while away
  }

  Future<void> _saveProductAndNext() async {
    final price = num.tryParse(_prodPrice.text.trim());
    final stock = int.tryParse(_prodStock.text.trim());
    if (_prodName.text.trim().isEmpty ||
        _prodCategory.text.trim().isEmpty ||
        _prodSku.text.trim().isEmpty ||
        price == null ||
        stock == null) {
      showErrorSnack(
        context,
        'Name, category, SKU, price and stock are required.',
      );
      return;
    }
    setState(() => _savingProduct = true);
    try {
      await productService.createProduct({
        'product_name': _prodName.text.trim(),
        'category': _prodCategory.text.trim(),
        // Keep onboarding light — default the description to the name and use a
        // sensible low-stock threshold; both are editable later on the product.
        'description': _prodName.text.trim(),
        'sku': _prodSku.text.trim(),
        'price': price,
        'stock_quantity': stock,
        'low_stock_threshold': 5,
      });
      _productCreated = true;
      _next();
    } catch (e) {
      if (mounted) showErrorSnack(context, e); // 409 duplicate SKU, etc.
    } finally {
      if (mounted) setState(() => _savingProduct = false);
    }
  }

  // --- build ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Set up your shop'),
        actions: [
          if (_index > 0 && _index < _lastPage)
            OnAppBar(
              child: TextButton(onPressed: _finish, child: const Text('Exit')),
            ),
        ],
      ),
      body: Column(
        children: [
          _progressBar(context),
          Expanded(
            child: PageView(
              controller: _pageCtrl,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _welcomeStep(context),
                _shopStep(context),
                _brandStep(context),
                _channelsStep(context),
                _productStep(context),
                _doneStep(context),
              ],
            ),
          ),
          _footer(context),
        ],
      ),
    );
  }

  /// `setState` for the part-file extensions (setState itself is protected).
  void _set(VoidCallback fn) => setState(fn);
}
