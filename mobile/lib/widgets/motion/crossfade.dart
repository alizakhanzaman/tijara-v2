import 'package:flutter/material.dart';

import '../../theme/app_dimens.dart';

/// A crossfade between states (typically a skeleton loader and the loaded
/// content). Give each state subtree a distinct [Key] so the switcher knows to
/// transition; the outgoing fades out as the incoming fades in.
///
/// Wrap a screen body that swaps between loading / error / data:
///   `Crossfade(child: KeyedSubtree(key: ValueKey(stateName), child: ...))`.
class Crossfade extends StatelessWidget {
  const Crossfade({
    super.key,
    required this.child,
    this.duration,
    this.alignment = Alignment.topCenter,
  });

  final Widget child;
  final Duration? duration;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: duration ?? AppMotion.base,
      switchInCurve: AppMotion.standard,
      switchOutCurve: AppMotion.exit,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: alignment,
        children: [...previousChildren, ?currentChild],
      ),
      child: child,
    );
  }
}
