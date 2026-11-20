import 'package:flutter/material.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/brand.dart';
import '../widgets/ui.dart';

/// Module 5 — order/draft detail: line items, status, origin platform.
class OrderDetailScreen extends StatefulWidget {
  const OrderDetailScreen({super.key, required this.id, required this.isDraft});
  final String id;
  final bool isDraft;

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  Map<String, dynamic>? _data;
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
      final data = widget.isDraft
          ? await orderService.getDraft(widget.id)
          : await orderService.getOrder(widget.id);
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final d = _data;
    final items = (d?['items'] as List?) ?? const [];
    return Scaffold(
      appBar: AppBar(
        title: ContextTitle(
          eyebrow: widget.isDraft ? 'Draft order' : 'Order',
          title:
              '#${widget.id.length > 8 ? widget.id.substring(0, 8).toUpperCase() : widget.id.toUpperCase()}',
        ),
      ),
      body: _loading
          ? const _OrderSkeleton()
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : ListView(
              padding: AppSpacing.screen,
              children: [
                _summaryCard(context, d),
                const SectionHeader('Details'),
                AppCard(
                  child: Column(
                    children: [
                      _kv(
                        context,
                        'Customer',
                        '${d?['customer_name'] ?? d?['platform_identifier'] ?? '—'}',
                      ),
                      _kv(context, 'Placed', shortDateTime(d?['created_at'])),
                      if (widget.isDraft && d?['expires_at'] != null)
                        _kv(
                          context,
                          'Expires',
                          shortDateTime(d?['expires_at']),
                          highlight: true,
                        ),
                    ],
                  ),
                ),
                const SectionHeader('Items'),
                if (items.isEmpty)
                  AppCard(
                    child: Text(
                      'No line items.',
                      style: AppTypography.bodyMedium.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  )
                else
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (var i = 0; i < items.length; i++) ...[
                          if (i > 0) Divider(height: 1, color: c.divider),
                          Entrance(
                            index: i,
                            child: _itemRow(
                              context,
                              Map<String, dynamic>.from(items[i] as Map),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: AppSpacing.lg),
              ],
            ),
    );
  }

  Widget _summaryCard(BuildContext context, Map<String, dynamic>? d) {
    final c = context.colors;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusPill.forStatus(d?['status'] as String?),
              const Spacer(),
              Icon(
                platformIcon(d?['platform'] as String?),
                size: 16,
                color: c.textSecondary,
              ),
              const SizedBox(width: 4),
              Text(
                '${d?['platform'] ?? '—'}',
                style: AppTypography.labelMedium.copyWith(
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text('TOTAL', style: AppTypography.eyebrow(color: c.textSecondary)),
          const SizedBox(height: 2),
          AnimatedCounter(
            value: num.tryParse('${d?['total_amount'] ?? ''}') ?? 0,
            format: money,
            style: AppTypography.numeric(30, color: c.textPrimary),
          ),
        ],
      ),
    );
  }

  Widget _itemRow(BuildContext context, Map<String, dynamic> it) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  it['product_name']?.toString() ?? '—',
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${it['quantity']} × ${money(it['unit_price'])}',
                  style: AppTypography.labelSmall.copyWith(
                    color: c.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          Text(
            money(it['line_total']),
            style: AppTypography.numeric(20, color: c.textPrimary),
          ),
        ],
      ),
    );
  }

  Widget _kv(
    BuildContext context,
    String k,
    String v, {
    bool highlight = false,
  }) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(
              k,
              style: AppTypography.eyebrow(color: c.textSecondary, size: 10),
            ),
          ),
          Expanded(
            child: Text(
              v,
              style: AppTypography.bodyMedium.copyWith(
                color: highlight ? c.warning : c.textPrimary,
                fontWeight: highlight ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderSkeleton extends StatelessWidget {
  const _OrderSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Skeleton(width: 90, height: 22, radius: 999),
              SizedBox(height: 16),
              Skeleton(width: 60, height: 10),
              SizedBox(height: 8),
              Skeleton(width: 130, height: 30),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppCard(
          child: Column(
            children: List.generate(
              3,
              (_) => const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Skeleton(height: 16),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
