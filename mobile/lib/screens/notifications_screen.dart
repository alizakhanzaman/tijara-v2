import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_theme.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  bool _unreadOnly = false;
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
      final items = await notificationService.listNotifications(
        isRead: _unreadOnly ? false : null,
      );
      // Unread first (backend returns newest-first within that).
      items.sort((a, b) {
        final ar = a['is_read'] == true ? 1 : 0;
        final br = b['is_read'] == true ? 1 : 0;
        return ar - br;
      });
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _markRead(String id) async {
    try {
      await notificationService.markRead(id);
      await _load();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          OnAppBar(
            child: Row(
              children: [
                Text(
                  'Unread only',
                  style: AppTypography.labelMedium.copyWith(
                    color: AppTheme.appBarFg(c),
                  ),
                ),
                Switch(
                  value: _unreadOnly,
                  onChanged: (v) {
                    setState(() => _unreadOnly = v);
                    _load();
                  },
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
            ),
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
                      icon: Icons.notifications_none_rounded,
                      title: _unreadOnly
                          ? 'No unread alerts'
                          : 'No notifications',
                      message: _unreadOnly
                          ? 'You\'re all caught up.'
                          : 'Low-stock, out-of-stock demand, forecast and order '
                                'alerts will appear here.',
                    )
                  : SlidableAutoCloseBehavior(
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg,
                          AppSpacing.sm,
                          AppSpacing.lg,
                          AppSpacing.xl,
                        ),
                        itemCount: _items.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (context, i) {
                          final item = _items[i];
                          final id = item['notification_id'].toString();
                          final unread = item['is_read'] != true;
                          Widget row = _NotificationRow(
                            item: item,
                            onMarkRead: () => _markRead(id),
                          );
                          // Swipe-to-mark-read is a shortcut for the inline
                          // "Mark read" button — only for unread rows, and only
                          // a horizontal gesture (tap + vertical scroll intact).
                          if (unread) {
                            row = Slidable(
                              key: ValueKey(id),
                              groupTag: 'notifications',
                              endActionPane: ActionPane(
                                motion: const DrawerMotion(),
                                extentRatio: 0.32,
                                children: [
                                  SlidableAction(
                                    onPressed: (_) => _markRead(id),
                                    backgroundColor: context.colors.success,
                                    foregroundColor: AppColorsX.onColor(
                                      context.colors.success,
                                    ),
                                    icon: Icons.done_all_rounded,
                                    label: 'Mark read',
                                    borderRadius: AppRadius.lgAll,
                                  ),
                                ],
                              ),
                              child: row,
                            );
                          }
                          return Entrance(index: i, child: row);
                        },
                      ),
                    ),
            ),
    );
  }
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({required this.item, required this.onMarkRead});
  final Map<String, dynamic> item;
  final VoidCallback onMarkRead;

  ({IconData icon, PillTone tone}) _kind(String? type) => switch (type) {
    'LOW_STOCK' => (icon: Icons.warning_amber_rounded, tone: PillTone.warning),
    'OUT_OF_STOCK' => (
      icon: Icons.remove_shopping_cart_rounded,
      tone: PillTone.danger,
    ),
    // Module 9 — proactive demand-forecast stock-out warning.
    'FORECAST_ALERT' => (
      icon: Icons.trending_down_rounded,
      tone: PillTone.warning,
    ),
    'ORDER' => (icon: Icons.receipt_long_rounded, tone: PillTone.info),
    _ => (icon: Icons.notifications_rounded, tone: PillTone.neutral),
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final unread = item['is_read'] != true;
    final kind = _kind(item['notification_type']?.toString());
    final (Color surf, Color fg) = switch (kind.tone) {
      PillTone.warning => (c.warningSurface, c.warning),
      PillTone.danger => (c.dangerSurface, c.danger),
      PillTone.info => (c.infoSurface, c.info),
      _ => (c.surfaceMuted, c.textSecondary),
    };
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      color: unread ? null : c.surfaceMuted,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: surf,
              borderRadius: AppRadius.mdAll,
            ),
            child: Icon(kind.icon, size: 19, color: fg),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['message']?.toString() ?? '',
                  style: AppTypography.bodyMedium.copyWith(
                    color: unread ? c.textPrimary : c.textSecondary,
                    fontWeight: unread ? FontWeight.w600 : FontWeight.w400,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      timeAgo(item['created_at']),
                      style: AppTypography.labelSmall.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                    const Spacer(),
                    if (unread)
                      GestureDetector(
                        onTap: onMarkRead,
                        child: Text(
                          'Mark read',
                          style: AppTypography.labelMedium.copyWith(
                            color: c.brand,
                          ),
                        ),
                      )
                    else
                      Icon(Icons.done_all_rounded, size: 16, color: c.success),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
