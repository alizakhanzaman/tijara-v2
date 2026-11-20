part of '../product_forecast_screen.dart';

class _ForecastSkeleton extends StatelessWidget {
  const _ForecastSkeleton({this.label});
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListView(
      padding: AppSpacing.screen,
      children: [
        if (label != null) ...[
          Row(
            children: [
              const SizedBox(
                height: 16,
                width: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                label!,
                style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        const AppCard(
          child: Row(
            children: [
              Skeleton(width: 44, height: 44, radius: 12),
              SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Skeleton(width: 90, height: 24),
                    SizedBox(height: 6),
                    Skeleton(width: 160, height: 12),
                  ],
                ),
              ),
            ],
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
