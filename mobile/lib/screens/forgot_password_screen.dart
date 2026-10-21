import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../locator.dart';
import '../services/auth_service.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _auth = AuthService(apiClient);
  final _email = TextEditingController();
  final _otp = TextEditingController();
  final _newPassword = TextEditingController();

  bool _codeSent = false;
  bool _busy = false;
  bool _obscure = true;
  int _shake = 0;

  @override
  void dispose() {
    _email.dispose();
    _otp.dispose();
    _newPassword.dispose();
    super.dispose();
  }

  Future<void> _requestCode() async {
    if (_email.text.trim().isEmpty) {
      setState(() => _shake++);
      showErrorSnack(context, 'Enter your email first');
      return;
    }
    setState(() => _busy = true);
    try {
      await _auth.forgotPassword(_email.text.trim());
      setState(() => _codeSent = true);
      if (mounted) {
        showSuccessSnack(
          context,
          'If that email is registered, a 6-digit code has been sent. It expires in 10 minutes.',
        );
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword() async {
    if (_otp.text.trim().length != 6 || _newPassword.text.isEmpty) {
      setState(() => _shake++);
      showErrorSnack(context, 'Enter the 6-digit code and a new password');
      return;
    }
    setState(() => _busy = true);
    try {
      await _auth.resetPassword(
        email: _email.text.trim(),
        otp: _otp.text.trim(),
        newPassword: _newPassword.text,
      );
      if (mounted) {
        showSuccessCheck(context, message: 'Password reset');
        context.go('/login');
      }
    } catch (e) {
      // 400 => invalid/expired OTP. Message comes straight from the backend.
      if (mounted) {
        setState(() => _shake++);
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(title: const Text('Reset password')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: AppSpacing.sm),
                  Center(
                    child: Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: c.brandSurface,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Icon(
                        _codeSent
                            ? Icons.password_rounded
                            : Icons.lock_reset_rounded,
                        color: c.brand,
                        size: 30,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  _StepDots(active: _codeSent ? 1 : 0),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    _codeSent ? 'Enter your code' : 'Forgot your password?',
                    textAlign: TextAlign.center,
                    style: AppTypography.headlineMedium.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    _codeSent
                        ? 'We sent a 6-digit code to ${_email.text.trim()}. It expires in 10 minutes.'
                        : 'Enter your email and we\'ll send a 6-digit reset code.',
                    textAlign: TextAlign.center,
                    style: AppTypography.bodyMedium.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  Shake(
                    trigger: _shake,
                    child: AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _email,
                            enabled: !_codeSent,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Email',
                              prefixIcon: Icon(Icons.mail_outline_rounded),
                            ),
                          ),
                          if (!_codeSent) ...[
                            const SizedBox(height: AppSpacing.md),
                            AppButton(
                              label: 'Send code',
                              loading: _busy,
                              onPressed: _busy ? null : _requestCode,
                            ),
                          ],
                          if (_codeSent) ...[
                            const SizedBox(height: AppSpacing.md),
                            TextField(
                              controller: _otp,
                              keyboardType: TextInputType.number,
                              maxLength: 6,
                              style: AppTypography.headlineMedium.copyWith(
                                letterSpacing: 8,
                                color: c.textPrimary,
                              ),
                              textAlign: TextAlign.center,
                              decoration: const InputDecoration(
                                labelText: '6-digit code',
                                counterText: '',
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            TextField(
                              controller: _newPassword,
                              obscureText: _obscure,
                              decoration: InputDecoration(
                                labelText:
                                    'New password (min 8, upper/lower/number)',
                                prefixIcon: const Icon(
                                  Icons.lock_outline_rounded,
                                ),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscure
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                  onPressed: () =>
                                      setState(() => _obscure = !_obscure),
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            AppButton(
                              label: 'Reset password',
                              loading: _busy,
                              onPressed: _busy ? null : _resetPassword,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            TextButton(
                              onPressed: _busy ? null : _requestCode,
                              child: const Text(
                                'Code expired? Request a new one',
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Center(
                    child: TextButton.icon(
                      onPressed: _busy ? null : () => context.go('/login'),
                      icon: const Icon(Icons.arrow_back_rounded, size: 18),
                      label: const Text('Back to login'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StepDots extends StatelessWidget {
  const _StepDots({required this.active});
  final int active; // 0 or 1

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget seg(bool on) => AnimatedContainer(
      duration: AppMotion.base,
      curve: AppMotion.standard,
      width: on ? 40 : 34,
      height: 5,
      decoration: BoxDecoration(
        color: on ? c.brand : c.border,
        borderRadius: BorderRadius.circular(999),
      ),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        seg(true),
        const SizedBox(width: AppSpacing.sm),
        seg(active >= 1),
      ],
    );
  }
}
