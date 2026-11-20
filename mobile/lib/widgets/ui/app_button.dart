import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../motion/pressable.dart';

/// Button visual intents.
enum AppButtonKind { primary, secondary, ghost, destructive, accent }

/// A single button component covering every intent + a built-in loading state,
/// so forms never hand-roll a spinner. Full-width by default (the common mobile
/// case); set [expand] false for inline use.
///
/// - [AppButtonKind.primary]   brand fill (the default action)
/// - [AppButtonKind.secondary] outlined
/// - [AppButtonKind.ghost]     text-only
/// - [AppButtonKind.destructive] danger fill
/// - [AppButtonKind.accent]    amber fill — reserve for the single most
///   important action on a screen
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    this.onPressed,
    this.kind = AppButtonKind.primary,
    this.icon,
    this.loading = false,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final AppButtonKind kind;
  final IconData? icon;
  final bool loading;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final disabled = onPressed == null || loading;

    final child = loading
        ? _spinner(
            kind == AppButtonKind.secondary || kind == AppButtonKind.ghost
                ? c.brand
                : c.onBrand,
          )
        : _labelRow();

    final Widget button = switch (kind) {
      AppButtonKind.primary => FilledButton(
        onPressed: disabled ? null : onPressed,
        child: child,
      ),
      AppButtonKind.secondary => OutlinedButton(
        onPressed: disabled ? null : onPressed,
        child: child,
      ),
      AppButtonKind.ghost => TextButton(
        onPressed: disabled ? null : onPressed,
        child: child,
      ),
      AppButtonKind.destructive => FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: c.danger,
          foregroundColor: AppColorsX.onColor(c.danger),
        ),
        onPressed: disabled ? null : onPressed,
        child: child,
      ),
      AppButtonKind.accent => FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          foregroundColor: c.onAccent,
        ),
        onPressed: disabled ? null : onPressed,
        child: child,
      ),
    };

    // Press feedback (scale-down + opacity dip, spring back) layered over the
    // button's own ink — disabled while loading / no handler.
    final pressable = PressableScale(enabled: !disabled, child: button);
    return expand
        ? SizedBox(width: double.infinity, child: pressable)
        : pressable;
  }

  Widget _labelRow() {
    if (icon == null) {
      return Text(label, overflow: TextOverflow.ellipsis, maxLines: 1);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: AppSpacing.sm),
        // Flexible + ellipsis so the label shrinks in a tight button instead of
        // overflowing (no change when there's room). AppButton is shared, so this
        // guards every icon button app-wide.
        Flexible(
          child: Text(label, overflow: TextOverflow.ellipsis, maxLines: 1),
        ),
      ],
    );
  }

  Widget _spinner(Color color) => SizedBox(
    height: 20,
    width: 20,
    child: CircularProgressIndicator(strokeWidth: 2.2, color: color),
  );
}
