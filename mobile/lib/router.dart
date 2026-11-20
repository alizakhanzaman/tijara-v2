import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'locator.dart';
import 'theme/page_transitions.dart';
import 'screens/agent_settings_screen.dart';
import 'screens/analytics/analytics_screen.dart';
import 'screens/brand_settings/brand_settings_screen.dart';
import 'screens/app_shell.dart';
import 'screens/bundle_detail/bundle_detail_screen.dart';
import 'screens/bundles_list/bundles_list_screen.dart';
import 'screens/connect_channels/connect_channels_screen.dart';
import 'screens/conversation_detail_screen.dart';
import 'screens/conversations_list_screen.dart';
import 'screens/dashboard/dashboard_screen.dart';
import 'screens/forgot_password_screen.dart';
import 'screens/login_screen.dart';
import 'screens/manual_order_screen.dart';
import 'screens/marketing_content/marketing_content_screen.dart';
import 'screens/marketing_history_screen.dart';
import 'screens/marketing_hub/marketing_hub_screen.dart';
import 'screens/more_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/onboarding/onboarding_wizard_screen.dart';
import 'screens/order_detail_screen.dart';
import 'screens/orders_list_screen.dart';
import 'screens/product_detail/product_detail_screen.dart';
import 'screens/product_forecast/product_forecast_screen.dart';
import 'screens/product_rollup/product_rollup_screen.dart';
import 'screens/products_list/products_list_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/promotions/promotions_screen.dart';
import 'screens/recommendations_screen.dart';
import 'screens/register_screen.dart';
import 'screens/shop/shop_screen.dart';
import 'screens/vendor_detail/vendor_detail_screen.dart';
import 'screens/vendor_eval_config_screen.dart';
import 'screens/vendor_performance_screen.dart';
import 'screens/vendor_recommendations/vendor_recommendations_screen.dart';
import 'screens/vendors_list_screen.dart';
import 'screens/welcome_screen.dart';

const _publicRoutes = {'/welcome', '/login', '/register', '/forgot-password'};

final _rootNavigatorKey = GlobalKey<NavigatorState>();

