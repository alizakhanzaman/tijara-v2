import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import 'app_card.dart';

/// A design-system card whose body can be shown/hidden — for advanced or
/// rarely-used settings, so a screen stays short without hiding anything.
///
/// The header (icon, title, one-line hint, chevron) is always visible and is
/// a ≥48dp tap target. The body toggles with a size-only animation (no opacity
/// layer), and instantly when the platform asks to reduce motion.
class CollapsibleSection extends StatefulWidget {
  const CollapsibleSection({
    super.key,
    required this.title,
    required this.child,
    this.icon,
    this.hint,
    this.initiallyExpanded = true,
    this.trailing,
  });

  final String title;
  final Widget child;
  final IconData? icon;
  final String? hint;
  final bool initiallyExpanded;

  /// Optional widget before the chevron (e.g. a count pill).
  final Widget? trailing;

  @override
  State<CollapsibleSection> createState() => _CollapsibleSectionState();
}

class _CollapsibleSectionState extends State<CollapsibleSection> {
  late bool _open = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: _open,
            child: InkWell(
              borderRadius: AppRadius.lgAll,
              onTap: () => setState(() => _open = !_open),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.md,
                  ),
                  child: Row(
                    children: [
                      if (widget.icon != null) ...[
                        Icon(widget.icon, size: 20, color: c.brand),
                        const SizedBox(width: AppSpacing.md),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.titleSmall.copyWith(
                                color: c.textPrimary,
                              ),
                            ),
                            if (widget.hint != null)
                              Text(
                                widget.hint!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.bodySmall.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (widget.trailing != null) ...[
                        const SizedBox(width: AppSpacing.sm),
                        widget.trailing!,
                      ],
                      const SizedBox(width: AppSpacing.sm),
                      AnimatedRotation(
                        turns: _open ? 0.5 : 0,
                        duration: reduce ? Duration.zero : AppMotion.base,
                        child: Icon(
                          Icons.expand_more_rounded,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: reduce ? Duration.zero : AppMotion.base,
            curve: AppMotion.standard,
            alignment: Alignment.topCenter,
            child: _open
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.lg,
                    ),
                    child: widget.child,
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}
