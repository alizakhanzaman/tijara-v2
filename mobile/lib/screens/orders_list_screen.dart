import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/brand.dart';
import '../widgets/ui.dart';
import 'conversations_list_screen.dart' show PlatformAvatar;

/// Module 5 — retailer's orders + pending drafts, most recent first.
class OrdersListScreen extends StatefulWidget {
  const OrdersListScreen({super.key});

  @override
  State<OrdersListScreen> createState() => _OrdersListScreenState();
}

class _OrdersListScreenState extends State<OrdersListScreen> {
  List<Map<String, dynamic>> _items = [];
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
      final res = await orderService.listOrders();
      // Merge orders + pending drafts, newest first (each row carries its `type`).
      final merged = [...res.orders, ...res.drafts]
        ..sort((a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
      setState(() {
        _items = merged;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _newManualOrder() async {
    // Module 4 FE-6 — log a walk-in / phone sale. Refresh on return.
    final created = await context.push<bool>('/orders/manual');
    if (created == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const BrandedTitle('Orders'),
        actions: [
          IconButton(
            tooltip: 'New manual order',
            icon: const Icon(Icons.add_rounded),
            onPressed: _newManualOrder,
          ),
        ],
      ),
      body: _loading
          ? const SkeletonList(itemCount: 7)
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : AppRefresh(
              onRefresh: _load,
              child: _items.isEmpty
                  ? EmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: 'No orders yet',
                      message:
                          'Orders confirmed by the AI agent on WhatsApp/Instagram '
                          'appear here — or log a walk-in sale yourself.',
                      actionLabel: 'New manual order',
                      onAction: _newManualOrder,
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.sm,
                        AppSpacing.lg,
                        AppSpacing.xl,
                      ),
                      itemCount: _items.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.md),
                      itemBuilder: (context, i) => Entrance(
                        index: i,
                        child: _OrderRow(
                          item: _items[i],
                          onTap: () async {
                            final it = _items[i];
                            final isDraft = it['type'] == 'draft';
                            final id = isDraft
                                ? it['draft_id']
                                : it['order_id'];
                            await context.push(
                              isDraft ? '/orders/draft/$id' : '/orders/$id',
                            );
                            _load();
                          },
                        ),
                      ),
                    ),
            ),
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({required this.item, required this.onTap});
  final Map<String, dynamic> item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDraft = item['type'] == 'draft';
    final count = (item['item_count'] as num?)?.toInt() ?? 0;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onTap,
      child: Row(
        children: [
          PlatformAvatar(platform: item['platform'] as String?),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        money(item['total_amount']),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.numeric(20, color: c.textPrimary),
                      ),
                    ),
                    if (isDraft) ...[
                      const SizedBox(width: AppSpacing.sm),
                      const StatusPill(
                        'DRAFT',
                        tone: PillTone.info,
                        dense: true,
                        dot: false,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${item['platform_identifier'] ?? '—'} · $count item${count == 1 ? '' : 's'} · ${timeAgo(item['created_at'])}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.labelSmall.copyWith(
                    color: c.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          StatusPill.forStatus(item['status'] as String?, dense: true),
        ],
      ),
    );
  }
}
