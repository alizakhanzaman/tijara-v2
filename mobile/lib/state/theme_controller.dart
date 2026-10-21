import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Holds the app's [ThemeMode] (system / light / dark) and persists the choice
/// so it survives restarts. Listened to by the root [MaterialApp] and set from
/// the profile/settings screen.
class ThemeController extends ChangeNotifier {
  ThemeController(this._storage);
  final FlutterSecureStorage _storage;
  static const _key = 'theme_mode';

  ThemeMode _mode = ThemeMode.system;
  ThemeMode get mode => _mode;

  /// Restore the saved preference (call once before runApp).
  Future<void> load() async {
    final v = await _storage.read(key: _key);
    _mode = switch (v) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    notifyListeners();
  }

  Future<void> setMode(ThemeMode mode) async {
    if (mode == _mode) return;
    _mode = mode;
    notifyListeners();
    await _storage.write(key: _key, value: mode.name);
  }
}
