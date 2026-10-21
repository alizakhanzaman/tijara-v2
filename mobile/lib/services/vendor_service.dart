import '../core/api_client.dart';

class VendorService {
  VendorService(this._api);
  final ApiClient _api;

  Future<List<Map<String, dynamic>>> listVendors() async {
    final res = await _api.get('/vendors');
    final list = (res.data as Map)['vendors'] as List;
    return list.map((v) => Map<String, dynamic>.from(v as Map)).toList();
  }

  Future<Map<String, dynamic>> getVendor(String id) async {
    final res = await _api.get('/vendors/$id');
    return Map<String, dynamic>.from((res.data as Map)['vendor'] as Map);
  }

  Future<Map<String, dynamic>> createVendor(Map<String, dynamic> body) async {
    final res = await _api.post('/vendors', data: body);
    return Map<String, dynamic>.from((res.data as Map)['vendor'] as Map);
  }

  Future<Map<String, dynamic>> updateVendor(
    String id,
    Map<String, dynamic> body,
  ) async {
    final res = await _api.patch('/vendors/$id', data: body);
    return Map<String, dynamic>.from((res.data as Map)['vendor'] as Map);
  }

  Future<void> deactivateVendor(String id) async {
    await _api.delete('/vendors/$id');
  }

  Future<Map<String, dynamic>> reactivateVendor(String id) async {
    final res = await _api.post('/vendors/$id/reactivate');
    return Map<String, dynamic>.from((res.data as Map)['vendor'] as Map);
  }

  /// POST /vendors/:id/recalculate-score -> { vendor_id, composite_score }
  Future<num> recalculateScore(String id) async {
    final res = await _api.post('/vendors/$id/recalculate-score');
    // composite_score is a Prisma Decimal → arrives as a String; parse, don't cast.
    return num.tryParse('${(res.data as Map)['composite_score']}') ?? 0;
  }

  /// POST /vendors/recalculate-all -> { recalculated, changes }
  Future<int> recalculateAll() async {
    final res = await _api.post('/vendors/recalculate-all');
    return (res.data as Map)['recalculated'] as int;
  }

  Future<List<Map<String, dynamic>>> listVendorProducts(String id) async {
    final res = await _api.get('/vendors/$id/products');
    final list = (res.data as Map)['vendor_products'] as List;
    return list.map((v) => Map<String, dynamic>.from(v as Map)).toList();
  }

  Future<Map<String, dynamic>> linkProduct(
    String id,
    Map<String, dynamic> body,
  ) async {
    final res = await _api.post('/vendors/$id/products', data: body);
    return Map<String, dynamic>.from(
      (res.data as Map)['vendor_product'] as Map,
    );
  }

  // --- AI vendor recommendations (Module 3 FE-6/FE-7) ---

  /// POST /vendors/recommendations/generate ->
  /// { generated, recommendation?, candidate_count?, ranked?, reason? }.
  /// generated:false (with a reason) when no active vendor stocks the product.
  Future<Map<String, dynamic>> generateRecommendation(
    String productId, {
    String? instructions,
  }) async {
    final body = <String, dynamic>{'product_id': productId};
    if (instructions != null && instructions.trim().isNotEmpty) {
      body['additional_instructions'] = instructions.trim();
    }
    // The backend calls the ai-service for the justification — allow more time.
    final res = await _api.post(
      '/vendors/recommendations/generate',
      data: body,
      receiveTimeout: const Duration(seconds: 45),
    );
    return Map<String, dynamic>.from(res.data as Map);
  }

  /// GET /vendors/recommendations -> { recommendations: [...] }
  Future<List<Map<String, dynamic>>> listRecommendations() async {
    final res = await _api.get('/vendors/recommendations');
    final list = (res.data as Map)['recommendations'] as List;
    return list.map((r) => Map<String, dynamic>.from(r as Map)).toList();
  }

  /// POST /vendors/recommendations/:id/override -> { recommendation } (FE-7).
  Future<Map<String, dynamic>> overrideRecommendation(
    String recommendationId,
    String vendorId,
  ) async {
    final res = await _api.post(
      '/vendors/recommendations/$recommendationId/override',
      data: {'vendor_id': vendorId},
    );
    return Map<String, dynamic>.from(
      (res.data as Map)['recommendation'] as Map,
    );
  }

  /// GET /vendor-evaluation-config -> { config }. Throws 404 if never set.
  Future<Map<String, dynamic>> getEvaluationConfig() async {
    final res = await _api.get('/vendor-evaluation-config');
    return Map<String, dynamic>.from((res.data as Map)['config'] as Map);
  }

  Future<Map<String, dynamic>> putEvaluationConfig(
    Map<String, dynamic> body,
  ) async {
    final res = await _api.put('/vendor-evaluation-config', data: body);
    return Map<String, dynamic>.from((res.data as Map)['config'] as Map);
  }
}
