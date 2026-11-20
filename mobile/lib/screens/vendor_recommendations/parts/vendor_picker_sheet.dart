part of '../vendor_recommendations_screen.dart';

/// Override: pick one of the retailer active vendors.
/// Bottom-sheet vendor picker for overriding the AI's pick (FE-7). Lists the
/// retailer's active vendors; tags the AI's pick and the current override.
class _VendorPickerSheet extends StatefulWidget {
  const _VendorPickerSheet({this.aiVendorId, this.currentOverrideId});
  final String? aiVendorId;
  final String? currentOverrideId;

  @override
  State<_VendorPickerSheet> createState() => _VendorPickerSheetState();
}

class _VendorPickerSheetState extends State<_VendorPickerSheet> {
  List<Map<String, dynamic>> _vendors = [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await vendorService.listVendors();
      if (!mounted) return;
      setState(() {
        _vendors = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.sm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Choose a supplier',
              style: AppTypography.titleLarge.copyWith(color: c.textPrimary),
            ),
            const SizedBox(height: 2),
            Text(
              'Your choice overrides the AI recommendation for this product.',
              style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: AppSpacing.md),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  errorText(_error!),
                  style: TextStyle(color: c.danger),
                ),
              )
            else if (_vendors.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'No active vendors to choose from.',
                  style: AppTypography.bodyMedium.copyWith(
                    color: c.textSecondary,
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _vendors.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (context, i) {
                    final v = _vendors[i];
                    final id = v['vendor_id']?.toString();
                    final score = num.tryParse(
                      '${v['composite_score'] ?? ''}',
                    )?.toDouble();
                    final isAi = id == widget.aiVendorId;
                    final isCurrent = id == widget.currentOverrideId;
                    return _PickerRow(
                      leading: ScoreBadge(score: score, size: 38),
                      title: v['vendor_name']?.toString() ?? '—',
                      subtitle:
                          'Score ${score != null ? score.toStringAsFixed(0) : '—'}/100',
                      trailing: isAi
                          ? const StatusPill(
                              'AI pick',
                              tone: PillTone.brand,
                              dense: true,
                              dot: false,
                            )
                          : isCurrent
                          ? Icon(Icons.check_circle_rounded, color: c.success)
                          : null,
                      onTap: () => Navigator.of(context).pop(v),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Picker row used by the vendor override sheet.
class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.leading,
    this.trailing,
  });
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onTap,
      child: Row(
        children: [
          leading,
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: AppTypography.labelSmall.copyWith(
                    color: c.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.sm),
            trailing!,
          ],
        ],
      ),
    );
  }
}
