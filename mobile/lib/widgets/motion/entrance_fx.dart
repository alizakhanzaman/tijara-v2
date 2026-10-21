import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../theme/app_dimens.dart';

/// A `flutter_animate` implementation of [Entrance] — a one-shot fade + rise,
/// staggered by [index] so a grid/list reveals in sequence.
///
/// This is the **reference integration** for adopting `flutter_animate` in the
/// app (first used by the dashboard KPI grid). It deliberately keeps the exact
/// same call-site API and visual result as the hand-rolled [Entrance] widget,
/// so screens can migrate one wrapper at a time (`Entrance(` → `EntranceFx(`)
/// and be A/B-compared in profile mode.
///
/// Design-system rules honoured:
/// * **Timing comes from [AppMotion] tokens** ([AppMotion.medium] duration,
///   [AppMotion.standard] curve, [AppMotion.listStagger] step) — never a
///   `flutter_animate` global default — so all motion stays on one clock.
/// * **Reduce-motion is gated here**, because `flutter_animate` does not honour
///   the platform setting itself: when animations are disabled the child is
///   returned verbatim (no `.animate()` wrapper, no controller), matching every
///   other primitive in `widgets/motion/`.
///
/// Move (pixel translation) is used rather than slide (fractional) so the 14px
/// rise is identical to [Entrance] regardless of card height.
class EntranceFx extends StatelessWidget {
  const EntranceFx({
    super.key,
    required this.index,
    required this.child,
    this.offsetY = 14,
    this.duration,
    this.maxStaggered = 12,
  });

  final int index;
  final Widget child;

  /// Vertical travel (px) the item rises through as it fades in.
  final double offsetY;

  final Duration? duration;

  /// Items past this index start immediately (delay is clamped), so a long
  /// list never feels slow — same policy as [Entrance].
  final int maxStaggered;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) return child;

    final steps = index.clamp(0, maxStaggered);
    final d = duration ?? AppMotion.medium;

    return child
        .animate(delay: AppMotion.listStagger * steps)
        .fadeIn(duration: d, curve: AppMotion.standard)
        .move(
          begin: Offset(0, offsetY),
          end: Offset.zero,
          duration: d,
          curve: AppMotion.standard,
        );
  }
}
