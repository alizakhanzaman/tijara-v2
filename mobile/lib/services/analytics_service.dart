import '../core/api_client.dart';

/// Module 6 read API — KPIs, sales trend, vendor performance. `from`/`to` are
/// ISO or date-only strings; omit for all-time.
class AnalyticsService {
  AnalyticsService(this._api);
  final ApiClient _api;

  Map<String, dynamic> _range(String? from, String? to) {
    final q = <String, dynamic>{};
    if (from != null) q['from'] = from;
    if (to != null) q['to'] = to;
    return q;
  }

  /// GET /analytics/kpis -> { total_revenue, order_count, average_order_value, total_items_sold }
  Future<Map<String, dynamic>> getKpis({String? from, String? to}) async {
    final q = _range(from, to);
    final res = await _api.get('/analytics/kpis', query: q.isEmpty ? null : q);
    return Map<String, dynamic>.from(res.data as Map);
  }

  /// GET /analytics/sales-trend -> { granularity, points: [{date, revenue, order_count}] }
  Future<List<Map<String, dynamic>>> getSalesTrend({
    String granularity = 'day',
    String? from,
    String? to,
  }) async {
    final q = _range(from, to)..['granularity'] = granularity;
    final res = await _api.get('/analytics/sales-trend', query: q);
    final list = (res.data as Map)['points'] as List;
    return list.map((p) => Map<String, dynamic>.from(p as Map)).toList();
  }

  /// GET /analytics/vendor-performance -> { vendors: [...] } (sorted desc by API)
  Future<List<Map<String, dynamic>>> getVendorPerformance() async {
    final res = await _api.get('/analytics/vendor-performance');
    final list = (res.data as Map)['vendors'] as List;
    return list.map((v) => Map<String, dynamic>.from(v as Map)).toList();
  }

  /// GET /analytics/product-rollup/:productId (Module 4 × 6) — aggregate view over
  /// a base product's variants: { product, totals, variants, trend, promotions }.
  /// 400 if the product isn't a variant parent.
  Future<Map<String, dynamic>> getProductRollup(
    String productId, {
    String granularity = 'week',
    String? from,
    String? to,
  }) async {
    final q = _range(from, to)..['granularity'] = granularity;
    final res = await _api.get(
      '/analytics/product-rollup/$productId',
      query: q,
    );
    return Map<String, dynamic>.from(res.data as Map);
  }
}
