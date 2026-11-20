import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api_exception.dart';
import '../core/config.dart';
import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/ui.dart';

/// Guided onboarding for a new retailer. Walks step-by-step through: shop
/// profile + logo → brand accent colour → connecting WhatsApp/Instagram → adding
/// a first product. Purely a UI convenience layer — every step calls the SAME
/// existing endpoints the standalone screens use (shop, retailer/brand, channels,
/// products). Every step is skippable so it never traps the user.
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
      await retailerService.updateBranding(_accent); // null clears → default look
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
      showErrorSnack(context, 'Name, category, SKU, price and stock are required.');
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
              child: TextButton(
                onPressed: _finish,
                child: const Text('Exit'),
              ),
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

  /// A 4-segment bar over the content steps (1–4). Full on the welcome/done frames.
  Widget _progressBar(BuildContext context) {
    final c = context.colors;
    final done = _index == _lastPage
        ? 4
        : (_index).clamp(0, 4); // steps 1..4 map to 1..4 filled
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          for (var i = 0; i < 4; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                height: 5,
                decoration: BoxDecoration(
                  color: i < done ? c.brand : c.border,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _footer(BuildContext context) {
    final children = <Widget>[];
    // Back (content steps only).
    if (_index > 0 && _index < _lastPage) {
      children.add(
        Expanded(
          child: AppButton(
            label: 'Back',
            kind: AppButtonKind.ghost,
            onPressed: _back,
          ),
        ),
      );
      children.add(const SizedBox(width: AppSpacing.sm));
    }
    // Primary + optional Skip depend on the page.
    switch (_index) {
      case 0:
        children.add(
          Expanded(
            flex: 2,
            child: AppButton(
              label: 'Get started',
              icon: Icons.arrow_forward_rounded,
              onPressed: _next,
            ),
          ),
        );
      case 1:
        children.add(_skip());
        children.add(const SizedBox(width: AppSpacing.sm));
        children.add(
          Expanded(
            flex: 2,
            child: AppButton(
              label: 'Save & continue',
              loading: _savingShop,
              onPressed: _savingShop ? null : _saveShopAndNext,
            ),
          ),
        );
      case 2:
        children.add(_skip());
        children.add(const SizedBox(width: AppSpacing.sm));
        children.add(
          Expanded(
            flex: 2,
            child: AppButton(
              label: 'Save & continue',
              loading: _savingBrand,
              onPressed: _savingBrand ? null : _saveBrandAndNext,
            ),
          ),
        );
      case 3:
        children.add(_skip());
        children.add(const SizedBox(width: AppSpacing.sm));
        children.add(
          Expanded(
            flex: 2,
            child: AppButton(label: 'Continue', onPressed: _next),
          ),
        );
      case 4:
        children.add(_skip());
        children.add(const SizedBox(width: AppSpacing.sm));
        children.add(
          Expanded(
            flex: 2,
            child: AppButton(
              label: 'Add product',
              icon: Icons.add_rounded,
              loading: _savingProduct,
              onPressed: _savingProduct ? null : _saveProductAndNext,
            ),
          ),
        );
      case _lastPage:
        children.add(
          Expanded(
            child: AppButton(
              label: 'Go to dashboard',
              icon: Icons.check_rounded,
              onPressed: _finish,
            ),
          ),
        );
    }
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.md,
        ),
        child: Row(children: children),
      ),
    );
  }

  Widget _skip() => Expanded(
    child: AppButton(
      label: 'Skip',
      kind: AppButtonKind.secondary,
      onPressed: _next,
    ),
  );

  // --- step bodies ---------------------------------------------------------

  Widget _stepScaffold({
    required IconData icon,
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) {
    final c = context.colors;
    return SingleChildScrollView(
      padding: AppSpacing.screen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: c.brandSurface,
              borderRadius: AppRadius.lgAll,
            ),
            child: Icon(icon, color: c.brand, size: 28),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            title,
            style: AppTypography.headlineMedium.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: AppTypography.bodyMedium.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.lg),
          ...children,
          const SizedBox(height: AppSpacing.lg),
        ],
      ),
    );
  }

  Widget _welcomeStep(BuildContext context) {
    final c = context.colors;
    Widget bullet(IconData i, String t, String s) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: c.brandSurface,
              borderRadius: AppRadius.mdAll,
            ),
            child: Icon(i, color: c.brand, size: 20),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t,
                  style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
                ),
                Text(
                  s,
                  style: AppTypography.bodySmall.copyWith(
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return _stepScaffold(
      icon: Icons.rocket_launch_rounded,
      title: 'Welcome to Tijara 👋',
      subtitle:
          'Four quick steps to get your shop ready for AI-powered selling. '
          'You can skip any step and finish it later.',
      children: [
        bullet(Icons.storefront_rounded, 'Your storefront', 'Name + logo'),
        bullet(Icons.palette_outlined, 'Your brand', 'An accent colour for ads'),
        bullet(Icons.hub_rounded, 'Your channels', 'WhatsApp & Instagram'),
        bullet(Icons.inventory_2_outlined, 'Your first product', 'Start selling'),
      ],
    );
  }

  Widget _shopStep(BuildContext context) {
    return _stepScaffold(
      icon: Icons.storefront_rounded,
      title: 'Your storefront',
      subtitle:
          'This is how the AI agent introduces your business to customers.',
      children: [
        AppCard(
          child: Column(
            children: [
              TextField(
                controller: _shopName,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Shop name',
                  prefixIcon: Icon(Icons.storefront_outlined),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _shopDesc,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Short description',
                  alignLabelWithHint: true,
                  prefixIcon: Icon(Icons.notes_rounded),
                ),
              ),
            ],
          ),
        ),
        const SectionHeader('Logo (optional)'),
        AppCard(child: _logoPicker(context)),
      ],
    );
  }

  Widget _logoPicker(BuildContext context) {
    final c = context.colors;
    final hasPick = _shopLogoPath != null;
    final hasUrl = (_shopLogoUrl ?? '').trim().isNotEmpty;
    final has = hasPick || hasUrl;
    Widget broken() => Icon(
      Icons.broken_image_outlined,
      color: c.textTertiary,
      size: 32,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: AppRadius.mdAll,
          child: Container(
            height: has ? 130 : 96,
            width: double.infinity,
            color: c.surfaceMuted,
            child: hasPick
                ? Image.file(
                    File(_shopLogoPath!),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => Center(child: broken()),
                  )
                : hasUrl
                ? Image.network(
                    AppConfig.absoluteUrl(_shopLogoUrl!),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => Center(child: broken()),
                  )
                : Center(
                    child: Text(
                      'No logo yet',
                      style: AppTypography.bodySmall.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                  ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: has ? 'Replace logo' : 'Upload logo',
          icon: Icons.photo_camera_outlined,
          kind: AppButtonKind.secondary,
          loading: _savingShop && _shopExists,
          onPressed: _pickShopLogo,
        ),
      ],
    );
  }

  Widget _brandStep(BuildContext context) {
    final c = context.colors;
    return _stepScaffold(
      icon: Icons.palette_outlined,
      title: 'Your brand colour',
      subtitle:
          'Used as the highlight on AI-generated marketing images (badges, price '
          'tag, buttons). It doesn\'t change the app\'s own colours.',
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pick an accent, or keep the default design styles.',
                style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.md,
                children: [
                  _WizardSwatch(
                    color: null,
                    selected: _accent == null,
                    onTap: () => setState(() => _accent = null),
                  ),
                  for (final hex in _swatches)
                    _WizardSwatch(
                      color: _parseHex(hex),
                      selected: (_accent ?? '').toLowerCase() == hex.toLowerCase(),
                      onTap: () => setState(() => _accent = hex),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _channelsStep(BuildContext context) {
    return _stepScaffold(
      icon: Icons.hub_rounded,
      title: 'Connect your channels',
      subtitle:
          'Link WhatsApp and/or Instagram so the AI agent can chat with customers '
          'and take orders. You can do this later from More → Connect channels.',
      children: [
        _channelRow(context, 'WHATSAPP', 'WhatsApp', Icons.chat_rounded),
        const SizedBox(height: AppSpacing.sm),
        _channelRow(
          context,
          'INSTAGRAM',
          'Instagram',
          Icons.camera_alt_rounded,
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          label: 'Open channel setup',
          icon: Icons.open_in_new_rounded,
          kind: AppButtonKind.secondary,
          onPressed: _openChannelSetup,
        ),
      ],
    );
  }

  Widget _channelRow(
    BuildContext context,
    String platform,
    String label,
    IconData icon,
  ) {
    final c = context.colors;
    final connected = _channels.any(
      (ch) =>
          (ch['platform']?.toString().toUpperCase() == platform) &&
          ch['is_connected'] == true,
    );
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: c.brandSurface,
              borderRadius: AppRadius.mdAll,
            ),
            child: Icon(icon, color: c.brand, size: 20),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              label,
              style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
            ),
          ),
          connected
              ? const StatusPill('Connected', tone: PillTone.success, dense: true)
              : const StatusPill(
                  'Not connected',
                  tone: PillTone.neutral,
                  dense: true,
                ),
        ],
      ),
    );
  }

  Widget _productStep(BuildContext context) {
    return _stepScaffold(
      icon: Icons.inventory_2_outlined,
      title: 'Add your first product',
      subtitle:
          'Add one item to get started — you can add more, photos and variants '
          'anytime from the Catalog.',
      children: [
        AppCard(
          child: Column(
            children: [
              TextField(
                controller: _prodName,
                decoration: const InputDecoration(labelText: 'Product name'),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _prodCategory,
                decoration: const InputDecoration(
                  labelText: 'Category (e.g. Grocery, Apparel)',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _prodSku,
                decoration: const InputDecoration(labelText: 'SKU / code'),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _prodPrice,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(labelText: 'Price'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: TextField(
                      controller: _prodStock,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Opening stock',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _doneStep(BuildContext context) {
    final c = context.colors;
    Widget row(bool ok, String label) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
            color: ok ? c.success : c.textTertiary,
            size: 20,
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            label,
            style: AppTypography.bodyMedium.copyWith(
              color: ok ? c.textPrimary : c.textSecondary,
            ),
          ),
        ],
      ),
    );
    return _stepScaffold(
      icon: Icons.celebration_rounded,
      title: 'You\'re all set! 🎉',
      subtitle: 'Here\'s what you completed. Anything skipped is one tap away in '
          'More.',
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              row(_shopExists, 'Shop profile created'),
              row(
                (_shopLogoUrl ?? '').isNotEmpty || _shopLogoPath != null,
                'Shop logo uploaded',
              ),
              row(_accent != null, 'Brand accent colour set'),
              row(
                _channels.any((ch) => ch['is_connected'] == true),
                'Messaging channel connected',
              ),
              row(_productCreated, 'First product added'),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const InfoBanner(
          tone: PillTone.brand,
          message:
              'Tip: connect a channel and the AI agent starts taking orders from '
              'your customers automatically.',
        ),
      ],
    );
  }

  static final _hexRe = RegExp(r'^#([0-9a-fA-F]{6})$');
  Color? _parseHex(String hex) {
    if (!_hexRe.hasMatch(hex)) return null;
    return Color(int.parse('FF${hex.substring(1)}', radix: 16));
  }
}

/// Circular accent swatch; the null colour renders an "Auto/Default" chip.
class _WizardSwatch extends StatelessWidget {
  const _WizardSwatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final Color? color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: color ?? c.surfaceMuted,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? c.brand : c.border,
            width: selected ? 3 : 1,
          ),
        ),
        alignment: Alignment.center,
        child: color == null
            ? Text(
                'Auto',
                style: AppTypography.labelSmall.copyWith(
                  color: c.textSecondary,
                  fontSize: 10,
                ),
              )
            : selected
            ? Icon(
                Icons.check_rounded,
                color: AppColorsX.onColor(color!),
                size: 22,
              )
            : null,
      ),
    );
  }
}
