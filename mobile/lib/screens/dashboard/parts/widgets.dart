part of '../dashboard_screen.dart';

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.index,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.format,
    this.placeholder,
    this.warn = false,
  });
  final int index;
  final IconData icon;
  final String label;

  /// Numeric value to roll up to; null renders [placeholder] (e.g. '—').
  final num? value;
  final String Function(num)? format;
  final String? placeholder;
  final VoidCallback onTap;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tint = warn ? c.warning : c.brand;
    final tintSurface = warn ? c.warningSurface : c.brandSurface;
    final numericStyle = AppTypography.numeric(
      24,
      color: warn ? c.warning : c.textPrimary,
    );
    // KPI reveal — reference integration for flutter_animate. Same fade+rise as
    // the legacy `Entrance` (which the Quick-actions grid below still uses), so
    // the two grids can be A/B-compared in profile mode. See widgets/motion/
    // entrance_fx.dart.
    return EntranceFx(
      index: index,
      child: AppCard(
        padding: const EdgeInsets.all(AppSpacing.md),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: tintSurface,
                borderRadius: AppRadius.smAll,
              ),
              child: Icon(icon, color: tint, size: 17),
            ),
            const Spacer(),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: value == null
                  ? Text(placeholder ?? '—', style: numericStyle)
                  : AnimatedCounter(
                      value: value!,
                      format: format ?? (n) => '${n.round()}',
                      style: numericStyle,
                    ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.labelMedium.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.index,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final int index;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Entrance(
      index: index,
      child: AppCard(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        onTap: onTap,
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: c.brandSurface,
                borderRadius: AppRadius.mdAll,
              ),
              child: Icon(icon, size: 18, color: c.brand),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashboardSkeleton extends StatelessWidget {
  const _DashboardSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: [
        const Skeleton(width: 100, height: 12),
        const SizedBox(height: 10),
        const Skeleton(width: 200, height: 26),
        const SizedBox(height: AppSpacing.xl),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: AppSpacing.md,
          crossAxisSpacing: AppSpacing.md,
          childAspectRatio: 1.65,
          children: List.generate(
            4,
            (_) => const AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Skeleton(width: 30, height: 30, radius: 8),
                  Spacer(),
                  Skeleton(width: 60, height: 22),
                  SizedBox(height: 6),
                  Skeleton(width: 50, height: 11),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
