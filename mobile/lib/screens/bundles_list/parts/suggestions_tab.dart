part of '../bundles_list_screen.dart';

/// Tab 2 — AI-suggested bundles awaiting approve/reject.
class _SuggestionsTab extends StatefulWidget {
  const _SuggestionsTab({required this.onApproved});

  final VoidCallback onApproved;

  @override
  State<_SuggestionsTab> createState() => _SuggestionsTabState();
}

class _SuggestionsTabState extends State<_SuggestionsTab>
    with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>> _suggestions = [];
  bool _loading = true;
  bool _generating = false;
  Object? _error;
  String? _insufficientReason;

  @override
  bool get wantKeepAlive => true;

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
      final s = await bundleService.listSuggestions();
      if (!mounted) return;
      setState(() {
        _suggestions = s;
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

  Future<void> _generate() async {
    setState(() {
      _generating = true;
      _insufficientReason = null;
    });
    try {
      final result = await bundleService.generateSuggestions();
      final sufficient = result['sufficient_data'] == true;
      if (!sufficient) {
        final reason =
            result['reason']?.toString() ??
            'Not enough order history yet to suggest bundles.';
        if (mounted) {
          setState(() => _insufficientReason = reason);
          showErrorSnack(context, reason);
        }
      } else {
        final created = (result['created'] as List?)?.length ?? 0;
        final skipped = (result['skipped'] as num?)?.toInt() ?? 0;
        if (mounted) {
          showSuccessSnack(
            context,
            created == 0
                ? 'No new suggestions (already up to date)'
                : 'Found $created new suggestion(s)'
                      '${skipped > 0 ? ', $skipped already existed' : ''}',
          );
        }
      }
      await _load();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _approve(Map<String, dynamic> s) async {
    try {
      await bundleService.approveSuggestion(s['bundle_id'].toString());
      if (!mounted) return;
      setState(
        () => _suggestions.removeWhere((x) => x['bundle_id'] == s['bundle_id']),
      );
      showSuccessCheck(context, message: 'Bundle approved');
      widget.onApproved();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _reject(Map<String, dynamic> s) async {
    final c = context.colors;
    // Reject is a hard delete on the backend, so confirm first.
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
          child: Icon(Icons.close_rounded, color: c.danger, size: 26),
        ),
        title: const Text('Reject suggestion?'),
        content: Text(
          'This permanently removes "${s['bundle_name'] ?? 'this suggestion'}". '
          'It may resurface later if the same buying pattern persists.',
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          AppButton(
            label: 'Reject',
            kind: AppButtonKind.destructive,
            expand: false,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await bundleService.rejectSuggestion(s['bundle_id'].toString());
      if (!mounted) return;
      setState(
        () => _suggestions.removeWhere((x) => x['bundle_id'] == s['bundle_id']),
      );
      showSuccessSnack(context, 'Suggestion rejected');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: AppButton(
            label: _generating
                ? 'Analyzing order history…'
                : 'Generate suggestions',
            icon: Icons.auto_awesome_rounded,
            loading: _generating,
            onPressed: _generating ? null : _generate,
          ),
        ),
        Expanded(child: _body()),
      ],
    );
  }

  Widget _body() {
    if (_loading) return const SkeletonList(itemCount: 3, showLeading: false);
    if (_error != null) return ErrorStateView(error: _error!, onRetry: _load);
    if (_suggestions.isEmpty) {
      return AppRefresh(
        onRefresh: _load,
        child: EmptyState(
          icon: _insufficientReason != null
              ? Icons.hourglass_empty_rounded
              : Icons.lightbulb_outline_rounded,
          title: _insufficientReason != null
              ? 'Not enough history yet'
              : 'No pending suggestions',
          message:
              _insufficientReason ??
              'Tap "Generate suggestions" to mine your order history for products '
                  'often bought together.',
        ),
      );
    }
    return AppRefresh(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.xl,
        ),
        itemCount: _suggestions.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
        itemBuilder: (context, i) =>
            Entrance(index: i, child: _suggestionCard(_suggestions[i])),
      ),
    );
  }

  Widget _suggestionCard(Map<String, dynamic> s) {
    final c = context.colors;
    final items = (s['bundle_items'] as List?) ?? const [];
    final meta = (s['ai_metadata'] as Map?)?.cast<String, dynamic>();
    final why = bundleWhy(meta);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  s['bundle_name']?.toString() ?? '—',
                  style: AppTypography.titleMedium.copyWith(
                    color: c.textPrimary,
                  ),
                ),
              ),
              Text(
                money(s['bundle_price']),
                style: AppTypography.titleMedium.copyWith(color: c.brand),
              ),
            ],
          ),
          if (items.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              bundleItemsSummary(items),
              style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
            ),
          ],
          if (why.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            WhyBanner(
              reason: why,
              footnote: 'Mined from your confirmed order history.',
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'Reject',
                  icon: Icons.close_rounded,
                  kind: AppButtonKind.secondary,
                  onPressed: () => _reject(s),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppButton(
                  label: 'Approve',
                  icon: Icons.check_rounded,
                  onPressed: () => _approve(s),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
