import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

/// Module 8 — Bundles hub. Two tabs:
///   • Bundles     — active bundles (manual + approved AI), CRUD entry points.
///   • Suggestions — AI co-purchase suggestions pending review (approve/reject).
class BundlesListScreen extends StatefulWidget {
  const BundlesListScreen({super.key, this.initialTab = 0});

  /// 0 = Bundles, 1 = Suggestions (the /bundles/suggestions route lands here).
  final int initialTab;

  @override
  State<BundlesListScreen> createState() => _BundlesListScreenState();
}

class _BundlesListScreenState extends State<BundlesListScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _bundlesKey = GlobalKey<_ActiveBundlesTabState>();

  @override
  void initState() {
    super.initState();
    _tabs = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
    // Rebuild so the FAB shows only on the Bundles tab.
    _tabs.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bundles'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Bundles', icon: Icon(Icons.widgets_outlined)),
            Tab(text: 'AI Suggestions', icon: Icon(Icons.auto_awesome_rounded)),
          ],
        ),
      ),
      floatingActionButton: _tabs.index == 0
          ? FloatingActionButton.extended(
              onPressed: () async {
                await context.push('/bundles/new');
                _bundlesKey.currentState?.reload();
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('New bundle'),
            )
          : null,
      body: TabBarView(
        controller: _tabs,
        children: [
          _ActiveBundlesTab(key: _bundlesKey),
          _SuggestionsTab(onApproved: () => _bundlesKey.currentState?.reload()),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared bits
// ---------------------------------------------------------------------------

/// A small chip marking a bundle's origin (manual vs AI-mined).
Widget sourceBadge(String? source) {
  final ai = (source ?? '').toUpperCase() == 'AI_GENERATED';
  return StatusPill(
    ai ? 'AI' : 'Manual',
    tone: ai ? PillTone.brand : PillTone.neutral,
    icon: ai ? Icons.auto_awesome_rounded : Icons.person_outline_rounded,
    dense: true,
  );
}

/// "Rice ×1 · Sugar ×2" from a bundle's items.
String bundleItemsSummary(List items) {
  return items
      .map((raw) {
        final it = Map<String, dynamic>.from(raw as Map);
        final product = (it['product'] as Map?)?.cast<String, dynamic>();
        final name = product?['product_name']?.toString() ?? '—';
        final qty = (it['quantity'] as num?)?.toInt() ?? 1;
        return '$name ×$qty';
      })
      .join(' · ');
}

/// Translate the Apriori ai_metadata into a plain-language "why" sentence.
/// Deterministic and figure-based (same spirit as the promotion rationale text) —
/// returns '' when there's no metadata, e.g. a retailer-authored MANUAL bundle,
/// so callers can hide the "why" affordance rather than fake an explanation.
String bundleWhy(Map<String, dynamic>? meta) {
  if (meta == null) return '';
  final support = (meta['support'] as num?)?.toDouble();
  final confidence = (meta['confidence'] as num?)?.toDouble();
  final lift = (meta['lift'] as num?)?.toDouble();
  final orders = (meta['order_count'] as num?)?.toInt();
  final parts = <String>[];
  if (support != null) {
    parts.add('Bought together in ${(support * 100).round()}% of orders');
  }
  if (confidence != null) {
    parts.add('confidence ${confidence.toStringAsFixed(2)}');
  }
  if (lift != null) {
    parts.add('${lift.toStringAsFixed(1)}× more often than by chance');
  }
  var s = parts.join(' · ');
  if (orders != null) {
    s += s.isEmpty ? '' : ' ';
    s += '(seen in $orders order${orders == 1 ? '' : 's'})';
  }
  return s;
}

// ---------------------------------------------------------------------------
// Tab 1 — active bundles
// ---------------------------------------------------------------------------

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
