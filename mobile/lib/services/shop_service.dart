import 'package:dio/dio.dart';

import '../core/api_client.dart';

class ShopService {
  ShopService(this._api);
  final ApiClient _api;

  /// POST /shop/logo (multipart "image") -> { shop } with the new logo_url.
  /// Mirrors the Module 4 product-photo upload. Requires the shop to exist.
  Future<Map<String, dynamic>> uploadLogo(String filePath) async {
    final form = FormData.fromMap({
      'image': await MultipartFile.fromFile(filePath),
    });
    final res = await _api.postMultipart('/shop/logo', form);
    return Map<String, dynamic>.from((res.data as Map)['shop'] as Map);
  }

  /// GET /shop -> { shop }. Throws ApiException(404) if none exists yet.
  Future<Map<String, dynamic>> getShop() async {
    final res = await _api.get('/shop');
    return Map<String, dynamic>.from((res.data as Map)['shop'] as Map);
  }

  Future<Map<String, dynamic>> createShop(Map<String, dynamic> body) async {
    final res = await _api.post('/shop', data: body);
    return Map<String, dynamic>.from((res.data as Map)['shop'] as Map);
  }

  Future<Map<String, dynamic>> updateShop(Map<String, dynamic> body) async {
    final res = await _api.patch('/shop', data: body);
    return Map<String, dynamic>.from((res.data as Map)['shop'] as Map);
  }
}
