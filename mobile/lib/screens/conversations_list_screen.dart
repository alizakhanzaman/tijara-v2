import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:go_router/go_router.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/brand.dart';
import '../widgets/ui.dart';
import 'conversation_detail_screen.dart' show confirmDeleteConversationDialog;

/// Module 5 — list of the AI Agent's conversations (AgentSessions).
class ConversationsListScreen extends StatefulWidget {
  const ConversationsListScreen({super.key});

  @override
  State<ConversationsListScreen> createState() =>
      _ConversationsListScreenState();
}

class _ConversationsListScreenState extends State<ConversationsListScreen> {
  List<Map<String, dynamic>> _sessions = [];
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
      final sessions = await conversationService.listConversations();
      setState(() {
        _sessions = sessions;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  /// Swipe-to-delete shortcut — goes through the SAME confirmation dialog and
  /// soft-delete endpoint as the detail screen's trash action (a swipe never
  /// skips the confirmation), then reloads so the row drops off.
  Future<void> _swipeDelete(String id) async {
    if (!await confirmDeleteConversationDialog(context)) return;
    try {
      await conversationService.deleteConversation(id);
      if (!mounted) return;
      showSuccessSnack(context, 'Conversation deleted');
      _load();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const BrandedTitle('Conversations')),
      body: _loading
          ? const SkeletonList(itemCount: 7)
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : AppRefresh(
              onRefresh: _load,
              child: _sessions.isEmpty
                  ? const EmptyState(
                      icon: Icons.forum_outlined,
                      title: 'No conversations yet',
                      message:
                          'When customers message the AI agent on WhatsApp or '
                          'Instagram, their chats appear here.',
                    )
                  : SlidableAutoCloseBehavior(
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg,
                          AppSpacing.sm,
                          AppSpacing.lg,
                          AppSpacing.xl,
                        ),
                        itemCount: _sessions.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppSpacing.md),
                        itemBuilder: (context, i) {
                          final id = '${_sessions[i]['session_id']}';
                          return Entrance(
                            index: i,
                            child: Slidable(
                              key: ValueKey(id),
                              groupTag: 'conversations',
                              // Horizontal-only: the vertical scroll and the row
                              // tap (open chat) are untouched; a swipe reveals a
                              // Delete action.
                              endActionPane: ActionPane(
                                motion: const DrawerMotion(),
                                extentRatio: 0.28,
                                children: [
                                  SlidableAction(
                                    onPressed: (_) => _swipeDelete(id),
                                    backgroundColor: context.colors.danger,
                                    foregroundColor: AppColorsX.onColor(
                                      context.colors.danger,
                                    ),
                                    icon: Icons.delete_outline_rounded,
                                    label: 'Delete',
                                    borderRadius: AppRadius.lgAll,
                                  ),
                                ],
                              ),
                              child: _SessionRow(
                                session: _sessions[i],
                                onTap: () async {
                                  // Await the detail screen; if the chat was
                                  // deleted there, reload so it drops off.
                                  await context.push('/conversations/$id');
                                  if (mounted) _load();
                                },
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
    );
  }
}

/// Platform avatar — a tinted circle carrying the channel icon.
class PlatformAvatar extends StatelessWidget {
  const PlatformAvatar({super.key, required this.platform, this.size = 44});
  final String? platform;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: c.brandSurface, shape: BoxShape.circle),
      child: Icon(platformIcon(platform), color: c.brand, size: size * 0.5),
    );
  }
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({required this.session, required this.onTap});
  final Map<String, dynamic> session;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = session;
    final count = (s['message_count'] as num?)?.toInt() ?? 0;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onTap,
      child: Row(
        children: [
          PlatformAvatar(platform: s['platform'] as String?),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${s['customer_name'] ?? s['platform_identifier'] ?? '—'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$count message${count == 1 ? '' : 's'} · ${timeAgo(s['last_activity_at'])}',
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
          StatusPill.forStatus(s['status'] as String?, dense: true),
        ],
      ),
    );
  }
}
