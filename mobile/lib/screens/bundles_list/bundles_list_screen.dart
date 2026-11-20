import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../locator.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../../widgets/helpers.dart';
import '../../widgets/motion.dart';
import '../../widgets/ui.dart';

/// Module 8 — Bundles hub. Two tabs:
///   • Bundles     — active bundles (manual + approved AI), CRUD entry points.
///   • Suggestions — AI co-purchase suggestions pending review (approve/reject).
part 'parts/active_tab.dart';
part 'parts/suggestions_tab.dart';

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
        // Tabs on a bone strip under the green bar so the green tab labels
        // stay readable.
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(72),
          child: ColoredBox(
            color: context.colors.background,
            child: TabBar(
              controller: _tabs,
              tabs: const [
                Tab(text: 'Bundles', icon: Icon(Icons.widgets_outlined)),
                Tab(
                  text: 'AI Suggestions',
                  icon: Icon(Icons.auto_awesome_rounded),
                ),
              ],
            ),
          ),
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
