part of '../onboarding_wizard_screen.dart';

/// Channels, first-product and done steps.
extension _WizardStepsMore on _OnboardingWizardScreenState {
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
