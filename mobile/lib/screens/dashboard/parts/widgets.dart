part of '../dashboard_screen.dart';

/// KPI card: small-caps label, big Fraunces figure (count-up), soft warm card.
/// [alert] = the one thing needing attention → vermillion tint.
class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.index,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.caption,
    this.format,
    this.placeholder,
    this.alert = false,
    this.wide = false,
  });
  final int index;
  final IconData icon;
  final String label;
  final String? caption;

  /// Numeric value to roll up to; null renders [placeholder] (e.g. '—').
  final num? value;
  final String Function(num)? format;
  final String? placeholder;
  final VoidCallback onTap;
  final bool alert;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ink = alert ? c.accent : c.textPrimary;
    final numericStyle = AppTypography.numeric(wide ? 32 : 26, color: ink);
    final figure = value == null
        ? Text(placeholder ?? '—', style: numericStyle)
        : AnimatedCounter(
            value: value!,
            format: format ?? (v) => '${v.round()}',
            style: numericStyle,
          );
    // KPI reveal — reference integration for flutter_animate (EntranceFx);
    // the quick actions below still use the legacy `Entrance` as the A/B.
    return EntranceFx(
      index: index,
      child: AppCard(
        radius: AppRadius.xl,
        color: alert ? c.accentSurface : null,
        borderColor: alert ? c.accent.withValues(alpha: 0.25) : null,
        padding: const EdgeInsets.all(AppSpacing.md),
        onTap: onTap,
        child: wide
            ? Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: AppTypography.eyebrow(color: c.textSecondary),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: figure,
                        ),
                        if (caption != null)
                          Text(
                            caption!,
                            style: AppTypography.bodySmall.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const BrandArt(BrandArtKind.chart, height: 52),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 20, color: alert ? c.accent : c.brand),
                  const SizedBox(height: AppSpacing.sm),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: figure,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.eyebrow(
                      color: alert ? c.onAccentSurface : c.textSecondary,
                      size: 10,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Circular quick-action tile (MOYA's collection circles) with brand line-art.
class _CircleAction extends StatelessWidget {
  const _CircleAction({
    required this.index,
    required this.label,
    required this.onTap,
    this.art,
    this.icon,
  });
  final int index;
  final String label;
  final VoidCallback onTap;
  final BrandArtKind? art;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Entrance(
      index: index,
      child: Semantics(
        button: true,
        label: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.lgAll,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Column(
              children: [
                PressableScale(
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: c.brandSurface,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: c.brand.withValues(alpha: 0.12),
                      ),
                    ),
                    padding: const EdgeInsets.all(15),
                    child: art != null
                        ? BrandArt(art!)
                        : Icon(icon, color: c.brand, size: 26),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.labelMedium.copyWith(
                    color: c.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashboardSkeleton extends StatelessWidget {
  const _DashboardSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: AppSpacing.screen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Skeleton(width: 90, height: 11),
                SizedBox(height: 10),
                Skeleton(width: 150, height: 30),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: List.generate(
              3,
              (i) => Expanded(
                child: Padding(
                  padding: EdgeInsets.only(left: i == 0 ? 0 : AppSpacing.md),
                  child: const AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Skeleton(width: 20, height: 20, radius: 6),
                        SizedBox(height: 10),
                        Skeleton(width: 40, height: 24),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: List.generate(4, (_) => const Skeleton.circle(size: 64)),
          ),
        ],
      ),
    );
  }
}
