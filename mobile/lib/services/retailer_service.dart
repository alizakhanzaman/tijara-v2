import 'package:dio/dio.dart';

import '../core/api_client.dart';

class RetailerService {
  RetailerService(this._api);
  final ApiClient _api;

  /// GET /retailer/profile -> { retailer: { ..., profile, user } }
  Future<Map<String, dynamic>> getProfile() async {
    final res = await _api.get('/retailer/profile');
    return Map<String, dynamic>.from((res.data as Map)['retailer'] as Map);
  }

  /// PATCH /retailer/profile -> { profile }. Accepts business fields and/or the
  /// retailer's own `full_name` (FE-3 — the service splits the write across the
  /// User + RetailerProfile tables).
  Future<Map<String, dynamic>> updateProfile(Map<String, dynamic> body) async {
    final res = await _api.patch('/retailer/profile', data: body);
    return Map<String, dynamic>.from((res.data as Map)['profile'] as Map);
  }

  /// DELETE /retailer/account (FE-5) — soft-deletes (deactivates) the account and
  /// revokes all sessions server-side. The caller must clear local auth after.
  Future<void> deleteAccount() async {
    await _api.delete('/retailer/account');
  }

  /// GET /retailer/agent-settings -> { settings: { session_expiry_minutes,
  /// cancellation_window_hours } } (Module 5 — retailer-configurable agent timings).
  Future<Map<String, dynamic>> getAgentSettings() async {
    final res = await _api.get('/retailer/agent-settings');
    return Map<String, dynamic>.from((res.data as Map)['settings'] as Map);
  }

  /// PATCH /retailer/agent-settings -> { settings }. Partial update; bounds are
  /// enforced server-side (session 5–120 min, cancellation 0–72 h).
  Future<Map<String, dynamic>> updateAgentSettings(
    Map<String, dynamic> body,
  ) async {
    final res = await _api.patch('/retailer/agent-settings', data: body);
    return Map<String, dynamic>.from((res.data as Map)['settings'] as Map);
  }

  /// GET /retailer/brand -> { branding: { brand_accent_color, brand_logo_url } }
  /// (Module 7 — retailer branding auto-applied to marketing images).
  Future<Map<String, dynamic>> getBranding() async {
    final res = await _api.get('/retailer/brand');
    return Map<String, dynamic>.from((res.data as Map)['branding'] as Map);
  }

  /// PATCH /retailer/brand -> { branding }. `accentColor` is a #RRGGBB hex, or
  /// null to clear it (fall back to the default StyleTemplate palette).
  Future<Map<String, dynamic>> updateBranding(String? accentColor) async {
    final res = await _api.patch(
      '/retailer/brand',
      data: {'brand_accent_color': accentColor},
    );
    return Map<String, dynamic>.from((res.data as Map)['branding'] as Map);
  }

  /// POST /retailer/brand/logo (multipart "image") -> { branding } with the new
  /// logo URL. Reuses the same Cloudinary/storage path as product photos.
  Future<Map<String, dynamic>> uploadBrandLogo(String filePath) async {
    final form = FormData.fromMap({
      'image': await MultipartFile.fromFile(filePath),
    });
    final res = await _api.postMultipart('/retailer/brand/logo', form);
    return Map<String, dynamic>.from((res.data as Map)['branding'] as Map);
  }

  /// DELETE /retailer/brand/logo -> { branding } (logo cleared + file removed).
  Future<Map<String, dynamic>> removeBrandLogo() async {
    final res = await _api.delete('/retailer/brand/logo');
    return Map<String, dynamic>.from((res.data as Map)['branding'] as Map);
  }
}
