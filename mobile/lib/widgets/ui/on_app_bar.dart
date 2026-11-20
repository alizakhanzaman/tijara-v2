import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_theme.dart';

/// Re-themes widgets that sit ON the bottle-green app bar (spinners, text
/// buttons, switches, labels) so they stay visible against it.
///
/// The global theme colours these in brand green, which would vanish on a green
/// bar. Wrap an `AppBar.actions` child in this instead of hardcoding colours:
///
/// ```dart
/// actions: [OnAppBar(child: TextButton(onPressed: _add, child: Text('Add')))]
/// ```
class OnAppBar extends StatelessWidget {
  const OnAppBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    final fg = AppTheme.appBarFg(c);
    final bg = AppTheme.appBarBg(c);
    return Theme(
      data: theme.copyWith(
        progressIndicatorTheme: theme.progressIndicatorTheme.copyWith(
          color: fg,
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: fg),
        ),
        iconTheme: IconThemeData(color: fg),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? bg : fg,
          ),
          trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? fg
                : fg.withValues(alpha: 0.25),
          ),
          trackOutlineColor: WidgetStateProperty.all(fg.withValues(alpha: 0.5)),
        ),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: fg),
        child: IconTheme.merge(
          data: IconThemeData(color: fg),
          child: child,
        ),
      ),
    );
  }
}
