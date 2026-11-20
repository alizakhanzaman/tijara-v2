part of '../promotions_screen.dart';

/// One suggestion/promotion card and its status-specific actions.
extension _PromotionCard on _PromotionsScreenState {
  PillTone _typeTone(String? type) {
    switch ((type ?? '').toUpperCase()) {
      case 'CLEARANCE':
        return PillTone.danger;
      case 'DISCOUNT':
        return PillTone.warning;
      case 'BUNDLE':
        return PillTone.info;
      default:
        return PillTone.neutral;
    }
  }

  Widget _card(Map<String, dynamic> s) {
    final c = context.colors;
    final product = (s['product'] as Map?)?.cast<String, dynamic>();
    final name = product?['product_name']?.toString() ?? '—';
    final type = s['suggestion_type']?.toString() ?? '—';
    final discount = num.tryParse('${s['suggested_discount'] ?? ''}') ?? 0;
    final rationale = s['rationale']?.toString() ?? '';
    final status = (s['status'] ?? 'PENDING').toString().toUpperCase();
    final price = num.tryParse('${product?['price'] ?? ''}') ?? 0;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  name,
                  style: AppTypography.titleMedium.copyWith(
                    color: c.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              _statusPill(status),
            ],
          ),
          const SizedBox(height: 4),
          StatusPill(
            type.toUpperCase(),
            tone: _typeTone(type),
            dot: false,
            dense: true,
          ),
          const SizedBox(height: AppSpacing.sm),
          if (status == 'APPLIED')
            _appliedSummary(s, product, discount, price)
          else
            Row(
              children: [
                Icon(Icons.local_offer_rounded, size: 16, color: c.brand),
                const SizedBox(width: 6),
                Text(
                  '${_pct(discount)} off suggested',
                  style: AppTypography.titleSmall.copyWith(color: c.brand),
                ),
              ],
            ),
          if (rationale.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            // Transparency: why this promotion was suggested (the rationale the
            // analyzer already produced from real sales figures).
            WhyBanner(
              reason: rationale,
              footnote: 'From your sales velocity vs. the catalog median.',
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          _actions(s, status),
        ],
      ),
    );
  }

  Widget _appliedSummary(
    Map<String, dynamic> s,
    Map<String, dynamic>? product,
    num discount,
    num price,
  ) {
    final c = context.colors;
    final discounted =
        num.tryParse('${product?['discounted_price'] ?? ''}') ??
        _discounted(price, discount);
    final expiresAt = s['discount_expires_at']?.toString();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            StatusPill(
              '🏷 ${_pct(discount)} OFF',
              tone: PillTone.success,
              dot: false,
              dense: true,
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              money(price),
              style: AppTypography.bodySmall.copyWith(
                color: c.textTertiary,
                decoration: TextDecoration.lineThrough,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              money(discounted),
              style: AppTypography.titleMedium.copyWith(color: c.textPrimary),
            ),
          ],
        ),
        if (expiresAt != null) ...[
          const SizedBox(height: 4),
          Text(
            'Ends ${shortDateTime(expiresAt)} · ${_remaining(expiresAt)}',
            style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
          ),
        ],
      ],
    );
  }

  Widget _actions(Map<String, dynamic> s, String status) {
    final c = context.colors;
    if (status == 'PENDING') {
      return Row(
        children: [
          Text(
            timeAgo(s['generated_at']),
            style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
          ),
          const Spacer(),
          TextButton(
            onPressed: _busy ? null : () => _dismiss(s),
            child: const Text('Dismiss'),
          ),
          const SizedBox(width: AppSpacing.sm),
          AppButton(
            label: 'Apply',
            icon: Icons.check_rounded,
            expand: false,
            onPressed: _busy ? null : () => _apply(s),
          ),
        ],
      );
    }
    if (status == 'APPLIED') {
      return Row(
        children: [
          Expanded(
            child: AppButton(
              label: 'Marketing',
              icon: Icons.auto_awesome_rounded,
              kind: AppButtonKind.secondary,
              onPressed: _busy ? null : () => _generatePromoContent(s),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: AppButton(
              label: 'End',
              icon: Icons.stop_circle_outlined,
              kind: AppButtonKind.destructive,
              onPressed: _busy ? null : () => _end(s),
            ),
          ),
        ],
      );
    }
    // DISMISSED / EXPIRED
    return Row(
      children: [
        Text(
          timeAgo(s['generated_at']),
          style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
        ),
        const Spacer(),
        TextButton.icon(
          onPressed: _busy ? null : () => _reopen(s),
          icon: const Icon(Icons.undo_rounded, size: 18),
          label: const Text('Reopen'),
        ),
      ],
    );
  }

  Widget _statusPill(String status) {
    final (String label, PillTone tone) = switch (status) {
      'APPLIED' => ('LIVE', PillTone.success),
      'DISMISSED' => ('DISMISSED', PillTone.neutral),
      'EXPIRED' => ('ENDED', PillTone.neutral),
      _ => ('PENDING', PillTone.warning),
    };
    return StatusPill(label, tone: tone, dense: true);
  }

  String _pct(num d) => d % 1 == 0 ? '${d.toInt()}%' : '$d%';

  static num _discounted(num price, num pct) =>
      (price * (1 - pct / 100) * 100).round() / 100;

  String _remaining(String iso) {
    final end = DateTime.tryParse(iso);
    if (end == null) return '';
    final left = end.difference(DateTime.now());
    if (left.isNegative) return 'expired';
    if (left.inDays >= 1) return '${left.inDays}d left';
    if (left.inHours >= 1) return '${left.inHours}h left';
    return '${left.inMinutes}m left';
  }
}
