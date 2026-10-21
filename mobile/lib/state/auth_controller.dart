import 'package:flutter/foundation.dart';

import '../core/token_storage.dart';
import '../services/auth_service.dart';

/// Holds auth state and drives go_router's redirect. The JWT itself lives in
/// secure storage (single source of truth for the API interceptor); this keeps
/// an in-memory mirror plus the logged-in user for greetings.
class AuthController extends ChangeNotifier {
  AuthController(this._authService, this._tokenStorage);

  final AuthService _authService;
  final TokenStorage _tokenStorage;

  bool _loggedIn = false;
  Map<String, dynamic>? _user;

  bool get isLoggedIn => _loggedIn;
  Map<String, dynamic>? get user => _user;
  String get fullName => (_user?['full_name'] as String?) ?? 'Retailer';

  /// Called once at startup to restore any existing session.
  Future<void> bootstrap() async {
    final token = await _tokenStorage.read();
    _loggedIn = token != null && token.isNotEmpty;
    notifyListeners();
  }

  Future<void> login(String email, String password) async {
    final result = await _authService.login(email, password);
    final token = result['token'] as String;
    await _tokenStorage.write(token);
    _user = (result['user'] as Map?)?.cast<String, dynamic>();
    _loggedIn = true;
    notifyListeners();
  }

  Future<void> logout() async {
    await _tokenStorage.clear();
    _user = null;
    _loggedIn = false;
    notifyListeners();
  }
}
