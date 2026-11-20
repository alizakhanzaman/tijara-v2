part of '../product_forecast_screen.dart';

/// Insufficient-data state, stock-out banner, period rows, model footnote.
extension _ForecastStates on _ProductForecastScreenState {
  Widget _insufficientState() {
    final c = context.colors;
    final points = _dataPoints;
    return AppRefresh(
      onRefresh: _refresh,
      child: LayoutBuilder(
        builder: (context, cons) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: cons.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: c.brandSurface,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Icon(
                        Icons.insights_outlined,
                        size: 34,
                        color: c.brand,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'Not enough sales history yet',
                      textAlign: TextAlign.center,
                      style: AppTypography.titleLarge.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      _insufficientReason ??
                          'Demand forecasting needs at least 10 confirmed sales '
                              'for this product. It switches on automatically once '
                              'enough sales are recorded.',
                      textAlign: TextAlign.center,
                      style: AppTypography.bodyMedium.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                    if (points != null) ...[
                      const SizedBox(height: AppSpacing.lg),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceMuted,
                          borderRadius: AppRadius.pillAll,
                          border: Border.all(color: c.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.timeline_rounded,
                              size: 16,
                              color: c.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '$points / 10 sale records so far',
                              style: AppTypography.labelMedium.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// FE-4 — a prominent warning when current stock won't cover demand over lead.
  Widget _stockoutBanner(Map<String, dynamic> risk) {
    final c = context.colors;
    final stock = risk['current_stock'];
    final demand = num.tryParse(
      '${risk['predicted_demand_during_lead'] ?? ''}',
    );
    final lead = risk['lead_time_days'];
    final shortfall = risk['projected_shortfall'];
    final vendor = risk['vendor_name']?.toString();
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: c.dangerSurface,
        borderRadius: AppRadius.lgAll,
        border: Border.all(color: c.danger.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: c.danger, size: 24),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Risk of stock-out before next restock',
                  style: AppTypography.titleSmall.copyWith(
                    color: c.onDangerSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$stock in stock vs ~${demand ?? '—'} unit(s) of predicted '
                  'demand over the ${lead ?? '—'}-day supplier lead time'
                  '${vendor != null ? ' ($vendor)' : ''}.'
                  '${(shortfall is num && shortfall > 0) ? ' About $shortfall unit(s) short — reorder now.' : ' Reorder now to avoid running out.'}',
                  style: AppTypography.bodySmall.copyWith(
                    color: c.onDangerSurface,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _forecastRow(Map<String, dynamic> f, String perLabel) {
    final c = context.colors;
    final period = f['forecast_period']?.toString() ?? f['period']?.toString();
    final demand = num.tryParse('${f['predicted_demand'] ?? ''}') ?? 0;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.md,
      ),
      child: Row(
        children: [
          Icon(Icons.event_rounded, size: 18, color: c.textTertiary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              _periodLabel(period, perLabel),
              style: AppTypography.bodyMedium.copyWith(color: c.textPrimary),
            ),
          ),
          Text(
            '${_fmt(demand)} units',
            style: AppTypography.titleSmall.copyWith(color: c.brand),
          ),
        ],
      ),
    );
  }

  Widget _modelFootnote(Map<String, dynamic> modelInfo, dynamic dataPoints) {
    final c = context.colors;
    final type = modelInfo['type']?.toString() ?? '';
    final order = modelInfo['order'];
    final method = modelInfo['method']?.toString() ?? '';
    final isArima = type == 'ARIMA';
    final desc = isArima
        ? 'ARIMA${order is List ? '(${order.join(',')})' : ''} · fit on '
              '${dataPoints ?? '—'} sale records'
        : 'Estimated from recent average (not enough signal for ARIMA) · '
              '${dataPoints ?? '—'} sale records';
    return Row(
      children: [
        Icon(Icons.functions_rounded, size: 14, color: c.textTertiary),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            desc,
            style: AppTypography.labelSmall.copyWith(color: c.textTertiary),
          ),
        ),
        if (method.isNotEmpty)
          Text(
            method,
            style: AppTypography.labelSmall.copyWith(
              color: c.textTertiary,
              fontSize: 10,
            ),
          ),
      ],
    );
  }
}
