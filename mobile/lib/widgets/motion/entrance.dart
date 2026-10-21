import 'package:flutter/material.dart';

import '../../theme/app_dimens.dart';

/// A one-shot fade + slide-up entrance for a single item, staggered by [index]
/// so a list/grid reveals in sequence rather than all at once.
///
/// Wrap each row/card built by a `ListView.builder`/`GridView` item builder:
///   `Entrance(index: i, child: MyCard(...))`.
/// Because builders are lazy, items animate as they scroll into view. The delay
/// is capped so long lists never feel slow. Honors "reduce motion".
class Entrance extends StatefulWidget {
  const Entrance({
    super.key,
    required this.index,
    required this.child,
    this.offsetY = 14,
    this.beginOffset,
    this.duration,
    this.maxStaggered = 12,
  });

  final int index;
  final Widget child;

  /// Vertical travel (px) the item rises through as it fades in. Ignored when
  /// [beginOffset] is set.
  final double offsetY;

  /// Explicit starting translation (px), e.g. a horizontal slide for chat
  /// bubbles. Falls back to `Offset(0, offsetY)` when null.
  final Offset? beginOffset;
  final Duration? duration;

  /// Items past this index start immediately (delay is clamped), so scrolling a
  /// long list stays snappy.
  final int maxStaggered;

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration ?? AppMotion.medium,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _c.value = 1;
      return;
    }
    final steps = widget.index.clamp(0, widget.maxStaggered);
    final delay = AppMotion.listStagger * steps;
    if (delay == Duration.zero) {
      _c.forward();
    } else {
      Future.delayed(delay, () {
        if (mounted) _c.forward();
      });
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
        final t = AppMotion.standard.transform(_c.value);
        final begin = widget.beginOffset ?? Offset(0, widget.offsetY);
        return Opacity(
          opacity: t,
          child: Transform.translate(offset: begin * (1 - t), child: child),
        );
      },
      child: widget.child,
    );
  }
}
