import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../brand/brand_decor.dart';
import '../helpers.dart';

/// A first-class empty state: a brand line-art illustration (picked from the
/// [icon] the screen already passes, or [art]) on a soft medallion, a friendly
/// title + message, and the next-step button. Scrollable so it still works
/// inside a [RefreshIndicator].
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.scrollable = true,
    this.art,
  });

  /// Explicit illustration; null = chosen from [icon] (see [_artFor]).
  final BrandArtKind? art;

  /// Line art for the icons the screens already use, so every empty list gets
  /// an illustration without touching each call site.
  static BrandArtKind _artFor(IconData icon) {
    if (icon == Icons.inventory_2_outlined) return BrandArtKind.crate;
    if (icon == Icons.receipt_long_outlined ||
        icon == Icons.local_shipping_outlined) {
      return BrandArtKind.parcel;
    }
    if (icon == Icons.forum_outlined ||
        icon == Icons.chat_bubble_outline_rounded ||
        icon == Icons.auto_awesome_outlined) {
      return BrandArtKind.aiChat;
    }
    if (icon == Icons.insights_outlined || icon == Icons.leaderboard_outlined) {
      return BrandArtKind.chart;
    }
    if (icon == Icons.history_rounded ||
        icon == Icons.notifications_none_rounded) {
      return BrandArtKind.ledger;
    }
    if (icon == Icons.widgets_outlined || icon == Icons.local_offer_outlined) {
      return BrandArtKind.bagParcel;
    }
    return BrandArtKind.shopfront;
  }

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final content = Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 132,
              height: 132,
              decoration: BoxDecoration(
                color: c.brandSurface,
                shape: BoxShape.circle,
              ),
              padding: const EdgeInsets.all(30),
              child: BrandArt(art ?? _artFor(icon)),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTypography.display(24, color: c.textPrimary),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium.copyWith(color: c.textSecondary),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: AppSpacing.lg),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
    if (!scrollable) return content;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: content,
        ),
      ),
    );
  }
}

/// A full-screen error state with a retry action. Scrollable so it composes
/// inside a [RefreshIndicator].
class ErrorStateView extends StatelessWidget {
  const ErrorStateView({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: c.dangerSurface,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Icon(
                      Icons.cloud_off_rounded,
                      size: 30,
                      color: c.danger,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'Something went wrong',
                    style: AppTypography.titleLarge.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    errorText(error),
                    textAlign: TextAlign.center,
                    style: AppTypography.bodyMedium.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  if (onRetry != null) ...[
                    const SizedBox(height: AppSpacing.lg),
                    OutlinedButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Try again'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
