import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api_exception.dart';
import '../../core/config.dart';
import '../../locator.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../../widgets/helpers.dart';
import '../../widgets/motion.dart';
import '../../widgets/ui.dart';

part 'parts/sections.dart';
part 'parts/skeleton.dart';

class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key});

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  final _shopName = TextEditingController();
  final _description = TextEditingController();

  // Logo comes from the upload flow (image_picker → POST /shop/logo), not a URL.
  String? _logoUrl; // current server-side logo
  String? _pickedLogoPath; // a local pick awaiting upload (create mode)

  bool _loading = true;
  bool _saving = false;
  bool _uploadingLogo = false;
  bool _removingLogo = false;
  bool _exists = false; // false => create mode (no shop yet), true => edit mode
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _shopName.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final shop = await shopService.getShop();
      _shopName.text = (shop['shop_name'] as String?) ?? '';
      _description.text = (shop['description'] as String?) ?? '';
      _logoUrl = shop['logo_url'] as String?;
      setState(() {
        _exists = true;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        // No shop yet -> create mode. Not an error.
        setState(() {
          _exists = false;
          _loading = false;
        });
      } else {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  Future<void> _save() async {
    if (_shopName.text.trim().isEmpty || _description.text.trim().isEmpty) {
      showErrorSnack(context, 'Shop name and description are required');
      return;
    }
    setState(() => _saving = true);
    try {
      final body = <String, dynamic>{
        'shop_name': _shopName.text.trim(),
        'description': _description.text.trim(),
      };
      if (_exists) {
        await shopService.updateShop(body);
        if (mounted) showSuccessCheck(context, message: 'Shop saved');
      } else {
        await shopService.createShop(body);
        // If a logo was picked during setup, upload it now that the shop exists
        // — the SAME flow as edit mode (POST /shop/logo).
        bool logoFailed = false;
        if (_pickedLogoPath != null) {
          try {
            final shop = await shopService.uploadLogo(_pickedLogoPath!);
            _logoUrl = shop['logo_url'] as String?;
            _pickedLogoPath = null;
          } catch (_) {
            logoFailed = true;
          }
        }
        setState(() => _exists = true);
        if (mounted) {
          if (logoFailed) {
            showSuccessSnack(
              context,
              'Shop created — the logo didn\'t upload; add it below.',
            );
          } else {
            showSuccessCheck(context, message: 'Shop created');
          }
        }
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Pick a logo. Edit mode uploads immediately (POST /shop/logo); create mode
  /// holds it locally and uploads it right after the shop is created.
  Future<void> _pickLogo() async {
    final XFile? file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1200,
      imageQuality: 85,
    );
    if (file == null) return;
    if (!_exists) {
      setState(() => _pickedLogoPath = file.path);
      return;
    }
    setState(() => _uploadingLogo = true);
    try {
      final shop = await shopService.uploadLogo(file.path);
      setState(() => _logoUrl = shop['logo_url'] as String?);
      if (mounted) showSuccessSnack(context, 'Logo uploaded');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _uploadingLogo = false);
    }
  }

  /// Remove the logo. Create mode drops the un-uploaded pick; edit mode clears it
  /// server-side via PATCH logo_url: null.
  Future<void> _removeLogo() async {
    if (!_exists) {
      setState(() => _pickedLogoPath = null);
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
        title: const Text('Remove logo?'),
        content: const Text(
          'The shop logo will be cleared. You can upload a new one anytime.',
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
    setState(() => _removingLogo = true);
    try {
      await shopService.updateShop({'logo_url': null});
      setState(() => _logoUrl = null);
      if (mounted) showSuccessSnack(context, 'Logo removed');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _removingLogo = false);
    }
  }

  bool get _hasLogo =>
      _pickedLogoPath != null || (_logoUrl ?? '').trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_exists ? 'Shop profile' : 'Set up your shop'),
      ),
      // Main action pinned at the bottom so it's never below the fold.
      bottomNavigationBar: (_loading || _error != null)
          ? null
          : StickyActionBar(
              primary: AppButton(
                label: _exists ? 'Save changes' : 'Create shop',
                icon: _exists
                    ? Icons.check_rounded
                    : Icons.add_business_outlined,
                loading: _saving,
                onPressed: _saving ? null : _save,
              ),
            ),
      body: _loading
          ? const _ShopSkeleton()
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : ListView(
              padding: AppSpacing.screen,
              children: [
                if (!_exists)
                  const Padding(
                    padding: EdgeInsets.only(bottom: AppSpacing.lg),
                    child: InfoBanner(
                      tone: PillTone.brand,
                      title: 'Set up your storefront',
                      message:
                          'You haven\'t created a shop yet. Fill this in so '
                          'the AI agent can introduce your business to customers.',
                    ),
                  ),
                _shopHeader(context),
                const SectionHeader('Shop details'),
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
                        controller: _description,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          labelText: 'Description',
                          alignLabelWithHint: true,
                          prefixIcon: Icon(Icons.notes_rounded),
                        ),
                      ),
                    ],
                  ),
                ),
                const SectionHeader('Logo'),
                AppCard(child: _logoSection(context)),
                const SizedBox(height: AppSpacing.lg),
              ],
            ),
    );
  }

}
