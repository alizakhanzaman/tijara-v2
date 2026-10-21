import '../core/api_client.dart';

/// Module 8 — Bundling. Manual bundle CRUD + AI co-purchase suggestions.
///
/// A "bundle" groups products (via bundle_items) at a combined price. Manual
/// bundles are retailer-authored (source MANUAL); AI ones (source AI_GENERATED)
/// come from Apriori co-purchase mining and start inactive (pending review) —
/// approving flips is_active=true so they then appear in [listBundles].
class BundleService {
  BundleService(this._api);
  final ApiClient _api;

  /// GET /bundles -> { bundles: [...] } (active MANUAL + approved AI bundles).
  Future<List<Map<String, dynamic>>> listBundles() async {
    final res = await _api.get('/bundles');
    final list = (res.data as Map)['bundles'] as List;
    return list.map((b) => Map<String, dynamic>.from(b as Map)).toList();
  }

  /// GET /bundles/:id -> { bundle }.
  Future<Map<String, dynamic>> getBundle(String id) async {
    final res = await _api.get('/bundles/$id');
    return Map<String, dynamic>.from((res.data as Map)['bundle'] as Map);
  }

  /// POST /bundles -> { bundle }. [items] is a list of {product_id, quantity}.
  Future<Map<String, dynamic>> createBundle({
    required String name,
    required num price,
    required List<Map<String, dynamic>> items,
  }) async {
    final res = await _api.post(
      '/bundles',
      data: {'bundle_name': name, 'bundle_price': price, 'items': items},
    );
    return Map<String, dynamic>.from((res.data as Map)['bundle'] as Map);
  }

  /// PATCH /bundles/:id (bundle_name?, bundle_price?, is_active?) -> { bundle }.
  Future<Map<String, dynamic>> updateBundle(
    String id,
    Map<String, dynamic> body,
  ) async {
    final res = await _api.patch('/bundles/$id', data: body);
    return Map<String, dynamic>.from((res.data as Map)['bundle'] as Map);
  }

  /// DELETE /bundles/:id — soft-delete (is_active=false).
  Future<void> deactivateBundle(String id) async {
    await _api.delete('/bundles/$id');
  }

  /// POST /bundles/:id/reactivate -> { bundle }.
  Future<Map<String, dynamic>> reactivateBundle(String id) async {
    final res = await _api.post('/bundles/$id/reactivate');
    return Map<String, dynamic>.from((res.data as Map)['bundle'] as Map);
  }

  /// POST /bundles/:id/items -> { bundle } (refreshed with the new item).
  Future<Map<String, dynamic>> addItem(
    String id, {
    required String productId,
    required int quantity,
  }) async {
    final res = await _api.post(
      '/bundles/$id/items',
      data: {'product_id': productId, 'quantity': quantity},
    );
    return Map<String, dynamic>.from((res.data as Map)['bundle'] as Map);
  }

  /// DELETE /bundles/:id/items/:itemId -> { bundle } (refreshed). The backend
  /// 400s when removing the last item, so the UI hides that action at 1 item.
  Future<Map<String, dynamic>> removeItem(String id, String itemId) async {
    final res = await _api.delete('/bundles/$id/items/$itemId');
    return Map<String, dynamic>.from((res.data as Map)['bundle'] as Map);
  }

  /// POST /bundles/generate-suggestions -> the miner result. Carries
  /// `sufficient_data` (false = not enough order history; nothing persisted),
  /// and on success `created` (the new pending suggestions) + `skipped`.
  Future<Map<String, dynamic>> generateSuggestions() async {
    final res = await _api.post(
      '/bundles/generate-suggestions',
      data: <String, dynamic>{}, // empty body -> tuned Apriori defaults
      // Apriori mining runs synchronously in the ai-service; allow headroom.
      receiveTimeout: const Duration(seconds: 60),
    );
    return Map<String, dynamic>.from(res.data as Map);
  }

  /// GET /bundles/suggestions -> { suggestions: [...] } (pending AI bundles,
  /// each with ai_metadata for the "why").
  Future<List<Map<String, dynamic>>> listSuggestions() async {
    final res = await _api.get('/bundles/suggestions');
    final list = (res.data as Map)['suggestions'] as List;
    return list.map((b) => Map<String, dynamic>.from(b as Map)).toList();
  }

  /// POST /bundles/:id/approve — activates the suggestion (moves it to /bundles).
  Future<void> approveSuggestion(String id) async {
    await _api.post('/bundles/$id/approve');
  }

  /// POST /bundles/:id/reject — HARD-deletes the suggestion (irreversible).
  Future<void> rejectSuggestion(String id) async {
    await _api.post('/bundles/$id/reject');
  }
}
