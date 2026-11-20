import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/brand.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

/// First screen for logged-out users (presentational only): a full-bleed green
/// hero with the jaali lattice and the shopfront illustration, ending in an
/// awning edge, then a Fraunces headline with a Roman-Urdu sub-line, a big
/// "Sign in" pill (→ the existing /login) and a "Create an account" link
/// (→ the existing /register). No auth logic lives here.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hero = brandHeroColor(c);
    final mq = MediaQuery.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        body: PaperGrain(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: 300 + mq.padding.top,
                          ),
                          child: JaaliBackground(
                            color: hero,
                            child: Stack(
                              children: [
                                const Positioned(
                                  left: -36,
                                  top: 150,
                                  child: FloatingCircle(size: 120),
                                ),
                                const Positioned(
                                  right: 30,
                                  top: 96,
                                  child: FloatingCircle(size: 54, opacity: 0.1),
                                ),
                                const Positioned(
                                  right: -20,
                                  bottom: 40,
                                  child: FloatingCircle(size: 70),
                                ),
                                Positioned.fill(
                                  top: mq.padding.top + AppSpacing.xl,
                                  child: Column(
                                    children: [
                                      const AppLogo(
                                        size: 34,
                                        variant: AppLogoVariant.horizontal,
                                        onDark: true,
                                      ),
                                      Expanded(
                                        child: Padding(
                                          padding: const EdgeInsets.all(
                                            AppSpacing.xl,
                                          ),
                                          child: Entrance(
                                            index: 0,
                                            child: BrandArt(
                                              BrandArtKind.shopfront,
                                              color: const Color(0xFFF5F0E6),
                                              semanticLabel:
                                                  'Illustration of a shopfront',
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      AwningEdge(color: hero, height: 16),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          AppSpacing.xl,
                          AppSpacing.lg,
                          AppSpacing.xl,
                          AppSpacing.xl + mq.padding.bottom,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'WELCOME TO TIJARA',
                              style: AppTypography.eyebrow(color: c.brand),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              'Your shop, smarter.',
                              style: AppTypography.display(
                                36,
                                color: c.textPrimary,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              'Apni dukaan, AI ke saath',
                              style: AppTypography.bodyLarge.copyWith(
                                color: c.textSecondary,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              'Orders from WhatsApp & Instagram, stock, marketing '
                              'and forecasts in one place.',
                              style: AppTypography.bodyMedium.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.xl),
                            AppButton(
                              label: 'Sign in',
                              icon: Icons.arrow_forward_rounded,
                              onPressed: () => context.go('/login'),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Center(
                              child: TextButton(
                                onPressed: () => context.go('/register'),
                                child: const Text('Create an account'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
