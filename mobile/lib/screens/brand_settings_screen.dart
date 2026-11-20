import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/config.dart';
import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

/// Module 7 — retailer branding applied automatically to generated marketing
/// images: an accent colour (overrides the StyleTemplate palette's accent/CTA)
/// and a logo (overlaid in a consistent corner). Both optional — with neither
/// set, image generation uses the default StyleTemplate look exactly as before.
class BrandSettingsScreen extends StatefulWidget {
  const BrandSettingsScreen({super.key});

  @override
  State<BrandSettingsScreen> createState() => _BrandSettingsScreenState();
}

class _BrandSettingsScreenState extends State<BrandSettingsScreen> {
  // A curated set of ad-friendly accent colours (first entry = "Default/Auto",
  // i.e. no override → use the style palette). The retailer can also type a hex.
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
  static final _hexRe = RegExp(r'^#([0-9a-fA-F]{6})$');

  final _hexCtrl = TextEditingController();

  bool _loading = true;
  bool _savingColor = false;
  bool _uploadingLogo = false;
  bool _removingLogo = false;
  Object? _error;

  String? _accent; // selected hex, or null = default (no override)
  String? _logoUrl;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final b = await retailerService.getBranding();
      setState(() {
        _accent =
            (b['brand_accent_color'] as String?)?.trim().isNotEmpty == true
            ? (b['brand_accent_color'] as String)
            : null;
        _logoUrl = (b['brand_logo_url'] as String?)?.trim().isNotEmpty == true
            ? (b['brand_logo_url'] as String)
            : null;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Color? _parse(String? hex) {
    if (hex == null || !_hexRe.hasMatch(hex)) return null;
    return Color(int.parse('FF${hex.substring(1)}', radix: 16));
  }

  Future<void> _saveColor() async {
    // If the custom field holds a valid hex, prefer it.
    final custom = _hexCtrl.text.trim();
    String? value = _accent;
    if (custom.isNotEmpty) {
      if (!_hexRe.hasMatch(custom)) {
        showErrorSnack(context, 'Enter a valid hex colour like #0C7563');
        return;
      }
      value = custom;
    }
    setState(() => _savingColor = true);
    try {
      await retailerService.updateBranding(value);
      setState(() => _accent = value);
      if (mounted) showSuccessCheck(context, message: 'Accent colour saved');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _savingColor = false);
    }
  }

  Future<void> _pickLogo() async {
    final XFile? file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      imageQuality: 90,
    );
    if (file == null) return;
    setState(() => _uploadingLogo = true);
    try {
      final b = await retailerService.uploadBrandLogo(file.path);
      setState(() => _logoUrl = b['brand_logo_url'] as String?);
      if (mounted) showSuccessSnack(context, 'Logo uploaded');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _uploadingLogo = false);
    }
  }

  Future<void> _removeLogo() async {
    setState(() => _removingLogo = true);
    try {
      await retailerService.removeBrandLogo();
      setState(() => _logoUrl = null);
      if (mounted) showSuccessSnack(context, 'Logo removed');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _removingLogo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Brand settings')),
      body: _loading
          ? const _BrandSkeleton()
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : ListView(
              padding: AppSpacing.screen,
              children: [
                const InfoBanner(
                  tone: PillTone.info,
                  message:
                      'Your accent colour and logo are applied automatically to '
                      'AI-generated marketing images. Leave them unset to use the '
                      'default design styles.',
                ),
                const SizedBox(height: AppSpacing.lg),
                const SectionHeader('Accent colour'),
                _accentCard(context),
                const SectionHeader('Logo'),
                _logoCard(context),
                const SizedBox(height: AppSpacing.lg),
              ],
            ),
    );
  }

  Widget _accentCard(BuildContext context) {
    final c = context.colors;
    final selected = _hexCtrl.text.trim().isNotEmpty
        ? _hexCtrl.text.trim()
        : _accent;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Used as the primary highlight on badges, the price tag and the '
            'call-to-action of generated ads.',
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.md,
            children: [
              // "Default" = null (no override).
              _Swatch(
                color: null,
                selected: selected == null,
                onTap: () {
                  setState(() {
                    _accent = null;
                    _hexCtrl.clear();
                  });
                },
              ),
              for (final hex in _swatches)
                _Swatch(
                  color: _parse(hex),
                  selected: (selected ?? '').toLowerCase() == hex.toLowerCase(),
                  onTap: () {
                    setState(() {
                      _accent = hex;
                      _hexCtrl.clear();
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, size: 14, color: c.textTertiary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Styles your AI-generated marketing images (badges, price tag, '
                  'buttons) — it doesn\'t change the app\'s own colours.',
                  style: AppTypography.labelSmall.copyWith(
                    color: c.textTertiary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _hexCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Custom hex (e.g. #0C7563)',
              prefixIcon: const Icon(Icons.tag_rounded),
              suffixIcon: _parse(_hexCtrl.text.trim()) != null
                  ? Padding(
                      padding: const EdgeInsets.all(12),
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: _parse(_hexCtrl.text.trim()),
                          shape: BoxShape.circle,
                          border: Border.all(color: c.border),
                        ),
                      ),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: 'Save accent colour',
            icon: Icons.check_rounded,
            loading: _savingColor,
            onPressed: _savingColor ? null : _saveColor,
          ),
        ],
      ),
    );
  }

  Widget _logoCard(BuildContext context) {
    final c = context.colors;
    final url = _logoUrl?.trim() ?? '';
    final hasLogo = url.isNotEmpty;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Overlaid in a consistent corner of every generated marketing image, '
            'at a subtle size.',
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          ClipRRect(
            borderRadius: AppRadius.mdAll,
            child: Container(
              height: 140,
              width: double.infinity,
              color: c.surfaceMuted,
              child: hasLogo
                  ? Image.network(
                      AppConfig.absoluteUrl(url),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Center(
                        child: Icon(
                          Icons.broken_image_outlined,
                          color: c.textTertiary,
                          size: 36,
                        ),
                      ),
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
                            'No logo yet',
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
          if (hasLogo)
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: _uploadingLogo ? 'Uploading…' : 'Replace logo',
                    icon: Icons.photo_camera_outlined,
                    kind: AppButtonKind.secondary,
                    loading: _uploadingLogo,
                    onPressed: (_uploadingLogo || _removingLogo)
                        ? null
                        : _pickLogo,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                _removingLogo
                    ? const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                        ),
                        child: SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : TextButton.icon(
                        onPressed: _uploadingLogo ? null : _removeLogo,
                        style: TextButton.styleFrom(foregroundColor: c.danger),
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                        ),
                        label: const Text('Remove'),
                      ),
              ],
            )
          else
            AppButton(
              label: 'Upload logo',
              icon: Icons.photo_camera_outlined,
              kind: AppButtonKind.secondary,
              loading: _uploadingLogo,
              onPressed: _uploadingLogo ? null : _pickLogo,
            ),
        ],
      ),
    );
  }
}

/// A circular colour swatch; the null color renders an "Auto/Default" chip.
class _Swatch extends StatelessWidget {
  const _Swatch({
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

class _BrandSkeleton extends StatelessWidget {
  const _BrandSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: const [
        Skeleton(height: 60, radius: 12),
        SizedBox(height: AppSpacing.xl),
        Skeleton(width: 140, height: 14),
        SizedBox(height: AppSpacing.md),
        Skeleton(height: 200, radius: 16),
        SizedBox(height: AppSpacing.xl),
        Skeleton(width: 100, height: 14),
        SizedBox(height: AppSpacing.md),
        Skeleton(height: 220, radius: 16),
      ],
    );
  }
}
