import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../locator.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../../widgets/helpers.dart';
import '../../widgets/motion.dart';
import '../../widgets/brand.dart';
import '../../widgets/ui.dart';

part 'parts/sections.dart';
part 'parts/widgets.dart';

/// Home — "Modern Bazaar": a green jaali hero with a time-based greeting and
/// an awning edge, then the setup nudge, KPI cards (big Fraunces figures,
/// vermillion only for low stock), circular quick actions and, when a real
/// restocking recommendation exists, "Today's AI insight".
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  Map<String, dynamic>? _profile;
  bool _loading = true;
  Object? _error;

  int _totalProducts = 0;
  int _lowStock = 0;
  int _unread = 0;
  num _revenue = 0;
  int _orderCount = 0;
  bool _analyticsLoaded = false;
  // "Today's AI insight": the top existing restocking recommendation
  // (Module 9). Null → the card is hidden; nothing is ever invented.
  Map<String, dynamic>? _insight;
  // Onboarding nudge — shown while the shop or first product is missing.
  bool _hasShop = true;
  bool _setupDismissed = false;
  bool get _setupIncomplete =>
      !_setupDismissed && (!_hasShop || _totalProducts == 0);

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
      // Profile is required (drives the greeting); the rest is best-effort so a
      // single failing stat never blocks the whole dashboard.
      final p = await retailerService.getProfile();
      int total = 0, low = 0, unread = 0;
      try {
        final products = await productService.listProducts();
        total = products.length;
        low = products.where((pr) {
          final qty = (pr['stock_quantity'] as num?)?.toInt() ?? 0;
          final th = (pr['low_stock_threshold'] as num?)?.toInt() ?? 0;
          return qty <= th;
        }).length;
      } catch (_) {}
      try {
        unread = await notificationService.unreadCount();
      } catch (_) {}
      bool hasShop = true;
      try {
        await shopService.getShop(); // 404 (no shop yet) → onboarding nudge
      } catch (_) {
        hasShop = false;
      }
      num revenue = 0;
      int orders = 0;
      bool analyticsOk = false;
      try {
        final kpis = await analyticsService.getKpis();
        revenue = (kpis['total_revenue'] as num?) ?? 0;
        orders = ((kpis['order_count'] as num?) ?? 0).toInt();
        analyticsOk = true;
      } catch (_) {}
      Map<String, dynamic>? insight;
      try {
        final recs = await forecastingService.listRecommendations();
        // Only something actually worth acting on: a positive reorder
        // quantity (a "reorder 0" recommendation means stock is fine).
        for (final r in recs) {
          final q = num.tryParse('${r['suggested_quantity'] ?? ''}') ?? 0;
          if (q > 0) {
            insight = r;
            break;
          }
        }
      } catch (_) {}
      setState(() {
        _insight = insight;
        _profile = p;
        _totalProducts = total;
        _lowStock = low;
        _unread = unread;
        _revenue = revenue;
        _orderCount = orders;
        _analyticsLoaded = analyticsOk;
        _hasShop = hasShop;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  String get _businessName {
    final profile = _profile?['profile'] as Map?;
    return (profile?['business_name'] as String?) ?? 'Your shop';
  }

  /// The retailer's first name for the greeting (profile → login cache).
  String get _firstName {
    final user = _profile?['user'] as Map?;
    final full = (user?['full_name'] as String?)?.trim();
    final name = (full == null || full.isEmpty)
        ? authController.fullName
        : full;
    return name.split(RegExp(r'\s+')).first;
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        body: AppRefresh(
          onRefresh: _load,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _hero(context),
              if (_loading)
                const _DashboardSkeleton()
              else if (_error != null)
                SizedBox(
                  height: 360,
                  child: ErrorStateView(error: _error!, onRetry: _load),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    AppSpacing.xxl,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_setupIncomplete) ...[
                        _setupCard(context),
                        const SizedBox(height: AppSpacing.lg),
                      ],
                      _kpis(context),
                      if (_lowStock > 0) ...[
                        const SizedBox(height: AppSpacing.md),
                        InfoBanner(
                          tone: PillTone.warning,
                          message:
                              '$_lowStock product${_lowStock == 1 ? '' : 's'} at or below '
                              'the low-stock threshold — review your catalog.',
                          trailing: TextButton(
                            onPressed: () => context.go('/products'),
                            child: const Text('View'),
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.xl),
                      _sectionLabel(
                        'QUICK ACTIONS',
                        action: 'VIEW ALL',
                        onAction: () => context.go('/more'),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _quickActions(context),
                      if (_insight != null) ...[
                        const SizedBox(height: AppSpacing.xl),
                        _sectionLabel("TODAY'S AI INSIGHT"),
                        const SizedBox(height: AppSpacing.md),
                        _insightCard(context, _insight!),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Guided-onboarding nudge — appears while the shop or first product is
  /// missing. Opens the wizard; dismissible for the session.

  /// `setState` for the part-file extensions (setState itself is protected).
  void _set(VoidCallback fn) => setState(fn);
}
