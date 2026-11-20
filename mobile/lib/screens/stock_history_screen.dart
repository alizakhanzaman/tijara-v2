import 'package:flutter/material.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/motion.dart';
import '../widgets/brand.dart';
import '../widgets/ui.dart';

class StockHistoryScreen extends StatefulWidget {
  const StockHistoryScreen({
    super.key,
    required this.productId,
    required this.productName,
  });
  final String productId;
  final String productName;

  @override
  State<StockHistoryScreen> createState() => _StockHistoryScreenState();
}

class _StockHistoryScreenState extends State<StockHistoryScreen> {
  List<Map<String, dynamic>> _entries = [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final entries = await productService.stockHistory(widget.productId);
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  String _fmtDate(String? iso) {
    if (iso == null) return '';
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return iso;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: ContextTitle(
          eyebrow: 'Stock history',
          title: widget.productName.isEmpty ? 'Product' : widget.productName,
        ),
      ),
      body: _loading
          ? const SkeletonList(itemCount: 8)
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : AppRefresh(
              onRefresh: _load,
              child: _entries.isEmpty
                  ? const EmptyState(
                      icon: Icons.history_rounded,
                      title: 'No stock movements yet',
                      message:
                          'Restocks, sales and adjustments for this product '
                          'will appear here.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.sm,
                        AppSpacing.lg,
                        AppSpacing.xl,
                      ),
                      itemCount: _entries.length + 1,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.sm),
                      itemBuilder: (context, i) {
                        if (i == 0) return _productHeader(context);
                        return Entrance(
                          index: i - 1,
                          child: _LedgerRow(
                            entry: _entries[i - 1],
                            fmtDate: _fmtDate,
                          ),
                        );
                      },
                    ),
            ),
    );
  }

  Widget _productHeader(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Text(
        widget.productName,
        style: AppTypography.titleMedium.copyWith(color: c.textPrimary),
      ),
    );
  }
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow({required this.entry, required this.fmtDate});
  final Map<String, dynamic> entry;
  final String Function(String?) fmtDate;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final delta = (entry['quantity_changed'] as num?)?.toInt() ?? 0;
    final positive = delta >= 0;
    final tint = positive ? c.success : c.danger;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: (positive ? c.successSurface : c.dangerSurface),
              borderRadius: AppRadius.mdAll,
            ),
            child: Icon(
              positive
                  ? Icons.arrow_upward_rounded
                  : Icons.arrow_downward_rounded,
              color: tint,
              size: 20,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${entry['change_type']}',
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${entry['reference_type']}  ·  ${fmtDate(entry['recorded_at']?.toString())}',
                  style: AppTypography.labelSmall.copyWith(
                    color: c.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          Text(
            '${positive ? '+' : ''}$delta',
            style: AppTypography.numeric(20, color: tint),
          ),
        ],
      ),
    );
  }
}
