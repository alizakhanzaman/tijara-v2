import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';

/// The screen's main action, pinned to the bottom so it is never below the
/// fold. Put it in `Scaffold.bottomNavigationBar`.
///
/// One primary [AppButton]-style child (full width). An optional [secondary]
/// (an outlined button or a `⋮` menu) sits to its left. The bar lifts above
/// the keyboard and respects the bottom safe area.
///
/// ```dart
/// bottomNavigationBar: StickyActionBar(
///   primary: AppButton(label: 'Save changes', onPressed: _save),
/// ),
/// ```
class StickyActionBar extends StatelessWidget {
  const StickyActionBar({
    super.key,
    required this.primary,
    this.secondary,
    this.secondaryFlex = 2,
    this.primaryFlex = 3,
  });

  final Widget primary;
  final Widget? secondary;
  final int secondaryFlex;
  final int primaryFlex;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    return AnimatedPadding(
      duration: AppMotion.fast,
      curve: AppMotion.standard,
      padding: EdgeInsets.only(bottom: viewInsets),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.surface,
          border: Border(top: BorderSide(color: c.border)),
        ),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          child: secondary == null
              ? primary
              : Row(
                  children: [
                    Expanded(flex: secondaryFlex, child: secondary!),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(flex: primaryFlex, child: primary),
                  ],
                ),
        ),
      ),
    );
  }
}
