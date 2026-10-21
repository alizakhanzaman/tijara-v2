import '../core/api_client.dart';

/// Module 5 read API — orders + pending drafts for the retailer app.
class OrderService {
  OrderService(this._api);
  final ApiClient _api;

  /// GET /orders -> { orders: [...], drafts: [...] }. Each row carries a `type`
  /// ("order" | "draft"); the two arrays are merged + sorted by the screen.
  Future<
    ({List<Map<String, dynamic>> orders, List<Map<String, dynamic>> drafts})
  >
  listOrders() async {
    final res = await _api.get('/orders');
    final data = res.data as Map;
    List<Map<String, dynamic>> conv(String key) =>
        ((data[key] as List?) ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
    return (orders: conv('orders'), drafts: conv('drafts'));
  }

  /// GET /orders/:id -> { order: {..., items:[...] } }
  Future<Map<String, dynamic>> getOrder(String id) async {
    final res = await _api.get('/orders/$id');
    return Map<String, dynamic>.from((res.data as Map)['order'] as Map);
  }

  /// GET /orders/drafts/:id -> { draft: {..., items:[...] } }
  Future<Map<String, dynamic>> getDraft(String id) async {
    final res = await _api.get('/orders/drafts/$id');
    return Map<String, dynamic>.from((res.data as Map)['draft'] as Map);
  }

  /// POST /orders/manual (Module 4 FE-6) — log a walk-in / phone sale directly.
  /// `items` is a list of { product_id, quantity }. Returns the created order
  /// summary { order_id, total_amount, item_count, origin_channel }.
  Future<Map<String, dynamic>> createManualOrder(
    List<Map<String, dynamic>> items,
  ) async {
    final res = await _api.post('/orders/manual', data: {'items': items});
    return Map<String, dynamic>.from((res.data as Map)['order'] as Map);
  }
}
