import 'package:flutter/material.dart';

import '../core/api_exception.dart';
import '../locator.dart';
import '../theme/app_colors.dart';
import '../theme/app_colors_x.dart';
import '../theme/app_dimens.dart';
import '../theme/app_typography.dart';
import '../widgets/helpers.dart';
import '../widgets/ui.dart';

class VendorEvalConfigScreen extends StatefulWidget {
  const VendorEvalConfigScreen({super.key});

  @override
  State<VendorEvalConfigScreen> createState() => _VendorEvalConfigScreenState();
}

class _VendorEvalConfigScreenState extends State<VendorEvalConfigScreen> {
  final _cost = TextEditingController();
  final _quality = TextEditingController();
  final _delivery = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _usingDefaults = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    for (final c in [_cost, _quality, _delivery]) {
      c.addListener(() => setState(() {}));
    }
    _load();
  }

  @override
  void dispose() {
    _cost.dispose();
    _quality.dispose();
    _delivery.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final config = await vendorService.getEvaluationConfig();
      _cost.text = '${config['cost_weight']}';
      _quality.text = '${config['quality_weight']}';
      _delivery.text = '${config['delivery_weight']}';
      setState(() {
        _usingDefaults = false;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        // No config yet -> show the backend defaults (0.40 / 0.35 / 0.25).
        _cost.text = '0.40';
        _quality.text = '0.35';
        _delivery.text = '0.25';
        setState(() {
          _usingDefaults = true;
          _loading = false;
        });
      } else {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  double? get _c => double.tryParse(_cost.text.trim());
  double? get _q => double.tryParse(_quality.text.trim());
  double? get _d => double.tryParse(_delivery.text.trim());

  double? get _sum =>
      (_c != null && _q != null && _d != null) ? _c! + _q! + _d! : null;

  bool _inRange(double? v) => v != null && v >= 0 && v <= 1;

  bool get _valid =>
      _inRange(_c) &&
      _inRange(_q) &&
      _inRange(_d) &&
      (_sum != null && (_sum! - 1).abs() <= 0.01);

  Future<void> _save() async {
    if (!_valid) {
      showErrorSnack(
        context,
        'Each weight must be 0–1 and the three must sum to 1.0 (±0.01).',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await vendorService.putEvaluationConfig({
        'cost_weight': _c,
        'quality_weight': _q,
        'delivery_weight': _d,
      });
      setState(() => _usingDefaults = false);
      if (mounted) showSuccessSnack(context, 'Evaluation weights saved');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sum = _sum;
    final sumOk = sum != null && (sum - 1).abs() <= 0.01;
    return Scaffold(
      appBar: AppBar(title: const Text('Evaluation weights')),
      body: _loading
          ? const _EvalSkeleton()
          : _error != null
          ? ErrorStateView(error: _error!, onRetry: _load)
          : ListView(
              padding: AppSpacing.screen,
              children: [
                Text(
                  'These weights decide how much cost, quality and delivery '
                  'count toward each vendor\'s composite score. Each is 0–1 '
                  'and the three must add up to 1.0.',
                  style: AppTypography.bodyMedium.copyWith(
                    color: c.textSecondary,
                  ),
                ),
                if (_usingDefaults) ...[
                  const SizedBox(height: AppSpacing.md),
                  const InfoBanner(
                    tone: PillTone.info,
                    message:
                        'No weights saved yet — showing the defaults (0.40 / 0.35 / 0.25).',
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                _proportionBar(context),
                const SizedBox(height: AppSpacing.lg),
                AppCard(
                  child: Column(
                    children: [
                      _weightField(
                        'Cost weight',
                        _cost,
                        _c,
                        AppColors.brand500,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _weightField(
                        'Quality weight',
                        _quality,
                        _q,
                        AppColors.accent400,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _weightField(
                        'Delivery weight',
                        _delivery,
                        _d,
                        AppColors.info,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                _sumCard(context, sum, sumOk),
                const SizedBox(height: AppSpacing.lg),
                AppButton(
                  label: 'Save weights',
                  icon: Icons.check_rounded,
                  loading: _saving,
                  onPressed: (_saving || !_valid) ? null : _save,
                ),
                const SizedBox(height: AppSpacing.lg),
              ],
            ),
    );
  }

  Widget _proportionBar(BuildContext context) {
    final cost = _c ?? 0, qual = _q ?? 0, del = _d ?? 0;
    final total = cost + qual + del;
    int flex(double v) =>
        total <= 0 ? 1 : (v / total * 1000).round().clamp(0, 1000);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: AppRadius.pillAll,
          child: SizedBox(
            height: 14,
            child: Row(
              children: [
                Expanded(
                  flex: flex(cost),
                  child: Container(color: AppColors.brand500),
                ),
                Expanded(
                  flex: flex(qual),
                  child: Container(color: AppColors.accent400),
                ),
                Expanded(
                  flex: flex(del),
                  child: Container(color: AppColors.info),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.lg,
          children: [
            _legend(context, AppColors.brand500, 'Cost'),
            _legend(context, AppColors.accent400, 'Quality'),
            _legend(context, AppColors.info, 'Delivery'),
          ],
        ),
      ],
    );
  }

  Widget _legend(BuildContext context, Color color, String label) {
    final c = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTypography.labelMedium.copyWith(color: c.textSecondary),
        ),
      ],
    );
  }

  Widget _sumCard(BuildContext context, double? sum, bool sumOk) {
    final c = context.colors;
    final tint = sumOk ? c.success : c.danger;
    final surf = sumOk ? c.successSurface : c.dangerSurface;
    return AppCard(
      color: surf,
      borderColor: tint.withValues(alpha: 0.3),
      child: Row(
        children: [
          Icon(
            sumOk ? Icons.check_circle_rounded : Icons.error_rounded,
            color: tint,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sum: ${sum?.toStringAsFixed(2) ?? '—'}',
                  style: AppTypography.titleSmall.copyWith(
                    color: sumOk ? c.onSuccessSurface : c.onDangerSurface,
                  ),
                ),
                Text(
                  sumOk ? 'Valid — adds up to 1.0' : 'Must equal 1.0 (±0.01)',
                  style: AppTypography.bodySmall.copyWith(
                    color: sumOk ? c.onSuccessSurface : c.onDangerSurface,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _weightField(
    String label,
    TextEditingController c,
    double? value,
    Color dot,
  ) {
    final ok = _inRange(value);
    return TextField(
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Padding(
          padding: const EdgeInsets.all(14),
          child: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: dot,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 40,
          minHeight: 40,
        ),
        errorText: c.text.isNotEmpty && !ok ? 'Must be between 0 and 1' : null,
      ),
    );
  }
}

class _EvalSkeleton extends StatelessWidget {
  const _EvalSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppSpacing.screen,
      children: const [
        Skeleton(height: 40, radius: 8),
        SizedBox(height: AppSpacing.lg),
        Skeleton(height: 14, radius: 999),
        SizedBox(height: AppSpacing.lg),
        Skeleton(height: 180, radius: 16),
      ],
    );
  }
}
