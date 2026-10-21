import '../core/api_client.dart';

/// Module 9 — Demand Forecasting read/write API.
///
/// The backend fits ARIMA (per product) and exposes staleness so the client can
/// decide reuse-vs-retrain in one round-trip: [getForecast] returns the cached
/// forecast + `is_stale`/`trained_at`; [train] force-refits; [recommend]
/// generates a restocking recommendation (numbers deterministic, justification AI).
class ForecastingService {
  ForecastingService(this._api);
  final ApiClient _api;

  /// GET /forecasting/:productId ->
  /// { product_id, trained, is_stale, trained_at, data_points_used?, model?,
  ///   forecast:[{forecast_period, predicted_demand}], history:[{period, units}],
  ///   stockout_risk:{at_risk, current_stock, lead_time_days,
  ///     predicted_demand_during_lead, projected_shortfall, vendor_name, ...}|null,
  ///   staleness:{is_stale, reason, age_days, new_sales_since_training}, reason? }
  Future<Map<String, dynamic>> getForecast(String productId) async {
    final res = await _api.get('/forecasting/$productId');
    return Map<String, dynamic>.from(res.data as Map);
  }

  /// POST /forecasting/train/:productId -> { trained, sufficient_data,
  /// data_points_used, forecast:[...], history:[...], model, ... }. When there
  /// aren't >=10 sale records, `sufficient_data:false` with a `reason`.
  /// ARIMA fits can take a moment, so allow a longer receive timeout.
  Future<Map<String, dynamic>> train(String productId) async {
    final res = await _api.post(
      '/forecasting/train/$productId',
      data: <String, dynamic>{},
      receiveTimeout: const Duration(seconds: 60),
    );
    return Map<String, dynamic>.from(res.data as Map);
  }

  /// POST /forecasting/:productId/recommend -> { generated, recommendation?,
  /// plan?, vendor?, reason? }. `generated:false` when there isn't enough history
  /// to train or no active vendor supplies the product.
  Future<Map<String, dynamic>> recommend(String productId) async {
    final res = await _api.post(
      '/forecasting/$productId/recommend',
      data: <String, dynamic>{},
      receiveTimeout: const Duration(seconds: 60),
    );
    return Map<String, dynamic>.from(res.data as Map);
  }

  /// GET /forecasting/recommendations -> { recommendations: [...] } (each with
  /// its product + vendor detail).
  Future<List<Map<String, dynamic>>> listRecommendations() async {
    final res = await _api.get('/forecasting/recommendations');
    final list = (res.data as Map)['recommendations'] as List;
    return list.map((r) => Map<String, dynamic>.from(r as Map)).toList();
  }
}
