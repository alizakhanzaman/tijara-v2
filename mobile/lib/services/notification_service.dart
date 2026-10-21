import '../core/api_client.dart';

class NotificationService {
  NotificationService(this._api);
  final ApiClient _api;

  /// GET /notifications?is_read= -> { notifications: [...] }
  Future<List<Map<String, dynamic>>> listNotifications({bool? isRead}) async {
    final query = <String, dynamic>{};
    if (isRead != null) query['is_read'] = isRead.toString();
    final res = await _api.get(
      '/notifications',
      query: query.isEmpty ? null : query,
    );
    final list = (res.data as Map)['notifications'] as List;
    return list.map((n) => Map<String, dynamic>.from(n as Map)).toList();
  }

  /// Convenience for the dashboard badge.
  Future<int> unreadCount() async {
    final list = await listNotifications(isRead: false);
    return list.length;
  }

  Future<Map<String, dynamic>> markRead(String id) async {
    final res = await _api.patch('/notifications/$id/read');
    return Map<String, dynamic>.from((res.data as Map)['notification'] as Map);
  }
}
