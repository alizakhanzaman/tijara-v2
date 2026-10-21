import 'package:flutter/material.dart';

import '../../theme/app_dimens.dart';

/// Tactile press feedback: a subtle scale-down + opacity dip on pointer-down,
/// with a gentle spring-back on release. Used to wrap buttons, cards and chips.
///
/// It listens to raw pointer events ([Listener]) rather than owning a gesture,
/// so the wrapped child keeps its existing tap/ink handling untouched — this is
/// purely a visual layer over whatever already handles the tap. Honors the
/// platform "reduce motion" setting (renders the child verbatim).
class PressableScale extends StatefulWidget {
  const PressableScale({
    super.key,
    required this.child,
    this.enabled = true,
    this.pressedScale = AppMotion.pressScale,
    this.pressedOpacity = 0.92,
  });

  final Widget child;
  final bool enabled;

  /// Scale at full press (1.0 = none). Cards use a gentler value than buttons.
  final double pressedScale;

  /// Opacity at full press.
  final double pressedOpacity;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale>
    with SingleTickerProviderStateMixin {
  // 0 = at rest, 1 = fully pressed.
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: AppMotion.fast,
    reverseDuration: const Duration(milliseconds: 260),
    value: 0,
  );

  void _down(PointerDownEvent _) =>
      _c.animateTo(1, duration: AppMotion.fast, curve: Curves.easeOut);

  void _up([PointerEvent? _]) =>
      // easeOutBack gives a light overshoot on release — the "spring back".
      _c.animateBack(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutBack,
      );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!widget.enabled || reduceMotion) return widget.child;

    return Listener(
      behavior: HitTestBehavior.deferToChild,
      onPointerDown: _down,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final t = _c.value.clamp(0.0, 1.0);
          final scale = 1 - (1 - widget.pressedScale) * t;
          final opacity = 1 - (1 - widget.pressedOpacity) * t;
          return Opacity(
            opacity: opacity,
            child: Transform.scale(scale: scale, child: child),
          );
        },
        child: widget.child,
      ),
    );
  }
}
