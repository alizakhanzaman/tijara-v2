part of '../promotions_screen.dart';

/// Duration picker for applying a discount, with a LIVE preview of the resulting
/// discounted price and end date. Returns the chosen number of days (or null).
class _ApplyPromoSheet extends StatefulWidget {
  const _ApplyPromoSheet({
    required this.productName,
    required this.price,
    required this.percent,
  });
  final String productName;
  final num price;
  final num percent;

  @override
  State<_ApplyPromoSheet> createState() => _ApplyPromoSheetState();
}

class _ApplyPromoSheetState extends State<_ApplyPromoSheet> {
  static const _presets = [3, 7, 14, 30];
  int _preset = 7; // one of _presets, or -1 for custom
  final _custom = TextEditingController();

  bool get _isCustom => _preset == -1;
  int? get _days {
    if (_isCustom) {
      final d = int.tryParse(_custom.text.trim());
      return (d != null && d >= 1 && d <= 365) ? d : null;
    }
    return _preset;
  }

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  String _fmtDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final days = _days;
    final discounted =
        (widget.price * (1 - widget.percent / 100) * 100).round() / 100;
    final endDate = days != null
        ? DateTime.now().add(Duration(days: days))
        : null;
    final pctLabel = widget.percent % 1 == 0
        ? widget.percent.toInt()
        : widget.percent;

    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.sm,
        bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Apply $pctLabel% discount',
            style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            widget.productName,
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Duration',
            style: AppTypography.titleSmall.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final p in _presets)
                SelectPill(
                  label: '$p days',
                  selected: _preset == p,
                  onTap: () => setState(() => _preset = p),
                ),
              SelectPill(
                label: 'Custom…',
                selected: _isCustom,
                onTap: () => setState(() => _preset = -1),
              ),
            ],
          ),
          if (_isCustom)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: TextField(
                controller: _custom,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Days (1–365)'),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          // Live preview.
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: c.successSurface,
              borderRadius: AppRadius.mdAll,
              border: Border.all(color: c.success.withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'New price  ',
                      style: AppTypography.bodySmall.copyWith(
                        color: c.onSuccessSurface,
                      ),
                    ),
                    Text(
                      money(widget.price),
                      style: AppTypography.bodySmall.copyWith(
                        color: c.onSuccessSurface.withValues(alpha: 0.7),
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      money(discounted),
                      style: AppTypography.titleMedium.copyWith(
                        color: c.onSuccessSurface,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  endDate != null
                      ? 'Live until ${_fmtDate(endDate)} (${days!} day${days == 1 ? '' : 's'})'
                      : 'Enter a valid duration (1–365 days)',
                  style: AppTypography.bodySmall.copyWith(
                    color: c.onSuccessSurface,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: days == null ? 'Pick a duration' : 'Apply discount',
            onPressed: days == null ? null : () => Navigator.pop(context, days),
          ),
        ],
      ),
    );
  }
}
