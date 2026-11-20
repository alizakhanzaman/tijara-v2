part of '../product_rollup_screen.dart';

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
    this.format,
  });
  final IconData icon;
  final String label;
  final num value;
  final String Function(num)? format;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: c.brandSurface,
              borderRadius: AppRadius.smAll,
            ),
            child: Icon(icon, color: c.brand, size: 17),
          ),
          const Spacer(),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: AnimatedCounter(
              value: value,
              format: format ?? (n) => '${n.round()}',
              style: AppTypography.numeric(22, color: c.textPrimary),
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
    );
  }
}

class _RollupSkeleton extends StatelessWidget {
  const _RollupSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: [
        const Skeleton(height: 56, radius: 16),
        const SizedBox(height: AppSpacing.md),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: AppSpacing.md,
          crossAxisSpacing: AppSpacing.md,
          childAspectRatio: 1.55,
          children: List.generate(
            4,
            (_) => const AppCard(child: Skeleton(height: 44, radius: 8)),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        const Skeleton(height: 200, radius: 16),
      ],
    );
  }
}
