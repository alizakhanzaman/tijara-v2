import 'package:flutter/material.dart';

import '../locator.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/motion.dart';
import '../widgets/ui.dart';

/// Module 5 — retailer-configurable AI Agent timing settings:
///  • Session / draft expiry (5–120 min) — how long a conversation + its order
///    draft stay open before the agent treats them as lapsed.
///  • Post-order cancellation window (0–72 h) — how long a customer may cancel a
///    confirmed order through the agent (0 disables it).
///
/// Bounds are enforced by the sliders here AND server-side, so a retailer can't
/// misconfigure something that breaks the ordering flow.
class AgentSettingsScreen extends StatefulWidget {
  const AgentSettingsScreen({super.key});

  @override
  State<AgentSettingsScreen> createState() => _AgentSettingsScreenState();
}

class _AgentSettingsScreenState extends State<AgentSettingsScreen> {
  static const _sessionMin = 5;
  static const _sessionMax = 120;
  static const _cancelMin = 0;
  static const _cancelMax = 72;

  bool _loading = true;
  bool _saving = false;
  Object? _error;

  int _sessionExpiry = 30;
  int _cancelWindow = 24;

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
      final s = await retailerService.getAgentSettings();
      setState(() {
        _sessionExpiry = ((s['session_expiry_minutes'] as num?)?.toInt() ?? 30)
            .clamp(_sessionMin, _sessionMax);
        _cancelWindow =
            ((s['cancellation_window_hours'] as num?)?.toInt() ?? 24).clamp(
              _cancelMin,
              _cancelMax,
            );
        _loading = false;
      });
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
      await retailerService.updateAgentSettings({
        'session_expiry_minutes': _sessionExpiry,
        'cancellation_window_hours': _cancelWindow,
      });
      if (mounted) showSuccessCheck(context, message: 'Settings saved');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Agent settings')),
      // Main action pinned at the bottom so it's never below the fold.
      bottomNavigationBar: (_loading || _error != null)
          ? null
          : StickyActionBar(
              primary: AppButton(
                label: 'Save settings',
                icon: Icons.check_rounded,
                loading: _saving,
                onPressed: _saving ? null : _save,
              ),
            ),
      body: _loading
          ? const _SettingsSkeleton()
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : ListView(
              padding: AppSpacing.screen,
              children: [
                const InfoBanner(
                  tone: PillTone.info,
                  message:
                      'Control how the AI agent handles timing on WhatsApp / '
                      'Instagram — how long chats and order drafts stay open, and '
                      'how long customers can cancel a confirmed order.',
                ),
                const SizedBox(height: AppSpacing.lg),

                const SectionHeader('Session & draft expiry'),
                _SliderCard(
                  icon: Icons.timer_outlined,
                  valueLabel: '$_sessionExpiry min',
                  // Live plain-language consequence — updates as the slider drags
                  // (this string is recomputed on each setState).
                  helper:
                      'Conversations go idle after $_sessionExpiry minutes of '
                      'inactivity — the chat and any unconfirmed order draft '
                      'reset, and the customer starts fresh next time.',
                  value: _sessionExpiry.toDouble(),
                  min: _sessionMin.toDouble(),
                  max: _sessionMax.toDouble(),
                  // 5-minute steps across 5–120.
                  divisions: (_sessionMax - _sessionMin) ~/ 5,
                  boundsLabel: '$_sessionMin–$_sessionMax min',
                  onChanged: _saving
                      ? null
                      : (v) => setState(() => _sessionExpiry = v.round()),
                ),

                const SectionHeader('Order cancellation window'),
                _SliderCard(
                  icon: Icons.cancel_schedule_send_outlined,
                  valueLabel: _cancelWindow == 0
                      ? 'Disabled'
                      : '$_cancelWindow ${_cancelWindow == 1 ? 'hour' : 'hours'}',
                  // Live plain-language consequence — updates as the slider drags,
                  // with a distinct sentence when dragged to 0 (cancellation off).
                  helper: _cancelWindow == 0
                      ? 'Customers won\'t be able to cancel orders after '
                            'confirming — they\'ll be told to contact you directly.'
                      : 'Customers can cancel a confirmed order up to $_cancelWindow '
                            '${_cancelWindow == 1 ? 'hour' : 'hours'} after placing '
                            'it — stock is restored automatically and you\'re '
                            'notified.',
                  value: _cancelWindow.toDouble(),
                  min: _cancelMin.toDouble(),
                  max: _cancelMax.toDouble(),
                  divisions: _cancelMax - _cancelMin, // 1-hour steps
                  boundsLabel: '0 (off) – $_cancelMax h',
                  onChanged: _saving
                      ? null
                      : (v) => setState(() => _cancelWindow = v.round()),
                ),

                const SizedBox(height: AppSpacing.lg),
              ],
            ),
    );
  }
}

/// A labeled slider inside a card: current value headline + a slider + helper text.
class _SliderCard extends StatelessWidget {
  const _SliderCard({
    required this.icon,
    required this.valueLabel,
    required this.helper,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.boundsLabel,
    required this.onChanged,
  });

  final IconData icon;
  final String valueLabel;
  final String helper;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String boundsLabel;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: c.brandSurface,
                  borderRadius: AppRadius.mdAll,
                ),
                child: Icon(icon, color: c.brand, size: 20),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  valueLabel,
                  style: AppTypography.numeric(22, color: c.textPrimary),
                ),
              ),
              Text(
                boundsLabel,
                style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
              ),
            ],
          ),
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: valueLabel,
            onChanged: onChanged,
          ),
          Text(
            helper,
            style: AppTypography.bodySmall.copyWith(
              color: c.textSecondary,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSkeleton extends StatelessWidget {
  const _SettingsSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: const [
        Skeleton(height: 60, radius: 12),
        SizedBox(height: AppSpacing.xl),
        Skeleton(width: 160, height: 14),
        SizedBox(height: AppSpacing.md),
        Skeleton(height: 150, radius: 16),
        SizedBox(height: AppSpacing.xl),
        Skeleton(width: 180, height: 14),
        SizedBox(height: AppSpacing.md),
        Skeleton(height: 150, radius: 16),
      ],
    );
  }
}
