import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';

/// The semantic intent behind a pill's color — kept separate from the brand
/// accent so "needs attention" never competes with "primary action".
enum PillTone { neutral, brand, success, warning, danger, info }

/// A compact, brightness-aware status pill (tint surface + on-surface ink, with
/// an optional leading dot). Use for order/draft/session statuses, stock state,
/// notification types, etc.
class StatusPill extends StatelessWidget {
  const StatusPill(
    this.label, {
    super.key,
    this.tone = PillTone.neutral,
    this.dot = true,
    this.icon,
    this.dense = false,
  });

  /// Build a pill straight from a backend status string (ORDER / DRAFT /
  /// SESSION lifecycle values), mapped to the right tone. Preserves the exact
  /// semantics of the old `helpers.statusColor`.
  factory StatusPill.forStatus(String? status, {bool dense = false}) {
    final s = (status ?? '—').toUpperCase();
    final tone = switch (s) {
      'CONFIRMED' || 'COMPLETED' || 'ACTIVE' || 'APPROVED' => PillTone.success,
      'PENDING' || 'PROCESSING' => PillTone.warning,
      'CANCELLED' || 'REJECTED' || 'FAILED' || 'SUSPENDED' => PillTone.danger,
      'EXPIRED' || 'ABANDONED' || 'DISMISSED' || 'INACTIVE' => PillTone.neutral,
      'DRAFT' || 'APPLIED' => PillTone.info,
      _ => PillTone.neutral,
    };
    return StatusPill(s, tone: tone, dense: dense);
  }

  final String label;
  final PillTone tone;
  final bool dot;
  final IconData? icon;
  final bool dense;

  ({Color fg, Color bg}) _colors(AppColorsX c) => switch (tone) {
    PillTone.neutral => (fg: c.textSecondary, bg: c.surfaceMuted),
    PillTone.brand => (fg: c.onBrandSurface, bg: c.brandSurface),
    PillTone.success => (fg: c.onSuccessSurface, bg: c.successSurface),
    PillTone.warning => (fg: c.onWarningSurface, bg: c.warningSurface),
    PillTone.danger => (fg: c.onDangerSurface, bg: c.dangerSurface),
    PillTone.info => (fg: c.onInfoSurface, bg: c.infoSurface),
  };

  Color _dotColor(AppColorsX c) => switch (tone) {
    PillTone.neutral => c.textTertiary,
    PillTone.brand => c.brand,
    PillTone.success => c.success,
    PillTone.warning => c.warning,
    PillTone.danger => c.danger,
    PillTone.info => c.info,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final col = _colors(c);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? AppSpacing.sm : AppSpacing.md,
        vertical: dense ? 3 : 5,
      ),
      decoration: BoxDecoration(color: col.bg, borderRadius: AppRadius.pillAll),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: col.fg),
            const SizedBox(width: 5),
          ] else if (dot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: _dotColor(c),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: AppTypography.labelSmall.copyWith(
              color: col.fg,
              fontSize: dense ? 10 : 11,
            ),
          ),
        ],
      ),
    );
  }
}
