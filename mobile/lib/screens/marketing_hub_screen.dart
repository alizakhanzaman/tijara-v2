import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/ui.dart';

/// Module 7 — the "AI Marketing Hub". Pick a product + campaign type + what to
/// generate (caption / image / both), optionally add creative direction, and
/// submit. Generation is synchronous on the backend, so we just show a loading
/// state and then open the generated content (no polling).
class MarketingHubScreen extends StatefulWidget {
  const MarketingHubScreen({super.key, this.initialProductId});

  /// When opened from a product's detail screen, preselect that product.
  final String? initialProductId;

  @override
  State<MarketingHubScreen> createState() => _MarketingHubScreenState();
}

/// Campaign presets. `value` is what we send as `campaign_type`; the backend
/// treats it as free-form (and buckets sale/launch/festive/general sensibly).
class _Campaign {
  const _Campaign(this.label, this.value, this.icon);
  final String label;
  final String value;
  final IconData icon;
}

const _campaigns = [
  _Campaign('Sale / Discount', 'sale', Icons.sell_outlined),
  _Campaign('New Launch', 'launch', Icons.rocket_launch_outlined),
  _Campaign('Festive / Eid', 'festive', Icons.celebration_outlined),
  _Campaign('General', 'general', Icons.campaign_outlined),
  _Campaign('Custom…', '', Icons.edit_outlined),
];

class _MarketingHubScreenState extends State<MarketingHubScreen> {
  final _instructions = TextEditingController();
  final _customCampaign = TextEditingController();

  List<Map<String, dynamic>> _products = [];
  bool _loadingProducts = true;
  Object? _loadError;

  String? _productId;
  int _campaignIndex = 0;
  String _contentType = 'BOTH';
  int _numVariations = 3;
  bool _submitting = false;

  bool get _isCustom => _campaigns[_campaignIndex].value.isEmpty;

  @override
  void initState() {
    super.initState();
    _productId = widget.initialProductId;
    _loadProducts();
  }

  @override
  void dispose() {
    _instructions.dispose();
    _customCampaign.dispose();
    super.dispose();
  }

  Future<void> _loadProducts() async {
    setState(() {
      _loadingProducts = true;
      _loadError = null;
    });
    try {
      final products = await productService.listProducts();
      setState(() {
        _products = products;
        // Keep a valid selection: the preselected id if present, else the first.
        final ids = products.map((p) => p['product_id'].toString()).toSet();
        if (_productId == null || !ids.contains(_productId)) {
          _productId = products.isNotEmpty
              ? products.first['product_id'].toString()
              : null;
        }
        _loadingProducts = false;
      });
    } catch (e) {
      setState(() {
        _loadError = e;
        _loadingProducts = false;
      });
    }
  }

  Future<void> _submit() async {
    if (_productId == null) {
      showErrorSnack(context, 'Select a product first');
      return;
    }
    final campaign = _isCustom
        ? _customCampaign.text.trim()
        : _campaigns[_campaignIndex].value;
    if (campaign.isEmpty) {
      showErrorSnack(context, 'Enter a campaign type');
      return;
    }

    setState(() => _submitting = true);
    try {
      final result = await marketingService.createRequest(
        productId: _productId!,
        campaignType: campaign,
        contentType: _contentType,
        additionalInstructions: _instructions.text.trim(),
        numVariations: _numVariations,
      );
      final content = result['content'] as Map?;
      final contentId = content?['content_id']?.toString();
      if (!mounted) return;
      if (contentId != null) {
        // Replace the hub with the result so "back" returns to where the user
        // came from (product detail or the history list), not the empty form.
        context.pushReplacement('/marketing/content/$contentId');
      } else {
        showSuccessSnack(context, 'Request completed');
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _submitting = false);
        showErrorSnack(context, e); // request is marked FAILED server-side
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AI Marketing Hub')),
      body: _loadingProducts
          ? const _HubSkeleton()
          : _loadError != null
          ? ErrorStateView(error: _loadError!, onRetry: _loadProducts)
          : _products.isEmpty
          ? EmptyState(
              icon: Icons.auto_awesome_outlined,
              title: 'Add a product first',
              message:
                  'Marketing content is generated for a specific product. '
                  'Add one, then come back to create captions and images.',
              actionLabel: 'Go to products',
              onAction: () => context.push('/products'),
            )
          : Stack(
              children: [
                _form(context),
                if (_submitting) _generatingOverlay(context),
              ],
            ),
    );
  }

