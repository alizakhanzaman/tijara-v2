import 'package:dio/dio.dart';

import '../core/api_client.dart';

class ProductService {
  ProductService(this._api);
  final ApiClient _api;

  /// POST /products/:id/image (multipart "image") -> { product } with the new
  /// image_url. Module 7 uses this photo as the base for promotional images.
  Future<Map<String, dynamic>> uploadImage(String id, String filePath) async {
    final form = FormData.fromMap({
      'image': await MultipartFile.fromFile(filePath),
    });
    final res = await _api.postMultipart('/products/$id/image', form);
    return Map<String, dynamic>.from((res.data as Map)['product'] as Map);
  }

  /// GET /products?category=&search= -> { products: [...] }
  Future<List<Map<String, dynamic>>> listProducts({
    String? category,
    String? search,
  }) async {
    final query = <String, dynamic>{};
    if (category != null && category.isNotEmpty) query['category'] = category;
    if (search != null && search.isNotEmpty) query['search'] = search;
    final res = await _api.get(
      '/products',
      query: query.isEmpty ? null : query,
    );
    final list = (res.data as Map)['products'] as List;
    return list.map((p) => Map<String, dynamic>.from(p as Map)).toList();
  }

  Future<Map<String, dynamic>> getProduct(String id) async {
    final res = await _api.get('/products/$id');
    return Map<String, dynamic>.from((res.data as Map)['product'] as Map);
  }

  /// POST /products/:id/generate-keywords -> { mapping, message }
  /// (Re)generates the AI keyword/synonym mapping (FE-2). Returns the new mapping
  /// ({ keywords: [...], language }), or an empty map if none came back.
  Future<Map<String, dynamic>> regenerateKeywords(String id) async {
    final res = await _api.post('/products/$id/generate-keywords');
    final m = (res.data as Map)['mapping'];
    return m == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(m as Map);
  }

  Future<Map<String, dynamic>> createProduct(Map<String, dynamic> body) async {
    final res = await _api.post('/products', data: body);
    return Map<String, dynamic>.from((res.data as Map)['product'] as Map);
  }

  Future<Map<String, dynamic>> updateProduct(
    String id,
    Map<String, dynamic> body,
  ) async {
    final res = await _api.patch('/products/$id', data: body);
    return Map<String, dynamic>.from((res.data as Map)['product'] as Map);
  }

  Future<void> deactivateProduct(String id) async {
    await _api.delete('/products/$id');
  }

  Future<Map<String, dynamic>> reactivateProduct(String id) async {
    final res = await _api.post('/products/$id/reactivate');
    return Map<String, dynamic>.from((res.data as Map)['product'] as Map);
  }

  /// POST /products/:id/adjust-stock -> { product, ledger_entry, low_stock_notification }
  Future<Map<String, dynamic>> adjustStock(
    String id,
    Map<String, dynamic> body,
  ) async {
    final res = await _api.post('/products/$id/adjust-stock', data: body);
    return Map<String, dynamic>.from(res.data as Map);
  }

  /// GET /products/:id/stock-history -> { stock_history: [...] }
  Future<List<Map<String, dynamic>>> stockHistory(String id) async {
    final res = await _api.get('/products/$id/stock-history');
    final list = (res.data as Map)['stock_history'] as List;
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// GET /products/:id/variants -> { variants: [...] } (Module 4).
  /// The active variant children of a variant parent.
  Future<List<Map<String, dynamic>>> listVariants(String parentId) async {
    final res = await _api.get('/products/$parentId/variants');
    final list = (res.data as Map)['variants'] as List;
    return list.map((v) => Map<String, dynamic>.from(v as Map)).toList();
  }

  /// POST /products/:id/variants -> { variant } (Module 4).
  /// Adds one variant to an existing parent (409 on a duplicate combination,
  /// 400 on an undeclared attribute value).
  Future<Map<String, dynamic>> addVariant(
    String parentId,
    Map<String, dynamic> body,
  ) async {
    final res = await _api.post('/products/$parentId/variants', data: body);
    return Map<String, dynamic>.from((res.data as Map)['variant'] as Map);
  }
}
