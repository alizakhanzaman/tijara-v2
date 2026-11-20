part of '../bundle_detail_screen.dart';

extension _BundleSections on _BundleDetailScreenState {
  Widget _itemCard(
    BuildContext context,
    Map<String, dynamic> it,
    bool canRemove,
  ) {
    final c = context.colors;
    final qty = (it['quantity'] as num?)?.toInt() ?? 1;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _itemName(it),
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Qty $qty  ·  ${money(_itemPrice(it))} each',
                  style: AppTypography.labelSmall.copyWith(
                    color: c.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          canRemove
              ? IconButton(
                  tooltip: 'Remove',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.remove_circle_outline_rounded,
                    color: c.danger,
                  ),
                  onPressed: () => _removeItem(it),
                )
              : Tooltip(
                  message: 'A bundle must keep at least one product',
                  child: Icon(
                    Icons.remove_circle_outline_rounded,
                    color: c.textTertiary,
                  ),
                ),
        ],
      ),
    );
  }

  Widget _promoOverlay(BuildContext context) {
    final c = context.colors;
    return Positioned.fill(
      child: ColoredBox(
        color: c.shadow.withValues(alpha: 0.45),
        child: Center(
          child: Container(
            margin: const EdgeInsets.all(AppSpacing.xl),
            padding: const EdgeInsets.all(AppSpacing.xl),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: AppRadius.xlAll,
              boxShadow: AppElevation.level3,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Generating bundle promo…',
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Writing a combo caption and building the collage.',
                  textAlign: TextAlign.center,
                  style: AppTypography.bodySmall.copyWith(
                    color: c.textSecondary,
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
