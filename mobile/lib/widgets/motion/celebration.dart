import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import '../../core/haptics.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import 'success_check.dart';

/// Bundled Lottie asset for the order-confirmed celebration. Optional — when it
/// isn't present the celebration gracefully falls back to the drawn
/// [SuccessCheck]. Drop a `.json` here to light up the full animation (see
/// `assets/lottie/README.md`).
const String kOrderConfirmedLottie = 'assets/lottie/order_confirmed.json';

/// Playback is clamped to this so the celebration stays snappy regardless of the
/// asset's natural length. The FULL animation still plays — it's compressed
/// (sped up) into this window, not truncated — so the finale (confetti settle,
/// etc.) is never cut off. Assets shorter than this play at their natural speed.
const Duration kMaxCelebrationPlayback = Duration(milliseconds: 1500);

/// A one-shot celebration overlay for the most rewarding success moment in the
/// app — an order being confirmed. Plays a short Lottie animation once, then
/// fades out on its own.
///
/// Reference integration for `lottie` (the celebration use case). It complements
/// — does not replace — the hand-rolled motion primitives: micro-interactions
/// stay on `PressableScale`/`Entrance`/`SuccessCheck`; this is reserved for the
/// single high-impact "🎉" beat.
///
/// Design-system rules honoured (same as the rest of `widgets/motion/`):
/// * **Reduce-motion is gated here** — under "reduce motion" it degrades to the
///   static [showSuccessCheck] (a still checkmark), since Lottie does not honour
///   the platform setting itself.
/// * **Graceful without the asset** — if `order_confirmed.json` isn't bundled
///   yet, the overlay's `errorBuilder` shows the drawn [SuccessCheck], so the
///   feature works today and upgrades to the full animation the moment the asset
///   is dropped in.
/// * **Transient overlay, not a route transition** — inserted on the root
///   Overlay and auto-removed, so it can't reopen the full-page-fade `saveLayer`
///   perf regression that route transitions must avoid.
void showOrderCelebration(BuildContext context, {String? message}) {
  // A single celebratory haptic paired with the confirmation moment. Fires even
  // under reduce-motion (that setting gates visual animation, not haptics).
  AppHaptics.success();
  final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  // No motion allowed / no overlay host → fall back to the static success check.
  if (reduceMotion || overlay == null) {
    showSuccessCheck(context, message: message);
    return;
  }

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _CelebrationOverlay(
      message: message,
      onDismiss: () {
        if (entry.mounted) entry.remove();
      },
    ),
  );
  overlay.insert(entry);
}

class _CelebrationOverlay extends StatefulWidget {
  const _CelebrationOverlay({this.message, required this.onDismiss});
  final String? message;
  final VoidCallback onDismiss;

  @override
  State<_CelebrationOverlay> createState() => _CelebrationOverlayState();
}

class _CelebrationOverlayState extends State<_CelebrationOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this);
  double _opacity = 1;
  bool _done = false;
  bool _fallbackScheduled = false;
  Timer? _cap;
  Timer? _fallbackTimer;

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) _fadeOut();
    });
    // Backstop only — catch a stuck/never-completing overlay. Derived from the
    // playback cap (+ buffer for the fade) so it sits just past the longest
    // legitimate path; normal dismissal is the AnimationStatus.completed
    // listener above.
    _cap = Timer(
      kMaxCelebrationPlayback + const Duration(milliseconds: 1200),
      _fadeOut,
    );
  }

  /// When the asset is missing the Lottie widget errors during build; schedule a
  /// short, one-time dismiss so the fallback checkmark reads and clears.
  void _scheduleFallbackDismiss() {
    if (_fallbackScheduled) return;
    _fallbackScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fallbackTimer = Timer(const Duration(milliseconds: 1200), _fadeOut);
    });
  }

  void _fadeOut() {
    if (_done) return;
    _done = true;
    _cap?.cancel();
    _fallbackTimer?.cancel();
    if (mounted) setState(() => _opacity = 0);
  }

  @override
  void dispose() {
    _cap?.cancel();
    _fallbackTimer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return IgnorePointer(
      child: Center(
        child: AnimatedOpacity(
          opacity: _opacity,
          duration: AppMotion.base,
          onEnd: () {
            if (_opacity == 0) widget.onDismiss();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: AppSpacing.xl,
            ),
            constraints: const BoxConstraints(minWidth: 160, maxWidth: 280),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: AppRadius.xlAll,
              boxShadow: AppElevation.level3,
              border: Border.all(color: c.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 168,
                  height: 168,
                  child: Lottie.asset(
                    kOrderConfirmedLottie,
                    controller: _c,
                    repeat: false,
                    fit: BoxFit.contain,
                    onLoaded: (composition) {
                      if (!mounted) return;
                      // Compress into the cap (full animation, faster) so it
                      // feels snappy rather than lingering; short assets keep
                      // their natural speed.
                      final natural = composition.duration;
                      _c
                        ..duration = natural < kMaxCelebrationPlayback
                            ? natural
                            : kMaxCelebrationPlayback
                        ..forward();
                    },
                    // No asset bundled yet → degrade to the drawn checkmark.
                    errorBuilder: (_, _, _) {
                      _scheduleFallbackDismiss();
                      return const Center(child: SuccessCheck(size: 72));
                    },
                  ),
                ),
                if (widget.message != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    widget.message!,
                    textAlign: TextAlign.center,
                    style: AppTypography.titleSmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
