part of '../onboarding_wizard_screen.dart';

/// Progress indicator + bottom action area for the wizard.
extension _WizardChrome on _OnboardingWizardScreenState {
  static const _contentTitles = [
    'Your storefront',
    'Brand colour',
    'Channels',
    'First product',
  ];

  /// Steps 1–4 show "Step N of 4 · title" with the active segment in
  /// vermillion. Welcome shows an empty bar; Done shows it complete.
  Widget _progressBar(BuildContext context) {
    final isContent =
        _index > 0 && _index < _OnboardingWizardScreenState._lastPage;
    final current = _index == 0
        ? -1
        : _index == _OnboardingWizardScreenState._lastPage
        ? 4
        : _index - 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: StepProgress(
        current: current,
        total: 4,
        title: isContent ? _contentTitles[_index - 1] : null,
        showLabel: isContent,
      ),
    );
  }

  /// One full-width primary button; Back and Skip sit underneath it so no
  /// label is squeezed on a small phone with large text.
  Widget _footer(BuildContext context) {
    final c = context.colors;
    final isContent =
        _index > 0 && _index < _OnboardingWizardScreenState._lastPage;
    final Widget primary = switch (_index) {
      0 => AppButton(
        label: 'Get started',
        icon: Icons.arrow_forward_rounded,
        onPressed: _next,
      ),
      1 => AppButton(
        label: 'Save & continue',
        loading: _savingShop,
        onPressed: _savingShop ? null : _saveShopAndNext,
      ),
      2 => AppButton(
        label: 'Save & continue',
        loading: _savingBrand,
        onPressed: _savingBrand ? null : _saveBrandAndNext,
      ),
      3 => AppButton(label: 'Continue', onPressed: _next),
      4 => AppButton(
        label: 'Add product',
        icon: Icons.add_rounded,
        loading: _savingProduct,
        onPressed: _savingProduct ? null : _saveProductAndNext,
      ),
      _ => AppButton(
        label: 'Go to dashboard',
        icon: Icons.check_rounded,
        onPressed: _finish,
      ),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.lg,
          AppSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            primary,
            if (isContent) ...[
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: 'Back',
                      icon: Icons.arrow_back_rounded,
                      kind: AppButtonKind.ghost,
                      onPressed: _back,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: AppButton(
                      label: 'Skip',
                      kind: AppButtonKind.ghost,
                      onPressed: _next,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
