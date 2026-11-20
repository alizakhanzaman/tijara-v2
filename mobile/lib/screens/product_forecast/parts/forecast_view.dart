part of '../product_forecast_screen.dart';

/// The trained-forecast layout: summary → risk → chart → details on demand.
extension _ForecastView on _ProductForecastScreenState {
  Widget _forecastView(Map<String, dynamic> data) {
    final c = context.colors;
    final forecast = _pts(data['forecast']);
    final history = _pts(data['history']);
    final trainedAt = data['trained_at'];
    final model = (data['model'] as Map?)?.cast<String, dynamic>();
    final params = (model?['model_parameters'] as Map?)
        ?.cast<String, dynamic>();
    final granularity = params?['granularity']?.toString() ?? 'weekly';
    final modelInfo = (params?['model'] as Map?)?.cast<String, dynamic>();
    final perLabel = granularity == 'daily' ? 'day' : 'week';

    num total = 0;
    for (final f in forecast) {
      total += num.tryParse('${f['predicted_demand'] ?? ''}') ?? 0;
    }

    final risk = (data['stockout_risk'] as Map?)?.cast<String, dynamic>();

    return AppRefresh(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xxl,
        ),
        children: [
          // Summary: total predicted demand + freshness.
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: c.brandSurface,
                        borderRadius: AppRadius.mdAll,
                      ),
                      child: Icon(Icons.trending_up_rounded, color: c.brand),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AnimatedCounter(
                            value: total,
                            format: (v) => '${_fmt(v)} units',
                            style: AppTypography.numeric(
                              26,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            'predicted demand over the next ${forecast.length} $perLabel(s)',
                            style: AppTypography.bodySmall.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Divider(height: 1, color: c.divider),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 15,
                      color: c.textTertiary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Last updated ${timeAgo(trainedAt)}',
                        style: AppTypography.labelSmall.copyWith(
                          color: c.textTertiary,
                        ),
                      ),
                    ),
                    if (data['is_stale'] == true)
                      const StatusPill(
                        'stale',
                        tone: PillTone.warning,
                        dense: true,
                      ),
                  ],
                ),
              ],
            ),
          ),
          // FE-4 stock-out risk alert — right under the summary, distinct.
          if (risk != null && risk['at_risk'] == true) ...[
            const SizedBox(height: AppSpacing.md),
            _stockoutBanner(risk),
          ],
          const SectionHeader('Demand · recent vs forecast'),
          _chart(history, forecast),
          _ChartLegend(perLabel: perLabel),
          const SizedBox(height: AppSpacing.lg),
          CollapsibleSection(
            icon: Icons.event_note_rounded,
            title: 'Upcoming periods',
            hint: '${forecast.length} $perLabel(s) ahead',
            child: Column(
              children: [
                for (var i = 0; i < forecast.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: c.divider),
                  _forecastRow(forecast[i], perLabel),
                ],
              ],
            ),
          ),
          if (modelInfo != null) ...[
            const SizedBox(height: AppSpacing.md),
            CollapsibleSection(
              icon: Icons.functions_rounded,
              title: 'How this forecast works',
              hint: 'Model and data used',
              initiallyExpanded: false,
              child: _modelFootnote(modelInfo, data['data_points_used']),
            ),
          ],
        ],
      ),
    );
  }
}
