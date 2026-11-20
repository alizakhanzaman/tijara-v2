part of '../bundles_list_screen.dart';

/// Tab 1 — active bundles (manual + approved AI).
class _ActiveBundlesTab extends StatefulWidget {
  const _ActiveBundlesTab({super.key});

  @override
  State<_ActiveBundlesTab> createState() => _ActiveBundlesTabState();
}

class _ActiveBundlesTabState extends State<_ActiveBundlesTab>
    with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>> _bundles = [];
  bool _loading = true;
  Object? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final bundles = await bundleService.listBundles();
      if (!mounted) return;
      setState(() {
        _bundles = bundles;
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
    super.build(context);
    if (_loading) return const SkeletonList(itemCount: 5);
    if (_error != null) {
      return ErrorStateView(error: _error!, onRetry: reload);
    }
    return AppRefresh(
      onRefresh: reload,
      child: _bundles.isEmpty
          ? const EmptyState(
              icon: Icons.widgets_outlined,
              title: 'No bundles yet',
              message:
                  'Create one with the + button, or approve an AI suggestion '
                  'from the next tab.',
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                96,
              ),
              itemCount: _bundles.length,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
              itemBuilder: (context, i) =>
                  Entrance(index: i, child: _bundleCard(context, _bundles[i])),
            ),
    );
  }

  Widget _bundleCard(BuildContext context, Map<String, dynamic> b) {
    final c = context.colors;
    final items = (b['bundle_items'] as List?) ?? const [];
    final meta = (b['ai_metadata'] as Map?)?.cast<String, dynamic>();
    return AppCard(
      onTap: () async {
        await context.push('/bundles/${b['bundle_id']}');
        reload();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  b['bundle_name']?.toString() ?? '—',
                  style: AppTypography.titleMedium.copyWith(
                    color: c.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              sourceBadge(b['source']?.toString()),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Text(
                money(b['bundle_price']),
                style: AppTypography.titleMedium.copyWith(color: c.brand),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                '· ${items.length} item${items.length == 1 ? '' : 's'}',
                style: AppTypography.bodySmall.copyWith(color: c.textTertiary),
              ),
            ],
          ),
          if (items.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              bundleItemsSummary(items),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
            ),
          ],
          // AI-mined bundles carry co-purchase metrics; manual bundles don't, so
          // this is hidden for them (no faked explanation).
          if (bundleWhy(meta).isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            WhyBanner(
              reason: bundleWhy(meta),
              footnote: 'Mined from your confirmed order history.',
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tab 2 — AI suggestions
// ---------------------------------------------------------------------------
