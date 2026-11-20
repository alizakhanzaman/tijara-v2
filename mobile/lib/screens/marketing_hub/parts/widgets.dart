part of '../marketing_hub_screen.dart';

/// Campaign chip + skeleton.
/// A selectable chip with an icon (used for campaign presets).
class _SelectChip extends StatelessWidget {
  const _SelectChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: AppMotion.fast,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: selected ? c.brandSurface : c.surface,
          borderRadius: AppRadius.pillAll,
          border: Border.all(color: selected ? c.brand : c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? c.onBrandSurface : c.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: AppTypography.labelMedium.copyWith(
                color: selected ? c.onBrandSurface : c.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HubSkeleton extends StatelessWidget {
  const _HubSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: const [
        Skeleton(width: 80, height: 14),
        SizedBox(height: 10),
        Skeleton(height: 48, radius: 12),
        SizedBox(height: AppSpacing.xl),
        Skeleton(width: 110, height: 14),
        SizedBox(height: 10),
        Skeleton(height: 40, radius: 999),
        SizedBox(height: AppSpacing.xl),
        Skeleton(height: 48, radius: 12),
        SizedBox(height: AppSpacing.xl),
        Skeleton(height: 90, radius: 12),
      ],
    );
  }
}
