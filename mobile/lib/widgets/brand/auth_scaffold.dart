import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../ui/app_logo.dart';
import 'brand_decor.dart';

/// Hero colour for brand surfaces: bottle green in light mode, the deep
/// green-black container in dark mode (so the hero never glares).
Color brandHeroColor(AppColorsX c) => c.isDark ? c.brandSurface : c.brand;

/// The shared shell for login / register / forgot password.
///
/// Top ~32%: a green hero with the jaali lattice, floating circles and a
/// line-art illustration, ending in an awning-scallop edge. Below it, a bone
/// sheet with a Fraunces heading, a small line-art sprig, a muted subtitle and
/// the screen's own form. The whole thing scrolls, so it works with the
/// keyboard open, at 1.3× text and on 360dp phones.
///
/// Purely presentational: screens pass their existing form widgets as
/// [children] and their existing links as [footer].
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.children,
    this.art = BrandArtKind.bagParcel,
    this.onBack,
    this.backTooltip = 'Back',
    this.footer,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;
  final BrandArtKind art;

  /// Shows a round back chip in the hero when set.
  final VoidCallback? onBack;
  final String backTooltip;

  /// Bottom link(s), e.g. "New to Tijara? Create an account".
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hero = brandHeroColor(c);
    final mq = MediaQuery.of(context);
    final heroHeight = (mq.size.height * 0.32).clamp(200.0, 290.0);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        body: PaperGrain(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: heroHeight + mq.padding.top,
                  child: JaaliBackground(
                    color: hero,
                    child: Stack(
                      children: [
                        const Positioned(
                          left: -28,
                          bottom: 30,
                          child: FloatingCircle(size: 96),
                        ),
                        const Positioned(
                          right: 26,
                          top: 70,
                          child: FloatingCircle(size: 46, opacity: 0.1),
                        ),
                        Positioned.fill(
                          top: mq.padding.top,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.lg,
                              AppSpacing.sm,
                              AppSpacing.lg,
                              AppSpacing.md,
                            ),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    if (onBack != null)
                                      _BackChip(
                                        onTap: onBack!,
                                        tooltip: backTooltip,
                                      )
                                    else
                                      const SizedBox(width: 44, height: 44),
                                    const Spacer(),
                                    const AppLogo(
                                      size: 26,
                                      variant: AppLogoVariant.horizontal,
                                      onDark: true,
                                    ),
                                    const Spacer(),
                                    const SizedBox(width: 44),
                                  ],
                                ),
                                Expanded(
                                  child: Center(
                                    child: BrandArt(
                                      art,
                                      height: heroHeight * 0.48,
                                      color: const Color(0xFFF5F0E6),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                AwningEdge(color: hero),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.xl,
                    AppSpacing.lg,
                    AppSpacing.xl,
                    AppSpacing.xl,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Text(
                                  title,
                                  style: AppTypography.display(
                                    30,
                                    color: c.isDark ? c.textPrimary : c.brand,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              BrandArt(BrandArtKind.sprig, height: 34),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            subtitle,
                            style: AppTypography.bodyMedium.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xl),
                          ...children,
                          if (footer != null) ...[
                            const SizedBox(height: AppSpacing.xl),
                            footer!,
                          ],
                          SizedBox(height: mq.padding.bottom),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Round, soft back chip (the plant reference) — reads as touchable without
/// a heavy app bar. ≥ 44dp target.
class _BackChip extends StatelessWidget {
  const _BackChip({required this.onTap, required this.tooltip});
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: const Color(0xFFF5F0E6).withValues(alpha: 0.16),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: const SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 18,
              color: Color(0xFFF5F0E6),
            ),
          ),
        ),
      ),
    );
  }
}

/// A trailing tick that appears once an email field looks valid (the plant
/// reference's inline validation tick). Visual only — the form's own
/// validator still decides.
class EmailValidTick extends StatelessWidget {
  const EmailValidTick({super.key, required this.controller});
  final TextEditingController controller;

  static final _pattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, v, _) => AnimatedSwitcher(
        duration: (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
            ? Duration.zero
            : AppMotion.base,
        child: _pattern.hasMatch(v.text.trim())
            ? Icon(
                Icons.check_rounded,
                key: const ValueKey('ok'),
                color: context.colors.success,
              )
            : const SizedBox(key: ValueKey('no'), width: 0),
      ),
    );
  }
}
