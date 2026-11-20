part of '../onboarding_wizard_screen.dart';

/// The six step bodies (welcome → shop → brand → channels → product → done).
extension _WizardSteps on _OnboardingWizardScreenState {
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
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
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
        bullet(
          Icons.palette_outlined,
          'Your brand',
          'An accent colour for ads',
        ),
        bullet(Icons.hub_rounded, 'Your channels', 'WhatsApp & Instagram'),
        bullet(
          Icons.inventory_2_outlined,
          'Your first product',
          'Start selling',
        ),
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
                onChanged: (_) => _set(() {}),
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
    Widget broken() =>
        Icon(Icons.broken_image_outlined, color: c.textTertiary, size: 32);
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
                    onTap: () => _set(() => _accent = null),
                  ),
                  for (final hex in _OnboardingWizardScreenState._swatches)
                    _WizardSwatch(
                      color: _parseHex(hex),
                      selected:
                          (_accent ?? '').toLowerCase() == hex.toLowerCase(),
                      onTap: () => _set(() => _accent = hex),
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
              ? const StatusPill(
                  'Connected',
                  tone: PillTone.success,
                  dense: true,
                )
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
      subtitle:
          'Here\'s what you completed. Anything skipped is one tap away in '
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
