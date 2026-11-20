import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/motion.dart';
import '../widgets/brand.dart';
import '../widgets/ui.dart';

/// The "More" tab — a grouped index of the secondary destinations that don't
/// live in the bottom bar, plus account settings and log out.
class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(title: const BrandedTitle('More')),
      body: ListView(
        padding: AppSpacing.screen,
        children: [
          const SectionHeader(
            'Business',
            padding: EdgeInsets.only(bottom: AppSpacing.sm),
          ),
          _hint(context, 'Your sales, stock outlook and suppliers'),
          Entrance(
            index: 0,
            child: _group(context, const [
              _Dest(
                '/analytics',
                Icons.bar_chart_rounded,
                'Analytics',
                'Sales KPIs & trends',
              ),
              _Dest(
                '/forecasting/recommendations',
                Icons.insights_rounded,
                'Demand forecasting',
                'Restocking recommendations',
              ),
              _Dest(
                '/vendors',
                Icons.local_shipping_rounded,
                'Vendors',
                'Manage suppliers & offers',
              ),
              _Dest(
                '/vendors/recommendations',
                Icons.recommend_rounded,
                'Vendor recommendations',
                'AI supplier picks',
              ),
              _Dest(
                '/vendor-eval-config',
                Icons.tune_rounded,
                'Evaluation weights',
                'Cost / quality / delivery',
              ),
            ]),
          ),
          const SectionHeader('Grow sales'),
          _hint(context, 'Promote products and run offers'),
          Entrance(
            index: 1,
            child: _group(context, const [
              _Dest(
                '/marketing',
                Icons.auto_awesome_rounded,
                'AI Marketing',
                'Captions & promo images',
              ),
              _Dest(
                '/bundles',
                Icons.widgets_rounded,
                'Bundles',
                'Manual & AI-suggested combos',
              ),
              _Dest(
                '/promotions',
                Icons.local_offer_rounded,
                'Promotions',
                'Discounts & clearance',
              ),
            ]),
          ),
          const SectionHeader('Shop & account'),
          _hint(context, 'Set up your shop, channels and preferences'),
          Entrance(
            index: 2,
            child: _group(context, const [
              _Dest(
                '/onboarding',
                Icons.rocket_launch_rounded,
                'Setup guide',
                'Shop, brand, channels & first product',
              ),
              _Dest(
                '/shop',
                Icons.storefront_rounded,
                'Shop setup',
                'Your storefront',
              ),
              _Dest(
                '/channels',
                Icons.hub_rounded,
                'Connect channels',
                'WhatsApp & Instagram',
              ),
              _Dest(
                '/agent-settings',
                Icons.smart_toy_outlined,
                'Agent settings',
                'Session expiry & cancellation window',
              ),
              _Dest(
                '/brand-settings',
                Icons.palette_outlined,
                'Brand settings',
                'Accent colour & logo for marketing',
              ),
              _Dest(
                '/notifications',
                Icons.notifications_rounded,
                'Notifications',
                'Stock & order alerts',
              ),
              _Dest(
                '/profile',
                Icons.person_rounded,
                'Retailer profile',
                'Your details & appearance',
              ),
            ]),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: 'Log out',
            icon: Icons.logout_rounded,
            kind: AppButtonKind.secondary,
            onPressed: () async {
              await authController.logout();
              if (context.mounted) context.go('/login');
            },
          ),
          const SizedBox(height: AppSpacing.xl),
          Center(
            child: Text(
              'Tijara · retailer',
              style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
      ),
    );
  }

  /// One-line plain-language description under a section title.
  Widget _hint(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(left: AppSpacing.xs, bottom: AppSpacing.sm),
    child: Text(
      text,
      style: AppTypography.bodySmall.copyWith(
        color: context.colors.textSecondary,
      ),
    ),
  );

  Widget _group(BuildContext context, List<_Dest> dests) {
    final c = context.colors;
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < dests.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                color: c.divider,
                indent: 64,
                endIndent: AppSpacing.md,
              ),
            _NavRow(dest: dests[i]),
          ],
        ],
      ),
    );
  }
}

class _Dest {
  const _Dest(this.route, this.icon, this.title, this.subtitle);
  final String route;
  final IconData icon;
  final String title;
  final String subtitle;
}

class _NavRow extends StatelessWidget {
  const _NavRow({required this.dest});
  final _Dest dest;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      onTap: () => context.push(dest.route),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: c.brandSurface,
                borderRadius: AppRadius.mdAll,
              ),
              child: Icon(dest.icon, size: 19, color: c.brand),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dest.title,
                    style: AppTypography.titleSmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  Text(
                    dest.subtitle,
                    style: AppTypography.labelSmall.copyWith(
                      color: c.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: c.textTertiary),
          ],
        ),
      ),
    );
  }
}
