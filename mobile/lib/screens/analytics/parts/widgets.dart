part of '../analytics_screen.dart';

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.index,
    required this.icon,
    required this.label,
    required this.value,
    required this.format,
  });
  final int index;
  final IconData icon;
  final String label;
  final num value;
  final String Function(num) format;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Entrance(
      index: index,
      child: AppCard(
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
                format: format,
                style: AppTypography.numeric(24, color: c.textPrimary),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: AppTypography.labelMedium.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _AnalyticsSkeleton extends StatelessWidget {
  const _AnalyticsSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: AppSpacing.md,
          crossAxisSpacing: AppSpacing.md,
          childAspectRatio: 1.65,
          children: List.generate(
            4,
            (_) => AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Skeleton(width: 30, height: 30, radius: 8),
                  Spacer(),
                  Skeleton(width: 70, height: 22),
                  SizedBox(height: 6),
                  Skeleton(width: 50, height: 11),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        const AppCard(
          child: SizedBox(height: 220, child: Skeleton(radius: 12)),
        ),
      ],
    );
  }
}
