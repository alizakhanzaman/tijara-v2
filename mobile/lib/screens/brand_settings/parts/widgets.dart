part of '../brand_settings_screen.dart';

/// Colour swatch + skeleton.
/// A circular colour swatch; the null color renders an "Auto/Default" chip.
class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final Color? color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: color ?? c.surfaceMuted,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? c.brand : c.border,
            width: selected ? 3 : 1,
          ),
        ),
        alignment: Alignment.center,
        child: color == null
            ? Text(
                'Auto',
                style: AppTypography.labelSmall.copyWith(
                  color: c.textSecondary,
                  fontSize: 10,
                ),
              )
            : selected
            ? Icon(
                Icons.check_rounded,
                color: AppColorsX.onColor(color!),
                size: 22,
              )
            : null,
      ),
    );
  }
}

class _BrandSkeleton extends StatelessWidget {
  const _BrandSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: const [
        Skeleton(height: 60, radius: 12),
        SizedBox(height: AppSpacing.xl),
        Skeleton(width: 140, height: 14),
        SizedBox(height: AppSpacing.md),
        Skeleton(height: 200, radius: 16),
        SizedBox(height: AppSpacing.xl),
        Skeleton(width: 100, height: 14),
        SizedBox(height: AppSpacing.md),
        Skeleton(height: 220, radius: 16),
      ],
    );
  }
}
