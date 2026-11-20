import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';

/// A small section label with an optional trailing action — used to group
/// content within a scroll view (e.g. "Manage", "This week", "Members").
class SectionHeader extends StatelessWidget {
  const SectionHeader(
    this.title, {
    super.key,
    this.actionLabel,
    this.onAction,
    this.padding = const EdgeInsets.fromLTRB(
      AppSpacing.xs,
      AppSpacing.lg,
      AppSpacing.xs,
      AppSpacing.sm,
    ),
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          // Small-caps tracked label (MOYA): structure without heavy headers.
          Expanded(
            child: Text(
              title.toUpperCase(),
              style: AppTypography.eyebrow(color: c.textSecondary),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 36),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              child: Text(
                actionLabel!.toUpperCase(),
                style: AppTypography.eyebrow(color: c.brand).copyWith(
                  decoration: TextDecoration.underline,
                  decorationColor: c.brand,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
