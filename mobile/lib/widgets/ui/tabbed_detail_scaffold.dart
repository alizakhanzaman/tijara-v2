import 'package:flutter/material.dart';

import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';

/// One tab of a [TabbedDetailScaffold].
class DetailTab {
  const DetailTab({
    required this.label,
    required this.children,
    this.icon,
    this.actionBar,
  });

  /// Short label (one or two words).
  final String label;
  final IconData? icon;

  /// The tab's content, laid out as a padded scrolling list.
  final List<Widget> children;

  /// Optional sticky bottom bar shown while this tab is selected (e.g. a
  /// [StickyActionBar] with "Save changes").
  final Widget? actionBar;
}

/// A detail screen with a summary header that scrolls away and a pinned tab
/// bar underneath — "summary first, details on demand".
///
/// Each tab keeps its own scroll position. Use ≤4 tabs with short labels.
/// The app bar is passed in as usual; this only replaces the body (and the
/// bottom bar, which follows the selected tab).
class TabbedDetailScaffold extends StatefulWidget {
  const TabbedDetailScaffold({
    super.key,
    required this.appBar,
    required this.header,
    required this.tabs,
    this.initialIndex = 0,
  });

  final PreferredSizeWidget appBar;

  /// The summary header (usually a [SummaryHeaderCard] plus any banners).
  final Widget header;
  final List<DetailTab> tabs;
  final int initialIndex;

  @override
  State<TabbedDetailScaffold> createState() => _TabbedDetailScaffoldState();
}

class _TabbedDetailScaffoldState extends State<TabbedDetailScaffold>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: widget.tabs.length,
    vsync: this,
    initialIndex: widget.initialIndex.clamp(0, widget.tabs.length - 1),
  );

  @override
  void initState() {
    super.initState();
    // Rebuild when the tab changes so the per-tab sticky bar follows it.
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final current = widget.tabs[_tabs.index];
    return Scaffold(
      appBar: widget.appBar,
      bottomNavigationBar: current.actionBar,
      body: NestedScrollView(
        headerSliverBuilder: (context, _) => [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: widget.header,
            ),
          ),
          SliverOverlapAbsorber(
            handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
            sliver: SliverPersistentHeader(
              pinned: true,
              delegate: _TabBarDelegate(
                TabBar(
                  controller: _tabs,
                  isScrollable: false,
                  indicatorSize: TabBarIndicatorSize.label,
                  indicatorWeight: 3,
                  labelPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                  ),
                  tabs: [
                    for (final t in widget.tabs)
                      Tab(
                        height: 48,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (t.icon != null) ...[
                              Icon(t.icon, size: 18),
                              const SizedBox(width: AppSpacing.xs),
                            ],
                            Flexible(
                              child: Text(
                                t.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                c.background,
              ),
            ),
          ),
        ],
        body: TabBarView(
          controller: _tabs,
          children: [
            for (final t in widget.tabs)
              Builder(
                builder: (context) => CustomScrollView(
                  key: PageStorageKey<String>('tab-${t.label}'),
                  slivers: [
                    SliverOverlapInjector(
                      handle: NestedScrollView.sliverOverlapAbsorberHandleFor(
                        context,
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.md,
                        AppSpacing.lg,
                        AppSpacing.xxl,
                      ),
                      sliver: SliverList.list(children: t.children),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TabBarDelegate extends SliverPersistentHeaderDelegate {
  _TabBarDelegate(this.tabBar, this.background);

  final TabBar tabBar;
  final Color background;

  @override
  double get minExtent => tabBar.preferredSize.height;
  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      ColoredBox(color: background, child: tabBar);

  @override
  bool shouldRebuild(_TabBarDelegate old) =>
      old.tabBar != tabBar || old.background != background;
}
