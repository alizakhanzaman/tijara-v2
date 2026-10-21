import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../motion/pressable.dart';

/// The standard surface used across the app: a rounded card with a hairline
/// border and one soft shadow (level-1). Optionally tappable with press
/// feedback. Use everywhere instead of raw [Card] so radius/shadow/border stay
/// consistent in light and dark.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.onTap,
    this.color,
    this.borderColor,
    this.radius = AppRadius.lg,
    this.elevated = true,
    this.accentEdge,
  });

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;
  final double radius;
  final bool elevated;

  /// Optional 3px leading edge stripe (e.g. a severity / status accent).
  final Color? accentEdge;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final br = BorderRadius.circular(radius);
    // In dark mode a default (untinted) card gets a soft top-down surface
    // gradient so it reads as elevated off the gradient background; an explicit
    // [color] (e.g. a success/danger banner) keeps its solid tint. Light mode is
    // unchanged (surfaceGradient/cardShadowElevated collapse to the flat look).
    final useSurfaceGradient = color == null && c.isDark;
    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: useSurfaceGradient ? null : (color ?? c.surface),
        gradient: useSurfaceGradient ? c.surfaceGradient : null,
        borderRadius: br,
        border: Border.all(color: borderColor ?? c.border),
        boxShadow: elevated ? c.cardShadowElevated : null,
      ),
      child: child,
    );

    if (accentEdge != null) {
      content = Stack(
        children: [
          content,
          Positioned(
            left: 0,
            top: 10,
            bottom: 10,
            child: Container(
              width: 3.5,
              decoration: BoxDecoration(
                color: accentEdge,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ],
      );
    }

    if (onTap == null) return content;
    // Gentle press scale (softer than a button) layered over the ink.
    return PressableScale(
      pressedScale: 0.985,
      pressedOpacity: 0.96,
      child: Material(
        color: Colors.transparent,
        borderRadius: br,
        child: InkWell(
          onTap: onTap,
          borderRadius: br,
          splashColor: c.brand.withValues(alpha: 0.06),
          highlightColor: c.brand.withValues(alpha: 0.03),
          child: content,
        ),
      ),
    );
  }
}
