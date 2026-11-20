import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../locator.dart';
import '../../theme/app_colors_x.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_typography.dart';
import '../../widgets/helpers.dart';
import '../../widgets/motion.dart';
import '../../widgets/ui.dart';

part 'parts/sections.dart';
part 'parts/widgets.dart';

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
      setState(() {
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

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Home'),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            icon: Badge(
              isLabelVisible: _unread > 0,
              label: Text('$_unread'),
              child: const Icon(Icons.notifications_outlined),
            ),
            onPressed: () async {
              await context.push('/notifications');
              _load();
            },
          ),
        ],
      ),
      body: AppRefresh(
        onRefresh: _load,
        child: _loading
            ? const _DashboardSkeleton()
            : _error != null
            ? ErrorStateView(error: _error!, onRetry: _load)
            : ListView(
                padding: AppSpacing.screen,
                children: [
                  Text(
                    'Welcome back',
                    style: AppTypography.bodyMedium.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  Text(
                    _businessName,
                    style: AppTypography.headlineLarge.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  if (authController.fullName.isNotEmpty)
                    Text(
                      authController.fullName,
                      style: AppTypography.bodySmall.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                  const SizedBox(height: AppSpacing.lg),
                  if (_setupIncomplete) ...[
                    _setupCard(context),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  _kpiGrid(context),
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
                  const SectionHeader('Quick actions'),
                  _quickActions(context),
                  const SizedBox(height: AppSpacing.lg),
                ],
              ),
      ),
    );
  }

  /// Guided-onboarding nudge — appears while the shop or first product is
  /// missing. Opens the wizard; dismissible for the session.

  /// `setState` for the part-file extensions (setState itself is protected).
  void _set(VoidCallback fn) => setState(fn);
}
