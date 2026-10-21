import '../core/api_client.dart';

/// Module 8 — Promotion suggestions + applied-discount lifecycle.
///
/// The backend rule-scores each product's sales velocity and emits DISCOUNT /
/// CLEARANCE suggestions with a templated rationale (render as-is). A suggestion
/// has a real status: PENDING → APPLIED (discount live on the product) → EXPIRED
/// (elapsed or ended early) / DISMISSED (declined). Applying sets a real discounted
/// price on the product for a retailer-chosen duration.
class PromotionService {
  PromotionService(this._api);
  final ApiClient _api;

  /// POST /promotions/generate -> the analysis result (sufficient_data, summary,
  /// suggestions). `sufficient_data:false` means no confirmed sales to analyze.
  Future<Map<String, dynamic>> generate() async {
    final res = await _api.post(
      '/promotions/generate',
      data: <String, dynamic>{},
      receiveTimeout: const Duration(seconds: 60),
    );
    return Map<String, dynamic>.from(res.data as Map);
  }

  /// GET /promotions/suggestions?status= -> { suggestions: [...] }.
  Future<List<Map<String, dynamic>>> listSuggestions({String? status}) async {
    final res = await _api.get(
      '/promotions/suggestions',
      query: status == null ? null : {'status': status},
    );
    final list = (res.data as Map)['suggestions'] as List;
    return list.map((s) => Map<String, dynamic>.from(s as Map)).toList();
  }

  /// GET /promotions/active -> { promotions: [...] } — currently-live discounts.
  Future<List<Map<String, dynamic>>> listActive() async {
    final res = await _api.get('/promotions/active');
    final list = (res.data as Map)['promotions'] as List;
    return list.map((s) => Map<String, dynamic>.from(s as Map)).toList();
  }

  /// POST /promotions/manual -> { suggestion }. Creates a promotion that goes
  /// LIVE immediately (mirrors creating a manual bundle). suggestion_type
  /// defaults to DISCOUNT server-side.
  Future<Map<String, dynamic>> createManual({
    required String productId,
    required int discountPercent,
    required int durationDays,
    String? type,
  }) async {
    final res = await _api.post(
      '/promotions/manual',
      data: {
        'product_id': productId,
        'discount_percent': discountPercent,
        'duration_days': durationDays,
        'suggestion_type': ?type,
      },
    );
    return Map<String, dynamic>.from((res.data as Map)['suggestion'] as Map);
  }

  /// PATCH /promotions/suggestions/:id/apply { duration_days } -> { suggestion }.
  /// Applies the discount to the product for the given number of days.
  Future<Map<String, dynamic>> apply(String id, int durationDays) async {
    final res = await _api.patch(
      '/promotions/suggestions/$id/apply',
      data: {'duration_days': durationDays},
    );
    return Map<String, dynamic>.from((res.data as Map)['suggestion'] as Map);
  }

  /// PATCH /promotions/suggestions/:id/end -> { suggestion }. Ends a live discount.
  Future<Map<String, dynamic>> end(String id) async {
    final res = await _api.patch('/promotions/suggestions/$id/end');
    return Map<String, dynamic>.from((res.data as Map)['suggestion'] as Map);
  }

  /// PATCH /promotions/suggestions/:id/dismiss -> { suggestion }.
  Future<Map<String, dynamic>> dismiss(String id) async {
    final res = await _api.patch('/promotions/suggestions/$id/dismiss');
    return Map<String, dynamic>.from((res.data as Map)['suggestion'] as Map);
  }

  /// PATCH /promotions/suggestions/:id/reopen -> { suggestion }. Back to PENDING.
  Future<Map<String, dynamic>> reopen(String id) async {
    final res = await _api.patch('/promotions/suggestions/$id/reopen');
    return Map<String, dynamic>.from((res.data as Map)['suggestion'] as Map);
  }
}
