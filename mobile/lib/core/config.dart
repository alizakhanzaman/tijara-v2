import 'platform_base_url.dart'
    if (dart.library.io) 'platform_base_url_io.dart';

/// Resolves the backend base URL for the current platform.
///
/// - Android emulator: `10.0.2.2:4000` (the host, since `localhost` inside the
///   emulator is the emulator itself).
/// - iOS simulator / desktop / web: `localhost:4000`.
/// - Physical device: pass `--dart-define=API_BASE_URL=http://<host-LAN-ip>:4000`,
///   which overrides everything below.
///
/// Platform detection uses a conditional import so this compiles for web too
/// (web can't import dart:io).
class AppConfig {
  static const _override = String.fromEnvironment('API_BASE_URL');

  static String get baseUrl =>
      _override.isNotEmpty ? _override : platformBaseUrl();

  /// Resolves a possibly root-relative API path (e.g. a Module 7 marketing image
  /// URL like `/uploads/marketing/<id>/<file>.svg`) to an absolute URL against
  /// [baseUrl]. Absolute inputs (http/https) are returned unchanged.
  static String absoluteUrl(String pathOrUrl) {
    if (pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')) {
      return pathOrUrl;
    }
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return pathOrUrl.startsWith('/') ? '$base$pathOrUrl' : '$base/$pathOrUrl';
  }
}
