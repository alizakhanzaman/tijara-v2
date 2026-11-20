part of '../shop_screen.dart';

class _ShopSkeleton extends StatelessWidget {
  const _ShopSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: [
        AppCard(
          child: Row(
            children: const [
              Skeleton(width: 56, height: 56, radius: 16),
              SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Skeleton(width: 130, height: 15),
                    SizedBox(height: 8),
                    Skeleton(width: 190, height: 12),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppCard(
          child: Column(
            children: const [
              Skeleton(height: 48, radius: 12),
              SizedBox(height: AppSpacing.md),
              Skeleton(height: 96, radius: 12),
              SizedBox(height: AppSpacing.md),
              Skeleton(height: 48, radius: 12),
            ],
          ),
        ),
      ],
    );
  }
}
