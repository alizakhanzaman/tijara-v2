import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';

/// A [RefreshIndicator] pre-styled to the design system's accent (brand) color
/// on a surface background, so pull-to-refresh matches the app rather than the
/// grey platform default. Drop-in replacement for `RefreshIndicator`.
class AppRefresh extends StatelessWidget {
  const AppRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.edgeOffset = 0,
  });

  final Future<void> Function() onRefresh;
  final Widget child;
  final double edgeOffset;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return RefreshIndicator(
      onRefresh: onRefresh,
      color: c.brand,
      backgroundColor: c.surface,
      strokeWidth: 2.6,
      displacement: 30,
      edgeOffset: edgeOffset,
      child: child,
    );
  }
}
