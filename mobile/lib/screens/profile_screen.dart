import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  // Personal name (FE-3) — lives on User, edited alongside the business fields.
  final _fullNameCtrl = TextEditingController();
  final _fields = <String, TextEditingController>{
    'business_name': TextEditingController(),
    'business_type': TextEditingController(),
    'operating_hours': TextEditingController(),
    'city': TextEditingController(),
    'phone_number': TextEditingController(),
  };
  final _labels = const {
    'business_name': 'Business name',
    'business_type': 'Business type',
    'operating_hours': 'Operating hours',
    'city': 'City',
    'phone_number': 'Phone number',
  };
  final _icons = const {
    'business_name': Icons.storefront_outlined,
    'business_type': Icons.category_outlined,
    'operating_hours': Icons.schedule_outlined,
    'city': Icons.location_on_outlined,
    'phone_number': Icons.phone_outlined,
  };

  bool _loading = true;
  bool _saving = false;
  bool _deleting = false;
  Object? _error;
  String _email = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final retailer = await retailerService.getProfile();
      final profile =
          (retailer['profile'] as Map?)?.cast<String, dynamic>() ?? {};
      final user = (retailer['user'] as Map?)?.cast<String, dynamic>() ?? {};
      for (final key in _fields.keys) {
        _fields[key]!.text = (profile[key] as String?) ?? '';
      }
      _email = (user['email'] as String?) ?? '';
      _fullNameCtrl.text = (user['full_name'] as String?) ?? '';
      setState(() => _loading = false);
    } catch (e) {
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final body = _fields.map((k, c) => MapEntry(k, c.text.trim()));
      // FE-3 — include the retailer's own name; the backend routes it to User.
      body['full_name'] = _fullNameCtrl.text.trim();
      await retailerService.updateProfile(body);
      if (mounted) {
        setState(() {}); // refresh header initials/name
        showSuccessCheck(context, message: 'Profile saved');
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteAccount() async {
    final c = context.colors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: c.dangerSurface,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.warning_amber_rounded, color: c.danger, size: 26),
        ),
        title: const Text('Delete account?'),
        content: const Text(
          'Your account will be deactivated and you will be signed out '
          'immediately. Your shop data is preserved, and support can reactivate '
          'the account for you later. Do you want to continue?',
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          AppButton(
            label: 'Delete account',
            kind: AppButtonKind.destructive,
            expand: false,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _deleting = true);
    try {
      await retailerService.deleteAccount();
      // Clear local auth and bounce to login (the token is now revoked anyway).
      await authController.logout();
      if (mounted) context.go('/login');
    } catch (e) {
      if (mounted) {
        showErrorSnack(context, e);
        setState(() => _deleting = false);
      }
    }
  }

  String get _initials {
    final name = _fullNameCtrl.text.trim();
    if (name.isEmpty) return '?';
    final parts = name.split(RegExp(r'\s+'));
    final first = parts.first.characters.first;
    final last = parts.length > 1 ? parts.last.characters.first : '';
    return (first + last).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Retailer profile')),
      // Main action pinned at the bottom so it's never below the fold.
      bottomNavigationBar: (_loading || _error != null)
          ? null
          : StickyActionBar(
              primary: AppButton(
                label: 'Save changes',
                icon: Icons.check_rounded,
                loading: _saving,
                onPressed: _saving ? null : _save,
              ),
            ),
      body: _loading
          ? const _ProfileSkeleton()
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : ListView(
              padding: AppSpacing.screen,
              children: [
                _header(context),
                const SectionHeader('Your details'),
                AppCard(
                  child: Column(
                    children: [
                      TextField(
                        controller: _fullNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Your name',
                          prefixIcon: Icon(Icons.person_outline_rounded),
                        ),
                      ),
                      for (final key in _fields.keys) ...[
                        const SizedBox(height: AppSpacing.md),
                        TextField(
                          controller: _fields[key],
                          decoration: InputDecoration(
                            labelText: _labels[key],
                            prefixIcon: Icon(_icons[key]),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SectionHeader('Appearance'),
                _appearanceSection(context),
                const SizedBox(height: AppSpacing.xl),
                _dangerZone(context),
                const SizedBox(height: AppSpacing.lg),
              ],
            ),
    );
  }

  Widget _header(BuildContext context) {
    final c = context.colors;
    return AppCard(
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: c.brandSurface,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              _initials,
              style: AppTypography.titleLarge.copyWith(color: c.brand),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _fullNameCtrl.text.trim().isEmpty
                      ? 'Your account'
                      : _fullNameCtrl.text.trim(),
                  style: AppTypography.titleMedium.copyWith(
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _email,
                  style: AppTypography.bodySmall.copyWith(
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _appearanceSection(BuildContext context) {
    final c = context.colors;
    return AppCard(
      child: ListenableBuilder(
        listenable: themeController,
        builder: (context, _) {
          final mode = themeController.mode;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.brightness_6_outlined, size: 18, color: c.brand),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'Theme',
                    style: AppTypography.titleSmall.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Follow your device setting, or force light / dark.',
                style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: AppSpacing.md),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text('System'),
                    ),
                    ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                  ],
                  selected: {mode},
                  onSelectionChanged: (s) => themeController.setMode(s.first),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _dangerZone(BuildContext context) {
    final c = context.colors;
    return AppCard(
      borderColor: c.danger.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.gpp_maybe_outlined, size: 18, color: c.danger),
              const SizedBox(width: AppSpacing.sm),
              Text(
                'Danger zone',
                style: AppTypography.titleSmall.copyWith(color: c.danger),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Deleting your account deactivates it and signs you out. '
            'Your shop history is preserved for records.',
            style: AppTypography.bodySmall.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: 'Delete account',
            icon: Icons.delete_outline_rounded,
            kind: AppButtonKind.destructive,
            loading: _deleting,
            onPressed: _deleting ? null : _deleteAccount,
          ),
        ],
      ),
    );
  }
}

class _ProfileSkeleton extends StatelessWidget {
  const _ProfileSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: [
        AppCard(
          child: Row(
            children: const [
              Skeleton.circle(size: 52),
              SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Skeleton(width: 140, height: 15),
                    SizedBox(height: 8),
                    Skeleton(width: 180, height: 12),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppCard(
          child: Column(
            children: List.generate(
              6,
              (_) => const Padding(
                padding: EdgeInsets.only(bottom: AppSpacing.md),
                child: Skeleton(height: 48, radius: 12),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
