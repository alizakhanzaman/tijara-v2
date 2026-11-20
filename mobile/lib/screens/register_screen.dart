import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../locator.dart';
import '../services/auth_service.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/brand.dart';
import '../widgets/ui.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fields = <String, TextEditingController>{
    'email': TextEditingController(),
    'password': TextEditingController(),
    'full_name': TextEditingController(),
    'business_name': TextEditingController(),
    'business_type': TextEditingController(),
    'operating_hours': TextEditingController(),
    'city': TextEditingController(),
    'phone_number': TextEditingController(),
  };
  bool _busy = false;
  bool _obscure = true;
  int _shake = 0;

  final _labels = const {
    'email': 'Email',
    'password': 'Password (min 8, upper/lower/number)',
    'full_name': 'Full name',
    'business_name': 'Business name',
    'business_type': 'Business type',
    'operating_hours': 'Operating hours (e.g. 9am-9pm)',
    'city': 'City',
    'phone_number': 'Phone number',
  };
  final _icons = const {
    'email': Icons.mail_outline_rounded,
    'password': Icons.lock_outline_rounded,
    'full_name': Icons.person_outline_rounded,
    'business_name': Icons.storefront_outlined,
    'business_type': Icons.category_outlined,
    'operating_hours': Icons.schedule_outlined,
    'city': Icons.location_on_outlined,
    'phone_number': Icons.phone_outlined,
  };

  static const _accountKeys = ['email', 'password', 'full_name'];
  static const _businessKeys = [
    'business_name',
    'business_type',
    'operating_hours',
    'city',
    'phone_number',
  ];

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) {
      setState(() => _shake++);
      return;
    }
    setState(() => _busy = true);
    try {
      final body = _fields.map((k, c) => MapEntry(k, c.text.trim()));
      await AuthService(apiClient).registerRetailer(body);
      if (mounted) await _showPendingDialog();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showPendingDialog() async {
    final c = context.colors;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: c.successSurface,
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.mark_email_read_outlined,
            color: c.success,
            size: 26,
          ),
        ),
        title: const Text('Registration submitted'),
        content: const Text(
          'Your account has been created and is awaiting administrator '
          'approval. You\'ll be able to log in once an admin approves it.',
          textAlign: TextAlign.center,
        ),
        actions: [
          AppButton(
            label: 'Back to login',
            onPressed: () {
              Navigator.of(ctx).pop();
              context.go('/login');
            },
          ),
        ],
      ),
    );
  }

  Widget _field(String key) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: TextFormField(
        controller: _fields[key],
        obscureText: key == 'password' && _obscure,
        keyboardType: key == 'email'
            ? TextInputType.emailAddress
            : key == 'phone_number'
            ? TextInputType.phone
            : TextInputType.text,
        decoration: InputDecoration(
          labelText: _labels[key],
          prefixIcon: Icon(_icons[key]),
          suffixIcon: key == 'email'
              ? EmailValidTick(controller: _fields['email']!)
              : key == 'password'
              ? IconButton(
                  tooltip: _obscure ? 'Show password' : 'Hide password',
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () => setState(() => _obscure = !_obscure),
                )
              : null,
        ),
        validator: (v) => (v == null || v.trim().isEmpty)
            ? '${_labels[key]} is required'
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(
        left: AppSpacing.xs,
        bottom: AppSpacing.md,
        top: AppSpacing.sm,
      ),
      child: Text(text, style: AppTypography.eyebrow(color: c.textSecondary)),
    );
    return AuthScaffold(
      title: 'Create your shop account',
      subtitle:
          'New accounts are reviewed by an administrator before first sign-in.',
      art: BrandArtKind.shopfront,
      onBack: _busy ? null : () => context.go('/welcome'),
      footer: Center(
        child: TextButton(
          onPressed: _busy ? null : () => context.go('/login'),
          child: const Text('Already have an account? Log in'),
        ),
      ),
      children: [
        Form(
          key: _formKey,
          child: Shake(
            trigger: _shake,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                label('ACCOUNT'),
                for (final k in _accountKeys) _field(k),
                label('BUSINESS DETAILS'),
                for (final k in _businessKeys) _field(k),
                const SizedBox(height: AppSpacing.sm),
                AppButton(
                  label: 'Create account',
                  loading: _busy,
                  onPressed: _busy ? null : _submit,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