/// go_router is used over hand-rolled Navigator 2.0 because the whole app hinges
/// on one rule — "logged in or not" — expressed as a single declarative
/// `redirect` + `refreshListenable`.
///
/// The five core destinations (Home · Catalog · Orders · Chats · More) live in a
/// [StatefulShellRoute] so they share a persistent bottom-nav bar and keep their
/// own navigation stacks. Every *detail* route is declared at the top level
/// (on the root navigator) so it pushes OVER the shell — deeper screens are full
/// screen, the tabs one tap away.
GoRouter buildRouter() {
  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/dashboard',
    refreshListenable: authController,
    redirect: (context, state) {
      final loggedIn = authController.isLoggedIn;
      final onPublic = _publicRoutes.contains(state.matchedLocation);
      // Logged-out users land on the Welcome screen, which links to the
      // existing /login and /register.
      if (!loggedIn && !onPublic) return '/welcome';
      if (loggedIn && onPublic) return '/dashboard';
      return null;
    },
    routes: [
      // ---- Public (top-level, over everything). Crossfade — a directional
      // slide would be wrong for auth/root swaps. ----
      GoRoute(
        path: '/welcome',
        pageBuilder: (_, s) => AppTransitions.fade(s, const WelcomeScreen()),
      ),
      GoRoute(
        path: '/login',
        pageBuilder: (_, s) => AppTransitions.fade(s, const LoginScreen()),
      ),
      GoRoute(
        path: '/register',
        pageBuilder: (_, s) => AppTransitions.fade(s, const RegisterScreen()),
      ),
      GoRoute(
        path: '/forgot-password',
        pageBuilder: (_, s) =>
            AppTransitions.fade(s, const ForgotPasswordScreen()),
      ),

      // ---- The bottom-nav shell: 5 branches, indexed-stack (instant, cheap
      // tab switch that keeps each branch's own stack + scroll state). ----
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/dashboard',
                builder: (_, _) => const DashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/products',
                builder: (_, _) => const ProductsListScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/orders',
                builder: (_, _) => const OrdersListScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/conversations',
                builder: (_, _) => const ConversationsListScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/more', builder: (_, _) => const MoreScreen()),
            ],
          ),
        ],
      ),

      // ---- Detail / secondary routes (top-level → push over the shell).
      // Drill-down (slide-in + fade) for navigational pushes; modal (slide-up)
      // for "create"/entry flows. ----
      GoRoute(
        path: '/profile',
        pageBuilder: (_, s) =>
            AppTransitions.drillDown(s, const ProfileScreen()),
      ),
      GoRoute(
        path: '/shop',
        pageBuilder: (_, s) => AppTransitions.drillDown(s, const ShopScreen()),
      ),
      GoRoute(
        path: '/channels',
        pageBuilder: (_, s) =>
            AppTransitions.drillDown(s, const ConnectChannelsScreen()),
      ),
      GoRoute(
        path: '/agent-settings',
        pageBuilder: (_, s) =>
            AppTransitions.drillDown(s, const AgentSettingsScreen()),
      ),
      GoRoute(
        path: '/brand-settings',
        pageBuilder: (_, s) =>
            AppTransitions.drillDown(s, const BrandSettingsScreen()),
      ),
      GoRoute(
        path: '/notifications',
        pageBuilder: (_, s) =>
            AppTransitions.drillDown(s, const NotificationsScreen()),
      ),
      // Guided onboarding for new retailers (a modal, full-screen flow).
      GoRoute(
        path: '/onboarding',
        pageBuilder: (_, s) =>
            AppTransitions.modal(s, const OnboardingWizardScreen()),
      ),

      // Vendors — literal `/vendors/recommendations` before the `/vendors/:id`
      // group so it's never captured as an id.
      GoRoute(
        path: '/vendors',
        pageBuilder: (_, s) =>
            AppTransitions.drillDown(s, const VendorsListScreen()),
      ),
      GoRoute(
        path: '/vendors/new',
        pageBuilder: (_, s) =>
            AppTransitions.modal(s, const VendorDetailScreen(vendorId: null)),
      ),
      GoRoute(
        path: '/vendors/recommendations',
        pageBuilder: (_, s) =>
            AppTransitions.drillDown(s, const VendorRecommendationsScreen()),
      ),
      GoRoute(
        path: '/vendors/:id',
        pageBuilder: (_, s) => AppTransitions.drillDown(
          s,
          VendorDetailScreen(vendorId: s.pathParameters['id']),
        ),
      ),
      GoRoute(
        path: '/vendor-eval-config',
        pageBuilder: (_, s) =>
            AppTransitions.drillDown(s, const VendorEvalConfigScreen()),
      ),

      // Products.
      GoRoute(
        path: '/products/new',
        pageBuilder: (_, s) =>
            AppTransitions.modal(s, const ProductDetailScreen(productId: null)),
      ),
      GoRoute(
        path: '/products/:id',
        pageBuilder: (_, s) => AppTransitions.drillDown(
          s,
          ProductDetailScreen(productId: s.pathParameters['id']),
        ),
      ),

      // Orders — literal segments before the `/orders/:id` group.
      GoRoute(
        path: '/orders/manual',
        pageBuilder: (_, s) =>
            AppTransitions.modal(s, const ManualOrderScreen()),
      ),
      GoRoute(
        path: '/orders/draft/:id',
        pageBuilder: (_, s) => AppTransitions.drillDown(
          s,
          OrderDetailScreen(id: s.pathParameters['id']!, isDraft: true),
        ),
      ),
      GoRoute(
        path: '/orders/:id',
        pageBuilder: (_, s) => AppTransitions.drillDown(
          s,
          OrderDetailScreen(id: s.pathParameters['id']!, isDraft: false),
        ),
      ),

      // Conversations.
      GoRoute(
        path: '/conversations/:id',
        pageBuilder: (_, s) => AppTransitions.drillDown(
          s,
          ConversationDetailScreen(sessionId: s.pathParameters['id']!),
        ),
      ),

      // Analytics.
      GoRoute(
        path: '/analytics',
        pageBuilder: (_, s) =>
            AppTransitions.drillDown(s, const AnalyticsScreen()),
      ),
      GoRoute(
        path: '/analytics/vendors',
        pageBuilder: (_, s) =>
            AppTransitions.drillDown(s, const VendorPerformanceScreen()),
      ),
      // Parent-level variant roll-up (Module 4 × 6).
      GoRoute(
        path: '/analytics/product/:id',
        pageBuilder: (_, s) => AppTransitions.drillDown(
          s,
          ProductRollupScreen(
            productId: s.pathParameters['id']!,
            productName: s.uri.queryParameters['name'],
          ),
        ),
      ),

      // Marketing.
      GoRoute(
        path: '/marketing',
        pageBuilder: (_, s) =>
            AppTransitions.drillDown(s, const MarketingHistoryScreen()),
      ),
      GoRoute(
        path: '/marketing/new',
        pageBuilder: (_, s) => AppTransitions.modal(
          s,
          MarketingHubScreen(
            initialProductId: s.uri.queryParameters['productId'],
          ),
        ),
      ),
      GoRoute(
        path: '/marketing/content/:id',
        pageBuilder: (_, s) => AppTransitions.drillDown(
          s,
          MarketingContentScreen(contentId: s.pathParameters['id']!),
        ),
      ),

      // Bundles & promotions — literals before `/bundles/:id`.
      GoRoute(
        path: '/bundles',
        pageBuilder: (_, s) =>
            AppTransitions.drillDown(s, const BundlesListScreen()),
      ),
      GoRoute(
        path: '/bundles/new',
        pageBuilder: (_, s) =>
            AppTransitions.modal(s, const BundleDetailScreen(bundleId: null)),
      ),
      GoRoute(
        path: '/bundles/suggestions',
        pageBuilder: (_, s) =>
            AppTransitions.drillDown(s, const BundlesListScreen(initialTab: 1)),
      ),
      GoRoute(
        path: '/bundles/:id',
        pageBuilder: (_, s) => AppTransitions.drillDown(
          s,
          BundleDetailScreen(bundleId: s.pathParameters['id']),
        ),
      ),
      GoRoute(
        path: '/promotions',
        pageBuilder: (_, s) =>
            AppTransitions.drillDown(s, const PromotionsScreen()),
      ),

      // Forecasting — literal `/recommendations` before the `/product/:id` group.
      GoRoute(
        path: '/forecasting/recommendations',
        pageBuilder: (_, s) =>
            AppTransitions.drillDown(s, const RecommendationsScreen()),
      ),
      GoRoute(
        path: '/forecasting/product/:id',
        pageBuilder: (_, s) => AppTransitions.drillDown(
          s,
          ProductForecastScreen(
            productId: s.pathParameters['id']!,
            productName: s.uri.queryParameters['name'],
          ),
        ),
      ),
    ],
  );
}
