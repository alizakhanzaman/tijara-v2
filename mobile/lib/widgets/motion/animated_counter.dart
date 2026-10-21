import 'package:flutter/material.dart';

import '../../theme/app_dimens.dart';

/// A number that rolls up from 0 (first render) or from its previous value
/// (on change) to [value], instead of snapping. Used for KPI totals, revenue
/// figures and stock counts.
///
/// [format] turns the intermediate animated number into display text (e.g.
/// `money`, `moneyCompact`, or `(n) => '${n.round()}'`). Honors "reduce motion"
/// by rendering the final value immediately.
class AnimatedCounter extends StatelessWidget {
  const AnimatedCounter({
    super.key,
    required this.value,
    required this.format,
    this.style,
    this.duration,
    this.curve = AppMotion.standard,
    this.textAlign,
  });

  final num value;
  final String Function(num value) format;
  final TextStyle? style;
  final Duration? duration;
  final Curve curve;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      return Text(format(value), style: style, textAlign: textAlign);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value.toDouble()),
      duration: duration ?? AppMotion.slow,
      curve: curve,
      builder: (context, v, _) =>
          Text(format(v), style: style, textAlign: textAlign),
    );
  }
}
