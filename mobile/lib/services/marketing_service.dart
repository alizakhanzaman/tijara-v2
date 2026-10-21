import '../core/api_client.dart';

/// Module 7 — AI Marketing Content Generator.
///
/// The retailer picks one of their products + a campaign, and the backend calls
/// the AI service and persists a MarketingContent row synchronously, so
/// [createRequest] returns the finished `{request, content}` in one round-trip
/// (no polling needed — see CLAUDE.md Module 7). Image URLs come back
/// root-relative (`/uploads/...`); the UI prefixes the API host via
/// AppConfig.absoluteUrl before handing them to flutter_svg.
class MarketingService {
  MarketingService(this._api);
  final ApiClient _api;

  /// POST /marketing/requests -> { request, content }.
  /// [contentType] is one of CAPTION | IMAGE | BOTH.
  Future<Map<String, dynamic>> createRequest({
    required String productId,
    required String campaignType,
    required String contentType,
    String? additionalInstructions,
    int numVariations = 3,
  }) async {
    final res = await _api.post(
      '/marketing/requests',
      data: {
        'product_id': productId,
        'campaign_type': campaignType,
        'content_type': contentType,
        'num_variations': numVariations,
        if (additionalInstructions != null && additionalInstructions.isNotEmpty)
          'additional_instructions': additionalInstructions,
      },
      // Generation is synchronous on the backend (real Gemini captions + image
      // compositing + Cloudinary uploads), so allow well beyond the default 15s.
      receiveTimeout: const Duration(seconds: 90),
    );
    return Map<String, dynamic>.from(res.data as Map);
  }

  /// Module 8 — POST /marketing/bundle-requests -> { request, content }.
  /// Generates promo content (combo caption + a collage of the members' photos)
  /// for a formalized bundle. On-demand only.
  Future<Map<String, dynamic>> createBundleRequest({
    required String bundleId,
    required String campaignType,
    required String contentType,
    String? additionalInstructions,
    int numVariations = 3,
  }) async {
    final res = await _api.post(
      '/marketing/bundle-requests',
      data: {
        'bundle_id': bundleId,
        'campaign_type': campaignType,
        'content_type': contentType,
        'num_variations': numVariations,
        if (additionalInstructions != null && additionalInstructions.isNotEmpty)
          'additional_instructions': additionalInstructions,
      },
      receiveTimeout: const Duration(seconds: 90),
    );
    return Map<String, dynamic>.from(res.data as Map);
  }

  /// Module 8 — POST /marketing/promotion-requests -> { request, content }.
  /// Generates discount-aware promo content for an APPLIED promotion (caption/image
  /// referencing the real "X% OFF, was Rs A now Rs B"). On-demand only.
  Future<Map<String, dynamic>> createPromotionRequest({
    required String promotionId,
    required String campaignType,
    required String contentType,
    String? additionalInstructions,
    int numVariations = 3,
  }) async {
    final res = await _api.post(
      '/marketing/promotion-requests',
      data: {
        'promotion_id': promotionId,
        'campaign_type': campaignType,
        'content_type': contentType,
        'num_variations': numVariations,
        if (additionalInstructions != null && additionalInstructions.isNotEmpty)
          'additional_instructions': additionalInstructions,
      },
      receiveTimeout: const Duration(seconds: 90),
    );
    return Map<String, dynamic>.from(res.data as Map);
  }

  /// GET /marketing/requests -> { requests: [...] } (each with product + content).
  Future<List<Map<String, dynamic>>> listRequests() async {
    final res = await _api.get('/marketing/requests');
    final list = (res.data as Map)['requests'] as List;
    return list.map((r) => Map<String, dynamic>.from(r as Map)).toList();
  }

  /// GET /marketing/content/:id -> { content }.
  Future<Map<String, dynamic>> getContent(String id) async {
    final res = await _api.get('/marketing/content/$id');
    return Map<String, dynamic>.from((res.data as Map)['content'] as Map);
  }

  /// Module 7 FE-3 — PATCH /marketing/content/:id -> { content }.
  /// Edits one caption variation's text (default index 0 = the primary caption)
  /// and returns the updated content.
  Future<Map<String, dynamic>> updateCaption({
    required String id,
    required int variationIndex,
    required String captionText,
  }) async {
    final res = await _api.patch(
      '/marketing/content/$id',
      data: {'variation_index': variationIndex, 'caption_text': captionText},
    );
    return Map<String, dynamic>.from((res.data as Map)['content'] as Map);
  }

  /// Module 7 FE-4 — GET /marketing/content/:id/image?variant=N -> raw image
  /// bytes streamed as a file attachment (a real download, distinct from copy).
  Future<List<int>> downloadImageBytes({
    required String id,
    int variant = 0,
  }) async {
    return _api.getBytes(
      '/marketing/content/$id/image',
      query: {'variant': variant},
    );
  }

  /// DELETE /marketing/content/:id — soft-delete + removes image files server-side.
  Future<void> deleteContent(String id) async {
    await _api.delete('/marketing/content/$id');
  }
}
