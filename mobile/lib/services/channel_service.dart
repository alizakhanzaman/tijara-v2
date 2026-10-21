import '../core/api_client.dart';

/// Module 5 (self-service channels) — a retailer connects/disconnects their own
/// WhatsApp / Instagram messaging channels. The backend validates the submitted
/// credentials against Meta before saving, so a bad token/id surfaces as a
/// specific [ApiException] message the UI shows inline. Secrets are never
/// returned by the list endpoint.
class ChannelService {
  ChannelService(this._api);
  final ApiClient _api;

  /// GET /retailer/channels ->
  /// [{ connector_id, platform, external_id, is_connected, last_connected_at }]
  Future<List<Map<String, dynamic>>> list() async {
    final res = await _api.get('/retailer/channels');
    final list = (res.data as Map)['channels'] as List;
    return list.map((c) => Map<String, dynamic>.from(c as Map)).toList();
  }

  /// POST /retailer/channels -> { connector, meta }. Throws ApiException with a
  /// Meta-specific message (e.g. "Invalid or expired access token") on rejection.
  Future<Map<String, dynamic>> connect(Map<String, dynamic> body) async {
    final res = await _api.post(
      '/retailer/channels',
      data: body,
      receiveTimeout: const Duration(seconds: 30),
    );
    return Map<String, dynamic>.from(res.data as Map);
  }

  /// DELETE /retailer/channels/:id
  Future<void> disconnect(String connectorId) async {
    await _api.delete('/retailer/channels/$connectorId');
  }
}
