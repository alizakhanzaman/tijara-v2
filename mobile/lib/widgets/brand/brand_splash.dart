import 'package:flutter/material.dart';

import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../ui/app_logo.dart';
import 'brand_decor.dart';

/// Branded in-app splash: deep bottle green with the jaali lattice, the logo
/// lockup rising in, a two-line small-caps tagline and a thin bone progress
/// bar (MOYA-style).
///
/// It is shown ONLY while the existing startup work (session restore + theme
/// load) runs. It never adds a delay of its own: the moment that work
/// finishes, the app swaps to the router. The native splash (same green +
/// mark) covers the time before Flutter draws, so the hand-off is seamless.
class BrandSplash extends StatefulWidget {
  const BrandSplash({super.key});

  @override
  State<BrandSplash> createState() => _BrandSplashState();
}

class _BrandSplashState extends State<BrandSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _c.value = 1;
    } else if (!_c.isAnimating && _c.value == 0) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const bone = Color(0xFFF5F0E6);
    final rise = CurvedAnimation(
      parent: _c,
      curve: const Interval(0, 0.55, curve: AppMotion.emphasized),
    );
    return Material(
      color: const Color(0xFF00452F),
      child: JaaliBackground(
        color: const Color(0xFF00452F),
        opacity: 0.07,
        cell: 52,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 36),
            child: Column(
              children: [
                const Spacer(flex: 5),
                // Only the logo animates (a small region — no full-screen
                // opacity layer).
                AnimatedBuilder(
                  animation: rise,
                  builder: (context, child) => Opacity(
                    opacity: rise.value,
                    child: Transform.translate(
                      offset: Offset(0, 18 * (1 - rise.value)),
                      child: child,
                    ),
                  ),
                  child: const AppLogo(
                    size: 84,
                    variant: AppLogoVariant.stacked,
                    onDark: true,
                    showUrdu: true,
                  ),
                ),
                const Spacer(flex: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'YOUR SHOP, SMARTER.\nAPNI DUKAAN, AI KE SAATH.',
                    style: AppTypography.eyebrow(
                      color: bone.withValues(alpha: 0.85),
                      size: 11,
                    ).copyWith(height: 1.8),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                ClipRRect(
                  borderRadius: AppRadius.pillAll,
                  child: AnimatedBuilder(
                    animation: _c,
                    builder: (context, _) => LinearProgressIndicator(
                      minHeight: 3,
                      value: 0.15 + 0.75 * _c.value,
                      color: bone,
                      backgroundColor: bone.withValues(alpha: 0.2),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xxl),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
