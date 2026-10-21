import '../core/api_client.dart';

/// Module 5 read API — AI Agent conversation history (read-only).
class ConversationService {
  ConversationService(this._api);
  final ApiClient _api;

  /// GET /conversations -> { sessions: [...] }
  Future<List<Map<String, dynamic>>> listConversations() async {
    final res = await _api.get('/conversations');
    final list = (res.data as Map)['sessions'] as List;
    return list.map((s) => Map<String, dynamic>.from(s as Map)).toList();
  }

  /// GET /conversations/:id -> { session: {...}, logs: [...] }
  Future<({Map<String, dynamic> session, List<Map<String, dynamic>> logs})>
  getConversation(String id) async {
    final res = await _api.get('/conversations/$id');
    final data = res.data as Map;
    return (
      session: Map<String, dynamic>.from(data['session'] as Map),
      logs: ((data['logs'] as List?) ?? const [])
          .map((l) => Map<String, dynamic>.from(l as Map))
          .toList(),
    );
  }

  /// DELETE /conversations/:id -> 204. Soft-deletes the chat (hidden from the
  /// list; order history is preserved server-side).
  Future<void> deleteConversation(String id) async {
    await _api.delete('/conversations/$id');
  }
}
