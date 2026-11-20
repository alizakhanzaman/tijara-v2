import 'package:flutter/material.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/brand.dart';
import '../widgets/ui.dart';

/// The shared "delete conversation?" confirmation dialog. Used by BOTH the
/// conversation-detail trash action and the Conversations-list swipe-to-delete
/// action, so a swipe deletes through the exact same confirmation and never
/// skips it. Returns true only if the retailer confirmed.
Future<bool> confirmDeleteConversationDialog(BuildContext context) async {
  final c = context.colors;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: c.dangerSurface,
          shape: BoxShape.circle,
        ),
        child: Icon(Icons.delete_outline_rounded, color: c.danger, size: 26),
      ),
      title: const Text('Delete conversation?'),
      content: const Text(
        'This removes the chat from your Conversations list. Any orders '
        'placed during it are kept.',
        textAlign: TextAlign.center,
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        AppButton(
          label: 'Delete',
          kind: AppButtonKind.destructive,
          expand: false,
          onPressed: () => Navigator.pop(ctx, true),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Module 5 — read-only chat view of one AgentSession's ConversationLog thread.
class ConversationDetailScreen extends StatefulWidget {
  const ConversationDetailScreen({super.key, required this.sessionId});
  final String sessionId;

  @override
  State<ConversationDetailScreen> createState() =>
      _ConversationDetailScreenState();
}

class _ConversationDetailScreenState extends State<ConversationDetailScreen> {
  Map<String, dynamic>? _session;
  List<Map<String, dynamic>> _logs = [];
  bool _loading = true;
  bool _deleting = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Confirm, then soft-delete this conversation. On success, pop back to the
  /// list with `true` so it refreshes (the chat disappears). Order history is
  /// preserved server-side — surfaced in the dialog copy so it isn't alarming.
  Future<void> _confirmDelete() async {
    if (!await confirmDeleteConversationDialog(context)) return;
    setState(() => _deleting = true);
    try {
      await conversationService.deleteConversation(widget.sessionId);
      if (!mounted) return;
      showSuccessSnack(context, 'Conversation deleted');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      showErrorSnack(context, e);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await conversationService.getConversation(widget.sessionId);
      setState(() {
        _session = res.session;
        _logs = res.logs;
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
    final title = _session == null
        ? 'Conversation'
        : '${_session!['customer_name'] ?? _session!['platform_identifier'] ?? 'Conversation'}';
    return Scaffold(
      appBar: AppBar(
        title: ContextTitle(eyebrow: 'Conversation', title: title),
        actions: [
          if (_session != null)
            Center(
              child: StatusPill.forStatus(
                _session!['status'] as String?,
                dense: true,
              ),
            ),
          if (_session != null)
            IconButton(
              tooltip: 'Delete conversation',
              icon: _deleting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: OnAppBar(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : const Icon(Icons.delete_outline_rounded),
              onPressed: _deleting ? null : _confirmDelete,
            ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : _logs.isEmpty
          ? const EmptyState(
              icon: Icons.chat_bubble_outline_rounded,
              title: 'No messages',
              message: 'This conversation has no messages yet.',
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.xl,
              ),
              itemCount: _logs.length,
              itemBuilder: (context, i) {
                // A real chat feel: each bubble slides in from its own
                // side (customer from the left, agent/system from the
                // right) and fades up, staggered down the thread.
                final sender = '${_logs[i]['sender_type'] ?? ''}'.toUpperCase();
                final isCustomer = sender == 'CUSTOMER';
                return Entrance(
                  index: i,
                  beginOffset: Offset(isCustomer ? -24 : 24, 6),
                  child: _Bubble(log: _logs[i]),
                );
              },
            ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.log});
  final Map<String, dynamic> log;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sender = '${log['sender_type'] ?? ''}'.toUpperCase();
    // CUSTOMER on the left; AGENT/SYSTEM (the shop's AI) on the right.
    final isCustomer = sender == 'CUSTOMER';
    final isSystem = sender == 'SYSTEM';
    final content = '${log['message_content'] ?? ''}';
    // An inbound image event is logged as this placeholder (Module 5 image orders).
    final isImage = content.trim().toLowerCase() == '[image message]';
    final intent = log['intent_classified'];
    final source = log['source'];

    final Color bg = isCustomer
        ? c.surfaceMuted
        : isSystem
        ? c.surfaceMuted
        : c.brand;
    final Color fg = isCustomer
        ? c.textPrimary
        : isSystem
        ? c.textSecondary
        : c.onBrand;
    final align = isCustomer
        ? CrossAxisAlignment.start
        : CrossAxisAlignment.end;
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(AppRadius.lg),
      topRight: const Radius.circular(AppRadius.lg),
      bottomLeft: Radius.circular(isCustomer ? 4 : AppRadius.lg),
      bottomRight: Radius.circular(isCustomer ? AppRadius.lg : 4),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: align,
        children: [
          Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.78,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm + 2,
            ),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: radius,
              border: isCustomer || isSystem
                  ? Border.all(color: c.border)
                  : null,
            ),
            child: isImage
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.image_rounded, size: 18, color: fg),
                      const SizedBox(width: 6),
                      Text(
                        'Photo',
                        style: AppTypography.bodyMedium.copyWith(color: fg),
                      ),
                    ],
                  )
                : Text(
                    content,
                    style: AppTypography.bodyMedium.copyWith(
                      color: fg,
                      height: 1.4,
                    ),
                  ),
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isCustomer && source != null) ...[
                  _sourceTag(context, '$source'),
                  const SizedBox(width: 6),
                ],
                if (intent != null) ...[
                  Text(
                    '$intent',
                    style: AppTypography.labelSmall.copyWith(
                      color: c.textTertiary,
                      fontSize: 10,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  shortDateTime(log['timestamp']),
                  style: AppTypography.labelSmall.copyWith(
                    color: c.textTertiary,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Small provenance tag for an agent reply: where the answer came from.
  Widget _sourceTag(BuildContext context, String source) {
    final (label, tone) = switch (source.toUpperCase()) {
      'KNOWLEDGE_BASE' => ('KB', PillTone.info),
      'AI_AGENT' => ('AI', PillTone.brand),
      'SYSTEM' => ('system', PillTone.neutral),
      _ => (source, PillTone.neutral),
    };
    return StatusPill(label, tone: tone, dense: true, dot: false);
  }
}
