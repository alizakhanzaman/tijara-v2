import '../core/api_client.dart';

/// App-wide, non-secret client config sourced from the backend so the single
/// source of truth stays `backend/.env` (nothing hardcoded client-side).
///
/// Currently just the public Facebook App ID used by the native Instagram
/// Stories share intent (see [InstagramStory]). Fetched from `GET /config` and
/// cached for the session; a `--dart-define=FACEBOOK_APP_ID=...` compile-time
/// override wins when present (handy for tests / offline runs).
class ConfigService {
  ConfigService(this._api);
  final ApiClient _api;

  static const _appIdOverride = String.fromEnvironment('FACEBOOK_APP_ID');

  String? _facebookAppId;
  bool _fetched = false;

  /// The public Facebook App ID, or null when unconfigured/unreachable (callers
  /// then fall back to the generic OS share sheet). Best-effort — never throws.
  Future<String?> facebookAppId() async {
    if (_appIdOverride.isNotEmpty) return _appIdOverride;
    if (_fetched) return _facebookAppId;
    try {
      final res = await _api.get('/config');
      final id = (res.data as Map)['facebook_app_id']?.toString();
      _facebookAppId = (id != null && id.isNotEmpty) ? id : null;
    } catch (_) {
      _facebookAppId = null; // best-effort; caller falls back to the OS sheet
    }
    _fetched = true;
    return _facebookAppId;
  }
}
