import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Plays a short, decaying horizontal shake whenever [trigger] changes value.
///
/// Declarative: keep an `int _shake = 0` in the screen's state and
/// `setState(() => _shake++)` when validation fails; wrap the offending field
/// (or the whole form) in `Shake(trigger: _shake, child: ...)`. Honors
/// "reduce motion" (renders the child still).
class Shake extends StatefulWidget {
  const Shake({
    super.key,
    required this.trigger,
    required this.child,
    this.amplitude = 8,
    this.oscillations = 3,
  });

  final int trigger;
  final Widget child;

  /// Peak horizontal travel in px.
  final double amplitude;

  /// Number of left-right cycles before it settles.
  final int oscillations;

  @override
  State<Shake> createState() => _ShakeState();
}

class _ShakeState extends State<Shake> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
  );

  @override
  void didUpdateWidget(covariant Shake old) {
    super.didUpdateWidget(old);
    if (widget.trigger != old.trigger && widget.trigger != 0) {
      final reduceMotion =
          MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (!reduceMotion) _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = _c.value;
        // Decaying sine: full swing at the start, settles to zero.
        final dx = t == 0
            ? 0.0
            : math.sin(t * math.pi * 2 * widget.oscillations) *
                  widget.amplitude *
                  (1 - t);
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
      child: widget.child,
    );
  }
}