  Widget _form(BuildContext context) {
    final c = context.colors;
    return ListView(
      padding: AppSpacing.screen,
      children: [
        _label('Product'),
        DropdownButtonFormField<String>(
          initialValue: _productId,
          isExpanded: true,
          borderRadius: AppRadius.mdAll,
          decoration: const InputDecoration(),
          items: _products
              .map(
                (p) => DropdownMenuItem(
                  value: p['product_id'].toString(),
                  child: Text(
                    p['product_name']?.toString() ?? '—',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: _submitting ? null : (v) => setState(() => _productId = v),
        ),
        const SizedBox(height: AppSpacing.xl),
        _label('Campaign type'),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (var i = 0; i < _campaigns.length; i++)
              _SelectChip(
                icon: _campaigns[i].icon,
                label: _campaigns[i].label,
                selected: _campaignIndex == i,
                onTap: _submitting
                    ? null
                    : () => setState(() => _campaignIndex = i),
              ),
          ],
        ),
        if (_isCustom)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: TextField(
              controller: _customCampaign,
              enabled: !_submitting,
              decoration: const InputDecoration(
                labelText: 'Custom campaign type',
                hintText: 'e.g. Ramadan clearance, weekend special',
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.xl),
        _label('Generate'),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: 'CAPTION',
              label: Text('Caption'),
              icon: Icon(Icons.text_fields_rounded, size: 18),
            ),
            ButtonSegment(
              value: 'IMAGE',
              label: Text('Image'),
              icon: Icon(Icons.image_outlined, size: 18),
            ),
            ButtonSegment(
              value: 'BOTH',
              label: Text('Both'),
              icon: Icon(Icons.auto_awesome_rounded, size: 18),
            ),
          ],
          selected: {_contentType},
          onSelectionChanged: _submitting
              ? null
              : (s) => setState(() => _contentType = s.first),
        ),
        const SizedBox(height: AppSpacing.xl),
        Row(
          children: [
            _label('Variations'),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: c.brandSurface,
                borderRadius: AppRadius.smAll,
              ),
              child: Text(
                '$_numVariations',
                style: AppTypography.labelMedium.copyWith(
                  color: c.onBrandSurface,
                ),
              ),
            ),
          ],
        ),
        Slider(
          value: _numVariations.toDouble(),
          min: 1,
          max: 5,
          divisions: 4,
          label: '$_numVariations',
          onChanged: _submitting
              ? null
              : (v) => setState(() => _numVariations = v.round()),
        ),
        const SizedBox(height: AppSpacing.sm),
        _label('Creative direction (optional)'),
        TextField(
          controller: _instructions,
          enabled: !_submitting,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'e.g. friendly tone, mention free home delivery',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        // The one key action on this screen — the amber accent moment.
        AppButton(
          label: 'Generate content',
          icon: Icons.auto_awesome_rounded,
          kind: AppButtonKind.accent,
          onPressed: _submitting ? null : _submit,
        ),
        const SizedBox(height: AppSpacing.lg),
      ],
    );
  }

  Widget _generatingOverlay(BuildContext context) {
    final c = context.colors;
    return Positioned.fill(
      child: ColoredBox(
        color: c.shadow.withValues(alpha: 0.45),
        child: Center(
          child: Container(
            margin: const EdgeInsets.all(AppSpacing.xl),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: AppSpacing.xl,
            ),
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
                  'Generating content…',
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'The AI is writing captions and designing your image.',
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

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Text(
      text,
      style: AppTypography.titleSmall.copyWith(
        color: context.colors.textPrimary,
      ),
    ),
  );
}

/// A selectable chip with an icon (used for campaign presets).
class _SelectChip extends StatelessWidget {
  const _SelectChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: AppMotion.fast,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: selected ? c.brandSurface : c.surface,
          borderRadius: AppRadius.pillAll,
          border: Border.all(color: selected ? c.brand : c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? c.onBrandSurface : c.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: AppTypography.labelMedium.copyWith(
                color: selected ? c.onBrandSurface : c.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HubSkeleton extends StatelessWidget {
  const _HubSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: const [
        Skeleton(width: 80, height: 14),
        SizedBox(height: 10),
        Skeleton(height: 48, radius: 12),
        SizedBox(height: AppSpacing.xl),
        Skeleton(width: 110, height: 14),
        SizedBox(height: 10),
        Skeleton(height: 40, radius: 999),
        SizedBox(height: AppSpacing.xl),
        Skeleton(height: 48, radius: 12),
        SizedBox(height: AppSpacing.xl),
        Skeleton(height: 90, radius: 12),
      ],
    );
  }
}
