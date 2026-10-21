import '../core/api_client.dart';

class AuthService {
  AuthService(this._api);
  final ApiClient _api;

  /// Returns the full login payload: { token, expires_at, user }.
  Future<Map<String, dynamic>> login(String email, String password) async {
    final res = await _api.post(
      '/auth/login',
      data: {'email': email, 'password': password},
    );
    return Map<String, dynamic>.from(res.data as Map);
  }

  Future<void> registerRetailer(Map<String, dynamic> body) async {
    await _api.post('/auth/register/retailer', data: body);
  }

  Future<void> forgotPassword(String email) async {
    await _api.post('/auth/forgot-password', data: {'email': email});
  }

  Future<void> resetPassword({
    required String email,
    required String otp,
    required String newPassword,
  }) async {
    await _api.post(
      '/auth/reset-password',
      data: {'email': email, 'otp': otp, 'new_password': newPassword},
    );
  }
}
